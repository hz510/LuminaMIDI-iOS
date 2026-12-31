import SwiftUI
import UniformTypeIdentifiers

enum ActiveFilePicker {
    case midi, sf2, audio, lrc
}

enum ActiveSheet: Identifiable {
    case mixer, soundFont, playlist, settings
    var id: Int { hashValue }
}

struct ContentView: View {
    @EnvironmentObject var engine: IOSAudioEngine
    @Environment(\.horizontalSizeClass) var hSizeClass

    @State private var showFileImporter = false
    @State private var filePickerKind: ActiveFilePicker = .midi
    @State private var activeSheet: ActiveSheet? = nil
    @State private var showControls = true

    var body: some View {
        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height
            let isWide = (hSizeClass == .regular) || isLandscape

            VStack(spacing: 0) {
                // 1. Top Control Bar (never overlaps notes)
                if showControls {
                    topBar(isWide: isWide)
                        .padding(.horizontal, isWide ? 14 : 8)
                        .padding(.vertical, isLandscape ? 4 : 6)
                        .background(engine.themeMode == .dark ? Color(red: 0.05, green: 0.06, blue: 0.11) : Color(white: 0.94))
                }

                // 2. Main Piano Roll & Visual Overlays Stage (Piano keyboard sits cleanly above bottom bar!)
                ZStack {
                    PianoRollCanvasView()
                        .onTapGesture(count: 2) {
                            withAnimation(.easeInOut(duration: 0.2)) { showControls.toggle() }
                        }

                    VStack(spacing: 6) {
                        if engine.showStaff {
                            StaffNotationView()
                                .padding(.horizontal, isWide ? 20 : 8)
                                .padding(.top, 6)
                        }
                        if engine.showVirtualInstruments {
                            VirtualInstrumentsView()
                                .padding(.horizontal, isWide ? 20 : 8)
                        }
                        Spacer()
                        LyricsOverlayView()
                        if engine.showSpectrum {
                            SpectrumVisualizerView()
                                .padding(.horizontal, isWide ? 24 : 10)
                                .padding(.bottom, engine.showKeyboard ? (isLandscape ? 92 : 112) : 8)
                        }
                    }
                    .allowsHitTesting(false)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // 3. Docked Bottom Transport Bar (NEVER covers the 88-key piano keyboard!)
                if showControls {
                    bottomTransportBar(isWide: isWide)
                        .padding(.horizontal, isWide ? 16 : 10)
                        .padding(.vertical, isLandscape ? 4 : 6)
                        .background(engine.themeMode == .dark ? Color(red: 0.05, green: 0.06, blue: 0.11) : Color(white: 0.94))
                }
            }
            .background(engine.themeMode == .dark ? Color(red: 0.04, green: 0.05, blue: 0.09) : Color(white: 0.95))
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.item],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                let kindStr: String
                switch filePickerKind {
                case .midi: kindStr = "midi"
                case .sf2: kindStr = "sf2"
                case .audio: kindStr = "audio"
                case .lrc: kindStr = "lrc"
                }
                engine.importFile(url: url, expectedKind: kindStr)
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .mixer:
                MixerSheetView(onPickAudio: {
                    activeSheet = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { openPicker(.audio) }
                }).environmentObject(engine)
            case .soundFont:
                SoundFontSheetView(onImportSf2: {
                    activeSheet = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { openPicker(.sf2) }
                }).environmentObject(engine)
            case .playlist:
                PlaylistSheetView(onImportMidi: {
                    activeSheet = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { openPicker(.midi) }
                }).environmentObject(engine)
            case .settings:
                SettingsSheetView(onImportLyrics: {
                    activeSheet = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { openPicker(.lrc) }
                }).environmentObject(engine)
            }
        }
    }

    private func openPicker(_ kind: ActiveFilePicker) {
        filePickerKind = kind
        showFileImporter = true
    }

    @ViewBuilder
    private func topBar(isWide: Bool) -> some View {
        HStack(spacing: isWide ? 10 : 6) {
            VStack(alignment: .leading, spacing: 1) {
                Text(engine.song?.title ?? engine.audioTrackName ?? "LuminaMIDI ProMax")
                    .font(isWide ? .headline : .subheadline.bold())
                    .foregroundColor(.primary)
                    .lineLimit(1)
                Text("\(engine.sf2Name) · \(engine.statusMessage)")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            HStack(spacing: isWide ? 8 : 5) {
                Button { openPicker(.midi) } label: { Label("MIDI", systemImage: "music.note") }.buttonStyle(.bordered)
                Button { activeSheet = .soundFont } label: { Label("SF2", systemImage: "waveform") }.buttonStyle(.bordered)
                Button { activeSheet = .mixer } label: { Label("调音台", systemImage: "slider.vertical.3") }.buttonStyle(.borderedProminent)
                Button { activeSheet = .playlist } label: { Image(systemName: "list.bullet") }.buttonStyle(.bordered)
                Button { activeSheet = .settings } label: { Image(systemName: "gearshape.fill") }.buttonStyle(.bordered)
            }
            .font(.caption)
        }
    }

    @ViewBuilder
    private func bottomTransportBar(isWide: Bool) -> some View {
        HStack(spacing: 12) {
            Button { engine.seek(to: max(0, engine.positionSec - 5)) } label: {
                Image(systemName: "gobackward.5").font(.title3)
            }
            Button { engine.togglePlayPause() } label: {
                Image(systemName: engine.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: isWide ? 34 : 30))
            }
            Button { engine.seek(to: min(engine.durationSec, engine.positionSec + 5)) } label: {
                Image(systemName: "goforward.5").font(.title3)
            }
            Text(formatTime(engine.positionSec))
                .font(.caption.monospacedDigit())
                .foregroundColor(.secondary)
                .frame(width: 40, alignment: .trailing)
            Slider(value: Binding(
                get: { min(max(0.0, engine.positionSec), max(1.0, engine.durationSec)) },
                set: { engine.seek(to: $0) }
            ), in: 0...max(1.0, engine.durationSec))
            Text(formatTime(engine.durationSec))
                .font(.caption.monospacedDigit())
                .foregroundColor(.secondary)
                .frame(width: 40, alignment: .leading)
        }
    }

    private func formatTime(_ s: Double) -> String {
        let t = max(0, Int(s))
        return String(format: "%d:%02d", t / 60, t % 60)
    }
}
