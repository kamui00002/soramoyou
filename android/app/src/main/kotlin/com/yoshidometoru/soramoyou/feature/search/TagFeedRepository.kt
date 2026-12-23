// ⭐️ タグ詳細の読み取り：そのハッシュタグの公開投稿を新しい順に 1 ページ（iOS: Services/TagFeedService.swift の fetchPostsByHashtag）
package com.yoshidometoru.soramoyou.feature.search

import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.data.remote.read.FirestoreReader
import com.yoshidometoru.soramoyou.data.remote.read.PostDocumentReader
import com.yoshidometoru.soramoyou.data.remote.read.QuerySpec
import com.yoshidometoru.soramoyou.data.remote.read.RawCursor
import com.yoshidometoru.soramoyou.data.remote.read.RawPage
import com.yoshidometoru.soramoyou.data.remote.read.ReadOutcome
import com.yoshidometoru.soramoyou.data.remote.read.ReadSource
import com.yoshidometoru.soramoyou.data.repository.FeedPage

/** タグ詳細のページ取得。 */
interface TagFeedRepository {

    /**
     * [tag] の公開投稿を新しい順に 1 ページ（[QuerySpec.TagPosts.PAGE_SIZE] 件）読む。[after] が null なら先頭から。
     * [tag] は `#` を含まない、保存されたままの文字（小文字にしたり空白を除いたりしない：完全一致なので、変えると投稿に当たらない）。
     * 取得自体の失敗は [AppResult.Err]（記録は画面の状態が行う）。
     */
    suspend fun loadPage(tag: String, after: RawCursor?): AppResult<FeedPage>
}

/**
 * [TagFeedRepository] の実装。状態は持たない。
 *
 * 変換できない投稿は飛ばし、その道と理由を [reportUnreadable] に渡す。分析には記録しない。iOS のタグ詳細も記録せず、ログに出すだけ
 * （TagFeedService.swift:156。分析の `post_decode_failed` の記録元にタグ詳細は無い）。
 * 読んだのが 1 ページの件数に満たなければ続きなし。続きの起点と有無は変換前に読んだ件数で決める（飛ばした分で数えない）。
 * 取得元はサーバー（FeedRepository と同じ理由）。
 *
 * @param reportUnreadable 変換できずに飛ばした投稿の道と理由の定数を残す（本番は Logcat の警告：AppContainer）。
 */
class DefaultTagFeedRepository(
    private val reader: FirestoreReader,
    private val postReader: PostDocumentReader,
    private val reportUnreadable: (path: String, reason: String) -> Unit,
) : TagFeedRepository {

    override suspend fun loadPage(tag: String, after: RawCursor?): AppResult<FeedPage> =
        when (val result = reader.query(QuerySpec.TagPosts(tag, after), ReadSource.SERVER)) {
            is AppResult.Err -> result
            is AppResult.Ok -> AppResult.Ok(tagPageOf(postReader, result.value, reportUnreadable))
        }
}

/** クエリの結果 [raw] を 1 件ずつ変換して [FeedPage] にする。壊れた投稿は [reportUnreadable] に渡して飛ばし、同じページの他の投稿は残す。 */
internal fun tagPageOf(postReader: PostDocumentReader, raw: RawPage, reportUnreadable: (path: String, reason: String) -> Unit): FeedPage {
    val posts = raw.documents.mapNotNull { document ->
        when (val outcome = postReader.read(document)) {
            is ReadOutcome.Ok -> outcome.post
            is ReadOutcome.Skipped -> {
                reportUnreadable(outcome.path, outcome.reason)
                null
            }
        }
    }
    return FeedPage(
        posts = posts,
        next = raw.cursor,
        skippedCount = raw.documents.size - posts.size,
        reachedEnd = raw.documents.size < QuerySpec.TagPosts.PAGE_SIZE,
    )
}
