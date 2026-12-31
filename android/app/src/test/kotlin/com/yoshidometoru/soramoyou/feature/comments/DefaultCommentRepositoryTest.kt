// ⭐️ コメントの読み書きの単体テスト（android-comments 要件 1・3・4・7・10.6）
package com.yoshidometoru.soramoyou.feature.comments

import com.google.firebase.Timestamp
import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.WriteCapability
import com.yoshidometoru.soramoyou.contract.document.AllowListShapeValidator
import com.yoshidometoru.soramoyou.data.remote.RawDocument
import com.yoshidometoru.soramoyou.data.remote.read.FirestoreReader
import com.yoshidometoru.soramoyou.data.remote.read.QuerySpec
import com.yoshidometoru.soramoyou.data.remote.read.RawCursor
import com.yoshidometoru.soramoyou.data.remote.read.RawPage
import com.yoshidometoru.soramoyou.data.remote.read.ReadSource
import com.yoshidometoru.soramoyou.data.remote.read.RemoteImageUrlPolicy
import com.yoshidometoru.soramoyou.data.remote.write.DefaultFirestoreWriteGateway
import com.yoshidometoru.soramoyou.data.remote.write.DocRef
import com.yoshidometoru.soramoyou.data.remote.write.FakeStorageWriteClient
import com.yoshidometoru.soramoyou.data.remote.write.FirestoreWriteGateway
import com.yoshidometoru.soramoyou.data.remote.write.FixedWriteGate
import com.yoshidometoru.soramoyou.data.remote.write.RecordingAnalytics
import com.yoshidometoru.soramoyou.data.repository.ALL_WRITES_ENABLED
import com.yoshidometoru.soramoyou.data.repository.COMMENT_ID_TAKEN
import com.yoshidometoru.soramoyou.data.repository.CommentDeleteResult
import com.yoshidometoru.soramoyou.data.repository.CommentPage
import com.yoshidometoru.soramoyou.data.repository.CommentSendResult
import com.yoshidometoru.soramoyou.data.repository.CommentSubmission
import com.yoshidometoru.soramoyou.data.repository.CommentView
import com.yoshidometoru.soramoyou.data.repository.DefaultCommentRepository
import com.yoshidometoru.soramoyou.data.repository.FakeFirestoreReader
import com.yoshidometoru.soramoyou.data.repository.InFlightWrites
import com.yoshidometoru.soramoyou.platform.ParamValue
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout

/** 本物の書き込みの入口と本物の契約の上で動かす。偽物は、サーバー（[FakeCommentServer]）と読み取りの入口だけ。 */
class DefaultCommentRepositoryTest {

    private val me = Uid("ME")
    private val p = PostId("P")
    private val post = "posts/P"
    private val comment = "comments/C"
    private val now: Instant = Instant.parse("2026-12-29T05:00:00.000000007Z")
    private val photo = FakeStorageWriteClient.urlOf("users/ME/profile.jpg")
    private val analytics = RecordingAnalytics()
    private val inFlight = InFlightWrites()
    private var signedIn: Uid? = me
    private val submission = CommentSubmission("C", p, "きれいな空", now)

    private fun gateway(server: FakeCommentServer, enabled: Set<WriteCapability> = ALL_WRITES_ENABLED): FirestoreWriteGateway =
        DefaultFirestoreWriteGateway(FixedWriteGate(enabled), AllowListShapeValidator, server, analytics) { signedIn }

    private fun repository(
        server: FakeCommentServer = FakeCommentServer(),
        reader: FirestoreReader = profile("displayName" to "そら", "photoURL" to photo),
        gateway: FirestoreWriteGateway = gateway(server),
    ) = DefaultCommentRepository(gateway, reader, analytics, inFlight, RemoteImageUrlPolicy.PRODUCTION) { signedIn }

    private fun profile(vararg data: Pair<String, Any?>) =
        FakeFirestoreReader(documents = mapOf("users/ME" to AppResult.Ok(RawDocument("ME", mapOf(*data)))))

    private fun postWith(count: Any?) = post to mapOf("userId" to "OWNER", "commentsCount" to count, "likesCount" to 0L)

    private fun stored(content: String = submission.content, userId: String = "ME", postId: String = "P", vararg more: Pair<String, Any?>) =
        mapOf("userId" to userId, "postId" to postId, "content" to content, "createdAt" to Timestamp(100, 5)) + more

    private fun FakeCommentServer.count() = documents.getValue(post)["commentsCount"]

    private fun contexts() = analytics.errors.map { it.context }

    // ── 1 ページ（要件 1.1・1.7・1.12・1.14・1.19・1.20）──

    private fun page(documents: List<RawDocument>): CommentPage {
        val reader = FakeFirestoreReader(pages = listOf(AppResult.Ok(RawPage(documents, CURSOR))))
        val result = runBlocking { repository(reader = reader).page(p, CURSOR) }
        assertEquals(listOf(QuerySpec.Comments(p, CURSOR) to ReadSource.SERVER), reader.queries.toList<Any>())
        return assertIs<AppResult.Ok<CommentPage>>(result).value
    }

    private fun documents(count: Int) = List(count) { RawDocument("c$it", stored()) }

    @Test
    fun `続きの有無と起点は、壊れた1件も含めて届いた数で決める`() {
        for ((count, reachedEnd) in listOf(0 to true, 19 to true, 20 to false)) {
            val page = page(documents(count))
            assertEquals(listOf(count, 0, reachedEnd, CURSOR), listOf(page.comments.size, page.skipped, page.reachedEnd, page.next))
        }
        val withBroken = page(documents(19) + RawDocument("broken", emptyMap()))
        assertEquals(listOf(19, 1, false), listOf(withBroken.comments.size, withBroken.skipped, withBroken.reachedEnd))
    }

    @Test
    fun `必須の3項目のどれかが無いか文字列でない1件だけを飛ばし、1件ずつ計測する`() {
        val broken = listOf("userId", "postId", "content").flatMap { key -> listOf(stored() - key, stored() + (key to 3L)) }
        val page = page(broken.mapIndexed { index, data -> RawDocument("b$index", data) } + documents(1))

        assertEquals(listOf("c0"), page.comments.map { it.id })
        assertEquals(6, page.skipped)
        assertEquals(List(6) { "comment_decode_failed" }, analytics.events.map { it.name.value })
        assertEquals(
            List(6) { mapOf<String, ParamValue>("path" to ParamValue.S("comments/b$it"), "error" to ParamValue.S("missingRequiredFields")) },
            analytics.events.map { it.params },
        )
    }

    @Test
    fun `日時でない時刻と、許さないアイコンのURLは、その項目だけを落とす`() {
        val whole = stored(more = arrayOf("authorName" to "そら", "authorPhotoURL" to photo))
        assertEquals(
            CommentView("a", me, submission.content, Instant.ofEpochSecond(100, 5), "そら", photo),
            page(listOf(RawDocument("a", whole))).comments.single(),
        )
        for (createdAt in listOf("2026", 5L, null)) {
            assertNull(page(listOf(RawDocument("a", whole + ("createdAt" to createdAt)))).comments.single().createdAt)
        }
        for (url in listOf("https://example.com/a.jpg", "", 1L, null)) {
            assertNull(page(listOf(RawDocument("a", whole + ("authorPhotoURL" to url)))).comments.single().authorPhotoUrl)
        }
        assertEquals(emptyList(), analytics.events)
    }

    @Test
    fun `読み取りの失敗は0件にせず、記録は呼んだ側に任せる`() = runBlocking {
        val reader = FakeFirestoreReader(pages = listOf(AppResult.Err(AppError.Network)))
        assertEquals(AppResult.Err(AppError.Network), repository(reader = reader).page(p, null))
        assertEquals(emptyList(), analytics.errors)
    }

    // ── 送信（要件 3）──

    @Test
    fun `コメントの作成と件数の+1を1回で書き、書いた物を返す`() = runBlocking {
        val server = FakeCommentServer(postWith(2L))
        val reader = profile("displayName" to " そら ", "photoURL" to photo)

        val view = CommentView("C", me, "きれいな空", now, " そら ", photo)
        assertEquals(AppResult.Ok(CommentSendResult.Created(view)), repository(server, reader).send(submission))
        assertEquals(listOf(listOf("create $comment", "update $post")), server.runs)
        assertEquals(
            mapOf<String, Any?>(
                "userId" to "ME",
                "postId" to "P",
                "content" to "きれいな空",
                "createdAt" to Timestamp(now.epochSecond, now.nano),
                "authorName" to " そら ",
                "authorPhotoURL" to photo,
            ),
            server.documents[comment],
        )
        assertEquals(3L, server.count())
        assertEquals(listOf("users/ME" to ReadSource.SERVER), reader.gets.map { it.first.path to it.second })
        assertEquals(emptyList(), analytics.errors)
    }

    @Test
    fun `名前とアイコンは、使える値だけを付ける。プロフィールを読めなくても送り、記録しない`() = runBlocking {
        val unusable = listOf(
            profile(),
            profile("displayName" to " 　", "photoURL" to "https://example.com/a.jpg"),
            profile("displayName" to 1L, "photoURL" to null),
            FakeFirestoreReader(),
            FakeFirestoreReader(documents = mapOf("users/ME" to AppResult.Err(AppError.Network))),
        )
        for (reader in unusable) {
            val server = FakeCommentServer(postWith(0L))
            assertIs<AppResult.Ok<*>>(repository(server, reader).send(submission))
            assertEquals(setOf("userId", "postId", "content", "createdAt"), server.documents.getValue(comment).keys)
        }
        assertEquals(emptyList(), analytics.errors)
    }

    @Test
    fun `同じ物がもうあれば何も書かず、サーバーの物を返す`() = runBlocking {
        val server = FakeCommentServer(postWith(3L), comment to stored(more = arrayOf("authorName" to "前の名前")))

        val existing = CommentView("C", me, "きれいな空", Instant.ofEpochSecond(100, 5), "前の名前", null)
        assertEquals(AppResult.Ok(CommentSendResult.AlreadyThere(existing)), repository(server).send(submission))
        assertEquals(listOf(emptyList()), server.runs)
        assertEquals(3L, server.count())
    }

    @Test
    fun `中身を2回動かしても、1件と+1だけになる`() = runBlocking {
        val server = FakeCommentServer(postWith(0L)).apply { rerunAfterCommit = true }

        val result = assertIs<AppResult.Ok<CommentSendResult>>(repository(server).send(submission))
        assertEquals(now, assertIs<CommentSendResult.AlreadyThere>(result.value).comment.createdAt)
        assertEquals(1L, server.count())
        assertEquals(listOf(listOf("create $comment", "update $post"), emptyList()), server.runs)
    }

    @Test
    fun `そのIDを中身の違うコメントが使っていれば、書き換えずに失敗する`() = runBlocking {
        for (other in listOf(stored(content = "別の文"), stored(userId = "OTHER"), stored(postId = "Q"))) {
            analytics.errors.clear()
            val server = FakeCommentServer(postWith(1L), comment to other)
            assertEquals(AppResult.Err(COMMENT_ID_TAKEN), repository(server).send(submission))
            assertEquals(other, server.documents[comment])
            assertEquals(1L, server.count())
            assertEquals(listOf(RecordingAnalytics.LoggedError(COMMENT_ID_TAKEN, "CommentRepository.send")), analytics.errors)
        }
    }

    @Test
    fun `投稿が無いか読めないときは、何も書かない`() = runBlocking {
        val absent = FakeCommentServer()
        assertEquals(AppResult.Err(AppError.NotFound), repository(absent).send(submission))
        val hidden = FakeCommentServer(postWith(1L)).apply { unreadable += post }
        assertEquals(AppResult.Err(AppError.PermissionDenied), repository(hidden).send(submission))

        assertFalse(comment in absent.documents || comment in hidden.documents)
        assertEquals(listOf("CommentRepository.send", "CommentRepository.send"), contexts())
    }

    @Test
    fun `未ログインか、名前を読む間に人が替わったら、入口に渡さず1回だけ記録する`() = runBlocking {
        val server = FakeCommentServer(postWith(1L))
        val switching = object : FirestoreReader by FakeFirestoreReader() {
            override suspend fun get(ref: DocRef, source: ReadSource): AppResult<RawDocument?> {
                signedIn = Uid("NEXT")
                return AppResult.Ok(null)
            }
        }
        assertEquals(AppResult.Err(AppError.PermissionDenied), repository(server, switching).send(submission))
        signedIn = null
        assertEquals(AppResult.Err(AppError.PermissionDenied), repository(server).send(submission))

        assertEquals(emptyList(), server.runs)
        assertEquals(listOf("CommentRepository.send", "CommentRepository.send"), contexts())
    }

    @Test
    fun `形の違う本文は、契約が止める`() = runBlocking {
        for (content in listOf(" ", "あ".repeat(501))) {
            val server = FakeCommentServer(postWith(1L))
            val result = repository(server).send(submission.copy(content = content))
            assertIs<AppError.ShapeViolation>(assertIs<AppResult.Err>(result).error)
            assertEquals(1, server.documents.size)
        }
        assertFalse(analytics.errors.any { "あ" in it.toString() }, "本文を記録に入れない")
    }

    // ── 削除（要件 4。設計 3 の「場面」の表）──

    private fun delete(server: FakeCommentServer) = runBlocking { repository(server).delete(p, "C") }

    @Test
    fun `ふつうは1回で消し、件数を1減らす`() {
        val server = FakeCommentServer(postWith(1L), comment to stored())
        assertEquals(AppResult.Ok(CommentDeleteResult.COUNTED), delete(server))
        assertEquals(listOf(listOf("delete $comment", "update $post")), server.runs)
        assertEquals(0L, server.count())
        assertEquals(emptyList(), analytics.errors)
    }

    @Test
    fun `件数が0以下・無い・整数でないときは、コメントだけを消す`() {
        for (count in listOf(0L, -1L, null, "3", 1.5)) {
            val server = FakeCommentServer(postWith(count), comment to stored())
            assertEquals(AppResult.Ok(CommentDeleteResult.ONLY_COMMENT), delete(server), "$count")
            assertFalse(comment in server.documents)
            assertEquals(count, server.count())
        }
        assertEquals(emptyList(), analytics.errors)
    }

    @Test
    fun `投稿を読めなければ、読まずに減らす`() {
        val server = FakeCommentServer(postWith(2L), comment to stored()).apply { unreadable += post }
        assertEquals(AppResult.Ok(CommentDeleteResult.COUNTED), delete(server))
        assertEquals(1L, server.count())
        assertEquals(emptyList(), analytics.errors)
    }

    @Test
    fun `投稿が無いか、件数の更新を断られるときは、コメントだけを消して1回記録する`() {
        val gone = FakeCommentServer(comment to stored()).apply { unreadable += post }
        val noLikesCount = FakeCommentServer(postWith(2L), comment to stored()).apply {
            refuse = { writes -> AppError.PermissionDenied.takeIf { "update $post" in writes } }
        }
        for ((server, error) in listOf(gone to AppError.NotFound, noLikesCount to AppError.PermissionDenied)) {
            analytics.errors.clear()
            assertEquals(AppResult.Ok(CommentDeleteResult.ONLY_COMMENT), delete(server))
            assertFalse(comment in server.documents)
            assertEquals(listOf(RecordingAnalytics.LoggedError(error, "CommentRepository.delete.counter_skipped")), analytics.errors)
        }
        assertEquals(2L, noLikesCount.count())
    }

    @Test
    fun `もう無いコメントでは、件数を変えない`() {
        val server = FakeCommentServer(postWith(2L))
        assertEquals(AppResult.Ok(CommentDeleteResult.GONE), delete(server))
        assertEquals(listOf(emptyList()), server.runs)
        assertEquals(2L, server.count())
    }

    @Test
    fun `コメントの削除そのものを断られたら、3回目で失敗にして1回だけ記録する`() {
        val server = FakeCommentServer(postWith(2L), comment to stored()).apply { refuse = { AppError.PermissionDenied } }
        assertEquals(AppResult.Err(AppError.PermissionDenied), delete(server))
        assertEquals(3, server.runs.size)
        assertTrue(comment in server.documents)
        assertEquals(2L, server.count())
        assertEquals(listOf("CommentRepository.delete"), contexts())
    }

    @Test
    fun `権限と不在のほかの失敗では、次の段へ進まない`() {
        for (error in listOf(AppError.Network, AppError.Unknown("ABORTED"))) {
            analytics.errors.clear()
            val server = FakeCommentServer(postWith(2L), comment to stored()).apply { refuse = { error } }
            assertEquals(AppResult.Err(error), delete(server))
            assertEquals(1, server.runs.size)
            assertEquals(listOf("CommentRepository.delete"), contexts())
        }
    }

    @Test
    fun `段が替わる前に人が替わっていたら、次の段へ進まない`() {
        for (lastRun in listOf(1, 2)) {
            signedIn = me
            val server = FakeCommentServer(postWith(2L), comment to stored())
            server.refuse = {
                if (server.runs.size == lastRun) signedIn = Uid("NEXT")
                AppError.PermissionDenied
            }
            assertEquals(AppResult.Err(AppError.PermissionDenied), delete(server))
            assertEquals(lastRun, server.runs.size)
        }
        signedIn = null
        assertEquals(AppResult.Err(AppError.PermissionDenied), delete(FakeCommentServer(postWith(2L), comment to stored())))
    }

    // ── 送信と削除に共通の守り（要件 3.17・4.11・7.1・7.4・7.7・7.8）──

    private fun server() = FakeCommentServer(postWith(2L), "comments/OLD" to stored())

    private val operations: List<suspend (DefaultCommentRepository) -> AppResult<*>> = listOf({ it.send(submission) }, { it.delete(p, "OLD") })

    @Test
    fun `コメントが無効なビルドと、退会の処理中は、何も書かない`() = runBlocking {
        for (operation in operations) {
            val disabled = server()
            val blocked = operation(repository(gateway = gateway(disabled, ALL_WRITES_ENABLED - WriteCapability.COMMENT)))
            assertEquals(AppResult.Err(AppError.WriteBlocked(WriteCapability.COMMENT)), blocked)

            val leaving = server()
            val gateway = gateway(leaving)
            val refused = gateway.exclusively(WriteCapability.ACCOUNT_DELETE) { operation(repository(gateway = gateway)) }
            assertEquals(AppResult.Err(AppError.PermissionDenied), refused)

            assertEquals(emptyList(), disabled.runs + leaving.runs)
            assertEquals(server().documents.toMap(), leaving.documents.toMap())
        }
    }

    @Test
    fun `画面を離れても最後まで書き、その間はログアウトが待つ`() = runBlocking {
        for (operation in operations) {
            val server = server()
            val entered = CompletableDeferred<Unit>()
            val release = CompletableDeferred<Unit>()
            server.beforeRun = {
                entered.complete(Unit)
                release.await()
            }
            val job = launch(start = CoroutineStart.UNDISPATCHED) { operation(repository(server)) }
            entered.await()
            job.cancel()
            val idle = launch(start = CoroutineStart.UNDISPATCHED) { inFlight.awaitIdle() }
            assertTrue(idle.isActive, "書き終わるまで待つ")

            release.complete(Unit)
            withTimeout(5_000) { idle.join() }
            assertEquals(1, server.runs.size)
            assertTrue(server.runs.single().isNotEmpty())
        }
    }

    @Test
    fun `失敗の記録に、本文・名前・uid・コメントのIDを入れない`() = runBlocking {
        for (operation in operations) {
            operation(repository(server().apply { refuse = { AppError.PermissionDenied } }))
        }
        val text = (analytics.errors + analytics.events).toString()
        assertEquals(2, analytics.errors.size)
        for (secret in listOf("きれいな空", "そら", "ME", "OLD")) assertFalse(secret in text, secret)
    }

    private companion object {
        val CURSOR = RawCursor("cursor")
    }
}
