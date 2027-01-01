-- One accent makes the whole palette, after the shapes crate of Smooth (MIT or Apache-2.0).
local M = {}
local floor, max, min, abs = math.floor, math.max, math.min, math.abs

M.presets = {
	violet = '8f7bff', blue = '5aa2ff', teal = '3fd0b6', green = '5fd37a', amber = 'f5b34a',
	orange = 'ff8f57', red = 'ff6b6b', pink = 'ff7ab8', graphite = 'b9bcc6',
}

local function rgb(hex)
	return {tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255}
end
local function mix(a, b, t) return {a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t} end
local function luminance(c)
	local function f(v) return v <= 0.04045 and v / 12.92 or ((v + 0.055) / 1.055) ^ 2.4 end
	return 0.2126 * f(c[1]) + 0.7152 * f(c[2]) + 0.0722 * f(c[3])
end
local function contrast(a, b)
	local x, y = luminance(a), luminance(b)
	return (max(x, y) + 0.05) / (min(x, y) + 0.05)
end
local function hue(c)
	local mx, mn = max(c[1], c[2], c[3]), min(c[1], c[2], c[3])
	local d = mx - mn
	if d < 1e-5 then return 0, 0 end
	local h
	if mx == c[1] then h = ((c[2] - c[3]) / d) % 6 elseif mx == c[2] then h = (c[3] - c[1]) / d + 2 else h = (c[1] - c[2]) / d + 4 end
	return h * 60, 1
end
local function hsl(h, s, l)
	local c = (1 - abs(2 * l - 1)) * s
	local p = (h % 360) / 60
	local x = c * (1 - abs(p % 2 - 1))
	local m = l - c / 2
	local t = ({{c, x, 0}, {x, c, 0}, {0, c, x}, {0, x, c}, {x, 0, c}, {c, 0, x}})[floor(p) + 1]
	return {t[1] + m, t[2] + m, t[3] + m}
end

-- ASS wants blue first.
local function ass(c)
	local function q(v) return floor(max(0, min(1, v)) * 255 + 0.5) end
	return string.format('%02X%02X%02X', q(c[3]), q(c[2]), q(c[1]))
end
M.ass = ass
M.rgb = rgb

local white, black = {1, 1, 1}, {0, 0, 0}

-- `strength` is how much body the glass has, 0.1 to 0.95.
function M.make(name, accent, strength)
	local dark = name ~= 'light'
	local hex = M.presets[accent] or (accent:gsub('^#', ''))
	if not hex:match('^%x%x%x%x%x%x$') then hex = M.presets.violet end
	local a = rgb(hex)
	local h, s = hue(a)
	strength = max(0.1, min(0.95, strength))
	local p = {dark = dark}
	if dark then
		for _ = 1, 16 do
			if contrast(a, rgb('131318')) >= 5 then break end
			a = mix(a, white, 0.08)
		end
		p.ink, p.wash = ass(rgb('f6f6f8')), 'FFFFFF'
		p.dim, p.faint, p.track, p.glow, p.press = 0.68, 0.5, 0.16, 0.1, 0.17
		p.tint = {hsl(h, 0.16 * s, 0.075), hsl(h, 0.2 * s, 0.055)}
		p.body = {strength, min(strength + 0.08, 0.97)}
		p.solid = hsl(h, 0.1 * s, 0.09)
		p.rim = {0.16, 0.048}
		p.sat, p.shadow, p.fit = 1.5, 0.8, 0.46
	else
		strength = 1 - (1 - strength) * 0.62
		for _ = 1, 24 do
			if contrast(a, white) >= 4.5 then break end
			a = mix(a, black, 0.06)
		end
		p.ink, p.wash = ass(rgb('16161a')), '000000'
		p.dim, p.faint, p.track, p.glow, p.press = 0.7, 0.56, 0.12, 0.07, 0.12
		local base = hsl(h, 0.3 * s, 0.97)
		p.tint = {base, mix(base, hsl(h, 0.35 * s, 0.9), 0.6)}
		p.body = {strength, min(strength + 0.06, 0.97)}
		p.solid = hsl(h, 0.16 * s, 0.95)
		p.rim = {0.7, 0.21}
		p.sat, p.shadow, p.fit = 1.35, 0.5, -0.6
	end
	p.accent, p.accent_rgb = ass(a), a
	p.on_accent = contrast(a, rgb('101014')) >= contrast(a, white) and '141010' or 'FFFFFF'
	p.on_ink = dark and '1A1616' or 'FFFFFF'
	p.flat, p.surface = ass(mix(p.tint[1], p.tint[2], 0.5)), ass(p.solid)
	p.good, p.warn, p.bad = ass(rgb(dark and '4ade80' or '16a34a')), ass(rgb(dark and 'fbbf24' or 'b45309')), ass(rgb(dark and 'f87171' or 'dc2626'))
	return p
end

return M
