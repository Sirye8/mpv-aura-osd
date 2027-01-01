-- Menus for how subtitles look, how it sounds and how the picture looks.
local mp = require('mp')
local A = require('lib/app')
local menu = require('ui/menu')
local theme = require('lib/theme')
local keep = require('lib/keep')
local config = require('lib/config')
local live = require('lib/props').get
local M = {}

local function percent(v) return string.format('%d%%', math.floor(v * 100 + 0.5)) end
local function plain(v) return (string.format('%.2f', v):gsub('0+$', ''):gsub('%.$', '')) end
local function slider(group, title, prop, lo, hi, step, show, middle)
	return {title = title, kind = 'slider', min = lo, max = hi, step = step, show = show or plain, middle = middle, get = function() return live(prop, middle or lo) end, set = function(v) keep.set(group, prop, v) end}
end
local function toggle(group, title, prop) return {title = title, kind = 'toggle', get = function() return live(prop) == true end, set = function(v) keep.set(group, prop, v) end} end
local function choice(group, title, prop, choices, help) return {title = title, kind = 'choice', help = help, choices = choices, get = function()
	-- What we had to allow for lifting lines is not what the user chose.
	if prop == 'sub-ass-override' and A.subs_allowed then return 'no' end
	return live(prop)
end, set = function(v) keep.set(group, prop, v) end} end
local function keeping(group, help) return {title = 'Keep for the next files', kind = 'toggle', help = help, get = function() return A.opt['keep_' .. group] end, set = function(v) config.set('keep_' .. group, v) keep.switched(group) end} end

--[[ Subtitles ]]

local function argb(v)
	v = tostring(v or ''):gsub('#', '')
	if #v == 6 then v = 'FF' .. v end
	return v:sub(1, 2):upper(), v:sub(3):upper()
end
-- Dots for the usual colors. How see-through it is stays as it was.
local function dots(title, prop, list)
	local choices = {}
	for _, c in ipairs(list) do choices[#choices + 1] = {c, c, theme.ass(theme.rgb(c))} end
	return {title = title, kind = 'color', choices = choices, get = function() return (select(2, argb(live(prop)))) end, set = function(v) keep.set('subtitles', prop, '#' .. (argb(live(prop))) .. v) end}
end
local function alpha(title, prop)
	return {title = title, kind = 'slider', min = 0, max = 1, step = 0.05, show = percent, get = function() return (tonumber((argb(live(prop))), 16) or 255) / 255 end,
		set = function(v) local _, c = argb(live(prop)) keep.set('subtitles', prop, string.format('#%02X%s', math.floor(v * 255 + 0.5), c)) end}
end

local styles = {
	{'Classic', {['sub-color'] = '#FFFFFFFF', ['sub-outline-color'] = '#FF000000', ['sub-outline-size'] = 1.65, ['sub-shadow-offset'] = 0, ['sub-bold'] = false, ['sub-blur'] = 0, ['sub-border-style'] = 'outline-and-shadow'}},
	{'Yellow', {['sub-color'] = '#FFFFE14D', ['sub-outline-color'] = '#FF000000', ['sub-outline-size'] = 1.8, ['sub-shadow-offset'] = 0, ['sub-bold'] = true, ['sub-blur'] = 0, ['sub-border-style'] = 'outline-and-shadow'}},
	{'Soft shadow', {['sub-color'] = '#FFFFFFFF', ['sub-outline-color'] = '#90000000', ['sub-outline-size'] = 1.6, ['sub-shadow-offset'] = 1.2, ['sub-back-color'] = '#90000000', ['sub-bold'] = true, ['sub-blur'] = 2, ['sub-border-style'] = 'outline-and-shadow'}},
	{'On a dark box', {['sub-color'] = '#FFFFFFFF', ['sub-outline-color'] = '#FF000000', ['sub-outline-size'] = 0, ['sub-shadow-offset'] = 4, ['sub-back-color'] = '#B0000000', ['sub-bold'] = false, ['sub-blur'] = 0, ['sub-border-style'] = 'background-box'}},
	{'Thin', {['sub-color'] = '#FFF2F2F2', ['sub-outline-color'] = '#C0000000', ['sub-outline-size'] = 0.8, ['sub-shadow-offset'] = 0.6, ['sub-back-color'] = '#80000000', ['sub-bold'] = false, ['sub-blur'] = 0.4, ['sub-border-style'] = 'outline-and-shadow'}},
	{'Large and bold', {['sub-color'] = '#FFFFFFFF', ['sub-outline-color'] = '#FF000000', ['sub-outline-size'] = 2.6, ['sub-shadow-offset'] = 0, ['sub-bold'] = true, ['sub-blur'] = 0, ['sub-border-style'] = 'outline-and-shadow', ['sub-font-size'] = 50}},
}

-- The fonts of the computer, asked once.
local fonts
local function with_fonts(done)
	if fonts then return done(fonts) end
	local args = mp.get_property('platform') == 'windows' and {'powershell', '-NoProfile', '-NonInteractive', '-Command',
		'[Console]::OutputEncoding=[Text.Encoding]::UTF8; Add-Type -AssemblyName System.Drawing; (New-Object System.Drawing.Text.InstalledFontCollection).Families | ForEach-Object { $_.Name }'} or {'fc-list', ':', 'family'}
	mp.command_native_async({name = 'subprocess', args = args, playback_only = false, capture_stdout = true, capture_stderr = true}, function(ok, r)
		local list, seen = {}, {}
		for line in (ok and r.stdout or ''):gmatch('[^\r\n]+') do
			local n = line:match('^%s*([^,]+)')
			if n and not seen[n] and n ~= '' and n:sub(1, 1) ~= '.' then seen[n] = true list[#list + 1] = n end
		end
		table.sort(list, function(a, b) return a:lower() < b:lower() end)
		if #list > 0 then fonts = list end
		done(list)
	end)
end
local function font_page()
	local data = {title = 'Font', search = 'always', placeholder = 'Search fonts', keep_open = true, width = 340, empty = 'Looking for fonts…', items = {}}
	with_fonts(function(list)
		if not (menu.on and menu.page().data == data) then return end
		if #list == 0 then data.empty = 'No fonts found' end
		local items, now = {}, mp.get_property('sub-font')
		for _, n in ipairs(list) do
			items[#items + 1] = {title = n, value = n, active = n == now, run = function()
				keep.set('subtitles', 'sub-font', n)
				for _, i in ipairs(items) do i.active = i.value == n end
				menu.refresh()
			end}
		end
		menu.set_items(items)
	end)
	return data
end

function M.subtitle_style()
	return {title = 'How they look', type = 'subtitle-style', keep_open = true, search = false, width = 400, build = function()
		local items = {
			{title = 'Ready-made', icon = 'wand', open = function()
				local list = {}
				for _, s in ipairs(styles) do list[#list + 1] = {title = s[1], run = function() for k, v in pairs(s[2]) do keep.set('subtitles', k, v) end end} end
				return {title = 'Ready-made', keep_open = true, search = false, items = list}
			end},
			{title = 'Font', icon = 'font', hint = live('sub-font', ''), open = font_page},
			slider('subtitles', 'Size', 'sub-font-size', 16, 90, 1, nil, nil),
			dots('Color', 'sub-color', {'FFFFFF', 'D9D9D9', 'FFE14D', '7FE0FF', 'A8F0A0', 'FFB3C7'}),
			toggle('subtitles', 'Bold', 'sub-bold'),
			slider('subtitles', 'Outline', 'sub-outline-size', 0, 6, 0.1),
			dots('Outline color', 'sub-outline-color', {'000000', '1A1A2E', '4A1020', 'FFFFFF'}),
			choice('subtitles', 'Behind them', 'sub-border-style', {{'outline-and-shadow', 'Shadow'}, {'background-box', 'One box'}, {'opaque-box', 'A box per line'}}),
			alpha('How dark that is', 'sub-back-color'),
			slider('subtitles', 'Its size', 'sub-shadow-offset', 0, 10, 0.2),
			{title = 'More options', open = function() return {title = 'How they look: more', keep_open = true, search = false, width = 400, items = {
				toggle('subtitles', 'Italic', 'sub-italic'),
				slider('subtitles', 'Blur', 'sub-blur', 0, 8, 0.2),
				slider('subtitles', 'Space between letters', 'sub-spacing', -3, 8, 0.25, nil, 0),
				slider('subtitles', 'Space between lines', 'sub-line-spacing', -10, 30, 1, nil, 0),
				choice('subtitles', 'Side', 'sub-align-x', {{'left', 'Left'}, {'center', 'Middle'}, {'right', 'Right'}}),
				choice('subtitles', 'Place', 'sub-align-y', {{'bottom', 'Bottom'}, {'center', 'Middle'}, {'top', 'Top'}}),
				slider('subtitles', 'Distance to the edge', 'sub-margin-y', 0, 200, 2),
				toggle('subtitles', 'Use the black bars', 'sub-use-margins'),
				choice('subtitles', 'Subtitles with a style of their own', 'sub-ass-override', {{'no', 'Leave alone'}, {'yes', 'Small changes'}, {'scale', 'Only size'}, {'force', 'Restyle'}, {'strip', 'Remove it'}}, 'Mostly anime. Restyling can put signs in the wrong place'),
			}} end},
			keeping('subtitles'),
		}
		items[#items].separator = true
		items[#items + 1] = {title = 'Back to mpv.conf', muted = true, run = function() keep.reset('subtitles') menu.refresh() end}
		return items
	end}
end

function M.second_style()
	return {
		slider('subtitles', 'Position', 'secondary-sub-pos', 0, 100, 1),
		slider('subtitles', 'Size', 'secondary-sub-scale', 0.3, 3, 0.05, percent, 1),
		slider('subtitles', 'Delay', 'secondary-sub-delay', -10, 10, 0.05, function(v) return string.format('%+d ms', math.floor(v * 1000 + 0.5)) end, 0),
		choice('subtitles', 'Its own style', 'secondary-sub-ass-override', {{'strip', 'Remove'}, {'scale', 'Keep'}, {'force', 'Restyle'}}),
	}
end

--[[ Sound ]]

function M.sound()
	local sound = require('lib/equalizer')
	local presets = {}
	for _, p in ipairs(sound.presets) do presets[#presets + 1] = {p[1], p[2]} end
	return {title = 'Sound', type = 'sound', keep_open = true, search = false, width = 340, build = function()
		local now = sound.preset()
		local own = {unpack(presets)}
		if now == 'own' then own[#own + 1] = {'own', 'Your own'} end
		local items = {
			{title = 'Even out loudness', kind = 'choice', help = 'Quiet talking gets louder, loud scenes softer', choices = {{'off', 'Off'}, {'gentle', 'Gentle'}, {'strong', 'Strong'}}, get = function() return keep.get('sound', 'level') or 'off' end,
				set = function(v) keep.set('sound', 'level', v) end},
			{title = 'Equalizer', kind = 'choice', choices = own, get = sound.preset, set = function(v) sound.use(v) end},
			{title = 'Bands', icon = nil, open = function()
				local list = {}
				for i, f in ipairs(sound.bands) do
					list[i] = {title = f < 1000 and f .. ' Hz' or plain(f / 1000) .. ' kHz', kind = 'slider', min = -12, max = 12, step = 0.5, middle = 0, show = function(v) return string.format('%+.1f dB', v) end, get = function() return sound.band(i) end, set = function(v) sound.set_band(i, v) end}
				end
				return {title = 'Bands', keep_open = true, search = false, items = list}
			end},
			choice('sound', 'Speakers', 'audio-channels', {{'auto-safe', 'As they are'}, {'stereo', 'Stereo'}, {'mono', 'Mono'}}),
			toggle('sound', 'Play without gaps', 'gapless-audio'),
			keeping('sound'),
		}
		-- That one has three states in mpv.
		items[5].get = function() return live('gapless-audio') ~= 'no' and live('gapless-audio') ~= false end
		items[5].set = function(v) keep.set('sound', 'gapless-audio', v and 'weak' or 'no') end
		items[#items].separator = true
		items[#items + 1] = {title = 'Back to normal', muted = true, run = function() keep.reset('sound') menu.refresh() end}
		return items
	end}
end

--[[ Picture ]]

function M.looks()
	local look = require('lib/look')
	return {title = 'Looks', keep_open = true, search = false, width = 300, build = function()
		local items, now = {}, look.current()
		for _, l in ipairs(look.looks) do items[#items + 1] = {title = l[2], value = l[1], active = now == l[1], run = function() look.use(l[1]) menu.refresh() end} end
		items[#items].separator = true
		local titles = {warm = {'Warmth', -1}, fade = {'Faded blacks', 0}, corners = {'Dark corners', 0}, grain = {'Grain', 0}, teal = {'Teal and orange', 0}}
		for _, k in ipairs(look.parts) do
			items[#items + 1] = {title = titles[k][1], kind = 'slider', min = titles[k][2], max = 1, step = 0.05, middle = titles[k][2] < 0 and 0 or nil, show = percent, get = function() return keep.get('picture', 'look_' .. k) or 0 end, set = function(v) keep.set('picture', 'look_' .. k, v) end}
		end
		items[#items].separator = true
		items[#items + 1] = keeping('picture')
		return items
	end}
end

function M.shaders()
	local look = require('lib/look')
	local data = {title = 'Shaders', type = 'shaders', keep_open = true, width = 420, empty = 'Put .glsl files in the shaders folder next to mpv.conf'}
	data.build = function()
		local items = {{title = 'Heavy ones make films stutter and laptops hot', icon = 'warning', selectable = false, separator = true}}
		local list = look.shaders()
		if #list == 0 then return {} end
		for _, s in ipairs(list) do
			items[#items + 1] = {title = s.name, kind = 'toggle', value = s.path, get = function() return look.is_on(s) ~= nil end, set = function(v) look.switch(s, v) end}
		end
		return items
	end
	local function cost()
		local ms, have = look.cost(), 1000 / math.max(1, (A.p.film_fps or 24) * A.p.speed)
		data.foot = string.format('Now %.1f of %.0f ms per picture%s', ms, have, ms > have * 0.7 and '. That is too much' or '')
	end
	cost()
	local timer
	timer = mp.add_periodic_timer(1, function()
		if not (menu.on and menu.page().data == data) then timer:kill() return end
		cost()
		A.request()
	end)
	return data
end

return M
