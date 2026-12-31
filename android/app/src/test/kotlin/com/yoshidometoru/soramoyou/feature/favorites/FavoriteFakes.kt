// ⭐️ お気に入りの単体テストで共有する偽物（android-favorites）
package com.yoshidometoru.soramoyou.feature.favorites

import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.data.remote.read.RawCursor
import com.yoshidometoru.soramoyou.data.repository.FavoriteCheck
import com.yoshidometoru.soramoyou.data.repository.FavoritePostRead
import com.yoshidometoru.soramoyou.data.repository.FavoriteRepository
import com.yoshidometoru.soramoyou.data.repository.FavoritesPage
import com.yoshidometoru.soramoyou.platform.SessionManager
import com.yoshidometoru.soramoyou.platform.SessionScopedState
import kotlinx.coroutines.CompletableDeferred

/** 登録された状態を覚え、ログアウトで捨てさせる偽物。 */
internal class FakeSessionManager : SessionManager {
    val states = mutableListOf<SessionScopedState>()
    override fun register(state: SessionScopedState) {
        states += state
    }

    override suspend fun clearLocalUserData() = states.forEach { it.clearOnSignOut() }
}

/**
 * 1 回の呼び出し。[answer] を complete するまで、呼んだ側は待つ。
 *
 * @property request 渡された値。
 */
internal class PendingCall<A, R>(val request: A) {
    val answer = CompletableDeferred<R>()
}

/** 呼び出しを順に溜め、テストが結果を渡すまで待たせるお気に入りの読み書きの偽物。失敗は記録しない（本物は書き込みの失敗を自分で記録する）。 */
internal class FakeFavoriteRepository : FavoriteRepository {
    val writes = mutableListOf<PendingCall<Pair<PostId, Boolean>, AppResult<Unit>>>()
    val checks = mutableListOf<PendingCall<List<PostId>, FavoriteCheck>>()
    val pages = mutableListOf<PendingCall<RawCursor?, AppResult<FavoritesPage>>>()
    val postReads = mutableListOf<PendingCall<List<PostId>, List<FavoritePostRead>>>()
    val settings = mutableListOf<PendingCall<Unit, AppResult<Boolean>>>()

    override suspend fun setFavorite(postId: PostId, desired: Boolean) = writes.await(postId to desired)
    override suspend fun check(postIds: List<PostId>) = checks.await(postIds)
    override suspend fun page(after: RawCursor?) = pages.await(after)
    override suspend fun posts(postIds: List<PostId>) = postReads.await(postIds)
    override suspend fun showsFavorites() = settings.await(Unit)

    private suspend fun <A, R> MutableList<PendingCall<A, R>>.await(request: A): R =
        PendingCall<A, R>(request).also { this += it }.answer.await()
}
