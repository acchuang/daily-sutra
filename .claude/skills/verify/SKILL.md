---
name: verify
description: How to build, launch and drive Daily Sutra (macOS menu-bar app) to prove a change works. Use after any change to the app, before reporting it done.
---

# Verifying Daily Sutra changes

## Launch

Run a copy with its own bundle ID, so the installed app and its preferences stay untouched:

```bash
./build.sh
V=build/DailySutraVerify.app
rm -rf "$V" && cp -R build/DailySutra.app "$V"
plutil -replace CFBundleIdentifier -string com.acchuang.daily-sutra.verify "$V/Contents/Info.plist"
codesign -s - --force "$V"
defaults write com.acchuang.daily-sutra.verify AppLang en
defaults write com.acchuang.daily-sutra.verify GlobalHotKey -bool true
open -n "$V"; sleep 2
PID=$(pgrep -f '[D]ailySutraVerify.app/Contents/MacOS')
```

Always target `$PID`. The installed app has the same process name. Keep the brackets in the pattern: without them `pgrep -f` can also match your own shell.

## Opening the panel

There is no Dock icon, and the panel stays closed at launch. The launch step turns on the global shortcut (⌃⌥S), so press it (needs Accessibility permission):

```bash
osascript -e 'tell application "System Events" to key code 1 using {control down, option down}'
```

Pressing it again closes the panel. If the installed app also has this shortcut on, turn it off there first, or both may respond.

Don't rely on pressing the status item: a menu bar manager can hide the icon of a copy it doesn't know, which also removes it from the accessibility tree. The panel then opens at the top right of the screen, not under the icon. To check the status item or panel placement, look at a screenshot.

The panel is the untitled window, 400x560; ignore the hidden "Daily Sutra Settings" window. System Events can't see the buttons' accessibility labels, so find a button by its tooltip:

```bash
osascript -e "tell application \"System Events\" to tell (first process whose unix id is $PID) to perform action \"AXPress\" of (first button of group 1 of window 1 whose help starts with \"Next verse\")"
```

Confirm each step with a screenshot, because a press that finds nothing can look like success.

## Gotchas

- **`swift test` ends with "0 tests in 0 suites passed".** That line is the empty Swift Testing run. The real result is the XCTest line above it: `Executed N tests, with 0 failures`.
- **The panel hides when the app loses focus** unless it is pinned. Pin it if it disappears between steps.
- **Labels and tooltips change with the language.** Set `AppLang` to `en` before launch to match the names below. The names below are accessibility labels; two tooltips differ: "Return to today (T)" and "切換至繁體中文".
- **The first launch shows a "How it works" card.** Click "Dismiss welcome guide".

## Flows worth driving

- "Next verse" and "Previous verse" change the verse; "Return to today's verse" brings it back.
- Keyboard, with the panel focused: ← and → browse, T returns to today, ⌘C copies, ⌘, opens preferences, Esc closes.
- "Switch language to Traditional Chinese": verse, date and labels all change, with no clipped text.
- For layout changes, take a screenshot in both languages, in light and dark, at the largest text size.

## Clean up

```bash
pkill -f '[D]ailySutraVerify.app/Contents/MacOS'; sleep 1
defaults delete com.acchuang.daily-sutra.verify
rm -rf build/DailySutraVerify.app
```
