package com.saleh.careerfinder

import android.app.Activity
import android.app.Instrumentation
import android.content.Intent
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToIndex
import androidx.compose.ui.test.performScrollToNode
import androidx.lifecycle.ViewModelProvider
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import java.net.URL
import java.util.concurrent.atomic.AtomicReference
import javax.net.ssl.HttpsURLConnection

/** Real MainActivity and native profile, with a synthetic HTTPS status service and no provider traffic. */
class LinkedInAvailabilityPhoneTest {
    @get:Rule val compose = createAndroidComposeRule<MainActivity>()
    private val signInIntent = AtomicReference<Intent?>()
    private val monitor = object : Instrumentation.ActivityMonitor() {
        override fun onStartActivity(intent: Intent): Instrumentation.ActivityResult? {
            if (intent.action != Intent.ACTION_VIEW) return null
            signInIntent.set(Intent(intent))
            return Instrumentation.ActivityResult(Activity.RESULT_CANCELED, null)
        }
    }

    @Before fun watchBrowserLaunches() {
        require(InstrumentationRegistry.getInstrumentation().targetContext.packageName == "com.saleh.careerfinder.acceptance")
        require(BuildConfig.CAREER_ACCEPTANCE_DISCOVERY_ORIGIN.startsWith("https://10.0.2.2:"))
        InstrumentationRegistry.getInstrumentation().addMonitor(monitor)
        fixture("reset")
    }

    @After fun stop() { InstrumentationRegistry.getInstrumentation().removeMonitor(monitor) }

    @Test fun englishProfileShowsOnlyTheStatusSupportedEntry() {
        compose.waitUntil(20_000) { model().state.value.loaded && !model().state.value.busy }
        assertNull(model().state.value.connection)
        fixture("disabled")
        selectLanguage("en")
        compose.onNodeWithTag("settings-list").performScrollToNode(hasTestTag("settings-connection"))
        compose.onNodeWithTag("settings-connection").assertIsDisplayed()

        tapNavigation("navigation-profile")
        reveal("profile-list", hasTestTag("profile.linkedinAvailability"))
        compose.waitUntil(15_000) { model().state.value.linkedInAvailability == LinkedInAvailability.Disabled }
        reveal("profile-list", hasText("LinkedIn sign-in is not enabled on Career Finder yet. Enter your details manually or check again later."))
        compose.onNodeWithTag("profile.linkedinSignIn").assertDoesNotExist()

        fixture("email-blank")
        clickIn("profile-list", "profile.linkedinAvailability.check")
        compose.waitUntil(15_000) { model().state.value.linkedInAvailability == LinkedInAvailability.Available }
        reveal("profile-list", hasTestTag("profile.linkedinSignIn"))
        compose.onNodeWithText("Sign in with LinkedIn").assertIsDisplayed()
        compose.onNodeWithTag("profile.linkedinSignIn").performClick()
        compose.waitUntil(5_000) { signInIntent.get() != null }
        assertEquals(LinkedInSignIn.signInUrl(), signInIntent.get()?.dataString)
        assertNull(model().state.value.connection)
        val beforeBackground = statusCount()
        compose.runOnUiThread { model().setForeground(false) }
        compose.waitUntil(5_000) { model().state.value.linkedInAvailability == LinkedInAvailability.Unchecked }
        compose.runOnUiThread { model().checkLinkedInAvailability() }
        compose.waitForIdle()
        assertEquals(beforeBackground, statusCount())
        compose.runOnUiThread { model().setForeground(true) }
        compose.waitUntil(15_000) { model().state.value.linkedInAvailability == LinkedInAvailability.Available }
        assertEquals(beforeBackground + 1, statusCount())
        reveal("profile-list", hasTestTag("profile.linkedinSignIn"))
        model().clearLinkedInAvailability()
        compose.waitUntil(5_000) { model().state.value.linkedInAvailability == LinkedInAvailability.Unchecked }
        compose.onNodeWithTag("profile.linkedinSignIn").assertDoesNotExist()
    }

    @Test fun arabicProfilePreservesDraftAndFailsClosedOnStaleOrUnavailableStatus() {
        compose.waitUntil(20_000) { model().state.value.loaded && !model().state.value.busy }
        assertNull(model().state.value.connection)
        val originalDraft = model().state.value.profile
        selectLanguage("ar")
        tapNavigation("navigation-profile")
        reveal("profile-list", hasTestTag("profile.linkedinAvailability"))
        compose.waitUntil(15_000) { model().state.value.linkedInAvailability == LinkedInAvailability.Available }
        reveal("profile-list", hasTestTag("profile.linkedinSignIn"))
        compose.onNodeWithText("تسجيل الدخول باستخدام لينكدإن").assertIsDisplayed()
        compose.onNodeWithTag("profile.linkedinSignIn").performClick()
        compose.waitUntil(5_000) { signInIntent.get() != null }
        val opened = signInIntent.get()
        assertEquals("https", opened?.data?.scheme)
        assertEquals("10.0.2.2", opened?.data?.host)
        assertEquals("/auth/linkedin/start", opened?.data?.path)
        assertEquals("/phone", opened?.data?.getQueryParameter("return_to"))
        assertNull(opened?.data?.getQueryParameter("email"))
        assertTrue(opened?.extras == null || opened.extras!!.isEmpty)

        fixture("disabled")
        clickIn("profile-list", "profile.linkedinAvailability.check")
        compose.waitUntil(15_000) { model().state.value.linkedInAvailability == LinkedInAvailability.Disabled }
        reveal("profile-list", hasText("لم يُفعّل تسجيل الدخول عبر لينكدإن في Career Finder بعد. أدخل بياناتك يدويًا أو تحقق مجددًا لاحقًا."))
        compose.onNodeWithTag("profile.linkedinSignIn").assertDoesNotExist()

        fixture("hang")
        clickIn("profile-list", "profile.linkedinAvailability.check")
        compose.waitUntil(15_000) { model().state.value.linkedInAvailability == LinkedInAvailability.Checking }
        clickIn("profile-list", "profile.linkedinAvailability.cancel")
        compose.waitUntil(15_000) { model().state.value.linkedInAvailability == LinkedInAvailability.Unchecked }
        compose.onNodeWithTag("profile.linkedinSignIn").assertDoesNotExist()
        val afterCancel = statusCount()
        compose.runOnUiThread { model().setForeground(false) }
        compose.waitForIdle()
        assertEquals(afterCancel, statusCount())
        compose.runOnUiThread { model().setForeground(true) }
        compose.waitForIdle()
        assertEquals(afterCancel, statusCount())
        assertEquals(LinkedInAvailability.Unchecked, model().state.value.linkedInAvailability)

        fixture("offline")
        clickIn("profile-list", "profile.linkedinAvailability.check")
        compose.waitUntil(15_000) { model().state.value.linkedInAvailability == LinkedInAvailability.Unknown }
        reveal("profile-list", hasText("تعذر التحقق من توفر تسجيل الدخول عبر لينكدإن. أدخل بياناتك يدويًا أو حاول مجددًا."))
        compose.onNodeWithTag("profile.linkedinSignIn").assertDoesNotExist()
        assertEquals(originalDraft, model().state.value.profile)
        assertNull(model().state.value.connection)
        val requests = fixtureLog().lines().filter { it.contains("\"path\":\"/api/auth/status\"") }
        assertTrue(requests.size >= 4)
        assertTrue(requests.all { it.contains("\"authorization\":null") && it.contains("\"cookie\":null") &&
            it.contains("\"emailQuery\":false") && it.contains("\"query\":\"\"") })
        assertFalse(fixtureLog().contains("/api/apply/"))
    }

    private fun model() = ViewModelProvider(compose.activity)[CareerViewModel::class.java]
    private fun nodes(tag: String) = compose.onAllNodes(hasTestTag(tag)).fetchSemanticsNodes().isNotEmpty()

    private fun selectLanguage(language: String) {
        tapNavigation("navigation-settings")
        compose.waitUntil(10_000) { nodes("settings-list") }
        compose.onNodeWithTag("settings-list").performScrollToNode(hasTestTag("language-$language"))
        compose.onNodeWithTag("language-$language").performClick()
        compose.waitUntil(15_000) {
            runCatching { compose.activity.resources.configuration.locales[0].language == language }.getOrDefault(false)
        }
    }

    private fun tapNavigation(tag: String) {
        val item = compose.onNodeWithTag(tag)
        if (nodes("phone-navigation-scroll")) item.performScrollTo()
        item.performClick()
    }

    private fun clickIn(listTag: String, tag: String) {
        reveal(listTag, hasTestTag(tag))
        compose.onNodeWithTag(tag).performClick()
    }

    private fun reveal(listTag: String, matcher: SemanticsMatcher) {
        val list = compose.onNodeWithTag(listTag)
        for (index in 0..16) {
            if (compose.onAllNodes(matcher).fetchSemanticsNodes().isNotEmpty()) {
                list.performScrollToNode(matcher)
                compose.onNode(matcher).assertIsDisplayed()
                return
            }
            if (runCatching { list.performScrollToIndex(index) }.isFailure) break
            compose.waitForIdle()
        }
        compose.onNode(matcher).assertIsDisplayed()
    }

    private fun fixture(mode: String) {
        val path = if (mode == "reset") "/__fixture/reset" else "/__fixture/mode"
        val connection = URL(BuildConfig.CAREER_ACCEPTANCE_DISCOVERY_ORIGIN + path).openConnection() as HttpsURLConnection
        connection.requestMethod = "POST"
        connection.doOutput = true
        connection.outputStream.use { it.write(mode.toByteArray()) }
        check(connection.responseCode == 204) { "Fixture mode was not accepted." }
        connection.disconnect()
    }

    private fun fixtureLog(): String {
        val connection = URL(BuildConfig.CAREER_ACCEPTANCE_DISCOVERY_ORIGIN + "/__fixture/log").openConnection() as HttpsURLConnection
        val text = connection.inputStream.use { it.readBytes().toString(Charsets.UTF_8) }
        connection.disconnect()
        return text
    }

    private fun statusCount() = fixtureLog().lines().count { it.contains("\"path\":\"/api/auth/status\"") }
}
