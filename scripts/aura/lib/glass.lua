-- Glass is made in one of three ways: blurred by a shader (live), see-through without blur (tinted), or solid.
-- The shader only reaches the picture itself, so on black bars the same glass is drawn here.
local mp = require('mp')
local draw = require('lib/draw')
-- `subs`: 0 without subtitles on top of the picture, 1 when they move out of the way of the bar, 2 when they stay.
-- `line`: about how wide the line on screen is, in heights of the picture.
local M = {blur = 1, bend = 0, fringe = 0, round = 1, glow = false, line = 9, live = false, mode = 'live', shadow = 1, subs = 0, dense = require('lib/motion').new(0), signs = require('lib/motion').new(0)}
local MAX = 10 -- as in tools/make-shader.py
local panes, count = {}, 0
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
function M.setup(vo, dims, params, rotated, out)
	local w, h = (dims.w or 0) - max(0, dims.ml or 0) - max(0, dims.mr or 0), (dims.h or 0) - max(0, dims.mt or 0) - max(0, dims.mb or 0)
	video[1], video[2], video[3], video[4] = max(0, dims.ml or 0), max(0, dims.mt or 0), max(0, dims.ml or 0) + w, max(0, dims.mt or 0) + h
	-- The size of a screenshot, unless the window shows the film at just that size.
	local sw, sh = out and out.dw or 0, out and out.dh or 0
	M.same = math.abs(sw - w) < 1 and math.abs(sh - h) < 1
	shot[1], shot[2] = M.same and 0 or sw, M.same and 0 or sh
	local hdr = params and (params.gamma == 'pq' or params.gamma == 'hlg')
	local live = M.mode == 'live' and vo == 'gpu-next' and params ~= nil and w > 1 and h > 1 and not hdr and not rotated
	if live ~= M.live then
		M.live = live
		if live then ensure() end
	end
end

function M.count() return count end
function M.start(p, s) palette, scale, count, M.places = p, s, 0, {} end
function M.palette() return palette end

local function rim(x0, y0, x1, y1, r, o, cut)
	local a = (palette.rim[1] + palette.rim[2]) / 2 * o
	local t = 0.5 * scale
	draw.raw(x0 + t, y0 + t, x1 - t, y1 - t, r - t, 'FFFFFF', 0, format('\\1a&HFF&\\bord%.2f\\3c&HFFFFFF&\\3a&H%02X&%s', t, math.floor((1 - a) * 255), cut or ''))
end

local function shade(x0, y0, x1, y1, r, o, cut)
	draw.raw(x0 - scale, y0 + 3 * scale, x1 + scale, y1 + 5 * scale, r + scale, '000000', 0.3 * M.shadow * palette.shadow * o, format('\\blur%.1f%s', 7 * scale, cut or ''))
end

local function by_hand(x0, y0, x1, y1, r, o, cut)
	local solid = M.mode == 'solid'
	local body = solid and 1 or (cut and max(M.glow and (palette.dark and 0.5 or 0.86) or 0, (palette.body[1] + palette.body[2]) / 2) or max(0.62, palette.body[2]))
	if M.shadow > 0 then
		shade(x0, y0, x1, y1, r, o, cut)
	end
	draw.raw(x0, y0, x1, y1, r, solid and palette.surface or palette.flat, body * o, cut)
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
	if M.live and count < MAX then
		panes[count + 1] = format('aura_x%d=%.2f,aura_y%d=%.2f,aura_w%d=%.2f,aura_h%d=%.2f,aura_r%d=%.2f,aura_o%d=%.3f',
			count, x0 - video[1], count, y0 - video[2], count, x1 - x0, count, y1 - y0, count, r, count, o)
		count = count + 1
		M.places[count] = {x0 - video[1], y0 - video[2], x1 - video[1], y1 - video[2]}
		-- A lot of text needs a calmer ground than a few icons.
		if over == 'menu' and palette.body[1] < 0.6 then draw.raw(x0, y0, x1, y1, r, palette.flat, 0.28 * o) end
		-- Drawn signs can cover the whole picture, and this glass with it.
		local signs = (M.signs.x > 0.5 or M.hold and M.behind.ready()) and 0.98 * o or 0
		if signs > 0 then
			-- Without the shader there is no shadow either.
			if M.rests and M.shadow > 0 then
				draw.raw(x0 - scale, y0 + 2 * scale, x1 + scale, y1 + 4 * scale, r + scale, '000000', min(1, 0.62 * M.shadow * palette.shadow) * o, format('\\blur%.1f', 8 * scale))
			end
			if M.behind and M.behind.pane(x0, y0, x1, y1, r, o, palette) then
				if over == 'menu' and palette.body[1] < 0.6 then draw.raw(x0, y0, x1, y1, r, palette.flat, 0.28 * o) end
				rim(x0, y0, x1, y1, r, o)
			else draw.raw(x0, y0, x1, y1, r, palette.flat, signs) end
		end
		-- Subtitles are drawn after the shader, so a line of them would run through the words on the glass.
		-- Lines stand in the middle; what is beside one stays as clear as it is.
		local mid, half = (video[1] + video[3]) / 2, M.line * (video[4] - video[2]) / 2
		-- What can lie on a line gets the glass that is used above signs, as soon as there is a picture for it.
		if signs == 0 and over and x1 > mid - half and x0 < mid + half and y1 > video[2] + (video[4] - video[2]) * 0.7 then
			M.crossing = true
			if M.lines and M.behind.pane(x0, y0, x1, y1, r, o, palette) then
				signs = 1
				if palette.body[1] < 0.6 then draw.raw(x0, y0, x1, y1, r, palette.flat, (over == 'menu' and 0.28 or 0.12) * o) end
				rim(x0, y0, x1, y1, r, o)
			end
		end
		local dense = M.subs > 0 and x1 > mid - half and x0 < mid + half and (over == 'menu' and 0.84 or over and 0.8 or M.subs == 2 and 0.66 or 0) * max(0, min(1, M.dense.x)) * o or 0
		-- They are nearly always at the bottom; what is higher up stays as clear as it is.
		if dense > signs and dense > 0.004 and y1 > video[2] + (video[4] - video[2]) * 0.7 then draw.raw(x0, y0, x1, y1, r, palette.flat, dense) end
		if x0 >= video[1] - 0.5 and y0 >= video[2] - 0.5 and x1 <= video[3] + 0.5 and y1 <= video[4] + 0.5 then return end
		by_hand(x0, y0, x1, y1, r, o, format('\\iclip(%d,%d,%d,%d)', video[1], video[2], video[3], video[4]))
	else
		by_hand(x0, y0, x1, y1, r, o)
	end
end

-- The options for the shader, or nil where there is none.
function M.finish()
	-- The shader stays in the list, so it has to be told to rest.
	if not M.live or M.rests then return used and 'aura_n=0' or nil end
	used = true
	for i = #panes, count + 1, -1 do panes[i] = nil end
	local t, b = palette.tint[1], palette.tint[2]
	local s = format('aura_n=%d,aura_sw=%d,aura_sh=%d,aura_blur=%.2f,aura_bend=%.2f,aura_fringe=%.2f', count, shot[1], shot[2], M.blur, M.bend, M.fringe)
	if count > 0 then
		s = format('%s,aura_k=%.3f,aura_sat=%.2f,aura_shadow=%.2f,aura_rim0=%.3f,aura_rim1=%.3f,aura_fit=%.3f,aura_tr=%.4f,aura_tg=%.4f,aura_tb=%.4f,aura_ta=%.3f,aura_br=%.4f,aura_bg=%.4f,aura_bb=%.4f,aura_ba=%.3f,%s',
			s, scale, palette.sat, M.shadow * palette.shadow, palette.rim[1], palette.rim[2], palette.fit, t[1], t[2], t[3], palette.body[1], b[1], b[2], b[3], palette.body[2], table.concat(panes, ','))
	end
	return s
end

return M
