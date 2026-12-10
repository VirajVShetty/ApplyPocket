import Foundation

@main
struct CompanySourceLookupTests {
    static func main() throws {
        var count=0
        func check(_ condition:@autoclosure () -> Bool,_ name:String) { guard condition() else { print("FAIL: \(name)");exit(1) };count += 1;print("PASS: \(name)") }
        let query=try CompanyResearchQuery(company:"Microsoft")
        let request=try CompanySourceLookup.request(query:query,source:.h1b)
        let parts=URLComponents(url:request.url!,resolvingAgainstBaseURL:false)!
        check(parts.host=="h1bdata.info" && parts.path=="/employer_names.php" && parts.queryItems?.first?.value=="Microsoft","company lookup uses the provider's live-verified employer endpoint, not a search engine")
        let matches=try CompanySourceLookup.parse(data:Data("[\"Microsoft Corporation\"]".utf8),query:query,source:.h1b)
        check(matches.count==1 && matches[0].title=="Microsoft Corporation","provider returns legal employer name rather than guessed input")
        let filing=URLComponents(url:matches[0].url,resolvingAgainstBaseURL:false)!
        check(filing.host=="h1bdata.info" && filing.path=="/index.php" && filing.queryItems?.contains(URLQueryItem(name:"em",value:"Microsoft Corporation"))==true,"company match opens a direct filing page with the exact returned employer")
        let salaryRequest=try CompanySourceLookup.request(query:query,source:.reportedCompensation)
        check(salaryRequest.url?.host=="6figr.com" && salaryRequest.url?.path=="/api/v1/suggest/company","salary lookup uses the source's observed public company endpoint")
        let salary=try CompanySourceLookup.parse(data:Data("[{\"name\":\"Microsoft Corporation\",\"count\":7}]".utf8),query:query,source:.reportedCompensation)
        check(salary.first?.title=="Microsoft Corporation" && salary.first?.url.absoluteString=="https://6figr.com/us/salary/microsoft-corporation","salary company links use names returned by the provider and its verified canonical route format")
        for provider in CompanyResearchSource.allCases {
            let directRequest=try CompanySourceLookup.request(query:query,source:provider)
            check(directRequest.url?.host?.contains("duckduckgo")==false,"no source lookup uses a general search engine")
        }
        print("Company source lookup checks: \(count) passed")
    }
}
