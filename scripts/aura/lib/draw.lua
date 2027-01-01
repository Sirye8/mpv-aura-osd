-- Builds the one ASS text the interface is made of. Everything goes through a transform, so a whole piece of
-- glass can grow, lean or give way together with what lies on it.
local text = require('lib/text')
local icons = require('lib/icons')
local M = {font = 'Aura Inter'}
local out, n = {}, 0
local tx, ty, k, opacity, clip = 0, 0, 1, 1, ''
local format, floor, min, max = string.format, math.floor, math.min, math.max

function M.start() n, tx, ty, k, opacity, clip = 0, 0, 0, 1, 1, '' end
function M.finish()
	for i = #out, n + 1, -1 do out[i] = nil end
	return table.concat(out, '\n')
end

-- Scales by `scale` around cx, cy and moves by dx, dy.
function M.place(cx, cy, scale, dx, dy, alpha)
	k, tx, ty, opacity = scale, cx - cx * scale + dx, cy - cy * scale + dy, alpha or 1
end
function M.home() tx, ty, k, opacity = 0, 0, 1, 1 end
function M.at(x, y) return x * k + tx, y * k + ty end
function M.scale() return k end

local function hex(a) return format('%02X', floor((1 - max(0, min(1, a * opacity))) * 255 + 0.5)) end
local function add(s) n = n + 1 out[n] = s end

-- Drawings are in eighths of a pixel.
local function round_path(x0, y0, x1, y1, r)
	x0, y0, x1, y1, r = x0 * 8, y0 * 8, x1 * 8, y1 * 8, r * 8
	r = max(0, min(r, (x1 - x0) / 2, (y1 - y0) / 2))
	if r < 4 then return format('m %d %d l %d %d %d %d %d %d', x0, y0, x1, y0, x1, y1, x0, y1) end
	local c = r * 0.4477
	return format('m %d %d l %d %d b %d %d %d %d %d %d l %d %d b %d %d %d %d %d %d l %d %d b %d %d %d %d %d %d l %d %d b %d %d %d %d %d %d',
		x0 + r, y0, x1 - r, y0, x1 - c, y0, x1, y0 + c, x1, y0 + r, x1, y1 - r, x1, y1 - c, x1 - c, y1, x1 - r, y1,
		x0 + r, y1, x0 + c, y1, x0, y1 - c, x0, y1 - r, x0, y0 + r, x0, y0 + c, x0 + c, y0, x0 + r, y0)
end

local function shape(x0, y0, x1, y1, r, color, alpha, extra)
	add(format('{\\r\\an7\\pos(0,0)\\bord0\\shad0\\blur0%s%s\\1c&H%s&\\1a&H%s&\\p4}%s', extra or '', clip, color, hex(alpha), round_path(x0, y0, x1, y1, r)))
end

function M.box(x0, y0, x1, y1, r, color, alpha, extra)
	if alpha <= 0.002 or x1 - x0 < 0.05 or y1 - y0 < 0.05 then return end
	shape(x0 * k + tx, y0 * k + ty, x1 * k + tx, y1 * k + ty, r * k, color, alpha, extra)
end
function M.circle(x, y, r, color, alpha) M.box(x - r, y - r, x + r, y + r, r, color, alpha) end

-- A rectangle without anything around it, for large grounds, and a way to add what was made before.
function M.plain(x0, y0, x1, y1, color, alpha)
	return format('{\\r\\an7\\pos(0,0)\\bord0\\shad0\\1c&H%s&\\1a&H%02X&\\p1}m %d %d l %d %d %d %d %d %d', color, floor((1 - alpha) * 255 + 0.5), x0, y0, x1, y0, x1, y1, x0, y1)
end
function M.verbatim(s) add(s) end

-- A soft curve through points, filled down to y.
function M.hills(x0, x1, y, points, color, alpha)
	local function p(px, py) return floor((px * k + tx) * 8), floor((py * k + ty) * 8) end
	local sx, sy = p(x0, y)
	local parts = {format('m %d %d l %d %d', sx, sy, p(x0, points[1][2]))}
	local lx, ly = x0, points[1][2]
	for _, q in ipairs(points) do
		local a, b = p((lx + q[1]) / 2, ly)
		local c, d = p((lx + q[1]) / 2, q[2])
		local e, f = p(q[1], q[2])
		parts[#parts + 1] = format('b %d %d %d %d %d %d', a, b, c, d, e, f)
		lx, ly = q[1], q[2]
	end
	local a, b = p(x1, ly)
	local c, d = p(x1, y)
	parts[#parts + 1] = format('l %d %d %d %d', a, b, c, d)
	add(format('{\\r\\an7\\pos(0,0)\\bord0\\shad0\\blur0%s\\1c&H%s&\\1a&H%s&\\p4}%s', clip, color, hex(alpha), table.concat(parts, ' ')))
end

-- In pixels of the window, whatever the transform is.
function M.raw(x0, y0, x1, y1, r, color, alpha, extra) shape(x0, y0, x1, y1, r, color, alpha, extra) end

function M.clip(x0, y0, x1, y1, r)
	if not x0 then clip = '' return end
	x0, y0, x1, y1 = x0 * k + tx, y0 * k + ty, x1 * k + tx, y1 * k + ty
	clip = r and format('\\clip(4,%s)', round_path(x0, y0, x1, y1, r * k)) or format('\\clip(%d,%d,%d,%d)', x0, y0, x1 + 0.5, y1 + 0.5)
end

function M.text(x, y, an, size, s, color, alpha, bold)
	if alpha <= 0.002 or s == '' then return end
	add(format('{\\r\\an%d\\pos(%.2f,%.2f)\\bord0\\shad0\\blur0\\q2\\fn%s\\fs%.2f\\b%d%s\\1c&H%s&\\1a&H%s&}%s',
		an, x * k + tx, y * k + ty, M.font, size * k, bold and 1 or 0, clip, color, hex(alpha), text.escape(s)))
end

function M.icon(name, x, y, size, color, alpha, turn)
	if alpha <= 0.002 then return end
	add(format('{\\r\\an5\\pos(%.2f,%.2f)\\bord0\\shad0\\blur0\\q2\\fnAura Icons\\fs%.2f\\b0%s%s\\1c&H%s&\\1a&H%s&}%s',
		x * k + tx, y * k + ty, size * k, turn and format('\\frz%.1f', -turn) or '', clip, color, hex(alpha), icons[name]))
end

return M
