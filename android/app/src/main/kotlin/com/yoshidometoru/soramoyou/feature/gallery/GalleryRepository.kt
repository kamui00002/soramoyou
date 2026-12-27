// ⭐️ ギャラリーの取得（新着・人気のページ、色で探す、週間・月間ランキング）。iOS: GalleryViewModel.executeQuery・Services/RankingService.swift
package com.yoshidometoru.soramoyou.feature.gallery

import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.model.SkyType
import com.yoshidometoru.soramoyou.contract.model.TimeOfDay
import com.yoshidometoru.soramoyou.data.model.LikeView
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.data.remote.read.FirestoreReader
import com.yoshidometoru.soramoyou.data.remote.read.PostDocumentReader
import com.yoshidometoru.soramoyou.data.remote.read.QuerySpec
import com.yoshidometoru.soramoyou.data.remote.read.RawCursor
import com.yoshidometoru.soramoyou.data.remote.read.ReadSource
import com.yoshidometoru.soramoyou.data.remote.read.readAll
import com.yoshidometoru.soramoyou.data.remote.write.DocRef
import com.yoshidometoru.soramoyou.data.repository.FeedPage
import com.yoshidometoru.soramoyou.data.repository.PostLookup
import com.yoshidometoru.soramoyou.data.repository.PostReadRepository
import com.yoshidometoru.soramoyou.data.repository.feedPageOf
import com.yoshidometoru.soramoyou.platform.AnalyticsFacade
import com.yoshidometoru.soramoyou.platform.PostDecodeSource
import com.yoshidometoru.soramoyou.platform.logPostDecodeFailed
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import java.time.Instant

/** ギャラリーのページ取得の並び順（サーバーで並べるもの）。 */
enum class GalleryPageSort { NEWEST, POPULAR }

/**
 * ギャラリーの取得の入口。ViewModel はこの形だけを見るので、試験では偽物に替えられる。
 * 失敗は例外でなく [AppResult.Err] で返す。記録と表示は ViewModel が行う。
 */
interface GalleryRepository {

    /**
     * 公開投稿を 1 ページ（30 件）読む。[GalleryPageSort.NEWEST] は時間帯・空の種類（どちらも null なら絞らない）で絞り、
     * [GalleryPageSort.POPULAR] はいいね数の多い順で、絞り込みは受け付けない（iOS も絞り込み中は新着に固定する）。
     * 続きの有無と起点は、変換前に読んだ件数で決まる（[FeedPage]）。
     */
    suspend fun loadPage(sort: GalleryPageSort, timeOfDay: TimeOfDay?, skyType: SkyType?, after: RawCursor?): AppResult<FeedPage>

    /** 色 [color]（`#0000FF` の形）の公開投稿を、件数の上限なしで全部読む。続きは無い（[FeedPage.reachedEnd] は常に true）。 */
    suspend fun loadColorPage(color: String): AppResult<FeedPage>

    /**
     * 期間 [period] のランキングを集計する。[blocked] の人の投稿は順位に入れない。[now] は集計の基準時刻（試験で固定できるよう引数にする）。
     * 一時的な失敗（通信断など）は [AppResult.Err]。削除済み・非公開で読めない投稿は、その 1 件だけ入れない。
     */
    suspend fun loadRanking(period: RankingPeriod, blocked: Set<Uid>, now: Instant): AppResult<RankingResult>
}

/**
 * [GalleryRepository] の実装。状態（キャッシュ）は持たない（ランキングを使い回すのは ViewModel）。
 *
 * ランキングは、Cloud Functions を使わず端末で集計する（iOS: RankingService.swift の冒頭の説明と同じ）。
 * 1. `likes` を「作成日時が直近 N 日」の範囲で、新しい順に最大 [LIKE_READ_LIMIT] 件読む
 * 2. 投稿ごとに束ね、暫定のいいね数の多い順に並べる
 * 3. 上位から [POST_FETCH_BATCH_SIZE] 件ずつ投稿を 1 件ずつ並列に読み、公開の投稿だけで順位を付ける。
 *    順位表が埋まり、残りの候補が割り込めなくなったら止める。読む投稿の総数は [MAX_POST_FETCHES] まで
 *
 * @param reader 読み取りの入口。
 * @param postReader 投稿ドキュメントの変換。
 * @param postReadRepository 投稿 1 件の取得（ランキングの投稿を 1 件ずつ読む）。
 * @param analytics 変換できずに飛ばした投稿の記録先（`post_decode_failed`。Crashlytics には送らない）。
 */
class DefaultGalleryRepository(
    private val reader: FirestoreReader,
    private val postReader: PostDocumentReader,
    private val postReadRepository: PostReadRepository,
    private val analytics: AnalyticsFacade,
) : GalleryRepository {

    override suspend fun loadPage(
        sort: GalleryPageSort,
        timeOfDay: TimeOfDay?,
        skyType: SkyType?,
        after: RawCursor?,
    ): AppResult<FeedPage> {
        val spec = when (sort) {
            GalleryPageSort.NEWEST -> QuerySpec.GalleryPosts(timeOfDay, skyType, after)
            GalleryPageSort.POPULAR -> QuerySpec.GalleryPopular(after)
        }
        // サーバーから読む。既定の取得元は、通信できないと失敗せずキャッシュを読み、「0 件で成功」になる（FeedRepository と同じ理由）
        return when (val result = reader.query(spec, ReadSource.SERVER)) {
            is AppResult.Err -> result
            is AppResult.Ok ->
                AppResult.Ok(postReader.feedPageOf(result.value, QuerySpec.GalleryPosts.PAGE_SIZE, PostDecodeSource.GALLERY, analytics))
        }
    }

    override suspend fun loadColorPage(color: String): AppResult<FeedPage> =
        when (val result = reader.query(QuerySpec.GalleryColor(color), ReadSource.SERVER)) {
            is AppResult.Err -> result
            is AppResult.Ok -> {
                val raw = result.value
                // iOS は色で探す経路を `search_color` で記録する（FirestoreService.swift:894。ギャラリーの色モードも同じ関数を通る）
                val decoded = postReader.readAll(raw.documents, PostDecodeSource.SEARCH_COLOR, analytics)
                val matched = ColorMatching.filterPostsByDistance(decoded, color, ColorMatching.GALLERY_THRESHOLD)
                AppResult.Ok(FeedPage(posts = matched, next = null, skippedCount = raw.documents.size - decoded.size, reachedEnd = true))
            }
        }

    override suspend fun loadRanking(period: RankingPeriod, blocked: Set<Uid>, now: Instant): AppResult<RankingResult> {
        val raw = when (val result = reader.query(QuerySpec.LikesInPeriod(period.windowStart(now), now), ReadSource.SERVER)) {
            is AppResult.Err -> return result
            is AppResult.Ok -> result.value
        }
        // 読めない 1 件は数えない（iOS も、デコードできないいいねは飛ばす）
        val likes = raw.documents.mapNotNull { LikeView.from(it) }
        // 上限に達したら、期間の古い側のいいねを数え漏らしている。例外にならないので、結果に印を付けて ViewModel が計測に送る
        val isTruncated = raw.documents.size >= LIKE_READ_LIMIT

        val candidates = RankingAggregator.candidates(likes)
        val fetchableCount = minOf(candidates.size, MAX_POST_FETCHES)

        val posts = LinkedHashMap<PostId, PostView>()
        var ranked: List<RankedPost> = emptyList()
        var nextIndex = 0

        // 暫定のいいね数の多い順に少しずつ投稿を取得し、順位表が変わらなくなった所で止める
        while (nextIndex < fetchableCount &&
            RankingAggregator.shouldFetchMore(ranked, candidates[nextIndex], RankingAggregator.RANKING_LIMIT)
        ) {
            val end = minOf(nextIndex + POST_FETCH_BATCH_SIZE, fetchableCount)
            val batchIds = candidates.subList(nextIndex, end).map { it.postId }
            when (val fetched = fetchPostsIndividually(batchIds)) {
                is AppResult.Err -> return fetched
                is AppResult.Ok -> fetched.value.forEach { (id, post) -> posts.putIfAbsent(id, post) }
            }
            nextIndex = end
            ranked = RankingAggregator.rank(candidates.subList(0, nextIndex), posts, blocked, RankingAggregator.RANKING_LIMIT)
        }

        return AppResult.Ok(
            RankingResult(period = period, entries = ranked, likeCount = likes.size, isTruncated = isTruncated, fetchedAt = now),
        )
    }

    /**
     * 投稿を 1 件ずつ、まとめて並列に取得する（同時に読む数は [postIds] の件数＝最大 [POST_FETCH_BATCH_SIZE]。iOS の TaskGroup と同じ）。
     *
     * - 削除済み・権限が無い（非公開化）・変換できない投稿は、その 1 件だけ落とす（ランキングに出さない。変換できないものは記録する）
     * - 通信の断などの失敗は、全体の失敗にする。1 件だけ落として続けると、本当は上位の投稿が黙ってランキングから消え、嘘の順位になるため
     */
    private suspend fun fetchPostsIndividually(postIds: List<PostId>): AppResult<Map<PostId, PostView>> {
        val results = coroutineScope { postIds.map { id -> async { id to postReadRepository.fetch(id) } }.awaitAll() }
        val posts = LinkedHashMap<PostId, PostView>()
        for ((id, result) in results) {
            when (result) {
                is AppResult.Err -> return result
                is AppResult.Ok -> when (val lookup = result.value) {
                    is PostLookup.Found -> posts[id] = lookup.post
                    PostLookup.Deleted, PostLookup.NoPermission -> Unit
                    is PostLookup.Unreadable -> analytics.logPostDecodeFailed(PostDecodeSource.GALLERY, DocRef.post(id).path, lookup.reason)
                }
            }
        }
        return AppResult.Ok(posts)
    }

    companion object {
        /** いいねの読み取り上限（暴走防止の非常弁。iOS: RankingService.likeReadLimit）。 */
        const val LIKE_READ_LIMIT: Int = QuerySpec.LikesInPeriod.LIMIT

        /** 投稿を 1 回にまとめて読む件数（iOS: postFetchBatchSize）。 */
        const val POST_FETCH_BATCH_SIZE: Int = 30

        /** 投稿を読む総数の上限（非公開・削除済みが多くても読み取りが膨らまないように。iOS: maxPostFetches）。 */
        const val MAX_POST_FETCHES: Int = 90
    }
}
