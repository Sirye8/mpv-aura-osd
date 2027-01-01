-- The small glass above what the pointer is on: a name for buttons; time, chapter and picture for the timeline.
local mp = require('mp')
local A = require('lib/app')
local motion = require('lib/motion')
local draw = require('lib/draw')
local glass = require('lib/glass')
local text = require('lib/text')
local M = {}
local show, content = motion.new(0), nil
local shown_thumb
local timer = mp.add_timeout(0.4, function()
	if content then motion.go(show, 1, 'near', 0.003) A.request() end
end)
timer:kill()
local floor, max, min = math.floor, math.max, math.min

-- Without waiting for mpv, which can be busy with a picture.
local function ask(...) mp.command_native_async({'script-message-to', 'thumbfast', ...}, function() end) end
local function clear_thumb()
	if shown_thumb then
		shown_thumb = nil
		ask('clear')
	end
end

-- The first picture of a film takes half a second, as its maker has to start. So it is asked for one with the bar already,
-- without a place, which shows nothing.
local woken = false
mp.register_event('start-file', function() woken = false end)
function M.wake()
	local th = A.thumb
	if woken or th.disabled or (th.width or 0) <= 0 then return end
	woken = true
	ask('thumb', tostring(A.position()), '', '')
end

function M.hide()
	timer:kill()
	motion.go(show, 0, 'retreat', 0.003)
	clear_thumb()
end

function M.button(label, x, y, below)
	if not A.opt.tooltips then return end
	clear_thumb()
	content = {label = label, x = x, y = y, below = below}
	-- Once one is open, the next comes at once.
	if show.x > 0.3 then motion.go(show, 1, 'near', 0.003) else timer:kill() timer:resume() end
end

function M.time(at, label, chapter, x, y)
	timer:kill()
	content = {time = label, label = chapter, x = x, y = y, at = at}
	motion.go(show, 1, 'near', 0.003)
end

function M.draw()
	local v = show.x
	M.box = nil
	if v <= 0.003 or not content then return end
	local s, t, c = A.s, A.theme, content
	local th = A.thumb
	local tw, hh = 0, 0
	if c.at and not th.disabled and (th.width or 0) > 0 then tw, hh = th.width, th.height end
	local pad = 5 * s
	local size = 13 * s
	local room = max(tw, (c.time and 230 or 340) * s)
	local label = c.label and c.label ~= '' and text.fit(c.label, size, false, room)
	local w = max(tw + 2 * pad, (label and text.width(label, size) or 0) + 22 * s, c.time and text.width(c.time, size, true) + 22 * s or 0)
	local lines = (label and 1 or 0) + (c.time and 1 or 0)
	local h = lines * 17 * s + 11 * s + (tw > 0 and hh + pad or 0)
	local m = 8 * s
	local x = floor(max(m, min(A.w - m - w, c.x - w / 2)) + 0.5)
	local y = floor((c.below and c.y + 9 * s or c.y - 9 * s - h) + 0.5)
	-- Where it will be when it is all there, for what has to make room.
	if show.to == 1 and not c.below then M.box = {x, y, x + w, y + h} end
	draw.place(c.x, c.below and y or y + h, v < 1 and 0.6 + 0.4 * v or v, 0, 0, min(1, v * 1.4))
	glass.pane(x, y, w, h, min(14 * s, h / 2), min(1, v * 1.4), true)
	local ty = y + h - 5.5 * s - 8.5 * s
	if c.time then
		draw.text(x + w / 2, ty, 5, size, c.time, t.ink, 1, true)
		ty = ty - 17 * s
	end
	if label then draw.text(x + w / 2, ty, 5, size, label, t.ink, c.time and t.dim or 0.95) end
	draw.home()
	if tw > 0 and show.to == 1 then
		local px, py = floor(x + (w - tw) / 2 + 0.5), floor(y + pad + 0.5)
		local key = floor(c.at * 10) .. ':' .. px .. ':' .. py
		if key ~= shown_thumb then
			shown_thumb = key
			ask('thumb', tostring(c.at), tostring(px), tostring(py))
		end
	end
end

return M
