-- Settings of mpv itself that are changed in our menus: how subtitles look, the sound, the picture. They can stay for
-- the next files. mpv.conf is never written to; what it said comes back with a reset.
local mp = require('mp')
local A = require('lib/app')
local store = require('lib/store')
local M = {special = {}}
local now, before = {subtitles = {}, sound = {}, picture = {}}, {}

local function put(k, v)
	if M.special[k] then M.special[k](v) else mp.set_property_native(k, v) end
end
local function save(group)
	if not A.opt['keep_' .. group] or not store.allowed() then return end
	local t
	for k, v in pairs(now[group]) do t = t or {} t[k] = v end
	store.open('player'):set(group, t)
end

function M.get(group, k) return now[group][k] end
function M.any(group) return next(now[group]) ~= nil end
function M.set(group, k, v)
	if before[k] == nil and not M.special[k] then before[k] = mp.get_property_native(k) end
	now[group][k] = v
	put(k, v)
	save(group)
end
function M.reset(group, only)
	for k in pairs(now[group]) do
		if not only or only[k] then
			now[group][k] = nil
			if M.special[k] then M.special[k](nil) elseif before[k] ~= nil then mp.set_property_native(k, before[k]) end
		end
	end
	save(group)
end
-- After the switch was turned: what there is now gets kept, or what was kept goes.
function M.switched(group) if A.opt['keep_' .. group] then save(group) elseif store.allowed() then store.open('player'):set(group, nil) end end

local function same(a, b)
	if type(a) == 'number' and type(b) == 'number' then return math.abs(a - b) < 1e-4 end
	return tostring(a):lower() == tostring(b):lower()
end
-- Profiles for a file can have changed things after us.
local function again()
	for _, t in pairs(now) do
		for k, v in pairs(t) do if M.special[k] then put(k, v) elseif not same(mp.get_property_native(k), v) then put(k, v) end end
	end
end
function M.start()
	if not store.allowed() then return end
	local db = store.open('player')
	for group, t in pairs(now) do
		if A.opt['keep_' .. group] then
			for k, v in pairs(db:get(group) or {}) do
				if before[k] == nil and not M.special[k] then before[k] = mp.get_property_native(k) end
				t[k] = v
			end
		end
	end
	again()
end
mp.register_event('file-loaded', function() mp.add_timeout(0.05, again) end)

return M
