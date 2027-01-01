-- Everything that is asked of the web goes through here: in the background, with a limit on time, never twice for the
-- same thing, and only after the person has said yes to that kind of question.
local mp = require('mp')
local utils = require('mp.utils')
local A = require('lib/app')
local store = require('lib/store')
local M = {}

function M.escape(s) return (tostring(s):gsub('[^%w%-%._~]', function(c) return string.format('%%%02X', c:byte()) end)) end

-- Calls done(body, error, code). `args` go to curl as they are.
function M.fetch(args, done)
	local all = {'curl', '--silent', '--show-error', '--location', '--max-time', '15', '--proto', '=https', '--proto-redir', '=https', '--max-filesize', '16777216',
		'--header', 'User-Agent: mpv-aura-osd v' .. A.version .. ' (https://github.com/Sirye8/mpv-aura-osd)', '--write-out', '\n%{http_code}'}
	for _, a in ipairs(args) do all[#all + 1] = a end
	return mp.command_native_async({name = 'subprocess', args = all, playback_only = false, capture_stdout = true, capture_stderr = true, capture_size = 16 * 1024 * 1024}, function(ok, r)
		if not ok or not r or r.killed_by_us then return done(nil, 'curl could not be started') end
		if r.status ~= 0 then return done(nil, (r.stderr or ''):match('curl: %(%d+%) ([^\r\n]+)') or 'No connection') end
		local body, code = r.stdout:match('^(.*)\n(%d+)%s*$')
		code = tonumber(code)
		done(body, code ~= 200 and 'The site answered ' .. tostring(code) or nil, code)
	end)
end

-- JSON, kept for `days`. A site that has nothing (404) is an answer too, `false`; no connection is not.
function M.json(url, days, done, data)
	local cache = store.open('web')
	local key = data and url .. ' ' .. data or url
	local was = cache:get(key)
	if was and was[1] > os.time() then return done(was[2]) end
	local args = {'--header', 'Accept: application/json'}
	if data then for _, a in ipairs({'--header', 'Content-Type: application/json', '--data', data}) do args[#args + 1] = a end end
	args[#args + 1] = url
	M.fetch(args, function(body, why, code)
		local t = not why and utils.parse_json(body)
		if type(t) ~= 'table' then
			if code ~= 404 then return done(nil, why or 'The answer made no sense') end
			t = false
		end
		-- What has run out makes room.
		for k, v in pairs(cache.data) do if type(v) ~= 'table' or v[1] < os.time() then cache:set(k, nil) end end
		-- Nothing found today can be there tomorrow.
		cache:set(key, {os.time() + (t and days or 1) * 86400, t})
		done(t)
	end)
end

local words = {
	web_skips = 'Look up skip times on the web?', web_sponsors = 'Look up sponsors in YouTube videos?',
	web_lyrics = 'Look up lyrics on the web?', web_replayed = 'Show the most replayed parts of YouTube videos?',
}
local asked = {}
-- Runs fn when this kind of question is fine. The first time, a card asks; no answer means asking again another day.
function M.may(kind, fn)
	local v = A.opt[kind]
	if v == 'yes' then return fn() end
	if v ~= 'ask' or asked[kind] then return end
	asked[kind] = true
	local function answer(yes) return function()
		require('lib/config').set(kind, yes and 'yes' or 'no')
		if yes then fn() end
	end end
	require('ui/cards').show({key = kind, icon = 'globe', text = words[kind], time = 20, buttons = {{'Yes', answer(true), true}, {'No', answer(false)}}})
end

return M
