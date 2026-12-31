import Foundation

enum LrcParser {
    static func decodeSmart(_ data: Data) -> String {
        if let utf8 = String(data: data, encoding: .utf8) { return utf8 }
        let gbEnc = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        if let gb = String(data: data, encoding: String.Encoding(rawValue: gbEnc)) { return gb }
        if let sjis = String(data: data, encoding: .shiftJIS) { return sjis }
        return String(data: data, encoding: .isoLatin1) ?? ""
    }

    static func parse(_ content: String) -> [LrcLine] {
        var result: [LrcLine] = []
        let lines = content.components(separatedBy: .newlines)
        let pattern = #"\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }

        for raw in lines {
            let ns = raw as NSString
            let matches = regex.matches(in: raw, range: NSRange(location: 0, length: ns.length))
            if matches.isEmpty { continue }
            var text = raw
            for m in matches.reversed() {
                if let r = Range(m.range, in: text) { text.removeSubrange(r) }
            }
            let cleanText = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if cleanText.isEmpty { continue }

            for m in matches {
                let minStr = ns.substring(with: m.range(at: 1))
                let secStr = ns.substring(with: m.range(at: 2))
                var frac = 0.0
                if m.range(at: 3).location != NSNotFound {
                    let fStr = ns.substring(with: m.range(at: 3))
                    if fStr.count == 2 { frac = (Double(fStr) ?? 0) / 100.0 }
                    else if fStr.count == 3 { frac = (Double(fStr) ?? 0) / 1000.0 }
                    else { frac = (Double(fStr) ?? 0) / 10.0 }
                }
                let t = (Double(minStr) ?? 0) * 60.0 + (Double(secStr) ?? 0) + frac
                result.append(LrcLine(timeSec: t, text: cleanText))
            }
        }
        return result.sorted { $0.timeSec < $1.timeSec }
    }
}
