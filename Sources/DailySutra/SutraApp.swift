import AppKit
import SutraKit
import SwiftUI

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

enum ActivePane: Equatable {
    case verse, fullText, favorites, history, settings
}
