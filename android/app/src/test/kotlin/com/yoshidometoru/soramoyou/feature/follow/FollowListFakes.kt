// ⭐️ フォローの一覧とプロフィールのテストで使う、読み書きの偽物（Android のフォロー）
package com.yoshidometoru.soramoyou.feature.follow

import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.model.FollowListKind
import com.yoshidometoru.soramoyou.data.model.FollowPage
import com.yoshidometoru.soramoyou.data.model.FollowRow
import com.yoshidometoru.soramoyou.data.model.FollowWrite
import com.yoshidometoru.soramoyou.data.remote.read.RawCursor
import com.yoshidometoru.soramoyou.data.repository.FollowRepository
import com.yoshidometoru.soramoyou.feature.profile.PendingCalls
import com.yoshidometoru.soramoyou.platform.SessionManager
import com.yoshidometoru.soramoyou.platform.SessionScopedState

/** 結果を外から渡すまで待つ FollowRepository の偽物。 */
class FakeFollowRepository : FollowRepository {
    val statuses = PendingCalls<Uid, AppResult<Boolean>>()
    val writes = PendingCalls<Pair<Uid, Boolean>, AppResult<FollowWrite>>()
    val removals = PendingCalls<Uid, AppResult<FollowWrite>>()
    val pages = PendingCalls<Triple<FollowListKind, Uid, RawCursor?>, AppResult<FollowPage>>()
    val ownFollowings = PendingCalls<Unit, AppResult<Set<Uid>>>()

    override suspend fun isFollowing(target: Uid): AppResult<Boolean> = statuses.call(target)
    override suspend fun setFollowing(target: Uid, desired: Boolean): AppResult<FollowWrite> = writes.call(target to desired)
    override suspend fun removeFollower(follower: Uid): AppResult<FollowWrite> = removals.call(follower)
    override suspend fun page(kind: FollowListKind, owner: Uid, after: RawCursor?): AppResult<FollowPage> = pages.call(Triple(kind, owner, after))
    override suspend fun ownFollowing(): AppResult<Set<Uid>> = ownFollowings.call(Unit)
}

/** 登録だけを受け、何もしない SessionManager。 */
object IgnoringSessionManager : SessionManager {
    override fun register(state: SessionScopedState) = Unit
    override suspend fun clearLocalUserData() = Unit
}

/** [uid] の行。文書の ID は uid から作る。 */
fun row(uid: String): FollowRow = FollowRow(followId = "doc-$uid", uid = Uid(uid))

/** [uids] の行のページ。続きの有無は [next] があるかで決める。 */
fun followPage(vararg uids: String, next: RawCursor? = null): AppResult<FollowPage> =
    AppResult.Ok(FollowPage(rows = uids.map(::row), next = next, reachedEnd = next == null))
