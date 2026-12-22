import SwiftUI
import AppKit
import Combine
import ServiceManagement
import UserNotifications
import SutraKit
import QuartzCore
import os

private let logger = Logger(subsystem: "com.acchuang.daily-sutra", category: "App")

@main
struct DiamondSutraBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    var body: some Scene { Settings { EmptyView() } }
}

enum AppLang: String, CaseIterable {
    case en, zh
}

enum AppearanceChoice: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    /// nil follows the system; the panel's SwiftUI colorScheme tracks this.
    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }

    func label(zh: Bool) -> String {
        switch self {
        case .system: return zh ? "跟隨系統" : "System"
        case .light: return zh ? "淺色" : "Light"
        case .dark: return zh ? "深色" : "Dark"
        }
    }
}

/// What the panel is showing. A day resolves to a verse through DailyPick, so
/// prev/next move by real calendar days and the weekday shown matches the verse.
/// A favorite has no date of its own, so it is carried directly.
enum Showing: Equatable {
    case day(Date)
    case verse(Verse)
}

final class CardPanel: NSPanel {
    override var canBecomeKey: Bool { true }    // needed for text selection
    override var canBecomeMain: Bool { false }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, UNUserNotificationCenterDelegate {
    private var panel: NSPanel?
    private var statusItem: NSStatusItem?
    private var viewModel: VerseViewModel?
    private var keyMonitor: Any?
    private var cancellables = Set<AnyCancellable>()

    deinit {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let vm = VerseViewModel(verses: VerseStore.load())
        viewModel = vm

        let panel = CardPanel(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 560),
            styleMask: [.borderless, .resizable],
            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = true
        panel.level = .floating
        panel.minSize = NSSize(width: 320, height: 400)
        let savedSize = NSSize(width: UserDefaults.standard.double(forKey: "PanelWidth"),
                               height: UserDefaults.standard.double(forKey: "PanelHeight"))
        if savedSize.width >= panel.minSize.width, savedSize.height >= panel.minSize.height {
            // The size may come from a larger display that is no longer attached.
            let screen = NSScreen.main?.visibleFrame.size ?? savedSize
            panel.setContentSize(NSSize(width: min(savedSize.width, screen.width - 16),
                                        height: min(savedSize.height, screen.height - 16)))
        }
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = !vm.attachToMenubar
        // Use NSHostingView as contentView (not contentViewController) so the
        // window keeps its 400x560 frame; a flexible SwiftUI frame inside a
        // contentViewController collapses to a 0 fitting size and renders blank.
        let hosting = NSHostingView(rootView: SutraView(viewModel: vm))
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting
        panel.delegate = self
        self.panel = panel

        // Pin toggle: keep the panel open across focus loss while pinned.
        vm.$pinned
            .receive(on: RunLoop.main)
            .sink { [weak self] pinned in self?.panel?.hidesOnDeactivate = !pinned }
            .store(in: &cancellables)

        // Appearance override (System / Light / Dark). Sink fires on subscribe, so the saved choice applies at launch.
        vm.$appearance
            .receive(on: RunLoop.main)
            .sink { [weak self] a in self?.panel?.appearance = a.nsAppearance }
            .store(in: &cancellables)

        // Attach to menu bar toggle: lock under status item or enable dragging.
        vm.$attachToMenubar
            .receive(on: RunLoop.main)
            .sink { [weak self] attach in
                guard let self, let panel = self.panel else { return }
                panel.isMovableByWindowBackground = !attach
                if attach {
                    self.snapToMenubar(animate: true)
                }
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, let vm = self.viewModel, vm.attachToMenubar, let panel = self.panel, panel.isVisible else { return }
                self.snapToMenubar(animate: false)
            }
            .store(in: &cancellables)

        // Intercept and close any phantom SwiftUI Settings window, routing to the in-panel settings card
        NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] notif in
                guard let self, let win = notif.object as? NSWindow, win !== self.panel else { return }
                if win.title.localizedCaseInsensitiveContains("Settings") || win.title.localizedCaseInsensitiveContains("Preferences") {
                    win.orderOut(nil)
                    win.close()
                    self.openPanel()
                    self.viewModel?.showSettings = true
                }
            }
            .store(in: &cancellables)

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            for window in NSApp.windows where window !== self.panel {
                if window.title.localizedCaseInsensitiveContains("Settings") || window.title.localizedCaseInsensitiveContains("Preferences") {
                    window.orderOut(nil)
                    window.close()
                }
            }
        }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            if let url = Bundle.main.url(forResource: "MenubarIcon", withExtension: "png"),
               let img = NSImage(contentsOf: url),
               max(img.size.width, img.size.height) > 0 {
                img.isTemplate = true          // transparent silhouette → auto light/dark
                // fit within the menu bar, preserving aspect (icon is not square)
                let maxDim: CGFloat = 22
                let s = maxDim / max(img.size.width, img.size.height)
                img.size = NSSize(width: img.size.width * s, height: img.size.height * s)
                button.image = img
            } else {
                button.image = NSImage(systemSymbolName: "circle.dashed", accessibilityDescription: "Daily Sutra")
            }
            button.action = #selector(togglePanel(_:))
            button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        self.statusItem = item

        NSApp.setActivationPolicy(.accessory)

        if Bundle.main.bundleIdentifier != nil {
            UNUserNotificationCenter.current().delegate = self
        }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] ev in
            let code = ev.keyCode
            let mods = ev.modifierFlags
            let chars = ev.charactersIgnoringModifiers
            let swallow = MainActor.assumeIsolated {
                self?.handleKey(code: code, mods: mods, chars: chars) ?? false
            }
            return swallow ? nil : ev
        }
    }

    // Keyboard shortcuts while the panel is key: ← prev, → next, T today,
    // Esc close, ⌘C copy the full formatted verse (left to native selection
    // copy when text is selected). Returns true to swallow the event.
    @MainActor private func handleKey(code: UInt16, mods: NSEvent.ModifierFlags, chars: String?) -> Bool {
        guard let panel, panel.isKeyWindow, let vm = viewModel else { return false }
        let fr = panel.firstResponder
        let inControl = (fr is NSTextView) || (fr is NSControl)
        let key = ShortcutKey.normalized(chars: chars, keyCode: code)
        if code == 53 {                                          // Esc
            if vm.showShortcuts { vm.showShortcuts = false } else { panel.orderOut(nil) }
            return true
        }
        if !inControl, !vm.isPaneOpen {
            if code == 123 { vm.prev(); return true }            // ←
            if code == 124 { vm.next(); return true }            // →
        }
        if mods.contains(.command), key == "c" {
            // Defer to native copy only when the user has actually selected text;
            // otherwise copy the full formatted verse.
            if let tv = fr as? NSTextView, tv.selectedRange().length > 0 { return false }
            vm.copyFormatted(); return true
        }
        if !mods.contains(.command) && !mods.contains(.control) && !mods.contains(.option),
           key == "t" {
            vm.reset(); return true
        }
        if mods.contains(.command), key == "," {
            vm.toggleSettings(); return true
        }
        return false
    }

    @MainActor @objc func togglePanel(_ sender: Any?) {
        guard let panel else { return }
        // Right-click on the menu-bar icon → context menu (no toggle).
        if NSApp.currentEvent?.type == .rightMouseUp {
            if let button = statusItem?.button { showMenu(from: button) }
            return
        }
        if panel.isVisible {
            panel.orderOut(nil)
        } else {
            openPanel()
        }
    }

    @MainActor private func openPanel() {
        guard let panel else { return }
        let isAttached = viewModel?.attachToMenubar ?? true
        if isAttached {
            snapToMenubar()
        } else {
            restoreSavedPositionOrSnap()
        }
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @MainActor func snapToMenubar(animate: Bool = false) {
        guard let button = statusItem?.button, let panel else { return }
        guard let btnFrame = button.window?.convertToScreen(button.bounds) else { return }

        let screen = button.window?.screen ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1920, height: 1080)

        let panelWidth = panel.frame.width
        let panelHeight = panel.frame.height

        // Horizontal centering beneath the status item icon, clamped to screen margins
        let desiredX = btnFrame.midX - (panelWidth / 2)
        let minX = visible.minX + 8
        let maxX = max(minX, visible.maxX - panelWidth - 8)
        let targetX = min(max(desiredX, minX), maxX)

        // Vertical anchoring: top edge sits directly below the menu bar
        let gap: CGFloat = 2
        let desiredTopY = btnFrame.minY - gap
        let maxTopY = visible.maxY - gap
        let targetTopY = min(desiredTopY, maxTopY)

        // Cocoa origin is bottom-left
        var targetOriginY = targetTopY - panelHeight
        if targetOriginY < visible.minY && panelHeight <= visible.height {
            targetOriginY = visible.minY + 8
        }

        let targetFrame = NSRect(x: targetX, y: targetOriginY, width: panelWidth, height: panelHeight)

        if animate && panel.isVisible {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.2
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(targetFrame, display: true)
            }
        } else {
            panel.setFrame(targetFrame, display: true)
        }

        saveDetachedOrigin()
    }

    @MainActor private func restoreSavedPositionOrSnap() {
        guard let panel else { return }
        if UserDefaults.standard.bool(forKey: "HasCustomPanelOrigin") {
            let x = UserDefaults.standard.double(forKey: "CustomPanelOriginX")
            let y = UserDefaults.standard.double(forKey: "CustomPanelOriginY")
            let savedPoint = NSPoint(x: x, y: y)
            let panelRect = NSRect(origin: savedPoint, size: panel.frame.size)
            let screens = NSScreen.screens
            let onScreen = screens.contains { $0.visibleFrame.intersects(panelRect) }
            if onScreen {
                panel.setFrameOrigin(savedPoint)
                return
            }
        }
        snapToMenubar(animate: false)
    }

    // Login item and notification permission can change in System Settings while
    // the panel is closed or pinned, so re-read both whenever it gains focus.
    @MainActor func windowDidBecomeKey(_ notification: Notification) {
        viewModel?.refreshLaunchAtLogin()
        viewModel?.refreshNotifyPermission()
    }

    @MainActor func windowDidMove(_ notification: Notification) { saveDetachedOrigin() }

    @MainActor func windowDidEndLiveResize(_ notification: Notification) {
        guard let panel else { return }
        UserDefaults.standard.set(panel.frame.width, forKey: "PanelWidth")
        UserDefaults.standard.set(panel.frame.height, forKey: "PanelHeight")
        saveDetachedOrigin()   // dragging the left or bottom edge moves the origin too
    }

    @MainActor private func saveDetachedOrigin() {
        guard let panel, let vm = viewModel, !vm.attachToMenubar else { return }
        let origin = panel.frame.origin
        UserDefaults.standard.set(origin.x, forKey: "CustomPanelOriginX")
        UserDefaults.standard.set(origin.y, forKey: "CustomPanelOriginY")
        UserDefaults.standard.set(true, forKey: "HasCustomPanelOrigin")
    }

    @MainActor func windowDidResize(_ notification: Notification) {
        guard let panel, let vm = viewModel, vm.attachToMenubar else { return }
        guard let button = statusItem?.button, let btnFrame = button.window?.convertToScreen(button.bounds) else { return }
        let screen = button.window?.screen ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1920, height: 1080)
        let panelWidth = panel.frame.width
        let panelHeight = panel.frame.height

        let desiredX = btnFrame.midX - (panelWidth / 2)
        let minX = visible.minX + 8
        let maxX = max(minX, visible.maxX - panelWidth - 8)
        let targetX = min(max(desiredX, minX), maxX)

        let targetTopY = min(btnFrame.minY - 2, visible.maxY - 2)
        let targetOriginY = targetTopY - panelHeight
        panel.setFrameOrigin(NSPoint(x: targetX, y: targetOriginY))
    }

    // Right-click context menu on the menu-bar icon.
    @MainActor private func showMenu(from button: NSStatusBarButton) {
        let menu = NSMenu()
        menu.addItem(withTitle: "Show Verse", action: #selector(menuShowVerse(_:)), keyEquivalent: "")
        menu.addItem(withTitle: "Copy Today's Verse", action: #selector(menuCopyVerse(_:)), keyEquivalent: "")
        menu.addItem(.separator())
        let isAttached = viewModel?.attachToMenubar ?? true
        let attachItem = NSMenuItem(title: "Attach to Menu Bar", action: #selector(menuToggleAttach(_:)), keyEquivalent: "")
        attachItem.state = isAttached ? .on : .off
        menu.addItem(attachItem)
        if !isAttached {
            menu.addItem(withTitle: "Snap to Menu Bar", action: #selector(menuSnapToMenubar(_:)), keyEquivalent: "")
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Daily Sutra", action: #selector(menuQuit(_:)), keyEquivalent: "q")
        for item in menu.items { item.target = self }
        if let evt = NSApp.currentEvent {
            NSMenu.popUpContextMenu(menu, with: evt, for: button)
        }
    }

    // Tapping the daily reminder opens the panel on today's verse.
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse) async {
        await MainActor.run {
            viewModel?.reset()
            openPanel()
        }
    }

    // The app is an accessory, but show the banner anyway if macOS considers it frontmost.
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions { [.banner, .sound] }

    @MainActor @objc func menuShowVerse(_ s: Any?) { openPanel() }
    @MainActor @objc func menuCopyVerse(_ s: Any?) { viewModel?.copyTodayVerse() }
    @MainActor @objc func menuToggleAttach(_ s: Any?) { viewModel?.toggleAttachToMenubar() }
    @MainActor @objc func menuSnapToMenubar(_ s: Any?) { snapToMenubar(animate: true) }
    @MainActor @objc func showSettingsWindow(_ s: Any?) {
        openPanel()
        viewModel?.showSettings = true
    }
    @MainActor @objc func showPreferencesWindow(_ s: Any?) {
        openPanel()
        viewModel?.showSettings = true
    }
    @objc func menuQuit(_ s: Any?) { NSApp.terminate(nil) }
}

@MainActor
final class VerseViewModel: ObservableObject {
    private let allVerses: [Verse]
    @Published var sutraChoice: SutraChoice
    /// The pool the daily pick draws from.
    var verses: [Verse] { sutraChoice.filter(allVerses) }
    @Published var showing: Showing = .day(Date())
    @Published var lang: AppLang
    @Published var fontScale: Double
    @Published var launchAtLogin: Bool
    @Published var notifyEnabled: Bool
    @Published var notifyMinutes: Int       // minutes since local midnight
    @Published var favorites: Set<String>      // verse.id strings e.g. "diamond_1"
    @Published var showFavorites = false
    @Published var showHistory = false
    @Published var showSettings = false
    @Published var showShortcuts = false
    @Published var pinned = false      // keep panel open across focus loss
    @Published var showOnboarding = false
    @Published var notifyDeniedAlert = false
    @Published var notifyBlocked = false    // reminder is on, but macOS will not deliver it
    @Published var copyFeedback = false
    @Published var warmPaper: Bool
    @Published var appearance: AppearanceChoice
    @Published var attachToMenubar: Bool

    private static let kLang = "AppLang", kScale = "FontScale", kFavs = "Favorites"
    private static let kNotify = "NotifyEnabled", kNotifyAt = "NotifyMinutes"
    private static let kOnboarded = "OnboardingCompleted", kWarmPaper = "WarmPaperTheme", kAttach = "AttachToMenubar", kSutra = "SutraChoice", kAppearance = "AppearanceChoice"
    private static let defaultNotifyMinutes = 8 * 60
    private var rolloverTimer: Timer?
    private var currentDay: Int = 0

    init(verses: [Verse]) {
        self.allVerses = verses
        self.sutraChoice = SutraChoice(rawValue: UserDefaults.standard.string(forKey: Self.kSutra) ?? "") ?? .both
        let saved = UserDefaults.standard.string(forKey: Self.kLang) ?? "en"
        self.lang = AppLang(rawValue: saved) ?? .en
        let raw = UserDefaults.standard.double(forKey: Self.kScale)
        self.fontScale = raw == 0 ? 1.0 : min(max(raw, 0.85), 1.8)
        self.launchAtLogin = SMAppService.mainApp.status == .enabled
        self.notifyEnabled = UserDefaults.standard.bool(forKey: Self.kNotify)
        let savedMinutes = UserDefaults.standard.object(forKey: Self.kNotifyAt) as? Int
        self.notifyMinutes = savedMinutes ?? Self.defaultNotifyMinutes
        self.warmPaper = UserDefaults.standard.bool(forKey: Self.kWarmPaper)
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
        if notifyEnabled { refreshNotifications() }   // queued verses came from the old pool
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

    func toggleFavorites() {
        showHistory = false
        showSettings = false
        showFavorites.toggle()
    }

    func toggleHistory() {
        showFavorites = false
        showSettings = false
        showHistory.toggle()
    }

    func toggleSettings() {
        showFavorites = false
        showHistory = false
        showSettings.toggle()
    }

    // Show a saved favorite directly — it belongs to no particular day.
    func show(_ v: Verse) {
        showing = .verse(v)
        showFavorites = false
    }

    // Jump to the verse that would have shown on a given date — the daily
    // pick is a pure function of the date, so this needs no stored history.
    func jumpToDate(_ date: Date) {
        showing = .day(date)
        showHistory = false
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
        do {
            if enabling { try svc.register() } else { try svc.unregister() }
        } catch {
            logger.error("login item change failed: \(error.localizedDescription)")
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

    var current: Verse? {
        if case .verse(let v) = showing { return v }
        return verse(on: displayedDate)
    }

    var todayVerse: Verse? { verse(on: Date()) }

    private func shiftDay(_ n: Int) {
        let cal = Calendar.current
        let base = cal.startOfDay(for: displayedDate)
        showing = .day(cal.date(byAdding: .day, value: n, to: base) ?? base)
        closePanes()   // the footer buttons stay visible there; show the verse they move to
    }

    func prev() { shiftDay(-1) }
    func next() { shiftDay(1) }
    func reset() {
        showing = .day(Date())
        closePanes()
    }

    var isPaneOpen: Bool { showFavorites || showHistory || showSettings }
    private func closePanes() {
        showFavorites = false
        showHistory = false
        showSettings = false
    }
    func togglePin() { pinned.toggle() }

    // MARK: - Derived display text
    var text: VerseText { VerseText(zh: lang == .zh) }
    var headerTitle: String { text.title(current, on: displayedDate) }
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
        NSPasteboard.general.setString(text.clipboard(v, on: date), forType: .string)
        copyFeedback = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in
            self?.copyFeedback = false
        }
    }
}
