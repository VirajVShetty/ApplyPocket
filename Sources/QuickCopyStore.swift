import AppKit

extension PocketStore {
    var quickCopyAvailable: Bool { !vaultLocked && !authBusy && !loadBlocked && !lockAfterAuth }
    var availableQuickCopyEntries: [QuickCopyEntry] {
        guard quickCopyAvailable else { return [] }
        return QuickCopyCatalog.entries(in: document)
    }
    var pinnedQuickCopyEntries: [QuickCopyEntry] {
        guard quickCopyAvailable else { return [] }
        return QuickCopyCatalog.orderedEntries(in: document, pinnedIDs: quickCopy.pinnedIDs)
    }
    func setQuickCopyPinned(_ id: String, _ pinned: Bool) {
        guard quickCopyAvailable else { return }
        if pinned && !availableQuickCopyEntries.contains(where: { $0.id == id }) { return }
        quickCopy.setPinned(id, pinned)
    }
    func moveQuickCopyPin(id: String, offset: Int) {
        guard quickCopyAvailable else { return }
        quickCopy.move(id: id, offset: offset)
    }
    @discardableResult
    func copyQuickCopyItem(id: String, pasteboard: NSPasteboard = .general) -> Bool {
        guard quickCopy.enabled, !quickCopy.collapsed, quickCopyAvailable, !anyShortcutRecording, quickCopy.pinnedIDs.contains(id),
              let entry = availableQuickCopyEntries.first(where: { $0.id == id }), !entry.payload.isEmpty else { return false }
        // Resolve current text only at the deliberate click; never retain a payload in a callback.
        let before = pasteboard.changeCount
        copy(entry.payload, pasteboard: pasteboard)
        guard pasteboard.changeCount != before, pasteboard.string(forType: .string) == entry.payload else { return false }
        lastActivity = Date()
        return true
    }
}
