import Darwin
import Foundation

enum NoteFileOperations {
    private static let numberPattern = try! NSRegularExpression(pattern: "^Note\\s*(\\d+)$")

    static func createNextNote(root: URL, destination: URL) throws -> URL {
        var highest = 0
        if let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey],
                                                           options: [.skipsHiddenFiles]) {
            for case let url as URL in enumerator where url.pathExtension.lowercased() == "md" {
                let stem = url.deletingPathExtension().lastPathComponent
                let range = NSRange(stem.startIndex..<stem.endIndex, in: stem)
                if let match = numberPattern.firstMatch(in: stem, range: range),
                   let numberRange = Range(match.range(at: 1), in: stem),
                   let number = Int(stem[numberRange]) {
                    highest = max(highest, number)
                }
            }
        }
        guard highest < Int.max else { throw CocoaError(.fileWriteUnknown) }
        var number = highest + 1
        while true {
            let url = destination.appendingPathComponent("Note \(number)").appendingPathExtension("md")
            let descriptor = Darwin.open(url.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
            if descriptor >= 0 {
                Darwin.close(descriptor)
                return url
            }
            if errno != EEXIST { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
            guard number < Int.max else { throw CocoaError(.fileWriteUnknown) }
            number += 1
        }
    }

    static func moveWithoutReplacing(from source: URL, to target: URL) throws {
        guard !FileManager.default.fileExists(atPath: target.path) else {
            throw CocoaError(.fileWriteFileExists)
        }
        try FileManager.default.moveItem(at: source, to: target)
    }
}
