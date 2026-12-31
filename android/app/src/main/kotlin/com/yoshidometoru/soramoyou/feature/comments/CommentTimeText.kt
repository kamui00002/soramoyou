// ⭐️ コメントの時刻の文字（「5 分前」「昨日」。android-comments 要件 1.8・1.9）
package com.yoshidometoru.soramoyou.feature.comments

import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import java.time.ZonedDateTime
import java.time.temporal.ChronoUnit

/**
 * [createdAt] が [now] のどれくらい前かを、日本語で返す。未来の時刻（書いた人の時計が進んでいる）は、今と同じにする。
 *
 * iOS の `CommentRow.timeText` と同じ文字にする（iOS 27.0 の出力と日本時間で突き合わせた。数字の後の空白も iOS のまま）。
 * 端末の言語で変わらないよう、文字はここに直に書く。
 */
internal fun commentTimeText(createdAt: Instant, now: Instant, zone: ZoneId): String {
    val end = now.atZone(zone)
    val start = minOf(createdAt, now).atZone(zone)
    val months = monthsBack(start, end)
    val days = ChronoUnit.DAYS.between(start, end)
    val elapsed = Duration.between(start, end)
    return when {
        months >= 24 -> "${months / 12} 年前"
        months >= 12 -> "昨年"
        months >= 2 -> "$months か月前"
        months == 1L -> "先月"
        days >= 14 -> "${days / 7} 週間前"
        days >= 7 -> "先週"
        days >= 3 -> "$days 日前"
        days == 2L -> "一昨日"
        days == 1L -> "昨日"
        elapsed.toHours() > 0 -> "${elapsed.toHours()} 時間前"
        elapsed.toMinutes() > 0 -> "${elapsed.toMinutes()} 分前"
        elapsed.seconds > 0 -> "${elapsed.seconds} 秒前"
        else -> "今"
    }
}

/**
 * [end] から 1 か月ずつ戻して、[start] を過ぎずに戻れる回数。
 * `MONTHS.between` だけでは、月の日数が違うとき（3/31 と 2/28 など）に 1 多くなることがある。
 */
private fun monthsBack(start: ZonedDateTime, end: ZonedDateTime): Long {
    val months = ChronoUnit.MONTHS.between(start, end)
    return if (end.minusMonths(months).isBefore(start)) months - 1 else months
}
