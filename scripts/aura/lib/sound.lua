-- How loud each pitch of the song is, for the visualizers. A copy of the sound is read by ffmpeg half a minute at a
-- time and taken apart here, so what is heard is never touched, and the picture is always in time, also after a jump.
-- A stream can't be read twice. For one, a filter of mpv that only measures is put behind those that are there.
local mp = require('mp')
local A = require('lib/app')
local files = require('lib/files')
local ok, ffi = pcall(require, 'ffi')
local M = {BANDS = 48, on = false}
local BANDS, RATE, N, HOP, LONG = M.BANDS, 22050, 2048, 367.5, 30 -- 60 a second
local PER = RATE / HOP
local sin, cos, floor, max, min = math.sin, math.cos, math.floor, math.max, math.min

local re, im, window, swap, wr, wi, edges
local function prepare()
	if re then return end
	re, im, window, wr, wi = ffi.new('double[?]', N), ffi.new('double[?]', N), ffi.new('double[?]', N), ffi.new('double[?]', N / 2), ffi.new('double[?]', N / 2)
	swap, edges = ffi.new('int[?]', N), ffi.new('int[?]', BANDS + 1)
	local bits = 11
	for i = 0, N - 1 do
		window[i] = 0.5 - 0.5 * cos(2 * math.pi * i / (N - 1))
		local r, v = 0, i
		for _ = 1, bits do r = r * 2 + v % 2 v = floor(v / 2) end
		swap[i] = r
	end
	for i = 0, N / 2 - 1 do wr[i], wi[i] = cos(2 * math.pi * i / N), -sin(2 * math.pi * i / N) end
	local last = 3
	for i = 0, BANDS do
		last = max(i > 0 and last + 1 or 0, floor(38 * (10500 / 38) ^ (i / BANDS) * N / RATE + 0.5))
		edges[i] = last
	end
end

-- One moment: N samples from `at`, into BANDS bytes.
local function moment(pcm, count, at, out, to)
	for i = 0, N - 1 do
		local j = at + i
		re[swap[i]] = j >= 0 and j < count and pcm[j] * window[i] or 0
	end
	ffi.fill(im, N * 8)
	local half = 1
	while half < N do
		local step = N / (half * 2)
		for k = 0, half - 1 do
			local cr, ci = wr[k * step], wi[k * step]
			for i = k, N - 1, half * 2 do
				local j = i + half
				local tr, ti = re[j] * cr - im[j] * ci, re[j] * ci + im[j] * cr
				re[j], im[j] = re[i] - tr, im[i] - ti
				re[i], im[i] = re[i] + tr, im[i] + ti
			end
		end
		half = half * 2
	end
	for b = 0, BANDS - 1 do
		local most = 0
		for i = edges[b], edges[b + 1] - 1 do local p = re[i] * re[i] + im[i] * im[i] if p > most then most = p end end
		-- High tones are quieter in all music, so they get a little help.
		local db = 10 * math.log10(most / (32768 * 32768 * N * N / 16) + 1e-12) + b * 0.42
		out[to + b] = max(0, min(255, (db + 62) / 56 * 255))
	end
end

local parts, path, index, waiting, call = {}, nil, nil, {}, nil
local failed = false

local function analyse(pcm, key, n)
	local count = floor(#pcm / 2)
	local src, moments = ffi.cast('const int16_t*', pcm), floor(count / HOP)
	local part = {n = moments, data = ffi.new('uint8_t[?]', max(1, moments) * BANDS), done = 0}
	parts[n] = part
	local function step()
		if key ~= path or not M.on then return end
		local stop = mp.get_time() + 0.0015
		while part.done < moments do
			moment(src, count, floor(part.done * HOP) - N / 2, part.data, part.done * BANDS)
			part.done = part.done + 1
			if part.done % 4 == 0 and mp.get_time() > stop then return mp.add_timeout(0.004, step) end
		end
		-- The sound itself has to stay until here.
		pcm = nil
	end
	step()
end

local function fetch(n)
	if call or failed or parts[n] or waiting[n] or n < 0 or A.p.duration and n * LONG >= A.p.duration then return end
	waiting[n] = true
	local key = path
	call = mp.command_native_async({name = 'subprocess', playback_only = true, capture_stdout = true, capture_stderr = true, capture_size = 4 * 1024 * 1024, args = {
		'ffmpeg', '-v', 'error', '-nostdin', '-threads', '1', '-ss', tostring(n * LONG), '-t', tostring(LONG), '-i', path, '-map', index and '0:' .. index or '0:a:0', '-vn', '-sn', '-dn',
		'-ac', '1', '-ar', tostring(RATE), '-f', 's16le', '-'}}, function(fine, r)
		call = nil
		if key ~= path then return end
		waiting[n] = nil
		if not fine or not r or r.error_string == 'init' then failed = true return M.listen() end
		if r.killed_by_us then return end
		if #(r.stdout or '') < 64 then parts[n] = {n = 0, done = 0} return end
		analyse(r.stdout, key, n)
	end)
end

--[[ Streams, and a computer without ffmpeg ]]

local LABEL = 'aura_levels'
local FEW = 16
local heard, live = {}, false
local function listened(_, v)
	if type(v) ~= 'table' then return end
	local t = {at = mp.get_time()}
	for i = 1, FEW do
		local db = tonumber(v['lavfi.astats.' .. i .. '.RMS_level'])
		t[i] = db and max(0, min(1, (db + 66 + i * 0.8) / 56)) or 0
	end
	heard[#heard + 1] = t
	if #heard > 60 then table.remove(heard, 1) end
end
-- mpv gives the sound of a stream to the filter and a fifth of a second later to the speakers.
local BEHIND = 0.2
function M.listen()
	if live or not M.on or not A.opt.visualizer_streams then return end
	local channels = mp.get_property_number('audio-params/channel-count')
	if not channels or (mp.get_property('audio-params/format') or ''):find('^spdif') then return end
	local splits, ins, back = {}, {}, {}
	for i = 1, FEW - 1 do splits[i] = floor(45 * (9000 / 45) ^ (i / FEW)) end
	for i = 1, FEW do ins[i] = '[b' .. i .. ']' end
	local layout = mp.get_property('audio-params/channels') or 'stereo'
	for i = 0, channels - 1 do back[i + 1] = 'c' .. i .. '=c' .. (FEW + i) end
	-- The bands travel beside the sound for a moment, in channels of their own, because numbers get lost where streams meet.
	local graph = string.format('aformat=sample_fmts=fltp,asplit[keep][copy];[copy]pan=mono|c0=%s,acrossover=split=%s:order=4th%s;%s[keep]amerge=inputs=%d,astats=metadata=1:reset=1:measure_perchannel=RMS_level:measure_overall=none,pan=%s|%s',
		channels > 1 and '0.5*c0+0.5*c1' or 'c0', table.concat(splits, ' '), table.concat(ins), table.concat(ins), FEW + 1, layout, table.concat(back, '|'))
	live = mp.commandv('af', 'add', '@' .. LABEL .. ':lavfi=[' .. graph .. ']') and true or false
	if live then mp.observe_property('af-metadata/' .. LABEL, 'native', listened) end
end
local function deaf()
	if not live then return end
	live, heard = false, {}
	mp.unobserve_property(listened)
	mp.commandv('af', 'remove', '@' .. LABEL)
end

local function open()
	path, index, parts, waiting, failed = mp.get_property('path') and files.current() or nil, nil, {}, {}, false
	if call then mp.abort_async_command(call) call = nil end
	if not path then return end
	for _, t in ipairs(A.p.tracks) do
		if t.type == 'audio' and t.selected then
			if t.external then path = t['external-filename'] or path else index = t['ff-index'] end
		end
	end
	if not ok or files.is_url(path) or path:find('^%a[%w+%-]+://') then failed = true M.listen() else prepare() fetch(0) end
end

function M.start() if not M.on then M.on = true open() end end
function M.stop()
	if not M.on then return end
	M.on = false
	deaf()
	if call then mp.abort_async_command(call) call = nil end
	parts, waiting, path = {}, {}, nil
end
mp.register_event('end-file', function() if M.on then deaf() path, parts = nil, {} end end)
mp.register_event('file-loaded', function() if M.on then mp.add_timeout(0, function() if M.on then open() end end) end end)

-- The loudness of each band at a time, 0 to 1, written into `out`. False while nothing is known.
function M.at(t, out)
	if live then
		local when, now = mp.get_time() - BEHIND, nil
		for i = #heard, 1, -1 do if heard[i].at <= when then now = heard[i] break end end
		if not now or when - now.at > 0.5 then return false end
		for b = 1, BANDS do
			local x = (b - 0.5) / BANDS * FEW + 0.5
			local i = max(1, min(FEW - 1, floor(x)))
			local f = max(0, min(1, x - i))
			out[b] = now[i] * (1 - f) + now[i + 1] * f
		end
		return true
	end
	if failed or not path then return false end
	local n = floor(t / LONG)
	local part = parts[n]
	if not part then fetch(n) return false end
	if t - n * LONG > LONG - 12 then fetch(n + 1) end
	for k in pairs(parts) do if k < n - 1 or k > n + 1 then parts[k] = nil end end
	local x = (t - n * LONG) * PER
	local i = floor(x)
	if i + 1 >= part.done then return false end
	local f, at = x - i, i * BANDS
	for b = 0, BANDS - 1 do out[b + 1] = (part.data[at + b] * (1 - f) + part.data[at + BANDS + b] * f) / 255 end
	return true
end

return M
