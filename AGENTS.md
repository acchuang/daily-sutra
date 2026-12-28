# diamond-sutra-bar  (app name: "Daily Sutra", bundle: DailySutra.app)

A macOS menu bar app ("Daily Sutra") that shows a daily contemplative verse
drawn randomly from the combined pool of the **Diamond Sutra**
(金剛般若波羅蜜經, 32 品) and the **Heart Sutra** (般若波羅蜜多心經). Each verse
shows the classical Chinese line, a modern English verse, a plain-language
explanation, and a reflective meaning — toggleable between EN and 中. Heart
Sutra verses are named in the header; Diamond verses show a chapter number.

## Purpose

Daily contemplation aid. One verse rotates in per day, drawn randomly from
the combined Diamond + Heart pool; the user can switch language (中 | EN),
navigate prev/next, resize text, copy, resize the panel, and quit. Click the
menu bar icon to open the panel; it closes on focus loss.

## Tech Stack

- Swift 5.9 / SwiftUI + AppKit menu bar app (`NSStatusItem` + a resizable
  borderless-style utility `NSPanel`; replaces NSPopover so the user can drag
  to resize). `hidesOnDeactivate` closes it on focus loss.
- Swift Package Manager (no Xcode project). `Package.swift` declares the
  executable target `DailySutra` and bundles `Resources/verses.json`.
- Build: `./build.sh` → `build/DailySutra.app` (assembles bundle + Info.plist).
- Deployment target: macOS 14 (`platforms: [.macOS(.v14)]`).
- `LSUIElement: true` — no Dock icon, menu bar only.

## Data

`Sources/DailySutra/Resources/verses.json` — 42 entries (32 diamond + 10 heart):

```
{ index, sutra, titleZh, titleEn, zh, en, verseEn, verseZh, explEn, explZh, meaning, meaningZh }
```

- `sutra`: `"diamond"` or `"heart"`.
- `zh` (diamond): Kumārajīva text, public domain (5th c.). Sourced from
  Wikisource (`{{PD-old}}`); cross-reference CBETA T08n0235.
- `en` (diamond): Gemmell 1912 translation (Project Gutenberg #64623,
  pre-1928, PD). Inline footnote markers `[N]` stripped; footnote blocks
  dropped. Shown in the Full Text view.
- Heart Sutra: canonical 玄奘 (Xuanzang) text, public domain (7th c.,
  CBETA T08n0251). The Heart Sutra is a single continuous text (~260 chars);
  this app segments it into 10 contemplatable lines. `zh` holds the full
  sutra; `verseZh` is the line for that entry. `en` is Max Müller's 1894
  translation (SBE vol. 49, PD, spelling modernised), sliced to match the 10
  lines. It translates the Sanskrit, so it differs from Xuanzang in places.
  `verseEn` is the app author's modern paraphrase.
- `sourceEn` / `sourceZh`: per-verse credit line for `zh` and `en`, shown in the
  Full Text view. `scripts/build_verses.py` carries it over for Diamond.
  Commentary label ("AI-assisted, author-reviewed") lives in `VerseText`.
- `verseEn` / `explEn` / `meaning` (both sutras): modern English verse
  (app author's paraphrase), plain-language explanation, and reflective
  meaning. Editorial, NOT the canonical PD text.
- `verseZh`: authentic classical Chinese line from the section (PD sutra).
- `explZh` / `meaningZh`: modern Traditional Chinese (zh-tw) explanation and
  reflection (default `Everyday` lens), authored for this app.
- `perspectives` (optional dict keyed by `"zen"`, `"scholarly"`): alternate
  bilingual `{ explEn, explZh, meaning, meaningZh }` commentary lenses. Managed
  via `ExplanationLens` (persisted in `UserDefaults` key `ExplanationLens`),
  selectable inline beside `Full Classical Text` or in Settings.
  `scripts/build_verses.py` preserves `perspectives` on Diamond entries.
- `blessing` / `blessingZh`: closing blessing line (English / modern
  Traditional Chinese), authored for this app. Contains a `{weekday}`
  placeholder the app replaces with the live weekday. Falls back to a generic
  weekday blessing when empty.

The panel displays, per the selected language (中 | EN, persisted in
`UserDefaults` key `AppLang`): the header, the verse (pull-quote in EN with
paraphrase/commentary credits in the Full Text colophon; classical line plus
canonical `titleZh` 品名 in 中 for Diamond Sutra), one unlabelled paragraph
that merges the explanation and the reflective meaning (joined without an ASCII
space in 中), then a closing blessing line (from `blessing`/`blessingZh`, with
`{weekday}` substituted). No emoji. The header shows `<weekday> — <citation>`
for today (`<shortDate> — <citation>` when browsing past days, `Saved · <citation>`
/ `收藏 · <citation>` for favorites), where citation is `Diamond Sutra · Chapter <n>`
(`金剛經 · 第<n>章`) or `Heart Sutra · <n>` (`心經 · 第<n>段`). All of this text
is built by `VerseText` in `SutraKit`.

Prev/Next/Today nav (Next stops at today, matching the History calendar picker),
A−/A+ font scale (persisted in `FontScale`, 0.85–1.8, combined with `@ScaledMetric`), optional warm paper tint (persisted in `WarmPaperTheme`), window placement mode (persisted in `AttachToMenubar`, default true, toggled in Settings or right-click menu; custom origin in `CustomPanelOriginX`, `CustomPanelOriginY`, `HasCustomPanelOrigin`), copy with `Copied`/`已複製` badge and VoiceOver announcement, share as a PNG card (`ShareCard` with lotus mark, rendered on demand), and Quit.
Keyboard shortcuts while the panel is key: ←/→ prev/next (on `.verse` pane only; → stops at today), `T` today (ignored inside controls and shortcuts overlay), `⌘,` settings, `⌘Q` quit, `Esc` step back (`shortcutsOverlay` → non-`.verse` pane → close panel), `⌘C` copy the full formatted verse on `.verse`/`.fullText` (defers to native selection-copy when text is selected). Letters go through `ShortcutKey.normalized`, so they work under Zhuyin and
Cangjie input too. `⌃⌥S` opens or closes the panel from any app when the user turns it on
in Settings (`GlobalHotKey`, off by default; registered through Carbon, so it needs no
Accessibility permission). Right-click the menu-bar icon for a localized context menu (Show Verse / Copy
Today's Verse / Attach to Menu Bar / Snap to Menu Bar / Quit). Pane navigation uses a single `ActivePane` enum (`verse`, `fullText`, `favorites`, `history`, `settings`); the footer controls appear only on `.verse`. Settings shows the bundle version and build number at the bottom (`Daily Sutra vX.Y.Z (N)`). The panel can either be
anchored directly beneath the menu bar status item (using shared `anchoredFrame(for:)`, including the hidden-icon top-right fallback) or freely dragged across the desktop,
and a pin toggle keeps it open across focus loss (`hidesOnDeactivate` is bound to `VerseViewModel.pinned`).
The daily pick and weekday re-roll automatically at local midnight while the app
stays open (a 60s day-rollover timer resets to today's verse).
Default panel 400×560, min 320×400, user-resizable; the last size is kept in
`PanelWidth` / `PanelHeight` and clamped to the screen at launch.

**Daily pick is a deterministic pseudo-random selection seeded by the date**
(`DailyPick`: cycle-shuffle over the local day number) across the **entire
pool** (Diamond + Heart, 42 entries). Each verse appears exactly once per
42-day cycle. The pick is stable per app version; changing the pool size
reshuffles every date, and `DailyPickTests` golden dates must be updated in
the same commit. The landing-page simulator mirrors this algorithm in JS. Prev/Next browse sequentially through the pool; Today resets to
today's pick.

## Regenerating the text

`python3 scripts/build_verses.py Sources/DailySutra/Resources/verses.json`
fetches the Diamond Sutra PD sources (Wikisource Chinese + Gutenberg English)
and re-segments by the 32 品. It **merges** the existing authored fields
(`verseEn`, `verseZh`, `explEn`, `explZh`, `meaning`, `meaningZh`, `blessing`, `blessingZh`) for diamond
entries (keyed by `(sutra, index)`) and **preserves all Heart Sutra entries**
unchanged — re-extraction will not wipe them. Do NOT hand-edit the sutra text
(`zh`/`en`) — re-extract from verified PD sources.

## Structure

```
diamond-sutra-bar/
├── Package.swift            # SPM: DailySutra exe + SutraKit lib + DailySutraTests
├── build.sh
├── Info.plist
├── scripts/build_verses.py  # regenerate diamond zh/en from PD sources (network)
├── scripts/make_icon.sh      # regenerate AppIcon.icns from dailySutra.png
├── scripts/make_menubar_icon.py  # derive MenubarIcon.png template from menubaricon.png
├── Sources/DailySutra/
│   ├── SutraApp.swift       # @main App, AppLang, AppearanceChoice, Showing, ActivePane
│   ├── AppDelegate.swift    # status item, resizable CardPanel, right-click menu, keyboard monitor
│   ├── VerseViewModel.swift # app state and persisted settings
│   ├── SutraView.swift      # all panel UI
│   ├── ShareCard.swift      # the verse as a shareable PNG
│   ├── GlobalHotKey.swift   # opt-in system-wide ⌃⌥S
│   ├── DailyNotifier.swift  # schedules the opt-in daily reminders
│   └── Resources/           # verses.json, AppIcon.icns, MenubarIcon.png
├── Sources/SutraKit/
│   └── SutraKit.swift       # Verse, VerseText, SutraChoice, VerseStore, DailyPick, ShortcutKey
├── Tests/DailySutraTests/
│   └── DailyPickTests.swift # all unit tests (swift test)
└── build/DailySutra.app  (build output, gitignore)
```

`scripts/build_verses.py` — fetches the Diamond Sutra PD sources and rebuilds
the diamond `zh`/`en`; preserves authored fields and all Heart Sutra entries
(network required).

`scripts/make_menubar_icon.py` — derives the bundled `MenubarIcon.png` template
from `menubaricon.png` (a dark glyph on an opaque white background). It converts
luminance to alpha (dark → opaque, white → transparent) and downscales
(aspect preserved) so the status item renders as an auto-light/dark silhouette.
Run after replacing `menubaricon.png`. `scripts/make_icon.sh` regenerates
`AppIcon.icns` from `dailySutra.png`.

## Build & Run

```
swift build              # debug
swift test               # unit tests
./build.sh               # release + assemble .app bundle
open build/DailySutra.app
```

## Conventions

- No Xcode project file; SPM only. Do not add `.xcodeproj`.
- No new dependencies. Stdlib + AppKit/SwiftUI only.
- Sutra text is religious and public-domain: never paraphrase or fabricate.
  Re-extract from verified PD sources when updating.
- `verseEn`/`explEn`/`meaning` and the zh-tw counterparts are the app author's
  editorial rendering (paraphrase + reflection), clearly not a doctrinal claim;
  keep them descriptive and contemplative.

## Children

None.