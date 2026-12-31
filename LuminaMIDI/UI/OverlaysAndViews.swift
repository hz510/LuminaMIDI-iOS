import SwiftUI

struct SpectrumVisualizerView: View {
    @EnvironmentObject var engine: IOSAudioEngine

    var body: some View {
        GeometryReader { geo in
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(0..<engine.spectrumBands.count, id: \.self) { idx in
                    let val = CGFloat(min(1.0, max(0.04, engine.spectrumBands[idx] * 2.2)))
                    RoundedRectangle(cornerRadius: 2)
                        .fill(LinearGradient(colors: [.cyan, .purple, .pink], startPoint: .bottom, endPoint: .top))
                        .frame(height: max(3, geo.size.height * val))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .frame(height: 46)
        .allowsHitTesting(false)
    }
}

struct LyricsOverlayView: View {
    @EnvironmentObject var engine: IOSAudioEngine

    var body: some View {
        if engine.showLyrics, !engine.lyrics.isEmpty {
            let now = engine.positionSec
            let activeIdx = engine.lyrics.lastIndex(where: { $0.timeSec <= now }) ?? 0
            VStack(spacing: 4) {
                Text(engine.lyrics[activeIdx].text)
                    .font(.headline.bold())
                    .foregroundColor(.white)
                    .shadow(color: .black, radius: 4)
                if activeIdx + 1 < engine.lyrics.count {
                    Text(engine.lyrics[activeIdx + 1].text)
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.65))
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())
            .allowsHitTesting(false)
        }
    }
}

struct StaffNotationView: View {
    @EnvironmentObject var engine: IOSAudioEngine

    var body: some View {
        Canvas { ctx, size in
            let now = engine.positionSec
            let midY = size.height * 0.5
            let lineGap: CGFloat = 8
            let lineColor = engine.themeMode == .dark ? Color.white.opacity(0.28) : Color.black.opacity(0.28)

            // Treble (top) & Bass (bottom) 5 lines
            for offset in [-2, -1, 0, 1, 2] {
                let yT = midY - 26 + CGFloat(offset) * lineGap
                let yB = midY + 26 + CGFloat(offset) * lineGap
                var p1 = Path(); p1.move(to: CGPoint(x: 12, y: yT)); p1.addLine(to: CGPoint(x: size.width - 12, y: yT))
                var p2 = Path(); p2.move(to: CGPoint(x: 12, y: yB)); p2.addLine(to: CGPoint(x: size.width - 12, y: yB))
                ctx.stroke(p1, with: .color(lineColor), lineWidth: 1)
                ctx.stroke(p2, with: .color(lineColor), lineWidth: 1)
            }

            // Playhead vertical line
            let playX = size.width * 0.22
            var ph = Path(); ph.move(to: CGPoint(x: playX, y: 6)); ph.addLine(to: CGPoint(x: playX, y: size.height - 6))
            ctx.stroke(ph, with: .color(.cyan.opacity(0.8)), lineWidth: 1.5)

            // Scrolling notes
            if let song = engine.song {
                let windowSec = 6.0
                let pxPerSec = (size.width - playX) / windowSec
                for n in song.notes {
                    if n.startSec > now + windowSec { break }
                    if n.endSec < now - 1.0 || n.isPercussion { continue }
                    let nx = playX + CGFloat(n.startSec - now) * pxPerSec
                    let semitoneFromC4 = n.pitch - 60
                    let ny = midY - CGFloat(semitoneFromC4) * (lineGap * 0.35)
                    let clampedY = max(8, min(size.height - 8, ny))
                    let col = engine.tracks.indices.contains(n.trackIndex) ? engine.tracks[n.trackIndex].color : .cyan
                    ctx.fill(Path(ellipseIn: CGRect(x: nx - 4.5, y: clampedY - 3.5, width: 9, height: 7)), with: .color(col))
                }
            }
        }
        .frame(height: 118)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }
}

struct VirtualInstrumentsView: View {
    @EnvironmentObject var engine: IOSAudioEngine

    var body: some View {
        let now = engine.positionSec
        let activeNotes = engine.song?.notes.filter { $0.startSec <= now && $0.endSec >= now } ?? []

        HStack(spacing: 12) {
            // Virtual Guitar / Bass Fretboard
            VStack(alignment: .leading, spacing: 4) {
                Text("虚拟吉他 / 贝斯指板").font(.caption2.bold()).foregroundColor(.secondary)
                Canvas { ctx, size in
                    let strings = 6
                    let frets = 12
                    let sh = size.height / CGFloat(strings + 1)
                    let fw = size.width / CGFloat(frets)
                    for s in 1...strings {
                        let y = CGFloat(s) * sh
                        var p = Path(); p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y))
                        ctx.stroke(p, with: .color(.gray.opacity(0.45)), lineWidth: CGFloat(s) * 0.3 + 0.6)
                    }
                    for f in 1..<frets {
                        let x = CGFloat(f) * fw
                        var p = Path(); p.move(to: CGPoint(x: x, y: sh)); p.addLine(to: CGPoint(x: x, y: size.height - sh))
                        ctx.stroke(p, with: .color(.gray.opacity(0.25)), lineWidth: 1)
                    }
                    for n in activeNotes where !n.isPercussion {
                        let sIdx = max(1, min(strings, 1 + (n.pitch % strings)))
                        let fIdx = max(0, min(frets - 1, (n.pitch - 40) % frets))
                        let cx = (CGFloat(fIdx) + 0.5) * fw
                        let cy = CGFloat(sIdx) * sh
                        ctx.fill(Path(ellipseIn: CGRect(x: cx - 5, y: cy - 5, width: 10, height: 10)), with: .color(.cyan))
                    }
                }
                .frame(height: 74)
            }
            .padding(8)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))

            // Virtual Drum Pads
            VStack(alignment: .leading, spacing: 4) {
                Text("虚拟架子鼓").font(.caption2.bold()).foregroundColor(.secondary)
                let drumHits = Set(activeNotes.filter { $0.isPercussion }.map { $0.pitch })
                let pads: [(String, Int)] = [("Kick", 36), ("Snare", 38), ("HiHat", 42), ("Crash", 49)]
                HStack(spacing: 6) {
                    ForEach(pads, id: \.1) { pad in
                        let hit = drumHits.contains(pad.1)
                        VStack {
                            Circle()
                                .fill(hit ? Color.orange : Color.gray.opacity(0.25))
                                .frame(width: 28, height: 28)
                                .scaleEffect(hit ? 1.18 : 1.0)
                            Text(pad.0).font(.system(size: 9)).foregroundColor(.secondary)
                        }
                    }
                }
                .frame(height: 74)
            }
            .padding(8)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
        }
    }
}
