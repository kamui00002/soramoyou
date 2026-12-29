// ⭐️ コメントの単体テストで共有する偽物（android-comments）
package com.yoshidometoru.soramoyou.feature.comments

import com.google.firebase.Timestamp
import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.document.FsDocument
import com.yoshidometoru.soramoyou.contract.document.FsValue
import com.yoshidometoru.soramoyou.data.remote.RawDocument
import com.yoshidometoru.soramoyou.data.remote.read.RawCursor
import com.yoshidometoru.soramoyou.data.remote.write.FirestoreWriteClient
import com.yoshidometoru.soramoyou.data.remote.write.FirestoreWriteFailure
import com.yoshidometoru.soramoyou.data.remote.write.TxClient
import com.yoshidometoru.soramoyou.data.repository.CommentDeleteResult
import com.yoshidometoru.soramoyou.data.repository.CommentPage
import com.yoshidometoru.soramoyou.data.repository.CommentRepository
import com.yoshidometoru.soramoyou.data.repository.CommentSendResult
import com.yoshidometoru.soramoyou.data.repository.CommentSubmission
import com.yoshidometoru.soramoyou.data.repository.CommentView
import java.time.Instant
import kotlinx.coroutines.CompletableDeferred

/**
 * 文書を持つ Firestore の偽物。トランザクションの書き込みは、中身が終わってからまとめて反映する。
 * 無い文書の更新は「無い」、無いコメントの削除は権限の拒否になる（本物のルールと同じ）。
 */
internal class FakeCommentServer(vararg documents: Pair<String, Map<String, Any?>>) : FirestoreWriteClient {
    val documents = documents.toMap().toMutableMap()

    /** 始めたトランザクションごとの、書き込みの列（`create`・`update`・`delete` と場所）。中身のやり直しは分けて数える。 */
    val runs = mutableListOf<List<String>>()

    /** 反映した後に中身をもう一度行う（反映の返事だけが途切れ、SDK がやり直した形）。 */
    var rerunAfterCommit = false

    /** 読むと権限の拒否になる場所。 */
    val unreadable = mutableSetOf<String>()

    /** 書き込みの列を見て、断る理由を返す。 */
    var refuse: (List<String>) -> AppError? = { null }

    /** トランザクションの中身に入る直前に行う。 */
    var beforeRun: suspend () -> Unit = {}

    override suspend fun set(path: String, data: FsDocument) = error("トランザクションの外で書いた")
    override suspend fun update(path: String, data: FsDocument) = error("トランザクションの外で書いた")
    override suspend fun delete(path: String) = error("トランザクションの外で消した")
    override suspend fun deleteAll(paths: List<String>) = error("トランザクションの外で消した")

    override suspend fun <T> runTransaction(block: suspend TxClient.() -> T): T {
        beforeRun()
        val first = runOnce(block)
        return if (rerunAfterCommit) runOnce(block) else first
    }

    private suspend fun <T> runOnce(block: suspend TxClient.() -> T): T {
        val names = mutableListOf<String>()
        val effects = mutableListOf<() -> Unit>()
        val tx = object : TxClient {
            override suspend fun get(path: String): RawDocument? {
                check(names.isEmpty()) { "書いた後に読んだ" }
                if (path in unreadable) fail(AppError.PermissionDenied)
                return documents[path]?.let { RawDocument(path.substringAfterLast('/'), it) }
            }

            override fun set(path: String, data: FsDocument) {
                names += "create $path"
                effects += { documents[path] = data.mapValues { (_, value) -> stored(value, 0L) } }
            }

            override fun update(path: String, data: FsDocument) {
                names += "update $path"
                effects += {
                    val current = documents[path] ?: fail(AppError.NotFound)
                    documents[path] = current + data.mapValues { (key, value) -> stored(value, current[key] as? Long ?: 0L) }
                }
            }

            override fun delete(path: String) {
                names += "delete $path"
                effects += { documents.remove(path) ?: fail(AppError.PermissionDenied) }
            }
        }
        val result = tx.block()
        runs += names
        refuse(names)?.let { fail(it) }
        val before = documents.toMap()
        try {
            effects.forEach { it() }
        } catch (e: FirestoreWriteFailure) {
            documents.clear()
            documents.putAll(before)
            throw e
        }
        return result
    }

    private fun stored(value: FsValue, current: Long): Any = when (value) {
        is FsValue.Str -> value.value
        is FsValue.Time -> Timestamp(value.instant.epochSecond, value.instant.nano)
        is FsValue.Increment -> current + value.by
        else -> error("コメントでは使わない値: $value")
    }

    private fun fail(error: AppError): Nothing = throw FirestoreWriteFailure(error, RuntimeException("偽物の失敗"))
}

/** 文書を読んだ形のコメント。書いた人は、指定が無ければ ID から決まる。 */
internal fun commentView(id: String, author: String = "u-$id"): CommentView =
    CommentView(id, Uid(author), "本文 $id", Instant.EPOCH, authorName = null, authorPhotoUrl = null)

/** 1 回の呼び出し。[answer] を complete するまで、呼んだ側は待つ。 */
internal class CommentCall<A, R>(val request: A) {
    val answer = CompletableDeferred<AppResult<R>>()
}

/** 呼び出しを順に溜め、テストが結果を渡すまで待たせるコメントの読み書きの偽物。 */
internal class FakeCommentRepository : CommentRepository {
    val pages = mutableListOf<CommentCall<RawCursor?, CommentPage>>()
    val sends = mutableListOf<CommentCall<CommentSubmission, CommentSendResult>>()
    val deletes = mutableListOf<CommentCall<Pair<PostId, String>, CommentDeleteResult>>()

    override suspend fun page(postId: PostId, after: RawCursor?) = pages.await(after)
    override suspend fun send(submission: CommentSubmission) = sends.await(submission)
    override suspend fun delete(postId: PostId, commentId: String) = deletes.await(postId to commentId)

    private suspend fun <A, R> MutableList<CommentCall<A, R>>.await(request: A): AppResult<R> =
        CommentCall<A, R>(request).also { this += it }.answer.await()
}
