import Foundation

#if QUESTION_SUMMARY_LIVE_MAIN
@main
struct QuestionSummaryEngineLiveTests {
    @MainActor
    static func main() async throws {
        setbuf(stdout, nil)
        print("AVAILABILITY: \(QuestionSummaryEngine.availabilityMessage)")
        guard QuestionSummaryEngine.isAvailable else {
            throw QuestionSummaryError.unavailable(QuestionSummaryEngine.availabilityMessage)
        }
        // Public question fixtures only. Never read clipboard, private applicant data, or files.
        let okta = """
        To the best of your knowledge, do you have any family members / relatives or personal relationships at Okta or at any suppliers, partners, or vendors that have a business relationship with Okta? (For purposes of this question, a “family member / relative or personal relationship” is defined as close personal friends (including sexual and/or romantic relationships), close relatives (spouse, partner, children, cousins, aunts, uncles, nieces, nephews, grandparents or grandchildren), someone who lives in your household, or anyone else with whom you have a close enough personal relationship or connection that it could improperly bias your conduct or decision making or be perceived to be capable of impacting your conduct or decision making.
        """
        let fixtures: [(String, String, [String])] = [
            ("OKTA", okta, ["family", "personal", "relationship", "conflict"]),
            ("SPONSORSHIP", "Will you now or in the future require sponsorship?", ["sponsor"]),
            ("NEGATED SPONSORSHIP", "Can you confirm that you will not require sponsorship now or in the future?", ["sponsor"])
        ]
        var completed = 0
        for (name, question, topicWords) in fixtures {
            let result = try await QuestionSummaryEngine.summarize(question)
            print("\(name): \(result.title)")
            let title = result.title.lowercased()
            precondition(topicWords.contains(where: { title.contains($0) }), "Unrecognizable public fixture topic: \(result.title)")
            precondition(result.title.count <= 100 && !result.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            precondition(title.range(of: #"\b(?:yes|no)\b|\b(?:choose|select|recommend|answer|should)\b"#, options: .regularExpression) == nil, "Answer-like public fixture title: \(result.title)")
            // A label need not restate categories, qualifiers, or negation. The original is separate.
            completed += 1
        }
        precondition(completed == fixtures.count)
        print("PASS \(completed) live on-device topic labels (recognizable topics, no answers)")
    }
}
#elseif QUESTION_SUMMARY_ENGINE_TEST_MAIN
@main
struct QuestionSummaryEngineTests {
    enum FixtureError: Error { case refusedOrBusy }

    @MainActor
    static func main() async throws {
        let source = "Will you now or in the future require sponsorship?"
        let json = #"{"title":"Sponsorship requirements"}"#
        let decoded = try QuestionSummaryEngine.decodeResponse(json, source: source)
        precondition(decoded.title == "Sponsorship requirements")
        let roundTrip = String(decoding: try JSONEncoder().encode(decoded), as: UTF8.self)
        precondition(roundTrip == json)
        let relationships = "Do you have family, friends, romantic relationships or household connections at suppliers, partners or vendors?"
        let relationshipLabel = try QuestionSummaryEngine.decodeResponse(#"{"title":"Relationship disclosure"}"#, source: relationships)
        precondition(relationshipLabel.title == "Relationship disclosure")
        print("PASS title-only JSON, no full-paraphrase scope requirement")

        let invalidResponses = [
            "{}", "[]", "null", "```json\n\(json)\n```", json + " commentary",
            #"{"title":null}"#, #"{"title":7}"#, #"{"title":["Topic"]}"#,
            #"{"title":"Topic","meaning":"Old full paraphrase"}"#,
            #"{"title":"Topic","answer":"yes"}"#,
            #"{"title":""}"#, #"{"title":"   "}"#, #"{"title":"Yes"}"#,
            #"{"title":"Select No."}"#, #"{"title":"You should choose an option"}"#,
            #"{"title":"Line\nbreak"}"#, #"{"title":"Tab\tlabel"}"#,
            "{\"title\":\"\(String(repeating: "x", count: 101))\"}"
        ]
        for invalid in invalidResponses {
            do {
                _ = try QuestionSummaryEngine.decodeResponse(invalid, source: source)
                preconditionFailure("Invalid model response accepted")
            } catch QuestionSummaryError.invalidResult { }
        }
        print("PASS strict response shape, title limits and obvious-answer rejection (\(invalidResponses.count) cases)")

        precondition(!QuestionSummaryEngine.availabilityMessage.isEmpty)
        for input in ["", "\u{0000}", String(repeating: "x", count: 6001)] {
            var calls = 0
            do {
                _ = try await QuestionSummaryEngine.validatedResponse(source: input) { _ in
                    calls += 1
                    return json
                }
                preconditionFailure("Invalid input reached inference")
            } catch QuestionSummaryError.invalidInput { }
            precondition(calls == 0)
            do {
                _ = try await QuestionSummaryEngine.summarize(input)
                preconditionFailure("Live entry point accepted invalid input")
            } catch QuestionSummaryError.invalidInput { }
        }
        print("PASS invalid input rejected before inference in both entry points")

        var attempts = 0
        let original = "  Will you now or in the future require sponsorship?\n"
        let encodedOriginal = String(decoding: try JSONEncoder().encode(original), as: UTF8.self)
        let revised = try await QuestionSummaryEngine.validatedResponse(source: original) { prompt in
            attempts += 1
            precondition(prompt.contains(encodedOriginal), "Repair lost or changed original source")
            return attempts == 1 ? "invalid JSON" : json
        }
        precondition(attempts == 2 && revised == decoded)
        attempts = 0
        do {
            _ = try await QuestionSummaryEngine.validatedResponse(source: source) { _ in
                attempts += 1
                return "invalid JSON"
            }
            preconditionFailure("Unbounded or unvalidated response")
        } catch QuestionSummaryError.invalidResult { }
        precondition(attempts == 2)
        attempts = 0
        _ = try await QuestionSummaryEngine.validatedResponse(source: source) { _ in
            attempts += 1
            return json
        }
        precondition(attempts == 1)
        print("PASS one bounded repair, no retry on success, original source retained")

        attempts = 0
        do {
            _ = try await QuestionSummaryEngine.validatedResponse(source: source) { _ in
                attempts += 1
                throw FixtureError.refusedOrBusy
            }
            preconditionFailure("Generation failure hidden")
        } catch FixtureError.refusedOrBusy { }
        precondition(attempts == 1)
        print("PASS refusal/busy generation errors propagate without fabricated fallback")

        var cancelledCalls = 0
        let before = Task { @MainActor in
            withUnsafeCurrentTask { $0?.cancel() }
            return try await QuestionSummaryEngine.validatedResponse(source: source) { _ in
                cancelledCalls += 1
                return json
            }
        }
        do {
            _ = try await before.value
            preconditionFailure("Pre-inference cancellation ignored")
        } catch is CancellationError { }
        precondition(cancelledCalls == 0)
        let during = Task { @MainActor in
            try await QuestionSummaryEngine.validatedResponse(source: source) { _ in
                cancelledCalls += 1
                withUnsafeCurrentTask { $0?.cancel() }
                return json
            }
        }
        do {
            _ = try await during.value
            preconditionFailure("Post-inference cancellation ignored")
        } catch is CancellationError { }
        precondition(cancelledCalls == 1)
        print("PASS cancellation before and after inference without retry")
        print("PASS engine unit suite")
    }
}
#endif
