import AppKit
import Carbon
import SwiftUI

func runWheelIntegrationChecks() throws -> Int {
    let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["APPLYPOCKET_TEST_ROOT"] ?? NSHomeDirectory()+"/Library/Caches/Apply Pocket Tests").appendingPathComponent("wheel-integration-\(UUID())")
    defer { try? FileManager.default.removeItem(at: root) }
    let store = PocketStore(fileURL: root.appendingPathComponent("entries.json"))
    store.editLocked = false
    let value = store.document.commonValues[0].id
    store.updateValue(id: value, label: false, text: "https://example.test/wheel")
    let email = store.document.commonValues[1].id
    store.updateValue(id: email, label: false, text: "fixture@example.test")
    store.addCard(); let card = store.document.cards[0].id
    store.updateCard(id: card, field: 0, text: "Fixture question")
    store.updateCard(id: card, field: 1, text: "Exact answer\n\nAnother paragraph")
    store.editLocked = true
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let wheel = TextWheelController(store: store, pasteboard: board)
    defer { wheel.end() }
    var count = 0
    func check(_ condition: @autoclosure () -> Bool, _ name: String) { if !condition() { print("FAIL: \(name)"); fflush(stdout); exit(1) }; count += 1; print("PASS: \(name)") }
    func renderWheel(_ name: String) throws {
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        wheel.panel.contentView?.layoutSubtreeIfNeeded()
        if let folder = ProcessInfo.processInfo.environment["APPLYPOCKET_SNAPSHOT_DIR"], let view = wheel.panel.contentView, let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            view.cacheDisplay(in: view.bounds, to: bitmap)
            if let png = bitmap.representation(using: .png, properties: [:]) { try png.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name+".png")) }
        }
    }
    func controlClickWheel(angle: Double) {
        let radians = angle * Double.pi/180
        let point = NSPoint(x: 220+145*cos(radians),y: 220-145*sin(radians))
        for type in [NSEvent.EventType.rightMouseDown, .rightMouseUp] {
            let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [.control,.option], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: wheel.panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: type == .rightMouseDown ? 1 : 0)!
            wheel.panel.sendEvent(event)
        }
        RunLoop.current.run(until: Date().addingTimeInterval(0.06))
    }
    func moveWheel(angle: Double, radius: Double = 145) {
        let radians = angle * Double.pi/180
        let point = NSPoint(x: 220+radius*cos(radians),y: 220-radius*sin(radians))
        let event = NSEvent.mouseEvent(with: .mouseMoved, location: point, modifierFlags: [.control,.option], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: wheel.panel.windowNumber, context: nil, eventNumber: 2, clickCount: 0, pressure: 0)!
        wheel.panel.sendEvent(event)
        RunLoop.current.run(until: Date().addingTimeInterval(0.03))
    }
    let metrics = WheelGeometry(size: CGSize(width: 440,height: 440))
    for count in [3,6] {
        for index in 0..<count {
            let angles = metrics.angles(index: index,count: count)
            let radians = (angles.start+angles.end)/2 * Double.pi/180
            let shape = WheelSector(start: angles.start,end: angles.end).path(in: CGRect(x: 0,y: 0,width: 440,height: 440))
            let insideHub = CGPoint(x: metrics.center.x+(metrics.innerRadius-0.5)*cos(radians),y: metrics.center.y+(metrics.innerRadius-0.5)*sin(radians))
            let insideSector = CGPoint(x: metrics.center.x+(metrics.innerRadius+0.5)*cos(radians),y: metrics.center.y+(metrics.innerRadius+0.5)*sin(radians))
            check(!shape.contains(insideHub) && shape.contains(insideSector), "drawn sector \(index) of \(count) meets the hub on its exact circular edge")
            check(shape.contains(metrics.labelPoint(index: index,count: count)), "drawn sector and pointer selection agree for \(index) of \(count)")
        }
    }
    wheel.begin()
    check(wheel.panel.isVisible && wheel.state.section == nil, "holding shortcut opens the three-section wheel")
    check(wheel.panel.acceptsMouseMovedEvents, "nonactivating wheel receives pointer movement while another app is active")
    try renderWheel("WheelSections")
    check(wheel.panel.contentView?.trackingAreas.contains(where: { $0.options.contains(.activeAlways) && $0.options.contains(.mouseMoved) }) == true, "tracking stays active on a non-key floating wheel")
    moveWheel(angle: -30)
    check(wheel.state.hoveredID == "section-0", "native pointer motion highlights Values by its actual wedge")
    try renderWheel("WheelHoverValues")
    moveWheel(angle: 90)
    check(wheel.state.hoveredID == "section-1", "native pointer motion moves highlight from Values to Answers")
    try renderWheel("WheelHoverAnswers")
    moveWheel(angle: 210)
    check(wheel.state.hoveredID == "section-2", "native pointer motion moves highlight to Quick replies")
    try renderWheel("WheelHoverQuickReplies")
    moveWheel(angle: 0,radius: 0)
    check(wheel.state.hoveredID == nil, "moving onto the centre clears the outer highlight")
    moveWheel(angle: -90)
    check(wheel.state.hoveredID == nil, "divider gap does not highlight a rectangular neighbour")
    moveWheel(angle: -45,radius: 230)
    check(wheel.state.hoveredID == nil, "moving outside the ring clears highlight")
    controlClickWheel(angle: -30)
    check(wheel.state.section == .values, "native Control-held click opens the response circle")
    try renderWheel("WheelValues")
    moveWheel(angle: -60)
    check(wheel.state.hoveredID == value.uuidString, "response circle highlights the first saved value under the pointer")
    try renderWheel("WheelHoverSavedValue")
    moveWheel(angle: 0)
    check(wheel.state.hoveredID == email.uuidString, "response highlight moves to another populated value")
    try renderWheel("WheelHoverEmail")
    moveWheel(angle: 60)
    check(wheel.state.hoveredID == nil, "blank disabled values never receive a copy highlight")
    controlClickWheel(angle: -60)
    check(board.string(forType: .string) == "https://example.test/wheel" && !wheel.panel.isVisible, "wheel value click copies exact URL and dismisses")
    wheel.begin()
    check(!wheel.panel.isVisible, "held-key repeat does not reopen after a copy")
    wheel.end(); wheel.begin(); wheel.chooseSection(.answers); wheel.copyEntry(id: card.uuidString)
    check(board.string(forType: .string) == "Exact answer\n\nAnother paragraph", "wheel answer click preserves exact paragraphs while edit-locked")
    wheel.end(); wheel.begin(); wheel.chooseSection(.quickReplies)
    check(wheel.availableEntries.count == QuickReplies.values.count, "quick-reply circle makes every entry available")
    moveWheel(angle: -60)
    check(wheel.state.hoveredID == "quick-0", "quick-reply hover tracks the first page")
    wheel.state.page = 1
    moveWheel(angle: -30)
    check(wheel.state.hoveredID == "quick-6", "hover uses the paginated ring's actual segment count")
    moveWheel(angle: 90)
    check(wheel.state.hoveredID == "quick-7", "highlight follows motion within a later response page")
    wheel.end()
    check(!wheel.panel.isVisible && !wheel.isHeld, "releasing shortcut dismisses the wheel")
    let before = board.string(forType: .string)
    wheel.copyEntry(id: "quick-0")
    check(board.string(forType: .string) == before, "released wheel cannot copy a stale selection")
    wheel.begin(); store.vaultLocked = true
    check(!wheel.panel.isVisible && wheel.availableEntries.isEmpty, "vault locking dismisses wheel and removes all response access")
    wheel.end(); wheel.begin(); wheel.chooseSection(.values); wheel.copyEntry(id: value.uuidString)
    check(wheel.state.section == nil && board.string(forType: .string) == before, "locked vault cannot be bypassed through wheel sections or copy")
    wheel.end(); store.vaultLocked = false; wheel.begin(); store.authBusy = true
    check(!wheel.panel.isVisible && wheel.availableEntries.isEmpty, "authentication transition dismisses the wheel")
    store.authBusy = false
    wheel.end()
    let delegate = AppDelegate(); delegate.store = store; delegate.textWheel = wheel
    delegate.handleApplicationHotKey(2, kind: UInt32(kEventHotKeyPressed))
    check(wheel.panel.isVisible, "native global-shortcut pressed callback opens wheel")
    delegate.handleApplicationHotKey(2, kind: UInt32(kEventHotKeyReleased))
    check(!wheel.panel.isVisible && !wheel.isHeld, "native global-shortcut released callback dismisses wheel")
    let recorder = ShortcutRecorderButton(title: "Test recorder", target: nil, action: nil)
    var recorded: WheelShortcut?
    var lifecycle: [Bool] = []
    recorder.onCapture = { recorded = $0 }; recorder.onRecording = { lifecycle.append($0) }
    recorder.startRecording()
    let customEvent = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.control,.option], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil, characters: "k", charactersIgnoringModifiers: "k", isARepeat: false, keyCode: UInt16(kVK_ANSI_K))!
    recorder.receive(customEvent)
    check(recorded == WheelShortcut(keyCode: UInt32(kVK_ANSI_K), modifiers: UInt32(controlKey|optionKey), key: "K"), "native recorder captures the user's chosen key combination")
    check(lifecycle == [true,false] && !recorder.recording, "shortcut recording restores hotkey lifecycle after capture")
    recorder.startRecording()
    let cancel = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!
    recorder.receive(cancel)
    check(!recorder.recording && lifecycle == [true,false,true,false], "Escape cancels shortcut recording without capturing a new shortcut")
    return count
}
