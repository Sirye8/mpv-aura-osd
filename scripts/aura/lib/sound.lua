-- Filters for the sound. They carry a name of ours, so that filters of the person are never touched.
local mp = require('mp')
local keep = require('lib/keep')
local M = {}

M.bands = {60, 170, 350, 1000, 3000, 6000, 12000, 16000}
M.presets = {
	{'flat', 'Flat', {0, 0, 0, 0, 0, 0, 0, 0}},
	{'bass', 'More bass', {6, 5, 2, 0, 0, 0, 0, 0}},
	{'treble', 'More treble', {0, 0, 0, 0, 2, 4, 5, 5}},
	{'voice', 'Clear voices', {-4, -3, 0, 3, 5, 3, 0, -1}},
	{'film', 'Film', {4, 2, -1, 1, 2, 2, 3, 2}},
	{'music', 'Music', {4, 2, 0, -1, 0, 2, 3, 3}},
	{'small', 'Small speakers', {-5, 2, 4, 2, 2, 1, 2, 1}},
	{'night', 'Late at night', {-6, -4, 0, 2, 2, 0, -1, -2}},
}
local levels = {
	gentle = 'dynaudnorm=f=400:g=21:p=0.9:m=6',
	strong = 'acompressor=threshold=0.09:ratio=5:attack=15:release=250:makeup=2,dynaudnorm=f=250:g=13:p=0.9:m=12',
}

local on = {}
local function filter(name, graph)
	if on[name] == graph then
		-- A command of somebody else can have taken all filters out.
		if not graph then return end
		for _, f in ipairs(mp.get_property_native('af') or {}) do if f.label == 'aura-' .. name then return end end
	end
	if graph then mp.command_native({'no-osd', 'af', 'add', '@aura-' .. name .. ':lavfi=[' .. graph .. ']'})
	elseif on[name] then mp.command_native({'no-osd', 'af', 'remove', '@aura-' .. name}) end
	on[name] = graph
end

keep.special.level = function(v) filter('level', levels[v]) end
local function equalize()
	local v = keep.get('sound', 'equalizer')
	local parts, top = {}, 0
	for i, g in ipairs(v or {}) do
		if math.abs(g) > 0.05 then parts[#parts + 1] = string.format('equalizer=f=%d:t=o:w=1.4:g=%.1f', M.bands[i], g) top = math.max(top, g) end
	end
	-- Louder bands need room, or the loud parts break up.
	if #parts > 0 and top > 0 then table.insert(parts, 1, string.format('volume=%.1fdB', -top * 0.7)) end
	filter('equalizer', #parts > 0 and table.concat(parts, ',') or nil)
end
-- A slider sends many values, and each new filter is a tiny gap in the sound.
local wait = mp.add_timeout(0.25, equalize)
wait:kill()
keep.special.equalizer = function() wait:kill() wait:resume() end

function M.band(i) return (keep.get('sound', 'equalizer') or {})[i] or 0 end
function M.set_band(i, g)
	local t = {}
	for n = 1, #M.bands do t[n] = M.band(n) end
	t[i] = g
	keep.set('sound', 'equalizer', t)
end
function M.preset()
	for _, p in ipairs(M.presets) do
		local same = true
		for i, g in ipairs(p[3]) do same = same and math.abs(g - M.band(i)) < 0.05 end
		if same then return p[1] end
	end
	return 'own'
end
function M.use(name) for _, p in ipairs(M.presets) do if p[1] == name then keep.set('sound', 'equalizer', {unpack(p[3])}) end end end

return M
