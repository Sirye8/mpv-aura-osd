-- The box for typing, the same everywhere. It works on `query` of a page; `caret` is how many bytes are before it.
local mp = require('mp')
local A = require('lib/app')
local motion = require('lib/motion')
local draw = require('lib/draw')
local lit = require('lib/lit')
local text = require('lib/text')
local M = {}
local max, min = math.max, math.min
local CHAR = '[%z\1-\127\194-\244][\128-\191]*'

local function state(p)
	local f = p.field
	if not f then
		f = {open = motion.new(p.typing and p.data.search == 'always' and 1 or 0), at = motion.new(0), shift = motion.new(0), lit = motion.new(1), empty = motion.new(p.query == '' and 1 or 0), full = motion.new(0), fresh = {}, gone = {}}
		p.field = f
	end
	p.caret = min(p.caret or #p.query, #p.query)
	return f
end

-- The caret is steady while something happens and breathes when nothing does.
local breath
local target
local function awake(p)
	target = p
	local f = state(p)
	motion.go(f.lit, 1, 'fade', 0.01)
	if breath then breath:kill() end
	breath = mp.add_periodic_timer(0.6, function()
		if target and target.typing and require('ui/menu').on then
			local l = state(target).lit
			motion.go(l, l.to > 0.5 and 0.12 or 1, 'slow', 0.02)
			A.request()
		else breath:kill() end
	end)
end
M.awake = awake

local function before(p) return p.query:sub(1, p.caret) end
-- What is seen of it. A password is only dots.
local function seen(p, s) return p.data.secret and (s:gsub(CHAR, '•')) or s end
local function last_char(s) return s:match(CHAR .. '$') or '' end
local function size() return 14 * A.s end

-- Cuts a piece out, and lets what was in sight fade away where it stood.
local function cut(p, from, to)
	local f = state(p)
	local s = p.query:sub(from + 1, to)
	if s == '' then return false end
	if #f.gone > 6 then f.gone = {} end
	local m = motion.new(1)
	motion.go(m, 0, 'fade', 0.02)
	f.gone[#f.gone + 1] = {s = seen(p, s), x = text.width(seen(p, p.query:sub(1, from)), size()), m = m}
	p.query = p.query:sub(1, from) .. p.query:sub(to + 1)
	p.caret, f.fresh = from, {}
	return true
end
local function drop_picked(p)
	if not p.picked then return false end
	p.picked = nil
	return cut(p, 0, #p.query)
end

function M.insert(p, s)
	local f = state(p)
	drop_picked(p)
	p.query = before(p) .. s .. p.query:sub(p.caret + 1)
	for i = #f.fresh, 1, -1 do
		local c = f.fresh[i]
		if c.m.x > 0.99 or c.at >= p.caret or #f.fresh > 12 then table.remove(f.fresh, i) end
	end
	if #s <= 4 then
		local m = motion.new(0)
		motion.go(m, 1, 'near', 0.01)
		f.fresh[#f.fresh + 1] = {at = p.caret, len = #s, m = m}
	end
	p.caret = p.caret + #s
	awake(p)
end

-- Returns whether there was something to take away.
function M.erase(p, forward, word)
	state(p)
	awake(p)
	if p.picked then return drop_picked(p) end
	if forward then
		local rest = p.query:sub(p.caret + 1)
		return cut(p, p.caret, p.caret + #(word and rest:match('^%s*%S*') or rest:match('^' .. CHAR) or ''))
	end
	local s = before(p)
	return cut(p, p.caret - #(word and s:match('%S*%s*$') or last_char(s)), p.caret)
end
function M.clear(p) state(p) awake(p) p.picked = nil return cut(p, 0, #p.query) end
function M.pick_all(p) if p.query ~= '' then state(p) p.picked = true awake(p) A.request() end end

function M.move(p, d, how)
	local f = state(p)
	local s, rest = before(p), p.query:sub(p.caret + 1)
	if how == 'edge' or p.picked then p.caret = d < 0 and 0 or #p.query
	elseif d < 0 then p.caret = p.caret - #(how == 'word' and s:match('%S*%s*$') or last_char(s))
	else p.caret = p.caret + #(how == 'word' and rest:match('^%s*%S*') or rest:match('^' .. CHAR) or '') end
	p.picked, f.fresh = nil, {}
	awake(p)
	A.request()
end

-- Puts the caret where someone clicks.
local function click(p, x)
	local f = state(p)
	local want, w, at = (x - f.left) / f.k + f.shift.x, 0, 0
	for c in p.query:gmatch(CHAR) do
		local cw = text.width(seen(p, c), size())
		if w + cw / 2 > want then break end
		w, at = w + cw, at + #c
	end
	local now = mp.get_time()
	if f.clicked and now - f.clicked < 0.35 then f.clicked = nil M.pick_all(p) return end
	f.clicked, p.caret, p.picked = now, at, nil
	awake(p)
	A.request()
end

-- How far open it is, for what makes room.
function M.opened(p)
	local f = state(p)
	local to = p.typing and 1 or 0
	if f.open.to ~= to then motion.go(f.open, to, to == 1 and 'near' or 'retreat', 0.003) if to == 1 then awake(p) end end
	return f.open.x
end

-- Between x0 and x1 around cy. It grows out of the icon at the right.
function M.draw(p, x0, x1, cy, live, wheel, changed)
	local f, s, t = state(p), A.s, A.theme
	local open = max(0, M.opened(p))
	if open <= 0.01 then return end
	local shown = min(1, open)
	local half = 15 * s
	local left = x1 - max(2 * half, (x1 - x0) * open)
	draw.box(left, cy - half, x1, cy + half, half, t.wash, t.track * 0.7 * shown)
	local a = max(0, min(1, (open - 0.35) / 0.5))
	draw.icon(p.data.field_icon or 'search', left + 15 * s, cy, 15 * s, t.ink, (t.dim + (0.8 - t.dim) * (1 - a)) * shown)
	local words = left + 29 * s
	local has = p.query ~= ''
	if f.full.to ~= (has and 1 or 0) then motion.go(f.full, has and 1 or 0, 'near', 0.01) end
	local room = x1 - 28 * s - words
	local z = size()
	local cx = text.width(seen(p, before(p)), z)
	if f.at.to ~= cx then motion.go(f.at, cx, 'rise', 0.05) end
	-- What is typed moves along under the edge, so the caret is always in sight.
	local all = text.width(seen(p, p.query), z)
	local shift = f.shift.to
	if cx - shift > room - 4 * s then shift = cx - room + 4 * s elseif cx - shift < 4 * s then shift = cx - 24 * s end
	shift = max(0, min(shift, max(0, all - room + 4 * s)))
	if shift ~= f.shift.to then motion.go(f.shift, shift, 'follow', 0.1) end
	f.left, f.k = draw.at(words, cy), draw.scale()

	if f.empty.to ~= (has and 0 or 1) then motion.go(f.empty, has and 0 or 1, 'fade', 0.01) end
	local hint = max(0, min(1, f.empty.x))
	if hint > 0.01 then draw.text(words + (3 + 8 * (1 - hint)) * s, cy, 4, z, text.fit(p.data.placeholder or 'Search', z, false, x1 - 14 * s - words), t.ink, t.faint * hint * a) end

	draw.clip(words - 3 * s, cy - half, words + room + 3 * s, cy + half)
	local x = words - f.shift.x
	-- As much above tall letters as below the line they stand on.
	local mid = cy - 0.25 * s
	if p.picked and has then draw.box(x - 0.5 * s, mid - 8.15 * s, x + all + 0.5 * s, mid + 8.15 * s, 2 * s, t.accent, 0.4 * a) end
	for i = #f.gone, 1, -1 do
		local g = f.gone[i]
		if g.m.x <= 0.03 then table.remove(f.gone, i)
		else draw.text(x + g.x, cy - 5 * s * (1 - g.m.x), 4, z, g.s, t.ink, max(0, g.m.x) * 0.6 * a) end
	end
	local at = 0
	for _, c in ipairs(f.fresh) do
		if c.m.x < 0.995 or c.m.to ~= c.m.x then
			if c.at > at then draw.text(x + text.width(seen(p, p.query:sub(1, at)), z), cy, 4, z, seen(p, p.query:sub(at + 1, c.at)), t.ink, a) end
			local k = max(0, c.m.x)
			draw.text(x + text.width(seen(p, p.query:sub(1, c.at)), z), cy + 5 * s * (1 - k), 4, z * (0.72 + 0.28 * k), seen(p, p.query:sub(c.at + 1, c.at + c.len)), t.ink, min(1, k) * a)
			at = c.at + c.len
		end
	end
	if at < #p.query then draw.text(x + text.width(seen(p, p.query:sub(1, at)), z), cy, 4, z, seen(p, p.query:sub(at + 1)), t.ink, a) end
	-- It leans thin while it travels.
	local way = min(1, math.abs(f.at.to - f.at.x) / (30 * s))
	local high = (7.5 - 2 * way) * s
	local thin = max(1, 1.1 * s)
	if not p.picked then draw.box(x + f.at.x, mid - high, x + f.at.x + thin, mid + high, thin / 2, t.accent, max(0, f.lit.x) * a) end
	draw.clip()

	local full = max(0, min(1, f.full.x))
	if full > 0.02 then
		local bx, glow = x1 - 15 * s, live and lit.of('field-clear') or 0
		if glow > 0 then draw.circle(bx, cy, (8 + 2 * glow) * s, t.wash, t.press * glow) end
		draw.icon('close', bx, cy, 13 * s * (0.5 + 0.5 * f.full.x), t.ink, (0.7 + 0.3 * glow) * full * a)
	end
	if live and p.typing then
		A.zone({id = 'field', press = function(px) click(p, px) end, release = function() end, wheel = wheel}, left, cy - half, x1, cy + half)
		if has then A.zone({id = 'field-clear', press = function() end, release = function(_, _, inside) if inside and M.clear(p) then changed(p) end end, wheel = wheel}, x1 - 28 * s, cy - half, x1, cy + half) end
	end
end

return M
