// ⭐️ 気分と額縁の形の文字列値・表示名を iOS 版に固定する単体テスト（気分フレーム）
package com.yoshidometoru.soramoyou.contract.model

import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** 値は Firestore に書かれ、iOS 版も読む。実装の定数を参照せず、iOS の値（Models/Mood.swift）を直に書いて固定する。 */
class MoodTest {

    @Test
    fun `気分の文字列値と表示名は、並び順もiOSと同じ`() {
        assertEquals(
            listOf("calm" to "穏やか", "uplifted" to "高揚", "wistful" to "切ない", "dignified" to "凛", "dreamy" to "夢幻"),
            Mood.entries.map { it.raw to it.displayName },
        )
    }

    @Test
    fun `額縁の形の文字列値と表示名は、並び順もiOSと同じ`() {
        assertEquals(
            listOf("classic" to "クラシック", "matte" to "マット", "bottomBand" to "バンド"),
            FrameStyle.entries.map { it.raw to it.displayName },
        )
    }

    @Test
    fun `iOSのソースにも同じ文字列がある`() {
        val swift = File(System.getProperty("user.dir"), "../../Soramoyou/Soramoyou/Models/Mood.swift").readText()
        (Mood.entries.map { it.raw to it.displayName } + FrameStyle.entries.map { it.raw to it.displayName }).forEach { (raw, name) ->
            assertTrue(Regex("case \\.$raw: +return \"$name\"").containsMatchIn(swift), "iOS の Mood.swift に $raw＝$name が無い")
        }
    }

    @Test
    fun `文字列値から引けるのは完全一致だけ`() {
        Mood.entries.forEach { assertEquals(it, Mood.fromRaw(it.raw)) }
        FrameStyle.entries.forEach { assertEquals(it, FrameStyle.fromRaw(it.raw)) }
        listOf(null, "", "Calm", "calm ", "穏やか", "unknown").forEach { assertNull(Mood.fromRaw(it), "$it") }
        listOf(null, "", "bottomband", "classic ", "バンド").forEach { assertNull(FrameStyle.fromRaw(it), "$it") }
    }
}
