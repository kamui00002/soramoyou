// ⭐️ 他人のプロフィールの画面の状態：公開プロフィール・公開投稿だけの一覧（タスク 15.2・要件 10.3〜10.5・16.2・16.3）・フォローとブロック（android-follow 要件 1・2・7）
package com.yoshidometoru.soramoyou.feature.profile

import androidx.lifecycle.ViewModel
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.WriteCapability
import com.yoshidometoru.soramoyou.data.remote.write.WriteGate
import com.yoshidometoru.soramoyou.data.repository.BlockedUsers
import com.yoshidometoru.soramoyou.data.repository.FollowChange
import com.yoshidometoru.soramoyou.data.repository.FollowStateStore
import com.yoshidometoru.soramoyou.data.repository.FollowWriteOutcome
import com.yoshidometoru.soramoyou.data.repository.ModerationRepository
import com.yoshidometoru.soramoyou.data.repository.ProfileRepository
import com.yoshidometoru.soramoyou.data.repository.SessionState
import com.yoshidometoru.soramoyou.feature.feed.FeedUiState
import com.yoshidometoru.soramoyou.feature.follow.FollowAction
import com.yoshidometoru.soramoyou.feature.follow.FollowButtonState
import com.yoshidometoru.soramoyou.feature.follow.FollowFailureText
import com.yoshidometoru.soramoyou.feature.follow.canFollow
import com.yoshidometoru.soramoyou.feature.follow.followButtonStateOf
import com.yoshidometoru.soramoyou.feature.follow.followFailureText
import com.yoshidometoru.soramoyou.feature.moderation.ModerationUiState
import com.yoshidometoru.soramoyou.feature.moderation.PostModeration
import com.yoshidometoru.soramoyou.platform.AnalyticsFacade
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.launchIn
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

/** 投稿者のプロフィールを開くときの行き先。自分なら自分のプロフィール、他人なら他人のプロフィール（2026-10-06 ユーザー判断）。 */
sealed interface ProfileDestination {
    data object Own : ProfileDestination
    data class Other(val uid: Uid) : ProfileDestination
}

/** 投稿者 [author] のプロフィールを開くときの行き先。ログイン中のユーザー本人なら [ProfileDestination.Own]。 */
fun profileDestinationOf(author: Uid, session: SessionState): ProfileDestination =
    if ((session as? SessionState.SignedIn)?.uid == author) ProfileDestination.Own else ProfileDestination.Other(author)

/**
 * 画面に出すフォロワー数。読んだ値 [base] と、自分のフォロー・解除で動いた数 [delta] の組で持つ（LikeCountOverride と同じ考え方）。
 * サーバーは人数を後から数え直すので、書いた直後に読み直すと古い値が返る。その間も、押した結果を消さずに出すため。
 */
internal data class FollowersAdjustment(val base: Long, val delta: Long = 0) {

    /** 画面に出す人数。0 未満にはしない。 */
    val shown: Long get() = maxOf(0L, base + delta)

    /** 読み直した値 [read] を受け取る。同じ値なら、サーバーはまだ数え直していないとみなして [delta] を残す。違えば読んだ値だけにする。 */
    fun reread(read: Long): FollowersAdjustment = if (read == base) this else FollowersAdjustment(read)
}

/**
 * 他人のプロフィールの画面の ViewModel（iOS の `UserProfileViewModel`）。作った時点で、公開プロフィールと公開投稿の先頭を読む。
 *
 * - 公開プロフィールが無い・中の id が一致しないときは、ProfileRepository が返す代替表示をそのまま出す（失敗ではない）。
 *   取得自体の失敗だけを記録して、再試行付きの失敗にする。
 * - 投稿の一覧は公開投稿だけ（[ProfileRepository.userPublicPostsPage]。公開範囲の条件はクエリの形から外せない：要件 10.5）。
 * - 画面名は送らない（iOS が計測している 4 つの画面に他人のプロフィールは無い：ScreenName）。
 * - ログアウトで状態を捨てる仕組みは持たない。ログアウトするとログイン後のナビゲーションごと捨てられ、この画面には戻れないため
 *   （PostDetailViewModel と同じ）。
 * - フォローの状態は、見出し・投稿とは別に読む。読めなくても未フォローと決めつけない。FOLLOW が無効なビルドと自分では、読まずボタンも出さない。
 *   引っ張って更新では、読み終えるまで前の状態を出し続け、読めなかったら「確認できません」にする（読んでいる間に押した結果があれば、それを出す）。
 * - フォローの後も投稿は読み直さない（公開投稿だけのまま）。フォローの計測は送らない（iOS もこの画面では送らない）。
 * - ブロックの確認・送信中とフォローの通信中は、互いに始められない（サーバーがフォローを消した後に、フォローが作られるのを防ぐ）。
 *   ブロックできた後も、この画面がある間はフォローを始められない（投稿の詳細など、別の画面からブロックして戻ったときも同じ）。
 *   解除の知らせは無いので、画面を残したまま別の画面で解除したときは、開き直すとフォローできる（2026-12-26 利用者の決定）。
 *
 * @param uid 開いたプロフィールの持ち主。
 * @param isOnline 接続の有無（NetworkMonitor.isOnline）。
 * @param currentUid いまログインしている人の uid（いなければ null）。
 * @param blockedUsers ブロックできたことの知らせと、送っている途中の相手（アプリ全体で 1 つ）。
 * @param scope この ViewModel の viewModelScope。
 */
class UserProfileViewModel(
    private val uid: Uid,
    private val profileRepository: ProfileRepository,
    private val analytics: AnalyticsFacade,
    val isOnline: StateFlow<Boolean>,
    private val followStateStore: FollowStateStore,
    writeGate: WriteGate,
    currentUid: () -> Uid?,
    moderationRepository: ModerationRepository,
    blockedUsers: BlockedUsers,
    private val scope: CoroutineScope,
) : ViewModel(scope) {

    private val mutableHeader = MutableStateFlow<ProfileHeaderState>(ProfileHeaderState.Loading)

    /** 見出しの状態。 */
    val header: StateFlow<ProfileHeaderState> = mutableHeader.asStateFlow()

    private val loader = ProfilePostsLoader({ profileRepository.userPublicPostsPage(uid, it) }, analytics, isOnline, scope, CONTEXT)

    /** 公開投稿だけの一覧。 */
    val posts: StateFlow<FeedUiState> = loader.state

    /** 見出しを読み込み中か（二重の取得を防ぐ）。 */
    private var loadingHeader = false

    /** 見出しに出すフォロワー数。見出しを読めていない間は null。 */
    private var followers: FollowersAdjustment? = null

    /** この人をフォローできるか。開いている間は変わらないので、作った時点で 1 回だけ決める（ログアウトすると画面ごと捨てられる）。 */
    private val canFollow: Boolean = canFollow(writeGate.isEnabled(WriteCapability.FOLLOW), currentUid(), uid)

    /**
     * フォローの状態の読み取り。
     * @property since これより後に確かめた状態だけを使う番号。開いた時点から始め、読めなかったら、その読み取りを始めた時点へ進める。
     */
    private data class FollowReading(val since: Long, val failed: Boolean)

    private val followReading = MutableStateFlow(FollowReading(followStateStore.mark(), failed = false))

    /** フォローの状態を読み込み中か（二重の取得を防ぐ）。 */
    private var loadingFollow = false

    /** フォローのボタンの状態。 */
    val follow: StateFlow<FollowButtonState> =
        combine(followStateStore.exact, followStateStore.inFlight, followReading) { exact, inFlight, reading ->
            followButtonStateOf(canFollow, exact[uid], reading.since, listed = null, loadFailed = reading.failed, busy = uid in inFlight)
        }.stateIn(scope, SharingStarted.Eagerly, if (canFollow) FollowButtonState.Checking else FollowButtonState.Hidden)

    private val mutableFollowFailure = MutableStateFlow<FollowFailureText?>(null)

    /** 直前のフォロー・解除の失敗の文。閉じるか、次に押したら null。 */
    val followFailure: StateFlow<FollowFailureText?> = mutableFollowFailure.asStateFlow()

    /** ブロックの確認・送信・失敗の状態。始めるときは [requestBlock] を使う（フォローの通信中かを見るため）。 */
    val moderation: PostModeration = PostModeration(moderationRepository, writeGate, isOnline, currentUid, blockedUsers, scope)

    /** この画面を開いている間に、どこかの画面でこの人をブロックできたか。 */
    private val blockedWhileOpen = MutableStateFlow(false)

    /** フォローのボタンを押せなくするか。ブロックの確認中・送信中と、できた後。画面と [setFollowing] の両方が、同じ条件（[locksFollow]）で決める。 */
    val followLocked: StateFlow<Boolean> =
        combine(moderation.state, blockedWhileOpen, ::locksFollow).stateIn(scope, SharingStarted.Eagerly, false)

    /** この人をブロックできるか（「…」を出すか）。投稿の件数と見出しの成否には関わらない。 */
    val canBlock: Boolean = moderation.canBlockUser(uid)

    init {
        followStateStore.changes.onEach(::moveFollowers).launchIn(scope)
        blockedUsers.events.onEach { if (it == uid) blockedWhileOpen.value = true }.launchIn(scope)
        loadHeader()
        loader.refresh()
        loadFollow()
    }

    /** 引っ張って更新：見出し・投稿の一覧・フォローの状態を読み直す。 */
    fun refresh() {
        loadHeader()
        loader.refresh()
        loadFollow()
    }

    /** フォローの状態を読めなかった後に、それだけを読み直す。見出しと投稿はそのまま残す。 */
    fun retryFollow() {
        loadFollow()
    }

    /**
     * この人へのフォローを、望む状態 [desired] にそろえる。状態が分かっていないとき・通信中・オフライン・ブロックの確認中と送信中・ブロックできた後は何もしない。
     * 画面を離れても書き込みは最後まで行い、失敗の記録も落ちない（FollowStateStore の仕事）。
     */
    fun setFollowing(desired: Boolean) {
        val current = follow.value
        if (current !is FollowButtonState.Ready || current.busy || !isOnline.value) return
        if (locksFollow(moderation.state.value, blockedWhileOpen.value)) return
        mutableFollowFailure.value = null
        scope.launch {
            val outcome = followStateStore.setFollowing(uid, desired)
            if (outcome is FollowWriteOutcome.Failed) {
                mutableFollowFailure.value = followFailureText(if (desired) FollowAction.FOLLOW else FollowAction.UNFOLLOW, outcome.error)
            }
        }
    }

    private fun locksFollow(blocking: ModerationUiState, blocked: Boolean): Boolean =
        blocking.confirmingBlock || blocking.sending || blocking.blockedAuthor != null || blocked

    /** フォロー・解除の失敗の知らせを閉じた。 */
    fun dismissFollowFailure() {
        mutableFollowFailure.value = null
    }

    /** 「…」の「このユーザーをブロック」を押した。フォローの通信中は確認を出さない。 */
    fun requestBlock() {
        if (uid in followStateStore.inFlight.value) return
        moderation.requestBlockUser(uid)
    }

    /** 投稿の続きを読む。 */
    fun loadMore() {
        loader.loadMore()
    }

    /** 見出しの失敗の後に、見出しだけを読み直す。 */
    fun retryHeader() {
        loadHeader()
    }

    private fun loadHeader() {
        if (loadingHeader) return
        loadingHeader = true
        // 読み直しでは、表示中の見出しを残したまま読む（引っ張って更新で一瞬消えないように）。失敗の後だけ読み込み中に戻す
        if (mutableHeader.value is ProfileHeaderState.Failed) mutableHeader.value = ProfileHeaderState.Loading
        scope.launch {
            val next = when (val result = profileRepository.fetchPublic(uid)) {
                is AppResult.Ok -> {
                    val read = headerOf(result.value)
                    val adjusted = followers?.reread(read.followersCount) ?: FollowersAdjustment(read.followersCount)
                    followers = adjusted
                    read.copy(followersCount = adjusted.shown)
                }
                is AppResult.Err -> {
                    // 読めていない間の増減は数えない。次に読めた値をそのまま出す
                    followers = null
                    analytics.logError(result.error, "$CONTEXT.fetchPublic")
                    ProfileHeaderState.Failed(result.error, failedWhileOffline = !isOnline.value)
                }
            }
            loadingHeader = false
            mutableHeader.value = next
        }
    }

    private fun loadFollow() {
        if (!canFollow || loadingFollow) return
        loadingFollow = true
        val startedAt = followStateStore.mark()
        followReading.value = followReading.value.copy(failed = false)
        scope.launch {
            val result = followStateStore.load(uid)
            loadingFollow = false
            if (result is AppResult.Err) {
                analytics.logError(result.error, "$CONTEXT.loadFollow")
                followReading.value = FollowReading(startedAt, failed = true)
            }
        }
    }

    /** この人へのフォローを実際に作ったか消したとき、読み直さずにフォロワー数を動かす。見出しを読めていなければ何もしない。 */
    private fun moveFollowers(change: FollowChange) {
        val shown = mutableHeader.value as? ProfileHeaderState.Shown ?: return
        val current = followers ?: return
        if (change.uid != uid) return
        val moved = current.copy(delta = current.delta + change.delta)
        followers = moved
        mutableHeader.value = shown.copy(followersCount = moved.shown)
    }

    private companion object {
        /** 記録の発生箇所の前置き。 */
        const val CONTEXT = "UserProfileViewModel"
    }
}
