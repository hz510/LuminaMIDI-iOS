import SwiftUI

final class SpectrumParticleEngine {
    struct Mote {
        var x: CGFloat
        var y: CGFloat
        var vx: CGFloat
        var vy: CGFloat
        var life: CGFloat
        var maxLife: CGFloat
        var radius: CGFloat
        var color: Color
    }
    struct Ring {
        var cx: CGFloat
        var cy: CGFloat
        var r: CGFloat
        var maxR: CGFloat
        var life: CGFloat
        var color: Color
    }

    var motes: [Mote] = []
    var rings: [Ring] = []
    var smoothBands: [CGFloat] = Array(repeating: 0, count: 48)
    var peakCaps: [CGFloat] = Array(repeating: 0, count: 48)
    var lastTime: Double = 0
    var lastBass: CGFloat = 0

    func step(now: Double, rawBands: [Float], size: CGSize, style: VisualizerStyle, colors: [Color], enableParticles: Bool) {
        let dt = lastTime > 0 ? CGFloat(min(0.05, max(0.004, now - lastTime))) : 0.016
        lastTime = now

        let n = min(smoothBands.count, rawBands.count)
        for i in 0..<n {
            let target = CGFloat(min(1.0, max(0.0, Double(rawBands[i]) * 1.45)))
            if target > smoothBands[i] {
                smoothBands[i] += (target - smoothBands[i]) * 0.55
            } else {
                smoothBands[i] += (target - smoothBands[i]) * 0.18
            }
            if smoothBands[i] > peakCaps[i] {
                peakCaps[i] = smoothBands[i]
            } else {
                peakCaps[i] = max(0, peakCaps[i] - dt * 0.42)
            }
        }

        // Update existing motes
        var nextMotes: [Mote] = []
        nextMotes.reserveCapacity(motes.count)
        for var m in motes {
            m.life -= dt
            if m.life > 0 {
                m.x += m.vx * dt
                m.y += m.vy * dt
                if style != .radialHalo { m.vy -= 12 * dt }
                nextMotes.append(m)
            }
        }
        motes = nextMotes

        // Update rings
        var nextRings: [Ring] = []
        for var r in rings {
            r.life -= dt * 1.6
            if r.life > 0 {
                r.r += (r.maxR - r.r) * dt * 5.0
                nextRings.append(r)
            }
        }
        rings = nextRings

        guard enableParticles else { return }

        // Spawn motes from active frequency peaks
        let baselineY = size.height * 0.78
        let maxBarH = size.height * 0.68
        let stepW = size.width / CGFloat(max(1, n))

        for i in stride(from: 0, to: n, by: 2) {
            let v = smoothBands[i]
            if v > 0.32 && motes.count < 140 && Int.random(in: 0..<5) == 0 {
                let t = Double(i) / Double(max(1, n - 1))
                let col = Self.bandColor(t: t, colors: colors)
                if style == .radialHalo {
                    let ang = CGFloat(t * Double.pi * 2.0 - Double.pi * 0.5)
                    let baseR = min(size.width, size.height) * 0.28
                    let px = size.width * 0.5 + cos(ang) * baseR
                    let py = size.height * 0.52 + sin(ang) * baseR
                    let spd = CGFloat.random(in: 24...68)
                    motes.append(Mote(x: px, y: py, vx: cos(ang) * spd, vy: sin(ang) * spd, life: 0.9, maxLife: 0.9, radius: CGFloat.random(in: 1.4...2.8), color: col))
                } else {
                    let px = CGFloat(i) * stepW + stepW * 0.5
                    let py = baselineY - v * maxBarH
                    motes.append(Mote(x: px, y: py, vx: CGFloat.random(in: -14...14), vy: CGFloat.random(in: -48 ... -18), life: 1.1, maxLife: 1.1, radius: CGFloat.random(in: 1.3...2.6), color: col))
                }
            }
        }

        // Bass shockwave ring in radial mode
        let bass = smoothBands.prefix(6).reduce(0, +) / 6.0
        if style == .radialHalo && bass > 0.45 && (bass - lastBass) > 0.08 && rings.count < 4 {
            let baseR = min(size.width, size.height) * 0.28
            rings.append(Ring(cx: size.width * 0.5, cy: size.height * 0.52, r: baseR, maxR: baseR * 2.1, life: 1.0, color: colors[2]))
        }
        lastBass = bass
    }

    static func bandColor(t: Double, colors: [Color]) -> Color {
        let u = min(1.0, max(0.0, t))
        if u < 0.35 { return Color.lerp(colors[0], colors[1], t: u / 0.35) }
        if u < 0.72 { return Color.lerp(colors[1], colors[2], t: (u - 0.35) / 0.37) }
        return Color.lerp(colors[2], colors[3], t: (u - 0.72) / 0.28)
    }
}

struct SpectrumVisualizerView: View {
    @EnvironmentObject var engine: IOSAudioEngine
    @State private var particleEngine = SpectrumParticleEngine()

    var body: some View {
        let paletteCols = spectrumColors(for: engine.noteColorPalette)
        TimelineView(.animation) { timeline in
            let now = timeline.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                guard size.width > 20 && size.height > 20 else { return }
                particleEngine.step(
                    now: now,
                    rawBands: engine.spectrumBands,
                    size: size,
                    style: engine.visualizerStyle,
                    colors: paletteCols,
                    enableParticles: engine.enableParticles
                )
                switch engine.visualizerStyle {
                case .glassBars:
                    drawGlassBars(ctx: &ctx, size: size, colors: paletteCols)
                case .silkWave:
                    drawSilkWave(ctx: &ctx, size: size, colors: paletteCols)
                case .radialHalo:
                    drawRadialHalo(ctx: &ctx, size: size, colors: paletteCols)
                }
                if engine.enableParticles {
                    drawParticles(ctx: &ctx)
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func spectrumColors(for palette: NoteColorPalette) -> [Color] {
        if palette == .morandi {
            return [LuminaColors.accentPrimary, LuminaColors.accentLavender, LuminaColors.accentChampagne, LuminaColors.accentSage]
        }
        return Array(GmInstruments.colors(for: palette).prefix(4))
    }

    private func drawParticles(ctx: inout GraphicsContext) {
        for r in particleEngine.rings {
            let rect = CGRect(x: r.cx - r.r, y: r.cy - r.r, width: r.r * 2, height: r.r * 2)
            ctx.stroke(Path(ellipseIn: rect), with: .color(r.color.opacity(Double(r.life) * 0.45)), lineWidth: 1.5)
        }
        for m in particleEngine.motes {
            let alpha = Double(max(0, m.life / m.maxLife))
            if engine.enableGlow {
                let gr = m.radius * 2.4
                ctx.fill(Path(ellipseIn: CGRect(x: m.x - gr, y: m.y - gr, width: gr * 2, height: gr * 2)), with: .color(m.color.opacity(alpha * 0.30)))
            }
            ctx.fill(Path(ellipseIn: CGRect(x: m.x - m.radius, y: m.y - m.radius, width: m.radius * 2, height: m.radius * 2)), with: .color(Color.white.opacity(alpha * 0.85)))
        }
    }

    private func drawGlassBars(ctx: inout GraphicsContext, size: CGSize, colors: [Color]) {
        let bands = particleEngine.smoothBands
        let caps = particleEngine.peakCaps
        let n = max(1, bands.count)
        let baselineY = size.height * 0.78
        let maxBarH = size.height * 0.68
        let step = size.width / CGFloat(n)
        let barW = max(2.0, step * 0.64)

        var hLine = Path()
        hLine.move(to: CGPoint(x: 0, y: baselineY))
        hLine.addLine(to: CGPoint(x: size.width, y: baselineY))
        ctx.stroke(hLine, with: .color(.white.opacity(0.10)), lineWidth: 0.8)

        for i in 0..<n {
            let v = max(0.025, bands[i])
            let bh = max(2.5, v * maxBarH)
            let bx = CGFloat(i) * step + (step - barW) * 0.5
            let col = SpectrumParticleEngine.bandColor(t: Double(i) / Double(max(1, n - 1)), colors: colors)

            let rect = CGRect(x: bx, y: baselineY - bh, width: barW, height: bh)
            ctx.fill(
                Path(roundedRect: rect, cornerRadius: barW * 0.45),
                with: .linearGradient(
                    Gradient(colors: [col.opacity(0.62), col.opacity(0.14)]),
                    startPoint: CGPoint(x: rect.midX, y: rect.minY),
                    endPoint: CGPoint(x: rect.midX, y: rect.maxY)
                )
            )

            // Floating Peak Cap
            let capY = baselineY - max(bh, caps[i] * maxBarH) - 2.6
            ctx.fill(Path(roundedRect: CGRect(x: bx, y: capY, width: barW, height: 1.8), cornerRadius: 1), with: .color(Color.white.opacity(0.65)))

            // Mirror Reflection
            let refH = bh * 0.28
            let refRect = CGRect(x: bx, y: baselineY + 1.5, width: barW, height: refH)
            ctx.fill(
                Path(roundedRect: refRect, cornerRadius: barW * 0.35),
                with: .linearGradient(
                    Gradient(colors: [col.opacity(0.22), .clear]),
                    startPoint: CGPoint(x: refRect.midX, y: refRect.minY),
                    endPoint: CGPoint(x: refRect.midX, y: refRect.maxY)
                )
            )
        }

        let wave = engine.waveformSamples
        if wave.count > 4 {
            var wp = Path()
            let dx = size.width / CGFloat(wave.count - 1)
            for i in 0..<wave.count {
                let x = CGFloat(i) * dx
                let y = baselineY - CGFloat(wave[i]) * (size.height * 0.24)
                if i == 0 { wp.move(to: CGPoint(x: x, y: y)) } else { wp.addLine(to: CGPoint(x: x, y: y)) }
            }
            ctx.stroke(wp, with: .color(LuminaColors.accentChampagne.opacity(0.35)), lineWidth: 1.2)
        }
    }

    private func drawSilkWave(ctx: inout GraphicsContext, size: CGSize, colors: [Color]) {
        let wave = engine.waveformSamples
        guard wave.count > 4 else { return }
        let cy = size.height * 0.55
        let amp = size.height * 0.38
        let dx = size.width / CGFloat(wave.count - 1)

        var p1 = Path()
        var fill1 = Path()
        fill1.move(to: CGPoint(x: 0, y: cy))
        for i in 0..<wave.count {
            let x = CGFloat(i) * dx
            let y = cy - CGFloat(wave[i]) * amp
            if i == 0 { p1.move(to: CGPoint(x: x, y: y)) } else { p1.addLine(to: CGPoint(x: x, y: y)) }
            fill1.addLine(to: CGPoint(x: x, y: y))
        }
        fill1.addLine(to: CGPoint(x: size.width, y: cy))
        fill1.closeSubpath()

        ctx.fill(
            fill1,
            with: .linearGradient(
                Gradient(colors: [colors[0].opacity(0.24), colors[2].opacity(0.18), .clear]),
                startPoint: CGPoint(x: 0, y: cy - amp),
                endPoint: CGPoint(x: 0, y: cy + amp)
            )
        )
        ctx.stroke(
            p1,
            with: .linearGradient(
                Gradient(colors: [colors[0].opacity(0.78), colors[1].opacity(0.88), colors[2].opacity(0.88), colors[3].opacity(0.78)]),
                startPoint: CGPoint(x: 0, y: cy),
                endPoint: CGPoint(x: size.width, y: cy)
            ),
            lineWidth: 2.0
        )

        var p2 = Path()
        for i in 0..<wave.count {
            let x = CGFloat(i) * dx
            let y = cy + CGFloat(wave[i]) * amp * 0.55
            if i == 0 { p2.move(to: CGPoint(x: x, y: y)) } else { p2.addLine(to: CGPoint(x: x, y: y)) }
        }
        ctx.stroke(p2, with: .color(colors[1].opacity(0.38)), lineWidth: 1.2)
    }

    private func drawRadialHalo(ctx: inout GraphicsContext, size: CGSize, colors: [Color]) {
        let bands = particleEngine.smoothBands
        let n = max(1, bands.count)
        let cx = size.width * 0.5
        let cy = size.height * 0.52
        let baseR = min(size.width, size.height) * 0.28
        let maxExt = min(size.width, size.height) * 0.20

        let bassEnergy = bands.prefix(6).reduce(0, +) / 6.0
        let ringR = baseR * (1.0 + bassEnergy * 0.16)

        ctx.stroke(
            Path(ellipseIn: CGRect(x: cx - ringR, y: cy - ringR, width: ringR * 2, height: ringR * 2)),
            with: .color(colors[2].opacity(0.28 + Double(bassEnergy) * 0.35)),
            lineWidth: 1.4
        )

        for i in 0..<n {
            let ang = (Double(i) / Double(n)) * Double.pi * 2.0 - Double.pi * 0.5
            let v = max(0.05, bands[i])
            let r0 = ringR + 2
            let r1 = r0 + v * maxExt
            let p0 = CGPoint(x: cx + CGFloat(cos(ang)) * r0, y: cy + CGFloat(sin(ang)) * r0)
            let p1 = CGPoint(x: cx + CGFloat(cos(ang)) * r1, y: cy + CGFloat(sin(ang)) * r1)
            let col = SpectrumParticleEngine.bandColor(t: Double(i) / Double(n), colors: colors)
            var seg = Path()
            seg.move(to: p0)
            seg.addLine(to: p1)
            ctx.stroke(seg, with: .color(col.opacity(0.78)), lineWidth: 2.6)
        }
    }
}
