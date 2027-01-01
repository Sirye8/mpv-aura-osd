-- Writes settings back to aura.conf, line by line, so comments and everything else in it stay.
local mp = require('mp')
local A = require('lib/app')
local M = {}
local waiting, defaults = {}, nil

local function words(v) if type(v) == 'boolean' then return v and 'yes' or 'no' end return tostring(v) end

function M.path() return mp.command_native({'expand-path', '~~home/script-opts/aura.conf'}) end

local function read(path)
	local f = io.open(path, 'rb')
	if not f then return nil end
	local s = f:read('*a')
	f:close()
	return s
end

function M.flush()
	if not next(waiting) then return true end
	-- With --no-config there is no folder for it.
	if not mp.get_property_bool('config', true) then return false end
	local path = M.path()
	-- The first time there may be no file: start with the one that explains every setting.
	local s = read(path) or read(mp.get_script_directory() .. '/../../script-opts/aura.conf') or ''
	local ends = s:find('\r\n', 1, true) and '\r\n' or '\n'
	local out, seen = {}, {}
	for line in (s .. (s:sub(-1) == '\n' and '' or ends)):gmatch('(.-)\r?\n') do
		local key = line:match('^%s*([%w_]+)%s*=')
		if key and waiting[key] ~= nil then line = key .. '=' .. waiting[key] seen[key] = true end
		out[#out + 1] = line
	end
	for key, v in pairs(waiting) do if not seen[key] then out[#out + 1] = key .. '=' .. v end end
	local f, why = io.open(path, 'wb')
	if not f then
		-- The folder may be missing. Nothing in Lua makes one, so ask the system.
		local dir = path:gsub('[/\\][^/\\]*$', '')
		local windows = mp.get_property('platform') == 'windows'
		mp.command_native({name = 'subprocess', playback_only = false, capture_stdout = true, capture_stderr = true,
			args = windows and {'cmd', '/c', 'mkdir', (dir:gsub('/', '\\'))} or {'mkdir', '-p', dir}})
		f, why = io.open(path, 'wb')
	end
	if not f then require('mp.msg').error('could not save the settings: ' .. tostring(why)) return false end
	f:write(table.concat(out, ends), ends)
	f:close()
	waiting = {}
	return true
end

local timer = mp.add_timeout(0.6, M.flush)
timer:kill()
mp.register_event('shutdown', M.flush)

-- Makes sure there is a file to look at.
function M.save_all()
	if not next(waiting) and not read(M.path()) then waiting.theme = words(A.opt.theme) end
	return M.flush()
end

function M.remember() if not defaults then defaults = {} for k, v in pairs(A.opt) do defaults[k] = v end end end
function M.default(key) return defaults[key] end

-- `more` says that others follow, and whoever calls applies them all at once.
function M.set(key, v, more)
	if A.opt[key] == v then return end
	if type(v) == 'number' then v = tonumber(string.format('%.4g', v)) end
	A.opt[key], waiting[key] = v, words(v)
	timer:kill()
	timer:resume()
	if not more then A.apply() end
end

-- All of them, or only those of a list.
function M.reset(keys)
	local some
	if keys then some = {} for _, k in ipairs(keys) do some[k] = defaults[k] end end
	for k, v in pairs(some or defaults) do if A.opt[k] ~= v and k ~= 'opensubtitles_key' then A.opt[k], waiting[k] = v, words(v) end end
	M.flush()
	A.apply()
end

return M
