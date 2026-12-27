// ⭐️ 検索の読み取り：条件の形で公開投稿を読み、1 件ずつ表示用に変換して、端末側の条件で絞る
package com.yoshidometoru.soramoyou.feature.search

import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.data.remote.read.FirestoreReader
import com.yoshidometoru.soramoyou.data.remote.read.PostDocumentReader
import com.yoshidometoru.soramoyou.data.remote.read.QuerySpec
import com.yoshidometoru.soramoyou.data.remote.read.ReadSource
import com.yoshidometoru.soramoyou.data.remote.read.readAll
import com.yoshidometoru.soramoyou.platform.AnalyticsFacade
import com.yoshidometoru.soramoyou.platform.PostDecodeSource

/** 検索の読み取り（iOS: FirestoreService.searchPosts。FirestoreService.swift:940-974）。 */
interface SearchRepository {

    /**
     * [plan] の形で読み、端末側の条件で絞った投稿を新しい順で返す。続きは読まない（iOS も 50 件で止める）。
     * 取得自体の失敗は [AppResult.Err]。記録は呼び出し側（画面の状態）が行う。
     */
    suspend fun search(plan: SearchReadPlan): AppResult<List<PostView>>
}

/**
 * [SearchRepository] の実装。状態は持たない。
 *
 * 記録元は、色だけの検索も含めて全て [PostDecodeSource.SEARCH_POSTS]。iOS の検索タブは条件の組み合わせに関わらず
 * `searchPosts` の 1 本を通る（SearchViewModel.swift:62）。`search_color` は iOS ではギャラリーの色探しが通る別の関数のもの。
 *
 * 取得元はサーバー（[ReadSource.SERVER]）。既定だと、通信できないときに失敗せずキャッシュを読み、
 * 「0 件で成功」＝「検索結果がありません」と出てしまう（FeedRepository と同じ理由）。
 */
class DefaultSearchRepository(
    private val reader: FirestoreReader,
    private val postReader: PostDocumentReader,
    private val analytics: AnalyticsFacade,
) : SearchRepository {

    override suspend fun search(plan: SearchReadPlan): AppResult<List<PostView>> =
        when (val result = reader.query(QuerySpec.SearchPosts(plan.condition), ReadSource.SERVER)) {
            is AppResult.Err -> result
            is AppResult.Ok -> {
                val posts = postReader.readAll(result.value.documents, PostDecodeSource.SEARCH_POSTS, analytics)
                AppResult.Ok(applySearchFilters(posts, plan))
            }
        }
}
