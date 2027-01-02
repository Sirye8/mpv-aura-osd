-- Panels that move at the rate of the screen. While a film plays, mpv draws what scripts make mostly together with the
-- pictures of the film, 24 times a second. So while panels are there, each picture of the film is shown again until the
-- next one is due. Nothing is made up between two pictures, and the sound keeps setting the time.
--
-- And mpv makes a redraw that comes a hair too soon wait for a whole refresh more, which shows as soon as a film is
-- paused. It goes by the rate of the screen, so for as long as something moves it is told a higher one.
local mp = require('mp')
local A = require('lib/app')
local M = {rate = nil} -- how often a picture is shown, while it is
local NAME = 'aura-pace'
local max, min = math.max, math.min
local function none() end
M.changed = none
local at, wanted, late, drops, slower, useless = nil, false, 0, nil, 1, false

local slowed = 0
local function hz()
	local v = A.p.display_fps
	return v and v >= 10 and min(v, 1000) or 60
end
M.screen = hz

-- Seconds that one picture of the film takes the graphics card. Shaders for the film run again with each one.
-- A card with little to do runs slower to save power, so the best of the last times counts.
local cost
local asked = false
local function heard(_, passes)
	if not passes then return end
	local all = 0
	for _, pass in ipairs(passes.fresh or {}) do
		local least = pass.last or pass.avg or 0
		for _, v in ipairs(pass.samples or {}) do if v > 0 then least = min(least, v) end end
		all = all + least / 1e9
	end
	if all <= 0 then return end
	cost, asked = all, false
	mp.unobserve_property(heard)
	M.look()
end
-- It is told when mpv has a moment. To ask for it would hold everything up until the next picture.
local function measure()
	if asked then return end
	asked = true
	mp.observe_property('vo-passes', 'native', heard)
end

-- The rate in the time of the film, or nothing when it is better to leave it alone.
local function best()
	local p = A.p
	if useless or not wanted or p.pause or not p.loaded or p.image or not p.has_video or p.video_sync ~= 'audio' or p.foreign_repeats then return end
	if p.vo ~= 'gpu-next' and p.vo ~= 'gpu' then return end
	local film = (p.film_fps or 24) * p.speed
	for k = slower, 8 do
		local rate = hz() / k
		if rate < max(40, film * 1.3) then return end
		if (cost or 0) * rate < 0.7 then return rate end
	end
end
local function off()
	if at then
		at, M.rate, drops = nil, nil, nil
		mp.command_native_async({'no-osd', 'vf', 'remove', '@' .. NAME}, none)
		M.changed()
	end
end
-- Puts it in, takes it out, or leaves it, whatever fits now.
function M.look()
	if wanted and not cost then measure() end
	local rate = best()
	if not rate then return off() end
	local now = string.format('%.4f', rate / A.p.speed):gsub('0+$', ''):gsub('%.$', '')
	if now == at then return end
	at, M.rate, drops = now, rate, nil
	mp.command_native_async({'no-osd', 'vf', 'append', '@' .. NAME .. ':lavfi=[fps=' .. now .. ']'}, function(ok)
		if ok then return end
		at, M.rate, useless = nil, nil, true
		M.changed()
	end)
	M.changed()
end
function M.want(on)
	if on == wanted then return end
	wanted = on
	-- The computer may have been busy with something else then.
	if on and mp.get_time() - slowed > 20 then slower = 1 end
	M.look()
end
function M.forget() cost, slower, useless = nil, 1, false end

-- Called every second or so. A computer that can't keep up gets less to do, before the film suffers.
function M.check()
	if not at then return end
	local now = mp.get_property_number('frame-drop-count', 0)
	-- What gets lost is mostly one of several times that the same picture is shown. That many mean that the card is too
	-- slow, unless it was only for a moment.
	late = drops and now - drops >= M.rate * 0.15 and late + 1 or 0
	drops = now
	if late >= 2 then late, slower, slowed = 0, slower + 1, mp.get_time() M.look() end
end

-- One that was kept with the position of the film, or that another file began with.
mp.register_event('file-loaded', function()
	M.forget()
	if at then return end
	for _, f in ipairs(mp.get_property_native('vf') or {}) do
		if f.label == NAME then mp.command_native_async({'no-osd', 'vf', 'remove', '@' .. NAME}, none) end
	end
end)
local later = mp.add_timeout(1.5, function() if A.p.loaded and A.opt.full_frame_rate and not cost then measure() end end)
later:kill()
local function soon() cost = nil later:kill() later:resume() end
mp.observe_property('video-params/h', 'native', soon)
mp.observe_property('osd-height', 'native', soon)
-- Ours come and go with the panels, and cost next to nothing.
local theirs
mp.observe_property('glsl-shaders', 'native', function(_, v)
	local list = {}
	for _, file in ipairs(v or {}) do if not file:find('aura%-%a+%.glsl$') then list[#list + 1] = file end end
	local now = table.concat(list, '\n')
	if now ~= theirs then theirs = now soon() end
end)

--[[ The brake of mpv ]]

local lifted = false
local own = mp.get_property_number('override-display-fps', 0)
-- Whether this rate of the screen is what we said it is, or mpv-rich-presence, which does the same.
function M.false_rate(v) return v and math.abs(v - 1000) < 1 end
function M.lift(on)
	-- Where mpv doesn't know the rate of the screen there is no brake, and ours would be taken for the real one.
	if on == lifted or own > 0 or on and not A.p.display_fps then return end
	lifted = on
	mp.command_native_async({'no-osd', 'set', 'override-display-fps', on and '1000' or '0'}, none)
end
mp.observe_property('override-display-fps', 'number', function(_, v)
	-- The other one is done and we are not.
	if lifted and v == 0 then lifted = false M.lift(true) end
end)
-- The window went to another screen: its rate is only told without ours.
mp.observe_property('display-names', 'native', function() M.lift(false) end)

return M
