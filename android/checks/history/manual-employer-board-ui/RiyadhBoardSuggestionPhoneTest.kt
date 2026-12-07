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
import java.time.Instant
import java.util.Locale
import java.util.UUID
import java.util.concurrent.CopyOnWriteArrayList

/** Production Search screen with synthetic public boards and no outbound implementation. */
class RiyadhBoardSuggestionPhoneTest {
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()
    private class MemoryStore : PrivateStore {
        private val records = mutableMapOf<String, String>()
        override fun read(name: String) = records[name]?.let(::JSONObject)
        override fun write(name: String, value: JSONObject) { records[name] = value.toString() }
        override fun remove(name: String) { records.remove(name) }
        override fun startFreshPreservingExisting() { error("Not needed by the synthetic fixture") }
    }
    private class DisplayContext(base: Context, private val preferences: SharedPreferences) : ContextWrapper(base) {
        override fun getSharedPreferences(name: String, mode: Int): SharedPreferences =
            if (name == "career_display_language") preferences else super.getSharedPreferences(name, mode)
        override fun getSystemService(name: String): Any? =
            if (Build.VERSION.SDK_INT >= 33 && name == Context.LOCALE_SERVICE) null else super.getSystemService(name)
    }
    private class Boards : DiscoveryService {
        val calls = CopyOnWriteArrayList<DiscoveryFilters>()
        private val defaults = listOf("greenhouse:synthetic-a", "greenhouse:synthetic-b",
            "lever:global:synthetic-c", "greenhouse:synthetic-d")
        private val sources = defaults.map { id ->
            val board = id.substringAfterLast(':')
            DiscoverySource(id, "Synthetic employer", if (id.startsWith("lever:")) "lever" else "greenhouse",
                "global", board, if (id.startsWith("lever:")) "https://jobs.lever.co/$board" else "https://job-boards.greenhouse.io/$board")
        }
        private val tamara = DiscoverySource("greenhouse:tamara", "Tamara", "greenhouse", "global", "tamara",
            "https://job-boards.greenhouse.io/tamara")
        override suspend fun sources() = DiscoveryCatalog(defaults, sources + tamara, 4, "Synthetic public catalog")
        override suspend fun search(filters: DiscoveryFilters, cursor: String?): DiscoveryPage {
            calls.add(filters)
            assertNull(cursor)
            val checked = Instant.now().toString()
            val selected = if (filters.sources == listOf(tamara.id)) listOf(tamara) else sources
            val jobs = if (filters.sources == listOf(tamara.id)) listOf(DiscoveredJob(
                "greenhouse:tamara:1111111111", tamara.id, tamara.name, tamara.provider, "Synthetic Riyadh role",
                tamara.name, tamara.boardUrl + "/jobs/1111111111", "Riyadh", "SA", true,
                "Synthetic data only", null, null, checked, false)) else emptyList()
            return DiscoveryPage(checked, "complete", jobs, selected.map { board ->
                DiscoverySourceStatus(board.id, board.name, board.provider, board.boardUrl, "fresh", checked,
                    1, if (board.id == tamara.id) jobs.size else 0, false, null)
            }, null, jobs.size, false, "Synthetic result")
        }
    }
    private val boards = Boards()
    private val owner = ViewModelStore()
    private lateinit var model: CareerViewModel
    private lateinit var preferences: SharedPreferences
    private lateinit var displayContext: Context
    private lateinit var strings: CareerStrings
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
            preferences = activity.getSharedPreferences("riyadh-suggestion-" + UUID.randomUUID(), Context.MODE_PRIVATE)
            displayContext = DisplayContext(activity, preferences)
            model = CareerViewModel(activity.application, MemoryStore(), applications, discoveryService = boards)
            owner.put("riyadh-board", model)
        }
        compose.waitUntil(5_000) { model.state.value.loaded && !model.state.value.busy && !model.discovery.state.value.restoringSearch }
    }
    @After fun clearSyntheticPhone() {
        compose.runOnIdle { owner.clear(); check(preferences.edit().clear().commit()) }
    }
    private fun exercise(language: String, city: String, keywords: String = "") {
        check(preferences.edit().putString("selection", language).commit())
        val configuration = Configuration(displayContext.resources.configuration).apply { setLocales(LocaleList(Locale.forLanguageTag(language))) }
        strings = CareerStrings(displayContext.createConfigurationContext(configuration))
        compose.runOnIdle { model.discovery.editFilters { it.copy(query = keywords, location = city, remoteOnly = true) } }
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
        val list = compose.onNodeWithTag("discovery-list")
        compose.onNodeWithTag("discovery.riyadhBoardSuggestion.search").assertDoesNotExist()
        val search = hasText(strings("Search jobs")) and hasClickAction()
        list.performScrollToNode(search)
        compose.onNode(search).performClick()
        compose.waitUntil(5_000) { boards.calls.size == 1 && model.discovery.state.value.catalog != null &&
            RiyadhBoardSuggestion.available(model.discovery.state.value) }
        val suggestion = hasTestTag("discovery.riyadhBoardSuggestion.search")
        list.performScrollToNode(suggestion)
        compose.onNodeWithTag("discovery.riyadhBoardSuggestion.search").assertIsDisplayed()
            .assertTextEquals(strings("Search Tamara's board")).performClick()
        compose.waitUntil(5_000) { boards.calls.size == 2 && model.discovery.state.value.jobs.size == 1 }
        assertEquals(emptyList<String>(), boards.calls[0].sources)
        assertEquals(listOf(RiyadhBoardSuggestion.SOURCE_ID), boards.calls[1].sources)
        assertEquals(city, boards.calls[1].location)
        assertEquals(keywords, boards.calls[1].query)
        assertEquals(keywords, model.discovery.state.value.filters.query)
        assertTrue(boards.calls[1].remoteOnly)
        assertFalse(RiyadhBoardSuggestion.available(model.discovery.state.value))
        assertEquals(0, applicationCalls)
        assertTrue(model.state.value.receipts.isEmpty())
    }

    @Test fun englishOptInRunsExistingSearchWithoutChangingFilters() = exercise("en", "Riyadh")
    @Test fun arabicOptInPreservesArabicCityAndUsesTheTranslatedAction() = exercise("ar", "الرياض")
    @Test fun englishTypedRoleIsPreservedOnTamaraSearch() = exercise("en", "Riyadh", "IT Manager")
    @Test fun arabicCityAndTypedRoleArePreservedOnTamaraSearch() = exercise("ar", "الرياض", "IT Manager")
}
