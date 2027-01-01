-- The pill that comes up by itself to say what has just changed.
local mp = require('mp')
local A = require('lib/app')
local motion = require('lib/motion')
local draw = require('lib/draw')
local glass = require('lib/glass')
local text = require('lib/text')
local bar = require('ui/bar')
local volume = require('ui/volume')
local top = require('ui/top')
local menu = require('ui/menu')
local others = require('lib/others')
local M = {}
local show, width, height, up, swap, pop = motion.new(0), motion.new(0), motion.new(0), motion.new(0), motion.new(1), motion.new(0)
local now, before
local max, min, floor = math.max, math.min, math.floor

local timer = mp.add_timeout(1, function()
	if now and now.stay and now.stay() then M.timer:resume() return end
	motion.go(show, 0, 'sink', 0.003)
	A.request()
end)
timer:kill()
M.timer = timer

local function line(x, y, w, v, color)
	local s, t = A.s, A.theme
	draw.box(x, y - 2.5 * s, x + w, y + 2.5 * s, 2.5 * s, t.wash, t.track)
	draw.box(x, y - 2.5 * s, x + max(5 * s, w * min(1, v)), y + 2.5 * s, 2.5 * s, color or t.accent, 1)
end

-- Each kind says how wide it is and draws itself. Values are read while drawing, so a held key only moves the bar.
local kinds = {
	volume = function()
		local s = A.s
		return 236 * s, function(x, cy, w)
			local t = A.theme
			draw.icon(volume.icon(), x + 24 * s, cy, 20 * s, t.ink, 1)
			line(x + 44 * s, cy, w - 104 * s, M.level.x, A.p.mute and t.ink or A.p.volume > 100 and t.warn or t.accent)
			draw.text(x + w - 18 * s, cy, 6, 14 * s, A.p.mute and 'Off' or tostring(floor(A.p.volume + 0.5)), t.ink, 1, true)
		end
	end,
	seek = function()
		local s = A.s
		return 290 * s, function(x, cy, w)
			local t, d = A.theme, A.p.duration
			local pos = A.position()
			local a, b = text.time(pos), d and text.time(d) or ''
			local size = 13.5 * s
			draw.text(x + 18 * s, cy, 4, size, a, t.ink, 1, true)
			draw.text(x + w - 18 * s, cy, 6, size, b, t.ink, t.dim)
			local x0, x1 = x + 30 * s + text.width(a, size, true), x + w - 30 * s - text.width(b, size)
			if d and d > 0 then line(x0, cy, x1 - x0, pos / d) end
		end
	end,
	-- Something between two ends, which fills from the middle when that is where it starts.
	level = function(name, v, low, high, label)
		local s = A.s
		local nw = text.width(name, 14 * s)
		v = (v - low) / (high - low)
		if now and now.level and show.x > 0.05 then motion.go(M.other, v, 'follow', 0.001) else motion.put(M.other, v) end
		return nw + 210 * s, function(x, cy, w)
			local t = A.theme
			draw.text(x + 18 * s, cy, 4, 14 * s, name, t.ink, t.dim)
			local x0, full = x + nw + 32 * s, w - nw - 92 * s
			if low < 0 then
				draw.box(x0, cy - 2.5 * s, x0 + full, cy + 2.5 * s, 2.5 * s, t.wash, t.track)
				local a, b = x0 + full * min(0.5, M.other.x), x0 + full * max(0.5, M.other.x)
				draw.box(a - s, cy - 2.5 * s, b + s, cy + 2.5 * s, 2.5 * s, t.accent, 1)
			else line(x0, cy, full, M.other.x) end
			draw.text(x + w - 18 * s, cy, 6, 14 * s, label, t.ink, 1, true)
		end, nil, true
	end,
	lines = function(list)
		local s, size = A.s, 13.5 * A.s
		local most, w = max(3, floor((A.h - 60 * s) / (20 * s))), 0
		local shown = {}
		for i, l in ipairs(list) do
			if i > most then shown[most] = '…' break end
			shown[i] = text.fit(l, size, false, A.w * 0.7)
			w = max(w, text.width(shown[i], size))
		end
		local h = #shown * 20 * s + 22 * s
		return w + 36 * s, function(x, cy)
			for i, l in ipairs(shown) do draw.text(x + 18 * s, cy - h / 2 + 11 * s + (i - 0.5) * 20 * s, 4, size, l, A.theme.ink, 1) end
		end, h
	end,
	pause = function()
		local s = A.s
		return 48 * s, function(x, cy, w) draw.icon(A.p.pause and 'pause' or 'play', x + w / 2, cy, 22 * s * (1 + 0.3 * pop.x), A.theme.ink, 1) end
	end,
	message = function(icon, label, value)
		local s = A.s
		local size = 14 * s
		label = text.fit(label, size, not value, min(460 * s, A.w - 120 * s))
		local lw = text.width(label, size, not value)
		value = value and text.fit(value, size, true, max(60 * s, min(460 * s, A.w - 120 * s - lw)))
		local vw = value and text.width(value, size, true) + 8 * s or 0
		local ix = icon and 28 * s or 0
		return lw + vw + ix + 36 * s, function(x, cy)
			local t = A.theme
			if icon then draw.icon(icon, x + 27 * s, cy, 20 * s, t.ink, 1) end
			draw.text(x + 18 * s + ix, cy, 4, size, label, t.ink, value and t.dim or 1, not value)
			if value then draw.text(x + 18 * s + ix + lw + 8 * s, cy, 4, size, value, t.ink, 1, true) end
		end
	end,
}
M.level, M.other = motion.new(0), motion.new(0)

-- `key` tells whether this is the same thing again; then nothing is swapped, only kept longer.
function M.say(kind, key, duration, ...)
	if not A.opt.event_pill or A.w <= 0 then return end
	if kind == 'volume' then
		local v = A.p.volume / max(100, A.p.volume_max)
		if show.x < 0.05 then motion.put(M.level, v) else motion.go(M.level, v, 'follow', 0.001) end
	end
	local w, paint, h, level = kinds[kind](...)
	if not now or now.key ~= key or show.to == 0 then
		if now and show.x > 0.2 then
			before = now
			motion.put(swap, 0)
			motion.go(swap, 1, 'fade')
		else
			before = nil
			motion.put(swap, 1)
			motion.put(width, w)
			motion.put(height, h or 44 * A.s)
		end
	else
		motion.kick(pop, 6, 'bounce')
	end
	now = {key = key, paint = paint, level = level}
	motion.go(width, w, 'panel', 0.1)
	motion.go(height, h or 44 * A.s, 'panel', 0.1)
	motion.go(show, 1, 'near', 0.002)
	timer:kill()
	timer.timeout = duration or A.opt.event_duration
	timer:resume()
	others.look()
	A.request()
end
function M.visible() return show.x > 0.01 end

function M.hide()
	timer:kill()
	motion.go(show, 0, 'sink', 0.003)
end

function M.draw()
	local v = show.x
	if v <= 0.003 or not now then return end
	local s = A.s
	local h, w = max(44 * s, height.x), max(44 * s, width.x)
	-- Next to the bar or the title while they are there.
	local low = A.opt.event_pill_position == 'bottom'
	local lift = low and (bar.on and A.h - bar.top + 10 * s or 22 * s) or (top.buttons.on and 66 * s or 18 * s)
	local top_y = low and A.h - lift - h or lift
	local free = others.below((A.w - w) / 2, top_y, w, h, low)
	-- Rather on top of it than off the screen.
	if free ~= top_y and free > 14 * s and free + h < A.h - 14 * s then lift = low and A.h - free - h or free end
	if up.to ~= lift then
		if v < 0.1 then motion.put(up, lift) else motion.go(up, lift, 'panel', 0.1) end
	end
	local x, y = (A.w - w) / 2, low and A.h - up.x - h or up.x
	-- Words on one glass would show through the other.
	local b = menu.visible() and menu.box
	if b and x < b[3] and x + w > b[1] and y < b[4] + 8 * s and y + h > b[2] - 8 * s then return end
	local cx, cy, dy = x + w / 2, y + h / 2, (1 - v) * (up.x + h + 14 * s) * (low and 1 or -1)
	local k = v < 1 and 0.4 + 0.6 * v or 1 + 0.5 * (v - 1)
	draw.place(cx, cy, k, 0, dy)
	local r = min(h / 2, 22 * s)
	glass.pane(x, y, w, h, r, 1)
	draw.clip(x, y, x + w, y + h, r)
	if before and swap.x < 0.98 then
		draw.place(cx, cy, k, 0, dy, 1 - min(1, swap.x * 1.6))
		before.paint(x, cy, w)
	end
	draw.place(cx, cy, k, 0, dy, swap.x)
	now.paint(x, cy, w)
	draw.clip()
	draw.home()
end

return M
