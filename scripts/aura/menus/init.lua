-- What every menu holds. Each function gives a menu, and `M.show` opens one or closes it again.
local mp = require('mp')
local utils = require('mp.utils')
local A = require('lib/app')
local menu = require('ui/menu')
local text = require('lib/text')
local files = require('lib/files')
local live = require('lib/props').get
local M = {}
local floor = math.floor

local function get(name, default) local v = mp.get_property_native(name) if v == nil then return default end return v end
local function say(icon, label, value) require('ui/pill').say('message', label, 2, icon, label, value) end
M.say = say

local function nice(name) return (name:gsub('^%l', string.upper)) end
local function upper(s) return s and s ~= '' and s:upper() or nil end

--[[ Rows that set a property of the player ]]

local function slider(title, prop, lo, hi, step, show, middle, icon)
	return {title = title, icon = icon, kind = 'slider', min = lo, max = hi, step = step, middle = middle, show = show,
		get = function() return live(prop, middle or lo) end, set = function(v) A.run('no-osd', 'set', prop, v) end}
end
local function toggle(title, prop, icon, on, off)
	return {title = title, icon = icon, kind = 'toggle',
		get = function() local v = live(prop) return v == true or v == (on or 'yes') or v == 'inf' end,
		set = function(v) A.run('no-osd', 'set', prop, v and (on or 'yes') or (off or 'no')) end}
end
local function ms(v) return string.format('%+d ms', floor(v * 1000 + 0.5)) end
local function percent(v) return string.format('%d%%', floor(v * 100 + 0.5)) end
local function whole(v) return string.format('%d', v) end

--[[ Tracks ]]

local function codec(t) return upper((t.codec or ''):gsub('hdmv_pgs_subtitle', 'pgs'):gsub('subrip', 'srt'):gsub('dvd_subtitle', 'vobsub'):gsub('^pcm.*', 'pcm')) end

local function track_items(kind, prop)
	prop = prop or kind
	local items = {}
	local now = get('current-tracks/' .. prop .. '/id')
	for _, t in ipairs(get('track-list', {})) do
		if t.type == (kind == 'sub2' and 'sub' or kind) and not t.albumart then
			local h = {}
			if t.title and t.lang then h[1] = upper(t.lang) end
			h[#h + 1] = codec(t)
			if t.type == 'video' and t['demux-h'] then h[#h + 1] = t['demux-w'] .. '×' .. t['demux-h'] end
			if t.type == 'audio' and t['demux-channel-count'] then h[#h + 1] = ({[1] = 'Mono', [2] = 'Stereo', [6] = '5.1', [8] = '7.1'})[t['demux-channel-count']] or t['demux-channel-count'] .. ' ch' end
			if t.forced then h[#h + 1] = 'Forced' end
			if t.external then h[#h + 1] = 'File' end
			items[#items + 1] = {
				title = t.title or upper(t.lang) or 'Track ' .. t.id, hint = table.concat(h, ' · '), active = t.id == now, value = t.id,
				actions = t.external and {{name = 'reload', icon = 'reset', label = 'Reload'}, {name = 'remove', icon = 'remove', label = 'Remove'}} or nil,
				run = function(e)
					if e.action then A.run(kind .. '-' .. e.action, t.id) return end
					-- A second click takes it off again.
					A.run('no-osd', 'set', prop == 'sub2' and 'secondary-sid' or ({sub = 'sid', audio = 'aid', video = 'vid'})[kind], t.id == now and 'no' or t.id)
				end,
			}
		end
	end
	return items
end

local function off_row(prop, on)
	return {title = 'Off', active = not on, separator = true, run = function() A.run('no-osd', 'set', prop, 'no') end}
end

function M.subtitles()
	return {
		title = 'Subtitles', type = 'subtitles', watch = {'track-list', 'current-tracks/sub/id'}, empty = 'No subtitles', width = 320,
		on_paste = function(s) A.run('sub-add', s) end,
		build = function()
			local items = track_items('sub')
			if #items > 0 then
				table.insert(items, 1, off_row('sid', get('current-tracks/sub/id')))
				items[#items].separator = true
			end
			items[#items + 1] = {title = 'Open a file', icon = 'open', open = function() return M.load('sub') end}
			items[#items + 1] = {title = 'Find online', icon = 'download', open = function() return require('menus/subs').menu() end}
			if #items > 2 then
				items[#items + 1] = {title = 'Second subtitles', icon = 'subtitles', open = M.second}
				items[#items + 1] = {title = 'How they look', icon = 'font', open = function() return require('menus/player').subtitle_style() end}
				items[#items + 1] = {title = 'Timing and size', icon = 'sliders', open = M.subtitle_options}
			end
			return items
		end,
	}
end
function M.second()
	return {title = 'Second subtitles', watch = {'track-list', 'current-tracks/sub2/id'}, build = function()
		local items = track_items('sub', 'sub2')
		for _, i in ipairs(items) do i.keep_open = true end
		table.insert(items, 1, off_row('secondary-sid', get('current-tracks/sub2/id')))
		if get('current-tracks/sub2/id') then
			items[#items].separator = true
			for _, r in ipairs(require('menus/player').second_style()) do items[#items + 1] = r end
		end
		return items
	end}
end
function M.subtitle_options()
	return {title = 'Timing and size', type = 'subtitle-options', watch = {'sub-delay', 'sub-scale', 'sub-pos', 'sub-visibility'}, keep_open = true, items = {
		toggle('Show', 'sub-visibility'),
		slider('Delay', 'sub-delay', -10, 10, 0.05, ms, 0),
		slider('Size', 'sub-scale', 0.3, 3, 0.05, percent, 1),
		slider('Position', 'sub-pos', 0, 100, 1, whole),
		{title = 'Reset', run = function() for k, v in pairs({['sub-delay'] = 0, ['sub-scale'] = 1, ['sub-pos'] = 100, ['sub-visibility'] = 'yes'}) do A.run('no-osd', 'set', k, v) end end},
	}}
end

function M.audio()
	return {
		title = 'Audio', type = 'audio', watch = {'track-list', 'current-tracks/audio/id'}, empty = 'No audio', width = 320,
		on_paste = function(s) A.run('audio-add', s) end,
		build = function()
			local items = track_items('audio')
			if #items > 0 then
				table.insert(items, 1, off_row('aid', get('current-tracks/audio/id')))
				items[#items].separator = true
			end
			items[#items + 1] = {title = 'Open a file', icon = 'open', open = function() return M.load('audio') end}
			items[#items + 1] = {title = 'Sound', icon = 'sliders', open = function() return require('menus/player').sound() end}
			items[#items + 1] = {title = 'Output device', icon = 'device', open = M['audio-device']}
			items[#items + 1] = slider('Delay', 'audio-delay', -5, 5, 0.05, ms, 0, 'clock')
			return items
		end,
	}
end
function M.video()
	return {title = 'Video', type = 'video', watch = {'track-list', 'current-tracks/video/id'}, on_paste = function(s) A.run('video-add', s) end, build = function()
		local items = track_items('video')
		items[#items + 1] = {title = 'Open a file', icon = 'open', open = function() return M.load('video') end}
		return items
	end}
end

M['audio-device'] = function()
	return {title = 'Output device', type = 'audio-device', watch = {'audio-device-list', 'audio-device'}, keep_open = true, build = function()
		local items, now, ao = {}, get('audio-device', 'auto'), get('current-ao', '')
		for _, d in ipairs(get('audio-device-list', {})) do
			if d.name == 'auto' or ao == '' or d.name:sub(1, #ao) == ao then
				items[#items + 1] = {title = d.name == 'auto' and 'Default' or d.description, value = d.name, active = d.name == now, run = function() A.run('no-osd', 'set', 'audio-device', d.name) end}
			end
		end
		return items
	end}
end

--[[ Moving around ]]

function M.chapters()
	return {title = 'Chapters', type = 'chapters', watch = {'chapter-list', 'chapter'}, empty = 'No chapters', keep_open = true, build = function()
		local items, now = {}, get('chapter', -1)
		for i, c in ipairs(get('chapter-list', {})) do
			items[i] = {title = c.title and c.title ~= '' and c.title or 'Chapter ' .. i, hint = text.time(c.time), value = i, active = i - 1 == now, run = function() A.run('no-osd', 'set', 'chapter', i - 1) end}
		end
		return items
	end}
end
function M.editions()
	return {title = 'Editions', type = 'editions', watch = {'edition-list', 'current-edition'}, empty = 'No editions', build = function()
		local items, now = {}, get('current-edition')
		for i, e in ipairs(get('edition-list', {})) do
			items[i] = {title = e.title or 'Edition ' .. (e.id + 1), value = e.id, active = e.id == now, run = function() A.run('no-osd', 'set', 'edition', e.id) end}
		end
		return items
	end}
end

local browse_lists
local function name_of(path) if files.is_url(path) then return path end local _, n = files.split(path) return n ~= '' and n or path end

function M.playlist()
	return {
		title = 'Playlist', type = 'playlist', watch = {'playlist', 'playlist-pos'}, empty = 'Nothing here yet', keep_open = true, width = 380,
		item_actions = {{name = 'move_up', icon = 'arrow_up'}, {name = 'move_down', icon = 'arrow_down'}, {name = 'remove', icon = 'remove'}},
		on_paste = function(s) A.run('loadfile', s, 'append-play') end,
		build = function()
			local items = {}
			for i, e in ipairs(get('playlist', {})) do
				items[i] = {title = e.title or name_of(e.filename), hint = tostring(i), value = e.id or i, active = e.current == true, copy = e.filename, run = function(ev)
					if ev.action == 'remove' then A.run('playlist-remove', i - 1)
					elseif ev.action == 'move_up' then if i > 1 then A.run('playlist-move', i - 1, i - 2) end
					elseif ev.action == 'move_down' then A.run('playlist-move', i - 1, i + 1)
					else A.run('playlist-play-index', i - 1) end
				end}
			end
			return items
		end,
	}
end
-- Lists that were saved, and lists lying in the folder of files.
local function kept_lists()
	local dir = files.join(require('lib/store').dir(), 'playlists')
	return dir, select(2, files.list(dir, 'playlist')) or {}
end
function M.playlists()
	return {title = 'Playlists', type = 'playlists', width = 340, empty = 'Nothing here yet', build = function()
		local dir, names = kept_lists()
		local items = {}
		for _, n in ipairs(names) do
			local path = files.join(dir, n)
			items[#items + 1] = {title = (n:gsub('%.[^.]+$', '')), icon = 'playlist', value = path, actions = {{name = 'remove', icon = 'remove', label = 'Remove'}}, run = function(e)
				if e.action == 'remove' then os.remove(path) menu.refresh() else A.run('loadlist', path) end
			end}
		end
		if #items > 0 then items[#items].separator = true end
		if A.p.playlist_count > 0 then
			items[#items + 1] = {title = 'What is in it now', icon = 'chapters', open = M.playlist}
			items[#items + 1] = {title = 'Save it', icon = 'add', hint = A.p.playlist_count .. (A.p.playlist_count == 1 and ' file' or ' files'), keep_open = true, run = function() M.ask_text('Name of the playlist', '', M.save_playlist) end}
		end
		items[#items + 1] = {title = 'Open one from a folder', icon = 'open', open = function() return browse_lists() end}
		return items
	end}
end
function M.save_playlist(name)
	local dir = kept_lists()
	if not utils.file_info(dir) then files.make(dir) end
	local lines = {'#EXTM3U'}
	for _, e in ipairs(get('playlist', {})) do
		local path = files.is_url(e.filename) and e.filename or mp.command_native({'normalize-path', e.filename}) or e.filename
		if e.title then lines[#lines + 1] = '#EXTINF:-1,' .. e.title:gsub('[\r\n]', ' ') end
		lines[#lines + 1] = path
	end
	local f = io.open(files.join(dir, (name:gsub('[<>:"/\\|?*%c]', ' '):gsub('[%s.]+$', '')) .. '.m3u8'), 'wb')
	if not f then say('warning', 'The playlist could not be saved') return end
	f:write(table.concat(lines, '\n'), '\n')
	f:close()
	say('playlist', 'Playlist saved', name)
end

function M.items() if A.p.playlist_count > 1 then return M.playlist() end return M['open-file']() end

function M.history(query)
	local history = require('lib/history')
	return {title = 'History', type = 'history', query = query, width = 440, search = true, empty = 'Nothing yet', item_actions = {{name = 'remove', icon = 'remove'}}, build = function()
		local items = {}
		for _, e in ipairs(history.list()) do
			items[#items + 1] = {title = e.title, hint = history.hint(e), icon = e.kind == 'audio' and 'music' or files.is_torrent(e.key) and 'torrent' or files.is_url(e.key) and 'globe' or 'video', value = e.key, copy = e.key, keep_open = false, run = function(ev)
				if ev.action == 'remove' then history.remove(e.key) require('ui/start').collect() menu.refresh() else history.play(e, ev.ctrl and 'again') end
			end}
		end
		if #items > 0 then
			items[#items].separator = true
			items[#items + 1] = {title = 'Clear the history', icon = 'remove', items = {
				{title = 'Forget all of it', icon = 'check', run = function() history.clear() require('ui/start').collect() end},
				{title = 'Keep it', icon = 'close', run = function() end},
			}}
		end
		return items
	end, foot = 'Ctrl starts from the beginning'}
end

--[[ Files ]]

local icon_for = {video = 'video', audio = 'music', image = 'image', playlist = 'playlist', sub = 'subtitles', archive = 'folder'}

-- One folder. `pick(path, event)` gets the file.
local function browse(dir, kinds, pick, title, whole_folder, only)
	local data = {title = title, type = 'files', empty = 'Nothing to open here', width = 420, search = true}
	local function go(to, keep) return function()
		local n = browse(to, kinds, pick, title, whole_folder, only)
		if keep then for i, item in ipairs(n.items) do if item.title == keep then n.selected_index = i end end end
		data.items, data.dir = n.items, n.dir
		menu.page().data.selected_index = n.selected_index
		menu.page().query = ''
		menu.set_items(n.items, n.title)
	end end
	if dir == 'drives' then
		data.title, data.items = 'Drives', {}
		for i, d in ipairs(files.drives()) do data.items[i] = {title = d:gsub('/', '\\'), icon = 'drive', keep_open = true, run = go(d)} end
		return data
	end
	local dirs, list = files.list(dir, unpack(kinds))
	local up = files.parent(dir)
	local items = {}
	local current = files.current()
	if up or files.windows then items[1] = {title = 'Up a folder', icon = 'arrow_up', keep_open = true, run = go(up or 'drives')} end
	if only == 'folder' and #(list or {}) > 0 then
		items[#items + 1] = {title = 'Play this folder', hint = #list .. (#list == 1 and ' file' or ' files'), icon = 'play', separator = true, run = function() A.run('loadfile', dir) end}
		data.selected_index = #items
	end
	for _, n in ipairs(dirs or {}) do
		local path = files.join(dir, n)
		local pinned = files.is_pinned(path)
		items[#items + 1] = {title = n, icon = 'folder', copy = path, keep_open = true, actions = {{name = 'pin', icon = pinned and 'unpin' or 'pin', label = pinned and 'Unpin' or 'Pin'}}, run = function(e)
			if e.action == 'pin' then
				files.pin(path, not files.is_pinned(path))
				say('pin', files.is_pinned(path) and 'On the start screen' or 'Not on the start screen any more', n)
				go(dir, n)()
				return
			end
			if whole_folder and (e.alt or e.ctrl) then A.run('loadfile', path, e.ctrl and 'append-play' or 'replace') if e.alt then menu.close() end return end
			go(path)()
		end}
	end
	for _, n in ipairs(list or {}) do
		local path = files.join(dir, n)
		local on = current and path:gsub('\\', '/') == current:gsub('\\', '/')
		items[#items + 1] = {title = n, icon = icon_for[files.kind(n, unpack(kinds))] or 'file', active = on or nil, copy = path, run = function(e) pick(path, e) end}
		if on then data.selected_index = #items end
	end
	if not dirs then data.empty = 'This folder can\'t be read' end
	data.items, data.dir = items, dir
	local d = dir:gsub('[/\\]+$', '')
	data.title = d:match('[^/\\]+$') or dir
	return data
end

local function start_folder(wanted)
	if wanted then return wanted end
	local path = files.current()
	if path and not files.is_url(path) then return (files.split(path)) end
	return mp.command_native({'expand-path', A.opt.open_folder})
end

M['open-file'] = function()
	local data = browse(start_folder(), {'video', 'audio', 'image', 'playlist', 'archive'}, function(path, e)
		A.run('loadfile', path, e.ctrl and 'append-play' or 'replace')
		if e.ctrl then say('add', 'Added', name_of(path)) end
	end, 'Open', true)
	data.type = 'open-file'
	data.foot = 'Ctrl adds to the playlist, Alt opens a whole folder'
	data.on_paste = function(s) menu.close() A.run('loadfile', s) end
	return data
end
M['open-folder'] = function(at)
	local data
	data = browse(start_folder(at), {'video', 'audio', 'image', 'torrent'}, function(path) A.run('loadfile', path) end, 'Open a folder', true, 'folder')
	data.type = 'open-folder'
	return data
end
browse_lists = function() return browse(start_folder(), {'playlist'}, function(path) A.run('loadlist', path) end, 'Playlists') end
function M.load(kind)
	return browse(start_folder(), (kind == 'sub' or kind == 'lyrics') and {'sub'} or kind == 'audio' and {'audio', 'video'} or {'video', 'image'}, function(path)
		if kind == 'lyrics' then require('lib/lyrics').open(path) else A.run(kind .. '-add', path) end
	end, 'Open')
end
M['load-subtitles'] = function() return M.load('sub') end
M['load-audio'] = function() return M.load('audio') end
M['load-video'] = function() return M.load('video') end
function M.torrent()
	local t = require('menus/torrent')
	return files.is_torrent(files.current()) and A.p.loaded and t.now() or t.guide()
end
function M.music() return require('menus/music').menu() end
M['open-link'] = function()
	local s = menu.clipboard()
	local data = {title = 'Open a link', type = 'open-link', search = 'always', placeholder = 'Paste or type a link', width = 460, query = (files.is_url(s) or files.is_torrent(s)) and s or '', empty = 'Ctrl+V pastes'}
	data.on_search = function(q)
		menu.page().all = q ~= '' and {
			{title = 'Play now', icon = 'play', run = function() A.run('loadfile', q) end},
			{title = 'Add to the playlist', icon = 'add', run = function() A.run('loadfile', q, 'append-play') end},
		} or {}
		menu.refresh()
	end
	mp.add_timeout(0, function() if menu.is_open() and menu.page().data == data then data.on_search(menu.page().query) end end)
	return data
end

--[[ Profiles that come in pairs, X and X-no. The state is what profiles write to script-opts as cycle-X. ]]

local ours = {}
function M.has_profiles()
	local names, found = {}, {}
	for _, p in ipairs(get('profile-list', {})) do names[p.name] = true end
	for n in pairs(names) do if n:sub(-3) == '-no' and names[n:sub(1, -4)] then found[#found + 1] = n:sub(1, -4) end end
	table.sort(found, function(a, b) return a:lower() < b:lower() end)
	return found
end
local function has_manager()
	for _, b in ipairs(get('input-bindings', {})) do if b.cmd and b.cmd:find('show-active-profiles', 1, true) then return true end end
end
function M.profiles()
	return {title = 'Profiles', type = 'profiles', watch = {'script-opts', 'user-data/persist_profiles'}, keep_open = true, empty = 'No profiles come in pairs (name and name-no)', width = 280, build = function()
		local items, state = {}, get('script-opts', {})
		if has_manager() then
			items[1] = {title = 'Keep for the next files', kind = 'toggle', separator = true, get = function() return live('user-data/persist_profiles') == true end,
				set = function() A.run('script-message', 'toggle-profile-persistence') end}
		end
		for _, n in ipairs(M.has_profiles()) do
			items[#items + 1] = {title = nice(n), kind = 'toggle', value = n,
				get = function()
					local v = live('script-opts', {})['cycle-' .. n]
					if v == nil then return ours[n] == true end
					return v ~= 'null' and v ~= ''
				end,
				set = function(on) if has_manager() then A.run('script-message', 'cycle-profiles', n .. ';' .. n .. '-no') return end
					ours[n] = on
					A.run('apply-profile', on and n or n .. '-no')
				end}
		end
		return items
	end}
end

--[[ Picture ]]

function M.picture()
	return {title = 'Picture', type = 'picture', keep_open = true, watch = {'video-aspect-override', 'video-rotate', 'deinterlace', 'brightness', 'contrast', 'saturation', 'gamma', 'hue', 'video-zoom', 'panscan', 'deband'}, items = {
		{title = 'Looks', icon = 'palette', open = function() return require('menus/player').looks() end},
		{title = 'Shaders', icon = 'wand', separator = true, open = function() return require('menus/player').shaders() end},
		{title = 'Aspect ratio', kind = 'choice', choices = {{-1, 'Default'}, {16 / 9, '16:9'}, {4 / 3, '4:3'}, {2.35, '2.35:1'}, {1, '1:1'}},
			get = function() local v = live('video-aspect-override', -1) for _, r in ipairs({16 / 9, 4 / 3, 2.35, 1}) do if math.abs(v - r) < 0.01 then return r end end return -1 end,
			set = function(v) A.run('no-osd', 'set', 'video-aspect-override', v == -1 and 'no' or v) end},
		{title = 'Rotate', kind = 'choice', choices = {{0, 'None'}, {90, '90°'}, {180, '180°'}, {270, '270°'}}, get = function() return live('video-rotate', 0) end, set = function(v) A.run('no-osd', 'set', 'video-rotate', v) end},
		slider('Zoom', 'video-zoom', -1, 2, 0.05, function(v) return percent(2 ^ v) end, 0),
		slider('Fill the screen', 'panscan', 0, 1, 0.05, percent, 0),
		{title = 'Colors', heading = true},
		slider('Brightness', 'brightness', -100, 100, 1, whole, 0),
		slider('Contrast', 'contrast', -100, 100, 1, whole, 0),
		slider('Saturation', 'saturation', -100, 100, 1, whole, 0),
		slider('Gamma', 'gamma', -100, 100, 1, whole, 0),
		slider('Hue', 'hue', -100, 100, 1, whole, 0),
		{title = 'Clean-up', heading = true},
		toggle('Smooth banding', 'deband'),
		toggle('Deinterlace', 'deinterlace'),
		{title = 'Reset', run = function()
			for _, k in ipairs({'brightness', 'contrast', 'saturation', 'gamma', 'hue', 'video-zoom', 'panscan', 'video-rotate'}) do A.run('no-osd', 'set', k, 0) end
			A.run('no-osd', 'set', 'video-aspect-override', 'no')
		end},
	}}
end

--[[ Things to do ]]

local function path_known() local p = files.current() return p and not files.is_url(p) and p end
local act = {}
M.act = act

local function go(by)
	if A.p.playlist_count > 1 then
		if A.shuffle then
			local n, at = A.p.playlist_count, get('playlist-pos', 0)
			local to = math.random(0, n - 2)
			A.run('playlist-play-index', to >= at and to + 1 or to)
		else A.run(by > 0 and 'playlist-next' or 'playlist-prev') end
		return true
	end
	local path = files.neighbour(by)
	if path then A.run('loadfile', path) return true end
	say('info', by > 0 and 'This is the last file' or 'This is the first file')
	return false
end
act['next-now'] = function() go(1) end
act['prev-now'] = function() go(-1) end
-- `uosc/next` comes back here as `next-now`. It is the only way to come back that Rich Presence knows for every file.
local function leave(name, by)
	local function now() go(by) end
	if mp.commandv('script-message-to', 'uosc', 'aura-asks') then A.leave('script-binding uosc/' .. name, now) else now() end
end
function act.next() leave('next', 1) end
function act.prev() leave('prev', -1) end
local function open_neighbour(by) local path = files.neighbour(by) if path then A.run('loadfile', path) end end
act['next-file'] = function() open_neighbour(1) end
act['prev-file'] = function() open_neighbour(-1) end
act['first-file'] = function() open_neighbour('first') end
act['last-file'] = function() open_neighbour('last') end
function act.first() if A.p.playlist_count > 1 then A.run('playlist-play-index', 0) else open_neighbour('first') end end
function act.last() if A.p.playlist_count > 1 then A.run('playlist-play-index', A.p.playlist_count - 1) else open_neighbour('last') end end
function act.shuffle()
	A.shuffle = not A.shuffle
	say('shuffle', 'Shuffle', A.shuffle and 'On' or 'Off')
end
local function delete(by)
	local path, at = path_known(), get('playlist-pos', 0)
	if not path then say('warning', 'Only files on this computer can be deleted') return end
	local listed = A.p.playlist_count > 1
	-- Leave the file first: Windows does not let go of one that is playing.
	local on = by and (listed and (by > 0 and at + 1 < A.p.playlist_count or by < 0 and at > 0) and 'list' or not listed and files.neighbour(by))
	if on == 'list' then mp.commandv(by > 0 and 'playlist-next' or 'playlist-prev') mp.commandv('playlist-remove', at)
	elseif on then mp.commandv('loadfile', on)
	else
		-- Without this mpv would leave before the file is gone.
		mp.set_property('idle', 'yes')
		mp.commandv('stop')
	end
	mp.add_timeout(0.4, function() files.trash(path, function(ok)
		if not by then mp.command('quit') return end
		say(ok and 'remove' or 'warning', ok and 'Moved to the bin' or 'Could not delete', name_of(path))
	end) end)
end
act['delete-file-next'] = function() delete(1) end
act['delete-file-prev'] = function() delete(-1) end
act['delete-file-quit'] = function() delete() end
act['show-in-directory'] = function() local p = path_known() if p then files.show(p) else say('info', 'This isn\'t a file on this computer') end end
act['open-config-directory'] = function() files.show(mp.command_native({'expand-path', '~~home/mpv.conf'})) end
act['copy-to-clipboard'] = function() local p = files.current() if p then mp.set_property('clipboard/text', p) say('copy', 'Copied') end end
local function paste(how)
	local s = menu.clipboard()
	if s == '' then say('paste', 'The clipboard is empty') return end
	local many = how == 'add' or (how == nil and A.p.playlist_count > 1)
	local n = 0
	for line in s:gmatch('[^\r\n]+') do
		n = n + 1
		A.run('loadfile', line, (many or n > 1) and 'append-play' or 'replace')
	end
	if many then say('add', 'Added to the playlist', n > 1 and tostring(n) or nil) end
end
function act.paste() paste() end
act['paste-to-open'] = function() paste('open') end
act['paste-to-playlist'] = function() paste('add') end
-- Leaves the film and goes to the start screen instead of closing the window.
act['close-file-now'] = function()
	mp.set_property('idle', 'yes')
	mp.set_property('force-window', 'yes')
	mp.command('stop')
end
act['close-file'] = function() if A.p.loaded then A.leave('script-binding ' .. A.name .. '/close-file-now', act['close-file-now']) end end
function act.bookmark() require('lib/watch').mark() end
function act.crop() require('lib/watch').crop() end
function act.private()
	if not files.current() then return end
	local link = require('lib/link')
	require('lib/history').private(not link.private())
	say('person', 'Private', link.private() and 'On' or 'Off')
end
act['ab-loop'] = function()
	A.run('no-osd', 'ab-loop')
	say('loop_ab', not A.p.loop_a and 'Repeat from here' or not A.p.loop_b and 'Repeating up to here' or 'Repeating is off')
end
act['pause-after-line'] = function()
	local lines = require('lib/lines')
	lines.pause_after(not lines.pausing)
	say('pause', 'Pause after each line', lines.pausing and 'On' or 'Off')
end
act['music-view'] = function() require('menus/music').view() end
function act.lyrics() require('menus/music').lyrics() end
function act.visualizer() require('menus/music').visualizer() end
act['lyrics-earlier'] = function() require('menus/music').shift(-0.1) end
act['lyrics-later'] = function() require('menus/music').shift(0.1) end
function act.screenshot()
	A.screenshot('subtitles', function(ok, r)
		-- With `mpv_messages` the log tells about it, as for every other key.
		if not ok then say('warning', 'The screenshot could not be saved')
		elseif not (A.opt.event_pill and A.opt.mpv_messages) then require('lib/clips').screenshot(r and r.filename or '') end
	end)
end
function act.clip() if require('lib/clips').mark() then A.menu('clip') end end
act['save-clip'] = function() require('lib/clips').save() end
function act.reload() require('menus/stream').reload() end
function act.live() require('menus/stream').live() end

--[[ The main menu ]]

-- Lines of input.conf that end in "#! Title" or "#! Folder > Title", as uosc has them.
local function from_input_conf()
	local path = mp.find_config_file('input.conf')
	local f = path and io.open(path, 'r')
	if not f then return nil end
	local root, by_command, folders = {}, {}, {}
	for line in f:lines() do
		local head, title = line:match('^(.-)%s*#[!]%s*(.-)%s*$')
		if not head then head, title = line:match('^(.-)%s*#menu:%s*(.-)%s*$') end
		if head then
			local key, cmd = head:match('^%s*(%S+)%s*(.-)%s*$')
			local list, parts = root, {}
			for part in (title .. '>'):gmatch('%s*(.-)%s*>') do parts[#parts + 1] = part end
			local id = ''
			for i = 1, #parts - 1 do
				id = id .. '>' .. parts[i]
				if not folders[id] then
					folders[id] = {title = parts[i], items = {}, id = id:sub(2)}
					list[#list + 1] = folders[id]
				end
				list = folders[id].items
			end
			local last = parts[#parts]
			if last == '---' then if #list > 0 then list[#list].separator = true end
			elseif cmd == '' and last ~= '' then list[#list + 1] = {title = last, heading = true}
			elseif cmd and cmd ~= '' and cmd ~= 'ignore' then
				local shown = key ~= '#' and key ~= '_' and key or nil
				if by_command[cmd] then
					local item = by_command[cmd]
					if shown then item.hint = item.hint and item.hint .. ', ' .. shown or shown end
				elseif last ~= '' then
					local item = {title = last, hint = shown, value = cmd, run = function() mp.command(cmd) end}
					by_command[cmd], list[#list + 1] = item, item
				end
			end
		end
	end
	f:close()
	return #root > 0 and root or nil
end

local function keys_of(name)
	for _, b in ipairs(get('input-bindings', {})) do
		if b.cmd == 'script-binding ' .. A.name .. '/' .. name and b.priority >= 0 and b.key ~= '' then return b.key end
	end
end
local function page_row(title, icon, name) return {title = title, icon = icon, hint = nil, open = function() return M[name]() end} end
local function do_row(title, icon, name) return {title = title, icon = icon, hint = keys_of(name), run = act[name]} end

local function tools()
	local items = {
		do_row('Screenshot', 'camera', 'screenshot'),
		A.p.film and A.p.duration and {title = 'Cut out a clip', icon = 'cut', open = function() return M.clip() end} or page_row('Sound', 'audio', 'sound'),
		page_row('Output device', 'device', 'audio-device'),
		{title = 'Statistics', icon = 'chart', run = function() A.command('stats/display-stats-toggle') end},
		do_row('Copy path or link', 'copy', 'copy-to-clipboard'),
		do_row('Show in folder', 'folder', 'show-in-directory'),
		do_row('Open the config folder', 'open_new', 'open-config-directory'),
	}
	if #get('edition-list', {}) > 1 then table.insert(items, 3, page_row('Editions', 'editions', 'editions')) end
	if path_known() then items[#items + 1] = {title = 'Move to the bin', icon = 'remove', items = {
		{title = 'Then play the next one', icon = 'next', run = act['delete-file-next']},
		{title = 'Then quit', icon = 'power', run = act['delete-file-quit']},
	}} end
	return {title = 'Tools', items = items}
end

local function default_menu()
	local items = {}
	local function add(row) items[#items + 1] = row end
	local loaded, url = A.p.loaded, files.is_url(files.current())
	if loaded then
		if not A.p.image then
			add(page_row('Subtitles', 'subtitles', 'subtitles'))
			add(page_row('Audio', 'audio', 'audio'))
		end
		local n = 0
		for _, t in ipairs(A.p.tracks) do if t.type == 'video' and not t.albumart then n = n + 1 end end
		if n > 1 then add(page_row('Video tracks', 'video', 'video')) end
		if #A.p.chapters > 0 then add(page_row('Chapters', 'chapters', 'chapters')) end
		if n > 0 then add(page_row('Picture', 'image', 'picture')) end
		if url and files.is_torrent(files.current()) then add(page_row('Torrent', 'torrent', 'torrent'))
		elseif url then add({title = 'Stream', icon = 'globe', open = function() return require('menus/stream').menu() end}) end
	end
	if loaded and A.p.has_audio and not A.p.film then add(page_row('Music', 'music', 'music')) end
	if loaded and not A.p.image then add({title = 'While watching', icon = 'timer', open = function() return require('menus/watch').watching() end}) end
	if #M.has_profiles() > 0 then add(page_row('Profiles', 'profiles', 'profiles')) end
	if #items > 0 then items[#items].separator = true end
	add(A.p.playlist_count > 0 and page_row('Playlist', 'playlist', 'playlist') or page_row('Playlists', 'playlist', 'playlists'))
	add(page_row('Open a file', 'open', 'open-file'))
	add(page_row('Open a link', 'globe', 'open-link'))
	if A.opt.history then add(page_row('History', 'history', 'history')) end
	items[#items].separator = true
	if loaded then add({title = 'Tools', icon = 'sliders', open = tools}) end
	add(page_row('Keys and commands', 'keyboard', 'keybinds'))
	local link = require('lib/link')
	if link.on then add({title = 'Rich presence', icon = 'person', run = function() link.open() end}) end
	add({title = 'Settings', icon = 'settings', open = function() return require('menus/settings').menu() end})
	if loaded then add({title = 'Close the file', icon = 'home', hint = keys_of('close-file'), run = act['close-file']}) end
	add({title = 'Quit', icon = 'power', run = function() A.leave('quit', function() mp.command('quit') end) end})
	return items
end
function M.menu()
	local own = A.opt.menu_from_input_conf and from_input_conf()
	return {type = 'menu', title = own and 'Menu' or nil, search = own and #own > 8 or false, items = own or default_menu(), width = 230}
end
-- A box for a few words. `done` gets what was typed. `more`: button, icon and help of the button, secret (only dots are
-- seen), after (runs once the box is gone).
function M.ask_text(title, now, done, more)
	more = more or {}
	local data = {title = title, search = 'always', placeholder = title, query = now or '', width = 380, search_only = true, secret = more.secret, field_icon = more.field_icon or 'edit', empty = more.help or ''}
	data.on_search = function(q)
		menu.page().all = q ~= '' and {{title = more.button or 'Save', icon = more.icon or 'check', help = more.help, keep_open = true, run = function()
			local words = menu.page().query
			if words == '' then return end
			done(words)
			menu.back()
			if more.after then more.after() end
		end}} or {}
		menu.refresh()
	end
	menu.push(data)
	data.on_search(data.query)
end
for name, fn in pairs({['subtitle-style'] = 'subtitle_style', sound = 'sound', shaders = 'shaders', looks = 'looks'}) do M[name] = function() return require('menus/player')[fn]() end end
for _, n in ipairs({'bookmarks', 'dialogue', 'speed', 'sleep', 'clip'}) do M[n] = function() return require('menus/watch')[n]() end end
function M.settings() return require('menus/settings').menu() end
M['stream-quality'] = function() return require('menus/stream').quality() end
function M.stream() return require('menus/stream').menu() end
M['download-subtitles'] = function() return require('menus/subs').menu() end

--[[ Everything at once ]]

local function human(key) return (key:gsub('MBTN_LEFT_DBL', 'Double click'):gsub('MBTN_RIGHT', 'Right click'):gsub('MBTN_LEFT', 'Click'):gsub('WHEEL_UP', 'Wheel up'):gsub('WHEEL_DOWN', 'Wheel down')) end

function M.keybinds()
	local items, seen, best = {}, {}, {}
	local function walk(list, trail)
		for _, item in ipairs(list) do
			if not item.heading then
				local data = item.items and {items = item.items} or item.open and trail == '' and item.title ~= 'Settings' and item.title ~= 'Open a file' and item.title ~= 'Open a link' and item.title ~= 'Keys and commands' and item.open()
				if item.title ~= 'Keys and commands' then
					items[#items + 1] = {title = item.title, hint = trail ~= '' and trail or item.hint, icon = item.icon, run = item.run, open = item.open, items = item.items, kind = item.kind, get = item.get, set = item.set,
						choices = item.choices, min = item.min, max = item.max, step = item.step, middle = item.middle, show = item.show}
				end
				if data then walk(data.items or data.build(), trail == '' and item.title or trail .. ' > ' .. item.title) end
			end
		end
	end
	walk(default_menu(), '')
	items[#items].separator = true
	-- The binding that counts for a key is the one with the highest priority.
	for _, b in ipairs(get('input-bindings', {})) do
		if b.priority >= 0 and b.cmd and b.cmd ~= 'ignore' and b.cmd ~= '' and not b.cmd:find('aura%-menu') and not (b.section or ''):find('aura_glass') then
			local was = best[b.key]
			if not was or b.priority > was.priority or (b.priority == was.priority and not b.is_weak) then best[b.key] = b end
		end
	end
	local rows = {}
	for key, b in pairs(best) do
		local row = seen[b.cmd]
		if row then row.hint = row.hint .. ', ' .. human(key)
		else
			row = {title = b.comment and b.comment ~= '' and not b.comment:find('^!') and b.comment or b.cmd, hint = human(key), icon = 'keyboard', run = function() mp.command(b.cmd) end}
			seen[b.cmd], rows[#rows + 1] = row, row
		end
	end
	table.sort(rows, function(a, b) return a.title:lower() < b.title:lower() end)
	for _, r in ipairs(rows) do items[#items + 1] = r end
	return {title = 'Keys and commands', type = 'keybinds', search = 'always', placeholder = 'Search everything', items = items, width = 520}
end

-- uosc opens its own menu at a page; the names of the pages here are close enough.
function M.submenu(id, from)
	menu.open(M.menu(), from)
	for _, item in ipairs(menu.page().all) do
		if (item.id or item.title or ''):lower() == (id or ''):lower() then
			menu.push(item.items and {title = item.title, items = item.items} or item.open())
			return
		end
	end
end

function M.show(name, from)
	if not M[name] then require('mp.msg').error('there is no menu called ' .. tostring(name)) return end
	if menu.is_open(name) then menu.close() return end
	menu.pointing = from ~= nil
	local data = M[name]()
	if not data then return end
	data.type = name
	menu.open(data, from)
end

return M
