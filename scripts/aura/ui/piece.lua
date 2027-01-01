-- A piece of glass at an edge of the window, and the buttons on it.
local A = require('lib/app')
local motion = require('lib/motion')
local draw = require('lib/draw')
local glass = require('lib/glass')
local M = {}
M.__index = M
local max, min, abs, exp = math.max, math.min, math.abs, math.exp

function M.new(edge)
	return setmetatable({edge = edge, on = false, show = motion.new(0), press = motion.new(1), lx = motion.new(0), ly = motion.new(0), buttons = {}}, M)
end

-- `x` is where the pointer is: what is close to it sets out first and swings the most.
function M:set(on, x)
	if self.on == on then return end
	self.on = on
	local far = x and self.x and max(0, abs(x - (self.x + self.w / 2)) - self.w / 2) / A.s or 0
	if on then
		-- What stands at the bottom belongs together, so that comes with the same swing everywhere.
		motion.go(self.show, 1, far < 40 and self.edge ~= 'bottom' and 'near' or 'emerge', 0.002, self.edge ~= 'bottom' and min(far / 8, 90) / 1000 or 0)
	else
		motion.go(self.show, 0, 'sink', 0.002)
		motion.go(self.lx, 0, 'follow', 0.05)
		motion.go(self.ly, 0, 'follow', 0.05)
	end
end

-- How far things go for the pointer: up, sideways, and how much an icon and its neighbours grow.
local pulls = {off = {0, 0, 0, 1}, subtle = {1, 0, 0.05, 16}, full = {3, 3, 0.14, 30}}
local function pull(i) return (pulls[A.opt.pointer] or pulls.subtle)[i] end

function M:visible() return self.show.x > 0.003 or self.on end

-- Leans towards the pointer while it is on the glass, and lies down again when it has left.
function M:point(x, y)
	if not self.x then return end
	local s = A.s
	local inside = self.on and x >= self.x - 4 * s and x <= self.x + self.w + 4 * s and y >= self.y - 4 * s and y <= self.y + self.h + 4 * s
	if not inside and not self.near then return end
	self.near = inside
	local lx, ly = 0, 0
	if inside then
		local fx, fy = (x - self.x) / self.w * 2 - 1, (y - self.y) / self.h * 2 - 1
		local up, lean = pull(1) * s, pull(2) * s
		if self.edge == 'bottom' then ly = -up elseif self.edge == 'top' then ly = up else lx = -up end
		if self.w <= 500 * s then lx = lx + fx * lean end
		if self.h <= 120 * s then ly = ly + fy * lean / 2 end
	end
	motion.go(self.lx, lx, 'rise', 0.05)
	motion.go(self.ly, ly, 'rise', 0.05)
end

function M:push(down) motion.go(self.press, down and 0.955 or 1, 'press', 0.0005) end

-- Sets the place at rest, draws the glass and leaves the transform on for what lies on it.
function M:begin(x, y, w, h, r)
	self.x, self.y, self.w, self.h = x, y, w, h
	local v = self.show.x
	if v <= 0.003 then return false end
	-- It grows out of the edge it is nearest to.
	local how = A.opt.entrance
	local k, seen = self.press.x, 1
	local dx, dy = self.lx.x, self.ly.x
	local room = 14 * A.s
	if how == 'fade' then seen = min(1, v)
	elseif how == 'zoom' then k, seen = k * (0.7 + 0.3 * v), min(1, v * 1.2)
	else
		if how == 'bounce' and v > 1 then v = 1 + (v - 1) * 2.4 end
		-- The ends of something wide would fly in from the middle, so that shrinks by less.
		k = k * (1 + (v < 1 and 0.45 or 0.3) * (v - 1) * min(1, 200 * A.s / w))
	end
	if how == 'fade' or how == 'zoom' then
	elseif self.edge == 'bottom' then dy = dy + (1 - v) * (A.h - (self.from or y) + room)
	elseif self.edge == 'top' then dy = dy - (1 - v) * (y + h + room)
	else dx = dx + (1 - v) * (A.w - x + room) end
	draw.place(x + w / 2, y + h / 2, k, dx, dy, seen)
	glass.pane(x, y, w, h, r, seen)
	return true
end

local function state(self, id)
	local b = self.buttons[id]
	if not b then
		b = {glow = motion.new(0), grow = motion.new(0), press = motion.new(0), bloom = motion.new(1)}
		self.buttons[id] = b
	end
	return b
end

-- Icons grow under the pointer, and their neighbours a little too.
function M:magnify(id, cx, cy)
	local b = state(self, id)
	local near = 0
	if self.on and A.mouse.hover and abs(A.mouse.y - cy) < 40 * A.s then
		local d = (A.mouse.x - cx) / (pull(4) * A.s)
		near = exp(-d * d)
	end
	if abs(b.grow.to - near) > 0.01 or (near == 0 and b.grow.to ~= 0) then motion.go(b.grow, near, 'follow', 0.003) end
	return b
end

-- spec: id, icon or label, w, active, tip, action, wheel, solid
function M:button(spec, x, cy, h)
	local s = A.s
	local w = spec.w
	local cx = x + w / 2
	local b = self:magnify(spec.id, cx, cy)
	local over = A.over and A.over.button == b
	if b.glow.to ~= (over and 1 or 0) then motion.go(b.glow, over and 1 or 0, 'fade') end
	local t = A.theme
	local size = (1 + pull(3) * b.grow.x) * (1 - 0.16 * b.press.x)
	local bw, bh = (w - 4 * s) / 2, (h - 8 * s) / 2
	local r = min(bw, bh)
	if spec.solid then
		local rr = bh * (1 + pull(3) / 2 * b.grow.x) * (1 - 0.1 * b.press.x)
		draw.circle(cx, cy, rr, t.ink, 1)
		draw.icon(spec.icon, cx, cy, 19 * s * size, t.on_ink, 1)
	else
		if spec.active then draw.box(cx - bw, cy - bh, cx + bw, cy + bh, r, t.accent, 0.2) end
		draw.box(cx - bw, cy - bh, cx + bw, cy + bh, r, t.wash, t.glow * b.glow.x + (t.press - t.glow) * max(0, b.press.x))
		if b.bloom.x < 0.99 then
			-- Light that spreads from the click.
			draw.clip(cx - bw, cy - bh, cx + bw, cy + bh, r)
			draw.circle(b.px or cx, cy, (6 + 46 * b.bloom.x) * s, t.wash, 0.24 * (1 - b.bloom.x))
			draw.clip()
		end
		local color, alpha = spec.active and t.accent or t.ink, spec.off and 0.35 or (0.86 + 0.14 * b.glow.x)
		if spec.icon then draw.icon(spec.icon, cx, cy - (over and 0.5 * s or 0), 20 * s * size, color, alpha)
		else draw.text(cx, cy, 5, 13.5 * s * size, spec.label, color, alpha, true) end
	end
	A.zone({
		id = spec.id, button = b, tip = spec.tip, tx = cx, ty = self.tip_y or self.y, piece = self,
		press = function(px)
			b.px = px
			motion.go(b.press, 1, 'press')
			motion.put(b.bloom, 0)
			motion.go(b.bloom, 1, 'retreat', 0.01)
			if self.w < 260 * s then self:push(true) end
		end,
		release = function(_, _, inside)
			motion.go(b.press, 0, 'bounce')
			self:push(false)
			if inside and spec.action then spec.action({kind = 'button', x = cx}) end
		end,
		wheel = spec.wheel,
	}, x, cy - h / 2, x + w, cy + h / 2)
end

return M
