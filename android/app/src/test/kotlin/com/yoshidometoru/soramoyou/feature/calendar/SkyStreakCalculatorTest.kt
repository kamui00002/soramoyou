// ⭐️ 連続投稿日数の計算の単体テスト
package com.yoshidometoru.soramoyou.feature.calendar

import java.time.Instant
import java.time.ZoneId
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/**
 * 期待値は iOS の `SkyStreakCalculatorTests`（Soramoyou/SoramoyouTests/SkyStreakCalculatorTests.swift）から取る。
 * 「1 日 ＝ 投稿日（createdAt）の暦日」という製品判断（iOS: SkyStreakCalculator.swift:7-10）を、同じ表で固定する。
 */
class SkyStreakCalculatorTest {

    private fun calc(vararg posts: com.yoshidometoru.soramoyou.data.model.PostView, today: Instant, zone: ZoneId = TOKYO) =
        SkyStreakCalculator.calculate(posts.toList(), today, zone)

    @Test
    fun `投稿が無ければ空の状態`() {
        // iOS: SkyStreakCalculatorTests.swift:28-31
        assertEquals(SkyStreakState.EMPTY, calc(today = at(2026, 6, 7)))
    }

    @Test
    fun `今日 1 件だけなら連続 1・最長 1・今日投稿済み`() {
        // iOS: SkyStreakCalculatorTests.swift:33-42
        val state = calc(post("a", createdAt = at(2026, 6, 7, 8)), today = at(2026, 6, 7))

        assertEquals(1, state.currentStreak)
        assertEquals(1, state.longestStreak)
        assertTrue(state.didPostToday)
    }

    @Test
    fun `今日まで 3 日続けば連続 3`() {
        // iOS: SkyStreakCalculatorTests.swift:46-56
        val state = calc(
            post("a", createdAt = at(2026, 6, 5)),
            post("b", createdAt = at(2026, 6, 6)),
            post("c", createdAt = at(2026, 6, 7)),
            today = at(2026, 6, 7),
        )

        assertEquals(3, state.currentStreak)
        assertTrue(state.didPostToday)
    }

    @Test
    fun `昨日までの連続は、今日まだでも継続中として数える`() {
        // iOS: SkyStreakCalculatorTests.swift:58-69
        val state = calc(
            post("a", createdAt = at(2026, 6, 4)),
            post("b", createdAt = at(2026, 6, 5)),
            post("c", createdAt = at(2026, 6, 6)),
            today = at(2026, 6, 7),
        )

        assertEquals(3, state.currentStreak)
        assertFalse(state.didPostToday)
    }

    @Test
    fun `一昨日で止まっていれば連続は 0 で、最長には残る`() {
        // iOS: SkyStreakCalculatorTests.swift:71-82
        val state = calc(
            post("a", createdAt = at(2026, 6, 3)),
            post("b", createdAt = at(2026, 6, 4)),
            post("c", createdAt = at(2026, 6, 5)),
            today = at(2026, 6, 7),
        )

        assertEquals(0, state.currentStreak)
        assertEquals(3, state.longestStreak)
    }

    @Test
    fun `途切れても最長は残る`() {
        // iOS: SkyStreakCalculatorTests.swift:86-99（6/1〜6/3 の 3 連続・6/5 単発・今日 6/7 単発）
        val state = calc(
            post("a", createdAt = at(2026, 6, 1)),
            post("b", createdAt = at(2026, 6, 2)),
            post("c", createdAt = at(2026, 6, 3)),
            post("d", createdAt = at(2026, 6, 5)),
            post("e", createdAt = at(2026, 6, 7)),
            today = at(2026, 6, 7),
        )

        assertEquals(3, state.longestStreak)
        assertEquals(1, state.currentStreak)
    }

    @Test
    fun `同じ日に 3 回投稿しても 1 日として数える`() {
        // iOS: SkyStreakCalculatorTests.swift:101-112
        val state = calc(
            post("a", createdAt = at(2026, 6, 7, 6)),
            post("b", createdAt = at(2026, 6, 7, 12)),
            post("c", createdAt = at(2026, 6, 7, 20)),
            today = at(2026, 6, 7),
        )

        assertEquals(1, state.currentStreak)
        assertEquals(1, state.longestStreak)
    }

    @Test
    fun `月をまたいでも連続する`() {
        // iOS: SkyStreakCalculatorTests.swift:114-124
        val state = calc(post("a", createdAt = at(2026, 5, 31)), post("b", createdAt = at(2026, 6, 1)), today = at(2026, 6, 1))

        assertEquals(2, state.currentStreak)
        assertEquals(2, state.longestStreak)
    }

    @Test
    fun `撮影日は数えず、投稿日で数える`() {
        // iOS: SkyStreakCalculatorTests.swift:128-140（撮影日が 3 日連続でも、投稿日が同じ 1 日なら 1 日分）
        val state = calc(
            post("a", createdAt = at(2026, 6, 7, 9), capturedAt = at(2026, 6, 1)),
            post("b", createdAt = at(2026, 6, 7, 10), capturedAt = at(2026, 6, 2)),
            post("c", createdAt = at(2026, 6, 7, 11), capturedAt = at(2026, 6, 3)),
            today = at(2026, 6, 7),
        )

        assertEquals(1, state.currentStreak)
        assertEquals(1, state.longestStreak)
    }

    @Test
    fun `投稿があった日の集まりを返す`() {
        // iOS: SkyStreakCalculatorTests.swift:144-155
        val state = calc(post("a", createdAt = at(2026, 6, 5)), post("b", createdAt = at(2026, 6, 7)), today = at(2026, 6, 7))

        assertEquals(setOf(day(2026, 6, 5), day(2026, 6, 7)), state.postedDays)
        assertFalse(day(2026, 6, 6) in state.postedDays)
    }

    // ── Android で足した境界（iOS のテストには無い。式は iOS と同じ：SkyStreakCalculator.swift:69-103）──

    @Test
    fun `うるう日をはさんでも連続する`() {
        // 2028 は うるう年：2/28 → 2/29 → 3/1
        val state = calc(
            post("a", createdAt = at(2028, 2, 28)),
            post("b", createdAt = at(2028, 2, 29)),
            post("c", createdAt = at(2028, 3, 1)),
            today = at(2028, 3, 1),
        )

        assertEquals(3, state.currentStreak)
    }

    @Test
    fun `うるう年でない年は、2 月 28 日の次は 3 月 1 日で連続する`() {
        val state = calc(post("a", createdAt = at(2027, 2, 28)), post("b", createdAt = at(2027, 3, 1)), today = at(2027, 3, 1))

        assertEquals(2, state.currentStreak)
    }

    @Test
    fun `年をまたいでも連続する`() {
        val state = calc(post("a", createdAt = at(2026, 12, 31, 23)), post("b", createdAt = at(2027, 1, 1, 0)), today = at(2027, 1, 1, 9))

        assertEquals(2, state.currentStreak)
    }

    @Test
    fun `夏時間の切り替えの日も 1 日として連続する`() {
        // ニューヨークは 2026-03-08 に 23 時間の日がある。3/7・3/8・3/9 は 3 日連続
        val newYork = ZoneId.of("America/New_York")
        val state = calc(
            post("a", createdAt = at(2026, 3, 7, 12, newYork)),
            post("b", createdAt = at(2026, 3, 8, 12, newYork)),
            post("c", createdAt = at(2026, 3, 9, 12, newYork)),
            today = at(2026, 3, 9, 12, newYork),
            zone = newYork,
        )

        assertEquals(3, state.currentStreak)
        assertEquals(3, state.longestStreak)
    }

    @Test
    fun `今日の判定と投稿日の丸めには同じ時間帯を使う`() {
        // 世界時の 6/6 15:30 は、日本では 6/7 0:30。日本の時間帯なら今日の投稿、UTC なら昨日の投稿
        val instant = Instant.parse("2026-06-06T15:30:00Z")
        val now = Instant.parse("2026-06-07T03:00:00Z")

        assertTrue(calc(post("a", createdAt = instant), today = now, zone = TOKYO).didPostToday)
        assertFalse(calc(post("a", createdAt = instant), today = now, zone = ZoneId.of("UTC")).didPostToday)
    }

    @Test
    fun `未来の日付は継続中の数に入らず、最長には入る`() {
        // 今日 6/7 に投稿が無く、昨日も無いので継続は 0。未来の 6/9・6/10 は 2 連続として最長に入る（iOS も同じ式）
        val state = calc(post("a", createdAt = at(2026, 6, 9)), post("b", createdAt = at(2026, 6, 10)), today = at(2026, 6, 7))

        assertEquals(0, state.currentStreak)
        assertEquals(2, state.longestStreak)
        assertFalse(state.didPostToday)
    }

    @Test
    fun `投稿日時が無い投稿と範囲外の日時は数えず、落ちない`() {
        val state = calc(
            post("none"),
            post("max", createdAt = Instant.MAX),
            post("min", createdAt = Instant.MIN),
            post("ok", createdAt = at(2026, 6, 7)),
            today = at(2026, 6, 7),
        )

        assertEquals(1, state.currentStreak)
        assertEquals(setOf(day(2026, 6, 7)), state.postedDays)
    }

    @Test
    fun `今の日時が範囲外でも落ちず、継続は 0`() {
        val state = calc(post("a", createdAt = at(2026, 6, 7)), today = Instant.MAX)

        assertEquals(0, state.currentStreak)
        assertEquals(1, state.longestStreak)
        assertFalse(state.didPostToday)
    }
}
