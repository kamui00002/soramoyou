// ⭐️ フォロワー一覧・フォロー中一覧の画面の状態：読み込みとブロックした人の除外・行のフォロー・フォロワーの削除・計測（Android のフォロー。要件 3・4・5・7.7・7.12・9.10〜9.12）
package com.yoshidometoru.soramoyou.feature.follow

import androidx.lifecycle.ViewModel
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.WriteCapability
import com.yoshidometoru.soramoyou.data.model.FollowListKind
import com.yoshidometoru.soramoyou.data.model.FollowRow
import com.yoshidometoru.soramoyou.data.model.PublicProfileView
import com.yoshidometoru.soramoyou.data.remote.read.RawCursor
import com.yoshidometoru.soramoyou.data.remote.write.WriteGate
import com.yoshidometoru.soramoyou.data.repository.BlockListRepository
import com.yoshidometoru.soramoyou.data.repository.BlockedUsers
import com.yoshidometoru.soramoyou.data.repository.FollowRepository
import com.yoshidometoru.soramoyou.data.repository.FollowStateStore
import com.yoshidometoru.soramoyou.data.repository.FollowWriteOutcome
import com.yoshidometoru.soramoyou.data.repository.ProfileRepository
import com.yoshidometoru.soramoyou.feature.feed.FeedContent
import com.yoshidometoru.soramoyou.feature.feed.FeedViewModel
import com.yoshidometoru.soramoyou.feature.feed.feedErrorMessageRes
import com.yoshidometoru.soramoyou.platform.AnalyticsFacade
import com.yoshidometoru.soramoyou.platform.EventName
import com.yoshidometoru.soramoyou.platform.FollowEventParam
import com.yoshidometoru.soramoyou.platform.ParamValue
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
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext

/**
 * 一覧の状態。
 *
 * @property rows 表示する行（ブロックした人と、この画面で削除したフォロワーは除いてある）。
 * @property profiles 行の人の公開プロフィール。読めていない人は入っていない（画面は「ユーザー」と出す）。
 * @property next 続きの起点。
 * @property reachedEnd 続きが無いと分かったか。サーバーから届いた文書の数で決まり、表示した行の数では決めない。
 * @property error 行が無いときの読み込みの失敗か、続きの失敗。次の読み込みを始めたら消す。
 * @property failedWhileOffline [error] が起きた時点でオフラインだったか。
 * @property removalCandidate フォロワーの削除の確認を出している行。
 * @property isRemoving フォロワーの削除の通信中か。この間は全ての「削除」を押せない。
 * @property removed 直前に削除に成功した行。読み上げに使う。次の確認を出すか読み直すと消す。
 * @property removedAnnounced [removed] をもう読み上げたか。プロフィールからの戻りや回転で画面が作り直されても、もう一度読まないために覚える。
 * @property notice 一覧を残したまま知らせる失敗（引っ張って更新・行のフォローと解除・フォロワーの削除）。
 */
data class FollowListUiState(
    val rows: List<FollowRow> = emptyList(),
    val profiles: Map<Uid, PublicProfileView> = emptyMap(),
    val next: RawCursor? = null,
    val reachedEnd: Boolean = false,
    val isRefreshing: Boolean = false,
    val isLoadingMore: Boolean = false,
    val error: AppError? = null,
    val failedWhileOffline: Boolean = false,
    val removalCandidate: FollowRow? = null,
    val isRemoving: Boolean = false,
    val removed: FollowRow? = null,
    val removedAnnounced: Boolean = false,
    val notice: FollowFailureText? = null,
)

/**
 * [state] のときに出す表示。決め方はフィード（feedContentOf）と同じ。
 * 行が無くても、続きが無いと分かるまでは 0 件と出さず、空の一覧を出して末尾で続きを読む。
 */
fun followListContentOf(state: FollowListUiState): FeedContent = when {
    state.rows.isNotEmpty() -> FeedContent.LIST
    state.isRefreshing -> FeedContent.LOADING
    state.error != null -> if (state.failedWhileOffline) FeedContent.OFFLINE else FeedContent.ERROR
    state.reachedEnd -> FeedContent.EMPTY
    else -> FeedContent.LIST
}

/**
 * フォロワー一覧・フォロー中一覧の ViewModel（iOS の `FollowListViewModel`）。作った時点で先頭を読む。
 *
 * - ブロック中の一覧を読んでから 1 ページ目を読む。一度も読めていなければ行を出さずに失敗とし、読めたことがあれば直前の集合で続ける。
 * - 除いて 0 行になったページで続きがあれば、続けて次を読む（上限は [FeedViewModel.MAX_EMPTY_PAGE_FOLLOW_UPS]）。
 * - 引っ張って更新に失敗しても、行を残して知らせる（投稿の一覧は空にするが、こちらは要件 3.13 で残す）。
 * - 行のフォロー状態は、自分のフォロー中（最大 150 人）と、その後に 1 人ずつ確かめた状態（[FollowStateStore]）から決める。
 *   自分のフォロー中一覧では、届いた行を全てフォロー中とみなし、読まない。FOLLOW が無効なビルドでも読まない。
 * - ログアウトで状態を捨てる仕組みは持たない。ログイン後のナビゲーションごと捨てられるため（UserProfileViewModel と同じ）。
 *
 * @param kind 一覧の種類。
 * @param owner 一覧の持ち主。
 * @param isOnline 接続の有無。
 * @param currentUid いまログインしている人の uid（いなければ null）。
 * @param scope この ViewModel の viewModelScope。
 */
class FollowListViewModel(
    val kind: FollowListKind,
    private val owner: Uid,
    private val followRepository: FollowRepository,
    private val followStateStore: FollowStateStore,
    private val blockListRepository: BlockListRepository,
    private val profileRepository: ProfileRepository,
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

    private val isOwnList: Boolean = me == owner

    /** 自分のフォロワー一覧か。「フォローバック」と「削除」は、ここだけに出す。 */
    val isOwnFollowersList: Boolean = isOwnList && kind == FollowListKind.FOLLOWERS

    /** 「削除」を出すか。 */
    val canRemove: Boolean = isOwnFollowersList && followEnabled

    /** 自分のフォロー中一覧か。届いた行の全員がフォロー中なので、150 人の読み取りが要らない。 */
    private val everyRowIsFollowed: Boolean = isOwnList && kind == FollowListKind.FOLLOWING

    private val mutableState = MutableStateFlow(FollowListUiState())

    val state: StateFlow<FollowListUiState> = mutableState.asStateFlow()

    /**
     * 自分のフォロー中の読み取り。
     * @property since これより後に 1 人ずつ確かめた状態を、[uids] より優先する番号（読み取りを始めた時点）。
     * @property uids 自分がフォローしている人。まだ読めていないか、読めなかったら null。
     */
    private data class OwnFollowing(val since: Long, val uids: Set<Uid>? = null, val failed: Boolean = false)

    private val ownFollowing = MutableStateFlow(OwnFollowing(followStateStore.mark()))

    /** 行の人のボタンの状態。行が増えた直後に入っていない人は、読み終えるまで [FollowButtonState.Checking] とみなす。 */
    val follows: StateFlow<Map<Uid, FollowButtonState>> =
        combine(mutableState, followStateStore.exact, followStateStore.inFlight, ownFollowing) { list, exact, inFlight, own ->
            list.rows.associate { row ->
                row.uid to followButtonStateOf(
                    canFollow = canFollow(followEnabled, me, row.uid),
                    exact = exact[row.uid],
                    since = own.since,
                    listed = if (everyRowIsFollowed) true else own.uids?.contains(row.uid),
                    loadFailed = own.failed,
                    busy = row.uid in inFlight,
                )
            }
        }.stateIn(scope, SharingStarted.Eagerly, emptyMap())

    /** 自分のフォロー中を読めなかったか（一覧の上に、読めなかったことと再試行を出す）。 */
    val followLoadFailed: StateFlow<Boolean> = ownFollowing.map { it.failed }.stateIn(scope, SharingStarted.Eagerly, false)

    /** 先頭から読み直すたびに 1 進める。読み始めたときの値と違えば、その結果は捨てる。 */
    private var generation = 0L

    /** 自分のフォロー中を読み直すたびに 1 進める（一覧とは別に再試行できるため）。 */
    private var ownFollowingGeneration = 0L

    /** ブロック中の人（読んだ一覧と、知らせで届いた人）。続きのページでも使う。 */
    private var blocked: Set<Uid> = emptySet()

    /** いまの読み直しを始めた後に、知らせで届いたブロックの相手。読んだ一覧が古くても外さないために足す。 */
    private var blockedSinceRefresh: Set<Uid> = emptySet()

    /** ブロック中の一覧を一度でも読めたか。 */
    private var blockedLoaded = false

    /** いまの読み直しを始めた後に削除したフォロワー。前に読み始めた古い結果で、行が戻らないようにする。 */
    private var removedSinceRefresh: Set<Uid> = emptySet()

    /** 行の人のプロフィールを同時に読む数の上限（続きのページと重なっても、合わせてこの数）。 */
    private val profilePermits = Semaphore(MAX_CONCURRENT_PROFILES)

    init {
        blockedUsers.events.onEach(::excludeBlocked).launchIn(scope)
        refresh()
    }

    /** 画面名と `follow_list_opened` を送る。画面が呼ぶのは戻る履歴の 1 枚ごとに 1 回。 */
    fun onScreenShown() {
        analytics.logScreen(if (kind == FollowListKind.FOLLOWERS) ScreenName.FOLLOWERS_LIST else ScreenName.FOLLOWING_LIST)
        analytics.logEvent(EventName.FOLLOW_LIST_OPENED, listParams(isOwnList))
    }

    // ── 読み込み ──

    /** 先頭から読み直す（最初の表示・引っ張って更新・全面の再試行）。いまの行は、1 ページ目が届くまで残す。 */
    fun refresh() {
        val gen = ++generation
        blockedSinceRefresh = emptySet()
        removedSinceRefresh = emptySet()
        mutableState.update { it.copy(isRefreshing = true, isLoadingMore = false, error = null, failedWhileOffline = false, removed = null, notice = null) }
        scope.launch {
            val result = blockListRepository.blockedIds()
            if (gen != generation) return@launch
            when (result) {
                is AppResult.Ok -> {
                    blocked = result.value + blockedSinceRefresh
                    blockedLoaded = true
                }
                // 失敗の記録は BlockListRepository が済ませている
                is AppResult.Err -> if (!blockedLoaded) {
                    fail(result.error, first = true)
                    return@launch
                }
            }
            loadOwnFollowing()
            load(after = null, gen = gen, context = "$CONTEXT.refresh")
        }
    }

    /** 続きを読んで末尾に足す。読み込み中・続きなしなら何もしない。続きの失敗の再試行もこれ。 */
    fun loadMore() {
        val current = mutableState.value
        if (current.isLoadingMore || current.isRefreshing || current.reachedEnd || !blockedLoaded) return
        // 先頭をまだ読めていないときの再試行は refresh で行う（起点が無いので、ここで読むと先頭の読み込みになる）
        if (current.next == null) return
        val gen = generation
        mutableState.update { it.copy(isLoadingMore = true, error = null, failedWhileOffline = false) }
        scope.launch { load(after = current.next, gen = gen, context = "$CONTEXT.loadMore") }
    }

    /** 自分のフォロー中を読めなかった後に、それだけを読み直す。一覧はそのまま残す。 */
    fun retryOwnFollowing() {
        if (ownFollowing.value.failed) loadOwnFollowing()
    }

    /** [after] から 1 ページ読み、表示する行が 0 で続きがあれば、上限まで続けて読む。 */
    private suspend fun load(after: RawCursor?, gen: Long, context: String) {
        var cursor = after
        var followUps = 0
        while (true) {
            val startedAt = followStateStore.mark()
            val result = followRepository.page(kind, owner, cursor)
            if (gen != generation) return
            when (result) {
                is AppResult.Err -> {
                    analytics.logError(result.error, context)
                    fail(result.error, first = cursor == null)
                    return
                }
                is AppResult.Ok -> {
                    val page = result.value
                    val first = cursor == null
                    var added: List<FollowRow> = emptyList()
                    mutableState.update { state ->
                        val known = if (first) emptySet() else state.rows.mapTo(mutableSetOf()) { it.followId }
                        added = page.rows
                            .filterNot { it.uid in blocked || it.uid in removedSinceRefresh || it.followId in known }
                            .distinctBy { it.followId }
                        state.copy(rows = if (first) added else state.rows + added, next = page.next, reachedEnd = page.reachedEnd)
                    }
                    // 自分のフォロー中一覧は、届いた時点の行が「フォロー中」。読み始める前に確かめた状態は使わない
                    if (first && everyRowIsFollowed) ownFollowing.value = OwnFollowing(startedAt)
                    loadProfiles(added.map { it.uid }, gen)
                    // 続きの有無は page.reachedEnd だけで決める。除いた後の行の数で決めると、全員がブロック中のページで止まる
                    if (added.isNotEmpty() || page.reachedEnd || followUps >= FeedViewModel.MAX_EMPTY_PAGE_FOLLOW_UPS) break
                    followUps++
                    cursor = page.next
                }
            }
        }
        mutableState.update { it.copy(isRefreshing = false, isLoadingMore = false) }
    }

    /** 読み込みの失敗を表示に入れる。[first] は先頭の読み込みか。先頭の失敗でも、行があれば残して知らせるだけにする。 */
    private fun fail(error: AppError, first: Boolean) {
        val offline = !isOnline.value
        mutableState.update { state ->
            val done = state.copy(isRefreshing = false, isLoadingMore = false)
            if (first && state.rows.isNotEmpty()) {
                done.copy(notice = FollowFailureText(R.string.follow_list_refresh_failed_title, feedErrorMessageRes(error)))
            } else {
                done.copy(error = error, failedWhileOffline = offline)
            }
        }
    }

    /** 行の人の公開プロフィールを読む。読めなければ入れない（行は「ユーザー」のまま残り、次の読み直しでもう一度読む）。 */
    private fun loadProfiles(uids: List<Uid>, gen: Long) {
        uids.distinct().forEach { uid ->
            scope.launch {
                val result = profilePermits.withPermit { if (gen == generation) profileRepository.fetchPublic(uid) else return@launch }
                if (gen != generation || result !is AppResult.Ok) return@launch
                mutableState.update { it.copy(profiles = it.profiles + (uid to result.value)) }
            }
        }
    }

    private fun loadOwnFollowing() {
        if (!followEnabled || me == null || everyRowIsFollowed) return
        val gen = ++ownFollowingGeneration
        val startedAt = followStateStore.mark()
        ownFollowing.update { it.copy(failed = false) }
        scope.launch {
            val result = followRepository.ownFollowing()
            if (gen != ownFollowingGeneration) return@launch
            when (result) {
                is AppResult.Ok -> ownFollowing.value = OwnFollowing(startedAt, uids = result.value)
                is AppResult.Err -> {
                    analytics.logError(result.error, "$CONTEXT.ownFollowing")
                    ownFollowing.value = OwnFollowing(startedAt, failed = true)
                }
            }
        }
    }

    /** ブロックした [uid] の行を消し、続きのページからも除く。 */
    private fun excludeBlocked(uid: Uid) {
        blocked = blocked + uid
        blockedSinceRefresh = blockedSinceRefresh + uid
        removeRows(uid)
    }

    private fun removeRows(uid: Uid) {
        mutableState.update { state ->
            state.copy(
                rows = state.rows.filterNot { it.uid == uid },
                removalCandidate = state.removalCandidate?.takeIf { it.uid != uid },
            )
        }
    }

    // ── 行のフォロー ──

    /**
     * 行の人 [uid] へのフォローを、望む状態 [desired] にそろえる。解除しても行は残す。
     * 画面を離れても、書き込みと計測は最後まで行う。
     */
    fun setFollowing(uid: Uid, desired: Boolean) {
        val current = follows.value[uid]
        if (current !is FollowButtonState.Ready || current.busy || !isOnline.value) return
        dismissNotice()
        scope.launch {
            val outcome = withContext(NonCancellable) {
                followStateStore.setFollowing(uid, desired).also {
                    if (it is FollowWriteOutcome.Done) {
                        val event = if (desired) EventName.FOLLOW_LIST_FOLLOWED else EventName.FOLLOW_LIST_UNFOLLOWED
                        analytics.logEvent(event, listParams(isOwnFollowersList))
                    }
                }
            }
            if (outcome is FollowWriteOutcome.Failed) {
                notify(followFailureText(if (desired) FollowAction.FOLLOW else FollowAction.UNFOLLOW, outcome.error))
            }
        }
    }

    // ── フォロワーの削除 ──

    /** 「削除」を押した。確認を出す。 */
    fun requestRemove(row: FollowRow) {
        if (!canRemove || !isOnline.value) return
        mutableState.update { if (it.isRemoving || it.removalCandidate != null) it else it.copy(removalCandidate = row, removed = null) }
    }

    /** 確認を取り消した。 */
    fun cancelRemove() {
        mutableState.update { it.copy(removalCandidate = null) }
    }

    /**
     * 確認で「フォロワーから削除」を押した。確認を出していなければ何もしない（二度押しを通さない）。
     * 画面を離れても、書き込みと計測は最後まで行う。自分から相手へのフォローには触れない。
     */
    fun confirmRemove() {
        val target = mutableState.value.removalCandidate ?: return
        mutableState.update { it.copy(removalCandidate = null, isRemoving = true, notice = null) }
        scope.launch {
            val result = withContext(NonCancellable) {
                followRepository.removeFollower(target.uid).also {
                    if (it is AppResult.Ok) analytics.logEvent(EventName.FOLLOWER_REMOVED)
                }
            }
            when (result) {
                is AppResult.Ok -> {
                    removedSinceRefresh = removedSinceRefresh + target.uid
                    removeRows(target.uid)
                    mutableState.update { it.copy(removed = target, removedAnnounced = false) }
                }
                is AppResult.Err -> notify(followFailureText(FollowAction.REMOVE_FOLLOWER, result.error))
            }
            mutableState.update { it.copy(isRemoving = false) }
        }
    }

    /** 削除に成功したことの文を、画面が出した。 */
    fun onRemovedAnnounced() {
        mutableState.update { it.copy(removedAnnounced = true) }
    }

    /** 失敗の知らせを閉じた。 */
    fun dismissNotice() {
        mutableState.update { it.copy(notice = null) }
    }

    private fun notify(text: FollowFailureText) {
        mutableState.update { it.copy(notice = text) }
    }

    private fun listParams(isOwn: Boolean): Map<String, ParamValue> = mapOf(
        FollowEventParam.LIST_TYPE to ParamValue.S(kind.analyticsValue),
        FollowEventParam.IS_OWN_LIST to ParamValue.B(isOwn),
    )

    private companion object {
        /** 記録の発生箇所の前置き。 */
        const val CONTEXT = "FollowListViewModel"

        /** 行の人のプロフィールを同時に読む数。 */
        const val MAX_CONCURRENT_PROFILES = 8
    }
}
