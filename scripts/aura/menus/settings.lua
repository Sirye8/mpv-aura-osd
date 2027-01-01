-- The settings, shown live: every change is on screen at once and kept in aura.conf.
local A = require('lib/app')
local config = require('lib/config')
local menu = require('ui/menu')
local theme = require('lib/theme')
local files = require('lib/files')
local store = require('lib/store')
local link = require('lib/link')
local M = {}

local function get(k) return function() return A.opt[k] end end
local function set(k) return function(v) config.set(k, v) end end
local function row(kind, title, k, help, more)
	local r = {kind = kind, title = title, help = help, key = k, get = get(k), set = set(k)}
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

-- A page shows what most people look for; the rest is one step further in, and a search finds both.
local pages = {}
local function keys_in(rows, out)
	out = out or {}
	for _, r in ipairs(rows) do if r.key then out[#out + 1] = r.key end end
	return out
end
local function page(title, icon, rows, more, note)
	pages[#pages + 1] = {title = title, icon = icon, rows = rows, more = more, note = note}
end
local function open_page(p)
	return function()
		local items = {}
		for _, r in ipairs(p.rows()) do items[#items + 1] = r end
		local rest = p.more and p.more() or {}
		if #rest > 0 then
			items[#items + 1] = {title = 'More options', icon = nil, open = function() return {title = p.title .. ': more', keep_open = true, search = false, items = rest} end}
		end
		items[#items].separator = true
		items[#items + 1] = {title = 'Reset this page', muted = true, run = function()
			config.reset(keys_in(rest, keys_in(p.rows())))
			menu.refresh()
		end}
		return {title = p.title, keep_open = true, search = false, items = items}
	end
end

--[[ Looks ]]

-- A color by hue, strength and light. The hue is remembered, since gray has none.
local hues = {}
local function mixer(title, k)
	local function parts()
		local v = (A.opt[k]:gsub('^#', ''))
		if not theme.is_hex(v) then v = theme.presets[v] or theme.presets.violet end
		local h, s2, l = theme.to_hsl(v)
		local was = hues[k]
		if was and was.hex == v then return was.h, was.s, was.l end
		return h, s2, l
	end
	local function put(h, s2, l)
		local hex = theme.from_hsl(h, s2, l)
		hues[k] = {hex = hex, h = h, s = s2, l = l}
		config.set(k, hex)
	end
	return {
		{title = title, heading = true},
		{kind = 'slider', title = 'Color', key = k, min = 0, max = 355, step = 5, show = function(v) return string.format('%d°', v) end, get = function() return (parts()) end, set = function(v) local _, s2, l = parts() put(v, s2, l) end},
		{kind = 'slider', title = 'Strength', min = 0, max = 1, step = 0.02, show = percent, get = function() return (select(2, parts())) end, set = function(v) local h, _, l = parts() put(h, v, l) end},
		{kind = 'slider', title = 'Light', min = 0, max = 1, step = 0.02, show = percent, get = function() return (select(3, parts())) end, set = function(v) local h, s2 = parts() put(h, s2, v) end},
	}
end
local function own_theme()
	local items = {}
	for _, list in ipairs({mixer('Ground', 'theme_ground'), mixer('Words', 'theme_ink'), mixer('Accent', 'accent')}) do for _, r in ipairs(list) do items[#items + 1] = r end end
	return {title = 'Your own theme', keep_open = true, search = false, items = items}
end

page('Looks', 'palette', function()
	local colors = {{'theme', 'Of the theme'}, {'picture', 'Of the cover or film'}}
	if require('lib/system').accent or require('mp').get_property('platform') == 'windows' then colors[3] = {'system', 'Of Windows'} end
	for _, n in ipairs({'violet', 'blue', 'teal', 'green', 'amber', 'orange', 'red', 'pink', 'graphite'}) do colors[#colors + 1] = {n, (n:gsub('^%l', string.upper)), theme.ass(theme.rgb(theme.presets[n]))} end
	return {
		{title = 'Theme', key = 'theme', hint = A.opt.theme == 'custom' and 'Your own' or A.opt.theme == 'system' and 'Like the system' or (theme.themes[A.opt.theme] or theme.themes.dark)[1], open = function()
			return {title = 'Theme', keep_open = true, search = false, build = function()
				local items = {}
				for _, n in ipairs(theme.order) do
					local t = theme.themes[n]
					items[#items + 1] = {title = t and t[1] or n == 'system' and 'Like the system' or 'Your own', value = n, active = A.opt.theme == n, separator = n == 'contrast' or n == 'paper', run = function()
						-- Each theme comes with an accent that goes with it.
						if t and t[3] then config.set('accent', 'theme', true) elseif A.opt.accent == 'theme' then config.set('accent', 'violet', true) end
						config.set('theme', n, true)
						A.apply()
						if n == 'custom' then menu.push(own_theme()) else menu.refresh() end
					end}
				end
				return items
			end}
		end},
		choice('Accent', 'accent', 'Any other color goes in aura.conf, like accent=8f7bff', colors),
		choice('Glass', 'glass', 'Blurred needs vo=gpu-next. Clear has no blur, solid lets nothing through', {{'live', 'Blurred'}, {'tinted', 'Clear'}, {'solid', 'Solid'}}),
		slider('Tint', 'glass_strength', 'How much color the glass has', 0.1, 0.95, 0.05, percent),
		slider('Size in a window', 'scale', nil, 0.7, 2, 0.05, percent),
		slider('Size in fullscreen', 'scale_fullscreen', nil, 0.7, 2.5, 0.05, percent),
	}
end, function()
	return {
		slider('Blur', 'glass_blur', nil, 0.1, 2.5, 0.1, percent),
		slider('Bent edges', 'glass_bend', 'Like thick glass', 0, 1, 0.05, percent),
		slider('Color fringe', 'glass_fringe', 'At bent edges', 0, 1, 0.05, percent),
		slider('Highlight', 'glass_highlight', 'The thin line around the glass', 0, 3, 0.1, percent),
		slider('Colors behind it', 'glass_color', nil, 0, 2, 0.1, percent),
		slider('Shadow', 'shadow', nil, 0, 1.5, 0.1, percent),
		slider('Roundness', 'roundness', nil, 0, 1, 0.05, percent),
		choice('Badges', 'badges', 'Resolution, HDR and sound beside the title', {{false, 'Off'}, {true, 'On'}}),
		choice('Clock in the corner', 'status_line', 'With when it ends, the speed and the battery', {{'off', 'Off'}, {'controls', 'With the controls'}, {'fullscreen', 'In fullscreen'}, {'always', 'Always'}}),
	}
end)

page('Glow', 'sparkle', function()
	return {
		choice('Glow on black bars', 'glow', 'The film, blurred, where it does not reach the edge', {{'off', 'Off'}, {'fullscreen', 'In fullscreen'}, {'always', 'Always'}}),
		slider('Strength', 'glow_strength', nil, 0.1, 1, 0.05, percent),
		slider('Softness', 'glow_spread', nil, 5, 150, 5, plain),
		slider('Warmth', 'glow_warmth', nil, -1, 1, 0.1, percent),
		slider('Darker to the edge', 'glow_edge', nil, 0, 1, 0.05, percent),
	}
end)

page('Motion', 'motion', function()
	return {
		choice('Style', 'motion', 'Calm moves the same way without the bounce', {{'springy', 'Springy'}, {'calm', 'Calm'}, {'off', 'Off'}}),
		choice('Speed', 'speed', nil, {{'relaxed', 'Relaxed'}, {'normal', 'Normal'}, {'snappy', 'Snappy'}}),
		choice('Pointer effects', 'pointer', 'How much panels and icons move for the pointer', {{'off', 'Off'}, {'subtle', 'Subtle'}, {'full', 'Full'}}),
		choice('Controls come in', 'entrance', nil, {{'slide', 'Slide'}, {'bounce', 'Bounce'}, {'zoom', 'Zoom'}, {'fade', 'Fade'}}),
		choice('Films open with', 'opening', nil, {{'off', 'Nothing'}, {'fade', 'Fade'}, {'curtain', 'Curtain'}, {'cinema', 'Cinema'}, {'iris', 'Iris'}}),
		toggle('Full frame rate', 'full_frame_rate', 'Panels move at the rate of the screen while a film plays'),
	}
end)

--[[ Layout ]]

local names = {
	{'menu', 'Menu', 'menu'}, {'subtitles', 'Subtitles', 'subtitles'}, {'audio', 'Audio', 'audio'}, {'video', 'Video tracks', 'video'}, {'profiles', 'Profiles', 'profiles'},
	{'chapters', 'Chapters', 'chapters'}, {'previous-chapter', 'Previous chapter', 'chevron_left'}, {'next-chapter', 'Next chapter', 'chevron_right'},
	{'previous', 'Previous file', 'previous'}, {'play-pause', 'Play and pause', 'play'}, {'next', 'Next file', 'next'}, {'speed', 'Speed', 'speed'}, {'quality', 'Stream quality', 'quality'},
	{'loop-playlist', 'Loop playlist', 'loop_playlist'}, {'loop-file', 'Loop file', 'loop_file'}, {'shuffle', 'Shuffle', 'shuffle'}, {'playlist', 'Playlist', 'playlist'},
	{'open-file', 'Open a file', 'open'}, {'search', 'Keys and commands', 'search'}, {'settings', 'Settings', 'settings'}, {'fullscreen', 'Fullscreen', 'fullscreen'},
	{'bookmark', 'Add a bookmark', 'chapters'}, {'dialogue', 'Dialogue', 'chat'}, {'sleep', 'Sleep timer', 'moon'}, {'crop', 'Black bars', 'crop'}, {'ab-loop', 'Repeat a part', 'loop_ab'},
	{'previous-frame', 'One frame back', 'frame_previous'}, {'next-frame', 'One frame forward', 'frame_next'},
}
local function buttons(k, title, all)
	local names = all or names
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
page('Layout', 'layout', function()
	return {
		choice('Timeline', 'timeline', 'A panel of its own, or inside the middle pill', {{'island', 'Own panel'}, {'pill', 'In the pill'}}),
		choice('Its line', 'timeline_style', 'Wavy and liquid move while they are on screen', {{'normal', 'Normal'}, {'thin', 'Thin'}, {'thick', 'Thick'}, {'wavy', 'Wavy'}, {'liquid', 'Liquid'}}),
		choice('Right end of it', 'duration', nil, {{'remaining', 'Time left'}, {'total', 'Length'}, {'finish', 'When it ends'}}),
		toggle('Most replayed', 'most_replayed', 'A curve above the timeline of YouTube videos'),
		{title = 'Buttons on the left', key = 'left', open = buttons('left', 'Left')},
		{title = 'Buttons in the middle', key = 'pill', open = buttons('pill', 'Middle')},
		{title = 'Buttons on the right', key = 'right', open = buttons('right', 'Right')},
		choice('Volume panel', 'volume', nil, {{'right', 'Right edge'}, {'no', 'Off'}}),
		choice('Title and window buttons', 'top_bar', nil, {{'no-border', 'Without a border'}, {'always', 'Always'}, {'never', 'Never'}}),
		choice('Thin progress line', 'progress', 'Along the bottom while the controls are hidden', {{'windowed', 'In a window'}, {'fullscreen', 'In fullscreen'}, {'always', 'Always'}, {'never', 'Never'}}),
	}
end, function()
	return {
		choice('Clock', 'clock', nil, {{'24', '24 hours'}, {'12', '12 hours'}}),
		slider('Height of the progress line', 'progress_size', nil, 1, 8, 1, px),
		slider('Opens this close', 'proximity_in', 'How near the pointer has to be', 20, 300, 5, px),
		slider('Stays this close', 'proximity_out', nil, 20, 400, 5, px),
	}
end)

--[[ Watching ]]

page('Music', 'music', function()
	return {
		toggle('Music view', 'music_view', 'For songs: the cover, the lyrics and something that moves'),
		choice('Cover', 'music_cover', nil, {{'rounded', 'Rounded'}, {'round', 'Round'}, {'off', 'Off'}}),
		toggle('Title and artist', 'music_title'),
		toggle('Lyrics', 'lyrics', 'From a file beside the song, from the song, or from the web'),
		slider('Size of the lyrics', 'lyrics_size', nil, 0.6, 2, 0.05, percent),
		choice('Visualizer', 'visualizer', nil, require('menus/music').shows),
		slider('Strength', 'visualizer_strength', nil, 0.3, 2, 0.05, percent),
		slider('Smoothness', 'visualizer_smoothness', nil, 0, 1, 0.05, percent),
		slider('Size', 'visualizer_size', nil, 0.3, 2, 0.05, percent),
	}
end, function()
	return {
		slider('Darkness behind it', 'music_dim', nil, 0.1, 0.9, 0.05, percent),
		choice('Visualizer colors', 'visualizer_color', nil, {{'cover', 'From the cover'}, {'accent', 'Accent'}}),
		choice('Pictures a second', 'visualizer_rate', 'More is smoother and costs more', {{'low', '30'}, {'calm', '60'}, {'screen', 'As the screen'}}),
		toggle('Visualizer for streams', 'visualizer_streams', 'Puts a filter that only measures behind your sound filters'),
		slider('All lyrics later', 'lyrics_offset', 'For headphones that are late, for example', -2, 2, 0.05, seconds),
	}
end)

local function how(title, k, help) return choice(title, k, help, {{'button', 'Button'}, {'auto', 'By itself'}, {'off', 'Off'}}) end
local function ask(title, k, help) return choice(title, k, help, {{'ask', 'Ask me'}, {'yes', 'Yes'}, {'no', 'No'}}) end
page('Watching', 'next', function()
	return {
		how('Openings', 'skip_openings', 'Also from the names of chapters, without the web'),
		how('Endings', 'skip_endings'),
		how('Recaps', 'skip_recaps'),
		how('Previews', 'skip_previews'),
		how('Sponsors', 'skip_sponsors', 'In YouTube videos, from SponsorBlock'),
		toggle('Cut off black bars', 'auto_crop', 'Looks for them in each film'),
	}
end, function()
	return {
		slider('Button stays for', 'skip_button_time', nil, 3, 30, 1, seconds),
		choice('Key for the button', 'skip_key', 'Only while the button is there. Yours in input.conf win', {{'ENTER', 'Enter'}, {'TAB', 'Tab'}, {'s', 'S'}, {'', 'None'}}),
		choice('After the sleep timer', 'sleep_action', nil, {{'pause', 'Pause'}, {'close', 'Close the file'}, {'quit', 'Quit'}}),
	}
end)
page('Web', 'globe', function()
	return {
		ask('Skip times', 'web_skips', 'AniSkip, IntroDB and SkipDB get the number of the series and the episode'),
		ask('Sponsors', 'web_sponsors', 'SponsorBlock gets the first letters of a scrambled video ID'),
		ask('Lyrics', 'web_lyrics', 'LRCLIB gets the artist, title, album and length'),
	}
end, function()
	return {{title = 'Forget the answers of the web', icon = nil, run = function() store.open('web'):clear() require('menus/init').say('check', 'Forgotten') end}}
end)

page('Start and history', 'home', function()
	return {
		choice('Start screen', 'start_screen', 'What is there when nothing plays', {{'full', 'Full'}, {'compact', 'Compact'}, {'off', 'Off'}}),
		choice('Its background', 'start_background', 'The blurred picture of the last film, or something calmer', {{'film', 'Last film'}, {'gradient', 'Gradient'}, {'plain', 'Plain'}}),
		slider('Recent films on it', 'start_recent', 'As many as there is room for', 0, 15, 1, function(v) return v == 0 and 'None' or plain(v) end),
		{title = 'Its buttons', key = 'start_buttons', open = buttons('start_buttons', 'Start screen', require('ui/start').buttons)},
		toggle('Pinned folders', 'start_pinned', 'Folders have a pin in the file browser'),
		toggle('Type to search', 'start_search', 'Letters look through what you watched, on the start screen'),
		toggle('Go back to it at the end', 'return_to_start', 'After the last file'),
		toggle('Remember what I watch', 'history', link.on and 'Only on this computer, and never files that are private in rich presence' or 'Only on this computer'),
	}
end)
-- What is remembered, each with its own way out.
local function subtitle_account()
	local subs = require('menus/subs')
	return {title = 'Account for subtitles', icon = 'person', hint = subs.who() or 'None', open = subs.setup}
end

local function kept_data()
	local function count(name) local n = 0 for _ in pairs(store.open(name).data) do n = n + 1 end return n end
	local function row(title, icon, n, what, clear)
		if n == 0 then return {title = title, icon = icon, hint = 'Nothing', selectable = false} end
		return {title = title, icon = icon, open = function()
			return {title = title, search = false, keep_open = true, items = {
				{title = what, icon = 'check', run = function() clear() menu.back() require('menus/init').say('check', 'Forgotten') end},
				{title = 'Keep', icon = 'close', run = function() menu.back() end},
			}}
		end}
	end
	local function empty(name) return function() store.open(name):clear() end end
	return {title = 'Saved data', keep_open = true, search = false, width = 340, foot = 'All of it is only on this computer', build = function()
		local start = require('ui/start')
		local items = {
			row('What I watched', 'history', count('history'), 'Forget all of it', function() require('lib/history').clear() start.collect() end),
			row('Bookmarks', 'chapters', count('bookmarks'), 'Remove them from every file', function() require('lib/watch').forget_all() end),
			row('Pinned folders', 'pin', #files.pinned(), 'Unpin all', function() empty('folders')() start.collect() end),
			row('Torrents', 'torrent', count('torrents'), 'Forget where they came from', empty('torrents')),
			row('Answers of the web', 'globe', count('web'), 'Forget all of them', empty('web')),
			row('Saved looks', 'palette', count('looks'), 'Remove all of them', empty('looks')),
			row('Subtitles, sound and picture', 'sliders', count('player'), 'Put them back', function()
				for _, g in ipairs({'subtitles', 'sound', 'picture'}) do require('lib/keep').reset(g) end
				empty('player')()
			end),
		}
		items[#items + 1] = subtitle_account()
		items[#items].separator = true
		items[#items + 1] = {title = 'Show the folder', icon = 'folder', run = function() files.show(store.dir()) end}
		return items
	end}
end

page('Mouse', 'tap', function()
	return {
		toggle('Click to pause', 'click_to_pause', 'From the next start'),
		choice('Hold to play faster', 'hold_speed', 'Keep the button down on the film', {{0, 'Off'}, {1.5, '1.5×'}, {2, '2×'}, {3, '3×'}}),
		choice('Double click at the sides', 'double_click_seek', 'Goes back at the left and forward at the right', {{0, 'Off'}, {5, '5 s'}, {10, '10 s'}, {30, '30 s'}}),
		toggle('Drag sideways to seek', 'drag_to_seek', 'With these on, a window moves by its title bar and not by the film'),
		toggle('Drag up and down', 'drag_up_down', 'Volume at the right, brightness at the left'),
		toggle('Drag subtitles up and down', 'drag_subtitles'),
		toggle('Zoom with Ctrl and the wheel', 'wheel_zoom', 'The middle button moves the picture, a middle click goes back'),
		toggle('Zoom snaps', 'zoom_snap', 'Stops at round sizes and where the window is full, without a gap at an edge'),
	}
end)
page('Clips and screenshots', 'cut', function()
	return {
		toggle('Preview of a screenshot', 'screenshot_preview', 'With buttons to copy, find or delete it'),
		choice('Clips are saved as', 'clip_format', nil, {{'video', 'Video'}, {'gif', 'GIF'}}),
		choice('Height of a video', 'clip_size', 'Nothing is made bigger', {{'source', 'As it is'}, {'1080', '1080'}, {'720', '720'}, {'480', '480'}}),
		choice('Quality', 'clip_quality', nil, {{'high', 'High'}, {'normal', 'Normal'}, {'small', 'Small file'}}),
		toggle('With sound', 'clip_sound'),
		toggle('With subtitles', 'clip_subtitles'),
		slider('Width of a GIF', 'clip_gif_width', nil, 240, 960, 80, plain),
		slider('Pictures a second in a GIF', 'clip_gif_fps', nil, 8, 30, 1, plain),
	}
end)
page('Behavior', 'sliders', function()
	return {
		toggle('Show events in a pill', 'event_pill', 'Volume, seeking, tracks and so on'),
		toggle('Also what mpv writes itself', 'mpv_messages', 'Messages of every key, and the lists of mpv, in this style'),
		toggle('Show the title on open', 'title_on_load'),
		toggle('Lift subtitles', 'move_subtitles', 'Above the controls while those are there'),
		toggle('Names of buttons', 'tooltips'),
		toggle('Right click opens the menu', 'right_click_menu', 'Unless input.conf gives the right button something else'),
	}
end, function()
	return {
		choice('Where events show up', 'event_pill_position', nil, {{'top', 'Top'}, {'bottom', 'Bottom'}}),
		slider('How long they stay', 'event_duration', nil, 0.4, 5, 0.2, seconds),
		toggle('Type to search in menus', 'search_as_you_type', 'Otherwise / starts a search'),
		toggle('Menu from input.conf', 'menu_from_input_conf', 'Uses lines that end in #! Title, as uosc does'),
		toggle('Hidden files in the browser', 'show_hidden'),
		toggle('Know signs ahead', 'signs_ahead', 'Reads once when they come, so that none shines through a panel'),
		slider('Volume step', 'volume_step', 'For the wheel', 1, 10, 1, plain),
		slider('Speed step', 'speed_step', 'For the wheel', 0.05, 0.5, 0.05, plain),
		slider('Seek step', 'timeline_step', 'For the wheel on the timeline', 1, 60, 1, seconds),
	}
end)

page('Torrents', 'torrent', function()
	local there = A.opt.torrent_program ~= '' or store.allowed() and require('mp.utils').file_info(store.dir() .. '/torrent') and require('lib/torrent').program()
	return {
		toggle('Play torrents', 'torrents', 'Magnet links and .torrent files'),
		{title = 'The program for it', icon = 'download', hint = there and 'In place' or 'Not here yet', open = function() return require('menus/torrent').guide() end},
		choice('Several films in one', 'torrent_pick', 'The first is the next one you haven\'t seen, if you saw some', {{'ask', 'Ask'}, {'first', 'The first'}}),
		toggle('The rest in the playlist', 'torrent_queue'),
		toggle('Get the next one ready', 'torrent_next', 'Its start, when this one is nearly over'),
		toggle('Subtitles from the torrent', 'torrent_subs'),
		slider('Give back', 'torrent_upload', 'While you watch. Nothing at all can make others send slower. That starts with the next torrent', 0, 1024, 16, function(v) return v == 0 and 'Nothing' or string.format('%d KB/s', v) end),
	}
end, function()
	return {
		choice('Memory', 'torrent_buffer', 'Automatic is two minutes ahead and never over 512 MB', {{'auto', 'Automatic'}, {'128', '128 MB'}, {'256', '256 MB'}, {'512', '512 MB'}, {'1024', '1 GB'}, {'2048', '2 GB'}}),
		choice('Speed and people', 'torrent_numbers', nil, {{'controls', 'With the controls'}, {'waiting', 'While it waits'}, {'always', 'Always'}, {'off', 'Off'}}),
	}
end)

page('Updates', 'download', function()
	local update = require('lib/update')
	local rows = {
		{title = 'Version', hint = A.version, selectable = false},
		ask('Look for new versions', 'update_check', 'Asks GitHub once a day. Nothing about you is sent'),
		toggle('Install them by itself', 'update_install', 'Settings, history and bookmarks stay as they are'),
		{title = 'Look now', icon = 'download', run = function() update.look(true) end},
	}
	if not link.on and update.can_get_rich() then
		rows[#rows].separator = true
		rows[#rows + 1] = {title = 'Get mpv-rich-presence', icon = 'person', help = 'Shows what you play on Discord and keeps your lists up to date', open = function()
			local data = {title = 'mpv-rich-presence', keep_open = false, foot = 'Shows what you play on Discord, from the next start of mpv', search = false, width = 380, empty = 'Asking GitHub…', items = {}}
			update.latest(update.rich, function(r, why)
				if not (menu.on and menu.page().data == data) then return end
				if not r then data.empty = why menu.refresh() return end
				menu.set_items({
					{title = string.format('Download and install v%s', r.version), hint = string.format('%.0f MB', r.size / 1048576), icon = 'download', run = function() update.get(update.rich, r) end},
					{title = 'Look at it on GitHub', icon = 'open_new', run = function() files.browse(r.page) end},
				})
			end)
			return data
		end}
	end
	return rows
end)

--[[ Looks that were kept ]]

local function saved() return store.open('looks') end
-- What a look is made of: everything on the pages about looks, and the colors of a theme of one's own.
local function look_rows()
	local rows = {{key = 'theme_ground', color = true}, {key = 'theme_ink', color = true}}
	for _, p in ipairs(pages) do
		if p.title == 'Looks' or p.title == 'Glow' or p.title == 'Motion' or p.title == 'Layout' then
			for _, list in ipairs({p.rows(), p.more and p.more() or {}}) do for _, r in ipairs(list) do if r.key then rows[#rows + 1] = r end end end
		end
	end
	return rows
end
-- One that was pasted can come from anybody: only what the menu itself could set gets in.
local function fits(r, v)
	if type(v) ~= type(A.opt[r.key]) then return nil end
	if r.key == 'theme' then return (v == 'system' or v == 'custom' or theme.themes[v]) and v or nil end
	if type(v) == 'string' and theme.is_hex((v:gsub('^#', ''))) and (r.color or r.key == 'accent') then return v end
	if r.color then return nil end
	if r.min then return math.max(r.min, math.min(r.max, v)) end
	if r.choices then for _, c in ipairs(r.choices) do if c[1] == v then return v end end return nil end
	return type(v) == 'string' and (v:gsub('[^%w_,%-]', '')) or v
end
local function wear(t)
	for _, r in ipairs(look_rows()) do
		local v = fits(r, t[r.key])
		if v ~= nil then config.set(r.key, v, true) end
	end
	A.apply()
end
local function mine() local t = {} for _, r in ipairs(look_rows()) do t[r.key] = A.opt[r.key] end return t end
local function say(...) require('menus/init').say(...) end

local function looks()
	local utils = require('mp.utils')
	return {title = 'Saved looks', keep_open = true, search = false, foot = 'Colors, glass, motion and layout in one', empty = 'None yet', build = function()
		local items, names_of = {}, {}
		for n in pairs(saved().data) do names_of[#names_of + 1] = n end
		table.sort(names_of)
		for _, n in ipairs(names_of) do
			items[#items + 1] = {title = n, icon = 'palette', value = n, actions = {{name = 'copy', icon = 'copy'}, {name = 'remove', icon = 'remove'}}, run = function(e)
				if e.action == 'remove' then saved():set(n, nil) menu.refresh()
				elseif e.action == 'copy' then require('mp').set_property('clipboard/text', utils.format_json(saved():get(n))) say('copy', 'Copied')
				else wear(saved():get(n)) end
			end}
		end
		if #items > 0 then items[#items].separator = true end
		items[#items + 1] = {title = 'Save how it looks now', icon = 'add', run = function()
			local n = 1
			while saved():get('Look ' .. n) do n = n + 1 end
			local name = 'Look ' .. n
			require('menus/init').ask_text('Name of this look', name, function(t) saved():set(t, mine()) end)
		end}
		items[#items + 1] = {title = 'Paste one', icon = 'paste', run = function()
			local t = utils.parse_json(menu.clipboard())
			if type(t) ~= 'table' or t.theme == nil then say('warning', 'That is no look') return end
			wear(t)
		end}
		return items
	end}
end

function M.menu()
	local items = {}
	for _, p in ipairs(pages) do items[#items + 1] = {title = p.title, icon = p.icon, open = open_page(p)} end
	items[#items].separator = true
	items[#items + 1] = {title = 'Saved looks', icon = 'editions', open = looks}
	items[#items + 1] = {title = 'Saved data', icon = 'drive', open = kept_data}
	items[#items + 1] = {title = 'Open aura.conf', icon = 'file', run = function() if config.save_all() then files.show(config.path()) end end}
	items[#items + 1] = {title = 'Reset everything', icon = 'reset', items = {
		{title = 'Put every setting back', icon = 'check', run = function() config.reset() end},
		{title = 'Keep mine', icon = 'close', run = function() end},
	}}
	return {title = 'Settings', type = 'settings', width = 330, search = true, placeholder = 'Search all settings', bar = true, items = items, deep = function()
		local all = {subtitle_account()}
		for _, p in ipairs(pages) do
			all[#all + 1] = {title = p.title, icon = p.icon, open = open_page(p)}
			for _, list in ipairs({p.rows(), p.more and p.more() or {}}) do
				for _, r in ipairs(list) do if not r.heading then r.keep_open = true r.hint = r.hint or p.title all[#all + 1] = r end end
			end
		end
		for i = #pages + 1, #items do all[#all + 1] = items[i] end
		return all
	end}
end
function M.page(title) for _, p in ipairs(pages) do if p.title == title then return open_page(p)() end end end

return M
