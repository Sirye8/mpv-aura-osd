-- Values of mpv that rows of a menu show. Asking can mean waiting for the next picture of the film, so each is
-- asked for once and mpv tells us about changes from then on, until the menu is gone.
local mp = require('mp')
local M = {}
local known, ears = {}, {}

function M.get(name, default)
	if not ears[name] then
		known[name] = mp.get_property_native(name)
		ears[name] = function(_, v) known[name] = v end
		mp.observe_property(name, 'native', ears[name])
	end
	if known[name] == nil then return default end
	return known[name]
end

function M.rest()
	for _, fn in pairs(ears) do mp.unobserve_property(fn) end
	known, ears = {}, {}
end

return M
