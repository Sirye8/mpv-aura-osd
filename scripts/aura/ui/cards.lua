-- Small cards at the lower right with something to press: skip this, undo that, yes or no. They stack upwards and
-- leave by themselves.
local mp = require('mp')
local A = require('lib/app')
local motion = require('lib/motion')
local draw = require('lib/draw')
local glass = require('lib/glass')
local text = require('lib/text')
local bar = require('ui/bar')
local volume = require('ui/volume')
local others = require('lib/others')
local link = require('lib/link')
local M = {}
local list = {}
local low, beside = motion.new(0), motion.new(0)
local max, min = math.max, math.min

local function leave(c, why)
	if c.gone then return end
	c.gone = true
	c.timer:kill()
	motion.go(c.show, 0, 'sink', 0.004)
	if c.key_name then mp.remove_key_binding('card-' .. c.key) end
	if why == 'time' and c.on_time then c.on_time() end
	A.request()
end

-- card: key, text, icon, buttons {{label, run, solid}}, time in seconds, bind (a key for the first button), draw and h for
-- cards with a picture. The same key again takes the place of the card that is there.
function M.show(card)
	local c
	for _, o in ipairs(list) do if o.key == card.key and not o.gone then c = o end end
	if c then
		c.timer:kill()
		if c.key_name then mp.remove_key_binding('card-' .. c.key) end
		for _, k in ipairs({'text', 'icon', 'buttons', 'time', 'bind', 'on_time', 'hold', 'picture'}) do c[k] = card[k] end
	else
		c = card
		c.show, c.y, c.hot = motion.new(0), motion.new(0), {}
		list[#list + 1] = c
	end
	c.since = mp.get_time()
	c.timer = mp.add_timeout(c.time or 8, function()
		-- Nothing leaves from under the pointer.
		if A.over and A.over.card == c then c.timer:resume() return end
		leave(c, 'time')
	end)
	if c.bind and c.bind ~= '' then
		c.key_name = c.bind
		mp.add_key_binding(c.bind, 'card-' .. c.key, function() M.press(c.key, 1) end)
	end
	motion.go(c.show, 1, 'emerge', 0.003)
	others.look()
	A.request()
	return c
end

function M.hide(key) for _, c in ipairs(list) do if c.key == key then leave(c) end end end
function M.has(key) for _, c in ipairs(list) do if c.key == key and not c.gone then return true end end return false end
function M.press(key, n)
	for _, c in ipairs(list) do
		if c.key == key and not c.gone then
			local b = c.buttons[n or 1]
			if not (b and b.stays) then leave(c) end
			if b and b[2] then b[2]() end
			return true
		end
	end
	return false
end
function M.any() return #list > 0 end

local function button(c, n, b, x, cy, w, h)
	local s, t = A.s, A.theme
	local m = c.hot[n]
	if not m then m = {glow = motion.new(0), press = motion.new(0)} c.hot[n] = m end
	local id = 'card-' .. c.key .. n
	local over = A.over and A.over.id == id
	if m.glow.to ~= (over and 1 or 0) then motion.go(m.glow, over and 1 or 0, 'fade') end
	local i = 2 * s * max(0, m.press.x)
	if b[3] then draw.box(x + i, cy - h / 2 + i, x + w - i, cy + h / 2 - i, h / 2, t.accent, 0.9 + 0.1 * m.glow.x)
	else draw.box(x + i, cy - h / 2 + i, x + w - i, cy + h / 2 - i, h / 2, t.wash, t.glow + 0.06 * m.glow.x) end
	draw.text(x + w / 2, cy, 5, 13.5 * s, b[1], b[3] and t.on_accent or t.ink, 1, true)
	A.zone({id = id, card = c, press = function() motion.go(m.press, 1, 'press') end, release = function(_, _, inside)
		motion.go(m.press, 0, 'bounce')
		if inside and not c.gone then M.press(c.key, n) end
	end}, x, cy - h / 2 - 4 * s, x + w, cy + h / 2 + 4 * s)
end

function M.draw()
	if #list == 0 then return end
	local s, t = A.s, A.theme
	local base = bar.on and A.h - bar.top + 10 * s or 24 * s
	-- The preview over the timeline goes first: the cards step up when it comes under them.
	local seen = require('ui/tip').box
	if seen and bar.on then
		for _, c in ipairs(list) do if not c.gone and c.w and seen[3] + 8 * s > A.w - 14 * s - c.w then base = max(base, A.h - seen[2] + 10 * s) end end
	end
	if low.to ~= base then if low.x == 0 then motion.put(low, base) else motion.go(low, base, 'panel', 0.1) end end
	local away = volume.glass.on and 64 * s or 0
	if beside.to ~= away then motion.go(beside, away, 'panel', 0.1) end
	local up = 0
	for i = #list, 1, -1 do
		local c = list[i]
		if c.gone and c.show.x <= 0.004 then
			table.remove(list, i)
			if c.picture then c.picture(true).hide() end
		end
	end
	for _, c in ipairs(list) do
		local pad, bh, size = 7 * s, 32 * s, 14 * s
		local w, h = pad, 46 * s
		local label = c.text and text.fit(c.text, size, false, min(420 * s, A.w - 220 * s)) or nil
		-- A picture can't fade, so it comes last and goes first.
		local picture = c.picture and c.picture(c.gone or c.show.x < 0.7)
		if picture then h = max(h, picture.h + 2 * pad) w = w + picture.w + 4 * s end
		local tw = label and text.width(label, size) or 0
		if c.icon and not picture then w = w + 30 * s end
		if label then w = w + tw + (c.icon and 12 or 20) * s end
		local widths = {}
		for n, b in ipairs(c.buttons or {}) do
			widths[n] = max(54 * s, text.width(b[1], 13.5 * s, true) + 28 * s)
			w = w + widths[n] + (n > 1 and 6 * s or 0)
		end
		w = w + pad
		c.w = w
		if c.y.to ~= up then if c.show.x < 0.05 then motion.put(c.y, up) else motion.go(c.y, up, 'panel', 0.1) end end
		local x, y = A.w - 14 * s - w - beside.x, A.h - low.x - c.y.x - h
		y = others.below(x, y, w, h, true)
		local v = c.show.x
		local k = v < 1 and 0.6 + 0.4 * v or 1 + 0.3 * (v - 1)
		draw.place(x + w / 2, y + h / 2, k, (1 - min(1, v)) * (w / 2 + 30 * s), 0, min(1, v * 1.5))
		glass.pane(x, y, w, h, min(h / 2, 23 * s), min(1, v * 1.5), true)
		if not c.gone then link.box(x, y, w, h) end
		if not c.gone then A.zone({id = 'card-' .. c.key, card = c}, x, y, x + w, y + h) end
		local cy = y + h / 2
		local px = x + pad
		if picture then
			local ax, ay = draw.at(px, y + (h - picture.h) / 2)
			picture.draw(ax, ay, draw.scale())
			px = px + picture.w + 4 * s
		elseif c.icon then draw.icon(c.icon, px + 17 * s, cy, 19 * s, t.ink, 0.95) px = px + 30 * s end
		if label then draw.text(px + (c.icon and 4 or 10) * s, cy, 4, size, label, t.ink, 1) px = px + tw + (c.icon and 12 or 20) * s end
		for n, b in ipairs(c.buttons or {}) do
			button(c, n, b, px, cy, widths[n], bh)
			px = px + widths[n] + 6 * s
		end
		draw.home()
		if not c.gone then up = up + h + 8 * s end
	end
end

return M
