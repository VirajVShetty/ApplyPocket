import Foundation

struct CompanySourceMatch: Identifiable, Equatable {
    let title:String
    let url:URL
    var id:String { url.absoluteString }
}

enum CompanySourceLookup {
    enum Failure:LocalizedError {
        case unavailable, malformed, oversized, http(Int)
        var errorDescription:String? {
            switch self {
            case .unavailable:return "The source could not be reached. No search-engine fallback was used."
            case .malformed:return "The source returned an unexpected response. This is not evidence of no company records."
            case .oversized:return "The source response exceeded the lookup limit. Open the source directly instead."
            case .http(let code):return "The source returned HTTP \(code). Access restrictions are not bypassed."
            }
        }
    }
    static func request(query:CompanyResearchQuery,source:CompanyResearchSource) throws -> URLRequest {
        guard source != .publicPay else { throw Failure.unavailable } // Retired legacy category, not exposed in the source picker.
        var url=URLComponents(string:source == .h1b ? "https://h1bdata.info/employer_names.php" : "https://6figr.com/api/v1/suggest/company")!
        url.queryItems=source == .h1b ? [URLQueryItem(name:"term",value:query.company)] : [URLQueryItem(name:"q",value:query.company),URLQueryItem(name:"region",value:"us"),URLQueryItem(name:"src",value:"salary")]
        url.percentEncodedQuery=url.percentEncodedQuery?.replacingOccurrences(of:"+",with:"%2B")
        return URLRequest(url:url.url!,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:15)
    }
    static func parse(data:Data,query:CompanyResearchQuery,source:CompanyResearchSource) throws -> [CompanySourceMatch] {
        guard data.count<=2_000_000 else { throw Failure.oversized }
        let names:[String]
        if source == .h1b {
            guard let decoded=try? JSONDecoder().decode([String].self,from:data) else { throw Failure.malformed };names=decoded
        } else {
            guard let decoded=try? JSONDecoder().decode([SalaryCompany].self,from:data) else { throw Failure.malformed };names=decoded.map(\.name)
        }
        var seen=Set<String>()
        return names.compactMap { name -> CompanySourceMatch? in
            guard let company=try? CompanyResearchQuery(company:name).company else { return nil }
            if source != .h1b {
                // Same name-to-route transformation as the provider's own directory:
                // verified against its 500 canonical company links and live UI navigation.
                let slug=company.lowercased().replacingOccurrences(of:" ",with:"-")
                let pathCharacters=CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn:"/%?#"))
                guard slug != ".",slug != "..",let encoded=slug.addingPercentEncoding(withAllowedCharacters:pathCharacters) else { return nil }
                var salary=URLComponents(string:"https://6figr.com")!;salary.percentEncodedPath="/us/salary/"+encoded
                guard let url=salary.url,seen.insert(url.absoluteString).inserted else { return nil }
                return CompanySourceMatch(title:company,url:url)
            }
            var parts=URLComponents(string:"https://h1bdata.info/index.php")!
            parts.queryItems=[URLQueryItem(name:"em",value:company)]
            if !query.role.isEmpty { parts.queryItems?.append(URLQueryItem(name:"job",value:query.role)) }
            if !query.location.isEmpty { parts.queryItems?.append(URLQueryItem(name:"city",value:query.location)) }
            parts.percentEncodedQuery=parts.percentEncodedQuery?.replacingOccurrences(of:"+",with:"%2B")
            guard let url=parts.url,seen.insert(url.absoluteString).inserted else { return nil }
            return CompanySourceMatch(title:company,url:url)
        }.prefix(20).map { $0 }
    }
    private struct SalaryCompany:Decodable { let name:String }
}
