import Foundation
import CryptoKit
import CommonCrypto
import Security
import LocalAuthentication
import Darwin

struct VaultEnvelope: Codable, Equatable {
    var format: String
    var version: Int
    var salt: Data
    var rounds: Int
    var sealed: Data
}

struct VaultSession {
    let key: CryptoKit.SymmetricKey
    let salt: Data
    let rounds: Int
}

enum VaultError: LocalizedError {
    case invalidPassphrase, invalidEnvelope, authenticationFailed, randomFailed, derivationFailed
    case tooLarge, unsafeFile, keychain(OSStatus), backgroundRequired
    var errorDescription: String? {
        switch self {
        case .invalidPassphrase: return "Use a passphrase of at least 12 characters and at most 1,024 UTF-8 bytes. Spaces and Unicode are preserved exactly."
        case .invalidEnvelope: return "The encrypted vault has an unsupported or malformed header."
        case .authenticationFailed: return "The vault could not be unlocked. The passphrase may be incorrect or the encrypted data may have changed."
        case .randomFailed: return "Secure random generation failed."
        case .derivationFailed: return "Secure key derivation failed."
        case .tooLarge: return "The encrypted vault exceeds the supported size limit."
        case .unsafeFile: return "Choose a regular vault file in a real directory, not a symbolic link."
        case .keychain(let status): return "The system Keychain operation failed (\(status))."
        case .backgroundRequired: return "Unlock the vault on a background queue."
        }
    }
}

enum PocketVault {
    static let format = "local.applypocket.vault"
    static let version = 1
    static let rounds = 600_000
    static let maximumFileBytes = 16 * 1_024 * 1_024

    static func create(_ document: PocketDocument, passphrase: String) throws -> (VaultEnvelope, VaultSession) {
        try validatePassphrase(passphrase)
        var salt = Data(count: 32)
        let result = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, $0.count, $0.baseAddress!) }
        guard result == errSecSuccess else { throw VaultError.randomFailed }
        let session = VaultSession(key: try derive(passphrase, salt: salt), salt: salt, rounds: rounds)
        return (try seal(document, using: session), session)
    }

    static func unlock(_ envelope: VaultEnvelope, passphrase: String) throws -> (PocketDocument, VaultSession) {
        try validate(envelope)
        try validatePassphrase(passphrase)
        let session = VaultSession(key: try derive(passphrase, salt: envelope.salt), salt: envelope.salt, rounds: envelope.rounds)
        return (try open(envelope, using: session), session)
    }

    static func open(_ envelope: VaultEnvelope, using session: VaultSession) throws -> PocketDocument {
        try validate(envelope)
        try validateSession(session)
        guard session.salt == envelope.salt, session.rounds == envelope.rounds else { throw VaultError.authenticationFailed }
        let data: Data
        do {
            data = try AES.GCM.open(AES.GCM.SealedBox(combined: envelope.sealed), using: session.key, authenticating: aad(envelope))
        } catch { throw VaultError.authenticationFailed }
        guard data.count <= PocketFile.maximumFileBytes else { throw VaultError.tooLarge }
        let document: PocketDocument
        do { document = try JSONDecoder().decode(PocketDocument.self, from: data) }
        catch { throw VaultError.authenticationFailed }
        try PocketFile.validate(document)
        return document
    }

    static func seal(_ document: PocketDocument, using session: VaultSession) throws -> VaultEnvelope {
        try validateSession(session)
        try PocketFile.validate(document)
        let plaintext = try JSONEncoder().encode(document)
        guard plaintext.count <= PocketFile.maximumFileBytes else { throw VaultError.tooLarge }
        var envelope = VaultEnvelope(format: format, version: version, salt: session.salt, rounds: session.rounds, sealed: Data())
        guard let combined = try AES.GCM.seal(plaintext, using: session.key, authenticating: aad(envelope)).combined else { throw VaultError.authenticationFailed }
        envelope.sealed = combined
        return envelope
    }

    static func load(from url: URL) throws -> VaultEnvelope {
        let directory = try directoryDescriptor(for: url, create: false)
        defer { close(directory) }
        let fd = openat(directory, url.lastPathComponent, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw VaultError.unsafeFile }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else { throw VaultError.unsafeFile }
        guard info.st_size <= maximumFileBytes else { throw VaultError.tooLarge }
        var data = Data()
        while let chunk = try handle.read(upToCount: min(65_536, maximumFileBytes + 1 - data.count)), !chunk.isEmpty {
            data.append(chunk)
            guard data.count <= maximumFileBytes else { throw VaultError.tooLarge }
        }
        let envelope: VaultEnvelope
        do { envelope = try JSONDecoder().decode(VaultEnvelope.self, from: data) }
        catch { throw VaultError.invalidEnvelope }
        try validate(envelope)
        return envelope
    }

    static func write(_ envelope: VaultEnvelope, to url: URL) throws {
        try validate(envelope)
        let data = try JSONEncoder().encode(envelope)
        guard data.count <= maximumFileBytes else { throw VaultError.tooLarge }
        let directory = try directoryDescriptor(for: url, create: true)
        defer { close(directory) }
        var info = stat()
        let existing = fstatat(directory, url.lastPathComponent, &info, AT_SYMLINK_NOFOLLOW)
        guard (existing == 0 && (info.st_mode & S_IFMT) == S_IFREG) || (existing != 0 && errno == ENOENT) else { throw VaultError.unsafeFile }
        let temporary = ".vault-" + UUID().uuidString
        let fd = openat(directory, temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, mode_t(0o600))
        guard fd >= 0 else { throw VaultError.unsafeFile }
        defer { _ = unlinkat(directory, temporary, 0) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        do {
            guard fchmod(fd, mode_t(0o600)) == 0 else { throw VaultError.unsafeFile }
            // Only encrypted envelope bytes ever reach this descriptor.
            try handle.write(contentsOf: data)
            try handle.synchronize()
            try handle.close()
        } catch { try? handle.close(); throw error }
        guard renameat(directory, temporary, directory, url.lastPathComponent) == 0 else { throw VaultError.unsafeFile }
        _ = fsync(directory)
    }

    // Walk using directory descriptors so neither final nor ancestor symlinks
    // can redirect writes. Only directories created here are made private.
    private static func directoryDescriptor(for url: URL, create: Bool) throws -> Int32 {
        guard url.isFileURL, !url.lastPathComponent.isEmpty,
              url.lastPathComponent != ".", url.lastPathComponent != ".." else { throw VaultError.unsafeFile }
        var directory = Darwin.open("/", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard directory >= 0 else { throw VaultError.unsafeFile }
        do {
            for component in url.deletingLastPathComponent().pathComponents where component != "/" {
                guard component != "..", component != "." else { throw VaultError.unsafeFile }
                var child = openat(directory, component, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                if child < 0 && errno == ENOENT && create {
                    let made = mkdirat(directory, component, mode_t(0o700))
                    guard made == 0 || errno == EEXIST else { throw VaultError.unsafeFile }
                    child = openat(directory, component, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                    if made == 0 && child >= 0 && fchmod(child, mode_t(0o700)) != 0 { close(child); throw VaultError.unsafeFile }
                }
                guard child >= 0 else { throw VaultError.unsafeFile }
                close(directory)
                directory = child
            }
            return directory
        } catch { close(directory); throw error }
    }

    static func validate(_ envelope: VaultEnvelope) throws {
        guard envelope.format == format, envelope.version == version,
              envelope.salt.count >= 16, envelope.salt.count <= 64,
              envelope.rounds == rounds, envelope.sealed.count >= 28 else { throw VaultError.invalidEnvelope }
        guard envelope.sealed.count <= PocketFile.maximumFileBytes + 28 else { throw VaultError.tooLarge }
    }

    static func validateSession(_ session: VaultSession) throws {
        guard session.key.bitCount == 256, session.salt.count >= 16, session.salt.count <= 64, session.rounds == rounds else { throw VaultError.invalidEnvelope }
    }

    private static func validatePassphrase(_ passphrase: String) throws {
        guard passphrase.utf8.count <= 1_024, passphrase.count >= 12 else { throw VaultError.invalidPassphrase }
    }

    private static func derive(_ passphrase: String, salt: Data) throws -> SymmetricKey {
        var password = Array(passphrase.utf8)
        var output = [UInt8](repeating: 0, count: 32)
        defer {
            password.withUnsafeMutableBytes { _ = memset_s($0.baseAddress!, $0.count, 0, $0.count) }
            output.withUnsafeMutableBytes { _ = memset_s($0.baseAddress!, $0.count, 0, $0.count) }
        }
        let result = password.withUnsafeBytes { p in
            salt.withUnsafeBytes { s in
                output.withUnsafeMutableBytes { o in
                    CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), p.baseAddress!.assumingMemoryBound(to: Int8.self), p.count,
                        s.baseAddress!.assumingMemoryBound(to: UInt8.self), s.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(rounds),
                        o.baseAddress!.assumingMemoryBound(to: UInt8.self), o.count)
                }
            }
        }
        guard result == kCCSuccess else { throw VaultError.derivationFailed }
        return SymmetricKey(data: output)
    }

    // Fixed-order, unambiguous ASCII header. Salt is canonical padded base64.
    // Never authenticate raw JSON, whose key ordering and whitespace may vary.
    static func aad(_ envelope: VaultEnvelope) -> Data {
        Data("\(envelope.format)\n\(envelope.version)\n\(envelope.salt.base64EncodedString())\n\(envelope.rounds)\n".utf8)
    }
}

// Opt-in only: PocketVault never invokes this type automatically. The key is
// protected by the Keychain ACL itself, not by a separate evaluatePolicy gate.
struct VaultKeychain {
    private static let service = "local.applypocket.vault"

    private static func identity(_ salt: Data) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: SHA256.hash(data: salt).map { String(format: "%02x", $0) }.joined(),
         kSecAttrSynchronizable as String: false,
         kSecUseDataProtectionKeychain as String: true]
    }

    static func saveQuery(_ session: VaultSession) throws -> [String: Any] {
        try PocketVault.validateSession(session)
        var error: Unmanaged<CFError>?
        guard let control = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, .userPresence, &error) else {
            _ = error?.takeRetainedValue()
            throw VaultError.keychain(errSecParam)
        }
        var query = identity(session.salt)
        query[kSecAttrAccessControl as String] = control
        query[kSecValueData as String] = session.key.withUnsafeBytes { Data($0) }
        return query
    }

    static func configurationQuery(_ envelope: VaultEnvelope) throws -> [String: Any] {
        try PocketVault.validate(envelope)
        var query = identity(envelope.salt)
        let context = LAContext()
        context.interactionNotAllowed = true
        query[kSecUseAuthenticationContext as String] = context
        query[kSecReturnData as String] = false
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        return query
    }

    static func unlockQuery(_ envelope: VaultEnvelope) throws -> [String: Any] {
        try PocketVault.validate(envelope)
        var query = identity(envelope.salt)
        let context = LAContext()
        context.touchIDAuthenticationAllowableReuseDuration = 0
        context.localizedReason = "Unlock your Apply Pocket vault"
        query[kSecUseAuthenticationContext as String] = context
        query[kSecReturnData as String] = true
        query[kSecReturnAttributes as String] = false
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        return query
    }

    static func save(_ session: VaultSession) throws {
        let query = try saveQuery(session)
        var status = SecItemAdd(query as CFDictionary, nil)
        if status == errSecDuplicateItem {
            let update: [String: Any] = [
                kSecAttrAccessControl as String: query[kSecAttrAccessControl as String]!,
                kSecValueData as String: query[kSecValueData as String]!
            ]
            status = SecItemUpdate(identity(session.salt) as CFDictionary, update as CFDictionary)
        }
        guard status == errSecSuccess else { throw VaultError.keychain(status) }
        // Read back metadata only: verification must not trigger authentication.
        let header = VaultEnvelope(format: PocketVault.format, version: PocketVault.version, salt: session.salt, rounds: session.rounds, sealed: Data(repeating: 0, count: 28))
        guard isConfigured(header) else { throw VaultError.keychain(errSecItemNotFound) }
    }

    static func unlock(_ envelope: VaultEnvelope) throws -> (PocketDocument, VaultSession) {
        try PocketVault.validate(envelope)
        guard !Thread.isMainThread else { throw VaultError.backgroundRequired }
        let query = try unlockQuery(envelope)
        let context = query[kSecUseAuthenticationContext as String] as! LAContext
        defer { context.invalidate() }
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess else { throw VaultError.keychain(status) }
        guard var data = item as? Data, data.count == 32 else { throw VaultError.authenticationFailed }
        defer { data.resetBytes(in: 0..<data.count) }
        let session = VaultSession(key: SymmetricKey(data: data), salt: envelope.salt, rounds: envelope.rounds)
        return (try PocketVault.open(envelope, using: session), session)
    }

    static func remove(_ envelope: VaultEnvelope) throws {
        try PocketVault.validate(envelope)
        var query = identity(envelope.salt)
        let context = LAContext()
        context.interactionNotAllowed = true
        query[kSecUseAuthenticationContext as String] = context
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw VaultError.keychain(status) }
        let verification = try configurationQuery(envelope)
        let readStatus = SecItemCopyMatching(verification as CFDictionary, nil)
        guard readStatus == errSecItemNotFound else { throw VaultError.keychain(readStatus == errSecSuccess ? errSecInternalError : readStatus) }
    }

    static func configuredStatus(_ status: OSStatus) -> Bool {
        status == errSecSuccess || status == errSecInteractionNotAllowed
    }

    static func isConfigured(_ envelope: VaultEnvelope) -> Bool {
        guard let query = try? configurationQuery(envelope) else { return false }
        return configuredStatus(SecItemCopyMatching(query as CFDictionary, nil))
    }
}
