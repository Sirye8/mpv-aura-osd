-- SHA-256 of a short text, for SponsorBlock: it gets the first letters of the sum of a video and never the video.
local ok, bit = pcall(require, 'bit')
if not ok then ok, bit = pcall(require, 'bit32') end
if not ok then return nil end
local band, bxor, bnot, rshift = bit.band, bit.bxor, bit.bnot, bit.rshift
local ror = bit.ror or bit.rrotate

local function primes(n)
	local t, c = {}, 2
	while #t < n do
		local is = true
		for _, p in ipairs(t) do if c % p == 0 then is = false break end end
		if is then t[#t + 1] = c end
		c = c + 1
	end
	return t
end
local K, H0 = {}, {}
for i, p in ipairs(primes(64)) do
	local r = p ^ (1 / 3)
	K[i] = math.floor((r - math.floor(r)) * 4294967296)
	if i <= 8 then local q = p ^ 0.5 H0[i] = math.floor((q - math.floor(q)) * 4294967296) end
end

return function(s)
	local n = #s
	s = s .. '\128' .. ('\0'):rep((55 - n) % 64) .. ('\0'):rep(4) .. string.char(math.floor(n / 2097152) % 256, math.floor(n / 8192) % 256, math.floor(n / 32) % 256, n * 8 % 256)
	local H = {unpack(H0)}
	for at = 1, #s, 64 do
		local w = {}
		for i = 1, 16 do local a, b, c, d = s:byte(at + i * 4 - 4, at + i * 4 - 1) w[i] = a * 16777216 + b * 65536 + c * 256 + d end
		for i = 17, 64 do
			local x, y = w[i - 15], w[i - 2]
			w[i] = (w[i - 16] + bxor(ror(x, 7), ror(x, 18), rshift(x, 3)) % 4294967296 + w[i - 7] + bxor(ror(y, 17), ror(y, 19), rshift(y, 10)) % 4294967296) % 4294967296
		end
		local a, b, c, d, e, f, g, h = unpack(H)
		for i = 1, 64 do
			local t1 = h + bxor(ror(e, 6), ror(e, 11), ror(e, 25)) % 4294967296 + bxor(band(e, f), band(bnot(e), g)) % 4294967296 + K[i] + w[i]
			local t2 = bxor(ror(a, 2), ror(a, 13), ror(a, 22)) % 4294967296 + bxor(band(a, b), band(a, c), band(b, c)) % 4294967296
			h, g, f, e, d, c, b, a = g, f, e, (d + t1) % 4294967296, c, b, a, (t1 + t2) % 4294967296
		end
		for i, v in ipairs({a, b, c, d, e, f, g, h}) do H[i] = (H[i] + v) % 4294967296 end
	end
	local out = {}
	for i = 1, 8 do out[i] = string.format('%04x%04x', math.floor(H[i] / 65536), H[i] % 65536) end
	return table.concat(out)
end
