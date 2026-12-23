// ⭐️ 今日のおすすめの計測を 1 回に抑える記録係（DailyPickSessionLog）の単体テスト
package com.yoshidometoru.soramoyou.feature.dailypick

import com.yoshidometoru.soramoyou.platform.EventName
import kotlin.test.Test
import kotlin.test.assertFalse
import kotlin.test.assertSame
import kotlin.test.assertTrue

/**
 * 壊すと赤になる所（DailyPickSessionLog.kt）：
 * - markFirst の鍵からイベント名を外す → 同じ日の別のイベントが「記録済み」になり、別のイベント名のテストが赤
 * - markFirst の鍵から date_key を外す → 別の日が「記録済み」になり、別の日のテストが赤
 * - 記録係を呼ぶたびに新しく作る（shared を毎回作り直す）→ shared のテストが赤
 */
class DailyPickSessionLogTest {

    @Test
    fun `同じイベントと同じ日の鍵は 2 回目から false`() {
        val log = DailyPickSessionLog()
        assertTrue(log.markFirst(EventName.DAILY_PICK_SHOWN, "2026-10-26"))
        assertFalse(log.markFirst(EventName.DAILY_PICK_SHOWN, "2026-10-26"))
    }

    @Test
    fun `日の鍵が違えば別に数え、イベントが違っても別に数える`() {
        val log = DailyPickSessionLog()
        assertTrue(log.markFirst(EventName.DAILY_PICK_SHOWN, "2026-10-26"))
        assertTrue(log.markFirst(EventName.DAILY_PICK_SHOWN, "2026-10-27"))
        assertTrue(log.markFirst(EventName.DAILY_PICK_UNAVAILABLE, "2026-10-26"))
    }

    @Test
    fun `本番の記録係は 1 つを使い回す`() {
        // ホームの履歴の 1 枚が作り直されても、同じ日の shown を重ねて送らないため（iOS の shared と同じ）
        assertSame(DailyPickSessionLog.shared, DailyPickSessionLog.shared)
    }
}
