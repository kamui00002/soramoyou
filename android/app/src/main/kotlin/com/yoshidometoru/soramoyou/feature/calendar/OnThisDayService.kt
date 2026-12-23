// ⭐️ 「N年前の今日の空」の抽出（純関数。iOS: Services/OnThisDayService.swift）
package com.yoshidometoru.soramoyou.feature.calendar

import com.yoshidometoru.soramoyou.data.model.PostView
import java.time.Instant
import java.time.ZoneId

/**
 * 「N年前の今日の空」1 件（iOS の `OnThisDayMemory`）。
 *
 * @property post 元の投稿。
 * @property yearsAgo 何年前か（1 は去年）。
 */
data class OnThisDayMemory(val post: PostView, val yearsAgo: Int)

/** 「N年前の今日の空」の抽出（iOS の `OnThisDayService`）。 */
internal object OnThisDayService {

    /**
     * 今日と同じ月日に撮った（撮影日が無ければ投稿した）過去の年の投稿を、新しい年の順（yearsAgo の小さい順）で返す。
     * 基準は `capturedAt ?: createdAt`（iOS: OnThisDayService.swift:45-46。連続日数とは違い、空の記録なので撮影日が軸）。
     * 同じ月日でも今年と未来の年は入れない。2 月 29 日は、今日も 2 月 29 日のときだけ当たる（2 月 28 日や 3 月 1 日へは寄せない。iOS も同じ）。
     * 同じ年の投稿の並びは、渡された順のまま。日時が無い・範囲外の投稿は入れない。
     *
     * iOS はここだけ端末の暦（`.current`）を使い、和暦などの端末では年の差がずれうるが、Android はグレゴリオ暦で数える。
     */
    fun memories(posts: List<PostView>, today: Instant, zone: ZoneId): List<OnThisDayMemory> {
        val todayDate = today.toLocalDateOrNull(zone) ?: return emptyList()
        return posts
            .mapNotNull { post ->
                val date = (post.capturedAt ?: post.createdAt)?.toLocalDateOrNull(zone) ?: return@mapNotNull null
                val sameMonthDay = date.monthValue == todayDate.monthValue && date.dayOfMonth == todayDate.dayOfMonth
                if (sameMonthDay && date.year < todayDate.year) OnThisDayMemory(post, todayDate.year - date.year) else null
            }
            .sortedBy { it.yearsAgo }
    }
}
