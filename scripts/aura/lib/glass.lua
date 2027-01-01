-- Glass is made in one of three ways: blurred by a shader (live), see-through without blur (tinted), or solid.
-- The shader only reaches the picture itself, so on black bars the same glass is drawn here.
local mp = require('mp')
local draw = require('lib/draw')
-- `subs`: 0 without subtitles on top of the picture, 1 when they move out of the way of the bar, 2 when they stay.
-- `plain` and `full`: how much of it is without blur, and without the film.
-- `line`: about how wide the line on screen is, in heights of the picture.
local M = {blur = 1, bend = 0, fringe = 0, round = 1, plain = 0, full = 0, cloak = 0, glow = false, line = 9, live = false, mode = 'live', shadow = 1, subs = 0, dense = require('lib/motion').new(0), signs = false, veil = require('lib/motion').new(0), hold = false}
local MAX = 10 -- as in tools/make-shader.py
local panes, count, shown = {}, 0, 0 -- `shown` counts what is not for the shader too
local path = mp.get_script_directory() .. '/shaders/aura-glass.glsl'
local format, max, min = string.format, math.max, math.min
local video = {0, 0, 0, 0}
local palette, scale
local used = false

-- The profiles of people replace the list of shaders, so ours is put back whenever it is gone. Other scripts
-- have shaders in it too, so only ours is touched, and the list is read again: what we are told can be old.
local function ensure(_, list)
	if not M.live then return end
	for _, s in ipairs(list or {}) do if s == path then return end end
	for _, s in ipairs(mp.get_property_native('glsl-shaders') or {}) do if s == path then return end end
	mp.commandv('change-list', 'glsl-shaders', 'append', path)
end
mp.observe_property('glsl-shaders', 'native', ensure)

local shot = {0, 0}
M.places = {}
-- `dims` is osd-dimensions, `out` video-out-params with the size of the film, `params` video-target-params: bright HDR output would need other colours, and
-- a turned picture other places.
local last = {}
function M.again() if last[2] and (M.glides or M.mode == 'live') ~= M.live then M.setup(unpack(last, 1, 5)) end end
function M.setup(vo, dims, params, rotated, out)
	last[1], last[2], last[3], last[4], last[5] = vo, dims, params, rotated, out
	local w, h = (dims.w or 0) - max(0, dims.ml or 0) - max(0, dims.mr or 0), (dims.h or 0) - max(0, dims.mt or 0) - max(0, dims.mb or 0)
	video[1], video[2], video[3], video[4] = max(0, dims.ml or 0), max(0, dims.mt or 0), max(0, dims.ml or 0) + w, max(0, dims.mt or 0) + h
	-- The size of a screenshot, unless the window shows the film at just that size.
	local sw, sh = out and out.dw or 0, out and out.dh or 0
	M.same = math.abs(sw - w) < 1 and math.abs(sh - h) < 1
	shot[1], shot[2] = M.same and 0 or sw, M.same and 0 or sh
	local hdr = params and (params.gamma == 'pq' or params.gamma == 'hlg')
	local live = (M.glides or M.mode == 'live') and vo == 'gpu-next' and params ~= nil and w > 1 and h > 1 and not hdr and not rotated
	if live ~= M.live then
		M.live = live
		if live then ensure() end
		-- mpv needs a moment to make the shader. Until it runs, the glass that is there stays.
		M.waits = live and shown > 0 and mp.get_time() + 0.5 or nil
	end
end

function M.count() return shown end
local function runs()
	for _, list in pairs(mp.get_property_native('vo-passes') or {}) do
		for _, pass in ipairs(list) do if tostring(pass.desc):find('aura glass', 1, true) then return true end end
	end
	return mp.get_time() > M.waits
end
function M.start(p, s)
	if M.waits and (not M.live or runs()) then M.waits = nil end
	palette, scale, count, shown, M.places, M.behind.used = p, s, 0, 0, {}, false
end
function M.palette() return palette end

local function rim(x0, y0, x1, y1, r, o, cut)
	local a = (palette.rim[1] + palette.rim[2]) / 2 * o
	local t = 0.5 * scale
	draw.raw(x0 + t, y0 + t, x1 - t, y1 - t, r - t, 'FFFFFF', 0, format('\\1a&HFF&\\bord%.2f\\3c&HFFFFFF&\\3a&H%02X&%s', t, math.floor((1 - a) * 255), cut or ''))
end

local function shade(x0, y0, x1, y1, r, o, cut)
	draw.raw(x0 - scale, y0 + 3 * scale, x1 + scale, y1 + 5 * scale, r + scale, '000000', 0.3 * M.shadow * palette.shadow * o, format('\\blur%.1f%s', 7 * scale, cut or ''))
end

-- Colors that are numbers from 0 to 1, for what goes from see-through to solid.
local function blend(a, b, t) return a + (b - a) * t end
local function ground()
	if M.full <= 0 then return palette.flat elseif M.full >= 1 then return palette.surface end
	local c = {}
	for i = 1, 3 do c[i] = blend((palette.tint[1][i] + palette.tint[2][i]) / 2, palette.solid[i], M.full) end
	return require('lib/theme').ass(c)
end
local function by_hand(x0, y0, x1, y1, r, o, cut, dense)
	local clear = max(0.62, palette.body[2])
	if cut then clear = blend(max(M.glow and palette.heavy or 0, (palette.body[1] + palette.body[2]) / 2), clear, M.plain) end
	local body = dense or blend(clear, 1, M.full)
	if M.shadow > 0 then
		shade(x0, y0, x1, y1, r, o, cut)
	end
	draw.raw(x0, y0, x1, y1, r, ground(), body * o, cut)
	-- The rim, as a line inside the edge.
	rim(x0, y0, x1, y1, r, o, cut)
end

-- One piece of glass, through the transform of `draw`. `over` is for one that can lie on subtitles which moved.
function M.pane(x, y, w, h, r, o, over)
	local x0, y0 = draw.at(x, y)
	local k = draw.scale()
	local x1, y1 = x0 + w * k, y0 + h * k
	r = min(r * k * M.round, w * k / 2, h * k / 2)
	if x1 - x0 < 1 or y1 - y0 < 1 or o <= 0.002 then return end
	if o > 0.25 then draw.covers(x0, y0, x1, y1, r) end
	shown = shown + 1
	local low = y1 - video[2]
	local tall = video[4] - video[2]
	-- mpv puts signs and lines on the picture after the shader. Where they can lie on the glass, all of it is drawn here
	-- above them, with its shadow. What pops up near the bar always is while there are subtitles, and a menu once there was
	-- a line: changing with each line or jump could be seen.
	local covers = M.live and (M.hold and M.behind.ready()
		or M.subs > 0 and (over == 'menu' and M.dense.to == 1 or over == true and low > tall * 0.55))
	local mid, half = (video[1] + video[3]) / 2, M.line * tall / 2
	if covers then
		if M.behind.has() then
			M.behind.used = true
			if M.shadow > 0 then
				draw.raw(x0 - scale, y0 + 2 * scale, x1 + scale, y1 + 4 * scale, r + scale, '000000', min(1, 0.62 * M.shadow * palette.shadow) * o, format('\\blur%.1f', 8 * scale))
			end
			M.behind.pane(x0, y0, x1, y1, r, o, palette)
			if over and palette.extra > 0 then draw.raw(x0, y0, x1, y1, r, palette.flat, (over == 'menu' and 0.28 or 0.12) * palette.extra * o) end
			rim(x0, y0, x1, y1, r, o)
			return
		end
	end
	-- `cloak` is how much the music view hides of its picture, and with it of this glass.
	local veil = M.live and max(0, min(1, max(M.veil.x, M.cloak))) * o or 0
	if M.live and count < MAX then
		panes[count + 1] = format('aura_x%d=%.2f,aura_y%d=%.2f,aura_w%d=%.2f,aura_h%d=%.2f,aura_r%d=%.2f,aura_o%d=%.3f',
			count, x0 - video[1], count, y0 - video[2], count, x1 - x0, count, y1 - y0, count, r, count, M.waits and 0.002 or o)
		count = count + 1
		M.places[count] = {x0 - video[1], y0 - video[2], x1 - video[1], y1 - video[2]}
		if M.waits then return by_hand(x0, y0, x1, y1, r, o) end
		-- The soft shadow of the shader turns into the one that is drawn.
		if M.plain > 0.004 and M.shadow > 0 then shade(x0, y0, x1, y1, r, o * M.plain, draw.around(draw.path(x0, y0, x1, y1, r))) end
		-- A lot of text needs a calmer ground than a few icons.
		local extra = M.film_now.extra
		if over == 'menu' and extra > 0.004 then draw.raw(x0, y0, x1, y1, r, palette.flat, 0.28 * extra * o) end
		-- Lines stand in the middle; what is beside one stays as clear as it is. They are nearly always at the bottom.
		local dense = M.subs > 0 and x1 > mid - half and x0 < mid + half and low > tall * 0.7 and (over == 'menu' and 0.84 or over and 0.8 or M.subs == 2 and 0.66 or 0) * max(0, min(1, M.dense.x)) * o or 0
		if dense > 0.004 then draw.raw(x0, y0, x1, y1, r, palette.flat, dense) end
		if x0 < video[1] - 0.5 or y0 < video[2] - 0.5 or x1 > video[3] + 0.5 or y1 > video[4] + 0.5 then
			by_hand(x0, y0, x1, y1, r, o, format('\\iclip(%d,%d,%d,%d)', video[1], video[2], video[3], video[4]))
		end
		-- Over a sign the same glass is laid on top of that of the shader, which stays with its shadow. The two never change
		-- with the same picture, so one in the place of the other would show as a flicker.
		if veil > 0.004 then
			if M.behind.has() then
				M.behind.used = true
				M.behind.pane(x0, y0, x1, y1, r, veil, palette)
				if over and palette.extra > 0 then draw.raw(x0, y0, x1, y1, r, palette.flat, (over == 'menu' and 0.28 or 0.12) * palette.extra * veil) end
			else draw.raw(x0, y0, x1, y1, r, palette.flat, 0.98 * veil) end
			rim(x0, y0, x1, y1, r, veil)
		end
	else
		-- Without blur a line would be read through it, so it lets less through where lines are.
		local ground = over == 'menu' and M.over_words and 1 or nil
		if not ground and over and M.subs > 0 and M.full < 1 and x1 > mid - half and x0 < mid + half and low > tall * 0.7 then
			ground = blend(blend(max(0.62, palette.body[2]), 1, M.full), 0.93, max(0, min(1, M.dense.x)))
		end
		by_hand(x0, y0, x1, y1, r, o, nil, ground)
	end
end

-- What the shader lays on the picture. Glass without blur has one too, so that the one can turn into the other.
function M.film(p, mode, shadow)
	if mode == 'live' then return {top = p.tint[1], low = p.tint[2], body = p.body, rim = p.rim, extra = p.extra} end
	local color, body = {}, 1
	if mode == 'solid' then color = p.solid
	else
		-- There the shadow lies under the glass as well, and makes it darker.
		local clear = max(0.62, p.body[2])
		body = 1 - (1 - clear) * (1 - 0.3 * shadow * p.shadow)
		for i = 1, 3 do color[i] = (p.tint[1][i] + p.tint[2][i]) / 2 * clear / body end
	end
	local rim = (p.rim[1] + p.rim[2]) / 2
	return {top = color, low = color, body = {body, body}, rim = {rim, rim}, extra = 0}
end

-- The options for the shader, or nil where there is none.
function M.finish()
	-- The shader stays in the list, so it has to be told to rest.
	if not M.live or M.rests then return used and 'aura_n=0' or nil end
	used = true
	for i = #panes, count + 1, -1 do panes[i] = nil end
	local film = M.film_now
	local t, b = film.top, film.low
	local s = format('aura_n=%d,aura_sw=%d,aura_sh=%d,aura_blur=%.2f,aura_bend=%.2f,aura_fringe=%.2f,aura_plain=%.3f', count, shot[1], shot[2], M.blur, M.bend, M.fringe, M.plain)
	if count > 0 then
		s = format('%s,aura_k=%.3f,aura_sat=%.2f,aura_shadow=%.2f,aura_rim0=%.3f,aura_rim1=%.3f,aura_fit=%.3f,aura_tr=%.4f,aura_tg=%.4f,aura_tb=%.4f,aura_ta=%.3f,aura_br=%.4f,aura_bg=%.4f,aura_bb=%.4f,aura_ba=%.3f,%s',
			s, scale, palette.sat, M.shadow * palette.shadow * (1 - M.plain), film.rim[1], film.rim[2], palette.fit, t[1], t[2], t[3], film.body[1], b[1], b[2], b[3], film.body[2], table.concat(panes, ','))
	end
	return s
end

return M
