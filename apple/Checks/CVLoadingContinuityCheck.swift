import Foundation
import Darwin

// Fictional, in-memory services only. No provider transport or private CV is used.
@MainActor
private final class LoadingGate<Value> {
    private var continuation: CheckedContinuation<Value, Error>?
    private(set) var entered = false
    func wait() async throws -> Value {
        try await withCheckedThrowingContinuation { continuation = $0; entered = true }
    }
    func finish(_ value: Value) { continuation?.resume(returning: value); continuation = nil }
}

@MainActor
private final class LoadingService: CareerDiscoveryServing {
    static let source = DiscoverySource(id: "lever:global:fictional-loading",
        name: "Fictional Loading Employer", provider: "lever", region: "global",
        board: "fictional-loading", boardUrl: "https://jobs.lever.co/fictional-loading", employerCountry: "SA")
    var searchHandler: (DiscoveryQuery, String?) async throws -> DiscoveryPage = { _, _ in page([]) }
    var feedHandler: () async throws -> SaudiCVFeedPage? = { nil }
    var requests: [(String, String?)] = []
    func catalog() async throws -> DiscoveryCatalog {
        DiscoveryCatalog(ok: true, version: 1, defaultSources: [Self.source.id], sources: [Self.source],
            limits: DiscoveryLimits(maxSources: 4, pageSize: 50, maxJobsPerSource: 500), notice: "Fictional offline directory")
    }
    func search(_ query: DiscoveryQuery, cursor: String?) async throws -> DiscoveryPage {
        requests.append((query.keywords, cursor))
        return try await searchHandler(query, cursor)
    }
    func saudiCVFeed(titles: [String]) async throws -> SaudiCVFeedPage? { try await feedHandler() }
}

@MainActor
private func job(_ suffix: String, licensed: Bool = false, summary: String = "Fictional original posting",
                 age: TimeInterval = 3_600, stale: Bool = false, urlSuffix: String? = nil,
                 location: String = "Riyadh, Saudi Arabia", country: String = "SA") -> DiscoveryJob {
    let source = LoadingService.source
    let stamp = ISO8601DateFormatter().string(from: Date())
    return DiscoveryJob(id: licensed ? "headcount:sa:" + suffix : source.id + ":" + suffix,
        sourceId: licensed ? "headcount:sa" : source.id,
        sourceName: licensed ? "Headcount Labs" : source.name, provider: licensed ? "headcount" : "lever",
        title: "Software Engineer", company: "Fictional Loading Employer",
        url: licensed ? "https://jobs.example.invalid/" + (urlSuffix ?? suffix)
            : source.boardUrl + "/" + (urlSuffix ?? suffix),
        location: location, country: country, remote: false, summary: summary,
        publishedAt: ISO8601DateFormatter().string(from: Date().addingTimeInterval(-age)),
        updatedAt: nil, checkedAt: stamp, stale: stale, autoApplySupported: false)
}

@MainActor
private func page(_ jobs: [DiscoveryJob], cursor: String? = nil, partial: Bool = false,
                  limited: Bool = false, sourceStatus: String = "fresh", total: Int? = nil) -> DiscoveryPage {
    let source = LoadingService.source
    let stamp = ISO8601DateFormatter().string(from: Date())
    return DiscoveryPage(ok: true, version: 1, generatedAt: stamp,
        status: partial ? "partial" : "complete", jobs: jobs,
        sources: [DiscoverySourceStatus(id: source.id, name: source.name, provider: source.provider,
            boardUrl: source.boardUrl, status: sourceStatus, checkedAt: stamp, availableCount: jobs.count,
            matchedCount: jobs.count, limited: limited,
            error: sourceStatus == "unavailable" ? DiscoveryProviderIssue(code: "fixture", message: "Fictional source error") : nil)],
        nextCursor: cursor, totalMatches: total ?? jobs.count,
        limited: limited, notice: "Fictional offline page")
}

@MainActor
private func feed(_ jobs: [DiscoveryJob], limited: Bool = false) -> SaudiCVFeedPage {
    SaudiCVFeedPage(ok: true, version: 1, status: limited ? "partial" : "complete", jobs: jobs, limited: limited)
}

@MainActor
private final class LoadingChecks {
    private(set) var assertions = 0
    private(set) var failures = 0
    private let origin = DispatchTime.now().uptimeNanoseconds
    private func milliseconds(since tick: UInt64) -> Double {
        Double(DispatchTime.now().uptimeNanoseconds - tick) / 1_000_000
    }
    func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        assertions += 1
        if condition() { print("PASS " + message) }
        else { failures += 1; print("FAIL " + message) }
    }
    func waitUntil(_ condition: () -> Bool) async throws {
        let began = DispatchTime.now().uptimeNanoseconds
        while !condition() {
            if milliseconds(since: began) > 5_000 { throw DiscoveryFailure(message: "Fixture gate did not open within 5 seconds") }
            try await Task.sleep(nanoseconds: 1_000_000)
        }
    }
    func held(_ label: String, _ operation: () -> Void) async throws {
        let began = DispatchTime.now().uptimeNanoseconds
        try await Task.sleep(nanoseconds: 250_000_000)
        operation()
        print(String(format: "TIMING %@ controlled_hold_ms=%.3f", label, milliseconds(since: began)))
    }
    func search(_ service: LoadingService) -> CVJobSearch {
        var profile = PhoneApplicationProfile()
        profile.headline = "Software Engineer"; profile.city = "Riyadh"; profile.country = "SA"
        return CVJobSearch(profile: profile, service: service)
    }
    func previous(_ result: CVJobSearch.Result) -> Bool {
        result.job.stale
    }
    func unique(_ search: CVJobSearch) -> Bool {
        Set(search.results.map(\.id)).count == search.results.count &&
        Set(search.results.map(\.job.id)).count == search.results.count &&
        Set(search.results.map { MobileApplicationPolicy.jobIdentity($0.job.url) }).count == search.results.count
    }

    func slowFirstPageAndFanout() async throws {
        let service = LoadingService(), gate = LoadingGate<DiscoveryPage>()
        let hosted = job("first-hosted"), licensed = job("first-licensed", licensed: true)
        service.searchHandler = { query, _ in query.keywords.isEmpty ? page([]) : try await gate.wait() }
        service.feedHandler = { feed([licensed]) }
        let subject = search(service), began = DispatchTime.now().uptimeNanoseconds
        let task = Task { await subject.start() }
        try await waitUntil { gate.entered && subject.results.contains { $0.job.id == licensed.id } }
        print(String(format: "TIMING fanout_first_accepted_row_ms=%.3f", milliseconds(since: began)))
        try await held("slow_first_page") {
            self.check(subject.isLoading, "slow first page keeps loading state")
            self.check(subject.results.map(\.job.id) == [licensed.id], "a completed source publishes rows while another first page waits")
            self.check(!self.previous(subject.results[0]), "newly observed rows are current during first-page loading")
        }
        gate.finish(page([hosted])); await task.value
        check(Set(subject.results.map(\.job.id)) == Set([hosted.id, licensed.id]) && !subject.isLoading,
              "fan-out retains both accepted sources when the slow first page finishes")
    }

    func partialPageBeforeRecovery() async throws {
        let service = LoadingService(), gate = LoadingGate<DiscoveryPage>()
        let first = job("partial-first")
        var attempts = 0
        service.searchHandler = { query, _ in
            if query.keywords.isEmpty { return page([]) }
            attempts += 1
            return attempts == 1 ? page([first], partial: true) : try await gate.wait()
        }
        let subject = search(service), task = Task { await subject.start() }
        try await waitUntil { gate.entered }
        try await held("automatic_source_recovery") {
            self.check(subject.isLoading && subject.results.contains { $0.job.id == first.id },
                       "accepted partial-page rows are visible before a slow automatic recovery finishes")
        }
        gate.finish(page([first])); await task.value
        check(subject.results.count == 1 && unique(subject) && !subject.incomplete,
              "successful automatic recovery does not duplicate the partial page or leave false partial coverage")
        attempts = 0
        service.searchHandler = { query, _ in
            if query.keywords.isEmpty { return page([]) }
            attempts += 1
            return attempts == 1 ? page([first], partial: true) : page([])
        }
        await subject.retry()
        check(subject.results.count == 1 && previous(subject.results[0]) && subject.incomplete,
              "a recovery response omitting a displayed partial row keeps that row previous instead of fresh")
    }

    func slowNextPage() async throws {
        let service = LoadingService(), gate = LoadingGate<DiscoveryPage>()
        let first = job("page-one"), second = job("page-two"), third = job("page-three")
        service.searchHandler = { query, cursor in
            if query.keywords.isEmpty { return page([]) }
            if cursor == "page-3" { return try await gate.wait() }
            if cursor == "page-2" { return page([second], cursor: "page-3", total: 3) }
            return page([first], cursor: "page-2", total: 3)
        }
        let subject = search(service)
        await subject.start()
        check(subject.results.count == 2 && subject.canLoadMore, "initial search and prefetch leave a continuation available")
        let before = subject.results.map(\.id), selected = subject.results[0]
        let task = Task { await subject.loadMore() }
        try await waitUntil { gate.entered }
        try await held("slow_next_page") {
            self.check(subject.isLoading && !subject.canLoadMore && cvPaginationTriggerIsMounted(subject),
                       "production SwiftUI pagination condition keeps its task owner present while cursors are in flight")
            self.check(subject.results.map(\.id) == before, "slow next page preserves every visible row identity")
            self.check(subject.results.contains { $0.id == selected.id && $0.job == selected.job },
                       "selected job data remains readable while the next page waits")
        }
        task.cancel()
        gate.finish(page([first, third], total: 3)); await task.value
        check(subject.results.map(\.id) == before && subject.canLoadMore && !subject.isLoading,
              "cancelled page task preserves rows and restores its cursor for returning from detail")
        service.searchHandler = { _, cursor in page(cursor == "page-3" ? [first, third] : [], total: 3) }
        await subject.loadMore()
        check(subject.results.count == 3 && unique(subject), "overlapping next page adds one job without duplicate URL or row ID")
        check(subject.results.contains { $0.id == selected.id && $0.job == selected.job },
              "an overlapping page keeps the selected job identity")
    }

    func retryWithSourceFailure() async throws {
        let service = LoadingService()
        let hosted = job("retry-hosted"), licensed = job("retry-licensed", licensed: true)
        service.searchHandler = { query, _ in page(query.keywords.isEmpty ? [] : [hosted]) }
        service.feedHandler = { feed([licensed]) }
        let subject = search(service)
        await subject.start()
        let selectedID = subject.results.first { $0.job.id == hosted.id }!.id
        let gate = LoadingGate<DiscoveryPage>()
        service.searchHandler = { query, _ in query.keywords.isEmpty ? page([]) : try await gate.wait() }
        service.feedHandler = { throw URLError(.cannotConnectToHost) }
        let task = Task { await subject.retry() }
        try await waitUntil { gate.entered }
        try await held("retry_after_one_source_error") {
            self.check(subject.results.map(\.id) == [selectedID], "retry keeps the cacheable row mounted and drops earlier licensed rows")
            self.check(subject.results.allSatisfy(self.previous), "retained retry rows are explicitly previous until refreshed")
        }
        let replacement = job("retry-hosted", summary: "Fictional refreshed posting", urlSuffix: "revised-hosted")
        gate.finish(page([replacement])); await task.value
        check(subject.incomplete && unique(subject), "one source failure remains partial without duplicating refreshed rows")
        check(subject.results.first.map { $0.job == replacement && !previous($0) && $0.id == selectedID } == true,
              "a refreshed cacheable listing updates URL and payload while preserving row identity")

        let changedID = job("changed-provider-id", summary: "Fictional refreshed ID", urlSuffix: "revised-hosted")
        service.searchHandler = { query, _ in page(query.keywords.isEmpty ? [] : [changedID]) }
        service.feedHandler = { feed([]) }
        await subject.retry()
        check(subject.results.first.map { $0.id == selectedID && $0.job == changedID && !previous($0) } == true
              && unique(subject) && !subject.incomplete,
              "same canonical URL preserves the cacheable row when its provider ID changes")
        check(!subject.results.contains(where: { $0.job.provider == "headcount" }),
              "fresh empty licensed response cannot restore previous licensed payloads")
    }

    func weakenedPageAndStrictAcceptance() async throws {
        let service = LoadingService()
        let accepted = job("weakened")
        let foreign = job("foreign", location: "Dubai, UAE", country: "AE")
        let old = job("old", age: 40 * 86_400)
        var stale = accepted; stale.stale = true
        service.searchHandler = { query, cursor in
            if query.keywords.isEmpty { return page([]) }
            if cursor != nil { return page([stale], partial: true, limited: true, sourceStatus: "stale") }
            return page([accepted, foreign, old], cursor: "weakened-next")
        }
        let subject = search(service)
        await subject.start()
        check(subject.results.count == 1 && subject.results[0].job.id == accepted.id && unique(subject),
              "foreign and old rows remain excluded while a previously accepted row is retained")
        check(previous(subject.results[0]) && subject.incomplete,
              "later source weakening downgrades an earlier visible row")
        check(DiscoveryPresentation.detailFreshnessKey(stale: subject.results[0].job.stale,
              restored: previous(subject.results[0]), provider: subject.results[0].job.provider) == "Earlier result · confirm the posting is still open",
              "retained previous evidence reaches the detail freshness presenter")
    }

    func feedAvailabilityAndIdentity() async throws {
        let service = LoadingService()
        let licensedA = job("licensed-a", licensed: true), licensedB = job("licensed-b", licensed: true)
        service.feedHandler = { feed([licensedA, licensedB]) }
        let subject = search(service)
        await subject.start()
        check(subject.results.count == 2, "licensed payloads appear during the search that fetched them")
        service.feedHandler = { nil }
        await subject.retry()
        check(subject.results.isEmpty && !subject.incomplete, "an unconfigured optional feed does not replay a previous licensed result")
        let refreshed = job("licensed-b", licensed: true, summary: "Fictional limited refresh")
        service.feedHandler = { feed([refreshed], limited: true) }
        await subject.retry()
        check(subject.results.map(\.job) == [refreshed] && subject.incomplete,
              "limited licensed refresh shows only rows observed in this attempt")

        for reentered in [false, true] {
            let gate = LoadingGate<DiscoveryPage>()
            service.searchHandler = { _, _ in try await gate.wait() }
            let task = Task { await subject.retry() }
            try await waitUntil { gate.entered && subject.results.count == 1 }
            let requests = service.requests.count
            task.cancel()
            if reentered { await subject.start() }
            gate.finish(page([])); await task.value
            check(subject.results.isEmpty, "cancelling the search discards its transient licensed payload")
            let action = reentered ? "re-entering during cancellation" : "cancelling without re-entering"
            check(!subject.isLoading && subject.incomplete && service.requests.count == requests,
                  "\(action) leaves a retry state without a completed zero or a duplicate search")
        }

        let first = job("identity-a"), second = job("identity-b")
        service.feedHandler = { nil }
        service.searchHandler = { query, _ in page(query.keywords.isEmpty ? [] : [first, second]) }
        await subject.retry()
        guard let originalID = subject.results.first(where: { $0.job.id == first.id })?.id else {
            check(false, "initial cacheable row exists"); return
        }
        let reconciled = job("identity-a", summary: "Fictional reconciled URL", urlSuffix: "identity-b")
        service.searchHandler = { query, _ in page(query.keywords.isEmpty ? [] : [reconciled]) }
        await subject.retry()
        check(subject.results.count == 1 && subject.results[0].id == originalID && subject.results[0].job == reconciled
              && !previous(subject.results[0]) && unique(subject) && !subject.incomplete,
              "one incoming ID and URL reconcile two earlier cacheable rows into one stable current row")
        let renamed = job("identity-renamed", urlSuffix: "identity-b")
        service.searchHandler = { query, _ in page(query.keywords.isEmpty ? [] : [renamed]) }
        await subject.retry()
        let reused = job("identity-a", urlSuffix: "identity-reused")
        service.searchHandler = { query, _ in page(query.keywords.isEmpty ? [] : [renamed, reused]) }
        await subject.retry()
        check(subject.results.count == 2 && unique(subject) &&
              subject.results.first { $0.job.id == renamed.id }?.id == originalID &&
              subject.results.first { $0.job.id == reused.id }?.id != originalID,
              "reusing an old provider ID cannot overwrite a different row that kept that stable key")
    }

    func run() async throws {
        try await slowFirstPageAndFanout()
        try await partialPageBeforeRecovery()
        try await slowNextPage()
        try await retryWithSourceFailure()
        try await weakenedPageAndStrictAcceptance()
        try await feedAvailabilityAndIdentity()
        print(String(format: "TIMING total_fixture_ms=%.3f", milliseconds(since: origin)))
        print("CV loading continuity: \(assertions - failures)/\(assertions) assertions passed; \(failures) failed; 6 scenarios")
        print("SCOPE real CVJobSearch with fictional gated service; host state evidence only; no simulator, live latency, scroll pixels or navigation-tap claim")
    }
}

@main
private struct CVLoadingContinuityCheck {
    @MainActor static func main() async {
        let suite = LoadingChecks()
        do { try await suite.run() }
        catch { print("ERROR \(error)"); exit(2) }
        exit(suite.failures == 0 ? 0 : 1)
    }
}
