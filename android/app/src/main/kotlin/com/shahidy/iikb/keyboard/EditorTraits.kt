package com.shahidy.iikb.keyboard

import android.text.InputType
import android.view.inputmethod.EditorInfo

internal class EditorTraits(
    val names: String = "text other default sentences",
    val smartPunctuation: Boolean = true,
    val autocorrection: Boolean = true,
    val isPrivate: Boolean = false,
) {
    fun chat() = EditorTraits(isPrivate = isPrivate)

    fun start(type: Int, options: Int, restarting: Boolean): EditorTraits {
        val variation = type and InputType.TYPE_MASK_VARIATION
        val category = type and InputType.TYPE_MASK_CLASS
        val text = category == InputType.TYPE_CLASS_TEXT
        val kind = when {
            category == InputType.TYPE_CLASS_NUMBER ->
                if (type and InputType.TYPE_NUMBER_FLAG_DECIMAL != 0) "decimal" else "number"
            category == InputType.TYPE_CLASS_PHONE -> "number"
            text && (variation == InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS ||
                variation == InputType.TYPE_TEXT_VARIATION_WEB_EMAIL_ADDRESS) -> "email"
            text && variation == InputType.TYPE_TEXT_VARIATION_URI -> "url"
            else -> "text"
        }
        val password = when (category) {
            InputType.TYPE_CLASS_TEXT -> variation == InputType.TYPE_TEXT_VARIATION_PASSWORD ||
                variation == InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD || variation == InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD
            InputType.TYPE_CLASS_NUMBER -> variation == InputType.TYPE_NUMBER_VARIATION_PASSWORD
            else -> false
        }
        val restricted = password || options and EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING != 0 || (restarting && isPrivate)
        val content = when {
            category == InputType.TYPE_CLASS_PHONE -> "telephoneNumber"
            kind == "email" -> "emailAddress"
            kind == "url" -> "url"
            else -> "other"
        }
        val action = options and EditorInfo.IME_MASK_ACTION
        val noEnterAction = options and EditorInfo.IME_FLAG_NO_ENTER_ACTION != 0
        val returnKind = if (noEnterAction) "default" else when (action) {
            EditorInfo.IME_ACTION_GO -> "go"
            EditorInfo.IME_ACTION_SEARCH -> "search"
            EditorInfo.IME_ACTION_SEND -> "send"
            EditorInfo.IME_ACTION_DONE -> "done"
            EditorInfo.IME_ACTION_NEXT -> "next"
            else -> "default"
        }
        val capitals = when {
            !text -> "none"
            type and InputType.TYPE_TEXT_FLAG_CAP_CHARACTERS != 0 -> "allCharacters"
            type and InputType.TYPE_TEXT_FLAG_CAP_WORDS != 0 -> "words"
            type and InputType.TYPE_TEXT_FLAG_CAP_SENTENCES != 0 -> "sentences"
            else -> "none"
        }
        val corrects = text && !password && type and InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS == 0 &&
            kind == "text" && variation != InputType.TYPE_TEXT_VARIATION_FILTER
        return EditorTraits("$kind $content $returnKind $capitals", !password, corrects, restricted)
    }
}
