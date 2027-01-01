import SwiftUI
import UIKit

// Instant touch-down overlay for Guitar & Bass fretboards:
// Fires immediately on the lightest finger contact (0ms wait) WITHOUT blocking ScrollView vertical scrolling!
private struct InstantFretTouchOverlay: UIViewRepresentable {
    var onTouchDown: (CGPoint, CGSize) -> Void

    func makeUIView(context: Context) -> InstantFretTouchUIView {
        let v = InstantFretTouchUIView()
        v.backgroundColor = .clear
        v.onTouchDown = onTouchDown
        return v
    }

    func updateUIView(_ uiView: InstantFretTouchUIView, context: Context) {
        uiView.onTouchDown = onTouchDown
    }
}

private final class InstantFretTouchUIView: UIView, UIGestureRecognizerDelegate {
    var onTouchDown: ((CGPoint, CGSize) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        let gr = InstantDownRecognizer(target: self, action: #selector(handleDown(_:)))
        gr.cancelsTouchesInView = false
        gr.delaysTouchesBegan = false
        gr.delegate = self
        addGestureRecognizer(gr)
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func handleDown(_ gr: InstantDownRecognizer) {
        if gr.state == .began {
            onTouchDown?(gr.location(in: self), bounds.size)
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        true
    }
}

private final class InstantDownRecognizer: UIGestureRecognizer {
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        state = .began
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        state = .ended
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        state = .ended
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        state = .cancelled
    }
}


struct StagePanelContainer: View {
    @EnvironmentObject var engine: IOSAudioEngine

    var body: some View {
        let tabs: [StagePanelTab] = [.staff, .guitar, .bass, .drums]
        let panelH: CGFloat = (engine.stagePanelTab == .staff) ? 256 : 238

        VStack(spacing: 4) {
            HStack(spacing: 6) {
                ForEach(tabs) { tab in
                    let sel = (engine.stagePanelTab == tab)
                    Button(action: { engine.stagePanelTab = tab }) {
                        Text(tab.rawValue)
                            .font(.system(size: 11.5, weight: sel ? .semibold : .regular))
                            .foregroundColor(sel ? LuminaColors.accentChampagne : LuminaColors.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .glassChip(cornerRadius: 10, active: sel, accent: LuminaColors.accentChampagne)
                    }
                    .buttonStyle(.plain)
                }
                Button(action: { withAnimation(.easeInOut(duration: 0.2)) { engine.stagePanelTab = .none } }) {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(LuminaColors.textSecondary)
                        .frame(width: 30, height: 28)
                        .glassChip(cornerRadius: 10, active: false)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)

            Group {
                switch engine.stagePanelTab {
                case .staff:
                    StaffNotationStageView()
                case .guitar:
                    VirtualFretboardStageView(isBass: false)
                case .bass:
                    VirtualFretboardStageView(isBass: true)
                case .drums:
                    VirtualDrums3DStageView()
                case .none:
                    EmptyView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
        }
        .frame(height: panelH)
        .frostedGlass(cornerRadius: 18, topAlpha: 0.14, bottomAlpha: 0.24)
    }
}

// MARK: - 1. Grand Staff Notation View (Key Signature Glyphs + Barlines + Rhythm Types!)
struct StaffNotationStageView: View {
    @EnvironmentObject var engine: IOSAudioEngine
    @State private var selectedTrackId: Int? = nil // nil = 总谱 (Full Score)

    private var melodicTracks: [MidiTrackInfo] {
        engine.tracks.filter { !$0.isPercussion }
    }

    var body: some View {
        let keyName = engine.song?.keySignature.displayName ?? "C 大调"
        let tsNum = engine.song?.timeSigNum ?? 4
        let tsDen = engine.song?.timeSigDen ?? 4

        VStack(spacing: 4) {
            HStack(spacing: 6) {
                Text("\(keyName) · \(tsNum)/\(tsDen)")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(LuminaColors.accentChampagne)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        Button(action: { selectedTrackId = nil }) {
                            Text("总谱")
                                .font(.system(size: 10, weight: selectedTrackId == nil ? .semibold : .regular))
                                .foregroundColor(selectedTrackId == nil ? LuminaColors.accentChampagne : LuminaColors.textSecondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .glassChip(cornerRadius: 7, active: selectedTrackId == nil, accent: LuminaColors.accentChampagne)
                        }
                        .buttonStyle(.plain)

                        ForEach(melodicTracks) { tr in
                            let sel = (selectedTrackId == tr.id)
                            Button(action: { selectedTrackId = tr.id }) {
                                HStack(spacing: 4) {
                                    Circle().fill(tr.color).frame(width: 6, height: 6)
                                    Text(tr.name)
                                        .font(.system(size: 10, weight: sel ? .semibold : .regular))
                                        .foregroundColor(sel ? tr.color : LuminaColors.textSecondary)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .glassChip(cornerRadius: 7, active: sel, accent: tr.color)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, 6)

            Canvas { ctx, size in
                drawStaff(ctx: &ctx, size: size)
            }
        }
    }

    private func drawStaff(ctx: inout GraphicsContext, size: CGSize) {
        guard size.width > 40 && size.height > 60 else { return }
        let now = engine.positionSec
        let lineGap = min(9.5, size.height / 18.5)
        let trebleCenterY = size.height * 0.30
        let bassCenterY = size.height * 0.73
        let lineCol = Color.white.opacity(0.24)

        for i in -2...2 {
            let yT = trebleCenterY + CGFloat(i) * lineGap
            let yB = bassCenterY + CGFloat(i) * lineGap
            var p1 = Path(); p1.move(to: CGPoint(x: 10, y: yT)); p1.addLine(to: CGPoint(x: size.width - 10, y: yT))
            var p2 = Path(); p2.move(to: CGPoint(x: 10, y: yB)); p2.addLine(to: CGPoint(x: size.width - 10, y: yB))
            ctx.stroke(p1, with: .color(lineCol), lineWidth: 0.9)
            ctx.stroke(p2, with: .color(lineCol), lineWidth: 0.9)
        }

        // Clef glyphs
        ctx.draw(Text("𝄞").font(.system(size: lineGap * 5.2)).foregroundColor(LuminaColors.accentChampagne.opacity(0.88)), at: CGPoint(x: 22, y: trebleCenterY + 2))
        ctx.draw(Text("𝄢").font(.system(size: lineGap * 3.8)).foregroundColor(LuminaColors.accentPrimary.opacity(0.88)), at: CGPoint(x: 22, y: bassCenterY + 1))

        // Key Signature Sharps / Flats (drawn right after clefs)
        let fifths = engine.song?.keySignature.fifths ?? 0
        let sharpStepsTreble = [4, 1, 5, 2, -1, 3, 0]   // F5 C5 G5 D5 A4 E5 B4 relative to B4
        let sharpStepsBass   = [2, -1, 3, 0, -3, 1, -2] // F3 C3 G3 D3 A2 E3 B2 relative to D3
        let flatStepsTreble  = [0, 3, -1, 2, -2, 1, -3] // B4 E5 A4 D5 G4 C5 F4
        let flatStepsBass    = [-2, 1, -3, 0, -4, -1, -5]

        let accCount = min(7, abs(fifths))
        let accGlyph = fifths > 0 ? "♯" : "♭"
        let keySigEndX: CGFloat = 36.0 + CGFloat(accCount) * 7.5
        for k in 0..<accCount {
            let ax = 36.0 + CGFloat(k) * 7.5
            let stT = fifths > 0 ? sharpStepsTreble[k] : flatStepsTreble[k]
            let stB = fifths > 0 ? sharpStepsBass[k] : flatStepsBass[k]
            let yT = trebleCenterY - CGFloat(stT) * (lineGap * 0.5)
            let yB = bassCenterY - CGFloat(stB) * (lineGap * 0.5)
            ctx.draw(Text(accGlyph).font(.system(size: 11, weight: .bold)).foregroundColor(LuminaColors.accentChampagne.opacity(0.85)), at: CGPoint(x: ax, y: yT))
            ctx.draw(Text(accGlyph).font(.system(size: 11, weight: .bold)).foregroundColor(LuminaColors.accentPrimary.opacity(0.85)), at: CGPoint(x: ax, y: yB))
        }

        // Playhead line
        let playX: CGFloat = max(keySigEndX + 18.0, size.width * 0.22)
        var ph = Path()
        ph.move(to: CGPoint(x: playX, y: 6))
        ph.addLine(to: CGPoint(x: playX, y: size.height - 6))
        ctx.stroke(ph, with: .color(LuminaColors.accentChampagne.opacity(0.75)), lineWidth: 1.6)

        guard let song = engine.song else { return }
        let windowSec: Double = 5.5
        let usableW: CGFloat = max(1.0, size.width - playX - 16.0)
        let pxPerSec: CGFloat = usableW / CGFloat(windowSec)

        // Draw Measure Barlines & Measure Numbers
        let bpm = max(30.0, engine.currentBpm)
        let secPerBeat = 60.0 / bpm
        let beatsPerBar = Double(max(1, song.timeSigNum)) * (4.0 / Double(max(1, song.timeSigDen)))
        let secPerBar = max(0.5, secPerBeat * beatsPerBar)
        let firstBar = max(0, Int(floor((now - 0.5) / secPerBar)))
        let lastBar = Int(ceil((now + windowSec) / secPerBar))
        for b in firstBar...lastBar {
            let bt = Double(b) * secPerBar
            let bx = playX + CGFloat(bt - now) * pxPerSec
            if bx >= keySigEndX + 6 && bx <= size.width - 8 {
                var barP = Path()
                barP.move(to: CGPoint(x: bx, y: trebleCenterY - 2 * lineGap))
                barP.addLine(to: CGPoint(x: bx, y: bassCenterY + 2 * lineGap))
                ctx.stroke(barP, with: .color(.white.opacity(0.14)), lineWidth: 0.9)
                ctx.draw(Text("\(b + 1)").font(.system(size: 8.5, weight: .medium)).foregroundColor(LuminaColors.textMuted), at: CGPoint(x: bx + 6, y: trebleCenterY - 2 * lineGap - 7))
            }
        }

        // Draw Rhythm-Aware Notes
        let sharpMap = [0, 0, 1, 1, 2, 3, 3, 4, 4, 5, 5, 6]
        let isAcc = [false, true, false, true, false, false, true, false, true, false, true, false]

        for n in song.notes {
            if n.startSec > now + windowSec { break }
            if n.endSec < now - 0.6 || n.isPercussion { continue }
            if let selId = selectedTrackId {
                if n.trackIndex != selId { continue }
            } else if engine.tracks.indices.contains(n.trackIndex), !engine.tracks[n.trackIndex].visible {
                continue
            }

            let nx = playX + CGFloat(n.startSec - now) * pxPerSec
            if nx < keySigEndX + 6 || nx > size.width - 8 { continue }
            let oct = (n.pitch / 12) - 1
            let pc = ((n.pitch % 12) + 12) % 12
            let diatonic = oct * 7 + sharpMap[pc]

            let isTreble = n.pitch >= 60
            let refStep = isTreble ? 34 : 22
            let refY = isTreble ? trebleCenterY : bassCenterY
            let ny = refY - CGFloat(diatonic - refStep) * (lineGap * 0.5)
            let cy = max(8, min(size.height - 8, ny))

            let isPlaying = (n.startSec <= now && n.endSec >= now)
            let col = engine.tracks.indices.contains(n.trackIndex) ? engine.tracks[n.trackIndex].color : LuminaColors.accentPrimary
            let drawCol = isPlaying ? Color.white : col

            // Ledger lines (Middle C or beyond staff)
            if n.pitch == 60 {
                var led = Path(); led.move(to: CGPoint(x: nx - 8, y: cy)); led.addLine(to: CGPoint(x: nx + 8, y: cy))
                ctx.stroke(led, with: .color(.white.opacity(0.45)), lineWidth: 1)
            }

            // Classify Rhythm by beat duration
            let durBeats = max(0.1, (n.endSec - n.startSec) / secPerBeat)
            let isWhole = durBeats >= 3.2
            let isHalf = !isWhole && durBeats >= 1.6
            let isDotted = (durBeats >= 2.6 && durBeats < 3.2) || (durBeats >= 1.35 && durBeats < 1.6) || (durBeats >= 0.68 && durBeats < 0.85)
            let flagCount = durBeats < 0.36 ? 2 : (durBeats < 0.72 ? 1 : 0)

            let rx: CGFloat = isPlaying ? 5.5 : 4.7
            let ry: CGFloat = isPlaying ? 4.0 : 3.4
            let headRect = CGRect(x: nx - rx, y: cy - ry, width: rx * 2, height: ry * 2)

            if isWhole || isHalf {
                ctx.stroke(Path(ellipseIn: headRect), with: .color(drawCol), lineWidth: 1.7)
            } else {
                ctx.fill(Path(ellipseIn: headRect), with: .color(drawCol))
            }

            if isDotted {
                ctx.fill(Path(ellipseIn: CGRect(x: nx + rx + 2.5, y: cy - 1.5, width: 3.0, height: 3.0)), with: .color(drawCol))
            }

            // Stem & Flags (for all notes shorter than whole note)
            if !isWhole {
                let stemUp = diatonic < refStep
                let stemLen = lineGap * 2.9
                let sx = stemUp ? (nx + rx - 0.6) : (nx - rx + 0.6)
                let syEnd = cy + (stemUp ? -stemLen : stemLen)
                var stem = Path()
                stem.move(to: CGPoint(x: sx, y: cy))
                stem.addLine(to: CGPoint(x: sx, y: syEnd))
                ctx.stroke(stem, with: .color(drawCol.opacity(0.90)), lineWidth: 1.2)

                for f in 0..<flagCount {
                    let fOff = CGFloat(f) * 4.5 * (stemUp ? 1.0 : -1.0)
                    var flag = Path()
                    flag.move(to: CGPoint(x: sx, y: syEnd + fOff))
                    flag.addQuadCurve(
                        to: CGPoint(x: sx + 7.5, y: syEnd + fOff + (stemUp ? 8.0 : -8.0)),
                        control: CGPoint(x: sx + 6.5, y: syEnd + fOff + (stemUp ? 2.0 : -2.0))
                    )
                    ctx.stroke(flag, with: .color(drawCol.opacity(0.90)), lineWidth: 1.3)
                }
            }

            if isAcc[pc] && fifths == 0 {
                ctx.draw(Text("♯").font(.system(size: 10, weight: .bold)).foregroundColor(col), at: CGPoint(x: nx - 9, y: cy))
            }
        }
    }
}

// MARK: - 2. Per-Track Filtered Virtual Guitar (6-String) & Virtual Bass (4-String) Fretboards
struct VirtualFretboardStageView: View {
    @EnvironmentObject var engine: IOSAudioEngine
    let isBass: Bool

    private func matchingTracks() -> [MidiTrackInfo] {
        engine.tracks.filter { tr in
            if tr.isPercussion || !tr.visible { return false }
            let lowName = (tr.name + " " + tr.instrumentName).lowercased()
            // Strictly exclude Contrabass / Double Bass / Cello / Bowed Strings from Bass & Guitar!
            let isBowedString = (tr.program >= 40 && tr.program <= 51) ||
                lowName.contains("contrabass") || lowName.contains("double bass") ||
                lowName.contains("倍大提琴") || lowName.contains("低音提琴") ||
                lowName.contains("cello") || lowName.contains("大提琴") ||
                lowName.contains("violin") || lowName.contains("viola")
            if isBowedString { return false }

            if isBass {
                let isBassProg = (tr.program >= 32 && tr.program <= 39)
                let isBassName = lowName.contains("bass") || lowName.contains("贝斯")
                return isBassProg || isBassName
            } else {
                let isGtrProg = (tr.program >= 24 && tr.program <= 31)
                let isGtrName = lowName.contains("guitar") || lowName.contains("吉他") || lowName.contains("gtr")
                return isGtrProg || isGtrName
            }
        }
    }

    var body: some View {
        let matched = matchingTracks()
        if matched.isEmpty {
            SingleTrackFretboardCard(
                track: nil,
                isBass: isBass,
                title: isBass ? "虚拟 4 弦电贝斯（当前曲目无贝斯轨 · 可点击试弹）" : "虚拟 6 弦电吉他（当前曲目无吉他轨 · 可点击试弹）",
                accentColor: LuminaColors.accentChampagne
            )
        } else if matched.count == 1, let only = matched.first {
            SingleTrackFretboardCard(
                track: only,
                isBass: isBass,
                title: "\(only.name) · \(only.instrumentName)",
                accentColor: only.color
            )
        } else {
            ScrollView(.vertical, showsIndicators: true) {
                VStack(spacing: 10) {
                    ForEach(matched) { tr in
                        SingleTrackFretboardCard(
                            track: tr,
                            isBass: isBass,
                            title: "\(tr.name) · \(tr.instrumentName)",
                            accentColor: tr.color
                        )
                        .frame(height: 112)
                    }
                }
                .padding(.bottom, 6)
            }
        }
    }
}

struct SingleTrackFretboardCard: View {
    @EnvironmentObject var engine: IOSAudioEngine
    let track: MidiTrackInfo?
    let isBass: Bool
    let title: String
    let accentColor: Color
    @State private var manualHit: (string: Int, fret: Int, time: Date)? = nil

    private let frets = 16
    private var openPitches: [Int] {
        isBass ? [43, 38, 33, 28] : [64, 59, 55, 50, 45, 40]
    }
    private var stringLabels: [String] {
        isBass ? ["G", "D", "A", "E"] : ["e", "B", "G", "D", "A", "E"]
    }

    private func computeTrackNotes() -> [MidiNote] {
        guard let song = engine.song, let tr = track else { return [] }
        let now = engine.positionSec
        var result: [MidiNote] = []
        for n in song.notes {
            if n.startSec > now { break }
            if n.endSec < now || n.isPercussion { continue }
            if n.trackIndex != tr.id { continue }
            result.append(n)
        }
        return result
    }

    var body: some View {
        let activeNotes = computeTrackNotes()
        let badge = activeNotes.prefix(4).map { GmInstruments.noteName($0.pitch) }.joined(separator: " · ")

        VStack(spacing: 3) {
            HStack(spacing: 6) {
                Circle().fill(accentColor).frame(width: 7, height: 7)
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(accentColor)
                    .lineLimit(1)
                Spacer()
                Text(badge.isEmpty ? "Standard" : badge)
                    .font(.system(size: 10))
                    .foregroundColor(LuminaColors.textSecondary)
            }
            .padding(.horizontal, 6)

            GeometryReader { geo in
                ZStack {
                    Canvas { ctx, size in
                        drawFretboard(ctx: &ctx, size: size, activeNotes: activeNotes)
                    }
                    InstantFretTouchOverlay { loc, sz in
                        handleFretTap(location: loc, size: sz)
                    }
                }
            }
        }
    }

    private func handleFretTap(location: CGPoint, size: CGSize) {
        let strings = openPitches.count
        let nutX: CGFloat = 28
        let boardW = max(1, size.width - nutX - 10)
        let topY: CGFloat = 12
        let boardH = max(1, size.height - topY - 10)
        let strGap = boardH / CGFloat(max(1, strings - 1))
        let sIdx = max(0, min(strings - 1, Int(round((location.y - topY) / max(1, strGap)))))
        let fIdx = location.x < nutX ? 0 : max(1, min(frets, Int(ceil((location.x - nutX) / (boardW / CGFloat(frets))))))
        manualHit = (sIdx, fIdx, Date())
        engine.manualPluckNote(pitch: openPitches[sIdx] + fIdx, isBass: isBass)
    }

    private func drawFretboard(ctx: inout GraphicsContext, size: CGSize, activeNotes: [MidiNote]) {
        guard size.width > 40 && size.height > 34 else { return }
        let strings = openPitches.count
        let nutX: CGFloat = 28
        let boardW = size.width - nutX - 10
        let topY: CGFloat = 12
        let boardH = size.height - topY - 10
        let fretW = boardW / CGFloat(frets)
        let strGap = boardH / CGFloat(max(1, strings - 1))

        let boardRect = CGRect(x: nutX, y: topY - 5, width: boardW, height: boardH + 10)
        ctx.fill(
            Path(roundedRect: boardRect, cornerRadius: 8),
            with: .linearGradient(
                Gradient(colors: [Color(hex: 0x1D1917, alpha: 0.36), Color(hex: 0x12141C, alpha: 0.44)]),
                startPoint: CGPoint(x: nutX, y: topY),
                endPoint: CGPoint(x: nutX, y: topY + boardH)
            )
        )
        ctx.fill(Path(CGRect(x: nutX - 3, y: topY - 5, width: 4.5, height: boardH + 10)), with: .color(Color(hex: 0xE6DFD0)))

        let inlays: Set<Int> = [3, 5, 7, 9, 15]
        for f in 1...frets {
            let fx = nutX + CGFloat(f) * fretW
            var fp = Path(); fp.move(to: CGPoint(x: fx, y: topY - 4)); fp.addLine(to: CGPoint(x: fx, y: topY + boardH + 4))
            ctx.stroke(fp, with: .color(.white.opacity(0.22)), lineWidth: 1.3)
            let midX = fx - fretW * 0.5
            if inlays.contains(f) {
                ctx.fill(Path(ellipseIn: CGRect(x: midX - 3, y: topY + boardH * 0.5 - 3, width: 6, height: 6)), with: .color(.white.opacity(0.22)))
            } else if f == 12 {
                ctx.fill(Path(ellipseIn: CGRect(x: midX - 3, y: topY + boardH * 0.28 - 3, width: 6, height: 6)), with: .color(.white.opacity(0.25)))
                ctx.fill(Path(ellipseIn: CGRect(x: midX - 3, y: topY + boardH * 0.72 - 3, width: 6, height: 6)), with: .color(.white.opacity(0.25)))
            }
        }

        // Physical Human Hand Voicing Solver (distinct strings, ergonomic 4-fret span)
        var activeHits: [(s: Int, f: Int, col: Color)] = []
        var usedStrings = Set<Int>()
        let sortedNotes = activeNotes.sorted { $0.pitch < $1.pitch }
        // Estimate ergonomic hand anchor fret from active notes
        var anchorFret = 5
        if let firstN = sortedNotes.first {
            let midStr = openPitches[strings / 2]
            anchorFret = max(1, min(12, firstN.pitch - midStr + 2))
        }
        for n in sortedNotes {
            var bestS = -1
            var bestF = 0
            var bestCost = 9999.0
            for s in 0..<strings where !usedStrings.contains(s) {
                let f = n.pitch - openPitches[s]
                if f >= 0 && f <= frets {
                    // Prefer frets within human 4-fret span [anchor-1 .. anchor+3] or open string (f==0)
                    let spanPenalty = (f == 0) ? 1.5 : abs(Double(f - anchorFret))
                    let stretchPenalty = (f > 0 && abs(f - anchorFret) > 3) ? 12.0 : 0.0
                    let cost = spanPenalty + stretchPenalty + Double(f) * 0.12
                    if cost < bestCost {
                        bestCost = cost; bestS = s; bestF = f
                    }
                }
            }
            if bestS >= 0 {
                usedStrings.insert(bestS)
                activeHits.append((bestS, bestF, accentColor))
                if bestF > 0 { anchorFret = bestF }
            }
        }
        if let mh = manualHit, Date().timeIntervalSince(mh.time) < 0.45 {
            activeHits.append((mh.string, mh.fret, LuminaColors.accentChampagne))
        }

        let vibratingStrings = Set(activeHits.map { $0.s })
        for s in 0..<strings {
            let y = topY + CGFloat(s) * strGap
            let vib = vibratingStrings.contains(s)
            let thickness = CGFloat(isBass ? (1.7 + Double(s) * 0.6) : (0.85 + Double(s) * 0.32))
            var sp = Path(); sp.move(to: CGPoint(x: nutX, y: y)); sp.addLine(to: CGPoint(x: nutX + boardW, y: y))
            ctx.stroke(sp, with: .color(vib ? LuminaColors.accentChampagne.opacity(0.95) : Color(hex: 0xC8CDD6, alpha: 0.48)), lineWidth: vib ? thickness + 1.0 : thickness)
            ctx.draw(Text(stringLabels[s]).font(.system(size: 9.5, weight: .bold)).foregroundColor(LuminaColors.textSecondary), at: CGPoint(x: 12, y: y))
        }

        for h in activeHits {
            let cy = topY + CGFloat(h.s) * strGap
            let cx = (h.f == 0) ? (nutX - 1) : (nutX + (CGFloat(h.f) - 0.5) * fretW)
            ctx.fill(Path(ellipseIn: CGRect(x: cx - 11, y: cy - 11, width: 22, height: 22)), with: .color(h.col.opacity(0.32)))
            ctx.fill(Path(ellipseIn: CGRect(x: cx - 7, y: cy - 7, width: 14, height: 14)), with: .color(h.col))
            ctx.stroke(Path(ellipseIn: CGRect(x: cx - 7, y: cy - 7, width: 14, height: 14)), with: .color(.white.opacity(0.85)), lineWidth: 1.1)
            ctx.draw(Text("\(h.f)").font(.system(size: 8.5, weight: .bold)).foregroundColor(Color(hex: 0x10131B)), at: CGPoint(x: cx, y: cy))
        }
    }
}

// MARK: - 3. 1:1 3D Sculptural Virtual Drum Kit
struct VirtualDrums3DStageView: View {
    @EnvironmentObject var engine: IOSAudioEngine
    @State private var manualHitTimes: [Double] = Array(repeating: -10.0, count: 11)

    private let pieceNames = ["KICK", "SNARE", "HI-HAT", "TOM H", "TOM M", "FLOOR", "CRASH L", "CRASH R", "RIDE", "SPLASH", "PERC"]
    private let pieceMidiNotes = [36, 38, 42, 48, 45, 43, 49, 57, 51, 55, 56]
    private let kitCentersX: [CGFloat] = [0.50, 0.33, 0.14, 0.40, 0.60, 0.70, 0.21, 0.79, 0.87, 0.34, 0.15]
    private let kitCentersY: [CGFloat] = [0.58, 0.68, 0.52, 0.38, 0.38, 0.67, 0.23, 0.23, 0.52, 0.17, 0.78]

    private func mapDrumPitchToPiece(_ pitch: Int) -> Int {
        switch pitch {
        case 33, 34, 35, 36: return 0
        case 37, 38, 39, 40, 91, 93: return 1
        case 22, 26, 42, 44, 46, 92: return 2
        case 48, 50: return 3
        case 45, 47: return 4
        case 41, 43: return 5
        case 49, 94, 96: return 6
        case 57, 98: return 7
        case 51, 53, 59: return 8
        case 52, 55: return 9
        default: return 10
        }
    }

    var body: some View {
        TimelineView(.animation) { timeline in
            let wallNow = timeline.date.timeIntervalSinceReferenceDate
            let state = computeDrumState(wallNow: wallNow)

            VStack(spacing: 2) {
                HStack {
                    Text("3D 虚拟架子鼓")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(LuminaColors.accentChampagne)
                    Spacer()
                    Text(state.liveBadge)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(LuminaColors.textSecondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 6)

                GeometryReader { geo in
                    Canvas { ctx, size in
                        guard size.width > 40 && size.height > 40 else { return }
                        drawDrumKit(ctx: &ctx, size: size, st: state, wallNow: wallNow)
                    }
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onEnded { val in
                                handleDrumTap(location: val.location, size: geo.size)
                            }
                    )
                }
            }
        }
    }

    private func handleDrumTap(location: CGPoint, size: CGSize) {
        let w = max(1, size.width)
        let h = max(1, size.height)
        var bestIdx = 0
        var bestDist = CGFloat.greatestFiniteMagnitude
        for i in 0..<11 {
            let dx = location.x - w * kitCentersX[i]
            let dy = location.y - h * kitCentersY[i]
            let d = dx * dx + dy * dy
            if d < bestDist { bestDist = d; bestIdx = i }
        }
        manualHitTimes[bestIdx] = Date().timeIntervalSinceReferenceDate
        engine.manualDrumHit(pitch: pieceMidiNotes[bestIdx])
    }

    private struct DrumFrameState {
        var energy: [CGFloat]
        var ripple: [CGFloat]
        var hiHatOpen: Bool
        var leftX: CGFloat
        var leftY: CGFloat
        var leftLift: CGFloat
        var rightX: CGFloat
        var rightY: CGFloat
        var rightLift: CGFloat
        var liveBadge: String
    }

    private func computeDrumState(wallNow: Double) -> DrumFrameState {
        var energy = [CGFloat](repeating: 0, count: 11)
        var ripple = [CGFloat](repeating: 0, count: 11)
        var hiHatOpen = false
        var activeLabels: [String] = []
        var lastLSlot = 1; var lastLTime = -10.0
        var lastRSlot = 2; var lastRTime = -10.0
        var lastHandWasRight = false
        var handHits: [(Double, Int)] = []

        let now = engine.positionSec
        let holdSec = 0.24

        if let song = engine.song {
            for n in song.notes {
                if n.startSec > now + 0.025 { break }
                if n.startSec < now - 0.65 { continue }
                let isDrum = n.isPercussion || (engine.tracks.indices.contains(n.trackIndex) && engine.tracks[n.trackIndex].isPercussion)
                if !isDrum { continue }
                if engine.tracks.indices.contains(n.trackIndex), engine.tracks[n.trackIndex].muted { continue }

                let slot = mapDrumPitchToPiece(n.pitch)
                if slot != 0 { handHits.append((n.startSec, slot)) }

                if n.startSec >= now - holdSec {
                    let age = max(0.0, now - n.startSec)
                    let decay = CGFloat(max(0.0, 1.0 - age / holdSec))
                    let vel = CGFloat(0.45 + (Double(n.velocity) / 127.0) * 0.55)
                    let e = decay * vel
                    if n.pitch == 46 || n.pitch == 26 { hiHatOpen = true }
                    if e > energy[slot] { energy[slot] = e }
                    let r = CGFloat(min(1.0, max(0.02, age / holdSec)))
                    if ripple[slot] <= 0.01 || r < ripple[slot] { ripple[slot] = r }
                    if age <= 0.16 && !activeLabels.contains(pieceNames[slot]) { activeLabels.append(pieceNames[slot]) }
                }
            }
        }

        // Ergonomic Human Drummer Hand Assignment + Physical Single-Hand Speed Limit
        var hIdx = 0
        while hIdx < handHits.count {
            let t0 = handHits[hIdx].0
            var cluster: [Int] = []
            while hIdx < handHits.count && (handHits[hIdx].0 - t0) <= 0.024 {
                let s = handHits[hIdx].1
                if !cluster.contains(s) { cluster.append(s) }
                hIdx += 1
            }
            if cluster.count >= 2 {
                let sA = cluster[0], sB = cluster[1]
                let pair: (Int, Int)
                if (sA == 1 && sB == 2) || (sA == 2 && sB == 1) {
                    pair = (1, 2) // Classic cross-handed Snare(L) + Hi-Hat(R)
                } else if kitCentersX[sA] <= kitCentersX[sB] {
                    pair = (sA, sB)
                } else {
                    pair = (sB, sA)
                }
                lastLTime = t0; lastLSlot = pair.0
                lastRTime = t0; lastRSlot = pair.1
                lastHandWasRight = true
            } else if let s = cluster.first {
                let dtL = t0 - lastLTime
                let dtR = t0 - lastRTime
                let preferRight = [2, 4, 5, 7, 8].contains(s)
                let isRapidSame = (s == lastLSlot && dtL < 0.135) || (s == lastRSlot && dtR < 0.135)
                let isRapidFill = min(dtL, dtR) < 0.115
                let useRight: Bool
                if isRapidSame || isRapidFill {
                    useRight = !lastHandWasRight
                } else if preferRight && dtR < 0.085 && lastRSlot != s && dtL >= 0.085 {
                    useRight = false
                } else if !preferRight && dtL < 0.085 && lastLSlot != s && dtR >= 0.085 {
                    useRight = true
                } else {
                    useRight = preferRight
                }
                if useRight {
                    lastRTime = t0; lastRSlot = s; lastHandWasRight = true
                } else {
                    lastLTime = t0; lastLSlot = s; lastHandWasRight = false
                }
            }
        }

        for i in 0..<11 {
            let age = wallNow - manualHitTimes[i]
            if age >= 0 && age < holdSec {
                let e = CGFloat(1.0 - age / holdSec)
                if e > energy[i] { energy[i] = e }
                ripple[i] = CGFloat(min(1.0, max(0.02, age / holdSec)))
                if !activeLabels.contains(pieceNames[i]) { activeLabels.append(pieceNames[i]) }
            }
        }

        let leftAge = max(0.0, now - lastLTime)
        let rightAge = max(0.0, now - lastRTime)
        let leftLift = CGFloat(min(1.0, leftAge / 0.15))
        let rightLift = CGFloat(min(1.0, rightAge / 0.15))

        return DrumFrameState(
            energy: energy,
            ripple: ripple,
            hiHatOpen: hiHatOpen,
            leftX: kitCentersX[lastLSlot],
            leftY: kitCentersY[lastLSlot],
            leftLift: leftLift,
            rightX: kitCentersX[lastRSlot],
            rightY: kitCentersY[lastRSlot],
            rightLift: rightLift,
            liveBadge: activeLabels.prefix(3).joined(separator: " + ")
        )
    }

    private func drawDrumKit(ctx: inout GraphicsContext, size: CGSize, st: DrumFrameState, wallNow: Double) {
        let w = size.width
        let h = size.height
        let unit = min(w / 9.2, h / 4.2)

        func drawDrum(idx: Int, rScale: CGFloat, shellH: CGFloat, accent: Color, isKick: Bool = false) {
            let e = st.energy[idx]
            let rip = st.ripple[idx]
            let cx = w * kitCentersX[idx]
            let cy = h * kitCentersY[idx]
            let rx = unit * rScale * (1.0 + e * 0.09)
            let ry = rx * (isKick ? 0.62 : 0.55)
            let sh = shellH * (1.0 - e * 0.10)

            if rip > 0.01 {
                let rr = 1.0 + rip * 0.72
                ctx.stroke(
                    Path(ellipseIn: CGRect(x: cx - rx * rr, y: cy - ry * rr, width: rx * 2 * rr, height: ry * 2 * rr)),
                    with: .color(accent.opacity(Double(1.0 - rip) * 0.65)),
                    lineWidth: 1.8
                )
            }

            ctx.fill(
                Path(ellipseIn: CGRect(x: cx - rx * 1.06, y: cy + sh - ry * 0.75, width: rx * 2.12, height: ry * 1.95)),
                with: .color(.black.opacity(0.35))
            )

            let shellGrad = Gradient(colors: [
                Color.lerp(accent, Color(hex: 0x0C0F16), t: 0.62),
                Color.lerp(accent, Color(hex: 0xF6F4EE), t: 0.16 + Double(e) * 0.22),
                Color.lerp(accent, Color(hex: 0x121620), t: 0.28),
                Color.lerp(accent, Color(hex: 0x090B10), t: 0.72)
            ])
            let shStart = CGPoint(x: cx - rx, y: cy)
            let shEnd = CGPoint(x: cx + rx, y: cy)

            ctx.fill(Path(CGRect(x: cx - rx, y: cy, width: rx * 2, height: sh)), with: .linearGradient(shellGrad, startPoint: shStart, endPoint: shEnd))
            ctx.fill(Path(ellipseIn: CGRect(x: cx - rx, y: cy + sh - ry, width: rx * 2, height: ry * 2)), with: .linearGradient(shellGrad, startPoint: shStart, endPoint: shEnd))
            ctx.stroke(Path(ellipseIn: CGRect(x: cx - rx, y: cy + sh - ry, width: rx * 2, height: ry * 2)), with: .color(Color.lerp(Color(hex: 0xCBD5E1, alpha: 0.35), accent, t: 0.35)), lineWidth: 1.0)

            let headRect = CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2)
            ctx.fill(
                Path(ellipseIn: headRect),
                with: .radialGradient(
                    Gradient(colors: [
                        Color.lerp(Color(hex: 0x282E3C), Color(hex: 0xFDFBF7), t: Double(e) * 0.90),
                        Color.lerp(Color(hex: 0x181C26), accent.opacity(0.88), t: Double(e) * 0.82)
                    ]),
                    center: CGPoint(x: cx, y: cy - ry * 0.15),
                    startRadius: 0,
                    endRadius: rx * 1.1
                )
            )
            ctx.stroke(Path(ellipseIn: headRect), with: .color(e > 0.12 ? Color(hex: 0xF6F4EE) : accent.opacity(0.65)), lineWidth: e > 0.12 ? 2.1 : 1.4)

            let fSize = min(11.0, max(7.5, rx * 0.28))
            let txtCol = e > 0.35 ? Color(hex: 0x12151D) : LuminaColors.textPrimary.opacity(0.88)
            ctx.draw(Text(pieceNames[idx]).font(.system(size: fSize, weight: .bold)).foregroundColor(txtCol), at: CGPoint(x: cx, y: cy))
        }

        func drawCymbal(idx: Int, rScale: CGFloat, isHiHat: Bool) {
            let e = st.energy[idx]
            let rip = st.ripple[idx]
            let cx = w * kitCentersX[idx]
            let cy = h * kitCentersY[idx]
            let rx = unit * rScale * (1.0 + e * 0.09)
            let wobble: CGFloat = e > 0.02 ? CGFloat(sin(wallNow * 52.0 + Double(idx))) * e * 3.8 : 0
            let ry = max(4.0, rx * 0.48 + wobble * 0.30)

            if rip > 0.01 {
                let rr = 1.0 + rip * 0.78
                ctx.stroke(
                    Path(ellipseIn: CGRect(x: cx - rx * rr, y: cy - ry * rr, width: rx * 2 * rr, height: ry * 2 * rr)),
                    with: .color(LuminaColors.accentChampagne.opacity(Double(1.0 - rip) * 0.65)),
                    lineWidth: 1.6
                )
            }

            if isHiHat {
                let gap: CGFloat = st.hiHatOpen ? (4.5 + e * 3.0) : (2.4 + e * 1.8)
                ctx.fill(Path(ellipseIn: CGRect(x: cx - rx, y: cy - ry + gap, width: rx * 2, height: ry * 2)), with: .color(Color(hex: 0x6B593B)))
            }

            let cymRect = CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2)
            ctx.fill(
                Path(ellipseIn: cymRect),
                with: .radialGradient(
                    Gradient(colors: [
                        Color.lerp(Color(hex: 0xEBE0C6), .white, t: Double(e) * 0.80),
                        Color.lerp(Color(hex: 0xAD9468), Color(hex: 0xF3E4C2), t: Double(e) * 0.45),
                        Color(hex: 0x56472E)
                    ]),
                    center: CGPoint(x: cx - rx * 0.14, y: cy - ry * 0.14),
                    startRadius: 0,
                    endRadius: rx * 1.15
                )
            )
            ctx.stroke(Path(ellipseIn: CGRect(x: cx - rx * 0.62, y: cy - ry * 0.62, width: rx * 1.24, height: ry * 1.24)), with: .color(Color(hex: 0x2E2312, alpha: 0.20)), lineWidth: 0.8)
            ctx.fill(Path(ellipseIn: CGRect(x: cx - rx * 0.22, y: cy - ry * 0.24, width: rx * 0.44, height: ry * 0.48)), with: .color(Color(hex: 0xF5EBD4, alpha: 0.85)))
            ctx.fill(Path(ellipseIn: CGRect(x: cx - 1.8, y: cy - 2.4, width: 3.6, height: 3.6)), with: .color(Color(hex: 0x1A1E28)))
            ctx.stroke(Path(ellipseIn: cymRect), with: .color(.white.opacity(0.28 + Double(e) * 0.60)), lineWidth: e > 0.1 ? 1.8 : 0.9)

            let fSize = min(9.5, max(6.8, rx * 0.22))
            ctx.draw(Text(pieceNames[idx]).font(.system(size: fSize, weight: .bold)).foregroundColor(Color(hex: 0x1B1711)), at: CGPoint(x: cx, y: cy + ry * 0.56))
        }

        drawDrum(idx: 0, rScale: 1.32, shellH: 18, accent: LuminaColors.accentRose, isKick: true)
        drawDrum(idx: 3, rScale: 0.88, shellH: 12, accent: LuminaColors.accentLavender)
        drawDrum(idx: 4, rScale: 0.94, shellH: 13, accent: LuminaColors.accentLavender)
        drawDrum(idx: 1, rScale: 1.08, shellH: 13, accent: LuminaColors.accentPrimary)
        drawDrum(idx: 5, rScale: 1.12, shellH: 17, accent: LuminaColors.accentSage)
        drawDrum(idx: 10, rScale: 0.72, shellH: 8, accent: LuminaColors.accentRose)

        drawCymbal(idx: 6, rScale: 1.14, isHiHat: false)
        drawCymbal(idx: 9, rScale: 0.76, isHiHat: false)
        drawCymbal(idx: 7, rScale: 1.14, isHiHat: false)
        drawCymbal(idx: 2, rScale: 0.95, isHiHat: true)
        drawCymbal(idx: 8, rScale: 1.16, isHiHat: false)

        let stickLen = min(max(44, min(w * 0.18, h * 0.48)), 86)
        func drawStick(tipX: CGFloat, tipY: CGFloat, isLeft: Bool, lift: CGFloat) {
            let baseDeg: Double = isLeft ? 118.0 : 62.0
            let ang = (baseDeg + (isLeft ? -Double(lift) * 8.0 : Double(lift) * 8.0)) * Double.pi / 180.0
            let tPt = CGPoint(x: tipX, y: tipY - lift * 9.0)
            let bPt = CGPoint(x: tPt.x + CGFloat(cos(ang)) * stickLen, y: tPt.y + CGFloat(sin(ang)) * stickLen)

            var shPath = Path()
            shPath.move(to: CGPoint(x: tPt.x + 2, y: tipY + 4))
            shPath.addLine(to: CGPoint(x: bPt.x + 2, y: bPt.y + 4))
            ctx.stroke(shPath, with: .color(.black.opacity(0.28)), style: StrokeStyle(lineWidth: 3.0, lineCap: .round))

            var stickPath = Path()
            stickPath.move(to: tPt)
            stickPath.addLine(to: bPt)
            ctx.stroke(
                stickPath,
                with: .linearGradient(
                    Gradient(colors: [Color(hex: 0xF6EBD5), Color(hex: 0xCBB18A), Color(hex: 0x9E8460)]),
                    startPoint: tPt,
                    endPoint: bPt
                ),
                style: StrokeStyle(lineWidth: 3.0, lineCap: .round)
            )
            ctx.fill(Path(ellipseIn: CGRect(x: tPt.x - 2.4, y: tPt.y - 2.4, width: 4.8, height: 4.8)), with: .color(Color(hex: 0xFFFCF5)))
        }

        drawStick(tipX: w * st.leftX, tipY: h * st.leftY, isLeft: true, lift: st.leftLift)
        drawStick(tipX: w * st.rightX, tipY: h * st.rightY, isLeft: false, lift: st.rightLift)
    }
}
