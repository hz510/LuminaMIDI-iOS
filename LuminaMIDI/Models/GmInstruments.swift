import Foundation
import SwiftUI

enum GmInstruments {
    static let morandiColors: [Color] = [
        Color(hex: 0x8BA7BF), Color(hex: 0xA297BA), Color(hex: 0xC2989E), Color(hex: 0x87AC9B),
        Color(hex: 0xC9B48F), Color(hex: 0xC29285), Color(hex: 0x829DB5), Color(hex: 0x84A8A6),
        Color(hex: 0xB1A0BA), Color(hex: 0xC4A387), Color(hex: 0x9BA886), Color(hex: 0xB594A8),
        Color(hex: 0x8EAEC0), Color(hex: 0xBDB891), Color(hex: 0x9098BA), Color(hex: 0x8DA894)
    ]

    static let neonCyberColors: [Color] = [
        Color(hex: 0x00E5FF), Color(hex: 0xFF2E93), Color(hex: 0x7C4DFF), Color(hex: 0x00E676),
        Color(hex: 0xFFEA00), Color(hex: 0xFF6D00), Color(hex: 0x18FFFF), Color(hex: 0xE040FB),
        Color(hex: 0x64FFDA), Color(hex: 0xFF4081), Color(hex: 0x536DFE), Color(hex: 0xB2FF59),
        Color(hex: 0xFFAB40), Color(hex: 0x40C4FF), Color(hex: 0xFF5252), Color(hex: 0xEEFF41)
    ]

    static let sakuraPastelColors: [Color] = [
        Color(hex: 0xF4A8B8), Color(hex: 0xB8A9E8), Color(hex: 0x9AD4E6), Color(hex: 0xF6C6A5),
        Color(hex: 0xA7DFC2), Color(hex: 0xE8B4D9), Color(hex: 0xF5DF99), Color(hex: 0xA3C9F0),
        Color(hex: 0xF2B6A0), Color(hex: 0xCBB8E6), Color(hex: 0x9EE0D6), Color(hex: 0xF0B8CC),
        Color(hex: 0xB5DFB2), Color(hex: 0xF4CFA8), Color(hex: 0xB0C4EC), Color(hex: 0xE6C0D8)
    ]

    static let amberSunsetColors: [Color] = [
        Color(hex: 0xE89F65), Color(hex: 0xD96B6B), Color(hex: 0xF0C975), Color(hex: 0xB86B8B),
        Color(hex: 0xCC7E56), Color(hex: 0xE58C7A), Color(hex: 0xD6A85C), Color(hex: 0x9C6982),
        Color(hex: 0xF2B872), Color(hex: 0xC95E68), Color(hex: 0xE0A46C), Color(hex: 0xA8788E),
        Color(hex: 0xD98752), Color(hex: 0xEB9B86), Color(hex: 0xCFA263), Color(hex: 0xB06378)
    ]

    static let emeraldForestColors: [Color] = [
        Color(hex: 0x5FB896), Color(hex: 0x7FC7B8), Color(hex: 0x9CC97E), Color(hex: 0x5A9AA8),
        Color(hex: 0xC4B878), Color(hex: 0x68A883), Color(hex: 0x84C2AD), Color(hex: 0xA8BD75),
        Color(hex: 0x548E96), Color(hex: 0x74B89E), Color(hex: 0x8CC48A), Color(hex: 0xB8C486),
        Color(hex: 0x629C8E), Color(hex: 0x7BB8C2), Color(hex: 0x91B87C), Color(hex: 0x6AA694)
    ]

    static let classicRainbowColors: [Color] = [
        Color(hex: 0x4A90E2), Color(hex: 0x50C878), Color(hex: 0xF5A623), Color(hex: 0xE85D75),
        Color(hex: 0x9B59B6), Color(hex: 0x1ABC9C), Color(hex: 0xE67E22), Color(hex: 0x3498DB),
        Color(hex: 0x2ECC71), Color(hex: 0xF1C40F), Color(hex: 0xE74C3C), Color(hex: 0x8E44AD),
        Color(hex: 0x16A085), Color(hex: 0xD35400), Color(hex: 0x2980B9), Color(hex: 0x27AE60)
    ]

    static func colors(for palette: NoteColorPalette) -> [Color] {
        switch palette {
        case .morandi: return morandiColors
        case .neonCyber: return neonCyberColors
        case .sakuraPastel: return sakuraPastelColors
        case .amberSunset: return amberSunsetColors
        case .emeraldForest: return emeraldForestColors
        case .classicRainbow: return classicRainbowColors
        }
    }

    static func colorForTrack(_ index: Int, palette: NoteColorPalette) -> Color {
        let list = colors(for: palette)
        return list[abs(index) % list.count]
    }

    static func isBlackKey(_ pitch: Int) -> Bool {
        let m = ((pitch % 12) + 12) % 12
        return m == 1 || m == 3 || m == 6 || m == 8 || m == 10
    }

    static func noteName(_ pitch: Int) -> String {
        let names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
        let m = ((pitch % 12) + 12) % 12
        let oct = (pitch / 12) - 1
        return "\(names[m])\(oct)"
    }

    static let names: [String] = [
        "Acoustic Grand Piano · 大钢琴", "Bright Acoustic Piano · 明亮钢琴",
        "Electric Grand Piano · 电大钢琴", "Honky-tonk Piano · 酒吧钢琴",
        "Electric Piano 1 · 电钢琴1", "Electric Piano 2 · 电钢琴2",
        "Harpsichord · 羽管键琴", "Clavinet · 古钢琴",
        "Celesta · 钢片琴", "Glockenspiel · 钟琴",
        "Music Box · 八音盒", "Vibraphone · 颤音琴",
        "Marimba · 马林巴", "Xylophone · 木琴",
        "Tubular Bells · 管钟", "Dulcimer · 扬琴",
        "Drawbar Organ · 拉杆风琴", "Percussive Organ · 打击风琴",
        "Rock Organ · 摇滚风琴", "Church Organ · 教堂管风琴",
        "Reed Organ · 簧风琴", "Accordion · 手风琴",
        "Harmonica · 口琴", "Tango Accordion · 探戈手风琴",
        "Acoustic Guitar (Nylon) · 尼龙吉他", "Acoustic Guitar (Steel) · 钢弦吉他",
        "Electric Guitar (Jazz) · 爵士电吉他", "Electric Guitar (Clean) · 清音电吉他",
        "Electric Guitar (Muted) · 闷音电吉他", "Overdriven Guitar · 过载电吉他",
        "Distortion Guitar · 失真电吉他", "Guitar Harmonics · 吉他泛音",
        "Acoustic Bass · 原声贝斯", "Electric Bass (Finger) · 指弹电贝斯",
        "Electric Bass (Pick) · 拨片电贝斯", "Fretless Bass · 无品贝斯",
        "Slap Bass 1 · 击弦贝斯1", "Slap Bass 2 · 击弦贝斯2",
        "Synth Bass 1 · 合成贝斯1", "Synth Bass 2 · 合成贝斯2",
        "Violin · 小提琴", "Viola · 中提琴", "Cello · 大提琴", "Contrabass · 低音提琴",
        "Tremolo Strings · 颤音弦乐", "Pizzicato Strings · 拨奏弦乐",
        "Orchestral Harp · 竖琴", "Timpani · 定音鼓",
        "String Ensemble 1 · 弦乐合奏1", "String Ensemble 2 · 弦乐合奏2",
        "Synth Strings 1 · 合成弦乐1", "Synth Strings 2 · 合成弦乐2",
        "Choir Aahs · 合唱啊音", "Voice Oohs · 人声呜音",
        "Synth Choir · 合成合唱", "Orchestra Hit · 管弦重击",
        "Trumpet · 小号", "Trombone · 长号", "Tuba · 大号", "Muted Trumpet · 弱音小号",
        "French Horn · 圆号", "Brass Section · 铜管组",
        "Synth Brass 1 · 合成铜管1", "Synth Brass 2 · 合成铜管2",
        "Soprano Sax · 高音萨克斯", "Alto Sax · 中音萨克斯",
        "Tenor Sax · 次中音萨克斯", "Baritone Sax · 上低音萨克斯",
        "Oboe · 双簧管", "English Horn · 英国管", "Bassoon · 巴松管", "Clarinet · 单簧管",
        "Piccolo · 短笛", "Flute · 长笛", "Recorder · 竖笛", "Pan Flute · 排箫",
        "Blown Bottle · 吹瓶声", "Shakuhachi · 尺八", "Whistle · 口哨", "Ocarina · 陶笛",
        "Lead 1 (Square) · 方波主音", "Lead 2 (Sawtooth) · 锯齿主音",
        "Lead 3 (Calliope) · 汽笛主音", "Lead 4 (Chiff) · 吹管主音",
        "Lead 5 (Charang) · 查朗主音", "Lead 6 (Voice) · 人声主音",
        "Lead 7 (Fifths) · 五度主音", "Lead 8 (Bass+Lead) · 贝斯主音",
        "Pad 1 (New Age) · 新世纪铺底", "Pad 2 (Warm) · 温暖铺底",
        "Pad 3 (Polysynth) · 复音铺底", "Pad 4 (Choir) · 合唱铺底",
        "Pad 5 (Bowed) · 弓弦铺底", "Pad 6 (Metallic) · 金属铺底",
        "Pad 7 (Halo) · 光环铺底", "Pad 8 (Sweep) · 扫频铺底",
        "FX 1 (Rain) · 雨声", "FX 2 (Soundtrack) · 电影原声",
        "FX 3 (Crystal) · 水晶音效", "FX 4 (Atmosphere) · 氛围音效",
        "FX 5 (Brightness) · 明亮音效", "FX 6 (Goblins) · 精灵音效",
        "FX 7 (Echoes) · 回声", "FX 8 (Sci-Fi) · 科幻音效",
        "Sitar · 西塔琴", "Banjo · 班卓琴", "Shamisen · 三味线", "Koto · 古筝",
        "Kalimba · 卡林巴", "Bagpipe · 风笛", "Fiddle · 民间小提琴", "Shanai · 唢呐",
        "Tinkle Bell · 叮当铃", "Agogo · 阿哥哥铃", "Steel Drums · 钢鼓", "Woodblock · 木鱼",
        "Taiko Drum · 太鼓", "Melodic Tom · 旋律通鼓", "Synth Drum · 合成鼓", "Reverse Cymbal · 反向镲",
        "Guitar Fret Noise · 吉他换把声", "Breath Noise · 呼吸声",
        "Seashore · 海浪", "Bird Tweet · 鸟鸣",
        "Telephone Ring · 电话铃", "Helicopter · 直升机", "Applause · 掌声", "Gunshot · 枪声"
    ]

    static func name(for program: Int, isPercussion: Bool = false) -> String {
        if isPercussion { return "Standard Drum Kit · 标准架子鼓" }
        return names[max(0, min(127, program))]
    }
}
