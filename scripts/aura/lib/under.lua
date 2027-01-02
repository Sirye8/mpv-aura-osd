-- Subtitles and signs under the glass. mpv lays them into the picture before the shader for the glass only when it
-- keeps the finished picture, which it does for pictures that stand still. `frame-step` with a count plays the film as
-- always, with sound, and has mpv take each picture for one of those. Nothing is made between two pictures of the film.
-- The count is gone after a jump or a pause, and a film that ends with some left is paused, so both are looked after.
local mp = require('mp')
local A = require('lib/app')
local M = {on = false}
local MANY = 10000000 -- mpv-rich-presence counts on top of it with as many, and it has to stay below 2^31
local counting, ended = false, false -- `ended` once there are no more pictures
local lent -- what blend-subtitles was before

-- The symbol for a pause while the film plays means that somebody steps through it: a count of ours would have the film
-- go on, and one of mpv-rich-presence does what ours is for.
local max = math.max

-- A step while the film plays ends in a pause. With many more to go it would not, so its keys pause for that long.
local keys
local function step_keys(on)
	if on and not keys then
		keys = {}
		for _, b in ipairs(mp.get_property_native('input-bindings') or {}) do
			if (b.priority or 0) >= 0 and (b.cmd or ''):find('frame%-step') and not b.key:find('[,%s]') then keys[#keys + 1] = b.key end
		end
	end
	for i, k in ipairs(keys or {}) do
		if on then mp.add_forced_key_binding(k, 'step-' .. i, function() mp.set_property_bool('pause', true) end) else mp.remove_key_binding('step-' .. i) end
	end
end
local function counts(v)
	if v == counting then return end
	counting = v
	step_keys(v)
end

local function quiet(...) mp.command_native_async({'no-osd', ...}, function() end) end
function M.count()
	if not M.on or counting or ended then return end
	-- It would end a pause, so what we were told last is not enough.
	if mp.get_property_bool('pause') ~= false or mp.get_property_bool('paused-for-cache') then return end
	if (mp.get_property('osd-sym-cc') or ''):sub(-1) == '\2' then return end
	counts(true)
	quiet('frame-step', MANY, 'play')
end
local function blend(v)
	if v == 'no' then lent = v quiet('set', 'blend-subtitles', 'yes') end
end
function M.set(on)
	if on == M.on then return end
	M.on = on
	if on then
		blend(A.p.blend)
		M.count()
	elseif lent then
		quiet('set', 'blend-subtitles', lent)
		lent = nil
	end
end
mp.observe_property('blend-subtitles', 'string', function(_, v)
	A.p.blend = v
	if M.on then blend(v) end
end)

function M.own() return lent or A.p.blend end

-- The pictures of a film can end before its sound, and mpv pauses there while it counts. That is none that somebody
-- asked for. From then on the time follows the sound, which takes mpv a moment.
local jumped = -9 -- when a jump ended the count
local function looped()
	if mp.get_time() - jumped > 0.2 or mp.get_property('loop-file') == 'no' then return false end
	return mp.get_property_number('time-pos', 99) < 0.2
end
-- How far the time is from the sound. While there are pictures it is that of the last one.
local function apart()
	if mp.get_property_bool('eof-reached') then return 0 end
	local now, sound = mp.get_property_number('time-pos'), mp.get_property_number('audio-pts')
	return now and sound and math.abs(now - sound) or 1
end
local unsure = false
local function go_on()
	unsure = false
	mp.set_property_bool('pause', false)
end
-- Called with each change of `pause`. Those that are real are passed on.
function M.paused(v, tell)
	if not v then
		unsure = false
		M.count()
		return tell(v)
	end
	local was = counting
	counts(false)
	if looped() then return go_on() end
	if not was then return tell(v) end
	-- It can take a moment to show, so near the end nobody is told before that.
	local told = mp.get_property_number('time-remaining', 0) > 10
	if told then tell(v) end
	unsure = true
	local began, at = mp.get_time(), mp.get_property_number('time-pos', 0)
	local enough = 2.5 / max(12, A.p.film_fps or 24)
	local function look()
		if not unsure then return end
		-- A film that is really paused can show a picture more, but it does not go on.
		if apart() < 0.00001 or mp.get_property_number('time-pos', at) - at > enough then
			ended = true
			return go_on()
		end
		if mp.get_time() - began < 0.35 then return mp.add_timeout(0.04, look) end
		unsure = false
		if not told then tell(v) end
	end
	mp.add_timeout(0.04, look)
end
mp.observe_property('paused-for-cache', 'bool', function(_, v) if v then counts(false) else M.count() end end)
mp.register_event('seek', function()
	if counting then jumped = mp.get_time() end
	ended = false
	counts(false)
	M.count()
end)
mp.register_event('playback-restart', M.count)
mp.register_event('start-file', function() ended = false counts(false) end)
mp.register_event('file-loaded', M.count)
-- The next file would begin paused.
mp.add_hook('on_unload', 10, function()
	if (counting or unsure) and mp.get_property_bool('pause') then mp.set_property_bool('pause', false) end
	unsure = false
	counts(false)
end)

return M
