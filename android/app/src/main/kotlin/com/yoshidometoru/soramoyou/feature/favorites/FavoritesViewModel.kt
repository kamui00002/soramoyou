// ⭐️ お気に入りの一覧の画面の状態：先頭と続き・途中の失敗からの再開・ブロックと削除・見せる設定・計測（android-favorites 要件 3〜8）
package com.yoshidometoru.soramoyou.feature.favorites

import androidx.lifecycle.ViewModel
import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.data.repository.BlockListRepository
import com.yoshidometoru.soramoyou.data.repository.BlockedUsers
import com.yoshidometoru.soramoyou.data.repository.FavoritePostRead
import com.yoshidometoru.soramoyou.data.repository.FavoriteRepository
import com.yoshidometoru.soramoyou.data.repository.FavoriteStateStore
import com.yoshidometoru.soramoyou.platform.AnalyticsFacade
import com.yoshidometoru.soramoyou.platform.EventName
import com.yoshidometoru.soramoyou.platform.FavoriteEventParam
import com.yoshidometoru.soramoyou.platform.ParamValue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.launchIn
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

/**
 * 「私のお気に入りの空」の一覧の ViewModel。作った時点で先頭を読む。
 *
 * - 読めた空は消さず、見せるかどうかを毎回決める。外した空が保存済みに戻ったら、元の位置に出る
 * - 途中で通信に失敗したら、失敗した投稿の手前までを出し、再試行はその投稿から始める
 * - 先頭から読み直すたびに世代を進め、古い世代の結果（ブロックの一覧と見せる設定も）は捨てる
 * - 先頭からの読み込みに失敗し、新しい結果に見える空が無ければ、前の一覧・続きの位置・続きの失敗の印を丸ごと残す
 * - お気に入りの文書と見せる設定は、書きも消しもしない
 * - ログアウトで状態を捨てる仕組みは持たない（ログイン後のナビゲーションごと捨てられる）。途中の結果は [isCurrent] で捨てる
 *
 * ⚠️ お気に入りの書き込みが無効なビルドでは作らない（作ると読み始める）。
 *
 * @param store 保存の状態。全画面で共有する。
 * @param deletedPosts 自分が消した投稿の知らせ。
 */
internal class FavoritesViewModel(
    private val store: FavoriteStateStore,
    private val repository: FavoriteRepository,
    private val blockListRepository: BlockListRepository,
    private val analytics: AnalyticsFacade,
    val isOnline: StateFlow<Boolean>,
    private val currentUid: () -> Uid?,
    blockedUsers: BlockedUsers,
    deletedPosts: Flow<PostId>,
    private val scope: CoroutineScope,
) : ViewModel(scope) {

    /** この一覧を開いた人。 */
    private val me: Uid? = currentUid()

    private val mutableState = MutableStateFlow(FavoritesUiState())

    val state: StateFlow<FavoritesUiState> = mutableState.asStateFlow()

    /** 読み終えた分。先頭からの読み込みに失敗しても残す。 */
    private var loaded = Loaded.START

    /** 先頭から読み直すたびに進める。始めたときの値と違えば、その結果は捨てる。 */
    private var generation = 0L

    /** ブロック中の人（先頭で読んだ一覧と、その後この端末でブロックした人）。 */
    private var blocked: Set<Uid> = emptySet()

    /** いまの先頭からの読み込みを始めた後にブロックした人。サーバーの一覧は、その前の状態で返りうるので足し直す。 */
    private var blockedSinceRefresh: Set<Uid> = emptySet()

    /** ブロックの一覧を一度でも読めたか。 */
    private var blockedLoaded = false

    /** この一覧を開いている間に自分が消した投稿。 */
    private var deleted: Set<PostId> = emptySet()

    // 状態の流れは今の値をその場で渡してくるので、上の値が全てそろった後に集め始める
    init {
        store.known.onEach { onFilterChanged() }.launchIn(scope)
        blockedUsers.events.onEach(::excludeBlocked).launchIn(scope)
        deletedPosts.onEach(::removeDeleted).launchIn(scope)
        refresh()
    }

    // ── 読み込み ──

    /** 先頭から読み直して置き換える（最初の表示・引っ張って更新・全面の失敗の再試行）。前の空は、結果が出るまで残す。 */
    fun refresh() {
        val gen = ++generation
        blockedSinceRefresh = emptySet()
        // 前の続きの読み込みは捨てられ、自分では印を戻さないので、ここで戻す
        mutableState.update { it.copy(isRefreshing = true, isLoadingMore = false, error = null, failedWhileOffline = false, notice = null) }
        // 見せる設定は一覧と別に読む（どちらも、もう一方の結果を待たず、失敗にも引きずられない）
        scope.launch { loadVisibility(gen) }
        scope.launch { loadHead(gen) }
    }

    private suspend fun loadHead(gen: Long) {
        val blockList = blockListRepository.blockedIds()
        if (!isCurrent(gen)) return
        when (blockList) {
            is AppResult.Ok -> {
                blocked = blockList.value + blockedSinceRefresh
                blockedLoaded = true
                onFilterChanged()
            }
            // 失敗の記録は BlockListRepository が済ませている
            is AppResult.Err -> if (!blockedLoaded) return failHead(blockList.error)
        }
        val (fresh, error) = read(Loaded.START, gen) ?: return
        error?.let { analytics.logError(it, CONTEXT_REFRESH) }
        if (error != null && !hasVisible(fresh.entries)) return failHead(error)
        finishRead(fresh, error, added = fresh.entries)
        logViewed()
    }

    /** 先頭からの読み込みが失敗に終わった。前の [loaded] には触らない。見える空があれば残して知らせ、無ければ全面の失敗にする。 */
    private fun failHead(error: AppError) {
        val offline = !isOnline.value
        mutableState.update { state ->
            val done = state.copy(isRefreshing = false).withList(loaded, filter())
            if (done.visible.isNotEmpty()) done.copy(notice = error) else done.copy(error = error, failedWhileOffline = offline)
        }
    }

    /**
     * 続きを読んで末尾に足す。続きの失敗の再試行と「続きを読み込む」もこれ。読み込み中・続きなしなら何もしない。
     * 続きの失敗と「続きを読み込む」の印は始めには消さず、終わったときに置き換える（途中で更新され、その更新にも失敗したときに、印を残すため）。
     */
    fun loadMore() {
        val current = mutableState.value
        // 全面の失敗の後は、先頭から読み直す（refresh）
        if (current.isRefreshing || current.isLoadingMore || current.error != null || !loaded.resume.hasMore) return
        val gen = generation
        val start = loaded
        mutableState.update { it.copy(isLoadingMore = true) }
        scope.launch {
            val (next, error) = read(start, gen) ?: return@launch
            error?.let { analytics.logError(it, CONTEXT_LOAD_MORE) }
            finishRead(next, error, added = next.entries.drop(start.entries.size))
        }
    }

    /**
     * [from] の続きを、見える空が 1 件増えるか、続きが無くなるか、[MAX_PAGES] ページ問い合わせるまで読む。
     *
     * @return 読めた所までと、途中の失敗。古くなった読み込みなら null（結果を捨てる）。
     */
    private suspend fun read(from: Loaded, gen: Long): Pair<Loaded, AppError?>? {
        var now = from
        var pages = 0
        while (true) {
            if (now.resume.pending.isEmpty()) {
                if (now.resume.reachedEnd || pages == MAX_PAGES) return now to null
                val mark = store.mark()
                val result = repository.page(now.resume.cursor)
                if (!isCurrent(gen)) return null
                val page = when (result) {
                    is AppResult.Ok -> result.value
                    is AppResult.Err -> return now to result.error
                }
                pages++
                // 文書を見たので保存済み。入れないと、前に外してから iPhone で保存し直した空が「外した」のまま出ない
                store.confirmSaved(page.postIds, mark)
                val alreadyRead = now.entries.mapTo(mutableSetOf()) { it.postId } + now.unavailable.keys
                now = now.copy(
                    hasBroken = now.hasBroken || page.brokenCount > 0,
                    resume = Resume(page.postIds.distinct() - alreadyRead, page.next ?: now.resume.cursor, page.reachedEnd),
                )
            }
            for (batch in now.resume.pending.chunked(POSTS_PER_BATCH)) {
                val results = repository.posts(batch)
                if (!isCurrent(gen)) return null
                val failedAt = results.indexOfFirst { it is FavoritePostRead.Failed }
                now = now.adding(batch.zip(results).take(if (failedAt < 0) batch.size else failedAt))
                (results.getOrNull(failedAt) as? FavoritePostRead.Failed)?.let { return now to it.error }
            }
            if (hasVisible(now.entries.drop(from.entries.size))) return now to null
        }
    }

    /** 読めた投稿 [reads] を足し、その分を「まだ読んでいない ID」の先頭から外す。 */
    private fun Loaded.adding(reads: List<Pair<PostId, FavoritePostRead>>): Loaded = copy(
        entries = entries + reads.mapNotNull { (_, read) -> (read as? FavoritePostRead.Shown)?.post },
        unavailable = unavailable + reads.mapNotNull { (postId, read) -> (read as? FavoritePostRead.Unavailable)?.let { postId to it.author } },
        resume = resume.copy(pending = resume.pending.drop(reads.size)),
    )

    /** 読み終えた結果に置き換える。[added] は、この回に足した投稿。 */
    private fun finishRead(result: Loaded, error: AppError?, added: List<PostView>) {
        // 見える空の件数の前後では比べない（読む間に 1 件外して 1 件増えると、増えていないように見えるため）
        loaded = result.copy(moreError = error, stalled = error == null && result.resume.hasMore && !hasVisible(added))
        mutableState.update { it.copy(isRefreshing = false, isLoadingMore = false).withList(loaded, filter()) }
    }

    /** 世代が同じで、ログインしている人も一覧を開いた人のままか。 */
    private fun isCurrent(gen: Long): Boolean = gen == generation && currentUid() == me

    // ── 見せる設定 ──

    /** 見せる設定を読む。読み終えるまでは、前の値のままにする。 */
    private suspend fun loadVisibility(gen: Long) {
        val result = repository.showsFavorites()
        if (!isCurrent(gen)) return
        val visibility = when (result) {
            is AppResult.Ok -> if (result.value) FollowerVisibility.ON else FollowerVisibility.OFF
            is AppResult.Err -> {
                analytics.logError(result.error, CONTEXT_VISIBILITY)
                FollowerVisibility.FAILED
            }
        }
        mutableState.update { it.copy(visibility = visibility) }
    }

    // ── 開いている間の変化 ──

    private fun excludeBlocked(uid: Uid) {
        blocked = blocked + uid
        blockedSinceRefresh = blockedSinceRefresh + uid
        onFilterChanged()
    }

    private fun removeDeleted(postId: PostId) {
        deleted = deleted + postId
        onFilterChanged()
    }

    /** 見せる条件が変わったので選び直す。見える空が無くなり、続きがあれば読む。読み込みの結果を入れたときは通らない（上限まで読んで止まれるように）。 */
    private fun onFilterChanged() {
        val hadVisible = mutableState.value.visible.isNotEmpty()
        mutableState.update { it.withList(loaded, filter()) }
        if (shouldLoadMoreAfterEmptied(hadVisible, mutableState.value)) loadMore()
    }

    /** 更新の失敗の知らせを閉じた。 */
    fun dismissNotice() {
        mutableState.update { it.copy(notice = null) }
    }

    // ── 小さな部品 ──

    private fun filter() = FavoritesFilter(store.known.value, blocked, deleted)

    private fun hasVisible(posts: List<PostView>): Boolean = posts.any(filter()::isVisible)

    private fun logViewed() {
        val shown = mutableState.value
        analytics.logEvent(
            EventName.FAVORITES_VIEWED,
            mapOf(
                FavoriteEventParam.COUNT to ParamValue.L(shown.visible.size.toLong()),
                FavoriteEventParam.UNAVAILABLE_COUNT to ParamValue.L(shown.unavailableCount.toLong()),
                FavoriteEventParam.STALLED_WITH_MORE to ParamValue.B(shown.stalled),
            ),
        )
    }

    internal companion object {
        /** 1 回の読み込みで問い合わせるページの数の上限（iOS の maxPagesPerRequest と同じ）。手元に残った ID を読む分は数えない。 */
        const val MAX_PAGES = 5

        /** 同時に読む投稿の数。途中で失敗したときに、無駄になる読み取りを減らす。 */
        const val POSTS_PER_BATCH = 10

        /** 失敗の記録の発生箇所。投稿の ID・uid・見せる設定は入れない。 */
        const val CONTEXT_REFRESH = "FavoritesViewModel.refresh"
        const val CONTEXT_LOAD_MORE = "FavoritesViewModel.loadMore"
        const val CONTEXT_VISIBILITY = "FavoritesViewModel.visibility"
    }
}
