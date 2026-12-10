import AppKit
import SwiftUI

func runQuickCopyIntegrationChecks() throws -> Int {
    let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["APPLYPOCKET_TEST_ROOT"] ?? NSHomeDirectory()+"/.hermes/cache/scratch").appendingPathComponent("quick-copy-\(UUID())")
    let suite = "local.applypocket.quick-copy-tests.\(UUID())"
    let defaults = UserDefaults(suiteName:suite)!
    defer { defaults.removePersistentDomain(forName:suite); try? FileManager.default.removeItem(at:root) }
    let store = PocketStore(fileURL:root.appendingPathComponent("entries.json"),preferences:defaults)
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    var count=0
    func check(_ condition:@autoclosure () -> Bool,_ name:String) { guard condition() else { print("FAIL: \(name)"); fflush(stdout); exit(1) }; count += 1; print("PASS: \(name)") }
    check(!store.quickCopy.enabled,"quick-copy list is off by default")
    let id = store.document.commonValues[0].id
    store.editLocked=false
    store.updateValue(id:id,label:true,text:"LinkedIn")
    store.updateValue(id:id,label:false,text:"https://example.test/profile?x=1%202#about")
    store.setQuickCopyPinned("value:\(id.uuidString)",true)
    store.quickCopy.enabled=true
    store.editLocked=true
    check(store.copyQuickCopyItem(id:"value:\(id.uuidString)",pasteboard:board),"pinned quick-copy button copies while editing is locked")
    check(board.string(forType:.string)=="https://example.test/profile?x=1%202#about","quick-copy preserves the exact saved URL")
    let reopened = PocketStore(fileURL:store.fileURL,preferences:defaults)
    check(reopened.quickCopy==store.quickCopy,"quick-copy visibility and pin order survive reopening")
    let screen = NSScreen.main?.visibleFrame ?? NSRect(x:0,y:0,width:1200,height:800)
    let anchor = NSPanel(contentRect:NSRect(x:screen.maxX-100,y:screen.midY,width:56,height:56),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    anchor.isReleasedWhenClosed=false
    anchor.contentView=BubbleView(frame:NSRect(x:0,y:0,width:56,height:56))
    anchor.orderFrontRegardless()
    let quick = QuickCopyController(store:store,anchor:anchor,pasteboard:board)
    defer { quick.stop(); anchor.close() }
    var layoutChanges=0
    quick.onLayoutChanged = { layoutChanges += 1 }
    quick.refresh(); quick.refresh()
    check(layoutChanges==0,"unchanged quick-copy refresh does not notify or reorder layout")
    RunLoop.current.run(until:Date().addingTimeInterval(0.15))
    check(quick.panel.isVisible && quick.panel.frame.maxY < anchor.frame.minY,"enabled quick-copy buttons appear below the floating button")
    check(!quick.panel.canBecomeKey && quick.panel.styleMask.contains(.nonactivatingPanel),"quick-copy clicks do not take keyboard focus from the browser")
    board.clearContents(); board.setString("untouched",forType:.string)
    let point=NSPoint(x:quick.panel.frame.width/2,y:quick.panel.frame.height-QuickCopyLayout.padding-QuickCopyLayout.headerHeight-QuickCopyLayout.spacing-QuickCopyLayout.rowHeight/2)
    for type in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
        let event=NSEvent.mouseEvent(with:type,location:point,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:quick.panel.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:type == .leftMouseDown ? 1 : 0)!
        quick.panel.sendEvent(event)
    }
    RunLoop.current.run(until:Date().addingTimeInterval(0.08))
    check(board.string(forType:.string)=="https://example.test/profile?x=1%202#about","native quick-copy row click writes the corresponding value")
    check(quick.state.copiedID=="value:\(id.uuidString)" && quick.panel.isVisible,"quick-copy confirms Copied without hiding the buttons")
    func drain(_ seconds:TimeInterval=0.08) { RunLoop.current.run(until:Date().addingTimeInterval(seconds)) }
    func snapshot(_ view:NSView,_ name:String) throws {
        guard let folder=ProcessInfo.processInfo.environment["APPLYPOCKET_SNAPSHOT_DIR"] else { return }
        try FileManager.default.createDirectory(atPath:folder,withIntermediateDirectories:true)
        view.layoutSubtreeIfNeeded()
        guard let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds) else { throw CocoaError(.fileWriteUnknown) }
        view.cacheDisplay(in:view.bounds,to:bitmap)
        guard let png=bitmap.representation(using:.png,properties:[:]) else { throw CocoaError(.fileWriteUnknown) }
        try png.write(to:URL(fileURLWithPath:folder).appendingPathComponent(name+".png"))
    }
    check(quick.panel.level == .floating && !quick.panel.hidesOnDeactivate,"quick-copy remains above normal windows when the browser is active")
    check(quick.panel.contentView?.acceptsFirstMouse(for:nil) == true,"quick-copy accepts the first click without requiring activation")
    drain(1.4)
    check(quick.state.copiedID == nil,"Copied confirmation clears automatically")
    check(layoutChanges==0,"Copied confirmation and its expiry do not trigger layout callbacks")
    do {
        let previousFieldRecordingID=store.fieldRecordingID
        let previousWheelRecording=store.wheelRecording
        defer { store.fieldRecordingID=previousFieldRecordingID; store.wheelRecording=previousWheelRecording }
        for fieldRecording in [true,false] {
            store.fieldRecordingID=fieldRecording ? "value:\(id.uuidString)" : nil
            store.wheelRecording = !fieldRecording
            drain()
            let recorder=fieldRecording ? "field" : "wheel"
            check(quick.panel.isVisible,"quick-copy stays visible during \(recorder) shortcut recording")
            board.clearContents(); board.setString("recorder isolation sentinel",forType:.string)
            let directChange=board.changeCount
            let directCopied=store.copyQuickCopyItem(id:"value:\(id.uuidString)",pasteboard:board)
            check(!directCopied && board.changeCount==directChange && board.string(forType:.string)=="recorder isolation sentinel","direct quick-copy rejects \(recorder) recording without changing the private clipboard")
            let controllerChange=board.changeCount
            let controllerCopied=quick.copyEntry(id:"value:\(id.uuidString)")
            check(!controllerCopied && board.changeCount==controllerChange && board.string(forType:.string)=="recorder isolation sentinel","visible quick-copy controller rejects \(recorder) recording without changing the private clipboard")
        }
    }
    anchor.setFrameOrigin(NSPoint(x:screen.maxX-220,y:screen.midY+60))
    drain()
    let expectedFrame=QuickCopyLayout.frame(anchor:anchor.frame,visibleFrame:screen,itemCount:1)
    check(quick.panel.frame == expectedFrame,"quick-copy list follows native floating-button movement")
    check(layoutChanges==1,"native quick-copy frame change notifies layout once")
    func clickHeader() {
        let point=NSPoint(x:quick.panel.frame.width/2,y:quick.panel.frame.height-QuickCopyLayout.padding-QuickCopyLayout.headerHeight/2)
        for type in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
            let event=NSEvent.mouseEvent(with:type,location:point,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:quick.panel.windowNumber,context:nil,eventNumber:4,clickCount:1,pressure:type == .leftMouseDown ? 1 : 0)!
            quick.panel.sendEvent(event)
        }
        drain()
    }
    let expandedHeight=quick.panel.frame.height
    let collapsePins=store.quickCopy.pinnedIDs
    let collapseClipboard=board.changeCount
    clickHeader()
    check(store.quickCopy.collapsed && quick.panel.isVisible && quick.panel.frame.height < expandedHeight,"native header click collapses links into a small visible handle")
    check(store.quickCopy.pinnedIDs==collapsePins && board.changeCount==collapseClipboard,"collapsing preserves selections without copying or clearing the clipboard")
    check(!quick.copyEntry(id:"value:\(id.uuidString)") && !store.copyQuickCopyItem(id:"value:\(id.uuidString)",pasteboard:board),"collapsed link rows reject stale copy actions")
    check(PocketStore(fileURL:store.fileURL,preferences:defaults).quickCopy.collapsed,"collapsed state survives reopening")
    try snapshot(quick.panel.contentView!,"QuickCopyCollapsed")
    clickHeader()
    check(!store.quickCopy.collapsed && quick.panel.frame.height==expandedHeight,"native header click expands the same pinned buttons again")
    store.quickCopy.enabled=false; drain(); quick.toggleCollapsed()
    check(!store.quickCopy.collapsed,"disabled quick-copy cannot change collapse state through a stale menu action")
    store.quickCopy.enabled=true; drain()
    store.editLocked=false
    let email=store.document.commonValues[1].id
    store.updateValue(id:email,label:true,text:"Email")
    store.updateValue(id:email,label:false,text:"fixture@example.test")
    store.addCard(); let answer=store.document.cards[0].id
    store.updateCard(id:answer,field:0,text:"Tell us about yourself")
    store.updateCard(id:answer,field:1,text:" First paragraph.\n\nSecond paragraph.\nFinal line. ")
    store.editLocked=true
    store.setQuickCopyPinned("value:\(email.uuidString)",true)
    store.setQuickCopyPinned("answer:\(answer.uuidString)",true)
    store.setQuickCopyPinned("reply:N/A",true)
    drain()
    try snapshot(quick.panel.contentView!,"QuickCopyList")
    quick.toggleCollapsed(); drain()
    try snapshot(quick.panel.contentView!,"QuickCopyCollapsedPreview")
    quick.toggleCollapsed(); drain()
    try snapshot(anchor.contentView!,"QuickCopyBubble")
    check(quick.copyEntry(id:"answer:\(answer.uuidString)"),"saved-answer quick-copy action is available while edit-locked")
    check(board.string(forType:.string)==" First paragraph.\n\nSecond paragraph.\nFinal line. ","quick-copy preserves answer spaces and paragraph breaks")
    drain()
    try snapshot(quick.panel.contentView!,"QuickCopyCopied")
    check(quick.copyEntry(id:"reply:N/A") && board.string(forType:.string)=="N/A","built-in quick replies can also be pinned and copied")
    let settingsBytes=String(data:defaults.data(forKey:QuickCopyPreferences.storageKey)!,encoding:.utf8)!
    check(!settingsBytes.contains("example.test") && !settingsBytes.contains("LinkedIn") && !settingsBytes.contains("Tell us") && !settingsBytes.contains("paragraph"),"quick-copy preferences persist IDs only, never private titles or values")
    let storedPins=store.quickCopy.pinnedIDs
    let beforeHide=layoutChanges
    store.quickCopy.enabled=false; drain()
    check(layoutChanges==beforeHide+1,"hiding quick-copy notifies layout once")
    quick.refresh()
    check(layoutChanges==beforeHide+1,"refreshing an already hidden list does not notify layout")
    let disabledBoardChange=board.changeCount
    check(!quick.panel.isVisible && !quick.copyEntry(id:"reply:N/A"),"turning quick-copy off hides it and rejects stale clicks")
    check(store.quickCopy.pinnedIDs==storedPins && board.changeCount==disabledBoardChange,"turning quick-copy off keeps selections and leaves clipboard unchanged")
    store.quickCopy.enabled=true; drain()
    check(quick.panel.isVisible,"turning quick-copy on restores the saved button list")
    check(layoutChanges==beforeHide+2,"showing quick-copy notifies layout once")
    store.vaultLocked=true
    check(!quick.panel.isVisible && store.pinnedQuickCopyEntries.isEmpty && quick.state.copiedID==nil,"vault lock immediately hides labels and clears quick-copy confirmation")
    let lockedChange=board.changeCount
    check(!store.copyQuickCopyItem(id:"reply:N/A",pasteboard:board) && !quick.copyEntry(id:"value:\(id.uuidString)") && board.changeCount==lockedChange,"locked vault refuses both direct and stale quick-copy requests")
    store.vaultLocked=false; drain()
    check(quick.panel.isVisible,"quick-copy restores after the vault is unlocked")
    store.authBusy=true
    check(!quick.panel.isVisible && store.availableQuickCopyEntries.isEmpty,"authentication hides quick-copy immediately")
    store.authBusy=false; drain()
    store.loadBlocked=true
    check(!quick.panel.isVisible && !store.copyQuickCopyItem(id:"reply:N/A",pasteboard:board),"damaged-library state hides and blocks quick-copy")
    store.loadBlocked=false; drain()
    store.lockAfterAuth=true; quick.refresh()
    check(!quick.panel.isVisible && !store.copyQuickCopyItem(id:"reply:N/A",pasteboard:board),"pending vault lock cannot expose quick-copy entries")
    store.lockAfterAuth=false; quick.refresh()
    let blank="value:\(store.document.commonValues[2].id.uuidString)"
    store.setQuickCopyPinned(blank,true); drain()
    let blankChange=board.changeCount
    check(!quick.copyEntry(id:blank) && board.changeCount==blankChange,"blank pinned values cannot clear or replace the clipboard")
    store.setQuickCopyPinned(blank,false)
    store.editLocked=false
    store.updateValue(id:id,label:false,text:"https://example.test/updated?value=exact%20url")
    store.editLocked=true
    check(quick.copyEntry(id:"value:\(id.uuidString)") && board.string(forType:.string)=="https://example.test/updated?value=exact%20url","quick-copy resolves fresh text at click time rather than a cached payload")
    let wheel=TextWheelController(store:store,pasteboard:board)
    wheel.begin(at:NSPoint(x:screen.midX,y:screen.midY)); wheel.chooseSection(.quickReplies); wheel.copyEntry(id:"quick-0"); wheel.end()
    check(board.string(forType:.string)=="N/A" && quick.panel.isVisible,"radial wheel still works while floating quick-copy is enabled")
    store.document.cards.removeAll(where: { $0.id==answer }); drain()
    let deletedChange=board.changeCount
    check(!quick.copyEntry(id:"answer:\(answer.uuidString)") && !store.pinnedQuickCopyEntries.contains(where: { $0.id=="answer:\(answer.uuidString)" }) && board.changeCount==deletedChange,"deleted answers disappear and stale quick-copy actions cannot copy them")
    let previousPins=store.quickCopy.pinnedIDs
    store.quickCopy.pinnedIDs=store.availableQuickCopyEntries.map(\.id); drain(0.15)
    func findScroll(_ view:NSView) -> NSScrollView? {
        if let scroll=view as? NSScrollView { return scroll }
        for child in view.subviews { if let scroll=findScroll(child) { return scroll } }
        return nil
    }
    guard let scroll=findScroll(quick.panel.contentView!),let documentView=scroll.documentView else { throw CocoaError(.featureUnsupported) }
    check(documentView.bounds.height > scroll.contentView.bounds.height && quick.panel.frame.height <= QuickCopyLayout.maxHeight,"long quick-copy lists stay compact and expose native scrolling")
    scroll.contentView.scroll(to:NSPoint(x:0,y:documentView.bounds.maxY-scroll.contentView.bounds.height))
    scroll.reflectScrolledClipView(scroll.contentView); drain(0.15)
    let bottomPoint=NSPoint(x:quick.panel.frame.width/2,y:QuickCopyLayout.padding+QuickCopyLayout.rowHeight/2)
    board.clearContents(); board.setString("scroll sentinel",forType:.string)
    for type in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
        let event=NSEvent.mouseEvent(with:type,location:bottomPoint,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:quick.panel.windowNumber,context:nil,eventNumber:3,clickCount:1,pressure:type == .leftMouseDown ? 1 : 0)!
        quick.panel.sendEvent(event)
    }
    drain()
    check(board.string(forType:.string)==QuickReplies.values.last,"last pinned item remains clickable after scrolling a long list")
    store.quickCopy.pinnedIDs=previousPins; drain()
    let app = AppDelegate()
    app.store = store
    app.configureWindows(pasteboard:board)
    defer { app.quickCopyController?.stop(); app.panel.close(); app.bubble.close() }
    check(app.quickCopyController != nil,"normal app window setup installs the quick-copy controller")
    // Exercise the actual app windows at the reviewed right-edge placement, not just layout math.
    store.quickCopy.pinnedIDs=["value:\(id.uuidString)","value:\(email.uuidString)","reply:N/A"]
    app.bubble.setFrameOrigin(NSPoint(x:screen.maxX-82,y:screen.midY))
    app.bubble.orderFrontRegardless(); app.quickCopyController?.refresh()
    app.openSettings(); drain()
    func checkSeparatePanels(_ name:String) {
        let list=app.quickCopyController!.panel
        check(app.panel.isVisible && list.isVisible && !app.panel.frame.intersects(list.frame),name)
        check(screen.contains(app.panel.frame) && screen.contains(list.frame),name+" stays on screen")
    }
    checkSeparatePanels("opening Settings with three pins leaves both native panels unobscured")
    store.quickCopy.enabled=false; drain()
    check(app.panel.isVisible && !app.quickCopyController!.panel.isVisible,"disabling quick-copy keeps Settings open")
    store.quickCopy.enabled=true; drain()
    checkSeparatePanels("enabling quick-copy while Settings is open separates both native panels")
    for x in [screen.minX+4,screen.midX-28,screen.maxX-60] {
        app.bubble.setFrameOrigin(NSPoint(x:x,y:screen.midY)); drain()
        app.panel.setFrame(NSRect(x:app.panel.frame.minX,y:app.panel.frame.minY,width:650,height:600),display:true)
        app.windowDidResize(Notification(name:NSWindow.didResizeNotification,object:app.panel))
        checkSeparatePanels("resizing Settings near screen x=\(x) preserves accessible quick-copy")
    }
    let unchangedBubble=app.bubble.frame
    app.quickCopyController!.panel.setFrameOrigin(NSPoint(x:screen.maxX+20,y:screen.midY))
    app.screenChanged(); drain()
    check(app.bubble.frame==unchangedBubble && app.quickCopyController!.panel.frame == QuickCopyLayout.frame(anchor:unchangedBubble,visibleFrame:screen,itemCount:3),"screen change reclamps quick-copy even when the bubble does not move")
    checkSeparatePanels("screen-change refresh preserves both native panels")
    let settings = NSHostingView(rootView:QuickCopySettingsView(store:store))
    check(settings.rootView.store === store,"quick-copy settings use the current library and preferences")
    store.settings=true; app.panel.orderFrontRegardless(); drain(0.15)
    try snapshot(app.panel.contentView!,"QuickCopySettings")
    var configured=0
    quick.onConfigure = { configured += 1 }
    store.quickCopy.pinnedIDs=[]; drain()
    let emptyChange=board.changeCount
    let setupPoint=NSPoint(x:quick.panel.frame.width/2,y:quick.panel.frame.height-QuickCopyLayout.padding-QuickCopyLayout.headerHeight-QuickCopyLayout.spacing-QuickCopyLayout.rowHeight/2)
    for type in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
        let event=NSEvent.mouseEvent(with:type,location:setupPoint,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:quick.panel.windowNumber,context:nil,eventNumber:2,clickCount:1,pressure:type == .leftMouseDown ? 1 : 0)!
        quick.panel.sendEvent(event)
    }
    drain()
    check(configured==1 && board.changeCount==emptyChange,"empty quick-copy list offers configuration instead of copying blank text")
    app.quickCopyController?.onConfigure?()
    check(app.panel.isVisible && store.settings,"Choose buttons opens the app settings")
    let secure=PocketStore(fileURL:root.appendingPathComponent("secure/entries.json"),preferences:defaults)
    let (envelope,session)=try PocketVault.create(store.document,passphrase:"Synthetic quick-copy vault fixture only")
    try PocketVault.write(envelope,to:secure.vaultURL)
    secure.vaultEnabled=true; secure.vaultSession=session; secure.vaultEnvelope=envelope
    secure.document=store.document
    secure.setQuickCopyPinned("reply:N/A",true); secure.quickCopy.enabled=true
    let secureQuick=QuickCopyController(store:secure,anchor:anchor,pasteboard:board)
    defer { secureQuick.stop() }
    secure.lastActivity=Date(timeIntervalSince1970:0)
    check(secureQuick.copyEntry(id:"reply:N/A") && secure.lastActivity.timeIntervalSince1970>0,"encrypted quick-copy uses the existing protected copy path and refreshes activity")
    secure.lockVault()
    check(secure.vaultLocked && !secureQuick.panel.isVisible && board.string(forType:.string)==nil,"real vault lock hides quick-copy and clears its still-owned private clipboard")
    check(!FileManager.default.fileExists(atPath:secure.fileURL.path),"encrypted quick-copy never creates a plaintext library")
    quick.stop(); store.notice("test refresh"); drain()
    check(!quick.panel.isVisible,"stopped quick-copy controller cannot reopen from a queued refresh")
    return count
}
