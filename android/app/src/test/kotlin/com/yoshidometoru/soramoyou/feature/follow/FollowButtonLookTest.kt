// ⭐️ フォローのボタンの見え方と読み上げの決め方の単体テスト（Android のフォロー。要件 1.2・1.3・1.8・9.1・9.3・9.4・9.9）
package com.yoshidometoru.soramoyou.feature.follow

import com.yoshidometoru.soramoyou.R
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

/** 描画と実際の読み上げは端末で確かめる。ここでは、状態から何を出すと決めるかだけを見る。 */
class FollowButtonLookTest {

    private fun look(
        state: FollowButtonState,
        kind: FollowTargetKind = FollowTargetKind.USER,
        isOnline: Boolean = true,
        isOwnFollowersList: Boolean = false,
        locked: Boolean = false,
    ) = followButtonLookOf(state, kind, isOnline, isOwnFollowersList, locked)

    private fun ready(isFollowing: Boolean, busy: Boolean = false) = FollowButtonState.Ready(isFollowing, busy)

    @Test
    fun `出さない状態ではボタンを作らない`() {
        assertNull(look(FollowButtonState.Hidden))
    }

    @Test
    fun `確認中と確認できない間は押せず、フォローともフォロー中とも出さない`() {
        for ((state, label) in listOf(
            FollowButtonState.Checking to R.string.follow_checking,
            FollowButtonState.Unavailable to R.string.follow_unavailable,
        )) {
            assertEquals(
                FollowButtonLook(label, enabled = false, filled = false, description = null, status = null),
                look(state, isOwnFollowersList = true),
            )
        }
    }

    @Test
    fun `未フォローは塗りでフォローする、フォロー中は枠だけで解除すると読ませる`() {
        assertEquals(
            FollowButtonLook(R.string.follow_action, enabled = true, filled = true, R.string.follow_a11y_follow, status = null),
            look(ready(false)),
        )
        assertEquals(
            FollowButtonLook(R.string.follow_following, enabled = true, filled = false, R.string.follow_a11y_unfollow, status = null),
            look(ready(true)),
        )
    }

    @Test
    fun `タグはタグの読み上げにし、自分のフォロワー一覧ではフォローバックと出す`() {
        assertEquals(R.string.tag_follow_a11y_follow, look(ready(false), FollowTargetKind.TAG)?.description)
        assertEquals(R.string.tag_follow_a11y_unfollow, look(ready(true), FollowTargetKind.TAG)?.description)
        assertEquals(R.string.follow_back, look(ready(false), isOwnFollowersList = true)?.label)
    }

    @Test
    fun `通信中は押せず状態として読ませ、文言は押す前のまま`() {
        for (isFollowing in listOf(true, false)) {
            val before = look(ready(isFollowing))
            assertEquals(before?.copy(enabled = false, status = R.string.follow_in_progress), look(ready(isFollowing, busy = true)))
        }
    }

    @Test
    fun `オフラインと画面が止めている間は押せないだけで、見え方は変えない`() {
        for (isFollowing in listOf(true, false)) {
            val before = look(ready(isFollowing))
            assertEquals(before?.copy(enabled = false), look(ready(isFollowing), isOnline = false))
            assertEquals(before?.copy(enabled = false), look(ready(isFollowing), locked = true))
        }
    }
}
