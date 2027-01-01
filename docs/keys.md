# Keys and commands

Put any of these on a key in `input.conf`:

```
Ctrl+o  script-binding aura/open-file
```

mpv-aura-osd takes the right mouse button for itself, which opens the menu. Turn that off with `right_click_menu=no`. While a skip button is on screen, Enter presses it; `skip_key` changes that. If your `input.conf` uses one of these, yours wins.

On the start screen the arrows move, Enter picks, Delete removes a film from the list and Ctrl+V plays what you copied. Letters search what you watched. A right click, or the menu key, shows what else you can do with a film or a pinned folder.

## Menus

| Name | Opens |
| --- | --- |
| `menu` | The main menu |
| `menu-blurred` | The main menu, at the pointer |
| `subtitles`, `audio`, `video` | Tracks |
| `chapters`, `editions` | Chapters and editions |
| `playlist` | The playlist |
| `items` | The playlist, or the folder when only one file is open |
| `open-file` | The file browser |
| `open-folder` | The file browser, to play a whole folder |
| `open-link` | A box for a link |
| `history` | What you watched |
| `load-subtitles`, `load-audio`, `load-video` | The file browser, to add a track |
| `download-subtitles` | Search on OpenSubtitles.com |
| `playlists` | Saved playlists, and saving the one that plays |
| `bookmarks` | The bookmarks of this file |
| `dialogue` | All lines of the subtitles, to search and jump to |
| `speed`, `sleep` | Speed, and the sleep timer |
| `music` | Cover, lyrics and visualizer for songs |
| `torrent` | Speed, people and episodes of the torrent that plays, or how to get started with torrents |
| `clip` | Cuts out a part as a video or GIF |
| `stream`, `stream-quality` | Tools for videos from the web |
| `profiles` | Profiles that come in pairs, see below |
| `picture` | Aspect ratio, zoom, colors |
| `looks`, `shaders` | Ready-made looks, and your own shaders with what they cost |
| `subtitle-style` | Font, color, outline and box of the subtitles |
| `sound` | Evens out loudness, equalizer, speakers |
| `audio-device` | Where the sound goes |
| `keybinds` | Search through every key and command |
| `settings` | mpv-aura-osd's settings |

Press the same key again to close a menu.

## Actions

| Name | Does |
| --- | --- |
| `next`, `prev`, `first`, `last` | Moves in the playlist, or in the folder when only one file is open |
| `next-file`, `prev-file`, `first-file`, `last-file` | Always moves in the folder |
| `shuffle` | Makes `next` and `prev` pick at random |
| `delete-file-next`, `delete-file-prev`, `delete-file-quit` | Moves the file to the recycle bin and goes on, or quits |
| `show-in-directory`, `open-config-directory` | Opens the folder |
| `copy-to-clipboard` | Copies the path or link |
| `paste`, `paste-to-open`, `paste-to-playlist` | Plays or adds what you copied |
| `screenshot` | Saves a screenshot and shows it, to copy, find or delete it |
| `save-clip` | Saves the part that is marked for a clip |
| `skip` | Skips the opening, ending, recap or sponsor that is playing |
| `bookmark` | Keeps this moment |
| `private` | Does not remember this file, and looks nothing up about it. mpv-rich-presence hears about it too |
| `music-view`, `lyrics` | Turns the music view or the lyrics on and off |
| `visualizer` | The next visualizer |
| `lyrics-earlier`, `lyrics-later` | Moves the lyrics of this song by 0.1 seconds |
| `crop` | Cuts off black bars, or shows them again |
| `ab-loop` | Repeats a part: press at its start and at its end, and again to stop |
| `pause-after-line` | Pauses after each subtitle |
| `close-file` | Closes the file and goes to the start screen |
| `reload`, `live` | Loads a stream again, or jumps to the newest part of it |
| `toggle-ui`, `flash-ui` | Keeps the controls on screen, or shows them for a moment |
| `flash-title` | Shows the title |

## What mpv writes itself

Messages of mpv, like the one for volume or for a key in your `input.conf`, show up in the same pill as everything else. The keys mpv has for its own lists, such as `g-p` for the playlist, open the menus here. Turn `mpv_messages` off to get the messages of mpv back.

Text that another script writes with `mp.osd_message` can't be moved. It only gets the same font.

## In a menu

| Key | Does |
| --- | --- |
| Up, Down, Page Up, Page Down, Home, End | Move |
| Enter | Picks |
| Left, Right | Changes a setting, or goes back and forward |
| Backspace, right click | Goes back |
| Esc | Clears the search, then closes |
| Any letter, `/` or Ctrl+F | Searches, in menus with more than a few lines |
| Tab | Goes through the small buttons of a line |
| Left, Right, Home, End, with Ctrl by word | Moves in what you typed |
| Ctrl+A, Ctrl+C, Ctrl+V | Selects, copies and pastes what you typed |
| Ctrl+Up, Ctrl+Down, Delete | Moves or removes a line in the playlist |
| Ctrl+V | Pastes a link or path |

In the file browser, Ctrl+Enter adds a file to the playlist and Alt+Enter opens a whole folder.

## Your own menu

With `menu_from_input_conf=yes`, the main menu is built from the lines in `input.conf` that end in `#! Title`. This is how uosc does it, so an existing menu works as it is.

```
Ctrl+o  script-binding aura/open-file          #! Open a file
b       cycle deband                           #! Picture > Smooth banding
#       ignore                                 #! Picture > ---
#       set video-aspect-override 16:9         #! Picture > 16:9
```

`>` makes a submenu, `---` a line between items, and `#` in place of a key adds an item without one.

## Profiles

The profiles menu lists the profiles in `mpv.conf` that have a second one with `-no` at the end, and turns them on and off:

```ini
[night]
af=acompressor
script-opts-append=cycle-night=night

[night-no]
af=
script-opts-append=cycle-night=null
```

The `script-opts-append` lines are optional. They let the menu know a profile is on when something other than the menu turned it on.
