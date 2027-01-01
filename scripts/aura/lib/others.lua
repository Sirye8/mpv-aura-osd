-- Where Rich Presence has its panel and its questions, so that ours keep out of their way. It tells the shader
-- behind them where they are, which is what we read. Without that shader we don't know.
local mp = require('mp')
local A = require('lib/app')
local M = {boxes = {}, need = function() return false end}
local there, asking, told = false, false, false
local abs, tonumber = math.abs, tonumber

local function look()
	if asking then return end
	asking = true
	mp.command_native_async({'expand-text', '${=glsl-shader-opts}'}, function(ok, list)
		asking = false
		local v, boxes = {}, {}
		for k, n in (ok and list or ''):gmatch('panel%-%l+/(rp%d?_%l+)=([%d.%-]+)') do v[k] = tonumber(n) end
		local dx, dy = math.max(0, A.p.dims.ml or 0), math.max(0, A.p.dims.mt or 0)
		if there then
			for _, k in ipairs({'rp_', 'rp2_', 'rp3_'}) do
				local x0, y0, x1, y1 = v[k .. 'left'], v[k .. 'top'], v[k .. 'right'], v[k .. 'bottom']
				if x0 and y0 and x1 and y1 and x1 - x0 > 1 and y1 - y0 > 1 then boxes[#boxes + 1] = {x0 + dx, y0 + dy, x1 + dx, y1 + dy} end
			end
		end
		local same = #boxes == #M.boxes
		for i, b in ipairs(boxes) do for j = 1, 4 do same = same and abs(b[j] - M.boxes[i][j]) < 1 end end
		if not same then M.boxes = boxes A.request() end
	end)
end

-- Its panels also come and go while ours are there.
local timer
timer = mp.add_periodic_timer(0.2, function() if there and M.need() then look() else timer:kill() end end)
timer:kill()
function M.look()
	if not there then return end
	look()
	timer:resume()
end

mp.observe_property('glsl-shaders', 'native', function(_, list)
	there = false
	if told then return end
	for _, s in ipairs(list or {}) do if s:find('panel%-blur%.glsl$') or s:find('panel%-frost%.glsl$') then there = true end end
	if not there then
		if #M.boxes > 0 then M.boxes = {} A.request() end
	elseif M.need() then M.look() end
end)

local function hit(x, y, w, h)
	local gap = 8 * A.s
	for _, b in ipairs(M.boxes) do if x < b[3] + gap and x + w > b[1] - gap and y < b[4] + gap and y + h > b[2] - gap then return b end end
end

-- The nearest place to the side that is free, or the same one when there is none.
function M.beside(x, y, w, h)
	if not hit(x, y, w, h) then return x end
	local best
	local gap, edge = 10 * A.s, 14 * A.s
	for _, b in ipairs(M.boxes) do
		for _, to in ipairs({b[3] + gap, b[1] - gap - w}) do
			if to >= edge and to + w <= A.w - edge and not hit(to, y, w, h) and (not best or abs(to - x) < abs(best - x)) then best = to end
		end
	end
	return best or x
end

-- The same downwards (or upwards, for what comes from the bottom).
function M.below(x, y, w, h, up)
	for _ = 1, 3 do
		local b = hit(x, y, w, h)
		if not b then break end
		y = up and b[2] - 10 * A.s - h or b[4] + 10 * A.s
	end
	return y
end

-- With the link there is nothing to guess: they are told to us.
function M.set(list)
	told, there = true, false
	timer:kill()
	M.boxes = {}
	for _, b in ipairs(list) do if type(b) == 'table' and b[4] then M.boxes[#M.boxes + 1] = b end end
	A.request()
end

return M
