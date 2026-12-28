import XCTest
@testable import SutraKit

/// Self-check for the only non-trivial logic in the app: the deterministic
/// daily verse pick. Run with `swift test`.
final class DailyPickTests: XCTestCase {
    private let count = 42

    func testDeterministicForSameDate() {
        let d = Date(timeIntervalSince1970: 1_700_000_000)   // fixed, arbitrary
        let i1 = DailyPick.index(count: count, for: d)
        let i2 = DailyPick.index(count: count, for: d)
        XCTAssertEqual(i1, i2, "same date must yield the same index")
        XCTAssertTrue((0..<count).contains(i1), "index must be within the pool")
    }

    /// Reminder ids use the day number. UTC dates gave both of these evenings
    /// 2027-03-14, so one reminder silently replaced the other.
    func testDayNumberIsDistinctAcrossDSTChange() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York")!
        let before = cal.date(from: DateComponents(year: 2027, month: 3, day: 13, hour: 19, minute: 30))!
        let after = cal.date(from: DateComponents(year: 2027, month: 3, day: 14, hour: 19, minute: 30))!
        XCTAssertEqual(DailyPick.dayNumber(for: after, in: cal.timeZone),
                       DailyPick.dayNumber(for: before, in: cal.timeZone) + 1)
    }

    func testNegativeSeedStillInBounds() {
        // A date far in the past gives a negative day number and cycle; the
        // result must still be a valid index.
        let d = Date(timeIntervalSince1970: -1_000_000_000)
        let i = DailyPick.index(count: count, for: d)
        XCTAssertTrue((0..<count).contains(i), "negative-seed date out of bounds")
    }

    func testPicksAcrossAYearCoverThePool() {
        let cal = Calendar(identifier: .gregorian)
        let base = cal.date(from: DateComponents(year: 2024, month: 1, day: 1))!
        var seen = Set<Int>()
        for dayOffset in 0..<365 {
            let d = cal.date(byAdding: .day, value: dayOffset, to: base)!
            seen.insert(DailyPick.index(count: count, for: d))
        }
        // A good daily picker should reach most of the pool over a year;
        // if it collapsed to a handful of values, the seeding would be broken.
        XCTAssertGreaterThan(seen.count, count / 2, "a year of picks should cover most of the pool")
    }

    func testAdjacentDaysUsuallyDiffer() {
        let cal = Calendar(identifier: .gregorian)
        let base = cal.date(from: DateComponents(year: 2024, month: 1, day: 1))!
        var sameAsPrevious = 0
        var prev = DailyPick.index(count: count, for: base)
        for dayOffset in 1..<365 {
            let d = cal.date(byAdding: .day, value: dayOffset, to: base)!
            let cur = DailyPick.index(count: count, for: d)
            if cur == prev { sameAsPrevious += 1 }
            prev = cur
        }
        // Consecutive identical picks should be rare; a high count would mean
        // the day-to-day seeding barely moves.
        XCTAssertLessThan(sameAsPrevious, 20, "too many adjacent-day repeats")
    }

    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: y, month: m, day: d))!
    }

    /// Pins the pick for pool size 42. A failure means every user's verse for
    /// that date changed: update these (and the landing simulator) deliberately.
    /// Values come from an independent Python port of the algorithm.
    func testGoldenPicks() {
        let golden: [(Int, Int, Int, Int)] = [
            (2024, 1, 1, 8), (2026, 1, 1, 5), (2026, 10, 29, 3), (2026, 12, 31, 10), (1938, 4, 2, 30),
            (1970, 2, 11, 37), (1970, 2, 12, 17),   // cycle seam: raw shuffle would repeat 37
        ]
        for (y, m, d, want) in golden {
            XCTAssertEqual(DailyPick.index(count: count, for: date(y, m, d)), want, "\(y)-\(m)-\(d)")
        }
    }

    func testEveryCycleShowsEachVerseOnce() {
        // 1970-01-01 is day 0, a cycle boundary for any pool size.
        let cal = Calendar(identifier: .gregorian)
        let start = date(1970, 1, 1)
        for cycle in 0..<3 {
            let seen = Set((0..<count).map { offset in
                DailyPick.index(count: count, for: cal.date(byAdding: .day, value: cycle * count + offset, to: start)!)
            })
            XCTAssertEqual(seen.count, count, "cycle \(cycle) must show every verse exactly once")
        }
    }

    func testNoVerseRepeatsOnConsecutiveDays() {
        let cal = Calendar(identifier: .gregorian)
        var prev = DailyPick.index(count: count, for: date(2000, 1, 1))
        for offset in 1..<(count * 300) {
            let d = cal.date(byAdding: .day, value: offset, to: date(2000, 1, 1))!
            let cur = DailyPick.index(count: count, for: d)
            XCTAssertNotEqual(cur, prev, "repeat on day +\(offset)")
            prev = cur
        }
    }

    func testVerseIDUniquenessAndJSONValidation() throws {
        let testFileURL = URL(fileURLWithPath: #filePath)
        let rootURL = testFileURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let jsonURL = rootURL.appendingPathComponent("Sources/DailySutra/Resources/verses.json")
        let verses = VerseStore.load(from: jsonURL)

        XCTAssertEqual(verses.count, 42, "Should load all 42 verses (32 Diamond + 10 Heart)")

        let ids = verses.map { $0.id }
        let uniqueIDs = Set(ids)
        XCTAssertEqual(ids.count, uniqueIDs.count, "Every verse must have a unique ID across the entire pool")

        let diamondVerses = verses.filter { $0.sutra == "diamond" }
        let heartVerses = verses.filter { $0.sutra == "heart" }
        XCTAssertEqual(diamondVerses.count, 32, "Expected 32 Diamond Sutra chapters")
        XCTAssertEqual(heartVerses.count, 10, "Expected 10 Heart Sutra sections")

        for verse in verses {
            XCTAssertFalse(verse.id.isEmpty, "ID cannot be empty")
            XCTAssertFalse(verse.zh.isEmpty, "Classical Chinese passage cannot be empty: \(verse.id)")
            XCTAssertFalse(verse.verseZh.isEmpty, "Classical Chinese verse line cannot be empty: \(verse.id)")
            XCTAssertFalse(verse.verseEn.isEmpty, "English verse line cannot be empty: \(verse.id)")
            XCTAssertFalse(verse.explZh.isEmpty, "Chinese explanation cannot be empty: \(verse.id)")
            XCTAssertFalse(verse.explEn.isEmpty, "English explanation cannot be empty: \(verse.id)")
            XCTAssertFalse(verse.sourceEn?.isEmpty ?? true, "English source credit missing: \(verse.id)")
            XCTAssertFalse(verse.sourceZh?.isEmpty ?? true, "Chinese source credit missing: \(verse.id)")
            XCTAssertNotEqual(verse.en, verse.verseEn, "Full-text English must be the sourced translation, not the paraphrase: \(verse.id)")
            XCTAssertFalse(verse.en.contains("_"), "Full-text English has raw italic markup: \(verse.id)")
            XCTAssertFalse(verse.en.contains("\n "), "Full-text English has indented or hard-wrapped lines: \(verse.id)")
            XCTAssertFalse(verse.en.contains("INDEX") || verse.en.contains("TRANSCRIBER"), "Full-text English has book back matter: \(verse.id)")
            XCTAssertFalse(verse.en.contains("Handbook of Chinese Buddhism"), "Full-text English leaked Gemmell footnote: \(verse.id)")
            XCTAssertFalse(verse.en.contains("The Apostle Paul"), "Full-text English leaked Gemmell footnote: \(verse.id)")
            XCTAssertNotEqual(verse.verseEn, verse.explEn, "Explanation should not duplicate the verse verbatim: \(verse.id)")
            XCTAssertFalse(verse.titleZh.contains("说"), "titleZh must use Traditional Chinese: \(verse.id)")
            if verse.sutra == "heart" {
                XCTAssertNotEqual(verse.explZh, verse.verseZh, "Heart Sutra explZh should paraphrase, not repeat verseZh: \(verse.id)")
            }
            XCTAssertFalse(verse.blessing.isEmpty, "English blessing cannot be empty: \(verse.id)")
            XCTAssertFalse(verse.blessingZh.isEmpty, "Chinese blessing cannot be empty: \(verse.id)")
            XCTAssertTrue(verse.blessing.contains("{weekday}"), "English blessing missing {weekday}: \(verse.id)")
            XCTAssertTrue(verse.blessingZh.contains("{weekday}"), "Chinese blessing missing {weekday}: \(verse.id)")
            XCTAssertFalse(verse.explZh.contains("——") || verse.meaningZh.contains("——") || verse.blessingZh.contains("——"),
                           "Authored zh-TW text must not use em-dash pairs (——): \(verse.id)")
            let p = verse.perspectives
            XCTAssertNotNil(p, "Missing perspectives dict: \(verse.id)")
            for lensKey in ["zen", "scholarly"] {
                let entry = p?[lensKey]
                XCTAssertNotNil(entry, "Missing \(lensKey) perspective: \(verse.id)")
                XCTAssertFalse(entry?.explEn.isEmpty ?? true, "Empty \(lensKey) explEn: \(verse.id)")
                XCTAssertFalse(entry?.explZh.isEmpty ?? true, "Empty \(lensKey) explZh: \(verse.id)")
                XCTAssertFalse(entry?.meaning.isEmpty ?? true, "Empty \(lensKey) meaning: \(verse.id)")
                XCTAssertFalse(entry?.meaningZh.isEmpty ?? true, "Empty \(lensKey) meaningZh: \(verse.id)")
                XCTAssertFalse((entry?.explZh.contains("——") ?? false) || (entry?.meaningZh.contains("——") ?? false),
                               "\(lensKey) zh-TW text must not use em-dash pairs (——): \(verse.id)")
                XCTAssertNotEqual(entry?.explEn, verse.explEn, "\(lensKey) explEn duplicates everyday: \(verse.id)")
                XCTAssertNotEqual(entry?.explZh, verse.explZh, "\(lensKey) explZh duplicates everyday: \(verse.id)")
            }
        }

        let ch10 = diamondVerses.first { $0.index == 10 }?.verseZh ?? ""
        XCTAssertTrue(ch10.contains("應無所住而生其心"), "Ch. 10 should include 應無所住而生其心")

        let ch18 = diamondVerses.first { $0.index == 18 }?.verseZh ?? ""
        XCTAssertTrue(ch18.contains("過去心不可得"), "Ch. 18 should include 過去心不可得")

        let ch19 = diamondVerses.first { $0.index == 19 }?.verseZh ?? ""
        XCTAssertTrue(ch19.contains("福德"), "Ch. 19 should quote the merit paradox, not Ch. 23")

        let ch26 = diamondVerses.first { $0.index == 26 }?.verseZh ?? ""
        XCTAssertTrue(ch26.contains("若以色見我"), "Ch. 26 should quote the iconic Gatha")

        let ch30 = diamondVerses.first { $0.index == 30 }
        XCTAssertTrue(ch30?.verseZh.contains("一合相") ?? false, "Ch. 30 should quote 一合相")
        XCTAssertFalse(ch30?.explEn.contains("lightning") ?? true, "Ch. 30 must not repeat Ch. 32's lightning simile")

        let chapter3 = diamondVerses.first { $0.index == 3 }?.en ?? ""
        XCTAssertFalse(chapter3.hasSuffix("\u{201C}"), "Chapter 3 must not trail a stray opening quote")

        let chapter26 = diamondVerses.first { $0.index == 26 }?.en ?? ""
        XCTAssertTrue(chapter26.contains("I am not to be perceived by means of any visible form,\nNor sought after by means of any audible sound;"), "Quoted Gatha must keep its line breaks")
    }
}
/// VerseText is the single source of truth for rendered verse text — the panel,
/// the favorites list and the clipboard all go through it.
final class VerseTextTests: XCTestCase {
    private let v = Verse(
        index: 3, sutra: "diamond", titleZh: "大乘正宗分", titleEn: "Great Vehicle",
        zh: "所有一切眾生之類", en: "All living beings",
        verseEn: "Lead every being to peace, then know\nno being was led.",
        verseZh: "應如是降伏其心",
        explEn: "Help without keeping score.", explZh: "幫忙不記帳。",
        meaning: "The helper dissolves.", meaningZh: "助人者亦空。",
        blessing: "May your {weekday} be spacious. 🌿", blessingZh: "願你{weekday}寬廣。🌿")

    private let monday = Calendar(identifier: .gregorian)
        .date(from: DateComponents(year: 2024, month: 1, day: 1))!

    func testQuoteAndFirstLine() {
        XCTAssertEqual(VerseText(zh: true).quote(v), "應如是降伏其心", "中 quotes the classical line bare")
        XCTAssertTrue(VerseText(zh: false).quote(v).hasPrefix("\u{201C}"), "EN verse is curly-quoted")
        XCTAssertEqual(VerseText(zh: false).firstLine(v), "Lead every being to peace, then know",
                       "list rows take only the first line")
    }

    func testExplanationMergesMeaning() {
        XCTAssertEqual(VerseText(zh: false).explanation(v),
                       "Help without keeping score. The helper dissolves.")
        XCTAssertEqual(VerseText(zh: true).explanation(v), "幫忙不記帳。助人者亦空。")
    }

    func testExplanationLensSelectionAndFallback() {
        let withPerspectives = Verse(
            index: 1, sutra: "diamond", titleZh: "法會因由分第一", titleEn: "Chapter 1",
            zh: "zh", en: "en", verseEn: "v", verseZh: "詩",
            explEn: "Everyday expl.", explZh: "日常解說。",
            meaning: "Everyday meaning.", meaningZh: "日常意涵。",
            perspectives: [
                "zen": Perspective(explEn: "Zen expl.", explZh: "禪宗直指。", meaning: "Zen mean.", meaningZh: "禪意。"),
                "scholarly": Perspective(explEn: "Scholarly expl.", explZh: "義理分析。", meaning: "Scholarly mean.", meaningZh: "義理。")
            ]
        )
        XCTAssertEqual(VerseText(zh: false).explanation(withPerspectives, lens: .everyday), "Everyday expl. Everyday meaning.")
        XCTAssertEqual(VerseText(zh: false).explanation(withPerspectives, lens: .zen), "Zen expl. Zen mean.")
        XCTAssertEqual(VerseText(zh: true).explanation(withPerspectives, lens: .scholarly), "義理分析。義理。")
        XCTAssertEqual(VerseText(zh: false).explanation(v, lens: .zen), "Help without keeping score. The helper dissolves.",
                       "missing perspectives should fall back to Everyday")
        let clip = VerseText(zh: true).clipboard(withPerspectives, on: monday, lens: .zen)
        XCTAssertTrue(clip.contains("禪宗直指。禪意。"), "clipboard should carry the active lens")
    }

    func testHeaderTitleAndChapterTitle() {
        let heart = Verse(index: 4, sutra: "heart", titleZh: "般若波羅蜜多心經", titleEn: "Heart Sutra · 4",
                          zh: "", en: "", verseEn: "x", verseZh: "x",
                          explEn: "", explZh: "", meaning: "", meaningZh: "")
        let dec24 = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2024, month: 12, day: 24))!
        XCTAssertEqual(VerseText(zh: false).headerTitle(v, on: monday, isToday: true, isFavorite: false, now: monday),
                       "Monday — Diamond Sutra · Chapter 3")
        XCTAssertEqual(VerseText(zh: false).headerTitle(v, on: monday, isToday: false, isFavorite: false, now: dec24),
                       "Jan 1 — Diamond Sutra · Chapter 3")
        XCTAssertEqual(VerseText(zh: true).headerTitle(v, on: monday, isToday: false, isFavorite: false, now: dec24),
                       "1月1日 — 金剛經 · 第3章")
        XCTAssertEqual(VerseText(zh: false).headerTitle(v, on: monday, isToday: false, isFavorite: true, now: dec24),
                       "Saved · Diamond Sutra · Chapter 3")
        XCTAssertEqual(VerseText(zh: true).headerTitle(heart, on: monday, isToday: false, isFavorite: true, now: dec24),
                       "收藏 · 心經 · 第4段")
        XCTAssertEqual(VerseText(zh: true).chapterTitle(v), "大乘正宗分")
        XCTAssertNil(VerseText(zh: true).chapterTitle(heart))
    }

    func testEmptyExplanationYieldsEmptyString() {
        let bare = Verse(index: 1, sutra: "heart", titleZh: "", titleEn: "", zh: "", en: "",
                         verseEn: "x", verseZh: "x", explEn: "", explZh: "", meaning: "", meaningZh: "")
        XCTAssertEqual(VerseText(zh: false).explanation(bare), "",
                       "no explanation and no meaning gives an empty string")
    }

    func testHeartVersesAreLabelledAsPassagesNotChapters() {
        let heart = Verse(index: 4, sutra: "heart", titleZh: "", titleEn: "", zh: "", en: "",
                          verseEn: "x", verseZh: "x", explEn: "", explZh: "", meaning: "", meaningZh: "")
        XCTAssertEqual(VerseText(zh: false).title(heart, on: monday), "Monday — Heart Sutra · 4")
        XCTAssertEqual(VerseText(zh: true).title(heart, on: monday), "星期一 — 心經 · 第4段")
    }

    func testCitationNamesTheSutraOnce() {
        let heart = Verse(index: 4, sutra: "heart", titleZh: "", titleEn: "", zh: "", en: "",
                          verseEn: "x", verseZh: "x", explEn: "", explZh: "", meaning: "", meaningZh: "")
        XCTAssertEqual(VerseText(zh: false).citation(v), "Diamond Sutra · Chapter 3")
        XCTAssertEqual(VerseText(zh: true).citation(v), "金剛經 · 第3章")
        XCTAssertEqual(VerseText(zh: false).citation(heart), "Heart Sutra · 4")
        XCTAssertEqual(VerseText(zh: true).citation(heart), "心經 · 第4段")
    }

    func testFullDateFollowsLanguage() {
        XCTAssertEqual(VerseText(zh: false).fullDate(monday), "January 1, 2024")
        XCTAssertEqual(VerseText(zh: true).fullDate(monday), "2024年1月1日")
    }

    func testOnlyTheEnglishQuoteCarriesTheParaphraseNote() {
        XCTAssertNotNil(VerseText(zh: false).quoteNote)
        XCTAssertNil(VerseText(zh: true).quoteNote)
    }

    func testWeekdayFollowsTheGivenDate() {
        XCTAssertEqual(VerseText(zh: false).title(v, on: monday), "Monday — Chapter 3")
        XCTAssertEqual(VerseText(zh: false).blessing(v, on: monday), "May your Monday be spacious. 🌿")
        XCTAssertEqual(VerseText(zh: true).title(v, on: monday), "星期一 — 第3章")
    }

    func testSourceLineFollowsLanguageAndDefaultsEmpty() {
        XCTAssertEqual(VerseText(zh: false).source(v), "")
        let credited = Verse(index: 1, sutra: "heart", titleZh: "", titleEn: "", zh: "", en: "",
                             verseEn: "", verseZh: "", explEn: "", explZh: "", meaning: "", meaningZh: "",
                             sourceEn: "Xuanzang · Müller", sourceZh: "玄奘 · Müller")
        XCTAssertEqual(VerseText(zh: false).source(credited), "Xuanzang · Müller")
        XCTAssertEqual(VerseText(zh: true).source(credited), "玄奘 · Müller")
    }

    func testClipboardSkipsEmptySections() {
        let bare = Verse(index: 1, sutra: "heart", titleZh: "", titleEn: "", zh: "", en: "",
                         verseEn: "x", verseZh: "x", explEn: "", explZh: "", meaning: "", meaningZh: "")
        let out = VerseText(zh: false).clipboard(bare, on: monday)
        XCTAssertFalse(out.contains("\n\n\n"), "an empty section must not leave a blank gap")
        XCTAssertTrue(out.contains("May your Monday be light."), "falls back to the default blessing")
    }
}

/// VerseStore loading and fallback behavior.
final class VerseStoreTests: XCTestCase {
    func testLoadFromValidJSON() {
        let testFileURL = URL(fileURLWithPath: #filePath)
        let rootURL = testFileURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let jsonURL = rootURL.appendingPathComponent("Sources/DailySutra/Resources/verses.json")
        let verses = VerseStore.load(from: jsonURL)
        XCTAssertGreaterThan(verses.count, 0, "should load verses from valid JSON")
        XCTAssertFalse(verses[0].id.isEmpty, "loaded verses should have valid IDs")
    }

    func testFallbackOnInvalidPath() {
        let invalidURL = URL(fileURLWithPath: "/nonexistent/verses.json")
        let verses = VerseStore.load(from: invalidURL)
        XCTAssertEqual(verses.count, 1, "fallback provides a single placeholder verse")
        XCTAssertEqual(verses[0].id, "diamond_0", "fallback verse has placeholder ID")
        XCTAssertTrue(verses[0].isFallback, "fallback verse must report isFallback == true")
    }

    func testFallbackOnMissingResource() {
        // Bundle.main.url returns nil for missing resources; VerseStore should handle gracefully
        let verses = VerseStore.load(from: Bundle(for: type(of: self)))
        XCTAssertEqual(verses.count, 1, "should return fallback on missing resource")
    }
}

/// Edge cases and malformed data handling.
final class VerseEdgeCasesTests: XCTestCase {
    func testEmptyVersePoolStillReturnsValidIndex() {
        let index = DailyPick.index(count: 0, for: Date())
        XCTAssertEqual(index, 0, "empty pool should return 0")
    }

    func testSingleVerseAlwaysReturnsZero() {
        for day in 0..<365 {
            let d = Calendar(identifier: .gregorian).date(byAdding: .day, value: day, to: Date())!
            let i = DailyPick.index(count: 1, for: d)
            XCTAssertEqual(i, 0, "single verse must always return index 0")
        }
    }

    func testLargeVersePoolDistribution() {
        let pool = 1000
        let cal = Calendar(identifier: .gregorian)
        let base = cal.date(from: DateComponents(year: 2024, month: 1, day: 1))!
        var indices = Set<Int>()
        for day in 0..<1000 {
            let d = cal.date(byAdding: .day, value: day, to: base)!
            indices.insert(DailyPick.index(count: pool, for: d))
        }
        XCTAssertGreaterThan(indices.count, pool / 2, "1000 days should cover >50% of a 1000-verse pool")
    }

    func testVerseWithMultilineContent() {
        let v = Verse(index: 1, sutra: "diamond", titleZh: "", titleEn: "",
                      zh: "line1\nline2", en: "line1\nline2",
                      verseEn: "verse line 1\nverse line 2", verseZh: "詩行一\n詩行二",
                      explEn: "explanation 1\nexplanation 2", explZh: "解釋1\n解釋2",
                      meaning: "meaning 1\nmeaning 2", meaningZh: "意義1\n意義2")
        let text = VerseText(zh: false)
        XCTAssertTrue(text.quote(v).contains("\n"), "multiline verse should preserve newlines")
        let first = text.firstLine(v)
        XCTAssertFalse(first.contains("\n"), "firstLine should extract only first line")
    }
}

/// Window placement and menu bar attachment persistence tests.
final class WindowPlacementPersistenceTests: XCTestCase {
    private let kAttach = "AttachToMenubar"
    private let kOriginX = "CustomPanelOriginX"
    private let kOriginY = "CustomPanelOriginY"
    private let kHasOrigin = "HasCustomPanelOrigin"

    override func setUp() {
        super.setUp()
        UserDefaults.standard.removeObject(forKey: kAttach)
        UserDefaults.standard.removeObject(forKey: kOriginX)
        UserDefaults.standard.removeObject(forKey: kOriginY)
        UserDefaults.standard.removeObject(forKey: kHasOrigin)
    }

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: kAttach)
        UserDefaults.standard.removeObject(forKey: kOriginX)
        UserDefaults.standard.removeObject(forKey: kOriginY)
        UserDefaults.standard.removeObject(forKey: kHasOrigin)
        super.tearDown()
    }

    func testDefaultAttachToMenubarIsTrue() {
        let isSet = UserDefaults.standard.object(forKey: kAttach) != nil
        XCTAssertFalse(isSet)
        let resolved = UserDefaults.standard.object(forKey: kAttach) == nil ? true : UserDefaults.standard.bool(forKey: kAttach)
        XCTAssertTrue(resolved, "Window should default to being attached to menu bar")
    }

    func testAttachToMenubarPersistence() {
        UserDefaults.standard.set(false, forKey: kAttach)
        XCTAssertFalse(UserDefaults.standard.bool(forKey: kAttach))

        UserDefaults.standard.set(true, forKey: kAttach)
        XCTAssertTrue(UserDefaults.standard.bool(forKey: kAttach))
    }

    func testCustomPanelOriginPersistence() {
        XCTAssertFalse(UserDefaults.standard.bool(forKey: kHasOrigin))

        let testX: Double = 350.5
        let testY: Double = 620.0
        UserDefaults.standard.set(testX, forKey: kOriginX)
        UserDefaults.standard.set(testY, forKey: kOriginY)
        UserDefaults.standard.set(true, forKey: kHasOrigin)

        XCTAssertTrue(UserDefaults.standard.bool(forKey: kHasOrigin))
        XCTAssertEqual(UserDefaults.standard.double(forKey: kOriginX), testX, accuracy: 0.001)
        XCTAssertEqual(UserDefaults.standard.double(forKey: kOriginY), testY, accuracy: 0.001)
    }

    func testSnapCalculationAlignsDirectlyBelowMenubar() {
        let visible = NSRect(x: 0, y: 0, width: 1920, height: 1056)
        let btnFrame = NSRect(x: 1700, y: 1056, width: 22, height: 24)
        let panelSize = NSSize(width: 400, height: 560)

        let desiredX = btnFrame.midX - (panelSize.width / 2)
        let minX = visible.minX + 8
        let maxX = max(minX, visible.maxX - panelSize.width - 8)
        let targetX = min(max(desiredX, minX), maxX)

        let gap: CGFloat = 2
        let desiredTopY = btnFrame.minY - gap
        let maxTopY = visible.maxY - gap
        let targetTopY = min(desiredTopY, maxTopY)
        let targetOriginY = targetTopY - panelSize.height

        let panelTopEdge = targetOriginY + panelSize.height
        XCTAssertEqual(panelTopEdge, 1054, "Panel top edge must sit 2 points below the menu bar item")
        XCTAssertEqual(targetTopY, 1054)
        XCTAssertGreaterThanOrEqual(targetOriginY, visible.minY)
        XCTAssertGreaterThanOrEqual(targetX, minX)
        XCTAssertLessThanOrEqual(targetX + panelSize.width, visible.maxX)
    }
}

/// The Sutra setting hands DailyPick a smaller pool; nothing else changes.
final class SutraChoiceTests: XCTestCase {
    private func bundled() -> [Verse] {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return VerseStore.load(from: root.appendingPathComponent("Sources/DailySutra/Resources/verses.json"))
    }

    func testFilterSizesAndMembership() {
        let all = bundled()
        XCTAssertEqual(SutraChoice.both.filter(all).count, 42)
        XCTAssertEqual(SutraChoice.diamond.filter(all).count, 32)
        XCTAssertEqual(SutraChoice.heart.filter(all).count, 10)
        XCTAssertTrue(SutraChoice.diamond.filter(all).allSatisfy { $0.sutra == "diamond" })
        XCTAssertTrue(SutraChoice.heart.filter(all).allSatisfy { $0.sutra == "heart" })
    }

    func testBothKeepsTheOriginalPoolOrder() {
        let all = bundled()
        XCTAssertEqual(SutraChoice.both.filter(all).map(\.id), all.map(\.id))
    }

    func testMissingSutraFallsBackToFullPool() {
        let diamondOnly = bundled().filter { $0.sutra == "diamond" }
        XCTAssertEqual(SutraChoice.heart.filter(diamondOnly).count, diamondOnly.count)
        XCTAssertTrue(SutraChoice.heart.filter([]).isEmpty)
    }

    func testEachPoolCoversItselfOncePerCycle() {
        let all = bundled()
        let cal = Calendar(identifier: .gregorian)
        let start = cal.date(from: DateComponents(year: 1970, month: 1, day: 1))!
        for choice in SutraChoice.allCases {
            let n = choice.filter(all).count
            let seen = Set((0..<n).map { cal.date(byAdding: .day, value: $0, to: start)! }
                .map { DailyPick.index(count: n, for: $0) })
            XCTAssertEqual(seen.count, n, "\(choice) must show every verse once per cycle")
        }
    }

    func testLabelsFollowLanguage() {
        XCTAssertEqual(SutraChoice.heart.label(zh: false), "Heart")
        XCTAssertEqual(SutraChoice.heart.label(zh: true), "心經")
    }
}

final class ShortcutKeyTests: XCTestCase {
    func testWorksAcrossInputSources() {
        XCTAssertEqual(ShortcutKey.normalized(chars: "t", keyCode: 17), "t")
        XCTAssertEqual(ShortcutKey.normalized(chars: "T", keyCode: 17), "t")    // Caps Lock
        XCTAssertEqual(ShortcutKey.normalized(chars: "ㄔ", keyCode: 17), "t")   // Zhuyin
        XCTAssertEqual(ShortcutKey.normalized(chars: "廿", keyCode: 17), "t")   // Cangjie
        XCTAssertEqual(ShortcutKey.normalized(chars: "y", keyCode: 17), "y")    // Dvorak: the letter wins
        XCTAssertEqual(ShortcutKey.normalized(chars: "ㄆ", keyCode: 12), "q")   // Zhuyin Q
        XCTAssertNil(ShortcutKey.normalized(chars: "ㄇ", keyCode: 0))
    }
}

final class MenuBarIconTests: XCTestCase {
    func testOnlyMenuBarFramesCountAsPlaced() {
        let main = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let above = CGRect(x: -200, y: 982, width: 1920, height: 1080)
        func placed(_ x: CGFloat, _ y: CGFloat, _ screens: [CGRect]) -> Bool {
            MenuBarIcon.isPlaced(CGRect(x: x, y: y, width: 30, height: 24), screens: screens)
        }
        XCTAssertTrue(placed(1200, 952, [main]))
        XCTAssertTrue(placed(1200, 990, [main]))            // auto-hidden menu bar
        XCTAssertTrue(placed(1500, 2036, [main, above]))    // second display
        XCTAssertFalse(placed(0, 0, [main]))                // hidden, bottom left
        XCTAssertFalse(placed(-4000, 952, [main]))          // pushed off the side
    }
}
