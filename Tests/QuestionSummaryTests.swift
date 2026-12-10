import Foundation

@main
struct QuestionSummaryTests {
    static func main() throws {
        let source = "  Will you now or in the future require sponsorship?\n\tPlease review.  "
        let validated = try QuestionSummaryRules.validateInput(source)
        precondition(validated == source, "Input must remain byte-for-byte unchanged")
        print("PASS input preserves whitespace and newlines")
        for invalid in ["", " \n\t", String(repeating: "a", count: 6001), "Question\u{0000}?", "Question\u{001B}?", "Question\u{007F}?", "Question\u{0085}?"] {
            var rejected = false
            do { _ = try QuestionSummaryRules.validateInput(invalid) } catch { rejected = true }
            precondition(rejected, "Invalid input must be rejected")
        }
        let boundary = String(repeating: "é", count: 6000)
        let acceptedBoundary = try QuestionSummaryRules.validateInput(boundary)
        precondition(acceptedBoundary == boundary)
        print("PASS input rejects empty, oversized and control-code text; accepts 6000 characters")
        let qualifiers = "NOT notable Unless except EVER Now in the FUTURE; to the best of your knowledge; not."
        let phrases = QuestionSummaryRules.importantPhrases(in: qualifiers)
        precondition(phrases == ["NOT", "Unless", "except", "EVER", "Now", "in the FUTURE", "to the best of your knowledge", "not"])
        precondition(QuestionSummaryRules.importantPhrases(in: "notable whenever nowhere forever").isEmpty)
        print("PASS important phrases preserve exact spelling, source order and word boundaries")
        let valid = QuestionSummaryResult(title: "Present or future sponsorship requirements")
        let checked = try QuestionSummaryRules.validateResult(valid, source: source)
        precondition(checked == valid)
        let encoded=try JSONEncoder().encode(valid)
        let decoded=try JSONDecoder().decode(QuestionSummaryResult.self,from:encoded)
        precondition(decoded==valid)
        let invalidTitles=["",String(repeating:"a",count:101),"Select Yes.","Answer: No","You should choose 'No'.","Yes","Yes, you have relatives at Okta.","No, you will not need sponsorship.","You are eligible to work.","You have no conflicts.","Bad\u{0000} text"]
        for title in invalidTitles {
            let result=QuestionSummaryResult(title:title)
            var rejected = false
            do { _ = try QuestionSummaryRules.validateResult(result, source: source) } catch { rejected = true }
            precondition(rejected, "Reject unsafe/invalid result: \(result)")
        }
        print("PASS Codable result, bounds, nonempty fields, controls and answer recommendations")
        let relationships="To the best of your knowledge, do family, close friends, romantic partners or household members have ties at Acme or its suppliers, partners or vendors that could bias decisions or be perceived to affect them?"
        let label=QuestionSummaryResult(title:"Personal ties and conflicts")
        let checkedLabel=try QuestionSummaryRules.validateResult(label,source:relationships)
        precondition(checkedLabel==label,"A neutral topic label is not a full paraphrase")
        let object=try JSONSerialization.jsonObject(with:JSONEncoder().encode(label)) as! [String:Any]
        precondition(Set(object.keys)==Set(["title"]),"Topic output contains no answer or meaning field")
        print("PASS label-only schema, with original wording kept separately")
        print("PASS 5 rule test groups")
    }
}
