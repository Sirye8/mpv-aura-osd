-- New versions from the releases on GitHub: looking, downloading, checking the sum, and swapping the files. Settings,
-- history and the like are never part of it. mpv-rich-presence can be fetched the same way, when somebody asks for it.
local mp = require('mp')
local utils = require('mp.utils')
local A = require('lib/app')
local files = require('lib/files')
local store = require('lib/store')
local web = require('lib/web')
local M = {state = nil}
local windows = files.windows
local mac = mp.get_property('platform') == 'darwin'

local arch = jit and jit.arch or 'x64'
M.ours = {repo = 'Sirye8/mpv-aura-osd', name = 'mpv-aura-osd', asset = '^mpv%-aura%-osd%-?v?[%d.]*%.zip$', proof = 'scripts/aura/main.lua', owns = 'scripts/aura'}
M.rich = {repo = 'Sirye8/mpv-rich-presence', name = 'mpv-rich-presence', asset = (windows and '^mpv%-rich%-presence%-windows%-x64' or '^mpv%-rich%-presence%-linux%-x64') .. '%.zip$', proof = 'scripts/mpv-rich-presence/main.lua'}
-- It is only made for these, and whoever has any part of it gets new versions from its own panel.
function M.can_get_rich()
	if mac or arch ~= 'x64' then return false end
	local home = mp.command_native({'expand-path', '~~home/scripts/'})
	for _, n in ipairs({'mpv-rich-presence', 'rich-presence.dll', 'rich-presence.so', 'rich-presence-conf.lua'}) do if utils.file_info(home .. n) then return false end end
	return true
end

local function numbers(v) local a, b, c = tostring(v):match('(%d+)%.?(%d*)%.?(%d*)') return tonumber(a) or 0, tonumber(b) or 0, tonumber(c) or 0 end
function M.newer(a, b)
	local a1, a2, a3 = numbers(a)
	local b1, b2, b3 = numbers(b)
	if a1 ~= b1 then return a1 > b1 end
	if a2 ~= b2 then return a2 > b2 end
	return a3 > b3
end

local function run(args, done)
	mp.command_native_async({name = 'subprocess', args = args, playback_only = false, capture_stdout = true, capture_stderr = true}, function(ok, r)
		done(ok and r and r.status == 0, r and r.stdout or '', r and r.stderr or '')
	end)
end
local function native(path) return windows and (path:gsub('/', '\\')) or path end

-- The newest release: done({version, url, page, notes, size, zip, sum}) or done(nil, why).
function M.latest(what, done)
	web.fetch({'--header', 'Accept: application/vnd.github+json', 'https://api.github.com/repos/' .. what.repo .. '/releases/latest'}, function(body, why, code)
		if code == 404 then return done(nil, 'There is no release yet') end
		local t = not why and utils.parse_json(body)
		if type(t) ~= 'table' or not t.tag_name then return done(nil, why or 'GitHub gave no answer') end
		local r = {version = t.tag_name:gsub('^v', ''), page = t.html_url, notes = t.body}
		for _, a in ipairs(t.assets or {}) do
			if a.name:find(what.asset) then r.zip, r.size, r.file = a.browser_download_url, a.size, a.name end
		end
		for _, a in ipairs(t.assets or {}) do if r.file and a.name == r.file .. '.sha256' then r.sum = a.browser_download_url end end
		if not r.zip or not r.sum then return done(nil, 'This release has no file for your system') end
		-- Only from the releases of that project, whatever the answer says.
		local home = 'https://github.com/' .. what.repo .. '/releases/download/'
		if r.zip:sub(1, #home) ~= home or r.sum:sub(1, #home) ~= home then return done(nil, 'That file is somewhere else than it should be') end
		done(r)
	end)
end

--[[ Files ]]

local function read(path) local f = io.open(path, 'rb') if not f then return nil end local s = f:read('*a') f:close() return s end
local function write(path, s)
	local f = io.open(path, 'wb')
	if not f then return false end
	local ok = f:write(s)
	return f:close() and ok and true or false
end
function M.make(dir)
	if utils.file_info(dir) then return true end
	mp.command_native({name = 'subprocess', playback_only = false, capture_stdout = true, capture_stderr = true, args = windows and {'cmd', '/c', 'mkdir', native(dir)} or {'mkdir', '-p', dir}})
	return utils.file_info(dir) ~= nil
end
function M.clear(dir)
	if not utils.file_info(dir) then return end
	mp.command_native({name = 'subprocess', playback_only = false, capture_stdout = true, capture_stderr = true, args = windows and {'cmd', '/c', 'rmdir', '/s', '/q', native(dir)} or {'rm', '-rf', dir}})
end
local make, clear = M.make, M.clear
local function walk(dir, rel, out)
	for _, n in ipairs(utils.readdir(dir, 'files') or {}) do out[#out + 1] = rel .. n end
	for _, n in ipairs(utils.readdir(dir, 'dirs') or {}) do walk(dir .. '/' .. n, rel .. n .. '/', out) end
	return out
end
local function parent(path) return path:match('^(.*)/[^/]*$') end

-- Puts what was unpacked in `from` into `to`. What gets replaced goes to `backup`, and comes back when something fails.
function M.place(from, to, backup, owns)
	local done, fresh = {}, {}
	local function undo()
		for _, rel in ipairs(done) do local was = read(backup .. '/' .. rel) if was then write(to .. '/' .. rel, was) end end
		for _, rel in ipairs(fresh) do os.remove(to .. '/' .. rel) end
	end
	clear(backup)
	local shipped = {}
	local function keep(rel)
		local s = read(to .. '/' .. rel)
		return s and make(parent(backup .. '/' .. rel)) and write(backup .. '/' .. rel, s)
	end
	-- Licenses and the like at the top of an archive have no place in the folder of mpv.
	local all = {}
	for _, n in ipairs({'scripts', 'script-opts', 'fonts'}) do walk(from .. '/' .. n, n .. '/', all) end
	for _, rel in ipairs(all) do
		shipped[rel] = true
		local target = to .. '/' .. rel
		local there = utils.file_info(target)
		-- Settings of the person stay, whatever the new version brings.
		if not (there and rel:find('^script%-opts/')) then
			local new = read(from .. '/' .. rel)
			local same = there and there.size == #new and read(target) == new
			if not same then
				if there then
					if not keep(rel) then undo() return false, 'The old version could not be kept' end
					done[#done + 1] = rel
				else fresh[#fresh + 1] = rel end
				if not make(parent(target)) or not write(target, new) then undo() return false, rel .. ' could not be written' end
			end
		end
	end
	-- Files of the old version that are gone in the new one would only be in the way.
	if owns then
		for _, rel in ipairs(walk(to .. '/' .. owns, owns .. '/', {})) do
			if not shipped[rel] and keep(rel) then done[#done + 1] = rel os.remove(to .. '/' .. rel) end
		end
	end
	return true
end

-- Where this copy lives. Somebody who works on it has a clone, and git takes care of that one.
local function home()
	local root = mp.command_native({'normalize-path', mp.get_script_directory() .. '/../..'}):gsub('\\', '/')
	if utils.file_info(root .. '/.git') then return nil, 'This copy comes from git, so update it with git pull' end
	return root
end

function M.sum_of(path, done)
	run(windows and {'certutil', '-hashfile', native(path), 'SHA256'} or mac and {'shasum', '-a', '256', path} or {'sha256sum', path}, function(ok, out)
		local plain = out:lower():gsub('(%x%x) (%x%x)', '%1%2')
		for word in plain:gmatch('%x+') do if #word == 64 then return done(word) end end
		done(nil)
	end)
end
function M.unpack(zip, to, done)
	if not make(to) then return done(false) end
	local function with(list)
		local args = table.remove(list, 1)
		if not args then return done(false) end
		run(args, function(ok) if ok then done(true) else with(list) end end)
	end
	local root = os.getenv('SystemRoot') or 'C:\\Windows'
	with(windows and {{root .. '\\System32\\tar.exe', '-xf', native(zip), '-C', native(to)}} or {{'unzip', '-q', '-o', zip, '-d', to}, {'bsdtar', '-xf', zip, '-C', to}, {'tar', '-xf', zip, '-C', to}})
end

-- Everything after the download, which is also what can be tested without one.
function M.install_zip(what, zip, sum, done)
	local base = store.dir():gsub('\\', '/') .. '/update'
	local to, why = home()
	if what ~= M.ours then to, why = mp.command_native({'expand-path', '~~home/'}):gsub('\\', '/'):gsub('/+$', ''), nil end
	if not to then return done(false, why) end
	M.sum_of(zip, function(is)
		if not is or is ~= (sum or ''):lower():match('%x+') then return done(false, 'The download is damaged, nothing was changed') end
		clear(base .. '/new')
		M.unpack(zip, base .. '/new', function(ok)
			if not ok then return done(false, 'The download could not be unpacked') end
			local from = base .. '/new'
			-- Some archives have one folder around everything.
			if not utils.file_info(from .. '/' .. what.proof) then
				local d = utils.readdir(from, 'dirs') or {}
				if #d == 1 then from = from .. '/' .. d[1] end
			end
			if not utils.file_info(from .. '/' .. what.proof) then return done(false, 'That is not ' .. what.name) end
			local fine, reason = M.place(from, to, base .. '/before-' .. what.name, what.owns)
			clear(base .. '/new')
			os.remove(zip)
			done(fine, reason)
		end)
	end)
end

function M.install(what, r, done)
	if M.state then return done(false, 'Already at it') end
	if not store.allowed() then return done(false, 'mpv runs without a config folder') end
	if what == M.ours then local ok, why = home() if not ok then return done(false, why) end
	elseif not M.can_get_rich() then return done(false, 'You have it already') end
	M.state = 'Downloading'
	local base = store.dir():gsub('\\', '/') .. '/update'
	make(base)
	local zip = base .. '/' .. r.file
	local function finish(...) M.state = nil done(...) end
	web.fetch({r.sum}, function(sum, why)
		if why then return finish(false, why) end
		web.fetch({'--max-time', '900', '--max-filesize', '209715200', '--output', zip, r.zip}, function(_, bad)
			if bad then os.remove(zip) return finish(false, bad) end
			M.state = 'Installing'
			M.install_zip(what, zip, sum, finish)
		end)
	end)
end

--[[ By itself, once a day ]]

local function cards() return require('ui/cards') end
local function say(...) require('ui/pill').say('message', ...) end
M.say = say

function M.get(what, r)
	say('update', 4, 'download', 'Downloading ' .. what.name, 'v' .. r.version)
	M.install(what, r, function(ok, why)
		if ok then
			if what == M.ours then M.ready = r.version end
			cards().show({key = 'update', icon = 'check', text = what.name .. ' v' .. r.version .. ' is in place. It starts with the next mpv', time = 12, buttons = {{'OK'}}})
		else cards().show({key = 'update', icon = 'warning', text = why or 'It did not work', time = 12, buttons = {{'OK'}}}) end
	end)
end

function M.look(by_hand, done)
	done = done or function() end
	M.latest(M.ours, function(r, why)
		if not r then if by_hand then say('update', 3, 'info', why) end return done() end
		local db = store.open('update')
		db:set('checked', os.time())
		if not M.newer(r.version, A.version) or M.ready == r.version then
			if by_hand then say('update', 3, 'check', 'You have the newest version') end
			return done()
		end
		M.found = r
		if A.opt.update_install and not by_hand then M.get(M.ours, r)
		elseif by_hand or db:get('later') ~= r.version then
			cards().show({key = 'update', icon = 'download', text = 'mpv-aura-osd v' .. r.version .. ' is out', time = 30, buttons = {
				{'Install', function() M.get(M.ours, r) end, true}, {'What\'s new', function() files.browse(r.page) end, stays = true}, {'Later', function() db:set('later', r.version) end}}})
		end
		done()
	end)
end

mp.add_timeout(25, function()
	if not store.allowed() or A.opt.update_check == 'no' or not home() then return end
	if os.time() - (store.open('update'):get('checked') or 0) < 86400 then return end
	web.may('update_check', function() M.look() end)
end)

return M
