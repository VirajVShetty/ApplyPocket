import AppKit
import Carbon

func runWheelModelChecks() -> Int {
    var checks = 0
    func check(_ condition: @autoclosure () -> Bool, _ label: String) {
        precondition(condition(), label); checks += 1; print("PASS: \(label)")
    }
    check(WheelShortcut.defaultShortcut.isValid, "default wheel shortcut is valid")
    check(!WheelShortcut(keyCode: 13, modifiers: 0, key: "W").isValid, "wheel shortcut cannot capture unmodified typing")
    check(!WheelShortcut(keyCode: 13, modifiers: UInt32(shiftKey), key: "W").isValid, "shift alone is not a global wheel shortcut")
    let custom = WheelShortcut(keyCode: UInt32(kVK_ANSI_K), modifiers: UInt32(controlKey | optionKey | shiftKey), key: "K")
    check(custom.isValid && custom.displayName.contains("K"), "custom combination has a readable label")
    let suite = "applypocket-wheel-tests-\(UUID())"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    custom.save(to: defaults)
    check(WheelShortcut.load(from: defaults) == custom, "custom wheel shortcut persists independently")
    var document = PocketDocument.blank
    document.commonValues[0].value = "https://example.test/my-profile"
    let values = WheelCatalog.entries(in: document, section: .values)
    check(values[0].payload == "https://example.test/my-profile" && values[1].payload.isEmpty, "value wheel preserves URLs and blank items")
    document.cards = (0..<15).map { AnswerCard(question: "Question \($0)", answer: "Paragraph \($0)\n\nSecond paragraph", tags: "test") }
    let answers = WheelCatalog.entries(in: document, section: .answers)
    check(answers[0].payload == "Paragraph 0\n\nSecond paragraph", "answer wheel copies only exact multiline answer")
    let pages = (0..<WheelCatalog.pageCount(for: answers)).flatMap { WheelCatalog.page(answers, index: $0) }
    check(pages.map(\.id) == answers.map(\.id), "wheel paging exposes every answer exactly once in saved order")
    check(WheelCatalog.entries(in: document, section: .quickReplies).map(\.payload) == QuickReplies.values, "wheel exposes all quick replies")
    check(WheelCatalog.page([], index: 0).isEmpty && WheelCatalog.pageCount(for: []) == 1, "empty library has a safe wheel page")
    return checks
}
