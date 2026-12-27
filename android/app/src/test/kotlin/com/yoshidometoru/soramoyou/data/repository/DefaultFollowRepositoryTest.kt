// ⭐️ フォローの読み取りと書き込みの単体テスト（Android のフォロー。要件 1・3・5・8）
package com.yoshidometoru.soramoyou.data.repository

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.WriteCapability
import com.yoshidometoru.soramoyou.contract.document.FsValue
import com.yoshidometoru.soramoyou.data.model.FollowListKind
import com.yoshidometoru.soramoyou.data.model.FollowPage
import com.yoshidometoru.soramoyou.data.model.FollowRow
import com.yoshidometoru.soramoyou.data.model.FollowWrite
import com.yoshidometoru.soramoyou.data.remote.RawDocument
import com.yoshidometoru.soramoyou.data.remote.read.QuerySpec
import com.yoshidometoru.soramoyou.data.remote.read.RawPage
import com.yoshidometoru.soramoyou.data.remote.read.ReadSource
import com.yoshidometoru.soramoyou.data.remote.write.FakeFirestoreWriteClient
import com.yoshidometoru.soramoyou.data.remote.write.FirestoreWriteFailure
import com.yoshidometoru.soramoyou.data.remote.write.RecordingAnalytics
import java.time.Clock
import java.time.Instant
import java.time.ZoneOffset
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking

/** 本物の書き込みの入口と本物の契約の上で動かし、偽物にするのは Firestore の SDK への継ぎ目と読み取りの入口だけ。 */
class DefaultFollowRepositoryTest {

    private val me = Uid("ME")
    private val other = Uid("OTHER")
    private val now: Instant = Instant.parse("2026-12-25T05:00:00Z")
    private val analytics = RecordingAnalytics()
    private val unreadable = mutableListOf<Pair<FollowListKind, String>>()

    /** 自分 → 相手。 */
    private val mine = "follows/ME_OTHER"

    /** 相手 → 自分。 */
    private val theirs = "follows/OTHER_ME"

    private fun follow(follower: Any?, followee: Any?, id: String = "${follower}_$followee") =
        RawDocument(id, mapOf("followerId" to follower, "followeeId" to followee, "createdAt" to "x"))

    private fun repository(
        client: FakeFirestoreWriteClient = FakeFirestoreWriteClient(),
        reader: FakeFirestoreReader = FakeFirestoreReader(),
        enabled: Set<WriteCapability> = ALL_WRITES_ENABLED,
        signedInUid: Uid? = me,
    ) = DefaultFollowRepository(
        gateway = realWriteGateway(client, analytics, enabled, signedInUid = signedInUid),
        reader = reader,
        analytics = analytics,
        currentUid = { signedInUid },
        reportUnreadable = { kind, reason -> unreadable += kind to reason },
        clock = Clock.fixed(now, ZoneOffset.UTC),
    )

    private fun FakeFirestoreWriteClient.txOps(): List<Pair<String, String>> =
        calls.filter { it.operation.startsWith("tx.") }.map { it.operation to it.paths.single() }

    /** 書き込みのトランザクションが [error] で失敗する偽物。 */
    private fun failingClient(error: AppError) = FakeFirestoreWriteClient().apply {
        failOn = "runTransaction"
        failure = FirestoreWriteFailure(error, RuntimeException("偽物の失敗"))
    }

    // ── 今の状態 × 望む状態 ──

    @Test
    fun `未フォローでフォロー中を求めると、3項目だけの文書を作ってCHANGEDを返す`() = runBlocking {
        val client = FakeFirestoreWriteClient()

        assertEquals(AppResult.Ok(FollowWrite.CHANGED), repository(client).setFollowing(other, desired = true))
        assertEquals(listOf("tx.get" to mine, "tx.set" to mine), client.txOps())
        assertEquals(
            mapOf<String, FsValue>(
                "followerId" to FsValue.Str("ME"),
                "followeeId" to FsValue.Str("OTHER"),
                "createdAt" to FsValue.Time(now),
            ),
            client.calls.single { it.operation == "tx.set" }.data,
        )
    }

    @Test
    fun `フォロー中にフォロー中を求めても、消さずにUNCHANGEDを返す`() = runBlocking {
        val client = FakeFirestoreWriteClient(mapOf(mine to follow("ME", "OTHER")))

        assertEquals(AppResult.Ok(FollowWrite.UNCHANGED), repository(client).setFollowing(other, desired = true))
        assertEquals(listOf("tx.get" to mine), client.txOps())
    }

    @Test
    fun `フォロー中に未フォローを求めると、文書を消してCHANGEDを返す`() = runBlocking {
        val client = FakeFirestoreWriteClient(mapOf(mine to follow("ME", "OTHER")))

        assertEquals(AppResult.Ok(FollowWrite.CHANGED), repository(client).setFollowing(other, desired = false))
        assertEquals(listOf("tx.get" to mine, "tx.delete" to mine), client.txOps())
    }

    @Test
    fun `未フォローで未フォローを求めても、何も書かずにUNCHANGEDを返す`() = runBlocking {
        val client = FakeFirestoreWriteClient()

        assertEquals(AppResult.Ok(FollowWrite.UNCHANGED), repository(client).setFollowing(other, desired = false))
        assertEquals(listOf("tx.get" to mine), client.txOps())
    }

    @Test
    fun `フォロワー削除は、相手から自分への文書だけを消す`() = runBlocking {
        val client = FakeFirestoreWriteClient(mapOf(mine to follow("ME", "OTHER"), theirs to follow("OTHER", "ME")))

        assertEquals(AppResult.Ok(FollowWrite.CHANGED), repository(client).removeFollower(other))
        assertEquals(listOf("tx.get" to theirs, "tx.delete" to theirs), client.txOps())
    }

    @Test
    fun `フォロワーでない人の削除は、何も書かずにUNCHANGEDを返す`() = runBlocking {
        val client = FakeFirestoreWriteClient(mapOf(mine to follow("ME", "OTHER")))

        assertEquals(AppResult.Ok(FollowWrite.UNCHANGED), repository(client).removeFollower(other))
        assertEquals(listOf("tx.get" to theirs), client.txOps())
    }

    // ── 割り込まれたときの読み直し ──

    @Test
    fun `権限の拒否か原因不明の後に読み直して望む状態なら、UNCHANGEDの成功にして記録しない`() = runBlocking {
        for (error in listOf(AppError.PermissionDenied, AppError.Unknown("ABORTED"))) {
            val following = FakeFirestoreReader(documents = mapOf(mine to AppResult.Ok(follow("ME", "OTHER"))))
            val absent = FakeFirestoreReader()

            assertEquals(AppResult.Ok(FollowWrite.UNCHANGED), repository(failingClient(error), following).setFollowing(other, desired = true))
            assertEquals(AppResult.Ok(FollowWrite.UNCHANGED), repository(failingClient(error), absent).setFollowing(other, desired = false))
            assertEquals(AppResult.Ok(FollowWrite.UNCHANGED), repository(failingClient(error), absent).removeFollower(other))

            assertEquals(listOf(mine to ReadSource.SERVER), following.gets.map { it.first.path to it.second })
            assertEquals(listOf(mine to ReadSource.SERVER, theirs to ReadSource.SERVER), absent.gets.map { it.first.path to it.second })
        }
        assertEquals(emptyList(), analytics.errors)
    }

    @Test
    fun `読み直しても望む状態でなければ、元の失敗を1回だけ記録して返す（相手にブロックされているとき）`() = runBlocking {
        val result = repository(failingClient(AppError.PermissionDenied)).setFollowing(other, desired = true)

        assertEquals(AppResult.Err(AppError.PermissionDenied), result)
        assertEquals(listOf(RecordingAnalytics.LoggedError(AppError.PermissionDenied, "FollowRepository.follow")), analytics.errors)
    }

    @Test
    fun `読み直しも失敗したら、読み直しの失敗でなく元の失敗を記録して返す`() = runBlocking {
        val still = mapOf(mine to AppResult.Err(AppError.Network), theirs to AppResult.Err(AppError.Network))

        assertEquals(
            AppResult.Err(AppError.PermissionDenied),
            repository(failingClient(AppError.PermissionDenied), FakeFirestoreReader(documents = still)).setFollowing(other, desired = false),
        )
        assertEquals(
            AppResult.Err(AppError.PermissionDenied),
            repository(failingClient(AppError.PermissionDenied), FakeFirestoreReader(documents = still)).removeFollower(other),
        )
        assertEquals(
            listOf(
                RecordingAnalytics.LoggedError(AppError.PermissionDenied, "FollowRepository.unfollow"),
                RecordingAnalytics.LoggedError(AppError.PermissionDenied, "FollowRepository.removeFollower"),
            ),
            analytics.errors,
        )
    }

    @Test
    fun `通信断では読み直さずに、失敗を返して記録する`() = runBlocking {
        val reader = FakeFirestoreReader(documents = mapOf(mine to AppResult.Ok(follow("ME", "OTHER"))))

        assertEquals(AppResult.Err(AppError.Network), repository(failingClient(AppError.Network), reader).setFollowing(other, desired = true))
        assertEquals(emptyList(), reader.gets)
        assertEquals(listOf(RecordingAnalytics.LoggedError(AppError.Network, "FollowRepository.follow")), analytics.errors)
    }

    // ── 入口が断るもの ──

    @Test
    fun `FOLLOWが無効なら、Firebaseに届かず、読み直さず、記録は入口の1件だけ`() = runBlocking {
        val client = FakeFirestoreWriteClient()
        val reader = FakeFirestoreReader()
        val repository = repository(client, reader, enabled = ALL_WRITES_ENABLED - WriteCapability.FOLLOW)
        val blocked = AppResult.Err(AppError.WriteBlocked(WriteCapability.FOLLOW))

        assertEquals(blocked, repository.setFollowing(other, desired = true))
        assertEquals(blocked, repository.setFollowing(other, desired = false))
        assertEquals(blocked, repository.removeFollower(other))

        assertEquals(emptyList(), client.attempts)
        assertEquals(emptyList(), reader.gets)
        assertEquals(3, analytics.errors.size, "1 回の操作で 1 件のはず: ${analytics.errors}")
    }

    @Test
    fun `自分自身へのフォローは形の違反で止まり、読み直さず、記録にuidと文書IDが入らない`() = runBlocking {
        val client = FakeFirestoreWriteClient()
        val reader = FakeFirestoreReader()

        val result = repository(client, reader).setFollowing(me, desired = true)

        assertIs<AppError.ShapeViolation>(assertIs<AppResult.Err>(result).error)
        assertTrue(client.calls.none { it.operation == "tx.set" })
        assertEquals(emptyList(), reader.gets)
        assertFalse(analytics.errors.single().toString().contains("ME"), "uid が記録に入っている: ${analytics.errors}")
    }

    @Test
    fun `ログインしていなければ、書き込みは届かずに記録し、読み取りは読まずに記録もしない`() = runBlocking {
        val client = FakeFirestoreWriteClient()
        val reader = FakeFirestoreReader()
        val repository = repository(client, reader, signedInUid = null)
        val denied = AppResult.Err(AppError.PermissionDenied)

        assertEquals(denied, repository.isFollowing(other))
        assertEquals(denied, repository.ownFollowing())
        assertEquals(emptyList(), analytics.errors)

        assertEquals(denied, repository.setFollowing(other, desired = true))
        assertEquals(denied, repository.setFollowing(other, desired = false))
        assertEquals(denied, repository.removeFollower(other))
        assertEquals(
            listOf("FollowRepository.follow", "FollowRepository.unfollow", "FollowRepository.removeFollower"),
            analytics.errors.map { it.context },
        )
        assertEquals(emptyList(), client.attempts)
        assertEquals(emptyList(), reader.gets)
        assertEquals(emptyList(), reader.queries)
    }

    // ── 1 人分の状態 ──

    @Test
    fun `フォロー状態は自分から相手への文書の有無を、サーバーから読む`() = runBlocking {
        val reader = FakeFirestoreReader(documents = mapOf(mine to AppResult.Ok(follow("ME", "OTHER"))))

        assertEquals(AppResult.Ok(true), repository(reader = reader).isFollowing(other))
        assertEquals(listOf(mine to ReadSource.SERVER), reader.gets.map { it.first.path to it.second })
        // 逆向きの文書だけがあっても、フォロー中ではない
        val reverse = FakeFirestoreReader(documents = mapOf(theirs to AppResult.Ok(follow("OTHER", "ME"))))
        assertEquals(AppResult.Ok(false), repository(reader = reverse).isFollowing(other))
    }

    @Test
    fun `フォロー状態を読めなければ、未フォローにせず失敗を返す`() = runBlocking {
        val reader = FakeFirestoreReader(documents = mapOf(mine to AppResult.Err(AppError.Network)))

        assertEquals(AppResult.Err(AppError.Network), repository(reader = reader).isFollowing(other))
        assertEquals(emptyList(), analytics.errors)
    }

    // ── 一覧の 1 ページ ──

    @Test
    fun `行のuidは、フォロワーならフォローした人、フォロー中ならフォローされた人になる`() = runBlocking {
        val owner = Uid("OWNER")
        val followers = FakeFirestoreReader(pages = listOf(AppResult.Ok(rawPage(listOf(follow("A", "OWNER"))))))
        val following = FakeFirestoreReader(pages = listOf(AppResult.Ok(rawPage(listOf(follow("OWNER", "B"))))))

        val followersPage = assertIs<AppResult.Ok<FollowPage>>(repository(reader = followers).page(FollowListKind.FOLLOWERS, owner, null)).value
        val followingPage = assertIs<AppResult.Ok<FollowPage>>(repository(reader = following).page(FollowListKind.FOLLOWING, owner, null)).value

        assertEquals(listOf(FollowRow("A_OWNER", Uid("A"))), followersPage.rows)
        assertEquals(listOf(FollowRow("OWNER_B", Uid("B"))), followingPage.rows)
        assertEquals(
            listOf<Pair<QuerySpec, ReadSource>>(QuerySpec.Follows(FollowListKind.FOLLOWERS, owner, null) to ReadSource.SERVER),
            followers.queries,
        )
    }

    @Test
    fun `どちらかのuidが無い・文字列でない・IDに使えない文書は飛ばし、一覧の種類と理由だけを渡す`() {
        val broken = listOf(
            RawDocument("D1", mapOf("followeeId" to "OWNER")),
            RawDocument("D2", mapOf("followerId" to "A")),
            follow(42L, "OWNER", id = "D3"),
            follow("A", null, id = "D4"),
            follow("", "OWNER", id = "D5"),
            follow("a/b", "OWNER", id = "D6"),
            follow("A", "", id = "D7"),
        )
        val page = followPageOf(FollowListKind.FOLLOWERS, rawPage(broken + follow("Z", "OWNER"))) { kind, reason -> unreadable += kind to reason }

        assertEquals(listOf(FollowRow("Z_OWNER", Uid("Z"))), page.rows)
        assertEquals(
            List(4) { FollowListKind.FOLLOWERS to "missingFollowUid" } + List(3) { FollowListKind.FOLLOWERS to "unusableFollowUid" },
            unreadable,
        )
    }

    @Test
    fun `0件のページは、行も起点も無く、続きも無い`() {
        val page = followPageOf(FollowListKind.FOLLOWERS, rawPage(emptyList())) { _, _ -> }

        assertEquals(emptyList(), page.rows)
        assertEquals(null, page.next)
        assertTrue(page.reachedEnd)
    }

    @Test
    fun `30件届けば続きがあり、29件なら続きが無い`() {
        val full = rawPage(followingDocs(0, 30))

        val page = followPageOf(FollowListKind.FOLLOWING, full) { _, _ -> }
        assertFalse(page.reachedEnd)
        assertEquals(full.cursor, page.next)
        assertTrue(followPageOf(FollowListKind.FOLLOWING, rawPage(followingDocs(0, 29))) { _, _ -> }.reachedEnd)
    }

    @Test
    fun `30件届いて1件壊れているページでも、続きがある`() {
        // 起点は、壊れている最後の 1 件を指す
        val raw = rawPage(followingDocs(0, 29) + RawDocument("BROKEN", emptyMap()))

        val page = followPageOf(FollowListKind.FOLLOWING, raw) { _, _ -> }

        assertEquals(29, page.rows.size)
        assertFalse(page.reachedEnd)
        assertEquals(raw.cursor, page.next)
    }

    @Test
    fun `一覧を読めなければ、0件の成功にせず失敗を返す`() = runBlocking {
        val reader = FakeFirestoreReader(pages = listOf(AppResult.Err(AppError.Network)))

        assertEquals(AppResult.Err(AppError.Network), repository(reader = reader).page(FollowListKind.FOLLOWERS, me, null))
        assertEquals(emptyList(), analytics.errors)
    }

    // ── 自分のフォロー中 ──

    private fun followingDocs(from: Int, count: Int) = (from until from + count).map { follow("ME", "U$it") }

    private fun pagesOf(vararg pages: List<RawDocument>): List<AppResult<RawPage>> = pages.map { AppResult.Ok(rawPage(it)) }

    @Test
    fun `自分のフォロー中は、続きの起点を渡しながら、30件未満が届くまで読む`() = runBlocking {
        val first = rawPage(followingDocs(0, 30))
        val reader = FakeFirestoreReader(pages = listOf(AppResult.Ok(first), AppResult.Ok(rawPage(followingDocs(30, 2)))))

        assertEquals(AppResult.Ok((0 until 32).map { Uid("U$it") }.toSet()), repository(reader = reader).ownFollowing())
        assertEquals(
            listOf<Pair<QuerySpec, ReadSource>>(
                QuerySpec.Follows(FollowListKind.FOLLOWING, me, null) to ReadSource.SERVER,
                QuerySpec.Follows(FollowListKind.FOLLOWING, me, first.cursor) to ReadSource.SERVER,
            ),
            reader.queries,
        )
    }

    @Test
    fun `自分のフォロー中は、壊れた1件があるページの次も読む`() = runBlocking {
        val reader = FakeFirestoreReader(pages = pagesOf(followingDocs(0, 29) + RawDocument("BROKEN", emptyMap()), followingDocs(30, 1)))

        assertEquals(30, assertIs<AppResult.Ok<Set<Uid>>>(repository(reader = reader).ownFollowing()).value.size)
        assertEquals(2, reader.queries.size)
    }

    @Test
    fun `自分のフォロー中は150人で打ち切る`() = runBlocking {
        val reader = FakeFirestoreReader(pages = (0 until 6).map { AppResult.Ok(rawPage(followingDocs(it * 30, 30))) })

        assertEquals(AppResult.Ok((0 until 150).map { Uid("U$it") }.toSet()), repository(reader = reader).ownFollowing())
        assertEquals(5, reader.queries.size)
    }

    @Test
    fun `自分のフォロー中は、途中の1回でも読めなければ全体を失敗にする`() = runBlocking {
        val reader = FakeFirestoreReader(pages = pagesOf(followingDocs(0, 30)) + AppResult.Err(AppError.Network))

        assertEquals(AppResult.Err(AppError.Network), repository(reader = reader).ownFollowing())
    }
}
