// ⭐️ お気に入りの一覧の状態と、見せる空・件数・画面の出し分け・続きを読むかの決定（android-favorites 要件 3・4・5・6）
package com.yoshidometoru.soramoyou.feature.favorites

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.data.remote.read.RawCursor
import com.yoshidometoru.soramoyou.data.repository.KnownFavorite
import com.yoshidometoru.soramoyou.feature.profile.GRID_LOAD_MORE_THRESHOLD
import com.yoshidometoru.soramoyou.feature.profile.isNearEnd

/**
 * 続きの位置。カーソルはページの最後しか指せないので、途中で失敗したときは [pending] から読み直す。
 *
 * @property pending 届いたが、まだ投稿を読んでいない ID。
 * @property cursor 次のページの起点。
 * @property reachedEnd 次のページが無いか。
 */
internal data class Resume(val pending: List<PostId>, val cursor: RawCursor?, val reachedEnd: Boolean) {
    val hasMore: Boolean get() = pending.isNotEmpty() || !reachedEnd
}

/**
 * 読み終えた分。外した・ブロックした・消した空もここには残し、見せるかどうかは [FavoritesFilter] で毎回決める（戻ったときに元の位置へ出すため）。
 *
 * @property entries 読めた投稿。保存した日時の新しい順。
 * @property unavailable 表示できない投稿と、その投稿者（分からなければ null）。
 * @property hasBroken 投稿の ID を読めずに飛ばした文書があったか。
 * @property moreError 続きの失敗。[stalled] と一緒にここに持つのは、更新にも失敗して前の一覧を残すときに、印も一緒に残すため
 *   （印が消えると、押していないのに続きを読む）。
 * @property stalled 上限まで読んでも見える空が増えず、自動で読むのをやめたか。
 */
internal data class Loaded(
    val entries: List<PostView>,
    val unavailable: Map<PostId, Uid?>,
    val hasBroken: Boolean,
    val resume: Resume,
    val moreError: AppError? = null,
    val stalled: Boolean = false,
) {
    companion object {
        /** 1 件も読んでいない状態。先頭からの読み込みは、ここから始める。 */
        val START = Loaded(emptyList(), emptyMap(), hasBroken = false, Resume(emptyList(), cursor = null, reachedEnd = false))
    }
}

/** お気に入りをフォロワーに見せる設定。UNKNOWN_YET は、まだ一度も読み終えていない。 */
internal enum class FollowerVisibility { UNKNOWN_YET, ON, OFF, FAILED }

/**
 * 一覧の画面の状態。[visible] から [stalled] までは [withList] が決める。
 *
 * @property visible 見せる空。
 * @property unavailableCount 「表示できない空がN件あります」の N。
 * @property hasHiddenOrBroken ブロックした人の空か、飛ばした文書が残っているか（0 件と言い切れない印）。
 * @property error 見える空が無いときの、先頭からの読み込みの失敗。
 * @property failedWhileOffline [error] が起きた時点でオフラインだったか。
 * @property notice 空を残したまま知らせる、更新の失敗。
 */
internal data class FavoritesUiState(
    val visible: List<PostView> = emptyList(),
    val unavailableCount: Int = 0,
    val hasHiddenOrBroken: Boolean = false,
    val hasMore: Boolean = false,
    val moreError: AppError? = null,
    val stalled: Boolean = false,
    val isRefreshing: Boolean = false,
    val isLoadingMore: Boolean = false,
    val error: AppError? = null,
    val failedWhileOffline: Boolean = false,
    val notice: AppError? = null,
    val visibility: FollowerVisibility = FollowerVisibility.UNKNOWN_YET,
)

/**
 * 読み終えた分から見せるものを選ぶ条件。
 *
 * @property known 分かっている保存の状態。無い投稿は「外した」とみなさない。
 * @property blocked ブロック中の人。
 * @property deleted 自分が消した投稿。
 */
internal class FavoritesFilter(
    private val known: Map<PostId, KnownFavorite>,
    private val blocked: Set<Uid>,
    private val deleted: Set<PostId>,
) {
    fun isVisible(post: PostView): Boolean = !isRemoved(post.postId) && post.userId !in blocked && post.postId !in deleted

    /**
     * 件数に入れる、表示できない投稿。自分が消した投稿も入れる（読み直した後の数と同じになる）。
     * ブロックした人のものは、投稿者が分かる分だけ除く。
     */
    fun unavailableIdsOf(loaded: Loaded): Set<PostId> {
        val unreadable = loaded.unavailable.filterValues { it == null || it !in blocked }.keys
        val deletedEntries = loaded.entries.filter { it.postId in deleted && it.userId !in blocked }.map { it.postId }
        return (unreadable + deletedEntries).filterNotTo(mutableSetOf(), ::isRemoved)
    }

    fun hasHiddenOrBroken(loaded: Loaded): Boolean =
        loaded.hasBroken ||
            loaded.entries.any { it.userId in blocked && !isRemoved(it.postId) } ||
            loaded.unavailable.any { (postId, author) -> author != null && author in blocked && !isRemoved(postId) }

    private fun isRemoved(postId: PostId): Boolean = known[postId]?.isSaved == false
}

/**
 * [loaded] を [filter] で選び直して入れる。
 * 見える空があれば、全面の失敗を消す。残すと、次に 0 件になったときに、続きを読まずに古い失敗の表示へ戻るため。
 */
internal fun FavoritesUiState.withList(loaded: Loaded, filter: FavoritesFilter): FavoritesUiState {
    val visible = loaded.entries.filter(filter::isVisible)
    return copy(
        visible = visible,
        unavailableCount = filter.unavailableIdsOf(loaded).size,
        hasHiddenOrBroken = filter.hasHiddenOrBroken(loaded),
        hasMore = loaded.resume.hasMore,
        moreError = loaded.moreError,
        stalled = loaded.stalled,
        error = error.takeIf { visible.isEmpty() },
        failedWhileOffline = failedWhileOffline && visible.isEmpty(),
    )
}

/** 一覧の場所に出すもの。NONE_ で始まるものは「表示できる空がありません」で、添える文とボタンが違う。 */
internal enum class FavoritesContent {
    GRID,
    LOADING,
    OFFLINE,
    ERROR,

    /** 続きを読めなかった（再試行を出す）。 */
    NONE_MORE_FAILED,

    /** まだ続きがある（「続きを読み込む」を出す）。 */
    NONE_HAS_MORE,

    /** 表示できない投稿がある（件数を出す）。 */
    NONE_UNAVAILABLE,

    /** ブロックした人の空か、飛ばした文書だけが残っている（理由は書かない）。 */
    NONE_HIDDEN,

    /** お気に入りが 1 件も無い。 */
    EMPTY,
}

/** [state] のときに出すもの。上から順に、先に当たったものにする。 */
internal fun favoritesContentOf(state: FavoritesUiState): FavoritesContent = when {
    state.visible.isNotEmpty() -> FavoritesContent.GRID
    state.isRefreshing || state.isLoadingMore -> FavoritesContent.LOADING
    state.error != null && state.failedWhileOffline -> FavoritesContent.OFFLINE
    state.error != null -> FavoritesContent.ERROR
    state.moreError != null -> FavoritesContent.NONE_MORE_FAILED
    state.hasMore -> FavoritesContent.NONE_HAS_MORE
    state.unavailableCount > 0 -> FavoritesContent.NONE_UNAVAILABLE
    state.hasHiddenOrBroken -> FavoritesContent.NONE_HIDDEN
    else -> FavoritesContent.EMPTY
}

/** 続きを、押されていなくても読んでよいか。失敗の後と読み込み中は読まない。 */
private fun canContinue(state: FavoritesUiState): Boolean =
    state.hasMore && state.error == null && state.moreError == null && !state.isRefreshing && !state.isLoadingMore

/**
 * 末尾の近くまで見えたので続きを読むか。「続きを読み込む」が出ている間は読まない。
 *
 * @param lastVisibleIndex 見えている最後の項目の位置（無ければ -1）。
 * @param totalItemsCount 末尾の表示の 1 項目を含む、項目の数。
 */
internal fun shouldLoadMoreAtEnd(state: FavoritesUiState, lastVisibleIndex: Int, totalItemsCount: Int): Boolean =
    canContinue(state) && !state.stalled && isNearEnd(lastVisibleIndex, totalItemsCount, GRID_LOAD_MORE_THRESHOLD)

/**
 * 外す・消す・ブロックで見える空が無くなったので続きを読むか。「続きを読み込む」が出ている間でも読む
 * （止めるのは、末尾が見えているだけで読み続けることなので）。
 *
 * @param hadVisible その出来事の前に、見える空があったか。
 */
internal fun shouldLoadMoreAfterEmptied(hadVisible: Boolean, state: FavoritesUiState): Boolean =
    hadVisible && state.visible.isEmpty() && canContinue(state)
