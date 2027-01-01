-- Menus for while something plays: bookmarks, lines of dialogue, speed, sleep.
local mp = require('mp')
local A = require('lib/app')
local menu = require('ui/menu')
local text = require('lib/text')
local live = require('lib/props').get
local watch = require('lib/watch')
local M = {}
local function say(...) require('menus/init').say(...) end

function M.bookmarks()
	return {title = 'Bookmarks', type = 'bookmarks', keep_open = true, width = 320, search = #watch.marks > 8, build = function()
		local items = {{title = 'Add one here', icon = 'add', separator = #watch.marks > 0, run = function() watch.mark() menu.refresh() end}}
		for _, m in ipairs(watch.marks) do
			items[#items + 1] = {title = m.name or 'Bookmark', hint = text.time(m.t), icon = 'chapters', value = m, actions = {{name = 'name', icon = 'edit', label = 'Name'}, {name = 'remove', icon = 'remove', label = 'Remove'}}, run = function(e)
				if e.action == 'remove' then watch.unmark(m) menu.refresh()
				elseif e.action == 'name' then watch.rename(m)
				else A.run('seek', m.t, 'absolute+exact') end
			end}
		end
		return items
	end}
end

function M.dialogue()
	local lines = require('lib/lines')
	local data = {title = 'Dialogue', type = 'dialogue', search = true, width = 520, keep_open = true, empty = 'Reading the subtitles…', items = {}, placeholder = 'Search what was said', foot = 'The button at the right repeats a line'}
	lines.read(function(list, why)
		if not list then data.empty = why
		else
			local delay, now = mp.get_property_number('sub-delay', 0), mp.get_property_number('time-pos', 0)
			local loop
			for i, l in ipairs(list) do
				local from, to = math.max(0, l.from + delay), l.to + delay
				if from <= now + 0.1 then data.selected_index = i end
				data.items[i] = {title = l.text, hint = text.time(from), value = i, actions = {{name = 'repeat', icon = 'loop_file', label = 'Repeat'}}, run = function(e)
					if e.action == 'repeat' then
						loop = loop ~= i and i or nil
						A.run('set', 'ab-loop-a', loop and from or 'no') A.run('set', 'ab-loop-b', loop and to or 'no')
						say('loop_file', loop and 'Repeating the line' or 'Repeating is off')
						if not loop then return end
					end
					A.run('seek', from, 'absolute+exact')
				end}
			end
			if data.selected_index then data.items[data.selected_index].active = true end
		end
		if menu.on and menu.page().data == data then menu.set_items(data.items) if data.selected_index then menu.select(data.selected_index) end end
	end)
	return data
end

function M.speed()
	local items = {{title = 'Speed', kind = 'slider', min = 0.25, max = 4, step = 0.05, middle = 1, show = function(v) return string.format('%.2f×', v) end, separator = true,
		get = function() return live('speed', 1) end, set = function(v) A.run('no-osd', 'set', 'speed', v) end}}
	for _, v in ipairs({0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 3}) do
		items[#items + 1] = {title = v == 1 and 'Normal' or (tostring(v) .. '×'), value = v, active = math.abs(A.p.speed - v) < 0.005, run = function() A.run('no-osd', 'set', 'speed', v) end}
	end
	items[#items].separator = true
	items[#items + 1] = {title = 'Keep the pitch', kind = 'toggle', get = function() return live('audio-pitch-correction') == true end, set = function(v) A.run('no-osd', 'set', 'audio-pitch-correction', v and 'yes' or 'no') end}
	return {title = 'Speed', type = 'speed', keep_open = true, width = 250, search = false, watch = {'speed'}, build = function()
		for _, i in ipairs(items) do if i.value then i.active = math.abs(A.p.speed - i.value) < 0.005 end end
		return items
	end}
end

function M.sleep()
	return {title = 'Sleep timer', type = 'sleep', width = 260, search = false, build = function()
		local now = watch.sleeping()
		local items = {{title = 'Off', active = not now, run = function() watch.sleep(nil) say('moon', 'Sleep timer', 'Off') end}}
		for _, v in ipairs({15, 30, 45, 60, 90, 120}) do
			items[#items + 1] = {title = v .. ' minutes', active = now == v, hint = now == v and watch.sleep_left() .. ' left' or nil, run = function() watch.sleep(v) say('moon', 'Sleep timer', v .. ' min') end}
		end
		items[#items + 1] = {title = 'At the end of this one', active = now == 'end', separator = true, run = function() watch.sleep('end') say('moon', 'Sleep timer', 'At the end') end}
		items[#items + 1] = {title = 'Then', kind = 'choice', keep_open = true, choices = {{'pause', 'Pause'}, {'close', 'Close the file'}, {'quit', 'Quit'}}, get = function() return A.opt.sleep_action end, set = function(v) require('lib/config').set('sleep_action', v) end}
		return items
	end}
end

local function option(kind, title, name, more)
	local item = {title = title, kind = kind, get = function() return A.opt[name] end, set = function(v) require('lib/config').set(name, v) menu.refresh() end}
	for k, v in pairs(more or {}) do item[k] = v end
	return item
end
function M.clip()
	local clips = require('lib/clips')
	clips.mark()
	return {title = 'Cut out a clip', type = 'clip', width = 290, search = false, keep_open = true, foot = 'The two handles on the timeline can be dragged', build = function()
		if not clips.a then return {{title = 'This can\'t be cut', selectable = false}} end
		local function at() return mp.get_property_number('time-pos', 0) end
		local items = {
			{title = 'Start here', icon = 'arrow_left', hint = text.time(clips.a), run = function() clips.set('a', at()) menu.refresh() end},
			{title = 'End here', icon = 'chevron_right', hint = text.time(clips.b), run = function() clips.set('b', at()) menu.refresh() end},
		}
		local from, to = mp.get_property_number('sub-start'), mp.get_property_number('sub-end')
		if from and to then items[#items + 1] = {title = 'Only this line', icon = 'quote', run = function() local wait = mp.get_property_number('sub-delay', 0) clips.a = math.max(0, from + wait - 0.15) clips.set('b', to + wait + 0.15) menu.refresh() end} end
		items[#items + 1] = {title = 'Play it in a loop', icon = 'loop_ab', kind = 'toggle', get = function() return clips.playing == true end, set = function(v) clips.play(v) end, separator = true}
		items[#items + 1] = option('choice', 'Save as', 'clip_format', {choices = {{'video', 'Video'}, {'gif', 'GIF'}}})
		if A.opt.clip_format == 'gif' then
			items[#items + 1] = option('choice', 'Width', 'clip_gif_width', {choices = {{320, '320'}, {480, '480'}, {640, '640'}}})
			items[#items + 1] = option('choice', 'Pictures a second', 'clip_gif_fps', {choices = {{10, '10'}, {15, '15'}, {24, '24'}}})
		else
			items[#items + 1] = option('choice', 'Height', 'clip_size', {choices = {{'source', 'As it is'}, {'1080', '1080'}, {'720', '720'}, {'480', '480'}}})
			items[#items + 1] = option('choice', 'Quality', 'clip_quality', {choices = {{'high', 'High'}, {'normal', 'Normal'}, {'small', 'Small file'}}})
			items[#items + 1] = option('toggle', 'With sound', 'clip_sound')
		end
		items[#items + 1] = option('toggle', 'With subtitles', 'clip_subtitles', {separator = true})
		items[#items + 1] = {title = 'Save', icon = 'check', hint = string.format('%.1f s', clips.length()), run = function() menu.close() clips.save() end}
		items[#items + 1] = {title = 'Never mind', icon = 'close', run = function() clips.clear() menu.close() end}
		return items
	end}
end

-- Everything of this page in one place.
function M.watching()
	local lines = require('lib/lines')
	local function open(title, icon, name, hint) return {title = title, icon = icon, hint = hint, open = function() return M[name]() end} end
	local items = {open('Bookmarks', 'chapters', 'bookmarks', #watch.marks > 0 and tostring(#watch.marks) or nil), open('Speed', 'speed', 'speed'), open('Sleep timer', 'moon', 'sleep', watch.sleep_left())}
	if lines.track() then
		items[#items].separator = true
		items[#items + 1] = open('Dialogue', 'chat', 'dialogue')
		items[#items + 1] = {title = 'Repeat the last line', icon = 'undo', keep_open = true, run = function() A.run('sub-seek', -1) end}
		items[#items + 1] = {title = 'Pause after each line', icon = 'pause', kind = 'toggle', get = function() return lines.pausing == true end, set = function(v) lines.pause_after(v) end}
	end
	items[#items].separator = true
	items[#items + 1] = {title = 'Repeat a part', icon = 'loop_ab', hint = A.p.loop_a and (A.p.loop_b and 'On' or 'Set the end') or 'Set the start', run = function() A.act('ab-loop') end}
	if A.p.has_video then items[#items + 1] = {title = (mp.get_property('video-crop') or '') ~= '' and 'Show the black bars again' or 'Cut off black bars', icon = 'crop', run = function() watch.crop() end} end
	if A.p.has_video then items[#items + 1] = {title = 'Cut out a clip', icon = 'cut', open = function() return M.clip() end} end
	local link = require('lib/link')
	items[#items].separator = true
	items[#items + 1] = {title = 'Private', icon = 'person', kind = 'toggle', help = 'This file is not remembered, and nothing about it is looked up', get = link.private, set = require('lib/history').private}
	return {title = 'While watching', search = false, items = items}
end

return M
