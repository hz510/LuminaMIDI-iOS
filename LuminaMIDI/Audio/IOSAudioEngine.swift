import Foundation
import AVFoundation
import Combine
import SwiftUI
import UIKit

final class IOSAudioEngine: ObservableObject {
    static let sampleRate: Double = 44100.0
    static let liveBassCh: Int32 = 28
    static let livePianoCh: Int32 = 29
    static let liveGuitarCh: Int32 = 30
    static let liveDrumCh: Int32 = 31

    private let synth = LuminaSynthBridge.shared()
    private let avEngine = AVAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private let lock = NSLock()
    private let defaults = UserDefaults.standard

    // Thread-safe Real-Time Audio State
    private var rtPlaying: Bool = false
    private var rtPositionSec: Double = 0.0
    private var rtDurationSec: Double = 1.0
    private var rtSpeed: Double = 1.0
    private var rtTranspose: Int = 0
    private var rtAbEnabled: Bool = false
    private var rtAbStartSec: Double? = nil
    private var rtAbEndSec: Double? = nil
    private var rtSong: MidiSong? = nil
    private var rtTracks: [MidiTrackInfo] = []
    private var rtMidiMasterSolo: Bool = false
    private var rtAudioVolume: Float = 1.0
    private var rtAudioMuted: Bool = false
    private var rtAudioSolo: Bool = false
    private var rtAudioOffsetSec: Double = 0.0
    private var rtAudioMeter: Float = 0.0
    private var rtSongFinishedFlag: Bool = false

    // Published Core Playback State (Main Thread only)
    @Published var song: MidiSong? = nil
    @Published var currentFileName: String? = nil
    @Published var tracks: [MidiTrackInfo] = []
    @Published var isPlaying: Bool = false
    @Published var isLoading: Bool = false
    @Published var positionSec: Double = 0.0
    @Published var durationSec: Double = 1.0
    @Published var currentBpm: Double = 120.0
    @Published var playbackSpeed: Double = 1.0 {
        didSet { lock.lock(); rtSpeed = playbackSpeed; lock.unlock() }
    }
    @Published var transposeSemitones: Int = 0 {
        didSet { lock.lock(); rtTranspose = transposeSemitones; lock.unlock() }
    }
    @Published var abLoopEnabled: Bool = false {
        didSet { lock.lock(); rtAbEnabled = abLoopEnabled; lock.unlock() }
    }
    @Published var abLoopStartSec: Double? = nil {
        didSet { lock.lock(); rtAbStartSec = abLoopStartSec; lock.unlock() }
    }
    @Published var abLoopEndSec: Double? = nil {
        didSet { lock.lock(); rtAbEndSec = abLoopEndSec; lock.unlock() }
    }
    @Published var playMode: PlayMode = .sequential {
        didSet { if !isRestoring { defaults.set(playMode.rawValue, forKey: "lm5_playMode") } }
    }

    // Master & Reverb
    @Published var masterGain: Float = 1.0 {
        didSet {
            synth.setMasterGain(min(3.0, max(0.0, masterGain * midiMasterVolume)))
            if !isRestoring { defaults.set(masterGain, forKey: "lm5_masterGain") }
        }
    }
    @Published var reverbWet: Float = 0.24 {
        didSet {
            synth.setReverbWet(min(0.85, max(0.0, reverbWet)))
            if !isRestoring { defaults.set(reverbWet, forKey: "lm5_reverbWet") }
        }
    }

    // Multi-SF2 & Playlist
    @Published var soundFonts: [SoundFontEntry] = []
    @Published var defaultSfId: Int32 = -1
    @Published var sf2Name: String = "内置合成器 (未加载SF2)"
    @Published var playlist: [PlaylistEntry] = []
    @Published var statusMessage: String = ""

    // MIDI Master Bus (0% - 300%)
    @Published var midiMasterVolume: Float = 1.0 {
        didSet {
            if !isRestoring { defaults.set(midiMasterVolume, forKey: "lm5_midiMasterVol") }
            syncMixer()
        }
    }
    @Published var midiMasterMuted: Bool = false {
        didSet {
            if !isRestoring { defaults.set(midiMasterMuted, forKey: "lm5_midiMasterMuted") }
            syncMixer()
        }
    }
    @Published var midiMasterSolo: Bool = false {
        didSet {
            if !isRestoring { defaults.set(midiMasterSolo, forKey: "lm5_midiMasterSolo") }
            syncMixer()
        }
    }

    // Backing Audio Track (MP3 / WAV / M4A / FLAC)
    @Published var audioTrackName: String? = nil
    @Published var audioTrackFileName: String? = nil
    @Published var audioVolume: Float = 1.0 {
        didSet {
            lock.lock(); rtAudioVolume = audioVolume; lock.unlock()
            saveCurrentSongAudioRecord()
        }
    }
    @Published var audioMuted: Bool = false {
        didSet {
            lock.lock(); rtAudioMuted = audioMuted; lock.unlock()
            syncMixer()
            saveCurrentSongAudioRecord()
        }
    }
    @Published var audioSolo: Bool = false {
        didSet {
            lock.lock(); rtAudioSolo = audioSolo; lock.unlock()
            syncMixer()
            saveCurrentSongAudioRecord()
        }
    }
    @Published var audioOffsetSec: Double = 0.0 {
        didSet {
            lock.lock(); rtAudioOffsetSec = audioOffsetSec; lock.unlock()
            recalcDuration()
            saveCurrentSongAudioRecord()
        }
    }
    @Published var audioMeter: Float = 0.0

    // Lyrics & Visual Telemetry
    @Published var externalLyrics: [LrcLine]? = nil
    @Published var spectrumBands: [Float] = Array(repeating: 0, count: 48)
    @Published var waveformSamples: [Float] = Array(repeating: 0, count: 128)
    @Published var channelMeters: [Float] = Array(repeating: 0, count: 32)
    @Published var activeVoices: Int = 0
    @Published var manualPressedKeys: Set<Int> = []

    // Persisted Visual & Stage Settings
    @Published var rollMode: PianoRollMode = .waterfall {
        didSet { if !isRestoring { defaults.set(rollMode.rawValue, forKey: "lm5_rollMode") } }
    }
    @Published var view3D: PianoView3D = .stage3D {
        didSet { if !isRestoring { defaults.set(view3D.rawValue, forKey: "lm5_view3D") } }
    }
    @Published var freeYaw: Double = 0.0
    @Published var freePitch: Double = 0.45
    @Published var noteBarStyle: NoteBarStyle = .kimiMeteor {
        didSet { if !isRestoring { defaults.set(noteBarStyle.rawValue, forKey: "lm5_noteBarStyle") } }
    }
    @Published var noteColorPalette: NoteColorPalette = .morandi {
        didSet {
            if !isRestoring { defaults.set(noteColorPalette.rawValue, forKey: "lm5_notePalette") }
            recolorTracksForPalette()
        }
    }
    @Published var visualizerStyle: VisualizerStyle = .glassBars {
        didSet { if !isRestoring { defaults.set(visualizerStyle.rawValue, forKey: "lm5_visStyle") } }
    }
    @Published var stagePanelTab: StagePanelTab = .none {
        didSet { if !isRestoring { defaults.set(stagePanelTab.rawValue, forKey: "lm5_stageTab") } }
    }
    @Published var keyZoom: CGFloat = 1.0
    @Published var keyPanFraction: CGFloat = 0.5
    @Published var lookaheadSec: Double = 6.0 {
        didSet { if !isRestoring { defaults.set(lookaheadSec, forKey: "lm5_lookahead") } }
    }
    @Published var full88Keys: Bool = false {
        didSet { if !isRestoring { defaults.set(full88Keys, forKey: "lm5_full88") } }
    }
    @Published var enableParticles: Bool = true {
        didSet { if !isRestoring { defaults.set(enableParticles, forKey: "lm5_particles") } }
    }
    @Published var enableGlow: Bool = true {
        didSet { if !isRestoring { defaults.set(enableGlow, forKey: "lm5_glow") } }
    }
    @Published var showVisualizer: Bool = true {
        didSet { if !isRestoring { defaults.set(showVisualizer, forKey: "lm5_showVis") } }
    }
    @Published var showLyrics: Bool = true {
        didSet { if !isRestoring { defaults.set(showLyrics, forKey: "lm5_showLyrics") } }
    }

    // Custom Background Image & Transform
    @Published var backgroundImage: UIImage? = nil {
        didSet { saveBackgroundImage() }
    }
    @Published var bgScale: CGFloat = 1.0 {
        didSet { if !isRestoring { defaults.set(Double(bgScale), forKey: "lm5_bgScale") } }
    }
    @Published var bgOffsetX: CGFloat = 0.0 {
        didSet { if !isRestoring { defaults.set(Double(bgOffsetX), forKey: "lm5_bgOffX") } }
    }
    @Published var bgOffsetY: CGFloat = 0.0 {
        didSet { if !isRestoring { defaults.set(Double(bgOffsetY), forKey: "lm5_bgOffY") } }
    }
    @Published var bgDimAlpha: Double = 0.42 {
        didSet { if !isRestoring { defaults.set(bgDimAlpha, forKey: "lm5_bgDim") } }
    }

    var activeLyrics: [LrcLine] {
        if let ext = externalLyrics, !ext.isEmpty { return ext }
        return song?.embeddedLyrics ?? []
    }

    var isCurrentFavorite: Bool {
        guard let fn = currentFileName else { return false }
        return playlist.first(where: { $0.fileName == fn })?.isFavorite ?? false
    }

    private var audioSamplesL: [Float] = []
    private var audioSamplesR: [Float] = []
    private var audioDurationSec: Double = 0.0
    private var eventIndex: Int = 0
    private var renderBuf: [Float] = Array(repeating: 0, count: 4096)
    private var uiTimer: Timer?
    private var isRestoring = false

    init() {
        restorePersistedSettings()
        loadSavedPlaylist()
        setupAudioSessionAndEngine()
        restoreSavedSoundFonts()
        restoreLastPlayedSong()
        uiTimer = Timer.scheduledTimer(withTimeInterval: 0.033, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.pollVisualTelemetry()
        }
    }

    private func docsDir() -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    private func restorePersistedSettings() {
        isRestoring = true
        defer { isRestoring = false }
        if let raw = defaults.string(forKey: "lm5_playMode"), let v = PlayMode(rawValue: raw) { playMode = v }
        if let raw = defaults.string(forKey: "lm5_rollMode"), let v = PianoRollMode(rawValue: raw) { rollMode = v }
        if let raw = defaults.string(forKey: "lm5_view3D"), let v = PianoView3D(rawValue: raw) { view3D = v }
        if let raw = defaults.string(forKey: "lm5_noteBarStyle"), let v = NoteBarStyle(rawValue: raw) { noteBarStyle = v }
        if let raw = defaults.string(forKey: "lm5_notePalette"), let v = NoteColorPalette(rawValue: raw) { noteColorPalette = v }
        if let raw = defaults.string(forKey: "lm5_visStyle"), let v = VisualizerStyle(rawValue: raw) { visualizerStyle = v }
        if let raw = defaults.string(forKey: "lm5_stageTab"), let v = StagePanelTab(rawValue: raw) { stagePanelTab = v }
        if defaults.object(forKey: "lm5_lookahead") != nil { lookaheadSec = max(1.0, min(30.0, defaults.double(forKey: "lm5_lookahead"))) }
        if defaults.object(forKey: "lm5_full88") != nil { full88Keys = defaults.bool(forKey: "lm5_full88") }
        if defaults.object(forKey: "lm5_particles") != nil { enableParticles = defaults.bool(forKey: "lm5_particles") }
        if defaults.object(forKey: "lm5_glow") != nil { enableGlow = defaults.bool(forKey: "lm5_glow") }
        if defaults.object(forKey: "lm5_showVis") != nil { showVisualizer = defaults.bool(forKey: "lm5_showVis") }
        if defaults.object(forKey: "lm5_showLyrics") != nil { showLyrics = defaults.bool(forKey: "lm5_showLyrics") }
        if defaults.object(forKey: "lm5_masterGain") != nil { masterGain = defaults.float(forKey: "lm5_masterGain") }
        if defaults.object(forKey: "lm5_reverbWet") != nil { reverbWet = defaults.float(forKey: "lm5_reverbWet") }
        if defaults.object(forKey: "lm5_midiMasterVol") != nil { midiMasterVolume = defaults.float(forKey: "lm5_midiMasterVol") }
        if defaults.object(forKey: "lm5_midiMasterMuted") != nil { midiMasterMuted = defaults.bool(forKey: "lm5_midiMasterMuted") }
        if defaults.object(forKey: "lm5_midiMasterSolo") != nil { midiMasterSolo = defaults.bool(forKey: "lm5_midiMasterSolo") }
        if defaults.object(forKey: "lm5_bgScale") != nil { bgScale = CGFloat(defaults.double(forKey: "lm5_bgScale")) }
        if defaults.object(forKey: "lm5_bgOffX") != nil { bgOffsetX = CGFloat(defaults.double(forKey: "lm5_bgOffX")) }
        if defaults.object(forKey: "lm5_bgOffY") != nil { bgOffsetY = CGFloat(defaults.double(forKey: "lm5_bgOffY")) }
        if defaults.object(forKey: "lm5_bgDim") != nil { bgDimAlpha = defaults.double(forKey: "lm5_bgDim") }

        let bgUrl = docsDir().appendingPathComponent("custom_bg.jpg")
        if let data = try? Data(contentsOf: bgUrl), let img = UIImage(data: data) {
            backgroundImage = img
        }
    }

    private func saveBackgroundImage() {
        if isRestoring { return }
        let bgUrl = docsDir().appendingPathComponent("custom_bg.jpg")
        if let img = backgroundImage, let data = img.jpegData(compressionQuality: 0.88) {
            try? data.write(to: bgUrl)
        } else {
            try? FileManager.default.removeItem(at: bgUrl)
        }
    }

    func resetBackgroundTransform() {
        bgScale = 1.0
        bgOffsetX = 0.0
        bgOffsetY = 0.0
        bgDimAlpha = 0.42
    }

    private func recolorTracksForPalette() {
        for i in tracks.indices {
            tracks[i].color = GmInstruments.colorForTrack(i, palette: noteColorPalette)
        }
    }

    private func parsePresets(sfId: Int32) -> [Sf2Preset] {
        let rawList = synth.soundFontPresets(sfId)
        return rawList.compactMap { line -> Sf2Preset? in
            let parts = line.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false)
            guard parts.count == 3 else { return nil }
            let bank = Int(parts[0]) ?? 0
            let prog = Int(parts[1]) ?? 0
            let name = String(parts[2]).trimmingCharacters(in: .whitespacesAndNewlines)
            return Sf2Preset(bank: bank, program: prog, name: name.isEmpty ? "Preset \(prog)" : name)
        }
    }

    private func saveSoundFontsList() {
        let records = soundFonts.map { SavedSoundFontRecord(fileName: $0.fileName, displayName: $0.name) }
        if let data = try? JSONEncoder().encode(records) {
            defaults.set(data, forKey: "lm5_saved_sf2_list")
        }
        if let active = soundFonts.first(where: { $0.id == defaultSfId }) {
            defaults.set(active.fileName, forKey: "lm5_default_sf2_file")
        } else {
            defaults.removeObject(forKey: "lm5_default_sf2_file")
        }
    }

    private func restoreSavedSoundFonts() {
        guard let data = defaults.data(forKey: "lm5_saved_sf2_list"),
              let records = try? JSONDecoder().decode([SavedSoundFontRecord].self, from: data) else { return }
        let defFile = defaults.string(forKey: "lm5_default_sf2_file")
        for rec in records {
            let url = docsDir().appendingPathComponent(rec.fileName)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
            let sizeBytes = (attrs?[.size] as? NSNumber)?.doubleValue ?? 0
            let sfId = synth.loadSoundFontPath(url.path)
            if sfId > 0 {
                let rawName = synth.soundFontName(sfId)
                let finalName = rawName.isEmpty ? rec.displayName : rawName
                let presets = parsePresets(sfId: sfId)
                let entry = SoundFontEntry(id: sfId, fileName: rec.fileName, name: finalName, path: url.path, sizeMB: sizeBytes / (1024 * 1024), presets: presets)
                soundFonts.append(entry)
                if rec.fileName == defFile || defaultSfId < 0 {
                    synth.setDefaultSoundFont(sfId)
                    defaultSfId = sfId
                    sf2Name = finalName
                }
            }
        }
        configureLiveChannels()
    }

    private func restoreLastPlayedSong() {
        if let lastFn = defaults.string(forKey: "lm5_last_song_file") {
            let url = docsDir().appendingPathComponent(lastFn)
            if FileManager.default.fileExists(atPath: url.path) {
                loadMidiFromLocal(dest: url, autoPlay: false)
                return
            }
        }
        if let first = playlist.first {
            let url = docsDir().appendingPathComponent(first.fileName)
            if FileManager.default.fileExists(atPath: url.path) {
                loadMidiFromLocal(dest: url, autoPlay: false)
            }
        }
    }

    private func configureLiveChannels() {
        // Match live piano keyboard to the current song's piano track (SF2 + bank + program)
        let pianoTrack = tracks.first(where: { !$0.isPercussion && ($0.program <= 7 || $0.name.lowercased().contains("piano") || $0.name.contains("钢琴")) })
            ?? tracks.first(where: { !$0.isPercussion })
        let pSfId = (pianoTrack != nil && pianoTrack!.sfId > 0) ? pianoTrack!.sfId : defaultSfId
        let pBank = Int32(pianoTrack?.bank ?? 0)
        let pProg = Int32(pianoTrack?.program ?? 0)
        synth.configureChannel(Self.livePianoCh, isPercussion: false, bank: pBank, program: pProg, sfId: pSfId)
        synth.configureChannel(Self.liveGuitarCh, isPercussion: false, bank: 0, program: 25, sfId: defaultSfId)
        synth.configureChannel(Self.liveBassCh, isPercussion: false, bank: 0, program: 33, sfId: defaultSfId)
        synth.configureChannel(Self.liveDrumCh, isPercussion: true, bank: 128, program: 0, sfId: defaultSfId)
    }

    private func pollVisualTelemetry() {
        var spec = [Float](repeating: 0, count: 48)
        var wave = [Float](repeating: 0, count: 128)
        var meters = [Float](repeating: 0, count: 32)
        synth.getSpectrum(&spec, count: 48)
        synth.getWaveform(&wave, count: 128)
        synth.getMeters(&meters)
        let voices = Int(synth.activeVoiceCount())

        lock.lock()
        let curPos = rtPositionSec
        let curPlay = rtPlaying
        let curAudioM = rtAudioMeter
        let finished = rtSongFinishedFlag
        if finished { rtSongFinishedFlag = false }
        lock.unlock()

        self.positionSec = curPos
        if self.isPlaying != curPlay { self.isPlaying = curPlay }
        self.spectrumBands = spec
        self.waveformSamples = wave
        self.channelMeters = meters
        self.audioMeter = curAudioM
        self.activeVoices = voices

        if let s = song, !s.tempoMap.isEmpty {
            var bpm = s.initialBpm
            for tp in s.tempoMap {
                if tp.timeSec <= curPos { bpm = tp.bpm } else { break }
            }
            if abs(bpm - currentBpm) > 0.2 { currentBpm = bpm }
        }

        if finished {
            handleSongFinished()
        }
    }

    private func handleSongFinished() {
        switch playMode {
        case .singleLoop:
            seek(to: 0.0)
            lock.lock(); rtPlaying = true; lock.unlock()
            isPlaying = true
        case .sequential:
            if playlist.count > 1 { playNext() }
        case .shuffle:
            if playlist.count > 1, let pick = playlist.filter({ $0.fileName != currentFileName }).randomElement() {
                openPlaylistEntry(pick)
            }
        }
    }

    private func setupAudioSessionAndEngine() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setPreferredSampleRate(Self.sampleRate)
        try? session.setPreferredIOBufferDuration(0.0058)
        try? session.setActive(true)

        synth.configureSampleRate(Float(Self.sampleRate))
        synth.setReverbWet(reverbWet)
        synth.setMasterGain(masterGain * midiMasterVolume)
        configureLiveChannels()

        let format = AVAudioFormat(standardFormatWithSampleRate: Self.sampleRate, channels: 2)!
        let node = AVAudioSourceNode(format: format) { [weak self] _, _, frameCount, audioBufferList -> OSStatus in
            guard let self = self else { return noErr }
            let frames = Int(frameCount)
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            guard abl.count >= 2,
                  let outL = abl[0].mData?.assumingMemoryBound(to: Float.self),
                  let outR = abl[1].mData?.assumingMemoryBound(to: Float.self) else { return noErr }

            self.lock.lock()
            let playing = self.rtPlaying
            let blockStart = self.rtPositionSec
            let speed = max(0.25, min(2.0, self.rtSpeed))
            let dt = (Double(frames) / Self.sampleRate) * speed

            if playing {
                let nextPos = blockStart + dt
                if let song = self.rtSong {
                    while self.eventIndex < song.events.count && song.events[self.eventIndex].timeSec <= nextPos {
                        let ev = song.events[self.eventIndex]
                        self.eventIndex += 1
                        self.dispatchEventLocked(ev)
                    }
                }
                if self.rtAbEnabled, let a = self.rtAbStartSec, let b = self.rtAbEndSec, b > a + 0.3, nextPos >= b {
                    self.rtPositionSec = a
                    self.synth.allNotesOffImmediate(true)
                    self.restoreChannelControllersLocked(upTo: a)
                } else {
                    self.rtPositionSec = nextPos
                    if nextPos >= self.rtDurationSec {
                        self.rtPlaying = false
                        self.rtSongFinishedFlag = true
                        self.synth.allNotesOffImmediate(false)
                    }
                }
            }

            if self.renderBuf.count < frames * 2 {
                self.renderBuf = Array(repeating: 0, count: frames * 2)
            }
            self.renderBuf.withUnsafeMutableBufferPointer { ptr in
                self.synth.renderInterleavedStereo(ptr.baseAddress!, numFrames: Int32(frames))
            }

            let hasAudio = !self.audioSamplesL.isEmpty
            let anySolo = self.rtMidiMasterSolo || self.rtAudioSolo || self.rtTracks.contains { $0.solo }
            let audioAudible = playing && hasAudio && !self.rtAudioMuted && (!anySolo || self.rtAudioSolo)
            let aGain = self.rtAudioVolume
            let aOff = self.rtAudioOffsetSec
            let aCount = self.audioSamplesL.count
            var peakAudio: Float = 0.0

            for f in 0..<frames {
                var sL = self.renderBuf[f * 2]
                var sR = self.renderBuf[f * 2 + 1]
                if audioAudible {
                    let tAudio = blockStart + (Double(f) / Self.sampleRate) * speed - aOff
                    if tAudio >= 0 {
                        let idx = Int(tAudio * Self.sampleRate)
                        if idx >= 0 && idx < aCount {
                            let aL = self.audioSamplesL[idx] * aGain
                            let aR = self.audioSamplesR[idx] * aGain
                            sL += aL
                            sR += aR
                            let pk = max(abs(aL), abs(aR))
                            if pk > peakAudio { peakAudio = pk }
                        }
                    }
                }
                outL[f] = abs(sL) > 0.98 ? tanhf(sL) : sL
                outR[f] = abs(sR) > 0.98 ? tanhf(sR) : sR
            }
            self.rtAudioMeter = max(peakAudio, self.rtAudioMeter * 0.85)
            self.lock.unlock()
            return noErr
        }

        sourceNode = node
        avEngine.attach(node)
        avEngine.connect(node, to: avEngine.mainMixerNode, format: format)
        try? avEngine.start()
    }

    func importFiles(urls: [URL], expectedKind: String) {
        for (i, url) in urls.enumerated() {
            let ext = url.pathExtension.lowercased()
            let accessed = url.startAccessingSecurityScopedResource()
            let dest = docsDir().appendingPathComponent(url.lastPathComponent)
            do {
                if url.standardizedFileURL.path != dest.standardizedFileURL.path {
                    try? FileManager.default.removeItem(at: dest)
                    try FileManager.default.copyItem(at: url, to: dest)
                }
            } catch {
                if accessed { url.stopAccessingSecurityScopedResource() }
                statusMessage = "文件读取失败：\(error.localizedDescription)"
                continue
            }
            if accessed { url.stopAccessingSecurityScopedResource() }

            if ext == "sf2" || expectedKind == "sf2" {
                loadSoundFontFromLocal(dest: dest)
            } else if ext == "mid" || ext == "midi" || ext == "kar" || expectedKind == "midi" {
                let title = dest.deletingPathExtension().lastPathComponent
                addToPlaylist(title: title, fileName: dest.lastPathComponent)
                if i == 0 { loadMidiFromLocal(dest: dest, autoPlay: true) }
            } else if ext == "lrc" || ext == "txt" || expectedKind == "lrc" {
                loadLyricsFromLocal(dest: dest)
            } else if ["mp3", "wav", "m4a", "aac", "flac", "aiff", "caf"].contains(ext) || expectedKind == "audio" {
                loadAudioTrackFromLocal(dest: dest, persist: true)
            } else {
                statusMessage = "不支持的格式：.\(ext)"
            }
        }
    }

    private func loadMidiFromLocal(dest: URL, autoPlay: Bool) {
        isLoading = true
        statusMessage = "正在解析 MIDI..."
        let title = dest.deletingPathExtension().lastPathComponent
        let fileName = dest.lastPathComponent
        let pal = self.noteColorPalette

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            do {
                let data = try Data(contentsOf: dest)
                let parsed = try MidiParser.parse(data: data, title: title, palette: pal)
                DispatchQueue.main.async {
                    self.isLoading = false
                    self.currentFileName = fileName
                    self.defaults.set(fileName, forKey: "lm5_last_song_file")
                    self.externalLyrics = nil

                    var mergedTracks = parsed.tracks
                    self.restoreSongTrackOverrides(for: fileName, parsedTracks: &mergedTracks)

                    self.lock.lock()
                    self.rtPlaying = false
                    self.synth.resetChannels()
                    for t in mergedTracks {
                        let effSf = (t.sfId > 0) ? t.sfId : self.defaultSfId
                        self.synth.configureChannel(Int32(t.virtualChannel), isPercussion: t.isPercussion, bank: Int32(t.bank), program: Int32(t.program), sfId: effSf)
                    }
                    self.rtSong = parsed
                    self.rtTracks = mergedTracks
                    self.rtPositionSec = 0.0
                    self.eventIndex = 0
                    self.rtAbEnabled = false
                    self.rtAbStartSec = nil
                    self.rtAbEndSec = nil
                    let totalDur = max(parsed.durationSec, max(0, self.audioDurationSec + self.audioOffsetSec))
                    self.rtDurationSec = totalDur
                    self.syncMixerLocked(tracksSnapshot: mergedTracks)
                    self.rtPlaying = autoPlay
                    self.lock.unlock()

                    if autoPlay && !self.avEngine.isRunning { try? self.avEngine.start() }

                    self.song = parsed
                    self.tracks = mergedTracks
                    self.configureLiveChannels()
                    self.currentBpm = parsed.initialBpm
                    self.positionSec = 0.0
                    self.abLoopEnabled = false
                    self.abLoopStartSec = nil
                    self.abLoopEndSec = nil
                    self.durationSec = totalDur
                    self.isPlaying = autoPlay
                    self.addToPlaylist(title: title, fileName: fileName)
                    self.restoreSongAudioRecord(for: fileName)
                    self.statusMessage = ""
                }
            } catch {
                DispatchQueue.main.async {
                    self.isLoading = false
                    self.statusMessage = "MIDI 解析失败：\(error.localizedDescription)"
                }
            }
        }
    }

    func openPlaylistEntry(_ entry: PlaylistEntry) {
        let url = docsDir().appendingPathComponent(entry.fileName)
        if FileManager.default.fileExists(atPath: url.path) {
            loadMidiFromLocal(dest: url, autoPlay: true)
        } else {
            statusMessage = "文件不存在：\(entry.fileName)"
        }
    }

    func playPrev() {
        guard !playlist.isEmpty else { return }
        let idx = playlist.firstIndex(where: { $0.fileName == currentFileName }) ?? 0
        let prev = (idx - 1 + playlist.count) % playlist.count
        openPlaylistEntry(playlist[prev])
    }

    func playNext() {
        guard !playlist.isEmpty else { return }
        if playMode == .shuffle && playlist.count > 1 {
            if let pick = playlist.filter({ $0.fileName != currentFileName }).randomElement() {
                openPlaylistEntry(pick)
                return
            }
        }
        let idx = playlist.firstIndex(where: { $0.fileName == currentFileName }) ?? -1
        let next = (idx + 1) % playlist.count
        openPlaylistEntry(playlist[next])
    }

    func cyclePlayMode() {
        let all = PlayMode.allCases
        let idx = all.firstIndex(of: playMode) ?? 0
        playMode = all[(idx + 1) % all.count]
    }

    // MARK: - Multi-SF2 Merging & Management
    private func loadSoundFontFromLocal(dest: URL) {
        let attrs = try? FileManager.default.attributesOfItem(atPath: dest.path)
        let sizeBytes = (attrs?[.size] as? NSNumber)?.doubleValue ?? 0
        let sfId = synth.loadSoundFontPath(dest.path)
        if sfId > 0 {
            let rawName = synth.soundFontName(sfId)
            let finalName = rawName.isEmpty ? dest.deletingPathExtension().lastPathComponent : rawName
            let presets = parsePresets(sfId: sfId)
            soundFonts.removeAll { $0.fileName == dest.lastPathComponent }
            let entry = SoundFontEntry(id: sfId, fileName: dest.lastPathComponent, name: finalName, path: dest.path, sizeMB: sizeBytes / (1024 * 1024), presets: presets)
            soundFonts.append(entry)
            if defaultSfId < 0 || soundFonts.count == 1 {
                setDefaultSoundFont(entry)
            } else {
                saveSoundFontsList()
                statusMessage = "已并行加载 SF2：\(finalName)（可到调音台为分轨拼合）"
            }
        } else {
            statusMessage = "SF2 加载失败：\(synth.lastError())"
        }
    }

    func setDefaultSoundFont(_ entry: SoundFontEntry) {
        synth.setDefaultSoundFont(entry.id)
        defaultSfId = entry.id
        sf2Name = entry.name
        configureLiveChannels()
        saveSoundFontsList()
    }

    func useBuiltInSynth() {
        synth.setDefaultSoundFont(-1)
        defaultSfId = -1
        sf2Name = "内置合成器 (未加载SF2)"
        configureLiveChannels()
        saveSoundFontsList()
    }

    func unloadSoundFont(_ entry: SoundFontEntry) {
        synth.unloadSoundFont(entry.id)
        soundFonts.removeAll { $0.id == entry.id }
        for i in tracks.indices where tracks[i].sfId == entry.id {
            tracks[i].sfId = -1
            tracks[i].sfName = "默认音色库"
        }
        if defaultSfId == entry.id {
            if let first = soundFonts.first {
                setDefaultSoundFont(first)
            } else {
                useBuiltInSynth()
            }
        } else {
            saveSoundFontsList()
        }
    }

    func assignTrackInstrument(trackIndex: Int, sfId: Int32, sfName: String, bank: Int, program: Int, instrumentName: String) {
        guard tracks.indices.contains(trackIndex) else { return }
        tracks[trackIndex].sfId = sfId
        tracks[trackIndex].sfName = sfName
        tracks[trackIndex].bank = bank
        tracks[trackIndex].program = program
        tracks[trackIndex].instrumentName = instrumentName
        tracks[trackIndex].programOverridden = true
        let t = tracks[trackIndex]
        lock.lock()
        rtTracks = tracks
        synth.assignChannel(Int32(t.virtualChannel), sfId: sfId, bank: Int32(bank), program: Int32(program))
        lock.unlock()
        configureLiveChannels()
        saveCurrentSongTrackOverrides()
    }

    private func trackOverridePrefKey(for midiFile: String) -> String {
        "lm7_song_track_sf2_\(midiFile)"
    }

    private func saveCurrentSongTrackOverrides() {
        guard let fn = currentFileName else { return }
        let records: [SavedTrackInstrumentRecord] = tracks.compactMap { t in
            guard t.programOverridden || t.sfId > 0 else { return nil }
            let sfFile = soundFonts.first(where: { $0.id == t.sfId })?.fileName ?? ""
            return SavedTrackInstrumentRecord(
                trackIndex: t.id,
                sfFileName: sfFile,
                sfName: t.sfName,
                bank: t.bank,
                program: t.program,
                instrumentName: t.instrumentName
            )
        }
        let key = trackOverridePrefKey(for: fn)
        if records.isEmpty {
            defaults.removeObject(forKey: key)
        } else if let data = try? JSONEncoder().encode(records) {
            defaults.set(data, forKey: key)
        }
    }

    private func restoreSongTrackOverrides(for midiFile: String, parsedTracks: inout [MidiTrackInfo]) {
        guard let data = defaults.data(forKey: trackOverridePrefKey(for: midiFile)),
              let records = try? JSONDecoder().decode([SavedTrackInstrumentRecord].self, from: data) else { return }
        for rec in records {
            guard parsedTracks.indices.contains(rec.trackIndex) else { continue }
            var resolvedSfId: Int32 = -1
            var resolvedSfName = "默认音色库"
            if !rec.sfFileName.isEmpty, let match = soundFonts.first(where: { $0.fileName == rec.sfFileName }) {
                resolvedSfId = match.id
                resolvedSfName = match.name
            }
            parsedTracks[rec.trackIndex].sfId = resolvedSfId
            parsedTracks[rec.trackIndex].sfName = resolvedSfName
            parsedTracks[rec.trackIndex].bank = rec.bank
            parsedTracks[rec.trackIndex].program = rec.program
            parsedTracks[rec.trackIndex].instrumentName = rec.instrumentName
            parsedTracks[rec.trackIndex].programOverridden = true
        }
    }

    // MARK: - Backing Audio Track (Per-Song Persisted)
    private func audioPrefKey(for midiFile: String) -> String {
        "lm5_song_audio_\(midiFile)"
    }

    private func saveCurrentSongAudioRecord() {
        if isRestoring { return }
        guard let fn = currentFileName else { return }
        let key = audioPrefKey(for: fn)
        if let aFn = audioTrackFileName, let aName = audioTrackName {
            let rec = SavedAudioTrackRecord(fileName: aFn, displayName: aName, volume: audioVolume, offsetSec: audioOffsetSec, muted: audioMuted, solo: audioSolo)
            if let data = try? JSONEncoder().encode(rec) { defaults.set(data, forKey: key) }
        } else {
            defaults.removeObject(forKey: key)
        }
    }

    private func restoreSongAudioRecord(for midiFile: String) {
        clearAudioTrack(persist: false)
        guard let data = defaults.data(forKey: audioPrefKey(for: midiFile)),
              let rec = try? JSONDecoder().decode(SavedAudioTrackRecord.self, from: data) else { return }
        let url = docsDir().appendingPathComponent(rec.fileName)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        isRestoring = true
        audioVolume = rec.volume
        audioOffsetSec = rec.offsetSec
        audioMuted = rec.muted
        audioSolo = rec.solo
        isRestoring = false
        lock.lock()
        rtAudioVolume = rec.volume
        rtAudioOffsetSec = rec.offsetSec
        rtAudioMuted = rec.muted
        rtAudioSolo = rec.solo
        lock.unlock()
        loadAudioTrackFromLocal(dest: url, persist: false)
    }

    func clearAudioTrack(persist: Bool = true) {
        lock.lock()
        audioSamplesL = []
        audioSamplesR = []
        audioDurationSec = 0.0
        rtAudioMeter = 0.0
        lock.unlock()
        audioTrackName = nil
        audioTrackFileName = nil
        audioMeter = 0.0
        recalcDuration()
        if persist { saveCurrentSongAudioRecord() }
    }

    private func loadAudioTrackFromLocal(dest: URL, persist: Bool) {
        statusMessage = "正在解码音频..."
        let fileName = dest.lastPathComponent
        let dispName = dest.deletingPathExtension().lastPathComponent
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            do {
                let file = try AVAudioFile(forReading: dest)
                let targetFmt = AVAudioFormat(standardFormatWithSampleRate: Self.sampleRate, channels: 2)!
                let ratio = Self.sampleRate / file.processingFormat.sampleRate
                let outFrames = AVAudioFrameCount(Double(file.length) * ratio) + 1024
                guard file.length > 0,
                      let inBuf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
                      let outBuf = AVAudioPCMBuffer(pcmFormat: targetFmt, frameCapacity: outFrames),
                      let converter = AVAudioConverter(from: file.processingFormat, to: targetFmt) else { return }
                try file.read(into: inBuf)
                var error: NSError?
                var consumed = false
                converter.convert(to: outBuf, error: &error) { _, outStatus in
                    if consumed { outStatus.pointee = .endOfStream; return nil }
                    consumed = true
                    outStatus.pointee = .haveData
                    return inBuf
                }
                let n = Int(outBuf.frameLength)
                guard n > 0, let ch = outBuf.floatChannelData else { return }
                let left = Array(UnsafeBufferPointer(start: ch[0], count: n))
                let right = Array(UnsafeBufferPointer(start: ch[1], count: n))
                let aDur = Double(n) / Self.sampleRate

                DispatchQueue.main.async {
                    self.lock.lock()
                    self.audioSamplesL = left
                    self.audioSamplesR = right
                    self.audioDurationSec = aDur
                    if self.rtSong == nil {
                        self.rtPositionSec = 0.0
                        self.rtPlaying = true
                    }
                    self.lock.unlock()

                    self.audioTrackName = dispName
                    self.audioTrackFileName = fileName
                    self.recalcDuration()
                    if self.song == nil {
                        self.positionSec = 0.0
                        self.isPlaying = true
                        if !self.avEngine.isRunning { try? self.avEngine.start() }
                    }
                    if persist { self.saveCurrentSongAudioRecord() }
                    self.statusMessage = ""
                }
            } catch {
                DispatchQueue.main.async {
                    self.statusMessage = "音频解码失败：\(error.localizedDescription)"
                }
            }
        }
    }

    private func recalcDuration() {
        let newDur = max(1.0, max(song?.durationSec ?? 0.0, max(0.0, audioDurationSec + audioOffsetSec)))
        lock.lock(); rtDurationSec = newDur; lock.unlock()
        durationSec = newDur
    }

    private func loadLyricsFromLocal(dest: URL) {
        if let data = try? Data(contentsOf: dest) {
            let txt = LrcParser.decodeSmart(data)
            externalLyrics = LrcParser.parse(txt)
            showLyrics = true
        }
    }

    // MARK: - Playback Transport
    func togglePlayPause() {
        guard song != nil || audioTrackName != nil else { return }
        lock.lock()
        rtPlaying.toggle()
        let nowPlaying = rtPlaying
        if !nowPlaying { synth.allNotesOffImmediate(false) }
        lock.unlock()
        if nowPlaying && !avEngine.isRunning { try? avEngine.start() }
        isPlaying = nowPlaying
    }

    private func restoreChannelControllersLocked(upTo targetSec: Double) {
        // Reset pitch bend to center (8192) & sustain off on all song channels to prevent stuck bend ("跑音")
        for ch in 0..<28 {
            synth.sendPitchBendCh(Int32(ch), value14: 8192)
            synth.sendControlChangeCh(Int32(ch), cc: 64, value: 0)
            synth.sendControlChangeCh(Int32(ch), cc: 1, value: 0)
        }
        guard let song = rtSong else { return }
        var idx = 0
        while idx < song.events.count && song.events[idx].timeSec < targetSec {
            let ev = song.events[idx]
            switch ev.type {
            case .pitchBend:
                synth.sendPitchBendCh(Int32(ev.virtualChannel), value14: Int32(ev.data1))
            case .controlChange:
                if ev.data1 == 0 || ev.data1 == 6 || ev.data1 == 7 || ev.data1 == 10 || ev.data1 == 11 || ev.data1 == 100 || ev.data1 == 101 {
                    synth.sendControlChangeCh(Int32(ev.virtualChannel), cc: Int32(ev.data1), value: Int32(ev.data2))
                }
            case .programChange:
                if !rtTracks.indices.contains(ev.trackIndex) || !rtTracks[ev.trackIndex].programOverridden {
                    synth.sendProgramChangeCh(Int32(ev.virtualChannel), bank: ev.isPercussion ? 128 : 0, program: Int32(ev.data1))
                }
            default: break
            }
            idx += 1
        }
        eventIndex = idx
    }

    func seek(to sec: Double) {
        lock.lock()
        let clamped = max(0.0, min(sec, rtDurationSec))
        rtPositionSec = clamped
        synth.allNotesOffImmediate(true)
        restoreChannelControllersLocked(upTo: clamped)
        lock.unlock()
        positionSec = clamped
    }

    func resetAllMixerTracks() {
        midiMasterVolume = 1.0
        midiMasterMuted = false
        midiMasterSolo = false
        for i in tracks.indices {
            tracks[i].volume = 1.0
            tracks[i].muted = false
            tracks[i].solo = false
            tracks[i].visible = true
        }
        syncMixer()
    }

    func syncMixer() {
        let snapshot = tracks
        let mVol = masterGain * midiMasterVolume
        let mMute = midiMasterMuted
        let mSolo = midiMasterSolo
        let aSolo = audioSolo
        lock.lock()
        rtTracks = snapshot
        rtMidiMasterSolo = mSolo
        rtAudioSolo = aSolo
        syncMixerLocked(tracksSnapshot: snapshot, masterVol: mVol, masterMuted: mMute, masterSolo: mSolo, audioSoloFlag: aSolo)
        lock.unlock()
    }

    private func syncMixerLocked(
        tracksSnapshot: [MidiTrackInfo],
        masterVol: Float? = nil,
        masterMuted: Bool? = nil,
        masterSolo: Bool? = nil,
        audioSoloFlag: Bool? = nil
    ) {
        let mVol = masterVol ?? (masterGain * midiMasterVolume)
        let mMute = masterMuted ?? midiMasterMuted
        let mSolo = masterSolo ?? rtMidiMasterSolo
        let aSolo = audioSoloFlag ?? rtAudioSolo
        let anyMidiSolo = tracksSnapshot.contains { $0.solo }
        let anySolo = anyMidiSolo || mSolo || aSolo
        synth.setMasterGain(min(3.0, max(0.0, mVol)))
        for t in tracksSnapshot {
            let allowed = !anySolo || t.solo || (mSolo && !anyMidiSolo)
            let effMute = mMute || t.muted || !allowed
            synth.setChannelMuted(Int32(t.virtualChannel), muted: effMute)
            synth.setChannelGain(Int32(t.virtualChannel), gain: min(3.0, max(0.0, t.volume)))
        }
    }

    private func dispatchEventLocked(_ ev: MidiEvent) {
        let key = ev.isPercussion ? ev.data1 : max(0, min(127, ev.data1 + rtTranspose))
        switch ev.type {
        case .noteOn:
            synth.noteStartCh(Int32(ev.virtualChannel), key: Int32(key), velocity: Int32(ev.data2))
        case .noteOff:
            synth.noteStopCh(Int32(ev.virtualChannel), key: Int32(key))
        case .controlChange:
            synth.sendControlChangeCh(Int32(ev.virtualChannel), cc: Int32(ev.data1), value: Int32(ev.data2))
        case .programChange:
            if rtTracks.indices.contains(ev.trackIndex), rtTracks[ev.trackIndex].programOverridden {
                return
            }
            synth.sendProgramChangeCh(Int32(ev.virtualChannel), bank: ev.isPercussion ? 128 : 0, program: Int32(ev.data1))
        case .pitchBend:
            synth.sendPitchBendCh(Int32(ev.virtualChannel), value14: Int32(ev.data1))
        }
    }

    // MARK: - Live Interactive Playing (Piano / Guitar / Bass / 3D Drums)
    func manualNoteOn(pitch: Int, velocity: Int = 108) {
        if !avEngine.isRunning { try? avEngine.start() }
        let p = max(0, min(127, pitch))
        manualPressedKeys.insert(p)
        synth.noteStartCh(Self.livePianoCh, key: Int32(p), velocity: Int32(velocity))
    }

    func manualNoteOff(pitch: Int) {
        let p = max(0, min(127, pitch))
        manualPressedKeys.remove(p)
        synth.noteStopCh(Self.livePianoCh, key: Int32(p))
    }

    func manualDrumHit(pitch: Int, velocity: Int = 115) {
        if !avEngine.isRunning { try? avEngine.start() }
        let p = max(0, min(127, pitch))
        synth.noteStartCh(Self.liveDrumCh, key: Int32(p), velocity: Int32(velocity))
    }

    func manualPluckNote(pitch: Int, isBass: Bool) {
        if !avEngine.isRunning { try? avEngine.start() }
        let p = max(0, min(127, pitch))
        let ch = isBass ? Self.liveBassCh : Self.liveGuitarCh
        synth.noteStartCh(ch, key: Int32(p), velocity: 112)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [weak self] in
            self?.synth.noteStopCh(ch, key: Int32(p))
        }
    }

    // MARK: - Playlist & Favorites Persistence
    private func addToPlaylist(title: String, fileName: String) {
        if !playlist.contains(where: { $0.fileName == fileName }) {
            playlist.insert(PlaylistEntry(id: UUID(), title: title, fileName: fileName, isFavorite: false), at: 0)
            savePlaylist()
        }
    }

    func toggleCurrentFavorite() {
        guard let fn = currentFileName, let idx = playlist.firstIndex(where: { $0.fileName == fn }) else { return }
        playlist[idx].isFavorite.toggle()
        savePlaylist()
    }

    func toggleFavorite(_ entry: PlaylistEntry) {
        if let idx = playlist.firstIndex(where: { $0.id == entry.id }) {
            playlist[idx].isFavorite.toggle()
            savePlaylist()
        }
    }

    func removePlaylistEntry(_ entry: PlaylistEntry) {
        playlist.removeAll { $0.id == entry.id }
        savePlaylist()
    }

    private func savePlaylist() {
        if let data = try? JSONEncoder().encode(playlist) {
            defaults.set(data, forKey: "lm5_playlist")
        }
    }

    private func loadSavedPlaylist() {
        if let data = defaults.data(forKey: "lm5_playlist"),
           let items = try? JSONDecoder().decode([PlaylistEntry].self, from: data) {
            playlist = items
        }
    }
}
