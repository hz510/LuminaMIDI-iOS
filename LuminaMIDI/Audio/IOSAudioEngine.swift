import Foundation
import AVFoundation
import Combine
import SwiftUI

struct SavedSoundFontRecord: Codable, Equatable {
    let fileName: String
    let displayName: String
}

final class IOSAudioEngine: ObservableObject {
    static let sampleRate: Double = 44100.0

    private let synth = LuminaSynthBridge.shared()
    private let avEngine = AVAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private let lock = NSLock()
    private let defaults = UserDefaults.standard

    // Real-time thread-only state
    private var rtPlaying: Bool = false
    private var rtPositionSec: Double = 0.0
    private var rtDurationSec: Double = 1.0
    private var rtSpeed: Double = 1.0
    private var rtTranspose: Int = 0
    private var rtLoopEnabled: Bool = false
    private var rtLoopStartSec: Double = 0.0
    private var rtLoopEndSec: Double = 0.0
    private var rtSong: MidiSong? = nil
    private var rtTracks: [MidiTrackInfo] = []
    private var rtMidiMasterSolo: Bool = false
    private var rtAudioVolume: Float = 1.0
    private var rtAudioMuted: Bool = false
    private var rtAudioSolo: Bool = false
    private var rtAudioOffsetSec: Double = 0.0

    // Published UI State (Main Thread only)
    @Published var song: MidiSong?
    @Published var tracks: [MidiTrackInfo] = []
    @Published var isPlaying: Bool = false
    @Published var positionSec: Double = 0.0
    @Published var durationSec: Double = 1.0
    @Published var playbackSpeed: Double = 1.0 {
        didSet { lock.lock(); rtSpeed = playbackSpeed; lock.unlock() }
    }
    @Published var transposeSemitones: Int = 0 {
        didSet { lock.lock(); rtTranspose = transposeSemitones; lock.unlock() }
    }
    @Published var reverbWet: Float = 0.28 {
        didSet { defaults.set(reverbWet, forKey: "lm_reverbWet") }
    }
    @Published var loopEnabled: Bool = false {
        didSet { lock.lock(); rtLoopEnabled = loopEnabled; lock.unlock() }
    }
    @Published var loopStartSec: Double = 0.0 {
        didSet { lock.lock(); rtLoopStartSec = loopStartSec; lock.unlock() }
    }
    @Published var loopEndSec: Double = 0.0 {
        didSet { lock.lock(); rtLoopEndSec = loopEndSec; lock.unlock() }
    }
    @Published var statusMessage: String = "就绪 — 请点击顶栏导入 MIDI / SF2"

    // SoundFonts & Playlist
    @Published var soundFonts: [SoundFontEntry] = []
    @Published var activeSfId: Int32 = -1
    @Published var sf2Name: String = "内置合成器 (未加载SF2)"
    @Published var playlist: [PlaylistEntry] = []

    // MIDI Master Bus (0% - 300%)
    @Published var midiMasterVolume: Float = 1.0 {
        didSet { defaults.set(midiMasterVolume, forKey: "lm_midiMasterVol") }
    }
    @Published var midiMasterMuted: Bool = false
    @Published var midiMasterSolo: Bool = false

    // Backing Audio Track
    @Published var audioTrackName: String? = nil
    @Published var audioVolume: Float = 1.0 {
        didSet { lock.lock(); rtAudioVolume = audioVolume; lock.unlock() }
    }
    @Published var audioMuted: Bool = false {
        didSet { lock.lock(); rtAudioMuted = audioMuted; lock.unlock() }
    }
    @Published var audioSolo: Bool = false {
        didSet { lock.lock(); rtAudioSolo = audioSolo; lock.unlock() }
    }
    @Published var audioOffsetSec: Double = 0.0 {
        didSet { lock.lock(); rtAudioOffsetSec = audioOffsetSec; lock.unlock() }
    }

    // Lyrics & Meters
    @Published var lyrics: [LrcLine] = []
    @Published var spectrumBands: [Float] = Array(repeating: 0, count: 32)
    @Published var channelMeters: [Float] = Array(repeating: 0, count: 32)
    @Published var activeVoices: Int = 0

    // Persisted Visual & Layout Settings
    @Published var noteStyle: NoteBarStyle = .kimiMeteor {
        didSet { defaults.set(noteStyle.rawValue, forKey: "lm_noteStyle") }
    }
    @Published var themeMode: AppThemeMode = .dark {
        didSet { defaults.set(themeMode.rawValue, forKey: "lm_themeMode") }
    }
    @Published var lookaheadSec: Double = 5.0 {
        didSet { defaults.set(lookaheadSec, forKey: "lm_lookahead") }
    }
    @Published var enable3D: Bool = true {
        didSet { defaults.set(enable3D, forKey: "lm_enable3D") }
    }
    @Published var cameraTilt: Double = 0.42 {
        didSet { defaults.set(cameraTilt, forKey: "lm_cameraTilt") }
    }
    @Published var cameraYaw: Double = 0.0
    @Published var showSpectrum: Bool = true {
        didSet { defaults.set(showSpectrum, forKey: "lm_showSpectrum") }
    }
    @Published var showStaff: Bool = false {
        didSet { defaults.set(showStaff, forKey: "lm_showStaff") }
    }
    @Published var showVirtualInstruments: Bool = false {
        didSet { defaults.set(showVirtualInstruments, forKey: "lm_showVirtualInst") }
    }
    @Published var showLyrics: Bool = true {
        didSet { defaults.set(showLyrics, forKey: "lm_showLyrics") }
    }
    @Published var showKeyboard: Bool = true {
        didSet { defaults.set(showKeyboard, forKey: "lm_showKeyboard") }
    }

    // Custom Background Image (persisted to Documents/custom_bg.jpg)
    @Published var backgroundImage: UIImage? = nil {
        didSet { saveBackgroundImage() }
    }
    @Published var bgScale: CGFloat = 1.0 {
        didSet { defaults.set(Double(bgScale), forKey: "lm_bgScale") }
    }
    @Published var bgOffsetX: CGFloat = 0.0
    @Published var bgOffsetY: CGFloat = 0.0
    @Published var bgOpacity: Double = 0.55 {
        didSet { defaults.set(bgOpacity, forKey: "lm_bgOpacity") }
    }
    @Published var bgBlur: CGFloat = 0.0 {
        didSet { defaults.set(Double(bgBlur), forKey: "lm_bgBlur") }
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
        uiTimer = Timer.scheduledTimer(withTimeInterval: 0.033, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.pollVisualMeters()
        }
    }

    private func docsDir() -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    private func restorePersistedSettings() {
        isRestoring = true
        defer { isRestoring = false }
        if let raw = defaults.string(forKey: "lm_noteStyle"), let s = NoteBarStyle(rawValue: raw) { noteStyle = s }
        if let raw = defaults.string(forKey: "lm_themeMode"), let t = AppThemeMode(rawValue: raw) { themeMode = t }
        if defaults.object(forKey: "lm_lookahead") != nil { lookaheadSec = max(2.0, min(10.0, defaults.double(forKey: "lm_lookahead"))) }
        if defaults.object(forKey: "lm_enable3D") != nil { enable3D = defaults.bool(forKey: "lm_enable3D") }
        if defaults.object(forKey: "lm_cameraTilt") != nil { cameraTilt = defaults.double(forKey: "lm_cameraTilt") }
        if defaults.object(forKey: "lm_showSpectrum") != nil { showSpectrum = defaults.bool(forKey: "lm_showSpectrum") }
        if defaults.object(forKey: "lm_showStaff") != nil { showStaff = defaults.bool(forKey: "lm_showStaff") }
        if defaults.object(forKey: "lm_showVirtualInst") != nil { showVirtualInstruments = defaults.bool(forKey: "lm_showVirtualInst") }
        if defaults.object(forKey: "lm_showLyrics") != nil { showLyrics = defaults.bool(forKey: "lm_showLyrics") }
        if defaults.object(forKey: "lm_showKeyboard") != nil { showKeyboard = defaults.bool(forKey: "lm_showKeyboard") }
        if defaults.object(forKey: "lm_reverbWet") != nil { reverbWet = defaults.float(forKey: "lm_reverbWet") }
        if defaults.object(forKey: "lm_midiMasterVol") != nil { midiMasterVolume = defaults.float(forKey: "lm_midiMasterVol") }
        if defaults.object(forKey: "lm_bgScale") != nil { bgScale = CGFloat(defaults.double(forKey: "lm_bgScale")) }
        if defaults.object(forKey: "lm_bgOpacity") != nil { bgOpacity = defaults.double(forKey: "lm_bgOpacity") }
        if defaults.object(forKey: "lm_bgBlur") != nil { bgBlur = CGFloat(defaults.double(forKey: "lm_bgBlur")) }

        let bgUrl = docsDir().appendingPathComponent("custom_bg.jpg")
        if let data = try? Data(contentsOf: bgUrl), let img = UIImage(data: data) {
            backgroundImage = img
        }
    }

    private func saveBackgroundImage() {
        if isRestoring { return }
        let bgUrl = docsDir().appendingPathComponent("custom_bg.jpg")
        if let img = backgroundImage, let data = img.jpegData(compressionQuality: 0.85) {
            try? data.write(to: bgUrl)
        } else {
            try? FileManager.default.removeItem(at: bgUrl)
        }
    }

    private func saveSoundFontsList() {
        let records = soundFonts.map { SavedSoundFontRecord(fileName: URL(fileURLWithPath: $0.path).lastPathComponent, displayName: $0.name) }
        if let data = try? JSONEncoder().encode(records) {
            defaults.set(data, forKey: "lm_saved_sf2_list")
        }
        if let active = soundFonts.first(where: { $0.id == activeSfId }) {
            defaults.set(URL(fileURLWithPath: active.path).lastPathComponent, forKey: "lm_active_sf2_file")
        } else {
            defaults.removeObject(forKey: "lm_active_sf2_file")
        }
    }

    private func restoreSavedSoundFonts() {
        guard let data = defaults.data(forKey: "lm_saved_sf2_list"),
              let records = try? JSONDecoder().decode([SavedSoundFontRecord].self, from: data) else { return }
        let activeFile = defaults.string(forKey: "lm_active_sf2_file")
        for rec in records {
            let url = docsDir().appendingPathComponent(rec.fileName)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
            let sizeBytes = (attrs?[.size] as? NSNumber)?.doubleValue ?? 0
            let sfId = synth.loadSoundFont(atPath: url.path)
            if sfId > 0 {
                let name = synth.soundFontName(forId: sfId)
                let finalName = name.isEmpty ? rec.displayName : name
                soundFonts.append(SoundFontEntry(id: sfId, name: finalName, path: url.path, sizeMB: sizeBytes / (1024 * 1024)))
                if rec.fileName == activeFile || activeSfId < 0 {
                    synth.setDefaultSoundFont(sfId)
                    activeSfId = sfId
                    sf2Name = finalName
                }
            }
        }
    }

    private func pollVisualMeters() {
        var spec = [Float](repeating: 0, count: 32)
        var meters = [Float](repeating: 0, count: 32)
        synth.getSpectrum(&spec, count: 32)
        synth.getMeters(&meters)
        let voices = Int(synth.activeVoiceCount())

        lock.lock()
        let curPos = rtPositionSec
        let curPlay = rtPlaying
        lock.unlock()

        self.positionSec = curPos
        if self.isPlaying != curPlay { self.isPlaying = curPlay }
        self.spectrumBands = spec
        self.channelMeters = meters
        self.activeVoices = voices
    }

    private func setupAudioSessionAndEngine() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setPreferredSampleRate(Self.sampleRate)
        try? session.setPreferredIOBufferDuration(0.0058)
        try? session.setActive(true)

        synth.configureSampleRate(Float(Self.sampleRate))
        synth.setReverbWet(reverbWet)
        synth.setMasterGain(midiMasterVolume)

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
                if self.rtLoopEnabled && self.rtLoopEndSec > self.rtLoopStartSec + 0.5 && nextPos >= self.rtLoopEndSec {
                    self.rtPositionSec = self.rtLoopStartSec
                    self.synth.allNotesOffImmediate(true)
                    if let song = self.rtSong {
                        var idx = 0
                        while idx < song.events.count && song.events[idx].timeSec < self.rtLoopStartSec { idx += 1 }
                        self.eventIndex = idx
                    }
                } else {
                    self.rtPositionSec = nextPos
                    if nextPos >= self.rtDurationSec {
                        self.rtPlaying = false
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

            for f in 0..<frames {
                var sL = self.renderBuf[f * 2]
                var sR = self.renderBuf[f * 2 + 1]
                if audioAudible {
                    let tAudio = blockStart + (Double(f) / Self.sampleRate) * speed - aOff
                    if tAudio >= 0 {
                        let idx = Int(tAudio * Self.sampleRate)
                        if idx >= 0 && idx < aCount {
                            sL += self.audioSamplesL[idx] * aGain
                            sR += self.audioSamplesR[idx] * aGain
                        }
                    }
                }
                outL[f] = abs(sL) > 0.98 ? tanhf(sL) : sL
                outR[f] = abs(sR) > 0.98 ? tanhf(sR) : sR
            }
            self.lock.unlock()
            return noErr
        }

        sourceNode = node
        avEngine.attach(node)
        avEngine.connect(node, to: avEngine.mainMixerNode, format: format)
        try? avEngine.start()
    }

    func importFile(url: URL, expectedKind: String? = nil) {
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
            return
        }
        if accessed { url.stopAccessingSecurityScopedResource() }

        if ext == "sf2" || expectedKind == "sf2" {
            loadSoundFontFromLocal(dest: dest)
        } else if ext == "mid" || ext == "midi" || ext == "kar" || expectedKind == "midi" {
            loadMidiFromLocal(dest: dest)
        } else if ext == "lrc" || ext == "txt" || expectedKind == "lrc" {
            loadLyricsFromLocal(dest: dest)
        } else if ["mp3", "wav", "m4a", "aac", "flac", "aiff", "caf"].contains(ext) || expectedKind == "audio" {
            loadAudioTrackFromLocal(dest: dest)
        } else {
            statusMessage = "不支持的文件格式：.\(ext)"
        }
    }

    private func loadMidiFromLocal(dest: URL) {
        statusMessage = "正在解析 MIDI..."
        let title = dest.deletingPathExtension().lastPathComponent
        let fileName = dest.lastPathComponent
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            do {
                let data = try Data(contentsOf: dest)
                let parsed = try MidiParser.parse(data: data, title: title)
                DispatchQueue.main.async {
                    let totalDur = max(parsed.durationSec, max(0, self.audioDurationSec + self.audioOffsetSec))
                    self.lock.lock()
                    self.rtPlaying = false
                    self.synth.resetChannels()
                    for t in parsed.tracks {
                        self.synth.configureChannel(Int32(t.virtualChannel), isPercussion: t.isPercussion, bank: Int32(t.bank), program: Int32(t.program), sfId: self.activeSfId)
                    }
                    self.rtSong = parsed
                    self.rtTracks = parsed.tracks
                    self.rtPositionSec = 0.0
                    self.eventIndex = 0
                    self.rtLoopEnabled = false
                    self.rtLoopStartSec = 0.0
                    self.rtLoopEndSec = parsed.durationSec
                    self.rtDurationSec = totalDur
                    self.syncMixerLocked(tracksSnapshot: parsed.tracks)
                    self.rtPlaying = true
                    self.lock.unlock()
                    if !self.avEngine.isRunning { try? self.avEngine.start() }

                    self.song = parsed
                    self.tracks = parsed.tracks
                    self.positionSec = 0.0
                    self.loopEnabled = false
                    self.loopStartSec = 0.0
                    self.loopEndSec = parsed.durationSec
                    self.durationSec = totalDur
                    self.isPlaying = true
                    self.addToPlaylist(title: title, fileName: fileName)
                    self.statusMessage = "已加载：\(title)（\(parsed.tracks.count) 轨）"
                }
            } catch {
                DispatchQueue.main.async {
                    self.statusMessage = "MIDI 解析失败：\(error.localizedDescription)"
                }
            }
        }
    }

    func openPlaylistEntry(_ entry: PlaylistEntry) {
        let url = docsDir().appendingPathComponent(entry.fileName)
        if FileManager.default.fileExists(atPath: url.path) {
            loadMidiFromLocal(dest: url)
        } else {
            statusMessage = "文件不存在：\(entry.fileName)"
        }
    }

    private func loadSoundFontFromLocal(dest: URL) {
        let attrs = try? FileManager.default.attributesOfItem(atPath: dest.path)
        let sizeBytes = (attrs?[.size] as? NSNumber)?.doubleValue ?? 0
        let sfId = synth.loadSoundFont(atPath: dest.path)
        if sfId > 0 {
            synth.setDefaultSoundFont(sfId)
            activeSfId = sfId
            let name = synth.soundFontName(forId: sfId)
            sf2Name = name.isEmpty ? dest.deletingPathExtension().lastPathComponent : name
            soundFonts.removeAll { $0.path == dest.path }
            soundFonts.append(SoundFontEntry(id: sfId, name: sf2Name, path: dest.path, sizeMB: sizeBytes / (1024 * 1024)))
            saveSoundFontsList()
            statusMessage = "已加载 SF2：\(sf2Name)"
        } else {
            statusMessage = "SF2 加载失败：\(synth.lastError())"
        }
    }

    func selectSoundFont(_ entry: SoundFontEntry) {
        synth.setDefaultSoundFont(entry.id)
        activeSfId = entry.id
        sf2Name = entry.name
        saveSoundFontsList()
        statusMessage = "已切换音色库：\(entry.name)"
    }

    func removeSoundFont(_ entry: SoundFontEntry) {
        synth.unloadSoundFont(entry.id)
        soundFonts.removeAll { $0.id == entry.id }
        if activeSfId == entry.id {
            if let first = soundFonts.first {
                selectSoundFont(first)
            } else {
                activeSfId = -1
                sf2Name = "内置合成器 (未加载SF2)"
            }
        }
        saveSoundFontsList()
    }

    private func loadAudioTrackFromLocal(dest: URL) {
        statusMessage = "正在解码音频..."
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
                    let newDur = max(self.song?.durationSec ?? 0.0, max(0.0, aDur + self.audioOffsetSec))
                    self.lock.lock()
                    self.audioSamplesL = left
                    self.audioSamplesR = right
                    self.audioDurationSec = aDur
                    self.rtDurationSec = newDur
                    if self.rtSong == nil {
                        self.rtPositionSec = 0.0
                        self.rtPlaying = true
                    }
                    self.lock.unlock()

                    self.audioTrackName = dest.deletingPathExtension().lastPathComponent
                    self.durationSec = newDur
                    if self.song == nil {
                        self.positionSec = 0.0
                        self.isPlaying = true
                    }
                    self.statusMessage = "已导入音频：\(dest.lastPathComponent)"
                }
            } catch {
                DispatchQueue.main.async {
                    self.statusMessage = "音频解码失败：\(error.localizedDescription)"
                }
            }
        }
    }

    private func loadLyricsFromLocal(dest: URL) {
        if let str = try? String(contentsOf: dest, encoding: .utf8) {
            lyrics = LrcParser.parse(str)
            showLyrics = true
            statusMessage = "已加载歌词：\(lyrics.count) 行"
        } else {
            statusMessage = "歌词读取失败（请使用 UTF-8 编码）"
        }
    }

    func togglePlayPause() {
        lock.lock()
        rtPlaying.toggle()
        let nowPlaying = rtPlaying
        if !nowPlaying { synth.allNotesOffImmediate(false) }
        lock.unlock()
        if nowPlaying && !avEngine.isRunning { try? avEngine.start() }
        isPlaying = nowPlaying
    }

    func seek(to sec: Double) {
        lock.lock()
        let clamped = max(0.0, min(sec, rtDurationSec))
        rtPositionSec = clamped
        synth.allNotesOffImmediate(true)
        if let song = rtSong {
            var idx = 0
            while idx < song.events.count && song.events[idx].timeSec < clamped { idx += 1 }
            eventIndex = idx
        }
        lock.unlock()
        positionSec = clamped
    }

    func setTrackProgram(trackIndex: Int, program: Int) {
        guard tracks.indices.contains(trackIndex) else { return }
        tracks[trackIndex].program = program
        let t = tracks[trackIndex]
        lock.lock()
        rtTracks = tracks
        synth.sendProgramChangeCh(Int32(t.virtualChannel), bank: Int32(t.bank), program: Int32(program))
        lock.unlock()
    }

    func updateReverb(_ wet: Float) {
        reverbWet = wet
        synth.setReverbWet(wet)
    }

    func syncMixer() {
        let snapshot = tracks
        let mVol = midiMasterVolume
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
        let mVol = masterVol ?? midiMasterVolume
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
            synth.triggerNote(onCh: Int32(ev.virtualChannel), key: Int32(key), velocity: Int32(ev.data2))
        case .noteOff:
            synth.triggerNoteOffCh(Int32(ev.virtualChannel), key: Int32(key))
        case .controlChange:
            synth.sendControlChangeCh(Int32(ev.virtualChannel), cc: Int32(ev.data1), value: Int32(ev.data2))
        case .programChange:
            synth.sendProgramChangeCh(Int32(ev.virtualChannel), bank: ev.isPercussion ? 128 : 0, program: Int32(ev.data1))
        case .pitchBend:
            synth.sendPitchBendCh(Int32(ev.virtualChannel), value14: Int32(ev.data1))
        }
    }

    func manualNoteOn(pitch: Int) { synth.triggerNote(onCh: 0, key: Int32(pitch), velocity: 108) }
    func manualNoteOff(pitch: Int) { synth.triggerNoteOffCh(0, key: Int32(pitch)) }

    private func addToPlaylist(title: String, fileName: String) {
        if !playlist.contains(where: { $0.fileName == fileName }) {
            playlist.insert(PlaylistEntry(id: UUID(), title: title, fileName: fileName, isFavorite: false), at: 0)
            savePlaylist()
        }
    }

    func toggleFavorite(_ entry: PlaylistEntry) {
        if let idx = playlist.firstIndex(where: { $0.id == entry.id }) {
            playlist[idx].isFavorite.toggle()
            savePlaylist()
        }
    }

    private func savePlaylist() {
        if let data = try? JSONEncoder().encode(playlist) {
            defaults.set(data, forKey: "LuminaMIDI_Playlist_v2")
        }
    }

    private func loadSavedPlaylist() {
        if let data = defaults.data(forKey: "LuminaMIDI_Playlist_v2"),
           let items = try? JSONDecoder().decode([PlaylistEntry].self, from: data) {
            playlist = items
        }
    }
}
