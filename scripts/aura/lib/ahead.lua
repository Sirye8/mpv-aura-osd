-- mpv says that a sign is there when it is on screen already, and until the glass is drawn above it, it can be seen
-- through a panel for a moment. So after the first one of a film, ffmpeg lists when the others come, once, and the panels are ready for each a little before.
local mp = require('mp')
local A = require('lib/app')
local files = require('lib/files')
local M = {now = false}
local LEAD = 0.25 -- long enough to get the colors behind a panel
local list, asked, call, changed

-- Made of drawings, or words with a place of their own.
function M.is_sign(s) return (s:find('\\p[1-9]') or s:find('\\pos%(') or s:find('\\move%(') or s:find('\\an[4-9]')) and true or false end

local timer = mp.add_timeout(1, function() M.look() end)
timer:kill()
local function set(on)
	if M.now == on then return end
	M.now = on
	if changed then changed() end
end
function M.look()
	timer:kill()
	if not list or not changed or #list == 0 then return set(false) end
	if A.p.pause then return end
	local delay = mp.get_property_number('sub-delay', 0)
	local pace = mp.get_property_number('sub-speed', 1)
	if pace <= 0 then return set(false) end
	local t = (mp.get_property_number('time-pos', 0) - delay) / pace
	-- The first that has not begun a moment ago.
	local lo, hi = 1, #list + 1
	while lo < hi do
		local mid = math.floor((lo + hi) / 2)
		if list[mid] + 0.1 > t then hi = mid else lo = mid + 1 end
	end
	local from = list[lo]
	if not from then return set(false) end
	local speed = math.max(0.01, A.p.speed) / pace
	local left = (from - t) / speed
	set(left <= LEAD)
	timer.timeout = math.max(0.005, left <= LEAD and left + 0.1 / speed + 0.005 or left - LEAD)
	timer:resume()
end

-- A film can have megabytes of signs, so a little is read at a time.
local function read(s, still)
	local out, at = {}, 1
	local step
	step = function()
		if not still() then return end
		local stop = mp.get_time() + 0.002
		repeat
			local _, e = s:find('\nDialogue: ', at, true)
			if not e then
				table.sort(out)
				list = {}
				for _, v in ipairs(out) do if not list[1] or v - list[#list] > 0.01 then list[#list + 1] = v end end
				return M.look()
			end
			local h, m, sec = s:match('^%d+,(%d+):(%d+):([%d.]+),', e + 1)
			if h then
				-- What makes it a sign stands at its beginning.
				local line = s:sub(e + 1, math.min(e + 500, (s:find('\n', e, true) or #s)))
				if M.is_sign(line) then out[#out + 1] = h * 3600 + m * 60 + sec end
			end
			at = e
		until mp.get_time() > stop
		mp.add_timeout(0.03, step)
	end
	step()
end

-- The list of this film, if there is a file to read it from.
function M.ask()
	local path = files.current()
	if not A.opt.signs_ahead or not path then return end
	local track
	for _, t in ipairs(A.p.tracks) do if t.type == 'sub' and t.selected and (t['main-selection'] or 0) == 0 then track = t end end
	if not track or track.codec ~= 'ass' and track.codec ~= 'ssa' then return end
	local from = track.external and track['external-filename'] or path
	local id = from .. '|' .. tostring(track['ff-index'])
	if files.is_url(from) or asked == id then return end
	M.forget()
	asked = id
	-- A file with nothing else in it needs no ffmpeg.
	local own = track.external and from:lower():find('%.ass$') and io.open(from, 'rb')
	if own then
		local s = own:read(64 * 1024 * 1024)
		own:close()
		if s then return read(s, function() return asked == id end) end
	end
	local args = {'ffmpeg', '-v', 'error', '-nostdin'}
	for _, a in ipairs({'-i', from, '-map', track.external and '0:s:0' or '0:' .. tostring(track['ff-index']), '-c:s', 'copy', '-f', 'ass', '-'}) do args[#args + 1] = a end
	call = mp.command_native_async({name = 'subprocess', playback_only = true, capture_stdout = true, capture_stderr = true, capture_size = 64 * 1024 * 1024, args = args}, function(ok, r)
		if asked ~= id then return end
		call = nil
		if ok and r and r.status == 0 and #(r.stdout or '') > 0 then read(r.stdout, function() return asked == id end) end
	end)
end
function M.forget()
	timer:kill()
	if call then mp.abort_async_command(call) call = nil end
	list, asked, M.now = nil, nil, false
end
-- Watches while there is glass, and calls fn when a sign is about to come.
function M.watch(fn)
	changed = fn
	if fn and not list then
		-- Lines alone need a style or two. With more, somebody has set signs as well.
		local _, styles = (mp.get_property('sub-ass-extradata') or ''):gsub('\nStyle:', '')
		if styles > 3 then M.ask() end
	end
	if fn then M.look() else timer:kill() M.now = false end
end
mp.register_event('start-file', M.forget)
mp.register_event('playback-restart', function() if changed then M.look() end end)
for _, k in ipairs({'pause', 'speed', 'sub-delay', 'sub-speed'}) do mp.observe_property(k, 'native', function() if changed and list then M.look() end end) end

return M
