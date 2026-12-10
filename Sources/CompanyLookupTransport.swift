import Foundation

extension CompanySourceLookup {
    // Deliberately narrower than browser navigation policy: never cross providers.
    // This trusts the provider's DNS/infrastructure; it is not DNS pinning.
    static func allowsLookupURL(_ url: URL, source: CompanyResearchSource) -> Bool {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == "https", let host = parts.host?.lowercased(),
              parts.user == nil, parts.password == nil,
              parts.port == nil || parts.port == 443 else { return false }
        switch source {
        case .h1b: return host == "h1bdata.info" || host == "www.h1bdata.info"
        case .reportedCompensation: return host == "6figr.com" || host.hasSuffix(".6figr.com")
        case .publicPay: return false
        }
    }
    static func lookupConfiguration(from supplied: URLSessionConfiguration) -> URLSessionConfiguration {
        // Only the protocol seam is injectable. Never inherit background storage,
        // proxy overrides, credentials, cookies, or additional authentication headers.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = supplied.protocolClasses
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 20
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.httpAdditionalHeaders = nil
        return configuration
    }

    static func fetch(query: CompanyResearchQuery, source: CompanyResearchSource,
                      configuration: URLSessionConfiguration = .ephemeral,
                      completion: @escaping (Result<[CompanySourceMatch], Error>) -> Void) -> () -> Void {
        let operation = CompanyLookupOperation(query: query, source: source, completion: completion)
        operation.start(configuration: configuration)
        return { operation.cancel() }
    }
}

private final class CompanyLookupOperation: NSObject, URLSessionDataDelegate {
    private let query: CompanyResearchQuery
    private let source: CompanyResearchSource
    private let lock = NSRecursiveLock()
    private var session: URLSession?
    private var body = Data()
    private var finished = false
    private var cancelled = false
    private var completion: ((Result<[CompanySourceMatch], Error>) -> Void)?

    init(query: CompanyResearchQuery, source: CompanyResearchSource,
         completion: @escaping (Result<[CompanySourceMatch], Error>) -> Void) {
        self.query = query
        self.source = source
        self.completion = completion
    }

    func start(configuration: URLSessionConfiguration) {
        do {
            let request = try CompanySourceLookup.request(query: query, source: source)
            guard let url = request.url, CompanySourceLookup.allowsLookupURL(url, source: source) else {
                throw CompanySourceLookup.Failure.unavailable
            }
            let queue = OperationQueue()
            queue.maxConcurrentOperationCount = 1
            let session = URLSession(configuration: CompanySourceLookup.lookupConfiguration(from: configuration), delegate: self, delegateQueue: queue)
            self.session = session
            session.dataTask(with: request).resume()
        } catch { finish(.failure(error)) }
    }

    func cancel() {
        lock.lock(); defer { lock.unlock() }
        cancelled = true
        finished = true
        completion = nil
        session?.invalidateAndCancel()
        session = nil
        body.removeAll()
    }

    private func finish(_ result: Result<[CompanySourceMatch], Error>) {
        lock.lock(); defer { lock.unlock() }
        guard !finished else { return }
        finished = true
        session?.invalidateAndCancel()
        session = nil
        body.removeAll()
        DispatchQueue.main.async { [self] in
            lock.lock(); defer { lock.unlock() }
            guard !cancelled, let callback = completion else { return }
            completion = nil
            callback(result)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        lock.lock(); defer { lock.unlock() }
        guard !finished else { completionHandler(nil); return }
        guard let url = request.url, CompanySourceLookup.allowsLookupURL(url, source: source) else {
            completionHandler(nil)
            finish(.failure(CompanySourceLookup.Failure.unavailable))
            return
        }
        completionHandler(request)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask,
                    didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        lock.lock(); defer { lock.unlock() }
        guard !finished else { completionHandler(.cancel); return }
        guard let response = response as? HTTPURLResponse else {
            completionHandler(.cancel)
            finish(.failure(CompanySourceLookup.Failure.malformed))
            return
        }
        guard let url = response.url, CompanySourceLookup.allowsLookupURL(url, source: source) else {
            completionHandler(.cancel)
            finish(.failure(CompanySourceLookup.Failure.unavailable))
            return
        }
        guard response.statusCode == 200 else {
            completionHandler(.cancel)
            finish(.failure(CompanySourceLookup.Failure.http(response.statusCode)))
            return
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock(); defer { lock.unlock() }
        guard !finished else { return }
        guard data.count <= 2_000_000 - body.count else {
            finish(.failure(CompanySourceLookup.Failure.oversized))
            return
        }
        body.append(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock(); defer { lock.unlock() }
        guard !finished else { return }
        if let error = error { finish(.failure(error)); return }
        do { finish(.success(try CompanySourceLookup.parse(data: body, query: query, source: source))) }
        catch { finish(.failure(error)) }
    }
}
