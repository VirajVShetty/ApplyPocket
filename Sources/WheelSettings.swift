import AppKit
import SwiftUI

struct WheelShortcutRecorder: NSViewRepresentable {
    let shortcut: WheelShortcut
    let onCapture: (WheelShortcut) -> Void
    let onRecording: (Bool) -> Void
    func makeNSView(context: Context) -> ShortcutRecorderButton {
        let button = ShortcutRecorderButton(title: shortcut.displayName, target: nil, action: nil)
        button.bezelStyle = .rounded; button.shortcut = shortcut
        button.onCapture = onCapture; button.onRecording = onRecording
        button.target = button; button.action = #selector(ShortcutRecorderButton.startRecording)
        button.setAccessibilityLabel("Record text wheel shortcut")
        return button
    }
    func updateNSView(_ view: ShortcutRecorderButton, context: Context) {
        view.isEnabled = context.environment.isEnabled
        view.shortcut = shortcut
        if !view.recording { view.title = "\(shortcut.displayName) · Change…" }
    }
}

final class ShortcutRecorderButton: NSButton {
    var shortcut = WheelShortcut.defaultShortcut
    var onCapture: ((WheelShortcut) -> Void)?
    var onRecording: ((Bool) -> Void)?
    private(set) var recording = false
    private var monitor: Any?
    override var acceptsFirstResponder: Bool { true }
    @objc func startRecording() {
        guard !recording else { return }
        recording = true; title = "Press a combination… (Esc cancels)"
        onRecording?(true)
        window?.makeKey(); window?.makeFirstResponder(self)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self, self.recording, event.window === self.window else { return event }
            self.receive(event); return nil
        }
    }
    func receive(_ event: NSEvent) {
        if event.keyCode == 53, event.modifierFlags.intersection([.command,.control,.option,.shift]).isEmpty { finish(nil); return }
        let candidate = WheelShortcut(event: event)
        guard candidate.isValid else { title = "Use Control, Option or Command + a key"; return }
        finish(candidate)
    }
    private func finish(_ candidate: WheelShortcut?) {
        guard recording else { return }
        recording = false
        if let monitor = monitor { NSEvent.removeMonitor(monitor) }; monitor = nil
        if let candidate = candidate { onCapture?(candidate) }
        onRecording?(false)
        title = "\(shortcut.displayName) · Change…"
    }
    override func keyDown(with event: NSEvent) { if recording { receive(event) } else { super.keyDown(with: event) } }
    override func resignFirstResponder() -> Bool { if recording { finish(nil) }; return super.resignFirstResponder() }
    override func viewWillMove(toWindow newWindow: NSWindow?) { if newWindow == nil && recording { finish(nil) }; super.viewWillMove(toWindow: newWindow) }
    deinit { if let monitor = monitor { NSEvent.removeMonitor(monitor) } }
}

struct WheelSettingsView: View {
    @ObservedObject var store: PocketStore
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            PocketSectionHeader("Hold-to-copy text wheel")
            WheelShortcutRecorder(shortcut: store.wheelShortcut, onCapture: { store.changeWheelShortcut?($0) }, onRecording: { store.wheelRecordingChanged?($0) }).frame(height: 30).disabled(store.fieldRecordingID != nil)
            Text("Hold your combination to open a circle near the pointer. Keep holding and click Values, Answers or Quick replies, then click an entry to copy. Release to close. Nothing is pasted for you.").font(.caption).foregroundStyle(.secondary)
            Text("Large libraries show six entries per page. Use the centre arrows while holding. A locked vault never shows its contents through the wheel.").font(.caption).foregroundStyle(.secondary)
            if !store.wheelShortcutStatus.isEmpty { Text(store.wheelShortcutStatus).font(.caption).foregroundStyle(.secondary) }
        }
    }
}
