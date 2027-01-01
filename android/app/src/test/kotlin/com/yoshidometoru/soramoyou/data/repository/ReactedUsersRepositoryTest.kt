// ⭐️ 自分の投稿にいいねした人の読み取りとまとめの単体テスト（android-reacted-users 条件 2・3・8・9。期待値は iOS の ReactedUsersViewModelTests.swift）
package com.yoshidometoru.soramoyou.data.repository

import com.google.firebase.Timestamp
import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.model.LikeView
import com.yoshidometoru.soramoyou.data.remote.RawDocument
import com.yoshidometoru.soramoyou.data.remote.read.QuerySpec
import com.yoshidometoru.soramoyou.data.remote.read.RawPage
import com.yoshidometoru.soramoyou.data.remote.read.ReadSource
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlinx.coroutines.runBlocking

class ReactedUsersRepositoryTest {

    private val me = Uid("me")
    private val reported = mutableListOf<String>()

    private fun like(user: String, post: String, at: Long) = LikeView(Uid(user), PostId(post), Instant.ofEpochSecond(at))

    private fun likeDocument(user: String, post: String, at: Long) =
        RawDocument("${user}_$post", mapOf("userId" to user, "postId" to post, "createdAt" to Timestamp(at, 0)))

    /** 公開範囲だけを持つ投稿。写真が無いので、表示用の型に変換すると落ちる。 */
    private fun post(id: String, visibility: Any? = "public") = RawDocument(id, mapOf("userId" to "me", "visibility" to visibility))

    private fun page(vararg documents: RawDocument): AppResult<RawPage> = AppResult.Ok(RawPage(documents.toList(), cursor = null))

    private fun load(reader: FakeFirestoreReader) = runBlocking { DefaultReactedUsersRepository(reader) { reported += it }.load(me) }

    private fun ids(vararg documents: RawDocument) = reactionTargetsOf(documents.toList()).map { it.value }

    // ── まとめ ──

    @Test
    fun `同じ人は1人にまとめて件数を数える`() {
        val users = reactedUsersOf(listOf(like("userA", "p1", 100), like("userA", "p2", 200), like("userB", "p1", 150)), me)
        assertEquals(mapOf("userA" to 2, "userB" to 1), users.associate { it.uid.value to it.reactionCount })
    }

    @Test
    fun `自分のいいねは除く`() {
        assertEquals(listOf(Uid("userA")), reactedUsersOf(listOf(like("me", "p1", 300), like("userA", "p1", 100)), me).map { it.uid })
    }

    @Test
    fun `最後にいいねした日時の新しい順に並べ、1人の日時は最新のものにする`() {
        val users = reactedUsersOf(
            listOf(like("old", "p1", 100), like("newest", "p2", 900), like("middle", "p3", 500), like("old", "p4", 50)),
            me,
        )
        assertEquals(listOf("newest", "middle", "old"), users.map { it.uid.value })
        assertEquals(Instant.ofEpochSecond(100), users.last().latestReactedAt)
    }

    @Test
    fun `同じ日時はuidの昇順に並べる`() {
        val users = reactedUsersOf(listOf(like("zzz", "p1", 100), like("aaa", "p2", 100), like("mmm", "p3", 100)), me)
        assertEquals(listOf("aaa", "mmm", "zzz"), users.map { it.uid.value })
    }

    @Test
    fun `いいねが無ければ空`() {
        assertEquals(emptyList(), reactedUsersOf(emptyList(), me))
    }

    // ── 対象の投稿 ──

    @Test
    fun `対象は非公開を除いた先頭の30件`() {
        // 交互に並べる。非公開を後ろにまとめると、除かなくても先頭の 30 件が公開のままになる
        val posts = (0 until 40).flatMap { listOf(post("pub$it"), post("priv$it", "private")) }
        assertEquals(List(30) { "pub$it" }, ids(*posts.toTypedArray()))
    }

    @Test
    fun `フォロワー限定と、公開範囲が無い・知らない値・型の違う投稿は対象に入れる`() {
        assertEquals(
            listOf("followers", "missing", "unknown", "number"),
            ids(post("followers", "followers"), post("missing", null), post("unknown", "friends"), post("number", 1L), post("private", "private")),
        )
    }

    // ── 読み取り ──

    @Test
    fun `自分の投稿、その投稿へのいいね、の順にサーバーから読む`() {
        val reader = FakeFirestoreReader(
            pages = listOf(
                page(post("p1"), post("p2", "followers")),
                page(likeDocument("userA", "p1", 100), likeDocument("userB", "p2", 200), likeDocument("me", "p1", 300)),
            ),
        )
        val expected = ReactedUsers(
            users = listOf(ReactedUser(Uid("userB"), 1, Instant.ofEpochSecond(200)), ReactedUser(Uid("userA"), 1, Instant.ofEpochSecond(100))),
            postWindow = 2,
            likeCount = 3,
        )
        assertEquals(AppResult.Ok(expected), load(reader))
        assertEquals(
            listOf<Pair<QuerySpec, ReadSource>>(
                QuerySpec.OwnPosts(me, after = null) to ReadSource.SERVER,
                QuerySpec.LikesOnPosts(listOf(PostId("p1"), PostId("p2"))) to ReadSource.SERVER,
            ),
            reader.queries,
        )
    }

    @Test
    fun `投稿が無いか全部非公開なら、いいねを読まずに0人とする`() {
        listOf(page(), page(post("p1", "private"))).forEach { posts ->
            val reader = FakeFirestoreReader(pages = listOf(posts))
            assertEquals(AppResult.Ok(ReactedUsers(emptyList(), postWindow = 0, likeCount = 0)), load(reader))
            assertEquals(1, reader.queries.size)
        }
    }

    @Test
    fun `日時の無いいいねは数えず理由を記録するが、読んだ件数には入れる`() {
        val broken = RawDocument("userB_p1", mapOf("userId" to "userB", "postId" to "p1"))
        val reader = FakeFirestoreReader(pages = listOf(page(post("p1")), page(likeDocument("userA", "p1", 100), broken)))
        val expected = ReactedUsers(listOf(ReactedUser(Uid("userA"), 1, Instant.ofEpochSecond(100))), postWindow = 1, likeCount = 2)
        assertEquals(AppResult.Ok(expected), load(reader))
        assertEquals(listOf("malformedLike"), reported)
    }

    @Test
    fun `投稿かいいねを読めなければ失敗を返す`() {
        val failure = AppResult.Err(AppError.Network)
        assertEquals<AppResult<ReactedUsers>>(failure, load(FakeFirestoreReader(pages = listOf(failure))))
        assertEquals<AppResult<ReactedUsers>>(failure, load(FakeFirestoreReader(pages = listOf(page(post("p1")), failure))))
    }
}
