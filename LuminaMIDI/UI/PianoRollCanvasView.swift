import SwiftUI

struct PianoRollCanvasView: View {
    @EnvironmentObject var engine: IOSAudioEngine
    @State private var pressedManualKeys: Set<Int> = []

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // 1. Theme Background
                (engine.themeMode == .dark
                    ? LinearGradient(colors: [Color(red: 0.03, green: 0.04, blue: 0.08), Color(red: 0.06, green: 0.07, blue: 0.14)], startPoint: .top, endPoint: .bottom)
                    : LinearGradient(colors: [Color(white: 0.98), Color(white: 0.93)], startPoint: .top, endPoint: .bottom))
                .ignoresSafeArea()

                // 2. Custom Uncropped Background Image with Scale / Pan / Opacity / Blur
                if let bg = engine.backgroundImage {
                    Image(uiImage: bg)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .scaleEffect(engine.bgScale)
                        .offset(x: engine.bgOffsetX, y: engine.bgOffsetY)
                        .blur(radius: engine.bgBlur)
                        .opacity(engine.bgOpacity)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .ignoresSafeArea()
                }

                // 3. Real-Time 2D/3D Waterfall & Kimi Meteor Canvas
                TimelineView(.animation) { _ in
                    Canvas { ctx, size in
                        let now = engine.positionSec
                        let isLandscape = size.width > size.height
                        let kbHeight: CGFloat = engine.showKeyboard ? min(isLandscape ? 115 : 135, size.height * (isLandscape ? 0.22 : 0.16)) : 0
                        let rollH = max(100, size.height - kbHeight)
                        let lowKey = 21, highKey = 108
                        let whiteCount = 52
                        let whiteW = size.width / CGFloat(whiteCount)
                        let lookahead = max(1.5, engine.lookaheadSec)

                        // Helper for 3D perspective projection
                        func project(x: CGFloat, yNorm: CGFloat) -> CGPoint {
                            // yNorm: 0 at top (far), 1 at keyboard (near)
                            if !engine.enable3D {
                                return CGPoint(x: x, y: yNorm * rollH)
                            }
                            let tilt = CGFloat(engine.cameraTilt)
                            let yaw = CGFloat(engine.cameraYaw)
                            let depth = 1.0 - yNorm
                            let scale = 1.0 / (1.0 + depth * tilt * 1.45)
                            let cx = size.width * 0.5 + yaw * size.width * 0.35 * depth
                            let px = cx + (x - size.width * 0.5) * scale
                            let py = rollH * (1.0 - (1.0 - yNorm) * scale)
                            return CGPoint(x: px, y: py)
                        }

                        // Subtle octave grid lines
                        let gridColor = engine.themeMode == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.06)
                        var wIdxGrid = 0
                        for p in lowKey...highKey where !isBlack(p) {
                            if p % 12 == 0 {
                                let gx = CGFloat(wIdxGrid) * whiteW
                                var path = Path()
                                path.move(to: project(x: gx, yNorm: 0))
                                path.addLine(to: project(x: gx, yNorm: 1))
                                ctx.stroke(path, with: .color(gridColor), lineWidth: 1)
                            }
                            wIdxGrid += 1
                        }

                        // Track active notes for keyboard illumination
                        var activeKeyColors: [Int: Color] = [:]

                        // Draw Falling Notes
                        if let song = engine.song {
                            let winEnd = now + lookahead
                            for n in song.notes {
                                if n.startSec > winEnd { break }
                                if n.endSec < now - 0.08 || n.isPercussion { continue }
                                if engine.tracks.indices.contains(n.trackIndex), !engine.tracks[n.trackIndex].visible { continue }

                                let col = engine.tracks.indices.contains(n.trackIndex) ? engine.tracks[n.trackIndex].color : .cyan
                                let isActive = (n.startSec <= now && n.endSec >= now)
                                if isActive { activeKeyColors[n.pitch] = col }

                                let x0 = keyX(pitch: n.pitch, whiteW: whiteW) + 1
                                let w = max(3, (isBlack(n.pitch) ? whiteW * 0.62 : whiteW - 2))
                                let yBotNorm = CGFloat(1.0 - max(0.0, (n.startSec - now) / lookahead))
                                let yTopNorm = CGFloat(1.0 - min(1.0, (n.endSec - now) / lookahead))

                                let pTL = project(x: x0, yNorm: yTopNorm)
                                let pTR = project(x: x0 + w, yNorm: yTopNorm)
                                let pBR = project(x: x0 + w, yNorm: yBotNorm)
                                let pBL = project(x: x0, yNorm: yBotNorm)

                                var quad = Path()
                                quad.move(to: pTL)
                                quad.addLine(to: pTR)
                                quad.addLine(to: pBR)
                                quad.addLine(to: pBL)
                                quad.closeSubpath()

                                switch engine.noteStyle {
                                case .kimiMeteor:
                                    // Glowing meteor tail gradient + bright white-gold comet head
                                    let grad = Gradient(colors: [col.opacity(0.08), col.opacity(0.75), Color.white.opacity(0.95)])
                                    ctx.fill(quad, with: .linearGradient(grad, startPoint: pTL, endPoint: pBL))
                                    let headCenter = CGPoint(x: (pBL.x + pBR.x) * 0.5, y: pBL.y)
                                    let r = max(3.5, (pBR.x - pBL.x) * 0.55)
                                    let glowRect = CGRect(x: headCenter.x - r * 1.9, y: headCenter.y - r * 1.9, width: r * 3.8, height: r * 3.8)
                                    ctx.fill(Path(ellipseIn: glowRect), with: .color(col.opacity(isActive ? 0.55 : 0.25)))
                                    let coreRect = CGRect(x: headCenter.x - r * 0.65, y: headCenter.y - r * 0.65, width: r * 1.3, height: r * 1.3)
                                    ctx.fill(Path(ellipseIn: coreRect), with: .color(.white))
                                    if isActive {
                                        // Sparkle burst at impact line
                                        for s in 0..<4 {
                                            let ang = Double(s) * 1.57 + now * 8.0
                                            let sx = headCenter.x + CGFloat(cos(ang)) * r * 2.2
                                            let sy = headCenter.y - abs(CGFloat(sin(ang))) * r * 2.2
                                            ctx.fill(Path(ellipseIn: CGRect(x: sx - 1.5, y: sy - 1.5, width: 3, height: 3)), with: .color(.white.opacity(0.9)))
                                        }
                                    }
                                case .classic:
                                    ctx.fill(quad, with: .color(col.opacity(0.90)))
                                    ctx.stroke(quad, with: .color(.white.opacity(0.25)), lineWidth: 0.8)
                                case .neon:
                                    ctx.stroke(quad, with: .color(col.opacity(0.45)), lineWidth: 4.0)
                                    ctx.fill(quad, with: .color(col.opacity(0.35)))
                                    ctx.stroke(quad, with: .color(.white.opacity(0.85)), lineWidth: 1.2)
                                case .glass:
                                    ctx.fill(quad, with: .color(col.opacity(0.42)))
                                    ctx.stroke(quad, with: .color(.white.opacity(0.55)), lineWidth: 1.0)
                                case .minimal:
                                    var line = Path()
                                    line.move(to: CGPoint(x: (pTL.x + pTR.x) * 0.5, y: pTL.y))
                                    line.addLine(to: CGPoint(x: (pBL.x + pBR.x) * 0.5, y: pBL.y))
                                    ctx.stroke(line, with: .color(col), lineWidth: max(2.5, w * 0.4))
                                }
                            }
                        }

                        // Impact Glow Bar
                        if engine.showKeyboard {
                            let barRect = CGRect(x: 0, y: rollH - 2, width: size.width, height: 3)
                            ctx.fill(Path(barRect), with: .color(.cyan.opacity(0.45)))

                            // Draw 88-Key Piano Keyboard
                            var wIdx = 0
                            for p in lowKey...highKey where !isBlack(p) {
                                let r = CGRect(x: CGFloat(wIdx) * whiteW, y: rollH, width: max(1, whiteW - 1), height: kbHeight)
                                let lit = activeKeyColors[p] ?? (pressedManualKeys.contains(p) ? .cyan : nil)
                                ctx.fill(Path(roundedRect: r, cornerRadius: 2), with: .color(lit ?? Color(white: 0.94)))
                                wIdx += 1
                            }
                            wIdx = 0
                            for p in lowKey...highKey {
                                if !isBlack(p) { wIdx += 1 }
                                else {
                                    let bw = whiteW * 0.62
                                    let r = CGRect(x: CGFloat(wIdx) * whiteW - bw * 0.5, y: rollH, width: bw, height: kbHeight * 0.62)
                                    let lit = activeKeyColors[p] ?? (pressedManualKeys.contains(p) ? .cyan : nil)
                                    ctx.fill(Path(roundedRect: r, cornerRadius: 2), with: .color(lit ?? Color(white: 0.12)))
                                }
                            }
                        }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 12)
                            .onChanged { val in
                                if engine.enable3D {
                                    let dx = Double(val.translation.width) / Double(max(1, geo.size.width))
                                    let dy = Double(val.translation.height) / Double(max(1, geo.size.height))
                                    engine.cameraYaw = max(-0.5, min(0.5, dx * 0.8))
                                    engine.cameraTilt = max(0.05, min(0.85, 0.42 + dy * 0.6))
                                }
                            }
                    )
                }
            }
        }
    }

    private func isBlack(_ p: Int) -> Bool { [1, 3, 6, 8, 10].contains(p % 12) }
    private func keyX(pitch: Int, whiteW: CGFloat) -> CGFloat {
        var w = 0
        for p in 21..<pitch where !isBlack(p) { w += 1 }
        return isBlack(pitch) ? CGFloat(w) * whiteW - whiteW * 0.31 : CGFloat(w) * whiteW
    }
}
