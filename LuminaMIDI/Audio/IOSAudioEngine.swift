import Foundation
import AVFoundation
import Combine
import SwiftUI

final class IOSAudioEngine: ObservableObject {
    static let sampleRate: Double = 44100.0

    private let synth = LuminaSynthBridge.shared()
    private let avEngine = AVAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private let lock = NSLock()

    // Core Song & Playback State
    @Published var song: MidiSong?
    @Published var tracks: [MidiTrackInfo] = []
    @Published var isPlaying: Bool = false
    @Published var positionSec: Double = 0.0
    @Published var durationSec: Double = 1.0
    @Published var playbackSpeed: Double = 1.0
    @Published var transposeSemitones: Int = 0
    @Published var reverbWet: Float = 0.28
    @Published var loopEnabled: Bool = false
    @Published var loopStartSec: Double = 0.0
    @Published var loopEndSec: Double = 0.0
    @Published var statusMessage: String = "就绪 — 请点击顶栏导入 MIDI / SF2"

    // SoundFonts & Playlist
    @Published var soundFonts: [SoundFontEntry] = []
    @Published var activeSfId: Int32 = -1
    @Published var sf2Name: String = "内置合成器 (未加载SF2)"
    @Published var playlist: [PlaylistEntry] = []

    // MIDI Master Bus (0% - 300%)
    @Published var midiMasterVolume: Float = 1.0
    @Published var midiMasterMuted: Bool = false
    @Published var midiMasterSolo: Bool = false

    // Backing Audio Track (MP3 / WAV / M4A / FLAC)
    @Published var audioTrackName: String? = nil
    @Published var audioVolume: Float = 1.0
    @Published var audioMuted: Bool = false
    @Published var audioSolo: Bool = false
    @Published var audioOffsetSec: Double = 0.0

    // Lyrics & Visual Real-Time State
    @Published var lyrics: [LrcLine] = []
    @Published var spectrumBands: [Float] = Array(repeating: 0, count: 32)
    @Published var channelMeters: [Float] = Array(repeating: 0, count: 32)
    @Published var activeVoices: Int = 0

    // Visual & Layout Settings
    @Published var noteStyle: NoteBarStyle = .kimiMeteor
    @Published var themeMode: AppThemeMode = .dark
    @Published var lookaheadSec: Double = 5.0
    @Published var enable3D: Bool = true
    @Published var cameraTilt: Double = 0.42      // 0 (2D) ~ 0.85 (steep 3D)
    @Published var cameraYaw: Double = 0.0        // -0.5 ~ +0.5 free rotation
    @Published var showSpectrum: Bool = true
    @Published var showStaff: Bool = false
    @Published var showVirtualInstruments: Bool = false
    @Published var showLyrics: Bool = true
    @Published var showKeyboard: Bool = true

    // Custom Background Image
    @Published var backgroundImage: UIImage? = nil
    @Published var bgScale: CGFloat = 1.0
    @Published var bgOffsetX: CGFloat = 0.0
    @Published var bgOffsetY: CGFloat = 0.0
    @Published var bgOpacity: Double = 0.55
    @Published var bgBlur: CGFloat = 0.0

    private var audioSamplesL: [Float] = []
    private var audioSamplesR: [Float] = []
    private var audioDurationSec: Double = 0.0
    private var eventIndex: Int = 0
    private var renderBuf: [Float] = Array(repeating: 0, count: 4096)
    private var uiTimer: Timer?

    init() {
        loadSavedPlaylist()
        setupAudioSessionAndEngine()
        uiTimer = Timer.scheduledTimer(withTimeInterval: 0.033, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.pollVisualMeters()
        }
    }

    private func pollVisualMeters() {
        var spec = [Float](repeating: 0, count: 32)
        var meters = [Float](repeating: 0, count: 32)
        synth.getSpectrum(&spec, count: 32)
        synth.getMeters(&meters)
        let voices = Int(synth.activeVoiceCount())
        self.spectrumBands = spec
        self.channelMeters = meters
        self.activeVoices = voices
        self.objectWillChange.send()
    }

    private func setupAudioSessionAndEngine() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setPreferredSampleRate(Self.sampleRate)
        try? session.setPreferredIOBufferDuration(0.0058)
        try? session.setActive(true)

        synth.configureSampleRate(Float(Self.sampleRate))
        synth.setReverbWet(reverbWet)

        let format = AVAudioFormat(standardFormatWithSampleRate: Self.sampleRate, channels: 2)!
        let node = AVAudioSourceNode(format: format) { [weak self] _, _, frameCount, audioBufferList -> OSStatus in
            guard let self = self else { return noErr }
            let frames = Int(frameCount)
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            guard abl.count >= 2,
                  let outL = abl[0].mData?.assumingMemoryBound(to: Float.self),
                  let outR = abl[1].mData?.assumingMemoryBound(to: Float.self) else { return noErr }

            self.lock.lock()
            let playing = self.isPlaying
            let blockStart = self.positionSec
            let speed = max(0.25, min(2.0, self.playbackSpeed))
            let dt = (Double(frames) / Self.sampleRate) * speed

            if playing {
                let nextPos = blockStart + dt
                if let song = self.song {
                    while self.eventIndex < song.events.count && song.events[self.eventIndex].timeSec <= nextPos {
                        let ev = song.events[self.eventIndex]
                        self.eventIndex += 1
                        self.dispatchEventLocked(ev)
                    }
                }
                if self.loopEnabled && self.loopEndSec > self.loopStartSec + 0.5 && nextPos >= self.loopEndSec {
                    self.positionSec = self.loopStartSec
                    self.synth.allNotesOffImmediate(true)
                    if let song = self.song {
                        var idx = 0
                        while idx < song.events.count && song.events[idx].timeSec < self.loopStartSec { idx += 1 }
                        self.eventIndex = idx
                    }
                } else {
                    self.positionSec = nextPos
                    if nextPos >= self.durationSec {
                        self.isPlaying = false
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
            let anySolo = self.midiMasterSolo || self.audioSolo || self.tracks.contains { $0.solo }
            let audioAudible = playing && hasAudio && !self.audioMuted && (!anySolo || self.audioSolo)
            let aGain = self.audioVolume
            let aOff = self.audioOffsetSec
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

    private func docsDir() -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    func importFile(url: URL, expectedKind: String? = nil) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let ext = url.pathExtension.lowercased()

        if ext == "sf2" || expectedKind == "sf2" {
            loadSoundFontInternal(url: url)
        } else if ext == "mid" || ext == "midi" || ext == "kar" || expectedKind == "midi" {
            loadMidiInternal(url: url)
        } else if ext == "lrc" || ext == "txt" || expectedKind == "lrc" {
            loadLyricsInternal(url: url)
        } else if ["mp3", "wav", "m4a", "aac", "flac", "aiff", "caf"].contains(ext) || expectedKind == "audio" {
            loadAudioTrackInternal(url: url)
        } else {
            statusMessage = "不支持的文件格式：.\(ext)"
        }
    }

    private func loadMidiInternal(url: URL) {
        do {
            let dest = docsDir().appendingPathComponent(url.lastPathComponent)
            if url != dest {
                try? FileManager.default.removeItem(at: dest)
                try FileManager.default.copyItem(at: url, to: dest)
            }
            let data = try Data(contentsOf: dest)
            let title = url.deletingPathExtension().lastPathComponent
            let parsed = try MidiParser.parse(data: data, title: title)

            lock.lock()
            self.isPlaying = false
            self.synth.resetChannels()
            for t in parsed.tracks {
                self.synth.configureChannel(Int32(t.virtualChannel), isPercussion: t.isPercussion, bank: Int32(t.bank), program: Int32(t.program), sfId: self.activeSfId)
            }
            self.song = parsed
            self.tracks = parsed.tracks
            self.positionSec = 0.0
            self.eventIndex = 0
            self.loopEnabled = false
            self.loopStartSec = 0.0
            self.loopEndSec = parsed.durationSec
            self.durationSec = max(parsed.durationSec, max(0, self.audioDurationSec + self.audioOffsetSec))
            self.syncMixerLocked()
            self.isPlaying = true
            self.lock.unlock()

            addToPlaylist(title: title, fileName: dest.lastPathComponent)
            statusMessage = "已加载 MIDI：\(title)（\(parsed.tracks.count) 轨）"
        } catch {
            statusMessage = "MIDI 解析失败：\(error.localizedDescription)"
        }
    }

    func openPlaylistEntry(_ entry: PlaylistEntry) {
        let url = docsDir().appendingPathComponent(entry.fileName)
        if FileManager.default.fileExists(atPath: url.path) {
            loadMidiInternal(url: url)
        } else {
            statusMessage = "文件不存在：\(entry.fileName)"
        }
    }

    private func loadSoundFontInternal(url: URL) {
        let dest = docsDir().appendingPathComponent(url.lastPathComponent)
        do {
            if url != dest {
                try? FileManager.default.removeItem(at: dest)
                try FileManager.default.copyItem(at: url, to: dest)
            }
            let attrs = try? FileManager.default.attributesOfItem(atPath: dest.path)
            let sizeBytes = (attrs?[.size] as? NSNumber)?.doubleValue ?? 0
            let sfId = synth.loadSoundFont(atPath: dest.path)
            if sfId > 0 {
                synth.setDefaultSoundFont(sfId)
                activeSfId = sfId
                let name = synth.soundFontName(forId: sfId)
                sf2Name = name.isEmpty ? url.deletingPathExtension().lastPathComponent : name
                soundFonts.removeAll { $0.path == dest.path }
                soundFonts.append(SoundFontEntry(id: sfId, name: sf2Name, path: dest.path, sizeMB: sizeBytes / (1024 * 1024)))
                statusMessage = "已加载 SF2：\(sf2Name)"
            } else {
                statusMessage = "SF2 加载失败：\(synth.lastError())"
            }
        } catch {
            statusMessage = "SF2 复制失败：\(error.localizedDescription)"
        }
    }

    func selectSoundFont(_ entry: SoundFontEntry) {
        synth.setDefaultSoundFont(entry.id)
        activeSfId = entry.id
        sf2Name = entry.name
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
    }

    private func loadAudioTrackInternal(url: URL) {
        do {
            let file = try AVAudioFile(forReading: url)
            let targetFmt = AVAudioFormat(standardFormatWithSampleRate: Self.sampleRate, channels: 2)!
            let ratio = Self.sampleRate / file.processingFormat.sampleRate
            let outFrames = AVAudioFrameCount(Double(file.length) * ratio) + 1024
            guard let inBuf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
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

            lock.lock()
            self.audioSamplesL = left
            self.audioSamplesR = right
            self.audioDurationSec = Double(n) / Self.sampleRate
            self.audioTrackName = url.deletingPathExtension().lastPathComponent
            self.durationSec = max(self.song?.durationSec ?? 0.0, max(0.0, self.audioDurationSec + self.audioOffsetSec))
            if self.song == nil {
                self.positionSec = 0.0
                self.isPlaying = true
            }
            self.lock.unlock()
            statusMessage = "已导入音频：\(url.lastPathComponent)"
        } catch {
            statusMessage = "音频解码失败：\(error.localizedDescription)"
        }
    }

    private func loadLyricsInternal(url: URL) {
        if let str = try? String(contentsOf: url, encoding: .utf8) {
            lyrics = LrcParser.parse(str)
            showLyrics = true
            statusMessage = "已加载歌词：\(lyrics.count) 行"
        } else {
            statusMessage = "歌词读取失败（请使用 UTF-8 编码）"
        }
    }

    func togglePlayPause() {
        lock.lock()
        isPlaying.toggle()
        if !isPlaying { synth.allNotesOffImmediate(false) }
        lock.unlock()
    }

    func seek(to sec: Double) {
        lock.lock()
        let clamped = max(0.0, min(sec, durationSec))
        positionSec = clamped
        synth.allNotesOffImmediate(true)
        if let song = song {
            var idx = 0
            while idx < song.events.count && song.events[idx].timeSec < clamped { idx += 1 }
            eventIndex = idx
        }
        lock.unlock()
    }

    func setTrackProgram(trackIndex: Int, program: Int) {
        guard tracks.indices.contains(trackIndex) else { return }
        lock.lock()
        tracks[trackIndex].program = program
        let t = tracks[trackIndex]
        synth.sendProgramChangeCh(Int32(t.virtualChannel), bank: Int32(t.bank), program: Int32(program))
        lock.unlock()
    }

    func updateReverb(_ wet: Float) {
        reverbWet = wet
        synth.setReverbWet(wet)
    }

    func syncMixer() {
        lock.lock()
        syncMixerLocked()
        lock.unlock()
    }

    private func syncMixerLocked() {
        let anyMidiSolo = tracks.contains { $0.solo }
        let anySolo = anyMidiSolo || midiMasterSolo || audioSolo
        synth.setMasterGain(min(3.0, max(0.0, midiMasterVolume)))
        for t in tracks {
            let allowed = !anySolo || t.solo || (midiMasterSolo && !anyMidiSolo)
            let effMute = midiMasterMuted || t.muted || !allowed
            synth.setChannelMuted(Int32(t.virtualChannel), muted: effMute)
            synth.setChannelGain(Int32(t.virtualChannel), gain: min(3.0, max(0.0, t.volume)))
        }
    }

    private func dispatchEventLocked(_ ev: MidiEvent) {
        let key = ev.isPercussion ? ev.data1 : max(0, min(127, ev.data1 + transposeSemitones))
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

    // Playlist Persistence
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
            UserDefaults.standard.set(data, forKey: "LuminaMIDI_Playlist_v2")
        }
    }

    private func loadSavedPlaylist() {
        if let data = UserDefaults.standard.data(forKey: "LuminaMIDI_Playlist_v2"),
           let items = try? JSONDecoder().decode([PlaylistEntry].self, from: data) {
            playlist = items
        }
    }
}
