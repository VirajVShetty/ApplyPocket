import Foundation
import AppKit
import Carbon

struct FieldShortcutBinding: Codable, Equatable, Identifiable {
    let itemID: String
    var shortcut: WheelShortcut
    var id: String { itemID }
}

struct FieldShortcutPreferences: Codable, Equatable {
    var bindings: [FieldShortcutBinding] = []
    static let storageKey = "fieldShortcuts.v1"

    static func load(from defaults: UserDefaults) -> Self {
        guard let data = defaults.data(forKey: storageKey),
              var preferences = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        var seenIDs = Set<String>()
        var seenKeys = Set<String>()
        preferences.bindings = preferences.bindings.filter { binding in
            let keys = "\(binding.shortcut.keyCode):\(binding.shortcut.modifiers)"
            guard binding.shortcut.isValid, !seenIDs.contains(binding.itemID), !seenKeys.contains(keys) else { return false }
            seenIDs.insert(binding.itemID)
            seenKeys.insert(keys)
            return true
        }
        return preferences
    }

    func save(to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.storageKey)
    }

    /// Change only this item's binding; conflict resolution belongs to the caller.
    mutating func assign(itemID: String, shortcut: WheelShortcut) {
        if let index = bindings.firstIndex(where: { $0.itemID == itemID }) {
            bindings[index].shortcut = shortcut
        } else {
            bindings.append(FieldShortcutBinding(itemID: itemID, shortcut: shortcut))
        }
    }

    mutating func remove(itemID: String) {
        bindings.removeAll { $0.itemID == itemID }
    }
}

enum FieldShortcutSuggestions {
    /// Suggestions are local hints, never registered or persisted automatically.
    static func suggestion(for entry: QuickCopyEntry) -> WheelShortcut? {
        guard entry.kind == .values else { return nil }
        let title = entry.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let choices: [(labels: [String], code: Int, key: String)] = [
            (["linkedin", "linked in"], kVK_ANSI_L, "L"),
            (["email", "e-mail"], kVK_ANSI_E, "E"),
            (["github", "git hub"], kVK_ANSI_G, "G"),
            (["portfolio"], kVK_ANSI_P, "P"),
            (["full name", "name"], kVK_ANSI_N, "N"),
            (["phone", "telephone", "mobile"], kVK_ANSI_T, "T")
        ]
        // Prefer an exact common label before considering user-added qualifiers.
        guard let choice = choices.first(where: { $0.labels.contains(title) })
                ?? choices.first(where: { choice in choice.labels.contains(where: { title.contains($0) }) }) else { return nil }
        return WheelShortcut(keyCode: UInt32(choice.code), modifiers: UInt32(controlKey | optionKey), key: choice.key)
    }
}

extension WheelShortcut {
    /// Display labels may vary by keyboard layout; hardware keys define identity.
    func hasSameKeys(as other: WheelShortcut) -> Bool {
        keyCode == other.keyCode && modifiers == other.modifiers
    }
}
