import Darwin
import Foundation

enum NotePath {
    static func canonical(_ url: URL) -> URL {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        guard realpath(url.path, &buffer) != nil else { return url.standardizedFileURL }
        return URL(fileURLWithPath: String(cString: buffer), isDirectory: url.hasDirectoryPath)
    }

    static func recoveryDirectory(root: URL, original: URL) -> URL? {
        let root = canonical(root)
        let candidates = [canonical(original), root.appendingPathComponent("general", isDirectory: true), root]
        for candidate in candidates {
            guard candidate.path == root.path || candidate.path.hasPrefix(root.path + "/") else { continue }
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: candidate.path, isDirectory: &isDirectory), isDirectory.boolValue {
                return candidate
            }
        }
        return nil
    }
}
