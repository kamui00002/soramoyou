// ⭐️ 「あなた向け」の読み上げの知らせが、同じ一覧の一部の失敗を読み直さないことを、端末で確かめる（android-for-you 要件 9.4）
package com.yoshidometoru.soramoyou.feature.foryou

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onAllNodesWithContentDescription
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.yoshidometoru.soramoyou.ui.theme.SoramoyouTheme
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/** 音は出さない。読み上げに渡る説明文があるかだけを見る。 */
@RunWith(AndroidJUnit4::class)
class HomeFeedNoticeDeviceTest {

    @get:Rule
    val rule = createComposeRule()

    private var notice by mutableStateOf<ForYouNotice?>(null)

    @Test
    fun partialFailureIsAnnouncedOncePerList() {
        rule.mainClock.autoAdvance = false
        rule.setContent {
            SoramoyouTheme {
                HomeFeedPager(HomeFeedSegment.FOR_YOU, notice, onPressed = {}, onSettled = {}, page = {})
            }
        }
        rule.mainClock.advanceTimeBy(STEP_MS)

        assertEquals("初めての一部の失敗は知らせる", 1, countAfter(ForYouNotice(PARTIAL, onceFor = 1)))
        assertEquals("続きの失敗は知らせる", 1, countAfter(ForYouNotice(MORE_FAILED)))
        assertEquals("再試行で同じ一覧の知らせに戻っても、読み直さない", 0, countAfter(ForYouNotice(PARTIAL, onceFor = 1)))
        assertEquals("再試行がまた失敗したら、もう一度知らせる", 1, countAfter(ForYouNotice(MORE_FAILED)))
        assertEquals("一覧が置き換わった後の一部の失敗は知らせる", 1, countAfter(ForYouNotice(PARTIAL, onceFor = 2)))
    }

    /** 知らせを [next] に変え、文が出る頃まで進めて、その文を持つ部品の数を返す。 */
    private fun countAfter(next: ForYouNotice): Int {
        rule.runOnUiThread { notice = next }
        rule.mainClock.advanceTimeBy(STEP_MS)
        return rule.onAllNodesWithContentDescription(next.text).fetchSemanticsNodes().size
    }

    private companion object {
        const val PARTIAL = "partial"
        const val MORE_FAILED = "moreFailed"

        /** 文を出すまでの待ち（500ms）より長く、外すまで（その後 5 秒）より短い。 */
        const val STEP_MS = 1_500L
    }
}
