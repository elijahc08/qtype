import Foundation

enum MarkdownListEditing {
    enum Action { case newline, indent, outdent, toggleTask }

    struct Edit {
        let range: NSRange
        let replacement: String
        let selection: NSRange?
    }

    struct ListLine {
        let indent: String
        let marker: String
        let content: String

        var isEmpty: Bool {
            if content.isEmpty { return true }
            guard let checkbox = checkbox else { return false }
            return content.dropFirst(checkbox.count).trimmingCharacters(in: .whitespaces).isEmpty
        }

        var markerToRemove: String {
            indent + marker + " " + content
        }

        var nextMarker: String {
            let base: String
            if let number = Int(marker.dropLast()), let last = marker.last {
                base = "\(number + 1)\(last)"
            } else {
                base = marker
            }
            return base + (checkbox == nil ? "" : " [ ]")
        }

        private var checkbox: String? {
            guard content.count >= 3 else { return nil }
            let prefix = String(content.prefix(3))
            guard ["[ ]", "[x]", "[X]"].contains(prefix) else { return nil }
            if content.count > 3 && content.dropFirst(3).first != " " { return nil }
            return prefix
        }
    }

    private static let pattern = try! NSRegularExpression(pattern: "^([ \\t]*)([-*+]|[0-9]+[.)]) (.*)$")

    static func parse(_ text: String) -> ListLine? {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = pattern.firstMatch(in: text, range: range),
              let indentRange = Range(match.range(at: 1), in: text),
              let markerRange = Range(match.range(at: 2), in: text),
              let contentRange = Range(match.range(at: 3), in: text) else { return nil }
        return ListLine(indent: String(text[indentRange]), marker: String(text[markerRange]), content: String(text[contentRange]))
    }

    static func edit(_ action: Action, source: String, selection: NSRange) -> Edit? {
        let text = source as NSString
        guard selection.location <= text.length, NSMaxRange(selection) <= text.length else { return nil }
        let lineRange = text.lineRange(for: NSRange(location: selection.location, length: 0))
        let line = text.substring(with: lineRange).trimmingCharacters(in: .newlines)
        guard let item = parse(line) else { return nil }
        switch action {
        case .newline:
            guard selection.length == 0 else { return nil }
            if item.isEmpty {
                return Edit(range: NSRange(location: lineRange.location, length: item.markerToRemove.utf16.count),
                            replacement: "", selection: nil)
            }
            return Edit(range: selection, replacement: "\n\(item.indent)\(item.nextMarker) ", selection: nil)
        case .indent:
            let spaces = String(repeating: " ", count: item.marker.utf16.count + 1)
            return Edit(range: NSRange(location: lineRange.location, length: 0), replacement: spaces,
                        selection: NSRange(location: selection.location + spaces.utf16.count, length: selection.length))
        case .outdent:
            guard !item.indent.isEmpty else { return nil }
            let count = min(item.indent.utf16.count, item.marker.utf16.count + 1)
            return Edit(range: NSRange(location: lineRange.location, length: count), replacement: "",
                        selection: NSRange(location: max(lineRange.location, selection.location - count),
                                           length: selection.length))
        case .toggleTask:
            let replacement: String
            if item.content.hasPrefix("[ ]") { replacement = "[x]" }
            else if item.content.hasPrefix("[x]") || item.content.hasPrefix("[X]") { replacement = "[ ]" }
            else { return nil }
            let location = lineRange.location + item.indent.utf16.count + item.marker.utf16.count + 1
            return Edit(range: NSRange(location: location, length: 3), replacement: replacement, selection: selection)
        }
    }
}
