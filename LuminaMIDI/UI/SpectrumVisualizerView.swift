import SwiftUI

struct SpectrumVisualizerView: View {
    @EnvironmentObject var engine: IOSAudioEngine

    var body: some View {
        let paletteCols = spectrumColors(for: engine.noteColorPalette)
        Canvas { ctx, size in
            guard size.width > 20 && size.height > 20 else { return }
            switch engine.visualizerStyle {
            case .glassBars:
                drawGlassBars(ctx: &ctx, size: size, colors: paletteCols)
            case .silkWave:
                drawSilkWave(ctx: &ctx, size: size, colors: paletteCols)
            case .radialHalo:
                drawRadialHalo(ctx: &ctx, size: size, colors: paletteCols)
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

    private func bandColor(t: Double, colors: [Color]) -> Color {
        let u = min(1.0, max(0.0, t))
        if u < 0.35 { return Color.lerp(colors[0], colors[1], t: u / 0.35) }
        if u < 0.72 { return Color.lerp(colors[1], colors[2], t: (u - 0.35) / 0.37) }
        return Color.lerp(colors[2], colors[3], t: (u - 0.72) / 0.28)
    }

    private func drawGlassBars(ctx: inout GraphicsContext, size: CGSize, colors: [Color]) {
        let bands = engine.spectrumBands
        let n = max(1, bands.count)
        let baselineY = size.height * 0.74
        let maxBarH = size.height * 0.66
        let step = size.width / CGFloat(n)
        let barW = max(2.0, step * 0.64)

        // Hairline horizon
        var hLine = Path()
        hLine.move(to: CGPoint(x: 0, y: baselineY))
        hLine.addLine(to: CGPoint(x: size.width, y: baselineY))
        ctx.stroke(hLine, with: .color(.white.opacity(0.10)), lineWidth: 0.8)

        for i in 0..<n {
            let v = CGFloat(min(1.0, max(0.03, Double(bands[i]) * 1.45)))
            let bh = max(2.5, v * maxBarH)
            let bx = CGFloat(i) * step + (step - barW) * 0.5
            let col = bandColor(t: Double(i) / Double(max(1, n - 1)), colors: colors)

            // Main frosted glass bar
            let rect = CGRect(x: bx, y: baselineY - bh, width: barW, height: bh)
            ctx.fill(
                Path(roundedRect: rect, cornerRadius: barW * 0.45),
                with: .linearGradient(
                    Gradient(colors: [col.opacity(0.58), col.opacity(0.16)]),
                    startPoint: CGPoint(x: rect.midX, y: rect.minY),
                    endPoint: CGPoint(x: rect.midX, y: rect.maxY)
                )
            )
            // Specular cap
            let capRect = CGRect(x: bx, y: baselineY - bh - 2.5, width: barW, height: 1.8)
            ctx.fill(Path(roundedRect: capRect, cornerRadius: 1), with: .color(Color.white.opacity(0.55)))

            // Soft mirror reflection
            let refH = bh * 0.30
            let refRect = CGRect(x: bx, y: baselineY + 1.5, width: barW, height: refH)
            ctx.fill(
                Path(roundedRect: refRect, cornerRadius: barW * 0.35),
                with: .linearGradient(
                    Gradient(colors: [col.opacity(0.20), .clear]),
                    startPoint: CGPoint(x: refRect.midX, y: refRect.minY),
                    endPoint: CGPoint(x: refRect.midX, y: refRect.maxY)
                )
            )
        }

        // Subtle Silk Waveform Ribbon overlay
        let wave = engine.waveformSamples
        if wave.count > 4 {
            var wp = Path()
            let dx = size.width / CGFloat(wave.count - 1)
            for i in 0..<wave.count {
                let x = CGFloat(i) * dx
                let y = baselineY - CGFloat(wave[i]) * (size.height * 0.24)
                if i == 0 { wp.move(to: CGPoint(x: x, y: y)) } else { wp.addLine(to: CGPoint(x: x, y: y)) }
            }
            ctx.stroke(wp, with: .color(LuminaColors.accentChampagne.opacity(0.32)), lineWidth: 1.2)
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
                Gradient(colors: [colors[0].opacity(0.75), colors[1].opacity(0.85), colors[2].opacity(0.85), colors[3].opacity(0.75)]),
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
        let bands = engine.spectrumBands
        let n = max(1, bands.count)
        let cx = size.width * 0.5
        let cy = size.height * 0.52
        let baseR = min(size.width, size.height) * 0.28
        let maxExt = min(size.width, size.height) * 0.20

        let bassEnergy = CGFloat(bands.prefix(6).reduce(0, +) / 6.0)
        let ringR = baseR * (1.0 + bassEnergy * 0.16)

        ctx.stroke(
            Path(ellipseIn: CGRect(x: cx - ringR, y: cy - ringR, width: ringR * 2, height: ringR * 2)),
            with: .color(colors[2].opacity(0.28 + Double(bassEnergy) * 0.35)),
            lineWidth: 1.4
        )

        for i in 0..<n {
            let ang = (Double(i) / Double(n)) * Double.pi * 2.0 - Double.pi * 0.5
            let v = CGFloat(min(1.0, max(0.05, Double(bands[i]) * 1.4)))
            let r0 = ringR + 2
            let r1 = r0 + v * maxExt
            let p0 = CGPoint(x: cx + CGFloat(cos(ang)) * r0, y: cy + CGFloat(sin(ang)) * r0)
            let p1 = CGPoint(x: cx + CGFloat(cos(ang)) * r1, y: cy + CGFloat(sin(ang)) * r1)
            let col = bandColor(t: Double(i) / Double(n), colors: colors)
            var seg = Path()
            seg.move(to: p0)
            seg.addLine(to: p1)
            ctx.stroke(seg, with: .color(col.opacity(0.75)), lineWidth: 2.6)
        }
    }
}
