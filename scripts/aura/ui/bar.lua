-- The bottom of the window: an island at each side, the pill between them, and the timeline.
local mp = require('mp')
local A = require('lib/app')
local motion = require('lib/motion')
local draw = require('lib/draw')
local text = require('lib/text')
local piece = require('ui/piece')
local timeline = require('ui/timeline')
local M = {left = piece.new('bottom'), pill = piece.new('bottom'), right = piece.new('bottom'), line = piece.new('bottom'), top = 0}
local width = motion.new(0)
local max, min, floor = math.max, math.min, math.floor
local wide = false

local function tracks(kind)
	local n, on = 0, false
	for _, t in ipairs(A.p.tracks) do
		if t.type == kind and not t.albumart then n = n + 1 on = on or t.selected end
	end
	return n, on
end
local function speed_label(v) return (string.format('%.2f', v):gsub('0+$', ''):gsub('%.$', '')) .. '×' end
M.speed_label = speed_label
local function step_volume(way) A.run('no-osd', 'add', 'volume', way * A.opt.volume_step) end

local function open(name) return function(from) A.menu(name, from) end end

-- Without a film mpv would take `off` for the next one, and with a single track a touch of the wheel would silence it.
local function other_sound(way)
	local list, at = {}, 0
	for _, t in ipairs(A.p.tracks) do
		if t.type == 'audio' then
			list[#list + 1] = t.id
			if t.selected then at = #list end
		end
	end
	if #list == 0 or #list == 1 and at == 1 then return end
	A.run('set', 'aid', list[at == 0 and (way > 0 and 1 or #list) or (at - 1 + (way > 0 and 1 or -1)) % #list + 1])
end

-- What each name in the options stands for. `keep` says what stays longest when there is little room.
local make = {
	['menu'] = function() return {icon = 'menu', tip = 'Menu', keep = 5, action = open('menu')} end,
	['subtitles'] = function()
		local n, on = tracks('sub')
		return {icon = 'subtitles', tip = n > 0 and 'Subtitles' or 'No subtitles', off = not on, keep = 8, action = open('subtitles'),
			wheel = function(way) if n > 0 then A.run('cycle', 'sub', way > 0 and 'up' or 'down') end end}
	end,
	['audio'] = function()
		local n, on = tracks('audio')
		return {icon = 'audio', tip = n > 0 and 'Audio' or 'No audio', off = not on, keep = 7, action = open('audio'),
			wheel = function(way) other_sound(way) end}
	end,
	['video'] = function()
		return tracks('video') > 1 and {icon = 'video', tip = 'Video tracks', keep = 2, action = open('video')} or nil
	end,
	['previous-chapter'] = function()
		return #A.p.chapters > 0 and {icon = 'chevron_left', tip = 'Previous chapter', keep = 3, action = function() A.run('no-osd', 'add', 'chapter', -1) end} or nil
	end,
	['next-chapter'] = function()
		return #A.p.chapters > 0 and {icon = 'chevron_right', tip = 'Next chapter', keep = 3, action = function() A.run('no-osd', 'add', 'chapter', 1) end} or nil
	end,
	['chapters'] = function()
		return #A.p.chapters > 0 and {icon = 'chapters', tip = 'Chapters', keep = 4, action = open('chapters')} or nil
	end,
	['previous'] = function()
		return {icon = 'previous', tip = 'Previous file', keep = 9, action = function() A.act('prev') end, wheel = step_volume}
	end,
	['next'] = function()
		return {icon = 'next', tip = 'Next file', keep = 9, action = function() A.act('next') end, wheel = step_volume}
	end,
	['play-pause'] = function()
		return {icon = A.p.pause and 'play' or 'pause', tip = A.p.pause and 'Play' or 'Pause', solid = true, width = 46, keep = 10, action = function() A.run('cycle', 'pause') end, wheel = step_volume}
	end,
	['speed'] = function()
		local changed = math.abs(A.p.speed - 1) > 0.001
		return {label = speed_label(A.p.speed), tip = changed and 'Speed: click for normal' or 'Speed: scroll to change', active = changed, width = 50, keep = 6,
			action = function(from) if changed then A.run('no-osd', 'set', 'speed', 1) else A.menu('speed', from) end end,
			wheel = function(way) A.run('no-osd', 'add', 'speed', way * A.opt.speed_step) end}
	end,
	['loop-playlist'] = function()
		return {icon = 'loop_playlist', tip = 'Loop playlist', active = A.p.loop_playlist, keep = 1, action = function() A.run('no-osd', 'cycle-values', 'loop-playlist', 'inf', 'no') end}
	end,
	['loop-file'] = function()
		return {icon = 'loop_file', tip = 'Loop file', active = A.p.loop_file, keep = 2, action = function() A.run('no-osd', 'cycle-values', 'loop-file', 'inf', 'no') end}
	end,
	['ab-loop'] = function()
		return {icon = 'loop_ab', tip = not A.p.loop_a and 'Repeat a part: start here' or not A.p.loop_b and 'Repeat a part: end here' or 'Stop repeating', active = A.p.loop_a ~= nil, keep = 2, action = function() A.act('ab-loop') end}
	end,
	['previous-frame'] = function() return A.p.pause and A.p.film and {icon = 'frame_previous', tip = 'One frame back', keep = 3, action = function() A.run('frame-back-step') end} or nil end,
	['next-frame'] = function() return A.p.pause and A.p.film and {icon = 'frame_next', tip = 'One frame forward', keep = 3, action = function() A.run('frame-step') end} or nil end,
	['bookmark'] = function() return {icon = 'chapters', tip = 'Add a bookmark', keep = 3, action = function() A.act('bookmark') end} end,
	['dialogue'] = function() return tracks('sub') > 0 and {icon = 'chat', tip = 'Dialogue', keep = 3, action = open('dialogue')} or nil end,
	['crop'] = function() return A.p.film and {icon = 'crop', tip = 'Cut off black bars', keep = 2, action = function() A.act('crop') end} or nil end,
	['sleep'] = function()
		local left = require('lib/watch').sleep_left()
		return {icon = 'moon', tip = left and 'Sleep timer: ' .. left or 'Sleep timer', active = left ~= nil, keep = 2, action = open('sleep')}
	end,
	['shuffle'] = function() return {icon = 'shuffle', tip = 'Shuffle', active = A.shuffle, keep = 1, action = function() A.act('shuffle') end} end,
	['playlist'] = function()
		return {icon = 'playlist', tip = A.p.playlist_count > 1 and 'Playlist (' .. A.p.playlist_count .. ')' or 'Playlist', keep = 6, action = open('playlist')}
	end,
	['profiles'] = function() return A.has_profiles and {icon = 'profiles', tip = 'Profiles', keep = 5, action = open('profiles')} or nil end,
	['quality'] = function() return A.p.network and not A.p.torrent and {icon = 'quality', tip = 'Stream quality', keep = 5, action = open('stream-quality')} or nil end,
	['open-file'] = function() return {icon = 'open', tip = 'Open a file', keep = 4, action = open('open-file')} end,
	['search'] = function() return {icon = 'search', tip = 'Keys and commands', keep = 2, action = open('keybinds')} end,
	['settings'] = function() return {icon = 'settings', tip = 'Settings', keep = 4, action = open('settings')} end,
	['fullscreen'] = function()
		return {icon = A.p.fullscreen and 'fullscreen_exit' or 'fullscreen', tip = A.p.fullscreen and 'Leave fullscreen' or 'Fullscreen', keep = 9, action = function() A.run('cycle', 'fullscreen') end}
	end,
}

local function build(list, side)
	local out, w = {}, 0
	for name in list:gmatch('[^,%s]+') do
		name = name:gsub('^button:', '')
		local b = make[name] and make[name]()
		if not b and A.buttons[name] then b = A.buttons[name]() end
		if b then
			b.id, b.w = side .. name, (b.width or 38) * A.s
			out[#out + 1] = b
			w = w + b.w
		end
	end
	return out, w
end

-- Leaves out what matters least until it fits.
local function squeeze(list, w, room)
	while w > room and #list > 0 do
		local least = 1
		for i, b in ipairs(list) do if b.keep < list[least].keep then least = i end end
		w = w - list[least].w
		table.remove(list, least)
	end
	return w
end

function M.set(on, x)
	for _, p in ipairs({M.left, M.pill, M.right, M.line}) do
		local want = on
		if p == M.line and A.opt.timeline ~= 'island' and not M.folds then want = false end
		if wide and (p == M.left or p == M.right) then want = false end
		p:set(want, x)
	end
	M.on = on
end
function M.point(x, y) for _, p in ipairs({M.left, M.pill, M.right, M.line}) do p:point(x, y) end end
function M.visible() return M.left:visible() or M.pill:visible() or M.right:visible() or M.line:visible() end

-- Goes to another width with a swing, but at once with the window. Another size of everything takes it along.
local function eased(m, target, p)
	if m.for_s and m.for_s ~= A.s then
		local k = A.s / m.for_s
		m.x, m.to, m.v, m.for_s = m.x * k, m.to * k, m.v * k, A.s
	end
	if math.abs(m.to - target) > 0.001 then
		if m.x == 0 or target == 0 or not p:visible() or m.for_w ~= A.w then motion.put(m, target) else motion.go(m, target, 'panel', 0.1) end
		m.for_w, m.for_s = A.w, A.s
	end
	return m.x
end
local left_w, right_w = motion.new(0), motion.new(0)
local fold -- 0 with the timeline on a piece of its own, 1 with it in the pill

-- Buttons that come pop in, and those that go fade away where they stood.
local function changes(p, list)
	local had, have, same = p.had, {}, #list == p.count
	for _, b in ipairs(list) do
		have[b.id] = b
		same = same and had and had[b.id] ~= nil
	end
	p.count = #list
	if same then p.had = have return end
	if had and p.show.x > 0.9 then
		for id in pairs(have) do if not had[id] then p:born(id) end end
		for id, b in pairs(had) do
			if have[id] then p:keep(id, b.x) elseif b.x then p:bury(b) end
		end
	end
	p.had = have
end

local function row(p, list, x, y, w, h, pad)
	changes(p, list)
	if #list == 0 or not p:begin(x, y, w, h, h / 2) then draw.home() return end
	p:ghosts(y + h / 2)
	A.zone({id = 'glass', wheel = step_volume}, x, y, x + w, y + h)
	x = x + pad
	for _, b in ipairs(list) do
		p:button(b, x, y + h / 2, h)
		b.x = x + b.w / 2
		x = x + b.w
	end
end

function M.draw()
	local s, t = A.s, A.theme
	local m, gap, h, pad = 14 * s, 8 * s, 46 * s, 5 * s
	local island = A.opt.timeline == 'island'
	local y = A.h - m - h
	local lh = 38 * s
	local in_pill = island and 0 or 1
	fold = fold or motion.new(in_pill)
	if fold.to ~= in_pill then
		if M.pill:visible() then motion.go(fold, in_pill, 'morph', 0.002) M.folds = true else motion.put(fold, in_pill) end
	end
	local f = max(0, min(1, fold.x))
	if M.folds then
		-- On the way, it is as much there as the pill is.
		if fold.x == fold.to then M.folds = false end
		M.line.on = M.pill.on and (M.folds or island)
		motion.put(M.line.show, (M.folds or island) and M.pill.show.x or 0)
	end
	M.top = y - (gap + lh) * (1 - f)
	-- Names go above the timeline: what lies on glass would show through other glass on top of it.
	M.left.tip_y, M.pill.tip_y, M.right.tip_y = M.top, M.top, M.top
	-- All of it covers the same distance, and so moves as one.
	M.left.from, M.pill.from, M.right.from, M.line.from = M.top, M.top, M.top, M.top
	if not M.visible() then return end

	local mid, mw = build(A.opt.pill, 'pill-')
	mw = squeeze(mid, mw, A.w - 2 * m - 2 * pad) + 2 * pad
	local a, b = '', ''
	local lw, rw = 0, 0
	if not island then
		a, b = timeline.labels()
		lw = text.width(a, 13 * s, true) + 10 * s
		rw = text.width(b, 13 * s, false) + 18 * s
	end
	local left, w1 = build(A.opt.left, 'left-')
	local right, w2 = build(A.opt.right, 'right-')
	local full = A.w - 2 * m
	local least = island and mw or mw + lw + rw + 120 * s
	local side = max(0, (full - least) / 2 - gap)
	w1, w2 = squeeze(left, w1, side - 2 * pad), squeeze(right, w2, side - 2 * pad)
	if #left > 0 then w1 = w1 + 2 * pad end
	if #right > 0 then w2 = w2 + 2 * pad end

	-- With the timeline inside, the pill gets wider while the pointer is on the line.
	local target = mw
	if not island then
		local rest = min(620 * s, full - 2 * max(w1, w2) - 2 * gap)
		local want = (A.over and A.over.timeline or timeline.drag) and M.on or false
		if want ~= wide then
			wide = want
			if M.on then M.left:set(not wide) M.right:set(not wide) end
		end
		target = wide and min(full, 1100 * s) or max(least, rest)
	elseif wide then
		wide = false
	end
	local pw = eased(width, target, M.pill)
	w1, w2 = eased(left_w, w1, M.left), eased(right_w, w2, M.right)

	row(M.left, left, m, y, w1, h, pad)
	draw.home()
	row(M.right, right, A.w - m - w2, y, w2, h, pad)
	draw.home()

	local x, place = (A.w - pw) / 2, nil
	changes(M.pill, mid)
	if M.pill:begin(x, y, pw, h, h / 2) then
		M.pill:ghosts(y + h / 2)
		A.zone({id = 'glass', wheel = step_volume}, x, y, x + pw, y + h)
		local bx = x + pad
		for _, spec in ipairs(mid) do
			M.pill:button(spec, bx, y + h / 2, h)
			spec.x = bx + spec.w / 2
			bx = bx + spec.w
		end
		if f < 1 then place = {bx + 6 * s, x + pw - 16 * s}
		elseif not island then
			local cy = y + h / 2
			draw.text(bx + 6 * s, cy, 4, 13 * s, a, t.ink, 1, true)
			local x0, x1 = bx + lw + 6 * s, x + pw - rw - 6 * s
			timeline.draw(x0, x1 - x0, cy)
			draw.text(x + pw - 16 * s, cy, 6, 13 * s, b, t.ink, t.dim)
			A.zone(timeline.zone(y), x0 - 8 * s, y, x1 + 8 * s, y + h)
		end
	end
	draw.home()

	if f < 1 then
		-- From the one place to the other it flies with all that is on it, and its glass melts into that of the pill.
		local function way(from, to) return from + (to - from) * f end
		local ly = way(y - gap - lh, y)
		local lx, tall = way(m, x), way(lh, h)
		if M.line:begin(lx, ly, A.w - 2 * lx, tall, tall / 2, 1 - f) then
			a, b = timeline.labels()
			local cy = ly + tall / 2
			local first, final = m + 16 * s, m + full - 16 * s
			if place then first, final = way(first, place[1]), way(final, place[2]) end
			lw, rw = text.width(a, 13 * s, true), text.width(b, 13 * s, false)
			draw.text(first, cy, 4, 13 * s, a, t.ink, 1, true)
			draw.text(final, cy, 6, 13 * s, b, t.ink, t.dim)
			local x0, x1 = first + 14 * s + lw, final - 14 * s - rw
			timeline.draw(x0, x1 - x0, cy)
			A.zone(timeline.zone(ly), lx, ly, A.w - lx, ly + tall + gap / 2 * (1 - f))
		end
		draw.home()
	end
end

return M
