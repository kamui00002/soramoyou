// ⭐️ お気に入りの状態を全画面で共有する：押した直後の表示・通信中・確認の結果（android-favorites 要件 1・2・7）
package com.yoshidometoru.soramoyou.data.repository

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.platform.AnalyticsFacade
import com.yoshidometoru.soramoyou.platform.SessionManager
import com.yoshidometoru.soramoyou.platform.SessionScopedState
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.withContext

/**
 * 分かっている保存の状態。
 *
 * @property revision この状態を決めた、押下か確認の番号（始めた順）。
 */
data class KnownFavorite(val isSaved: Boolean, val revision: Long)

/** 🔖 を押した結果。 */
sealed interface FavoriteOutcome {
    /** 望む状態になった（すでに望む状態で、何も書かなかったときも）。 */
    data class Done(val isSaved: Boolean) : FavoriteOutcome

    /** 失敗した。表示は押す前に戻してある。記録は [FavoriteRepository] が済ませている。 */
    data class Failed(val desired: Boolean, val error: AppError) : FavoriteOutcome

    /** 同じ投稿の通信中か未ログインなので、何もしなかった。画面は何も知らせない。 */
    data object Skipped : FavoriteOutcome

    /** ログアウトの後に終わった。前の人の結果なので、画面は何も知らせない。 */
    data object Stale : FavoriteOutcome
}

/** 投稿ごとの「保存済みか」を、アプリ全体で 1 つ持つ。 */
interface FavoriteStateStore {

    /** 分かっている状態。無い投稿はまだ確かめていない（画面では未保存として出す）。 */
    val known: StateFlow<Map<PostId, KnownFavorite>>

    /** 番号を 1 つ進めて返す。読み取りを始める前に呼び、その結果を入れるときに渡す。 */
    fun mark(): Long

    /** お気に入りの一覧が [postIds] の文書を見た。[mark] はその読み取りを始める前に取った番号。 */
    fun confirmSaved(postIds: Collection<PostId>, mark: Long)

    /** [postIds] が保存済みかをサーバーで確かめる。読めなかった投稿は変えない。失敗は 1 回の確認で 1 つだけ記録する。 */
    suspend fun refresh(postIds: List<PostId>)

    /** [postId] の保存と解除を切り替える。返事を待たずに表示を変え、失敗したら戻す。画面が無くなっても最後まで行う。 */
    suspend fun toggle(postId: PostId): FavoriteOutcome
}

/**
 * [FavoriteStateStore] の実装。作られたときに [SessionManager] へ登録し、ログアウトで全てを捨てる。
 *
 * 番号は「届いた順」でなく「始めた順」に付ける。同じ投稿の確認が 2 つ重なったとき、先に始めた古い結果が先に届いても、
 * 後から始めた新しい結果を入れられるようにするため。
 *
 * @param currentUid いまログインしている人の uid（いなければ null）。呼ぶたびに読む。
 */
class DefaultFavoriteStateStore(
    private val repository: FavoriteRepository,
    private val analytics: AnalyticsFacade,
    private val currentUid: () -> Uid?,
    sessionManager: SessionManager,
) : FavoriteStateStore, SessionScopedState {

    private val knownState = MutableStateFlow<Map<PostId, KnownFavorite>>(emptyMap())
    override val known: StateFlow<Map<PostId, KnownFavorite>> = knownState.asStateFlow()

    /** 以下の 3 つと [knownState] の書き換えは、この中でだけ行う（中で中断しないので synchronized で足りる）。 */
    private val lock = Any()

    /** 最後に付けた番号。ログアウトでも戻さない。 */
    private var revision = 0L

    /** ログアウトのたびに 1 増やす。始めたときの値と違えば、結果を捨てる。 */
    private var generation = 0L

    /** 保存か解除を送っている投稿。 */
    private val inFlight = mutableSetOf<PostId>()

    init {
        sessionManager.register(this)
    }

    override fun mark(): Long = synchronized(lock) { ++revision }

    override fun confirmSaved(postIds: Collection<PostId>, mark: Long) = synchronized(lock) {
        applyChecked(postIds.associateWith { true }, mark)
    }

    override suspend fun refresh(postIds: List<PostId>) {
        if (postIds.isEmpty() || currentUid() == null) return
        val startedAt: Long
        val mark: Long
        synchronized(lock) {
            startedAt = generation
            mark = ++revision
        }
        val result = repository.check(postIds)
        synchronized(lock) {
            if (generation != startedAt) return
            applyChecked(result.saved, mark)
        }
        result.error?.let { analytics.logError(it, REFRESH_CONTEXT) }
    }

    override suspend fun toggle(postId: PostId): FavoriteOutcome {
        val uid = currentUid() ?: return FavoriteOutcome.Skipped
        val startedAt: Long
        val previous: KnownFavorite?
        val desired: Boolean
        // 通信中かの確認と登録を 1 回のロックで行う（分けると、速い 2 度押しが 2 つとも通る）
        synchronized(lock) {
            if (!inFlight.add(postId)) return FavoriteOutcome.Skipped
            startedAt = generation
            previous = knownState.value[postId]
            desired = previous?.isSaved != true
            put(postId, desired)
        }
        // 押してすぐ画面を離れても、書き込みと結果の反映は最後まで行う（途中でやめると、ほかの画面の表示がサーバーとずれる）
        return withContext(NonCancellable) {
            var result: AppResult<Unit>? = null
            try {
                result = repository.setFavorite(postId, desired)
            } finally {
                synchronized(lock) { if (generation == startedAt) finishWrite(postId, desired, previous, succeeded = result is AppResult.Ok) }
            }
            when {
                synchronized(lock) { generation } != startedAt || currentUid() != uid -> FavoriteOutcome.Stale
                result is AppResult.Err -> FavoriteOutcome.Failed(desired, result.error)
                else -> FavoriteOutcome.Done(desired)
            }
        }
    }

    /** 書き込みの結果を反映し、通信中の印を消す。失敗なら押す前の値へ、番号ごと戻す。[lock] の中で呼ぶ。 */
    private fun finishWrite(postId: PostId, desired: Boolean, previous: KnownFavorite?, succeeded: Boolean) {
        when {
            succeeded -> put(postId, desired)
            previous == null -> knownState.value -= postId
            else -> knownState.value += postId to previous
        }
        inFlight -= postId
    }

    /** 確認の結果を入れる。通信中の投稿と、その確認より後に決まった投稿は変えない。[lock] の中で呼ぶ。 */
    private fun applyChecked(saved: Map<PostId, Boolean>, mark: Long) {
        val current = knownState.value
        knownState.value = current + saved
            .filterKeys { it !in inFlight && (current[it]?.revision ?: 0L) < mark }
            .mapValues { (_, isSaved) -> KnownFavorite(isSaved, mark) }
    }

    /** 新しい番号を付けて入れる。[lock] の中で呼ぶ。 */
    private fun put(postId: PostId, isSaved: Boolean) {
        knownState.value += postId to KnownFavorite(isSaved, ++revision)
    }

    override fun clearOnSignOut() {
        synchronized(lock) {
            generation++
            knownState.value = emptyMap()
            // 通信中のものは、終わったときに世代の違いで捨てられる
            inFlight.clear()
        }
    }

    internal companion object {
        /** 記録の発生箇所（`クラス名.メソッド名`）。 */
        const val REFRESH_CONTEXT = "FavoriteStateStore.refresh"
    }
}
