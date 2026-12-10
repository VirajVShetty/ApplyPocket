import AppKit

extension AppDelegate {
    @objc func openCompanyResearch() {
        guard let anchor=bubble, !store.anyShortcutRecording else { return }
        if !anchor.isVisible { recoverBubble() }
        if companyResearchController == nil {
            companyResearchController=CompanyResearchController(anchor:anchor,pasteboard:companyResearchPasteboard)
            // Keep research above the library as well as ordinary browser windows.
            companyResearchController?.panel.level=NSWindow.Level(rawValue:NSWindow.Level.floating.rawValue+1)
        }
        companyResearchController?.show()
    }
}
