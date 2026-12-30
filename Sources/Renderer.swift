import AppKit
import Metal
import QuartzCore

private let shaderSource = """
#include <metal_stdlib>
using namespace metal;
struct Prim { float4 a, b, sh, up, info; };
struct U { float4 view, headC, headF, headL, headU, fur, fur2, eye, pupil, outline, line, inner, acc, p1, p2, p3; };
struct V { float4 pos [[position]]; };
vertex V vs(uint i [[vertex_id]]) { float2 p = float2((i << 1) & 2, i & 2); V o; o.pos = float4(p * 2 - 1, 0, 1); return o; }

static float cross2(float2 a, float2 b) { return a.x * b.y - a.y * b.x; }
// Exact distance to a capsule whose ends have different radii.
static float cone(float2 p, float2 a, float2 b, float ra, float rb) {
    float2 ba = b - a; float l2 = dot(ba, ba), dr = ra - rb;
    if (l2 <= dr * dr + 1e-4) return min(length(p - a) - ra, length(p - b) - rb);
    float l = sqrt(l2); float2 d = ba / l, q = p - a; float2 w = float2(abs(cross2(d, q)), dot(d, q));
    float s = dr / l, c = sqrt(1 - s * s), k = dot(w, float2(-s, c));
    if (k < 0) return length(w) - ra;
    if (k > c * l) return length(w - float2(0, l)) - rb;
    return dot(w, float2(c, s)) - ra;
}
static float smin(float a, float b, float k) { if (k < .01) return min(a, b); float h = max(k - abs(a - b), 0.0) / k; return min(a, b) - h * h * k * .25; }
static float cover(float d, float aa) { return 1.0 - smoothstep(-aa * 0.65, aa * 0.65, d); }
static float hash(float2 p) { return fract(sin(dot(p, float2(41.3, 289.1))) * 43758.5); }

// Smooth convex leaf-ear SDF: envelope of circles with sinusoidal belly bulge, with fast bounding rejection.
static float leafR(float t, float ra, float rb, float bulge) {
    return mix(ra, rb, t) + bulge * sin(3.14159265 * t) * (1.0 + 0.28 * (1.0 - t));
}
static float leafCone(float2 p, float2 a, float2 b, float ra, float rb, float bulge, thread float &outT, thread float &outR) {
    float2 ba = b - a;
    float dBound = cone(p, a, b, ra + bulge * 1.15, rb + bulge * 1.15);
    if (dBound > 12.0) {
        outT = clamp(dot(p - a, ba) / max(dot(ba, ba), 1e-3), 0.0, 1.0);
        outR = leafR(outT, ra, rb, bulge);
        return dBound;
    }
    float bestT = 0.0, bestD = 1e6;
    for (int k = 0; k <= 6; k++) {
        float t = float(k) / 6.0;
        float d = length(p - (a + ba * t)) - leafR(t, ra, rb, bulge);
        if (d < bestD) { bestD = d; bestT = t; }
    }
    float lo = max(0.0, bestT - 0.17), hi = min(1.0, bestT + 0.17);
    const float invPhi = 0.61803399, invPhi2 = 0.38196601;
    float c = lo + invPhi2 * (hi - lo), d1 = lo + invPhi * (hi - lo);
    float fc = length(p - (a + ba * c)) - leafR(c, ra, rb, bulge);
    float fd = length(p - (a + ba * d1)) - leafR(d1, ra, rb, bulge);
    for (int it = 0; it < 7; it++) {
        if (fc < fd) {
            hi = d1; d1 = c; fd = fc;
            c = lo + invPhi2 * (hi - lo);
            fc = length(p - (a + ba * c)) - leafR(c, ra, rb, bulge);
        } else {
            lo = c; c = d1; fc = fd;
            d1 = lo + invPhi * (hi - lo);
            fd = length(p - (a + ba * d1)) - leafR(d1, ra, rb, bulge);
        }
    }
    float refT = fc < fd ? c : d1;
    float refD = min(fc, fd);
    if (refD < bestD) { bestD = refD; bestT = refT; }
    outT = bestT;
    outR = leafR(bestT, ra, rb, bulge);
    return bestD;
}

static float4 shade(float2 at, constant U &u, constant Prim *pr) {
    float s = max(u.view.x, 1e-3), aa = 1.45 / s;
    float2 p = float2(at.x, u.view.y - at.y) / s;
    int n = int(u.view.z);
    float D = 1e3, best = -1e4, nearest = 1e3, S = 1e3, dh = 1e3, headZ = -1e4, dl = 1e3, legZ = -1e4;
    float dEar = 1e3, dEar2 = 1e3, earZ1 = -1e4, earZ2 = -1e4, dCollar = 1e3, contact = 1e3; int win = 0, near = 0; float wt = 0, nt = 0; float3 nrm = float3(0, 0, 1);
    float3 nSum = float3(0); float wSum = 0;
    int sp0 = int(u.p3.z + 0.5);
    bool isLP = sp0 == 8 || sp0 == 9;
    for (int i = 0; i < n; i++) {
        constant Prim &q = pr[i];
        int part = int(q.info.x);
        bool isBell = part == 0 && q.info.w > 1.5;
        float2 ba = q.b.xy - q.a.xy;
        float t, r, d;
        if (part == 8 && u.p3.z == 0) {
            float bulge = q.a.w * 0.215;
            d = leafCone(p, q.a.xy, q.b.xy, q.a.w, q.b.w, bulge, t, r);
        } else {
            d = cone(p, q.a.xy, q.b.xy, q.a.w, q.b.w);
            t = clamp(dot(p - q.a.xy, ba) / max(dot(ba, ba), 1e-3), 0.0, 1.0);
            r = mix(q.a.w, q.b.w, t);
        }
        if (isLP && part == 10) {
            dCollar = min(dCollar, d);
            continue;
        }
        D = smin(D, d, q.up.w);
        float z = mix(q.a.z, q.b.z, t);
        if (d < nearest && (!isBell || nearest > 0)) { nearest = d; near = i; nt = t; }
        if (d < 16.0 && (part <= 9 || part >= 12)) {
            float2 off = p - mix(q.a.xy, q.b.xy, t);
            float h = sqrt(max(r * r - dot(off, off), 0.0));
            if (d < 0) {
                float zBias = isBell ? -22.0 : (part == 13 ? -2.0 : (isLP && part == 8 ? 2.5 : (isLP && part == 7 ? 1.0 : 0.0)));
                float zz = z + h + zBias;
                if (zz > best) { best = zz; win = i; wt = t; nrm = float3(off, h) / max(r, 1e-3); }
            }
            if (part != 13 && !isLP) {
                float3 ni = normalize(float3(off, h + 0.001));
                float wn = exp(-max(d, -r * 0.5) * 0.22 + clamp(z * 0.03, -2.0, 2.0));
                nSum += ni * wn; wSum += wn;
            }
        } else if (d < 0) {
            float2 off = p - mix(q.a.xy, q.b.xy, t); float h = sqrt(max(r * r - dot(off, off), 0.0));
            float zz = z + h;
            if (zz > best) { best = zz; win = i; wt = t; nrm = float3(off, h) / max(r, 1e-3); }
        }
        if (part == 2) { dh = smin(dh, d, 10.5); if (d < 4) headZ = max(headZ, z); }
        if ((part == 4 || part == 6) && t < 0.72 && d > 0 && d < dl) { dl = d; legZ = z; }
        if (part == 8) {
            if (q.info.w > 0) { dEar = min(dEar, d); if (d < 5) earZ1 = max(earZ1, z + 2.5); }
            else { dEar2 = min(dEar2, d); if (d < 5) earZ2 = max(earZ2, z + 2.5); }
        }
        // The shadow lies on the ground, so it is as squashed as the ground is.
        float2 gy = float2(1, 2.1);
        float srA = q.a.w * ((part == 8 && u.p3.z == 0) ? 0.92 : 0.85);
        float srB = q.b.w * ((part == 8 && u.p3.z == 0) ? 0.92 : 0.85) + ((part == 8 && u.p3.z == 0) ? q.a.w * 0.10 : 0.0);
        float ds = cone(p * gy, q.sh.xy * gy, q.sh.zw * gy, srA, srB);
        S = smin(S, ds, 6); if (part == 7) contact = min(contact, ds);
    }
    if (best < -9e3) { win = near; wt = nt; }
    constant Prim &w = pr[win];
    int part = int(w.info.x), pat = int(u.p1.x), sp = int(u.p3.z + 0.5);
    float3 sNrm = (part == 13 || wSum <= 1e-4) ? nrm : normalize(nSum / wSum);
    float T = mix(w.info.y, w.info.z, wt), dorsal = dot(nrm, w.up.xyz);
    if (part == 0 && w.info.w > 1.5) {
        // Sitting bell helper inherits longitudinal body coordinates from the main torso (pr[0]) so markings never break.
        constant Prim &b0 = pr[0];
        float2 bba = b0.b.xy - b0.a.xy;
        float bt = clamp(dot(p - b0.a.xy, bba) / max(dot(bba, bba), 1e-3), 0.0, 1.0);
        T = mix(b0.info.y, b0.info.z, bt);
        dorsal = dot(sNrm, b0.up.xyz);
    }
    float3 vF = u.headF.xyz, vL = u.headL.xyz, vU = u.headU.xyz;
    float headR = max(u.headC.w, 1e-3);
    float2 hq = (p - u.headC.xy) / headR; float hh = 1 - dot(hq, hq);
    float3 hv = float3(hq, sqrt(max(hh, 0.0)));
    float f = dot(hv, vF), l = dot(hv, vL), uu = dot(hv, vU);
    bool isHead = part == 2 || part == 12;

    // ===== LINE PUPPY (小白 & 小金毛) DEDICATED COMIC ILLUSTRATION SHADER =====
    if (isLP) {
        if (sp == 8) {
            float2 rel = p - u.headC.xy;
            float ang = atan2(rel.y, rel.x);
            D += 0.56 * sin(ang * 13.0 + 0.6) + 0.26 * sin(p.x * 0.48 + p.y * 0.42);
        }
        float3 col = (part == 11) ? float3(0.985, 0.98, 0.96) : u.fur.rgb;
        float3 ink = u.fur2.rgb;
        float inkW = 3.05;
        if (dCollar < 0.0 && part != 2 && part != 8) {
            col = mix(col, u.acc.rgb, cover(dCollar, aa));
        }
        if (part == 2 && hh > 0 && f > 0.12) {
            float fa = max(aa / headR * 1.15 / max(0.38, abs(f)), 0.012);
            int mode = int(u.p1.z); float open = u.p1.w;
            if (mode == 0 && open < 0.25) mode = 2;
            if (u.p3.w > 0.02) {
                float2 bl = float2((abs(l) - 0.42) / 0.16, (uu + 0.06) / 0.095);
                float blushMask = (1.0 - smoothstep(0.3, 1.0, length(bl))) * 0.65 * u.p3.w * smoothstep(0.15, 0.40, f);
                col = mix(col, u.inner.rgb, clamp(blushMask, 0.0, 0.82));
            }
            float ex = 0.285, ey = 0.065;
            float2 e = float2(abs(l) - ex, uu - ey);
            float eScale = max(0.5, u.p2.w);
            if (abs(l) < 0.88) {
                if (mode == 0 || mode == 4) {
                    float ed = length(float2(e.x / (0.056 * eScale), e.y / (0.062 * eScale * mix(0.25, 1.0, open)))) - 1.0;
                    col = mix(col, ink, cover(ed * 0.06 * eScale, fa));
                } else if (mode == 1) {
                    float2 g = float2(e.x / 0.12, (e.y + 0.03) / 0.12);
                    float2 sc = float2(sin(1.0), cos(1.0)), qa = float2(abs(g.x), g.y);
                    float arc = (sc.y * qa.x > sc.x * qa.y) ? length(qa - sc * 0.80) : abs(length(qa) - 0.80);
                    col = mix(col, ink, cover((arc - 0.25) * 0.12, fa));
                } else if (mode == 2) {
                    float2 g = float2(e.x / 0.12, (-e.y + 0.03) / 0.12);
                    float2 sc = float2(sin(1.0), cos(1.0)), qa = float2(abs(g.x), g.y);
                    float arc = (sc.y * qa.x > sc.x * qa.y) ? length(qa - sc * 0.80) : abs(length(qa) - 0.80);
                    col = mix(col, ink, cover((arc - 0.24) * 0.12, fa));
                } else {
                    float sgn = l >= 0 ? 1.0 : -1.0;
                    float2 g = float2((l - sgn * ex) * sgn, uu - ey);
                    float d1 = abs(g.y - 0.65 * (0.075 - g.x)) / 1.19;
                    float d2 = abs(g.y + 0.65 * (0.075 - g.x)) / 1.19;
                    float seg = max(min(d1, d2) - 0.025, max(-g.x - 0.065, g.x - 0.075));
                    col = mix(col, ink, cover(seg, fa));
                }
            }
            if (u.p2.z > 0.0) {
                float2 np = float2(l / 0.068, (uu + 0.01) / 0.054);
                col = mix(col, ink, cover((length(np) - 1.0) * 0.054, fa));
            }
            if (u.p2.x <= 0.05) {
                float stem = cover(max(abs(l) - 0.026, max(-(uu + 0.145), (uu + 0.015))), fa);
                float2 mL = float2(abs(l) - 0.105, uu + 0.135);
                float wArc = abs(length(mL) - 0.105);
                float wMask = cover(wArc - 0.028, fa) * step(mL.y, 0.02);
                col = mix(col, ink, max(wMask, stem));
            } else {
                float k = u.p2.x; float2 g = float2(l, uu + 0.185);
                float mw = 0.16, mh = 0.21 * k;
                float mth = max(length(g / float2(mw, mh)) - 1.0, (g.y - 0.08 * k) / 0.2) * 0.18;
                col = mix(col, ink, cover(mth - 0.028, fa));
                col = mix(col, float3(0.95, 0.45, 0.50), cover(mth, fa));
                col = mix(col, float3(1.0, 0.68, 0.72), cover(max(mth, (length((g + float2(0, 0.11 * k)) / float2(mw * 0.72, 0.095)) - 1.0) * 0.095), fa));
            }
            if (u.p2.y >= 0) {
                float2 g = float2(l, uu - 0.50); float r = length(g), a = atan2(g.x, g.y) / 6.28318;
                float cell = floor(a * 8 + 0.5), ca = cell / 8 * 6.28318; float2 c = float2(sin(ca), cos(ca)) * 0.155;
                float on = fract(cell / 8 - u.p2.y);
                col = mix(col, ink, cover(length(g - c) - 0.036, fa) * mix(0.15, 1.0, on * on) * step(r, 0.3));
            }
        }
        float inside = cover(D, aa), inkEdge = cover(D - inkW, aa), ow = u.p1.y;
        float whiteRim = cover(D - (inkW + ow), aa);
        float shadow = u.p3.x * (0.80 * (1.0 - smoothstep(-12.0, 9.0, S)) + 0.68 * (1.0 - smoothstep(-5.0, 8.0, contact)));
        float halo = 0.08 * (1.0 - smoothstep(inkW + ow, inkW + ow + 3.2, D));
        float4 c = float4(0, 0, 0, max(shadow, halo));
        c = c * (1 - whiteRim) + float4(u.outline.rgb, 1) * whiteRim;
        c = c * (1 - inkEdge) + float4(ink, 1) * inkEdge;
        c = c * (1 - inside) + float4(col, 1) * inside;
        return c;
    }

    float3 col = u.fur.rgb; float m = 0;
    bool isTiger = sp == 6, isLion = sp == 7, isBigCat = isTiger || isLion;
    if (isBigCat && pat < 6 && (part <= 9 || part >= 12)) {
        float3 cream = mix(float3(1.0, 0.96, 0.90), float3(0.99, 0.99, 1.0), smoothstep(0.75, 0.95, dot(u.fur.rgb, float3(0.3, 0.59, 0.11))));
        if (isTiger) {
            // Creamy belly, chest, chin, cheek tufts, eyebrows, paws
            float cm = 0.0;
            if (part == 0) cm = smoothstep(-0.22, 0.28, -dorsal);
            if (part == 1) cm = smoothstep(-0.20, 0.24, -dorsal);
            if (part == 7) cm = 0.90;
            if (part == 4 || part == 6) cm = smoothstep(0.74, 0.96, T) * 0.85;
            if (part == 12) cm = 0.96;
            if (part == 2 && hh > 0 && f > -0.1) {
                float chin = 1.0 - smoothstep(0.32, 0.50, length(float2(l * 0.85, (uu + 0.48) * 1.15)));
                float cheek = 1.0 - smoothstep(0.28, 0.46, length(float2((abs(l) - 0.56) * 1.05, (uu + 0.30) * 1.35)));
                float brow = (1.0 - smoothstep(0.11, 0.19, length(float2((abs(l) - 0.38) * 1.0, (uu - 0.26) * 1.5)))) * smoothstep(0.15, 0.45, f);
                cm = max(max(chin, cheek), brow * 0.88);
            }
            col = mix(col, cream, clamp(cm, 0.0, 1.0));
            // Bold curved tiger stripes + iconic forehead "王" (Wang) mark
            float st = 0.0;
            if (part == 0 || part == 1) {
                float wv = 0.055 * sin(dorsal * 4.5);
                float b = abs(fract((T + (part == 1 ? 0.12 : 0.0) + wv) * 4.0) - 0.5) * 2.0;
                float dorsW = smoothstep(-0.15, 0.55, dorsal);
                st = smoothstep(0.0, 0.11, b - mix(1.06, 0.56, dorsW)) * dorsW;
            } else if (part == 9) {
                float b = abs(fract(T * 6.2) - 0.5) * 2.0;
                st = max(smoothstep(0.0, 0.14, b - 0.46), smoothstep(0.84, 0.91, T));
            } else if (part >= 3 && part <= 6) {
                float b = abs(fract(T * 3.6 + 0.16) - 0.5) * 2.0;
                st = smoothstep(0.0, 0.15, b - 0.76) * step(0.18, T) * (1.0 - smoothstep(0.72, 0.88, T));
            } else if (part == 2 && hh > 0) {
                if (f > 0.1) {
                    float al = abs(l);
                    float h1 = (1.0 - smoothstep(0.032, 0.055, abs(uu - 0.60))) * (1.0 - smoothstep(0.20, 0.25, al));
                    float h2 = (1.0 - smoothstep(0.030, 0.052, abs(uu - 0.46))) * (1.0 - smoothstep(0.15, 0.20, al));
                    float h3 = (1.0 - smoothstep(0.032, 0.055, abs(uu - 0.32))) * (1.0 - smoothstep(0.22, 0.27, al));
                    float vbar = (1.0 - smoothstep(0.030, 0.052, al)) * smoothstep(0.29, 0.33, uu) * (1.0 - smoothstep(0.58, 0.63, uu));
                    st = max(st, max(max(h1, h2), max(h3, vbar)) * smoothstep(0.15, 0.42, f));
                }
                if (abs(l) > 0.52) {
                    float curve = 0.06 * (abs(l) - 0.55);
                    float c1 = 1.0 - smoothstep(0.032, 0.058, abs(uu - 0.05 + curve));
                    float c2 = 1.0 - smoothstep(0.030, 0.055, abs(uu + 0.16 + curve));
                    float c3 = 1.0 - smoothstep(0.028, 0.052, abs(uu + 0.35 + curve));
                    st = max(st, max(c1, max(c2, c3)) * smoothstep(0.52, 0.68, abs(l)));
                }
            } else if (part == 8) {
                float d = w.info.w > 0 ? dEar : dEar2;
                float backDark = smoothstep(0.25, -0.25, vF.z);
                float rimDark = smoothstep(-3.8, -0.8, d);
                col = mix(col, u.fur2.rgb, max(backDark * 0.85, rimDark * 0.72));
                float spot = (1.0 - smoothstep(-4.6, -2.4, d)) * backDark;
                col = mix(col, cream, spot * 0.9);
                float innerMask = (1.0 - smoothstep(-5.2, -2.0, d)) * smoothstep(0.05, 0.38, vF.z);
                col = mix(col, u.inner.rgb, innerMask * 0.85);
            }
            col = mix(col, u.fur2.rgb, clamp(st, 0.0, 1.0));
        } else {
            // Lion: plush scalloped mane (part 13) + tail tuft (part 14) + golden coat & creamy belly/muzzle
            if (part == 13) {
                float radial = clamp(length(hq) * 0.62, 0.0, 1.0);
                float3 maneDark = u.fur2.rgb * 0.82;
                float3 maneLight = u.fur2.rgb * 1.18 + float3(0.05, 0.025, 0.0);
                col = mix(maneDark, maneLight, radial * 0.75 + clamp(nrm.y * 0.35 + 0.3, 0.0, 1.0) * 0.35);
            } else if (part == 14) {
                col = u.fur2.rgb * mix(0.85, 1.12, clamp(nrm.y * 0.5 + 0.5, 0.0, 1.0));
            } else {
                float cm = 0.0;
                if (part == 0) cm = smoothstep(-0.12, 0.30, -dorsal) * 0.85;
                if (part == 1) cm = smoothstep(-0.12, 0.28, -dorsal) * 0.75;
                if (part == 12) cm = 0.94;
                if (part == 7) cm = 0.68;
                if (part == 4 || part == 6) cm = smoothstep(0.70, 0.96, T) * 0.65;
                if (part == 2 && hh > 0 && f > 0.0) {
                    float chin = 1.0 - smoothstep(0.30, 0.48, length(float2(l * 0.92, (uu + 0.45) * 1.12)));
                    float brow = (1.0 - smoothstep(0.10, 0.18, length(float2((abs(l) - 0.38) * 1.0, (uu - 0.25) * 1.5)))) * smoothstep(0.15, 0.45, f);
                    cm = max(chin * 0.92, brow * 0.75);
                }
                col = mix(col, cream, clamp(cm, 0.0, 1.0));
                if (part == 8) {
                    float d = w.info.w > 0 ? dEar : dEar2;
                    float rimDark = smoothstep(-3.2, -0.5, d) * 0.35;
                    col = mix(col, u.fur2.rgb, rimDark);
                    float innerMask = (1.0 - smoothstep(-4.8, -1.8, d)) * smoothstep(0.05, 0.38, vF.z);
                    col = mix(col, u.inner.rgb, innerMask * 0.82);
                }
            }
        }
    } else if (part <= 9 || part >= 12) {
        if (pat == 1) {
            float wv = .04 * sin(dorsal * 5);
            if (part == 0 || part == 1) { float b = abs(fract((T + (part == 1 ? .1 : 0.0) + wv) * 3.4) - .5) * 2; m = smoothstep(0.0, .12, b - mix(1.02, .60, clamp(dorsal * .75 + .55, 0.0, 1.0))); }
            else if (part == 9) { float b = abs(fract(T * 5.5) - .5) * 2; m = smoothstep(.0, .15, b - .5); }
            else if (part >= 3 && part <= 6) { float b = abs(fract(T * 4 + .2) - .5) * 2; m = smoothstep(.0, .15, b - .72) * step(.2, T); }
            else if (part == 2 && hh > 0) {
                float a = max(0.0, 1 - smoothstep(.35, .95, uu));
                for (int k = -1; k <= 1; k++) { float len = k == 0 ? .30 : .42; m = max(m, (1 - smoothstep(.03, .065, abs(l - k * .2))) * smoothstep(len, len + .08, uu)); }
                if (abs(l) > .72) m = max(m, 1 - smoothstep(.03, .06, min(abs(uu - .02), abs(uu + .24))));
                (void)a;
            }
        } else if (pat == 2) {
            if (part == 0) m = smoothstep(.12, .2, -dorsal - .1);
            if (part == 1) m = smoothstep(.0, .1, -dorsal - .15);
            if (part == 7) m = 1;
            if (part == 4 || part == 6) m = smoothstep(.72, .76, T);
            if (part == 9) m = smoothstep(.74, .76, T);
            if (part == 2 && hh > 0 && f > 0) m = max(smoothstep(.0, .06, .50 - length(float2(l * .95, uu + .52))), smoothstep(0.0, .03, .10 - abs(l) - max(0.0, uu) * .12) * step(uu, .7) * step(-.5, uu) * (u.p3.z == 1 ? 0.0 : 1.0));
            if (part == 12) m = step(dorsal, .25);
        } else if (pat == 3) {
            if (part == 0) m = step(.42, sin(T * 6.5 + 1.2) * .7 + dorsal * .75);
            if (part == 2 && hh > 0) m = step(.0, l * 1.1 + uu * .55 - .28 + .06 * sin(uu * 9));
            if (part == 8) m = w.info.w > 0 ? 1 : 0;
            if (part == 9) m = step(.35, T);
            if (part == 5) m = step(T, .3);
            if (u.p3.z == 4 && part == 8) m = 1;
        } else if (pat == 4) {
            if (part >= 7 && part <= 9) m = 1;
            if (part == 4 || part == 6) m = smoothstep(.45, 1.0, T);
            if (part == 2 && hh > 0) m = 1 - smoothstep(.45, .95, length(float2(l, uu + .22)) + (f < 0 ? 1.0 : 0.0));
            if (part == 12) m = 1;
        } else if (pat == 5) {
            float2 g = part == 2 ? float2(l, uu) * 2.6 + 7 : float2(T * 4 + part * 3.1, dorsal * 2.1 + 9);
            float2 c = floor(g), o = fract(g) - .5; float r = hash(c);
            m = r > .3 ? 1 - smoothstep(.2, .28, length(o - (r - .5) * .3)) : 0;
            if (part == 2 && f > .3 && uu < .25) m = 0;
            if (part == 7) m = 0;
        } else if (pat >= 6) {                                                 // hero suit
            float maskY = u.p3.z == 0 ? -0.06 : 0.03, maskH = u.p3.z == 0 ? 0.31 : 0.27;
            if (part <= 1 || (part >= 3 && part <= 7)) m = 1;
            if (part == 2 && hh > 0 && f > 0) {
                float se = aa / headR;
                if (pat == 6) m = cover(max(abs(uu - maskY) - maskH + .10 * abs(l) - .05 * (1.0 - smoothstep(.0, .12, abs(l))), abs(l) - .93), se * 1.5);   // eye mask
                else m = 1 - cover(length(float2(l * .92, uu + .62)) - .46, se * 1.5);                       // hood, open around the mouth
            } else if (part == 2 && pat == 7) m = 1;
            if (part == 2 && pat == 6 && hh > 0 && f <= 0) m = 1 - smoothstep(.08, .12, abs(uu - maskY));       // the mask's band goes round
            if (part == 8 && pat == 7) m = 1;
        }
        col = mix(col, u.fur2.rgb, clamp(m, 0.0, 1.0));
        if (pat >= 6) {                                                        // boots and belt in the cape's colour
            float ac = part == 7 ? 1.0 : (part == 4 || part == 6) ? smoothstep(.70, .74, T) : part == 0 ? 1 - smoothstep(.055, .075, abs(T - .30)) : 0.0;
            col = mix(col, u.acc.rgb, ac);
        }
        if (u.p3.z == 1 && part == 7 && pat < 6) col = u.inner.rgb;                       // fox socks
        if (u.p3.z == 3 && part == 12) col = u.fur2.rgb;                       // bear muzzle
        if (part == 8 && u.p3.z != 4) {                                        // inside of the ear
            float d = w.info.w > 0 ? dEar : dEar2;
            if (u.p3.z == 0) {
                // Continuous wt along the single leaf-cone ear works cleanly at every pitch/roll angle.
                float earGrad = (1.0 - smoothstep(-6.0, -2.1, d)) * smoothstep(0.08, 0.44, T) * (1.0 - smoothstep(0.62, 0.96, T));
                col = mix(col, u.inner.rgb, earGrad * smoothstep(0.10, 0.42, vF.z));
            } else {
                float low = u.p3.z == 3 ? 1.0 : smoothstep(.12, .5, T);
                col = mix(col, u.inner.rgb, cover(d + 2.9, aa * 2) * smoothstep(.15, .4, vF.z) * low);
            }
        }
    } else if (part == 10) col = u.acc.rgb * mix(.86, 1.0, clamp(nrm.y + .7, 0.0, 1.0));
    else if (part == 11) col = float3(.985, .98, .96) * mix(.9, 1.0, clamp(nrm.y + .8, 0.0, 1.0));
    if (part == 11 && u.p2.z < 5 && u.p3.w == 1) col = float3(.95, .75, .25) * mix(.8, 1.05, clamp(nrm.y + .7, 0.0, 1.0));

    // Soft 3D plush velvet volume shading (continuous across head, ears, torso and legs)
    float headBlend = (isHead && hh > 0) ? smoothstep(0.0, 0.55, hh) * 0.55 : 0.0;
    float3 lightNrm = normalize(mix(sNrm, hv, headBlend));
    float furLum = dot(col, float3(0.3, 0.59, 0.11));
    float darkBoost = 1.0 - smoothstep(0.08, 0.48, furLum);
    float3 lightDir = normalize(float3(-0.32, 0.58, 0.75));
    float ndl = clamp(dot(lightNrm, lightDir), 0.0, 1.0);
    float dome = pow(ndl, 2.15);
    float edgeRim = pow(1.0 - clamp(lightNrm.z, 0.0, 1.0), 2.5) * smoothstep(-0.2, 0.65, lightNrm.y);
    float ao = smoothstep(-2.8, -0.3, (p.y - u.headC.y) / headR);
    if (part <= 9 || part >= 12) {
        col *= mix(float3(0.89, 0.87, 0.86), float3(1.04, 1.04, 1.03), 0.45 * ao + 0.55 * ndl);
        float3 velvet = float3(0.056, 0.060, 0.072) * (dome * 1.05 + edgeRim * 0.18) * darkBoost;
        col += velvet + float3(0.024) * pow(ndl, 2.8) * (1.0 - darkBoost);
    }

    // Soft crease where the head or a leg overlaps the body (cheek crease fades cleanly when facing straight forward)
    if (!isHead && part != 8 && part != 13 && part < 10 && headZ > best - 4 && dh > 0 && dh < 2.4) {
        float sideTurn = smoothstep(0.18, 0.52, abs(vF.x));
        float2 toP = p - u.headC.xy;
        float2 dirP = length(toP) > 1e-3 ? normalize(toP) : float2(0.0, -1.0);
        float cheekMask = smoothstep(-0.10, 0.72, dot(dirP, normalize(float2(-vF.x, -0.45))));
        col = mix(col, u.line.rgb, cover(abs(dh - 0.55) - 0.28, aa) * 0.72 * smoothstep(0.08, 0.38, vF.z) * cheekMask * sideTurn);
    }
    if (part < 7 && !isHead && legZ + 2 > best && dl < 2.0 && u.headU.y > 0.2) col = mix(col, u.line.rgb, cover(abs(dl - 0.45) - 0.22, aa) * 0.40);

    // Face
    if (isHead && hh > 0 && f > 0) {
        bool catFace = u.p3.z == 0;
        float es = max(0.05, (catFace ? 0.305 : (isBigCat ? 0.265 : 0.245)) * u.p2.w);
        float ex = catFace ? max(0.42, es * 1.12 + 0.06) : (isBigCat ? max(0.41, es * 1.15 + 0.06) : max(0.43, es * 1.10 + 0.06));
        float ey = catFace ? -0.07 : (isBigCat ? -0.02 : 0.03);
        float2 e = float2(abs(l) - ex, uu - ey) / es; float fw = max(aa / headR / es * 1.1 / max(.3, abs(f)), .02);
        if (abs(l) < 1) {
            int mode = int(u.p1.z); float open = u.p1.w;
            if ((mode == 0 || mode == 4) && open < .25) mode = 2;
            if (catFace && (mode == 0 || mode == 1)) {
                float glowFade = smoothstep(0.0, 0.35, hh) * smoothstep(0.05, 0.35, f);
                float eyeGlow = exp(-dot(e, e) * 0.52) * 0.18 * darkBoost * glowFade * (mode == 0 ? smoothstep(0.2, 0.9, open) : 0.42);
                col += u.eye.rgb * eyeGlow;
            }
            if (mode == 0 || mode == 4) {
                float yScale = (catFace || isBigCat) ? 1.07 : 1.0;
                float2 g = float2(e.x, e.y / (mix(.4, 1.0, open) * yScale)); float r = length(g);
                float lidCut = mode == 4 ? (e.y - (0.36 + 0.24 * (abs(l) - ex) / es)) : -10.0;
                float3 irisCol = u.eye.rgb * mix(1.07, 0.90, smoothstep(0.55, 1.0, r));
                col = mix(col, irisCol, cover(max(r - 1, lidCut), fw));
                col = mix(col, u.pupil.rgb, cover(max(r - u.p3.y, lidCut), fw));
                float gl = u.p3.y > .8 ? .25 : ((catFace || isBigCat) ? .22 : .15);             // a glint, on the same side in both eyes
                col = mix(col, float3(1), cover(max(length(g - float2(-.22, .27)) - gl, lidCut), fw));
            } else if (mode == 3) {
                float r = length(e), a = atan2(e.y, e.x) / 6.28318 * (l > 0 ? 1 : -1);
                float sp = abs(fract(r * 2.1 - a - u.view.w * 1.5) - .5) * 2;
                col = mix(col, u.eye.rgb, cover(r - 1.05, fw) * smoothstep(.35, .6, sp));
            } else {
                float sg = mode == 1 ? 1 : -1; float2 g = float2(e.x, (e.y * sg + .40));
                float2 sc = float2(sin(1.06), cos(1.06));
                float2 qa = float2(abs(g.x), g.y);
                float arc = (sc.y * qa.x > sc.x * qa.y) ? length(qa - sc * 0.88) : abs(length(qa) - 0.88);
                arc -= ((catFace || isBigCat) && mode == 1) ? 0.21 : 0.165;
                float3 ec = dot(abs(u.eye.rgb - u.fur.rgb), float3(1)) > .5 && u.p3.y < .8 && !isBigCat ? u.eye.rgb : u.pupil.rgb;
                if (dot(abs(ec - u.fur.rgb), float3(1)) < .3) ec = u.eye.rgb;
                col = mix(col, ec, cover(arc, fw));
            }
        }
        float fa = aa / u.headC.w * 1.2;
        if (isBigCat && u.p2.x <= 0.05) {
            float2 mL = float2(abs(l) - 0.11, uu + 0.37);
            float wArc = abs(length(mL) - 0.11);
            float wMask = cover(wArc - 0.022, fa) * step(mL.y, 0.01) * smoothstep(0.15, 0.4, f);
            col = mix(col, float3(0.22, 0.15, 0.12), wMask * 0.72);
            for (int k = 0; k < 2; k++) {
                float dx = 0.26 + float(k) * 0.09, dy = -0.30 - float(k) * 0.05;
                float dotD = length(float2(abs(l) - dx, uu - dy)) - 0.022;
                col = mix(col, float3(0.26, 0.18, 0.14), cover(dotD, fa) * 0.55 * smoothstep(0.2, 0.45, f));
            }
        } else if (u.p2.x > .03) {                                              // open mouth
            float k = u.p2.x; float2 g = float2(l, uu + (catFace ? .44 : .42));
            float mw = isBigCat ? .30 : (catFace ? .25 : .20);
            float mh = isBigCat ? .34 : .30;
            float mth = max(length(g / float2(mw, mh * k)) - 1, (g.y - .13 * k) / .2) * .2;
            col = mix(col, float3(.64, .12, .17), cover(mth, fa));
            col = mix(col, float3(.96, .50, .54), cover(max(mth, (length((g + float2(0, .23 * k)) / float2(mw * .68, .12)) - 1) * .12), fa));
            float tooth = max(abs(abs(l) - (isBigCat ? .14 : (catFace ? .115 : .09))) - (isBigCat ? .044 : .036) * clamp((g.y + .02) / (.13 * k), 0.0, 1.0), -g.y - .025);
            col = mix(col, float3(1), cover(max(tooth, mth), fa) * step(.36, k));
        }
        if (u.p2.y >= 0) {                                                      // loading spinner on the forehead
            float2 g = float2(l, uu - .52); float r = length(g), a = atan2(g.x, g.y) / 6.28318;
            float cell = floor(a * 8 + .5), ca = cell / 8 * 6.28318; float2 c = float2(sin(ca), cos(ca)) * .155;
            float on = fract(cell / 8 - u.p2.y);
            float3 sc = dot(u.fur.rgb, float3(.33)) > .5 ? float3(.1) : float3(1);
            col = mix(col, sc, cover(length(g - c) - .036, fa) * mix(.15, 1.0, on * on) * step(r, .3));
        }
    }
    if ((u.p2.z > 0 || u.p3.z == 1 || u.p3.z == 4) && isHead && vF.z > -.25) { // nose, sits on the muzzle tip
        if (isBigCat) {
            float2 c = u.headC.xy + (vF.xy * 1.02 - vU.xy * 0.22) * headR;
            float2 g = (p - c) / headR;
            float w2 = 0.135 * max(0.55, abs(vF.z)), h2 = 0.095;
            float ny = g.y / h2, nx = g.x / (w2 * mix(0.65, 1.15, clamp(ny * 0.5 + 0.5, 0.0, 1.0)));
            float nd = (length(float2(nx, ny)) - 1.0) * h2;
            float3 nc = isTiger ? float3(0.90, 0.46, 0.48) : float3(0.38, 0.21, 0.15);
            col = mix(col, nc, cover(nd, aa / headR));
            col = mix(col, float3(1, 0.94, 0.92), cover(length(g - float2(-0.03, 0.025)) - 0.024, aa / headR) * 0.45);
        } else {
            float reach = u.p3.z == 1 ? 1.34 : (u.p3.z == 4 ? 1.36 : (u.p3.z == 3 ? 1.12 : .97));
            float2 c = u.headC.xy + (vF.xy * reach - vU.xy * (reach > 1.05 ? .24 : .26)) * u.headC.w;
            float2 g = (p - c) / u.headC.w; float3 nc = reach > 1.05 ? float3(.1, .07, .07) : float3(.93, .50, .55);
            float w2 = (reach > 1.05 ? .15 : .085) * max(.55, abs(vF.z)), h2 = reach > 1.05 ? .11 : .06;
            col = mix(col, nc, cover((length(g / float2(w2, h2)) - 1) * h2, aa / u.headC.w));
        }
    }

    float inside = cover(D, aa), ow = u.p1.y, rim = cover(D - ow, aa);
    float shadow = u.p3.x * (.85 * (1.0 - smoothstep(-12.0, 9.0, S)) + .75 * (1.0 - smoothstep(-5.0, 8.0, contact)));
    float halo = .10 * (1.0 - smoothstep(ow, ow + 3.5, D));                     // keeps the white edge readable on white pages
    float4 c = float4(0, 0, 0, max(shadow, halo));
    c = c * (1 - rim) + float4(u.outline.rgb, 1) * rim;
    c = c * (1 - inside) + float4(col, 1) * inside;
    return c;
}
// Coat markings have hard edges, so pixels where the colour changes are drawn from four samples.
fragment float4 fs(V in [[stage_in]], constant U &u [[buffer(0)]], constant Prim *pr [[buffer(1)]]) {
    float4 c = shade(in.pos.xy, u, pr); float4 e = fwidth(c);
    if (max(max(e.x, e.y), max(e.z, e.w)) < .055) return c;
    return (shade(in.pos.xy + float2(-.125, -.375), u, pr) + shade(in.pos.xy + float2(.375, -.125), u, pr) + shade(in.pos.xy + float2(-.375, .125), u, pr) + shade(in.pos.xy + float2(.125, .375), u, pr)) * .25;
}
"""

final class Renderer {
    static let shared = Renderer()
    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipe: MTLRenderPipelineState

    private init() {
        guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue() else { fatalError("Metal is not available on this Mac") }
        device = d; queue = q
        do {
            let lib = try d.makeLibrary(source: shaderSource, options: nil)
            let pd = MTLRenderPipelineDescriptor()
            pd.vertexFunction = lib.makeFunction(name: "vs"); pd.fragmentFunction = lib.makeFunction(name: "fs")
            pd.colorAttachments[0].pixelFormat = .bgra8Unorm
            pipe = try d.makeRenderPipelineState(descriptor: pd)
        } catch { fatalError("Shader: \(error)") }
    }

    private func encode(_ f: RigFrame, to tex: MTLTexture, scale: Float, offset: V2 = V2()) -> MTLCommandBuffer? {
        guard let cb = queue.makeCommandBuffer() else { return nil }
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = tex; rp.colorAttachments[0].loadAction = .clear; rp.colorAttachments[0].storeAction = .store
        rp.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let e = cb.makeRenderCommandEncoder(descriptor: rp) else { return nil }
        var u = f.u, prims = f.prims
        u.view.x = scale; u.view.y = Float(tex.height)
        if offset != V2() {
            for i in prims.indices {
                prims[i].a.x -= offset.x; prims[i].a.y -= offset.y; prims[i].b.x -= offset.x; prims[i].b.y -= offset.y
                prims[i].sh -= SIMD4(offset.x, offset.y, offset.x, offset.y)
            }
            u.headC.x -= offset.x; u.headC.y -= offset.y
        }
        e.setRenderPipelineState(pipe)
        // Scissor to tight projected bounds (body + outline + halo + ground shadow) so transparent canvas pixels cost zero GPU time.
        if !prims.isEmpty {
            var minX: Float = 1e9, minY: Float = 1e9, maxX: Float = -1e9, maxY: Float = -1e9
            let pad = u.p1.y + ((u.p3.z >= 7.5) ? 12.0 : 8.0), shPadX: Float = 14.0, shPadY: Float = 10.0
            for q in prims {
                let ra = q.a.w * 1.3 + pad, rb = q.b.w * 1.3 + pad
                minX = min(minX, q.a.x - ra, q.b.x - rb); maxX = max(maxX, q.a.x + ra, q.b.x + rb)
                minY = min(minY, q.a.y - ra, q.b.y - rb); maxY = max(maxY, q.a.y + ra, q.b.y + rb)
                if u.p3.x > 0.001 {
                    let sra = q.a.w + shPadX, srb = q.b.w + shPadX, syA = q.a.w * 0.55 + shPadY, syB = q.b.w * 0.55 + shPadY
                    minX = min(minX, q.sh.x - sra, q.sh.z - srb); maxX = max(maxX, q.sh.x + sra, q.sh.z + srb)
                    minY = min(minY, q.sh.y - syA, q.sh.w - syB); maxY = max(maxY, q.sh.y + syA, q.sh.w + syB)
                }
            }
            let x0 = max(0, min(tex.width, Int(floor(minX * scale))))
            let x1 = max(x0, min(tex.width, Int(ceil(maxX * scale))))
            let y0 = max(0, min(tex.height, Int(floor(Float(tex.height) - maxY * scale))))
            let y1 = max(y0, min(tex.height, Int(ceil(Float(tex.height) - minY * scale))))
            if x1 > x0 && y1 > y0 {
                e.setScissorRect(MTLScissorRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0))
            } else {
                e.endEncoding(); return cb
            }
        }
        e.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
        let buf = device.makeBuffer(bytes: prims, length: MemoryLayout<Prim>.stride * prims.count, options: .storageModeShared)
        e.setFragmentBuffer(buf, offset: 0, index: 1)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        e.endEncoding()
        return cb
    }

    func draw(_ f: RigFrame, in layer: CAMetalLayer) {
        guard layer.drawableSize.width > 1, let dr = layer.nextDrawable(),
              let cb = encode(f, to: dr.texture, scale: Float(layer.drawableSize.width) / canvasW) else { return }
        cb.present(dr); cb.commit()
    }

    /// Still picture. `crop` is in canvas units (origin bottom left).
    func image(_ f: RigFrame, crop: CGRect, scale: CGFloat) -> CGImage? {
        let w = Int(crop.width * scale), h = Int(crop.height * scale)
        let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        td.usage = [.renderTarget, .shaderRead]
        td.storageMode = device.hasUnifiedMemory ? .shared : .managed
        guard let tex = device.makeTexture(descriptor: td), let cb = encode(f, to: tex, scale: Float(scale), offset: V2(Float(crop.minX), Float(crop.minY))) else { return nil }
        if td.storageMode == .managed, let b = cb.makeBlitCommandEncoder() { b.synchronize(resource: tex); b.endEncoding() }
        cb.commit(); cb.waitUntilCompleted()
        var data = [UInt8](repeating: 0, count: w * h * 4)
        tex.getBytes(&data, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        guard let p = CGDataProvider(data: Data(data) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue), provider: p, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
