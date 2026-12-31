// ⭐️ 空カレンダー日記の集計（暦日ごとのまとめ）の単体テスト
package com.yoshidometoru.soramoyou.feature.calendar

import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.data.model.PostView
import java.time.Instant
import java.time.LocalDate
import java.time.YearMonth
import java.time.ZoneId
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * 期待値は iOS の `CalendarDiaryServiceTests`（Soramoyou/SoramoyouTests/CalendarDiaryServiceTests.swift）から取る。
 * iOS のテストは端末の暦で日時を作るので、ここでは日本の時間帯に固定して同じ値を再現する。
 */
class CalendarDiaryServiceTest {

    private fun ids(grouped: Map<LocalDate, List<PostView>>, key: LocalDate) =
        grouped[key]?.map { it.postId.value }

    @Test
    fun `撮影日の暦日ごとにまとめる`() {
        // iOS: CalendarDiaryServiceTests.swift:17-25
        val posts = listOf(post("a", capturedAt = at(2026, 6, 1)), post("b", capturedAt = at(2026, 6, 2)))

        val grouped = CalendarDiaryService.groupByDay(posts, TOKYO)

        assertEquals(listOf("a"), ids(grouped, day(2026, 6, 1)))
        assertEquals(listOf("b"), ids(grouped, day(2026, 6, 2)))
    }

    @Test
    fun `同じ日の複数の投稿は新しい順に並ぶ`() {
        // iOS: CalendarDiaryServiceTests.swift:27-41（older 8 時・newer 20 時。入力は古い方が先）
        val posts = listOf(
            post("older", createdAt = at(2026, 6, 1, 8), capturedAt = at(2026, 6, 1, 8)),
            post("newer", createdAt = at(2026, 6, 1, 20), capturedAt = at(2026, 6, 1, 20)),
        )

        assertEquals(listOf("newer", "older"), ids(CalendarDiaryService.groupByDay(posts, TOKYO), day(2026, 6, 1)))
    }

    @Test
    fun `撮影日が無ければ投稿日で数える`() {
        // iOS: CalendarDiaryServiceTests.swift:43-48
        val posts = listOf(post("x", createdAt = at(2026, 6, 15), capturedAt = null))

        assertEquals(listOf("x"), ids(CalendarDiaryService.groupByDay(posts, TOKYO), day(2026, 6, 15)))
    }

    @Test
    fun `撮影日と投稿日が違えば撮影日の日に入る`() {
        // iOS: CalendarDiaryServiceTests.swift:50-56（撮影 6/15・投稿 1/1）
        val posts = listOf(post("y", createdAt = at(2026, 1, 1), capturedAt = at(2026, 6, 15)))

        val grouped = CalendarDiaryService.groupByDay(posts, TOKYO)

        assertEquals(listOf("y"), ids(grouped, day(2026, 6, 15)))
        assertNull(grouped[day(2026, 1, 1)])
    }

    @Test
    fun `月をまたぐ投稿は別の日に分かれる`() {
        // iOS: CalendarDiaryServiceTests.swift:58-67
        val posts = listOf(post("may31", capturedAt = at(2026, 5, 31)), post("jun1", capturedAt = at(2026, 6, 1)))

        val grouped = CalendarDiaryService.groupByDay(posts, TOKYO)

        assertEquals(2, grouped.keys.size)
        assertEquals(listOf("may31"), ids(grouped, day(2026, 5, 31)))
        assertEquals(listOf("jun1"), ids(grouped, day(2026, 6, 1)))
    }

    @Test
    fun `投稿が無ければ空`() {
        // iOS: CalendarDiaryServiceTests.swift:69-71
        assertTrue(CalendarDiaryService.groupByDay(emptyList(), TOKYO).isEmpty())
    }

    @Test
    fun `同じ瞬間でも、時間帯が違えば別の日に入る`() {
        // 暦日は端末の時間帯で丸める（iOS: CalendarDiaryService.swift:14-15 の製品判断）。UTC の 6/1 15:30 は、日本では 6/2 0:30
        val instant = Instant.parse("2026-06-01T15:30:00Z")
        val posts = listOf(post("p", capturedAt = instant))

        assertEquals(listOf("p"), ids(CalendarDiaryService.groupByDay(posts, TOKYO), day(2026, 6, 2)))
        assertEquals(listOf("p"), ids(CalendarDiaryService.groupByDay(posts, ZoneId.of("UTC")), day(2026, 6, 1)))
    }

    @Test
    fun `うるう日と年の境も、その日のマスに入る`() {
        val posts = listOf(
            post("leap", capturedAt = at(2028, 2, 29)),
            post("newYearEve", capturedAt = at(2026, 12, 31, 23)),
            post("newYear", capturedAt = at(2027, 1, 1, 0)),
        )

        val grouped = CalendarDiaryService.groupByDay(posts, TOKYO)

        assertEquals(listOf("leap"), ids(grouped, day(2028, 2, 29)))
        assertEquals(listOf("newYearEve"), ids(grouped, day(2026, 12, 31)))
        assertEquals(listOf("newYear"), ids(grouped, day(2027, 1, 1)))
    }

    @Test
    fun `日時が無い投稿と範囲外の日時の投稿は数えず、落ちない`() {
        // iOS は日時が無い投稿を読んだ時刻で埋めるが、Android は埋めない。極端な日時（Instant の範囲の端）も 1 件だけ飛ばす
        val posts = listOf(
            post("none"),
            post("max", capturedAt = Instant.MAX),
            post("min", createdAt = Instant.MIN),
            post("ok", capturedAt = at(2026, 6, 1)),
        )

        val grouped = CalendarDiaryService.groupByDay(posts, TOKYO)

        assertEquals(setOf(day(2026, 6, 1)), grouped.keys)
    }

    @Test
    fun `同じ時刻の投稿は渡された順のまま、作成日時が無い投稿は末尾`() {
        val posts = listOf(
            post("noCreated", capturedAt = at(2026, 6, 1)),
            post("first", createdAt = at(2026, 6, 1, 9), capturedAt = at(2026, 6, 1)),
            post("second", createdAt = at(2026, 6, 1, 9), capturedAt = at(2026, 6, 1)),
        )

        assertEquals(listOf("first", "second", "noCreated"), ids(CalendarDiaryService.groupByDay(posts, TOKYO), day(2026, 6, 1)))
    }

    @Test
    fun `月に投稿があるかは、年と月で見る`() {
        // iOS: CalendarDiaryViewModelTests.swift:78-94（2026 年 6 月だけに投稿がある）
        val grouped = CalendarDiaryService.groupByDay(listOf(post("1", capturedAt = at(2026, 6, 1))), TOKYO)

        assertTrue(CalendarDiaryService.hasPosts(grouped, YearMonth.of(2026, 6)))
        assertEquals(false, CalendarDiaryService.hasPosts(grouped, YearMonth.of(2026, 7)))
        assertEquals(false, CalendarDiaryService.hasPosts(grouped, YearMonth.of(1999, 1)))
        // 年だけ違う同じ月は別（月の数だけで比べない）
        assertEquals(false, CalendarDiaryService.hasPosts(grouped, YearMonth.of(2025, 6)))
    }

    @Test
    fun `投稿 ID は変わらず、並べ替えで失われない`() {
        val posts = listOf(post("a", createdAt = at(2026, 6, 1, 8), capturedAt = at(2026, 6, 1)), post("b", createdAt = at(2026, 6, 1, 9), capturedAt = at(2026, 6, 1)))

        val all = CalendarDiaryService.groupByDay(posts, TOKYO).values.flatten().map { it.postId }

        assertEquals(setOf(PostId("a"), PostId("b")), all.toSet())
    }
}
