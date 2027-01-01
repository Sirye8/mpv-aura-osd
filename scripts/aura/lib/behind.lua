-- Glass over drawn signs. mpv puts subtitles on the picture after the shader for the glass, so a sign would cover it.
-- While there is one, the finished picture is taken now and then, made into soft patches of color, and these are drawn
-- where the glass is, above the sign.
local mp = require('mp')
local A = require('lib/app')
local motion = require('lib/motion')
local draw = require('lib/draw')
local M = {on = false}
local max, min, floor, format = math.max, math.min, math.floor, string.format
local W, H = 48, 27
local was, is -- colors before and now
local melt = motion.new(1)
local busy, slow, last, plain = false, 2, -9, false

-- Takes the tint of the glass off again. Only roughly, which is enough for a blur.
local function bare(r, g, b, t, palette)
	local k = min(0.9, palette.body[1] + (palette.body[2] - palette.body[1]) * t)
	local function one(v, i) return max(0, min(1, (v / 255 - (palette.tint[1][i] + (palette.tint[2][i] - palette.tint[1][i]) * t) * k) / (1 - k))) end
	r, g, b = one(r, 1), one(g, 2), one(b, 3)
	local l, s = 0.2126 * r + 0.7152 * g + 0.0722 * b, palette.sat
	return (l + (r - l) / s) * 255, (l + (g - l) / s) * 255, (l + (b - l) / s) * 255
end

-- With `as_is` nothing lies on the glass, so what is seen of it is what it has to look like.
local function patches(shot, panes, palette, as_is)
	local ok, ffi = pcall(require, 'ffi')
	if not ok or not shot or not shot.data or shot.w < 64 or shot.h < 64 then return end
	local src = ffi.cast('const uint8_t*', shot.data)
	local rough, soft = {}, {}
	local cw, ch = shot.w / W, shot.h / H
	for y = 0, H - 1 do
		for x = 0, W - 1 do
			local b, g, r = 0, 0, 0
			local gb, gg, gr, on_glass = 0, 0, 0, 0
			for j = 0, 5 do
				local py = floor((y + (j + 0.5) / 6) * ch)
				local line = py * shot.stride
				for i = 0, 5 do
					local px = floor((x + (i + 0.5) / 6) * cw)
					local at = line + px * 4
					local b1, g1, r1 = src[at], src[at + 1], src[at + 2]
					for _, p in ipairs(panes) do
						if px >= p[1] and px < p[3] and py >= p[2] and py < p[4] then
							gr, gg, gb, on_glass = gr + r1, gg + g1, gb + b1, on_glass + 1
							r1, g1, b1 = bare(r1, g1, b1, (py - p[2]) / (p[4] - p[2]), palette)
							break
						end
					end
					b, g, r = b + b1, g + g1, r + r1
				end
			end
			rough[y * W + x] = as_is and on_glass > 0 and {gr / on_glass / 255, gg / on_glass / 255, gb / on_glass / 255, true} or {r / 9180, g / 9180, b / 9180}
		end
	end
	for y = 0, H - 1 do
		for x = 0, W - 1 do
			local r, g, b, n = 0, 0, 0, 0
			for j = max(0, y - 1), min(H - 1, y + 1) do
				for i = max(0, x - 1), min(W - 1, x + 1) do
					local c, k = rough[j * W + i], (i == x and 2 or 1) * (j == y and 2 or 1)
					r, g, b, n = r + c[1] * k, g + c[2] * k, b + c[3] * k, n + k
				end
			end
			local own = rough[y * W + x]
			soft[y * W + x] = own[4] and own or {r / n, g / n, b / n}
		end
	end
	return soft
end

local again = mp.add_timeout(1, function() M.look() end)
again:kill()
function M.look()
	if busy then return end
	again:kill()
	-- Each one can cost a picture of the film. A sign that moves changes with every picture, so they keep a distance.
	local began = mp.get_time()
	if began - last < 1 then again.timeout = 1 - began + last again:resume() return end
	busy, last = true, began
	-- A film in a window of its own size comes with our glass on it.
	local glass = require('lib/glass')
	local panes, palette = glass.live and glass.same and glass.places or {}, glass.palette()
	mp.command_native_async({name = 'screenshot-raw', flags = 'subtitles', format = 'bgr0'}, function(ok, shot)
		busy = false
		if not M.on then return end
		local new = ok and patches(shot, panes, palette, plain)
		if new then
			-- What is half melted now is where the next one starts.
			if is and was and melt.x < 0.99 then for i = 0, W * H - 1 do local a, b = was[i], is[i] for c = 1, 3 do a[c] = a[c] + (b[c] - a[c]) * melt.x end end
			else was = is end
			-- The first one comes a moment after the sign. Until then the glass is dark, so it starts from there.
			if not was and plain then motion.put(melt, 1)
			elseif not was then
				was = {}
				for i = 0, W * H - 1 do was[i] = {0.03, 0.03, 0.03} end
			end
			is = new
			if was then motion.put(melt, 0) motion.go(melt, 1, 'fade', 0.01) end
			A.request()
		end
		-- A slow computer is asked less often.
		slow = max(2, min(5, (mp.get_time() - began) * 20))
		if not A.p.pause then again.timeout = slow again:resume() end
	end)
end
-- `still` is for glass that is already there, with nothing on it: no dark start.
function M.start(still) if not M.on then M.on, last, plain = true, -9, still M.look() end end
function M.ready() return is ~= nil and melt.x > 0.97 end
function M.stop() M.on, was, is = false, nil, nil again:kill() end
mp.register_event('playback-restart', function() if M.on then M.look() end end)
mp.observe_property('pause', 'bool', function() if M.on then M.look() end end)

local function color(c, d, palette, t, white)
	local r, g, b = c[1], c[2], c[3]
	if d and melt.x < 1 then
		local k = max(0, melt.x)
		r, g, b = d[1] + (r - d[1]) * k, d[2] + (g - d[2]) * k, d[3] + (b - d[3]) * k
	end
	if c[4] then
		local function whole(v) return floor(max(0, min(1, v)) * 255 + 0.5) end
		return format('%02X%02X%02X', whole(b), whole(g), whole(r))
	end
	-- The same as in the shader.
	local l = 0.2126 * r + 0.7152 * g + 0.0722 * b
	r, g, b = max(0, min(1, l + (r - l) * palette.sat)), max(0, min(1, l + (g - l) * palette.sat)), max(0, min(1, l + (b - l) * palette.sat))
	l = 0.2126 * r + 0.7152 * g + 0.0722 * b
	local fit = palette.fit
	if fit > 0 then
		local s = max(0, min(1, (l - fit * 0.6) / (1 - fit * 0.6)))
		s = s * s * (3 - 2 * s)
		local k = 1 + (fit / max(l, 0.001) - 1) * s
		r, g, b = r * k, g * k, b * k
	else
		local k = max(0, min(1, (-fit - l) / max(1 - l, 0.001)))
		r, g, b = r + (1 - r) * k, g + (1 - g) * k, b + (1 - b) * k
	end
	local body = palette.body[1] + (palette.body[2] - palette.body[1]) * t
	local function one(v, i)
		local tint = palette.tint[1][i] + (palette.tint[2][i] - palette.tint[1][i]) * t
		return floor(max(0, min(1, v + (tint - v) * body)) * 255 + 0.5)
	end
	return format('%02X%02X%02X', one(b, 3), one(g, 2), one(r, 1))
end

-- Returns whether it could. In window pixels, like `draw.raw`.
function M.pane(x0, y0, x1, y1, r, o, palette)
	if not M.on or not is then return false end
	local d = A.p.dims
	local vx, vy = d.ml or 0, d.mt or 0
	local vw, vh = (d.w or A.w) - vx - (d.mr or 0), (d.h or A.h) - vy - (d.mb or 0)
	if vw < 1 or vh < 1 then return false end
	local cw, ch = vw / W, vh / H
	local function at(x, y, t)
		local i = max(0, min(H - 1, floor((y - vy) / ch))) * W + max(0, min(W - 1, floor((x - vx) / cw)))
		return color(is[i], was and was[i], palette, t)
	end
	draw.raw(x0, y0, x1, y1, r, at((x0 + x1) / 2, (y0 + y1) / 2, 0.5), o)
	local nx, ny = max(1, math.ceil((x1 - x0) / cw - 0.2)), max(1, math.ceil((y1 - y0) / ch - 0.2))
	local w, h = (x1 - x0) / nx, (y1 - y0) / ny
	local soft = min(w, h) * 0.28
	local round = draw.path(x0, y0, x1, y1, r)
	local straight = format('\\clip(%d,%d,%d,%d)', floor(x0 + 0.5), floor(y0 + 0.5), floor(x1 + 0.5), floor(y1 + 0.5))
	for j = 0, ny - 1 do
		for i = 0, nx - 1 do
			local a, b = x0 + i * w, y0 + j * h
			local corner = (a - w * 0.6 < x0 + r or a + w * 1.6 > x1 - r) and (b - h * 0.6 < y0 + r or b + h * 1.6 > y1 - r)
			draw.raw(a - w * 0.3, b - h * 0.3, a + w * 1.3, b + h * 1.3, 0, at(a + w / 2, b + h / 2, ny > 1 and j / (ny - 1) or 0.5), o, format('\\blur%.1f%s', soft, corner and '\\clip(4,' .. round .. ')' or straight))
		end
	end
	return true
end

return M
