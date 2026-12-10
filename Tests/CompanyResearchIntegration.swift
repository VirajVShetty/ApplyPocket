import AppKit
import WebKit

func runCompanyResearchIntegrationChecks() throws -> Int {
    var count = 0
    func check(_ condition: @autoclosure () -> Bool, _ name: String) throws {
        guard condition() else { throw CompanyResearchIntegrationFailure(name: name) }
        count += 1; print("PASS: \(name)")
    }
    func waitUntil(_ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(10)
        while !condition() && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
    }
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    board.setString("Fixture & Partners, Inc.", forType: .string)
    var clipboardReads = 0
    var selectionReads = 0
    var urls: [URL] = []
    var selection: CompanyResearchSelection = .unavailable
    let fixtureLookup:CompanyResearchState.Lookup = { query,source,complete in
        complete(Result {
            let data:Data
            if source == .h1b { data=try JSONEncoder().encode([query.company]) }
            else { data=try JSONSerialization.data(withJSONObject:[["name":query.company]]) }
            return try CompanySourceLookup.parse(data:data,query:query,source:source)
        });return {}
    }
    let state = CompanyResearchState(clipboardReader: {
        clipboardReads += 1; return board.string(forType: .string)
    }, selectionReader: {
        selectionReads += 1; return selection
    }, loadURL: { urls.append($0) },lookup:fixtureLookup)
    try check(state.company.isEmpty && state.role.isEmpty && state.location.isEmpty, "research starts with blank review fields")
    try check(clipboardReads == 0 && selectionReads == 0 && urls.isEmpty, "initialization does not acquire inputs or request URLs")
    state.importClipboard()
    try check(clipboardReads == 1 && state.company == "Fixture & Partners, Inc." && urls.isEmpty, "explicit clipboard import only stages an editable company")
    state.company = "Edited Company"
    state.search()
    let reviewedURL = state.matches[0].url
    try check(urls.isEmpty && state.matches[0].title == "Edited Company","Find company resolves the reviewed name without loading a search page")
    state.openMatch(id:state.matches[0].id)
    try check(urls.count == 1 && urls[0] == reviewedURL,"explicit retrieved match opens its direct provider page")
    state.importSelection()
    try check(selectionReads == 1 && state.company == "Edited Company" && state.message.contains("clipboard"), "unavailable selection preserves company and explains fallback")
    selection = .accessibilityRequired
    state.importSelection()
    try check(state.message.contains("Accessibility") && urls.count == 1, "missing AX trust explains permission without searching")
    selection = .text("Selected, LLC")
    state.importSelection()
    try check(state.company == "Selected, LLC" && urls.count == 1, "explicit selected text stages company without a request")
    board.clearContents(); board.setString("Company\nFull job description", forType: .string)
    state.importClipboard()
    try check(state.company == "Selected, LLC" && !state.message.isEmpty, "invalid clipboard is rejected without guessed company extraction")
    state.company = "https://example.test"
    state.search()
    try check(urls.count == 1, "invalid editable company cannot request a search")
    state.company = "A&B + Partners"
    state.role = "Ignored role"
    state.location = "Ignored location"
    let readsBeforeDirect = (clipboardReads, selectionReads)
    state.openCompanyFilings()
    let filingURL = urls.last!
    let filingParts = URLComponents(url: filingURL, resolvingAgainstBaseURL: false)!
    try check(filingURL.host == "h1bdata.info" && filingParts.path == "/index.php" && filingParts.queryItems == [URLQueryItem(name: "em", value: "A&B + Partners")] && filingParts.percentEncodedQuery!.contains("%2B") && filingParts.percentEncodedQuery!.contains("%26"), "direct filings use canonical HTTPS company-only percent-encoded route")
    try check(state.message.contains("all roles") && clipboardReads == readsBeforeDirect.0 && selectionReads == readsBeforeDirect.1, "direct filings explain all roles without acquiring inputs")
    state.openOfficialDOL()
    try check(urls.last == CompanyResearchSource.officialDOLURL && clipboardReads == readsBeforeDirect.0 && selectionReads == readsBeforeDirect.1, "explicit official DOL action opens constant URL without input acquisition")
    let directCount = urls.count
    state.company = "https://invalid.test"
    state.openCompanyFilings()
    try check(urls.count == directCount, "direct filings validate reviewed company before requesting")
    let isolatedBrowserRequests = NSMutableArray()
    let isolatedBrowser = CompanyResearchBrowser(requestLoader: { _, request in isolatedBrowserRequests.add(request.url!.absoluteString) })
    try check(isolatedBrowser.webView == nil && isolatedBrowserRequests.count == 0, "browser allocates no webview or request before explicit load")
    for blocked in ["https://127.0.0.1:8443/admin", "https://localhost/", "https://10.0.0.1/", "https://172.16.0.1/", "https://192.168.1.1/", "https://[::1]/", "https://example.com/", "https://evil.dol.gov.example.com/", "https://dol.gov:8443/", "https://user@dol.gov/", "http://dol.gov:443/", "https://ftp.h1bdata.info/"] {
        isolatedBrowser.load(URL(string: blocked)!)
        try check(isolatedBrowserRequests.count == 0 && isolatedBrowser.webView == nil, "source boundary rejects before transport: \(blocked)")
    }
    isolatedBrowser.load(reviewedURL)
    waitUntil { isolatedBrowserRequests.count == 1 }
    let ephemeralView = isolatedBrowser.webView
    try check(isolatedBrowser.isActive && isolatedBrowserRequests.count == 1 && ephemeralView != nil && !ephemeralView!.configuration.websiteDataStore.isPersistent, "explicit browser load uses real ephemeral WKWebView with intercepted transport")
    isolatedBrowser.load(URL(string: "http://h1bdata.info/index.php?em=Fixture%20Company")!)
    waitUntil { isolatedBrowserRequests.count == 2 }
    try check(isolatedBrowserRequests.count == 2 && (isolatedBrowserRequests.lastObject as? String)?.hasPrefix("https://h1bdata.info/") == true, "legacy HTTP result links are upgraded to HTTPS before loading")
    isolatedBrowser.load(URL(string: "file:///private/fixture")!)
    try check(isolatedBrowserRequests.count == 2, "nonweb schemes cannot open files or external applications")
    try check(isolatedBrowser.completedNavigationCount == 0, "request dispatch alone is not a navigation completion")
    isolatedBrowser.webView(ephemeralView!, didFinish: nil)
    try check(isolatedBrowser.completedNavigationCount == 1, "didFinish is observable separately from request dispatch")
    isolatedBrowser.clear()
    try check(isolatedBrowser.completedNavigationCount == 0, "clear resets completion evidence")
    try check(isolatedBrowser.webView == nil && !isolatedBrowser.isActive && ephemeralView?.navigationDelegate == nil && ephemeralView?.uiDelegate == nil, "clear destroys browser reference and disables retained webview delegates")
    isolatedBrowser.webView(ephemeralView!, didFinish: nil)
    try check(!isolatedBrowser.isActive && isolatedBrowser.status.contains("cleared"), "late navigation completion cannot revive closed browser session")
    isolatedBrowser.load(reviewedURL)
    waitUntil { isolatedBrowserRequests.count == 3 }
    let reopenedStatus = isolatedBrowser.status
    isolatedBrowser.webView(ephemeralView!, didFinish: nil)
    isolatedBrowser.webView(ephemeralView!, didFailProvisionalNavigation: nil, withError: NSError(domain: "Old private page", code: 17))
    try check(isolatedBrowser.completedNavigationCount == 0 && isolatedBrowser.status == reopenedStatus, "old-session callbacks cannot repopulate a reopened browser")
    isolatedBrowser.clear()
    let anchor = NSPanel(contentRect: NSRect(x: 100, y: 100, width: 300, height: 100), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    defer { anchor.close() }
    var controllerURLs: [URL] = []
    var controllerReads = 0
    let controller = CompanyResearchController(anchor: anchor, pasteboard: board, selectionReader: { .unavailable }, clipboardReader: {
        controllerReads += 1; return board.string(forType: .string)
    }, loadURL: { controllerURLs.append($0) },lookup:fixtureLookup)
    defer { controller.stop() }
    let panel = controller.panel
    try check(panel.level == .floating && panel.styleMask.contains(.nonactivatingPanel) && panel.canBecomeKey && !panel.canBecomeMain, "research panel is floating, nonactivating and key-capable")
    try check(panel.collectionBehavior.contains(.canJoinAllSpaces) && panel.collectionBehavior.contains(.fullScreenAuxiliary) && !panel.hidesOnDeactivate && !panel.isReleasedWhenClosed, "panel persists across blur and supports Spaces/fullscreen auxiliary")
    controller.show(); controller.show()
    try check(panel.isVisible && controller.panel === panel && controllerReads == 0 && controllerURLs.isEmpty, "show reuses panel without clipboard reads or requests")
    if let screen = NSScreen.main {
        anchor.setFrameOrigin(NSPoint(x: screen.visibleFrame.midX, y: screen.visibleFrame.minY + 80))
        NotificationCenter.default.post(name: NSWindow.didMoveNotification, object: anchor)
        let expected = CompanyResearchController.placement(anchor: anchor.frame, size: panel.frame.size, visibleFrame: (anchor.screen ?? screen).visibleFrame)
        try check(panel.frame == expected, "anchor movement notification repositions the visible panel")
    }
    if let directory = ProcessInfo.processInfo.environment["APPLYPOCKET_RESEARCH_SNAPSHOT_DIR"], let content = panel.contentView {
        let folder = URL(fileURLWithPath: directory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, size) in [("research-default", NSSize(width: 760, height: 640)), ("research-minimum", NSSize(width: 540, height: 460))] {
            panel.setContentSize(size)
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            content.layoutSubtreeIfNeeded()
            guard let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds) else { throw CompanyResearchIntegrationFailure(name: "No own-view snapshot") }
            content.cacheDisplay(in: content.bounds, to: bitmap)
            guard let png = bitmap.representation(using: .png, properties: [:]) else { throw CompanyResearchIntegrationFailure(name: "No PNG snapshot") }
            try png.write(to: folder.appendingPathComponent(name + ".png"))
        }
    }
    controller.state.company = "Fixture Company"
    controller.state.source = .reportedCompensation
    try check(controllerURLs.isEmpty, "switching source tabs does not request until Search")
    controller.state.search()
    try check(controllerURLs.isEmpty && controller.state.matches.count == 1,"provider lookup shows selectable company links without a page request")
    controller.state.openMatch(id:controller.state.matches[0].id)
    try check(controllerURLs.count == 1 && controllerURLs[0].host == "6figr.com" && controller.browser.webView == nil,"selected salary match opens the salary provider without live test transport")
    panel.resignKey()
    try check(panel.isVisible, "losing focus does not hide panel")
    controller.state.role = "Private role"
    controller.state.location = "Private location"
    controller.state.company = "https://invalid.test"
    controller.state.search()
    controller.hide()
    try check(!panel.isVisible && controller.browser.webView == nil && !controller.browser.isActive, "hide stops and clears browser session")
    try check(controller.state.company.isEmpty && controller.state.role.isEmpty && controller.state.location.isEmpty && controller.state.source == .h1b && !controller.state.message.contains("URL"), "hide clears all inputs, selected source and validation errors")
    controller.show()
    try check(controller.state.company.isEmpty && controllerURLs.count == 1, "reopen starts blank and does not reload search")
    controller.state.company = "Private close input"
    panel.performClose(nil)
    try check(!panel.isVisible && !controller.browser.isActive && controller.state.company.isEmpty, "native close uses input and browser cleanup path")
    controller.show()
    controller.state.company = "Private direct-close input"
    panel.close()
    try check(controller.state.company.isEmpty && !panel.isVisible, "programmatic native close also clears review inputs")
    controller.state.company = "Private stop input"
    controller.stop()
    try check(controller.state.company.isEmpty && !panel.isVisible, "stop clears inputs even when already hidden")
    let bounds = NSRect(x: 0, y: 0, width: 1000, height: 800)
    let above = CompanyResearchController.placement(anchor: NSRect(x: 200, y: 100, width: 300, height: 120), size: NSSize(width: 600, height: 500), visibleFrame: bounds)
    try check(above.minY >= 228 && bounds.contains(above), "research positions above clipboard anchor when space permits")
    let fitted = CompanyResearchController.placement(anchor: NSRect(x: 950, y: 750, width: 50, height: 50), size: NSSize(width: 1200, height: 950), visibleFrame: bounds)
    try check(bounds.contains(fitted), "oversized or edge placement fits visible screen")
    let configuration = CompanyResearchBrowser.configuration()
    try check(!configuration.websiteDataStore.isPersistent, "embedded browser uses nonpersistent website data")
    try check(CompanyResearchSelectionReader.read(trusted: { false }, frontmostPID: { fatalError("must not access selection without trust") }) == .accessibilityRequired, "untrusted selected-text action never requests a prompt or reads AX")
    try check(CompanyResearchSelectionReader.read(trusted: { true }, frontmostPID: { nil }) == .unavailable, "missing frontmost other app uses selection fallback")
    return count
}
struct CompanyResearchIntegrationFailure: Error { let name: String }

#if COMPANY_RESEARCH_TEST_MAIN
@main struct CompanyResearchIntegrationMain {
    static func main() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        let count = try runCompanyResearchIntegrationChecks()
        print("Company research native checks: \(count) passed")
    }
}
#endif

// Explicit opt-in executable only. Never called by normal tests or app startup.
// Compile the two CompanyResearch sources + this file with
// -parse-as-library -D COMPANY_RESEARCH_LIVE_MAIN, link AppKit/SwiftUI/WebKit.
#if COMPANY_RESEARCH_LIVE_MAIN
@main struct CompanyResearchLiveSmokeMain {
    static func main() throws {
        setbuf(stdout,nil)
        _=NSApplication.shared;NSApp.setActivationPolicy(.accessory)
        let board=NSPasteboard.withUniqueName();defer { board.releaseGlobally() }
        let anchor=NSPanel(contentRect:NSRect(x:100,y:80,width:56,height:56),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        let controller=CompanyResearchController(anchor:anchor,pasteboard:board,selectionReader:{.unavailable},clipboardReader:{nil})
        defer { controller.stop();anchor.close() }
        controller.show()
        func wait(_ condition:()->Bool,_ seconds:TimeInterval) { let deadline=Date().addingTimeInterval(seconds);while !condition() && Date()<deadline {RunLoop.current.run(until:Date().addingTimeInterval(0.05))} }
        func inspect(_ view:WKWebView) throws ->[String:Any] {
            var payload:[String:Any]?;var finished=false
            view.evaluateJavaScript("JSON.stringify({title:document.title,host:location.hostname,dataRows:Array.from(document.querySelectorAll('table tr')).filter(r=>r.querySelectorAll('td').length>=4).length,hasSalary:/salar|compensation/i.test(document.body.innerText),bodyPreview:document.body.innerText.slice(0,1300)})") {result,_ in
                if let text=result as? String,let data=text.data(using:.utf8) {payload=(try? JSONSerialization.jsonObject(with:data)) as? [String:Any]};finished=true
            }
            wait({finished},10)
            guard let payload=payload else {throw CompanyResearchIntegrationFailure(name:"Live source DOM unavailable")};return payload
        }
        for source in [CompanyResearchSource.h1b,.reportedCompensation] {
            controller.state.company="Microsoft";controller.state.source=source
            controller.state.search()
            wait({!controller.state.isLookingUp},25)
            guard !controller.state.isLookingUp,!controller.state.matches.isEmpty,controller.browser.webView==nil else {throw CompanyResearchIntegrationFailure(name:"Live direct lookup failed: \(controller.state.message)")}
            print("LIVE SOURCE MATCHES \(source.title): \(controller.state.matches.map { $0.title+" -> "+$0.url.absoluteString })")
            let match=controller.state.matches[0]
            controller.state.openMatch(id:match.id)
            wait({controller.browser.completedNavigationCount>0},50)
            guard controller.browser.completedNavigationCount>0,let view=controller.browser.webView else {throw CompanyResearchIntegrationFailure(name:"Source page failed: \(controller.browser.status)")}
            var payload=try inspect(view)
            for _ in 0..<16 where !((payload["title"] as? String)?.lowercased().contains("microsoft")==true && payload["hasSalary"] as? Bool==true) { RunLoop.current.run(until:Date().addingTimeInterval(0.5));payload=try inspect(view) }
            let host=payload["host"] as? String
            guard host==(source == .h1b ? "h1bdata.info":"6figr.com"),(payload["title"] as? String)?.lowercased().contains("microsoft")==true,payload["hasSalary"] as? Bool==true else {throw CompanyResearchIntegrationFailure(name:"Source did not show company salary data: \(payload)")}
            if source == .h1b && (payload["dataRows"] as? Int ?? 0)==0 {throw CompanyResearchIntegrationFailure(name:"No live filing rows")}
            print("LIVE DIRECT PAGE: \(payload)")
            controller.hide()
            guard controller.browser.webView==nil,controller.state.matches.isEmpty,controller.state.company.isEmpty else {throw CompanyResearchIntegrationFailure(name:"Source close cleanup failed")}
            controller.show()
        }
        print("PASS: provider company lookup and selected H1B/salary pages loaded inside WKWebView without a search engine")
    }
}
#endif
