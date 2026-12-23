// ⭐️ 「N年前の今日の空」の抽出の単体テスト
package com.yoshidometoru.soramoyou.feature.calendar

import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** 期待値は iOS の `OnThisDayServiceTests`（Soramoyou/SoramoyouTests/OnThisDayServiceTests.swift）から取る。 */
class OnThisDayServiceTest {

    @Test
    fun `同じ月日の過去の年だけを、新しい年の順で返す`() {
        // iOS: OnThisDayServiceTests.swift:17-28
        val posts = listOf(
            post("a", capturedAt = at(2025, 6, 4)), // 1 年前
            post("b", capturedAt = at(2024, 6, 4)), // 2 年前
            post("c", capturedAt = at(2025, 6, 5)), // 別の日 → 除く
            post("d", capturedAt = at(2026, 6, 4)), // 今年 → 除く
        )

        val memories = OnThisDayService.memories(posts, at(2026, 6, 4), TOKYO)

        assertEquals(listOf("a", "b"), memories.map { it.post.postId.value })
        assertEquals(listOf(1, 2), memories.map { it.yearsAgo })
    }

    @Test
    fun `古い年が先に渡されても、新しい年の順に並ぶ`() {
        // iOS: OnThisDayService.swift:57-58 の並べ替え（上のテストは新しい年が先なので、並べ替えを外しても通る。逆順で固定する）
        val posts = listOf(post("old", capturedAt = at(2023, 6, 4)), post("new", capturedAt = at(2025, 6, 4)))

        assertEquals(listOf("new", "old"), OnThisDayService.memories(posts, at(2026, 6, 4), TOKYO).map { it.post.postId.value })
    }

    @Test
    fun `今年と未来の年は入れない`() {
        // iOS: OnThisDayServiceTests.swift:30-37
        val posts = listOf(post("now", capturedAt = at(2026, 6, 4)), post("future", capturedAt = at(2027, 6, 4)))

        assertTrue(OnThisDayService.memories(posts, at(2026, 6, 4), TOKYO).isEmpty())
    }

    @Test
    fun `当たるものが無ければ空`() {
        // iOS: OnThisDayServiceTests.swift:39-43
        assertTrue(OnThisDayService.memories(listOf(post("x", capturedAt = at(2025, 1, 1))), at(2026, 6, 4), TOKYO).isEmpty())
    }

    @Test
    fun `撮影日が無ければ投稿日で判定する`() {
        // iOS: OnThisDayServiceTests.swift:45-52
        val memories = OnThisDayService.memories(listOf(post("y", createdAt = at(2025, 6, 4))), at(2026, 6, 4), TOKYO)

        assertEquals(1, memories.size)
        assertEquals(1, memories.first().yearsAgo)
    }

    @Test
    fun `撮影日が投稿日より優先される`() {
        // iOS: OnThisDayServiceTests.swift:54-59（撮影日 2025-06-04 は一致・投稿日 2025-01-01 は不一致 → 一致する）
        val post = post("z", createdAt = at(2025, 1, 1), capturedAt = at(2025, 6, 4))

        assertEquals(1, OnThisDayService.memories(listOf(post), at(2026, 6, 4), TOKYO).size)
    }

    @Test
    fun `投稿が無ければ空`() {
        // iOS: OnThisDayServiceTests.swift:61-63
        assertTrue(OnThisDayService.memories(emptyList(), at(2026, 6, 4), TOKYO).isEmpty())
    }

    // ── Android で足した境界（iOS のテストには無い。式は iOS と同じ：OnThisDayService.swift:36-54）──

    @Test
    fun `2 月 29 日は、今日も 2 月 29 日のときだけ当たる`() {
        val posts = listOf(post("leap", capturedAt = at(2024, 2, 29)))

        assertEquals(4, OnThisDayService.memories(posts, at(2028, 2, 29), TOKYO).single().yearsAgo)
        // 2 月 28 日・3 月 1 日へは寄せない
        assertTrue(OnThisDayService.memories(posts, at(2027, 2, 28), TOKYO).isEmpty())
        assertTrue(OnThisDayService.memories(posts, at(2027, 3, 1), TOKYO).isEmpty())
    }

    @Test
    fun `同じ年の投稿は渡された順のまま`() {
        val posts = listOf(post("first", capturedAt = at(2025, 6, 4, 8)), post("second", capturedAt = at(2025, 6, 4, 20)))

        assertEquals(listOf("first", "second"), OnThisDayService.memories(posts, at(2026, 6, 4), TOKYO).map { it.post.postId.value })
    }

    @Test
    fun `日時が無い投稿と範囲外の日時は入れず、今日が範囲外なら空`() {
        val posts = listOf(post("none"), post("max", capturedAt = Instant.MAX), post("ok", capturedAt = at(2025, 6, 4)))

        assertEquals(listOf("ok"), OnThisDayService.memories(posts, at(2026, 6, 4), TOKYO).map { it.post.postId.value })
        assertTrue(OnThisDayService.memories(posts, Instant.MAX, TOKYO).isEmpty())
    }
}
