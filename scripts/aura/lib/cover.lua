-- The picture of the music view: the cover, large, on a blur of itself. It is made once for a song and a window size,
-- and mpv shows it as the picture of the file. So it costs nothing while it is there, and panels are real glass on it.
local mp = require('mp')
local utils = require('mp.utils')
local theme = require('lib/theme')
local bytes = require('lib/bytes')
local M = {most = bytes.fast and 2560 or 1280}
local max, min, floor, sqrt = math.max, math.min, math.floor, math.sqrt
local MOST = bytes.fast and 1000 or 320

-- Any picture in memory, made smaller if it is large, as {w, h, data} with blue, green, red and nothing.
function M.keep(data, w, h, stride, step)
	step = step or 4
	local src = bytes.of(data)
	local k = max(1, max(w, h) / MOST)
	local W, H = floor(w / k + 0.5), floor(h / k + 0.5)
	local out, n = bytes.room(W * H * 4), max(1, min(4, math.ceil(k)))
	for y = 0, H - 1 do
		for x = 0, W - 1 do
			local a, b, c = 0, 0, 0
			for j = 0, n - 1 do
				local row = min(h - 1, floor((y + (j + 0.5) / n) * k)) * stride
				for i = 0, n - 1 do
					local at = row + min(w - 1, floor((x + (i + 0.5) / n) * k)) * step
					a, b, c = a + src[at], b + src[at + 1], c + src[at + 2]
				end
			end
			local to, q = (y * W + x) * 4, n * n
			if step == 3 then a, c = c, a end
			out[to], out[to + 1], out[to + 2] = a / q, b / q, c / q
		end
	end
	return {w = W, h = H, data = out}
end

-- A few strong colors of it for the visualizer, and a soft grid of all of it for the ground.
local GW, GH = 16, 9
function M.study(art)
	local grid, bins = {}, {}
	for i = 0, 35 do bins[i] = {0, 0, 0, 0, i} end
	for gy = 0, GH - 1 do
		for gx = 0, GW - 1 do
			local r, g, b, n = 0, 0, 0, 0
			for j = 0, 7 do
				for i = 0, 7 do
					-- The middle of a square cover fills a wide window.
					local u, v = (gx + (i + 0.5) / 8) / GW, (gy + (j + 0.5) / 8) / GH
					v = art.h * 0.5 + (v - 0.5) * min(art.h, art.w * 0.8)
					local at = (min(art.h - 1, floor(v)) * art.w + min(art.w - 1, floor(u * art.w))) * 4
					local bb, gg, rr = art.data[at] / 255, art.data[at + 1] / 255, art.data[at + 2] / 255
					r, g, b, n = r + rr, g + gg, b + bb, n + 1
					local hi, lo = max(rr, gg, bb), min(rr, gg, bb)
					local d = hi - lo
					if d > 0.1 and hi > 0.18 then
						local h = (hi == rr and ((gg - bb) / d) % 6 or hi == gg and (bb - rr) / d + 2 or (rr - gg) / d + 4) * 6
						local bin, weight = bins[floor(h) % 36], d * d
						bin[1], bin[2], bin[3], bin[4] = bin[1] + rr * weight, bin[2] + gg * weight, bin[3] + bb * weight, bin[4] + weight
					end
				end
			end
			grid[gy * GW + gx] = {r / n, g / n, b / n}
		end
	end
	-- Blurred once more, over neighbors.
	local soft = {}
	for y = 0, GH - 1 do
		for x = 0, GW - 1 do
			local c, n = {0, 0, 0}, 0
			for j = max(0, y - 2), min(GH - 1, y + 2) do
				for i = max(0, x - 2), min(GW - 1, x + 2) do
					local w = (3 - math.abs(i - x)) * (3 - math.abs(j - y))
					local g = grid[j * GW + i]
					for q = 1, 3 do c[q] = c[q] + g[q] * w end
					n = n + w
				end
			end
			soft[y * GW + x] = {c[1] / n, c[2] / n, c[3] / n}
		end
	end
	local order, colors = {}, {}
	for i = 0, 35 do if bins[i][4] > 2 then order[#order + 1] = bins[i] end end
	table.sort(order, function(a, b) return a[4] > b[4] end)
	for _, b in ipairs(order) do
		local far = true
		for _, c in ipairs(colors) do local d = math.abs(c.hue - b[5]) if min(d, 36 - d) < 4 then far = false end end
		if far and #colors < 3 then
			local c = {b[1] / b[4], b[2] / b[4], b[3] / b[4], hue = b[5]}
			-- Light enough to be seen on the dark ground.
			local l = 0.2126 * c[1] + 0.7152 * c[2] + 0.0722 * c[3]
			if l < 0.5 then local k = (0.5 - l) / (1 - l) for q = 1, 3 do c[q] = c[q] + (1 - c[q]) * k end end
			colors[#colors + 1] = c
		end
	end
	return {grid = soft, colors = colors}
end

-- Without a cover: a ground in one color.
function M.plain(rgb)
	local grid = {}
	for y = 0, GH - 1 do for x = 0, GW - 1 do
		local u, v = (x + 0.5) / GW - 0.25, (y + 0.5) / GH - 0.2
		local k = 0.18 + 0.75 * math.exp(-(u * u * 3 + v * v * 2))
		grid[y * GW + x] = {rgb[1] * k, rgb[2] * k, rgb[3] * k}
	end end
	return {grid = grid, colors = {}}
end

-- Paints it in slices and writes it to `path`. `at` is {x, y, size, radius} of the cover in the picture, `dim` how dark
-- the ground is. Calls done(ok); `still()` says whether anyone waits for it.
function M.paint(path, W, H, art, study, at, dim, still, done)
	-- LuaJIT is a lot faster with all of it at once. In plain Lua that would be a table of millions.
	local whole = bytes.fast
	local out, lines = bytes.room(W * (whole and H or 1) * 3), {string.format('P6\n%d %d\n255\n', W, H)}
	local grid = study.grid
	local cols = {}
	for x = 0, W - 1 do
		local u = max(0, min(GW - 1.0001, (x + 0.5) / W * GW - 0.5))
		local i = floor(u)
		local f = u - i
		cols[x] = {i, f * f * (3 - 2 * f)}
	end
	local ci, cf = bytes.wholes(W), bytes.numbers(W)
	for x = 0, W - 1 do ci[x], cf[x] = cols[x][1], cols[x][2] end
	local row = bytes.numbers((GW + 1) * 3)
	local y, seed = 0, 1
	local cx, cy, size, R = 0, 0, 0, 0
	if at then cx, cy, size, R = at[1], at[2], at[3], at[4] end
	local reach = size * 0.16
	local aw, ah, crop = art and art.w or 1, art and art.h or 1, art and min(art.w, art.h) or 1
	local function line(y)
		local v = max(0, min(GH - 1.0001, (y + 0.5) / H * GH - 0.5))
		local j = floor(v)
		local f = v - j
		f = f * f * (3 - 2 * f)
		for i = 0, GW do
			local k = min(i, GW - 1)
			local a, b = grid[j * GW + k], grid[min(GH - 1, j + 1) * GW + k]
			for q = 0, 2 do row[i * 3 + q] = (a[q + 1] + (b[q + 1] - a[q + 1]) * f) * 255 end
		end
		-- Darker towards the bottom, where the controls are.
		local light = (1 - dim) * (1.06 - 0.34 * (y / H) ^ 1.5)
		local row_at = whole and y or 0
		local qy = math.abs(y + 0.5 - cy - size / 2) - size / 2 + R
		for x = 0, W - 1 do
			local i, t = ci[x] * 3, cf[x]
			local r = (row[i] + (row[i + 3] - row[i]) * t) * light
			local g = (row[i + 1] + (row[i + 4] - row[i + 1]) * t) * light
			local b = (row[i + 2] + (row[i + 5] - row[i + 2]) * t) * light
			if size > 0 then
				local qx = math.abs(x + 0.5 - cx - size / 2) - size / 2 + R
				local ox, oy = max(0, qx), max(0, qy)
				local d = sqrt(ox * ox + oy * oy) + min(0, max(qx, qy)) - R
				if d < reach then
					-- A shadow that falls a little.
					local sy = max(0, qy - size * 0.035)
					local sd = sqrt(ox * ox + sy * sy) + min(0, max(qx, qy)) - R
					local k = max(0, 1 - max(0, sd) / reach)
					local shade = 1 - 0.5 * k * k
					r, g, b = r * shade, g * shade, b * shade
					local a = max(0, min(1, 0.5 - d))
					if a > 0 then
						local ar, ag, ab
						if art then
							local u, v2 = (x + 0.5 - cx) / size * crop + (aw - crop) / 2 - 0.5, (y + 0.5 - cy) / size * crop + (ah - crop) / 2 - 0.5
							u, v2 = max(0, min(aw - 1.001, u)), max(0, min(ah - 1.001, v2))
							local u0, v0 = floor(u), floor(v2)
							local fu, fv = u - u0, v2 - v0
							local p = (v0 * aw + u0) * 4
							local px, py = aw > 1 and 4 or 0, ah > 1 and aw * 4 or 0
							local w0, w1, w2, w3 = (1 - fu) * (1 - fv), fu * (1 - fv), (1 - fu) * fv, fu * fv
							local s = art.data
							ab = s[p] * w0 + s[p + px] * w1 + s[p + py] * w2 + s[p + px + py] * w3
							ag = s[p + 1] * w0 + s[p + px + 1] * w1 + s[p + py + 1] * w2 + s[p + px + py + 1] * w3
							ar = s[p + 2] * w0 + s[p + px + 2] * w1 + s[p + py + 2] * w2 + s[p + px + py + 2] * w3
						else ar, ag, ab = r + 26, g + 26, b + 28 end
						r, g, b = r + (ar - r) * a, g + (ag - g) * a, b + (ab - b) * a
					end
				end
			end
			-- A little noise, or a slow change of color shows steps.
			seed = (seed * 1103515245 + 12345) % 2147483648
			local n = seed / 2147483648
			local to = (row_at * W + x) * 3 -- written like this, as LuaJIT makes other forms of it much slower
			out[to], out[to + 1], out[to + 2] = max(0, min(255, r + n)), max(0, min(255, g + n)), max(0, min(255, b + n))
		end
		if not whole then lines[#lines + 1] = bytes.text(out, W * 3) end
	end
	local function step()
		if not still() then return end
		local stop = mp.get_time() + 0.006
		while y < H do
			line(y)
			y = y + 1
			if mp.get_time() > stop then return mp.add_timeout(0.001, step) end
		end
		local f = io.open(path, 'wb')
		if not f then return done(false) end
		if whole then lines[2] = bytes.text(out, W * H * 3) end
		f:write(table.concat(lines))
		f:close()
		done(true)
	end
	step()
end

-- A picture from the web or a file, through ffmpeg. Calls done(art) or done().
function M.load(from, done)
	mp.command_native_async({name = 'subprocess', playback_only = true, capture_stdout = true, capture_stderr = true, capture_size = 16 * 1024 * 1024, args = {
		'ffmpeg', '-v', 'error', '-nostdin', '-i', from, '-frames:v', '1', '-vf', 'scale=800:800:force_original_aspect_ratio=decrease', '-pix_fmt', 'rgb24', '-c:v', 'ppm', '-f', 'image2pipe', '-'}}, function(fine, r)
		local s = fine and r and r.status == 0 and r.stdout or ''
		local w, h, at = s:match('^P6%s+(%d+)%s+(%d+)%s+255%s()')
		if not w or #s - at + 1 < w * h * 3 then return done() end
		local body = s:sub(at)
		done(M.keep(body, tonumber(w), tonumber(h), w * 3, 3))
	end)
end

function M.file()
	local dir = mp.get_property('platform') == 'windows' and (os.getenv('TEMP') or os.getenv('TMP')) or os.getenv('TMPDIR') or '/tmp'
	return utils.join_path(dir or '.', string.format('mpv-aura-osd-%d.ppm', utils.getpid()))
end

return M
