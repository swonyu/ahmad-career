package com.saleh.careerfinder

import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test

/** Actual production review panel with a synthetic hosted workspace; no network or account request. */
class LinkedInSuggestionPhoneTest {
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()

    @Test fun selectedFieldsRequireReviewAndAChangedDraftCannotBeApplied() {
        val workspace = "00000000-0000-4000-8000-0000000000aa"
        val original = ProfileDraft(firstName = "Own name", lastName = "", email = "")
        val suggestion = LinkedInProfileSuggestion("Provider name", "Provider family", "verified@example.com")
        val state = mutableStateOf(CareerUiState(loaded = true, profile = original,
            connection = Connection(ServicePages.DEFAULT_ORIGIN, workspace, "a".repeat(64), "2099-01-01T00:00:00.000Z"),
            linkedInSuggestion = suggestion, linkedInSuggestionWorkspaceId = workspace))
        var applied: Set<LinkedInProfileSuggestion.Field>? = null
        var reviewedDraft: ProfileDraft? = null
        compose.activityRule.scenario.onActivity { activity ->
            activity.setContent {
                CareerLanguage { CareerTheme {
                    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
                        LinkedInSuggestionPanel(state.value) { _, selected, reviewed, scope ->
                            assertEquals(state.value.privateScope, scope)
                            applied = selected; reviewedDraft = reviewed; true
                        }
                    }
                } }
            }
        }

        compose.onNodeWithTag("profile.linkedinSuggestion.review").performClick()
        compose.onNodeWithTag("profile.linkedinSuggestion.givenName").assertIsOff()
        compose.onNodeWithTag("profile.linkedinSuggestion.familyName").assertIsOn()
        compose.onNodeWithTag("profile.linkedinSuggestion.verifiedEmail").assertIsOn()
        compose.onNodeWithTag("profile.linkedinSuggestion.apply").performScrollTo().performClick()
        compose.runOnIdle {
            assertEquals(setOf(LinkedInProfileSuggestion.Field.FamilyName, LinkedInProfileSuggestion.Field.VerifiedEmail), applied)
            assertEquals(original, reviewedDraft)
        }

        applied = null
        compose.onNodeWithTag("profile.linkedinSuggestion.review").performClick()
        compose.runOnIdle { state.value = state.value.copy(profile = original.copy(lastName = "Typed later")) }
        compose.onNodeWithTag("profile.linkedinSuggestion.apply").performScrollTo().assertIsNotEnabled()
        compose.runOnIdle { assertNull(applied) }
    }
}
