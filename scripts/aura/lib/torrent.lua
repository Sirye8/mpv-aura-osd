-- Torrents. A small program of ours, which is a download of its own, fetches them into memory and answers only to this
-- computer; here it is started, told what to open, and stopped. A film in a torrent has the address
-- torrent://<hash>/<number>/<path>, which stays the same, so history, looks and the like know it again.
local mp = require('mp')
local msg = require('mp.msg')
local utils = require('mp.utils')
local A = require('lib/app')
local files = require('lib/files')
local store = require('lib/store')
local M = {status = {}}
local windows = files.windows
local mac = files.mac
local max, min, floor = math.max, math.min, math.floor

local function say(...) require('menus/init').say(...) end

--[[ The program ]]

local arch = jit and jit.arch
if not arch and not windows then
	local r = mp.command_native({name = 'subprocess', playback_only = false, capture_stdout = true, args = {'uname', '-m'}})
	local said = r and r.stdout or ''
	arch = (said:find('aarch64') or said:find('arm64')) and 'arm64'
end
local name = 'mpv-aura-osd-torrent' .. (windows and '.exe' or '')
M.asset = 'mpv-aura-osd-torrent-' .. (windows and 'windows' or mac and 'macos' or 'linux') .. '-' .. (arch == 'arm64' and 'arm64' or 'x64') .. '.zip'
function M.home() return store.dir():gsub('\\', '/') .. '/torrent' end
function M.program()
	local own = A.opt.torrent_program
	if own ~= '' then own = mp.command_native({'expand-path', own}) return utils.file_info(own) and own or nil end
	local path = M.home() .. '/' .. name
	return utils.file_info(path) and path or nil
end

-- From the release that belongs to this version, so that the two always fit.
function M.install(done)
	local update, web = require('lib/update'), require('lib/web')
	if not store.allowed() then return done(false, 'mpv runs without a config folder') end
	M.state = 'Downloading'
	local url = 'https://github.com/' .. update.ours.repo .. '/releases/download/v' .. A.version .. '/' .. M.asset
	local dir = M.home()
	local zip = dir .. '/' .. M.asset
	local function finish(ok, why) M.state = nil os.remove(zip) done(ok, why) end
	if not update.make(dir) then M.state = nil return done(false, 'The folder could not be made') end
	web.fetch({url .. '.sha256'}, function(sum, why, code)
		if why then return finish(false, code == 404 and 'There is no download for your system yet' or why) end
		web.fetch({'--max-time', '900', '--max-filesize', '104857600', '--output', zip, url}, function(_, bad)
			if bad then return finish(false, bad) end
			update.sum_of(zip, function(is)
				if not is or is ~= sum:lower():match('%x+') then return finish(false, 'The download is damaged, nothing was changed') end
				M.stop(true)
				update.unpack(zip, dir, function(ok)
					if not ok or not M.program() then return finish(false, 'The download could not be unpacked') end
					if windows then return finish(true) end
					mp.command_native_async({name = 'subprocess', playback_only = false, args = {'chmod', '+x', M.program()}}, function() finish(true) end)
				end)
			end)
		end)
	end)
end
function M.remove()
	M.stop(true)
	-- It needs a moment to let go of its own file.
	mp.add_timeout(windows and 1 or 0.1, function() require('lib/update').clear(M.home()) end)
end

local running, status_file, waiting, poll, ended
local limit, queue_waits
local function read()
	local f = io.open(status_file, 'rb')
	if not f then return nil end
	local s = f:read('*a')
	f:close()
	local t = utils.parse_json(s)
	return type(t) == 'table' and t or nil
end

local function memory()
	local o = tostring(A.opt.torrent_buffer)
	return o == 'auto' and 512 or max(64, tonumber(o) or 512), o == 'auto'
end
-- mpv keeps what it has read, which is what the timeline shows. The program needs less: what comes next.
local function shares() local all = memory() return max(32, floor(all * 0.35)), floor(all * 0.5), floor(all * 0.15) end

local function start()
	local program = M.program()
	if running or not program then return end
	local dir = store.allowed() and store.dir() or os.getenv('TEMP') or os.getenv('TMPDIR') or '/tmp'
	status_file = utils.join_path(dir, 'torrent-' .. utils.getpid() .. '.json')
	os.remove(status_file)
	M.status, limit = {}, shares()
	local upload = max(0, floor(A.opt.torrent_upload))
	local this = {upload = upload}
	running, ended = this, nil
	this.job = mp.command_native_async({name = 'subprocess', playback_only = false, capture_stderr = true, capture_stdout = true,
		args = {program, '--status', status_file, '--memory', tostring(limit), '--upload', tostring(upload), '--parent', tostring(utils.getpid())}}, function(ok, r)
		if running ~= this then return end
		running, M.status = nil, {}
		local said = read()
		ended = said and said.error or (not ok or r and r.error_string ~= '') and 'The torrent program could not be started' or 'The torrent program has ended'
		os.remove(status_file)
		if waiting then local w = waiting waiting = nil for _, fn in ipairs(w) do fn(nil, ended) end end
	end)
	waiting = {}
	local since = mp.get_time()
	local function look()
		if running ~= this then return end
		local t = read()
		if t and t.port then
			M.status = t
			local w = waiting
			waiting = nil
			for _, fn in ipairs(w or {}) do fn(true) end
			return
		end
		if mp.get_time() - since > 20 then
			local w = waiting
			waiting = nil
			M.stop()
			for _, fn in ipairs(w or {}) do fn(nil, 'The torrent program does not answer') end
			return
		end
		mp.add_timeout(0.1, look)
	end
	mp.add_timeout(0.05, look)
end
local function ready(fn)
	if running and M.status.port then return fn(true) end
	start()
	if waiting then waiting[#waiting + 1] = fn else fn(nil, ended or 'The torrent program is not there') end
end

local function address(path) return 'http://127.0.0.1:' .. M.status.port .. '/' .. M.status.word .. '/' .. path end
local function plain(why)
	if why:find('could not be read') then return 'The .torrent file is not there' end
	if why:find('nobody who has it') then return 'Nobody who has it answered' end
	if why:find('downloading torrent') or why:find('sending request') then return 'The address of the torrent did not answer' end
	if why:find('bencode') or why:find('parsing') or why:find('deserializ') then return 'That is not a torrent' end
	return why:sub(1, 1):upper() .. why:sub(2)
end
local function ask(path, body, done)
	ready(function(ok, why)
		if not ok then return done and done(nil, why) end
		mp.command_native_async({name = 'subprocess', playback_only = false, capture_stdout = true, capture_stderr = true,
			args = {'curl', '--silent', '--noproxy', '*', '--max-time', '100', '--data-raw', body or '', '--header', 'Content-Type: text/plain', address(path)}}, function(fine, r)
			if not done then return end
			local t = fine and r and r.status == 0 and utils.parse_json(r.stdout)
			if type(t) ~= 'table' then return done(nil, ended or 'The torrent program does not answer') end
			if t.error then msg.warn(t.error) end
			done(not t.error and t or nil, t.error and plain(t.error))
		end)
	end)
end

function M.stop(now)
	if not running then return end
	local this = running
	if M.status.port then ask('quit') end
	running, waiting, M.status, M.open = nil, nil, {}, nil
	if poll then poll:kill() end
	local file = status_file
	mp.add_timeout(now and 0.4 or 3, function() mp.abort_async_command(this.job) os.remove(file) end)
end
mp.register_event('shutdown', function() if status_file then os.remove(status_file) end end)

--[[ What is in a torrent ]]

local known = {} -- by hash: source, name, files, id while the program runs
local function encode(s) return (s:gsub('[%%%?#%c]', function(c) return string.format('%%%02X', c:byte()) end)) end
function M.parts(path)
	local hash, index = (path or ''):match('^torrent://(%x+)/(%d+)/')
	return hash, tonumber(index)
end
function M.now() return M.parts(mp.get_property('path')) end

function M.path_of(t, f) return 'torrent://' .. t.hash .. '/' .. f.index .. '/' .. encode(f.path) end
local function leaf(p) return p:match('[^/]*$') end

local function add(source, done)
	ask('add', source, function(r, why)
		if not r then return done(nil, why) end
		local t = {hash = r.hash, id = r.id, name = r.name, source = source, files = {}}
		for i, f in ipairs(r.files) do t.files[i] = {index = i - 1, path = f.path, size = f.size} end
		-- Short samples beside the film are nothing anybody wants.
		t.videos = {}
		for _, kind in ipairs({'video', 'audio'}) do
			local biggest = 0
			for _, f in ipairs(t.files) do if files.kind(f.path, kind) then biggest = max(biggest, f.size) end end
			for _, f in ipairs(t.files) do
				if files.kind(f.path, kind) and not (f.size < biggest * 0.2 and ('/' .. f.path:lower()):find('[^%a]sample[^%a]')) then t.videos[#t.videos + 1] = f end
			end
			if #t.videos > 0 then break end
		end
		local by = {}
		for _, f in ipairs(t.videos) do by[#by + 1], by[f.path] = f.path, f end
		files.sort(by)
		t.videos = {}
		for i, p in ipairs(by) do t.videos[i] = by[p] end
		known[t.hash] = t
		-- A program that holds two at once would share the memory between them.
		for hash, other in pairs(known) do if hash ~= t.hash and other.id then ask('drop/' .. other.id) other.id = nil end end
		if store.allowed() and A.opt.history and not A.private then
			local db = store.open('torrents')
			db:set(t.hash, {source = source, name = t.name, at = os.time()})
			local list = {}
			for h, v in pairs(db.data) do if type(v) == 'table' then list[#list + 1] = {h, v.at or 0} end end
			table.sort(list, function(a, b) return a[2] > b[2] end)
			for i = 101, #list do db:set(list[i][1], nil) end
		end
		done(t)
	end)
end
-- The torrent an address belongs to, opened again if it has to be.
local function find(hash, done)
	local t = known[hash]
	if t and t.id and running then return done(t) end
	local kept = t or store.allowed() and store.open('torrents'):get(hash) or nil
	local source = kept and kept.source or 'magnet:?xt=urn:btih:' .. hash
	-- The file may have gone since; the hash is enough to find it again.
	if not source:find('^magnet:') and not source:find('^https?://') and not utils.file_info(source) then source = 'magnet:?xt=urn:btih:' .. hash end
	add(source, done)
end

--[[ Opening. mpv waits in the hook until it is clear what to play. ]]

local opening
local force
-- Without a picture there would be no window to choose in.
local function window(on)
	if on and not force and mp.get_property('force-window') == 'no' then force = 'no' mp.set_property('force-window', 'immediate')
	elseif not on and force then mp.set_property('force-window', force) force = nil end
end

local function give_up(hook, why)
	opening = nil
	if why then require('ui/cards').show({key = 'torrent', icon = 'warning', text = why, time = 12, buttons = {{'OK'}}}) end
	-- Something that ends at once, and not a web address that other scripts would try.
	mp.set_property('stream-open-filename', 'memory://')
	hook:cont()
end

-- The whole torrent takes the place of the link in the playlist, and the one that was picked plays.
local function play(hook, t, picked)
	opening = nil
	local at = mp.get_property_number('playlist-pos', -1)
	if at < 0 then return hook:cont() end
	local list = A.opt.torrent_queue and t.videos or {picked}
	local which = 0
	for i, f in ipairs(list) do
		if f == picked then which = i end
		mp.command_native({'loadfile', M.path_of(t, f), 'insert-at', at + i})
	end
	mp.set_property_number('playlist-pos', at + which)
	mp.commandv('playlist-remove', at)
	hook:cont()
end

local function guide(hook, path)
	M.wanted = path
	opening = nil
	window(true)
	mp.add_timeout(0, function() require('ui/menu').open(require('menus/torrent').guide()) end)
	mp.set_property('stream-open-filename', 'memory://')
	hook:cont()
end

local function pick(hook, t)
	if #t.videos == 0 then return give_up(hook, 'There is nothing to play in this torrent') end
	if #t.videos == 1 or A.opt.torrent_pick ~= 'ask' then
		local f = t.videos[1]
		-- Where somebody has watched some of it, the next one.
		if #t.videos > 1 then
			local db = A.opt.history and store.allowed() and store.open('history')
			for i, v in ipairs(t.videos) do
				local e = db and db:get(M.path_of(t, v))
				if e then f = e.done and t.videos[i + 1] or v end
			end
		end
		return play(hook, t, f)
	end
	window(true)
	local chosen = false
	mp.add_timeout(0, function()
		require('ui/menu').open(require('menus/torrent').episodes(t, function(f) chosen = true play(hook, t, f) end, function()
			mp.add_timeout(0, function() if not chosen and opening == hook then give_up(hook) end end)
		end))
	end)
end

local last_say
local function wait_words()
	if not opening then return end
	say('download', opening == 'again' and 'Looking for people who have it' or 'Opening the torrent')
	last_say = mp.add_timeout(1.2, wait_words)
end
local function waits(hook)
	opening = hook
	window(true)
	if last_say then last_say:kill() end
	last_say = mp.add_timeout(0.4, wait_words)
end

function M.load(hook, path)
	path = files.magnet(path) or path
	local hash, index = M.parts(path)
	local private = A.private
	if not M.program() then hook:defer() return guide(hook, path) end
	hook:defer()
	waits(hook)
	if not hash then
		if not path:find('^%a[%w+.-]*:') or path:find('^%a:[/\\]') then path = mp.command_native({'normalize-path', path}) or path end
		return add(path, function(t, why)
			if opening ~= hook then return hook:cont() end
			if not t then return give_up(hook, why) end
			pick(hook, t)
		end)
	end
	find(hash, function(t, why)
		if opening ~= hook then return hook:cont() end
		if not t then return give_up(hook, why) end
		opening = nil
		A.private = private
		require('lib/link').hush()
		local f = t.files[index + 1]
		if not f then return give_up(hook, 'That file is not in the torrent') end
		if not M.open or M.open.torrent ~= t then M.numbers = nil end
		M.open = {torrent = t, file = f}
		local _, ahead, behind = shares()
		for k, v in pairs({ytdl = 'no', cache = 'yes', ['cache-secs'] = '120', ['demuxer-max-bytes'] = ahead .. 'MiB', ['demuxer-max-back-bytes'] = behind .. 'MiB', ['network-timeout'] = '3600',
			['demuxer-readahead-secs'] = '120', ['cache-pause-wait'] = '2'}) do mp.set_property('file-local-options/' .. k, v) end
		mp.set_property('stream-open-filename', address(t.id .. '/' .. index .. '/' .. require('lib/web').escape(leaf(f.path))))
		hook:cont()
	end)
end
mp.register_event('end-file', function(e) if opening and e.reason ~= 'redirect' then local was = opening opening = nil if type(was) == 'table' then pcall(was.cont, was) end end end)

--[[ While it plays ]]

-- Subtitles that lie beside it: of the same name, or for the same episode in a folder of their own.
local languages = {english = 'en', arabic = 'ar', french = 'fr', german = 'de', spanish = 'es', italian = 'it', portuguese = 'pt', russian = 'ru', japanese = 'ja', korean = 'ko', chinese = 'zh', dutch = 'nl', polish = 'pl', turkish = 'tr'}
local function stem(p) return leaf(p):gsub('%.[^.]+$', ''):lower() end
local function numbers(p)
	local s, e = p:lower():match('s(%d+)[%s._-]*e(%d+)')
	if not s then s, e = p:lower():match('[^%d](%d%d?)x(%d%d%d?)[^%d]') end
	return s and tonumber(s) .. 'x' .. tonumber(e)
end
function M.subtitles(t, f)
	local out, own, episode = {}, stem(f.path), numbers(f.path)
	for _, s in ipairs(t.files) do
		if files.kind(s.path, 'sub') and not s.path:lower():find('%.txt$') and not s.path:lower():find('%.lrc$') and s.size < 50 * 1048576 then
			local p = stem(s.path)
			local folder = ('/' .. s.path:lower()):match('([^/]*)/[^/]*$') or ''
			local same = p:sub(1, #own) == own
			if same or #t.videos == 1 or folder == own or episode and numbers(s.path) == episode then
				local rest = same and p:sub(#own + 1) or p
				local lang
				for word in rest:gmatch('%a+') do lang = languages[word] or (same and (#word == 2 or #word == 3) and word ~= 'sdh' and word ~= 'cc' and word) or lang end
				out[#out + 1] = {file = s, lang = lang, same = same}
			end
		end
	end
	return out
end

local function ours(path) return M.parts(path) ~= nil end
local warmed
local function look()
	local t = running and read()
	if t then M.status = t end
	local open = M.open
	if not open then return end
	for _, v in ipairs(M.status.torrents or {}) do if v.id == open.torrent.id then M.numbers = v end end
	-- The next one, when this one is nearly over and there is nothing left to fetch for it.
	local d, pos = A.p.duration, A.position()
	local at = mp.get_property_number('playlist-pos', -1)
	if A.opt.torrent_next and d and pos and d - pos < max(120, d * 0.1) then
		local hash, index = M.parts(mp.get_property('playlist/' .. (at + 1) .. '/filename'))
		local key = hash and hash .. index
		if key and key ~= warmed and hash == open.torrent.hash then warmed = key ask('warm/' .. open.torrent.id .. '/' .. index) end
	end
	if M.shown() then A.request() end
end

mp.register_event('file-loaded', function()
	window(false)
	if not ours(mp.get_property('path')) then return end
	warmed = nil
	local open = M.open
	if not open then return end
	if not poll then poll = mp.add_periodic_timer(1, look) else poll:resume() end
	look()
	-- Two minutes ahead and half a minute behind, as far as the memory goes.
	local d = mp.get_property_number('duration')
	local most, auto = memory()
	if auto and d and d > 0 then
		local second = open.file.size / d
		local _, ahead, behind = shares()
		mp.set_property('file-local-options/demuxer-max-bytes', max(32, min(ahead, math.ceil(second * 130 / 1048576))) .. 'MiB')
		mp.set_property('file-local-options/demuxer-max-back-bytes', max(8, min(behind, math.ceil(second * 30 / 1048576))) .. 'MiB')
		limit = max(64, min(floor(most * 0.35), math.ceil(second * 60 / 1048576)))
		ask('set', 'memory ' .. limit)
	end
	if A.opt.torrent_subs then
		local path, have = mp.get_property('path'), false
		for _, tr in ipairs(mp.get_property_native('track-list') or {}) do if tr.type == 'sub' then have = true end end
		for _, s in ipairs(M.subtitles(open.torrent, open.file)) do
			if mp.get_property('path') ~= path then return end
			local how = not have and s.same and 'select' or 'auto'
			if how == 'select' then have = true end
			local args = {'sub-add', address(open.torrent.id .. '/' .. s.file.index .. '/' .. require('lib/web').escape(leaf(s.file.path))), how, leaf(s.file.path)}
			if s.lang then args[5] = s.lang end
			mp.command_native_async(args, function() end)
		end
	end
end)
mp.register_event('end-file', function()
	if not running then return end
	if poll then poll:stop() end
	-- Another episode may be next. If not, nobody needs the program any more.
	mp.add_timeout(8, function()
		if running and not opening and not ours(mp.get_property('path')) and not files.is_torrent(mp.get_property('path')) then M.open = nil M.stop() end
	end)
end)

-- A setting was changed while it runs.
function M.changed()
	if not running or not M.status.port then return end
	local upload = floor(A.opt.torrent_upload)
	if upload > 0 and running.upload > 0 and upload ~= running.upload then running.upload = upload ask('set', 'upload ' .. upload) end
end

--[[ Numbers ]]

function M.size(b)
	if b >= 1073741824 then return string.format('%.1f GB', b / 1073741824) end
	if b >= 10485760 then return string.format('%d MB', b / 1048576 + 0.5) end
	if b >= 1048576 then return string.format('%.1f MB', b / 1048576) end
	return string.format('%d KB', b / 1024 + 0.5)
end
-- Seconds that are here already: what mpv has, and what the program has beyond it.
function M.ahead()
	local c = mp.get_property_native('demuxer-cache-state') or {}
	local s, d = c['cache-duration'] or 0, A.p.duration
	local n = M.numbers
	if n and n.ahead and d and d > 0 and M.open then s = s + n.ahead / (M.open.file.size / d) end
	return max(0, min(s, d and A.position() and d - A.position() or s))
end
function M.words()
	local n = M.numbers
	if not n then return 'Looking for people who have it' end
	local s = M.ahead()
	return string.format('%s/s   %d %s   %s ready', M.size(n.down or 0), n.peers or 0, n.peers == 1 and 'person' or 'people',
		s >= 60 and string.format('%d min', s / 60 + 0.5) or string.format('%d s', s))
end
local seen = require('lib/motion').new(0)
function M.draw()
	local motion, draw = require('lib/motion'), require('lib/draw')
	local on = M.shown() and 1 or 0
	if seen.to ~= on then motion.go(seen, on, 'fade') end
	if seen.x < 0.01 then return end
	local s, top = A.s, require('ui/top')
	draw.words(18 * s, 18 * s + 50 * s * max(0, min(1, top.title.show.x)), 7, 14 * s, M.words(), 'FFFFFF', 0.92 * seen.x)
end
function M.shown()
	if not M.open or not A.p.loaded then return false end
	local o = A.opt.torrent_numbers
	return o == 'always' or o == 'controls' and require('ui/bar').on or o ~= 'off' and A.buffering or false
end

return M
