// ⭐️ コメント欄の状態と、何を出すかの決め方（android-comments 要件 1〜6・8.1）
package com.yoshidometoru.soramoyou.feature.comments

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.rules.TextLimits
import com.yoshidometoru.soramoyou.data.model.AuthorDisplay
import com.yoshidometoru.soramoyou.data.remote.read.RawCursor
import com.yoshidometoru.soramoyou.data.remote.write.DocRef
import com.yoshidometoru.soramoyou.data.repository.CommentView

/**
 * 一覧の状態。
 *
 * @property rows 送った行と、読めた行。出してよいかは [commentContentOf] が決める。
 * @property hasHidden ブロックで除いた、または飛ばした文書があったか。自分で消した行では true にしない。
 * @property next 続きの起点。
 * @property blockListKnown ブロック中の一覧を、この画面で一度でも読めたか。false の間は 1 行も出さない。
 * @property firstLoaded 最初のページを一度でも読めたか。
 * @property loading 最初の読み込み中か。
 * @property error 直前の読み込みの失敗。
 * @property failedWhileOffline [error] がオフラインの間に起きたか。
 */
internal data class CommentListState(
    val rows: List<CommentView> = emptyList(),
    val hasHidden: Boolean = false,
    val next: RawCursor? = null,
    val reachedEnd: Boolean = false,
    val blockListKnown: Boolean = false,
    val firstLoaded: Boolean = false,
    val loading: Boolean = true,
    val loadingMore: Boolean = false,
    val error: AppError? = null,
    val failedWhileOffline: Boolean = false,
)

/** 行が無いときの文。 */
internal enum class CommentMessage {
    /** 「まだコメントはありません」。 */
    EMPTY,

    /** 「表示できるコメントはありません」。理由は出さない。 */
    NONE_VISIBLE,
}

/** 行の下に出すもの。 */
internal enum class CommentFooter { NONE, LOADING, LOAD_MORE, LOADING_MORE, FAILED }

/** 一覧に出すもの。 */
internal data class CommentContent(val rows: List<CommentView>, val message: CommentMessage?, val footer: CommentFooter)

/** 一覧に何を出すか。 */
internal fun commentContentOf(state: CommentListState): CommentContent {
    val rows = if (state.blockListKnown) state.rows else emptyList()
    val footer = when {
        state.loading -> CommentFooter.LOADING
        state.loadingMore -> CommentFooter.LOADING_MORE
        state.error != null -> CommentFooter.FAILED
        !state.reachedEnd -> CommentFooter.LOAD_MORE
        else -> CommentFooter.NONE
    }
    val message = when {
        // 最初のページを読めるまでは、0 件かどうかが分からない
        rows.isNotEmpty() || state.loading || !state.firstLoaded -> null
        !state.reachedEnd || state.hasHidden -> CommentMessage.NONE_VISIBLE
        else -> CommentMessage.EMPTY
    }
    return CommentContent(rows, message, footer)
}

/** 行に出す名前と写真。 */
internal data class CommentAuthor(val name: String, val photoUrl: String?)

/**
 * 今のプロフィール [display] を先に使い、読めていなければコメントに残る名前と写真を使う。
 * 名前も写真も無い人と、プロフィールを読めない人は見分けられないので、どちらもコメントに残る方を出す。
 */
internal fun commentAuthorOf(comment: CommentView, display: AuthorDisplay?): CommentAuthor {
    val known = display?.takeUnless { it == AuthorDisplay.Fallback(null) }
    val name = if (known != null) known.name else comment.authorName
    return CommentAuthor(
        name = name?.takeUnless(TextLimits::isBlank) ?: AuthorDisplay.FALLBACK_NAME,
        photoUrl = if (known != null) known.photoUrl else comment.authorPhotoUrl,
    )
}

/** 行の名前と写真を押して、プロフィールを開けるか。 */
internal fun canOpenCommentAuthor(userId: Uid, viewer: Uid?): Boolean = userId != viewer && DocRef.isUsableId(userId.value)

/** 行の「…」の項目。並びはこの順。 */
internal enum class CommentAction { DELETE, BLOCK }

/**
 * 行の「…」に出す項目。空なら「…」を出さない。
 *
 * @param canBlock このビルドで [userId] をブロックできるか。
 */
internal fun commentActionsFor(userId: Uid, viewer: Uid?, postOwner: Uid?, canBlock: Boolean): List<CommentAction> = when (viewer) {
    null -> emptyList()
    userId -> listOf(CommentAction.DELETE)
    else -> buildList {
        if (viewer == postOwner) add(CommentAction.DELETE)
        if (canBlock) add(CommentAction.BLOCK)
    }
}

/** 「…」の項目を押せるか。 */
internal fun areCommentActionsEnabled(isOnline: Boolean, isBlocking: Boolean): Boolean = isOnline && !isBlocking

/**
 * 入力欄の状態。
 *
 * @property draft 入力した文字そのまま。
 * @property error 直前の送信の失敗。
 * @property sent 直前の送信が届いたか。次に打ち始めると消える。
 */
internal data class CommentInputState(
    val draft: String = "",
    val sending: Boolean = false,
    val error: AppError? = null,
    val sent: Boolean = false,
) {
    /** 送る本文。文字数の表示・送れるかの判定・送信の全部に、この 1 つを使う。 */
    val trimmed: String = TextLimits.trimWhitespace(draft)

    /** 文字数を出すか。 */
    val showsLength: Boolean get() = draft.isNotEmpty()

    val isTooLong: Boolean get() = !TextLimits.isCommentWithinLimit(trimmed)
}

/** 送信のボタンを押せるか。[acceptsComments] は、投稿のコメント数を増やせるか。 */
internal fun canSendComment(input: CommentInputState, isOnline: Boolean, acceptsComments: Boolean): Boolean =
    input.trimmed.isNotEmpty() && !input.isTooLong && !input.sending && isOnline && acceptsComments

/** 画面に出す件数。差分を負のまま貯めると次の +1 が打ち消されるので、動かすたびに 0 で止める。 */
internal data class CommentCount(val shown: Long) {
    fun plusOne() = CommentCount(shown + 1)
    fun minusOne() = CommentCount((shown - 1).coerceAtLeast(0L))
}

/**
 * コメント欄の状態。
 *
 * @property acceptsComments 投稿がコメントを受け付けるか。投稿が届くまでは true（「コメントできません」を一瞬出さない。届くまで送信は動かない）。
 * @property confirmingDelete 削除の確認を出しているコメント。
 * @property deletingIds 削除の通信中のコメント。
 * @property deleteError 直前の削除の失敗。
 * @property deletedToAnnounce 消したことをまだ読み上げていないコメント。
 * @property isOwnerBlocked 投稿の持ち主をここからブロックできたか。true なら投稿詳細を閉じる。
 */
internal data class CommentsUiState(
    val list: CommentListState = CommentListState(),
    val input: CommentInputState = CommentInputState(),
    val count: CommentCount = CommentCount(0L),
    val acceptsComments: Boolean = true,
    val confirmingDelete: CommentView? = null,
    val deletingIds: Set<String> = emptySet(),
    val deleteError: AppError? = null,
    val deletedToAnnounce: String? = null,
    val isOwnerBlocked: Boolean = false,
)
