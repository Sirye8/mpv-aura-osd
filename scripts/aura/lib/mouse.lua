-- What the mouse can do on the film itself. All of it is off until it is turned on, and then a plain click still does
-- what input.conf says.
local mp = require('mp')
local A = require('lib/app')
local M = {}
local max, min, abs, floor = math.max, math.min, math.abs, math.floor
local function say(...) require('ui/pill').say('message', ...) end
local function set(k, v) mp.command_native_async({'no-osd', 'set', k, tostring(v)}, function() end) end

-- The command that a key has without us.
local function theirs(key)
	local best
	for _, b in ipairs(mp.get_property_native('input-bindings') or {}) do
		if b.key == key and b.priority >= 0 and not (b.section or ''):find('aura_') and (not best or b.priority > best.priority or b.priority == best.priority and not b.is_weak) then best = b end
	end
	return best and best.cmd or 'ignore'
end

M.theirs = theirs

-- The picture without any zoom, in pixels of the window.
local function size_of()
	local d, k = A.p.dims, 2 ^ mp.get_property_number('video-zoom', 0)
	local w, h = (A.w - (d.ml or 0) - (d.mr or 0)) / k, (A.h - (d.mt or 0) - (d.mb or 0)) / k
	if w > 0 and h > 0 then return w, h end
end
-- Where a picture of `size` may go in a window of `room`: in the middle while there is space beside it, else without
-- a gap at an edge.
local function held(pan, size, room)
	if not A.opt.zoom_snap then return pan end
	local most = max(0, (size - room) / 2 / size)
	return max(-most, min(most, pan))
end

local function zoom_to(z, x, y)
	local w0, h0 = size_of()
	if not w0 then return end
	local d = A.p.dims
	local was = mp.get_property_number('video-zoom', 0)
	local w, h = w0 * 2 ^ was, h0 * 2 ^ was
	z = max(0, min(5, z))
	local name
	if A.opt.zoom_snap then
		local full = math.log(max(A.w / w0, A.h / h0)) / math.log(2)
		-- A step never goes past a round size or the one that fills the window.
		for _, to in ipairs({full > 0.02 and full or 0, 1, 2, 3}) do
			if to > 0 and abs(was - to) > 0.002 and (was < to and z > to - 0.05 or was > to and z < to + 0.05) then z = to break end
		end
		if full > 0.02 and abs(z - full) < 0.002 then name = 'Fills the window' end
	end
	if z < 0.01 then
		set('video-zoom', 0) set('video-pan-x', 0) set('video-pan-y', 0)
	else
		-- What is under the pointer stays under it.
		local k = 2 ^ (z - was)
		local u, v = (x - (d.ml or 0)) / w, (y - (d.mt or 0)) / h
		set('video-pan-x', held((x - A.w / 2) / (w * k) - u + 0.5, w * k, A.w))
		set('video-pan-y', held((y - A.h / 2) / (h * k) - v + 0.5, h * k, A.h))
		set('video-zoom', z)
	end
	say('zoom', 1, 'zoom', 'Zoom', name or string.format('%d%%', floor(2 ^ z * 100 + 0.5)))
end

local down
local function on_words(y)
	if not A.opt.drag_subtitles or not mp.get_property_bool('sub-visibility') then return false end
	local s = mp.get_property('sub-text') or ''
	if s == '' then return false end
	local _, lines = s:gsub('\n', '')
	local size = mp.get_property_number('sub-font-size', 38) * mp.get_property_number('sub-scale', 1) / 720 * A.h
	local bottom = A.h * mp.get_property_number('sub-pos', 100) / 100 - mp.get_property_number('sub-margin-y', 34) / 720 * A.h
	return y > bottom - size * 1.3 * (lines + 1) - 12 * A.s and y < bottom + 14 * A.s
end

local hold = mp.add_timeout(0.35, function()
	if not down or down.what or A.opt.hold_speed <= 1 or not A.p.loaded or A.p.pause then return end
	down.what, down.speed = 'hold', A.p.speed
	set('speed', A.opt.hold_speed)
	say('hold', 60, 'speed', 'Speed', require('ui/bar').speed_label(A.opt.hold_speed))
end)
hold:kill()

local function press()
	-- A button that stays down can be told again and again.
	if down then return end
	-- Asked for, as what we were told can be a moment old: a finger lands somewhere else at once.
	local x, y = mp.get_mouse_pos()
	down = {x = x, y = y, words = on_words(y)}
	hold:kill()
	hold:resume()
end
local function release()
	hold:kill()
	local d = down
	down = nil
	if not d then return end
	if d.what == 'hold' then set('speed', d.speed) require('ui/pill').hide()
	elseif d.what == 'seek' then if d.to then mp.command_native_async({'seek', d.to, 'absolute+exact'}, function() end) end
	elseif not d.what then
		if A.opt.click_to_pause then mp.commandv('cycle', 'pause') else mp.command(theirs('MBTN_LEFT')) end
	end
end
local function moved(_, m)
	if not down or not m or down.what == 'hold' or down.what == 'seek' and not A.p.duration then return end
	local dx, dy = m.x - down.x, m.y - down.y
	local o = A.opt
	if not down.what then
		if max(abs(dx), abs(dy)) < 12 * A.s then return end
		hold:kill()
		if down.words and abs(dy) >= abs(dx) then down.what, down.from = 'words', mp.get_property_number('sub-pos', 100)
		elseif abs(dx) > abs(dy) then down.what = o.drag_to_seek and A.p.duration and 'seek' or 'none' down.from = mp.get_property_number('time-pos', 0)
		elseif not o.drag_up_down then down.what = 'none'
		elseif down.x > A.w / 2 then down.what, down.from = 'volume', A.p.volume
		else down.what, down.from = 'brightness', mp.get_property_number('brightness', 0) end
		down.x, down.y = m.x, m.y
		return
	end
	if down.what == 'words' then set('sub-pos', floor(max(0, min(100, down.from + dy / A.h * 100)) + 0.5))
	elseif down.what == 'volume' then set('volume', floor(max(0, min(A.p.volume_max, down.from - dy / A.h * 130)) + 0.5))
	elseif down.what == 'brightness' then
		local v = floor(max(-100, min(100, down.from - dy / A.h * 130)) + 0.5)
		set('brightness', v)
		say('brightness', 1, 'image', 'Brightness', string.format('%+d', v))
	elseif down.what == 'seek' then
		-- Across the whole window is two minutes, or the whole film when it is shorter.
		local time = require('lib/text').time
		down.to = max(0, min(A.p.duration - 0.1, down.from + dx / A.w * min(120, A.p.duration)))
		say('drag', 1, 'speed', time(down.to), string.format('%+d s', floor(down.to - down.from + 0.5)))
	end
end

local function double()
	local by, x = A.opt.double_click_seek, mp.get_mouse_pos() / max(1, A.w)
	if by > 0 and A.p.loaded and (x < 0.3 or x > 0.7) then mp.command_native_async({'seek', x < 0.3 and -by or by, 'relative+exact'}, function() end)
	else mp.command(theirs('MBTN_LEFT_DBL')) end
end

local pan
local function pan_to(_, m)
	if not pan or not m then return end
	local w, h = size_of()
	if not w then return end
	local k = 2 ^ mp.get_property_number('video-zoom', 0)
	w, h = w * k, h * k
	if abs(m.x - pan.x) + abs(m.y - pan.y) > 4 then pan.moved = true end
	-- Without this a click that shakes a little would move the picture.
	if not pan.moved then return end
	set('video-pan-x', held(pan.px + (m.x - pan.x) / w, w, A.w))
	set('video-pan-y', held(pan.py + (m.y - pan.y) / h, h, A.h))
end

local sections = {}
local function section(name, on, keys, more)
	if sections[name] == nil then mp.set_key_bindings(keys, name, 'force') sections[name] = false end
	if sections[name] == on then return end
	sections[name] = on
	if on then mp.enable_key_bindings(name, 'allow-hide-cursor') mp.observe_property('mouse-pos', 'native', more)
	else mp.disable_key_bindings(name) mp.unobserve_property(more) end
	return on
end

function M.apply()
	local o = A.opt
	local a = section('aura_mouse', o.hold_speed > 1 or o.drag_to_seek or o.drag_up_down or o.drag_subtitles, {{'mbtn_left', release, press}}, moved)
	local b = section('aura_mouse_double', o.double_click_seek > 0, {{'mbtn_left_dbl', double}}, function() end)
	local c = section('aura_mouse_zoom', o.wheel_zoom, {
		{'ctrl+wheel_up', function() zoom_to(mp.get_property_number('video-zoom', 0) + 0.15, A.mouse.x, A.mouse.y) end},
		{'ctrl+wheel_down', function() zoom_to(mp.get_property_number('video-zoom', 0) - 0.15, A.mouse.x, A.mouse.y) end},
		{'mbtn_mid', function()
			if pan and not pan.moved then
				set('video-zoom', 0) set('video-pan-x', 0) set('video-pan-y', 0)
				say('zoom', 1, 'zoom', 'Zoom', '100%')
			end
			pan = nil
		end, function() pan = {x = A.mouse.x, y = A.mouse.y, px = mp.get_property_number('video-pan-x', 0), py = mp.get_property_number('video-pan-y', 0)} end},
	}, pan_to)
	-- The newest section is asked first, and the interface has to come before these.
	if (a or b or c) and A.on_top then A.on_top() end
end

return M
