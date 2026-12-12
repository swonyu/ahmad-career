package com.saleh.careerfinder

/** Test-only discovery boundary for fixtures that must not reach the public feed. */
internal object OfflineDiscoveryService : DiscoveryService {
    override suspend fun sources(): DiscoveryCatalog = throw AssertionError("Unexpected employer-board catalog request")

    override suspend fun search(filters: DiscoveryFilters, cursor: String?): DiscoveryPage =
        throw AssertionError("Unexpected employer-board search request")

    override suspend fun saudiCV(titles: List<String>): CVFeedPage? {
        if (titles.size > 6 || titles.any { it !in CVTextProfileReader.reviewedTitles }) {
            throw AssertionError("CV feed title policy violated")
        }
        return null
    }
}
