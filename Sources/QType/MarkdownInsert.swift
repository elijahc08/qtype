import AppKit

enum MarkdownInsert: Int, CaseIterable {
    case heading1, heading2, heading3, bold, italic, blockquote
    case orderedList, unorderedList, inlineCode, horizontalRule, link, image
    case table, codeBlock, footnote, headingID, definitionList, strikethrough
    case taskList, emoji, highlight, subscriptText, superscriptText

    var isBasic: Bool { rawValue <= MarkdownInsert.codeBlock.rawValue }

    var menuLabel: String {
        if let shortcutLabel { return "\(title)  \(shortcutLabel)" }
        return title
    }

    var title: String {
        switch self {
        case .heading1: "Heading 1"
        case .heading2: "Heading 2"
        case .heading3: "Heading 3"
        case .bold: "Bold"
        case .italic: "Italic"
        case .blockquote: "Blockquote"
        case .orderedList: "Numbered List"
        case .unorderedList: "Bulleted List"
        case .inlineCode: "Inline Code"
        case .horizontalRule: "Horizontal Rule"
        case .link: "Link"
        case .image: "Image"
        case .table: "Table"
        case .codeBlock: "Code Block"
        case .footnote: "Footnote"
        case .headingID: "Heading ID"
        case .definitionList: "Definition List"
        case .strikethrough: "Strikethrough"
        case .taskList: "Task List"
        case .emoji: "Emoji Shortcode"
        case .highlight: "Highlight"
        case .subscriptText: "Subscript"
        case .superscriptText: "Superscript"
        }
    }

    var shortcut: (String, NSEvent.ModifierFlags)? {
        switch self {
        case .bold: ("b", [.command])
        case .italic: ("i", [.command])
        case .inlineCode: ("e", [.command])
        case .link: ("k", [.command])
        case .table: ("t", [.command])
        case .taskList: ("l", [.command])
        case .codeBlock: ("e", [.command, .shift])
        case .image: ("m", [.command, .shift])
        case .blockquote: ("b", [.command, .shift])
        case .strikethrough: ("s", [.command, .shift])
        case .heading1: ("1", [.command, .option])
        case .heading2: ("2", [.command, .option])
        case .heading3: ("3", [.command, .option])
        case .orderedList: ("o", [.command, .shift])
        case .unorderedList: ("u", [.command, .shift])
        case .horizontalRule: ("r", [.command, .shift])
        case .footnote: ("f", [.command, .shift])
        case .highlight: ("h", [.command, .shift])
        case .headingID, .definitionList, .emoji, .subscriptText, .superscriptText: nil
        }
    }

    var shortcutLabel: String? {
        guard let (key, flags) = shortcut else { return nil }
        let modifiers = (flags.contains(.control) ? "⌃" : "")
            + (flags.contains(.option) ? "⌥" : "")
            + (flags.contains(.shift) ? "⇧" : "")
            + (flags.contains(.command) ? "⌘" : "")
        return modifiers + key.uppercased()
    }

    static func matching(_ event: NSEvent) -> MarkdownInsert? {
        let flags = event.modifierFlags.intersection([.command, .option, .shift, .control])
        guard let key = event.charactersIgnoringModifiers?.lowercased() else { return nil }
        return allCases.first { feature in
            guard let shortcut = feature.shortcut else { return false }
            return shortcut.0 == key && shortcut.1 == flags
        }
    }

    var isBlock: Bool {
        switch self {
        case .heading1, .heading2, .heading3, .blockquote, .orderedList, .unorderedList,
             .horizontalRule, .table, .codeBlock, .footnote, .headingID, .definitionList, .taskList: true
        default: false
        }
    }

    var template: String {
        switch self {
        case .heading1: "# {{text}}"
        case .heading2: "## {{text}}"
        case .heading3: "### {{text}}"
        case .bold: "**{{text}}**"
        case .italic: "*{{text}}*"
        case .blockquote: "> {{text}}"
        case .orderedList: "1. {{text}}"
        case .unorderedList: "- {{text}}"
        case .inlineCode: "`{{text}}`"
        case .horizontalRule: "---\n"
        case .link: "[{{text}}](https://example.com)"
        case .image: "![{{text}}](image.png)"
        case .table: "| {{text}} | Header 2 |\n| --- | --- |\n| Cell 1 | Cell 2 |\n"
        case .codeBlock: "```\n{{text}}\n```\n"
        case .footnote: "{{text}}[^1]\n\n[^1]: Footnote text\n"
        case .headingID: "### {{text}} {#custom-id}"
        case .definitionList: "{{text}}\n: definition\n"
        case .strikethrough: "~~{{text}}~~"
        case .taskList: "- [ ] {{text}}"
        case .emoji: ":{{text}}:"
        case .highlight: "=={{text}}=="
        case .subscriptText: "~{{text}}~"
        case .superscriptText: "^{{text}}^"
        }
    }

    var placeholder: String {
        switch self {
        case .link: "link text"
        case .image: "alt text"
        case .table: "Header 1"
        case .codeBlock: "code"
        case .footnote: "Sentence"
        case .headingID: "Heading"
        case .definitionList: "Term"
        case .emoji: "joy"
        case .horizontalRule: ""
        default: "text"
        }
    }
}
