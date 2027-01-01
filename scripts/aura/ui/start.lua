-- What is there when nothing plays: what you were watching, and ways to open something.
local mp = require('mp')
local utils = require('mp.utils')
local A = require('lib/app')
local motion = require('lib/motion')
local draw = require('lib/draw')
local text = require('lib/text')
local files = require('lib/files')
local theme = require('lib/theme')
local history = require('lib/history')
local link = require('lib/link')
local others = require('lib/others')
local small = require('lib/picture')
local menu = require('ui/menu')
local glass = require('lib/glass')
local M = {on = false}
local max, min, floor = math.max, math.min, math.floor
local show = motion.new(0)
local aside, area = motion.new(0), nil -- 1 while another panel lies where things are
local cards, tiles, spots = {}, {}, {}
local chosen -- an id, moved by the keys and the pointer
local most, hot = 0, {}
local FIRST_PICTURE = 19 -- up to 34: thumbfast has 42, mpv-rich-presence 43 to 60, and mpv ends at 63

local function heat(id)
	local m = hot[id]
	if not m then m = {glow = motion.new(0), press = motion.new(0)} hot[id] = m end
	return m
end

--[[ The background. A picture across the window would lie on top of everything else, so the blurred picture of the
last film is painted with a few soft patches, and the gradient with bands. ]]

local ground, ground_for
local COLS, ROWS = 8, 5
local function colors_of_film(path)
	local f = io.open(path, 'rb')
	if not f then return nil end
	local s = f:read('*a')
	f:close()
	local W, H, out = history.W, history.H, {}
	for row = 1, ROWS do
		for col = 1, COLS do
			local r, g, b, k = 0, 0, 0, 0
			for y = floor((row - 1) * H / ROWS) + 3, floor(row * H / ROWS) - 3, 5 do
				for x = floor((col - 1) * W / COLS) + 3, floor(col * W / COLS) - 3, 5 do
					local at = (y * W + x) * 4 + 1
					local bb, gg, rr = s:byte(at, at + 2)
					r, g, b, k = r + rr, g + gg, b + bb, k + 1
				end
			end
			out[#out + 1] = {r / k / 255, g / k / 255, b / k / 255}
		end
	end
	return out
end

local function paint_ground()
	local mode, first = A.opt.start_background, cards[1]
	local film = mode == 'film' and first and history.picture(first.key)
	local key = table.concat({A.w, A.h, mode, tostring(film), first and first.at or 0, A.theme.accent, theme.ass(A.theme.solid)}, ' ')
	if ground_for == key then return ground end
	ground_for = key
	local parts = {}
	local function rect(x0, y0, x1, y1, color, alpha) parts[#parts + 1] = draw.plain(x0, y0, x1, y1, color, alpha) end
	local base = A.theme.solid
	local function toward(c, much)
		local t = {}
		for j = 1, 3 do t[j] = base[j] + (c[j] - base[j]) * much end
		return t
	end
	-- It fades to the ground of the theme, where the buttons are.
	local function seen(v) return A.theme.seen * (1 - 0.8 * v * v) end
	local cols = film and colors_of_film(film)
	if mode == 'plain' then rect(0, 0, A.w, A.h, theme.ass(base), 1)
	elseif cols then
		-- Patches all of one size, so that the blurred shape is only made once. They are small enough for the blur to
		-- hide them, and get the colors between those of the picture.
		local nx, ny = math.ceil(A.w / 110), math.ceil(A.h / 110)
		local w, h = math.ceil(A.w / nx), math.ceil(A.h / ny)
		local function color(u, v)
			local x, y = max(0, min(COLS - 1, u * COLS - 0.5)), max(0, min(ROWS - 1, v * ROWS - 0.5))
			local c, r = min(COLS - 2, floor(x)), min(ROWS - 2, floor(y))
			local fx, fy = x - c, y - r
			fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
			local a, b, d, e, out = cols[r * COLS + c + 1], cols[r * COLS + c + 2], cols[(r + 1) * COLS + c + 1], cols[(r + 1) * COLS + c + 2], {}
			for j = 1, 3 do out[j] = (a[j] * (1 - fx) + b[j] * fx) * (1 - fy) + (d[j] * (1 - fx) + e[j] * fx) * fy end
			return theme.ass(toward(out, seen(v)))
		end
		rect(0, 0, A.w, A.h, color(0.5, 0.6), 1)
		for row = -1, ny do
			for col = -1, nx do
				local x, y = (col + 0.5) * w, (row + 0.5) * h
				parts[#parts + 1] = draw.patch(x - w, y - h, x + w, y + h, 48, color(max(0, min(1, x / A.w)), max(0, min(1, y / A.h))))
			end
		end
	else
		local accent, n = A.theme.accent_rgb, 160
		for i = 0, n - 1 do
			-- A glow of the accent, left of the middle.
			local d = ((i + 0.5) / n - 0.3) / 0.34
			rect(floor(i * A.w / n), 0, floor((i + 1) * A.w / n), A.h, theme.ass(toward(accent, math.exp(-d * d) * A.theme.gleam)), 1)
		end
		local m, shade = 48, theme.ass(base)
		for i = 0, m - 1 do
			local v = (i + 0.5) / m
			rect(0, floor(i * A.h / m), A.w, floor((i + 1) * A.h / m), shade, 0.15 + 0.8 * v * v)
		end
	end
	ground = table.concat(parts, '\n')
	return ground
end

--[[ What is on it ]]

local function copied()
	local s = (menu.clipboard() or ''):match('^%s*([^\r\n]+)') or ''
	s = s:gsub('^"(.*)"$', '%1'):gsub('%s+$', '')
	if s:find('^https?://') or s:find('^magnet:%?') or #s > 3 and #s < 1000 and utils.file_info(s) then return s end
end
-- Each gives a button, or nothing while there is no use for it.
local function open(name) return function() A.menu(name) end end
local makers = {
	open = function() return {icon = 'open', label = 'Open a file', run = open('open-file')} end,
	folder = function() return {icon = 'folder', label = 'Open a folder', run = open('open-folder')} end,
	link = function() return {icon = 'globe', label = 'Open a link', run = open('open-link')} end,
	paste = function() local s = copied() return s and {icon = 'paste', label = 'Play copied', run = function() A.act('paste-to-open') end} end,
	playlists = function() return {icon = 'playlist', label = 'Playlists', run = open('playlists')} end,
	history = function() return A.opt.history and #history.list() > 0 and {icon = 'history', label = 'History', run = open('history')} end,
	profiles = function() return A.has_profiles and {icon = 'profiles', label = 'Profiles', run = open('profiles')} end,
	keys = function() return {icon = 'keyboard', label = 'Keys', run = open('keybinds')} end,
	rich = function() return link.on and {icon = 'person', label = 'Rich presence', run = function() link.open() end} end,
	settings = function() return {icon = 'settings', label = 'Settings', run = open('settings')} end,
	quit = function() return {icon = 'power', label = 'Quit', run = function() A.run('quit') end} end,
}
M.buttons = {{'open', 'Open a file', 'open'}, {'folder', 'Open a folder', 'folder'}, {'link', 'Open a link', 'globe'}, {'paste', 'Play what was copied', 'paste'}, {'playlists', 'Playlists', 'playlist'},
	{'history', 'History', 'history'}, {'profiles', 'Profiles', 'profiles'}, {'keys', 'Keys and commands', 'keyboard'}, {'rich', 'Rich presence', 'person'}, {'settings', 'Settings', 'settings'}, {'quit', 'Quit', 'power'}}

local pins = {}
local function collect()
	cards, tiles, pins = {}, {}, {}
	local full = A.opt.start_screen == 'full'
	if A.opt.history and full then
		for _, e in ipairs(history.list()) do
			if #cards >= A.opt.start_recent then break end
			if not (e.done and not e.next) and history.there(e) then cards[#cards + 1] = e end
		end
	end
	for name in A.opt.start_buttons:gmatch('[^,%s]+') do
		local b = makers[name] and makers[name]()
		if b then b.id = name tiles[#tiles + 1] = b end
	end
	if full and A.opt.start_pinned then
		for i, dir in ipairs(files.pinned()) do pins[i] = {id = 'pin' .. i, dir = dir, label = files.name(dir), run = function() A.menu_at('open-folder', dir) end} end
	end
end
M.collect = function() if M.on then collect() A.request() end end

local function picture(n, file, x, y, w, h)
	most = max(most, n)
	small.show(FIRST_PICTURE + n, file, x, y, w, h)
end
-- Pictures lie on top of all drawings, so one has to go where a menu is.
local function covered(x0, y0, x1, y1)
	local function meets(b) return b and x0 < b[3] and x1 > b[1] and y0 < b[4] and y1 > b[2] end
	if menu.visible() and meets(menu.box) then return true end
	for _, b in ipairs(others.boxes) do if meets(b) then return true end end
	return false
end

local function activate(id) for _, c in ipairs(spots) do if c.id == id then c.run() return end end end
local function spot(id, x, y, w, h, run)
	spots[#spots + 1] = {id = id, x = x + w / 2, y = y + h / 2, run = run}
	local m = heat(id)
	local on = chosen == id and not menu.on
	if m.glow.to ~= (on and 1 or 0) then motion.go(m.glow, on and 1 or 0, 'fade') end
	return m
end
-- What a right click or the menu key offers for what is chosen.
local function more(id, x, y)
	local data
	local n = tonumber(id:match('^card(%d+)$'))
	local e = n and cards[n]
	local pin = tonumber(id:match('^pin(%d+)$'))
	if e then
		local url = files.is_url(e.key)
		local items = {{title = e.done and e.next and 'Play the next one' or 'Go on', icon = 'play', run = function() history.play(e) end},
			{title = e.done and 'Play it again' or 'Start over', icon = 'reset', run = function() history.play(e, 'again') end, separator = true}}
		if url and files.is_torrent(e.key) then items[#items].separator = true
		elseif url then items[#items + 1] = {title = 'Open its page', icon = 'open_new', run = function() files.browse(e.key) end}
		else
			items[#items + 1] = {title = 'Show in its folder', icon = 'folder', run = function() files.show(e.key) end}
			items[#items + 1] = {title = 'Browse its folder here', icon = 'open', run = function() A.menu_at('open-folder', (files.split(e.key))) end}
		end
		items[#items + 1] = {title = url and 'Copy the link' or 'Copy the path', icon = 'copy', separator = true, run = function() mp.set_property('clipboard/text', e.key) end}
		items[#items + 1] = {title = 'Remove from the list', icon = 'remove', run = function() history.remove(e.key) M.collect() end}
		data = {title = e.title, width = 240, items = items}
	elseif pin and pins[pin] then
		local dir = pins[pin].dir
		data = {title = pins[pin].label, width = 230, items = {
			{title = 'Play all of it', icon = 'play', run = function() A.run('loadfile', dir) end},
			{title = 'Show it', icon = 'open_new', run = function() files.show(dir) end},
			{title = 'Unpin', icon = 'unpin', run = function() files.pin(dir, false) end},
		}}
	else return end
	data.search = false
	menu.pointing = A.mouse.hover
	menu.open(data, {kind = 'pointer', x = x, y = y})
end
local function zone(id, m, x, y, w, h, extra)
	A.zone({id = 'start-' .. id, right = (id:find('^card') or id:find('^pin')) and function(px, py) more(id, px, py) end or nil, press = function() motion.go(m.press, 1, 'press') end, release = function(_, _, inside)
		motion.go(m.press, 0, 'bounce')
		if inside then activate(id) end
	end, start = id}, x, y, x + w, y + h)
	if extra then extra() end
end

function M.point()
	local z = A.over
	if z and z.start and chosen ~= z.start then chosen = z.start end
end

function M.draw()
	local v = show.x
	if v <= 0.004 then
		glass.over_words = false
		if not M.on then for n = 1, most do picture(n) end end
		return
	end
	local s, t = A.s, A.theme
	draw.verbatim(paint_ground())
	-- Words under a menu would show through it.
	-- One beside what it is for leaves the rest where it is, and is solid instead.
	glass.over_words = menu.visible() and menu.at == 'pointer'
	if not glass.over_words then v = v * (1 - max(0, min(1, menu.amount()))) end
	-- The same for a panel of mpv-rich-presence that lies on it.
	local under = false
	for _, b in ipairs(others.boxes) do under = under or area and b[1] < area[3] and b[3] > area[1] and b[2] < area[4] and b[4] > area[2] end
	if aside.to ~= (under and 1 or 0) then motion.go(aside, under and 1 or 0, 'fade', 0.004) end
	v = v * (1 - max(0, min(1, aside.x)))
	if v <= 0.01 then spots = {} for n = 1, most do picture(n) end return end
	spots = {}
	local compact = A.opt.start_screen == 'compact'
	-- Tiles: as many as fit beside each other, always in one or two rows.
	local tw, th, gap = 116 * s, 88 * s, 10 * s
	local per = max(1, min(#tiles, floor((A.w - 40 * s + gap) / (tw + gap))))
	local rows = math.ceil(#tiles / per)
	local cw, ch, cgap = 248 * s, 139.5 * s, 16 * s
	local head, tall = 40 * s, ch + 58 * s + 14 * s
	-- Recent films: as many beside each other as fit, and as many rows as leave room for the rest.
	local across = max(1, min(5, #cards, floor((A.w - 48 * s + cgap) / (cw + cgap))))
	local pin_h = #pins > 0 and 34 * s + 18 * s or 0
	local room = A.h - 40 * s - head - 12 * s - pin_h - rows * (th + gap)
	local lines = #cards > 0 and max(1, min(math.ceil(#cards / across), floor(room / tall))) or 0
	local many = min(#cards, across * lines)
	local cards_h = many > 0 and head + lines * tall + 12 * s or 0
	local title_h = many == 0 and not compact and 92 * s or 0
	local total = cards_h + title_h + rows * (th + gap) - gap + pin_h
	local y = max(20 * s, (A.h - total) / 2)
	local all = many + #tiles + #pins
	local wide = max(per * (tw + gap) - gap, across * (cw + cgap) - cgap) / 2
	area = {A.w / 2 - wide, y, A.w / 2 + wide, y + total}
	local function arrive(i) return min(1, max(0, v * 1.7 - 0.7 * i / all)) end

	if title_h > 0 then
		draw.place(A.w / 2, y, 1, 0, (1 - v) * 14 * s, v)
		draw.text(A.w / 2, y + 20 * s, 5, 25 * s, 'Nothing playing', t.ink, 1, true)
		draw.text(A.w / 2, y + 50 * s, 5, 14 * s, 'Drop a file here, or open one', t.ink, t.dim)
		draw.home()
		y = y + title_h
	end
	if many > 0 then
		local w = across * (cw + cgap) - cgap
		local x = (A.w - w) / 2
		draw.place(A.w / 2, y, 1, 0, (1 - v) * 14 * s, v)
		draw.text(x + 2 * s, y + 12 * s, 4, 17 * s, 'Continue watching', t.ink, 1, true)
		if A.opt.start_search and w > 330 * s then
			local lit = heat('find')
			local on = chosen == 'find' and not menu.on and 1 or 0
			if lit.glow.to ~= on then motion.go(lit.glow, on, 'fade') end
			draw.box(x + w - 132 * s, y - 3 * s, x + w, y + 27 * s, 15 * s, t.wash, 0.07 + t.glow * lit.glow.x)
			draw.icon('search', x + w - 115 * s, y + 12 * s, 15 * s, t.ink, 0.9)
			draw.text(x + w - 101 * s, y + 12 * s, 4, 12.5 * s, 'Type to search', t.ink, t.dim)
			spots[1] = {id = 'find', x = x + w - 66 * s, y = y + 12 * s, run = open('history')}
			zone('find', lit, x + w - 132 * s, y - 3 * s, 132 * s, 30 * s)
		end
		draw.home()
		y = y + head
		for i = 1, many do
			local e = cards[i]
			local id = 'card' .. i
			local line = floor((i - 1) / across)
			local y = y + line * tall
			-- The last row stands in the middle when it is shorter.
			local here = line == lines - 1 and many - line * across or across
			local cx = (A.w - here * (cw + cgap) + cgap) / 2 + (i - 1) % across * (cw + cgap)
			local m = spot(id, cx, y, cw, ch + 50 * s, function() history.play(e) end)
			local a = arrive(i)
			local k = (0.94 + 0.06 * min(1, a)) * (1 + 0.022 * m.glow.x - 0.03 * max(0, m.press.x))
			draw.place(cx + cw / 2, y + ch / 2, k, 0, (1 - a) * 22 * s, a)
			local file = history.picture(e.key)
			local x0, y0 = draw.at(cx, y)
			local x1, y1 = draw.at(cx + cw, y + ch)
			draw.box(cx - 2.5 * s, y - 2.5 * s, cx + cw + 2.5 * s, y + ch + 2.5 * s, 13.5 * s, t.accent, m.glow.x)
			draw.box(cx, y, cx + cw, y + ch, 11 * s, t.surface, 1)
			if not file then draw.icon(e.kind == 'audio' and 'music' or 'video', cx + cw / 2, y + ch / 2, 40 * s, t.ink, t.faint) end
			picture(i, file and a > 0.5 and not covered(x0, y0, x1, y1) and file or nil, floor(x0 + 0.5), floor(y0 + 0.5), floor(x1 - x0 + 0.5), floor(y1 - y0 + 0.5))
			if e.pos and e.duration then
				local by = y + ch + 9 * s
				draw.box(cx + 2 * s, by, cx + cw - 2 * s, by + 3.5 * s, 1.75 * s, t.wash, t.track)
				draw.box(cx + 2 * s, by, cx + 2 * s + max(4 * s, (cw - 4 * s) * e.pos / e.duration), by + 3.5 * s, 1.75 * s, t.accent, 1)
			end
			local hint = history.hint(e)
			draw.text(cx + 2 * s, y + ch + 27 * s, 4, 14 * s, text.fit(e.title, 14 * s, true, cw - 4 * s), t.ink, 1, true)
			draw.text(cx + 2 * s, y + ch + 46 * s, 4, 12.5 * s, hint, t.ink, t.dim)
			zone(id, m, cx, y, cw, ch + 56 * s)
			draw.home()
		end
		y = y + lines * tall + 12 * s
	end
	for n = many + 1, most do picture(n) end

	for i, b in ipairs(tiles) do
		local row, col = floor((i - 1) / per), (i - 1) % per
		local in_row = row == rows - 1 and #tiles - row * per or per
		local x = (A.w - (in_row * (tw + gap) - gap)) / 2 + col * (tw + gap)
		local ty = y + row * (th + gap)
		local m = spot(b.id, x, ty, tw, th, b.run)
		local a = arrive(many + i)
		draw.place(x + tw / 2, ty + th / 2, (0.9 + 0.1 * a) * (1 + 0.02 * m.glow.x - 0.05 * max(0, m.press.x)), 0, (1 - a) * 18 * s, a)
		draw.box(x, ty, x + tw, ty + th, 16 * s, t.wash, 0.07 + t.glow * m.glow.x)
		draw.icon(b.icon, x + tw / 2, ty + 34 * s, 24 * s, chosen == b.id and not menu.on and t.accent or t.ink, 1)
		draw.text(x + tw / 2, ty + 65 * s, 5, 13 * s, text.fit(b.label, 13 * s, false, tw - 10 * s), t.ink, 1)
		zone(b.id, m, x, ty, tw, th)
		draw.home()
	end
	if #pins == 0 then return end
	y = y + rows * (th + gap) - gap + 18 * s
	-- Folders, as many as fit in one line.
	local wide, n = {}, 0
	local w = -8 * s
	for i, b in ipairs(pins) do
		wide[i] = min(200 * s, text.width(b.label, 13 * s) + 50 * s)
		if w + wide[i] + 8 * s > A.w - 48 * s then break end
		w, n = w + wide[i] + 8 * s, i
	end
	local x = (A.w - w) / 2
	for i = 1, n do
		local b, bw = pins[i], wide[i]
		local m = spot(b.id, x, y, bw, 34 * s, b.run)
		local a = arrive(many + #tiles + i)
		draw.place(x + bw / 2, y + 17 * s, (0.9 + 0.1 * a) * (1 + 0.02 * m.glow.x - 0.05 * max(0, m.press.x)), 0, (1 - a) * 18 * s, a)
		draw.box(x, y, x + bw, y + 34 * s, 17 * s, t.wash, 0.07 + t.glow * m.glow.x)
		draw.icon('pin', x + 19 * s, y + 17 * s, 15 * s, t.ink, 0.9)
		draw.text(x + 34 * s, y + 17 * s, 4, 13 * s, text.fit(b.label, 13 * s, false, bw - 48 * s), t.ink, 1)
		zone(b.id, m, x, y, bw, 34 * s)
		draw.home()
		x = x + bw + 8 * s
	end
end
function M.visible() return show.x > 0.004 end

--[[ Keys. They are only ours while this is on screen and no menu is. ]]

local function step(dx, dy)
	local at
	for _, c in ipairs(spots) do if c.id == chosen then at = c end end
	if not at then chosen = spots[1] and spots[1].id A.request() return end
	local best, far
	for _, c in ipairs(spots) do
		local ax, ay = (c.x - at.x) * dx + (c.y - at.y) * dy, math.abs((c.x - at.x) * dy) + math.abs((c.y - at.y) * dx)
		if ax > 1 and (dx ~= 0 and ay < 40 * A.s or dy ~= 0) and (not best or ax + ay * 0.5 < far) then best, far = c, ax + ay * 0.5 end
	end
	if best then chosen = best.id A.request() end
end
local keys = {
	LEFT = function() step(-1, 0) end, RIGHT = function() step(1, 0) end, UP = function() step(0, -1) end, DOWN = function() step(0, 1) end,
	ENTER = function() if chosen then activate(chosen) end end, KP_ENTER = function() if chosen then activate(chosen) end end, SPACE = function() if chosen then activate(chosen) end end,
	DEL = function()
		local i = tonumber((chosen or ''):match('^card(%d+)$'))
		if i and cards[i] then history.remove(cards[i].key) collect() A.request() end
	end,
	['ctrl+v'] = function() A.act('paste-to-open') end,
	MENU = function() for _, c in ipairs(spots) do if c.id == chosen then more(c.id, c.x, c.y) end end end,
}
keys['shift+F10'] = keys.MENU
-- Letters look through what was watched. A key that does something without a film as well keeps doing that.
local useful = {'^quit', '^script', 'fullscreen', 'ontop', '^set ', 'border', 'window', 'show%-text', 'loadfile', 'volume', 'mute', 'profile'}
local function typed(e)
	if not e.key_text or e.event ~= 'press' and e.event ~= 'down' then return end
	if e.key_text ~= '/' then
		local cmd = require('lib/mouse').theirs(e.key_text)
		for _, p in ipairs(useful) do if cmd:find(p) then mp.command(cmd) return end end
	end
	if e.key_text:find('^[%s%c]') then return end
	A.menu_at('history', e.key_text ~= '/' and e.key_text or nil)
end
local bound = false
function M.keys()
	local want = M.on and not menu.on
	if want == bound then return end
	bound = want
	for k, fn in pairs(keys) do
		if want then mp.add_forced_key_binding(k, 'start-' .. k, fn, {repeatable = true}) else mp.remove_key_binding('start-' .. k) end
	end
	if want and A.opt.start_search and A.opt.history and #history.list() > 0 then mp.add_forced_key_binding('any_unicode', 'start-text', typed, {complex = true}) else mp.remove_key_binding('start-text') end
end

local function set(on)
	if on == M.on then return end
	M.on = on
	if on then
		collect()
		chosen = (#cards > 0 and A.opt.start_screen == 'full') and 'card1' or 'open'
		motion.put(show, 0)
		motion.go(show, 1, 'panel', 0.002)
	else
		-- The film is already there.
		motion.put(show, 0)
		for n = 1, most do picture(n) end
	end
	M.keys()
	A.request()
end
local idle = false
local wait = mp.add_timeout(0.12, function() set(idle and A.opt.start_screen ~= 'off') end)
wait:kill()
function M.look()
	wait:kill()
	if idle and A.opt.start_screen ~= 'off' then
		if M.on then collect() else wait:resume() end
	else set(false) end
end
-- mpv is idle for a moment before the first file as well.
mp.observe_property('idle-active', 'bool', function(_, v) idle = v == true M.look() end)
mp.observe_property('focused', 'bool', function(_, v) if v and M.on then collect() A.request() end end)
link.listen(function() if M.on then collect() end end)

return M
