-- The words of a song: from a file beside it, from inside it, or from LRCLIB when that is allowed.
local mp = require('mp')
local utils = require('mp.utils')
local A = require('lib/app')
local files = require('lib/files')
local store = require('lib/store')
local link = require('lib/link')
local web = require('lib/web')
-- `lines` are {at, text, words}; without times `at` is missing. `state` is nil, 'looking', 'found', 'none' or 'instrumental'.
local M = {lines = nil, state = nil, from = nil, shift = 0, version = 0}
local key

local function clock(m, s) return tonumber(m) * 60 + tonumber((s:gsub(':', '.'))) end

-- LRC, with a time for each line and sometimes for each word, or plain lines.
function M.parse(s)
	s = s:gsub('^\239\187\191', ''):gsub('\r\n?', '\n')
	local timed, plain, offset = {}, {}, 0
	for line in (s .. '\n'):gmatch('(.-)\n') do
		local off = line:match('^%s*%[offset:%s*([+-]?%d+)%s*%]')
		if off then offset = tonumber(off) / 1000
		elseif not line:find('^%s*%[%a+:') then
			local times, rest = {}, line
			while true do
				local m, sec, after = rest:match('^%s*%[(%d+):(%d+[.:]?%d*)%](.*)$')
				if not m then break end
				times[#times + 1], rest = clock(m, sec), after
			end
			local words
			if rest:find('<%d+:%d') then
				words = {}
				for m, sec, w in rest:gmatch('<(%d+):(%d+[.:]?%d*)>([^<]*)') do if w ~= '' then words[#words + 1] = {at = clock(m, sec), text = w} end end
				rest = rest:gsub('<%d+:%d+[.:]?%d*>', '')
			end
			rest = rest:gsub('^%s+', ''):gsub('%s+$', ''):gsub('%s+', ' ')
			for _, t in ipairs(times) do timed[#timed + 1] = {at = t, text = rest, words = #times == 1 and words and #words > 0 and words or nil} end
			if #times == 0 then plain[#plain + 1] = {text = rest} end
		end
	end
	if #timed > 1 then
		for i, l in ipairs(timed) do l.n, l.at = i, l.at - offset for _, w in ipairs(l.words or {}) do w.at = w.at - offset end end
		table.sort(timed, function(a, b) return a.at < b.at or a.at == b.at and a.n < b.n end)
		-- The same moment twice is a translation: it belongs under its line.
		local out = {}
		for _, l in ipairs(timed) do
			local was = out[#out]
			if was and l.at - was.at < 0.02 and was.text ~= '' and l.text ~= '' and not was.under then was.under = l.text
			elseif not (l.text == '' and was and was.text == '') then out[#out + 1] = l end
		end
		return out, true
	end
	while plain[1] and plain[1].text == '' do table.remove(plain, 1) end
	while plain[#plain] and plain[#plain].text == '' do table.remove(plain) end
	return #plain > 0 and plain or nil, false
end

local function put(s, from)
	local lines, timed = M.parse(s)
	if not lines then return false end
	M.lines, M.timed, M.from, M.state = lines, timed, from, 'found'
	M.version = M.version + 1
	A.request()
	return true
end
local function none(state)
	M.lines, M.state = nil, state or 'none'
	M.version = M.version + 1
	A.request()
end

local function read(path)
	local info = utils.file_info(path)
	if not info or not info.is_file or info.size > 1024 * 1024 then return end
	local f = io.open(path, 'rb')
	if not f then return end
	local s = f:read('*a')
	f:close()
	return s
end

local function beside(path)
	if files.is_url(path) then return end
	local dir, name = files.split(path)
	local stem = name:gsub('%.[^.]+$', '')
	for _, n in ipairs({stem .. '.lrc', stem .. '.LRC', name .. '.lrc', 'lyrics/' .. stem .. '.lrc', 'Lyrics/' .. stem .. '.lrc', stem .. '.txt'}) do
		local s = read(files.join(dir, n))
		if s and put(s, 'file') then return true end
	end
end
local function inside()
	local best
	for _, name in ipairs({'metadata', 'track-list/0/metadata'}) do
		for k, v in pairs(mp.get_property_native(name) or {}) do
			k = k:lower()
			if (k:find('lyrics') or k == 'uslt' or k == 'sylt' or k == '\169lyr') and type(v) == 'string' and #v > 20 then
				-- With times is better than without.
				if not best or v:find('%[%d+:%d') and not best:find('%[%d+:%d') then best = v end
			end
		end
	end
	return best and put(best, 'song')
end

-- "Artist - Song (Official Video) [4K]" is what videos are called.
local function bare(s)
	s = s:gsub('%b[]', ' '):gsub('%b()', function(b)
		local l = b:lower()
		return (l:find('official') or l:find('video') or l:find('lyric') or l:find('audio') or l:find('visuali') or l:find('remaster') or l:find('explicit') or l:find('hd') or l:find('^%(feat') or l:find('^%(ft') or l:find('^%(with ')) and ' ' or b
	end)
	s = s:gsub('%s[Ff]e?a?t%.?%s.*$', '')
	return (s:gsub('%s+', ' '):gsub('^%s+', ''):gsub('%s+$', ''))
end
local function fold(s) return (s or ''):lower():gsub('[^%w\128-\255]', '') end

local function online()
	local path = key
	local function still() return key == path and M.state == 'looking' end
	require('lib/who').find(false, function(v)
		if not still() then return end
		if v.kind ~= 'song' or not v.track or v.track == '' then return none() end
		local track, artist = bare(v.track), v.artist and bare(v.artist) or nil
		if artist then artist = artist:gsub(' %- Topic$', '') end
		if not artist or artist == '' then return none() end
		local function use(t)
			if t.instrumental then return none('instrumental') end
			local words = type(t.syncedLyrics) == 'string' and t.syncedLyrics ~= '' and t.syncedLyrics or type(t.plainLyrics) == 'string' and t.plainLyrics
			if not (words and put(words, 'web')) then none() end
		end
		local base = 'https://lrclib.net/api/'
		local function search()
			web.json(base .. 'search?track_name=' .. web.escape(track) .. '&artist_name=' .. web.escape(artist), 30, function(list)
				if not still() then return end
				local best, score
				for _, t in ipairs(list or {}) do
					local off = v.duration and t.duration and math.abs(t.duration - v.duration) or 0
					-- Another recording has other times.
					if fold(t.trackName) == fold(track) and off < 4 then
						local n = (type(t.syncedLyrics) == 'string' and t.syncedLyrics ~= '' and 10 or 0) - off
						if not score or n > score then best, score = t, n end
					end
				end
				if best then use(best) else none() end
			end)
		end
		if not v.duration then return search() end
		web.json(base .. 'get?artist_name=' .. web.escape(artist) .. '&track_name=' .. web.escape(track) .. (v.album and '&album_name=' .. web.escape(v.album) or '') .. '&duration=' .. math.floor(v.duration + 0.5), 30, function(t)
			if not still() then return end
			if t then use(t) else search() end
		end)
	end)
end

-- Looks for the words of what is playing now.
function M.look()
	local path = files.current()
	if not path or M.state and key == path then return end
	key, M.lines, M.from, M.timed = path, nil, nil, nil
	M.shift = store.allowed() and store.open('lyrics'):get(path) or 0
	if beside(path) or inside() then return end
	M.state = 'looking'
	if A.opt.web_lyrics == 'no' or not link.allowed() and not (link.on and not link.about()) then return none() end
	-- Nobody waits with an empty half of the window for an answer to a question.
	if A.opt.web_lyrics == 'ask' then M.state = 'none' end
	web.may('web_lyrics', function()
		if key ~= path or not link.allowed() then return end
		M.state = 'looking'
		online()
	end)
end
function M.again() M.state = nil key = nil M.look() end
function M.open(path)
	local s = read(path)
	if s then put(s, 'file') end
	return s ~= nil
end
function M.set_shift(v)
	M.shift = math.floor(v * 10 + 0.5) / 10
	if store.allowed() and not link.private() and key then store.open('lyrics'):set(key, M.shift ~= 0 and M.shift or nil) end
	A.request()
end
function M.waiting() return M.state == 'looking' end

-- The line that is sung at a time, 0 before the first.
function M.line_at(t)
	local l = M.lines
	if not l or not M.timed then return 0 end
	t = t - M.shift - A.opt.lyrics_offset
	local lo, hi = 0, #l
	while lo < hi do
		local mid = math.ceil((lo + hi) / 2)
		if l[mid].at <= t + 0.001 then lo = mid else hi = mid - 1 end
	end
	return lo, t
end

mp.register_event('end-file', function() key, M.lines, M.state, M.from = nil, nil, nil, nil end)
-- mpv-rich-presence knows the song a moment later, and has the better names.
link.listen(function() if M.state == 'looking' and A.opt.web_lyrics == 'yes' and link.allowed() and link.about() and link.about().state ~= 'looking' then online() end end)

return M
