// ⭐️ 投稿に付ける額縁の値（frameId・ひとことの整え方・長さ）の単体テスト（気分フレーム）
package com.yoshidometoru.soramoyou.contract.mood

import com.yoshidometoru.soramoyou.contract.model.FrameStyle
import com.yoshidometoru.soramoyou.contract.model.Mood
import com.yoshidometoru.soramoyou.contract.rules.TextLimits
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class PhotoFrameTest {

    private fun captionOf(raw: String) = PhotoFrame.of(Mood.CALM, FrameStyle.CLASSIC, raw).caption

    @Test
    fun `frameIdは気分と形をつないだ15通り`() {
        assertEquals(
            listOf(
                "calm_classic", "calm_matte", "calm_bottomBand",
                "uplifted_classic", "uplifted_matte", "uplifted_bottomBand",
                "wistful_classic", "wistful_matte", "wistful_bottomBand",
                "dignified_classic", "dignified_matte", "dignified_bottomBand",
                "dreamy_classic", "dreamy_matte", "dreamy_bottomBand",
            ),
            Mood.entries.flatMap { mood -> FrameStyle.entries.map { PhotoFrame.of(mood, it, "").frameId } },
        )
    }

    @Test
    fun `空や空白だけのひとことは無いことにする`() {
        // 全角の空白・ゼロ幅・改行だけでも、字の無い帯を焼かない
        listOf("", " ", "\u3000", "\u200B", "\n", "\r\n", " \u3000\u200B\n\t").forEach { assertNull(captionOf(it), "「$it」") }
    }

    @Test
    fun `前後の空白を取り、途中の改行は空白1つにする`() {
        assertEquals("静かな空に", captionOf(" \u3000静かな空に\n"))
        assertEquals("朝 の 空 だ よ", captionOf("朝\nの\r\n空\rだ\u2028よ"))
        assertEquals("朝  の", captionOf("朝\n\nの"))
        assertEquals("入力の途中 ", PhotoFrame.singleLine("入力の途中\n"))
    }

    @Test
    fun `整えていないひとことでは作れない`() {
        listOf("", " ", " 空", "朝\n空").forEach {
            assertFailsWith<IllegalArgumentException>("「$it」") { PhotoFrame(Mood.CALM, FrameStyle.CLASSIC, it) }
        }
    }

    @Test
    fun `ひとことは見た目の40文字まで`() {
        assertTrue(TextLimits.isFrameCaptionWithinLimit("", legacy = false))
        assertTrue(TextLimits.isFrameCaptionWithinLimit("空".repeat(40), legacy = false))
        assertFalse(TextLimits.isFrameCaptionWithinLimit("空".repeat(41), legacy = false))
        // 家族の絵文字（UTF-16 で 11）は 1 文字。40 個でも 800 単位の内
        val family = "\uD83D\uDC68\u200D\uD83D\uDC69\u200D\uD83D\uDC67\u200D\uD83D\uDC66"
        assertTrue(TextLimits.isFrameCaptionWithinLimit(family.repeat(40), legacy = false))
        assertFalse(TextLimits.isFrameCaptionWithinLimit(family.repeat(41), legacy = false))
    }

    @Test
    fun `古い端末では40文字で止めず、どの端末でも800単位で止める`() {
        assertTrue(TextLimits.isFrameCaptionWithinLimit("空".repeat(800), legacy = true))
        assertFalse(TextLimits.isFrameCaptionWithinLimit("空".repeat(801), legacy = true))
        // 結合文字を重ねた 1 文字。見た目は 1 でも 801 単位なら止める
        assertTrue(TextLimits.isFrameCaptionWithinLimit("e" + "\u0301".repeat(799), legacy = false))
        assertFalse(TextLimits.isFrameCaptionWithinLimit("e" + "\u0301".repeat(800), legacy = false))
    }
}
