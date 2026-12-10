import AppKit
import SwiftUI
import ApplicationServices

/// No acquisition occurs in initialization, display, or availability checks.
final class QuestionSummaryState: ObservableObject {
    typealias Generator = (String) async throws -> QuestionSummaryResult
    @Published private(set) var original: String?
    @Published private(set) var summary: QuestionSummaryResult?
    @Published private(set) var isWorking = false
    @Published var originalExpanded = false
    @Published private(set) var message: String
    let availabilityMessage: String
    private let clipboardReader: () -> String?
    private let selectionReader: () -> CompanyResearchSelection
    private let generator: Generator

    init(clipboardReader: @escaping () -> String?, selectionReader: @escaping () -> CompanyResearchSelection,
         generator: @escaping Generator, availabilityMessage: String) {
        self.clipboardReader = clipboardReader
        self.selectionReader = selectionReader
        self.generator = generator
        self.availabilityMessage = availabilityMessage
        message = availabilityMessage
    }
    private var task: Task<Void, Never>?
    private var generation = UUID()
    private var automatic=false
    private var observedFingerprint:Int?
    private var candidate:String?
    private var candidateSince:Date?
    func setAutomatic(_ enabled:Bool) {
        guard automatic != enabled else { return }
        automatic=enabled
        if !enabled { clear() }
        else { message=availabilityMessage+" Highlight a question to show its topic automatically." }
    }
    func pollAutomaticSelection(now:Date=Date()) {
        guard automatic else { return }
        switch selectionReader() {
        case .text(let text):
            guard (try? QuestionSummaryRules.validateInput(text)) != nil else {
                clear();observedFingerprint=nil;message="Highlight only a question, up to 6,000 characters.";return
            }
            let fingerprint=text.hashValue
            if fingerprint != observedFingerprint {
                clear();observedFingerprint=fingerprint;candidate=text;candidateSince=now
                message="New selection · waiting for highlighting to finish…";return
            }
            guard candidate==text,let since=candidateSince,now.timeIntervalSince(since)>=0.55 else { return }
            candidate=nil;candidateSince=nil;summarize(text)
        case .accessibilityRequired:
            if candidate != nil { observedFingerprint=nil };candidate=nil;candidateSince=nil
            if original==nil && !isWorking { message="Automatic highlights need Accessibility permission in System Settings. No prompt was opened. Summarize clipboard remains available." }
        case .unavailable:
            if candidate != nil { observedFingerprint=nil };candidate=nil;candidateSince=nil
            if original==nil && !isWorking { message="Highlight a question in the other app. Only highlighted text is read while this overlay is on." }
        }
    }
    func clear() {
        generation = UUID()
        task?.cancel(); task = nil
        candidate=nil;candidateSince=nil
        if !automatic { observedFingerprint=nil }
        original = nil; summary = nil; isWorking = false; originalExpanded = false; message = availabilityMessage
    }
    func summarizeSelection() {
        clear()
        switch selectionReader() {
        case .text(let text): summarize(text)
        case .accessibilityRequired:
            message = "Selected text needs Accessibility access. No permission prompt was opened. Copy only the question and use Summarize clipboard instead."
        case .unavailable:
            message = "No highlighted text is available. Highlight only the question in the other app, or copy it and use Summarize clipboard."
        }
    }
    func summarizeClipboard() {
        clear()
        guard let text = clipboardReader() else {
            message = "No text on the clipboard. Copy only the question, then use Summarize clipboard."; return
        }
        summarize(text)
    }
    private func summarize(_ text: String) {
        if automatic && observedFingerprint==nil { observedFingerprint=text.hashValue }
        do { original = try QuestionSummaryRules.validateInput(text) }
        catch { message = "Use 1–6,000 characters of question text without control codes."; return }
        isWorking = true; message = "Summarizing on this Mac…"
        let generate = generator, token = generation
        task = Task { @MainActor [weak self] in
            guard self?.generation == token, !Task.isCancelled else { return }
            do {
                let result = try await generate(text)
                guard let self = self, self.generation == token, !Task.isCancelled else { return }
                self.summary = try QuestionSummaryRules.validateResult(result, source: text)
                self.message = "Topic of the last highlighted question · not an answer. Check original wording."
            } catch {
                guard let self = self, self.generation == token, !Task.isCancelled else { return }
                // Never display arbitrary model/provider errors, which may echo private input.
                if case QuestionSummaryError.unavailable = error {
                    self.message = "The on-device model is unavailable right now. Check Apple Intelligence settings or try again. Review the original wording; no cloud fallback was used."
                } else {
                    self.message = "Could not summarize on this Mac. Review the original wording or try again. No cloud fallback was used."
                }
            }
            self?.isWorking = false
            self?.task = nil
        }
    }
}

private final class QuestionSummaryPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class QuestionSummaryController: NSObject, NSWindowDelegate {
    let panel: NSPanel
    let state: QuestionSummaryState
    var onVisibilityChanged: ((Bool) -> Void)?
    private weak var anchor: NSWindow?
    private var observers: [NSObjectProtocol] = []
    private var selectionTimer:Timer?

    init(anchor: NSWindow, pasteboard: NSPasteboard = .general,
         selectionReader: @escaping () -> CompanyResearchSelection = { CompanyResearchSelectionReader.read() },
         clipboardReader: (() -> String?)? = nil,
         generator: QuestionSummaryState.Generator? = nil,
         availabilityMessage: String? = nil) {
        self.anchor = anchor
        state = QuestionSummaryState(clipboardReader: clipboardReader ?? { pasteboard.string(forType: .string) },
            selectionReader: selectionReader,
            generator: generator ?? { text in try await QuestionSummaryEngine.summarize(text) },
            availabilityMessage: availabilityMessage ?? QuestionSummaryEngine.availabilityMessage)
        panel = QuestionSummaryPanel(contentRect: NSRect(x: 0, y: 0, width: 420, height: 300),
            styleMask: [.titled, .closable, .resizable, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        panel.title = "Question summary"
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.minSize = NSSize(width: 360, height: 240)
        panel.delegate = self
        let hosting = NSHostingView(rootView: QuestionSummaryView(state: state, close: { [weak self] in self?.hide() }))
        hosting.sizingOptions = []
        panel.contentView = hosting
        panel.setContentSize(NSSize(width: 420, height: 300))
        for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: anchor, queue: .main) { [weak self] _ in
                guard let self = self, self.panel.isVisible else { return }; self.reposition()
            })
        }
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self = self, self.panel.isVisible else { return }; self.reposition()
        })
    }
    func show() {
        reposition();panel.orderFrontRegardless();panel.makeKey();state.setAutomatic(true)
        if selectionTimer==nil {
            let timer=Timer(timeInterval:0.3,repeats:true) { [weak self] _ in
                guard let self=self,self.panel.isVisible else { return };self.state.pollAutomaticSelection()
            }
            selectionTimer=timer;RunLoop.main.add(timer,forMode:.common)
        }
        onVisibilityChanged?(true)
    }
    func hide() { selectionTimer?.invalidate();selectionTimer=nil;state.setAutomatic(false);state.clear();panel.orderOut(nil);onVisibilityChanged?(false) }
    func stop() { hide(); removeObservers() }
    func windowShouldClose(_ sender: NSWindow) -> Bool { hide(); return false }
    func windowWillClose(_ notification: Notification) { selectionTimer?.invalidate();selectionTimer=nil;state.setAutomatic(false);state.clear();onVisibilityChanged?(false) }
    func reposition() {
        guard let anchor = anchor, let screen = anchor.screen ?? NSScreen.main else { return }
        panel.setFrame(Self.placement(anchor: anchor.frame, size: panel.frame.size, visibleFrame: screen.visibleFrame), display: panel.isVisible)
    }
    static func placement(anchor: NSRect, size: NSSize, visibleFrame: NSRect) -> NSRect {
        let width = min(size.width, visibleFrame.width), height = min(size.height, visibleFrame.height)
        let x = min(max(anchor.midX - width / 2, visibleFrame.minX), visibleFrame.maxX - width)
        let above = anchor.maxY + 8, below = anchor.minY - height - 8
        let y = above + height <= visibleFrame.maxY ? above : (below >= visibleFrame.minY ? below : visibleFrame.maxY - height)
        return NSRect(x: x, y: min(max(y, visibleFrame.minY), visibleFrame.maxY - height), width: width, height: height)
    }
    private func removeObservers() {
        observers.forEach { NotificationCenter.default.removeObserver($0) }; observers.removeAll()
    }
    deinit { selectionTimer?.invalidate();removeObservers() }
}

/// Read-only explanation: no answer controls, paste events, clipboard writes, or persistence.
struct QuestionSummaryView: View {
    @ObservedObject var state: QuestionSummaryState
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "text.magnifyingglass").foregroundStyle(PocketTheme.accent)
                Text("Question topic").font(.headline)
                Spacer()
                Button(action: close) { Image(systemName: "xmark") }
                    .buttonStyle(PocketToolbarButtonStyle()).help("Turn off and clear question summary")
                    .accessibilityLabel("Turn off question summary")
            }.padding(.horizontal, 12).padding(.vertical, 8).background(.bar)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Button("Summarize selection") { state.summarizeSelection() }
                    Button("Summarize clipboard") { state.summarizeClipboard() }
                }.controlSize(.small)
                Text("While on, new highlights are labeled automatically. Only your selected text is read—not the whole page.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if state.message.contains("Accessibility") {
                    Button("Enable selected-text access…") {
                        let options=[kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String:true] as CFDictionary
                        _=AXIsProcessTrustedWithOptions(options)
                    }.controlSize(.small).help("Request macOS Accessibility permission for Apply Pocket")
                }
            }.padding(.horizontal, 12).padding(.vertical, 10)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if state.isWorking {
                        HStack { ProgressView().controlSize(.small); Text("Summarizing on this Mac…").font(.callout) }
                    }
                    if let summary = state.summary {
                        Text(summary.title).font(.title3.weight(.semibold)).textSelection(.enabled)
                    }
                    if let original = state.original {
                        DisclosureGroup("Original question · exact text", isExpanded: $state.originalExpanded) {
                            Text(original).font(.callout).textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
                        }
                        let phrases = QuestionSummaryRules.importantPhrases(in: original)
                        if !phrases.isEmpty {
                            Text("Important wording in the original").font(.caption).foregroundStyle(.secondary)
                            PocketFlowLayout(spacing: 6) {
                                ForEach(Array(phrases.enumerated()), id: \.offset) { _, phrase in
                                    Text(phrase).font(.caption.weight(.medium)).padding(.horizontal, 8).padding(.vertical, 4)
                                        .background(PocketTheme.accent.opacity(0.12), in: Capsule())
                                }
                            }
                        }
                    } else {
                        Text("Highlight a question, or copy just its wording, then choose a button above.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    if state.summary == nil {
                        Text(state.message).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
            }
            Divider()
            HStack(alignment: .center, spacing: 8) {
                Label("Topic label only · not an answer. Check the original wording.", systemImage: "info.circle")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("Clear") { state.clear() }.controlSize(.small)
            }.padding(10).background(.bar)
        }.background(Color(nsColor: .windowBackgroundColor))
    }
}
