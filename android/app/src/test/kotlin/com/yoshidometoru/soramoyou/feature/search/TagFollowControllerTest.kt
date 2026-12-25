// ⭐️ タグのフォローの状態の単体テスト（android-follow 要件 6・9.13・9.14）
package com.yoshidometoru.soramoyou.feature.search

import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.data.repository.TagFollowRepository
import com.yoshidometoru.soramoyou.data.repository.TagFollowWrite
import com.yoshidometoru.soramoyou.feature.RecordingFeatureAnalytics
import com.yoshidometoru.soramoyou.feature.follow.FollowButtonState
import com.yoshidometoru.soramoyou.feature.immediateScope
import com.yoshidometoru.soramoyou.feature.profile.PendingCalls
import com.yoshidometoru.soramoyou.platform.EventName
import com.yoshidometoru.soramoyou.platform.ParamValue
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertNull

/** 結果を外から渡すまで待つ TagFollowRepository の偽物。 */
class FakeTagFollowRepository : TagFollowRepository {
    val statuses = PendingCalls<String, AppResult<Boolean>>()
    val writes = PendingCalls<Pair<String, Boolean>, AppResult<TagFollowWrite>>()
    override suspend fun isFollowing(tag: String): AppResult<Boolean> = statuses.call(tag)
    override suspend fun setFollowing(tag: String, desired: Boolean): AppResult<TagFollowWrite> = writes.call(tag to desired)
}

class TagFollowControllerTest {

    private val repository = FakeTagFollowRepository()
    private val analytics = RecordingFeatureAnalytics()
    private val online = MutableStateFlow(true)
    private val owner = immediateScope()
    private val tag = " Sky/空 "

    private fun controller(enabled: Boolean = true) = TagFollowController(tag, repository, analytics, online, enabled, owner)

    private fun loaded(following: Boolean) = controller().also { repository.statuses.completeLast(AppResult.Ok(following)) }

    private fun ready(isFollowing: Boolean, busy: Boolean = false) = FollowButtonState.Ready(isFollowing, busy)

    private fun toggled(state: String): Pair<EventName, Map<String, ParamValue>> =
        EventName.TAG_FOLLOW_TOGGLED to mapOf("state" to ParamValue.S(state))

    @Test
    fun `タグを変えずに読み、読み終えるまで確認中、読めたらその状態になる`() {
        val c = controller()
        assertEquals(listOf(tag), repository.statuses.calls)
        assertEquals(FollowButtonState.Checking, c.state.value)

        repository.statuses.completeLast(AppResult.Ok(true))
        assertEquals(ready(isFollowing = true), c.state.value)
    }

    @Test
    fun `使えないときは、読まずボタンも出さない`() {
        val c = controller(enabled = false)
        c.retry()
        c.setFollowing(true)

        assertEquals(FollowButtonState.Hidden, c.state.value)
        assertEquals(emptyList(), repository.statuses.calls)
        assertEquals(emptyList(), repository.writes.calls)
    }

    @Test
    fun `読めなければ未フォローとせずに記録し、読み直せる`() {
        val c = controller()
        repository.statuses.completeLast(AppResult.Err(AppError.Network))
        assertEquals(FollowButtonState.Unavailable, c.state.value)
        assertEquals(listOf<Pair<AppError, String>>(AppError.Network to "TagFollowController.load"), analytics.errors)
        c.setFollowing(true)
        assertEquals(emptyList(), repository.writes.calls)

        c.retry()
        c.retry()
        assertEquals(2, repository.statuses.calls.size)
        repository.statuses.completeLast(AppResult.Ok(false))
        assertEquals(ready(isFollowing = false), c.state.value)
    }

    @Test
    fun `押すと通信中になり、二度押しは送らず、成功したら結果だけを計測に送る`() {
        val c = loaded(following = false)

        c.setFollowing(true)
        c.setFollowing(true)
        assertEquals(ready(isFollowing = false, busy = true), c.state.value)
        assertEquals(listOf(tag to true), repository.writes.calls)
        repository.writes.completeLast(AppResult.Ok(TagFollowWrite.FOLLOWED))
        assertEquals(ready(isFollowing = true), c.state.value)

        c.setFollowing(false)
        repository.writes.completeLast(AppResult.Ok(TagFollowWrite.UNFOLLOWED))
        assertEquals(ready(isFollowing = false), c.state.value)
        assertEquals(listOf(toggled("followed"), toggled("unfollowed")), analytics.events)
        assertNull(c.notice.value)
    }

    @Test
    fun `上限なら知らせを出し、ボタンはフォローのままで、計測は送らない`() {
        val c = loaded(following = false)
        c.setFollowing(true)
        repository.writes.completeLast(AppResult.Ok(TagFollowWrite.LIMIT_REACHED))

        assertEquals(ready(isFollowing = false), c.state.value)
        assertEquals(TagFollowNotice.LimitReached, c.notice.value)
        assertEquals(emptyList(), analytics.events)
        c.dismissNotice()
        assertNull(c.notice.value)
    }

    @Test
    fun `失敗したら押す前に戻し、操作ごとの見出しで知らせ、計測は送らない`() {
        val c = loaded(following = false)
        c.setFollowing(true)
        repository.writes.completeLast(AppResult.Err(AppError.Network))
        assertEquals(ready(isFollowing = false), c.state.value)
        assertEquals(R.string.tag_follow_failed_title, assertIs<TagFollowNotice.Failed>(c.notice.value).text.title)

        c.setFollowing(true)
        assertNull(c.notice.value)
        repository.writes.completeLast(AppResult.Ok(TagFollowWrite.FOLLOWED))
        c.setFollowing(false)
        repository.writes.completeLast(AppResult.Err(AppError.Network))
        assertEquals(ready(isFollowing = true), c.state.value)
        assertEquals(R.string.tag_unfollow_failed_title, assertIs<TagFollowNotice.Failed>(c.notice.value).text.title)
        assertEquals(listOf(toggled("followed")), analytics.events)
    }

    @Test
    fun `オフラインの間は書かず、接続が戻れば押せる`() {
        val c = loaded(following = false)
        online.value = false
        c.setFollowing(true)
        assertEquals(emptyList(), repository.writes.calls)

        online.value = true
        c.setFollowing(true)
        assertEquals(1, repository.writes.calls.size)
    }

    @Test
    fun `画面を離れた後に書き終わっても、計測は落ちない`() {
        val c = loaded(following = false)
        c.setFollowing(true)
        owner.cancel()
        repository.writes.completeLast(AppResult.Ok(TagFollowWrite.FOLLOWED))

        assertEquals(listOf(toggled("followed")), analytics.events)
    }
}
