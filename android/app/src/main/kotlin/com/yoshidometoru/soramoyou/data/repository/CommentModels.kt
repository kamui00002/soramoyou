// ⭐️ コメントの型と、文書からの変換（android-comments 要件 1.7・1.12・1.14・1.19・1.20）
package com.yoshidometoru.soramoyou.data.repository

import com.google.firebase.Timestamp
import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.remote.RawDocument
import com.yoshidometoru.soramoyou.data.remote.read.RawCursor
import com.yoshidometoru.soramoyou.data.remote.read.RemoteImageUrlPolicy
import com.yoshidometoru.soramoyou.data.remote.read.remoteImageUrlOf
import java.time.Instant

/**
 * 表示するコメント 1 件。
 *
 * @property createdAt 書いた時刻。文書の値が日時でなければ null（行は出す）。
 * @property authorName 書いたときの表示名。無ければ null。
 * @property authorPhotoUrl 書いたときのアイコンの URL。アプリが読み込んでよい形でなければ null。
 */
data class CommentView(
    val id: String,
    val userId: Uid,
    val content: String,
    val createdAt: Instant?,
    val authorName: String?,
    val authorPhotoUrl: String?,
)

/**
 * コメントの一覧の 1 ページ。
 *
 * @property comments 新しい順。
 * @property skipped 読めずに飛ばした文書の数。
 * @property next 続きの起点（届いた最後の 1 件）。
 * @property reachedEnd 続きが無いか。飛ばした文書も含めて、届いた数で決める。
 */
data class CommentPage(val comments: List<CommentView>, val skipped: Int, val next: RawCursor?, val reachedEnd: Boolean)

/**
 * 送るコメント。
 *
 * @property id 送り直しても変えない ID。二重の送信は、これで防ぐ。
 * @property content 前後の空白を除いた本文。
 * @property createdAt 押した時刻。
 */
data class CommentSubmission(val id: String, val postId: PostId, val content: String, val createdAt: Instant)

/** 送れた結果。どちらも、サーバーにある文書を [comment] で返す。 */
sealed interface CommentSendResult {
    val comment: CommentView

    /** いま書いた。 */
    data class Created(override val comment: CommentView) : CommentSendResult

    /** 前の送信が届いていたので、何も書かなかった。 */
    data class AlreadyThere(override val comment: CommentView) : CommentSendResult
}

/** 消した結果。 */
enum class CommentDeleteResult {
    /** コメントを消し、投稿のコメント数も減らした。 */
    COUNTED,

    /** コメントだけを消した（投稿のコメント数は変えていない）。 */
    ONLY_COMMENT,

    /** もう無かった。何も書いていない。 */
    GONE,
}

/** 送ろうとした ID を、中身の違うコメントがもう使っている。次は新しい ID で送る。 */
val COMMENT_ID_TAKEN: AppError = AppError.Unknown("CommentIdTaken")

/** 文書を表示する形にする。`userId`・`postId`・`content` のどれかが無いか文字列でなければ null。 */
internal fun commentViewOf(document: RawDocument, imageUrls: RemoteImageUrlPolicy): CommentView? {
    val userId = document.data["userId"] as? String ?: return null
    if (document.data["postId"] !is String) return null
    val content = document.data["content"] as? String ?: return null
    return CommentView(
        id = document.id,
        userId = Uid(userId),
        content = content,
        createdAt = (document.data["createdAt"] as? Timestamp)?.let { Instant.ofEpochSecond(it.seconds, it.nanoseconds.toLong()) },
        authorName = document.data["authorName"] as? String,
        authorPhotoUrl = remoteImageUrlOf(document.data["authorPhotoURL"], imageUrls),
    )
}
