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

fn sq(x: f32) -> f32 {
    return x * x;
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

// Where a jellyfish is on its slow climb, before its strokes move it about. The flecks use this
// to know what lights them.
struct Home {
    at: vec2f,
    size: f32,
    near: f32,
    life: f32,
    h: f32,
    // 0 moon jelly, 1 sea nettle, 2 comb jelly, 3 crown jelly.
    kind: f32,
}

fn home(i: f32) -> Home {
    let aspect = u.res.x / u.res.y;
    let t = u.time * u.pace;
    let h = hash(i * 17.3 + u.world);
    let near = 0.25 + 0.75 * hash(i * 5.9 + u.world);
    let pick = hash(i * 4.1 + u.world + 3.0);
    let kind = select(select(select(3.0, 2.0, pick < 0.86), 1.0, pick < 0.68), 0.0, pick < 0.45);
    var span = array<f32, 4>(1.0, 1.25, 0.75, 0.85);
    let size = (0.025 + 0.070 * near * near) * span[u32(kind)];
    // Each rises from below the main screen to well above the upper one.
    let climb = t * (0.009 + 0.017 * near) / 2.7 + h;
    let again = floor(climb) * 31.0 + i;
    let sway = 0.09 * sin(t * 0.09 + h * 9.0);
    return Home(vec2f((hash(again * 3.7 + u.world) - 0.5) * aspect * 0.95 + sway, -0.75 + fract(climb) * 2.7),
                size, near, fract(climb), h, kind);
}

fn rainbow(x: f32) -> vec3f {
    return 0.5 + 0.5 * cos(6.2831853 * (x + vec3f(0.0, 0.33, 0.67)));
}

// A comb jelly: a clear egg with rows of cilia, along which waves of rainbow light run. It does
// not pulse. It rows through the water, with two long tentacles trailing.
fn comb(w: vec2f, i: f32, home: Home) -> vec3f {
    let t = u.time * u.pace;
    let size = home.size;
    let near = home.near;
    let h = home.h;
    var q = w - home.at - vec2f(0.0, 0.25 * size * sin(t * 0.5 + h * 30.0));
    if (abs(q.x) > size * 2.4 || q.y > size * 1.8 || q.y < -size * 8.0) {
        return vec3f(0.0);
    }
    let blur = 1.0 + 2.2 * (1.0 - near);
    let px = u.scale / u.res.y * blur;
    let c = mix(tint(hash(i * 2.2 + u.world)), vec3f(0.10, 0.42, 0.62), 0.45 * (1.0 - near));
    // It rolls and tilts slowly as it goes.
    let lean = 0.20 * sin(t * 0.21 + h * 20.0);
    q = vec2f(q.x * cos(lean) - q.y * sin(lean), q.x * sin(lean) + q.y * cos(lean));
    let e = vec2f(q.x / (size * 0.82), q.y / (size * 1.05));
    let r = length(e * vec2f(1.0 + 0.12 * e.y, 1.0));
    let edge = px / size;
    let inside = smoothstep(edge, -edge, r - 1.0);
    var light = c * inside * (0.04 + 0.30 * pow(clamp(r, 0.0, 1.0), 5.0));
    // Rows of cilia, each with a ripple of light running down it.
    let across = sqrt(max(0.0, 1.0 - e.y * e.y));
    for (var k = -2.0; k <= 2.0; k += 1.0) {
        let d = abs(q.x - k * 0.36 * across * size * 0.82);
        let wave = pow(0.5 + 0.5 * sin(e.y * 13.0 - t * 5.0 + k * 1.1 + h * 30.0), 3.0);
        let row = select(mix(c, vec3f(1.0), 0.5 * wave), rainbow(e.y * 0.9 + t * 0.08 + k * 0.12 + h), u.colors == 0u);
        light += row * smoothstep(px * 1.6, 0.0, d) * (0.25 + 0.75 * wave) * smoothstep(1.0, 0.78, abs(e.y))
               * inside * 0.55;
    }
    // Two long tentacles, trailing and rippling.
    let s = (-q.y - size * 0.9) / (size * 6.0);
    if (s > 0.0 && s < 1.0) {
        for (var k = -1.0; k <= 1.0; k += 2.0) {
            let x = k * 0.4 * size + size * 0.55 * s * sin(s * 7.0 - t * 1.2 + k * 2.0) + size * 0.5 * lean * s * s * 6.0;
            let beads = 0.7 + 0.3 * sin(s * 80.0 + k);
            light += c * smoothstep(px * 1.8, 0.0, abs(q.x - x)) * pow(1.0 - s, 1.2) * beads * 0.35;
        }
    }
    light += c * exp(-sq(length(q) / (size * 0.9))) * 0.06;
    return light * (0.30 + 0.75 * near)
         * smoothstep(0.0, 0.04, home.life) * smoothstep(1.0, 0.96, home.life);
}

fn jellyfish(w: vec2f, i: f32) -> vec3f {
    let t = u.time * u.pace;
    let home = home(i);
    let h = home.h;
    let near = home.near;
    let size = home.size;
    let life = home.life;
    if (home.kind == 2.0) {
        return comb(w, i, home);
    }
    let nettle = home.kind == 1.0;
    let crown = home.kind == 3.0;
    let beat = t * (1.9 - near * 0.7) + h * 40.0;
    // A swim stroke: a quick contraction that drives the water out, then a slow relaxing glide.
    let ph = fract(beat / 6.2831853);
    let stroke = smoothstep(0.0, 0.26, ph);
    let squeeze = select(1.0 - smoothstep(0.0, 1.0, (ph - 0.26) / 0.74), stroke, ph < 0.26);
    // Streaming out behind just after the push, and settling during the glide.
    let thrust = smoothstep(0.0, 0.14, ph) * smoothstep(0.40, 0.18, ph);
    // They surge on each stroke and sink back a little between.
    let surge = 0.55 * size * (stroke - smoothstep(0.26, 1.0, ph));
    let at = home.at + vec2f(0.0, surge);
    var q = w - at;
    if (abs(q.x) > size * select(4.0, 5.0, nettle) || q.y > size * 3.0 || q.y < -size * select(select(8.0, 11.0, crown), 12.0, nettle)) {
        return vec3f(0.0);
    }
    // Far ones are out of focus, and lost a little in the murk.
    let blur = 1.0 + 2.2 * (1.0 - near);
    let px = u.scale / u.res.y * blur;
    var body = tint(hash(i * 2.2 + u.world));
    // The crown jelly of the deep is red, unless one color was asked for.
    if (crown && u.colors == 0u) {
        body = mix(body, vec3f(0.95, 0.14, 0.24), 0.8);
    }
    let c = mix(body, vec3f(0.10, 0.42, 0.62), 0.45 * (1.0 - near));
    let lean = 0.22 * sin(t * 0.13 + h * 30.0) + 0.05 * (squeeze - 0.5);
    // The sideways drift swings them along, and the tentacles trail behind it.
    let drift = 0.43 * size * cos(t * 0.09 + h * 9.0);
    q = vec2f(q.x * cos(lean) - q.y * sin(lean), q.x * sin(lean) + q.y * cos(lean));
    let wide = size * (1.10 - 0.30 * squeeze) * select(select(1.0, 0.85, crown), 1.15, nettle);
    let tall = size * (0.70 + 0.22 * squeeze) * select(select(1.0, 1.4, crown), 0.85, nettle);
    var light = vec3f(0.0);

    // The bell: a see-through dome, boxier than an ellipse, with a scalloped hem.
    let e = vec2f(q.x / wide, q.y / tall);
    let n = 2.4;
    let r = pow(pow(abs(e.x), n) + pow(max(e.y, 0.0), n) + sq(max(-e.y, 0.0)), 1.0 / n);
    // The nettle's hem is deeply lobed, the crown's nearly straight.
    let lobes = select(select(0.05 * abs(sin(e.x * 13.0)), 0.03 * abs(sin(e.x * 22.0)), crown),
                       0.17 * abs(sin(e.x * 4.5)), nettle);
    let hem = -0.10 - lobes + 0.24 * squeeze * e.x * e.x;
    let edge = px / size;
    let inside = smoothstep(edge, -edge, r - 1.0) * smoothstep(-edge, edge, e.y - hem);
    // Glass: thin at the edge, so light gathers there, and thick at the crown.
    let thick = sqrt(max(0.0, 1.0 - min(r, 1.0) * min(r, 1.0)));
    let rim = pow(clamp(r, 0.0, 1.0), 6.0);
    let mottle = 0.8 + 0.4 * noise2(vec2f(e.x * 5.0 + i * 7.0, e.y * 5.0 - t * 0.04));
    light += c * inside * (0.05 + 0.16 * thick * mottle + 0.55 * rim);
    // Faint radial canals under the skin.
    let canals = pow(abs(sin(atan2(e.x, e.y + 0.45) * 12.0)), 14.0);
    light += c * inside * canals * (1.0 - rim) * 0.17 * smoothstep(0.1, 0.4, r);
    // The thick muscle ring around the margin.
    light += mix(c, vec3f(1.0), 0.35) * inside * exp(-sq((e.y - hem - 0.06) * 8.0)) * 0.55;
    // A soft sheen where the light catches the crown.
    let sheen = length((e - vec2f(-0.34, 0.50)) * vec2f(1.0, 2.4));
    light += vec3f(0.8, 0.95, 1.0) * inside * exp(-sq(sheen * 3.2)) * 0.12;
    // The four gonads: pale horseshoes showing through the middle.
    for (var k = -1.0; k <= 1.0; k += 1.0) {
        let g = (e - vec2f(k * 0.30, 0.22 + 0.06 * k * k)) * vec2f(1.0, 2.1);
        let ring = exp(-sq((length(g) - 0.24) * 11.0)) * (1.0 - 0.6 * smoothstep(0.0, -0.3, g.y));
        light += mix(c, vec3f(1.0), 0.55) * ring * inside * (0.34 - 0.10 * k * k) * select(1.0, 0.0, crown);
    }
    if (crown) {
        // The groove around the crown, and flashes running round the margin like an alarm.
        light += mix(c, vec3f(1.0), 0.4) * inside * exp(-sq((e.y - (0.30 - 0.14 * e.x * e.x)) * 13.0)) * 0.55;
        let flash = pow(0.5 + 0.5 * sin(e.x * 4.0 - t * 3.0 + h * 20.0), 12.0) * pow(0.5 + 0.5 * sin(t * 0.35 + h * 50.0), 3.0);
        light += vec3f(0.6, 0.9, 1.0) * inside * flash * rim * 1.4;
    }

    // Everything below hangs and trails. Surging up drags it out long; each pulse bunches it in.
    let reach = size * (6.5 + 1.2 * thrust - 0.6 * squeeze) * select(select(1.0, 1.25, crown), 1.55, nettle);
    let down = -q.y / reach;
    if (down > -0.05 && down < 1.0) {
        let s = max(down, 0.0);
        // It lags the bell: a wave runs down it after each stroke, and it swings behind a turn.
        let lag = beat - s * 3.2;
        let trail = size * (0.35 * sin(lag) * s + 1.4 * lean * s * s + drift * s * s);
        // Frilled oral arms: thick ribbons with ruffled edges, nearer the bell than the tentacles.
        for (var k = -2.5; k <= 2.5; k += 1.0) {
            if (abs(k) > select(1.5, 2.5, nettle)) {
                continue;
            }
            let x = k * wide * 0.17 * (1.0 - 0.3 * s * squeeze) + trail * 0.8
                  + size * 0.20 * sin(s * 9.0 - beat * 0.8 + k * 4.0) * (0.2 + s);
            let ruffle = 0.55 + 0.45 * sin(s * 70.0 + k * 11.0 + beat * 0.3) * sin(s * 23.0 + k * 3.0);
            let width = size * 0.085 * select(1.0, 2.2, nettle) * (1.0 - s * 1.35) * (0.7 + 0.6 * ruffle);
            light += mix(c, vec3f(1.0), 0.30) * smoothstep(max(width, px), 0.0, abs(q.x - x))
                   * step(s, select(0.70, 0.95, nettle)) * smoothstep(-0.05, 0.05, down) * select(0.40, 0.55, nettle);
        }
        // Fine tentacles, many and thin, fading toward their tips.
        for (var k = -6.0; k <= 6.0; k += 1.0) {
            // The crown jelly has just a few stiff ones, and one very long.
            if (crown && fract(k * 0.5) == 0.0) {
                continue;
            }
            let j = hash(i * 13.0 + k * 3.1);
            let len = select(0.65 + 0.35 * j, select(0.45, 1.0, k == 3.0), crown);
            let x = (k + 0.4 * (j - 0.5)) * wide * 0.140 * (1.0 - 0.35 * s * squeeze)
                  + trail * (0.8 + 0.4 * j)
                  + size * 0.28 * s * sin(s * (9.0 + 4.0 * j) - beat * 0.9 + k * 2.1)
                  + size * 0.16 * s * s * sin(t * 0.5 + k);
            let d = abs(q.x - x);
            let beads = 0.75 + 0.25 * sin(s * 90.0 + k * 5.0);
            light += c * smoothstep(px * select(1.6, 2.6, nettle), 0.0, d - px * 0.15) * pow(max(1.0 - s / len, 0.0), 1.5)
                   * beads * select(0.20, 0.28, nettle) * smoothstep(-0.05, 0.03, down);
        }
    }
    // A faint halo where the glow scatters in the water.
    light += c * exp(-sq(length(q / vec2f(1.0, 0.9)) / (size * 1.1))) * 0.08;
    // Nearer ones are brighter; all breathe with their own beat.
    return light * (0.30 + 0.75 * near) * (0.8 + 0.35 * squeeze)
         * smoothstep(0.0, 0.04, life) * smoothstep(1.0, 0.96, life);
}

// The colored light that the jellyfish throw on whatever floats near them.
fn lit_by_jellies(p: vec2f) -> vec3f {
    var light = vec3f(0.0);
    for (var i = 0.0; i < u.jellies; i += 1.0) {
        let home = home(i);
        let d = length((p - home.at) * vec2f(1.0, 1.15));
        if (d < home.size * 9.0) {
            let glow = exp(-d / (home.size * 3.5)) * (0.3 + 0.75 * home.near)
                     * smoothstep(0.0, 0.04, home.life) * smoothstep(1.0, 0.96, home.life);
            light += tint(hash(i * 2.2 + u.world)) * glow;
        }
    }
    return light;
}

// Drifting flecks, sinking slowly. They glint as they tumble, and shine with the light of
// whatever passes: a shaft from above, or a jellyfish close by.
fn snow(w: vec2f, rays: f32) -> vec3f {
    var light = vec3f(0.0);
    // A slow current that wanders, so that the flecks are not all alike in their drift.
    let current = (vec2f(noise2(w * 1.7 + u.time * 0.02), noise2(w * 1.7 + vec2f(9.0, -u.time * 0.02))) - 0.5) * 0.05;
    for (var layer = 0.0; layer < 3.0; layer += 1.0) {
        let n = 14.0 + 13.0 * layer;
        let off = vec2f(sin(u.time * 0.07 + layer) * 0.05, u.time * (0.006 + 0.003 * (2.0 - layer)));
        let g = (w + current * (1.0 + layer) + off) * n;
        let cell = floor(g);
        let h = hash2(cell.x + layer * 53.0, cell.y);
        if (h > 0.86) {
            let c = 0.25 + 0.5 * vec2f(hash(h * 991.0), hash(h * 577.0));
            let c2 = c + 0.12 * vec2f(sin(u.time * 0.4 + h * 90.0), cos(u.time * 0.3 + h * 50.0));
            let radius = 0.085 - 0.018 * layer;
            let d = length(fract(g) - c2);
            if (d < radius) {
                let tumble = 0.7 + 0.3 * sin(u.time * 1.3 + h * 80.0);
                let where_ = (cell + c2) / n - off;
                let lit = vec3f(0.35, 0.55, 0.65) * (1.0 + 3.5 * rays) * tumble
                        + lit_by_jellies(where_) * 2.2;
                light += lit * smoothstep(radius, 0.0, d) * (0.32 - 0.07 * layer);
            }
        }
    }
    return light;
}

// The distance from a point to the segment a-b, thinning from the radius ra to rb.
fn limb(p: vec2f, a: vec2f, b: vec2f, ra: f32, rb: f32) -> f32 {
    let ab = b - a;
    let k = clamp(dot(p - a, ab) / dot(ab, ab), 0.0, 1.0);
    return length(p - a - ab * k) - mix(ra, rb, k);
}

// One whale, nose to the right, about two units long. Returns its color, and how much it hides.
fn whale_body(q: vec2f, t: f32, rays: f32) -> vec4f {
    let along = clamp((q.x + 1.0) / 2.0, 0.0, 1.0);
    // The whole body undulates, most at the tail, which beats up and down.
    let bend = 0.09 * sq(1.0 - along) * sin(t * 1.25 - (1.0 - along) * 3.5);
    let y = q.y - bend - 0.03 * along;
    // Blunt head, long taper to the narrow tail stock.
    let girth = 0.27 * pow(along, 0.75) * sqrt(max(0.0, 1.0 - pow(along, 6.0))) + 0.022;
    // Rounder along the back than under the belly.
    let g = girth * (1.0 + 0.06 * clamp(y / girth, -1.0, 1.0));
    var d = max(abs(y) - g, abs(q.x) - 1.0);
    // The flukes: a crescent with swept tips, across the end of the tail.
    let fl = vec2f(q.x + 1.0, q.y - bend);
    let sweep = -0.03 - 0.17 * pow(abs(fl.y) / 0.2, 1.5);
    d = min(d, max(max(fl.x - sweep, sweep - 0.06 - fl.x), abs(fl.y) - 0.21));
    // A long flipper, swinging a little, and a low dorsal fin.
    let tip = vec2f(0.05 + 0.04 * sin(t * 0.8), -0.52 + 0.03 * sin(t * 0.8 + 1.0));
    d = min(d, limb(q, vec2f(0.42, -0.14), tip, 0.045, 0.014));
    d = min(d, limb(q, vec2f(-0.30, 0.10 + bend * 0.3), vec2f(-0.40, 0.19 + bend * 0.3), 0.028, 0.006));
    let hide = smoothstep(0.035, -0.035, d);

    // Light comes from above: the back catches a cool rim of it, the belly is paler.
    let side = clamp(y / max(girth, 0.03), -1.0, 1.0);
    let rim = exp(-sq((d + 0.012) * 26.0)) * smoothstep(0.1, 0.8, side) * (0.35 + 2.5 * rays);
    var col = vec3f(0.000, 0.003, 0.008) + vec3f(0.010, 0.030, 0.042) * smoothstep(0.0, -0.9, side);
    // Pleats along the throat: a few broad, soft folds, not fine lines.
    col += vec3f(0.004, 0.012, 0.018) * (0.5 + 0.5 * sin(q.x * 38.0)) * smoothstep(-0.2, -0.8, side)
         * smoothstep(0.1, 0.5, along) * smoothstep(0.98, 0.8, along) * hide;
    col += vec3f(0.035, 0.12, 0.17) * rim;
    // A small dark eye behind the corner of the mouth, in a paler patch.
    col += vec3f(0.05, 0.10, 0.12) * exp(-sq(length(q - vec2f(0.74, -0.06)) / 0.02)) * 0.6;
    return vec4f(col, hide * 0.94);
}

// Something very large goes by, far off, with a calf at its side. Returns the color to blend in,
// and how much to blend it.
fn whale(w: vec2f, rays: f32) -> vec4f {
    let every = u.whale_every;
    if (every <= 0.0) {
        return vec4f(0.0);
    }
    let n = floor(u.time / every);
    let t = u.time - n * every - 25.0;
    if (t < 0.0 || t > 75.0) {
        return vec4f(0.0);
    }
    let aspect = u.res.x / u.res.y;
    let way = select(-1.0, 1.0, hash(n + u.world) > 0.5);
    let at = vec2f(way * (t / 75.0 - 0.5) * (aspect + 1.6), 0.48 + 0.30 * hash(n * 3.0 + u.world) + 0.03 * sin(t * 0.11));
    var q = (w - at) / 0.42;
    q.x *= way;
    if (abs(q.x) > 1.8 || abs(q.y) > 1.0) {
        return vec4f(0.0);
    }
    let mother = whale_body(q, t, rays);
    // The calf keeps close, a little behind and below, beating its tail faster.
    let calf = whale_body((q - vec2f(-0.62 + 0.03 * sin(t * 0.3), -0.50 + 0.03 * sin(t * 0.4))) / 0.42, t * 1.5 + 2.0, rays);
    let alpha = 1.0 - (1.0 - mother.a) * (1.0 - calf.a);
    let col = (mother.rgb * mother.a * (1.0 - calf.a) + calf.rgb * calf.a) / max(alpha, 0.0001);
    // It comes up out of the dark, and goes back into it.
    return vec4f(col, alpha * smoothstep(0.0, 8.0, t) * smoothstep(75.0, 67.0, t));
}

fn spot(d: f32, r: f32) -> f32 {
    return exp(-d * d / (r * r));
}

// A long eel rippling across, a string of lights down its belly.
fn eel(w: vec2f, p: f32, dir: f32, seed: f32) -> vec3f {
    let aspect = u.res.x / u.res.y;
    let t = u.time;
    let length_ = 0.55;
    let head = dir * (p - 0.5) * (aspect + 1.5);
    let a = (head - w.x) * dir / length_;
    if (a < -0.05 || a > 1.05) {
        return vec3f(0.0);
    }
    let base = -0.10 + 0.55 * hash(seed * 1.3);
    let cl = base + 0.03 * sin(a * 8.5 - t * 3.0) * (0.25 + a) + 0.05 * sin(t * 0.25 + seed);
    let rad = 0.015 * sqrt(clamp(a / 0.05, 0.0, 1.0)) * pow(max(1.0 - a, 0.0), 0.7) + 0.0015;
    let px = u.scale / u.res.y;
    let d = abs(w.y - cl) * 0.88;
    let body = smoothstep(px * 1.5, -px * 1.5, d - rad);
    let c = vec3f(0.30, 0.80, 0.95);
    var light = c * body * (0.025 + 0.10 * pow(clamp(d / rad, 0.0, 1.0), 4.0));
    // Photophores along the belly, each easing on and off.
    let cell = floor(a * 46.0);
    let centre = vec2f(head - dir * (cell + 0.5) / 46.0 * length_, 0.0);
    let belly = cl - rad * 0.55;
    let dot_ = spot(length(vec2f(w.x - centre.x, w.y - belly)), 0.0032);
    let fade = 0.55 + 0.45 * sin(t * 1.4 + cell * 0.8);
    light += vec3f(0.65, 0.95, 1.0) * dot_ * fade * 0.55 * smoothstep(0.05, 0.12, a);
    // A pale eye, and a glow in the water around the head.
    light += vec3f(0.8, 1.0, 1.0) * spot(length(vec2f(w.x - (head - dir * 0.008), w.y - cl - rad * 0.25)), 0.0028) * 0.8;
    light += c * spot(d, rad * 3.0) * 0.012 * smoothstep(0.0, 0.2, a);
    return light;
}

// An anglerfish: mostly dark, with a lure bobbing ahead of the teeth.
fn angler(w: vec2f, p: f32, dir: f32, seed: f32) -> vec3f {
    let aspect = u.res.x / u.res.y;
    let t = u.time;
    let at = vec2f(dir * (p - 0.5) * (aspect + 0.9), 0.05 + 0.5 * hash(seed * 1.7) + 0.02 * sin(t * 0.35));
    let q = vec2f((w.x - at.x) * dir, w.y - at.y);
    if (abs(q.x) > 0.25 || abs(q.y) > 0.2) {
        return vec3f(0.0);
    }
    let px = u.scale / u.res.y;
    let lure = vec2f(0.13 + 0.012 * sin(t * 0.9), 0.095 + 0.012 * sin(t * 1.3));
    let warm = vec3f(0.60, 0.95, 0.55);
    var light = warm * spot(length(q - lure), 0.006) * 0.9;
    light += warm * spot(length(q - lure), 0.035) * 0.10;
    // The thin stalk it hangs from.
    var near = 1.0;
    for (var k = 0.0; k <= 8.0; k += 1.0) {
        let s = k / 8.0;
        let pt = mix(vec2f(0.05, 0.05), lure, s) + vec2f(0.0, 0.03 * sin(s * 3.1416));
        near = min(near, length(q - pt));
    }
    light += warm * smoothstep(px * 1.5, 0.0, near) * 0.18;
    // What the lure shows of the fish: its outline, and a row of teeth below.
    let e = q / vec2f(0.09, 0.062);
    let lit = 1.0 / (1.0 + 90.0 * dot(q - lure, q - lure));
    light += warm * exp(-sq((length(e) - 1.0) * 9.0)) * (0.02 + 0.30 * lit);
    for (var k = 0.0; k < 2.0; k += 1.0) {
        let row = q.y + 0.016 - k * 0.026;
        let tooth = fract(q.x * 190.0 + k * 0.5);
        let shape = smoothstep(0.55, 0.0, abs(tooth - 0.5) * 2.0 + abs(row) * 55.0);
        light += vec3f(0.9, 1.0, 0.9) * shape * step(0.03, q.x) * step(q.x, 0.088) * (0.02 + 0.55 * lit);
    }
    light += vec3f(0.9, 1.0, 0.8) * spot(length(q - vec2f(0.058, 0.022)), 0.004) * (0.15 + 0.6 * lit);
    return light;
}

// A small school of lanternfish, each with a few lights of its own.
fn school(w: vec2f, p: f32, dir: f32, seed: f32) -> vec3f {
    let aspect = u.res.x / u.res.y;
    let t = u.time;
    let at = vec2f(dir * (p - 0.5) * (aspect + 1.0), 0.0 + 0.5 * hash(seed * 2.1) + 0.04 * sin(t * 0.3));
    if (abs(w.x - at.x) > 0.3 || abs(w.y - at.y) > 0.2) {
        return vec3f(0.0);
    }
    let px = u.scale / u.res.y;
    var light = vec3f(0.0);
    for (var i = 0.0; i < 14.0; i += 1.0) {
        let h = hash(i * 7.1 + seed);
        let me = at + vec2f((h - 0.5) * 0.36 + 0.02 * sin(t * 0.9 + i), (hash(i * 3.3 + seed) - 0.5) * 0.2 + 0.015 * sin(t * 0.7 + i * 2.0));
        let q = vec2f((w.x - me.x) * dir, w.y - me.y);
        let e = q / vec2f(0.017, 0.0062);
        let swish = 0.5 * sin(t * 6.0 + i * 1.7);
        let tail = (q - vec2f(-0.016, 0.004 * swish)) / vec2f(0.007, 0.0045 + 0.002 * abs(swish));
        let body = smoothstep(px * 1.5, -px * 1.5, (length(e) - 1.0) * 0.006);
        let rim = exp(-sq((length(e) - 1.0) * 5.0));
        light += vec3f(0.35, 0.65, 0.85) * (body * 0.05 + rim * 0.07) * smoothstep(1.4, 1.0, length(e));
        light += vec3f(0.35, 0.65, 0.85) * smoothstep(px * 1.5, -px * 1.5, (length(tail) - 1.0) * 0.004) * 0.05;
        for (var k = 0.0; k < 3.0; k += 1.0) {
            let dot_ = vec2f(-0.008 + k * 0.008, -0.0035);
            light += vec3f(0.7, 1.0, 1.0) * spot(length(q - dot_), 0.0018) * (0.35 + 0.25 * sin(t * 2.0 + i + k));
        }
    }
    return light;
}

// Now and then something lives to swim through: an eel, an anglerfish or a few small fish.
fn visitor(w: vec2f) -> vec3f {
    let every = 90.0;
    let n = floor(u.time / every);
    let lt = u.time - n * every;
    let span = 60.0;
    if (lt > span) {
        return vec3f(0.0);
    }
    let kind = hash(n * 5.3 + u.world);
    let dir = select(-1.0, 1.0, hash(n * 9.1 + u.world) > 0.5);
    let p = lt / span;
    let fade = smoothstep(0.0, 0.06, p) * smoothstep(1.0, 0.94, p);
    let seed = n + u.world;
    if (kind < 0.25) {
        return vec3f(0.0);
    }
    if (kind < 0.55) {
        return eel(w, p, dir, seed) * fade;
    }
    if (kind < 0.80) {
        return angler(w, p, dir, seed) * fade;
    }
    return school(w, p, dir, seed) * fade;
}

// Sunlight from far above, broken into long shafts that sway and shimmer as the surface moves.
fn shafts(w: vec2f) -> f32 {
    let t = u.time;
    let src = vec2f(0.25 * sin(t * 0.017), 3.4);
    let d = w - src;
    let ang = atan2(d.x, -d.y);
    let broad = noise2(vec2f(ang * 17.0 + t * 0.035, t * 0.02));
    let fine = noise2(vec2f(ang * 43.0 - t * 0.05, 11.0 + t * 0.03));
    // The surface ripples overhead, so the shafts waver slowly.
    let ripple = 0.75 + 0.25 * noise2(vec2f(ang * 9.0, t * 0.12));
    let ray = smoothstep(0.30, 0.85, broad) * (0.55 + 0.45 * fine) * ripple;
    // Strongest near the top, and gone before the dark below.
    return ray * smoothstep(-0.35, 1.5, w.y);
}

fn scene(p: vec2f) -> vec3f {
    let aspect = u.res.x / u.res.y;
    let w = (p - vec2f(aspect * 0.5, 0.5)) * u.scale + u.offset;
    let t = u.time;

    // Darkness below, a little blue light filtering from far above. The gradient is the one thing
    // that never moves, so it drifts very slowly, to spare the display.
    let up = smoothstep(-0.55, 1.6, w.y + 0.12 * sin(t * 0.011));
    var col = mix(vec3f(0.0015, 0.006, 0.014), vec3f(0.010, 0.070, 0.135), up * up + up * 0.15);
    let rays = shafts(w);
    col += vec3f(0.012, 0.062, 0.088) * rays * 1.5;
    // Haze hangs in the water in slow drifting banks, thicker and lighter toward the top.
    let bank = noise2(w * vec2f(1.3, 2.0) + vec2f(t * 0.012, -t * 0.005)) * 0.65
             + noise2(w * vec2f(3.1, 4.4) + vec2f(-t * 0.02, t * 0.008)) * 0.35;
    col += vec3f(0.006, 0.030, 0.048) * bank * smoothstep(-0.5, 1.6, w.y) * (1.0 + 1.5 * rays);
    col += vec3f(0.004, 0.012, 0.018) * noise2(w * 2.3 + vec2f(t * 0.01, -t * 0.006));

    let big = whale(w, rays);
    col = mix(col, big.rgb, big.a);
    col += snow(w, rays);

    var glow = visitor(w);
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
