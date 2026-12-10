import Foundation
import Darwin

enum PocketFileError: LocalizedError {
    case unsupportedVersion(Int)
    case duplicateID
    case tooManyRecords
    case fieldTooLarge
    case fileTooLarge
    case unsafeFileType

    var errorDescription: String? {
        switch self {
        case .unsupportedVersion(let version): return "Unsupported document version \(version). Expected version 1."
        case .duplicateID: return "Every common value and answer card must have a unique ID."
        case .tooManyRecords: return "A document may contain at most 10,000 common values and cards combined."
        case .fieldTooLarge: return "Each text field must be at most 1 MiB of UTF-8 text."
        case .fileTooLarge: return "A document must be at most 10 MiB of JSON."
        case .unsafeFileType: return "Choose a regular file in a real directory, not a symbolic link."
        }
    }
}

struct PocketFile {
    static let maximumFileBytes = 10 * 1_024 * 1_024
    static let maximumFieldBytes = 1_024 * 1_024
    static let maximumRecords = 10_000

    static func load(from url: URL) throws -> PocketDocument {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular else { throw PocketFileError.unsafeFileType }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        // Bounded reads also protect against files growing after a size check.
        var data = Data()
        while let chunk = try handle.read(upToCount: min(65_536, maximumFileBytes + 1 - data.count)), !chunk.isEmpty {
            data.append(chunk)
            guard data.count <= maximumFileBytes else { throw PocketFileError.fileTooLarge }
        }
        let document = try JSONDecoder().decode(PocketDocument.self, from: data)
        try validate(document)
        return document
    }

    static func validate(_ document: PocketDocument) throws {
        guard document.version == 1 else { throw PocketFileError.unsupportedVersion(document.version) }
        guard document.commonValues.count <= maximumRecords,
              document.cards.count <= maximumRecords - document.commonValues.count else {
            throw PocketFileError.tooManyRecords
        }
        var ids = Set<UUID>()
        func check(_ id: UUID, _ fields: [String]) throws {
            guard ids.insert(id).inserted else { throw PocketFileError.duplicateID }
            guard fields.allSatisfy({ $0.utf8.count <= maximumFieldBytes }) else { throw PocketFileError.fieldTooLarge }
        }
        for value in document.commonValues { try check(value.id, [value.label, value.value]) }
        for card in document.cards { try check(card.id, [card.question, card.answer, card.tags]) }
    }

    static func save(_ document: PocketDocument, to url: URL) throws {
        try validate(document)
        let manager = FileManager.default
        // Never silently erase a damaged document, even on an autosave path.
        if manager.fileExists(atPath: url.path) { _ = try load(from: url) }
        let data = try JSONEncoder().encode(document)
        guard data.count <= maximumFileBytes else { throw PocketFileError.fileTooLarge }
        let directory = url.deletingLastPathComponent()
        if let attributes = try? manager.attributesOfItem(atPath: directory.path),
           attributes[.type] as? FileAttributeType != .typeDirectory {
            throw PocketFileError.unsafeFileType
        }
        // Use a dedicated document directory: its permissions are always restricted.
        try manager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        let temporary = directory.appendingPathComponent(".pocket-" + UUID().uuidString)
        guard manager.createFile(atPath: temporary.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        defer { try? manager.removeItem(at: temporary) }
        let handle = try FileHandle(forWritingTo: temporary)
        do {
            try handle.write(contentsOf: data)
            try handle.synchronize()
            try handle.close()
        } catch {
            try? handle.close()
            throw error
        }
        // Same-directory POSIX rename atomically replaces the complete old file.
        guard rename(temporary.path, url.path) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
    }
}

struct CommonValue: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var label: String
    var value: String
}

struct AnswerCard: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var question: String
    var answer: String
    var tags: String
}

enum CopyPart { case question, answer, both }

extension AnswerCard {
    func copyText(_ part: CopyPart) -> String {
        switch part {
        case .question: return question
        case .answer: return answer
        case .both: return question + "\n\n" + answer
        }
    }
}

struct PocketDocument: Codable, Equatable {
    var version: Int = 1
    var commonValues: [CommonValue]
    var cards: [AnswerCard]

    mutating func duplicateCard(id: UUID) {
        guard let index = cards.firstIndex(where: { $0.id == id }) else { return }
        var copy = cards[index]
        copy.id = UUID()
        copy.question += " (copy)"
        cards.insert(copy, at: index + 1)
    }

    /// Offset is relative to the current position; out-of-range moves clamp.
    mutating func moveCard(id: UUID, offset: Int) {
        guard let index = cards.firstIndex(where: { $0.id == id }) else { return }
        let target: Int
        if offset > 0 { target = index + min(offset, cards.count - 1 - index) }
        else { target = index + max(offset, -index) }
        guard index != target else { return }
        let card = cards.remove(at: index)
        cards.insert(card, at: target)
    }

    mutating func deleteCard(id: UUID) {
        cards.removeAll { $0.id == id }
    }

    func filteredValues(_ query: String) -> [CommonValue] {
        guard !query.isEmpty else { return commonValues }
        return commonValues.filter { matches($0.label, query) || matches($0.value, query) }
    }

    func filteredCards(_ query: String) -> [AnswerCard] {
        guard !query.isEmpty else { return cards }
        return cards.filter { matches($0.question, query) || matches($0.answer, query) || matches($0.tags, query) }
    }

    private static let searchLocale = Locale(identifier: "en_US_POSIX")
    private func matches(_ text: String, _ query: String) -> Bool {
        text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive], locale: Self.searchLocale) != nil
    }

    static var blank: PocketDocument {
        PocketDocument(commonValues: [
            "Full name", "Email", "Phone", "Location", "LinkedIn", "GitHub",
            "Portfolio", "Work authorization", "Sponsorship", "Education",
            "Availability", "Salary expectations"
        ].map { CommonValue(label: $0, value: "") }, cards: [])
    }
}
