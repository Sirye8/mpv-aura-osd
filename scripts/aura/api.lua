-- What keys and other scripts can ask for. The messages are those of uosc, so scripts made for it work here too.
local mp = require('mp')
local utils = require('mp.utils')
local msg = require('mp.msg')
local A = require('lib/app')
local menu = require('ui/menu')
local M = {}

-- The menus are only loaded once one is opened.
local function menus() return require('menus/init') end

local overwritten = {}
local function do_or(name, fn)
	local other = overwritten[name]
	if other then mp.command(other) else fn() end
end

function A.menu(name, from) do_or(name, function() menus().show(name, from) end) end
-- A page that starts at something: a folder, or what to look for.
function A.menu_at(name, what)
	if menu.on then menu.close() end
	menu.pointing = false
	local data = menus()[name](what)
	data.type = name
	menu.open(data)
end
function A.act(name) do_or(name, menus().act[name]) end

--[[ Keys ]]

for _, name in ipairs({'menu', 'subtitles', 'audio', 'video', 'playlist', 'chapters', 'editions', 'audio-device', 'stream-quality', 'stream', 'open-file', 'open-link', 'items', 'keybinds', 'profiles',
	'picture', 'settings', 'download-subtitles', 'load-subtitles', 'load-audio', 'load-video', 'open-folder', 'playlists', 'history', 'bookmarks', 'dialogue', 'speed', 'sleep', 'subtitle-style', 'sound', 'looks', 'shaders', 'clip', 'music', 'torrent'}) do
	mp.add_key_binding(nil, name, function() A.menu(name) end)
end
for _, name in ipairs({'next', 'prev', 'first', 'last', 'next-file', 'prev-file', 'first-file', 'last-file', 'shuffle', 'delete-file-next', 'delete-file-prev', 'delete-file-quit',
	'show-in-directory', 'open-config-directory', 'copy-to-clipboard', 'paste', 'paste-to-open', 'paste-to-playlist', 'screenshot', 'reload', 'live', 'close-file', 'close-file-now', 'bookmark', 'crop', 'ab-loop', 'pause-after-line', 'save-clip', 'private', 'music-view', 'lyrics', 'visualizer', 'lyrics-earlier', 'lyrics-later'}) do
	mp.add_key_binding(nil, name, function() A.act(name) end)
end
-- For keys made for uosc: Rich Presence has already had its say then.
for _, name in ipairs({'next', 'prev'}) do
	mp.add_key_binding(nil, name .. '-now', function() do_or(name, menus().act[name .. '-now']) end)
end
local function at_pointer() A.menu('menu', {kind = 'pointer', x = A.mouse.x, y = A.mouse.y}) end
mp.add_key_binding(nil, 'menu-blurred', at_pointer)
-- A key that input.conf uses for something else stays with that.
function M.right_click(on)
	if on then mp.add_key_binding('mbtn_right', 'context-menu', at_pointer) else mp.remove_key_binding('context-menu') end
end
for name, fn in pairs({
	['menu-prev'] = function() menu.step(-1) end, ['menu-next'] = function() menu.step(1) end,
	['menu-prev-page'] = function() menu.step(-8) end, ['menu-next-page'] = function() menu.step(8) end,
	['menu-start'] = function() menu.step(-1e6) end, ['menu-end'] = function() menu.step(1e6) end,
	['menu-activate'] = menu.activate, ['menu-back'] = menu.back, ['menu-close'] = menu.close,
}) do mp.add_key_binding(nil, name, function() if menu.on then fn() end end, {repeatable = true}) end

--[[ Menus of other scripts ]]

-- uosc takes names of Material icons.
local icon = {
	subtitles = 'subtitles', closed_caption = 'subtitles', audiotrack = 'music', music_note = 'music', graphic_eq = 'audio', headphones = 'audio', speaker = 'device', theaters = 'video', movie = 'video',
	image = 'image', list = 'playlist', list_alt = 'playlist', queue_music = 'playlist', playlist_play = 'playlist', bookmark = 'chapters', bookmarks = 'chapters', bookmark_border = 'chapters', high_quality = 'quality', hd = 'quality',
	tune = 'sliders', build = 'sliders', settings = 'settings', folder = 'folder', folder_open = 'open', file_open = 'open', insert_drive_file = 'file', description = 'file', search = 'search', close = 'close', clear = 'close',
	check = 'check', done = 'check', check_box = 'check', delete = 'remove', remove = 'remove', add = 'add', edit = 'edit', refresh = 'reset', replay = 'reset', restart_alt = 'reset', sync = 'reset', cached = 'reset',
	download = 'download', cloud_download = 'download', file_download = 'download', language = 'globe', public = 'globe', link = 'globe', info = 'info', help = 'info', warning = 'warning', error = 'warning',
	content_copy = 'copy', copy_all = 'copy', content_paste = 'paste', content_paste_go = 'paste', arrow_upward = 'arrow_up', arrow_downward = 'arrow_down', arrow_back = 'arrow_left', chevron_left = 'chevron_left', chevron_right = 'chevron_right',
	expand_more = 'chevron_down', expand_less = 'chevron_up', play_arrow = 'play', pause = 'pause', skip_next = 'next', skip_previous = 'previous', shuffle = 'shuffle', repeat_one = 'loop_file', ['repeat'] = 'loop_playlist',
	fullscreen = 'fullscreen', speed = 'speed', volume_up = 'volume_high', photo_camera = 'camera', palette = 'palette', keyboard = 'keyboard', power_settings_new = 'power', schedule = 'clock', history = 'clock',
	hourglass_empty = 'loading', hourglass_top = 'loading', open_in_new = 'open_new', bolt = 'motion', storage = 'drive', computer = 'drive', account_circle = 'profiles', person = 'profiles', switch_account = 'profiles',
}
local own = require('lib/icons')
local function icon_for(name) if type(name) ~= 'string' then return nil end return icon[name] or own[name] and name or nil end
M.icon_for = icon_for

local function execute(command, ...)
	if type(command) == 'table' then
		local c = {}
		for i, w in ipairs(command) do c[i] = tostring(w) end
		for _, w in ipairs({...}) do c[#c + 1] = tostring(w) end
		mp.commandv(unpack(c))
	elseif command ~= nil then mp.command(tostring(command)) end
end

local function plain(event)
	local e = {}
	for k, v in pairs(event) do if k ~= 'item' then e[k] = v end end
	return e
end

local convert
local function convert_items(list, root, data)
	local out = {}
	for i, v in ipairs(list or {}) do
		if type(v) == 'table' then
			local item = {}
			for k, x in pairs(v) do item[k] = x end
			item.title = v.title and tostring(v.title) or v.hint and '' or ''
			item.hint = v.hint and tostring(v.hint) or nil
			item.icon = icon_for(v.icon)
			item.active = v.active and true or nil
			item.run, item.open, item.kind, item.get, item.set = nil, nil, nil, nil, nil
			if v.items then
				item.items = nil
				item.sub = v
				item.open = function() return convert(v, root) end
			end
			if v.actions then
				item.actions = {}
				for n, a in ipairs(v.actions) do item.actions[n] = {name = a.name, icon = icon_for(a.icon), label = a.label} end
			end
			out[#out + 1] = item
		end
	end
	return out
end

function convert(from, root)
	root = root or from
	local data = {title = from.title, type = from.type or (from == root and 'unknown' or nil), id = from.id, keep_open = from.keep_open, selected_index = from.selected_index, foot = from.footnote,
		search = from.search_style == 'disabled' and false or from.search_style == 'palette' and 'always' or nil, placeholder = from.search_style == 'palette' and from.title or nil,
		bind_keys = from.bind_keys, query = from.search_suggestion, from = from}
	data.items = convert_items(from.items, root, data)
	if from.item_actions then
		data.item_actions = {}
		for n, a in ipairs(from.item_actions) do data.item_actions[n] = {name = a.name, icon = icon_for(a.icon), label = a.label} end
	end
	local function tell(event, how)
		event.menu_id = from.id
		if type(how) == 'string' and how ~= 'callback' or type(how) == 'table' then return false end
		if type(root.callback) ~= 'table' then return true end
		local c = {'script-message-to'}
		for _, w in ipairs(root.callback) do c[#c + 1] = tostring(w) end
		c[#c + 1] = utils.format_json(event)
		mp.commandv(unpack(c))
		return true
	end
	data.callback = type(root.callback) == 'table' or nil
	data.run = function(event)
		if data.callback then return tell(plain(event)) end
		if not event.modifiers and not event.action then execute(event.value) end
	end
	if from.on_search then
		data.on_search = function(q) if not tell({type = 'search', query = q}, from.on_search) then execute(from.on_search, q) end end
		data.on_enter = from.search_debounce == 'submit'
	end
	if from.on_paste then data.on_paste = function(s) if not tell({type = 'paste', value = s}, from.on_paste) then execute(from.on_paste, s) end end end
	if from.on_move then
		data.on_move = function(at, by)
			if not at or not data.items[at + by] then return end
			if not tell({type = 'move', from_index = at, to_index = at + by}, from.on_move) then execute(from.on_move, at, at + by) end
		end
	end
	if from.on_close and from == root then data.on_close = function() if not tell({type = 'close'}, from.on_close) then execute(from.on_close) end end end
	if data.bind_keys then
		data.on_key = function(k, item, index)
			tell({type = 'key', id = k, key = k:match('[^+]+$'), modifiers = k:match('^(.+)%+') , selected_item = item and {index = index, value = item.value} or nil})
		end
	end
	return data
end

local function parse(json, name)
	local data = utils.parse_json(json or '')
	if type(data) == 'table' and type(data.items) == 'table' then return data end
	msg.error(name .. ': this is not a menu')
end

local function open_path(id)
	-- Goes down to the page with this id.
	local function seek(items, trail)
		for _, item in ipairs(items or {}) do
			if item.items then
				local here = {unpack(trail)}
				here[#here + 1] = item
				if item.id == id or (not item.id and item.title == id) then return here end
				local found = seek(item.items, here)
				if found then return found end
			end
		end
	end
	local root = menu.page().data.from
	local way = root and seek(root.items, {})
	for _, item in ipairs(way or {}) do menu.push(convert(item, root)) end
end

local function message(name, fn) mp.register_script_message(name, function(...)
	local ok, why = pcall(fn, ...)
	if not ok then msg.error(name .. ': ' .. tostring(why)) end
end) end

message('open-menu', function(json, submenu)
	local data = parse(json, 'open-menu')
	if not data then return end
	menu.pointing = false
	menu.open(convert(data))
	if submenu and submenu ~= '' then open_path(submenu) end
end)
message('update-menu', function(json)
	local data = parse(json, 'update-menu')
	if data and menu.is_open(data.type or 'unknown') then menu.update(convert(data), function(item) return item.open() end) end
end)
message('select-menu-item', function(kind, index, id) if menu.is_open(kind) and not menu.pointing then menu.select(tonumber(index), id) end end)
message('close-menu', function(kind) if menu.is_open(kind ~= '' and kind or nil) then menu.close() end end)
message('show-submenu', function(id) menus().submenu(id) end)
message('show-submenu-blurred', function(id) menus().submenu(id, {kind = 'pointer', x = A.mouse.x, y = A.mouse.y}) end)
message('open-file-menu', function() A.menu('open-file') end)
-- Coming back from a page of another script that our menu opened.
message('menu-back', function() menus().show('menu') end)
-- Any of our own menus by name, for scripts that don't want to know about bindings.
message('show-menu', function(name) menus().show(name) end)

--[[ Buttons and panels ]]

message('set-button', function(name, json)
	local data = utils.parse_json(json or '')
	if type(data) ~= 'table' then A.buttons[name] = nil A.request() return end
	A.buttons[name] = function()
		if data.hide then return nil end
		local known = icon_for(data.icon)
		return {icon = known, label = not known and tostring(data.badge or data.icon or name):sub(1, 6) or nil, tip = data.tooltip, active = data.active, keep = 4, width = not known and 54 or nil, action = function() execute(data.command) end}
	end
	A.request()
end)
message('overwrite-binding', function(name, command) overwritten[name] = command ~= '' and command or nil end)

local function parts(list)
	local t = {}
	for id in (list and list ~= '' and list or 'timeline,controls,volume,top_bar'):gmatch('[%w_]+') do t[id] = true end
	return t
end
local flash = mp.add_timeout(1.5, function() A.pinned = A.was_pinned or false A.was_pinned = nil A.reveal() A.request() end)
flash:kill()
function M.flash()
	if A.was_pinned == nil then A.was_pinned = A.pinned end
	A.pinned = true
	flash:kill()
	flash:resume()
	A.reveal()
	A.request()
end
function M.pin(on)
	A.was_pinned = nil
	flash:kill()
	A.pinned = on
	A.reveal()
	A.request()
end
message('set-look', function(key, value) require('lib/link').change(key, value) end)
message('flash-elements', function() M.flash() end)
message('toggle-elements', function() M.pin(not A.pinned) end)
message('set-min-visibility', function(v) M.pin((tonumber(v) or 0) > 0) end)
-- Each script that wants something gone says so under its own name.
local wishes = {}
message('disable-elements', function(id, list)
	wishes[id or ''] = list and list ~= '' and parts(list) or nil
	A.disabled = {}
	for _, t in pairs(wishes) do for k in pairs(t) do A.disabled[k] = true end end
	A.reveal()
	A.request()
end)
-- The key stays free for whoever wants it at any time; while the button is there, `skip_key` does the same.
mp.add_key_binding(nil, 'skip', function() if not require('lib/skips').skip() then menus().say('info', 'Nothing to skip here') end end)
mp.add_key_binding(nil, 'toggle-ui', function() M.pin(not A.pinned) end)
mp.add_key_binding(nil, 'flash-ui', M.flash)
mp.add_key_binding(nil, 'flash-timeline', M.flash)

return M
