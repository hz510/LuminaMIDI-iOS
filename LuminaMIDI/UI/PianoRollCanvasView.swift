import SwiftUI
import UIKit

// MARK: - 1:1 Pinhole 3D Perspective Camera (Waterfall: Vertical Falling Notes + Bottom 3D Keyboard)
private struct Camera3DWaterfall {
    let vx: CGFloat
    let vy: CGFloat
    let horizonDistH: CGFloat
    let kDepth: CGFloat

    func scaleAtZ(_ z: CGFloat) -> CGFloat {
        1.0 / max(0.12, 1.0 + kDepth * z)
    }

    func project(xAtStrike: CGFloat, yElevPx: CGFloat, z: CGFloat) -> CGPoint {
        let s = scaleAtZ(z)
        return CGPoint(
            x: vx + (xAtStrike - vx) * s,
            y: vy + (horizonDistH - yElevPx) * s
        )
    }

    func keyScaleAtDy(_ dyBelowStrike: CGFloat) -> CGFloat {
        1.0 + dyBelowStrike / horizonDistH
    }

    func projectKeyPoint(xAtStrike: CGFloat, yElevPx: CGFloat, dyBelowStrike: CGFloat) -> CGPoint {
        let s = keyScaleAtDy(dyBelowStrike)
        return CGPoint(
            x: vx + (xAtStrike - vx) * s,
            y: vy + (horizonDistH + dyBelowStrike) - yElevPx * s
        )
    }

    static func build(
        width: CGFloat,
        strikeY: CGFloat,
        view3D: PianoView3D,
        wallSec: Double,
        freeYaw: Double,
        freePitch: Double
    ) -> Camera3DWaterfall {
        let sway: CGFloat
        switch view3D {
        case .orbit3D: sway = CGFloat(sin(wallSec * 0.45)) * width * 0.14
        case .free3D: sway = CGFloat(freeYaw) * width * 0.55
        default: sway = 0
        }
        let vx = width * 0.5 + sway

        let k: CGFloat
        let spanRatio: CGFloat
        switch view3D {
        case .stage3D:
            k = 0.90; spanRatio = 0.98
        case .cockpit3D:
            k = 1.85; spanRatio = 0.86
        case .orbit3D:
            k = 1.25; spanRatio = 0.94
        case .free3D:
            let p = CGFloat(min(1.0, max(0.05, freePitch)))
            k = 0.25 + p * 2.15
            spanRatio = 1.0 - p * 0.16
        case .flat2D:
            k = 0.0001; spanRatio = 1.0
        }

        let visibleSpan = max(80.0, strikeY) * spanRatio
        let hDist = visibleSpan * (1.0 + k) / k
        let vy = strikeY - hDist
        return Camera3DWaterfall(vx: vx, vy: vy, horizonDistH: hDist, kDepth: k)
    }
}

// MARK: - 1:1 Pinhole 3D Perspective Camera (Horizontal: Left Vertical 3D Keyboard + Flowing Notes)
private struct Camera3DHorizontal {
    let vx: CGFloat
    let vy: CGFloat
    let horizonDistW: CGFloat
    let kDepth: CGFloat

    func scaleAtZ(_ z: CGFloat) -> CGFloat {
        1.0 / max(0.12, 1.0 + kDepth * z)
    }

    func project(yAtStrike: CGFloat, xElevPx: CGFloat, z: CGFloat) -> CGPoint {
        let s = scaleAtZ(z)
        return CGPoint(
            x: vx - (horizonDistW - xElevPx) * s,
            y: vy + (yAtStrike - vy) * s
        )
    }

    func keyScaleAtDxLeft(_ dxLeft: CGFloat) -> CGFloat {
        1.0 + dxLeft / horizonDistW
    }

    func projectKeyPoint(yAtStrike: CGFloat, xElevPx: CGFloat, dxLeft: CGFloat) -> CGPoint {
        let s = keyScaleAtDxLeft(dxLeft)
        return CGPoint(
            x: vx - (horizonDistW + dxLeft) + xElevPx * s,
            y: vy + (yAtStrike - vy) * s
        )
    }

    static func build(
        width: CGFloat,
        usableH: CGFloat,
        playheadX: CGFloat,
        view3D: PianoView3D,
        wallSec: Double,
        freeYaw: Double,
        freePitch: Double
    ) -> Camera3DHorizontal {
        let sway: CGFloat
        switch view3D {
        case .orbit3D: sway = CGFloat(sin(wallSec * 0.45)) * usableH * 0.14
        case .free3D: sway = CGFloat(freeYaw) * usableH * 0.55
        default: sway = 0
        }
        let vy = usableH * 0.5 + sway

        let k: CGFloat
        let spanRatio: CGFloat
        switch view3D {
        case .stage3D:
            k = 0.90; spanRatio = 0.98
        case .cockpit3D:
            k = 1.85; spanRatio = 0.86
        case .orbit3D:
            k = 1.25; spanRatio = 0.94
        case .free3D:
            let p = CGFloat(min(1.0, max(0.05, freePitch)))
            k = 0.25 + p * 2.15
            spanRatio = 1.0 - p * 0.16
        case .flat2D:
            k = 0.0001; spanRatio = 1.0
        }

        let rollSpan = max(80.0, width - playheadX)
        let visibleSpan = rollSpan * spanRatio
        let wDist = visibleSpan * (1.0 + k) / k
        let vx = playheadX + wDist
        return Camera3DHorizontal(vx: vx, vy: vy, horizonDistW: wDist, kDepth: k)
    }
}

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
                if horizontal { s.vx *= 0.94 } else { s.vy += 90 * dt }
                next.append(s)
            }
        }
        sparks = next
    }

    func emitBurst(x: CGFloat, y: CGFloat, color: Color, horizontal: Bool, count: Int = 7) {
        guard sparks.count < 260 else { return }
        for _ in 0..<count {
            let ang: CGFloat = horizontal ? CGFloat.random(in: -0.9...0.9) : CGFloat.random(in: -CGFloat.pi * 0.88 ... -CGFloat.pi * 0.12)
            let spd = CGFloat.random(in: 45...145)
            sparks.append(Spark(
                x: x + CGFloat.random(in: -3...3), y: y + CGFloat.random(in: -2...2),
                vx: cos(ang) * spd, vy: sin(ang) * spd,
                life: CGFloat.random(in: 0.35...0.75), maxLife: 0.75,
                radius: CGFloat.random(in: 1.4...2.8), color: color
            ))
        }
    }

    func emitCometDust(x: CGFloat, y: CGFloat, color: Color) {
        guard sparks.count < 260 else { return }
        sparks.append(Spark(
            x: x + CGFloat.random(in: -2.5...2.5), y: y + CGFloat.random(in: -2.5...2.5),
            vx: CGFloat.random(in: -14...14), vy: CGFloat.random(in: -22 ... -6),
            life: CGFloat.random(in: 0.25...0.55), maxLife: 0.55,
            radius: CGFloat.random(in: 1.0...2.0), color: color
        ))
    }
}

// MARK: - True Polyphonic Multi-Touch UIKit Overlay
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
        onTouchesUpdated?(activeTouches.map { $0.location(in: self) }, bounds.size)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            if t.tapCount == 2 { onDoubleTap?() }
            activeTouches.insert(t)
            if orbitTouch == nil { orbitTouch = t; orbitStart = t.location(in: self) }
        }
        emitAllTouches()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        emitAllTouches()
        if let ot = orbitTouch, touches.contains(ot) {
            let cur = ot.location(in: self)
            onOrbitDrag?(CGPoint(x: cur.x - orbitStart.x, y: cur.y - orbitStart.y), false)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            activeTouches.remove(t)
            if t == orbitTouch { orbitTouch = nil; onOrbitDrag?(.zero, true) }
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
    @State private var pinchStartZoom: CGFloat = 1.0

    private static let rayCos: [CGFloat] = (0..<16).map { CGFloat(cos(Double($0) * .pi / 8.0)) }
    private static let raySin: [CGFloat] = (0..<16).map { CGFloat(sin(Double($0) * .pi / 8.0)) }

    var body: some View {
        ZStack {
            // 1. Full-Screen Edge-to-Edge Obsidian Base & Wallpaper (covers behind header & dock!)
            GeometryReader { fullGeo in
                ZStack {
                    LinearGradient(
                        colors: [LuminaColors.bgDeep, LuminaColors.bgMid, LuminaColors.bgDeep],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    if let bg = engine.backgroundImage {
                        Image(uiImage: bg)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .scaleEffect(engine.bgScale)
                            .offset(x: engine.bgOffsetX * fullGeo.size.width * 0.5, y: engine.bgOffsetY * fullGeo.size.height * 0.5)
                            .frame(width: fullGeo.size.width, height: fullGeo.size.height)
                            .clipped()
                            .overlay(Color.black.opacity(engine.bgDimAlpha))
                    }
                }
            }
            .ignoresSafeArea()

            // 2. Real-Time Piano Roll + 3D Keyboard + Particles Canvas
            GeometryReader { geo in
                let size = geo.size
                ZStack {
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
                            if engine.enableParticles { drawSparks(ctx: &ctx) }
                        }
                    }

                    MultiTouchPianoOverlay(
                        onTouchesUpdated: { pts, sz in handlePolyphonicTouches(points: pts, size: sz) },
                        onOrbitDrag: { delta, ended in
                            if ended {
                                dragStartYaw = engine.freeYaw; dragStartPitch = engine.freePitch
                            } else if engine.manualPressedKeys.isEmpty {
                                if engine.view3D == .free3D {
                                    let dx = Double(delta.x) / Double(max(1, size.width))
                                    let dy = Double(delta.y) / Double(max(1, size.height))
                                    engine.freeYaw = max(-0.65, min(0.65, dragStartYaw + dx * 1.1))
                                    engine.freePitch = max(0.05, min(1.0, dragStartPitch + dy * 0.85))
                                } else if engine.keyZoom > 1.02 {
                                    let span = max(1, engine.rollMode == .waterfall ? size.width : size.height)
                                    let d = (engine.rollMode == .waterfall ? -delta.x : -delta.y) / (span * engine.keyZoom)
                                    engine.keyPanFraction = max(0.0, min(1.0, engine.keyPanFraction + d * 0.08))
                                }
                            }
                        },
                        onDoubleTap: {
                            if engine.view3D == .free3D {
                                engine.freeYaw = 0.0; engine.freePitch = 0.45
                                dragStartYaw = 0.0; dragStartPitch = 0.45
                            }
                            if engine.keyZoom > 1.01 {
                                engine.keyZoom = 1.0
                                engine.keyPanFraction = 0.5
                                pinchStartZoom = 1.0
                            }
                        }
                    )
                    .simultaneousGesture(
                        MagnificationGesture()
                            .onChanged { scale in
                                let next = pinchStartZoom * scale
                                engine.keyZoom = max(1.0, min(3.2, next))
                            }
                            .onEnded { _ in
                                pinchStartZoom = engine.keyZoom
                            }
                    )
                }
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
        let zoom = max(1.0, min(3.2, engine.keyZoom))
        let totalW = width * zoom
        let panOffset = (totalW - width) * max(0.0, min(1.0, engine.keyPanFraction))
        let ww = totalW / CGFloat(max(1, whiteCount))
        let bw = ww * 0.62
        var rects: [Int: (CGFloat, CGFloat)] = [:]
        var wIdx = 0
        for p in lo...hi {
            if !GmInstruments.isBlackKey(p) {
                rects[p] = (CGFloat(wIdx) * ww - panOffset, ww)
                wIdx += 1
            } else {
                rects[p] = (CGFloat(wIdx) * ww - bw * 0.5 - panOffset, bw)
            }
        }
        return rects
    }

    private func buildHorizontalKeyRects(height: CGFloat, lo: Int, hi: Int) -> [Int: (y: CGFloat, h: CGFloat)] {
        let count = max(1, hi - lo + 1)
        let zoom = max(1.0, min(3.2, engine.keyZoom))
        let totalH = height * zoom
        let panOffset = (totalH - height) * max(0.0, min(1.0, engine.keyPanFraction))
        let kh = totalH / CGFloat(count)
        var rects: [Int: (CGFloat, CGFloat)] = [:]
        for p in lo...hi {
            let y = totalH - CGFloat(p - lo + 1) * kh - panOffset
            rects[p] = (y, kh)
        }
        return rects
    }

    // MARK: - Polyphonic Multi-Touch Hit Testing
    private func handlePolyphonicTouches(points: [CGPoint], size: CGSize) {
        let (lo, hi) = keyRange()
        var newPitches: Set<Int> = []
        let wallSec = Date().timeIntervalSinceReferenceDate

        if engine.rollMode == .waterfall {
            let isLandscape = size.width > size.height
            let kbH: CGFloat = min(isLandscape ? 88 : 108, size.height * (isLandscape ? 0.20 : 0.145))
            let kbTop = size.height - bottomInset - kbH
            let rects = buildWaterfallKeyRects(width: size.width, lo: lo, hi: hi)
            let cam = Camera3DWaterfall.build(width: size.width, strikeY: kbTop, view3D: engine.view3D, wallSec: wallSec, freeYaw: engine.freeYaw, freePitch: engine.freePitch)
            let blackH = kbH * 0.62

            for pt in points {
                guard pt.y >= kbTop - 8 && pt.y <= kbTop + kbH + 6 else { continue }
                let dy = max(0, min(kbH, pt.y - kbTop))
                let s = (engine.view3D == .flat2D) ? 1.0 : cam.keyScaleAtDy(dy)
                let unprojX = cam.vx + (pt.x - cam.vx) / max(0.2, s)
                var hit: Int? = nil
                if pt.y <= kbTop + blackH {
                    for p in lo...hi where GmInstruments.isBlackKey(p) {
                        if let r = rects[p], unprojX >= r.x && unprojX <= r.x + r.w { hit = p; break }
                    }
                }
                if hit == nil {
                    for p in lo...hi where !GmInstruments.isBlackKey(p) {
                        if let r = rects[p], unprojX >= r.x && unprojX <= r.x + r.w { hit = p; break }
                    }
                }
                if let p = hit { newPitches.insert(p) }
            }
        } else {
            let usableH = max(1, size.height - bottomInset)
            let kbW: CGFloat = min(76, size.width * 0.14)
            let rects = buildHorizontalKeyRects(height: usableH, lo: lo, hi: hi)
            let camH = Camera3DHorizontal.build(width: size.width, usableH: usableH, playheadX: kbW, view3D: engine.view3D, wallSec: wallSec, freeYaw: engine.freeYaw, freePitch: engine.freePitch)

            for pt in points {
                guard pt.x <= kbW + 8 && pt.y <= usableH else { continue }
                let dxLeft = max(0, min(kbW, kbW - pt.x))
                let s = (engine.view3D == .flat2D) ? 1.0 : camH.keyScaleAtDxLeft(dxLeft)
                let unprojY = camH.vy + (pt.y - camH.vy) / max(0.2, s)
                for p in lo...hi {
                    if let r = rects[p], unprojY >= r.y && unprojY <= r.y + r.h {
                        newPitches.insert(p); break
                    }
                }
            }
        }

        let oldPitches = engine.manualPressedKeys
        for p in oldPitches.subtracting(newPitches) { engine.manualNoteOff(pitch: p) }
        for p in newPitches.subtracting(oldPitches) { engine.manualNoteOn(pitch: p) }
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
        let is3D = (engine.view3D != .flat2D)
        let cam = Camera3DWaterfall.build(width: size.width, strikeY: strikeY, view3D: engine.view3D, wallSec: wallSec, freeYaw: engine.freeYaw, freePitch: engine.freePitch)

        let gridCol = Color.white.opacity(0.065)
        for p in lo...hi where !GmInstruments.isBlackKey(p) && p % 12 == 0 {
            if let r = keyRects[p] {
                var gp = Path()
                gp.move(to: cam.project(xAtStrike: r.x, yElevPx: 0, z: 1.0))
                gp.addLine(to: cam.project(xAtStrike: r.x, yElevPx: 0, z: 0.0))
                ctx.stroke(gp, with: .color(gridCol), lineWidth: 0.9)
            }
        }

        var activeColors: [Int: Color] = [:]
        for p in engine.manualPressedKeys { activeColors[p] = LuminaColors.accentChampagne }

        let anyMidiSolo = engine.tracks.contains { $0.solo }
        if let song = engine.song {
            let winEnd = now + lookahead
            let firstIdx = binarySearchStart(notes: song.notes, minTime: now - 4.0)
            for i in firstIdx..<song.notes.count {
                let n = song.notes[i]
                if n.startSec > winEnd { break }
                if n.endSec < now - 0.06 || n.isPercussion { continue }
                if n.pitch < lo || n.pitch > hi { continue }
                if engine.tracks.indices.contains(n.trackIndex) {
                    let tr = engine.tracks[n.trackIndex]
                    if !tr.visible { continue }
                    if anyMidiSolo && !tr.solo { continue }
                }
                guard let kr = keyRects[n.pitch] else { continue }

                let col = engine.tracks.indices.contains(n.trackIndex)
                    ? engine.tracks[n.trackIndex].color
                    : GmInstruments.colorForTrack(n.trackIndex, palette: engine.noteColorPalette)
                let isPlayingNow = (n.startSec <= now && n.endSec >= now)
                if isPlayingNow { activeColors[n.pitch] = col }

                let zHead = CGFloat(max(0.0, (n.startSec - now) / lookahead))
                let zTail = CGFloat(min(1.0, (n.endSec - now) / lookahead))
                if zTail <= zHead + 0.001 { continue }

                drawWaterfallNote(ctx: &ctx, x: kr.x, w: kr.w, zHead: zHead, zTail: zTail, cam: cam, is3D: is3D, col: col, isPlayingNow: isPlayingNow)
            }
        }

        let currentActive = Set(activeColors.keys)
        if engine.enableParticles {
            for p in currentActive.subtracting(particleEngine.prevActivePitches) {
                if let kr = keyRects[p], let col = activeColors[p] {
                    particleEngine.emitBurst(x: kr.x + kr.w * 0.5, y: strikeY, color: col, horizontal: false, count: 7)
                }
            }
        }
        particleEngine.prevActivePitches = currentActive

        let beamRect = CGRect(x: 0, y: strikeY - 2.2, width: size.width, height: 2.5)
        ctx.fill(Path(beamRect), with: .linearGradient(Gradient(colors: [LuminaColors.accentPrimary.opacity(0.28), LuminaColors.accentChampagne.opacity(0.68), LuminaColors.accentPrimary.opacity(0.28)]), startPoint: CGPoint(x: 0, y: strikeY), endPoint: CGPoint(x: size.width, y: strikeY)))

        if is3D {
            drawBottomPianoKeyboard3D(ctx: &ctx, width: size.width, yStart: strikeY, kbH: kbH, cam: cam, lo: lo, hi: hi, keyRects: keyRects, activeColors: activeColors)
        } else {
            drawBottomPianoKeyboard2D(ctx: &ctx, width: size.width, yStart: strikeY, kbH: kbH, lo: lo, hi: hi, keyRects: keyRects, activeColors: activeColors)
        }
    }

    private func drawWaterfallNote(
        ctx: inout GraphicsContext,
        x: CGFloat, w: CGFloat, zHead: CGFloat, zTail: CGFloat,
        cam: Camera3DWaterfall, is3D: Bool, col: Color, isPlayingNow: Bool
    ) {
        let pad: CGFloat = max(0.8, w * 0.07)
        let x0 = x + pad
        let x1 = x + w - pad
        let cx = (x0 + x1) * 0.5

        let pTL = cam.project(xAtStrike: x0, yElevPx: 0, z: zTail)
        let pTR = cam.project(xAtStrike: x1, yElevPx: 0, z: zTail)
        let pBR = cam.project(xAtStrike: x1, yElevPx: 0, z: zHead)
        let pBL = cam.project(xAtStrike: x0, yElevPx: 0, z: zHead)

        switch engine.noteBarStyle {
        case .kimiMeteor:
            let pHead = cam.project(xAtStrike: cx, yElevPx: 0, z: zHead)
            let pTail = cam.project(xAtStrike: cx, yElevPx: 0, z: zTail)
            let headHalfW = max(1.8, (pBR.x - pBL.x) * 0.5)

            if engine.enableParticles && Int.random(in: 0..<9) == 0 {
                particleEngine.emitCometDust(x: pHead.x, y: pHead.y, color: col)
            }

            if engine.enableGlow {
                let sheathW = headHalfW * 0.72
                var sheath = Path()
                sheath.move(to: CGPoint(x: pHead.x - sheathW, y: pHead.y)); sheath.addLine(to: pTail); sheath.addLine(to: CGPoint(x: pHead.x + sheathW, y: pHead.y)); sheath.closeSubpath()
                let sheathTint = Color.lerp(col, Color(hex: 0xD6EEFF), t: 0.45)
                ctx.fill(sheath, with: .linearGradient(Gradient(colors: [sheathTint.opacity(isPlayingNow ? 0.55 : 0.34), col.opacity(0.16), .clear]), startPoint: pHead, endPoint: pTail))
            }

            let needleW = max(1.0, headHalfW * 0.30)
            var needle = Path()
            needle.move(to: CGPoint(x: pHead.x - needleW, y: pHead.y)); needle.addLine(to: pTail); needle.addLine(to: CGPoint(x: pHead.x + needleW, y: pHead.y)); needle.closeSubpath()
            let midTint = Color.lerp(col, Color(hex: 0xEAF6FF), t: 0.55)
            ctx.fill(needle, with: .linearGradient(Gradient(colors: [Color.white.opacity(0.96), midTint.opacity(0.75), col.opacity(0.28), .clear]), startPoint: pHead, endPoint: pTail))

            var coreLine = Path()
            coreLine.move(to: pHead); coreLine.addLine(to: CGPoint(x: pHead.x + (pTail.x - pHead.x) * 0.88, y: pHead.y + (pTail.y - pHead.y) * 0.88))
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
            ctx.fill(quad, with: .linearGradient(Gradient(colors: [col.opacity(0.03), col.opacity(0.46), Color.white.opacity(0.78)]), startPoint: pTL, endPoint: pBL))
            let pHead = CGPoint(x: (pBL.x + pBR.x) * 0.5, y: pBL.y)
            let r = max(3.5, (pBR.x - pBL.x) * 0.58)
            if engine.enableGlow {
                ctx.fill(Path(ellipseIn: CGRect(x: pHead.x - r * 2.2, y: pHead.y - r * 2.2, width: r * 4.4, height: r * 4.4)), with: .color(col.opacity(isPlayingNow ? 0.5 : 0.26)))
            }
            ctx.fill(Path(ellipseIn: CGRect(x: pHead.x - r * 0.7, y: pHead.y - r * 0.7, width: r * 1.4, height: r * 1.4)), with: .color(.white))

        case .rounded, .rectangle:
            if !is3D {
                let rect = CGRect(x: pTL.x, y: pTL.y, width: max(2, pTR.x - pTL.x), height: max(3, pBL.y - pTL.y))
                let cr: CGFloat = (engine.noteBarStyle == .rounded) ? min(rect.width * 0.45, 7.0) : 1.5
                ctx.fill(Path(roundedRect: rect, cornerRadius: cr), with: .linearGradient(Gradient(colors: [col.opacity(0.44), Color.lerp(col, .white, t: isPlayingNow ? 0.30 : 0.10).opacity(isPlayingNow ? 0.68 : 0.54)]), startPoint: pTL, endPoint: pBL))
                ctx.stroke(Path(roundedRect: rect, cornerRadius: cr), with: .color(.white.opacity(isPlayingNow ? 0.75 : 0.24)), lineWidth: 0.85)
            } else {
                let elev: CGFloat = (engine.view3D == .cockpit3D) ? 11.0 : 8.0
                let tTL = cam.project(xAtStrike: x0, yElevPx: elev, z: zTail)
                let tTR = cam.project(xAtStrike: x1, yElevPx: elev, z: zTail)
                let tBR = cam.project(xAtStrike: x1, yElevPx: elev, z: zHead)
                let tBL = cam.project(xAtStrike: x0, yElevPx: elev, z: zHead)

                if cx < cam.vx {
                    var side = Path(); side.move(to: pTR); side.addLine(to: tTR); side.addLine(to: tBR); side.addLine(to: pBR); side.closeSubpath()
                    ctx.fill(side, with: .color(Color.lerp(col, Color(hex: 0x0A0C11), t: 0.45).opacity(0.50)))
                } else {
                    var side = Path(); side.move(to: pTL); side.addLine(to: tTL); side.addLine(to: tBL); side.addLine(to: pBL); side.closeSubpath()
                    ctx.fill(side, with: .color(Color.lerp(col, Color(hex: 0x0A0C11), t: 0.45).opacity(0.50)))
                }
                var front = Path(); front.move(to: tBL); front.addLine(to: tBR); front.addLine(to: pBR); front.addLine(to: pBL); front.closeSubpath()
                ctx.fill(front, with: .color(Color.lerp(col, Color(hex: 0x0C0E14), t: 0.30).opacity(0.56)))
                var topFace = Path(); topFace.move(to: tTL); topFace.addLine(to: tTR); topFace.addLine(to: tBR); topFace.addLine(to: tBL); topFace.closeSubpath()
                ctx.fill(topFace, with: .linearGradient(Gradient(colors: [col.opacity(0.46), Color.lerp(col, .white, t: isPlayingNow ? 0.35 : 0.14).opacity(isPlayingNow ? 0.72 : 0.56)]), startPoint: tTL, endPoint: tBL))
                ctx.stroke(topFace, with: .color(.white.opacity(isPlayingNow ? 0.78 : 0.28)), lineWidth: 0.85)
            }
        }
    }

    // MARK: - 1:1 3D Bottom Piano Keyboard
    private func drawBottomPianoKeyboard3D(
        ctx: inout GraphicsContext,
        width: CGFloat, yStart: CGFloat, kbH: CGFloat,
        cam: Camera3DWaterfall, lo: Int, hi: Int,
        keyRects: [Int: (x: CGFloat, w: CGFloat)], activeColors: [Int: Color]
    ) {
        let frontLipH = min(30.0, max(14.0, kbH * 0.22))
        let topDepthH = kbH - frontLipH
        let maxWhiteTravel = frontLipH * 0.54
        let maxBlackTravel = frontLipH * 0.46

        ctx.fill(Path(CGRect(x: 0, y: yStart, width: width, height: kbH)), with: .linearGradient(Gradient(colors: [Color(hex: 0x090B10), Color(hex: 0x141822)]), startPoint: CGPoint(x: 0, y: yStart), endPoint: CGPoint(x: 0, y: yStart + kbH)))
        ctx.fill(Path(CGRect(x: 0, y: yStart, width: width, height: 3.2)), with: .color(Color(hex: 0x3A1E24)))

        for p in lo...hi where !GmInstruments.isBlackKey(p) {
            guard let kr = keyRects[p] else { continue }
            let litCol = activeColors[p]
            let press: CGFloat = (litCol != nil) ? 1.0 : 0.0
            let glowCol = litCol ?? LuminaColors.accentChampagne
            let travel = press * maxWhiteTravel

            let bxL = kr.x + 0.7; let bxR = kr.x + kr.w - 0.7
            let pBackL = cam.projectKeyPoint(xAtStrike: bxL, yElevPx: -travel * 0.15, dyBelowStrike: 3.0)
            let pBackR = cam.projectKeyPoint(xAtStrike: bxR, yElevPx: -travel * 0.15, dyBelowStrike: 3.0)
            let pFrontTopL = cam.projectKeyPoint(xAtStrike: bxL, yElevPx: -travel, dyBelowStrike: topDepthH)
            let pFrontTopR = cam.projectKeyPoint(xAtStrike: bxR, yElevPx: -travel, dyBelowStrike: topDepthH)
            let pFrontBotL = CGPoint(x: pFrontTopL.x, y: yStart + kbH + travel * 0.12)
            let pFrontBotR = CGPoint(x: pFrontTopR.x, y: yStart + kbH + travel * 0.12)

            var topPoly = Path()
            topPoly.move(to: pBackL); topPoly.addLine(to: pBackR); topPoly.addLine(to: pFrontTopR); topPoly.addLine(to: pFrontTopL); topPoly.closeSubpath()
            let topStart = Color.lerp(Color(hex: 0xC8C6C0), glowCol.opacity(0.92), t: Double(press) * 0.82)
            let topMid = Color.lerp(Color(hex: 0xE7E5DF), Color.lerp(glowCol, Color(hex: 0xF2F0EA), t: 0.35), t: Double(press) * 0.72)
            let topEnd = Color.lerp(Color(hex: 0xDDDAD3), Color.lerp(glowCol, Color(hex: 0xE6E3DC), t: 0.45), t: Double(press) * 0.65)
            ctx.fill(topPoly, with: .linearGradient(Gradient(colors: [topStart, topMid, topEnd]), startPoint: pBackL, endPoint: pFrontTopL))
            ctx.stroke(topPoly, with: .color(.white.opacity(0.22 * (1.0 - Double(press) * 0.4))), lineWidth: 0.75)

            var lipPoly = Path()
            lipPoly.move(to: pFrontTopL); lipPoly.addLine(to: pFrontTopR); lipPoly.addLine(to: pFrontBotR); lipPoly.addLine(to: pFrontBotL); lipPoly.closeSubpath()
            let lipTop = Color.lerp(Color(hex: 0xB5B2AA), glowCol.opacity(0.78), t: Double(press) * 0.70)
            let lipBot = Color.lerp(Color(hex: 0x8E8B84), Color.lerp(glowCol, Color(hex: 0x282C36), t: 0.55), t: Double(press) * 0.70)
            ctx.fill(lipPoly, with: .linearGradient(Gradient(colors: [lipTop, lipBot]), startPoint: pFrontTopL, endPoint: pFrontBotL))

            var edgeTop = Path(); edgeTop.move(to: pFrontTopL); edgeTop.addLine(to: pFrontTopR)
            ctx.stroke(edgeTop, with: .color(.white.opacity(0.38)), lineWidth: 0.9)
            var seam = Path(); seam.move(to: pBackR); seam.addLine(to: pFrontTopR); seam.addLine(to: pFrontBotR)
            ctx.stroke(seam, with: .color(Color(hex: 0x0D0F14, alpha: 0.35)), lineWidth: 1.0)

            if engine.enableGlow && press > 0.08 {
                let r = kr.w * 0.85
                ctx.fill(Path(ellipseIn: CGRect(x: (pBackL.x + pBackR.x) * 0.5 - r, y: pBackL.y + 4 - r, width: r * 2, height: r * 2)), with: .color(glowCol.opacity(0.34)))
            }
            if p % 12 == 0 && kr.w >= 11 {
                ctx.draw(Text(GmInstruments.noteName(p)).font(.system(size: min(10.5, max(7.5, kr.w * 0.40)), weight: .semibold)).foregroundColor(press > 0.3 ? Color(hex: 0x151820) : Color(hex: 0x6B707B)), at: CGPoint(x: (pFrontTopL.x + pFrontTopR.x) * 0.5, y: pFrontTopL.y - 7))
            }
        }

        let blackDepthDy = topDepthH * 0.62
        let blackBaseElev = min(18.0, max(8.0, frontLipH * 0.62))
        let blackKeys = (lo...hi).filter { GmInstruments.isBlackKey($0) }.sorted { a, b in
            let xa = keyRects[a].map { $0.x + $0.w * 0.5 } ?? 0
            let xb = keyRects[b].map { $0.x + $0.w * 0.5 } ?? 0
            return abs(xa - cam.vx) > abs(xb - cam.vx)
        }

        for p in blackKeys {
            guard let kr = keyRects[p] else { continue }
            let litCol = activeColors[p]
            let press: CGFloat = (litCol != nil) ? 1.0 : 0.0
            let glowCol = litCol ?? LuminaColors.accentChampagne
            let elev = max(2.5, blackBaseElev - press * maxBlackTravel)

            let bxL = kr.x; let bxR = kr.x + kr.w
            let topInset = kr.w * 0.11
            let txL = bxL + topInset; let txR = bxR - topInset

            let baseBL = cam.projectKeyPoint(xAtStrike: bxL, yElevPx: 0, dyBelowStrike: 3.0)
            let baseBR = cam.projectKeyPoint(xAtStrike: bxR, yElevPx: 0, dyBelowStrike: 3.0)
            let baseFL = cam.projectKeyPoint(xAtStrike: bxL, yElevPx: 0, dyBelowStrike: blackDepthDy)
            let baseFR = cam.projectKeyPoint(xAtStrike: bxR, yElevPx: 0, dyBelowStrike: blackDepthDy)

            let topBL = cam.projectKeyPoint(xAtStrike: txL, yElevPx: elev * 0.35, dyBelowStrike: 3.0)
            let topBR = cam.projectKeyPoint(xAtStrike: txR, yElevPx: elev * 0.35, dyBelowStrike: 3.0)
            let topFL = cam.projectKeyPoint(xAtStrike: txL, yElevPx: elev, dyBelowStrike: blackDepthDy)
            let topFR = cam.projectKeyPoint(xAtStrike: txR, yElevPx: elev, dyBelowStrike: blackDepthDy)

            let shX = ((bxL + bxR) * 0.5 - cam.vx) * 0.012 + 2.5
            let shY = elev * 0.42
            var shPoly = Path()
            shPoly.move(to: CGPoint(x: baseBL.x + shX, y: baseBL.y + 1)); shPoly.addLine(to: CGPoint(x: baseBR.x + shX, y: baseBR.y + 1)); shPoly.addLine(to: CGPoint(x: baseFR.x + shX, y: baseFR.y + shY)); shPoly.addLine(to: CGPoint(x: baseFL.x + shX, y: baseFL.y + shY)); shPoly.closeSubpath()
            ctx.fill(shPoly, with: .color(.black.opacity(0.32)))

            var leftWall = Path(); leftWall.move(to: baseBL); leftWall.addLine(to: topBL); leftWall.addLine(to: topFL); leftWall.addLine(to: baseFL); leftWall.closeSubpath()
            ctx.fill(leftWall, with: .color(Color.lerp(Color(hex: 0x1F232C), glowCol.opacity(0.65), t: Double(press) * 0.55)))

            var rightWall = Path(); rightWall.move(to: baseBR); rightWall.addLine(to: topBR); rightWall.addLine(to: topFR); rightWall.addLine(to: baseFR); rightWall.closeSubpath()
            ctx.fill(rightWall, with: .color(Color.lerp(Color(hex: 0x12151C), glowCol.opacity(0.50), t: Double(press) * 0.55)))

            var nose = Path(); nose.move(to: topFL); nose.addLine(to: topFR); nose.addLine(to: baseFR); nose.addLine(to: baseFL); nose.closeSubpath()
            ctx.fill(nose, with: .linearGradient(Gradient(colors: [Color.lerp(Color(hex: 0x2B303C), glowCol, t: Double(press) * 0.72), Color.lerp(Color(hex: 0x0D0F14), Color.lerp(glowCol, Color(hex: 0x14171F), t: 0.45), t: Double(press) * 0.72)]), startPoint: topFL, endPoint: baseFL))

            var topFace = Path(); topFace.move(to: topBL); topFace.addLine(to: topBR); topFace.addLine(to: topFR); topFace.addLine(to: topFL); topFace.closeSubpath()
            let topGrad = (press > 0.05) ? Gradient(colors: [Color.lerp(Color(hex: 0x282C36), Color(hex: 0xF3F1EC), t: 0.85), Color.lerp(Color(hex: 0x161921), glowCol, t: 0.88)]) : Gradient(colors: [Color(hex: 0x2E3340), Color(hex: 0x181C24), Color(hex: 0x11141B)])
            ctx.fill(topFace, with: .linearGradient(topGrad, startPoint: topBL, endPoint: topFL))

            var specEdge = Path(); specEdge.move(to: topFL); specEdge.addLine(to: topFR)
            ctx.stroke(specEdge, with: .color(.white.opacity(0.24 + Double(press) * 0.32)), lineWidth: 0.85)
        }
    }

    private func drawBottomPianoKeyboard2D(
        ctx: inout GraphicsContext,
        width: CGFloat, yStart: CGFloat, kbH: CGFloat,
        lo: Int, hi: Int, keyRects: [Int: (x: CGFloat, w: CGFloat)], activeColors: [Int: Color]
    ) {
        ctx.fill(Path(CGRect(x: 0, y: yStart, width: width, height: kbH + 4)), with: .color(Color(hex: 0x0B0D13)))

        for p in lo...hi where !GmInstruments.isBlackKey(p) {
            guard let kr = keyRects[p] else { continue }
            let litCol = activeColors[p]
            let press: CGFloat = (litCol != nil) ? 1.0 : 0.0
            let shiftY = press * 3.8
            let rect = CGRect(x: kr.x + 0.6, y: yStart + shiftY, width: max(1, kr.w - 1.2), height: max(4, kbH - shiftY))
            let topCol = litCol != nil ? Color.lerp(Color(hex: 0xCFCDC7), litCol!, t: 0.86) : Color(hex: 0xCFCDC7)
            let midCol = litCol != nil ? Color.lerp(Color(hex: 0xE8E6E0), litCol!, t: 0.52) : Color(hex: 0xECEAE4)
            let botCol = litCol != nil ? Color.lerp(Color(hex: 0xDAD8D2), litCol!, t: 0.30) : Color(hex: 0xDCDAD3)
            ctx.fill(Path(roundedRect: rect, cornerRadius: 3.0), with: .linearGradient(Gradient(colors: [topCol, midCol, botCol]), startPoint: CGPoint(x: rect.midX, y: rect.minY), endPoint: CGPoint(x: rect.midX, y: rect.maxY)))
            if p % 12 == 0 && kr.w >= 11 {
                ctx.draw(Text(GmInstruments.noteName(p)).font(.system(size: min(10.5, max(7.5, kr.w * 0.40)), weight: .semibold)).foregroundColor(litCol != nil ? Color(hex: 0x151820) : Color(hex: 0x6B707B)), at: CGPoint(x: rect.midX, y: yStart + kbH - 9))
            }
        }

        let blackH = kbH * 0.62
        for p in lo...hi where GmInstruments.isBlackKey(p) {
            guard let kr = keyRects[p] else { continue }
            let litCol = activeColors[p]
            let press: CGFloat = (litCol != nil) ? 1.0 : 0.0
            let shiftY = press * 2.8
            ctx.fill(Path(roundedRect: CGRect(x: kr.x + 1.2, y: yStart + 2 + shiftY, width: kr.w, height: blackH + 2.5 - shiftY), cornerRadius: 3.0), with: .color(.black.opacity(0.45)))
            let rect = CGRect(x: kr.x, y: yStart + shiftY, width: kr.w, height: blackH - shiftY * 0.4)
            let cTop = litCol != nil ? Color.lerp(Color(hex: 0x282C36), Color(hex: 0xF3F1EC), t: 0.72) : Color(hex: 0x2A2F3A)
            let cMid = litCol != nil ? Color.lerp(Color(hex: 0x161921), litCol!, t: 0.85) : Color(hex: 0x151820)
            let cBot = litCol != nil ? Color.lerp(Color(hex: 0x0D0F14), litCol!, t: 0.65) : Color(hex: 0x0C0E13)
            ctx.fill(Path(roundedRect: rect, cornerRadius: 3.0), with: .linearGradient(Gradient(colors: [cTop, cMid, cBot]), startPoint: CGPoint(x: rect.midX, y: rect.minY), endPoint: CGPoint(x: rect.midX, y: rect.maxY)))
        }
    }

    // MARK: - HORIZONTAL 2D/3D DAW MODE
    private func drawHorizontal(ctx: inout GraphicsContext, size: CGSize, wallSec: Double) {
        let now = engine.positionSec
        let usableH = max(80, size.height - bottomInset)
        let kbW: CGFloat = min(76, size.width * 0.14)
        let (lo, hi) = keyRange()
        let keyRects = buildHorizontalKeyRects(height: usableH, lo: lo, hi: hi)
        let lookahead = max(1.0, engine.lookaheadSec)
        let is3D = (engine.view3D != .flat2D)
        let camH = Camera3DHorizontal.build(width: size.width, usableH: usableH, playheadX: kbW, view3D: engine.view3D, wallSec: wallSec, freeYaw: engine.freeYaw, freePitch: engine.freePitch)

        for p in lo...hi where p % 12 == 0 {
            if let kr = keyRects[p] {
                var gp = Path()
                gp.move(to: camH.project(yAtStrike: kr.y + kr.h, xElevPx: 0, z: 0.0))
                gp.addLine(to: camH.project(yAtStrike: kr.y + kr.h, xElevPx: 0, z: 1.0))
                ctx.stroke(gp, with: .color(.white.opacity(0.065)), lineWidth: 0.8)
            }
        }

        var activeColors: [Int: Color] = [:]
        for p in engine.manualPressedKeys { activeColors[p] = LuminaColors.accentChampagne }

        let anyMidiSolo = engine.tracks.contains { $0.solo }
        if let song = engine.song {
            let winEnd = now + lookahead
            let firstIdx = binarySearchStart(notes: song.notes, minTime: now - 4.0)
            for i in firstIdx..<song.notes.count {
                let n = song.notes[i]
                if n.startSec > winEnd { break }
                if n.endSec < now - 0.06 || n.isPercussion { continue }
                if n.pitch < lo || n.pitch > hi { continue }
                if engine.tracks.indices.contains(n.trackIndex) {
                    let tr = engine.tracks[n.trackIndex]
                    if !tr.visible { continue }
                    if anyMidiSolo && !tr.solo { continue }
                }
                guard let kr = keyRects[n.pitch] else { continue }

                let col = engine.tracks.indices.contains(n.trackIndex)
                    ? engine.tracks[n.trackIndex].color
                    : GmInstruments.colorForTrack(n.trackIndex, palette: engine.noteColorPalette)
                let isPlayingNow = (n.startSec <= now && n.endSec >= now)
                if isPlayingNow { activeColors[n.pitch] = col }

                let zHead = CGFloat(max(0.0, (n.startSec - now) / lookahead))
                let zTail = CGFloat(min(1.0, (n.endSec - now) / lookahead))
                if zTail <= zHead + 0.001 { continue }

                drawHorizontalNote(ctx: &ctx, y: kr.y, h: kr.h, zHead: zHead, zTail: zTail, camH: camH, is3D: is3D, col: col, isPlayingNow: isPlayingNow)
            }
        }

        let currentActive = Set(activeColors.keys)
        if engine.enableParticles {
            for p in currentActive.subtracting(particleEngine.prevActivePitches) {
                if let kr = keyRects[p], let col = activeColors[p] {
                    particleEngine.emitBurst(x: kbW, y: kr.y + kr.h * 0.5, color: col, horizontal: true, count: 6)
                }
            }
        }
        particleEngine.prevActivePitches = currentActive

        var ph = Path(); ph.move(to: CGPoint(x: kbW, y: 0)); ph.addLine(to: CGPoint(x: kbW, y: usableH))
        ctx.stroke(ph, with: .color(LuminaColors.accentChampagne.opacity(0.75)), lineWidth: 2)

        if is3D {
            drawLeftPianoKeyboard3D(ctx: &ctx, kbW: kbW, usableH: usableH, camH: camH, lo: lo, hi: hi, keyRects: keyRects, activeColors: activeColors)
        } else {
            drawLeftPianoKeyboard2D(ctx: &ctx, kbW: kbW, usableH: usableH, lo: lo, hi: hi, keyRects: keyRects, activeColors: activeColors)
        }
    }

    private func drawHorizontalNote(
        ctx: inout GraphicsContext,
        y: CGFloat, h: CGFloat, zHead: CGFloat, zTail: CGFloat,
        camH: Camera3DHorizontal, is3D: Bool, col: Color, isPlayingNow: Bool
    ) {
        let y0 = y + 0.8; let y1 = y + h - 0.8; let cy = (y0 + y1) * 0.5
        let pTL = camH.project(yAtStrike: y0, xElevPx: 0, z: zHead)
        let pBL = camH.project(yAtStrike: y1, xElevPx: 0, z: zHead)
        let pTR = camH.project(yAtStrike: y0, xElevPx: 0, z: zTail)
        let pBR = camH.project(yAtStrike: y1, xElevPx: 0, z: zTail)

        if engine.noteBarStyle == .kimiMeteor || engine.noteBarStyle == .meteor {
            let pHead = camH.project(yAtStrike: cy, xElevPx: 0, z: zHead)
            let pTail = camH.project(yAtStrike: cy, xElevPx: 0, z: zTail)
            let hh = max(1.4, abs(pBL.y - pTL.y) * 0.42)
            var needle = Path(); needle.move(to: CGPoint(x: pHead.x, y: pHead.y - hh)); needle.addLine(to: pTail); needle.addLine(to: CGPoint(x: pHead.x, y: pHead.y + hh)); needle.closeSubpath()
            ctx.fill(needle, with: .linearGradient(Gradient(colors: [.white, col.opacity(0.82), .clear]), startPoint: pHead, endPoint: pTail))
            let r = max(2.2, hh * 1.1)
            if engine.enableGlow {
                ctx.fill(Path(ellipseIn: CGRect(x: pHead.x - r * 2.2, y: pHead.y - r * 2.2, width: r * 4.4, height: r * 4.4)), with: .color(col.opacity(0.38)))
            }
            ctx.fill(Path(ellipseIn: CGRect(x: pHead.x - r * 0.7, y: pHead.y - r * 0.7, width: r * 1.4, height: r * 1.4)), with: .color(.white))
        } else if !is3D {
            var quad = Path(); quad.move(to: pTL); quad.addLine(to: pTR); quad.addLine(to: pBR); quad.addLine(to: pBL); quad.closeSubpath()
            ctx.fill(quad, with: .color(col.opacity(isPlayingNow ? 0.68 : 0.50)))
            ctx.stroke(quad, with: .color(.white.opacity(0.25)), lineWidth: 0.7)
        } else {
            let elev: CGFloat = (engine.view3D == .cockpit3D) ? 10.0 : 7.0
            let tTL = camH.project(yAtStrike: y0, xElevPx: elev, z: zHead)
            let tBL = camH.project(yAtStrike: y1, xElevPx: elev, z: zHead)
            let tTR = camH.project(yAtStrike: y0, xElevPx: elev, z: zTail)
            let tBR = camH.project(yAtStrike: y1, xElevPx: elev, z: zTail)

            if cy < camH.vy {
                var side = Path(); side.move(to: pBL); side.addLine(to: tBL); side.addLine(to: tBR); side.addLine(to: pBR); side.closeSubpath()
                ctx.fill(side, with: .color(Color.lerp(col, Color(hex: 0x0A0C11), t: 0.45).opacity(0.50)))
            } else {
                var side = Path(); side.move(to: pTL); side.addLine(to: tTL); side.addLine(to: tTR); side.addLine(to: pTR); side.closeSubpath()
                ctx.fill(side, with: .color(Color.lerp(col, Color(hex: 0x0A0C11), t: 0.45).opacity(0.50)))
            }
            var front = Path(); front.move(to: tTL); front.addLine(to: tBL); front.addLine(to: pBL); front.addLine(to: pTL); front.closeSubpath()
            ctx.fill(front, with: .color(Color.lerp(col, Color(hex: 0x0C0E14), t: 0.30).opacity(0.56)))
            var topFace = Path(); topFace.move(to: tTL); topFace.addLine(to: tTR); topFace.addLine(to: tBR); topFace.addLine(to: tBL); topFace.closeSubpath()
            ctx.fill(topFace, with: .linearGradient(Gradient(colors: [Color.lerp(col, .white, t: isPlayingNow ? 0.35 : 0.12).opacity(isPlayingNow ? 0.70 : 0.54), col.opacity(0.44)]), startPoint: tTL, endPoint: tTR))
            ctx.stroke(topFace, with: .color(.white.opacity(isPlayingNow ? 0.75 : 0.25)), lineWidth: 0.75)
        }
    }

    // MARK: - 1:1 3D Left Vertical Piano Keyboard (White Keys Full Length, Black Keys 62% Length)
    private func drawLeftPianoKeyboard3D(
        ctx: inout GraphicsContext,
        kbW: CGFloat, usableH: CGFloat, camH: Camera3DHorizontal,
        lo: Int, hi: Int, keyRects: [Int: (y: CGFloat, h: CGFloat)], activeColors: [Int: Color]
    ) {
        let frontLipW = min(20.0, max(10.0, kbW * 0.20))
        let topDepthW = kbW - frontLipW
        let maxWhiteTravel = frontLipW * 0.52
        let maxBlackTravel = frontLipW * 0.44

        ctx.fill(Path(CGRect(x: 0, y: 0, width: kbW, height: usableH)), with: .linearGradient(Gradient(colors: [Color(hex: 0x141822), Color(hex: 0x090B10)]), startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: kbW, y: 0)))
        ctx.fill(Path(CGRect(x: kbW - 3.2, y: 0, width: 3.2, height: usableH)), with: .color(Color(hex: 0x3A1E24)))

        // 1. White Keys (Full Length: back=strikeLine -> front=left edge, spanning seamlessly behind adjacent black keys)
        for p in lo...hi where !GmInstruments.isBlackKey(p) {
            guard let kr = keyRects[p] else { continue }
            let litCol = activeColors[p]
            let press: CGFloat = (litCol != nil) ? 1.0 : 0.0
            let glowCol = litCol ?? LuminaColors.accentChampagne
            let travel = press * maxWhiteTravel

            let padTop: CGFloat = (p < hi && GmInstruments.isBlackKey(p + 1)) ? kr.h * 0.48 : 0.0
            let padBot: CGFloat = (p > lo && GmInstruments.isBlackKey(p - 1)) ? kr.h * 0.48 : 0.0
            let byT = kr.y - padTop + 0.5
            let byB = kr.y + kr.h + padBot - 0.5

            let pBackT = camH.projectKeyPoint(yAtStrike: byT, xElevPx: -travel * 0.15, dxLeft: 3.0)
            let pBackB = camH.projectKeyPoint(yAtStrike: byB, xElevPx: -travel * 0.15, dxLeft: 3.0)
            let pFrontTopT = camH.projectKeyPoint(yAtStrike: byT, xElevPx: -travel, dxLeft: topDepthW)
            let pFrontTopB = camH.projectKeyPoint(yAtStrike: byB, xElevPx: -travel, dxLeft: topDepthW)
            let pFrontEdgeT = CGPoint(x: 0, y: pFrontTopT.y)
            let pFrontEdgeB = CGPoint(x: 0, y: pFrontTopB.y)

            var topPoly = Path(); topPoly.move(to: pBackT); topPoly.addLine(to: pBackB); topPoly.addLine(to: pFrontTopB); topPoly.addLine(to: pFrontTopT); topPoly.closeSubpath()
            let startCol = Color.lerp(Color(hex: 0xC8C6C0), glowCol.opacity(0.92), t: Double(press) * 0.82)
            let midCol = Color.lerp(Color(hex: 0xE7E5DF), Color.lerp(glowCol, Color(hex: 0xF2F0EA), t: 0.35), t: Double(press) * 0.72)
            let endCol = Color.lerp(Color(hex: 0xDDDAD3), Color.lerp(glowCol, Color(hex: 0xE6E3DC), t: 0.45), t: Double(press) * 0.65)
            ctx.fill(topPoly, with: .linearGradient(Gradient(colors: [endCol, midCol, startCol]), startPoint: pFrontTopT, endPoint: pBackT))
            ctx.stroke(topPoly, with: .color(.white.opacity(0.22 * (1.0 - Double(press) * 0.4))), lineWidth: 0.7)

            var lipPoly = Path(); lipPoly.move(to: pFrontTopT); lipPoly.addLine(to: pFrontTopB); lipPoly.addLine(to: pFrontEdgeB); lipPoly.addLine(to: pFrontEdgeT); lipPoly.closeSubpath()
            let lipTop = Color.lerp(Color(hex: 0xB5B2AA), glowCol.opacity(0.78), t: Double(press) * 0.70)
            let lipBot = Color.lerp(Color(hex: 0x8E8B84), Color.lerp(glowCol, Color(hex: 0x282C36), t: 0.55), t: Double(press) * 0.70)
            ctx.fill(lipPoly, with: .linearGradient(Gradient(colors: [lipBot, lipTop]), startPoint: pFrontEdgeT, endPoint: pFrontTopT))

            if p % 12 == 0 && kr.h >= 8.5 {
                ctx.draw(Text(GmInstruments.noteName(p)).font(.system(size: min(9.5, kr.h * 0.72), weight: .bold)).foregroundColor(press > 0.3 ? Color(hex: 0x151820) : Color(hex: 0x5D6472)), at: CGPoint(x: pFrontTopT.x + 12, y: (pFrontTopT.y + pFrontTopB.y) * 0.5))
            }
        }

        // 2. Raised 3D Black Keys (Shorter: 60% of white key length, anchored to strike line!)
        let blackDepthDx = topDepthW * 0.60
        let blackBaseElev = min(15.0, max(6.0, frontLipW * 0.62))
        let blackKeys = (lo...hi).filter { GmInstruments.isBlackKey($0) }.sorted { a, b in
            let ya = keyRects[a].map { $0.y + $0.h * 0.5 } ?? 0
            let yb = keyRects[b].map { $0.y + $0.h * 0.5 } ?? 0
            return abs(ya - camH.vy) > abs(yb - camH.vy)
        }

        for p in blackKeys {
            guard let kr = keyRects[p] else { continue }
            let litCol = activeColors[p]
            let press: CGFloat = (litCol != nil) ? 1.0 : 0.0
            let glowCol = litCol ?? LuminaColors.accentChampagne
            let elev = max(2.0, blackBaseElev - press * maxBlackTravel)

            let byT = kr.y; let byB = kr.y + kr.h
            let topInset = kr.h * 0.12
            let tyT = byT + topInset; let tyB = byB - topInset

            let baseBT = camH.projectKeyPoint(yAtStrike: byT, xElevPx: 0, dxLeft: 3.0)
            let baseBB = camH.projectKeyPoint(yAtStrike: byB, xElevPx: 0, dxLeft: 3.0)
            let baseFT = camH.projectKeyPoint(yAtStrike: byT, xElevPx: 0, dxLeft: blackDepthDx)
            let baseFB = camH.projectKeyPoint(yAtStrike: byB, xElevPx: 0, dxLeft: blackDepthDx)

            let topBT = camH.projectKeyPoint(yAtStrike: tyT, xElevPx: elev * 0.35, dxLeft: 3.0)
            let topBB = camH.projectKeyPoint(yAtStrike: tyB, xElevPx: elev * 0.35, dxLeft: 3.0)
            let topFT = camH.projectKeyPoint(yAtStrike: tyT, xElevPx: elev, dxLeft: blackDepthDx)
            let topFB = camH.projectKeyPoint(yAtStrike: tyB, xElevPx: elev, dxLeft: blackDepthDx)

            var topWall = Path(); topWall.move(to: baseBT); topWall.addLine(to: topBT); topWall.addLine(to: topFT); topWall.addLine(to: baseFT); topWall.closeSubpath()
            ctx.fill(topWall, with: .color(Color.lerp(Color(hex: 0x1F232C), glowCol.opacity(0.65), t: Double(press) * 0.55)))

            var botWall = Path(); botWall.move(to: baseBB); botWall.addLine(to: topBB); botWall.addLine(to: topFB); botWall.addLine(to: baseFB); botWall.closeSubpath()
            ctx.fill(botWall, with: .color(Color.lerp(Color(hex: 0x12151C), glowCol.opacity(0.50), t: Double(press) * 0.55)))

            var nose = Path(); nose.move(to: topFT); nose.addLine(to: topFB); nose.addLine(to: baseFB); nose.addLine(to: baseFT); nose.closeSubpath()
            ctx.fill(nose, with: .linearGradient(Gradient(colors: [Color.lerp(Color(hex: 0x0D0F14), Color.lerp(glowCol, Color(hex: 0x14171F), t: 0.45), t: Double(press) * 0.72), Color.lerp(Color(hex: 0x2B303C), glowCol, t: Double(press) * 0.72)]), startPoint: baseFT, endPoint: topFT))

            var topFace = Path(); topFace.move(to: topBT); topFace.addLine(to: topBB); topFace.addLine(to: topFB); topFace.addLine(to: topFT); topFace.closeSubpath()
            let topGrad = (press > 0.05) ? Gradient(colors: [Color.lerp(Color(hex: 0x161921), glowCol, t: 0.88), Color.lerp(Color(hex: 0x282C36), Color(hex: 0xF3F1EC), t: 0.85)]) : Gradient(colors: [Color(hex: 0x11141B), Color(hex: 0x181C24), Color(hex: 0x2E3340)])
            ctx.fill(topFace, with: .linearGradient(topGrad, startPoint: topFT, endPoint: topBT))

            var specEdge = Path(); specEdge.move(to: topFT); specEdge.addLine(to: topFB)
            ctx.stroke(specEdge, with: .color(.white.opacity(0.24 + Double(press) * 0.32)), lineWidth: 0.8)
        }
    }

    // MARK: - 2D Left Vertical Piano Keyboard (White Keys Full Length, Black Keys 60% Length on Right/Strike Side!)
    private func drawLeftPianoKeyboard2D(
        ctx: inout GraphicsContext,
        kbW: CGFloat, usableH: CGFloat,
        lo: Int, hi: Int, keyRects: [Int: (y: CGFloat, h: CGFloat)], activeColors: [Int: Color]
    ) {
        ctx.fill(Path(CGRect(x: 0, y: 0, width: kbW, height: usableH)), with: .color(Color(hex: 0x0B0D13)))

        // 1. White Keys (Full Width = kbW, spanning seamlessly behind black keys)
        for p in lo...hi where !GmInstruments.isBlackKey(p) {
            guard let kr = keyRects[p] else { continue }
            let lit = activeColors[p]
            let padTop: CGFloat = (p < hi && GmInstruments.isBlackKey(p + 1)) ? kr.h * 0.48 : 0.0
            let padBot: CGFloat = (p > lo && GmInstruments.isBlackKey(p - 1)) ? kr.h * 0.48 : 0.0
            let rect = CGRect(x: 0, y: kr.y - padTop + 0.5, width: kbW - 1, height: max(2, kr.h + padTop + padBot - 1.0))
            ctx.fill(Path(roundedRect: rect, cornerRadius: 2.5), with: .color(lit ?? Color(hex: 0xE8E6E0)))
            if p % 12 == 0 && kr.h >= 8.5 {
                ctx.draw(Text(GmInstruments.noteName(p)).font(.system(size: min(9, kr.h * 0.72), weight: .bold)).foregroundColor(Color(hex: 0x4A4E58)), at: CGPoint(x: 14, y: rect.midY))
            }
        }

        // 2. Black Keys (60% Length, anchored to the RIGHT strike-line side!)
        let blkW = kbW * 0.60
        for p in lo...hi where GmInstruments.isBlackKey(p) {
            guard let kr = keyRects[p] else { continue }
            let lit = activeColors[p]
            let rect = CGRect(x: kbW - blkW, y: kr.y + 0.5, width: blkW, height: max(2, kr.h - 1.0))
            ctx.fill(Path(roundedRect: rect, cornerRadius: 2.5), with: .color(lit ?? Color(hex: 0x161922)))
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
