import Foundation
import AVFoundation
import Combine

final class IOSAudioEngine: ObservableObject {
    static let sampleRate: Double = 44100.0

    private let synth = LuminaSynthBridge.shared()
    private let avEngine = AVAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private let lock = NSLock()

    @Published var song: MidiSong?
    @Published var tracks: [MidiTrackInfo] = []
    @Published var isPlaying: Bool = false
    @Published var positionSec: Double = 0.0
    @Published var durationSec: Double = 1.0
    @Published var sf2Name: String = "内置合成器 (未加载SF2)"
    @Published var statusMessage: String = ""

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

    private var audioSamplesL: [Float] = []
    private var audioSamplesR: [Float] = []
    private var audioDurationSec: Double = 0.0
    private var eventIndex: Int = 0
    private var renderBuf: [Float] = Array(repeating: 0, count: 4096)
    private var uiTimer: Timer?

    init() {
        setupAudioSessionAndEngine()
        uiTimer = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.objectWillChange.send()
        }
    }

    private func setupAudioSessionAndEngine() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setPreferredSampleRate(Self.sampleRate)
        try? session.setPreferredIOBufferDuration(0.0058) // ~256 frames low latency
        try? session.setActive(true)

        synth.initWithSampleRate(Float(Self.sampleRate))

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
            let dt = Double(frames) / Self.sampleRate

            if playing {
                let nextPos = blockStart + dt
                if let song = self.song {
                    while self.eventIndex < song.events.count && song.events[self.eventIndex].timeSec <= nextPos {
                        let ev = song.events[self.eventIndex]
                        self.eventIndex += 1
                        self.dispatchEventLocked(ev)
                    }
                }
                self.positionSec = nextPos
                if nextPos >= self.durationSec {
                    self.isPlaying = false
                    self.synth.allNotesOffImmediate(false)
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
                    let tAudio = blockStart + Double(f) / Self.sampleRate - aOff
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

    func loadMidi(url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let parsed = try MidiParser.parse(data: data, title: url.deletingPathExtension().lastPathComponent)
            lock.lock()
            self.isPlaying = false
            self.synth.resetChannels()
            for t in parsed.tracks {
                self.synth.configureChannel(Int32(t.virtualChannel), isPercussion: t.isPercussion, bank: Int32(t.initialBank), program: Int32(t.initialProgram), sfId: -1)
            }
            self.song = parsed
            self.tracks = parsed.tracks
            self.positionSec = 0.0
            self.eventIndex = 0
            self.durationSec = max(parsed.durationSec, max(0, self.audioDurationSec + self.audioOffsetSec))
            self.syncMixerLocked()
            self.isPlaying = true
            self.lock.unlock()
            statusMessage = "已加载 MIDI：\(parsed.title)"
        } catch {
            statusMessage = "MIDI 解析失败：\(error.localizedDescription)"
        }
    }

    func loadSoundFont(url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        // Copy to app Documents so mmap remains valid after security-scoped access ends
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dest = docs.appendingPathComponent(url.lastPathComponent)
        try? FileManager.default.removeItem(at: dest)
        do {
            try FileManager.default.copyItem(at: url, to: dest)
            let sfId = synth.loadSoundFont(atPath: dest.path)
            if sfId > 0 {
                synth.setDefaultSoundFont(sfId)
                sf2Name = synth.soundFontName(forId: sfId)
                statusMessage = "已加载 SF2：\(sf2Name)"
            } else {
                statusMessage = "SF2 加载失败：\(synth.lastError())"
            }
        } catch {
            statusMessage = "SF2 复制失败：\(error.localizedDescription)"
        }
    }

    func loadAudioTrack(url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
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
        switch ev.type {
        case .noteOn: synth.note(onChannel: Int32(ev.virtualChannel), key: Int32(ev.data1), velocity: Int32(ev.data2))
        case .noteOff: synth.noteOffChannel(Int32(ev.virtualChannel), key: Int32(ev.data1))
        case .controlChange: synth.controlChangeChannel(Int32(ev.virtualChannel), cc: Int32(ev.data1), value: Int32(ev.data2))
        case .programChange: synth.programChangeChannel(Int32(ev.virtualChannel), bank: ev.isPercussion ? 128 : 0, program: Int32(ev.data1))
        case .pitchBend: synth.pitchBendChannel(Int32(ev.virtualChannel), value14: Int32(ev.data1))
        }
    }

    func manualNoteOn(pitch: Int) { synth.note(onChannel: 0, key: Int32(pitch), velocity: 108) }
    func manualNoteOff(pitch: Int) { synth.noteOffChannel(0, key: Int32(pitch)) }
}
