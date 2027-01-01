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
local menu = require('ui/menu')
local M = {on = false}
local max, min, floor = math.max, math.min, math.floor
local show = motion.new(0)
local cards, tiles, spots = {}, {}, {}
local chosen -- an id, moved by the keys and the pointer
local pictures, hot = {}, {}
local FIRST_PICTURE = 50

local function heat(id)
	local m = hot[id]
	if not m then m = {glow = motion.new(0), press = motion.new(0)} hot[id] = m end
	return m
end

--[[ The background: bands of color. One picture across the window would lie on top of everything else. ]]

local ground, ground_for
local function colors_of_film(path)
	local f = io.open(path, 'rb')
	if not f then return nil end
	local s = f:read('*a')
	f:close()
	local W, H, n = history.W, history.H, 24
	local cols = {}
	for c = 1, n do
		local r, g, b, k = 0, 0, 0, 0
		for y = 12, H - 12, 9 do
			for x = floor((c - 1) * W / n) + 1, floor(c * W / n) - 1, 4 do
				local at = (y * W + x) * 4 + 1
				local bb, gg, rr = s:byte(at, at + 2)
				r, g, b, k = r + rr, g + gg, b + bb, k + 1
			end
		end
		cols[c] = {r / k / 255, g / k / 255, b / k / 255}
	end
	-- Neighbours melt into each other.
	for _ = 1, 4 do
		local t = {}
		for c = 1, n do local a, m, b = cols[max(1, c - 1)], cols[c], cols[min(n, c + 1)] t[c] = {(a[1] + m[1] + b[1]) / 3, (a[2] + m[2] + b[2]) / 3, (a[3] + m[3] + b[3]) / 3} end
		cols = t
	end
	return cols
end

local function paint_ground()
	local mode, first = A.opt.start_background, cards[1]
	local film = mode == 'film' and first and history.picture(first.key)
	local key = table.concat({A.w, A.h, mode, tostring(film), A.theme.accent, tostring(A.theme.dark)}, ' ')
	if ground_for == key then return ground end
	ground_for = key
	local parts = {}
	local function rect(x0, y0, x1, y1, color, alpha) parts[#parts + 1] = draw.plain(x0, y0, x1, y1, color, alpha) end
	local base = A.theme.solid
	if mode == 'plain' then rect(0, 0, A.w, A.h, theme.ass(base), 1)
	else
		local cols = film and colors_of_film(film)
		local accent = A.theme.accent_rgb
		local n = 160
		for i = 0, n - 1 do
			local u, c = (i + 0.5) / n
			if cols then
				local at = 1 + u * (#cols - 1)
				local a, b, f = cols[floor(at)], cols[min(#cols, floor(at) + 1)], at % 1
				c = {}
				for j = 1, 3 do c[j] = base[j] + ((a[j] + (b[j] - a[j]) * f) - base[j]) * (A.theme.dark and 0.62 or 0.4) end
			else
				-- A glow of the accent, left of the middle.
				local d = (u - 0.3) / 0.34
				local g = math.exp(-d * d) * (A.theme.dark and 0.3 or 0.22)
				c = {}
				for j = 1, 3 do c[j] = base[j] + (accent[j] - base[j]) * g end
			end
			rect(floor(i * A.w / n), 0, floor((i + 1) * A.w / n), A.h, theme.ass(c), 1)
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

local function collect()
	cards = {}
	if A.opt.history and A.opt.start_screen == 'full' then
		for _, e in ipairs(history.list()) do
			if #cards >= 8 then break end
			if not (e.done and not e.next) and history.there(e) then cards[#cards + 1] = e end
		end
	end
	tiles = {
		{id = 'open', icon = 'open', label = 'Open a file', run = function() A.menu('open-file') end},
		{id = 'folder', icon = 'folder', label = 'Open a folder', run = function() A.menu('open-folder') end},
		{id = 'link', icon = 'globe', label = 'Open a link', run = function() A.menu('open-link') end},
	}
	local copied = (menu.clipboard() or ''):match('^%s*([^\r\n]+)') or ''
	copied = copied:gsub('^"(.*)"$', '%1'):gsub('%s+$', '')
	if copied:find('^https?://') or #copied > 3 and #copied < 1000 and utils.file_info(copied) then
		tiles[#tiles + 1] = {id = 'paste', icon = 'paste', label = 'Play copied', run = function() A.run('loadfile', copied) end}
	end
	if A.opt.history and #history.list() > 0 then tiles[#tiles + 1] = {id = 'history', icon = 'history', label = 'History', run = function() A.menu('history') end} end
	if link.on then tiles[#tiles + 1] = {id = 'rich', icon = 'person', label = 'Rich presence', run = function() link.open() end} end
	tiles[#tiles + 1] = {id = 'settings', icon = 'settings', label = 'Settings', run = function() A.menu('settings') end}
	tiles[#tiles + 1] = {id = 'quit', icon = 'power', label = 'Quit', run = function() A.run('quit') end}
end
M.collect = function() if M.on then collect() A.request() end end

local function picture(n, file, x, y, w, h)
	local key = file and string.format('%s %d %d %d %d', file, x, y, w, h)
	if pictures[n] == key then return end
	pictures[n] = key
	if key then mp.command_native_async({'overlay-add', tostring(FIRST_PICTURE + n), string.format('%d', x), string.format('%d', y), file, '0', 'bgra', tostring(history.W), tostring(history.H), tostring(history.W * 4),
		string.format('%d', w), string.format('%d', h)}, function() end)
	else mp.command_native_async({'overlay-remove', tostring(FIRST_PICTURE + n)}, function() end) end
end
-- Pictures lie on top of all drawings, so one has to go where a menu is.
local function covered(x0, y0, x1, y1)
	local function meets(b) return b and x0 < b[3] and x1 > b[1] and y0 < b[4] and y1 > b[2] end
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
local function zone(id, m, x, y, w, h, extra)
	A.zone({id = 'start-' .. id, press = function() motion.go(m.press, 1, 'press') end, release = function(_, _, inside)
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
		if not M.on then for n in pairs(pictures) do picture(n) end end
		return
	end
	local s, t = A.s, A.theme
	draw.verbatim(paint_ground())
	-- Words under a menu would show through it.
	v = v * (1 - max(0, min(1, menu.amount())))
	if v <= 0.01 then spots = {} for n in pairs(pictures) do picture(n) end return end
	spots = {}
	local compact = A.opt.start_screen == 'compact'
	-- Tiles: as many as fit beside each other, always in one or two rows.
	local tw, th, gap = 116 * s, 88 * s, 10 * s
	local per = max(1, min(#tiles, floor((A.w - 40 * s + gap) / (tw + gap))))
	local rows = math.ceil(#tiles / per)
	local cw, ch, cgap = 248 * s, 139.5 * s, 16 * s
	local many = compact and 0 or min(#cards, 5, floor((A.w - 48 * s + cgap) / (cw + cgap)))
	local head = 40 * s
	local cards_h = many > 0 and head + ch + 58 * s + 26 * s or 0
	local title_h = many == 0 and not compact and 92 * s or 0
	local total = cards_h + title_h + rows * (th + gap) - gap
	local y = max(20 * s, (A.h - total) / 2)
	local function arrive(i) return min(1, max(0, v * 1.5 - i * 0.06)) end

	if title_h > 0 then
		draw.place(A.w / 2, y, 1, 0, (1 - v) * 14 * s, v)
		draw.text(A.w / 2, y + 20 * s, 5, 25 * s, 'Nothing playing', t.ink, 1, true)
		draw.text(A.w / 2, y + 50 * s, 5, 14 * s, 'Drop a file here, or open one', t.ink, t.dim)
		draw.home()
		y = y + title_h
	end
	if many > 0 then
		local w = many * (cw + cgap) - cgap
		local x = (A.w - w) / 2
		draw.place(A.w / 2, y, 1, 0, (1 - v) * 14 * s, v)
		draw.text(x + 2 * s, y + 12 * s, 4, 17 * s, 'Continue watching', t.ink, 1, true)
		draw.home()
		y = y + head
		for i = 1, many do
			local e = cards[i]
			local id = 'card' .. i
			local cx = x + (i - 1) * (cw + cgap)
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
		y = y + ch + 58 * s + 26 * s
	end
	for n in pairs(pictures) do if n > many then picture(n) end end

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
}
local bound = false
function M.keys()
	local want = M.on and not menu.on
	if want == bound then return end
	bound = want
	for k, fn in pairs(keys) do
		if want then mp.add_forced_key_binding(k, 'start-' .. k, fn, {repeatable = true}) else mp.remove_key_binding('start-' .. k) end
	end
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
		for n in pairs(pictures) do picture(n) end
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
