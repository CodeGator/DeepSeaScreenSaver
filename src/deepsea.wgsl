struct Uniforms {
    res: vec2f,
    time: f32,
    // Shared by all the screens, so that they show the same water.
    world: f32,
    fade: f32,
    // How fast the jellyfish move; 1 is as designed.
    pace: f32,
    // Where this screen's centre is from the main one's, in main screen heights, y up.
    offset: vec2f,
    // This screen's height relative to the main one's.
    scale: f32,
    jellies: f32,
    // Seconds from one whale to the next; 0 for none.
    whale_every: f32,
    // 0 for jellyfish of every color, or one of the single colors in `tint`.
    colors: u32,
}

@group(0) @binding(0) var<uniform> u: Uniforms;

@vertex
fn vs(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    let uv = vec2f(f32((i << 1u) & 2u), f32(i & 2u));
    return vec4f(uv * 2.0 - 1.0, 0.0, 1.0);
}

fn hash(n: f32) -> f32 {
    var x = bitcast<u32>(n + 1.5);
    x = (x ^ (x >> 16u)) * 0x45d9f3bu;
    x = (x ^ (x >> 16u)) * 0x45d9f3bu;
    x = x ^ (x >> 16u);
    return f32(x >> 8u) / 16777216.0;
}

fn hash2(a: f32, b: f32) -> f32 {
    return hash(a + hash(b) * 4099.0);
}

// All positions are in "world" units: main screen heights from the main
// screen's centre, so a monitor above simply looks further up the same water.

fn noise2(p: vec2f) -> f32 {
    let i = floor(p);
    let f = smoothstep(vec2f(0.0), vec2f(1.0), p - i);
    return mix(mix(hash2(i.x, i.y), hash2(i.x + 1.0, i.y), f.x),
               mix(hash2(i.x, i.y + 1.0), hash2(i.x + 1.0, i.y + 1.0), f.x), f.y);
}

fn tint(h: f32) -> vec3f {
    if (u.colors > 0u) {
        // In the order `options::PALETTES` names them.
        var single = array<vec3f, 4>(vec3f(0.18, 0.70, 1.0), vec3f(0.60, 0.34, 1.0),
            vec3f(1.0, 0.34, 0.66), vec3f(1.0, 0.64, 0.24));
        // Each is paled a little differently, so they are not all alike.
        return mix(single[u.colors - 1u], vec3f(1.0), 0.25 * h * h);
    }
    if (h < 0.42) { return vec3f(0.18, 0.75, 0.95); }
    if (h < 0.68) { return vec3f(0.55, 0.35, 1.0); }
    if (h < 0.90) { return vec3f(1.0, 0.35, 0.68); }
    return vec3f(1.0, 0.66, 0.28);
}

fn jellyfish(w: vec2f, i: f32) -> vec3f {
    let aspect = u.res.x / u.res.y;
    let t = u.time * u.pace;
    let h = hash(i * 17.3 + u.world);
    let near = 0.25 + 0.75 * hash(i * 5.9 + u.world);
    let size = 0.025 + 0.070 * near * near;
    // Each rises from below the main screen to well above the upper one.
    let climb = t * (0.009 + 0.017 * near) / 2.7 + h;
    let life = fract(climb);
    let again = floor(climb) * 31.0 + i;
    let beat = t * (1.9 - near * 0.7) + h * 40.0;
    let squeeze = pow(0.5 + 0.5 * sin(beat), 2.0);
    // They surge as they squeeze and sink back a little between.
    var at = vec2f((hash(again * 3.7 + u.world) - 0.5) * aspect * 0.95 + 0.09 * sin(t * 0.09 + h * 9.0),
                   -0.75 + life * 2.7 + 0.35 * size * sin(beat - 1.2));
    var q = w - at;
    if (abs(q.x) > size * 3.5 || q.y > size * 3.0 || q.y < -size * 7.5) {
        return vec3f(0.0);
    }
    let lean = 0.22 * sin(t * 0.13 + h * 30.0);
    q = vec2f(q.x * cos(lean) - q.y * sin(lean), q.x * sin(lean) + q.y * cos(lean));
    let px = u.scale / u.res.y;
    let c = tint(hash(i * 2.2 + u.world));
    let wide = size * (1.08 - 0.26 * squeeze);
    let tall = size * (0.72 + 0.20 * squeeze);
    var light = vec3f(0.0);

    // The bell: a glassy dome, bright at its edge, with a scalloped hem.
    let e = vec2f(q.x / wide, q.y / tall);
    let r = length(e);
    let hem = -0.10 - 0.07 * abs(sin(e.x * 11.0)) + 0.22 * squeeze * e.x * e.x;
    let inside = smoothstep(px / size, -px / size, r - 1.0) * smoothstep(-px / size, px / size, e.y - hem);
    let rim = pow(clamp(r, 0.0, 1.0), 5.0);
    let ribs = 0.75 + 0.25 * pow(abs(sin(atan2(e.x, e.y + 0.35) * 10.0)), 6.0);
    light += c * inside * (0.10 + 0.65 * rim * ribs);
    let heart = length((e - vec2f(0.0, 0.34)) * vec2f(1.0, 1.5));
    light += mix(c, vec3f(1.0), 0.45) * exp(-pow((heart - 0.27) * 9.0, 2.0)) * 0.34 * inside;
    light += c * inside * exp(-pow((e.y - hem) * 7.0, 2.0)) * 0.5;

    // Long fine tentacles, rippling behind.
    let down = -q.y / (size * 6.5);
    if (down > -0.02 && down < 1.0) {
        let s = max(down, 0.0);
        for (var k = -4.0; k <= 4.0; k += 1.0) {
            let x = k * wide * 0.22 * (1.0 - 0.35 * s * squeeze)
                  + size * 0.32 * s * sin(s * 11.0 - beat * 0.9 + k * 2.1)
                  + size * 0.18 * s * s * sin(t * 0.5 + k);
            let d = abs(q.x - x);
            light += c * smoothstep(px * 1.8, 0.0, d - px * 0.2) * pow(1.0 - s, 1.5) * 0.30;
        }
        // Two or three frilled arms down the middle.
        for (var k = -1.0; k <= 1.0; k += 1.0) {
            let x = k * wide * 0.16 + size * 0.22 * sin(s * 8.0 - beat * 0.8 + k * 4.0) * (0.3 + s);
            let thick = size * 0.10 * (1.0 - s * 1.5) * (0.7 + 0.5 * noise2(vec2f(s * 30.0, k * 7.0 + i)));
            light += c * smoothstep(max(thick, px), 0.0, abs(q.x - x)) * step(s, 0.62) * 0.34;
        }
    }
    light += c * exp(-length(q / vec2f(1.0, 0.9)) / (size * 0.9)) * 0.09;
    // Nearer ones are brighter; all breathe with their own beat.
    return light * (0.30 + 0.75 * near) * (0.8 + 0.35 * squeeze)
         * smoothstep(0.0, 0.04, life) * smoothstep(1.0, 0.96, life);
}

// Drifting flecks, sinking slowly.
fn snow(w: vec2f) -> f32 {
    var light = 0.0;
    for (var layer = 0.0; layer < 3.0; layer += 1.0) {
        let n = 14.0 + 13.0 * layer;
        let g = (w + vec2f(sin(u.time * 0.07 + layer) * 0.05, u.time * (0.006 + 0.003 * (2.0 - layer)))) * n;
        let cell = floor(g);
        let h = hash2(cell.x + layer * 53.0, cell.y);
        if (h > 0.86) {
            let c = 0.25 + 0.5 * vec2f(hash(h * 991.0), hash(h * 577.0));
            let c2 = c + 0.12 * vec2f(sin(u.time * 0.4 + h * 90.0), cos(u.time * 0.3 + h * 50.0));
            light += smoothstep((0.085 - 0.018 * layer), 0.0, length(fract(g) - c2)) * (0.32 - 0.07 * layer);
        }
    }
    return light;
}

// Something very large goes by, far off.
fn whale(w: vec2f) -> f32 {
    let every = u.whale_every;
    if (every <= 0.0) {
        return 0.0;
    }
    let n = floor(u.time / every);
    let t = u.time - n * every - 25.0;
    if (t < 0.0 || t > 75.0) {
        return 0.0;
    }
    let aspect = u.res.x / u.res.y;
    let way = select(-1.0, 1.0, hash(n + u.world) > 0.5);
    let at = vec2f(way * (t / 75.0 - 0.5) * (aspect + 1.6), 0.48 + 0.30 * hash(n * 3.0 + u.world) + 0.03 * sin(t * 0.11));
    var q = (w - at) / 0.42;
    q.x *= way;
    if (abs(q.x) > 1.6 || abs(q.y) > 0.8) {
        return 0.0;
    }
    q.y += 0.05 * sin(q.x * 2.2 + t * 0.9) * smoothstep(0.2, -1.0, q.x);
    // Blunt head, long taper to the flukes, and one flipper.
    let along = clamp((q.x + 1.0) / 2.0, 0.0, 1.0);
    let girth = 0.27 * pow(along, 0.75) * sqrt(max(0.0, 1.0 - pow(along, 6.0))) + 0.022;
    var d = max(abs(q.y - 0.03 * along) - girth, abs(q.x) - 1.0);
    let tail = vec2f(q.x + 1.08, abs(q.y));
    d = min(d, max(tail.y - 0.03 - max(0.0, 0.08 - tail.x) * 1.5, abs(tail.x) - 0.13));
    let fin = vec2f(q.x - 0.25 + (q.y + 0.2) * 0.9, q.y + 0.30);
    d = min(d, length(fin * vec2f(2.4, 1.0)) - 0.17);
    return smoothstep(0.035, -0.035, d) * smoothstep(0.0, 8.0, t) * smoothstep(75.0, 67.0, t);
}

fn scene(p: vec2f) -> vec3f {
    let aspect = u.res.x / u.res.y;
    let w = (p - vec2f(aspect * 0.5, 0.5)) * u.scale + u.offset;
    let t = u.time;

    // Darkness below, a little blue light filtering from far above.
    let up = smoothstep(-0.55, 1.6, w.y);
    var col = mix(vec3f(0.0015, 0.006, 0.014), vec3f(0.010, 0.070, 0.135), up * up + up * 0.15);
    let slant = w.x + w.y * 0.28;
    let beams = noise2(vec2f(slant * 5.0 + t * 0.05, t * 0.03)) * noise2(vec2f(slant * 13.0 - t * 0.08, 3.0));
    col += vec3f(0.010, 0.055, 0.075) * beams * smoothstep(-0.2, 1.5, w.y) * 1.4;
    col += vec3f(0.004, 0.012, 0.018) * noise2(w * 2.3 + vec2f(t * 0.01, -t * 0.006));

    col = mix(col, vec3f(0.000, 0.003, 0.008), whale(w) * 0.92);
    col += vec3f(0.35, 0.55, 0.65) * snow(w);

    var glow = vec3f(0.0);
    for (var i = 0.0; i < u.jellies; i += 1.0) {
        glow += jellyfish(w, i);
    }
    return col + vec3f(1.0) - exp(-glow * 1.2);
}

// p: y runs 0 (bottom) to 1 (top), x runs 0 to the aspect ratio.
@fragment
fn fs(@builtin(position) pos: vec4f) -> @location(0) vec4f {
    let p = vec2f(pos.x, u.res.y - pos.y) / u.res.y;
    var col = scene(p);
    col += (fract(52.9829189 * fract(dot(pos.xy, vec2f(0.06711056, 0.00583715)))) - 0.5) / 255.0;
    return vec4f(col * u.fade, 1.0);
}
