-- The link with mpv-rich-presence. Each of the two works alone; while both run, it tells us what is playing and where
-- its panels are, and we tell it what we look like. Without it nothing here does anything.
local mp = require('mp')
local A = require('lib/app')
local M = {on = false, playing = nil}
local theirs = 'user-data/mpv-rich-presence'
local ours = 'user-data/mpv-aura-osd'
local told = {}
local utils = require('mp.utils')
local waiting = {}

mp.observe_property(theirs .. '/link', 'native', function(_, v)
	local on = type(v) == 'table' and v.version ~= nil
	if on == M.on then return end
	M.on = on
	M.look()
	A.request()
end)
-- `changed` functions hear about every new answer.
function M.listen(fn) waiting[#waiting + 1] = fn end
mp.observe_property(theirs .. '/playing', 'native', function(_, v)
	M.playing = type(v) == 'table' and v or nil
	for _, fn in ipairs(waiting) do fn() end
end)
mp.observe_property(theirs .. '/boxes', 'native', function(_, v)
	if not M.on then return end
	M.boxes = type(v) == 'table' and v or {}
	require('lib/others').set(M.boxes)
end)

-- What it knows about the file that is open now, not about the one before.
function M.about()
	local v = M.on and M.playing
	if v and v.path == mp.get_property('path') then return v end
end
-- Files that are nobody's business: neither the web nor the history hears about them.
-- It can be said here as well, for the file that is open.
function M.private()
	local v = M.about()
	return A.private == true or v and v.private == true or false
end
function M.allowed()
	if A.private then return false end
	if not M.on then return true end
	local v = M.about()
	return v ~= nil and v.allowed ~= false and v.private ~= true
end

local function put(name, v)
	local s = utils.format_json(v)
	if told[name] == s then return end
	told[name] = s
	mp.set_property_native(ours .. '/' .. name, v)
end
-- Where our menu and questions are, so that its own wait or keep away. Told once they have come to rest.
local boxes = {}
function M.box(x, y, w, h) if M.on then boxes[#boxes + 1] = {math.floor(x), math.floor(y), math.ceil(x + w), math.ceil(y + h)} end end
function M.boxed(resting)
	if M.on and (resting or #boxes == 0) then put('boxes', boxes) end
	boxes = {}
end
local function hex(c) return string.format('%02X%02X%02X', math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5)) end
local function turned(ass) return ass:sub(5, 6) .. ass:sub(3, 4) .. ass:sub(1, 2) end

local last
function M.look()
	if not M.on or not A.theme or A.w <= 0 then return end
	local t, o = A.theme, A.opt
	local solid = o.glass == 'solid'
	local ground = solid and t.solid or {(t.tint[1][1] + t.tint[2][1]) / 2, (t.tint[1][2] + t.tint[2][2]) / 2, (t.tint[1][3] + t.tint[2][3]) / 2}
	last = {
		dark = t.dark, background = hex(ground), accent = turned(t.accent), ink = turned(t.ink),
		opacity = solid and 100 or math.floor(math.max(o.glass == 'live' and 0 or 62, 50 * (t.body[1] + t.body[2])) + 0.5),
		blur = o.glass == 'live', strength = o.glass == 'live' and 24 or 0, shadow = o.shadow, radius = 18, font = o.font,
		scale = A.s, window_scale = A.s / (A.p.hidpi or 1),
		motion = ({springy = 'springy', calm = 'smooth', off = 'none'})[o.motion] or 'springy', speed = ({relaxed = 0.72, normal = 1, snappy = 1.4})[o.speed] or 1,
	}
	put('link', {version = 1, name = A.name})
	put('look', last)
end

-- Opens a page of its panel, with a way back to our menu.
function M.open(page) mp.commandv('script-message-to', 'mpv_rich_presence', 'menu', page or '', A.name) end
function M.pick() mp.commandv('script-message-to', 'mpv_rich_presence', 'pick') end

return M
