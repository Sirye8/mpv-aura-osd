-- One accent makes the whole palette, after the shapes crate of Smooth (MIT or Apache-2.0).
local M = {}
local floor, max, min, abs = math.floor, math.max, math.min, math.abs

M.presets = {
	violet = '8f7bff', blue = '5aa2ff', teal = '3fd0b6', green = '5fd37a', amber = 'f5b34a',
	orange = 'ff8f57', red = 'ff6b6b', pink = 'ff7ab8', graphite = 'b9bcc6',
}

-- Name, whether it is dark, its ground, its words and its own accent.
M.themes = {
	dark = {'Dark', true}, light = {'Light', false},
	black = {'Black', true, '000000', 'f2f2f4', '8f7bff'},
	nord = {'Nord', true, '2e3440', 'eceff4', '88c0d0'},
	catppuccin = {'Catppuccin', true, '1e1e2e', 'cdd6f4', 'cba6f7'},
	latte = {'Catppuccin Latte', false, 'eff1f5', '4c4f69', '8839ef'},
	dracula = {'Dracula', true, '282a36', 'f8f8f2', 'bd93f9'},
	rosepine = {'Rosé Pine', true, '191724', 'e0def4', 'ebbcba'},
	dawn = {'Rosé Pine Dawn', false, 'faf4ed', '575279', 'd7827e'},
	gruvbox = {'Gruvbox', true, '282828', 'ebdbb2', 'fabd2f'},
	tokyonight = {'Tokyo Night', true, '1a1b26', 'c0caf5', '7aa2f7'},
	everforest = {'Everforest', true, '2d353b', 'd3c6aa', 'a7c080'},
	solarized = {'Solarized', true, '002b36', 'eee8d5', '268bd2'},
	paper = {'Paper', false, 'fbf7ee', '2b2a27', '5f6f52'},
	contrast = {'High contrast', true, '000000', 'ffffff', 'ffe14d'},
}
M.order = {'system', 'dark', 'light', 'contrast', 'black', 'nord', 'catppuccin', 'latte', 'dracula', 'rosepine', 'dawn', 'gruvbox', 'tokyonight', 'everforest', 'solarized', 'paper', 'custom'}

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
function M.hex(c) local b = ass(c) return (b:sub(5, 6) .. b:sub(3, 4) .. b:sub(1, 2)):lower() end
function M.from_hsl(h, s, l) return M.hex(hsl(h, s, l)) end
function M.to_hsl(hex)
	local c = rgb(hex)
	local h, on = hue(c)
	local hi, lo = max(c[1], c[2], c[3]), min(c[1], c[2], c[3])
	local l = (hi + lo) / 2
	return h, on == 0 and 0 or (hi - lo) / max(1e-4, 1 - abs(2 * l - 1)), l
end
function M.is_hex(s) return type(s) == 'string' and s:match('^%x%x%x%x%x%x$') ~= nil end

local white, black = {1, 1, 1}, {0, 0, 0}

-- `strength` is how much body the glass has, 0.1 to 0.95. `own` has the ground and the words of a theme of one's own,
-- `found` the color of the cover or the film. `o` has the highlight and the color of the glass, around 1.
function M.make(name, accent, strength, own, found, o)
	o = o or {highlight = 1, color = 1}
	if name == 'system' then name = o.system and o.system.light and 'light' or 'dark' end
	local base = M.themes[name] or M.themes.dark
	if name == 'custom' and own and M.is_hex(own.ground) and M.is_hex(own.ink) then
		base = {'Your own', luminance(rgb(own.ground)) < 0.3, own.ground, own.ink, M.presets.violet}
	end
	local dark = base[2]
	if accent == 'theme' then accent = base[5] or 'violet'
	elseif accent == 'picture' then accent = found or base[5] or 'violet'
	elseif accent == 'system' then accent = o.system and o.system.accent or base[5] or 'violet' end
	local hex = M.presets[accent] or (accent:gsub('^#', ''))
	if not hex:match('^%x%x%x%x%x%x$') then hex = M.presets.violet end
	local a = rgb(hex)
	local h, s = hue(a)
	strength = max(0.1, min(0.95, strength))
	-- Whether the glass is so clear that words need more ground.
	local p = {dark = dark, extra = strength < 0.6 and 1 or 0, heavy = dark and 0.5 or 0.86, seen = dark and 0.66 or 0.45, gleam = dark and 0.3 or 0.22}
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
		p.extra = strength < 0.6 and 1 or 0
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
	if base[3] then
		local g = rgb(base[3])
		-- On glass the ground has to be a little deeper than on a page, or the words lose out to the film.
		p.tint = dark and {mix(g, black, 0.25), mix(g, black, 0.4)} or {g, mix(g, black, 0.05)}
		p.solid = g
		p.ink = ass(rgb(base[4]))
	end
	p.rim[1], p.rim[2] = min(1, p.rim[1] * o.highlight), min(1, p.rim[2] * o.highlight)
	p.sat = p.sat * o.color
	-- For eyes that need it: nothing pale, clear lines, and no film behind the words.
	if name == 'contrast' then
		p.contrast = true
		p.dim, p.faint, p.track, p.glow, p.press = 0.94, 0.88, 0.34, 0.2, 0.3
		p.tint, p.solid, p.rim = {{0, 0, 0}, {0, 0, 0}}, {0, 0, 0}, {0.7, 0.7}
	end
	p.accent, p.accent_rgb = ass(a), a
	p.on_accent = contrast(a, rgb('101014')) >= contrast(a, white) and '141010' or 'FFFFFF'
	p.on_ink = dark and '1A1616' or 'FFFFFF'
	p.flat, p.surface = ass(mix(p.tint[1], p.tint[2], 0.5)), ass(p.solid)
	p.good, p.warn, p.bad = ass(rgb(dark and '4ade80' or '16a34a')), ass(rgb(dark and 'fbbf24' or 'b45309')), ass(rgb(dark and 'f87171' or 'dc2626'))
	return p
end

return M
