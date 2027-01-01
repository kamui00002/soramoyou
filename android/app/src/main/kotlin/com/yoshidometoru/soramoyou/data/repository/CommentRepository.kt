// ⭐️ コメントの読み書き：一覧の 1 ページ・送信・削除（android-comments 要件 1・3・4・7）
package com.yoshidometoru.soramoyou.data.repository

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.WriteCapability
import com.yoshidometoru.soramoyou.contract.document.DocumentBuilders
import com.yoshidometoru.soramoyou.contract.document.NewComment
import com.yoshidometoru.soramoyou.contract.document.ShapeContracts
import com.yoshidometoru.soramoyou.contract.rules.TextLimits
import com.yoshidometoru.soramoyou.data.remote.RawDocument
import com.yoshidometoru.soramoyou.data.remote.read.FirestoreReader
import com.yoshidometoru.soramoyou.data.remote.read.QuerySpec
import com.yoshidometoru.soramoyou.data.remote.read.RawCursor
import com.yoshidometoru.soramoyou.data.remote.read.ReadSource
import com.yoshidometoru.soramoyou.data.remote.read.RemoteImageUrlPolicy
import com.yoshidometoru.soramoyou.data.remote.read.remoteImageUrlOf
import com.yoshidometoru.soramoyou.data.remote.write.DocRef
import com.yoshidometoru.soramoyou.data.remote.write.FirestoreWriteGateway
import com.yoshidometoru.soramoyou.data.remote.write.TxScope
import com.yoshidometoru.soramoyou.platform.AnalyticsFacade
import com.yoshidometoru.soramoyou.platform.COMMENT_DECODE_REASON_MISSING_REQUIRED_FIELDS
import com.yoshidometoru.soramoyou.platform.logCommentDecodeFailed
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.withContext

/**
 * コメントの読み書き。状態は持たない。
 *
 * 読み取りの失敗は記録せず、呼んだ側が記録する。書き込みの失敗は、この部品が記録する。
 * 送信と削除は、呼んだ側が取り消されても最後まで行い、ログアウトはその終わりを待つ。
 */
interface CommentRepository {

    /** [postId] のコメントを [after] の続きから 1 ページ、サーバーから読む。壊れた文書は、その 1 件だけを飛ばす。 */
    suspend fun page(postId: PostId, after: RawCursor?): AppResult<CommentPage>

    /**
     * コメントを 1 件書き、投稿のコメント数を 1 増やす。同じ ID で送り直しても 1 件のまま。
     * その ID を中身の違うコメントが使っていれば [COMMENT_ID_TAKEN]、投稿が無ければ `NotFound` か `PermissionDenied` で、何も書かない。
     */
    suspend fun send(submission: CommentSubmission): AppResult<CommentSendResult>

    /** コメントを 1 件消し、直せるなら投稿のコメント数を 1 減らす。 */
    suspend fun delete(postId: PostId, commentId: String): AppResult<CommentDeleteResult>
}

/**
 * [CommentRepository] の実装。書き込みは必ず [gateway]、読み取りは [reader] を通す。
 *
 * @param currentUid いまログインしている人。呼ぶたびに読む。
 */
class DefaultCommentRepository(
    private val gateway: FirestoreWriteGateway,
    private val reader: FirestoreReader,
    private val analytics: AnalyticsFacade,
    private val inFlight: InFlightWrites,
    private val imageUrls: RemoteImageUrlPolicy,
    private val currentUid: () -> Uid?,
) : CommentRepository {

    override suspend fun page(postId: PostId, after: RawCursor?): AppResult<CommentPage> =
        when (val result = reader.query(QuerySpec.Comments(postId, after), ReadSource.SERVER)) {
            is AppResult.Err -> result
            is AppResult.Ok -> {
                val documents = result.value.documents
                val comments = documents.mapNotNull { document ->
                    commentViewOf(document, imageUrls).also {
                        if (it == null) analytics.logCommentDecodeFailed("comments/${document.id}", COMMENT_DECODE_REASON_MISSING_REQUIRED_FIELDS)
                    }
                }
                AppResult.Ok(
                    CommentPage(
                        comments = comments,
                        skipped = documents.size - comments.size,
                        next = result.value.cursor,
                        reachedEnd = documents.size < QuerySpec.Comments.PAGE_SIZE,
                    ),
                )
            }
        }

    override suspend fun send(submission: CommentSubmission): AppResult<CommentSendResult> = toTheEnd {
        val result = write(submission)
        if (result is AppResult.Err) analytics.recordForwardedWriteFailure(result.error, SEND_CONTEXT)
        result
    }

    private suspend fun write(submission: CommentSubmission): AppResult<CommentSendResult> {
        val me = currentUid() ?: return AppResult.Err(AppError.PermissionDenied)
        val author = authorOf(me)
        // 名前を読む間に人が替わっていたら、前の人の名前で書かない
        if (currentUid() != me) return AppResult.Err(AppError.PermissionDenied)

        val input = NewComment(me, submission.postId, submission.content, submission.createdAt, author.name, author.photoUrl)
        val commentRef = DocRef.comment(submission.id)
        val postRef = DocRef.post(submission.postId)
        val result = gateway.transaction(WriteCapability.COMMENT) {
            // 先に読むのは、前の送信やこの中身の 1 回目が、もう届いていることがあるため。読まずに書くと、件数が 2 増える
            val existing = get(commentRef)
            when {
                existing != null -> existing.takeIf { it.isSameAs(input) }?.let(Sent::Before) ?: Sent.IdTaken
                get(postRef) == null -> Sent.PostGone
                else -> {
                    create(commentRef, ShapeContracts.COMMENT_CREATE, DocumentBuilders.commentCreate(input))
                    update(postRef, ShapeContracts.POST_COMMENT_DELTA, DocumentBuilders.commentCounter(+1))
                    Sent.Now
                }
            }
        }
        return when (result) {
            is AppResult.Err -> result
            is AppResult.Ok -> when (val sent = result.value) {
                Sent.Now -> AppResult.Ok(CommentSendResult.Created(input.toView(submission.id)))
                is Sent.Before -> commentViewOf(sent.document, imageUrls)?.let { AppResult.Ok(CommentSendResult.AlreadyThere(it)) }
                    ?: AppResult.Err(COMMENT_ID_TAKEN)
                Sent.IdTaken -> AppResult.Err(COMMENT_ID_TAKEN)
                Sent.PostGone -> AppResult.Err(AppError.NotFound)
            }
        }
    }

    /** コメントに写す、自分の今の名前とアイコン。読めなければ、どちらも付けずに送る（失敗は記録しない）。 */
    private suspend fun authorOf(me: Uid): Author {
        val data = (reader.get(DocRef.user(me), ReadSource.SERVER) as? AppResult.Ok)?.value?.data ?: return Author(null, null)
        return Author(
            name = (data["displayName"] as? String)?.takeUnless(TextLimits::isBlank),
            photoUrl = remoteImageUrlOf(data["photoURL"], imageUrls),
        )
    }

    override suspend fun delete(postId: PostId, commentId: String): AppResult<CommentDeleteResult> = toTheEnd {
        val result = deleteInStages(DocRef.comment(commentId), DocRef.post(postId))
        if (result is AppResult.Err) analytics.recordForwardedWriteFailure(result.error, DELETE_CONTEXT)
        result
    }

    /**
     * 投稿を読んで減らす → 投稿を読まずに減らす → コメントだけ、の順に試す。次へ進むのは、権限の拒否か「無い」のときだけ。
     * 断られたのがコメントか投稿かは見分けられないが、コメントを消せないなら最後の段も断られるので、困らない。
     */
    private suspend fun deleteInStages(commentRef: DocRef, postRef: DocRef): AppResult<CommentDeleteResult> {
        val me = currentUid() ?: return AppResult.Err(AppError.PermissionDenied)

        val counted = deleteIfPresent(commentRef) {
            val canDecrement = DefaultOwnReactionsDeleter.shouldDecrementCounter(get(postRef), FIELD_COMMENTS_COUNT)
            delete(commentRef)
            if (canDecrement) decrement(postRef) else CommentDeleteResult.ONLY_COMMENT
        }
        if (!counted.isUnreachable()) return counted
        if (currentUid() != me) return AppResult.Err(AppError.PermissionDenied)

        val countedUnread = deleteIfPresent(commentRef) {
            delete(commentRef)
            decrement(postRef)
        }
        if (countedUnread !is AppResult.Err || !countedUnread.isUnreachable()) return countedUnread
        if (currentUid() != me) return AppResult.Err(AppError.PermissionDenied)

        val onlyComment = deleteIfPresent(commentRef) {
            delete(commentRef)
            CommentDeleteResult.ONLY_COMMENT
        }
        if (onlyComment == AppResult.Ok(CommentDeleteResult.ONLY_COMMENT)) analytics.logError(countedUnread.error, COUNTER_SKIPPED_CONTEXT)
        return onlyComment
    }

    /**
     * [commentRef] があるときだけ [block] を行う。無い文書の削除は、ルールが拒否にするので、先に読む。
     * 1 件だけの削除でも `gateway.delete` を使わないのは、退会の処理中も通ってしまうため。
     */
    private suspend fun deleteIfPresent(commentRef: DocRef, block: suspend TxScope.() -> CommentDeleteResult): AppResult<CommentDeleteResult> =
        gateway.transaction(WriteCapability.COMMENT) { if (get(commentRef) == null) CommentDeleteResult.GONE else block() }

    private fun TxScope.decrement(postRef: DocRef): CommentDeleteResult {
        update(postRef, ShapeContracts.POST_COMMENT_DELTA, DocumentBuilders.commentCounter(-1))
        return CommentDeleteResult.COUNTED
    }

    private fun AppResult<*>.isUnreachable() = this is AppResult.Err && DefaultOwnReactionsDeleter.isPostUnreachable(error)

    private suspend fun <T> toTheEnd(block: suspend () -> T): T = inFlight.track { withContext(NonCancellable) { block() } }

    private fun RawDocument.isSameAs(input: NewComment) =
        data["userId"] == input.userId.value && data["postId"] == input.postId.value && data["content"] == input.content

    private fun NewComment.toView(id: String) = CommentView(id, userId, content, createdAt, authorName, authorPhotoUrl)

    private class Author(val name: String?, val photoUrl: String?)

    /** 送信のトランザクションの結果。 */
    private sealed interface Sent {
        data object Now : Sent
        class Before(val document: RawDocument) : Sent
        data object IdTaken : Sent
        data object PostGone : Sent
    }

    internal companion object {
        /** 記録の発生箇所（`クラス名.メソッド名`）。 */
        const val SEND_CONTEXT = "CommentRepository.send"
        const val DELETE_CONTEXT = "CommentRepository.delete"

        /** コメントは消せたが、投稿のコメント数を直せなかった。 */
        const val COUNTER_SKIPPED_CONTEXT = "CommentRepository.delete.counter_skipped"

        private const val FIELD_COMMENTS_COUNT = "commentsCount"
    }
}
