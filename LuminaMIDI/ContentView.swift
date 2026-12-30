import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject var engine: IOSAudioEngine
    @State private var showMidiPicker = false
    @State private var showSf2Picker = false
    @State private var showAudioPicker = false
    @State private var showMixer = false
    @State private var lookaheadSec: Double = 6.0

    var body: some View {
        ZStack {
            Color(red: 0.04, green: 0.05, blue: 0.07).ignoresSafeArea()

            // Full-bleed Waterfall Piano Roll Canvas
            TimelineView(.animation) { _ in
                Canvas { ctx, size in
                    let now = engine.positionSec
                    let kbHeight = min(130, size.height * 0.16)
                    let rollH = size.height - kbHeight
                    let lowKey = 21, highKey = 108
                    let whiteCount = 52
                    let whiteW = size.width / CGFloat(whiteCount)

                    // Draw falling MIDI bars
                    if let song = engine.song {
                        let winEnd = now + lookaheadSec
                        for n in song.notes {
                            if n.startSec > winEnd { break }
                            if n.endSec < now - 0.1 || n.isPercussion { continue }
                            let x = keyX(pitch: n.pitch, whiteW: whiteW)
                            let w = isBlack(n.pitch) ? whiteW * 0.62 : whiteW - 2
                            let yBot = rollH * CGFloat(1.0 - max(0.0, (n.startSec - now) / lookaheadSec))
                            let yTop = rollH * CGFloat(1.0 - min(1.0, (n.endSec - now) / lookaheadSec))
                            let rect = CGRect(x: x + 1, y: yTop, width: max(3, w), height: max(4, yBot - yTop))
                            let col = engine.tracks.indices.contains(n.trackIndex) ? engine.tracks[n.trackIndex].color : .cyan
                            ctx.fill(Path(roundedRect: rect, cornerRadius: 4), with: .color(col.opacity(0.88)))
                        }
                    }

                    // Draw 88-key Piano Keyboard
                    var wIdx = 0
                    for p in lowKey...highKey where !isBlack(p) {
                        let r = CGRect(x: CGFloat(wIdx) * whiteW, y: rollH, width: whiteW - 1, height: kbHeight)
                        ctx.fill(Path(roundedRect: r, cornerRadius: 2), with: .color(Color(white: 0.90)))
                        wIdx += 1
                    }
                    wIdx = 0
                    for p in lowKey...highKey {
                        if !isBlack(p) { wIdx += 1 }
                        else {
                            let bw = whiteW * 0.62
                            let r = CGRect(x: CGFloat(wIdx) * whiteW - bw * 0.5, y: rollH, width: bw, height: kbHeight * 0.62)
                            ctx.fill(Path(roundedRect: r, cornerRadius: 2), with: .color(Color(white: 0.12)))
                        }
                    }
                }
            }

            // Floating Top & Bottom Controls
            VStack {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(engine.song?.title ?? engine.audioTrackName ?? "LuminaMIDI iOS")
                            .font(.headline).foregroundColor(.white).lineLimit(1)
                        Text(engine.sf2Name)
                            .font(.caption).foregroundColor(.gray).lineLimit(1)
                    }
                    Spacer()
                    Button("MIDI") { showMidiPicker = true }.buttonStyle(.bordered)
                    Button("SF2") { showSf2Picker = true }.buttonStyle(.bordered)
                    Button("调音台") { showMixer = true }.buttonStyle(.borderedProminent)
                }
                .padding(12)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                .padding(.horizontal, 12)

                Spacer()

                VStack(spacing: 8) {
                    Slider(value: Binding(
                        get: { engine.positionSec },
                        set: { engine.seek(to: $0) }
                    ), in: 0...max(1.0, engine.durationSec))
                    HStack {
                        Text(formatTime(engine.positionSec)).font(.caption).foregroundColor(.gray)
                        Spacer()
                        Button(action: { engine.togglePlayPause() }) {
                            Image(systemName: engine.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                .font(.system(size: 38)).foregroundColor(.white)
                        }
                        Spacer()
                        Text(formatTime(engine.durationSec)).font(.caption).foregroundColor(.gray)
                    }
                }
                .padding(12)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            }
        }
        .fileImporter(isPresented: $showMidiPicker, allowedContentTypes: [.midi, .data]) { res in
            if case .success(let url) = res { engine.loadMidi(url: url) }
        }
        .fileImporter(isPresented: $showSf2Picker, allowedContentTypes: [.data]) { res in
            if case .success(let url) = res { engine.loadSoundFont(url: url) }
        }
        .fileImporter(isPresented: $showAudioPicker, allowedContentTypes: [.audio]) { res in
            if case .success(let url) = res { engine.loadAudioTrack(url: url) }
        }
        .sheet(isPresented: $showMixer) {
            MixerSheetView(onPickAudio: { showAudioPicker = true })
                .environmentObject(engine)
        }
    }

    private func isBlack(_ p: Int) -> Bool { [1, 3, 6, 8, 10].contains(p % 12) }
    private func keyX(pitch: Int, whiteW: CGFloat) -> CGFloat {
        var w = 0
        for p in 21..<pitch where !isBlack(p) { w += 1 }
        return isBlack(pitch) ? CGFloat(w) * whiteW - whiteW * 0.31 : CGFloat(w) * whiteW
    }
    private func formatTime(_ s: Double) -> String {
        let t = max(0, Int(s)); return String(format: "%d:%02d", t / 60, t % 60)
    }
}

struct MixerSheetView: View {
    @EnvironmentObject var engine: IOSAudioEngine
    let onPickAudio: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section("音频轨道 (MP3 / WAV / FLAC)") {
                    HStack {
                        Text(engine.audioTrackName ?? "未导入音频")
                        Spacer()
                        Button("导入音频", action: onPickAudio)
                    }
                    if engine.audioTrackName != nil {
                        HStack {
                            Text("音量 \(Int(engine.audioVolume * 100))%")
                            Slider(value: $engine.audioVolume, in: 0...3.0)
                        }
                        HStack {
                            Text("相位 \(Int(engine.audioOffsetSec * 1000))ms")
                            Slider(value: $engine.audioOffsetSec, in: -5.0...5.0)
                        }
                        HStack {
                            Toggle("静音", isOn: $engine.audioMuted).onChange(of: engine.audioMuted) { _, _ in engine.syncMixer() }
                            Toggle("Solo", isOn: $engine.audioSolo).onChange(of: engine.audioSolo) { _, _ in engine.syncMixer() }
                        }
                    }
                }
                Section("MIDI 总调音轨") {
                    HStack {
                        Text("总音量 \(Int(engine.midiMasterVolume * 100))%")
                        Slider(value: $engine.midiMasterVolume, in: 0...3.0)
                            .onChange(of: engine.midiMasterVolume) { _, _ in engine.syncMixer() }
                    }
                    HStack {
                        Toggle("总静音", isOn: $engine.midiMasterMuted).onChange(of: engine.midiMasterMuted) { _, _ in engine.syncMixer() }
                        Toggle("总 Solo", isOn: $engine.midiMasterSolo).onChange(of: engine.midiMasterSolo) { _, _ in engine.syncMixer() }
                    }
                }
                Section("MIDI 分轨 (\(engine.tracks.count))") {
                    ForEach($engine.tracks) { $tr in
                        VStack(alignment: .leading) {
                            HStack {
                                Text(tr.name).font(.subheadline.bold())
                                Spacer()
                                Toggle("M", isOn: $tr.muted).labelsHidden().onChange(of: tr.muted) { _, _ in engine.syncMixer() }
                            }
                            Slider(value: $tr.volume, in: 0...3.0)
                                .onChange(of: tr.volume) { _, _ in engine.syncMixer() }
                        }
                    }
                }
            }
            .navigationTitle("音轨调音台")
        }
    }
}
