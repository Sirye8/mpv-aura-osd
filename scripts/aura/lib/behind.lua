-- Glass that is drawn here and not by the shader, for the moment in which a screenshot is saved. The finished picture is
-- taken once, and soft patches of its colors are put where the glass is.
local mp = require('mp')
local A = require('lib/app')
local draw = require('lib/draw')
local bytes = require('lib/bytes')
local M = {on = false}
local max, min, floor, format = math.max, math.min, math.floor, string.format
local W, H = 48, 27
local is -- the colors
local tries = 0

local function patches(shot, panes)
	if not shot or not shot.data or shot.w < 64 or shot.h < 64 then return end
	local src = bytes.of(shot.data)
	local rough, soft = {}, {}
	local cw, ch = shot.w / W, shot.h / H
	local n = bytes.fast and 6 or 3
	for y = 0, H - 1 do
		for x = 0, W - 1 do
			local b, g, r, k = 0, 0, 0, 0
			local gb, gg, gr, on_glass = 0, 0, 0, 0
			for j = 0, n - 1 do
				local py = floor((y + (j + 0.5) / n) * ch)
				local line = py * shot.stride
				for i = 0, n - 1 do
					local px = floor((x + (i + 0.5) / n) * cw)
					local at = line + px * 4
					local b1, g1, r1 = src[at], src[at + 1], src[at + 2]
					b, g, r, k = b + b1, g + g1, r + r1, k + 1
					for _, p in ipairs(panes) do
						if px >= p[1] and px < p[3] and py >= p[2] and py < p[4] then
							gr, gg, gb, on_glass = gr + r1, gg + g1, gb + b1, on_glass + 1
							break
						end
					end
				end
			end
			-- What is seen of the glass is already what it has to look like.
			rough[y * W + x] = on_glass > 0 and {gr / on_glass / 255, gg / on_glass / 255, gb / on_glass / 255, true} or {r / k / 255, g / k / 255, b / k / 255}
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

function M.freeze()
	local glass = require('lib/glass')
	M.on, tries = true, tries + 1
	local mine = tries
	mp.command_native_async({name = 'screenshot-raw', flags = 'video', format = 'bgr0'}, function(ok, shot)
		if not M.on or mine ~= tries then return end
		is = ok and patches(shot, glass.places) or is
		A.request()
	end)
end
function M.thaw() M.on, is = false, nil end
function M.ready() return is ~= nil end

local function color(c, palette, t)
	local r, g, b = c[1], c[2], c[3]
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

-- In window pixels, like `draw.raw`. Only when it is ready.
function M.pane(x0, y0, x1, y1, r, o, palette)
	local d = A.p.dims
	local vx, vy = d.ml or 0, d.mt or 0
	local vw, vh = max(1, (d.w or A.w) - vx - (d.mr or 0)), max(1, (d.h or A.h) - vy - (d.mb or 0))
	local cw, ch = vw / W, vh / H
	-- The mean of what lies there.
	local a = {}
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
		return color(mean(is, a, i0, max(i0, i1), j0, max(j0, j1)), palette, t)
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
