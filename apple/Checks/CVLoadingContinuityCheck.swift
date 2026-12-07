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
    var feedHandler: () async throws -> SaudiCVFeedPage? = { nil }
    private(set) var feedRequests = 0
    private(set) var employerBoardRequests = 0

    func catalog() async throws -> DiscoveryCatalog {
        employerBoardRequests += 1
        throw DiscoveryFailure(message: "Unexpected employer-board catalog request")
    }

    func search(_ query: DiscoveryQuery, cursor: String?) async throws -> DiscoveryPage {
        employerBoardRequests += 1
        throw DiscoveryFailure(message: "Unexpected employer-board search")
    }

    func saudiCVFeed(titles: [String]) async throws -> SaudiCVFeedPage? {
        feedRequests += 1
        return try await feedHandler()
    }
}

@MainActor
private func job(_ suffix: String, licensed: Bool = true, summary: String = "Fictional original posting",
                 age: TimeInterval = 3_600, stale: Bool = false, urlSuffix: String? = nil,
                 location: String = "Riyadh, Saudi Arabia", country: String = "SA") -> DiscoveryJob {
    let source = licensed ? "headcount:sa" : "lever:global:fictional-loading"
    let stamp = ISO8601DateFormatter().string(from: Date())
    return DiscoveryJob(id: source + ":" + suffix, sourceId: source,
        sourceName: licensed ? "Headcount Labs" : "Fictional Loading Employer",
        provider: licensed ? "headcount" : "lever",
        title: "Software Engineer", company: "Fictional Loading Employer",
        url: "https://jobs.example.invalid/" + (urlSuffix ?? suffix),
        location: location, country: country, remote: false, summary: summary,
        publishedAt: ISO8601DateFormatter().string(from: Date().addingTimeInterval(-age)),
        updatedAt: nil, checkedAt: stamp, stale: stale, autoApplySupported: false)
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
    func unique(_ search: CVJobSearch) -> Bool {
        Set(search.results.map(\.id)).count == search.results.count &&
        Set(search.results.map(\.job.id)).count == search.results.count &&
        Set(search.results.map { MobileApplicationPolicy.jobIdentity($0.job.url) }).count == search.results.count
    }

    func slowFirstPage() async throws {
        let service = LoadingService(), gate = LoadingGate<SaudiCVFeedPage>()
        let licensed = job("first-licensed")
        service.feedHandler = { try await gate.wait() }
        let subject = search(service)
        let task = Task { await subject.start() }
        try await waitUntil { gate.entered }
        try await held("slow_licensed_feed") {
            self.check(subject.isLoading && cvPaginationTriggerIsMounted(subject),
                       "the in-flight licensed feed keeps the loading state mounted")
            self.check(subject.results.isEmpty && !subject.canLoadMore,
                       "no rows or continuation appear before the licensed feed completes")
        }
        await subject.start()
        await subject.retry()
        check(service.feedRequests == 1 && service.employerBoardRequests == 0,
              "re-entry during loading uses the single licensed request")
        gate.finish(feed([licensed])); await task.value
        check(subject.results.map(\.job) == [licensed] && subject.results.first?.job.stale == false && !subject.isLoading,
              "the accepted posting appears as current when the licensed request completes")
    }

    func partialFeedBeforeRecovery() async throws {
        let service = LoadingService(), gate = LoadingGate<SaudiCVFeedPage>()
        let first = job("partial-first")
        service.feedHandler = { feed([first], limited: true) }
        let subject = search(service)
        await subject.start()
        check(subject.results.map(\.job) == [first] && subject.incomplete,
              "the limited feed shows the accepted posting with incomplete coverage")
        check(service.feedRequests == 1, "the limited feed does not trigger an automatic second request")

        service.feedHandler = { try await gate.wait() }
        let task = Task { await subject.retry() }
        try await waitUntil { gate.entered }
        try await held("licensed_recovery") {
            self.check(subject.isLoading && subject.results.isEmpty,
                       "retry keeps loading visible and retires the previous licensed payload")
        }
        gate.finish(feed([first])); await task.value
        check(subject.results.map(\.job) == [first] && unique(subject) && !subject.incomplete,
              "successful retry restores the freshly observed posting once and clears partial coverage")
    }

    func overlappingRowsWithoutPagination() async throws {
        let service = LoadingService()
        let first = job("first"), second = job("second"), overlapping = job("duplicate", urlSuffix: "first")
        service.feedHandler = { feed([first, second, overlapping]) }
        let subject = search(service)
        await subject.start()
        check(Set(subject.results.map(\.job.url)) == Set([first.url, second.url]) && unique(subject),
              "overlapping licensed postings leave one row per destination")
        let before = subject.results.map(\.id)
        let selected = subject.results.first
        await subject.loadMore()
        check(!subject.canLoadMore && !cvPaginationTriggerIsMounted(subject) && service.feedRequests == 1,
              "a completed licensed feed exposes no continuation or pagination request")
        check(subject.results.map(\.id) == before && subject.results.first?.job == selected?.job,
              "an unavailable continuation preserves result order and selected posting data")
    }

    func retryWithSourceFailure() async throws {
        let service = LoadingService(), gate = LoadingGate<SaudiCVFeedPage>()
        let earlier = job("retry-licensed")
        service.feedHandler = { feed([earlier]) }
        let subject = search(service)
        await subject.start()
        service.feedHandler = { throw URLError(.cannotConnectToHost) }
        await subject.retry()
        check(subject.results.isEmpty && subject.incomplete && !subject.isLoading,
              "an unavailable feed leaves incomplete coverage without replaying a previous licensed result")
        service.feedHandler = { try await gate.wait() }
        let task = Task { await subject.retry() }
        try await waitUntil { gate.entered }
        try await held("retry_after_source_error") {
            self.check(subject.results.isEmpty && subject.isLoading,
                       "a held retry after a source error does not restore earlier licensed data")
        }
        let refreshed = job("retry-licensed", summary: "Fictional refreshed posting")
        gate.finish(feed([refreshed])); await task.value
        check(subject.results.map(\.job) == [refreshed] && !subject.incomplete && service.feedRequests == 3,
              "recovery accepts the updated payload and clears the coverage warning")
    }

    func strictAcceptance() async throws {
        let service = LoadingService()
        let accepted = job("accepted")
        let foreign = job("foreign", location: "Dubai, UAE", country: "AE")
        let old = job("old", age: 40 * 86_400)
        let stale = job("stale", stale: true)
        let uncleared = job("uncleared", licensed: false)
        service.feedHandler = { feed([accepted, foreign, old, stale, uncleared]) }
        let subject = search(service)
        await subject.start()
        check(subject.results.map(\.job) == [accepted] && unique(subject),
              "only current, recent, licensed Saudi postings become results")
        check(subject.incomplete && subject.coverageWarning != nil && subject.results.first?.job.stale == false,
              "excluded uncleared or stale postings flag incomplete coverage without aging the accepted row")
    }

    func feedAvailabilityAndCancellation() async throws {
        let service = LoadingService()
        let licensed = job("licensed")
        service.feedHandler = { feed([licensed]) }
        let subject = search(service)
        await subject.start()
        check(subject.results.map(\.job) == [licensed], "licensed payloads appear during the search that fetched them")
        service.feedHandler = { nil }
        await subject.retry()
        check(subject.results.isEmpty && subject.incomplete, "an unconfigured feed leaves an incomplete empty state")
        service.feedHandler = { feed([]) }
        await subject.retry()
        check(subject.results.isEmpty && !subject.incomplete, "a complete empty feed is distinguishable from an unavailable feed")

        for reentered in [false, true] {
            let gate = LoadingGate<SaudiCVFeedPage>()
            service.feedHandler = { try await gate.wait() }
            let task = Task { await subject.retry() }
            try await waitUntil { gate.entered }
            let requests = service.feedRequests
            task.cancel()
            if reentered { await subject.start() }
            gate.finish(feed([licensed])); await task.value
            check(subject.results.isEmpty, "cancelling the request discards its late licensed payload")
            let action = reentered ? "re-entering during cancellation" : "cancelling without re-entering"
            check(!subject.isLoading && subject.incomplete && service.feedRequests == requests,
                  "\(action) leaves a retry state without a completed zero or a duplicate search")
        }
        check(service.employerBoardRequests == 0, "CV feed retries never fall back to employer boards")
    }

    func run() async throws {
        try await slowFirstPage()
        try await partialFeedBeforeRecovery()
        try await overlappingRowsWithoutPagination()
        try await retryWithSourceFailure()
        try await strictAcceptance()
        try await feedAvailabilityAndCancellation()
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
