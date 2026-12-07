import Foundation

/// The production HTTP client sees only these synthetic in-process responses.
private final class RightsFeedProtocol: URLProtocol {
    static var workerFixture: Data?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url, url.path == "/api/discovery/saudi-cv" else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL)); return
        }
        let title = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value ?? ""
        let job: [String: Any] = [
            "id": "headcount:sa:fixture", "sourceId": "headcount:sa",
            "sourceName": title == "unsafe-source" ? "Fictional Employer" : "Headcount Labs",
            "provider": "headcount", "title": "Software Engineer",
            "company": title == "unsafe-company" ? "Fictional Employer" : "",
            "url": "https://careers.example.org/jobs/fixture", "location": "Riyadh, Saudi Arabia",
            "country": "SA", "summary": title == "unsafe-summary" ? "Fictional private text" : "",
            "checkedAt": ISO8601DateFormatter().string(from: Date()), "stale": false,
            "autoApplySupported": false
        ]
        let synthetic = try! JSONSerialization.data(withJSONObject: ["ok": true, "version": 1,
            "status": "complete", "jobs": [job], "limited": false])
        let body = Self.workerFixture ?? synthetic
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@MainActor
private final class RightsFixture: CareerDiscoveryServing {
    var feed: [DiscoveryJob]?
    var catalogCalls = 0
    var searchCalls = 0
    var feedCalls = 0
    var beforeNextFeed: (() async -> Void)?
    let now = ISO8601DateFormatter().string(from: Date())

    func catalog() async throws -> DiscoveryCatalog {
        catalogCalls += 1
        throw DiscoveryFailure(message: "CV search must not open the employer catalog")
    }
    func search(_ query: DiscoveryQuery, cursor: String?) async throws -> DiscoveryPage {
        searchCalls += 1
        let job = DiscoveryJob(id: "lever:global:fictional:1", sourceId: "lever:global:fictional",
            sourceName: "Fictional employer", provider: "lever", title: "Software Engineer",
            company: "Fictional employer", url: "https://jobs.lever.co/fictional/00000000-0000-4000-8000-000000000001",
            location: "Riyadh, Saudi Arabia", country: "SA", remote: false, summary: "Fictional old result",
            publishedAt: now, updatedAt: nil, checkedAt: now, stale: false)
        let source = DiscoverySourceStatus(id: job.sourceId, name: job.sourceName, provider: job.provider,
            boardUrl: "https://jobs.lever.co/fictional", status: "fresh", checkedAt: now,
            availableCount: 1, matchedCount: 1, limited: false, error: nil)
        return DiscoveryPage(ok: true, version: 1, generatedAt: now, status: "complete", jobs: [job],
            sources: [source], nextCursor: nil, totalMatches: 1, limited: false, notice: "Fictional old search")
    }
    func saudiCVFeed(titles: [String]) async throws -> SaudiCVFeedPage? {
        feedCalls += 1
        if let beforeNextFeed {
            self.beforeNextFeed = nil
            await beforeNextFeed()
        }
        return feed.map { SaudiCVFeedPage(ok: true, version: 1, status: "complete", jobs: $0, limited: false) }
    }
}

@main
@MainActor
private struct CVRightsScopeCheck {
    static func check(_ condition: @autoclosure () -> Bool, _ name: String) {
        precondition(condition(), name)
        print("PASS " + name)
    }
    static func job(_ id: String, title: String = "Software Engineer", provider: String = "headcount", country: String = "SA",
                    daysOld: Double = 1, url: String? = nil) -> DiscoveryJob {
        let date = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-daysOld * 86_400))
        return DiscoveryJob(id: provider == "headcount" ? "headcount:sa:" + id : "lever:global:fictional:" + id,
            sourceId: provider == "headcount" ? "headcount:sa" : "lever:global:fictional",
            sourceName: provider == "headcount" ? "Headcount Labs" : "Fictional employer", provider: provider,
            title: title, company: "",
            url: url ?? "https://careers.example.org/jobs/" + id, location: "Riyadh, Saudi Arabia", country: country,
            remote: false, summary: "", publishedAt: date, updatedAt: nil, checkedAt: date,
            stale: false, autoApplySupported: false)
    }
    static func main() async throws {
        var profile = PhoneApplicationProfile()
        profile.targetRoles = "Software Engineer"; profile.city = "Riyadh"; profile.country = "SA"
        let service = RightsFixture()
        service.feed = [job("current"), job("other", provider: "lever"),
            job("old", daysOld: 31), job("foreign", country: "US")]
        var directCalls = 0
        let cv = CVJobSearch(profile: profile, service: service, includeSaudiBoards: true,
            directBoards: { directCalls += 1; return .init() })
        await cv.start()
        check(cv.matchingJobs.map(\.id) == ["headcount:sa:current"], "CV shows only recent Saudi Headcount match")
        check(cv.incomplete, "unexpected non-Headcount feed row does not imply complete coverage")
        check(service.catalogCalls == 0 && service.searchCalls == 0 && directCalls == 0,
              "CV never calls hosted or direct employer boards")
        service.feed = nil
        await cv.retry()
        check(cv.results.isEmpty && cv.coverageWarning == "No job source could be checked.",
              "unconfigured feed clears prior rows and reports unavailable coverage")
        service.feed = []
        await cv.retry()
        check(cv.results.isEmpty && !cv.incomplete && cv.coverageWarning == nil,
              "configured complete empty feed is a checked zero")

        service.feed = [job("newer-related", title: "QA Engineer", daysOld: 0.5),
                        job("direct", daysOld: 2), job("duplicate", daysOld: 3),
                        job("related", title: "Data Engineer", daysOld: 4),
                        job("fourth-title", title: "DevOps Engineer", daysOld: 5)]
        let previousRequests = service.feedCalls
        let cancelled = Task { await cv.refreshWhenDue(after: 21_600) }
        cancelled.cancel()
        await cancelled.value
        check(service.feedCalls == previousRequests, "Leaving the foreground cancels the pending refresh")
        await cv.refreshWhenDue(after: 0.02)
        check(service.feedCalls == previousRequests + 1, "An uninterrupted foreground session refreshes once at its deadline")
        check(cv.results.count == 5 && cv.results.first?.job.title == "QA Engineer" &&
              cv.previewResults.map(\.job.title) == ["Software Engineer", "QA Engineer", "Data Engineer"],
              "Start previews three distinct titles with direct CV matches before newer related roles")

        let revision = cv.paginationRevision
        let finished = cv.lastFinishedAt
        let requests = service.feedCalls
        let (started, signal) = AsyncStream<Void>.makeStream()
        var release: CheckedContinuation<Void, Never>?
        service.beforeNextFeed = {
            await withCheckedContinuation { continuation in
                release = continuation
                signal.yield(())
                signal.finish()
            }
        }
        let retiring = Task { await cv.refreshWhenDue(after: 0) }
        for await _ in started { break }
        retiring.cancel()
        // Re-enter the foreground while the cancelled transport still holds its response.
        await cv.refreshWhenDue(after: 0)
        check(cv.isLoading && service.feedCalls == requests + 1 && cv.paginationRevision == revision,
              "Foreground reentry does not duplicate an outstanding cancelled feed request")
        release?.resume()
        await retiring.value
        check(cv.paginationRevision == revision + 1 && cv.lastFinishedAt == finished && cv.results.isEmpty,
              "An unwound cancellation advances the foreground task identity without publishing stale results")
        await cv.refreshWhenDue(after: 0)
        check(service.feedCalls == requests + 2 && !cv.incomplete && cv.results.count == 5,
              "The rearmed foreground timer makes one fresh request after cancellation unwinds")

        let sectorService = RightsFixture()
        let unclassified = job("unknown")
        let government = job("government", url: "https://careers.zatca.gov.sa/job/Riyadh-Fictional/1234/")
        sectorService.feed = [unclassified, government]
        let sectorSearch = CVJobSearch(profile: profile, service: sectorService)
        typealias Sector = NativeCVResultSector
        check(Sector.choices(for: sectorSearch, selected: .all) == Sector.allCases,
              "CV sector choices stay available while the initial search is pending")
        await sectorSearch.start()
        check(Sector.choices(for: sectorSearch, selected: .all) == [.all, .government],
              "mixed CV results offer the verified sector alongside All sectors")
        sectorService.feed = [unclassified]
        await sectorSearch.retry()
        check(Sector.choices(for: sectorSearch, selected: .government) == [.all, .government] &&
              Sector.choices(for: sectorSearch, selected: .all) == [.all],
              "unknown-only CV results retain a selected sector until it is cleared")

        let preferenceName = "career-rights-fixture-" + UUID().uuidString
        let preferences = UserDefaults(suiteName: preferenceName)!
        defer { preferences.removePersistentDomain(forName: preferenceName) }
        let wire = CareerDiscoveryClient(protocolClasses: [RightsFeedProtocol.self], cooldownDefaults: preferences)
        let safe = try await wire.saudiCVFeed(titles: ["safe"])
        check(safe?.jobs.count == 1,
              "production client accepts rights-scoped Headcount payload")
        for field in ["unsafe-source", "unsafe-company", "unsafe-summary"] {
            var refused = false
            do { _ = try await wire.saudiCVFeed(titles: [field]) }
            catch is DiscoveryFailure { refused = true }
            check(refused, "production client rejects excluded \(field) field")
        }

        if CommandLine.arguments.count > 1 {
            let fixture = CommandLine.arguments[1]
            RightsFeedProtocol.workerFixture = try Data(contentsOf: URL(fileURLWithPath: fixture + ".complete.json"))
            let accepted = try await wire.saudiCVFeed(titles: ["Healthcare Supply Chain Manager"])
            check(accepted?.jobs.count == 2 && accepted?.jobs.allSatisfy { $0.company.isEmpty && $0.summary.isEmpty } == true,
                  "production native decoder accepts exact redacted worker payload")
            var supplyProfile = PhoneApplicationProfile()
            supplyProfile.targetRoles = "Healthcare Supply Chain Manager"
            supplyProfile.city = "Riyadh"; supplyProfile.country = "SA"
            let workerCV = CVJobSearch(profile: supplyProfile, service: wire)
            await workerCV.start()
            check(workerCV.matchingJobs.map(\.title) == ["Healthcare Supply Chain Manager"] &&
                  workerCV.otherJobs.map(\.title) == ["Logistics Analyst"],
                  "production matcher reports one direct and one related Saudi result without employer text")
            RightsFeedProtocol.workerFixture = try Data(contentsOf: URL(fileURLWithPath: fixture + ".empty.json"))
            let emptyCV = CVJobSearch(profile: supplyProfile, service: wire)
            await emptyCV.start()
            check(emptyCV.matchingJobs.isEmpty && emptyCV.otherJobs.isEmpty && !emptyCV.incomplete,
                  "production matcher treats checked worker zero as zero")
            RightsFeedProtocol.workerFixture = try Data(contentsOf: URL(fileURLWithPath: fixture + ".unconfigured.json"))
            let unavailableCV = CVJobSearch(profile: supplyProfile, service: wire)
            await unavailableCV.start()
            check(unavailableCV.results.isEmpty && unavailableCV.coverageWarning == "No job source could be checked.",
                  "production matcher treats unconfigured worker feed as unavailable")
            RightsFeedProtocol.workerFixture = nil
        }

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("career-rights-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("discovery.json")
        let oldSearch = CareerDiscoveryStore(file: file, service: service)
        oldSearch.query = DiscoveryQuery(sources: ["lever:global:fictional"], keywords: "Software Engineer")
        await oldSearch.search()
        check(oldSearch.jobs.count == 1, "fictional prior search fixture was stored")
        let saved = try Data(contentsOf: file)
        let reopened = CareerDiscoveryStore(file: file, service: service)
        check(reopened.jobs.isEmpty && reopened.page == nil && !reopened.restoredResults,
              "older employer-board results are hidden after reopen")
        check(reopened.query.sources.isEmpty && reopened.searchHistory.searches.isEmpty &&
              reopened.searchNewResult == nil && reopened.hasHiddenLegacySearch,
              "old source selections and comparison metadata are hidden in memory")
        let exported = try reopened.exportSnapshot()
        let preserved = try Data(contentsOf: file)
        check(exported == saved && preserved == saved,
              "hidden search data remains byte-for-byte exportable and preserved")

        var metadata = try JSONSerialization.jsonObject(with: saved) as! [String: Any]
        metadata["page"] = NSNull(); metadata["jobs"] = []
        let metadataFile = folder.appendingPathComponent("metadata-only.json")
        let metadataBytes = try JSONSerialization.data(withJSONObject: metadata)
        try CareerDiscoveryStore.validateBackup(metadataBytes)
        try metadataBytes.write(to: metadataFile)
        let metadataStore = CareerDiscoveryStore(file: metadataFile, service: service)
        check(metadataStore.jobs.isEmpty && metadataStore.page == nil && metadataStore.lastQuery == nil &&
              metadataStore.searchHistory.searches.isEmpty && metadataStore.searchNewResult == nil &&
              metadataStore.hasHiddenLegacySearch,
              "history and new-result metadata without rows are hidden")
        let exportedMetadata = try metadataStore.exportSnapshot()
        let preservedMetadata = try Data(contentsOf: metadataFile)
        check(exportedMetadata == metadataBytes && preservedMetadata == metadataBytes,
              "metadata-only legacy file stays byte-for-byte exportable")

        var sourceOnly = metadata
        sourceOnly["lastQuery"] = NSNull(); sourceOnly["searchHistory"] = NSNull()
        sourceOnly["newResult"] = NSNull(); sourceOnly["lastSearchSourceIds"] = NSNull()
        let sourceOnlyFile = folder.appendingPathComponent("source-only.json")
        let sourceOnlyBytes = try JSONSerialization.data(withJSONObject: sourceOnly)
        try CareerDiscoveryStore.validateBackup(sourceOnlyBytes)
        try sourceOnlyBytes.write(to: sourceOnlyFile)
        let sourceOnlyStore = CareerDiscoveryStore(file: sourceOnlyFile, service: service)
        check(sourceOnlyStore.hasHiddenLegacySearch && sourceOnlyStore.query.sources.isEmpty &&
              sourceOnlyStore.storageNotice?.contains("read-only") == true,
              "saved source-only selection is hidden and fields disclose read-only state")
        let exportedSourceOnly = try sourceOnlyStore.exportSnapshot()
        let preservedSourceOnly = try Data(contentsOf: sourceOnlyFile)
        check(exportedSourceOnly == sourceOnlyBytes && preservedSourceOnly == sourceOnlyBytes,
              "source-only original bytes survive read-only restore")
    }
}
