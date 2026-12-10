import Foundation
import Darwin

/// Intentional, validated replacement for user-confirmed imports and exports.
/// Unlike autosave, this can replace a corrupt file, but never a directory or link.
struct PocketBackup {
    static func write(_ document: PocketDocument, to url: URL) throws {
        let manager = FileManager.default
        if let attributes = try? manager.attributesOfItem(atPath: url.path),
           attributes[.type] as? FileAttributeType != .typeRegular { throw PocketFileError.unsafeFileType }
        let parent = url.deletingLastPathComponent()
        try manager.createDirectory(at: parent, withIntermediateDirectories: true)
        let staging = parent.appendingPathComponent(".apply-pocket-backup-\(UUID().uuidString)")
        try manager.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? manager.removeItem(at: staging) }
        let candidate = staging.appendingPathComponent("entries.json")
        try PocketFile.save(document, to: candidate)
        guard rename(candidate.path, url.path) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
    }
}
