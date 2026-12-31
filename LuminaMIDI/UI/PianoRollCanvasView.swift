import SwiftUI
import UIKit

// MARK: - 60fps Particle Engine (Key-Strike Sparks + Kimi Meteor Comet Dust)
final class RollParticleEngine {
    struct Spark {
        var x: CGFloat
        var y: CGFloat
        var vx: CGFloat
        var vy: CGFloat
        var life: CGFloat
        var maxLife: CGFloat
        var radius: CGFloat
        var color: Color
    }

    var sparks: [Spark] = []
    var lastTime: Double = 0
    var prevActivePitches: Set<Int> = []

    func step(now: Double, horizontal: Bool) {
        let dt = lastTime > 0 ? CGFloat(min(0.05, max(0.004, now - lastTime))) : 0.016
        lastTime = now
        var next: [Spark] = []
        next.reserveCapacity(sparks.count)
        for var s in sparks {
            s.life -= dt
            if s.life > 0 {
                s.x += s.vx * dt
                s.y += s.vy * dt
                if horizontal {
                    s.vx *= 0.94
                } else {
                    s.vy += 90 * dt // subtle gravity arc
                }
                next.append(s)
            }
        }
        sparks = next
    }

    func emitBurst(x: CGFloat, y: CGFloat, color: Color, horizontal: Bool, count: Int = 7) {
        guard sparks.count < 260 else { return }
        for _ in 0..<count {
            let ang: CGFloat
            if horizontal {
                ang = CGFloat.random(in: -0.9...0.9)
            } else {
                ang = CGFloat.random(in: -CGFloat.pi * 0.88 ... -CGFloat.pi * 0.12)
            }
            let spd = CGFloat.random(in: 45...145)
            sparks.append(Spark(
                x: x + CGFloat.random(in: -3...3),
                y: y + CGFloat.random(in: -2...2),
                vx: cos(ang) * spd,
                vy: sin(ang) * spd,
                life: CGFloat.random(in: 0.35...0.75),
                maxLife: 0.75,
                radius: CGFloat.random(in: 1.4...2.8),
                color: color
            ))
        }
    }

    func emitCometDust(x: CGFloat, y: CGFloat, color: Color) {
        guard sparks.count < 260 else { return }
        sparks.append(Spark(
            x: x + CGFloat.random(in: -2.5...2.5),
            y: y + CGFloat.random(in: -2.5...2.5),
            vx: CGFloat.random(in: -14...14),
            vy: CGFloat.random(in: -22 ... -6),
            life: CGFloat.random(in: 0.25...0.55),
            maxLife: 0.55,
            radius: CGFloat.random(in: 1.0...2.0),
            color: color
        ))
    }
}

// MARK: - True Polyphonic Multi-Touch UIKit Overlay for Live Piano Playing + Free 3D Orbit
struct MultiTouchPianoOverlay: UIViewRepresentable {
    var onTouchesUpdated: ([CGPoint], CGSize) -> Void
    var onOrbitDrag: (CGPoint, Bool) -> Void
    var onDoubleTap: () -> Void

    func makeUIView(context: Context) -> MultiTouchPianoUIView {
        let v = MultiTouchPianoUIView()
        v.isMultipleTouchEnabled = true
        v.backgroundColor = .clear
        v.onTouchesUpdated = onTouchesUpdated
        v.onOrbitDrag = onOrbitDrag
        v.onDoubleTap = onDoubleTap
        return v
    }

    func updateUIView(_ uiView: MultiTouchPianoUIView, context: Context) {
        uiView.onTouchesUpdated = onTouchesUpdated
        uiView.onOrbitDrag = onOrbitDrag
        uiView.onDoubleTap = onDoubleTap
    }
}

final class MultiTouchPianoUIView: UIView {
    var onTouchesUpdated: (([CGPoint], CGSize) -> Void)?
    var onOrbitDrag: ((CGPoint, Bool) -> Void)?
    var onDoubleTap: (() -> Void)?

    private var activeTouches: Set<UITouch> = []
    private var orbitTouch: UITouch? = nil
    private var orbitStart: CGPoint = .zero

    private func emitAllTouches() {
        let pts = activeTouches.map { $0.location(in: self) }
        onTouchesUpdated?(pts, bounds.size)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            if t.tapCount == 2 {
                onDoubleTap?()
            }
            activeTouches.insert(t)
            if orbitTouch == nil {
                orbitTouch = t
                orbitStart = t.location(in: self)
            }
        }
        emitAllTouches()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        emitAllTouches()
        if let ot = orbitTouch, touches.contains(ot) {
            let cur = ot.location(in: self)
            let delta = CGPoint(x: cur.x - orbitStart.x, y: cur.y - orbitStart.y)
            onOrbitDrag?(delta, false)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            activeTouches.remove(t)
            if t == orbitTouch {
                orbitTouch = nil
                onOrbitDrag?(.zero, true)
            }
        }
        emitAllTouches()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        touchesEnded(touches, with: event)
    }
}

// MARK: - Main Piano Roll & 3D Keyboard Canvas
struct PianoRollCanvasView: View {
    @EnvironmentObject var engine: IOSAudioEngine
    var bottomInset: CGFloat

    @State private var particleEngine = RollParticleEngine()
    @State private var dragStartYaw: Double = 0.0
    @State private var dragStartPitch: Double = 0.45

    private static let rayCos: [CGFloat] = (0..<16).map { CGFloat(cos(Double($0) * .pi / 8.0)) }
    private static let raySin: [CGFloat] = (0..<16).map { CGFloat(sin(Double($0) * .pi / 8.0)) }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                // 1. Deep Obsidian Canvas Base
                LinearGradient(
                    colors: [LuminaColors.bgDeep, LuminaColors.bgMid, LuminaColors.bgDeep],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()

                // 2. Custom Background Image
                if let bg = engine.backgroundImage {
                    Image(uiImage: bg)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .scaleEffect(engine.bgScale)
                        .offset(x: engine.bgOffsetX * size.width * 0.5, y: engine.bgOffsetY * size.height * 0.5)
                        .frame(width: size.width, height: size.height)
                        .clipped()
                        .overlay(Color.black.opacity(engine.bgDimAlpha))
                        .ignoresSafeArea()
                }

                // 3. Real-Time 2D/3D Piano Roll + 3D Keyboard + Particles Canvas
                TimelineView(.animation) { timeline in
                    let wallSec = timeline.date.timeIntervalSinceReferenceDate
                    Canvas { ctx, cSize in
                        guard cSize.width > 20 && cSize.height > 60 else { return }
                        particleEngine.step(now: wallSec, horizontal: engine.rollMode == .horizontal)
                        if engine.rollMode == .waterfall {
                            drawWaterfall(ctx: &ctx, size: cSize, wallSec: wallSec)
                        } else {
                            drawHorizontal(ctx: &ctx, size: cSize, wallSec: wallSec)
                        }
                        if engine.enableParticles {
                            drawSparks(ctx: &ctx)
                        }
                    }
                }

                // 4. Polyphonic Multi-Touch Layer (Keyboard chords + Free 3D Orbit)
                MultiTouchPianoOverlay(
                    onTouchesUpdated: { pts, sz in
                        handlePolyphonicTouches(points: pts, size: sz)
                    },
                    onOrbitDrag: { delta, ended in
                        if ended {
                            dragStartYaw = engine.freeYaw
                            dragStartPitch = engine.freePitch
                        } else if engine.view3D == .free3D && engine.manualPressedKeys.isEmpty {
                            let dx = Double(delta.x) / Double(max(1, size.width))
                            let dy = Double(delta.y) / Double(max(1, size.height))
                            engine.freeYaw = max(-0.65, min(0.65, dragStartYaw + dx * 1.1))
                            engine.freePitch = max(0.05, min(1.0, dragStartPitch + dy * 0.85))
                        }
                    },
                    onDoubleTap: {
                        if engine.view3D == .free3D {
                            engine.freeYaw = 0.0
                            engine.freePitch = 0.45
                            dragStartYaw = 0.0
                            dragStartPitch = 0.45
                        }
                    }
                )
                .simultaneousGesture(
                    MagnificationGesture().onChanged { scale in
                        let next = engine.lookaheadSec / Double(max(0.5, min(2.0, scale)))
                        engine.lookaheadSec = max(1.0, min(30.0, next))
                    }
                )
            }
        }
    }

    // MARK: - Key Range & Rects
    private func keyRange() -> (Int, Int) {
        if engine.full88Keys { return (21, 108) }
        guard let song = engine.song else { return (36, 84) }
        var lo = max(21, song.minPitch - 3)
        var hi = min(108, song.maxPitch + 3)
        if hi - lo < 36 {
            let mid = (lo + hi) / 2
            lo = max(21, mid - 18)
            hi = min(108, lo + 36)
        }
        while lo > 21 && GmInstruments.isBlackKey(lo) { lo -= 1 }
        while hi < 108 && GmInstruments.isBlackKey(hi) { hi += 1 }
        return (lo, hi)
    }

    private func buildWaterfallKeyRects(width: CGFloat, lo: Int, hi: Int) -> [Int: (x: CGFloat, w: CGFloat)] {
        var whiteCount = 0
        for p in lo...hi where !GmInstruments.isBlackKey(p) { whiteCount += 1 }
        let ww = width / CGFloat(max(1, whiteCount))
        let bw = ww * 0.62
        var rects: [Int: (CGFloat, CGFloat)] = [:]
        var wIdx = 0
        for p in lo...hi {
            if !GmInstruments.isBlackKey(p) {
                rects[p] = (CGFloat(wIdx) * ww, ww)
                wIdx += 1
            } else {
                rects[p] = (CGFloat(wIdx) * ww - bw * 0.5, bw)
            }
        }
        return rects
    }

    private func buildHorizontalKeyRects(height: CGFloat, lo: Int, hi: Int) -> [Int: (y: CGFloat, h: CGFloat)] {
        let count = max(1, hi - lo + 1)
        let kh = height / CGFloat(count)
        var rects: [Int: (CGFloat, CGFloat)] = [:]
        for p in lo...hi {
            let y = height - CGFloat(p - lo + 1) * kh
            rects[p] = (y, kh)
        }
        return rects
    }

    // MARK: - Polyphonic Multi-Touch Hit Testing
    private func handlePolyphonicTouches(points: [CGPoint], size: CGSize) {
        let (lo, hi) = keyRange()
        var newPitches: Set<Int> = []

        if engine.rollMode == .waterfall {
            let isLandscape = size.width > size.height
            let kbH: CGFloat = min(isLandscape ? 88 : 108, size.height * (isLandscape ? 0.20 : 0.145))
            let kbTop = size.height - bottomInset - kbH
            let rects = buildWaterfallKeyRects(width: size.width, lo: lo, hi: hi)
            let blackH = kbH * 0.62

            for pt in points {
                guard pt.y >= kbTop - 8 && pt.y <= kbTop + kbH + 6 else { continue }
                var hit: Int? = nil
                if pt.y <= kbTop + blackH {
                    for p in lo...hi where GmInstruments.isBlackKey(p) {
                        if let r = rects[p], pt.x >= r.x && pt.x <= r.x + r.w { hit = p; break }
                    }
                }
                if hit == nil {
                    for p in lo...hi where !GmInstruments.isBlackKey(p) {
                        if let r = rects[p], pt.x >= r.x && pt.x <= r.x + r.w { hit = p; break }
                    }
                }
                if let p = hit { newPitches.insert(p) }
            }
        } else {
            let usableH = max(1, size.height - bottomInset)
            let kbW: CGFloat = min(76, size.width * 0.14)
            let rects = buildHorizontalKeyRects(height: usableH, lo: lo, hi: hi)
            for pt in points {
                guard pt.x <= kbW + 8 && pt.y <= usableH else { continue }
                for p in lo...hi {
                    if let r = rects[p], pt.y >= r.y && pt.y <= r.y + r.h {
                        newPitches.insert(p); break
                    }
                }
            }
        }

        let oldPitches = engine.manualPressedKeys
        for p in oldPitches.subtracting(newPitches) {
            engine.manualNoteOff(pitch: p)
        }
        for p in newPitches.subtracting(oldPitches) {
            engine.manualNoteOn(pitch: p)
        }
    }

    // MARK: - Unified 3D Camera Parameters
    private func cameraParams(span: CGFloat, wallSec: Double) -> (kDepth: CGFloat, yawShift: CGFloat) {
        switch engine.view3D {
        case .flat2D: return (0.0001, 0)
        case .stage3D: return (0.90, 0)
        case .cockpit3D: return (1.85, 0)
        case .orbit3D: return (1.25, CGFloat(sin(wallSec * 0.45)) * span * 0.14)
        case .free3D:
            let k = CGFloat(0.25 + min(1.0, max(0.05, engine.freePitch)) * 2.15)
            let y = CGFloat(engine.freeYaw) * span * 0.55
            return (k, y)
        }
    }

    private func projectWaterfall(x: CGFloat, z: CGFloat, width: CGFloat, strikeY: CGFloat, kDepth: CGFloat, yawShift: CGFloat) -> CGPoint {
        if engine.view3D == .flat2D {
            return CGPoint(x: x, y: strikeY * (1.0 - z))
        }
        let scale = 1.0 / max(0.12, 1.0 + kDepth * z)
        let vx = width * 0.5 + yawShift
        let px = vx + (x - vx) * scale
        let py = strikeY * (1.0 - z * scale)
        return CGPoint(x: px, y: py)
    }

    private func projectWaterfallKey(x: CGFloat, dyBelowStrike: CGFloat, width: CGFloat, strikeY: CGFloat, kDepth: CGFloat, yawShift: CGFloat) -> CGPoint {
        if engine.view3D == .flat2D {
            return CGPoint(x: x, y: strikeY + dyBelowStrike)
        }
        let horizonDist = max(120, strikeY / max(0.15, kDepth))
        let scale = 1.0 + (dyBelowStrike / horizonDist) * 0.22
        let vx = width * 0.5 + yawShift
        let px = vx + (x - vx) * scale
        return CGPoint(x: px, y: strikeY + dyBelowStrike)
    }

    private func projectHorizontal(y: CGFloat, z: CGFloat, kbW: CGFloat, rollW: CGFloat, usableH: CGFloat, kDepth: CGFloat, yawShift: CGFloat) -> CGPoint {
        if engine.view3D == .flat2D {
            return CGPoint(x: kbW + z * rollW, y: y)
        }
        let scale = 1.0 / max(0.12, 1.0 + kDepth * z)
        let vy = usableH * 0.5 + yawShift
        let py = vy + (y - vy) * scale
        let px = kbW + (z * rollW) * scale
        return CGPoint(x: px, y: py)
    }

    private func projectHorizontalKey(y: CGFloat, dxLeftOfStrike: CGFloat, kbW: CGFloat, rollW: CGFloat, usableH: CGFloat, kDepth: CGFloat, yawShift: CGFloat) -> CGPoint {
        if engine.view3D == .flat2D {
            return CGPoint(x: kbW - dxLeftOfStrike, y: y)
        }
        let horizonDist = max(120, rollW / max(0.15, kDepth))
        let scale = 1.0 + (dxLeftOfStrike / horizonDist) * 0.22
        let vy = usableH * 0.5 + yawShift
        let py = vy + (y - vy) * scale
        return CGPoint(x: kbW - dxLeftOfStrike, y: py)
    }

    // MARK: - WATERFALL MODE
    private func drawWaterfall(ctx: inout GraphicsContext, size: CGSize, wallSec: Double) {
        let now = engine.positionSec
        let isLandscape = size.width > size.height
        let kbH: CGFloat = min(isLandscape ? 88 : 108, size.height * (isLandscape ? 0.20 : 0.145))
        let strikeY = max(80, size.height - bottomInset - kbH)
        let (lo, hi) = keyRange()
        let keyRects = buildWaterfallKeyRects(width: size.width, lo: lo, hi: hi)
        let lookahead = max(1.0, engine.lookaheadSec)
        let cam = cameraParams(span: size.width, wallSec: wallSec)

        // Subtle octave grid lines
        let gridCol = Color.white.opacity(0.055)
        for p in lo...hi where !GmInstruments.isBlackKey(p) && p % 12 == 0 {
            if let r = keyRects[p] {
                var gp = Path()
                gp.move(to: projectWaterfall(x: r.x, z: 1.0, width: size.width, strikeY: strikeY, kDepth: cam.kDepth, yawShift: cam.yawShift))
                gp.addLine(to: projectWaterfall(x: r.x, z: 0.0, width: size.width, strikeY: strikeY, kDepth: cam.kDepth, yawShift: cam.yawShift))
                ctx.stroke(gp, with: .color(gridCol), lineWidth: 0.9)
            }
        }

        var activeColors: [Int: Color] = [:]
        for p in engine.manualPressedKeys { activeColors[p] = LuminaColors.accentChampagne }

        if let song = engine.song {
            let winEnd = now + lookahead
            let firstIdx = binarySearchStart(notes: song.notes, minTime: now - 4.0)
            for i in firstIdx..<song.notes.count {
                let n = song.notes[i]
                if n.startSec > winEnd { break }
                if n.endSec < now - 0.06 || n.isPercussion { continue }
                if n.pitch < lo || n.pitch > hi { continue }
                if engine.tracks.indices.contains(n.trackIndex), !engine.tracks[n.trackIndex].visible { continue }
                guard let kr = keyRects[n.pitch] else { continue }

                let col = engine.tracks.indices.contains(n.trackIndex)
                    ? engine.tracks[n.trackIndex].color
                    : GmInstruments.colorForTrack(n.trackIndex, palette: engine.noteColorPalette)
                let isPlayingNow = (n.startSec <= now && n.endSec >= now)
                if isPlayingNow { activeColors[n.pitch] = col }

                let zHead = CGFloat(max(0.0, (n.startSec - now) / lookahead))
                let zTail = CGFloat(min(1.0, (n.endSec - now) / lookahead))
                if zTail <= zHead + 0.001 { continue }

                drawWaterfallNote(
                    ctx: &ctx, x: kr.x, w: kr.w, zHead: zHead, zTail: zTail,
                    width: size.width, strikeY: strikeY, kDepth: cam.kDepth, yawShift: cam.yawShift,
                    col: col, isPlayingNow: isPlayingNow
                )
            }
        }

        // Emit key-strike spark bursts for newly pressed keys (MIDI + Live Multi-Touch)
        let currentActive = Set(activeColors.keys)
        if engine.enableParticles {
            for p in currentActive.subtracting(particleEngine.prevActivePitches) {
                if let kr = keyRects[p], let col = activeColors[p] {
                    particleEngine.emitBurst(x: kr.x + kr.w * 0.5, y: strikeY, color: col, horizontal: false, count: 7)
                }
            }
        }
        particleEngine.prevActivePitches = currentActive

        // Glowing Strike Beam
        let beamRect = CGRect(x: 0, y: strikeY - 2.2, width: size.width, height: 2.5)
        ctx.fill(
            Path(beamRect),
            with: .linearGradient(
                Gradient(colors: [LuminaColors.accentPrimary.opacity(0.28), LuminaColors.accentChampagne.opacity(0.68), LuminaColors.accentPrimary.opacity(0.28)]),
                startPoint: CGPoint(x: 0, y: strikeY),
                endPoint: CGPoint(x: size.width, y: strikeY)
            )
        )

        // 3D Perspective-Aligned Bottom Piano Keyboard
        drawBottomPianoKeyboard3D(
            ctx: &ctx, width: size.width, yStart: strikeY, kbH: kbH,
            lo: lo, hi: hi, keyRects: keyRects, activeColors: activeColors,
            kDepth: cam.kDepth, yawShift: cam.yawShift
        )
    }

    private func drawWaterfallNote(
        ctx: inout GraphicsContext,
        x: CGFloat, w: CGFloat, zHead: CGFloat, zTail: CGFloat,
        width: CGFloat, strikeY: CGFloat, kDepth: CGFloat, yawShift: CGFloat,
        col: Color, isPlayingNow: Bool
    ) {
        let pad: CGFloat = max(0.8, w * 0.07)
        let x0 = x + pad
        let x1 = x + w - pad
        let cx = (x0 + x1) * 0.5

        let pTL = projectWaterfall(x: x0, z: zTail, width: width, strikeY: strikeY, kDepth: kDepth, yawShift: yawShift)
        let pTR = projectWaterfall(x: x1, z: zTail, width: width, strikeY: strikeY, kDepth: kDepth, yawShift: yawShift)
        let pBR = projectWaterfall(x: x1, z: zHead, width: width, strikeY: strikeY, kDepth: kDepth, yawShift: yawShift)
        let pBL = projectWaterfall(x: x0, z: zHead, width: width, strikeY: strikeY, kDepth: kDepth, yawShift: yawShift)

        switch engine.noteBarStyle {
        case .kimiMeteor:
            let pHead = projectWaterfall(x: cx, z: zHead, width: width, strikeY: strikeY, kDepth: kDepth, yawShift: yawShift)
            let pTail = projectWaterfall(x: cx, z: zTail, width: width, strikeY: strikeY, kDepth: kDepth, yawShift: yawShift)
            let headHalfW = max(1.8, (pBR.x - pBL.x) * 0.5)

            if engine.enableParticles && Int.random(in: 0..<9) == 0 {
                particleEngine.emitCometDust(x: pHead.x, y: pHead.y, color: col)
            }

            if engine.enableGlow {
                let sheathW = headHalfW * 0.72
                var sheath = Path()
                sheath.move(to: CGPoint(x: pHead.x - sheathW, y: pHead.y))
                sheath.addLine(to: pTail)
                sheath.addLine(to: CGPoint(x: pHead.x + sheathW, y: pHead.y))
                sheath.closeSubpath()
                let sheathTint = Color.lerp(col, Color(hex: 0xD6EEFF), t: 0.45)
                ctx.fill(sheath, with: .linearGradient(Gradient(colors: [sheathTint.opacity(isPlayingNow ? 0.55 : 0.34), col.opacity(0.16), .clear]), startPoint: pHead, endPoint: pTail))
            }

            let needleW = max(1.0, headHalfW * 0.30)
            var needle = Path()
            needle.move(to: CGPoint(x: pHead.x - needleW, y: pHead.y))
            needle.addLine(to: pTail)
            needle.addLine(to: CGPoint(x: pHead.x + needleW, y: pHead.y))
            needle.closeSubpath()
            let midTint = Color.lerp(col, Color(hex: 0xEAF6FF), t: 0.55)
            ctx.fill(needle, with: .linearGradient(Gradient(colors: [Color.white.opacity(0.96), midTint.opacity(0.75), col.opacity(0.28), .clear]), startPoint: pHead, endPoint: pTail))

            var coreLine = Path()
            coreLine.move(to: pHead)
            coreLine.addLine(to: CGPoint(x: pHead.x + (pTail.x - pHead.x) * 0.88, y: pHead.y + (pTail.y - pHead.y) * 0.88))
            ctx.stroke(coreLine, with: .linearGradient(Gradient(colors: [Color.white.opacity(0.98), Color(hex: 0xE8F4FF, alpha: 0.55), .clear]), startPoint: pHead, endPoint: pTail), lineWidth: max(0.9, headHalfW * 0.16))

            let unitR = max(3.0, min(9.5, headHalfW * 0.85))
            let rayOuter = unitR * (isPlayingNow ? 3.8 : 2.55)
            let rayTint = Color.lerp(col, Color(hex: 0xEAF6FF), t: 0.55)
            for rIdx in 0..<16 {
                let isPrimary = (rIdx & 3) == 0
                let isSecondary = (rIdx & 1) == 0
                let rLen = isPrimary ? rayOuter : (isSecondary ? rayOuter * 0.70 : rayOuter * 0.44)
                let rAlpha = isPrimary ? (isPlayingNow ? 0.88 : 0.60) : (isSecondary ? (isPlayingNow ? 0.56 : 0.36) : 0.24)
                let ex = pHead.x + Self.rayCos[rIdx] * rLen
                let ey = pHead.y + Self.raySin[rIdx] * rLen
                var ray = Path(); ray.move(to: pHead); ray.addLine(to: CGPoint(x: ex, y: ey))
                ctx.stroke(ray, with: .linearGradient(Gradient(colors: [(isPrimary ? Color.white : rayTint).opacity(rAlpha), .clear]), startPoint: pHead, endPoint: CGPoint(x: ex, y: ey)), lineWidth: isPrimary ? 1.2 : 0.7)
            }

            if engine.enableGlow {
                let bloomR = unitR * (isPlayingNow ? 3.0 : 2.1)
                ctx.fill(Path(ellipseIn: CGRect(x: pHead.x - bloomR, y: pHead.y - bloomR, width: bloomR * 2, height: bloomR * 2)), with: .radialGradient(Gradient(colors: [Color.white.opacity(isPlayingNow ? 0.92 : 0.76), Color.lerp(col, Color(hex: 0xC8E8FF), t: 0.42).opacity(isPlayingNow ? 0.52 : 0.30), .clear]), center: pHead, startRadius: 0, endRadius: bloomR))
            }
            let c1 = unitR * 0.72
            ctx.fill(Path(ellipseIn: CGRect(x: pHead.x - c1, y: pHead.y - c1, width: c1 * 2, height: c1 * 2)), with: .color(Color.lerp(col, .white, t: 0.48)))
            let c2 = unitR * 0.46
            ctx.fill(Path(ellipseIn: CGRect(x: pHead.x - c2, y: pHead.y - c2, width: c2 * 2, height: c2 * 2)), with: .color(.white))

        case .meteor:
            var quad = Path(); quad.move(to: pTL); quad.addLine(to: pTR); quad.addLine(to: pBR); quad.addLine(to: pBL); quad.closeSubpath()
            ctx.fill(quad, with: .linearGradient(Gradient(colors: [col.opacity(0.06), col.opacity(0.72), Color.white.opacity(0.95)]), startPoint: pTL, endPoint: pBL))
            let pHead = CGPoint(x: (pBL.x + pBR.x) * 0.5, y: pBL.y)
            let r = max(3.5, (pBR.x - pBL.x) * 0.58)
            if engine.enableGlow {
                ctx.fill(Path(ellipseIn: CGRect(x: pHead.x - r * 2.2, y: pHead.y - r * 2.2, width: r * 4.4, height: r * 4.4)), with: .color(col.opacity(isPlayingNow ? 0.5 : 0.26)))
            }
            ctx.fill(Path(ellipseIn: CGRect(x: pHead.x - r * 0.7, y: pHead.y - r * 0.7, width: r * 1.4, height: r * 1.4)), with: .color(.white))

        case .rounded:
            if engine.view3D == .flat2D {
                let rect = CGRect(x: pTL.x, y: pTL.y, width: max(2, pTR.x - pTL.x), height: max(3, pBL.y - pTL.y))
                let cr = min(rect.width * 0.45, 7.0)
                ctx.fill(Path(roundedRect: rect, cornerRadius: cr), with: .linearGradient(Gradient(colors: [col.opacity(0.75), Color.lerp(col, .white, t: isPlayingNow ? 0.35 : 0.12)]), startPoint: pTL, endPoint: pBL))
                ctx.stroke(Path(roundedRect: rect, cornerRadius: cr), with: .color(.white.opacity(isPlayingNow ? 0.75 : 0.26)), lineWidth: 0.9)
            } else {
                var quad = Path(); quad.move(to: pTL); quad.addLine(to: pTR); quad.addLine(to: pBR); quad.addLine(to: pBL); quad.closeSubpath()
                ctx.fill(quad, with: .linearGradient(Gradient(colors: [col.opacity(0.76), Color.lerp(col, .white, t: isPlayingNow ? 0.35 : 0.14)]), startPoint: pTL, endPoint: pBL))
                ctx.stroke(quad, with: .color(.white.opacity(isPlayingNow ? 0.75 : 0.26)), lineWidth: 0.9)
            }

        case .rectangle:
            var quad = Path(); quad.move(to: pTL); quad.addLine(to: pTR); quad.addLine(to: pBR); quad.addLine(to: pBL); quad.closeSubpath()
            ctx.fill(quad, with: .color(col.opacity(isPlayingNow ? 0.96 : 0.84)))
            ctx.stroke(quad, with: .color(.white.opacity(isPlayingNow ? 0.72 : 0.22)), lineWidth: 0.8)
        }
    }

    // MARK: - 3D Perspective Bottom Piano Keyboard (Seamless Perspective with 3D Waterfall)
    private func drawBottomPianoKeyboard3D(
        ctx: inout GraphicsContext,
        width: CGFloat, yStart: CGFloat, kbH: CGFloat,
        lo: Int, hi: Int, keyRects: [Int: (x: CGFloat, w: CGFloat)],
        activeColors: [Int: Color], kDepth: CGFloat, yawShift: CGFloat
    ) {
        ctx.fill(Path(CGRect(x: 0, y: yStart, width: width, height: kbH + 8)), with: .color(Color(hex: 0x0B0D13)))
        let frontLipH: CGFloat = (engine.view3D == .flat2D) ? 0 : 7.0
        let topFaceH = kbH - frontLipH

        // 1. White Keys (3D Trapezoidal Top Surface + Front Ivory Lip)
        for p in lo...hi where !GmInstruments.isBlackKey(p) {
            guard let kr = keyRects[p] else { continue }
            let litCol = activeColors[p]
            let press: CGFloat = (litCol != nil) ? 1.0 : 0.0
            let shiftY = press * 3.8

            let tl = projectWaterfallKey(x: kr.x + 0.6, dyBelowStrike: shiftY, width: width, strikeY: yStart, kDepth: kDepth, yawShift: yawShift)
            let tr = projectWaterfallKey(x: kr.x + kr.w - 0.6, dyBelowStrike: shiftY, width: width, strikeY: yStart, kDepth: kDepth, yawShift: yawShift)
            let br = projectWaterfallKey(x: kr.x + kr.w - 0.6, dyBelowStrike: topFaceH + shiftY * 0.4, width: width, strikeY: yStart, kDepth: kDepth, yawShift: yawShift)
            let bl = projectWaterfallKey(x: kr.x + 0.6, dyBelowStrike: topFaceH + shiftY * 0.4, width: width, strikeY: yStart, kDepth: kDepth, yawShift: yawShift)

            var topPoly = Path()
            topPoly.move(to: tl); topPoly.addLine(to: tr); topPoly.addLine(to: br); topPoly.addLine(to: bl); topPoly.closeSubpath()

            let topCol = litCol != nil ? Color.lerp(Color(hex: 0xCFCDC7), litCol!, t: 0.86) : Color(hex: 0xCFCDC7)
            let midCol = litCol != nil ? Color.lerp(Color(hex: 0xE8E6E0), litCol!, t: 0.52) : Color(hex: 0xECEAE4)
            let botCol = litCol != nil ? Color.lerp(Color(hex: 0xDAD8D2), litCol!, t: 0.30) : Color(hex: 0xDCDAD3)

            ctx.fill(topPoly, with: .linearGradient(Gradient(colors: [topCol, midCol, botCol]), startPoint: CGPoint(x: (tl.x + tr.x) * 0.5, y: tl.y), endPoint: CGPoint(x: (bl.x + br.x) * 0.5, y: bl.y)))

            // 3D Front vertical thickness face
            if frontLipH > 0 {
                let lipH = max(2.0, frontLipH - press * 3.0)
                var lip = Path()
                lip.move(to: bl); lip.addLine(to: br)
                lip.addLine(to: CGPoint(x: br.x, y: br.y + lipH))
                lip.addLine(to: CGPoint(x: bl.x, y: bl.y + lipH))
                lip.closeSubpath()
                ctx.fill(lip, with: .color(litCol != nil ? Color.lerp(Color(hex: 0xA8A49C), litCol!, t: 0.45) : Color(hex: 0xAAA79F)))
            }

            if engine.enableGlow, let lc = litCol {
                let gr = kr.w * 0.95
                ctx.fill(Path(ellipseIn: CGRect(x: (tl.x + tr.x) * 0.5 - gr, y: yStart - gr * 0.4, width: gr * 2, height: gr * 1.1)), with: .color(lc.opacity(0.36)))
            }

            if p % 12 == 0 && kr.w >= 11 {
                let lbl = Text(GmInstruments.noteName(p))
                    .font(.system(size: min(10.5, max(7.5, kr.w * 0.40)), weight: .semibold))
                    .foregroundColor(litCol != nil ? Color(hex: 0x151820) : Color(hex: 0x6B707B))
                ctx.draw(lbl, at: CGPoint(x: (bl.x + br.x) * 0.5, y: bl.y - 8))
            }
        }

        // 2. Black Keys (3D Extruded Obsidian Prism with Front Bevel)
        let blackH = topFaceH * 0.62
        let blkFrontH: CGFloat = (engine.view3D == .flat2D) ? 0 : 6.0
        for p in lo...hi where GmInstruments.isBlackKey(p) {
            guard let kr = keyRects[p] else { continue }
            let litCol = activeColors[p]
            let press: CGFloat = (litCol != nil) ? 1.0 : 0.0
            let shiftY = press * 2.8

            let tl = projectWaterfallKey(x: kr.x, dyBelowStrike: shiftY, width: width, strikeY: yStart, kDepth: kDepth, yawShift: yawShift)
            let tr = projectWaterfallKey(x: kr.x + kr.w, dyBelowStrike: shiftY, width: width, strikeY: yStart, kDepth: kDepth, yawShift: yawShift)
            let br = projectWaterfallKey(x: kr.x + kr.w, dyBelowStrike: blackH + shiftY * 0.4, width: width, strikeY: yStart, kDepth: kDepth, yawShift: yawShift)
            let bl = projectWaterfallKey(x: kr.x, dyBelowStrike: blackH + shiftY * 0.4, width: width, strikeY: yStart, kDepth: kDepth, yawShift: yawShift)

            var topPoly = Path()
            topPoly.move(to: tl); topPoly.addLine(to: tr); topPoly.addLine(to: br); topPoly.addLine(to: bl); topPoly.closeSubpath()

            let cTop = litCol != nil ? Color.lerp(Color(hex: 0x282C36), Color(hex: 0xF3F1EC), t: 0.72) : Color(hex: 0x2A2F3A)
            let cMid = litCol != nil ? Color.lerp(Color(hex: 0x161921), litCol!, t: 0.85) : Color(hex: 0x151820)
            let cBot = litCol != nil ? Color.lerp(Color(hex: 0x0D0F14), litCol!, t: 0.65) : Color(hex: 0x0C0E13)

            ctx.fill(topPoly, with: .linearGradient(Gradient(colors: [cTop, cMid, cBot]), startPoint: CGPoint(x: (tl.x + tr.x) * 0.5, y: tl.y), endPoint: CGPoint(x: (bl.x + br.x) * 0.5, y: bl.y)))

            if blkFrontH > 0 {
                let bh = max(2.0, blkFrontH - press * 2.5)
                var front = Path()
                front.move(to: bl); front.addLine(to: br)
                front.addLine(to: CGPoint(x: br.x, y: br.y + bh))
                front.addLine(to: CGPoint(x: bl.x, y: bl.y + bh))
                front.closeSubpath()
                ctx.fill(front, with: .color(litCol != nil ? litCol!.opacity(0.75) : Color(hex: 0x07090D)))
            }
        }
    }

    // MARK: - HORIZONTAL 2D/3D DAW MODE (Accurate Perspective Alignment!)
    private func drawHorizontal(ctx: inout GraphicsContext, size: CGSize, wallSec: Double) {
        let now = engine.positionSec
        let usableH = max(80, size.height - bottomInset)
        let kbW: CGFloat = min(76, size.width * 0.14)
        let rollW = max(80, size.width - kbW)
        let (lo, hi) = keyRange()
        let keyRects = buildHorizontalKeyRects(height: usableH, lo: lo, hi: hi)
        let lookahead = max(1.0, engine.lookaheadSec)
        let cam = cameraParams(span: usableH, wallSec: wallSec)

        // Subtle perspective horizontal octave lines
        for p in lo...hi where p % 12 == 0 {
            if let kr = keyRects[p] {
                var gp = Path()
                gp.move(to: projectHorizontal(y: kr.y + kr.h, z: 0.0, kbW: kbW, rollW: rollW, usableH: usableH, kDepth: cam.kDepth, yawShift: cam.yawShift))
                gp.addLine(to: projectHorizontal(y: kr.y + kr.h, z: 1.0, kbW: kbW, rollW: rollW, usableH: usableH, kDepth: cam.kDepth, yawShift: cam.yawShift))
                ctx.stroke(gp, with: .color(.white.opacity(0.06)), lineWidth: 0.8)
            }
        }

        var activeColors: [Int: Color] = [:]
        for p in engine.manualPressedKeys { activeColors[p] = LuminaColors.accentChampagne }

        if let song = engine.song {
            let winEnd = now + lookahead
            let firstIdx = binarySearchStart(notes: song.notes, minTime: now - 4.0)
            for i in firstIdx..<song.notes.count {
                let n = song.notes[i]
                if n.startSec > winEnd { break }
                if n.endSec < now - 0.06 || n.isPercussion { continue }
                if n.pitch < lo || n.pitch > hi { continue }
                if engine.tracks.indices.contains(n.trackIndex), !engine.tracks[n.trackIndex].visible { continue }
                guard let kr = keyRects[n.pitch] else { continue }

                let col = engine.tracks.indices.contains(n.trackIndex)
                    ? engine.tracks[n.trackIndex].color
                    : GmInstruments.colorForTrack(n.trackIndex, palette: engine.noteColorPalette)
                let isPlayingNow = (n.startSec <= now && n.endSec >= now)
                if isPlayingNow { activeColors[n.pitch] = col }

                let zHead = CGFloat(max(0.0, (n.startSec - now) / lookahead))
                let zTail = CGFloat(min(1.0, (n.endSec - now) / lookahead))
                if zTail <= zHead + 0.001 { continue }

                let pTL = projectHorizontal(y: kr.y + 0.8, z: zHead, kbW: kbW, rollW: rollW, usableH: usableH, kDepth: cam.kDepth, yawShift: cam.yawShift)
                let pBL = projectHorizontal(y: kr.y + kr.h - 0.8, z: zHead, kbW: kbW, rollW: rollW, usableH: usableH, kDepth: cam.kDepth, yawShift: cam.yawShift)
                let pTR = projectHorizontal(y: kr.y + 0.8, z: zTail, kbW: kbW, rollW: rollW, usableH: usableH, kDepth: cam.kDepth, yawShift: cam.yawShift)
                let pBR = projectHorizontal(y: kr.y + kr.h - 0.8, z: zTail, kbW: kbW, rollW: rollW, usableH: usableH, kDepth: cam.kDepth, yawShift: cam.yawShift)

                if engine.noteBarStyle == .kimiMeteor || engine.noteBarStyle == .meteor {
                    let pHead = CGPoint(x: (pTL.x + pBL.x) * 0.5, y: (pTL.y + pBL.y) * 0.5)
                    let pTail = CGPoint(x: (pTR.x + pBR.x) * 0.5, y: (pTR.y + pBR.y) * 0.5)
                    let hh = max(1.4, abs(pBL.y - pTL.y) * 0.42)
                    var needle = Path()
                    needle.move(to: CGPoint(x: pHead.x, y: pHead.y - hh))
                    needle.addLine(to: pTail)
                    needle.addLine(to: CGPoint(x: pHead.x, y: pHead.y + hh))
                    needle.closeSubpath()
                    ctx.fill(needle, with: .linearGradient(Gradient(colors: [.white, col.opacity(0.82), .clear]), startPoint: pHead, endPoint: pTail))
                    let r = max(2.2, hh * 1.1)
                    if engine.enableGlow {
                        ctx.fill(Path(ellipseIn: CGRect(x: pHead.x - r * 2.2, y: pHead.y - r * 2.2, width: r * 4.4, height: r * 4.4)), with: .color(col.opacity(0.38)))
                    }
                    ctx.fill(Path(ellipseIn: CGRect(x: pHead.x - r * 0.7, y: pHead.y - r * 0.7, width: r * 1.4, height: r * 1.4)), with: .color(.white))
                } else {
                    var quad = Path(); quad.move(to: pTL); quad.addLine(to: pTR); quad.addLine(to: pBR); quad.addLine(to: pBL); quad.closeSubpath()
                    ctx.fill(quad, with: .color(col.opacity(isPlayingNow ? 0.96 : 0.84)))
                    ctx.stroke(quad, with: .color(.white.opacity(0.25)), lineWidth: 0.7)
                }
            }
        }

        // Emit horizontal strike sparks
        let currentActive = Set(activeColors.keys)
        if engine.enableParticles {
            for p in currentActive.subtracting(particleEngine.prevActivePitches) {
                if let kr = keyRects[p], let col = activeColors[p] {
                    particleEngine.emitBurst(x: kbW, y: kr.y + kr.h * 0.5, color: col, horizontal: true, count: 6)
                }
            }
        }
        particleEngine.prevActivePitches = currentActive

        // Playhead strike line
        var ph = Path(); ph.move(to: CGPoint(x: kbW, y: 0)); ph.addLine(to: CGPoint(x: kbW, y: usableH))
        ctx.stroke(ph, with: .color(LuminaColors.accentChampagne.opacity(0.75)), lineWidth: 2)

        // 3D Perspective-Aligned Left Vertical Piano Keyboard
        drawLeftPianoKeyboard3D(
            ctx: &ctx, kbW: kbW, rollW: rollW, usableH: usableH,
            lo: lo, hi: hi, keyRects: keyRects, activeColors: activeColors,
            kDepth: cam.kDepth, yawShift: cam.yawShift
        )
    }

    private func drawLeftPianoKeyboard3D(
        ctx: inout GraphicsContext,
        kbW: CGFloat, rollW: CGFloat, usableH: CGFloat,
        lo: Int, hi: Int, keyRects: [Int: (y: CGFloat, h: CGFloat)],
        activeColors: [Int: Color], kDepth: CGFloat, yawShift: CGFloat
    ) {
        ctx.fill(Path(CGRect(x: 0, y: 0, width: kbW, height: usableH)), with: .color(Color(hex: 0x0B0D13)))

        for p in lo...hi {
            guard let kr = keyRects[p] else { continue }
            let isBlk = GmInstruments.isBlackKey(p)
            let lit = activeColors[p]
            let keyLen = isBlk ? kbW * 0.64 : kbW - 2

            let tr = projectHorizontalKey(y: kr.y + 0.4, dxLeftOfStrike: 0, kbW: kbW, rollW: rollW, usableH: usableH, kDepth: kDepth, yawShift: yawShift)
            let br = projectHorizontalKey(y: kr.y + kr.h - 0.4, dxLeftOfStrike: 0, kbW: kbW, rollW: rollW, usableH: usableH, kDepth: kDepth, yawShift: yawShift)
            let bl = projectHorizontalKey(y: kr.y + kr.h - 0.4, dxLeftOfStrike: keyLen, kbW: kbW, rollW: rollW, usableH: usableH, kDepth: kDepth, yawShift: yawShift)
            let tl = projectHorizontalKey(y: kr.y + 0.4, dxLeftOfStrike: keyLen, kbW: kbW, rollW: rollW, usableH: usableH, kDepth: kDepth, yawShift: yawShift)

            var poly = Path(); poly.move(to: tl); poly.addLine(to: tr); poly.addLine(to: br); poly.addLine(to: bl); poly.closeSubpath()
            let fill = lit ?? (isBlk ? Color(hex: 0x1A1E28) : Color(hex: 0xE6E4DE))
            ctx.fill(poly, with: .color(fill))

            if p % 12 == 0 && kr.h >= 8.5 {
                let lbl = Text(GmInstruments.noteName(p))
                    .font(.system(size: min(9, kr.h * 0.72), weight: .bold))
                    .foregroundColor(Color(hex: 0x4A4E58))
                ctx.draw(lbl, at: CGPoint(x: kbW - 14, y: (tr.y + br.y) * 0.5))
            }
        }
    }

    private func drawSparks(ctx: inout GraphicsContext) {
        for s in particleEngine.sparks {
            let alpha = Double(max(0, s.life / s.maxLife))
            if engine.enableGlow {
                let gr = s.radius * 2.5
                ctx.fill(Path(ellipseIn: CGRect(x: s.x - gr, y: s.y - gr, width: gr * 2, height: gr * 2)), with: .color(s.color.opacity(alpha * 0.35)))
            }
            ctx.fill(Path(ellipseIn: CGRect(x: s.x - s.radius, y: s.y - s.radius, width: s.radius * 2, height: s.radius * 2)), with: .color(.white.opacity(alpha * 0.92)))
        }
    }

    private func binarySearchStart(notes: [MidiNote], minTime: Double) -> Int {
        var lo = 0, hi = notes.count
        while lo < hi {
            let mid = (lo + hi) >> 1
            if notes[mid].startSec < minTime { lo = mid + 1 } else { hi = mid }
        }
        return max(0, lo - 64)
    }
}
