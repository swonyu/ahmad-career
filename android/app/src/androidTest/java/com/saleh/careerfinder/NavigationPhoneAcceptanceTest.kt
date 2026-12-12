package com.saleh.careerfinder

import android.app.Instrumentation
import android.content.Intent
import android.os.SystemClock
import android.view.InputDevice
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.accessibility.AccessibilityWindowInfo
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.lifecycle.ViewModelStore
import androidx.test.platform.app.InstrumentationRegistry
import org.json.JSONArray
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.*
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import java.time.Instant
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CopyOnWriteArrayList

/** Native navigation and local-only records under the production theme; all services are synthetic. */
class NavigationPhoneAcceptanceTest {
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()
    private class MemoryStore : PrivateStore {
        val records = ConcurrentHashMap<String, String>()
        override fun read(name: String) = records[name]?.let(::JSONObject)
        override fun write(name: String, value: JSONObject) { records[name] = value.toString() }
        override fun remove(name: String) { records.remove(name) }
        override fun startFreshPreservingExisting() { error("Not part of this fixture") }
    }
    private class Service : CareerService {
        val pairs = CopyOnWriteArrayList<Pair<String, String>>()
        val routes = CopyOnWriteArrayList<String>()
        override suspend fun pair(origin: String, code: String): Connection {
            pairs += origin to code
            return Connection(origin, "navigation-fixture", "synthetic-token", Instant.now().plusSeconds(3600).toString())
        }
        override suspend fun request(connection: Connection, method: String, route: String, body: JSONObject?): JSONObject {
            routes += route
            return when (route) {
                "workspace" -> JSONObject().put("ok", true).put("mode", "test").put("workspaceId", connection.workspaceId)
                    .put("profile", ProfileDraft().apiJson(includeLinkedIn = true).put("revision", 0).put("resume", JSONObject.NULL))
                    .put("jobs", JSONArray()).put("attempts", JSONArray()).put("activePlanIds", JSONArray()).put("recoverablePlans", JSONArray())
                    .put("capabilities", JSONObject().put("liveEnabled", false).put("linkedinProfile", true))
                "session/revoke", "stop" -> JSONObject().put("ok", true)
                else -> error("No application operation is allowed: $method $route")
            }
        }
    }
    private val store = MemoryStore()
    private val service = Service()
    private var owner = ViewModelStore()
    private lateinit var strings: CareerStrings
    private lateinit var model: CareerViewModel
    private lateinit var page: DiscoveryPage
    private val searches = CopyOnWriteArrayList<Pair<DiscoveryFilters, String?>>()
    private var catalogCalls = 0
    private lateinit var publicService: DiscoveryService
    @Before fun showPhone() {
        page = DiscoveryCodec.page(JSONObject(InstrumentationRegistry.getInstrumentation().context.assets.open("discovery-search-v1.json").bufferedReader().use { it.readText() }))
        publicService = object : DiscoveryService {
            override suspend fun sources(): DiscoveryCatalog { catalogCalls++; return DiscoveryCatalog(emptyList(), emptyList(), 4, "Synthetic") }
            override suspend fun search(filters: DiscoveryFilters, cursor: String?): DiscoveryPage { searches += filters to cursor; return page.copy(nextCursor = "old-cursor") }
        }
        createModel()
    }
    private fun createModel() {
        compose.activityRule.scenario.onActivity { activity ->
            strings = phoneAcceptanceStrings(activity)
            model = CareerViewModel(activity.application, store, service, discoveryService = publicService)
            owner.put("navigation-phone", model)
            activity.setContent { PhoneAcceptanceContent { CareerApp(model) } }
        }
        compose.waitUntil(5_000) { model.state.value.loaded && !model.state.value.busy }
    }
    @After fun clearPhone() { compose.runOnIdle { owner.clear() } }
    private fun hideKeyboard(visibleAfterDismiss: String? = null, mayAlreadyBeHidden: Boolean = false) {
        PhoneWindowObservation().use { windows ->
            // FullScreenForm owns a Dialog window, so the activity window token does not
            // necessarily dismiss the IME attached to its focused text field.
            // Text insertion can finish before the real keyboard window appears.
            val deadline = SystemClock.elapsedRealtime() + 5_000
            fun remaining() = (deadline - SystemClock.elapsedRealtime()).coerceAtLeast(1)
            if (!mayAlreadyBeHidden) compose.waitUntil(remaining()) { windows.imeVisible() }
            if (windows.imeVisible()) {
                InstrumentationRegistry.getInstrumentation().sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
                compose.waitUntil(remaining()) { !windows.imeVisible() }
            }
            if (visibleAfterDismiss != null) compose.waitUntil(remaining()) {
                runCatching { compose.onNodeWithText(strings(visibleAfterDismiss)).assertIsDisplayed() }.isSuccess
            }
        }
    }
    private fun capture(name: String, awaitComposeIdle: Boolean = true) {
        if (awaitComposeIdle) compose.waitForIdle()
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        instrumentation.uiAutomation.waitForIdle(500, 3_000)
        val bitmap = checkNotNull(instrumentation.uiAutomation.takeScreenshot())
        val directory = java.io.File(instrumentation.targetContext.cacheDir, "navigation-review-evidence").apply { mkdirs() }
        try { java.io.File(directory, "$name.png").outputStream().use { check(bitmap.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it)) } }
        finally { bitmap.recycle() }
    }
    private fun activeApplicationPackage(): String? = InstrumentationRegistry.getInstrumentation().uiAutomation.windows
        .firstOrNull { it.type == AccessibilityWindowInfo.TYPE_APPLICATION && it.isActive }
        ?.root?.packageName?.toString()
    private fun addJob(): Opportunity {
        compose.runOnIdle { model.addOpportunity("https://example.invalid/navigation-role", "Synthetic care role", "Fixture employer", "", "") {} }
        compose.waitUntil(5_000) { !model.state.value.busy && model.state.value.jobs.size == 1 }
        return model.state.value.jobs.single()
    }
    private fun openRecord(job: Opportunity) {
        compose.onNodeWithTag("jobs-saved-tab").performClick()
        compose.onNodeWithTag("jobs-list").performScrollToNode(hasContentDescription(strings("Application record for ${job.title} at ${job.company}")))
        compose.onNodeWithContentDescription(strings("Application record for ${job.title} at ${job.company}")).performClick()
    }
    private fun stage(label: String) {
        compose.onNodeWithTag("application-record-editor").performScrollToNode(hasContentDescription(strings.format("Application stage: {0}", listOf(strings(label)))))
        compose.onNodeWithContentDescription(strings.format("Application stage: {0}", listOf(strings(label)))).performScrollTo().performClick()
        compose.runOnIdle { assertEquals(label, model.state.value.applicationRecordEditor?.draft?.stage?.label) }
    }
    private fun save() {
        compose.onNodeWithText(strings("Save record on this phone")).performClick()
        compose.waitUntil(5_000) { !model.state.value.busy }
    }

    @Test fun selectingTheCurrentExperienceChipRecordsTheManualChoice() {
        compose.onNodeWithTag("navigation-profile").revealNavigationTab().performClick()
        val list = compose.onNodeWithTag("profile-list")
        list.performScrollToNode(hasText(strings("Add experience and preferences")))
        compose.onNodeWithText(strings("Add experience and preferences")).performClick()
        val any = hasContentDescription(strings.format("Experience level: {0}", listOf(strings("Any"))))
        list.performScrollToNode(any)
        compose.onNode(any).performScrollTo().assertIsSelected().performTouchInput { click() }
        compose.runOnIdle {
            assertEquals("any", model.state.value.profile.experienceLevel)
            assertTrue("A same-value tap is an explicit choice", "experienceLevel" in model.state.value.cvProfile.manualFields)
        }
        capture("manual-any-experience-choice")
    }

    @Test fun typingTheFirstContactAndClearingItKeepsProfileFieldFocus() {
        compose.onNodeWithTag("navigation-profile").revealNavigationTab().performClick()
        val list = compose.onNodeWithTag("profile-list")
        list.performScrollToNode(hasText(strings("Add experience and preferences")))
        compose.onNodeWithText(strings("Add experience and preferences")).performClick()
        val phone = hasText(strings("Phone (optional)")) and hasSetTextAction()
        list.performScrollToNode(phone)
        val phoneField = compose.onNode(phone)
        phoneField.performClick().assertIsFocused()
        // The first character inserts the reusable-contact card above this row.
        phoneField.performTextInput("+")
        compose.waitForIdle()
        phoneField.assertIsFocused()
        phoneField.performTextInput("966500000999")
        compose.runOnIdle { assertEquals("+966500000999", model.state.value.profile.phone) }
        phoneField.performTextClearance()
        compose.waitForIdle()
        phoneField.assertIsFocused()

        val city = hasText(strings("City (optional)")) and hasSetTextAction()
        list.performScrollToNode(city)
        val cityField = compose.onNode(city)
        cityField.performClick().performTextInput("J")
        compose.waitForIdle()
        cityField.assertIsFocused()
        cityField.performTextInput("eddah")
        compose.runOnIdle {
            assertEquals("Jeddah", model.state.value.profile.city)
            assertEquals("", model.state.value.profile.phone)
            assertTrue(service.routes.isEmpty())
            assertTrue(service.pairs.isEmpty())
        }
    }

    @Test fun privateRecord_datesNotesAndFollowUp_areUsableAtLargeText_withoutCreatingAReceipt() {
        val job = addJob(); openRecord(job); stage("Applied")
        compose.runOnIdle { model.editApplicationRecordDraft({ it.copy(appliedDate = "2024-02-29", followUpDate = "2000-01-01") }) }
        compose.onNodeWithTag("application-record-editor").performScrollToNode(hasContentDescription(strings.format("Choose {0}", listOf(strings("Applied date (optional)")))))
        compose.onNodeWithContentDescription(strings.format("Choose {0}", listOf(strings("Applied date (optional)")))).performClick()
        compose.onNodeWithText(strings("Use date")).assertIsDisplayed()
        capture("private-record-date-picker")
        compose.onNodeWithText(strings("Cancel")).performClick()
        assertEquals("2024-02-29", model.state.value.applicationRecordEditor!!.draft.appliedDate)
        compose.onNodeWithContentDescription(strings.format("Choose {0}", listOf(strings("Applied date (optional)")))).performClick()
        compose.onNodeWithText(strings("Use date")).performClick()
        assertEquals("2024-02-29", model.state.value.applicationRecordEditor!!.draft.appliedDate)
        compose.onNodeWithTag("application-record-editor").performScrollToNode(hasText(strings("Private note (optional)")) and hasSetTextAction())
        compose.onNode(hasText(strings("Private note (optional)")) and hasSetTextAction()).performTextInput("Ask about the interview time.")
        hideKeyboard(); capture("private-record-editor")
        assertTrue(model.state.value.applicationRecords.isEmpty())
        save()
        compose.waitUntil(5_000) { model.state.value.applicationRecordEditor == null }
        val record = model.state.value.recordFor(job)!!
        assertEquals("Ask about the interview time.", record.current.record.note)
        assertEquals("2024-02-29", record.current.record.appliedDate)
        assertEquals("2000-01-01", record.current.record.followUpDate)
        assertTrue(job.id in model.state.value.manualApplied)
        compose.onNodeWithTag("jobs-list").performScrollToNode(hasText(strings("Follow-ups")))
        compose.onNodeWithText(strings("Follow-ups")).performClick()
        compose.onNodeWithTag("jobs-list").performScrollToNode(hasText(strings("Follow-up due:"), substring = true))
        compose.onNode(hasText(strings("Follow-up due:"), substring = true)).assertIsDisplayed()
        compose.onNodeWithTag("jobs-list").performScrollToNode(hasTestTag("private-follow-up-date"))
        compose.onNodeWithTag("private-follow-up-date").assertIsDisplayed()
        capture("private-follow-up-list")
        val saved = store.records.getValue("workspace-unpaired")
        compose.onNodeWithTag("jobs-list").performScrollToNode(hasContentDescription(strings("Application record for ${job.title} at ${job.company}")))
        compose.onNodeWithContentDescription(strings("Application record for ${job.title} at ${job.company}")).performClick()
        compose.onNodeWithTag("application-record-editor").performScrollToNode(hasText(strings("Private note (optional)")) and hasSetTextAction())
        compose.onNode(hasText(strings("Private note (optional)")) and hasSetTextAction()).performTextReplacement("Discard this edit")
        hideKeyboard(visibleAfterDismiss = "Close record")
        val closeRecord = compose.onNodeWithText(strings("Close record"))
        assertFullyVisible(closeRecord)
        closeRecord.performClick()
        compose.onNodeWithText(strings("Keep your unfinished record?")).assertIsDisplayed()
        compose.onNodeWithText(strings("Discard unfinished changes")).performClick()
        compose.waitUntil(5_000) { !model.state.value.busy && model.state.value.applicationRecordEditor == null }
        assertEquals(JSONObject(saved).getJSONObject("applicationRecords").toString(), store.read("workspace-unpaired")!!.getJSONObject("applicationRecords").toString())
        assertTrue(model.state.value.recordDrafts.isEmpty())
        assertTrue(model.state.value.receipts.isEmpty()); assertTrue(service.routes.isEmpty())
    }

    @Test fun savedPublicJob_sharePreviewOpensSystemChooser_andCancelKeepsPrivateDetails() = sharePublicJob(false)

    @Test fun keyboardSharePreviewKeepsWarningAndPublicTextReachable() = sharePublicJob(true)

    private fun sharePublicJob(hardwareKeyboard: Boolean) {
        val posting = page.jobs.first()
        compose.runOnIdle { model.addDiscoveredOpportunity(posting) {} }
        compose.waitUntil(5_000) { !model.state.value.busy && model.state.value.jobs.size == 1 }
        val job = model.state.value.jobs.single()
        assertEquals(posting.sourceName, job.sourceName)
        openRecord(job)
        val privateNote = "Private interview note for this phone only"
        val privateCv = "Private-CV.pdf"
        compose.runOnIdle { model.editApplicationRecordDraft({ it.copy(note = privateNote, manualResumeName = privateCv) }) }
        save()
        compose.waitUntil(5_000) { model.state.value.applicationRecordEditor == null }
        assertEquals(privateNote, model.state.value.recordFor(job)!!.current.record.note)
        assertEquals(privateCv, model.state.value.recordFor(job)!!.current.record.manualResumeName)
        val storedBeforeShare = store.records.getValue("workspace-unpaired")

        compose.onNodeWithTag("jobs-list").performScrollToNode(hasTestTag("job-share-open"))
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        if (hardwareKeyboard) {
            instrumentation.sendKeyDownUpSync(KeyEvent.KEYCODE_TAB)
            compose.onNodeWithTag("jobs-list").performScrollToNode(hasTestTag("job-share-open"))
            compose.onNodeWithTag("job-share-open").performClick()
        } else {
            // A real touchscreen event sets the system input mode; View.performClick does not.
            val center = compose.onNodeWithTag("job-share-open").fetchSemanticsNode().boundsInWindow.center
            val down = SystemClock.uptimeMillis()
            for (action in listOf(MotionEvent.ACTION_DOWN, MotionEvent.ACTION_UP)) {
                val event = MotionEvent.obtain(down, SystemClock.uptimeMillis(), action, center.x, center.y, 0)
                    .apply { source = InputDevice.SOURCE_TOUCHSCREEN }
                try { instrumentation.sendPointerSync(event) } finally { event.recycle() }
            }
        }
        compose.runOnIdle {
            assertEquals("The share preview must retain the requested input mode", !hardwareKeyboard,
                compose.activity.window.decorView.isInTouchMode)
        }
        val expected = BoundaryPolicy.jobShareText(job.title, job.company, job.sourceName, job.url)
        compose.onNodeWithTag("job-share-preview").assertTextEquals(expected)
        assertEquals(listOf(job.title, job.company, posting.sourceName, job.url), expected.lines())
        assertFalse(expected.contains(privateNote))
        assertFalse(expected.contains(privateCv))
        compose.onNodeWithText(strings("Review the job details and link below before sharing. Only share public posting links, not personal invitations. Your application record and CV are not included.")).assertIsDisplayed()
        if (hardwareKeyboard) {
            capture("saved-job-share-preview-keyboard")
        } else {
            capture("saved-job-share-preview")
        }

        val ownPackage = instrumentation.targetContext.packageName
        val chooserMonitor = object : Instrumentation.ActivityMonitor() {
            @Volatile var startedChooser: Intent? = null
            override fun onStartActivity(intent: Intent): Instrumentation.ActivityResult? {
                if (intent.action == Intent.ACTION_CHOOSER) startedChooser = Intent(intent)
                return null // Observe the real launch without blocking the system chooser.
            }
        }
        instrumentation.addMonitor(chooserMonitor)
        PhoneWindowObservation().use {
            try {
                compose.onNodeWithTag("job-share-chooser").performClick()
                compose.waitUntil(5_000) { chooserMonitor.startedChooser != null }
                val chooser = requireNotNull(chooserMonitor.startedChooser)
                val chooserPackage = requireNotNull(chooser.resolveActivity(instrumentation.targetContext.packageManager)) {
                    "The Android system chooser must resolve on this emulator"
                }.packageName
                assertNotEquals(ownPackage, chooserPackage)
                compose.waitUntil(5_000) { activeApplicationPackage() == chooserPackage }
                @Suppress("DEPRECATION")
                val send = requireNotNull(chooser.getParcelableExtra<Intent>(Intent.EXTRA_INTENT))
                assertEquals(Intent.ACTION_SEND, send.action)
                assertEquals("text/plain", send.type)
                assertEquals(expected, send.getStringExtra(Intent.EXTRA_TEXT))
                assertEquals(setOf(Intent.EXTRA_TEXT), send.extras?.keySet())
                assertNull(send.data)
                send.clipData?.let { clip ->
                    // Android can migrate EXTRA_TEXT into ClipData while launching a chooser.
                    assertEquals(1, clip.itemCount)
                    assertEquals(1, clip.description.mimeTypeCount)
                    assertEquals("text/plain", clip.description.getMimeType(0))
                    val item = clip.getItemAt(0)
                    assertEquals(expected, item.text?.toString())
                    assertNull(item.htmlText)
                    assertNull(item.uri)
                    assertNull(item.intent)
                }
                capture("saved-job-system-chooser", awaitComposeIdle = false)
            } finally {
                try {
                    if (activeApplicationPackage()?.let { it != ownPackage } == true) {
                        instrumentation.sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
                        compose.waitUntil(5_000) { activeApplicationPackage() == ownPackage }
                    }
                } finally {
                    instrumentation.removeMonitor(chooserMonitor)
                }
            }
        }
        compose.onNodeWithTag("jobs-list").assertIsDisplayed()
        compose.onNodeWithTag("job-share-preview").assertDoesNotExist()
        assertEquals(storedBeforeShare, store.records.getValue("workspace-unpaired"))
        assertEquals(listOf(job), model.state.value.jobs)
        assertTrue(model.state.value.receipts.isEmpty())
        assertTrue(service.routes.isEmpty())
        assertTrue(searches.isEmpty()); assertEquals(0, catalogCalls)
    }

    @Test fun clearingAnAppliedRecord_requiresASeparateConfirmation_andKeepsEarlierHistory() {
        val job = addJob()
        compose.runOnIdle { model.markAppliedElsewhere(job.id, true) }
        compose.waitUntil(5_000) { !model.state.value.busy && job.id in model.state.value.manualApplied }
        openRecord(job); stage("Saved for later")
        val original = store.records.getValue("workspace-unpaired")
        save()
        compose.onNodeWithText(strings("Mark as not applied?")).assertIsDisplayed()
        capture("private-record-correction")
        assertEquals(JSONObject(original).getJSONObject("applicationRecords").toString(), store.read("workspace-unpaired")!!.getJSONObject("applicationRecords").toString())
        compose.onNodeWithText(strings("Keep application record")).performClick()
        assertTrue(job.id in model.state.value.manualApplied)
        assertEquals(JSONObject(original).getJSONObject("applicationRecords").toString(), store.read("workspace-unpaired")!!.getJSONObject("applicationRecords").toString())
        stage("Saved for later"); save()
        compose.onNodeWithText(strings("Mark not applied")).performClick()
        compose.waitUntil(5_000) { !model.state.value.busy && model.state.value.applicationRecordEditor == null }
        assertFalse(job.id in model.state.value.manualApplied)
        assertTrue(model.state.value.recordFor(job)!!.history.any { it.record.appliedElsewhere })
        assertTrue(model.state.value.receipts.isEmpty()); assertTrue(service.routes.isEmpty())
    }

    @Test fun connectionUsesTwoSteps_andPreservesTheChosenCustomAddressUnderAdvanced() {
        val removed = addJob()
        compose.runOnIdle { model.markAppliedElsewhere(removed.id, true) }
        compose.waitUntil(5_000) { !model.state.value.busy && removed.id in model.state.value.manualApplied }
        compose.runOnIdle { model.removeLocalOpportunity(removed.id) }
        compose.waitUntil(5_000) { !model.state.value.busy && model.state.value.jobs.isEmpty() }
        compose.onNodeWithTag("open-settings").performClick()
        compose.onNodeWithTag("settings-list").performScrollToNode(hasTestTag("settings-connection"))
        compose.onNodeWithTag("settings-connection").performClick()
        compose.onNodeWithTag("phone-connection").performScrollToNode(hasText(strings("1. Sign in and get a code")))
        compose.onNodeWithText(strings("1. Sign in and get a code")).assertIsDisplayed()
        compose.onNodeWithTag("phone-connection").performScrollToNode(hasText(strings("Sign in and get a code"), substring = false))
        compose.onNodeWithText(strings("Sign in and get a code")).assertIsDisplayed()
        capture("two-step-connection")
        compose.onNode(hasText(strings("HTTPS service address")) and hasSetTextAction()).assertDoesNotExist()
        compose.onNodeWithTag("phone-connection").performScrollToNode(hasText(strings("Advanced · use another service")))
        compose.onNodeWithText(strings("Advanced · use another service")).performClick()
        compose.onNodeWithTag("phone-connection").performScrollToNode(hasText(strings("HTTPS service address")) and hasSetTextAction())
        compose.onNode(hasText(strings("HTTPS service address")) and hasSetTextAction()).performTextReplacement("https://custom.example.invalid")
        hideKeyboard()
        compose.onNodeWithTag("phone-connection").performScrollToNode(hasText(strings("One-time code")) and hasSetTextAction())
        val codeField = compose.onNode(hasText(strings("One-time code")) and hasSetTextAction())
        // A semantics text action alone does not prove a tap reopens the real IME.
        codeField.performClick()
        codeField.assertIsFocused()
        PhoneWindowObservation().use { windows -> compose.waitUntil(5_000) { windows.imeVisible() } }
        codeField.performTextInput("SYNTHETIC-123")
        hideKeyboard(mayAlreadyBeHidden = true)
        compose.onNodeWithTag("phone-connection").performScrollToNode(hasText(strings("Connect this phone"), substring = false))
        val connect = compose.onNodeWithText(strings("Connect this phone"))
        connect.assertIsEnabled()
        connect.performClick()
        try {
            // Pairing also persists the new workspace and refreshes it from the
            // synthetic service. Hosted emulator storage can exceed five seconds.
            compose.waitUntil(15_000) { !model.state.value.busy && model.state.value.connection != null }
        } catch (_: ComposeTimeoutException) {
            val state = model.state.value
            fail("Synthetic pairing did not settle: busy=${state.busy}, connected=${state.connection != null}, " +
                "error=${state.error}, pairCalls=${service.pairs.size}, workspaceReads=${service.routes.count { it == "workspace" }}")
        }
        assertNull(model.state.value.error)
        assertEquals(listOf("https://custom.example.invalid" to "SYNTHETIC-123"), service.pairs.toList())
        assertTrue(service.routes.all { it == "workspace" })
        compose.onNodeWithTag("open-settings").performClick()
        compose.onNodeWithTag("settings-list").performScrollToNode(hasTestTag("settings-connection"))
        compose.onNodeWithTag("settings-connection").performClick()
        compose.onNodeWithTag("phone-connection").performScrollToNode(hasText(strings("HTTPS service address")) and hasSetTextAction())
        compose.onNode(hasText(strings("HTTPS service address")) and hasSetTextAction()).assertTextContains("https://custom.example.invalid")
        capture("custom-connection-address")
        compose.onNodeWithContentDescription(strings("Close ") + strings("Connect your phone")).performClick()
        compose.onNodeWithTag("navigation-profile").revealNavigationTab().performClick()
        compose.onNodeWithTag("profile-list").performScrollToNode(hasText(strings("Review saved phone draft")))
        compose.onNodeWithText(strings("Review saved phone draft")).performClick()
        compose.onNodeWithTag("phone-import").performScrollToNode(hasText(strings.format("{0} · {1}", listOf(strings("0 saved links"), strings("1 private record")))))
        compose.onNodeWithText(strings.format("{0} · {1}", listOf(strings("0 saved links"), strings("1 private record")))).assertIsDisplayed()
        compose.onNodeWithTag("phone-import").performScrollToNode(hasText(strings("Copy saved links and private records")))
        compose.onNodeWithText(strings("Copy saved links and private records")).performClick()
        capture("record-only-phone-import")
        compose.onNodeWithTag("phone-import").performScrollToNode(hasText(strings("Copy selected drafts")))
        compose.onNodeWithText(strings("Copy selected drafts")).performClick()
        compose.waitUntil(5_000) { !model.state.value.busy && model.state.value.phoneImport == null }
        assertTrue(model.state.value.jobs.isEmpty())
        assertTrue(model.state.value.unbookmarkedRecords.single().appliedElsewhere)
        assertTrue(model.state.value.receipts.isEmpty())
        assertTrue(searches.isEmpty()); assertEquals(0, catalogCalls)
    }

    @Test fun settingsAppearance_survivesActivityRecreation_withoutChangingWorkspaceOrCallingService() {
        val preferences = compose.activity.getSharedPreferences(APPEARANCE_PREFERENCES, android.content.Context.MODE_PRIVATE)
        val previous = preferences.getString(APPEARANCE_KEY, null)
        try {
            compose.runOnIdle { preferences.edit().remove(APPEARANCE_KEY).commit() }
            val job = addJob()
            val scope = model.state.value.privateScope
            compose.onNodeWithTag("open-settings").performClick()
            compose.onNodeWithTag("settings-list").performScrollToNode(hasTestTag("appearance-system"))
            compose.onNodeWithTag("appearance-system").assertIsSelected()
            compose.onNodeWithTag("settings-list").performScrollToNode(hasTestTag("appearance-dark"))
            compose.onNodeWithTag("appearance-dark").performClick().assertIsSelected()
            assertEquals("dark", preferences.getString(APPEARANCE_KEY, null))
            capture("settings-dark")
            compose.runOnIdle { owner.clear(); owner = ViewModelStore() }
            compose.activityRule.scenario.recreate()
            createModel()
            compose.onNodeWithTag("navigation-settings").revealNavigationTab().performClick().assertIsSelected()
            compose.onNodeWithTag("settings-list").performScrollToNode(hasTestTag("appearance-dark"))
            compose.onNodeWithTag("appearance-dark").assertIsSelected()
            assertEquals(scope, model.state.value.privateScope)
            assertEquals(job, model.state.value.jobs.single())
            compose.onNodeWithTag("settings-list").performScrollToNode(hasTestTag("appearance-light"))
            compose.onNodeWithTag("appearance-light").performClick().assertIsSelected()
            capture("settings-light")
            compose.onNodeWithTag("settings-list").performScrollToNode(hasTestTag("appearance-system"))
            compose.onNodeWithTag("appearance-system").performClick().assertIsSelected()
            compose.onNodeWithTag("navigation-profile").revealNavigationTab().performClick()
            compose.onNodeWithTag("profile-list").assertIsDisplayed()
            assertTrue(service.pairs.isEmpty()); assertTrue(service.routes.isEmpty())
            assertTrue(searches.isEmpty()); assertEquals(0, catalogCalls)
        } finally {
            compose.runOnIdle {
                preferences.edit().apply { if (previous == null) remove(APPEARANCE_KEY) else putString(APPEARANCE_KEY, previous) }.commit()
            }
        }
    }

    @Test fun recreatedPhoneKeepsPrivateRolesAndSavedLinksWhileHidingEarlierBoardResults() {
        compose.runOnIdle {
            model.editProfile { it.copy(firstName = "Fixture", targetRoles = "research, care", targetCountries = "JP") }
            model.saveProfile()
        }
        compose.waitUntil(5_000) { !model.state.value.busy && !model.state.value.profileDirty }
        val job = addJob()
        val filters = DiscoveryFilters(query = "care", sources = page.sources.map { it.id })
        val snapshot = DiscoverySnapshotCodec.encode(DiscoverySnapshot(filters, filters, page))
        store.write("search-unpaired", snapshot)

        compose.runOnIdle { owner.clear(); owner = ViewModelStore() }
        createModel()
        compose.waitUntil(5_000) {
            !model.discovery.state.value.restoringSearch && model.discovery.state.value.filters.query == "care"
        }
        assertFalse(model.discovery.state.value.searchRestoreBlocked)
        assertTrue(model.discovery.state.value.jobs.isEmpty())
        assertEquals(snapshot.toString(), store.read("search-unpaired")?.toString())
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
        compose.onNodeWithText(strings("Previous results")).assertDoesNotExist()
        compose.onNodeWithText(strings("Search again")).assertDoesNotExist()
        for (posting in page.jobs) compose.onNodeWithText(posting.title).assertDoesNotExist()
        compose.onNodeWithTag("discovery.profileRoles").assertDoesNotExist()
        capture("board-search-unavailable-after-recreation")

        val openSaved = hasText(strings("Open Saved")) and hasClickAction()
        list.performScrollToNode(openSaved)
        val savedAction = compose.onNode(openSaved)
        assertFullyVisible(savedAction)
        savedAction.performTouchInput { click() }
        compose.onNodeWithTag("jobs-saved-tab").assertIsSelected()
        compose.onNodeWithTag("jobs-list").performScrollToNode(hasText(job.title))
        compose.onNodeWithText(job.title).assertIsDisplayed()

        compose.onNodeWithTag("navigation-profile").revealNavigationTab().performClick()
        val profile = compose.onNodeWithTag("profile-list")
        val preferences = hasText(strings("Add experience and preferences")) and hasClickAction()
        profile.performScrollToNode(preferences)
        compose.onNode(preferences).performScrollTo().performClick()
        val roles = hasText(strings("Roles you want (separate with commas)")) and hasSetTextAction()
        profile.performScrollToNode(roles)
        compose.onNode(roles).assertIsDisplayed().assertTextContains("research, care")
        capture("private-profile-roles-after-recreation")
        assertTrue(searches.isEmpty())
        assertEquals(0, catalogCalls)
        assertTrue(service.routes.isEmpty())
        assertTrue(service.pairs.isEmpty())
    }
}
