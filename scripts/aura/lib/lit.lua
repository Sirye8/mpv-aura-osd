-- The round light behind a small icon that can be clicked, for those that are no button of a panel.
local A = require('lib/app')
local motion = require('lib/motion')
local draw = require('lib/draw')
local M = {}
local glows = {}

-- How lit the zone of this name is. `on` is for one that is picked with the keys.
function M.of(id, on)
	local g = glows[id]
	local to = (on or A.over and A.over.id == id) and 1 or 0
	if not g then
		if to == 0 then return 0 end
		g = motion.new(0)
		glows[id] = g
	end
	if g.to ~= to then motion.go(g, to, 'fade') end
	if to == 0 and g.x <= 0 then glows[id] = nil end
	return math.max(0, math.min(1, g.x))
end
-- `alpha` is how the icon looks at rest; it is as clear as it gets under the pointer.
function M.icon(id, name, x, y, size, room, alpha, on)
	local t, k = A.theme, M.of(id, on)
	if k > 0 then draw.circle(x, y, room * (0.8 + 0.2 * k), t.wash, t.press * k) end
	draw.icon(name, x, y, size, t.ink, alpha + (1 - alpha) * k)
end

return M
