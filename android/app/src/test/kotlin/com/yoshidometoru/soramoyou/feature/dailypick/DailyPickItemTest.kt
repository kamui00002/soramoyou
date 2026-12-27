// ⭐️ カードに出す 1 件（DailyPickItem）の表示用の値の単体テスト
package com.yoshidometoru.soramoyou.feature.dailypick

import com.yoshidometoru.soramoyou.data.model.AuthorDisplay
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

/**
 * 壊すと赤になる所（DailyPickViewModel.kt の DailyPickItem）：
 * - authorName の代替を「ユーザー」でなく空にする → 取れていないときのテストが赤（iOS: DailyPickCardView.swift の `item.authorName ?? "ユーザー"`）
 * - caption の takeIf を外す → 空白だけの説明のテストが赤
 */
class DailyPickItemTest {

    private fun item(author: AuthorDisplay?, caption: String?) =
        DailyPickItem(testPost("p1", "u1", caption = caption), author, "2026-10-26", 0, false)

    @Test
    fun `名前が取れていなければ代替の名前を出す`() {
        assertEquals("ユーザー", item(null, null).authorName)
        assertEquals("ユーザー", item(AuthorDisplay.Fallback(null), null).authorName)
        assertEquals("くも", item(AuthorDisplay.Named("くも", null), null).authorName)
    }

    @Test
    fun `説明が無い・空・空白だけなら説明の行を出さない`() {
        assertNull(item(null, null).caption)
        assertNull(item(null, "").caption)
        assertNull(item(null, " \n ").caption)
        assertEquals("朝焼け", item(null, "朝焼け").caption)
    }
}
