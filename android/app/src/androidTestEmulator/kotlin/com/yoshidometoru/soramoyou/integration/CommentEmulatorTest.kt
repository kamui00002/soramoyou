// ⭐️ コメントの読み書きが、リポジトリの rules を通る（断られる）ことと、割り込まれたときの動きを確かめる結合テスト（Kiro android-comments 3）
package com.yoshidometoru.soramoyou.integration

import android.util.Log
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.yoshidometoru.soramoyou.SoramoyouApplication
import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.WriteCapability
import com.yoshidometoru.soramoyou.data.remote.RawDocument
import com.yoshidometoru.soramoyou.data.remote.write.DocRef
import com.yoshidometoru.soramoyou.data.remote.write.FirestoreWriteGateway
import com.yoshidometoru.soramoyou.data.remote.write.TxScope
import com.yoshidometoru.soramoyou.data.repository.COMMENT_ID_TAKEN
import com.yoshidometoru.soramoyou.data.repository.CommentDeleteResult
import com.yoshidometoru.soramoyou.data.repository.CommentSendResult
import com.yoshidometoru.soramoyou.data.repository.CommentSubmission
import com.yoshidometoru.soramoyou.data.repository.DefaultCommentRepository
import com.yoshidometoru.soramoyou.di.AppContainer
import java.time.Instant
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

/**
 * 実行の前に、開発機で `android/tools/start-firebase-emulators.sh` を起動しておく。
 *
 * 書くのはアプリの部品（[DefaultCommentRepository]）、結果を確かめるのは管理者の口（[EmulatorBackend]）。
 * 分かるのはエミュレータの返事まで。本番のサーバーの返事と、本番に複合インデックスがあるかは、このテストでは分からない。
 */
@RunWith(AndroidJUnit4::class)
class CommentEmulatorTest {

    private val container: AppContainer =
        ApplicationProvider.getApplicationContext<SoramoyouApplication>().container

    private val post = PostId("POST")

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

    // ── 送信 ──

    @Test
    fun 送信は文書と件数の1を足し_同じIDで2回送っても1件のまま() = runBlocking {
        val me = createAccount()
        seedPost(OTHER)

        assertTrue(repository().send(submission()).ok() is CommentSendResult.Created)
        val written = requireNotNull(comment()) { "コメントが作られていない" }
        assertEquals(setOf("userId", "postId", "content", "createdAt"), written.keys().asSequence().toSet())
        assertEquals(me.value, written.str("userId"))
        assertEquals(1, count())

        assertTrue(repository().send(submission(createdAt = NOW.plusSeconds(60))).ok() is CommentSendResult.AlreadyThere)
        assertEquals("書き直さない", written.optJSONObject("createdAt")?.toString(), comment()?.optJSONObject("createdAt")?.toString())
        assertEquals("文書は 1 件", 1, EmulatorBackend.listDocuments(COMMENTS).size)
        assertEquals("件数は +1 のまま", 1, count())
    }

    @Test
    fun 投稿が無いか件数の項目が無いときは送信に失敗し_コメントの文書も無い() = runBlocking {
        createAccount()
        val gone = repository().send(submission())
        assertTrue("$gone", gone is AppResult.Err)
        assertNull(comment())

        seedPost(OTHER, comments = null)
        assertEquals(AppResult.Err(AppError.PermissionDenied), repository().send(submission()))
        assertNull(comment())
        assertNull("件数の項目を足していない", EmulatorBackend.readFields(POSTS, post.value)?.opt("commentsCount"))
    }

    /** 設計の見込み：無い投稿の `get` は、`null` でなく権限の拒否になる。 */
    @Test
    fun 無い投稿をトランザクションの中で読むと権限の拒否になる() = runBlocking {
        createAccount()
        val result = container.firestoreWriteGateway.transaction(WriteCapability.COMMENT) { get(DocRef.post(post)) == null }
        Log.i(LOG_TAG, "無い投稿の get: $result")
        assertEquals(AppResult.Err(AppError.PermissionDenied), result)
    }

    /** 設計の見込み：読んで無かった文書への作成は、割り込まれても上書きにならない。 */
    @Test
    fun 読んだ直後に同じIDで割り込まれても_先に入った文書を書き換えない() = runBlocking {
        val me = createAccount()
        seedPost(OTHER)
        for (injectedContent in listOf("先に入った別の文", CONTENT)) {
            var injections = 0
            val seen = mutableListOf<Boolean>()
            val racing = AfterReadGateway(container.firestoreWriteGateway) { ref, document ->
                if (ref == DocRef.comment(ID)) {
                    seen += document != null
                    if (injections == 0) {
                        seedComment(me, content = injectedContent)
                        injections++
                    }
                }
            }
            val result = withTimeout(RACE_TIMEOUT_MS) { repository(racing).send(submission()) }
            Log.i(LOG_TAG, "割り込み（$injectedContent）: seen=$seen result=$result")

            assertEquals("割り込む前は無かった", false, seen.first())
            assertEquals(1, injections)
            assertEquals(injectedContent, comment()?.str("content"))
            assertEquals("残ったのは割り込んだ側", INJECTED_AT, comment()?.optJSONObject("createdAt")?.optString("timestampValue"))
            assertEquals("件数は動かない", 0, count())
            if (injectedContent == CONTENT) {
                assertTrue("$result", result.ok() is CommentSendResult.AlreadyThere)
            } else {
                assertEquals(AppResult.Err(COMMENT_ID_TAKEN), result)
            }
            EmulatorBackend.remove(COMMENTS, ID)
        }
    }

    // ── 一覧 ──

    @Test
    fun 二十一件目は続きのページで届き_重なりも抜けも無い() = runBlocking {
        val me = createAccount()
        val ids = (0 until 21).map { "c-%02d".format(it) }
        EmulatorBackend.seedMany(COMMENTS, ids.mapIndexed { i, id -> id to commentJson(me, CONTENT, "2026-10-14T00:%02d:00Z".format(59 - i)) })

        val first = repository().page(post, after = null).ok()
        assertEquals(ids.take(20), first.comments.map { it.id })
        assertEquals(false, first.reachedEnd)
        val second = repository().page(post, after = first.next).ok()
        assertEquals(ids.drop(20), second.comments.map { it.id })
        assertEquals(true, second.reachedEnd)
    }

    // ── 削除 ──

    @Test
    fun 書いた人は自分のコメントを消せて_件数が1減る() = runBlocking {
        val me = createAccount()
        seedPost(OTHER, comments = 2)
        seedComment(me)
        assertDeleted(CommentDeleteResult.COUNTED, count = 1)
    }

    @Test
    fun 投稿の持ち主は他人のコメントを消せて_件数が1減る() = runBlocking {
        val me = createAccount()
        seedPost(me, comments = 2)
        seedComment(OTHER)
        assertDeleted(CommentDeleteResult.COUNTED, count = 1)
    }

    @Test
    fun 第三者はコメントを消せず_文書も件数も変わらない() = runBlocking {
        createAccount()
        seedPost(OTHER, comments = 2)
        seedComment(OTHER)
        assertEquals(AppResult.Err(AppError.PermissionDenied), repository().delete(post, ID))
        assertNotNull(comment())
        assertEquals(2, count())
    }

    @Test
    fun 投稿が無くても_自分のコメントは消せる() = runBlocking {
        val me = createAccount()
        seedComment(me)
        assertEquals(AppResult.Ok(CommentDeleteResult.ONLY_COMMENT), repository().delete(post, ID))
        assertNull(comment())
        assertNull("投稿を作らない", EmulatorBackend.readFields(POSTS, post.value))
    }

    @Test
    fun いいねの数の項目が無い古い投稿では_コメントだけを消す() = runBlocking {
        val me = createAccount()
        seedPost(OTHER, comments = 2, likes = null)
        seedComment(me)
        assertDeleted(CommentDeleteResult.ONLY_COMMENT, count = 2)
    }

    @Test
    fun もう無いコメントでは件数を変えない() = runBlocking {
        createAccount()
        seedPost(OTHER, comments = 2)
        assertDeleted(CommentDeleteResult.GONE, count = 2)
    }

    private suspend fun assertDeleted(expected: CommentDeleteResult, count: Int) {
        assertEquals(AppResult.Ok(expected), repository().delete(post, ID))
        assertNull("コメントは残っていない", comment())
        assertEquals(count, count())
    }

    // ── 下ごしらえ ──

    private fun repository(gateway: FirestoreWriteGateway = container.firestoreWriteGateway) = DefaultCommentRepository(
        gateway, container.firestoreReader, container.analytics, container.inFlightWrites, container.remoteImageUrls, container.currentUid,
    )

    /** トランザクションの中で読んだ直後に、割り込む口を付けた入口。 */
    private class AfterReadGateway(
        private val delegate: FirestoreWriteGateway,
        private val afterRead: (DocRef, RawDocument?) -> Unit,
    ) : FirestoreWriteGateway by delegate {
        override suspend fun <T> transaction(cap: WriteCapability, block: suspend TxScope.() -> T): AppResult<T> =
            delegate.transaction(cap) { Scope(this).block() }

        private inner class Scope(private val tx: TxScope) : TxScope by tx {
            override suspend fun get(ref: DocRef): RawDocument? = tx.get(ref).also { afterRead(ref, it) }
        }
    }

    private suspend fun createAccount(): Uid = container.authRepository.createEmailAccount("comment@example.com", "pass1234").ok()

    private fun <T> AppResult<T>.ok(): T = (this as? AppResult.Ok)?.value ?: error("成功のはずが $this")

    private fun submission(createdAt: Instant = NOW) = CommentSubmission(ID, post, CONTENT, createdAt)

    private fun comment(): JSONObject? = EmulatorBackend.readFields(COMMENTS, ID)

    private fun count(): Int? = EmulatorBackend.readFields(POSTS, post.value)?.optJSONObject("commentsCount")?.optString("integerValue")?.toInt()

    private fun JSONObject.str(key: String): String? = optJSONObject(key)?.optString("stringValue")

    private fun seedComment(author: Uid, content: String = CONTENT) = EmulatorBackend.seed(COMMENTS, ID, commentJson(author, content, INJECTED_AT))

    private fun commentJson(author: Uid, content: String, createdAt: String) =
        """"userId":{"stringValue":"${author.value}"},"postId":{"stringValue":"${post.value}"},""" +
            """"content":{"stringValue":"$content"},"createdAt":{"timestampValue":"$createdAt"}"""

    /** [comments]・[likes] が null なら、その項目を置かない。 */
    private fun seedPost(owner: Uid, comments: Int? = 0, likes: Int? = 0) = EmulatorBackend.seed(
        POSTS, post.value,
        listOfNotNull(
            """"postId":{"stringValue":"${post.value}"}""",
            """"userId":{"stringValue":"${owner.value}"}""",
            """"images":{"arrayValue":{}}""",
            """"visibility":{"stringValue":"public"}""",
            """"createdAt":{"timestampValue":"2026-10-14T00:00:00Z"}""",
            comments?.let { """"commentsCount":{"integerValue":"$it"}""" },
            likes?.let { """"likesCount":{"integerValue":"$it"}""" },
        ).joinToString(","),
    )

    private companion object {
        const val LOG_TAG = "CommentRace"
        const val COMMENTS = "comments"
        const val POSTS = "posts"
        const val ID = "COMMENT-1"
        const val CONTENT = "きれいな空"
        const val INJECTED_AT = "2026-10-14T00:00:00Z"
        const val RACE_TIMEOUT_MS = 60_000L
        val NOW: Instant = Instant.parse("2026-12-29T05:00:00Z")
        val OTHER = Uid("other-user")
    }
}
