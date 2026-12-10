import AppKit

extension AppDelegate {
    func questionSummaryMenuItem() -> NSMenuItem {
        let item=NSMenuItem(title:store.questionSummaryEnabled ? "Turn question summary off" : "Turn question summary on",action:#selector(toggleQuestionSummary),keyEquivalent:"")
        item.identifier=NSUserInterfaceItemIdentifier("question-summary-toggle")
        item.target=self;item.state=store.questionSummaryEnabled ? .on : .off
        item.isEnabled = !store.anyShortcutRecording || store.questionSummaryEnabled
        item.toolTip="On-device summary of a question you explicitly select or copy. Never answers or fills a form."
        return item
    }
    @objc func toggleQuestionSummary() { setQuestionSummaryEnabled(!store.questionSummaryEnabled) }
    func setQuestionSummaryEnabled(_ enabled:Bool) {
        guard !enabled || !store.anyShortcutRecording else { return }
        if !enabled { questionSummaryController?.hide();updateQuestionSummaryVisibility(false);return }
        guard let anchor=bubble else { return }
        if !anchor.isVisible { recoverBubble() }
        if questionSummaryController == nil {
            let controller=QuestionSummaryController(anchor:anchor,pasteboard:questionSummaryPasteboard,selectionReader:questionSummarySelectionReader)
            controller.panel.level=NSWindow.Level(rawValue:NSWindow.Level.floating.rawValue+1)
            controller.onVisibilityChanged = { [weak self] visible in self?.updateQuestionSummaryVisibility(visible) }
            questionSummaryController=controller
        }
        questionSummaryController?.show()
        updateQuestionSummaryVisibility(questionSummaryController?.panel.isVisible==true)
    }
    private func updateQuestionSummaryVisibility(_ visible:Bool) {
        store.questionSummaryEnabled=visible
        if let item=status?.menu?.items.first(where:{$0.identifier?.rawValue=="question-summary-toggle"}) {
            item.title=visible ? "Turn question summary off" : "Turn question summary on"
            item.state=visible ? .on : .off
        }
    }
}
