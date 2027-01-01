-- Folders: listing them in the order people expect, and going to the next file in one.
local mp = require('mp')
local utils = require('mp.utils')
local A = require('lib/app')
local M = {}
local windows = mp.get_property('platform') == 'windows'
M.windows = windows
M.mac = mp.get_property('platform') == 'darwin'

function M.is_url(path) return path ~= nil and path:find('^%a[%w.+-]+://') ~= nil end

-- What a torrent comes as, and what it is inside of one (lib/torrent.lua).
-- mpv takes a magnet link for a name in the folder it was started in, and puts that folder in front.
function M.magnet(path)
	local at = (path or ''):lower():find('magnet:%?')
	-- And it turns the slashes of addresses inside into one backslash.
	return at and (path:sub(at):gsub('\\', '/'):gsub('(%a+):/+', '%1://')) or nil
end
function M.is_torrent(path)
	local p = (path or ''):lower()
	return M.magnet(p) ~= nil or p:find('^torrent://') ~= nil or p:find('%.torrent$') ~= nil or p:find('^https?://[^?#]+%.torrent[?#]') ~= nil
end
-- What a file is called, without its ending. Addresses of the web rarely say it, so there the title has to do.
function M.stem(path)
	if M.is_url(path) and not path:find('^torrent://') then return mp.get_property('media-title', '') end
	return (path:match('[^/\\]*$'):gsub('%.[^.]+$', ''):gsub('%%(%x%x)', function(h) return path:find('^torrent://') and string.char(tonumber(h, 16)) or '%' .. h end))
end

function M.current()
	local path = mp.get_property('path')
	if not path or M.is_url(path) then return path end
	if M.magnet(path) then return M.magnet(path) end
	return mp.command_native({'normalize-path', path}) or path
end

function M.split(path)
	local dir, name = utils.split_path(path)
	return dir, name
end

local function set(list)
	local t = {}
	for _, e in ipairs(list or {}) do t[tostring(e):lower()] = true end
	return t
end
local kinds
-- mpv knows which endings are what.
function M.kinds()
	if not kinds then
		kinds = {
			video = set(mp.get_property_native('video-exts')), audio = set(mp.get_property_native('audio-exts')),
			image = set(mp.get_property_native('image-exts')), playlist = set(mp.get_property_native('playlist-exts')),
			sub = set(mp.get_property_native('sub-auto-exts')), archive = set(mp.get_property_native('archive-exts')), torrent = {torrent = true},
		}
		for _, e in ipairs({'srt', 'ass', 'ssa', 'vtt', 'sub', 'idx', 'sup', 'smi', 'mks', 'lrc', 'txt'}) do kinds.sub[e] = true end
	end
	return kinds
end
function M.kind(name, ...)
	local e = name:match('%.([^.]+)$')
	if not e then return nil end
	for _, k in ipairs({...}) do if M.kinds()[k][e:lower()] then return k end end
end

-- "Episode 2" before "Episode 10".
local function key(name) return (name:lower():gsub('%d+', function(d) return ('0'):rep(math.max(0, 12 - #d)) .. d end)) end
function M.sort(names)
	local keys = {}
	for _, n in ipairs(names) do keys[n] = key(n) end
	table.sort(names, function(a, b) if keys[a] == keys[b] then return a < b end return keys[a] < keys[b] end)
	return names
end

function M.list(dir, ...)
	local wanted = {...}
	local dirs, files = utils.readdir(dir, 'dirs'), utils.readdir(dir, 'files')
	if not dirs and not files then return nil end
	local function shown(n) return A.opt.show_hidden or n:sub(1, 1) ~= '.' and not (windows and (n:sub(1, 1) == '$' or n == 'System Volume Information')) end
	local d, f = {}, {}
	for _, n in ipairs(dirs or {}) do if shown(n) then d[#d + 1] = n end end
	for _, n in ipairs(files or {}) do if shown(n) and M.kind(n, unpack(wanted)) then f[#f + 1] = n end end
	return M.sort(d), M.sort(f)
end

function M.join(dir, name) return utils.join_path(dir, name) end

function M.parent(dir)
	local d = dir:gsub('[/\\]+$', '')
	if d == '' or (windows and d:match('^%a:$')) or d:match('^[/\\][/\\][^/\\]+$') then return nil end
	local up = utils.split_path(d)
	if up == '' or up == '.' then return nil end
	return up
end

function M.drives()
	local t = {}
	for c = 67, 90 do
		local d = string.char(c) .. ':/'
		if utils.file_info(d) then t[#t + 1] = d end
	end
	return t
end

-- Folders that were pinned, in the order they were.
local function pins() return require('lib/store').open('folders') end
local function same(a, b) return a:gsub('[/\\]+', '/'):gsub('/$', ''):lower() == b:gsub('[/\\]+', '/'):gsub('/$', ''):lower() end
function M.pinned() return pins():get('pinned') or {} end
function M.is_pinned(dir) for i, d in ipairs(M.pinned()) do if same(d, dir) then return i end end end
function M.pin(dir, on)
	local t, at = {}, M.is_pinned(dir)
	for i, d in ipairs(M.pinned()) do if i ~= at then t[#t + 1] = d end end
	if on then t[#t + 1] = dir end
	pins():set('pinned', #t > 0 and t or nil)
	require('ui/start').collect()
end
function M.name(dir) local d = dir:gsub('[/\\]+$', '') return d:match('[^/\\]+$') or dir end

-- The next file of the folder, or the first ('first') or last ('last').
function M.neighbour(by)
	local path = M.current()
	if not path or M.is_url(path) then return nil end
	local dir, name = M.split(path)
	local _, files = M.list(dir, 'video', 'audio', 'image')
	if not files or #files == 0 then return nil end
	if by == 'first' then return M.join(dir, files[1]) elseif by == 'last' then return M.join(dir, files[#files]) end
	local at
	for i, n in ipairs(files) do if n == name then at = i end end
	if not at then return nil end
	if A.shuffle and #files > 1 then
		local to = math.random(#files - 1)
		return M.join(dir, files[to >= at and to + 1 or to])
	end
	local to = at + by
	if to < 1 or to > #files then
		if mp.get_property('loop-playlist') == 'no' then return nil end
		to = (to - 1) % #files + 1
	end
	return M.join(dir, files[to])
end

function M.make(dir)
	mp.command_native({name = 'subprocess', playback_only = false, capture_stdout = true, capture_stderr = true, args = windows and {'cmd', '/c', 'mkdir', (dir:gsub('/', '\\'))} or {'mkdir', '-p', dir}})
	return utils.file_info(dir) ~= nil
end

-- To the recycle bin, never for good. Calls done(ok).
function M.trash(path, done)
	local args
	if windows then
		args = {'powershell', '-NoProfile', '-Command', "Add-Type -AssemblyName Microsoft.VisualBasic; [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile('"
			.. path:gsub("'", "''"):gsub('\226\128[\152\153]', '%0%0') .. "', 'OnlyErrorDialogs', 'SendToRecycleBin')"}
	elseif mp.get_property('platform') == 'darwin' then
		args = {'osascript', '-e', 'on run a', '-e', 'tell application "Finder" to delete (POSIX file (item 1 of a))', '-e', 'end run', path}
	else args = {'gio', 'trash', path} end
	mp.command_native_async({name = 'subprocess', args = args, playback_only = false, capture_stdout = true, capture_stderr = true}, function(ok, r)
		local fine = ok and r and r.status == 0
		if not fine then require('mp.msg').error('could not move to the bin: ' .. path .. ' ' .. (r and r.stderr or '')) end
		if done then done(fine) end
	end)
end

local function start(args) mp.command_native_async({name = 'subprocess', args = args, detach = true, playback_only = false}, function() end) end
function M.show(path)
	if windows then start({'explorer', '/select,', (path:gsub('/', '\\'))})
	elseif mp.get_property('platform') == 'darwin' then start({'open', '-R', path})
	else start({'xdg-open', (M.split(path))}) end
end
function M.browse(url)
	if windows then start({'rundll32', 'url.dll,FileProtocolHandler', url})
	elseif mp.get_property('platform') == 'darwin' then start({'open', url})
	else start({'xdg-open', url}) end
end

return M
