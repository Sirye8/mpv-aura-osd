-- How the picture looks: a few ready-made looks on top of mpv's own sliders, and the shaders of the person.
local mp = require('mp')
local keep = require('lib/keep')
local files = require('lib/files')
local M = {}

-- brightness, contrast, saturation, gamma; then warmth, faded blacks, corners, grain, teal and orange.
M.looks = {
	{'none', 'None'},
	{'vivid', 'Vivid', {0, 6, 22, 0}, {}},
	{'cinema', 'Cinematic', {-1, 7, -6, 0}, {teal = 1, corners = 0.35, fade = 0.15}},
	{'warm', 'Warm', {0, 2, 4, 0}, {warm = 0.55}},
	{'cold', 'Cold', {0, 4, -4, 0}, {warm = -0.5}},
	{'soft', 'Soft', {2, -6, -6, 4}, {fade = 0.6, warm = 0.15}},
	{'old', 'Old film', {0, 4, -38, 0}, {warm = 0.6, fade = 0.7, corners = 0.7, grain = 0.8}},
	{'mono', 'Black and white', {0, 10, -100, 0}, {grain = 0.3, corners = 0.25}},
	{'bright', 'Brighter dark scenes', {3, 0, 4, 14}, {}},
}
M.parts = {'warm', 'fade', 'corners', 'grain', 'teal'}
local path = mp.get_script_directory() .. '/shaders/aura-look.glsl'
local glass = mp.get_script_directory() .. '/shaders/aura-glass.glsl'
local sent = {}

local function active() for _, s in ipairs(mp.get_property_native('glsl-shaders') or {}) do if s == path then return true end end return false end
local function wanted() for _, k in ipairs(M.parts) do if (keep.get('picture', 'look_' .. k) or 0) ~= 0 then return true end end return false end
local function shade()
	local parts = {}
	for _, k in ipairs(M.parts) do
		local v = keep.get('picture', 'look_' .. k) or 0
		if sent[k] ~= v then sent[k] = v parts[#parts + 1] = string.format('look_%s=%.3f', k, v) end
	end
	local want, is = wanted(), active()
	if want and not is then mp.commandv('change-list', 'glsl-shaders', 'append', path)
	elseif is and not want then mp.commandv('change-list', 'glsl-shaders', 'remove', path) end
	if #parts > 0 then mp.commandv('change-list', 'glsl-shader-opts', 'add', table.concat(parts, ',')) end
end
for _, k in ipairs(M.parts) do keep.special['look_' .. k] = shade end
-- Profiles write the whole list.
mp.observe_property('glsl-shaders', 'native', function() if wanted() and not active() then mp.add_timeout(0, shade) end end)

local names = {'brightness', 'contrast', 'saturation', 'gamma'}
function M.use(name)
	for _, l in ipairs(M.looks) do
		if l[1] == name then
			if not l[3] then
				local mine = {}
				for _, n in ipairs(names) do mine[n] = true end
				for _, k in ipairs(M.parts) do mine['look_' .. k] = true end
				keep.reset('picture', mine)
				return
			end
			for i, n in ipairs(names) do keep.set('picture', n, l[3][i]) end
			for _, k in ipairs(M.parts) do keep.set('picture', 'look_' .. k, l[4][k] or 0) end
		end
	end
end
function M.current()
	for _, l in ipairs(M.looks) do
		if l[3] then
			local same = true
			for i, n in ipairs(names) do same = same and (keep.get('picture', n) or 0) == l[3][i] end
			for _, k in ipairs(M.parts) do same = same and math.abs((keep.get('picture', 'look_' .. k) or 0) - (l[4][k] or 0)) < 0.001 end
			if same then return l[1] end
		end
	end
	for _, n in ipairs(names) do if (keep.get('picture', n) or 0) ~= 0 then return 'own' end end
	return wanted() and 'own' or 'none'
end

--[[ Shaders of the person ]]

local utils = require('mp.utils')
function M.shaders()
	local found = {}
	local function walk(dir, rel, deep)
		for _, n in ipairs(utils.readdir(dir, 'files') or {}) do
			if n:lower():find('%.glsl$') or n:lower():find('%.hook$') then found[#found + 1] = {name = rel .. n:gsub('%.%w+$', ''), path = '~~/shaders/' .. rel .. n, full = files.join(dir, n)} end
		end
		if deep < 3 then for _, n in ipairs(utils.readdir(dir, 'dirs') or {}) do walk(files.join(dir, n), rel .. n .. '/', deep + 1) end end
	end
	walk(mp.command_native({'expand-path', '~~home/shaders'}), '', 0)
	table.sort(found, function(a, b) return a.name:lower() < b.name:lower() end)
	return found
end
local function plain(p) return (mp.command_native({'expand-path', p}):gsub('\\', '/'):lower()) end
function M.is_on(s)
	local me = plain(s.full)
	for _, o in ipairs(mp.get_property_native('glsl-shaders') or {}) do if plain(o) == me then return o end end
end
function M.switch(s, on)
	local there = M.is_on(s)
	if there and not on then mp.commandv('change-list', 'glsl-shaders', 'remove', there)
	elseif on and not there then
		mp.commandv('change-list', 'glsl-shaders', 'append', s.path)
		-- Ours is for what lies on top and has to come last.
		for _, o in ipairs(mp.get_property_native('glsl-shaders') or {}) do if o == glass then
			mp.commandv('change-list', 'glsl-shaders', 'remove', glass)
			break
		end end
	end
end
-- What the graphics card needs for one picture, in milliseconds.
function M.cost()
	local sum = 0
	for _, p in ipairs((mp.get_property_native('vo-passes') or {}).fresh or {}) do sum = sum + (p.avg or 0) end
	return sum / 1e6
end

return M
