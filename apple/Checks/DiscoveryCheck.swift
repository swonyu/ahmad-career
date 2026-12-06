import Foundation
import Darwin

/// Exercises the real discovery transport without opening a connection.
private final class DiscoveryStatusProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url, request.httpMethod == "GET",
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              url.absoluteString.hasPrefix(MobileApplicationPolicy.hostedServiceOrigin + "/api/discovery/"),
              ["/api/discovery/search", "/api/discovery/saudi-cv"].contains(parts.path),
              let query = parts.queryItems?.first(where: {
                  $0.name == (parts.path.hasSuffix("/saudi-cv") ? "title" : "q")
              })?.value else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        let status: Int, body: Data
        var headers: [String: String] = [:]
        switch query {
        case "Conflict empty":
            status = 409; body = Data()
        case "Conflict HTML":
            status = 409; body = Data("<p>Synthetic proxy response</p>".utf8)
        case "Conflict other code":
            status = 409; body = Data(#"{"error":{"code":"synthetic_conflict"}}"#.utf8)
        case "Conflict oversized":
            status = 409; body = Data(repeating: 32, count: 4 * 1_024 * 1_024 + 1)
        case "Temporary service failure":
            status = 503; body = Data(#"{"error":{"code":"discovery_changed"}}"#.utf8)
        case "Server search quota":
            status = 429; body = Data(); headers["Retry-After"] = "120"
        case "Server licensed feed quota" where parts.path.hasSuffix("/saudi-cv"):
            status = 429; body = Data(); headers["Retry-After"] = "300"
        case "Synthetic licensed feed" where parts.path.hasSuffix("/saudi-cv"):
            status = 200; body = Data(#"{"ok":true,"version":1,"status":"complete","jobs":[],"limited":false}"#.utf8)
        case "Second licensed page" where parts.path.hasSuffix("/saudi-cv") &&
            request.value(forHTTPHeaderField: "X-Career-Saudi-CV-Pages") == "2":
            let jobs = (1...61).map { index -> [String: Any] in
                ["id": "headcount:sa:\(index)", "sourceId": "headcount:sa", "sourceName": "Headcount Labs",
                 "provider": "headcount", "title": "Software Engineer", "company": "Example Employer",
                 "url": "https://careers.example.com/jobs/\(index)", "location": "Riyadh, Saudi Arabia",
                 "country": "SA", "summary": "", "checkedAt": "2026-12-05T12:00:00Z",
                 "stale": false, "autoApplySupported": false]
            }
            status = 200
            body = try! JSONSerialization.data(withJSONObject: [
                "ok": true, "version": 1, "status": "complete", "jobs": jobs, "limited": false
            ])
        case "Server search quota with no header":
            status = 429; body = Data()
        case "Server search quota with no wait":
            status = 429; body = Data(); headers["Retry-After"] = "0"
        default:
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if !body.isEmpty { client?.urlProtocol(self, didLoad: body) }
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

/// Sequential offline pages for the production Oracle downloader; every request is intercepted.
private final class OracleBoardProtocol: URLProtocol {
    struct Page {
        let offset: Int
        let body: Data
        init(offset: Int, total: Int, rows: [[String: Any]]) throws {
            self.offset = offset
            body = try JSONSerialization.data(withJSONObject: [
                "count": 1, "hasMore": false, "offset": 0, "limit": 200,
                "items": [["TotalJobsCount": total, "Offset": offset, "Limit": 100,
                           "SiteNumber": "CX_1", "requisitionList": rows]]
            ])
        }
    }
    private static let lock = NSLock()
    private static var pages: [Page] = []
    private static var requestCount = 0
    private static var servedOffsets: [Int] = []
    static func install(_ value: [Page]) {
        lock.lock(); defer { lock.unlock() }
        pages = value; requestCount = 0; servedOffsets = []
    }
    static var observed: (requests: Int, offsets: [Int]) {
        lock.lock(); defer { lock.unlock() }
        return (requestCount, servedOffsets)
    }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lock.lock()
        let index = Self.requestCount
        Self.requestCount += 1
        let page = index < Self.pages.count ? Self.pages[index] : nil
        Self.lock.unlock()
        guard let page, let url = request.url, request.httpMethod == "GET", request.httpBody == nil,
              request.value(forHTTPHeaderField: "Accept") == "application/json",
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme == "https", parts.host == "oracle-fixture.example.invalid",
              parts.path == "/hcmRestApi/resources/latest/recruitingCEJobRequisitions",
              let items = parts.queryItems, items.count == 3,
              items.contains(URLQueryItem(name: "onlyData", value: "true")),
              items.contains(URLQueryItem(name: "expand", value: "requisitionList")),
              items.contains(URLQueryItem(name: "finder",
                value: "findReqs;siteNumber=CX_1,limit=100,offset=\(page.offset),sortBy=POSTING_DATES_DESC")) else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        Self.lock.lock(); Self.servedOffsets.append(page.offset); Self.lock.unlock()
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json", "Content-Length": String(page.body.count)])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: page.body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

private final class PublicPostingDetailProtocol: URLProtocol {
    static var body = Data()
    static var expectedURL = ""
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard request.url?.absoluteString == Self.expectedURL,
              request.httpMethod == "GET", request.httpBody == nil,
              request.value(forHTTPHeaderField: "Authorization") == nil,
              request.value(forHTTPHeaderField: "Cookie") == nil else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200,
            httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@MainActor
private final class DiscoveryStub: CareerDiscoveryServing {
    var directory: DiscoveryCatalog
    var catalogCalls = 0
    var catalogFailure = false
    var calls: [(DiscoveryQuery, String?)] = []
    var licensedCVJobs: [DiscoveryJob]?
    var latestLicensedTitles: [String] = []
    var handle: (DiscoveryQuery, String?) async throws -> DiscoveryPage
    init(_ fixture: DiscoveryPage) {
        directory = DiscoveryCatalog(ok: true, version: 1, defaultSources: [fixture.sources[0].id],
            sources: fixture.sources.map { DiscoverySource(id: $0.id, name: $0.name, provider: $0.provider,
                region: $0.id.contains(":eu:") ? "eu" : "global", board: "example-board", boardUrl: $0.boardUrl) },
            limits: DiscoveryLimits(maxSources: 4, pageSize: 50, maxJobsPerSource: 500), notice: "Synthetic directory")
        handle = { _, _ in fixture }
    }
    func catalog() async throws -> DiscoveryCatalog {
        catalogCalls += 1
        if catalogFailure { throw URLError(.cannotConnectToHost) }
        return directory
    }
    func search(_ query: DiscoveryQuery, cursor: String?) async throws -> DiscoveryPage {
        calls.append((query, cursor)); return try await handle(query, cursor)
    }
    func saudiCVFeed(titles: [String]) async throws -> SaudiCVFeedPage? {
        latestLicensedTitles = titles
        return licensedCVJobs.map { SaudiCVFeedPage(ok: true, version: 1, status: "complete", jobs: $0, limited: false) }
    }
}
@MainActor
private final class DiscoveryGate {
    var started = false
    var continuation: CheckedContinuation<DiscoveryPage, Error>?
    func wait() async throws -> DiscoveryPage {
        try await withCheckedThrowingContinuation { continuation = $0; started = true }
    }
    func finish(_ page: DiscoveryPage) { continuation?.resume(returning: page); continuation = nil }
}
@MainActor
private final class DiscoverySuite {
    var assertions = 0
    var scenarios = 0
    var folders: [URL] = []
    let fixture: DiscoveryPage
    init(_ fixture: DiscoveryPage) { self.fixture = fixture }
    func check(_ value: @autoclosure () -> Bool, _ message: String) throws {
        guard value() else { throw DiscoveryFailure(message: "FAILED: " + message) }; assertions += 1
    }
    func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<2_000 { if condition() { return }; await Task.yield() }
        throw DiscoveryFailure(message: "Timed out waiting for discovery fixture")
    }
    func store(_ service: DiscoveryStub) -> (CareerDiscoveryStore, URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("career-discovery-" + UUID().uuidString)
        folders.append(folder)
        let file = folder.appendingPathComponent("discovery.json")
        return (CareerDiscoveryStore(file: file, service: service), file)
    }
    func page(jobs: [DiscoveryJob]? = nil, status: String? = nil, cursor: String? = nil) -> DiscoveryPage {
        DiscoveryPage(ok: true, version: 1, generatedAt: fixture.generatedAt, status: status ?? fixture.status,
            jobs: jobs ?? fixture.jobs, sources: fixture.sources, nextCursor: cursor, totalMatches: fixture.totalMatches,
            limited: fixture.limited, notice: fixture.notice)
    }
    private let historySource = "lever:global:synthetic-history"
    private func historyJob(_ number: Int, source: String = "lever:global:synthetic-history") -> DiscoveryJob {
        let posting = "20000000-0000-4000-8000-" + String(format: "%012d", number)
        return DiscoveryJob(id: source + ":" + posting, sourceId: source, sourceName: "Synthetic history board", provider: "lever",
            title: "Synthetic designer \(number)", company: "Synthetic employer", url: "https://jobs.lever.co/" + String(source.split(separator: ":").last!) + "/" + posting,
            location: "Toronto", country: "CA", remote: false, summary: "Fictional history observation only", publishedAt: nil, updatedAt: nil,
            checkedAt: fixture.generatedAt, stale: false)
    }
    private func historyStatus(_ count: Int, source: String = "lever:global:synthetic-history", status: String = "fresh", limited: Bool = false,
                               error: DiscoveryProviderIssue? = nil) -> DiscoverySourceStatus {
        DiscoverySourceStatus(id: source, name: "Synthetic history board", provider: "lever", boardUrl: "https://jobs.lever.co/" + String(source.split(separator: ":").last!),
            status: status, checkedAt: fixture.generatedAt, availableCount: count, matchedCount: count, limited: limited, error: error)
    }
    private func historyPage(_ numbers: [Int], matched: Int? = nil, cursor: String? = nil, source: String = "lever:global:synthetic-history",
                             status: String = "fresh", limited: Bool = false, error: DiscoveryProviderIssue? = nil) -> DiscoveryPage {
        DiscoveryPage(ok: true, version: 1, generatedAt: fixture.generatedAt, status: status == "unavailable" ? "unavailable" : status == "stale" || limited || error != nil ? "partial" : "complete",
            jobs: numbers.map { historyJob($0, source: source) }, sources: [historyStatus(matched ?? numbers.count, source: source, status: status, limited: limited, error: error)],
            nextCursor: cursor, totalMatches: matched ?? numbers.count, limited: limited, notice: "Synthetic history coverage")
    }
    private func runPagingFailureChecks() async throws {
        let wire = CareerDiscoveryClient(protocolClasses: [DiscoveryStatusProtocol.self])
        for words in ["Conflict empty", "Conflict HTML", "Conflict other code", "Conflict oversized"] {
            let service = DiscoveryStub(fixture); let (model, file) = store(service)
            model.query = DiscoveryQuery(keywords: words)
            service.handle = { _, _ in self.page(cursor: "expired-cursor") }
            await model.search()
            try check(model.canLoadMore, "The initial cursor is available before a paginated conflict")
            let history = model.searchHistory
            service.handle = { query, cursor in try await wire.search(query, cursor: cursor) }
            await model.search(more: true)
            try check(model.jobs == fixture.jobs && model.searchHistory == history && model.page?.sources.map(\.id) == fixture.sources.map(\.id),
                "A paginated HTTP conflict preserves the exact prior jobs, boards, and history")
            try check(model.page?.nextCursor == nil && !model.canLoadMore && model.needsNewSearch && model.canRetrySubmittedSearch,
                "Every paginated HTTP 409 invalidates the cursor independent of its body")
            try check(model.error == "These results changed while you were browsing. Start a new search; the previous results are still here.",
                "The conflict explains that the previous results were kept and a new search is required")
            let reopened = CareerDiscoveryStore(file: file, service: service)
            try check(reopened.jobs == fixture.jobs && reopened.page?.nextCursor == nil && !reopened.canLoadMore,
                "The invalidated token stays cleared after reopening saved results")
            let callsAfterConflict = service.calls.count
            await model.search(more: true)
            try check(service.calls.count == callsAfterConflict, "More cannot send an expired cursor twice")
            service.handle = { _, _ in self.page() }
            await model.retrySubmittedSearch()
            try check(service.calls.last?.1 == nil && service.calls.count == callsAfterConflict + 1 && !model.needsNewSearch,
                "Retry starts the submitted search without the expired cursor")
            scenarios += 1
        }
        for (words, more) in [("Temporary service failure", true), ("Conflict empty", false)] {
            let service = DiscoveryStub(fixture); let (model, _) = store(service)
            model.query = DiscoveryQuery(keywords: words)
            service.handle = { _, _ in self.page(cursor: "still-valid-cursor") }
            await model.search()
            service.handle = { query, cursor in try await wire.search(query, cursor: cursor) }
            await model.search(more: more)
            try check(model.jobs == fixture.jobs && model.page?.nextCursor == "still-valid-cursor" && model.canLoadMore && !model.needsNewSearch,
                "A 503 body or a first-page 409 cannot invalidate a prior pagination cursor")
            try check(model.error == "The discovery service is unavailable. Your saved opportunities are still on this phone.",
                "A first-page conflict or temporary failure does not claim the old cursor changed")
            scenarios += 1
        }
        for more in [false, true] {
            let service = DiscoveryStub(fixture); let (model, file) = store(service)
            service.handle = { _, _ in self.historyPage([1, 2]) }; await model.search()
            service.handle = { _, _ in self.historyPage([2, 3], matched: 3, cursor: "prior-page") }; await model.search()
            let earlierJobs = model.jobs, earlierHistory = model.searchHistory, earlierResult = model.searchNewResult
            let earlierTime = model.page?.generatedAt, earlierSources = model.page?.sources.map(\.id)
            let earlierBytes = try Data(contentsOf: file)
            model.showNewOnly = true
            service.handle = { _, _ in self.historyPage([], status: "unavailable") }; await model.search(more: more)
            try check(model.jobs == earlierJobs && model.searchHistory == earlierHistory && model.searchNewResult == earlierResult && model.showNewOnly,
                "An all-board outage keeps the earlier results and their New-only comparison")
            try check(model.page?.generatedAt == earlierTime && model.page?.sources.map(\.id) == earlierSources && model.page?.status == "complete",
                "An all-board outage cannot replace the provenance attached to retained results")
            try check(model.restoredResults && !model.canLoadMore && model.canRetrySubmittedSearch,
                "An outage labels earlier results and offers a fresh retry instead of paging")
            let saved = try Data(contentsOf: file)
            try check(saved == earlierBytes, "An all-board outage cannot replace the earlier saved result snapshot")
            service.handle = { _, _ in self.historyPage([3, 4]) }; await model.retrySubmittedSearch()
            try check(!model.restoredResults && model.searchNewResult?.newIds == [historyJob(4).id] && service.calls.last?.1 == nil,
                "Recovery uses a fresh request and compares with the last persisted observation")
            scenarios += 1
        }
    }

    private func runSharedSearchCooldownCheck() async throws {
        let name = "career.discovery.check." + UUID().uuidString
        guard let defaults = UserDefaults(suiteName: name) else {
            throw DiscoveryFailure(message: "The isolated cooldown preferences could not be created.")
        }
        defer { defaults.removePersistentDomain(forName: name) }
        func failure(_ words: String, using wire: CareerDiscoveryClient) async throws -> DiscoveryFailure {
            do { _ = try await wire.search(DiscoveryQuery(keywords: words), cursor: nil) }
            catch let issue as DiscoveryFailure { return issue }
            throw DiscoveryFailure(message: "The HTTP cooldown fixture should not return a page.")
        }
        let wire = CareerDiscoveryClient(protocolClasses: [DiscoveryStatusProtocol.self], cooldownDefaults: defaults)
        let started = Date()
        let first = try await failure("Server search quota", using: wire)
        guard let deadline = first.retryAfter else { throw DiscoveryFailure(message: "HTTP 429 did not keep its deadline.") }
        try check(first.statusCode == 429 && deadline >= started.addingTimeInterval(120),
                  "The public request budget captures the full provider deadline")
        let relaunched = CareerDiscoveryClient(protocolClasses: [DiscoveryStatusProtocol.self], cooldownDefaults: defaults)
        let blocked = try await failure("Temporary service failure", using: relaunched)
        try check(blocked.statusCode == 429 && blocked.retryAfter == deadline,
                  "Another query still gets the same deadline after reopening instead of reaching its synthetic HTTP 503")
        do {
            _ = try await relaunched.catalog()
            throw DiscoveryFailure(message: "The transport fixture has no source-catalog response.")
        } catch let error as URLError {
            try check(error.code == .unsupportedURL, "The source directory can still reach its transport during the search cooldown")
        }

        let licensed = try await relaunched.saudiCVFeed(titles: ["Synthetic licensed feed"])
        try check(licensed?.status == "complete", "The public search hold does not stop the licensed feed")
        let continued = try await relaunched.saudiCVFeed(titles: ["Second licensed page"])
        try check(continued?.jobs.count == 61 && continued?.limited == false,
                  "The iPhone opts into pagination and accepts complete results past the first 60")
        let licensedStarted = Date()
        let licensedDeadline: Date
        do {
            _ = try await relaunched.saudiCVFeed(titles: ["Server licensed feed quota"])
            throw DiscoveryFailure(message: "The licensed fixture should return HTTP 429.")
        } catch let issue as DiscoveryFailure {
            guard issue.statusCode == 429, let retry = issue.retryAfter else { throw issue }
            licensedDeadline = retry
        }
        try check(licensedDeadline >= licensedStarted.addingTimeInterval(300), "The licensed feed retains its own provider deadline")
        let reopenedBoth = CareerDiscoveryClient(protocolClasses: [DiscoveryStatusProtocol.self], cooldownDefaults: defaults)
        do {
            _ = try await reopenedBoth.saudiCVFeed(titles: ["Synthetic licensed feed"])
            throw DiscoveryFailure(message: "The licensed hold should prevent the successful transport fixture.")
        } catch let issue as DiscoveryFailure {
            try check(issue.statusCode == 429 && issue.retryAfter == licensedDeadline,
                      "A different CV still honors the original licensed-feed deadline after reopening")
        }
        let stillPublic = try await failure("Temporary service failure", using: reopenedBoth)
        try check(stillPublic.retryAfter == deadline, "The longer licensed-feed hold never extends the public search hold")
        defaults.set(Date().addingTimeInterval(-1), forKey: "career.discovery.saudiCV.retryAfter")
        let afterLicensedHold = CareerDiscoveryClient(protocolClasses: [DiscoveryStatusProtocol.self], cooldownDefaults: defaults)
        let resumed = try await afterLicensedHold.saudiCVFeed(titles: ["Synthetic licensed feed"])
        try check(resumed?.status == "complete", "The licensed feed reaches the service again after its deadline")

        let separate = CareerDiscoveryClient(protocolClasses: [DiscoveryStatusProtocol.self])
        let zero = try await failure("Server search quota with no wait", using: separate)
        let unblocked = try await failure("Temporary service failure", using: separate)
        try check(zero.statusCode == 429 && unblocked.statusCode == 503,
                  "An explicit zero-second delay permits another search")
        let fallbackStarted = Date()
        let fallback = try await failure("Server search quota with no header", using: separate)
        try check(fallback.statusCode == 429 && (fallback.retryAfter ?? .distantPast) >= fallbackStarted.addingTimeInterval(60),
                  "An HTTP 429 without a Retry-After value falls back to one service window")
        scenarios += 1
    }
    private func runHistoryChecks() async throws {
        let query = DiscoveryQuery(keywords: "Designer", location: "Toronto")
        let empty = DiscoverySearchHistory()
        func evaluate(_ history: DiscoverySearchHistory, _ page: DiscoveryPage, jobs: [DiscoveryJob]? = nil,
                      query value: DiscoveryQuery? = nil, previous: DiscoveryNewResult? = nil, now: Int64 = 100) -> (history: DiscoverySearchHistory, result: DiscoveryNewResult?, sources: [String]) {
            DiscoveryHistoryPolicy.evaluate(history: history, query: value ?? query, page: page, jobs: jobs ?? page.jobs, now: now, previous: previous)
        }
        let first = evaluate(empty, historyPage([1, 2]))
        do {
            let page = historyPage([2, 3])
            let compared = evaluate(first.history, page)
            let result = compared.result!
            try check(DiscoveryHistoryPolicy.valid(result, query: query, sources: compared.sources, jobs: page.jobs, history: compared.history),
                "A genuine new marker has matching selected and compared board evidence")
            var noComparison = result; noComparison.comparedSourceIds = []
            try check(!DiscoveryHistoryPolicy.valid(noComparison, query: query, sources: compared.sources, jobs: page.jobs, history: compared.history),
                "A selected board alone cannot authorize a new marker without comparison evidence")
            var missingObservation = compared.history
            missingObservation.searches[0].boards[0].seenIds.removeAll { $0 == historyJob(3).id }
            try check(!DiscoveryHistoryPolicy.valid(result, query: query, sources: compared.sources, jobs: page.jobs, history: missingObservation),
                "A new marker needs the retained observation in its board baseline")
            var unready = compared.history; unready.searches[0].boards[0].ready = false
            try check(!DiscoveryHistoryPolicy.valid(result, query: query, sources: compared.sources, jobs: page.jobs, history: unready),
                "An unready board cannot justify a new marker")
            var noNewRoles = result; noNewRoles.newIds = []
            try check(DiscoveryHistoryPolicy.valid(noNewRoles, query: query, sources: compared.sources, jobs: page.jobs, history: compared.history),
                "A completed comparison can legitimately contain zero new roles")
            try check(!DiscoveryHistoryPolicy.valid(noNewRoles, query: query, sources: compared.sources, jobs: page.jobs, history: unready),
                "Zero new roles must not present a comparison for an unready board")
            var missingBoard = compared.history; missingBoard.searches[0].boards = []
            try check(!DiscoveryHistoryPolicy.valid(noNewRoles, query: query, sources: compared.sources, jobs: page.jobs, history: missingBoard),
                "A missing board cannot provide comparison coverage, even with no new markers")
            var foreign = compared.history
            foreign.searches[0].boards.append(.init(sourceId: "lever:global:other-history", seenIds: [], ready: true))
            try check(!DiscoveryHistoryPolicy.valid(result, query: query, sources: compared.sources, jobs: page.jobs, history: foreign),
                "Unrelated boards cannot be hidden behind an otherwise matching query key")
            var reset = result; reset.baselineReset = true
            try check(DiscoveryHistoryPolicy.valid(reset, query: query, sources: compared.sources, jobs: page.jobs, history: compared.history)
                && DiscoveryHistoryPolicy.restoredResult(reset)?.newIds.isEmpty == true
                && DiscoveryHistoryPolicy.restoredResult(reset)?.comparedSourceIds.isEmpty == true,
                "Existing readable legacy resets remain readable but their markers never become visible")
            scenarios += 1
        }
        do {
            let alias = DiscoveryQuery(sources: ["https://jobs.lever.co/synthetic-history/", "https://boards.greenhouse.io/synthetic-second"], keywords: "  DÉSİGNER ", location: " Montréal ")
            let canonical = DiscoveryQuery(sources: ["greenhouse:synthetic-second", historySource], keywords: "designer", location: "montreal")
            try check(DiscoveryHistoryPolicy.key(for: alias, sourceIDs: []) == DiscoveryHistoryPolicy.key(for: canonical, sourceIDs: []),
                      "History keys share canonical aliases/order and the server NFKD/mark/case fold")
            try check(DiscoveryHistoryPolicy.key(for: query, sourceIDs: [historySource]) != DiscoveryHistoryPolicy.key(for: query, sourceIDs: ["lever:global:other-history"]),
                      "Default board keys use the actual returned sources, not a catalog assumption")
            for changed in [DiscoveryQuery(keywords: "Nurse", location: "Toronto"), DiscoveryQuery(keywords: "Designer", location: "Amman"), DiscoveryQuery(keywords: "Designer", location: "Toronto", remoteOnly: true)] {
                try check(DiscoveryHistoryPolicy.key(for: query, sourceIDs: [historySource]) != DiscoveryHistoryPolicy.key(for: changed, sourceIDs: [historySource]), "Changed filters isolate the baseline")
            }
            scenarios += 1
        }
        do {
            try check(first.result?.newIds.isEmpty == true && first.history.searches[0].boards[0].ready && first.sources == [historySource], "The first complete default-source observation is silent")
            let next = evaluate(first.history, historyPage([2, 3]))
            try check(next.result?.newIds == [historyJob(3).id], "A/B to B/C marks only C")
            let reordered = evaluate(next.history, historyPage([3, 2]))
            let returned = evaluate(reordered.history, historyPage([1, 2]))
            try check(reordered.result?.newIds.isEmpty == true && returned.result?.newIds.isEmpty == true, "Ordering or disappearance/reappearance never replaces the seen-ID union")
            try check(first.history.searches[0].boards[0].seenIds == [historyJob(1).id, historyJob(2).id], "Pure evaluation leaves the input history unchanged")
            scenarios += 1
        }
        do {
            let partial = evaluate(empty, historyPage([1], matched: 2, cursor: "more"))
            try check(!partial.history.searches[0].boards[0].ready && partial.result?.pendingSourceIds == [historySource], "An incomplete first page does not establish a baseline")
            let complete = evaluate(partial.history, historyPage([2]))
            let returned = evaluate(complete.history, historyPage([1, 3]))
            try check(complete.result?.newIds.isEmpty == true && returned.result?.newIds == [historyJob(3).id], "IDs observed before readiness remain remembered even if absent from the first complete search")
            let more = evaluate(partial.history, historyPage([1, 2]), previous: partial.result)
            try check(more.result?.newIds.isEmpty == true && more.result?.baselinedSourceIds == [historySource], "Completing the first paged baseline stays silent")
            let changed = evaluate(first.history, historyPage([2, 3], matched: 3, cursor: "more"))
            let later = evaluate(changed.history, historyPage([2, 3, 4]), previous: changed.result)
            try check(later.result?.newIds == [historyJob(3).id, historyJob(4).id], "More retains earlier new IDs and compares additional accumulated jobs")
            scenarios += 1
        }
        do {
            for failed in [historyPage([2, 3], status: "stale"), historyPage([], status: "unavailable"), historyPage([2, 3], error: .init(code: "synthetic_failure", message: "Synthetic outage"))] {
                let value = evaluate(first.history, failed)
                try check(value.history.searches[0].boards == first.history.searches[0].boards && value.result?.newIds.isEmpty == true,
                          "A stale, unavailable or errored board cannot change its previous successful history")
                try check(evaluate(value.history, historyPage([2, 3])).result?.newIds == [historyJob(3).id], "Outage recovery compares with the retained baseline, not an empty board")
            }
            let limited = evaluate(empty, historyPage([1, 2], limited: true))
            let mature = evaluate(first.history, historyPage([2, 3], limited: true))
            try check(!limited.history.searches[0].boards[0].ready && mature.result?.newIds == [historyJob(3).id] && mature.result?.coverageLimited == true,
                      "Limited coverage remains pending initially, while mature observed IDs carry an explicit partial-coverage result")
            scenarios += 1
        }
        do {
            var history = empty
            for number in 0..<8 { history = evaluate(history, historyPage([1]), query: DiscoveryQuery(keywords: "role-\(number)"), now: Int64(number)).history }
            let ninth = evaluate(history, historyPage([2]), query: DiscoveryQuery(keywords: "role-8"), now: 8)
            try check(ninth.history.searches.count == 8 && ninth.result?.baselineReset == true && ninth.result?.newIds.isEmpty == true, "Query overflow evicts a whole old baseline and reports a silent reset")
            var full = first.history
            full.searches[0].boards[0].seenIds = (1...1_000).map { historyJob($0).id }
            let reset = evaluate(full, historyPage([1_001]))
            try check(reset.history.searches[0].boards[0].seenIds == [historyJob(1_001).id] && reset.result?.baselineReset == true && reset.result?.newIds.isEmpty == true && reset.result?.comparedSourceIds.isEmpty == true,
                      "Per-board overflow resets the whole baseline without trimming selected older IDs")
            let later = evaluate(reset.history, historyPage([1_001, 1_002]), previous: reset.result)
            try check(later.result?.baselineReset == true && later.result?.newIds.isEmpty == true && later.result?.comparedSourceIds.isEmpty == true, "A reset stays silent for the entire More cycle")
            var duplicated = first.history; duplicated.searches.append(duplicated.searches[0])
            try check(!DiscoveryHistoryPolicy.valid(duplicated) && evaluate(duplicated, historyPage([2, 3])).result?.baselineReset == true,
                      "Invalid imported history cannot become a selectively repaired baseline")
            let mismatched = DiscoverySearchHistory(searches: [.init(key: first.result!.key, lastUsedAt: 1, boards: (0..<4).map {
                .init(sourceId: "lever:global:unrelated-\($0)", seenIds: [], ready: true)
            })])
            let repaired = evaluate(mismatched, historyPage([1, 2]))
            try check(repaired.result?.baselineReset == true && repaired.result?.newIds.isEmpty == true
                && repaired.history.searches[0].boards.map(\.sourceId) == [historySource],
                      "An opaque imported key with unrelated boards resets the entire query instead of adding a fifth board")
            scenarios += 1
        }
        do {
            let sources = (0..<4).map { "lever:global:synthetic-history-\($0)" }
            let allJobs = sources.flatMap { source in (1...500).map { historyJob($0, source: source) } }
            let response = DiscoveryPage(ok: true, version: 1, generatedAt: fixture.generatedAt, status: "complete", jobs: Array(allJobs.prefix(50)),
                sources: sources.map { historyStatus(500, source: $0) }, nextCursor: nil, totalMatches: 2_000, limited: false, notice: "Synthetic accumulated native pages")
            let key = DiscoveryHistoryPolicy.key(for: query, sourceIDs: sources)!
            let old = DiscoverySearchHistory(searches: [.init(key: key, lastUsedAt: 1, boards: sources.map { .init(sourceId: $0, seenIds: [], ready: true) })])
            let complete = evaluate(old, response, jobs: allJobs)
            try check(DiscoveryPolicy.maximumStoredJobs == 2_000 && complete.result?.newIds.count == 2_000 && DiscoveryHistoryPolicy.valid(complete.history),
                      "Native accumulated results retain their existing 2000-job cap while each board/history stays bounded")
            try check(DiscoveryHistoryPolicy.valid(complete.result!, query: query, sources: sources.sorted(), jobs: allJobs, history: complete.history), "The bounded native result validates with all accumulated identities")
            var global = complete.history
            var other = global.searches[0]; other.key = DiscoveryHistoryPolicy.key(for: DiscoveryQuery(keywords: "Other role"), sourceIDs: sources)!; other.lastUsedAt = 0
            global.searches.append(other)
            let changedJob = historyJob(501, source: sources[0])
            let changedPage = DiscoveryPage(ok: true, version: 1, generatedAt: fixture.generatedAt, status: "complete", jobs: [changedJob],
                sources: sources.map { historyStatus($0 == sources[0] ? 1 : 0, source: $0) }, nextCursor: nil, totalMatches: 1, limited: false, notice: "Synthetic history limit")
            let bounded = evaluate(global, changedPage)
            try check(bounded.history.searches.count == 1 && bounded.history.searches[0].key == key && bounded.result?.baselineReset == true
                && bounded.result?.newIds.isEmpty == true && bounded.result?.comparedSourceIds.isEmpty == true && bounded.history.searches[0].boards.reduce(0, { $0 + $1.seenIds.count }) == 2_001,
                      "The 4000-ID limit covers all queries and evicts an entire older query without trimming the current board")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(historyPage([1, 2])); let (model, _) = store(service)
            model.query = query; await model.search()
            try check(!model.showsCompactZeroNewComparison, "A first baseline does not claim a completed zero-new comparison")
            service.handle = { _, _ in self.historyPage([2, 3]) }; await model.search()
            try check(model.newJobCount == 1 && !model.showsCompactZeroNewComparison,
                      "A genuinely new result keeps the full comparison controls")
            service.handle = { _, _ in self.historyPage([3, 2]) }; await model.search()
            try check(model.newJobCount == 0 && model.showsCompactZeroNewComparison && model.visibleJobs.count == 2,
                      "Only the complete, unfiltered zero-new comparison condenses to its count")
            model.showNewOnly = true
            try check(model.newJobCount == 0 && model.showNewOnly && !model.showsCompactZeroNewComparison && model.visibleJobs.isEmpty,
                      "A selected zero-new filter keeps its reset controls available")
            model.showNewOnly = false
            try check(model.showsCompactZeroNewComparison && model.visibleJobs.count == 2,
                      "Clearing the selected filter restores all results and the compact count")
            service.handle = { _, _ in self.historyPage([3, 2], matched: 3, cursor: "more") }; await model.search()
            try check(model.searchNewResult?.coverageLimited == true && !model.showsCompactZeroNewComparison,
                      "Incomplete comparison coverage keeps the explanation and filter visible")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(historyPage([1, 2])); let (model, _) = store(service)
            model.query = query; await model.search()
            service.handle = { _, _ in self.historyPage([2, 3], matched: 3, cursor: "more") }; await model.search()
            model.showNewOnly = true; service.handle = { _, _ in self.historyPage([4], matched: 3) }; await model.search(more: true)
            try check(model.searchNewResult?.newIds == [historyJob(3).id, historyJob(4).id] && model.showNewOnly && model.visibleJobs.count == 2 && model.jobs.count == 3,
                      "The actual native More path retains frozen earlier markers and the local New-only choice")
            scenarios += 1
        }
        do {
            // Establish a mature baseline, then load the same search with the
            // entire board history at capacity. More adds one genuinely new ID.
            let service = DiscoveryStub(historyPage([1, 2]))
            let (seed, file) = store(service)
            seed.query = query; await seed.search()
            let backup = try seed.exportSnapshot()
            var full = try JSONSerialization.jsonObject(with: backup) as! [String: Any]
            var history = full["searchHistory"] as! [String: Any]
            var searches = history["searches"] as! [[String: Any]]
            var boards = searches[0]["boards"] as! [[String: Any]]
            boards[0]["seenIds"] = (1...1_000).map { historyJob($0).id }
            searches[0]["boards"] = boards; history["searches"] = searches; full["searchHistory"] = history
            let fullBytes = try JSONSerialization.data(withJSONObject: full)
            try seed.importSnapshot(fullBytes)
            service.handle = { _, _ in self.historyPage([1, 2], matched: 3, cursor: "more") }; await seed.search()
            try check(seed.hasSearchComparison && seed.searchNewResult?.baselineReset == false, "A mature baseline permits the local comparison before the cap")
            seed.showNewOnly = true
            service.handle = { _, _ in self.historyPage([1_001], matched: 3) }; await seed.search(more: true)
            try check(seed.searchNewResult?.baselineReset == true && seed.searchNewResult?.comparedSourceIds.isEmpty == true
                && seed.newJobIDs.isEmpty && !seed.hasSearchComparison && !seed.showNewOnly && seed.visibleJobs.count == 3,
                "A board-cap reset during More clears badges, comparison controls and New-only filtering")
            let reopened = CareerDiscoveryStore(file: file, service: service)
            try check(reopened.searchNewResult?.baselineReset == true && !reopened.hasSearchComparison && reopened.visibleJobs.count == 3,
                "Restart preserves the reset notice without suppressing any of the accumulated jobs")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(historyPage([1, 2]))
            let (seed, file) = store(service)
            seed.query = query; await seed.search()
            service.handle = { _, _ in self.historyPage([2, 3]) }; await seed.search()
            let backup = try seed.exportSnapshot()
            var legacy = try JSONSerialization.jsonObject(with: backup) as! [String: Any]
            var result = legacy["newResult"] as! [String: Any]
            result["baselineReset"] = true; result["coverageLimited"] = false; legacy["newResult"] = result
            let legacyBytes = try JSONSerialization.data(withJSONObject: legacy)
            try CareerDiscoveryStore.validateBackup(legacyBytes)
            try legacyBytes.write(to: file, options: .atomic)
            let reopened = CareerDiscoveryStore(file: file, service: service)
            try check(!reopened.savedSearchRestoreBlocked && reopened.searchNewResult?.baselineReset == true
                && reopened.searchNewResult?.coverageLimited == true && reopened.searchNewResult?.comparedSourceIds.isEmpty == true
                && reopened.newJobIDs.isEmpty && !reopened.hasSearchComparison && !reopened.showNewOnly
                && reopened.visibleJobs.map(\.id) == [historyJob(2).id, historyJob(3).id],
                "Legacy reset snapshots are accepted but never display obsolete counts or badges")
            let retainedBytes = try Data(contentsOf: file)
            try check(retainedBytes == legacyBytes, "Reading legacy reset metadata does not rewrite original stored bytes")
            let imported = store(service).0
            try imported.importSnapshot(legacyBytes)
            try check(imported.searchNewResult == reopened.searchNewResult && imported.visibleJobs == reopened.visibleJobs,
                "Legacy import and restart agree on safe reset presentation")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(historyPage([1, 2])); let (model, file) = store(service)
            model.query = query; await model.search()
            service.handle = { _, _ in self.historyPage([2, 3]) }; await model.search()
            let retainedHistory = model.searchHistory, retainedResult = model.searchNewResult, retainedJobs = model.jobs, calls = service.calls.count
            model.showNewOnly = true
            try check(model.visibleJobs.map(\.id) == [historyJob(3).id] && model.jobs.count == 2 && service.calls.count == calls, "The native New-only toggle filters locally without dropping results or making a request")
            model.query = DiscoveryQuery(sources: ["lever:global:other-history"], keywords: "Unsent new draft", location: "Amman")
            service.handle = { _, _ in self.historyPage([], source: "lever:global:other-history", status: "unavailable") }; await model.search()
            try check(model.jobs == retainedJobs && model.searchHistory == retainedHistory && model.searchNewResult == retainedResult && model.storageNotice == nil,
                      "Failed coverage from another board keeps the successful default-source markers and history")
            let reopened = CareerDiscoveryStore(file: file, service: service)
            try check(reopened.jobs == retainedJobs && reopened.searchHistory == retainedHistory && reopened.searchNewResult == retainedResult && reopened.newJobCount == 1
                && reopened.query == model.query && reopened.page?.sources.first?.id == historySource && !reopened.savedSearchRestoreBlocked,
                      "Restart retains the earlier employer coverage alongside the newer unsent draft")
            let backup = try reopened.exportSnapshot(), imported = store(service).0
            try imported.importSnapshot(backup)
            try check(imported.searchHistory == retainedHistory && imported.searchNewResult == retainedResult && imported.jobs == retainedJobs, "Workspace export/import retains exact historical markers and their successful source identity")
            var priorEnvelope = try JSONSerialization.jsonObject(with: backup) as! [String: Any]
            let unavailable = historyPage([], source: "lever:global:other-history", status: "unavailable")
            priorEnvelope["page"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(unavailable))
            let olderSnapshot = store(service).0
            try olderSnapshot.importSnapshot(JSONSerialization.data(withJSONObject: priorEnvelope))
            try check(olderSnapshot.jobs == retainedJobs && olderSnapshot.searchHistory == retainedHistory && olderSnapshot.searchNewResult == retainedResult,
                      "An older saved search with an unavailable coverage envelope still validates its earlier default-source result")
            var legacy = try JSONSerialization.jsonObject(with: backup) as! [String: Any]
            for key in ["searchHistory", "newResult", "lastSearchSourceIds"] { legacy.removeValue(forKey: key) }
            let old = store(service).0; try old.importSnapshot(JSONSerialization.data(withJSONObject: legacy))
            try check(old.searchHistory.searches.isEmpty && old.searchNewResult == nil && old.jobs == retainedJobs, "An older snapshot without history opens unchanged and does not invent new markers")
            var malformed = try JSONSerialization.jsonObject(with: backup) as! [String: Any]
            var invalidResult = malformed["newResult"] as! [String: Any]; invalidResult["newIds"] = ["another-owner-or-unobserved-id"]; malformed["newResult"] = invalidResult
            var rejected = false
            do { try CareerDiscoveryStore.validateBackup(JSONSerialization.data(withJSONObject: malformed)) } catch { rejected = true }
            try check(rejected, "Imported new markers must be a subset of retained successful jobs")
            var unsupported = try JSONSerialization.jsonObject(with: backup) as! [String: Any]
            var unsupportedResult = unsupported["newResult"] as! [String: Any]
            unsupportedResult["comparedSourceIds"] = []; unsupported["newResult"] = unsupportedResult
            let unsupportedBytes = try JSONSerialization.data(withJSONObject: unsupported)
            var unsupportedRejected = false
            do { try CareerDiscoveryStore.validateBackup(unsupportedBytes) } catch { unsupportedRejected = true }
            try check(unsupportedRejected, "Backup validation rejects a retained job marker without comparison evidence")
            let beforeInvalidImport = try JSONSerialization.jsonObject(with: imported.exportSnapshot()) as! NSDictionary
            var importRejected = false
            do { try imported.importSnapshot(unsupportedBytes) } catch { importRejected = true }
            let afterInvalidImport = try JSONSerialization.jsonObject(with: imported.exportSnapshot()) as! NSDictionary
            try check(importRejected && beforeInvalidImport == afterInvalidImport,
                "Rejected comparison evidence cannot overwrite a previously valid imported workspace")
            model.attach(to: PhoneRecordScope(origin: "https://synthetic-history.example", workspaceID: "synthetic-b"))
            try check(model.searchHistory.searches.isEmpty && model.searchNewResult == nil && !model.showNewOnly, "A different account scope cannot inherit another scope's baseline or filter")
            service.handle = { _, _ in self.historyPage([2, 3]) }; await model.search()
            try check(model.searchNewResult?.newIds.isEmpty == true, "The other scope establishes its own silent first baseline")
            model.attach(to: PhoneRecordScope())
            try check(model.searchHistory == retainedHistory && model.searchNewResult == retainedResult, "Returning to the original scope reopens its original observation history")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(historyPage([1, 2])); let (model, _) = store(service)
            model.query = query; await model.search()
            let history = model.searchHistory, result = model.searchNewResult, gate = DiscoveryGate()
            service.handle = { _, _ in try await gate.wait() }
            let task = Task { await model.search() }; try await waitUntil { gate.started }
            model.cancelSearch(); gate.finish(historyPage([2, 3])); await task.value
            try check(model.searchHistory == history && model.searchNewResult == result && model.jobs.map(\.id) == [historyJob(1).id, historyJob(2).id],
                      "A late cancelled callback cannot commit new history or markers")
            let second = DiscoveryGate(); service.handle = { _, _ in try await second.wait() }
            let pending = Task { await model.search() }; try await waitUntil { second.started }
            model.attach(to: PhoneRecordScope(origin: "https://synthetic-history.example", workspaceID: "in-flight-other"))
            second.finish(historyPage([2, 3])); await pending.value
            try check(model.searchHistory.searches.isEmpty && model.searchNewResult == nil && model.jobs.isEmpty,
                      "An old account's late response cannot write history after the requestID is retired by a scope switch")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(historyPage([1, 2])); let (model, file) = store(service)
            model.query = query; await model.search()
            service.handle = { _, _ in self.historyPage([2, 3], matched: 3, cursor: "more") }; await model.search()
            let history = model.searchHistory
            try FileManager.default.removeItem(at: file); try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
            model.showNewOnly = true; service.handle = { _, _ in self.historyPage([4], matched: 3) }; await model.search(more: true)
            try check(model.searchHistory == history && model.searchNewResult == nil && !model.showNewOnly && model.visibleJobs.count == 3 && model.storageNotice != nil,
                      "A failed vault write keeps public jobs visible and cannot publish unsaved newness metadata")
            scenarios += 1
        }
    }
    private func runCurrentSearchApplicationChecks() async throws {
        try check(fixture.jobs.allSatisfy { $0.autoApplySupported == nil },
                  "A legacy discovery response has no verified automatic application support")
        func supported(_ number: Int) -> DiscoveryJob {
            var job = historyJob(number)
            job.autoApplySupported = true
            return job
        }
        let all = (1...55).map(supported)
        let first = DiscoveryPage(ok: true, version: 1, generatedAt: fixture.generatedAt, status: "complete",
            jobs: Array(all.prefix(50)), sources: [historyStatus(55)], nextCursor: "second-page",
            totalMatches: 55, limited: false, notice: "Synthetic complete coverage")
        let second = DiscoveryPage(ok: true, version: 1, generatedAt: fixture.generatedAt, status: "complete",
            jobs: Array(all.dropFirst(50)), sources: [historyStatus(55)], nextCursor: nil,
            totalMatches: 55, limited: false, notice: "Synthetic complete coverage")
        do {
            let service = DiscoveryStub(first); let (model, _) = store(service)
            service.handle = { _, cursor in cursor == nil ? first : second }
            try check(model.reviewMatchCount(at: model.searchRevision) == nil,
                      "A Chat review needs a completed search")
            await model.search()
            try check(model.reviewMatchCount(at: model.searchRevision) == 55,
                      "Chat sees the full current match count before any cursor fetch")
            let searchSession = model.searchSessionID
            let snapshot = try await model.currentSearchApplicationSnapshot()
            try check(snapshot.totalMatches == 55 && snapshot.jobs == all && snapshot.supported.count == 55,
                      "The frozen current search includes all 55 verified jobs, not just the first page")
            try check(service.calls.count == 2 && service.calls[0].1 == nil && service.calls[1].1 == "second-page",
                      "The exact submitted query and cursor fetch the missing page")
            try check(service.calls[0].0 == service.calls[1].0 && model.jobs.count == 50 && model.page?.nextCursor == "second-page",
                      "Collecting a frozen set does not mutate the search or its visible pagination")
            let firstBatch = CurrentSearchApplicationPolicy.nextBatch(snapshot.jobs, excluding: [])
            let firstKeys = Set(firstBatch.map { MobileApplicationPolicy.jobIdentity($0.url) })
            let secondBatch = CurrentSearchApplicationPolicy.nextBatch(snapshot.jobs, excluding: firstKeys)
            let fortyKeys = firstKeys.union(secondBatch.map { MobileApplicationPolicy.jobIdentity($0.url) })
            try check(firstBatch.count == 20 && secondBatch.count == 20
                && CurrentSearchApplicationPolicy.nextBatch(snapshot.jobs, excluding: fortyKeys).count == 15,
                "More than twenty results advance through bounded, non-overlapping review batches")
            let twentyOne = Array(all.prefix(21))
            let firstTwenty = CurrentSearchApplicationPolicy.nextBatch(twentyOne, excluding: [])
            let finalOne = CurrentSearchApplicationPolicy.nextBatch(twentyOne, excluding: Set(firstTwenty.map { MobileApplicationPolicy.jobIdentity($0.url) }))
            try check(firstTwenty.count == 20 && finalOne.count == 1
                && Set(firstTwenty.map(\.id)).isDisjoint(with: Set(finalOne.map(\.id))),
                "Twenty-one verified jobs split into an explicit batch of twenty and one")
            await model.search(more: true)
            try check(model.jobs == all && model.searchSessionID == searchSession,
                      "Paging retains the same Search session after adding the missing rows")
            try check(model.reviewMatchCount(at: snapshot.searchRevision) == nil
                && model.reviewMatchCount(at: model.searchRevision) == 55,
                "A retained Chat link must use the latest exact revision for review")
            await model.search()
            try check(model.query == snapshot.query && model.jobs == Array(all.prefix(50))
                && model.searchSessionID != searchSession && model.searchRevision != snapshot.searchRevision,
                "A fresh search with identical filters retires the earlier application snapshot")
            try check(model.reviewMatchCount(at: snapshot.searchRevision) == nil
                && model.reviewMatchCount(at: model.searchRevision) == 55,
                "A delayed Chat request must not open a later search with identical filters")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(first); let (model, _) = store(service)
            var throttled = false
            service.handle = { _, cursor in
                if cursor == nil { return first }
                if !throttled {
                    throttled = true
                    throw DiscoveryFailure(message: "Synthetic bounded wait", statusCode: 429, retryAfter: Date())
                }
                return second
            }
            await model.search()
            let snapshot = try await model.currentSearchApplicationSnapshot()
            try check(snapshot.jobs.count == 55 && service.calls.map(\.1) == [nil, "second-page", "second-page"],
                      "A bounded Retry-After resumes the same cursor without silently dropping later results")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(first); let (model, _) = store(service)
            service.handle = { _, cursor in cursor == nil ? first : second }
            await model.search()
            let gate = DiscoveryGate()
            service.handle = { _, _ in try await gate.wait() }
            let pending = Task { try await model.currentSearchApplicationSnapshot() }
            try await waitUntil { gate.started }
            model.query.keywords = "changed before the next page"
            gate.finish(second)
            var rejected = false
            do { _ = try await pending.value } catch { rejected = true }
            try check(rejected && model.jobs.count == 50 && model.page?.nextCursor == "second-page",
                      "An edit while a missing page loads rejects the snapshot without mutating search state")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(first); let (model, _) = store(service)
            let gate = DiscoveryGate()
            service.handle = { _, cursor in cursor == nil ? first : try await gate.wait() }
            await model.search()
            let pending = Task { try await model.currentSearchApplicationSnapshot() }
            try await waitUntil { gate.started }
            await model.search() // Same filters and identical first page, but a distinct search.
            gate.finish(second)
            var rejected = false
            do { _ = try await pending.value } catch { rejected = true }
            try check(rejected && model.query == DiscoveryQuery() && model.jobs == Array(all.prefix(50)),
                      "A same-filter search while the missing page loads cannot revive an older snapshot")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(first); let (model, _) = store(service)
            service.handle = { _, cursor in
                if cursor == nil { return first }
                var repeated = second; repeated.nextCursor = "second-page"; return repeated
            }
            await model.search()
            var rejected = false
            do { _ = try await model.currentSearchApplicationSnapshot() } catch { rejected = true }
            try check(rejected && service.calls.count == 2, "A repeated cursor cannot create a partial or unbounded application set")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(first); let (model, _) = store(service)
            service.handle = { _, cursor in
                if cursor == nil { return first }
                var partial = second
                partial = DiscoveryPage(ok: true, version: 1, generatedAt: partial.generatedAt, status: "partial",
                    jobs: partial.jobs, sources: partial.sources, nextCursor: nil, totalMatches: partial.totalMatches,
                    limited: false, notice: partial.notice)
                return partial
            }
            await model.search()
            var rejected = false
            do { _ = try await model.currentSearchApplicationSnapshot() } catch { rejected = true }
            try check(rejected, "A partial later page is never treated as the full verified result set")
            scenarios += 1
        }
        do {
            var supported = all[0], unknown = all[1], stale = all[2]
            unknown.autoApplySupported = nil
            stale.autoApplySupported = true
            stale = DiscoveryJob(id: stale.id, sourceId: stale.sourceId, sourceName: stale.sourceName,
                provider: stale.provider, title: stale.title, company: stale.company, url: stale.url,
                location: stale.location, country: stale.country, remote: stale.remote, summary: stale.summary,
                publishedAt: stale.publishedAt, updatedAt: stale.updatedAt, checkedAt: stale.checkedAt,
                stale: true, autoApplySupported: true)
            supported.autoApplySupported = true
            try check(CurrentSearchApplicationPolicy.supported([supported, unknown, stale]) == [supported],
                      "Unknown support and stale jobs remain employer-link work, even with a verified neighbor")
            let duplicate = DiscoveryJob(id: "different-source:same-posting", sourceId: supported.sourceId,
                sourceName: supported.sourceName, provider: supported.provider, title: supported.title,
                company: supported.company, url: supported.url + "/apply?utm_source=search",
                location: supported.location, country: supported.country, remote: supported.remote,
                summary: supported.summary, publishedAt: supported.publishedAt, updatedAt: supported.updatedAt,
                checkedAt: supported.checkedAt, stale: false, autoApplySupported: true)
            let unique = CurrentSearchApplicationPolicy.nextBatch([supported, duplicate, all[3]], excluding: [])
            try check(unique.map(\.id) == [supported.id, all[3].id],
                      "A duplicated canonical posting appears in only one review batch")
            var arabic = Locale.Components(languageCode: "ar")
            arabic.numberingSystem = Locale.NumberingSystem("arab")
            let arabicCount = CurrentSearchApplicationPolicy.countText(20, locale: Locale(components: arabic))
            try check(CurrentSearchApplicationPolicy.countText(20, locale: Locale(identifier: "en")) == "20",
                      "English batch counts stay Western digits")
            try check(arabicCount.unicodeScalars.contains { (0x0660...0x0669).contains($0.value) }
                      && !arabicCount.unicodeScalars.contains { (0x0030...0x0039).contains($0.value) },
                      "Arabic-Indic batch counts use Arabic-Indic digits for the same quantity")
            scenarios += 1
        }
        // The review screen and the next-batch gate share this fixture: two eligible jobs, one blocked,
        // one valid receipt, and an extra or duplicate row.
        do {
            func saved(_ id: String, _ url: String) -> [String: ApplicationValue] {
                ["id": .string(id), "url": .string(url), "title": .string("Synthetic role")]
            }
            let urlA = "https://jobs.example/batch-a"
            let urlB = "https://jobs.example/batch-b"
            let urlC = "https://jobs.example/batch-c"
            let jobs = [saved("job-a", urlA), saved("job-b", urlB), saved("job-c", urlC)]
            let batch = Set([urlA, urlB, urlC].map(MobileApplicationPolicy.jobIdentity))
            func item(_ state: String, jobID: String, url: String?, reason: String? = nil) -> [String: ApplicationValue] {
                var row: [String: ApplicationValue] = ["state": .string(state), "jobId": .string(jobID)]
                if let url { row["job"] = .object(["url": .string(url)]) }
                if let reason { row["reason"] = .string(reason) }
                return row
            }
            let reason = "Complete this application on the employer's website."
            let opened = [
                item("ready", jobID: "job-a", url: urlA),
                item("ready", jobID: "job-b", url: nil),
                item("blocked", jobID: "job-c", url: urlC, reason: reason)
            ]
            try check(ApplicationPostingIdentity.matchesPreparedBatch(opened, batchIdentities: batch, jobs: jobs),
                      "The review opens when one eligible job omits its link and the saved job is that posting")
            var crossedPrepared = opened
            crossedPrepared[0]["url"] = .string(urlA)
            crossedPrepared[0]["job"] = .object(["url": .string(urlB)])
            try check(!ApplicationPostingIdentity.matchesPreparedBatch(crossedPrepared, batchIdentities: batch, jobs: jobs)
                      && ApplicationPostingIdentity.reviewSplit(crossedPrepared, jobs: jobs).unidentifiedEligible == 1,
                      "A prepared row naming two different public links cannot open or authorize that application")
            var explicitEmpty = opened
            explicitEmpty[1]["job"] = .object(["url": .string("")])
            try check(ApplicationPostingIdentity.matchesPreparedBatch(explicitEmpty, batchIdentities: batch, jobs: jobs),
                      "A blank service link may resolve to the exact saved posting")
            let split = ApplicationPostingIdentity.reviewSplit(opened, jobs: jobs)
            let accepted = split.ready
            try check(accepted == Set([urlA, urlB].map(MobileApplicationPolicy.jobIdentity))
                      && split.blocked == [MobileApplicationPolicy.jobIdentity(urlC): reason]
                      && split.unidentifiedEligible == 0,
                      "The review submit button accepts both eligible jobs and keeps the blocked job off that set")
            let lost = ApplicationPostingIdentity.reviewSplit([
                item("ready", jobID: "job-a", url: urlB),
                item("ready", jobID: "missing-job", url: nil),
                item("blocked", jobID: "job-c", url: urlC, reason: reason)
            ], jobs: jobs)
            try check(lost.unidentifiedEligible == 2 && lost.ready.isEmpty,
                      "Eligible jobs with a swapped or missing identity are not accepted and are not sent")
            let swapped = [
                item("ready", jobID: "job-a", url: urlB),
                item("ready", jobID: "job-b", url: urlA),
                item("blocked", jobID: "job-c", url: urlC, reason: reason)
            ]
            try check(!ApplicationPostingIdentity.matchesPreparedBatch(swapped, batchIdentities: batch, jobs: jobs),
                      "A swapped URL that matches the other job in this batch does not open the review")
            let missing = [
                item("ready", jobID: "job-a", url: urlA),
                item("ready", jobID: "missing-job", url: nil),
                item("blocked", jobID: "job-c", url: urlC, reason: reason)
            ]
            try check(!ApplicationPostingIdentity.matchesPreparedBatch(missing, batchIdentities: batch, jobs: jobs),
                      "A missing link with no saved job does not open the review")
            let contradicted = [
                item("ready", jobID: "job-a", url: "https://jobs.example/outside"),
                item("ready", jobID: "job-b", url: nil),
                item("blocked", jobID: "job-c", url: urlC, reason: reason)
            ]
            try check(!ApplicationPostingIdentity.matchesPreparedBatch(contradicted, batchIdentities: batch, jobs: jobs),
                      "A link that contradicts the saved job is not replaced and does not open the review")
            let plans: Set<String> = ["plan-1"]
            func receipt(_ state: String, url: String? = nil, nested: String? = nil, jobID: String? = nil,
                         plan: String = "plan-1", evidence: String? = nil, application: String? = nil) -> [String: ApplicationValue] {
                var row: [String: ApplicationValue] = ["state": .string(state), "planId": .string(plan)]
                if let url { row["url"] = .string(url) }
                if let nested { row["job"] = .object(["url": .string(nested)]) }
                if let jobID { row["jobId"] = .string(jobID) }
                if let evidence {
                    row["provider"] = .string("lever")
                    row["evidenceMode"] = .string(evidence)
                    row["applicationId"] = .string(application ?? "synthetic-\(plan)-\(evidence)")
                }
                return row
            }
            func gate(_ rows: [[String: ApplicationValue]], acceptedIDs: Set<String>, saved: [[String: ApplicationValue]]) -> Bool {
                ApplicationPostingIdentity.everyAcceptedPostingSettled(accepted: acceptedIDs, receipts: rows, jobs: saved, planIDs: plans)
            }
            let idA = MobileApplicationPolicy.jobIdentity(urlA)
            let onlyA: Set<String> = [idA]
            let unverified = receipt("confirmed", url: urlA)
            try check(!MobileApplicationPolicy.isVerified(unverified)
                      && MobileApplicationPolicy.displayState(unverified) == "uncertain"
                      && !gate([unverified], acceptedIDs: onlyA, saved: jobs),
                      "A confirmed receipt without provider evidence stays uncertain and does not open the next batch")
            let previous = receipt("confirmed", url: urlA, plan: "plan-previous", evidence: "live", application: "previous-live")
            try check(!gate([previous], acceptedIDs: onlyA, saved: jobs),
                      "An older plan's receipt for the same posting does not settle this batch")
            let currentLive = receipt("confirmed", url: urlA, evidence: "live", application: "current-live")
            let currentTest = receipt("confirmed", url: urlA, evidence: "test", application: "current-test")
            try check(gate([previous, currentLive], acceptedIDs: onlyA, saved: jobs)
                      && gate([currentTest], acceptedIDs: onlyA, saved: jobs),
                      "Verified live and test receipts from this plan settle the posting")
            try check(gate([currentLive, receipt("ready", url: urlA, plan: "plan-previous")], acceptedIDs: onlyA, saved: jobs)
                      && !gate([currentLive, receipt("ready", url: urlA)], acceptedIDs: onlyA, saved: jobs),
                      "Only an open receipt from this plan keeps the next batch closed")
            try check(gate([receipt("rejected", url: urlA)], acceptedIDs: onlyA, saved: jobs)
                      && gate([receipt("cancelled", jobID: "job-a")], acceptedIDs: onlyA, saved: jobs),
                      "A rejection or cancellation from this plan settles that posting")
            try check(gate([currentLive, currentTest], acceptedIDs: onlyA, saved: jobs),
                      "Duplicate verified rows for this plan settle the posting once")
            try check(!gate([currentLive, unverified], acceptedIDs: onlyA, saved: jobs),
                      "An unverified duplicate on this plan keeps the next batch closed")
            let crossed = receipt("confirmed", url: urlA, nested: urlB, evidence: "live", application: "crossed")
            try check(!gate([crossed], acceptedIDs: onlyA, saved: jobs)
                      && !gate([receipt("confirmed", url: urlA, nested: urlB, jobID: "job-a", evidence: "test", application: "crossed-saved")], acceptedIDs: onlyA, saved: jobs),
                      "A direct link and a nested job link that name different postings do not settle either one")
            try check(!gate([currentLive, receipt("uncertain", url: urlB, nested: urlA)], acceptedIDs: onlyA, saved: jobs)
                      && gate([currentLive, receipt("uncertain", url: urlB, nested: urlC)], acceptedIDs: onlyA, saved: jobs),
                      "Only an unresolved row that actually names the accepted role postpones the next batch")
            let jobsWithoutA = jobs.filter { $0["id"]?.string != "job-a" }
            let approvedBatches: [String: Set<String>] = ["plan-1": onlyA, "plan-2": [MobileApplicationPolicy.jobIdentity(urlB)]]
            try check(ApplicationPostingIdentity.approvedReceiptIdentity(currentTest, jobs: jobs,
                        submittedBatches: approvedBatches) == idA
                      && ApplicationPostingIdentity.approvedReceiptIdentity(
                        receipt("rejected", nested: urlA, jobID: "job-a"), jobs: jobsWithoutA,
                        submittedBatches: approvedBatches) == idA
                      && ApplicationPostingIdentity.approvedReceiptIdentity(previous, jobs: jobs,
                        submittedBatches: approvedBatches) == nil
                      && ApplicationPostingIdentity.approvedReceiptIdentity(crossed, jobs: jobs,
                        submittedBatches: approvedBatches) == nil
                      && ApplicationPostingIdentity.approvedReceiptIdentity(
                        receipt("confirmed", url: urlA, plan: "plan-2", evidence: "live"), jobs: jobs,
                        submittedBatches: approvedBatches) == nil,
                      "Batch activity retains matching known and legacy receipts and excludes older, crossed or unapproved postings")
            try check(gate([receipt("confirmed", url: urlA, nested: urlA, jobID: "job-a", evidence: "live", application: "recovered")],
                           acceptedIDs: onlyA, saved: jobsWithoutA),
                      "A verified receipt still settles when its saved job is gone and its links agree")
            try check(!gate([receipt("confirmed", url: urlA, nested: urlB, jobID: "job-a", evidence: "live", application: "still-crossed")],
                            acceptedIDs: onlyA, saved: jobsWithoutA),
                      "Disagreeing links stay unsettled after the saved job disappears")
            var historic = currentLive
            historic["_careerHistoricalApplicationId"] = .bool(true)
            try check(MobileApplicationPolicy.displayState(historic) == "uncertain" && !gate([historic], acceptedIDs: onlyA, saved: jobs),
                      "An uncertain historic receipt does not settle the posting")
            let partial = [
                currentLive,
                currentTest,
                receipt("confirmed", url: "https://jobs.example/extra", evidence: "live", application: "extra-live"),
                receipt("confirmed", url: urlA, jobID: "job-b", evidence: "live", application: "contradicted-live")
            ]
            try check(!gate(partial, acceptedIDs: accepted, saved: jobs),
                      "One valid receipt plus a duplicate, an extra row, or a contradictory row does not open the next batch")
            var settled = partial
            settled.append(receipt("rejected", jobID: "job-b"))
            try check(gate(settled, acceptedIDs: accepted, saved: jobs),
                      "The next batch opens only after every accepted posting has its own settled receipt")
            settled.append(receipt("ready", url: urlA))
            try check(!gate(settled, acceptedIDs: accepted, saved: jobs),
                      "An open duplicate of a settled posting keeps the next batch closed")
            scenarios += 1
        }
        do {
            let retryNow = Date(timeIntervalSince1970: 1_700_000_000)
            let retryClock = ISO8601DateFormatter()
            retryClock.formatOptions = [.withInternetDateTime]
            let futureRetry = retryClock.string(from: retryNow.addingTimeInterval(3600))
            let pastRetry = retryClock.string(from: retryNow.addingTimeInterval(-3600))
            func retryItem(_ state: String, at retry: String?) -> [String: ApplicationValue] {
                var row: [String: ApplicationValue] = ["state": .string(state)]
                if let retry { row["retryAt"] = .string(retry) }
                return row
            }
            try check(ApplicationReviewPolicy.waitsForRetry([retryItem("rate_limited", at: futureRetry)], at: retryNow),
                      "A batch whose cooldown is still in the future stays available for review")
            try check(!ApplicationReviewPolicy.waitsForRetry([retryItem("rate_limited", at: pastRetry)], at: retryNow),
                      "A cooldown that has ended is ready instead of being held for a later retry")
            try check(!ApplicationReviewPolicy.waitsForRetry([retryItem("rate_limited", at: nil)], at: retryNow),
                      "A cooldown without a retry time does not stay open")
            try check(ApplicationReviewPolicy.waitsForRetry([retryItem("blocked", at: futureRetry), retryItem("rate_limited", at: futureRetry)], at: retryNow),
                      "A blocked neighbor does not discard a job that is still waiting for its cooldown")
            try check(!ApplicationReviewPolicy.waitsForRetry([retryItem("blocked", at: futureRetry)], at: retryNow),
                      "A blocked batch with nothing waiting is not held open")
            try check(!ApplicationReviewPolicy.waitsForRetry([retryItem("ready", at: nil), retryItem("rate_limited", at: futureRetry)], at: retryNow),
                      "A ready job is reviewed immediately")
            scenarios += 1
        }
        do {
            func offered(searchHeld: Bool = true, saved: Bool = true, batch: Bool = true, open: Bool = false, stopped: Bool = false, blocked: Bool = false) -> Bool {
                CurrentSearchApplicationPolicy.offersPreparedBatchRereview(
                    searchHeld: searchHeld, savedProfileDiffers: saved, batchPrepared: batch,
                    planOpen: open, runStopped: stopped, submissionBlocked: blocked)
            }
            try check(offered(), "A saved CV change after preparation offers another review of this batch")
            try check(!offered(searchHeld: false) && !offered(saved: false) && !offered(batch: false)
                      && !offered(open: true) && !offered(stopped: true) && !offered(blocked: true),
                      "Re-review stays hidden when the search changed, the draft is unsaved, the plan is open, the run was stopped, or sending is blocked")
            try check(CurrentSearchApplicationPolicy.keepsRunAfterReviewDismiss(
                        searchHeld: true, profileDiffers: true, profileUnsaved: false, batchPrepared: true, planOpen: false, runStopped: false)
                      && CurrentSearchApplicationPolicy.keepsRunAfterReviewDismiss(
                        searchHeld: true, profileDiffers: false, profileUnsaved: true, batchPrepared: true, planOpen: false, runStopped: false)
                      && !CurrentSearchApplicationPolicy.keepsRunAfterReviewDismiss(
                        searchHeld: true, profileDiffers: false, profileUnsaved: false, batchPrepared: true, planOpen: false, runStopped: false)
                      && !CurrentSearchApplicationPolicy.keepsRunAfterReviewDismiss(
                        searchHeld: false, profileDiffers: true, profileUnsaved: false, batchPrepared: true, planOpen: false, runStopped: false)
                      && !CurrentSearchApplicationPolicy.keepsRunAfterReviewDismiss(
                        searchHeld: true, profileDiffers: true, profileUnsaved: false, batchPrepared: true, planOpen: false, runStopped: true),
                      "Closing the review because a CV save cleared the plan keeps this run open, while Stop and a changed search end it")
            try check(CurrentSearchApplicationPolicy.unsentAttemptCanBeReviewedAgain(state: "ready", dispatchCount: 0, hasDispatchTimestamp: false)
                      && CurrentSearchApplicationPolicy.unsentAttemptCanBeReviewedAgain(state: "cancelled", dispatchCount: 0, hasDispatchTimestamp: false)
                      && !CurrentSearchApplicationPolicy.unsentAttemptCanBeReviewedAgain(state: "ready", dispatchCount: 1, hasDispatchTimestamp: false)
                      && !CurrentSearchApplicationPolicy.unsentAttemptCanBeReviewedAgain(state: "ready", dispatchCount: 0, hasDispatchTimestamp: true)
                      && !CurrentSearchApplicationPolicy.unsentAttemptCanBeReviewedAgain(state: "confirmed", dispatchCount: 0, hasDispatchTimestamp: false)
                      && !CurrentSearchApplicationPolicy.unsentAttemptCanBeReviewedAgain(state: "dispatching", dispatchCount: 0, hasDispatchTimestamp: false)
                      && !CurrentSearchApplicationPolicy.unsentAttemptCanBeReviewedAgain(state: "uncertain", dispatchCount: 0, hasDispatchTimestamp: false)
                      && !CurrentSearchApplicationPolicy.unsentAttemptCanBeReviewedAgain(state: "rate_limited", dispatchCount: 0, hasDispatchTimestamp: false),
                      "Only an unsent ready or cancelled attempt can enter the replacement review")
            scenarios += 1
        }
        do {
            let urlA = "https://jobs.example/review-a", urlB = "https://jobs.example/review-b"
            let identityA = MobileApplicationPolicy.jobIdentity(urlA)
            let identities = Set([identityA, MobileApplicationPolicy.jobIdentity(urlB)])
            let jobs: [[String: ApplicationValue]] = [
                ["id": .string("job-a"), "url": .string(urlA)],
                ["id": .string("job-b"), "url": .string(urlB)]
            ]
            let unsent: [String: ApplicationValue] = [
                "id": .string("attempt-a"), "planId": .string("plan-a"), "jobId": .string("job-a"),
                "url": .string(urlA), "state": .string("ready"), "dispatchCount": .number(0), "dispatchedAt": .null
            ]
            func eligible(_ attempts: [[String: ApplicationValue]]) -> Bool {
                CurrentSearchApplicationPolicy.unsentBatchCanBeReviewedAgain(
                    planID: "plan-a", batchIdentities: identities, readyIdentities: [identityA],
                    attempts: attempts, jobs: jobs)
            }
            try check(eligible([unsent]), "An unsent ready job and a blocked neighbor can enter the new CV review")
            var cancelled = unsent; cancelled["state"] = .string("cancelled")
            try check(eligible([cancelled]), "The same original plan remains eligible after a guarded stop")
            var dispatched = unsent; dispatched["dispatchCount"] = .number(1)
            var wrongPlan = unsent; wrongPlan["planId"] = .string("another-plan")
            var ambiguous = unsent; ambiguous["url"] = .string(urlB)
            var missingCount = unsent; missingCount.removeValue(forKey: "dispatchCount")
            try check(!eligible([dispatched]) && !eligible([wrongPlan]) && !eligible([ambiguous])
                      && !eligible([missingCount]) && !eligible([unsent, cancelled]) && !eligible([]),
                      "Dispatch, another plan, ambiguous posting, missing evidence, duplicate and missing attempts block re-review")
            func repairBlockedBatch(_ attempts: [[String: ApplicationValue]]) -> Bool {
                CurrentSearchApplicationPolicy.unsentBatchCanBeReviewedAgain(
                    planID: "plan-a", batchIdentities: identities, readyIdentities: [],
                    attempts: attempts, jobs: jobs, allowNoReadyItems: true)
            }
            try check(repairBlockedBatch([]) && !repairBlockedBatch([unsent])
                      && !repairBlockedBatch([cancelled]) && !repairBlockedBatch([dispatched]),
                      "A verified profile repair can retry a fully blocked batch only when none of its jobs had an attempt")
            func retryStopped(_ attempts: [[String: ApplicationValue]], ready: Set<String> = [identityA]) -> Bool {
                CurrentSearchApplicationPolicy.unsentBatchCanBeReviewedAgain(
                    planID: "plan-a", batchIdentities: identities, readyIdentities: ready,
                    attempts: attempts, jobs: jobs, allowNoReadyItems: true, afterConfirmedStop: true)
            }
            var olderCancelled = cancelled; olderCancelled["planId"] = .string("older-plan")
            var olderDispatched = olderCancelled; olderDispatched["dispatchCount"] = .number(1)
            try check(retryStopped([cancelled, olderCancelled]) && retryStopped([olderCancelled], ready: []),
                      "A verified stopped batch can retry even after earlier edits left never-dispatched cancelled attempts")
            try check(!retryStopped([unsent]) && !retryStopped([olderCancelled]) && !retryStopped([cancelled, olderDispatched])
                      && !retryStopped([cancelled, ambiguous]) && !retryStopped([cancelled, cancelled]),
                      "Retry needs the current cancellation and refuses any evidence of dispatch, a live attempt, or ambiguous history")
            scenarios += 1
        }
    }
    private func runRiyadhSuggestionChecks() async throws {
        let defaults = ["greenhouse:synthetic-a", "greenhouse:synthetic-b", "lever:global:synthetic-c", "greenhouse:synthetic-d"]
        let checked = fixture.generatedAt
        let boards = defaults.map { id in
            DiscoverySource(id: id, name: "Synthetic default board", provider: id.hasPrefix("lever:") ? "lever" : "greenhouse",
                region: "global", board: String(id.split(separator: ":").last!),
                boardUrl: id.hasPrefix("lever:") ? "https://jobs.lever.co/synthetic-c" :
                    "https://job-boards.greenhouse.io/\(id.split(separator: ":").last!)")
        }
        let saudi = [
            DiscoverySource(id: "greenhouse:tamara", name: "Tamara", provider: "greenhouse", region: "global",
                board: "tamara", boardUrl: "https://job-boards.greenhouse.io/tamara", employerCountry: "SA"),
            DiscoverySource(id: "greenhouse:brkz", name: "BRKZ", provider: "greenhouse", region: "global",
                board: "brkz", boardUrl: "https://job-boards.greenhouse.io/brkz", employerCountry: "SA"),
            DiscoverySource(id: "lever:global:soum", name: "Soum", provider: "lever", region: "global",
                board: "soum", boardUrl: "https://jobs.lever.co/soum", employerCountry: "SA")
        ]
        let saudiIDs = saudi.map(\.id)
        let tamara = saudi[0]
        let statuses = boards.map { board in
            DiscoverySourceStatus(id: board.id, name: board.name, provider: board.provider, boardUrl: board.boardUrl,
                status: "fresh", checkedAt: checked, availableCount: 1, matchedCount: 0, limited: false, error: nil)
        }
        let empty = DiscoveryPage(ok: true, version: 1, generatedAt: checked, status: "complete", jobs: [],
            sources: statuses, nextCursor: nil, totalMatches: 0, limited: false, notice: "Synthetic empty default search")
        let tamaraJob = DiscoveryJob(id: "greenhouse:tamara:1111111111", sourceId: tamara.id, sourceName: tamara.name,
            provider: "greenhouse", title: "Synthetic Riyadh role", company: tamara.name,
            url: tamara.boardUrl + "/jobs/1111111111", location: "Riyadh", country: "SA", remote: true,
            summary: "Synthetic data only", publishedAt: nil, updatedAt: nil, checkedAt: checked, stale: false)
        let saudiStatuses = saudi.map { board in
            DiscoverySourceStatus(id: board.id, name: board.name, provider: board.provider,
                boardUrl: board.boardUrl, status: "fresh", checkedAt: checked, availableCount: 1,
                matchedCount: board.id == tamara.id ? 1 : 0, limited: false, error: nil)
        }
        let saudiPage = DiscoveryPage(ok: true, version: 1, generatedAt: checked, status: "complete", jobs: [tamaraJob],
            sources: saudiStatuses, nextCursor: nil, totalMatches: 1, limited: false, notice: "Synthetic Saudi board search")
        let saudiZero = DiscoveryPage(ok: true, version: 1, generatedAt: checked, status: "complete", jobs: [],
            sources: saudiStatuses.map { status in
                DiscoverySourceStatus(id: status.id, name: status.name, provider: status.provider,
                    boardUrl: status.boardUrl, status: "fresh", checkedAt: checked, availableCount: 1,
                    matchedCount: 0, limited: false, error: nil)
            }, nextCursor: nil, totalMatches: 0, limited: false, notice: "Synthetic narrower zero")
        for (city, keywords) in [("Riyadh", ""), ("الرياض", ""),
                                 ("Riyadh", "IT Manager"), ("الرياض", "IT Manager"),
                                 ("Riyadh", "software"), ("الرياض", "software")] {
            let service = DiscoveryStub(empty)
            service.directory = DiscoveryCatalog(ok: true, version: 1, defaultSources: defaults, sources: boards + saudi,
                limits: DiscoveryLimits(maxSources: 4, pageSize: 50, maxJobsPerSource: 500), notice: "Synthetic catalog")
            service.handle = { query, _ in
                guard query.sources == saudiIDs else { return empty }
                return query.keywords == "software" ? saudiZero : saudiPage
            }
            let (model, file) = store(service)
            model.query = DiscoveryQuery(keywords: keywords, location: city, remoteOnly: true)
            await model.loadCatalog(); await model.search()
            try check(model.suggestedSaudiEmployerChoice?.sourceIDs == saudiIDs && !model.canBroadenWithoutRoleWords,
                "A completed default Riyadh zero offers exactly the catalog's Saudi employers first")
            let restored = CareerDiscoveryStore(file: file, service: service)
            await restored.loadCatalog()
            try check(restored.suggestedSaudiEmployerChoice == nil && !restored.canBroadenWithoutRoleWords,
                "A restored saved search offers no automatic board or filter change")
            let oldQuery = model.query
            model.query.sources = [defaults[0]]
            try check(model.suggestedSaudiEmployerChoice == nil, "An explicit board choice suppresses the suggestion")
            model.query = oldQuery
            model.query.keywords = keywords + " changed"
            try check(model.suggestedSaudiEmployerChoice == nil && !model.canBroadenWithoutRoleWords,
                "A changed search draft suppresses actions based on the old zero result")
            model.query = oldQuery
            await model.searchSuggestedSaudiEmployers()
            try check(service.calls.last?.0.sources == saudiIDs && service.calls.last?.0.location == city &&
                service.calls.last?.0.keywords == keywords && service.calls.last?.0.remoteOnly == true,
                "The board opt-in preserves role words, city and remote setting")
            try check(model.query.sources == saudiIDs && model.query.keywords == keywords &&
                model.jobs.map(\.id) == (keywords == "software" ? [] : [tamaraJob.id]) &&
                model.suggestedSaudiEmployerChoice == nil,
                "The explicit Saudi selection replaces the earlier result only after search")
            if keywords == "software" {
                try check(model.canBroadenWithoutRoleWords, "A genuine second zero offers a separate role-word action")
                await model.searchWithoutRoleWords()
                try check(service.calls.last?.0.sources == saudiIDs && service.calls.last?.0.location == city &&
                    service.calls.last?.0.keywords == "" && service.calls.last?.0.remoteOnly == true &&
                    model.query.sources == saudiIDs && model.query.location == city && model.query.remoteOnly &&
                    model.query.keywords.isEmpty && model.jobs.map(\.id) == [tamaraJob.id],
                    "Explicit widening clears only role words; board, city and remote setting remain")
            } else {
                try check(!model.canBroadenWithoutRoleWords, "A nonempty result offers no widening action")
            }
            scenarios += 1
        }
        let service = DiscoveryStub(empty)
        service.directory = DiscoveryCatalog(ok: true, version: 1, defaultSources: defaults, sources: boards + [saudi[1]],
            limits: DiscoveryLimits(maxSources: 4, pageSize: 50, maxJobsPerSource: 500), notice: "One Saudi board")
        let (model, _) = store(service)
        model.query.location = "Riyadh"; await model.loadCatalog(); await model.search()
        try check(model.suggestedSaudiEmployerChoice?.sourceIDs == [saudi[1].id],
            "The shortcut remains usable when the validated directory lists only one Saudi board")
        service.directory = DiscoveryCatalog(ok: true, version: 1, defaultSources: defaults, sources: boards,
            limits: DiscoveryLimits(maxSources: 4, pageSize: 50, maxJobsPerSource: 500), notice: "No Saudi boards")
        let (none, _) = store(service)
        none.query = DiscoveryQuery(keywords: "software", location: "Riyadh")
        await none.loadCatalog(); await none.search()
        try check(none.suggestedSaudiEmployerChoice == nil && none.canBroadenWithoutRoleWords,
            "Without a validated Saudi board, a complete zero can still widen explicit role words")
        scenarios += 1
    }
    private func runRetainedRowFreshnessChecks() async throws {
        let firstChecked = "2026-12-02T08:00:00Z", laterChecked = "2026-12-02T09:00:00Z"
        let a = "lever:global:synthetic-a", b = "lever:global:synthetic-b"
        let aID = a + ":20000000-0000-4000-8000-000000000001"
        let bID = b + ":20000000-0000-4000-8000-000000000002"
        let bLaterID = b + ":20000000-0000-4000-8000-000000000003"
        func job(_ source: String, _ id: String, _ title: String, _ checked: String, stale: Bool = false) -> DiscoveryJob {
            let board = String(source.split(separator: ":").last!)
            return DiscoveryJob(id: id, sourceId: source, sourceName: "Shared synthetic name", provider: "lever",
                title: title, company: "Shared synthetic name", url: "https://jobs.lever.co/" + board + "/" + String(id.split(separator: ":").last!),
                location: "Riyadh", country: "SA", remote: false, summary: "Original synthetic evidence", publishedAt: nil,
                updatedAt: nil, checkedAt: checked, stale: stale, autoApplySupported: true)
        }
        func source(_ id: String, _ status: String, _ matched: Int) -> DiscoverySourceStatus {
            let board = String(id.split(separator: ":").last!)
            return DiscoverySourceStatus(id: id, name: "Shared synthetic name", provider: "lever",
                boardUrl: "https://jobs.lever.co/" + board, status: status, checkedAt: laterChecked,
                availableCount: matched, matchedCount: matched, limited: false,
                error: status == "unavailable" ? DiscoveryProviderIssue(code: "synthetic_unavailable", message: "Synthetic board unavailable") : nil)
        }
        let originalA = job(a, aID, "Original A title", firstChecked)
        let originalB = job(b, bID, "Original B title", firstChecked)
        let laterB = job(b, bLaterID, "New B result", laterChecked)
        let first = DiscoveryPage(ok: true, version: 1, generatedAt: firstChecked, status: "complete",
            jobs: [originalA, originalB], sources: [source(a, "fresh", 1), source(b, "fresh", 2)],
            nextCursor: "next", totalMatches: 3, limited: false, notice: "Synthetic first page")
        for (status, repeated, collision, staleA) in [
            ("fresh", false, false, false), ("stale", false, false, true),
            ("unavailable", false, false, true), ("fresh", true, false, true),
            ("fresh", false, true, false)
        ] {
            let service = DiscoveryStub(first)
            let (model, file) = store(service)
            model.query.sources = [a, b]
            await model.search()
            try check(model.jobs == [originalA, originalB] && model.canLoadMore,
                "The first page keeps both same-named boards fresh before pagination")
            var nextJobs = [laterB]
            if repeated { nextJobs.insert(job(a, aID, "Changed A title", laterChecked, stale: true), at: 0) }
            if collision { nextJobs.insert(job(b, aID, "Wrong-board collision", laterChecked, stale: true), at: 0) }
            let next = DiscoveryPage(ok: true, version: 1, generatedAt: laterChecked,
                status: status == "fresh" && !repeated ? "complete" : "partial", jobs: nextJobs,
                sources: [source(a, status, 1), source(b, "fresh", 2)], nextCursor: nil,
                totalMatches: 3, limited: false, notice: "Synthetic later page")
            service.handle = { _, cursor in
                guard cursor == "next" else { throw DiscoveryFailure(message: "Unexpected cursor") }
                return next
            }
            await model.search(more: true)
            try check(model.error == nil && model.jobs.count == 3 && model.jobs[2] == laterB,
                "The later page appends its new result without replacing first-page rows")
            try check(model.jobs[0].stale == staleA && model.jobs[0].title == originalA.title
                && model.jobs[0].url == originalA.url && model.jobs[0].checkedAt == firstChecked,
                "Only the matching retained board or repeated posting loses freshness; original evidence stays intact")
            try check(model.jobs[1] == originalB && model.jobs[1].sourceName == model.jobs[0].sourceName,
                "A different board with the same display name stays fresh")
            let reopened = CareerDiscoveryStore(file: file, service: service)
            try check(reopened.jobs == model.jobs, "Retained-row freshness survives the actual saved-search restart")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(first); let (model, _) = store(service)
            model.query.sources = [a, b]; await model.search()
            let unavailable = DiscoveryPage(ok: true, version: 1, generatedAt: laterChecked, status: "unavailable",
                jobs: [], sources: [source(a, "unavailable", 0), source(b, "unavailable", 0)],
                nextCursor: nil, totalMatches: 0, limited: false, notice: "Synthetic failed continuation")
            service.handle = { _, _ in unavailable }
            await model.search(more: true)
            try check(model.jobs == [originalA, originalB] && model.restoredResults && model.needsNewSearch
                && model.error != nil, "An empty unavailable continuation keeps the prior rows and marks the whole visible result historical")
            try check(model.jobs.allSatisfy { !$0.stale }
                && model.jobs.allSatisfy { DiscoveryPresentation.detailFreshnessKey(stale: $0.stale, restored: model.restoredResults) == "Previous result · check employer" },
                "Those retained rows are not individually stale, so the posting detail still has to warn that the search is an earlier check")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(first); let (model, _) = store(service)
            model.query.sources = [a, b]; await model.search()
            let displayedQuery = model.lastQuery
            model.query.keywords = "unrelated new search"
            service.handle = { _, _ in throw URLError(.notConnectedToInternet) }
            await model.search()
            try check(model.jobs == [originalA, originalB] && model.lastQuery == displayedQuery
                && model.error != nil && model.canRetrySubmittedSearch && !model.restoredResults,
                "A failed unrelated search cannot apply stale markers or replace an earlier query's rows")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(first); let (model, _) = store(service)
            model.query.sources = [a, b]; await model.search()
            let arrived = job(a, a + ":20000000-0000-4000-8000-000000000004", "New A result", laterChecked)
            let next = DiscoveryPage(ok: true, version: 1, generatedAt: laterChecked, status: "partial", jobs: [arrived],
                sources: [source(a, "unavailable", 0), source(b, "fresh", 1)], nextCursor: nil,
                totalMatches: 3, limited: false, notice: "Synthetic unavailable board still returned a row")
            service.handle = { _, cursor in
                guard cursor == "next" else { throw DiscoveryFailure(message: "Unexpected cursor") }
                return next
            }
            await model.search(more: true)
            try check(model.jobs.count == 3 && model.jobs[0].stale && model.jobs[0].title == originalA.title
                && model.jobs[1] == originalB && model.jobs[2].id == arrived.id && model.jobs[2].title == arrived.title
                && model.jobs[2].url == arrived.url && model.jobs[2].stale && model.jobs[2].checkedAt == laterChecked,
                "A new row from an unavailable board is kept as stale, and only that board's earlier row is weakened")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(first); let (model, _) = store(service)
            model.query.sources = [a, b]
            let held = DiscoveryPage(ok: true, version: 1, generatedAt: firstChecked, status: "partial",
                jobs: [originalB], sources: [source(a, "unavailable", 0), source(b, "fresh", 1)],
                nextCursor: "next", totalMatches: 2, limited: false, notice: "Synthetic retained posting while one board is down")
            let recovered = job(a, a + ":20000000-0000-4000-8000-000000000009", "Recovered board result", laterChecked)
            service.handle = { _, cursor in
                if cursor == nil { return held }
                guard cursor == "next" else { throw DiscoveryFailure(message: "Unexpected cursor") }
                let selected = originalB
                let rewritten = DiscoveryJob(id: selected.id, sourceId: a, sourceName: "Recovered other employer", provider: "lever",
                    title: "Replaced title", company: "Recovered other employer",
                    url: "https://jobs.lever.co/synthetic-a/" + String(selected.id.split(separator: ":").last!),
                    location: "Jeddah", country: "SA", remote: false, summary: "Synthetic employer swap", publishedAt: nil,
                    updatedAt: nil, checkedAt: laterChecked, stale: false)
                return DiscoveryPage(ok: true, version: 1, generatedAt: laterChecked, status: "complete",
                    jobs: [rewritten, recovered], sources: [source(a, "fresh", 1), source(b, "fresh", 1)],
                    nextCursor: nil, totalMatches: 2, limited: false, notice: "Synthetic recovered board")
            }
            await model.search()
            let selected = model.jobs[0]
            await model.search(more: true)
            let returned = model.jobs.first { $0.id == selected.id }
            try check(returned?.company == selected.company && returned?.url == selected.url
                && returned?.sourceId == selected.sourceId && returned?.title == selected.title
                && returned?.sourceName == selected.sourceName
                && model.jobs.contains { $0.id == recovered.id && $0.sourceId == a },
                "After another board recovers, the selected retained posting still refers to the same employer")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(first); let (model, _) = store(service)
            model.query.sources = [a, b]; model.query.location = "Riyadh"; await model.search()
            let submitted = model.lastQuery
            let gate = DiscoveryGate()
            service.handle = { _, _ in try await gate.wait() }
            let request = Task { await model.search(more: true) }
            try await waitUntil { gate.started }
            model.query.location = "Jeddah"
            gate.finish(DiscoveryPage(ok: true, version: 1, generatedAt: laterChecked, status: "complete", jobs: [laterB],
                sources: [source(a, "fresh", 1), source(b, "fresh", 2)], nextCursor: nil, totalMatches: 3,
                limited: false, notice: "Synthetic page that arrived after the draft changed"))
            await request.value
            try check(service.calls.last?.0 == submitted && service.calls.last?.1 == "next"
                && model.jobs == [originalA, originalB] && model.lastQuery == submitted
                && model.query.location == "Jeddah" && model.error != nil && !model.isSearching,
                "A later page that arrives after the location changes cannot replace the retained rows")
            scenarios += 1
        }
        for (label, edit) in [
            ("keywords", { (model: CareerDiscoveryStore) in model.query.keywords = "Analyst" }),
            ("board selection", { (model: CareerDiscoveryStore) in model.query.sources = [a] }),
            ("remote filter", { (model: CareerDiscoveryStore) in model.query.remoteOnly = true })
        ] {
            let service = DiscoveryStub(first); let (model, _) = store(service)
            model.query.sources = [a, b]; model.query.keywords = "Designer"; await model.search()
            let submitted = model.lastQuery
            let gate = DiscoveryGate()
            service.handle = { _, _ in try await gate.wait() }
            let request = Task { await model.search(more: true) }
            try await waitUntil { gate.started }
            edit(model)
            gate.finish(DiscoveryPage(ok: true, version: 1, generatedAt: laterChecked, status: "complete", jobs: [laterB],
                sources: [source(a, "fresh", 1), source(b, "fresh", 2)], nextCursor: nil, totalMatches: 3,
                limited: false, notice: "Synthetic page that arrived after the draft changed"))
            await request.value
            try check(service.calls.last?.0 == submitted && service.calls.last?.1 == "next"
                && model.jobs == [originalA, originalB] && model.lastQuery == submitted
                && model.query != submitted && model.error != nil && !model.isSearching,
                "A later page that arrives after the \(label) changes cannot replace the retained rows")
            scenarios += 1
        }
    }
    private func saudiSource(_ url: String, name: String, country: String? = nil, id: String? = nil) -> DiscoverySource {
        guard let identity = DiscoveryPolicy.canonicalBoard(url) else { preconditionFailure("Invalid synthetic board URL") }
        return DiscoverySource(id: id ?? identity.id, name: name, provider: identity.provider,
            region: identity.region, board: identity.board, boardUrl: url, employerCountry: country)
    }
    private func runSaudiEmployerChoiceChecks() async throws {
        let north = saudiSource("https://job-boards.greenhouse.io/synthetic-north", name: "North Studio", country: "SA")
        let east = saudiSource("https://jobs.eu.lever.co/synthetic-east", name: "East Studio", country: "SA")
        let south = saudiSource("https://job-boards.eu.greenhouse.io/synthetic-south", name: "South Studio", country: "SA")
        let plain = saudiSource("https://jobs.lever.co/synthetic-plain", name: "Plain Studio")
        let lowercase = saudiSource("https://jobs.lever.co/synthetic-lowercase", name: "Lowercase Studio", country: "sa")
        let mismatched = saudiSource(plain.boardUrl, name: "Wrong identity", country: "SA", id: "greenhouse:wrong-identity")
        let group = [north, east, south]
        try check(group.map(\.id) == ["greenhouse:synthetic-north", "lever:eu:synthetic-east", "greenhouse:synthetic-south"],
            "The synthetic URLs produce the same canonical source IDs as the hosted directory")
        let legacy = try JSONDecoder().decode(DiscoverySource.self, from: Data(#"{"id":"lever:global:synthetic-plain","name":"Plain Studio","provider":"lever","region":"global","board":"synthetic-plain","boardUrl":"https://jobs.lever.co/synthetic-plain"}"#.utf8))
        try check(legacy.employerCountry == nil, "Older directory entries still decode without optional country metadata")

        for count in 0...3 {
            let service = DiscoveryStub(fixture)
            service.directory = DiscoveryCatalog(ok: true, version: 1, defaultSources: [plain.id],
                sources: [plain, lowercase, mismatched] + Array(group.prefix(count)),
                limits: DiscoveryLimits(maxSources: 4, pageSize: 50, maxJobsPerSource: 500), notice: "Synthetic")
            let (model, file) = store(service)
            try check(model.saudiEmployerChoice() == nil, "The chooser waits for the directory")
            await model.loadCatalog()
            try check(model.catalog != nil, "An unrelated or malformed optional country mark does not disable the directory")
            let choice = model.saudiEmployerChoice()
            try check(choice?.sourceIDs == (count == 0 ? nil : Array(group.prefix(count)).map(\.id))
                && choice?.names == (count == 0 ? nil : Array(group.prefix(count)).map(\.name)),
                "The chooser offers exactly the zero to three valid Saudi entries in directory order")
            model.query.keywords = "Designer"; model.query.location = "Riyadh"; model.query.remoteOnly = true
            let previousDefaults = model.catalog?.defaultSources
            try check(model.selectSaudiEmployers() == (count > 0), "Only a nonempty Saudi group can be selected")
            try check(model.query.sources == Array(group.prefix(count)).map(\.id) && model.query.keywords == "Designer"
                && model.query.location == "Riyadh" && model.query.remoteOnly && model.catalog?.defaultSources == previousDefaults
                && service.calls.isEmpty && model.jobs.isEmpty && model.lastQuery == nil,
                "Explicit selection keeps other filters and defaults and never starts Search")
            let reopened = CareerDiscoveryStore(file: file, service: service)
            try check(reopened.query.sources == model.query.sources, "The explicit source choice survives local restart")
            scenarios += 1
        }

        let service = DiscoveryStub(fixture)
        service.directory = DiscoveryCatalog(ok: true, version: 1, defaultSources: [plain.id],
            sources: [plain] + group, limits: DiscoveryLimits(maxSources: 4, pageSize: 50, maxJobsPerSource: 500), notice: "Synthetic")
        let (model, _) = store(service)
        await model.loadCatalog()
        await model.search()
        let priorJobs = model.jobs, priorQuery = model.lastQuery, priorHistory = model.searchHistory
        let calls = service.calls.count
        model.query.sources = [plain.id]
        try check(model.selectSaudiEmployers() && model.query.sources == [plain.id] + group.map(\.id),
            "A custom board stays selected and missing Saudi boards fill only available capacity")
        try check(service.calls.count == calls && model.jobs == priorJobs && model.lastQuery == priorQuery
            && model.searchHistory == priorHistory, "Selecting boards does not replace saved search results or history")
        model.query.sources = [north.boardUrl, plain.id]
        try check(model.selectSaudiEmployers() && model.query.sources == [north.boardUrl, plain.id, east.id, south.id],
            "An already chosen public URL is not added again under its canonical ID")
        model.query.sources = [plain.id, "greenhouse:a", "greenhouse:b"]
        let full = model.query.sources
        try check(!model.selectSaudiEmployers() && model.query.sources == full
            && model.error == "Choose up to four employer boards per search." && service.calls.count == calls,
            "An over-cap custom choice is preserved without a search")
        scenarios += 1
    }
    private func runSavedSaudiCityFirstSearchChecks() async throws {
        let local = saudiSource("https://job-boards.greenhouse.io/synthetic-local", name: "Local Studio", country: "SA")
        let defaultBoard = saudiSource("https://jobs.lever.co/synthetic-default", name: "Default Studio")
        let service = DiscoveryStub(fixture)
        service.directory = DiscoveryCatalog(ok: true, version: 1, defaultSources: [defaultBoard.id],
            sources: [defaultBoard, local], limits: DiscoveryLimits(maxSources: 4, pageSize: 50, maxJobsPerSource: 500),
            notice: "Synthetic saved-city search")
        let (model, _) = store(service)
        try check(model.savedSaudiCitySearchChoice(city: "Riyadh", country: "SA") == nil,
            "A saved city waits for the validated directory")
        await model.loadCatalog()
        try check(model.savedSaudiCitySearchChoice(city: " Riyadh ", country: "SA")?.sourceIDs == [local.id],
            "Only a canonical Saudi profile and a marked public employer board offer the shortcut")
        for country in ["", "US", "Saudi Arabia", "sa"] {
            try check(model.savedSaudiCitySearchChoice(city: "Riyadh", country: country) == nil,
                "Unknown or noncanonical profile country keeps the city-only action")
        }
        try check(model.savedSaudiCitySearchChoice(city: " ", country: "SA") == nil
            && model.savedSaudiCitySearchChoice(city: String(repeating: "R", count: 101), country: "SA") == nil,
            "An empty or oversized saved city never enters the public query")
        model.query.keywords = "Designer"
        try check(model.savedSaudiCitySearchChoice(city: "Riyadh", country: "SA") == nil, "Role words remain an edited search")
        model.query = DiscoveryQuery(location: "Jeddah")
        try check(model.savedSaudiCitySearchChoice(city: "Riyadh", country: "SA") == nil, "An edited city remains intact")
        model.query = DiscoveryQuery(remoteOnly: true)
        try check(model.savedSaudiCitySearchChoice(city: "Riyadh", country: "SA") == nil, "Remote preference remains intact")
        model.query = DiscoveryQuery(sources: [defaultBoard.id])
        try check(model.savedSaudiCitySearchChoice(city: "Riyadh", country: "SA") == nil, "A chosen board remains intact")
        model.query = DiscoveryQuery()

        let gate = DiscoveryGate()
        service.handle = { _, _ in try await gate.wait() }
        let pending = Task { await model.searchSavedSaudiCity(city: " Riyadh ", country: "SA") }
        try await waitUntil { gate.started }
        try check(model.isSearching && model.savedSaudiCitySearchChoice(city: "Riyadh", country: "SA") == nil
            && service.calls.count == 1 && service.calls[0].0 == DiscoveryQuery(sources: [local.id], location: "Riyadh")
            && service.calls[0].1 == nil,
            "One tap sends exactly one public Saudi-board query with the saved city and no profile fields")
        await model.searchSavedSaudiCity(city: "Riyadh", country: "SA")
        try check(service.calls.count == 1, "A second tap during the first request never submits again")
        let checked = ISO8601DateFormatter().string(from: Date())
        gate.finish(DiscoveryPage(ok: true, version: 1, generatedAt: checked, status: "complete", jobs: [],
            sources: [DiscoverySourceStatus(id: local.id, name: local.name, provider: local.provider,
                boardUrl: local.boardUrl, status: "fresh", checkedAt: checked, availableCount: 0,
                matchedCount: 0, limited: false, error: nil)], nextCursor: nil, totalMatches: 0,
            limited: false, notice: "Synthetic public zero"))
        await pending.value
        try check(model.lastQuery == DiscoveryQuery(sources: [local.id], location: "Riyadh")
            && model.query == model.lastQuery && !model.isSearching,
            "The one-tap search finishes with the exact selected board and city")
        scenarios += 1

        let zeroService = DiscoveryStub(fixture)
        zeroService.directory = service.directory
        zeroService.handle = { _, _ in
            DiscoveryPage(ok: true, version: 1, generatedAt: checked, status: "complete", jobs: [],
                sources: [DiscoverySourceStatus(id: defaultBoard.id, name: defaultBoard.name,
                    provider: defaultBoard.provider, boardUrl: defaultBoard.boardUrl, status: "fresh",
                    checkedAt: checked, availableCount: 0, matchedCount: 0, limited: false, error: nil)],
                nextCursor: nil, totalMatches: 0, limited: false, notice: "Synthetic default zero")
        }
        let (zero, _) = store(zeroService)
        await zero.loadCatalog(); await zero.search()
        try check(zero.savedSaudiCitySearchChoice(city: "الرياض", country: "SA")?.sourceIDs == [local.id],
            "A complete untouched default zero also offers the explicit saved-city action")
        await zero.searchSavedSaudiCity(city: "الرياض", country: "SA")
        try check(zeroService.calls.count == 2 && zeroService.calls[1].0 == DiscoveryQuery(sources: [local.id], location: "الرياض"),
            "The second search keeps the Arabic saved city and selects only the marked board")
        scenarios += 1

        let failureService = DiscoveryStub(fixture)
        failureService.directory = service.directory
        failureService.handle = { _, _ in throw URLError(.notConnectedToInternet) }
        let (failed, _) = store(failureService)
        await failed.loadCatalog(); await failed.search()
        try check(failed.error != nil && failed.savedSaudiCitySearchChoice(city: "Riyadh", country: "SA") == nil,
            "A failed default search keeps its retry controls instead of changing scope")
        scenarios += 1
    }
    private func runEmployerTypeChecks() throws {
        let sample = fixture.jobs[0]
        func posting(_ summary: String, title: String = "Fictional role", company: String = "Fictional employer",
                     url: String? = nil, sourceId: String? = nil) -> DiscoveryJob {
            DiscoveryJob(id: sample.id, sourceId: sourceId ?? sample.sourceId, sourceName: sample.sourceName,
                provider: sample.provider, title: title, company: company, url: url ?? sample.url,
                location: sample.location, country: sample.country, remote: sample.remote, summary: summary,
                publishedAt: sample.publishedAt, updatedAt: sample.updatedAt, checkedAt: sample.checkedAt, stale: sample.stale)
        }
        for summary in [
            "We are an early-stage startup building scheduling software.",
            "About us: We're a startup that designs accessible tools.",
            "Company type: Startup. This role is open in Riyadh.",
            "نحن شركة ناشئة نطوّر أدوات تعليمية.",
            "نوع الشركة: شركة ناشئة، الوظيفة في الرياض."
        ] {
            try check(DiscoveryPresentation.employerType(posting(summary)) == .startup,
                "An explicit employer startup statement in the posting supplies the startup label")
        }
        for summary in [
            "We are a government agency providing public services.",
            "Our organization is a Saudi government entity.",
            "Employer type: Government department. This role is in Riyadh.",
            "نحن جهة حكومية نقدّم خدمات عامة.",
            "نوع جهة العمل: هيئة حكومية، الوظيفة في الرياض."
        ] {
            try check(DiscoveryPresentation.employerType(posting(summary)) == .government,
                "An explicit employer government statement in the posting supplies the government label")
        }
        for summary in [
            "We are a privately held company with a Riyadh office.",
            "Employer type: private-sector company.",
            "نحن شركة خاصة مقرّها الرياض."
        ] {
            try check(DiscoveryPresentation.employerType(posting(summary)) == .privateSector,
                      "An explicit private-sector claim supplies the private label")
        }
        for url in ["https://job-boards.greenhouse.io/tamara/jobs/12345", "https://apply.workable.com/foodics/j/FA123/"] {
            try check(DiscoveryPresentation.employerType(posting("", url: url)) == .privateSector,
                      "A verified private employer's own board supplies evidence without a description")
        }
        let nahdi = "https://efan.fa.em3.oraclecloud.com/hcmUI/CandidateExperience/en/sites/"
        try check(DiscoveryPresentation.employerType(posting("", url: nahdi + "CX_1/job/123", sourceId: "oracle:nahdi")) == .privateSector
            && DiscoveryPresentation.employerType(posting("", url: nahdi + "CX_7001/job/123", sourceId: "headcount:sa")) == .privateSector
            && DiscoveryPresentation.employerType(posting("", url: nahdi + "CX_2/job/123", sourceId: "headcount:sa")) == nil
            && DiscoveryPresentation.employerType(posting("", url: nahdi + "CX_1/job/123", sourceId: "oracle:other")) == nil
            && DiscoveryPresentation.employerType(posting("", url: nahdi.replacingOccurrences(of: "oraclecloud.com", with: "oraclecloud.com.example.org") + "CX_1/job/123", sourceId: "oracle:nahdi")) == nil,
                  "Only known Nahdi recruitment sites and confirmed source identities carry the private-sector label")
        for candidate in [
            posting("The employer posted an opening.", title: "Government Relations", company: "Startup Government Agency"),
            posting("We serve government clients and startup founders."),
            posting("Our funding comes from a government program; we are a private company."),
            posting("We are not a startup; we support startup incubators."),
            posting("We are a startup incubator for other founders."),
            posting("We are a startup-focused consultancy."),
            posting("Our team works with a government agency on this project."),
            posting("Our client states, 'we are a startup', while this agency handles recruiting."),
            posting("In this industry, another employer says \"we are a government agency\"."),
            posting("We are not a startup. Later our client says we are a startup."),
            posting("We are not a government agency; another employer says we are a government agency."),
            posting("Employer type: private-sector client, agencies only."),
            posting("We serve a private-sector employer."),
            posting("We are a government agency. We are a privately held company."),
            posting("", company: "Foodics", url: "https://careers.example.org/foodics/j/FA123/"),
            posting("We are a startup building software. We are a government agency serving citizens."),
            posting("")
        ] {
            try check(DiscoveryPresentation.employerType(candidate) == nil,
                "Names, roles, clients, funding, negation, ambiguous claims, and missing summaries supply no type")
        }
        try check(DiscoveryPresentation.employerType(posting("We are a government agency supporting a startup program.")) == .government,
            "Mentioning a startup program does not override the government's own description")
        try check(DiscoveryPresentation.employerType(posting("We are a startup serving government clients.")) == .startup,
            "Government clients do not make a self-described startup a government employer")
        try check(DiscoveryPresentation.employerType(posting("Our clients use public services. We are a startup building local tools.")) == .startup,
            "A separate client sentence does not hide the employer's later direct description")
        try check(DiscoveryPresentation.employerType(posting("We are not a startup; we are a government agency.")) == .government,
            "Denying startup status does not hide an explicit government-employer statement")
        try check(DiscoveryPresentation.employerType(posting("We are not a government agency. We are a startup.")) == .startup,
            "Denying government status does not hide an explicit startup statement")
        let oldPage = try JSONDecoder().decode(DiscoveryPage.self,
            from: JSONEncoder().encode(page(jobs: [posting("No employer type is stated.")])))
        try check(oldPage.jobs.count == 1 && DiscoveryPresentation.employerType(oldPage.jobs[0]) == nil,
            "An older result without employer-type evidence remains readable and unlabeled")
        scenarios += 1
    }
    private func runSaudiWorksiteEvidenceChecks() throws {
        let fixtures: [(String, String?, Bool)] = [
            ("Dubai, United Arab Emirates", "SA", false), ("دبي، الإمارات العربية المتحدة", "SA", false),
            ("Lyon, France", "SA", false), ("La Brea, Trinidad and Tobago", "SA", false),
            ("Sarajevo, Bosnia & Herzegovina", "SA", false), ("Riyadh, UAE", "SA", false), ("Dubai", "SA", false),
            ("Outside Riyadh, Saudi Arabia", "SA", true), ("خارج الرياض، السعودية", nil, true),
            ("Outside Riyadh", nil, false), ("Outside of the Kingdom of Saudi Arabia", "SA", false),
            ("خارج المملكة العربية السعودية", "SA", false), ("Remote within Saudi Arabia", "SA", true),
            ("Riyadh or Dubai, UAE", nil, true), ("Dubai, UAE / Jeddah", "SA", true),
            ("Riyadh, Saudi Arabia", "AE", false), ("Remote", nil, false), ("Olaya", "SA", true),
            ("Bahrain Causeway, Khobar", "SA", true), ("Riyadh - UAE", "SA", false),
            ("Dubai UAE", "SA", false), ("Cairo, EG", "SA", false), ("دبي الإمارات العربية المتحدة", "SA", false),
            ("United Arab Emirates – Dubai, Riyadh", "SA", false)
        ]
        for (location, country, expected) in fixtures {
            try check(SaudiJobLocation.containsSaudiWorksite(location, country: country) == expected,
                      "Saudi worksite evidence agrees with the fictional posting at " + location)
        }
        let riyadh = SaudiJobLocation.preferredCityMatcher(for: "Riyadh")
        for location in ["Outside Riyadh, Saudi Arabia", "خارج الرياض، السعودية",
                         "Outside of the Riyadh, Saudi Arabia", "باستثناء مدينة الرياض، السعودية",
                         "Riyadh, UAE; Jeddah, Saudi Arabia", "الرياض، الإمارات العربية المتحدة؛ جدة، السعودية"] {
            let sites = SaudiJobLocation.saudiWorksites(location, country: "SA")
            try check(!sites.isEmpty && riyadh.map { !SaudiJobLocation.matchesCity(sites, using: $0) } == true,
                      "The Saudi-wide and preferred-city filters share verified worksite alternatives at " + location)
        }
        scenarios += 1
    }
    private func runOracleDownloaderChecks() async throws {
        let now = Date()
        let formatter = ISO8601DateFormatter()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Riyadh")!
        let today = calendar.startOfDay(for: now)
        let cutoff = calendar.date(byAdding: .day, value: -29, to: today)!
        func day(_ offset: Int) -> String {
            formatter.string(from: calendar.date(byAdding: .day, value: offset, to: today)!)
        }
        func row(_ id: Int, _ overrides: [String: Any] = [:]) -> [String: Any] {
            var value: [String: Any] = [
                "Id": String(id), "Title": "Software Engineer", "PrimaryLocation": "Riyadh, Saudi Arabia",
                "PrimaryLocationCountry": "SA", "PostedDate": day(-1), "PostingEndDate": day(2)
            ]
            value.merge(overrides) { _, replacement in replacement }
            return value
        }
        let first = [
            row(1001),
            row(1002, ["PrimaryLocation": "Dubai, UAE", "PrimaryLocationCountry": "AE"]),
            row(1003, ["PrimaryLocationCountry": "AE"]),
            row(1004, ["PostedDate": formatter.string(from: cutoff.addingTimeInterval(-1))]),
            row(1005, ["PostedDate": formatter.string(from: cutoff)]),
            row(1006, ["PostedDate": NSNull()]),
            row(1007, ["PostedDate": day(1)]),
            row(1008, ["PostingEndDate": day(-1)]),
            row(1009, ["Title": "Registered Nurse"]),
            row(1010, ["PrimaryLocation": "Outside Saudi Arabia"]),
            row(1011, ["PostedDate": "not-a-date"]),
            row(1012, ["PrimaryLocation": "Remote", "PrimaryLocationCountry": NSNull()])
        ]
        let parsedFirst = [1001, 1004, 1005, 1006, 1009]
        let matchedFirst = [1001, 1005]
        let cases: [(name: String, total: Int, offsets: [Int], rows: [[[String: Any]]],
                     parsed: [Int], matched: [Int], incomplete: Bool)] = [
            ("short-then-complete", 13, [0, 12], [first, [row(1101)]],
             parsedFirst + [1101], matchedFirst + [1101], false),
            ("empty-continuation", 13, [0, 12], [first, []],
             parsedFirst, matchedFirst, true),
            ("three-page-cap", 15, [0, 12, 13], [first, [row(1101)], [row(1201)]],
             parsedFirst + [1101, 1201], matchedFirst + [1101, 1201], true),
            ("repeated-final-row", 13, [0, 12], [first, [row(1001)]],
             parsedFirst + [1001], matchedFirst, true),
            ("repeated-id-becomes-eligible", 13, [0, 12], [first, [row(1003)]],
             parsedFirst + [1003], matchedFirst + [1003], true),
            ("repeated-ids-become-cv-eligible", 15, [0, 12], [first, [row(1004), row(1006), row(1009)]],
             parsedFirst + [1004, 1006, 1009], matchedFirst + [1004, 1006, 1009], true),
            ("repeated-page-stalls", 99, [0, 12], [first, first],
             parsedFirst + parsedFirst, matchedFirst, true),
            ("overlap-with-progress", 15, [0, 12, 14], [first, [row(1001), row(1101)], [row(1201)]],
             parsedFirst + [1001, 1101, 1201], matchedFirst + [1101, 1201], true)
        ]
        let source = "oracle:synthetic-nahdi"
        func ids(_ values: [Int]) -> [String] { values.map { source + ":" + String($0) } }
        for test in cases {
            let pages = try zip(test.offsets, test.rows).map {
                try OracleBoardProtocol.Page(offset: $0.0, total: test.total, rows: $0.1)
            }
            OracleBoardProtocol.install(pages)
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [OracleBoardProtocol.self]
            configuration.urlCache = nil
            configuration.httpShouldSetCookies = false
            configuration.urlCredentialStorage = nil
            configuration.timeoutIntervalForRequest = 2
            configuration.timeoutIntervalForResource = 5
            let session = URLSession(configuration: configuration)
            defer { session.invalidateAndCancel() }

            let service = DiscoveryStub(fixture)
            let emptySources = fixture.sources.map { source in
                DiscoverySourceStatus(id: source.id, name: source.name, provider: source.provider, boardUrl: source.boardUrl,
                    status: "fresh", checkedAt: formatter.string(from: now), availableCount: 0, matchedCount: 0,
                    limited: false, error: nil)
            }
            service.handle = { query, _ in
                DiscoveryPage(ok: true, version: 1, generatedAt: formatter.string(from: now),
                    status: "complete", jobs: [], sources: emptySources.filter { query.sources.contains($0.id) },
                    nextCursor: nil, totalMatches: 0, limited: false, notice: "Fictional empty hosted boards")
            }
            var profile = PhoneApplicationProfile()
            profile.headline = "Software Engineer"; profile.city = "Riyadh"
            var downloaded: SaudiCVEmployerBoards.Snapshot?
            let search = CVJobSearch(profile: profile, service: service, includeSaudiBoards: true, directBoards: {
                let snapshot = await SaudiCVEmployerBoards.oracle(boardID: "synthetic-nahdi",
                    origin: "https://oracle-fixture.example.invalid", site: "CX_1",
                    employer: "Fictional Oracle employer", session: session, now: now)
                downloaded = snapshot
                return snapshot
            })
            await search.start()
            guard let snapshot = downloaded else { throw DiscoveryFailure(message: "The direct-board fixture did not run.") }
            let observed = OracleBoardProtocol.observed
            try check(observed.requests == test.offsets.count && observed.offsets == test.offsets,
                "\(test.name): the real downloader sends the exact bounded requests, including raw-row offsets")
            try check(snapshot.jobs.map(\.id) == ids(test.parsed) && snapshot.incomplete == test.incomplete,
                "\(test.name): the downloader retains exactly the accepted source rows and truthful coverage")
            try check(snapshot.jobs.allSatisfy {
                $0.sourceId == source && $0.provider == "oracle" && $0.country == "SA"
                    && $0.company == "Fictional Oracle employer"
                    && $0.url == "https://oracle-fixture.example.invalid/hcmUI/CandidateExperience/en/sites/CX_1/job/"
                        + String($0.id.split(separator: ":").last!)
            }, "\(test.name): parsed postings retain their source, Saudi evidence and constructed job URLs")
            try check(search.matchingJobs.map(\.id).sorted() == ids(test.matched).sorted() && search.otherJobs.isEmpty,
                "\(test.name): final CV results enforce Saudi location, the exact 30-day boundary, known dates and relevance")
            try check(search.incomplete == test.incomplete && !search.isLoading && !search.canLoadMore,
                "\(test.name): direct-board coverage reaches the final CV result without another page or retry")
            try check(snapshot.paginationIncomplete == test.incomplete && search.coverageWarning ==
                (test.incomplete ? "Some result pages could not be fully checked." : nil),
                "\(test.name): Oracle paging evidence reaches the final CV coverage explanation")
            print("PASS Oracle \(test.name): offsets=\(observed.offsets), downloaded=\(snapshot.jobs.count), CV matches=\(search.matchingJobs.count), incomplete=\(search.incomplete)")
            scenarios += 1
        }
    }

    private func runSaudiPostingChecks() throws {
        let firstNahdiPage = SaudiCVEmployerBoards.oraclePageProgress(offset: 0, returnedCount: 28,
            total: 29, limit: 100, hasRemainingPageBudget: true)
        let finalNahdiPage = SaudiCVEmployerBoards.oraclePageProgress(offset: 28, returnedCount: 1,
            total: 29, limit: 100, hasRemainingPageBudget: true)
        let emptyBeforeTotal = SaudiCVEmployerBoards.oraclePageProgress(offset: 28, returnedCount: 0,
            total: 29, limit: 100, hasRemainingPageBudget: true)
        let exhaustedBudget = SaudiCVEmployerBoards.oraclePageProgress(offset: 200, returnedCount: 28,
            total: 500, limit: 100, hasRemainingPageBudget: false)
        try check(firstNahdiPage == .next(28) && finalNahdiPage == .complete
            && emptyBeforeTotal == .incomplete && exhaustedBudget == .incomplete,
            "Nahdi's 28-of-29 first response advances by actual rows, retrieves the final row, and keeps empty or exhausted pages partial")
        let syntheticJobCount = 21
        let offsets = SaudiCVEmployerBoards.sapTilePageOffsets()
        let syntheticOffsets = offsets.filter { $0 < syntheticJobCount }
        try check(syntheticOffsets == [0, 5, 10, 15, 20]
            && offsets.count == SaudiCVEmployerBoards.sapTileMaximumPages && offsets.last == 55,
            "A synthetic 21-job Saudia board reaches page five while the request plan remains capped at twelve pages")
        let now = ISO8601DateFormatter().date(from: "2026-12-06T12:00:00Z")!
        let origin = "https://careers.zatca.gov.sa"
        func posting(_ address: String, posted: String = "Fri Dec 04 02:00:00 UTC 2026",
                     deadline: String? = "Thu Dec 10 21:00:00 UTC 2026", host: String? = nil) -> SaudiCVEmployerBoards.Snapshot {
            let closing = deadline.map { "<meta itemprop=\"validThrough\" content=\"\($0)\">" } ?? ""
            let markup = """
            <meta itemprop="streetAddress" content="\(address)">
            <meta itemprop="datePosted" content="\(posted)">
            \(closing)
            """
            return SaudiCVEmployerBoards.sapTileResult(html: markup, postingID: "1",
                url: (host ?? origin) + "/job/Example/1/", title: "Operations supervisor", source: "zatca",
                employer: "Example", now: now)
        }
        let current = posting("Riyadh, SA")
        try check(current.jobs.count == 1 && !current.incomplete &&
            current.jobs.first.map { DiscoveryPresentation.employerType($0) == .government && CVJobSearch.recentlyPosted($0, now: now) } == true,
            "A current Saudi job on the official government feed is recognized and dated")
        var earlier = current.jobs[0]
        earlier.stale = true
        try check(DiscoveryPresentation.detailExternalLinkKey(job: current.jobs[0], restored: false) == "Open official government posting"
            && DiscoveryPresentation.detailExternalLinkKey(job: current.jobs[0], restored: true) == "Open employer posting"
            && DiscoveryPresentation.detailExternalLinkKey(job: earlier, restored: false) == "Open employer posting",
            "The verified government action names its official origin only for current results")
        try check(posting("Dubai, AE").jobs.isEmpty &&
            posting("Riyadh, SA", deadline: "Sat Dec 05 21:00:00 UTC 2026").jobs.isEmpty &&
            posting("Riyadh, SA", posted: "unknown").jobs.isEmpty,
            "Other countries and closed or undated roles do not enter the Saudi results")
        let noDeadline = posting("Riyadh, SA", deadline: nil)
        let invalidDeadline = posting("Riyadh, SA", deadline: "unknown")
        try check(noDeadline.jobs.count == 1 && invalidDeadline.jobs.isEmpty && invalidDeadline.incomplete &&
            [noDeadline.jobs[0].provider, "oracle"].allSatisfy {
                DiscoveryPresentation.detailFreshnessKey(stale: false, restored: false, provider: $0) == "Application availability unverified"
            }, "Listing presence and a future closing date never imply that applications were verified")
        try check(posting("Riyadh, SA", host: "https://careers.zatca.gov.sa.example.org").jobs.first
            .map(SaudiCVEmployerBoards.isGovernmentPosting) == false,
            "A matching source label cannot confer government status on a different host")
        let selfClaim = DiscoveryJob(id: "fictional-government-claim", sourceId: "sap:zatca", sourceName: "Fictional government board",
            provider: "sap", title: "Examiner", company: "Fictional employer", url: "https://careers.zatca.gov.sa.example.org/job/Example/1/",
            location: "Riyadh", country: "SA", remote: false, summary: "We are a government agency.",
            publishedAt: nil, updatedAt: nil, checkedAt: fixture.generatedAt, stale: false)
        try check(DiscoveryPresentation.employerType(selfClaim) == .government &&
            DiscoveryPresentation.detailExternalLinkKey(job: selfClaim, restored: false) == "Apply on the employer’s website",
            "The employer's government self-description cannot give its action an official label")
        scenarios += 1
    }
    private func runLicensedRefreshCheck() async throws {
        let service = DiscoveryStub(fixture)
        let stamp = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-3_600))
        func job(_ url: String) -> DiscoveryJob {
            DiscoveryJob(id: "headcount:sa:synthetic", sourceId: "headcount:sa", sourceName: "Headcount Labs",
                provider: "headcount", title: "Software Engineer", company: "Example", url: url,
                location: "Riyadh, Saudi Arabia", country: "SA", remote: nil, summary: "", publishedAt: stamp,
                updatedAt: nil, checkedAt: stamp, stale: false, autoApplySupported: false)
        }
        var profile = PhoneApplicationProfile()
        profile.headline = "Software Engineer"
        let search = CVJobSearch(profile: profile, service: service)
        let previous = job("https://example.org/jobs/previous")
        service.licensedCVJobs = [previous]
        await search.start()
        try check(search.matchingJobs.contains(previous), "A current licensed listing appears automatically from the CV")
        let original = try JSONEncoder().encode(job("https://example.org/jobs/replacement"))
        var wire = try JSONSerialization.jsonObject(with: original) as! [String: Any]
        wire["publishedPay"] = ["min": 12_000, "max": 16_000, "currency": "SAR", "interval": "month"]
        let replacement = try JSONDecoder().decode(DiscoveryJob.self, from: JSONSerialization.data(withJSONObject: wire))
        try check(previous.publishedPay == nil &&
                    replacement.publishedPay == PublishedPostingPay(min: 12_000, max: 16_000, currency: "SAR", interval: "month"),
                  "Existing feeds and the additive published pay field both decode on the phone")
        service.licensedCVJobs = [replacement]
        await search.retry()
        try check(search.matchingJobs.filter { $0.provider == "headcount" } == [replacement],
                  "A new employer URL replaces the old representation of the same listing")
        service.licensedCVJobs = []
        await search.retry()
        try check(search.matchingJobs.allSatisfy { $0.provider != "headcount" },
                  "A closed listing disappears when the licensed source returns a fresh empty page")
        scenarios += 1
    }
    private func runBilingualCVLocationRankingCheck() async throws {
        let service = DiscoveryStub(fixture)
        let now = Date()
        func job(_ id: String, _ location: String, age: TimeInterval) -> DiscoveryJob {
            let stamp = ISO8601DateFormatter().string(from: now.addingTimeInterval(-age))
            return DiscoveryJob(id: "headcount:sa:" + id, sourceId: "headcount:sa", sourceName: "Headcount Labs",
                provider: "headcount", title: "Software Engineer", company: "Example", url: "https://example.org/jobs/" + id,
                location: location, country: "SA", remote: nil, summary: "", publishedAt: stamp,
                updatedAt: nil, checkedAt: stamp, stale: false, autoApplySupported: false)
        }
        let riyadh = job("riyadh", "Riyadh, Saudi Arabia", age: 7_200)
        let jeddah = job("jeddah", "جِدَّة، السعودية", age: 3_600)
        let province = job("kharj", "Al Kharj, Riyadh Province, Saudi Arabia", age: 1_800)
        service.licensedCVJobs = [province, jeddah, riyadh]

        var profile = PhoneApplicationProfile()
        profile.headline = "Software Engineer"
        for (city, expected) in [("الرياض", riyadh), ("Jeddah", jeddah)] {
            profile.city = city
            let search = CVJobSearch(profile: profile, service: service)
            await search.start()
            let ranked = search.matchingJobs.filter { $0.provider == "headcount" }
            try check(ranked.first == expected && ranked.count == 3,
                      "The CV city is prioritized across languages while matches from other Saudi cities remain visible")
            try check(search.results.contains { $0.job == expected && $0.inCVCity && $0.basis == .title("Software Engineer") },
                      "The matching city and title are independently available to the job detail")
        }
        scenarios += 1
    }
    private func runBilingualCVOccupationsCheck() async throws {
        let service = DiscoveryStub(fixture)
        let stamp = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-3_600))
        func job(_ id: String, _ title: String) -> DiscoveryJob {
            DiscoveryJob(id: "headcount:sa:" + id, sourceId: "headcount:sa", sourceName: "Headcount Labs",
                provider: "headcount", title: title, company: "Fictional employer", url: "https://example.org/jobs/" + id,
                location: "Riyadh, Saudi Arabia", country: "SA", remote: nil, summary: "", publishedAt: stamp,
                updatedAt: nil, checkedAt: stamp, stale: false, autoApplySupported: false)
        }

        let pairs = [
            ("Software Engineer", "مُهندِسة البَرمجيات", "Senior Software Developer"),
            ("Software Developer", "مطور البرمجيات", "مطورة الأعمال"),
            ("Business Developer", "مطورة الأعمال", "Backend Developer"),
            ("Accountant", "مُحـاسِبة", "Accountant Assistant"),
            ("محللة البيانات", "Data Analyst, Riyadh", "Assistant Data Analyst"),
            ("Cybersecurity Analyst", "مُحلل الأَمْن السيبراني", "Cybersecurity Engineer"),
            ("مهندسة مدنية", "Civil Engineer", "Mechanical Engineer"),
            ("Registered Nurse", "ممرضة مسجلة", "مساعدة ممرضة مسجلة"),
            ("HR Specialist", "أخصائية الموارد البشرية", "Human Resources Director"),
            ("Project Manager", "مديرة المشاريع", "Assistant Project Manager")
        ]
        for (target, title, nearMiss) in pairs {
            let expected = job("equivalent", title)
            service.licensedCVJobs = [expected, job("near-miss", nearMiss)]
            var profile = PhoneApplicationProfile()
            profile.targetRoles = target
            let search = CVJobSearch(profile: profile, service: service)
            await search.start()
            try check(search.matchingJobs.filter { $0.provider == "headcount" } == [expected],
                      "An equivalent job title matches \(target) without promoting \(nearMiss)")
            if ["Software Developer", "Business Developer"].contains(target) {
                try check(search.otherJobs.allSatisfy { $0.title != nearMiss },
                          "Business and software development never appear as each other’s related roles")
            }
            try check(search.results.first { $0.job == expected }?.basis == .equivalentTitle(target),
                      "The equivalent title keeps its own explanation for \(target)")
            try check(service.latestLicensedTitles.first == target && service.latestLicensedTitles.count >= 2 &&
                      service.latestLicensedTitles.count <= 6, "The licensed request prioritizes \(target) plus a localized alias")
        }

        let accountant = job("staff", "Internal Accountant")
        let tamheer = job("tamheer", "مُحاسب - تمهير")
        let coOp = job("co-op", "محاسبة - التدريب التعاوني")
        let graduate = job("graduate", "محاسب – برنامج تطوير الخريجين")
        let internship = job("intern", "Accountant Intern")
        let unrelatedTamheer = job("tamheer-data", "Tamheer Data Analyst")
        service.licensedCVJobs = [accountant, tamheer, coOp, graduate, internship, unrelatedTamheer]
        var profile = PhoneApplicationProfile()
        profile.targetRoles = "Accountant"
        let professional = CVJobSearch(profile: profile, service: service)
        await professional.start()
        try check(professional.matchingJobs.filter { $0.provider == "headcount" } == [accountant],
                  "A normal occupation target keeps professional openings separate from programs")
        try check(Set(professional.otherJobs.filter { $0.provider == "headcount" }.map(\.id)) ==
                    Set([tamheer, coOp, graduate, internship].map(\.id)) &&
                    professional.results.first { $0.job == accountant }?.program == nil &&
                    Set(professional.results.compactMap(\.program)) == Set(SaudiTrainingProgram.allCases),
                  "Relevant training is labeled, unrelated Tamheer is hidden, and internal is not intern")

        let board = fixture.sources[0]
        func sharedPosting(_ number: Int, _ title: String, inSaudi: Bool = true) -> DiscoveryJob {
            DiscoveryJob(id: "shared-training-\(number)", sourceId: board.id, sourceName: board.name, provider: board.provider,
                title: title, company: "Fictional employer", url: board.boardUrl + "/jobs/\(number)",
                location: inSaudi ? "Riyadh" : "Dubai, UAE", country: inSaudi ? "SA" : "AE", remote: false,
                summary: "Prior Tamheer experience preferred.", publishedAt: stamp, updatedAt: nil, checkedAt: stamp, stale: false)
        }
        let shared: [(DiscoveryJob, SaudiTrainingProgram?)] = [(sharedPosting(2001, accountant.title), nil),
            (sharedPosting(2002, tamheer.title), .tamheer), (sharedPosting(2003, coOp.title), .coOp),
            (sharedPosting(2004, graduate.title), .graduate), (sharedPosting(2005, internship.title), .internship)]
        let foreign = sharedPosting(2006, "Accountant Co-op", inSaudi: false)
        let sharedRows = shared.map(\.0) + [foreign]
        let boardStatus = DiscoverySourceStatus(id: board.id, name: board.name, provider: board.provider, boardUrl: board.boardUrl,
            status: "fresh", checkedAt: stamp, availableCount: sharedRows.count, matchedCount: sharedRows.count, limited: false, error: nil)
        let hostedPage = DiscoveryPage(ok: true, version: 1, generatedAt: stamp, status: "complete", jobs: sharedRows,
            sources: [boardStatus], nextCursor: nil, totalMatches: sharedRows.count, limited: false, notice: "Fictional programs")
        let manualService = DiscoveryStub(hostedPage)
        let (manual, _) = store(manualService)
        manual.query.keywords = "Accountant"
        await manual.search()
        let sharedCV = CVJobSearch(profile: profile, service: manualService)
        await sharedCV.start()
        for (expectedJob, program) in shared {
            let manualJob = manual.jobs.first { $0.id == expectedJob.id }
            let cvJob = sharedCV.results.first { $0.job.id == expectedJob.id }
            try check(manualJob == expectedJob && cvJob?.job == expectedJob && cvJob?.program == program &&
                      manualJob.flatMap(CVJobSearch.trainingProgram(for:)) == program,
                      "Manual Search and CV results supply the same title program for \(expectedJob.id)")
        }
        try check(manual.jobs.contains(foreign) && CVJobSearch.trainingProgram(for: foreign) == nil &&
                  !sharedCV.results.contains(where: { $0.job.id == foreign.id }),
                  "A foreign co-op from manual Search has no Saudi-program disclosure")
        try check(DiscoveryPresentation.trainingGuidance(for: .tamheer)?.url.absoluteString ==
                    "https://www.hrdf.org.sa/products-and-services/programs/individuals/training/graduate-development/" &&
                  DiscoveryPresentation.trainingGuidance(for: .coOp)?.url.absoluteString ==
                    "https://www.hrdf.org.sa/products-and-services/programs/individuals/training/cooperative-training/" &&
                  DiscoveryPresentation.trainingGuidance(for: .graduate) == nil &&
                  DiscoveryPresentation.trainingGuidance(for: .internship) == nil,
                  "Only the relevant programs offer their fixed public HRDF guidance")

        for (target, expected) in [("Tamheer Accountant", tamheer), ("Accountant Co-op", coOp),
                                   ("Accountant Graduate Programme", graduate), ("Accountant Internship", internship)] {
            profile.targetRoles = target
            let program = CVJobSearch(profile: profile, service: service)
            await program.start()
            try check(program.results.filter { $0.job.provider == "headcount" }.map(\.job) == [expected] &&
                        program.matchingJobs.contains(expected), "An explicit program targets both its type and occupation: \(target)")
        }
        profile.targetRoles = String(repeating: "invalid ", count: 21) + ", Accountant, accountant, Data Analyst"
        let alternate = CVJobSearch(profile: profile, service: service)
        await alternate.start()
        try check(Array(service.latestLicensedTitles.prefix(2)) == ["Accountant", "Data Analyst"],
                  "An overlong or case-duplicate target does not consume the alternate role")

        let software = job("computer-science-software", "Software Engineer")
        let teacher = job("computer-science-teacher", "Computer Science Teacher")
        let unrelated = job("computer-science-accountant", "Accountant")
        service.licensedCVJobs = [software, teacher, unrelated]
        for field in ["Computer Science", "علوم الحاسب"] {
            profile.targetRoles = field
            let degreeOnly = CVJobSearch(profile: profile, service: service)
            await degreeOnly.start()
            try check(degreeOnly.matchingJobs.isEmpty && degreeOnly.otherJobs == [software],
                      "A \(field) education-only CV finds related software roles without direct or unrelated matches")
            try check(service.latestLicensedTitles.contains("backend engineer"),
                      "A \(field) education-only CV broadens the licensed search to software roles")
        }
        scenarios += 18
    }

    private func runHealthcareCVChecks() async throws {
        let service = DiscoveryStub(fixture)
        let stamp = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-3_600))
        func job(_ id: String, _ title: String, _ employer: String) -> DiscoveryJob {
            DiscoveryJob(id: id, sourceId: "headcount:sa", sourceName: "Headcount Labs",
                provider: "headcount", title: title, company: employer, url: "https://example.org/jobs/" + id,
                location: "Riyadh, Saudi Arabia", country: "SA", remote: nil, summary: "", publishedAt: stamp,
                updatedAt: nil, checkedAt: stamp, stale: false, autoApplySupported: false)
        }
        let hospital = "Example Hospital"
        let director = job("director", "Director of Hospital Operations", hospital)
        let arabic = job("arabic", "مدير العمليات الصحية", hospital)
        let procurement = job("procurement", "Procurement Manager", hospital)
        let trainee = job("trainee", "Medical Procurement Intern", hospital)
        let supplyTrainee = job("supply-trainee", "Supply Chain Trainee", "Example Logistics")
        let supplyChain = job("supply-chain", "Senior Supply Chain Analyst", "Example Logistics")
        let procurementDirector = job("procurement-director", "Procurement and Supply Chain Director", "Example Group")
        let salesLogistics = job("sales-logistics", "Sales and Logistics Manager", "Example Group")
        let coOp = job("co-op", "Healthcare Operations Co-op", hospital)
        let genericOperations = job("generic", "Operations Manager", hospital)
        let retail = job("retail", "Retail Logistics Manager", "Example Retail")
        let sales = job("sales", "Healthcare Sales Operations Manager", hospital)
        let loyalty = job("loyalty", "Loyalty Product Operations Senior Specialist", hospital)
        service.licensedCVJobs = [director, arabic, procurement, trainee, supplyTrainee, supplyChain,
                                 procurementDirector, salesLogistics, coOp, genericOperations, retail, sales, loyalty]

        var profile = PhoneApplicationProfile()
        profile.targetRoles = "Healthcare Operations"
        let operations = CVJobSearch(profile: profile, service: service)
        await operations.start()
        let direct = Set(operations.matchingJobs.map { $0.id })
        try check(direct == Set([director.id, arabic.id]) && operations.otherJobs == [genericOperations],
                  "Clinical role equivalents match in both languages, while generic hospital operations stays related")
        try check(operations.results.allSatisfy {
            $0.basis == ($0.job == genericOperations ? .relatedRole : .healthcareOperations)
        }, "Related openings and healthcare-equivalent matches keep distinct explanations")

        profile.targetRoles = "Healthcare Supply Operations"
        let supply = CVJobSearch(profile: profile, service: service)
        await supply.start()
        try check(supply.matchingJobs == [procurement] &&
                    Set(supply.otherJobs.map(\.id)) == Set([supplyChain.id, procurementDirector.id]),
                  "Healthcare procurement is direct and broader supply-chain roles stay related while unrelated roles and training are hidden (direct: \(supply.matchingJobs.map(\.id)), related: \(supply.otherJobs.map(\.id)))")
        try check(service.latestLicensedTitles.contains("supply chain")
                    && service.latestLicensedTitles.contains("hospital supply chain")
                    && !service.latestLicensedTitles.contains("logistics"),
                  "The licensed feed searches broad supply-chain titles and healthcare terms")

        profile.targetRoles = "Healthcare Operations Co-op"
        let training = CVJobSearch(profile: profile, service: service)
        await training.start()
        try check(training.matchingJobs == [coOp], "An explicit training search finds the co-op without promoting full-time roles")
        scenarios += 1
    }

    func runMatchExplanationChecks() async throws {
        let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("AhmadCareer")
        func copy(_ language: String) throws -> [String: String] {
            let data = try Data(contentsOf: resources.appendingPathComponent(language + ".lproj/Localizable.strings"))
            return try PropertyListSerialization.propertyList(from: data, format: nil) as! [String: String]
        }
        let english = try copy("en"), arabic = try copy("ar")
        let matching = "Jobs matching your CV", related = "Related jobs in Saudi Arabia", open = "Open jobs in Saudi Arabia"
        let cases: [(String, String, CVJobSearch.MatchBasis, String, String, String, String)] = [
            ("Software Engineer", "Software Engineer", .title("Software Engineer"), matching, "وظائف تناسب سيرتك الذاتية", "Match", "مطابقة"),
            ("مهندس برمجيات", "Software Engineer", .equivalentTitle("مهندس برمجيات"), matching, "وظائف تناسب سيرتك الذاتية", "Match", "مطابقة"),
            ("Software Engineer", "Backend Engineer", .relatedRole, related, "وظائف ذات صلة في السعودية", "Related", "ذات صلة"),
            ("Computer Science", "Software Engineer", .relatedRole, related, "وظائف ذات صلة في السعودية", "Related", "ذات صلة"),
            ("علوم الحاسب", "Software Engineer", .relatedRole, related, "وظائف ذات صلة في السعودية", "Related", "ذات صلة"),
            ("", "Payroll Analyst", .saudiOpening, open, "الوظائف المتاحة في السعودية", "Open role", "متاحة")
        ]
        let stamp = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-3_600))
        for (target, title, basis, key, arabicLabel, englishCaption, arabicCaption) in cases {
            let service = DiscoveryStub(fixture)
            let empty = page(jobs: [], status: "complete")
            service.handle = { _, _ in empty }
            let job = DiscoveryJob(id: "headcount:sa:explanation", sourceId: "headcount:sa", sourceName: "Headcount Labs",
                provider: "headcount", title: title, company: "Fictional Employer", url: "https://example.org/jobs/explanation",
                location: "Riyadh, Saudi Arabia", country: "SA", remote: nil,
                summary: "A doctoral degree and five years of experience are required.", publishedAt: stamp,
                updatedAt: nil, checkedAt: stamp, stale: false, autoApplySupported: false)
            service.licensedCVJobs = [job]
            var profile = PhoneApplicationProfile()
            profile.targetRoles = target
            let search = CVJobSearch(profile: profile, service: service)
            await search.start()
            try check(search.results.count == 1, "The fictional current Saudi posting is retained for \(target)")
            let result = search.results[0]
            try check(result.basis == basis && result.basis.direct == basis.direct,
                      "The role basis stays separate from unverified degree requirements for \(target)")
            let label = result.basis.labelKey
            print("MATCH_EXPLANATION target=\(target.isEmpty ? "<no role>" : target) direct=\(result.basis.direct) label=\(label) caption=\(english[result.basis.shortLabelKey, default: ""])/\(arabic[result.basis.shortLabelKey, default: ""])")
            try check(label == key && english[label] == key,
                      "The English row explains \(target.isEmpty ? "an opening with no CV role" : target) accurately")
            try check(arabic[label] == arabicLabel,
                      "The Arabic row explains \(target.isEmpty ? "an opening with no CV role" : target) accurately")
            try check(english[result.basis.shortLabelKey, default: ""] == englishCaption,
                      "The English visible badge agrees with its match explanation for \(target.isEmpty ? "an opening with no CV role" : target)")
            try check(arabic[result.basis.shortLabelKey, default: ""] == arabicCaption,
                      "The Arabic visible badge agrees with its match explanation for \(target.isEmpty ? "an opening with no CV role" : target)")
            scenarios += 1
        }
    }

    // Fictional rows have the same empty-summary shape as the direct SAP reader.
    // No URLSession, live provider, CV upload or application endpoint is used.
    func runSaudiPrivateWorkflowChecks() async throws {
        let now = Date()
        let formatter = ISO8601DateFormatter()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Riyadh")!
        let today = calendar.startOfDay(for: now)
        let cutoff = calendar.date(byAdding: .day, value: -29, to: today)!
        let recent = formatter.string(from: today)
        let origin = "https://www.afuturewithus.com"
        func row(_ id: Int, title: String = "Software Engineer", location: String = "Riyadh, Saudi Arabia",
                 country: String? = "SA", published: String?, stale: Bool = false,
                 source: String = "sap:al-futtaim", url: String? = nil) -> DiscoveryJob {
            DiscoveryJob(id: source + ":" + String(id), sourceId: source,
                sourceName: "Fictional private workflow employer", provider: source == "headcount:sa" ? "headcount" : "sap",
                title: title, company: "Fictional private workflow employer",
                url: url ?? origin + "/job/Fictional-Software-Engineer/\(id)/",
                location: location, country: country, remote: false, summary: "", publishedAt: published,
                updatedAt: nil, checkedAt: formatter.string(from: now), stale: stale)
        }
        let jobs = [
            row(1001, published: recent),
            row(1003, location: "Dubai, UAE", country: "AE", published: recent),
            row(1004, country: "AE", published: recent),
            row(1005, published: formatter.string(from: cutoff.addingTimeInterval(-1))),
            row(1006, published: nil),
            row(1007, published: formatter.string(from: calendar.date(byAdding: .day, value: 1, to: today)!)),
            row(1008, title: "Registered Nurse", published: recent),
            row(1009, location: "Remote", country: nil, published: recent),
            row(1010, published: recent, stale: true),
            row(1090, published: recent, source: "sap:sama",
                url: "https://careers.sama.gov.sa/job/Fictional-Software-Engineer/1090/"),
            row(1091, published: recent, source: "sap:synthetic-board",
                url: "https://careers.example.invalid/job/Fictional-Software-Engineer/1091/")
        ]
        let service = DiscoveryStub(fixture)
        service.licensedCVJobs = [
            row(1002, location: "Jeddah, Saudi Arabia", published: formatter.string(from: cutoff), source: "headcount:sa")
        ]
        let emptySources = fixture.sources.map { source in
            DiscoverySourceStatus(id: source.id, name: source.name, provider: source.provider, boardUrl: source.boardUrl,
                status: "fresh", checkedAt: formatter.string(from: now), availableCount: 0, matchedCount: 0,
                limited: false, error: nil)
        }
        service.handle = { query, _ in
            DiscoveryPage(ok: true, version: 1, generatedAt: formatter.string(from: now),
                status: "complete", jobs: [], sources: emptySources.filter { query.sources.contains($0.id) },
                nextCursor: nil, totalMatches: 0, limited: false, notice: "Fictional empty hosted boards")
        }
        var profile = PhoneApplicationProfile()
        profile.headline = "Software Engineer"; profile.city = "Riyadh"
        var directLoads = 0
        let search = CVJobSearch(profile: profile, service: service, includeSaudiBoards: true, directBoards: {
            directLoads += 1
            return SaudiCVEmployerBoards.Snapshot(jobs: jobs)
        })
        await search.start()
        let matched = search.matchingJobs.map(\.id).sorted()
        let privateMatches = search.results.filter { $0.employerType == .privateSector }.map(\.job.id).sorted()
        print("Saudi private workflow: matched=\(matched), private=\(privateMatches), incomplete=\(search.incomplete)")
        try check(matched == ["headcount:sa:1002", "sap:al-futtaim:1001", "sap:sama:1090", "sap:synthetic-board:1091"]
            && search.otherJobs.isEmpty,
            "Private workflow preserves Saudi location, the inclusive 30-day cutoff, known dates and CV relevance")
        try check(privateMatches == ["headcount:sa:1002", "sap:al-futtaim:1001"],
            "Verified Al-Futtaim CV matches remain available under the existing Private sector predicate")
        try check(search.results.first { $0.job.id == "sap:sama:1090" }?.employerType == .government
            && search.results.first { $0.job.id == "sap:synthetic-board:1091" }?.employerType == nil,
            "Government and unconfirmed employers do not become private employers")
        try check(search.results.first { $0.job.id == "sap:al-futtaim:1001" }?.inCVCity == true
            && search.results.first { $0.job.id == "headcount:sa:1002" }?.inCVCity == false,
            "Verified private status does not change the preferred-city evidence")
        try check(directLoads == 1 && !search.incomplete && search.coverageWarning == nil
            && !search.isLoading && !search.canLoadMore,
            "One fictional direct snapshot completes automatic discovery without another page")
        let rejected: [(source: String, url: String)] = [
            ("sap:other", origin + "/job/Fictional-Software-Engineer/1200/"),
            ("sap:al-futtaim", "https://www.afuturewithus.com.example.invalid/job/Fictional/1200/"),
            ("sap:al-futtaim", "http://www.afuturewithus.com/job/Fictional/1200/"),
            ("sap:al-futtaim", "https://user@www.afuturewithus.com/job/Fictional/1200/"),
            ("sap:al-futtaim", "https://www.afuturewithus.com:443/job/Fictional/1200/"),
            ("sap:al-futtaim", origin + "/search/?q=Fictional"),
            ("sap:al-futtaim", origin + "/job/Fictional/not-a-number/"),
            ("sap:al-futtaim", origin + "/job/Fictional%2Frole/1200/"),
            ("sap:al-futtaim", origin + "/job/%2E%2E/1200/"),
            ("headcount:sa", "https://careers.example.invalid/job/Fictional/1200/")
        ]
        for value in rejected {
            try check(DiscoveryPresentation.employerType(row(1200, published: recent,
                source: value.source, url: value.url)) == nil,
                "Unverified source or posting URL cannot assert Al-Futtaim private status: " + value.url)
        }
        scenarios += 1
    }

    func runSmartRecruitersCardTermsChecks() throws {
        let examples = [
            ("Full-time", "entry_level", "Full-time", "Entry level"),
            ("Contract", "mid_senior_level", "Contract", "Mid to senior"),
            ("Part-time", "associate", "Part-time", "Associate level"),
            ("Full-time", "director", "Full-time", "Director level"),
            ("Full-time", "executive", "Full-time", "Executive level")
        ]
        for (type, level, expectedType, expectedLevel) in examples {
            let row: [String: Any] = ["typeOfEmployment": ["label": type], "experienceLevel": ["id": level]]
            let terms = SaudiCVEmployerBoards.smartRecruitersCardTerms(row)
            try check(terms.employment == expectedType && terms.seniority == expectedLevel,
                      "SmartRecruiters published card terms retain their provider meaning")
        }
        let unknown = SaudiCVEmployerBoards.smartRecruitersCardTerms([
            "typeOfEmployment": ["label": "Unstated"], "experienceLevel": ["id": "not_applicable"]
        ])
        try check(unknown.employment == nil && unknown.seniority == nil,
                  "Missing or inapplicable employer metadata is not invented on a card")
        scenarios += 1
    }

    func runWorkableCardTermsChecks() throws {
        let examples = [
            ("Full-time", "Entry level", "Full-time", "Entry level"),
            ("Contract", "Mid-Senior level", "Contract", "Mid to senior"),
            ("Part-time", "Associate", "Part-time", "Associate level"),
            ("Full-time", "Director", "Full-time", "Director level"),
            ("Full-time", "Executive", "Full-time", "Executive level"),
            ("Internship", "Internship", "Internship", "Internship")
        ]
        for (type, level, expectedType, expectedLevel) in examples {
            let terms = SaudiCVEmployerBoards.workableCardTerms(["employment_type": type, "experience": level])
            try check(terms.employment == expectedType && terms.seniority == expectedLevel,
                      "Workable published card terms retain their provider meaning")
        }
        let unknown = SaudiCVEmployerBoards.workableCardTerms([
            "employment_type": "Unstated", "experience": "Not Applicable"
        ])
        try check(unknown.employment == nil && unknown.seniority == nil,
                  "Workable inapplicable metadata is not invented on a card")
        scenarios += 1
    }

    func runSmartRecruitersDescriptionChecks() async throws {
        let job = DiscoveryJob(id: "smartrecruiters:devoteam:123456", sourceId: "smartrecruiters:devoteam",
            sourceName: "Devoteam", provider: "smartrecruiters", title: "Software Engineer", company: "Devoteam",
            url: "https://jobs.smartrecruiters.com/Devoteam/123456", location: "Riyadh, Saudi Arabia",
            country: "SA", remote: nil, summary: "", publishedAt: nil, updatedAt: nil,
            checkedAt: "2026-12-06T00:00:00Z", stale: false)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PublicPostingDetailProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        PublicPostingDetailProtocol.expectedURL = "https://api.smartrecruiters.com/v1/companies/Devoteam/postings/123456"
        let body = #"{"id":"123456","company":{"identifier":"Devoteam"},"visibility":"PUBLIC","active":true,"location":{"country":"sa"},"jobAd":{"sections":{"jobDescription":{"text":"<p>Build&#xa0;software &#x202e;&amp; test it. &lt;5 years</p><script>hidden</script>"},"qualifications":{"text":"<ul><li>Swift</li><li>Arabic</li></ul>"}}}}"#
        PublicPostingDetailProtocol.body = Data(body.utf8)
        let description = await SaudiCVEmployerBoards.smartRecruitersDescription(for: job, session: session)
        try check(description?.contains("Build software & test it.") == true
                  && description?.contains("Swift") == true && description?.contains("Arabic") == true
                  && description?.contains("hidden") == false && description?.contains("<script>") == false
                  && description?.contains("<5 years") == true
                  && description?.contains("\u{202e}") == false,
                  "The public employer detail becomes bounded plain text without hidden HTML")
        PublicPostingDetailProtocol.body = Data(body.replacingOccurrences(of: "</script>", with: "").utf8)
        let malformedDescription = await SaudiCVEmployerBoards.smartRecruitersDescription(for: job, session: session)
        try check(malformedDescription?.contains("hidden") == false,
                  "An unclosed script does not become visible posting text")
        PublicPostingDetailProtocol.body = Data(body.replacingOccurrences(of: "\"PUBLIC\"", with: "\"PRIVATE\"").utf8)
        let privateDescription = await SaudiCVEmployerBoards.smartRecruitersDescription(for: job, session: session)
        try check(privateDescription == nil,
                  "A posting that is no longer public cannot supply app details")
        PublicPostingDetailProtocol.body = Data(body.replacingOccurrences(of: "\"active\":true", with: "\"active\":false").utf8)
        let inactiveDescription = await SaudiCVEmployerBoards.smartRecruitersDescription(for: job, session: session)
        try check(inactiveDescription == nil, "An inactive posting cannot supply app details")
        scenarios += 1
    }

    func runWorkableDescriptionChecks() async throws {
        let recent = ISO8601DateFormatter().string(from: Date())
        let job = DiscoveryJob(id: "workable:alborg-diagnostics:AB12C3", sourceId: "workable:alborg-diagnostics",
            sourceName: "AlBorg Diagnostics", provider: "workable", title: "Lab Specialist", company: "AlBorg Diagnostics",
            url: "https://apply.workable.com/alborg-diagnostics/j/AB12C3/", location: "Riyadh, Saudi Arabia",
            country: "SA", remote: nil, summary: "", publishedAt: recent, updatedAt: nil,
            checkedAt: recent, stale: false)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PublicPostingDetailProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        PublicPostingDetailProtocol.expectedURL = "https://apply.workable.com/api/v2/accounts/alborg-diagnostics/jobs/AB12C3"
        let body = #"{"shortcode":"AB12C3","state":"published","approvalStatus":"approved","isInternal":false,"published":"\#(recent)","location":{"countryCode":"SA"},"description":"<p>Support&#xa0;lab &amp; QA</p><script>hidden</script>","requirements":"<ul><li>Arabic reports</li></ul>","benefits":""}"#
        PublicPostingDetailProtocol.body = Data(body.utf8)
        let description = await SaudiCVEmployerBoards.workableDescription(for: job, session: session)
        try check(description?.contains("Support lab & QA") == true
                  && description?.contains("Arabic reports") == true
                  && description?.contains("hidden") == false,
                  "The public Workable detail supplies bounded, cleaned role and requirement text")
        for (changed, message) in [
            (body.replacingOccurrences(of: "\"state\":\"published\"", with: "\"state\":\"draft\""),
             "Closed Workable jobs cannot supply app details"),
            (body.replacingOccurrences(of: "\"isInternal\":false", with: "\"isInternal\":true"),
             "Internal Workable jobs cannot supply app details"),
            (body.replacingOccurrences(of: "\"countryCode\":\"SA\"", with: "\"countryCode\":\"AE\""),
             "Foreign Workable jobs cannot supply Saudi app details"),
            (body.replacingOccurrences(of: recent, with: "2025-01-01T00:00:00Z"),
             "Old Workable jobs cannot supply current app details")
        ] {
            PublicPostingDetailProtocol.body = Data(changed.utf8)
            let rejected = await SaudiCVEmployerBoards.workableDescription(for: job, session: session)
            try check(rejected == nil, message)
        }
        scenarios += 1
    }

    func run() async throws {
        try await runSaudiPrivateWorkflowChecks()
        try runSmartRecruitersCardTermsChecks()
        try runWorkableCardTermsChecks()
        try await runSmartRecruitersDescriptionChecks()
        try await runWorkableDescriptionChecks()
        try await runMatchExplanationChecks()
        try runSaudiWorksiteEvidenceChecks()
        try await runOracleDownloaderChecks()
        try runEmployerTypeChecks()
        try await runHealthcareCVChecks()
        try runSaudiPostingChecks()
        try await runLicensedRefreshCheck()
        try await runBilingualCVLocationRankingCheck()
        try await runBilingualCVOccupationsCheck()
        var profile = PhoneApplicationProfile()
        try check(DiscoveryQuery().fillingFromProfile(profile) == nil,
                  "A saved-profile search needs a role instead of silently searching every job")
        profile.headline = " Software Engineer | Quality Assurance "
        profile.city = " Riyadh "
        profile.email = "fictional@example.invalid"
        try check(DiscoveryQuery().fillingFromProfile(profile) == DiscoveryQuery(keywords: "Software Engineer", location: "Riyadh"),
                  "The editable search uses only the saved headline and city when no target role is set")
        profile.targetRoles = "مهندس برمجيات، اختبار البرمجيات"
        let requested = DiscoveryQuery(sources: ["lever:global:synthetic-history"], location: "جدة", remoteOnly: true)
        try check(requested.fillingFromProfile(profile) == DiscoveryQuery(sources: requested.sources, keywords: "مهندس برمجيات",
                                                                         location: "جدة", remoteOnly: true),
                  "An Arabic target role takes precedence while the requested city, boards and remote filter stay selected")
        scenarios += 1
        let sample = fixture.jobs[0]
        func dated(_ published: String?, _ updated: String?) -> DiscoveryJob {
            DiscoveryJob(id: sample.id, sourceId: sample.sourceId, sourceName: sample.sourceName,
                provider: sample.provider, title: sample.title, company: sample.company, url: sample.url,
                location: sample.location, country: sample.country, remote: sample.remote, summary: sample.summary,
                publishedAt: published, updatedAt: updated, checkedAt: sample.checkedAt, stale: sample.stale)
        }
        let now = CareerFeed.parsedDate(fixture.generatedAt)!
        let posted = "2026-11-14T12:00:00.000Z", updated = "2026-11-15T12:00:00.000Z"
        let both = DiscoveryPresentation.employerDate(dated(posted, updated), now: now)
        try check(both?.published == true && both?.date == CareerFeed.parsedDate(posted),
            "Employer publication wins over a later update; the update is never called a posting")
        let updateOnly = DiscoveryPresentation.employerDate(dated(nil, updated), now: now)
        try check(updateOnly?.published == false && updateOnly?.date == CareerFeed.parsedDate(updated),
            "A provider update has its own label when publication is unknown")
        try check(DiscoveryPresentation.employerDate(dated(nil, nil), now: now) == nil,
            "A source check time cannot stand in for an unknown employer date")
        try check(DiscoveryPresentation.employerDate(dated("2026-02-31T12:00:00.000Z", updated), now: now)?.published == false
            && DiscoveryPresentation.employerDate(dated("2026-02-31T12:00:00.000Z", "bad"), now: now) == nil
            && DiscoveryPresentation.employerDate(dated("2026-11-17T12:00:00.000Z", nil), now: now) == nil,
            "Invalid and future employer dates stay off the card, with a valid update used only as an update")
        scenarios += 1
        try await runRetainedRowFreshnessChecks()
        try await runRiyadhSuggestionChecks()
        try await runSaudiEmployerChoiceChecks()
        try await runSavedSaudiCityFirstSearchChecks()
        try await runCurrentSearchApplicationChecks()
        try await runHistoryChecks()
        try await runPagingFailureChecks()
        try await runSharedSearchCooldownCheck()
        do {
            let now = Date(timeIntervalSince1970: 1_795_262_400) // 21 Nov 2026, noon UTC
            for seconds in [0, 60, 3_601, 7_200, 86_400, 20_000_000_000] as [Int64] {
                try check(DiscoveryPolicy.retryAfterDeadline(String(seconds), now: now) == now.addingTimeInterval(Double(seconds)),
                          "A numeric Retry-After preserves its entire interval, including waits beyond an hour or one UInt64 nanosecond sleep")
            }
            let response = HTTPURLResponse(url: URL(string: "https://retry-fixture.example")!, statusCode: 429,
                                           httpVersion: "HTTP/1.1", headerFields: ["rEtRy-AfTeR": "\t7200 "])!
            try check(DiscoveryPolicy.retryAfterDeadline(response.value(forHTTPHeaderField: "Retry-After"), now: now) == now.addingTimeInterval(7_200),
                      "A response header uses the production parser and excludes HTTP field whitespace")
            let future = Date(timeIntervalSince1970: 1_795_356_000)
            for header in ["Sun, 22 Nov 2026 14:00:00 GMT", "Sunday, 22-Nov-26 14:00:00 GMT", "Sun Nov 22 14:00:00 2026"] {
                try check(DiscoveryPolicy.retryAfterDeadline(header, now: now) == future, "All three HTTP-date formats preserve the same future deadline")
            }
            try check(DiscoveryPolicy.retryAfterDeadline("Sun Nov  6 08:49:37 1994", now: now) == Date(timeIntervalSince1970: 784_111_777),
                      "An expired asctime date with a space-padded day remains expired")
            try check(DiscoveryPolicy.retryAfterDeadline("Thursday, 21-Nov-75 12:00:00 GMT", now: now) == Date(timeIntervalSince1970: 3_341_563_200),
                      "An RFC 850 year within fifty future years retains its future deadline")
            try check(DiscoveryPolicy.retryAfterDeadline("Monday, 21-Nov-77 12:00:00 GMT", now: now) == Date(timeIntervalSince1970: 248_961_600),
                      "An RFC 850 year more than fifty years ahead denotes the matching past year")
            try check(DiscoveryPolicy.retryAfterDeadline("Friday, 21-Nov-10 12:00:00 GMT", now: Date(timeIntervalSince1970: 3_814_948_800)) == Date(timeIntervalSince1970: 4_446_014_400),
                      "RFC 850's fifty-year interpretation also works across a century")
            let invalid: [String?] = [nil, "", " ", "-1", "+60", "1.5", "1e3", "NaN", "Infinity", "١٢", "60, 120",
                String(repeating: "x", count: 129), "Sat, 32 Nov 2026 12:00:00 GMT",
                "Sat, 21 Nov 2026 25:00:00 GMT", "Sat, 21 Nov 2026 12:00:00 GMT\n", "Sat, 21 Nov 2026 12:00:00 GMT trailing"]
            for header in invalid {
                try check(DiscoveryPolicy.retryAfterDeadline(header, now: now) == nil, "Missing or malformed Retry-After keeps the existing nil-deadline behavior")
            }
            try check(DiscoveryPolicy.retryAfterDeadline("60", now: Date(timeIntervalSince1970: .infinity)) == nil,
                      "A nonfinite reference clock cannot create an invalid deadline")
            let lastDate = Date(timeIntervalSince1970: 253_402_300_799)
            let lastSeconds = Int64(lastDate.timeIntervalSince(now))
            try check(DiscoveryPolicy.retryAfterDeadline(String(lastSeconds), now: now) == lastDate
                && DiscoveryPolicy.retryAfterDeadline(String(lastSeconds + 1), now: now) == lastDate,
                      "The supported date boundary is preserved; larger valid waits saturate instead of enabling an immediate retry")
            for header in [String(repeating: "9", count: 129), "18446744073709551616", "999999999999999999999999"] {
                let deadline = DiscoveryPolicy.retryAfterDeadline(header, now: now)
                try check(deadline == lastDate && deadline! > now,
                          "A valid integer beyond UInt64 or the header length guard retains the maximum supported hold, not the unrepresentable full remote wait")
            }
            try check(DiscoveryPolicy.retryAfterDeadline(String(repeating: "0", count: 200), now: now) == now
                && DiscoveryPolicy.retryAfterDeadline(String(repeating: "0", count: 200) + "7200", now: now) == now.addingTimeInterval(7_200),
                      "Long zero padding cannot turn zero into a future hold or a representable wait into overflow")
            scenarios += 1
        }
        for retryHeader in ["7200", String(repeating: "9", count: 129)] {
            let service = DiscoveryStub(fixture); let (model, _) = store(service)
            await model.search()
            let deadline = DiscoveryPolicy.retryAfterDeadline(retryHeader)!
            service.handle = { _, _ in throw DiscoveryFailure(message: "Synthetic long service wait", retryAfter: deadline) }
            await model.search()
            let count = service.calls.count, preservedJobs = model.jobs
            model.query.keywords = "Unsent newer search"
            await model.search(); await model.search(more: true); await model.retrySubmittedSearch()
            try check(service.calls.count == count && model.retryAfter == deadline && model.jobs == preservedJobs
                && model.query.keywords == "Unsent newer search" && !model.isSearching,
                      "A parsed long or saturated service deadline blocks every search path without dropping results or draft edits")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(fixture); let (model, file) = store(service)
            model.query.keywords = "Unsent role"; model.query.location = "Tokyo"; model.query.remoteOnly = true
            let reopened = CareerDiscoveryStore(file: file, service: service)
            try check(reopened.query == model.query && service.calls.isEmpty, "Unsent search fields persist on edit without making a request")
            await reopened.search()
            reopened.query.keywords = "Failed new query"
            service.handle = { _, _ in throw URLError(.notConnectedToInternet) }; await reopened.search()
            let failed = CareerDiscoveryStore(file: file, service: service)
            try check(failed.query.keywords == "Failed new query" && failed.jobs == fixture.jobs && failed.restoredResults,
                      "A failed search preserves both the newest fields and older attributed results across relaunch")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(fixture); let (model, file) = store(service)
            let a = PhoneRecordScope(origin: "https://first.example", workspaceID: "a")
            let b = PhoneRecordScope(origin: "https://second.example", workspaceID: "b")
            model.query.keywords = "Unpaired search"
            model.attach(to: a); model.query.keywords = "Private A"; await model.search()
            let gate = DiscoveryGate(); service.handle = { _, _ in try await gate.wait() }
            let pending = Task { await model.search() }; try await waitUntil { gate.started }
            model.attach(to: b)
            try check(model.query.keywords.isEmpty && model.jobs.isEmpty && !model.isSearching, "A new workspace cannot display A's search fields or results")
            gate.finish(fixture); await pending.value
            try check(model.jobs.isEmpty && model.query.keywords.isEmpty, "A delayed A result cannot populate workspace B")
            model.query.keywords = "Private B"; model.attach(to: a)
            try check(model.query.keywords == "Private A" && model.jobs == fixture.jobs && model.restoredResults,
                      "Returning to A restores its exact previous search without refetching")
            let reopened = CareerDiscoveryStore(file: file, service: service); reopened.attach(to: b)
            try check(reopened.query.keywords == "Private B" && reopened.jobs.isEmpty, "B's unfinished search persists independently across relaunch")
            reopened.attach(to: PhoneRecordScope())
            try check(reopened.query.keywords == "Unpaired search", "Legacy/unpaired search remains separately recoverable")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(fixture); let (model, _) = store(service)
            model.query.keywords = "Exported search"; await model.search(); let backup = try model.exportSnapshot()
            try model.clearCurrentScope()
            try check(model.query.keywords.isEmpty && model.jobs.isEmpty, "Explicit search clear removes fields and results for the active scope")
            try model.importSnapshot(backup)
            try check(model.query.keywords == "Exported search" && model.jobs == fixture.jobs && !model.canLoadMore,
                      "Search backup restores attributed results without reusable pagination authority")
            var future = try JSONSerialization.jsonObject(with: backup) as! [String: Any]; future["schemaVersion"] = 99
            var refused = false
            do { try model.importSnapshot(JSONSerialization.data(withJSONObject: future)) } catch { refused = true }
            try check(refused && model.jobs == fixture.jobs && model.query.keywords == "Exported search", "Unknown search backup versions preserve the current data")
            scenarios += 1
        }
        do {
            let query = DiscoveryQuery(sources: ["lever:eu:example-board", "https://job-boards.greenhouse.io/example-board"],
                keywords: "clinic operations", location: "London", remoteOnly: true)
            let request = try DiscoveryPolicy.request(route: "search", query: query, cursor: "opaque+/=")
            let components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
            try check(request.url!.absoluteString.hasPrefix(MobileApplicationPolicy.hostedServiceOrigin + "/api/discovery/search?"), "Discovery uses only the fixed public service")
            try check(request.httpMethod == "GET" && request.httpBody == nil && !request.httpShouldHandleCookies, "Public search is a body-free GET with cookie handling disabled")
            try check(request.value(forHTTPHeaderField: "Authorization") == nil && request.value(forHTTPHeaderField: "Cookie") == nil, "No account token or cookie enters the request")
            try check(Set(components.queryItems!.map(\.name)) == Set(["source", "q", "location", "remote", "cursor"]), "Request has only the explicit discovery parameters")
            try check(components.queryItems!.filter { $0.name == "source" }.count == 2 && components.queryItems!.last?.value == "opaque+/=", "Repeated sources and opaque cursor survive URL encoding")
            try check(DiscoveryQuery(location: String(repeating: "x", count: 101)).validationError != nil, "Provider location bound is enforced before a request")
            try check(DiscoveryPolicy.supportedBoardURL("https://jobs.eu.lever.co/example-board/123") != nil
                && DiscoveryPolicy.supportedBoardURL("https://jobs.lever.co.evil.example/board") == nil
                && DiscoveryPolicy.supportedBoardURL("https://user:password@jobs.lever.co/board") == nil, "Board input accepts exact supported HTTPS hosts and rejects impersonation/credentials")
            scenarios += 1
        }
        do {
            try DiscoveryPolicy.validate(fixture)
            try check(fixture.jobs[0].country == nil && fixture.jobs[0].remote == nil, "Unknown country and work arrangement stay unknown")
            try check(fixture.jobs[1].country == "GB" && fixture.jobs[1].remote == true && fixture.jobs[1].stale, "Provider geography and stale evidence remain explicit")
            let service = DiscoveryStub(fixture), (model, _) = store(DiscoveryStub(fixture))
            try DiscoveryPolicy.validate(service.directory)
            try check(model.jobs.isEmpty && model.query.sources.isEmpty && !model.isSearching, "Fresh discovery has no assumed personal criteria or seeded jobs")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(fixture), (model, file) = store(DiscoveryStub(fixture))
            let actual = CareerDiscoveryStore(file: file, service: service)
            actual.query.sources = ["lever:eu:example-board"]
            await actual.loadCatalog()
            try check(service.catalogCalls == 1 && service.calls.isEmpty, "Directory loading does not start a job search")
            try check(actual.query.sources == ["lever:eu:example-board"], "Directory response cannot overwrite explicit board choices")
            await actual.search()
            try check(actual.jobs.count == 2 && actual.page?.status == "partial", "Public fixture becomes attributed results including partial coverage")
            let restored = CareerDiscoveryStore(file: file, service: service)
            try check(restored.jobs == actual.jobs && restored.restoredResults && !restored.canLoadMore, "Cached results survive relaunch and require a fresh search before pagination")
            try check(service.calls.count == 1 && model.jobs.isEmpty, "Restoration makes no automatic search or cross-workspace mutation")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(fixture); let (model, _) = store(service)
            await model.search(); let gate = DiscoveryGate(); service.handle = { _, _ in try await gate.wait() }
            let request = Task { await model.search() }; try await waitUntil { gate.started }
            model.query.location = "Toronto"; gate.finish(page(jobs: [])); await request.value
            try check(model.jobs == fixture.jobs && model.lastQuery?.location == "", "Delayed result cannot replace rows after search inputs change")
            try check(!model.isSearching && model.criteriaChanged && model.error != nil, "Stale criteria require visible explicit search")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(fixture); let (model, _) = store(service); let gate = DiscoveryGate()
            service.handle = { _, _ in try await gate.wait() }
            let old = Task { await model.search() }; try await waitUntil { gate.started }; model.cancelSearch()
            service.handle = { _, _ in self.fixture }; await model.search()
            gate.finish(page(jobs: [])); await old.value
            try check(model.jobs == fixture.jobs && !model.isSearching, "Cancelled noncooperative response cannot replace a newer successful search")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(fixture)
            let (model, file) = store(service)
            await model.search()
            let savedResults = try Data(contentsOf: file)
            let gate = DiscoveryGate()
            var transportCancelled = false
            service.handle = { _, _ in
                let response = try await gate.wait()
                transportCancelled = Task.isCancelled
                return response
            }
            let request = Task { await model.search() }
            try await waitUntil { gate.started }
            request.cancel()
            gate.finish(page(jobs: []))
            await request.value
            let persistedResults = try Data(contentsOf: file)
            try check(transportCancelled, "Cancelling the caller signals its employer-board transport")
            try check(model.jobs == fixture.jobs && persistedResults == savedResults,
                      "A late response to a cancelled caller cannot replace visible or stored jobs")
            try check(!model.isSearching && model.error == "Search stopped. Previous results are kept.",
                      "Caller cancellation clears the busy state for a manual retry")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(fixture); let (model, _) = store(service)
            service.handle = { _, cursor in cursor == nil ? self.page(jobs: [self.fixture.jobs[0]], cursor: "page-two") : self.page() }
            await model.search(); try check(model.canLoadMore, "Cursor enables explicit next page")
            await model.search(more: true)
            try check(model.jobs.count == 2 && Set(model.jobs.map(\.id)).count == 2, "Pagination deduplicates stable posting IDs")
            try check(service.calls[1].1 == "page-two" && service.calls[1].0 == service.calls[0].0, "Paging preserves the exact search and opaque cursor")
            service.handle = { _, _ in self.page(cursor: "old-cursor") }; await model.search()
            service.handle = { _, _ in throw DiscoveryFailure(message: "Changed", statusCode: 409) }
            await model.search(more: true); let count = service.calls.count; await model.search(more: true)
            try check(model.jobs == fixture.jobs && model.needsNewSearch && !model.canLoadMore && service.calls.count == count, "Changed cursor retains results and blocks repeated paging until explicit new search")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(fixture); let (model, _) = store(service); await model.search()
            service.handle = { _, _ in self.page(jobs: [self.fixture.jobs[0], self.fixture.jobs[0]]) }; await model.search()
            try check(model.jobs == fixture.jobs && model.error != nil, "Malformed duplicate-ID response preserves previous results")
            service.handle = { _, _ in self.page(jobs: [], status: "unavailable") }; await model.search()
            try check(model.jobs == fixture.jobs && model.restoredResults && model.needsNewSearch, "All-provider unavailability retains prior evidence and is never treated as zero jobs")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(fixture); let (model, _) = store(service); await model.search()
            service.handle = { _, _ in throw DiscoveryFailure(message: "Wait", retryAfter: Date().addingTimeInterval(60)) }
            await model.search(); let count = service.calls.count; await model.search()
            try check(model.jobs == fixture.jobs && service.calls.count == count && model.retryAfter != nil, "Rate-limit retry time prevents an early repeat request without dropping results")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(fixture); let (model, _) = store(service)
            for board in ["one", "two", "three", "four"] { try check(model.addBoard("https://jobs.lever.co/" + board), "A supported custom board is saved") }
            try check(!model.addBoard("https://jobs.lever.co/five") && model.query.sources.count == 4, "Fifth board is refused without replacing selected boards")
            model.useDefaultSources(); try check(model.query.sources.isEmpty, "Explicit reset restores suggested-source behavior")
            try check(!model.addBoard("https://127.0.0.1/private") && model.query.sources.isEmpty, "Unsupported private URL never becomes a board")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(fixture); let (_, file) = store(service)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            let original = Data("unrecognized prior discovery data".utf8); try original.write(to: file)
            let model = CareerDiscoveryStore(file: file, service: service); await model.search()
            let preserved = try Data(contentsOf: file)
            try check(preserved == original && model.jobs.count == 2, "Unreadable storage is preserved while new results remain usable in memory")
            model.retrySavedSearch()
            let retried = try Data(contentsOf: file)
            try check(retried == original && model.savedSearchRestoreBlocked && model.storageNotice != nil,
                      "Retry leaves an unreadable search file untouched")
            scenarios += 1
        }
        for hasPreviousResults in [false, true] {
            for cooldownPending in [false, true] {
                let service = DiscoveryStub(fixture); let (_, file) = store(service)
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                let original = Data("unrecognized prior discovery data".utf8); try original.write(to: file)
                let model = CareerDiscoveryStore(file: file, service: service)
                if hasPreviousResults {
                    model.query = DiscoveryQuery(sources: ["greenhouse:earlier-board"], keywords: "Earlier complete results")
                    service.handle = { _, _ in self.page(status: "complete") }; await model.search()
                }
                let submitted = DiscoveryQuery(sources: ["lever:eu:submitted-board"], keywords: "Failed query A", location: "Riyadh", remoteOnly: true)
                model.query = submitted
                let deadline = Date().addingTimeInterval(cooldownPending ? 300 : -1)
                let originalError = "Synthetic failed search A; previous results are kept."
                service.handle = { _, _ in throw DiscoveryFailure(message: originalError, statusCode: 409, retryAfter: deadline) }
                await model.search()
                let newerDraft = DiscoveryQuery(sources: ["greenhouse:draft-board"], keywords: "Unsubmitted query B", location: "Tokyo")
                model.query = newerDraft
                let retainedJobs = model.jobs, retainedQuery = model.lastQuery
                let retainedRestored = model.restoredResults, retainedNeedsSearch = model.needsNewSearch
                let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
                let retainedPage = try model.page.map { try encoder.encode($0) }
                let callsBeforeRecovery = service.calls.count
                for _ in 0..<2 {
                    model.retrySavedSearch()
                    try check(model.canRetrySubmittedSearch,
                              "Repeated failed saved-search reads preserve the failed query A retry, with or without earlier complete results")
                    try check(model.recoveryBoardFallbacks.map(\.id) == (hasPreviousResults ? [] : ["lever:eu:submitted-board"]),
                              "A failed saved-search read retains A's safe employer-board fallback instead of newer draft B")
                    let currentPage = try model.page.map { try encoder.encode($0) }
                    try check(model.query == newerDraft && model.jobs == retainedJobs && model.lastQuery == retainedQuery
                        && currentPage == retainedPage && model.restoredResults == retainedRestored && model.needsNewSearch == retainedNeedsSearch,
                              "Failed recovery keeps the editable draft and all attributed live result metadata")
                    try check(model.error == originalError && model.retryAfter == deadline && !model.isSearching
                        && service.calls.count == callsBeforeRecovery && model.savedSearchRestoreBlocked && model.storageNotice != nil,
                              "Failed recovery preserves the original service error and retry deadline without starting a request")
                    let preserved = try Data(contentsOf: file)
                    try check(preserved == original, "Repeated failed recovery never overwrites the unreadable saved file")
                }
                service.handle = { _, _ in self.page(status: "complete") }
                await model.retrySubmittedSearch()
                if cooldownPending {
                    try check(service.calls.count == callsBeforeRecovery && model.error == originalError && model.retryAfter == deadline
                        && model.canRetrySubmittedSearch && model.query == newerDraft,
                              "An active Retry-After still blocks A's retry after failed file recovery without losing draft B")
                } else {
                    try check(service.calls.count == callsBeforeRecovery + 1 && service.calls.last?.0 == submitted && service.calls.last?.1 == nil,
                              "After failed file recovery the explicit retry sends A, not earlier results or newer draft B")
                    try check(model.query == newerDraft && model.lastQuery == submitted && model.jobs == fixture.jobs
                        && model.error == nil && model.retryAfter == nil && !model.canRetrySubmittedSearch,
                              "A successful recovered retry updates its own attribution while keeping the unsubmitted B draft")
                }
                let preserved = try Data(contentsOf: file)
                try check(preserved == original && model.savedSearchRestoreBlocked,
                          "Submitted retry does not grant permission to replace an unreadable saved file")
                scenarios += 1
            }
        }
        for hasPreviousResults in [false, true] {
            let service = DiscoveryStub(fixture); let (_, file) = store(service)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("unrecognized prior discovery data".utf8).write(to: file)
            let model = CareerDiscoveryStore(file: file, service: service)
            if hasPreviousResults {
                model.query.keywords = "Earlier complete results"
                service.handle = { _, _ in self.page(status: "complete") }; await model.search()
            }
            let submitted = DiscoveryQuery(sources: ["lever:eu:submitted-board"], keywords: "Failed query A")
            model.query = submitted
            let deadline = Date().addingTimeInterval(-1), originalError = "Synthetic failed query A"
            service.handle = { _, _ in throw DiscoveryFailure(message: originalError, retryAfter: deadline) }; await model.search()
            let newerDraft = DiscoveryQuery(sources: ["greenhouse:draft-board"], keywords: "Unsubmitted query B")
            model.query = newerDraft
            let retainedJobs = model.jobs, retainedQuery = model.lastQuery, callsBeforeRecovery = service.calls.count
            try FileManager.default.removeItem(at: file)
            model.retrySavedSearch(); model.retrySavedSearch()
            try check(model.canRetrySubmittedSearch && model.query == newerDraft && model.jobs == retainedJobs && model.lastQuery == retainedQuery
                && model.error == originalError && model.retryAfter == deadline && service.calls.count == callsBeforeRecovery,
                      "A missing same-scope recovery file preserves failed A and newer B while retrying the save")
            try check(model.recoveryBoardFallbacks.map(\.id) == (hasPreviousResults ? [] : ["lever:eu:submitted-board"])
                && !model.savedSearchRestoreBlocked && model.storageNotice == nil,
                      "Missing-file recovery retains A's fallback and resumes saving the current memory state")
            let saved = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
            try check((saved["query"] as? [String: Any])?["keywords"] as? String == "Unsubmitted query B",
                      "Recovery after file removal saves the existing B draft instead of a reset default")
            service.handle = { _, _ in self.page(status: "complete") }; await model.retrySubmittedSearch()
            try check(service.calls.count == callsBeforeRecovery + 1 && service.calls.last?.0 == submitted
                && model.query == newerDraft && model.lastQuery == submitted,
                      "Missing-file recovery keeps the exact A retry target until its explicit successful retry")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(fixture); let (healthy, file) = store(service)
            healthy.query.keywords = "Nurse"
            let recovered = try Data(contentsOf: file)
            try Data("unrecognized prior discovery data".utf8).write(to: file)
            let blocked = CareerDiscoveryStore(file: file, service: service)
            try check(blocked.savedSearchRestoreBlocked && blocked.query.keywords.isEmpty, "A damaged search file is not adopted")
            try recovered.write(to: file)
            blocked.retrySavedSearch()
            try check(!blocked.savedSearchRestoreBlocked && blocked.storageNotice == nil && blocked.query.keywords == "Nurse",
                      "Retry reads a repaired search file without starting a request")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(fixture); let (model, file) = store(service)
            model.query.keywords = "Nurse"
            let preserved = try Data(contentsOf: file)
            model.query.keywords = String(repeating: "ن", count: 121)
            try check(model.storageNotice == "These search fields exceed the supported limits. Earlier saved search data is kept."
                      && !model.savedSearchRestoreBlocked, "Oversized search fields explain why saving stopped")
            model.retrySavedSearch()
            let afterRetry = try Data(contentsOf: file)
            try check(afterRetry == preserved, "Retry does not replace the earlier saved search while fields are too long")
            model.query.keywords = "Nurse"
            try check(model.storageNotice == nil, "A corrected search is saved again")
            let reopened = CareerDiscoveryStore(file: file, service: service)
            try check(reopened.query.keywords == "Nurse" && reopened.storageNotice == nil, "The corrected search is still there after relaunch")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(fixture); let (model, file) = store(service)
            model.query.keywords = "Nurse"
            let parent = file.deletingLastPathComponent()
            try FileManager.default.removeItem(at: parent)
            try Data("not a directory".utf8).write(to: parent)
            model.query.keywords = "Pharmacist"
            try check(model.storageNotice == "These search results are available now, but could not be saved on this phone."
                      && !model.savedSearchRestoreBlocked, "A failed save stays on screen without hiding the search")
            model.retrySavedSearch()
            try check(model.storageNotice != nil, "Retry reports the save is still unavailable")
            try FileManager.default.removeItem(at: parent)
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            model.retrySavedSearch()
            try check(model.storageNotice == nil, "Retry saves the search when storage is available again")
            let reopened = CareerDiscoveryStore(file: file, service: service)
            try check(reopened.query.keywords == "Pharmacist", "The retried save survives relaunch")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(fixture); let (model, _) = store(service)
            model.query.keywords = "Nurse"
            service.handle = { _, _ in throw URLError(.cannotConnectToHost) }
            await model.search()
            let searchError = model.error
            service.catalogFailure = true
            await model.loadCatalog()
            try check(model.catalog == nil && model.catalogError == "Employer boards could not be loaded. You can retry or search the recommended boards."
                      && model.error == searchError && service.calls.count == 1,
                      "A failed employer directory stays separate from the job-search error")
            service.catalogFailure = false
            await model.loadCatalog()
            try check(model.catalog != nil && model.catalogError == nil && model.error == searchError && service.catalogCalls == 2 && service.calls.count == 1,
                      "Retry loads the employer directory without repeating the job search or clearing its error")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(fixture); let (model, file) = store(service)
            model.query.keywords = "Saved search beyond the byte limit"; await model.search()
            var oversized = try model.exportSnapshot()
            oversized.append(Data(repeating: 0x20, count: 12 * 1_024 * 1_024 + 1 - oversized.count))
            try oversized.write(to: file)
            let callsBeforeRestore = service.calls.count
            let restored = CareerDiscoveryStore(file: file, service: service)
            try check(restored.query == DiscoveryQuery() && restored.lastQuery == nil && restored.page == nil
                && restored.jobs.isEmpty && !restored.restoredResults && service.calls.count == callsBeforeRestore,
                "An oversized saved search is refused before restoring records or making a request")
            let afterRestore = try Data(contentsOf: file)
            try check(restored.storageNotice != nil && afterRestore == oversized,
                "Oversized saved search bytes are preserved with an unreadable-storage notice")
            var exportRefused = false
            do { _ = try restored.exportSnapshot() } catch { exportRefused = true }
            try check(exportRefused, "An oversized unreadable saved search cannot be replaced by an empty exported backup")
            restored.query.keywords = "New in-memory search"; await restored.search()
            let afterSearch = try Data(contentsOf: file)
            try check(afterSearch == oversized && restored.jobs == fixture.jobs && restored.query.keywords == "New in-memory search",
                "New search results stay usable in memory without overwriting the oversized saved file")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(fixture); let (model, file) = store(service)
            service.handle = { _, _ in self.page(jobs: [], status: "complete") }
            await model.search()
            let restored = CareerDiscoveryStore(file: file, service: service)
            try check(restored.jobs.isEmpty && restored.restoredResults && restored.page?.status == "complete", "A saved empty search is historical after relaunch")
            service.handle = { _, _ in throw URLError(.notConnectedToInternet) }
            await restored.search()
            try check(restored.restoredResults && restored.jobs.isEmpty && restored.error != nil, "A failed refresh keeps an empty saved search historical")
            service.handle = { _, _ in self.fixture }
            await restored.search()
            try check(!restored.restoredResults && restored.jobs == self.fixture.jobs, "A successful new search replaces the historical empty page")
            for status in ["fresh", "cached", "stale", "unavailable"] {
                for historical in [false, true] {
                    try check(DiscoveryPresentation.sourceAvailabilityKey(status: status, restored: historical) != "Checked now", "Freshness copy never says the check just happened")
                }
            }
            try check(DiscoveryPresentation.sourceAvailabilityKey(status: "fresh", restored: true) == "Saved result from an earlier check"
                && DiscoveryPresentation.sourceAvailabilityKey(status: "fresh", restored: false) == "Fetched for this search", "A restored fresh source stays marked as an earlier check")
            try check(DiscoveryPresentation.sourceAvailabilityKey(status: "cached", restored: true) == "Saved result from an earlier check"
                && DiscoveryPresentation.sourceAvailabilityKey(status: "cached", restored: false) == "Recent cached result",
                "A restored cached source is an earlier check, not a recent cache")
            try check(DiscoveryPresentation.detailFreshnessKey(stale: false, restored: true) == "Previous result · check employer"
                && DiscoveryPresentation.detailFreshnessKey(stale: true, restored: true) == "Earlier result · confirm the posting is still open"
                && DiscoveryPresentation.detailFreshnessKey(stale: true, restored: false) == "Earlier result · confirm the posting is still open"
                && DiscoveryPresentation.detailFreshnessKey(stale: false, restored: false) == nil,
                "A restored posting warns on its detail, and a stale posting keeps the stronger confirmation wording")
            var supported = fixture.jobs[0]
            supported.autoApplySupported = true
            var stale = fixture.jobs[0]
            stale.stale = true
            try check(DiscoveryPresentation.detailExternalLinkKey(job: fixture.jobs[0], restored: false) == "Apply on the employer’s website"
                && DiscoveryPresentation.detailExternalLinkKey(job: stale, restored: false) == "Open employer posting"
                && DiscoveryPresentation.detailExternalLinkKey(job: fixture.jobs[0], restored: true) == "Open employer posting"
                && DiscoveryPresentation.detailExternalLinkKey(job: supported, restored: false) == "Open employer posting",
                "Only a fresh current manual-only result invites the employer website application route")
            try check(DiscoveryPresentation.emptyTitle(searching: false, pageStatus: "complete") == "No matching jobs in these boards."
                && DiscoveryPresentation.emptyTitle(searching: false, pageStatus: "partial") == "No matches in the results we could check."
                && DiscoveryPresentation.emptyTitle(searching: false, pageStatus: "unavailable") == "Current openings could not be checked.", "Empty outcomes stay distinct")
            try check(DiscoveryPresentation.offersSubmittedRetry(status: "partial") && DiscoveryPresentation.offersSubmittedRetry(status: "unavailable")
                && !DiscoveryPresentation.offersSubmittedRetry(status: "complete"), "Only an incomplete search offers the submitted retry")
            scenarios += 1
        }
        do {
            let same = DiscoveryPolicy.canonicalBoard("greenhouse:canonical")
            let legacy = DiscoveryPolicy.canonicalBoard("https://boards.greenhouse.io/canonical")
            let current = DiscoveryPolicy.canonicalBoard("https://job-boards.greenhouse.io/Canonical/")
            let posting = DiscoveryPolicy.canonicalBoard("https://job-boards.greenhouse.io/canonical/jobs/123?utm_source=mail&gh_jid=9")
            let embed = DiscoveryPolicy.canonicalBoard("https://boards.greenhouse.io/embed/job_board?for=Canonical")
            try check(same?.id == "greenhouse:canonical" && legacy?.id == same?.id && current?.id == same?.id && posting?.id == same?.id && embed?.id == same?.id, "Greenhouse spellings share one board id")
            try check(same?.boardUrl == "https://job-boards.greenhouse.io/canonical", "Stored board links use the public Greenhouse host")
            let euPosting = "https://job-boards.eu.greenhouse.io/tamara/jobs/4997585101"
            try check(DiscoveryPolicy.canonicalBoard(euPosting)?.id == "greenhouse:tamara"
                && DiscoveryPolicy.supportedBoardURL(euPosting) != nil, "An employer's European Greenhouse posting selects its existing board")
            try check(DiscoveryPolicy.canonicalBoard("https://jobs.lever.co/spotify")?.id == "lever:global:spotify"
                && DiscoveryPolicy.canonicalBoard("https://jobs.eu.lever.co/spotify/")?.id == "lever:eu:spotify"
                && DiscoveryPolicy.canonicalBoard("https://jobs.lever.co/spotify/00000000-0000-4000-8000-000000000001/apply")?.id == "lever:global:spotify", "Lever regions stay distinct and a posting keeps its board")
            try check(DiscoveryPolicy.canonicalBoard("https://jobs.eu.lever.co/example-board/123") == nil
                && DiscoveryPolicy.supportedBoardURL("https://jobs.eu.lever.co/example-board/123") != nil, "A loose board-host check is not treated as a canonical board")
            let rejected = ["https://jobs.lever.co.evil.example/board", "https://user:password@jobs.lever.co/board", "https://jobs.lever.co:443/board", "http://jobs.lever.co/board",
                            "https://jobs.lever.co/board%2Fhidden", "https://job-boards.greenhouse.io/canonical/../other", "https://job-boards.greenhouse.io/canonical?extra=1",
                            "https://boards.greenhouse.io/embed/job_board?for=one&for=two", "lever:GLOBAL:board", "https://job-boards.greenhouse.io/canonical#section"]
            try check(rejected.allSatisfy { DiscoveryPolicy.canonicalBoard($0) == nil }, "Unsafe board URLs and region spellings are refused")
            try check(DiscoveryPolicy.canonicalBoard("greenhouse:Canonical")?.id == "greenhouse:canonical", "A short board id folds only the board token")
            let service = DiscoveryStub(fixture); let (model, _) = store(service)
            try check(model.addBoard("https://boards.greenhouse.io/canonical") && model.addBoard("greenhouse:canonical") && model.addBoard("https://job-boards.greenhouse.io/canonical/"), "Equivalent board URLs are the same selection")
            try check(model.query.sources == ["greenhouse:canonical"], "Equivalent boards are stored once as the canonical id")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(fixture); let (model, _) = store(service)
            service.handle = { _, _ in self.page(status: "complete") }
            model.query.keywords = "earlier complete"; await model.search()
            let earlierQuery = model.query, earlierJobs = model.jobs
            model.query.keywords = "failed submitted"
            let failedQuery = model.query
            service.handle = { _, _ in throw URLError(.notConnectedToInternet) }; await model.search()
            try check(model.canRetrySubmittedSearch && model.error != nil && model.page?.status == "complete"
                && model.lastQuery == earlierQuery && model.jobs == earlierJobs,
                "A failed submitted search remains retryable while earlier complete results are preserved")
            model.query.keywords = "newer unsent draft"; let newerDraft = model.query
            try check(model.canRetrySubmittedSearch && model.jobs == earlierJobs && model.lastQuery == earlierQuery,
                "Editing a newer draft does not hide the failed submitted search or change earlier results")
            let gate = DiscoveryGate(); service.handle = { _, _ in try await gate.wait() }
            let retry = Task { await model.retrySubmittedSearch() }; try await waitUntil { gate.started }
            try check(service.calls.last?.0 == failedQuery && service.calls.last?.1 == nil && model.query == newerDraft,
                "Explicit retry sends the failed submitted query from its first page without replacing the draft")
            try check(model.jobs == earlierJobs && model.lastQuery == earlierQuery && !model.canRetrySubmittedSearch,
                "Earlier results stay visible and a duplicate retry is unavailable while the request is running")
            gate.finish(page(jobs: [fixture.jobs[0]], status: "complete")); await retry.value
            try check(model.query == newerDraft && model.lastQuery == failedQuery && model.jobs == [fixture.jobs[0]]
                && !model.canRetrySubmittedSearch, "Successful retry updates the result query and clears failed-attempt state while keeping the newer draft")
            model.query.keywords = "failed before scope change"
            service.handle = { _, _ in throw URLError(.notConnectedToInternet) }; await model.search()
            try check(model.canRetrySubmittedSearch, "A later real search failure owns its own retry state")
            model.attach(to: PhoneRecordScope(origin: "https://scope-reset.example", workspaceID: "other"))
            try check(!model.canRetrySubmittedSearch && model.jobs.isEmpty && model.lastQuery == nil,
                "Changing workspace clears the earlier workspace's failed-attempt retry state")
            model.attach(to: PhoneRecordScope())
            try check(!model.canRetrySubmittedSearch && model.jobs == [fixture.jobs[0]],
                "Restoring the prior complete snapshot does not restore transient failed-attempt authority")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(fixture); let (model, _) = store(service)
            service.handle = { _, _ in self.page(status: "partial") }
            model.query.keywords = "submitted before wait"; await model.search()
            let submitted = model.query, preservedJobs = model.jobs
            let retryDeadline = Date().addingTimeInterval(300)
            service.handle = { _, _ in throw DiscoveryFailure(message: "Synthetic service wait", statusCode: 429, retryAfter: retryDeadline) }
            await model.retrySubmittedSearch()
            try check(service.calls.count == 2 && model.retryAfter == retryDeadline, "A submitted retry records the service-requested wait")
            model.query.keywords = "newer draft while waiting"
            let newerDraft = model.query, callsBeforeWait = service.calls.count
            await model.retrySubmittedSearch()
            try check(service.calls.count == callsBeforeWait, "Retry during the service wait makes no new request")
            try check(model.retryAfter == retryDeadline && !model.isSearching, "A blocked retry preserves the original wait deadline")
            try check(model.query == newerDraft && model.lastQuery == submitted && model.jobs == preservedJobs, "Waiting preserves the newer draft, submitted search and earlier results")
            try check(model.error == "Synthetic service wait", "A blocked retry preserves the service error; the existing retry deadline supplies the localized wait hint")
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(fixture); let (model, _) = store(service)
            model.query.keywords = "old"; await model.search()
            model.query.keywords = "newer draft"; await model.retrySubmittedSearch()
            try check(model.query.keywords == "newer draft" && service.calls.last?.0.keywords == "old", "Retry repeats the submitted search and leaves the newer draft")
            let gate = DiscoveryGate(); service.handle = { _, _ in try await gate.wait() }
            let retry = Task { await model.retrySubmittedSearch() }; try await waitUntil { gate.started }
            service.handle = { _, _ in self.page(status: "complete") }
            model.query.keywords = "explicit"; await model.search()
            gate.finish(self.page(jobs: [], status: "partial")); await retry.value
            try check(model.query.keywords == "explicit" && model.jobs == self.fixture.jobs && service.calls.last?.0.keywords == "explicit", "A newer explicit search wins over a late submitted retry")
            scenarios += 1
        }
        for hasPreviousResults in [false, true] {
            let service = DiscoveryStub(fixture); let (model, file) = store(service)
            let submitted = DiscoveryQuery(sources: ["lever:eu:example-board"], keywords: "submitted role", location: "Riyadh", remoteOnly: true)
            model.query = submitted
            if hasPreviousResults { await model.search() }
            let retryTime = Date().addingTimeInterval(60)
            let originalError = "Search is temporarily busy. Wait before trying again."
            service.handle = { _, _ in throw DiscoveryFailure(message: originalError, retryAfter: retryTime) }
            await model.search()
            let retainedJobs = model.jobs, retainedQuery = model.lastQuery, retainedStatus = model.page?.status
            let callCount = service.calls.count
            let newerDraft = DiscoveryQuery(sources: ["greenhouse:draft-board"], keywords: "newer draft", location: "Tokyo", remoteOnly: false)
            model.query = newerDraft
            let savedBeforeRetry = try Data(contentsOf: file)
            try check(model.canRetrySubmittedSearch, "A failed or partial submitted search has an explicit retry action")
            service.handle = { _, _ in self.page(status: "complete") }
            await model.retrySubmittedSearch()
            try check(service.calls.count == callCount, "Submitted retry must not contact the service before Retry-After, including a failed first search")
            try check(model.retryAfter == retryTime && model.error == originalError && !model.isSearching,
                      "An early submitted retry preserves the original service error and separate retry hint for localized presentation")
            try check(model.query == newerDraft && model.jobs == retainedJobs && model.lastQuery == retainedQuery && model.page?.status == retainedStatus,
                      "Blocked retry preserves newer draft fields and prior result attribution")
            let savedAfterRetry = try Data(contentsOf: file)
            try check(savedAfterRetry == savedBeforeRetry, "Blocked retry does not rewrite saved search data")
            // The ordinary and keyboard Search actions can also be invoked while
            // waiting. Keep the service cause separate from the localized deadline.
            for more in [false, true] {
                await model.search(more: more)
                try check(service.calls.count == callCount && !model.isSearching,
                          "An early ordinary or paginated search makes no request during Retry-After")
                try check(model.error == originalError && model.retryAfter == retryTime && model.canRetrySubmittedSearch,
                          "Every blocked search preserves the provider error, exact deadline and submitted retry")
                try check(model.query == newerDraft && model.jobs == retainedJobs && model.lastQuery == retainedQuery && model.page?.status == retainedStatus,
                          "An early ordinary or paginated search preserves draft fields and earlier result attribution")
                let savedAfterSearch = try Data(contentsOf: file)
                try check(savedAfterSearch == savedBeforeRetry, "An early ordinary or paginated search does not rewrite saved data")
            }
            scenarios += 1
        }
        do {
            let service = DiscoveryStub(fixture); let (model, _) = store(service)
            let submitted = DiscoveryQuery(sources: ["lever:eu:example-board"], keywords: "submitted role", location: "Riyadh", remoteOnly: true)
            model.query = submitted
            service.handle = { _, _ in throw DiscoveryFailure(message: "Wait", retryAfter: Date().addingTimeInterval(-1)) }
            await model.search()
            let newerDraft = DiscoveryQuery(sources: ["greenhouse:draft-board"], keywords: "newer draft", location: "Tokyo", remoteOnly: false)
            model.query = newerDraft
            service.handle = { _, _ in self.fixture }
            await model.retrySubmittedSearch()
            try check(service.calls.count == 2 && service.calls.last?.0 == submitted && service.calls.last?.1 == nil,
                      "An expired cooldown allows retry of the exact submitted filters, not the newer form draft")
            try check(model.query == newerDraft && model.lastQuery == submitted && model.jobs == fixture.jobs && model.retryAfter == nil && model.error == nil,
                      "Successful retry after cooldown preserves draft edits and attributes results to the submitted search")
            scenarios += 1
        }
        try await runSaudiPartialOutageJourney()
        try await runCollidingBoardLinkLabels()
    }
    private func saudiJob(_ source: String, _ provider: String, _ number: Int, _ title: String) -> DiscoveryJob {
        let host = provider == "greenhouse" ? "job-boards.greenhouse.io" : "jobs.eu.lever.co"
        let slug = String(source.split(separator: ":").last!)
        let token = provider == "greenhouse" ? String(number) : "00000000-0000-4000-8000-" + String(format: "%012d", number)
        return DiscoveryJob(id: source + ":" + token, sourceId: source, sourceName: "Retained synthetic employer", provider: provider,
            title: title, company: "Retained synthetic employer", url: "https://\(host)/\(slug)/" + (provider == "greenhouse" ? "jobs/\(token)" : token),
            location: "Riyadh", country: "SA", remote: false, summary: "Synthetic retained posting", publishedAt: nil, updatedAt: nil,
            checkedAt: fixture.generatedAt, stale: false)
    }
    private func saudiStatus(_ id: String, _ name: String, _ provider: String, _ url: String, _ status: String, _ matched: Int, error: DiscoveryProviderIssue? = nil) -> DiscoverySourceStatus {
        DiscoverySourceStatus(id: id, name: name, provider: provider, boardUrl: url, status: status, checkedAt: fixture.generatedAt,
            availableCount: matched, matchedCount: matched, limited: false, error: error)
    }
    private func runSaudiPartialOutageJourney() async throws {
        let north = "greenhouse:synthetic-north", east = "lever:eu:synthetic-east", south = "greenhouse:synthetic-south"
        let northURL = "https://job-boards.greenhouse.io/synthetic-north"
        let eastURL = "https://jobs.eu.lever.co/synthetic-east"
        let southURL = "https://job-boards.greenhouse.io/synthetic-south"
        let firstHit = saudiJob(south, "greenhouse", 1001, "Synthetic retained analyst")
        let secondHit = saudiJob(south, "greenhouse", 1002, "Synthetic retained planner")
        let down = DiscoveryProviderIssue(code: "synthetic_unavailable", message: "Synthetic board unavailable")
        let partial = DiscoveryPage(ok: true, version: 1, generatedAt: fixture.generatedAt, status: "partial", jobs: [firstHit],
            sources: [
                saudiStatus(north, "North Studio", "greenhouse", northURL, "unavailable", 0, error: down),
                saudiStatus(east, "East Studio", "lever", eastURL, "fresh", 0),
                saudiStatus(south, "South Studio", "greenhouse", southURL, "fresh", 1)
            ], nextCursor: "saudi-page-two", totalMatches: 2, limited: false, notice: "Synthetic partial Saudi coverage")
        let more = DiscoveryPage(ok: true, version: 1, generatedAt: fixture.generatedAt, status: "partial", jobs: [secondHit],
            sources: partial.sources, nextCursor: nil, totalMatches: 2, limited: false, notice: "Synthetic second Saudi page")
        let plain = saudiSource("https://jobs.lever.co/synthetic-plain", name: "Plain Studio")
        let service = DiscoveryStub(fixture)
        service.directory = DiscoveryCatalog(ok: true, version: 1, defaultSources: [plain.id],
            sources: [
                plain,
                saudiSource(northURL, name: "North Studio", country: "SA"),
                saudiSource(eastURL, name: "East Studio", country: "SA"),
                saudiSource(southURL, name: "South Studio", country: "SA")
            ], limits: DiscoveryLimits(maxSources: 4, pageSize: 50, maxJobsPerSource: 500), notice: "Synthetic")
        let (model, _) = store(service)
        await model.loadCatalog()
        model.query.keywords = "Designer"; model.query.location = "Riyadh"; model.query.remoteOnly = true
        try check(model.selectSaudiEmployers() && model.query.sources == [north, east, south] && service.calls.isEmpty,
            "Saudi selection stores the three canonical boards and does not search")
        let submitted = model.query
        service.handle = { _, cursor in cursor == nil ? partial : more }
        await model.search()
        try check(service.calls.count == 1 && service.calls[0].0 == submitted && service.calls[0].1 == nil,
            "The first Saudi search sends the selected boards, keyword, city and remote filter")
        try check(model.jobs == [firstHit] && model.jobs.allSatisfy { !$0.stale && $0.sourceId == south },
            "The healthy board's hit is retained while the down and empty boards add none")
        try check(model.page?.status == "partial" && model.page?.sources.map(\.id) == [north, east, south]
            && model.canRetrySubmittedSearch && model.canLoadMore && model.error == nil && !model.needsNewSearch,
            "A mixed outage stays partial, retryable and explicitly pageable")
        try check(model.searchNewResult?.pendingSourceIds == [north]
            && model.searchNewResult?.baselinedSourceIds == [south, east]
            && model.searchNewResult?.newIds.isEmpty == true,
            "The empty board is a baseline, the down board stays pending, and the first hit is not marked new")
        await model.search(more: true)
        try check(service.calls.count == 2 && service.calls[1].0 == submitted && service.calls[1].1 == "saudi-page-two"
            && model.jobs == [firstHit, secondHit] && model.jobs.allSatisfy { !$0.stale },
            "The next page appends the same board's hit and keeps the original search")
        model.query.location = "Jeddah"
        let retryPage = DiscoveryPage(ok: true, version: 1, generatedAt: fixture.generatedAt, status: "partial",
            jobs: [firstHit, secondHit], sources: partial.sources, nextCursor: nil, totalMatches: 2, limited: false, notice: partial.notice)
        service.handle = { _, _ in retryPage }
        await model.retrySubmittedSearch()
        try check(service.calls.count == 3 && service.calls[2].0 == submitted && service.calls[2].1 == nil
            && model.query.location == "Jeddah" && model.lastQuery == submitted && model.jobs == [firstHit, secondHit],
            "Retry after a filter edit resends the submitted Saudi search from the first page and keeps the draft")
        service.handle = { _, _ in
            DiscoveryPage(ok: true, version: 1, generatedAt: self.fixture.generatedAt, status: "unavailable", jobs: [],
                sources: [north, east, south].map { id in
                    self.saudiStatus(id, id, id.hasPrefix("lever:") ? "lever" : "greenhouse",
                        id == east ? eastURL : (id == north ? northURL : southURL), "unavailable", 0, error: down)
                }, nextCursor: nil, totalMatches: 0, limited: false, notice: "Synthetic full Saudi outage")
        }
        await model.search()
        try check(model.jobs == [firstHit, secondHit] && model.lastQuery == submitted && model.page?.status == "partial"
            && model.needsNewSearch && model.restoredResults && model.error != nil && !model.canLoadMore,
            "A later full outage keeps the retained hits and the partial page that produced them")
        scenarios += 1
    }
    private func runCollidingBoardLinkLabels() async throws {
        let globalURL = "https://jobs.lever.co/synthetic-east"
        let europeURL = "https://jobs.eu.lever.co/synthetic-east"
        let greenhouseURL = "https://job-boards.greenhouse.io/synthetic-east"
        let global = DiscoveryPolicy.canonicalBoard(globalURL)!
        let europe = DiscoveryPolicy.canonicalBoard(europeURL)!
        let greenhouse = DiscoveryPolicy.canonicalBoard(greenhouseURL)!
        func render(_ identity: DiscoveryBoardIdentity, _ employer: String?, arabic: Bool) -> String {
            DiscoveryPresentation.directBoardLinkLabel(employer: employer, identity: identity) { key, arguments in
                let pattern = arabic && key == "Open employer board for {0}" ? "فتح صفحة وظائف جهة العمل لـ {0}" : key
                let value = arguments[0]
                let visible = arabic ? "\u{2068}" + value + "\u{2069}" : value
                return pattern.replacingOccurrences(of: "{0}", with: visible)
            }
        }
        for employer in [nil as String?, "East Studio"] {
            let english = [render(global, employer, arabic: false), render(europe, employer, arabic: false)]
            let arabic = [render(global, employer, arabic: true), render(europe, employer, arabic: true)]
            try check(english[0] != english[1] && arabic[0] != arabic[1]
                && english[0].contains(global.id) && english[1].contains(europe.id)
                && arabic[0].contains(global.id) && arabic[1].contains(europe.id)
                && english.allSatisfy { !$0.contains("Open the employer board") }
                && arabic.allSatisfy { !$0.contains("فتح لوحة وظائف جهة العمل") },
                "English and Arabic direct links distinguish colliding EU and global tokens")
        }
        try check(global.boardUrl == globalURL && europe.boardUrl == europeURL,
            "The distinguished labels keep the canonical public destinations")
        let service = DiscoveryStub(fixture); let (model, _) = store(service)
        model.query.sources = [globalURL, europeURL, greenhouseURL]
        service.handle = { _, _ in throw URLError(.notConnectedToInternet) }
        await model.search()
        let fallbacks = model.recoveryBoardFallbacks
        try check(model.page == nil && model.error != nil
            && fallbacks.map(\.id) == [global.id, europe.id, greenhouse.id]
            && fallbacks.map(\.boardUrl) == [globalURL, europeURL, greenhouseURL]
            && fallbacks.allSatisfy { URL(string: $0.boardUrl)?.scheme == "https" },
            "A no-page outage keeps three distinct canonical public HTTPS destinations")
        try check(fallbacks.allSatisfy { model.recoveryBoardEmployerName($0) == nil }
            && Set(fallbacks.map { render($0, model.recoveryBoardEmployerName($0), arabic: false) }).count == 3
            && Set(fallbacks.map { render($0, model.recoveryBoardEmployerName($0), arabic: true) }).count == 3,
            "A fully offline first search names each board by its distinct canonical id")
        service.directory = DiscoveryCatalog(ok: true, version: 1, defaultSources: [global.id], sources: [
            DiscoverySource(id: global.id, name: "East Studio", provider: "lever", region: "global",
                            board: global.board, boardUrl: globalURL),
            DiscoverySource(id: europe.id, name: "East Studio", provider: "lever", region: "eu",
                            board: europe.board, boardUrl: europeURL),
            DiscoverySource(id: greenhouse.id, name: "West Studio", provider: "greenhouse", region: "global",
                            board: greenhouse.board, boardUrl: greenhouseURL)
        ], limits: DiscoveryLimits(maxSources: 4, pageSize: 50, maxJobsPerSource: 500), notice: "Synthetic directory")
        await model.loadCatalog()
        let names = fallbacks.map { model.recoveryBoardEmployerName($0) }
        let namedEnglish = fallbacks.map { render($0, model.recoveryBoardEmployerName($0), arabic: false) }
        let namedArabic = fallbacks.map { render($0, model.recoveryBoardEmployerName($0), arabic: true) }
        try check(model.page == nil && names == ["East Studio", "East Studio", "West Studio"]
            && Set(namedEnglish).count == 3 && Set(namedArabic).count == 3
            && zip(namedEnglish, fallbacks).allSatisfy { $0.0.contains($0.1.id) }
            && zip(namedArabic, fallbacks).allSatisfy { $0.0.contains($0.1.id) }
            && namedEnglish[0].contains("East Studio") && namedEnglish[2].contains("West Studio")
            && namedArabic[0].contains("East Studio") && namedArabic[2].contains("West Studio"),
            "A loaded directory adds real employer names without losing distinct board ids")
        model.query.sources = []
        await model.search()
        try check(model.page == nil && model.recoveryBoardFallbacks.isEmpty,
            "Suggested boards have no direct fallback when the offline search returns no page")
        let globalLine = DiscoveryPresentation.directoryBoardLine(name: "East Studio", boardUrl: globalURL)
        let europeLine = DiscoveryPresentation.directoryBoardLine(name: "East Studio", boardUrl: europeURL)
        try check(globalLine == "East Studio · https://jobs.lever.co/synthetic-east"
            && europeLine == "East Studio · https://jobs.eu.lever.co/synthetic-east"
            && globalLine != europeLine,
            "Employer chooser lines distinguish a shared name on the EU and global hosts")
        try check(DiscoveryPresentation.directoryBoardLine(name: "South Studio", boardUrl: "https://job-boards.eu.greenhouse.io/synthetic-south")
            == "South Studio · https://job-boards.greenhouse.io/synthetic-south",
            "A Greenhouse EU host is shown as the one canonical board")
        try check(DiscoveryPresentation.directoryBoardLine(name: "  ", boardUrl: europeURL) == europe.boardUrl,
            "A directory caption can show the canonical board without repeating a blank employer name")
        let posting = "00000000-0000-4000-8000-000000000001"
        try check(DiscoveryPresentation.directoryBoardLine(name: "East Studio", boardUrl: globalURL + "/" + posting)
            == "East Studio · " + global.boardUrl
            && DiscoveryPresentation.directoryBoardLine(name: "East Studio", boardUrl: europeURL + "/" + posting)
            == "East Studio · " + europe.boardUrl,
            "A posting URL keeps the EU and global boards distinct from the employer name")
        let arabicGlobal = DiscoveryPresentation.directoryBoardLine(name: "East Studio", boardUrl: globalURL, isolate: true)
        let arabicEurope = DiscoveryPresentation.directoryBoardLine(name: "East Studio", boardUrl: europeURL, isolate: true)
        try check(arabicGlobal != arabicEurope
            && arabicGlobal.hasPrefix("\u{2067}\u{2068}") && arabicGlobal.hasSuffix("\u{2069}\u{2069}")
            && arabicEurope.hasPrefix("\u{2067}\u{2068}") && arabicEurope.hasSuffix("\u{2069}\u{2069}")
            && arabicGlobal.contains("\u{2066}" + global.boardUrl) && arabicEurope.contains("\u{2066}" + europe.boardUrl),
            "Arabic board lines isolate the employer and host separately in reading order")
        try check(DiscoveryPresentation.directoryBoardLine(name: "", boardUrl: "not a board", isolate: true).isEmpty,
            "An unrecognized posting adds no blank Arabic isolate to the result row")
        let saudiNames = ["North Studio", "East Studio", "South Studio for Product Engineering and Digital Careers in Riyadh"]
        let saudiURLs = ["https://job-boards.greenhouse.io/synthetic-north", europeURL, "https://job-boards.eu.greenhouse.io/synthetic-south"]
        let saudiSummary = DiscoveryPresentation.compactEmployerSummary(names: saudiNames, boardURLs: saudiURLs, separator: ", ")
        try check(saudiSummary == saudiNames.joined(separator: ", ") && !saudiSummary.contains("https://") && !saudiSummary.contains(" · "),
            "Distinct Saudi employers stay human-readable names on the multi-select action")
        let collided = DiscoveryPresentation.compactEmployerSummary(
            names: ["East Studio", "East Studio"], boardURLs: [globalURL, europeURL], separator: ", ")
        try check(collided == "East Studio · Lever, East Studio · Lever EU" && !collided.contains("https://"),
            "A repeated employer name on the action uses Lever and Lever EU, not the board URLs")
        let sameHost = DiscoveryPresentation.compactEmployerSummary(
            names: ["Shared synthetic name", "Shared synthetic name"],
            boardURLs: ["https://jobs.lever.co/synthetic-a", "https://jobs.lever.co/synthetic-b"], separator: ", ")
        try check(sameHost == "Shared synthetic name · synthetic-a, Shared synthetic name · synthetic-b"
            && !sameHost.contains("https://"),
            "Two global Lever boards that share a name use the short board token")
        try check(DiscoveryPresentation.resultBoardDiscriminator(company: "North Studio", url: saudiURLs[0], companies: saudiNames, urls: saudiURLs) == nil
            && DiscoveryPresentation.resultBoardDiscriminator(company: "East Studio", url: globalURL, companies: ["East Studio", "East Studio"], urls: [globalURL, europeURL]) == "Lever"
            && DiscoveryPresentation.resultBoardDiscriminator(company: "East Studio", url: europeURL, companies: ["East Studio", "East Studio"], urls: [globalURL, europeURL]) == "Lever EU"
            && DiscoveryPresentation.resultBoardDiscriminator(company: "Shared synthetic name", url: "https://jobs.lever.co/synthetic-a/00000000-0000-4000-8000-000000000001", companies: ["Shared synthetic name", "Shared synthetic name"], urls: ["https://jobs.lever.co/synthetic-a/00000000-0000-4000-8000-000000000001", "https://jobs.lever.co/synthetic-b/00000000-0000-4000-8000-000000000002"]) == "synthetic-a",
            "A result card adds a short discriminator only when the visible employer name is shared by another board")
        let collidedCaptions = DiscoveryPresentation.ResultBoardCaptions(companies: ["East Studio", "East Studio"], urls: [globalURL, europeURL])
        let sharedCaptions = DiscoveryPresentation.ResultBoardCaptions(
            companies: ["Shared synthetic name", "Shared synthetic name"],
            urls: ["https://jobs.lever.co/synthetic-a/00000000-0000-4000-8000-000000000001", "https://jobs.lever.co/synthetic-b/00000000-0000-4000-8000-000000000002"])
        let oneVisibleBoard = DiscoveryPresentation.ResultBoardCaptions(companies: ["East Studio"], urls: [globalURL])
        try check(collidedCaptions.caption(at: 0) == "Lever" && collidedCaptions.caption(at: 1) == "Lever EU"
            && collidedCaptions.caption(company: "east studio", url: globalURL + "/" + posting) == "Lever"
            && collidedCaptions.caption(at: 0, isolate: true) == "\u{2068}Lever\u{2069}"
            && collidedCaptions.caption(at: 1, isolate: true) == "\u{2068}Lever EU\u{2069}"
            && sharedCaptions.caption(at: 0) == "synthetic-a" && sharedCaptions.caption(at: 1) == "synthetic-b"
            && oneVisibleBoard.caption(at: 0) == nil,
            "One visible-row index keeps Lever, Lever EU, board tokens, Arabic isolation, and hides a name that is no longer shared")
        let firstToken = DiscoveryPresentation.coverageOpenToken(status: "partial", jobIDs: ["south:1001"], sourceKeys: ["north:unavailable", "south:fresh"])
        let nextToken = DiscoveryPresentation.coverageOpenToken(status: "partial", jobIDs: ["south:1001", "south:1002"], sourceKeys: ["north:unavailable", "south:fresh"])
        try check(firstToken != nil && firstToken == DiscoveryPresentation.coverageOpenToken(status: "partial", jobIDs: ["south:1001"], sourceKeys: ["north:unavailable", "south:fresh"])
            && firstToken != nextToken
            && DiscoveryPresentation.coverageOpenToken(status: "complete", jobIDs: ["south:1001"], sourceKeys: ["south:fresh"]) == nil,
            "A later partial page with the same clock still counts as a new coverage result, and a repeat does not")
        scenarios += 1
    }
}

@main
struct DiscoveryCheck {
    @MainActor static func main() async {
        do {
            let fixture = try JSONDecoder().decode(DiscoveryPage.self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
            let suite = DiscoverySuite(fixture)
            defer { for folder in suite.folders { try? FileManager.default.removeItem(at: folder) } }
            if CommandLine.arguments.dropFirst(2).contains("--saudi-private-workflow") {
                try await suite.runSaudiPrivateWorkflowChecks()
            } else {
                try await suite.run()
            }
            print("PASS \(suite.assertions) public discovery assertions across \(suite.scenarios) scenarios")
        } catch { fputs(error.localizedDescription + "\n", stderr); exit(1) }
    }
}
