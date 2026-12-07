import Foundation
import Darwin

// Fictional in-process providers only. The production matcher, merge and paging
// paths are compiled unchanged beside this check; no real client is constructed.
private enum FreshnessFixture {
    static let now = Date()
    static let checked = ISO8601DateFormatter().string(from: now.addingTimeInterval(-120))
    static let refreshed = ISO8601DateFormatter().string(from: now)
    static let published = ISO8601DateFormatter().string(from: now.addingTimeInterval(-3_600))
    static let a = "greenhouse:area08-a"
    static let b = "greenhouse:area08-b"

    static func job(_ number: Int, source: String = a, title: String = "Software Engineer",
                    published: String? = FreshnessFixture.published, checked: String = FreshnessFixture.checked, stale: Bool = false,
                    url: String? = nil, country: String = "SA", location: String = "Riyadh, Saudi Arabia",
                    id: String? = nil, provider: String = "greenhouse", autoApplySupported: Bool = false) -> DiscoveryJob {
        let board = String(source.split(separator: ":").last!)
        return DiscoveryJob(id: id ?? source + ":" + String(number), sourceId: source,
            sourceName: "Fictional shared employer name", provider: provider, title: title,
            company: "Fictional shared employer name",
            url: url ?? "https://boards.greenhouse.io/\(board)/jobs/\(number)",
            location: location, country: country, remote: false, summary: "Fictional lifecycle fixture",
            publishedAt: published, updatedAt: refreshed, checkedAt: checked, stale: stale,
            autoApplySupported: autoApplySupported)
    }

    static func source(_ id: String = a, status: String = "fresh", checked: String = FreshnessFixture.checked,
                       count: Int = 1, limited: Bool = false, error: Bool = false) -> DiscoverySourceStatus {
        DiscoverySourceStatus(id: id, name: "Fictional shared employer name", provider: "greenhouse",
            boardUrl: "https://boards.greenhouse.io/" + String(id.split(separator: ":").last!),
            status: status, checkedAt: checked, availableCount: count, matchedCount: count,
            limited: limited, error: error ? DiscoveryProviderIssue(code: "fictional_partial", message: "Fictional partial source") : nil)
    }

    static func page(_ jobs: [DiscoveryJob], cursor: String? = nil,
                     status: String = "complete", sources: [DiscoverySourceStatus]? = nil,
                     limited: Bool = false, total: Int? = nil) -> DiscoveryPage {
        let matched = total ?? jobs.count
        return DiscoveryPage(ok: true, version: 1, generatedAt: refreshed, status: status,
            jobs: jobs, sources: sources ?? [source(count: matched)], nextCursor: cursor,
            totalMatches: matched, limited: limited, notice: "Fictional local page")
    }

    static func directory(_ ids: [String]) -> DiscoveryCatalog {
        DiscoveryCatalog(ok: true, version: 1, defaultSources: ids,
            sources: ids.map { id in
                DiscoverySource(id: id, name: "Fictional shared employer name", provider: "greenhouse",
                    region: "global", board: String(id.split(separator: ":").last!),
                    boardUrl: "https://boards.greenhouse.io/" + String(id.split(separator: ":").last!),
                    employerCountry: "SA")
            },
            limits: DiscoveryLimits(maxSources: 4, pageSize: 50, maxJobsPerSource: 500),
            notice: "Fictional catalog")
    }
}

@MainActor
private final class FreshnessProvider: CareerDiscoveryServing {
    struct Call: Codable { let keywords: String; let sources: [String]; let cursor: String? }
    var sourceIDs = [FreshnessFixture.a]
    var calls: [Call] = []
    var catalogError: Error?
    var licensed: [DiscoveryJob]?
    var licensedError: Error?
    var licensedHandler: (() async throws -> [DiscoveryJob]?)?
    var handler: (DiscoveryQuery, String?) async throws -> DiscoveryPage
    init(_ jobs: [DiscoveryJob] = []) { handler = { _, _ in FreshnessFixture.page(jobs) } }
    func catalog() async throws -> DiscoveryCatalog {
        if let catalogError { throw catalogError }
        return FreshnessFixture.directory(sourceIDs)
    }
    func search(_ query: DiscoveryQuery, cursor: String?) async throws -> DiscoveryPage {
        calls.append(Call(keywords: query.keywords, sources: query.sources, cursor: cursor))
        return try await handler(query, cursor)
    }
    func saudiCVFeed(titles: [String]) async throws -> SaudiCVFeedPage? {
        if let licensedError { throw licensedError }
        let jobs: [DiscoveryJob]?
        if let licensedHandler { jobs = try await licensedHandler() } else { jobs = licensed }
        return jobs.map { SaudiCVFeedPage(ok: true, version: 1, status: "complete", jobs: $0, limited: false) }
    }
}

@MainActor
private final class FreshnessPageGate {
    private var entered = false
    private var listeners: [CheckedContinuation<Void, Never>] = []
    private var response: CheckedContinuation<DiscoveryPage, Error>?
    func wait() async throws -> DiscoveryPage {
        try await withCheckedThrowingContinuation { continuation in
            response = continuation; entered = true
            let waiting = listeners; listeners = []
            for listener in waiting { listener.resume() }
        }
    }
    func waitUntilEntered() async {
        if entered { return }
        await withCheckedContinuation { listeners.append($0) }
    }
    func finish(_ page: DiscoveryPage) {
        let pending = response; response = nil
        pending?.resume(returning: page)
    }
}

private struct FreshnessAssertion: Codable {
    let scenario: String
    let requirement: String
    let passed: Bool
}
private struct FreshnessState: Codable {
    let scenario: String
    let loading: Bool
    let incomplete: Bool
    let more: Bool
    let jobs: [DiscoveryJob]
    let calls: [FreshnessProvider.Call]
}
private struct FreshnessReceipt: Codable {
    let processID: Int32
    let checks: [FreshnessAssertion]
    let states: [FreshnessState]
}

@MainActor
private final class FreshnessSuite {
    var checks: [FreshnessAssertion] = []
    var states: [FreshnessState] = []
    func check(_ passed: Bool, _ scenario: String, _ requirement: String) {
        checks.append(FreshnessAssertion(scenario: scenario, requirement: requirement, passed: passed))
        print("\(passed ? "PASS" : "FAIL") [\(scenario)] \(requirement)")
    }
    func observe(_ search: CVJobSearch, _ service: FreshnessProvider, _ scenario: String) {
        states.append(FreshnessState(scenario: scenario, loading: search.isLoading,
            incomplete: search.incomplete, more: search.canLoadMore,
            jobs: search.results.map(\.job), calls: service.calls))
    }
    func make(_ service: FreshnessProvider,
              direct: @escaping @MainActor () async -> SaudiCVEmployerBoards.Snapshot = { .init() }) -> CVJobSearch {
        var profile = PhoneApplicationProfile()
        profile.targetRoles = "Software Engineer"; profile.city = "Riyadh"; profile.country = "SA"
        return CVJobSearch(profile: profile, service: service, includeSaudiBoards: true, directBoards: direct)
    }
    func row(_ search: CVJobSearch, _ id: String) -> DiscoveryJob? {
        search.results.first { $0.id == id }?.job
    }

    func refreshEvidence() async {
        let original = FreshnessFixture.job(1)
        let service = FreshnessProvider([original]); let search = make(service)
        await search.start()
        check(search.results.map(\.job) == [original], "refresh", "A real accepted Saudi row seeds the refresh")
        service.handler = { _, _ in throw URLError(.notConnectedToInternet) }
        await search.retry()
        let kept = row(search, original.id)
        check(kept?.stale == true && kept?.publishedAt == original.publishedAt
              && kept?.checkedAt == original.checkedAt && kept?.title == original.title,
              "failed-refresh", "A retained row becomes stale without replacing publication, check time or title")
        check(search.incomplete && !search.isLoading && search.results.count == 1,
              "failed-refresh", "Failure finishes with incomplete coverage and no invented row")
        observe(search, service, "failed-refresh")
        await search.retry()
        check(row(search, original.id)?.stale == true && search.results.count == 1,
              "second-failed-refresh", "A second failure keeps the earlier row as explicitly stale")
        observe(search, service, "second-failed-refresh")

        let current = FreshnessFixture.job(1, title: "Senior Software Engineer", checked: FreshnessFixture.refreshed)
        service.handler = { _, _ in FreshnessFixture.page([current]) }
        await search.retry()
        check(search.results.map(\.job) == [current] && !search.incomplete,
              "updated-observation", "The first current observation replaces retained same-URL evidence exactly once")
        observe(search, service, "updated-observation")
        service.handler = { _, _ in FreshnessFixture.page([]) }
        await search.retry()
        check(search.results.isEmpty && !search.incomplete && !search.canLoadMore,
              "empty-refresh", "A fully complete empty refresh retires unseen earlier rows")
        observe(search, service, "empty-refresh")
    }

    func directAndLicensed() async {
        let directJob = FreshnessFixture.job(20, source: "oracle:area08-direct",
            url: "https://area08.example.invalid/jobs/20", provider: "oracle")
        var direct = SaudiCVEmployerBoards.Snapshot(jobs: [directJob], incomplete: false)
        let service = FreshnessProvider(); let search = make(service, direct: { direct })
        await search.start()
        check(search.results.map(\.job) == [directJob], "direct-refresh", "The direct-board branch publishes its supplied Saudi row")
        direct = .init(incomplete: true)
        await search.retry()
        check(row(search, directJob.id)?.stale == true && search.incomplete
              && row(search, directJob.id)?.checkedAt == directJob.checkedAt,
              "direct-refresh", "An incomplete direct refresh preserves earlier evidence only as stale")
        observe(search, service, "direct-refresh")
        direct = .init()
        await search.retry()
        check(search.results.isEmpty && !search.incomplete,
              "direct-empty", "A complete refresh can retire an earlier direct-board row")

        let licensed = FreshnessFixture.job(30, source: "headcount:sa",
            url: "https://area08.example.invalid/licensed/30", id: "headcount:sa:30", provider: "headcount")
        let licensedService = FreshnessProvider(); licensedService.licensed = [licensed]
        let licensedSearch = make(licensedService)
        await licensedSearch.start()
        check(licensedSearch.results.map(\.job) == [licensed], "licensed-transience", "A current licensed fixture can be shown")
        licensedService.licensed = nil
        licensedService.licensedError = URLError(.notConnectedToInternet)
        await licensedSearch.retry()
        check(licensedSearch.results.isEmpty && licensedSearch.incomplete,
              "licensed-transience", "Licensed rows are not replayed after a failed refresh")
        observe(licensedSearch, licensedService, "licensed-transience")
    }

    func completePagination() async {
        let original = FreshnessFixture.job(40)
        let first = FreshnessFixture.job(41), second = FreshnessFixture.job(42), third = FreshnessFixture.job(43)
        let service = FreshnessProvider([original]); let search = make(service)
        await search.start()
        let gate = FreshnessPageGate()
        service.handler = { query, cursor in
            if query.keywords.isEmpty { return FreshnessFixture.page([]) }
            switch cursor {
            case nil: return FreshnessFixture.page([first], cursor: "page-1", total: 3)
            case "page-1": return try await gate.wait()
            case "page-2": return FreshnessFixture.page([third], total: 3)
            default: throw URLError(.badServerResponse)
            }
        }
        let refresh = Task { await search.retry() }
        await gate.waitUntilEntered()
        check(search.isLoading && row(search, original.id)?.stale == true && row(search, first.id)?.stale == false,
              "refresh-in-flight", "Earlier rows are stale while a current first page remains available")
        observe(search, service, "refresh-in-flight")
        gate.finish(FreshnessFixture.page([second], cursor: "page-2", total: 3))
        await refresh.value
        check(search.canLoadMore && row(search, original.id)?.stale == true,
              "pagination-pending", "Unseen earlier rows survive while another page is outstanding")
        observe(search, service, "pagination-pending")
        await search.loadMore()
        check(Set(search.results.map(\.id)) == Set([first.id, second.id, third.id])
              && !search.incomplete && !search.canLoadMore,
              "pagination-complete", "Only fully drained successful pagination retires unseen earlier rows")
        observe(search, service, "pagination-complete")
    }

    func incompletePagination() async {
        for failure in ["request-error", "source-limited", "source-error", "repeat-cursor", "cursor-cycle"] {
            let original = FreshnessFixture.job(50), current = FreshnessFixture.job(51)
            let service = FreshnessProvider([original]); let search = make(service)
            await search.start()
            service.handler = { query, cursor in
                if query.keywords.isEmpty { return FreshnessFixture.page([]) }
                if cursor == nil { return FreshnessFixture.page([current], cursor: "a") }
                if failure == "request-error" { throw URLError(.networkConnectionLost) }
                if failure == "source-limited" {
                    return FreshnessFixture.page([], sources: [FreshnessFixture.source(limited: true)], total: 1)
                }
                if failure == "source-error" {
                    return FreshnessFixture.page([], sources: [FreshnessFixture.source(error: true)], total: 1)
                }
                if failure == "repeat-cursor" { return FreshnessFixture.page([], cursor: "a", total: 1) }
                return FreshnessFixture.page([], cursor: cursor == "a" ? "b" : "a", total: 1)
            }
            await search.retry()
            if failure == "cursor-cycle" { await search.loadMore() }
            check(search.incomplete && row(search, original.id)?.stale == true
                  && row(search, current.id)?.stale == false,
                  failure, "Incomplete coverage keeps prior stale rows without invalidating a supplied current row")
            if failure == "repeat-cursor" || failure == "cursor-cycle" {
                check(!search.canLoadMore && service.calls.filter { $0.cursor != nil }.count <= 2,
                      failure, "Repeated or cyclic cursors terminate boundedly without claiming complete coverage")
            }
            observe(search, service, failure)
        }
    }

    func sourceFreshness() async {
        for weakened in ["stale", "unavailable", "stale-row"] {
            let firstA = FreshnessFixture.job(60), firstB = FreshnessFixture.job(61, source: FreshnessFixture.b)
            let service = FreshnessProvider(); service.sourceIDs = [FreshnessFixture.a, FreshnessFixture.b]
            service.handler = { query, cursor in
                if query.keywords.isEmpty {
                    return FreshnessFixture.page([], sources: [FreshnessFixture.source(count: 0), FreshnessFixture.source(FreshnessFixture.b, count: 0)])
                }
                if cursor == nil {
                    return FreshnessFixture.page([firstA, firstB], cursor: "later",
                        sources: [FreshnessFixture.source(), FreshnessFixture.source(FreshnessFixture.b)])
                }
                let repeatA = FreshnessFixture.job(60, title: "Senior Software Engineer",
                    checked: FreshnessFixture.refreshed, stale: weakened == "stale-row")
                return FreshnessFixture.page([repeatA], status: "partial",
                    sources: [FreshnessFixture.source(status: weakened == "stale-row" ? "fresh" : weakened),
                              FreshnessFixture.source(FreshnessFixture.b, status: "cached")], total: 2)
            }
            let search = make(service); await search.start()
            let kept = row(search, firstA.id)
            check(kept?.stale == true && kept?.title == firstA.title && kept?.checkedAt == firstA.checkedAt
                  && kept?.publishedAt == firstA.publishedAt,
                  "later-\(weakened)", "A weakened source or stale repeat changes only the earlier row freshness")
            check(row(search, firstB.id) == firstB && search.results.count == 2 && search.incomplete,
                  "later-\(weakened)", "A different same-named source stays current and no duplicate is appended")
            observe(search, service, "later-\(weakened)")
        }

        let first = FreshnessFixture.job(70), next = FreshnessFixture.job(71)
        let service = FreshnessProvider()
        service.handler = { query, cursor in
            if query.keywords.isEmpty { return FreshnessFixture.page([]) }
            return cursor == nil ? FreshnessFixture.page([first], cursor: "cached", total: 2)
                : FreshnessFixture.page([next], sources: [FreshnessFixture.source(status: "cached", count: 2)], total: 2)
        }
        let search = make(service); await search.start()
        check(Set(search.results.map(\.id)) == Set([first.id, next.id])
              && search.results.allSatisfy { !$0.job.stale && $0.job.checkedAt == FreshnessFixture.checked }
              && !search.incomplete,
              "fresh-to-cached", "A fresh-to-cached snapshot transition preserves the same source timestamp and current rows")
        observe(search, service, "fresh-to-cached")

        let partial = FreshnessProvider()
        partial.handler = { _, _ in
            FreshnessFixture.page([first], status: "partial",
                sources: [FreshnessFixture.source(error: true)], limited: true)
        }
        let partialSearch = make(partial); await partialSearch.start()
        check(row(partialSearch, first.id) == first && partialSearch.incomplete,
              "current-partial", "A source error can mean partial coverage while its validated current row remains current")
    }

    func identities() async {
        let first = FreshnessFixture.job(80)
        let duplicate = FreshnessFixture.job(81,
            url: first.url + "/?utm_source=fictional#section", id: FreshnessFixture.a + ":tracking-alias")
        let distinct = FreshnessFixture.job(82)
        let service = FreshnessProvider([first, duplicate, distinct]); let search = make(service)
        await search.start()
        check(Set(search.results.map(\.id)) == Set([first.id, distinct.id]),
              "url-identity", "Tracking variants collapse while distinct postings with the same display text stay separate")
        observe(search, service, "url-identity")

        let conflictService = FreshnessProvider()
        conflictService.handler = { query, cursor in
            if query.keywords.isEmpty { return FreshnessFixture.page([]) }
            return cursor == nil ? FreshnessFixture.page([first], cursor: "conflict")
                : FreshnessFixture.page([FreshnessFixture.job(999, id: first.id)])
        }
        let conflict = make(conflictService); await conflict.start()
        check(conflict.results.map(\.job) == [first] && conflict.incomplete,
              "conflicting-row-id", "A repeated row id with another URL cannot create duplicate row identity or replace current evidence")
        observe(conflict, conflictService, "conflicting-row-id")

        let sharedCursor = FreshnessProvider()
        sharedCursor.handler = { query, cursor in
            let job = cursor == nil ? (query.keywords.isEmpty ? distinct : first)
                : FreshnessFixture.job(query.keywords.isEmpty ? 84 : 83)
            return FreshnessFixture.page([job], cursor: cursor == nil ? "shared-token" : nil, total: 2)
        }
        let shared = make(sharedCursor); await shared.start()
        check(Set(shared.results.map(\.id)) == Set([first.id, distinct.id, FreshnessFixture.job(83).id, FreshnessFixture.job(84).id]) && !shared.incomplete
              && sharedCursor.calls.filter { $0.cursor == "shared-token" }.count == 2,
              "query-scoped-cursors", "Different role queries can independently use the same opaque cursor")
        observe(shared, sharedCursor, "query-scoped-cursors")
    }

    func independentURLProvenance() async {
        let first = FreshnessFixture.job(180, autoApplySupported: true)
        let second = FreshnessFixture.job(181, source: FreshnessFixture.b, url: first.url + "?utm_source=fixture")
        let licensed = FreshnessFixture.job(182, source: "headcount:sa", url: first.url, provider: "headcount")
        let boards = [FreshnessFixture.source(), FreshnessFixture.source(FreshnessFixture.b)]
        for hostedOrder in [[first, second], [second, first]] {
            let provider = FreshnessProvider()
            provider.sourceIDs = [FreshnessFixture.a, FreshnessFixture.b]
            provider.handler = { _, _ in FreshnessFixture.page([hostedOrder[0]], sources: boards) }
            let search = make(provider)
            await search.start()
            provider.handler = { _, _ in FreshnessFixture.page([hostedOrder[1]], status: "partial", sources: boards, limited: true) }
            await search.retry()
            let previous = search.results.first { $0.id == hostedOrder[0].id }?.job
            let current = search.results.first { $0.id == hostedOrder[1].id }?.job
            check(search.results.count == 2 && previous?.id == hostedOrder[0].id && previous?.stale == true
                    && previous?.autoApplySupported == hostedOrder[0].autoApplySupported && current == hostedOrder[1],
                  "cross-board-url", "An identical URL on another board cannot take over the earlier row or its eligibility")
        }
        for licensedFirst in [false, true] {
            let provider = FreshnessProvider()
            let gate = FreshnessPageGate()
            provider.handler = { query, _ in
                if query.keywords.isEmpty { return FreshnessFixture.page([]) }
                return licensedFirst ? try await gate.wait() : FreshnessFixture.page([first])
            }
            provider.licensedHandler = {
                if !licensedFirst { _ = try await gate.wait() }
                return [licensed]
            }
            let search = make(provider)
            let task = Task { await search.start() }
            await gate.waitUntilEntered()
            let firstID = (licensedFirst ? licensed : first).id
            for _ in 0..<500 {
                if search.results.contains(where: { $0.job.id == firstID }) { break }
                try? await Task.sleep(nanoseconds: 1_000_000)
            }
            check(search.results.contains(where: { $0.job.id == firstID }), "licensed-colliding-url", "Fixture observes the requested arrival order")
            gate.finish(FreshnessFixture.page([first])); await task.value
            check(Set(search.results.map(\.job.id)) == Set([first.id, licensed.id])
                    && search.results.contains(where: { $0.id == first.id && $0.job == first })
                    && search.results.contains(where: { $0.id == licensed.id && $0.job == licensed }),
                  "licensed-colliding-url", "Licensed and cacheable observations keep their own source and eligibility in either arrival order")
            provider.licensedHandler = nil
            provider.licensedError = URLError(.networkConnectionLost)
            provider.handler = { _, _ in throw URLError(.networkConnectionLost) }
            await search.retry()
            check(search.results.map(\.id) == [first.id] && search.results.first?.job.id == first.id && search.results.first?.job.stale == true,
                  "licensed-colliding-url", "A failed refresh keeps only the earlier cacheable observation, with no licensed replay")
        }
    }

    func retirementCoverage() async {
        for gap in ["missing-requested-source", "unaccounted-total"] {
            let originalA = FreshnessFixture.job(90)
            let originalB = FreshnessFixture.job(91, source: FreshnessFixture.b)
            let originals = gap == "missing-requested-source" ? [originalA, originalB] : [originalA]
            let service = FreshnessProvider()
            service.sourceIDs = gap == "missing-requested-source"
                ? [FreshnessFixture.a, FreshnessFixture.b] : [FreshnessFixture.a]
            service.handler = { _, _ in
                FreshnessFixture.page(originals,
                    sources: service.sourceIDs.map { FreshnessFixture.source($0) })
            }
            let search = make(service); await search.start()
            let previousCalls = service.calls.count
            let current = FreshnessFixture.job(92)
            service.handler = { _, _ in
                gap == "missing-requested-source"
                    ? FreshnessFixture.page([], sources: [FreshnessFixture.source(count: 0)])
                    : FreshnessFixture.page([current], total: 2)
            }
            await search.retry()
            let priorEvidenceKept = originals.allSatisfy { original in
                guard let kept = self.row(search, original.id) else { return false }
                return kept.stale && kept.checkedAt == original.checkedAt
                    && kept.publishedAt == original.publishedAt && kept.title == original.title
            }
            let exactSourcesRequested = service.calls.dropFirst(previousCalls)
                .contains { Set($0.sources) == Set(service.sourceIDs) }
            check(search.incomplete && !search.canLoadMore && priorEvidenceKept && exactSourcesRequested,
                  gap, "A terminal page cannot retire earlier evidence without complete requested-source and raw-row coverage")
            if gap == "unaccounted-total" {
                check(row(search, current.id) == current && search.results.count == 2,
                      gap, "A valid supplied current row stays visible beside the retained stale evidence")
            }
            observe(search, service, gap)
        }

        let original = FreshnessFixture.job(93), current = FreshnessFixture.job(94)
        let service = FreshnessProvider([original]); let search = make(service)
        await search.start()
        let raw = [
            current,
            FreshnessFixture.job(95, country: "AE", location: "Dubai, UAE"),
            FreshnessFixture.job(96, published: ISO8601DateFormatter().string(from: FreshnessFixture.now.addingTimeInterval(-40 * 86_400))),
            FreshnessFixture.job(97, title: "Registered Nurse")
        ]
        service.handler = { _, _ in FreshnessFixture.page(raw) }
        await search.retry()
        check(search.results.map(\.job) == [current] && !search.incomplete && !search.canLoadMore,
              "raw-row-coverage", "Complete coverage counts raw provider ids even when Saudi, date and relevance filters reject most rows")
        observe(search, service, "raw-row-coverage")
    }

    func fallbackCoverage() async {
        let old = (100..<120).map { FreshnessFixture.job($0) }
        let fresh = FreshnessFixture.job(120)
        let service = FreshnessProvider(old); let search = make(service)
        await search.start()
        let previousCalls = service.calls.count
        service.handler = { query, _ in FreshnessFixture.page(query.keywords.isEmpty ? [fresh] : []) }
        await search.retry()
        let refreshedCalls = Array(service.calls.dropFirst(previousCalls))
        check(refreshedCalls.contains { $0.keywords.isEmpty } && search.results.map(\.job) == [fresh],
              "stale-threshold", "Twenty stale old matches cannot suppress the refreshed broad query")
        observe(search, service, "stale-threshold")
    }

    func datesAndEligibility() async {
        let fixed = CareerFeed.parsedDate("2026-12-06T12:00:00+03:00")!
        let cases: [(String, String?, Bool)] = [
            ("Riyadh first day", "2026-11-07T00:00:00+03:00", true),
            ("same first instant in UTC", "2026-11-06T21:00:00Z", true),
            ("one second before window", "2026-11-06T20:59:59Z", false),
            ("date-only first day", "2026-11-07", true),
            ("date-only expired", "2026-11-06", false),
            ("future second", "2026-12-06T09:00:01Z", false),
            ("missing publication", nil, false),
            ("malformed calendar date", "2026-11-31", false)
        ]
        for (name, published, expected) in cases {
            let job = FreshnessFixture.job(200, published: published)
            check(CVJobSearch.recentlyPosted(job, now: fixed) == expected,
                  "publication-window", name + " uses only the exact publication value")
        }
        let stale = FreshnessFixture.job(201, published: "2026-12-06", stale: true)
        check(!CVJobSearch.recentlyPosted(stale, now: fixed),
              "publication-window", "A recent publication date does not turn a stale observation current")

        let valid = FreshnessFixture.job(210)
        let jobs = [
            valid,
            FreshnessFixture.job(211, country: "AE", location: "Dubai, UAE"),
            FreshnessFixture.job(212, published: ISO8601DateFormatter().string(from: FreshnessFixture.now.addingTimeInterval(-40 * 86_400))),
            FreshnessFixture.job(213, published: ISO8601DateFormatter().string(from: FreshnessFixture.now.addingTimeInterval(86_400))),
            FreshnessFixture.job(214, published: nil),
            FreshnessFixture.job(215, title: "Registered Nurse"),
            FreshnessFixture.job(216, stale: true)
        ]
        let service = FreshnessProvider(jobs); let search = make(service)
        await search.start()
        check(search.results.map(\.job) == [valid],
              "saudi-relevance", "The actual matcher keeps only recent, current, relevant Saudi rows and does not use update time as publication")
        observe(search, service, "saudi-relevance")
    }

    func run() async {
        await refreshEvidence()
        await directAndLicensed()
        await completePagination()
        await incompletePagination()
        await sourceFreshness()
        await identities()
        await independentURLProvenance()
        await retirementCoverage()
        await fallbackCoverage()
        await datesAndEligibility()
    }
}

@main
private struct CVSearchFreshnessCheck {
    @MainActor static func main() async {
        guard CommandLine.arguments.count == 2 else {
            print("Usage: cv-search-freshness-check OUTPUT_JSON"); exit(2)
        }
        let suite = FreshnessSuite()
        await suite.run()
        let receipt = FreshnessReceipt(processID: getpid(), checks: suite.checks, states: suite.states)
        do {
            let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(receipt).write(to: URL(fileURLWithPath: CommandLine.arguments[1]), options: .atomic)
        } catch { print("HARNESS ERROR could not save receipt: \(error)"); exit(2) }
        let failed = suite.checks.filter { !$0.passed }.count
        print("RESULT assertions=\(suite.checks.count) passed=\(suite.checks.count - failed) failed=\(failed) scenarios=\(Set(suite.checks.map(\.scenario)).count)")
        exit(failed == 0 ? 0 : 1)
    }
}
