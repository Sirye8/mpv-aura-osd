-- The menu and the keys of the music view.
local A = require('lib/app')
local config = require('lib/config')
local menu = require('ui/menu')
local music = require('ui/music')
local M = {}
local function say(...) require('menus/init').say(...) end

M.shows = {{'bars', 'Bars'}, {'glow', 'Glow'}, {'wave', 'Wave'}, {'blob', 'Blob'}, {'off', 'Off'}}
local function name_of(v) for _, c in ipairs(M.shows) do if c[1] == v then return c[2] end end end

function M.view()
	config.set('music_view', not A.opt.music_view)
	say('music', 'Music view', A.opt.music_view and 'On' or 'Off')
end
function M.lyrics()
	config.set('lyrics', not A.opt.lyrics)
	say('quote', 'Lyrics', A.opt.lyrics and 'On' or 'Off')
end
function M.visualizer()
	local at = 1
	for i, c in ipairs(M.shows) do if c[1] == A.opt.visualizer then at = i end end
	config.set('visualizer', M.shows[at % #M.shows + 1][1])
	say('bars', 'Visualizer', name_of(A.opt.visualizer))
end
local function shown(v) return v == 0 and 'In time' or string.format('%+.1f s', v) end
function M.shift(d)
	if not music.on then return end
	local lyrics = require('lib/lyrics')
	lyrics.set_shift(lyrics.shift + d)
	say('quote', 'Lyrics', shown(lyrics.shift))
end

local sources = {file = 'From the file beside it', song = 'From the song itself', web = 'From LRCLIB'}
local function state(lyrics)
	if lyrics.lines then return sources[lyrics.from] end
	if lyrics.state == 'looking' then return 'Looking for them' end
	if lyrics.state == 'instrumental' then return 'There are none to sing' end
	return A.opt.web_lyrics == 'no' and 'None here, and looking on the web is off' or 'None found'
end
function M.menu()
	return {title = 'Music', type = 'music', search = false, keep_open = true, build = function()
		local function option(kind, title, icon, key, more)
			local r = {kind = kind, title = title, icon = icon, key = key, get = function() return A.opt[key] end, set = function(v) config.set(key, v) menu.refresh() end}
			for k, v in pairs(more or {}) do r[k] = v end
			return r
		end
		local items = {option('toggle', 'Music view', 'music', 'music_view')}
		if not A.opt.music_view then return items end
		items[1].separator = true
		items[2] = option('choice', 'Visualizer', 'bars', 'visualizer', {choices = M.shows})
		items[3] = option('choice', 'Cover', 'image', 'music_cover', {choices = {{'rounded', 'Rounded'}, {'round', 'Round'}, {'off', 'Off'}}, separator = true})
		items[4] = option('toggle', 'Lyrics', 'quote', 'lyrics')
		if A.opt.lyrics and music.on then
			local lyrics = require('lib/lyrics')
			items[4].help = state(lyrics)
			if lyrics.lines and lyrics.timed then
				items[#items + 1] = {title = 'Later or earlier', icon = 'clock', kind = 'slider', min = -5, max = 5, step = 0.1, middle = 0, show = shown, help = 'Kept for this song', get = function() return lyrics.shift end, set = lyrics.set_shift}
			end
			items[#items + 1] = {title = 'Pick a file', icon = 'open', open = function() return require('menus/init').load('lyrics') end}
			if not lyrics.lines and A.opt.web_lyrics ~= 'no' then items[#items + 1] = {title = 'Look again', icon = 'reset', run = function() lyrics.again() menu.refresh() end} end
		end
		items[#items].separator = true
		items[#items + 1] = {title = 'More options', icon = 'sliders', open = function() return require('menus/settings').page('Music') end}
		return items
	end}
end

return M
