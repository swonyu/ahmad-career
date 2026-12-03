import Foundation

@main
struct SearchInlineAdCheck {
    @MainActor static func main() {
        for count in 0...6 {
            precondition(SearchInlineAdPlacement.insertionIndex(visibleJobCount: count, currentResults: true) == nil)
        }
        precondition(SearchInlineAdPlacement.insertionIndex(visibleJobCount: 7, currentResults: true) == 6)
        precondition(SearchInlineAdPlacement.insertionIndex(visibleJobCount: 25, currentResults: true) == 6)
        precondition(SearchInlineAdPlacement.insertionIndex(visibleJobCount: 25, currentResults: false) == nil)

        let suite = "career.search.ad.synthetic.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let key = SearchAdImpressionLedger.storageKey
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let first = SearchAdImpressionLedger(defaults: defaults)
        let reservation = first.reserve(now: now)!
        precondition(first.reserve(now: now) == nil, "A second Search slot must not reserve concurrently")
        first.release(reservation)
        let confirmed = first.reserve(now: now)!
        precondition(!first.confirmRenderedImpression(reservation, now: now),
                     "A late callback from a released slot must not consume a newer reservation")
        precondition(first.confirmRenderedImpression(confirmed, now: now))
        precondition(!first.confirmRenderedImpression(confirmed, now: now), "Scroll must not count twice")
        precondition(first.reserve(now: now) == nil, "A revisit must respect the cap")

        let afterRelaunch = SearchAdImpressionLedger(defaults: defaults)
        precondition(afterRelaunch.reserve(now: now.addingTimeInterval(86_399)) == nil)
        precondition(afterRelaunch.reserve(now: now.addingTimeInterval(-60)) == nil)
        let next = afterRelaunch.reserve(now: now.addingTimeInterval(86_400))!
        precondition(afterRelaunch.confirmRenderedImpression(next, now: now.addingTimeInterval(86_400)))

        defaults.set("invalid", forKey: key)
        precondition(SearchAdImpressionLedger(defaults: defaults).reserve(now: now.addingTimeInterval(200_000)) == nil,
                     "Invalid storage must not reset the cap")
        print("Search inline ad policy: placement, reservation, rolling cap, relaunch and invalid storage passed")
    }
}
