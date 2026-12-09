package dev.yord.toolkit

import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import org.junit.Rule
import org.junit.Test

class UserFlowTest {
    @get:Rule val app = createAndroidComposeRule<MainActivity>()

    @Test fun searchRunRecoverAndReturn() {
        app.onNodeWithTag("catalog-query").performTextInput("decoder")
        app.onNodeWithText("URL Decoder").performClick()
        app.onNodeWithTag("tool-source").performTextInput("bad%")
        app.onNodeWithText("Run tool").performClick()
        app.waitUntil { app.onAllNodesWithText("Invalid percent-encoding.").fetchSemanticsNodes().isNotEmpty() }
        app.onNodeWithTag("tool-source").performTextReplacement("a+b%20c")
        app.onNodeWithText("Run tool").performClick()
        app.waitUntil { app.onAllNodesWithText("a+b c").fetchSemanticsNodes().isNotEmpty() }
        app.onNodeWithText("Save text file").assertExists()
        app.onNodeWithText("Back to tools").performClick()
        app.onNodeWithText("URL Decoder").assertExists()
        app.onNodeWithText("Character Counter").assertDoesNotExist()
    }
}
