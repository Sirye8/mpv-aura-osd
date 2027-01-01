-- Cutting a part out as a video or GIF, and what to do with a clip or screenshot afterwards. A second mpv does the
-- cutting, so nothing else has to be installed.
local mp = require('mp')
local utils = require('mp.utils')
local A = require('lib/app')
local files = require('lib/files')
local store = require('lib/store')
local picture = require('lib/picture')
local text = require('lib/text')
local M = {}
local max, min, floor, format = math.max, math.min, math.floor, string.format
local PICTURE = 38 -- its overlay, and the next one for a screenshot. See ui/start.lua

local function say(...) require('ui/pill').say('message', ...) end
local function cards() return require('ui/cards') end
local function now() return mp.get_property_number('time-pos', 0) end

--[[ The part: M.a to M.b ]]

function M.mark()
	local d = A.p.duration
	if not d or d < 0.5 then return end
	if not M.a then
		M.a = min(now(), d - 0.5)
		M.b = min(d, M.a + 10)
	end
	A.request()
	return true
end
-- Moves one end. The other one gives way when they meet.
function M.set(which, t)
	local d = A.p.duration or 0
	t = max(0, min(d, t))
	if which == 'a' then M.a = min(t, d - 0.1) if M.b <= M.a then M.b = min(d, M.a + 5) end
	else M.b = max(t, 0.1) if M.b <= M.a then M.a = max(0, M.b - 5) end end
	if M.playing then M.play(true) end
	A.request()
end
function M.length() return M.a and M.b - M.a or 0 end
function M.play(on)
	M.playing = on or nil
	A.run('no-osd', 'set', 'ab-loop-a', on and tostring(M.a) or 'no')
	A.run('no-osd', 'set', 'ab-loop-b', on and tostring(M.b) or 'no')
	if on then A.run('no-osd', 'seek', tostring(M.a), 'absolute+exact') A.run('no-osd', 'set', 'pause', 'no') end
end
function M.clear()
	if M.playing then M.play(false) end
	M.a, M.b = nil, nil
	A.request()
end
mp.register_event('end-file', function() M.a, M.b, M.playing = nil, nil, nil end)

--[[ Saving ]]

local program
local function mpv()
	if program then return program end
	program = 'mpv'
	local ok, ffi = pcall(require, 'ffi')
	if files.windows and ok then
		pcall(function()
			ffi.cdef('unsigned long GetModuleFileNameW(void*, wchar_t*, unsigned long); int WideCharToMultiByte(unsigned int, unsigned long, const wchar_t*, int, char*, int, const char*, int*);')
			local wide, out = ffi.new('wchar_t[1024]'), ffi.new('char[4096]')
			local n = ffi.C.GetModuleFileNameW(nil, wide, 1024)
			local m = ffi.C.WideCharToMultiByte(65001, 0, wide, n, out, 4096, nil, nil)
			local path = ffi.string(out, m)
			if path:lower():find('mpv[^\\/]*%.%w+$') then program = path end
		end)
	elseif utils.file_info('/proc/self/exe') then
		local r = mp.command_native({name = 'subprocess', playback_only = false, capture_stdout = true, args = {'readlink', '/proc/' .. utils.getpid() .. '/exe'}})
		local path = r and r.stdout and r.stdout:gsub('%s+$', '')
		if path and path:find('mpv[^/]*$') then program = path end
	end
	return program
end

local function folder()
	local own = A.opt.clip_folder ~= '' and A.opt.clip_folder or mp.get_property('screenshot-directory', '')
	if own ~= '' then
		own = mp.command_native({'expand-path', own})
		if utils.file_info(own) then return own end
	end
	local home = os.getenv('USERPROFILE') or os.getenv('HOME') or '.'
	for _, d in ipairs({home .. '/Videos', home .. '/Movies', mp.command_native({'expand-path', '~~desktop/'})}) do if d and utils.file_info(d) then return d end end
	return home
end

-- What makes the clip look and sound like what is playing now.
local same = {'sub-font', 'sub-font-size', 'sub-scale', 'sub-color', 'sub-bold', 'sub-outline-color', 'sub-outline-size', 'sub-back-color', 'sub-border-style', 'sub-shadow-offset', 'sub-blur', 'sub-spacing', 'sub-delay', 'sub-speed',
	'sub-ass-override', 'sub-gray', 'sub-gauss', 'audio-delay', 'brightness', 'contrast', 'saturation', 'gamma', 'hue', 'video-rotate', 'video-aspect-override', 'deinterlace'}

-- Signs that are already on screen at the start are only known to mpv when it has read on from before them. So it starts
-- earlier, and a filter drops what is too much.
local function early() return max(0, M.a - 10) end
local function with_subs()
	if not A.opt.clip_subtitles or not mp.get_property_bool('sub-visibility', true) then return false end
	for _, t in ipairs(A.p.tracks) do if t.type == 'sub' and t.selected and (t['main-selection'] or 0) == 0 then return true end end
	return false
end
-- With its length in front, a graph can hold any sign.
local function graph(f) local g = table.concat(f, ',') return 'lavfi=graph=%' .. #g .. '%' .. g end

local function input()
	local subs = with_subs()
	local args = {mpv(), '--no-config', '--load-scripts=no', '--msg-level=all=error', '--start=' .. format('%.3f', subs and early() or M.a), '--end=' .. format('%.3f', M.b), '--sub-auto=no', '--audio-file-auto=no', '--resume-playback=no', '--ytdl=no'}
	if files.windows then args[#args + 1] = '--priority=belownormal' end
	for _, k in ipairs(same) do
		local v = mp.get_property(k)
		if v and v ~= '' then args[#args + 1] = '--' .. k .. '=' .. v end
	end
	local fonts = mp.command_native({'expand-path', '~~/fonts'})
	if utils.file_info(fonts) then args[#args + 1] = '--sub-fonts-dir=' .. fonts end
	local own = {video = 0, audio = 0, sub = 0}
	for _, t in ipairs(A.p.tracks) do if own[t.type] and not t.external then own[t.type] = own[t.type] + 1 end end
	local function track(kind, option, extra, wanted)
		local id = 'no'
		if wanted then
			for _, t in ipairs(A.p.tracks) do
				if t.type == kind and t.selected and (t['main-selection'] or 0) == 0 then
					if t.external and t['external-filename'] then
						id = own[kind] + 1
						args[#args + 1] = '--' .. extra .. '-append=' .. t['external-filename']
					else id = t.id end
				end
			end
		end
		args[#args + 1] = '--' .. option .. '=' .. id
	end
	track('sub', 'sid', 'sub-files', subs)
	local sound = A.opt.clip_sound and A.opt.clip_format == 'video' and not A.p.mute
	track('audio', 'aid', 'audio-files', sound)
	if subs and sound then args[#args + 1] = '--af=' .. graph({format('atrim=start=%.3f', M.a)}) end
	track('video', 'vid', 'external-files', true)
	local path = files.current()
	if files.is_url(path) then
		path = mp.get_property('stream-open-filename') or path
		for _, h in ipairs(mp.get_property_native('http-header-fields') or {}) do args[#args + 1] = '--http-header-fields-append=' .. h end
		for _, k in ipairs({'user-agent', 'referrer'}) do local v = mp.get_property(k) if v and v ~= '' then args[#args + 1] = '--' .. k .. '=' .. v end end
	end
	return args, path
end
local function run(args, path, done)
	args[#args + 1] = '--'
	args[#args + 1] = path
	return mp.command_native_async({name = 'subprocess', playback_only = false, capture_stdout = true, capture_stderr = true, args = args}, function(ok, r)
		done(ok and r and r.status == 0 and not r.killed_by_us, r and ((r.stderr or '') .. (r.stdout or '')) or '', r and r.killed_by_us)
	end)
end
local function add(args, list) for _, a in ipairs(list) do args[#args + 1] = a end return args end

-- Small pictures for the cards. Each window has its own, or one would show those of another.
local function small(name) return utils.join_path(store.dir(), (name or 'clip') .. '-' .. utils.getpid() .. '.bgra') end

local function filters()
	local o, f = A.opt, {}
	local subs = with_subs()
	if subs then f[1] = format('trim=start=%.3f', M.a) end
	local crop = (mp.get_property('video-crop') or ''):match('^(%d+x%d+%+%d+%+%d+)$')
	if crop then f[#f + 1] = 'crop=' .. crop:gsub('[x+]', ':') end
	local hdr = A.p.source_gamma == 'pq' or A.p.source_gamma == 'hlg'
	-- HDR would look grey everywhere else.
	if hdr then f[#f + 1] = 'zscale=t=linear:npl=203,tonemap=hable:desat=0,zscale=p=bt709:t=bt709:m=bt709:r=tv' end
	if o.clip_format == 'gif' then
		f[#f + 1] = format('fps=%d', o.clip_gif_fps)
		-- New colors for every scene, and now and then within one.
		local g = format("scale=w='min(%d,iw)':h=-2:flags=lanczos,format=rgb24,split[x][y];[x]select='eq(n,0)+gt(scene,0.15)+not(mod(n,45))',palettegen=stats_mode=single[p];[y][p]paletteuse=new=1:dither=bayer:bayer_scale=4:diff_mode=rectangle", o.clip_gif_width)
		-- Nothing can be written on a picture with a palette, so the subtitles go on before.
		return {'--vf=' .. graph(f) .. (subs and ',sub' or '') .. ',' .. graph({g})}
	end
	local tall = tonumber(o.clip_size)
	f[#f + 1] = tall and format("scale=w=-2:h='min(%d,trunc(ih/2)*2)'", tall) or "scale=w='trunc(iw/2)*2':h='trunc(ih/2)*2'"
	f[#f + 1] = 'format=yuv420p'
	return {'--vf=' .. graph(f)}
end

function M.save()
	if not M.a or M.job then return end
	local o = A.opt
	local gif = o.clip_format == 'gif'
	local function stamp(t) return (text.time(t):gsub(':', '.')) end
	local name = (A.p.title or 'Clip'):gsub('%.%w%w%w%w?$', ''):gsub('[%c<>:"/\\|%?%*]', ' '):gsub('%s+', ' ')
	-- Never half of a letter at the end.
	if #name > 120 then name = name:sub(1, 121):gsub('[%z\1-\127\192-\255][\128-\191]*$', '') end
	local base = utils.join_path(folder(), format('%s %s-%s', name, stamp(M.a), stamp(M.b)))
	local ending = gif and '.gif' or '.mp4'
	local path, n = base .. ending, 1
	while utils.file_info(path) do n = n + 1 path = base .. ' (' .. n .. ')' .. ending end
	local part = path .. '.part'
	local args, from = input()
	add(args, filters())
	local crf = ({high = '17', normal = '21', small = '27'})[o.clip_quality] or '21'
	if gif then add(args, {'--of=gif', '--ovc=gif'})
	else add(args, {'--of=mp4', '--ofopts=movflags=+faststart', '--ovc=libx264', '--ovcopts=preset=fast,crf=' .. crf, '--oac=aac', '--oacopts=b=' .. (o.clip_quality == 'small' and '128k' or '192k'), '--audio-channels=stereo'}) end
	args[#args + 1] = '--o=' .. part
	-- The first picture of it, for the card.
	local first, same_from = input()
	add(first, {'--no-audio', '--frames=1', '--vf=' .. graph({with_subs() and format('trim=start=%.3f', M.a) or 'null', format('scale=%d:%d:force_original_aspect_ratio=increase,crop=%d:%d,format=bgra', picture.W, picture.H, picture.W, picture.H)}), '--of=rawvideo', '--ovc=rawvideo', '--o=' .. small()})
	M.clear()
	local stopped
	local function failed(why)
		os.remove(part)
		if why then require('mp.msg').error('clip: ' .. why) end
		cards().show({key = 'clip', icon = 'warning', text = 'The clip could not be saved', time = 8, buttons = {{'OK'}}})
	end
	local function working()
		cards().show({key = 'clip', icon = 'loading', text = gif and 'Making the GIF' or 'Saving the clip', time = 3600, buttons = {{'Stop', function() stopped = true if M.job then mp.abort_async_command(M.job) end end}}})
	end
	working()
	M.part = part
	M.job = run(args, from, function(ok, out)
		M.job, M.part = nil, nil
		if stopped then os.remove(part) return say('clip', 2, 'close', 'Stopped') end
		local f = utils.file_info(part)
		if not ok or not f or f.size == 0 then return failed(out:sub(1, 400)) end
		if not os.rename(part, path) then return failed('could not be renamed') end
		os.remove(small())
		run(first, same_from, function(seen) M.done(path, seen and picture.round(small()) and small() or nil) end)
	end)
end

-- Nothing half done stays behind when mpv is closed. Windows needs a moment before the file can go.
mp.register_event('shutdown', function()
	for _, name in ipairs({'clip', 'shot1', 'shot2'}) do os.remove(small(name)) end
	if not M.job then return end
	mp.abort_async_command(M.job)
	local till = mp.get_time() + 0.5
	while utils.file_info(M.part) and not os.remove(M.part) and mp.get_time() < till do end
end)

--[[ Afterwards ]]

-- The file itself goes to the clipboard, for a chat or a folder. A picture goes there as a picture too.
local function copy(path, image)
	local args
	local plain = path:gsub('/', files.windows and '\\' or '/')
	if files.windows then
		args = {'powershell', '-NoProfile', '-STA', '-Command', "Add-Type -AssemblyName System.Windows.Forms, System.Drawing; $d = New-Object System.Windows.Forms.DataObject; $l = New-Object System.Collections.Specialized.StringCollection; [void]$l.Add('"
			.. plain:gsub("'", "''"):gsub('\226\128[\152\153]', '%0%0') .. "'); $d.SetFileDropList($l); " .. (image and "try { $d.SetImage([System.Drawing.Image]::FromFile($l[0])) } catch {}; " or '') .. '[System.Windows.Forms.Clipboard]::SetDataObject($d, $true)'}
	elseif files.mac then args = {'osascript', '-e', 'on run a', '-e', 'set the clipboard to (POSIX file (item 1 of a))', '-e', 'end run', plain}
	else
		local uri = 'file://' .. plain:gsub('[^%w/%._~-]', function(c) return format('%%%02X', c:byte()) end)
		args = {'sh', '-c', 'if [ -n "$WAYLAND_DISPLAY" ]; then printf "%s\\r\\n" "$1" | wl-copy -t text/uri-list; else printf "%s\\r\\n" "$1" | xclip -selection clipboard -t text/uri-list; fi', 'sh', uri}
	end
	mp.command_native_async({name = 'subprocess', playback_only = false, capture_stdout = true, capture_stderr = true, args = args}, function(ok, r)
		local fine = ok and r and r.status == 0
		say('copied', 2, fine and 'copy' or 'warning', fine and 'Copied' or 'Could not be copied')
	end)
end

local shows = {}
function M.done(path, seen, image)
	local info = utils.file_info(path)
	local size = info and info.size or 0
	-- A screenshot and a clip can be there at the same time.
	local id = image and PICTURE + 1 or PICTURE
	shows[id] = seen
	cards().show({key = image and 'shot' or 'clip', icon = image and 'camera' or 'film', time = image and 5 or 12,
		text = image and 'Screenshot' or size >= 1048576 and format('%.1f MB', size / 1048576) or format('%d KB', max(1, size / 1024)),
		picture = seen and function(away)
			local s = A.s
			local w, h = 104 * s, 58.5 * s
			local hide = away or shows[id] ~= seen or require('ui/menu').visible()
			return {w = w, h = h, draw = function(x, y, k) picture.show(id, not hide and seen or nil, floor(x + 0.5), floor(y + 0.5), floor(w * k + 0.5), floor(h * k + 0.5)) end, hide = function() if shows[id] == seen then picture.show(id) end end}
		end or nil,
		buttons = {{'Copy', function() copy(path, image) end, stays = true}, {'Folder', function() files.show(path) end, stays = true},
			{'Delete', function() files.trash(path, function(ok) say('gone', 2, ok and 'remove' or 'warning', ok and 'Moved to the bin' or 'Could not be deleted') end) end}}})
end

local shots = 0
function M.screenshot(path)
	if not A.opt.screenshot_preview then return say('screenshot', nil, 'camera', 'Screenshot saved') end
	path = mp.command_native({'normalize-path', path}) or path
	-- A new name each time, or the old picture would stay.
	shots = shots % 2 + 1
	local seen = small('shot' .. shots)
	local ok, good = false, false
	if store.allowed() then ok, good = pcall(picture.take, seen, 'subtitles') end
	M.done(path, ok and good and seen or nil, true)
end

return M
