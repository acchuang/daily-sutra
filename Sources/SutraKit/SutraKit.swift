import Foundation
import CoreGraphics
import os

private let logger = Logger(subsystem: "com.acchuang.daily-sutra", category: "SutraKit")

public struct Perspective: Codable, Equatable, Hashable {
    public let explEn: String
    public let explZh: String
    public let meaning: String
    public let meaningZh: String

    public init(explEn: String, explZh: String, meaning: String, meaningZh: String) {
        self.explEn = explEn
        self.explZh = explZh
        self.meaning = meaning
        self.meaningZh = meaningZh
    }
}

public enum ExplanationLens: String, CaseIterable, Identifiable {
    case everyday, zen, scholarly

    public var id: String { rawValue }

    public func label(zh: Bool) -> String {
        switch self {
        case .everyday: return zh ? "日常" : "Everyday"
        case .zen: return zh ? "禪宗" : "Zen"
        case .scholarly: return zh ? "義理" : "Scholarly"
        }
    }

    public func description(zh: Bool) -> String {
        switch self {
        case .everyday:
            return zh
                ? "參考聖嚴法師、一行禪師、法頂禪師等日常實踐取徑。"
                : "Grounded in daily life — informed by Master Sheng Yen, Thich Nhat Hanh, and Ven. Beopjeong."
        case .zen:
            return zh
                ? "參考六祖惠能、涵虛《五家解》、道元、白隱與崇山禪師的直指風格。"
                : "Direct Chan/Zen/Seon pointing — informed by Huineng, Gihwa, Dōgen, Hakuin, and Seungsahn."
        case .scholarly:
            return zh
                ? "參考印順導師、中村元、Conze、Paul Harrison 與中觀／藏傳義理。"
                : "Philological and philosophical — informed by Yinshun, Nakamura, Conze, Harrison, and Madhyamaka."
        }
    }
}

public struct Verse: Codable, Identifiable, Equatable, Hashable {
    public let index: Int          // 1...N within its sutra
    public let sutra: String        // "diamond" | "heart"
    public var id: String { "\(sutra)_\(index)" }
    public var isFallback: Bool { index == 0 && verseEn.isEmpty && verseZh.isEmpty }
    public let titleZh: String     // 品名 e.g. 法會因由分第一
    public let titleEn: String     // section label
    public let zh: String          // classical Chinese full passage (Kumārajīva / Xuanzang, PD)
    public let en: String          // PD English (Gemmell for diamond, Müller for heart)
    public let verseEn: String     // modern English verse (app author's paraphrase)
    public let verseZh: String     // authentic classical Chinese line from the section
    public let explEn: String      // plain-language explanation (English, default Everyday lens)
    public let explZh: String      // plain-language explanation (modern traditional Chinese, default Everyday lens)
    public let meaning: String     // reflective meaning (English, default Everyday lens)
    public let meaningZh: String   // reflective meaning (modern traditional Chinese, default Everyday lens)
    public let blessing: String        // closing blessing (English), with {weekday} placeholder
    public let blessingZh: String      // closing blessing (modern traditional Chinese), with {weekday} placeholder
    public let sourceEn: String?       // classical text + translation credit, shown in Full Text
    public let sourceZh: String?
    public let perspectives: [String: Perspective]?

    public init(index: Int, sutra: String, titleZh: String, titleEn: String, zh: String, en: String,
                verseEn: String, verseZh: String, explEn: String, explZh: String, meaning: String, meaningZh: String,
                blessing: String = "", blessingZh: String = "",
                sourceEn: String? = nil, sourceZh: String? = nil,
                perspectives: [String: Perspective]? = nil) {
        self.index = index; self.sutra = sutra; self.titleZh = titleZh; self.titleEn = titleEn
        self.zh = zh; self.en = en; self.verseEn = verseEn; self.verseZh = verseZh
        self.explEn = explEn; self.explZh = explZh; self.meaning = meaning; self.meaningZh = meaningZh
        self.blessing = blessing; self.blessingZh = blessingZh
        self.sourceEn = sourceEn; self.sourceZh = sourceZh
        self.perspectives = perspectives
    }
}

/// Which sutra(s) the daily pick draws from. The pick is a pure function of
/// the date and the pool size, so a choice simply hands DailyPick a smaller pool.
public enum SutraChoice: String, CaseIterable, Identifiable {
    case both, diamond, heart

    public var id: String { rawValue }

    /// The pool for this choice; never empty when `verses` isn't, so a stale
    /// or partial bundle can't leave the panel blank.
    public func filter(_ verses: [Verse]) -> [Verse] {
        let pool = self == .both ? verses : verses.filter { $0.sutra == rawValue }
        return pool.isEmpty ? verses : pool
    }

    public func label(zh: Bool) -> String {
        switch self {
        case .both: return zh ? "兩部皆選" : "Both"
        case .diamond: return zh ? "金剛經" : "Diamond"
        case .heart: return zh ? "心經" : "Heart"
        }
    }
}

public enum VerseStore {
    public static func load(from bundle: Bundle = .main) -> [Verse] {
        guard let url = bundle.url(forResource: "verses", withExtension: "json") else {
            logger.warning("VerseStore: resource 'verses.json' not found in bundle \(bundle)")
            return fallback()
        }
        return load(from: url)
    }

    public static func load(from url: URL) -> [Verse] {
        guard let data = try? Data(contentsOf: url) else {
            logger.warning("VerseStore: could not read data from \(url)")
            return fallback()
        }
        do {
            return try JSONDecoder().decode([Verse].self, from: data)
        } catch {
            logger.error("VerseStore: decode failed: \(error.localizedDescription)")
            return fallback()
        }
    }

    private static func fallback() -> [Verse] {
        [Verse(index: 0, sutra: "diamond", titleZh: "未載入", titleEn: "Not loaded",
               zh: "請確認 verses.json 已隨 app 打包。", en: "Ensure verses.json is bundled.",
               verseEn: "", verseZh: "", explEn: "", explZh: "", meaning: "", meaningZh: "")]
    }
}

/// Display text for a verse in one language. The panel, the favorites list and
/// the clipboard all render through this, so a wording change lands in one place.
public struct VerseText {
    public let zh: Bool

    public init(zh: Bool) { self.zh = zh }

    /// The pull-quote: the classical line in 中, the modern verse (curly-quoted) in EN.
    public func quote(_ v: Verse) -> String {
        zh ? v.verseZh : "\u{201C}\(v.verseEn)\u{201D}"
    }

    /// Caption under the EN pull-quote: it is a paraphrase, not a quotation. The ZH line is the classical text.
    public var quoteNote: String? { zh ? nil : "Paraphrase, AI-assisted" }

    /// Single-line form for list rows.
    public func firstLine(_ v: Verse) -> String {
        (zh ? v.verseZh : v.verseEn).components(separatedBy: "\n").first ?? ""
    }

    /// Explanation merged with the reflection for the chosen lens; falls back to Everyday if missing.
    public func explanation(_ v: Verse, lens: ExplanationLens = .everyday) -> String {
        let p = lens == .everyday ? nil : v.perspectives?[lens.rawValue]
        let expl = zh ? (p?.explZh ?? v.explZh) : (p?.explEn ?? v.explEn)
        let meaning = zh ? (p?.meaningZh ?? v.meaningZh) : (p?.meaning ?? v.meaning)
        let sep = zh ? "" : " "
        return expl + (meaning.isEmpty ? "" : (expl.isEmpty ? "" : sep) + meaning)
    }

    /// Credit for the classical text + translation shown in Full Text.
    public func source(_ v: Verse) -> String {
        (zh ? v.sourceZh : v.sourceEn) ?? ""
    }

    public var commentaryNote: String {
        zh
            ? "解說視角（日常／禪宗／義理）與祝福：參考諸家傳統重新撰寫，AI 輔助、作者審閱（非直接引文）"
            : "Commentary lenses (Everyday, Zen, Scholarly) and blessings: original reflections informed by those traditions, AI-assisted and author-reviewed (not direct quotations)"
    }

    public func weekday(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: zh ? "zh_TW" : "en_US")
        f.dateFormat = "EEEE"
        return f.string(from: date)
    }

    /// Diamond verses are chapters; Heart verses are passages of a single text.
    public func position(_ v: Verse) -> String {
        if v.sutra == "heart" { return zh ? "心經 · 第\(v.index)段" : "Heart Sutra · \(v.index)" }
        return zh ? "第\(v.index)章" : "Chapter \(v.index)"
    }

    /// Names the sutra too, for text that leaves the app.
    public func citation(_ v: Verse) -> String {
        if v.sutra == "heart" { return position(v) }
        return (zh ? "金剛經" : "Diamond Sutra") + " · " + position(v)
    }

    public func fullDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: zh ? "zh_TW" : "en_US")
        f.dateStyle = .long
        return f.string(from: date)
    }

    public func title(_ v: Verse?, on date: Date) -> String {
        let day = weekday(date)
        guard let v else { return day }
        return "\(day) — \(position(v))"
    }

    public func shortDate(_ date: Date, now: Date = Date()) -> String {
        let cal = Calendar.current
        let sameYear = cal.component(.year, from: date) == cal.component(.year, from: now)
        let f = DateFormatter()
        f.locale = Locale(identifier: zh ? "zh_TW" : "en_US")
        if zh {
            f.dateFormat = sameYear ? "M月d日" : "yyyy年M月d日"
        } else {
            f.dateFormat = sameYear ? "MMM d" : "MMM d, yyyy"
        }
        return f.string(from: date)
    }

    public func headerTitle(_ v: Verse?, on date: Date, isToday: Bool, isFavorite: Bool, now: Date = Date()) -> String {
        guard let v else { return isToday ? weekday(date) : shortDate(date, now: now) }
        if isFavorite {
            return zh ? "收藏 · \(citation(v))" : "Saved · \(citation(v))"
        }
        if isToday {
            return "\(weekday(date)) — \(citation(v))"
        }
        return "\(shortDate(date, now: now)) — \(citation(v))"
    }

    public func chapterTitle(_ v: Verse) -> String? {
        guard v.sutra == "diamond", !v.titleZh.isEmpty else { return nil }
        return v.titleZh
    }

    public func blessing(_ v: Verse?, on date: Date) -> String {
        let day = weekday(date)
        if let v {
            let raw = zh ? v.blessingZh : v.blessing
            if !raw.isEmpty { return raw.replacingOccurrences(of: "{weekday}", with: day) }
        }
        return zh ? "願你\(day)輕安。" : "May your \(day) be light."
    }

    public func clipboard(_ v: Verse, on date: Date, lens: ExplanationLens = .everyday) -> String {
        let expl = explanation(v, lens: lens)
        return [title(v, on: date), quote(v), expl, blessing(v, on: date)]
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
    }
}

/// Shortcut letters independent of the input source. Zhuyin and Cangjie report
/// their own glyph for the T key, so anything non-ASCII falls back to the key position.
public enum ShortcutKey {
    private static let byKeyCode: [UInt16: String] = [8: "c", 12: "q", 17: "t", 43: ","]

    public static func normalized(chars: String?, keyCode: UInt16) -> String? {
        if let chars, chars.allSatisfy(\.isASCII), !chars.isEmpty { return chars.lowercased() }
        return byKeyCode[keyCode]
    }
}

/// Whether a status item's frame is really in a menu bar. When macOS or a menu
/// bar manager hides the icon, its frame sits somewhere else, such as the bottom left.
public enum MenuBarIcon {
    public static func isPlaced(_ icon: CGRect, screens: [CGRect]) -> Bool {
        // 60 pt covers notched menu bars; an auto-hidden bar parks the icon just above the screen.
        screens.contains { screen in
            icon.midX >= screen.minX && icon.midX < screen.maxX && abs(icon.midY - screen.maxY) <= 60
        }
    }
}

/// Deterministic per-date verse pick — a pure function of the local calendar
/// date and the pool size. Days are grouped into cycles of `count`; each cycle
/// is a seeded shuffle of the pool, so every verse appears once per cycle and
/// none repeats on consecutive days.
/// Stable within an app version: changing the pool size reshuffles every date.
/// The landing page simulator mirrors this exactly; keep them in step.
public enum DailyPick {
    public static func index(count: Int, for date: Date = Date()) -> Int {
        guard count > 0 else { return 0 }
        let day = dayNumber(for: date)
        let cycle = floorDiv(day, count)
        var order = shuffled(cycle: cycle, count: count)
        // Never repeat a verse across the cycle seam. The swap only touches
        // positions 0 and 1, so the previous cycle's last slot is never moved.
        if count > 2, order[0] == shuffled(cycle: cycle - 1, count: count)[count - 1] {
            order.swapAt(0, 1)
        }
        return order[day - cycle * count]
    }

    /// Number of the local calendar day containing `date`; consecutive days differ by exactly 1.
    public static func dayNumber(for date: Date, in timeZone: TimeZone = .current) -> Int {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return dayNumber(year: c.year ?? 1970, month: c.month ?? 1, day: c.day ?? 1)
    }

    private static func shuffled(cycle: Int, count: Int) -> [Int] {
        var seed = UInt64(bitPattern: Int64(cycle))
        var order = Array(0..<count)
        for i in stride(from: count - 1, to: 0, by: -1) {
            order.swapAt(i, Int(splitmix64(&seed) % UInt64(i + 1)))
        }
        return order
    }

    /// Days since 1970-01-01 in the proleptic Gregorian calendar (Hinnant's civil-days algorithm).
    static func dayNumber(year: Int, month: Int, day: Int) -> Int {
        let y = month <= 2 ? year - 1 : year
        let era = floorDiv(y, 400)
        let yoe = y - era * 400
        let doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    private static func floorDiv(_ a: Int, _ b: Int) -> Int {
        let q = a / b
        return (a % b != 0 && (a < 0) != (b < 0)) ? q - 1 : q
    }

    private static func splitmix64(_ state: inout UInt64) -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}