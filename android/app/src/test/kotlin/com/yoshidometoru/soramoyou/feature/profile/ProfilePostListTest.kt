// ⭐️ プロフィールの投稿の並べ方の切り替えと、続きを読む判定の検査
package com.yoshidometoru.soramoyou.feature.profile

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * 期待値の出どころ：
 * - 切り替え：iOS ProfileView.swift の `displayMode == .grid ? .list : .grid`（最初は .grid）
 * - 文言の向き：同じく `displayMode == .grid ? "リスト表示" : "グリッド表示"`（今と逆の並べ方を出す）
 * - 判定式：以前の PostGrid の `last >= total - 1 - しきい値`（グリッドは 3 列 × 3 行 = 9、リストはフィードと同じ 3）
 * - ハッシュタグ：PostDetailScreen の `"#$it"` を空白でつないだ形（# を外して保存されている）
 */
class ProfilePostListTest {

    @Test
    fun `切り替えるとグリッドとリストが入れ替わり、2回で元に戻る`() {
        assertEquals(ProfileDisplayMode.LIST, ProfileDisplayMode.GRID.toggled())
        assertEquals(ProfileDisplayMode.GRID, ProfileDisplayMode.LIST.toggled())
        assertEquals(ProfileDisplayMode.GRID, ProfileDisplayMode.GRID.toggled().toggled())
    }

    @Test
    fun `ボタンの文言は今と逆の並べ方を指す`() {
        assertEquals(com.yoshidometoru.soramoyou.R.string.profile_show_list, ProfileDisplayMode.GRID.switchLabelRes)
        assertEquals(com.yoshidometoru.soramoyou.R.string.profile_show_grid, ProfileDisplayMode.LIST.switchLabelRes)
    }

    @Test
    fun `しきい値は格子が9件でリストが3件`() {
        assertEquals(9, GRID_LOAD_MORE_THRESHOLD)
        assertEquals(3, LIST_LOAD_MORE_THRESHOLD)
    }

    @Test
    fun `末尾から数えてしきい値の位置まで見えたら末尾の近く`() {
        // 項目 20 個（末尾の表示を含む）。最後の位置は 19。しきい値 3 なら 16 から近い
        assertFalse(isNearEnd(lastVisibleIndex = 15, totalItemsCount = 20, threshold = 3))
        assertTrue(isNearEnd(lastVisibleIndex = 16, totalItemsCount = 20, threshold = 3))
        assertTrue(isNearEnd(lastVisibleIndex = 19, totalItemsCount = 20, threshold = 3))
    }

    @Test
    fun `項目が少ないと最初から末尾の近く`() {
        assertTrue(isNearEnd(lastVisibleIndex = 2, totalItemsCount = 4, threshold = GRID_LOAD_MORE_THRESHOLD))
    }

    @Test
    fun `何も見えていないときは項目が多ければ近くない`() {
        assertFalse(isNearEnd(lastVisibleIndex = -1, totalItemsCount = 30, threshold = LIST_LOAD_MORE_THRESHOLD))
    }

    @Test
    fun `まだ測っていない間（項目の総数が0）は末尾の近くとしない`() {
        // 並べ方を切り替えた直後の最初の組み立て。ここで true にすると、一番上にいても続きを読んでしまう
        assertFalse(isNearEnd(lastVisibleIndex = -1, totalItemsCount = 0, threshold = GRID_LOAD_MORE_THRESHOLD))
        assertFalse(isNearEnd(lastVisibleIndex = -1, totalItemsCount = 0, threshold = LIST_LOAD_MORE_THRESHOLD))
    }

    @Test
    fun `失敗の後は末尾の近くでも読まない`() {
        assertTrue(shouldLoadMore(nearEnd = true, hasError = false))
        assertFalse(shouldLoadMore(nearEnd = true, hasError = true))
        assertFalse(shouldLoadMore(nearEnd = false, hasError = false))
    }

    @Test
    fun `ハッシュタグは頭に#を付けて空白でつなぐ`() {
        assertEquals("#空 #夕焼け", hashtagLine(listOf("空", "夕焼け")))
    }

    @Test
    fun `ハッシュタグが無い・空なら出さない`() {
        assertNull(hashtagLine(null))
        assertNull(hashtagLine(emptyList()))
    }
}
