// ⭐️ フォローの状態を、全画面で共有する（Android のフォロー。要件 1.7〜1.13・4.6・7.7・8.9）
package com.yoshidometoru.soramoyou.data.repository

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.model.FollowWrite
import com.yoshidometoru.soramoyou.platform.SessionManager
import com.yoshidometoru.soramoyou.platform.SessionScopedState
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * 1 人ずつ確かめたフォローの状態。
 *
 * @property revision 確かめた順の番号。[FollowStateStore.mark] で覚えた番号より大きければ、覚えた後に確かめた状態である。
 */
data class ExactFollow(val isFollowing: Boolean, val revision: Long)

/** [uid] のフォロワーの人数が、自分の書き込みで [delta]（フォローで +1・解除で -1）動いた知らせ。 */
data class FollowChange(val uid: Uid, val delta: Int)

/** フォロー・解除を求めた結果。 */
sealed interface FollowWriteOutcome {
    /** 望む状態になった。[write] が UNCHANGED なら、すでに望む状態だったので何も書いていない。 */
    data class Done(val write: FollowWrite) : FollowWriteOutcome

    /** 失敗した。状態は押す前のまま。記録は [FollowRepository] が済ませている。 */
    data class Failed(val error: AppError) : FollowWriteOutcome

    /** 同じ相手の通信中（フォロー・解除・ブロック）か未ログインなので、何もしなかった。画面は何も知らせない。 */
    data object Skipped : FollowWriteOutcome
}

/**
 * 1 人ずつ確かめたフォローの状態と、通信中の相手を、アプリ全体で 1 つ持つ。
 *
 * 一覧の行と「自分のフォロー中（最大 150 人）」の結果は、確かな未フォローを示さないので、ここには入れない（画面の ViewModel が持つ）。
 */
interface FollowStateStore {

    /** 1 人ずつ確かめた状態。まだ確かめていない人は入っていない（未フォローとは限らない）。 */
    val exact: StateFlow<Map<Uid, ExactFollow>>

    /** フォローか解除の通信中の相手。 */
    val inFlight: StateFlow<Set<Uid>>

    /** 人数が動いた知らせ。実際に書いたときだけ流す。後から集め始めた画面には届かない。 */
    val changes: SharedFlow<FollowChange>

    /** いまの番号。読み取りを始める前に覚えておくと、その後に確かめた状態を [ExactFollow.revision] で見分けられる。 */
    fun mark(): Long

    /**
     * [target] をフォローしているかをサーバーから読み、[exact] に入れる。読んでいる間に新しい状態が入っていたら、入れない。
     * 返すのは読んだ結果そのもの。画面に出す状態は [exact] から決める。失敗は記録しないので、呼んだ側が記録する。
     */
    suspend fun load(target: Uid): AppResult<Boolean>

    /**
     * [target] へのフォローを、望む状態 [desired] にそろえる。結果が出るまで [exact] は変えず、[inFlight] に入れるだけにする。
     * 呼んだ画面が無くなっても、書き込みと結果の反映は最後まで行う。
     * ほかの画面から [target] へのブロックを送っている間は、書かない（サーバーがフォローを消した後に、フォローが作られるのを防ぐ）。
     */
    suspend fun setFollowing(target: Uid, desired: Boolean): FollowWriteOutcome
}

/**
 * [FollowStateStore] の実装。作られたときに [SessionManager] へ登録し、ログアウトで全てを捨てる。
 * ログアウトの前に始めた読み取りと書き込みの結果は、終わっても書き戻さない（世代で見分ける。DefaultLikeStateStore と同じ）。
 *
 * @param currentUid いまログインしている人の uid（いなければ null）。呼ぶたびに読む。
 * @param blockedUsers ブロックの知らせと、送っている途中の相手。知らせが届いた人は「未フォロー」にする（サーバーがフォローを消すため）。
 * @param scope ブロックの知らせを集めるスコープ。アプリの寿命のものを渡す。
 */
class DefaultFollowStateStore(
    private val repository: FollowRepository,
    private val currentUid: () -> Uid?,
    private val blockedUsers: BlockedUsers,
    sessionManager: SessionManager,
    scope: CoroutineScope,
    private val edits: FollowEdits = FollowEdits(),
) : FollowStateStore, SessionScopedState {

    private val exactState = MutableStateFlow<Map<Uid, ExactFollow>>(emptyMap())
    override val exact: StateFlow<Map<Uid, ExactFollow>> = exactState.asStateFlow()

    private val inFlightState = MutableStateFlow<Set<Uid>>(emptySet())
    override val inFlight: StateFlow<Set<Uid>> = inFlightState.asStateFlow()

    private val changesFlow = MutableSharedFlow<FollowChange>(extraBufferCapacity = CHANGES_BUFFER, onBufferOverflow = BufferOverflow.DROP_OLDEST)
    override val changes: SharedFlow<FollowChange> = changesFlow.asSharedFlow()

    /** 以下の 3 つと、2 つの状態の書き換えは [lock] の中でだけ行う（中で中断しないので synchronized で足りる）。 */
    private val lock = Any()

    /** 最後に付けた番号。ログアウトでも戻さない（戻すと、前に覚えた番号より小さい新しい状態ができる）。 */
    private var revision = 0L

    /** ログアウトのたびに 1 増やす。始めたときの値と違えば、結果を書き戻さない。 */
    private var generation = 0L

    /** 通信中にブロックした相手。書き込みが後から終わっても「フォロー中」へ戻さないために覚え、終わったら忘れる。 */
    private val blockedWhileInFlight = mutableSetOf<Uid>()

    init {
        sessionManager.register(this)
        // 知らせは溜まらない（replay 0）。UNDISPATCHED で始め、この行が終わった時点で集め始めているようにする
        scope.launch(start = CoroutineStart.UNDISPATCHED) { blockedUsers.events.collect(::onBlocked) }
    }

    override fun mark(): Long = synchronized(lock) { revision }

    override suspend fun load(target: Uid): AppResult<Boolean> {
        val startedAt: Long
        val startedRevision: Long
        synchronized(lock) {
            startedAt = generation
            startedRevision = revision
        }
        val result = repository.isFollowing(target)
        synchronized(lock) {
            val isNewest = (exactState.value[target]?.revision ?: 0L) <= startedRevision
            if (result is AppResult.Ok && generation == startedAt && isNewest) putExact(target, result.value)
        }
        return result
    }

    override suspend fun setFollowing(target: Uid, desired: Boolean): FollowWriteOutcome {
        if (currentUid() == null) return FollowWriteOutcome.Skipped
        // 通信中かの確認と登録を 1 回のロックで行う（分けると、速い 2 度押しが 2 つとも通る）
        val sending: BlockedUsers.Sending
        val startedAt = synchronized(lock) {
            if (target in inFlightState.value) return FollowWriteOutcome.Skipped
            sending = blockedUsers.startFollow(target) ?: return FollowWriteOutcome.Skipped
            inFlightState.value += target
            generation
        }
        // 書き込みの待ちと結果の反映は取り消さない。押してすぐ画面を離れると、サーバーでは書けたのに、ほかの画面の表示が古いまま残るため
        return withContext(NonCancellable) {
            var result: AppResult<FollowWrite>? = null
            try {
                result = repository.setFollowing(target, desired)
            } finally {
                synchronized(lock) { if (generation == startedAt) finishWrite(target, desired, result) }
                // 結果を反映してから知らせる。待っているブロックが先に進むと、その「未フォロー」を上書きしうる
                blockedUsers.endFollow(sending)
            }
            when (result) {
                is AppResult.Ok -> FollowWriteOutcome.Done(result.value)
                is AppResult.Err -> FollowWriteOutcome.Failed(result.error)
            }
        }
    }

    /** 書き込みの結果を反映し、通信中の印を消す。[lock] の中で呼ぶ。[result] が null なのは、例外で抜けるとき。 */
    private fun finishWrite(target: Uid, desired: Boolean, result: AppResult<FollowWrite>?) {
        val blocked = blockedWhileInFlight.remove(target)
        // 通信中にブロックした相手へのフォローは、サーバーがこの後に消す。状態は onBlocked が未フォローにしてあるので触らず、人数も動かさない
        if (result is AppResult.Ok && !(blocked && desired)) {
            // 何も書かなかった成功（UNCHANGED）でも、望む状態だと確かめられたので入れる
            putExact(target, desired)
            edits.bump()
            if (result.value == FollowWrite.CHANGED) changesFlow.tryEmit(FollowChange(target, if (desired) 1 else -1))
        }
        inFlightState.value -= target
    }

    private fun onBlocked(uid: Uid) {
        // ログアウトの後に届いた知らせは、前の人のもの
        if (currentUid() == null) return
        synchronized(lock) {
            putExact(uid, isFollowing = false)
            if (uid in inFlightState.value) blockedWhileInFlight += uid
        }
    }

    override fun clearOnSignOut() {
        synchronized(lock) {
            generation++
            exactState.value = emptyMap()
            // 通信中のものは、終わったときに世代の違いで捨てられる
            inFlightState.value = emptySet()
            blockedWhileInFlight.clear()
        }
    }

    /** 新しい番号を付けて入れる。[lock] の中で呼ぶ。 */
    private fun putExact(uid: Uid, isFollowing: Boolean) {
        revision++
        exactState.value += uid to ExactFollow(isFollowing, revision)
    }

    private companion object {
        /** 集める側が追いつくまで預かる知らせの数。1 人への書き込みで 1 つなので、少なくて足りる。 */
        const val CHANGES_BUFFER = 64
    }
}
