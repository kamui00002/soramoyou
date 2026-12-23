// ⭐️ 検索とタグ詳細の単体テストで共有する偽物（フィードの偽物は feature/feed/FeedViewModelFakes.kt のものを使う）
package com.yoshidometoru.soramoyou.feature.search

import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.data.remote.read.RawCursor
import com.yoshidometoru.soramoyou.data.repository.FeedPage
import kotlinx.coroutines.CompletableDeferred

/**
 * 検索の読み取りの偽物。呼ばれた読み方を [plans] に残す。[queued] に結果があれば先頭から返し、無ければ [pending] に待ちを足して、
 * テストが [completeLast]・[complete] で渡すまで待つ（検索の途中でクリアや次の検索が起きる順序を作るため）。
 */
class FakeSearchRepository : SearchRepository {
    val plans = mutableListOf<SearchReadPlan>()
    val queued = ArrayDeque<AppResult<List<PostView>>>()
    val pending = mutableListOf<CompletableDeferred<AppResult<List<PostView>>>>()

    override suspend fun search(plan: SearchReadPlan): AppResult<List<PostView>> {
        plans += plan
        queued.removeFirstOrNull()?.let { return it }
        val waiting = CompletableDeferred<AppResult<List<PostView>>>()
        pending += waiting
        return waiting.await()
    }

    /** 待っている最後の検索に [result] を渡す。 */
    fun completeLast(result: AppResult<List<PostView>>) {
        pending.last().complete(result)
    }

    /** [index] 番目に待たせた検索に [result] を渡す。 */
    fun complete(index: Int, result: AppResult<List<PostView>>) {
        pending[index].complete(result)
    }
}

/**
 * タグ詳細のページ取得の偽物。呼ばれた（タグ, 起点）を [calls] に残す。[queued] に結果があれば先頭から返し、
 * 無ければ [pending] に待ちを足して、テストが [completeLast] で渡すまで待つ。
 */
class FakeTagFeedRepository : TagFeedRepository {
    val calls = mutableListOf<Pair<String, RawCursor?>>()
    val queued = ArrayDeque<AppResult<FeedPage>>()
    val pending = mutableListOf<CompletableDeferred<AppResult<FeedPage>>>()

    override suspend fun loadPage(tag: String, after: RawCursor?): AppResult<FeedPage> {
        calls += tag to after
        queued.removeFirstOrNull()?.let { return it }
        val waiting = CompletableDeferred<AppResult<FeedPage>>()
        pending += waiting
        return waiting.await()
    }

    /** 待っている最後の取得に [result] を渡す。 */
    fun completeLast(result: AppResult<FeedPage>) {
        pending.last().complete(result)
    }
}
