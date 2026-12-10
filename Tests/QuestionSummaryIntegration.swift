import AppKit
import SwiftUI

struct QuestionSummaryIntegrationFailure: Error { let name: String }

func runQuestionSummaryIntegrationChecks() throws -> Int {
    var count = 0
    func check(_ condition: @autoclosure () -> Bool, _ name: String) throws {
        guard condition() else { throw QuestionSummaryIntegrationFailure(name: name) }
        count += 1; print("PASS: \(name)")
    }
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    var reads = 0
    var requests = 0
    let anchor = NSPanel(contentRect: NSRect(x: 200, y: 100, width: 280, height: 100), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    defer { anchor.close() }
    let controller = QuestionSummaryController(anchor: anchor, pasteboard: board,
        selectionReader: { reads += 1; return .unavailable },
        clipboardReader: { reads += 1; return nil },
        generator: { _ in requests += 1; return QuestionSummaryResult(title: "Fixture") },
        availabilityMessage: "Fixture local engine")
    defer { controller.stop() }
    controller.show(); controller.show()
    try check(controller.panel.isVisible && reads == 0 && requests == 0, "show is opt-in: no acquisition or generation")
    try check(controller.state.original == nil && controller.state.summary == nil && !controller.state.isWorking, "new overlay has no private content")
    func waitUntil(_ predicate: () -> Bool) {
        let deadline = Date().addingTimeInterval(2)
        while !predicate() && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
    }
    let question = "  Have you ever needed sponsorship, now or in the future?\n"
    var selection: CompanyResearchSelection = .text(question)
    var inputs: [String] = []
    let state = QuestionSummaryState(clipboardReader: { board.string(forType: .string) },
        selectionReader: { selection }, generator: { text in
            inputs.append(text)
            return QuestionSummaryResult(title: "Sponsorship history and future")
        }, availabilityMessage: "Fixture local engine")
    state.summarizeSelection()
    waitUntil { !state.isWorking }
    try check(state.original == question && inputs == [question] && state.summary != nil, "explicit selection preserves exact original and sends only selected text")
    selection = .accessibilityRequired
    state.summarizeSelection()
    try check(state.original == nil && state.summary == nil && state.message.contains("Accessibility") && inputs.count == 1, "AX unavailable clears old content and offers clipboard without prompting")
    selection = .unavailable
    state.summarizeSelection()
    try check(state.message.contains("clipboard") && inputs.count == 1, "missing selection never falls back to clipboard automatically")
    board.clearContents(); board.setString(question, forType: .string)
    state.summarizeClipboard()
    waitUntil { !state.isWorking }
    try check(inputs.count == 2 && state.original == question && board.string(forType: .string) == question, "explicit clipboard read generates without changing clipboard")
    board.clearContents()
    state.summarizeClipboard()
    try check(state.summary == nil && state.original == nil && inputs.count == 2, "empty clipboard clears prior content without generation")
    var finish: CheckedContinuation<QuestionSummaryResult, Error>?
    let delayed = QuestionSummaryState(clipboardReader: { question }, selectionReader: { .text(question) },
        generator: { _ in try await withCheckedThrowingContinuation { finish = $0 } }, availabilityMessage: "Fixture availability")
    delayed.summarizeSelection()
    waitUntil { finish != nil }
    delayed.clear()
    finish?.resume(returning: QuestionSummaryResult(title: "Late private title"))
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    try check(delayed.original == nil && delayed.summary == nil && !delayed.isWorking && delayed.message == "Fixture availability", "clear rejects late completion even when generator ignores cancellation")
    var visibility: [Bool] = []
    controller.onVisibilityChanged = { visibility.append($0) }
    controller.show()
    try check(visibility.last == true, "show reports enabled visibility to parent")
    controller.hide()
    try check(visibility.last == false && !controller.panel.isVisible && controller.state.original == nil, "hide clears content and reports disabled visibility")
    controller.show(); controller.panel.performClose(nil)
    try check(visibility.last == false && !controller.panel.isVisible, "native close reports disabled visibility")
    controller.show(); controller.panel.close()
    try check(visibility.last == false && !controller.panel.isVisible, "direct native close reports disabled visibility")
    controller.show(); controller.stop()
    try check(visibility.last == false && !controller.panel.isVisible, "stop reports disabled visibility")
    let panel = controller.panel
    try check(panel.level == .floating && panel.styleMask.contains(.nonactivatingPanel) && panel.canBecomeKey && !panel.canBecomeMain && panel.styleMask.contains(.resizable), "floating summary panel is nonactivating key-capable and resizable")
    try check(!panel.hidesOnDeactivate && panel.collectionBehavior.contains(.fullScreenAuxiliary), "overlay stays open on blur and supports fullscreen auxiliary")
    let bounds = NSRect(x: 0, y: 0, width: 1000, height: 800)
    let fitted = QuestionSummaryController.placement(anchor: NSRect(x: 950, y: 750, width: 40, height: 40), size: NSSize(width: 1500, height: 900), visibleFrame: bounds)
    try check(bounds.contains(fitted), "overlay placement fits visible display")
    let above = QuestionSummaryController.placement(anchor: NSRect(x: 200, y: 100, width: 200, height: 100), size: NSSize(width: 420, height: 300), visibleFrame: bounds)
    try check(above.minY == 208, "overlay prefers space above anchor")
    let moving = QuestionSummaryController(anchor: anchor, pasteboard: board, selectionReader: { .unavailable }, generator: { _ in fatalError("No request permitted") }, availabilityMessage: "Fixture")
    defer { moving.stop() }
    moving.show()
    if let screen = NSScreen.main {
        anchor.setFrameOrigin(NSPoint(x: screen.visibleFrame.midX, y: screen.visibleFrame.minY + 100))
        NotificationCenter.default.post(name: NSWindow.didMoveNotification, object: anchor)
        try check(moving.panel.frame == QuestionSummaryController.placement(anchor: anchor.frame, size: moving.panel.frame.size, visibleFrame: (anchor.screen ?? screen).visibleFrame), "anchor move repositions visible overlay")
    }
    let presentation = QuestionSummaryController(anchor: anchor, pasteboard: board, selectionReader: { .text(question) },
        generator: { _ in QuestionSummaryResult(title: "Sponsorship history and future") }, availabilityMessage: "Fixture on-device engine")
    defer { presentation.stop() }
    presentation.show(); presentation.state.summarizeSelection()
    waitUntil { !presentation.state.isWorking }
    try check(!presentation.state.originalExpanded, "topic label stays compact with original question expandable")
    guard let hosting = presentation.panel.contentView as? NSHostingView<QuestionSummaryView> else {
        throw QuestionSummaryIntegrationFailure(name: "Overlay must host the question summary controls")
    }
    try check(hosting.rootView.state === presentation.state, "rendered overlay observes controller state")
    if let directory = ProcessInfo.processInfo.environment["APPLYPOCKET_SNAPSHOT_DIR"] {
        let folder = URL(fileURLWithPath: directory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, size, expanded) in [("question-summary-default", NSSize(width: 420, height: 300), false), ("question-summary-minimum", NSSize(width: 360, height: 240), false), ("question-summary-expanded", NSSize(width: 420, height: 300), true)] {
            presentation.state.originalExpanded = expanded
            presentation.panel.setContentSize(size)
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            hosting.layoutSubtreeIfNeeded()
            try check(abs(hosting.bounds.height - size.height) < 2 && abs(hosting.bounds.width - size.width) < 2, "own-view snapshot honors requested compact size: \(name)")
            guard let bitmap = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { throw QuestionSummaryIntegrationFailure(name: "Own-view snapshot unavailable") }
            hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
            guard let png = bitmap.representation(using: .png, properties: [:]) else { throw QuestionSummaryIntegrationFailure(name: "Snapshot PNG unavailable") }
            try png.write(to: folder.appendingPathComponent(name + ".png"))
        }
    }
    hosting.rootView.close()
    try check(!presentation.panel.isVisible && presentation.state.original == nil && presentation.state.summary == nil, "overlay close control turns off and wipes content")
    let unsafe = QuestionSummaryState(clipboardReader: { question }, selectionReader: { .text(question) },
        generator: { _ in QuestionSummaryResult(title: "Yes") }, availabilityMessage: "Fixture unavailable reason")
    unsafe.summarizeSelection(); waitUntil { !unsafe.isWorking }
    try check(unsafe.summary == nil && unsafe.original == question, "unsafe answer recommendation cannot be published by overlay")
    let unavailable = QuestionSummaryState(clipboardReader: { question }, selectionReader: { .text(question) },
        generator: { _ in throw QuestionSummaryError.unavailable("Private provider text must not display") }, availabilityMessage: "This Mac fixture model is unavailable.")
    unavailable.summarizeSelection(); waitUntil { !unavailable.isWorking }
    try check(unavailable.summary == nil && unavailable.message.contains("unavailable right now") && !unavailable.message.contains("Private provider"), "unavailability uses honest availability message without raw provider diagnostics")
    let rejected = QuestionSummaryState(clipboardReader: { String(repeating: "x", count: 6001) }, selectionReader: { .text("\u{001B}private") },
        generator: { _ in throw QuestionSummaryIntegrationFailure(name: "Invalid input must not generate") }, availabilityMessage: "Fixture")
    rejected.summarizeClipboard()
    try check(rejected.original == nil && !rejected.isWorking, "oversized copied text is rejected before generation")
    rejected.summarizeSelection()
    try check(rejected.original == nil && !rejected.message.contains("private"), "invalid highlighted text is rejected without echoing contents")
    var lateFinish: CheckedContinuation<QuestionSummaryResult, Error>?
    let lateController = QuestionSummaryController(anchor: anchor, pasteboard: board, selectionReader: { .text(question) },
        generator: { _ in try await withCheckedThrowingContinuation { lateFinish = $0 } }, availabilityMessage: "Fixture local availability")
    defer { lateController.stop() }
    lateController.show(); lateController.state.summarizeSelection()
    waitUntil { lateFinish != nil }
    lateController.hide(); lateController.show()
    lateFinish?.resume(throwing: NSError(domain: "PRIVATE QUESTION CONTENT", code: 1))
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    try check(lateController.state.original == nil && lateController.state.summary == nil && lateController.state.message.contains("Fixture local availability") && !lateController.state.isWorking, "hide and reopen cannot publish a previous session's result or error")
    lateController.panel.resignKey()
    try check(lateController.panel.isVisible, "outside focus does not dismiss summary overlay")
    unavailable.clear()
    try check(unavailable.original == nil && unavailable.summary == nil && unavailable.message == unavailable.availabilityMessage, "clear wipes original, summary, and request errors")
    return count
}

#if QUESTION_SUMMARY_TEST_MAIN
@main struct QuestionSummaryIntegrationMain {
    static func main() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        print("Question summary native checks: \(try runQuestionSummaryIntegrationChecks()) passed")
    }
}
#endif
