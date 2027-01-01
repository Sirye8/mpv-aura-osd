-- mpv-aura-osd: a floating glass interface for mpv. GPL-3.0-or-later, see LICENSE and NOTICE.
unpack = unpack or table.unpack -- newer Lua has it there
local mp = require('mp')
local options = require('mp.options')
local A = require('lib/app')
local motion = require('lib/motion')
local theme = require('lib/theme')
local draw = require('lib/draw')
local glass = require('lib/glass')
local morph = require('lib/morph')
local files = require('lib/files')
local bar = require('ui/bar')
local volume = require('ui/volume')
local top = require('ui/top')
local pill = require('ui/pill')
local others = require('lib/others')
local tip = require('ui/tip')
local timeline = require('ui/timeline')
local menu = require('ui/menu')
local config = require('lib/config')
local cards = require('ui/cards')
local link = require('lib/link')
local system = require('lib/system')
local messages = require('lib/messages')
local skips = require('lib/skips')
local start = require('ui/start')
local around = require('ui/around')
local music = require('ui/music')
require('lib/watch')
require('lib/update')
local keep = require('lib/keep')
require('lib/equalizer')
require('lib/look')
local mouse = require('lib/mouse')
local api = require('api')
local utils = require('mp.utils')
local p, opt = A.p, A.opt
local max, min, abs, ceil = math.max, math.min, math.abs, math.ceil

--[[ Drawing ]]

local OVERLAY = 1
local last, last_frame, pending, busy, again = mp.get_time(), 0, false, 0, false
local sent_ass, sent_glass = '', nil
local make_room, put_subs, keep_apart, weigh_signs
local position, told_time
local pointed = 0

-- Windows wakes programs 64 times a second unless they ask for better, which we do while something moves.
local exact, sharper = false, false
local clock_of_windows
if mp.get_property('platform') == 'windows' then
	local ok, lib = pcall(function()
		local ffi = require('ffi')
		ffi.cdef('unsigned timeBeginPeriod(unsigned); unsigned timeEndPeriod(unsigned);')
		local winmm = ffi.load('winmm')
		return winmm.timeBeginPeriod and winmm
	end)
	if ok and lib then clock_of_windows, exact = lib, true end
end
local function sharp(on)
	if not exact or on == sharper then return end
	sharper = on
	if on then clock_of_windows.timeBeginPeriod(1) else clock_of_windows.timeEndPeriod(1) end
end

local ticker, touch, frame, follow, lively, between, quick, nudge, set_clock
local light, heavy = 1 / 60, 1 / 60 -- seconds between frames that leave the glass alone, and that move it
local animating = false -- whether the last frame left something on its way
local windows = mp.get_property('platform') == 'windows'
local arm
local function due() return mp.get_time() - last_frame >= A.interval end

-- Nothing runs between a frame and the answer of mpv that it has taken it.
local function replied()
	busy = busy - 1
	if busy > 0 then return end
	if animating then
		again = false
		if due() then frame() else arm() end
	elseif again then
		again = false
		A.request()
	end
end
local function send(command)
	busy = busy + 1
	mp.command_native_async(command, replied)
end

local behind = require('lib/behind')
glass.behind = behind
-- mpv runs the shader for screenshots as well. It leaves them alone by their size, but a film can have the size of the
-- window, and then the glass has to go away for a moment. That can be seen, so it's only for pictures that are kept.
local function veil(on) if sent_glass and glass.live and glass.same and not glass.rests then send({'change-list', 'glsl-shader-opts', 'add', on and sent_glass or 'aura_n=0'}) end end
function A.grab_now(what)
	-- Waited for, or the grab could overtake it.
	if sent_glass and glass.live and glass.same and not glass.rests then mp.command_native({'change-list', 'glsl-shader-opts', 'add', 'aura_n=0'}) end
	local shot = mp.command_native({name = 'screenshot-raw', flags = what, format = 'bgr0'})
	veil(true)
	return shot
end
-- A screenshot that is saved is taken from another thread, and nobody says when. So while it is made the panels get the
-- glass that is used above signs, which is ours to draw and not in the picture, and the shader rests.
local holds = 0
local function let_go()
	holds = holds - 1
	if holds > 0 then return end
	glass.hold, glass.rests = false, false
	behind.thaw()
	A.request()
end
function A.screenshot(flags, done)
	local function take()
		mp.command_native_async({name = 'screenshot', flags = flags, _flags = {'no-osd'}}, function(...)
			if done then done(...) end
		end)
	end
	if not (glass.live and glass.same) or glass.count() == 0 then return take() end
	holds = holds + 1
	glass.hold = true
	behind.freeze()
	local began = mp.get_time()
	local wait
	wait = mp.add_periodic_timer(0.015, function()
		if not behind.ready() and mp.get_time() - began < 0.5 then return end
		wait:kill()
		glass.rests = true
		A.request()
		-- Until mpv has drawn without it. The small picture for the card is taken first, then the big one, which begins
		-- long before the time is up.
		mp.add_timeout(0.07, function()
			A.kept = {at = mp.get_time(), shot = mp.command_native({name = 'screenshot-raw', flags = flags, format = 'bgr0'})}
			take()
			mp.add_timeout(0.35, let_go)
			mp.add_timeout(8, function() A.kept = nil end)
		end)
	end)
end

local function progress_wanted()
	local o = opt.progress
	return o == 'always' or (o == 'windowed' and not p.fullscreen) or (o == 'fullscreen' and p.fullscreen)
end

-- Someone who writes all options of the shaders can undo our last ones, and glass would stay where nothing is.
-- Only looked at while things rest, since each frame changes them.
local guarding = false
local function glass_changed(_, now)
	if busy > 0 or not now or not sent_glass then return end
	for k, v in sent_glass:gmatch('(aura_%w+)=([^,]+)') do
		if now[k] ~= v then sent_glass = nil A.request() return end
	end
end
local function guard(on)
	if on == guarding then return end
	guarding = on
	if on then mp.observe_property('glsl-shader-opts', 'native', glass_changed) else mp.unobserve_property(glass_changed) end
end

-- What is made once for a look, and not with each frame, waits for the end of a change.
local function arrived()
	music.resized()
	behind.look(true)
end
function frame()
	local now = mp.get_time()
	-- A frame that mpv has not taken yet is not worth another one.
	if busy > 0 then again = true ticker:kill() return end
	position = nil
	-- This frame already shows where the pointer went, so that does not ask for another.
	local asked = pending
	pending = true
	follow()
	pending = asked
	-- A late frame holds things up for a moment, which looks better than a jump.
	motion.step(min(A.fast and max(0.025, 1.6 * A.interval) or 0.1, now - last))
	last, last_frame = now, now
	if A.w <= 0 or not A.theme then return end
	morph.step(arrived)

	put_subs()
	draw.start()
	glass.start(A.theme, A.s)
	A.zones, A.living = {}, false
	around.draw()
	if progress_wanted() and p.duration and p.duration > 0 and not p.image then
		-- A thin line for when nothing else is there.
		local away = 1 - max(0, min(1, bar.pill.show.x))
		local size = A.look.progress_size * A.s * away
		if size > 0.1 then
			draw.box(0, A.h - size, A.w, A.h, 0, '000000', 0.35)
			draw.box(0, A.h - size, A.w * A.position() / p.duration, A.h, 0, A.theme.accent, 1)
		end
	end
	music.draw()
	start.draw()
	around.line()
	local torrent = package.loaded['lib/torrent']
	if torrent then torrent.draw() end
	menu.under()
	volume.draw()
	top.draw()
	bar.draw()
	cards.draw()
	pill.draw()
	tip.draw()
	menu.draw()
	around.cover()

	-- The bar has its place only now when it was never there before.
	make_room()
	local shader, ass = glass.finish(), draw.finish()
	keep_apart(glass.live and glass.count() > 0)
	link.boxed(not motion.any())
	local new = ass ~= sent_ass or shader and shader ~= sent_glass
	if ass ~= sent_ass then
		sent_ass = ass
		send({name = 'osd-overlay', id = OVERLAY, format = ass == '' and 'none' or 'ass-events', data = ass, res_x = A.w, res_y = A.h, z = 2000})
	end
	-- After the rest: this waits for the next picture, and what comes behind it would miss that one.
	A.interval = light
	if shader and shader ~= sent_glass then
		A.interval = heavy
		sent_glass = shader
		-- Only ours: other scripts have shaders with options as well.
		send({'change-list', 'glsl-shader-opts', 'add', shader})
	end
	if new and between() and not quick() then nudge() end
	-- Things also move under a pointer that rests.
	touch()
	position = nil
	-- Some things move for as long as they are there.
	animating = motion.any() or A.living
	if animating then lively() end
	if animating and busy == 0 then
		arm()
	else
		ticker:kill()
	end
	if not animating then sharp(false) end
	guard(not animating and sent_glass ~= nil)
end

-- Asking means waiting until mpv has a moment, so while the timeline is there mpv tells us instead.
function A.position()
	position = position or told_time or mp.get_property_number('time-pos', 0)
	return position
end

-- Wakes up once for every frame, and only while something moves.
ticker = mp.add_timeout(1, function() if due() then frame() else arm() end end)
ticker:kill()
function arm()
	if ticker:is_enabled() then return end
	sharp(true)
	local left = max(0, A.interval - (mp.get_time() - last_frame))
	-- mpv sleeps in whole milliseconds on Windows and keeps the processor busy for the rest of one.
	if windows and exact then left = ceil(left * 1000 - 0.2) / 1000 + 0.0001
	-- Without that clock the only other way to be on time is to look all the time.
	elseif windows then left = min(left, 0.001) end
	ticker.timeout = max(0.0001, left)
	ticker:resume()
end
A.interval = 1 / 60 - 0.0006

-- Nothing moves, and the pointer has not for a while.
function A.rests() return not motion.any() and mp.get_time() - pointed > 0.3 end
function A.request()
	if busy > 0 then again = true return end
	if pending or ticker:is_enabled() then return end
	pending = true
	mp.add_timeout(0, function()
		pending = false
		if not ticker:is_enabled() then
			if not animating then last = mp.get_time() end
			frame()
		end
	end)
end

--[[ The frame rate. While a film plays, mpv leaves the time between two pictures to the next
picture, and what we draw waits for it: 24 times a second. Two things change that, and neither
touches the sound or how the film is timed:
- `video-timing-offset` is how early mpv starts on a picture. Nothing else is drawn from then on.
- mpv holds back new overlays while its own messages wait for their turn. `show-progress` for the
  bar makes them take it, and shows nothing as long as `osd-bar` is off. ]]

local NUDGE = {name = 'show-progress', _flags = {'osd-bar'}}
local offset -- what it was before us, while we have it at 0
-- Another script may have it at 0 for the same reason, which is not what to go back to.
local own_offset = mp.get_property_number('video-timing-offset', 0.05)
local alive = 0
local rest
-- A film of 48 pictures a second or more is smooth enough to move along with. Drawing between those as well would
-- take the time that it needs itself: at 4K, every second picture of a panel cost one of the film.
function quick() return (p.film_fps or 0) * p.speed >= 45 end
function between()
	return opt.full_frame_rate and not p.pause and p.video_sync == 'audio' and not p.osd_bar and not p.repeated
end
local function shown()
	return start.visible() or bar.visible() or menu.visible() or cards.any() or volume.glass:visible() or top.title:visible() or top.buttons:visible() or motion.any()
end
-- Without waiting: mpv may be busy with a picture.
local function lead(v)
	p.offset = v
	mp.command_native_async({'set', 'video-timing-offset', tostring(v)}, function() end)
end
local function calm_down()
	rest:kill()
	if offset and p.offset == 0 then lead(offset) end
	offset = nil
	set_clock()
end
rest = mp.add_periodic_timer(1, function()
	if shown() then alive = mp.get_time() elseif mp.get_time() - alive > 1 then calm_down() end
end)
rest:kill()
function nudge() send(NUDGE) end
-- Someone is there, or something moves.
function lively()
	alive = mp.get_time()
	if offset or not p.loaded or not between() then return end
	offset = own_offset
	lead(0)
	rest:resume()
	set_clock()
end

--[[ Keeping up with playback: only as often as something on screen changes with it. ]]

local clock
local function cache()
	A.cache = nil
	if not p.network then return end
	local c = mp.get_property_native('demuxer-cache-state')
	if not c or not c['seekable-ranges'] then return end
	A.cache = {}
	for _, r in ipairs(c['seekable-ranges']) do A.cache[#A.cache + 1] = {r.start or 0, r['end'] or 0} end
end
clock = mp.add_periodic_timer(1, function()
	if bar.on then cache() end
	A.request()
end)
clock:kill()
local following = false
local function hear(_, v) told_time = v end
function set_clock()
	local want = bar.on or offset ~= nil
	if following ~= want then
		following, told_time = want, nil
		if following then mp.observe_property('time-pos', 'number', hear) else mp.unobserve_property(hear) end
	end
	local every
	if not p.pause and p.duration and A.w > 0 then
		if bar.on then every = max(0.05, min(0.25, p.duration / A.w / p.speed))
		elseif progress_wanted() then every = max(0.25, min(5, p.duration / A.w / p.speed)) end
	end
	if not every then clock:kill() return end
	if clock.timeout ~= every or not clock:is_enabled() then
		clock:kill()
		clock.timeout = every
		clock:resume()
	end
end

--[[ Looks and size ]]

local function pace()
	-- Whatever the screen does, from 24 times a second to 500. mpv tells us when the window goes to another one.
	local hz = p.display_fps
	hz = hz and hz >= 10 and min(hz, 1000) or 60
	-- Otherwise mpv only draws together with the pictures of the film.
	A.fast = p.pause or between() or (p.video_sync or ''):find('^display') ~= nil
	-- Another script can have mpv repeat the pictures of the film, as Rich Presence does while its panel is open.
	-- We move along with those, as both ways at once are too much.
	local every = hz
	if p.repeated and not p.pause then every, A.fast = min(hz, p.repeated), true end
	-- A hair longer than a refresh: mpv makes a redraw that comes sooner wait for a whole one more.
	light = A.fast and 1 / every + 0.0001 or max(1 / hz, 0.0074)
	-- And a hair shorter than a picture of the film, so that each one has something new.
	if quick() and not p.pause then light = max(light, 1 / (p.film_fps * p.speed) - 0.0006) end
	heavy = light
	A.interval = light
	-- Its glass is made again for each picture too, so ours leaves some of the time to it.
	if p.repeated and not p.pause then heavy = max(heavy, 2 / hz + 0.0001) end
	if p.repeated and offset then calm_down() end
end

local look
local function dress()
	motion.style, motion.speed = opt.motion, motion.speeds[opt.speed] or motion.speeds.snappy
	system.watch(opt.theme == 'system' or opt.accent == 'system')
	local mode = opt.theme == 'contrast' and 'solid' or opt.glass
	local numbers = timeline.shape(opt.timeline_style)
	for _, k in ipairs({'glow_strength', 'glow_warmth', 'glow_edge', 'progress_size', 'lyrics_size', 'visualizer_size', 'visualizer_strength'}) do numbers[k] = opt[k] end
	look = {look = numbers,
		theme = theme.make(opt.theme, opt.accent, opt.glass_strength, {ground = opt.theme_ground, ink = opt.theme_ink}, around.color(), {highlight = opt.glass_highlight, color = opt.glass_color, system = system}),
		glass = {mode = mode, plain = mode == 'live' and 0 or 1, full = mode == 'solid' and 1 or 0, shadow = max(0, min(1.5, opt.shadow)), round = max(0, min(1, opt.roundness)),
			blur = max(0.1, min(2.5, opt.glass_blur)), bend = max(0, min(1, opt.glass_bend)), fringe = max(0, min(1, opt.glass_fringe))}}
	look.glass.film_now = glass.film(look.theme, mode, look.glass.shadow)
end

local function measure(changed)
	local d = p.dims
	A.w, A.h = d.w or 0, d.h or 0
	local s = (p.fullscreen and opt.scale_fullscreen or opt.scale) * (p.hidpi or 1)
	-- A small window gets a smaller interface before parts of it are left out.
	s = s * max(0.7, min(1, A.w / (760 * s), A.h / (420 * s)))
	if changed == true then
		look.s = s
		morph.set(look, opt.font, glass.count() == 0 and not start.visible() and not music.on)
	else morph.size(s) end
	-- What the shader drew on is gone as soon as the file is.
	glass.setup(p.vo, d, p.loaded and p.target or nil, (p.rotate or 0) % 180 ~= 0, p.out)
	link.look()
	around.apply()
	music.resized()
	set_clock()
	A.request()
end

--[[ The pointer ]]

local held
local over_bound = false

local function inside(z, x, y) return x >= z.x0 and x < z.x1 and y >= z.y0 and y < z.y1 end

local function find(x, y)
	if not A.mouse.hover then return nil end
	for i = #A.zones, 1, -1 do
		if inside(A.zones[i], x, y) then return A.zones[i] end
	end
end

local right_bound = false
local function bind_right(on)
	if on == right_bound then return end
	right_bound = on
	if on then mp.enable_key_bindings('aura_right', 'allow-hide-cursor') else mp.disable_key_bindings('aura_right') end
end
local function bind(on)
	if on == over_bound then return end
	over_bound = on
	if on then mp.enable_key_bindings('aura_glass', 'allow-hide-cursor') else mp.disable_key_bindings('aura_glass') end
end

-- What lies on the film keeps the mouse when something else starts to listen.
function A.on_top() if over_bound then bind(false) bind(true) end end

others.need = function() return menu.visible() or pill.visible() or cards.any() end

-- Subtitles go above the bar while it is there, with the same swing. Plain text has a margin for that. Lines with a
-- style of their own and pictures of text only move with `sub-pos`, and only when mpv may touch them at all; `yes`
-- allows that without changing how they look. Changing that while a file plays makes mpv forget the lines it has
-- already read, and signs made of hundreds of pieces fall apart. So it is only done before the subtitles are opened.
local raised, covered = 0, 0
local lift = motion.new(0)
local margin, place = 0, nil -- what we have set, and what was there before
local MARK = 0.0137 -- at the end of our places, to know them again in what mpv saved for a file
local styled = false
local function set(k, v) mp.command_native_async({'no-osd', 'set', k, tostring(v)}, function() end) end
function put_subs()
	local h = lift.x
	if abs(h - lift.to) < 0.002 then h = lift.to end
	local by = not styled and h > 0 and math.floor(h * 720 + 0.5) or 0
	if abs(by - margin) >= 2 or by ~= margin and h == lift.to then margin = by set('sub-margin-y-offset', by) end
	if styled and h > 0.0005 and p.sub_override ~= 'no' and p.sub_override ~= false then
		local top, bottom = max(0, p.dims.mt or 0), max(0, p.dims.mb or 0)
		-- Measured on the picture, and a little less, as there is always some room below a line already.
		local up = max(0, min(45, (h * A.h - bottom) / max(1, A.h - top - bottom) * 100 - 2))
		if not place then place = {base = p.sub_pos or 100} end
		local to = math.floor((place.base - up) * 10) / 10 + MARK
		if not place.now or abs(place.now - to) >= 0.25 or h == lift.to and place.now ~= to then place.now = to set('sub-pos', to) end
	elseif place then
		set('sub-pos', place.base)
		place = nil
	end
end
-- With `blend-subtitles`, mpv puts a line on the glass with each new picture, and under it when it draws the same
-- picture again. We do both in turn, so the glass around a line would flicker. They are kept off the picture while there
-- is glass. mpv-rich-presence does the same, so whoever still has glass takes over when the other one is done.
local apart, blended = false, nil
-- Whether a sign with drawings is there. The text of one can be a megabyte, so it is only read while there is glass.
local sign, jumped, typeset, was_drawn = nil, false, false, false
local ahead = require('lib/ahead')
local lifted = mp.add_timeout(6, function() motion.go(glass.veil, 0, 'retreat', 0.004) A.request() end)
lifted:kill()
function weigh_signs()
	-- mpv tells about the lines of hidden subtitles too.
	local on = glass.subs > 0
	local drawn = on and sign and ahead.is_sign(sign) or false
	if drawn then typeset = true ahead.ask() end
	-- After a jump it takes a moment to hear what is there. In a film with signs there may be one.
	local was = glass.signs
	glass.signs = drawn or on and (ahead.now or jumped and typeset) or false
	-- A sign mostly comes and goes with the scene.
	if drawn ~= was_drawn or glass.signs ~= was and not ahead.now then behind.look(true) end
	was_drawn = drawn
	if glass.signs ~= was or not on and glass.veil.to == 1 then
		-- One that is known ahead gives time to fade. One that is there already has to be covered at once.
		-- It stays for a while, as signs seldom come alone.
		lifted:kill()
		if drawn and glass.veil.x < 0.9 then motion.put(glass.veil, 1)
		elseif glass.signs then motion.go(glass.veil, 1, 'fade', 0.004)
		elseif on then lifted:resume()
		else motion.go(glass.veil, 0, 'retreat', 0.004) end
		A.request()
	end
end
local function signs(_, s) sign = s weigh_signs() end
local landed = mp.add_timeout(0.3, function() jumped = false weigh_signs() end)
landed:kill()
mp.register_event('seek', function() if apart then landed:kill() jumped = true weigh_signs() end end)
mp.register_event('playback-restart', function() if jumped then landed:kill() landed:resume() end end)
mp.register_event('start-file', function() typeset = false end)
function keep_apart(on)
	-- The colors behind the glass are only needed where something can lie on it.
	local colors = on and (glass.subs > 0 or glass.hold or glass.veil.x > 0)
	if colors and not behind.on then behind.start() elseif not colors and behind.on and not glass.hold then behind.stop() end
	if on == apart then return end
	apart = on
	ahead.watch(on and weigh_signs or nil)
	if on then mp.observe_property('sub-text/ass', 'string', signs)
	else
		mp.unobserve_property(signs)
		sign, jumped, glass.signs, was_drawn = nil, false, false, false
		lifted:kill()
		motion.put(glass.veil, 0)
	end
	if on and p.blend and p.blend ~= 'no' then blended = p.blend set('blend-subtitles', 'no')
	elseif not on and blended then set('blend-subtitles', blended) blended = nil end
end
mp.observe_property('blend-subtitles', 'string', function(_, v)
	p.blend = v
	if apart and v and v ~= 'no' then blended = v set('blend-subtitles', 'no') end
end)

function make_room()
	-- Before it was laid out for the first time it has no place yet.
	local h = bar.on and A.h > 0 and bar.top > 0 and (A.h - bar.top) / A.h or 0
	local above = top.title.on and A.h > 0 and 54 * A.s / A.h or 0
	if h == raised and above == covered then return end
	covered = above
	if h ~= raised then
		raised = h
		local to = opt.move_subtitles and mp.get_property('sub-align-y') == 'bottom' and h or 0
		if lift.to ~= to then motion.go(lift, to, to > 0 and 'emerge' or 'sink', 0.002) end
	end
	mp.set_property_native('user-data/osc/margins', {l = 0, r = 0, t = above, b = h})
end

local function reveal()
	local x, y, on = A.mouse.x, A.mouse.y, A.mouse.hover
	local s = A.s
	local function near(shown, distance) return on and distance <= (shown and opt.proximity_out or opt.proximity_in) * s end
	local has = p.loaded and not p.image
	local busy_menu, off = menu.on, A.disabled
	local bottom = menu.with_bar() or (not busy_menu or menu.at ~= 'pointer') and A.pinned or (held and held.zone.timeline) or (held and bar.on) or near(bar.on, bar.top - y)
	if (busy_menu and menu.at == 'pointer') or off.controls then bottom = false end
	local vx, vy, _, vh = volume.area()
	local side = volume.fits() and (A.pinned or (held and volume.glass.on) or near(volume.glass.on, max(vx - x, vy - y, y - vy - vh)))
	local above = top.wanted() and (A.pinned or near(top.buttons.on, y - 56 * s))
	if busy_menu or off.volume then side = false end
	if busy_menu or off.top_bar then above = false end
	if bar.on ~= (has and bottom or false) then
		bar.set(has and bottom or false, x)
		if bar.on then cache() tip.wake() end
		set_clock()
	end
	volume.set(has and side or false)
	top.set(above or false, x)
	make_room()
	bar.point(x, y)
	volume.point(x, y)
	top.point(x, y)
end

local moving = false
local function hover(z)
	local x, y = A.mouse.x, A.mouse.y
	local was = A.over
	A.over = z
	bind(z ~= nil)
	bind_right(z ~= nil and z.right ~= nil and not menu.on)
	if menu.on then
		-- A menu that opens under a resting pointer leaves the choice to the keys.
		if z and z.hover and (moving or menu.pointing) and (not was or was.id ~= z.id) then z.hover() end
		tip.hide()
		return
	end
	if z and z.timeline then
		timeline.hover(x, y, z.top)
	elseif z and z.tip and z.piece.on then
		if not was or was.id ~= z.id or was.tip ~= z.tip then tip.button(z.tip, z.tx, z.below or z.ty, z.below ~= nil) end
	elseif was and (was.timeline or was.tip) then
		tip.hide()
	end
end

function touch()
	if held or not A.mouse.hover then return end
	local z = find(A.mouse.x, A.mouse.y)
	if (z and z.id) ~= (A.over and A.over.id) then hover(z) else A.over = z end
end

local function point()
	local x, y = A.mouse.x, A.mouse.y
	if held and held.zone.drag then held.zone.drag(x, y) end
	reveal()
	hover(held and held.zone or find(x, y))
	-- With nothing on screen there is nothing to draw again.
	start.point()
	if A.over or start.visible() or bar.visible() or volume.glass:visible() or top.buttons:visible() or menu.visible() or cards.any() or motion.any() then A.request() end
end

local function wheel(way)
	local z = A.over
	if z and z.wheel then z.wheel(way) end
end
mp.set_key_bindings({
	{'mbtn_left', function()
		local h = held
		held = nil
		if h and h.zone.release then h.zone.release(A.mouse.x, A.mouse.y, inside(h.zone, A.mouse.x, A.mouse.y)) end
		point()
	end, function()
		point()
		if A.over then
			held = {zone = A.over}
			if A.over.press then A.over.press(A.mouse.x, A.mouse.y) end
			if A.over.timeline then timeline.hover(A.mouse.x, A.mouse.y, A.over.top) end
			A.request()
		end
	end},
	{'mbtn_left_dbl', 'ignore'},
	{'wheel_up', function() wheel(1) end},
	{'wheel_down', function() wheel(-1) end},
}, 'aura_glass', 'force')

mp.set_key_bindings({{'mbtn_right', function() if A.over and A.over.right then A.over.right(A.mouse.x, A.mouse.y) end end}}, 'aura_right', 'force')

local moved_to
local moved = false
function follow()
	if not moved then return end
	moved, moving = false, true
	point()
	moving = false
end
mp.observe_property('mouse-pos', 'native', function(_, m)
	if not m then return end
	A.mouse.x, A.mouse.y, A.mouse.hover = m.x, m.y, m.hover
	-- Far from everything, with nothing on screen, there is nothing to do.
	local key = m.x .. ',' .. m.y .. tostring(m.hover)
	if key == moved_to then return end
	moved_to = key
	-- A mouse can report far more often than there are pictures; once for each of ours is enough.
	moved, pointed = true, mp.get_time()
	lively()
	if busy > 0 then again = true elseif not ticker:is_enabled() then follow() end
end)

--[[ The player ]]

local quiet = 0 -- until then, changes come from loading a file and not from a person
local function calm() return p.loaded and mp.get_time() > quiet and not menu.on end
-- What the pill says does not have to be written in the corner as well.
local function instead_of_osd() if opt.event_pill then mp.osd_message('', 0) end end

local function watch(name, kind, fn)
	mp.observe_property(name, kind, function(_, v) fn(v) A.request() end)
end
-- mpv also tells when nothing of it is new, many times a second while something moves.
mp.observe_property('osd-dimensions', 'native', function(_, v)
	v = v or {}
	local same = true
	for _, k in ipairs({'w', 'h', 'ml', 'mr', 'mt', 'mb', 'par'}) do if v[k] ~= p.dims[k] then same = false end end
	p.dims = v
	if not same then measure() A.request() end
end)
watch('display-hidpi-scale', 'number', function(v) p.hidpi = v measure() end)
watch('fullscreen', 'bool', function(v) p.fullscreen = v measure() end)
watch('window-maximized', 'bool', function(v) p.maximized = v end)
watch('border', 'bool', function(v) p.border = v end)
watch('title-bar', 'bool', function(v) p.title_bar = v end)
watch('current-vo', 'string', function(v) p.vo = v measure() end)
mp.observe_property('video-target-params', 'native', function(_, v)
	-- How bright it is comes anew with every picture. Only what kind it is matters here.
	local same = (p.target and p.target.gamma) == (v and v.gamma)
	p.target = v
	if not same then measure() A.request() end
end)
watch('video-out-params', 'native', function(v) p.out = v measure() end)
watch('video-params/gamma', 'string', function(v) p.source_gamma = v end)
watch('video-params/rotate', 'number', function(v) p.rotate = v measure() end)
watch('display-fps', 'number', function(v) p.display_fps = v pace() end)
watch('container-fps', 'number', function(v) p.film_fps = v pace() end)
watch('vf', 'native', function(v)
	p.repeated = nil
	for _, f in ipairs(v or {}) do
		local rate = f.enabled ~= false and f.name == 'lavfi' and tonumber(((f.params or {}).graph or ''):match('^fps=(%d+%.?%d*)'))
		if rate and (f.label == 'rich-presence-pace' or rate > 40) then p.repeated = rate end
	end
	pace()
end)
watch('video-sync', 'string', function(v) p.video_sync = v pace() end)
watch('video-timing-offset', 'number', function(v)
	p.offset = v
	if v and v ~= 0 then own_offset = v end
end)
watch('osd-bar', 'bool', function(v) p.osd_bar = v pace() end)
watch('duration', 'number', function(v) p.duration = v and v > 0 and v or nil set_clock() end)
watch('chapter-list', 'native', function(v) p.chapters = v or {} end)
watch('playlist-count', 'number', function(v) p.playlist_count = v or 0 end)
watch('playlist-pos', 'number', function(v) p.playlist_pos = v end)
watch('media-title', 'string', function(v) p.title = v end)
watch('loop-file', 'string', function(v) p.loop_file = v ~= 'no' end)
watch('loop-playlist', 'string', function(v) p.loop_playlist = v ~= 'no' end)
watch('ab-loop-a', 'number', function(v) p.loop_a = v end)
watch('ab-loop-b', 'number', function(v) p.loop_b = v end)
watch('demuxer-via-network', 'bool', function(v) p.network, p.torrent = v, (mp.get_property('path') or ''):find('^torrent://') ~= nil end)
watch('volume-max', 'number', function(v) p.volume_max = max(100, v or 130) end)

local function told(v, was) return was ~= nil and v ~= nil and v ~= was and calm() end
watch('volume', 'number', function(v)
	local was = p.known_volume
	p.volume, p.known_volume = v or 0, v
	if told(v, was) then
		instead_of_osd()
		if not volume.glass.on then pill.say('volume', 'volume') end
	end
end)
watch('mute', 'bool', function(v)
	local was = p.known_mute
	p.mute, p.known_mute = v, v
	if told(v, was) then instead_of_osd() if not volume.glass.on then pill.say('volume', 'volume') end end
end)
watch('pause', 'bool', function(v)
	local was = p.known_pause
	p.pause, p.known_pause = v, v
	pace()
	set_clock()
	if told(v, was) and not bar.on and not timeline.drag then pill.say('pause', 'pause', v and 1 or 0.7) end
end)
watch('speed', 'number', function(v)
	local was = p.known_speed
	p.speed, p.known_speed = v or 1, v
	pace()
	set_clock()
	if told(v, was) then
		instead_of_osd()
		if not bar.on then pill.say('message', 'speed', nil, 'speed', 'Speed', bar.speed_label(v)) end
	end
end)

-- Subtitles lie on the glass, also with blend-subtitles.
local sub_track, sub_shown, sub_line
local drawn = {hdmv_pgs_subtitle = true, dvd_subtitle = true, dvb_subtitle = true, xsub = true}
local function weigh_subs()
	local over = sub_track and sub_shown
	styled = over and (sub_track.codec == 'ass' or drawn[sub_track.codec]) or false
	local had = glass.subs > 0
	glass.subs = not over and 0 or opt.move_subtitles and 1 or 2
	if apart and had ~= (glass.subs > 0) then weigh_signs() end
	-- Once there was a line, the ground stays the way it is for as long as something is on screen. Changing with each
	-- line would flicker.
	local now = over and (drawn[sub_track.codec] or sub_line)
	if not over then motion.put(glass.dense, 0)
	elseif now and glass.dense.to == 0 then
		if glass.live and bar.visible() then
			motion.go(glass.dense, 1, 'fade', 0.004)
			A.request()
		else motion.put(glass.dense, 1) end
	elseif not now and not shown() then motion.put(glass.dense, 0) end
end
mp.observe_property('sub-text', 'string', function(_, v)
	sub_line = v ~= nil and v ~= ''
	local long = 0
	if sub_line then for l in v:gmatch('[^\n]+') do long = max(long, #l:gsub('[\128-\191]', '')) end end
	if sub_line then
		local wide = long * 0.021 * mp.get_property_number('sub-scale', 1) + 0.06
		glass.line = shown() and glass.dense.to == 1 and max(glass.line, wide) or wide
	end
	weigh_subs()
end)
mp.observe_property('sub-pos', 'number', function(_, v)
	if not v then return end
	if abs(v * 10 % 1 - MARK * 10) < 0.002 then
		-- Ours. Without us having put it there, it was saved for this file while the bar was up.
		if not place then set('sub-pos', 100) end
		return
	end
	p.sub_pos = v
	-- Somebody moved them while they are up: that is where they go back to.
	if place then place.base, place.now = min(100, v + (place.base - (place.now or place.base))), nil A.request() end
end)
local opening = false
local function allow()
	local v = mp.get_property('sub-ass-override')
	if opening and opt.move_subtitles and v == 'no' then
		A.subs_allowed = true
		mp.set_property('sub-ass-override', 'yes')
	end
end
mp.register_event('start-file', function() opening, A.subs_allowed = true, nil end)
-- After the profiles that depend on the name of the file.
mp.add_hook('on_preloaded', 90, allow)
-- Before the scripts that look for web addresses.
mp.add_hook('on_load', 5, function(hook)
	local path = mp.get_property('path', '')
	if opt.torrents and files.is_torrent(path) then require('lib/torrent').load(hook, path) end
end)
mp.observe_property('sub-ass-override', 'native', function(_, v)
	p.sub_override = v
	if v ~= 'yes' then A.subs_allowed = nil end
	allow()
end)
-- Profiles that look at the picture come a little later. From then on a `no` is meant.
mp.register_event('playback-restart', function() if opening then mp.add_timeout(0.5, function() opening = false end) end end)
mp.observe_property('sub-visibility', 'bool', function(_, v) sub_shown = v weigh_subs() end)

local langs = {}
local function track_name(t)
	if not t then return 'Off' end
	local parts = {}
	if t.title and t.title ~= '' then parts[1] = t.title end
	if t.lang and t.lang ~= '' then parts[#parts + 1] = t.lang:upper() end
	return #parts > 0 and table.concat(parts, ' · ') or 'Track ' .. t.id
end
watch('track-list', 'native', function(v)
	p.tracks = v or {}
	local on = {}
	-- `film` is a picture that moves, not the cover of a song.
	p.has_audio, p.has_video, p.image, p.film = false, false, false, false
	for _, t in ipairs(p.tracks) do
		if t.type == 'audio' then p.has_audio = true end
		if t.type == 'video' and t.title ~= 'mpv-aura-osd' then p.has_video = true p.film = p.film or not t.albumart and not t.image end
		if t.selected and (t['main-selection'] or 0) == 0 then on[t.type] = t end
	end
	sub_track = on.sub
	weigh_subs()
	p.image = on.video and on.video.image and not on.video.albumart and not p.has_audio or false
	for kind, label in pairs({sub = 'Subtitles', audio = 'Audio'}) do
		local id = on[kind] and on[kind].id or 0
		if told(id, langs[kind]) then
			instead_of_osd()
			pill.say('message', kind, 1.8, kind == 'sub' and 'subtitles' or 'audio', label, track_name(on[kind]))
		end
		langs[kind] = id
	end
end)

-- Small things people change with keys.
for name, how in pairs({
	['sub-delay'] = {'subtitles', 'Subtitle delay', function(v) return string.format('%+d ms', v * 1000) end},
	['audio-delay'] = {'audio', 'Audio delay', function(v) return string.format('%+d ms', v * 1000) end},
	['sub-scale'] = {'subtitles', 'Subtitle size', function(v) return string.format('%d%%', v * 100 + 0.5) end},
	['panscan'] = {'video', 'Zoom to fill', function(v) return string.format('%d%%', v * 100 + 0.5) end},
}) do
	local was
	watch(name, 'number', function(v)
		if told(v, was) then instead_of_osd() pill.say('message', name, nil, how[1], how[2], how[3](v)) end
		was = v
	end)
end

mp.register_event('start-file', function() quiet = math.huge langs = {} end)
mp.register_event('file-loaded', function()
	p.loaded = true
	music.loaded()
	measure()
	quiet = mp.get_time() + 0.8
	local tries = 0
	local function greet()
		tries = tries + 1
		-- The window may not be there yet.
		if A.w <= 0 and tries < 20 then mp.add_timeout(0.2, greet) return end
		if opt.title_on_load and p.loaded and not bar.on then
			local many = p.playlist_count > 1 and string.format('%d / %d', p.playlist_pos + 1, p.playlist_count)
			pill.say('message', 'title', 2.6, p.has_audio and not p.dims.w and 'audio' or 'play', many or p.title or '', many and p.title or nil)
		end
	end
	mp.add_timeout(0.35, greet)
	set_clock()
	reveal()
	A.request()
end)
mp.register_event('end-file', function()
	p.loaded, p.duration = false, nil
	measure()
	reveal()
	tip.hide()
	A.request()
end)
mp.register_event('seek', function()
	if calm() and not bar.on and not timeline.drag and mp.get_time() > (messages.more or 0) then pill.say('seek', 'seek') end
	A.request()
end)
mp.register_event('playback-restart', function() A.request() end)
mp.observe_property('paused-for-cache', 'bool', function(_, v)
	A.buffering = v
	if v and p.loaded then pill.say('message', 'buffer', 4, 'loading', 'Buffering') elseif v == false then pill.hide() end
end)

mp.register_script_message('thumbfast-info', function(json)
	local t = utils.parse_json(json)
	if type(t) == 'table' then
		if not t.width or not t.height then t.disabled = true end
		A.thumb = t
	end
end)

mp.observe_property('eof-reached', 'bool', function(_, v)
	if v and opt.return_to_start and p.loaded and (p.playlist_pos or 0) + 1 >= p.playlist_count then A.act('close-file') end
end)

--[[ Commands ]]

mp.add_key_binding(nil, 'flash-title', function() pill.say('message', 'title', 2.6, 'play', p.title or '') end)
mp.register_script_message('say', function(text, icon) pill.say('message', 'say' .. text, 2, icon ~= '' and require('lib/icons')[icon or ''] and icon or nil, text) end)

local down
mp.add_key_binding(nil, 'click', function(e)
	if e.event == 'down' then down = {A.mouse.x, A.mouse.y}
	elseif e.event == 'up' and down then
		if not e.canceled and abs(down[1] - A.mouse.x) + abs(down[2] - A.mouse.y) < 6 * A.s then mp.commandv('cycle', 'pause') end
		down = nil
	elseif e.event == 'press' then mp.commandv('cycle', 'pause') end
end, {complex = true})

--[[ Start ]]

A.reveal = reveal
function A.menu_changed() start.keys() reveal() point() end
local osd_bar = mp.get_property('osd-bar')
local right
function A.apply()
	dress()
	pace()
	raised = nil
	start.look()
	around.apply()
	music.look()
	mouse.apply()
	if package.loaded['lib/torrent'] then package.loaded['lib/torrent'].changed() end
	if opt.return_to_start then mp.set_property('idle', 'yes') end
	measure(true)
	reveal()
	make_room()
	if not opt.full_frame_rate then calm_down() end
	pace()
	mp.set_property('osd-bar', opt.event_pill and 'no' or osd_bar)
	messages.apply()
	if right ~= opt.right_click_menu then
		right = opt.right_click_menu
		api.right_click(right)
	end
end
config.remember()
options.read_options(opt, 'aura', A.apply)
watch('profile-list', 'native', function(v)
	local names = {}
	A.has_profiles = false
	for _, x in ipairs(v or {}) do names[x.name] = true end
	for n in pairs(names) do if names[n .. '-no'] then A.has_profiles = true end end
end)
A.apply()
keep.start()
if opt.click_to_pause then mp.commandv('keybind', 'MBTN_LEFT', 'script-binding ' .. A.name .. '/click') end
A.request()
