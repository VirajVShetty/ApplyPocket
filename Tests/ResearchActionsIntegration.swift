import AppKit

func runResearchActionsIntegrationChecks() throws -> Int {
    let suite="local.applypocket.research-actions.\(UUID())"
    let preferences=UserDefaults(suiteName:suite)!
    let root=URL(fileURLWithPath:ProcessInfo.processInfo.environment["APPLYPOCKET_TEST_ROOT"] ?? NSHomeDirectory()+"/.hermes/cache/scratch").appendingPathComponent("research-actions-\(UUID())")
    defer { preferences.removePersistentDomain(forName:suite); try? FileManager.default.removeItem(at:root) }
    let board=NSPasteboard.withUniqueName();defer { board.releaseGlobally() }
    board.setString("Private clipboard must not be imported automatically",forType:.string)
    let store=PocketStore(fileURL:root.appendingPathComponent("entries.json"),preferences:preferences)
    let app=AppDelegate();app.store=store;app.configureWindows(pasteboard:board)
    defer { app.companyResearchController?.stop();app.quickCopyController?.stop();app.panel.close();app.bubble.close() }
    var checks=0
    func check(_ value:@autoclosure () -> Bool,_ name:String) { guard value() else { print("FAIL: \(name)");exit(1) };checks += 1;print("PASS: \(name)") }
    check(app.companyResearchController==nil,"research browser is lazy, not created on app startup")
    let menu=app.floatingButtonContextMenu()
    guard let item=menu.items.first(where:{$0.title=="Company research…"}) else { check(false,"bubble context menu offers company research");return checks }
    check(item.action == #selector(AppDelegate.openCompanyResearch) && item.target === app,"research menu targets this app instance")
    let before=board.changeCount
    check(NSApp.sendAction(item.action!,to:item.target,from:item),"native research menu action dispatches")
    check(app.companyResearchController?.panel.isVisible==true && app.bubble.isVisible,"research opens a floating window and recovers a hidden anchor")
    check(board.changeCount==before,"opening company research does not overwrite the clipboard")
    let controller=app.companyResearchController
    store.openCompanyResearch?()
    check(app.companyResearchController === controller,"library research button reuses the existing research window")
    if let folder=ProcessInfo.processInfo.environment["APPLYPOCKET_SNAPSHOT_DIR"],let research=controller {
        research.state.company="Microsoft" // Public fixture; no Search and no network request.
        try FileManager.default.createDirectory(atPath:folder,withIntermediateDirectories:true)
        for (name,size) in [("CompanyResearch",NSSize(width:760,height:640)),("CompanyResearchMinimum",NSSize(width:540,height:460))] {
            research.panel.setContentSize(size)
            RunLoop.current.run(until:Date().addingTimeInterval(0.15))
            if let view=research.panel.contentView,let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds) {
                view.layoutSubtreeIfNeeded();view.cacheDisplay(in:view.bounds,to:bitmap)
                if let png=bitmap.representation(using:.png,properties:[:]) { try png.write(to:URL(fileURLWithPath:folder).appendingPathComponent(name+".png")) }
            }
        }
    }
    app.hideFloatingControls()
    check(app.companyResearchController?.panel.isVisible==false,"Hide floating controls also closes company research")
    store.wheelRecording=true;app.openCompanyResearch()
    check(app.companyResearchController?.panel.isVisible==false,"shortcut recording cannot be interrupted by a stale research action")
    store.wheelRecording=false
    return checks
}
