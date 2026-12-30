using System;
using System.Runtime.InteropServices;
using static M;

enum Act { idle, walk, run, sit, loading, sleep, wake, leftPaw, rightPaw, bothPaws, drag, fall, purr, stretch, meow, roll, play }
enum EyeMode { open = 0, happy = 1, closed = 2, dizzy = 3, fierce = 4 }

static class Acts
{
    public static string Label(this Act a) => Lang.L("move." + a);
    /// Length of one play; null = lasts as long as the situation does.
    public static float? Duration(this Act a)
    {
        switch (a)
        {
            case Act.leftPaw: case Act.rightPaw: return 0.42f;
            case Act.bothPaws: return 0.5f;
            case Act.fall: return 2.6f;
            case Act.purr: return 2;
            case Act.stretch: return 1.3f;
            case Act.wake: return 0.9f;
            case Act.meow: return 1.1f;
            default: return null;
        }
    }
}

/// Joint positions in cat space: x forward, y left, z up. Plain floats only, so the springs can walk over the memory.
[StructLayout(LayoutKind.Sequential)]
struct Pose
{
    public V3 hip, chest, head, fl, fr, hl, hr, tailBase;
    public float headYaw, headPitch, headRoll, earBack, tailUp, tailCurl, tailSide, tailSideCurl, rollX, rollY, lift, hipR, chestR, eyeOpen, mouth, tuck, squash, tailWave, manePuff, melt;

    public static readonly Pose Rest = new Pose {
        hip = new V3(-17, 0, 33), chest = new V3(11, 0, 34), head = new V3(23, 0, 58), fl = new V3(13, 7, 5), fr = new V3(13, -7, 5), hl = new V3(-20, 7.5f, 5), hr = new V3(-20, -7.5f, 5), tailBase = new V3(-11, 0, 7),
        headPitch = 0.24f, tailUp = 0.98f, tailCurl = 0.135f, hipR = 14.5f, chestR = 13.5f, eyeOpen = 1, tailWave = 0.1f, manePuff = 1, melt = 0 };
    static V3 All(float x) => new V3(x, x, x);
    /// How fast each joint follows its target, and how much it swings past (1 = not at all). Loose parts swing most.
    static readonly Pose Speed = new Pose {
        hip = All(1), chest = All(1), head = All(0.82f), fl = All(1.5f), fr = All(1.5f), hl = All(1.5f), hr = All(1.5f), tailBase = All(1),
        headYaw = 0.8f, headPitch = 0.8f, headRoll = 0.7f, earBack = 0.95f, tailUp = 0.55f, tailCurl = 0.42f, tailSide = 0.5f, tailSideCurl = 0.4f,
        rollX = 0.8f, rollY = 0.8f, lift = 1, hipR = 1, chestR = 1, eyeOpen = 2, mouth = 1.4f, tuck = 1.2f, squash = 0.9f, tailWave = 0.6f, manePuff = 1.1f, melt = 0.9f };
    static readonly Pose Calm = new Pose {
        hip = All(0.68f), chest = All(0.68f), head = All(0.55f), fl = All(1), fr = All(1), hl = All(1), hr = All(1), tailBase = All(1),
        headYaw = 0.6f, headPitch = 0.5f, headRoll = 0.5f, earBack = 0.35f, tailUp = 0.75f, tailCurl = 0.7f, tailSide = 0.5f, tailSideCurl = 0.55f,
        rollX = 0.8f, rollY = 1, lift = 0.8f, hipR = 0.6f, chestR = 0.6f, eyeOpen = 1, mouth = 0.7f, tuck = 1, squash = 0.34f, tailWave = 1, manePuff = 0.45f, melt = 0.55f };

    /// Moves `a` towards `goal` as if every joint hung on a spring.
    public static unsafe void Spring(ref Pose a, ref Pose v, Pose goal, float rate, float dt)
    {
        int steps = Math.Max(1, (int)Math.Ceiling(dt * 240)); float h = dt / steps;
        Pose speed = Speed, calm = Calm;
        fixed (Pose* pa = &a, pv = &v)
        {
            float* x = (float*)pa, u = (float*)pv, g = (float*)&goal, s = (float*)&speed, c = (float*)&calm;
            for (int i = 0; i < sizeof(Pose) / 4; i++)
            {
                float w = rate * s[i];
                for (int n = 0; n < steps; n++) { u[i] = (u[i] + w * w * h * (g[i] - x[i])) / (1 + 2 * c[i] * w * h); x[i] += u[i] * h; }
            }
        }
    }
}

/// Turns "what the cat is doing" into a pose, blending smoothly between moves.
sealed class Animator
{
    public Animal animal = Animal.cat;
    public Act act = Act.idle;
    public float t, time;
    public Pose pose = Pose.Rest;
    Pose motion;                    // how fast every joint is moving
    public float turnRate, push;    // set by the follower: turning speed, and speeding up (+) or braking (-)
    public float heading = -2.3f;   // ground angle; 0 = right, -pi/2 = towards the viewer
    public float phase;             // walk cycle
    public float gait = 1.3f;       // cycles per second, set by the follower
    public bool held;               // button still down: keep the paw on the ground
    public float rollAngle, rollSpeed = 5, loudness = 0.7f, wind;
    float blinkAt = 2, twitchAt = 3;
    public Plaything toys = Plaything.yarn, toy = Plaything.yarn;     // what it may play with, and the toy in use
    public float toyTime, toyShow;      // it pops in, and shrinks away when play stops

    bool IsLinePuppy => animal == Animal.maltese || animal == Animal.golden;
    public bool finished => act.Duration() is float d && t >= d;

    public void play(Act a, bool restart = false)
    {
        if (a == act && !restart) return;
        if (act == Act.run && (a == Act.idle || a == Act.walk) || act == Act.roll) motion.squash -= 2.6f;
        else if (a == Act.run) motion.squash -= 1.6f;
        else if (a == Act.sit || a == Act.sleep) motion.squash -= 1.4f;
        else if (a == Act.meow || a == Act.purr) motion.squash += 1.8f;
        else if (a == Act.bothPaws) motion.squash += 2.4f;
        else if (a == Act.stretch || a == Act.wake) motion.squash += 1;
        act = a; t = 0;
        if (a == Act.roll) rollAngle = 0;
        if (a == Act.play) toy = toys.Pick();
    }
    public void seek(float x) { t = x; toyTime = x; toyShow = act == Act.play ? 1 : 0; time = x; phase = x * gait; rollAngle = x * rollSpeed; wind = act == Act.run ? 1 : act == Act.walk ? 0.45f : 0; pose = target(); motion = default; }

    public void step(float dt)
    {
        time += dt;
        wind += ((act == Act.run ? 1 : act == Act.walk || act == Act.drag ? 0.45f : act == Act.fall ? 0.7f : 0) - wind) * (1 - (float)Math.Exp(-7 * dt));
        if (held && (act == Act.leftPaw || act == Act.rightPaw || act == Act.bothPaws) && t > 0.16f) t = 0.16f; else t += dt;
        if (act.Duration() is float d && t > d) t = d;
        if (act == Act.play) toyTime = t;
        toyShow += ((act == Act.play ? 1 : 0) - toyShow) * (1 - (float)Math.Exp(-(act == Act.play ? 9 : 16) * dt));
        phase = frac(phase + gait * dt);
        if (act == Act.roll) rollAngle += rollSpeed * dt;
        if (time > blinkAt + 0.16f) blinkAt = time + (float)random(1.8, 4.5);
        if (time > twitchAt + 0.25f) twitchAt = time + (float)random(2.5, 6);
        float rate = 19;
        switch (act)
        {
            case Act.leftPaw: case Act.rightPaw: case Act.bothPaws: rate = 46; break;
            case Act.walk: case Act.run: case Act.drag: case Act.roll: rate = 34; break;
            case Act.sleep: case Act.sit: case Act.loading: rate = 11; break;
            case Act.play: rate = 24; break;
        }
        if (act != Act.roll && abs(pose.rollY) > PI) { pose.rollY = wrapAngle(pose.rollY); motion.rollY = 0; }
        var goal = target();
        Pose.Spring(ref pose, ref motion, goal, rate, min(dt, 0.05f));
        if (act == Act.roll) { pose.rollY = goal.rollY; motion.rollY = 0; }
        pose.squash = clamp(pose.squash, -0.22f, 0.2f); pose.eyeOpen = clamp01(pose.eyeOpen); pose.mouth = max(0, pose.mouth); pose.tuck = clamp01(pose.tuck);
        pose.manePuff = clamp(pose.manePuff, 0.75f, 1.4f); pose.melt = clamp01(pose.melt);
        pose.earBack = clamp(pose.earBack, -0.15f, 1);
        if (act != Act.roll) { pose.tailUp = max(-0.35f, pose.tailUp); pose.tailCurl = max(-0.12f, pose.tailCurl); }
    }

    public EyeMode eyes
    {
        get
        {
            switch (act)
            {
                case Act.sleep: return t > 0.8f ? EyeMode.closed : EyeMode.open;
                case Act.purr: case Act.meow: return EyeMode.happy;
                case Act.walk: return animal == Animal.tiger ? EyeMode.fierce : EyeMode.open;
                case Act.sit:
                    if (animal == Animal.lion) { float u = time % 7.5f; if (u > 5.8f && u < 7.05f) return EyeMode.closed; }
                    return EyeMode.open;
                case Act.play:
                    if (IsLinePuppy) return (t % 4.0f) > 2.2f ? EyeMode.happy : EyeMode.open;
                    if (animal == Animal.tiger && toy == Plaything.fish && (t % 6.4f) < 2.2f) return EyeMode.happy;
                    return toy.Happy(t) ? EyeMode.happy : (animal == Animal.tiger && toy == Plaything.mouse && (t % 5.6f) < 2.8f ? EyeMode.fierce : EyeMode.open);
                case Act.fall: return EyeMode.dizzy;
                case Act.wake: return t < 0.55f ? EyeMode.closed : EyeMode.open;
                case Act.stretch: return t > 0.35f && t < 0.95f ? (IsLinePuppy ? EyeMode.happy : EyeMode.closed) : EyeMode.open;
                default: return EyeMode.open;
            }
        }
    }
    /// Extra turn on top of the heading (spinning, turning while purring).
    public float spin
    {
        get
        {
            switch (act)
            {
                case Act.purr:
                    if (animal == Animal.tiger) return 0;
                    if (animal == Animal.lion) return sin(t * 2.5f) * 0.22f;
                    if (IsLinePuppy) return sin(t * 14f) * 0.20f;
                    return smooth(t / 2) * 2 * PI;
                case Act.fall: return smooth(t / 0.8f) * 4 * PI;
                case Act.play:
                    if (animal == Animal.lion && toy == Plaything.yarn) { float u = t % 5.0f; if (u > 2.4f && u < 4.5f) return smooth((u - 2.4f) / 2.1f) * 2 * PI; }
                    return 0;
                default: return 0;
            }
        }
    }
    float viewSide => cos(heading) <= 0 ? 1 : -1;

    V3 foot(float p, float amp, float lift)
    {
        p = frac(p);
        if (p < 0.55f) return new V3(amp * (1 - 2 * p / 0.55f), 0, 0);
        float q = (p - 0.55f) / 0.45f;
        return new V3(amp * (-1 + 2 * smooth(q)), 0, lift * sin(PI * q));
    }

    Pose target()
    {
        if (IsLinePuppy) return linePuppyTarget();
        var p = Pose.Rest;
        float breathe = sin(time * 2.4f);
        switch (act)
        {
            case Act.idle: case Act.purr: case Act.meow: case Act.leftPaw: case Act.rightPaw: case Act.bothPaws:
                p.head.z += breathe * 0.7f; p.chest.z += breathe * 0.4f;
                p.tailUp += sin(time * 1.7f) * 0.14f; p.tailCurl += sin(time * 1.7f - 0.9f) * 0.1f; p.tailSide = sin(time * 1.1f) * 0.3f;
                break;
            case Act.walk: walk(ref p); break;
            case Act.run: run(ref p); break;
            case Act.sit: sit(ref p); break;
            case Act.play: toy.Pose(ref p, t, animal); break;
            case Act.loading:
                sit(ref p);
                p.headRoll = sin(time * 2.6f) * 0.2f; p.head.y = -sin(time * 2.6f) * 2.5f;
                break;
            case Act.sleep:
                if (t < 0.45f) sit(ref p); else sleepPose(ref p);
                break;
            case Act.wake:
                if (t < 0.12f) loaf(ref p); else if (t < 0.65f) bow(ref p);
                break;
            case Act.stretch:
                if (t < 1.1f)
                {
                    bow(ref p); p.tailUp += sin(time * 6) * 0.1f;
                    if (animal == Animal.tiger) { p.fl.x += 5; p.fr.x += 5; p.chest.z -= 2; }
                    if (animal == Animal.lion) { p.manePuff = 1.12f; p.mouth = sin(clamp01((t - 0.2f) / 0.7f) * PI) * 0.8f; }
                }
                break;
            case Act.drag:
                walk(ref p);
                V3 hl = p.hl, hr = p.hr;
                bow(ref p);
                p.hl = hl; p.hr = hr;
                p.hip = new V3(-13, 0, 35); p.chest = new V3(15, 0, 24); p.head = new V3(25, 0, 41);
                p.fl = new V3(32, 5, 7); p.fr = new V3(32, -5, 7);
                break;
            case Act.roll:
                p.hip = new V3(-6, 0, 21); p.chest = new V3(6, 0, 23); p.head = new V3(9, 0, 27); p.hipR = 18.5f; p.chestR = 18;
                p.fl = new V3(12, 5, 11); p.fr = new V3(12, -5, 11); p.hl = new V3(3, 7, 7); p.hr = new V3(3, -7, 7);
                p.headPitch = -0.7f; p.earBack = 0.8f; p.tuck = 1; p.tailBase = new V3(-13, 0, -4); p.tailUp = -1.2f; p.tailCurl = 0.62f; p.tailWave = 0;
                p.rollY = rollAngle;
                break;
            case Act.fall:
                p.tailUp = 0.5f;
                if (animal == Animal.lion) p.manePuff = 1.26f;
                if (t < 0.8f) { run(ref p); p.head.z += 4; }
                else if (t < 2.15f)
                {
                    float k = sin(time * 9) * 1.5f;
                    p.rollX = PI * 0.9f; p.lift = 2;
                    p.hip = new V3(-16, 0, 33); p.chest = new V3(12, 0, 34); p.head = new V3(34, 0, 37); p.headPitch = -0.85f; p.headYaw = 0.35f * viewSide;
                    p.fl = new V3(14 + k, 8, 1); p.fr = new V3(10 - k, -8, 1); p.hl = new V3(-20 - k, 8, 1); p.hr = new V3(-16 + k, -8, 1);
                    if (animal == Animal.tiger) { p.tailUp = -0.3f; p.tailCurl = 0.28f; p.tailSide = 0.5f; } else { p.tailUp = 0; p.tailCurl = 0.02f; }
                }
                else { loaf(ref p); p.head.z += 8; }
                break;
        }

        switch (act)
        {
            case Act.leftPaw: case Act.rightPaw: case Act.bothPaws:
                bool both = act == Act.bothPaws; float hit = animal == Animal.tiger ? 0.09f : 0.07f;
                if (t < hit)
                {
                    var up = animal == Animal.tiger ? new V3(23, 0, 38) : (animal == Animal.lion ? new V3(24, 0, 34) : new V3(25, 0, 32));
                    p.squash = animal == Animal.tiger ? 0.10f : 0.07f;
                    if (animal == Animal.lion) p.manePuff = 1.12f;
                    if (both) { p.lift = 9; p.fl = up + new V3(4, 6, -6); p.fr = up + new V3(4, -6, -6); p.chest.z += 6; p.head += new V3(0, 0, 5); }
                    else
                    {
                        p.chest += new V3(0, 0, 4); p.head += new V3(-2, 0, 4);
                        if (act == Act.leftPaw) p.fl = up + new V3(0, 7, 0); else p.fr = up + new V3(0, -7, 0);
                    }
                }
                else if (t < 0.3f)
                {
                    p.chest = new V3(16, 0, animal == Animal.tiger ? 23 : 26); p.head = new V3(28, 0, animal == Animal.tiger ? 43 : 45); p.headPitch = 0.05f;
                    float reachX = animal == Animal.tiger ? 36 : (animal == Animal.lion ? 34 : 32);
                    if (both || act == Act.leftPaw) p.fl = new V3(reachX, animal == Animal.tiger ? 2 : 4, 4.5f);
                    if (both || act == Act.rightPaw) p.fr = new V3(reachX, animal == Animal.tiger ? -2 : -4, 4.5f);
                    p.tailUp = 1.4f; p.squash = both ? -0.14f : (animal == Animal.tiger ? -0.12f : -0.07f);
                    if (animal == Animal.lion) p.manePuff = 1.08f;
                }
                break;
            case Act.meow:
                float k = smooth(t / 0.12f) * (1 - smooth((t - 0.8f) / 0.25f));
                if (animal == Animal.tiger)
                {
                    float windup = t < 0.14f ? sin(t / 0.14f * PI) : 0;
                    p.chest.z -= 5 * windup; p.squash = 0.08f * k; p.headPitch = 0.22f + 0.34f * k; p.head.z += 4 * k; p.mouth = k; p.earBack = 0.45f * k; p.tailUp = 0.8f + 0.25f * k;
                }
                else if (animal == Animal.lion)
                {
                    p.manePuff = 1.0f + 0.24f * k; p.squash = 0.09f * k; p.headPitch = 0.22f + 0.32f * k; p.head.z += 4.5f * k; p.mouth = k; p.earBack = 0.28f * k; p.tailUp = 0.72f + 0.22f * k;
                }
                else { p.squash = 0.07f * k; p.headPitch = 0.24f + 0.3f * k; p.head.z += 3 * k; p.mouth = k; p.earBack = 0.35f * k; }
                break;
            case Act.purr:
                if (animal == Animal.tiger)
                {
                    p.chest.z -= 3; p.head.z -= 2; p.headRoll = sin(time * 7.5f) * 0.24f; p.headYaw = sin(time * 7.5f) * 0.32f; p.headPitch = 0.14f;
                    p.tailUp = 0.75f; p.tailSide = sin(time * 5.0f) * 0.5f;
                    p.fl += foot(phase, 3, 3.5f); p.fr += foot(phase + 0.5f, 3, 3.5f);
                }
                else if (animal == Animal.lion)
                {
                    p.headRoll = sin(time * 5.5f) * 0.22f; p.headYaw = sin(time * 5.5f) * 0.26f; p.headPitch = 0.18f;
                    p.manePuff = 1.08f + 0.05f * sin(time * 11); p.tailSide = sin(time * 3.8f) * 0.55f;
                }
                else
                {
                    p.head.y = sin(time * 40) * 0.5f; p.hip.y = -sin(time * 40) * 0.5f; p.headPitch = 0.22f;
                    p.fl += foot(phase, 3, 4); p.hr += foot(phase, 3, 4); p.fr += foot(phase + 0.5f, 3, 4); p.hl += foot(phase + 0.5f, 3, 4);
                }
                break;
        }

        float look = wrapAngle(-PI / 2 - heading);
        switch (act)
        {
            case Act.sit: case Act.loading: case Act.sleep: p.headYaw = max(-0.5f, min(0.5f, look)); p.tailSide *= viewSide; p.tailSideCurl *= viewSide; break;
            case Act.idle: p.headYaw = max(-0.25f, min(0.25f, look)); break;
        }
        if (act == Act.idle || act == Act.walk || act == Act.run)
        {
            float lean = push * 6, bend = max(-1, min(1, turnRate * 0.09f));
            p.chest.x -= lean * 0.4f; p.head.x -= lean; p.head.z -= abs(lean) * 0.3f; p.hip.z -= max(0, -lean) * 0.6f; p.earBack += max(0, push) * 0.5f;
            p.tailUp -= push * 0.12f; p.tailSide -= bend * 0.8f; p.tailSideCurl -= bend * 0.05f;
            p.headYaw += bend * 0.35f; p.headRoll -= bend * 0.16f; p.head.y += bend * 3; p.hip.y -= bend * 2;
        }
        if (act == Act.idle || act == Act.sit || act == Act.walk || act == Act.loading || act == Act.play)
        {
            if (time > blinkAt) p.eyeOpen = 0;
            if (time > twitchAt) p.earBack += 0.3f;
        }
        return p;
    }

    void walk(ref Pose p)
    {
        float w = phase * 2 * PI;
        if (animal == Animal.tiger)
        {
            const float a = 12;
            p.hip = new V3(-19, 0, 27); p.chest = new V3(12, 0, 22); p.head = new V3(28, 0, 38);
            p.headPitch = -0.14f; p.earBack = 0.22f;
            p.fl = new V3(16, 7.5f, 5) + foot(phase, a, 6); p.hr = new V3(-20, -8, 5) + foot(phase + 0.08f, a, 5.5f);
            p.fr = new V3(16, -7.5f, 5) + foot(phase + 0.5f, a, 6); p.hl = new V3(-20, 8, 5) + foot(phase + 0.58f, a, 5.5f);
            float b = sin(w * 2) * 1.1f; p.hip.z += b; p.chest.z -= b * 0.5f; p.head.z -= b * 0.3f;
            p.hip.y = sin(w) * 1.6f; p.chest.y = -sin(w) * 1.2f;
            p.tailBase = new V3(-13, 0, 3); p.tailUp = -0.12f + sin(w * 2) * 0.05f; p.tailSide = sin(w) * 0.42f; p.tailCurl = 0.12f; p.tailWave = 0.18f;
            return;
        }
        if (animal == Animal.lion)
        {
            const float a = 11.5f;
            p.hip = new V3(-17, 0, 34); p.chest = new V3(12, 0, 38); p.head = new V3(23, 0, 64);
            p.headPitch = 0.22f; p.manePuff = 1.03f;
            p.fl = new V3(14, 7.5f, 5) + foot(phase, a, 7.5f); p.hr = new V3(-20, -8, 5) + foot(phase + 0.08f, a, 6.5f);
            p.fr = new V3(14, -7.5f, 5) + foot(phase + 0.5f, a, 7.5f); p.hl = new V3(-20, 8, 5) + foot(phase + 0.58f, a, 6.5f);
            float b = sin(w * 2) * 1.4f; p.hip.z += b; p.chest.z -= b * 0.4f; p.head.z -= b * 0.35f;
            p.hip.y = sin(w) * 1.0f; p.chest.y = -sin(w) * 0.8f; p.headRoll = sin(w) * 0.035f;
            p.tailBase = new V3(-12, 0, 6); p.tailUp = 0.18f + sin(w * 2) * 0.06f; p.tailSide = sin(w) * 0.45f; p.tailCurl = 0.16f; p.tailWave = 0.15f;
            return;
        }
        const float amp = 11;
        p.fl += foot(phase, amp, 8); p.hr += foot(phase + 0.08f, amp, 7); p.fr += foot(phase + 0.5f, amp, 8); p.hl += foot(phase + 0.58f, amp, 7);
        float bob = sin(w * 2) * 1.6f;
        p.hip.z += bob; p.chest.z -= bob * 0.6f; p.head.z -= bob * 0.5f; p.head.x += sin(w * 2 + 0.6f) * 0.9f;
        p.hip.y = sin(w) * 1.2f; p.chest.y = -sin(w) * 1;
        p.tailUp = 0.95f + sin(w * 2) * 0.07f; p.tailSide = sin(w) * 0.32f; p.tailCurl = 0.15f; p.tailWave = 0.14f; p.squash = sin(w * 2 + 0.5f) * 0.022f; p.headRoll = sin(w) * 0.045f;
    }
    void run(ref Pose p)
    {
        float w = phase * 2 * PI, s = sin(w), c = cos(w);
        p.hip = new V3(-18 - s * 4, 0, 29 + c * 4); p.chest = new V3(12 + s * 4, 0, 30 - c * 3); p.head = new V3(27 + s * 3, 0, 50 - c * 2.5f);
        p.lift = max(0, s) * (animal == Animal.tiger ? 9.5f : 7f);
        p.fl = new V3(14 + s * 20, 6, 5 + max(0, c) * 9); p.fr = new V3(14 + sin(w - 0.5f) * 20, -6, 5 + max(0, cos(w - 0.5f)) * 9);
        p.hl = new V3(-17 - s * 19, 6.5f, 5 + max(0, -c) * 7); p.hr = new V3(-17 - sin(w - 0.4f) * 19, -6.5f, 5 + max(0, -cos(w - 0.4f)) * 7);
        p.squash = s * (animal == Animal.tiger ? 0.07f : 0.05f); p.tailUp = (animal == Animal.tiger ? 0.35f : 0.6f) + c * 0.2f; p.tailCurl = 0.07f + s * 0.05f; p.tailWave = 0.16f; p.earBack = animal == Animal.tiger ? 0.46f : 0.35f; p.hipR = 13.5f; p.chestR = 12.5f;
        if (animal == Animal.lion) { p.head.z += 4; p.manePuff = 1.07f; }
    }
    void sit(ref Pose p)
    {
        float b = sin(time * 2.1f);
        if (animal == Animal.lion)
        {
            p.hip = new V3(-14, 0, 17); p.chest = new V3(10, 0, 28 + b * 0.5f); p.head = new V3(17, 0, 55 + b * 0.8f); p.hipR = 17.5f + b * 0.2f; p.chestR = 15.2f;
            p.fl = new V3(30, 6.5f, 5); p.fr = new V3(30, -6.5f, 5); p.hl = new V3(-6, 12, 5); p.hr = new V3(-6, -12, 5);
            p.tailBase = new V3(-13, 0, -6); p.tailUp = -0.05f; p.tailCurl = 0.08f + max(0, sin(time * 1.1f)) * 0.07f;
            p.tailSide = 0.92f + sin(time * 0.8f) * 0.14f; p.tailSideCurl = 0.30f + sin(time * 0.8f - 0.8f) * 0.08f; p.tailWave = 0;
            float u = time % 7.5f;
            if (u > 5.8f && u < 7.05f) { float yk = sin((u - 5.8f) / 1.25f * PI); p.mouth = yk * 0.92f; p.headPitch = 0.18f + 0.18f * yk; p.manePuff = 1.0f + 0.08f * yk; }
            return;
        }
        if (animal == Animal.tiger)
        {
            p.hip = new V3(-10, 0, 18); p.chest = new V3(6, 0, 35 + b * 0.5f); p.head = new V3(12, 0, 58 + b * 0.8f); p.hipR = 18.0f + b * 0.2f; p.chestR = 15.2f;
            p.fl = new V3(16, 6.5f, 5); p.fr = new V3(16, -6.5f, 5); p.hl = new V3(4, 12, 5); p.hr = new V3(4, -12, 5);
            p.tailBase = new V3(-13, 0, -9); p.tailUp = -0.06f; p.tailCurl = 0.10f + max(0, sin(time * 1.6f)) * 0.12f;
            p.tailSide = 0.90f + sin(time * 1.1f) * 0.18f; p.tailSideCurl = 0.26f + sin(time * 1.1f - 0.8f) * 0.10f; p.tailWave = 0;
            return;
        }
        p.hip = new V3(-8, 0, 17); p.chest = new V3(4, 0, 38 + b * 0.5f); p.head = new V3(9, 0, 63 + b * 0.8f); p.hipR = 18.5f + b * 0.2f; p.chestR = 14.5f;
        p.fl = new V3(12, 5, 5); p.fr = new V3(12, -5, 5); p.hl = new V3(5, 11, 5); p.hr = new V3(5, -11, 5);
        p.tailBase = new V3(-13, 0, -10); p.tailUp = -0.1f; p.tailCurl = 0.07f + max(0, sin(time * 1.3f)) * 0.09f;
        p.tailSide = 0.85f + sin(time * 0.9f) * 0.12f; p.tailSideCurl = 0.25f + sin(time * 0.9f - 0.8f) * 0.07f; p.tailWave = 0;
    }
    void sleepPose(ref Pose p)
    {
        float b = sin(time * 1.5f);
        if (animal == Animal.tiger)
        {
            p.rollX = PI * 0.72f; p.lift = 2;
            p.hip = new V3(-14, 0, 26 + b * 0.6f); p.chest = new V3(10, 0, 26 + b * 0.5f); p.head = new V3(26, 2, 28 + b * 0.5f);
            p.hipR = 17.0f + b * 0.4f; p.chestR = 15.0f; p.headPitch = -0.35f; p.headRoll = 0.2f;
            p.fl = new V3(16, 10, 6); p.fr = new V3(14, -9, 10); p.hl = new V3(-18, 10, 6); p.hr = new V3(-15, -9, 10);
            p.tailBase = new V3(-13, 0, -4); p.tailUp = -0.1f; p.tailCurl = 0.14f; p.tailSide = 0.65f; p.tailSideCurl = 0.28f; p.tailWave = 0;
            return;
        }
        if (animal == Animal.lion)
        {
            p.hip = new V3(-14, 0, 15 + b * 0.5f); p.chest = new V3(8, 0, 15); p.head = new V3(22, 0, 21 + b * 0.5f);
            p.hipR = 17.5f + b * 0.5f; p.chestR = 15.0f; p.headPitch = -0.10f; p.headRoll = 0.10f; p.manePuff = 1.05f;
            p.fl = new V3(29, 7, 5); p.fr = new V3(29, -7, 5); p.hl = new V3(-8, 12, 5); p.hr = new V3(-8, -12, 5);
            p.tailBase = new V3(-13, 0, -8); p.tailUp = 0; p.tailCurl = 0.02f; p.tailSide = 1; p.tailSideCurl = 0.42f; p.tailWave = 0;
            return;
        }
        loaf(ref p);
    }

    // Standalone Line Puppy animation controller: balanced hybrid of natural four-legged puppy poses and bipedal meme moves.
    Pose linePuppyTarget()
    {
        var p = Pose.Rest;
        float breathe = sin(time * 2.8f), w = phase * 2 * PI;

        // Base chubby short-legged four-legged puppy stance
        p.hip = new V3(-13, 0, 26); p.chest = new V3(10, 0, 27); p.head = new V3(21, 0, 46);
        p.hipR = 13.8f; p.chestR = 13.2f;
        p.fl = new V3(14, 8.6f, 4.0f); p.fr = new V3(14, -8.6f, 4.0f);
        p.hl = new V3(-14, 8.8f, 4.0f); p.hr = new V3(-14, -8.8f, 4.0f);
        p.tailBase = new V3(-13, 0, 5); p.tailUp = 0.65f; p.tailCurl = 0.18f; p.tailSide = sin(time * 7.0f) * 0.62f; p.tailWave = 0.28f;
        p.headPitch = 0.08f; p.headRoll = 0;

        void StandUp(ref Pose q)
        {
            q.hip = new V3(-2, 0, 22); q.chest = new V3(2, 0, 39); q.head = new V3(5, 0, 62);
            q.hipR = 14.8f; q.chestR = 13.0f;
            q.fl = new V3(6, 23, 27); q.fr = new V3(6, -23, 27);
            q.hl = new V3(0, 10.5f, 4); q.hr = new V3(0, -10.5f, 4);
            q.tailBase = new V3(-13, 0, -2); q.tailUp = 0.28f; q.tailCurl = 0.15f;
        }

        switch (act)
        {
            case Act.idle:
                p.chest.z += breathe * 0.7f; p.head.z += breathe * 1.0f; p.squash = breathe * 0.025f;
                p.headRoll = (animal == Animal.maltese ? 0.10f : -0.06f) + sin(time * 1.7f) * 0.06f;
                p.earBack = 0.10f + max(0, sin(time * 2.8f)) * 0.12f;
                p.tailSide = sin(time * 7.5f) * 0.68f;
                break;

            case Act.walk:
            {
                float s = sin(w), c = cos(w);
                p.hip = new V3(-13, s * 3.2f, 26 + abs(s) * 2.4f);
                p.chest = new V3(10, -s * 1.8f, 27 + abs(c) * 2.2f);
                p.head = new V3(22, -s * 2.2f, 46 + abs(c) * 2.5f);
                p.lift = abs(s) * 3.2f; p.rollX = s * 0.12f; p.headRoll = -s * 0.14f; p.headPitch = 0.08f;
                p.fl = new V3(14 + s * 13, 8.6f, 4.0f + max(0, c) * 9.5f);
                p.fr = new V3(14 - s * 13, -8.6f, 4.0f + max(0, -c) * 9.5f);
                p.hl = new V3(-14 - s * 12, 8.8f, 4.0f + max(0, -c) * 9.0f);
                p.hr = new V3(-14 + s * 12, -8.8f, 4.0f + max(0, c) * 9.0f);
                p.earBack = 0.24f + abs(s) * 0.34f;
                p.tailUp = 0.85f; p.tailSide = sin(w * 2) * 0.85f; p.tailWave = 0.45f;
                break;
            }
            case Act.run:
            {
                StandUp(ref p);
                float s = sin(w * 1.25f), c = cos(w * 1.25f);
                p.hip = new V3(-5, s * 2.5f, 24); p.chest = new V3(6, -s * 1.8f, 40); p.head = new V3(12, -s * 2.2f, 61);
                p.lift = abs(s) * 8.0f; p.squash = s * 0.06f; p.rollX = s * 0.18f; p.headRoll = -s * 0.14f; p.headPitch = 0.14f;
                p.hl = new V3(s * 18, 10.5f, 4 + max(0, c) * 12); p.hr = new V3(-s * 18, -10.5f, 4 + max(0, -c) * 12);
                p.fl = new V3(12 - s * 12, 27, 47 + c * 8); p.fr = new V3(12 + s * 12, -27, 47 - c * 8);
                p.mouth = 0.62f; p.earBack = 0.68f + abs(s) * 0.25f;
                p.tailUp = 0.85f; p.tailSide = sin(w * 3) * 0.9f; p.tailWave = 0.55f;
                break;
            }
            case Act.sit:
            {
                float b = sin(time * 2.2f);
                p.hip = new V3(-5, 0, 16); p.chest = new V3(3, 0, 34 + b * 0.5f); p.head = new V3(7, 0, 56 + b * 0.7f);
                p.hipR = 17.5f + b * 0.2f; p.chestR = 13.8f;
                p.fl = new V3(16, 8.0f, 5); p.fr = new V3(16, -8.0f, 5); p.hl = new V3(1, 13.5f, 4); p.hr = new V3(1, -13.5f, 4);
                p.headRoll = (animal == Animal.maltese ? 0.14f : -0.08f) + sin(time * 1.4f) * 0.05f;
                p.tailBase = new V3(-12, 0, -5); p.tailUp = animal == Animal.maltese ? 0.28f : -0.10f;
                p.tailSide = 0.90f + sin(time * 7.0f) * 0.25f; p.tailCurl = 0.15f; p.tailWave = 0.30f;
                break;
            }
            case Act.loading:
            {
                float r = sin(time * 5.2f);
                p.hip = new V3(-5, 0, 16); p.chest = new V3(3, 0, 34); p.head = new V3(7, -r * 2.4f, 56);
                p.hipR = 17.2f; p.chestR = 13.8f;
                p.fl = new V3(22, 13, 22 + max(0, r) * 12); p.fr = new V3(22, -13, 22 + max(0, -r) * 12);
                p.hl = new V3(1, 13.5f, 4); p.hr = new V3(1, -13.5f, 4);
                p.headRoll = r * 0.22f; p.earBack = 0.22f + abs(r) * 0.25f;
                p.tailBase = new V3(-12, 0, -5); p.tailUp = 0.25f; p.tailSide = 0.85f + r * 0.35f;
                break;
            }
            case Act.sleep:
            {
                float b = sin(time * 1.6f);
                if (t < 0.4f)
                {
                    p.hip = new V3(-10, 0, 17); p.chest = new V3(7, 0, 18); p.head = new V3(17, 0, 30);
                    p.fl = new V3(16, 9, 4.5f); p.fr = new V3(16, -9, 4.5f); p.hl = new V3(-11, 10, 4.5f); p.hr = new V3(-11, -10, 4.5f);
                }
                else
                {
                    p.hip = new V3(-10, 0, 14 + b * 0.5f); p.chest = new V3(6, 0, 14); p.head = new V3(16, 2, 21 + b * 0.5f);
                    p.hipR = 17.5f + b * 0.4f; p.chestR = 15.2f; p.melt = 0.34f; p.headRoll = 0.12f; p.earBack = 0.42f;
                    p.fl = new V3(24, 12, 4); p.fr = new V3(24, -12, 4); p.hl = new V3(-11, 13, 4); p.hr = new V3(-11, -13, 4);
                    p.tailBase = new V3(-12, 0, -5); p.tailUp = -0.08f; p.tailSide = 0.92f; p.tailCurl = 0.10f; p.tailWave = 0;
                }
                break;
            }
            case Act.wake:
                if (t < 0.26f)
                {
                    p.hip = new V3(-10, 0, 15); p.chest = new V3(6, 0, 16); p.head = new V3(16, 0, 26); p.melt = 0.25f;
                    p.fl = new V3(20, 11, 4.5f); p.fr = new V3(20, -11, 4.5f);
                }
                else if (t < 0.66f)
                {
                    float k = sin((t - 0.26f) / 0.40f * PI);
                    p.hip = new V3(-12, 0, 20 + 11 * k); p.chest = new V3(10, 0, 22 - 6 * k); p.head = new V3(21, 0, 42 - 9 * k);
                    p.fl = new V3(13 + 12 * k, 8.2f, 4.5f); p.fr = new V3(13 + 12 * k, -8.2f, 4.5f);
                    p.headPitch = 0.24f * k; p.mouth = 0.72f * k; p.earBack = 0.35f * k;
                }
                else
                {
                    p.headRoll = sin(time * 28) * 0.28f; p.rollX = sin(time * 24) * 0.14f; p.earBack = 0.65f;
                    p.tailUp = 0.85f; p.tailSide = sin(time * 22) * 0.8f;
                }
                break;

            case Act.stretch:
            {
                float k = sin(clamp01(t / 1.1f) * PI);
                p.hip = new V3(-14 - 2 * k, 0, 26 + 13 * k);
                p.chest = new V3(10 + 5 * k, 0, 27 - 10 * k);
                p.head = new V3(21 + 6 * k, 0, 46 - 12 * k);
                p.headPitch = 0.28f * k; p.mouth = 0.82f * k; p.earBack = 0.36f * k;
                p.fl = new V3(14 + 17 * k, 8.6f, 4.0f); p.fr = new V3(14 + 17 * k, -8.6f, 4.0f);
                p.hl = new V3(-15, 8.8f, 4.0f); p.hr = new V3(-15, -8.8f, 4.0f);
                p.tailUp = 0.95f + 0.35f * k; p.tailSide = sin(time * 16) * 0.75f * k;
                break;
            }
            case Act.leftPaw: case Act.rightPaw: case Act.bothPaws:
            {
                StandUp(ref p);
                bool both = act == Act.bothPaws; const float hit = 0.08f;
                if (t < hit)
                {
                    p.squash = 0.09f; p.lift = both ? 10 : 3; p.chest.z += 3; p.head.z += 4; p.earBack = 0.45f;
                    if (both) { p.fl = new V3(12, 26, 52); p.fr = new V3(12, -26, 52); }
                    else if (act == Act.leftPaw) { p.fl = new V3(12, 27, 48); p.fr = new V3(-2, -23, 25); p.headRoll = -0.14f; }
                    else { p.fr = new V3(12, -27, 48); p.fl = new V3(-2, 23, 25); p.headRoll = 0.14f; }
                }
                else if (t < 0.32f)
                {
                    p.hip = new V3(-4, 0, 22); p.chest = new V3(7, 0, 37); p.head = new V3(11, 0, 59);
                    p.squash = both ? -0.12f : -0.07f; p.headPitch = 0.05f; p.earBack = 0.32f;
                    if (both) { p.fl = new V3(36, 13, 30); p.fr = new V3(36, -13, 30); p.mouth = 0.55f; }
                    else if (act == Act.leftPaw) { p.fl = new V3(39, 10, 36); p.fr = new V3(-8, -23, 24); p.headRoll = 0.12f; p.headYaw = 0.12f; p.hl = new V3(8, 10.5f, 4); p.hr = new V3(-10, -10.5f, 4); }
                    else { p.fr = new V3(39, -10, 36); p.fl = new V3(-8, 23, 24); p.headRoll = -0.12f; p.headYaw = -0.12f; p.hr = new V3(8, -10.5f, 4); p.hl = new V3(-10, 10.5f, 4); }
                    p.tailUp = 0.95f; p.tailSide = sin(time * 22) * 0.7f;
                }
                break;
            }
            case Act.drag:
            {
                StandUp(ref p);
                float s = sin(w * 1.4f), c = cos(w * 1.4f);
                p.hip = new V3(-10, s * 1.8f, 22); p.chest = new V3(-4, -s * 1.2f, 38); p.head = new V3(-2, 0, 59);
                p.headPitch = 0.22f; p.headRoll = s * 0.10f; p.earBack = 0.55f; p.mouth = 0.35f;
                p.fl = new V3(34, 11, 31); p.fr = new V3(34, -11, 31);
                p.hl = new V3(2 + s * 12, 10.5f, 4 + max(0, c) * 7); p.hr = new V3(2 - s * 12, -10.5f, 4 + max(0, -c) * 7);
                p.tailUp = 0.75f; p.tailSide = sin(w * 3) * 0.6f;
                break;
            }
            case Act.roll:
                p.hip = new V3(-7, 0, 22); p.chest = new V3(6, 0, 24); p.head = new V3(12, 0, 32);
                p.hipR = 16.5f; p.chestR = 16.0f;
                p.fl = new V3(12, 11, 12); p.fr = new V3(12, -11, 12); p.hl = new V3(-8, 11, 10); p.hr = new V3(-8, -11, 10);
                p.earBack = 0.85f; p.tuck = 0.8f; p.rollY = rollAngle; p.mouth = 0.45f;
                break;

            case Act.meow:
            {
                StandUp(ref p);
                float k = smooth(t / 0.12f) * (1 - smooth((t - 0.8f) / 0.25f)), hop = sin(clamp01(t / 0.45f) * PI);
                p.lift = 10.0f * hop; p.squash = 0.10f * k;
                p.headPitch = 0.10f + 0.26f * k; p.head.z += 3 * k; p.mouth = k; p.earBack = 0.55f * k;
                p.fl = new V3(10, 27, 36 + 22 * k); p.fr = new V3(10, -27, 36 + 22 * k);
                p.tailUp = 1.05f; p.tailSide = sin(time * 24) * 0.85f;
                break;
            }
            case Act.purr:
            {
                StandUp(ref p);
                float sw = sin(time * 12);
                p.hip = new V3(-3, sw * 2.5f, 21); p.chest = new V3(3, -sw * 2.0f, 38); p.head = new V3(6, -sw * 2.5f, 60);
                p.hipR = 16.0f; p.chestR = 13.5f;
                p.fl = new V3(14, 26, 46 + sw * 9.0f); p.fr = new V3(14, -26, 46 - sw * 9.0f);
                p.hl = new V3(1, 11, 4); p.hr = new V3(1, -11, 4);
                p.headRoll = sw * 0.24f; p.headPitch = 0.15f; p.mouth = 0.65f; p.earBack = 0.48f + abs(sw) * 0.22f;
                p.tailUp = 0.95f; p.tailSide = sin(time * 20) * 0.85f; p.tailWave = 0.45f;
                break;
            }
            case Act.fall:
                if (t < 0.65f)
                {
                    StandUp(ref p);
                    float s = sin(w * 2);
                    p.lift = 6; p.fl = new V3(8, 28, 48); p.fr = new V3(8, -28, 48); p.earBack = 0.85f; p.headRoll = s * 0.3f;
                }
                else if (t < 2.25f)
                {
                    p.hip = new V3(-10, 0, 14); p.chest = new V3(7, 0, 14); p.head = new V3(18, 0, 20);
                    p.hipR = 18.5f; p.chestR = 16.5f; p.melt = 0.88f; p.earBack = 0.60f; p.headPitch = -0.04f;
                    p.fl = new V3(26, 18, 4); p.fr = new V3(26, -18, 4); p.hl = new V3(-14, 15, 4); p.hr = new V3(-14, -15, 4);
                    p.tailUp = 0.05f; p.tailSide = 0.35f;
                }
                else
                {
                    p.hip = new V3(-10, 0, 18); p.chest = new V3(8, 0, 20); p.head = new V3(18, 0, 36); p.melt = 0.14f;
                    p.fl = new V3(15, 9, 4.5f); p.fr = new V3(15, -9, 4.5f);
                }
                break;

            case Act.play:
            {
                float u = t % 4.0f;
                if (u < 2.2f)
                {
                    float chomp = sin(t * 14);
                    p.hip = new V3(-13, 0, 31); p.chest = new V3(10, 0, 22); p.head = new V3(22, chomp * 2.5f, 40);
                    p.headPitch = -0.22f; p.headRoll = chomp * 0.18f; p.mouth = 0.45f + abs(chomp) * 0.35f;
                    p.fl = new V3(30, 9.0f, 6 + max(0, chomp) * 11); p.fr = new V3(30, -9.0f, 6 + max(0, -chomp) * 11);
                    p.hl = new V3(-14, 8.8f, 4.0f); p.hr = new V3(-14, -8.8f, 4.0f);
                    p.earBack = 0.32f + abs(chomp) * 0.24f; p.tailUp = 0.95f; p.tailSide = sin(t * 18) * 0.85f;
                }
                else
                {
                    StandUp(ref p);
                    float q = (u - 2.2f) / 1.8f, hop = abs(sin(q * 2 * PI));
                    p.lift = hop * 12; p.squash = (hop - 0.3f) * 0.12f;
                    p.fl = new V3(10, 27, 46 + hop * 12); p.fr = new V3(10, -27, 46 + hop * 12);
                    p.headRoll = sin(q * 4 * PI) * 0.18f; p.mouth = 0.72f; p.earBack = 0.55f + hop * 0.25f;
                    p.tailUp = 1.0f; p.tailSide = sin(t * 22) * 0.85f;
                }
                break;
            }
        }

        float look = wrapAngle(-PI / 2 - heading);
        if (act == Act.idle || act == Act.sit || act == Act.loading || act == Act.sleep) p.headYaw = max(-0.45f, min(0.45f, look));
        if (act == Act.idle || act == Act.walk || act == Act.run) { float bend = max(-1, min(1, turnRate * 0.08f)); p.headYaw += bend * 0.30f; p.headRoll -= bend * 0.14f; }
        if (act == Act.idle || act == Act.sit || act == Act.walk || act == Act.loading || act == Act.play) { if (time > blinkAt) p.eyeOpen = 0; }
        return p;
    }

    void loaf(ref Pose p)
    {
        float b = sin(time * 1.6f);
        p.hip = new V3(-12, 0, 15 + b * 0.5f); p.chest = new V3(6, 0, 14); p.head = new V3(17, 3, 20 + b * 0.5f); p.hipR = 16 + b * 0.5f; p.chestR = 14;
        p.fl = new V3(14, 7, 5); p.fr = new V3(14, -7, 5); p.hl = new V3(-6, 11, 5); p.hr = new V3(-6, -11, 5);
        p.headPitch = 0.1f; p.headRoll = 0.13f; p.tailBase = new V3(-13, 0, -9); p.tailUp = 0; p.tailCurl = 0; p.tailSide = 1; p.tailSideCurl = 0.42f; p.tailWave = 0;
    }
    void bow(ref Pose p)
    {
        p.hip = new V3(-14, 0, 37); p.chest = new V3(15, 0, 19); p.head = new V3(24, 0, 34); p.headPitch = 0.2f;
        p.fl = new V3(35, 6, 5); p.fr = new V3(35, -6, 5); p.tailUp = 1.2f; p.tailCurl = 0.1f;
    }
}
