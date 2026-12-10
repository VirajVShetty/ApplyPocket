import AppKit
import Carbon

extension AppDelegate {
    func shortcutMatches(_ a:WheelShortcut,_ b:WheelShortcut) -> Bool { a.keyCode == b.keyCode && a.modifiers == b.modifiers }
    var reservedPanelShortcuts:[WheelShortcut] {
        [WheelShortcut(keyCode:UInt32(kVK_ANSI_J),modifiers:UInt32(controlKey|optionKey),key:"J"),
         WheelShortcut(keyCode:UInt32(kVK_ANSI_9),modifiers:UInt32(cmdKey|shiftKey),key:"9"),
         WheelShortcut(keyCode:UInt32(kVK_Space),modifiers:UInt32(controlKey|optionKey),key:"Space")]
    }
    func configureFieldShortcuts(pasteboard:NSPasteboard = .general) {
        fieldShortcutPasteboard=pasteboard
        if eventHandler == nil { registerShortcut() }
        store.requestFieldShortcut = { [weak self] item,candidate in
            guard let self=self else { return }
            if self.store.fieldRecordingID == item { self.pendingFieldShortcut=(item,candidate) }
            else { self.assignFieldShortcut(itemID:item,candidate:candidate) }
        }
        store.removeFieldShortcut = { [weak self] item in self?.removeFieldShortcutBinding(itemID:item) }
        store.fieldRecordingChanged = { [weak self] item in self?.setFieldRecording(itemID:item) }
        restoreFieldShortcuts()
    }
    func restoreFieldShortcuts() {
        guard !store.anyShortcutRecording else { return }
        for binding in store.fieldShortcuts.bindings where fieldHotkeys[binding.itemID] == nil {
            assignFieldShortcut(itemID:binding.itemID,candidate:binding.shortcut,persist:false)
        }
    }
    @discardableResult
    func assignFieldShortcut(itemID:String,candidate:WheelShortcut,persist:Bool = true,
                             registration:((WheelShortcut,UInt32)->(OSStatus,EventHotKeyRef?))? = nil) -> Bool {
        func reject(_ message:String) -> Bool { store.fieldShortcutErrors[itemID]=message; store.fieldShortcutsStatus=message; return false }
        guard !store.anyShortcutRecording else { return reject("Finish recording the current shortcut first.") }
        if persist {
            guard store.quickCopyAvailable, store.availableQuickCopyEntries.contains(where:{$0.id==itemID}) else { return reject("This item is unavailable. Unlock the library or choose another field.") }
        }
        guard candidate.isValid else { return reject("Use Control, Option or Command with a key; ordinary typing keys are not allowed.") }
        guard eventHandler != nil else { return reject("The keyboard handler is unavailable. Restart Apply Pocket and try again.") }
        guard !reservedPanelShortcuts.contains(where:{shortcutMatches($0,candidate)}) else { return reject("That combination is reserved for the panel toggle. Choose another.") }
        guard !shortcutMatches(candidate,store.wheelShortcut) else { return reject("That combination belongs to the radial wheel. Choose another.") }
        guard !store.fieldShortcuts.bindings.contains(where:{$0.itemID != itemID && shortcutMatches($0.shortcut,candidate)}) else { return reject("That combination is assigned to another field. Change or remove it first.") }
        if fieldHotkeys[itemID] != nil, let old=store.fieldShortcuts.bindings.first(where:{$0.itemID==itemID}), shortcutMatches(old.shortcut,candidate) {
            if persist { store.fieldShortcuts.assign(itemID:itemID,shortcut:candidate) }
            store.fieldShortcutErrors.removeValue(forKey:itemID); store.fieldShortcutsStatus="Shortcut saved."; return true
        }
        guard nextFieldHotkeyID < UInt32.max else { return reject("Restart Apply Pocket before adding another shortcut.") }
        let identifier=nextFieldHotkeyID; nextFieldHotkeyID += 1
        let result:OSStatus
        var replacement:EventHotKeyRef?
        if let registration=registration { (result,replacement)=registration(candidate,identifier) }
        else {
            result=RegisterEventHotKey(candidate.keyCode,candidate.modifiers,EventHotKeyID(signature:0x4150504B,id:identifier),GetApplicationEventTarget(),0,&replacement)
        }
        guard result == noErr, let reference=replacement else { return reject("macOS could not register that combination (\(result)). Your previous shortcut is unchanged.") }
        // Register the replacement first, so a failed edit never disables the existing binding.
        if let previous=fieldHotkeys[itemID] { UnregisterEventHotKey(previous) }
        let previousIDs=fieldHotkeyIDs.filter{$0.value==itemID}.map(\.key)
        for id in previousIDs { fieldHotkeyIDs.removeValue(forKey:id); heldFieldHotkeys.remove(id) }
        fieldHotkeys[itemID]=reference; fieldHotkeyIDs[identifier]=itemID
        if persist { store.fieldShortcuts.assign(itemID:itemID,shortcut:candidate) }
        store.fieldShortcutErrors.removeValue(forKey:itemID); store.fieldShortcutsStatus="Shortcut saved. Press it to copy; paste the text yourself."
        return true
    }
    func removeFieldShortcutBinding(itemID:String) {
        guard store.quickCopyAvailable, !store.anyShortcutRecording else { return }
        if let reference=fieldHotkeys.removeValue(forKey:itemID) { UnregisterEventHotKey(reference) }
        let identifiers=fieldHotkeyIDs.filter{$0.value==itemID}.map(\.key)
        for id in identifiers { fieldHotkeyIDs.removeValue(forKey:id); heldFieldHotkeys.remove(id) }
        store.fieldShortcuts.remove(itemID:itemID)
        store.fieldShortcutErrors.removeValue(forKey:itemID); store.fieldShortcutsStatus="Shortcut removed."
    }
    func unregisterFieldShortcuts() {
        for reference in fieldHotkeys.values { UnregisterEventHotKey(reference) }
        fieldHotkeys.removeAll(); fieldHotkeyIDs.removeAll(); heldFieldHotkeys.removeAll()
    }
    func handleFieldHotKey(_ id:UInt32,kind:UInt32) {
        if kind == UInt32(kEventHotKeyReleased) { heldFieldHotkeys.remove(id); return }
        guard kind == UInt32(kEventHotKeyPressed), !store.anyShortcutRecording,
              let item=fieldHotkeyIDs[id], fieldHotkeys[item] != nil, !heldFieldHotkeys.contains(id) else { return }
        heldFieldHotkeys.insert(id)
        store.copyFieldShortcut(itemID:item,pasteboard:fieldShortcutPasteboard)
    }
    func setFieldRecording(itemID:String?) {
        if let item=itemID {
            guard !store.wheelRecording, store.quickCopyAvailable else { return }
            pendingFieldShortcut=nil; store.fieldRecordingID=item
            panelHotKeyHeld=false; textWheel?.end()
            if let key=hotKey { UnregisterEventHotKey(key); hotKey=nil }
            if let key=wheelHotKey { UnregisterEventHotKey(key); wheelHotKey=nil }
            unregisterFieldShortcuts()
            store.fieldShortcutsStatus="Press a combination, or Escape to cancel."
        } else {
            guard store.fieldRecordingID != nil else { return }
            store.fieldRecordingID=nil
            let pending=pendingFieldShortcut; pendingFieldShortcut=nil
            registerShortcut(); registerTextWheelShortcut(store.wheelShortcut); restoreFieldShortcuts()
            if let (item,candidate)=pending { assignFieldShortcut(itemID:item,candidate:candidate) }
            else { store.fieldShortcutsStatus="Recording cancelled. Existing shortcuts are unchanged." }
        }
    }
}
