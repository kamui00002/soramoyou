// ⭐️ コメント欄の動き：一覧・ブロックの除外・送信・削除・件数（android-comments 要件 1〜6・8）
package com.yoshidometoru.soramoyou.feature.comments

import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.model.AuthorDisplay
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.data.remote.read.RawCursor
import com.yoshidometoru.soramoyou.data.remote.write.WriteGate
import com.yoshidometoru.soramoyou.data.repository.AuthorProfileCache
import com.yoshidometoru.soramoyou.data.repository.BlockListRepository
import com.yoshidometoru.soramoyou.data.repository.BlockedUsers
import com.yoshidometoru.soramoyou.data.repository.COMMENT_ID_TAKEN
import com.yoshidometoru.soramoyou.data.repository.CommentDeleteResult
import com.yoshidometoru.soramoyou.data.repository.CommentRepository
import com.yoshidometoru.soramoyou.data.repository.CommentSubmission
import com.yoshidometoru.soramoyou.data.repository.CommentView
import com.yoshidometoru.soramoyou.data.repository.ModerationRepository
import com.yoshidometoru.soramoyou.feature.moderation.PostModeration
import com.yoshidometoru.soramoyou.platform.AnalyticsFacade
import java.time.Instant
import java.util.UUID
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.filterNot
import kotlinx.coroutines.flow.launchIn
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

/**
 * 投稿詳細の 1 枚が持つ、コメント欄の ViewModel。投稿を表示できたときに [onPost] で始まる。
 *
 * @param savedState 書きかけと、送るコメントの ID の置き場。プロセスが落ちても残る。
 * @param now 送信を押した時刻。
 */
internal class CommentsViewModel(
    private val repository: CommentRepository,
    private val blockListRepository: BlockListRepository,
    private val authorProfileCache: AuthorProfileCache,
    moderationRepository: ModerationRepository,
    writeGate: WriteGate,
    private val analytics: AnalyticsFacade,
    val isOnline: StateFlow<Boolean>,
    currentUid: () -> Uid?,
    blockedUsers: BlockedUsers,
    private val savedState: SavedStateHandle,
    private val scope: CoroutineScope,
    private val now: () -> Instant = Instant::now,
) : ViewModel(scope) {

    private val mutableState = MutableStateFlow(CommentsUiState(input = CommentInputState(savedState.get<String>(KEY_DRAFT).orEmpty())))

    val state: StateFlow<CommentsUiState> = mutableState.asStateFlow()

    /** コメントした人の今の名前と写真。 */
    val authors: StateFlow<Map<Uid, AuthorDisplay>> = authorProfileCache.authors

    /** コメントからのブロック。投稿詳細のものを使うと、だれをブロックしても詳細が閉じるので、分けて持つ。 */
    val moderation = PostModeration(moderationRepository, writeGate, isOnline, currentUid, blockedUsers, scope)

    /** 見ている人。画面はログインごとに作り直される。 */
    val viewer: Uid? = currentUid()

    /** 最後に表示できた投稿。表示できなくなっても、持ち主を知るために残す。 */
    private var post: PostView? = null

    /** ブロック中の人（読めた一覧と、知らせで届いた人）。 */
    private var blocked: Set<Uid> = emptySet()

    /** ブロックの一覧を読み始めた後に、知らせで届いた人。読めた一覧には、まだ入っていないことがある。 */
    private var blockedSinceLoad: Set<Uid> = emptySet()

    /** この画面で消したコメント。消す前に出した問い合わせの結果で戻さない。 */
    private var removedIds: Set<String> = emptySet()

    init {
        blockedUsers.events.onEach(::excludeBlocked).launchIn(scope)
        // 共有のブロックの確認は接続を見ずに押せるので、切れたら閉じる
        isOnline.filterNot { it }.onEach { moderation.cancelBlock() }.launchIn(scope)
        moderation.state
            .onEach { if (it.blockedAuthor != null && it.blockedAuthor == post?.userId) mutableState.update { state -> state.copy(isOwnerBlocked = true) } }
            .launchIn(scope)
    }

    /** 投稿を表示できた。読み始めるのは 1 回目だけ。読み直した投稿なら、件数を置き換える。 */
    fun onPost(post: PostView) {
        val previous = this.post
        if (post === previous) return
        this.post = post
        mutableState.update { it.copy(count = CommentCount(post.displayedCommentsCount), acceptsComments = post.acceptsCountUpdates) }
        if (previous == null) loadFirst()
    }

    // MARK: - 一覧

    /** 続きを読む。 */
    fun loadMore() {
        val list = mutableState.value.list
        if (list.loading || list.loadingMore || list.reachedEnd || !list.firstLoaded) return
        updateList { it.copy(loadingMore = true, error = null, failedWhileOffline = false) }
        scope.launch { readPages(after = list.next, context = LOAD_MORE_CONTEXT) }
    }

    /** 失敗した読み込みを、もう一度行う。 */
    fun retry() {
        val list = mutableState.value.list
        if (list.firstLoaded) loadMore() else if (!list.loading) loadFirst()
    }

    private fun loadFirst() {
        blockedSinceLoad = emptySet()
        updateList { it.copy(loading = true, error = null, failedWhileOffline = false) }
        scope.launch {
            when (val result = blockListRepository.blockedIds()) {
                is AppResult.Ok -> {
                    blocked = result.value + blockedSinceLoad
                    updateList { it.copy(blockListKnown = true) }
                }
                // 記録は BlockListRepository が済ませている。前に読めた一覧があれば、それで続ける
                is AppResult.Err -> if (!mutableState.value.list.blockListKnown) {
                    showLoadFailure(result.error)
                    return@launch
                }
            }
            readPages(after = null, context = LOAD_CONTEXT)
        }
    }

    /** [after] から、行が増えるか続きが無くなるまで読む。1 回の操作で読むのは [MAX_PAGES_PER_ACTION] ページまで。 */
    private suspend fun readPages(after: RawCursor?, context: String) {
        val postId = post?.postId ?: return
        var cursor = after
        repeat(MAX_PAGES_PER_ACTION) {
            val page = when (val result = repository.page(postId, cursor)) {
                is AppResult.Err -> {
                    analytics.logError(result.error, context)
                    showLoadFailure(result.error)
                    return
                }
                is AppResult.Ok -> result.value
            }
            val visible = page.comments.filterNot { it.userId in blocked }
            val known = mutableState.value.list.rows.mapTo(mutableSetOf()) { it.id }
            val added = visible.filterNot { it.id in known || it.id in removedIds }
            updateList {
                it.copy(
                    rows = it.rows + added,
                    hasHidden = it.hasHidden || page.skipped > 0 || visible.size < page.comments.size,
                    next = page.next,
                    reachedEnd = page.reachedEnd,
                    firstLoaded = true,
                )
            }
            ensureAuthors(added)
            cursor = page.next
            if (added.isNotEmpty() || page.reachedEnd) return finishLoading()
        }
        finishLoading()
    }

    private fun finishLoading() = updateList { it.copy(loading = false, loadingMore = false) }

    private fun showLoadFailure(error: AppError) {
        val offline = !isOnline.value
        updateList { it.copy(loading = false, loadingMore = false, error = error, failedWhileOffline = offline) }
    }

    private fun ensureAuthors(comments: List<CommentView>) {
        if (comments.isEmpty()) return
        val uids = comments.mapTo(mutableSetOf()) { it.userId }
        scope.launch { authorProfileCache.ensure(uids) }
    }

    // MARK: - ブロック

    /** [comment] の「…」に出す項目。 */
    fun actionsFor(comment: CommentView): List<CommentAction> =
        commentActionsFor(comment.userId, viewer, post?.userId, moderation.canBlockUser(comment.userId))

    fun requestBlock(comment: CommentView) {
        if (CommentAction.BLOCK in actionsFor(comment)) moderation.requestBlockUser(comment.userId)
    }

    /** ブロックした人の行を消す。続きのページでも除くように、[blocked] にも足す。 */
    private fun excludeBlocked(uid: Uid) {
        blocked = blocked + uid
        blockedSinceLoad = blockedSinceLoad + uid
        mutableState.update { state ->
            val rows = state.list.rows.filterNot { it.userId == uid }
            state.copy(
                list = state.list.copy(rows = rows, hasHidden = state.list.hasHidden || rows.size < state.list.rows.size),
                confirmingDelete = state.confirmingDelete?.takeUnless { it.userId == uid },
            )
        }
    }

    // MARK: - 送信

    fun onDraftChange(value: String) {
        if (mutableState.value.input.sending) return
        savedState[KEY_DRAFT] = value
        // ID は、書きかけと一緒に残す。押したときに作ると、送った後に落ちて戻ったとき、同じ文がもう 1 件になる
        if (value.isNotEmpty() && savedState.get<String>(KEY_PENDING_ID) == null) savedState[KEY_PENDING_ID] = newId()
        mutableState.update { it.copy(input = CommentInputState(draft = value)) }
    }

    /** 送る。失敗した後に本文を変えずに送ると、同じ ID で送り直す。 */
    fun send() {
        val postId = post?.postId ?: return
        val current = mutableState.value
        if (!canSendComment(current.input, isOnline.value, current.acceptsComments)) return
        val content = current.input.trimmed
        val submission = CommentSubmission(pendingIdFor(content), postId, content, now())
        mutableState.update { it.copy(input = it.input.copy(sending = true, error = null, sent = false)) }
        scope.launch {
            when (val result = repository.send(submission)) {
                is AppResult.Ok -> onSent(result.value.comment)
                is AppResult.Err -> onSendFailed(result.error)
            }
        }
    }

    /** [content] を送る ID。通信を始める前に、本文と一緒に残す。 */
    private fun pendingIdFor(content: String): String {
        val sentContent = savedState.get<String>(KEY_PENDING_CONTENT)
        val id = savedState.get<String>(KEY_PENDING_ID)?.takeIf { sentContent == null || sentContent == content } ?: newId()
        savedState[KEY_PENDING_ID] = id
        savedState[KEY_PENDING_CONTENT] = content
        return id
    }

    private fun onSent(comment: CommentView) {
        savedState.remove<String>(KEY_DRAFT)
        savedState.remove<String>(KEY_PENDING_ID)
        savedState.remove<String>(KEY_PENDING_CONTENT)
        mutableState.update { state ->
            val rows = state.list.rows
            state.copy(
                list = state.list.copy(rows = if (rows.any { it.id == comment.id }) rows else listOf(comment) + rows),
                input = CommentInputState(sent = true),
                count = state.count.plusOne(),
            )
        }
        ensureAuthors(listOf(comment))
    }

    private fun onSendFailed(error: AppError) {
        if (error == COMMENT_ID_TAKEN) {
            savedState[KEY_PENDING_ID] = newId()
            savedState.remove<String>(KEY_PENDING_CONTENT)
        }
        mutableState.update { it.copy(input = it.input.copy(sending = false, error = error)) }
    }

    // MARK: - 削除

    fun requestDelete(comment: CommentView) {
        if (!isOnline.value || CommentAction.DELETE !in actionsFor(comment)) return
        mutableState.update { if (comment.id in it.deletingIds) it else it.copy(confirmingDelete = comment) }
    }

    fun cancelDelete() = mutableState.update { it.copy(confirmingDelete = null) }

    /** 確認の「削除」を押した。確認を出していなければ何もしない。 */
    fun confirmDelete() {
        val target = mutableState.value.confirmingDelete ?: return
        val postId = post?.postId ?: return
        if (!isOnline.value) return
        mutableState.update { it.copy(confirmingDelete = null, deletingIds = it.deletingIds + target.id) }
        scope.launch {
            when (val result = repository.delete(postId, target.id)) {
                is AppResult.Ok -> onDeleted(target.id, result.value)
                is AppResult.Err -> mutableState.update { it.copy(deletingIds = it.deletingIds - target.id, deleteError = result.error) }
            }
        }
    }

    private fun onDeleted(id: String, result: CommentDeleteResult) {
        removedIds = removedIds + id
        mutableState.update { state ->
            state.copy(
                list = state.list.copy(rows = state.list.rows.filterNot { it.id == id }),
                count = if (result == CommentDeleteResult.COUNTED) state.count.minusOne() else state.count,
                deletingIds = state.deletingIds - id,
                deletedToAnnounce = id,
            )
        }
    }

    fun dismissDeleteFailure() = mutableState.update { it.copy(deleteError = null) }

    fun onDeletionAnnounced() = mutableState.update { it.copy(deletedToAnnounce = null) }

    private inline fun updateList(change: (CommentListState) -> CommentListState) = mutableState.update { it.copy(list = change(it.list)) }

    /** iOS と同じ、大文字の UUID。 */
    private fun newId(): String = UUID.randomUUID().toString().uppercase()

    internal companion object {
        /** 1 回の操作で続けて読むページの上限（最初のページも数える）。 */
        const val MAX_PAGES_PER_ACTION = 3

        /** 読み込みの失敗の発生箇所。 */
        const val LOAD_CONTEXT = "CommentsViewModel.load"
        const val LOAD_MORE_CONTEXT = "CommentsViewModel.loadMore"

        /** [savedState] の鍵。 */
        const val KEY_DRAFT = "comment_draft"
        const val KEY_PENDING_ID = "comment_pending_id"
        const val KEY_PENDING_CONTENT = "comment_pending_content"
    }
}
