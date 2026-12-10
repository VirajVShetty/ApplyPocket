import AppKit

func runFeatureIntegrationChecks() throws -> Int {
    let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["APPLYPOCKET_TEST_ROOT"] ?? NSHomeDirectory()+"/Library/Caches/Apply Pocket Tests").appendingPathComponent("apply-pocket-features-\(UUID())")
    defer { try? FileManager.default.removeItem(at: root) }
    let store = PocketStore(fileURL: root.appendingPathComponent("entries.json"))
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    var count = 0
    func check(_ condition: @autoclosure () -> Bool, _ name: String) {
        if !condition() { print("FAIL: \(name)"); exit(1) }; count += 1; print("PASS: \(name)")
    }
    check(store.editLocked, "edit lock defaults to read-only")
    store.addCard()
    check(store.document.cards.isEmpty, "edit lock blocks adding answers")
    let valueID = store.document.commonValues[0].id
    store.updateValue(id: valueID, label: false, text: "blocked")
    check(store.document.commonValues[0].value.isEmpty, "edit lock blocks accidental value mutation")
    store.editLocked = false
    board.setString("https://example.test/profile?q=a%20b#details", forType: .string)
    store.pasteValue(id: valueID, pasteboard: board)
    check(store.document.commonValues[0].value == "https://example.test/profile?q=a%20b#details", "explicit value paste preserves full URL")
    store.addCard(); let first = store.document.cards[0].id
    board.clearContents(); board.setString("First paragraph\n\nSecond paragraph\nFinal line", forType: .string)
    store.pasteCard(id: first, field: 1, pasteboard: board)
    check(store.document.cards[0].answer == "First paragraph\n\nSecond paragraph\nFinal line", "explicit answer paste preserves all paragraph breaks")
    store.addCard(); let second = store.document.cards[0].id
    store.moveCard(id: second, offset: 1)
    check(store.document.cards.last?.id == second, "visible reorder action moves prompt")
    store.editLocked = true
    let before = store.document
    store.moveCard(id: second, offset: -1)
    store.pasteCard(id: first, field: 1, pasteboard: board)
    store.updateCard(id: first, field: 0, text: "blocked")
    check(store.document == before, "locked library blocks reorder and paste and question editing")
    store.copy("copy still works", pasteboard: board)
    check(board.string(forType: .string) == "copy still works", "edit lock does not block copying")

    // Typing bursts are coalesced: no per-keystroke disk rewrite on the main thread.
    store.editLocked = false
    func spin(_ seconds: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }
    func onDisk() -> String? { (try? PocketFile.load(from: store.fileURL))?.commonValues.first(where: { $0.id == valueID })?.value }
    spin(1.0)
    let savesBefore = store.saveCount
    for length in 1...20 { store.updateValue(id: valueID, label: false, text: String(repeating: "x", count: length)) }
    check(store.saveCount == savesBefore, "a burst of keystrokes does not rewrite the library per keystroke")
    check(store.document.commonValues.first(where: { $0.id == valueID })?.value == String(repeating: "x", count: 20), "in-memory text reflects every keystroke immediately")
    store.flushPendingSave()
    check(store.saveCount == savesBefore + 1 && onDisk() == String(repeating: "x", count: 20), "explicit flush writes the final text once")
    store.updateValue(id: valueID, label: false, text: "idle save")
    spin(1.2)
    check(onDisk() == "idle save" && store.saveCount == savesBefore + 2, "pending edits save automatically after a short pause")
    store.updateValue(id: valueID, label: false, text: "busy deferred")
    store.authBusy = true
    spin(1.2)
    check(onDisk() == "idle save", "pending typing save waits while security work is in progress")
    store.authBusy = false
    spin(1.2)
    check(onDisk() == "busy deferred", "deferred typing save completes after security work ends")
    store.addCard()
    check(store.saveCount == savesBefore + 4, "structural edits still save immediately")
    store.editLocked = true
    return count
}
