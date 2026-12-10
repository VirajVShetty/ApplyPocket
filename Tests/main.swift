import Foundation

var passed = 0
var failed = 0
func test(_ name: String, _ body: () throws -> Void) {
    do { try body(); passed += 1; print("PASS \(name)") }
    catch { failed += 1; print("FAIL \(name): \(error)") }
}
struct TestFailure: Error, CustomStringConvertible { let description: String }
func expect(_ condition: @autoclosure () throws -> Bool, _ message: String = "expectation failed") throws {
    if try !condition() { throw TestFailure(description: message) }
}
func expectThrows(_ body: () throws -> Void) throws {
    do { try body() } catch { return }
    throw TestFailure(description: "expected error")
}

test("blank document contains only empty common values") {
    let document = PocketDocument.blank
    try expect(document.version == 1)
    try expect(document.cards.isEmpty)
    try expect(document.commonValues.map(\.label) == ["Full name", "Email", "Phone", "Location", "LinkedIn", "GitHub", "Portfolio", "Work authorization", "Sponsorship", "Education", "Availability", "Salary expectations"])
    try expect(document.commonValues.allSatisfy { $0.value.isEmpty })
    try expect(Set(document.commonValues.map(\.id)).count == 12)
}

test("copy preserves whitespace and paragraph boundaries") {
    let card = AnswerCard(question: "  Why?\nReally?\n", answer: "\nFirst\n\nSecond\r\n ", tags: "")
    try expect(card.copyText(.question) == card.question)
    try expect(card.copyText(.answer) == card.answer)
    try expect(card.copyText(.both) == card.question + "\n\n" + card.answer)
    let empty = AnswerCard(question: "", answer: "", tags: "")
    try expect(empty.copyText(.both) == "\n\n")
}

test("search is case and diacritic insensitive across every field") {
    let value = CommonValue(label: "Résumé", value: "MONTRÉAL")
    let card = AnswerCard(question: "CAFÉ?", answer: "Résumé\n\nBody", tags: "Équipe, SWIFT")
    let document = PocketDocument(commonValues: [value], cards: [card])
    for query in ["resume", "montreal", ""] { try expect(document.filteredValues(query) == [value]) }
    for query in ["cafe", "resume", "equipe", "swift", "body", ""] { try expect(document.filteredCards(query) == [card]) }
    try expect(document.filteredCards("missing").isEmpty)
    try expect(document.filteredValues("missing").isEmpty)
}

test("duplicate inserts fresh identity immediately after source") {
    let first = AnswerCard(question: "Why?", answer: "A\n\nB", tags: "tag")
    let last = AnswerCard(question: "Last", answer: "", tags: "")
    var document = PocketDocument(commonValues: [], cards: [first, last])
    document.duplicateCard(id: first.id)
    try expect(document.cards.count == 3)
    try expect(document.cards[0] == first && document.cards[2] == last)
    try expect(document.cards[1].id != first.id)
    try expect(document.cards[1].question == "Why? (copy)")
    try expect(document.cards[1].answer == first.answer && document.cards[1].tags == first.tags)
    let snapshot = document
    document.duplicateCard(id: UUID())
    try expect(document == snapshot)
}

test("move uses relative clamped offset and deletion is identity based") {
    let cards = (0..<3).map { AnswerCard(question: String($0), answer: "", tags: "") }
    var document = PocketDocument(commonValues: [], cards: cards)
    document.moveCard(id: cards[0].id, offset: 1)
    try expect(document.cards.map(\.id) == [cards[1].id, cards[0].id, cards[2].id])
    document.moveCard(id: cards[0].id, offset: Int.max)
    try expect(document.cards.last == cards[0])
    document.moveCard(id: cards[0].id, offset: Int.min)
    try expect(document.cards.first == cards[0])
    let snapshot = document
    document.moveCard(id: UUID(), offset: 1)
    document.moveCard(id: cards[0].id, offset: 0)
    document.deleteCard(id: UUID())
    try expect(document == snapshot)
    document.deleteCard(id: cards[1].id)
    try expect(document.cards.map(\.id) == [cards[0].id, cards[2].id])
    var empty = PocketDocument(commonValues: [], cards: [])
    empty.moveCard(id: UUID(), offset: 1)
    empty.deleteCard(id: UUID())
    try expect(empty.cards.isEmpty)
}

let testRoot = URL(fileURLWithPath: ProcessInfo.processInfo.environment["APPLYPOCKET_TEST_ROOT"] ?? NSHomeDirectory()+"/Library/Caches/Apply Pocket Tests").appendingPathComponent("core-tests-" + UUID().uuidString, isDirectory: true)
try FileManager.default.createDirectory(at: testRoot, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: testRoot) }
func fixtureURL(_ name: String) -> URL { testRoot.appendingPathComponent(name).appendingPathComponent("pocket.json") }
func mode(_ url: URL) throws -> Int {
    (try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as! NSNumber).intValue & 0o777
}

test("JSON save and load preserve complete document and restrictive permissions") {
    let url = fixtureURL("roundtrip")
    var document = PocketDocument.blank
    document.commonValues[0].value = "Zoë 李"
    document.cards = [AnswerCard(question: " Q\n", answer: "\nA\n\nB\r\n ", tags: "étiquette")]
    try PocketFile.save(document, to: url)
    try expect(try PocketFile.load(from: url) == document)
    try expect(try mode(url) == 0o600)
    try expect(try mode(url.deletingLastPathComponent()) == 0o700)
    document.cards[0].answer = "Updated\n\ntext"
    try PocketFile.save(document, to: url)
    try expect(try PocketFile.load(from: url) == document)
    let siblings = try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)
    try expect(siblings == ["pocket.json"])
}

test("missing and malformed files throw without creating or replacing content") {
    let missing = fixtureURL("missing")
    try expectThrows { _ = try PocketFile.load(from: missing) }
    try expect(!FileManager.default.fileExists(atPath: missing.path))
    let url = fixtureURL("malformed")
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let bad = Data("not JSON".utf8)
    try bad.write(to: url)
    try expectThrows { _ = try PocketFile.load(from: url) }
    try expectThrows { try PocketFile.save(.blank, to: url) }
    try expect(try Data(contentsOf: url) == bad)
}

func rawFixture(_ document: PocketDocument, _ name: String) throws -> URL {
    let url = fixtureURL(name)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(document).write(to: url)
    return url
}

test("unsupported document version is rejected on load and save") {
    var invalid = PocketDocument.blank
    invalid.version = 2
    let url = try rawFixture(invalid, "version")
    let original = try Data(contentsOf: url)
    try expectThrows { _ = try PocketFile.load(from: url) }
    try expectThrows { try PocketFile.save(.blank, to: url) }
    try expect(try Data(contentsOf: url) == original)
    try expectThrows { try PocketFile.save(invalid, to: fixtureURL("invalid-save")) }
    try expect(!FileManager.default.fileExists(atPath: fixtureURL("invalid-save").path))
}

test("IDs must be globally unique within and across both collections") {
    let id = UUID()
    let value = CommonValue(id: id, label: "", value: "")
    let card = AnswerCard(id: id, question: "", answer: "", tags: "")
    let invalids = [
        PocketDocument(commonValues: [value, value], cards: []),
        PocketDocument(commonValues: [], cards: [card, card]),
        PocketDocument(commonValues: [value], cards: [card])
    ]
    for (index, invalid) in invalids.enumerated() {
        let url = try rawFixture(invalid, "duplicate-\(index)")
        try expectThrows { _ = try PocketFile.load(from: url) }
        try expectThrows { try PocketFile.save(invalid, to: fixtureURL("duplicate-save-\(index)")) }
    }
}

test("record count and individual UTF8 field sizes are bounded") {
    let crowded = PocketDocument(commonValues: (0..<10_001).map { _ in CommonValue(label: "", value: "") }, cards: [])
    let hugeText = String(repeating: "é", count: 524_289)
    let huge = PocketDocument(commonValues: [], cards: [AnswerCard(question: "", answer: hugeText, tags: "")])
    for (index, invalid) in [crowded, huge].enumerated() {
        let url = try rawFixture(invalid, "bounded-\(index)")
        try expectThrows { _ = try PocketFile.load(from: url) }
        try expectThrows { try PocketFile.save(invalid, to: fixtureURL("bounded-save-\(index)")) }
    }
}

test("total encoded file size is bounded on load and save") {
    let text = String(repeating: "a", count: 1_000_000)
    let huge = PocketDocument(commonValues: [], cards: (0..<11).map { _ in AnswerCard(question: "", answer: text, tags: "") })
    let url = try rawFixture(huge, "large-file")
    try expectThrows { _ = try PocketFile.load(from: url) }
    try expectThrows { try PocketFile.save(huge, to: fixtureURL("large-save")) }
}

test("failed validation preserves an existing valid file") {
    let url = fixtureURL("preserve")
    let document = PocketDocument.blank
    try PocketFile.save(document, to: url)
    let original = try Data(contentsOf: url)
    var invalid = document
    invalid.version = -1
    try expectThrows { try PocketFile.save(invalid, to: url) }
    try expect(try Data(contentsOf: url) == original)
    try expect(try PocketFile.load(from: url) == document)
}

test("symbolic link files and destination directories are rejected without touching targets") {
    let target = fixtureURL("link-target")
    try PocketFile.save(.blank, to: target)
    let original = try Data(contentsOf: target)
    let link = testRoot.appendingPathComponent("linked.json")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
    try expectThrows { _ = try PocketFile.load(from: link) }
    try expectThrows { try PocketFile.save(.blank, to: link) }
    try expect(try Data(contentsOf: target) == original)
    let directoryLink = testRoot.appendingPathComponent("linked-directory")
    try FileManager.default.createSymbolicLink(at: directoryLink, withDestinationURL: target.deletingLastPathComponent())
    try expectThrows { try PocketFile.save(.blank, to: directoryLink.appendingPathComponent("other.json")) }
    try expect(!FileManager.default.fileExists(atPath: target.deletingLastPathComponent().appendingPathComponent("other.json").path))
}

test("malformed JSON schemas and UUIDs are rejected without mutation") {
    let id = UUID().uuidString
    let payloads = [
        "{}", "[]", "null", "{\"version\":1,\"commonValues\":[],\"cards\":null}",
        "{\"commonValues\":[],\"cards\":[]}",
        "{\"version\":1,\"commonValues\":[{\"id\":\"invalid\",\"label\":\"x\",\"value\":\"y\"}],\"cards\":[]}",
        "{\"version\":1,\"commonValues\":[],\"cards\":[{\"id\":\"\(id)\",\"question\":\"Q\",\"answer\":\"A\"}]}"
    ]
    for (index, payload) in payloads.enumerated() {
        let url = fixtureURL("schema-\(index)")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let original = Data(payload.utf8)
        try original.write(to: url)
        try expectThrows { _ = try PocketFile.load(from: url) }
        try expectThrows { try PocketFile.save(.blank, to: url) }
        try expect(try Data(contentsOf: url) == original)
    }
}

test("exact record and UTF8 field limits are accepted") {
    let records = PocketDocument(commonValues: (0..<10_000).map { _ in CommonValue(label: "", value: "") }, cards: [])
    let recordsURL = fixtureURL("record-limit")
    try PocketFile.save(records, to: recordsURL)
    try expect(try PocketFile.load(from: recordsURL) == records)
    let text = String(repeating: "é", count: 524_288)
    let fields = PocketDocument(commonValues: [CommonValue(label: text, value: text)], cards: [AnswerCard(question: text, answer: text, tags: text)])
    let fieldsURL = fixtureURL("field-limit")
    try PocketFile.save(fields, to: fieldsURL)
    try expect(try PocketFile.load(from: fieldsURL) == fields)
}

test("every text field and combined record limit is validated") {
    let text = String(repeating: "a", count: 1_048_577)
    let invalids = [
        PocketDocument(commonValues: [CommonValue(label: text, value: "")], cards: []),
        PocketDocument(commonValues: [CommonValue(label: "", value: text)], cards: []),
        PocketDocument(commonValues: [], cards: [AnswerCard(question: text, answer: "", tags: "")]),
        PocketDocument(commonValues: [], cards: [AnswerCard(question: "", answer: "", tags: text)]),
        PocketDocument(commonValues: (0..<5_001).map { _ in CommonValue(label: "", value: "") }, cards: (0..<5_000).map { _ in AnswerCard(question: "", answer: "", tags: "") })
    ]
    for (index, document) in invalids.enumerated() {
        let url = try rawFixture(document, "all-fields-\(index)")
        try expectThrows { _ = try PocketFile.load(from: url) }
        try expectThrows { try PocketFile.save(document, to: fixtureURL("all-fields-save-\(index)")) }
    }
}

test("replacement changes inode and tightens preexisting permissions") {
    let url = try rawFixture(.blank, "atomic")
    let inode = try FileManager.default.attributesOfItem(atPath: url.path)[.systemFileNumber] as! NSNumber
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.deletingLastPathComponent().path)
    try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
    try PocketFile.save(.blank, to: url)
    let newInode = try FileManager.default.attributesOfItem(atPath: url.path)[.systemFileNumber] as! NSNumber
    try expect(inode != newInode)
    try expect(try mode(url) == 0o600)
    try expect(try mode(url.deletingLastPathComponent()) == 0o700)
}

test("filesystem failures are surfaced without damaging directory targets") {
    let url = testRoot.appendingPathComponent("not-a-file", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    try expectThrows { _ = try PocketFile.load(from: url) }
    try expectThrows { try PocketFile.save(.blank, to: url) }
    try expect(try FileManager.default.contentsOfDirectory(atPath: url.path).isEmpty)
}

print("RESULT: \(passed) passed, \(failed) failed")
if failed > 0 { exit(1) }
