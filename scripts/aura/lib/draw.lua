-- Builds the one ASS text the interface is made of. Everything goes through a transform, so a whole piece of
-- glass can grow, lean or give way together with what lies on it.
local text = require('lib/text')
local icons = require('lib/icons')
local M = {font = 'Aura Inter'}
local out, n = {}, 0
local tx, ty, k, opacity, clip = 0, 0, 1, 1, ''
local format, floor, min, max = string.format, math.floor, math.min, math.max

-- What lies under all glass is not drawn where glass comes to be: words would shine through it. The places are only known
-- at the end, and are put in then.
local UNDER, under, marked, covers = '@U', false, {}, {}
function M.start() n, tx, ty, k, opacity, clip, under, marked, covers = 0, 0, 0, 1, 1, '', false, {}, {} end
function M.under(on) under = on clip = on and '\\iclip(4,' .. UNDER .. ')' or '' end
function M.covers(x0, y0, x1, y1, r) covers[#covers + 1] = M.path(x0, y0, x1, y1, r) end
-- Not where the cover of the song is, nor under glass.
function M.around(path) return '\\iclip(4,' .. path .. ' ' .. UNDER .. ')' end
function M.finish()
	if #marked > 0 then
		local all = table.concat(covers, ' ')
		for _, i in ipairs(marked) do
			out[i] = #covers == 0 and out[i]:gsub('\\iclip%(4,@U%)', ''):gsub(UNDER, '') or out[i]:gsub(UNDER, all)
		end
	end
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

-- How much there is of all but the glass.
M.seen = 1
local function hex(a) return format('%02X', floor((1 - max(0, min(1, a * opacity * M.seen))) * 255 + 0.5)) end
local function add(s)
	n = n + 1
	out[n] = s
	if under then marked[#marked + 1] = n end
end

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

M.path = round_path
local function shape(x0, y0, x1, y1, r, color, alpha, extra)
	add(format('{\\r\\an7\\pos(0,0)\\bord0\\shad0\\blur0%s%s\\1c&H%s&\\1a&H%s&\\p4}%s', extra or '', clip, color, hex(alpha), round_path(x0, y0, x1, y1, r)))
end

function M.box(x0, y0, x1, y1, r, color, alpha, extra)
	if alpha <= 0.002 or x1 - x0 < 0.05 or y1 - y0 < 0.05 then return end
	shape(x0 * k + tx, y0 * k + ty, x1 * k + tx, y1 * k + ty, r * k, color, alpha, extra)
end
function M.circle(x, y, r, color, alpha) M.box(x - r, y - r, x + r, y + r, r, color, alpha) end

-- Words straight on the picture, with a soft edge so that they can be read on anything.
function M.words(x, y, an, size, s, color, alpha)
	add(format('{\\r\\an%d\\pos(%.2f,%.2f)\\bord%.1f\\shad0\\blur%.1f\\q2\\fn%s\\fs%.2f\\b1\\1c&H%s&\\3c&H000000&\\1a&H%s&\\3a&H%s&}%s',
		an, x * k + tx, y * k + ty, size * 0.09, size * 0.12, M.font, size * k, color, hex(alpha), hex(alpha * 0.55), text.escape(s)))
end
-- The whole window but a circle.
function M.hole(w, h, x, y, r, color)
	local c, n = {}, 144
	for i = 0, n do local a = i / n * 2 * math.pi c[#c + 1] = format('%d %d', (x + math.cos(a) * r) * 8, (y + math.sin(a) * r) * 8) end
	add(format('{\\r\\an7\\pos(0,0)\\bord0\\shad0\\1c&H%s&\\1a&H00&\\iclip(4,m %s l %s)\\p1}m 0 0 l %d 0 %d %d 0 %d', color, c[1], table.concat(c, ' ', 2), w, w, h, h))
end

-- A rectangle without anything around it, for large grounds, and a way to add what was made before.
function M.plain(x0, y0, x1, y1, color, alpha)
	return format('{\\r\\an7\\pos(0,0)\\bord0\\shad0\\1c&H%s&\\1a&H%02X&\\p1}m %d %d l %d %d %d %d %d %d', color, floor((1 - alpha) * 255 + 0.5), x0, y0, x1, y0, x1, y1, x0, y1)
end
-- The same with an edge that melts into what is around it.
function M.patch(x0, y0, x1, y1, soft, color)
	return format('{\\r\\an7\\pos(%d,%d)\\bord0\\shad0\\blur%.1f\\1c&H%s&\\1a&H00&\\p1}m 0 0 l %d 0 %d %d 0 %d', x0, y0, min(100, soft), color, x1 - x0, x1 - x0, y1 - y0, y1 - y0)
end
function M.verbatim(s) add(s) end

-- A band along points, `half` thick to each side.
function M.ribbon(points, half, color, alpha)
	if #points < 2 then return end
	local parts = {}
	local function put(x, y, first) parts[#parts + 1] = format(first and 'm %d %d l' or '%d %d', floor((x * k + tx) * 8), floor((y * k + ty) * 8)) end
	for i, p in ipairs(points) do put(p[1], p[2] - half, i == 1) end
	for i = #points, 1, -1 do put(points[i][1], points[i][2] + half) end
	add(format('{\\r\\an7\\pos(0,0)\\bord0\\shad0\\blur0%s\\1c&H%s&\\1a&H%s&\\p4}%s', clip, color, hex(alpha), table.concat(parts, ' ')))
end

-- Everything from x to an edge that goes through points from top to bottom.
function M.fill_left(x, points, color, alpha)
	local parts = {format('m %d %d l', floor((x * k + tx) * 8), floor((points[1][2] * k + ty) * 8))}
	for _, p in ipairs(points) do parts[#parts + 1] = format('%d %d', floor((p[1] * k + tx) * 8), floor((p[2] * k + ty) * 8)) end
	parts[#parts + 1] = format('%d %d', floor((x * k + tx) * 8), floor((points[#points][2] * k + ty) * 8))
	add(format('{\\r\\an7\\pos(0,0)\\bord0\\shad0\\blur0%s\\1c&H%s&\\1a&H%s&\\p4}%s', clip, color, hex(alpha), table.concat(parts, ' ')))
end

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

-- A closed soft shape through points.
function M.round_through(points, color, alpha, extra)
	local n, parts = #points, {}
	local function p(i) local q = points[(i - 1) % n + 1] return (q[1] * k + tx) * 8, (q[2] * k + ty) * 8 end
	local x, y = p(1)
	parts[1] = format('m %d %d b', floor(x), floor(y))
	for i = 1, n do
		local ax, ay = p(i - 1)
		local bx, by = p(i)
		local cx, cy = p(i + 1)
		local dx, dy = p(i + 2)
		parts[#parts + 1] = format('%d %d %d %d %d %d', floor(bx + (cx - ax) / 6), floor(by + (cy - ay) / 6), floor(cx - (dx - bx) / 6), floor(cy - (dy - by) / 6), floor(cx), floor(cy))
	end
	add(format('{\\r\\an7\\pos(0,0)\\bord0\\shad0\\blur0%s\\1c&H%s&\\1a&H%s&\\p4}%s', extra or '', color, hex(alpha), table.concat(parts, ' ')))
end
-- One line of bold words, each {words, alpha}.
function M.parts(x, y, size, list, color)
	local parts = {}
	for i, p in ipairs(list) do parts[i] = format('{\\1a&H%s&}%s', hex(p[2]), text.escape(p[1])) end
	add(format('{\\r\\an4\\pos(%.2f,%.2f)\\bord0\\shad0\\blur0\\q2\\fn%s\\fs%.2f\\b1%s\\1c&H%s&}%s', x * k + tx, y * k + ty, M.font, size * k, clip, color, table.concat(parts)))
end

-- In pixels of the window, whatever the transform is.
function M.raw(x0, y0, x1, y1, r, color, alpha, extra)
	local was, seen = clip, M.seen
	M.seen = 1
	if extra and extra:find('clip', 1, true) then clip = '' end
	shape(x0, y0, x1, y1, r, color, alpha, extra)
	clip, M.seen = was, seen
end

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
