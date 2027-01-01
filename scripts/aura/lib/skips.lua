-- Openings, endings, recaps, previews and sponsors: where they are, and skipping them. They come from the names of
-- chapters, then from sites where people share the times. Nothing here runs between two of them.
local mp = require('mp')
local utils = require('mp.utils')
local A = require('lib/app')
local files = require('lib/files')
local text = require('lib/text')
local M = {list = {}, named = {}}
local max, min = math.max, math.min

local words = {opening = 'opening', ending = 'ending', recap = 'recap', preview = 'preview', sponsor = 'sponsor'}
local option = {opening = 'skip_openings', ending = 'skip_endings', recap = 'skip_recaps', preview = 'skip_previews', sponsor = 'skip_sponsors'}

-- What a name of a chapter stands for. `intro` may be the title sequence of a series or the scene before the opening.
local patterns = {
	{'opening', {'^op%d*$', '^op[%s%d:%-]', '%sop%d*$', '^opening', '%sopening$', '^ncop', 'オープニング', '^title sequence', '^main title', '^opening credits'}},
	{'ending', {'^ed%d*$', '^ed[%s%d:%-]', '%sed%d*$', '^ending', '%sending$', '^nced', 'エンディング', '^credits', '^end credits', '^outro$', '%soutro$', '^closing'}},
	{'recap', {'^recap', '%srecap$', '^previously'}},
	{'preview', {'^preview', '%spreview$', '^pv$', '^next episode', '^next time', '予告'}},
	{'intro', {'^intro$', '%sintro$', '^introduction$'}},
}
function M.kind_of(title)
	local t = (title or ''):lower():gsub('^%s+', ''):gsub('%s+$', '')
	for _, p in ipairs(patterns) do for _, s in ipairs(p[2]) do if t:find(s) then return p[1] end end end
end

local function from_chapters()
	local out, d = {}, A.p.duration
	local chapters = A.p.chapters
	if not d then return out end
	local kinds, has, plain = {}, {}, true
	for i, c in ipairs(chapters) do
		kinds[i] = M.kind_of(c.title)
		if kinds[i] then has[kinds[i]] = true end
		if c.title and c.title ~= '' and not c.title:find('^%u?%l*%s?%d+$') and not c.title:find('^[%d:.]+$') then plain = false end
	end
	for i, c in ipairs(chapters) do
		local to = chapters[i + 1] and chapters[i + 1].time or d
		local kind, guess = kinds[i], false
		if kind == 'intro' and not has.opening and to - c.time < 150 then kind = 'opening' end
		-- Openings of anime last a minute and a half. With chapters that only have numbers that is enough for a button.
		if not kind and plain and d > 900 and d < 2400 and math.abs(to - c.time - 90) < 2.5 then
			kind, guess = c.time < d * 0.35 and 'opening' or c.time > d * 0.7 and 'ending' or nil, true
		end
		if kind and to - c.time > 4 then out[#out + 1] = {kind = kind, from = c.time, to = to, source = 'chapter', guess = guess} end
	end
	return out
end

--[[ Doing it ]]

local timer
local current
local offered = false
local inside, undone -- the part that is playing, and one that is meant to play after all
local arm
local told = {} -- those that were answered or had their time

local function how(seg)
	local v = option[seg.kind] and A.opt[option[seg.kind]] or 'off'
	if v == 'auto' and seg.guess then return 'button' end
	return v
end
local function last_one(seg) return A.p.duration and seg.to >= A.p.duration - 4 end

local function go(seg, by_itself)
	told[seg], offered = true, false
	require('ui/cards').hide('skip')
	if last_one(seg) and A.p.playlist_count > 1 and (A.p.playlist_pos or 0) + 1 < A.p.playlist_count then A.act('next') return end
	local from = mp.get_property_number('time-pos', seg.from)
	mp.commandv('seek', last_one(seg) and max(seg.from, A.p.duration - 1) or seg.to, 'absolute+exact')
	if by_itself then
		require('ui/cards').show({key = 'skip', icon = 'next', text = 'Skipped the ' .. words[seg.kind], time = 6, buttons = {{'Undo', function() undone = seg mp.commandv('seek', from, 'absolute+exact') end}}})
	end
end
-- For the key: the part that is playing now, whether or not the button is still there.
function M.skip()
	local t = mp.get_property_number('time-pos', 0)
	for _, seg in ipairs(M.list) do if words[seg.kind] and t >= seg.from - 0.5 and t < seg.to - 1 then go(seg) return true end end
	return false
end

local function offer(seg)
	offered = true
	local next_one = last_one(seg) and A.p.playlist_count > 1 and (A.p.playlist_pos or 0) + 1 < A.p.playlist_count
	require('ui/cards').show({key = 'skip', time = A.opt.skip_button_time, bind = A.opt.skip_key, buttons = {{next_one and 'Next episode' or 'Skip ' .. words[seg.kind], function() go(seg) end, true}},
		on_time = function() told[seg] = true end})
end

local function look()
	if not A.p.loaded or #M.list == 0 then return end
	local t = mp.get_property_number('time-pos')
	if not t then return end
	local now
	for _, seg in ipairs(M.list) do if t >= seg.from - 0.15 and t < seg.to - 2 and how(seg) ~= 'off' then now = seg break end end
	-- The card that can undo it stays.
	if not now and offered then offered = false require('ui/cards').hide('skip') end
	local again = now and now ~= inside and now ~= undone
	if now ~= inside then undone = nil end
	inside = now
	if now ~= current then
		current = now
		if now and not told[now] then
			if how(now) == 'auto' and t < now.from + 3 then return go(now, true) end
			offer(now)
		-- Who comes back to it may want to skip it again.
		elseif again then offer(now) end
	end
	arm(t)
end
-- Sleeps until the next one begins or this one ends.
function arm(t)
	timer:kill()
	if A.p.pause or not A.p.loaded then return end
	local next_at
	for _, seg in ipairs(M.list) do
		for _, at in ipairs({seg.from, seg.to - 2}) do if at > t + 0.01 and (not next_at or at < next_at) then next_at = at end end
	end
	if not next_at then return end
	timer.timeout = max(0.05, (next_at - t) / max(0.01, A.p.speed) + 0.02)
	timer:resume()
end
timer = mp.add_timeout(1, look)
timer:kill()
M.look = look

--[[ From the web ]]

local function add(list)
	for _, seg in ipairs(list) do
		if seg.from and seg.to and seg.to - seg.from > 3 and A.p.duration and seg.from < A.p.duration - 2 then
			seg.to = min(seg.to, A.p.duration)
			-- Chapters know better than people who took the times from another release.
			local free = true
			for _, o in ipairs(M.list) do if o.kind == seg.kind and (not o.guess) or min(o.to, seg.to) - max(o.from, seg.from) > 5 and not o.guess then free = false end end
			if free or seg.kind == 'sponsor' then
				for i = #M.list, 1, -1 do if M.list[i].guess and M.list[i].kind == seg.kind then table.remove(M.list, i) end end
				M.list[#M.list + 1] = seg
			end
		end
	end
	table.sort(M.list, function(a, b) return a.from < b.from end)
	M.version = (M.version or 0) + 1
	current = nil
	look()
	A.request()
end

local anime_kinds = {op = 'opening', ed = 'ending', ['mixed-op'] = 'opening', ['mixed-ed'] = 'ending', recap = 'recap'}
local function aniskip(mal, episode, done)
	local web = require('lib/web')
	-- The length lets the site leave out times that were made for another cut.
	web.json(string.format('https://api.aniskip.com/v2/skip-times/%d/%d?types=op&types=ed&types=mixed-op&types=mixed-ed&types=recap&episodeLength=%.0f', mal, episode, A.p.duration), 7, function(t)
		local out, seen = {}, {}
		for _, r in ipairs(t and t.results or {}) do
			local kind, i = anime_kinds[r.skipType], r.interval
			if kind and i and not seen[kind] then
				seen[kind] = true
				out[#out + 1] = {kind = kind, from = tonumber(i.startTime), to = tonumber(i.endTime), source = 'web'}
			end
		end
		done(out)
	end)
end

local function ms(v) return type(v) == 'table' and v.start_ms and v.start_ms / 1000, type(v) == 'table' and (v.end_ms and v.end_ms / 1000 or A.p.duration) end
local series_kinds = {intro = 'opening', outro = 'ending', credits = 'ending', recap = 'recap', preview = 'preview'}
local function introdb(imdb, season, episode, done)
	local web = require('lib/web')
	local q = string.format('?imdb_id=%s&season=%d&episode=%d', web.escape(imdb), season, episode)
	local function read(t)
		local out = {}
		for k, kind in pairs(series_kinds) do
			local from, to = ms(t and t[k])
			if from and to then out[#out + 1] = {kind = kind, from = from, to = to, source = 'web'} end
		end
		return out
	end
	web.json('https://api.introdb.app/segments' .. q, 7, function(t)
		local out = read(t)
		if #out > 0 then return done(out) end
		web.json('https://api.skipdb.tv/api/segments' .. q, 7, function(u) done(read(u and u.segments)) end)
	end)
end

function M.video_id(path)
	path = path or mp.get_property('path') or ''
	if not path:find('youtu') then return nil end
	return path:match('[?&]v=([%w_%-]+)') or path:match('youtu%.be/([%w_%-]+)') or path:match('/shorts/([%w_%-]+)') or path:match('/live/([%w_%-]+)') or path:match('/embed/([%w_%-]+)')
end
local sponsor_kinds = {sponsor = 'sponsor', selfpromo = 'sponsor', interaction = 'sponsor', intro = 'opening', outro = 'ending', preview = 'recap', music_offtopic = 'sponsor'}
local function sponsors(id, done)
	local sum = require('lib/sha256')
	if not sum then return end
	local web = require('lib/web')
	local wanted = utils.format_json({'sponsor', 'selfpromo', 'interaction', 'intro', 'outro', 'preview', 'music_offtopic'})
	web.json('https://sponsor.ajay.app/api/skipSegments/' .. sum(id):sub(1, 4) .. '?categories=' .. web.escape(wanted), 1, function(t)
		local out = {}
		for _, v in ipairs(t or {}) do
			if v.videoID == id then
				for _, g in ipairs(v.segments or {}) do
					if g.actionType == nil or g.actionType == 'skip' then out[#out + 1] = {kind = sponsor_kinds[g.category], from = g.segment[1], to = g.segment[2], source = 'web'} end
				end
			end
		end
		done(out)
	end)
end

local asked
local function ask()
	local path = mp.get_property('path')
	if not path or asked == path or not A.p.duration or A.p.duration < 120 then return end
	-- A private file is nobody's business. With mpv-rich-presence we hear about that a moment later, and ask again.
	if not require('lib/link').allowed() then return end
	local web = require('lib/web')
	local id = M.video_id(path)
	local function still(out) if mp.get_property('path') == path then add(out) end end
	if id then
		asked = path
		if A.opt.skip_sponsors ~= 'off' and A.opt.web_sponsors ~= 'no' then web.may('web_sponsors', function() sponsors(id, still) end) end
		return
	end
	if A.opt.web_skips == 'no' or (A.opt.skip_openings == 'off' and A.opt.skip_endings == 'off') then return end
	local has = {}
	for _, s in ipairs(M.list) do if not s.guess then has[s.kind] = true end end
	if has.opening and has.ending then return end
	local who = require('lib/who')
	if who.is_song() then return end
	-- A question is only worth it for something that has episodes.
	who.find(false, function(v)
		if not v.episode or v.doubt then return end
		asked = path
		web.may('web_skips', function()
			who.find(true, function(w)
				local ids = w.ids or {}
				if ids.mal and w.kind == 'anime' then
					aniskip(ids.mal, w.episode, function(out)
						if #out > 0 or not ids.imdb then return still(out) end
						introdb(ids.imdb, w.season or 1, w.episode, still)
					end)
				elseif ids.imdb then introdb(ids.imdb, w.season or 1, w.episode, still) end
			end)
		end)
	end)
end

local function read()
	if not A.p.loaded then return end
	local kept = {}
	for _, s in ipairs(M.list) do if s.source == 'web' then kept[#kept + 1] = s end end
	M.list = from_chapters()
	add(kept)
end
M.read = read

local function clear()
	inside, undone, offered = nil, nil, false
	M.list, current, told, asked, M.version = {}, nil, {}, nil, (M.version or 0) + 1
	timer:kill()
	require('ui/cards').hide('skip')
end
mp.register_event('start-file', clear)
mp.register_event('end-file', clear)
mp.register_event('file-loaded', function() mp.add_timeout(0.3, function() read() ask() end) end)
mp.register_event('playback-restart', function() current = nil look() end)
mp.observe_property('chapter-list', 'native', read)
mp.observe_property('pause', 'bool', function(_, v) if v then timer:kill() else look() end end)
mp.observe_property('speed', 'number', function() look() end)
require('lib/link').listen(function() if A.p.loaded then ask() end end)

return M
