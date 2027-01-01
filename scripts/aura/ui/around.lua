-- What lies around and over the picture: the glow on the black bars, the line with the clock, badges, the way a film
-- opens, and the color that is taken from it.
local mp = require('mp')
local A = require('lib/app')
local motion = require('lib/motion')
local draw = require('lib/draw')
local text = require('lib/text')
local theme = require('lib/theme')
local glass = require('lib/glass')
local link = require('lib/link')
local M = {}
local max, min, floor = math.max, math.min, math.floor

--[[ Glow. mpv blurs the picture behind itself; how strong and how warm it is, and its edge, is drawn on top. ]]

local was
local function wanted()
	local o = A.opt.glow
	return (o == 'always' or o == 'fullscreen' and A.p.fullscreen) and A.p.loaded and A.p.has_video
end
local share = motion.new(0)
local function glow(on)
	if on then
		local spread = A.opt.glow_spread
		if not was then was = {mp.get_property('border-background'), mp.get_property_number('background-blur-radius')} end
		if mp.get_property('border-background') ~= 'blur' then mp.set_property('border-background', 'blur') end
		if mp.get_property_number('background-blur-radius') ~= spread then mp.set_property_number('background-blur-radius', spread) end
	elseif was then
		mp.set_property('border-background', was[1])
		mp.set_property_number('background-blur-radius', was[2])
		was = nil
	end
	glass.glow = on and true or false
end

local shade, shade_for
local function paint()
	local d, o, much = A.p.dims, A.look, max(0, min(1, share.x))
	local l, r, t, b = max(0, d.ml or 0), max(0, d.mr or 0), max(0, d.mt or 0), max(0, d.mb or 0)
	local key = table.concat({A.w, A.h, l, r, t, b, o.glow_strength, o.glow_warmth, o.glow_edge, much}, ' ')
	if key == shade_for then return shade end
	shade_for = key
	local parts = {}
	local function area(x0, y0, x1, y1, side)
		if x1 - x0 < 1 or y1 - y0 < 1 then return end
		local dark, warm = 1 - o.glow_strength * much, o.glow_warmth * much
		if warm ~= 0 then parts[#parts + 1] = draw.plain(x0, y0, x1, y1, theme.ass(warm > 0 and {1, 0.55, 0.2} or {0.25, 0.5, 1}), math.abs(warm) * 0.3) end
		if dark > 0.004 then parts[#parts + 1] = draw.plain(x0, y0, x1, y1, '000000', dark) end
		-- It gets darker towards the edge of the window.
		if o.glow_edge > 0.01 then
			local n = 24
			for i = 0, n - 1 do
				local v = ((i + 0.5) / n) ^ 1.6 * o.glow_edge
				local a, c = i / n, (i + 1) / n
				if side == 'l' then parts[#parts + 1] = draw.plain(floor(x1 - (x1 - x0) * c), y0, floor(x1 - (x1 - x0) * a), y1, '000000', v)
				elseif side == 'r' then parts[#parts + 1] = draw.plain(floor(x0 + (x1 - x0) * a), y0, floor(x0 + (x1 - x0) * c), y1, '000000', v)
				elseif side == 't' then parts[#parts + 1] = draw.plain(x0, floor(y1 - (y1 - y0) * c), x1, floor(y1 - (y1 - y0) * a), '000000', v)
				else parts[#parts + 1] = draw.plain(x0, floor(y0 + (y1 - y0) * a), x1, floor(y0 + (y1 - y0) * c), '000000', v) end
			end
		end
	end
	area(0, 0, l, A.h, 'l')
	area(A.w - r, 0, A.w, A.h, 'r')
	area(l, 0, A.w - r, t, 't')
	area(l, A.h - b, A.w - r, A.h, 'b')
	shade = table.concat(parts, '\n')
	return shade
end

--[[ The line with the clock ]]

local battery
do
	local ok, ffi = pcall(require, 'ffi')
	if mp.get_property('platform') == 'windows' and ok then
		pcall(ffi.cdef, 'typedef struct { unsigned char line, flag, percent, saver; unsigned long life, full; } AuraPower; int GetSystemPowerStatus(AuraPower *);')
		local fine, p = pcall(ffi.new, 'AuraPower')
		if fine then battery = function()
			if ffi.C.GetSystemPowerStatus(p) == 0 or p.flag >= 128 or p.percent > 100 then return nil end
			return p.percent, p.line == 1
		end end
	else battery = function()
		for _, n in ipairs({'BAT0', 'BAT1'}) do
			local f = io.open('/sys/class/power_supply/' .. n .. '/capacity')
			if f then
				local v = f:read('*n')
				f:close()
				local st = io.open('/sys/class/power_supply/' .. n .. '/status')
				local s = st and st:read('*l') or ''
				if st then st:close() end
				return v, s ~= 'Discharging'
			end
		end
	end end
end

local function line_on()
	local o = A.opt.status_line
	return A.p.loaded and (o == 'always' or o == 'fullscreen' and A.p.fullscreen or o == 'controls' and require('ui/bar').on)
end
local minute = mp.add_periodic_timer(15, function() if line_on() then A.request() end end)
minute:kill()
local seen = motion.new(0)
function M.line()
	local on = line_on() and 1 or 0
	if seen.to ~= on then motion.go(seen, on, 'fade') end
	if seen.x < 0.01 then return end
	local timeline = require('ui/timeline')
	local parts = {timeline.clock(0)}
	if A.p.duration then parts[#parts + 1] = 'ends ' .. timeline.clock(max(0, A.p.duration - A.position()) / max(0.01, A.p.speed)) end
	if math.abs(A.p.speed - 1) > 0.001 then parts[#parts + 1] = require('ui/bar').speed_label(A.p.speed) end
	if battery then
		local v, plugged = battery()
		if v then parts[#parts + 1] = v .. '%' .. (plugged and ' charging' or '') end
	end
	local s = A.s
	local top = require('ui/top')
	draw.words(A.w - 18 * s, 18 * s + 50 * s * max(0, min(1, top.buttons.show.x)), 9, 14 * s, table.concat(parts, '   '), 'FFFFFF', 0.92 * seen.x)
end

--[[ Badges ]]

local nice = {hevc = 'HEVC', h264 = 'H.264', av1 = 'AV1', vp9 = 'VP9', mpeg2video = 'MPEG-2', vvc = 'VVC'}
local sound = {['eac3'] = 'E-AC-3', ac3 = 'AC-3', truehd = 'TrueHD', dts = 'DTS', aac = 'AAC', opus = 'Opus', flac = 'FLAC', mp3 = 'MP3', vorbis = 'Vorbis'}
function M.badges()
	if not A.p.loaded then return {} end
	local out = {}
	for _, t in ipairs(A.p.tracks) do
		if t.selected and t.type == 'video' and not t.albumart then
			local w, h = t['demux-w'] or 0, t['demux-h'] or 0
			local size = max(w * 9 / 16, h)
			if size > 0 then out[#out + 1] = size > 3600 and '8K' or size > 1700 and '4K' or size > 1260 and '1440p' or size > 900 and '1080p' or size > 620 and '720p' or h .. 'p' end
			local g = A.p.source_gamma
			if t['dolby-vision-profile'] then out[#out + 1] = 'Dolby Vision' elseif g == 'pq' then out[#out + 1] = 'HDR10' elseif g == 'hlg' then out[#out + 1] = 'HLG' end
			if nice[t.codec] then out[#out + 1] = nice[t.codec] end
		elseif t.selected and t.type == 'audio' then
			local n = t['demux-channel-count']
			out[#out + 1] = (sound[t.codec] or (t.codec or ''):upper():gsub('^PCM.*', 'PCM')) .. (n and n > 2 and ' ' .. (({[6] = '5.1', [7] = '6.1', [8] = '7.1'})[n] or n .. ' ch') or '')
		end
	end
	return out
end

--[[ How a film opens ]]

local opening = motion.new(1)
local function covered(how) return how ~= 'off' and opening.x < 0.995 and not A.p.image and A.p.has_video end
function M.cover()
	local how, v = A.opt.opening, opening.x
	if not covered(how) then return end
	local w, h = A.w, A.h
	v = max(0, min(1, v))
	if how == 'fade' then draw.box(0, 0, w, h, 0, '000000', 1 - v)
	elseif how == 'curtain' then
		draw.box(0, 0, w / 2 * (1 - v), h, 0, '000000', 1)
		draw.box(w - w / 2 * (1 - v), 0, w, h, 0, '000000', 1)
	elseif how == 'cinema' then
		draw.box(0, 0, w, h / 2 * (1 - v), 0, '000000', 1)
		draw.box(0, h - h / 2 * (1 - v), w, h, 0, '000000', 1)
	elseif how == 'iris' then draw.hole(w, h, w / 2, h / 2, v * math.sqrt(w * w + h * h) / 2, '000000') end
end
mp.register_event('file-loaded', function()
	if A.opt.opening == 'off' then motion.put(opening, 1) return end
	motion.put(opening, 0)
	A.request()
end)
mp.register_event('playback-restart', function() if opening.to ~= 1 then motion.go(opening, 1, 'slow', 0.002) A.request() end end)

--[[ A color from the cover or the picture ]]

local found, found_for
-- The color there is most of, where strong ones count for more.
local function look()
	local path = mp.get_property('path')
	if A.opt.accent ~= 'picture' or not path then return end
	local about = link.about()
	if about and theme.is_hex(about.cover_color) then
		if found ~= about.cover_color then found, found_for = about.cover_color, path A.apply() end
		return
	end
	if found_for == path or not A.p.has_video then return end
	local ok, ffi = pcall(require, 'ffi')
	local shot = ok and mp.command_native({'screenshot-raw', 'video', 'bgr0'})
	if not shot or not shot.data then return end
	local p, bins = ffi.cast('const uint8_t*', shot.data), {}
	for i = 0, 35 do bins[i] = {0, 0, 0, 0} end
	for y = 0, 53 do
		for x = 0, 95 do
			local at = floor((y + 0.5) * shot.h / 54) * shot.stride + floor((x + 0.5) * shot.w / 96) * 4
			local b, g, r = p[at] / 255, p[at + 1] / 255, p[at + 2] / 255
			local hi, lo = max(r, g, b), min(r, g, b)
			local d = hi - lo
			if d > 0.12 and hi > 0.2 then
				local h = (hi == r and ((g - b) / d) % 6 or hi == g and (b - r) / d + 2 or (r - g) / d + 4) * 6
				local bin = bins[floor(h) % 36]
				local weight = d * d
				bin[1], bin[2], bin[3], bin[4] = bin[1] + r * weight, bin[2] + g * weight, bin[3] + b * weight, bin[4] + weight
			end
		end
	end
	local best
	for i = 0, 35 do if bins[i][4] > 3 and (not best or bins[i][4] > best[4]) then best = bins[i] end end
	found_for = path
	local now = best and theme.hex({best[1] / best[4], best[2] / best[4], best[3] / best[4]}) or nil
	if now ~= found then found = now A.apply() end
end
function M.color() return found end
mp.register_event('file-loaded', function() mp.add_timeout(1.2, look) end)
mp.register_event('start-file', function() found_for = nil end)
link.listen(look)

function M.apply()
	if not wanted() and not A.p.loaded then motion.put(share, 0) glow(false) end
	if A.opt.status_line == 'off' then minute:kill() else minute:resume() end
	if A.opt.accent == 'picture' and not found_for and A.p.loaded then mp.add_timeout(0, look) end
end

-- The light comes up and goes out. mpv makes its blur anew for each radius, and that takes a moment: so another radius
-- is set once, while it is dark.
local ready, asked = 0, false
local function light()
	asked = false
	if not (wanted() and A.p.loaded) then return end
	glow(true)
	ready = math.huge
	mp.add_timeout(0.03, function()
		-- The answer comes when the picture with the new blur is done.
		mp.get_property_native('vo-passes')
		ready = 0
		A.request()
	end)
end
function M.draw()
	local want = wanted() and A.p.loaded
	local right = was and mp.get_property_number('background-blur-radius') == A.opt.glow_spread
	local to = want and right and mp.get_time() >= ready and 1 or 0
	if share.to ~= to then motion.go(share, to, to == 1 and 'follow' or 'retreat', 0.004) end
	if want and not right and not asked and share.x < 0.02 then
		asked = true
		mp.add_timeout(0.02, light)
	end
	if not want and was and share.x <= 0.004 then glow(false) end
	if want or was then draw.verbatim(paint()) end
end

return M
