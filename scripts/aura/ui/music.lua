-- The music view: the cover on a blur of itself, the title, the words of the song and something that moves with it.
-- Each of these can be off, and nothing here runs for films.
local mp = require('mp')
local A = require('lib/app')
local motion = require('lib/motion')
local morph = require('lib/morph')
local draw = require('lib/draw')
local glass = require('lib/glass')
local text = require('lib/text')
local theme = require('lib/theme')
local link = require('lib/link')
local store = require('lib/store')
local M = {on = false}
local max, min, floor, sin, cos, exp = math.max, math.min, math.floor, math.sin, math.cos, math.exp
local cover, lyrics, sound -- loaded with the first song
local veil, lift, scroll, near = motion.new(0), motion.new(0), motion.new(0), motion.new(0)
local art, study, art_for
local coming -- the colors that the veil takes on while it comes up
local ours, was -- the track we have added, and what we have changed in mpv
local place, pending
local INK = 'FFFFFF'

local function song()
	if not A.p.loaded then return false end
	local audio = false
	for _, t in ipairs(A.p.tracks) do
		if t.type == 'audio' then audio = true elseif t.type == 'video' and not t.albumart and not t.image then return false end
	end
	return audio
end

--[[ Where things are. The bottom is left to the controls and to what moves. ]]

local function words_on() return A.opt.lyrics and lyrics and (lyrics.lines or lyrics.waiting()) and true or false end
local function layout()
	local s, w, h = A.s, A.w, A.h
	local low = h - max(118 * s, h * 0.2)
	local top = 34 * s
	local title = A.opt.music_title
	local under = title and 92 * s or 0
	local has = A.opt.music_cover ~= 'off'
	local words = words_on()
	local o = {words = words, title = title, cover = has}
	if words and w > h * 1.15 and (has or title) then
		local size = min(w * 0.34, low - top - under, 620 * s)
		local cx = w * 0.27
		o.size = has and size or 0
		local y = top + max(0, (low - top - o.size - under) / 2)
		o.x, o.y = cx - size / 2, y
		o.tx, o.ty, o.tw, o.an = cx - size / 2, y + o.size + (has and 30 * s or 0), size, 4
		o.lx0, o.lx1, o.ly0, o.ly1 = w * 0.52, w - 46 * s, top, low
	elseif words then
		-- A narrow window: a small cover with the title beside it, the words below.
		local size = (has or title) and min(96 * s, h * 0.2) or 0
		o.size = has and size or 0
		o.x, o.y = 24 * s, top
		o.tx, o.ty, o.tw, o.an, o.beside = 24 * s + (has and size + 18 * s or 0), top + size / 2 - 22 * s, 0, 4, true
		o.tw = w - o.tx - 20 * s
		o.lx0, o.lx1, o.ly0, o.ly1 = 26 * s, w - 24 * s, top + size + 22 * s, low
	else
		local size = has and max(0, min(w - 48 * s, low - top - under, 680 * s)) or 0
		o.size = size
		local y = top + max(0, (low - top - size - under) / 2)
		o.x, o.y = (w - size) / 2, y
		o.tx, o.ty, o.tw, o.an = w / 2, y + size + (has and 30 * s or 0), w - 60 * s, 5
	end
	o.x, o.y, o.size = floor(o.x + 0.5), floor(o.y + 0.5), floor(o.size + 0.5)
	o.r = A.opt.music_cover == 'round' and o.size / 2 or min(o.size * 0.06, 26 * s)
	return o
end

--[[ The picture behind it all ]]

local function original()
	for _, t in ipairs(A.p.tracks) do if t.type == 'video' and t.albumart and t.title ~= 'mpv-aura-osd' then return t end end
end
local function colors()
	local list = {}
	if A.opt.visualizer_color == 'cover' and study then for _, c in ipairs(study.colors) do list[#list + 1] = c end end
	if #list == 0 then list[1] = A.theme.accent_rgb end
	return list
end

local seen_for, seen_song
local function bake()
	if not M.on or A.w < 64 or A.h < 64 then return end
	local next, o = layout(), A.opt
	local song_now = A.w .. ' ' .. A.h .. ' ' .. (mp.get_property('path') or '')
	-- Only the look is another: what is there stays until the new one is painted, and then it takes a moment.
	local soft = place and ours and song_now == seen_song and veil.to == 0
	if not soft then place = next end
	local key = table.concat({A.w, A.h, next.x, next.y, next.size, next.r, o.music_dim, tostring(art), art and '' or morph.final().theme.accent}, ' ')
	if key == seen_for then place = next return end
	seen_for, seen_song = key, song_now
	local fresh = art and (art.study or cover.study(art)) or cover.plain(morph.final().theme.accent_rgb)
	if art then art.study = fresh end
	if not soft then study = fresh end
	-- There is nothing fine in it without a cover, and a small one is there sooner.
	local k = min(1, 2560 / A.w) * (art and 1 or 0.5)
	local at = next.size > 0 and {next.x * k, next.y * k, next.size * k, next.r * k} or nil
	if not soft then motion.go(veil, 1, 'fade') end
	cover.paint(cover.file(), floor(A.w * k), floor(A.h * k), art, fresh, at, o.music_dim, function() return M.on and seen_for == key end, function(fine)
		if not fine then return end
		local function put()
			if not M.on or seen_for ~= key then return end
			place, study, coming = next, fresh, nil
			local old = ours
			if not was then
				was = {}
				for name, v in pairs({['auto-window-resize'] = 'no', keepaspect = 'no'}) do was[name] = mp.get_property(name) mp.set_property(name, v) end
			end
			mp.commandv('video-add', cover.file(), 'auto', 'mpv-aura-osd', '', 'yes')
			for _, t in ipairs(mp.get_property_native('track-list') or {}) do if t.type == 'video' and t.title == 'mpv-aura-osd' then ours = t.id end end
			if ours then mp.set_property('file-local-options/vid', ours) end
			if old and old ~= ours then mp.commandv('video-remove', old) end
			mp.add_timeout(0.09, function() motion.go(veil, 0, soft and 'fade' or 'slow', 0.004) A.request() end)
		end
		-- The old one goes once it is covered.
		if soft then coming = fresh motion.go(veil, 1, 'retreat', 0.004) A.request() end
		mp.add_timeout(veil.x > 0.9 and 0 or soft and 0.13 or 0.08, put)
	end)
	A.request()
end
local resize = mp.add_timeout(0.16, bake)
resize:kill()
local function rebake(t) resize:kill() resize.timeout = t or 0.16 resize:resume() end
M.rebake = function() if M.on then rebake(0.05) end end

-- The pixels of the cover that came with the song, then the one mpv-rich-presence has found.
local function find_art(tries)
	local path = mp.get_property('path')
	if not M.on or art_for == path then return bake() end
	local t = original()
	if not t then
		local about = link.about()
		local from = about and link.allowed() and about.cover
		if type(from) == 'string' and from ~= '' then
			cover.load(from, function(found) if M.on and mp.get_property('path') == path and found then art, art_for = found, path bake() end end)
		end
		art = nil
		return bake()
	end
	if not t.selected then mp.set_property('file-local-options/vid', t.id) end
	local shot = t.selected and mp.command_native({name = 'screenshot-raw', flags = 'video', format = 'bgr0'})
	if shot and shot.data and shot.w > 8 then
		art, art_for = cover.keep(shot.data, shot.w, shot.h, shot.stride), path
		return bake()
	end
	if (tries or 0) < 25 then mp.add_timeout(0.04, function() if M.on and mp.get_property('path') == path then find_art((tries or 0) + 1) end end) else art = nil bake() end
end

--[[ On and off ]]

local ticker, hidden
mp.observe_property('window-minimized', 'bool', function(_, v) hidden = v end)
local function pace()
	if ticker then ticker:kill() ticker = nil end
	if M.on and A.opt.visualizer ~= 'off' then
		if sound then sound.start() end
		ticker = mp.add_periodic_timer(1 / (A.opt.visualizer_rate == 'screen' and max(60, min(240, mp.get_property_number('display-fps') or 60)) or A.opt.visualizer_rate == 'low' and 30 or 60), function()
			if M.moves and not hidden then A.request() end
		end)
	elseif sound then sound.stop() end
end

-- Lines that mpv shows as subtitles would be there twice.
local function own_words()
	local double = false
	if M.on and words_on() then
		for _, t in ipairs(A.p.tracks) do if t.type == 'sub' and t.selected and (t.codec == 'lrc' or (t['external-filename'] or ''):lower():find('%.lrc$')) then double = true end end
	end
	if double and not M.hid and mp.get_property_bool('sub-visibility') then M.hid = true mp.set_property_bool('sub-visibility', false)
	elseif not double and M.hid then M.hid = nil mp.set_property_bool('sub-visibility', true) end
end

local function leave()
	if not M.on then return end
	M.on, place, seen_for = false, nil, nil
	pace()
	own_words()
	motion.put(veil, 0)
	if ours then
		mp.commandv('video-remove', ours)
		local t = A.p.loaded and original()
		if t then mp.set_property('file-local-options/vid', t.id) end
		ours = nil
	end
	if was then for name, v in pairs(was) do mp.set_property(name, v) end was = nil end
	if cover then os.remove(cover.file()) end
	A.request()
end
local function enter()
	if not cover then cover, lyrics, sound = require('lib/cover'), require('lib/lyrics'), require('lib/sound') end
	if not cover.able then return end
	local again = M.on
	M.on, M.free = true, nil
	if not again then motion.put(veil, 1) end
	motion.put(scroll, 0)
	if A.opt.lyrics then lyrics.look() end
	pace()
	find_art()
	A.request()
end
function M.look()
	if A.opt.music_view and song() then if not M.on then enter() else pace() if A.opt.lyrics then lyrics.look() end rebake(0.02) own_words() end else leave() end
end
function M.loaded()
	ours = nil
	A.p.tracks = mp.get_property_native('track-list') or {}
	if A.opt.music_view and song() then seen_for = nil enter() else leave() end
end
-- Nothing of the last song flashes up before the next one.
mp.register_event('start-file', function() if M.on then motion.put(veil, 1) ours, seen_for = nil, nil A.request() end end)
mp.observe_property('idle-active', 'bool', function(_, v) if v then leave() end end)
mp.register_event('shutdown', function() if cover then os.remove(cover.file()) end end)
link.listen(function() if M.on and not art and not original() then find_art() end end)
local last
function M.resized()
	local now = A.w .. ' ' .. A.h
	local turned = now ~= last
	last = now
	if not M.on then return end
	-- The old picture would be pulled out of shape.
	if turned and place then motion.put(veil, 1) end
	rebake(turned and 0.08 or 0)
end

--[[ What moves with the song ]]

local level, raw, peak, turn, at_time = {}, {}, 0.35, 0, 0
for i = 1, 48 do level[i] = 0 end
-- mpv tells the time only now and then, so it is counted on from there.
local clock = {at = 0, t = 0}
mp.observe_property('time-pos', 'number', function(_, v) if M.on and v then
	local now = mp.get_time()
	local mine = clock.t + (A.p.pause and 0 or (now - clock.at) * A.p.speed)
	-- Small differences come from how often we are told.
	clock.t = math.abs(mine - v) < 0.04 and mine + (v - mine) * 0.1 or v
	clock.at = now
end end)
local function time() return clock.t + (A.p.pause and 0 or min(1, mp.get_time() - clock.at) * A.p.speed) end
M.time = time

local function hear()
	local now = mp.get_time()
	local dt = max(0, min(0.1, now - at_time))
	at_time = now
	local o = A.opt
	local known = not A.p.pause and sound.at(time(), raw)
	local top = 0
	local slow = 1 + o.visualizer_smoothness * 5
	local up, down = 1 - exp(-dt * 90 / slow), 1 - exp(-dt * 26 / slow)
	if known then for i = 1, 48 do top = max(top, raw[i]) end peak = max(0.3, top, peak - dt * 0.06) end
	local sum, moving = 0, false
	for i = 1, 48 do
		local to = known and (raw[i] / peak) ^ 1.5 or 0
		level[i] = level[i] + (to - level[i]) * (to > level[i] and up or down)
		sum = sum + level[i]
		if level[i] > 0.004 then moving = true end
	end
	turn = turn + dt * (0.25 + sum / 48 * 1.6) * (A.p.pause and 0 or 1)
	M.moves = moving or not A.p.pause
end
local function part(a, b) local v = 0 for i = a, b do v = v + level[i] end return v / (b - a + 1) end
local function mix(list, f)
	local x = max(0, min(1, f)) * (#list - 1)
	local i = min(#list - 1, floor(x) + 1)
	if #list == 1 then return theme.ass(list[1]) end
	local a, b, t = list[i], list[i + 1], x - i + 1
	return theme.ass({a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t})
end
-- One kind sinks down before the next one rises.
local kind, grown = nil, motion.new(1)
local function size() return A.look.visualizer_size * max(0.01, grown.x) end
local function force() return A.look.visualizer_strength * max(0, grown.x) end

local show = {}
function show.bars(list, base)
	local s = A.s
	local wide = min(A.w - 40 * s, 1500 * s)
	local high = A.h * 0.17 * size()
	local n = wide < 620 * s and 24 or 48
	local step = wide / n
	local bw = max(2, step * 0.56)
	for i = 1, n do
		local v = n == 48 and level[i] or (level[i * 2 - 1] + level[i * 2]) / 2
		local h = max(bw, high * min(1.25, v * force()))
		local x = (A.w - wide) / 2 + (i - 0.5) * step
		draw.box(x - bw / 2, base - h, x + bw / 2, base, bw / 2, mix(list, (i - 1) / (n - 1)), 0.42 + 0.5 * min(1, v))
	end
end
function show.wave(list, base)
	local high = A.h * 0.2 * size()
	for k = 3, 1, -1 do
		local points, n = {}, 11
		for i = 0, n do
			local a = 1 + floor(i / n * 42)
			local v = part(a, min(48, a + 5)) * force()
			points[i + 1] = {A.w * i / n, base - high * (0.1 * k + v * (0.62 + 0.16 * k)) - high * 0.1 * sin(i * 1.25 + turn * (1.5 + k * 0.45) + k * 2)}
		end
		draw.hills(0, A.w, A.h, points, mix(list, (k - 1) / 2), 0.16 + 0.07 * (3 - k))
	end
end
-- The cover itself stays free.
local function hole(o) return draw.around(o.size > 0 and draw.path(o.x, o.y, o.x + o.size, o.y + o.size, o.r) or '') end
function show.glow(list, _, o)
	local c, half = {o.x + o.size / 2, o.y + o.size / 2}, max(o.size / 2, A.h * 0.12)
	local cut = hole(o)
	local parts = {{part(29, 48) * 1.8, 1.34, 0.34}, {part(11, 28) * 1.3, 1.2, 0.26}, {part(1, 10) * 1.2, 1.08, 0.16}}
	for k, p in ipairs(parts) do
		local r = half * (1 + (p[2] - 1 + 0.06) * size())
		-- Only how strong it is changes, so the soft shape is made once.
		local v = floor(min(1, p[1] * 1.5 * force()) * 60 + 0.5) / 60
		if v > 0.01 then draw.raw(c[1] - r, c[2] - r, c[1] + r, c[2] + r, o.r + r - half, mix(list, (3 - k) / 2), 0.9 * v, string.format('\\blur%.0f%s', min(90, half * p[3] * size()), cut)) end
	end
end
function show.blob(list, _, o)
	local cx, cy, half = o.x + o.size / 2, o.y + o.size / 2, max(o.size / 2, A.h * 0.12)
	local cut = hole(o)
	local r = o.size > 0 and o.r or half
	local flat = half - r
	for k = 3, 1, -1 do
		local pts, n = {}, 28
		for i = 0, n - 1 do
			local a = i / n * 2 * math.pi
			local ca, sa = cos(a), sin(a)
			-- How far the edge of the cover is in this direction.
			local m = max(math.abs(ca), math.abs(sa))
			local d = half / m
			if flat * m < 0 or min(math.abs(ca), math.abs(sa)) * d > flat then
				local u = flat * (math.abs(ca) + math.abs(sa))
				d = u + math.sqrt(max(0, r * r - flat * flat * (math.abs(ca) - math.abs(sa)) ^ 2))
			end
			-- The same on both sides, so that it closes.
			local b = 1 + floor(math.abs(((i / n * 2 + 0.5) % 2) - 1) * 40)
			local v = part(b, min(48, b + 6)) * force()
			local out = half * size() * (0.05 * k + v * (0.16 + 0.1 * k) + 0.035 * sin(a * 3 + turn * 1.3 + k) + 0.025 * sin(a * 5 - turn * 1.9 + k * 2))
			pts[i + 1] = {cx + ca * (d + out), cy + sa * (d + out)}
		end
		draw.round_through(pts, mix(list, (k - 1) / 2), 0.2 + 0.14 * (3 - k), cut)
	end
end

--[[ The words ]]

local rows, rows_for = {}, nil
local lit = {} -- a spring for each line that is or was sung
local function wrap(s, size, room)
	if text.width(s, size, true) <= room then return {s} end
	local out, now = {}, ''
	local function push(piece)
		local next = now .. piece
		if now ~= '' and text.width((next:gsub('%s+$', '')), size, true) > room then out[#out + 1] = (now:gsub('%s+$', '')) now = (piece:gsub('^%s+', '')) else now = next end
	end
	for word in s:gmatch('%S+%s*') do
		if text.width(word, size, true) > room or word:find('[\227-\234]') then
			-- Japanese, Chinese and Korean have no spaces to break at.
			for c in word:gmatch('[%z\1-\127\194-\244][\128-\191]*') do push(c) end
		else push(word) end
	end
	if now ~= '' then out[#out + 1] = now end
	return out
end
local function arrange(o)
	local size = 25 * A.s * A.look.lyrics_size * (o.beside and 0.8 or 1)
	local room = o.lx1 - o.lx0
	local key = table.concat({lyrics.version, floor(room), floor(size * 10)}, ' ')
	if key == rows_for then return rows, size end
	rows_for, lit = key, {}
	rows = {}
	local y = 0
	for i, l in ipairs(lyrics.lines) do
		local r = {lines = l.text == '' and {lyrics.timed and '♪' or ''} or wrap(l.text, size, room / 1.06), under = l.under and wrap(l.under, size * 0.62, room) or {}}
		r.y, r.h = y, #r.lines * size * 1.24 + #r.under * size * 0.8
		y = y + r.h + (lyrics.timed and size * 0.72 or l.text == '' and 0 or size * 0.16)
		rows[i] = r
	end
	rows.long = y
	motion.put(scroll, lyrics.timed and -1e9 or 0)
	return rows, size
end
local function draw_words(o)
	local rows, size = arrange(o)
	local t = time()
	local now, inner = lyrics.line_at(t)
	local view = o.ly1 - o.ly0
	local hold = view * 0.38
	if M.free and mp.get_time() > M.free then M.free = nil end
	if not M.free then
		local to
		if lyrics.timed then
			local r = rows[max(1, now)]
			to = r.y + (now > 0 and r.h / 2 or 0) - hold
		else
			-- Nobody has written down when they are sung, so they go by as the song does.
			to = rows.long < view and (rows.long - view) / 2 or (rows.long - view) * max(0, min(1, (t / max(1, A.p.duration or 1) - 0.06) / 0.88))
		end
		if scroll.x < -1e8 then motion.put(scroll, to) elseif math.abs(scroll.to - to) > (lyrics.timed and 0.5 or 2) then motion.go(scroll, to, 'follow', 0.2) end
	end
	if lyrics.timed and now < #rows and not A.p.pause then
		-- Awake for the next one.
		local wait = (lyrics.lines[now + 1].at - inner) / max(0.01, A.p.speed)
		if M.next then M.next:kill() end
		M.next = mp.add_timeout(max(0.01, wait + 0.005), A.request)
	elseif not lyrics.timed and not M.free and not A.p.pause then
		if M.next then M.next:kill() end
		M.next = mp.add_timeout(0.25, A.request)
	end
	A.zone({id = 'lyrics', wheel = M.wheel}, o.lx0, o.ly0, o.lx1, o.ly1)
	local pad = size * 1.3
	for i = 1, #rows do
		local r = rows[i]
		local y = o.ly0 + r.y - scroll.x
		if y > o.ly1 then break end
		if y + r.h > o.ly0 then
			local m = lit[i]
			local on = i == now and 1 or 0
			if not m and on == 1 then m = motion.new(0) lit[i] = m end
			if m and m.to ~= on then motion.go(m, on, on == 1 and 'near' or 'sink', 0.004) end
			local v = m and m.x or 0
			if m and on == 0 and v < 0.005 then lit[i] = nil end
			-- It fades towards both ends.
			local mid = y + r.h / 2
			local edge = max(0, min(1, (mid - o.ly0) / pad)) * max(0, min(1, (o.ly1 - mid) / pad))
			local hover = A.over and A.over.id == 'lyric-' .. i
			local base = lyrics.timed and (hover and 0.7 or i < now and 0.3 or 0.42) or 0.86
			local a = (base + (1 - base) * max(0, min(1, v))) * edge * (M.appear or 1)
			if a > 0.01 then
				draw.place(o.lx0, mid, 1 + 0.06 * v, 0, 0, 1)
				local words = on == 1 and lyrics.lines[i].words
				local ly = y + size * 0.62
				if words and #r.lines == 1 then
					-- Word by word, each while it is sung.
					local parts = {}
					for k, w in ipairs(words) do
						local till = words[k + 1] and words[k + 1].at or lyrics.lines[i + 1] and lyrics.lines[i + 1].at or w.at + 0.6
						parts[k] = {w.text, (0.42 + 0.58 * max(0, min(1, (inner - w.at) / max(0.05, min(0.6, till - w.at))))) * edge}
					end
					draw.parts(o.lx0, ly, size, parts, INK)
					if not A.p.pause then A.living = true end
				else
					for _, l in ipairs(r.lines) do draw.text(o.lx0, ly, 4, size, l, INK, a, true) ly = ly + size * 1.24 end
				end
				ly = y + #r.lines * size * 1.24 + size * 0.34
				for _, l in ipairs(r.under) do draw.text(o.lx0, ly, 4, size * 0.62, l, INK, a * 0.75, false) ly = ly + size * 0.8 end
				draw.home()
				if lyrics.timed and mid > o.ly0 and mid < o.ly1 then
					A.zone({id = 'lyric-' .. i, press = function() end, hover = A.request, wheel = M.wheel, release = function(_, _, inside)
						if inside then M.free = nil mp.commandv('seek', max(0, lyrics.lines[i].at + lyrics.shift + A.opt.lyrics_offset), 'absolute+exact') end
					end}, o.lx0 - 10 * A.s, max(o.ly0, y - size * 0.2), o.lx1, min(o.ly1, y + r.h + size * 0.2))
				end
			end
		end
	end
end
function M.wheel(d)
	local o = place
	if not o or not rows.long then return end
	M.free = mp.get_time() + 3
	motion.go(scroll, max(-(o.ly1 - o.ly0) * 0.4, min(rows.long - (o.ly1 - o.ly0) * 0.4, scroll.to - d * 64 * A.s)), 'follow', 0.2)
	if M.back then M.back:kill() end
	M.back = mp.add_timeout(3.02, A.request)
	A.request()
end

--[[ All of it ]]

local words_were
function M.draw()
	glass.cloak = M.on and max(0, min(1, veil.x)) or 0
	if not M.on then return end
	local s = A.s
	-- The words came, or did not: the cover moves to make room, or back.
	local words = words_on()
	if words_were ~= words then words_were = words own_words() if place then rebake(0.01) end end
	local o = place
	if veil.x > 0.003 or not place then
		local color = '100E0E'
		if study then
			local a, c = study.grid[72], {}
			local b, x = (coming or study).grid[72], max(0, min(1, veil.x))
			for i = 1, 3 do c[i] = (a[i] + (b[i] - a[i]) * x) * 0.3 end
			color = theme.ass(c)
		end
		draw.verbatim(draw.plain(0, 0, A.w, A.h, color, place and max(0, min(1, veil.x)) or 1))
	end
	if not o then return end
	local bar = require('ui/bar')
	draw.under(true)
	-- What moves stands on the controls while they are there: seen through them it would only disturb.
	local up = bar.on and bar.top > 0 and A.h - bar.top + 12 * s or 14 * s
	if lift.to ~= up then motion.go(lift, up, 'panel', 0.2) end
	if kind ~= A.opt.visualizer then
		if not show[kind] or grown.x < 0.03 then
			if show[kind] or kind then motion.put(grown, 0) end
			kind = A.opt.visualizer
			motion.go(grown, 1, 'follow', 0.004)
		else motion.go(grown, 0, 'retreat', 0.01) end
	end
	local v = kind
	if show[v] then
		hear()
		local list = colors()
		if M.moves or v == 'bars' then show[v](list, v == 'wave' and A.h or A.h - lift.x, o) end
	end
	if o.cover and not art and o.size > 0 then draw.icon('music', o.x + o.size / 2, o.y + o.size / 2, o.size * 0.34, INK, 0.5 * (1 - veil.x)) end
	if o.title then
		local who = link.about()
		local meta = M.meta()
		local name = who and who.track or meta.title or A.p.title or ''
		local artist, album = who and who.artist or meta.artist, who and who.album or meta.album
		local big = (o.beside and 20 or 25) * s
		local y = o.ty
		draw.text(o.tx, y, o.an, big, text.fit(name, big, true, o.tw), INK, 1, true)
		if artist then draw.text(o.tx, y + big * 1.18, o.an, big * 0.66, text.fit(artist, big * 0.66, false, o.tw), INK, 0.82) end
		if album and not o.beside then draw.text(o.tx, y + big * 2.1, o.an, big * 0.54, text.fit(album, big * 0.54, false, o.tw), INK, 0.55) end
	end
	if o.words and o.lx0 and lyrics.lines then draw_words(o) end
	draw.under(false)
end

local meta, meta_for
function M.meta()
	local path = mp.get_property('path')
	if meta_for == path and meta then return meta end
	meta, meta_for = {}, path
	for k, v in pairs(mp.get_property_native('metadata') or {}) do meta[k:lower()] = v end
	meta.artist = meta.artist or meta.album_artist
	return meta
end
mp.observe_property('metadata', 'native', function() meta = nil if M.on then A.request() end end)
mp.observe_property('pause', 'bool', function() if M.on then clock.t, clock.at = mp.get_property_number('time-pos', clock.t), mp.get_time() M.moves = true A.request() end end)

return M
