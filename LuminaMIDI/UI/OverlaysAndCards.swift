import SwiftUI
import PhotosUI

// MARK: - Top Frosted Glass Header (Exact Match to Image 1)
struct TopGlassHeader: View {
    @EnvironmentObject var engine: IOSAudioEngine
    var visualOpen: Bool
    var onOpenPlaylist: () -> Void
    var onOpenSf2: () -> Void
    var onToggleStage: () -> Void
    var onToggleVisual: () -> Void

    var body: some View {
        let hasSong = (engine.song != nil)
        let stageOpen = (engine.stagePanelTab != .none)

        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(engine.song?.title ?? engine.audioTrackName ?? "LuminaMIDI ProMax")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundColor(LuminaColors.textPrimary)
                        .lineLimit(1)
                    if hasSong {
                        Button(action: { engine.toggleCurrentFavorite() }) {
                            Image(systemName: engine.isCurrentFavorite ? "star.fill" : "star")
                                .font(.system(size: 13))
                                .foregroundColor(engine.isCurrentFavorite ? LuminaColors.accentChampagne : LuminaColors.textMuted)
                        }
                        .buttonStyle(.plain)
                    }
                    if engine.isLoading {
                        ProgressView()
                            .scaleEffect(0.7)
                            .tint(LuminaColors.accentChampagne)
                    }
                }
                Button(action: onOpenSf2) {
                    HStack(spacing: 5) {
                        Text("\(Int(round(engine.currentBpm))) BPM")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(LuminaColors.accentChampagne)
                        Text("·")
                            .font(.system(size: 11.5))
                            .foregroundColor(LuminaColors.textMuted)
                        Text(engine.statusMessage.isEmpty ? engine.sf2Name : engine.statusMessage)
                            .font(.system(size: 11.5))
                            .foregroundColor(LuminaColors.textSecondary)
                            .lineLimit(1)
                    }
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 6) {
                GlassHeaderIconBtn(
                    systemName: "music.note.list",
                    tint: engine.playlist.isEmpty ? LuminaColors.textPrimary : LuminaColors.accentChampagne,
                    active: false,
                    action: onOpenPlaylist
                )
                GlassHeaderIconBtn(
                    systemName: "square.stack.3d.up",
                    tint: LuminaColors.accentChampagne,
                    active: !engine.soundFonts.isEmpty,
                    action: onOpenSf2
                )
                GlassHeaderIconBtn(
                    systemName: "music.note",
                    tint: stageOpen ? LuminaColors.accentChampagne : LuminaColors.textSecondary,
                    active: stageOpen,
                    action: onToggleStage
                )
                GlassHeaderIconBtn(
                    systemName: "waveform",
                    tint: engine.showVisualizer ? LuminaColors.accentChampagne : LuminaColors.textMuted,
                    active: engine.showVisualizer,
                    action: { engine.showVisualizer.toggle() }
                )
                GlassHeaderIconBtn(
                    systemName: "viewfinder",
                    tint: visualOpen ? LuminaColors.accentChampagne : LuminaColors.textSecondary,
                    active: visualOpen,
                    action: onToggleVisual
                )
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .frostedGlass(cornerRadius: 18, topAlpha: 0.14, bottomAlpha: 0.24)
    }
}

struct GlassHeaderIconBtn: View {
    let systemName: String
    let tint: Color
    var active: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(tint)
                .frame(width: 34, height: 34)
                .glassChip(cornerRadius: 11, active: active, accent: LuminaColors.accentChampagne)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Bottom Frosted Glass Transport Dock (Exact Match to Image 1)
struct BottomGlassTransportDock: View {
    @EnvironmentObject var engine: IOSAudioEngine
    var speedOpen: Bool
    var abOpen: Bool
    var transposeOpen: Bool
    var onTapTime: () -> Void
    var onToggleSpeed: () -> Void
    var onToggleAb: () -> Void
    var onToggleTranspose: () -> Void
    var onOpenMixer: () -> Void

    var body: some View {
        let hasSong = (engine.song != nil || engine.audioTrackName != nil)
        let hasPlaylist = !engine.playlist.isEmpty
        let mutedCount = engine.tracks.filter { $0.muted }.count
        let soloCount = engine.tracks.filter { $0.solo }.count

        let abStartF: Double? = (engine.durationSec > 0 && engine.abLoopStartSec != nil) ? (engine.abLoopStartSec! / engine.durationSec) : nil
        let abEndF: Double? = (engine.durationSec > 0 && engine.abLoopEndSec != nil) ? (engine.abLoopEndSec! / engine.durationSec) : nil

        VStack(spacing: 6) {
            // Timeline Scrubber Row
            HStack(spacing: 8) {
                Button(action: onTapTime) {
                    Text(formatMidiTime(engine.positionSec))
                        .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                        .foregroundColor(LuminaColors.accentChampagne)
                        .frame(width: 40, alignment: .leading)
                }
                .buttonStyle(.plain)
                .disabled(!hasSong)

                GlassSlider(
                    value: Binding(
                        get: { min(max(0, engine.positionSec), max(1, engine.durationSec)) },
                        set: { engine.seek(to: $0) }
                    ),
                    range: 0...max(1.0, engine.durationSec),
                    accentColor: LuminaColors.accentChampagne,
                    enabled: hasSong,
                    abStartFrac: abStartF,
                    abEndFrac: abEndF,
                    abEnabled: engine.abLoopEnabled
                )

                Button(action: onTapTime) {
                    Text(formatMidiTime(engine.durationSec))
                        .font(.system(size: 11.5).monospacedDigit())
                        .foregroundColor(LuminaColors.textMuted)
                        .frame(width: 40, alignment: .trailing)
                }
                .buttonStyle(.plain)
                .disabled(!hasSong)
            }

            // Mathematically Centered Play Button + Balanced Compact Clusters
            ZStack {
                // Center Cluster: Prev / Pearl Play-Pause / Next (ALWAYS dead-center)
                HStack(spacing: 8) {
                    Button(action: { engine.playPrev() }) {
                        Image(systemName: "backward.end.fill")
                            .font(.system(size: 13))
                            .foregroundColor(hasPlaylist ? LuminaColors.textPrimary : LuminaColors.textMuted)
                            .frame(width: 32, height: 32)
                            .glassChip(cornerRadius: 16, active: false)
                    }
                    .buttonStyle(.plain)
                    .disabled(!hasPlaylist)

                    Button(action: { engine.togglePlayPause() }) {
                        ZStack {
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: hasSong
                                            ? [Color(hex: 0xF4F1EA), Color(hex: 0xD4CCBE)]
                                            : [Color.white.opacity(0.16), Color.white.opacity(0.08)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .overlay(Circle().stroke(Color.white.opacity(hasSong ? 0.65 : 0.14), lineWidth: 1))
                            Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundColor(hasSong ? Color(hex: 0x13161E) : LuminaColors.textMuted)
                                .offset(x: engine.isPlaying ? 0 : 1.5)
                        }
                        .frame(width: 42, height: 42)
                    }
                    .buttonStyle(.plain)
                    .disabled(!hasSong)

                    Button(action: { engine.playNext() }) {
                        Image(systemName: "forward.end.fill")
                            .font(.system(size: 13))
                            .foregroundColor(hasPlaylist ? LuminaColors.textPrimary : LuminaColors.textMuted)
                            .frame(width: 32, height: 32)
                            .glassChip(cornerRadius: 16, active: false)
                    }
                    .buttonStyle(.plain)
                    .disabled(!hasPlaylist)
                }

                // Left & Right Balanced Compact Clusters
                HStack(spacing: 0) {
                    HStack(spacing: 6) {
                        let modeIcon: String = {
                            switch engine.playMode {
                            case .sequential: return "repeat"
                            case .singleLoop: return "repeat.1"
                            case .shuffle: return "shuffle"
                            }
                        }()
                        Button(action: { engine.cyclePlayMode() }) {
                            Image(systemName: modeIcon)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(engine.playMode != .sequential ? LuminaColors.accentPrimary : LuminaColors.textSecondary)
                                .frame(width: 32, height: 32)
                                .glassChip(cornerRadius: 16, active: engine.playMode != .sequential, accent: LuminaColors.accentPrimary)
                        }
                        .buttonStyle(.plain)

                        DockTextChip(
                            text: String(format: "%.1fx", engine.playbackSpeed),
                            active: speedOpen || abs(engine.playbackSpeed - 1.0) > 0.01,
                            accent: LuminaColors.accentPrimary,
                            action: onToggleSpeed
                        )
                    }

                    Spacer(minLength: 136)

                    HStack(spacing: 6) {
                        DockTextChip(
                            text: "A-B",
                            active: abOpen || engine.abLoopEnabled,
                            accent: LuminaColors.accentSage,
                            action: onToggleAb
                        )

                        let trText = engine.transposeSemitones == 0 ? "调" : (engine.transposeSemitones > 0 ? "+\(engine.transposeSemitones)" : "\(engine.transposeSemitones)")
                        DockTextChip(
                            text: trText,
                            active: transposeOpen || engine.transposeSemitones != 0,
                            accent: LuminaColors.accentLavender,
                            action: onToggleTranspose
                        )

                        let mixerTxt = soloCount > 0 ? "S:\(soloCount)" : (mutedCount > 0 ? "M:\(mutedCount)" : "\(engine.tracks.count)轨")
                        DockTextChip(
                            text: mixerTxt,
                            active: soloCount > 0 || mutedCount > 0 || engine.audioTrackName != nil,
                            accent: soloCount > 0 ? LuminaColors.accentSage : LuminaColors.accentChampagne,
                            action: onOpenMixer
                        )
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frostedGlass(cornerRadius: 22, topAlpha: 0.15, bottomAlpha: 0.26)
    }
}

struct DockTextChip: View {
    let text: String
    let active: Bool
    let accent: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                .foregroundColor(active ? accent : LuminaColors.textPrimary)
                .padding(.horizontal, 9)
                .frame(minWidth: 38, minHeight: 34)
                .glassChip(cornerRadius: 11, active: active, accent: accent)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Visual & 3D Settings Popover Card (Exact Replica of Android VisualSettingsCard)
struct VisualSettingsCard: View {
    @EnvironmentObject var engine: IOSAudioEngine
    var onPickLrc: () -> Void
    var onOpenBgEditor: () -> Void
    @State private var selectedPhoto: PhotosPickerItem? = nil

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text("3D 视角与视觉")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundColor(LuminaColors.textPrimary)
                    Spacer()
                    Text("复音 \(engine.activeVoices)")
                        .font(.system(size: 11))
                        .foregroundColor(LuminaColors.textMuted)
                }

                // Orientation Switcher
                HStack(spacing: 6) {
                    ForEach(PianoRollMode.allCases) { mode in
                        let sel = (engine.rollMode == mode)
                        Button(action: { engine.rollMode = mode }) {
                            HStack(spacing: 4) {
                                Image(systemName: mode == .waterfall ? "arrow.up.arrow.down" : "arrow.left.arrow.right")
                                    .font(.system(size: 10.5))
                                Text(mode.rawValue).font(.system(size: 11))
                            }
                            .foregroundColor(sel ? LuminaColors.accentPrimary : LuminaColors.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .glassChip(cornerRadius: 9, active: sel, accent: LuminaColors.accentPrimary)
                        }
                        .buttonStyle(.plain)
                    }
                }

                // 5 3D Perspective Views Grid
                let views = PianoView3D.allCases
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    ForEach(views) { v in
                        let sel = (engine.view3D == v)
                        Button(action: { engine.view3D = v }) {
                            Text(v.rawValue)
                                .font(.system(size: 11))
                                .foregroundColor(sel ? LuminaColors.accentChampagne : LuminaColors.textSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .glassChip(cornerRadius: 9, active: sel, accent: LuminaColors.accentChampagne)
                        }
                        .buttonStyle(.plain)
                    }
                }
                if engine.view3D == .free3D {
                    Text("单指拖动画布自由旋转 · 双击重置")
                        .font(.system(size: 10))
                        .foregroundColor(LuminaColors.accentChampagne.opacity(0.85))
                }

                // Lookahead Slider
                VStack(spacing: 2) {
                    HStack {
                        Text("流动视野 (双指可缩放)")
                            .font(.system(size: 10.5))
                            .foregroundColor(LuminaColors.textSecondary)
                        Spacer()
                        Text(String(format: "%.1fs", engine.lookaheadSec))
                            .font(.system(size: 11))
                            .foregroundColor(LuminaColors.accentChampagne)
                    }
                    GlassSlider(value: $engine.lookaheadSec, range: 1.0...30.0, accentColor: LuminaColors.accentChampagne)
                }

                // Spectrum Toggle & 3 Style Pills
                MinimalGlassToggleRow(label: "实时频谱波形", isOn: $engine.showVisualizer)
                if engine.showVisualizer {
                    HStack(spacing: 5) {
                        ForEach(VisualizerStyle.allCases) { st in
                            let sel = (engine.visualizerStyle == st)
                            Button(action: { engine.visualizerStyle = st }) {
                                Text(st.rawValue)
                                    .font(.system(size: 10))
                                    .foregroundColor(sel ? LuminaColors.accentPrimary : LuminaColors.textSecondary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 5)
                                    .glassChip(cornerRadius: 8, active: sel, accent: LuminaColors.accentPrimary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // Lyrics Toggle & LRC Import
                MinimalGlassToggleRow(
                    label: "歌词字幕 (\(engine.activeLyrics.isEmpty ? "无内嵌" : "\(engine.activeLyrics.count)句"))",
                    isOn: $engine.showLyrics
                )
                Button(action: onPickLrc) {
                    HStack(spacing: 5) {
                        Image(systemName: "captions.bubble").font(.system(size: 11.5))
                        Text("导入外部 .lrc 歌词").font(.system(size: 11))
                    }
                    .foregroundColor(LuminaColors.accentChampagne)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .glassChip(cornerRadius: 8, active: false)
                }
                .buttonStyle(.plain)

                MinimalGlassToggleRow(label: "柔和辉光", isOn: $engine.enableGlow)
                MinimalGlassToggleRow(label: "触键与星陨粒子", isOn: $engine.enableParticles)
                MinimalGlassToggleRow(label: "完整 88 键", isOn: $engine.full88Keys)

                // 4 MIDI Bar Styles
                Text("MIDI 条样式")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(LuminaColors.textSecondary)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5)], spacing: 5) {
                    ForEach(NoteBarStyle.allCases) { st in
                        let sel = (engine.noteBarStyle == st)
                        Button(action: { engine.noteBarStyle = st }) {
                            Text(st.rawValue)
                                .font(.system(size: 10.5, weight: sel ? .semibold : .regular))
                                .foregroundColor(sel ? LuminaColors.accentChampagne : LuminaColors.textSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .glassChip(cornerRadius: 8, active: sel, accent: LuminaColors.accentChampagne)
                        }
                        .buttonStyle(.plain)
                    }
                }

                // 6 Color Palettes with 3-Dot Previews
                Text("MIDI 条配色风格")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(LuminaColors.textSecondary)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5)], spacing: 5) {
                    ForEach(NoteColorPalette.allCases) { pal in
                        let sel = (engine.noteColorPalette == pal)
                        let dots = Array(GmInstruments.colors(for: pal).prefix(3))
                        Button(action: { engine.noteColorPalette = pal }) {
                            HStack(spacing: 3) {
                                ForEach(0..<dots.count, id: \.self) { idx in
                                    Circle().fill(dots[idx]).frame(width: 6, height: 6)
                                }
                                Text(pal.rawValue)
                                    .font(.system(size: 10))
                                    .foregroundColor(sel ? LuminaColors.accentChampagne : LuminaColors.textSecondary)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .padding(.horizontal, 4)
                            .glassChip(cornerRadius: 8, active: sel, accent: LuminaColors.accentChampagne)
                        }
                        .buttonStyle(.plain)
                    }
                }

                // Custom Background Image Controls
                Text("自定义背景图片")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(LuminaColors.textSecondary)
                HStack(spacing: 6) {
                    PhotosPicker(selection: $selectedPhoto, matching: .images) {
                        HStack(spacing: 4) {
                            Image(systemName: "photo").font(.system(size: 11))
                            Text(engine.backgroundImage != nil ? "换图" : "选择图片").font(.system(size: 10.5))
                        }
                        .foregroundColor(LuminaColors.accentChampagne)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .glassChip(cornerRadius: 8, active: false)
                    }
                    .onChange(of: selectedPhoto) { item in
                        Task {
                            if let data = try? await item?.loadTransferable(type: Data.self),
                               let img = UIImage(data: data) {
                                await MainActor.run {
                                    engine.backgroundImage = img
                                    engine.resetBackgroundTransform()
                                    onOpenBgEditor()
                                }
                            }
                        }
                    }

                    if engine.backgroundImage != nil {
                        Button(action: onOpenBgEditor) {
                            Text("缩放/剪裁")
                                .font(.system(size: 10.5))
                                .foregroundColor(LuminaColors.accentPrimary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .glassChip(cornerRadius: 8, active: true, accent: LuminaColors.accentPrimary)
                        }
                        .buttonStyle(.plain)

                        Button(action: { engine.backgroundImage = nil }) {
                            Text("还原")
                                .font(.system(size: 10.5))
                                .foregroundColor(LuminaColors.accentRose)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .glassChip(cornerRadius: 8, active: false)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(14)
        }
        .frame(width: 274)
        .frame(maxHeight: 470)
        .frostedGlass(cornerRadius: 18, topAlpha: 0.78, bottomAlpha: 0.90)
    }
}

struct MinimalGlassToggleRow: View {
    let label: String
    @Binding var isOn: Bool

    var body: some View {
        Button(action: { isOn.toggle() }) {
            HStack {
                Text(label)
                    .font(.system(size: 11.5))
                    .foregroundColor(LuminaColors.textPrimary)
                Spacer()
                ZStack(alignment: isOn ? .trailing : .leading) {
                    Capsule()
                        .fill(isOn ? LuminaColors.accentChampagne.opacity(0.45) : Color.white.opacity(0.14))
                        .frame(width: 34, height: 18)
                    Circle()
                        .fill(isOn ? LuminaColors.accentChampagne : LuminaColors.textSecondary)
                        .frame(width: 14, height: 14)
                        .padding(2)
                }
            }
            .padding(.vertical, 2)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Floating Dock Popover Cards (Speed / Transpose / A-B Loop)
struct SpeedControlGlassCard: View {
    @EnvironmentObject var engine: IOSAudioEngine
    private let presets: [Double] = [0.5, 0.75, 1.0, 1.25, 1.5]

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("播放倍速").font(.system(size: 12, weight: .semibold)).foregroundColor(LuminaColors.textPrimary)
                Spacer()
                Text(String(format: "%.2fx", engine.playbackSpeed)).font(.system(size: 12, weight: .semibold)).foregroundColor(LuminaColors.accentPrimary)
            }
            GlassSlider(value: $engine.playbackSpeed, range: 0.25...2.0, accentColor: LuminaColors.accentPrimary)
            HStack(spacing: 6) {
                ForEach(presets, id: \.self) { sp in
                    let sel = abs(engine.playbackSpeed - sp) < 0.02
                    Button(action: { engine.playbackSpeed = sp }) {
                        Text(String(format: "%.2gx", sp))
                            .font(.system(size: 11))
                            .foregroundColor(sel ? LuminaColors.accentPrimary : LuminaColors.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .glassChip(cornerRadius: 8, active: sel, accent: LuminaColors.accentPrimary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(12)
        .frostedGlass(cornerRadius: 16, topAlpha: 0.75, bottomAlpha: 0.88)
    }
}

struct TransposeControlGlassCard: View {
    @EnvironmentObject var engine: IOSAudioEngine

    var body: some View {
        HStack(spacing: 10) {
            Text("移调 (半音)").font(.system(size: 12, weight: .semibold)).foregroundColor(LuminaColors.textPrimary)
            Spacer()
            Button(action: { engine.transposeSemitones = max(-12, engine.transposeSemitones - 1) }) {
                Image(systemName: "minus").font(.system(size: 12, weight: .bold))
                    .foregroundColor(LuminaColors.textPrimary)
                    .frame(width: 30, height: 28)
                    .glassChip(cornerRadius: 8)
            }.buttonStyle(.plain)

            Text(engine.transposeSemitones > 0 ? "+\(engine.transposeSemitones)" : "\(engine.transposeSemitones)")
                .font(.system(size: 13, weight: .bold).monospacedDigit())
                .foregroundColor(LuminaColors.accentLavender)
                .frame(width: 34)

            Button(action: { engine.transposeSemitones = min(12, engine.transposeSemitones + 1) }) {
                Image(systemName: "plus").font(.system(size: 12, weight: .bold))
                    .foregroundColor(LuminaColors.textPrimary)
                    .frame(width: 30, height: 28)
                    .glassChip(cornerRadius: 8)
            }.buttonStyle(.plain)

            Button(action: { engine.transposeSemitones = 0 }) {
                Text("归零").font(.system(size: 11)).foregroundColor(LuminaColors.accentChampagne)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .glassChip(cornerRadius: 8, active: engine.transposeSemitones != 0, accent: LuminaColors.accentChampagne)
            }.buttonStyle(.plain)
        }
        .padding(12)
        .frostedGlass(cornerRadius: 16, topAlpha: 0.75, bottomAlpha: 0.88)
    }
}

struct AbLoopGlassCard: View {
    @EnvironmentObject var engine: IOSAudioEngine
    var onOpenJump: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("A-B 区间循环").font(.system(size: 12, weight: .semibold)).foregroundColor(LuminaColors.textPrimary)
                Spacer()
                let aTxt = engine.abLoopStartSec.map { formatMidiTime($0) } ?? "--:--"
                let bTxt = engine.abLoopEndSec.map { formatMidiTime($0) } ?? "--:--"
                Text("A \(aTxt)  →  B \(bTxt)").font(.system(size: 11).monospacedDigit()).foregroundColor(LuminaColors.accentSage)
            }
            HStack(spacing: 6) {
                Button(action: { engine.abLoopStartSec = engine.positionSec }) {
                    Text("设 A 点").font(.system(size: 11)).foregroundColor(LuminaColors.accentPrimary)
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                        .glassChip(cornerRadius: 8, active: engine.abLoopStartSec != nil, accent: LuminaColors.accentPrimary)
                }.buttonStyle(.plain)

                Button(action: {
                    let a = engine.abLoopStartSec ?? 0
                    engine.abLoopEndSec = max(a + 0.5, engine.positionSec)
                    engine.abLoopEnabled = true
                }) {
                    Text("设 B 点").font(.system(size: 11)).foregroundColor(LuminaColors.accentChampagne)
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                        .glassChip(cornerRadius: 8, active: engine.abLoopEndSec != nil, accent: LuminaColors.accentChampagne)
                }.buttonStyle(.plain)

                Button(action: { engine.abLoopEnabled.toggle() }) {
                    Text(engine.abLoopEnabled ? "循环中" : "开启循环").font(.system(size: 11))
                        .foregroundColor(engine.abLoopEnabled ? LuminaColors.accentSage : LuminaColors.textSecondary)
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                        .glassChip(cornerRadius: 8, active: engine.abLoopEnabled, accent: LuminaColors.accentSage)
                }.buttonStyle(.plain)

                Button(action: {
                    engine.abLoopEnabled = false; engine.abLoopStartSec = nil; engine.abLoopEndSec = nil
                }) {
                    Text("清除").font(.system(size: 11)).foregroundColor(LuminaColors.accentRose)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .glassChip(cornerRadius: 8)
                }.buttonStyle(.plain)

                Button(action: onOpenJump) {
                    Text("跳转").font(.system(size: 11)).foregroundColor(LuminaColors.textPrimary)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .glassChip(cornerRadius: 8)
                }.buttonStyle(.plain)
            }
        }
        .padding(12)
        .frostedGlass(cornerRadius: 16, topAlpha: 0.75, bottomAlpha: 0.88)
    }
}

struct JumpToTimeModal: View {
    @EnvironmentObject var engine: IOSAudioEngine
    @Binding var isPresented: Bool
    @State private var minStr = "0"
    @State private var secStr = "0"

    var body: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea().onTapGesture { isPresented = false }
            VStack(spacing: 14) {
                Text("精准时间跳转")
                    .font(.headline)
                    .foregroundColor(LuminaColors.textPrimary)
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("分").font(.caption).foregroundColor(LuminaColors.textSecondary)
                        TextField("0", text: $minStr)
                            .keyboardType(.numberPad)
                            .padding(8)
                            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                            .foregroundColor(LuminaColors.textPrimary)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("秒").font(.caption).foregroundColor(LuminaColors.textSecondary)
                        TextField("0", text: $secStr)
                            .keyboardType(.numberPad)
                            .padding(8)
                            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                            .foregroundColor(LuminaColors.textPrimary)
                    }
                }
                HStack(spacing: 10) {
                    Button("取消") { isPresented = false }
                        .foregroundColor(LuminaColors.textSecondary)
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                        .glassChip(cornerRadius: 10)
                    Button("跳转") {
                        let m = Double(minStr) ?? 0
                        let s = Double(secStr) ?? 0
                        engine.seek(to: m * 60.0 + s)
                        isPresented = false
                    }
                    .foregroundColor(LuminaColors.accentChampagne)
                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                    .glassChip(cornerRadius: 10, active: true, accent: LuminaColors.accentChampagne)
                }
            }
            .padding(18)
            .frame(width: 280)
            .frostedGlass(cornerRadius: 20, topAlpha: 0.85, bottomAlpha: 0.94)
            .onAppear {
                let t = Int(engine.positionSec)
                minStr = "\(t / 60)"
                secStr = "\(t % 60)"
            }
        }
    }
}

struct LyricsOverlayView: View {
    @EnvironmentObject var engine: IOSAudioEngine

    var body: some View {
        let lines = engine.activeLyrics
        if engine.showLyrics, !lines.isEmpty {
            let now = engine.positionSec
            let activeIdx = lines.lastIndex(where: { $0.timeSec <= now }) ?? 0
            VStack(spacing: 3) {
                Text(lines[activeIdx].text)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(LuminaColors.textPrimary)
                    .shadow(color: .black.opacity(0.8), radius: 4)
                if activeIdx + 1 < lines.count {
                    Text(lines[activeIdx + 1].text)
                        .font(.system(size: 11.5))
                        .foregroundColor(LuminaColors.textSecondary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 7)
            .frostedGlass(cornerRadius: 14, topAlpha: 0.45, bottomAlpha: 0.62)
            .allowsHitTesting(false)
        }
    }
}

struct EmptyStageOverlay: View {
    var onPickMidi: () -> Void
    var onOpenSf2: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Text("LuminaMIDI ProMax")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(LuminaColors.textPrimary)
            Text("导入 MIDI 乐曲与 SF2 音色库，开启星陨 3D 演奏")
                .font(.system(size: 12))
                .foregroundColor(LuminaColors.textSecondary)
            HStack(spacing: 10) {
                Button(action: onPickMidi) {
                    Label("导入 MIDI", systemImage: "music.note")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(LuminaColors.accentChampagne)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .glassChip(cornerRadius: 12, active: true, accent: LuminaColors.accentChampagne)
                }.buttonStyle(.plain)

                Button(action: onOpenSf2) {
                    Label("SF2 音色库", systemImage: "square.stack.3d.up")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(LuminaColors.accentPrimary)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .glassChip(cornerRadius: 12, active: true, accent: LuminaColors.accentPrimary)
                }.buttonStyle(.plain)
            }
        }
        .padding(22)
        .frostedGlass(cornerRadius: 22, topAlpha: 0.68, bottomAlpha: 0.82)
    }
}
