import Foundation
@testable import QTypeCore

private var failures = 0

private func check(_ condition: @autoclosure () throws -> Bool, _ name: String) {
    do {
        if try condition() { print("PASS \(name)") }
        else { failures += 1; print("FAIL \(name)") }
    } catch {
        failures += 1
        print("FAIL \(name): \(error)")
    }
}

private func withNote(_ body: (URL, URL) throws -> Void) {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    do {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let note = directory.appendingPathComponent("Note 1.md")
        try "first".write(to: note, atomically: true, encoding: .utf8)
        try body(directory, note)
    } catch {
        failures += 1
        print("FAIL fixture: \(error)")
    }
    try? FileManager.default.removeItem(at: directory)
}

withNote { _, note in
    let store = try NoteStorage(url: note)
    try "outside".write(to: note, atomically: true, encoding: .utf8)
    check((try? store.save("inside")) == nil, "external edit blocks save")
    check(try String(contentsOf: note) == "outside", "external edit stays on disk")
    let copy = try store.saveSeparateCopy("inside")
    check(try String(contentsOf: copy) == "inside", "separate copy keeps QType edits")
    check(try String(contentsOf: note) == "outside", "separate copy keeps outside edits")
}

withNote { _, note in
    let store = try NoteStorage(url: note)
    try FileManager.default.removeItem(at: note)
    check((try? store.save("unsaved")) == nil, "deleted note blocks save")
    check(!FileManager.default.fileExists(atPath: note.path), "deleted note stays absent")
}

withNote { directory, note in
    let store = try NoteStorage(url: note)
    let moved = directory.appendingPathComponent("Moved.md")
    try FileManager.default.moveItem(at: note, to: moved)
    check((try? store.save("inside")) == nil, "moved note blocks save")
    check(!FileManager.default.fileExists(atPath: note.path), "old path stays absent")
    try store.locate(moved)
    try store.save("inside")
    check(try String(contentsOf: moved) == "inside", "located note receives edits")
}

withNote { directory, note in
    let root = directory.appendingPathComponent("QType", isDirectory: true)
    let general = root.appendingPathComponent("general", isDirectory: true)
    let originalFolder = root.appendingPathComponent("projects", isDirectory: true)
    try FileManager.default.createDirectory(at: general, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: originalFolder, withIntermediateDirectories: true)
    let original = originalFolder.appendingPathComponent("Note 1.md")
    try FileManager.default.moveItem(at: note, to: original)
    let store = try NoteStorage(url: original)
    let movedFolder = directory.appendingPathComponent("moved-projects", isDirectory: true)
    try FileManager.default.moveItem(at: originalFolder, to: movedFolder)
    check((try? store.save("unsaved")) == nil, "moved folder blocks save")
    check(!FileManager.default.fileExists(atPath: original.path), "moved folder leaves old path absent")
    check(NotePath.recoveryDirectory(root: root, original: originalFolder) == NotePath.canonical(general),
          "recovery falls back to general")
    let copy = try store.saveSeparateCopy("unsaved", in: general)
    check(try String(contentsOf: copy) == "unsaved", "copy keeps edits after folder move")
    check(try String(contentsOf: movedFolder.appendingPathComponent("Note 1.md")) == "first",
          "moved folder keeps outside version")
    try FileManager.default.removeItem(at: general)
    check(NotePath.recoveryDirectory(root: root, original: originalFolder) == NotePath.canonical(root),
          "recovery falls back to root")
}

withNote { directory, note in
    let store = try NoteStorage(url: note)
    let unrelated = directory.appendingPathComponent("Unrelated.md")
    try "first".write(to: unrelated, atomically: true, encoding: .utf8)
    check((try? store.locate(unrelated)) == nil, "locate rejects another file with matching text")
    let moved = directory.appendingPathComponent("Moved.md")
    try FileManager.default.moveItem(at: note, to: moved)
    try "outside".write(to: moved, atomically: true, encoding: .utf8)
    check((try? store.moved(to: moved)) == nil, "move detects a later outside edit")
    check(store.url == moved, "failed move check keeps the new path")
    check((try? store.save("inside")) == nil, "failed move check blocks an overwrite")
    check(!FileManager.default.fileExists(atPath: note.path), "failed move check leaves old path absent")
    check(try String(contentsOf: moved) == "outside", "failed move check keeps outside text")
}

withNote { _, note in
    let store = try NoteStorage(url: note)
    try "outside".write(to: note, atomically: true, encoding: .utf8)
    check((try? store.save("first")) == nil, "unchanged close detects outside edit")
    check(try String(contentsOf: note) == "outside", "unchanged close preserves outside edit")
    check(try store.reloadFromDisk() == "outside", "reload reads disk version")
}

withNote { _, note in
    try Data([0xFF, 0xFE]).write(to: note)
    check((try? NoteStorage(url: note)) == nil, "invalid UTF-8 stays unopened")
}

check(MarkdownListEditing.parse("- [ ] task")?.nextMarker == "- [ ]", "unchecked task continues")
check(MarkdownListEditing.parse("  - [x] done")?.nextMarker == "- [ ]", "checked task continues unchecked")
check(MarkdownListEditing.parse("  - [ ] ")?.markerToRemove == "  - [ ] ", "empty task ends list")
check(MarkdownListEditing.parse("    - [ ] child")?.indent == "    ", "nested task keeps indentation")
check(MarkdownListEditing.parse("9. item")?.nextMarker == "10.", "numbered list advances")

private func result(_ action: MarkdownListEditing.Action, _ source: String) -> String? {
    let selection = NSRange(location: (source as NSString).length, length: 0)
    guard let edit = MarkdownListEditing.edit(action, source: source, selection: selection) else { return nil }
    return (source as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
}

check(result(.newline, "- [ ] task") == "- [ ] task\n- [ ] ", "Return continues task")
check(result(.newline, "  - [x] done") == "  - [x] done\n  - [ ] ", "Return continues checked task")
check(result(.newline, "  - [ ] ") == "", "Return ends empty task")
check(result(.indent, "- [ ] task") == "  - [ ] task", "Tab indents task")
check(result(.outdent, "  - [ ] task") == "- [ ] task", "Shift-Tab outdents task")
check(result(.toggleTask, "- [ ] task") == "- [x] task", "task toggles on")
check(result(.toggleTask, "- [x] task") == "- [ ] task", "task toggles off")

private func tableResult(_ source: String, caret: Int) -> (String, Int)? {
    guard let edit = MarkdownTableEditing.tab(source: source,
                                             selection: NSRange(location: caret, length: 0)) else { return nil }
    return ((source as NSString).replacingCharacters(in: edit.range, with: edit.replacement),
            edit.selection?.location ?? -1)
}

let sampleTable = "| A | B |\n| --- | --- |\n| a | b |"
check(tableResult(sampleTable, caret: (sampleTable as NSString).length)?.0 ==
      "| A | B |\n| --- | --- |\n| a | b |\n|  |  |", "Tab adds a table row")
check(tableResult("| A | B |", caret: 2)?.1 == 6, "Tab moves to next table cell")
check(MarkdownTableEditing.tab(source: "| Header 1 | Header 2 |",
                               selection: NSRange(location: 2, length: 8))?.selection?.location == 13,
      "Tab moves after selected table header")

withNote { directory, note in
    let otherFolder = directory.appendingPathComponent("other", isDirectory: true)
    try FileManager.default.createDirectory(at: otherFolder, withIntermediateDirectories: true)
    try FileManager.default.moveItem(at: note, to: otherFolder.appendingPathComponent("Note1.md"))
    try "nine".write(to: directory.appendingPathComponent("Note 9.md"), atomically: true, encoding: .utf8)
    let next = try NoteFileOperations.createNextNote(root: directory, destination: otherFolder)
    check(next.lastPathComponent == "Note 10.md", "numbering spans folders")
    let existing = directory.appendingPathComponent("Existing.md")
    try "keep".write(to: existing, atomically: true, encoding: .utf8)
    check((try? NoteFileOperations.moveWithoutReplacing(from: next, to: existing)) == nil,
          "move rejects existing note")
    check(try String(contentsOf: existing) == "keep", "move preserves destination")
    check(FileManager.default.fileExists(atPath: next.path), "move preserves source")
}

withNote { directory, note in
    try "searchable phrase".write(to: note, atomically: true, encoding: .utf8)
    check(NoteIndex.search(root: directory, query: "searchable").first?.url == NotePath.canonical(note),
          "search finds note text")
    check(NoteIndex.search(root: directory, query: "Note 1").first?.url == NotePath.canonical(note),
          "search finds note name")
    check(NoteIndex.search(root: directory, query: "missing").isEmpty,
          "search excludes unrelated notes")
    let folder = directory.appendingPathComponent("project", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let projectNote = folder.appendingPathComponent("Project.md")
    try "searchable phrase".write(to: projectNote, atomically: true, encoding: .utf8)
    check(NoteIndex.search(root: directory, query: "searchable", folder: "project").map(\.url) == [NotePath.canonical(projectNote)],
          "folder filter stays inside project")
}

if ProcessInfo.processInfo.environment["QTYPE_BENCHMARK"] == "1" {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("qtype-search-\(UUID().uuidString)", isDirectory: true)
    do {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var previous = 0
        for count in [100, 1_000, 10_000] {
            for number in previous..<count {
                let content = number % 100 == 0 ? "needle in note \(number)" : "ordinary local note \(number)"
                try content.write(to: root.appendingPathComponent("Note \(number).md"), atomically: false, encoding: .utf8)
            }
            previous = count
            let start = ProcessInfo.processInfo.systemUptime
            let found = NoteIndex.search(root: root, query: "needle")
            let elapsed = (ProcessInfo.processInfo.systemUptime - start) * 1_000
            print(String(format: "BENCHMARK %d notes: %.1f ms, %d results", count, elapsed, found.count))
            check(found.count == count / 100, "search finds all matches in \(count) notes")
        }
    } catch {
        failures += 1
        print("FAIL benchmark: \(error)")
    }
    try? FileManager.default.removeItem(at: root)
}

if failures > 0 { exit(1) }
