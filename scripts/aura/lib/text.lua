-- Widths from a table made with the fonts, so nothing has to be drawn to be measured.
local widths = require('lib/widths')
local M = {}

local function each(s) return s:gmatch('[%z\1-\127\194-\244][\128-\191]*') end
local function code(c)
	local a, b, d, e = c:byte(1, 4)
	if not b then return a end
	if not d then return (a - 192) * 64 + b - 128 end
	if not e then return (a - 224) * 4096 + (b - 128) * 64 + d - 128 end
	return (a - 240) * 262144 + (b - 128) * 4096 + (d - 128) * 64 + e - 128
end
local function advance(t, c)
	local u = code(c)
	return t[u] or (u >= 0x1100 and 1000 or 620)
end

-- The same texts are asked for in every frame.
local known, count = {{}, {}}, 0
function M.width(s, size, bold)
	local face = bold and 2 or 1
	local w = known[face][s]
	if not w then
		w = 0
		for c in each(s) do w = w + advance(widths[face], c) end
		if count >= 3000 then known, count = {{}, {}}, 0 end
		known[face][s] = w
		count = count + 1
	end
	return w * size / 1000
end

-- Cuts what does not fit and says so with three dots.
function M.fit(s, size, bold, room)
	if M.width(s, size, bold) <= room then return s end
	local t, out, w = widths[bold and 2 or 1], {}, M.width('…', size, bold)
	for c in each(s) do
		w = w + advance(t, c) * size / 1000
		if w > room then break end
		out[#out + 1] = c
	end
	return (table.concat(out):gsub('%s+$', '')) .. '…'
end

function M.escape(s)
	return (s:gsub('\\', '\\\239\187\191'):gsub('{', '\\{'):gsub('}', '\\}'):gsub('[\r\n]+', ' '):gsub('^ ', '\\h'))
end

function M.time(t)
	local sign = t < 0 and '-' or ''
	t = math.floor(math.abs(t) + 0.0001)
	local h, m, s = math.floor(t / 3600), math.floor(t / 60) % 60, t % 60
	return h > 0 and string.format('%s%d:%02d:%02d', sign, h, m, s) or string.format('%s%d:%02d', sign, m, s)
end

return M
