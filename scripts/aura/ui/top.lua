-- The top of a window without a frame: its title, and the buttons of the window.
local A = require('lib/app')
local draw = require('lib/draw')
local text = require('lib/text')
local piece = require('ui/piece')
local M = {title = piece.new('top'), buttons = piece.new('top')}
local motion = require('lib/motion')
local min, max = math.min, math.max
local badged = motion.new(0)

function M.wanted()
	local o = A.opt.top_bar
	return o == 'always' or (o == 'no-border' and (A.p.fullscreen or A.p.border == false or A.p.title_bar == false))
end
function M.set(on, x) M.title:set(on, x) M.buttons:set(on, x) end
function M.point(x, y) M.title:point(x, y) M.buttons:point(x, y) end

function M.draw()
	if not (M.title:visible() or M.buttons:visible()) then return end
	local s, t = A.s, A.theme
	local m, h, pad = 14 * s, 42 * s, 5 * s
	local list = {
		{id = 'top-min', icon = 'minimize', tip = 'Minimize', action = function() A.run('cycle', 'window-minimized') end},
		{id = 'top-max', icon = (A.p.maximized or A.p.fullscreen) and 'restore' or 'maximize', tip = (A.p.maximized or A.p.fullscreen) and 'Restore' or 'Maximize',
			action = function() A.run('cycle', A.p.fullscreen and 'fullscreen' or 'window-maximized') end},
		{id = 'top-close', icon = 'close', tip = 'Close', action = function() A.leave('quit', function() A.run('quit') end) end},
	}
	local bw = 36 * s
	local w = #list * bw + 2 * pad
	local x = A.w - m - w
	if M.buttons:begin(x, m, w, h, h / 2) then
		A.zone({id = 'glass'}, x, m, x + w, m + h)
		for i, b in ipairs(list) do
			b.w = bw
			M.buttons:button(b, x + pad + (i - 1) * bw, m + h / 2, h)
			A.zones[#A.zones].below = m + h
		end
	end
	draw.home()
	local size = 14 * s
	local count = A.p.playlist_count > 1 and string.format('%d / %d', (A.p.playlist_pos or 0) + 1, A.p.playlist_count) or ''
	local cw = count ~= '' and text.width(count, 12.5 * s) + 12 * s or 0
	local to = A.opt.badges and 1 or 0
	if badged.to ~= to then motion.go(badged, to, 'near', 0.004) end
	local seen = max(0, badged.x)
	local badges, bw2 = seen > 0.01 and require('ui/around').badges() or {}, 0
	for _, b in ipairs(badges) do bw2 = bw2 + text.width(b, 11 * s, true) + 16 * s end
	if bw2 > 0 then cw = cw + (bw2 + 8 * s) * seen end
	local room = x - m - 8 * s - 36 * s - cw
	if room < 60 * s then return end
	local title = text.fit(A.p.title or 'mpv', size, true, room)
	local tw = min(room, text.width(title, size, true)) + cw + 36 * s
	if M.title:begin(m, m, tw, h, h / 2) then
		draw.text(m + 18 * s, m + h / 2, 4, size, title, t.ink, 1, true)
		local bx = m + tw - 18 * s - bw2 * seen - (count ~= '' and text.width(count, 12.5 * s) + 8 * s or 0)
		for _, b in ipairs(badges) do
			local w1 = text.width(b, 11 * s, true) + 11 * s
			local k = 0.5 + 0.5 * min(1, seen)
			draw.box(bx, m + h / 2 - 9 * s * k, bx + w1 * k, m + h / 2 + 9 * s * k, 6 * s * k, t.wash, (t.glow + 0.04) * min(1, seen))
			draw.text(bx + w1 * k / 2, m + h / 2, 5, 11 * s * k, b, t.ink, 0.9 * min(1, seen), true)
			bx = bx + (w1 + 5 * s) * seen
		end
		if count ~= '' then draw.text(m + tw - 18 * s, m + h / 2, 6, 12.5 * s, count, t.ink, t.faint) end
	end
	draw.home()
end

return M
