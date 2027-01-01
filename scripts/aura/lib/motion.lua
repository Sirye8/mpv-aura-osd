-- Springs. A spring can be sent somewhere else while it moves and keeps its speed, so nothing jumps.
-- Values and maths after the motion crate of Smooth (MIT or Apache-2.0).
local M = {style = 'springy', speed = 1}

-- How hard each kind pulls, and its damping: 1 never overshoots, less bounces.
local kinds = {
	panel = {15, 0.78}, -- something growing into more
	retreat = {19, 1}, -- and shrinking back: a bounce on the way out looks like a mistake
	emerge = {23, 0.8}, -- coming in over the edge of the window
	near = {27, 0.7}, -- the same, close to the pointer
	sink = {20, 1}, -- going back over it
	follow = {22, 0.82}, -- things that follow the pointer
	rise = {30, 0.55}, -- glass lifting towards the pointer
	press = {42, 0.6}, -- giving way to a click, and coming back
	bounce = {25, 0.42}, -- something small that was let go
	slow = {4.2, 1}, -- a film that opens
	morph = {22, 0.82}, -- one look turning into another
	fade = {32, 1}, -- opacity and shade
}
M.kinds = kinds
local active = {}
local exp, sqrt, cos, sin, abs = math.exp, math.sqrt, math.cos, math.sin, math.abs

M.speeds = {relaxed = 0.72, normal = 1, snappy = 1.4}

function M.new(x) return {x = x, v = 0, to = x} end

-- Is there without moving.
function M.put(s, x)
	s.x, s.v, s.to, s.wait = x, 0, x, nil
	active[s] = nil
end

-- Sends a value somewhere, after a while if `delay` says so. `eps` is how close counts as there.
function M.go(s, to, kind, eps, delay)
	if s.to == to and not s.wait then return end
	if M.style == 'off' then return M.put(s, to) end
	local k = kinds[kind]
	s.to, s.w, s.z = to, k[1] * M.speed, M.style == 'calm' and 1 or k[2]
	s.eps = eps or 0.004
	s.wait = delay and delay > 0 and delay / M.speed or nil
	active[s] = true
end

-- A push without a new place to go.
function M.kick(s, velocity, kind, eps)
	if M.style ~= 'springy' then return end
	local k = kinds[kind]
	s.w, s.z, s.eps, s.v = k[1] * M.speed, k[2], eps or 0.004, s.v + velocity
	active[s] = true
end

function M.any() return next(active) ~= nil end

-- Moves everything by the time that passed. This is the exact solution, so a late frame lands where it should.
function M.step(dt)
	for s in pairs(active) do
		local t = dt
		if s.wait then
			s.wait = s.wait - dt
			t = -s.wait
			if t > 0 then s.wait = nil end
		end
		if t > 0 then
			local d, w, x, v = s.x - s.to, s.w, nil, nil
			if s.z < 1 then
				local zw = s.z * w
				local wd = w * sqrt(1 - s.z * s.z)
				local e, c, n = exp(-zw * t), cos(wd * t), sin(wd * t)
				local b = (s.v + zw * d) / wd
				x = e * (d * c + b * n)
				v = e * ((b * wd - zw * d) * c - (d * wd + zw * b) * n)
			else
				local e, b = exp(-w * t), s.v + w * d
				x = (d + b * t) * e
				v = (s.v - w * b * t) * e
			end
			if abs(x) < s.eps and abs(v) < s.eps * w then
				s.x, s.v = s.to, 0
				active[s] = nil
			else
				s.x, s.v = s.to + x, v
			end
		end
	end
end

function M.finish()
	for s in pairs(active) do M.put(s, s.to) end
end

return M
