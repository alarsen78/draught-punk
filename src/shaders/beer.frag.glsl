#ifdef GL_FRAGMENT_PRECISION_HIGH
precision highp float;
#else
precision mediump float;
#endif

uniform vec2 R;          // canvas size in (virtual) pixels
uniform float T;         // time in seconds
uniform sampler2D TX;    // scroller text bitmap
uniform vec2 TS;         // text bitmap size
uniform float K;         // kick-drum pulse: 1 on the kick, decaying to 0

const float HZ = 0.26;   // floor horizon
const float G0 = 0.12;   // glass bottom
const float G1 = 0.80;   // glass rim

float cx;                // horizontal centre (set in main)

// ---------------------------------------------------------------- helpers
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

float noise(vec2 p) {
  vec2 i = floor(p), f = fract(p);
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x),
             mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

float bayer2(vec2 a) { a = floor(a); return fract(dot(a, vec2(0.5, a.y * 0.75))); }
float bayer4(vec2 a) { return bayer2(0.5 * a) * 0.25 + bayer2(a); }

// ---------------------------------------------------------------- background
vec3 sky(vec2 uv) {
  float y = floor(uv.y * 48.0) / 48.0;            // copper-style banding
  vec3 low = vec3(1.0, 0.15, 0.55);
  vec3 mid = vec3(0.32, 0.03, 0.45);
  vec3 top = vec3(0.03, 0.0, 0.1);
  vec3 c = mix(low, mid, smoothstep(0.26, 0.55, y));
  c = mix(c, top, smoothstep(0.55, 0.95, y));

  // twinkling stars
  vec2 sp = floor(uv * R.y);
  float st = hash(sp);
  if (st > 0.993 && uv.y > 0.5)
    c = mix(c, vec3(0.8, 0.9, 1.0), 0.5 + 0.5 * sin(T * 3.0 + st * 400.0));

  // striped retro sun
  vec2 sc = vec2(cx * 0.45, HZ + 0.1);
  float r = 0.18;
  vec2 d = uv - sc;
  if (dot(d, d) < r * r) {
    vec3 sun = mix(vec3(1.0, 0.1, 0.6), vec3(1.0, 0.95, 0.3), smoothstep(-r * 0.8, r * 0.8, d.y));
    float below = -d.y / r;                          // 0 at centre, 1 at bottom
    bool gap = below > 0.0 && fract(below * 6.0 + T * 0.4) < below * 0.7;
    if (!gap) c = sun;
  }
  return c;
}

// Distance to a row of cumulus clouds sitting on a flat base at p.y = 0.
// Each cell of width 7h holds at most one cloud: a line of round puffs,
// tallest in the middle.
float cloudDist(vec2 p, float h, float seed) {
  float cw = h * 7.0;
  float cell = floor(p.x / cw);
  float d = 1e3;
  for (int k = -1; k <= 1; k++) {
    float id = cell + float(k);
    if (hash(vec2(id, seed)) < 0.3) continue;                 // gaps between clouds
    float hs = h * (0.6 + 0.4 * hash(vec2(id, seed + 2.0)));  // per-cloud size
    float ccx = (id + 0.5) * cw + (hash(vec2(id, seed + 1.0)) - 0.5) * cw * 0.25;
    float sp = hs * (0.55 + 0.3 * hash(vec2(id, seed + 4.0)));
    for (int j = 0; j < 5; j++) {
      float fj = float(j) - 2.0;                              // -2 .. 2
      float r = hs * (0.75 + 0.3 * hash(vec2(id * 5.0 + fj, seed + 3.0)))
              * (1.0 - 0.1 * fj * fj);
      vec2 o = vec2(ccx + fj * sp, 0.0);
      d = min(d, length(p - o) - r);
    }
  }
  return max(d, -p.y);                                        // flat bottom
}

vec3 cloudLayer(vec3 c, vec2 uv, float spd, float base, float h,
                float seed, vec3 dk, vec3 lt) {
  float px = 1.0 / R.y;
  vec2 p = vec2(uv.x + T * spd, uv.y - base);
  if (p.y < -px || p.y > h * 1.2) return c;
  float d = cloudDist(p, h, seed);
  if (d > px) return c;
  if (d > 0.0 || p.y < px) return dk * 0.6;                   // 1px outline
  // three flat tones: shadowed base, body, lit rim on the upper left
  vec3 body = mix(dk, lt, 0.65);
  if (p.y < h * 0.22) body = mix(dk, lt, 0.3);
  if (cloudDist(p + vec2(-1.0, 1.0) * px * 2.0, h, seed) > 0.0) body = lt;
  return body;
}

// cycling synthwave palette: magenta -> cyan -> violet -> sunset orange
vec3 barColor(float k) {
  k = fract(k) * 4.0;
  float t = smoothstep(0.6, 1.0, fract(k));
  vec3 a = vec3(1.0, 0.1, 0.8), b = vec3(0.1, 0.9, 1.0);
  vec3 v = vec3(0.6, 0.2, 1.0), o = vec3(1.0, 0.5, 0.1);
  if (k < 1.0) return mix(a, b, t);
  if (k < 2.0) return mix(b, v, t);
  if (k < 3.0) return mix(v, o, t);
  return mix(o, a, t);
}

// Eight wavy bars spinning around a horizontal axis, z-sorted per pixel.
vec3 copperBars(vec3 c, vec2 uv) {
  float px = 1.0 / R.y;
  float yc  = 0.64 + 0.03 * sin(T * 0.5);
  float rad = 0.11 + 0.045 * sin(T * 0.73);
  float best = -2.0;
  vec3 hit = c;
  for (int i = 0; i < 8; i++) {
    float fi = float(i);
    float a = T * 1.5 + fi * 0.785398;
    float depth = cos(a);                       // 1 = nearest, -1 = farthest
    float y = yc + rad * sin(a) + 0.018 * sin(uv.x * 5.0 + T * 2.7 + fi * 0.9);
    y = (floor(y / px) + 0.5) * px;              // snap to scanlines: clean stair-steps
    float th = 0.012 + 0.008 * depth;           // nearer bars are thicker
    float d = abs(uv.y - y) / th;
    if (d < 1.0 && depth > best) {
      best = depth;
      float lum = 0.5 + 0.5 * depth;
      vec3 bc = barColor(fi / 8.0 + T * 0.07);
      vec3 col = bc * (1.0 - d * d) * 1.25 * lum
               + vec3(1.0) * pow(1.0 - d, 10.0) * 0.6 * lum;  // hot core
      col += 0.4 * lum * (1.0 - d) * pow(max(0.0, sin(uv.x * 3.0 - T * 2.0 + fi)), 16.0);
      hit = col;
    }
  }
  return hit;
}

vec3 scene(vec2 uv) {
  vec3 c = sky(uv);

  c = copperBars(c, uv);

  // far clouds
  c = cloudLayer(c, uv, 0.02, 0.74, 0.09, 1.7, vec3(0.15, 0.03, 0.3), vec3(0.45, 0.15, 0.65));

  // mountains
  float mx = uv.x + T * 0.035;
  float mh = 0.31 + 0.055 * sin(mx * 2.1) + 0.035 * sin(mx * 5.3 + 1.0) + 0.012 * sin(mx * 13.0);
  if (uv.y < mh) {
    c = mix(vec3(0.25, 0.02, 0.3), vec3(0.06, 0.0, 0.14), smoothstep(HZ, mh, uv.y));
    if (fract((uv.y - HZ) * 60.0) < 0.2) c += vec3(0.25, 0.0, 0.25) * (1.0 - smoothstep(HZ, mh, uv.y));
    if (mh - uv.y < 0.007) c = vec3(0.2, 1.0, 1.0);
  }

  // mid and near clouds
  c = cloudLayer(c, uv, 0.07, 0.43, 0.135, 5.3, vec3(0.35, 0.05, 0.5), vec3(0.95, 0.35, 0.8));
  c = cloudLayer(c, uv, 0.16, 0.29, 0.155, 9.1, vec3(0.45, 0.1, 0.6), vec3(1.0, 0.65, 0.9));

  // scrolling neon grid floor
  if (uv.y < HZ) {
    float px = 1.0 / R.y;
    float z = 0.12 / (HZ - uv.y);
    float xw = (uv.x - cx) * z * 5.0;
    float zw = z * 3.0 + T * 1.2;
    float wx = min(0.5, px * z * 5.0 * 1.3);           // ~1px wide lines at any depth
    float wz = min(0.5, px * z * z / 0.12 * 3.0 * 1.1);
    float lx = abs(fract(xw) - 0.5) > 0.5 - wx ? 1.0 : 0.0;
    float lz = abs(fract(zw) - 0.5) > 0.5 - wz ? 1.0 : 0.0;
    vec3 fc = mix(vec3(0.05, 0.0, 0.12), vec3(1.0, 0.15, 0.8), max(lx, lz));
    fc += vec3(0.25, 0.0, 0.3) * smoothstep(2.0, 12.0, z);  // glow towards horizon
    c = mix(fc, vec3(1.0, 0.25, 0.65), smoothstep(6.0, 25.0, z));
    if (HZ - uv.y < 0.005) c = vec3(1.0, 0.75, 0.95);
  }
  return c;
}

// ---------------------------------------------------------------- the pint
float gw(float y) {                     // outer half-width of the glass
  float k = clamp((y - G0) / (G1 - G0), 0.0, 1.0);
  float t = (k - 0.85) * 12.0;
  return mix(0.105, 0.14, k) + 0.012 * exp(-t * t);   // nonic bulge
}

vec3 foamCol(float dx, float y, float W, float L) {
  float n  = noise(vec2(dx, y) * 150.0 + vec2(0.0, T * 0.3));
  float n2 = noise(vec2(dx, y) * 60.0 + T * 0.15);
  vec3 c = mix(vec3(0.92, 0.84, 0.66), vec3(1.0, 0.98, 0.93), n2);
  if (n > 0.78) c *= 0.8;                            // little popping holes
  c *= 1.0 - 0.3 * pow(min(abs(dx) / W, 1.0), 3.0);
  c = mix(c, vec3(0.95, 0.75, 0.4), smoothstep(L + 0.02, L, y));
  return c;
}

vec3 beerCol(float dx, float y, float Wi, float L, float bt) {
  float e = abs(dx) / Wi;
  float h = clamp((y - bt) / (L - bt), 0.0, 1.0);
  vec3 c = mix(vec3(0.42, 0.15, 0.02), vec3(0.98, 0.62, 0.1), 0.25 + 0.55 * e * e + 0.3 * h);
  // faint upside-down refraction of the world behind
  c += 0.18 * scene(vec2(cx - dx * 0.6, y * 0.9 + 0.05)) * vec3(1.0, 0.75, 0.3);
  c = mix(c, vec3(1.0, 0.88, 0.45), 0.6 * smoothstep(L - 0.025, L, y));

  // rising bubbles
  for (int i = 0; i < 18; i++) {
    float fi = float(i);
    float sp = 0.05 + 0.07 * hash(vec2(fi, 7.1));
    float spacing = 0.045 + 0.05 * hash(vec2(fi, 3.7));
    float yy = (y - bt - T * sp) / spacing;
    float cell = floor(yy);
    if (hash(vec2(cell, fi + 9.0)) < 0.25) continue;
    float ly = (fract(yy) - 0.5) * spacing;
    float bx = (hash(vec2(fi, 1.3)) * 2.0 - 1.0) * 0.82 * Wi
             + 0.005 * sin(T * 4.0 + cell * 1.7 + fi * 3.0);
    float r = (0.006 + 0.005 * hash(vec2(cell, fi))) * (0.7 + 0.6 * h);
    vec2 d = vec2(dx - bx, ly);
    float dl = length(d);
    if (dl < r) {
      vec3 bc = dl > r * 0.55 ? vec3(1.0, 0.95, 0.7) : c * 1.25;
      if (d.x < -r * 0.2 && d.y > r * 0.2) bc = vec3(1.0);
      c = bc;
    }
  }
  return c;
}

// ---------------------------------------------------------------- skulls
float sdBox(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + r;
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

// Skull silhouette in local units (about 0.15 wide); j = how far the jaw hangs open.
float skullSDF(vec2 p, float j) {
  vec2 q = vec2(abs(p.x), p.y);
  float head  = length(p - vec2(0.0, 0.03)) - 0.07;
  float face  = sdBox(p - vec2(0.0, -0.03), vec2(0.05, 0.036), 0.016);
  float cheek = length(q - vec2(0.046, -0.022)) - 0.02;
  float upper = min(min(head, face), cheek);
  upper = min(upper, sdBox(p - vec2(0.0, -0.072), vec2(0.034, 0.008), 0.002));  // upper teeth
  vec2 pj = p + vec2(0.0, j);
  float lower = min(sdBox(pj - vec2(0.0, -0.086), vec2(0.032, 0.007), 0.002),   // lower teeth
                    sdBox(pj - vec2(0.0, -0.101), vec2(0.042, 0.012), 0.01));   // mandible
  return min(upper, lower);
}

vec3 skull(vec3 bg, vec2 p, float k, float pxl) {
  float j = 0.003 + 0.024 * k;
  float d = skullSDF(p, j);
  vec2 q = vec2(abs(p.x), p.y);

  // neon aura that flares on the kick
  if (d > 0.0) {
    float aura = 0.02 + 0.03 * k;
    if (d < aura) bg = mix(bg, vec3(1.0, 0.1, 0.6), (1.0 - d / aura) * (0.25 + 0.6 * k));
  }
  // open mouth: dark gap between the teeth rows
  bool mouth = abs(p.x) < 0.034 && p.y < -0.079 && p.y > -0.079 - j;
  if (d > pxl * 1.2 && !mouth) return bg;
  if (d > 0.0 && !mouth) return vec3(0.05, 0.0, 0.1);          // outline
  if (mouth) return vec3(0.06, 0.0, 0.08);

  // bevelled bone: lit from the top left, purple shadow bottom right
  vec3 c = vec3(0.86, 0.8, 0.92);
  if (skullSDF(p + vec2(-1.0, 1.0) * pxl * 1.5, j) > 0.0) c = vec3(0.75, 1.0, 1.0);
  else if (skullSDF(p + vec2(1.0, -1.0) * pxl * 1.5, j) > 0.0) c = vec3(0.5, 0.25, 0.65);
  c *= 0.9 + 0.1 * smoothstep(-0.1, 0.1, p.y);

  // eye sockets with glowing pupils
  float e = length((q - vec2(0.028, -0.006)) * vec2(1.0, 1.15)) - 0.02;
  if (e < pxl) c = vec3(0.05, 0.0, 0.1);
  if (e < 0.0) {
    c = vec3(0.1, 0.0, 0.15);
    float g = length(q - vec2(0.028, -0.007));
    float pr = 0.005 + 0.007 * k;
    if (g < pr * 1.8) c = vec3(0.6, 0.0, 0.25) * (0.5 + k);
    if (g < pr) c = mix(vec3(1.0, 0.15, 0.35), vec3(1.0, 0.8, 0.9), k);
  }
  // nasal cavity: narrow at the top, wider at the bottom
  if (p.y > -0.052 && p.y < -0.028 && q.x < (-0.028 - p.y) * 0.55 + 0.003) c = vec3(0.08, 0.0, 0.12);
  // gaps between the teeth
  bool upperTeeth = p.y < -0.064 && p.y > -0.08;
  bool lowerTeeth = p.y + j < -0.079 && p.y + j > -0.093;
  if ((upperTeeth || lowerTeeth) && q.x < 0.034 && fract(p.x / 0.0115 + 0.5) < 0.2) c = vec3(0.2, 0.05, 0.3);
  return c;
}

// Two skulls flanking the pint, swaying and chomping on the kick.
vec3 skulls(vec3 col, vec2 uv) {
  for (int i = 0; i < 2; i++) {
    float s = float(i) * 2.0 - 1.0;
    vec2 c = vec2(cx + s * min(0.6, cx * 0.72), 0.56 + 0.03 * sin(T * 1.3 + s));
    float sc = 1.4 * (1.0 + 0.14 * K);                            // punch on the kick
    float a = 0.12 * sin(T * 0.9 + s * 1.7) - s * 0.08 * K;       // tilt
    vec2 d = uv - c;
    vec2 p = vec2(cos(a) * d.x + sin(a) * d.y, -sin(a) * d.x + cos(a) * d.y) / sc;
    if (abs(p.x) < 0.14 && abs(p.y) < 0.17) col = skull(col, p, K, 1.0 / (R.y * sc));
  }
  return col;
}

// ---------------------------------------------------------------- scroller
float textAt(vec2 f) {
  // travelling wave whose height swells and shrinks, plus a bounce of the whole line
  float amp  = 7.0 + 4.0 * sin(T * 0.9);
  float yoff = amp * sin(f.x * 0.035 - T * 4.0)
             + 3.0 * sin(f.x * 0.011 + T * 1.3)
             + 4.0 * sin(T * 2.1);
  float ty = f.y - (R.y * 0.89 + yoff) + TS.y * 0.5;
  if (ty < 0.0 || ty >= TS.y) return 0.0;
  float tx = mod(f.x + T * 70.0, TS.x);
  float on = step(0.5, texture2D(TX, (vec2(floor(tx), floor(ty)) + 0.5) / TS).a);
  return on * (1.0 + floor(ty) / TS.y);
}

// ---------------------------------------------------------------- main
void main() {
  vec2 f = gl_FragCoord.xy - 0.5;
  vec2 uv = gl_FragCoord.xy / R.y;
  cx = 0.5 * R.x / R.y;
  float px = 1.0 / R.y;

  vec3 col = scene(uv);
  col = skulls(col, uv);

  float dx = uv.x - cx, adx = abs(dx), y = uv.y;

  // shadow on the floor
  vec2 sd = vec2((dx - 0.04) / 0.2, (y - G0 + 0.004) / 0.025);
  if (dot(sd, sd) < 1.0 && y < HZ) col *= 0.5;

  float W = gw(y), Wi = W - 0.009, W1 = gw(G1) + 0.006;
  float bt = G0 + 0.035;
  float L = 0.69 + 0.007 * sin(dx * 30.0 + T * 2.1) + 0.004 * sin(dx * 70.0 - T * 3.3);
  float q = dx / W1;
  float dome = G1 + 0.03 * sqrt(max(0.0, 1.0 - q * q))
             + 0.012 * abs(sin(dx * 38.0 + 1.3 + 0.3 * sin(T * 0.7)));

  bool inGlass = adx < W && y > G0 && y < G1;
  bool inDome  = y >= G1 && adx < W1 && y < dome;
  bool nearAny = (adx < W + px * 1.5 && y > G0 - px * 1.5 && y < G1)
              || (y >= G1 - px && adx < W1 + px * 1.5 && y < dome + px * 1.5);

  if (inGlass) {
    vec3 g;
    if (y < bt) {
      // thick glass base: refracted, amber-tinted world
      vec3 b = scene(vec2(cx + dx * 0.5, y + 0.03));
      g = mix(b, vec3(1.0, 0.6, 0.35), 0.45) + 0.1;
    } else {
      float ddx = clamp(dx, -Wi + px, Wi - px);
      g = y < L ? beerCol(ddx, y, Wi, L, bt) : foamCol(ddx, y, Wi, L);
      if (adx > Wi) g = mix(g, vec3(0.55, 0.95, 1.0), 0.35);   // glass wall
    }
    float e = dx / W;
    if (e > -0.78 && e < -0.64 && y > G0 + 0.04 && y < G1 - 0.02) g = mix(g, vec3(0.75, 1.0, 1.0), 0.55);
    if (e >  0.66 && e <  0.72 && y > G0 + 0.10 && y < G1 - 0.06) g = mix(g, vec3(1.0, 0.4, 0.9), 0.45);
    if (y > G1 - 0.007) g = mix(g, vec3(0.6, 1.0, 1.0), 0.6);   // rim
    col = g;
  }
  if (inDome) col = foamCol(dx, y, W1, L);
  if (nearAny && !inGlass && !inDome) col = vec3(0.2, 0.95, 1.0);

  // sine scroller with drop shadow
  if (textAt(f + vec2(-2.0, 2.0)) > 0.0) col = mix(col, vec3(0.15, 0.0, 0.25), 0.8);
  float tv = textAt(f);
  if (tv > 0.0) {
    float k = (tv - 1.0 - 0.2) / 0.6;               // 0 = glyph bottom, 1 = top
    col = k > 0.5 ? mix(vec3(0.15, 0.3, 1.0), vec3(0.85, 1.0, 1.0), (k - 0.5) * 2.0)
                  : mix(vec3(1.0, 0.1, 0.6), vec3(1.0, 0.85, 0.3), k * 2.0);
    if (abs(k - 0.5) < 0.06) col = vec3(1.0);       // chrome horizon line
  }

  // limited palette with ordered dithering
  col = clamp(floor(col * 6.0 + bayer4(f)) / 6.0, 0.0, 1.0);
  gl_FragColor = vec4(col, 1.0);
}
