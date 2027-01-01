-- Pixels in memory. LuaJIT reads and writes them fast. Some builds of mpv, as the one of Ubuntu, have plain Lua, which
-- does the same a good deal slower, so what it makes is kept small (see `fast`).
local ok, ffi = pcall(require, 'ffi')
local M = {fast = ok}
local floor, char, byte = math.floor, string.char, string.byte

-- The bytes of a text, from 0. The text has to be kept as long as this is used.
function M.of(s)
	if ok then return ffi.cast('const uint8_t*', s) end
	return setmetatable({}, {__index = function(_, i) return byte(s, i + 1) end})
end
-- Room for n bytes, n whole numbers and n numbers, from 0.
function M.room(n) return ok and ffi.new('uint8_t[?]', n) or {} end
function M.wholes(n) return ok and ffi.new('int[?]', n) or {} end
function M.numbers(n) return ok and ffi.new('double[?]', n) or {} end
-- The first n bytes of such a room as a text.
function M.text(room, n)
	if ok then return ffi.string(room, n) end
	local out, part = {}, {}
	for i = 0, n - 1, 128 do
		local k = math.min(128, n - i)
		for j = 1, k do part[j] = floor(room[i + j - 1] or 0) end
		out[#out + 1] = char(unpack(part, 1, k))
	end
	return table.concat(out)
end

return M
