package com.saleh.careerfinder

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** Synthetic directory only. The preset changes board choices and never requests a search. */
class SaudiEmployerPresetTest {
    private val custom = "lever:global:custom"
    private val brkzUrl = "https://job-boards.eu.greenhouse.io/brkz"
    private val filters = DiscoveryFilters(query = "Engineer مهندس", location = "Riyadh", remoteOnly = true)

    @Test fun parsedDirectoryPreservesCustomBoardsLanguageAliasesAndTheFourBoardLimit() {
        val catalog = DiscoveryCodec.catalog(directory())
        assertEquals(listOf("BRKZ", "Soum"), SaudiEmployerPreset.tagged(catalog).map { it.name })
        assertTrue(SaudiEmployerPreset.offered(catalog))

        val suggested = SaudiEmployerPreset.select(catalog, emptyList(), true)
        assertEquals(listOf("greenhouse:brkz", "lever:global:soum"), suggested.sources)
        assertNull(suggested.error)
        val replaced = filters.copy(sources = suggested.sources!!)
        assertEquals("Engineer مهندس", replaced.query)
        assertEquals("Riyadh", replaced.location)
        assertTrue(replaced.remoteOnly)
        assertEquals(emptyList<String>(), filters.sources)

        val explicit = SaudiEmployerPreset.select(catalog, listOf(" $custom ", brkzUrl), false)
        assertEquals(listOf(custom, brkzUrl, "lever:global:soum"), explicit.sources)
        val kept = filters.copy(sources = listOf(custom, brkzUrl), remoteOnly = true)
        val appended = kept.copy(sources = explicit.sources!!)
        assertEquals(kept.query, appended.query)
        assertEquals(kept.location, appended.location)
        assertEquals(kept.remoteOnly, appended.remoteOnly)

        val current = listOf(custom, "greenhouse:a", "greenhouse:b")
        val blocked = SaudiEmployerPreset.select(catalog, current, false)
        assertNull(blocked.sources)
        assertEquals(SaudiEmployerPreset.LIMIT_MESSAGE, blocked.error)
        assertEquals(3, current.size)
    }

    @Test fun lowercaseMismatchedAndOversizedTagsAreNotAPreset() {
        val lowercase = catalog.sources.map { if (it.id == "greenhouse:brkz") it.copy(employerCountry = "sa") else it }
        val mismatched = catalog.sources.map {
            if (it.id == "lever:global:soum") it.copy(boardUrl = "https://jobs.lever.co/another-board") else it
        }
        assertEquals(listOf("Soum"), SaudiEmployerPreset.tagged(catalog.copy(sources = lowercase)).map { it.name })
        assertEquals(listOf("BRKZ"), SaudiEmployerPreset.tagged(catalog.copy(sources = mismatched)).map { it.name })
        val crowded = catalog.copy(sources = catalog.sources + List(3) { index ->
            catalog.sources[1].copy(id = "greenhouse:extra-$index", board = "extra-$index", name = "Extra $index",
                boardUrl = "https://job-boards.greenhouse.io/extra-$index")
        })
        assertFalse(SaudiEmployerPreset.offered(crowded))
        val hidden = SaudiEmployerPreset.select(crowded, emptyList(), true)
        assertNull(hidden.sources)
        assertNull(hidden.error)
    }

    @Test fun optionalEmployerCountryParsesAndInvalidTagsDoNotReplaceTheCatalog() {
        val bare = DiscoveryCodec.catalog(directory(includeCountry = false))
        assertTrue(bare.sources.all { it.employerCountry == null })
        assertFalse(SaudiEmployerPreset.offered(bare))
        val parsed = DiscoveryCodec.catalog(directory())
        assertEquals(listOf("SA", "SA"), SaudiEmployerPreset.tagged(parsed).map { it.employerCountry })
        assertFails { DiscoveryCodec.catalog(directory(country = "SAU")) }
        assertFails { DiscoveryCodec.catalog(directory(jsonNullCountry = true)) }
        assertEquals("sa", DiscoveryCodec.catalog(directory(country = "sa")).sources
            .first { it.id == "greenhouse:brkz" }.employerCountry)
    }

    @Test fun presetControllerEditsFiltersWithoutSearching() {
        val source = readProject("src/main/java/com/saleh/careerfinder/Discovery.kt")
        val start = source.indexOf("fun selectSaudiEmployers")
        val end = source.indexOf("fun searchSuggestedRiyadhBoard")
        assertTrue(start > 0 && end > start)
        val body = source.substring(start, end)
        assertFalse(body.contains("search("))
        assertTrue(body.contains("SaudiEmployerPreset.select"))
        assertTrue(body.contains("editFilters"))
        val screen = readProject("src/main/java/com/saleh/careerfinder/DiscoveryScreen.kt")
        val dialog = screen.substring(screen.indexOf("private fun DiscoverySourcesDialog"))
        assertFalse(dialog.contains("controller.search"))
        assertTrue(dialog.contains("controller.selectSaudiEmployers"))
        assertTrue(dialog.contains("discovery.saudiEmployers"))
        assertTrue(dialog.contains("SaudiEmployerPreset.distinctSpellings(draft)"))
    }

    private val catalog = DiscoveryCatalog(listOf("greenhouse:other"), listOf(
        DiscoverySource("greenhouse:other", "Other", "greenhouse", "global", "other", "https://job-boards.greenhouse.io/other"),
        DiscoverySource("greenhouse:brkz", "BRKZ", "greenhouse", "global", "brkz", "https://job-boards.greenhouse.io/brkz", "SA"),
        DiscoverySource("lever:global:soum", "Soum", "lever", "global", "soum", "https://jobs.lever.co/soum", "SA")), 4, "Synthetic catalog")

    private fun directory(includeCountry: Boolean = true, country: String? = "SA", jsonNullCountry: Boolean = false): JSONObject {
        val sources = JSONArray()
        sources.put(board("greenhouse:other", "Other", "greenhouse", "global", "other", "https://job-boards.greenhouse.io/other", null, false))
        sources.put(board("greenhouse:brkz", "BRKZ", "greenhouse", "global", "brkz", "https://job-boards.greenhouse.io/brkz", country, includeCountry || jsonNullCountry, jsonNullCountry))
        sources.put(board("lever:global:soum", "Soum", "lever", "global", "soum", "https://jobs.lever.co/soum", country, includeCountry || jsonNullCountry, jsonNullCountry))
        return JSONObject().put("ok", true).put("version", 1).put("defaultSources", JSONArray().put("greenhouse:other"))
            .put("sources", sources).put("limits", JSONObject().put("maxSources", 4)).put("notice", "Synthetic catalog")
    }

    private fun board(id: String, name: String, provider: String, region: String, token: String, url: String,
        country: String?, includeCountry: Boolean, jsonNull: Boolean = false): JSONObject {
        val value = JSONObject().put("id", id).put("name", name).put("provider", provider).put("region", region)
            .put("board", token).put("boardUrl", url)
        if (jsonNull) value.put("employerCountry", JSONObject.NULL)
        else if (includeCountry) value.put("employerCountry", country)
        return value
    }

    private fun assertFails(body: () -> Unit) {
        try {
            body()
            throw AssertionError("Invalid employer country was accepted")
        } catch (_: IllegalArgumentException) { }
    }

    private fun readProject(path: String): String {
        val file = File(path).takeIf { it.isFile } ?: File("app/$path").takeIf { it.isFile } ?: File("android/app/$path")
        assertTrue(file.isFile)
        return file.readText()
    }
}
