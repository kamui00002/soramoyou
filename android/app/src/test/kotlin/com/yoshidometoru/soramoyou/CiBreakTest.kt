package com.yoshidometoru.soramoyou

import kotlin.test.Test
import kotlin.test.fail

/** CI の壊す試験。確かめたら消す。 */
class CiBreakTest {
    @Test
    fun `わざと失敗させる`() {
        fail("CI の壊す試験")
    }
}
