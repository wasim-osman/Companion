import SwiftUI
import AppKit

// Companion's visual language, modelled on Notion: warm off-white surfaces,
// a soft warm-gray sidebar, near-black warm text, and restrained accents.
// Every colour is a dynamic NSColor so light/dark switch automatically.

private func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> NSColor {
    NSColor(srgbRed: r/255, green: g/255, blue: b/255, alpha: a)
}

private func dyn(light: NSColor, dark: NSColor) -> Color {
    Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
    })
}

enum Theme {
    // Surfaces
    static let page       = dyn(light: rgb(255, 255, 255), dark: rgb(25, 25, 25))
    static let sidebar    = dyn(light: rgb(247, 247, 245), dark: rgb(32, 32, 32))
    static let block      = dyn(light: rgb(247, 246, 243), dark: rgb(37, 37, 37))
    static let elevated   = dyn(light: rgb(255, 255, 255), dark: rgb(45, 45, 45))

    // Text
    static let textPrimary   = dyn(light: rgb(55, 53, 47),   dark: rgb(235, 235, 233))
    static let textSecondary = dyn(light: rgb(120, 119, 116), dark: rgb(155, 155, 155))
    static let textTertiary  = dyn(light: rgb(155, 154, 151), dark: rgb(111, 111, 111))

    // Lines & interaction states
    static let border    = dyn(light: rgb(55, 53, 47, 0.10),  dark: rgb(255, 255, 255, 0.11))
    static let divider    = dyn(light: rgb(55, 53, 47, 0.07),  dark: rgb(255, 255, 255, 0.07))
    static let hover     = dyn(light: rgb(55, 53, 47, 0.055), dark: rgb(255, 255, 255, 0.055))
    static let selection = dyn(light: rgb(55, 53, 47, 0.09),  dark: rgb(255, 255, 255, 0.10))

    // Accents
    static let blue   = dyn(light: rgb(35, 131, 226),  dark: rgb(82, 156, 202))
    static let red    = dyn(light: rgb(224, 62, 62),   dark: rgb(235, 87, 87))
    static let purple = dyn(light: rgb(144, 101, 176), dark: rgb(168, 130, 217))
    static let green  = dyn(light: rgb(68, 131, 97),   dark: rgb(111, 176, 143))

    // Speaker colours (mic vs. system audio)
    static let speakerYou    = blue
    static let speakerGuest  = green
}

// ── Shared building blocks ────────────────────────────────────────────────────

// A soft Notion "callout"/card container.
struct BlockContainer<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(padding)
            .background(Theme.block)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: 1)
            )
    }
}

// A tiny uppercase section label, as used above Notion property rows / sidebar groups.
struct SectionLabel: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 11, weight: .semibold))
            .tracking(0.4)
            .foregroundStyle(Theme.textTertiary)
    }
}

// A subtle pill/tag (used for meeting type, durations, etc.).
struct Tag: View {
    let text: String
    var systemImage: String? = nil
    var tint: Color = Theme.textSecondary
    var body: some View {
        HStack(spacing: 4) {
            if let systemImage { Image(systemName: systemImage).font(.system(size: 10)) }
            Text(text).font(.system(size: 12, weight: .medium))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Theme.hover)
        .clipShape(Capsule())
    }
}

// A borderless row button that shows a Notion-style hover highlight.
struct HoverRow<Label: View>: View {
    var isSelected: Bool = false
    let action: () -> Void
    @ViewBuilder var label: Label
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            label
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isSelected ? Theme.selection : (hovering ? Theme.hover : .clear))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
