-- For scripts and keys made for uosc: passes what they send to mpv-aura-osd. Does nothing when uosc itself is there.
local mp = require('mp')
if mp.get_script_name() ~= 'uosc' then return end

for _, name in ipairs({'open-menu', 'update-menu', 'select-menu-item', 'close-menu', 'show-submenu', 'show-submenu-blurred', 'open-file-menu', 'set-button', 'overwrite-binding',
	'flash-elements', 'toggle-elements', 'set-min-visibility', 'disable-elements'}) do
	mp.register_script_message(name, function(...) mp.commandv('script-message-to', 'aura', name, ...) end)
end

-- Bindings that go by another name in mpv-aura-osd.
local other = {next = 'next-now', prev = 'prev-now', ['toggle-title'] = 'flash-title', ['flash-top-bar'] = 'flash-ui', ['flash-volume'] = 'flash-ui', ['flash-speed'] = 'flash-ui', ['flash-progress'] = 'flash-ui', ['toggle-progress'] = 'toggle-ui'}
for _, name in ipairs({'menu', 'menu-blurred', 'subtitles', 'audio', 'video', 'playlist', 'chapters', 'editions', 'audio-device', 'stream-quality', 'open-file', 'items', 'keybinds', 'profiles',
	'download-subtitles', 'load-subtitles', 'load-audio', 'load-video', 'next', 'prev', 'first', 'last', 'next-file', 'prev-file', 'first-file', 'last-file', 'shuffle', 'delete-file-next',
	'delete-file-prev', 'delete-file-quit', 'show-in-directory', 'open-config-directory', 'copy-to-clipboard', 'paste', 'paste-to-open', 'paste-to-playlist', 'toggle-ui', 'flash-ui', 'flash-timeline',
	'toggle-title', 'flash-top-bar', 'flash-volume', 'flash-speed', 'flash-progress', 'toggle-progress', 'menu-prev', 'menu-next', 'menu-prev-page', 'menu-next-page', 'menu-start', 'menu-end', 'menu-activate', 'menu-back'}) do
	mp.add_key_binding(nil, name, function() mp.commandv('script-binding', 'aura/' .. (other[name] or name)) end, {repeatable = name:find('^menu%-') ~= nil})
end

-- How other scripts find out that there is a uosc to talk to.
mp.commandv('script-message', 'uosc-version', '5.13.0')
