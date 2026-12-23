// ⭐️ 連続投稿日数の計算（純関数。iOS: Services/SkyStreakCalculator.swift）
package com.yoshidometoru.soramoyou.feature.calendar

import com.yoshidometoru.soramoyou.data.model.PostView
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

/**
 * 連続日数の計算結果（iOS の `SkyStreakState`）。
 *
 * @property currentStreak 継続中の連続日数。今日まだ投稿していなくても、昨日まで続いていれば継続中として数える
 *   （今日が終わるまで切れない、という一般的な連続日数の作り）。
 * @property longestStreak 過去最長の連続日数。
 * @property didPostToday 今日すでに投稿したか（「今日も撮ろう」を出すかどうか）。
 * @property postedDays 投稿があった暦日の集まり。
 */
data class SkyStreakState(
    val currentStreak: Int,
    val longestStreak: Int,
    val didPostToday: Boolean,
    val postedDays: Set<LocalDate>,
) {
    companion object {
        /** 投稿が 1 件も無い（または、読めなかった）ときの状態。 */
        val EMPTY = SkyStreakState(currentStreak = 0, longestStreak = 0, didPostToday = false, postedDays = emptySet())
    }
}

/** 連続日数の計算（iOS の `SkyStreakCalculator`）。 */
internal object SkyStreakCalculator {

    /**
     * 投稿から連続日数を計算する。「1 日」は**投稿日（createdAt）**の暦日で数え、撮影日（capturedAt）は見ない。
     * 連続日数は「毎日アプリで投稿する習慣」の記録なので行動した日が基準で、撮影日だと過去の写真をまとめて載せたときに
     * 遡って連続が成り立ってしまう（iOS: SkyStreakCalculator.swift:7-10 の製品判断）。
     * 投稿日時が無い・範囲外の投稿は数えない。iOS は無い日時を「読んだ時刻」で埋めるので今日に数えるが、Android は埋めない。
     *
     * 日の比較は、暦日を通し番号（エポックからの日数）にして行う。月またぎ・うるう日・夏時間の切り替えの日も、1 日の差は 1 のまま。
     * 未来の日付は、継続中の数には入らない（終端が今日か昨日だから）が、最長には入る（iOS も同じ）。
     *
     * @param today 今の日時。今日の判定と投稿日の丸めには、同じ [zone] を使う（時間帯のずれで 1 日ずれないように）。
     */
    fun calculate(posts: List<PostView>, today: Instant, zone: ZoneId): SkyStreakState {
        val days = posts.mapNotNullTo(mutableSetOf()) { it.createdAt?.toLocalDateOrNull(zone) }
        if (days.isEmpty()) return SkyStreakState.EMPTY

        val epochs = days.mapTo(mutableSetOf()) { it.toEpochDay() }
        val todayEpoch = today.toLocalDateOrNull(zone)?.toEpochDay()
        val didPostToday = todayEpoch != null && todayEpoch in epochs

        // 現在の連続：終端（今日投稿済みなら今日、まだなら昨日）から 1 日ずつ遡る。どちらも無ければ途切れている
        var current = 0
        val anchor = when {
            todayEpoch == null -> null
            todayEpoch in epochs -> todayEpoch
            todayEpoch - 1 in epochs -> todayEpoch - 1
            else -> null
        }
        if (anchor != null) {
            var cursor = anchor
            while (cursor in epochs) {
                current++
                cursor--
            }
        }

        // 最長の連続：並べた暦日を順に見て、前の日の翌日なら延ばし、そうでなければ 1 から数え直す
        var longest = 0
        var run = 0
        var previous: Long? = null
        for (epoch in epochs.sorted()) {
            run = if (previous != null && epoch - previous == 1L) run + 1 else 1
            longest = maxOf(longest, run)
            previous = epoch
        }

        return SkyStreakState(currentStreak = current, longestStreak = longest, didPostToday = didPostToday, postedDays = days)
    }
}
