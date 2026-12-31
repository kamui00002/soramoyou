// ⭐️ お気に入りの一覧の、画面の表と画面の部品の対応の単体テスト（android-favorites 要件 3・4・6）
package com.yoshidometoru.soramoyou.feature.favorites

import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.feature.feed.post
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class FavoritesScreenTest {

    private val grid = FavoritesUiState(visible = listOf(post("a", author = "alice")))

    @Test
    fun `見える空が無いときの文とボタンは、画面の表のとおり`() {
        val none = R.string.favorites_none_visible
        val expected = mapOf(
            FavoritesContent.GRID to null,
            FavoritesContent.LOADING to null,
            FavoritesContent.OFFLINE to null,
            FavoritesContent.ERROR to null,
            FavoritesContent.NONE_MORE_FAILED to FavoritesEmptyTexts(none, R.string.favorites_load_more_failed, R.string.action_retry),
            FavoritesContent.NONE_HAS_MORE to FavoritesEmptyTexts(none, R.string.favorites_has_more, R.string.favorites_load_more),
            FavoritesContent.NONE_UNAVAILABLE to FavoritesEmptyTexts(none, R.string.favorites_unavailable_count, null),
            FavoritesContent.NONE_HIDDEN to FavoritesEmptyTexts(none, null, null),
            FavoritesContent.EMPTY to FavoritesEmptyTexts(R.string.favorites_empty_title, R.string.favorites_empty_message, null),
        )
        assertEquals(expected, FavoritesContent.entries.associateWith(::favoritesEmptyTextsOf))
    }

    @Test
    fun `格子の末尾は、読み込み中・失敗・「続きを読み込む」の順に1つだけ出す`() {
        val failed = grid.copy(hasMore = true, moreError = AppError.Network)
        val stalled = grid.copy(hasMore = true, stalled = true)
        assertEquals(FavoritesFooter.NONE, favoritesFooterOf(grid))
        assertEquals(FavoritesFooter.NONE, favoritesFooterOf(grid.copy(hasMore = true)))
        assertEquals(FavoritesFooter.MORE_FAILED, favoritesFooterOf(failed))
        assertEquals(FavoritesFooter.STALLED, favoritesFooterOf(stalled))
        // 前の失敗と「続きを読み込む」の印は読み終わるまで残るので、読み込み中を先に見る
        assertEquals(FavoritesFooter.LOADING, favoritesFooterOf(failed.copy(isLoadingMore = true)))
        assertEquals(FavoritesFooter.LOADING, favoritesFooterOf(stalled.copy(isLoadingMore = true)))
    }

    @Test
    fun `続きの失敗を読み上げるのは、その文が画面に出ている間だけ`() {
        val failed = grid.copy(hasMore = true, moreError = AppError.Network)
        assertTrue(showsLoadMoreFailed(failed))
        assertTrue(showsLoadMoreFailed(failed.copy(visible = emptyList())))
        // もう一度失敗したら読み直せるように、再試行の間は消える
        assertFalse(showsLoadMoreFailed(failed.copy(isLoadingMore = true)))
        assertFalse(showsLoadMoreFailed(failed.copy(visible = emptyList(), isLoadingMore = true)))
        // 全面の失敗が出ているときは、前の続きの失敗の印が残っていても読まない
        assertFalse(showsLoadMoreFailed(failed.copy(visible = emptyList(), error = AppError.Network)))
        assertFalse(showsLoadMoreFailed(grid))
    }

    @Test
    fun `見せる設定の文は、見せているときと読めなかったときだけ出す`() {
        assertEquals(R.string.favorites_visible_to_followers, visibilityMessageOf(FollowerVisibility.ON))
        assertEquals(R.string.favorites_visibility_unknown, visibilityMessageOf(FollowerVisibility.FAILED))
        assertNull(visibilityMessageOf(FollowerVisibility.OFF))
        assertNull(visibilityMessageOf(FollowerVisibility.UNKNOWN_YET))
    }
}
