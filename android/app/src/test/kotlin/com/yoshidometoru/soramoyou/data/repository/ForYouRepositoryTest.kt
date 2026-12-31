// ⭐️ 「あなた向け」の読み取りの単体テスト（android-for-you 要件 3・6・7・10.9）
package com.yoshidometoru.soramoyou.data.repository

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.model.FollowListKind
import com.yoshidometoru.soramoyou.data.model.FollowPage
import com.yoshidometoru.soramoyou.data.remote.RawDocument
import com.yoshidometoru.soramoyou.data.remote.read.CountSpec
import com.yoshidometoru.soramoyou.data.remote.read.FirestoreReader
import com.yoshidometoru.soramoyou.data.remote.read.PostDocumentReader
import com.yoshidometoru.soramoyou.data.remote.read.QuerySpec
import com.yoshidometoru.soramoyou.data.remote.read.RawCursor
import com.yoshidometoru.soramoyou.data.remote.read.RawPage
import com.yoshidometoru.soramoyou.data.remote.read.ReadOutcome
import com.yoshidometoru.soramoyou.data.remote.read.ReadSource
import com.yoshidometoru.soramoyou.data.remote.write.DocRef
import com.yoshidometoru.soramoyou.feature.feed.post
import com.yoshidometoru.soramoyou.feature.follow.FakeFollowRepository
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertTrue
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.runBlocking

class ForYouRepositoryTest {

    private val me = Uid("me")
    private val reader = ScriptedReader()
    private val reported = mutableListOf<Pair<String, String>>()
    private val unreadableFollows = mutableListOf<String>()

    /** フォローの読み取りだけを、本物と同じ問い合わせと変換で [reader] に通す。 */
    private val follows = object : FollowRepository by FakeFollowRepository() {
        override suspend fun page(kind: FollowListKind, owner: Uid, after: RawCursor?): AppResult<FollowPage> =
            when (val result = reader.query(QuerySpec.Follows(kind, owner, after), ReadSource.SERVER)) {
                is AppResult.Err -> result
                is AppResult.Ok -> AppResult.Ok(followPageOf(kind, result.value) { _, reason -> unreadableFollows += reason })
            }
    }

    /** `broken` で始まる ID は読めず、`undated` で始まる ID は日時が無い。 */
    private val postReader = object : PostDocumentReader {
        override fun read(raw: RawDocument): ReadOutcome = when {
            raw.id.startsWith("broken") -> ReadOutcome.Skipped("posts/${raw.id}", "noImageWithUrl")
            raw.id.startsWith("undated") -> ReadOutcome.Ok(post(raw.id))
            else -> ReadOutcome.Ok(post(raw.id, author = raw.data["userId"] as? String ?: "someone").copy(createdAt = AT))
        }
    }

    private val repository = DefaultForYouRepository(reader, follows, postReader) { path, reason -> reported += path to reason }

    private fun user(vararg fields: Pair<String, Any?>) {
        reader.user = AppResult.Ok(RawDocument("me", mapOf(*fields)))
    }

    /** フォロー中の人 [count] 人を、30 件ずつのページで置く。 */
    private fun following(count: Int) {
        reader.follows = List(count) { followDocument(it) }.chunked(30).ifEmpty { listOf(emptyList()) }
            .let { if (count > 0 && count % 30 == 0) it + listOf(emptyList()) else it }
            .map { AppResult.Ok(it) }
    }

    private fun followDocument(index: Int) = RawDocument("me_u$index", mapOf("followerId" to "me", "followeeId" to "u$index"))

    private fun prepare() = runBlocking { repository.prepare(me) }

    private fun <T> valueOf(result: AppResult<T>): T = assertIs<AppResult.Ok<T>>(result).value

    // ── フォロー中の人（要件 3.5・3.6・6.4）──

    @Test
    fun `フォロー中の人は、30人までが1本、31人で2本、100人で4本、101人目からは使わない`() {
        user("followedTags" to listOf("空"))
        mapOf(1 to listOf(1), 30 to listOf(30), 31 to listOf(30, 1), 100 to listOf(30, 30, 30, 10), 101 to listOf(30, 30, 30, 10))
            .forEach { (count, sizes) ->
                following(count)
                reader.reset()
                val followees = valueOf(prepare().followees)

                assertEquals(List(minOf(count, 100)) { Uid("u$it") }, followees, "$count 人")
                assertEquals(sizes, forYouStreamsOf(followees, emptyList()).map { (it as ForYouStream.People).uids.size }, "$count 人")
            }
    }

    @Test
    fun `壊れたフォロー文書を含む満杯のページの後も、続きを読む`() {
        user("followedTags" to listOf("空"))
        val first = List(29) { followDocument(it) } + RawDocument("broken", emptyMap())
        reader.follows = listOf(AppResult.Ok(first), AppResult.Ok(listOf(followDocument(29))))

        assertEquals(List(30) { Uid("u$it") }, valueOf(prepare().followees))
        assertEquals(1, unreadableFollows.size)
    }

    @Test
    fun `フォロー中の人を途中のページで読めなければ、読めた人だけで続けずに失敗にする`() {
        user("followedTags" to listOf("空"))
        reader.follows = listOf(AppResult.Ok(List(30) { followDocument(it) }), AppResult.Err(AppError.Network))

        assertEquals(AppResult.Err(AppError.Network), prepare().followees)
    }

    @Test
    fun `フォロー中の人が重なっても、1人として使う`() {
        user("followedTags" to listOf("空"))
        reader.follows = listOf(AppResult.Ok(listOf(followDocument(0), followDocument(0), followDocument(1))))

        assertEquals(listOf(Uid("u0"), Uid("u1")), valueOf(prepare().followees))
    }

    // ── タグ（要件 3.7・3.8・3.9・3.11・6.8）──

    @Test
    fun `フォロー中のタグは保存された順に30個までを使い、自分の投稿は読まない`() {
        user("followedTags" to List(31) { "t$it" })

        assertEquals(ForYouTags(List(30) { "t$it" }, ForYouTagSource.FOLLOWED), valueOf(prepare().tags))
        assertFalse(reader.queries.any { it.first is QuerySpec.OwnPosts })
        assertEquals(listOf<ForYouStream>(ForYouStream.Tags(listOf("空"))), forYouStreamsOf(emptyList(), listOf("空")))
    }

    @Test
    fun `タグの文字は変えず、文字列でない要素だけを除く`() {
        user("followedTags" to listOf("Sky", 1L, "sky", null, "Ｓｋｙ", " 空 "))

        assertEquals(listOf("Sky", "sky", "Ｓｋｙ", " 空 "), valueOf(prepare().tags).tags)
    }

    @Test
    fun `フォロー中のタグが無い・配列でない・文字列が1つも無いときは、自分の投稿のタグで補う`() {
        reader.own = AppResult.Ok(listOf(RawDocument("p", mapOf("hashtags" to listOf("夕焼け")))))
        val inferred = ForYouTags(listOf("夕焼け"), ForYouTagSource.INFERRED)
        listOf<Any?>(null, "空", emptyList<String>(), listOf(1L, null)).forEach { value ->
            user("followedTags" to value)
            assertEquals(inferred, valueOf(prepare().tags), "$value")
        }
        reader.user = AppResult.Ok(null)
        assertEquals(inferred, valueOf(prepare().tags), "文書が無い")
    }

    @Test
    fun `補うタグも無ければ、タグなしの成功にする`() {
        user()
        assertEquals(ForYouTags(emptyList(), ForYouTagSource.NONE), valueOf(prepare().tags))
        assertEquals(emptyList(), forYouStreamsOf(emptyList(), emptyList()))
    }

    @Test
    fun `自分の投稿を読めなければ、タグだけを失敗にする`() {
        user("blockedUserIds" to listOf("bad"))
        reader.own = AppResult.Err(AppError.PermissionDenied)

        val setup = prepare()

        assertEquals(AppResult.Err(AppError.PermissionDenied), setup.tags)
        assertEquals(setOf(Uid("bad")), valueOf(setup.blocked))
        assertEquals(emptyList(), valueOf(setup.followees))
    }

    // ── ブロックの一覧（要件 7.1〜7.3）──

    @Test
    fun `ブロックの一覧は文字列だけを使い、項目や文書が無ければ空にする`() {
        user("blockedUserIds" to listOf("a", 1L, "b"))
        assertEquals(setOf(Uid("a"), Uid("b")), valueOf(prepare().blocked))
        user()
        assertEquals(emptySet(), valueOf(prepare().blocked))
        reader.user = AppResult.Ok(null)
        assertEquals(emptySet(), valueOf(prepare().blocked))
    }

    @Test
    fun `自分の文書を読めなければ、ブロックとタグの両方を失敗にし、自分の投稿は読まない`() {
        reader.user = AppResult.Err(AppError.Network)

        val setup = prepare()

        assertEquals(AppResult.Err(AppError.Network), setup.blocked)
        assertEquals(AppResult.Err(AppError.Network), setup.tags)
        assertFalse(reader.queries.any { it.first is QuerySpec.OwnPosts })
    }

    // ── 取得元（要件 6.13）──

    @Test
    fun `全部の読み取りがサーバーから行われ、自分の文書は1回だけ読む`() {
        user()
        following(31)
        prepare()
        runBlocking {
            repository.page(ForYouStream.People(listOf(Uid("a"))), after = null)
            repository.page(ForYouStream.Tags(listOf("空")), after = null)
        }

        assertEquals(listOf(DocRef.user(me) to ReadSource.SERVER), reader.gets)
        assertEquals(
            setOf("Follows", "OwnPosts", "PublicPostsByUsers", "PublicPostsByTags"),
            reader.queries.map { it.first::class.simpleName }.toSet(),
        )
        assertTrue(reader.queries.all { it.second == ReadSource.SERVER }, "${reader.queries}")
    }

    // ── 1 ページ（要件 3.2・3.12・3.14・5.3）──

    @Test
    fun `1ページは、人とタグの公開投稿の形で、渡した起点の続きを読む`() {
        val after = RawCursor("前の最後")
        reader.posts = AppResult.Ok(emptyList())
        runBlocking {
            repository.page(ForYouStream.People(listOf(Uid("a"), Uid("b"))), after)
            repository.page(ForYouStream.Tags(listOf("空", "雲")), after)
        }

        assertEquals(
            listOf(
                QuerySpec.PublicPostsByUsers(listOf(Uid("a"), Uid("b")), after),
                QuerySpec.PublicPostsByTags(listOf("空", "雲"), after),
            ),
            reader.queries.map { it.first },
        )
    }

    @Test
    fun `読めない投稿と日時の無い投稿だけを飛ばし、続きの有無は届いた文書の数で決める`() {
        val documents = List(18) { RawDocument("p$it", emptyMap()) } + RawDocument("broken", emptyMap()) + RawDocument("undated", emptyMap())
        reader.posts = AppResult.Ok(documents)

        val page = valueOf(runBlocking { repository.page(ForYouStream.Tags(listOf("空")), after = null) })

        assertEquals(List(18) { "p$it" }, page.posts.map { it.post.postId.value })
        assertFalse(page.exhausted, "20 件届いたので続きがある")
        assertEquals("undated", page.next?.token)
        assertEquals(listOf("posts/broken" to "noImageWithUrl", "posts/undated" to "missingCreatedAt"), reported)

        reader.posts = AppResult.Ok(documents.take(19))
        assertTrue(valueOf(runBlocking { repository.page(ForYouStream.Tags(listOf("空")), after = null) }).exhausted)
    }

    @Test
    fun `タグに当たる自分の投稿も除かない`() {
        reader.posts = AppResult.Ok(listOf(RawDocument("mine", mapOf("userId" to "me"))))

        val page = valueOf(runBlocking { repository.page(ForYouStream.Tags(listOf("空")), after = null) })

        assertEquals(listOf(me), page.posts.map { it.post.userId })
    }

    @Test
    fun `通信できないときは、0件の成功でなく失敗を返す`() {
        reader.posts = AppResult.Err(AppError.Network)
        assertEquals(AppResult.Err(AppError.Network), runBlocking { repository.page(ForYouStream.Tags(listOf("空")), after = null) })
    }

    /** 形ごとに決めた結果を返す読み取り口。渡された取得元を、そのまま残す。 */
    private class ScriptedReader : FirestoreReader {
        var user: AppResult<RawDocument?> = AppResult.Ok(null)
        var own: AppResult<List<RawDocument>> = AppResult.Ok(emptyList())
        var posts: AppResult<List<RawDocument>> = AppResult.Ok(emptyList())
        var follows: List<AppResult<List<RawDocument>>> = listOf(AppResult.Ok(emptyList()))
        private var followPages = 0

        val gets = mutableListOf<Pair<DocRef, ReadSource>>()
        val queries = mutableListOf<Pair<QuerySpec, ReadSource>>()

        fun reset() {
            followPages = 0
        }

        override suspend fun get(ref: DocRef, source: ReadSource): AppResult<RawDocument?> {
            gets += ref to source
            return user
        }

        override suspend fun query(spec: QuerySpec, source: ReadSource): AppResult<RawPage> {
            queries += spec to source
            val documents = when (spec) {
                is QuerySpec.Follows -> follows[minOf(followPages++, follows.lastIndex)]
                is QuerySpec.OwnPosts -> own
                is QuerySpec.PublicPostsByUsers, is QuerySpec.PublicPostsByTags -> posts
                else -> error("このテストでは読まない形: $spec")
            }
            return when (documents) {
                is AppResult.Err -> documents
                is AppResult.Ok -> AppResult.Ok(RawPage(documents.value, documents.value.lastOrNull()?.let { RawCursor(it.id) }))
            }
        }

        override suspend fun count(spec: CountSpec): AppResult<Long> = error("このテストでは使わない")

        override fun observe(ref: DocRef): Flow<AppResult<RawDocument?>> = error("このテストでは使わない")
    }

    private companion object {
        val AT: Instant = Instant.ofEpochSecond(1_000)
    }
}
