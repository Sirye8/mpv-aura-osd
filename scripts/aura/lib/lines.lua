-- All lines of the subtitles that are on, to look through and jump to. ffmpeg reads them out of the file.
local mp = require('mp')
local A = require('lib/app')
local files = require('lib/files')
local M = {}
local known = {}

local pictures = {hdmv_pgs_subtitle = true, dvd_subtitle = true, dvb_subtitle = true, xsub = true}
-- The ones on screen, or the first that have text.
function M.track()
	local first
	for _, t in ipairs(A.p.tracks) do
		if t.type == 'sub' then
			if t.selected and (t['main-selection'] or 0) == 0 then return t end
			if not pictures[t.codec] then first = first or t end
		end
	end
	return first
end

local function parse(s)
	local list = {}
	for block in (s:gsub('\r', '') .. '\n\n'):gmatch('(.-)\n\n+') do
		local h, m, sec, h2, m2, s2, body = block:match('(%d+):(%d+):(%d+[,.]%d+)%s*%-%->%s*(%d+):(%d+):(%d+[,.]%d+)[^\n]*\n(.+)')
		if body then
			body = body:gsub('<[^>]*>', ''):gsub('{\\[^}]*}', ''):gsub('\\[Nn]', ' '):gsub('\\h', ' '):gsub('%s+', ' '):gsub('^ ', ''):gsub(' $', '')
			local function secs(a, b, c) return tonumber(a) * 3600 + tonumber(b) * 60 + tonumber((c:gsub(',', '.'))) end
			local from = secs(h, m, sec)
			local was = list[#list]
			-- Styled files repeat a line for each of its layers.
			if body ~= '' and not (was and was.text == body and from - was.to < 0.2) then list[#list + 1] = {from = from, to = secs(h2, m2, s2), text = body}
			elseif was and was.text == body then was.to = math.max(was.to, secs(h2, m2, s2)) end
		end
	end
	table.sort(list, function(a, b) return a.from < b.from end)
	return list
end

-- Calls done(list) or done(nil, why).
function M.read(done)
	local t = M.track()
	if not t then return done(nil, 'No subtitles here') end
	if pictures[t.codec] then return done(nil, 'These subtitles are pictures, so they can\'t be searched') end
	local path = t.external and t['external-filename'] or files.current()
	if not path or path:find('^%a+://') and not path:find('^https?://') or files.is_url(path) and not t.external then return done(nil, 'Only for files and added subtitles') end
	local id = path .. '|' .. tostring(t['ff-index'])
	if known[id] then return done(known[id]) end
	mp.command_native_async({name = 'subprocess', playback_only = false, capture_stdout = true, capture_stderr = true, capture_size = 32 * 1024 * 1024,
		args = {'ffmpeg', '-v', 'error', '-i', path, '-map', t.external and '0:s:0' or '0:' .. t['ff-index'], '-f', 'srt', '-'}}, function(ok, r)
		if not ok or not r or r.error_string == 'init' then return done(nil, 'This needs ffmpeg') end
		local list = parse(r.stdout or '')
		if #list == 0 then return done(nil, 'No lines found') end
		known = {[id] = list}
		done(list)
	end)
end

-- When something in the subtitles is on screen: they can run faster or slower than the film.
function M.when(t) return t * mp.get_property_number('sub-speed', 1) + mp.get_property_number('sub-delay', 0) end

--[[ Stopping after each line, for learning a language ]]

local waiting
local stop = mp.add_timeout(1, function() if M.pausing and A.p.loaded and not A.p.pause then mp.set_property_bool('pause', true) end end)
stop:kill()
local function arm(_, to)
	stop:kill()
	if not M.pausing or not to or to == waiting then return end
	waiting = to
	local left = (M.when(to) - mp.get_property_number('time-pos', 0)) / math.max(0.01, A.p.speed) - 0.06
	if left > 0 then stop.timeout = left stop:resume() end
end
function M.pause_after(on)
	if M.pausing == on then return end
	M.pausing, waiting = on, nil
	if on then mp.observe_property('sub-end', 'number', arm) else stop:kill() mp.unobserve_property(arm) end
end
mp.register_event('start-file', function() stop:kill() waiting = nil end)
mp.register_event('seek', function() stop:kill() waiting = nil end)

return M
