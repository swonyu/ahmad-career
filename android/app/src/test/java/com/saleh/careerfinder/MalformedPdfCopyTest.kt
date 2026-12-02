package com.saleh.careerfinder

import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test
import java.io.ByteArrayInputStream
import java.io.File

class MalformedPdfCopyTest {
    @Test fun readPDFFailureUsesTheArabicCatalogSentence() {
        val key = "Choose a PDF document. Renaming another file does not make it a PDF."
        val error = assertThrows(IllegalArgumentException::class.java) {
            BoundaryPolicy.readPDF(ByteArrayInputStream("not-a-pdf".toByteArray(Charsets.UTF_8)))
        }
        assertEquals(key, error.message)
        assertEquals(R.string.c_c125949debc0, nativeStringIds.getValue(key))
        assertEquals("c_c125949debc0", catalog("values/career_copy.xml").getValue(key))
        assertEquals(
            "اختر مستند PDF. إعادة تسمية ملف آخر لا تجعله ملف PDF.",
            catalog("values-ar/career_copy.xml").getValue("c_c125949debc0")
        )
    }

    private fun catalog(path: String): Map<String, String> {
        val file = File("src/main/res/$path").takeIf { it.isFile } ?: File("app/src/main/res/$path")
        val values = linkedMapOf<String, String>()
        Regex("""<string name="([^"]+)"[^>]*>"(.*?)"</string>""").findAll(file.readText()).forEach {
            values[it.groupValues[1]] = it.groupValues[2]
        }
        return if (path.startsWith("values/")) values.entries.associate { (id, text) -> text to id } else values
    }
}
