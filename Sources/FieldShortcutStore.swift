import AppKit

extension PocketStore {
    /// Field shortcuts are independent of the QC drawer's enabled/collapsed state.
    @discardableResult
    func copyFieldShortcut(itemID:String, pasteboard:NSPasteboard = .general) -> Bool {
        guard quickCopyAvailable, !anyShortcutRecording,
              fieldShortcuts.bindings.contains(where: { $0.itemID == itemID }),
              let entry=availableQuickCopyEntries.first(where: { $0.id == itemID }), !entry.payload.isEmpty else { return false }
        let previous=pasteboard.changeCount
        copy(entry.payload,pasteboard:pasteboard)
        guard pasteboard.changeCount != previous, pasteboard.string(forType:.string)==entry.payload else { return false }
        lastActivity=Date()
        return true
    }
}
