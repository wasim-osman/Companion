import SwiftUI

// Renders the AI's markdown as Notion-flavoured blocks: topic headings,
// nested bullets, checkbox action items, dividers, and paragraphs
// (with inline **bold**/*italic* via AttributedString).
struct MarkdownBlocks: View {
    let markdown: String

    private enum Kind { case h2, h3, bullet, todoOpen, todoDone, paragraph, divider }
    private struct Block: Identifiable {
        let id = UUID()
        let kind: Kind
        let text: String
        let level: Int      // indentation level for bullets/todos
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(parse()) { block in
                row(block)
            }
        }
    }

    @ViewBuilder private func row(_ b: Block) -> some View {
        switch b.kind {
        case .h2:
            Text(b.text)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
                .padding(.top, 16).padding(.bottom, 2)
        case .h3:
            Text(b.text)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .padding(.top, 10).padding(.bottom, 1)
        case .bullet:
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(b.level > 0 ? "◦" : "•").foregroundStyle(Theme.textTertiary)
                inline(b.text)
            }
            .padding(.leading, CGFloat(b.level) * 18)
        case .todoOpen, .todoDone:
            let done = b.kind == .todoDone
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: done ? "checkmark.square.fill" : "square")
                    .font(.system(size: 13))
                    .foregroundStyle(done ? Theme.blue : Theme.textTertiary)
                inline(b.text).strikethrough(done, color: Theme.textTertiary)
            }
            .padding(.leading, CGFloat(b.level) * 18)
        case .paragraph:
            inline(b.text)
        case .divider:
            Rectangle().fill(Theme.divider).frame(height: 1).padding(.vertical, 8)
        }
    }

    private func inline(_ text: String) -> Text {
        if let attr = try? AttributedString(markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
            return Text(attr).font(.system(size: 14)).foregroundStyle(Theme.textPrimary)
        }
        return Text(text).font(.system(size: 14)).foregroundStyle(Theme.textPrimary)
    }

    private func parse() -> [Block] {
        var blocks: [Block] = []
        for raw in markdown.components(separatedBy: "\n") {
            // Indentation → nesting level (tab counts as 4 spaces).
            let expanded = raw.replacingOccurrences(of: "\t", with: "    ")
            let leading = expanded.prefix { $0 == " " }.count
            let level = min(leading / 2, 3)
            let line = expanded.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }

            if line == "---" || line == "***" { blocks.append(.init(kind: .divider, text: "", level: 0)); continue }
            if line.hasPrefix("### ") { blocks.append(.init(kind: .h3, text: String(line.dropFirst(4)), level: 0)); continue }
            if line.hasPrefix("## ")  { blocks.append(.init(kind: .h2, text: String(line.dropFirst(3)), level: 0)); continue }
            if line.hasPrefix("# ")   { blocks.append(.init(kind: .h2, text: String(line.dropFirst(2)), level: 0)); continue }
            if line.hasPrefix("- [x]") || line.hasPrefix("- [X]") || line.hasPrefix("* [x]") {
                blocks.append(.init(kind: .todoDone, text: String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces), level: level)); continue
            }
            if line.hasPrefix("- [ ]") || line.hasPrefix("* [ ]") {
                blocks.append(.init(kind: .todoOpen, text: String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces), level: level)); continue
            }
            if line.hasPrefix("- ") || line.hasPrefix("* ") {
                blocks.append(.init(kind: .bullet, text: String(line.dropFirst(2)), level: level)); continue
            }
            blocks.append(.init(kind: .paragraph, text: line, level: 0))
        }
        return blocks
    }
}
