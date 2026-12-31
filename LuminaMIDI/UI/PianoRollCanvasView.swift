import SwiftUI

struct PianoRollCanvasView: View {
    @EnvironmentObject var engine: IOSAudioEngine
    var bottomInset: CGFloat

    @State private var lastTouchPitch: Int? = nil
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

                // 2. Custom Background Image with Persisted Scale / Pan / Dim Overlay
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

                // 3. Real-Time Piano Roll + Keyboard Canvas
                TimelineView(.animation) { timeline in
                    let wallSec = timeline.date.timeIntervalSinceReferenceDate
                    Canvas { ctx, cSize in
                        guard cSize.width > 20 && cSize.height > 60 else { return }
                        if engine.rollMode == .waterfall {
                            drawWaterfall(ctx: &ctx, size: cSize, wallSec: wallSec)
                        } else {
                            drawHorizontal(ctx: &ctx, size: cSize, wallSec: wallSec)
                        }
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { val in
                            handleCanvasDrag(val: val, size: size)
                        }
                        .onEnded { _ in
                            if let p = lastTouchPitch {
                                engine.manualNoteOff(pitch: p)
                                lastTouchPitch = nil
                            }
                            dragStartYaw = engine.freeYaw
                            dragStartPitch = engine.freePitch
                        }
                )
                .simultaneousGesture(
                    TapGesture(count: 2).onEnded {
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

    // MARK: - Key Range & Layout Helpers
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

    // MARK: - Touch Handling (Keyboard Play vs Free 3D Orbit)
    private func handleCanvasDrag(val: DragGesture.Value, size: CGSize) {
        let (lo, hi) = keyRange()
        if engine.rollMode == .waterfall {
            let isLandscape = size.width > size.height
            let kbH: CGFloat = min(isLandscape ? 88 : 108, size.height * (isLandscape ? 0.20 : 0.145))
            let kbTop = size.height - bottomInset - kbH
            if val.location.y >= kbTop && val.location.y <= kbTop + kbH {
                let rects = buildWaterfallKeyRects(width: size.width, lo: lo, hi: hi)
                let blackH = kbH * 0.62
                var hitPitch: Int? = nil
                if val.location.y <= kbTop + blackH {
                    for p in lo...hi where GmInstruments.isBlackKey(p) {
                        if let r = rects[p], val.location.x >= r.x && val.location.x <= r.x + r.w {
                            hitPitch = p; break
                        }
                    }
                }
                if hitPitch == nil {
                    for p in lo...hi where !GmInstruments.isBlackKey(p) {
                        if let r = rects[p], val.location.x >= r.x && val.location.x <= r.x + r.w {
                            hitPitch = p; break
                        }
                    }
                }
                if let p = hitPitch, p != lastTouchPitch {
                    if let prev = lastTouchPitch { engine.manualNoteOff(pitch: prev) }
                    engine.manualNoteOn(pitch: p)
                    lastTouchPitch = p
                }
                return
            }
        } else {
            let kbW: CGFloat = min(74, size.width * 0.14)
            if val.location.x <= kbW && val.location.y <= size.height - bottomInset {
                let rects = buildHorizontalKeyRects(height: max(1, size.height - bottomInset), lo: lo, hi: hi)
                for p in lo...hi {
                    if let r = rects[p], val.location.y >= r.y && val.location.y <= r.y + r.h {
                        if p != lastTouchPitch {
                            if let prev = lastTouchPitch { engine.manualNoteOff(pitch: prev) }
                            engine.manualNoteOn(pitch: p)
                            lastTouchPitch = p
                        }
                        return
                    }
                }
            }
        }

        // Otherwise Free 3D Camera Orbit
        if engine.view3D == .free3D {
            let dx = Double(val.translation.width) / Double(max(1, size.width))
            let dy = Double(val.translation.height) / Double(max(1, size.height))
            engine.freeYaw = max(-0.65, min(0.65, dragStartYaw + dx * 1.1))
            engine.freePitch = max(0.05, min(1.0, dragStartPitch + dy * 0.85))
        }
    }

    // MARK: - 3D Projection Math (matches Android buildCamera3D)
    private func projectWaterfall(x: CGFloat, z: CGFloat, width: CGFloat, strikeY: CGFloat, wallSec: Double) -> CGPoint {
        guard engine.view3D != .flat2D else {
            return CGPoint(x: x, y: strikeY * (1.0 - z))
        }
        let kDepth: CGFloat
        let yawShift: CGFloat
        switch engine.view3D {
        case .flat2D: kDepth = 0.0001; yawShift = 0
        case .stage3D: kDepth = 0.90; yawShift = 0
        case .cockpit3D: kDepth = 1.85; yawShift = 0
        case .orbit3D: kDepth = 1.25; yawShift = CGFloat(sin(wallSec * 0.45)) * width * 0.14
        case .free3D:
            kDepth = CGFloat(0.25 + min(1.0, max(0.05, engine.freePitch)) * 2.15)
            yawShift = CGFloat(engine.freeYaw) * width * 0.55
        }
        let scale = 1.0 / max(0.12, 1.0 + kDepth * z)
        let vx = width * 0.5 + yawShift
        let px = vx + (x - vx) * scale
        let py = strikeY * (1.0 - z * scale)
        return CGPoint(x: px, y: py)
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

        // Subtle octave grid lines
        let gridCol = Color.white.opacity(0.055)
        for p in lo...hi where !GmInstruments.isBlackKey(p) && p % 12 == 0 {
            if let r = keyRects[p] {
                var gp = Path()
                gp.move(to: projectWaterfall(x: r.x, z: 1.0, width: size.width, strikeY: strikeY, wallSec: wallSec))
                gp.addLine(to: projectWaterfall(x: r.x, z: 0.0, width: size.width, strikeY: strikeY, wallSec: wallSec))
                ctx.stroke(gp, with: .color(gridCol), lineWidth: 0.9)
            }
        }

        // Track active keys for keyboard glow & strike flares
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
                    ctx: &ctx,
                    x: kr.x,
                    w: kr.w,
                    zHead: zHead,
                    zTail: zTail,
                    width: size.width,
                    strikeY: strikeY,
                    col: col,
                    isPlayingNow: isPlayingNow,
                    wallSec: wallSec,
                    pitch: n.pitch
                )
            }
        }

        // Glowing Strike Beam above piano keyboard
        let beamRect = CGRect(x: 0, y: strikeY - 2.2, width: size.width, height: 2.5)
        ctx.fill(
            Path(beamRect),
            with: .linearGradient(
                Gradient(colors: [
                    LuminaColors.accentPrimary.opacity(0.28),
                    LuminaColors.accentChampagne.opacity(0.65),
                    LuminaColors.accentPrimary.opacity(0.28)
                ]),
                startPoint: CGPoint(x: 0, y: strikeY),
                endPoint: CGPoint(x: size.width, y: strikeY)
            )
        )

        // Realistic 2D/3D Piano Keyboard
        drawBottomPianoKeyboard(
            ctx: &ctx,
            yStart: strikeY,
            kbH: kbH,
            lo: lo,
            hi: hi,
            keyRects: keyRects,
            activeColors: activeColors
        )
    }

    private func drawWaterfallNote(
        ctx: inout GraphicsContext,
        x: CGFloat,
        w: CGFloat,
        zHead: CGFloat,
        zTail: CGFloat,
        width: CGFloat,
        strikeY: CGFloat,
        col: Color,
        isPlayingNow: Bool,
        wallSec: Double,
        pitch: Int
    ) {
        let pad: CGFloat = max(0.8, w * 0.07)
        let x0 = x + pad
        let x1 = x + w - pad
        let cx = (x0 + x1) * 0.5

        let pTL = projectWaterfall(x: x0, z: zTail, width: width, strikeY: strikeY, wallSec: wallSec)
        let pTR = projectWaterfall(x: x1, z: zTail, width: width, strikeY: strikeY, wallSec: wallSec)
        let pBR = projectWaterfall(x: x1, z: zHead, width: width, strikeY: strikeY, wallSec: wallSec)
        let pBL = projectWaterfall(x: x0, z: zHead, width: width, strikeY: strikeY, wallSec: wallSec)

        switch engine.noteBarStyle {
        case .kimiMeteor:
            // Exact Kimi no Na wa / Sparkle laser-meteor style matching Image 1!
            let pHead = projectWaterfall(x: cx, z: zHead, width: width, strikeY: strikeY, wallSec: wallSec)
            let pTail = projectWaterfall(x: cx, z: zTail, width: width, strikeY: strikeY, wallSec: wallSec)
            let headHalfW = max(1.8, (pBR.x - pBL.x) * 0.5)

            // 1. Narrow outer luminous sheath
            if engine.enableGlow {
                let sheathW = headHalfW * 0.72
                var sheath = Path()
                sheath.move(to: CGPoint(x: pHead.x - sheathW, y: pHead.y))
                sheath.addLine(to: pTail)
                sheath.addLine(to: CGPoint(x: pHead.x + sheathW, y: pHead.y))
                sheath.closeSubpath()
                let sheathTint = Color.lerp(col, Color(hex: 0xD6EEFF), t: 0.45)
                ctx.fill(
                    sheath,
                    with: .linearGradient(
                        Gradient(colors: [
                            sheathTint.opacity(isPlayingNow ? 0.55 : 0.34),
                            col.opacity(0.16),
                            .clear
                        ]),
                        startPoint: pHead,
                        endPoint: pTail
                    )
                )
            }

            // 2. Razor-sharp tapered comet needle tail
            let needleW = max(1.0, headHalfW * 0.30)
            var needle = Path()
            needle.move(to: CGPoint(x: pHead.x - needleW, y: pHead.y))
            needle.addLine(to: pTail)
            needle.addLine(to: CGPoint(x: pHead.x + needleW, y: pHead.y))
            needle.closeSubpath()
            let midTint = Color.lerp(col, Color(hex: 0xEAF6FF), t: 0.55)
            ctx.fill(
                needle,
                with: .linearGradient(
                    Gradient(colors: [
                        Color.white.opacity(0.96),
                        midTint.opacity(0.75),
                        col.opacity(0.28),
                        .clear
                    ]),
                    startPoint: pHead,
                    endPoint: pTail
                )
            )

            // 3. Hair-thin incandescent white core line
            var coreLine = Path()
            coreLine.move(to: pHead)
            coreLine.addLine(to: CGPoint(x: pHead.x + (pTail.x - pHead.x) * 0.88, y: pHead.y + (pTail.y - pHead.y) * 0.88))
            ctx.stroke(
                coreLine,
                with: .linearGradient(
                    Gradient(colors: [Color.white.opacity(0.98), Color(hex: 0xE8F4FF, alpha: 0.55), .clear]),
                    startPoint: pHead,
                    endPoint: pTail
                ),
                lineWidth: max(0.9, headHalfW * 0.16)
            )

            // 4. 16-Ray Starburst Comet Head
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
                var ray = Path()
                ray.move(to: pHead)
                ray.addLine(to: CGPoint(x: ex, y: ey))
                ctx.stroke(
                    ray,
                    with: .linearGradient(
                        Gradient(colors: [(isPrimary ? Color.white : rayTint).opacity(rAlpha), .clear]),
                        startPoint: pHead,
                        endPoint: CGPoint(x: ex, y: ey)
                    ),
                    lineWidth: isPrimary ? 1.2 : 0.7
                )
            }

            // 5. Radial Bloom + Incandescent Core
            if engine.enableGlow {
                let bloomR = unitR * (isPlayingNow ? 3.0 : 2.1)
                let bloomRect = CGRect(x: pHead.x - bloomR, y: pHead.y - bloomR, width: bloomR * 2, height: bloomR * 2)
                ctx.fill(
                    Path(ellipseIn: bloomRect),
                    with: .radialGradient(
                        Gradient(colors: [
                            Color.white.opacity(isPlayingNow ? 0.92 : 0.76),
                            Color.lerp(col, Color(hex: 0xC8E8FF), t: 0.42).opacity(isPlayingNow ? 0.52 : 0.30),
                            .clear
                        ]),
                        center: pHead,
                        startRadius: 0,
                        endRadius: bloomR
                    )
                )
            }
            let c1 = unitR * 0.72
            ctx.fill(Path(ellipseIn: CGRect(x: pHead.x - c1, y: pHead.y - c1, width: c1 * 2, height: c1 * 2)), with: .color(Color.lerp(col, .white, t: 0.48)))
            let c2 = unitR * 0.46
            ctx.fill(Path(ellipseIn: CGRect(x: pHead.x - c2, y: pHead.y - c2, width: c2 * 2, height: c2 * 2)), with: .color(.white))

            // 6. Spark Particles on impact
            if engine.enableParticles && isPlayingNow {
                for s in 0..<5 {
                    let phase = (wallSec * 3.8 + Double(pitch) * 0.37 + Double(s) * 0.61).truncatingRemainder(dividingBy: 1.0)
                    let ang = -Double.pi * (0.15 + 0.70 * Double(s) / 4.0) + sin(wallSec * 4 + Double(s)) * 0.2
                    let dist = CGFloat(phase) * unitR * 5.2
                    let sx = pHead.x + CGFloat(cos(ang)) * dist
                    let sy = pHead.y + CGFloat(sin(ang)) * dist
                    let pr = max(1.0, (1.0 - CGFloat(phase)) * 2.2)
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: sx - pr, y: sy - pr, width: pr * 2, height: pr * 2)),
                        with: .color(Color.white.opacity((1.0 - phase) * 0.85))
                    )
                }
            }

        case .meteor:
            var quad = Path()
            quad.move(to: pTL); quad.addLine(to: pTR); quad.addLine(to: pBR); quad.addLine(to: pBL); quad.closeSubpath()
            ctx.fill(
                quad,
                with: .linearGradient(
                    Gradient(colors: [col.opacity(0.06), col.opacity(0.72), Color.white.opacity(0.95)]),
                    startPoint: pTL,
                    endPoint: pBL
                )
            )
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
                var quad = Path()
                quad.move(to: pTL); quad.addLine(to: pTR); quad.addLine(to: pBR); quad.addLine(to: pBL); quad.closeSubpath()
                ctx.fill(quad, with: .linearGradient(Gradient(colors: [col.opacity(0.76), Color.lerp(col, .white, t: isPlayingNow ? 0.35 : 0.14)]), startPoint: pTL, endPoint: pBL))
                ctx.stroke(quad, with: .color(.white.opacity(isPlayingNow ? 0.75 : 0.26)), lineWidth: 0.9)
            }

        case .rectangle:
            var quad = Path()
            quad.move(to: pTL); quad.addLine(to: pTR); quad.addLine(to: pBR); quad.addLine(to: pBL); quad.closeSubpath()
            ctx.fill(quad, with: .color(col.opacity(isPlayingNow ? 0.96 : 0.84)))
            ctx.stroke(quad, with: .color(.white.opacity(isPlayingNow ? 0.72 : 0.22)), lineWidth: 0.8)
        }
    }

    private func drawBottomPianoKeyboard(
        ctx: inout GraphicsContext,
        yStart: CGFloat,
        kbH: CGFloat,
        lo: Int,
        hi: Int,
        keyRects: [Int: (x: CGFloat, w: CGFloat)],
        activeColors: [Int: Color]
    ) {
        // Dark base plate behind keys
        ctx.fill(Path(CGRect(x: 0, y: yStart, width: 4000, height: kbH + 4)), with: .color(Color(hex: 0x0B0D13)))

        // 1. White Keys (Warm Ivory Gradient + Bevel + Illumination)
        for p in lo...hi where !GmInstruments.isBlackKey(p) {
            guard let kr = keyRects[p] else { continue }
            let litCol = activeColors[p]
            let press: CGFloat = (litCol != nil) ? 1.0 : 0.0
            let shiftY = press * 3.8
            let rect = CGRect(x: kr.x + 0.6, y: yStart + shiftY, width: max(1, kr.w - 1.2), height: max(4, kbH - shiftY))

            let topCol = litCol != nil ? Color.lerp(Color(hex: 0xCFCDC7), litCol!, t: 0.86) : Color(hex: 0xCFCDC7)
            let midCol = litCol != nil ? Color.lerp(Color(hex: 0xE8E6E0), litCol!, t: 0.52) : Color(hex: 0xECEAE4)
            let botCol = litCol != nil ? Color.lerp(Color(hex: 0xDAD8D2), litCol!, t: 0.30) : Color(hex: 0xDCDAD3)

            ctx.fill(
                Path(roundedRect: rect, cornerRadius: 3.0),
                with: .linearGradient(
                    Gradient(colors: [topCol, midCol, botCol]),
                    startPoint: CGPoint(x: rect.midX, y: rect.minY),
                    endPoint: CGPoint(x: rect.midX, y: rect.maxY)
                )
            )

            if engine.enableGlow, let lc = litCol {
                let gr = kr.w * 0.95
                ctx.fill(
                    Path(ellipseIn: CGRect(x: rect.midX - gr, y: yStart - gr * 0.4, width: gr * 2, height: gr * 1.1)),
                    with: .color(lc.opacity(0.35))
                )
            }

            if p % 12 == 0 && kr.w >= 11 {
                let lbl = Text(GmInstruments.noteName(p))
                    .font(.system(size: min(11, max(7.5, kr.w * 0.42)), weight: .semibold))
                    .foregroundColor(litCol != nil ? Color(hex: 0x151820) : Color(hex: 0x6B707B))
                ctx.draw(lbl, at: CGPoint(x: rect.midX, y: yStart + kbH - 9))
            }
        }

        // 2. Black Keys (Obsidian Sculpted Gradient + Shadow + Top Highlight)
        let blackH = kbH * 0.62
        for p in lo...hi where GmInstruments.isBlackKey(p) {
            guard let kr = keyRects[p] else { continue }
            let litCol = activeColors[p]
            let press: CGFloat = (litCol != nil) ? 1.0 : 0.0
            let shiftY = press * 2.8

            // Grounded shadow
            let shRect = CGRect(x: kr.x + 1.2, y: yStart + 2 + shiftY, width: kr.w, height: blackH + 2.5 - shiftY)
            ctx.fill(Path(roundedRect: shRect, cornerRadius: 3.0), with: .color(.black.opacity(0.45)))

            let rect = CGRect(x: kr.x, y: yStart + shiftY, width: kr.w, height: blackH - shiftY * 0.4)
            let cTop = litCol != nil ? Color.lerp(Color(hex: 0x282C36), Color(hex: 0xF3F1EC), t: 0.72) : Color(hex: 0x2A2F3A)
            let cMid = litCol != nil ? Color.lerp(Color(hex: 0x161921), litCol!, t: 0.85) : Color(hex: 0x151820)
            let cBot = litCol != nil ? Color.lerp(Color(hex: 0x0D0F14), litCol!, t: 0.65) : Color(hex: 0x0C0E13)

            ctx.fill(
                Path(roundedRect: rect, cornerRadius: 3.0),
                with: .linearGradient(
                    Gradient(colors: [cTop, cMid, cBot]),
                    startPoint: CGPoint(x: rect.midX, y: rect.minY),
                    endPoint: CGPoint(x: rect.midX, y: rect.maxY)
                )
            )
            if litCol == nil {
                ctx.fill(
                    Path(CGRect(x: rect.minX + 1.4, y: rect.minY + 1.8, width: max(1, rect.width - 2.8), height: blackH * 0.68)),
                    with: .color(.white.opacity(0.10))
                )
            }
        }
    }

    // MARK: - HORIZONTAL DAW MODE
    private func drawHorizontal(ctx: inout GraphicsContext, size: CGSize, wallSec: Double) {
        let now = engine.positionSec
        let usableH = max(80, size.height - bottomInset)
        let kbW: CGFloat = min(74, size.width * 0.14)
        let rollW = max(80, size.width - kbW)
        let (lo, hi) = keyRange()
        let keyRects = buildHorizontalKeyRects(height: usableH, lo: lo, hi: hi)
        let lookahead = max(1.0, engine.lookaheadSec)

        var activeColors: [Int: Color] = [:]
        for p in engine.manualPressedKeys { activeColors[p] = LuminaColors.accentChampagne }

        // Subtle horizontal octave lines
        for p in lo...hi where p % 12 == 0 {
            if let kr = keyRects[p] {
                var gp = Path()
                gp.move(to: CGPoint(x: kbW, y: kr.y + kr.h))
                gp.addLine(to: CGPoint(x: size.width, y: kr.y + kr.h))
                ctx.stroke(gp, with: .color(.white.opacity(0.06)), lineWidth: 0.8)
            }
        }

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

                let xL = kbW + CGFloat(max(0.0, (n.startSec - now) / lookahead)) * rollW
                let xR = kbW + CGFloat(min(1.0, (n.endSec - now) / lookahead)) * rollW
                let rect = CGRect(x: xL, y: kr.y + 1, width: max(3, xR - xL), height: max(2.5, kr.h - 2))

                if engine.noteBarStyle == .kimiMeteor || engine.noteBarStyle == .meteor {
                    ctx.fill(
                        Path(roundedRect: rect, cornerRadius: rect.height * 0.5),
                        with: .linearGradient(
                            Gradient(colors: [.white, col.opacity(0.85), col.opacity(0.12)]),
                            startPoint: CGPoint(x: rect.minX, y: rect.midY),
                            endPoint: CGPoint(x: rect.maxX, y: rect.midY)
                        )
                    )
                    let r = max(2.5, rect.height * 0.65)
                    ctx.fill(Path(ellipseIn: CGRect(x: rect.minX - r, y: rect.midY - r, width: r * 2, height: r * 2)), with: .color(.white))
                } else {
                    let cr = engine.noteBarStyle == .rounded ? min(rect.height * 0.45, 5.0) : 1.5
                    ctx.fill(Path(roundedRect: rect, cornerRadius: cr), with: .color(col.opacity(isPlayingNow ? 0.96 : 0.84)))
                    ctx.stroke(Path(roundedRect: rect, cornerRadius: cr), with: .color(.white.opacity(0.25)), lineWidth: 0.7)
                }
            }
        }

        // Playhead vertical line
        var ph = Path()
        ph.move(to: CGPoint(x: kbW, y: 0))
        ph.addLine(to: CGPoint(x: kbW, y: usableH))
        ctx.stroke(ph, with: .color(LuminaColors.accentChampagne.opacity(0.7)), lineWidth: 2)

        // Left Vertical Keyboard
        for p in lo...hi {
            guard let kr = keyRects[p] else { continue }
            let isBlk = GmInstruments.isBlackKey(p)
            let lit = activeColors[p]
            let rect = CGRect(x: 0, y: kr.y + 0.4, width: isBlk ? kbW * 0.64 : kbW - 1, height: max(2, kr.h - 0.8))
            let fill = lit ?? (isBlk ? Color(hex: 0x1A1E28) : Color(hex: 0xE6E4DE))
            ctx.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(fill))
            if p % 12 == 0 && kr.h >= 9 {
                let lbl = Text(GmInstruments.noteName(p))
                    .font(.system(size: min(9, kr.h * 0.75), weight: .bold))
                    .foregroundColor(Color(hex: 0x4A4E58))
                ctx.draw(lbl, at: CGPoint(x: kbW - 14, y: rect.midY))
            }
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
