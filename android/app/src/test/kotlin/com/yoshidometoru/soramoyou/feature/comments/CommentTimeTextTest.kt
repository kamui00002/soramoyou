// ⭐️ コメントの時刻の文字の単体テスト（android-comments 要件 1.8・1.9）。期待は iOS 27.0 の実際の出力
package com.yoshidometoru.soramoyou.feature.comments

import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import java.time.ZonedDateTime
import java.util.Locale
import kotlin.test.Test
import kotlin.test.assertEquals

class CommentTimeTextTest {

    private val tokyo = ZoneId.of("Asia/Tokyo")

    private fun at(text: String): Instant = ZonedDateTime.parse("$text+09:00[Asia/Tokyo]").toInstant()

    private fun text(ago: Duration, now: Instant = at("2026-12-29T12:00:00")) = commentTimeText(now.minus(ago), now, tokyo)

    @Test
    fun `経った時間ごとの文字は、今の時刻が真夜中の前後でも昼でも iOS と同じ`() {
        val expected = listOf(
            Duration.ZERO to "今",
            Duration.ofMillis(900) to "今",
            Duration.ofSeconds(1) to "1 秒前",
            Duration.ofMillis(59_600) to "59 秒前",
            Duration.ofMinutes(1) to "1 分前",
            Duration.ofMinutes(5) to "5 分前",
            Duration.ofSeconds(3599) to "59 分前",
            Duration.ofHours(1) to "1 時間前",
            Duration.ofSeconds(86_399) to "23 時間前",
            Duration.ofHours(24) to "昨日",
            Duration.ofHours(25) to "昨日",
            Duration.ofHours(47) to "昨日",
            Duration.ofHours(48) to "一昨日",
            Duration.ofHours(71) to "一昨日",
            Duration.ofHours(72) to "3 日前",
            Duration.ofHours(167) to "6 日前",
            Duration.ofDays(7) to "先週",
            Duration.ofDays(13) to "先週",
            Duration.ofDays(14) to "2 週間前",
            Duration.ofDays(29) to "4 週間前",
            Duration.ofDays(30) to "先月",
            Duration.ofDays(60) to "先月",
            Duration.ofDays(61) to "2 か月前",
            Duration.ofDays(364) to "11 か月前",
            Duration.ofDays(365) to "昨年",
            Duration.ofDays(729) to "昨年",
            Duration.ofDays(730) to "2 年前",
        )
        listOf("2026-12-29T00:30:00", "2026-12-29T12:00:00", "2026-12-29T23:30:00").forEach { now ->
            assertEquals(expected.map { it.second }, expected.map { text(it.first, at(now)) }, now)
        }
    }

    @Test
    fun `月は、今から暦の1か月ずつ戻して数える`() {
        fun text(now: String, written: String) = commentTimeText(at(written), at(now), tokyo)
        assertEquals("9 か月前", text("2026-12-29T12:00:00", "2026-02-28T12:00:01"))
        assertEquals("先月", text("2027-03-31T12:00:00", "2027-02-28T12:00:00"))
        assertEquals("4 週間前", text("2027-03-31T12:00:00", "2027-02-28T12:00:01"))
        assertEquals("4 週間前", text("2027-02-28T12:00:00", "2027-01-31T12:00:00"))
    }

    @Test
    fun `未来の時刻は今と同じ`() = assertEquals("今", text(Duration.ofSeconds(-60)))

    @Test
    fun `端末の言語が英語でも日本語のまま`() {
        val before = Locale.getDefault()
        try {
            Locale.setDefault(Locale.US)
            assertEquals("5 分前", text(Duration.ofMinutes(5)))
        } finally {
            Locale.setDefault(before)
        }
    }
}
