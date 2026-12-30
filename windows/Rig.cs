using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using static M;

[StructLayout(LayoutKind.Sequential)]
struct Prim             // one rounded bone, already projected to the screen
{
    public V4 a, b;     // x, y, depth, radius
    public V4 sh;       // shadow end points on the ground
    public V4 up;       // "back of the cat" direction in view space, w = blend softness
    public V4 info;     // part, t0, t1, which ear (1 or -1)
}
[StructLayout(LayoutKind.Sequential)]
struct Uniforms
{
    public V4 view, headC, headF, headL, headU, fur, fur2, eye, pupil, outline, line, inner, acc;
    public V4 p1;       // pattern, outline width, eye mode, eye open
    public V4 p2;       // mouth, spinner (-1 = none), nose, eye size
    public V4 p3;       // shadow alpha, pupil size, animal, blush
}
enum Part { body = 0, neck, head, foreleg, forelow, hindleg, hindlow, paw, ear, tail, acc, white, muzzle, mane, tailTuft }

sealed class RigFrame
{
    public List<Prim> prims = new List<Prim>(80);
    public Uniforms u;
    public V2 head, earTop, paw;
    public List<V2[]> bones = new List<V2[]>();
}

/// Canvas: 240 x 220 units, ground point of the cat at (120, 58), y up.
sealed class Rig
{
    public const float CanvasW = 240, CanvasH = 220, OriginX = 120, OriginY = 58;
    const float camS = 0.42f, camC = 0.9075f;       // camera looks down about 25 degrees
    public static V2 ProjectGround(float x, float y) => new V2(x, y * camS);

    readonly RigFrame o = new RigFrame();
    readonly Pose pose; readonly float ch, sh, cx, sx, cy, sy; readonly bool rolling;
    V3 F, L, U, headPos; float hs, sitW, lpTorsoUp, lpBiped;
    bool isCat, isTiger, isLion, isBigCat, isMaltese, isGolden, isLinePuppy;
    float chubScale;

    Rig(Pose p, float heading)
    {
        pose = p; ch = cos(heading); sh = sin(heading); cx = cos(p.rollX); sx = sin(p.rollX); cy = cos(p.rollY); sy = sin(p.rollY);
        rolling = abs(p.rollX) > 0.01f || abs(p.rollY) > 0.01f;
    }
    V3 Rot(V3 v) { if (!rolling) return v; var a = new V3(v.x * cy + v.z * sy, v.y, -v.x * sy + v.z * cy); return new V3(a.x, a.y * cx - a.z * sx, a.y * sx + a.z * cx); }
    V3 World(V3 q)
    {
        const float pivot = 23;
        q.z -= pivot; q = Rot(q); q.z += pivot;
        float ms = pose.melt * 0.44f;
        q.x *= (1 - pose.squash * 0.5f) * (1 + ms * 0.65f);
        q.y *= (1 - pose.squash * 0.5f) * (1 + ms * 0.65f);
        q.z = q.z * (1 + pose.squash) * (1 - ms) + pose.lift;
        return new V3(q.x * ch - q.y * sh, q.x * sh + q.y * ch, q.z);
    }
    V3 ViewDir(V3 d) { var q = Rot(d); var w = new V3(q.x * ch - q.y * sh, q.x * sh + q.y * ch, q.z); return new V3(w.x, w.y * camS + w.z * camC, -w.y * camC + w.z * camS); }
    static V3 Proj(V3 w) => new V3(w.x + OriginX, w.y * camS + w.z * camC + OriginY, -w.y * camC + w.z * camS);
    static V2 Ground(V3 w) => new V2(w.x + w.z * 0.24f + OriginX, (w.y - w.z * 0.02f) * camS + OriginY - 1);
    V2 Flat(V3 p) { var q = Proj(World(p)); return new V2(q.x, q.y); }
    V3 H(float f, float l, float u) => headPos + (F * f + L * l + U * u) * hs;

    void Add(V3 a, float ra, V3 b, float rb, Part part, float k, V3? up = null, float t0 = 0, float t1 = 1, float side = 0)
    {
        V3 wa = World(a), wb = World(b); V2 ga = Ground(wa), gb = Ground(wb);
        o.prims.Add(new Prim { a = new V4(Proj(wa), ra), b = new V4(Proj(wb), rb), sh = new V4(ga.x, ga.y, gb.x, gb.y), up = new V4(ViewDir(up ?? new V3(0, 0, 1)), k), info = new V4((float)part, t0, t1, side) });
    }
    void Leg(V3 root, V3 paw, bool front)
    {
        float bend = isLinePuppy ? (front ? 1.5f : 0.8f) : (front ? (isCat ? -1.2f : -2f) : (isCat ? 3.2f : 4f));
        var knee = V3.Mix(root, paw, 0.52f) + new V3(bend, 0, 0);
        var foot = paw + new V3(isLinePuppy ? (front ? 1.2f : 2.2f) : (isCat ? mix(1.8f, 0.5f, sitW) : 3.2f), 0, 0);
        if (isCat)
        {
            float r0 = mix(front ? 8.6f : 9.8f, 7.2f, sitW);
            float r1 = mix(front ? 7.0f : 7.4f, 6.4f, sitW);
            float r2 = mix(6.7f, 6.0f, sitW);
            Add(root, r0, knee, r1, front ? Part.foreleg : Part.hindleg, mix(6.8f, 8.0f, sitW), t1: 0.5f);
            Add(knee, r1, paw, r2, front ? Part.forelow : Part.hindlow, 4.0f, t0: 0.5f);
            Add(paw, r2, foot, r2 - 0.2f, Part.paw, 2.0f);
        }
        else if (isBigCat)
        {
            float sc = 0.96f * max(0.75f, chubScale);
            float r0 = mix(front ? 9.2f : 10.2f, 8.0f, sitW) * sc;
            float r1 = mix(front ? 7.6f : 8.0f, 7.0f, sitW) * sc;
            float r2 = mix(7.3f, 6.6f, sitW) * sc;
            Add(root, r0, knee, r1, front ? Part.foreleg : Part.hindleg, mix(6.5f, 7.6f, sitW), t1: 0.5f);
            Add(knee, r1, paw, r2, front ? Part.forelow : Part.hindlow, 4.0f, t0: 0.5f);
            Add(paw, r2, foot, r2 - 0.15f, Part.paw, 2.0f);
        }
        else if (isLinePuppy)
        {
            // Smoothly blends between crisp four-legged stubby puppy legs (lpBiped=0) and upright waving arms/feet (lpBiped=1)!
            float r0 = front ? mix(5.8f, 5.6f, lpBiped) : mix(6.0f, 6.6f, lpTorsoUp);
            float r1 = front ? mix(5.4f, 5.2f, lpBiped) : mix(5.5f, 5.8f, lpTorsoUp);
            float r2 = front ? mix(5.2f, 5.0f, lpBiped) : mix(5.3f, 5.6f, lpTorsoUp);
            float kb = front ? mix(2.6f, 2.4f, lpBiped) : mix(2.8f, 3.2f, lpTorsoUp);
            Add(root, r0, knee, r1, front ? Part.foreleg : Part.hindleg, kb, t1: 0.5f);
            Add(knee, r1, paw, r2, front ? Part.forelow : Part.hindlow, 2.0f, t0: 0.5f);
            Add(paw, r2, foot, r2 - 0.1f, Part.paw, 1.4f);
        }
        else
        {
            Add(root, front ? 8 : 9.4f, knee, 6.7f, front ? Part.foreleg : Part.hindleg, 6, t1: 0.5f);
            Add(knee, 6.7f, paw, 6, front ? Part.forelow : Part.hindlow, 4, t0: 0.5f);
            Add(paw, 6.2f, foot, 6, Part.paw, 2);
        }
        o.bones.Add(new[] { Flat(root), Flat(knee), Flat(paw), Flat(foot) });
    }

    public static RigFrame Build(Pose pose, Style s, float heading, EyeMode eyes, float spinner, float time, float shadow = 1, float wind = 0) => new Rig(pose, heading).Run(s, eyes, spinner, time, shadow, wind);

    RigFrame Run(Style s, EyeMode eyes, float spinner, float time, float shadow, float wind)
    {
        // Torso
        isCat = s.animal == Animal.cat; isTiger = s.animal == Animal.tiger; isLion = s.animal == Animal.lion; isBigCat = isTiger || isLion;
        isMaltese = s.animal == Animal.maltese; isGolden = s.animal == Animal.golden; isLinePuppy = isMaltese || isGolden;
        chubScale = s.chub;
        lpTorsoUp = isLinePuppy ? smooth(((pose.chest.z - pose.hip.z) - 4) / 11f) : 0f;
        float lpArmUp = isLinePuppy ? smooth((max(pose.fl.z, pose.fr.z) - 10) / 12f) : 0f;
        lpBiped = lpTorsoUp * lpArmUp;
        float rollMag = max(abs(pose.rollX), abs(pose.rollY));
        float compactW = (isCat || isTiger) ? clamp01(1 - pose.tuck * 2) * (1 - smooth((rollMag - 0.05f) / 0.2f)) : 0f;
        sitW = compactW * smooth((24 - pose.hip.z) / 6f) * smooth((pose.chest.z - 29) / 8f);
        var axis = (pose.chest - pose.hip).Unit;
        var dorsal = (new V3(-axis.z, 0, axis.x) + new V3(0, 0, 0.001f)).Unit;
        float hr = pose.hipR * s.chub * (isCat ? mix(1.07f, 1.18f, sitW) : (isBigCat ? mix(1.05f, 1.12f, sitW) : (isLinePuppy ? 1.06f : 1f)));
        float cr = pose.chestR * s.chub * (isCat ? mix(1.06f, 0.96f, sitW) : (isBigCat ? mix(1.07f, 0.98f, sitW) : (isLinePuppy ? 1.02f : 1f)));
        Add(pose.hip, hr, pose.chest, cr, Part.body, 0, dorsal);
        if (sitW > 0.02f)
        {
            float bw = (isTiger ? 9.2f : 10.2f) * s.chub * sitW, br = max(2.0f, (isTiger ? 13.4f : 14.0f) * s.chub * (0.45f + 0.55f * sitW));
            Add(pose.hip + new V3(4.5f, -bw, -3.5f), br, pose.hip + new V3(4.5f, bw, -3.5f), br, Part.body, 11.5f * sitW, dorsal, side: 2);
            if (isCat) Add(pose.hip + new V3(3.0f, -bw * 0.65f, 6), br * 0.88f, pose.hip + new V3(3.0f, bw * 0.65f, 6), br * 0.88f, Part.body, 12.0f * sitW, dorsal, side: 2);
        }

        // Head frame
        float cyaw = cos(pose.headYaw), syaw = sin(pose.headYaw), cp = cos(pose.headPitch), sp = sin(pose.headPitch), cr2 = cos(pose.headRoll), sr = sin(pose.headRoll);
        F = new V3(cyaw * cp, syaw * cp, sp); V3 L0 = new V3(-syaw, cyaw, 0), U0 = V3.Cross(F, L0);
        L = L0 * cr2 + U0 * sr; U = U0 * cr2 - L0 * sr;
        hs = max(0.4f, s.head) * (isTiger || isMaltese ? 1.18f : (isCat || isLion || isGolden ? 1.16f : 1.1f));
        headPos = pose.head + new V3(0, 0, (isCat ? -4.5f : (isTiger ? -2.2f : 0f)) * sitW);
        var neckEnd = V3.Mix(pose.chest, headPos, 0.56f);
        float R = (isBigCat || isLinePuppy ? 20.0f : (isCat ? 19.8f : 19f)) * hs;
        if (isCat)
        {
            Add(pose.chest, cr * mix(0.94f, 0.90f, sitW), neckEnd, mix(13.4f, 11.8f, sitW) * hs, Part.neck, mix(10.5f, 9.0f, sitW), dorsal);
            Add(H(-0.4f, 0, 1.0f), 18.2f * hs, H(1.5f, 0, -1.6f), 17.4f * hs, Part.head, 10.0f, U);
            Add(H(0.8f, -3.4f, -2.6f), 15.0f * hs, H(0.8f, 3.4f, -2.6f), 15.0f * hs, Part.head, 10.5f, U);
        }
        else if (isLinePuppy)
        {
            Add(pose.chest, cr * 0.94f, neckEnd, 14.0f * hs, Part.neck, 10.5f, dorsal);
            if (isMaltese)
            {
                Add(H(-0.4f, 0, 1.0f), 17.8f * hs, H(1.0f, 0, -1.6f), 17.4f * hs, Part.head, 10.0f, U);
                Add(H(0.4f, -6.2f, -1.8f), 14.2f * hs, H(0.4f, 6.2f, -1.8f), 14.2f * hs, Part.head, 10.5f, U);
            }
            else
            {
                Add(H(-0.5f, 0, 1.5f), 17.4f * hs, H(1.0f, 0, -1.5f), 16.8f * hs, Part.head, 9.5f, U);
                Add(H(1.0f, -5.2f, -3.2f), 13.8f * hs, H(1.0f, 5.2f, -3.2f), 13.8f * hs, Part.head, 10.0f, U);
            }
        }
        else if (isBigCat)
        {
            Add(pose.chest, cr * 0.95f, neckEnd, 13.6f * hs, Part.neck, 10.0f, dorsal);
            Add(H(-0.6f, 0, 1.0f), 18.4f * hs, H(1.4f, 0, -1.6f), 17.6f * hs, Part.head, 10.0f, U);
            Add(H(1.0f, -4.6f, -2.8f), 14.8f * hs, H(1.0f, 4.6f, -2.8f), 14.8f * hs, Part.head, 10.5f, U);
            Add(H(11.4f, -2.4f, -5.2f), 7.5f * hs, H(11.4f, 2.4f, -5.2f), 7.5f * hs, Part.muzzle, 5.5f, U);
            if (isLion)
            {
                float mp = max(0.75f, pose.manePuff) * (0.85f + 0.15f * min(2.2f, max(0.6f, s.fluff)));
                float ringR = 18.0f * mp, windLag = -wind * 2.4f;
                const int puffs = 12;
                for (int i = 0; i < puffs; i++)
                {
                    float ang = (float)i / puffs * 2 * PI + 0.14f;
                    float alt = (i % 2 == 0) ? 1.07f : 0.96f;
                    float rad = (9.5f + (i % 2 == 0 ? 1.15f : 0.0f)) * hs * (0.84f + 0.16f * mp);
                    var pCenter = H(-5.8f + windLag * 0.5f, cos(ang) * ringR * alt, sin(ang) * ringR * alt - 1.0f);
                    var pBack = H(-12.5f + windLag, cos(ang) * ringR * 0.86f, sin(ang) * ringR * 0.86f - 1.8f);
                    Add(pCenter, rad, pBack, rad * 0.92f, Part.mane, 4.4f, U);
                }
                Add(H(-4.0f, -5.5f, -14.8f * mp), 10.4f * hs * mp, H(-4.0f, 5.5f, -14.8f * mp), 10.4f * hs * mp, Part.mane, 5.5f, U);
            }
        }
        else
        {
            Add(pose.chest, cr * 0.92f, neckEnd, 13 * hs, Part.neck, 9, dorsal);
            Add(H(-1.5f, 0, 2), 18 * hs, H(3, 0, -3), 16 * hs, Part.head, 8, U);
        }
        bool fox = s.animal == Animal.fox;
        if (fox || s.animal == Animal.dog) Add(H(8, 0, -6), 10 * hs, H(fox ? 23 : 19, 0, -7), (fox ? 3.2f : 7) * hs, Part.muzzle, 5, U);
        if (s.animal == Animal.bear) Add(H(8, 0, -6), 9 * hs, H(15, 0, -6), 7 * hs, Part.muzzle, 3, U);

        // Ears
        float e = max(0.2f, s.ears), back = pose.earBack;
        var earTips = new List<V3>(2);
        foreach (float side in new[] { 1f, -1f })
        {
            if (s.animal == Animal.bunny)
            {
                float flop = 0.12f + back * 0.7f;
                V3 mid = H(-3 - 18 * flop, side * 9, 12 + 22 * e), tip = H(-4 - 46 * flop, side * (11 + 6 * flop), 10 + 46 * e * (1 - flop * 0.5f));
                Add(H(-1, side * 7, 11), 6, mid, 7.2f, Part.ear, 5, F, 0, 0.5f, side);
                Add(mid, 7.2f, tip, 3.6f, Part.ear, 3, F, 0.5f, 1, side);
                earTips.Add(tip);
            }
            else if (s.animal == Animal.bear)
            {
                V3 tip = H(-3 - 4 * back, side * 14, 17);
                Add(H(-2, side * 12, 12), 7 * e, tip, 7 * e, Part.ear, 2, F, side: side);
                earTips.Add(tip);
            }
            else if (s.animal == Animal.dog)
            {
                Add(H(-2, side * 13, 12), 6, H(-3 - 6 * back, side * 20, 6), 7.5f * e, Part.ear, 3, F, t1: 0.5f, side: side);
                Add(H(-3 - 6 * back, side * 20, 6), 7.5f * e, H(-2 - 12 * back, side * 21, 6 - 15 * e), 6 * e, Part.ear, 2, F, t0: 0.5f, side: side);
                earTips.Add(H(-2, side * 13, 18));
            }
            else if (isMaltese)
            {
                float bounce = max(0, back);
                V3 eRoot = H(-0.5f, side * 14.5f, 10.2f), eTip = H(0.5f, side * (21.5f + 4.5f * bounce), 4.0f + 7.5f * bounce - (e - 1) * 5);
                Add(eRoot, 5.4f * hs, eTip, 5.8f * hs, Part.ear, 4.5f, F, side: side);
                earTips.Add(eRoot + U * 8.0f * hs);
            }
            else if (isGolden)
            {
                float bounce = max(0, back);
                V3 eRoot = H(-0.8f, side * 11.2f, 7.2f), eTip = H(0.8f, side * (17.2f + 6.5f * bounce), -9.2f * e + 9.0f * bounce);
                Add(eRoot, 5.8f * hs, eTip, 6.4f * hs, Part.ear, 5.5f, F, side: side);
                earTips.Add(eRoot + U * 8.0f * hs);
            }
            else if (isBigCat)
            {
                float fwd = isLion ? 0.6f : -1.5f;
                V3 earBase = H(fwd - 3 * back, side * 12.2f, 11.8f);
                V3 earTip = H(fwd - 0.6f - 5 * back, side * (13.6f + 1.5f * back), 16.8f - 2.5f * back);
                float er = (isLion ? 7.0f : 7.6f) * hs * (0.72f + 0.28f * e);
                Add(earBase, er * 0.95f, earTip, er, Part.ear, 3.5f, F, side: side);
                earTips.Add(earTip + U * er * 0.5f);
            }
            else
            {
                if (isCat)
                {
                    float hatTrim = s.accessory == Accessory.santa ? 0.85f : 1.0f;
                    float invTrim = rolling ? 0.88f : 1.0f;
                    float tall = (26.8f - 6.5f * back) * e * (1 - pose.tuck * 0.55f) * hatTrim * invTrim, es = hs * 0.94f;
                    V3 b = H(-0.8f, side * 9.0f, 6.8f);
                    V3 tip = H(-2.6f - 10 * back, side * (11.0f + 4.5f * back), 8.5f + tall);
                    Add(b, 10.6f * es, tip, (2.0f + pose.tuck * 3) * es, Part.ear, 6.2f, F, 0, 1, side);
                    earTips.Add(tip);
                }
                else
                {
                    float tall = (24 - 6 * back) * e * (1 - pose.tuck * 0.55f);
                    V3 mid = H(-2.5f - 4 * back, side * (11 + 2 * back), 9 + tall * 0.5f), tip = H(-4 - 11 * back, side * (13 + 6 * back), 9 + tall);
                    Add(H(-2, side * 9, 7), 10.5f, mid, 6.9f, Part.ear, 6, F, 0, 0.5f, side);
                    Add(mid, 6.9f, tip, 1.5f + pose.tuck * 3, Part.ear, 5, F, 0.5f, 1, side);
                    earTips.Add(tip);
                }
            }
        }

        float fSpread = compactW * mix(2.2f, 0f, sitW);
        float hSpread = compactW * mix(1.0f, 2.5f, sitW);
        V3 sitFootLift = new V3(-2.5f, 0, 3.2f) * sitW;
        V3 sitHindLift = new V3(-2f, 0, 2.5f) * sitW;
        V3 flPos = pose.fl + new V3(0, fSpread, 0) + sitFootLift;
        V3 frPos = pose.fr + new V3(0, -fSpread, 0) + sitFootLift;
        V3 hlPos = pose.hl + new V3(0, hSpread, 0) + sitHindLift;
        V3 hrPos = pose.hr + new V3(0, -hSpread, 0) + sitHindLift;
        if (isLinePuppy)
        {
            float shY = mix(7.6f, 12.0f, lpBiped) * s.chub, shZ = mix(-5.0f, -1.0f, lpBiped);
            float hpX = mix(-2.0f, 0.0f, lpTorsoUp), hpY = mix(7.8f, 9.2f, lpTorsoUp) * s.chub;
            Leg(pose.chest + new V3(3, shY, shZ), flPos, true);
            Leg(pose.chest + new V3(3, -shY, shZ), frPos, true);
            Leg(pose.hip + new V3(hpX, hpY, -5), hlPos, false);
            Leg(pose.hip + new V3(hpX, -hpY, -5), hrPos, false);
        }
        else
        {
            float shY = isCat ? 6.2f : 6.0f;
            Leg(pose.chest + new V3(0, shY + fSpread * 0.5f, -3), flPos, true);
            Leg(pose.chest + new V3(0, -shY - fSpread * 0.5f, -3), frPos, true);
            Leg(pose.hip + new V3(-1, 7.0f + hSpread * 0.5f, -3), hlPos, false);
            Leg(pose.hip + new V3(-1, -7.0f - hSpread * 0.5f, -3), hrPos, false);
        }

        // Tail
        var tp = pose.hip + pose.tailBase; float el = pose.tailUp, sd = pose.tailSide;
        var tail = new List<V2> { Flat(pose.hip), Flat(tp) };
        if (s.animal == Animal.bunny || s.animal == Animal.bear)
        {
            var n = pose.hip + new V3(-hr * 0.95f, 0, 4);
            Add(n, 7 * s.tail, n + new V3(-1, 0, 1), 7 * s.tail, s.animal == Animal.bunny ? Part.white : Part.tail, 1);
        }
        else if (isLinePuppy)
        {
            const int n = 6; float seg = (isGolden ? 24.0f : 17.5f) * s.tail * (1 - pose.tuck * 0.45f) / n;
            for (int i = 0; i < n; i++)
            {
                var q = tp + new V3(-cos(el) * cos(sd), cos(el) * sin(sd), sin(el)) * seg;
                if (!rolling) q.z = max(q.z, 4.5f);
                float t0 = (float)i / n, t1 = (float)(i + 1) / n;
                Add(tp, 5.0f - 1.4f * t0, q, 5.0f - 1.4f * t1, Part.tail, i == 0 ? 7.0f : 2.2f, new V3(-1, 0, 0), t0, t1);
                tp = q; tail.Add(Flat(q));
                el += pose.tailCurl * 0.42f; sd += (pose.tailSideCurl + pose.tailWave * sin(time * 9.0f)) * 0.42f;
            }
        }
        else
        {
            const int n = 18; float seg = (isTiger ? 66f : (isCat ? 64f : (isLion ? 56f : 60f))) * s.tail * (1 - pose.tuck * 0.55f) / n;
            float Rad(float t)
            {
                float thin = isTiger ? (5.8f - 1.9f * t) : (isLion ? (4.6f - 1.8f * t) : (isCat ? (5.2f - 3.0f * t) : (5.2f - 2.2f * t)));
                float fl = isLion ? 0.0f : (s.fluff - 1) * 4.2f * sin(PI * min(1, 0.12f + t * 0.86f));
                return thin + fl + (t == 0 ? 0.8f : 0);
            }
            for (int i = 0; i < n; i++)
            {
                var q = tp + new V3(-cos(el) * cos(sd), cos(el) * sin(sd), sin(el)) * seg;
                if (!rolling) q.z = max(q.z, 4.5f);
                float t0 = (float)i / n, t1 = (float)(i + 1) / n;
                Add(tp, Rad(t0), q, Rad(t1), Part.tail, i == 0 ? (isCat || isBigCat ? 9.2f : 7f) : (isCat || isBigCat ? 2.3f : 1.5f), new V3(-1, 0, 0), t0, t1);
                tp = q; tail.Add(Flat(q));
                float w = (float)i / (n - 1), share = 7f / n * (0.55f + 0.9f * w);
                el += pose.tailCurl * 1.16f * share; sd += (pose.tailSideCurl + pose.tailWave * sin(time * 3.2f - w * 3.4f)) * share;
            }
            if (isLion)
            {
                var dir = new V3(-cos(el) * cos(sd), cos(el) * sin(sd), sin(el));
                float tf = 0.82f + 0.18f * min(2.2f, max(0.6f, s.fluff));
                var q1 = tp + dir * (7.2f * s.tail * (1 - pose.tuck * 0.4f));
                var q2 = q1 + dir * (5.2f * s.tail * (1 - pose.tuck * 0.4f));
                Add(tp, 5.6f * tf, q1, 8.2f * tf, Part.tailTuft, 2.5f, new V3(0, 0, 1));
                Add(q1, 7.6f * tf, q2, 3.0f * tf, Part.tailTuft, 2.0f, new V3(0, 0, 1));
                tail.Add(Flat(q1)); tail.Add(Flat(q2));
            }
        }

        // Accessories
        if (s.accessory == Accessory.collar || s.accessory == Accessory.bow)
        {
            float lpColT = mix(0.45f, 0.44f, lpTorsoUp), lpColR = mix(16.2f, 15.4f, lpTorsoUp);
            V3 n = V3.Mix(pose.chest, headPos, isLinePuppy ? lpColT : (isCat || isBigCat ? 0.34f : 0.42f)), f = (headPos - pose.chest).Unit, fw = (new V3(f.z, 0, -f.x) + new V3(0.001f, 0, 0)).Unit;
            float r = (isLinePuppy ? lpColR : (isBigCat ? 15.2f : (isCat ? 14.2f : 12.6f))) * max(s.chub, hs); var prev = n + fw * (r * 0.9f);
            for (int i = 1; i <= 10; i++) { float a = i / 10f * 2 * PI; var q = n + (fw * (cos(a) * 0.9f) + new V3(0, 1, 0) * sin(a)) * r; Add(prev, 2.6f, q, 2.6f, Part.acc, 0); prev = q; }
            var c = n + fw * (r + 2.5f) - f;
            if (s.accessory == Accessory.collar) { if (!isLinePuppy) Add(c - f * 2.5f, 4, c - f * 3, 4, Part.white, 0); }
            else
            {
                foreach (float y in new[] { 1f, -1f }) Add(c + new V3(0, y, 0), 1.6f, c + new V3(0, y * 8.5f, 0) + f * 0.5f, 5, Part.acc, 0);
                Add(c + fw * 2, 2.6f, c + fw * 2, 2.5f, Part.white, 0);
            }
        }
        else if (s.accessory == Accessory.santa)
        {
            float tilt = sin(time * 2) * 2, hz = isLion ? 21.0f : (isCat || isTiger ? 16.5f : 14.5f); var prev = H(1, 12.5f, hz);
            for (int i = 1; i <= 10; i++) { float a = i / 10f * 2 * PI; var q = H(1 + 10 * -sin(a), 12.5f * cos(a), hz); Add(prev, 3.6f, q, 3.6f, Part.white, 0); prev = q; }
            Add(H(0, 0, hz + 2.5f), 11.5f, H(-5, 4, hz + 18.5f), 5.5f, Part.acc, 0);
            Add(H(-5, 4, hz + 18.5f), 5.5f, H(-12, 14 + tilt, hz + 19.5f), 2.6f, Part.acc, 1);
            Add(H(-13, 18 + tilt, hz + 15.5f), 4.8f, H(-13, 18 + tilt, hz + 15.6f), 4.8f, Part.white, 0);
        }

        // Face frame, colours and switches for the shader
        var hc = Proj(World(H(1.2f, 0, 0))); var fur = Style.Vec(s.fur); float lum = fur.x * 0.3f + fur.y * 0.59f + fur.z * 0.11f;
        float Line(float x) => lum < 0.25f ? x + (1 - x) * 0.22f : x * 0.74f;
        o.u.headC = new V4(hc, R); o.u.headF = new V4(ViewDir(F), 0); o.u.headL = new V4(ViewDir(L), 0); o.u.headU = new V4(ViewDir(U), 0);
        o.u.fur = fur; o.u.fur2 = Style.Vec(s.fur2); o.u.eye = Style.Vec(s.eye); o.u.pupil = Style.Vec(s.pupil);
        o.u.outline = Style.Vec(s.outline); o.u.inner = Style.Vec(s.inner); o.u.acc = Style.Vec(s.accessoryColor);
        o.u.line = new V4(Line(fur.x), Line(fur.y), Line(fur.z), 1);
        float blushA = isLinePuppy && (eyes == EyeMode.happy || eyes == EyeMode.dizzy || pose.mouth > 0.15f || pose.melt > 0.2f) ? 1.0f : 0.0f;
        o.u.p1 = new V4((int)s.pattern, (isCat || isBigCat ? 4.2f : (isLinePuppy ? 2.6f : 3.4f)) * max(0f, s.outlineWidth), (int)eyes, pose.eyeOpen);
        o.u.p2 = new V4(pose.mouth, spinner, s.nose ? 1 : 0, max(0.3f, s.eyeSize));
        o.u.p3 = new V4(0.17f * shadow, clamp01(s.pupilSize), (int)s.animal, blushA);
        o.u.view.z = o.prims.Count; o.u.view.w = time;
        V2 e1 = Flat(earTips.Count > 0 ? earTips[0] : H(-4, 13, 38)), e2 = Flat(earTips.Count > 1 ? earTips[1] : H(-4, -13, 38));
        o.head = new V2(hc.x, hc.y); o.earTop = new V2(hc.x, max(e1.y, e2.y));
        o.paw = Flat(V3.Mix(flPos, frPos, clamp01((frPos.x - flPos.x) / 12 + 0.5f)) + new V3(5, 0, -4));
        o.bones.Add(tail.ToArray());
        o.bones.Add(new[] { Flat(pose.hip), Flat(V3.Mix(pose.hip, pose.chest, 0.5f)), Flat(pose.chest), Flat(neckEnd), Flat(headPos) });
        o.bones.Add(new[] { Flat(headPos), Flat(H(-2, 9, 14)), e1 }); o.bones.Add(new[] { Flat(headPos), Flat(H(-2, -9, 14)), e2 });
        return o;
    }
}
