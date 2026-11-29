import Foundation

struct NoteSearchResult: Identifiable, Equatable {
    let url: URL
    let name: String
    let folder: String
    let modified: Date
    let excerpt: String?

    var id: URL { url }
}

enum NoteIndex {
    static func search(root: URL, query: String, folder: String? = nil, limit: Int = 100) -> [NoteSearchResult] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let canonicalRoot = NotePath.canonical(root)
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey]
        guard let enumerator = FileManager.default.enumerator(at: canonicalRoot, includingPropertiesForKeys: keys,
                                                             options: [.skipsHiddenFiles]) else { return [] }
        var found: [NoteSearchResult] = []
        for case let url as URL in enumerator {
            if Task.isCancelled { return [] }
            guard url.pathExtension.lowercased() == "md",
                  let values = try? url.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true, values.isSymbolicLink != true else { continue }
            let relative = String(url.deletingLastPathComponent().path.dropFirst(canonicalRoot.path.count + 1))
            if let folder, !folder.isEmpty, relative != folder, !relative.hasPrefix(folder + "/") { continue }
            let name = url.deletingPathExtension().lastPathComponent
            var excerpt: String?
            if !term.isEmpty && !name.localizedCaseInsensitiveContains(term) && !relative.localizedCaseInsensitiveContains(term) {
                guard let content = try? String(contentsOf: url, encoding: .utf8),
                      let match = content.range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) else { continue }
                let start = content.index(match.lowerBound, offsetBy: -40, limitedBy: content.startIndex) ?? content.startIndex
                let end = content.index(match.upperBound, offsetBy: 80, limitedBy: content.endIndex) ?? content.endIndex
                excerpt = String(content[start..<end]).replacingOccurrences(of: "\n", with: " ")
            }
            found.append(NoteSearchResult(url: url, name: name, folder: relative,
                                          modified: values.contentModificationDate ?? .distantPast, excerpt: excerpt))
        }
        found.sort {
            if $0.modified != $1.modified { return $0.modified > $1.modified }
            return $0.url.path.localizedStandardCompare($1.url.path) == .orderedAscending
        }
        return Array(found.prefix(limit))
    }
}
