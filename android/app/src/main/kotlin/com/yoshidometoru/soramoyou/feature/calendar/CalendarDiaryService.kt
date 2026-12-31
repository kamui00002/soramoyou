// ⭐️ 空カレンダー日記の集計：投稿を暦日ごとにまとめる純関数（iOS: Services/CalendarDiaryService.swift）
package com.yoshidometoru.soramoyou.feature.calendar

import com.yoshidometoru.soramoyou.data.model.PostView
import java.time.DateTimeException
import java.time.Instant
import java.time.LocalDate
import java.time.YearMonth
import java.time.ZoneId

/*
 * Compose・Firebase から離した純粋な Kotlin に置く（単体テストで「今」と ZoneId を渡して確かめるため）。
 *
 * 暦日は、端末の時間帯（[ZoneId]）のグレゴリオ暦（java.time の LocalDate は常にグレゴリオ暦）で決める。撮影地の時間帯は見ない
 * （iOS の CalendarDiaryService.swift:14-15 と同じ製品判断）。iOS は和暦などの端末設定で年がずれた不具合を
 * Calendar+Soramoyou.swift で直したが、java.time ではその心配が最初から無い。
 */

/**
 * この日時を、[zone] の暦日にする。java.time の範囲を超える日時（他人が書いた極端な値）は null（その 1 件だけ数えない）。
 * Instant は LocalDate より広い範囲を持つので、変換は例外を投げうる。
 */
internal fun Instant.toLocalDateOrNull(zone: ZoneId): LocalDate? =
    try {
        atZone(zone).toLocalDate()
    } catch (_: DateTimeException) {
        null
    } catch (_: ArithmeticException) {
        null
    }

/** 投稿を、作成日時の新しい順にする。作成日時が無い投稿は末尾、同じ時刻は元の並びのまま（安定な並べ替え）。 */
internal fun List<PostView>.newestFirst(): List<PostView> = sortedByDescending { it.createdAt }

/** 空カレンダー日記の集計（iOS の `CalendarDiaryService`）。 */
internal object CalendarDiaryService {

    /**
     * 投稿を暦日ごとにまとめる。同じ日の複数の投稿は、新しい投稿（作成日時の降順）から並べる。投稿が無い日はキー自体が無い。
     *
     * 日を決める基準は `capturedAt ?: createdAt`（iOS: CalendarDiaryService.swift:36-39。この日記は「空そのもの」を日ごとに
     * 振り返る機能なので撮影日が軸になる。連続日数が投稿日基準なのとは目的が違う）。どちらも無い・範囲外の投稿は数えない。
     * iOS は作成日時が無い投稿を「読んだ時刻」で埋めるので今日のマスに入るが、Android は埋めない（無い日を作らない）。
     */
    fun groupByDay(posts: List<PostView>, zone: ZoneId): Map<LocalDate, List<PostView>> {
        val grouped = LinkedHashMap<LocalDate, MutableList<PostView>>()
        for (post in posts) {
            val day = (post.capturedAt ?: post.createdAt)?.toLocalDateOrNull(zone) ?: continue
            grouped.getOrPut(day) { mutableListOf() } += post
        }
        return grouped.mapValues { (_, list) -> list.newestFirst() }
    }

    /** [month]（年と月）に、投稿が 1 件でもあるか。月ごとの空の表示の判定に使う（iOS: CalendarDiaryViewModel.swift:155-157）。 */
    fun hasPosts(postsByDay: Map<LocalDate, List<PostView>>, month: YearMonth): Boolean =
        postsByDay.keys.any { it.year == month.year && it.monthValue == month.monthValue }
}
