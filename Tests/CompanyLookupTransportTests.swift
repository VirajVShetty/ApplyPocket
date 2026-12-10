import Foundation

private struct LookupCheckFailure: Error, CustomStringConvertible {
    let description: String
}
private func lookupExpect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    if !condition() { throw LookupCheckFailure(description: message) }
}
private func lookupPump(until predicate: () -> Bool, seconds: TimeInterval = 2) {
    let deadline = Date().addingTimeInterval(seconds)
    while !predicate() && Date() < deadline {
        _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.005))
    }
}

private final class LookupLifetimeProbe {}

// Synthetic fixture intercepts every URL; no request can reach the network.
private final class LookupFixtureProtocol: URLProtocol {
    static var handler: ((LookupFixtureProtocol) -> Void)?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() { Self.handler?(self) }
    override func stopLoading() { onStop?() }
    var onStop: (() -> Void)?
    func respond(status: Int = 200, body: Data = Data("[\"Microsoft Corporation\"]".utf8)) {
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }
}

@discardableResult
func runCompanyLookupTransportChecks() throws -> Int {
    try lookupExpect(Thread.isMainThread, "transport checks require the main thread run loop")
    defer { LookupFixtureProtocol.handler = nil }
    let query = try CompanyResearchQuery(company: "Microsoft")
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [LookupFixtureProtocol.self]
    var count = 0
    LookupFixtureProtocol.handler = { $0.respond() }
    var result: Result<[CompanySourceMatch], Error>?
    var callbackCount = 0
    var onMain = false
    let cancel = CompanySourceLookup.fetch(query: query, source: .h1b, configuration: configuration) {
        result = $0; callbackCount += 1; onMain = Thread.isMainThread
    }
    lookupPump(until: { result != nil })
    let matches = try result?.get()
    try lookupExpect(matches?.first?.title == "Microsoft Corporation", "success must parse source data")
    try lookupExpect(onMain && callbackCount == 1, "completion must run exactly once on main")
    cancel()
    count += 1
    LookupFixtureProtocol.handler = { $0.respond(status: 403) }
    result = nil
    let rejectCancel = CompanySourceLookup.fetch(query: query, source: .h1b, configuration: configuration) { result = $0 }
    lookupPump(until: { result != nil })
    if case .failure(let error) = result, case CompanySourceLookup.Failure.http(403) = error { count += 1 }
    else { throw LookupCheckFailure(description: "HTTP 403 must fail, not parse as success") }
    rejectCancel()
    LookupFixtureProtocol.handler = { fixture in
        fixture.client?.urlProtocol(fixture, didReceive: HTTPURLResponse(url: fixture.request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        fixture.client?.urlProtocol(fixture, didLoad: Data(repeating: 32, count: 1_000_000))
        fixture.client?.urlProtocol(fixture, didLoad: Data(repeating: 32, count: 1_000_001))
        // Deliberately never finishes: rejection must happen while receiving.
    }
    result = nil
    let oversizeCancel = CompanySourceLookup.fetch(query: query, source: .h1b, configuration: configuration) { result = $0 }
    lookupPump(until: { result != nil })
    if case .failure(let error) = result, case CompanySourceLookup.Failure.oversized = error { count += 1 }
    else { oversizeCancel(); throw LookupCheckFailure(description: "streaming overflow must fail before EOF") }
    oversizeCancel()
    let rejectedURLs = [
        "http://h1bdata.info/a", "https://user@h1bdata.info/a", "https://h1bdata.info:444/a",
        "https://duckduckgo.com/a", "https://linkedin.com/a", "https://127.0.0.1/a",
        "https://h1bdata.info.evil.test/a", "https://foo.h1bdata.info/a", "https://levels.fyi/a"
    ]
    for raw in rejectedURLs {
        try lookupExpect(!CompanySourceLookup.allowsLookupURL(URL(string: raw)!, source: .h1b), "must reject redirect: \(raw)")
        count += 1
    }
    for raw in ["https://h1bdata.info/a", "https://www.h1bdata.info:443/a"] {
        try lookupExpect(CompanySourceLookup.allowsLookupURL(URL(string: raw)!, source: .h1b), "must allow same provider")
        count += 1
    }
    try lookupExpect(CompanySourceLookup.allowsLookupURL(URL(string: "https://6figr.com/a")!, source: .reportedCompensation), "salary lookup accepts its verified 6figr source")
    try lookupExpect(!CompanySourceLookup.allowsLookupURL(URL(string: "https://h1bdata.info/a")!, source: .reportedCompensation), "providers cannot cross redirect boundaries")
    try lookupExpect(!CompanySourceLookup.allowsLookupURL(URL(string: "https://6figr.com.evil.test/a")!, source: .reportedCompensation), "salary hostname suffix must have label boundary")
    count += 3
    let unsafeConfiguration = URLSessionConfiguration.default
    unsafeConfiguration.timeoutIntervalForRequest = 99
    unsafeConfiguration.timeoutIntervalForResource = 99
    unsafeConfiguration.httpShouldSetCookies = true
    unsafeConfiguration.httpAdditionalHeaders = ["Cookie": "synthetic=fixture", "Authorization": "fixture"]
    unsafeConfiguration.protocolClasses = [LookupFixtureProtocol.self]
    let safeConfiguration = CompanySourceLookup.lookupConfiguration(from: unsafeConfiguration)
    try lookupExpect(safeConfiguration.timeoutIntervalForRequest == 15 && safeConfiguration.timeoutIntervalForResource == 20, "transport must enforce request and resource deadlines")
    try lookupExpect(safeConfiguration.urlCache == nil && safeConfiguration.httpCookieStorage == nil && safeConfiguration.urlCredentialStorage == nil && !safeConfiguration.httpShouldSetCookies, "transport must not use persistent stores")
    try lookupExpect(safeConfiguration.httpAdditionalHeaders == nil && safeConfiguration.requestCachePolicy == .reloadIgnoringLocalCacheData, "transport must drop injected credentials and disable cache")
    try lookupExpect(safeConfiguration.protocolClasses?.contains(where: { $0 == LookupFixtureProtocol.self }) == true, "configuration must retain offline protocol injection")
    try lookupExpect(unsafeConfiguration.httpShouldSetCookies, "caller configuration must remain untouched")
    count += 5
    func checkFailure(_ handler: @escaping (LookupFixtureProtocol) -> Void,
                      expected: (Error) -> Bool, message: String) throws {
        LookupFixtureProtocol.handler = handler
        var outcome: Result<[CompanySourceMatch], Error>?
        var calls = 0
        let cancel = CompanySourceLookup.fetch(query: query, source: .h1b, configuration: configuration) {
            outcome = $0; calls += 1
        }
        defer { cancel() }
        lookupPump(until: { outcome != nil })
        guard case .failure(let error) = outcome, expected(error) else {
            throw LookupCheckFailure(description: message)
        }
        try lookupExpect(calls == 1 && Thread.isMainThread, "failure must be delivered once on main")
        count += 1
    }
    try checkFailure({ $0.respond(body: Data("not json".utf8)) }, expected: {
        if case CompanySourceLookup.Failure.malformed = $0 { return true }; return false
    }, message: "malformed source body must fail")
    try checkFailure({ fixture in
        fixture.client?.urlProtocol(fixture, didReceive: URLResponse(url: fixture.request.url!, mimeType: nil, expectedContentLength: 0, textEncodingName: nil), cacheStoragePolicy: .notAllowed)
        fixture.client?.urlProtocolDidFinishLoading(fixture)
    }, expected: {
        if case CompanySourceLookup.Failure.malformed = $0 { return true }; return false
    }, message: "non-HTTP response must fail")
    try checkFailure({ fixture in
        fixture.client?.urlProtocol(fixture, didReceive: HTTPURLResponse(url: URL(string: "https://duckduckgo.com/")!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        fixture.client?.urlProtocol(fixture, didLoad: Data("[]".utf8))
        fixture.client?.urlProtocolDidFinishLoading(fixture)
    }, expected: {
        if case CompanySourceLookup.Failure.unavailable = $0 { return true }; return false
    }, message: "final response must belong to the chosen provider")
    for status in [201, 204, 302, 429, 500] {
        try checkFailure({ $0.respond(status: status) }, expected: {
            if case CompanySourceLookup.Failure.http(let code) = $0 { return code == status }; return false
        }, message: "only HTTP 200 may succeed: \(status)")
    }
    try checkFailure({ fixture in
        fixture.client?.urlProtocol(fixture, didFailWithError: URLError(.notConnectedToInternet))
    }, expected: { ($0 as? URLError)?.code == .notConnectedToInternet }, message: "network failures must propagate")

    var redirectedRequests = 0
    LookupFixtureProtocol.handler = { fixture in
        if fixture.request.url?.host == "h1bdata.info" {
            let target = URL(string: "https://www.h1bdata.info/employer_names.php?term=Microsoft")!
            fixture.client?.urlProtocol(fixture, wasRedirectedTo: URLRequest(url: target), redirectResponse: HTTPURLResponse(url: fixture.request.url!, statusCode: 302, httpVersion: nil, headerFields: ["Location": target.absoluteString])!)
        } else {
            redirectedRequests += 1
            fixture.respond()
        }
    }
    result = nil
    let redirectCancel = CompanySourceLookup.fetch(query: query, source: .h1b, configuration: configuration) { result = $0 }
    lookupPump(until: { result != nil })
    let redirectMatches = try result?.get()
    try lookupExpect(redirectMatches?.count == 1 && redirectedRequests == 1, "approved redirect must pass URLSession delegate")
    redirectCancel()
    count += 1
    try checkFailure({ fixture in
        let target = URL(string: "https://duckduckgo.com/")!
        fixture.client?.urlProtocol(fixture, wasRedirectedTo: URLRequest(url: target), redirectResponse: HTTPURLResponse(url: fixture.request.url!, statusCode: 302, httpVersion: nil, headerFields: ["Location": target.absoluteString])!)
    }, expected: {
        if case CompanySourceLookup.Failure.unavailable = $0 { return true }; return false
    }, message: "unapproved redirect must fail in URLSession delegate")

    // Exactly the cap is legal; parsing whitespace-padded JSON remains valid.
    LookupFixtureProtocol.handler = { fixture in
        var body = Data("[]".utf8)
        body.append(Data(repeating: 32, count: 1_999_998))
        fixture.respond(body: body)
    }
    result = nil
    let boundaryCancel = CompanySourceLookup.fetch(query: query, source: .h1b, configuration: configuration) { result = $0 }
    lookupPump(until: { result != nil })
    let boundaryMatches = try result?.get()
    try lookupExpect(boundaryMatches?.isEmpty == true, "2,000,000 byte body must be accepted")
    boundaryCancel()
    count += 1

    let started = DispatchSemaphore(value: 0)
    let stopped = DispatchSemaphore(value: 0)
    LookupFixtureProtocol.handler = { fixture in
        fixture.onStop = { stopped.signal() }
        started.signal() // Deliberately never sends a response.
    }
    var cancelledCallbacks = 0
    let inflightCancel = CompanySourceLookup.fetch(query: query, source: .h1b, configuration: configuration) { _ in cancelledCallbacks += 1 }
    try lookupExpect(started.wait(timeout: .now() + 2) == .success, "fixture must start")
    inflightCancel()
    inflightCancel()
    try lookupExpect(stopped.wait(timeout: .now() + 2) == .success, "cancel must stop the underlying task")
    lookupPump(until: { false }, seconds: 0.05)
    try lookupExpect(cancelledCallbacks == 0, "in-flight cancellation must suppress completion")
    count += 1

    // publicPay has no direct lookup endpoint. The synchronous request error
    // queues main delivery inside fetch, so cancellation here is deterministically
    // after enqueue and before execution (without sleep-based race assumptions).
    let queuedCancel = CompanySourceLookup.fetch(query: query, source: .publicPay, configuration: configuration) { _ in cancelledCallbacks += 1 }
    queuedCancel()
    lookupPump(until: { false }, seconds: 0.05)
    try lookupExpect(cancelledCallbacks == 0, "cancellation must suppress already queued completion")
    count += 1
    func observedFetch(source: CompanyResearchSource) -> (cancel: () -> Void, released: () -> Bool) {
        let probe = LookupLifetimeProbe()
        let cancel = CompanySourceLookup.fetch(query: query, source: source, configuration: configuration) { [probe] _ in
            withExtendedLifetime(probe) {}
        }
        return (cancel, { [weak probe] in probe == nil })
    }
    LookupFixtureProtocol.handler = { $0.respond() }
    let observedSuccess = observedFetch(source: .h1b)
    lookupPump(until: observedSuccess.released)
    try lookupExpect(observedSuccess.released(), "delivery must release callback captures even while cancel closure is retained")
    observedSuccess.cancel()
    count += 1
    let observedQueued = observedFetch(source: .publicPay)
    try lookupExpect(!observedQueued.released(), "queued operation must retain its completion until delivery or cancel")
    observedQueued.cancel()
    try lookupExpect(observedQueued.released(), "cancel must release callback captures immediately")
    lookupPump(until: { false }, seconds: 0.02)
    count += 1
    try lookupExpect(callbackCount == 1, "late delegate events must never redeliver completion")
    LookupFixtureProtocol.handler = nil
    return count
}

#if COMPANY_LOOKUP_TRANSPORT_TEST_MAIN
@main
private enum CompanyLookupTransportTestMain {
    static func main() throws {
        print("Company lookup transport: \(try runCompanyLookupTransportChecks()) checks passed")
    }
}
#endif
