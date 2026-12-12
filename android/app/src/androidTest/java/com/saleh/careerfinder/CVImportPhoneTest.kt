package com.saleh.careerfinder

import android.app.Application
import android.graphics.Paint
import android.graphics.pdf.PdfDocument
import android.net.Uri
import android.util.Base64
import androidx.lifecycle.ViewModelStore
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.async
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.*
import org.junit.Test
import org.junit.Rule
import org.junit.rules.Timeout
import org.junit.runner.RunWith
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.time.Instant
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import kotlin.coroutines.Continuation
import kotlin.coroutines.resume
import kotlin.coroutines.suspendCoroutine

/** Exercises the real import, local PDF reader, workspace codec and ViewModel with synthetic data. */
@RunWith(AndroidJUnit4::class)
class CVImportPhoneTest {
    @get:Rule val deadline: Timeout = Timeout.seconds(15)
    private val app = InstrumentationRegistry.getInstrumentation().targetContext.applicationContext as Application
    private val connection = Connection("https://workspace.example.org", "synthetic-b", "test-session-only",
        Instant.now().plusSeconds(3600).toString())
    private val files = mutableListOf<File>()
    private val owners = mutableMapOf<CareerViewModel, ViewModelStore>()
    private val disk = Store()
    private val service = Service(connection)
    private val feed = Feed()

    private class Store : PrivateStore {
        val rows = ConcurrentHashMap<String, String>()
        val commits = CopyOnWriteArrayList<Pair<String, String>>()
        @Volatile var rejectSHA: String? = null
        @Volatile var afterWrite: ((String, JSONObject) -> Unit)? = null
        override fun read(name: String): JSONObject? = rows[name]?.let(::JSONObject)
        override fun write(name: String, value: JSONObject) {
            requirePrivateCapacity(value)
            val cvSHA = value.optJSONObject("cvProfile")?.optString("sourceSHA256")
            if (rejectSHA != null && cvSHA == rejectSHA) throw IOException("Synthetic private write failure")
            val serialized = value.toString()
            rows[name] = serialized
            commits.add(name to serialized)
            afterWrite?.invoke(name, value)
        }
        override fun remove(name: String) { rows.remove(name) }
        override fun names(): Set<String> = rows.keys.toSet()
        override fun startFreshPreservingExisting() = error("No reset in this fixture")
    }

    private class Service(private val fixtureConnection: Connection) : CareerService {
        val calls = CopyOnWriteArrayList<String>()
        var workspaceProfile = ProfileDraft()
        var workspaceGate: CompletableDeferred<Unit>? = null
        val workspaceEntered = CompletableDeferred<Unit>()
        val workspaceReturned = CompletableDeferred<Unit>()
        override suspend fun pair(origin: String, code: String) = fixtureConnection
        override suspend fun request(connection: Connection, method: String, route: String, body: JSONObject?): JSONObject {
            calls.add("$method $route")
            check(method == "GET" && route == "workspace" && body == null)
            val response = JSONObject().put("workspaceId", connection.workspaceId).put("mode", "local")
                .put("profile", workspaceProfile.apiJson().put("revision", workspaceProfile.revision)
                    .put("resume", workspaceProfile.resume?.metadata() ?: JSONObject.NULL))
                .put("jobs", JSONArray()).put("attempts", JSONArray()).put("activePlanIds", JSONArray())
                .put("recoverablePlans", JSONArray()).put("capabilities", JSONObject().put("liveEnabled", false))
            workspaceGate?.let {
                workspaceEntered.complete(Unit)
                it.await()
                workspaceReturned.complete(Unit)
            }
            return response
        }
    }

    private class Delivery(val titles: List<String>, private val next: Continuation<CVFeedPage?>,
        val returned: CompletableDeferred<Unit>) {
        private val resumed = AtomicBoolean()
        fun finish(page: CVFeedPage?) { if (resumed.compareAndSet(false, true)) next.resume(page) }
    }

    private class Feed : DiscoveryService {
        val calls = CopyOnWriteArrayList<List<String>>()
        val boardCalls = AtomicInteger()
        val held = Channel<Delivery>(Channel.UNLIMITED)
        val outstanding = CopyOnWriteArrayList<Delivery>()
        var hold = false
        var atRead: () -> Unit = {}
        override suspend fun sources(): DiscoveryCatalog { boardCalls.incrementAndGet(); error("Retired board route") }
        override suspend fun search(filters: DiscoveryFilters, cursor: String?): DiscoveryPage {
            boardCalls.incrementAndGet(); error("Retired board route")
        }
        override suspend fun saudiCV(titles: List<String>): CVFeedPage? {
            calls.add(titles.toList())
            atRead()
            if (!hold) return page(titles.singleOrNull() ?: "Broad listing")
            val returned = CompletableDeferred<Unit>()
            // A deliberately uncooperative read can return after the owning job was cancelled.
            val page = suspendCoroutine<CVFeedPage?> { next ->
                val delivery = Delivery(titles.toList(), next, returned)
                outstanding.add(delivery)
                check(held.trySend(delivery).isSuccess)
            }
            returned.complete(Unit)
            return page
        }

        companion object {
            fun page(title: String): CVFeedPage {
                val slug = title.lowercase(java.util.Locale.ROOT).replace(' ', '-')
                val stamp = Instant.now().toString()
                val job = DiscoveredJob("headcount:sa:$slug", "headcount:sa", "Headcount Labs", "headcount",
                    title, "", "https://jobs.example.org/$slug", "Riyadh", "SA", null, "", stamp, null, stamp, false, false)
                return CVFeedPage(listOf(job), limited = false)
            }
        }
    }

    private suspend fun <T> main(block: () -> T): T = withContext(Dispatchers.Main.immediate) { block() }
    private suspend fun open(): CareerViewModel {
        val vm = main {
            CareerViewModel(app, disk, service, feed, waitForPoll = { awaitCancellation() }).also { vm ->
                owners[vm] = ViewModelStore().apply { put("cv-import", vm) }
            }
        }
        vm.state.first { it.loaded && !it.busy }
        assertFalse("Private workspace must open", vm.state.value.storageBlocked)
        return vm
    }

    private suspend fun close(vm: CareerViewModel) = main {
        vm.setForeground(false)
        owners.remove(vm)?.clear()
    }

    private fun document(role: String, person: String = "Ava Vale") = documentLines(
        listOf("Full name: $person", "Email: ava@example.test", "City: Riyadh", "Country: Saudi Arabia",
            "Professional headline: $role", "Skills: Kotlin, SQL"))

    private fun documentLines(lines: List<String>): File {
        val pdf = PdfDocument()
        val bytes = try {
            val page = pdf.startPage(PdfDocument.PageInfo.Builder(612, 792, 1).create())
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { textSize = 20f }
            lines.forEachIndexed { i, line ->
                page.canvas.drawText(line, 30f, 58f + 43f * i, paint)
            }
            pdf.finishPage(page)
            ByteArrayOutputStream().use { pdf.writeTo(it); it.toByteArray() }
        } finally { pdf.close() }
        return File.createTempFile("cv-import-fixture-", ".pdf", app.cacheDir).also { it.writeBytes(bytes); files += it }
    }

    private suspend fun choose(vm: CareerViewModel, file: File) = main {
        val scope = vm.state.value.privateScope
        vm.choosePDF(Uri.fromFile(file), scope, checkNotNull(vm.beginCVImport()))
    }

    private suspend fun completed(vm: CareerViewModel, sha: String): CareerUiState {
        val state = vm.state.first {
            !it.busy && (it.storageBlocked || it.error != null ||
                it.profile.resume?.sha256 == sha && it.cvSearch.sourceSHA256 == sha && it.cvSearch.attempted && !it.cvSearch.loading)
        }
        assertFalse("Unexpected private storage failure", state.storageBlocked)
        assertNull(state.error)
        assertNull(state.cvSearch.error)
        assertTrue("Expected a current licensed posting", state.cvSearch.jobs.isNotEmpty())
        return state
    }

    @After fun cleanup() {
        try {
            runBlocking { main {
                owners.values.forEach(ViewModelStore::clear)
                owners.clear()
                feed.outstanding.forEach { it.finish(null) }
                feed.held.close()
            } }
        } finally { files.forEach(File::delete) }
        assertTrue("Unexpected service call: ${service.calls}", service.calls.all { it == "GET workspace" })
        assertEquals("Retired discovery routes", 0, feed.boardCalls.get())
    }

    @Test fun engineeringHeaderImportsNativeFactsAndAutomaticallySearchesWithoutOverwritingManualContacts() = runBlocking {
        val vm = open()
        main {
            vm.setForeground(true)
            vm.editProfile { it.copy(city = "Jeddah", phone = "+966 500000999") }
            vm.editProfile { it.copy(phone = "") }
        }
        val role = "Software Engineer | Python / Kotlin"
        val pdf = documentLines(listOf("Mira Quill", role, "Riyadh, Saudi Arabia", "mira@example.org",
            "+966 500000222", "Skills: Python, Kotlin"))
        val sha = BoundaryPolicy.sha256(pdf.readBytes())
        choose(vm, pdf)
        val state = completed(vm, sha)
        assertEquals(listOf(listOf("Software Engineer")), feed.calls.toList())
        assertEquals("Mira", state.profile.firstName); assertEquals("Quill", state.profile.lastName)
        assertEquals(role, state.profile.headline); assertEquals("mira@example.org", state.profile.email)
        assertEquals("Jeddah", state.profile.city); assertEquals("", state.profile.phone)
        assertEquals("SA", state.profile.country); assertEquals("any", state.profile.experienceLevel)
        assertTrue(state.cvProfile.manualFields.containsAll(setOf("city", "phone")))
        assertEquals(listOf("Software Engineer"), state.cvProfile.queryTitles)
        val saved = WorkspaceStorage.decode(disk.read(state.privateScope), null)
        assertEquals(state.profile, saved.profile); assertEquals(state.cvProfile, saved.cvProfile)
        assertTrue(service.calls.isEmpty())
    }

    @Test fun explicitAnySurvivesNewCVAndPrivateReopenWhileUnknownPreferencesCanFill() = runBlocking {
        val vm = open()
        main {
            vm.setForeground(true)
            vm.editProfile("city") { it.copy(city = "Jeddah") }
            vm.editProfile("experienceLevel") { it.copy(experienceLevel = "any") }
        }
        val pdf = documentLines(listOf("Full name: Aya Vale", "City: Riyadh", "Country: Saudi Arabia",
            "Professional headline: Software Engineer", "Experience level: Senior", "Work preferences: Hybrid"))
        val sha = BoundaryPolicy.sha256(pdf.readBytes())
        choose(vm, pdf)
        val imported = completed(vm, sha)
        assertEquals("Jeddah", imported.profile.city)
        assertEquals("any", imported.profile.experienceLevel)
        assertEquals(setOf("hybrid"), imported.profile.workModes)
        assertTrue(imported.cvProfile.manualFields.containsAll(setOf("city", "experienceLevel")))
        close(vm)
        val reopened = open()
        assertEquals(imported.profile, reopened.state.value.profile)
        assertEquals(imported.cvProfile, reopened.state.value.cvProfile)
    }

    @Test fun confirmedFileSnapshotKeepsBlankEmailAfterSavedPDFReadAndReopen() = runBlocking {
        val pdf = document("Software Engineer")
        val bytes = pdf.readBytes()
        val sha = BoundaryPolicy.sha256(bytes)
        val profile = ProfileDraft(firstName = "Saved", email = "", resume = Resume("Snapshot CV.pdf",
            bytes.size.toLong(), sha, Base64.encodeToString(bytes, Base64.NO_WRAP)))
        val backup = File.createTempFile("cv-snapshot-", ".json", app.cacheDir).also {
            it.writeText(WorkspaceTransfer.export(CareerUiState(profile = profile), null, true).toString())
            files += it
        }
        val vm = open()
        main { vm.inspectWorkspaceImport(Uri.fromFile(backup), vm.state.value.privateScope) }
        val preview = vm.state.first { !it.busy && it.workspaceImport != null }.workspaceImport!!
        main { vm.importWorkspace(preview.token, true, true, false, false) }
        vm.state.first { !it.busy && it.workspaceImport == null }
        assertNull(vm.state.value.error)
        assertEquals(CVProfilePolicy.fields, vm.state.value.cvProfile.manualFields)
        close(vm)
        val reopened = open()
        main { reopened.setForeground(true); reopened.readSavedCV() }
        val reread = completed(reopened, sha)
        assertEquals("", reread.profile.email)
        assertEquals("Saved", reread.profile.firstName)
        assertEquals(profile.resume, reread.profile.resume)
        val persisted = WorkspaceStorage.decode(disk.read(reread.privateScope), null)
        assertEquals(reread.profile, persisted.profile)
        assertEquals(CVProfilePolicy.fields, persisted.cvProfile.manualFields)
        assertTrue(service.calls.isEmpty())
    }

    @Test fun copyingPhoneProfilePreservesManualClearAndUntouchedCVFactsOnReplacement() = runBlocking {
        val guest = open()
        main { guest.setForeground(true) }
        val firstPDF = document("Software Engineer")
        choose(guest, firstPDF)
        completed(guest, BoundaryPolicy.sha256(firstPDF.readBytes()))
        main { guest.editProfile("email") { it.copy(email = "") }; guest.saveProfile() }
        guest.state.first { !it.busy && !it.profileDirty }
        close(guest)
        val original = checkNotNull(disk.rows["workspace-unpaired"])
        disk.write("connection", connection.toJson())
        val connected = open()
        main { connected.inspectPhoneDraft() }
        connected.state.first { !it.busy && it.phoneImport != null }
        main { connected.importPhoneDraft(true, false) }
        connected.state.first { !it.busy && it.phoneImport == null }
        assertNull(connected.state.value.error)
        assertTrue("email" in connected.state.value.cvProfile.manualFields)
        assertEquals("Ava", connected.state.value.cvProfile.filled["firstName"])
        val nextPDF = document("Data Analyst", "Bea Example")
        main { connected.setForeground(true) }
        choose(connected, nextPDF)
        val replaced = completed(connected, BoundaryPolicy.sha256(nextPDF.readBytes()))
        assertEquals("", replaced.profile.email)
        assertEquals("Bea", replaced.profile.firstName)
        assertEquals("Data Analyst", replaced.profile.headline)
        assertEquals(original, disk.rows["workspace-unpaired"])
    }

    @Test fun aPhoneDraftWithOnlyAManualClearCanBeReviewedAndCopiedPrivately() = runBlocking {
        val blank = ProfileDraft()
        val ownership = CVProfileState().edited(blank.copy(email = "typed@example.test"), blank)
        val saved = WorkspaceStorage.encode(CareerUiState(profile = blank, cvProfile = ownership)).toString()
        disk.rows["workspace-unpaired"] = saved
        disk.write("connection", connection.toJson())
        val vm = open()
        main { vm.inspectPhoneDraft() }
        val preview = vm.state.first { !it.busy }.phoneImport
        assertNotNull("An explicit clear is a saved phone draft", preview)
        assertEquals(ownership, preview!!.cvProfile)
        main { vm.importPhoneDraft(true, false) }
        vm.state.first { !it.busy && it.phoneImport == null }
        assertNull(vm.state.value.error)
        assertEquals("", vm.state.value.profile.email)
        assertTrue("email" in vm.state.value.cvProfile.manualFields)
        assertEquals(saved, disk.rows["workspace-unpaired"])
        assertTrue(service.calls.all { it == "GET workspace" })
    }

    @Test fun importFillsPrivateDraftStartsFeedAndRestoresSavedPosting() = runBlocking {
        disk.write("connection", connection.toJson())
        val vm = open()
        val key = vm.state.value.privateScope
        main {
            vm.setForeground(true)
            vm.editProfile { it.copy(city = "Jeddah", phone = "+966 500000111") }
        }
        val pdf = document("Software Engineer")
        val bytes = pdf.readBytes()
        val sha = BoundaryPolicy.sha256(bytes)
        val durableSHAAtRead = CopyOnWriteArrayList<String>()
        feed.atRead = { durableSHAAtRead.add(disk.read(key)?.optJSONObject("cvProfile")?.optString("sourceSHA256").orEmpty()) }
        choose(vm, pdf)
        val imported = completed(vm, sha)
        assertEquals(listOf(listOf("Software Engineer")), feed.calls.toList())
        assertEquals(listOf(sha), durableSHAAtRead.toList())
        assertEquals("Ava", imported.profile.firstName); assertEquals("Vale", imported.profile.lastName)
        assertEquals("ava@example.test", imported.profile.email); assertEquals("Software Engineer", imported.profile.headline)
        assertEquals("SA", imported.profile.country); assertEquals("Jeddah", imported.profile.city)
        assertEquals("+966 500000111", imported.profile.phone)
        assertEquals(1, imported.cvProfile.queryPrivacyRevision)
        assertEquals("ava@example.test", imported.cvProfile.filled["email"])
        assertFalse(imported.cvProfile.filled.containsKey("city"))
        assertEquals(listOf("Software Engineer"), imported.cvProfile.queryTitles)
        val persisted = WorkspaceStorage.decode(checkNotNull(disk.read(key)), connection)
        assertEquals(imported.profile, persisted.profile)
        assertEquals(imported.cvProfile, persisted.cvProfile)
        assertArrayEquals(bytes, Base64.decode(checkNotNull(persisted.profile.resume?.dataBase64), Base64.NO_WRAP))
        for ((name, record) in disk.commits) if (name == key) {
            val snapshot = WorkspaceStorage.decode(JSONObject(record), connection)
            assertEquals("PDF and projection appear in the same commit", snapshot.profile.resume?.sha256 == sha,
                snapshot.cvProfile.sourceSHA256 == sha)
        }
        val event = checkNotNull(imported.cvImportEvent)
        val saved = CompletableDeferred<Unit>()
        main {
            vm.acknowledgeCVImport(event)
            vm.addDiscoveredOpportunity(imported.cvSearch.jobs.single()) { saved.complete(Unit) }
        }
        saved.await()
        val savedJob = vm.state.first { !it.busy && it.jobs.isNotEmpty() }.jobs.single()
        assertTrue(savedJob.isPrivateCVListing()); assertEquals("", savedJob.company)
        val identity = BoundaryPolicy.jobIdentity(savedJob.url)
        main {
            vm.openApplicationRecord(savedJob)
            vm.editApplicationRecordDraft({ it.copy(note = "Private synthetic follow-up note") })
            vm.saveApplicationRecord()
        }
        vm.state.first { !it.busy && identity in it.applicationRecords }
        main { vm.removeLocalOpportunity(savedJob.id) }
        vm.state.first { !it.busy && it.jobs.isEmpty() }
        main { vm.restoreRecordedOpportunity(identity, key) }
        val restored = vm.state.first { !it.busy }
        assertNull("The licensed bookmark must be restorable", restored.error)
        val restoredJob = restored.jobs.single()
        assertTrue(restoredJob.isPrivateCVListing())
        assertEquals("", restoredJob.company)
        assertEquals(savedJob.sourceName, restoredJob.sourceName)
        assertEquals("Private synthetic follow-up note", restored.applicationRecords.getValue(identity).current.record.note)
        main { vm.syncOpportunity(restoredJob) }
        vm.state.first { !it.busy && it.error != null }
        close(vm)
        val reopened = open()
        assertNull(reopened.state.value.cvImportEvent)
        assertEquals(listOf(restoredJob), reopened.state.value.jobs)
        assertEquals("Private synthetic follow-up note", reopened.state.value.applicationRecords.getValue(identity).current.record.note)
        assertEquals(persisted.profile, reopened.state.value.profile)
        assertEquals(persisted.cvProfile, reopened.state.value.cvProfile)
        feed.hold = true
        // Activity.onStart and CareerApp's loaded-state effect both request an automatic search.
        main { reopened.setForeground(true); reopened.searchCV() }
        val reload = feed.held.receive()
        assertEquals(listOf("Software Engineer"), reload.titles)
        assertEquals("Concurrent automatic reads must coalesce", 2, feed.calls.size)
        main { reload.finish(Feed.page("Software Engineer")) }
        val refreshed = completed(reopened, sha)
        assertNull(refreshed.cvImportEvent)
        assertEquals(listOf(listOf("Software Engineer"), listOf("Software Engineer")), feed.calls.toList())
        assertEquals(listOf(sha, sha), durableSHAAtRead.toList())
    }

    @Test fun rejectedMalformedPDFKeepsWorkspaceAndAllowsValidReplacementInTheSameProcess() = runBlocking {
        val vm = open()
        main { vm.setForeground(true) }
        val first = document("Software Engineer")
        val firstBytes = first.readBytes()
        val firstSHA = BoundaryPolicy.sha256(firstBytes)
        choose(vm, first)
        val before = completed(vm, firstSHA)
        val scope = before.privateScope
        val savedBefore = disk.rows[scope]
        val malformed = File.createTempFile("cv-malformed-fixture-", ".pdf", app.cacheDir).also {
            it.writeText("%PDF-1.7\nno pages")
            files += it
        }
        choose(vm, malformed)
        val rejected = vm.state.first { !it.busy && it.error != null }
        assertFalse(rejected.storageBlocked)
        assertEquals(before.profile, rejected.profile)
        assertEquals(before.cvProfile, rejected.cvProfile)
        assertEquals(before.cvSearch, rejected.cvSearch)
        assertEquals("A rejected file cannot rewrite the private workspace", savedBefore, disk.rows[scope])
        assertArrayEquals(firstBytes, Base64.decode(checkNotNull(rejected.profile.resume?.dataBase64), Base64.NO_WRAP))

        val replacement = document("Accountant", "Bea Vale")
        val replacementBytes = replacement.readBytes()
        val replacementSHA = BoundaryPolicy.sha256(replacementBytes)
        choose(vm, replacement)
        val restored = completed(vm, replacementSHA)
        assertEquals("Bea", restored.profile.firstName)
        assertEquals(listOf("Accountant"), restored.cvProfile.queryTitles)
        val durable = WorkspaceStorage.decode(checkNotNull(disk.read(scope)), null)
        assertEquals(restored.profile, durable.profile)
        assertEquals(restored.cvProfile, durable.cvProfile)
        assertArrayEquals(replacementBytes, Base64.decode(checkNotNull(durable.profile.resume?.dataBase64), Base64.NO_WRAP))
        assertEquals(listOf(listOf("Software Engineer"), listOf("Accountant")), feed.calls.toList())
        assertTrue(service.calls.isEmpty())
    }

    @Test fun pickerTicketCannotSurviveGuestToConnectedToGuest() = runBlocking {
        val vm = open()
        val guest = vm.state.value.privateScope
        val ticket = main { checkNotNull(vm.beginCVImport()) }
        main { vm.pair(connection.origin, "fixture") {} }
        vm.state.first { !it.busy && it.connection == connection }
        main { vm.removeConnectionLocally(connection) }
        vm.state.first { !it.busy && it.connection == null && it.privateScope == guest }
        val file = document("Software Engineer")
        main { vm.setForeground(true); vm.choosePDF(Uri.fromFile(file), guest, ticket) }
        val rejected = vm.state.first { !it.busy && it.error != null }
        assertTrue(rejected.error.orEmpty().contains("workspace changed", ignoreCase = true))
        assertNull(rejected.profile.resume); assertNull(rejected.cvProfile.sourceSHA256)
        assertNull(rejected.cvImportEvent); assertTrue(feed.calls.isEmpty())
        assertNull(WorkspaceStorage.decode(disk.read(guest), null).profile.resume)
    }

    @Test fun completedOldReadsCannotPublishAfterReplacementOrRemoval() = runBlocking {
        val vm = open()
        feed.hold = true
        main { vm.setForeground(true) }
        val first = document("Software Engineer")
        val second = document("Accountant", "Tess Vale")
        choose(vm, first)
        val old = feed.held.receive()
        vm.state.first { !it.busy && it.cvSearch.loading }
        choose(vm, second)
        val fresh = feed.held.receive()
        val secondSHA = BoundaryPolicy.sha256(second.readBytes())
        vm.state.first { !it.busy && it.cvSearch.loading && it.cvSearch.sourceSHA256 == secondSHA }
        assertEquals(listOf("Software Engineer"), old.titles); assertEquals(listOf("Accountant"), fresh.titles)
        main { old.finish(Feed.page("Old result")) }
        old.returned.await()
        main {
            assertEquals(secondSHA, vm.state.value.cvSearch.sourceSHA256)
            assertTrue(vm.state.value.cvSearch.loading); assertTrue(vm.state.value.cvSearch.jobs.isEmpty())
            assertEquals("Tess", vm.state.value.profile.firstName)
            vm.removePDF()
        }
        vm.state.first { it.profile.removeResume && it.profile.resume == null }
        main { fresh.finish(Feed.page("Removed result")) }
        fresh.returned.await()
        main {
            assertNull(vm.state.value.cvSearch.sourceSHA256); assertTrue(vm.state.value.cvSearch.jobs.isEmpty())
            assertNull(vm.state.value.cvProfile.sourceSHA256)
        }
        assertEquals(2, feed.calls.size)
    }

    @Test fun failedReplacementRetainsBytesFactsAndQueries() = runBlocking {
        val vm = open()
        main { vm.setForeground(true) }
        val first = document("Software Engineer")
        choose(vm, first)
        val original = completed(vm, BoundaryPolicy.sha256(first.readBytes()))
        val key = original.privateScope
        val stored = checkNotNull(disk.rows[key])
        val replacement = document("Accountant", "Tess Vale")
        disk.rejectSHA = BoundaryPolicy.sha256(replacement.readBytes())
        choose(vm, replacement)
        val failed = vm.state.first { it.storageBlocked && !it.busy }
        assertEquals(original.profile, failed.profile); assertEquals(original.cvProfile, failed.cvProfile)
        assertEquals(original.cvSearch, failed.cvSearch); assertEquals(stored, disk.rows[key])
        assertEquals(listOf(listOf("Software Engineer")), feed.calls.toList())
    }

    private suspend fun reread(unknownRevision: Boolean) {
        val file = document("Software Engineer")
        val bytes = file.readBytes()
        val sha = BoundaryPolicy.sha256(bytes)
        val resume = Resume("old.pdf", bytes.size.toLong(), sha, Base64.encodeToString(bytes, Base64.NO_WRAP))
        val initial = CareerUiState(profile = ProfileDraft(city = "Jeddah", resume = resume))
        val json = WorkspaceStorage.encode(initial)
        if (unknownRevision) json.put("cvProfile", CVProfileState(sourceSHA256 = sha, queryPrivacyRevision = 99,
            queryTitles = listOf("Accountant Synthetic Person"), hasText = true).json())
        else json.remove("cvProfile")
        disk.write(initial.privateScope, json)
        val vm = open()
        main { vm.setForeground(true); vm.searchCV() }
        assertEquals(if (unknownRevision) 99 else 1, vm.state.value.cvProfile.queryPrivacyRevision)
        assertFalse(vm.state.value.cvSearch.attempted); assertTrue(feed.calls.isEmpty())
        assertNull(vm.state.value.cvImportEvent)
        main { vm.readSavedCV() }
        val repaired = completed(vm, sha)
        assertEquals(1, repaired.cvProfile.queryPrivacyRevision); assertEquals("Jeddah", repaired.profile.city)
        assertEquals("ava@example.test", repaired.profile.email); assertEquals(sha, repaired.profile.resume?.sha256)
        assertEquals(listOf(listOf("Software Engineer")), feed.calls.toList())
        assertEquals(repaired.cvProfile, WorkspaceStorage.decode(checkNotNull(disk.read(initial.privateScope)), null).cvProfile)
    }

    @Test fun unknownQueryRevisionRequiresExplicitLocalReread() = runBlocking { reread(true) }
    @Test fun legacyPrivatePDFRequiresExplicitLocalReread() = runBlocking { reread(false) }

    @Test fun failedPDFReadPreservesPendingManualEditOnReopen() = runBlocking {
        val vm = open()
        val scope = vm.state.value.privateScope
        val manualName = "Una Example"
        val missing = File(app.cacheDir, "absent-cv-${java.util.UUID.randomUUID()}.pdf")
        assertFalse(missing.exists())
        val committed = CountDownLatch(1)
        disk.afterWrite = { name, value ->
            if (name == scope && value.optJSONObject("profile")?.optString("firstName") == manualName) {
                committed.countDown()
            }
        }
        try {
            main {
                vm.setForeground(true)
                vm.editProfile { it.copy(firstName = manualName) }
                vm.choosePDF(Uri.fromFile(missing), scope, checkNotNull(vm.beginCVImport()))
            }
            val failed = vm.state.first { !it.busy && it.error != null }
            assertFalse(failed.storageBlocked)
            assertNull(failed.profile.resume)
            assertNull(failed.cvImportEvent)
            assertEquals(manualName, failed.profile.firstName)
            // Observe the queued save before backgrounding or closing can flush it.
            assertTrue("The manual edit never reached private storage", committed.await(5, TimeUnit.SECONDS))
        } finally {
            disk.afterWrite = null
        }
        close(vm)
        val reopened = open().state.value
        assertEquals(manualName, reopened.profile.firstName)
        assertTrue(reopened.profileDirty)
        assertTrue("firstName" in reopened.cvProfile.manualFields)
        assertNull(reopened.profile.resume)
        assertNull(reopened.cvProfile.sourceSHA256)
        assertTrue(feed.calls.isEmpty())
        assertTrue(service.calls.isEmpty())
    }

    @Test fun restoringOpportunityDraftKeepsFeedCompletedDuringPrivateWrite() = runBlocking {
        val draft = OpportunityDraft(title = "Fictional saved draft")
        val pdf = document("Software Engineer").readBytes()
        val sha = BoundaryPolicy.sha256(pdf)
        val resume = Resume("Synthetic.pdf", pdf.size.toLong(), sha, Base64.encodeToString(pdf, Base64.NO_WRAP))
        val seed = CareerUiState(profile = ProfileDraft(resume = resume), recoveredOpportunityDrafts = listOf(draft),
            cvProfile = CVProfileState(sourceSHA256 = sha, queryTitles = listOf("Software Engineer"), hasText = true))
        val scope = seed.privateScope
        disk.write(scope, WorkspaceStorage.encode(seed))
        feed.hold = true
        val vm = open()
        main { vm.setForeground(true) }
        val delivery = feed.held.receive()
        assertEquals(listOf("Software Engineer"), delivery.titles)
        assertTrue(vm.state.value.cvSearch.loading)
        val entered = CountDownLatch(1)
        val release = CountDownLatch(1)
        val page = Feed.page("Software Engineer")
        // The bytes are stored, but the caller cannot publish its snapshot until write returns.
        disk.afterWrite = { name, value ->
            if (name == scope && value.optJSONObject("opportunityDraft")?.optString("title") == draft.title) {
                entered.countDown()
                check(release.await(7, TimeUnit.SECONDS)) { "Restore write was never released" }
            }
        }
        try {
            main { vm.restoreOpportunityDraft(0, scope) {} }
            assertTrue("Expected the restore write", entered.await(5, TimeUnit.SECONDS))
            main { delivery.finish(page) }
            vm.state.first { it.busy && !it.cvSearch.loading && it.cvSearch.jobs == page.jobs }
        } finally {
            release.countDown()
            disk.afterWrite = null
        }
        val restored = vm.state.first { !it.busy }
        assertNull(restored.error)
        assertFalse(restored.storageBlocked)
        assertEquals(draft, restored.opportunityDraft)
        assertTrue(restored.recoveredOpportunityDrafts.isEmpty())
        assertEquals(draft, WorkspaceStorage.decode(checkNotNull(disk.read(scope)), null).opportunityDraft)
        assertFalse("The restore rewound the finished search", restored.cvSearch.loading)
        assertEquals(page.jobs, restored.cvSearch.jobs)
        assertEquals(sha, restored.cvSearch.sourceSHA256)
        assertEquals(listOf(listOf("Software Engineer")), feed.calls.toList())
        assertTrue(service.calls.isEmpty())
    }

    @Test fun restoringDraftCannotRewindNewerCVFromInFlightWorkspaceRefresh() = runBlocking {
        val draft = OpportunityDraft(title = "Fictional parked draft")
        val oldResume = Resume("Old.pdf", 128, "a".repeat(64))
        val oldProfile = ProfileDraft(firstName = "Ava", resume = oldResume, revision = 1)
        val seed = CareerUiState(connection = connection, profile = oldProfile,
            recoveredOpportunityDrafts = listOf(draft),
            cvProfile = CVProfileState(sourceSHA256 = oldResume.sha256, queryTitles = listOf("Software Engineer"), hasText = true))
        val scope = seed.privateScope
        disk.write("connection", connection.toJson())
        disk.write(scope, WorkspaceStorage.encode(seed))
        service.workspaceProfile = oldProfile
        val vm = open()
        val freshResume = Resume("New.pdf", 128, "b".repeat(64))
        service.workspaceProfile = oldProfile.copy(firstName = "Bea", resume = freshResume, revision = 2)
        val responseGate = CompletableDeferred<Unit>()
        service.workspaceGate = responseGate
        main { vm.setForeground(true) }
        val poll = async(Dispatchers.Main) { vm.pollOnce() }
        service.workspaceEntered.await()
        val entered = CountDownLatch(1)
        val release = CountDownLatch(1)
        disk.afterWrite = { name, value ->
            if (name == scope && value.optJSONObject("opportunityDraft")?.optString("title") == draft.title) {
                entered.countDown()
                check(release.await(7, TimeUnit.SECONDS)) { "Restore write was never released" }
            }
        }
        try {
            main { vm.restoreOpportunityDraft(0, scope) {} }
            assertTrue("Expected the restore write", entered.await(5, TimeUnit.SECONDS))
            main { responseGate.complete(Unit) }
            service.workspaceReturned.await()
            main { /* Let the response handler reach its commit before releasing storage. */ }
        } finally {
            disk.afterWrite = null
            release.countDown()
            responseGate.complete(Unit)
        }
        assertTrue(poll.await())
        val restored = vm.state.first { !it.busy }
        assertNull(restored.error)
        assertEquals(draft, restored.opportunityDraft)
        assertEquals(2, restored.profile.revision)
        assertEquals(freshResume, restored.profile.resume)
        assertEquals("Bea", restored.profile.firstName)
        assertFalse(restored.cvProfile.eligible(restored.profile))
        assertTrue(restored.cvProfile.queryTitles.isEmpty())
        val durable = WorkspaceStorage.decode(checkNotNull(disk.read(scope)), connection)
        assertEquals(restored.profile, durable.profile)
        assertEquals(restored.cvProfile, durable.cvProfile)
        assertEquals(draft, durable.opportunityDraft)
    }

    @Test fun lateWorkspaceReadCannotWriteAfterPrivateStorageBecomesBlocked() = runBlocking {
        val resume = Resume("Existing.pdf", 128, "a".repeat(64))
        val original = ProfileDraft(firstName = "Ava", resume = resume, revision = 1)
        val seed = CareerUiState(connection = connection, profile = original,
            cvProfile = CVProfileState(sourceSHA256 = resume.sha256, queryTitles = listOf("Software Engineer"), hasText = true))
        val scope = seed.privateScope
        disk.write("connection", connection.toJson())
        disk.write(scope, WorkspaceStorage.encode(seed))
        service.workspaceProfile = original
        val vm = open()
        service.workspaceProfile = original.copy(firstName = "Bea", revision = 2)
        val gate = CompletableDeferred<Unit>()
        service.workspaceGate = gate
        disk.rejectSHA = resume.sha256
        try {
            main {
                vm.editProfile { it.copy(firstName = "Unsaved manual name") }
                vm.refresh()
            }
            service.workspaceEntered.await()
            vm.state.first { it.storageBlocked }
            val beforeLateRead = disk.rows[scope]
            val committed = disk.commits.size
            disk.rejectSHA = null
            main { gate.complete(Unit) }
            val blocked = vm.state.first { !it.busy }
            assertTrue(blocked.storageBlocked)
            assertEquals("Unsaved manual name", blocked.profile.firstName)
            assertEquals(1, blocked.serverProfile?.revision)
            assertEquals("A recovery hold must prevent a late read from writing", committed, disk.commits.size)
            assertEquals(beforeLateRead, disk.rows[scope])
        } finally {
            disk.rejectSHA = null
            gate.complete(Unit)
        }
    }
}
