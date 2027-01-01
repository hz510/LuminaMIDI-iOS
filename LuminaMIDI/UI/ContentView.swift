import SwiftUI
import UniformTypeIdentifiers

enum ActiveFilePicker {
    case midi, sf2, audio, lrc
}

enum ActiveSheet: Identifiable {
    case mixer, soundFont, playlist, bgEditor
    var id: Int { hashValue }
}

struct ContentView: View {
    @EnvironmentObject var engine: IOSAudioEngine
    @Environment(\.horizontalSizeClass) var hSizeClass

    @State private var showFileImporter = false
    @State private var filePickerKind: ActiveFilePicker = .midi
    @State private var activeSheet: ActiveSheet? = nil

    @State private var showVisualCard = false
    @State private var showSpeedCard = false
    @State private var showAbCard = false
    @State private var showTransposeCard = false
    @State private var showJumpModal = false

    var body: some View {
        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height
            let isWide = (hSizeClass == .regular) || isLandscape
            let dockReserve: CGFloat = isLandscape ? 114 : 116
            let sidePad: CGFloat = isWide ? 14 : 10

            ZStack {
                // Layer 1: Full-Bleed Obsidian + Background + 2D/3D Piano Roll + Realistic Keyboard (sits cleanly above dockReserve!)
                PianoRollCanvasView(bottomInset: dockReserve)

                // Layer 2: Non-Interactive Real-Time Spectrum Visualizer Overlay (positioned in the upper stage, matching Android v26)
                if engine.showVisualizer {
                    SpectrumVisualizerView()
                        .frame(height: isLandscape ? 115 : 155)
                        .padding(.horizontal, sidePad)
                        .padding(.top, 64)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .allowsHitTesting(false)
                }

                // Layer 3: Empty Stage Prompt when no MIDI/Audio loaded
                if engine.song == nil && engine.audioTrackName == nil {
                    EmptyStageOverlay(
                        onPickMidi: { openPicker(.midi) },
                        onOpenSf2: { activeSheet = .soundFont }
                    )
                    .padding(.bottom, dockReserve * 0.5)
                }

                // Layer 4: Floating Top Header + Collapsible 4-Tab Stage Panel + Visual Settings Popover
                VStack(spacing: 8) {
                    TopGlassHeader(
                        visualOpen: showVisualCard,
                        onOpenPlaylist: { activeSheet = .playlist },
                        onOpenSf2: { activeSheet = .soundFont },
                        onToggleStage: {
                            withAnimation(.easeInOut(duration: 0.22)) {
                                engine.stagePanelTab = (engine.stagePanelTab == .none) ? .drums : .none
                            }
                        },
                        onToggleVisual: {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showVisualCard.toggle()
                                if showVisualCard {
                                    showSpeedCard = false; showAbCard = false; showTransposeCard = false
                                }
                            }
                        }
                    )
                    .padding(.horizontal, sidePad)

                    ZStack(alignment: .topTrailing) {
                        if engine.stagePanelTab != .none {
                            StagePanelContainer()
                                .padding(.horizontal, sidePad)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }

                        if showVisualCard {
                            VisualSettingsCard(
                                onPickLrc: {
                                    showVisualCard = false
                                    openPicker(.lrc)
                                },
                                onOpenBgEditor: {
                                    showVisualCard = false
                                    activeSheet = .bgEditor
                                }
                            )
                            .padding(.trailing, sidePad)
                            .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .topTrailing)))
                        }
                    }

                    Spacer()
                }
                .padding(.top, 6)

                // Layer 5: Floating Lyrics + Dock Popovers + Bottom Glass Transport Dock
                VStack(spacing: 8) {
                    Spacer()

                    LyricsOverlayView()
                        .padding(.horizontal, sidePad)

                    if showSpeedCard {
                        SpeedControlGlassCard()
                            .frame(maxWidth: isWide ? 420 : .infinity)
                            .padding(.horizontal, sidePad)
                    }
                    if showAbCard {
                        AbLoopGlassCard(onOpenJump: { showAbCard = false; showJumpModal = true })
                            .frame(maxWidth: isWide ? 460 : .infinity)
                            .padding(.horizontal, sidePad)
                    }
                    if showTransposeCard {
                        TransposeControlGlassCard()
                            .frame(maxWidth: isWide ? 420 : .infinity)
                            .padding(.horizontal, sidePad)
                    }

                    BottomGlassTransportDock(
                        speedOpen: showSpeedCard,
                        abOpen: showAbCard,
                        transposeOpen: showTransposeCard,
                        onTapTime: { showJumpModal = true },
                        onToggleSpeed: {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                showSpeedCard.toggle()
                                if showSpeedCard { showAbCard = false; showTransposeCard = false; showVisualCard = false }
                            }
                        },
                        onToggleAb: {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                showAbCard.toggle()
                                if showAbCard { showSpeedCard = false; showTransposeCard = false; showVisualCard = false }
                            }
                        },
                        onToggleTranspose: {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                showTransposeCard.toggle()
                                if showTransposeCard { showSpeedCard = false; showAbCard = false; showVisualCard = false }
                            }
                        },
                        onOpenMixer: {
                            showVisualCard = false; showSpeedCard = false; showAbCard = false; showTransposeCard = false
                            activeSheet = .mixer
                        }
                    )
                    .frame(maxWidth: isWide ? 600 : .infinity)
                    .padding(.horizontal, sidePad)
                    .padding(.bottom, isLandscape ? 2 : 6)
                }

                // Layer 6: Jump-to-Time Modal
                if showJumpModal {
                    JumpToTimeModal(isPresented: $showJumpModal)
                }
            }
        }
        // SINGLE Unified File Importer (.item allows .mid, .sf2, .mp3, .wav, .flac, .lrc reliably on iPad & iPhone)
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.item],
            allowsMultipleSelection: (filePickerKind == .midi)
        ) { result in
            if case .success(let urls) = result, !urls.isEmpty {
                let kindStr: String
                switch filePickerKind {
                case .midi: kindStr = "midi"
                case .sf2: kindStr = "sf2"
                case .audio: kindStr = "audio"
                case .lrc: kindStr = "lrc"
                }
                engine.importFiles(urls: urls, expectedKind: kindStr)
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .mixer:
                TrackMixerSheetView(onPickAudio: {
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
            case .bgEditor:
                BackgroundImageEditorSheet().environmentObject(engine)
            }
        }
    }

    private func openPicker(_ kind: ActiveFilePicker) {
        filePickerKind = kind
        showFileImporter = true
    }
}
