-- Helpers while watching: bookmarks, black bars, the sleep timer, and what others replay most.
local mp = require('mp')
local utils = require('mp.utils')
local A = require('lib/app')
local files = require('lib/files')
local link = require('lib/link')
local store = require('lib/store')
local text = require('lib/text')
local M = {marks = {}}
local max, min, floor = math.max, math.min, math.floor

local function say(...) require('ui/pill').say('message', ...) end
local function cards() return require('ui/cards') end

--[[ Bookmarks ]]

local key
-- Private files keep theirs only until they are closed.
local function kept() return key and not link.private() and store.allowed() end
local function save()
	if kept() then store.open('bookmarks'):set(key, #M.marks > 0 and M.marks or nil) end
	M.version = (M.version or 0) + 1
	A.request()
end
function M.mark()
	local t = mp.get_property_number('time-pos')
	if not t or not A.p.loaded then return end
	local m = {t = floor(t * 100) / 100}
	M.marks[#M.marks + 1] = m
	table.sort(M.marks, function(a, b) return a.t < b.t end)
	save()
	cards().show({key = 'mark', icon = 'chapters', text = 'Bookmark at ' .. text.time(t), time = 5, buttons = {
		{'Name it', function() M.rename(m) end}, {'Undo', function() M.unmark(m) end}}})
end
function M.unmark(m) for i, o in ipairs(M.marks) do if o == m then table.remove(M.marks, i) end end save() end
function M.forget_all() M.marks = {} store.open('bookmarks'):clear() M.version = (M.version or 0) + 1 A.request() end
function M.rename(m)
	local menus, menu = require('menus/init'), require('ui/menu')
	if not menu.on then menu.open({title = 'Bookmark', items = {}}) end
	menus.ask_text('Name of the bookmark', m.name, function(s) m.name = s save() end)
end

--[[ Black bars. mpv can cut them off without touching the decoding. ]]

local looking
local function apply(w, h, x, y, W, H, by_itself)
	local top, sides = H - h, W - w
	if top < H * 0.03 and sides < W * 0.03 then
		if not by_itself then say('crop', 2, 'crop', 'No black bars') end
		return
	end
	-- A dark scene looks like bars everywhere.
	if w < W * 0.5 or h < H * 0.5 then
		if not by_itself then say('crop', 2, 'crop', 'Too dark here to tell') end
		return
	end
	mp.set_property('video-crop', string.format('%dx%d+%d+%d', w, h, x, y))
	cards().show({key = 'crop', icon = 'crop', text = 'Black bars cut off', time = 5, buttons = {{'Undo', function() mp.set_property('video-crop', '') end}}})
end

-- From the picture on screen, for what ffmpeg can't open.
local function crop_from_screen(by_itself)
	local ok, ffi = pcall(require, 'ffi')
	local shot = ok and A.grab_now('video')
	if not shot then return end
	local p, W, H, stride = ffi.cast('const uint8_t*', shot.data), shot.w, shot.h, shot.stride
	local function dark_row(y) local n = 0 for x = 0, W - 1, 4 do local i = y * stride + x * 4 if max(p[i], p[i + 1], p[i + 2]) > 26 then n = n + 1 end end return n < W / 4 * 0.01 end
	local function dark_col(x) local n = 0 for y = 0, H - 1, 4 do local i = y * stride + x * 4 if max(p[i], p[i + 1], p[i + 2]) > 26 then n = n + 1 end end return n < H / 4 * 0.01 end
	local y0, y1, x0, x1 = 0, H, 0, W
	while y0 < H / 2 and dark_row(y0) do y0 = y0 + 1 end
	while y1 > H / 2 and dark_row(y1 - 1) do y1 = y1 - 1 end
	while x0 < W / 2 and dark_col(x0) do x0 = x0 + 1 end
	while x1 > W / 2 and dark_col(x1 - 1) do x1 = x1 - 1 end
	apply(x1 - x0, y1 - y0, x0, y0, W, H, by_itself)
end

function M.crop(by_itself)
	if (mp.get_property('video-crop') or '') ~= '' then
		if by_itself then return end
		mp.set_property('video-crop', '')
		say('crop', 2, 'crop', 'Whole picture')
		return
	end
	local v = mp.get_property_native('video-dec-params') or {}
	local W, H = v.w, v.h
	if looking or not W or not A.p.has_video then return end
	local path, d = files.current(), A.p.duration
	if files.is_url(path) or not d or d < 20 then return crop_from_screen(by_itself) end
	-- A few moments spread over the film, a handful of pictures each. The biggest picture wins.
	looking = path
	local x0, y0, x1, y1
	local at, moments = 0, {0.12, 0.3, 0.5, 0.7, 0.88}
	local function one()
		at = at + 1
		if files.current() ~= path then looking = nil return end
		if not moments[at] then
			looking = nil
			if not x0 then return crop_from_screen(by_itself) end
			return apply(x1 - x0, y1 - y0, x0, y0, W, H, by_itself)
		end
		mp.command_native_async({name = 'subprocess', playback_only = false, capture_stdout = true, capture_stderr = true, args = {
			'ffmpeg', '-hide_banner', '-nostats', '-threads', '2', '-ss', string.format('%.2f', d * moments[at]), '-i', path, '-an', '-sn', '-dn', '-frames:v', '4', '-vf', 'cropdetect=limit=0.1:round=2:reset=0:skip=0', '-f', 'null', '-'}},
			function(ok, r)
				if not ok or not r or r.status ~= 0 and not (r.stderr or ''):find('crop=') then
					if r and r.error_string == 'init' then at = #moments end
				else
					local w, h, x, y
					for a, b, c, e in (r.stderr or ''):gmatch('crop=(%d+):(%d+):(%d+):(%d+)') do w, h, x, y = tonumber(a), tonumber(b), tonumber(c), tonumber(e) end
					if w and w > 0 then
						x0, y0 = min(x0 or x, x), min(y0 or y, y)
						x1, y1 = max(x1 or 0, x + w), max(y1 or 0, y + h)
					end
				end
				one()
			end)
	end
	one()
	if not by_itself then say('crop', 2, 'crop', 'Looking for black bars') end
end

--[[ Sleep ]]

local sleep
local function rest()
	M.sleep(nil)
	if A.opt.sleep_action == 'quit' then mp.command('quit-watch-later') return end
	mp.set_property_bool('pause', true)
	if A.opt.sleep_action == 'close' then A.act('close-file-now') end
end
local function sleepy()
	if not sleep then return end
	if sleep.at then
		local left = sleep.at - os.time()
		if left <= 0 then return rest() end
		if left <= 60 and not sleep.warned then
			sleep.warned = true
			cards().show({key = 'sleep', icon = 'moon', text = 'Going to sleep in a minute', time = 55, buttons = {{'15 more minutes', function() M.sleep(15) end}, {'Stay awake', function() M.sleep(nil) end}}})
		end
	elseif A.p.duration and A.p.duration - mp.get_property_number('time-pos', 0) < 1.2 then rest() end
end
local clock = mp.add_periodic_timer(1, sleepy)
clock:kill()
-- Minutes, 'end' for the end of this file, or nil.
function M.sleep(v)
	sleep = v and {at = type(v) == 'number' and os.time() + v * 60 or nil, v = v} or nil
	cards().hide('sleep')
	if sleep then clock:resume() else clock:kill() end
end
function M.sleeping() return sleep and sleep.v end
function M.sleep_left() return sleep and (sleep.at and string.format('%d min', math.ceil((sleep.at - os.time()) / 60)) or 'End of this one') end

--[[ Most replayed, from what yt-dlp told mpv about the video ]]

local function replayed()
	M.heat = nil
	if not (mp.get_property('path') or ''):find('youtu') then return end
	local r = mp.get_property_native('user-data/mpv/ytdl/json-subprocess-result')
	if not r or not r.stdout or not r.stdout:find('"heatmap"', 1, true) then return end
	local list = (utils.parse_json(r.stdout) or {}).heatmap
	if type(list) ~= 'table' or #list < 8 then return end
	-- Nearly everyone sees the beginning, and next to that the rest would be flat.
	local heat, sorted = {}, {}
	for i, h in ipairs(list) do if i > #list * 0.04 then sorted[#sorted + 1] = h.value or 0 end end
	table.sort(sorted)
	local low, high = sorted[1], sorted[floor(#sorted * 0.98)]
	for i, h in ipairs(list) do heat[i] = {(h.start_time + h.end_time) / 2, high > low and max(0, min(1, ((h.value or 0) - low) / (high - low))) or 0} end
	M.heat = heat
	A.request()
end

mp.register_event('start-file', function() key, M.marks, M.heat, looking = nil, {}, nil, nil M.version = (M.version or 0) + 1 end)
mp.register_event('file-loaded', function()
	key = files.current()
	local was = store.allowed() and store.open('bookmarks'):get(key)
	M.marks = type(was) == 'table' and was or {}
	M.version = (M.version or 0) + 1
	if (mp.get_property('video-crop') or '') ~= '' and M.cropped then mp.set_property('video-crop', '') end
	replayed()
	local path = key
	if A.opt.auto_crop then mp.add_timeout(1.5, function() if files.current() == path then M.crop(true) end end) end
end)
-- A crop belongs to one film. One from mpv.conf was there before any file, and stays.
mp.add_hook('on_unload', 50, function() M.cropped = (mp.get_property('video-crop') or '') ~= (mp.get_property('option-info/video-crop/default-value') or '') end)

return M
