// ⭐️ フォロワー一覧・フォロー中一覧の画面の、表示の決め方の単体テスト（Android のフォロー。要件 3.1・3.3・3.10・5.4・8.2・9.1）
package com.yoshidometoru.soramoyou.feature.follow

import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.model.FollowListKind
import com.yoshidometoru.soramoyou.data.model.FollowRow
import com.yoshidometoru.soramoyou.feature.feed.FeedContent
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** 描画は端末で確かめる。ここでは、状態から何を出すと決めるかだけを見る。 */
class FollowListScreenTest {

    private val row = FollowRow("a_b", Uid("a"))

    @Test
    fun `題と0件の文は一覧の種類で変わる`() {
        assertEquals(
            FollowListTexts(R.string.follow_followers, R.string.follow_empty_followers_title, R.string.follow_empty_followers_message),
            followListTextsOf(FollowListKind.FOLLOWERS),
        )
        assertEquals(
            FollowListTexts(R.string.follow_following, R.string.follow_empty_following_title, R.string.follow_empty_following_message),
            followListTextsOf(FollowListKind.FOLLOWING),
        )
    }

    @Test
    fun `読み込み中・0件・失敗・オフライン・行ありを出し分ける`() {
        assertEquals(FeedContent.LOADING, followListContentOf(FollowListUiState(isRefreshing = true)))
        assertEquals(FeedContent.EMPTY, followListContentOf(FollowListUiState(reachedEnd = true)))
        assertEquals(FeedContent.ERROR, followListContentOf(FollowListUiState(error = AppError.PermissionDenied)))
        assertEquals(FeedContent.OFFLINE, followListContentOf(FollowListUiState(error = AppError.PermissionDenied, failedWhileOffline = true)))
        // 行があれば、読み直しの間も続きの失敗の後も行を出し続ける
        assertEquals(FeedContent.LIST, followListContentOf(FollowListUiState(rows = listOf(row), isRefreshing = true)))
        assertEquals(FeedContent.LIST, followListContentOf(FollowListUiState(rows = listOf(row), error = AppError.PermissionDenied)))
    }

    @Test
    fun `プロフィールが読めていない人は、行ではユーザー、削除の確認では名前なしにする`() {
        assertEquals("ユーザー", followRowNameOf(null))
        assertNull(removalNameOf(null))
    }

    @Test
    fun `オフラインの理由は、押せなくなるボタンがあるときだけ出す`() {
        val hidden = listOf(FollowButtonState.Hidden)
        val ready = hidden + FollowButtonState.Ready(isFollowing = false, busy = false)

        assertFalse(hasFollowControls(hidden, canRemove = false))
        assertTrue(hasFollowControls(ready, canRemove = false))
        assertTrue(hasFollowControls(hidden, canRemove = true))
        assertFalse(hasFollowControls(emptyList(), canRemove = true))
    }

    @Test
    fun `フォローの状態を読めなかった案内は、読めなくて使えないボタンがあるときだけ出す`() {
        val hidden = listOf(FollowButtonState.Hidden)

        assertTrue(showsFollowLoadFailed(failed = true, states = hidden + FollowButtonState.Unavailable))
        assertFalse(showsFollowLoadFailed(failed = true, states = hidden))
        assertFalse(showsFollowLoadFailed(failed = false, states = hidden + FollowButtonState.Unavailable))
    }

    @Test
    fun `末尾の読み込み中は、続きを読む間と、0行のまま続きがある間に出す`() {
        assertTrue(showsLoadingFooter(FollowListUiState(rows = listOf(row), isLoadingMore = true)))
        assertTrue(showsLoadingFooter(FollowListUiState()))

        assertFalse(showsLoadingFooter(FollowListUiState(rows = listOf(row))))
        assertFalse(showsLoadingFooter(FollowListUiState(reachedEnd = true)))
        assertFalse(showsLoadingFooter(FollowListUiState(rows = listOf(row), error = AppError.PermissionDenied)))
    }
}
