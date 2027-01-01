-- What is playing: the anime, series, film or song, with the numbers other sites know it by. mpv-rich-presence has
-- looked that up already when it is there. Without it, the name of the file and two free sites have to do.
local mp = require('mp')
local utils = require('mp.utils')
local A = require('lib/app')
local files = require('lib/files')
local link = require('lib/link')
local web = require('lib/web')
local M = {}

local function tidy(s) return (s:gsub('%b[]', ' '):gsub('%b()', ' '):gsub('[._]', ' '):gsub('%s+', ' '):gsub('^[%s%-]+', ''):gsub('[%s%-]+$', '')) end

-- Reads a name such as "[Group] Title S2 - 05v2 [1080p].mkv" or "Title.S01E02.1080p.mkv".
function M.read(name)
	local plain = name:gsub('%.%w%w%w?%w?$', '')
	local anime = plain:find('^%s*%[') ~= nil
	local flat = plain:gsub('[._]', ' ')
	local r = {anime = anime}
	local head, s, e = flat:match('^(.-)[%s%-%[%(]*[Ss](%d%d?)%s*[Ee](%d%d?%d?)')
	if not head then head, s, e = flat:match('^(.-)[%s%-]+(%d%d?)x(%d%d%d?)[^%d]') end
	if head then r.title, r.season, r.episode = tidy(head), tonumber(s), tonumber(e) return r.title ~= '' and r or nil end
	local t = tidy(plain)
	head, e = t:match('^(.-)%s+%-%s+[Ee]?[Pp]?%s*(%d%d?%d?%d?)v?%d?%f[%s%z]')
	if not head then head, e = t:match('^(.-)%s+[Ee][Pp]?i?s?o?d?e?%s*(%d+)%f[%s%z]') end
	if not head and anime then head, e = t:match('^(.-)%s+(%d%d%d?)v?%d?$') end
	if head and head ~= '' then
		local base, n = head:match('^(.-)%s+[Ss]e?a?s?o?n?%s*(%d%d?)$')
		r.title, r.season, r.episode, r.anime = base or head, tonumber(n), tonumber(e), anime or not n
		return r
	end
	r.title = t
	-- The last number that can be a year: titles have them too.
	local year
	for y in (flat .. ' '):gmatch('%f[%d](%d%d%d%d)%f[%D]') do if tonumber(y) >= 1900 and tonumber(y) < 2100 and not flat:find('^%s*' .. y .. '%s*$') then year = y end end
	if year and not flat:find('^%s*' .. year) then
		r.year = tonumber(year)
		local before = flat:match('^(.*)[%s%(%[]+' .. year)
		if before and tidy(before) ~= '' then r.title = tidy(before) end
	end
	return t ~= '' and r or nil
end

local function fold(s) return (s or ''):lower():gsub('[^%w\128-\255]', '') end

-- The number on MyAnimeList, by way of AniList.
local function anime(r, done)
	local title = r.title .. ((r.season or 1) > 1 and ' Season ' .. r.season or '')
	local body = utils.format_json({query = 'query($s:String){Page(perPage:8){media(search:$s,type:ANIME){idMal title{romaji english}synonyms episodes format}}}', variables = {s = title}})
	web.json('https://graphql.anilist.co', 30, function(t)
		local list = t and t.data and t.data.Page and t.data.Page.media or {}
		local best, score
		for i, m in ipairs(list) do
			local n = -i
			for _, name in ipairs({m.title and m.title.romaji or '', m.title and m.title.english or '', unpack(m.synonyms or {})}) do
				if fold(name) == fold(title) or fold(name) == fold(r.title) and (r.season or 1) == 1 then n = n + 20 break end
			end
			if r.episode and m.episodes and m.episodes < r.episode then n = n - 30 end
			if r.episode and m.format == 'TV' then n = n + 3 end
			if m.idMal and (not score or n > score) then best, score = m, n end
		end
		-- A wrong match skips the wrong minute, so a name has to be the same.
		done(best and score > 5 and best.idMal or nil)
	end, body)
end

local function series(r, done)
	web.json('https://api.tvmaze.com/singlesearch/shows?q=' .. web.escape(r.title), 30, function(t)
		if t and fold(t.name) == fold(r.title) then done(t.externals and t.externals.imdb or nil, t.type == 'Animation' and t.language == 'Japanese') else done() end
	end)
end

local function song(path)
	local meta = mp.get_property_native('metadata') or {}
	local tag = {}
	for k, v in pairs(meta) do tag[k:lower()] = v end
	local artist, title = tag.artist or tag.album_artist, tag.title
	if not title then
		local stem = files.is_url(path) and mp.get_property('media-title', '') or select(2, files.split(path)):gsub('%.[^.]+$', '')
		local a, b = stem:match('^%d*[%s.%-]*(.-)%s+%-%s+(.+)$')
		artist, title = artist or a, b or stem
	end
	return {kind = 'song', artist = artist, track = title, album = tag.album, duration = mp.get_property_number('duration')}
end

function M.is_song()
	local video
	for _, t in ipairs(A.p.tracks) do if t.type == 'video' and not t.albumart and not t.image then video = true end end
	return A.p.has_audio and not video
end

-- Calls done(what) at once or later, or never when the file is gone by then. `ids` says whether the numbers are worth a search.
function M.find(ids, done)
	local path = mp.get_property('path')
	if not path then return end
	local function still(v) if mp.get_property('path') == path then done(v) end end
	local v = link.about()
	if link.on then
		if not v or not link.allowed() then return end
		if v.state == 'matched' then
			return still({kind = v.kind, title = v.title, season = v.season, episode = v.episode, ids = v.ids or {}, artist = v.artist, track = v.track, album = v.album,
				cover = v.cover, doubt = v.doubt, duration = mp.get_property_number('duration')})
		end
		if v.state == 'looking' then return end -- it tells us when it knows, and whoever asked asks again
	end
	if M.is_song() then return still(song(path)) end
	local name = files.is_url(path) and mp.get_property('media-title', '') or select(2, files.split(path))
	local r = M.read(name)
	if not r then return end
	r.ids, r.kind = {}, r.episode and (r.anime and 'anime' or 'series') or 'movie'
	if not ids or not r.episode then return still(r) end
	if r.anime then anime(r, function(mal) r.ids.mal = mal still(r) end) return end
	series(r, function(imdb, japanese)
		r.ids.imdb = imdb
		if imdb and not japanese then return still(r) end
		anime(r, function(mal) r.ids.mal = mal if mal then r.kind = 'anime' end still(r) end)
	end)
end

return M
