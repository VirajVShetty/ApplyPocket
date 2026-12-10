import Foundation

enum QuickReplies {
    static let values = ["N/A", "Not applicable", "None", "Not available", "Available upon request", "Please see my resume", "To be discussed", "Flexible", "No additional information"]
    static func search(_ query: String) -> [String] {
        values.filter { query.isEmpty || $0.localizedStandardContains(query) }
    }
}
