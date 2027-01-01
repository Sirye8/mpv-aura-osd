-- Things to remember that are no settings: bookmarks, history, looks, answers of the web. Each has a small file of
-- its own in the state folder of mpv, read the first time it is asked for.
local mp = require('mp')
local utils = require('mp.utils')
local M = {}
local open = {}
local windows = mp.get_property('platform') == 'windows'
local folder

function M.dir()
	if folder then return folder end
	-- A folder given with --config-dir is meant to hold everything.
	local own = mp.get_property('options/config-dir', '')
	folder = mp.command_native({'expand-path', (own ~= '' and '~~home' or '~~state') .. '/mpv-aura-osd'})
	if not utils.file_info(folder) then
		mp.command_native({name = 'subprocess', playback_only = false, capture_stdout = true, capture_stderr = true,
			args = windows and {'cmd', '/c', 'mkdir', (folder:gsub('/', '\\'))} or {'mkdir', '-p', folder}})
	end
	return folder
end
function M.allowed() return mp.get_property_bool('config', true) end

local function read(path)
	local f = io.open(path, 'rb')
	if not f then return nil end
	local s = f:read('*a')
	f:close()
	local t = utils.parse_json(s)
	if type(t) ~= 'table' then return nil end
	-- mpv remembers that an empty file held a list, and would leave out everything that is added to one.
	local plain = {}
	for k, v in pairs(t) do plain[k] = v end
	return plain
end

local function write(path, t)
	local s = utils.format_json(t)
	if not s then return false end
	-- Written beside it first, so that a crash in between leaves the old one.
	local f = io.open(path .. '.new', 'wb')
	if not f then return false end
	local ok = f:write(s)
	f:close()
	if not ok then os.remove(path .. '.new') return false end
	if windows then os.remove(path) end
	return os.rename(path .. '.new', path) and true or false
end

local S = {}
S.__index = S
-- A table of keys. Two windows of mpv can have the same file open, so a change is put on top of what is there now.
function M.open(name)
	local s = open[name]
	if s then return s end
	s = setmetatable({name = name, changed = {}, data = {}}, S)
	open[name] = s
	if M.allowed() then
		s.path = utils.join_path(M.dir(), name .. '.json')
		s.data = read(s.path) or utils.file_info(s.path .. '.new') and read(s.path .. '.new') or {}
	end
	s.timer = mp.add_timeout(0.8, function() s:flush() end)
	s.timer:kill()
	return s
end
function S:get(key) return self.data[key] end
function S:set(key, v)
	self.data[key], self.changed[key] = v, true
	self.timer:kill()
	self.timer:resume()
end
function S:flush()
	self.timer:kill()
	if not next(self.changed) then return end
	local mine = self.changed
	self.changed = {}
	if not self.path then return end
	local now = read(self.path) or {}
	for k in pairs(mine) do now[k] = self.data[k] end
	self.data = now
	if not write(self.path, now) then require('mp.msg').warn('could not save ' .. self.path) end
end
function S:clear()
	for k in pairs(self.data) do self:set(k, nil) end
	self:flush()
end
mp.register_event('shutdown', function() for _, s in pairs(open) do s:flush() end end)

return M
