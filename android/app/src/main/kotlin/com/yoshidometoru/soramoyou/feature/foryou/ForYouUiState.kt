// ⭐️ 「あなた向け」の状態と、その状態で出すものの決定（android-for-you 要件 5・6）
package com.yoshidometoru.soramoyou.feature.foryou

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.feature.feed.FeedContent
import com.yoshidometoru.soramoyou.feature.feed.FeedUiState

/** 読み込みの種類。先頭からか、続きか。 */
internal enum class ForYouLoading { NONE, HEAD, MORE }

/** 失敗と、その時オフラインだったか。2 つの失敗が 1 つの印を取り合わないように、組で持つ。 */
internal data class ForYouFailure(val error: AppError, val offline: Boolean)

/**
 * 「あなた向け」の状態。
 *
 * @property started 先頭からの読み込みを 1 度でも始めたか。
 * @property ended 続きが無いと分かったか。
 * @property error 全面の失敗か、続きの失敗。次の読み込みを始めたら消す。
 * @property partialError 一部の失敗（タグか、投稿の問い合わせの一部を読めなかった）。先頭から読み直した結果が出るまで残す。
 * @property followsAny フォロー中の人かフォロー中のタグが 1 件以上あるか（補いのタグは数えない）。0 件の文を選ぶのに使う。
 * @property listNumber 一覧を置き換えるたびに 1 進める。一覧の位置を先頭に戻す印。
 */
internal data class ForYouUiState(
    val posts: List<PostView> = emptyList(),
    val loading: ForYouLoading = ForYouLoading.NONE,
    val started: Boolean = false,
    val ended: Boolean = false,
    val error: ForYouFailure? = null,
    val partialError: ForYouFailure? = null,
    val followsAny: Boolean = false,
    val listNumber: Long = 0,
) {
    /** 全面の失敗として見せる失敗。 */
    val failure: ForYouFailure? get() = error ?: partialError
}

/**
 * [state] のときに出すもの。
 *
 * 投稿が無いときは、読み込み中を何より先に見る。一部の失敗のまま 0 件で読み終えた後に再試行すると、前の `ended` と `partialError` が
 * 残っていて、失敗の表示のまま止まって見えるため。続きがあるうちは、0 件とは言わずに読み込み中を出す。
 */
internal fun forYouContentOf(state: ForYouUiState): FeedContent = when {
    state.posts.isNotEmpty() -> FeedContent.LIST
    !state.started || state.loading == ForYouLoading.HEAD -> FeedContent.LOADING
    state.error != null -> failureContentOf(state.error)
    !state.ended -> FeedContent.LOADING
    state.partialError != null -> failureContentOf(state.partialError)
    else -> FeedContent.EMPTY
}

private fun failureContentOf(failure: ForYouFailure): FeedContent = if (failure.offline) FeedContent.OFFLINE else FeedContent.ERROR

/** 一覧の先頭に「一部の投稿を読み込めませんでした」を出すか。 */
internal fun showsPartialFailure(state: ForYouUiState): Boolean = state.posts.isNotEmpty() && state.partialError != null

/**
 * 「すべて」と同じ部品（FeedBody）に渡す形へ写す。
 *
 * - 失敗の表示は `error` が空だと文を決められないので、全面の失敗では一部の失敗も入れる
 * - 一覧のときは続きの失敗だけを入れる（一部の失敗を入れると、末尾に失敗が出て続きの読み込みも止まる）
 * - 一部の失敗があるときは「すべての投稿を表示しました」を出さない
 */
internal fun ForYouUiState.toFeedUiState(): FeedUiState {
    val shown = when (forYouContentOf(this)) {
        FeedContent.ERROR, FeedContent.OFFLINE -> failure
        else -> error
    }
    return FeedUiState(
        posts = posts,
        isRefreshing = loading == ForYouLoading.HEAD,
        isLoadingMore = loading == ForYouLoading.MORE,
        reachedEnd = ended && partialError == null,
        error = shown?.error,
        failedWhileOffline = shown?.offline == true,
    )
}
