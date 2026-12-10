import Foundation
import AppKit
import Carbon

@main
struct FieldShortcutModelTests {
    static var checks = 0
    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        checks += 1
        guard condition() else { fputs("FAIL: \(message)\n", stderr); exit(1) }
    }
    static let linkedIn = WheelShortcut(keyCode: UInt32(kVK_ANSI_L), modifiers: UInt32(controlKey | optionKey), key: "L")
    static let email = WheelShortcut(keyCode: UInt32(kVK_ANSI_E), modifiers: UInt32(controlKey | optionKey), key: "E")
    static func main() throws {
        expect(FieldShortcutPreferences().bindings.isEmpty, "no default bindings")
        expect(FieldShortcutPreferences.storageKey == "fieldShortcuts.v1", "versioned key")
        let binding = FieldShortcutBinding(itemID: "value:test", shortcut: linkedIn)
        expect(binding.id == binding.itemID, "binding identity is catalog identity")
        expect(linkedIn.hasSameKeys(as: WheelShortcut(keyCode: linkedIn.keyCode, modifiers: linkedIn.modifiers, key: "different")), "identity ignores display label")
        expect(!linkedIn.hasSameKeys(as: email), "different keycode differs")
        expect(!linkedIn.hasSameKeys(as: WheelShortcut(keyCode: linkedIn.keyCode, modifiers: UInt32(cmdKey), key: "L")), "different modifiers differ")
        try testPreferences()
        testSuggestions()
        print("PASS: \(checks) field-shortcut model checks")
    }

    static func testSuggestions() {
        let examples: [(String, Int, String)] = [
            ("LinkedIn", kVK_ANSI_L, "L"), ("My LINKEDIN profile", kVK_ANSI_L, "L"),
            ("Email", kVK_ANSI_E, "E"), ("Work e-mail address", kVK_ANSI_E, "E"),
            ("GitHub", kVK_ANSI_G, "G"), ("GitHub profile", kVK_ANSI_G, "G"),
            ("Portfolio", kVK_ANSI_P, "P"), ("Personal portfolio URL", kVK_ANSI_P, "P"),
            ("Full name", kVK_ANSI_N, "N"), ("  NAME  ", kVK_ANSI_N, "N"),
            ("Phone", kVK_ANSI_T, "T"), ("Mobile phone number", kVK_ANSI_T, "T")
        ]
        for (title, code, label) in examples {
            let entry = QuickCopyEntry(id: "value:test", title: title, payload: "private unrelated value", kind: .values)
            let suggestion = FieldShortcutSuggestions.suggestion(for: entry)
            expect(suggestion == WheelShortcut(keyCode: UInt32(code), modifiers: UInt32(controlKey | optionKey), key: label), "suggestion for \(title)")
            expect(suggestion?.isValid == true, "suggested combo is valid")
        }
        for kind in QuickCopyKind.allCases {
            let unknown = QuickCopyEntry(id: "test", title: "Other", payload: "LinkedIn email phone", kind: kind)
            expect(FieldShortcutSuggestions.suggestion(for: unknown) == nil, "payload never drives suggestion")
        }
        for kind in [QuickCopyKind.answers, .quickReplies] {
            expect(FieldShortcutSuggestions.suggestion(for: QuickCopyEntry(id: "test", title: "LinkedIn", payload: "", kind: kind)) == nil, "suggest only common-value fields")
        }
        expect(FieldShortcutPreferences().bindings.isEmpty, "suggestions never assign defaults")
    }

    static func testPreferences() throws {
        let suite = "FieldShortcutModelTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        expect(FieldShortcutPreferences.load(from: defaults).bindings.isEmpty, "missing storage is empty")
        var preferences = FieldShortcutPreferences()
        preferences.assign(itemID: "value:one", shortcut: linkedIn)
        preferences.assign(itemID: "answer:two", shortcut: email)
        preferences.assign(itemID: "value:one", shortcut: email)
        expect(preferences.bindings.map(\.itemID) == ["value:one", "answer:two"], "assign replaces only target and preserves order even on key conflict")
        expect(preferences.bindings.allSatisfy { $0.shortcut == email }, "assign never silently deletes another item's conflict")
        preferences.assign(itemID: "value:one", shortcut: linkedIn)
        preferences.assign(itemID: "reply:three", shortcut: WheelShortcut(keyCode: UInt32(kVK_ANSI_T), modifiers: UInt32(controlKey | optionKey), key: "T"))
        preferences.save(to: defaults)
        expect(FieldShortcutPreferences.load(from: defaults) == preferences, "all catalog ID kinds roundtrip")
        let data = defaults.data(forKey: FieldShortcutPreferences.storageKey)!
        let object = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        expect(Set(object.keys) == ["bindings"], "only bindings stored")
        for binding in object["bindings"] as! [[String: Any]] {
            expect(Set(binding.keys) == ["itemID", "shortcut"], "no title or payload persisted")
            expect(Set((binding["shortcut"] as! [String: Any]).keys) == ["keyCode", "modifiers", "key"], "only key metadata persisted")
        }
        preferences.remove(itemID: "answer:two")
        preferences.remove(itemID: "absent")
        expect(preferences.bindings.map(\.itemID) == ["value:one", "reply:three"], "remove targets only exact ID")
        let invalids = [
            WheelShortcut(keyCode: 128, modifiers: UInt32(controlKey), key: "L"),
            WheelShortcut(keyCode: 0, modifiers: 0, key: "A"),
            WheelShortcut(keyCode: 0, modifiers: UInt32(shiftKey), key: "A"),
            WheelShortcut(keyCode: 0, modifiers: UInt32(controlKey) | 1, key: "A"),
            WheelShortcut(keyCode: 0, modifiers: UInt32(controlKey), key: ""),
            WheelShortcut(keyCode: 0, modifiers: UInt32(controlKey), key: String(repeating: "A", count: 13)),
            WheelShortcut(keyCode: UInt32(kVK_ANSI_C), modifiers: UInt32(cmdKey), key: "C")
        ]
        var raw = FieldShortcutPreferences(bindings: invalids.enumerated().map { FieldShortcutBinding(itemID: "invalid:\($0.offset)", shortcut: $0.element) })
        raw.bindings += [FieldShortcutBinding(itemID: "first", shortcut: linkedIn),
                         FieldShortcutBinding(itemID: "first", shortcut: email),
                         FieldShortcutBinding(itemID: "same-keys", shortcut: WheelShortcut(keyCode: linkedIn.keyCode, modifiers: linkedIn.modifiers, key: "alias")),
                         FieldShortcutBinding(itemID: "last", shortcut: email)]
        defaults.set(try JSONEncoder().encode(raw), forKey: FieldShortcutPreferences.storageKey)
        expect(FieldShortcutPreferences.load(from: defaults).bindings.map(\.itemID) == ["first", "last"], "load filters invalid combos and both duplicate types preserving first valid order")
        for junk in ["not JSON", "{}", "[]", "{\"bindings\":null}", "{\"bindings\":[{\"itemID\":\"x\"}]}"] {
            defaults.set(Data(junk.utf8), forKey: FieldShortcutPreferences.storageKey)
            expect(FieldShortcutPreferences.load(from: defaults).bindings.isEmpty, "junk safely loads empty")
        }
        defaults.set("wrong storage type", forKey: FieldShortcutPreferences.storageKey)
        expect(FieldShortcutPreferences.load(from: defaults).bindings.isEmpty, "non-data storage safely loads empty")
    }
}
