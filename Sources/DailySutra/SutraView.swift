import AppKit
import SutraKit
import SwiftUI

struct SutraView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title3) private var baseQuoteSize: CGFloat = 20
    @ScaledMetric(relativeTo: .body) private var baseBodySize: CGFloat = 13.5
    @ObservedObject var viewModel: VerseViewModel
    @State private var historyDate = Date()

    private var zh: Bool { viewModel.lang == .zh }

    private var warmPaperOverlay: Color {
        colorScheme == .dark
            ? Color(red: 0.17, green: 0.14, blue: 0.12).opacity(0.72)
            : Color(red: 0.97, green: 0.94, blue: 0.88).opacity(0.78)
    }

    var body: some View {
        ZStack {
            VStack(alignment: .leading, spacing: 14) {
                header
                Divider().opacity(0.6)
                switch viewModel.activePane {
                case .settings:
                    settingsView
                case .history:
                    historyView
                case .favorites:
                    favoritesList
                case .fullText:
                    if let v = viewModel.current, !v.isFallback {
                        fullTextView(verse: v)
                    } else {
                        missingVersesView
                    }
                case .verse:
                    verseCardView
                }
                if viewModel.activePane == .verse {
                    controls
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { panelBackground }
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .accessibilityHidden(viewModel.showShortcuts)

            if viewModel.showShortcuts {
                shortcutsOverlay
            }
        }
        .transaction { if reduceMotion { $0.animation = nil } }
        .alert(zh ? "通知權限未開啟" : "Notifications Not Enabled", isPresented: $viewModel.notifyDeniedAlert) {
            Button(zh ? "打開系統設定" : "Open System Settings") {
                viewModel.openNotificationSettings()
            }
            Button(zh ? "取消" : "Cancel", role: .cancel) { }
        } message: {
            Text(zh ?
                 "Daily Sutra 需要通知權限以發送每日日課提醒。請在「系統設定 > 通知 > Daily Sutra」中啟用。" :
                 "Daily Sutra needs notification permission to send daily reminders. Enable it in System Settings > Notifications > Daily Sutra.")
        }
    }

    @ViewBuilder
    private var panelBackground: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.regularMaterial)
            if viewModel.warmPaper {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(warmPaperOverlay)
            }
        }
    }

    private static let cachedHeaderIcon: NSImage? = {
        guard let url = Bundle.main.url(forResource: "MenubarIcon", withExtension: "png"),
              let img = NSImage(contentsOf: url) else { return nil }
        return img
    }()

    private static let appVersionLine: String = {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String
        let build = info?["CFBundleVersion"] as? String
        switch (version, build) {
        case let (v?, b?) where !v.isEmpty && !b.isEmpty:
            return "Daily Sutra v\(v) (\(b))"
        case let (v?, _) where !v.isEmpty:
            return "Daily Sutra v\(v)"
        default:
            return "Daily Sutra (dev)"
        }
    }()

    private var header: some View {
        HStack(spacing: 6) {
            if let icon = Self.cachedHeaderIcon {
                Image(nsImage: icon)
                    .resizable()
                    .renderingMode(.template)
                    .foregroundStyle(.secondary)
                    .frame(width: 16, height: 16)
                    .accessibilityHidden(true)
            }
            Text(viewModel.headerTitle)
                .font(.system(size: 13.5, weight: .medium, design: .serif))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .layoutPriority(1)
            Spacer(minLength: 4)

            // One-tap Language switcher pill
            Button(action: {
                withAnimation(.easeInOut(duration: 0.15)) {
                    viewModel.setLang(zh ? .en : .zh)
                }
            }) {
                Text(zh ? "EN" : "中")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .frame(minWidth: 28, minHeight: 28)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
            .help(zh ? "Switch to English" : "切換至繁體中文")
            .accessibilityLabel(zh ? "切換語言至英文" : "Switch language to Traditional Chinese")

            // Pin button
            HoverIconButton(
                systemName: viewModel.pinned ? "pin.fill" : "pin",
                size: 12,
                help: viewModel.pinned
                    ? (zh ? "取消釘選視窗" : "Unpin panel")
                    : (zh ? "釘選視窗" : "Pin panel"),
                isActive: viewModel.pinned
            ) {
                viewModel.togglePin()
            }

            // Settings button
            HoverIconButton(
                systemName: viewModel.activePane == .settings ? "gearshape.fill" : "gearshape",
                size: 12,
                help: zh ? "偏好設定 (⌘,)" : "Preferences (⌘,)",
                accessibilityLabel: zh ? "偏好設定" : "Preferences",
                isActive: viewModel.activePane == .settings
            ) {
                withAnimation(.easeInOut(duration: 0.15)) {
                    viewModel.toggleSettings()
                }
            }
        }
    }

    private var missingVersesView: some View {
        VStack(spacing: 12) {
            Spacer(minLength: 0)
            Image(systemName: "book.closed")
                .font(.system(size: 28))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            Text(zh ? "無法載入經文資料" : "Could Not Load Verses")
                .font(.system(size: 14, weight: .medium, design: .serif))
                .foregroundStyle(.primary)
            Text(zh
                 ? "請確認 verses.json 已正確隨應用程式打包，或重新安裝 Daily Sutra。"
                 : "Ensure verses.json is bundled with the app, or reinstall Daily Sutra.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var verseCardView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if viewModel.showOnboarding {
                    onboardingBanner
                }

                if let v = viewModel.current, !v.isFallback {
                    let s = viewModel.fontScale
                    let explanation = viewModel.text.explanation(v, lens: viewModel.lens)

                    // Pull quote
                    VStack(alignment: .leading, spacing: 8) {
                        Text(viewModel.text.quote(v))
                            .font(.system(size: baseQuoteSize * s, weight: .regular, design: .serif))
                            .fixedSize(horizontal: false, vertical: true)
                            .lineSpacing(zh ? 6 : 4)
                            .textSelection(.enabled)
                            .accessibilityLabel(zh ? "經文：\(viewModel.text.quote(v))" : "Verse: \(viewModel.text.quote(v))")

                        if zh, let chapter = viewModel.chapterTitle {
                            Text(chapter)
                                .font(.system(size: 12, design: .serif))
                                .foregroundStyle(.tertiary)
                        }
                    }

                    // Unified explanation + reflection paragraph
                    if !explanation.isEmpty {
                        Text(explanation)
                            .font(.system(size: baseBodySize * s, weight: .regular))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .lineSpacing(zh ? 5 : 4)
                            .textSelection(.enabled)
                            .animation(.easeInOut(duration: 0.15), value: viewModel.lens)
                            .accessibilityLabel(explanation)
                    }

                    Divider()
                        .opacity(0.45)
                        .padding(.top, 4)

                    Text(viewModel.blessing)
                        .font(.system(size: baseBodySize * s, weight: .regular, design: .serif))
                        .italic(!zh)
                        .foregroundStyle(.primary.opacity(0.82))
                        .fixedSize(horizontal: false, vertical: true)
                        .lineSpacing(zh ? 4 : 3)
                        .padding(.top, 2)
                        .textSelection(.enabled)
                        .accessibilityLabel(viewModel.blessing)

                    // Full text button + quiet inline lens switcher
                    HStack(spacing: 8) {
                        Button(action: {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                viewModel.activePane = .fullText
                            }
                        }) {
                            HStack(spacing: 5) {
                                Image(systemName: "book.pages")
                                Text(zh ? "完整經文" : "Full Classical Text")
                            }
                            .font(.caption)
                            .lineLimit(1)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel(zh ? "閱讀完整經典原文" : "Read full classical text")

                        Spacer(minLength: 4)

                        Menu {
                            ForEach(ExplanationLens.allCases) { option in
                                Button {
                                    withAnimation(.easeInOut(duration: 0.15)) {
                                        viewModel.setLens(option)
                                    }
                                } label: {
                                    if option == viewModel.lens {
                                        Label(option.label(zh: zh), systemImage: "checkmark")
                                    } else {
                                        Text(option.label(zh: zh))
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(viewModel.lens.label(zh: zh))
                                    .lineLimit(1)
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.system(size: 9, weight: .semibold))
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .help(zh ? "切換解說視角（日常 / 禪宗 / 義理）" : "Switch commentary perspective (Everyday / Zen / Scholarly)")
                        .accessibilityLabel(zh ? "解說視角：\(viewModel.lens.label(zh: true))" : "Perspective: \(viewModel.lens.label(zh: false))")
                    }
                    .padding(.top, 2)

                    Spacer(minLength: 0)
                } else {
                    missingVersesView
                }
            }
            .padding(.horizontal, 2)
        }
    }

    private var onboardingBanner: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(zh ? "使用方式" : "How it works")
                    .font(.system(size: 12, weight: .medium))
                Text(zh ?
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
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(zh ? "關閉指引" : "Dismiss guide")
            .accessibilityLabel(zh ? "關閉歡迎指引" : "Dismiss welcome guide")
        }
        .padding(12)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
        .padding(.bottom, 4)
    }

    private func paneHeader(title: String, subtitle: String? = nil) -> some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11, design: .serif))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            Button(action: {
                withAnimation(.easeInOut(duration: 0.15)) {
                    viewModel.activePane = .verse
                }
            }) {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 10, weight: .semibold))
                    Text(zh ? "返回" : "Back")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
            .help(zh ? "返回經句 (Esc)" : "Back to verse (Esc)")
            .accessibilityLabel(zh ? "返回經句" : "Back to verse")
        }
    }

    private func highlightedHeartSutraText(_ v: Verse) -> AttributedString {
        var attributed = AttributedString(v.zh)
        attributed.foregroundColor = .secondary
        guard let range = attributed.range(of: v.verseZh) else {
            attributed.foregroundColor = .primary
            return attributed
        }
        attributed[range].foregroundColor = .primary
        attributed[range].font = .system(size: baseBodySize * viewModel.fontScale, weight: .medium, design: .serif)
        return attributed
    }

    private func fullTextView(verse v: Verse) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                paneHeader(
                    title: zh ? "經典原文" : "Classical Translation",
                    subtitle: zh ? viewModel.chapterTitle : nil
                )

                if zh, v.sutra == "heart" {
                    Text(highlightedHeartSutraText(v))
                        .font(.system(size: baseBodySize * viewModel.fontScale, design: .serif))
                        .fixedSize(horizontal: false, vertical: true)
                        .lineSpacing(7)
                        .textSelection(.enabled)
                } else {
                    Text(zh ? v.zh : v.en)
                        .font(.system(size: baseBodySize * viewModel.fontScale, design: .serif))
                        .fixedSize(horizontal: false, vertical: true)
                        .lineSpacing(zh ? 7 : 5)
                        .textSelection(.enabled)
                        .foregroundStyle(.primary)
                }

                Divider().opacity(0.45)

                let text = VerseText(zh: zh)
                VStack(alignment: .leading, spacing: 4) {
                    if !text.source(v).isEmpty { Text(text.source(v)) }
                    Text(text.commentaryNote)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 2)
        }
    }

    private var historyView: some View {
        VStack(alignment: .leading, spacing: 12) {
            paneHeader(title: zh ? "依日期瀏覽" : "Browse by Date")

            DatePicker("", selection: $historyDate, in: ...Date(), displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()

            if let v = viewModel.verse(on: historyDate), !v.isFallback {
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
                Button(zh ? "前往此日經文" : "Go to this date") {
                    withAnimation(.easeInOut(duration: 0.15)) { viewModel.jumpToDate(historyDate) }
                }
                .buttonStyle(.borderedProminent)

                Spacer()

                Button(zh ? "返回今日" : "Return to Today") {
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
            paneHeader(title: zh ? "收藏經文 (\(viewModel.favoriteVerses.count))" : "Favorites (\(viewModel.favoriteVerses.count))")

            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    if viewModel.favoriteVerses.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "heart")
                                .font(.system(size: 24))
                                .foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                            Text(zh ?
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
                            HStack(alignment: .center, spacing: 8) {
                                Button {
                                    withAnimation(.easeInOut(duration: 0.15)) { viewModel.show(v) }
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(viewModel.text.firstLine(v))
                                            .font(.system(size: 12, design: .serif))
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                            .foregroundStyle(.primary)
                                        Text(favoriteSubtitle(for: v))
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                HoverIconButton(
                                    systemName: "heart.slash",
                                    size: 11,
                                    help: zh ? "從收藏中移除" : "Remove from favorites"
                                ) {
                                    withAnimation(.easeInOut(duration: 0.15)) {
                                        viewModel.removeFavorite(v)
                                    }
                                }
                            }
                            .padding(.vertical, 6)
                            .padding(.horizontal, 4)
                            Divider().opacity(0.6)
                        }
                    }
                }
                .padding(.horizontal, 2)
            }
        }
    }

    private func favoriteSubtitle(for v: Verse) -> String {
        let citation = viewModel.text.citation(v)
        if zh, let chapter = viewModel.text.chapterTitle(v) {
            return "\(citation) · \(chapter)"
        }
        return citation
    }

    private var settingsView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                paneHeader(title: zh ? "設定與偏好" : "Settings & Preferences")

                // Group 1: Reading & Appearance
                settingsCard(title: zh ? "閱讀與外觀" : "Reading & Appearance") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(zh ? "每日經典" : "Daily Sutra")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Picker("", selection: Binding(
                            get: { viewModel.sutraChoice },
                            set: { viewModel.setSutraChoice($0) }
                        )) {
                            ForEach(SutraChoice.allCases) { c in
                                Text(c.label(zh: zh)).tag(c)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        Text(zh
                             ? "每 \(viewModel.verses.count) 天內每段經文各出現一次，之後才會重複。"
                             : "Each of the \(viewModel.verses.count) passages appears once before repeating.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }

                    Divider().opacity(0.5)

                    VStack(alignment: .leading, spacing: 6) {
                        Text(zh ? "解說視角" : "Commentary Perspective")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Picker("", selection: Binding(
                            get: { viewModel.lens },
                            set: { viewModel.setLens($0) }
                        )) {
                            ForEach(ExplanationLens.allCases) { option in
                                Text(option.label(zh: zh)).tag(option)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        Text(viewModel.lens.description(zh: zh))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }

                    Divider().opacity(0.5)

                    VStack(alignment: .leading, spacing: 6) {
                        Text(zh ? "外觀" : "Appearance")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Picker("", selection: Binding(
                            get: { viewModel.appearance },
                            set: { viewModel.setAppearance($0) }
                        )) {
                            ForEach(AppearanceChoice.allCases) { a in
                                Text(a.label(zh: zh)).tag(a)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }

                    Divider().opacity(0.5)

                    VStack(alignment: .leading, spacing: 4) {
                        Toggle(zh ? "溫潤宣紙色調" : "Warm Paper Tint", isOn: Binding(
                            get: { viewModel.warmPaper },
                            set: { viewModel.setWarmPaper($0) }
                        ))
                        .toggleStyle(.checkbox)
                        .font(.caption)

                        Text(zh ? "為晨間靜心閱讀增添柔和的宣紙底色，舒緩雙眼。" : "Adds a gentle parchment warmth for quiet morning contemplation.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .padding(.leading, 20)
                    }

                    Divider().opacity(0.5)

                    HStack(spacing: 10) {
                        Text(zh ? "文字大小" : "Text Scale")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(action: { viewModel.smaller() }) {
                            Image(systemName: "textformat.size.smaller")
                                .font(.system(size: 12))
                                .frame(width: 24, height: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .disabled(viewModel.fontScale <= 0.851)
                        .opacity(viewModel.fontScale <= 0.851 ? 0.35 : 1)
                        .help(zh ? "縮小文字" : "Smaller text")
                        .accessibilityLabel(zh ? "縮小文字" : "Smaller text")

                        Text("\(Int((viewModel.fontScale * 100).rounded()))%")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(width: 42, alignment: .center)

                        Button(action: { viewModel.bigger() }) {
                            Image(systemName: "textformat.size.larger")
                                .font(.system(size: 12))
                                .frame(width: 24, height: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .disabled(viewModel.fontScale >= 1.799)
                        .opacity(viewModel.fontScale >= 1.799 ? 0.35 : 1)
                        .help(zh ? "放大文字" : "Larger text")
                        .accessibilityLabel(zh ? "放大文字" : "Larger text")

                        Button(zh ? "重設" : "Reset") {
                            viewModel.resetScale()
                        }
                        .buttonStyle(.borderless)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .disabled(abs(viewModel.fontScale - 1.0) < 0.01)
                        .opacity(abs(viewModel.fontScale - 1.0) < 0.01 ? 0.35 : 1)
                    }
                }

                // Group 2: Reminders & Startup
                settingsCard(title: zh ? "提醒與啟動" : "Reminders & Startup") {
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle(zh ? "開機時自動啟動" : "Launch at Login", isOn: Binding(
                            get: { viewModel.launchAtLogin },
                            set: { _ in viewModel.toggleLaunchAtLogin() }
                        ))
                        .toggleStyle(.checkbox)
                        .font(.caption)

                        if let err = viewModel.launchAtLoginError {
                            Text(zh ? "無法變更開機啟動設定：\(err)" : "Could not update login item: \(err)")
                                .font(.system(size: 11))
                                .foregroundStyle(.orange)
                                .padding(.leading, 20)
                        }
                    }

                    Divider().opacity(0.5)

                    VStack(alignment: .leading, spacing: 8) {
                        Toggle(zh ? "每日定時提醒" : "Daily reminder", isOn: Binding(
                            get: { viewModel.notifyEnabled },
                            set: { _ in viewModel.toggleNotify() }
                        ))
                        .toggleStyle(.checkbox)
                        .font(.caption)

                        if viewModel.notifyEnabled {
                            HStack {
                                Text(zh ? "提醒時間：" : "Time:")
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
                                    Label(zh ? "macOS 已封鎖通知" : "Blocked by macOS",
                                          systemImage: "exclamationmark.triangle")
                                        .foregroundStyle(.secondary)
                                    Button(zh ? "打開系統設定" : "Open System Settings") {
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

                // Group 3: Window & Shortcuts
                settingsCard(title: zh ? "視窗與快捷鍵" : "Window & Shortcuts") {
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle(zh ? "依附於選單列" : "Attach to Menu Bar", isOn: Binding(
                            get: { viewModel.attachToMenubar },
                            set: { viewModel.setAttachToMenubar($0) }
                        ))
                        .toggleStyle(.checkbox)
                        .font(.caption)

                        Text(zh ? "取消勾選後可自由拖曳視窗至螢幕任意位置，並記憶位置。" : "Uncheck to drag the panel anywhere and remember its position.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .padding(.leading, 20)

                        if !viewModel.attachToMenubar {
                            Button(action: {
                                (NSApp.delegate as? AppDelegate)?.snapToMenubar(animate: true)
                            }) {
                                HStack(spacing: 4) {
                                    Image(systemName: "arrow.up.to.line")
                                    Text(zh ? "重置至選單列下方" : "Snap to Menu Bar")
                                }
                                .font(.caption)
                            }
                            .buttonStyle(.bordered)
                            .padding(.leading, 20)
                            .padding(.top, 4)
                        }
                    }

                    Divider().opacity(0.5)

                    VStack(alignment: .leading, spacing: 4) {
                        Toggle(zh ? "全域快捷鍵 ⌃⌥S" : "Global Shortcut ⌃⌥S", isOn: Binding(
                            get: { viewModel.globalHotKey },
                            set: { viewModel.setGlobalHotKey($0) }
                        ))
                        .toggleStyle(.checkbox)
                        .font(.caption)

                        Text(viewModel.globalHotKeyFailed
                             ? (zh ? "macOS 無法註冊此快捷鍵，可能已被其他 App 使用。" : "macOS could not register this shortcut. Another app may be using it.")
                             : (zh ? "在任何 App 中開啟或關閉視窗。" : "Opens or closes the panel from any app."))
                            .font(.system(size: 11))
                            .foregroundStyle(viewModel.globalHotKeyFailed ? Color.orange : Color.secondary)
                            .padding(.leading, 20)
                    }

                    Divider().opacity(0.5)

                    Button(action: { viewModel.showShortcuts = true }) {
                        HStack {
                            Image(systemName: "command")
                            Text(zh ? "快捷鍵指引" : "Keyboard Shortcuts")
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        .font(.caption)
                        .padding(.vertical, 4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                Divider().opacity(0.5).padding(.top, 2)

                Button(action: { NSApp.terminate(nil) }) {
                    HStack {
                        Image(systemName: "power")
                        Text(zh ? "結束 Daily Sutra" : "Quit Daily Sutra")
                        Spacer()
                        keycap("⌘Q")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Text(Self.appVersionLine)
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 2)
                    .textSelection(.enabled)
            }
            .padding(.horizontal, 2)
        }
    }

    private func settingsCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }

    private var controls: some View {
        // Everything here has to fit the panel's 320pt minimum width in both languages.
        HStack(spacing: 2) {
            // Day navigation
            HoverIconButton(
                systemName: "chevron.left",
                size: 13,
                help: zh ? "上一日 (←)" : "Previous verse (←)"
            ) {
                viewModel.prev()
            }

            // Today button with active state indicator
            Button(action: {
                withAnimation(.easeInOut(duration: 0.15)) { viewModel.reset() }
            }) {
                Text(zh ? "今日" : "Today")
                    .font(.system(size: 11, weight: .medium))
                    .fixedSize()
                    .foregroundStyle(viewModel.isToday ? .secondary : Color.accentColor)
                    .padding(.horizontal, 6)
                    .frame(minHeight: 28)
                    .background(
                        viewModel.isToday ? Color.clear : Color.accentColor.opacity(0.12),
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
            .help(zh ? "回到今日經文 (T)" : "Return to today (T)")
            .accessibilityLabel(zh ? "回到今日經文" : "Return to today's verse")

            HoverIconButton(
                systemName: "chevron.right",
                size: 13,
                help: zh ? "下一日 (→)" : "Next verse (→)",
                isDisabled: !viewModel.canGoNext
            ) {
                viewModel.next()
            }

            Divider().frame(height: 16).padding(.horizontal, 2)

            // Favorites & History
            HoverIconButton(
                systemName: viewModel.isCurrentFavorite ? "heart.fill" : "heart",
                size: 13,
                help: viewModel.isCurrentFavorite
                    ? (zh ? "從收藏中移除" : "Remove from favorites")
                    : (zh ? "加入收藏" : "Save to favorites"),
                activeColor: .red,
                isActive: viewModel.isCurrentFavorite
            ) {
                viewModel.toggleFavorite()
            }

            HoverIconButton(
                systemName: viewModel.activePane == .favorites ? "heart.text.square.fill" : "heart.text.square",
                size: 13,
                help: zh ? "收藏經文清單 (\(viewModel.favoriteVerses.count))" : "Favorites list (\(viewModel.favoriteVerses.count))",
                isActive: viewModel.activePane == .favorites
            ) {
                withAnimation(.easeInOut(duration: 0.15)) { viewModel.toggleFavorites() }
            }

            HoverIconButton(
                systemName: "calendar",
                size: 13,
                help: zh ? "依日期瀏覽" : "Browse by date",
                isActive: viewModel.activePane == .history
            ) {
                withAnimation(.easeInOut(duration: 0.15)) { viewModel.toggleHistory() }
            }

            Spacer(minLength: 0)

            if let v = viewModel.current, !v.isFallback {
                let label = zh ? "以圖片分享" : "Share as image"
                ShareLink(
                    item: ShareImage(verse: v, zh: zh, date: viewModel.displayedDate,
                                     dark: colorScheme == .dark, warm: viewModel.warmPaper),
                    preview: SharePreview(viewModel.text.citation(v))
                ) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .help(label)
                .accessibilityLabel(label)
            }

            // Copy button morphing into a compact pill on success
            Button(action: {
                viewModel.copyFormatted()
            }) {
                if viewModel.copyFeedback {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 3) {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .semibold))
                            Text(zh ? "已複製" : "Copied")
                                .font(.system(size: 10.5, weight: .medium))
                                .fixedSize()
                        }
                        .padding(.horizontal, 6)
                        .frame(minHeight: 28)
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(width: 28, height: 28)
                    }
                    .foregroundStyle(Color.green)
                    .background(Color.green.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                } else {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
            }
            .buttonStyle(.plain)
            .help(zh ? "複製經文 (⌘C)" : "Copy formatted verse (⌘C)")
            .accessibilityLabel(zh ? "複製經文" : "Copy formatted verse")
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

    private var shortcutsOverlay: some View {
        ZStack {
            Color.black.opacity(0.32)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .onTapGesture { viewModel.showShortcuts = false }
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(zh ? "鍵盤快捷鍵" : "Keyboard Shortcuts")
                        .font(.headline)
                    Spacer()
                    Button(action: { viewModel.showShortcuts = false }) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(.tertiary)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(zh ? "關閉快捷鍵指引 (Esc)" : "Close shortcuts guide (Esc)")
                    .accessibilityLabel(zh ? "關閉快捷鍵指引" : "Close shortcuts guide")
                }

                VStack(spacing: 8) {
                    shortcutRow(keys: "←", desc: zh ? "上一日經文" : "Previous verse")
                    shortcutRow(keys: "→", desc: zh ? "下一日經文" : "Next verse")
                    shortcutRow(keys: "T", desc: zh ? "回到今日經文" : "Return to today's verse")
                    shortcutRow(keys: "⌘C", desc: zh ? "複製整則經文與意解" : "Copy formatted verse")
                    shortcutRow(keys: "⌘,", desc: zh ? "偏好設定" : "Preferences")
                    shortcutRow(keys: "Esc", desc: zh ? "返回或關閉視窗" : "Back or close panel")
                    shortcutRow(keys: "⌘Q", desc: zh ? "結束 Daily Sutra" : "Quit Daily Sutra")
                    if viewModel.globalHotKey {
                        shortcutRow(keys: "⌃⌥S", desc: zh ? "從任何 App 開啟或關閉" : "Open or close from any app")
                    }
                }

                Divider().opacity(0.5)

                HStack {
                    Spacer()
                    Button(zh ? "我知道了" : "Done") {
                        viewModel.showShortcuts = false
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(18)
            .frame(maxWidth: 300)
            .background { panelBackground }
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.primary.opacity(0.1), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.22), radius: 16, x: 0, y: 8)
            .accessibilityAddTraits(.isModal)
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

private struct HoverIconButton: View {
    let systemName: String
    var size: CGFloat = 13
    let help: String
    var accessibilityLabel: String? = nil
    var activeColor: Color = .accentColor
    var isActive: Bool = false
    var isDisabled: Bool = false
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(isActive ? activeColor : Color.secondary)
                .frame(width: 28, height: 28)
                .background(backgroundFill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.3 : 1)
        .onHover { hovering in isHovered = hovering }
        .help(help)
        .accessibilityLabel(accessibilityLabel ?? help)
    }

    private var backgroundFill: Color {
        if isDisabled { return .clear }
        if isActive { return activeColor.opacity(0.12) }
        if isHovered { return Color.primary.opacity(0.08) }
        return .clear
    }
}
