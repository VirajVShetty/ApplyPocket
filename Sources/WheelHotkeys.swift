import AppKit
import Carbon

extension AppDelegate {
    func configureTextWheel(pasteboard: NSPasteboard = .general) {
        let wheel = TextWheelController(store: store, pasteboard: pasteboard)
        wheel.onOpenLibrary = { [weak self] section in
            guard let self = self else { return }
            if let section = section { self.store.section = section.rawValue }
            self.store.query = ""; self.store.settings = false
            if !self.panel.isVisible { self.togglePanel() }
            else { self.panel.orderFrontRegardless(); self.panel.makeKey() }
        }
        textWheel = wheel
        store.changeWheelShortcut = { [weak self] candidate in
            guard let self = self else { return }
            if self.store.wheelRecording { self.pendingWheelShortcut = candidate }
            else { self.registerTextWheelShortcut(candidate) }
        }
        store.wheelRecordingChanged = { [weak self] recording in self?.setWheelRecording(recording) }
        registerTextWheelShortcut(store.wheelShortcut)
    }
    func handleApplicationHotKey(_ id: UInt32, kind: UInt32) {
        if store.anyShortcutRecording {
            if kind == UInt32(kEventHotKeyReleased) { if id == 1 { panelHotKeyHeld = false }; heldFieldHotkeys.remove(id) }
            return
        }
        if id == 1 {
            if kind == UInt32(kEventHotKeyPressed), !panelHotKeyHeld { panelHotKeyHeld = true; togglePanel() }
            else if kind == UInt32(kEventHotKeyReleased) { panelHotKeyHeld = false }
        } else if id == 2 {
            if kind == UInt32(kEventHotKeyPressed), !store.wheelRecording { textWheel?.begin() }
            else if kind == UInt32(kEventHotKeyReleased) { textWheel?.end() }
        } else if id >= 100 { handleFieldHotKey(id, kind: kind) }
    }
    func setWheelRecording(_ recording: Bool) {
        guard !recording || store.fieldRecordingID == nil else { return }
        store.wheelRecording = recording
        textWheel?.end(); panelHotKeyHeld = false
        if recording {
            unregisterFieldShortcuts()
            pendingWheelShortcut = nil
            if let key = hotKey { UnregisterEventHotKey(key); hotKey = nil }
            if let key = wheelHotKey { UnregisterEventHotKey(key); wheelHotKey = nil }
            store.wheelShortcutStatus = "Press a combination with Control, Option or Command. Escape cancels."
        } else {
            registerShortcut()
            let candidate = pendingWheelShortcut ?? store.wheelShortcut
            pendingWheelShortcut = nil
            registerTextWheelShortcut(candidate)
            if wheelHotKey == nil, candidate != store.wheelShortcut {
                let failure = store.wheelShortcutStatus
                registerTextWheelShortcut(store.wheelShortcut)
                store.wheelShortcutStatus = failure
            }
            restoreFieldShortcuts()
        }
    }
    func registerTextWheelShortcut(_ candidate: WheelShortcut) {
        guard !store.anyShortcutRecording else { return }
        guard candidate.isValid else { store.wheelShortcutStatus = "Choose a modifier plus a key; common Command-only editing shortcuts are reserved."; return }
        guard !store.fieldShortcuts.bindings.contains(where: { shortcutMatches($0.shortcut,candidate) }) else {
            store.wheelShortcutStatus = "That combination belongs to a field shortcut. Choose another or remove the field binding first."; return
        }
        if candidate == store.wheelShortcut, wheelHotKey != nil {
            store.wheelShortcutStatus = "Hold \(candidate.displayName), click a section, then click a response. Release to dismiss."
            return
        }
        var replacement: EventHotKeyRef?
        let result = RegisterEventHotKey(candidate.keyCode, candidate.modifiers, EventHotKeyID(signature: 0x4150504B,id: 2), GetApplicationEventTarget(), 0, &replacement)
        guard result == noErr, let replacement = replacement else {
            store.wheelShortcutStatus = "That combination is unavailable (\(result)). Your previous saved shortcut is unchanged. Choose another."
            return
        }
        if let old = wheelHotKey { UnregisterEventHotKey(old) }
        wheelHotKey = replacement
        store.wheelShortcut = candidate
        if !selfTest { candidate.save(to: defaults) }
        store.wheelShortcutStatus = "Hold \(candidate.displayName), click a section, then click a response. Release to dismiss."
    }
}
