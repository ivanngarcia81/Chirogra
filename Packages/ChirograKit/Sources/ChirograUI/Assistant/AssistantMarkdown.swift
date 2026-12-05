import SwiftUI

/// Las respuestas escritas del asistente en Markdown, con las listas como listas (el 30-nov salían «- » y «1.» tal cual:
/// `AttributedString(markdown:)` con `.inlineOnlyPreservingWhitespace` solo entiende negritas, cursivas y enlaces).
/// Se parte en bloques (párrafos, viñetas, listas numeradas y títulos) y cada uno se dibuja con su sangría; lo de dentro
/// de cada bloque sigue siendo Markdown en línea.
struct AssistantMarkdown: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(Self.blocks(text).enumerated()), id: \.offset) { _, block in
                view(block)
            }
        }
        .foregroundStyle(Palette.ink)
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func view(_ block: Block) -> some View {
        switch block {
        case .paragraph(let line):
            Text(Self.inline(line)).fixedSize(horizontal: false, vertical: true)
        case .heading(let line):
            Text(Self.inline(line)).font(.headline).fixedSize(horizontal: false, vertical: true)
        case .list(let items):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(item.marker)
                            .monospacedDigit()
                            .foregroundStyle(item.marker == "•" ? Palette.ink2 : Palette.ink)
                        Text(Self.inline(item.text)).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.leading, CGFloat(item.level) * 16)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    // MARK: Bloques

    enum Block: Equatable {
        case paragraph(String)
        case heading(String)
        case list([Item])
    }

    struct Item: Equatable {
        /// «•» en las viñetas; «1.», «2.»… en las numeradas (el número que trae el texto).
        let marker: String
        let text: String
        /// Sangría: 0 arriba, 1 dentro de otra lista (dos o más espacios delante).
        let level: Int
    }

    static func blocks(_ text: String) -> [Block] {
        var blocks: [Block] = []
        var paragraph: [String] = []
        var items: [Item] = []

        func closeParagraph() {
            if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: "\n"))) }
            paragraph = []
        }
        func closeList() {
            if !items.isEmpty { blocks.append(.list(items)) }
            items = []
        }

        for raw in text.components(separatedBy: .newlines) {
            let indent = raw.prefix { $0 == " " || $0 == "\t" }.count
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                closeParagraph()
                closeList()
            } else if let item = item(line, level: indent >= 2 ? 1 : 0) {
                closeParagraph()
                items.append(item)
            } else if let heading = heading(line) {
                closeParagraph()
                closeList()
                blocks.append(.heading(heading))
            } else if !items.isEmpty && indent >= 2, let last = items.popLast() {
                // La continuación de un punto de la lista, con sangría.
                items.append(Item(marker: last.marker, text: last.text + "\n" + line, level: last.level))
            } else {
                closeList()
                paragraph.append(line)
            }
        }
        closeParagraph()
        closeList()
        return blocks
    }

    private static func item(_ line: String, level: Int) -> Item? {
        for bullet in ["- ", "* ", "• ", "+ "] where line.hasPrefix(bullet) {
            let text = line.dropFirst(bullet.count).trimmingCharacters(in: .whitespaces)
            // «**Total:** …» empieza con «* » pero no es viñeta: «**» va pegado.
            return text.isEmpty ? nil : Item(marker: "•", text: text, level: level)
        }
        let digits = line.prefix { $0.isNumber }
        guard (1...3).contains(digits.count) else { return nil }
        let rest = line.dropFirst(digits.count)
        guard let punct = rest.first, punct == "." || punct == ")", rest.dropFirst().first == " " else { return nil }
        let text = rest.dropFirst(2).trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : Item(marker: "\(digits).", text: text, level: level)
    }

    private static func heading(_ line: String) -> String? {
        let hashes = line.prefix { $0 == "#" }.count
        guard (1...6).contains(hashes), line.dropFirst(hashes).first == " " else { return nil }
        return line.dropFirst(hashes + 1).trimmingCharacters(in: .whitespaces)
    }

    static func inline(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }
}
