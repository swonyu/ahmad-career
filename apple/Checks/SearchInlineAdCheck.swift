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
        for hour in 1...4 {
            let reopened = SearchAdImpressionLedger(defaults: defaults)
            let time = now.addingTimeInterval(Double(hour) * 3600)
            let next = reopened.reserve(now: time)!
            precondition(reopened.confirmRenderedImpression(next, now: time))
        }
        let afterRelaunch = SearchAdImpressionLedger(defaults: defaults)
        precondition(!afterRelaunch.canReserve(now: now.addingTimeInterval(86_399)), "A sixth ad is blocked")
        let tomorrow = now.addingTimeInterval(86_400)
        let reopenedSlot = afterRelaunch.reserve(now: tomorrow)!
        precondition(afterRelaunch.confirmRenderedImpression(reopenedSlot, now: tomorrow))
        precondition(!afterRelaunch.canReserve(now: tomorrow), "Only the oldest impression expired")
        precondition(afterRelaunch.canReserve(now: tomorrow.addingTimeInterval(3600)), "The second slot opens an hour later")

        defaults.set(now, forKey: key)
        precondition(!afterRelaunch.canReserve(now: now.addingTimeInterval(-1)), "Clock rollback must not unlock ads")
        for _ in 1...4 {
            let next = afterRelaunch.reserve(now: now)!
            precondition(afterRelaunch.confirmRenderedImpression(next, now: now))
        }
        precondition(!afterRelaunch.canReserve(now: now), "An older single timestamp uses one of today's five slots")

        defaults.set("invalid", forKey: key)
        precondition(SearchAdImpressionLedger(defaults: defaults).reserve(now: now.addingTimeInterval(200_000)) == nil,
                     "Invalid storage must not reset the cap")
        print("PASS search ad placement, cancellation, duplicate callbacks, five impressions, rolling expiry, relaunch, migration and invalid storage")
    }
}
