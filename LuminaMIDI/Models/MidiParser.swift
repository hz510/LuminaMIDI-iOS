import Foundation
import SwiftUI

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
    var color: Color
}

struct MidiSong {
    let title: String
    let durationSec: Double
    let initialBpm: Double
    let tracks: [MidiTrackInfo]
    let events: [MidiEvent]
    let notes: [MidiNote]
}

struct SoundFontEntry: Identifiable {
    let id: Int32
    let name: String
    let path: String
    let sizeMB: Double
}

struct PlaylistEntry: Identifiable, Codable, Equatable {
    let id: UUID
    let title: String
    let fileName: String
    var isFavorite: Bool
}

enum NoteBarStyle: String, CaseIterable, Identifiable {
    case kimiMeteor = "星陨流星 (你的名字)"
    case classic = "经典圆角"
    case neon = "霓虹辉光"
    case glass = "磨砂玻璃"
    case minimal = "极简线条"
    var id: String { rawValue }
}

enum AppThemeMode: String, CaseIterable, Identifiable {
    case dark = "深邃夜空"
    case light = "纯净白昼"
    var id: String { rawValue }
}

enum MidiParser {
    static let trackPalette: [Color] = [
        Color(red: 0.45, green: 0.78, blue: 0.98),
        Color(red: 0.98, green: 0.56, blue: 0.72),
        Color(red: 0.62, green: 0.88, blue: 0.68),
        Color(red: 0.99, green: 0.78, blue: 0.45),
        Color(red: 0.75, green: 0.62, blue: 0.98),
        Color(red: 0.96, green: 0.52, blue: 0.46),
        Color(red: 0.42, green: 0.86, blue: 0.85),
        Color(red: 0.92, green: 0.84, blue: 0.52)
    ]

    static func parse(data: Data, title: String) throws -> MidiSong {
        let bytes = [UInt8](data)
        guard bytes.count >= 14,
              bytes[0] == 0x4D, bytes[1] == 0x54, bytes[2] == 0x68, bytes[3] == 0x64 else {
            throw NSError(domain: "MidiParser", code: 1, userInfo: [NSLocalizedDescriptionKey: "无效的 MIDI 文件头 (非 MThd)"])
        }

        func readU16(_ p: Int) -> Int {
            guard p >= 0 && p + 1 < bytes.count else { return 0 }
            return (Int(bytes[p]) << 8) | Int(bytes[p + 1])
        }
        func readU32(_ p: Int) -> Int {
            guard p >= 0 && p + 3 < bytes.count else { return 0 }
            return (Int(bytes[p]) << 24) | (Int(bytes[p + 1]) << 16) | (Int(bytes[p + 2]) << 8) | Int(bytes[p + 3])
        }
        func readVlq(_ start: Int, _ end: Int) -> (Int64, Int) {
            var p = start
            var v: Int64 = 0
            var count = 0
            while p < end && count < 8 {
                let b = bytes[p]; p += 1; count += 1
                v = (v &<< 7) | Int64(b & 0x7F)
                if (b & 0x80) == 0 { break }
            }
            return (max(0, v), p)
        }

        let hdrLen = max(6, readU32(4))
        let numTracks = max(1, readU16(10))
        let division = readU16(12)
        let ppqn = (division & 0x8000) == 0 ? max(1, division) : 480
        var pos = min(bytes.count, 8 + hdrLen)

        struct RawEv { let tick: Int64; let status: Int; let d1: Int; let d2: Int }
        var rawTempos: [(Int64, Int)] = []
        var rawTracks: [(String, [RawEv])] = []

        for _ in 0..<numTracks {
            // Skip any non-MTrk padding bytes safely
            while pos + 8 <= bytes.count &&
                  !(bytes[pos] == 0x4D && bytes[pos + 1] == 0x54 && bytes[pos + 2] == 0x72 && bytes[pos + 3] == 0x6B) {
                pos += 1
            }
            guard pos + 8 <= bytes.count else { break }
            let trkLen = readU32(pos + 4)
            pos += 8
            let safeTrkLen = max(0, min(trkLen, bytes.count - pos))
            let end = pos + safeTrkLen
            var tick: Int64 = 0
            var running = 0
            var trkName = ""
            var evs: [RawEv] = []

            while pos < end {
                let (delta, p1) = readVlq(pos, end)
                pos = p1
                tick &+= delta
                if tick < 0 { tick = 0 }
                if pos >= end { break }
                let b = Int(bytes[pos])
                if b == 0xFF {
                    pos += 1
                    if pos >= end { break }
                    let meta = Int(bytes[pos]); pos += 1
                    let (len, p2) = readVlq(pos, end)
                    pos = p2
                    let safeLen = Int(min(max(0, len), Int64(max(0, end - pos))))
                    let mEnd = pos + safeLen
                    if meta == 0x03 && mEnd > pos && trkName.isEmpty {
                        trkName = String(bytes: bytes[pos..<mEnd], encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    } else if meta == 0x51 && mEnd - pos >= 3 {
                        let us = (Int(bytes[pos]) << 16) | (Int(bytes[pos + 1]) << 8) | Int(bytes[pos + 2])
                        if us > 0 { rawTempos.append((tick, us)) }
                    }
                    pos = mEnd
                    running = 0
                } else if b == 0xF0 || b == 0xF7 {
                    pos += 1
                    let (len, p2) = readVlq(pos, end)
                    let safeLen = Int(min(max(0, len), Int64(max(0, end - p2))))
                    pos = p2 + safeLen
                    running = 0
                } else {
                    let st: Int
                    if (b & 0x80) != 0 { st = b; running = b; pos += 1 } else { st = running }
                    let kind = st & 0xF0
                    if kind < 0x80 || kind >= 0xF0 {
                        if (b & 0x80) == 0 { pos += 1 }
                        continue
                    }
                    if kind == 0xC0 || kind == 0xD0 {
                        if pos >= end { break }
                        let d1 = Int(bytes[pos]) & 0x7F; pos += 1
                        evs.append(RawEv(tick: tick, status: st, d1: d1, d2: 0))
                    } else {
                        if pos + 1 >= end { break }
                        let d1 = Int(bytes[pos]) & 0x7F
                        let d2 = Int(bytes[pos + 1]) & 0x7F
                        pos += 2
                        evs.append(RawEv(tick: tick, status: st, d1: d1, d2: d2))
                    }
                }
            }
            pos = end
            rawTracks.append((trkName, evs))
        }

        // Build tempoMap safely — NEVER allow tempoMap to remain empty when tick 0 has a Set-Tempo event!
        rawTempos.sort { $0.0 < $1.0 }
        var tempoMap: [(tick: Int64, sec: Double, us: Int)] = []
        if rawTempos.isEmpty || rawTempos[0].0 > 0 {
            tempoMap.append((0, 0.0, 500_000))
        }
        for (tTick, us) in rawTempos {
            if let last = tempoMap.last {
                let sec = last.sec + Double(max(0, tTick - last.tick)) * Double(last.us) / (Double(ppqn) * 1_000_000.0)
                if tTick == last.tick {
                    tempoMap[tempoMap.count - 1] = (tTick, sec, us)
                } else {
                    tempoMap.append((tTick, sec, us))
                }
            } else {
                tempoMap.append((tTick, 0.0, us))
            }
        }
        if tempoMap.isEmpty {
            tempoMap.append((0, 0.0, 500_000))
        }

        func tickToSec(_ tick: Int64) -> Double {
            guard !tempoMap.isEmpty else { return 0.0 }
            var lo = 0, hi = tempoMap.count - 1
            while lo < hi {
                let mid = (lo + hi + 1) >> 1
                if tempoMap[mid].tick <= tick { lo = mid } else { hi = mid - 1 }
            }
            let tp = tempoMap[lo]
            return max(0.0, tp.sec + Double(tick - tp.tick) * Double(tp.us) / (Double(ppqn) * 1_000_000.0))
        }

        var tracks: [MidiTrackInfo] = []
        var allEvents: [MidiEvent] = []
        var allNotes: [MidiNote] = []
        var maxSec = 1.0

        for (name, evs) in rawTracks {
            let noteCount = evs.filter { ($0.status & 0xF0) == 0x90 && $0.d2 > 0 }.count
            if noteCount == 0 { continue }
            let tIdx = tracks.count
            let vCh = tIdx % 32
            let isPerc = evs.contains { ($0.status & 0xF0) == 0x90 && ($0.status & 0x0F) == 9 }
            let firstProg = evs.first { ($0.status & 0xF0) == 0xC0 }?.d1 ?? 0
            let disp = name.isEmpty ? (isPerc ? "Drums" : GmInstruments.name(for: firstProg, isPercussion: isPerc)) : name
            tracks.append(MidiTrackInfo(
                id: tIdx,
                virtualChannel: vCh,
                name: disp,
                isPercussion: isPerc,
                program: firstProg,
                bank: isPerc ? 128 : 0,
                noteCount: noteCount,
                color: trackPalette[tIdx % trackPalette.count]
            ))

            var active: [Int: (Double, Int, Int, Bool)] = [:]
            for ev in evs {
                let sec = tickToSec(ev.tick)
                if sec > maxSec { maxSec = sec }
                let evCh = ev.status & 0x0F
                let evPerc = isPerc || (evCh == 9)
                let key = (evCh << 8) | ev.d1
                switch ev.status & 0xF0 {
                case 0x90:
                    if ev.d2 > 0 {
                        if let prev = active.removeValue(forKey: key) {
                            allNotes.append(MidiNote(startSec: prev.0, endSec: max(prev.0 + 0.03, sec), pitch: prev.2, velocity: prev.1, trackIndex: tIdx, isPercussion: prev.3))
                            allEvents.append(MidiEvent(timeSec: sec, trackIndex: tIdx, virtualChannel: vCh, isPercussion: evPerc, type: .noteOff, data1: ev.d1, data2: 0))
                        }
                        active[key] = (sec, ev.d2, ev.d1, evPerc)
                        allEvents.append(MidiEvent(timeSec: sec, trackIndex: tIdx, virtualChannel: vCh, isPercussion: evPerc, type: .noteOn, data1: ev.d1, data2: ev.d2))
                    } else {
                        if let prev = active.removeValue(forKey: key) {
                            allNotes.append(MidiNote(startSec: prev.0, endSec: max(prev.0 + 0.03, sec), pitch: prev.2, velocity: prev.1, trackIndex: tIdx, isPercussion: prev.3))
                        }
                        allEvents.append(MidiEvent(timeSec: sec, trackIndex: tIdx, virtualChannel: vCh, isPercussion: evPerc, type: .noteOff, data1: ev.d1, data2: 0))
                    }
                case 0x80:
                    if let prev = active.removeValue(forKey: key) {
                        allNotes.append(MidiNote(startSec: prev.0, endSec: max(prev.0 + 0.03, sec), pitch: prev.2, velocity: prev.1, trackIndex: tIdx, isPercussion: prev.3))
                    }
                    allEvents.append(MidiEvent(timeSec: sec, trackIndex: tIdx, virtualChannel: vCh, isPercussion: evPerc, type: .noteOff, data1: ev.d1, data2: ev.d2))
                case 0xB0:
                    allEvents.append(MidiEvent(timeSec: sec, trackIndex: tIdx, virtualChannel: vCh, isPercussion: evPerc, type: .controlChange, data1: ev.d1, data2: ev.d2))
                case 0xC0:
                    allEvents.append(MidiEvent(timeSec: sec, trackIndex: tIdx, virtualChannel: vCh, isPercussion: evPerc, type: .programChange, data1: ev.d1, data2: 0))
                case 0xE0:
                    let v14 = (ev.d2 << 7) | ev.d1
                    allEvents.append(MidiEvent(timeSec: sec, trackIndex: tIdx, virtualChannel: vCh, isPercussion: evPerc, type: .pitchBend, data1: v14, data2: 0))
                default: break
                }
            }
            // Flush any dangling unclosed notes safely
            for (_, prev) in active {
                allNotes.append(MidiNote(startSec: prev.0, endSec: max(prev.0 + 0.1, maxSec), pitch: prev.2, velocity: prev.1, trackIndex: tIdx, isPercussion: prev.3))
            }
        }

        allEvents.sort { $0.timeSec < $1.timeSec }
        allNotes.sort { $0.startSec < $1.startSec }
        let bpm = 60_000_000.0 / Double(max(1, tempoMap.first?.us ?? 500_000))
        return MidiSong(title: title, durationSec: max(1.0, maxSec + 1.0), initialBpm: bpm, tracks: tracks, events: allEvents, notes: allNotes)
    }
}
