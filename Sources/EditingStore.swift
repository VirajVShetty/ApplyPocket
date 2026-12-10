import AppKit

extension PocketStore {
    func updateValue(id: UUID, label: Bool, text: String) {
        guard !editsBlocked, let index = document.commonValues.firstIndex(where: { $0.id == id }) else { return }
        deferNextPersist = true; defer { deferNextPersist = false }
        if label { document.commonValues[index].label = text } else { document.commonValues[index].value = text }
    }
    func updateCard(id: UUID, field: Int, text: String) {
        guard !editsBlocked, let index = document.cards.firstIndex(where: { $0.id == id }) else { return }
        deferNextPersist = true; defer { deferNextPersist = false }
        if field == 0 { document.cards[index].question = text }
        else if field == 1 { document.cards[index].answer = text }
        else { document.cards[index].tags = text }
    }
    func moveCard(id: UUID, offset: Int) { guard !editsBlocked else { return }; document.moveCard(id: id, offset: offset) }
    func duplicateCard(id: UUID) { guard !editsBlocked else { return }; document.duplicateCard(id: id) }
    func deleteCard(id: UUID) { guard !editsBlocked else { return }; document.deleteCard(id: id) }
    // The clipboard is read only in direct response to a Paste button press.
    func clipboardText(_ board: NSPasteboard) -> String? { board.string(forType: .string) ?? board.string(forType: .URL) }
    func pasteValue(id: UUID, pasteboard: NSPasteboard = .general) {
        guard !editsBlocked else { return }
        guard let text = clipboardText(pasteboard) else { error = "The clipboard has no text or link to paste."; return }
        updateValue(id: id, label: false, text: text); notice("Pasted")
    }
    func pasteCard(id: UUID, field: Int, pasteboard: NSPasteboard = .general) {
        guard !editsBlocked else { return }
        guard let text = clipboardText(pasteboard) else { error = "The clipboard has no text or link to paste."; return }
        updateCard(id: id, field: field, text: text); notice("Pasted")
    }
}
