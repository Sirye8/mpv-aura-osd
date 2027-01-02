-- One panel for every menu. It grows out of what was clicked, and pages slide within it.
--
-- A menu is a table: title, items, type, search ('always', true, false), watch (properties that change it),
-- build (makes the items again), deep (more items, only for a search), on_search, on_paste, on_close, foot, empty.
-- An item: title, hint, icon, active, muted, run(event), items or open() for a page of its own, actions, help,
-- heading, or kind = 'toggle' | 'slider' | 'choice' | 'color' with get and set.
local mp = require('mp')
local A = require('lib/app')
local motion = require('lib/motion')
local field = require('ui/field')
local draw = require('lib/draw')
local lit = require('lib/lit')
local glass = require('lib/glass')
local text = require('lib/text')
local icons = require('lib/icons')
local others = require('lib/others')
local link = require('lib/link')
local props = require('lib/props')
local bar = require('ui/bar')
local M = {on = false}
local max, min, floor, abs = math.max, math.min, math.floor, math.abs

local show, W, H, slide, press = motion.new(0), motion.new(0), motion.new(0), motion.new(0), motion.new(0)
local side = motion.new(0) -- where it stands when it came from a button
local aside = motion.new(0) -- how far it steps aside for a panel of another script
local stack, leaving, way = {}, nil, 1
local from = {kind = 'pill'}
local bound = {}
local bind, unbind, layout

local function page() return stack[#stack] end
M.page = page

function M.is_open(kind)
	if not M.on then return false end
	return not kind or stack[1].data.type == kind
end

--[[ Pages ]]

local function can(item) return item and not item.heading and item.selectable ~= false end

local function icon_of(name) return name and icons[name] and name or nil end

local function row_height(item) return (item.heading and 30 or 36) * A.s end

-- How well an item fits what was typed. Every word has to be there; letters in order will do if nothing else is.
local function score(item, words, query)
	local hay = ((item.title or '') .. ' ' .. (item.hint or '')):lower()
	local total = 0
	for _, w in ipairs(words) do
		local at = hay:find(w, 1, true)
		if not at then total = nil break end
		total = total + (at == 1 and 30 or hay:sub(at - 1, at - 1):find('[%s%p]') and 20 or 10) - min(9, at / 12)
	end
	if total then return total - #hay / 200 end
	local pos, gaps = 0, 0
	for c in query:gsub('%s', ''):gmatch('.') do
		local at = hay:find(c, pos + 1, true)
		if not at then return nil end
		gaps, pos = gaps + at - pos - 1, at
	end
	return gaps < #query * 3 and -gaps or nil
end

local function filter(p)
	local all = p.all
	if p.query == '' or p.data.on_search then p.items = all return end
	-- A page can have more to find than it shows.
	if p.data.deep then p.deep = p.deep or p.data.deep() all = p.deep end
	local q, words, found = p.query:lower(), {}, {}
	for w in q:gmatch('%S+') do words[#words + 1] = w end
	for i, item in ipairs(all) do
		local n = not item.heading and score(item, words, q)
		if n then found[#found + 1] = {n, i, item} end
	end
	table.sort(found, function(a, b) if a[1] ~= b[1] then return a[1] > b[1] end return a[2] < b[2] end)
	p.items = {}
	for i, f in ipairs(found) do p.items[i] = f[3] end
end

local function searchable(p)
	local s = p.data.search
	if s == nil then return #p.all > 8 or p.data.on_search ~= nil end
	return s ~= false
end

local function measure(p)
	local s, size, small = A.s, 14 * A.s, 12.5 * A.s
	p.icons, p.foot, p.values = false, p.data.foot ~= nil, 48 * s
	local w = 0
	for i, item in ipairs(p.all) do
		if icon_of(item.icon) then p.icons = true end
		if item.help then p.foot = true w = max(w, min(430 * s, text.width(item.help, 12 * s) - 8 * s)) end
		if i <= 300 then
			local n = text.width(item.title or '', size, item.active)
			if item.kind == 'slider' and item.show then
				for _, v in ipairs({item.min, item.max}) do p.values = max(p.values, text.width(item.show(v), small, true) + 16 * s) end
			end
			if item.kind then n = n + (item.kind == 'color' and 270 or 152) * s + (item.kind == 'color' and 0 or p.values)
			else
				if item.hint then n = n + min(text.width(item.hint, small), 220 * s) + 24 * s end
				if item.items or item.open or item.active ~= nil then n = n + 28 * s end
				if item.actions or p.data.item_actions then n = n + 40 * s end
			end
			if n > w then w = n end
		end
	end
	if p.data.foot then w = max(w, min(430 * s, text.width(p.data.foot .. (p.data.foot_side or ''), 12 * s) - 8 * s)) end
	if #p.all == 0 then w = max(w, text.width(p.data.empty or '', 13.5 * s)) end
	local head = text.width(p.data.title or '', 15 * s, true) + 110 * s
	p.w = min(A.w - 28 * s, max((p.data.width or 250) * s, min(560 * s, max(head, w + 44 * s + (p.icons and 30 * s or 0)))))
	p.head = (p.data.title or #stack > 1 or searchable(p)) and 46 * s or 0
	p.below = p.foot and 32 * s or 0
end

local function place_rows(p)
	local y = 0
	p.tops = {}
	for i, item in ipairs(p.items) do
		p.tops[i] = y
		y = y + row_height(item) + (item.separator and 9 * A.s or 0)
	end
	p.long = y
	if #p.items == 0 then p.long = 44 * A.s end
end

-- The room there is, which depends on where the menu came from.
local function room()
	local s = A.s
	local low = (bar.on or from.kind == 'button') and bar.top - 10 * s or A.h - 14 * s
	if from.kind == 'pointer' then low = A.h - 14 * s end
	return max(120 * s, low - 14 * s), low
end

function layout(now)
	local p = page()
	if not p then return end
	-- Another size takes all of it along, and what moves keeps moving.
	if p.for_s and p.for_s ~= A.s then
		local k = A.s / p.for_s
		for _, m in ipairs({W, H, p.scroll, p.mark}) do m.x, m.to, m.v = m.x * k, m.to * k, m.v * k end
	end
	measure(p)
	place_rows(p)
	local pad = 6 * A.s
	p.h = min(room(), p.head + p.long + p.below + 2 * pad + (p.head > 0 and 0 or 0))
	p.view = p.h - p.head - p.below - 2 * pad
	local most = max(0, p.long - p.view)
	if p.scroll.to > most then motion.go(p.scroll, most, 'follow', 0.3) end
	if now or show.x < 0.02 then motion.put(W, p.w) motion.put(H, p.h) else
		motion.go(W, p.w, 'panel', 0.2)
		motion.go(H, p.h, 'panel', 0.2)
	end
	p.for_w, p.for_h, p.for_s, p.for_top = A.w, A.h, A.s, bar.top
end

local function look_at(p, i, still)
	local top = p.tops[i]
	if not top then return end
	local h = row_height(p.items[i])
	local to = p.scroll.to
	-- Headings above the first row belong to it.
	if i <= 2 then top = 0 h = h + (p.tops[i] or 0) end
	if top < to then to = top elseif top + h > to + p.view then to = top + h - p.view end
	to = max(0, min(max(0, p.long - p.view), to))
	if still then motion.put(p.scroll, to) else motion.go(p.scroll, to, 'follow', 0.3) end
end

local function choose(p, i, still)
	if not p.items[i] then p.sel = nil return end
	if p.sel ~= i then p.action = nil end
	local first = not p.sel
	p.sel = i
	if still or first then motion.put(p.mark, p.tops[i]) else motion.go(p.mark, p.tops[i], 'follow', 0.2) end
	motion.go(p.lit, 1, 'fade')
end

local function first_of(p)
	for i, item in ipairs(p.items) do if item.active == true and can(item) and not item.kind then return i end end
	for i, item in ipairs(p.items) do if can(item) then return i end end
end

local function watch(p)
	if not p.data.watch then return end
	local quiet = 0
	p.seen = function()
		-- Every property reports once at the start.
		quiet = quiet + 1
		if quiet > #p.data.watch then M.refresh(p) end
	end
	for _, name in ipairs(p.data.watch) do mp.observe_property(name, 'native', p.seen) end
end
local function drop(p) if p and p.seen then mp.unobserve_property(p.seen) p.seen = nil end end

local function new_page(data)
	local items = data.items or (data.build and data.build()) or {}
	local p = {data = data, all = items, items = items, query = data.query or '', asked = data.on_enter and data.query, typing = data.search == 'always' or (data.query or '') ~= '',
		scroll = motion.new(0), mark = motion.new(0), lit = motion.new(0), knobs = {}}
	filter(p)
	watch(p)
	return p
end

local function settle(p, by_pointer)
	layout()
	local want = p.data.selected_index
	if not (want and can(p.items[want])) then want = first_of(p) end
	if want then
		look_at(p, want, true)
		-- Nothing is picked for someone who is about to point at it.
		if not by_pointer or p.typing then choose(p, want, true) end
	end
end

-- The items of a page were made again: keep to the same one.
function M.refresh(p)
	p = p or page()
	if not p then return end
	local was = p.sel and p.items[p.sel]
	local at = p.sel
	if p.data.build then p.all = p.data.build() or {} end
	filter(p)
	if p == page() then layout() else measure(p) place_rows(p) end
	p.sel = nil
	if was then
		for i, item in ipairs(p.items) do
			if can(item) and item.title == was.title and (item.value == was.value or type(item.value) == 'table') then at = i break end
		end
		at = max(1, min(#p.items, at))
		if can(p.items[at]) then p.sel = at motion.go(p.mark, p.tops[at], 'follow', 0.2) end
	elseif p.typing and p == page() then settle(p) end
	A.request()
end

-- Whether a page with this data is open, in front or behind others.
function M.holds(data)
	if not M.on then return nil end
	for _, p in ipairs(stack) do if p.data == data then return p end end
end

-- Other items for a page that waited for them.
function M.fill(data, items, more)
	local p = M.holds(data)
	if not p then return end
	p.all = items
	filter(p)
	if p ~= page() then measure(p) place_rows(p) return end
	if more then layout() else
		p.sel = nil
		motion.put(p.scroll, 0)
		settle(p)
	end
	A.request()
end

function M.set_items(items, title)
	local p = page()
	if not p then return end
	p.all = items
	if title then p.data.title = title end
	p.sel = nil
	motion.put(p.scroll, 0)
	filter(p)
	settle(p)
	A.request()
end

local function ime(on) mp.set_property_bool('input-ime', on) end

function M.select(i, id)
	local p = page()
	if not i or (id and id ~= '' and p.data.id ~= id) or not can(p.items[i]) then return end
	choose(p, i)
	look_at(p, i)
	A.request()
end

-- The same menu with something else in it. Whoever is further in stays there if that page still exists.
function M.update(data, open)
	for n, p in ipairs(stack) do
		p.data.items, p.data.on_close = nil, nil
		for k, v in pairs(data) do p.data[k] = v end
		p.all = data.items
		local after = stack[n + 1]
		if after then
			local found
			for _, item in ipairs(data.items) do
				if item.open and (item.id and item.id == after.data.id or not item.id and item.title == after.data.title) then found = item end
			end
			if not found then while #stack > n do table.remove(stack) end M.refresh() break end
			data = open(found)
		else M.refresh(p) end
	end
end

local function typing(p, on)
	if p.typing == on then return end
	p.typing = on
	p.moved = nil
	if not on then field.clear(p) filter(p) end
	settle(p)
	unbind()
	bind()
	A.request()
end

function M.open(data, where)
	where = where or {kind = 'pill'}
	local again = M.on
	if again then
		local first = stack[1].data
		for _, p in ipairs(stack) do drop(p) end
		if first.on_close and not data.stays then first.on_close() end
		unbind()
		leaving = page()
	end
	if not again or where.kind ~= 'pill' then
		if again and from.kind == 'button' and where.kind == 'button' and where.x then motion.go(side, where.x, 'panel', 0.2) elseif where.x then motion.put(side, where.x) end
		from = where
	end
	from.bar = from.kind == 'button' or data.bar
	M.on, M.at = true, from.kind
	stack = {}
	stack[1] = new_page(data)
	if again then way = 1 motion.put(slide, 1) motion.go(slide, 0, 'follow') else leaving = nil motion.put(slide, 0) end
	if from.bar and A.reveal then A.reveal() end
	settle(stack[1], from.kind ~= 'pill')
	motion.go(show, 1, 'near', 0.002)
	bind()
	others.look()
	if stack[1].typing then ime(true) end
	if A.menu_changed then A.menu_changed() end
	A.request()
end

function M.close()
	if not M.on then return end
	M.on = false
	unbind()
	ime(false)
	local first = stack[1].data
	for _, p in ipairs(stack) do drop(p) end
	motion.go(show, 0, 'retreat', 0.003)
	if A.menu_changed then A.menu_changed() end
	if first.on_close then first.on_close() end
	props.rest()
	A.request()
end

function M.push(data)
	leaving, way = page(), 1
	stack[#stack + 1] = new_page(data)
	motion.put(slide, 1)
	motion.go(slide, 0, 'follow')
	settle(page(), M.pointing)
	unbind()
	bind()
	A.request()
end

function M.back()
	if #stack < 2 then return false end
	leaving, way = table.remove(stack), -1
	drop(leaving)
	motion.put(slide, 1)
	motion.go(slide, 0, 'follow')
	if page().data.build then M.refresh() else layout() end
	unbind()
	bind()
	A.request()
	return true
end

--[[ Doing things ]]

local function index_of(p, item)
	for i, other in ipairs(p.all) do if other == item then return i end end
end

-- What a row is set to.
local function value_of(item)
	local now = mp.get_time()
	if not item.fresh or now > item.fresh then item.now, item.fresh = item.get(), now + 0.15 end
	return item.now
end
-- Shows the new value at once and looks a little later whether it took.
local look
local function change(item, v)
	item.now, item.fresh = v, mp.get_time() + 0.4
	item.set(v)
	if look then look:kill() end
	look = mp.add_timeout(0.45, A.request)
end

local function adjust(item, dir)
	local v = value_of(item)
	if item.kind == 'toggle' then change(item, not v)
	elseif item.kind == 'slider' then
		local to = max(item.min, min(item.max, v + dir * item.step))
		change(item, floor(to / item.step + 0.5) * item.step)
	else
		local at = 1
		for i, c in ipairs(item.choices) do if c[1] == v then at = i end end
		change(item, item.choices[(at - 1 + dir) % #item.choices + 1][1])
	end
	A.request()
end

function M.activate(event)
	local p = page()
	local item = p and p.sel and p.items[p.sel]
	if not can(item) then return end
	event = event or {}
	event.type, event.item, event.value, event.index, event.menu_id = 'activate', item, item.value, index_of(p, item), p.data.id
	event.modifiers = event.ctrl and 'ctrl' or event.alt and 'alt' or event.shift and 'shift' or nil
	if not event.action then
		-- A slider or a color is only changed on purpose: with the arrows or on the thing itself.
		if item.kind then
			if item.kind == 'toggle' or item.kind == 'choice' then adjust(item, 1) end
			return
		end
		if item.items or item.open then
			local data = item.items and {title = item.title, items = item.items, id = item.id, callback = p.data.callback, search = item.search, item_actions = item.item_actions} or item.open(event)
			if data then M.push(data) end
			return
		end
	end
	local stay = item.keep_open or p.data.keep_open or event.action or event.modifiers
	event.keep_open = item.keep_open or p.data.keep_open or nil
	local run = item.run or p.data.run or stack[1].data.run
	-- What it opens takes the place of this one, so close first.
	if not stay and not (p.data.callback or stack[1].data.callback) then M.close() end
	if run then run(event) end
end

function M.step(by)
	local p = page()
	if #p.items == 0 then return end
	M.pointing, p.moved = false, true
	local i, n = p.sel or (by > 0 and 0 or #p.items + 1), #p.items
	if abs(by) == 1 then
		for _ = 1, n do
			i = (i + by - 1) % n + 1
			if can(p.items[i]) then break end
		end
	else
		i = max(1, min(n, i + by))
		local d = by > 0 and -1 or 1
		while p.items[i] and not can(p.items[i]) do i = i + d end
		if not p.items[i] then return end
	end
	if not can(p.items[i]) then return end
	choose(p, i)
	look_at(p, i)
	A.request()
end

local function sideways(dir)
	local p = page()
	-- In what is typed, until someone goes down into the list.
	if p.typing and p.query ~= '' and not p.moved then return field.move(p, dir) end
	local item = p.sel and p.items[p.sel]
	if item and item.kind then adjust(item, dir) return end
	if dir < 0 then M.back()
	elseif item and (item.items or item.open) then M.activate() end
end

local function actions_of(p, item) return item.actions or p.data.item_actions end

local search_timer
local function query_changed(p)
	motion.put(p.scroll, 0)
	p.sel, p.moved = nil, nil
	if p.data.on_search then
		if search_timer then search_timer:kill() end
		if not p.data.on_enter then
			search_timer = mp.add_timeout(0.25, function() if M.on and page() == p then p.data.on_search(p.query) end end)
		end
	end
	filter(p)
	settle(p)
	A.request()
end

local function typed(s)
	local p = page()
	if not p.typing then
		if not searchable(p) then return end
		p.typing = true
		unbind()
		bind()
	end
	field.insert(p, s)
	query_changed(p)
end

local function clipboard()
	mp.commandv('update-clipboard', 'text', '1')
	local s = mp.get_property('clipboard/text')
	return s and (s:gsub('^%s+', ''):gsub('%s+$', '')) or ''
end
M.clipboard = clipboard
function M.amount() return show.x end

local function paste()
	local p, s = page(), clipboard()
	if s == '' then return end
	if p.typing then typed((s:gsub('[\r\n]+', ' ')))
	elseif p.data.on_paste then p.data.on_paste(s) end
end

local function run_action(name)
	local p = page()
	local item = p.sel and p.items[p.sel]
	if not item then return end
	for _, a in ipairs(actions_of(p, item) or {}) do
		if a.name == name then M.activate({action = name}) return end
	end
end

--[[ Keys ]]

function bind()
	local p = page()
	local function key(k, fn, still)
		local name = 'aura-menu-' .. k
		bound[#bound + 1] = name
		mp.add_forced_key_binding(k, name, fn, not still and {repeatable = true} or nil)
	end
	key('up', function() M.step(-1) end)
	key('down', function() M.step(1) end)
	key('pgup', function() M.step(-8) end)
	key('pgdwn', function() M.step(8) end)
	key('home', function() if p.typing and p.query ~= '' and not p.moved then field.move(p, -1, 'edge') else M.step(-1e6) end end)
	key('end', function() if p.typing and p.query ~= '' and not p.moved then field.move(p, 1, 'edge') else M.step(1e6) end end)
	for _, k in ipairs({'enter', 'kp_enter'}) do
		key(k, function()
			if p.typing and p.data.on_enter and p.query ~= p.asked then p.asked = p.query p.data.on_search(p.query) return end
			local item = p.sel and p.items[p.sel]
			local list = item and p.action and actions_of(p, item)
			M.activate({action = list and list[p.action] and list[p.action].name})
		end, true)
		for _, m in ipairs({'ctrl', 'alt', 'shift'}) do key(m .. '+' .. k, function() M.activate({[m] = true}) end, true) end
	end
	key('left', function() sideways(-1) end)
	key('right', function() sideways(1) end)
	key('tab', function()
		local item = p.sel and p.items[p.sel]
		local list = item and actions_of(p, item)
		if not list then return M.step(1) end
		p.action = (p.action or 0) + 1
		if p.action > #list then p.action = nil end
		A.request()
	end)
	key('esc', function()
		if p.typing and p.query ~= '' then
			field.clear(p)
			query_changed(p)
			if p.data.search ~= 'always' then typing(p, false) end
		elseif p.typing and p.data.search ~= 'always' then typing(p, false)
		else M.close() end
	end, true)
	key('bs', function()
		if p.typing and p.query ~= '' then
			if field.erase(p) then query_changed(p) end
		elseif not M.back() and p.typing and p.data.search ~= 'always' then typing(p, false) end
	end)
	key('ctrl+bs', function() if p.typing and field.erase(p, false, true) then query_changed(p) end end)
	key('ctrl+del', function() if p.typing and field.erase(p, true, true) then query_changed(p) end end)
	key('ctrl+a', function() if p.typing then field.pick_all(p) end end, true)
	key('ctrl+left', function() if p.typing then field.move(p, -1, 'word') end end)
	key('ctrl+right', function() if p.typing then field.move(p, 1, 'word') end end)
	key('ctrl+v', paste, true)
	key('ctrl+c', function()
		local item = p.sel and p.items[p.sel]
		if p.picked and p.data.secret then return
		elseif p.picked then mp.set_property('clipboard/text', p.query)
		elseif item and item.copy then mp.set_property('clipboard/text', item.copy) end
	end, true)
	key('del', function()
		if p.typing and p.query ~= '' and not p.moved and (p.picked or p.caret < #p.query) then if field.erase(p, true) then query_changed(p) end
		else run_action('remove') end
	end)
	local function move(by, name)
		if p.data.on_move then p.data.on_move(p.sel, by) else run_action(name) end
	end
	key('ctrl+up', function() move(-1, 'move_up') end)
	key('ctrl+down', function() move(1, 'move_down') end)
	key('mbtn_right', function() if A.over and A.over.id ~= 'menu-away' then if not M.back() then M.close() end else M.close() end end, true)
	key('mbtn_back', function() if not M.back() then M.close() end end, true)
	for _, m in ipairs({'ctrl', 'alt', 'shift'}) do
		key(m .. '+mbtn_left', function() if A.over and A.over.item then M.activate({[m] = true, is_pointer = true}) end end, true)
	end
	for _, k in ipairs(p.data.bind_keys or {}) do key(k, function() if p.data.on_key then p.data.on_key(k, p.sel and p.items[p.sel], p.sel and index_of(p, p.items[p.sel])) end end) end
	if p.typing or (A.opt.search_as_you_type and searchable(p)) then
		bound[#bound + 1] = 'aura-menu-text'
		mp.add_forced_key_binding('any_unicode', 'aura-menu-text', function(e)
			if e.key_text and (e.event == 'press' or e.event == 'down' or e.event == 'repeat') then typed(e.key_text) end
		end, {repeatable = true, complex = true})
	elseif searchable(p) then
		key('/', function() typing(p, true) end, true)
	end
	if searchable(p) then key('ctrl+f', function() typing(p, true) end, true) end
end
function unbind()
	for _, name in ipairs(bound) do mp.remove_key_binding(name) end
	bound = {}
end

--[[ Drawing ]]

local function knob(p, key, to)
	local m = p.knobs[key]
	if not m then m = motion.new(to) p.knobs[key] = m end
	if m.to ~= to then motion.go(m, to, 'near', 0.004) end
	return m.x
end

-- What sits at the right end of a row that can be set. Returns how much room it takes.
local function control(p, i, item, xr, cy, live)
	local s, t = A.s, A.theme
	local v = value_of(item)
	if item.kind == 'toggle' then
		local k = max(-0.1, min(1.1, knob(p, item.title, v and 1 or 0)))
		local w, h = 36 * s, 20 * s
		local x = xr - w
		draw.box(x, cy - h / 2, xr, cy + h / 2, h / 2, t.wash, t.track + 0.06)
		draw.box(x, cy - h / 2, xr, cy + h / 2, h / 2, t.accent, max(0, min(1, k)))
		draw.circle(x + h / 2 + (w - h) * k, cy, h / 2 - 2.5 * s, 'FFFFFF', 1)
		return w
	elseif item.kind == 'slider' then
		local w = 124 * s
		local x = xr - w - p.values
		local f = max(0, min(1, knob(p, item.title, (v - item.min) / (item.max - item.min))))
		draw.box(x, cy - 2 * s, x + w, cy + 2 * s, 2 * s, t.wash, t.track + 0.04)
		local zero = item.middle and w * (item.middle - item.min) / (item.max - item.min) or 0
		draw.box(x + min(zero, w * f), cy - 2 * s, x + max(zero, w * f), cy + 2 * s, 2 * s, t.accent, 1)
		draw.circle(x + w * f, cy, (7 + 1.5 * (live and lit.of('menu-slide-' .. i) or 0)) * s, 'FFFFFF', 1)
		draw.text(xr, cy, 6, 12.5 * s, item.show and item.show(v) or tostring(v), t.ink, t.dim, true)
		if live then
			local x0, x1 = (draw.at(x, cy)), (draw.at(x + w, cy))
			local function to(px)
				local n = item.min + max(0, min(1, (px - x0) / (x1 - x0))) * (item.max - item.min)
				n = floor(n / item.step + 0.5) * item.step
				if n ~= value_of(item) then change(item, n) end
			end
			A.zone({id = 'menu-slide-' .. i, press = function(px) choose(p, i) to(px) end, drag = to, release = function() end,
				wheel = function(d) adjust(item, d) end}, x - 8 * s, cy - 15 * s, x + w + 8 * s, cy + 15 * s)
		end
		return w + p.values
	elseif item.kind == 'color' then
		local d = 24 * s
		local x = xr - d * #item.choices
		for n, c in ipairs(item.choices) do
			local cx = x + d * (n - 0.5)
			local on = knob(p, item.title .. n, c[1] == v and 1 or 0)
			if on > 0.01 then draw.circle(cx, cy, 10.5 * s * on, t.ink, 0.95) end
			draw.circle(cx, cy, (8 + 1.5 * (live and lit.of('menu-color-' .. i .. n) or 0)) * s, c[3], 1)
			if live then
				A.zone({id = 'menu-color-' .. i .. n, press = function() choose(p, i) change(item, c[1]) end, release = function() end}, cx - d / 2, cy - 15 * s, cx + d / 2, cy + 15 * s)
			end
		end
		return d * #item.choices
	else
		local label = tostring(v)
		for _, c in ipairs(item.choices) do if c[1] == v then label = c[2] end end
		local size = 13 * s
		local tw = text.width(label, size, true)
		local w = max(tw, 70 * s)
		lit.icon(live and 'menu-choice-' .. i .. 1 or '', 'chevron_right', xr - 7 * s, cy, 14 * s, 11 * s, t.dim)
		draw.text(xr - 18 * s - w / 2, cy, 5, size, label, t.ink, 1, true)
		lit.icon(live and 'menu-choice-' .. i .. -1 or '', 'chevron_left', xr - 29 * s - w, cy, 14 * s, 11 * s, t.dim)
		if live then
			local mid = xr - 18 * s - w / 2
			for d, z in pairs({[-1] = {xr - 40 * s - w, mid}, [1] = {mid, xr + 6 * s}}) do
				A.zone({id = 'menu-choice-' .. i .. d, press = function() choose(p, i) adjust(item, d) end, release = function() end, wheel = M.wheel}, z[1], cy - 15 * s, z[2], cy + 15 * s)
			end
		end
		return w + 36 * s
	end
end

function M.wheel(d)
	local p = page()
	if not p then return end
	M.pointing = true
	motion.go(p.scroll, max(0, min(max(0, p.long - p.view), p.scroll.to - d * 72 * A.s)), 'follow', 0.3)
	A.request()
end

local function draw_page(p, x, y, w, h, live)
	local s, t = A.s, A.theme
	local pad = 6 * s
	if p.head > 0 then
		local cy = y + pad / 2 + p.head / 2
		local tx = x + 18 * s
		local deep = #stack > 1 and p ~= stack[1] or (not live and way == -1)
		if deep then
			lit.icon(live and 'menu-back' or '', 'arrow_left', x + 24 * s, cy, 18 * s, 15 * s, 0.9)
			tx = x + 44 * s
			if live then A.zone({id = 'menu-back', press = function() end, release = function(_, _, inside) if inside then M.back() end end, wheel = M.wheel}, x, y, x + 42 * s, y + p.head + pad) end
		end
		local right = x + w - 18 * s
		local open = max(0, min(1, field.opened(p)))
		if open < 0.99 then
			local rx = right
			if searchable(p) then
				if open <= 0.01 then lit.icon(live and 'menu-search' or '', 'search', rx - 6 * s, cy, 16 * s, 15 * s, 0.8) end
				if live and not p.typing then A.zone({id = 'menu-search', press = function() typing(p, true) end, release = function() end, wheel = M.wheel}, rx - 22 * s, y, x + w, y + p.head + pad) end
				rx = rx - 26 * s
			end
			draw.text(tx - 14 * s * open, cy, 4, 15 * s, text.fit(p.data.title or '', 15 * s, true, rx - tx), t.ink, max(0, 1 - open * 1.8), true)
		end
		field.draw(p, tx - 6 * s, right + 9 * s, cy, live, M.wheel, query_changed)
	end
	local top = y + pad + p.head
	local bottom = y + h - pad - p.below
	draw.clip(x, top, x + w, bottom)
	local off = top - p.scroll.x
	if p.sel and p.items[p.sel] and p.tops[p.sel] then
		local rh = row_height(p.items[p.sel])
		local i = 1.6 * s * max(0, press.x)
		draw.box(x + pad + i, off + p.mark.x + i, x + w - pad - i, off + p.mark.x + rh - i, 10 * s, t.wash, (t.glow + 0.03 + 0.05 * max(0, press.x)) * p.lit.x)
	end
	if #p.items == 0 then draw.text(x + w / 2, top + 22 * s, 5, 13.5 * s, p.data.empty or 'Nothing found', t.ink, t.faint) end
	local size, small = 14 * s, 12.5 * s
	-- The first row in sight, found by halving: a playlist can have thousands.
	local first, last = 1, #p.items
	while first < last do
		local mid = floor((first + last + 1) / 2)
		if off + p.tops[mid] <= top then first = mid else last = mid - 1 end
	end
	for i = first, #p.items do
		local item = p.items[i]
		local ry, rh = off + p.tops[i], row_height(item)
		if ry > bottom then break end
		if ry + rh > top then
			local cy = ry + rh / 2
			local x0, xr = x + pad + 12 * s, x + w - pad - 12 * s
			if item.heading then
				draw.text(x0, cy + 3 * s, 4, 12 * s, item.title or '', t.ink, t.faint, true)
			else
				local seen = can(item)
				local on = item.active == true
				if live and seen then
					local y0, y1 = max(top, ry), min(bottom, ry + rh)
					A.zone({
						id = 'menu-row-' .. i, item = item, wheel = M.wheel,
						hover = function() if p.sel ~= i then M.pointing = true choose(p, i) A.request() end end,
						press = function() choose(p, i) motion.go(press, 1, 'press') end,
						release = function(_, _, inside)
							motion.go(press, 0, 'bounce')
							if inside and page() == p and p.items[i] == item then choose(p, i) M.pointing = true M.activate({is_pointer = true}) end
						end,
					}, x + pad, y0, x + w - pad, y1)
				end
				local alpha = (item.muted or not seen) and t.dim or 0.96
				local color = t.ink
				if p.icons then
					if icon_of(item.icon) then draw.icon(item.icon, x0 + 9 * s, cy, 18 * s, color, on and 1 or 0.85) end
					x0 = x0 + 30 * s
				end
				local list = i == p.sel and live and actions_of(p, item)
				if item.kind then xr = xr - control(p, i, item, xr, cy, live and cy > top and cy < bottom) - 14 * s
				else
					if item.items or item.open then
						draw.icon('chevron_right', xr - 6 * s, cy, 16 * s, t.ink, t.faint)
						xr = xr - 22 * s
					elseif on then
						draw.circle(xr - 8 * s, cy, 9 * s, t.accent, 1)
						draw.icon('check', xr - 8 * s, cy, 13 * s, t.on_accent, 1)
						xr = xr - 26 * s
					end
					if list then
						for n = #list, 1, -1 do
							local a = list[n]
							local ax = xr - 11 * s
							lit.icon('menu-act-' .. n, icon_of(a.icon) or 'open_new', ax, cy, 15 * s, 13 * s, t.dim, p.action == n)
							A.zone({id = 'menu-act-' .. n, item = item, wheel = M.wheel, press = function() end, release = function(_, _, inside)
								if inside then choose(p, i) M.activate({action = a.name, is_pointer = true}) end
							end}, ax - 13 * s, cy - 15 * s, ax + 13 * s, cy + 15 * s)
							xr = xr - 26 * s
						end
					elseif item.hint and item.hint ~= '' then
						local hint = text.fit(item.hint, small, false, max(60 * s, min(220 * s, (xr - x0) * 0.6)))
						draw.text(xr, cy, 6, small, hint, t.ink, t.faint)
						xr = xr - text.width(hint, small) - 14 * s
					end
				end
				local title = item.title or ''
				if item.align == 'center' then draw.text(x + w / 2, cy, 5, size, text.fit(title, size, on, xr - x0), color, alpha, on)
				else draw.text(x0, cy, 4, size, text.fit(title, size, on or item.bold, xr - x0), color, alpha, on or item.bold) end
			end
			if item.separator then draw.box(x + pad + 10 * s, ry + rh + 4 * s, x + w - pad - 10 * s, ry + rh + 5 * s, 0, t.wash, 0.12) end
		end
	end
	draw.clip()
	if p.long > p.view + 1 then
		local view = bottom - top
		local bh = max(24 * s, view * p.view / p.long)
		local by = top + (view - bh) * max(0, min(1, p.scroll.x / (p.long - p.view)))
		local glow = live and lit.of('menu-scroll') or 0
		draw.box(x + w - (5 + 1.5 * glow) * s, by, x + w - 2.5 * s, by + bh, (1.25 + 0.75 * glow) * s, t.wash, 0.3 + 0.3 * glow)
		if live then
			local y0, y1 = select(2, draw.at(0, top)), select(2, draw.at(0, bottom))
			local function to(_, py) motion.go(p.scroll, max(0, min(1, (py - y0) / (y1 - y0))) * (p.long - p.view), 'follow', 0.3) end
			A.zone({id = 'menu-scroll', press = to, drag = to, release = function() end, wheel = M.wheel}, x + w - 9 * s, top, x + w, bottom)
		end
	end
	if p.foot then
		local item = p.sel and p.items[p.sel]
		local help = item and item.help
		local note = help or p.data.foot or ''
		local side = not help and p.data.foot_side or ''
		local aside = side ~= '' and text.width(side, 12 * s) + 16 * s or 0
		local glow = not help and p.data.foot_run and live and lit.of('menu-foot') or 0
		draw.box(x + 16 * s, bottom + 2 * s, x + w - 16 * s, bottom + 3 * s, 0, t.wash, 0.1)
		if glow > 0 then draw.box(x + 8 * s, bottom + 6 * s, x + w - 8 * s - aside, bottom + p.below + 2 * s, 9 * s, t.wash, t.press * glow) end
		draw.text(x + 18 * s, bottom + 5 * s + p.below / 2, 4, 12 * s, text.fit(note, 12 * s, false, w - 36 * s - aside), t.ink, t.faint + (1 - t.faint) * glow)
		if aside > 0 then draw.text(x + w - 18 * s, bottom + 5 * s + p.below / 2, 6, 12 * s, side, t.ink, t.faint) end
		if live and not help and p.data.foot_run then A.zone({id = 'menu-foot', press = function() end, release = function(_, _, inside) if inside then p.data.foot_run() end end, wheel = M.wheel}, x + 8 * s, bottom + 4 * s, x + w - 8 * s - aside, bottom + p.below) end
	end
end

-- A click beside the menu closes it. Called before the rest is drawn, so buttons still work.
function M.under()
	if M.on then A.zone({id = 'menu-away', press = M.close, release = function() end, wheel = function() end}, 0, 0, A.w, A.h) end
end
-- Whether it is a menu that leaves the bar where it is.
function M.with_bar() return M.on and from.bar end
function M.visible() return M.on or show.x > 0.1 end

function M.draw()
	local v = show.x
	if v <= 0.003 and not M.on then
		if #stack > 0 then stack, leaving = {}, nil end
		return
	end
	local p = page()
	if not p then return end
	local s = A.s
	if p.for_w ~= A.w or p.for_h ~= A.h or p.for_s ~= A.s or (from.kind ~= 'pointer' and p.for_top ~= bar.top) then layout() end
	local w, h = W.x, H.x
	local _, low = room()
	local x, y, ox, oy
	if from.kind == 'button' then
		ox, oy = side.x, low
		x, y = ox - w / 2, low - h
	elseif from.kind == 'pointer' then
		ox, oy = from.x, from.y
		x = ox + p.w + 14 * s > A.w and ox - w or ox
		y = oy + p.h + 14 * s > A.h and max(14 * s, A.h - 14 * s - h) or oy
	else
		ox, x = A.w / 2, (A.w - w) / 2
		if A.opt.event_pill_position == 'bottom' then oy, y = low, low - h else oy, y = 18 * s, 18 * s end
	end
	x, y = max(14 * s, min(A.w - 14 * s - w, x)), max(14 * s, y)
	local off = others.beside(x, y, w, h) - x
	if aside.to ~= off then
		if v < 0.1 then motion.put(aside, off) else motion.go(aside, off, 'panel', 0.2) end
	end
	x, y, ox = floor(x + aside.x + 0.5), floor(y + 0.5), ox + aside.x
	M.box = {x, y, x + w, y + h}
	local k, alpha = v < 1 and 0.35 + 0.65 * v or 1 + 0.25 * (v - 1), min(1, v * 1.7)
	draw.place(ox, oy, k, 0, 0, alpha)
	if M.on then A.zone({id = 'menu', press = function() end, release = function() end, wheel = M.wheel}, x, y, x + w, y + h) end
	glass.pane(x, y, w, h, 18 * s, alpha, 'menu')
	if M.on then link.box(x, y, w, h) end
	local f = slide.x
	if leaving and f > 0.02 and leaving.tops then
		draw.place(ox, oy, k, 0, 0, alpha * f * f)
		draw_page(leaving, x - way * (1 - f) * 46 * s, y, w, h, false)
	else leaving = nil end
	draw.place(ox, oy, k, 0, 0, alpha * (1 - max(0, min(1, f))))
	draw_page(p, x + way * f * 46 * s, y, w, h, M.on)
	draw.clip()
	draw.home()
end

return M
