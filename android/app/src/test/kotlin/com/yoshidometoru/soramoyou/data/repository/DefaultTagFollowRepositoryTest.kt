// ⭐️ タグのフォローの読み取りと書き込みの単体テスト（Android のフォロー。要件 6・8）
package com.yoshidometoru.soramoyou.data.repository

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.WriteCapability
import com.yoshidometoru.soramoyou.contract.document.FsValue
import com.yoshidometoru.soramoyou.data.remote.RawDocument
import com.yoshidometoru.soramoyou.data.remote.read.ReadSource
import com.yoshidometoru.soramoyou.data.remote.write.FakeFirestoreWriteClient
import com.yoshidometoru.soramoyou.data.remote.write.FirestoreWriteFailure
import com.yoshidometoru.soramoyou.data.remote.write.RecordingAnalytics
import java.time.Clock
import java.time.Instant
import java.time.ZoneOffset
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlinx.coroutines.runBlocking

/** 本物の書き込みの入口と本物の契約の上で動かし、偽物にするのは Firestore の SDK への継ぎ目と読み取りの入口だけ。 */
class DefaultTagFollowRepositoryTest {

    private val me = Uid("ME")
    private val path = "users/ME"
    private val now: Instant = Instant.parse("2026-12-25T05:00:00Z")
    private val analytics = RecordingAnalytics()
    private val edits = FollowEdits()

    private fun user(tags: Any?) = RawDocument("ME", mapOf("displayName" to "そら", "followedTags" to tags))

    private fun clientWith(tags: Any?) = FakeFirestoreWriteClient(mapOf(path to user(tags)))

    private fun repository(
        client: FakeFirestoreWriteClient = FakeFirestoreWriteClient(),
        reader: FakeFirestoreReader = FakeFirestoreReader(),
        enabled: Set<WriteCapability> = ALL_WRITES_ENABLED,
        signedInUid: Uid? = me,
    ) = DefaultTagFollowRepository(
        gateway = realWriteGateway(client, analytics, enabled, signedInUid = signedInUid),
        reader = reader,
        analytics = analytics,
        currentUid = { signedInUid },
        clock = Clock.fixed(now, ZoneOffset.UTC),
        edits = edits,
    )

    private fun tags(count: Int) = (1..count).map { "t$it" }

    /** トランザクションの中の書き込み。 */
    private fun FakeFirestoreWriteClient.writes() = calls.filter { it.operation.startsWith("tx.") && it.operation != "tx.get" }

    // ── フォローと上限 ──

    @Test
    fun `29件で含まれないタグは、1件の追加と更新日時だけを書く`() = runBlocking {
        val client = clientWith(tags(29))

        assertEquals(AppResult.Ok(TagFollowWrite.FOLLOWED), repository(client).setFollowing("夕焼け", desired = true))
        val added = mapOf("followedTags" to FsValue.ArrayUnion(listOf("夕焼け")), "updatedAt" to FsValue.Time(now))
        assertEquals(listOf(FakeFirestoreWriteClient.Call("tx.update", listOf(path), added)), client.writes())
    }

    @Test
    fun `30件で含まれないタグは、書かずにLIMIT_REACHEDを返し、記録しない`() = runBlocking {
        val client = clientWith(tags(30))

        assertEquals(AppResult.Ok(TagFollowWrite.LIMIT_REACHED), repository(client).setFollowing("夕焼け", desired = true))
        assertEquals(emptyList(), client.writes())
        assertEquals(emptyList(), analytics.errors)
    }

    @Test
    fun `31件で含まれないタグも、書かずにLIMIT_REACHEDを返す`() = runBlocking {
        val client = clientWith(tags(31))

        assertEquals(AppResult.Ok(TagFollowWrite.LIMIT_REACHED), repository(client).setFollowing("夕焼け", desired = true))
        assertEquals(emptyList(), client.writes())
    }

    @Test
    fun `30件に含まれるタグは、書かずにFOLLOWEDを返す`() = runBlocking {
        val client = clientWith(tags(30))

        assertEquals(AppResult.Ok(TagFollowWrite.FOLLOWED), repository(client).setFollowing("t30", desired = true))
        assertEquals(emptyList(), client.writes())
    }

    @Test
    fun `大文字小文字・全角半角・前後の空白が違うタグは別のタグとして、変えずに足す`() = runBlocking {
        for (tag in listOf("sky", "ＳＫＹ", " Sky", "Sky ")) {
            val client = clientWith(listOf("Sky"))

            assertEquals(AppResult.Ok(TagFollowWrite.FOLLOWED), repository(client).setFollowing(tag, desired = true))
            assertEquals(FsValue.ArrayUnion(listOf(tag)), client.writes().single().data?.get("followedTags"))
        }
    }

    @Test
    fun `文字列でない要素は、含まれるかの判定では無視し、件数には数える`() = runBlocking {
        val full = clientWith(tags(28) + listOf(42L, null))
        assertEquals(AppResult.Ok(TagFollowWrite.LIMIT_REACHED), repository(full).setFollowing("42", desired = true))
        assertEquals(emptyList(), full.writes())

        val room = clientWith(listOf(42L, null))
        assertEquals(AppResult.Ok(TagFollowWrite.FOLLOWED), repository(room).setFollowing("42", desired = true))
        assertEquals(1, room.writes().size)
    }

    @Test
    fun `followedTagsが配列でなければ、0件とみなして足す`() = runBlocking {
        for (broken in listOf(null, "夕焼け", 3L)) {
            val client = clientWith(broken)
            assertEquals(AppResult.Ok(TagFollowWrite.FOLLOWED), repository(client).setFollowing("夕焼け", desired = true), "followedTags=$broken")
            assertEquals(1, client.writes().size, "followedTags=$broken")
        }
    }

    // ── フォローを変えた回数 ──

    @Test
    fun `フォローを変えた回数は、フォローと解除の成功で1つずつ進み、上限と失敗では進まない`() = runBlocking {
        repository(clientWith(tags(1))).setFollowing("夕焼け", desired = true)
        assertEquals(1L, edits.revision.value, "フォロー")
        repository(clientWith(tags(1))).setFollowing("t1", desired = false)
        assertEquals(2L, edits.revision.value, "解除")

        repository(clientWith(tags(30))).setFollowing("夕焼け", desired = true)
        assertEquals(2L, edits.revision.value, "上限")
        repository(FakeFirestoreWriteClient()).setFollowing("夕焼け", desired = true)
        assertEquals(2L, edits.revision.value, "自分の文書が無い")
        repository(signedInUid = null).setFollowing("夕焼け", desired = true)
        assertEquals(2L, edits.revision.value, "未ログイン")
    }

    // ── 解除 ──

    @Test
    fun `解除は、1件の削除と更新日時だけを書く`() = runBlocking {
        val client = clientWith(tags(31))

        assertEquals(AppResult.Ok(TagFollowWrite.UNFOLLOWED), repository(client).setFollowing("t1", desired = false))
        val removed = mapOf("followedTags" to FsValue.ArrayRemove(listOf("t1")), "updatedAt" to FsValue.Time(now))
        assertEquals(listOf(FakeFirestoreWriteClient.Call("tx.update", listOf(path), removed)), client.writes())
    }

    // ── 失敗 ──

    @Test
    fun `usersの文書が無ければ、作らずにNotFoundを返して1回だけ記録する`() = runBlocking {
        val client = FakeFirestoreWriteClient()

        assertEquals(AppResult.Err(AppError.NotFound), repository(client).setFollowing("夕焼け", desired = true))
        assertEquals(AppResult.Err(AppError.NotFound), repository(client).setFollowing("夕焼け", desired = false))
        assertEquals(emptyList(), client.writes())
        assertEquals(
            listOf(
                RecordingAnalytics.LoggedError(AppError.NotFound, "TagFollowRepository.follow"),
                RecordingAnalytics.LoggedError(AppError.NotFound, "TagFollowRepository.unfollow"),
            ),
            analytics.errors,
        )
    }

    @Test
    fun `上限を確かめる取り直しに失敗したら、書かずに失敗を返して記録する`() = runBlocking {
        val client = clientWith(tags(1)).apply {
            failOn = "tx.get"
            failure = FirestoreWriteFailure(AppError.Network, RuntimeException("偽物の通信断"))
        }

        assertEquals(AppResult.Err(AppError.Network), repository(client).setFollowing("夕焼け", desired = true))
        assertEquals(emptyList(), client.writes())
        assertEquals(listOf(RecordingAnalytics.LoggedError(AppError.Network, "TagFollowRepository.follow")), analytics.errors)
    }

    @Test
    fun `FOLLOWが無効なら、Firebaseに届かず、記録は入口の1件だけ`() = runBlocking {
        val client = clientWith(tags(1))
        val repository = repository(client, enabled = ALL_WRITES_ENABLED - WriteCapability.FOLLOW)
        val blocked = AppResult.Err(AppError.WriteBlocked(WriteCapability.FOLLOW))

        assertEquals(blocked, repository.setFollowing("夕焼け", desired = true))
        assertEquals(blocked, repository.setFollowing("t1", desired = false))
        assertEquals(emptyList(), client.attempts)
        assertEquals(2, analytics.errors.size, "1 回の操作で 1 件のはず: ${analytics.errors}")
    }

    @Test
    fun `ログインしていなければ、書き込みは届かずに記録し、読み取りは読まずに記録もしない`() = runBlocking {
        val client = clientWith(tags(1))
        val reader = FakeFirestoreReader()
        val repository = repository(client, reader, signedInUid = null)

        assertEquals(AppResult.Err(AppError.PermissionDenied), repository.isFollowing("夕焼け"))
        assertEquals(emptyList(), analytics.errors)
        assertEquals(AppResult.Err(AppError.PermissionDenied), repository.setFollowing("夕焼け", desired = true))
        assertEquals(listOf("TagFollowRepository.follow"), analytics.errors.map { it.context })
        assertEquals(emptyList(), client.attempts)
        assertEquals(emptyList(), reader.gets)
    }

    // ── 読み取り ──

    @Test
    fun `フォロー状態は自分のusersをサーバーから読み、完全一致で決める`() = runBlocking {
        val reader = FakeFirestoreReader(documents = mapOf(path to AppResult.Ok(user(listOf(42L, "Sky")))))
        val repository = repository(reader = reader)

        assertEquals(AppResult.Ok(true), repository.isFollowing("Sky"))
        for (tag in listOf("sky", "Ｓky", "Sky ", "42")) assertEquals(AppResult.Ok(false), repository.isFollowing(tag), tag)
        assertEquals(setOf(path to ReadSource.SERVER), reader.gets.map { it.first.path to it.second }.toSet())
    }

    @Test
    fun `文書や項目が無い・配列でないときは、未フォローとする`() = runBlocking {
        assertEquals(AppResult.Ok(false), repository().isFollowing("Sky"))
        for (broken in listOf(null, "Sky")) {
            val reader = FakeFirestoreReader(documents = mapOf(path to AppResult.Ok(user(broken))))
            assertEquals(AppResult.Ok(false), repository(reader = reader).isFollowing("Sky"), "followedTags=$broken")
        }
    }

    @Test
    fun `フォロー状態を読めなければ、未フォローにせず失敗を返す`() = runBlocking {
        val reader = FakeFirestoreReader(documents = mapOf(path to AppResult.Err(AppError.Network)))

        assertEquals(AppResult.Err(AppError.Network), repository(reader = reader).isFollowing("Sky"))
        assertEquals(emptyList(), analytics.errors)
    }
}
