-- What mpv would write or draw on the screen itself, shown in the pill instead.
-- The log says which command runs and whether it wants to be seen, so this works for every key and every property.
-- Only `show-text` is not in there; the keys that use it are pointed at us while mpv runs.
local mp = require('mp')
local A = require('lib/app')
local M = {}
local pill, on
local own -- the level of the person, while we have it at 0

local names = {
	['loop-playlist'] = {'Repeat playlist', 'loop_playlist'}, ['loop-file'] = {'Repeat file', 'loop_file'}, loop = {'Repeat file', 'loop_file'},
	chapter = {'Chapter', 'chapters'}, ['hr-seek'] = {'Exact seeking'}, pitch = {'Pitch', 'audio'}, edition = {'Edition', 'chapters'},
	volume = {'Volume', 'audio'}, ['volume-gain'] = {'Volume gain', 'audio'}, ['ao-volume'] = {'Device volume', 'audio'}, ['ao-mute'] = {'Device mute', 'audio'},
	['audio-delay'] = {'Audio delay', 'audio'}, aid = {'Audio', 'audio'}, sid = {'Subtitles', 'subtitles'}, vid = {'Video', 'video'}, sub = {'Subtitles', 'subtitles'},
	panscan = {'Zoom to fill', 'video'}, ontop = {'Stay on top'}, border = {'Window border'}, deinterlace = {'Deinterlace', 'video'}, deband = {'Smooth color bands', 'video'},
	interpolation = {'Motion interpolation', 'video'}, framedrop = {'Drop frames', 'video'}, hwdec = {'Hardware decoding', 'video'},
	gamma = {'Gamma', 'sliders'}, brightness = {'Brightness', 'sliders'}, contrast = {'Contrast', 'sliders'}, saturation = {'Saturation', 'sliders'}, hue = {'Hue', 'sliders'},
	['video-aspect-override'] = {'Aspect ratio', 'video'}, ['video-rotate'] = {'Rotation', 'video'}, ['video-unscaled'] = {'Original size', 'video'},
	['video-pan-x'] = {'Move sideways', 'video'}, ['video-pan-y'] = {'Move up and down', 'video'}, ['video-zoom'] = {'Zoom', 'video'},
	['secondary-sid'] = {'Second subtitles', 'subtitles'}, ['sub-pos'] = {'Subtitle position', 'subtitles'}, ['sub-delay'] = {'Subtitle delay', 'subtitles'}, ['sub-scale'] = {'Subtitle size', 'subtitles'},
	['sub-visibility'] = {'Show subtitles', 'subtitles'}, ['sub-ass-override'] = {'Change styled subtitles', 'subtitles'}, ['sub-fix-timing'] = {'Fix subtitle timing', 'subtitles'},
	vf = {'Video filters', 'video'}, af = {'Audio filters', 'audio'}, ['audio-device'] = {'Audio device', 'audio'},
}
-- These say what happened by themselves, see main.lua. Only at the end of their range is there nothing to hear of.
local told = {pause = true, fullscreen = true, ['window-minimized'] = true, ['window-maximized'] = true, speed = true, mute = true,
	audio = true, aid = true, sub = true, sid = true, ['sub-delay'] = true, ['audio-delay'] = true, ['sub-scale'] = true, panscan = true}
-- Between two ends, so a line says more than a number.
local ends = {['ao-volume'] = {0, 100}, gamma = {-100, 100}, brightness = {-100, 100}, contrast = {-100, 100}, saturation = {-100, 100}, hue = {-100, 100}, ['sub-pos'] = {0, 100}}

local function label(name)
	local n = names[name]
	if n then return n[1], n[2] end
	local plain = name:gsub('^.*/', ''):gsub('%-', ' ')
	return plain:sub(1, 1):upper() .. plain:sub(2), name:find('^sub') and 'subtitles' or name:find('^audio') and 'audio' or name:find('^video') and 'video' or 'settings'
end

local function property(name)
	name = name:gsub('^options/', '')
	if told[name] then return end
	if name == 'volume' then return pill.say('volume', 'volume') end
	if name == 'chapter' then
		-- Going to a chapter is a seek as well, which has less to say.
		M.more = mp.get_time() + 0.6
		return mp.command_native_async({'expand-text', '${chapter-metadata/title:${chapter}}'}, function(ok, v) if ok and v ~= '' then pill.say('message', 'chapter', nil, 'chapters', v) end end)
	end
	mp.command_native_async({'expand-text', '${' .. name .. '}'}, function(ok, v)
		if not ok or not v or v == '' or v == '(error)' then return end
		local text, icon = label(name)
		v = v:gsub('\n.*', ''):gsub('^yes$', 'On'):gsub('^no$', 'Off'):gsub('^(%-?%d+%.%d-)0+$', '%1'):gsub('%.$', '')
		if ends[name] then pill.say('level', name, nil, text, tonumber(v) or 0, ends[name][1], ends[name][2], v)
		else pill.say('message', name, nil, icon, text, v) end
	end)
end

-- Text that somebody wants on screen. More than one line gets a panel of its own.
function M.text(s, seconds)
	s = (s or ''):gsub('\r', ''):gsub('%s+$', '')
	if s == '' then return pill.hide() end
	local lines = {}
	for l in (s .. '\n'):gmatch('(.-)\n') do lines[#lines + 1] = (l:gsub('\t', '    ')) end
	if #lines == 1 then pill.say('message', 'text', seconds, nil, s) else pill.say('lines', 'text', seconds, lines) end
end

local changes = {add = true, cycle = true, multiply = true, ['cycle-values'] = true, set = true}
local function logged(e)
	if e.prefix ~= 'cplayer' then return end
	if e.level == 'info' then
		local name = e.text:match("^Screenshot: '(.-)'")
		if name and M.screenshot then M.screenshot(name) end
		return
	end
	local name, flags, rest = e.text:match('^Run command: ([%w_-]+), flags=(%d+), args=%[(.*)')
	-- The lowest three bits: show it, as a bar, as text.
	if not name or tonumber(flags) % 8 == 0 or not (changes[name] or name == 'ab-loop' or name == 'hwdec') then return end
	if A.w <= 0 then return end
	if name == 'ab-loop' then
		return mp.command_native_async({'expand-text', '${ab-loop-a} ${ab-loop-b}'}, function(_, v)
			local a, b = (v or ''):match('^(%S+) (%S+)')
			pill.say('message', 'ab-loop', nil, 'loop_ab', a == 'no' and 'Repeating a part' or b == 'no' and 'Repeat from' or 'Repeating', a == 'no' and 'Off' or b == 'no' and a or a .. ' – ' .. b)
		end)
	end
	local what = rest:match('^%a+="([^"]+)"')
	if what then property(what) end
end

--[[ Keys that write something themselves, or open a list of mpv that we have too ]]

local lists = {['select-playlist'] = 'playlist', ['select-sid'] = 'subtitles', ['select-aid'] = 'audio', ['select-vid'] = 'video', ['select-chapter'] = 'chapters', ['select-edition'] = 'editions',
	['select-subtitle-line'] = 'dialogue', ['select-audio-device'] = 'audio-device', ['select-watch-history'] = 'history', ['select-watch-later'] = 'history', ['select-binding'] = 'keybinds', menu = 'menu', ['context-menu'] = 'menu-blurred'}
local moved = {}
local function keys(to)
	if not to then
		for key, cmd in pairs(moved) do mp.commandv('keybind', key, cmd) end
		moved = {}
		return
	end
	local best = {}
	for _, b in ipairs(mp.get_property_native('input-bindings') or {}) do
		if (b.priority or -1) >= 0 and (not best[b.key] or b.priority > best[b.key].priority) then best[b.key] = b end
	end
	for key, b in pairs(best) do
		-- The right button has a setting of its own.
		if b.section == 'default' and b.cmd and key ~= 'MBTN_RIGHT' and not moved[key] then
			local new = (' ' .. b.cmd):gsub('([%s;])show[-_]text(%s)', '%1script-message-to ' .. A.name .. ' show-text%2'):gsub('([%s;])show[-_]progress%f[^%w_-]', '%1script-message-to ' .. A.name .. ' show-progress'):gsub('script%-binding select/([%w-]+)', function(n) return lists[n] and 'script-binding ' .. A.name .. '/' .. lists[n] end):sub(2)
			-- The glass would be in the picture. Who wants the picture as it is on screen gets it.
			local flags = b.cmd:match('^[%a%s-]-%f[%w]screenshot%s*([%w+-]*)%s*$') or b.cmd:match('^screenshot%s*([%w+-]*)%s*$')
			if flags == '' or flags == 'subtitles' or flags == 'video' then new = 'script-message-to ' .. A.name .. ' screenshot ' .. (flags == '' and 'subtitles' or flags) end
			if new ~= b.cmd then moved[key] = b.cmd mp.commandv('keybind', key, new) end
		end
	end
end
mp.register_script_message('show-text', function(s, ms) M.text(s, tonumber(ms) and tonumber(ms) >= 0 and tonumber(ms) / 1000 or nil) end)
mp.register_script_message('screenshot', function(flags) A.screenshot(flags) end)
mp.register_script_message('show-progress', function() pill.say(A.p.duration and 'seek' or 'message', 'seek', nil, 'info', 'Nothing is playing') end)

-- At level 0 mpv keeps quiet about keys and properties, and still writes what scripts ask for. Who chose another level
-- than the normal one wants to see more, so that stays.
mp.observe_property('osd-level', 'number', function(_, v)
	if not on or v == nil or v == 0 then return end
	if v == 1 then own = 1 mp.set_property_number('osd-level', 0) else own = nil end
end)

-- What other scripts write with `mp.osd_message` can't be caught, but it can have our letters and our place.
local letters = {['osd-font'] = function() return A.opt.font end, ['osd-font-size'] = function() return 24 end, ['osd-border-size'] = function() return 1 end, ['osd-margin-x'] = function() return 20 end, ['osd-margin-y'] = function() return 18 end}
local before
local function dress(to)
	if to then
		before = before or {}
		for k, v in pairs(letters) do
			if before[k] == nil then before[k] = mp.get_property(k) end
			mp.set_property(k, tostring(v()))
		end
	elseif before then
		for k, v in pairs(before) do mp.set_property(k, v) end
		before = nil
	end
end

function M.screenshot(name) require('lib/clips').screenshot(name) end

function M.apply()
	local want = A.opt.event_pill and A.opt.mpv_messages
	if want and on then dress(true) end
	if want == on then return end
	dress(want)
	pill = require('ui/pill')
	on = want
	if want then
		if mp.get_property_number('osd-level') == 1 then own = 1 mp.set_property_number('osd-level', 0) end
		mp.enable_messages('debug')
		keys(true)
	else
		if own then mp.set_property_number('osd-level', own) own = nil end
		mp.enable_messages('no')
		keys(false)
	end
end
mp.register_event('log-message', function(e) if on then logged(e) end end)

return M
