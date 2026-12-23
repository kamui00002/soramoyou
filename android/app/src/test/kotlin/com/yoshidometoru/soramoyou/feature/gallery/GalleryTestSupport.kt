// ⭐️ ギャラリーの単体テストで共有する偽物と、投稿・いいね・ページの組み立て
package com.yoshidometoru.soramoyou.feature.gallery

import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.model.SkyType
import com.yoshidometoru.soramoyou.contract.model.TimeOfDay
import com.yoshidometoru.soramoyou.contract.model.Visibility
import com.yoshidometoru.soramoyou.data.model.LikeView
import com.yoshidometoru.soramoyou.data.model.PostImageView
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.data.remote.read.RawCursor
import com.yoshidometoru.soramoyou.data.repository.FeedPage
import kotlinx.coroutines.CompletableDeferred
import java.time.Instant

/** 試験の基準時刻（iOS の RankingAggregatorTests・GalleryRankingTests と同じ 1_790_000_000 秒。実行日に依存させない）。 */
val GALLERY_NOW: Instant = Instant.ofEpochSecond(1_790_000_000)

/** 画像 1 枚（幅×高さは [width]×[height]）の投稿。公開範囲は既定で公開。 */
fun galleryPost(
    id: String,
    author: String = "owner-$id",
    visibility: Visibility? = Visibility.PUBLIC,
    width: Long? = 1024,
    height: Long? = 768,
    caption: String? = null,
    skyColors: List<String>? = null,
    imageCount: Int = 1,
): PostView = PostView(
    postId = PostId(id),
    userId = Uid(author),
    images = List(imageCount) {
        PostImageView(url = "https://example.com/$id-$it.jpg", thumbnail = null, width = width, height = height, order = it.toLong())
    },
    caption = caption,
    hashtags = null,
    visibility = visibility,
    likesCount = 0,
    createdAt = null,
    capturedAt = null,
    timeOfDay = null,
    skyType = null,
    skyColors = skyColors,
)

/** [count] 件の投稿（id は `prefix-0` から。投稿者は [author]）。 */
fun galleryPosts(prefix: String, count: Int, author: String = "u-$prefix"): List<PostView> =
    List(count) { galleryPost("$prefix-$it", author = author) }

/** [minutesAgo] 分前に [user] が [post] へ押したいいね。 */
fun galleryLike(user: String, post: String, minutesAgo: Long = 0): LikeView =
    LikeView(Uid(user), PostId(post), GALLERY_NOW.minusSeconds(minutesAgo * 60))

fun galleryCursor(name: String): RawCursor = RawCursor(name)

/** 次の起点が [next] のページ。続きの有無は [reachedEnd] でだけ決める（表示できる件数とは別）。 */
fun galleryPage(posts: List<PostView>, next: RawCursor = galleryCursor("c"), reachedEnd: Boolean = false): AppResult<FeedPage> =
    AppResult.Ok(FeedPage(posts = posts, next = next, skippedCount = 0, reachedEnd = reachedEnd))

/** 順位つきの 1 件（試験用）。 */
fun rankedEntry(rank: Int, postId: String, likes: Int, author: String = "owner-$postId"): RankedPost =
    RankedPost(rank, galleryPost(postId, author = author), likes)

/** 取得の結果を、テストが渡すまで待つ列。渡してあれば先頭から返す。 */
class Script<T> {
    val queued = ArrayDeque<AppResult<T>>()
    val pending = mutableListOf<CompletableDeferred<AppResult<T>>>()

    suspend fun next(): AppResult<T> {
        queued.removeFirstOrNull()?.let { return it }
        val waiting = CompletableDeferred<AppResult<T>>()
        pending += waiting
        return waiting.await()
    }

    /** 待っている最後の取得に [result] を渡す。 */
    fun completeLast(result: AppResult<T>) {
        pending.last().complete(result)
    }

    /** 待っている最初の取得に [result] を渡す。 */
    fun completeFirst(result: AppResult<T>) {
        pending.first().complete(result)
    }
}

/** [GalleryRepository] の偽物。呼ばれた中身を残し、結果はテストが渡す。 */
class FakeGalleryRepository : GalleryRepository {
    data class PageCall(val sort: GalleryPageSort, val timeOfDay: TimeOfDay?, val skyType: SkyType?, val after: RawCursor?)
    data class RankingCall(val period: RankingPeriod, val blocked: Set<Uid>, val now: Instant)

    val pageCalls = mutableListOf<PageCall>()
    val colorCalls = mutableListOf<String>()
    val rankingCalls = mutableListOf<RankingCall>()

    val pages = Script<FeedPage>()
    val colors = Script<FeedPage>()
    val rankings = Script<RankingResult>()

    override suspend fun loadPage(sort: GalleryPageSort, timeOfDay: TimeOfDay?, skyType: SkyType?, after: RawCursor?): AppResult<FeedPage> {
        pageCalls += PageCall(sort, timeOfDay, skyType, after)
        return pages.next()
    }

    override suspend fun loadColorPage(color: String): AppResult<FeedPage> {
        colorCalls += color
        return colors.next()
    }

    override suspend fun loadRanking(period: RankingPeriod, blocked: Set<Uid>, now: Instant): AppResult<RankingResult> {
        rankingCalls += RankingCall(period, blocked, now)
        return rankings.next()
    }
}

/** 期間 [period] の、[entries] だけのランキング結果（集計した時刻は [fetchedAt]）。 */
fun rankingResult(
    period: RankingPeriod,
    entries: List<RankedPost>,
    fetchedAt: Instant = GALLERY_NOW,
    isTruncated: Boolean = false,
): AppResult<RankingResult> =
    AppResult.Ok(RankingResult(period, entries, likeCount = entries.sumOf { it.likeCount }, isTruncated = isTruncated, fetchedAt = fetchedAt))
