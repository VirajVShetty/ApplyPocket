import AppKit
import SwiftUI
import WebKit
import ApplicationServices

// Only these narrow input capabilities are used, and only by explicit UI actions.
enum CompanyResearchSelection: Equatable {
    case text(String)
    case accessibilityRequired
    case unavailable
}

final class CompanyResearchState: ObservableObject {
    @Published var company = "" { didSet { if company != oldValue { resetMatches() } } }
    @Published var role = "" { didSet { if role != oldValue { resetMatches() } } }
    @Published var location = "" { didSet { if location != oldValue { resetMatches() } } }
    @Published var source: CompanyResearchSource = .h1b { didSet { if source != oldValue { resetMatches() } } }
    @Published private(set) var message = "Review a company name, choose a source, then Find company."
    private let clipboardReader: () -> String?
    private let selectionReader: () -> CompanyResearchSelection
    private let loadURL: (URL) -> Void
    @Published private(set) var matches:[CompanySourceMatch] = []
    @Published private(set) var isLookingUp=false
    typealias Lookup = (CompanyResearchQuery,CompanyResearchSource,@escaping(Result<[CompanySourceMatch],Error>)->Void)->()->Void
    private let lookup:Lookup
    private let clearBrowser:()->Void
    private var cancelLookup:(()->Void)?
    private var lookupGeneration=UUID()
    private var resolvedQuery:CompanyResearchQuery?
    private var resolvedSource:CompanyResearchSource?

    init(clipboardReader: @escaping () -> String?, selectionReader: @escaping () -> CompanyResearchSelection, loadURL: @escaping (URL) -> Void, clearBrowser:@escaping()->Void = {}, lookup:@escaping Lookup = {query,source,complete in CompanySourceLookup.fetch(query:query,source:source,completion:complete)}) {
        self.clipboardReader = clipboardReader
        self.selectionReader = selectionReader
        self.loadURL = loadURL
        self.lookup = lookup
        self.clearBrowser = clearBrowser
    }

    func clear() {
        resetMatches()
        company = ""
        role = ""
        location = ""
        source = .h1b
        message = "Review a company name, choose a source, then Find company."
    }

    func importClipboard() {
        guard let text = clipboardReader() else {
            message = "No text on the clipboard. Type the company name instead."; return
        }
        stage(text)
    }

    func importSelection() {
        switch selectionReader() {
        case .text(let text): stage(text)
        case .accessibilityRequired:
            message = "Selected text needs Accessibility access in System Settings → Privacy & Security → Accessibility. No prompt was opened. Alternatively, copy the company and use Read clipboard, or type it."
        case .unavailable:
            message = "No selected text available in the frontmost other app. Select only a company name, or copy it and use Read clipboard, or type it."
        }
    }

    private func stage(_ text: String) {
        do {
            company = try CompanyResearchQuery(company: text).company
            message = "Company staged for review. Edit if needed, then Find company; nothing has been sent."
        } catch { message = error.localizedDescription }
    }

    func openCompanyFilings() {
        do {
            let query = try CompanyResearchQuery(company: company)
            var components = URLComponents(string: "https://h1bdata.info/index.php")!
            components.queryItems = [URLQueryItem(name: "em", value: query.company)]
            components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
            loadURL(components.url!)
            message = "Company filings opened for all roles and locations. Use the legal employer name; a brand name may return no matches. Role/location filters are not sent; use the website filters for year, title and city. Verify wage units and dates."
        } catch { message = error.localizedDescription }
    }
    func openOfficialDOL() {
        loadURL(CompanyResearchSource.officialDOLURL)
        message = "Official DOL disclosure data opened. No company or filters were sent."
    }
    func resetMatches() {
        lookupGeneration=UUID();cancelLookup?();cancelLookup=nil
        matches=[];isLookingUp=false;resolvedQuery=nil;resolvedSource=nil
        clearBrowser()
    }
    func search() {
        resetMatches()
        do {
            let query=try CompanyResearchQuery(company:company,role:role,location:location)
            let selectedSource=source,token=lookupGeneration
            isLookingUp=true;message="Looking up company names directly on the selected source…"
            let cancel=lookup(query,selectedSource) { [weak self] result in
                guard let self=self,self.lookupGeneration==token,self.isLookingUp else { return }
                self.isLookingUp=false;self.cancelLookup=nil
                switch result {
                case .success(let matches):
                    self.matches=matches;self.resolvedQuery=query;self.resolvedSource=selectedSource
                    self.message=matches.isEmpty ? "No matching companies were returned by this source. Try a legal employer name or browse the source directly." : "Choose a company below to open its source page here. Names come from the source; no search engine was used."
                case .failure(let error):self.message="Company lookup failed: \(error.localizedDescription) No search-engine fallback was used."
                }
            }
            if isLookingUp && lookupGeneration==token { cancelLookup=cancel }
        } catch { message=error.localizedDescription }
    }
    func openMatch(id:String) {
        guard let query=try? CompanyResearchQuery(company:company,role:role,location:location),query==resolvedQuery,source==resolvedSource,
              let match=matches.first(where:{$0.id==id}),let url=CompanyResearchURLPolicy.secureURL(match.url) else {
            message="Company or filters changed. Find the company again before opening a result.";return
        }
        loadURL(url)
        message="Opened \(match.title) directly in the mini browser. Check employer identity, dates and pay units on the source page."
    }
}

// No AXIsProcessTrustedWithOptions prompt, full-window AX value, screen read,
// keyboard event, or clipboard fallback is performed by this reader.
enum CompanyResearchSelectionReader {
    static func read(trusted: () -> Bool = { AXIsProcessTrusted() },
                     frontmostPID: () -> pid_t? = {
                         guard let app = NSWorkspace.shared.frontmostApplication,
                               app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
                         return app.processIdentifier
                     }) -> CompanyResearchSelection {
        guard trusted() else { return .accessibilityRequired }
        guard let pid = frontmostPID(), pid != ProcessInfo.processInfo.processIdentifier else { return .unavailable }
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, 0.5)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(application, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused = focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return .unavailable }
        let element = unsafeBitCast(focused, to: AXUIElement.self)
        var selected: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextAttribute as CFString, &selected) == .success,
              let text = selected as? String, !text.isEmpty else { return .unavailable }
        return .text(text)
    }
}

final class CompanyResearchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class CompanyResearchController: NSObject, NSWindowDelegate {
    let panel: NSPanel
    let state: CompanyResearchState
    let browser: CompanyResearchBrowser
    private weak var anchor: NSWindow?
    private var observers: [NSObjectProtocol] = []

    init(anchor: NSWindow, pasteboard: NSPasteboard = .general,
         selectionReader: @escaping () -> CompanyResearchSelection = { CompanyResearchSelectionReader.read() },
         clipboardReader: (() -> String?)? = nil,
         loadURL: ((URL) -> Void)? = nil,
         lookup:@escaping CompanyResearchState.Lookup = {query,source,complete in CompanySourceLookup.fetch(query:query,source:source,completion:complete)}) {
        self.anchor = anchor
        let browser = CompanyResearchBrowser()
        self.browser = browser
        self.state = CompanyResearchState(clipboardReader: clipboardReader ?? { pasteboard.string(forType: .string) },
                                          selectionReader: selectionReader,
                                          loadURL: loadURL ?? { [weak browser] url in browser?.load(url) },clearBrowser:{ [weak browser] in browser?.clear() },lookup:lookup)
        panel = CompanyResearchPanel(contentRect: NSRect(x: 0, y: 0, width: 760, height: 640),
                                     styleMask: [.titled, .closable, .resizable, .nonactivatingPanel],
                                     backing: .buffered, defer: false)
        super.init()
        panel.title = "Company source research"
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.minSize = NSSize(width: 540, height: 460)
        panel.delegate = self
        panel.contentView = NSHostingView(rootView: CompanyResearchView(state: state, browser: browser, close: { [weak self] in self?.hide() }))
        let center = NotificationCenter.default
        for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification] {
            observers.append(center.addObserver(forName: name, object: anchor, queue: .main) { [weak self] _ in
                guard let self = self, self.panel.isVisible else { return }
                self.reposition()
            })
        }
        observers.append(center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self = self, self.panel.isVisible else { return }; self.reposition()
        })
    }

    func show() {
        reposition()
        panel.orderFrontRegardless()
        panel.makeKey()
    }
    func hide() { browser.clear(); state.clear(); panel.orderOut(nil) }
    func stop() { hide(); removeObservers() }
    func windowShouldClose(_ sender: NSWindow) -> Bool { hide(); return false }
    func windowWillClose(_ notification: Notification) { browser.clear(); state.clear() }
    func reposition() {
        guard let anchor = anchor, let screen = anchor.screen ?? NSScreen.screens.first(where: { $0.frame.intersects(anchor.frame) }) ?? NSScreen.main else { return }
        panel.setFrame(Self.placement(anchor: anchor.frame, size: panel.frame.size, visibleFrame: screen.visibleFrame), display: panel.isVisible)
    }
    static func placement(anchor: NSRect, size: NSSize, visibleFrame: NSRect) -> NSRect {
        let width = min(size.width, visibleFrame.width)
        let height = min(size.height, visibleFrame.height)
        let x = min(max(anchor.midX - width / 2, visibleFrame.minX), visibleFrame.maxX - width)
        let above = anchor.maxY + 8
        let below = anchor.minY - 8 - height
        let y = above + height <= visibleFrame.maxY ? above : (below >= visibleFrame.minY ? below : visibleFrame.maxY - height)
        return NSRect(x: x, y: min(max(y, visibleFrame.minY), visibleFrame.maxY - height), width: width, height: height)
    }
    private func removeObservers() {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers.removeAll()
    }
    deinit { removeObservers(); browser.clear() }
}

final class CompanyResearchBrowser: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    @Published private(set) var webView: WKWebView?
    @Published private(set) var status = "No pages loaded. Find a company on the selected source, then choose a match."
    @Published private(set) var isActive = false
    @Published private(set) var completedNavigationCount = 0
    private let requestLoader: (WKWebView, URLRequest) -> Void

    init(requestLoader: @escaping (WKWebView, URLRequest) -> Void = { view, request in _ = view.load(request) }) {
        self.requestLoader = requestLoader
        super.init()
    }

    static func configuration() -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        return configuration
    }
    private var generation = UUID()
    private let limitedSourcesMessage = "In-app sources are limited to reviewed source hosts over default-port HTTPS. This destination was blocked; no external app was opened."
    func load(_ requestedURL: URL) {
        guard let url = CompanyResearchURLPolicy.secureURL(requestedURL) else { status = limitedSourcesMessage; return }
        let token = UUID()
        generation = token
        isActive = true
        status = "Preparing private source policy…"
        WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "ApplyPocketSourceBoundaryV1", encodedContentRuleList: CompanyResearchURLPolicy.contentRulesJSON) { [weak self] rules, error in
            guard let self = self, self.isActive, self.generation == token else { return }
            guard let rules = rules, error == nil else {
                self.status = "Source safety policy could not compile; no request was sent."
                return
            }
            if self.webView == nil {
                let configuration = Self.configuration()
                configuration.userContentController.add(rules)
                let view = WKWebView(frame: .zero, configuration: configuration)
                view.navigationDelegate = self
                view.uiDelegate = self
                view.allowsBackForwardNavigationGestures = true
                self.webView = view
            }
            self.status = "Loading public source…"
            if let view = self.webView { self.requestLoader(view, URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 45)) }
        }
    }
    func clear() {
        generation = UUID()
        isActive = false
        completedNavigationCount = 0
        if let view = webView {
            view.stopLoading()
            view.navigationDelegate = nil
            view.uiDelegate = nil
            view.removeFromSuperview()
        }
        webView = nil
        status = "Browsing cleared. Find a company to start a new private session."
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard isActive, webView === self.webView, let requestedURL = navigationAction.request.url, let url = CompanyResearchURLPolicy.secureURL(requestedURL) else {
            if isActive, webView === self.webView { status = limitedSourcesMessage }
            decisionHandler(.cancel); return
        }
        // Target=_blank stays in this ephemeral browser, never an external app.
        // Legacy HTTP source links are upgraded; failed HTTPS is never downgraded.
        if navigationAction.targetFrame == nil || requestedURL != url {
            decisionHandler(.cancel)
            load(url)
        } else { decisionHandler(.allow) }
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        guard isActive, webView === self.webView, let url = navigationResponse.response.url,
              url.scheme?.lowercased() == "https", CompanyResearchURLPolicy.secureURL(url) != nil else {
            if isActive, webView === self.webView { status = limitedSourcesMessage }
            decisionHandler(.cancel); return
        }
        decisionHandler(.allow)
    }
    func webView(_ webView: WKWebView, didReceiveServerRedirectForProvisionalNavigation navigation: WKNavigation!) {
        guard isActive, webView === self.webView else { return }
        guard let url = webView.url, url.scheme?.lowercased() == "https", CompanyResearchURLPolicy.secureURL(url) != nil else {
            webView.stopLoading(); status = limitedSourcesMessage; return
        }
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard isActive, webView === self.webView else { return }
        completedNavigationCount += 1
        status = "\(webView.url?.host ?? "Public source") — verify source details; search coverage is incomplete."
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error, from: webView) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(error, from: webView) }
    private func failed(_ error: Error, from view: WKWebView) {
        guard isActive, view === webView, (error as NSError).code != NSURLErrorCancelled else { return }
        status = "Page could not load: \(error.localizedDescription). Try Search again. A blocked page is not evidence of no records."
    }
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) { decisionHandler(.deny) }
}

private struct CompanyResearchWebView: NSViewRepresentable {
    let webView: WKWebView
    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}

private struct CompanyResearchView: View {
    @ObservedObject var state: CompanyResearchState
    @ObservedObject var browser: CompanyResearchBrowser
    let close: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Company source research").font(.headline)
                Spacer()
                Button(action: close) { Image(systemName: "xmark") }.buttonStyle(PocketToolbarButtonStyle()).help("Close and clear browsing").accessibilityLabel("Close company research")
            }
            HStack {
                Button { state.importClipboard() } label: { Label("Read clipboard", systemImage: "doc.on.clipboard") }
                Button { state.importSelection() } label: { Label("Read selected text", systemImage: "text.cursor") }
            }
            TextField("Company name — review before lookup", text: $state.company).textFieldStyle(.roundedBorder)
            HStack {
                TextField("Filing role (optional; all roles)", text: $state.role).disabled(state.source != .h1b)
                TextField("Filing city (optional; all cities)", text: $state.location).disabled(state.source != .h1b)
            }.textFieldStyle(.roundedBorder)
            Picker("Sources", selection: $state.source) {
                ForEach(CompanyResearchSource.allCases) { source in Text(source.title).tag(source) }
            }.pickerStyle(.segmented).labelsHidden().tint(PocketTheme.accent)
            HStack {
                Button(state.isLookingUp ? "Finding…" : "Find company") { state.search() }.keyboardShortcut(.defaultAction).tint(PocketTheme.accent).disabled(state.isLookingUp)
                Text("Look up company links on the selected source, then choose a match. Pages open here, not in your default browser. No search engine is used.")
                    .font(.caption).foregroundColor(.secondary)
            }
            Text(state.message).font(.caption).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            if !state.matches.isEmpty {
                ScrollView {
                    VStack(alignment:.leading,spacing:4) {
                        ForEach(state.matches) { match in
                            Button { state.openMatch(id:match.id) } label: {
                                HStack { Text(match.title).lineLimit(1);Spacer();Image(systemName:"arrow.up.right.square") }
                            }.buttonStyle(.plain).padding(.vertical,4).help(match.url.absoluteString)
                        }
                    }
                }.frame(maxHeight:90)
            }
            Text(state.source.explanation).font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            if state.source == .h1b {
                HStack {
                    Button("Open company filings (all roles)") { state.openCompanyFilings() }
                    Button("Official DOL data") { state.openOfficialDOL() }
                }
            }
            Divider()
            if let view = browser.webView {
                HStack(spacing: 2) {
                    Button { view.goBack() } label: { Image(systemName: "chevron.left") }.buttonStyle(PocketToolbarButtonStyle()).help("Back").accessibilityLabel("Back")
                    Button { view.goForward() } label: { Image(systemName: "chevron.right") }.buttonStyle(PocketToolbarButtonStyle()).help("Forward").accessibilityLabel("Forward")
                    Button { view.stopLoading() } label: { Image(systemName: "xmark.circle") }.buttonStyle(PocketToolbarButtonStyle()).help("Stop loading").accessibilityLabel("Stop")
                    Label(view.url?.host ?? "Source search", systemImage: "globe").font(.caption).foregroundStyle(.secondary).lineLimit(1).padding(.leading, 6)
                }
                CompanyResearchWebView(webView: view).frame(minHeight: 100)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "building.2").font(.largeTitle).foregroundStyle(.secondary)
                    Text("Direct company pages, not search results").font(.headline)
                    Text("Read or type a company, choose a source, then Find company. Choose a returned employer to browse its filings or salary page here.")
                        .font(.caption).foregroundColor(.secondary).multilineTextAlignment(.center)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Text(browser.status).font(.caption).foregroundColor(.secondary).lineLimit(3)
        }.padding(14).frame(minWidth: 500, minHeight: 400)
    }
}
