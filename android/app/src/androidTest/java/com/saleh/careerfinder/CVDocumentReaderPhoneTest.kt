package com.saleh.careerfinder

import android.content.ContextWrapper
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.Typeface
import android.graphics.pdf.PdfDocument
import android.text.Layout
import android.text.StaticLayout
import android.text.TextDirectionHeuristics
import android.text.TextPaint
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import org.junit.runner.RunWith
import java.io.ByteArrayOutputStream
import java.io.File
import java.text.Normalizer
import java.util.Locale

/** Synthetic PDFs built in memory; the scan contains only a raster image. */
@RunWith(AndroidJUnit4::class)
class CVDocumentReaderPhoneTest {
    private val application = InstrumentationRegistry.getInstrumentation().targetContext
    private val scratch = java.nio.file.Files.createTempDirectory(application.cacheDir.toPath(), "cv-reader-test-").toFile()
    private val context = object : ContextWrapper(application) {
        override fun getCacheDir(): File = File(scratch, "cache").apply { mkdirs() }
        override fun getNoBackupFilesDir(): File = File(scratch, "models").apply { mkdirs() }
    }
    private val renderedFixtureImages = mutableListOf<Bitmap>()

    @After fun releaseFixtureImages() {
        renderedFixtureImages.forEach { it.recycle() }
        scratch.deleteRecursively()
    }

    private val english = listOf("Professional headline: Software Engineer", "Skills: Kotlin and document testing")
    private val arabic = listOf("المسمى الوظيفي: مهندس برمجيات", "المدينة: الرياض")
    private val paint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.BLACK
        typeface = Typeface.create("sans-serif", Typeface.NORMAL)
        textSize = 22f
    }

    private fun lines(canvas: Canvas, values: List<String>, top: Float, rtl: Boolean = false) {
        values.forEachIndexed { i, text ->
            val layout = StaticLayout.Builder.obtain(text, 0, text.length, paint, 534)
                .setTextDirection(if (rtl) TextDirectionHeuristics.RTL else TextDirectionHeuristics.LTR)
                .setAlignment(Layout.Alignment.ALIGN_NORMAL)
                .setIncludePad(false)
                .build()
            canvas.save()
            canvas.translate(34f, top + i * 40f)
            layout.draw(canvas)
            canvas.restore()
        }
    }

    private fun raster(canvas: Canvas, draw: (Canvas) -> Unit) {
        val image = Bitmap.createBitmap(1224, 1584, Bitmap.Config.ARGB_8888)
        renderedFixtureImages.add(image)
        val rasterCanvas = Canvas(image)
        rasterCanvas.drawColor(Color.WHITE)
        rasterCanvas.scale(2f, 2f)
        draw(rasterCanvas)
        canvas.drawBitmap(image, null, Rect(0, 0, 612, 792), null)
    }

    private fun pdf(count: Int = 1, draw: (Int, Canvas) -> Unit): ByteArray {
        val doc = PdfDocument()
        try {
            for (index in 0 until count) {
                val page = doc.startPage(PdfDocument.PageInfo.Builder(612, 792, index + 1).create())
                draw(index, page.canvas)
                doc.finishPage(page)
            }
            return ByteArrayOutputStream().use { out -> doc.writeTo(out); out.toByteArray() }
        } finally { doc.close() }
    }

    private fun canonical(text: String): String =
        Normalizer.normalize(text, Normalizer.Form.NFKC).lowercase(Locale.ROOT)
            .replace(Regex("[\\p{M}\\p{Cf}]"), "").replace(Regex("\\s+"), " ").trim()

    private fun requireBilingual(text: String) {
        val normalized = canonical(text)
        assertTrue("English role", normalized.contains("software engineer"))
        assertTrue("Arabic role in synthetic read: $normalized", normalized.contains("مهندس برمجيات"))
        assertTrue("Arabic city", normalized.contains("الرياض"))
    }

    @Test fun arabicEngineeringHeadersKeepWholeWordBoundariesOnDevice() {
        val contact = "\nJeddah, Saudi Arabia\nintake@example.test | +966 501234567"
        for (headline in listOf("مهندسة برمجيات | Python · Kotlin", "مُهندسة برمجيات | Python · Kotlin")) {
            val read = CVTextProfileReader.read("MIRA QUILL\n$headline$contact")
            assertEquals(headline, "MIRA", read.facts["firstName"])
            assertEquals(headline, read.facts["headline"])
            assertEquals(listOf("Software Engineer", "مهندسة برمجيات"), read.queryTitles)
        }
        for (headline in listOf("غيرمهندسة برمجيات", "مهندسات برمجيات", "1مهندسة برمجيات",
            "مهندسة_برمجيات", "مهندسة‿برمجيات", "engineeré", "éengineer")) {
            val read = CVTextProfileReader.read("MIRA QUILL\n$headline$contact")
            assertFalse(headline, read.facts.containsKey("firstName"))
            assertFalse(headline, read.facts.containsKey("headline"))
            assertTrue(headline, read.queryTitles.isEmpty())
        }
    }

    @Test fun englishAndArabicTextLayer() = runBlocking {
        val bytes = pdf { _, canvas -> lines(canvas, english, 40f); lines(canvas, arabic, 160f, true) }
        ReadablePDF.validate(context, bytes)
        val result = ReadablePDF.read(context, bytes)
        requireBilingual(result.text)
        assertFalse(result.partial)
    }

    @Test fun imageOnlyPageUsesBundledEnglishAndArabicModels() = runBlocking {
        val bytes = pdf { _, canvas -> raster(canvas) { pixels ->
            lines(pixels, english, 40f)
            lines(pixels, arabic, 160f, true)
        } }
        val result = ReadablePDF.read(context, bytes)
        requireBilingual(result.text)
        assertFalse(result.partial)
    }

    @Test fun mixedPageReadsNativeHeaderAndRasterArabicDetails() = runBlocking {
        val bytes = pdf { _, canvas ->
            raster(canvas) { lines(it, arabic, 180f, true) }
            lines(canvas, english, 40f)
        }
        requireBilingual(ReadablePDF.read(context, bytes).text)
    }

    @Test fun unreadableModelCacheOnScanReturnsPartialWithoutInventingFields() = runBlocking {
        val blocked = File(scratch, "unusable-model-root").apply { writeText("fixture") }
        val unavailable = object : ContextWrapper(context) {
            override fun getNoBackupFilesDir(): File = blocked
        }
        val bytes = pdf { _, c -> raster(c) { lines(it, english, 40f) } }
        val result = ReadablePDF.read(unavailable, bytes)
        assertEquals("", result.text)
        assertTrue(result.partial)
        assertTrue(unavailable.cacheDir.listFiles().orEmpty().none { it.name.startsWith("resume-check-") })
    }

    @Test fun pageCapPreservesEarlierTextAndReportsPartial() = runBlocking {
        val bytes = pdf(13) { i, canvas ->
            val marker = when (i) {
                0 -> "First document page"
                11 -> "Last included page"
                12 -> "Excluded appendix"
                else -> "Interior document page"
            }
            lines(canvas, english + marker, 40f)
        }
        val result = ReadablePDF.read(context, bytes)
        assertTrue(result.partial)
        val normalized = canonical(result.text)
        assertTrue(normalized.contains("first document page"))
        assertTrue(normalized.contains("last included page"))
        assertFalse(normalized.contains("excluded appendix"))
        assertTrue(result.text.length <= 12 * 8_000 + 22)
    }

    @Test fun emptyAndInvalidDocumentsHaveDistinctOutcomes() = runBlocking {
        val parentPid = android.os.Process.myPid()
        val valid = pdf { _, c -> lines(c, english, 40f); lines(c, arabic, 160f, true) }
        requireBilingual(ReadablePDF.read(context, valid).text)
        val blank = ReadablePDF.read(context, pdf { _, c -> c.drawColor(Color.WHITE) })
        assertEquals("", blank.text)
        assertTrue(blank.partial)
        val invalid = listOf(byteArrayOf(0, 1, 2), "%PDF-1.7\nno pages".encodeToByteArray(),
            ByteArray(BoundaryPolicy.MAX_PDF_BYTES + 1))
        for (bytes in invalid) {
            try {
                ReadablePDF.read(context, bytes)
                fail("An unreadable PDF unexpectedly succeeded")
            } catch (_: IllegalArgumentException) {
                // Signature or renderer rejected this synthetic input.
            } catch (_: java.io.IOException) {
                // The shared byte policy rejects oversize input before parsing.
            }
        }
        // A rejected PDF must not poison the next identical valid document in this app process.
        requireBilingual(ReadablePDF.read(context, valid).text)
        try {
            ReadablePDF.validate(context, invalid[1])
            fail("Malformed workspace PDF passed native validation")
        } catch (_: IllegalArgumentException) {}
        ReadablePDF.validate(context, valid)
        assertEquals(parentPid, android.os.Process.myPid())
    }

    @Suppress("DEPRECATION")
    @Test fun cancellingAnActivePdfReadAllowsTheNextRead() = runBlocking {
        val models = context.noBackupFilesDir
        val entered = kotlinx.coroutines.CompletableDeferred<Unit>()
        val observer = object : android.os.FileObserver(models.path, android.os.FileObserver.CREATE) {
            override fun onEvent(event: Int, path: String?) {
                if (path == "cv-ocr-4.1.0") entered.complete(Unit)
            }
        }
        val bytes = pdf(12) { _, c -> lines(c, english, 40f) }
        var returned = false
        observer.startWatching()
        val job = launch(kotlinx.coroutines.Dispatchers.IO) {
            ReadablePDF.read(context, bytes)
            returned = true
        }
        try {
            kotlinx.coroutines.withTimeout(15_000) { entered.await() }
            assertTrue("Read reached OCR in the supplied private model directory", job.isActive)
        } finally {
            job.cancel()
            job.join()
            observer.stopWatching()
        }
        assertFalse(returned)
        assertTrue(context.cacheDir.listFiles().orEmpty().none { it.name.startsWith("resume-check-") })
        val valid = pdf { _, c -> lines(c, english, 40f) }
        assertTrue(canonical(ReadablePDF.read(context, valid).text).contains("software engineer"))
    }

    @Test fun cancelledReadDoesNotPublishAResult() = runBlocking {
        val bytes = pdf { _, c -> raster(c) { lines(it, arabic, 40f, true) } }
        var returned = false
        val job = launch(start = CoroutineStart.UNDISPATCHED) {
            cancel()
            ReadablePDF.read(context, bytes)
            returned = true
        }
        job.join()
        assertTrue(job.isCancelled)
        assertFalse(returned)
    }
}
