import Foundation
import SwiftUI

enum MidiParser {
    static func parse(data: Data, title: String, palette: NoteColorPalette = .morandi) throws -> MidiSong {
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
        var rawLyrics: [(Int64, String)] = []
        var rawTracks: [(String, [RawEv])] = []
        var timeSigNum = 4
        var timeSigDen = 4
        var hasMetaKey = false
        var keyFifths = 0
        var keyMinor = false

        for _ in 0..<numTracks {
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
                        let sub = Data(bytes[pos..<mEnd])
                        trkName = LrcParser.decodeSmart(sub).trimmingCharacters(in: .whitespacesAndNewlines)
                    } else if meta == 0x05 && mEnd > pos {
                        let sub = Data(bytes[pos..<mEnd])
                        let txt = LrcParser.decodeSmart(sub).replacingOccurrences(of: "\0", with: "")
                        if !txt.isEmpty { rawLyrics.append((tick, txt)) }
                    } else if meta == 0x51 && mEnd - pos >= 3 {
                        let us = (Int(bytes[pos]) << 16) | (Int(bytes[pos + 1]) << 8) | Int(bytes[pos + 2])
                        if us > 0 { rawTempos.append((tick, us)) }
                    } else if meta == 0x58 && mEnd - pos >= 2 {
                        timeSigNum = max(1, Int(bytes[pos]))
                        timeSigDen = 1 << min(5, Int(bytes[pos + 1]))
                    } else if meta == 0x59 && mEnd - pos >= 2 {
                        hasMetaKey = true
                        keyFifths = Int(Int8(bitPattern: bytes[pos]))
                        keyMinor = (bytes[pos + 1] != 0)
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

        // Crash-proof Tempo Map (handles tick=0 tempo cleanly!)
        rawTempos.sort { $0.0 < $1.0 }
        var tempoMap: [TempoPoint] = []
        if rawTempos.isEmpty || rawTempos[0].0 > 0 {
            tempoMap.append(TempoPoint(tick: 0, timeSec: 0.0, bpm: 120.0, microsPerQuarter: 500_000))
        }
        for (tTick, us) in rawTempos {
            let safeUs = max(10_000, us)
            let bpm = 60_000_000.0 / Double(safeUs)
            if let last = tempoMap.last {
                let sec = last.timeSec + Double(max(0, tTick - last.tick)) * Double(last.microsPerQuarter) / (Double(ppqn) * 1_000_000.0)
                if tTick == last.tick {
                    tempoMap[tempoMap.count - 1] = TempoPoint(tick: tTick, timeSec: sec, bpm: bpm, microsPerQuarter: safeUs)
                } else {
                    tempoMap.append(TempoPoint(tick: tTick, timeSec: sec, bpm: bpm, microsPerQuarter: safeUs))
                }
            } else {
                tempoMap.append(TempoPoint(tick: tTick, timeSec: 0.0, bpm: bpm, microsPerQuarter: safeUs))
            }
        }
        if tempoMap.isEmpty {
            tempoMap.append(TempoPoint(tick: 0, timeSec: 0.0, bpm: 120.0, microsPerQuarter: 500_000))
        }

        func tickToSec(_ tick: Int64) -> Double {
            guard !tempoMap.isEmpty else { return 0.0 }
            var lo = 0, hi = tempoMap.count - 1
            while lo < hi {
                let mid = (lo + hi + 1) >> 1
                if tempoMap[mid].tick <= tick { lo = mid } else { hi = mid - 1 }
            }
            let tp = tempoMap[lo]
            return max(0.0, tp.timeSec + Double(tick - tp.tick) * Double(tp.microsPerQuarter) / (Double(ppqn) * 1_000_000.0))
        }

        // Build embedded lyrics grouped into lines
        var embeddedLyrics: [LrcLine] = []
        if !rawLyrics.isEmpty {
            rawLyrics.sort { $0.0 < $1.0 }
            var curLine = ""
            var curStart = tickToSec(rawLyrics[0].0)
            var lastSec = curStart
            for (tk, txt) in rawLyrics {
                let s = tickToSec(tk)
                let clean = txt.replacingOccurrences(of: "\r", with: "\n")
                let startsBreak = clean.hasPrefix("\n") || clean.hasPrefix("/") || clean.hasPrefix("\\")
                if (startsBreak || s - lastSec > 3.5) && !curLine.trimmingCharacters(in: .whitespaces).isEmpty {
                    embeddedLyrics.append(LrcLine(timeSec: curStart, text: curLine.trimmingCharacters(in: .whitespaces)))
                    curLine = ""
                    curStart = s
                }
                let stripped = clean.trimmingCharacters(in: CharacterSet(charactersIn: "\n/\\"))
                if curLine.isEmpty { curStart = s }
                curLine += stripped
                lastSec = s
            }
            if !curLine.trimmingCharacters(in: .whitespaces).isEmpty {
                embeddedLyrics.append(LrcLine(timeSec: curStart, text: curLine.trimmingCharacters(in: .whitespaces)))
            }
        }

        var tracks: [MidiTrackInfo] = []
        var allEvents: [MidiEvent] = []
        var allNotes: [MidiNote] = []
        var maxSec = 1.0
        var minP = 127
        var maxP = 0

        for (name, evs) in rawTracks {
            let noteCount = evs.filter { ($0.status & 0xF0) == 0x90 && $0.d2 > 0 }.count
            if noteCount == 0 { continue }
            let tIdx = tracks.count
            let vCh = tIdx % 28
            let isPerc = evs.contains { ($0.status & 0xF0) == 0x90 && ($0.status & 0x0F) == 9 }
            let firstProg = evs.first { ($0.status & 0xF0) == 0xC0 }?.d1 ?? 0
            let instLabel = GmInstruments.name(for: firstProg, isPercussion: isPerc)
            let disp = name.isEmpty ? (isPerc ? "Drums" : instLabel) : name
            tracks.append(MidiTrackInfo(
                id: tIdx,
                virtualChannel: vCh,
                name: disp,
                isPercussion: isPerc,
                program: firstProg,
                bank: isPerc ? 128 : 0,
                noteCount: noteCount,
                sfId: -1,
                sfName: "默认音色库",
                instrumentName: instLabel,
                programOverridden: false,
                color: GmInstruments.colorForTrack(tIdx, palette: palette)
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
                        if !evPerc {
                            minP = min(minP, ev.d1)
                            maxP = max(maxP, ev.d1)
                        }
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
            for (_, prev) in active {
                allNotes.append(MidiNote(startSec: prev.0, endSec: max(prev.0 + 0.1, maxSec), pitch: prev.2, velocity: prev.1, trackIndex: tIdx, isPercussion: prev.3))
            }
        }

        if minP > maxP { minP = 36; maxP = 84 }
        allEvents.sort { $0.timeSec < $1.timeSec }
        allNotes.sort { $0.startSec < $1.startSec }

        if !hasMetaKey && !allNotes.isEmpty {
            var pcWeights = [Double](repeating: 0.0, count: 12)
            for n in allNotes where !n.isPercussion {
                let pc = ((n.pitch % 12) + 12) % 12
                pcWeights[pc] += max(0.05, n.endSec - n.startSec)
            }
            let majProf = [6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88]
            let minProf = [6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17]
            let majToFifths = [0, -5, 2, -3, 4, -1, 6, 1, -4, 3, -2, 5]
            let minToFifths = [-3, 4, -1, 6, 1, -4, 3, -2, 5, 0, -5, 2]
            var bestScore = -1e9
            for root in 0..<12 {
                var sMaj = 0.0, sMin = 0.0
                for i in 0..<12 {
                    let w = pcWeights[(root + i) % 12]
                    sMaj += w * majProf[i]
                    sMin += w * minProf[i]
                }
                if sMaj > bestScore { bestScore = sMaj; keyFifths = majToFifths[root]; keyMinor = false }
                if sMin > bestScore { bestScore = sMin; keyFifths = minToFifths[root]; keyMinor = true }
            }
        }
        let majNames = ["Cb","Gb","Db","Ab","Eb","Bb","F","C","G","D","A","E","B","F#","C#"]
        let minNames = ["Ab","Eb","Bb","F","C","G","D","A","E","B","F#","C#","G#","D#","A#"]
        let kIdx = max(0, min(14, keyFifths + 7))
        let kDisp = keyMinor ? "\(minNames[kIdx]) 小调" : "\(majNames[kIdx]) 大调"

        return MidiSong(
            title: title,
            ppqn: ppqn,
            durationSec: max(1.0, maxSec + 1.0),
            initialBpm: tempoMap.first?.bpm ?? 120.0,
            timeSigNum: timeSigNum,
            timeSigDen: timeSigDen,
            keySignature: KeySignatureInfo(fifths: keyFifths, isMinor: keyMinor, displayName: kDisp),
            tracks: tracks,
            events: allEvents,
            notes: allNotes,
            tempoMap: tempoMap,
            minPitch: max(21, minP),
            maxPitch: min(108, maxP),
            embeddedLyrics: embeddedLyrics
        )
    }
}
