// ⭐️ お気に入りの読み書きの単体テスト（android-favorites 要件 1〜4・6・7・9.8）
package com.yoshidometoru.soramoyou.feature.favorites

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.WriteCapability
import com.yoshidometoru.soramoyou.contract.document.FsValue
import com.yoshidometoru.soramoyou.data.remote.RawDocument
import com.yoshidometoru.soramoyou.data.remote.read.PostDocumentReader
import com.yoshidometoru.soramoyou.data.remote.read.QuerySpec
import com.yoshidometoru.soramoyou.data.remote.read.RawCursor
import com.yoshidometoru.soramoyou.data.remote.read.RawPage
import com.yoshidometoru.soramoyou.data.remote.read.ReadOutcome
import com.yoshidometoru.soramoyou.data.remote.read.ReadSource
import com.yoshidometoru.soramoyou.data.remote.write.FakeFirestoreWriteClient
import com.yoshidometoru.soramoyou.data.remote.write.FirestoreWriteFailure
import com.yoshidometoru.soramoyou.data.remote.write.RecordingAnalytics
import com.yoshidometoru.soramoyou.data.repository.ALL_WRITES_ENABLED
import com.yoshidometoru.soramoyou.data.repository.DefaultFavoriteRepository
import com.yoshidometoru.soramoyou.data.repository.FakeFirestoreReader
import com.yoshidometoru.soramoyou.data.repository.FavoriteCheck
import com.yoshidometoru.soramoyou.data.repository.FavoritePostRead
import com.yoshidometoru.soramoyou.data.repository.FavoritesPage
import com.yoshidometoru.soramoyou.data.repository.REASON_MISSING_FAVORITE_POST_ID
import com.yoshidometoru.soramoyou.data.repository.REASON_UNUSABLE_FAVORITE_POST_ID
import com.yoshidometoru.soramoyou.data.repository.realWriteGateway
import com.yoshidometoru.soramoyou.feature.feed.post
import java.time.Clock
import java.time.Instant
import java.time.ZoneOffset
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertNull
import kotlinx.coroutines.runBlocking

/** 本物の書き込みの入口と本物の契約の上で動かし、偽物にするのは Firestore の SDK への継ぎ目・読み取りの入口・投稿の変換だけ。 */
class DefaultFavoriteRepositoryTest {

    private val me = Uid("ME")
    private val p = PostId("P")
    private val path = "users/ME/favorites/P"
    private val now: Instant = Instant.parse("2026-12-29T05:00:00Z")
    private val analytics = RecordingAnalytics()
    private val unreadable = mutableListOf<String>()

    /** `broken` で始まる ID の投稿は表示できない。 */
    private val postReader = object : PostDocumentReader {
        override fun read(raw: RawDocument): ReadOutcome =
            if (raw.id.startsWith("broken")) ReadOutcome.Skipped("posts/${raw.id}", "noImageWithUrl") else ReadOutcome.Ok(post(raw.id))
    }

    private fun favorite(postId: Any?, id: String = "$postId") = RawDocument(id, mapOf("postId" to postId, "createdAt" to "x"))

    private fun repository(
        client: FakeFirestoreWriteClient = FakeFirestoreWriteClient(),
        reader: FakeFirestoreReader = FakeFirestoreReader(),
        enabled: Set<WriteCapability> = ALL_WRITES_ENABLED,
        signedInUid: Uid? = me,
        online: Boolean = true,
    ) = DefaultFavoriteRepository(
        gateway = realWriteGateway(client, analytics, enabled, signedInUid = signedInUid),
        reader = reader,
        postReader = postReader,
        analytics = analytics,
        currentUid = { signedInUid },
        isOnline = { online },
        reportUnreadable = { unreadable += it },
        clock = Clock.fixed(now, ZoneOffset.UTC),
    )

    private fun FakeFirestoreWriteClient.txOps() = calls.filter { it.operation.startsWith("tx.") }.map { it.operation to it.paths.single() }

    private fun failingClient(error: AppError) = FakeFirestoreWriteClient().apply {
        failOn = "runTransaction"
        failure = FirestoreWriteFailure(error, RuntimeException("偽物の失敗"))
    }

    private fun logged(error: AppError) = listOf(RecordingAnalytics.LoggedError(error, "FavoriteRepository.setFavorite"))

    // ── 今の状態 × 望む状態（要件 1.3〜1.6）──

    @Test
    fun `未保存で保存を求めると、投稿のIDの場所に、IDと押した時刻だけの文書を作る`() = runBlocking {
        val client = FakeFirestoreWriteClient()

        assertEquals(AppResult.Ok(Unit), repository(client).setFavorite(p, desired = true))
        assertEquals(listOf("tx.get" to path, "tx.set" to path), client.txOps())
        assertEquals(
            mapOf<String, FsValue>("postId" to FsValue.Str("P"), "createdAt" to FsValue.Time(now)),
            client.calls.single { it.operation == "tx.set" }.data,
        )
    }

    @Test
    fun `保存済みで保存を求めても、何も書かない（保存した日時を変えない）`() = runBlocking {
        val client = FakeFirestoreWriteClient(mapOf(path to favorite("P")))

        assertEquals(AppResult.Ok(Unit), repository(client).setFavorite(p, desired = true))
        assertEquals(listOf("tx.get" to path), client.txOps())
    }

    @Test
    fun `保存済みで解除を求めると、その1件だけを消す`() = runBlocking {
        val client = FakeFirestoreWriteClient(mapOf(path to favorite("P")))

        assertEquals(AppResult.Ok(Unit), repository(client).setFavorite(p, desired = false))
        assertEquals(listOf("tx.get" to path, "tx.delete" to path), client.txOps())
    }

    @Test
    fun `未保存で解除を求めても、何も書かない`() = runBlocking {
        val client = FakeFirestoreWriteClient()

        assertEquals(AppResult.Ok(Unit), repository(client).setFavorite(p, desired = false))
        assertEquals(listOf("tx.get" to path), client.txOps())
    }

    // ── 失敗の後の読み直し（設計の決定 2）──

    @Test
    fun `文書が無いか原因不明の失敗の後に読み直して望む状態なら、成功にして記録しない`() = runBlocking {
        for (error in listOf(AppError.NotFound, AppError.Unknown("ABORTED"))) {
            val saved = FakeFirestoreReader(documents = mapOf(path to AppResult.Ok(favorite("P"))))
            val absent = FakeFirestoreReader()

            assertEquals(AppResult.Ok(Unit), repository(failingClient(error), saved).setFavorite(p, desired = true), "$error")
            assertEquals(AppResult.Ok(Unit), repository(failingClient(error), absent).setFavorite(p, desired = false), "$error")
            for (reader in listOf(saved, absent)) {
                assertEquals(listOf(path to ReadSource.SERVER), reader.gets.map { it.first.path to it.second })
            }
        }
        assertEquals(emptyList(), analytics.errors)
    }

    @Test
    fun `読み直しても望む状態でないか、読み直しも失敗したら、元の失敗を1回だけ記録して返す`() = runBlocking {
        val readers = listOf(FakeFirestoreReader(), FakeFirestoreReader(documents = mapOf(path to AppResult.Err(AppError.Network))))
        for (reader in readers) {
            analytics.errors.clear()
            assertEquals(AppResult.Err(AppError.NotFound), repository(failingClient(AppError.NotFound), reader).setFavorite(p, desired = true))
            assertEquals(logged(AppError.NotFound), analytics.errors)
        }
    }

    @Test
    fun `権限の拒否と通信断では、読み直さずに失敗を返す`() = runBlocking {
        for (error in listOf(AppError.PermissionDenied, AppError.Network)) {
            analytics.errors.clear()
            val reader = FakeFirestoreReader(documents = mapOf(path to AppResult.Ok(favorite("P"))))

            assertEquals(AppResult.Err(error), repository(failingClient(error), reader).setFavorite(p, desired = true))
            assertEquals(emptyList(), reader.gets, "$error")
            assertEquals(logged(error), analytics.errors)
        }
    }

    // ── 送る前に断るもの ──

    @Test
    fun `オフラインと分かっているときは送らずに、通信の失敗を1回だけ記録する`() = runBlocking {
        val client = FakeFirestoreWriteClient()

        assertEquals(AppResult.Err(AppError.Network), repository(client, online = false).setFavorite(p, desired = true))
        assertEquals(emptyList(), client.attempts)
        assertEquals(logged(AppError.Network), analytics.errors)
    }

    @Test
    fun `未ログインなら、書かずに1回だけ記録する`() = runBlocking {
        val client = FakeFirestoreWriteClient()

        assertEquals(AppResult.Err(AppError.PermissionDenied), repository(client, signedInUid = null).setFavorite(p, desired = true))
        assertEquals(emptyList(), client.attempts)
        assertEquals(logged(AppError.PermissionDenied), analytics.errors)
    }

    @Test
    fun `お気に入りが無効なビルドでは、入口が断り、二重に記録しない`() = runBlocking {
        val client = FakeFirestoreWriteClient()
        val result = repository(client, enabled = ALL_WRITES_ENABLED - WriteCapability.FAVORITE).setFavorite(p, desired = true)

        assertEquals(AppResult.Err(AppError.WriteBlocked(WriteCapability.FAVORITE)), result)
        assertEquals(emptyList(), client.attempts)
        assertEquals(1, analytics.errors.size)
    }

    // ── 保存済みかの確認（要件 2.8）──

    @Test
    fun `確認は投稿ごとにサーバーから読み、読めた分だけを返す`() = runBlocking {
        val reader = FakeFirestoreReader(
            documents = mapOf(
                "users/ME/favorites/A" to AppResult.Ok(favorite("A")),
                "users/ME/favorites/C" to AppResult.Err(AppError.Network),
            ),
        )
        val result = repository(reader = reader).check(listOf("A", "B", "C", "A").map(::PostId))

        assertEquals(FavoriteCheck(mapOf(PostId("A") to true, PostId("B") to false), AppError.Network), result)
        assertEquals(3, reader.gets.size, "同じ投稿は 1 回だけ読む")
        assertEquals(setOf(ReadSource.SERVER), reader.gets.map { it.second }.toSet())
        assertEquals(emptyList(), analytics.errors, "記録は呼んだ側")
    }

    // ── 1 ページ（要件 3.5・3.7・3.22）──

    private fun page(documents: List<RawDocument>, after: RawCursor? = null): Pair<FavoritesPage, FakeFirestoreReader> {
        val reader = FakeFirestoreReader(pages = listOf(AppResult.Ok(RawPage(documents, CURSOR))))
        val result = runBlocking { repository(reader = reader).page(after) }
        return assertIs<AppResult.Ok<FavoritesPage>>(result).value to reader
    }

    @Test
    fun `続きの有無は、届いた数が30件に満たないかで決める`() {
        for ((count, reachedEnd) in listOf(30 to false, 29 to true, 0 to true)) {
            val (page, reader) = page(List(count) { favorite("P$it") }, after = CURSOR)
            assertEquals(FavoritesPage(List(count) { PostId("P$it") }, 0, CURSOR, reachedEnd), page, "$count 件")
            assertEquals(listOf(QuerySpec.Favorites(me, CURSOR) to ReadSource.SERVER), reader.queries.toList())
        }
    }

    @Test
    fun `投稿のIDを読めない文書は1件ずつ飛ばして数え、続きの有無には数に入れる`() {
        val broken = listOf(RawDocument("x", emptyMap()), favorite(3L, id = "y"), favorite("", id = "z"))
        val (page, _) = page(List(27) { favorite("P$it") } + broken)

        assertEquals(27, page.postIds.size)
        assertEquals(3, page.brokenCount)
        assertEquals(false, page.reachedEnd)
        assertEquals(
            listOf(REASON_MISSING_FAVORITE_POST_ID, REASON_MISSING_FAVORITE_POST_ID, REASON_UNUSABLE_FAVORITE_POST_ID),
            unreadable,
        )
    }

    // ── 投稿 1 件ずつ（設計の決定 6 の表）──

    @Test
    fun `投稿は渡した順で返し、表示できないものと一時的な失敗を分ける`() = runBlocking {
        val reader = FakeFirestoreReader(
            documents = mapOf(
                "posts/shown" to AppResult.Ok(RawDocument("shown", emptyMap())),
                "posts/broken" to AppResult.Ok(RawDocument("broken", mapOf("userId" to "ALICE"))),
                "posts/broken2" to AppResult.Ok(RawDocument("broken2", mapOf("userId" to 1L))),
                "posts/denied" to AppResult.Err(AppError.PermissionDenied),
                "posts/notFound" to AppResult.Err(AppError.NotFound),
                "posts/offline" to AppResult.Err(AppError.Network),
                "posts/unknown" to AppResult.Err(AppError.Unknown("INTERNAL")),
            ),
        )
        val ids = listOf("shown", "broken", "broken2", "absent", "denied", "notFound", "offline", "unknown").map(::PostId)

        assertEquals(
            listOf(
                FavoritePostRead.Shown(post("shown")),
                FavoritePostRead.Unavailable(Uid("ALICE")),
                FavoritePostRead.Unavailable(null),
                FavoritePostRead.Unavailable(null),
                FavoritePostRead.Unavailable(null),
                FavoritePostRead.Unavailable(null),
                FavoritePostRead.Failed(AppError.Network),
                FavoritePostRead.Failed(AppError.Unknown("INTERNAL")),
            ),
            repository(reader = reader).posts(ids),
        )
        assertEquals(setOf(ReadSource.SERVER), reader.gets.map { it.second }.toSet())
        assertEquals(emptyList(), analytics.errors)
        assertEquals(emptyList(), analytics.events, "表示できない投稿を計測に送らない")
    }

    // ── 見せる設定（要件 6.1・6.4）──

    @Test
    fun `見せる設定は、真偽値のtrueのときだけONにする`() = runBlocking {
        val rows = listOf(
            RawDocument("ME", mapOf("showsFavorites" to true)) to true,
            RawDocument("ME", mapOf("showsFavorites" to false)) to false,
            RawDocument("ME", emptyMap()) to false,
            RawDocument("ME", mapOf("showsFavorites" to "true")) to false,
            null to false,
        )
        for ((document, expected) in rows) {
            val reader = FakeFirestoreReader(documents = mapOf("publicProfiles/ME" to AppResult.Ok(document)))
            assertEquals(AppResult.Ok(expected), repository(reader = reader).showsFavorites(), "${document?.data}")
            assertEquals(listOf("publicProfiles/ME" to ReadSource.SERVER), reader.gets.map { it.first.path to it.second })
        }
        val failing = FakeFirestoreReader(documents = mapOf("publicProfiles/ME" to AppResult.Err(AppError.Network)))
        assertEquals(AppResult.Err(AppError.Network), repository(reader = failing).showsFavorites())
        assertEquals(emptyList(), analytics.errors)
    }

    @Test
    fun `未ログインなら、どの読み取りもサーバーに届かずに権限の失敗になる`() = runBlocking {
        val reader = FakeFirestoreReader()
        val repository = repository(reader = reader, signedInUid = null)

        assertEquals(FavoriteCheck(emptyMap(), AppError.PermissionDenied), repository.check(listOf(p)))
        assertEquals(AppResult.Err(AppError.PermissionDenied), repository.page(null))
        assertEquals(AppResult.Err(AppError.PermissionDenied), repository.showsFavorites())
        assertEquals(0, reader.gets.size + reader.queries.size)
        assertNull(analytics.errors.firstOrNull())
    }

    private companion object {
        val CURSOR = RawCursor("last")
    }
}
