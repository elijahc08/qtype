import Darwin
import Foundation

enum NoteStorageError: LocalizedError {
    case missing
    case changed
    case notRegularFile
    case invalidEncoding

    var errorDescription: String? {
        switch self {
        case .missing: return "The note moved or disappeared. Locate it, or save a separate copy."
        case .changed: return "The file changed outside QType. Save a separate copy to keep your edits."
        case .notRegularFile: return "The note path no longer points to a regular file."
        case .invalidEncoding: return "This file is not valid UTF-8 Markdown. QType left it unchanged."
        }
    }
}

/// Holds the exact bytes and file identity last read or written by QType.
/// Coordination protects access with other file coordinators. The comparison
/// also catches changes made by editors that do not coordinate access.
final class NoteStorage {
    private struct Identity: Equatable {
        let device: UInt64
        let inode: UInt64
        let size: Int64
        let modifiedSeconds: Int64
        let modifiedNanoseconds: Int64
    }

    private struct Snapshot {
        let data: Data
        let identity: Identity
    }

    private(set) var url: URL
    private var baseline: Snapshot

    init(url: URL) throws {
        self.url = url
        let snapshot = try Self.read(at: url)
        guard String(data: snapshot.data, encoding: .utf8) != nil else { throw NoteStorageError.invalidEncoding }
        baseline = snapshot
    }

    var text: String { String(data: baseline.data, encoding: .utf8)! }
    func hasLocalChanges(_ text: String) -> Bool { Data(text.utf8) != baseline.data }

    func save(_ text: String) throws {
        let data = Data(text.utf8)
        if data == baseline.data {
            try verifyCurrentFile()
            return
        }
        guard FileManager.default.fileExists(atPath: url.path) else { throw NoteStorageError.missing }
        var operationError: Error?
        var next: Snapshot?
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { accessURL in
            do {
                let current = try Self.readUncoordinated(at: accessURL)
                guard current.identity == baseline.identity, current.data == baseline.data else {
                    throw NoteStorageError.changed
                }
                try data.write(to: accessURL, options: .atomic)
                next = try Self.readUncoordinated(at: accessURL)
            } catch {
                operationError = error
            }
        }
        if let operationError { throw operationError }
        if let coordinationError { throw coordinationError }
        guard let next else { throw CocoaError(.fileWriteUnknown) }
        baseline = next
    }

    func verifyCurrentFile() throws {
        let current = try Self.read(at: url)
        guard current.identity == baseline.identity, current.data == baseline.data else {
            throw NoteStorageError.changed
        }
    }

    func locate(_ selectedURL: URL) throws {
        let current = try Self.read(at: selectedURL)
        guard String(data: current.data, encoding: .utf8) != nil else { throw NoteStorageError.invalidEncoding }
        guard current.identity == baseline.identity, current.data == baseline.data else {
            throw NoteStorageError.changed
        }
        url = selectedURL
        baseline = current
    }

    func reloadFromDisk() throws -> String {
        let current = try Self.read(at: url)
        guard let text = String(data: current.data, encoding: .utf8) else { throw NoteStorageError.invalidEncoding }
        baseline = current
        return text
    }

    @discardableResult
    func saveSeparateCopy(_ text: String, in destinationDirectory: URL? = nil) throws -> URL {
        let directory = destinationDirectory ?? url.deletingLastPathComponent()
        let stem = url.deletingPathExtension().lastPathComponent
        for number in 1...10_000 {
            let suffix = number == 1 ? " (QType copy)" : " (QType copy \(number))"
            let candidate = directory.appendingPathComponent(stem + suffix).appendingPathExtension("md")
            let descriptor = Darwin.open(candidate.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
            if descriptor < 0 {
                if errno == EEXIST { continue }
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
            }
            do {
                let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
                try handle.write(contentsOf: Data(text.utf8))
                try handle.synchronize()
                try handle.close()
                let snapshot = try Self.read(at: candidate)
                url = candidate
                baseline = snapshot
                return candidate
            } catch {
                try? FileManager.default.removeItem(at: candidate)
                throw error
            }
        }
        throw CocoaError(.fileWriteFileExists)
    }

    func moved(to newURL: URL) throws {
        url = newURL
        let current = try Self.read(at: newURL)
        guard current.data == baseline.data else { throw NoteStorageError.changed }
        baseline = current
    }

    private static func read(at url: URL) throws -> Snapshot {
        guard FileManager.default.fileExists(atPath: url.path) else { throw NoteStorageError.missing }
        var result: Snapshot?
        var operationError: Error?
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { accessURL in
            do { result = try readUncoordinated(at: accessURL) }
            catch { operationError = error }
        }
        if let operationError { throw operationError }
        if let coordinationError { throw coordinationError }
        guard let result else { throw CocoaError(.fileReadUnknown) }
        return result
    }

    private static func readUncoordinated(at url: URL) throws -> Snapshot {
        let before = try identity(at: url)
        let data = try Data(contentsOf: url)
        let after = try identity(at: url)
        guard before == after else { throw NoteStorageError.changed }
        return Snapshot(data: data, identity: after)
    }

    private static func identity(at url: URL) throws -> Identity {
        var information = stat()
        guard lstat(url.path, &information) == 0 else {
            if errno == ENOENT { throw NoteStorageError.missing }
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        guard information.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG) else {
            throw NoteStorageError.notRegularFile
        }
        return Identity(device: UInt64(information.st_dev), inode: UInt64(information.st_ino),
                        size: information.st_size,
                        modifiedSeconds: Int64(information.st_mtimespec.tv_sec),
                        modifiedNanoseconds: Int64(information.st_mtimespec.tv_nsec))
    }
}
