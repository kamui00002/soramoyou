// ⭐️ 「反応してくれた人」の画面の状態：読み込みとブロックした人の除外・行のフォロー・計測（android-reacted-users。iOS: ViewModels/ReactedUsersViewModel.swift）
package com.yoshidometoru.soramoyou.feature.reaction

import androidx.lifecycle.ViewModel
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.WriteCapability
import com.yoshidometoru.soramoyou.data.model.AuthorDisplay
import com.yoshidometoru.soramoyou.data.remote.write.WriteGate
import com.yoshidometoru.soramoyou.data.repository.AuthorProfileCache
import com.yoshidometoru.soramoyou.data.repository.BlockListRepository
import com.yoshidometoru.soramoyou.data.repository.BlockedUsers
import com.yoshidometoru.soramoyou.data.repository.FollowRepository
import com.yoshidometoru.soramoyou.data.repository.FollowStateStore
import com.yoshidometoru.soramoyou.data.repository.FollowWriteOutcome
import com.yoshidometoru.soramoyou.data.repository.ReactedUser
import com.yoshidometoru.soramoyou.data.repository.ReactedUsersRepository
import com.yoshidometoru.soramoyou.feature.feed.FeedContent
import com.yoshidometoru.soramoyou.feature.feed.feedErrorMessageRes
import com.yoshidometoru.soramoyou.feature.follow.FollowAction
import com.yoshidometoru.soramoyou.feature.follow.FollowButtonState
import com.yoshidometoru.soramoyou.feature.follow.FollowFailureText
import com.yoshidometoru.soramoyou.feature.follow.canFollow
import com.yoshidometoru.soramoyou.feature.follow.followButtonStateOf
import com.yoshidometoru.soramoyou.feature.follow.followFailureText
import com.yoshidometoru.soramoyou.platform.AnalyticsFacade
import com.yoshidometoru.soramoyou.platform.EventName
import com.yoshidometoru.soramoyou.platform.FollowEventParam
import com.yoshidometoru.soramoyou.platform.ParamValue
import com.yoshidometoru.soramoyou.platform.ReactedUsersEventParam
import com.yoshidometoru.soramoyou.platform.ScreenName
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.launchIn
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * 画面の状態。
 *
 * @property users 表示する人（自分とブロックした人は除いてある）。
 * @property error 行が無いときの読み込みの失敗。次の読み込みを始めたら消す。
 * @property failedWhileOffline [error] が起きた時点でオフラインだったか。
 * @property notice 一覧を残したまま知らせる失敗（引っ張って更新・行のフォローと解除）。
 */
data class ReactedUsersUiState(
    val users: List<ReactedUser> = emptyList(),
    val isRefreshing: Boolean = false,
    val error: AppError? = null,
    val failedWhileOffline: Boolean = false,
    val notice: FollowFailureText? = null,
)

/** [state] のときに出す表示。行があれば、読み直しの間も行を出し続ける。 */
fun reactedUsersContentOf(state: ReactedUsersUiState): FeedContent = when {
    state.users.isNotEmpty() -> FeedContent.LIST
    state.isRefreshing -> FeedContent.LOADING
    state.error != null -> if (state.failedWhileOffline) FeedContent.OFFLINE else FeedContent.ERROR
    else -> FeedContent.EMPTY
}

/**
 * 「反応してくれた人」の ViewModel。作った時点で読む。読み直すのは、引っ張って更新と再試行だけ（プロフィールから戻っても読まない）。
 *
 * 読み込み・ブロック・フォローの扱いは、フォローの一覧（FollowListViewModel）と同じ：
 * - ブロック中の一覧を一度も読めていなければ行を出さずに失敗とし、読めたことがあれば直前の集合で続ける
 * - 行のフォロー状態は、自分のフォロー中と、その後に 1 人ずつ確かめた状態（[FollowStateStore]）から決める。FOLLOW が無効なビルドでは読まない
 * - ログアウトで状態を捨てる仕組みは持たない（ログイン後のナビゲーションごと捨てられる）
 *
 * @param currentUid いまログインしている人の uid（いなければ null）。
 * @param scope この ViewModel の viewModelScope。
 */
class ReactedUsersViewModel(
    private val repository: ReactedUsersRepository,
    private val followRepository: FollowRepository,
    private val followStateStore: FollowStateStore,
    private val blockListRepository: BlockListRepository,
    private val authorProfiles: AuthorProfileCache,
    writeGate: WriteGate,
    private val analytics: AnalyticsFacade,
    val isOnline: StateFlow<Boolean>,
    currentUid: () -> Uid?,
    blockedUsers: BlockedUsers,
    private val scope: CoroutineScope,
) : ViewModel(scope) {

    /** 開いている間は変わらないので、作った時点で 1 回だけ読む（ログアウトすると画面ごと捨てられる）。 */
    private val me: Uid? = currentUid()

    private val followEnabled: Boolean = writeGate.isEnabled(WriteCapability.FOLLOW)

    private val mutableState = MutableStateFlow(ReactedUsersUiState())

    val state: StateFlow<ReactedUsersUiState> = mutableState.asStateFlow()

    /** 名前とアイコン。まだ読めていない人は入っていない（画面は「ユーザー」と出す）。 */
    val authors: StateFlow<Map<Uid, AuthorDisplay>> = authorProfiles.authors

    /**
     * 自分のフォロー中の読み取り。
     * @property since これより後に 1 人ずつ確かめた状態を、[uids] より優先する番号（読み取りを始めた時点）。
     * @property uids 自分がフォローしている人。まだ読めていないか、読めなかったら null。
     */
    private data class OwnFollowing(val since: Long, val uids: Set<Uid>? = null, val failed: Boolean = false)

    private val ownFollowing = MutableStateFlow(OwnFollowing(followStateStore.mark()))

    /** 行の人のボタンの状態。 */
    val follows: StateFlow<Map<Uid, FollowButtonState>> =
        combine(mutableState, followStateStore.exact, followStateStore.inFlight, ownFollowing) { list, exact, inFlight, own ->
            list.users.associate { user ->
                user.uid to followButtonStateOf(
                    canFollow = canFollow(followEnabled, me, user.uid),
                    exact = exact[user.uid],
                    since = own.since,
                    listed = own.uids?.contains(user.uid),
                    loadFailed = own.failed,
                    busy = user.uid in inFlight,
                )
            }
        }.stateIn(scope, SharingStarted.Eagerly, emptyMap())

    /** 自分のフォロー中を読めなかったか（一覧の上に、読めなかったことと再試行を出す）。 */
    val followLoadFailed: StateFlow<Boolean> = ownFollowing.map { it.failed }.stateIn(scope, SharingStarted.Eagerly, false)

    /** 読み直すたびに 1 進める。読み始めたときの値と違えば、その結果は捨てる。 */
    private var generation = 0L

    /** 自分のフォロー中を読み直すたびに 1 進める（一覧とは別に再試行できるため）。 */
    private var ownFollowingGeneration = 0L

    /** ブロック中の人（読んだ一覧と、知らせで届いた人）。 */
    private var blocked: Set<Uid> = emptySet()

    /** いまの読み直しを始めた後に、知らせで届いたブロックの相手。読んだ一覧が古くても外さないために足す。 */
    private var blockedSinceRefresh: Set<Uid> = emptySet()

    /** ブロック中の一覧を一度でも読めたか。 */
    private var blockedLoaded = false

    init {
        blockedUsers.events.onEach(::excludeBlocked).launchIn(scope)
        refresh()
    }

    /** 画面名を送る。行き先が呼ぶのは、戻る履歴の 1 枚ごとに 1 回。 */
    fun onScreenShown() {
        analytics.logScreen(ScreenName.REACTED_USERS)
    }

    // ── 読み込み ──

    /** 読み直す（最初の表示・引っ張って更新・再試行）。いまの行は、結果が届くまで残す。 */
    fun refresh() {
        val self = me ?: return
        val gen = ++generation
        blockedSinceRefresh = emptySet()
        mutableState.update { it.copy(isRefreshing = true, error = null, failedWhileOffline = false, notice = null) }
        scope.launch {
            val blockList = blockListRepository.blockedIds()
            if (gen != generation) return@launch
            when (blockList) {
                is AppResult.Ok -> {
                    blocked = blockList.value + blockedSinceRefresh
                    blockedLoaded = true
                    // この後の読み取りが失敗すると今の行が残るので、ほかの端末でブロックした人はここで消す
                    mutableState.update { state -> state.copy(users = state.users.filterNot { it.uid in blocked }) }
                }
                // 失敗の記録は BlockListRepository が済ませている
                is AppResult.Err -> if (!blockedLoaded) {
                    fail(blockList.error)
                    return@launch
                }
            }
            loadOwnFollowing()
            val result = repository.load(self)
            if (gen != generation) return@launch
            when (result) {
                is AppResult.Err -> {
                    analytics.logError(result.error, "$CONTEXT.load")
                    fail(result.error)
                }
                is AppResult.Ok -> {
                    val users = result.value.users.filterNot { it.uid in blocked }
                    mutableState.update { it.copy(users = users, isRefreshing = false) }
                    // 全員分を読み終えるまで戻らないので、行を出すのとは別に読む
                    scope.launch { authorProfiles.ensure(users.mapTo(mutableSetOf()) { it.uid }) }
                    analytics.logEvent(
                        EventName.REACTED_USERS_LOADED,
                        mapOf(
                            ReactedUsersEventParam.USER_COUNT to ParamValue.L(users.size.toLong()),
                            ReactedUsersEventParam.POST_WINDOW to ParamValue.L(result.value.postWindow.toLong()),
                            ReactedUsersEventParam.LIKE_COUNT to ParamValue.L(result.value.likeCount.toLong()),
                        ),
                    )
                }
            }
        }
    }

    /** 自分のフォロー中を読めなかった後に、それだけを読み直す。一覧はそのまま残す。 */
    fun retryOwnFollowing() {
        if (ownFollowing.value.failed) loadOwnFollowing()
    }

    /** 読み込みの失敗を表示に入れる。行があれば残して知らせるだけにする。 */
    private fun fail(error: AppError) {
        val offline = !isOnline.value
        mutableState.update { state ->
            val done = state.copy(isRefreshing = false)
            if (state.users.isNotEmpty()) {
                done.copy(notice = FollowFailureText(R.string.follow_list_refresh_failed_title, feedErrorMessageRes(error)))
            } else {
                done.copy(error = error, failedWhileOffline = offline)
            }
        }
    }

    private fun loadOwnFollowing() {
        if (!followEnabled) return
        val gen = ++ownFollowingGeneration
        val startedAt = followStateStore.mark()
        ownFollowing.update { it.copy(failed = false) }
        scope.launch {
            val result = followRepository.ownFollowing()
            if (gen != ownFollowingGeneration) return@launch
            when (result) {
                is AppResult.Ok -> ownFollowing.value = OwnFollowing(startedAt, uids = result.value)
                is AppResult.Err -> {
                    analytics.logError(result.error, "$CONTEXT.loadOwnFollowingIds")
                    ownFollowing.value = OwnFollowing(startedAt, failed = true)
                }
            }
        }
    }

    /** ブロックした [uid] の行を消し、読んでいる途中の結果からも除く。 */
    private fun excludeBlocked(uid: Uid) {
        blocked = blocked + uid
        blockedSinceRefresh = blockedSinceRefresh + uid
        mutableState.update { state -> state.copy(users = state.users.filterNot { it.uid == uid }) }
    }

    // ── 行のフォロー ──

    /**
     * 行の人 [uid] へのフォローを、望む状態 [desired] にそろえる。解除しても行は残す。
     * 画面を離れても、書き込みと計測は最後まで行う。書き込みの失敗の記録は [FollowRepository] が済ませている。
     */
    fun setFollowing(uid: Uid, desired: Boolean) {
        val current = follows.value[uid]
        if (current !is FollowButtonState.Ready || current.busy || !isOnline.value) return
        dismissNotice()
        scope.launch {
            val outcome = withContext(NonCancellable) {
                followStateStore.setFollowing(uid, desired).also {
                    if (it is FollowWriteOutcome.Done) {
                        analytics.logEvent(if (desired) EventName.FOLLOW_LIST_FOLLOWED else EventName.FOLLOW_LIST_UNFOLLOWED, FOLLOW_PARAMS)
                    }
                }
            }
            if (outcome is FollowWriteOutcome.Failed) {
                val text = followFailureText(if (desired) FollowAction.FOLLOW else FollowAction.UNFOLLOW, outcome.error)
                mutableState.update { it.copy(notice = text) }
            }
        }
    }

    /** 失敗の知らせを閉じた。 */
    fun dismissNotice() {
        mutableState.update { it.copy(notice = null) }
    }

    private companion object {
        /** 記録の発生箇所の前置き。 */
        const val CONTEXT = "ReactedUsersViewModel"

        /** フォロー・解除の計測の項目。`is_own_list` は iOS に合わせて常に true（自分の投稿への反応の一覧なので）。 */
        val FOLLOW_PARAMS: Map<String, ParamValue> = mapOf(
            FollowEventParam.LIST_TYPE to ParamValue.S(FollowEventParam.LIST_TYPE_REACTED_USERS),
            FollowEventParam.IS_OWN_LIST to ParamValue.B(true),
        )
    }
}
