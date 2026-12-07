import Foundation
import Darwin

// Offline lifecycle replay with the production navigation coordinator.
@MainActor private final class ReturnGate {
    private var continuation: CheckedContinuation<DiscoveryPage, Never>?
    private(set) var entered = false
    func wait() async -> DiscoveryPage {
        await withCheckedContinuation { continuation = $0; entered = true }
    }
    func finish(_ page: DiscoveryPage) { continuation?.resume(returning: page); continuation = nil }
}

@MainActor private final class ReturnService: CareerDiscoveryServing {
    static let source = DiscoverySource(id: "lever:global:fictional-return", name: "Fictional Return Board",
        provider: "lever", region: "global", board: "fictional-return",
        boardUrl: "https://jobs.lever.co/fictional-return", employerCountry: "SA")
    let marker: String
    var gate: ReturnGate?
    private(set) var feedRequests = 0
    init(_ marker: String, gate: ReturnGate? = nil) { self.marker = marker; self.gate = gate }
    func catalog() async throws -> DiscoveryCatalog {
        DiscoveryCatalog(ok: true, version: 1, defaultSources: [Self.source.id], sources: [Self.source],
            limits: DiscoveryLimits(maxSources: 4, pageSize: 50, maxJobsPerSource: 500), notice: "Fictional offline directory")
    }
    func search(_ query: DiscoveryQuery, cursor: String?) async throws -> DiscoveryPage {
        if !query.keywords.isEmpty, let gate { return await gate.wait() }
        return Self.emptyPage()
    }
    static func emptyPage() -> DiscoveryPage {
        let source = Self.source, stamp = ISO8601DateFormatter().string(from: Date())
        return DiscoveryPage(ok: true, version: 1, generatedAt: stamp, status: "complete", jobs: [],
            sources: [DiscoverySourceStatus(id: source.id, name: source.name, provider: source.provider,
                boardUrl: source.boardUrl, status: "fresh", checkedAt: stamp, availableCount: 0,
                matchedCount: 0, limited: false, error: nil)], nextCursor: nil, totalMatches: 0,
            limited: false, notice: "Fictional offline page")
    }
    func saudiCVFeed(titles: [String]) async throws -> SaudiCVFeedPage? {
        feedRequests += 1
        let stamp = ISO8601DateFormatter().string(from: Date())
        let jobs = (1...24).map { index in
            DiscoveryJob(id: "headcount:sa:fictional-\(marker)-\(index)", sourceId: "headcount:sa",
                sourceName: "Headcount Labs", provider: "headcount", title: "Software Engineer",
                company: "Fictional Return Employer", url: "https://jobs.example.invalid/\(marker)/\(index)",
                location: "Riyadh, Saudi Arabia", country: "SA", remote: false,
                summary: "Fictional posting reference \(marker)-\(index).",
                publishedAt: stamp, updatedAt: nil, checkedAt: stamp, stale: false, autoApplySupported: false)
        }
        return SaudiCVFeedPage(ok: true, version: 1, status: "complete", jobs: jobs, limited: false)
    }
}

@MainActor private final class ReturnChecks {
    private(set) var failures = 0
    private(set) var assertions = 0
    func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        assertions += 1
        if condition() { print("PASS " + message) }
        else { failures += 1; print("FAIL " + message) }
    }
    func waitUntil(_ predicate: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(5)
        while !predicate() {
            if Date() > deadline { throw DiscoveryFailure(message: "Fictional return gate did not open") }
            try await Task.sleep(nanoseconds: 1_000_000)
        }
    }
    func model(_ service: ReturnService) -> CVJobSearch {
        var profile = PhoneApplicationProfile()
        profile.headline = "Software Engineer"; profile.city = "Riyadh"; profile.country = "SA"
        return CVJobSearch(profile: profile, service: service)
    }

    func completedSearch() async throws {
        let navigation = NativeCareerNavigation()
        let service = ReturnService("complete"), search = model(service)
        navigation.openCVResults(search)
        try await waitUntil { search.results.count == 24 && !search.isLoading }
        let original = search.results.map(\.id)
        guard let selected = search.results.first(where: { $0.job.id.hasSuffix("-8") }),
              let adjacent = search.results.first(where: { $0.job.id.hasSuffix("-9") }) else {
            check(false, "Both same-title fictional jobs exist"); return
        }
        // The production row passes its job value directly to the detail view.
        let detail = selected.job, secondDetail = adjacent.job
        let stack = navigation.searchNavigationID
        navigation.openTab(0)
        navigation.openCVResults(search)
        check(detail.title == secondDetail.title && detail.company == secondDetail.company && detail.id != secondDetail.id,
              "Same-title same-employer records retain distinct stable identities")
        check(detail.url.hasSuffix("/8") && detail.summary.contains("complete-8") && secondDetail.url.hasSuffix("/9"),
              "Selected and adjacent detail snapshots retain their exact posting data")
        check(navigation.searchNavigationID == stack && search.results.map(\.id) == original && service.feedRequests == 1,
              "Completed search reappearance preserves order without another request")
    }

    func openAndReturnDuringFirstLoad() async throws {
        let navigation = NativeCareerNavigation()
        let gate = ReturnGate(), service = ReturnService("pending", gate: gate), search = model(service)
        navigation.openCVResults(search, selectSearch: false)
        check(navigation.selectedTab == 0, "Off-tab scheduling does not steal the active tab")
        try await waitUntil { gate.entered && search.results.count == 24 }
        let before = search.results.map(\.id)
        let selected = search.results.first { $0.job.id.hasSuffix("-8") }!
        let stack = navigation.searchNavigationID
        navigation.openCVResults(search)
        navigation.openTab(2)
        navigation.openTab(1)
        check(navigation.searchNavigationID == stack && search.isLoading && service.feedRequests == 1,
              "Rapid reentry or tab switching keeps one stack and one in-flight request")
        gate.finish(ReturnService.emptyPage())
        try await waitUntil { !search.isLoading }
        check(search.results.map(\.id) == before,
              "Opening detail and fast Back during first load preserves all loaded row identities and order")
        check(search.results.contains { $0.id == selected.id && $0.job == selected.job },
              "Returning retains the exact selected posting without retry or another CV upload")
        check(!search.isLoading && !search.incomplete && service.feedRequests == 1,
              "The original search completes once without a false partial state")
    }

    func replacementStillCancels() async throws {
        let navigation = NativeCareerNavigation()
        let gate = ReturnGate(), oldService = ReturnService("old", gate: gate), old = model(oldService)
        navigation.openCVResults(old, partialRead: true)
        try await waitUntil { gate.entered && old.results.count == 24 }
        let newService = ReturnService("new"), replacement = model(newService)
        let stack = navigation.searchNavigationID
        navigation.openCVResults(replacement)
        try await waitUntil { replacement.results.count == 24 && !replacement.isLoading }
        check(navigation.searchNavigationID != stack && navigation.cvJobSearch === replacement && !navigation.cvReadWasPartial,
              "Replacement resets the stack and only presents the replacement model and read status")
        gate.finish(ReturnService.emptyPage())
        try await waitUntil { !old.isLoading }
        check(old.results.isEmpty && old.incomplete && !old.isLoading,
              "Actual CV replacement still cancels the old search and disposes transient licensed results")
        check(replacement.results.count == 24 && replacement.results.allSatisfy { $0.job.id.contains("fictional-new-") },
              "Late old-source completion cannot contaminate the replacement search")
    }

    func clearingAndRetirementCancel() async throws {
        let gate = ReturnGate(), service = ReturnService("cleared", gate: gate), search = model(service)
        var navigation: NativeCareerNavigation? = NativeCareerNavigation()
        navigation?.openCVResults(search, partialRead: true)
        try await waitUntil { gate.entered && search.results.count == 24 }
        let stack = navigation?.searchNavigationID
        navigation?.clearCVResults()
        check(navigation?.cvJobSearch == nil && navigation?.cvReadWasPartial == false && navigation?.searchNavigationID != stack,
              "Workspace clearing drops the visible result model, partial status and detail stack immediately")
        gate.finish(ReturnService.emptyPage())
        try await waitUntil { !search.isLoading }
        check(search.results.isEmpty && search.incomplete, "Clearing retires the previous workspace's transient licensed rows")

        let retirementGate = ReturnGate(), retiring = model(ReturnService("retired", gate: retirementGate))
        navigation?.openCVResults(retiring)
        try await waitUntil { retirementGate.entered && retiring.results.count == 24 }
        navigation = nil
        retirementGate.finish(ReturnService.emptyPage())
        try await waitUntil { !retiring.isLoading }
        check(retiring.results.isEmpty && retiring.incomplete, "Releasing the navigation owner cancels its active search")
    }

    func watchedSearchNavigation() {
        let navigation = NativeCareerNavigation()
        let search = model(ReturnService("watched-search"))
        let source = NativeCareerNavigation.CVSource(scope: PhoneRecordScope(), id: UUID())
        navigation.prepareCVResults(search, source: source, partialRead: false)
        navigation.openSearchResults(.firstJob("retired-board-job"))
        let manualStack = navigation.searchNavigationID
        navigation.openTab(0)

        let paused = navigation.openWatchedSearchForm(
            employerBoardSearchUnavailable: CareerDiscoveryStore.publicEmployerBoardSearchUnavailable
        )
        check(!paused && navigation.selectedTab == 1 && navigation.searchNavigationID != manualStack
                    && navigation.searchRevealRequest == nil,
              "A paused notification opens ordinary Search without requesting a board query")
        check(navigation.showsCVResults && navigation.cvJobSearch === search && navigation.cvSource == source,
              "A paused notification restores the saved CV results after manual Search")

        let withoutCV = NativeCareerNavigation()
        let pausedWithoutCV = withoutCV.openWatchedSearchForm(
            employerBoardSearchUnavailable: CareerDiscoveryStore.publicEmployerBoardSearchUnavailable
        )
        check(!pausedWithoutCV && withoutCV.selectedTab == 1 && !withoutCV.showsCVResults
                    && withoutCV.searchRevealRequest == nil,
              "Without a saved CV, the paused notification opens Search for the source notice")

        navigation.openFollowUps()
        check(navigation.selectedTab == 3 && navigation.savedNavigationID != nil && navigation.showsCVResults,
              "A saved follow-up still opens Saved and preserves CV Search")

        let searchStack = navigation.searchNavigationID
        let active = navigation.openWatchedSearchForm(employerBoardSearchUnavailable: false)
        check(active && navigation.selectedTab == 1 && navigation.searchNavigationID != searchStack
                    && !navigation.showsCVResults,
              "An enabled watched-search notification opens the manual Search form")
    }

    func run() async throws {
        watchedSearchNavigation()
        if ProcessInfo.processInfo.environment["CAREER_CHECK_PAUSED_WATCH_ONLY"] != "1" {
            try await completedSearch()
            try await openAndReturnDuringFirstLoad()
            try await replacementStillCancels()
            try await clearingAndRetirementCancel()
        }
        print("CV result return: \(assertions - failures)/\(assertions) passed; \(failures) failed")
    }
}

@main private enum CVResultReturnMain {
    static func main() async {
        let checks = await ReturnChecks()
        do { try await checks.run() }
        catch { print("ERROR \(error)"); exit(2) }
        let failures = await checks.failures
        exit(failures == 0 ? 0 : 1)
    }
}
