// ⭐️ 空図鑑のバッジの一覧と、達成・進み具合の判定（iOS: Models/SkyBadge.swift）
package com.yoshidometoru.soramoyou.feature.zukan

import androidx.annotation.StringRes
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.model.SkyType
import com.yoshidometoru.soramoyou.contract.model.TimeOfDay

/** バッジの進み具合（例：10 枚のうち 4 枚）。[current] は [total] を超えない。 */
data class BadgeProgress(val current: Int, val total: Int) {
    val isComplete: Boolean get() = current >= total
}

/**
 * 図鑑のバッジ。並び・条件・名前・説明は iOS の `SkyBadge.all` と同じで、都道府県の「全国の空」（all_47）だけが無い
 * （Android の図鑑は位置情報を読まない。2026-12-24 利用者の決定）。画面にはこの並びのまま出し、達成したものを先に並べ替えない。
 *
 * 達成したかは、進み具合が満ちたかで決める（iOS は 2 つの式を別々に書いているが、同じ結果になる）。
 *
 * @property id iOS と同じ識別子。
 * @property total 達成に要る数。
 */
enum class SkyBadge(
    val id: String,
    @param:StringRes val titleRes: Int,
    @param:StringRes val descriptionRes: Int,
    val total: Int,
    private val count: (SkyCollection) -> Int,
) {
    FIRST_SKY("first_sky", R.string.zukan_badge_first_sky, R.string.zukan_badge_first_sky_description, 1, { it.totalPosts }),
    COLLECTOR_10("collector_10", R.string.zukan_badge_collector_10, R.string.zukan_badge_collector_10_description, 10, { it.totalPosts }),
    ALL_SKY_TYPES(
        "all_sky_types",
        R.string.zukan_badge_all_sky_types,
        R.string.zukan_badge_all_sky_types_description,
        SkyType.entries.size,
        { it.skyTypes.size },
    ),
    ALL_TIMES("all_times", R.string.zukan_badge_all_times, R.string.zukan_badge_all_times_description, TimeOfDay.entries.size, { it.timesOfDay.size }),
    ALL_SEASONS("all_seasons", R.string.zukan_badge_all_seasons, R.string.zukan_badge_all_seasons_description, Season.entries.size, { it.seasons.size }),
    SUNSET_HUNTER(
        "sunset_hunter",
        R.string.zukan_badge_sunset_hunter,
        R.string.zukan_badge_sunset_hunter_description,
        1,
        { if (SkyType.SUNSET in it.skyTypes) 1 else 0 },
    ),
    SUNRISE_HUNTER(
        "sunrise_hunter",
        R.string.zukan_badge_sunrise_hunter,
        R.string.zukan_badge_sunrise_hunter_description,
        1,
        { if (SkyType.SUNRISE in it.skyTypes) 1 else 0 },
    ),
    STREAK_3("streak_3", R.string.zukan_badge_streak_3, R.string.zukan_badge_streak_3_description, 3, { it.longestStreak }),
    STREAK_7("streak_7", R.string.zukan_badge_streak_7, R.string.zukan_badge_streak_7_description, 7, { it.longestStreak }),
    STREAK_30("streak_30", R.string.zukan_badge_streak_30, R.string.zukan_badge_streak_30_description, 30, { it.longestStreak }),
    ;

    fun progress(collection: SkyCollection): BadgeProgress = BadgeProgress(current = count(collection).coerceAtMost(total), total = total)

    fun isUnlocked(collection: SkyCollection): Boolean = progress(collection).isComplete

    /** 画面に出す進み具合。まだ達成していなくて、2 つ以上集めるバッジだけ（iOS: SkyBadgeView）。出さないときは null。 */
    fun visibleProgress(collection: SkyCollection): BadgeProgress? = progress(collection).takeIf { !it.isComplete && it.total >= 2 }
}
