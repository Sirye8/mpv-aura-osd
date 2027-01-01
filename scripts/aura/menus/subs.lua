-- Finds subtitles on OpenSubtitles.com. Needs curl, which Windows, macOS and nearly every Linux come with.
local mp = require('mp')
local utils = require('mp.utils')
local A = require('lib/app')
local files = require('lib/files')
local store = require('lib/store')
local config = require('lib/config')
local vault = require('lib/vault')
local menu = require('ui/menu')
local M = {}
-- The key of mpv-aura-osd. The workflow for releases writes the file, so it is not in the repository.
local found, KEY = pcall(require, 'lib/key')
if not found or type(KEY) ~= 'string' then KEY = '' end
local HOST, VIP = 'api.opensubtitles.com', 'vip-api.opensubtitles.com'
local SITE = 'https://www.opensubtitles.com/en'

local function key() return A.opt.opensubtitles_key ~= '' and A.opt.opensubtitles_key or KEY end

-- Who is signed in. The site gives a pass for a day. The password is only kept for those who want to stay signed in.
local function account()
	local a = store.open('account').data
	return a.pass and (a.ends or 0) > os.time() and a or nil
end
local function forget() local s = store.open('account') s:set('pass', nil) s:flush() end
-- With a password that is kept, a new pass is fetched when it is needed.
local function person() return account() or vault.has() and store.open('account'):get('name') and store.open('account').data or nil end
function M.who() local a = person() return a and a.name end
local function base() local a = account() return 'https://' .. (a and a.host == VIP and VIP or HOST) .. '/api/v1' end

local function escape(s) return (s:lower():gsub('[^%w%-%._~]', function(c) return string.format('%%%02X', c:byte()) end)) end

-- Calls done(body, error).
local function fetch(args, done, words)
	local all = {'curl', '--silent', '--show-error', '--location', '--max-time', '20', '--proto', '=https', '--proto-redir', '=https', '--write-out', '\n%{http_code}'}
	for _, a in ipairs(args) do all[#all + 1] = a end
	return mp.command_native_async({name = 'subprocess', args = all, playback_only = false, stdin_data = words, capture_stdout = true, capture_stderr = true, capture_size = 16 * 1024 * 1024}, function(ok, r)
		if not ok or not r or r.killed_by_us then return done(nil, 'curl could not be started') end
		if r.status ~= 0 then return done(nil, (r.stderr or ''):match('curl: %(%d+%) ([^\r\n]+)') or 'No connection') end
		local body, code = r.stdout:match('^(.*)\n(%d+)%s*$')
		done(body, tonumber(code) ~= 200 and 'The site answered ' .. tostring(code) or nil, tonumber(code))
	end)
end
local asked, lying = 0, {}
local function gone(path) if path then os.remove(path) lying[path] = nil end end
mp.register_event('shutdown', function() for path in pairs(lying) do os.remove(path) end end)

-- Calls done(json, error, code). `body` is sent along, `alone` leaves out who is signed in.
local function api(path, body, done, alone, method)
	-- mpv writes the words a program is started with into its log, and people share those. So keys, passes and passwords
	-- take another way: straight into curl, or through a file on Windows, where mpv can't do that.
	local a = not alone and account()
	local function line(what, v) return what .. ' = "' .. v:gsub('[\\"]', '\\%0') .. '"\n' end
	local words = line('header', 'Api-Key: ' .. key():gsub('[%c%s]', ''))
	if a then words = words .. line('header', 'Authorization: Bearer ' .. a.pass) end
	if body then words = words .. line('header', 'Content-Type: application/json') .. line('data-binary', utils.format_json(body)) end
	local secret
	if files.windows then
		asked = asked + 1
		local dir = store.allowed() and store.dir() or os.getenv('TEMP')
		secret = utils.join_path(dir, string.format('ask-%d-%d.txt', utils.getpid(), asked))
		local f = io.open(secret, 'wb')
		if not f then return done(nil, 'Nothing could be written to ' .. dir) end
		lying[secret] = true
		f:write(words)
		f:close()
	end
	return fetch({'--config', secret or '-', '--request', method or body and 'POST' or 'GET', '--header', 'User-Agent: mpv-aura-osd v' .. A.version, '--header', 'Accept: application/json', (alone and 'https://' .. HOST .. '/api/v1' or base()) .. path}, function(text, why, code)
		gone(secret)
		local json = text and utils.parse_json(text)
		if why then
			if code == 401 and a then
				forget()
				why = 'You were signed out. Try again'
			elseif code == 401 or code == 403 then why = 'The key was not accepted'
			elseif code == 406 then why = 'No downloads left for today'
			elseif code == 429 then why = 'Too many requests, try again in a moment' end
			return done(nil, why, code)
		end
		if type(json) ~= 'table' then return done(nil, 'The answer made no sense') end
		done(json)
	end, not secret and words or nil)
end

-- The sum OpenSubtitles knows files by: the size and the first and last 64 KiB as 64-bit numbers.
function M.hash(path)
	local f = io.open(path, 'rb')
	if not f then return nil end
	local size = f:seek('end')
	if not size or size < 131072 then f:close() return nil end
	local lo, hi = size % 4294967296, math.floor(size / 4294967296)
	for _, at in ipairs({0, size - 65536}) do
		f:seek('set', at)
		local d = f:read(65536)
		if not d or #d < 65536 then f:close() return nil end
		for i = 1, 65536, 8 do
			local a, b, c, e, g, h, j, k = d:byte(i, i + 7)
			lo = lo + a + b * 256 + c * 65536 + e * 16777216
			hi = hi + g + h * 256 + j * 65536 + k * 16777216
			if lo >= 4294967296 then lo = lo - 4294967296 hi = hi + 1 end
			hi = hi % 4294967296
		end
	end
	f:close()
	return string.format('%04x%04x%04x%04x', math.floor(hi / 65536), hi % 65536, math.floor(lo / 65536), lo % 65536)
end

-- mpv takes codes of three letters as well, the site only those of two.
local short = {eng = 'en', ara = 'ar', fre = 'fr', fra = 'fr', ger = 'de', deu = 'de', spa = 'es', ita = 'it', por = 'pt-pt', rus = 'ru', jpn = 'ja', kor = 'ko', chi = 'zh-cn', zho = 'zh-cn',
	tur = 'tr', pol = 'pl', dut = 'nl', nld = 'nl', swe = 'sv', nor = 'no', dan = 'da', fin = 'fi', gre = 'el', ell = 'el', heb = 'he', hin = 'hi', hun = 'hu', cze = 'cs', ces = 'cs',
	rum = 'ro', ron = 'ro', ukr = 'uk', vie = 'vi', tha = 'th', ind = 'id', per = 'fa', fas = 'fa', bul = 'bg', hrv = 'hr', srp = 'sr', slv = 'sl', slo = 'sk', slk = 'sk', pt = 'pt-pt', zh = 'zh-cn'}
function M.languages()
	local out, seen = {}, {}
	local from = A.opt.subtitle_languages ~= '' and A.opt.subtitle_languages or table.concat(mp.get_property_native('slang') or {}, ',')
	for l in from:lower():gmatch('[%a%-]+') do
		l = short[l] or l
		if (#l == 2 or l:find('^%a%a%-%a%a$')) and not seen[l] then seen[l] = true out[#out + 1] = l end
	end
	if #out == 0 then out[1] = 'en' end
	table.sort(out)
	return table.concat(out, ',')
end

local function safe(name) return (name:gsub('[%c<>:"/\\|?*]', '_'):gsub('[%. ]+$', '')) end

local function save_to(name, language)
	local path = files.current()
	local dir, stem
	if path and not files.is_url(path) then
		dir, stem = files.split(path)
		stem = stem:gsub('%.[^.]+$', '')
	else
		dir = mp.command_native({'expand-path', '~~home/subtitles'})
		stem = safe(mp.get_property('media-title', 'subtitles'))
		mp.command_native({name = 'subprocess', playback_only = false, capture_stdout = true, capture_stderr = true, args = files.windows and {'cmd', '/c', 'mkdir', (dir:gsub('/', '\\'))} or {'mkdir', '-p', dir}})
	end
	-- Only ever a file of subtitles, whatever the site calls it.
	local ending = files.kind(name or '', 'sub') and name:match('%.(%w+)$') or 'srt'
	local base = files.join(dir, stem .. '.' .. safe(language or 'sub'))
	local to, n = base .. '.' .. ending, 1
	-- What is there already stays.
	while utils.file_info(to) do n = n + 1 to = base .. '.' .. n .. '.' .. ending end
	return to
end

local function say(...) require('menus/init').say(...) end

--[[ Signing in ]]

-- How it went, on the page while that is open, as messages are out of sight behind a menu.
local news
local function tell(icon, s, more)
	if not menu.on then return say(icon, s, more) end
	news = s
	menu.refresh()
end
-- Calls done(nil) once signed in, done(why, whether it was refused) otherwise.
local function login(name, password, done)
	api('/login', {username = name, password = password}, function(json, why, code)
		if not json or type(json.token) ~= 'string' or json.token:find('[%c%s]') then
			return done(code == 401 and 'The name or the password is wrong' or why or 'Signing in did not work', code == 401)
		end
		local s, user = store.open('account'), type(json.user) == 'table' and json.user or {}
		for k, v in pairs({name = name, pass = json.token, host = json.base_url == VIP and VIP or HOST, ends = os.time() + 23 * 3600, daily = tonumber(user.allowed_downloads) or 0}) do s:set(k, v) end
		s:flush()
		done()
	end, true)
end
local function sign_in(name, password)
	tell('globe', 'Signing in...')
	login(name, password, function(why)
		if why then return tell('warning', why) end
		news = nil
		require('ui/cards').hide('subs-more')
		local function signed()
			if menu.on then return menu.refresh() end
			local daily = store.open('account'):get('daily')
			say('check', 'Signed in', daily > 0 and daily .. ' downloads a day' or nil)
		end
		if not A.opt.stay_signed_in then vault.drop() return signed() end
		vault.keep(password, function(ok)
			if not ok then news = 'The password could not be saved' end
			signed()
		end)
	end)
end
-- Signs in again with the password that was kept, and goes on either way. A password that is refused is forgotten, as
-- the site doesn't want it again and again.
local function renew(go)
	local name = store.open('account'):get('name')
	if account() or not name or not vault.has() then return go() end
	vault.read(function(password)
		if not password then vault.drop() return go() end
		login(name, password, function(_, refused)
			if refused then vault.drop() end
			go()
		end)
	end)
end

local function get_file(id, language, done, again)
	local was = account()
	api('/download', {file_id = id}, function(json, why, code)
		-- The site can end a pass before its day is over.
		if code == 401 and was and not again and vault.has() then return renew(function() get_file(id, language, done, true) end) end
		if not json or type(json.link) ~= 'string' or not json.link:find('^https://') then return done(nil, why or json and json.message or 'No link came back', nil, code == 406) end
		local to = save_to(json.file_name, language)
		fetch({'--output', to, json.link}, function(_, bad)
			if bad then os.remove(to) return done(nil, bad) end
			done(to, nil, json.remaining)
		end)
	end)
end

function M.download(id, language, done) renew(function() get_file(id, language, done) end) end

local function ask_password(name)
	require('menus/init').ask_text('Password', '', function(t) sign_in(name, t) end, {button = 'Sign in', secret = true, field_icon = 'person',
		help = A.opt.stay_signed_in and 'Goes only to OpenSubtitles.com and is kept on this computer' or 'Goes only to OpenSubtitles.com and is not kept'})
end
local function ask_name()
	local name = store.open('account'):get('name') or ''
	require('menus/init').ask_text('User name on OpenSubtitles.com', name, function(t) name = t end, {button = 'Next', field_icon = 'person', icon = 'chevron_right', after = function() ask_password(name) end})
end

local function credit(data)
	data.foot, data.foot_run = 'Subtitles provided by OpenSubtitles.com', function() files.browse('https://www.opensubtitles.com') end
	return data
end

-- Who is signed in and the languages. In the settings and below what was found.
local function choices()
	return {title = 'Languages to look for', icon = 'globe', hint = M.languages():upper():gsub(',', ', '), keep_open = true, run = function()
		require('menus/init').ask_text('Languages, like en,ar', A.opt.subtitle_languages ~= '' and A.opt.subtitle_languages or M.languages(), function(t) config.set('subtitle_languages', t) end)
	end}
end
local function stay()
	return {title = 'Stay signed in', icon = 'pin', kind = 'toggle', help = files.windows and 'Keeps your password on this computer, encrypted by Windows' or 'Keeps your password in a file that only you can open',
		get = function() return A.opt.stay_signed_in end, set = function(v)
			config.set('stay_signed_in', v)
			if not v then vault.drop() menu.refresh()
			elseif account() and not vault.has() then ask_password(account().name) end
		end}
end
function M.setup()
	news = nil
	return credit({title = 'OpenSubtitles', width = 420, search = false, build = function()
		local a = person()
		if a then return {
			{title = news or 'Signed in as ' .. a.name .. ((a.daily or 0) > 0 and ', ' .. a.daily .. ' downloads a day' or ''), heading = true},
			{title = 'Sign out', icon = 'close', keep_open = true, run = function()
				if account() then api('/logout', nil, function() end, false, 'DELETE') end
				forget()
				vault.drop()
				news = nil
				menu.refresh()
			end},
			stay(),
			choices(),
		} end
		return {
			{title = news or 'A few downloads a day, more with a free account', heading = true},
			{title = 'Sign in', icon = 'person', keep_open = true, help = 'For more downloads a day', run = ask_name},
			stay(),
			{title = 'Make an account in the browser', icon = 'open_new', separator = true, run = function() files.browse(SITE .. '/users/sign_up') end},
			choices(),
		}
	end})
end

function M.menu()
	if key() == '' then
		return {title = 'Find subtitles', width = 420, search = false, items = {
			{title = 'This copy came without a key for OpenSubtitles.com', heading = true},
			{title = 'Get a release, they have one', icon = 'open_new', run = function() files.browse('https://github.com/Sirye8/mpv-aura-osd/releases/latest') end},
		}}
	end
	local data = {title = 'Find subtitles', type = 'download-subtitles', search = 'always', placeholder = 'Title', width = 560, on_enter = true, foot_side = M.languages():upper():gsub(',', ', '), stays = true}
	credit(data)
	local path = files.current()
	local hash = path and not files.is_url(path) and M.hash(path) or nil
	local shown, turn, found = {}, 0, 0
	local function get(query, number)
		turn = turn + 1
		local mine = turn
		if number == 1 then shown, found = {}, 0 else for i = #shown, found + 1, -1 do shown[i] = nil end end
		local wait = {title = 'Searching', icon = 'search', selectable = false}
		shown[#shown + 1] = wait
		menu.fill(data, shown, number > 1)
		local url = '/subtitles?languages=' .. escape(M.languages()):gsub('%%2C', ','):lower()
		if hash then url = url .. '&moviehash=' .. hash end
		if number > 1 then url = url .. '&page=' .. number end
		if query ~= '' then url = url .. '&query=' .. escape(query) end
		api(url, nil, function(json, why)
			if mine ~= turn then return end
			shown[#shown] = nil
			if not json then
				shown[#shown + 1] = {title = why, icon = 'warning', selectable = false}
				shown[#shown + 1] = {title = 'Try again', icon = 'reset', keep_open = true, run = function() get(query, number) end}
				return menu.fill(data, shown, number > 1)
			end
			for _, e in ipairs(json.data or {}) do
				local a = e.attributes or {}
				local file = a.files and a.files[1]
				if file and file.file_id then
					local h = {(a.language or ''):upper()}
					if a.moviehash_match then h[#h + 1] = 'Same file' end
					if a.hearing_impaired then h[#h + 1] = 'SDH' end
					if a.foreign_parts_only then h[#h + 1] = 'Foreign parts' end
					if a.ai_translated or a.machine_translated then h[#h + 1] = 'Machine' end
					if a.download_count then h[#h + 1] = a.download_count .. ' ↓' end
					shown[#shown + 1] = {title = a.release and a.release ~= '' and a.release or file.file_name or 'Subtitles', hint = table.concat(h, ' · '), icon = 'subtitles', value = file.file_id, run = function()
						say('download', 'Getting subtitles')
						M.download(file.file_id, a.language, function(to, bad, left, used_up)
							if used_up and not account() then
								return require('ui/cards').show({key = 'subs-more', icon = 'subtitles', text = 'No downloads left for today', time = 20, buttons = {{'Sign in for more', function() menu.open(M.setup()) end, true}}})
							end
							if not to then say('warning', bad) return end
							A.run('sub-add', to)
							say('check', 'Subtitles added', left and left .. ' left today' or nil)
						end)
					end}
				end
			end
			found = #shown
			if found == 0 then shown[1] = {title = 'Nothing found', icon = 'search', selectable = false} end
			if (json.total_pages or 1) > number then
				shown[#shown + 1] = {title = 'More', icon = 'chevron_down', keep_open = true, run = function() get(query, number + 1) end}
			end
			shown[#shown].separator = true
			shown[#shown + 1] = {title = 'Account and languages', icon = 'person', hint = M.who() or 'Not signed in', open = M.setup}
			menu.fill(data, shown, number > 1)
		end)
	end
	data.items = {}
	data.empty = 'Type a title and press Enter'
	data.on_search = function(q) if q ~= '' or hash then get(q, 1) end end
	-- Start with what is playing.
	local title = path and files.stem(path) or ''
	data.query = title:gsub('%b[]', ' '):gsub('[._]', ' '):gsub('%s+', ' '):gsub('^ ', ''):gsub(' $', '')
	if data.query ~= '' then mp.add_timeout(0, function() if menu.holds(data) then get(data.query, 1) end end) end
	return data
end

return M
