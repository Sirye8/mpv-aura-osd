-- For things played from the web: quality, reloading, catching up with a live stream.
local mp = require('mp')
local utils = require('mp.utils')
local A = require('lib/app')
local files = require('lib/files')
local M = {}

local function url() local p = mp.get_property('path') return files.is_url(p) and p or nil end
local function say(...) require('menus/init').say(...) end

-- What yt-dlp said about this video, which mpv keeps. It is long, so it is read once for each address.
local known, known_for = nil, nil
local function heights()
	local path = url()
	if known_for == path then return known end
	known_for, known = path, nil
	local r = mp.get_property_native('user-data/mpv/ytdl/json-subprocess-result')
	local json = r and r.stdout and utils.parse_json(r.stdout)
	if type(json) ~= 'table' or type(json.formats) ~= 'table' then return nil end
	local best, list = {}, {}
	for _, f in ipairs(json.formats) do
		local h = tonumber(f.height)
		if h and h > 0 and f.vcodec ~= 'none' then
			if not best[h] then best[h] = 0 list[#list + 1] = h end
			best[h] = math.max(best[h], tonumber(f.fps) or 0)
		end
	end
	table.sort(list, function(a, b) return a > b end)
	if #list > 0 then known = {list = list, fps = best} end
	return known
end
mp.register_event('start-file', function() known, known_for = nil, nil end)

-- Loads the same thing again and goes back to where it was.
local function again()
	local pos, duration = mp.get_property_number('time-pos'), mp.get_property_number('duration')
	local live = not duration or duration <= 0 or not mp.get_property_bool('seekable')
	local path = mp.get_property('path')
	local function back()
		mp.unregister_event(back)
		-- When it can't be loaded, the next file is another one.
		if pos and not live and mp.get_property('path') == path then mp.commandv('seek', pos, 'absolute') end
	end
	mp.register_event('file-loaded', back)
	A.run('playlist-play-index', 'current')
end

function M.reload()
	if not mp.get_property('path') then return end
	say('reset', 'Reloading')
	again()
end

-- As far forward as there is something to play.
function M.live()
	local c = mp.get_property_native('demuxer-cache-state')
	local ranges = c and c['seekable-ranges']
	local last = ranges and ranges[#ranges]
	if last and last['end'] then mp.commandv('seek', math.max(0, last['end'] - 2), 'absolute') say('live', 'Caught up') return end
	M.reload()
end

function M.quality()
	local wanted = mp.get_property('ytdl-format', '')
	local cap = tonumber(wanted:match('height<=%??(%d+)'))
	local found = heights()
	local items = {{title = 'Best', active = cap == nil, run = function()
		mp.set_property('ytdl-format', '')
		if url() then again() end
	end}}
	local list = found and found.list or {}
	if not found then for h in A.opt.qualities:gmatch('%d+') do list[#list + 1] = tonumber(h) end end
	for _, h in ipairs(list) do
		local fps = found and found.fps[h] or 0
		items[#items + 1] = {title = h .. 'p', hint = fps > 0 and string.format('%d fps', fps + 0.5) or nil, active = cap == h, value = h, run = function()
			mp.set_property('ytdl-format', string.format('bestvideo[height<=?%d]+bestaudio/best[height<=?%d]', h, h))
			if url() then again() end
		end}
	end
	local now = mp.get_property_number('video-params/h')
	return {title = 'Quality', type = 'stream-quality', items = items, search = false, foot = url() and now and 'Playing at ' .. now .. 'p' or 'Used for the next stream'}
end

function M.menu()
	local path = url()
	return {title = 'Stream', items = {
		{title = 'Quality', icon = 'quality', open = M.quality},
		{title = 'Catch up with live', icon = 'live', run = M.live},
		{title = 'Reload', icon = 'reset', run = M.reload, separator = true},
		{title = 'Copy the link', icon = 'copy', run = function() mp.set_property('clipboard/text', path) say('copy', 'Copied') end},
		{title = 'Open in the browser', icon = 'open_new', run = function() if path and path:find('^https?://') then files.browse(path) end end},
	}}
end

return M
