-- One password, kept so that only this person on this computer can read it: locked by Windows with their account there,
-- elsewhere in a file nobody else may open. It never goes through the words a program is started with.
local mp = require('mp')
local utils = require('mp.utils')
local files = require('lib/files')
local store = require('lib/store')
local M = {}

local function path() return utils.join_path(store.dir(), 'account.key') end
local function run(args, words, done)
	mp.command_native_async({name = 'subprocess', args = args, playback_only = false, stdin_data = words, capture_stdout = true, capture_stderr = true}, function(ok, r)
		done(ok and r and r.status == 0 and r.stdout or nil)
	end)
end
local function powershell(script, done)
	run({'powershell', '-NoProfile', '-NonInteractive', '-Command', "$ErrorActionPreference = 'Stop'; Add-Type -AssemblyName System.Security; " .. script}, nil, done)
end
local function quoted(s) return "'" .. s:gsub("'", "''") .. "'" end

function M.has() return store.allowed() and utils.file_info(path()) ~= nil end
function M.drop() if store.allowed() then os.remove(path()) end end

-- Calls done(whether it worked).
function M.keep(words, done)
	if not store.allowed() then return done(false) end
	if not files.windows then
		M.drop()
		return run({'sh', '-c', 'umask 077; cat > "$1"', 'sh', path()}, words, function(out) done(out ~= nil) end)
	end
	-- mpv can't hand words to a program on Windows, so they are in a file until PowerShell has read and removed it.
	local open = utils.join_path(store.dir(), 'keep-' .. utils.getpid() .. '.txt')
	local f = io.open(open, 'wb')
	if not f then return done(false) end
	f:write(words)
	f:close()
	local function clean() os.remove(open) end
	mp.register_event('shutdown', clean)
	powershell('$b = [IO.File]::ReadAllBytes(' .. quoted(open) .. '); [IO.File]::Delete(' .. quoted(open) .. '); '
		.. '[IO.File]::WriteAllBytes(' .. quoted(path()) .. ", [Security.Cryptography.ProtectedData]::Protect($b, $null, 'CurrentUser'))", function(out)
		clean()
		mp.unregister_event(clean)
		done(out ~= nil)
	end)
end

-- Calls done(the password or nil).
function M.read(done)
	if not M.has() then return done(nil) end
	if files.windows then
		return powershell('$b = [Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes(' .. quoted(path()) .. "), $null, 'CurrentUser'); "
			.. '$o = [Console]::OpenStandardOutput(); $o.Write($b, 0, $b.Length); $o.Flush()', function(out) done(out ~= '' and out or nil) end)
	end
	local f = io.open(path(), 'rb')
	local s = f and f:read('*a')
	if f then f:close() end
	done(s ~= '' and s or nil)
end

return M
