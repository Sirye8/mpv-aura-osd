"""Build the two fonts mpv-aura-osd ships, and the Lua tables that go with them.

usage: python tools/make-fonts.py <Inter ttf folder> <FluentSystemIcons-Regular.ttf> <FluentSystemIcons-Filled.ttf>

The metrics are set so that an ASS font size is the size of the em in pixels, and so that text
aligned to the middle has its capitals in the middle.
"""
import json
import sys
from pathlib import Path

from fontTools import subset
from fontTools.ttLib import TTFont

ROOT = Path(__file__).resolve().parent.parent
FONTS = ROOT / "fonts"
LIB = ROOT / "scripts" / "aura" / "lib"

TEXT = [*range(0x20, 0x7F), *range(0xA0, 0x250), *range(0x2B0, 0x300), *range(0x300, 0x370), *range(0x370, 0x400),
        *range(0x400, 0x530), *range(0x1E00, 0x1F00), *range(0x2010, 0x2028), *range(0x2030, 0x203B),
        0x20AC, 0x2116, 0x2122, 0x2190, 0x2191, 0x2192, 0x2193, 0x2212, 0x00D7]

# name in mpv-aura-osd -> name in Fluent; a leading * takes the filled style
ICONS = {
    "menu": "navigation_24", "subtitles": "closed_caption_24", "audio": "headphones_sound_wave_24", "video": "video_clip_24",
    "profiles": "options_24", "settings": "settings_24", "playlist": "text_bullet_list_24", "chapters": "bookmark_24",
    "play": "*play_24", "pause": "*pause_24", "previous": "*previous_24", "next": "*next_24",
    "chevron_left": "chevron_left_24", "chevron_right": "chevron_right_24", "chevron_up": "chevron_up_24", "chevron_down": "chevron_down_24",
    "loop_playlist": "arrow_repeat_all_24", "loop_file": "arrow_repeat_1_24", "shuffle": "arrow_shuffle_24",
    "fullscreen": "full_screen_maximize_24", "fullscreen_exit": "full_screen_minimize_24",
    "volume_high": "speaker_2_24", "volume_low": "speaker_1_24", "volume_none": "speaker_0_24", "volume_mute": "speaker_mute_24",
    "speed": "top_speed_24", "quality": "hd_24", "close": "dismiss_24", "minimize": "subtract_24", "maximize": "maximize_24",
    "restore": "square_multiple_24", "arrow_left": "arrow_left_24", "check": "checkmark_24", "search": "search_24",
    "folder": "folder_24", "file": "document_24", "loading": "spinner_ios_20", "warning": "warning_24", "info": "info_24",
    "add": "add_24", "remove": "delete_24", "arrow_up": "arrow_up_24", "arrow_down": "arrow_down_24", "open": "folder_open_24",
    "palette": "color_24", "keyboard": "keyboard_24", "download": "arrow_download_24", "globe": "globe_24", "edit": "edit_24",
    "copy": "copy_24", "paste": "clipboard_paste_24", "power": "power_24", "camera": "camera_24", "device": "speaker_box_24",
    "image": "image_24", "motion": "flash_flow_24", "layout": "panel_bottom_20", "sliders": "wrench_24", "reset": "arrow_reset_24", "open_new": "open_24",
    "live": "live_24", "clock": "clock_24", "editions": "layer_24", "chart": "data_histogram_24", "music": "music_note_2_24", "drive": "hard_drive_24",
    "history": "history_24", "home": "home_24", "person": "person_circle_24", "crop": "crop_24", "link": "link_24", "forward": "fast_forward_24",
    "undo": "arrow_undo_24", "cut": "cut_24", "gif": "gif_24", "heart": "heart_24", "moon": "weather_moon_24", "chat": "chat_24", "quote": "text_quote_24",
    "timer": "timer_24", "zoom": "zoom_in_24", "sparkle": "sparkle_24", "font": "text_font_24", "frame_next": "next_frame_24", "frame_previous": "previous_frame_24",
    "mic": "mic_24", "film": "movies_and_tv_24", "torrent": "cloud_arrow_down_24", "wand": "wand_24", "loop_ab": "arrow_bidirectional_left_right_24", "tap": "tap_single_24",
    "pin": "pin_24", "unpin": "pin_off_24", "people": "people_24", "upload": "arrow_upload_24", "bars": "device_eq_24",
}


def rename(font, family, style):
    name = font["name"]
    name.names = [n for n in name.names if n.nameID in (0, 13, 14)]
    for i, s in {1: family, 2: style, 4: f"{family} {style}", 6: f"{family}-{style}".replace(" ", "")}.items():
        name.setName(s, i, 3, 1, 0x409)
        name.setName(s, i, 1, 0, 0)


def measure(font, up, down):
    head, os2 = font["hhea"], font["OS/2"]
    head.ascent, head.descent, head.lineGap = up, -down, 0
    os2.sTypoAscender, os2.sTypoDescender, os2.sTypoLineGap = up, -down, 0
    os2.usWinAscent, os2.usWinDescent = up, down


def cut(font, codes, features):
    o = subset.Options()
    o.layout_features, o.hinting, o.name_IDs, o.notdef_outline = features, False, ["*"], True
    s = subset.Subsetter(o)
    s.populate(unicodes=codes)
    s.subset(font)


def text(src, out, style, bold):
    font = TTFont(src)
    # Digits of one width, so that a running clock does not shake.
    tab = {}
    for f in font["GSUB"].table.FeatureList.FeatureRecord:
        if f.FeatureTag == "tnum":
            for i in f.Feature.LookupListIndex:
                for st in font["GSUB"].table.LookupList.Lookup[i].SubTable:
                    tab.update(getattr(getattr(st, "ExtSubTable", st), "mapping", {}))
    for t in font["cmap"].tables:
        for c in map(ord, "0123456789:"):
            if t.cmap.get(c) in tab:
                t.cmap[c] = tab[t.cmap[c]]
    cut(font, TEXT, ["kern", "mark", "mkmk", "ccmp"])
    upem, cap = font["head"].unitsPerEm, font["OS/2"].sCapHeight
    measure(font, round((upem + cap) / 2), round((upem - cap) / 2))
    rename(font, "Aura Inter", style)
    os2 = font["OS/2"]
    os2.usWeightClass, os2.fsSelection = (700, 0x20) if bold else (400, 0x40)
    font["head"].macStyle = 1 if bold else 0
    font.save(out)
    adv, cmap = font["hmtx"], font.getBestCmap()
    return {c: round(adv[g][0] * 1000 / upem) for c, g in cmap.items()}


def icons(regular, filled, out):
    sheets = {False: (TTFont(regular), json.loads(Path(regular).with_suffix(".json").read_text())),
              True: (TTFont(filled), json.loads(Path(filled).with_suffix(".json").read_text()))}
    from fontTools.fontBuilder import FontBuilder
    from fontTools.pens.boundsPen import BoundsPen
    from fontTools.pens.transformPen import TransformPen
    from fontTools.pens.ttGlyphPen import TTGlyphPen
    glyphs, cmap, table = {".notdef": TTGlyphPen(None).glyph()}, {}, {}
    for i, (ours, theirs) in enumerate(ICONS.items()):
        full = theirs.startswith("*")
        font, names = sheets[full]
        code = names[f"ic_fluent_{theirs.lstrip('*')}_{'filled' if full else 'regular'}"]
        gs, g = font.getGlyphSet(), font.getBestCmap()[code]
        pen = TTGlyphPen(None)
        k = 1000 / font["head"].unitsPerEm
        # The drawings sit in a square as wide as the glyph; put the middle of that square on the middle of the em.
        w = gs[g].width * k
        b = BoundsPen(gs)
        gs[g].draw(b)
        mid = (b.bounds[1] + b.bounds[3]) / 2 * k
        box = font["hhea"].ascent + font["hhea"].descent
        middle = box / 2 * k if abs(box / 2 * k - mid) < 120 else mid
        gs[g].draw(TransformPen(pen, (k, 0, 0, k, (1000 - w) / 2, 500 - middle)))
        glyphs[ours], cmap[0xE000 + i], table[ours] = pen.glyph(), ours, 0xE000 + i
    fb = FontBuilder(1000, isTTF=True)
    fb.setupGlyphOrder(list(glyphs))
    fb.setupCharacterMap(cmap)
    fb.setupGlyf(glyphs)
    fb.setupHorizontalMetrics({g: (1000, fb.font["glyf"][g].xMin if hasattr(fb.font["glyf"][g], "xMin") else 0) for g in glyphs})
    fb.setupHorizontalHeader(ascent=1000, descent=0)
    fb.setupNameTable({"familyName": "Aura Icons", "styleName": "Regular"})
    fb.setupOS2(sTypoAscender=1000, sTypoDescender=0, usWinAscent=1000, usWinDescent=0)
    fb.setupPost()
    fb.save(out)
    return table


def main(inter, regular, filled):
    inter = Path(inter)
    wide = [text(inter / "Inter-Medium.ttf", FONTS / "AuraInter-Regular.ttf", "Regular", False),
            text(inter / "Inter-SemiBold.ttf", FONTS / "AuraInter-Bold.ttf", "Bold", True)]
    out = ["-- Made by tools/make-fonts.py. Widths in thousandths of the font size.", "return {"]
    for w in wide:
        out.append("\t{" + ",".join(f"[{c}]={a}" for c, a in sorted(w.items())) + "},")
    (LIB / "widths.lua").write_text("\n".join(out + ["}", ""]), newline="\n")
    t = icons(regular, filled, FONTS / "AuraIcons.ttf")
    rows = [f"\t{k} = '{''.join(f'{chr(92)}{b}' for b in chr(v).encode())}'," for k, v in t.items()]
    (LIB / "icons.lua").write_text("\n".join(["-- Made by tools/make-fonts.py.", "return {", *rows, "}", ""]), newline="\n")


if __name__ == "__main__":
    main(*sys.argv[1:4])
