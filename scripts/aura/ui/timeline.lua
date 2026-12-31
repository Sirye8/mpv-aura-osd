-- The line itself. The bar decides where it is: on an island of its own or in the pill.
local mp = require('mp')
local A = require('lib/app')
local motion = require('lib/motion')
local draw = require('lib/draw')
local text = require('lib/text')
local theme = require('lib/theme')
local tip = require('ui/tip')
local M = {thick = motion.new(0), over = false, drag = nil}
local max, min, abs, floor = math.max, math.min, math.abs, math.floor
local x0, x1 = 0, 1 -- in window pixels, after the last draw
local ranges, ranges_for = {}, nil

local patterns = {
	openings = {'^op ', '^op$', ' op$', '^opening', ' opening$', 'オープニング'},
	endings = {'^ed ', '^ed$', ' ed$', '^ending', ' ending$', 'エンディング'},
	intros = {'^intro$', ' intro$', '^avant$', '^prologue$'},
	outros = {'^outro$', ' outro$', '^closing$', '^closing ', '^preview$', '^pv$'},
}

-- Openings and the like, by the names of the chapters.
local function find_ranges()
	if ranges_for == A.p.chapters then return end
	ranges_for, ranges = A.p.chapters, {}
	local colors = {}
	for kind, hex in A.opt.chapter_ranges:gmatch('(%w+):(%x%x%x%x%x%x)') do colors[kind] = theme.ass(theme.rgb(hex)) end
	for i, c in ipairs(A.p.chapters) do
		local title = (c.title or ''):lower()
		for kind, list in pairs(patterns) do
			if colors[kind] then
				for _, p in ipairs(list) do
					if title:find(p) then ranges[i] = colors[kind] break end
				end
			end
		end
	end
end

function M.position() return M.drag and M.drag.at or mp.get_property_number('time-pos', 0) end

local function time_at(x) return max(0, min(1, (x - x0) / max(1, x1 - x0))) * (A.p.duration or 0) end

local function chapter_at(t)
	local name
	for _, c in ipairs(A.p.chapters) do
		if c.time <= t + 0.01 then name = c.title else break end
	end
	return name
end

local busy, waiting = false, nil
local function seek(t, exact)
	if busy and not exact then waiting = t return end
	busy = true
	mp.command_native_async({'seek', tostring(t), exact and 'absolute+exact' or 'absolute+keyframes'}, function(ok, _, why)
		if not ok then require('mp.msg').warn('seek: ' .. tostring(why)) end
		busy = false
		if waiting and M.drag then
			local next_one = waiting
			waiting = nil
			seek(next_one)
		end
	end)
end

function M.hover(x, y, top)
	if not A.p.duration then return end
	local t = M.drag and M.drag.at or time_at(x)
	local px = M.drag and x0 + (x1 - x0) * t / A.p.duration or max(x0, min(x1, x))
	tip.time(t, text.time(t), chapter_at(t), px, top)
end

function M.zone(top)
	return {
		id = 'timeline', timeline = true, top = top,
		press = function(x, y)
			if not A.p.duration then return end
			M.drag = {at = time_at(x), x = x, y = y}
			seek(M.drag.at)
		end,
		drag = function(x, y)
			local d = M.drag
			if not d then return end
			-- Further up, the same way across moves less: for finding one moment in a long film.
			local up = max(0, top - y - 30 * A.s)
			if up > 0 then
				d.at = max(0, min(A.p.duration, d.at + (x - d.x) / (x1 - x0) * A.p.duration / (1 + up / (40 * A.s))))
			else
				d.at = time_at(x)
			end
			d.x = x
			seek(d.at)
		end,
		release = function()
			local d = M.drag
			M.drag, waiting = nil, nil
			if d then seek(d.at, true) M.after = d.at end
		end,
		wheel = function(way) A.run('seek', way * A.opt.timeline_step) end,
	}
end

-- From x to x + w at height cy, on top of the glass that is there.
function M.draw(x, w, cy)
	local s, t, d = A.s, A.theme, A.p.duration
	x0, x1 = (draw.at(x, cy)), (draw.at(x + w, cy))
	local over = (A.over and A.over.timeline or M.drag) and true or false
	if over ~= M.over then
		M.over = over
		motion.go(M.thick, over and 1 or 0, 'near', 0.003)
	end
	local th = max(0, M.thick.x)
	local half = (2 + 2.2 * th) * s
	if not d or d <= 0 then
		draw.box(x, cy - half, x + w, cy + half, half, t.wash, t.track)
		return
	end
	find_ranges()
	local pos = max(0, min(d, M.position()))
	local px = x + w * pos / d
	local mx = M.over and not M.drag and max(x, min(x + w, x + w * time_at(A.mouse.x) / d)) or nil

	-- Chapters are parts of the line with a little space between them.
	local parts, last = {}, x
	local chapters = A.p.chapters
	local gap = 1.4 * s
	local color
	for i, c in ipairs(chapters) do
		local cx = x + w * max(0, min(1, c.time / d))
		if cx - last > 5 * s and x + w - cx > 3 * s then
			parts[#parts + 1] = {last, cx - gap, color}
			last = cx + gap
		end
		color = ranges[i]
	end
	parts[#parts + 1] = {last, x + w, color}
	for i, p in ipairs(parts) do
		local a, b = p[1], p[2]
		local grow = mx and mx >= a - gap and mx <= b + gap and #parts > 1 and 1.2 * s * th or 0
		local y0, y1, r = cy - half - grow, cy + half + grow, (i == 1 or i == #parts) and half + grow or 1.2 * s
		draw.box(a, y0, b, y1, r, p[3] or t.wash, p[3] and 0.45 or t.track)
		for _, c in ipairs(A.cache or {}) do
			local ca, cb = max(a, x + w * c[1] / d), min(b, x + w * c[2] / d)
			if cb - ca > 0.5 then draw.box(ca, y0, cb, y1, r, t.wash, t.track * 0.8) end
		end
		if mx and mx > a and mx > px then draw.box(max(a, px), y0, min(b, mx), y1, r, t.wash, 0.16 * th) end
		if px > a then draw.box(a, y0, min(b, px), y1, r, p[3] and p[3] or t.accent, 1) end
	end
	for _, l in ipairs({A.p.loop_a or false, A.p.loop_b or false}) do
		if l then draw.box(x + w * l / d - s, cy - 8 * s, x + w * l / d + s, cy + 8 * s, s, t.warn, 1) end
	end
	local kr = (5 + 2.6 * th - (M.drag and 1.2 or 0)) * s
	draw.circle(px, cy, kr + 1.5 * s, '000000', 0.18)
	draw.circle(px, cy, kr, 'FFFFFF', 1)
	draw.circle(px, cy, kr * (M.drag and 0.62 or 0.4) * min(1, th), t.accent, 1)
end

function M.labels()
	local d = A.p.duration
	local pos = M.position()
	if not d then return text.time(pos), '' end
	if A.opt.duration == 'total' then return text.time(pos), text.time(d) end
	return text.time(pos), '-' .. text.time(max(0, d - pos) / max(0.01, A.p.speed))
end

return M
