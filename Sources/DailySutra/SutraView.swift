import AppKit
import SutraKit
import SwiftUI

struct SutraView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var viewModel: VerseViewModel
    @State private var historyDate = Date()
    @State private var showExpanded = false

    var body: some View {
        ZStack {
            VStack(alignment: .leading, spacing: 14) {
                header
                Divider()
                if viewModel.showSettings {
                    settingsView
                } else if viewModel.showHistory {
                    historyView
                } else if viewModel.showFavorites {
                    favoritesList
                } else if showExpanded, let v = viewModel.current {
                    fullTextView(verse: v)
                } else {
                    verseCardView
                }
                controls
            }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(.regularMaterial)
                    if viewModel.warmPaper {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(colorScheme == .dark
                                  ? Color(red: 0.22, green: 0.17, blue: 0.13).opacity(0.42)
                                  : Color(red: 0.98, green: 0.95, blue: 0.89).opacity(0.55))
                    }
                }
            }

            if viewModel.showShortcuts {
                shortcutsOverlay
            }
        }
        .transaction { if reduceMotion { $0.animation = nil } }
        .alert(viewModel.lang == .zh ? "通知權限未開啟" : "Notifications Not Enabled", isPresented: $viewModel.notifyDeniedAlert) {
            Button(viewModel.lang == .zh ? "打開系統設定" : "Open System Settings") {
                viewModel.openNotificationSettings()
            }
            Button(viewModel.lang == .zh ? "取消" : "Cancel", role: .cancel) { }
        } message: {
            Text(viewModel.lang == .zh ?
                 "Daily Sutra 需要通知權限以發送每日日課提醒。請在「系統設定 > 通知 > Daily Sutra」中啟用。" :
                 "Daily Sutra needs notification permission to send daily reminders. Enable it in System Settings > Notifications > Daily Sutra.")
        }
    }

    private static let cachedHeaderIcon: NSImage? = {
        guard let url = Bundle.main.url(forResource: "MenubarIcon", withExtension: "png"),
              let img = NSImage(contentsOf: url) else { return nil }
        return img
    }()

    private var header: some View {
        HStack(spacing: 8) {
            if let icon = Self.cachedHeaderIcon {
                Image(nsImage: icon)
                    .resizable()
                    .renderingMode(.template)
                    .foregroundStyle(.secondary)
                    .frame(width: 16, height: 16)
            }
            Text(viewModel.headerTitle)
                .font(.system(size: 14, weight: .medium, design: .serif))
                .lineLimit(1)
            Spacer()

            // One-tap Language switcher pill
            Button(action: {
                withAnimation(.easeInOut(duration: 0.15)) {
                    viewModel.setLang(viewModel.lang == .en ? .zh : .en)
                }
            }) {
                Text(viewModel.lang == .en ? "中" : "EN")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .help(viewModel.lang == .en ? "切換至繁體中文" : "Switch to English")
            .accessibilityLabel(viewModel.lang == .en ? "Switch language to Traditional Chinese" : "切換語言至英文")

            // Attach to Menu Bar vs Draggable toggle button
            Button(action: {
                withAnimation(.easeInOut(duration: 0.15)) {
                    viewModel.toggleAttachToMenubar()
                }
            }) {
                Image(systemName: viewModel.attachToMenubar ? "menubar.dock.rectangle" : "arrow.up.and.down.and.arrow.left.and.right")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(viewModel.attachToMenubar ? Color.secondary : Color.accentColor)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help(viewModel.attachToMenubar
                  ? (viewModel.lang == .zh ? "視窗已依附選單列（點擊切換為自由拖曳）" : "Attached to menu bar (Click to make draggable)")
                  : (viewModel.lang == .zh ? "自由拖曳視窗（點擊依附至選單列）" : "Draggable window (Click to attach to menu bar)"))
            .accessibilityLabel(viewModel.attachToMenubar
                                ? (viewModel.lang == .zh ? "視窗已依附選單列" : "Window attached to menu bar")
                                : (viewModel.lang == .zh ? "自由拖曳視窗" : "Draggable window"))

            // Pin button
            Button(action: { viewModel.togglePin() }) {
                Image(systemName: viewModel.pinned ? "pin.fill" : "pin")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(viewModel.pinned ? Color.accentColor : Color.secondary)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help(viewModel.pinned ? (viewModel.lang == .zh ? "取消釘選視窗" : "Unpin panel") : (viewModel.lang == .zh ? "釘選視窗" : "Pin panel"))
            .accessibilityLabel(viewModel.pinned ? (viewModel.lang == .zh ? "取消釘選視窗" : "Unpin panel") : (viewModel.lang == .zh ? "釘選視窗" : "Pin panel"))

            // Settings button
            Button(action: {
                withAnimation(.easeInOut(duration: 0.15)) {
                    viewModel.toggleSettings()
                }
            }) {
                Image(systemName: viewModel.showSettings ? "gearshape.fill" : "gearshape")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(viewModel.showSettings ? Color.accentColor : Color.secondary)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help(viewModel.lang == .zh ? "偏好設定" : "Preferences")
            .accessibilityLabel(viewModel.lang == .zh ? "偏好設定" : "Preferences")
        }
    }

    private var verseCardView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if viewModel.showOnboarding {
                    onboardingBanner
                }

                if let v = viewModel.current {
                    let s = viewModel.fontScale
                    let explanation = viewModel.text.explanation(v)

                    // Pull quote
                    VStack(alignment: .leading, spacing: 8) {
                        Text(viewModel.text.quote(v))
                            .font(.system(size: 20 * s, weight: .regular, design: .serif))
                            .fixedSize(horizontal: false, vertical: true)
                            .lineSpacing(3)
                            .textSelection(.enabled)
                            .accessibilityLabel(viewModel.lang == .zh ? "經文：\(viewModel.text.quote(v))" : "Verse: \(viewModel.text.quote(v))")

                        if let note = viewModel.text.quoteNote {
                            Text(note)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }

                    // Unified Explanation paragraph without duplicate label
                    if !explanation.isEmpty {
                        Text(explanation)
                            .font(.system(size: 13 * s, weight: .regular))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .lineSpacing(4)
                            .textSelection(.enabled)
                            .accessibilityLabel(explanation)
                    }

                    Divider()

                    Text(viewModel.blessing)
                        .font(.system(size: 13 * s, weight: .regular, design: .serif))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                        .accessibilityLabel(viewModel.blessing)

                    // Full text button
                    Button(action: {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            showExpanded = true
                        }
                    }) {
                        HStack(spacing: 4) {
                            Image(systemName: "book.pages")
                            Text(viewModel.lang == .zh ? "完整經文與對照" : "Full Classical Text")
                        }
                        .font(.caption)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel(viewModel.lang == .zh ? "閱讀完整文言文與對照" : "Read full classical text and translation")

                    Spacer(minLength: 0)
                } else {
                    Text(viewModel.lang == .zh ? "尚未載入經文。" : "No verses loaded.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 2)
        }
    }

    private var onboardingBanner: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(viewModel.lang == .zh ? "使用方式" : "How it works")
                    .font(.system(size: 12, weight: .medium))
                Text(viewModel.lang == .zh ?
                     "每日隨曆日推送一則金剛經與心經法語。使用 ← / → 瀏覽日期，按 T 回到今日，⌘C 複製經文。" :
                     "One verse each day for reflection. Use ← / → to browse, T for today, ⌘C to copy.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineSpacing(2)
            }
            Spacer(minLength: 0)
            Button(action: {
                withAnimation(.easeInOut(duration: 0.15)) { viewModel.completeOnboarding() }
            }) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.tertiary)
                    .padding(4)
            }
            .buttonStyle(.plain)
            .help(viewModel.lang == .zh ? "關閉指引" : "Dismiss guide")
            .accessibilityLabel(viewModel.lang == .zh ? "關閉歡迎指引" : "Dismiss welcome guide")
        }
        .padding(12)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
        .padding(.bottom, 4)
    }

    private func fullTextView(verse v: Verse) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(viewModel.lang == .en ? "Classical Translation" : "文言文譯文")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(action: {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            showExpanded = false
                        }
                    }) {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left")
                            Text(viewModel.lang == .zh ? "返回經句" : "Back to Verse")
                        }
                        .font(.caption)
                    }
                    .buttonStyle(.bordered)
                }

                Text(viewModel.lang == .en ? v.en : v.zh)
                    .font(.system(size: 13 * viewModel.fontScale, design: .serif))
                    .fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(5)
                    .textSelection(.enabled)
                    .foregroundStyle(.primary)

                let text = VerseText(zh: viewModel.lang == .zh)
                VStack(alignment: .leading, spacing: 2) {
                    if !text.source(v).isEmpty { Text(text.source(v)) }
                    Text(text.commentaryNote)
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                Divider().padding(.vertical, 4)

                Button(action: {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        showExpanded = false
                    }
                }) {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.up")
                        Text(viewModel.lang == .zh ? "收合完整經文" : "Collapse")
                    }
                    .font(.caption)
                }
                .buttonStyle(.bordered)
            }
            .padding(.horizontal, 2)
        }
    }

    private var historyView: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(viewModel.lang == .zh ? "依日期瀏覽" : "Browse by Date")
                    .font(.system(size: 13, weight: .medium))
                Spacer()
                Button(action: {
                    withAnimation(.easeInOut(duration: 0.15)) { viewModel.showHistory = false }
                }) {
                    HStack(spacing: 4) {
                        Image(systemName: "xmark")
                        Text(viewModel.lang == .zh ? "返回" : "Back")
                    }
                    .font(.caption)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }

            DatePicker("", selection: $historyDate, in: ...Date(), displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()

            if let v = viewModel.verse(on: historyDate) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(viewModel.text.title(v, on: historyDate))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(viewModel.text.firstLine(v))
                        .font(.system(size: 12, design: .serif))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            HStack {
                Button(viewModel.lang == .zh ? "前往此日經文" : "Go to this date") {
                    withAnimation(.easeInOut(duration: 0.15)) { viewModel.jumpToDate(historyDate) }
                }
                .buttonStyle(.borderedProminent)

                Spacer()

                Button(viewModel.lang == .zh ? "返回今日" : "Return to Today") {
                    withAnimation(.easeInOut(duration: 0.15)) { viewModel.reset() }
                }
                .buttonStyle(.bordered)
            }
            Spacer(minLength: 0)
        }
        .onAppear { historyDate = min(viewModel.displayedDate, Date()) }
    }

    private var favoritesList: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(viewModel.lang == .zh ? "收藏經文 (\(viewModel.favoriteVerses.count))" : "Favorites (\(viewModel.favoriteVerses.count))")
                    .font(.system(size: 13, weight: .medium))
                Spacer()
                Button(action: {
                    withAnimation(.easeInOut(duration: 0.15)) { viewModel.showFavorites = false }
                }) {
                    HStack(spacing: 4) {
                        Image(systemName: "xmark")
                        Text(viewModel.lang == .zh ? "返回" : "Back")
                    }
                    .font(.caption)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    if viewModel.favoriteVerses.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "heart")
                                .font(.system(size: 24))
                                .foregroundStyle(.tertiary)
                            Text(viewModel.lang == .zh ?
                                 "尚未收藏任何經文。\n在經文下方輕點愛心圖示即可加入收藏。" :
                                 "No favorites yet.\nTap the heart icon on any verse to save it here.")
                                .font(.caption)
                                .multilineTextAlignment(.center)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                    } else {
                        ForEach(viewModel.favoriteVerses) { v in
                            Button {
                                withAnimation(.easeInOut(duration: 0.15)) { viewModel.show(v) }
                            } label: {
                                HStack(alignment: .center, spacing: 8) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(viewModel.text.firstLine(v))
                                            .font(.system(size: 12, design: .serif))
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                            .foregroundStyle(.primary)
                                        Text(viewModel.text.position(v))
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.vertical, 8)
                                .padding(.horizontal, 4)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Divider()
                        }
                    }
                }
                .padding(.horizontal, 2)
            }
        }
    }

    private var settingsView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(viewModel.lang == .zh ? "設定與偏好" : "Settings & Preferences")
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                    Button(action: {
                        withAnimation(.easeInOut(duration: 0.15)) { viewModel.showSettings = false }
                    }) {
                        HStack(spacing: 4) {
                            Image(systemName: "xmark")
                            Text(viewModel.lang == .zh ? "完成" : "Done")
                        }
                        .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text(viewModel.lang == .zh ? "系統與提醒" : "System & Reminders")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)

                    Toggle(viewModel.lang == .zh ? "開機時自動啟動" : "Launch at Login", isOn: Binding(
                        get: { viewModel.launchAtLogin },
                        set: { _ in viewModel.toggleLaunchAtLogin() }
                    ))
                    .toggleStyle(.checkbox)
                    .font(.caption)

                    VStack(alignment: .leading, spacing: 8) {
                        Toggle(viewModel.lang == .zh ? "每日定時提醒" : "Daily reminder", isOn: Binding(
                            get: { viewModel.notifyEnabled },
                            set: { _ in viewModel.toggleNotify() }
                        ))
                        .toggleStyle(.checkbox)
                        .font(.caption)

                        if viewModel.notifyEnabled {
                            HStack {
                                Text(viewModel.lang == .zh ? "提醒時間：" : "Time:")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                DatePicker("", selection: notifyTime, displayedComponents: .hourAndMinute)
                                    .labelsHidden()
                                    .datePickerStyle(.field)
                                    .font(.caption)
                                    .fixedSize()
                            }
                            .padding(.leading, 20)

                            if viewModel.notifyBlocked {
                                HStack(spacing: 6) {
                                    Label(viewModel.lang == .zh ? "macOS 已封鎖通知" : "Blocked by macOS",
                                          systemImage: "exclamationmark.triangle")
                                        .foregroundStyle(.secondary)
                                    Button(viewModel.lang == .zh ? "打開系統設定" : "Open System Settings") {
                                        viewModel.openNotificationSettings()
                                    }
                                    .buttonStyle(.link)
                                }
                                .font(.caption)
                                .padding(.leading, 20)
                            }
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                VStack(alignment: .leading, spacing: 12) {
                    Text(viewModel.lang == .zh ? "文字大小" : "Text Scale")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 12) {
                        Button(action: { viewModel.smaller() }) {
                            Image(systemName: "textformat.size.smaller")
                                .font(.system(size: 12))
                        }
                        .buttonStyle(.borderless)
                        .help(viewModel.lang == .zh ? "縮小文字" : "Smaller text")
                        .accessibilityLabel(viewModel.lang == .zh ? "縮小文字" : "Smaller text")

                        Text("\(Int((viewModel.fontScale * 100).rounded()))%")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(width: 44, alignment: .center)

                        Button(action: { viewModel.bigger() }) {
                            Image(systemName: "textformat.size.larger")
                                .font(.system(size: 12))
                        }
                        .buttonStyle(.borderless)
                        .help(viewModel.lang == .zh ? "放大文字" : "Larger text")
                        .accessibilityLabel(viewModel.lang == .zh ? "放大文字" : "Larger text")

                        Spacer()

                        Button(viewModel.lang == .zh ? "重設" : "Reset") {
                            viewModel.resetScale()
                        }
                        .buttonStyle(.borderless)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                VStack(alignment: .leading, spacing: 12) {
                    Text(viewModel.lang == .zh ? "每日經典" : "Daily Sutra")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)

                    Picker("", selection: Binding(
                        get: { viewModel.sutraChoice },
                        set: { viewModel.setSutraChoice($0) }
                    )) {
                        ForEach(SutraChoice.allCases) { c in
                            Text(c.label(zh: viewModel.lang == .zh)).tag(c)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                    Text(viewModel.lang == .zh
                         ? "每 \(viewModel.verses.count) 天內每段經文各出現一次，之後才會重複；切換後今日經文可能不同。"
                         : "Each of the \(viewModel.verses.count) passages appears once before any repeats. Switching can change today's verse.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                VStack(alignment: .leading, spacing: 12) {
                    Text(viewModel.lang == .zh ? "外觀" : "Appearance")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)

                    Picker("", selection: Binding(
                        get: { viewModel.appearance },
                        set: { viewModel.setAppearance($0) }
                    )) {
                        ForEach(AppearanceChoice.allCases) { a in
                            Text(a.label(zh: viewModel.lang == .zh)).tag(a)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                    Text(viewModel.lang == .zh ? "選擇淺色、深色，或跟隨系統外觀。" : "Light, dark, or follow the system appearance.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                VStack(alignment: .leading, spacing: 12) {
                    Text(viewModel.lang == .zh ? "閱讀氛圍" : "Reading Ambience")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)

                    Toggle(viewModel.lang == .zh ? "溫潤宣紙色調" : "Warm Paper Tint", isOn: Binding(
                        get: { viewModel.warmPaper },
                        set: { viewModel.setWarmPaper($0) }
                    ))
                    .toggleStyle(.checkbox)
                    .font(.caption)

                    Text(viewModel.lang == .zh ? "為晨間靜心閱讀增添柔和的宣紙底色，舒緩雙眼。" : "Adds a gentle parchment warmth for quiet morning contemplation.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .padding(.leading, 20)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                VStack(alignment: .leading, spacing: 12) {
                    Text(viewModel.lang == .zh ? "視窗位置" : "Window Placement")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)

                    Toggle(viewModel.lang == .zh ? "依附於選單列" : "Attach to Menu Bar", isOn: Binding(
                        get: { viewModel.attachToMenubar },
                        set: { viewModel.setAttachToMenubar($0) }
                    ))
                    .toggleStyle(.checkbox)
                    .font(.caption)

                    Text(viewModel.lang == .zh ? "取消勾選後可自由拖曳視窗至螢幕任意位置，並記憶位置。" : "When unchecked, you can freely drag the window anywhere on screen and remember its position.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .padding(.leading, 20)

                    if !viewModel.attachToMenubar {
                        Button(action: {
                            (NSApp.delegate as? AppDelegate)?.snapToMenubar(animate: true)
                        }) {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.up.to.line")
                                Text(viewModel.lang == .zh ? "重置至選單列下方" : "Snap to Menu Bar")
                            }
                            .font(.caption)
                        }
                        .buttonStyle(.bordered)
                        .padding(.leading, 20)
                        .padding(.top, 4)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                VStack(alignment: .leading, spacing: 8) {
                    Toggle(viewModel.lang == .zh ? "全域快捷鍵 ⌃⌥S" : "Global Shortcut ⌃⌥S", isOn: Binding(
                        get: { viewModel.globalHotKey },
                        set: { viewModel.setGlobalHotKey($0) }
                    ))
                    .toggleStyle(.checkbox)
                    .font(.caption)

                    Text(viewModel.globalHotKeyFailed
                         ? (viewModel.lang == .zh ? "macOS 無法註冊此快捷鍵，可能已被其他 App 使用。" : "macOS could not register this shortcut. Another app may be using it.")
                         : (viewModel.lang == .zh ? "在任何 App 中開啟或關閉視窗。" : "Opens or closes the panel from any app."))
                        .font(.system(size: 11))
                        .foregroundStyle(viewModel.globalHotKeyFailed ? Color.orange : Color.secondary)
                        .padding(.leading, 20)

                    Divider()

                    Button(action: { viewModel.showShortcuts = true }) {
                        HStack {
                            Image(systemName: "command")
                            Text(viewModel.lang == .zh ? "快捷鍵指引" : "Keyboard Shortcuts")
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                        }
                        .font(.caption)
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)

                    Divider()

                    Button(action: { NSApp.terminate(nil) }) {
                        HStack {
                            Image(systemName: "power")
                            Text(viewModel.lang == .zh ? "結束 Daily Sutra" : "Quit Daily Sutra")
                            Spacer()
                            keycap("⌘Q")
                        }
                        .font(.caption)
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .padding(.horizontal, 2)
        }
    }

    private var controls: some View {
        HStack(spacing: 8) {
            // Day navigation
            iconButton("chevron.left", help: viewModel.lang == .zh ? "上一日 (←)" : "Previous verse (←)") {
                viewModel.prev()
            }

            // Today button with active state indicator
            Button(action: {
                withAnimation(.easeInOut(duration: 0.15)) { viewModel.reset() }
            }) {
                HStack(spacing: 4) {
                    Image(systemName: viewModel.isToday ? "calendar" : "calendar.badge.clock")
                        .font(.system(size: 11))
                    Text(viewModel.lang == .zh ? "今日" : "Today")
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(viewModel.isToday ? .secondary : Color.accentColor)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(viewModel.isToday ? Color.clear : Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .help(viewModel.lang == .zh ? "回到今日經文 (T)" : "Return to today (T)")
            .accessibilityLabel(viewModel.lang == .zh ? "回到今日經文" : "Return to today's verse")

            iconButton("chevron.right", help: viewModel.lang == .zh ? "下一日 (→)" : "Next verse (→)") {
                viewModel.next()
            }

            Divider().frame(height: 16).padding(.horizontal, 2)

            // Secondary contemplative actions
            iconButton(viewModel.isCurrentFavorite ? "heart.fill" : "heart",
                       help: viewModel.isCurrentFavorite ?
                            (viewModel.lang == .zh ? "從收藏中移除" : "Remove from favorites") :
                            (viewModel.lang == .zh ? "加入收藏" : "Save to favorites"),
                       activeColor: viewModel.isCurrentFavorite ? .red : nil) {
                viewModel.toggleFavorite()
            }

            iconButton("bookmark",
                       help: viewModel.lang == .zh ? "收藏經文清單" : "Favorites list",
                       activeColor: viewModel.showFavorites ? Color.accentColor : nil) {
                withAnimation(.easeInOut(duration: 0.15)) { viewModel.toggleFavorites() }
            }

            iconButton("calendar",
                       help: viewModel.lang == .zh ? "依日期瀏覽" : "Browse by date",
                       activeColor: viewModel.showHistory ? Color.accentColor : nil) {
                withAnimation(.easeInOut(duration: 0.15)) { viewModel.toggleHistory() }
            }

            Spacer()

            if let v = viewModel.current {
                let label = viewModel.lang == .zh ? "以圖片分享" : "Share as image"
                ShareLink(item: ShareImage(verse: v, zh: viewModel.lang == .zh, date: viewModel.displayedDate,
                                           dark: colorScheme == .dark, warm: viewModel.warmPaper),
                          preview: SharePreview(viewModel.text.citation(v))) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(label)
                .accessibilityLabel(label)
            }

            // Copy button with feedback animation
            Button(action: {
                viewModel.copyFormatted()
            }) {
                HStack(spacing: 4) {
                    Image(systemName: viewModel.copyFeedback ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 11, weight: .medium))
                    if viewModel.copyFeedback {
                        Text(viewModel.lang == .zh ? "已複製" : "Copied")
                            .font(.system(size: 11, weight: .medium))
                    }
                }
                .foregroundStyle(viewModel.copyFeedback ? Color.green : Color.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(viewModel.copyFeedback ? Color.green.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .help(viewModel.lang == .zh ? "複製經文 (⌘C)" : "Copy formatted verse (⌘C)")
            .accessibilityLabel(viewModel.lang == .zh ? "複製經文" : "Copy formatted verse")
        }
    }

    private var notifyTime: Binding<Date> {
        Binding(
            get: {
                guard let date = Calendar.current.date(bySettingHour: viewModel.notifyMinutes / 60,
                                                        minute: viewModel.notifyMinutes % 60,
                                                        second: 0, of: Date()) else {
                    assertionFailure("Failed to construct notification time from \(viewModel.notifyMinutes) minutes")
                    return Date()
                }
                return date
            },
            set: { d in
                let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                viewModel.setNotifyMinutes((c.hour ?? 0) * 60 + (c.minute ?? 0))
            })
    }

    private func iconButton(_ sf: String, help: String, activeColor: Color? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: sf)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(activeColor ?? .secondary)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }

    private var shortcutsOverlay: some View {
        ZStack {
            Color.black.opacity(0.3).ignoresSafeArea()
                .onTapGesture { viewModel.showShortcuts = false }
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(viewModel.lang == .zh ? "鍵盤快捷鍵" : "Keyboard Shortcuts")
                        .font(.headline)
                    Spacer()
                    Button(action: { viewModel.showShortcuts = false }) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }

                VStack(spacing: 8) {
                    shortcutRow(keys: "←", desc: viewModel.lang == .zh ? "上一日經文" : "Previous verse")
                    shortcutRow(keys: "→", desc: viewModel.lang == .zh ? "下一日經文" : "Next verse")
                    shortcutRow(keys: "T", desc: viewModel.lang == .zh ? "回到今日經文" : "Return to today's verse")
                    shortcutRow(keys: "⌘C", desc: viewModel.lang == .zh ? "複製整則經文與意解" : "Copy formatted verse")
                    shortcutRow(keys: "Esc", desc: viewModel.lang == .zh ? "關閉浮動視窗" : "Close panel")
                    if viewModel.globalHotKey {
                        shortcutRow(keys: "⌃⌥S", desc: viewModel.lang == .zh ? "從任何 App 開啟或關閉" : "Open or close from any app")
                    }
                }

                Divider().padding(.vertical, 2)

                HStack {
                    Spacer()
                    Button(viewModel.lang == .zh ? "我知道了" : "Done") {
                        viewModel.showShortcuts = false
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(16)
            .frame(maxWidth: 300)
            .background(Color(nsColor: .controlBackgroundColor))
            .cornerRadius(12)
            .shadow(radius: 12)
        }
    }

    private func shortcutRow(keys: String, desc: String) -> some View {
        HStack {
            Text(desc)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            keycap(keys)
        }
    }

    private func keycap(_ keys: String) -> some View {
        Text(keys)
            .font(.system(size: 11, weight: .medium, design: .monospaced))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
    }
}
