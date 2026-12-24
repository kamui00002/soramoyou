// ⭐️ 今日のおすすめの日付の鍵（DailyPickKey）の単体テスト（iOS: SoramoyouTests/DailyPickKeyTests.swift の写し）
package com.yoshidometoru.soramoyou.feature.dailypick

import java.time.Instant
import java.util.Locale
import java.util.TimeZone
import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * サーバー（functions/dailyPickCore.js の dateKeyForInstant）と同じ「日本時間で 7 時に切り替わる」決め方を確かめる。
 * 瞬間は UTC の文字列から作り、端末の時間帯に頼らない。期待値は iOS のテストの値をそのまま写した（行番号は各テストの注記）。
 *
 * 壊すと赤になる所（DailyPickKey.kt）：
 * - SWITCH_HOUR_JST を 7 から 0 にする → 7 時の 1 秒前・0 時・月・年・うるう日の「手前」を見るテストと、切り替え時刻の固定値のテストが赤
 *   （7 時ちょうど・23:59 のテストは 0 時切り替えでも同じ値になるので赤にならない。iOS のテストの陽性対照の記録と同じ）
 * - JST を、端末の既定の時間帯（systemDefault）に替える → 端末の時間帯に左右されないテストが赤
 * - fallback を shifted.minusDays(1) でなく today と同じにする → fallback を見る全てのテストが赤
 */
class DailyPickKeyTest {

    private fun keys(iso: String) = DailyPickKey.keys(Instant.parse(iso))

    // 7 時の切り替え

    @Test
    fun `7時ちょうどは当日`() {
        // iOS: DailyPickKeyTests.swift:38（07:00:00 JST = 前日 22:00:00Z）
        assertEquals("2026-10-25", keys("2026-10-24T22:00:00Z").today)
    }

    @Test
    fun `7時の1秒前は前日`() {
        // iOS: :44（06:59:59 JST = 前日 21:59:59Z）
        assertEquals("2026-10-24", keys("2026-10-24T21:59:59Z").today)
    }

    @Test
    fun `切り替えちょうどは今日と前日がサーバーの例と同じ`() {
        // iOS: :50
        assertEquals(DailyPickKey.Keys("2026-10-25", "2026-10-24"), keys("2026-10-24T22:00:00Z"))
    }

    @Test
    fun `切り替えの1秒前は今日と前日がサーバーの例と同じ`() {
        // iOS: :57
        assertEquals(DailyPickKey.Keys("2026-10-24", "2026-10-23"), keys("2026-10-24T21:59:59Z"))
    }

    @Test
    fun `日本時間の23時59分は同じ日の鍵`() {
        // iOS: :64（23:59 JST = 14:59Z）
        assertEquals("2026-10-25", keys("2026-10-25T14:59:00Z").today)
    }

    @Test
    fun `日本時間の0時はまだ前の日の鍵で7時まで切り替わらない`() {
        // iOS: :70（00:00 JST = 前日 15:00Z）
        assertEquals(DailyPickKey.Keys("2026-10-25", "2026-10-24"), keys("2026-10-25T15:00:00Z"))
    }

    // 月・年・うるう日のまたぎ

    @Test
    fun `月またぎの7時前は前の月の鍵`() {
        // iOS: :79
        assertEquals(DailyPickKey.Keys("2026-10-31", "2026-10-30"), keys("2026-10-31T21:59:00Z"))
    }

    @Test
    fun `月またぎの7時は新しい月の鍵で前日は前の月の末日`() {
        // iOS: :86
        assertEquals(DailyPickKey.Keys("2026-11-01", "2026-10-31"), keys("2026-10-31T22:00:00Z"))
    }

    @Test
    fun `年またぎの7時前は前の年の鍵`() {
        // iOS: :93
        assertEquals(DailyPickKey.Keys("2026-12-31", "2026-12-30"), keys("2026-12-31T21:59:00Z"))
    }

    @Test
    fun `年またぎの7時は新年の鍵で前日は前の年の末日`() {
        // iOS: :100
        assertEquals(DailyPickKey.Keys("2027-01-01", "2026-12-31"), keys("2026-12-31T22:00:00Z"))
    }

    @Test
    fun `うるう日の7時はうるう日の鍵で前日は2月28日`() {
        // iOS: :107
        assertEquals(DailyPickKey.Keys("2028-02-29", "2028-02-28"), keys("2028-02-28T22:00:00Z"))
    }

    @Test
    fun `うるう日の翌日の7時前はまだうるう日の鍵`() {
        // iOS: :114
        assertEquals(DailyPickKey.Keys("2028-02-29", "2028-02-28"), keys("2028-02-29T21:59:00Z"))
    }

    @Test
    fun `うるう日の翌日の7時は3月1日の鍵で前日はうるう日`() {
        // iOS: :121
        assertEquals(DailyPickKey.Keys("2028-03-01", "2028-02-29"), keys("2028-02-29T22:00:00Z"))
    }

    // 固定値と、端末の設定に左右されないこと

    @Test
    fun `切り替え時刻はサーバーと同じ7時`() {
        // iOS: :130
        assertEquals(7L, DailyPickKey.SWITCH_HOUR_JST)
    }

    @Test
    fun `端末の時間帯と地域が違っても同じ鍵になる`() {
        // iOS は Asia/Tokyo・グレゴリオ暦・en_US_POSIX に固定している（DailyPickKey.swift の注記）。Android の同じ守りを、
        // 日本から遠い時間帯とアラビア語の地域に替えて確かめる（既定を使う作りに替えると、鍵がずれるか数字の字形が変わって赤になる）
        val savedZone = TimeZone.getDefault()
        val savedLocale = Locale.getDefault()
        try {
            val expected = keys("2026-10-24T22:00:00Z")
            listOf("Pacific/Kiritimati", "America/Los_Angeles", "UTC").forEach { zone ->
                TimeZone.setDefault(TimeZone.getTimeZone(zone))
                Locale.setDefault(Locale.forLanguageTag("ar-SA-u-nu-arab"))
                assertEquals(expected, keys("2026-10-24T22:00:00Z"), "時間帯 $zone で鍵が変わった")
            }
            assertEquals(DailyPickKey.Keys("2026-10-25", "2026-10-24"), expected)
        } finally {
            TimeZone.setDefault(savedZone)
            Locale.setDefault(savedLocale)
        }
    }

    @Test
    fun `4桁に満たない年も0で埋める`() {
        // iOS の「%04d」と同じ書式（鍵の形が yyyy-MM-dd でなくなると、文書 ID が合わない）
        assertEquals(DailyPickKey.Keys("0999-01-01", "0998-12-31"), keys("0999-01-01T00:00:00Z"))
    }
}
