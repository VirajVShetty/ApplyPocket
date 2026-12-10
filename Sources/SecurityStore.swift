import AppKit
import UniformTypeIdentifiers
import CryptoKit

// A modal pumps the main runloop: retaining a key is not retaining permission.
struct VaultModalAuthorization {
    enum Operation { case export, importLibrary, restore }
    let operation: Operation
    let generation: UInt64
    let editLocked: Bool
    let sessionIdentity: Data?
}

extension PocketStore {
    private func modalSessionIdentity() -> Data? {
        guard let session = vaultSession else { return nil }
        // Salt alone does not identify the actual working key.
        return session.key.withUnsafeBytes { bytes in
            var hash = SHA256()
            hash.update(data: session.salt)
            hash.update(data: Data(String(session.rounds).utf8))
            hash.update(data: bytes)
            return Data(hash.finalize())
        }
    }
    func authorizeVaultModal(_ operation: VaultModalAuthorization.Operation) -> VaultModalAuthorization? {
        guard !authBusy, !lockAfterAuth, vaultEnabled else { return nil }
        switch operation {
        case .export: guard !vaultLocked, !loadBlocked, vaultSession != nil else { return nil }
        case .importLibrary: guard !editsBlocked, vaultSession != nil else { return nil }
        case .restore: guard vaultLocked, vaultSession == nil else { return nil }
        }
        return VaultModalAuthorization(operation: operation, generation: securityGeneration,
                                       editLocked: editLocked, sessionIdentity: modalSessionIdentity())
    }
    func isVaultModalAuthorized(_ authorization: VaultModalAuthorization) -> Bool {
        guard let current = authorizeVaultModal(authorization.operation) else { return false }
        return current.generation == authorization.generation && current.editLocked == authorization.editLocked
            && current.sessionIdentity == authorization.sessionIdentity
    }
    func saveVaultNow() throws {
        guard let session = vaultSession, !vaultLocked else { throw CocoaError(.fileReadNoPermission) }
        if FileManager.default.fileExists(atPath: vaultURL.path) {
            let previous = try PocketVault.load(from: vaultURL)
            // Do not overwrite an invalid, replaced, or differently keyed vault on autosave.
            _ = try PocketVault.open(previous, using: session)
        }
        let envelope = try PocketVault.seal(document, using: session)
        try PocketVault.write(envelope, to: vaultURL)
        vaultEnvelope = envelope
    }
    func cryptoWork<T>(_ work: @escaping () throws -> T, completion: @escaping (Result<T, Error>) -> Void) {
        guard !authBusy else { return }
        flushPendingSave()
        securityGeneration += 1
        authBusy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try work() }
            DispatchQueue.main.async {
                self.authBusy = false
                completion(result)
                if self.lockAfterAuth { self.lockAfterAuth = false; self.lockVault() }
            }
        }
    }
    func applyUnlocked(_ document: PocketDocument, envelope: VaultEnvelope, session: VaultSession) {
        securityGeneration += 1
        suppressPersistence = true
        self.vaultEnvelope = envelope; self.vaultSession = session
        self.vaultEnabled = true; self.vaultLocked = false; self.loadBlocked = false
        self.document = document
        suppressPersistence = false
        editLocked = true; reordering = false; query = ""; error = ""
        failedUnlockAttempts = 0; retryAfter = nil; lastActivity = Date()
        biometricEnabled = VaultKeychain.isConfigured(envelope)
    }
    func enableEncryption(passphrase: String) {
        guard !vaultEnabled, !loadBlocked, !authBusy else { return }
        let snapshot = document
        cryptoWork({ try PocketVault.create(snapshot, passphrase: passphrase) }) { result in
            switch result {
            case .success(let (envelope, session)):
                do {
                    guard !FileManager.default.fileExists(atPath: self.vaultURL.path) else { throw CocoaError(.fileWriteFileExists) }
                    try PocketVault.write(envelope, to: self.vaultURL)
                    let verified = try PocketVault.load(from: self.vaultURL)
                    guard try PocketVault.open(verified, using: session) == snapshot else { throw CocoaError(.fileReadCorruptFile) }
                    self.applyUnlocked(snapshot, envelope: verified, session: session)
                    self.authMode = ""
                    do { try self.removeLegacyPlaintext() }
                    catch { self.error = "Encryption is enabled, but an old plaintext file could not be removed. Review local storage. Old exports and system backups may also retain plaintext." }
                    self.notice("Library encrypted")
                } catch { self.error = "Could not finish encryption: \(error.localizedDescription). Your original data was not deleted." }
            case .failure(let error): self.error = error.localizedDescription
            }
        }
    }
    func removeLegacyPlaintext() throws {
        let fm = FileManager.default
        let directory = fileURL.deletingLastPathComponent()
        let candidates = try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        for candidate in candidates where candidate.lastPathComponent == fileURL.lastPathComponent || (candidate.lastPathComponent.hasPrefix("before-import-") && candidate.pathExtension == "json") {
            try fm.removeItem(at: candidate)
        }
    }
    func unlockWithPassphrase(_ passphrase: String) {
        guard vaultEnabled, vaultLocked, !authBusy else { return }
        if let retryAfter = retryAfter, Date() < retryAfter { error = "Too many unsuccessful attempts. Wait a minute before trying again."; return }
        let url = vaultURL
        cryptoWork({ () -> (PocketDocument, VaultEnvelope, VaultSession) in
            let envelope = try PocketVault.load(from: url)
            let (document, session) = try PocketVault.unlock(envelope, passphrase: passphrase)
            return (document, envelope, session)
        }) { result in
            switch result {
            case .success(let (document, envelope, session)):
                self.applyUnlocked(document, envelope: envelope, session: session); self.authMode = ""; self.notice("Vault unlocked")
            case .failure:
                self.failedUnlockAttempts += 1
                if self.failedUnlockAttempts >= 5 { self.retryAfter = Date().addingTimeInterval(60) }
                self.error = "Could not unlock. Check your passphrase; the file may also be damaged. No changes were made."
            }
        }
    }
    func unlockWithApple() {
        guard vaultEnabled, vaultLocked, !authBusy else { return }
        let url = vaultURL
        cryptoWork({ () -> (PocketDocument, VaultEnvelope, VaultSession) in
            let envelope = try PocketVault.load(from: url)
            let (document, session) = try VaultKeychain.unlock(envelope)
            return (document, envelope, session)
        }) { result in
            switch result {
            case .success(let (document, envelope, session)):
                self.applyUnlocked(document, envelope: envelope, session: session); self.authMode = ""; self.notice("Vault unlocked")
            case .failure(let error): self.error = "Apple verification did not unlock the vault. Use your vault passphrase instead. \(error.localizedDescription)"
            }
        }
    }
    func setAppleUnlock(_ enabled: Bool) {
        guard !vaultLocked, let session = vaultSession, let envelope = vaultEnvelope, !authBusy else { return }
        cryptoWork({
            if enabled { try VaultKeychain.save(session) } else { try VaultKeychain.remove(envelope) }
        }) { result in
            switch result {
            case .success: self.biometricEnabled = VaultKeychain.isConfigured(envelope); self.notice(enabled ? "Apple unlock configured" : "Apple unlock removed")
            case .failure(let error): self.error = "Could not change Apple unlock: \(error.localizedDescription). The vault passphrase still works."
            }
        }
    }
    func lockVault() {
        // Even an already-locked or deferred request revokes modal permission.
        securityGeneration += 1
        // A collapse/sleep request must survive an in-flight unlock or initial setup.
        if authBusy { lockAfterAuth = true; return }
        guard vaultEnabled, !vaultLocked else { return }
        do { try saveVaultNow() }
        catch { self.error = "Could not save your latest changes. The vault remains unlocked to avoid losing them. Export an encrypted backup before locking."; return }
        cancelPendingSave()
        clearOwnedClipboard()
        suppressPersistence = true
        vaultLocked = true; editLocked = true; reordering = false; settings = false; query = ""; toast = ""; authMode = ""
        document = PocketDocument(commonValues: [], cards: [])
        vaultSession = nil
        suppressPersistence = false
    }
    func trackClipboard(_ board: NSPasteboard) {
        ownedClipboard = board; ownedClipboardChange = board.changeCount
        let count = board.changeCount
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self] in
            if self?.ownedClipboardChange == count && board.changeCount == count { self?.clearOwnedClipboard() }
        }
    }
    func clearOwnedClipboard() {
        if let board = ownedClipboard, let count = ownedClipboardChange, board.changeCount == count { board.clearContents() }
        ownedClipboard = nil; ownedClipboardChange = nil
    }
    // Dialog injection keeps integration checks on the same file-writing path as UI.
    func performEncryptedExport(chooseDestination: () -> URL?) throws -> Bool {
        guard let authorization = authorizeVaultModal(.export) else { return false }
        guard let url = chooseDestination() else { return false }
        guard isVaultModalAuthorized(authorization) else { return false }
        return try commitEncryptedExport(to: url, authorization: authorization)
    }
    // Compare canonical locations, but never turn a symlink choice into a write
    // through that link. PocketVault also uses descriptor-relative NOFOLLOW IO.
    func normalizedModalFileURL(_ url: URL) throws -> URL {
        guard url.isFileURL, !url.lastPathComponent.isEmpty else { throw VaultError.unsafeFile }
        let fm = FileManager.default
        var cursor = url
        while cursor.path != "/" {
            if let attributes = try? fm.attributesOfItem(atPath: cursor.path),
               attributes[.type] as? FileAttributeType == .typeSymbolicLink { throw VaultError.unsafeFile }
            let parent = cursor.deletingLastPathComponent()
            guard parent.path != cursor.path else { throw VaultError.unsafeFile }
            cursor = parent
        }
        return url.standardizedFileURL
    }
    func sameModalFile(_ first: URL, _ second: URL) -> Bool {
        if first.standardizedFileURL.resolvingSymlinksInPath().path.lowercased()
            == second.standardizedFileURL.resolvingSymlinksInPath().path.lowercased() { return true }
        let fm = FileManager.default
        guard let a = try? fm.attributesOfItem(atPath: first.path),
              let b = try? fm.attributesOfItem(atPath: second.path),
              let aDevice = a[.systemNumber] as? NSNumber, let bDevice = b[.systemNumber] as? NSNumber,
              let aInode = a[.systemFileNumber] as? NSNumber, let bInode = b[.systemFileNumber] as? NSNumber else { return false }
        return aDevice == bDevice && aInode == bInode
    }
    func encryptedExportDestination(_ url: URL) throws -> URL {
        let target = try normalizedModalFileURL(url)
        let supportLibrary = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Apply Pocket", isDirectory: true)
        let parent = target.deletingLastPathComponent().resolvingSymlinksInPath().path.lowercased()
        for directory in [fileURL.deletingLastPathComponent(), supportLibrary] {
            let protected = directory.standardizedFileURL.resolvingSymlinksInPath().path.lowercased()
            guard parent != protected, !parent.hasPrefix(protected + "/") else { throw VaultError.unsafeFile }
        }
        guard !sameModalFile(target, vaultURL), !sameModalFile(target, fileURL) else { throw VaultError.unsafeFile }
        return target
    }
    func commitEncryptedExport(to url: URL, authorization: VaultModalAuthorization) throws -> Bool {
        guard authorization.operation == .export, isVaultModalAuthorized(authorization), let session = vaultSession else { return false }
        let target = try encryptedExportDestination(url)
        let envelope = try PocketVault.seal(document, using: session)
        guard isVaultModalAuthorized(authorization) else { return false }
        try PocketVault.write(envelope, to: target)
        return true
    }
    func exportEncryptedBackup() {
        do {
            if try performEncryptedExport(chooseDestination: {
                let panel = NSSavePanel(); panel.title = "Export encrypted backup"; panel.nameFieldStringValue = "Apply-Pocket-backup.pocket"
                return panel.runModal() == .OK ? panel.url : nil
            }) { notice("Encrypted backup exported") }
        } catch { self.error = "Export failed: \(error.localizedDescription)" }
    }
    func askImportPassphrase() -> String? {
        let alert = NSAlert(); alert.messageText = "Unlock this encrypted backup"
        alert.informativeText = "Enter the vault passphrase used when this backup was created. It may differ from your current passphrase."
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24)); field.placeholderString = "Backup passphrase"
        alert.accessoryView = field; alert.addButton(withTitle: "Cancel"); alert.addButton(withTitle: "Unlock backup")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertSecondButtonReturn else { return nil }
        let result = field.stringValue; field.stringValue = ""; return result
    }
    func confirmReplacement(_ document: PocketDocument) -> Bool {
        let alert = NSAlert(); alert.messageText = "Replace your current library?"
        alert.informativeText = "Import \(document.commonValues.count) values and \(document.cards.count) answers? A recovery copy of the current file will be kept locally."
        alert.addButton(withTitle: "Cancel"); alert.addButton(withTitle: "Replace library")
        return alert.runModal() == .alertSecondButtonReturn
    }
    func preserveEncryptedRecovery() throws {
        if FileManager.default.fileExists(atPath: vaultURL.path) {
            let recovery = vaultURL.deletingLastPathComponent().appendingPathComponent("before-import-\(UUID()).pocket")
            try FileManager.default.copyItem(at: vaultURL, to: recovery)
        }
    }
    func modalImportSource(_ url: URL) throws -> URL {
        let source = try normalizedModalFileURL(url)
        // Importing the live file is not a backup restore, and must never create
        // recovery churn or rewrite the very file selected as the source.
        guard !sameModalFile(source, vaultURL), !sameModalFile(source, fileURL) else { throw VaultError.unsafeFile }
        return source
    }
    func performVaultImport(chooseSource: () -> URL?, passphrase: () -> String?, confirm: (PocketDocument) -> Bool) throws -> Bool {
        guard let authorization = authorizeVaultModal(.importLibrary) else { return false }
        guard let selected = chooseSource(), isVaultModalAuthorized(authorization) else { return false }
        let url = try modalImportSource(selected)
        let incoming: PocketDocument
        if url.pathExtension.lowercased() == "json" { incoming = try PocketFile.load(from: url) }
        else {
            let encrypted = try PocketVault.load(from: url)
            guard isVaultModalAuthorized(authorization) else { return false }
            guard let secret = passphrase(), isVaultModalAuthorized(authorization) else { return false }
            incoming = try PocketVault.unlock(encrypted, passphrase: secret).0
        }
        guard isVaultModalAuthorized(authorization) else { return false }
        guard confirm(incoming), isVaultModalAuthorized(authorization) else { return false }
        return try commitVaultImport(incoming, source: url, authorization: authorization)
    }
    func commitVaultImport(_ incoming: PocketDocument, source: URL, authorization: VaultModalAuthorization) throws -> Bool {
        guard authorization.operation == .importLibrary, isVaultModalAuthorized(authorization), let session = vaultSession else { return false }
        _ = try modalImportSource(source)
        let encrypted = try PocketVault.seal(incoming, using: session)
        guard isVaultModalAuthorized(authorization) else { return false }
        try preserveEncryptedRecovery()
        guard isVaultModalAuthorized(authorization) else { return false }
        try PocketVault.write(encrypted, to: vaultURL)
        guard isVaultModalAuthorized(authorization) else { return false }
        suppressPersistence = true; document = incoming; vaultEnvelope = encrypted; suppressPersistence = false
        query = ""; error = ""
        return true
    }
    func importIntoVault() {
        do {
            if try performVaultImport(chooseSource: {
                let panel = NSOpenPanel(); panel.title = "Import JSON or encrypted backup"; panel.canChooseDirectories = false; panel.allowsMultipleSelection = false
                return panel.runModal() == .OK ? panel.url : nil
            }, passphrase: askImportPassphrase, confirm: confirmReplacement) { notice("Imported into encrypted vault") }
        } catch { self.error = "Import failed. Existing entries were not replaced. \(error.localizedDescription)" }
    }
    func performEncryptedRestore(chooseSource: () -> URL?, passphrase: () -> String?, confirm: (PocketDocument) -> Bool) throws -> Bool {
        guard let authorization = authorizeVaultModal(.restore) else { return false }
        guard let selected = chooseSource(), isVaultModalAuthorized(authorization) else { return false }
        let source = try modalImportSource(selected)
        let envelope = try PocketVault.load(from: source)
        guard isVaultModalAuthorized(authorization) else { return false }
        guard let secret = passphrase(), isVaultModalAuthorized(authorization) else { return false }
        let (incoming, session) = try PocketVault.unlock(envelope, passphrase: secret)
        guard isVaultModalAuthorized(authorization) else { return false }
        guard confirm(incoming), isVaultModalAuthorized(authorization) else { return false }
        return try commitEncryptedRestore(incoming, envelope: envelope, session: session, source: source, authorization: authorization)
    }
    func commitEncryptedRestore(_ incoming: PocketDocument, envelope: VaultEnvelope, session: VaultSession,
                                source: URL, authorization: VaultModalAuthorization) throws -> Bool {
        guard authorization.operation == .restore, isVaultModalAuthorized(authorization) else { return false }
        _ = try modalImportSource(source)
        // A commit helper cannot accept a mismatched decrypted payload/key.
        guard try PocketVault.open(envelope, using: session) == incoming else { throw VaultError.authenticationFailed }
        guard isVaultModalAuthorized(authorization) else { return false }
        try preserveEncryptedRecovery()
        guard isVaultModalAuthorized(authorization) else { return false }
        try PocketVault.write(envelope, to: vaultURL)
        guard isVaultModalAuthorized(authorization) else { return false }
        applyUnlocked(incoming, envelope: envelope, session: session)
        return true
    }
    func restoreEncryptedBackup() {
        do {
            if try performEncryptedRestore(chooseSource: {
                let panel = NSOpenPanel(); panel.title = "Restore an encrypted .pocket backup"; panel.canChooseDirectories = false; panel.allowsMultipleSelection = false
                return panel.runModal() == .OK ? panel.url : nil
            }, passphrase: askImportPassphrase, confirm: confirmReplacement) { notice("Encrypted backup restored") }
        } catch { self.error = "Restore failed. The original vault has not been replaced. \(error.localizedDescription)" }
    }
}
