import AppKit
import Carbon
import SwiftUI

func runFieldShortcutIntegrationChecks() throws -> Int {
    let suite="local.applypocket.field-shortcut-tests.\(UUID())"
    let preferences=UserDefaults(suiteName:suite)!
    let root=URL(fileURLWithPath:ProcessInfo.processInfo.environment["APPLYPOCKET_TEST_ROOT"] ?? NSHomeDirectory()+"/.hermes/cache/scratch").appendingPathComponent("field-shortcuts-\(UUID())")
    defer { preferences.removePersistentDomain(forName:suite); try? FileManager.default.removeItem(at:root) }
    let store=PocketStore(fileURL:root.appendingPathComponent("entries.json"),preferences:preferences)
    let board=NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    store.editLocked=false
    let value=store.document.commonValues[0].id
    let email=store.document.commonValues[1].id
    store.updateValue(id:value,label:true,text:"LinkedIn")
    store.updateValue(id:value,label:false,text:"https://example.test/field?exact=a%20b#details")
    store.updateValue(id:email,label:true,text:"Email")
    store.updateValue(id:email,label:false,text:"fixture@example.test")
    store.editLocked=true
    let app=AppDelegate(); app.store=store; app.configureWindows(pasteboard:board)
    defer { app.unregisterFieldShortcuts(); app.textWheel?.end(); app.quickCopyController?.stop(); app.panel.close(); app.bubble.close(); if let ref=app.hotKey { UnregisterEventHotKey(ref) }; if let ref=app.wheelHotKey { UnregisterEventHotKey(ref) }; if let handler=app.eventHandler { RemoveEventHandler(handler) } }
    app.configureTextWheel(pasteboard:board)
    app.configureFieldShortcuts(pasteboard:board)
    let candidate=WheelShortcut(keyCode:UInt32(kVK_F18),modifiers:UInt32(controlKey|optionKey|shiftKey),key:"F18")
    let replacement=WheelShortcut(keyCode:UInt32(kVK_F19),modifiers:UInt32(controlKey|optionKey|shiftKey),key:"F19")
    let itemID="value:\(value.uuidString)"
    let emailID="value:\(email.uuidString)"
    var count=0
    func check(_ condition:@autoclosure () -> Bool,_ name:String) { guard condition() else { print("FAIL: \(name)");fflush(stdout);exit(1) };count += 1;print("PASS: \(name)") }
    func identifier() throws -> UInt32 { guard let id=app.fieldHotkeyIDs.first(where:{$0.value==itemID})?.key else { throw CocoaError(.featureUnsupported) };return id }
    func press(_ id:UInt32) { app.handleApplicationHotKey(id,kind:UInt32(kEventHotKeyPressed)) }
    func release(_ id:UInt32) { app.handleApplicationHotKey(id,kind:UInt32(kEventHotKeyReleased)) }
    func drain() { RunLoop.current.run(until:Date().addingTimeInterval(0.1)) }
    check(app.assignFieldShortcut(itemID:itemID,candidate:candidate),"field shortcut registers through the native Carbon API")
    let original=try identifier()
    press(original)
    check(board.string(forType:.string)=="https://example.test/field?exact=a%20b#details","global field-shortcut dispatch copies the exact saved value")
    let heldCount=board.changeCount
    press(original)
    check(board.changeCount==heldCount,"holding a field shortcut does not repeatedly overwrite the clipboard")
    release(original)
    let reopened=PocketStore(fileURL:store.fileURL,preferences:preferences)
    check(reopened.fieldShortcuts==store.fieldShortcuts,"field shortcut assignment survives reopening")
    let encoded=String(data:preferences.data(forKey:FieldShortcutPreferences.storageKey)!,encoding:.utf8)!
    check(!encoded.contains("example.test") && !encoded.contains("LinkedIn") && !encoded.contains("fixture@"),"shortcut preferences persist only IDs and key combinations, not saved text")
    let saved=store.fieldShortcuts
    check(!app.assignFieldShortcut(itemID:emailID,candidate:WheelShortcut(keyCode:candidate.keyCode,modifiers:candidate.modifiers,key:"Other label")) && store.fieldShortcuts==saved,"duplicate physical keys are rejected even if display labels differ")
    check(!app.assignFieldShortcut(itemID:emailID,candidate:store.wheelShortcut) && store.fieldShortcuts==saved,"field shortcuts cannot replace the radial shortcut")
    for reserved in app.reservedPanelShortcuts { check(!app.assignFieldShortcut(itemID:emailID,candidate:reserved),"panel-toggle combinations stay reserved") }
    check(!app.assignFieldShortcut(itemID:emailID,candidate:WheelShortcut(keyCode:UInt32(kVK_ANSI_L),modifiers:0,key:"L")),"field shortcuts cannot intercept ordinary typing")
    check(!app.assignFieldShortcut(itemID:"missing",candidate:replacement),"missing fields cannot acquire a new shortcut")
    check(!app.assignFieldShortcut(itemID:itemID,candidate:replacement,registration:{_,_ in (OSStatus(-50),nil)}) && store.fieldShortcuts==saved && app.fieldHotkeyIDs[original]==itemID,"injected OS registration failure preserves the prior assignment and live key")
    store.editLocked=false;store.updateValue(id:value,label:false,text:"Updated exactly\n\nSecond paragraph");store.editLocked=true
    press(original); release(original)
    check(board.string(forType:.string)=="Updated exactly\n\nSecond paragraph","field shortcuts resolve current text and preserve paragraphs at press time")
    store.quickCopy.enabled=false;store.quickCopy.collapsed=true
    app.hideFloatingControls()
    press(original);release(original)
    check(board.string(forType:.string)=="Updated exactly\n\nSecond paragraph" && !app.bubble.isVisible,"field shortcuts work with QC disabled, collapsed and floating button hidden")
    for state in ["vault","auth","blocked","pending"] {
        if state=="vault" { store.vaultLocked=true };if state=="auth" { store.authBusy=true };if state=="blocked" { store.loadBlocked=true };if state=="pending" { store.lockAfterAuth=true }
        let before=board.changeCount;press(original);release(original)
        check(board.changeCount==before,"field shortcut copy is blocked during \(state) state")
        store.vaultLocked=false;store.authBusy=false;store.loadBlocked=false;store.lockAfterAuth=false
    }
    let settings=FieldShortcutsView(store:store)
    check(settings.store === store,"field shortcut settings use the current library")
    let host=NSHostingView(rootView:FieldShortcutRecorder(store:store,itemID:itemID,title:"LinkedIn",shortcut:candidate,suggestion:nil).frame(width:180,height:40))
    app.panel.contentView=host;app.panel.orderFrontRegardless();app.panel.makeKey();drain()
    func findRecorder(_ view:NSView) -> ShortcutRecorderButton? { if let recorder=view as? ShortcutRecorderButton { return recorder };for child in view.subviews { if let recorder=findRecorder(child) { return recorder } };return nil }
    guard let recorder=findRecorder(host) else { throw CocoaError(.featureUnsupported) }
    let beforeRecording=board.changeCount
    recorder.startRecording()
    check(store.fieldRecordingID==itemID && app.fieldHotkeys.isEmpty && app.hotKey==nil && app.wheelHotKey==nil,"native field recorder suspends field, panel and wheel hotkeys")
    press(original)
    check(board.changeCount==beforeRecording,"stale hotkey callbacks cannot copy while a combination is being recorded")
    let capture=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[.control,.option,.shift],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:app.panel.windowNumber,context:nil,characters:"F19",charactersIgnoringModifiers:"F19",isARepeat:false,keyCode:UInt16(kVK_F19))!
    NSApp.sendEvent(capture);drain()
    check(!recorder.recording && !store.anyShortcutRecording && store.fieldShortcuts.bindings.first?.shortcut.hasSameKeys(as:replacement)==true,"native recording saves the user's combination and restores shortcut handling")
    check(board.changeCount==beforeRecording,"saving a field shortcut does not copy its value")
    let current=try identifier()
    check(current != original && app.fieldHotkeyIDs[original]==nil,"successful shortcut replacement removes the old active identifier")
    press(current);release(current)
    check(board.string(forType:.string)=="Updated exactly\n\nSecond paragraph","newly recorded shortcut dispatches through the live native registration")
    let afterCapture=store.fieldShortcuts
    recorder.startRecording()
    let cancel=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:app.panel.windowNumber,context:nil,characters:"\u{1b}",charactersIgnoringModifiers:"\u{1b}",isARepeat:false,keyCode:53)!
    NSApp.sendEvent(cancel);drain()
    check(!recorder.recording && !store.anyShortcutRecording && store.fieldShortcuts==afterCapture && app.fieldHotkeys[itemID] != nil,"Escape cancels recording and restores the existing native shortcut")
    let oldWheel=store.wheelShortcut
    app.registerTextWheelShortcut(replacement)
    check(store.wheelShortcut==oldWheel,"radial shortcut changes cannot steal a field's combination")
    app.setWheelRecording(true)
    check(app.fieldHotkeys.isEmpty && store.wheelRecording,"wheel recording also suspends field shortcuts")
    let recordingClipboard=board.changeCount;press(current)
    check(board.changeCount==recordingClipboard,"field callbacks cannot fire during wheel shortcut recording")
    app.setWheelRecording(false)
    check(app.fieldHotkeys[itemID] != nil && store.fieldShortcuts==afterCapture,"field shortcuts return after wheel recording ends")
    if let folder=ProcessInfo.processInfo.environment["APPLYPOCKET_SNAPSHOT_DIR"] {
        let previewPreferences=UserDefaults(suiteName:suite+".preview")!
        defer { previewPreferences.removePersistentDomain(forName:suite+".preview") }
        let preview=PocketStore(fileURL:root.appendingPathComponent("preview.json"),preferences:previewPreferences)
        preview.editLocked=false; let pid=preview.document.commonValues[0].id
        preview.updateValue(id:pid,label:true,text:"LinkedIn")
        preview.fieldShortcuts.assign(itemID:"value:\(pid.uuidString)",shortcut:WheelShortcut(keyCode:UInt32(kVK_ANSI_L),modifiers:UInt32(controlKey|optionKey),key:"L"))
        let window=NSPanel(contentRect:NSRect(x:0,y:0,width:360,height:310),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false
        let view=NSHostingView(rootView:FieldShortcutsView(store:preview).padding(16).frame(width:360,height:310,alignment:.topLeading))
        window.contentView=view;window.orderFrontRegardless();drain();view.layoutSubtreeIfNeeded()
        if let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds) { view.cacheDisplay(in:view.bounds,to:bitmap);if let png=bitmap.representation(using:.png,properties:[:]) {try png.write(to:URL(fileURLWithPath:folder).appendingPathComponent("FieldShortcuts.png"))} }
        window.close()
    }
    let finalID=try identifier()
    app.removeFieldShortcutBinding(itemID:itemID)
    let removedCount=board.changeCount;press(finalID);release(finalID)
    check(store.fieldShortcuts.bindings.isEmpty && app.fieldHotkeys[itemID]==nil && board.changeCount==removedCount,"removing a field shortcut unregisters it and rejects stale callbacks")
    return count
}
