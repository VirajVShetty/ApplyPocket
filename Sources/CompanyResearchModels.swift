import Foundation

struct CompanyResearchQuery: Equatable {
    let company: String
    let role: String
    let location: String

    init(company: String, role: String = "", location: String = "") throws {
        self.company = try Self.validate(company, required: true)
        self.role = try Self.validate(role, required: false)
        self.location = try Self.validate(location, required: false)
    }


    private static func validate(_ raw: String, required: Bool) throws -> String {
        let text = raw.trimmingCharacters(in: .whitespaces)
        guard (!required || !text.isEmpty), text.count <= 160,
              !raw.unicodeScalars.contains(where: { CharacterSet.controlCharacters.union(.newlines).contains($0) }),
              !text.contains("://"),
              text.range(of: #"(?i)^(www\.|(?:https?|ftp|mailto|javascript|data|file):|[^\s/]+\.[^\s/]+/)"#, options: .regularExpression) == nil else {
            throw ValidationError()
        }
        return text
    }
    struct ValidationError: LocalizedError {
        var errorDescription: String? { "Enter a company name, not a URL or job description (one line, 1–160 characters). Optional filters must also be short single-line text." }
    }
}

// Fixed source boundary; h1bdata only has reviewed apex/www routes (not ftp).
enum CompanyResearchURLPolicy {
    static let subdomainRoots = ["dol.gov", "6figr.com", "levels.fyi", "greenhouse.io", "lever.co", "ashbyhq.com", "myworkdayjobs.com", "linkedin.com", "indeed.com", "glassdoor.com"]
    static func secureURL(_ url: URL) -> URL? {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = parts.host?.lowercased(), parts.user == nil, parts.password == nil,
              parts.port == nil || parts.port == (scheme == "https" ? 443 : 80),
              host == "h1bdata.info" || host == "www.h1bdata.info" || subdomainRoots.contains(where: { host == $0 || host.hasSuffix("." + $0) }) else { return nil }
        parts.scheme = "https"
        parts.port = nil
        return parts.url
    }
    // Rules cover HTTP(S) resource URLs, including frames, not just navigations.
    // This is a hostname/port boundary, not DNS pinning or content sanitization:
    // trusted hosts and their DNS/infrastructure remain trusted. Non-HTTP(S)
    // document navigations are separately denied by the navigation delegate.
    static var contentRulesJSON: String {
        let roots = subdomainRoots.map { "([a-z0-9-]+\\.)*" + $0.replacingOccurrences(of: ".", with: "\\.") }
        let hosts = roots + ["(www\\.)?h1bdata\\.info"]
        // WebKit content-rule regexes do not support alternation; one rule per root.
        var rules: [[String: Any]] = [
            ["trigger": ["url-filter": "^https?://", "url-filter-is-case-sensitive": false], "action": ["type": "block"]]
        ]
        for host in hosts {
            rules.append(["trigger": ["url-filter": "^https://" + host + "(:443)?/", "url-filter-is-case-sensitive": false], "action": ["type": "ignore-previous-rules"]])
        }
        return String(data: try! JSONSerialization.data(withJSONObject: rules), encoding: .utf8)!
    }
}

// Search categories, not synthesized salary reports. Search indexing is incomplete.
enum CompanyResearchSource: String, CaseIterable, Identifiable {
    case h1b, publicPay, reportedCompensation
    static var allCases:[Self] { [.h1b,.reportedCompensation] }
    var id: String { rawValue }
    var title: String {
        switch self {
        case .h1b: return "H-1B filings"
        case .publicPay, .reportedCompensation: return "Salary · 6figr"
        }
    }

    var explanation: String {
        switch self {
        case .h1b: return "Indexed DOL LCA filings: filed wage, occupation, location and year—not a visa approval or current job offer. Verify employer entity, wage unit and dates against official DOL disclosure data."
        case .publicPay, .reportedCompensation: return "6figr public salary profiles across roles. Total compensation may include stock and bonus; it is not base salary or an LCA filed wage. Source coverage, pay units and dates vary; some details may require an account."
        }
    }
    static let officialDOLURL = URL(string: "https://www.dol.gov/agencies/eta/foreign-labor/performance")!
}
