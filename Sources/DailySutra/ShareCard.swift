import CoreTransferable
import SutraKit
import SwiftUI

/// The verse on screen as a PNG, rendered only when a share target asks for it.
struct ShareImage: Transferable {
    let verse: Verse
    let zh: Bool
    let date: Date
    let dark: Bool
    let warm: Bool

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { try await $0.png() }
            .suggestedFileName("Daily Sutra.png")
    }

    @MainActor func png() throws -> Data {
        let renderer = ImageRenderer(content: ShareCard(image: self))
        renderer.scale = 2
        guard let cg = renderer.cgImage,
              let data = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
        else { throw CocoaError(.fileWriteUnknown) }
        return data
    }
}

/// Fixed width, free height: the longest verse still fits. Solid colours because
/// ImageRenderer cannot draw the panel's material.
private struct ShareCard: View {
    let image: ShareImage

    private static let lotusIcon: NSImage? = {
        guard let url = Bundle.main.url(forResource: "MenubarIcon", withExtension: "png"),
              let img = NSImage(contentsOf: url) else { return nil }
        return img
    }()

    private var text: VerseText { VerseText(zh: image.zh) }
    private var background: Color {
        switch (image.dark, image.warm) {
        case (true, true): return Color(red: 0.17, green: 0.15, blue: 0.13)
        case (true, false): return Color(white: 0.13)
        case (false, true): return Color(red: 0.97, green: 0.94, blue: 0.88)
        case (false, false): return Color(white: 0.98)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(text.quote(image.verse))
                .font(.system(size: 28, design: .serif))
                .lineSpacing(8)
                .fixedSize(horizontal: false, vertical: true)
            Divider()
            HStack(spacing: 8) {
                if let icon = Self.lotusIcon {
                    Image(nsImage: icon)
                        .resizable()
                        .renderingMode(.template)
                        .foregroundStyle(.secondary)
                        .frame(width: 14, height: 14)
                }
                Text(text.citation(image.verse))
                Spacer()
                Text(text.fullDate(image.date))
            }
            .font(.system(size: 13))
            .foregroundStyle(.secondary)
        }
        .padding(48)
        .frame(width: 540, alignment: .leading)
        .background(background)
        .environment(\.colorScheme, image.dark ? .dark : .light)
    }
}
