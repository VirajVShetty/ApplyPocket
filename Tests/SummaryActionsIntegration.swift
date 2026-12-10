import AppKit

func runSummaryActionsIntegrationChecks() throws -> Int {
    let suite="local.applypocket.summary-actions.\(UUID())"
    let preferences=UserDefaults(suiteName:suite)!
    let root=URL(fileURLWithPath:ProcessInfo.processInfo.environment["APPLYPOCKET_TEST_ROOT"] ?? NSHomeDirectory()+"/.hermes/cache/scratch").appendingPathComponent("summary-actions-\(UUID())")
    defer { preferences.removePersistentDomain(forName:suite);try? FileManager.default.removeItem(at:root) }
    let board=NSPasteboard.withUniqueName();defer { board.releaseGlobally() }
    board.setString("Private text must not be acquired automatically",forType:.string)
    let store=PocketStore(fileURL:root.appendingPathComponent("entries.json"),preferences:preferences)
    let app=AppDelegate();app.store=store;app.configureWindows(pasteboard:board)
    defer { app.questionSummaryController?.stop();app.quickCopyController?.stop();app.panel.close();app.bubble.close() }
    var count=0
    func check(_ value:@autoclosure () -> Bool,_ name:String) { guard value() else { print("FAIL: \(name)");exit(1) };count += 1;print("PASS: \(name)") }
    check(!store.questionSummaryEnabled && app.questionSummaryController==nil,"question summary starts off without allocating or reading inputs")
    guard let item=app.floatingButtonContextMenu().items.first(where:{$0.title=="Turn question summary on"}) else { check(false,"bubble offers question summary toggle");return count }
    check(NSApp.sendAction(item.action!,to:item.target,from:item),"native summary toggle dispatches")
    check(store.questionSummaryEnabled && app.questionSummaryController?.panel.isVisible==true,"summary toggle opens independent floating overlay")
    let original=app.questionSummaryController
    store.setQuestionSummary?(true)
    check(app.questionSummaryController === original,"enabling summary reuses its controller")
    check(board.string(forType:.string)=="Private text must not be acquired automatically","enabling summary never writes the clipboard")
    app.questionSummaryController?.hide()
    check(!store.questionSummaryEnabled,"closing the overlay updates the app's on/off state")
    store.setQuestionSummary?(true);app.hideFloatingControls()
    check(!store.questionSummaryEnabled && app.questionSummaryController?.panel.isVisible==false,"Hide floating controls also disables and clears summary overlay")
    store.wheelRecording=true;app.setQuestionSummaryEnabled(true)
    check(!store.questionSummaryEnabled,"shortcut recording blocks stale summary enable actions")
    store.wheelRecording=false
    return count
}
