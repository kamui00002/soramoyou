// ⭐️ 「あなた向け」で出すものの決定の単体テスト（android-for-you 要件 5・6。設計書の「見分けの表」の 0〜11）
package com.yoshidometoru.soramoyou.feature.foryou

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.feature.feed.FeedContent
import com.yoshidometoru.soramoyou.feature.feed.posts
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class ForYouContentTest {

    private val online = ForYouFailure(AppError.PermissionDenied, offline = false)
    private val offline = ForYouFailure(AppError.Network, offline = true)
    private val read = ForYouUiState(started = true)

    @Test
    fun `表の0：投稿があれば一覧`() {
        val state = read.copy(posts = posts("a", 1), ended = true)
        assertEquals(FeedContent.LIST, forYouContentOf(state))
        assertFalse(showsPartialFailure(state))
        assertTrue(state.toFeedUiState().reachedEnd)
    }

    @Test
    fun `表の1：始めていない・先頭を読み込み中で投稿なしは、読み込み中`() {
        assertEquals(FeedContent.LOADING, forYouContentOf(ForYouUiState()))
        assertEquals(FeedContent.LOADING, forYouContentOf(read.copy(loading = ForYouLoading.HEAD)))
    }

    @Test
    fun `表の1：前の読み終えた印と一部の失敗が残っていても、読み直している間は読み込み中`() {
        val state = read.copy(loading = ForYouLoading.HEAD, ended = true, partialError = online)
        assertEquals(FeedContent.LOADING, forYouContentOf(state))
    }

    @Test
    fun `表の2から4：全面の失敗は、起きた時にオフラインだったかで表示を分ける`() {
        assertEquals(FeedContent.ERROR, forYouContentOf(read.copy(error = online)))
        assertEquals(FeedContent.OFFLINE, forYouContentOf(read.copy(error = offline)))
        assertEquals(AppError.Network, read.copy(error = offline).toFeedUiState().error)
        assertTrue(read.copy(error = offline).toFeedUiState().failedWhileOffline)
    }

    @Test
    fun `表の5：一部の失敗で投稿があれば、一覧と先頭の知らせを出し、末尾には失敗も「すべて表示」も出さない`() {
        val state = read.copy(posts = posts("a", 1), ended = true, partialError = offline)
        assertEquals(FeedContent.LIST, forYouContentOf(state))
        assertTrue(showsPartialFailure(state))
        val feed = state.toFeedUiState()
        assertNull(feed.error)
        assertFalse(feed.failedWhileOffline)
        assertFalse(feed.reachedEnd)
    }

    @Test
    fun `表の6：一部の失敗のまま0件で読み終えたら、全面の失敗にして、失敗の理由を必ず渡す`() {
        val state = read.copy(ended = true, partialError = online)
        assertEquals(FeedContent.ERROR, forYouContentOf(state))
        assertEquals(AppError.PermissionDenied, state.toFeedUiState().error)
        assertFalse(showsPartialFailure(state))

        val whileOffline = read.copy(ended = true, partialError = offline)
        assertEquals(FeedContent.OFFLINE, forYouContentOf(whileOffline))
        assertTrue(whileOffline.toFeedUiState().failedWhileOffline)
    }

    @Test
    fun `表の7と8：失敗なしで0件のまま読み終えたら、0件の表示`() {
        assertEquals(FeedContent.EMPTY, forYouContentOf(read.copy(ended = true)))
        assertEquals(FeedContent.EMPTY, forYouContentOf(read.copy(ended = true, followsAny = true)))
    }

    @Test
    fun `表の9：続きがあるうちは、0件でも一部の失敗があっても読み込み中`() {
        assertEquals(FeedContent.LOADING, forYouContentOf(read))
        assertEquals(FeedContent.LOADING, forYouContentOf(read.copy(loading = ForYouLoading.MORE)))
        assertEquals(FeedContent.LOADING, forYouContentOf(read.copy(partialError = online)))
    }

    @Test
    fun `表の10：続きの失敗は、一覧を残して末尾に渡す`() {
        val state = read.copy(posts = posts("a", 1), error = offline, partialError = online)
        assertEquals(FeedContent.LIST, forYouContentOf(state))
        assertEquals(AppError.Network, state.toFeedUiState().error)
        assertTrue(state.toFeedUiState().failedWhileOffline)
    }

    @Test
    fun `表の11：投稿がまだ0件の間の続きの失敗は、全面の失敗`() {
        assertEquals(FeedContent.ERROR, forYouContentOf(read.copy(error = online, partialError = offline)))
    }

    @Test
    fun `読み込みの種類を、更新中と続きの読み込み中に写す`() {
        val head = read.copy(posts = posts("a", 1), loading = ForYouLoading.HEAD).toFeedUiState()
        assertTrue(head.isRefreshing && !head.isLoadingMore)
        val more = read.copy(posts = posts("a", 1), loading = ForYouLoading.MORE).toFeedUiState()
        assertTrue(more.isLoadingMore && !more.isRefreshing)
    }
}
