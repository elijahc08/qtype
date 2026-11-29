import Foundation

enum MarkdownTableEditing {
    static func tab(source: String, selection: NSRange) -> MarkdownListEditing.Edit? {
        let text = source as NSString
        guard selection.location <= text.length, NSMaxRange(selection) <= text.length else { return nil }
        let lineRange = text.lineRange(for: NSRange(location: selection.location, length: 0))
        guard NSMaxRange(selection) <= NSMaxRange(lineRange) else { return nil }
        let line = text.substring(with: lineRange).trimmingCharacters(in: .newlines)
        guard isTableRow(line) else { return nil }
        let pipes = pipeOffsets(in: line)
        guard pipes.count >= 3 else { return nil }
        let localCaret = selection.location - lineRange.location
        if let nextPipe = pipes.dropFirst().first(where: { $0 > localCaret }), nextPipe != pipes.last {
            return move(to: lineRange.location + nextPipe + 2)
        }

        var insertionPoint = NSMaxRange(lineRange)
        if insertionPoint < text.length {
            let nextRange = text.lineRange(for: NSRange(location: insertionPoint, length: 0))
            let nextLine = text.substring(with: nextRange).trimmingCharacters(in: .newlines)
            if isSeparator(nextLine) {
                insertionPoint = NSMaxRange(nextRange)
            } else if isTableRow(nextLine) {
                return move(to: nextRange.location + (pipeOffsets(in: nextLine).first ?? 0) + 2)
            }
        }
        if insertionPoint < text.length {
            let nextRange = text.lineRange(for: NSRange(location: insertionPoint, length: 0))
            let nextLine = text.substring(with: nextRange).trimmingCharacters(in: .newlines)
            if isTableRow(nextLine) {
                return move(to: nextRange.location + (pipeOffsets(in: nextLine).first ?? 0) + 2)
            }
        }
        let prefix = insertionPoint > 0 && text.substring(with: NSRange(location: insertionPoint - 1, length: 1)) == "\n" ? "" : "\n"
        let row = "|" + String(repeating: "  |", count: pipes.count - 1)
        let suffix = insertionPoint < text.length ? "\n" : ""
        return MarkdownListEditing.Edit(range: NSRange(location: insertionPoint, length: 0),
                                        replacement: prefix + row + suffix,
                                        selection: NSRange(location: insertionPoint + prefix.utf16.count + 2, length: 0))
    }

    private static func move(to location: Int) -> MarkdownListEditing.Edit {
        MarkdownListEditing.Edit(range: NSRange(location: location, length: 0), replacement: "",
                                 selection: NSRange(location: location, length: 0))
    }

    private static func isTableRow(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.hasPrefix("|") && trimmed.hasSuffix("|") && trimmed.filter { $0 == "|" }.count >= 3
    }

    private static func isSeparator(_ line: String) -> Bool {
        isTableRow(line) && line.contains("-") && line.allSatisfy { "|:- \t".contains($0) }
    }

    private static func pipeOffsets(in line: String) -> [Int] {
        let text = line as NSString
        return (0..<text.length).filter { text.character(at: $0) == 124 }
    }
}
