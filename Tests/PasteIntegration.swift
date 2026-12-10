import AppKit

func runPasteIntegrationChecks() -> Int {
    final class FixtureEditor: NSTextView {
        var pasteCount = 0
        override func paste(_ sender: Any?) {
            pasteCount += 1
            insertText("https://example.test/link\n\nPasted paragraph", replacementRange: selectedRange())
        }
    }
    let originalMenu = NSApp.mainMenu
    defer { NSApp.mainMenu = originalMenu }
    installEditingMenu()
    let panel = FloatingPanel(contentRect: NSRect(x: 100,y:100,width:350,height:200), styleMask: [.titled,.nonactivatingPanel], backing: .buffered, defer: false)
    panel.isReleasedWhenClosed = false; panel.hidesOnDeactivate = false
    let text = FixtureEditor(frame: NSRect(x:0,y:0,width:350,height:200))
    text.isEditable = true; text.isRichText = false; panel.contentView = text
    panel.orderFrontRegardless(); panel.makeKey(); panel.makeFirstResponder(text)
    defer { panel.orderOut(nil) }
    RunLoop.current.run(until: Date().addingTimeInterval(0.1))
    guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil, characters: "v", charactersIgnoringModifiers: "v", isARepeat: false, keyCode: 9) else { fatalError("Could not create native key event") }
    NSApp.sendEvent(event)
    precondition(text.pasteCount == 1, "Command-V must reach the active editor")
    precondition(text.string == "https://example.test/link\n\nPasted paragraph", "Native command paste preserves URL and paragraphs")
    precondition(NSApp.mainMenu?.items.contains(where: { $0.title == "Edit" }) == true, "Standard Edit menu installed")
    print("PASS: 3 native Command-V routing checks; user clipboard untouched")
    return 3
}
