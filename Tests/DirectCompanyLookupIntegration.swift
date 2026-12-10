import AppKit

func runDirectCompanyLookupChecks() throws -> Int {
    var count=0
    func check(_ value:@autoclosure () -> Bool,_ name:String) { guard value() else { print("FAIL: \(name)");exit(1) };count += 1;print("PASS: \(name)") }
    var requests:[CompanyResearchQuery]=[]
    var callbacks:[(Result<[CompanySourceMatch],Error>)->Void]=[]
    var cancellations=0
    var pages:[URL]=[]
    let state=CompanyResearchState(clipboardReader:{nil},selectionReader:{.unavailable},loadURL:{pages.append($0)},lookup:{query,source,complete in
        requests.append(query);callbacks.append(complete);return {cancellations += 1}
    })
    check(requests.isEmpty && pages.isEmpty,"direct-source lookup starts without acquisition, network or page loads")
    state.company="Microsoft";state.search()
    check(requests.count==1 && state.isLookingUp && pages.isEmpty,"Find company requests provider matches, not a search-engine page")
    let matches=try CompanySourceLookup.parse(data:Data("[\"Microsoft Corporation\"]".utf8),query:requests[0],source:.h1b)
    callbacks[0](.success(matches))
    check(state.matches==matches && !state.isLookingUp && pages.isEmpty,"provider matches are shown for explicit selection without auto-opening a guessed employer")
    state.openMatch(id:matches[0].id)
    check(pages==[matches[0].url] && pages[0].host=="h1bdata.info","selecting a retrieved employer opens its direct filings in the embedded browser")
    state.company="Another Company";state.openMatch(id:matches[0].id)
    check(pages.count==1,"stale match cannot load after company input changes")
    state.company="Microsoft";state.search();let changedInput=callbacks.last!
    state.company="Changed while looking up";changedInput(.success(matches))
    check(state.matches.isEmpty && !state.isLookingUp,"changing company input cancels lookup before a stale response can display")
    state.company="Microsoft";state.search();let late=callbacks.last!
    state.clear();late(.success(matches))
    check(state.company.isEmpty && state.matches.isEmpty && !state.isLookingUp && cancellations>0,"close cancels lookup and ignores stale source responses")
    state.company="Microsoft";state.search();callbacks.last!(.failure(URLError(.timedOut)))
    check(state.matches.isEmpty && !state.message.lowercased().contains("no matching"),"provider failure is not reported as no company records")
    state.search();callbacks.last!(.success([]))
    check(state.matches.isEmpty && state.message.lowercased().contains("no matching"),"successful empty lookup is distinguishable from provider failure")
    return count
}

#if COMPANY_DIRECT_TEST_MAIN
@main struct DirectCompanyLookupMain {
    static func main() throws { _=NSApplication.shared;print("Direct company lookup checks: \(try runDirectCompanyLookupChecks()) passed") }
}
#endif
