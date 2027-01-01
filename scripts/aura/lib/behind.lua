-- Glass over drawn signs. mpv puts subtitles on the picture after the shader for the glass, so a sign would cover it.
-- While there is one, the finished picture is taken now and then, made into soft patches of color, and these are drawn
-- where the glass is, above the sign.
local mp = require('mp')
local A = require('lib/app')
local motion = require('lib/motion')
local draw = require('lib/draw')
local bytes = require('lib/bytes')
local M = {on = false}
local max, min, floor, format = math.max, math.min, math.floor, string.format
local W, H = 48, 27
local was, is -- colors before and now
local melt = motion.new(1)
local busy, last, plain, plain_now = false, -9, false, false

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
	if not shot or not shot.data or shot.w < 64 or shot.h < 64 then return end
	local src = bytes.of(shot.data)
	local rough, soft = {}, {}
	local cw, ch = shot.w / W, shot.h / H
	local n = bytes.fast and 6 or 3
	local all = n * n * 255
	for y = 0, H - 1 do
		for x = 0, W - 1 do
			local b, g, r = 0, 0, 0
			local gb, gg, gr, on_glass = 0, 0, 0, 0
			for j = 0, n - 1 do
				local py = floor((y + (j + 0.5) / n) * ch)
				local line = py * shot.stride
				for i = 0, n - 1 do
					local px = floor((x + (i + 0.5) / n) * cw)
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
			rough[y * W + x] = as_is and on_glass > 0 and {gr / on_glass / 255, gg / on_glass / 255, gb / on_glass / 255, true} or {r / all, g / all, b / all}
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

--[[ A picture of the film takes 30 to 70 ms in which nothing else is drawn, and twice that with the signs in it, because mpv
then has to make all of them in another size. So there is one when the glass comes, one after a jump, and after that
only while everything rests. The signs are left out while the film plays. ]]
local again = mp.add_timeout(1, function() M.look() end)
again:kill()
local hurry = false
local function later(t) again:kill() again.timeout = t again:resume() end
function M.look(now)
	hurry = hurry or now or false
	if busy or not M.on then return end
	again:kill()
	local began = mp.get_time()
	if began - last < 0.5 then return later(0.5 - began + last) end
	if is and not hurry then
		-- Nobody looks through it, or somebody would see it stop.
		if not M.used or not A.rests() and began - last < 4 then return later(0.3) end
	end
	hurry, busy, last = false, true, began
	-- A film in a window of its own size comes with our glass on it.
	local glass = require('lib/glass')
	local panes, palette, as_is = glass.live and glass.same and not glass.rests and glass.places or {}, glass.palette(), plain
	mp.command_native_async({name = 'screenshot-raw', flags = A.p.pause and 'subtitles' or 'video', format = 'bgr0'}, function(ok, shot)
		busy = false
		if not M.on then return end
		local new = ok and patches(shot, panes, palette, as_is)
		if new then
			-- What is half melted now is where the next one starts.
			if is and was and melt.x < 0.99 then
				for i = 0, W * H - 1 do local a, b = was[i], is[i] for c = 1, 3 do a[c] = a[c] + (b[c] - a[c]) * melt.x end a[4] = nil end
			else was = is end
			is = new
			if was and not as_is and M.used then motion.put(melt, 0) motion.go(melt, 1, 'fade', 0.01) else motion.put(melt, 1) end
			plain_now = as_is
			A.request()
		end
		if hurry then M.look(true) elseif not A.p.pause then later(2.5) end
	end)
end
function M.start() if not M.on then M.on, last = true, -9 M.look(true) end end
function M.stop() M.on, was, is, plain, plain_now = false, nil, nil, false, false again:kill() end
-- For glass that is there already and must not change its looks: takes the colors as they are, until `done`.
function M.freeze() plain, last = true, -9 if M.on then M.look(true) else M.start() end end
function M.thaw()
	plain = false
	if plain_now then is, was, plain_now, last = nil, nil, false, -9 M.look(true) end
end
function M.ready() return is ~= nil and plain_now end
function M.has() return M.on and is ~= nil end
mp.register_event('playback-restart', function() M.look(true) end)
mp.observe_property('pause', 'bool', function() M.look() end)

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

-- In window pixels, like `draw.raw`. Only when there is a picture, see `has`.
function M.pane(x0, y0, x1, y1, r, o, palette)
	local d = A.p.dims
	local vx, vy = d.ml or 0, d.mt or 0
	local vw, vh = max(1, (d.w or A.w) - vx - (d.mr or 0)), max(1, (d.h or A.h) - vy - (d.mb or 0))
	local cw, ch = vw / W, vh / H
	-- The mean of what lies there.
	local a, b = {}, {}
	local function mean(g, out, i0, i1, j0, j1)
		local r, gr, bl, n, own = 0, 0, 0, 0, false
		for j = j0, j1 do
			for i = i0, i1 do
				local c = g[j * W + i]
				if c[4] and not own then r, gr, bl, n, own = 0, 0, 0, 0, true end
				if c[4] or not own then r, gr, bl, n = r + c[1], gr + c[2], bl + c[3], n + 1 end
			end
		end
		out[1], out[2], out[3], out[4] = r / n, gr / n, bl / n, own or nil
		return out
	end
	local function at(ax, ay, bx, by, t)
		local i0, i1 = max(0, min(W - 1, floor((ax - vx) / cw))), max(0, min(W - 1, floor((bx - vx) / cw - 0.01)))
		local j0, j1 = max(0, min(H - 1, floor((ay - vy) / ch))), max(0, min(H - 1, floor((by - vy) / ch - 0.01)))
		return color(mean(is, a, i0, max(i0, i1), j0, max(j0, j1)), was and melt.x < 1 and mean(was, b, i0, max(i0, i1), j0, max(j0, j1)), palette, t)
	end
	draw.raw(x0, y0, x1, y1, r, at(x0, y0, x1, y1, 0.5), o)
	-- Large soft pieces: each has to be blurred again whenever it moves.
	local nx, ny = max(1, floor((x1 - x0) / cw / 1.8 + 0.5)), max(1, floor((y1 - y0) / ch / 1.8 + 0.5))
	if nx * ny < 2 then return end
	local w, h = (x1 - x0) / nx, (y1 - y0) / ny
	local soft = min(w, h) * 0.28
	local round
	local straight = format('\\clip(%d,%d,%d,%d)', floor(x0 + 0.5), floor(y0 + 0.5), floor(x1 + 0.5), floor(y1 + 0.5))
	for j = 0, ny - 1 do
		for i = 0, nx - 1 do
			local px, py = x0 + i * w, y0 + j * h
			local cut = straight
			if (px - w * 0.6 < x0 + r or px + w * 1.6 > x1 - r) and (py - h * 0.6 < y0 + r or py + h * 1.6 > y1 - r) then
				round = round or format('\\clip(4,%s)', draw.path(x0, y0, x1, y1, r))
				cut = round
			end
			draw.raw(px - w * 0.3, py - h * 0.3, px + w * 1.3, py + h * 1.3, 0, at(px, py, px + w, py + h, ny > 1 and j / (ny - 1) or 0.5), o, format('\\blur%.1f%s', soft, cut))
		end
	end
end

return M
