// ⭐️ フォローの画面のテストで使う偽物（Android のフォロー。プロフィール・一覧の ViewModel のテストが使う）
package com.yoshidometoru.soramoyou.feature.follow

import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.repository.ExactFollow
import com.yoshidometoru.soramoyou.data.repository.FollowChange
import com.yoshidometoru.soramoyou.data.repository.FollowStateStore
import com.yoshidometoru.soramoyou.data.repository.FollowWriteOutcome
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow

/**
 * 呼ばれた操作を記録する FollowStateStore の偽物。
 * 結果は [loadResults]・[writeResults] の先頭から取り、無ければ [pendingLoads]・[pendingWrites] に止めてテストが complete するまで待つ。
 * [exact]・[inFlight]・[changes] は自分では動かさない。テストが [put]・`inFlight.value`・`changes.tryEmit` で動かす。
 */
class FakeFollowStateStore : FollowStateStore {
    override val exact = MutableStateFlow<Map<Uid, ExactFollow>>(emptyMap())
    override val inFlight = MutableStateFlow<Set<Uid>>(emptySet())
    override val changes = MutableSharedFlow<FollowChange>(extraBufferCapacity = 64)

    val loads = mutableListOf<Uid>()
    val writes = mutableListOf<Pair<Uid, Boolean>>()
    val loadResults = ArrayDeque<AppResult<Boolean>>()
    val writeResults = ArrayDeque<FollowWriteOutcome>()
    val pendingLoads = ArrayDeque<CompletableDeferred<AppResult<Boolean>>>()
    val pendingWrites = ArrayDeque<CompletableDeferred<FollowWriteOutcome>>()

    private var revision = 0L

    /** 確かめた状態を、新しい番号で入れる。 */
    fun put(uid: Uid, isFollowing: Boolean) {
        revision++
        exact.value += uid to ExactFollow(isFollowing, revision)
    }

    override fun mark(): Long = revision

    override suspend fun load(target: Uid): AppResult<Boolean> {
        loads += target
        loadResults.removeFirstOrNull()?.let { return it }
        return CompletableDeferred<AppResult<Boolean>>().also { pendingLoads += it }.await()
    }

    override suspend fun setFollowing(target: Uid, desired: Boolean): FollowWriteOutcome {
        writes += target to desired
        writeResults.removeFirstOrNull()?.let { return it }
        return CompletableDeferred<FollowWriteOutcome>().also { pendingWrites += it }.await()
    }
}
