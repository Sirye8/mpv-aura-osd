-- What was watched and how far, for the start screen and the history. One small picture is kept of the newest ones.
local mp = require('mp')
local utils = require('mp.utils')
local A = require('lib/app')
local files = require('lib/files')
local link = require('lib/link')
local store = require('lib/store')
local M = {W = 480, H = 270}
local KEEP, PICTURES = 300, 24
local floor, max, min = math.floor, math.max, math.min

local function db() return store.open('history') end
local hidden = false -- this file is not to be remembered
local since

local function allowed()
	local path = mp.get_property('path')
	if not A.opt.history or hidden or not path or not store.allowed() then return end
	if link.on and not link.about() or link.private() then return end
	if path == '-' or path:find('^%a+://') and not path:find('^https?://') then return end
	return true
end
function M.forget_this(on) hidden = on end
function M.hidden() return hidden end

local function name_for(key)
	local sum = 5381
	for i = 1, #key do sum = (sum * 33 + key:byte(i)) % 4294967296 end
	return string.format('%08x%04x', sum, #key % 65536)
end
function M.picture(key)
	local path = utils.join_path(store.dir(), name_for(key) .. '.bgra')
	local f = utils.file_info(path)
	return f and f.size == M.W * M.H * 4 and path or nil
end

-- The picture on screen, made small, cut to 16:9 and given round corners.
local function keep_picture(key)
	local ok, ffi = pcall(require, 'ffi')
	if not ok then return end
	local shot = mp.command_native({'screenshot-raw', 'video', 'bgr0'})
	if not shot or not shot.data or shot.w < 16 or shot.h < 16 then return end
	local W, H = M.W, M.H
	local src = ffi.cast('const uint8_t*', shot.data)
	local out = ffi.new('uint8_t[?]', W * H * 4)
	local cw, ch = shot.w, shot.h
	if cw / ch > W / H then cw = ch * W / H else ch = cw * H / W end
	local ox, oy = (shot.w - cw) / 2, (shot.h - ch) / 2
	local n = max(1, min(4, floor(cw / W)))
	local R = 21
	for y = 0, H - 1 do
		for x = 0, W - 1 do
			local b, g, r = 0, 0, 0
			for j = 0, n - 1 do
				local sy = min(shot.h - 1, floor(oy + (y + (j + 0.5) / n) * ch / H)) * shot.stride
				for i = 0, n - 1 do
					local at = sy + min(shot.w - 1, floor(ox + (x + (i + 0.5) / n) * cw / W)) * 4
					b, g, r = b + src[at], g + src[at + 1], r + src[at + 2]
				end
			end
			local dx, dy = max(0, R - x - 0.5, x + 0.5 - W + R), max(0, R - y - 0.5, y + 0.5 - H + R)
			local a = dx > 0 and dy > 0 and max(0, min(1, R - math.sqrt(dx * dx + dy * dy) + 0.5)) or 1
			local k, to = a / (n * n), (y * W + x) * 4
			out[to], out[to + 1], out[to + 2], out[to + 3] = b * k, g * k, r * k, a * 255
		end
	end
	local f = io.open(utils.join_path(store.dir(), name_for(key) .. '.bgra'), 'wb')
	if f then f:write(ffi.string(out, W * H * 4)) f:close() end
end

-- Newest first.
function M.list()
	local t = {}
	for key, e in pairs(db().data) do if type(e) == 'table' and e.at then t[#t + 1] = {key = key, at = e.at, title = e.title or key, pos = e.pos, duration = e.duration, done = e.done, next = e.next, kind = e.kind} end end
	table.sort(t, function(a, b) return a.at > b.at end)
	return t
end

local function save(leaving)
	if not allowed() then return end
	local pos, d = mp.get_property_number('time-pos'), mp.get_property_number('duration')
	if not pos or A.p.image then return end
	local key = files.current()
	-- A look at the first seconds is not watching.
	if not db():get(key) and (pos < 20 and not (d and d < 120) or since and mp.get_time() - since < 10) then return end
	local about = link.about()
	local title = mp.get_property('media-title')
	if about and about.state == 'matched' and about.title then
		title = about.title .. (about.episode and string.format(' · %s%d', about.season and about.kind ~= 'anime' and 'S' .. about.season .. ' E' or 'Episode ', about.episode) or '')
	end
	local live = not d or d <= 0
	local done = not live and (pos > d * 0.95 or d - pos < 30 and d > 300)
	db():set(key, {at = os.time(), title = title, pos = not live and not done and floor(pos) or nil, duration = not live and floor(d) or nil, done = done or nil,
		next = leaving and done and not files.is_url(key) and files.neighbour(1) or nil, kind = not A.p.has_video and 'audio' or nil})
	if not leaving then return end
	if A.p.has_video then pcall(keep_picture, key) end
	local list = M.list()
	for i = PICTURES + 1, #list do
		if M.picture(list[i].key) then os.remove(M.picture(list[i].key)) end
		if i > KEEP then db():set(list[i].key, nil) end
	end
end
mp.add_hook('on_unload', 50, function() save(true) hidden = false end)
mp.register_event('file-loaded', function() since = mp.get_time() end)
-- So that little is lost when the computer goes down.
mp.add_periodic_timer(120, function() if A.p.loaded and not A.p.pause then save() end end)

function M.remove(key)
	local p = M.picture(key)
	if p then os.remove(p) end
	db():set(key, nil)
end
function M.clear() for _, e in ipairs(M.list()) do M.remove(e.key) end db():flush() end
function M.play(e, how)
	local path = how ~= 'again' and e.done and e.next or e.key
	local at = path == e.key and how ~= 'again' and e.pos
	-- mpv may have a place of its own for it; ours is the newer one.
	if at then A.run('loadfile', path, 'replace', -1, 'start=' .. at) else A.run('loadfile', path) end
end
function M.hint(e)
	if e.done then return e.next and 'Next episode' or 'Watched' end
	if e.pos and e.duration then
		local left = (e.duration - e.pos) / 60
		return left >= 60 and string.format('%d h %d min left', left / 60, left % 60) or string.format('%d min left', max(1, left))
	end
	return ''
end
-- What can still be played.
function M.there(e) local p = e.done and e.next or e.key return files.is_url(p) or utils.file_info(p) ~= nil end

return M
