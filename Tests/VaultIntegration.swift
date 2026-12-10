import AppKit

func runVaultIntegrationChecks() throws -> Int {
    let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["APPLYPOCKET_TEST_ROOT"] ?? NSHomeDirectory()+"/Library/Caches/Apply Pocket Tests").appendingPathComponent("apply-pocket-vault-integration-\(UUID())")
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("entries.json")
    let store = PocketStore(fileURL: file)
    var count = 0
    func check(_ condition: @autoclosure () -> Bool, _ name: String) {
        if !condition() { print("FAIL: \(name)"); exit(1) }; count += 1; print("PASS: \(name)")
    }
    func settle(_ current: PocketStore) {
        let deadline = Date().addingTimeInterval(30)
        while current.authBusy && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
        check(!current.authBusy, "cryptographic work completes without blocking main runloop")
    }
    store.editLocked = false
    store.addCard()
    let id = store.document.cards[0].id
    store.updateCard(id: id, field: 0, text: "PRIVATE_FIXTURE_QUESTION")
    store.updateCard(id: id, field: 1, text: "Private answer\n\nSecond private paragraph")
    let original = store.document
    let recovery = root.appendingPathComponent("before-import-fixture.json")
    try PocketFile.save(original, to: recovery)
    store.enableEncryption(passphrase: "synthetic-fixture-long-passphrase")
    settle(store)
    check(store.vaultEnabled && !store.vaultLocked, "explicit setup enables an unlocked encrypted vault")
    check(!FileManager.default.fileExists(atPath: file.path) && !FileManager.default.fileExists(atPath: recovery.path), "verified migration removes legacy plaintext and local plaintext recovery")
    let raw = try Data(contentsOf: store.vaultURL)
    check(!String(decoding: raw, as: UTF8.self).contains("PRIVATE_FIXTURE_QUESTION"), "persisted vault does not expose fixture text")
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    store.copy("private clipboard fixture", pasteboard: board)
    store.lockVault()
    check(store.vaultLocked && store.vaultSession == nil && store.document.cards.isEmpty, "vault lock hides document and releases working key reference")
    check(board.string(forType: .string) == nil, "vault lock clears its still-owned private clipboard")
    store.copy("blocked copy", pasteboard: board)
    check(board.string(forType: .string) == nil, "locked vault blocks copy requests")
    let reopened = PocketStore(fileURL: file)
    check(reopened.vaultEnabled && reopened.vaultLocked && reopened.document.cards.isEmpty, "reopened encrypted library stays locked with no readable cards")
    reopened.unlockWithPassphrase("wrong-passphrase-fixture")
    settle(reopened)
    check(reopened.vaultLocked && reopened.document.cards.isEmpty, "wrong passphrase does not expose document")
    reopened.unlockWithPassphrase("synthetic-fixture-long-passphrase")
    settle(reopened)
    check(reopened.document == original && !reopened.vaultLocked && reopened.editLocked, "correct passphrase restores exact library with edit lock on")
    reopened.editLocked = false
    reopened.updateCard(id: id, field: 1, text: "Updated secret\n\nParagraph")
    check(!FileManager.default.fileExists(atPath: file.path), "encrypted autosave never recreates entries.json")
    reopened.copy("owned", pasteboard: board)
    board.clearContents(); board.setString("newer clipboard content", forType: .string)
    reopened.lockVault()
    check(board.string(forType: .string) == "newer clipboard content", "vault lock does not erase newer clipboard contents")
    let salt = try PocketVault.load(from: reopened.vaultURL).salt
    try PocketFile.save(.blank, to: file)
    let withLegacy = PocketStore(fileURL: file)
    check(withLegacy.vaultLocked && withLegacy.document.commonValues.isEmpty, "legacy JSON cannot bypass an existing vault")
    withLegacy.retryAfter = Date().addingTimeInterval(60)
    withLegacy.unlockWithPassphrase("synthetic-fixture-long-passphrase")
    check(withLegacy.vaultLocked && !withLegacy.authBusy, "cooldown blocks new interactive unlock attempts")
    check((try? PocketVault.load(from: withLegacy.vaultURL).salt) == salt, "unlock failures preserve encrypted file")
    let deferred = PocketStore(fileURL: file)
    deferred.unlockWithPassphrase("synthetic-fixture-long-passphrase")
    deferred.lockVault()
    settle(deferred)
    check(deferred.vaultLocked && deferred.vaultSession == nil && deferred.document.cards.isEmpty, "collapse during asynchronous unlock stays locked after authentication finishes")
    let enabling = PocketStore(fileURL: root.appendingPathComponent("deferred-enable/entries.json"))
    enabling.enableEncryption(passphrase: "synthetic-fixture-long-passphrase")
    enabling.lockVault()
    settle(enabling)
    check(enabling.vaultEnabled && enabling.vaultLocked && enabling.vaultSession == nil, "collapse during encryption setup locks the new vault after completion")
    return count
}
