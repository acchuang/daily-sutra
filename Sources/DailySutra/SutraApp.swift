import SwiftUI
import AppKit
import Combine
import UserNotifications
import SutraKit
import QuartzCore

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
