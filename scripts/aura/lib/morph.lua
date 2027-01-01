-- The look on screen. When options change it turns into the new one instead of jumping there. There is one way for all of
-- it, so that several changes arrive together, and one that comes in between goes on from what is seen at that moment.
local A = require('lib/app')
local motion = require('lib/motion')
local glass = require('lib/glass')
local draw = require('lib/draw')
-- All of it follows one spring: `way` goes from the old look to the new one, and `push` is what the speed that things
-- had still does to them. mpv-rich-presence moves its panel in the same way.
local M = {way = motion.new(1), push = motion.new(0), words = motion.new(1), on = false}
local floor, max, min, huge = math.floor, math.max, math.min, math.huge
local from, to, now, speeds
local font -- the one that is waited for

local function parts(c) return {tonumber(c:sub(1, 2), 16), tonumber(c:sub(3, 4), 16), tonumber(c:sub(5, 6), 16)} end
local function is_color(a) return type(a) == 'string' and #a == 6 and not a:find('%X') end
-- A share stays between 0 and 1, and a size does not get below nothing. Else it may go a little too far and come back.
local function number(a, b, v, x, y, most)
	local low = min(a, b)
	return max(low >= 0 and 0 or -huge, min(most or low >= 0 and max(a, b) <= 1 and 1 or huge, a + (b - a) * x + (v or 0) * y))
end
local function mix(a, b, v, x, y, name)
	if type(b) == 'number' and type(a) == 'number' then
		-- From the limit on bright glass to the one on dark glass there is only a way through no limit at all.
		if name == 'fit' and a * b < 0 then
			local t = max(0, min(1, x))
			if t < 0.5 then return a + ((a > 0 and 1 or 0) - a) * t * 2 end
			local none = b > 0 and 1 or 0
			return none + (b - none) * (t * 2 - 1)
		end
		return number(a, b, v, x, y)
	elseif type(b) == 'table' and type(a) == 'table' then
		local out = {}
		for k, one in pairs(b) do out[k] = a[k] == nil and one or mix(a[k], one, v and v[k], x, y, k) end
		return out
	elseif is_color(a) and is_color(b) then
		local p, q, c = parts(a), parts(b), {}
		for i = 1, 3 do c[i] = floor(number(p[i], q[i], v and v[i], x, y, 255) + 0.5) end
		return string.format('%02X%02X%02X', c[1], c[2], c[3])
	end
	if x < 0.5 then return a end
	return b
end
-- How fast each of them is on its way.
local function speed(a, b, v, x, y)
	if type(b) == 'number' and type(a) == 'number' then return (b - a) * x + (v or 0) * y
	elseif type(b) == 'table' and type(a) == 'table' then
		local out = {}
		for k, one in pairs(b) do if a[k] ~= nil then out[k] = speed(a[k], one, v and v[k], x, y) end end
		return out
	elseif is_color(a) and is_color(b) then return speed(parts(a), parts(b), v, x, y) end
end
local function same(a, b)
	if type(a) ~= 'table' or type(b) ~= 'table' then return a == b end
	for k, v in pairs(a) do if not same(v, b[k]) then return false end end
	for k in pairs(b) do if a[k] == nil then return false end end
	return true
end

local function wear()
	A.theme, A.s, A.look = now.theme, now.s, now.look
	for k, v in pairs(now.glass) do glass[k] = v end
	-- While the blur comes or goes, the shader does all of it.
	glass.glides = M.on and (now.glass.plain < 1 or to.glass.plain < 1)
	glass.again()
end

-- `look` has theme, glass, look (the other numbers) and s. `still` is for the first one and for what nobody sees.
function M.set(look, name, still)
	still = still or not now or motion.style == 'off'
	font = name
	if still then draw.font = name motion.put(M.words, 1) end
	if to and same(to, look) then return end
	if still then
		M.on, now, from, to, speeds = false, look, look, look, nil
		motion.put(M.way, 1)
		motion.put(M.push, 0)
		return wear()
	end
	speeds = M.on and speed(from, to, speeds, M.way.v, M.push.v) or nil
	from, to = now, look
	motion.put(M.way, 0)
	motion.go(M.way, 1, 'morph', 0.002)
	motion.put(M.push, 1)
	motion.go(M.push, 0, 'morph', 0.0002)
	M.push.x, M.push.v = 0, speeds and 1 or 0
	M.on = true
	wear()
end
-- The window has another size: what is on its way stays so.
function M.size(s)
	if not to or to.s == s then return end
	local k = s / to.s
	if from ~= to then from.s = from.s * k end
	if speeds and speeds.s then speeds.s = speeds.s * k end
	to.s, now.s = s, now.s * k
	A.s = now.s
end
function M.final() return to end

-- Once for each frame. Calls `done` when the new look is there.
function M.step(done)
	-- There is nothing between two fonts: the words go, and come back in the other one.
	if font and font ~= draw.font then
		motion.go(M.words, 0, 'fade')
		if M.words.x <= 0.12 then draw.font = font end
	elseif M.words.to ~= 1 then motion.go(M.words, 1, 'fade') end
	draw.seen = max(0, min(1, M.words.x))
	if not M.on then return end
	if glass.waits then M.way.x, M.way.v, M.push.x, M.push.v = 0, 0, 0, speeds and 1 or 0 end
	if M.way.x == 1 and M.way.v == 0 and M.push.x == 0 and M.push.v == 0 then
		M.on, now, from, speeds = false, to, to, nil
		wear()
		return done()
	end
	now = mix(from, to, speeds, M.way.x, M.push.x)
	wear()
end

return M
