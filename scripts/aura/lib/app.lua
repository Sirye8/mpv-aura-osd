-- What every part shares: options, the state of the player, the window, the pointer, and a way to ask for a redraw.
local mp = require('mp')
local A = {
	name = mp.get_script_name(), version = '1.0',
	opt = {
		-- Looks
		theme = 'dark', accent = 'violet', glass = 'live', glass_strength = 0.3, glass_blur = 1, glass_bend = 0, glass_fringe = 0.3, glass_highlight = 1, glass_color = 1, roundness = 1, shadow = 1,
		theme_ground = '1a1826', theme_ink = 'f6f6f8', font = 'Aura Inter',
		scale = 1, scale_fullscreen = 1.2,
		-- Motion
		motion = 'springy', speed = 'snappy', pointer = 'subtle', entrance = 'slide', opening = 'off',
		-- Layout
		timeline = 'island', timeline_style = 'normal', left = 'menu,subtitles,audio,profiles,previous-chapter,next-chapter', pill = 'previous,play-pause,next',
		right = 'speed,quality,loop-playlist,loop-file,playlist,settings,fullscreen', volume = 'right', top_bar = 'no-border',
		progress = 'windowed', progress_size = 2, proximity_in = 75, proximity_out = 150,
		-- Behaviour
		event_pill = true, mpv_messages = true, screenshot_preview = true,
		clip_format = 'video', clip_size = 'source', clip_quality = 'normal', clip_sound = true, clip_subtitles = true, clip_gif_width = 480, clip_gif_fps = 15, clip_folder = '',
		event_pill_position = 'top', event_duration = 1.4, move_subtitles = true, title_on_load = true, tooltips = true, click_to_pause = false, right_click_menu = true,
		search_as_you_type = true, menu_from_input_conf = false, open_folder = '~/', show_hidden = false,
		duration = 'remaining', clock = '24', volume_step = 1, speed_step = 0.1, timeline_step = 5,
		chapter_ranges = 'openings:30abf9,endings:30abf9,intros:3fd0b6,previews:3fd0b6,recaps:f5b34a,sponsors:5fd37a', full_frame_rate = true, signs_ahead = true,
		-- Around the picture, and small facts
		glow = 'off', glow_strength = 0.75, glow_spread = 60, glow_warmth = 0, glow_edge = 0.3, badges = false, status_line = 'off',
		-- When nothing plays
		start_screen = 'full', start_background = 'film', start_recent = 5, start_pinned = true, start_search = true, start_buttons = 'open,folder,link,paste,playlists,history,profiles,keys,rich,settings,quit', return_to_start = false, history = true,
		-- Skipping and looking things up
		skip_openings = 'button', skip_endings = 'button', skip_recaps = 'button', skip_previews = 'button', skip_sponsors = 'button', skip_button_time = 8, skip_key = 'ENTER',
		web_skips = 'ask', web_sponsors = 'ask', web_lyrics = 'ask', most_replayed = true, auto_crop = false, sleep_action = 'pause',
		-- What mpv keeps, and the mouse on the film
		keep_subtitles = true, keep_sound = true, keep_picture = false,
		hold_speed = 0, double_click_seek = 0, drag_to_seek = false, drag_up_down = false, drag_subtitles = false, wheel_zoom = false, zoom_snap = true,
		-- The music view
		music_view = true, music_cover = 'rounded', music_title = true, music_dim = 0.55, lyrics = true, lyrics_size = 1, lyrics_offset = 0,
		visualizer = 'bars', visualizer_strength = 1, visualizer_smoothness = 0.35, visualizer_size = 1, visualizer_color = 'cover', visualizer_rate = 'calm', visualizer_streams = true,
		-- Torrents
		torrents = true, torrent_pick = 'ask', torrent_queue = true, torrent_next = true, torrent_subs = true, torrent_numbers = 'controls', torrent_buffer = 'auto', torrent_upload = 32, torrent_program = '',
		-- New versions
		update_check = 'ask', update_install = false,
		-- Streaming and subtitles
		qualities = '4320,2160,1440,1080,720,480,360,240,144', subtitle_languages = '', opensubtitles_key = '', stay_signed_in = false,
	},
	p = {pause = false, volume = 100, volume_max = 130, mute = false, speed = 1, chapters = {}, dims = {}, tracks = {}, playlist_count = 0},
	w = 0, h = 0, s = 1,
	mouse = {x = -1, y = -1, hover = false},
	zones = {}, pinned = false, disabled = {},
	theme = nil,
	thumb = {disabled = true},
	buttons = {}, -- made by other scripts
}

-- Adds a place that answers to the pointer. Coordinates go through the transform of `draw`.
function A.zone(z, x0, y0, x1, y1)
	local draw = require('lib/draw')
	z.x0, z.y0 = draw.at(x0, y0)
	z.x1, z.y1 = draw.at(x1, y1)
	A.zones[#A.zones + 1] = z
	return z
end

function A.request() end -- set in main.lua

function A.command(s) mp.command_native_async({'script-binding', s}, function() end) end
-- mpv takes the words of a command as text only.
function A.run(...)
	local c = {...}
	for i = 1, #c do c[i] = tostring(c[i]) end
	mp.command_native_async(c, function(ok, _, why)
		if not ok then require('mp.msg').verbose(table.concat(c, ' ') .. ': ' .. tostring(why)) end
	end)
end

-- Rich Presence can ask whether to save an episode to a list before the file is left. It hears about keys by itself,
-- but not about our buttons. `command` is what it runs after that, `go` what we do without it.
function A.leave(command, go)
	for _, b in ipairs(mp.get_property_native('input-bindings') or {}) do
		if (b.cmd or ''):find('mpv_rich_presence/rich%-presence%-menu') then
			mp.commandv('script-message-to', 'mpv_rich_presence', 'review-before', command)
			return
		end
	end
	go()
end

return A
