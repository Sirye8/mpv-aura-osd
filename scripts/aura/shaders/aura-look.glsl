// The looks of mpv-aura-osd: warmth, lifted blacks, darker corners, a little grain. Only there while one is used.

//!PARAM look_warm
//!TYPE DYNAMIC float
//!MINIMUM -1
//!MAXIMUM 1
0.0

//!PARAM look_fade
//!TYPE DYNAMIC float
//!MINIMUM 0
//!MAXIMUM 1
0.0

//!PARAM look_corners
//!TYPE DYNAMIC float
//!MINIMUM 0
//!MAXIMUM 1
0.0

//!PARAM look_grain
//!TYPE DYNAMIC float
//!MINIMUM 0
//!MAXIMUM 1
0.0

//!PARAM look_teal
//!TYPE DYNAMIC float
//!MINIMUM 0
//!MAXIMUM 1
0.0

//!HOOK MAINPRESUB
//!BIND HOOKED
//!DESC aura look
vec4 hook() {
    vec4 px = HOOKED_tex(HOOKED_pos);
    vec3 c = px.rgb;
    float l = dot(c, vec3(0.2126, 0.7152, 0.0722));
    // Warmer or colder, at the same brightness.
    vec3 w = c * vec3(1.0 + 0.16 * look_warm, 1.0 + 0.02 * look_warm, 1.0 - 0.20 * look_warm);
    c = w * (l / max(dot(w, vec3(0.2126, 0.7152, 0.0722)), 0.0001));
    // Dark parts a bit blue green, bright ones a bit orange.
    c += look_teal * (mix(vec3(-0.030, 0.008, 0.030), vec3(0.030, 0.006, -0.030), smoothstep(0.15, 0.75, l)) * smoothstep(0.0, 0.12, l));
    c = mix(c, c * 0.88 + 0.055, look_fade);
    vec2 p = HOOKED_pos - 0.5;
    c *= 1.0 - look_corners * 0.75 * smoothstep(0.18, 0.62, dot(p, p) * 1.25);
    float n = fract(sin(dot(floor(HOOKED_pos * HOOKED_size), vec2(12.9898, 78.233)) + float(frame % 512) * 1.37) * 43758.5453);
    c += (n - 0.5) * 0.09 * look_grain * (1.0 - 0.6 * l);
    return vec4(max(c, 0.0), px.a);
}
