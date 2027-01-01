// ⭐️ 組4（あなた向け・反応してくれた人・お気に入り・コメント）の 5 つの読み取りの形が、リポジトリの rules を通り、続きで抜けも重なりも無いことを確かめる結合テスト
package com.yoshidometoru.soramoyou.integration

import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.yoshidometoru.soramoyou.SoramoyouApplication
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.remote.read.QuerySpec
import com.yoshidometoru.soramoyou.data.remote.read.RawCursor
import com.yoshidometoru.soramoyou.data.remote.read.RawPage
import com.yoshidometoru.soramoyou.di.AppContainer
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

/**
 * 実行の前に、開発機で `android/tools/start-firebase-emulators.sh` を起動しておく。
 *
 * 日時は全部の文書で同じにする。ページの境目に同じ日時の文書があっても、続きで抜けたり重なったりしないことを、これで見る。
 * 複合インデックスが足りているかは、エミュレータでは分からない（無くても通る）。それは QuerySpecIndexTest が見る。
 */
@RunWith(AndroidJUnit4::class)
class Group4ReadEmulatorTest {

    private val container: AppContainer =
        ApplicationProvider.getApplicationContext<SoramoyouApplication>().container

    @Before
    fun resetEmulator() = runBlocking {
        container.authRepository.signOut()
        EmulatorBackend.reset()
        EmulatorBackend.resetAuth()
    }

    @After
    fun signOut() = runBlocking {
        container.authRepository.signOut()
        Unit
    }

    @Test
    fun 三十人の公開投稿は公開の分だけが読め_21件目は続きで届く() = runBlocking {
        createAccount()
        val uids = List(QuerySpec.MAX_ANY_OF) { Uid("u$it") }
        EmulatorBackend.seedMany("posts", ids("p", 21).mapIndexed { i, id -> id to post(uids[i], "public") } + ("hidden" to post(uids[0], "private")))
        EmulatorBackend.seed("posts", "stranger", post(Uid("stranger"), "public"))

        assertPages(ids("p", 21), firstPage = 20) { after -> QuerySpec.PublicPostsByUsers(uids, after) }
    }

    @Test
    fun 三十個のタグのどれかが付いた公開投稿は公開の分だけが読め_21件目は続きで届く() = runBlocking {
        createAccount()
        val tags = List(QuerySpec.MAX_ANY_OF) { "tag$it" }
        EmulatorBackend.seedMany(
            "posts",
            ids("p", 21).mapIndexed { i, id -> id to post(Uid("u1"), "public", tag = tags[i]) } +
                ("hidden" to post(Uid("u1"), "private", tag = tags[0])) +
                ("other" to post(Uid("u1"), "public", tag = "別のタグ")),
        )

        assertPages(ids("p", 21), firstPage = 20) { after -> QuerySpec.PublicPostsByTags(tags, after) }
    }

    @Test
    fun 三十件の投稿へのいいねだけが読める() = runBlocking {
        createAccount()
        val postIds = List(QuerySpec.MAX_ANY_OF) { PostId("post$it") }
        EmulatorBackend.seedMany("likes", postIds.map { "liker_${it.value}" to reaction("liker", it.value) } + ("liker_other" to reaction("liker", "other")))

        val page = read(QuerySpec.LikesOnPosts(postIds))
        assertEquals(postIds.map { "liker_${it.value}" }.toSet(), page.documents.map { it.id }.toSet())
    }

    @Test
    fun 反応してくれた人は_フォロワー限定を含み非公開を除いた自分の投稿へのいいねから_人ごとにまとまる() = runBlocking {
        val me = createAccount()
        EmulatorBackend.seedMany(
            "posts",
            listOf("open" to post(me, "public"), "limited" to post(me, "followers"), "closed" to post(me, "private"), "theirs" to post(Uid("u1"), "public")),
        )
        val likes = listOf("u1" to "open", "u1" to "limited", "u2" to "limited", me.value to "open", "u3" to "closed", "u3" to "theirs")
        EmulatorBackend.seedMany("likes", likes.map { (user, postId) -> "${user}_$postId" to reaction(user, postId) })

        val found = when (val result = container.reactedUsersRepository.load(me)) {
            is AppResult.Ok -> result.value
            is AppResult.Err -> throw AssertionError("読めない: ${result.error}")
        }
        assertEquals(listOf("u1" to 2, "u2" to 1), found.users.map { it.uid.value to it.reactionCount })
        assertEquals(2, found.postWindow)
        assertEquals(4, found.likeCount)
    }

    @Test
    fun 自分のお気に入りは_31件目が続きで届く() = runBlocking {
        val me = createAccount()
        EmulatorBackend.seedMany("users/${me.value}/favorites", ids("f", 31).map { it to """"postId":{"stringValue":"$it"},$CREATED_AT""" })

        assertPages(ids("f", 31), firstPage = 30) { after -> QuerySpec.Favorites(me, after) }
    }

    @Test
    fun 投稿のコメントは_その投稿の分だけが読め_21件目は続きで届く() = runBlocking {
        createAccount()
        EmulatorBackend.seedMany("comments", ids("c", 21).map { it to reaction("u1", "P1") } + ("other" to reaction("u1", "P2")))

        assertPages(ids("c", 21), firstPage = 20) { after -> QuerySpec.Comments(PostId("P1"), after) }
    }

    /** 2 ページで [expected] が 1 回ずつ届き、1 ページ目は [firstPage] 件であることを確かめる。 */
    private suspend fun assertPages(expected: List<String>, firstPage: Int, spec: (RawCursor?) -> QuerySpec) {
        val first = read(spec(null))
        assertEquals("1 ページ目の件数", firstPage, first.documents.size)
        val second = read(spec(requireNotNull(first.cursor)))
        // 並べ直してから比べる（重なりがあれば件数が増え、抜けがあれば減る）
        assertEquals(expected.sorted(), (first.documents + second.documents).map { it.id }.sorted())
    }

    private suspend fun read(spec: QuerySpec): RawPage = when (val result = container.firestoreReader.query(spec)) {
        is AppResult.Ok -> result.value
        is AppResult.Err -> throw AssertionError("読めない: ${spec::class.simpleName} ${result.error}")
    }

    private fun ids(prefix: String, count: Int): List<String> = List(count) { "$prefix$it" }

    private fun post(author: Uid, visibility: String, tag: String = "空"): String =
        """"userId":{"stringValue":"${author.value}"},"visibility":{"stringValue":"$visibility"},""" +
            """"hashtags":{"arrayValue":{"values":[{"stringValue":"$tag"}]}},$CREATED_AT"""

    private fun reaction(author: String, postId: String): String =
        """"userId":{"stringValue":"$author"},"postId":{"stringValue":"$postId"},$CREATED_AT"""

    private suspend fun createAccount(): Uid = when (val result = container.authRepository.createEmailAccount(EMAIL, PASSWORD)) {
        is AppResult.Ok -> result.value
        is AppResult.Err -> throw AssertionError("アカウントを作れない: ${result.error}")
    }

    private companion object {
        const val EMAIL = "follow@example.com"
        const val PASSWORD = "pass1234"
        const val CREATED_AT = """"createdAt":{"timestampValue":"2026-12-29T00:00:00Z"}"""
    }
}
