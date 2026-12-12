package com.saleh.careerfinder

import android.content.Context
import android.content.ContextWrapper
import android.content.res.Configuration
import android.os.LocaleList
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.SideEffect
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.unit.LayoutDirection
import androidx.lifecycle.ViewModelStore
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import java.util.Locale
import java.util.UUID
import java.util.concurrent.atomic.AtomicInteger

/** Real Discover and Saved navigation with synthetic private storage and no network. */
class DiscoveryRightsScopePhoneTest {
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()
    private val owner = ViewModelStore()
    private val transportCalls = AtomicInteger()
    private lateinit var model: CareerViewModel
    private lateinit var clearPreferences: () -> Unit

    @After fun releaseFixture() {
        compose.runOnIdle { owner.clear() }
        if (::clearPreferences.isInitialized) clearPreferences()
    }

    @Test fun englishDiscoverShowsScopeAndOpensSavedWithoutTransport() = exercise("en", LayoutDirection.Ltr)

    @Test fun arabicDiscoverShowsScopeAndOpensSavedWithoutTransport() = exercise("ar", LayoutDirection.Rtl)

    private fun exercise(language: String, expectedDirection: LayoutDirection) {
        val store = object : PrivateStore {
            override fun read(name: String): JSONObject? = null
            override fun write(name: String, value: JSONObject) = error("No write expected")
            override fun remove(name: String) = error("No removal expected")
            override fun startFreshPreservingExisting() = error("No reset expected")
        }
        val discovery = object : DiscoveryService {
            override suspend fun sources() = unexpectedTransport()
            override suspend fun search(filters: DiscoveryFilters, cursor: String?) = unexpectedTransport()
        }
        val application = object : CareerService {
            override suspend fun pair(origin: String, code: String) = unexpectedTransport()
            override suspend fun request(connection: Connection, method: String, route: String, body: JSONObject?) =
                unexpectedTransport()
        }
        lateinit var strings: CareerStrings
        compose.activityRule.scenario.onActivity { activity ->
            val prefs = activity.getSharedPreferences("discovery-rights-" + UUID.randomUUID(), Context.MODE_PRIVATE)
            check(prefs.edit().putString("selection", language).commit())
            clearPreferences = { check(prefs.edit().clear().commit()) }
            val displayContext = object : ContextWrapper(activity) {
                override fun getSharedPreferences(name: String, mode: Int) =
                    if (name == "career_display_language") prefs else super.getSharedPreferences(name, mode)
                override fun getSystemService(name: String): Any? =
                    if (name == Context.LOCALE_SERVICE) null else super.getSystemService(name)
            }
            val configuration = Configuration(activity.resources.configuration).apply {
                setLocales(LocaleList(Locale.forLanguageTag(language)))
            }
            strings = CareerStrings(displayContext.createConfigurationContext(configuration))
            model = CareerViewModel(activity.application, store, application, discoveryService = discovery)
            owner.put("discovery-rights", model)
            activity.setContent {
                CompositionLocalProvider(LocalContext provides displayContext) {
                    CareerLanguage {
                        val renderedLanguage = rememberCareerStrings().locale.language
                        val direction = LocalLayoutDirection.current
                        val scale = LocalConfiguration.current.fontScale
                        SideEffect {
                            assertEquals(language, renderedLanguage)
                            assertEquals(expectedDirection, direction)
                            assertTrue("Keep at least 180% text", scale >= 1.79f)
                        }
                        CareerTheme { CareerApp(model) }
                    }
                }
            }
        }
        compose.waitUntil(5_000) { model.state.value.loaded && !model.discovery.state.value.restoringSearch }
        val list = compose.onNodeWithTag("discovery-list")
        val cvHeading = hasText(strings("Find jobs from your CV"))
        list.performScrollToNode(cvHeading)
        compose.onNode(cvHeading).assertIsDisplayed()
        val readPDF = hasText(strings("Read PDF and find jobs")) and hasClickAction()
        list.performScrollToNode(readPDF)
        assertFullyVisible(compose.onNode(readPDF).assertIsEnabled())
        compose.onNodeWithTag("discovery.sourceScope").assertTextEquals(
            strings("Matching reads the CV on this phone and sends job-title search terms through Career Finder to Headcount Labs."))
        val scope = hasText(strings("In-app employer-board search is unavailable while source display rights are reviewed."))
        list.performScrollToNode(scope)
        compose.onNode(scope).assertIsDisplayed()
        compose.onNodeWithText(strings("CV matching is available only in the iPhone app. You can still save a job link yourself.")).assertDoesNotExist()

        val openSaved = hasText(strings("Open Saved")) and hasClickAction()
        list.performScrollToNode(openSaved)
        for (label in listOf("Search jobs", "Search again", "Choose employer boards", "Search LinkedIn",
            "Job title or keyword", "Search Tamara's board", "Load more roles", "New only")) {
            compose.onNodeWithText(strings(label)).assertDoesNotExist()
        }
        compose.onNodeWithTag("discovery.profileRoles").assertDoesNotExist()
        compose.onNodeWithTag("discovery.riyadhBoardSuggestion.search").assertDoesNotExist()
        assertFullyVisible(compose.onNode(openSaved))
        compose.onNode(openSaved).performTouchInput { click() }
        compose.onNodeWithTag("jobs-saved-tab").assertIsSelected()
        val addLink = hasText(strings("Add a job link")) and hasClickAction()
        compose.onNodeWithTag("jobs-list").performScrollToNode(addLink)
        assertFullyVisible(compose.onNode(addLink))
        assertEquals(0, transportCalls.get())
        assertTrue(model.state.value.jobs.isEmpty() && model.state.value.receipts.isEmpty())
    }

    private fun unexpectedTransport(): Nothing {
        transportCalls.incrementAndGet()
        error("No application or discovery transport is expected")
    }
}
