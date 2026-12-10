import AppKit
import Carbon

struct WheelShortcut: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32
    var key: String
    static let defaultShortcut = WheelShortcut(keyCode: UInt32(kVK_ANSI_W), modifiers: UInt32(controlKey | optionKey), key: "W")
    var isValid: Bool {
        let permitted = UInt32(cmdKey | controlKey | optionKey | shiftKey)
        guard keyCode <= 127, !key.isEmpty, key.count <= 12, modifiers & ~permitted == 0,
              modifiers & UInt32(cmdKey | controlKey | optionKey) != 0 else { return false }
        // Do not take over everyday editing/close commands with Command alone.
        if modifiers == UInt32(cmdKey), [UInt32(kVK_ANSI_Q), UInt32(kVK_ANSI_W), UInt32(kVK_ANSI_C), UInt32(kVK_ANSI_V), UInt32(kVK_ANSI_X), UInt32(kVK_ANSI_A), UInt32(kVK_ANSI_Z)].contains(keyCode) { return false }
        return true
    }
    var displayName: String {
        var parts: [String] = []
        if modifiers & UInt32(controlKey) != 0 { parts.append("⌃") }
        if modifiers & UInt32(optionKey) != 0 { parts.append("⌥") }
        if modifiers & UInt32(shiftKey) != 0 { parts.append("⇧") }
        if modifiers & UInt32(cmdKey) != 0 { parts.append("⌘") }
        return parts.joined() + key.uppercased()
    }
    func save(to defaults: UserDefaults) { if isValid, let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: "wheelShortcut") } }
    static func load(from defaults: UserDefaults) -> WheelShortcut {
        guard let data = defaults.data(forKey: "wheelShortcut"), let shortcut = try? JSONDecoder().decode(WheelShortcut.self, from: data), shortcut.isValid else { return defaultShortcut }
        return shortcut
    }
    init(keyCode: UInt32, modifiers: UInt32, key: String) { self.keyCode = keyCode; self.modifiers = modifiers; self.key = key }
    init(event: NSEvent) {
        var carbon: UInt32 = 0
        if event.modifierFlags.contains(.command) { carbon |= UInt32(cmdKey) }
        if event.modifierFlags.contains(.control) { carbon |= UInt32(controlKey) }
        if event.modifierFlags.contains(.option) { carbon |= UInt32(optionKey) }
        if event.modifierFlags.contains(.shift) { carbon |= UInt32(shiftKey) }
        let special: [UInt16: String] = [49: "Space", 36: "Return", 48: "Tab", 51: "Delete", 53: "Esc", 123: "←", 124: "→", 125: "↓", 126: "↑"]
        let raw = event.charactersIgnoringModifiers ?? ""
        let label = special[event.keyCode] ?? (raw.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) } && !raw.isEmpty ? raw.uppercased() : "Key \(event.keyCode)")
        self.init(keyCode: UInt32(event.keyCode), modifiers: carbon, key: label)
    }
}

enum WheelSection: Int, CaseIterable {
    case values = 0, answers = 1, quickReplies = 2
    var title: String { switch self { case .values: return "Values"; case .answers: return "Answers"; case .quickReplies: return "Quick replies" } }
    var symbol: String { switch self { case .values: return "person.text.rectangle"; case .answers: return "text.bubble"; case .quickReplies: return "bolt" } }
}
struct WheelEntry: Identifiable, Equatable {
    let id: String
    let title: String
    let subtitle: String
    let payload: String
}
enum WheelCatalog {
    static let pageSize = 6
    static func entries(in document: PocketDocument, section: WheelSection) -> [WheelEntry] {
        switch section {
        case .values: return document.commonValues.map { WheelEntry(id: $0.id.uuidString, title: $0.label.isEmpty ? "Untitled value" : $0.label, subtitle: $0.value.isEmpty ? "No value yet" : $0.value, payload: $0.value) }
        case .answers: return document.cards.map { WheelEntry(id: $0.id.uuidString, title: $0.question.isEmpty ? "Untitled answer" : $0.question, subtitle: $0.tags.isEmpty ? $0.answer : $0.tags, payload: $0.answer) }
        case .quickReplies: return QuickReplies.values.enumerated().map { WheelEntry(id: "quick-\($0.offset)", title: $0.element, subtitle: "Quick reply", payload: $0.element) }
        }
    }
    static func pageCount(for entries: [WheelEntry]) -> Int { max(1, (entries.count + pageSize - 1) / pageSize) }
    static func page(_ entries: [WheelEntry], index: Int) -> [WheelEntry] {
        guard !entries.isEmpty else { return [] }
        let index = min(max(index, 0), pageCount(for: entries)-1)
        return Array(entries.dropFirst(index * pageSize).prefix(pageSize))
    }
}
