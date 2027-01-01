-- The link with mpv-rich-presence. Each of the two works alone; while both run, it tells us what is playing and where
-- its panels are, and we tell it what we look like. Without it nothing here does anything.
local mp = require('mp')
local A = require('lib/app')
local M = {on = false, playing = nil}
local theirs = 'user-data/mpv-rich-presence'
local ours = 'user-data/mpv-aura-osd'
local told = {}
local utils = require('mp.utils')
local motion = require('lib/motion')
local waiting = {}
-- What makes up the look, which it may also change here.
M.options = {}
for k in ('theme accent theme_ground theme_ink glass glass_strength glass_blur glass_bend glass_fringe glass_highlight glass_color roundness shadow font scale scale_fullscreen motion speed pointer entrance'):gmatch('%S+') do M.options[k] = true end

mp.observe_property(theirs .. '/link', 'native', function(_, v)
	local on = type(v) == 'table' and v.version ~= nil
	if on == M.on then return end
	M.on = on
	M.look()
	M.hush()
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
-- Whether the file that is open was made private here, so that it stops telling others about it too.
function M.hush() if M.on then put('private', {path = mp.get_property('path') or '', on = A.private == true}) end end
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
	if not M.on or not require('lib/morph').final() or A.w <= 0 then return end
	-- The one it is going to be: the panel changes at the same time and with the same spring.
	local final = require('lib/morph').final()
	local t, o, glass = final.theme, A.opt, final.glass
	local solid = glass.mode == 'solid'
	local ground = solid and t.solid or {(t.tint[1][1] + t.tint[2][1]) / 2, (t.tint[1][2] + t.tint[2][2]) / 2, (t.tint[1][3] + t.tint[2][3]) / 2}
	local live = glass.mode == 'live'
	local springs = {}
	for k, v in pairs(motion.kinds) do springs[k] = {v[1], v[2]} end
	local options = {}
	for k in pairs(M.options) do options[k] = o[k] end
	last = {
		dark = t.dark, background = hex(ground), accent = turned(t.accent), ink = turned(t.ink),
		opacity = solid and 100 or math.floor(math.max(live and 0 or 62, 50 * (t.body[1] + t.body[2])) + 0.5),
		blur = live, strength = live and 24 or 0, shadow = glass.shadow, radius = 18 * glass.round, font = o.font,
		scale = final.s, window_scale = final.s / (A.p.hidpi or 1),
		motion = ({springy = 'springy', calm = 'smooth', off = 'none'})[o.motion] or 'springy', speed = motion.speeds[o.speed] or 1,
		-- Everything a panel needs to look just like ours. Colors are RRGGBB, the rest are shares of 1.
		contrast = t.contrast == true,
		colors = {
			top = hex(t.tint[1]), bottom = hex(t.tint[2]), solid = hex(t.solid), ink = turned(t.ink), wash = turned(t.wash), accent = turned(t.accent),
			on_accent = turned(t.on_accent), on_ink = turned(t.on_ink), good = turned(t.good), warn = turned(t.warn), bad = turned(t.bad),
		},
		alphas = {dim = t.dim, faint = t.faint, track = t.track, hover = t.glow, press = t.press, menu = 0.28 * t.extra},
		glass = {mode = glass.mode, body_top = t.body[1], body_bottom = t.body[2], rim_top = t.rim[1], rim_bottom = t.rim[2], saturation = t.sat, fit = t.fit,
			shadow = glass.shadow * t.shadow, blur = glass.blur, bend = glass.bend, fringe = glass.fringe},
		-- For a size of 1, to be multiplied by `scale`.
		sizes = {panel_radius = 18 * glass.round, row_radius = 10, row = 36, heading = 30, head = 46, pad = 6, text = 14, small = 12.5, note = 12, title = 15},
		springs = springs, pointer = o.pointer, entrance = o.entrance,
		options = options,
	}
	put('link', {version = 1, name = A.name, look = 2})
	put('look', last)
end

-- It has the same options on a page of its own, so that either place will do. Only these, and only what fits.
local waits = false
function M.change(key, value)
	local now = A.opt[key]
	if not M.options[key] or value == nil then return end
	if type(now) == 'number' then value = tonumber(value) end
	if type(value) ~= type(now) or value ~= value or value == math.huge or value == -math.huge or type(value) == 'string' and value:find('%c') then return end
	if key == 'scale' or key == 'scale_fullscreen' then value = math.max(0.7, math.min(2.5, value)) end
	-- Several that come together are one change.
	require('lib/config').set(key, value, true)
	if not waits then waits = true mp.add_timeout(0, function() waits = false A.apply() end) end
end

-- Opens a page of its panel, with a way back to our menu.
function M.open(page) mp.commandv('script-message-to', 'mpv_rich_presence', 'menu', page or '', A.name) end
function M.pick() mp.commandv('script-message-to', 'mpv_rich_presence', 'pick') end

return M
