import AppKit

func runAutomaticQuestionSummaryChecks() throws -> Int {
    var count=0
    func check(_ value:@autoclosure ()->Bool,_ name:String) { guard value() else { print("FAIL: \(name)");exit(1) };count += 1;print("PASS: \(name)") }
    var reads=0,generated:[String]=[]
    var selected:CompanyResearchSelection = .text("Do you need sponsorship now or in the future?")
    let state=QuestionSummaryState(clipboardReader:{fatalError("Automatic mode must not read clipboard")},selectionReader:{ reads += 1;return selected },generator:{text in generated.append(text);return QuestionSummaryResult(title:"Question topic")},availabilityMessage:"Fixture local engine")
    func drain() { RunLoop.current.run(until:Date().addingTimeInterval(0.05)) }
    let start=Date()
    state.pollAutomaticSelection(now:start)
    check(reads==0 && generated.isEmpty,"disabled automatic mode never acquires selected text")
    state.setAutomatic(true)
    check(reads==0,"enabling automatic mode does not acquire synchronously")
    state.pollAutomaticSelection(now:start)
    check(generated.isEmpty,"a changing selection is debounced before local inference")
    state.pollAutomaticSelection(now:start.addingTimeInterval(0.7));drain()
    check(generated.count==1 && state.summary?.title=="Question topic" && state.original != nil,"stable highlighted question generates one local topic label")
    state.pollAutomaticSelection(now:start.addingTimeInterval(2));drain()
    check(generated.count==1,"unchanged highlighted text is not repeatedly summarized")
    selected = .text("Do you have personal ties at a vendor?")
    state.pollAutomaticSelection(now:start.addingTimeInterval(3))
    check(state.summary==nil && state.original==nil,"new highlighted question removes the previous label immediately")
    state.pollAutomaticSelection(now:start.addingTimeInterval(3.7));drain()
    check(generated.count==2 && state.original=="Do you have personal ties at a vendor?","new stable highlight updates the overlay")
    state.clear();state.pollAutomaticSelection(now:start.addingTimeInterval(5));drain()
    check(state.summary==nil && generated.count==2,"Clear does not immediately relabel the unchanged selection")
    state.setAutomatic(false);let stopped=reads
    selected = .text("Another question?");state.pollAutomaticSelection(now:start.addingTimeInterval(6))
    check(reads==stopped && state.original==nil && state.summary==nil,"turning off wipes content and prevents further selection reads")
    state.setAutomatic(true);selected = .accessibilityRequired;state.pollAutomaticSelection(now:start.addingTimeInterval(7))
    check(state.message.contains("Accessibility") && generated.count==2,"missing Accessibility permission is explained without inference or clipboard fallback")
    state.setAutomatic(false)
    do {
        let question="Do you need sponsorship now or in the future?"
        var selection:CompanyResearchSelection = .text(question)
        var generated:[String]=[]
        let recovering=QuestionSummaryState(clipboardReader:{fatalError("Automatic mode must not read clipboard")},selectionReader:{selection},generator:{text in generated.append(text);return QuestionSummaryResult(title:"Question topic")},availabilityMessage:"Fixture local engine")
        recovering.setAutomatic(true)
        recovering.pollAutomaticSelection(now:start)
        selection = .accessibilityRequired
        recovering.pollAutomaticSelection(now:start.addingTimeInterval(0.2));drain()
        check(generated.isEmpty && recovering.original==nil,"permission interruption abandons the unprocessed candidate without inference")
        selection = .text(question)
        recovering.pollAutomaticSelection(now:start.addingTimeInterval(1));drain()
        check(generated.isEmpty,"same selection after permission interruption starts a fresh debounce")
        recovering.pollAutomaticSelection(now:start.addingTimeInterval(1.7));drain()
        check(generated==[question] && recovering.original==question && recovering.summary?.title=="Question topic","same selection recovers after permission interrupts debounce")
        recovering.setAutomatic(false)
    }
    do {
        let question="Do you have personal ties at a vendor?"
        var selection:CompanyResearchSelection = .text(question)
        var generated:[String]=[]
        let recovering=QuestionSummaryState(clipboardReader:{fatalError("Automatic mode must not read clipboard")},selectionReader:{selection},generator:{text in generated.append(text);return QuestionSummaryResult(title:"Question topic")},availabilityMessage:"Fixture local engine")
        recovering.setAutomatic(true)
        recovering.pollAutomaticSelection(now:start)
        recovering.pollAutomaticSelection(now:start.addingTimeInterval(0.7));drain()
        check(generated==[question] && recovering.summary != nil,"finished-selection recovery starts with a completed topic")
        selection = .text("")
        recovering.pollAutomaticSelection(now:start.addingTimeInterval(1));drain()
        check(recovering.original==nil && recovering.summary==nil && generated==[question],"invalid input clears the completed topic without inference")
        selection = .text(question)
        recovering.pollAutomaticSelection(now:start.addingTimeInterval(2));drain()
        check(generated==[question],"finished selection returning after invalid input starts a fresh debounce")
        recovering.pollAutomaticSelection(now:start.addingTimeInterval(2.7));drain()
        check(generated==[question,question] && recovering.original==question && recovering.summary?.title=="Question topic","finished selection recovers after invalid input clears its topic")
        recovering.clear()
        recovering.pollAutomaticSelection(now:start.addingTimeInterval(3))
        recovering.pollAutomaticSelection(now:start.addingTimeInterval(3.7));drain()
        check(generated==[question,question] && recovering.original==nil && recovering.summary==nil,"explicit Clear still suppresses unchanged selection after invalid-input recovery")
        recovering.setAutomatic(false)
    }
    do {
        let question="Do you have personal ties at a vendor?"
        var selection:CompanyResearchSelection = .text(question)
        var generated:[String]=[]
        let recovering=QuestionSummaryState(clipboardReader:{fatalError("Automatic mode must not read clipboard")},selectionReader:{selection},generator:{text in generated.append(text);return QuestionSummaryResult(title:"Question topic")},availabilityMessage:"Fixture local engine")
        recovering.setAutomatic(true)
        recovering.pollAutomaticSelection(now:start)
        selection = .text("")
        recovering.pollAutomaticSelection(now:start.addingTimeInterval(0.2));drain()
        check(generated.isEmpty && recovering.original==nil,"invalid input abandons the unprocessed candidate without inference")
        selection = .text(question)
        recovering.pollAutomaticSelection(now:start.addingTimeInterval(1));drain()
        check(generated.isEmpty,"same selection after invalid input starts a fresh debounce")
        recovering.pollAutomaticSelection(now:start.addingTimeInterval(1.7));drain()
        check(generated==[question] && recovering.original==question && recovering.summary?.title=="Question topic","same selection recovers after invalid input interrupts debounce")
        recovering.setAutomatic(false)
    }
    let anchor=NSPanel(contentRect:NSRect(x:50,y:50,width:56,height:56),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    anchor.isReleasedWhenClosed=false;defer{anchor.close()}
    var controllerReads=0
    let controller=QuestionSummaryController(anchor:anchor,selectionReader:{controllerReads += 1;return .unavailable},generator:{_ in fatalError("No question selected")},availabilityMessage:"Fixture")
    defer{controller.stop()}
    controller.show();RunLoop.current.run(until:Date().addingTimeInterval(0.4))
    check(controllerReads>0,"visible enabled overlay polls only the selected-text reader")
    controller.hide();let afterHide=controllerReads
    RunLoop.current.run(until:Date().addingTimeInterval(0.4))
    check(controllerReads==afterHide,"hiding overlay stops its actual selection timer")
    return count
}

#if QUESTION_SUMMARY_AUTOMATIC_MAIN
@main struct AutomaticQuestionSummaryMain {
    static func main() throws { _=NSApplication.shared;NSApp.setActivationPolicy(.accessory);print("Automatic selection checks: \(try runAutomaticQuestionSummaryChecks()) passed") }
}
#endif
