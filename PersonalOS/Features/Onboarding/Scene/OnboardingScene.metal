#include <metal_stdlib>
using namespace metal;

// The onboarding's scene: a handful of rounded solids, drawn by following a ray for every pixel.
// Every solid is first tested against its box, so that most pixels cost next to nothing.
// SceneDirector says where everything is; nothing here knows about time or steps.

constant int N = 10;
constant float CAM = 11.0;

struct Hit { float t; float cov; int id; float3 lp; };

// Like smoothstep, but defined in both directions.
static float ramp(float a, float b, float x) {
  float t = clamp((x - a) / (b - a), 0.0, 1.0);
  return t * t * (3.0 - 2.0 * t);
}
static float2 ramp(float a, float b, float2 x) { return float2(ramp(a, b, x.x), ramp(a, b, x.y)); }

struct Solids {
  constant float4 *parts;
  float2 light;
  float3 glow;

  // The eight vectors of a solid, as SceneDirector.uniforms writes them.
  float4 O(int i, int k) const { return parts[i * 8 + k]; }

  float slab(float3 p, float3 h, float rc, float rb) const {
    float2 q = abs(p.xy) - h.xy + rc;
    float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - rc;
    float2 w = float2(d, abs(p.z) - h.z) + rb;
    return min(max(w.x, w.y), 0.0) + length(max(w, 0.0)) - rb;
  }
  float bow(float3 p, float3 h, float ap) const {
    float x = abs(p.x);
    float2 sc = float2(sin(ap), cos(ap));
    float k = sc.y * x > sc.x * p.y ? dot(float2(x, p.y), sc) : length(p.xy);
    float a = sqrt(max(dot(p, p) + h.x * h.x - 2.0 * h.x * k, 0.0)) - h.z;
    float3 q = float3(x - h.x, p.y + clamp(-p.y, 0.0, h.y), p.z);
    return h.y > 0.001 ? min(a, length(q) - h.z) : a;
  }
  float shape(int i, float3 p) const {
    float3 h = float3(O(i,1).w, O(i,2).w, O(i,3).w);
    return O(i,4).z > 0.5 && O(i,4).z < 1.5 ? bow(p, h, O(i,4).x) : slab(p, h, O(i,4).x, O(i,4).y);
  }
  float3 extent(int i) const {
    float3 h = float3(O(i,1).w, O(i,2).w, O(i,3).w);
    return O(i,4).z > 0.5 && O(i,4).z < 1.5 ? float3(h.x + h.z, h.x + h.z + h.y, h.z) : h;
  }
  float3 toLocal(int i, float3 v) const { return float3(dot(O(i,1).xyz, v), dot(O(i,2).xyz, v), dot(O(i,3).xyz, v)); }
  float3 toWorld(int i, float3 v) const { return O(i,1).xyz * v.x + O(i,2).xyz * v.y + O(i,3).xyz * v.z; }

  // Distance to everything but `skip`, for shadows and contact.
  float others(float3 p, int skip) const {
    float d = 9.0;
    for (int i = 0; i < N; i++) {
      if (i == skip || O(i,4).w < 0.5) continue;
      float s = O(i,0).w;
      float3 q = toLocal(i, p - O(i,0).xyz) / s;
      float3 b = max(abs(q) - extent(i), 0.0);
      if (dot(b, b) * s * s < d * d) d = min(d, shape(i, q) * s);
    }
    return d;
  }
  float box(float2 p, float2 h, float r) const { float2 q = abs(p) - h + r; return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r; }
  float seg(float2 p, float2 a, float2 b) const { float2 q = p - a, e = b - a; return length(q - e * clamp(dot(q, e) / dot(e, e), 0.0, 1.0)); }

  // Focus, pause and sport in a square of 2 x 2.
  float icon(int k, float2 p) const {
    const float w = 0.105;
    if (k == 0) { float l = length(p); return min(abs(l - 0.82) - w, abs(l - 0.36) - w); }
    if (k == 1) {
      float2 q = p + float2(0.16, 0.06);
      float cup = max(box(q - float2(0.0, 0.0), float2(0.60, 0.62), 0.38), -10.0);
      cup = min(cup, box(q - float2(0.0, 0.32), float2(0.60, 0.30), 0.10));
      float ear = abs(length(q - float2(0.62, 0.12)) - 0.30);
      ear = max(ear, 0.55 - q.x);
      return min(abs(cup + w) - w, ear - w);
    }
    float2 q = abs(p);
    float d = seg(q, float2(0.0), float2(0.40, 0.0));
    d = min(d, seg(q, float2(0.52, 0.0), float2(0.52, 0.62)));
    return min(d, seg(q, float2(0.88, 0.0), float2(0.88, 0.32))) - w;
  }
  // A studio: one large soft light above, a narrow one from the side, violet darkness.
  float3 studio(float3 d) const {
    float3 c = mix(float3(0.030, 0.022, 0.085), float3(0.17, 0.13, 0.42), ramp(-0.7, 1.0, d.y));
    float3 k = normalize(float3(-0.42 + light.x, 0.80 + light.y, 0.52));
    float3 r = normalize(cross(float3(0.0, 1.0, 0.0), k)), u = cross(k, r);
    float f = max(dot(d, k), 0.0);
    float2 q = float2(dot(d, r), dot(d, u)) / max(f, 0.05);
    c += float3(1.0, 0.97, 1.0) * 1.9 * ramp(0.28, -0.20, box(q, float2(0.85, 0.34), 0.2)) * step(0.05, f);
    c += float3(0.50, 0.42, 1.0) * 1.1 * ramp(0.24, 0.0, abs(d.x - 0.80)) * ramp(-0.8, 0.3, d.y) * ramp(-0.9, 0.0, d.z);
    return c;
  }
  // Keeps the colour when it gets bright.
  float3 film(float3 c) const { return clamp(c * (1.0 + c * 0.10) / (1.0 + c * 0.24), 0.0, 1.0); }
  float3 shade(int i, float3 lp, float3 wp, float3 rd, float px) const {
    float4 B = O(i,4), C = O(i,5), D = O(i,6), E = O(i,7);
    float3 h = float3(O(i,1).w, O(i,2).w, O(i,3).w);
    const float e = 0.004;
    const float2 s = float2(1.0, -1.0);
    float3 ln = normalize(s.xyy * shape(i, lp + s.xyy * e) + s.yyx * shape(i, lp + s.yyx * e)
                      + s.yxy * shape(i, lp + s.yxy * e) + s.xxx * shape(i, lp + s.xxx * e));
    float3 n = toWorld(i, ln);
    float3 key = normalize(float3(-0.40 + light.x, 0.66 + light.y, 0.86));
    bool bowed = B.z > 0.5 && B.z < 1.5, isScreen = B.z > 1.5 && B.z < 2.5;
    float up = bowed ? clamp(0.5 + 0.5 * n.y, 0.0, 1.0) : clamp(0.5 + 0.5 * lp.y / h.y, 0.0, 1.0);
    float3 base = mix(D.rgb, C.rgb, up);
    float gloss = 0.5, shine = 0.0;
    float3 add = float3(0.0);
    float face = ramp(0.90, 0.985, ln.z);
    if (isScreen && ln.z > 0.5) {
      float edge = -box(lp.xy, h.xy, B.x);
      float glass = ramp(0.030, 0.030 + 1.6 * px, edge);
      float3 screen = mix(float3(0.024, 0.019, 0.062), float3(0.085, 0.064, 0.215), up);
      if (E.x > 0.5) {
        float isle = box(lp.xy - float2(0.0, h.y - 0.125), float2(0.13, 0.036), 0.036);
        screen = mix(float3(0.0), screen, ramp(-px, px, isle));
      }
      base = mix(base, screen, glass);
      gloss = mix(gloss, 0.10, glass);
    }
    if (B.z < 0.5) {
      float m = C.w, u = h.y;
      // The label: symbol, line and mark. For the lock the line turns into the mark of a dial.
      float a = E.y * face;
      if (a > 0.003) {
        float d = icon(int(E.x + 0.5), (lp.xy - float2(-h.x + 1.18 * u, 0.0)) / (0.40 * u)) * 0.40 * u;
        add += float3(1.0) * a * ramp(px, -px, d);
        base *= 1.0 - 0.20 * a * ramp(0.10 * u, 0.0, abs(d + 0.0)) ;
        float g = box(lp.xy - float2(h.x - 0.72 * u, 0.0), float2(0.26, 0.115) * u, 0.115 * u);
        add += float3(0.42) * a * ramp(px, -px, g);
      }
      float left = -h.x + 1.98 * u, len = max((h.x - 0.72 * u - left) * E.z * 0.5, 0.02);
      float2 c = mix(float2(left + len, 0.0), float2(0.0), m);
      float2 r = mix(float2(len, 0.135 * u), float2(0.042, 0.52 * u), m);
      float l = box(lp.xy - c, r, min(r.x, r.y));
      float on = mix(0.92, mix(0.16, 1.0, D.w), m) * E.w;
      add += mix(float3(1.0), float3(1.0, 0.97, 1.0), m) * on * face * ramp(px, -px, l);
      shine = m * D.w * face * exp(-max(l, 0.0) * 16.0) * 0.32;
    }
    if (B.z > 2.5) {
      // Seal: the tick is drawn from left to right.
      float2 q = lp.xy / h.x;
      float2 p0 = float2(-0.40, 0.02), p1 = float2(-0.10, -0.28), p2 = float2(0.42, 0.30);
      float k = E.z;
      float d = seg(q, p0, mix(p0 + 0.001, p1, clamp(k * 2.6, 0.0, 1.0)));
      if (k > 0.385) d = min(d, seg(q, p1, mix(p1 + 0.001, p2, clamp((k - 0.385) * 1.626, 0.0, 1.0))));
      float a = step(0.01, k) * face * ramp(px, -px, (d - 0.095) * h.x);
      base = mix(base, float3(0.020, 0.105, 0.085), a);
      gloss *= 1.0 - 0.8 * a;
    }
    // Contact and shadow.
    float ao = clamp(0.35 + 0.65 * others(wp + n * 0.10, i) / 0.10, 0.0, 1.0);
    ao *= clamp(0.55 + 0.45 * others(wp + n * 0.34, i) / 0.34, 0.0, 1.0);
    float sh = 1.0, st = 0.07;
    for (int j = 0; j < 5; j++) { float o = others(wp + n * 0.02 + key * st, i); sh = min(sh, 0.5 + 2.6 * o / st); st += clamp(o, 0.09, 0.42); }
    sh = clamp(sh, 0.0, 1.0);
    float dif = clamp(dot(n, key) * 0.60 + 0.40, 0.0, 1.0);
    float3 col = base * (0.33 + 0.08 * n.y + 1.08 * dif * mix(0.42, 1.0, sh)) * mix(0.35, 1.0, ao);
    // Light that travels through the edges.
    float rim = pow(1.0 - clamp(dot(n, -rd), 0.0, 1.0), 3.0);
    col += base * rim * 0.55 * ao;
    float fr = 0.045 + 0.80 * pow(1.0 - clamp(dot(n, -rd), 0.0, 1.0), 4.0);
    col += studio(reflect(rd, n)) * fr * mix(0.4, 1.0, gloss * 2.0) * mix(0.35, 1.0, ao) * mix(0.5, 1.0, sh);
    col = film(col + C.rgb * shine);
    col = mix(col, float3(1.0), clamp(add, 0.0, 1.0) * mix(0.80, 1.0, ao));
    return col;
  }

  // pt: point on the plane through the middle of the scene, in units. screen: 0...1 across the window.
  float3 render(float2 pt, float2 screen, float unit, float seed) const {
    float3 bg = float3(0.0235, 0.0220, 0.0390);
    float2 g = pt * float2(0.80, 1.0);
    bg += mix(float3(0.115, 0.088, 0.40), float3(0.05, 0.30, 0.24), glow.y) * glow.x * exp(-dot(g, g) * 0.42) * 0.62;
    float3 ro = float3(0.0, 0.0, CAM), rd = normalize(float3(pt, 0.0) - ro);
    Hit a = {99.0, 0.0, -1, float3(0.0)}, b = a;
    for (int i = 0; i < N; i++) {
      float vis = O(i,4).w;
      if (vis < 0.004) continue;
      float s = O(i,0).w;
      float3 o = toLocal(i, ro - O(i,0).xyz) / s, d = toLocal(i, rd);
      float3 inv = 1.0 / (d + float3(1e-6)), e = extent(i) + 0.03;
      float3 t0 = (-e - o) * inv, t1 = (e - o) * inv, lo = min(t0, t1), hi = max(t0, t1);
      float tn = max(max(lo.x, lo.y), lo.z), tf = min(min(hi.x, hi.y), hi.z);
      if (tn > tf || tf < 0.0) continue;
      float t = tn, best = 9.0, bt = tn;
      float px = unit / s * (t * s / CAM);
      for (int k = 0; k < 40; k++) {
        float dd = shape(i, o + d * t);
        if (dd < best) { best = dd; bt = t; }
        if (dd < 0.0006 || t > tf) break;
        t += dd * 0.94;
      }
      // Everything the ray has reached counts in full, however close it came. Otherwise the
      // number of steps it took would show as lines.
      float cov = ramp(1.25 * px, 0.0, max(best - 0.0006, 0.0)) * vis;
      if (cov < 0.004) continue;
      Hit x = {bt * s, cov, i, o + d * bt};
      if (x.t < a.t) { b = a; a = x; } else if (x.t < b.t) b = x;
    }
    float3 col = bg;
    if (b.id >= 0 && a.cov < 0.995) {
      float3 c = shade(b.id, b.lp, ro + rd * b.t, rd, unit * b.t / CAM / O(b.id,0).w);
      col = mix(col, c, b.cov);
    }
    if (a.id >= 0) {
      float3 c = shade(a.id, a.lp, ro + rd * a.t, rd, unit * a.t / CAM / O(a.id,0).w);
      col = mix(col, c, a.cov);
    }
    float grain = fract(sin(dot(screen, float2(12.9898, 78.233)) + seed) * 43758.5453) - 0.5;
    return mix(float3(0.0235, 0.0220, 0.0390), col, glow.z) + grain / 255.0;
  }
};

struct Corner { float4 position [[position]]; };

vertex Corner onboardingVertex(uint id [[vertex_id]]) {
  return { float4(id == 1 ? 3.0 : -1.0, id == 2 ? 3.0 : -1.0, 0.0, 1.0) };
}

// u[0]: size and centre in pixels. u[1]: pixels per unit, light. u[2]: glow, mint, visibility.
fragment float4 onboardingFragment(Corner in [[stage_in]], constant float4 *u [[buffer(0)]]) {
  Solids s;
  s.parts = u + 3;
  s.light = u[1].yz;
  s.glow = u[2].xyz;
  float2 p = (in.position.xy - u[0].zw) * float2(1.0, -1.0) / u[1].x;
  return float4(s.render(p, in.position.xy / u[0].xy, 1.0 / u[1].x, 1.0), 1.0);
}
