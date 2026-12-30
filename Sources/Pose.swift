import Foundation
import simd

typealias V3 = SIMD3<Float>
typealias V2 = SIMD2<Float>

func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
func clamp01(_ x: Float) -> Float { min(max(x, 0), 1) }
func smooth(_ x: Float) -> Float { let t = clamp01(x); return t * t * (3 - 2 * t) }
func frac(_ x: Float) -> Float { x - floor(x) }
func wrapAngle(_ a: Float) -> Float { var x = a.truncatingRemainder(dividingBy: 2 * .pi); if x > .pi { x -= 2 * .pi }; if x < -.pi { x += 2 * .pi }; return x }

enum Act: String, CaseIterable, Identifiable {
    case idle, walk, run, sit, loading, sleep, wake, leftPaw, rightPaw, bothPaws, drag, fall, purr, stretch, meow, roll, play
    var id: String { rawValue }
    var label: String {
        L("move.\(rawValue)")
    }
    /// Length of one play; nil = lasts as long as the situation does.
    var duration: Float? {
        switch self {
        case .leftPaw, .rightPaw: return 0.42
        case .bothPaws: return 0.5
        case .fall: return 2.6
        case .purr: return 2.0
        case .stretch: return 1.3
        case .wake: return 0.9
        case .meow: return 1.1
        default: return nil
        }
    }
}

/// Joint positions in cat space: x forward, y left, z up, in units where a standing cat is about 100 tall.
/// Plain floats only, so the springs can walk over the memory.
struct Pose {
    var hip = V3(-17, 0, 33), chest = V3(11, 0, 34), head = V3(23, 0, 58)
    var fl = V3(13, 7, 5), fr = V3(13, -7, 5), hl = V3(-20, 7.5, 5), hr = V3(-20, -7.5, 5)
    var tailBase = V3(-11, 0, 7)
    var headYaw: Float = 0, headPitch: Float = 0.24, headRoll: Float = 0, earBack: Float = 0
    var tailUp: Float = 0.98, tailCurl: Float = 0.135, tailSide: Float = 0, tailSideCurl: Float = 0
    var rollX: Float = 0, rollY: Float = 0, lift: Float = 0, hipR: Float = 14.5
    var chestR: Float = 13.5, eyeOpen: Float = 1, mouth: Float = 0, tuck: Float = 0
    var squash: Float = 0, tailWave: Float = 0.1, manePuff: Float = 1, melt: Float = 0      // squash > 0 is tall and thin, < 0 is short and wide

    /// How fast each joint follows its target, and how much it swings past (1 = not at all). Loose parts swing most.
    static let speed: Pose = {
        var p = Pose(); let feet = V3(repeating: 1.5), one = V3(repeating: 1)
        p.hip = one; p.chest = one; p.head = one * 0.82; p.fl = feet; p.fr = feet; p.hl = feet; p.hr = feet; p.tailBase = one
        p.headYaw = 0.8; p.headPitch = 0.8; p.headRoll = 0.7; p.earBack = 0.95; p.tailUp = 0.55; p.tailCurl = 0.42; p.tailSide = 0.5; p.tailSideCurl = 0.4
        p.rollX = 0.8; p.rollY = 0.8; p.lift = 1; p.hipR = 1; p.chestR = 1; p.eyeOpen = 2; p.mouth = 1.4; p.tuck = 1.2; p.squash = 0.9; p.tailWave = 0.6; p.manePuff = 1.1; p.melt = 0.9
        return p
    }()
    static let calm: Pose = {
        var p = Pose(); let feet = V3(repeating: 1), body = V3(repeating: 0.68)
        p.hip = body; p.chest = body; p.head = V3(repeating: 0.55); p.fl = feet; p.fr = feet; p.hl = feet; p.hr = feet; p.tailBase = V3(repeating: 1)
        p.headYaw = 0.6; p.headPitch = 0.5; p.headRoll = 0.5; p.earBack = 0.35; p.tailUp = 0.75; p.tailCurl = 0.7; p.tailSide = 0.5; p.tailSideCurl = 0.55
        p.rollX = 0.8; p.rollY = 1; p.lift = 0.8; p.hipR = 0.6; p.chestR = 0.6; p.eyeOpen = 1; p.mouth = 0.7; p.tuck = 1; p.squash = 0.34; p.tailWave = 1; p.manePuff = 0.45; p.melt = 0.55
        return p
    }()

    /// Moves `a` towards `goal` as if every joint hung on a spring.
    static func spring(_ a: inout Pose, _ v: inout Pose, _ goal: Pose, _ rate: Float, _ dt: Float) {
        let steps = max(1, Int((dt * 240).rounded(.up))), h = dt / Float(steps)
        withUnsafeMutableBytes(of: &a) { ap in withUnsafeMutableBytes(of: &v) { vp in withUnsafeBytes(of: goal) { gp in withUnsafeBytes(of: speed) { sp in withUnsafeBytes(of: calm) { cp in
            let x = ap.bindMemory(to: Float.self), u = vp.bindMemory(to: Float.self), g = gp.bindMemory(to: Float.self), s = sp.bindMemory(to: Float.self), c = cp.bindMemory(to: Float.self)
            for i in 0..<x.count {
                let w = rate * s[i]
                for _ in 0..<steps { u[i] = (u[i] + w * w * h * (g[i] - x[i])) / (1 + 2 * c[i] * w * h); x[i] += u[i] * h }
            }
        } } } } }
    }
    static var still: Pose { var p = Pose(); withUnsafeMutableBytes(of: &p) { for i in $0.indices { $0[i] = 0 } }; return p }
}

enum EyeMode: Float { case open = 0, happy = 1, closed = 2, dizzy = 3, fierce = 4 }

/// Turns "what the cat is doing" into a pose, blending smoothly between moves.
final class Animator {
    var animal = Animal.cat
    private(set) var act = Act.idle
    private(set) var t: Float = 0
    private(set) var time: Float = 0
    private(set) var pose = Pose()
    private var motion = Pose.still  // how fast every joint is moving
    var turnRate: Float = 0          // set by the follower: turning speed, and speeding up (+) or braking (-)
    var push: Float = 0
    var heading: Float = -2.3        // ground angle; 0 = right, -pi/2 = towards the viewer
    var phase: Float = 0             // walk cycle
    var gait: Float = 1.3            // cycles per second, set by the follower
    var held = false                 // button still down: keep the paw on the ground
    var rollAngle: Float = 0
    var rollSpeed: Float = 5
    var loudness: Float = 0.7
    private(set) var wind: Float = 0 // lifts a cape: 0 hangs, 1 flies straight back
    private var blinkAt: Float = 2, twitchAt: Float = 3
    var toys = Plaything.yarn        // what it may play with
    private(set) var toy = Plaything.yarn, toyTime: Float = 0, toyShow: Float = 0      // the toy in use; it pops in, and shrinks away when play stops

    var finished: Bool { act.duration.map { t >= $0 } ?? false }

    func play(_ a: Act, restart: Bool = false) {
        guard a != act || restart else { return }
        // A kick of squash and stretch sells the change of move.
        switch (act, a) {
        case (.run, .idle), (.run, .walk), (.roll, _): motion.squash -= 2.6
        case (_, .run): motion.squash -= 1.6
        case (_, .sit), (_, .sleep): motion.squash -= 1.4
        case (_, .meow), (_, .purr): motion.squash += 1.8
        case (_, .bothPaws): motion.squash += 2.4
        case (_, .stretch), (_, .wake): motion.squash += 1
        default: break
        }
        act = a; t = 0
        if a == .play { toy = toys.pick }
        if a == .roll { rollAngle = 0 }
    }
    func snap() { pose = target(); motion = Pose.still }
    func seek(_ x: Float) { t = x; toyTime = x; toyShow = act == .play ? 1 : 0; time = x; phase = x * gait; rollAngle = x * rollSpeed; wind = act == .run ? 1 : act == .walk ? 0.45 : 0; snap() }

    func step(_ dt: Float) {
        time += dt
        wind += ((act == .run ? 1 : act == .walk || act == .drag ? 0.45 : act == .fall ? 0.7 : 0) - wind) * (1 - exp(-7 * dt))
        let d = act.duration
        // While the button is held, freeze the tap at the moment of contact.
        if held, act == .leftPaw || act == .rightPaw || act == .bothPaws, t > 0.16 { t = 0.16 } else { t += dt }
        if let d, t > d { t = d }
        if act == .play { toyTime = t }
        toyShow += ((act == .play ? 1 : 0) - toyShow) * (1 - exp(-(act == .play ? 9 : 16) * dt))
        phase = frac(phase + gait * dt)
        if act == .roll { rollAngle += rollSpeed * dt }
        if time > blinkAt + 0.16 { blinkAt = time + .random(in: 1.8...4.5) }
        if time > twitchAt + 0.25 { twitchAt = time + .random(in: 2.5...6) }
        let rate: Float
        switch act {
        case .leftPaw, .rightPaw, .bothPaws: rate = 46
        case .walk, .run, .drag, .roll: rate = 34
        case .sleep, .sit, .loading: rate = 11
        case .play: rate = 24
        default: rate = 19
        }
        // Whole-body rotations wrap, so unwind them before blending back.
        if act != .roll, abs(pose.rollY) > .pi { pose.rollY = wrapAngle(pose.rollY); motion.rollY = 0 }
        let goal = target()
        let keepRoll = act == .roll
        Pose.spring(&pose, &motion, goal, rate, min(dt, 0.05))
        if keepRoll { pose.rollY = goal.rollY; motion.rollY = 0 }
        pose.squash = max(-0.22, min(0.2, pose.squash)); pose.eyeOpen = clamp01(pose.eyeOpen); pose.mouth = max(0, pose.mouth); pose.tuck = clamp01(pose.tuck)
        pose.manePuff = max(0.75, min(1.4, pose.manePuff))
        pose.melt = clamp01(pose.melt)
        pose.earBack = max(-0.15, min(1, pose.earBack))
        if act != .roll { pose.tailUp = max(-0.35, pose.tailUp); pose.tailCurl = max(-0.12, pose.tailCurl) }
    }

    var eyes: EyeMode {
        switch act {
        case .sleep: return t > 0.8 ? .closed : .open
        case .purr, .meow: return .happy
        case .walk: return animal == .tiger ? .fierce : .open
        case .sit:
            if animal == .lion { let u = fmod(time, 7.5); if u > 5.8 && u < 7.05 { return .closed } }
            return .open
        case .play:
            if isLinePuppy { return fmod(t, 4.0) > 2.2 ? .happy : .open }
            if animal == .tiger && toy == .fish && fmod(t, 6.4) < 2.2 { return .happy }
            return toy.happy(t) ? .happy : (animal == .tiger && toy == .mouse && fmod(t, 5.6) < 2.8 ? .fierce : .open)
        case .fall: return .dizzy
        case .wake: return t < 0.55 ? .closed : .open
        case .stretch: return t > 0.35 && t < 0.95 ? (isLinePuppy ? .happy : .closed) : .open
        default: return .open
        }
    }
    /// Extra turn on top of the heading (spinning, turning while purring).
    private var isLinePuppy: Bool { animal == .maltese || animal == .golden }
    var spin: Float {
        switch act {
        case .purr:
            if animal == .tiger { return 0 }
            if animal == .lion { return sin(t * 2.5) * 0.22 }
            if isLinePuppy { return sin(t * 14) * 0.20 }
            return smooth(t / 2) * 2 * .pi
        case .fall: return smooth(t / 0.8) * 4 * .pi
        case .play:
            // Lion occasionally spins playfully chasing its own tufted tail!
            if animal == .lion && toy == .yarn {
                let u = fmod(t, 5.0)
                if u > 2.4 && u < 4.5 { return smooth((u - 2.4) / 2.1) * 2 * .pi }
            }
            return 0
        default: return 0
        }
    }

    private var viewSide: Float { cos(heading) <= 0 ? 1 : -1 }
    private func foot(_ p: Float, _ amp: Float, _ lift: Float) -> V3 {
        let p = frac(p)
        if p < 0.55 { return V3(amp * (1 - 2 * p / 0.55), 0, 0) }
        let q = (p - 0.55) / 0.45
        return V3(amp * (-1 + 2 * smooth(q)), 0, lift * sin(.pi * q))
    }

    private func target() -> Pose {
        if isLinePuppy { return linePuppyTarget() }
        var p = Pose()
        let breathe = sin(time * 2.4)
        switch act {
        case .idle, .purr, .meow, .leftPaw, .rightPaw, .bothPaws:
            p.head.z += breathe * 0.7; p.chest.z += breathe * 0.4
            p.tailUp += sin(time * 1.7) * 0.14; p.tailCurl += sin(time * 1.7 - 0.9) * 0.1; p.tailSide = sin(time * 1.1) * 0.3
        case .walk: walk(&p)
        case .run: run(&p)
        case .sit: sit(&p)
        case .play: toy.pose(&p, t, animal: animal)
        case .loading:
            sit(&p)
            p.headRoll = sin(time * 2.6) * 0.2; p.head.y = -sin(time * 2.6) * 2.5
        case .sleep:
            if t < 0.45 { sit(&p) } else { sleepPose(&p) }
        case .wake:
            if t < 0.12 { loaf(&p) } else if t < 0.65 { bow(&p) }
        case .stretch:
            if t < 1.1 {
                bow(&p); p.tailUp += sin(time * 6) * 0.1
                if animal == .tiger { p.fl.x += 5; p.fr.x += 5; p.chest.z -= 2 }
                if animal == .lion { p.manePuff = 1.12; p.mouth = sin(clamp01((t - 0.2) / 0.7) * .pi) * 0.8 }
            }
        case .drag:
            walk(&p)
            let hl = p.hl, hr = p.hr
            bow(&p)
            p.hl = hl; p.hr = hr
            p.hip = V3(-13, 0, 35); p.chest = V3(15, 0, 24); p.head = V3(25, 0, 41)
            p.fl = V3(32, 5, 7); p.fr = V3(32, -5, 7)
        case .roll:
            p.hip = V3(-6, 0, 21); p.chest = V3(6, 0, 23); p.head = V3(9, 0, 27); p.hipR = 18.5; p.chestR = 18
            p.fl = V3(12, 5, 11); p.fr = V3(12, -5, 11); p.hl = V3(3, 7, 7); p.hr = V3(3, -7, 7)
            p.headPitch = -0.7; p.earBack = 0.8; p.tuck = 1; p.tailBase = V3(-13, 0, -4); p.tailUp = -1.2; p.tailCurl = 0.62; p.tailWave = 0
            p.rollY = rollAngle
        case .fall:
            p.tailUp = 0.5
            if animal == .lion { p.manePuff = 1.26 }
            if isLinePuppy {
                // Iconic Line Puppy melt-into-a-puddle reaction!
                if t < 0.7 {
                    run(&p); p.head.z += 3; p.earBack = 0.75
                } else if t < 2.2 {
                    p.hip = V3(-12, 0, 15); p.chest = V3(8, 0, 15); p.head = V3(19, 0, 21)
                    p.hipR = 18.5; p.chestR = 16.5; p.melt = 0.82; p.earBack = 0.55; p.headPitch = -0.05
                    p.fl = V3(26, 10, 4); p.fr = V3(26, -10, 4); p.hl = V3(-16, 12, 4); p.hr = V3(-16, -12, 4)
                    p.tailUp = 0.1; p.tailSide = 0.3
                } else { loaf(&p); p.head.z += 6 }
            } else if t < 0.8 {
                run(&p); p.head.z += 4
            } else if t < 2.15 {
                let k = sin(time * 9) * 1.5
                p.rollX = .pi * 0.9; p.lift = 2
                p.hip = V3(-16, 0, 33); p.chest = V3(12, 0, 34); p.head = V3(34, 0, 37); p.headPitch = -0.85; p.headYaw = 0.35 * viewSide
                p.fl = V3(14 + k, 8, 1); p.fr = V3(10 - k, -8, 1); p.hl = V3(-20 - k, 8, 1); p.hr = V3(-16 + k, -8, 1)
                if animal == .tiger { p.tailUp = -0.3; p.tailCurl = 0.28; p.tailSide = 0.5 } else { p.tailUp = 0; p.tailCurl = 0.02 }
            } else { loaf(&p); p.head.z += 8 }
        }

        switch act {
        case .leftPaw, .rightPaw, .bothPaws:
            let both = act == .bothPaws, hit: Float = animal == .tiger ? 0.09 : 0.07
            if t < hit {                                   // lift the paw
                let up = animal == .tiger ? V3(23, 0, 38) : (animal == .lion ? V3(24, 0, 34) : V3(25, 0, 32))
                p.squash = animal == .tiger ? 0.10 : 0.07
                if animal == .lion { p.manePuff = 1.12 }
                if both { p.lift = 9; p.fl = up + V3(4, 6, -6); p.fr = up + V3(4, -6, -6); p.chest.z += 6; p.head += V3(0, 0, 5) }
                else {
                    p.chest += V3(0, 0, 4); p.head += V3(-2, 0, 4)
                    if act == .leftPaw { p.fl = up + V3(0, 7, 0) } else { p.fr = up + V3(0, -7, 0) }
                }
            } else if t < 0.3 {                            // and slap it down on the pointer
                p.chest = V3(16, 0, animal == .tiger ? 23 : 26); p.head = V3(28, 0, animal == .tiger ? 43 : 45); p.headPitch = 0.05
                let reachX: Float = animal == .tiger ? 36 : (animal == .lion ? 34 : 32)
                if both || act == .leftPaw { p.fl = V3(reachX, animal == .tiger ? 2 : 4, 4.5) }
                if both || act == .rightPaw { p.fr = V3(reachX, animal == .tiger ? -2 : -4, 4.5) }
                p.tailUp = 1.4; p.squash = both ? -0.14 : (animal == .tiger ? -0.12 : -0.07)
                if animal == .lion { p.manePuff = 1.08 }
            }
        case .meow:
            let k = smooth(t / 0.12) * (1 - smooth((t - 0.8) / 0.25))
            if animal == .tiger {
                // Brief crouch windup then skyward tiger roar!
                let windup = t < 0.14 ? sin(t / 0.14 * .pi) : 0
                p.chest.z -= 5 * windup
                p.squash = 0.08 * k; p.headPitch = 0.22 + 0.34 * k; p.head.z += 4 * k; p.mouth = k; p.earBack = 0.45 * k
                p.tailUp = 0.8 + 0.25 * k
            } else if animal == .lion {
                // Savanna lion roar: mane puffs out 24% bigger!
                p.manePuff = 1.0 + 0.24 * k
                p.squash = 0.09 * k; p.headPitch = 0.22 + 0.32 * k; p.head.z += 4.5 * k; p.mouth = k; p.earBack = 0.28 * k
                p.tailUp = 0.72 + 0.22 * k
            } else {
                p.squash = 0.07 * k; p.headPitch = 0.24 + 0.3 * k; p.head.z += 3 * k; p.mouth = k; p.earBack = 0.35 * k
            }
        case .purr:
            if animal == .tiger {
                // Authentic tiger chuffing & friendly side-to-side head rub!
                p.chest.z -= 3; p.head.z -= 2
                p.headRoll = sin(time * 7.5) * 0.24; p.headYaw = sin(time * 7.5) * 0.32; p.headPitch = 0.14
                p.tailUp = 0.75; p.tailSide = sin(time * 5.0) * 0.5
                let f = phase
                p.fl += foot(f, 3, 3.5); p.fr += foot(f + 0.5, 3, 3.5)
            } else if animal == .lion {
                // Pride head-rub (nuzzle) with gentle fluffy mane sway!
                p.headRoll = sin(time * 5.5) * 0.22; p.headYaw = sin(time * 5.5) * 0.26; p.headPitch = 0.18
                p.manePuff = 1.08 + 0.05 * sin(time * 11)
                p.tailSide = sin(time * 3.8) * 0.55
            } else if isLinePuppy {
                // Iconic Line Puppy joyful raised-paws wiggle + happy smile + rapid propeller tail!
                p.hip = V3(-8, 0, 19); p.chest = V3(5, 0, 36); p.head = V3(11, 0, 58)
                p.hipR = 17.5; p.chestR = 14.8
                p.fl = V3(22, 7, 24 + sin(time * 16) * 3.5); p.fr = V3(22, -7, 24 - sin(time * 16) * 3.5)
                p.hl = V3(4, 11, 5); p.hr = V3(4, -11, 5)
                p.headRoll = sin(time * 11) * 0.22; p.headPitch = 0.16; p.mouth = 0.62; p.earBack = 0.45 + sin(time * 14) * 0.18
                p.tailUp = 0.9; p.tailSide = sin(time * 18) * 0.75; p.tailWave = 0.4
            } else {
                p.head.y = sin(time * 40) * 0.5; p.hip.y = -sin(time * 40) * 0.5; p.headPitch = 0.22
                let f = phase * 1
                p.fl += foot(f, 3, 4); p.hr += foot(f, 3, 4); p.fr += foot(f + 0.5, 3, 4); p.hl += foot(f + 0.5, 3, 4)
            }
        default: break
        }

        // At rest, look towards the person at the screen, and keep the resting tail on the visible side.
        let look = wrapAngle(-.pi / 2 - heading)
        switch act {
        case .sit, .loading, .sleep: p.headYaw = max(-0.5, min(0.5, look)); p.tailSide *= viewSide; p.tailSideCurl *= viewSide
        case .idle: p.headYaw = max(-0.25, min(0.25, look))
        default: break
        }
        if act == .idle || act == .walk || act == .run {
            let lean = push * 6, bend = max(-1, min(1, turnRate * 0.09))
            p.chest.x -= lean * 0.4; p.head.x -= lean; p.head.z -= abs(lean) * 0.3; p.hip.z -= max(0, -lean) * 0.6; p.earBack += max(0, push) * 0.5
            p.tailUp -= push * 0.12; p.tailSide -= bend * 0.8; p.tailSideCurl -= bend * 0.05
            p.headYaw += bend * 0.35; p.headRoll -= bend * 0.16; p.head.y += bend * 3; p.hip.y -= bend * 2
        }
        if [.idle, .sit, .walk, .loading, .play].contains(act) {
            if time > blinkAt { p.eyeOpen = 0 }
            if time > twitchAt { p.earBack += 0.3 }
        }
        return p
    }

    private func walk(_ p: inout Pose) {
        let w = phase * 2 * .pi
        if animal == .tiger {
            // Low stalking crouch! Shoulders dropped, focused forward head, low swishing tail.
            let a: Float = 12
            p.hip = V3(-19, 0, 27); p.chest = V3(12, 0, 22); p.head = V3(28, 0, 38)
            p.headPitch = -0.14; p.earBack = 0.22
            p.fl = V3(16, 7.5, 5) + foot(phase, a, 6); p.hr = V3(-20, -8, 5) + foot(phase + 0.08, a, 5.5)
            p.fr = V3(16, -7.5, 5) + foot(phase + 0.5, a, 6); p.hl = V3(-20, 8, 5) + foot(phase + 0.58, a, 5.5)
            let bob = sin(w * 2) * 1.1
            p.hip.z += bob; p.chest.z -= bob * 0.5; p.head.z -= bob * 0.3
            p.hip.y = sin(w) * 1.6; p.chest.y = -sin(w) * 1.2
            p.tailBase = V3(-13, 0, 3); p.tailUp = -0.12 + sin(w * 2) * 0.05; p.tailSide = sin(w) * 0.42; p.tailCurl = 0.12; p.tailWave = 0.18
            return
        }
        if animal == .lion {
            // Regal proud savanna stride: elevated chest & head, steady powerful steps, swaying tail tuft.
            if isLinePuppy {
            // Super bouncy short-leg happy puppy trot with floppy ear bounce & propeller tail!
            let a: Float = 10
            p.hip = V3(-13, 0, 28); p.chest = V3(9, 0, 31); p.head = V3(18, 0, 54)
            p.fl = V3(12, 6.2, 5) + foot(phase, a, 7.5); p.hr = V3(-15, -7, 5) + foot(phase + 0.08, a, 6.5)
            p.fr = V3(12, -6.2, 5) + foot(phase + 0.5, a, 7.5); p.hl = V3(-15, 7, 5) + foot(phase + 0.58, a, 6.5)
            let bounce = abs(sin(w)) * 4.2
            p.lift = bounce * 0.55; p.headRoll = sin(w) * 0.10; p.earBack = 0.25 + abs(sin(w)) * 0.35
            p.tailUp = 0.85; p.tailSide = sin(w * 2) * 0.65; p.tailWave = 0.35
            return
        }
        let a: Float = 11.5
            p.hip = V3(-17, 0, 34); p.chest = V3(12, 0, 38); p.head = V3(23, 0, 64)
            p.headPitch = 0.22; p.manePuff = 1.03
            p.fl = V3(14, 7.5, 5) + foot(phase, a, 7.5); p.hr = V3(-20, -8, 5) + foot(phase + 0.08, a, 6.5)
            p.fr = V3(14, -7.5, 5) + foot(phase + 0.5, a, 7.5); p.hl = V3(-20, 8, 5) + foot(phase + 0.58, a, 6.5)
            let bob = sin(w * 2) * 1.4
            p.hip.z += bob; p.chest.z -= bob * 0.4; p.head.z -= bob * 0.35
            p.hip.y = sin(w) * 1.0; p.chest.y = -sin(w) * 0.8; p.headRoll = sin(w) * 0.035
            p.tailBase = V3(-12, 0, 6); p.tailUp = 0.18 + sin(w * 2) * 0.06; p.tailSide = sin(w) * 0.45; p.tailCurl = 0.16; p.tailWave = 0.15
            return
        }
        if isLinePuppy {
            // Super bouncy short-leg happy puppy trot with floppy ear bounce & propeller tail!
            let a: Float = 10
            p.hip = V3(-13, 0, 28); p.chest = V3(9, 0, 31); p.head = V3(18, 0, 54)
            p.fl = V3(12, 6.2, 5) + foot(phase, a, 7.5); p.hr = V3(-15, -7, 5) + foot(phase + 0.08, a, 6.5)
            p.fr = V3(12, -6.2, 5) + foot(phase + 0.5, a, 7.5); p.hl = V3(-15, 7, 5) + foot(phase + 0.58, a, 6.5)
            let bounce = abs(sin(w)) * 4.2
            p.lift = bounce * 0.55; p.headRoll = sin(w) * 0.10; p.earBack = 0.25 + abs(sin(w)) * 0.35
            p.tailUp = 0.85; p.tailSide = sin(w * 2) * 0.65; p.tailWave = 0.35
            return
        }
        let a: Float = 11
        p.fl += foot(phase, a, 8); p.hr += foot(phase + 0.08, a, 7); p.fr += foot(phase + 0.5, a, 8); p.hl += foot(phase + 0.58, a, 7)
        let bob = sin(w * 2) * 1.6
        p.hip.z += bob; p.chest.z -= bob * 0.6; p.head.z -= bob * 0.5; p.head.x += sin(w * 2 + 0.6) * 0.9
        p.hip.y = sin(w) * 1.2; p.chest.y = -sin(w) * 1
        p.tailUp = 0.95 + sin(w * 2) * 0.07; p.tailSide = sin(w) * 0.32; p.tailCurl = 0.15; p.tailWave = 0.14; p.squash = sin(w * 2 + 0.5) * 0.022; p.headRoll = sin(w) * 0.045
    }
    private func run(_ p: inout Pose) {
        let w = phase * 2 * .pi, s = sin(w), c = cos(w)
        p.hip = V3(-18 - s * 4, 0, 29 + c * 4); p.chest = V3(12 + s * 4, 0, 30 - c * 3); p.head = V3(27 + s * 3, 0, 50 - c * 2.5)
        p.lift = max(0, s) * (animal == .tiger ? 9.5 : 7)
        p.fl = V3(14 + s * 20, 6, 5 + max(0, c) * 9); p.fr = V3(14 + sin(w - 0.5) * 20, -6, 5 + max(0, cos(w - 0.5)) * 9)
        p.hl = V3(-17 - s * 19, 6.5, 5 + max(0, -c) * 7); p.hr = V3(-17 - sin(w - 0.4) * 19, -6.5, 5 + max(0, -cos(w - 0.4)) * 7)
        p.squash = s * (animal == .tiger ? 0.07 : 0.05); p.tailUp = (animal == .tiger ? 0.35 : 0.6) + c * 0.2; p.tailCurl = 0.07 + s * 0.05; p.tailWave = 0.16; p.earBack = animal == .tiger ? 0.46 : 0.35; p.hipR = 13.5; p.chestR = 12.5
        if animal == .lion { p.head.z += 4; p.manePuff = 1.07 }
        if isLinePuppy { p.earBack = 0.62; p.mouth = 0.58; p.tailUp = 1.0; p.tailSide = sin(w * 2.5) * 0.8; p.tailWave = 0.45 }
    }
    private func sit(_ p: inout Pose) {
        let b = sin(time * 2.1)
        if animal == .lion {
            // Classic regal Sphinx pose (狮身人面像) with periodic cozy lion yawn!
            p.hip = V3(-14, 0, 17); p.chest = V3(10, 0, 28 + b * 0.5); p.head = V3(17, 0, 55 + b * 0.8); p.hipR = 17.5 + b * 0.2; p.chestR = 15.2
            p.fl = V3(30, 6.5, 5); p.fr = V3(30, -6.5, 5); p.hl = V3(-6, 12, 5); p.hr = V3(-6, -12, 5)
            p.tailBase = V3(-13, 0, -6); p.tailUp = -0.05; p.tailCurl = 0.08 + max(0, sin(time * 1.1)) * 0.07
            p.tailSide = 0.92 + sin(time * 0.8) * 0.14; p.tailSideCurl = 0.30 + sin(time * 0.8 - 0.8) * 0.08; p.tailWave = 0
            let u = fmod(time, 7.5)
            if u > 5.8 && u < 7.05 {
                let yk = sin((u - 5.8) / 1.25 * .pi)
                p.mouth = yk * 0.92; p.headPitch = 0.18 + 0.18 * yk; p.manePuff = 1.0 + 0.08 * yk
            }
            return
        }
        if animal == .tiger {
            // Alert crouch-watch: muscular front stance, keen ears, slow flicking tail tip.
            p.hip = V3(-10, 0, 18); p.chest = V3(6, 0, 35 + b * 0.5); p.head = V3(12, 0, 58 + b * 0.8); p.hipR = 18.0 + b * 0.2; p.chestR = 15.2
            p.fl = V3(16, 6.5, 5); p.fr = V3(16, -6.5, 5); p.hl = V3(4, 12, 5); p.hr = V3(4, -12, 5)
            p.tailBase = V3(-13, 0, -9); p.tailUp = -0.06; p.tailCurl = 0.10 + max(0, sin(time * 1.6)) * 0.12
            p.tailSide = 0.90 + sin(time * 1.1) * 0.18; p.tailSideCurl = 0.26 + sin(time * 1.1 - 0.8) * 0.10; p.tailWave = 0
            return
        }
        if isLinePuppy {
            // Cute Line Puppy head-tilt sit with gentle happy tail wag!
            p.hip = V3(-8, 0, 18); p.chest = V3(5, 0, 35 + b * 0.5); p.head = V3(10, 0, 57 + b * 0.7); p.hipR = 17.8 + b * 0.2; p.chestR = 14.6
            p.fl = V3(13, 5.5, 5); p.fr = V3(13, -5.5, 5); p.hl = V3(4, 11, 5); p.hr = V3(4, -11, 5)
            p.headRoll = (animal == .maltese ? 0.13 : -0.07) + sin(time * 1.4) * 0.05
            p.tailBase = V3(-12, 0, -5); p.tailUp = animal == .maltese ? 0.32 : -0.08
            p.tailSide = 0.88 + sin(time * 6.5) * 0.22; p.tailCurl = 0.18; p.tailWave = 0.25
            return
        }
        p.hip = V3(-8, 0, 17); p.chest = V3(4, 0, 38 + b * 0.5); p.head = V3(9, 0, 63 + b * 0.8); p.hipR = 18.5 + b * 0.2; p.chestR = 14.5
        p.fl = V3(12, 5, 5); p.fr = V3(12, -5, 5); p.hl = V3(5, 11, 5); p.hr = V3(5, -11, 5)
        p.tailBase = V3(-13, 0, -10); p.tailUp = -0.1; p.tailCurl = 0.07 + max(0, sin(time * 1.3)) * 0.09
        p.tailSide = 0.85 + sin(time * 0.9) * 0.12; p.tailSideCurl = 0.25 + sin(time * 0.9 - 0.8) * 0.07; p.tailWave = 0
    }
    private func sleepPose(_ p: inout Pose) {
        let b = sin(time * 1.5)
        if animal == .tiger {
            // Tigers love napping on their side/belly-up to cool off!
            p.rollX = .pi * 0.72; p.lift = 2
            p.hip = V3(-14, 0, 26 + b * 0.6); p.chest = V3(10, 0, 26 + b * 0.5); p.head = V3(26, 2, 28 + b * 0.5)
            p.hipR = 17.0 + b * 0.4; p.chestR = 15.0; p.headPitch = -0.35; p.headRoll = 0.2
            p.fl = V3(16, 10, 6); p.fr = V3(14, -9, 10); p.hl = V3(-18, 10, 6); p.hr = V3(-15, -9, 10)
            p.tailBase = V3(-13, 0, -4); p.tailUp = -0.1; p.tailCurl = 0.14; p.tailSide = 0.65; p.tailSideCurl = 0.28; p.tailWave = 0
            return
        }
        if animal == .lion {
            // Lion sleeps 18h/day with chin tucked peacefully onto big outstretched paws!
            p.hip = V3(-14, 0, 15 + b * 0.5); p.chest = V3(8, 0, 15); p.head = V3(22, 0, 21 + b * 0.5)
            p.hipR = 17.5 + b * 0.5; p.chestR = 15.0; p.headPitch = -0.10; p.headRoll = 0.10; p.manePuff = 1.05
            p.fl = V3(29, 7, 5); p.fr = V3(29, -7, 5); p.hl = V3(-8, 12, 5); p.hr = V3(-8, -12, 5)
            p.tailBase = V3(-13, 0, -8); p.tailUp = 0; p.tailCurl = 0.02; p.tailSide = 1; p.tailSideCurl = 0.42; p.tailWave = 0
            return
        }
        if isLinePuppy {
            p.hip = V3(-11, 0, 15 + b * 0.5); p.chest = V3(7, 0, 15); p.head = V3(18, 2, 22 + b * 0.5)
            p.hipR = 17.5 + b * 0.4; p.chestR = 15.0; p.melt = 0.20; p.headRoll = 0.10; p.earBack = 0.32
            p.fl = V3(19, 7, 5); p.fr = V3(19, -7, 5); p.hl = V3(-6, 11, 5); p.hr = V3(-6, -11, 5)
            p.tailBase = V3(-12, 0, -5); p.tailUp = -0.05; p.tailSide = 0.92; p.tailCurl = 0.12; p.tailWave = 0
            return
        }
        loaf(&p)
    }

    // MARK: - Dedicated Standalone Line Puppy (线条小狗) 17-Action Animation System
    /// Standalone Line Puppy animation controller: balanced hybrid of natural four-legged puppy poses
    /// (idle, walk, stretch, wake, sleep, fall, roll, sit) and iconic bipedal meme interactions
    /// (run sprint, click poke, drag tug-of-war, meow cheer, purr wiggle dance, bone-toss celebration).
    private func linePuppyTarget() -> Pose {
        var p = Pose()
        let breathe = sin(time * 2.8)
        let w = phase * 2 * .pi

        // Base chubby short-legged four-legged puppy stance (clearly readable stubby paws under plump marshmallow body!)
        p.hip = V3(-13, 0, 26); p.chest = V3(10, 0, 27); p.head = V3(21, 0, 46)
        p.hipR = 13.8; p.chestR = 13.2
        p.fl = V3(14, 8.6, 4.0); p.fr = V3(14, -8.6, 4.0)
        p.hl = V3(-14, 8.8, 4.0); p.hr = V3(-14, -8.8, 4.0)
        p.tailBase = V3(-13, 0, 5); p.tailUp = 0.65; p.tailCurl = 0.18; p.tailSide = sin(time * 7.0) * 0.62; p.tailWave = 0.28
        p.headPitch = 0.08; p.headRoll = 0

        // Helper for upright bipedal mascot moments (smoothly blended via Rig.swift lpBiped/lpTorsoUp)
        func standUp(_ p: inout Pose) {
            p.hip = V3(-2, 0, 22); p.chest = V3(2, 0, 39); p.head = V3(5, 0, 62)
            p.hipR = 14.8; p.chestR = 13.0
            p.fl = V3(6, 23, 27); p.fr = V3(6, -23, 27)
            p.hl = V3(0, 10.5, 4); p.hr = V3(0, -10.5, 4)
            p.tailBase = V3(-13, 0, -2); p.tailUp = 0.28; p.tailCurl = 0.15
        }

        switch act {
        case .idle:
            // Natural four-legged cartoon puppy stance: soft marshmallow breathing, playful head tilt & happy wagging tail!
            p.chest.z += breathe * 0.7; p.head.z += breathe * 1.0; p.squash = breathe * 0.025
            p.headRoll = (animal == .maltese ? 0.10 : -0.06) + sin(time * 1.7) * 0.06
            p.earBack = 0.10 + max(0, sin(time * 2.8)) * 0.12
            p.tailSide = sin(time * 7.5) * 0.68

        case .walk:
            // Four-legged bouncy puppy trot! Clearly visible stubby paws pattering with wiggling butt & bouncing ears!
            let s = sin(w), c = cos(w)
            p.hip = V3(-13, s * 3.2, 26 + abs(s) * 2.4)
            p.chest = V3(10, -s * 1.8, 27 + abs(c) * 2.2)
            p.head = V3(22, -s * 2.2, 46 + abs(c) * 2.5)
            p.lift = abs(s) * 3.2
            p.rollX = s * 0.12
            p.headRoll = -s * 0.14; p.headPitch = 0.08
            p.fl = V3(14 + s * 13, 8.6, 4.0 + max(0, c) * 9.5)
            p.fr = V3(14 - s * 13, -8.6, 4.0 + max(0, -c) * 9.5)
            p.hl = V3(-14 - s * 12, 8.8, 4.0 + max(0, -c) * 9.0)
            p.hr = V3(-14 + s * 12, -8.8, 4.0 + max(0, c) * 9.0)
            p.earBack = 0.24 + abs(s) * 0.34
            p.tailUp = 0.85; p.tailSide = sin(w * 2) * 0.85; p.tailWave = 0.45

        case .run:
            // Excited fast chase: pops onto two feet for the iconic Line Puppy arms-up meme sprint!
            standUp(&p)
            let s = sin(w * 1.25), c = cos(w * 1.25)
            p.hip = V3(-5, s * 2.5, 24); p.chest = V3(6, -s * 1.8, 40); p.head = V3(12, -s * 2.2, 61)
            p.lift = abs(s) * 8.0; p.squash = s * 0.06
            p.rollX = s * 0.18; p.headRoll = -s * 0.14; p.headPitch = 0.14
            p.hl = V3(s * 18, 10.5, 4 + max(0, c) * 12)
            p.hr = V3(-s * 18, -10.5, 4 + max(0, -c) * 12)
            p.fl = V3(12 - s * 12, 27, 47 + c * 8)
            p.fr = V3(12 + s * 12, -27, 47 - c * 8)
            p.mouth = 0.62; p.earBack = 0.68 + abs(s) * 0.25
            p.tailUp = 0.85; p.tailSide = sin(w * 3) * 0.9; p.tailWave = 0.55

        case .sit:
            // Plump upright sit matching reference 小金毛! Butt planted, front paws neat in front, tilted head!
            let b = sin(time * 2.2)
            p.hip = V3(-5, 0, 16); p.chest = V3(3, 0, 34 + b * 0.5); p.head = V3(7, 0, 56 + b * 0.7)
            p.hipR = 17.5 + b * 0.2; p.chestR = 13.8
            p.fl = V3(16, 8.0, 5); p.fr = V3(16, -8.0, 5)
            p.hl = V3(1, 13.5, 4); p.hr = V3(1, -13.5, 4)
            p.headRoll = (animal == .maltese ? 0.14 : -0.08) + sin(time * 1.4) * 0.05
            p.tailBase = V3(-12, 0, -5); p.tailUp = animal == .maltese ? 0.28 : -0.10
            p.tailSide = 0.90 + sin(time * 7.0) * 0.25; p.tailCurl = 0.15; p.tailWave = 0.30

        case .loading:
            // Cute waiting-for-treats sit: seated on hind paws, rhythmic alternating front paw pats & bobbing head!
            let r = sin(time * 5.2)
            p.hip = V3(-5, 0, 16); p.chest = V3(3, 0, 34); p.head = V3(7, -r * 2.4, 56)
            p.hipR = 17.2; p.chestR = 13.8
            p.fl = V3(22, 13, 22 + max(0, r) * 12); p.fr = V3(22, -13, 22 + max(0, -r) * 12)
            p.hl = V3(1, 13.5, 4); p.hr = V3(1, -13.5, 4)
            p.headRoll = r * 0.22; p.earBack = 0.22 + abs(r) * 0.25
            p.tailBase = V3(-12, 0, -5); p.tailUp = 0.25; p.tailSide = 0.85 + r * 0.35

        case .sleep:
            // Melted marshmallow pancake nap! Flat, cozy on all fours, ears splayed out, peaceful breathing.
            let b = sin(time * 1.6)
            if t < 0.4 {
                p.hip = V3(-10, 0, 17); p.chest = V3(7, 0, 18); p.head = V3(17, 0, 30)
                p.fl = V3(16, 9, 4.5); p.fr = V3(16, -9, 4.5); p.hl = V3(-11, 10, 4.5); p.hr = V3(-11, -10, 4.5)
            } else {
                p.hip = V3(-10, 0, 14 + b * 0.5); p.chest = V3(6, 0, 14); p.head = V3(16, 2, 21 + b * 0.5)
                p.hipR = 17.5 + b * 0.4; p.chestR = 15.2; p.melt = 0.34; p.headRoll = 0.12; p.earBack = 0.42
                p.fl = V3(24, 12, 4); p.fr = V3(24, -12, 4); p.hl = V3(-11, 13, 4); p.hr = V3(-11, -13, 4)
                p.tailBase = V3(-12, 0, -5); p.tailUp = -0.08; p.tailSide = 0.92; p.tailCurl = 0.10; p.tailWave = 0
            }

        case .wake:
            // Four-legged push-up from nap -> mini puppy bow yawn -> classic wet-dog full-body ear shake!
            if t < 0.26 {
                p.hip = V3(-10, 0, 15); p.chest = V3(6, 0, 16); p.head = V3(16, 0, 26); p.melt = 0.25
                p.fl = V3(20, 11, 4.5); p.fr = V3(20, -11, 4.5)
            } else if t < 0.66 {
                let k = sin((t - 0.26) / 0.40 * .pi)
                p.hip = V3(-12, 0, 20 + 11 * k); p.chest = V3(10, 0, 22 - 6 * k); p.head = V3(21, 0, 42 - 9 * k)
                p.fl = V3(13 + 12 * k, 8.2, 4.5); p.fr = V3(13 + 12 * k, -8.2, 4.5)
                p.headPitch = 0.24 * k; p.mouth = 0.72 * k; p.earBack = 0.35 * k
            } else {
                p.headRoll = sin(time * 28) * 0.28; p.rollX = sin(time * 24) * 0.14; p.earBack = 0.65
                p.tailUp = 0.85; p.tailSide = sin(time * 22) * 0.8
            }

        case .stretch:
            // Iconic four-legged puppy Play-Bow stretch! Chest low, paws stretched forward, fluffy butt high + wagging tail!
            let k = sin(clamp01(t / 1.1) * .pi)
            p.hip = V3(-14 - 2 * k, 0, 26 + 13 * k)
            p.chest = V3(10 + 5 * k, 0, 27 - 10 * k)
            p.head = V3(21 + 6 * k, 0, 46 - 12 * k)
            p.headPitch = 0.28 * k; p.mouth = 0.82 * k; p.earBack = 0.36 * k
            p.fl = V3(14 + 17 * k, 8.6, 4.0); p.fr = V3(14 + 17 * k, -8.6, 4.0)
            p.hl = V3(-15, 8.8, 4.0); p.hr = V3(-15, -8.8, 4.0)
            p.tailUp = 0.95 + 0.35 * k; p.tailSide = sin(time * 16) * 0.75 * k

        case .leftPaw, .rightPaw, .bothPaws:
            // Springs upright onto two feet for the exact reference-picture "伸小短手戳戳！" poke & double-pat!
            standUp(&p)
            let both = act == .bothPaws, hit: Float = 0.08
            if t < hit {
                p.squash = 0.09; p.lift = both ? 10 : 3
                p.chest.z += 3; p.head.z += 4; p.earBack = 0.45
                if both { p.fl = V3(12, 26, 52); p.fr = V3(12, -26, 52) }
                else if act == .leftPaw { p.fl = V3(12, 27, 48); p.fr = V3(-2, -23, 25); p.headRoll = -0.14 }
                else { p.fr = V3(12, -27, 48); p.fl = V3(-2, 23, 25); p.headRoll = 0.14 }
            } else if t < 0.32 {
                p.hip = V3(-4, 0, 22); p.chest = V3(7, 0, 37); p.head = V3(11, 0, 59)
                p.squash = both ? -0.12 : -0.07; p.headPitch = 0.05; p.earBack = 0.32
                if both {
                    p.fl = V3(36, 13, 30); p.fr = V3(36, -13, 30); p.mouth = 0.55
                } else if act == .leftPaw {
                    p.fl = V3(39, 10, 36); p.fr = V3(-8, -23, 24); p.headRoll = 0.12; p.headYaw = 0.12
                    p.hl = V3(8, 10.5, 4); p.hr = V3(-10, -10.5, 4)
                } else {
                    p.fr = V3(39, -10, 36); p.fl = V3(-8, 23, 24); p.headRoll = -0.12; p.headYaw = -0.12
                    p.hr = V3(8, -10.5, 4); p.hl = V3(-10, 10.5, 4)
                }
                p.tailUp = 0.95; p.tailSide = sin(time * 22) * 0.7
            }

        case .drag:
            // Bipedal tug-of-war drag! Leaning back pulling hard with BOTH outstretched arms & kicking feet!
            standUp(&p)
            let s = sin(w * 1.4), c = cos(w * 1.4)
            p.hip = V3(-10, s * 1.8, 22); p.chest = V3(-4, -s * 1.2, 38); p.head = V3(-2, 0, 59)
            p.headPitch = 0.22; p.headRoll = s * 0.10; p.earBack = 0.55; p.mouth = 0.35
            p.fl = V3(34, 11, 31); p.fr = V3(34, -11, 31)
            p.hl = V3(2 + s * 12, 10.5, 4 + max(0, c) * 7)
            p.hr = V3(2 - s * 12, -10.5, 4 + max(0, -c) * 7)
            p.tailUp = 0.75; p.tailSide = sin(w * 3) * 0.6

        case .roll:
            // Goofy four-paws-tucked marshmallow somersault!
            p.hip = V3(-7, 0, 22); p.chest = V3(6, 0, 24); p.head = V3(12, 0, 32)
            p.hipR = 16.5; p.chestR = 16.0
            p.fl = V3(12, 11, 12); p.fr = V3(12, -11, 12); p.hl = V3(-8, 11, 10); p.hr = V3(-8, -11, 10)
            p.earBack = 0.85; p.tuck = 0.8; p.rollY = rollAngle; p.mouth = 0.45

        case .meow:
            // Springs up onto two feet for a joyful hop + wide hands-up cheer + "汪汪！" bark!
            standUp(&p)
            let k = smooth(t / 0.12) * (1 - smooth((t - 0.8) / 0.25))
            let hop = sin(clamp01(t / 0.45) * .pi)
            p.lift = 10.0 * hop; p.squash = 0.10 * k
            p.headPitch = 0.10 + 0.26 * k; p.head.z += 3 * k; p.mouth = k; p.earBack = 0.55 * k
            p.fl = V3(10, 27, 36 + 22 * k); p.fr = V3(10, -27, 36 + 22 * k)
            p.tailUp = 1.05; p.tailSide = sin(time * 24) * 0.85

        case .purr:
            // Pops onto two feet for the iconic Line Puppy meme "疯狂贴贴举手摇摆舞" + hearts!
            standUp(&p)
            let sw = sin(time * 12)
            p.hip = V3(-3, sw * 2.5, 21); p.chest = V3(3, -sw * 2.0, 38); p.head = V3(6, -sw * 2.5, 60)
            p.hipR = 16.0; p.chestR = 13.5
            p.fl = V3(14, 26, 46 + sw * 9.0); p.fr = V3(14, -26, 46 - sw * 9.0)
            p.hl = V3(1, 11, 4); p.hr = V3(1, -11, 4)
            p.headRoll = sw * 0.24; p.headPitch = 0.15; p.mouth = 0.65; p.earBack = 0.48 + abs(sw) * 0.22
            p.tailUp = 0.95; p.tailSide = sin(time * 20) * 0.85; p.tailWave = 0.45

        case .fall:
            // Spin dizzy then MELT FLAT into a squished white/tan marshmallow puddle (> <), then push up on all fours!
            if t < 0.65 {
                standUp(&p)
                let s = sin(w * 2)
                p.lift = 6; p.fl = V3(8, 28, 48); p.fr = V3(8, -28, 48); p.earBack = 0.85; p.headRoll = s * 0.3
            } else if t < 2.25 {
                p.hip = V3(-10, 0, 14); p.chest = V3(7, 0, 14); p.head = V3(18, 0, 20)
                p.hipR = 18.5; p.chestR = 16.5; p.melt = 0.88; p.earBack = 0.60; p.headPitch = -0.04
                p.fl = V3(26, 18, 4); p.fr = V3(26, -18, 4); p.hl = V3(-14, 15, 4); p.hr = V3(-14, -15, 4)
                p.tailUp = 0.05; p.tailSide = 0.35
            } else {
                p.hip = V3(-10, 0, 18); p.chest = V3(8, 0, 20); p.head = V3(18, 0, 36); p.melt = 0.14
                p.fl = V3(15, 9, 4.5); p.fr = V3(15, -9, 4.5)
            }

        case .play:
            // Hybrid bone-play choreography: first 2.2s playful four-legged play-bow chomp & bat,
            // then springs up onto two feet for 1.8s bone-toss bunny-hop celebration!
            let u = fmod(t, 4.0)
            if u < 2.2 {
                let chomp = sin(t * 14)
                p.hip = V3(-13, 0, 31); p.chest = V3(10, 0, 22); p.head = V3(22, chomp * 2.5, 40)
                p.headPitch = -0.22; p.headRoll = chomp * 0.18; p.mouth = 0.45 + abs(chomp) * 0.35
                p.fl = V3(30, 9.0, 6 + max(0, chomp) * 11); p.fr = V3(30, -9.0, 6 + max(0, -chomp) * 11)
                p.hl = V3(-14, 8.8, 4.0); p.hr = V3(-14, -8.8, 4.0)
                p.earBack = 0.32 + abs(chomp) * 0.24; p.tailUp = 0.95; p.tailSide = sin(t * 18) * 0.85
            } else {
                standUp(&p)
                let q = (u - 2.2) / 1.8
                let hop = abs(sin(q * 2 * .pi))
                p.lift = hop * 12; p.squash = (hop - 0.3) * 0.12
                p.fl = V3(10, 27, 46 + hop * 12); p.fr = V3(10, -27, 46 + hop * 12)
                p.headRoll = sin(q * 4 * .pi) * 0.18; p.mouth = 0.72; p.earBack = 0.55 + hop * 0.25
                p.tailUp = 1.0; p.tailSide = sin(t * 22) * 0.85
            }
        }

        // Look gently toward the viewer when resting
        let look = wrapAngle(-.pi / 2 - heading)
        if [.idle, .sit, .loading, .sleep].contains(act) {
            p.headYaw = max(-0.45, min(0.45, look))
        }
        if act == .idle || act == .walk || act == .run {
            let bend = max(-1, min(1, turnRate * 0.08))
            p.headYaw += bend * 0.30; p.headRoll -= bend * 0.14
        }
        if [.idle, .sit, .walk, .loading, .play].contains(act) {
            if time > blinkAt { p.eyeOpen = 0 }
        }
        return p
    }
    private func loaf(_ p: inout Pose) {
        let b = sin(time * 1.6)
        p.hip = V3(-12, 0, 15 + b * 0.5); p.chest = V3(6, 0, 14); p.head = V3(17, 3, 20 + b * 0.5); p.hipR = 16 + b * 0.5; p.chestR = 14
        p.fl = V3(14, 7, 5); p.fr = V3(14, -7, 5); p.hl = V3(-6, 11, 5); p.hr = V3(-6, -11, 5)
        p.headPitch = 0.1; p.headRoll = 0.13; p.tailBase = V3(-13, 0, -9); p.tailUp = 0; p.tailCurl = 0; p.tailSide = 1; p.tailSideCurl = 0.42; p.tailWave = 0
    }
    private func bow(_ p: inout Pose) {
        p.hip = V3(-14, 0, 37); p.chest = V3(15, 0, 19); p.head = V3(24, 0, 34); p.headPitch = 0.2
        p.fl = V3(35, 6, 5); p.fr = V3(35, -6, 5); p.tailUp = 1.2; p.tailCurl = 0.1
    }
}
