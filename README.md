<h1 align="center">mpv-aura-osd</h1>

<p align="center">
  A floating glass interface for mpv with springy motion, inspired by Smooth and uosc.
</p>

<p align="center">
  <a href="LICENSE"><img alt="License: GPL-3.0" src="https://img.shields.io/badge/license-GPL--3.0-blue"></a>
  <img alt="mpv 0.42 or newer" src="https://img.shields.io/badge/mpv-0.42%2B-8f7bff">
</p>

<p align="center">
  <a href="#why">Why</a> ·
  <a href="#highlights">Highlights</a> ·
  <a href="#install">Install</a> ·
  <a href="#usage">Usage</a> ·
  <a href="#documentation">Documentation</a> ·
  <a href="#license">License</a>
</p>

<p align="center">
  <img src="screenshots/controls.jpg" alt="mpv-aura-osd's controls over a film: a full-width timeline and three glass panels with buttons below it" width="860">
</p>

> [!NOTE]
> mpv-aura-osd has no release yet, so expect rough edges. I have only tested it on Windows.

## Why

I like how much uosc can do and how [Smooth](https://github.com/fursonek/smooth) looks and moves. mpv-aura-osd is my try at having both in mpv. It is written from scratch in Lua with one shader for the glass, so there is no extra program to run.

## Highlights

- **Glass that blurs the video.** A shader blurs what is behind each panel. Where it can't run, such as on HDR output or without `gpu-next`, the panels are see-through without the blur.
- **Springs everywhere.** Panels rise a hair under the pointer and give way when you press them. You can make this stronger, slow it down, take the bounce out or turn it off.
- **As smooth as your screen.** Panels move at 60, 144 or whatever your screen does, even over a 24 fps film. The film and its sound are left alone.
- **Two timelines.** By default the timeline has a panel of its own. It can also sit in the middle pill, which widens when you point at it. With [thumbfast](https://github.com/po5/thumbfast) installed you get thumbnails on hover and while dragging.
- **A pill for events.** Volume, seeking, pausing, speed and track changes show up in a small pill that leaves again by itself.
- **Menus that grow out of what you clicked.** Tracks, chapters, playlist, profiles, picture, files and links, all in one panel. Start typing to search.
- **Settings in the player.** Colors, glass, size, motion and which buttons go where. You see each change right away, and it is saved to `aura.conf`.
- **Made for streams too.** Switch the quality of a video, reload it, or catch up with a live stream.
- **Subtitles from OpenSubtitles.com.** Search by file or by name without leaving the player. It works right away, and signing in with a free account gives you more downloads a day.
- **Works with scripts made for uosc.** Their menus and buttons open in mpv-aura-osd, and so do your `uosc/...` keys.
- **Light when idle.** Hidden, it stays under 2% of one CPU core on my laptop, and the shader doesn't run at all.

## Install

You need mpv 0.42 or newer.

1. [Download the code](https://github.com/Sirye8/mpv-aura-osd/archive/refs/heads/main.zip) and copy its `fonts`, `scripts` and `script-opts` folders into your mpv config folder: `%APPDATA%\mpv` on Windows, `~/.config/mpv` on Linux and macOS.
2. Take out any other interface, such as uosc. Two of them will fight over the mouse.
3. Add this to `mpv.conf`:

   ```ini
   osc=no
   vo=gpu-next
   ```

4. For thumbnails, add [thumbfast](https://github.com/po5/thumbfast) to `scripts`.

## Usage

<p align="center">
  <img src="screenshots/menu.jpg" alt="The main menu above the menu button" width="49%">
  <img src="screenshots/settings.jpg" alt="The Looks page of the settings" width="49%">
</p>

Move the pointer to the bottom of the window for the controls, or to the right edge for the volume. The top bar shows up in fullscreen and in windows without a border.

The wheel works on most things: over the timeline it seeks, over the speed button it changes the speed, over the subtitle and audio buttons it switches tracks, and anywhere else on the bottom panels it changes the volume.

Right click opens the menu at the pointer. In a menu, the arrows move, Enter picks, Backspace goes back and Esc closes.

Anything can go on a key in `input.conf`. A few to start with:

```
m       script-binding aura/menu
Ctrl+k  script-binding aura/keybinds
Ctrl+o  script-binding aura/open-file
Tab     script-binding aura/toggle-ui
```

`keybinds` searches every key and command, and `toggle-ui` keeps the controls on screen until you press it again. The rest is in [docs/keys.md](docs/keys.md).

## Documentation

| File | What's in it |
| --- | --- |
| [docs/keys.md](docs/keys.md) | Every command you can put on a key, and the keys in menus |
| [docs/scripts.md](docs/scripts.md) | Opening menus and adding buttons from your own script |
| [script-opts/aura.conf](script-opts/aura.conf) | Every setting, with its default and what it does |

## License

[GPL-3.0](LICENSE).

<details>
<summary>Third-party notices</summary>

- [Smooth](https://github.com/fursonek/smooth): the look, and the maths for the springs and the palette. MIT or Apache-2.0.
- [uosc](https://github.com/tomasklaen/uosc): ideas for the controls. LGPL-2.1.
- [Inter](https://github.com/rsms/inter): the text font, cut down and renamed. SIL Open Font License 1.1.
- [Fluent UI System Icons](https://github.com/microsoft/fluentui-system-icons): the icons, packed into a font. MIT.
- [Big Buck Bunny](https://peach.blender.org) by the Blender Foundation: the film in the screenshots. CC BY 3.0.

The full texts are in [licenses](licenses), with details in [NOTICE](NOTICE).

</details>
