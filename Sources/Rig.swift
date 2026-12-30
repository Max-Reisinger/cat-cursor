import Foundation
import simd

/// Canvas: 240 x 220 units, ground point of the cat at (120, 58), y up.
let canvasW: Float = 240, canvasH: Float = 220
let originU = V2(120, 58)
private let camS: Float = 0.42, camC: Float = 0.9075     // camera looks down about 25 degrees

struct Prim {               // one rounded bone, already projected to the screen
    var a: SIMD4<Float>     // x, y, depth, radius
    var b: SIMD4<Float>
    var sh: SIMD4<Float>    // shadow end points on the ground
    var up: SIMD4<Float>    // "back of the cat" direction in view space, w = blend softness
    var info: SIMD4<Float>  // part, t0, t1, which ear (1 or -1)
}
struct Uniforms {
    var view = SIMD4<Float>()       // px per unit, height px, prim count, time
    var headC = SIMD4<Float>(), headF = SIMD4<Float>(), headL = SIMD4<Float>(), headU = SIMD4<Float>()
    var fur = SIMD4<Float>(), fur2 = SIMD4<Float>(), eye = SIMD4<Float>(), pupil = SIMD4<Float>(), outline = SIMD4<Float>()
    var line = SIMD4<Float>(), inner = SIMD4<Float>(), acc = SIMD4<Float>()
    var p1 = SIMD4<Float>()         // pattern, outline width, eye mode, eye open
    var p2 = SIMD4<Float>()         // mouth, spinner (-1 = none), nose, eye size
    var p3 = SIMD4<Float>()         // shadow alpha, pupil size, animal, unused
}
enum Part: Float { case body = 0, neck, head, foreleg, forelow, hindleg, hindlow, paw, ear, tail, acc, white, muzzle, mane, tailTuft }

struct RigFrame {
    var prims: [Prim] = []
    var u = Uniforms()
    var head = V2(), earTop = V2(), paw = V2()
    var bones: [[V2]] = []
}

func projectGround(_ x: Float, _ y: Float) -> V2 { V2(x, y * camS) }

func buildRig(_ pose: Pose, style s: Style, heading: Float, eyes: EyeMode, spinner: Float, time: Float, shadow: Float = 1, wind: Float = 0) -> RigFrame {
    var out = RigFrame()
    let ch = cos(heading), sh = sin(heading)
    let cx = cos(pose.rollX), sx = sin(pose.rollX), cy = cos(pose.rollY), sy = sin(pose.rollY)
    let pivot: Float = 23
    let rolling = abs(pose.rollX) > 0.01 || abs(pose.rollY) > 0.01

    func rot(_ v: V3) -> V3 {
        guard rolling else { return v }
        let a = V3(v.x * cy + v.z * sy, v.y, -v.x * sy + v.z * cy)
        return V3(a.x, a.y * cx - a.z * sx, a.y * sx + a.z * cx)
    }
    func world(_ p: V3) -> V3 {
        var q = p; q.z -= pivot; q = rot(q); q.z += pivot
        let ms = pose.melt * 0.44
        q.x *= (1 - pose.squash * 0.5) * (1 + ms * 0.65); q.y *= (1 - pose.squash * 0.5) * (1 + ms * 0.65)
        q.z = q.z * (1 + pose.squash) * (1 - ms) + pose.lift
        return V3(q.x * ch - q.y * sh, q.x * sh + q.y * ch, q.z)
    }
    func viewDir(_ d: V3) -> V3 {
        let q = rot(d), w = V3(q.x * ch - q.y * sh, q.x * sh + q.y * ch, q.z)
        return V3(w.x, w.y * camS + w.z * camC, -w.y * camC + w.z * camS)
    }
    func proj(_ w: V3) -> V3 { V3(w.x + originU.x, w.y * camS + w.z * camC + originU.y, -w.y * camC + w.z * camS) }
    func ground(_ w: V3) -> V2 { V2(w.x + w.z * 0.24 + originU.x, (w.y - w.z * 0.02) * camS + originU.y - 1) }
    func flat(_ p: V3) -> V2 { let q = proj(world(p)); return V2(q.x, q.y) }

    func add(_ a: V3, _ ra: Float, _ b: V3, _ rb: Float, _ part: Part, k: Float, up: V3 = V3(0, 0, 1), t0: Float = 0, t1: Float = 1, side: Float = 0) {
        let wa = world(a), wb = world(b), pa = proj(wa), pb = proj(wb), ga = ground(wa), gb = ground(wb), u = viewDir(up)
        out.prims.append(Prim(a: SIMD4(pa, ra), b: SIMD4(pb, rb), sh: SIMD4(ga.x, ga.y, gb.x, gb.y), up: SIMD4(u, k), info: SIMD4(part.rawValue, t0, t1, side)))
    }

    // Torso
    let isCat = s.animal == .cat, isTiger = s.animal == .tiger, isLion = s.animal == .lion, isBigCat = isTiger || isLion
    let isMaltese = s.animal == .maltese, isGolden = s.animal == .golden, isLinePuppy = isMaltese || isGolden
    let lpTorsoUp: Float = isLinePuppy ? smooth(((pose.chest.z - pose.hip.z) - 4) / 11) : 0
    let lpArmUp: Float = isLinePuppy ? smooth((max(pose.fl.z, pose.fr.z) - 10) / 12) : 0
    let lpBiped: Float = lpTorsoUp * lpArmUp
    let rollMag = max(abs(pose.rollX), abs(pose.rollY))
    let compactW: Float = (isCat || isTiger) ? clamp01(1 - pose.tuck * 2) * (1 - smooth((rollMag - 0.05) / 0.2)) : 0
    let sitW: Float = compactW * smooth((24 - pose.hip.z) / 6) * smooth((pose.chest.z - 29) / 8)
    let hipPos = pose.hip
    let axis = simd_normalize(pose.chest - hipPos + V3(0, 0, 0.001))
    let dorsal = simd_normalize(V3(-axis.z, 0, axis.x) + V3(0, 0, 0.001))
    let hr = pose.hipR * s.chub * (isCat ? mix(1.07, 1.18, sitW) : (isBigCat ? mix(1.05, 1.12, sitW) : (isLinePuppy ? 1.06 : 1)))
    let cr = pose.chestR * s.chub * (isCat ? mix(1.06, 0.96, sitW) : (isBigCat ? mix(1.07, 0.98, sitW) : (isLinePuppy ? 1.02 : 1)))
    add(hipPos, hr, pose.chest, cr, .body, k: 0, up: dorsal)
    if sitW > 0.02 {
        // Wide smooth A-frame bell base when sitting; side=2 marks silhouette/shading helper so longitudinal markings stay on pr[0].
        let bw: Float = (isTiger ? 9.2 : 10.2) * s.chub * sitW
        let br: Float = max(2.0, (isTiger ? 13.4 : 14.0) * s.chub * (0.45 + 0.55 * sitW))
        add(hipPos + V3(4.5, -bw, -3.5), br, hipPos + V3(4.5, bw, -3.5), br, .body, k: 11.5 * sitW, up: dorsal, side: 2)
        if isCat {
            add(hipPos + V3(3.0, -bw * 0.65, 6), br * 0.88, hipPos + V3(3.0, bw * 0.65, 6), br * 0.88, .body, k: 12.0 * sitW, up: dorsal, side: 2)
        }
    }

    // Head frame
    let cyaw = cos(pose.headYaw), syaw = sin(pose.headYaw), cp = cos(pose.headPitch), sp = sin(pose.headPitch), cr2 = cos(pose.headRoll), sr = sin(pose.headRoll)
    let F = V3(cyaw * cp, syaw * cp, sp), L0 = V3(-syaw, cyaw, 0), U0 = simd_cross(F, L0)
    let L = L0 * cr2 + U0 * sr, U = U0 * cr2 - L0 * sr
    let hs = max(0.4, s.head) * (isTiger || isMaltese ? 1.18 : (isCat || isLion || isGolden ? 1.16 : 1.1))
    let headPos = pose.head + V3(0, 0, (isCat ? -4.5 : (isTiger ? -2.2 : 0)) * sitW)
    func H(_ f: Float, _ l: Float, _ u: Float) -> V3 { headPos + (F * f + L * l + U * u) * hs }
    let neckEnd = simd_mix(pose.chest, headPos, V3(repeating: 0.56))
    let R = (isBigCat || isLinePuppy ? 20.0 : (isCat ? 19.8 : 19)) * hs
    if isCat {
        add(pose.chest, cr * mix(0.94, 0.90, sitW), neckEnd, mix(13.4, 11.8, sitW) * hs, .neck, k: mix(10.5, 9.0, sitW), up: dorsal)
        add(H(-0.4, 0, 1.0), 18.2 * hs, H(1.5, 0, -1.6), 17.4 * hs, .head, k: 10.0, up: U)
        add(H(0.8, -3.4, -2.6), 15.0 * hs, H(0.8, 3.4, -2.6), 15.0 * hs, .head, k: 10.5, up: U)
    } else if isLinePuppy {
        add(pose.chest, cr * 0.94, neckEnd, 14.0 * hs, .neck, k: 10.5, up: dorsal)
        if isMaltese {
            add(H(-0.4, 0, 1.0), 17.8 * hs, H(1.0, 0, -1.6), 17.4 * hs, .head, k: 10.0, up: U)
            add(H(0.4, -6.2, -1.8), 14.2 * hs, H(0.4, 6.2, -1.8), 14.2 * hs, .head, k: 10.5, up: U)
        } else {
            add(H(-0.5, 0, 1.5), 17.4 * hs, H(1.0, 0, -1.5), 16.8 * hs, .head, k: 9.5, up: U)
            add(H(1.0, -5.2, -3.2), 13.8 * hs, H(1.0, 5.2, -3.2), 13.8 * hs, .head, k: 10.0, up: U)
        }
    } else if isBigCat {
        add(pose.chest, cr * 0.95, neckEnd, 13.6 * hs, .neck, k: 10.0, up: dorsal)
        add(H(-0.6, 0, 1.0), 18.4 * hs, H(1.4, 0, -1.6), 17.6 * hs, .head, k: 10.0, up: U)
        add(H(1.0, -4.6, -2.8), 14.8 * hs, H(1.0, 4.6, -2.8), 14.8 * hs, .head, k: 10.5, up: U)
        // Soft plush big-cat muzzle pads
        add(H(11.4, -2.4, -5.2), 7.5 * hs, H(11.4, 2.4, -5.2), 7.5 * hs, .muzzle, k: 5.5, up: U)
        if isLion {
            // Fluffy 3D scalloped radial mane that puffs up when roaring or shaking and trails slightly in wind!
            let mp = max(0.75, pose.manePuff) * (0.85 + 0.15 * min(2.2, max(0.6, s.fluff)))
            let ringR: Float = 18.0 * mp
            let windLag: Float = -wind * 2.4
            let puffs = 12
            for i in 0..<puffs {
                let ang = Float(i) / Float(puffs) * 2 * .pi + 0.14
                let alt: Float = (i % 2 == 0) ? 1.07 : 0.96
                let rad: Float = (9.5 + (i % 2 == 0 ? 1.15 : 0.0)) * hs * (0.84 + 0.16 * mp)
                let pCenter = H(-5.8 + windLag * 0.5, cos(ang) * ringR * alt, sin(ang) * ringR * alt - 1.0)
                let pBack = H(-12.5 + windLag, cos(ang) * ringR * 0.86, sin(ang) * ringR * 0.86 - 1.8)
                add(pCenter, rad, pBack, rad * 0.92, .mane, k: 4.4, up: U)
            }
            add(H(-4.0, -5.5, -14.8 * mp), 10.4 * hs * mp, H(-4.0, 5.5, -14.8 * mp), 10.4 * hs * mp, .mane, k: 5.5, up: U)
        }
    } else {
        add(pose.chest, cr * 0.92, neckEnd, 13 * hs, .neck, k: 9, up: dorsal)
        add(H(-1.5, 0, 2), 18 * hs, H(3, 0, -3), 16 * hs, .head, k: 8, up: U)
    }
    if s.animal == .fox || s.animal == .dog { add(H(8, 0, -6), 10 * hs, H(s.animal == .fox ? 23 : 19, 0, -7), (s.animal == .fox ? 3.2 : 7) * hs, .muzzle, k: 5, up: U) }
    if s.animal == .bear { add(H(8, 0, -6), 9 * hs, H(15, 0, -6), 7 * hs, .muzzle, k: 3, up: U) }

    // Ears
    let e = max(0.2, s.ears), back = pose.earBack
    var earTips: [V3] = []
    for side in [Float(1), -1] {
        switch s.animal {
        case .bunny:
            let flop = 0.12 + back * 0.7
            let mid = H(-3 - 18 * flop, side * 9, 12 + 22 * e), tip = H(-4 - 46 * flop, side * (11 + 6 * flop), 10 + 46 * e * (1 - flop * 0.5))
            add(H(-1, side * 7, 11), 6, mid, 7.2, .ear, k: 5, up: F, t0: 0, t1: 0.5, side: side)
            add(mid, 7.2, tip, 3.6, .ear, k: 3, up: F, t0: 0.5, t1: 1, side: side)
            earTips.append(tip)
        case .bear:
            let tip = H(-3 - 4 * back, side * 14, 17)
            add(H(-2, side * 12, 12), 7 * e, tip, 7 * e, .ear, k: 2, up: F, side: side)
            earTips.append(tip)
        case .dog:
            let tip = H(-3 - 6 * back, side * 20, 6)
            add(H(-2, side * 13, 12), 6, tip, 7.5 * e, .ear, k: 3, up: F, t1: 0.5, side: side)
            add(tip, 7.5 * e, H(-2 - 12 * back, side * 21, 6 - 15 * e), 6 * e, .ear, k: 2, up: F, t0: 0.5, side: side)
            earTips.append(H(-2, side * 13, 18))
        case .maltese:
            let bounce = max(0, back)
            let eRoot = H(-0.5, side * 14.5, 10.2)
            let eTip  = H(0.5, side * (21.5 + 4.5 * bounce), 4.0 + (7.5 * bounce) - (e - 1) * 5)
            add(eRoot, 5.4 * hs, eTip, 5.8 * hs, .ear, k: 4.5, up: F, side: side)
            earTips.append(eRoot + U * 8.0 * hs)
        case .golden:
            let bounce = max(0, back)
            let eRoot = H(-0.8, side * 11.2, 7.2)
            let eTip  = H(0.8, side * (17.2 + 6.5 * bounce), -9.2 * e + 9.0 * bounce)
            add(eRoot, 5.8 * hs, eTip, 6.4 * hs, .ear, k: 5.5, up: F, side: side)
            earTips.append(eRoot + U * 8.0 * hs)
        case .tiger, .lion:
            let fwd: Float = isLion ? 0.6 : -1.5
            let earBase = H(fwd - 3 * back, side * 12.2, 11.8)
            let earTip = H(fwd - 0.6 - 5 * back, side * (13.6 + 1.5 * back), 16.8 - 2.5 * back)
            let er: Float = (isLion ? 7.0 : 7.6) * hs * (0.72 + 0.28 * e)
            add(earBase, er * 0.95, earTip, er, .ear, k: 3.5, up: F, side: side)
            earTips.append(earTip + U * er * 0.5)
        default:
            // Cat ears use a single smooth convex leaf-cone in the shader (zero segment facets).
            if isCat {
                let hatTrim: Float = s.accessory == .santa ? 0.85 : 1.0
                let invTrim: Float = rolling ? 0.88 : 1.0
                let tall = (26.8 - 6.5 * back) * e * (1 - pose.tuck * 0.55) * hatTrim * invTrim, es = hs * 0.94
                let base = H(-0.8, side * 9.0, 6.8)
                let tip = H(-2.6 - 10 * back, side * (11.0 + 4.5 * back), 8.5 + tall)
                add(base, 10.6 * es, tip, (2.0 + pose.tuck * 3) * es, .ear, k: 6.2, up: F, t0: 0, t1: 1, side: side)
                earTips.append(tip)
            } else {
                let tall = (24 - 6 * back) * e * (1 - pose.tuck * 0.55)
                let mid = H(-2.5 - 4 * back, side * (11 + 2 * back), 9 + tall * 0.5), tip = H(-4 - 11 * back, side * (13 + 6 * back), 9 + tall)
                add(H(-2, side * 9, 7), 10.5, mid, 6.9, .ear, k: 6, up: F, t0: 0, t1: 0.5, side: side)
                add(mid, 6.9, tip, 1.5 + pose.tuck * 3, .ear, k: 5, up: F, t0: 0.5, t1: 1, side: side)
                earTips.append(tip)
            }
        }
    }

    // Legs: shoulder -> knee -> paw
    func leg(_ root: V3, _ paw: V3, front: Bool) {
        let bend: Float = isLinePuppy ? (front ? 1.5 : 0.8) : (front ? (isCat ? -1.2 : -2) : (isCat ? 3.2 : 4))
        let knee = simd_mix(root, paw, V3(repeating: 0.52)) + V3(bend, 0, 0)
        let foot = paw + V3(isLinePuppy ? (front ? 1.2 : 2.2) : (isCat ? mix(1.8, 0.5, sitW) : 3.2), 0, 0)
        if isCat {
            let r0 = mix(front ? 8.6 : 9.8, 7.2, sitW)
            let r1 = mix(front ? 7.0 : 7.4, 6.4, sitW)
            let r2 = mix(6.7, 6.0, sitW)
            add(root, r0, knee, r1, front ? .foreleg : .hindleg, k: mix(6.8, 8.0, sitW), t1: 0.5)
            add(knee, r1, paw, r2, front ? .forelow : .hindlow, k: 4.0, t0: 0.5)
            add(paw, r2, foot, r2 - 0.2, .paw, k: 2.0)
        } else if isBigCat {
            let sc = 0.96 * max(0.75, s.chub)
            let r0 = mix(front ? 9.2 : 10.2, 8.0, sitW) * sc
            let r1 = mix(front ? 7.6 : 8.0, 7.0, sitW) * sc
            let r2 = mix(7.3, 6.6, sitW) * sc
            add(root, r0, knee, r1, front ? .foreleg : .hindleg, k: mix(6.5, 7.6, sitW), t1: 0.5)
            add(knee, r1, paw, r2, front ? .forelow : .hindlow, k: 4.0, t0: 0.5)
            add(paw, r2, foot, r2 - 0.15, .paw, k: 2.0)
        } else if isLinePuppy {
            // Smoothly blends between crisp four-legged stubby puppy legs (lpBiped=0) and upright waving arms/feet (lpBiped=1)!
            let r0: Float = front ? mix(5.8, 5.6, lpBiped) : mix(6.0, 6.6, lpTorsoUp)
            let r1: Float = front ? mix(5.4, 5.2, lpBiped) : mix(5.5, 5.8, lpTorsoUp)
            let r2: Float = front ? mix(5.2, 5.0, lpBiped) : mix(5.3, 5.6, lpTorsoUp)
            let kb: Float = front ? mix(2.6, 2.4, lpBiped) : mix(2.8, 3.2, lpTorsoUp)
            add(root, r0, knee, r1, front ? .foreleg : .hindleg, k: kb, t1: 0.5)
            add(knee, r1, paw, r2, front ? .forelow : .hindlow, k: 2.0, t0: 0.5)
            add(paw, r2, foot, r2 - 0.1, .paw, k: 1.4)
        } else {
            add(root, front ? 8 : 9.4, knee, 6.7, front ? .foreleg : .hindleg, k: 6, t1: 0.5)
            add(knee, 6.7, paw, 6, front ? .forelow : .hindlow, k: 4, t0: 0.5)
            add(paw, 6.2, foot, 6, .paw, k: 2)
        }
        out.bones.append([flat(root), flat(knee), flat(paw), flat(foot)])
    }
    let fSpread: Float = compactW * mix(2.2, 0, sitW)
    let hSpread: Float = compactW * mix(1.0, 2.5, sitW)
    let sitFootLift = V3(-2.5, 0, 3.2) * sitW
    let sitHindLift = V3(-2.0, 0, 2.5) * sitW
    let flPos = pose.fl + V3(0, fSpread, 0) + sitFootLift
    let frPos = pose.fr + V3(0, -fSpread, 0) + sitFootLift
    let hlPos = pose.hl + V3(0, hSpread, 0) + sitHindLift
    let hrPos = pose.hr + V3(0, -hSpread, 0) + sitHindLift
    if isLinePuppy {
        // Smoothly shifts from under-body quadruped puppy legs to side-mounted upright arms & spaced feet with zero popping!
        let shY = mix(7.6, 12.0, lpBiped) * s.chub
        let shZ = mix(-5.0, -1.0, lpBiped)
        let hpX = mix(-2.0, 0.0, lpTorsoUp)
        let hpY = mix(7.8, 9.2, lpTorsoUp) * s.chub
        leg(pose.chest + V3(3, shY, shZ), flPos, front: true)
        leg(pose.chest + V3(3, -shY, shZ), frPos, front: true)
        leg(hipPos + V3(hpX, hpY, -5), hlPos, front: false)
        leg(hipPos + V3(hpX, -hpY, -5), hrPos, front: false)
    } else {
        let shY: Float = isCat ? 6.2 : 6.0
        let hipY: Float = isCat ? 7.0 : 7.0
        leg(pose.chest + V3(0, shY + fSpread * 0.5, -3), flPos, front: true)
        leg(pose.chest + V3(0, -shY - fSpread * 0.5, -3), frPos, front: true)
        leg(hipPos + V3(-1, hipY + hSpread * 0.5, -3), hlPos, front: false)
        leg(hipPos + V3(-1, -hipY - hSpread * 0.5, -3), hrPos, front: false)
    }

    // Tail
    var tp = hipPos + pose.tailBase, el = pose.tailUp, sd = pose.tailSide
    var tailBones = [flat(hipPos), flat(tp)]
    let short = s.animal == .bunny || s.animal == .bear
    if short {
        let n = pose.hip + V3(-hr * 0.95, 0, 4)
        add(n, 7 * s.tail, n + V3(-1, 0, 1), 7 * s.tail, s.animal == .bunny ? .white : .tail, k: 1)
    } else if isLinePuppy {
        let n = 6, seg = (isGolden ? 24.0 : 17.5) * s.tail * (1 - pose.tuck * 0.45) / Float(n)
        for i in 0..<n {
            let dir = V3(-cos(el) * cos(sd), cos(el) * sin(sd), sin(el))
            var q = tp + dir * seg
            if !rolling { q.z = max(q.z, 4.5) }
            let t0 = Float(i) / Float(n), t1 = Float(i + 1) / Float(n)
            add(tp, 5.0 - 1.4 * t0, q, 5.0 - 1.4 * t1, .tail, k: i == 0 ? 7.0 : 2.2, up: V3(-1, 0, 0), t0: t0, t1: t1)
            tp = q; tailBones.append(flat(q))
            el += pose.tailCurl * 0.42; sd += (pose.tailSideCurl + pose.tailWave * sin(time * 9.0)) * 0.42
        }
    } else {
        let n = 18, seg = (isTiger ? 66 : (isCat ? 64 : (isLion ? 56 : 60))) * s.tail * (1 - pose.tuck * 0.55) / Float(n)
        for i in 0..<n {
            let dir = V3(-cos(el) * cos(sd), cos(el) * sin(sd), sin(el))
            var q = tp + dir * seg
            if !rolling { q.z = max(q.z, 4.5) }
            let t0 = Float(i) / Float(n), t1 = Float(i + 1) / Float(n)
            func rad(_ t: Float) -> Float {
                let thin = isTiger ? (5.8 - 1.9 * t) : (isLion ? (4.6 - 1.8 * t) : (isCat ? (5.2 - 3.0 * t) : (5.2 - 2.2 * t)))
                let fl = isLion ? 0.0 : (s.fluff - 1) * 4.2 * sin(.pi * min(1, 0.12 + t * 0.86))
                return thin + fl + (t == 0 ? 0.8 : 0)
            }
            add(tp, rad(t0), q, rad(t1), .tail, k: i == 0 ? (isCat || isBigCat ? 9.2 : 7) : (isCat || isBigCat ? 2.3 : 1.5), up: V3(-1, 0, 0), t0: t0, t1: t1)
            tp = q; tailBones.append(flat(q))
            // Curls more towards the tip, with a slow wave running down it.
            let u = Float(i) / Float(n - 1), share = 7 / Float(n) * (0.55 + 0.9 * u)
            el += pose.tailCurl * 1.16 * share; sd += (pose.tailSideCurl + pose.tailWave * sin(time * 3.2 - u * 3.4)) * share
        }
        if isLion {
            let dir = V3(-cos(el) * cos(sd), cos(el) * sin(sd), sin(el))
            let tf = 0.82 + 0.18 * min(2.2, max(0.6, s.fluff))
            let q1 = tp + dir * (7.2 * s.tail * (1 - pose.tuck * 0.4))
            let q2 = q1 + dir * (5.2 * s.tail * (1 - pose.tuck * 0.4))
            add(tp, 5.6 * tf, q1, 8.2 * tf, .tailTuft, k: 2.5, up: V3(0, 0, 1))
            add(q1, 7.6 * tf, q2, 3.0 * tf, .tailTuft, k: 2.0, up: V3(0, 0, 1))
            tailBones.append(flat(q1)); tailBones.append(flat(q2))
        }
    }

    // Accessories
    switch s.accessory {
    case .none: break
    case .collar, .bow:
        let lpColT = mix(0.45, 0.44, lpTorsoUp)
        let lpColR = mix(16.2, 15.4, lpTorsoUp)
        let n = simd_mix(pose.chest, headPos, V3(repeating: isLinePuppy ? lpColT : (isCat || isBigCat ? 0.34 : 0.42))), f = simd_normalize(headPos - pose.chest)
        let fw = simd_normalize(V3(f.z, 0, -f.x) + V3(0.001, 0, 0)), r = (isLinePuppy ? lpColR : (isBigCat ? 15.2 : (isCat ? 14.2 : 12.6))) * max(s.chub, hs)
        var prev = n + fw * r * 0.9
        for i in 1...10 {
            let a = Float(i) / 10 * 2 * .pi, q = n + (fw * cos(a) * 0.9 + V3(0, 1, 0) * sin(a)) * r
            add(prev, 2.6, q, 2.6, .acc, k: 0); prev = q
        }
        let c = n + fw * (r + 2.5) - f * 1
        if s.accessory == .collar { if !isLinePuppy { add(c - f * 2.5, 4, c - f * 3, 4, .white, k: 0) } }
        else {
            for y in [Float(1), -1] { add(c + V3(0, y * 1, 0), 1.6, c + V3(0, y * 8.5, 0) + f * 0.5, 5, .acc, k: 0) }
            add(c + fw * 2, 2.6, c + fw * 2, 2.5, .white, k: 0)
        }
    case .cape:
        // Three soft strands from the shoulders, close enough to read as one cloth.
        let back = simd_normalize(pose.hip - pose.chest), n = simd_mix(pose.chest, pose.head, V3(repeating: 0.3))
        for y in [Float(0), -1, 1] {
            let flap = sin(time * (4 + 13 * wind) + y * 1.3) * (0.6 + 4.4 * wind)
            let a = n + V3(-3, y * 7, 3), b = simd_mix(pose.chest, pose.hip, V3(repeating: 0.55)) + dorsal * (hr + 1.5 + 5 * wind) + V3(0, y * 9, flap * 0.4)
            var c = pose.hip + dorsal * (hr + 0.5 + 9 * wind) + back * (6 + 10 * wind) + V3(0, y * 12, flap)
            var d = c + simd_mix(V3(-5, y * 2, -14), V3(-19, y * 3, 3) + V3(0, 0, -flap * 1.7), V3(repeating: wind))
            if !rolling { c.z = max(c.z, 7); d.z = max(d.z, 5) }
            add(a, 5, b, 5.5, .acc, k: 3); add(b, 5.5, c, 6, .acc, k: 3); add(c, 6, d, 5, .acc, k: 3)
        }
        let f = simd_normalize(headPos - pose.chest), fw = simd_normalize(V3(f.z, 0, -f.x) + V3(0.001, 0, 0)), r = (isCat ? 13.6 : 12.4) * max(s.chub, hs), o = simd_mix(pose.chest, headPos, V3(repeating: 0.4))
        var prev = o + fw * r * 0.9
        for i in 1...10 { let g = Float(i) / 10 * 2 * .pi, q = o + (fw * cos(g) * 0.9 + V3(0, 1, 0) * sin(g)) * r; add(prev, 2.8, q, 2.8, .acc, k: 0); prev = q }
    case .santa:
        let tilt = sin(time * 2) * 2, hz: Float = isLion ? 21.0 : (isCat || isTiger ? 16.5 : 14.5)
        var prev = H(1, 12.5, hz)
        for i in 1...10 { let a = Float(i) / 10 * 2 * .pi, q = H(1 + 10 * -sin(a), 12.5 * cos(a), hz); add(prev, 3.6, q, 3.6, .white, k: 0); prev = q }
        add(H(0, 0, hz + 2.5), 11.5, H(-5, 4, hz + 18.5), 5.5, .acc, k: 0)
        add(H(-5, 4, hz + 18.5), 5.5, H(-12, 14 + tilt, hz + 19.5), 2.6, .acc, k: 1)
        add(H(-13, 18 + tilt, hz + 15.5), 4.8, H(-13, 18 + tilt, hz + 15.6), 4.8, .white, k: 0)
    }

    // Face frame, colours and switches for the shader
    let hc = proj(world(H(1.2, 0, 0)))
    let furC = NSColorCache.rgba(s.fur), lum = simd_dot(V3(furC.x, furC.y, furC.z), V3(0.3, 0.59, 0.11))
    out.u.headC = SIMD4(hc, R)
    out.u.headF = SIMD4(viewDir(F), 0); out.u.headL = SIMD4(viewDir(L), 0); out.u.headU = SIMD4(viewDir(U), 0)
    out.u.fur = furC; out.u.fur2 = NSColorCache.rgba(s.fur2); out.u.eye = NSColorCache.rgba(s.eye); out.u.pupil = NSColorCache.rgba(s.pupil)
    out.u.outline = NSColorCache.rgba(s.outline); out.u.inner = NSColorCache.rgba(s.inner); out.u.acc = NSColorCache.rgba(s.accessoryColor)
    let l3 = V3(furC.x, furC.y, furC.z)
    out.u.line = SIMD4(lum < 0.25 ? l3 + (V3(repeating: 1) - l3) * 0.22 : l3 * 0.74, 1)
    let blushA: Float = isLinePuppy ? ((eyes == .happy || eyes == .dizzy || pose.mouth > 0.15 || pose.melt > 0.2) ? 1.0 : 0.0) : 0.0
    out.u.p1 = SIMD4(Float(s.pattern.rawValue), (isCat || isBigCat ? 4.2 : (isLinePuppy ? 2.6 : 3.4)) * max(0, s.outlineWidth), eyes.rawValue, pose.eyeOpen)
    out.u.p2 = SIMD4(pose.mouth, spinner, s.nose ? 1 : 0, max(0.3, s.eyeSize))
    out.u.p3 = SIMD4(0.17 * shadow, clamp01(s.pupilSize), Float(Animal.allCases.firstIndex(of: s.animal)!), blushA)
    out.u.view.z = Float(out.prims.count); out.u.view.w = time
    out.head = V2(hc.x, hc.y)
    let e1 = flat(earTips.first ?? H(-4, 13, 38)), e2 = flat(earTips.last ?? H(-4, -13, 38))
    out.earTop = V2(hc.x, max(e1.y, e2.y))
    let lead = clamp01((frPos.x - flPos.x) / 12 + 0.5)
    out.paw = flat(simd_mix(flPos, frPos, V3(repeating: lead)) + V3(5, 0, -4))
    out.bones.append(tailBones)
    out.bones.append([flat(hipPos), flat(simd_mix(hipPos, pose.chest, V3(repeating: 0.5))), flat(pose.chest), flat(neckEnd), flat(headPos)])
    out.bones.append([flat(headPos), flat(H(-2, 9, 14)), e1]); out.bones.append([flat(headPos), flat(H(-2, -9, 14)), e2])
    return out
}

import AppKit
enum NSColorCache {
    private static var map: [String: SIMD4<Float>] = [:]
    static func rgba(_ h: String) -> SIMD4<Float> {
        if let c = map[h] { return c }
        if map.count > 400 { map.removeAll() }
        let c = NSColor(hex: h).rgba; map[h] = c; return c
    }
}
