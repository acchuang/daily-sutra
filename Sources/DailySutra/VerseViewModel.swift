import AppKit
import ServiceManagement
import SutraKit
import SwiftUI
import os

private let logger = Logger(subsystem: "com.acchuang.daily-sutra", category: "App")

@MainActor
final class VerseViewModel: ObservableObject {
    private let allVerses: [Verse]
    @Published var sutraChoice: SutraChoice
    @Published var lens: ExplanationLens
    /// The pool the daily pick draws from.
    var verses: [Verse] { sutraChoice.filter(allVerses) }
    @Published var showing: Showing = .day(Date())
    @Published var lang: AppLang
    @Published var fontScale: Double
    @Published var launchAtLogin: Bool
    @Published var notifyEnabled: Bool
    @Published var notifyMinutes: Int       // minutes since local midnight
    @Published var favorites: Set<String>      // verse.id strings e.g. "diamond_1"
    @Published var activePane: ActivePane = .verse
    @Published var showShortcuts = false
    @Published var pinned = false      // keep panel open across focus loss
    @Published var showOnboarding = false
    @Published var notifyDeniedAlert = false
    @Published var notifyBlocked = false    // reminder is on, but macOS will not deliver it
    @Published var launchAtLoginError: String?
    @Published var copyFeedback = false
    @Published var warmPaper: Bool
    @Published var appearance: AppearanceChoice
    @Published var attachToMenubar: Bool
    @Published var globalHotKey: Bool
    @Published var globalHotKeyFailed = false

    private static let kLang = "AppLang", kScale = "FontScale", kFavs = "Favorites"
    private static let kNotify = "NotifyEnabled", kNotifyAt = "NotifyMinutes"
    private static let kOnboarded = "OnboardingCompleted", kWarmPaper = "WarmPaperTheme", kAttach = "AttachToMenubar", kSutra = "SutraChoice", kAppearance = "AppearanceChoice", kHotKey = "GlobalHotKey", kLens = "ExplanationLens"
    private static let defaultNotifyMinutes = 8 * 60
    private var rolloverTimer: Timer?
    private var copyResetWorkItem: DispatchWorkItem?
    private var currentDay: Int = 0

    init(verses: [Verse]) {
        self.allVerses = verses
        self.sutraChoice = SutraChoice(rawValue: UserDefaults.standard.string(forKey: Self.kSutra) ?? "") ?? .both
        self.lens = ExplanationLens(rawValue: UserDefaults.standard.string(forKey: Self.kLens) ?? "") ?? .everyday
        let saved = UserDefaults.standard.string(forKey: Self.kLang) ?? "en"
        self.lang = AppLang(rawValue: saved) ?? .en
        let raw = UserDefaults.standard.double(forKey: Self.kScale)
        self.fontScale = raw == 0 ? 1.0 : min(max(raw, 0.85), 1.8)
        self.launchAtLogin = SMAppService.mainApp.status == .enabled
        self.notifyEnabled = UserDefaults.standard.bool(forKey: Self.kNotify)
        let savedMinutes = UserDefaults.standard.object(forKey: Self.kNotifyAt) as? Int
        self.notifyMinutes = savedMinutes ?? Self.defaultNotifyMinutes
        self.warmPaper = UserDefaults.standard.bool(forKey: Self.kWarmPaper)
        self.globalHotKey = UserDefaults.standard.bool(forKey: Self.kHotKey)
        self.appearance = AppearanceChoice(rawValue: UserDefaults.standard.string(forKey: Self.kAppearance) ?? "") ?? .system
        if UserDefaults.standard.object(forKey: Self.kAttach) == nil {
            self.attachToMenubar = true
        } else {
            self.attachToMenubar = UserDefaults.standard.bool(forKey: Self.kAttach)
        }
        if let data = UserDefaults.standard.data(forKey: Self.kFavs) {
            if let ids = try? JSONDecoder().decode([String].self, from: data) {
                self.favorites = Set(ids)
            } else if let legacyIndices = try? JSONDecoder().decode([Int].self, from: data) {
                // Migrate legacy integer array indices to stable IDs
                let ids = legacyIndices.compactMap { verses.indices.contains($0) ? verses[$0].id : nil }
                self.favorites = Set(ids)
                if let migrated = try? JSONEncoder().encode(Array(self.favorites)) {
                    UserDefaults.standard.set(migrated, forKey: Self.kFavs)
                }
            } else {
                self.favorites = []
            }
        } else {
            self.favorites = []
        }
        self.currentDay = Self.dayKey(Date())
        self.showOnboarding = !UserDefaults.standard.bool(forKey: Self.kOnboarded)
        startRollover()
        if notifyEnabled { refreshNotifications() }
    }

    func completeOnboarding() {
        showOnboarding = false
        UserDefaults.standard.set(true, forKey: Self.kOnboarded)
    }

    // MARK: - Daily reminder

    func toggleNotify() {
        if notifyEnabled {
            notifyEnabled = false
            UserDefaults.standard.set(false, forKey: Self.kNotify)
            DailyNotifier.cancelAll()
            return
        }
        Task {
            let granted = await DailyNotifier.requestAuthorization()
            notifyEnabled = granted
            UserDefaults.standard.set(granted, forKey: Self.kNotify)
            if granted {
                notifyBlocked = false
                refreshNotifications()
            } else {
                notifyDeniedAlert = true
            }
        }
    }

    /// Permission can be revoked after the reminder was turned on. Asking again
    /// only prompts if macOS has no answer on record; otherwise it reports it.
    func refreshNotifyPermission() {
        guard notifyEnabled else { return }
        Task {
            let blocked = !(await DailyNotifier.requestAuthorization())
            if notifyBlocked, !blocked, notifyEnabled { refreshNotifications() }
            notifyBlocked = blocked
        }
    }

    func openNotificationSettings() {
        let id = Bundle.main.bundleIdentifier ?? ""
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)") {
            NSWorkspace.shared.open(url)
        }
    }

    func setNotifyMinutes(_ m: Int) {
        notifyMinutes = min(max(m, 0), 24 * 60 - 1)
        UserDefaults.standard.set(notifyMinutes, forKey: Self.kNotifyAt)
        if notifyEnabled { refreshNotifications() }
    }

    /// Re-queues the reminder horizon. Called whenever anything the queued
    /// content depends on changes — language, time, the calendar day.
    private func refreshNotifications() {
        DailyNotifier.reschedule(verses: verses, text: text,
                                 hour: notifyMinutes / 60, minute: notifyMinutes % 60)
    }

    // MARK: - Day rollover
    // The menu bar app often stays open across midnight; recompute the daily
    // pick and weekday when the local calendar day changes.
    private static func dayKey(_ d: Date) -> Int {
        Int(Calendar.current.startOfDay(for: d).timeIntervalSince1970)
    }
    private func startRollover() {
        rolloverTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkRollover() }
        }
    }
    @MainActor private func checkRollover() {
        let k = Self.dayKey(Date())
        guard k != currentDay else { return }
        currentDay = k
        // Re-point a date view at the new today. A favorite being read stays put.
        if case .day = showing { showing = .day(Date()) }
        if notifyEnabled { refreshNotifications() }   // top the horizon back up
    }

    func setLang(_ l: AppLang) {
        lang = l
        UserDefaults.standard.set(l.rawValue, forKey: Self.kLang)
        if notifyEnabled { refreshNotifications() }   // queued bodies are language-specific
    }

    func setSutraChoice(_ c: SutraChoice) {
        guard c != sutraChoice else { return }
        sutraChoice = c
        UserDefaults.standard.set(c.rawValue, forKey: Self.kSutra)
        showing = .day(Date())                        // the old date may not exist in the new pool
        activePane = .verse
        if notifyEnabled { refreshNotifications() }   // queued verses came from the old pool
    }

    func setLens(_ l: ExplanationLens) {
        guard l != lens else { return }
        lens = l
        UserDefaults.standard.set(l.rawValue, forKey: Self.kLens)
    }

    func setWarmPaper(_ enabled: Bool) {
        warmPaper = enabled
        UserDefaults.standard.set(enabled, forKey: Self.kWarmPaper)
    }

    func setAppearance(_ a: AppearanceChoice) {
        appearance = a
        UserDefaults.standard.set(a.rawValue, forKey: Self.kAppearance)
    }

    func setAttachToMenubar(_ v: Bool) {
        attachToMenubar = v
        UserDefaults.standard.set(v, forKey: Self.kAttach)
    }

    func setGlobalHotKey(_ v: Bool) {
        globalHotKey = v
        UserDefaults.standard.set(v, forKey: Self.kHotKey)
    }

    func toggleAttachToMenubar() {
        setAttachToMenubar(!attachToMenubar)
    }

    var isCurrentFavorite: Bool {
        guard let v = current else { return false }
        return favorites.contains(v.id)
    }

    func toggleFavorite() {
        guard let v = current else { return }
        if favorites.contains(v.id) {
            favorites.remove(v.id)
        } else {
            favorites.insert(v.id)
        }
        persistFavorites()
    }

    func removeFavorite(_ v: Verse) {
        favorites.remove(v.id)
        persistFavorites()
    }

    func toggleFavorites() {
        activePane = activePane == .favorites ? .verse : .favorites
    }

    func toggleHistory() {
        activePane = activePane == .history ? .verse : .history
    }

    func toggleSettings() {
        activePane = activePane == .settings ? .verse : .settings
    }

    func toggleFullText() {
        activePane = activePane == .fullText ? .verse : .fullText
    }

    // Show a saved favorite directly — it belongs to no particular day.
    func show(_ v: Verse) {
        showing = .verse(v)
        activePane = .verse
    }

    // Jump to the verse that would have shown on a given date — the daily
    // pick is a pure function of the date, so this needs no stored history.
    func jumpToDate(_ date: Date) {
        showing = .day(date)
        activePane = .verse
    }

    func verse(on date: Date) -> Verse? {
        guard !verses.isEmpty else { return nil }
        return verses[DailyPick.index(count: verses.count, for: date)]
    }

    var favoriteVerses: [Verse] {
        allVerses.filter { favorites.contains($0.id) }
    }

    private func persistFavorites() {
        if let data = try? JSONEncoder().encode(Array(favorites)) {
            UserDefaults.standard.set(data, forKey: Self.kFavs)
        }
    }

    func toggleLaunchAtLogin() {
        let svc = SMAppService.mainApp
        let enabling = !launchAtLogin
        launchAtLoginError = nil
        do {
            if enabling { try svc.register() } else { try svc.unregister() }
        } catch {
            logger.error("login item change failed: \(error.localizedDescription)")
            launchAtLoginError = error.localizedDescription
        }
        refreshLaunchAtLogin()
        // macOS holds the item until the user allows it; take them to the switch.
        if enabling, svc.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
        }
    }

    /// Reflects the actual system state, which can also change in System Settings.
    func refreshLaunchAtLogin() {
        launchAtLogin = SMAppService.mainApp.status == .enabled
        if launchAtLogin { launchAtLoginError = nil }
    }

    func bigger() { setScale(fontScale + 0.1) }
    func smaller() { setScale(fontScale - 0.1) }
    func resetScale() { setScale(1.0) }
    private func setScale(_ v: Double) {
        fontScale = min(max(v, 0.85), 1.8)
        UserDefaults.standard.set(fontScale, forKey: Self.kScale)
    }

    // The date whose verse is on screen. A favorite has none, so its weekday
    // and blessing fall back to today.
    var displayedDate: Date {
        if case .day(let d) = showing { return d }
        return Date()
    }

    var isToday: Bool {
        if case .day(let d) = showing {
            return Calendar.current.isDateInToday(d)
        }
        return false
    }

    var isShowingFavorite: Bool {
        if case .verse = showing { return true }
        return false
    }

    var canGoNext: Bool {
        if case .day(let d) = showing {
            let cal = Calendar.current
            return cal.startOfDay(for: d) < cal.startOfDay(for: Date())
        }
        return false
    }

    var current: Verse? {
        if case .verse(let v) = showing { return v }
        return verse(on: displayedDate)
    }

    var todayVerse: Verse? { verse(on: Date()) }

    private func shiftDay(_ n: Int) {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let base = cal.startOfDay(for: displayedDate)
        let target = cal.date(byAdding: .day, value: n, to: base) ?? base
        showing = .day(min(target, today))
        closePanes()   // the footer buttons stay visible there; show the verse they move to
    }

    func prev() { shiftDay(-1) }
    func next() {
        guard canGoNext else { return }
        shiftDay(1)
    }
    func reset() {
        showing = .day(Date())
        closePanes()
    }

    var isPaneOpen: Bool { activePane != .verse }
    private func closePanes() {
        activePane = .verse
    }
    func togglePin() { pinned.toggle() }

    // MARK: - Derived display text
    var text: VerseText { VerseText(zh: lang == .zh) }
    var headerTitle: String {
        text.headerTitle(current, on: displayedDate, isToday: isToday, isFavorite: isShowingFavorite)
    }
    var chapterTitle: String? { current.flatMap { text.chapterTitle($0) } }
    var blessing: String { text.blessing(current, on: displayedDate) }

    func copyFormatted() {
        guard let v = current else { return }
        copy(v, on: displayedDate)
    }

    // Always copies today's actual pick, independent of prev/next browsing —
    // used by the "Copy Today's Verse" menu item so its label stays true even
    // if the panel is currently showing a browsed-to verse.
    func copyTodayVerse() {
        guard let v = todayVerse else { return }
        copy(v, on: Date())
    }

    private func copy(_ v: Verse, on date: Date) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text.clipboard(v, on: date, lens: lens), forType: .string)
        copyFeedback = true
        NSAccessibility.post(
            element: NSApp.keyWindow ?? NSApp as Any,
            notification: .announcementRequested,
            userInfo: [
                .announcement: lang == .zh ? "已複製經文" : "Verse copied",
                .priority: NSAccessibilityPriorityLevel.high.rawValue
            ]
        )
        copyResetWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.copyFeedback = false
        }
        copyResetWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: work)
    }
}
