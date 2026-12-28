// ⭐️ 空図鑑の集計：自分の投稿から、集めた空の種類・時間帯・季節を数える純関数（iOS: Models/SkyCollection.swift・Season.swift・Services/SkyCollectionAggregator.swift）
package com.yoshidometoru.soramoyou.feature.zukan

import com.yoshidometoru.soramoyou.contract.model.SkyType
import com.yoshidometoru.soramoyou.contract.model.TimeOfDay
import com.yoshidometoru.soramoyou.contract.rules.TimeOfDayResolver
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.feature.calendar.toLocalDateOrNull
import java.time.Instant
import java.time.ZoneId

/** 季節（iOS の `Season`）。並びは iOS の宣言の順。 */
enum class Season {
    SPRING,
    SUMMER,
    AUTUMN,
    WINTER,
    ;

    companion object {
        /** 月（1〜12）から季節を決める。3〜5 月が春・6〜8 月が夏・9〜11 月が秋・12〜2 月が冬（iOS: Season.swift の `from(date:)`）。 */
        fun fromMonth(month: Int): Season = when (month) {
            in 3..5 -> SPRING
            in 6..8 -> SUMMER
            in 9..11 -> AUTUMN
            else -> WINTER
        }
    }
}

/** 図鑑の表の 1 マス（空の種類 × 時間帯）。 */
data class SkyTimeCell(val skyType: SkyType, val timeOfDay: TimeOfDay)

/**
 * 集めた空（iOS の `CollectionState`。都道府県は持たない。Android の図鑑は位置情報を読まないため）。
 *
 * @property skyTimeCells 種類と時間帯が両方わかる投稿で埋まったマス。
 * @property totalPosts 集計した投稿の数。種類の無い投稿も数える。
 * @property longestStreak 過去最長の連続投稿日数（連続のバッジに使う。今の連続ではないので、一度達成したら失われない）。
 */
data class SkyCollection(
    val skyTypes: Set<SkyType> = emptySet(),
    val timesOfDay: Set<TimeOfDay> = emptySet(),
    val seasons: Set<Season> = emptySet(),
    val skyTimeCells: Set<SkyTimeCell> = emptySet(),
    val totalPosts: Int = 0,
    val longestStreak: Int = 0,
) {
    /** このマスを集めたか。 */
    fun isCollected(skyType: SkyType, timeOfDay: TimeOfDay): Boolean = SkyTimeCell(skyType, timeOfDay) in skyTimeCells
}

/** 投稿から [SkyCollection] を作る（iOS の `SkyCollectionAggregator` と `PostCollectionMeta(from:)`）。 */
internal object SkyCollectionAggregator {

    /**
     * [posts] を集計する。わからない軸は数えない（投稿の数には入れる）。
     *
     * - 時間帯：保存済みの値 → 撮影日時 → 投稿日時の順。日時から決めるときは [zone] の「時」を使う（[TimeOfDayResolver] の注意のとおり）
     * - 季節：撮影日時 → 投稿日時の順
     * - 日時がどちらも無い投稿は、季節に数えない。iOS は投稿日時が無いと「読んだ時刻」で埋めるが、Android は埋めない
     *
     * @param longestStreak 連続日数の計算の結果。日付の集まりからしか出せないので、呼び出し側が渡す。
     */
    fun aggregate(posts: List<PostView>, zone: ZoneId, longestStreak: Int = 0): SkyCollection {
        val skyTypes = mutableSetOf<SkyType>()
        val timesOfDay = mutableSetOf<TimeOfDay>()
        val seasons = mutableSetOf<Season>()
        val cells = mutableSetOf<SkyTimeCell>()
        posts.forEach { post ->
            val takenAt = post.capturedAt ?: post.createdAt
            val timeOfDay = post.timeOfDay ?: takenAt?.timeOfDayOrNull(zone)
            val season = takenAt?.toLocalDateOrNull(zone)?.let { Season.fromMonth(it.monthValue) }
            post.skyType?.let { skyTypes += it }
            timeOfDay?.let { timesOfDay += it }
            season?.let { seasons += it }
            if (post.skyType != null && timeOfDay != null) cells += SkyTimeCell(post.skyType, timeOfDay)
        }
        return SkyCollection(skyTypes, timesOfDay, seasons, cells, totalPosts = posts.size, longestStreak = longestStreak)
    }

    /** [zone] での「時」から時間帯を決める。java.time の範囲を超える日時は null（[toLocalDateOrNull] と同じ扱い）。 */
    private fun Instant.timeOfDayOrNull(zone: ZoneId): TimeOfDay? =
        if (toLocalDateOrNull(zone) == null) null else TimeOfDayResolver.fromLocalHour(atZone(zone).hour)
}
