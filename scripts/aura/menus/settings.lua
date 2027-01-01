-- The settings, shown live: every change is on screen at once and kept in aura.conf.
local A = require('lib/app')
local config = require('lib/config')
local menu = require('ui/menu')
local theme = require('lib/theme')
local files = require('lib/files')
local M = {}

local function get(k) return function() return A.opt[k] end end
local function set(k) return function(v) config.set(k, v) end end
local function row(kind, title, k, help, more)
	local r = {kind = kind, title = title, help = help, get = get(k), set = set(k)}
	for n, v in pairs(more or {}) do r[n] = v end
	return r
end
local function toggle(title, k, help) return row('toggle', title, k, help) end
local function choice(title, k, help, choices) return row('choice', title, k, help, {choices = choices}) end
local function slider(title, k, help, lo, hi, step, show) return row('slider', title, k, help, {min = lo, max = hi, step = step, show = show}) end
local function percent(v) return string.format('%d%%', v * 100 + 0.5) end
local function px(v) return string.format('%d px', v) end
local function plain(v) return (string.format('%.2f', v):gsub('0+$', ''):gsub('%.$', '')) end
local function seconds(v) return plain(v) .. ' s' end

local function look()
	local colors = {}
	for _, n in ipairs({'violet', 'blue', 'teal', 'green', 'amber', 'orange', 'red', 'pink', 'graphite'}) do colors[#colors + 1] = {n, n, theme.ass(theme.rgb(theme.presets[n]))} end
	return {title = 'Looks', keep_open = true, search = false, items = {
		choice('Theme', 'theme', nil, {{'dark', 'Dark'}, {'light', 'Light'}}),
		{kind = 'color', title = 'Accent', get = get('accent'), set = set('accent'), choices = colors, help = 'Any other color goes in aura.conf, like accent=8f7bff'},
		choice('Glass', 'glass', 'Blurred needs vo=gpu-next. Clear has no blur, solid lets nothing through', {{'live', 'Blurred'}, {'tinted', 'Clear'}, {'solid', 'Solid'}}),
		slider('Tint', 'glass_strength', 'How much color the glass has', 0.1, 0.95, 0.05, percent),
		slider('Shadow', 'shadow', nil, 0, 1.5, 0.1, percent),
		slider('Size in a window', 'scale', nil, 0.7, 2, 0.05, percent),
		slider('Size in fullscreen', 'scale_fullscreen', nil, 0.7, 2.5, 0.05, percent),
	}}
end
local function motion()
	return {title = 'Motion', keep_open = true, search = false, items = {
		choice('Style', 'motion', 'Calm moves the same way without the bounce', {{'springy', 'Springy'}, {'calm', 'Calm'}, {'off', 'Off'}}),
		choice('Speed', 'speed', nil, {{'relaxed', 'Relaxed'}, {'normal', 'Normal'}, {'snappy', 'Snappy'}}),
		choice('Pointer effects', 'pointer', 'How much panels and icons move for the pointer', {{'off', 'Off'}, {'subtle', 'Subtle'}, {'full', 'Full'}}),
		toggle('Draw on every refresh', 'display_sync', 'Smoother while a film plays, uses more of the GPU. From the next start'),
	}}
end

local names = {
	{'menu', 'Menu', 'menu'}, {'subtitles', 'Subtitles', 'subtitles'}, {'audio', 'Audio', 'audio'}, {'video', 'Video tracks', 'video'}, {'profiles', 'Profiles', 'profiles'},
	{'chapters', 'Chapters', 'chapters'}, {'previous-chapter', 'Previous chapter', 'chevron_left'}, {'next-chapter', 'Next chapter', 'chevron_right'},
	{'previous', 'Previous file', 'previous'}, {'play-pause', 'Play and pause', 'play'}, {'next', 'Next file', 'next'}, {'speed', 'Speed', 'speed'}, {'quality', 'Stream quality', 'quality'},
	{'loop-playlist', 'Loop playlist', 'loop_playlist'}, {'loop-file', 'Loop file', 'loop_file'}, {'shuffle', 'Shuffle', 'shuffle'}, {'playlist', 'Playlist', 'playlist'},
	{'open-file', 'Open a file', 'open'}, {'search', 'Keys and commands', 'search'}, {'settings', 'Settings', 'settings'}, {'fullscreen', 'Fullscreen', 'fullscreen'},
}
local function buttons(k, title)
	return function()
		return {title = title, keep_open = true, search = false, foot = 'Click to show or hide, Ctrl+Up and Ctrl+Down to move', build = function()
			local on, at, by = {}, {}, {}
			for n in A.opt[k]:gmatch('[^,%s]+') do on[#on + 1] = n at[n] = #on end
			for _, n in ipairs(names) do by[n[1]] = n end
			local items = {}
			local function save() config.set(k, table.concat(on, ',')) menu.refresh() end
			for i, n in ipairs(on) do
				-- Buttons of scripts have names that are not in the list.
				local d = by[n] or {n, n}
				items[i] = {title = d[2], icon = d[3], active = true, actions = {{name = 'move_up', icon = 'arrow_up'}, {name = 'move_down', icon = 'arrow_down'}}, run = function(e)
					local to = e.action == 'move_up' and i - 1 or e.action == 'move_down' and i + 1
					if to then if on[to] then on[i], on[to] = on[to], on[i] end else table.remove(on, i) end
					save()
				end}
			end
			if #items > 0 then items[#items].separator = true end
			for _, d in ipairs(names) do
				if not at[d[1]] then items[#items + 1] = {title = d[2], icon = d[3], muted = true, run = function() on[#on + 1] = d[1] save() end} end
			end
			return items
		end}
	end
end
local function layout()
	return {title = 'Layout', keep_open = true, search = false, items = {
		choice('Timeline', 'timeline', 'A panel of its own, or inside the middle pill', {{'island', 'Own panel'}, {'pill', 'In the pill'}}),
		choice('Right end of it', 'duration', nil, {{'remaining', 'Time left'}, {'total', 'Length'}}),
		{title = 'Buttons on the left', icon = nil, open = buttons('left', 'Left')},
		{title = 'Buttons in the middle', open = buttons('pill', 'Middle')},
		{title = 'Buttons on the right', open = buttons('right', 'Right')},
		choice('Volume panel', 'volume', nil, {{'right', 'Right edge'}, {'no', 'Off'}}),
		choice('Title and window buttons', 'top_bar', nil, {{'no-border', 'Without a border'}, {'always', 'Always'}, {'never', 'Never'}}),
		choice('Thin progress line', 'progress', 'Along the bottom while the controls are hidden', {{'windowed', 'In a window'}, {'fullscreen', 'In fullscreen'}, {'always', 'Always'}, {'never', 'Never'}}),
		slider('Its height', 'progress_size', nil, 1, 8, 1, px),
	}}
end
local function behaviour()
	return {title = 'Behavior', keep_open = true, search = false, items = {
		toggle('Show events in a pill', 'event_pill', 'Volume, seeking, tracks and so on'),
		choice('Where it shows up', 'event_pill_position', nil, {{'top', 'Top'}, {'bottom', 'Bottom'}}),
		slider('How long it stays', 'event_duration', nil, 0.4, 5, 0.2, seconds),
		toggle('Show the title on open', 'title_on_load'),
		toggle('Lift subtitles', 'move_subtitles', 'Above the controls. Styled subtitles stay where they are'),
		toggle('Names of buttons', 'tooltips'),
		toggle('Right click opens the menu', 'right_click_menu', 'Unless input.conf gives the right button something else'),
		toggle('Click the video to pause', 'click_to_pause', 'From the next start'),
		toggle('Type to search in menus', 'search_as_you_type', 'Otherwise / starts a search'),
		toggle('Menu from input.conf', 'menu_from_input_conf', 'Uses lines that end in #! Title, as uosc does'),
		{title = 'Distances and steps', heading = true},
		slider('Opens this close', 'proximity_in', 'How near the pointer has to be', 20, 300, 5, px),
		slider('Stays this close', 'proximity_out', nil, 20, 400, 5, px),
		slider('Volume step', 'volume_step', 'For the wheel', 1, 10, 1, plain),
		slider('Speed step', 'speed_step', 'For the wheel', 0.05, 0.5, 0.05, plain),
		slider('Seek step', 'timeline_step', 'For the wheel on the timeline', 1, 60, 1, seconds),
	}}
end

function M.menu()
	return {title = 'Settings', type = 'settings', width = 300, search = false, bar = true, items = {
		{title = 'Looks', icon = 'palette', open = look},
		{title = 'Motion', icon = 'motion', open = motion},
		{title = 'Layout', icon = 'layout', open = layout},
		{title = 'Behavior', icon = 'sliders', open = behaviour, separator = true},
		{title = 'Open aura.conf', icon = 'file', run = function() if config.save_all() then files.show(config.path()) end end},
		{title = 'Reset everything', icon = 'reset', items = {
			{title = 'Put every setting back', icon = 'check', run = config.reset},
			{title = 'Keep mine', icon = 'close', run = function() end},
		}},
	}}
end

return M
