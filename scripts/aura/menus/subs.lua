-- Finds subtitles on OpenSubtitles.com. Needs curl, which Windows, macOS and nearly every Linux come with.
local mp = require('mp')
local utils = require('mp.utils')
local A = require('lib/app')
local files = require('lib/files')
local store = require('lib/store')
local config = require('lib/config')
local menu = require('ui/menu')
local M = {}
local KEY = '' -- mpv-aura-osd's own key. People can use theirs with opensubtitles_key.
local BASE = 'https://api.opensubtitles.com/api/v1'

local function key() return A.opt.opensubtitles_key ~= '' and A.opt.opensubtitles_key or KEY end

local function escape(s) return (s:lower():gsub('[^%w%-%._~]', function(c) return string.format('%%%02X', c:byte()) end)) end

-- Calls done(body, error).
local function fetch(args, done)
	local all = {'curl', '--silent', '--show-error', '--location', '--max-time', '20', '--proto', '=https', '--proto-redir', '=https', '--write-out', '\n%{http_code}'}
	for _, a in ipairs(args) do all[#all + 1] = a end
	return mp.command_native_async({name = 'subprocess', args = all, playback_only = false, capture_stdout = true, capture_stderr = true, capture_size = 16 * 1024 * 1024}, function(ok, r)
		if not ok or not r or r.killed_by_us then return done(nil, 'curl could not be started') end
		if r.status ~= 0 then return done(nil, (r.stderr or ''):match('curl: %(%d+%) ([^\r\n]+)') or 'No connection') end
		local body, code = r.stdout:match('^(.*)\n(%d+)%s*$')
		done(body, tonumber(code) ~= 200 and 'The site answered ' .. tostring(code) or nil, tonumber(code))
	end)
end
local asked = 0
local function api(args, done)
	-- mpv writes the words a program is started with into its log, and people share those. So the key goes in a file.
	asked = asked + 1
	local dir = store.allowed() and store.dir() or os.getenv('TEMP') or os.getenv('TMPDIR') or '/tmp'
	local secret = utils.join_path(dir, string.format('ask-%d-%d.txt', utils.getpid(), asked))
	local f = io.open(secret, 'wb')
	if not f then return done(nil, 'Nothing could be written to ' .. dir) end
	f:write('Api-Key: ', (key():gsub('[%c%s]', '')), '\n')
	f:close()
	local all = {'--header', '@' .. secret, '--header', 'User-Agent: mpv-aura-osd v' .. A.version, '--header', 'Accept: application/json'}
	for _, a in ipairs(args) do all[#all + 1] = a end
	return fetch(all, function(body, why, code)
		os.remove(secret)
		local json = body and utils.parse_json(body)
		if why then
			if code == 401 or code == 403 then why = 'The key was not accepted'
			elseif code == 406 then why = 'No downloads left for today'
			elseif code == 429 then why = 'Too many requests, try again in a moment' end
			return done(nil, why, code == 401 or code == 403)
		end
		if type(json) ~= 'table' then return done(nil, 'The answer made no sense') end
		done(json)
	end)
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

function M.download(id, language, done)
	api({'--request', 'POST', '--header', 'Content-Type: application/json', '--data', utils.format_json({file_id = id}), BASE .. '/download'}, function(json, why)
		if not json or type(json.link) ~= 'string' or not json.link:find('^https://') then return done(nil, why or json and json.message or 'No link came back') end
		local to = save_to(json.file_name, language)
		fetch({'--output', to, json.link}, function(_, bad)
			if bad then os.remove(to) return done(nil, bad) end
			done(to, nil, json.remaining)
		end)
	end)
end

-- The key and the languages, also on a page of the settings.
function M.setup(title)
	return {title = title or 'OpenSubtitles', width = 420, search = false, build = function()
		local mine = A.opt.opensubtitles_key ~= ''
		local items = {
			{title = mine and 'Your key is saved' or 'This needs a free key from OpenSubtitles.com', heading = true},
			{title = 'Get one in the browser', icon = 'open_new', run = function() files.browse('https://www.opensubtitles.com/en/consumers') end},
			{title = mine and 'Paste another from the clipboard' or 'Paste it from the clipboard', icon = 'paste', keep_open = true, run = function()
				local s = menu.clipboard():match('^%s*(.-)%s*$')
				if not s:match('^%w+$') or #s < 20 then say('warning', 'That doesn\'t look like a key') return end
				config.set('opensubtitles_key', s)
				menu.close()
				say('check', 'Key saved')
			end},
		}
		if mine then
			items[#items + 1] = {title = 'Remove the key', icon = 'remove', keep_open = true, run = function() config.set('opensubtitles_key', '') menu.refresh() say('check', 'Key removed') end}
		end
		items[#items].separator = true
		items[#items + 1] = {title = 'Languages to look for', icon = 'subtitles', hint = M.languages(), run = function()
			require('menus/init').ask_text('Languages, like en,ar', A.opt.subtitle_languages ~= '' and A.opt.subtitle_languages or M.languages(), function(t) config.set('subtitle_languages', t) end)
		end}
		return items
	end}
end

function M.menu()
	if key() == '' then return M.setup('Find subtitles') end
	local data = {title = 'Find subtitles', type = 'download-subtitles', search = 'always', placeholder = 'Title', width = 560, on_enter = true, foot = 'Languages: ' .. M.languages(), stays = true}
	local path = files.current()
	local hash = path and not files.is_url(path) and M.hash(path) or nil
	local shown, turn = {}, 0
	local function get(query, number)
		turn = turn + 1
		local mine = turn
		if number == 1 then shown = {} else shown[#shown] = nil end
		local wait = {title = 'Searching', icon = 'search', selectable = false}
		shown[#shown + 1] = wait
		menu.fill(data, shown, number > 1)
		local url = BASE .. '/subtitles?languages=' .. escape(M.languages()):gsub('%%2C', ','):lower()
		if hash then url = url .. '&moviehash=' .. hash end
		if number > 1 then url = url .. '&page=' .. number end
		if query ~= '' then url = url .. '&query=' .. escape(query) end
		api({url}, function(json, why, refused)
			if mine ~= turn then return end
			shown[#shown] = nil
			if not json then
				shown[#shown + 1] = {title = why, icon = 'warning', selectable = false}
				if refused then shown[#shown + 1] = {title = 'Use another key', icon = 'paste', open = function() return M.setup() end} end
				shown[#shown + 1] = {title = 'Try again', icon = 'reset', keep_open = true, run = function() shown[#shown] = nil get(query, number) end}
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
						M.download(file.file_id, a.language, function(to, bad, left)
							if not to then say('warning', bad) return end
							A.run('sub-add', to)
							say('check', 'Subtitles added', left and left .. ' left today' or nil)
						end)
					end}
				end
			end
			if (json.total_pages or 1) > number then
				shown[#shown + 1] = {title = 'More', icon = 'chevron_down', keep_open = true, run = function() get(query, number + 1) end}
			end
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
