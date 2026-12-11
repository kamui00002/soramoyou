// ⭐️ 投稿の曲のボタンの文言（失敗の文・TalkBack の読み上げ）を iOS 版と 1 文字も違えないことの単体テスト（曲 PR 8）
package com.yoshidometoru.soramoyou.feature.detail

import com.yoshidometoru.soramoyou.ui.UiTextSources
import kotlin.test.Test
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * iOS の Views/Components/PostMusicButton.swift の失敗の文（`failureMessage`）と、VoiceOver の読み上げ（「曲 〇〇 を再生」「曲 〇〇 を停止」
 * 「読み込み中」）を、strings.xml と突き合わせる。曲名を差し込む所は、iOS では `\(title)`、Android では `%1$s`。
 */
class MusicStringsTest {

    private val iosFile = "Views/Components/PostMusicButton.swift"

    @Test
    fun `失敗の文と読み込み中の読み上げはiOSと同じ`() {
        UiTextSources.assertIosHasStrings(
            listOf(
                "music_load_failed" to "private static let failureMessage = \"%s\"",
                "music_state_loading" to "display == .loading ? \"%s\" : \"\"",
            ),
            iosFile,
        )
    }

    @Test
    fun `再生と停止の読み上げは、曲名を差し込む所を含めてiOSと同じ`() {
        val strings = UiTextSources.readStrings()
        val source = UiTextSources.iosSource(iosFile)
        listOf("music_action_play", "music_action_stop").forEach { name ->
            val value = assertNotNull(strings[name], "strings.xml に $name が無い")
            assertTrue("%1\$s" in value, "$name に曲名の差し込みが無い")
            val expected = "\"" + value.replace("%1\$s", "\\(title)") + "\""
            assertTrue(expected in source, "iOS の $iosFile に「$expected」が無い（$name）")
        }
    }
}
