import Foundation
import CoreGraphics

@main
struct QuickCopyModelTests {
    static var checks = 0

    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        checks += 1
        guard condition() else {
            fputs("FAIL: \(message)\n", stderr)
            exit(1)
        }
    }

    static func main() throws {
        testCatalog()
        try testPreferences()
        testLayout()
        print("PASS: \(checks) quick-copy model checks")
    }

    static func testLayout() {
        expect(QuickCopyLayout.width == 172 && QuickCopyLayout.rowHeight == 28 && QuickCopyLayout.spacing == 2 && QuickCopyLayout.padding == 8 && QuickCopyLayout.gap == 8 && QuickCopyLayout.maxHeight == 300, "compact dropdown layout constants")
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let anchor = CGRect(x: 700, y: 600, width: 56, height: 56)
        let normal = QuickCopyLayout.frame(anchor: anchor, visibleFrame: screen, itemCount: 3)
        expect(normal.width == 172 && normal.height == QuickCopyLayout.padding*2 + QuickCopyLayout.headerHeight + QuickCopyLayout.spacing + 3*QuickCopyLayout.rowHeight + 2*QuickCopyLayout.spacing, "three rows include the persistent collapse header")
        expect(normal.midX == anchor.midX && normal.maxY == anchor.minY - 8, "normal list centered below with gap")
        let empty = QuickCopyLayout.frame(anchor: anchor, visibleFrame: screen, itemCount: 0)
        expect(empty.height == QuickCopyLayout.padding*2 + QuickCopyLayout.headerHeight + QuickCopyLayout.spacing + QuickCopyLayout.rowHeight, "empty list reserves header and Configure row")
        let collapsed = QuickCopyLayout.frame(anchor:anchor,visibleFrame:screen,itemCount:500,collapsed:true)
        expect(collapsed.width == 28 && collapsed.height == 26 && collapsed.maxY == anchor.minY-QuickCopyLayout.gap,"collapsed dropdown is only a 28-by-26 arrow below the bubble")
        expect(QuickCopyLayout.headerHeight == 18,"dropdown arrow header is 18 points high in both states")
        expect(collapsed == QuickCopyLayout.frame(anchor:anchor,visibleFrame:screen,itemCount:0,collapsed:true),"collapsed size does not reveal or depend on selected item count")
        expect(QuickCopyLayout.frame(anchor: anchor, visibleFrame: screen, itemCount: -1) == empty, "negative count treated as empty")
        let long = QuickCopyLayout.frame(anchor: anchor, visibleFrame: screen, itemCount: Int.max)
        expect(long.height == 300 && long.maxY == anchor.minY - 8, "long list capped below without overflow")
        let bottom = CGRect(x: 1400, y: 8, width: 56, height: 56)
        let above = QuickCopyLayout.frame(anchor: bottom, visibleFrame: screen, itemCount: 3)
        expect(above.minY == bottom.maxY + 8 && above.maxX == screen.maxX - 8, "bottom uses above fallback and right clamps")
        let low = CGRect(x: 700, y: QuickCopyLayout.padding*3 + QuickCopyLayout.headerHeight + QuickCopyLayout.spacing + QuickCopyLayout.rowHeight + QuickCopyLayout.gap - 1, width: 56, height: 56)
        let shortened = QuickCopyLayout.frame(anchor: low, visibleFrame: screen, itemCount: 100)
        expect(shortened.minY == low.maxY + QuickCopyLayout.gap && shortened.height == QuickCopyLayout.maxHeight, "expanded list falls back above when below cannot fit header and a row")
        let negative = CGRect(x: -1920, y: -200, width: 1920, height: 1080)
        let negativeAnchor = CGRect(x: -80, y: 400, width: 56, height: 56)
        let negativeFrame = QuickCopyLayout.frame(anchor: negativeAnchor, visibleFrame: negative, itemCount: 4)
        expect(negativeFrame.maxX == -8 && negativeFrame.maxY == 392, "negative monitor coordinates retain gap and clamp")
        for display in [screen, negative, CGRect(x: 10, y: 20, width: 100, height: 120), CGRect(x: -4, y: -4, width: 8, height: 8)] {
            for bubble in [anchor, bottom, CGRect(x: -5000, y: -5000, width: 56, height: 56), CGRect(x: 5000, y: 5000, width: 56, height: 56)] {
                for count in [0, 1, 1000] {
                    for collapsed in [false, true] {
                        let result = QuickCopyLayout.frame(anchor: bubble, visibleFrame: display, itemCount: count, collapsed: collapsed)
                        expect(result.width > 0 && result.height > 0 && result.origin.x.isFinite && result.origin.y.isFinite && result.width.isFinite && result.height.isFinite, "finite nonempty placement")
                        expect(display.contains(result), "placement remains inside visible display")
                        expect(result.width <= min(collapsed ? 28 : 172, display.width) && result.height <= (collapsed ? 26 : 300), "placement respects state-specific maximum size")
                    }
                }
            }
        }
        let narrow = QuickCopyLayout.frame(anchor: anchor, visibleFrame: CGRect(x: 10, y: 20, width: 100, height: 120), itemCount: 2)
        expect(narrow.width == 84 && narrow.minX == 18, "narrow display keeps eight-point margins")
        let compactAbove = QuickCopyLayout.frame(anchor: bottom, visibleFrame: screen, itemCount: 3, collapsed: true)
        expect(compactAbove.minY == bottom.maxY + 8 && compactAbove.maxX == screen.maxX - 8 && compactAbove.size == CGSize(width: 28, height: 26), "dropdown arrow falls back above with original screen margin and gap")
        let compactNegative = QuickCopyLayout.frame(anchor: CGRect(x: -30, y: 400, width: 56, height: 56), visibleFrame: negative, itemCount: 4, collapsed: true)
        expect(compactNegative.maxX == -8 && compactNegative.maxY == 392 && compactNegative.width == 28, "dropdown arrow clamps on negative-coordinate monitor")
        let compactNarrow = QuickCopyLayout.frame(anchor: anchor, visibleFrame: CGRect(x: 10, y: 20, width: 60, height: 120), itemCount: 2, collapsed: true)
        expect(compactNarrow.width == 28 && compactNarrow.minX == 34, "dropdown arrow fits a narrow display without growing")
        for invalid in [CGRect.zero, CGRect.null, CGRect.infinite] {
            let result = QuickCopyLayout.frame(anchor: anchor, visibleFrame: invalid, itemCount: 0)
            expect(result.width.isFinite && result.height.isFinite && result.origin.x.isFinite && result.origin.y.isFinite && !result.isEmpty, "invalid display has finite nonempty fallback")
        }
    }

    static func testPreferences() throws {
        let suite = "QuickCopyModelTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        expect(QuickCopyPreferences.storageKey == "quickCopyPreferences.v1", "versioned storage key")
        expect(QuickCopyPreferences.load(from: defaults) == QuickCopyPreferences(), "missing defaults are disabled with no pins")
        var preferences = QuickCopyPreferences()
        preferences.setPinned("b", true)
        preferences.setPinned("a", true)
        preferences.setPinned("b", true)
        expect(preferences.pinnedIDs == ["b", "a"] && !preferences.enabled, "pinning is stable, deduped and does not enable")
        preferences.move(id: "a", offset: Int.min)
        expect(preferences.pinnedIDs == ["a", "b"], "move clamps toward start without overflow")
        preferences.move(id: "a", offset: Int.max)
        expect(preferences.pinnedIDs == ["b", "a"], "move clamps toward end without overflow")
        preferences.move(id: "missing", offset: 1)
        preferences.move(id: "b", offset: 0)
        expect(preferences.pinnedIDs == ["b", "a"], "missing and zero moves do nothing")
        preferences.setPinned("b", false)
        expect(preferences.pinnedIDs == ["a"], "unpin removes id")
        preferences.enabled = true
        preferences.save(to: defaults)
        expect(QuickCopyPreferences.load(from: defaults) == preferences, "enabled and pins persist")
        expect(!preferences.collapsed, "quick-copy starts expanded")
        preferences.collapsed = true
        preferences.save(to: defaults)
        let collapsed = QuickCopyPreferences.load(from: defaults)
        expect(collapsed.collapsed && collapsed.enabled && collapsed.pinnedIDs == ["a"], "collapse preference persists without changing pins or enabled state")
        defaults.set(Data("{\"enabled\":true,\"pinnedIDs\":[\"legacy:1\",\"legacy:2\"]}".utf8),forKey:QuickCopyPreferences.storageKey)
        let legacy = QuickCopyPreferences.load(from: defaults)
        expect(legacy.enabled && !legacy.collapsed && legacy.pinnedIDs == ["legacy:1","legacy:2"],"existing v1.3 preferences retain pins and default to expanded")
        preferences.save(to:defaults)
        let object = try JSONSerialization.jsonObject(with: defaults.data(forKey: QuickCopyPreferences.storageKey)!) as! [String: Any]
        expect(Set(object.keys) == Set(["enabled", "pinnedIDs", "collapsed"]), "persist identifiers and UI flags only")
        preferences.enabled = false
        preferences.save(to: defaults)
        expect(QuickCopyPreferences.load(from: defaults).pinnedIDs == ["a"], "disabling retains pins")
        defaults.set(Data("{\"enabled\":true,\"pinnedIDs\":[\"b\",\"a\",\"b\"]}".utf8), forKey: QuickCopyPreferences.storageKey)
        expect(QuickCopyPreferences.load(from: defaults).pinnedIDs == ["b", "a"], "loaded duplicate pins normalize stably")
        for invalid in ["not JSON", "{}", "{\"enabled\":\"yes\",\"pinnedIDs\":[]}"] {
            defaults.set(Data(invalid.utf8), forKey: QuickCopyPreferences.storageKey)
            expect(QuickCopyPreferences.load(from: defaults) == QuickCopyPreferences(), "invalid settings safely fall back")
        }
        var many = QuickCopyPreferences()
        for index in 0..<100 { many.setPinned("id:\(index)", true) }
        many.save(to: defaults)
        expect(QuickCopyPreferences.load(from: defaults).pinnedIDs.count == 100, "no arbitrary small pin limit")
        many.pinnedIDs = ["b", "a", "b"]
        many.setPinned("c", true)
        expect(many.pinnedIDs == ["b", "a", "c"], "mutations normalize directly assigned pins")
        many.pinnedIDs = ["b", "a", "b"]
        many.save(to: defaults)
        expect(QuickCopyPreferences.load(from: defaults).pinnedIDs == ["b", "a"], "save normalizes duplicate pins")
    }

    static func testCatalog() {
        let value = CommonValue(label: " Email ", value: "  exact\r\nvalue\n ")
        let blank = CommonValue(label: "", value: "")
        let answer = AnswerCard(question: "Question", answer: "\n exact answer \n", tags: "ignored")
        let untitled = AnswerCard(question: "", answer: "", tags: "")
        var document = PocketDocument(commonValues: [value, blank], cards: [answer, untitled])
        let entries = QuickCopyCatalog.entries(in: document)
        expect(QuickCopyKind.allCases.map(\.title) == ["Values", "Answers", "Quick replies"], "kind titles")
        expect(entries.count == 4 + QuickReplies.values.count, "include blank and built-in entries")
        expect(entries[0] == QuickCopyEntry(id: "value:\(value.id.uuidString)", title: value.label, payload: value.value, kind: .values), "value exact identity, title and payload")
        expect(entries[1].title == "Untitled value" && entries[1].payload.isEmpty, "blank value remains available")
        expect(entries[2] == QuickCopyEntry(id: "answer:\(answer.id.uuidString)", title: answer.question, payload: answer.answer, kind: .answers), "answer payload excludes question and tags")
        expect(entries[3].title == "Untitled answer", "blank answer title fallback")
        for (index, text) in QuickReplies.values.enumerated() {
            expect(entries[index + 4] == QuickCopyEntry(id: "reply:\(text)", title: text, payload: text, kind: .quickReplies), "built-in reply exact identity and payload")
        }
        let pins = [entries[2].id, "missing", entries[0].id, entries[2].id, entries[4].id]
        expect(QuickCopyCatalog.orderedEntries(in: document, pinnedIDs: pins).map(\.id) == [entries[2].id, entries[0].id, entries[4].id], "pins preserve selection order, filter missing and deduplicate")
        expect(QuickCopyCatalog.orderedEntries(in: document, pinnedIDs: []).isEmpty, "no implicit pins")
        document.commonValues[0].label = "Changed"
        document.commonValues[0].value = "new exact\n"
        let refreshed = QuickCopyCatalog.orderedEntries(in: document, pinnedIDs: [entries[0].id])
        expect(refreshed.first?.title == "Changed" && refreshed.first?.payload == "new exact\n", "catalog resolves live saved content")
        document.commonValues.removeFirst()
        expect(QuickCopyCatalog.orderedEntries(in: document, pinnedIDs: [entries[0].id]).isEmpty, "deleted pins filtered")
    }
}
