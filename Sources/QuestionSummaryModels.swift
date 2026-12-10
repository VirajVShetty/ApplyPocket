import Foundation

/// A topic label, deliberately not a paraphrase or an answer.
struct QuestionSummaryResult: Codable, Equatable {
    let title: String
}

enum QuestionSummaryError: LocalizedError {
    case invalidInput, invalidResult, generationFailed
    case unavailable(String)
    var errorDescription:String? {
        switch self {
        case .invalidInput:return "Use 1–6,000 characters of question text without control codes (newlines and tabs are allowed)."
        case .invalidResult:return "The on-device topic label did not pass validation. Review the original question or try again."
        case .unavailable(let reason):return reason
        case .generationFailed:return "The on-device model could not label this question. Review the original wording. No answer was selected."
        }
    }
}

enum QuestionSummaryRules {
    /// Exact source wording shown separately; a topic label cannot retain every condition.
    static func importantPhrases(in source:String)->[String] {
        let pattern = #"\b(?:to\s+(?:the\s+)?best\s+(?:of\s+)?(?:(?:your|my|our)\s+)?knowledge|in\s+the\s+future|not|unless|except|ever|now|never|current(?:ly)?|future)\b"#
        guard let regex=try? NSRegularExpression(pattern:pattern,options:.caseInsensitive) else { return [] }
        return regex.matches(in:source,range:NSRange(source.startIndex...,in:source)).compactMap { Range($0.range,in:source).map {String(source[$0])} }
    }
    static func validateResult(_ result:QuestionSummaryResult,source:String)throws->QuestionSummaryResult {
        _=try validateInput(source)
        let answerPattern = #"(?im)^\s*[\"'“‘]?(?:yes|no)\b[\"'”’]?[.!\s]*$|\b(?:answer|choose|select|pick|recommend|respond|reply)\b[^.!?\n]{0,45}\b(?:yes|no)\b|\byou\s+should\s+(?:answer|choose|select|pick|respond|reply)\b"#
        let answerLikeStart = #"(?i)^\s*[\"'“‘]?(?:yes|no)\b|^\s*you\s+(?:are|have|will|should|do|can|must)\b"#
        guard result.title.count<=100,(try? validateInput(result.title)) != nil,
              !result.title.contains("\n"),!result.title.contains("\t"),
              result.title.range(of:answerLikeStart,options:.regularExpression)==nil,
              result.title.range(of:answerPattern,options:.regularExpression)==nil else { throw QuestionSummaryError.invalidResult }
        return result
    }
    static func validateInput(_ text:String)throws->String {
        guard !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,text.count<=6000,
              !text.unicodeScalars.contains(where:{CharacterSet.controlCharacters.contains($0) && $0 != "\n" && $0 != "\t"}) else { throw QuestionSummaryError.invalidInput }
        return text
    }
}
