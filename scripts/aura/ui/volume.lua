-- The slider at the right edge.
local A = require('lib/app')
local motion = require('lib/motion')
local draw = require('lib/draw')
local lit = require('lib/lit')
local piece = require('ui/piece')
local M = {glass = piece.new('right')}
local level = motion.new(0)
local max, min, floor = math.max, math.min, math.floor

function M.icon()
	local v = A.p.volume
	return (A.p.mute or v == 0) and 'volume_mute' or v < 34 and 'volume_none' or v < 67 and 'volume_low' or 'volume_high'
end

function M.area()
	local s = A.s
	local w, h = 46 * s, min(236 * s, A.h * 0.5)
	return A.w - 14 * s - w, (A.h - h) / 2, w, h
end
function M.fits() return A.opt.volume == 'right' and A.p.has_audio and A.h > 260 * A.s end
function M.set(on) M.glass:set(on) end
function M.point(x, y) M.glass:point(x, y) end

local function set_from(y, y0, y1)
	local v = max(0, min(1, (y1 - y) / (y1 - y0))) * A.p.volume_max
	if math.abs(v - 100) < 2.5 then v = 100 end
	A.run('no-osd', 'set', 'volume', floor(v + 0.5))
	if A.p.mute and v > 0 then A.run('no-osd', 'set', 'mute', 'no') end
end

function M.draw()
	local g = M.glass
	if not g:visible() then return end
	local s, t = A.s, A.theme
	local x, y, w, h = M.area()
	local target = A.p.volume / A.p.volume_max
	if level.to ~= target then motion.go(level, target, 'follow', 0.001) end
	if not g:begin(x, y, w, h, w / 2) then return end
	local pad = 5 * s
	local ix, iy, iw = x + pad, y + pad, w - 2 * pad
	local top, bottom = iy + 26 * s, y + h - pad
	local v = max(0, min(1.02, level.x))
	-- The track, and the part of it that is filled.
	draw.box(ix, top, ix + iw, bottom, iw / 2, t.wash, t.track * 0.6)
	draw.clip(ix, top, ix + iw, bottom, iw / 2)
	local fy = bottom - (bottom - top) * v
	local on = A.p.mute and t.wash or (A.p.volume > 100 and t.warn or t.accent)
	draw.box(ix, fy, ix + iw, bottom + iw, 9 * s, on, A.p.mute and 0.3 or 1)
	draw.clip()
	if A.p.volume_max > 100 then
		local my = bottom - (bottom - top) * 100 / A.p.volume_max
		draw.box(ix + iw - 9 * s, my - s * 0.75, ix + iw - 3 * s, my + s * 0.75, s * 0.75, fy < my and t.on_accent or t.ink, 0.6)
	end
	draw.text(x + w / 2, iy + 11 * s, 5, 13 * s, tostring(floor(A.p.volume + 0.5)), t.ink, A.p.mute and t.faint or 1, true)
	local cy = bottom - 18 * s
	local on_color = not A.p.mute and fy < cy
	local glow = lit.of('mute')
	if glow > 0 then draw.circle(x + w / 2, cy, 14 * s * (0.8 + 0.2 * glow), on_color and t.on_accent or t.wash, (on_color and 0.16 or t.press) * glow) end
	draw.icon(M.icon(), x + w / 2, cy, 19 * s * (1 + 0.06 * glow), on_color and t.on_accent or t.ink, 1)
	local _, wy0 = draw.at(ix, top)
	local _, wy1 = draw.at(ix, bottom)
	A.zone({
		id = 'volume', wheel = function(way) A.run('no-osd', 'add', 'volume', way * A.opt.volume_step) end,
		press = function(_, py) g:push(true) set_from(py, wy0, wy1) end,
		drag = function(_, py) set_from(py, wy0, wy1) end,
		release = function() g:push(false) end,
	}, x, y, x + w, y + h)
	A.zone({
		id = 'mute', wheel = function(way) A.run('no-osd', 'add', 'volume', way * A.opt.volume_step) end,
		press = function() g:push(true) end,
		release = function(_, _, inside) g:push(false) if inside then A.run('no-osd', 'cycle', 'mute') end end,
	}, ix, cy - 16 * s, ix + iw, bottom)
	draw.home()
end

return M
