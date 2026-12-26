// ⭐️ ブロックしたユーザーを、表示中のフィードへ知らせる（タスク 29.2・要件 4.9・11.4）
package com.yoshidometoru.soramoyou.data.repository

import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.platform.SessionScopedState
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.getAndUpdate
import kotlinx.coroutines.flow.update

/**
 * ブロックしたユーザーの知らせ（消した投稿の知らせ [DeletedPosts] と同じ形）。アプリ全体で 1 つ。
 *
 * 通報・ブロックの操作（フィードと投稿詳細。feature/moderation の PostModeration）がブロックの書き込みに成功したら 1 回 [notify] し、
 * フィードは [events] を集めて、その投稿者の投稿を表示中の一覧からすぐに除く（要件 11.4。読み直さない）。
 * 投稿詳細からブロックしたときも、詳細の下に残っているフィードが同じ知らせで除くので、詳細を閉じて戻った一覧には出ない
 * （iOS は詳細を閉じるだけで、下のフィードは次の読み直しまで残る：HomeView.swift:1258-1264）。
 *
 * - 後から集め始めた画面には届かない（replay 0）。まだ無い画面は、作られたときにブロック中の一覧をサーバーから読むので入らない
 * - 画面が受け取り損ねても、次の読み直しで除かれる。だから知らせは失敗を返さず、詰まったら古いものを捨てる
 * - 解除（ブロック中のユーザーの画面）は知らせない。フィードは次の読み直しでブロック中の一覧を読み直して戻す（iOS と同じ）
 *
 * ブロックを送っている間の相手も、ここで持つ（[whileBlocking]・[isBlocking]）。ブロックを送る画面とフォローを押す画面は別のことがあり、
 * 送っている間にフォローを書くと、サーバーがフォローを消した後にフォローが作られうるので、FollowStateStore がこれを見て止める。
 * 逆に、フォローの通信中（[startFollow] から [endFollow] まで）の相手へのブロックは、[whileBlocking] が終わるのを待ってから送る。
 * 「ブロック済み」は持たない（持つと、解除した後もフォローを押せなくなる）。
 *
 * - 知らせは溜めないが、送っている相手はログアウトで捨てる（前の人の送信で、次の人のフォローを止めない）。AppContainer が SessionManager に登録する
 */
class BlockedUsers : SessionScopedState {

    /** 1 回の送信の印。同じ相手へ別の画面から 2 つ送ることがあるので、uid でなく送信ごとに見分ける（先に終わった方が、残りの印を消さない）。 */
    class Sending internal constructor(internal val uid: Uid)

    /** 送っている途中のもの。フォローの開始の可否とブロックの待ちが入れ違わないように、2 つを 1 つの値で持つ。 */
    private data class InFlight(val blocks: List<Sending> = emptyList(), val follows: List<Sending> = emptyList())

    private val inFlight = MutableStateFlow(InFlight())

    private val flow = MutableSharedFlow<Uid>(extraBufferCapacity = BUFFER, onBufferOverflow = BufferOverflow.DROP_OLDEST)

    /** ブロックしたユーザーの uid。フィードの ViewModel が集める。 */
    val events: SharedFlow<Uid> = flow.asSharedFlow()

    /** [uid] をブロックしたことを知らせる。待たない（ブロックの処理を画面の集め方で止めない）。 */
    fun notify(uid: Uid) {
        flow.tryEmit(uid)
    }

    /** [uid] へのブロックを送っている途中か。 */
    fun isBlocking(uid: Uid): Boolean = inFlight.value.blocks.any { it.uid == uid }

    /** [uid] へのフォロー・解除の書き込みを始める。ブロックを送っている途中（待っている間も）なら始めず null。始めたら、必ず [endFollow] に印を渡す。 */
    fun startFollow(uid: Uid): Sending? {
        val mark = Sending(uid)
        val before = inFlight.getAndUpdate { now -> if (now.blocks.any { it.uid == uid }) now else now.copy(follows = now.follows + mark) }
        return mark.takeIf { before.blocks.none { it.uid == uid } }
    }

    /** [startFollow] で始めた書き込みが終わった（失敗・例外でも呼ぶ）。 */
    fun endFollow(mark: Sending) {
        inFlight.update { it.copy(follows = it.follows - mark) }
    }

    /**
     * [send]（[uid] へのブロックの送信と、成功の [notify]）の間だけ、[isBlocking] を true にする。失敗・例外・取り消しでも必ず戻す。
     * [uid] へのフォローの書き込みが通信中なら、終わるのを待ってから [send] を呼ぶ。印は待つ前に付けるので、待つ間に新しいフォローは始まらない。
     * 待つ間にログインしている人が替わりうるので、[send] の側で確かめる。
     */
    suspend fun <T> whileBlocking(uid: Uid, send: suspend () -> T): T {
        val mark = Sending(uid)
        inFlight.update { it.copy(blocks = it.blocks + mark) }
        try {
            inFlight.first { now -> now.follows.none { it.uid == uid } }
            return send()
        } finally {
            inFlight.update { it.copy(blocks = it.blocks - mark) }
        }
    }

    override fun clearOnSignOut() {
        // フォローの印は残す。捨てると、待っているブロックがフォローの終わる前に送られる
        inFlight.update { it.copy(blocks = emptyList()) }
    }

    private companion object {
        /** 集める側が追いつくまで預かる数。ブロックは 1 回に 1 人なので、少なくて足りる。 */
        const val BUFFER = 8
    }
}
