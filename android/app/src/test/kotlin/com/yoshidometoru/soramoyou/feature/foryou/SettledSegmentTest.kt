// ⭐️ めくりが止まった側の判定の単体テスト（android-for-you 要件 1.4・2.3・10.9）
package com.yoshidometoru.soramoyou.feature.foryou

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class SettledSegmentTest {

    private fun settled(
        isScrolling: Boolean = false,
        tapping: Int = 0,
        aligned: Boolean = true,
        offset: Float = 0f,
        page: Int = 1,
    ) = settledSegmentOf(isScrolling, tapping, aligned, offset, page)

    @Test
    fun `止まったページの側を返す`() {
        assertEquals(HomeFeedSegment.ALL, settled(page = 0))
        assertEquals(HomeFeedSegment.FOR_YOU, settled(page = 1))
    }

    @Test
    fun `動いている間は決めない`() {
        assertNull(settled(isScrolling = true))
    }

    @Test
    fun `押した後の動きの途中は決めない`() {
        assertNull(settled(tapping = 1))
    }

    @Test
    fun `画面がまだ選んだ側に合わせていない間は決めない`() {
        assertNull(settled(aligned = false))
    }

    @Test
    fun `ずれが0点01以上なら、どちら向きでも決めない`() {
        assertNull(settled(offset = 0.01f))
        assertNull(settled(offset = -0.01f))
        assertEquals(HomeFeedSegment.FOR_YOU, settled(offset = 0.009f))
    }
}
