import Foundation

@main
struct CompanyResearchTests {
    static func main() throws {
        var count = 0
        func check(_ value: @autoclosure () -> Bool, _ name: String) throws {
            guard value() else { throw Failure(message: name) }
            count += 1; print("PASS: \(name)")
        }
        func rejects(_ text: String) -> Bool {
            do { _ = try CompanyResearchQuery(company: text); return false } catch { return true }
        }
        let name = "AT&T — O’Reilly, Inc."
        let query = try CompanyResearchQuery(company: "  \(name)  ")
        try check(query.company == name, "company punctuation preserved; outer spaces trimmed")
        try check(query.role.isEmpty && query.location.isEmpty, "default covers roles and locations without invented filters")
        for invalid in ["", "  ", "Acme\nJob description", "Acme\rSalary", "https://example.com/company", "www.example.com", "example.com/careers", "mailto:person@example.com", "javascript:alert(1)", String(repeating: "a", count: 161), "Acme\tStaff", "Acme\u{2028}Job", "Acme\u{0}"] {
            try check(rejects(invalid), "reject malformed company: \(invalid.debugDescription)")
        }
        try check(!rejects(String(repeating: "a", count: 160)), "160-character company accepted")
        let special = try CompanyResearchQuery(company: "A&B + C# / O\"Reilly \\ Labs", role: "R&D", location: "Montréal")
        for source in CompanyResearchSource.allCases {
            let request = try CompanySourceLookup.request(query:special,source:source)
            let parts = URLComponents(url:request.url!,resolvingAgainstBaseURL:false)!
            let company = parts.queryItems!.first { $0.name == (source == .h1b ? "term":"q") }!.value!
            try check(parts.scheme == "https" && ["h1bdata.info","6figr.com"].contains(parts.host!),"direct provider endpoint, never a general search engine")
            try check(company == special.company,"lookup preserves the literal reviewed company")
            try check(parts.percentEncodedQuery?.contains("%2B") == true,"literal plus survives form decoding")
        }
        try check(CompanyResearchURLPolicy.secureURL(URL(string:"https://html.duckduckgo.com/html/?q=Acme")!) == nil,"search engine pages are outside the embedded source boundary")
        try check(CompanyResearchURLPolicy.secureURL(URL(string:"https://6figr.com/us/salary/microsoft")!) != nil,"verified salary source is supported")
        try check(CompanyResearchSource.h1b.explanation.contains("approval"), "LCA is not visa approval")
        try check(CompanyResearchSource.reportedCompensation.explanation.contains("base salary"), "total compensation not conflated with base salary")
        do { _ = try CompanyResearchQuery(company: "Acme", role: "Role\nmore"); throw Failure(message: "invalid optional filter accepted") } catch is CompanyResearchQuery.ValidationError { count += 1 }
        print("Company research model checks: \(count) passed")
    }
    struct Failure: Error { let message: String }
}
