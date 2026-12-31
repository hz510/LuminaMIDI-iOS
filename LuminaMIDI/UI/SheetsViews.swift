import SwiftUI
import PhotosUI

// MARK: - 1. Professional Track Mixer Sheet (Audio Backing + MIDI Master + Per-Track SF2 Merging)
struct TrackMixerSheetView: View {
    @EnvironmentObject var engine: IOSAudioEngine
    var onPickAudio: () -> Void
    @Environment(\.dismiss) var dismiss
    @State private var pickingTrackIndex: Int? = nil

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    // 1. Audio Backing Track Card (MP3 / WAV / M4A / FLAC)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Image(systemName: "waveform.path.ecg")
                                .foregroundColor(LuminaColors.accentChampagne)
                            Text("音频伴奏轨道 (MP3 / WAV / FLAC)")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(LuminaColors.textPrimary)
                            Spacer()
                            Button(action: onPickAudio) {
                                Text(engine.audioTrackName == nil ? "导入音频" : "更换")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundColor(LuminaColors.accentChampagne)
                                    .padding(.horizontal, 10).padding(.vertical, 5)
                                    .glassChip(cornerRadius: 8, active: true, accent: LuminaColors.accentChampagne)
                            }.buttonStyle(.plain)
                            if engine.audioTrackName != nil {
                                Button(action: { engine.clearAudioTrack() }) {
                                    Image(systemName: "trash").font(.system(size: 12))
                                        .foregroundColor(LuminaColors.accentRose)
                                        .padding(6).glassChip(cornerRadius: 8)
                                }.buttonStyle(.plain)
                            }
                        }

                        if let aName = engine.audioTrackName {
                            HStack {
                                Text(aName).font(.system(size: 12, weight: .medium)).foregroundColor(LuminaColors.textPrimary).lineLimit(1)
                                Spacer()
                                MixerMSButtons(
                                    muted: $engine.audioMuted,
                                    solo: $engine.audioSolo,
                                    onChange: { engine.syncMixer() }
                                )
                            }

                            // Audio Level Meter
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.white.opacity(0.08))
                                    Capsule()
                                        .fill(LinearGradient(colors: [LuminaColors.accentSage, LuminaColors.accentChampagne], startPoint: .leading, endPoint: .trailing))
                                        .frame(width: g.size.width * CGFloat(min(1.0, engine.audioMeter)))
                                }
                            }.frame(height: 4)

                            // Audio Volume 0-300%
                            VStack(spacing: 2) {
                                HStack {
                                    Text("音频音量").font(.system(size: 11)).foregroundColor(LuminaColors.textSecondary)
                                    Spacer()
                                    Text("\(Int(engine.audioVolume * 100))%").font(.system(size: 11).monospacedDigit()).foregroundColor(LuminaColors.accentChampagne)
                                }
                                GlassSlider(
                                    value: Binding(get: { Double(engine.audioVolume) }, set: { engine.audioVolume = Float($0) }),
                                    range: 0...3.0,
                                    accentColor: LuminaColors.accentChampagne
                                )
                            }

                            // Audio Phase Delay Offset (-5.0s .. +5.0s) + Nudge buttons
                            VStack(spacing: 4) {
                                HStack {
                                    Text("音频相位延迟").font(.system(size: 11)).foregroundColor(LuminaColors.textSecondary)
                                    Spacer()
                                    Text(String(format: "%+.0f ms", engine.audioOffsetSec * 1000.0))
                                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                        .foregroundColor(LuminaColors.accentPrimary)
                                }
                                GlassSlider(value: $engine.audioOffsetSec, range: -5.0...5.0, accentColor: LuminaColors.accentPrimary)
                                HStack(spacing: 6) {
                                    ForEach([-100, -10, 0, 10, 100], id: \.self) { ms in
                                        Button(action: {
                                            if ms == 0 { engine.audioOffsetSec = 0 }
                                            else { engine.audioOffsetSec = max(-5.0, min(5.0, engine.audioOffsetSec + Double(ms) / 1000.0)) }
                                        }) {
                                            Text(ms == 0 ? "归零" : (ms > 0 ? "+\(ms)ms" : "\(ms)ms"))
                                                .font(.system(size: 10.5))
                                                .foregroundColor(LuminaColors.textSecondary)
                                                .frame(maxWidth: .infinity)
                                                .padding(.vertical, 5)
                                                .glassChip(cornerRadius: 7)
                                        }.buttonStyle(.plain)
                                    }
                                }
                            }
                        } else {
                            Text("可叠加原曲 MP3/WAV/FLAC 与 MIDI 同步播放，并精确校准相位毫秒延迟（按曲目自动记忆）。")
                                .font(.system(size: 11))
                                .foregroundColor(LuminaColors.textMuted)
                        }
                    }
                    .padding(14)
                    .frostedGlass(cornerRadius: 16)

                    // 2. MIDI Master Bus Card
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Image(systemName: "pianokeys").foregroundColor(LuminaColors.accentPrimary)
                            Text("MIDI 总调音轨").font(.system(size: 13, weight: .semibold)).foregroundColor(LuminaColors.textPrimary)
                            Spacer()
                            MixerMSButtons(
                                muted: $engine.midiMasterMuted,
                                solo: $engine.midiMasterSolo,
                                onChange: { engine.syncMixer() }
                            )
                        }
                        HStack {
                            Text("总音量 \(Int(engine.midiMasterVolume * 100))%").font(.system(size: 11)).foregroundColor(LuminaColors.textSecondary)
                            Spacer()
                        }
                        GlassSlider(
                            value: Binding(get: { Double(engine.midiMasterVolume) }, set: { engine.midiMasterVolume = Float($0) }),
                            range: 0...3.0,
                            accentColor: LuminaColors.accentPrimary
                        )
                    }
                    .padding(14)
                    .frostedGlass(cornerRadius: 16)

                    // 3. Individual MIDI Tracks (with Multi-SF2 Instrument Merging!)
                    HStack {
                        Text("MIDI 分轨 (\(engine.tracks.count)) · 点击音色可拼合不同 SF2")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(LuminaColors.textSecondary)
                        Spacer()
                        Button("全部重置") { engine.resetAllMixerTracks() }
                            .font(.system(size: 11.5))
                            .foregroundColor(LuminaColors.accentRose)
                    }
                    .padding(.horizontal, 4)

                    ForEach($engine.tracks) { $tr in
                        let meter = engine.channelMeters.indices.contains(tr.virtualChannel) ? engine.channelMeters[tr.virtualChannel] : 0
                        VStack(alignment: .leading, spacing: 7) {
                            HStack(spacing: 8) {
                                Circle().fill(tr.color).frame(width: 10, height: 10)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(tr.name)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(LuminaColors.textPrimary)
                                        .lineLimit(1)
                                    Text("\(tr.sfName) · \(tr.instrumentName)")
                                        .font(.system(size: 10.5))
                                        .foregroundColor(LuminaColors.accentChampagne.opacity(0.9))
                                        .lineLimit(1)
                                }
                                Spacer()
                                Button(action: { pickingTrackIndex = tr.id }) {
                                    Text("换音色/SF2")
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundColor(LuminaColors.accentChampagne)
                                        .padding(.horizontal, 8).padding(.vertical, 5)
                                        .glassChip(cornerRadius: 8, active: tr.sfId > 0, accent: LuminaColors.accentChampagne)
                                }.buttonStyle(.plain)
                            }

                            // Track live meter
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.white.opacity(0.07))
                                    Capsule().fill(tr.color.opacity(0.85))
                                        .frame(width: g.size.width * CGFloat(min(1.0, meter)))
                                }
                            }.frame(height: 3.5)

                            HStack(spacing: 8) {
                                Text("\(Int(tr.volume * 100))%")
                                    .font(.system(size: 10.5).monospacedDigit())
                                    .foregroundColor(LuminaColors.textSecondary)
                                    .frame(width: 36, alignment: .leading)
                                GlassSlider(
                                    value: Binding(
                                        get: { Double(tr.volume) },
                                        set: { tr.volume = Float($0); engine.syncMixer() }
                                    ),
                                    range: 0...3.0,
                                    accentColor: tr.color
                                )
                                Button(action: { tr.visible.toggle() }) {
                                    Image(systemName: tr.visible ? "eye.fill" : "eye.slash")
                                        .font(.system(size: 12))
                                        .foregroundColor(tr.visible ? LuminaColors.accentPrimary : LuminaColors.textMuted)
                                        .frame(width: 28, height: 28)
                                        .glassChip(cornerRadius: 8, active: tr.visible, accent: LuminaColors.accentPrimary)
                                }.buttonStyle(.plain)
                                MixerMSButtons(muted: $tr.muted, solo: $tr.solo, onChange: { engine.syncMixer() })
                            }
                        }
                        .padding(12)
                        .frostedGlass(cornerRadius: 15, topAlpha: 0.50, bottomAlpha: 0.68)
                    }
                }
                .padding(14)
            }
            .background(LuminaColors.bgDeep.ignoresSafeArea())
            .navigationTitle("专业多轨调音台")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }.foregroundColor(LuminaColors.accentChampagne)
                }
            }
            .sheet(isPresented: Binding(get: { pickingTrackIndex != nil }, set: { if !$0 { pickingTrackIndex = nil } })) {
                if let idx = pickingTrackIndex, engine.tracks.indices.contains(idx) {
                    InstrumentPickerSheet(track: engine.tracks[idx]) { sfId, sfName, bank, prog, instName in
                        engine.assignTrackInstrument(trackIndex: idx, sfId: sfId, sfName: sfName, bank: bank, program: prog, instrumentName: instName)
                        pickingTrackIndex = nil
                    }
                    .environmentObject(engine)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

struct MixerMSButtons: View {
    @Binding var muted: Bool
    @Binding var solo: Bool
    var onChange: () -> Void

    var body: some View {
        HStack(spacing: 5) {
            Button(action: { muted.toggle(); onChange() }) {
                Text("M").font(.system(size: 11, weight: .bold))
                    .foregroundColor(muted ? LuminaColors.accentRose : LuminaColors.textSecondary)
                    .frame(width: 28, height: 28)
                    .glassChip(cornerRadius: 8, active: muted, accent: LuminaColors.accentRose)
            }.buttonStyle(.plain)

            Button(action: { solo.toggle(); onChange() }) {
                Text("S").font(.system(size: 11, weight: .bold))
                    .foregroundColor(solo ? LuminaColors.accentSage : LuminaColors.textSecondary)
                    .frame(width: 28, height: 28)
                    .glassChip(cornerRadius: 8, active: solo, accent: LuminaColors.accentSage)
            }.buttonStyle(.plain)
        }
    }
}

// MARK: - 2. Multi-SF2 Instrument & Preset Picker (True SF2 Merging!)
struct InstrumentPickerSheet: View {
    @EnvironmentObject var engine: IOSAudioEngine
    let track: MidiTrackInfo
    let onSelect: (Int32, String, Int, Int, String) -> Void
    @Environment(\.dismiss) var dismiss

    @State private var selectedSfId: Int32 = -1
    @State private var searchText = ""

    var body: some View {
        let activeBank = engine.soundFonts.first(where: { $0.id == (selectedSfId > 0 ? selectedSfId : engine.defaultSfId) })
        let bankLabel = selectedSfId > 0 ? (engine.soundFonts.first(where: { $0.id == selectedSfId })?.name ?? "SF2") : "默认音色库"

        NavigationStack {
            VStack(spacing: 0) {
                // SF2 Bank Selector Bar (Multi-SF2 Merging!)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Button(action: { selectedSfId = -1 }) {
                            Text("跟随默认音色库")
                                .font(.system(size: 12, weight: selectedSfId == -1 ? .semibold : .regular))
                                .foregroundColor(selectedSfId == -1 ? LuminaColors.accentChampagne : LuminaColors.textSecondary)
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .glassChip(cornerRadius: 10, active: selectedSfId == -1, accent: LuminaColors.accentChampagne)
                        }.buttonStyle(.plain)

                        ForEach(engine.soundFonts) { sf in
                            let sel = (selectedSfId == sf.id)
                            Button(action: { selectedSfId = sf.id }) {
                                Text(sf.name)
                                    .font(.system(size: 12, weight: sel ? .semibold : .regular))
                                    .foregroundColor(sel ? LuminaColors.accentPrimary : LuminaColors.textSecondary)
                                    .padding(.horizontal, 12).padding(.vertical, 7)
                                    .glassChip(cornerRadius: 10, active: sel, accent: LuminaColors.accentPrimary)
                            }.buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
                .background(LuminaColors.bgMid)

                List {
                    if let bank = activeBank, !bank.presets.isEmpty {
                        Section("该 SF2 实测音色表 (\(bank.presets.count) 个预设)") {
                            ForEach(bank.presets.filter {
                                searchText.isEmpty ||
                                $0.name.localizedCaseInsensitiveContains(searchText) ||
                                "\($0.bank):\($0.program)".contains(searchText)
                            }) { preset in
                                Button(action: {
                                    onSelect(selectedSfId, bankLabel, preset.bank, preset.program, preset.name)
                                }) {
                                    HStack {
                                        Text(String(format: "B%03d:P%03d", preset.bank, preset.program))
                                            .font(.caption.monospacedDigit())
                                            .foregroundColor(LuminaColors.accentChampagne)
                                        Text(preset.name)
                                            .font(.subheadline)
                                            .foregroundColor(LuminaColors.textPrimary)
                                    }
                                }
                            }
                        }
                    } else {
                        Section("标准 128 GM 乐器音色") {
                            ForEach(0..<128, id: \.self) { i in
                                let nm = GmInstruments.names[i]
                                if searchText.isEmpty || nm.localizedCaseInsensitiveContains(searchText) {
                                    Button(action: {
                                        onSelect(selectedSfId, bankLabel, track.isPercussion ? 128 : 0, i, nm)
                                    }) {
                                        Text("\(i + 1). \(nm)").foregroundColor(LuminaColors.textPrimary)
                                    }
                                }
                            }
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                .background(LuminaColors.bgDeep)
            }
            .searchable(text: $searchText, prompt: "搜索音色或 Bank:Program...")
            .navigationTitle("音色与 SF2 拼合 · \(track.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("关闭") { dismiss() }.foregroundColor(LuminaColors.textSecondary)
                }
            }
            .onAppear { selectedSfId = track.sfId }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - 3. Multi-SF2 SoundFont Manager Sheet
struct SoundFontSheetView: View {
    @EnvironmentObject var engine: IOSAudioEngine
    var onImportSf2: () -> Void
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    // Header & Import Button
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("默认全局音色库").font(.caption).foregroundColor(LuminaColors.textSecondary)
                                Text(engine.sf2Name).font(.headline).foregroundColor(LuminaColors.accentChampagne)
                            }
                            Spacer()
                            Button(action: onImportSf2) {
                                Label("导入 SF2", systemImage: "plus")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundColor(LuminaColors.accentChampagne)
                                    .padding(.horizontal, 12).padding(.vertical, 8)
                                    .glassChip(cornerRadius: 10, active: true, accent: LuminaColors.accentChampagne)
                            }.buttonStyle(.plain)
                        }
                        Text("支持同时加载多个 .sf2 音色库（重启自动恢复）；可在调音台为每条轨道指定不同的 SF2 实现音源拼合。")
                            .font(.system(size: 11))
                            .foregroundColor(LuminaColors.textMuted)
                    }
                    .padding(14)
                    .frostedGlass(cornerRadius: 16)

                    // Master Gain & Reverb Controls
                    VStack(alignment: .leading, spacing: 10) {
                        VStack(spacing: 2) {
                            HStack {
                                Text("合成器主增益").font(.system(size: 12)).foregroundColor(LuminaColors.textPrimary)
                                Spacer()
                                Text("\(Int(engine.masterGain * 100))%").font(.system(size: 12).monospacedDigit()).foregroundColor(LuminaColors.accentChampagne)
                            }
                            GlassSlider(
                                value: Binding(get: { Double(engine.masterGain) }, set: { engine.masterGain = Float($0) }),
                                range: 0...3.0,
                                accentColor: LuminaColors.accentChampagne
                            )
                        }
                        VStack(spacing: 2) {
                            HStack {
                                Text("音乐厅空间混响").font(.system(size: 12)).foregroundColor(LuminaColors.textPrimary)
                                Spacer()
                                Text("\(Int(engine.reverbWet * 100))%").font(.system(size: 12).monospacedDigit()).foregroundColor(LuminaColors.accentPrimary)
                            }
                            GlassSlider(
                                value: Binding(get: { Double(engine.reverbWet) }, set: { engine.reverbWet = Float($0) }),
                                range: 0...0.85,
                                accentColor: LuminaColors.accentPrimary
                            )
                        }
                    }
                    .padding(14)
                    .frostedGlass(cornerRadius: 16)

                    // Loaded SF2 Banks
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("已并行加载的 SF2 (\(engine.soundFonts.count))")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundColor(LuminaColors.textSecondary)
                            Spacer()
                            if engine.defaultSfId > 0 {
                                Button("切回内置合成器") { engine.useBuiltInSynth() }
                                    .font(.system(size: 11))
                                    .foregroundColor(LuminaColors.textMuted)
                            }
                        }

                        if engine.soundFonts.isEmpty {
                            Text("暂无已加载的 .sf2 文件，点击右上角「导入 SF2」从「文件」中选择。")
                                .font(.system(size: 12))
                                .foregroundColor(LuminaColors.textMuted)
                                .padding(.vertical, 12)
                        } else {
                            ForEach(engine.soundFonts) { sf in
                                let isDef = (sf.id == engine.defaultSfId)
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(sf.name).font(.system(size: 13.5, weight: .semibold)).foregroundColor(LuminaColors.textPrimary)
                                        Text(String(format: "%.1f MB · %d 个预设", sf.sizeMB, sf.presets.count))
                                            .font(.system(size: 11))
                                            .foregroundColor(LuminaColors.textSecondary)
                                    }
                                    Spacer()
                                    if isDef {
                                        Text("默认")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundColor(LuminaColors.accentSage)
                                            .padding(.horizontal, 10).padding(.vertical, 5)
                                            .glassChip(cornerRadius: 8, active: true, accent: LuminaColors.accentSage)
                                    } else {
                                        Button("设为默认") { engine.setDefaultSoundFont(sf) }
                                            .font(.system(size: 11))
                                            .foregroundColor(LuminaColors.accentChampagne)
                                            .padding(.horizontal, 10).padding(.vertical, 5)
                                            .glassChip(cornerRadius: 8, active: false)
                                    }
                                    Button(action: { engine.unloadSoundFont(sf) }) {
                                        Image(systemName: "trash").font(.system(size: 12))
                                            .foregroundColor(LuminaColors.accentRose)
                                            .padding(7).glassChip(cornerRadius: 8)
                                    }.buttonStyle(.plain)
                                }
                                .padding(12)
                                .frostedGlass(cornerRadius: 14, topAlpha: 0.48, bottomAlpha: 0.65)
                            }
                        }
                    }
                }
                .padding(14)
            }
            .background(LuminaColors.bgDeep.ignoresSafeArea())
            .navigationTitle("多 SF2 音色库管理")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }.foregroundColor(LuminaColors.accentChampagne)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - 4. Playlist & Favorites Sheet
struct PlaylistSheetView: View {
    @EnvironmentObject var engine: IOSAudioEngine
    var onImportMidi: () -> Void
    @Environment(\.dismiss) var dismiss
    @State private var showFavoritesOnly = false

    var body: some View {
        let items = showFavoritesOnly ? engine.playlist.filter { $0.isFavorite } : engine.playlist

        NavigationStack {
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    Button(action: { showFavoritesOnly = false }) {
                        Text("全部曲库 (\(engine.playlist.count))")
                            .font(.system(size: 12.5, weight: !showFavoritesOnly ? .semibold : .regular))
                            .foregroundColor(!showFavoritesOnly ? LuminaColors.accentChampagne : LuminaColors.textSecondary)
                            .frame(maxWidth: .infinity).padding(.vertical, 8)
                            .glassChip(cornerRadius: 10, active: !showFavoritesOnly, accent: LuminaColors.accentChampagne)
                    }.buttonStyle(.plain)

                    Button(action: { showFavoritesOnly = true }) {
                        Text("我的收藏 ★ (\(engine.playlist.filter { $0.isFavorite }.count))")
                            .font(.system(size: 12.5, weight: showFavoritesOnly ? .semibold : .regular))
                            .foregroundColor(showFavoritesOnly ? LuminaColors.accentChampagne : LuminaColors.textSecondary)
                            .frame(maxWidth: .infinity).padding(.vertical, 8)
                            .glassChip(cornerRadius: 10, active: showFavoritesOnly, accent: LuminaColors.accentChampagne)
                    }.buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)

                List {
                    ForEach(items) { item in
                        let isCur = (item.fileName == engine.currentFileName)
                        HStack(spacing: 10) {
                            Button(action: {
                                engine.openPlaylistEntry(item)
                                dismiss()
                            }) {
                                HStack(spacing: 8) {
                                    Image(systemName: isCur ? "waveform" : "music.note")
                                        .foregroundColor(isCur ? LuminaColors.accentChampagne : LuminaColors.textSecondary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title)
                                            .font(.system(size: 14, weight: isCur ? .semibold : .regular))
                                            .foregroundColor(isCur ? LuminaColors.accentChampagne : LuminaColors.textPrimary)
                                        Text(item.fileName)
                                            .font(.caption2)
                                            .foregroundColor(LuminaColors.textMuted)
                                    }
                                    Spacer()
                                }
                            }
                            .buttonStyle(.plain)

                            Button(action: { engine.toggleFavorite(item) }) {
                                Image(systemName: item.isFavorite ? "star.fill" : "star")
                                    .foregroundColor(item.isFavorite ? LuminaColors.accentChampagne : LuminaColors.textMuted)
                            }
                            .buttonStyle(.plain)
                        }
                        .listRowBackground(LuminaColors.bgMid)
                    }
                    .onDelete { idxs in
                        let targets = idxs.compactMap { items.indices.contains($0) ? items[$0] : nil }
                        for t in targets { engine.removePlaylistEntry(t) }
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .background(LuminaColors.bgDeep.ignoresSafeArea())
            .navigationTitle("MIDI 曲库与收藏")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(action: onImportMidi) {
                        Label("导入 MIDI", systemImage: "plus").foregroundColor(LuminaColors.accentChampagne)
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }.foregroundColor(LuminaColors.textSecondary)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - 5. Interactive Background Image Scale / Pan / Dim Editor Sheet
struct BackgroundImageEditorSheet: View {
    @EnvironmentObject var engine: IOSAudioEngine
    @Environment(\.dismiss) var dismiss
    @State private var selectedPhoto: PhotosPickerItem? = nil
    @State private var dragStartX: CGFloat = 0
    @State private var dragStartY: CGFloat = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                GeometryReader { geo in
                    ZStack {
                        Color.black
                        if let img = engine.backgroundImage {
                            Image(uiImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .scaleEffect(engine.bgScale)
                                .offset(x: engine.bgOffsetX * geo.size.width * 0.5, y: engine.bgOffsetY * geo.size.height * 0.5)
                                .frame(width: geo.size.width, height: geo.size.height)
                                .clipped()
                                .overlay(Color.black.opacity(engine.bgDimAlpha))
                        } else {
                            Text("请选择背景图片").foregroundColor(LuminaColors.textMuted)
                        }
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(LuminaColors.accentChampagne.opacity(0.6), lineWidth: 1.2)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .gesture(
                        DragGesture()
                            .onChanged { v in
                                engine.bgOffsetX = max(-2.0, min(2.0, dragStartX + v.translation.width / max(1, geo.size.width * 0.5)))
                                engine.bgOffsetY = max(-2.0, min(2.0, dragStartY + v.translation.height / max(1, geo.size.height * 0.5)))
                            }
                            .onEnded { _ in
                                dragStartX = engine.bgOffsetX
                                dragStartY = engine.bgOffsetY
                            }
                    )
                    .simultaneousGesture(
                        MagnificationGesture().onChanged { s in
                            engine.bgScale = max(0.25, min(4.0, s))
                        }
                    )
                }
                .frame(maxHeight: 340)
                .padding(.horizontal, 16)

                VStack(spacing: 10) {
                    VStack(spacing: 2) {
                        HStack {
                            Text("缩放比例（支持缩小完整显示）").font(.caption).foregroundColor(LuminaColors.textSecondary)
                            Spacer()
                            Text(String(format: "%.2fx", engine.bgScale)).font(.caption).foregroundColor(LuminaColors.accentChampagne)
                        }
                        GlassSlider(
                            value: Binding(get: { Double(engine.bgScale) }, set: { engine.bgScale = CGFloat($0) }),
                            range: 0.25...4.0,
                            accentColor: LuminaColors.accentChampagne
                        )
                    }
                    VStack(spacing: 2) {
                        HStack {
                            Text("背景暗化遮罩（保证音符清晰）").font(.caption).foregroundColor(LuminaColors.textSecondary)
                            Spacer()
                            Text("\(Int(engine.bgDimAlpha * 100))%").font(.caption).foregroundColor(LuminaColors.accentPrimary)
                        }
                        GlassSlider(value: $engine.bgDimAlpha, range: 0.0...0.85, accentColor: LuminaColors.accentPrimary)
                    }
                    HStack(spacing: 10) {
                        PhotosPicker("重新选图", selection: $selectedPhoto, matching: .images)
                            .foregroundColor(LuminaColors.accentChampagne)
                            .frame(maxWidth: .infinity).padding(.vertical, 8)
                            .glassChip(cornerRadius: 10, active: true, accent: LuminaColors.accentChampagne)
                            .onChange(of: selectedPhoto) { item in
                                Task {
                                    if let data = try? await item?.loadTransferable(type: Data.self),
                                       let img = UIImage(data: data) {
                                        await MainActor.run {
                                            engine.backgroundImage = img
                                            engine.resetBackgroundTransform()
                                        }
                                    }
                                }
                            }

                        Button("重置位置") {
                            engine.resetBackgroundTransform()
                            dragStartX = 0; dragStartY = 0
                        }
                        .foregroundColor(LuminaColors.textPrimary)
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                        .glassChip(cornerRadius: 10)
                    }
                }
                .padding(14)
                .frostedGlass(cornerRadius: 18)
                .padding(.horizontal, 16)
            }
            .padding(.vertical, 12)
            .background(LuminaColors.bgDeep.ignoresSafeArea())
            .navigationTitle("背景图缩放与构图")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }.foregroundColor(LuminaColors.accentChampagne)
                }
            }
            .onAppear {
                dragStartX = engine.bgOffsetX
                dragStartY = engine.bgOffsetY
            }
        }
        .preferredColorScheme(.dark)
    }
}
