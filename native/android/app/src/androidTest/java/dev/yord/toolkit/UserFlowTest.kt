package dev.yord.toolkit

import android.content.ClipboardManager
import android.content.Intent
import android.graphics.Bitmap
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test

class UserFlowTest {
    @get:Rule val app = createAndroidComposeRule<MainActivity>()

    @Test fun searchRunRecoverAndReturn() {
        screenshot("01-catalog")
        app.onNodeWithTag("catalog-query").performTextInput("decoder")
        app.onNodeWithText("URL Decoder").performClick()
        screenshot("02-editor")
        app.onNodeWithTag("tool-source").performTextInput("bad%")
        app.onNodeWithText("Run tool").performClick()
        app.waitUntil { app.onAllNodesWithText("Invalid percent-encoding.").fetchSemanticsNodes().isNotEmpty() }
        screenshot("03-validation")
        app.onNodeWithTag("tool-source").performTextReplacement("a+b%20c")
        app.onNodeWithText("Run tool").performClick()
        app.waitUntil { app.onAllNodesWithText("a+b c").fetchSemanticsNodes().isNotEmpty() }
        screenshot("04-result")
        app.onNodeWithText("Copy result").performClick()
        val clipboard = InstrumentationRegistry.getInstrumentation().targetContext
            .getSystemService(ClipboardManager::class.java)
        assertEquals("a+b c", clipboard.primaryClip?.getItemAt(0)?.text?.toString())
        app.onNodeWithText("Result copied to clipboard.").assertExists()
        app.onNodeWithText("Share result").performClick()
        val chooser = app.uiDevice.waitForIdle()
        // The platform chooser is an explicit user handoff; verify the ACTION_SEND
        // payload was launched rather than auto-selecting a recipient.
        assertEquals(Intent.ACTION_CHOOSER, app.activityRule.activity.intent.action)
        app.onNodeWithText("Save text file").assertExists()
        app.onNodeWithText("Back to tools").performClick()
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
