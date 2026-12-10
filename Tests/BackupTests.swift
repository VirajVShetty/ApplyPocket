import Foundation

@main
struct BackupTests {
    static func main() throws {
        let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["APPLYPOCKET_TEST_ROOT"] ?? NSHomeDirectory()+"/Library/Caches/Apply Pocket Tests").appendingPathComponent("applypocket-backup-tests-\(UUID())")
        let fm = FileManager.default
        try fm.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])
        defer { try? fm.removeItem(at: root) }
        let target = root.appendingPathComponent("backup.json")
        try PocketBackup.write(.blank, to: target)
        let permissions = try fm.attributesOfItem(atPath: root.path)[.posixPermissions] as? Int
        precondition(permissions == 0o755, "Export must not change destination folder permissions")
        let filePermissions = try fm.attributesOfItem(atPath: target.path)[.posixPermissions] as? Int
        precondition(filePermissions == 0o600, "Backups must be private")
        try Data("corrupt original".utf8).write(to: target)
        try PocketBackup.write(.blank, to: target)
        precondition((try? PocketFile.load(from: target).commonValues.count) == 12, "Explicit import replacement can recover a corrupt file")
        let before = try Data(contentsOf: target)
        var invalid = PocketDocument.blank; invalid.version = 2
        do { try PocketBackup.write(invalid, to: target); fatalError("Unsupported backup accepted") } catch {}
        precondition((try? Data(contentsOf: target)) == before, "Invalid replacement preserves original")
        let link = root.appendingPathComponent("link.json")
        try fm.createSymbolicLink(at: link, withDestinationURL: target)
        do { try PocketBackup.write(.blank, to: link); fatalError("Symlink accepted") } catch {}
        precondition((try? Data(contentsOf: target)) == before, "Symlink target unchanged")
        print("PASS: 6 backup safety checks")
    }
}
