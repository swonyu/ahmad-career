package com.saleh.careerfinder

import android.content.Context
import android.content.ContextWrapper
import android.content.SharedPreferences
import android.content.res.Configuration
import android.os.Build
import android.os.LocaleList
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.SideEffect
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.lifecycle.ViewModelStore
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.*
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import java.util.Locale
import java.util.UUID
import java.util.concurrent.CopyOnWriteArrayList

/** Real Search UI with two same-named synthetic boards and no outbound service. */
class DiscoveryRetainedRowsPhoneTest {
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()
    private class MemoryStore : PrivateStore {
        private val records = mutableMapOf<String, String>()
        override fun read(name: String) = records[name]?.let(::JSONObject)
        override fun write(name: String, value: JSONObject) { records[name] = value.toString() }
        override fun remove(name: String) { records.remove(name) }
        override fun startFreshPreservingExisting() { error("Synthetic fixture cannot reset storage") }
    }
    private class DisplayContext(base: Context, private val preferences: SharedPreferences) : ContextWrapper(base) {
        override fun getSharedPreferences(name: String, mode: Int): SharedPreferences =
            if (name == "career_display_language") preferences else super.getSharedPreferences(name, mode)
        override fun getSystemService(name: String): Any? =
            if (Build.VERSION.SDK_INT >= 33 && name == Context.LOCALE_SERVICE) null else super.getSystemService(name)
    }
    private class Boards : DiscoveryService {
        val boardA = "greenhouse:synthetic-a"
        val boardB = "greenhouse:synthetic-b"
        val calls = CopyOnWriteArrayList<String?>()
        private val firstChecked = "2026-11-21T00:00:00Z"
        private val nextChecked = "2026-11-22T00:00:00Z"
        private fun source(id: String, status: String, checked: String, matched: Int) =
            DiscoverySourceStatus(id, "Same employer", "greenhouse",
                "https://job-boards.greenhouse.io/${id.substringAfter(':')}", status, checked, 3, matched,
                false, if (status == "unavailable") "Synthetic timeout" else null)
        private fun job(id: String, title: String, checked: String) = DiscoveredJob(
            "$id:${if (id == boardA) "1111111111" else if (title == "Original B") "2222222222" else "3333333333"}",
            id, "Same employer", "greenhouse", title, "Same employer",
            "https://job-boards.greenhouse.io/${id.substringAfter(':')}/jobs/${if (id == boardA) "1111111111" else if (title == "Original B") "2222222222" else "3333333333"}",
            "Riyadh", "SA", null, "Synthetic role only", null, null, checked, false)
        override suspend fun sources() = DiscoveryCatalog(listOf(boardA, boardB), listOf(boardA, boardB).map { id ->
            DiscoverySource(id, "Same employer", "greenhouse", "global", id.substringAfter(':'),
                "https://job-boards.greenhouse.io/${id.substringAfter(':')}")
        }, 4, "Synthetic catalog")
        override suspend fun search(filters: DiscoveryFilters, cursor: String?): DiscoveryPage {
            assertEquals(listOf(boardA, boardB), filters.sources)
            calls += cursor
            return if (cursor == null) DiscoveryPage(firstChecked, "complete",
                listOf(job(boardA, "Original A", firstChecked), job(boardB, "Original B", firstChecked)),
                listOf(source(boardA, "fresh", firstChecked, 1), source(boardB, "fresh", firstChecked, 1)),
                "page-2", 3, false, "Synthetic first page")
            else {
                assertEquals("page-2", cursor)
                DiscoveryPage(nextChecked, "partial", listOf(job(boardB, "New C", nextChecked)),
                    listOf(source(boardA, "unavailable", firstChecked, 1), source(boardB, "fresh", nextChecked, 2)),
                    null, 3, false, "Synthetic second page")
            }
        }
    }
    private val boards = Boards()
    private val owner = ViewModelStore()
    private lateinit var model: CareerViewModel
    private lateinit var preferences: SharedPreferences
    private lateinit var displayContext: Context
    private var renderedLanguage: String? = null
    private var applicationCalls = 0

    @Before fun makeSyntheticPhone() {
        val applications = object : CareerService {
            override suspend fun pair(origin: String, code: String): Connection { applicationCalls++; error("No pairing") }
            override suspend fun request(connection: Connection, method: String, route: String, body: JSONObject?): JSONObject {
                applicationCalls++; error("No application request")
            }
        }
        compose.activityRule.scenario.onActivity { activity ->
            preferences = activity.getSharedPreferences("retained-rows-" + UUID.randomUUID(), Context.MODE_PRIVATE)
            displayContext = DisplayContext(activity, preferences)
            model = CareerViewModel(activity.application, MemoryStore(), applications, discoveryService = boards)
            owner.put("retained-rows", model)
        }
        compose.waitUntil(5_000) { model.state.value.loaded && !model.discovery.state.value.restoringSearch }
    }
    @After fun clearSyntheticPhone() {
        compose.runOnIdle { owner.clear(); check(preferences.edit().clear().commit()) }
    }
    private fun exercise(language: String) {
        check(preferences.edit().putString("selection", language).commit())
        val configuration = Configuration(displayContext.resources.configuration).apply { setLocales(LocaleList(Locale.forLanguageTag(language))) }
        val strings = CareerStrings(displayContext.createConfigurationContext(configuration))
        compose.runOnIdle { model.discovery.editFilters { it.copy(query = "care", sources = listOf(boards.boardA, boards.boardB)) } }
        compose.activityRule.scenario.onActivity { activity ->
            activity.setContent {
                CompositionLocalProvider(LocalContext provides displayContext) {
                    CareerLanguage {
                        val l10n = rememberCareerStrings()
                        SideEffect { renderedLanguage = l10n.locale.language }
                        CareerTheme { CareerApp(model) }
                    }
                }
            }
        }
        compose.waitUntil(5_000) { renderedLanguage == language }
        compose.runOnIdle { model.discovery.search() }
        compose.waitUntil(5_000) { model.discovery.state.value.jobs.size == 2 && !model.discovery.state.value.loading }
        val originalA = model.discovery.state.value.jobs.first()
        val originalB = model.discovery.state.value.jobs.last()
        val list = compose.onNodeWithTag("discovery-list")
        list.performScrollToNode(hasText(strings("Load more roles")))
        compose.onNodeWithText(strings("Load more roles")).performClick()
        compose.waitUntil(5_000) { boards.calls.size == 2 && model.discovery.state.value.jobs.size == 3 &&
            !model.discovery.state.value.loading }
        assertEquals(originalA.copy(stale = true), model.discovery.state.value.jobs[0])
        assertEquals(originalB, model.discovery.state.value.jobs[1])
        assertFalse(model.discovery.state.value.jobs[2].stale)
        list.performScrollToNode(hasText("Original A"))
        compose.onNodeWithText("Original A").assertIsDisplayed()
        list.performScrollToNode(hasText(strings("Earlier cached listing")))
        compose.onNodeWithText(strings("Earlier cached listing")).assertIsDisplayed()
        assertEquals(listOf(null, "page-2"), boards.calls.toList())
        assertEquals(0, applicationCalls)
        assertTrue(model.state.value.receipts.isEmpty())
    }

    @Test fun englishRetainedFirstRowShowsEarlierListing() = exercise("en")
    @Test fun arabicRetainedFirstRowShowsTranslatedEarlierListing() = exercise("ar")
}
