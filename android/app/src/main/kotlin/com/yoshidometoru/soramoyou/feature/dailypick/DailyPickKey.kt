// ⭐️ 今日のおすすめの日付の鍵（dailyPicks/{yyyy-MM-dd} の文書 ID）を作る（iOS: Services/DailyPickKey.swift）
package com.yoshidometoru.soramoyou.feature.dailypick

import java.time.Instant
import java.time.LocalDate
import java.time.ZoneOffset
import java.util.Locale

/**
 * 「今日のおすすめのそらもよう」の日付の鍵。サーバー（functions/dailyPickCore.js の dateKeyForInstant）と同じ決め方にする。
 *
 * 日本時間で「今 − 7 時間」の日付＝6:59:59 までは前日、7:00 から当日。
 * 端末のタイムゾーン・暦・言語の設定に左右されないよう、日本時間は固定の +9 時間で扱い（日本に夏時間は無い）、
 * 年月日の数字から自前で yyyy-MM-dd を組み立てる（端末の既定の地域の数字の字形も使わない）。
 * 「今」は引数で受け取る（時計を直接読まない）。
 */
internal object DailyPickKey {

    /** 日本時間で日付が切り替わる時刻（7 時。サーバーの DAY_SWITCH_HOUR_JST と同じ値。iOS: DailyPickKey.switchHourJST）。 */
    const val SWITCH_HOUR_JST: Long = 7

    /** 日本時間。端末の設定を読まないよう、地域の名前でなく固定のずれで持つ。 */
    private val JST: ZoneOffset = ZoneOffset.ofHours(9)

    /** 1 時間の秒数。 */
    private const val SECONDS_PER_HOUR = 3600L

    /**
     * 今日の鍵と前日の鍵。
     *
     * @property today 今日のおすすめの鍵（yyyy-MM-dd）。
     * @property fallback その前日の鍵。今日の文書がまだ無いときに見る。
     */
    data class Keys(val today: String, val fallback: String)

    /** [now] の時点の今日の鍵と前日の鍵を返す（iOS: DailyPickKey.keys(now:)）。 */
    fun keys(now: Instant): Keys {
        // 「今 − 7 時間」の瞬間の、日本時間での日付を鍵にする（サーバーの「UTC に (9 − 7) 時間足して日付部分を取る」と同じ結果）
        val shifted = now.minusSeconds(SWITCH_HOUR_JST * SECONDS_PER_HOUR).atOffset(JST).toLocalDate()
        // 前日は鍵の日付の前日（暦で 1 日戻す。月・年・うるう日をまたいでも正しい）
        return Keys(today = format(shifted), fallback = format(shifted.minusDays(1)))
    }

    /** 日付を yyyy-MM-dd にする（iOS の `%04d-%02d-%02d` と同じ。ROOT で数字をいつも半角にする）。 */
    private fun format(date: LocalDate): String =
        String.format(Locale.ROOT, "%04d-%02d-%02d", date.year, date.monthValue, date.dayOfMonth)
}
