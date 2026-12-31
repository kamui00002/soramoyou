// ⭐️ 自分の投稿の読み込み（1000 件・4 つの表示で共有する元）と、作った・消した知らせの反映
package com.yoshidometoru.soramoyou.feature.calendar

import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.data.remote.read.FirestoreReader
import com.yoshidometoru.soramoyou.data.remote.read.PostDocumentReader
import com.yoshidometoru.soramoyou.data.remote.read.QuerySpec
import com.yoshidometoru.soramoyou.data.remote.read.ReadSource
import com.yoshidometoru.soramoyou.data.remote.read.readAll
import com.yoshidometoru.soramoyou.platform.AnalyticsFacade
import com.yoshidometoru.soramoyou.platform.PostDecodeSource

/**
 * 自分の投稿（公開範囲で絞らない・新しい順・最大 [QuerySpec.OwnPostsForCalendar.LIMIT] 件）を 1 回で読む入口。
 * 空カレンダー・連続日数・過去の今日が同じものを使う（iOS も同じ 1 回の取得から出す。CalendarDiaryViewModel.swift:66-70）。
 * 空図鑑（feature/zukan）も使うので、件数の上限や並びを変えると、図鑑の枚数とバッジも変わる。
 * ViewModel の単体テストが、Firestore なしで偽物に差し替えられるよう、型にしてある。
 */
interface OwnCalendarPostsSource {

    /** [uid]（ログイン中の本人）の投稿を読む。取得自体の失敗は [AppResult.Err]（記録と表示は呼び出し側）。 */
    suspend fun load(uid: Uid): AppResult<List<PostView>>
}

/**
 * [OwnCalendarPostsSource] の本物。
 * サーバーから読む（[ReadSource.SERVER]）。既定のままだと、通信できないときに失敗せず（メモリだけの）キャッシュを読んで
 * 「0 件で成功」になり、投稿があるのに空のカレンダーを出してしまうため（FeedRepository と同じ理由）。
 * 壊れた投稿は 1 件ずつ飛ばし、`post_decode_failed`（記録元 user_posts）で記録する（記録の仕方は [readAll]。FeedRepository と同じ）。
 */
class DefaultOwnCalendarPostsSource(
    private val reader: FirestoreReader,
    private val postReader: PostDocumentReader,
    private val analytics: AnalyticsFacade,
) : OwnCalendarPostsSource {

    override suspend fun load(uid: Uid): AppResult<List<PostView>> =
        when (val result = reader.query(QuerySpec.OwnPostsForCalendar(uid), ReadSource.SERVER)) {
            is AppResult.Err -> result
            is AppResult.Ok -> AppResult.Ok(postReader.readAll(result.value.documents, PostDecodeSource.USER_POSTS, analytics))
        }
}

/**
 * 読み込んだ投稿の一覧と、その後に届いた「作った」「消した」知らせの反映（読み直さずに表示へ入れる）。
 *
 * - 一覧はいつも新しい順で、同じ投稿 ID は 1 件（二重に並べない。LazyColumn の key の重複で落ちないためでもある）
 * - 読み直しの途中で届いた知らせは、読み直しの結果にも反映する。サーバーの結果は、知らせの前の状態で返りうるので、
 *   置き換えるだけだと、その間に作った投稿が消え、消した投稿が戻る（FeedViewModel の blockedSinceRefresh と同じ理由）
 * - 同じ ID の投稿を作ったという知らせは、置き換える。再編集は同じ ID の文書を新しい画像で上書きするので、
 *   古いまま残すと、消えた古い画像を出し続ける（iOS が .postCreated で読み直す理由：CalendarDiaryViewModel.swift:40-45）
 */
internal class OwnPostsBook {

    /** いまの一覧（新しい順・ID の重複なし）。 */
    var posts: List<PostView> = emptyList()
        private set

    private var createdSinceRefresh: List<PostView> = emptyList()
    private var deletedSinceRefresh: Set<PostId> = emptySet()

    /** 読み直しを始める。前の読み直しの間の知らせは、もう結果に含まれている（捨てる）ので空にする。 */
    fun beginRefresh() {
        createdSinceRefresh = emptyList()
        deletedSinceRefresh = emptySet()
    }

    /** 読み直しの結果 [loaded] で置き換える。読み直しの間に届いた知らせを反映する。 */
    fun replaceWith(loaded: List<PostView>) {
        var merged = loaded
        createdSinceRefresh.forEach { merged = upserted(merged, it) }
        posts = merged.filterNot { it.postId in deletedSinceRefresh }.distinctBy { it.postId }.newestFirst()
    }

    /** 自分が作った（または作り直した）投稿を入れる。 */
    fun created(post: PostView) {
        createdSinceRefresh = createdSinceRefresh + post
        posts = upserted(posts, post).distinctBy { it.postId }.newestFirst()
    }

    /** 自分が消した投稿を除く。 */
    fun deleted(postId: PostId) {
        deletedSinceRefresh = deletedSinceRefresh + postId
        posts = posts.filterNot { it.postId == postId }
    }

    /** 全部捨てる（ログアウト）。 */
    fun clear() {
        posts = emptyList()
        beginRefresh()
    }

    private fun upserted(list: List<PostView>, post: PostView): List<PostView> = list.filterNot { it.postId == post.postId } + post
}
