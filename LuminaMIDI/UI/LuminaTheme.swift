import SwiftUI
import UIKit

enum LuminaColors {
    static let bgDeep = Color(hex: 0x0A0C11)
    static let bgMid = Color(hex: 0x10131B)
    static let bgAmbient = Color(hex: 0x151923)

    static let glassSheet = Color(hex: 0x12161F, alpha: 0.94)
    static let glassCard = Color(hex: 0x1A1F2B, alpha: 0.62)

    static let accentPrimary = Color(hex: 0x93ADC2)   // Glacier Mist
    static let accentChampagne = Color(hex: 0xCBB897) // Warm Champagne Gold
    static let accentLavender = Color(hex: 0xA398B8)  // Dusty Wisteria
    static let accentSage = Color(hex: 0x83A896)      // Muted Sage
    static let accentRose = Color(hex: 0xBE8288)      // Dusty Terracotta Rose

    static let textPrimary = Color(hex: 0xEBECEF)
    static let textSecondary = Color(hex: 0x969DA9)
    static let textMuted = Color(hex: 0x5F6673)
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: alpha
        )
    }

    func rgbaComponents() -> (r: Double, g: Double, b: Double, a: Double) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        return (Double(r), Double(g), Double(b), Double(a))
    }

    static func lerp(_ a: Color, _ b: Color, t: Double) -> Color {
        let u = min(1.0, max(0.0, t))
        let ca = a.rgbaComponents()
        let cb = b.rgbaComponents()
        return Color(
            .sRGB,
            red: ca.r + (cb.r - ca.r) * u,
            green: ca.g + (cb.g - ca.g) * u,
            blue: ca.b + (cb.b - ca.b) * u,
            opacity: ca.a + (cb.a - ca.a) * u
        )
    }
}

struct FrostedGlassModifier: ViewModifier {
    var cornerRadius: CGFloat = 20
    var topAlpha: Double = 0.36
    var bottomAlpha: Double = 0.52
    var accent: Color? = nil

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(
                        LinearGradient(
                            colors: [
                                Color(hex: 0x2B3345, alpha: topAlpha * 0.72),
                                Color(hex: 0x141822, alpha: bottomAlpha * 0.76)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    // Subtle liquid glass top specular reflection
                    shape.fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.14), Color.white.opacity(0.02), .clear],
                            startPoint: .top,
                            endPoint: .center
                        )
                    )
                }
            )
            .overlay(
                shape.stroke(
                    LinearGradient(
                        colors: accent != nil
                            ? [accent!.opacity(0.70), accent!.opacity(0.22)]
                            : [Color.white.opacity(0.32), Color.white.opacity(0.10), Color.white.opacity(0.05)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.95
                )
            )
            .shadow(color: .black.opacity(0.28), radius: 14, x: 0, y: 6)
            .clipShape(shape)
    }
}

struct GlassChipModifier: ViewModifier {
    var cornerRadius: CGFloat = 12
    var active: Bool = false
    var accent: Color = LuminaColors.accentPrimary

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(
                shape.fill(
                    LinearGradient(
                        colors: active
                            ? [accent.opacity(0.28), accent.opacity(0.14)]
                            : [Color.white.opacity(0.15), Color.white.opacity(0.06)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            )
            .overlay(
                shape.stroke(
                    LinearGradient(
                        colors: active
                            ? [accent.opacity(0.68), accent.opacity(0.26)]
                            : [Color.white.opacity(0.20), Color.white.opacity(0.06)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.8
                )
            )
            .clipShape(shape)
    }
}

extension View {
    func frostedGlass(cornerRadius: CGFloat = 20, topAlpha: Double = 0.58, bottomAlpha: Double = 0.74, accent: Color? = nil) -> some View {
        modifier(FrostedGlassModifier(cornerRadius: cornerRadius, topAlpha: topAlpha, bottomAlpha: bottomAlpha, accent: accent))
    }

    func glassChip(cornerRadius: CGFloat = 12, active: Bool = false, accent: Color = LuminaColors.accentPrimary) -> some View {
        modifier(GlassChipModifier(cornerRadius: cornerRadius, active: active, accent: accent))
    }
}

struct GlassSlider: View {
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...1
    var accentColor: Color = LuminaColors.accentChampagne
    var enabled: Bool = true
    var abStartFrac: Double? = nil
    var abEndFrac: Double? = nil
    var abEnabled: Bool = false

    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let h = geo.size.height
            let thumbR: CGFloat = 5.8
            let usableW = max(1, w - thumbR * 2)
            let span = max(1e-6, range.upperBound - range.lowerBound)
            let frac = min(1, max(0, (value - range.lowerBound) / span))
            let thumbX = thumbR + usableW * CGFloat(frac)

            Canvas { ctx, size in
                let cy = size.height * 0.5
                let railRect = CGRect(x: thumbR, y: cy - 1.5, width: usableW, height: 3)
                ctx.fill(Path(roundedRect: railRect, cornerRadius: 1.5), with: .color(.white.opacity(0.16)))

                let fillW = max(0, thumbX - thumbR)
                if fillW > 0.5 {
                    let fillRect = CGRect(x: thumbR, y: cy - 1.5, width: fillW, height: 3)
                    ctx.fill(
                        Path(roundedRect: fillRect, cornerRadius: 1.5),
                        with: .linearGradient(
                            Gradient(colors: [accentColor.opacity(0.52), accentColor.opacity(0.95)]),
                            startPoint: CGPoint(x: thumbR, y: cy),
                            endPoint: CGPoint(x: thumbX, y: cy)
                        )
                    )
                }

                if let aF = abStartFrac {
                    let ax = thumbR + usableW * CGFloat(min(1, max(0, aF)))
                    if let bF = abEndFrac, bF > aF {
                        let bx = thumbR + usableW * CGFloat(min(1, max(0, bF)))
                        var abPath = Path()
                        abPath.move(to: CGPoint(x: ax, y: cy))
                        abPath.addLine(to: CGPoint(x: bx, y: cy))
                        ctx.stroke(abPath, with: .color(abEnabled ? LuminaColors.accentSage.opacity(0.82) : .white.opacity(0.32)), lineWidth: 5)
                        var bTick = Path()
                        bTick.move(to: CGPoint(x: bx, y: cy - 6))
                        bTick.addLine(to: CGPoint(x: bx, y: cy + 6))
                        ctx.stroke(bTick, with: .color(LuminaColors.accentChampagne), lineWidth: 2)
                    }
                    var aTick = Path()
                    aTick.move(to: CGPoint(x: ax, y: cy - 6))
                    aTick.addLine(to: CGPoint(x: ax, y: cy + 6))
                    ctx.stroke(aTick, with: .color(LuminaColors.accentPrimary), lineWidth: 2)
                }

                if enabled {
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: thumbX - thumbR * 1.85, y: cy - thumbR * 1.85, width: thumbR * 3.7, height: thumbR * 3.7)),
                        with: .color(accentColor.opacity(0.24))
                    )
                }
                ctx.fill(
                    Path(ellipseIn: CGRect(x: thumbX - thumbR, y: cy - thumbR, width: thumbR * 2, height: thumbR * 2)),
                    with: .color(enabled ? Color(hex: 0xF2F3F5) : Color(hex: 0x6B7280))
                )
                ctx.fill(
                    Path(ellipseIn: CGRect(x: thumbX - thumbR * 0.44, y: cy - thumbR * 0.44, width: thumbR * 0.88, height: thumbR * 0.88)),
                    with: .color(accentColor.opacity(enabled ? 0.88 : 0.3))
                )
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        guard enabled else { return }
                        let f = Double(min(1, max(0, (g.location.x - thumbR) / usableW)))
                        value = range.lowerBound + f * span
                    }
            )
            .frame(height: h)
        }
        .frame(height: 26)
    }
}

func formatMidiTime(_ sec: Double) -> String {
    let t = max(0, Int(sec))
    return String(format: "%d:%02d", t / 60, t % 60)
}
