// ⭐️ ギャラリーの取得（新着・人気のページ・色で探す・週間／月間ランキングの取得ループ）の単体テスト。ランキングの期待値は iOS の RankingServiceTests から写した
package com.yoshidometoru.soramoyou.feature.gallery

import com.google.firebase.Timestamp
import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.model.SkyType
import com.yoshidometoru.soramoyou.contract.model.TimeOfDay
import com.yoshidometoru.soramoyou.contract.model.Visibility
import com.yoshidometoru.soramoyou.data.remote.RawDocument
import com.yoshidometoru.soramoyou.data.remote.read.CountSpec
import com.yoshidometoru.soramoyou.data.remote.read.DefaultPostDocumentReader
import com.yoshidometoru.soramoyou.data.remote.read.FirestoreReader
import com.yoshidometoru.soramoyou.data.remote.read.QuerySpec
import com.yoshidometoru.soramoyou.data.remote.read.RawPage
import com.yoshidometoru.soramoyou.data.remote.read.ReadSource
import com.yoshidometoru.soramoyou.data.remote.read.RemoteImageUrlPolicy
import com.yoshidometoru.soramoyou.data.remote.write.DocRef
import com.yoshidometoru.soramoyou.data.repository.PostLookup
import com.yoshidometoru.soramoyou.data.repository.PostReadRepository
import com.yoshidometoru.soramoyou.data.repository.brokenPostDocument
import com.yoshidometoru.soramoyou.data.repository.postDocument
import com.yoshidometoru.soramoyou.data.repository.rawPage
import com.yoshidometoru.soramoyou.feature.RecordingFeatureAnalytics
import com.yoshidometoru.soramoyou.platform.EventName
import com.yoshidometoru.soramoyou.platform.ParamValue
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.runBlocking
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertTrue

class DefaultGalleryRepositoryTest {

    private val analytics = RecordingFeatureAnalytics()

    /** 問い合わせの形ごとに結果を返す読み取りの偽物。呼ばれた形と取得元を残す。 */
    private class SpecReader(private val handler: (QuerySpec) -> AppResult<RawPage>) : FirestoreReader {
        val queries = mutableListOf<Pair<QuerySpec, ReadSource>>()
        override suspend fun get(ref: DocRef, source: ReadSource): AppResult<RawDocument?> = error("このテストでは使わない")
        override suspend fun query(spec: QuerySpec, source: ReadSource): AppResult<RawPage> {
            queries += spec to source
            return handler(spec)
        }
        override suspend fun count(spec: CountSpec): AppResult<Long> = error("このテストでは使わない")
        override fun observe(ref: DocRef): Flow<AppResult<RawDocument?>> = emptyFlow()
    }

    /** 投稿 1 件の取得の偽物。[lookups] に無い ID は削除済み。呼ばれた ID を順に残す。 */
    private class FakePostRead(
        private val lookups: Map<String, AppResult<PostLookup>> = emptyMap(),
    ) : PostReadRepository {
        val fetched = mutableListOf<PostId>()
        override suspend fun fetch(postId: PostId): AppResult<PostLookup> {
            synchronized(fetched) { fetched += postId }
            return lookups[postId.value] ?: AppResult.Ok(PostLookup.Deleted)
        }
    }

    private fun likeDocument(user: String, post: String, seconds: Long): RawDocument =
        RawDocument(
            "${user}_$post",
            mapOf("userId" to user, "postId" to post, "createdAt" to Timestamp(GALLERY_NOW.epochSecond - seconds, 0)),
        )

    private fun repository(reader: FirestoreReader, postRead: PostReadRepository = FakePostRead()) =
        DefaultGalleryRepository(reader, DefaultPostDocumentReader(RemoteImageUrlPolicy.PRODUCTION), postRead, analytics)

    private fun found(id: String, author: String = "owner-$id", visibility: Visibility? = Visibility.PUBLIC): Pair<String, AppResult<PostLookup>> =
        id to AppResult.Ok(PostLookup.Found(galleryPost(id, author = author, visibility = visibility)))

    private fun rankingOf(reader: FirestoreReader, postRead: PostReadRepository, period: RankingPeriod = RankingPeriod.WEEKLY, blocked: Set<Uid> = emptySet()) =
        runBlocking { repository(reader, postRead).loadRanking(period, blocked, GALLERY_NOW) }

    // ── ランキング（RankingServiceTests.swift）──

    @Test
    fun `ランキングは、いまを終わりとする期間のいいねを、サーバーから上限つきで読む`() {
        // :14-23
        val reader = SpecReader { AppResult.Ok(rawPage(emptyList())) }

        rankingOf(reader, FakePostRead())

        assertEquals(
            listOf<Pair<QuerySpec, ReadSource>>(
                QuerySpec.LikesInPeriod(GALLERY_NOW.minusSeconds(7 * 24 * 60 * 60), GALLERY_NOW) to ReadSource.SERVER,
            ),
            reader.queries,
        )
        assertEquals(3000, DefaultGalleryRepository.LIKE_READ_LIMIT)
    }

    @Test
    fun `月間は30日さかのぼって読む`() {
        val reader = SpecReader { AppResult.Ok(rawPage(emptyList())) }

        rankingOf(reader, FakePostRead(), period = RankingPeriod.MONTHLY)

        assertEquals(QuerySpec.LikesInPeriod(GALLERY_NOW.minusSeconds(30 * 24 * 60 * 60), GALLERY_NOW), reader.queries.single().first)
    }

    @Test
    fun `公開の投稿を順位づけして返す`() {
        // :25-45
        val reader = SpecReader { AppResult.Ok(rawPage(listOf(likeDocument("u1", "A", 0), likeDocument("u2", "A", 0), likeDocument("u1", "B", 0)))) }
        val postRead = FakePostRead(mapOf(found("A", "o1"), found("B", "o2")))

        val result = assertIs<AppResult.Ok<RankingResult>>(rankingOf(reader, postRead, RankingPeriod.MONTHLY)).value

        assertEquals(RankingPeriod.MONTHLY, result.period)
        assertEquals(listOf("A", "B"), result.entries.map { it.postId.value })
        assertEquals(listOf(2, 1), result.entries.map { it.likeCount })
        assertEquals(3, result.likeCount)
        assertFalse(result.isTruncated)
        assertEquals(GALLERY_NOW, result.fetchedAt)
    }

    @Test
    fun `削除済み・権限なしの投稿は、その1件だけ順位に入れず、失敗にしない`() {
        // :47-60
        val reader = SpecReader {
            AppResult.Ok(rawPage(listOf(likeDocument("u1", "deleted", 0), likeDocument("u2", "deleted", 0), likeDocument("u1", "A", 0), likeDocument("u1", "hidden", 0))))
        }
        val postRead = FakePostRead(mapOf(found("A", "o1"), "hidden" to AppResult.Ok(PostLookup.NoPermission)))

        val result = assertIs<AppResult.Ok<RankingResult>>(rankingOf(reader, postRead)).value

        assertEquals(listOf("A"), result.entries.map { it.postId.value })
    }

    @Test
    fun `変換できない投稿は、その1件だけ順位に入れず、投稿の変換失敗として記録する`() {
        // :62-77
        val reader = SpecReader { AppResult.Ok(rawPage(listOf(likeDocument("u1", "broken", 0), likeDocument("u2", "broken", 0), likeDocument("u1", "A", 0)))) }
        val postRead = FakePostRead(mapOf(found("A", "o1"), "broken" to AppResult.Ok(PostLookup.Unreadable("missingRequiredFields"))))

        val result = assertIs<AppResult.Ok<RankingResult>>(rankingOf(reader, postRead)).value

        assertEquals(listOf("A"), result.entries.map { it.postId.value })
        val event = analytics.events.single()
        assertEquals(EventName.POST_DECODE_FAILED, event.first)
        assertEquals(ParamValue.S("gallery"), event.second["source"])
        assertEquals(ParamValue.S("posts/broken"), event.second["path"])
        assertEquals(ParamValue.S("missingRequiredFields"), event.second["error"])
    }

    @Test
    fun `一時的な失敗は黙って落とさず、ランキング全体の失敗にする`() {
        // :79-92 1 件だけ落とすと、嘘の順位になるため
        val reader = SpecReader { AppResult.Ok(rawPage(listOf(likeDocument("u1", "A", 0)))) }
        val postRead = FakePostRead(mapOf("A" to AppResult.Err(AppError.Network)))

        assertEquals(AppResult.Err(AppError.Network), rankingOf(reader, postRead))
    }

    @Test
    fun `いいねの読み取り自体の失敗も、そのまま失敗にする`() {
        val reader = SpecReader { AppResult.Err(AppError.PermissionDenied) }

        assertEquals(AppResult.Err(AppError.PermissionDenied), rankingOf(reader, FakePostRead()))
    }

    @Test
    fun `順位表が埋まり、残りが割り込めないなら、30件で投稿の取得を止める`() {
        // :94-105 35 件すべて 1 いいね → 最初の 30 件で埋まり、残りは同数なので取りに行かない
        val reader = SpecReader { AppResult.Ok(rawPage((0 until 35).map { likeDocument("u1", "P$it", it.toLong()) })) }
        val postRead = FakePostRead((0 until 35).associate { found("P$it", "o") })

        val result = assertIs<AppResult.Ok<RankingResult>>(rankingOf(reader, postRead)).value

        assertEquals(RankingAggregator.RANKING_LIMIT, result.entries.size)
        assertEquals(DefaultGalleryRepository.POST_FETCH_BATCH_SIZE, postRead.fetched.size)
    }

    @Test
    fun `非公開が混ざって順位表が埋まらないなら、残りの投稿も取りに行く`() {
        // :107-120 先頭 10 件が非公開 → 1 回目の 30 件では 20 件しか埋まらないので、残り 5 件も取りに行く
        val reader = SpecReader { AppResult.Ok(rawPage((0 until 35).map { likeDocument("u1", "P$it", it.toLong()) })) }
        val postRead = FakePostRead(
            (0 until 35).associate { found("P$it", "o", if (it < 10) Visibility.PRIVATE else Visibility.PUBLIC) },
        )

        val result = assertIs<AppResult.Ok<RankingResult>>(rankingOf(reader, postRead)).value

        assertEquals(25, result.entries.size)
        assertEquals(35, postRead.fetched.size)
    }

    @Test
    fun `投稿を取得する総数は90件までで止める`() {
        // RankingService.swift:63 maxPostFetches。全部が非公開でも読み取りが膨らまない
        val reader = SpecReader { AppResult.Ok(rawPage((0 until 120).map { likeDocument("u1", "P$it", it.toLong()) })) }
        val postRead = FakePostRead((0 until 120).associate { found("P$it", "o", Visibility.PRIVATE) })

        val result = assertIs<AppResult.Ok<RankingResult>>(rankingOf(reader, postRead)).value

        assertTrue(result.entries.isEmpty())
        assertEquals(DefaultGalleryRepository.MAX_POST_FETCHES, postRead.fetched.size)
    }

    @Test
    fun `いいねの読み取り上限に達したら、結果に数え漏らしの印を付ける`() {
        // :122-133
        val reader = SpecReader { AppResult.Ok(rawPage((0 until 3000).map { likeDocument("u$it", "A", 0) })) }
        val postRead = FakePostRead(mapOf(found("A", "o")))

        val result = assertIs<AppResult.Ok<RankingResult>>(rankingOf(reader, postRead, RankingPeriod.MONTHLY)).value

        assertTrue(result.isTruncated)
        assertEquals(3000, result.likeCount)
    }

    @Test
    fun `読めないいいねの文書は数えず、投稿のIDに使えない値も入れない`() {
        val noCreatedAt = RawDocument("u1_X", mapOf("userId" to "u1", "postId" to "X"))
        val slashPost = RawDocument("u1_a/b", mapOf("userId" to "u1", "postId" to "a/b", "createdAt" to Timestamp(1, 0)))
        val reader = SpecReader { AppResult.Ok(rawPage(listOf(noCreatedAt, slashPost, likeDocument("u1", "A", 0)))) }
        val postRead = FakePostRead(mapOf(found("A", "o")))

        val result = assertIs<AppResult.Ok<RankingResult>>(rankingOf(reader, postRead)).value

        assertEquals(1, result.likeCount)
        assertEquals(listOf(PostId("A")), postRead.fetched)
    }

    @Test
    fun `ブロックした人の投稿は順位に入れない`() {
        val reader = SpecReader { AppResult.Ok(rawPage(listOf(likeDocument("u1", "A", 0), likeDocument("u1", "B", 1)))) }
        val postRead = FakePostRead(mapOf(found("A", "blocked"), found("B", "o")))

        val result = assertIs<AppResult.Ok<RankingResult>>(rankingOf(reader, postRead, blocked = setOf(Uid("blocked")))).value

        assertEquals(listOf("B"), result.entries.map { it.postId.value })
        assertEquals(1, result.entries.single().rank)
    }

    // ── ページ（新着・人気）──

    @Test
    fun `新着は時間帯と空の種類を形に載せてサーバーから読み、30件満杯なら続きありで返す`() = runBlocking {
        val documents = (1..30).map { postDocument("P$it") }
        val raw = rawPage(documents)
        val reader = SpecReader { AppResult.Ok(raw) }

        val page = assertIs<AppResult.Ok<com.yoshidometoru.soramoyou.data.repository.FeedPage>>(
            repository(reader).loadPage(GalleryPageSort.NEWEST, TimeOfDay.MORNING, SkyType.CLEAR, null),
        ).value

        assertEquals(
            listOf<Pair<QuerySpec, ReadSource>>(QuerySpec.GalleryPosts(TimeOfDay.MORNING, SkyType.CLEAR, null) to ReadSource.SERVER),
            reader.queries,
        )
        assertEquals(30, page.posts.size)
        assertFalse(page.reachedEnd)
    }

    @Test
    fun `人気は絞り込みを渡さず、人気の形で読む。30件に満たなければ続きなし`() = runBlocking {
        val reader = SpecReader { AppResult.Ok(rawPage(listOf(postDocument("A"), postDocument("B")))) }

        val page = assertIs<AppResult.Ok<com.yoshidometoru.soramoyou.data.repository.FeedPage>>(
            repository(reader).loadPage(GalleryPageSort.POPULAR, TimeOfDay.MORNING, SkyType.CLEAR, null),
        ).value

        assertEquals(QuerySpec.GalleryPopular(null), reader.queries.single().first)
        assertTrue(page.reachedEnd)
    }

    @Test
    fun `壊れた投稿は1件だけ飛ばし、galleryとして記録し、続きの有無は読んだ件数で決める`() = runBlocking {
        // 30 件中 1 件が壊れていても、読んだのは 30 件なので続きあり（BlockedAuthorPagingTests の前提と同じ）
        val documents = (1..29).map { postDocument("P$it") } + brokenPostDocument("BROKEN")
        val reader = SpecReader { AppResult.Ok(rawPage(documents)) }

        val page = assertIs<AppResult.Ok<com.yoshidometoru.soramoyou.data.repository.FeedPage>>(
            repository(reader).loadPage(GalleryPageSort.NEWEST, null, null, null),
        ).value

        assertEquals(29, page.posts.size)
        assertEquals(1, page.skippedCount)
        assertFalse(page.reachedEnd)
        assertEquals(ParamValue.S("gallery"), analytics.events.single().second["source"])
    }

    @Test
    fun `ページの取得の失敗はそのまま返す`() = runBlocking {
        val reader = SpecReader { AppResult.Err(AppError.Network) }

        assertEquals(AppResult.Err(AppError.Network), repository(reader).loadPage(GalleryPageSort.NEWEST, null, null, null))
    }

    // ── 色で探す ──

    @Test
    fun `色で探すは件数の上限なしの形で読み、続きは無く、search_colorとして記録する`() = runBlocking {
        // iOS: searchByColor（FirestoreService.swift:885-904）。GalleryViewModelTests.swift:291-303
        val documents = listOf(
            RawDocument("R", postDocument("R").data + ("skyColors" to listOf("#0000FF"))),
            brokenPostDocument("BROKEN"),
        )
        val reader = SpecReader { AppResult.Ok(rawPage(documents)) }

        val page = assertIs<AppResult.Ok<com.yoshidometoru.soramoyou.data.repository.FeedPage>>(repository(reader).loadColorPage("#0000FF")).value

        assertEquals(listOf<Pair<QuerySpec, ReadSource>>(QuerySpec.GalleryColor("#0000FF") to ReadSource.SERVER), reader.queries)
        assertEquals(listOf("R"), page.posts.map { it.postId.value })
        assertTrue(page.reachedEnd)
        assertEquals(1, page.skippedCount)
        assertEquals(ParamValue.S("search_color"), analytics.events.single().second["source"])
    }

    @Test
    fun `色で探すは、読んだ投稿の色が選んだ色から遠ければ端末側で除く`() = runBlocking {
        val near = RawDocument("near", postDocument("near").data + ("skyColors" to listOf("#0000FF")))
        val far = RawDocument("far", postDocument("far").data + ("skyColors" to listOf("#FF0000")))
        val reader = SpecReader { AppResult.Ok(rawPage(listOf(near, far))) }

        val page = assertIs<AppResult.Ok<com.yoshidometoru.soramoyou.data.repository.FeedPage>>(repository(reader).loadColorPage("#0000FF")).value

        assertEquals(listOf("near"), page.posts.map { it.postId.value })
    }
}
