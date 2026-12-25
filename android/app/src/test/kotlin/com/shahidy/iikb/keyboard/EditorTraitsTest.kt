package com.shahidy.iikb.keyboard

import android.text.InputType
import android.view.inputmethod.EditorInfo
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class EditorTraitsTest {
    private val text = InputType.TYPE_CLASS_TEXT
    private val number = InputType.TYPE_CLASS_NUMBER

    @Test fun passwordsArePrivateInBothKeyboardLayouts() {
        for (type in listOf(
            text or InputType.TYPE_TEXT_VARIATION_PASSWORD,
            text or InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD,
            text or InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD,
            number or InputType.TYPE_NUMBER_VARIATION_PASSWORD,
        )) {
            val field = EditorTraits().start(type, 0, restarting = false)
            assertTrue(field.isPrivate)
            assertFalse(field.smartPunctuation)
            assertFalse(field.autocorrection)
            assertTrue(field.chat().isPrivate)
            assertTrue(field.chat().autocorrection)
            assertEquals("text other default sentences", field.chat().names)
        }
    }

    @Test fun restartingCannotLiftPrivacyButStartingANewFieldCan() {
        val ordinary = EditorTraits().start(text, 0, restarting = false)
        val restricted = ordinary.start(text, EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING, restarting = true)
        assertTrue(restricted.isPrivate)
        assertTrue(restricted.autocorrection)
        assertTrue(restricted.smartPunctuation)
        val restarted = restricted.start(text, 0, restarting = true)
        assertTrue(restarted.isPrivate)
        assertTrue(restarted.chat().isPrivate)
        val next = restarted.start(text, 0, restarting = false)
        assertFalse(next.isPrivate)
        assertFalse(next.chat().isPrivate)
    }

    @Test fun ordinaryNumbersAndTextWithTheSameVariationArePublic() {
        val field = EditorTraits()
        assertFalse(field.start(number, 0, restarting = false).isPrivate)
        assertFalse(field.start(text or InputType.TYPE_TEXT_VARIATION_URI, 0, restarting = false).isPrivate)
    }
}
