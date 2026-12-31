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

            ZStack {
                // Full-screen Waterfall Piano Roll (tap empty area to toggle HUD)
                PianoRollCanvasView()
                    .onTapGesture(count: 2) {
                        withAnimation(.easeInOut(duration: 0.2)) { showControls.toggle() }
                    }

                // Floating Adaptive HUD (iPad Landscape / Portrait & iPhone Landscape / Portrait)
                VStack(spacing: isLandscape ? 6 : 10) {
                    if showControls {
                        topBar(isWide: isWide)
                            .padding(.horizontal, isWide ? 18 : 10)
                            .padding(.top, isLandscape ? 6 : 4)
                    }

                    if engine.showStaff {
                        StaffNotationView()
                            .padding(.horizontal, isWide ? 24 : 10)
                    }

                    if engine.showVirtualInstruments {
                        VirtualInstrumentsView()
                            .padding(.horizontal, isWide ? 24 : 10)
                    }

                    Spacer()

                    LyricsOverlayView()

                    if engine.showSpectrum {
                        SpectrumVisualizerView()
                            .padding(.horizontal, isWide ? 28 : 12)
                    }

                    if showControls {
                        bottomTransportBar(isWide: isWide)
                            .padding(.horizontal, isWide ? 18 : 10)
                            .padding(.bottom, isLandscape ? 6 : 8)
                    }
                }
            }
        }
        // SINGLE unified fileImporter with .item so .mid, .sf2, .mp3, .wav, .flac, .lrc are ALWAYS selectable on iPad & iPhone!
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
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        openPicker(.audio)
                    }
                })
                .environmentObject(engine)
            case .soundFont:
                SoundFontSheetView(onImportSf2: {
                    activeSheet = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        openPicker(.sf2)
                    }
                })
                .environmentObject(engine)
            case .playlist:
                PlaylistSheetView(onImportMidi: {
                    activeSheet = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        openPicker(.midi)
                    }
                })
                .environmentObject(engine)
            case .settings:
                SettingsSheetView(onImportLyrics: {
                    activeSheet = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        openPicker(.lrc)
                    }
                })
                .environmentObject(engine)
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
            VStack(alignment: .leading, spacing: 2) {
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
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: isWide ? 8 : 5) {
                    Button { openPicker(.midi) } label: { Label("MIDI", systemImage: "music.note") }.buttonStyle(.bordered)
                    Button { activeSheet = .soundFont } label: { Label("SF2", systemImage: "waveform") }.buttonStyle(.bordered)
                    Button { activeSheet = .mixer } label: { Label("调音台", systemImage: "slider.vertical.3") }.buttonStyle(.borderedProminent)
                    Button { activeSheet = .playlist } label: { Image(systemName: "list.bullet") }.buttonStyle(.bordered)
                    Button { activeSheet = .settings } label: { Image(systemName: "gearshape.fill") }.buttonStyle(.bordered)
                }
                .font(.caption)
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder
    private func bottomTransportBar(isWide: Bool) -> some View {
        VStack(spacing: 6) {
            Slider(value: Binding(
                get: { engine.positionSec },
                set: { engine.seek(to: $0) }
            ), in: 0...max(1.0, engine.durationSec))

            HStack {
                Text(formatTime(engine.positionSec)).font(.caption.monospacedDigit()).foregroundColor(.secondary)
                Spacer()
                Button { engine.seek(to: max(0, engine.positionSec - 5)) } label: {
                    Image(systemName: "gobackward.5").font(.title3)
                }
                Button { engine.togglePlayPause() } label: {
                    Image(systemName: engine.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: isWide ? 40 : 34))
                }
                .padding(.horizontal, 12)
                Button { engine.seek(to: min(engine.durationSec, engine.positionSec + 5)) } label: {
                    Image(systemName: "goforward.5").font(.title3)
                }
                Spacer()
                Text(formatTime(engine.durationSec)).font(.caption.monospacedDigit()).foregroundColor(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    private func formatTime(_ s: Double) -> String {
        let t = max(0, Int(s))
        return String(format: "%d:%02d", t / 60, t % 60)
    }
}
