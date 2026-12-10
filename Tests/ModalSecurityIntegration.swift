import AppKit

// All paths and document values are synthetic; no dialogs or general pasteboard.
func runModalSecurityIntegrationChecks() throws -> Int {
    let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["APPLYPOCKET_TEST_ROOT"] ?? NSHomeDirectory()+"/.hermes/cache/scratch").appendingPathComponent("modal-security-\(UUID())")
    let fm = FileManager.default
    defer { try? fm.removeItem(at: root) }
    let store = PocketStore(fileURL: root.appendingPathComponent("library/entries.json"))
    var original = PocketDocument.blank
    original.commonValues[0].value = "SYNTHETIC_MODAL_SECRET"
    let (envelope, session) = try PocketVault.create(original, passphrase: "synthetic-modal-passphrase")
    try PocketVault.write(envelope, to: store.vaultURL)
    store.suppressPersistence = true
    store.document = original; store.vaultEnvelope = envelope; store.vaultSession = session
    store.vaultEnabled = true; store.vaultLocked = false; store.editLocked = false
    store.suppressPersistence = false
    var count = 0
    func check(_ condition: @autoclosure () throws -> Bool, _ name: String) throws {
        guard try condition() else { throw NSError(domain: "ModalSecurityRegression", code: 1, userInfo: [NSLocalizedDescriptionKey: name]) }
        count += 1; print("PASS: \(name)")
    }
    let backup = root.appendingPathComponent("exports/backup.pocket")
    let exported = try store.performEncryptedExport {
        store.lockVault() // A sleep/collapse notification while NSSavePanel is open.
        return backup
    }
    try check(!exported && !fm.fileExists(atPath: backup.path), "lock during save panel never writes an empty encrypted backup")
    try check(store.vaultLocked && store.vaultSession == nil && store.document.cards.isEmpty && store.document.commonValues.isEmpty, "modal export cannot revive a locked document")
    func resumeFixture() {
        store.suppressPersistence = true
        store.document = original; store.vaultEnvelope = envelope; store.vaultSession = session
        store.vaultLocked = false; store.editLocked = false; store.loadBlocked = false
        store.suppressPersistence = false
    }
    resumeFixture()
    let activeBytes = try Data(contentsOf: store.vaultURL)
    var rejectedActive = false
    do { rejectedActive = !(try store.performEncryptedExport { store.vaultURL }) }
    catch { rejectedActive = true }
    try check(rejectedActive && (try? Data(contentsOf: store.vaultURL)) == activeBytes, "export rejects active vault without overwriting ciphertext")
    var incoming = original
    incoming.commonValues[0].value = "SYNTHETIC_REPLACEMENT"
    let json = root.appendingPathComponent("imports/incoming.json")
    try PocketFile.save(incoming, to: json)
    var lockedBytes = Data()
    let imported = try store.performVaultImport(chooseSource: { json }, passphrase: { nil }, confirm: { _ in
        store.lockVault()
        lockedBytes = (try? Data(contentsOf: store.vaultURL)) ?? Data()
        return true
    })
    try check(!imported && store.vaultLocked && store.document.commonValues.isEmpty && store.vaultSession == nil,
              "lock during import confirmation cannot repopulate the locked document")
    try check((try? Data(contentsOf: store.vaultURL)) == lockedBytes, "aborted import preserves encrypted file byte for byte")
    let encryptedSource = root.appendingPathComponent("imports/incoming.pocket")
    try PocketVault.write(PocketVault.seal(incoming, using: session), to: encryptedSource)
    var askedAfterLock = false
    let restoredAfterLock = try store.performEncryptedRestore(chooseSource: {
        store.lockVault() // A repeated system lock is meaningful even when already locked.
        return encryptedSource
    }, passphrase: { askedAfterLock = true; return nil }, confirm: { _ in false })
    try check(!restoredAfterLock && !askedAfterLock, "repeated system lock during restore file panel aborts before passphrase prompt")
    // Cover each nested-runloop boundary, not just the final confirmation.
    for phase in 0...2 {
        resumeFixture()
        var prompted = false
        var confirmed = false
        var bytesAfterLock = Data()
        func interleaveLock() {
            store.lockVault()
            bytesAfterLock = (try? Data(contentsOf: store.vaultURL)) ?? Data()
        }
        let didImport = try store.performVaultImport(chooseSource: {
            if phase == 0 { interleaveLock() }
            return encryptedSource
        }, passphrase: {
            prompted = true
            if phase == 1 { interleaveLock() }
            return "synthetic-modal-passphrase"
        }, confirm: { _ in
            confirmed = true
            if phase == 2 { interleaveLock() }
            return true
        })
        try check(!didImport && store.vaultLocked && store.vaultSession == nil && store.document.commonValues.isEmpty,
                  "import phase \(phase) lock revokes mutation permission")
        try check((try? Data(contentsOf: store.vaultURL)) == bytesAfterLock, "import phase \(phase) preserves locked ciphertext")
        try check(phase != 0 || !prompted, "import file-panel cancellation stops later passphrase modal")
        try check(phase == 2 || !confirmed, "import phase \(phase) stops later confirmation modal")
    }
    for phase in 0...2 {
        var prompted = false
        var confirmed = false
        let before = try Data(contentsOf: store.vaultURL)
        let didRestore = try store.performEncryptedRestore(chooseSource: {
            if phase == 0 { store.lockVault() }
            return encryptedSource
        }, passphrase: {
            prompted = true
            if phase == 1 { store.lockVault() }
            return "synthetic-modal-passphrase"
        }, confirm: { _ in
            confirmed = true
            if phase == 2 { store.lockVault() }
            return true
        })
        try check(!didRestore && store.vaultLocked && store.vaultSession == nil && store.document.commonValues.isEmpty,
                  "restore phase \(phase) cannot unlock after intervening system lock")
        try check((try? Data(contentsOf: store.vaultURL)) == before, "restore phase \(phase) preserves encrypted vault")
        try check(phase != 0 || !prompted, "restore source phase stops later passphrase modal")
        try check(phase == 2 || !confirmed, "restore phase \(phase) stops later confirmation modal")
    }
    // A retained authorization is unusable after decryption if a lock arrived.
    let restorePermission = store.authorizeVaultModal(.restore)!
    let incomingEnvelope = try PocketVault.load(from: encryptedSource)
    let decrypted = try PocketVault.unlock(incomingEnvelope, passphrase: "synthetic-modal-passphrase")
    store.lockVault()
    let beforeStaleRestore = try Data(contentsOf: store.vaultURL)
    let staleRestore = try store.commitEncryptedRestore(decrypted.0, envelope: incomingEnvelope, session: decrypted.1,
                                                        source: encryptedSource, authorization: restorePermission)
    try check(!staleRestore && store.vaultLocked && store.document.commonValues.isEmpty,
              "restore commit rejects authorization revoked between decrypt and commit")
    try check((try? Data(contentsOf: store.vaultURL)) == beforeStaleRestore, "stale restore commit never writes its payload")

    resumeFixture()
    let oldPermission = store.authorizeVaultModal(.export)!
    store.lockVault(); resumeFixture() // Same actual key and salt, new authorization lifetime.
    let staleExport = try store.commitEncryptedExport(to: backup, authorization: oldPermission)
    try check(!staleExport && !fm.fileExists(atPath: backup.path), "lock then re-unlock with the same session rejects stale export permission")
    let editPermission = store.authorizeVaultModal(.export)!
    store.editLocked.toggle(); store.editLocked.toggle()
    try check(!store.isVaultModalAuthorized(editPermission), "edit-lock ABA transition invalidates modal permission")
    let changedKeyPermission = store.authorizeVaultModal(.export)!
    store.vaultSession = VaultSession(key: .init(data: Data(repeating: 7, count: 32)), salt: session.salt, rounds: session.rounds)
    try check(!store.isVaultModalAuthorized(changedKeyPermission), "session identity includes actual key rather than salt alone")
    resumeFixture()
    let busyPermission = store.authorizeVaultModal(.export)!
    let beforeBusyLock = store.securityGeneration
    store.authBusy = true; store.lockVault()
    try check(store.securityGeneration > beforeBusyLock && store.lockAfterAuth && !store.isVaultModalAuthorized(busyPermission),
              "lock during in-flight authentication increments generation and revokes modal permission")
    store.authBusy = false; store.lockAfterAuth = false

    let protected = [store.vaultURL, store.fileURL,
                     root.appendingPathComponent("library/before-import-fixture.pocket"),
                     root.appendingPathComponent("library/before-import-fixture.json"),
                     root.appendingPathComponent("library/other.pocket"),
                     root.appendingPathComponent("library/subdirectory/new.pocket"),
                     root.appendingPathComponent("exports/../library/normalized.pocket")]
    for target in protected {
        let before = try Data(contentsOf: store.vaultURL)
        var rejected = false
        do { rejected = !(try store.performEncryptedExport { target }) } catch { rejected = true }
        try check(rejected && (try? Data(contentsOf: store.vaultURL)) == before,
                  "export protects library target \(target.lastPathComponent)")
    }
    try fm.createDirectory(at: root.appendingPathComponent("exports"), withIntermediateDirectories: true)
    let directoryAlias = root.appendingPathComponent("library-alias")
    try fm.createSymbolicLink(at: directoryAlias, withDestinationURL: store.vaultURL.deletingLastPathComponent())
    let fileAlias = root.appendingPathComponent("exports/file-alias.pocket")
    try fm.createSymbolicLink(at: fileAlias, withDestinationURL: store.vaultURL)
    let externalAlias = root.appendingPathComponent("exports-alias")
    try fm.createSymbolicLink(at: externalAlias, withDestinationURL: root.appendingPathComponent("exports"))
    let hardAlias = root.appendingPathComponent("exports/hard-alias.pocket")
    try fm.linkItem(at: store.vaultURL, to: hardAlias)
    for target in [directoryAlias.appendingPathComponent("backup.pocket"), fileAlias,
                   externalAlias.appendingPathComponent("backup.pocket"), hardAlias] {
        let before = try Data(contentsOf: store.vaultURL)
        var rejected = false
        do { rejected = !(try store.performEncryptedExport { target }) } catch { rejected = true }
        try check(rejected && (try? Data(contentsOf: store.vaultURL)) == before, "export rejects file/directory alias \(target.path)")
    }
    let beforeSameSource = try Data(contentsOf: store.vaultURL)
    let beforeRecovery = try fm.contentsOfDirectory(atPath: store.vaultURL.deletingLastPathComponent().path).sorted()
    var sameSourcePrompted = false
    var rejectedSameSource = false
    do {
        rejectedSameSource = !(try store.performVaultImport(chooseSource: { store.vaultURL }, passphrase: {
            sameSourcePrompted = true; return "synthetic-modal-passphrase"
        }, confirm: { _ in true }))
    } catch { rejectedSameSource = true }
    try check(rejectedSameSource && !sameSourcePrompted && (try? Data(contentsOf: store.vaultURL)) == beforeSameSource,
              "importing active vault rejects same source before prompting or overwriting")
    try check((try fm.contentsOfDirectory(atPath: store.vaultURL.deletingLastPathComponent().path).sorted()) == beforeRecovery,
              "same-source import creates no recovery files")

    let staleImportPermission = store.authorizeVaultModal(.importLibrary)!
    store.lockVault(); resumeFixture()
    let beforeStaleImport = try Data(contentsOf: store.vaultURL)
    let staleImport = try store.commitVaultImport(incoming, source: json, authorization: staleImportPermission)
    try check(!staleImport && store.document == original && (try? Data(contentsOf: store.vaultURL)) == beforeStaleImport,
              "lock and same-session re-unlock cannot authorize a stale import commit")
    let beforeEditingChange = try Data(contentsOf: store.vaultURL)
    let editChangedImport = try store.performVaultImport(chooseSource: { json }, passphrase: { nil }, confirm: { _ in
        store.editLocked = true; store.editLocked = false
        return true
    })
    try check(!editChangedImport && store.document == original && (try? Data(contentsOf: store.vaultURL)) == beforeEditingChange,
              "edit-lock changes during confirmation abort actual import even after editing is re-enabled")
    let busyExport = try store.performEncryptedExport {
        store.authBusy = true
        return backup
    }
    try check(!busyExport && !fm.fileExists(atPath: backup.path), "authBusy after save-panel return prevents encrypted file creation")
    store.authBusy = false

    // Valid exports remain available when editing is locked.
    store.editLocked = true
    let validExport = try store.performEncryptedExport { backup }
    let exportedEnvelope = try PocketVault.load(from: backup)
    try check(validExport && (try PocketVault.open(exportedEnvelope, using: session)) == original,
              "ordinary encrypted backup round-trips the complete document while edit-locked")
    let permissions = try fm.attributesOfItem(atPath: backup.path)[.posixPermissions] as? NSNumber
    try check(permissions?.intValue == 0o600, "encrypted export is owner-only 0600")
    let rawBackup = try Data(contentsOf: backup)
    try check(!String(decoding: rawBackup, as: UTF8.self).contains("SYNTHETIC_MODAL_SECRET"), "export never writes plaintext fixture content")
    store.editLocked = false
    let importedNormally = try store.performVaultImport(chooseSource: { json }, passphrase: { nil }, confirm: { _ in true })
    let persistedIncoming = try PocketVault.open(PocketVault.load(from: store.vaultURL), using: session)
    try check(importedNormally && store.document == incoming && persistedIncoming == incoming, "ordinary JSON import still commits using current vault encryption")
    return count
}
