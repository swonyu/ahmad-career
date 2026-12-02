package com.saleh.careerfinder

import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Test

class CurrentSearchAutoApplyTest {
    private val filters = DiscoveryFilters(query = "engineer", sources = listOf("greenhouse:example"))
    private val source = DiscoverySourceStatus("greenhouse:example", "Example", "greenhouse",
        "https://job-boards.greenhouse.io/example", "fresh", "2026-12-02T12:00:00Z", 120, 120, false, null)
    private fun job(number: Int, url: String = "https://job-boards.greenhouse.io/example/jobs/$number") =
        DiscoveredJob("greenhouse:example:$number", source.id, source.name, source.provider,
            "Engineer $number", "Example", url, "Riyadh", "SA", false, "", null, null,
            "2026-12-02T12:00:00Z", false, true)
    private fun page(jobs: List<DiscoveredJob>, cursor: String?, total: Int, source: DiscoverySourceStatus = this.source) =
        DiscoveryPage("2026-12-02T12:00:01Z", "complete", jobs, listOf(source), cursor, total, false, "")

    @Test fun traversesEveryPageBeyondDisplayLimitAndCountsDuplicateIdentity() = runBlocking {
        val jobs = (1..251).map(::job)
        val cursors = mutableListOf<String?>()
        val frozen = CurrentSearchAutoApply.freeze(filters) { cursor ->
            cursors += cursor
            val offset = cursor?.toInt() ?: 0
            val slice = jobs.drop(offset).take(50).let { if (offset == 50) it.mapIndexed { index, value ->
                if (index == 0) value.copy(url = jobs.first().url) else value } else it }
            page(slice, (offset + 50).takeIf { it < jobs.size }?.toString(), jobs.size)
        }
        assertEquals(listOf(null, "50", "100", "150", "200", "250"), cursors)
        assertEquals(251, frozen.totalMatches)
        assertEquals(250, frozen.jobs.size)
        assertEquals(1, frozen.duplicateResults)
    }

    @Test fun changedBoardOrMissingCursorPageFailsBeforeConsent() = runBlocking {
        val first = page(listOf(job(1)), "next", 2)
        try {
            CurrentSearchAutoApply.freeze(filters) { cursor ->
                if (cursor == null) first else page(listOf(job(2)), null, 2,
                    source.copy(checkedAt = "2026-12-02T12:01:00Z"))
            }
            fail("A changed board snapshot was accepted")
        } catch (_: IllegalArgumentException) { }
        try {
            CurrentSearchAutoApply.freeze(filters) { cursor ->
                if (cursor == null) first else page(emptyList(), null, 2)
            }
            fail("A missing result was accepted")
        } catch (_: IllegalArgumentException) { }
    }

    @Test fun explicitConnectorFlagAndUncertainReceiptControlSelectionAndCapacity() {
        val jobs = listOf(job(1), job(2), job(3).copy(autoApplySupported = false), job(4).copy(stale = true))
        val frozen = FrozenCurrentSearch(filters, "2026-12-02T12:00:00Z", jobs, 4, 0)
        val uncertain = ApplicationReceipt("a", "Engineer 1", "Example", "uncertain", "", "", "", "live", "", "lever",
            url = jobs[0].url)
        val confirmed = ApplicationReceipt("b", "Engineer 2", "Example", "confirmed", "id", "", "", "live", "", "lever",
            url = jobs[1].url)
        val state = CareerUiState(receipts = listOf(uncertain, confirmed))
        val selected = CurrentSearchAutoApply.select(frozen, state)
        assertTrue(selected.eligible.isEmpty())
        assertEquals(1, selected.uncertain)
        assertEquals(1, selected.tracked)
        assertEquals(1, selected.unsupported)
        assertEquals(1, selected.stale)
        val candidate = listOf(job(10), job(11))
        val capacity = CurrentSearchAutoApply.capacity(candidate, CareerUiState(), WorkspaceUsage(199, 99, 499, 1))
        assertEquals(2, capacity.requiredJobs)
        assertEquals(1, capacity.availableJobs)
        assertFalse(capacity.enough)
    }
}
