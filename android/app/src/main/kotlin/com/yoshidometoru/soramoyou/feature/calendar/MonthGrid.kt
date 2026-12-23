// ⭐️ 月の表の計算：先頭の空白・日のマス・次の月へ進めるか（純関数。iOS: Views/MonthCalendarGridView.swift:148-166）
package com.yoshidometoru.soramoyou.feature.calendar

import java.time.LocalDate
import java.time.YearMonth

/** 月の表の計算。描画から離して、「今日」を引数で渡して確かめる。曜日は日曜始まり（iOS は日〜土に固定している：MonthCalendarGridView.swift:30-40）。 */
internal object MonthGrid {

    /** 表の 1 行の列数。 */
    const val COLUMNS = 7

    /**
     * 月の 1 日の前に置く空白のマス数。日曜が 0・土曜が 6（iOS: MonthCalendarGridView.swift:149-152）。
     * java.time の曜日は月曜が 1・日曜が 7 なので、7 で割った余りにすると日曜が 0 になる。
     */
    fun leadingBlankCount(month: YearMonth): Int = month.atDay(1).dayOfWeek.value % COLUMNS

    /**
     * 表のマス。先頭の空白（null）・その月の日（1 から）・最後の行を埋める空白（null）の順。個数は 7 の倍数。
     * 最後の行まで埋めるのは、行ごとに同じ列数で並べて、列がそろうようにするため。
     */
    fun cells(month: YearMonth): List<Int?> {
        val leading = leadingBlankCount(month)
        val days = month.lengthOfMonth()
        val trailing = (COLUMNS - (leading + days) % COLUMNS) % COLUMNS
        return List<Int?>(leading) { null } + (1..days).map<Int, Int?> { it } + List<Int?>(trailing) { null }
    }

    /**
     * 次の月へ進めるか。今の月より先へは進めない（未来のカレンダーに意味が無いため）。
     * iOS は「次の月の 1 日が今より前か」で決める（MonthCalendarGridView.swift:163-166）。それは次の月が今の月以前、と同じ。
     */
    fun canMoveToNext(displayed: YearMonth, today: LocalDate): Boolean = displayed < YearMonth.from(today)

    /** 戻る履歴・プロセス終了をまたいで月を残すための、月の通し番号（年 × 12 + 月 − 1）。 */
    fun indexOf(month: YearMonth): Long = month.year * 12L + (month.monthValue - 1)

    /** [indexOf] の逆。 */
    fun monthOfIndex(index: Long): YearMonth =
        YearMonth.of(Math.floorDiv(index, 12L).toInt(), Math.floorMod(index, 12L).toInt() + 1)
}
