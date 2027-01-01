// mpv-aura-osd glass: blurs the picture behind the interface. Made by tools/make-shader.py.
// The tint, rim and shadow follow the glass of Smooth (https://github.com/fursonek/smooth, MIT or Apache-2.0).

//!PARAM aura_n
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_k
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_sat
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_plain
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_shadow
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_rim0
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_rim1
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_fit
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_blur
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_bend
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_fringe
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_sw
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_sh
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_tr
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_tg
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_tb
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_ta
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_br
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_bg
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_bb
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_ba
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_x0
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_y0
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_w0
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_h0
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_r0
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_o0
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_x1
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_y1
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_w1
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_h1
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_r1
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_o1
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_x2
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_y2
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_w2
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_h2
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_r2
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_o2
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_x3
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_y3
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_w3
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_h3
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_r3
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_o3
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_x4
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_y4
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_w4
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_h4
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_r4
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_o4
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_x5
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_y5
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_w5
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_h5
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_r5
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_o5
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_x6
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_y6
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_w6
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_h6
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_r6
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_o6
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_x7
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_y7
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_w7
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_h7
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_r7
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_o7
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_x8
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_y8
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_w8
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_h8
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_r8
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_o8
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_x9
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_y9
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_w9
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_h9
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_r9
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!PARAM aura_o9
//!TYPE DYNAMIC float
//!MINIMUM -100000
//!MAXIMUM 100000
0.0

//!HOOK OUTPUT
//!BIND HOOKED
//!SAVE AURA_S
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!WHEN aura_n HOOKED.w aura_sw = HOOKED.h aura_sh = * ! *
//!DESC aura shrink
vec4 hook() {
    vec4 c = vec4(0.0);
    for (int y = 0; y < 4; y++)
        for (int x = 0; x < 4; x++)
            c += HOOKED_texOff(vec2(float(x), float(y)) * 2.0 - 3.0);
    return c / 16.0;
}

//!HOOK OUTPUT
//!BIND AURA_S
//!SAVE AURA_H
//!WIDTH AURA_S.w
//!HEIGHT AURA_S.h
//!WHEN aura_n HOOKED.w aura_sw = HOOKED.h aura_sh = * ! *
//!DESC aura blur x
vec4 hook() {
    vec4 c = vec4(0.0);
    float s = 0.0;
    for (int i = -8; i <= 8; i++) {
        float w = exp(-float(i * i) / 26.0);
        c += w * AURA_S_texOff(vec2(float(i), 0.0) * aura_blur);
        s += w;
    }
    return c / s;
}

//!HOOK OUTPUT
//!BIND AURA_H
//!SAVE AURA_B
//!WIDTH AURA_H.w
//!HEIGHT AURA_H.h
//!WHEN aura_n HOOKED.w aura_sw = HOOKED.h aura_sh = * ! *
//!DESC aura blur y
vec4 hook() {
    vec4 c = vec4(0.0);
    float s = 0.0;
    for (int i = -8; i <= 8; i++) {
        float w = exp(-float(i * i) / 26.0);
        c += w * AURA_H_texOff(vec2(0.0, float(i)) * aura_blur);
        s += w;
    }
    return c / s;
}

//!HOOK OUTPUT
//!BIND HOOKED
//!BIND AURA_B
//!WHEN aura_n HOOKED.w aura_sw = HOOKED.h aura_sh = * ! *
//!DESC aura glass
float edge(vec2 p, vec4 s, float r) {
    vec2 h = s.zw * 0.5;
    vec2 q = abs(p - s.xy - h) - h + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}
// The picture behind the glass at a place, blurred, with its colors put in order.
vec3 order(vec3 soft) {
    // Blur washes colours out; put some life back.
    soft = clamp(mix(vec3(dot(soft, vec3(0.2126, 0.7152, 0.0722))), soft, aura_sat), 0.0, 1.0);
    // White words need something darker than snow behind them, and dark ones something lighter than night. Only what
    // is too bright or too dark is moved, so the glass can stay clear everywhere else.
    float l = dot(soft, vec3(0.2126, 0.7152, 0.0722));
    if (aura_fit > 0.0) soft *= mix(1.0, aura_fit / max(l, 0.001), smoothstep(aura_fit * 0.6, 1.0, l));
    else soft = mix(soft, vec3(1.0), clamp((-aura_fit - l) / max(1.0 - l, 0.001), 0.0, 1.0));
    return soft;
}
vec3 pane(vec3 c, vec3 soft, vec2 p, vec4 s, float r, float o) {
    float reach = 26.0 * aura_k;
    if (o <= 0.0 || p.x < s.x - reach || p.y < s.y - reach || p.x > s.x + s.z + reach || p.y > s.y + s.w + reach * 1.3) return c;
    r = min(r, min(s.z, s.w) * 0.5);
    float d = edge(p, s, r);
    float inside = clamp(0.5 - d, 0.0, 1.0);
    if (inside < 1.0) {
        // A wide soft shadow that falls a little, and a tight one at the edge.
        float f = edge(p - vec2(0.0, reach * 0.18), s, r);
        float wide = pow(1.0 - clamp(f / reach + 0.12, 0.0, 1.0), 3.0) * 0.62;
        float tight = pow(1.0 - clamp(d / (reach * 0.22), 0.0, 1.0), 2.0) * 0.20;
        c *= 1.0 - clamp((wide + tight) * aura_shadow, 0.0, 1.0) * o * (1.0 - inside);
    }
    if (inside <= 0.0) return c;
    float t = clamp((p.y - s.y) / max(s.w, 1.0), 0.0, 1.0);
    vec4 tint = mix(vec4(aura_tr, aura_tg, aura_tb, aura_ta), vec4(aura_br, aura_bg, aura_bb, aura_ba), t);
    // Thick glass: near its edge, what is behind is pulled in from further away, and each color by another bit.
    float band = min(20.0 * aura_k, r);
    if (aura_bend > 0.0 && d > -band) {
        vec2 e = vec2(edge(p + vec2(1.0, 0.0), s, r) - edge(p - vec2(1.0, 0.0), s, r), edge(p + vec2(0.0, 1.0), s, r) - edge(p - vec2(0.0, 1.0), s, r));
        float lean = 1.0 + d / band;
        vec2 away = e / max(length(e), 0.001) * lean * lean * aura_bend * 46.0 * aura_k;
        vec3 seen;
        seen.r = AURA_B_tex((p + away * (1.0 - 0.45 * aura_fringe)) / HOOKED_size).r;
        seen.g = AURA_B_tex((p + away) / HOOKED_size).g;
        seen.b = AURA_B_tex((p + away * (1.0 + 0.45 * aura_fringe)) / HOOKED_size).b;
        soft = order(seen) * (1.0 + 0.35 * aura_bend * lean * lean);
    }
    // On the way to glass without blur, the sharp picture comes through.
    vec3 g = mix(mix(soft, c, aura_plain), tint.rgb, tint.a);
    float line = clamp(1.0 - abs(d + 0.5 * aura_k) / (0.5 * aura_k + 0.5), 0.0, 1.0);
    g = mix(g, vec3(1.0), line * mix(aura_rim0, aura_rim1, t));
    return mix(c, g, inside * o);
}
vec4 hook() {
    vec4 px = HOOKED_tex(HOOKED_pos);
    vec2 p = HOOKED_pos * HOOKED_size;
    vec3 c = px.rgb;
    vec3 soft = order(AURA_B_tex(AURA_B_pos).rgb);
    if (aura_n > 0.5) c = pane(c, soft, p, vec4(aura_x0, aura_y0, aura_w0, aura_h0), aura_r0, aura_o0);
    if (aura_n > 1.5) c = pane(c, soft, p, vec4(aura_x1, aura_y1, aura_w1, aura_h1), aura_r1, aura_o1);
    if (aura_n > 2.5) c = pane(c, soft, p, vec4(aura_x2, aura_y2, aura_w2, aura_h2), aura_r2, aura_o2);
    if (aura_n > 3.5) c = pane(c, soft, p, vec4(aura_x3, aura_y3, aura_w3, aura_h3), aura_r3, aura_o3);
    if (aura_n > 4.5) c = pane(c, soft, p, vec4(aura_x4, aura_y4, aura_w4, aura_h4), aura_r4, aura_o4);
    if (aura_n > 5.5) c = pane(c, soft, p, vec4(aura_x5, aura_y5, aura_w5, aura_h5), aura_r5, aura_o5);
    if (aura_n > 6.5) c = pane(c, soft, p, vec4(aura_x6, aura_y6, aura_w6, aura_h6), aura_r6, aura_o6);
    if (aura_n > 7.5) c = pane(c, soft, p, vec4(aura_x7, aura_y7, aura_w7, aura_h7), aura_r7, aura_o7);
    if (aura_n > 8.5) c = pane(c, soft, p, vec4(aura_x8, aura_y8, aura_w8, aura_h8), aura_r8, aura_o8);
    if (aura_n > 9.5) c = pane(c, soft, p, vec4(aura_x9, aura_y9, aura_w9, aura_h9), aura_r9, aura_o9);
    return vec4(c, px.a);
}
