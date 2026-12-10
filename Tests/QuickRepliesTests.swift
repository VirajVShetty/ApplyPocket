import Foundation

@main
struct QuickRepliesTests {
    static func main() {
        precondition(QuickReplies.search("").contains("N/A"), "Include N/A")
        precondition(QuickReplies.search("applicable") == ["Not applicable"], "Search literal reply text")
        precondition(QuickReplies.search("NONE") == ["None"], "Case-insensitive search")
        precondition(QuickReplies.search("unmatched phrase").isEmpty, "No false matches")
        precondition(Set(QuickReplies.search("")).count == QuickReplies.search("").count, "No duplicate replies")
        print("PASS: 5 quick-reply checks")
    }
}
