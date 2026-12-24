// ⭐️ 月の表の計算（先頭の空白・マス・次の月へ進めるか）の単体テスト
package com.yoshidometoru.soramoyou.feature.calendar

import java.time.YearMonth
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * 期待値の曜日は、iOS の式（MonthCalendarGridView.swift:149-152：(月初の曜日 − 日曜始まり) の 7 の剰余）で手計算した。
 * 2026-01-01 は木曜なので、2026-02-01 は日曜、2026-08-01 は土曜、2026-12-01 は火曜。
 */
class MonthGridTest {

    @Test
    fun `月の 1 日が日曜なら先頭の空白は 0`() {
        assertEquals(0, MonthGrid.leadingBlankCount(YearMonth.of(2026, 2)))
    }

    @Test
    fun `月の 1 日が火曜なら先頭の空白は 2`() {
        assertEquals(2, MonthGrid.leadingBlankCount(YearMonth.of(2026, 12)))
    }

    @Test
    fun `月の 1 日が土曜なら先頭の空白は 6`() {
        assertEquals(6, MonthGrid.leadingBlankCount(YearMonth.of(2026, 8)))
    }

    @Test
    fun `マスは先頭の空白・日・最後の空白の順で、7 の倍数になる`() {
        val december = MonthGrid.cells(YearMonth.of(2026, 12))

        assertEquals(35, december.size)
        assertEquals(listOf<Int?>(null, null, 1, 2), december.take(4))
        assertEquals(31, december.filterNotNull().size)
        assertEquals(31, december.filterNotNull().last())
        assertNull(december.last()) // 12/31 は木曜。金・土の 2 マスが空白
        assertEquals(2, december.takeLast(2).count { it == null })
    }

    @Test
    fun `ちょうど 4 行で収まる 2 月は、空白を足さない`() {
        // 2026 年 2 月は日曜始まり・28 日
        val february = MonthGrid.cells(YearMonth.of(2026, 2))

        assertEquals((1..28).toList(), february)
    }

    @Test
    fun `うるう年の 2 月は 29 日ある`() {
        assertEquals(29, MonthGrid.cells(YearMonth.of(2028, 2)).filterNotNull().size)
        assertEquals(28, MonthGrid.cells(YearMonth.of(2027, 2)).filterNotNull().size)
    }

    @Test
    fun `土曜始まりの 31 日の月は 6 行になる`() {
        assertEquals(42, MonthGrid.cells(YearMonth.of(2026, 8)).size)
    }

    @Test
    fun `今の月より先へは進めない`() {
        val today = day(2026, 12, 23)

        assertTrue(MonthGrid.canMoveToNext(YearMonth.of(2026, 11), today))
        assertFalse(MonthGrid.canMoveToNext(YearMonth.of(2026, 12), today))
        assertFalse(MonthGrid.canMoveToNext(YearMonth.of(2027, 1), today))
    }

    @Test
    fun `月の初日と末日でも、今の月から先へは進めない`() {
        assertFalse(MonthGrid.canMoveToNext(YearMonth.of(2026, 12), day(2026, 12, 1)))
        assertFalse(MonthGrid.canMoveToNext(YearMonth.of(2026, 12), day(2026, 12, 31)))
        // 年をまたぐ：12 月から 1 月へは、今が 1 月になってから
        assertTrue(MonthGrid.canMoveToNext(YearMonth.of(2026, 12), day(2027, 1, 1)))
    }

    @Test
    fun `月の通し番号は往復でき、年をまたぐ`() {
        listOf(YearMonth.of(2026, 12), YearMonth.of(2027, 1), YearMonth.of(2026, 1), YearMonth.of(1, 1), YearMonth.of(0, 12)).forEach {
            assertEquals(it, MonthGrid.monthOfIndex(MonthGrid.indexOf(it)))
        }
        assertEquals(YearMonth.of(2027, 1), MonthGrid.monthOfIndex(MonthGrid.indexOf(YearMonth.of(2026, 12)) + 1))
        assertEquals(YearMonth.of(2025, 12), MonthGrid.monthOfIndex(MonthGrid.indexOf(YearMonth.of(2026, 1)) - 1))
    }
}
