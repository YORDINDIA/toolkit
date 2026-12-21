package dev.yord.toolkit

import android.graphics.Bitmap
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import org.junit.Before
import org.junit.Rule
import org.junit.Test

class UserFlowTest {
    @get:Rule val app = createAndroidComposeRule<MainActivity>()

    @Before fun waitForLibrary() {
        app.waitUntil(60000) { app.onAllNodesWithTag("catalog-query").fetchSemanticsNodes().isNotEmpty() }
    }

    @Test fun runBundledDecoderAndClearResult() {
        app.onNodeWithTag("catalog-query").performTextInput("hex-decoder")
        app.onNodeWithTag("open-hex-decoder").performClick()
        app.waitUntil(90000) { app.onAllNodesWithTag("engine-input").fetchSemanticsNodes().isNotEmpty() }
        app.onNodeWithTag("engine-input").performTextInput("48656c6c6f")
        app.onNodeWithText("Run tool").performScrollTo().performClick()
        app.waitUntil(60000) { app.onAllNodesWithText("Hello").fetchSemanticsNodes().isNotEmpty() }
        app.onNodeWithText("Clear all").performScrollTo().performClick()
        app.onNodeWithText("Hello").assertDoesNotExist()
    }

    @Test fun clearSearchRestoresTheCatalog() {
        app.onNodeWithTag("catalog-query").performTextInput("no-such-tool")
        app.onNodeWithText("No matching tools. Try another name.").assertExists()
        app.onNodeWithText("Clear").performClick()
        app.onNodeWithText("Quick actions").assertExists()
        app.onNodeWithText("No matching tools. Try another name.").assertDoesNotExist()
    }

    @Test fun searchRunRecoverAndReturn() {
        screenshot("01-catalog")
        app.onNodeWithTag("catalog-query").performTextInput("url decoder")
        app.onNodeWithText("URL Decoder").performClick()
        screenshot("02-editor")
        app.onNodeWithTag("tool-source").performTextInput("bad%")
        app.onNodeWithText("Run tool").performScrollTo().performClick()
        app.waitUntil(30000) { app.onAllNodesWithText("Invalid percent-encoding.").fetchSemanticsNodes().isNotEmpty() }
        screenshot("03-validation")
        app.onNodeWithTag("tool-source").performTextReplacement("a+b%20c")
        app.onNodeWithText("Run tool").performScrollTo().performClick()
        app.waitUntil(30000) { app.onAllNodesWithText("a+b c").fetchSemanticsNodes().isNotEmpty() }
        screenshot("04-result")
        app.onNodeWithText("Copy result").assertExists()
        app.onNodeWithText("Share result").assertExists()
        app.onNodeWithText("Save text file").assertExists()
        app.onNodeWithText("Open full editor").performScrollTo().performClick()
        app.waitUntil(90000) { app.onAllNodesWithTag("engine-input").fetchSemanticsNodes().isNotEmpty() }
        app.onNodeWithTag("engine-input").assertTextContains("a+b%20c")
        app.onNodeWithContentDescription("Back to tools").performClick()
        app.onNodeWithText("URL Decoder").assertExists()
        app.onNodeWithText("Character Counter").assertDoesNotExist()
    }

    private fun screenshot(name: String) {
        app.waitForIdle()
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val bitmap = checkNotNull(instrumentation.uiAutomation.takeScreenshot())
        try {
            File(instrumentation.targetContext.filesDir, "$name.png").outputStream().use {
                check(bitmap.compress(Bitmap.CompressFormat.PNG, 100, it))
            }
        } finally {
            bitmap.recycle()
        }
    }
}
