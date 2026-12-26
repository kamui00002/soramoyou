// ⭐️ フォローのボタンの状態・文言・失敗の文の決め方の単体テスト（Android のフォロー。要件 1.1〜1.3・1.11・1.12・1.14・4.1〜4.4・4.9・8.2）
package com.yoshidometoru.soramoyou.feature.follow

import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.repository.ExactFollow
import kotlin.test.Test
import kotlin.test.assertEquals

class FollowButtonStateTest {

    private val me = Uid("ME")
    private val other = Uid("OTHER")

    @Test
    fun `フォローできるのは、有効でログイン中で、文書のIDを作れる他人だけ`() {
        // (名前, 有効か, 自分, 相手, 答え)
        val rows = listOf(
            Row("他人", true, me, other, true),
            Row("FOLLOW が無効", false, me, other, false),
            Row("未ログイン", true, null, other, false),
            Row("自分", true, me, me, false),
            Row("空の uid", true, me, Uid(""), false),
            Row("区切りを含む uid", true, me, Uid("a/b"), false),
            Row("つないで上限ちょうど（1,500 バイト）", true, me, Uid("x".repeat(1497)), true),
            Row("1 つずつは使えるが、つなぐと長すぎる", true, me, Uid("x".repeat(1498)), false),
        )
        for (row in rows) assertEquals(row.expected, canFollow(row.enabled, row.self, row.target), row.name)
    }

    private data class Row(val name: String, val enabled: Boolean, val self: Uid?, val target: Uid, val expected: Boolean)

    @Test
    fun `ボタンの状態は、出さない・後から確かめた状態・一覧の結果・読めなかった・確認中の順に決める`() {
        fun state(can: Boolean = true, exact: ExactFollow? = null, listed: Boolean? = null, failed: Boolean = false, busy: Boolean = false) =
            followButtonStateOf(can, exact, since = 5, listed = listed, loadFailed = failed, busy = busy)

        val newer = ExactFollow(isFollowing = true, revision = 6)
        val same = ExactFollow(isFollowing = true, revision = 5)

        assertEquals(FollowButtonState.Hidden, state(can = false, exact = newer, listed = true, failed = true, busy = true))
        assertEquals(FollowButtonState.Ready(isFollowing = true, busy = false), state(exact = newer, listed = false, failed = true))
        assertEquals(
            FollowButtonState.Ready(isFollowing = false, busy = false), state(exact = same, listed = false, failed = true),
            "読み始める前に確かめた状態は使わない",
        )
        assertEquals(FollowButtonState.Ready(isFollowing = true, busy = false), state(listed = true))
        assertEquals(FollowButtonState.Unavailable, state(exact = same, failed = true))
        assertEquals(FollowButtonState.Checking, state(exact = same))
        assertEquals(FollowButtonState.Checking, state())
        assertEquals(FollowButtonState.Ready(isFollowing = true, busy = true), state(exact = newer, busy = true))
        assertEquals(FollowButtonState.Ready(isFollowing = false, busy = true), state(listed = false, busy = true))
    }

    @Test
    fun `フォローバックは、自分のフォロワー一覧の未フォローの人だけに出す`() {
        assertEquals(R.string.follow_following, followLabelOf(isFollowing = true, isOwnFollowersList = true))
        assertEquals(R.string.follow_following, followLabelOf(isFollowing = true, isOwnFollowersList = false))
        assertEquals(R.string.follow_back, followLabelOf(isFollowing = false, isOwnFollowersList = true))
        assertEquals(R.string.follow_action, followLabelOf(isFollowing = false, isOwnFollowersList = false))
    }

    @Test
    fun `失敗の文は操作ごとの見出しと理由で、フォローの権限の拒否だけ理由を付けない`() {
        val titles = mapOf(
            FollowAction.FOLLOW to R.string.follow_failed,
            FollowAction.UNFOLLOW to R.string.unfollow_failed_title,
            FollowAction.REMOVE_FOLLOWER to R.string.follower_remove_failed_title,
            FollowAction.FOLLOW_TAG to R.string.tag_follow_failed_title,
            FollowAction.UNFOLLOW_TAG to R.string.tag_unfollow_failed_title,
        )
        assertEquals(FollowAction.entries.toSet(), titles.keys)
        for ((action, title) in titles) {
            assertEquals(FollowFailureText(title, R.string.offline_title), followFailureText(action, AppError.Network), "$action")
            assertEquals(FollowFailureText(title, R.string.state_error_title), followFailureText(action, AppError.Unknown("x")), "$action")
            val denied = if (action == FollowAction.FOLLOW) null else R.string.state_error_permission
            assertEquals(FollowFailureText(title, denied), followFailureText(action, AppError.PermissionDenied), "$action")
        }
    }
}
