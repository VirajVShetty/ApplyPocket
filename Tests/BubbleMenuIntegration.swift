import AppKit

func runBubbleMenuIntegrationChecks() throws -> Int {
    let suite="local.applypocket.bubble-menu-tests.\(UUID())"
    let preferences=UserDefaults(suiteName:suite)!
    let root=URL(fileURLWithPath:ProcessInfo.processInfo.environment["APPLYPOCKET_TEST_ROOT"] ?? NSHomeDirectory()+"/.hermes/cache/scratch").appendingPathComponent("bubble-menu-\(UUID())")
    defer { preferences.removePersistentDomain(forName:suite); try? FileManager.default.removeItem(at:root) }
    let board=NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let store=PocketStore(fileURL:root.appendingPathComponent("entries.json"),preferences:preferences)
    store.quickCopy.enabled=true
    store.setQuickCopyPinned("reply:N/A",true)
    let app=AppDelegate(); app.store=store; app.configureWindows(pasteboard:board)
    defer { app.quickCopyController?.stop(); app.textWheel?.end(); app.panel.close(); app.bubble.close() }
    app.bubble.orderFrontRegardless(); app.quickCopyController?.refresh(); app.openSettings()
    func drain() { RunLoop.current.run(until:Date().addingTimeInterval(0.08)) }
    func menu() -> NSMenu? {
        let event=NSEvent.mouseEvent(with:.rightMouseDown,location:NSPoint(x:28,y:28),modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:app.bubble.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
        return app.bubble.contentView?.menu(for:event)
    }
    var count=0
    func check(_ condition:@autoclosure () -> Bool,_ name:String) { guard condition() else { print("FAIL: \(name)"); exit(1) }; count += 1; print("PASS: \(name)") }
    drain()
    guard let context=menu(),let hide=context.items.first(where:{$0.title=="Hide floating button"}),let quit=context.items.first(where:{$0.title=="Quit Apply Pocket"}),let collapse=context.items.first(where:{$0.title=="Collapse links"}) else { check(false,"right-click floating button offers hide, quit and collapse commands"); return count }
    check(hide.action == #selector(AppDelegate.hideFloatingControls) && hide.target === app,"right-click Hide command targets this app's floating controls")
    check(quit.action == #selector(AppDelegate.quitApp),"right-click menu has a separate Quit command without quitting during tests")
    let unchangedClipboard=board.changeCount
    check(NSApp.sendAction(collapse.action!,to:collapse.target,from:collapse),"native context-menu Collapse action is dispatched")
    drain()
    check(store.quickCopy.collapsed && board.changeCount==unchangedClipboard,"right-click collapse hides links without copying")
    check(menu()?.items.contains(where:{$0.title=="Expand links"})==true,"right-click menu changes to Expand after collapse")
    let pins=store.quickCopy.pinnedIDs
    let shortcut=store.wheelShortcut
    check(NSApp.sendAction(hide.action!,to:hide.target,from:hide),"native context-menu Hide action is dispatched")
    check(!app.bubble.isVisible && !app.panel.isVisible && app.quickCopyController?.panel.isVisible==false,"Hide closes floating button, links and open library panel")
    check(store.quickCopy.pinnedIDs==pins && store.wheelShortcut==shortcut && board.changeCount==unchangedClipboard,"hiding preserves entries, preferences and clipboard")
    let wheel=TextWheelController(store:store,pasteboard:board)
    app.textWheel=wheel
    wheel.begin(); wheel.chooseSection(.quickReplies); wheel.copyEntry(id:"quick-0"); wheel.end()
    check(board.string(forType:.string)=="N/A","radial copying stays available while floating controls are hidden")
    app.recoverBubble(); drain()
    check(app.bubble.isVisible && app.quickCopyController?.panel.isVisible==true && store.quickCopy.collapsed,"menu-bar recovery restores the floating button and remembered collapsed links")
    guard let expand=menu()?.items.first(where:{$0.title=="Expand links"}) else { check(false,"recovered floating button has Expand command");return count }
    _=NSApp.sendAction(expand.action!,to:expand.target,from:expand); drain()
    check(!store.quickCopy.collapsed && app.quickCopyController?.copyEntry(id:"reply:N/A")==true,"recovered context-menu Expand restores clickable links")
    store.quickCopy.enabled=false; drain()
    check(menu()?.items.contains(where:{$0.title=="Collapse links" || $0.title=="Expand links"})==false,"right-click menu omits link actions when quick-copy is disabled")
    store.authBusy=true
    app.hideFloatingControls()
    check(store.lockAfterAuth && !app.bubble.isVisible && !app.panel.isVisible,"hiding during authentication defers vault locking and closes the controls")
    store.authBusy=false; store.lockAfterAuth=false
    let secure=PocketStore(fileURL:root.appendingPathComponent("secure/entries.json"),preferences:preferences)
    let snapshot=secure.document
    let (envelope,session)=try PocketVault.create(snapshot,passphrase:"Synthetic floating-menu vault fixture only")
    try PocketVault.write(envelope,to:secure.vaultURL)
    secure.vaultEnabled=true; secure.vaultSession=session; secure.vaultEnvelope=envelope; secure.document=snapshot
    secure.quickCopy.enabled=true; secure.quickCopy.collapsed=false; secure.setQuickCopyPinned("reply:N/A",true)
    let secureApp=AppDelegate(); secureApp.store=secure; secureApp.configureWindows(pasteboard:board)
    defer { secureApp.quickCopyController?.stop(); secureApp.panel.close(); secureApp.bubble.close() }
    secureApp.bubble.orderFrontRegardless(); secureApp.quickCopyController?.refresh(); secureApp.openSettings(); drain()
    check(secureApp.quickCopyController!.copyEntry(id:"reply:N/A"),"encrypted menu fixture uses the protected explicit copy path")
    secureApp.quickCopyController!.toggleCollapsed()
    secureApp.hideFloatingControls()
    check(secure.vaultLocked && !secureApp.bubble.isVisible && !secureApp.panel.isVisible && secureApp.quickCopyController?.panel.isVisible==false && board.string(forType:.string)==nil,"Hide locks the encrypted vault, hides the collapsed header and clears owned clipboard text")
    let lockedCollapse=secure.quickCopy.collapsed
    secureApp.toggleQuickCopyCollapsed()
    check(secure.quickCopy.collapsed==lockedCollapse && secureApp.floatingButtonContextMenu().items.first(where:{$0.title=="Expand links"})?.isEnabled==false,"locked vault cannot expand links through a stale menu action")
    secure.vaultLocked=false; secure.vaultSession=session; secure.document=snapshot
    secureApp.recoverBubble(); secureApp.openSettings(); drain()
    let damaged=Data("synthetic damaged-vault fixture".utf8)
    try damaged.write(to:secure.vaultURL)
    secureApp.hideFloatingControls()
    check(!secure.vaultLocked && secureApp.panel.isVisible && secureApp.bubble.isVisible && !secure.error.isEmpty,"failed vault save leaves the library visible instead of silently hiding it unlocked")
    let afterHide=try Data(contentsOf:secure.vaultURL)
    check(afterHide==damaged,"failed Hide does not overwrite a damaged encrypted file")
    return count
}
