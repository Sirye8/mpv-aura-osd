"""Write scripts/aura/shaders/aura-glass.glsl. Shader parameters are single numbers, so the list of them is long and made here."""
from pathlib import Path

SHAPES = 10  # as in lib/glass.lua
OUT = Path(__file__).resolve().parent.parent / "scripts" / "aura" / "shaders" / "aura-glass.glsl"

names = ["aura_n", "aura_k", "aura_sat", "aura_plain", "aura_shadow", "aura_rim0", "aura_rim1", "aura_fit", "aura_blur", "aura_bend", "aura_fringe", "aura_sw", "aura_sh"]
names += [f"aura_{e}{c}" for e in "tb" for c in "rgba"]
names += [f"aura_{c}{i}" for i in range(SHAPES) for c in "xywhro"]

head = "\n".join(f"//!PARAM {n}\n//!TYPE DYNAMIC float\n//!MINIMUM -100000\n//!MAXIMUM 100000\n0.0\n" for n in names)
shapes = "\n".join(f"    if (aura_n > {i}.5) c = pane(c, soft, p, vec4(aura_x{i}, aura_y{i}, aura_w{i}, aura_h{i}), aura_r{i}, aura_o{i});" for i in range(SHAPES))

# mpv runs shaders for screenshots too. Those have the size of the film, which is told when the window has another one.
WHEN = "aura_n HOOKED.w aura_sw = HOOKED.h aura_sh = * ! *"


def blur(src, dst, axis):
    step = "vec2(float(i), 0.0)" if axis == "x" else "vec2(0.0, float(i))"
    return f"""//!HOOK OUTPUT
//!BIND {src}
//!SAVE {dst}
//!WIDTH {src}.w
//!HEIGHT {src}.h
//!WHEN {WHEN}
//!DESC aura blur {axis}
vec4 hook() {{
    vec4 c = vec4(0.0);
    float s = 0.0;
    for (int i = -8; i <= 8; i++) {{
        float w = exp(-float(i * i) / 26.0);
        c += w * {src}_texOff({step} * aura_blur);
        s += w;
    }}
    return c / s;
}}
"""


OUT.write_text(f"""// mpv-aura-osd glass: blurs the picture behind the interface. Made by tools/make-shader.py.
// The tint, rim and shadow follow the glass of Smooth (https://github.com/fursonek/smooth, MIT or Apache-2.0).

{head}
//!HOOK OUTPUT
//!BIND HOOKED
//!SAVE AURA_S
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!WHEN {WHEN}
//!DESC aura shrink
vec4 hook() {{
    vec4 c = vec4(0.0);
    for (int y = 0; y < 4; y++)
        for (int x = 0; x < 4; x++)
            c += HOOKED_texOff(vec2(float(x), float(y)) * 2.0 - 3.0);
    return c / 16.0;
}}

{blur("AURA_S", "AURA_H", "x")}
{blur("AURA_H", "AURA_B", "y")}
//!HOOK OUTPUT
//!BIND HOOKED
//!BIND AURA_B
//!WHEN {WHEN}
//!DESC aura glass
float edge(vec2 p, vec4 s, float r) {{
    vec2 h = s.zw * 0.5;
    vec2 q = abs(p - s.xy - h) - h + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}}
// The picture behind the glass at a place, blurred, with its colors put in order.
vec3 order(vec3 soft) {{
    // Blur washes colours out; put some life back.
    soft = clamp(mix(vec3(dot(soft, vec3(0.2126, 0.7152, 0.0722))), soft, aura_sat), 0.0, 1.0);
    // White words need something darker than snow behind them, and dark ones something lighter than night. Only what
    // is too bright or too dark is moved, so the glass can stay clear everywhere else.
    float l = dot(soft, vec3(0.2126, 0.7152, 0.0722));
    if (aura_fit > 0.0) soft *= mix(1.0, aura_fit / max(l, 0.001), smoothstep(aura_fit * 0.6, 1.0, l));
    else soft = mix(soft, vec3(1.0), clamp((-aura_fit - l) / max(1.0 - l, 0.001), 0.0, 1.0));
    return soft;
}}
vec3 pane(vec3 c, vec3 soft, vec2 p, vec4 s, float r, float o) {{
    float reach = 26.0 * aura_k;
    if (o <= 0.0 || p.x < s.x - reach || p.y < s.y - reach || p.x > s.x + s.z + reach || p.y > s.y + s.w + reach * 1.3) return c;
    r = min(r, min(s.z, s.w) * 0.5);
    float d = edge(p, s, r);
    float inside = clamp(0.5 - d, 0.0, 1.0);
    if (inside < 1.0) {{
        // A wide soft shadow that falls a little, and a tight one at the edge.
        float f = edge(p - vec2(0.0, reach * 0.18), s, r);
        float wide = pow(1.0 - clamp(f / reach + 0.12, 0.0, 1.0), 3.0) * 0.62;
        float tight = pow(1.0 - clamp(d / (reach * 0.22), 0.0, 1.0), 2.0) * 0.20;
        c *= 1.0 - clamp((wide + tight) * aura_shadow, 0.0, 1.0) * o * (1.0 - inside);
    }}
    if (inside <= 0.0) return c;
    float t = clamp((p.y - s.y) / max(s.w, 1.0), 0.0, 1.0);
    vec4 tint = mix(vec4(aura_tr, aura_tg, aura_tb, aura_ta), vec4(aura_br, aura_bg, aura_bb, aura_ba), t);
    // Thick glass: near its edge, what is behind is pulled in from further away, and each color by another bit.
    float band = min(20.0 * aura_k, r);
    if (aura_bend > 0.0 && d > -band) {{
        vec2 e = vec2(edge(p + vec2(1.0, 0.0), s, r) - edge(p - vec2(1.0, 0.0), s, r), edge(p + vec2(0.0, 1.0), s, r) - edge(p - vec2(0.0, 1.0), s, r));
        float lean = 1.0 + d / band;
        vec2 away = e / max(length(e), 0.001) * lean * lean * aura_bend * 46.0 * aura_k;
        vec3 seen;
        seen.r = AURA_B_tex((p + away * (1.0 - 0.45 * aura_fringe)) / HOOKED_size).r;
        seen.g = AURA_B_tex((p + away) / HOOKED_size).g;
        seen.b = AURA_B_tex((p + away * (1.0 + 0.45 * aura_fringe)) / HOOKED_size).b;
        soft = order(seen) * (1.0 + 0.35 * aura_bend * lean * lean);
    }}
    // On the way to glass without blur, the sharp picture comes through.
    vec3 g = mix(mix(soft, c, aura_plain), tint.rgb, tint.a);
    float line = clamp(1.0 - abs(d + 0.5 * aura_k) / (0.5 * aura_k + 0.5), 0.0, 1.0);
    g = mix(g, vec3(1.0), line * mix(aura_rim0, aura_rim1, t));
    return mix(c, g, inside * o);
}}
vec4 hook() {{
    vec4 px = HOOKED_tex(HOOKED_pos);
    vec2 p = HOOKED_pos * HOOKED_size;
    vec3 c = px.rgb;
    vec3 soft = order(AURA_B_tex(AURA_B_pos).rgb);
{shapes}
    return vec4(c, px.a);
}}
""", newline="\n")
