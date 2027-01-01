# For scripts

mpv-aura-osd answers to the same messages as uosc, so a script made for uosc needs no change. The file `scripts/uosc.lua` passes on what is sent to `uosc` and sends out the `uosc-version` message that scripts look for. If uosc itself is installed, that file does nothing.

To talk to mpv-aura-osd directly, send the same messages to `aura`.

## Opening a menu

```lua
local mp = require('mp')
local utils = require('mp.utils')

mp.register_script_message('picked', function(json)
	local event = utils.parse_json(json)
	if event.type == 'activate' then
		mp.osd_message('You picked ' .. event.value)
		mp.commandv('script-message-to', 'aura', 'close-menu', 'fruit')
	end
end)

mp.commandv('script-message-to', 'aura', 'open-menu', utils.format_json({
	type = 'fruit',
	title = 'Fruit',
	callback = {mp.get_script_name(), 'picked'},
	items = {
		{title = 'Apple', value = 'apple', icon = 'check'},
		{title = 'More', items = {{title = 'Pear', value = 'pear'}}},
	},
}))
```

Without `callback`, mpv-aura-osd runs the `value` of the item as a command and closes the menu.

The [uosc documentation](https://github.com/tomasklaen/uosc#user-content-message-handlers) describes the whole format. mpv-aura-osd reads these fields:

- Menus: `type`, `id`, `title`, `items`, `selected_index`, `footnote`, `keep_open`, `callback`, `item_actions`, `bind_keys`, `search_style`, `search_debounce` (only `submit`), `search_suggestion`, `on_search`, `on_paste`, `on_move`, `on_close`
- Items: `title`, `hint`, `icon`, `value`, `active`, `keep_open`, `selectable`, `bold`, `muted`, `separator`, `align` (only `center`), `actions`, `id`, `items`

Icons go by the names of Material icons, as in uosc. mpv-aura-osd has the common ones and leaves out those it doesn't know.

## Messages

| Message | Does |
| --- | --- |
| `open-menu <json> [submenu-id]` | Opens a menu |
| `update-menu <json>` | Changes the menu of the same `type`, if it is open |
| `select-menu-item <type> <index> [menu-id]` | Moves the choice |
| `close-menu [type]` | Closes it |
| `show-submenu <id>` | Opens the main menu at a page |
| `show-menu <name>` | Opens one of mpv-aura-osd's own menus, by the names in [keys.md](keys.md) |
| `set-button <name> <json>` | Makes a button, or removes it when the JSON is empty |
| `overwrite-binding <name> <command>` | Runs your command in place of one of mpv-aura-osd's |
| `disable-elements <your-name> <list>` | Hides `controls`, `volume` or `top_bar` until you send an empty list |
| `flash-elements`, `toggle-elements`, `set-min-visibility <0 or 1>` | Shows the controls. mpv-aura-osd always shows all of them |
| `say <text> [icon]` | Shows a line in the small pill |

## Looking the same

While [mpv-rich-presence](https://github.com/Sirye8/mpv-rich-presence) runs too, `user-data/mpv-aura-osd/look` says how mpv-aura-osd looks at the moment: colors, glass, sizes, rounding, font, springs, and the options they come from. It changes as soon as an option does. These are the values it is going to have: on screen, one look turns into the next with the spring in `springs.morph`, and the other panel does the same at the same time. Options that are set together arrive together.

`user-data/mpv-aura-osd/private` has the `path` of the file that is open and `on`, which is true after someone made it private in mpv-aura-osd.

`script-message-to aura set-look <option> <value>` changes one of these options and saves it, the same as doing it in the settings. It takes the options about looks and motion, and refuses the rest.

## Adding a button

```lua
mp.commandv('script-message-to', 'aura', 'set-button', 'trim', utils.format_json({
	icon = 'edit',
	tooltip = 'Trim',
	active = false,
	command = 'script-message-to trim start',
}))
```

It shows up once its name is in `left`, `pill` or `right` in `aura.conf`, such as `right=speed,trim,fullscreen`. uosc's way of writing it, `button:trim`, works too.
