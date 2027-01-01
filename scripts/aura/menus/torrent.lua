-- The episodes of a torrent, its numbers, and the guide for getting the program that fetches torrents.
local mp = require('mp')
local A = require('lib/app')
local files = require('lib/files')
local menu = require('ui/menu')
local torrent = require('lib/torrent')
local store = require('lib/store')
local M = {}

local function say(...) require('menus/init').say(...) end
local function name_of(t, f)
	-- The folder of a season says something, the one around everything doesn't.
	local folder, leaf = f.path:match('^(.*)/([^/]*)$')
	leaf = (leaf or f.path):gsub('%.[^.]+$', '')
	return folder and folder:match('[^/]*$') ~= t.name and folder:match('[^/]*$') .. '  ' .. leaf or leaf
end

function M.episodes(t, run, closed)
	local items = {}
	local history = A.opt.history and store.allowed() and store.open('history') or nil
	local next_one
	for i, f in ipairs(t.videos) do
		local e = history and history:get(torrent.path_of(t, f))
		if e then next_one = e.done and i + 1 or i end
		items[i] = {title = name_of(t, f), hint = e and (e.done and 'Watched' or require('lib/history').hint(e)) or torrent.size(f.size), icon = e and e.done and 'check' or 'play', run = function() run(f) end}
	end
	if next_one and items[next_one] then items[next_one].active = true end
	return {title = t.name or 'Torrent', type = 'torrent', items = items, width = 460, on_close = closed, foot = A.opt.torrent_queue and 'The others follow in the playlist' or nil}
end

function M.guide()
	local there = torrent.program()
	local function line(title, icon, last) return {title = title, icon = icon, selectable = false, separator = last} end
	return {title = there and 'Torrents' or 'To play torrents', type = 'torrent', search = false, keep_open = true, width = 460, build = function()
		there = torrent.program()
		if there then
			return {
				line('The torrent program is in place', 'check', true),
				{title = torrent.wanted and 'Play the torrent now' or 'Open a link', icon = 'play', keep_open = false, run = function()
					local path = torrent.wanted
					torrent.wanted = nil
					if path then A.run('loadfile', path) else menu.open(require('menus/init')['open-link']()) end
				end},
				{title = 'Show its folder', icon = 'folder', run = function() files.show(torrent.home()) end},
				{title = 'Remove it', icon = 'remove', run = function() torrent.remove() say('check', 'Removed') menu.close() end},
			}
		end
		local items = {
			line('A small program of this project does the fetching', 'download'),
			line('It runs only while a torrent plays, and keeps it in memory', 'info'),
			line('Others in the torrent can see your internet address', 'person'),
			line(A.opt.torrent_upload > 0 and 'It gives back up to ' .. math.floor(A.opt.torrent_upload) .. ' KB/s while you watch' or 'It gives nothing back, as you set it', 'globe'),
			line('Open only what you are allowed to have', 'warning', true),
		}
		if torrent.state then items[#items + 1] = line(torrent.state .. '...', 'download')
		else
			items[#items + 1] = {title = 'Get it', hint = 'From GitHub, its sum is checked', icon = 'download', run = function()
				torrent.install(function(ok, why)
					if not ok then M.why = why else M.why = nil end
					if menu.is_open() and menu.page().data.type == 'torrent' then if ok then menu.open(M.guide()) else menu.refresh() end
					else say(ok and 'check' or 'warning', ok and 'Torrents can be played now' or why) end
				end)
				menu.refresh()
			end}
			if M.why then items[#items + 1] = line(M.why, 'warning') end
			items[#items + 1] = {title = 'I have it already', hint = 'Put it in this folder', icon = 'folder', run = function() require('lib/update').make(torrent.home()) files.show(torrent.home()) end}
		end
		if files.windows then items[#items + 1] = line('Windows may ask about it once, since it isn\'t signed', 'info') end
		return items
	end}
end

-- What goes on, while one plays.
function M.now()
	return {title = 'Torrent', type = 'torrent-now', search = false, keep_open = true, width = 340, build = function()
		local n, o = torrent.numbers or {}, torrent.open
		if not o then return {{title = 'No torrent is playing', selectable = false}} end
		local function fact(title, hint, icon, last) return {title = title, hint = hint, icon = icon, selectable = false, separator = last} end
		local s = torrent.ahead()
		local items = {
			fact('Coming in', torrent.size(n.down or 0) .. '/s', 'download'),
			fact('Going out', torrent.size(n.up or 0) .. '/s', 'globe'),
			fact('People', string.format('%d of %d', n.peers or 0, n.seen or 0), 'person'),
			fact('Ready', string.format('%d:%02d', s / 60, s % 60), 'timer'),
			fact('In memory', torrent.size((torrent.status.memory or 0) + ((mp.get_property_native('demuxer-cache-state') or {})['total-bytes'] or 0)), 'info', true),
		}
		if #o.torrent.videos > 1 then
			items[#items + 1] = {title = 'Episodes', icon = 'playlist', hint = tostring(#o.torrent.videos), open = function()
				return M.episodes(o.torrent, function(f)
					local path = 'torrent://' .. o.torrent.hash .. '/' .. f.index .. '/'
					for i, e in ipairs(mp.get_property_native('playlist') or {}) do if e.filename:sub(1, #path) == path then mp.set_property_number('playlist-pos', i - 1) return menu.close() end end
					A.run('loadfile', torrent.path_of(o.torrent, f))
					menu.close()
				end)
			end}
		end
		items[#items + 1] = {title = 'Copy the link', icon = 'copy', run = function()
			mp.set_property('clipboard/text', o.torrent.source:find('^magnet:') and o.torrent.source or 'magnet:?xt=urn:btih:' .. o.torrent.hash)
			say('copy', 'Copied')
		end}
		items[#items + 1] = {title = 'Options', icon = 'settings', open = function() return require('menus/settings').page('Torrents') end}
		return items
	end}
end

return M
