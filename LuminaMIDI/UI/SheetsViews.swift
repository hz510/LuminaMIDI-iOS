import SwiftUI
import PhotosUI

struct MixerSheetView: View {
    @EnvironmentObject var engine: IOSAudioEngine
    let onPickAudio: () -> Void
    @State private var pickingTrackIndex: Int? = nil

    var body: some View {
        NavigationStack {
            List {
                Section("音频伴奏轨 (MP3 / WAV / M4A / FLAC)") {
                    HStack {
                        Text(engine.audioTrackName ?? "未导入音频")
                        Spacer()
                        Button("导入音频", action: onPickAudio).buttonStyle(.bordered)
                    }
                    if engine.audioTrackName != nil {
                        VStack(alignment: .leading) {
                            Text("音量：\(Int(engine.audioVolume * 100))%").font(.caption)
                            Slider(value: $engine.audioVolume, in: 0...3.0)
                        }
                        VStack(alignment: .leading) {
                            Text("相位对齐：\(Int(engine.audioOffsetSec * 1000)) ms").font(.caption)
                            Slider(value: $engine.audioOffsetSec, in: -5.0...5.0)
                        }
                        HStack {
                            Toggle("静音", isOn: $engine.audioMuted).onChange(of: engine.audioMuted) { _ in engine.syncMixer() }
                            Toggle("Solo", isOn: $engine.audioSolo).onChange(of: engine.audioSolo) { _ in engine.syncMixer() }
                        }
                    }
                }

                Section("MIDI 总调音轨 & 效果") {
                    VStack(alignment: .leading) {
                        Text("MIDI 总音量：\(Int(engine.midiMasterVolume * 100))%").font(.caption)
                        Slider(value: $engine.midiMasterVolume, in: 0...3.0)
                            .onChange(of: engine.midiMasterVolume) { _ in engine.syncMixer() }
                    }
                    VStack(alignment: .leading) {
                        Text("空间混响：\(Int(engine.reverbWet * 100))%").font(.caption)
                        Slider(value: $engine.reverbWet, in: 0...1.0)
                            .onChange(of: engine.reverbWet) { v in engine.updateReverb(v) }
                    }
                    HStack {
                        Toggle("总静音", isOn: $engine.midiMasterMuted).onChange(of: engine.midiMasterMuted) { _ in engine.syncMixer() }
                        Toggle("总 Solo", isOn: $engine.midiMasterSolo).onChange(of: engine.midiMasterSolo) { _ in engine.syncMixer() }
                    }
                }

                Section("MIDI 分轨 (\(engine.tracks.count))") {
                    ForEach($engine.tracks) { $tr in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Circle().fill(tr.color).frame(width: 10, height: 10)
                                Text(tr.name).font(.subheadline.bold()).lineLimit(1)
                                Spacer()
                                Button(GmInstruments.name(for: tr.program, isPercussion: tr.isPercussion)) {
                                    pickingTrackIndex = tr.id
                                }
                                .font(.caption2)
                                .buttonStyle(.bordered)
                            }
                            HStack(spacing: 12) {
                                Text("\(Int(tr.volume * 100))%").font(.caption2).frame(width: 38, alignment: .leading)
                                Slider(value: $tr.volume, in: 0...3.0)
                                    .onChange(of: tr.volume) { _ in engine.syncMixer() }
                            }
                            HStack {
                                Toggle("可见", isOn: $tr.visible).font(.caption)
                                Toggle("静音", isOn: $tr.muted).font(.caption).onChange(of: tr.muted) { _ in engine.syncMixer() }
                                Toggle("Solo", isOn: $tr.solo).font(.caption).onChange(of: tr.solo) { _ in engine.syncMixer() }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationTitle("专业多轨调音台")
            .sheet(isPresented: Binding(get: { pickingTrackIndex != nil }, set: { if !$0 { pickingTrackIndex = nil } })) {
                if let idx = pickingTrackIndex {
                    InstrumentPickerSheet(trackIndex: idx) { prog in
                        engine.setTrackProgram(trackIndex: idx, program: prog)
                        pickingTrackIndex = nil
                    }
                }
            }
        }
    }
}

struct InstrumentPickerSheet: View {
    let trackIndex: Int
    let onSelect: (Int) -> Void
    @State private var searchText = ""

    var body: some View {
        NavigationStack {
            List {
                ForEach(0..<128, id: \.self) { i in
                    let name = GmInstruments.names[i]
                    if searchText.isEmpty || name.localizedCaseInsensitiveContains(searchText) {
                        Button("\(i + 1). \(name)") { onSelect(i) }
                    }
                }
            }
            .searchable(text: $searchText, prompt: "搜索 GM 乐器音色...")
            .navigationTitle("选择音轨乐器")
        }
    }
}

struct SoundFontSheetView: View {
    @EnvironmentObject var engine: IOSAudioEngine
    let onImportSf2: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section("当前激活音色库") {
                    HStack {
                        Text(engine.sf2Name).font(.headline)
                        Spacer()
                        Button("导入 SF2", action: onImportSf2).buttonStyle(.borderedProminent)
                    }
                }
                Section("已加载音色库 (\(engine.soundFonts.count))") {
                    if engine.soundFonts.isEmpty {
                        Text("尚未导入 .sf2 文件，点击右上角「导入 SF2」从 iPad/iPhone「文件」中选择。").font(.caption).foregroundColor(.secondary)
                    } else {
                        ForEach(engine.soundFonts) { sf in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(sf.name).font(.subheadline.bold())
                                    Text(String(format: "%.1f MB", sf.sizeMB)).font(.caption).foregroundColor(.secondary)
                                }
                                Spacer()
                                if sf.id == engine.activeSfId {
                                    Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
                                } else {
                                    Button("启用") { engine.selectSoundFont(sf) }.buttonStyle(.bordered)
                                }
                            }
                        }
                        .onDelete { idxs in
                            let toRemove = idxs.compactMap { engine.soundFonts.indices.contains($0) ? engine.soundFonts[$0] : nil }
                            for sf in toRemove { engine.removeSoundFont(sf) }
                        }
                    }
                }
            }
            .navigationTitle("SF2 音色库管理")
        }
    }
}

struct PlaylistSheetView: View {
    @EnvironmentObject var engine: IOSAudioEngine
    let onImportMidi: () -> Void
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button("从「文件」导入新 MIDI", action: onImportMidi)
                }
                Section("最近播放与收藏 (\(engine.playlist.count))") {
                    ForEach(engine.playlist) { item in
                        HStack {
                            Button(action: {
                                engine.openPlaylistEntry(item)
                                dismiss()
                            }) {
                                VStack(alignment: .leading) {
                                    Text(item.title).font(.subheadline.bold())
                                    Text(item.fileName).font(.caption2).foregroundColor(.secondary)
                                }
                            }
                            Spacer()
                            Button(action: { engine.toggleFavorite(item) }) {
                                Image(systemName: item.isFavorite ? "star.fill" : "star")
                                    .foregroundColor(item.isFavorite ? .yellow : .gray)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .navigationTitle("曲库与收藏")
        }
    }
}

struct SettingsSheetView: View {
    @EnvironmentObject var engine: IOSAudioEngine
    let onImportLyrics: () -> Void
    @State private var selectedPhoto: PhotosPickerItem? = nil

    var body: some View {
        NavigationStack {
            Form {
                Section("视觉风格与 3D 视角") {
                    Picker("音符样式", selection: $engine.noteStyle) {
                        ForEach(NoteBarStyle.allCases) { s in Text(s.rawValue).tag(s) }
                    }
                    Picker("界面主题", selection: $engine.themeMode) {
                        ForEach(AppThemeMode.allCases) { t in Text(t.rawValue).tag(t) }
                    }
                    Toggle("启用 3D 透视相机（画布滑动旋转）", isOn: $engine.enable3D)
                    if engine.enable3D {
                        VStack(alignment: .leading) {
                            Text("俯仰角：\(Int(engine.cameraTilt * 100))%").font(.caption)
                            Slider(value: $engine.cameraTilt, in: 0.05...0.85)
                        }
                        VStack(alignment: .leading) {
                            Text("水平偏航：\(Int(engine.cameraYaw * 100))%").font(.caption)
                            Slider(value: $engine.cameraYaw, in: -0.5...0.5)
                        }
                    }
                    VStack(alignment: .leading) {
                        Text("下落时间窗：\(String(format: "%.1f", engine.lookaheadSec)) 秒").font(.caption)
                        Slider(value: $engine.lookaheadSec, in: 2.0...10.0)
                    }
                }

                Section("叠加模块开关") {
                    Toggle("显示 88 键钢琴键盘", isOn: $engine.showKeyboard)
                    Toggle("显示实时频谱", isOn: $engine.showSpectrum)
                    Toggle("显示实时五线谱", isOn: $engine.showStaff)
                    Toggle("显示虚拟吉他 / 贝斯 / 架子鼓", isOn: $engine.showVirtualInstruments)
                    Toggle("显示同步歌词", isOn: $engine.showLyrics)
                    Button("导入 LRC 歌词文件", action: onImportLyrics)
                }

                Section("自定义背景图片（支持无裁剪缩放）") {
                    PhotosPicker("从相册选择背景图", selection: $selectedPhoto, matching: .images)
                        .onChange(of: selectedPhoto) { item in
                            Task {
                                if let data = try? await item?.loadTransferable(type: Data.self),
                                   let img = UIImage(data: data) {
                                    await MainActor.run { engine.backgroundImage = img }
                                }
                            }
                        }
                    if engine.backgroundImage != nil {
                        VStack(alignment: .leading) {
                            Text("缩放比例：\(String(format: "%.2fx", engine.bgScale))").font(.caption)
                            Slider(value: $engine.bgScale, in: 0.4...2.5)
                        }
                        VStack(alignment: .leading) {
                            Text("不透明度：\(Int(engine.bgOpacity * 100))%").font(.caption)
                            Slider(value: $engine.bgOpacity, in: 0.1...1.0)
                        }
                        VStack(alignment: .leading) {
                            Text("高斯模糊：\(Int(engine.bgBlur))").font(.caption)
                            Slider(value: $engine.bgBlur, in: 0...20)
                        }
                        Button("清除背景图", role: .destructive) { engine.backgroundImage = nil }
                    }
                }

                Section("演奏控制（变速 / 移调 / A-B 循环）") {
                    VStack(alignment: .leading) {
                        Text("播放倍速：\(String(format: "%.2fx", engine.playbackSpeed))").font(.caption)
                        Slider(value: $engine.playbackSpeed, in: 0.25...2.0, step: 0.05)
                    }
                    Stepper("移调：\(engine.transposeSemitones > 0 ? "+" : "")\(engine.transposeSemitones) 半音", value: $engine.transposeSemitones, in: -12...12)
                    Toggle("启用 A-B 区间循环", isOn: $engine.loopEnabled)
                    if engine.loopEnabled {
                        HStack {
                            Button("设当前为 A 点") { engine.loopStartSec = engine.positionSec }.buttonStyle(.bordered)
                            Spacer()
                            Button("设当前为 B 点") { engine.loopEndSec = max(engine.loopStartSec + 1.0, engine.positionSec) }.buttonStyle(.bordered)
                        }
                    }
                }
            }
            .navigationTitle("外观与专业设置")
        }
    }
}
