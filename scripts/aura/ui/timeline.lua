-- The line itself. The bar decides where it is: on an island of its own or in the pill.
local mp = require('mp')
local A = require('lib/app')
local motion = require('lib/motion')
local draw = require('lib/draw')
local text = require('lib/text')
local theme = require('lib/theme')
local skips = require('lib/skips')
local watch = require('lib/watch')
local tip = require('ui/tip')
local clips = require('lib/clips')
local M = {thick = motion.new(0), over = false, drag = nil}
local max, min, abs, floor = math.max, math.min, math.abs, math.floor
local x0, x1 = 0, 1 -- in window pixels, after the last draw
local ranges, ranges_for, ranges_opt = {}, nil, nil
local swell = motion.new(1)

local group = {opening = 'openings', ending = 'endings', intro = 'intros', recap = 'recaps', preview = 'previews', sponsor = 'sponsors'}

-- Openings and the like, each in its color.
local function find_ranges()
	if ranges_for == skips.version and ranges_opt == A.opt.chapter_ranges then return end
	ranges_for, ranges_opt, ranges = skips.version, A.opt.chapter_ranges, {}
	local colors = {}
	for _, list in ipairs({require('lib/config').default('chapter_ranges') or '', A.opt.chapter_ranges}) do
		for kind, hex in list:gmatch('(%w+):(%w+)') do colors[kind] = hex:match('^%x%x%x%x%x%x$') and theme.ass(theme.rgb(hex)) or nil end
	end
	for _, seg in ipairs(skips.list) do
		local c = colors[group[seg.kind]]
		if c then ranges[#ranges + 1] = {seg.from, seg.to, c} end
	end
end

function M.position() return M.drag and M.drag.at or A.position() end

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
	local label = chapter_at(t)
	for _, m in ipairs(watch.marks) do if abs(m.t - t) < A.p.duration * 5 * A.s / max(1, x1 - x0) then label = m.name or 'Bookmark' end end
	tip.time(t, text.time(t), label, px, top)
end

function M.zone(top)
	return {
		id = 'timeline', timeline = true, top = top,
		press = function(x, y)
			if not A.p.duration then return end
			M.drag = {at = time_at(x), x = x, y = y}
			-- The ends of a clip can be taken hold of.
			if clips.a then
				local function far(t) return abs(x0 + (x1 - x0) * t / A.p.duration - x) end
				local near = far(clips.b) <= far(clips.a) and 'b' or 'a'
				if far(clips[near]) < 9 * A.s then M.drag.clip = near end
			end
			seek(M.drag.at)
		end,
		drag = function(x, y)
			local d = M.drag
			if not d or not A.p.duration then return end
			-- Further up, the same way across moves less: for finding one moment in a long film.
			local up = max(0, top - y - 30 * A.s)
			if up > 0 then
				d.at = max(0, min(A.p.duration, d.at + (x - d.x) / (x1 - x0) * A.p.duration / (1 + up / (40 * A.s))))
			else
				d.at = time_at(x)
			end
			d.x = x
			if d.clip and clips.a then clips.set(d.clip, d.at) end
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

-- How thick half of the line is, and what it gains under the pointer.
local sizes = {thin = {1.1, 1.9}, normal = {2, 2.2}, thick = {5, 1.6}, wavy = {1.9, 0.6}, liquid = {6.5, 1}}
-- A style in numbers, so that one can turn into another.
function M.shape(style)
	local z = sizes[style] or sizes.normal
	return {half = z[1], grow = z[2], wave = style == 'wavy' and 1 or 0, liquid = style == 'liquid' and 1 or 0, knob = (style == 'thick' or style == 'liquid') and 0.9 or 1}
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
	local look = A.look
	local style = look.wave > 0.01 and look.wave >= look.liquid and 'wavy' or look.liquid > 0.01 and 'liquid'
	local half = (look.half + look.grow * th) * s
	if not d or d <= 0 then
		draw.box(x, cy - half, x + w, cy + half, half, t.wash, t.track)
		return
	end
	find_ranges()
	-- What people replay most, as hills on the line.
	if watch.heat and A.opt.most_replayed then
		local h = (7 + 5 * th) * s
		local points = {}
		for i, p in ipairs(watch.heat) do points[i] = {x + w * p[1] / d, cy - half - 1.5 * s - h * p[2]} end
		draw.hills(x, x + w, cy - half - 1.5 * s, points, t.ink, 0.2 + 0.12 * th)
	end
	local pos = max(0, min(d, M.position()))
	local px = x + w * pos / d
	local mx = M.over and not M.drag and max(x, min(x + w, x + w * time_at(A.mouse.x) / d)) or nil

	-- Chapters are parts of the line with a little space between them.
	local parts, last = {}, x
	local chapters = A.p.chapters
	local gap = 1.4 * s
	for _, c in ipairs(chapters) do
		local cx = x + w * max(0, min(1, c.time / d))
		if cx - last > 5 * s and x + w - cx > 3 * s then
			parts[#parts + 1] = {last, cx - gap}
			last = cx + gap
		end
	end
	parts[#parts + 1] = {last, x + w}
	for i, p in ipairs(parts) do
		local a, b = p[1], p[2]
		local grow = mx and mx >= a - gap and mx <= b + gap and #parts > 1 and 1.2 * s * th or 0
		local y0, y1, r = cy - half - grow, cy + half + grow, (i == 1 or i == #parts) and half + grow or 1.2 * s
		draw.box(a, y0, b, y1, r, t.wash, t.track)
		for _, c in ipairs(A.cache or {}) do
			local ca, cb = max(a, x + w * c[1] / d), min(b, x + w * c[2] / d)
			if cb - ca > 0.5 then draw.box(ca, y0, cb, y1, r, t.wash, t.track * 0.8) end
		end
		if mx and mx > a and mx > px then draw.box(max(a, px), y0, min(b, mx), y1, r, t.wash, 0.16 * th) end
		if px > a then
			if style then
				if i == 1 then
					local now = mp.get_time()
					local calm = A.p.pause or M.drag
					-- It flattens when nothing plays.
					motion.go(swell, calm and 0 or 1, 'follow', 0.01)
					A.living = A.living or not calm
					if style == 'wavy' then
						local points, high = {}, 3.4 * s * swell.x * look.wave
						local step = max(2, 2.5 * s)
						local at = x
						while true do
							local fade = min(1, (at - x) / (12 * s), (px - at) / (12 * s))
							points[#points + 1] = {at, cy + math.sin((at - x) / (6.2 * s) - now * 5) * high * max(0, fade)}
							if at >= px then break end
							at = min(px, at + step)
						end
						draw.ribbon(points, half, t.accent, 1)
					else
						draw.clip(x, y0, x + w, y1, half)
						for n = 1, 2 do
							local parts2, lean = {}, (M.drag and 0 or 1) * 2.6 * s * swell.x * look.liquid
							for j = 0, 8 do
								local v = j / 8
								parts2[#parts2 + 1] = {px + (n == 1 and 3 * s or 0) + lean * math.sin(v * 5 + now * (n == 1 and 3.1 or 4.3) + n * 2), y0 + (y1 - y0) * v}
							end
							draw.fill_left(x, parts2, t.accent, n == 1 and 0.45 or 1)
						end
						draw.clip()
					end
				end
			else draw.box(a, y0, min(b, px), y1, r, t.accent, 1) end
		end
		for _, g in ipairs(ranges) do
			local ga, gb = max(a, x + w * g[1] / d), min(b, x + w * g[2] / d)
			if gb - ga > 0.5 then
				local gr = (ga <= a + 1 or gb >= b - 1) and r or 1.2 * s
				draw.box(ga, y0, gb, y1, gr, g[3], 0.5)
				if px > ga then draw.box(ga, y0, min(gb, px), y1, gr, g[3], 1) end
			end
		end
	end
	for _, m in ipairs(watch.marks) do
		local bx = x + w * m.t / d
		draw.circle(bx, cy - half - 4.5 * s, 2.4 * s, t.ink, 0.95)
	end
	for _, l in ipairs({A.p.loop_a or false, A.p.loop_b or false}) do
		if l then draw.box(x + w * l / d - s, cy - 8 * s, x + w * l / d + s, cy + 8 * s, s, t.warn, 1) end
	end
	if clips.a then
		local ca, cb = x + w * clips.a / d, x + w * clips.b / d
		draw.box(ca, cy - 6 * s, cb, cy + 6 * s, 3 * s, t.warn, 0.35)
		for _, cx in ipairs({ca, cb}) do draw.box(cx - 2.5 * s, cy - 9 * s, cx + 2.5 * s, cy + 9 * s, 2.5 * s, t.warn, 1) end
	end
	-- A full line of liquid needs no knob until someone comes near.
	local knob = (look.knob + (1 - look.knob) * th) * (1 - look.liquid * (1 - min(1, th * 3)))
	if knob < 0.05 then return end
	local kr = knob * (5 + 2.6 * th - (M.drag and 1.2 or 0)) * s
	draw.circle(px, cy, kr + 1.5 * s, '000000', 0.18)
	draw.circle(px, cy, kr, 'FFFFFF', 1)
	draw.circle(px, cy, kr * (M.drag and 0.62 or 0.4) * min(1, th), t.accent, 1)
end

-- What the clock says so many seconds from now, the way the system writes it.
function M.clock(left)
	local s = os.date(A.opt.clock == '12' and '%I:%M %p' or '%H:%M', os.time() + floor((left or 0) + 0.5))
	return (s:gsub('^0(%d:%d%d [AP])', '%1'))
end

function M.labels()
	local d = A.p.duration
	local pos = M.position()
	if not d then return text.time(pos), '' end
	if A.opt.duration == 'total' then return text.time(pos), text.time(d) end
	local left = max(0, d - pos) / max(0.01, A.p.speed)
	if A.opt.duration == 'finish' then return text.time(pos), M.clock(left) end
	return text.time(pos), '-' .. text.time(left)
end

return M
