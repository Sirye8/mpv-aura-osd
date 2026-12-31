<h1 align="center">Aura</h1>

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
  <img src="screenshots/controls.png" alt="Aura's controls over a video: a full-width timeline with colored chapters and a thumbnail above it, and three glass panels with buttons below" width="860">
</p>

> [!NOTE]
> Aura is not finished and has no release yet. The controls work. The menus don't exist yet, so those buttons open mpv's own lists for now. I have only tested it on Windows.

## Why

I like how much uosc can do and how [Smooth](https://github.com/fursonek/smooth) looks and moves. Aura is my try at having both in mpv. It is written from scratch in Lua with one shader for the glass, so there is no extra program to run.

## Highlights

- **Glass that blurs the video.** A shader blurs what is behind each panel. Where it can't run, such as on HDR output or without `gpu-next`, the panels are see-through without the blur.
- **Springs everywhere.** Panels rise a little under the pointer, lean towards it and give way when you press them. You can slow this down, take the bounce out or turn it off.
- **Two timelines.** By default the timeline has a panel of its own. It can also sit in the middle pill, which widens when you point at it. With [thumbfast](https://github.com/po5/thumbfast) installed you get thumbnails on hover and while dragging.
- **A pill for events.** Volume, seeking, pausing, speed and track changes show up in a small pill that leaves again by itself.
- **Your layout.** Pick which buttons go left, middle and right, the accent color, dark or light, and the size.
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

Move the pointer to the bottom of the window for the controls, or to the right edge for the volume. The top bar shows up in fullscreen and in windows without a border.

The wheel works on most things: over the timeline it seeks, over the speed button it changes the speed, over the subtitle and audio buttons it switches tracks, and anywhere else on the bottom panels it changes the volume.

Two commands you can put on a key in `input.conf`:

```
Tab  script-binding aura/toggle-ui
F1   script-binding aura/flash-title
```

`toggle-ui` keeps the controls on screen until you press it again. `flash-title` shows the title.

## Documentation

| File | What's in it |
| --- | --- |
| [script-opts/aura.conf](script-opts/aura.conf) | Every setting, with its default and what it does |

## License

[GPL-3.0](LICENSE).

<details>
<summary>Third-party notices</summary>

- [Smooth](https://github.com/fursonek/smooth): the look, and the maths for the springs and the palette. MIT or Apache-2.0.
- [uosc](https://github.com/tomasklaen/uosc): ideas for the controls. LGPL-2.1.
- [Inter](https://github.com/rsms/inter): the text font, cut down and renamed. SIL Open Font License 1.1.
- [Fluent UI System Icons](https://github.com/microsoft/fluentui-system-icons): the icons, packed into a font. MIT.

The full texts are in [licenses](licenses), with details in [NOTICE](NOTICE).

</details>
