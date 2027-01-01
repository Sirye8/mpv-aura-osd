-- Whether the computer is set to light or dark, and the accent of Windows. Only asked while an option wants it.
local mp = require('mp')
local A = require('lib/app')
local M = {light = nil, accent = nil}
local platform = mp.get_property('platform')
local on, asked = false, -99

local function run(args, done)
	mp.command_native_async({name = 'subprocess', playback_only = false, capture_stdout = true, capture_stderr = true, args = args}, function(ok, r) done(ok and r and r.stdout or '') end)
end
local function tell(light, accent)
	if light == M.light and accent == M.accent then return end
	M.light, M.accent = light, accent
	if on then A.apply() end
end

local function ask()
	if not on or mp.get_time() - asked < 2 then return end
	asked = mp.get_time()
	if platform == 'windows' then
		run({'reg', 'query', 'HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize', '/v', 'AppsUseLightTheme'}, function(s)
			local light = tonumber(s:match('0x(%x+)') or '0', 16) == 1
			run({'reg', 'query', 'HKCU\\Software\\Microsoft\\Windows\\DWM', '/v', 'AccentColor'}, function(c)
				-- Blue comes first in it.
				local b, g, r = c:match('0x%x%x(%x%x)(%x%x)(%x%x)')
				tell(light, r and (r .. g .. b):lower() or nil)
			end)
		end)
	elseif platform == 'darwin' then run({'defaults', 'read', '-g', 'AppleInterfaceStyle'}, function(s) tell(not s:find('Dark'), nil) end)
	else run({'gsettings', 'get', 'org.gnome.desktop.interface', 'color-scheme'}, function(s) tell(s ~= '' and not s:find('dark'), nil) end) end
end
-- Somebody who changes it comes back to this window after that.
local function back(_, v) if v then ask() end end
function M.watch(want)
	if want == on then return end
	on = want
	if on then mp.observe_property('focused', 'bool', back) ask() else mp.unobserve_property(back) end
end

return M
