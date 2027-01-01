import Foundation
import SwiftUI

enum PianoRollMode: String, CaseIterable, Identifiable {
    case waterfall = "竖排瀑布流"
    case horizontal = "横排钢琴窗"
    var id: String { rawValue }
}

enum PianoView3D: String, CaseIterable, Identifiable {
    case flat2D = "2D 平面"
    case stage3D = "舞台透视 3D"
    case cockpit3D = "沉浸仰角 3D"
    case orbit3D = "动态微倾 3D"
    case free3D = "自由视角 3D"
    var id: String { rawValue }
}

enum NoteBarStyle: String, CaseIterable, Identifiable {
    case rectangle = "经典矩形"
    case rounded = "小圆角"
    case meteor = "炫酷流星"
    case kimiMeteor = "星陨流星"
    var id: String { rawValue }
}

enum NoteColorPalette: String, CaseIterable, Identifiable {
    case morandi = "莫兰迪矿物"
    case neonCyber = "赛博霓虹"
    case sakuraPastel = "樱花马卡龙"
    case amberSunset = "琥珀落日"
    case emeraldForest = "森系翡翠"
    case classicRainbow = "经典彩虹"
    var id: String { rawValue }
}

enum VisualizerStyle: String, CaseIterable, Identifiable {
    case glassBars = "磨砂频谱"
    case silkWave = "丝绸波形"
    case radialHalo = "悬浮星环"
    var id: String { rawValue }
}

enum StagePanelTab: String, CaseIterable, Identifiable {
    case none = "隐藏"
    case staff = "五线谱"
    case guitar = "虚拟吉他"
    case bass = "虚拟贝斯"
    case drums = "虚拟架子鼓"
    var id: String { rawValue }
}

enum PlayMode: String, CaseIterable, Identifiable {
    case sequential = "顺序播放"
    case singleLoop = "单曲循环"
    case shuffle = "随机播放"
    var id: String { rawValue }
}

enum MidiEventType {
    case noteOn, noteOff, controlChange, programChange, pitchBend
}

struct MidiEvent {
    let timeSec: Double
    let trackIndex: Int
    let virtualChannel: Int
    let isPercussion: Bool
    let type: MidiEventType
    let data1: Int
    let data2: Int
}

struct MidiNote: Identifiable {
    let id = UUID()
    let startSec: Double
    let endSec: Double
    let pitch: Int
    let velocity: Int
    let trackIndex: Int
    let isPercussion: Bool
}

struct TempoPoint {
    let tick: Int64
    let timeSec: Double
    let bpm: Double
    let microsPerQuarter: Int
}

struct KeySignatureInfo {
    var fifths: Int = 0
    var isMinor: Bool = false
    var displayName: String = "C 大调"
}

struct LrcLine: Identifiable {
    let id = UUID()
    let timeSec: Double
    let text: String
}

struct MidiTrackInfo: Identifiable {
    let id: Int
    let virtualChannel: Int
    let name: String
    let isPercussion: Bool
    var program: Int
    var bank: Int
    let noteCount: Int
    var volume: Float = 1.0
    var muted: Bool = false
    var solo: Bool = false
    var visible: Bool = true
    var sfId: Int32 = -1
    var sfName: String = "默认音色库"
    var instrumentName: String = ""
    var programOverridden: Bool = false
    var color: Color
}

struct MidiSong {
    let title: String
    let ppqn: Int
    let durationSec: Double
    let initialBpm: Double
    let timeSigNum: Int
    let timeSigDen: Int
    let keySignature: KeySignatureInfo
    let tracks: [MidiTrackInfo]
    let events: [MidiEvent]
    let notes: [MidiNote]
    let tempoMap: [TempoPoint]
    let minPitch: Int
    let maxPitch: Int
    let embeddedLyrics: [LrcLine]
}

struct Sf2Preset: Identifiable, Hashable {
    var id: String { "\(bank):\(program):\(name)" }
    let bank: Int
    let program: Int
    let name: String
}

struct SoundFontEntry: Identifiable {
    let id: Int32
    let fileName: String
    let name: String
    let path: String
    let sizeMB: Double
    let presets: [Sf2Preset]
}

struct PlaylistEntry: Identifiable, Codable, Equatable {
    let id: UUID
    let title: String
    let fileName: String
    var isFavorite: Bool
}

struct SavedSoundFontRecord: Codable, Equatable {
    let fileName: String
    let displayName: String
}

struct SavedAudioTrackRecord: Codable, Equatable {
    let fileName: String
    let displayName: String
    let volume: Float
    let offsetSec: Double
    let muted: Bool
    let solo: Bool
}

struct SavedTrackInstrumentRecord: Codable, Equatable {
    let trackIndex: Int
    let sfFileName: String // empty string means default SoundFont
    let sfName: String
    let bank: Int
    let program: Int
    let instrumentName: String
}
