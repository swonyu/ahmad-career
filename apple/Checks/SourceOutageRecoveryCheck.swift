import Foundation
import Darwin

// Fictional Saudi sources and in-process responses. This check never constructs
// the network client or contacts an employer, account, CV file or simulator.
private enum OutageFixture {
    static let a = "greenhouse:area30-fictional-a"
    static let b = "greenhouse:area30-fictional-b"
    static let stamp = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-300))
    static let current = ISO8601DateFormatter().string(from: Date())
    static let published = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-3_600))
    static let query = DiscoveryQuery(sources: [a, b], keywords: "Software Engineer", location: "Saudi Arabia")

    static func job(_ number: Int, source: String = a, title: String = "Software Engineer",
                    checked: String = stamp, stale: Bool = false, id: String? = nil,
                    provider: String = "greenhouse", url: String? = nil) -> DiscoveryJob {
        let board = String(source.split(separator: ":").last!)
        return DiscoveryJob(id: id ?? source + ":" + String(number), sourceId: source,
            sourceName: "Fictional Saudi employer", provider: provider, title: title,
            company: "Fictional Saudi employer \(board)", url: url ?? "https://boards.greenhouse.io/\(board)/jobs/\(number)",
            location: "Riyadh, Saudi Arabia", country: "SA", remote: false,
            summary: "Fictional outage regression fixture", publishedAt: published,
            updatedAt: nil, checkedAt: checked, stale: stale)
    }
    static func source(_ id: String, status: String = "fresh", count: Int,
                       limited: Bool = false, error: Bool = false,
                       provider: String = "greenhouse", boardURL: String? = nil) -> DiscoverySourceStatus {
        DiscoverySourceStatus(id: id, name: "Fictional Saudi employer", provider: provider,
            boardUrl: boardURL ?? "https://boards.greenhouse.io/" + String(id.split(separator: ":").last!),
            status: status, checkedAt: status == "unavailable" ? nil : current,
            availableCount: count, matchedCount: count, limited: limited,
            error: error ? .init(code: "provider_unavailable", message: "Fictional source outage") : nil)
    }
    static func page(_ jobs: [DiscoveryJob], status: String = "complete",
                     failed: String? = nil, cursor: String? = nil, total: Int? = nil,
                     counts: [String: Int] = [:]) -> DiscoveryPage {
        let bCount = counts[b] ?? jobs.filter { $0.sourceId == b }.count
        let bStatus = failed == "stale" ? "stale" : failed == "unavailable" ? "unavailable" : "fresh"
        return DiscoveryPage(ok: true, version: 1, generatedAt: current, status: status,
            jobs: jobs, sources: [
                source(a, count: counts[a] ?? jobs.filter { $0.sourceId == a }.count),
                source(b, status: bStatus, count: bCount,
                       limited: failed == "limited", error: failed == "unavailable" || failed == "error")
            ], nextCursor: cursor, totalMatches: total ?? jobs.count,
            limited: failed == "limited", notice: "Fictional source coverage")
    }
    static var catalog: DiscoveryCatalog {
        DiscoveryCatalog(ok: true, version: 1, defaultSources: [a, b],
            sources: [a, b].map { id in
                DiscoverySource(id: id, name: "Fictional Saudi employer", provider: "greenhouse",
                    region: "global", board: String(id.split(separator: ":").last!),
                    boardUrl: "https://boards.greenhouse.io/" + String(id.split(separator: ":").last!),
                    employerCountry: "SA")
            }, limits: .init(maxSources: 4, pageSize: 50, maxJobsPerSource: 500), notice: "Fictional directory")
    }
}

@MainActor
private final class OutageProvider: CareerDiscoveryServing {
    var response: DiscoveryPage
    var failure: Error?
    var calls = 0
    init(_ response: DiscoveryPage) { self.response = response }
    func catalog() async throws -> DiscoveryCatalog { OutageFixture.catalog }
    func search(_ query: DiscoveryQuery, cursor: String?) async throws -> DiscoveryPage {
        calls += 1
        if let failure { throw failure }
        // Round-trip the response through the actual wire Codable model.
        return try JSONDecoder().decode(DiscoveryPage.self, from: JSONEncoder().encode(response))
    }
}
private struct OutageCheck: Codable { let scenario: String; let requirement: String; let passed: Bool }
private struct OutageState: Codable {
    let scenario: String
    let jobs: [DiscoveryJob]
    let page: DiscoveryPage?
    let canRetry: Bool
    let newIDs: [String]
    let applicationReviewCount: Int?
}
@MainActor
private final class OutageSuite {
    let output: URL
    var checks: [OutageCheck] = []
    var states: [OutageState] = []
    init(output: URL) { self.output = output }
    func check(_ passed: Bool, _ scenario: String, _ requirement: String) {
        checks.append(.init(scenario: scenario, requirement: requirement, passed: passed))
        print("\(passed ? "PASS" : "FAIL") [\(scenario)] \(requirement)")
    }
    func store(_ provider: OutageProvider, _ name: String) -> (CareerDiscoveryStore, URL) {
        let file = output.appendingPathComponent("workspaces/\(name).json")
        return (CareerDiscoveryStore(file: file, service: provider), file)
    }
    func observe(_ model: CareerDiscoveryStore, _ scenario: String) {
        states.append(.init(scenario: scenario, jobs: model.jobs, page: model.page,
            canRetry: model.canRetrySubmittedSearch, newIDs: model.newJobIDs.sorted(),
            applicationReviewCount: model.reviewMatchCount(at: model.searchRevision)))
    }
    func rejectsReview(_ model: CareerDiscoveryStore) async -> Bool {
        do { _ = try await model.currentSearchApplicationSnapshot(); return false }
        catch { return true }
    }

    func partialRefresh() async throws {
        for failure in ["unavailable", "stale", "error", "limited"] {
            let scenario = "partial-" + failure
            let healthy = OutageFixture.job(101), retiredHealthy = OutageFixture.job(102)
            let prior = OutageFixture.job(201, source: OutageFixture.b)
            let provider = OutageProvider(OutageFixture.page([healthy, retiredHealthy, prior]))
            let (model, file) = store(provider, scenario)
            model.query = OutageFixture.query
            await model.search()
            let originalHistory = model.searchHistory
            let refreshed = OutageFixture.job(101, title: "Software Engineer Current", checked: OutageFixture.current)
            var incoming = [refreshed]
            if failure == "stale" {
                incoming.append(OutageFixture.job(201, source: OutageFixture.b,
                    title: "Older cached source payload", checked: OutageFixture.current, stale: true))
            }
            provider.response = OutageFixture.page(incoming, status: "partial", failed: failure)
            await model.search()
            var expectedPrior = prior; expectedPrior.stale = true
            check(model.jobs.map(\.id) == [refreshed.id, prior.id], scenario,
                  "Refresh preserves response order and the failed-source job while removing the healthy source's missing job")
            check(model.jobs.first { $0.id == prior.id } == expectedPrior, scenario,
                  "Retained evidence is stale without changing its original title dates URL or provenance")
            check(model.jobs.first { $0.id == refreshed.id } == refreshed, scenario,
                  "The successful source publishes its current observation")
            check(model.page?.status == "partial" && model.page?.sources == provider.response.sources
                  && model.page?.totalMatches == provider.response.totalMatches && model.canRetrySubmittedSearch,
                  scenario, "Partial source coverage and retry remain honest without inflating current totals")
            let rejectedReview = await rejectsReview(model)
            check(model.reviewMatchCount(at: model.searchRevision) == nil && rejectedReview,
                  scenario, "Incomplete coverage cannot become a complete current application review")
            let baselineB = originalHistory.searches.first?.boards.first { $0.sourceId == OutageFixture.b }
            let afterB = model.searchHistory.searches.first?.boards.first { $0.sourceId == OutageFixture.b }
            check(afterB == baselineB && !model.newJobIDs.contains(prior.id), scenario,
                  "A retained job cannot advance the failed source baseline or become new")
            let retainedWarning = model.jobs.first { $0.id == prior.id }.flatMap {
                DiscoveryPresentation.detailFreshnessKey(stale: $0.stale, restored: false)
            }
            check(retainedWarning == "Earlier result · confirm the posting is still open", scenario,
                  "The retained job uses the existing truthful earlier-result warning")
            observe(model, scenario)

            let reopened = CareerDiscoveryStore(file: file, service: provider)
            check(reopened.jobs == model.jobs && reopened.jobs.first { $0.id == prior.id } == expectedPrior
                  && reopened.page?.status == "partial" && reopened.canRetrySubmittedSearch && reopened.storageNotice == nil,
                  scenario, "Reopening preserves the partial result and stale evidence")
            await model.retrySubmittedSearch()
            check(model.jobs.count == 2 && Set(model.jobs.map(\.id)).count == 2
                  && model.jobs.first { $0.id == prior.id } == expectedPrior, scenario,
                  "Repeated failure retains one copy with unchanged prior evidence")

            let recovered = OutageFixture.job(201, source: OutageFixture.b,
                title: "Software Engineer Recovered", checked: OutageFixture.current)
            provider.response = OutageFixture.page([refreshed, recovered])
            await model.retrySubmittedSearch()
            check(model.jobs == [refreshed, recovered] && !model.canRetrySubmittedSearch
                  && model.jobs.allSatisfy { !$0.stale }, scenario,
                  "A complete retry replaces prior observations and clears the recovery state")
            observe(model, scenario + "-recovered")
            provider.response = OutageFixture.page([])
            await model.search()
            check(model.jobs.isEmpty && model.page?.status == "complete", scenario,
                  "A complete empty response retires prior jobs rather than inventing availability")
        }
    }

    func freshRowsWin() async {
        let a = OutageFixture.job(301), b = OutageFixture.job(302, source: OutageFixture.b)
        let provider = OutageProvider(OutageFixture.page([a, b]))
        let (model, _) = store(provider, "fresh-row-wins")
        model.query = OutageFixture.query; await model.search()
        let current = OutageFixture.job(302, source: OutageFixture.b,
            title: "Software Engineer Current Partial", checked: OutageFixture.current)
        provider.response = OutageFixture.page([a, current], status: "partial", failed: "error")
        await model.search()
        check(model.jobs.first { $0.id == b.id } == current && model.jobs.count == 2,
              "fresh-row-wins", "A returned current row supersedes prior evidence even when source coverage is partial")
    }

    func changedQuery() async {
        for change in ["role", "city", "boards"] {
            let a = OutageFixture.job(401), b = OutageFixture.job(402, source: OutageFixture.b)
            let provider = OutageProvider(OutageFixture.page([a, b]))
            let (model, _) = store(provider, "changed-" + change)
            model.query = OutageFixture.query; await model.search()
            if change == "role" { model.query.keywords = "Accountant" }
            if change == "city" { model.query.location = "Jeddah" }
            provider.response = OutageFixture.page([], status: "partial", failed: "unavailable")
            if change == "boards" {
                let c = "greenhouse:area30-fictional-c"
                model.query.sources = [OutageFixture.a, c]
                provider.response = DiscoveryPage(ok: true, version: 1, generatedAt: OutageFixture.current,
                    status: "partial", jobs: [], sources: [OutageFixture.source(OutageFixture.a, count: 0),
                        OutageFixture.source(c, status: "unavailable", count: 0, error: true)],
                    nextCursor: nil, totalMatches: 0, limited: false, notice: "Fictional changed-source coverage")
            }
            await model.search()
            check(model.jobs.isEmpty, "changed-" + change,
                  "A different submitted search cannot inherit earlier matches")
        }
    }

    func pagingRecovery() async {
        let a = OutageFixture.job(501), b = OutageFixture.job(502, source: OutageFixture.b)
        let provider = OutageProvider(OutageFixture.page([a, b]))
        let (model, _) = store(provider, "paging-recovery")
        model.query = OutageFixture.query; await model.search()
        provider.response = OutageFixture.page([a], status: "partial", failed: "stale",
            cursor: "fictional-next", total: 2, counts: [OutageFixture.a: 1, OutageFixture.b: 1])
        await model.search()
        let current = OutageFixture.job(502, source: OutageFixture.b,
            title: "Software Engineer Recovered On Next Page", checked: OutageFixture.current)
        provider.response = OutageFixture.page([current], total: 2,
            counts: [OutageFixture.a: 1, OutageFixture.b: 1])
        await model.search(more: true)
        check(model.jobs.first { $0.id == b.id } == current && model.jobs.count == 2,
              "paging-recovery", "A current later-page observation replaces retained stale evidence without a duplicate")
        observe(model, "paging-recovery")
    }

    func terminalPageKeepsHistoricalRowsUnverified() async {
        let a = OutageFixture.job(551), b = OutageFixture.job(552, source: OutageFixture.b)
        let provider = OutageProvider(OutageFixture.page([a, b]))
        let (model, _) = store(provider, "terminal-page")
        model.query = OutageFixture.query; await model.search()
        provider.response = OutageFixture.page([a], status: "partial", failed: "unavailable",
            cursor: "fictional-terminal", total: 2, counts: [OutageFixture.a: 2, OutageFixture.b: 0])
        await model.search()
        let next = OutageFixture.job(553)
        provider.response = OutageFixture.page([next], total: 2,
            counts: [OutageFixture.a: 2, OutageFixture.b: 0])
        await model.search(more: true)
        check(model.jobs.first { $0.id == b.id }?.stale == true, "terminal-page",
              "A later page cannot silently claim an unobserved retained job was checked")
        check(model.reviewMatchCount(at: model.searchRevision) == nil && model.canRetrySubmittedSearch
              && model.page?.status == "partial" && DiscoveryPresentation.coverageOpenToken(
                  status: model.page?.status, jobIDs: model.jobs.map(\.id), sourceKeys: []) != nil,
              "terminal-page", "Retained stale rows keep partial coverage and retry rather than current application review")
        observe(model, "terminal-page")
    }

    func postingIdentityCollisions() async throws {
        let prior = OutageFixture.job(602, source: OutageFixture.b)
        let first = OutageFixture.job(601)
        let next = OutageFixture.job(603)
        let lever = "https://jobs.lever.co/area30-fictional-c"
        let collisions = [
            ("different-source", OutageFixture.job(604, checked: OutageFixture.current, id: prior.id),
             [OutageFixture.source(OutageFixture.a, count: 2), OutageFixture.source(OutageFixture.b, count: 0)]),
            ("different-provider", OutageFixture.job(605, source: OutageFixture.b, checked: OutageFixture.current,
                id: prior.id, provider: "lever", url: lever + "/66000000-0000-4000-8000-000000000005"),
             [OutageFixture.source(OutageFixture.a, count: 1), OutageFixture.source(OutageFixture.b, count: 1,
                provider: "lever", boardURL: lever)]),
            ("different-destination", OutageFixture.job(606, source: OutageFixture.b,
                checked: OutageFixture.current, id: prior.id),
             [OutageFixture.source(OutageFixture.a, count: 1), OutageFixture.source(OutageFixture.b, count: 1)])
        ]
        for (scenario, collision, sources) in collisions {
            let provider = OutageProvider(OutageFixture.page([first, prior]))
            let (model, file) = store(provider, scenario)
            model.query = OutageFixture.query
            await model.search()
            provider.response = OutageFixture.page([first], status: "partial", failed: "unavailable", cursor: "fictional-next")
            await model.search()
            var retained = prior
            retained.stale = true
            provider.response = DiscoveryPage(ok: true, version: 1, generatedAt: OutageFixture.current, status: "complete",
                jobs: [next, collision], sources: sources, nextCursor: nil, totalMatches: 3, limited: false, notice: "Fictional collision")
            await model.search(more: true)
            check(model.jobs == [first, retained, next], scenario,
                  "The different posting cannot replace or absorb the old stale evidence; the unrelated row still loads")
            let reviewRejected = await rejectsReview(model)
            check(model.page?.status == "partial" && model.canRetrySubmittedSearch && reviewRejected,
                  scenario, "The raw ID collision cannot claim complete coverage or unlock review")
            let reopened = CareerDiscoveryStore(file: file, service: provider)
            check(reopened.jobs == [first, retained, next] && reopened.page?.jobs == [next] && reopened.restoredResults,
                  scenario, "The cold cache keeps only accepted observations and the original stale destination")
            observe(model, scenario)
        }

        let provider = OutageProvider(OutageFixture.page([first, prior]))
        let (model, file) = store(provider, "duplicate-wire-id")
        model.query = OutageFixture.query
        await model.search()
        let before = try Data(contentsOf: file)
        provider.response = OutageFixture.page([prior, collisions[0].1])
        await model.search()
        let after = try Data(contentsOf: file)
        check(model.jobs == [first, prior] && before == after && model.error != nil,
              "duplicate-wire-id", "Duplicate IDs in one response are rejected without changing the model or cache")

        provider.response = OutageFixture.page([first], status: "partial", failed: "unavailable", cursor: "fictional-next")
        await model.search()
        var staleReplay = prior
        staleReplay.stale = true
        provider.response = OutageFixture.page([staleReplay], total: 2)
        await model.search(more: true)
        let stillRejectsReview = await rejectsReview(model)
        check(model.jobs == [first, staleReplay] && model.page?.status == "partial"
            && model.canRetrySubmittedSearch && stillRejectsReview,
            "stale-same-posting", "A repeat of the same stale posting cannot prove complete coverage or unlock review")

        provider.response = OutageFixture.page([first, collisions[2].1], status: "partial",
            failed: "error", cursor: "fictional-next")
        await model.search()
        check(model.jobs == [first, staleReplay] && model.page?.jobs == [first],
              "partial-refresh-destination", "A partial refresh cannot replace retained evidence with a different destination")

        let refreshed = OutageFixture.job(602, source: OutageFixture.b, title: "Refreshed fictional role",
            checked: OutageFixture.current, url: prior.url + "?utm_source=fictional")
        provider.response = OutageFixture.page([refreshed], total: 2)
        await model.search(more: true)
        check(model.jobs == [first, refreshed] && model.page?.status == "complete",
              "same-canonical-posting", "A current observation with the same source and canonical destination replaces the stale row")
    }

    func missingRequestedSource() async throws {
        let jobs = [OutageFixture.job(651), OutageFixture.job(652, source: OutageFixture.b)]
        let provider = OutageProvider(OutageFixture.page(jobs))
        let (model, file) = store(provider, "missing-source")
        model.query = OutageFixture.query; await model.search()
        let before = try Data(contentsOf: file)
        provider.response = DiscoveryPage(ok: true, version: 1, generatedAt: OutageFixture.current,
            status: "partial", jobs: [], sources: [OutageFixture.source(OutageFixture.a, count: 0)],
            nextCursor: nil, totalMatches: 0, limited: false, notice: "Fictional incomplete envelope")
        await model.search()
        let after = try Data(contentsOf: file)
        check(model.jobs == jobs && before == after && model.canRetrySubmittedSearch
              && model.error == "The search response was incomplete. Previous results are still available.",
              "missing-source", "A missing explicitly requested source is rejected before replacing the prior result snapshot")
        observe(model, "missing-source")
    }

    func totalFailurePreservesSnapshot() async throws {
        for failure in ["transport", "all-unavailable"] {
            let jobs = [OutageFixture.job(701), OutageFixture.job(702, source: OutageFixture.b)]
            let provider = OutageProvider(OutageFixture.page(jobs))
            let (model, file) = store(provider, failure)
            model.query = OutageFixture.query; await model.search()
            let priorBytes = try Data(contentsOf: file)
            let priorHistory = model.searchHistory
            if failure == "transport" { provider.failure = URLError(.notConnectedToInternet) }
            else {
                provider.response = DiscoveryPage(ok: true, version: 1, generatedAt: OutageFixture.current,
                    status: "unavailable", jobs: [], sources: [OutageFixture.a, OutageFixture.b].map {
                        OutageFixture.source($0, status: "unavailable", count: 0, error: true)
                    }, nextCursor: nil, totalMatches: 0, limited: false, notice: "Fictional total outage")
            }
            await model.search()
            let saved = try Data(contentsOf: file)
            check(model.jobs == jobs && model.searchHistory == priorHistory && saved == priorBytes,
                  failure, "A total failure preserves the exact previous result snapshot and history")
            check(model.canRetrySubmittedSearch && model.error?.contains("Previous results") == true
                  || model.canRetrySubmittedSearch && model.error?.contains("previous results") == true,
                  failure, "A total failure explains that prior results remain and offers retry")
            observe(model, failure)
        }
    }

    func cvFirstRecovery() async {
        let a = OutageFixture.job(601), b = OutageFixture.job(602, source: OutageFixture.b)
        let provider = OutageProvider(OutageFixture.page([a, b]))
        var profile = PhoneApplicationProfile()
        profile.targetRoles = "Software Engineer"; profile.city = "Riyadh"; profile.country = "SA"
        let search = CVJobSearch(profile: profile, service: provider)
        await search.start()
        provider.response = OutageFixture.page([a], status: "partial", failed: "unavailable")
        await search.retry()
        check(Set(search.results.map(\.job.id)) == Set([a.id, b.id])
              && search.results.first { $0.job.id == b.id }?.job.stale == true && search.incomplete,
              "cv-first", "The existing CV-first flow keeps earlier Saudi rows and reports partial coverage")
        provider.response = OutageFixture.page([a, b])
        await search.retry()
        check(search.results.count == 2 && search.results.allSatisfy { !$0.job.stale } && !search.incomplete,
              "cv-first", "CV-first recovery refreshes the rows and clears incomplete coverage")
    }

    func run() async throws {
        await cvFirstRecovery()
        try await partialRefresh()
        await freshRowsWin()
        await changedQuery()
        await pagingRecovery()
        await terminalPageKeepsHistoricalRowsUnverified()
        try await postingIdentityCollisions()
        try await missingRequestedSource()
        try await totalFailurePreservesSnapshot()
    }
}

@main
private struct SourceOutageRecoveryCheck {
    @MainActor static func main() async {
        guard CommandLine.arguments.count == 2 else { print("Usage: source-outage-recovery-check OUTPUT_DIRECTORY"); exit(2) }
        let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: output.appendingPathComponent("workspaces"), withIntermediateDirectories: true)
            let suite = OutageSuite(output: output)
            try await suite.run()
            let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(suite.checks).write(to: output.appendingPathComponent("checks.json"), options: .atomic)
            try encoder.encode(suite.states).write(to: output.appendingPathComponent("states.json"), options: .atomic)
            let failed = suite.checks.filter { !$0.passed }.count
            print("RESULT checks=\(suite.checks.count) passed=\(suite.checks.count - failed) failed=\(failed)")
            exit(failed == 0 ? 0 : 1)
        } catch { print("HARNESS ERROR \(error)"); exit(2) }
    }
}
