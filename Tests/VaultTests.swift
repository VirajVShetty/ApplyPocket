import Foundation
import CryptoKit
import Security
import LocalAuthentication

func check(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
    guard try condition() else { throw NSError(domain: "VaultTests", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}
func rejects(_ name: String, _ body: () throws -> Void) throws {
    do { try body() } catch { print("PASS \(name)"); return }
    throw NSError(domain: "VaultTests", code: 2, userInfo: [NSLocalizedDescriptionKey: "Expected rejection: \(name)"])
}
let fixture = PocketDocument(commonValues: [CommonValue(label: "Private fixture", value: "SECRET-FIXTURE-VALUE-932812")], cards: [AnswerCard(question: "SECRET-FIXTURE-QUESTION-853218", answer: "Private answer", tags: "testing")])
let password = "  Exact secret 🗝️ phrase  "

@main struct VaultTests {
    static func main() throws {
        let (envelope, session) = try PocketVault.create(fixture, passphrase: password)
        try check(envelope.rounds == 600_000 && envelope.salt.count >= 16, "KDF policy")
        try check(session.key.bitCount == 256, "AES-256")
        let (restored, _) = try PocketVault.unlock(envelope, passphrase: password)
        try check(restored == fixture, "Passphrase round trip")
        try check(try PocketVault.open(envelope, using: session) == fixture, "Session round trip")
        let second = try PocketVault.seal(fixture, using: session)
        try check(envelope.sealed != second.sealed, "Fresh random nonce")
        let bytes = try JSONEncoder().encode(envelope)
        for secret in [fixture.commonValues[0].value, fixture.cards[0].question] {
            try check(bytes.range(of: Data(secret.utf8)) == nil, "No fixture plaintext in ciphertext")
        }
        try rejects("wrong password") { _ = try PocketVault.unlock(envelope, passphrase: "incorrect-password") }
        print("PASS cryptographic round trip, nonce uniqueness, ciphertext secrecy, AES-256, KDF policy")
        try diskTests(envelope)
        try securityTests(envelope, session)
        try keychainPolicyTests(envelope, session)
    }

    static func securityTests(_ envelope: VaultEnvelope, _ session: VaultSession) throws {
        for (name, modify) in [
            ("format", { (e: inout VaultEnvelope) in e.format += "-bad" }),
            ("version", { (e: inout VaultEnvelope) in e.version = 2 }),
            ("salt", { (e: inout VaultEnvelope) in e.salt[0] ^= 1 }),
            ("rounds", { (e: inout VaultEnvelope) in e.rounds = Int.max }),
            ("nonce", { (e: inout VaultEnvelope) in e.sealed[0] ^= 1 }),
            ("ciphertext", { (e: inout VaultEnvelope) in e.sealed[12] ^= 1 }),
            ("tag", { (e: inout VaultEnvelope) in let i = e.sealed.count - 1; e.sealed[i] ^= 1 }),
            ("short salt", { (e: inout VaultEnvelope) in e.salt = Data(count: 15) }),
            ("long salt", { (e: inout VaultEnvelope) in e.salt = Data(count: 65) }),
            ("short sealed data", { (e: inout VaultEnvelope) in e.sealed = Data(count: 27) }),
            ("oversized sealed data", { (e: inout VaultEnvelope) in e.sealed = Data(count: PocketFile.maximumFileBytes + 29) })
        ] {
            var changed = envelope; modify(&changed)
            try rejects("tamper/malformed \(name) unlock") { _ = try PocketVault.unlock(changed, passphrase: password) }
            try rejects("tamper/malformed \(name) session") { _ = try PocketVault.open(changed, using: session) }
        }
        // Prove salt is cryptographically authenticated, not just compared to the session.
        var changed = envelope; changed.salt[0] ^= 1
        let relabelled = VaultSession(key: session.key, salt: changed.salt, rounds: changed.rounds)
        try rejects("salt bound by AAD with matching session metadata") { _ = try PocketVault.open(changed, using: relabelled) }
        for bad in ["", "elevenchars", String(repeating: "x", count: 1_025), String(repeating: "🦋", count: 257)] {
            try rejects("creation passphrase bounds") { _ = try PocketVault.create(fixture, passphrase: bad) }
            try rejects("unlock passphrase bounds") { _ = try PocketVault.unlock(envelope, passphrase: bad) }
        }
        try rejects("no trimming") { _ = try PocketVault.unlock(envelope, passphrase: password.trimmingCharacters(in: .whitespaces)) }
        let unicode = String(repeating: "é", count: 12)
        let (unicodeEnvelope, _) = try PocketVault.create(fixture, passphrase: unicode)
        try check(try PocketVault.unlock(unicodeEnvelope, passphrase: unicode).0 == fixture, "12 Unicode characters accepted")
        try rejects("no Unicode normalization") { _ = try PocketVault.unlock(unicodeEnvelope, passphrase: String(repeating: "e\u{301}", count: 12)) }
        let nul = "twelve\0characters"
        let (nulEnvelope, _) = try PocketVault.create(fixture, passphrase: nul)
        try check(try PocketVault.unlock(nulEnvelope, passphrase: nul).0 == fixture, "Embedded NUL preserved")
        let (other, otherSession) = try PocketVault.create(fixture, passphrase: password)
        try check(other.salt != envelope.salt, "Fresh salt for independent vault")
        try rejects("wrong session") { _ = try PocketVault.open(envelope, using: otherSession) }
        let vectorSalt = Data(0..<32)
        let vectorKey = Data(stride(from: 0, to: 64, by: 2).map { i -> UInt8 in
            let hex = Array("29fc92dd49e335303bb211b0ae88450f6aa0417e14b8a393c4b89a878d9735c5")
            return UInt8(String(hex[i...i+1]), radix: 16)!
        })
        let vectorSession = VaultSession(key: SymmetricKey(data: vectorKey), salt: vectorSalt, rounds: 600_000)
        let vectorEnvelope = try PocketVault.seal(fixture, using: vectorSession)
        try check(try PocketVault.unlock(vectorEnvelope, passphrase: "twelve-characters").0 == fixture, "Independent Python hashlib PBKDF2-HMAC-SHA256 vector")
        var invalidDocument = fixture; invalidDocument.version = 99
        try rejects("validate document before encryption") { _ = try PocketVault.seal(invalidDocument, using: session) }
        var duplicate = fixture; duplicate.cards[0].id = duplicate.commonValues[0].id
        try rejects("duplicate ID before encryption") { _ = try PocketVault.seal(duplicate, using: session) }
        for data in [try JSONEncoder().encode(invalidDocument), try JSONEncoder().encode(duplicate)] {
            var forged = envelope
            forged.sealed = try AES.GCM.seal(data, using: session.key, authenticating: PocketVault.aad(forged)).combined!
            try rejects("validate document after authenticated decryption") { _ = try PocketVault.open(forged, using: session) }
        }
        var malformedPlaintext = envelope
        malformedPlaintext.sealed = try AES.GCM.seal(Data("not JSON SECRET-FIXTURE-VALUE-932812".utf8), using: session.key, authenticating: PocketVault.aad(envelope)).combined!
        do {
            _ = try PocketVault.open(malformedPlaintext, using: session)
            try check(false, "Malformed authenticated plaintext rejected")
        } catch {
            try check(error is VaultError, "Malformed plaintext exposes only safe VaultError")
            try check(!error.localizedDescription.contains("SECRET"), "No secret in exposed errors")
        }
        print("PASS tamper/malformed bounds, exact Unicode/NUL, fresh salt, PBKDF2 independent vector, document validation, safe errors")
    }

    static func keychainPolicyTests(_ envelope: VaultEnvelope, _ session: VaultSession) throws {
        // Inspect real query construction and access-control object only.
        // Never invoke save/remove/isConfigured or background unlock in tests.
        let query = try VaultKeychain.saveQuery(session)
        try check(query[kSecAttrService as String] as? String == "local.applypocket.vault", "Keychain service")
        let account = SHA256.hash(data: envelope.salt).map { String(format: "%02x", $0) }.joined()
        try check(query[kSecAttrAccount as String] as? String == account, "Salt-derived account")
        try check(query[kSecUseDataProtectionKeychain as String] as? Bool == true, "Data-protection Keychain")
        try check(query[kSecAttrSynchronizable as String] as? Bool == false, "Never sync key")
        try check((query[kSecValueData as String] as? Data)?.count == 32, "Store 32-byte key")
        let access = query[kSecAttrAccessControl as String] as AnyObject?
        try check(access != nil && CFGetTypeID(access!) == SecAccessControlGetTypeID(), "Actual SecAccessControl")
        let metadata = try VaultKeychain.configurationQuery(envelope)
        try check(metadata[kSecReturnAttributes as String] as? Bool == true, "Configuration only reads attributes")
        try check(metadata[kSecReturnData as String] as? Bool == false, "Configuration never reads key")
        try check((metadata[kSecUseAuthenticationContext as String] as? LAContext)?.interactionNotAllowed == true, "Configuration context cannot interact")
        let first = try VaultKeychain.unlockQuery(envelope)
        let second = try VaultKeychain.unlockQuery(envelope)
        let context = first[kSecUseAuthenticationContext as String] as! LAContext
        try check(context.touchIDAuthenticationAllowableReuseDuration == 0, "Zero Touch ID reuse")
        try check(context !== (second[kSecUseAuthenticationContext as String] as! LAContext), "Fresh auth context")
        try check(first[kSecReturnData as String] as? Bool == true, "Unlock reads protected key directly")
        try check(VaultKeychain.configuredStatus(errSecInteractionNotAllowed), "Protected item is configured")
        try check(!VaultKeychain.configuredStatus(errSecItemNotFound), "Missing item not configured")
        try rejects("main-thread keychain unlock before any real query") { _ = try VaultKeychain.unlock(envelope) }
        print("PASS Keychain query policy/access-control construction; real authentication NOT exercised")
    }

    static func diskTests(_ envelope: VaultEnvelope) throws {
        let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["APPLYPOCKET_TEST_ROOT"] ?? NSHomeDirectory()+"/Library/Caches/Apply Pocket Tests").appendingPathComponent("vault-tests-" + UUID().uuidString)
        let fm = FileManager.default
        try fm.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.path)
        defer { try? fm.removeItem(at: root) }
        let target = root.appendingPathComponent("private/nested/library.vault")
        try PocketVault.write(envelope, to: target)
        try check(try PocketVault.load(from: target) == envelope, "Real encrypted disk reopen")
        let backup = root.appendingPathComponent("backup.vault")
        try fm.copyItem(at: target, to: backup)
        let portable = try PocketVault.load(from: backup)
        try check(try PocketVault.unlock(portable, passphrase: password).0 == fixture, "Portable backup needs only passphrase")
        for path in [target, backup] {
            let attrs = try fm.attributesOfItem(atPath: path.path)
            try check((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600, "Encrypted file permissions 0600")
        }
        for path in [root.appendingPathComponent("private"), target.deletingLastPathComponent()] {
            let attrs = try fm.attributesOfItem(atPath: path.path)
            try check((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o700, "New parent permissions 0700")
        }
        let attrs = try fm.attributesOfItem(atPath: root.path)
        try check((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o755, "Existing export directory unchanged")
        let original = try Data(contentsOf: target)
        var invalid = envelope; invalid.rounds = Int.max
        try rejects("invalid write preserves original") { try PocketVault.write(invalid, to: target) }
        try check(try Data(contentsOf: target) == original, "Rejected write does not replace file")
        let link = root.appendingPathComponent("link.vault")
        try fm.createSymbolicLink(at: link, withDestinationURL: target)
        try rejects("symlink load") { _ = try PocketVault.load(from: link) }
        try rejects("symlink write") { try PocketVault.write(envelope, to: link) }
        let directoryLink = root.appendingPathComponent("directory-link")
        try fm.createSymbolicLink(at: directoryLink, withDestinationURL: target.deletingLastPathComponent())
        try rejects("symlink parent write") { try PocketVault.write(envelope, to: directoryLink.appendingPathComponent("bad.vault")) }
        let huge = root.appendingPathComponent("oversized.vault")
        fm.createFile(atPath: huge.path, contents: nil)
        let handle = try FileHandle(forWritingTo: huge)
        try handle.truncate(atOffset: UInt64(PocketVault.maximumFileBytes + 1)); try handle.close()
        try rejects("bounded file load") { _ = try PocketVault.load(from: huge) }
        try rejects("malformed JSON") { try Data("{}".utf8).write(to: backup); _ = try PocketVault.load(from: backup) }
        try PocketVault.write(envelope, to: target)
        try check(try PocketVault.load(from: target) == envelope, "Atomic encrypted replacement")
        let names = try fm.contentsOfDirectory(atPath: target.deletingLastPathComponent().path)
        try check(names == ["library.vault"], "No staging files remain")
        print("PASS disk reopen, portable backup, 0600/0700, existing directory unchanged, atomic overwrite, bounded load, symlink rejection")
    }
}
