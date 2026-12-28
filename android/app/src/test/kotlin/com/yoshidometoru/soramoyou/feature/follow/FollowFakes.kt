// ⭐️ フォローを使わない画面のテストに渡す偽物（Android のフォロー。UserProfileViewModelTest が使う）
package com.yoshidometoru.soramoyou.feature.follow

import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.repository.ExactFollow
import com.yoshidometoru.soramoyou.data.repository.FollowChange
import com.yoshidometoru.soramoyou.data.repository.FollowStateStore
import com.yoshidometoru.soramoyou.data.repository.FollowWriteOutcome
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow

/**
 * FOLLOW が無効な画面のテストに渡す FollowStateStore の偽物。状態は空のまま動かず、読み書きを呼ばれたら落ちる。
 * フォローの動きを確かめるテストは、本物の DefaultFollowStateStore と [FakeFollowRepository] を使う。
 */
class FakeFollowStateStore : FollowStateStore {
    override val exact = MutableStateFlow<Map<Uid, ExactFollow>>(emptyMap())
    override val inFlight = MutableStateFlow<Set<Uid>>(emptySet())
    override val changes = MutableSharedFlow<FollowChange>()

    override fun mark(): Long = 0L
    override suspend fun load(target: Uid): AppResult<Boolean> = error("このテストでは使わない")
    override suspend fun setFollowing(target: Uid, desired: Boolean): FollowWriteOutcome = error("このテストでは使わない")
}
