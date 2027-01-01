-- Small pictures: taken from what is on screen, and shown on top of everything.
local mp = require('mp')
local A = require('lib/app')
local M = {W = 480, H = 270}
local max, min, floor = math.max, math.min, math.floor

-- The picture on screen, made small, cut to 16:9 and given round corners. Written to `path`, true when that worked.
function M.take(path, what)
	local ok, ffi = pcall(require, 'ffi')
	if not ok then return false end
	local shot = A.kept and what and A.kept.shot or A.grab_now(what or 'video')
	if not shot or not shot.data or shot.w < 16 or shot.h < 16 then return false end
	local W, H = M.W, M.H
	local src = ffi.cast('const uint8_t*', shot.data)
	local out = ffi.new('uint8_t[?]', W * H * 4)
	local cw, ch = shot.w, shot.h
	if cw / ch > W / H then cw = ch * W / H else ch = cw * H / W end
	local ox, oy = (shot.w - cw) / 2, (shot.h - ch) / 2
	local n = max(1, min(4, floor(cw / W)))
	local R = 21
	for y = 0, H - 1 do
		for x = 0, W - 1 do
			local b, g, r = 0, 0, 0
			for j = 0, n - 1 do
				local sy = min(shot.h - 1, floor(oy + (y + (j + 0.5) / n) * ch / H)) * shot.stride
				for i = 0, n - 1 do
					local at = sy + min(shot.w - 1, floor(ox + (x + (i + 0.5) / n) * cw / W)) * 4
					b, g, r = b + src[at], g + src[at + 1], r + src[at + 2]
				end
			end
			local dx, dy = max(0, R - x - 0.5, x + 0.5 - W + R), max(0, R - y - 0.5, y + 0.5 - H + R)
			local a = dx > 0 and dy > 0 and max(0, min(1, R - math.sqrt(dx * dx + dy * dy) + 0.5)) or 1
			local k, to = a / (n * n), (y * W + x) * 4
			out[to], out[to + 1], out[to + 2], out[to + 3] = b * k, g * k, r * k, a * 255
		end
	end
	local f = io.open(path, 'wb')
	if not f then return false end
	f:write(ffi.string(out, W * H * 4))
	f:close()
	return true
end

-- Gives a picture of the same size round corners, where it is.
function M.round(path)
	local ok, ffi = pcall(require, 'ffi')
	local f = ok and io.open(path, 'rb')
	if not f then return false end
	local s = f:read('*a')
	f:close()
	local W, H, R = M.W, M.H, 21
	if #s ~= W * H * 4 then return false end
	local out = ffi.new('uint8_t[?]', #s)
	ffi.copy(out, s, #s)
	for y = 0, H - 1 do
		for x = 0, W - 1 do
			local at = (y * W + x) * 4
			local dx, dy = max(0, R - x - 0.5, x + 0.5 - W + R), max(0, R - y - 0.5, y + 0.5 - H + R)
			local a = dx > 0 and dy > 0 and max(0, min(1, R - math.sqrt(dx * dx + dy * dy) + 0.5)) or 1
			if a < 1 then out[at], out[at + 1], out[at + 2] = out[at] * a, out[at + 1] * a, out[at + 2] * a end
			out[at + 3] = a * 255
		end
	end
	f = io.open(path, 'wb')
	if not f then return false end
	f:write(ffi.string(out, #s))
	f:close()
	return true
end

-- At most one for each id; without a file it goes.
local there = {}
function M.show(id, file, x, y, w, h)
	local key = file and string.format('%s %d %d %d %d', file, x, y, w, h)
	if there[id] == key then return end
	there[id] = key
	if key then mp.command_native_async({'overlay-add', tostring(id), string.format('%d', x), string.format('%d', y), file, '0', 'bgra', tostring(M.W), tostring(M.H), tostring(M.W * 4),
		string.format('%d', w), string.format('%d', h)}, function() end)
	else mp.command_native_async({'overlay-remove', tostring(id)}, function() end) end
end

return M
