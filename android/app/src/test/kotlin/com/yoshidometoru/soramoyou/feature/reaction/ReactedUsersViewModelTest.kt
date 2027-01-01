// ⭐️ 「反応してくれた人」の画面の状態の単体テスト（android-reacted-users 条件 5〜16・19〜21）
package com.yoshidometoru.soramoyou.feature.reaction

import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.WriteCapability
import com.yoshidometoru.soramoyou.data.model.FollowWrite
import com.yoshidometoru.soramoyou.data.repository.BlockedUsers
import com.yoshidometoru.soramoyou.data.repository.DefaultFollowStateStore
import com.yoshidometoru.soramoyou.data.repository.ReactedUser
import com.yoshidometoru.soramoyou.data.repository.ReactedUsers
import com.yoshidometoru.soramoyou.data.repository.ReactedUsersRepository
import com.yoshidometoru.soramoyou.feature.FakeWriteGate
import com.yoshidometoru.soramoyou.feature.RecordingFeatureAnalytics
import com.yoshidometoru.soramoyou.feature.feed.FakeAuthorProfileCache
import com.yoshidometoru.soramoyou.feature.feed.FakeBlockListRepository
import com.yoshidometoru.soramoyou.feature.feed.FeedContent
import com.yoshidometoru.soramoyou.feature.follow.FakeFollowRepository
import com.yoshidometoru.soramoyou.feature.follow.FollowButtonState
import com.yoshidometoru.soramoyou.feature.follow.IgnoringSessionManager
import com.yoshidometoru.soramoyou.feature.immediateScope
import com.yoshidometoru.soramoyou.feature.profile.PendingCalls
import com.yoshidometoru.soramoyou.platform.EventName
import com.yoshidometoru.soramoyou.platform.ParamValue
import com.yoshidometoru.soramoyou.platform.ScreenName
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.MutableStateFlow

/** フォローの状態の置き場は本物（DefaultFollowStateStore）を使い、読み書きの終わる時を偽物で止めて確かめる。 */
class ReactedUsersViewModelTest {

    private val me = Uid("me")
    private val a = Uid("a")
    private val b = Uid("b")
    private val loads = PendingCalls<Uid, AppResult<ReactedUsers>>()
    private val repository = object : ReactedUsersRepository {
        override suspend fun load(me: Uid): AppResult<ReactedUsers> = loads.call(me)
    }
    private val follows = FakeFollowRepository()
    private val blockList = FakeBlockListRepository()
    private val authors = FakeAuthorProfileCache()
    private val analytics = RecordingFeatureAnalytics()
    private val online = MutableStateFlow(true)
    private val blockedUsers = BlockedUsers()
    private val store = DefaultFollowStateStore(follows, { me }, blockedUsers, IgnoringSessionManager, immediateScope())
    private val owner = immediateScope()

    private fun viewModel(self: Uid? = me, enabled: Set<WriteCapability> = setOf(WriteCapability.FOLLOW)) = ReactedUsersViewModel(
        repository, follows, store, blockList, authors, FakeWriteGate(enabled), analytics, online, { self }, blockedUsers, owner,
    )

    private fun found(vararg uids: String, posts: Int = 3, likes: Int = 9): AppResult<ReactedUsers> =
        AppResult.Ok(ReactedUsers(uids.map { ReactedUser(Uid(it), 1, Instant.EPOCH) }, postWindow = posts, likeCount = likes))

    /** [uids] の人と、自分のフォロー中 [following] を読み終えた画面。 */
    private fun loaded(vararg uids: String, following: Set<Uid> = emptySet()): ReactedUsersViewModel {
        val vm = viewModel()
        loads.completeLast(found(*uids))
        follows.ownFollowings.completeLast(AppResult.Ok(following))
        return vm
    }

    private fun users(vm: ReactedUsersViewModel): List<String> = vm.state.value.users.map { it.uid.value }

    private fun content(vm: ReactedUsersViewModel): FeedContent = reactedUsersContentOf(vm.state.value)

    private fun ready(isFollowing: Boolean, busy: Boolean = false) = FollowButtonState.Ready(isFollowing, busy)

    private fun loadedEvent(users: Long, posts: Long, likes: Long): Pair<EventName, Map<String, ParamValue>> = EventName.REACTED_USERS_LOADED to
        mapOf("user_count" to ParamValue.L(users), "post_window" to ParamValue.L(posts), "like_count" to ParamValue.L(likes))

    private val followParams: Map<String, ParamValue> = mapOf("list_type" to ParamValue.S("reacted_users"), "is_own_list" to ParamValue.B(true))

    // ── 読み込み ──

    @Test
    fun `開くと読み、届くまで読み込み中、届いたら届いた順に出して名前を読む`() {
        val vm = viewModel()
        assertEquals(listOf(me), loads.calls)
        assertEquals(FeedContent.LOADING, content(vm))

        loads.completeLast(found("b", "a"))
        assertEquals(listOf("b", "a"), users(vm))
        assertEquals(FeedContent.LIST, content(vm))
        assertFalse(vm.state.value.isRefreshing)
        assertEquals(listOf(setOf(a, b)), authors.ensureCalls)
    }

    @Test
    fun `0人なら0件の表示にし、それも読み込みの成功として数える`() {
        assertEquals(FeedContent.EMPTY, content(viewModel().also { loads.completeLast(found(posts = 0, likes = 0)) }))
        assertEquals(listOf(loadedEvent(0, 0, 0)), analytics.events)
    }

    @Test
    fun `最初の読み込みの失敗は0件とせずに記録し、読み直せる。オフラインならその表示にする`() {
        val vm = viewModel()
        loads.completeLast(AppResult.Err(AppError.Network))
        assertEquals(FeedContent.ERROR, content(vm))
        assertEquals(listOf<Pair<AppError, String>>(AppError.Network to "ReactedUsersViewModel.load"), analytics.errors)
        assertEquals(emptyList(), analytics.events)

        online.value = false
        vm.refresh()
        assertEquals(FeedContent.LOADING, content(vm))
        loads.completeLast(AppResult.Err(AppError.Network))
        assertEquals(FeedContent.OFFLINE, content(vm))
    }

    @Test
    fun `引っ張って更新は一覧を置き換え、失敗したら行を残して知らせる`() {
        val vm = loaded("a")
        vm.refresh()
        assertEquals(listOf("a"), users(vm))
        loads.completeLast(found("b"))
        assertEquals(listOf("b"), users(vm))

        vm.refresh()
        loads.completeLast(AppResult.Err(AppError.Network))
        assertEquals(listOf("b"), users(vm))
        assertNull(vm.state.value.error)
        assertFalse(vm.state.value.isRefreshing)
        assertEquals(R.string.follow_list_refresh_failed_title, vm.state.value.notice?.title)
        vm.dismissNotice()
        assertNull(vm.state.value.notice)
    }

    @Test
    fun `読み直しの前に始めた結果は、表示にも計測にも使わない`() {
        val vm = viewModel()
        vm.refresh()
        loads.pending[0].complete(found("old"))
        assertEquals(FeedContent.LOADING, content(vm))
        assertEquals(emptyList(), analytics.events)

        loads.completeLast(found("a"))
        assertEquals(listOf("a"), users(vm))
    }

    @Test
    fun `読み直しの前に始めたブロック中の一覧は、失敗しても使わない`() {
        blockList.holds = true
        val vm = viewModel()
        vm.refresh()
        blockList.pending[0].complete(AppResult.Err(AppError.Network))
        assertEquals(FeedContent.LOADING, content(vm))

        blockList.completeLast(AppResult.Ok(setOf(a)))
        loads.completeLast(found("a", "b"))
        assertEquals(listOf("b"), users(vm))
    }

    @Test
    fun `画面を捨てた後（ログアウト）に届いた結果は使わない`() {
        val vm = viewModel()
        owner.cancel()
        loads.completeLast(found("a"))
        assertEquals(emptyList(), users(vm))
        assertEquals(emptyList(), analytics.events)
    }

    @Test
    fun `ログインしていなければ何も読まない`() {
        val vm = viewModel(self = null)
        assertEquals(0, blockList.calls)
        assertEquals(emptyList(), loads.calls)
        assertEquals(emptyList(), follows.ownFollowings.calls)
        assertEquals(FeedContent.EMPTY, content(vm))
    }

    // ── ブロックした人 ──

    @Test
    fun `ブロックした人は出さず、人数にも入れない`() {
        blockList.result = AppResult.Ok(setOf(a))
        val vm = viewModel()
        loads.completeLast(found("a", "b", posts = 3, likes = 9))
        assertEquals(listOf("b"), users(vm))
        assertEquals(listOf(loadedEvent(users = 1, posts = 3, likes = 9)), analytics.events)

        vm.refresh()
        loads.completeLast(found("a"))
        assertEquals(FeedContent.EMPTY, content(vm))
    }

    @Test
    fun `ブロック中の一覧を一度も読めなければ失敗とし、読めたことがあれば直前の一覧で除く`() {
        blockList.result = AppResult.Err(AppError.Network)
        val vm = viewModel()
        assertEquals(FeedContent.ERROR, content(vm))
        assertEquals(emptyList(), loads.calls)

        blockList.result = AppResult.Ok(setOf(a))
        vm.refresh()
        loads.completeLast(found("a", "b"))
        assertEquals(listOf("b"), users(vm))

        blockList.result = AppResult.Err(AppError.Network)
        vm.refresh()
        loads.completeLast(found("a", "b"))
        assertEquals(listOf("b"), users(vm))
    }

    @Test
    fun `ほかの端末でブロックした人は、引っ張って更新でいいねを読めなくても、今の行から消す`() {
        val vm = loaded("a", "b")
        blockList.result = AppResult.Ok(setOf(a))
        vm.refresh()
        loads.completeLast(AppResult.Err(AppError.Network))
        assertEquals(listOf("b"), users(vm))
    }

    @Test
    fun `開いている間にブロックした人を消し、読んでいる途中の一覧からも除く。全員消えたら0件にする`() {
        val vm = loaded("a", "b")
        blockedUsers.notify(a)
        assertEquals(listOf("b"), users(vm))

        // ブロック中の一覧を読んでいる間に届いた知らせは、古い一覧が返っても残す
        blockList.holds = true
        vm.refresh()
        blockedUsers.notify(b)
        blockList.completeLast(AppResult.Ok(setOf(a)))
        loads.completeLast(found("a", "b", "c"))
        assertEquals(listOf("c"), users(vm))

        blockedUsers.notify(Uid("c"))
        assertEquals(FeedContent.EMPTY, content(vm))
    }

    @Test
    fun `開いている間にブロックした人は、ブロック中の一覧を読み終えた後の知らせでも、次に一覧を読めなくても除く`() {
        // ブロック中の一覧は読み終え、いいねを読んでいる間に届いた知らせ
        val vm = viewModel()
        blockedUsers.notify(a)
        loads.completeLast(found("a", "b", "c"))
        assertEquals(listOf("b", "c"), users(vm))

        // 知らせの後の読み直しで、ブロック中の一覧を読めなかった
        blockedUsers.notify(b)
        blockList.result = AppResult.Err(AppError.Network)
        vm.refresh()
        loads.completeLast(found("a", "b", "c"))
        assertEquals(listOf("c"), users(vm))
    }

    // ── フォロー ──

    @Test
    fun `自分のフォロー中を読み終えるまで確認中、読めたら入っているかで決める`() {
        val vm = viewModel()
        loads.completeLast(found("a", "b"))
        assertEquals(FollowButtonState.Checking, vm.follows.value[a])

        follows.ownFollowings.completeLast(AppResult.Ok(setOf(a)))
        assertEquals(mapOf<Uid, FollowButtonState>(a to ready(true), b to ready(false)), vm.follows.value)
    }

    @Test
    fun `自分のフォロー中を読めなければ、一覧を残してボタンを使えなくし、それだけを読み直せる`() {
        val vm = viewModel()
        loads.completeLast(found("a"))
        follows.ownFollowings.completeLast(AppResult.Err(AppError.Network))
        assertEquals(listOf("a"), users(vm))
        assertEquals(FollowButtonState.Unavailable, vm.follows.value[a])
        assertTrue(vm.followLoadFailed.value)
        assertEquals("ReactedUsersViewModel.loadOwnFollowingIds", analytics.errors.single().second)
        vm.setFollowing(a, true)
        assertEquals(emptyList(), follows.writes.calls)

        vm.retryOwnFollowing()
        assertFalse(vm.followLoadFailed.value)
        follows.ownFollowings.completeLast(AppResult.Ok(emptySet()))
        assertEquals(ready(false), vm.follows.value[a])
        assertEquals(1, loads.calls.size)
    }

    @Test
    fun `自分のフォロー中は、読み直しの前に始めた結果が後から届いても使わない`() {
        val vm = viewModel()
        vm.refresh()
        loads.completeLast(found("a"))
        follows.ownFollowings.pending[1].complete(AppResult.Ok(setOf(a)))
        follows.ownFollowings.pending[0].complete(AppResult.Ok(emptySet()))
        assertEquals(ready(true), vm.follows.value[a])
    }

    @Test
    fun `後から確かめた方を使う（プロフィールで押して戻ったときと、一覧を読み直したとき）`() {
        val vm = loaded("a")
        // プロフィールで押した結果は、前に読んだフォロー中より新しい
        owner.async { store.setFollowing(a, true) }
        follows.writes.completeLast(AppResult.Ok(FollowWrite.CHANGED))
        assertEquals(ready(true), vm.follows.value[a])

        // その後に読み直したフォロー中の方が新しい（別の端末で解除していた）
        vm.refresh()
        loads.completeLast(found("a"))
        follows.ownFollowings.completeLast(AppResult.Ok(emptySet()))
        assertEquals(ready(false), vm.follows.value[a])
    }

    @Test
    fun `フォローが無効なビルドでは、一覧は出し、ボタンを出さず、自分のフォロー中を読まない`() {
        val vm = viewModel(enabled = emptySet())
        loads.completeLast(found("a"))
        assertEquals(listOf("a"), users(vm))
        assertEquals<FollowButtonState?>(FollowButtonState.Hidden, vm.follows.value[a])
        assertEquals(emptyList(), follows.ownFollowings.calls)
    }

    @Test
    fun `フォローと解除は、成功してから状態が変わり、この一覧の名前で計測を送る`() {
        val vm = loaded("a")
        analytics.events.clear()
        vm.setFollowing(a, true)
        assertEquals(ready(false, busy = true), vm.follows.value[a])
        vm.setFollowing(a, true)
        assertEquals(listOf(a to true), follows.writes.calls)
        follows.writes.completeLast(AppResult.Ok(FollowWrite.CHANGED))
        assertEquals(ready(true), vm.follows.value[a])

        vm.setFollowing(a, false)
        follows.writes.completeLast(AppResult.Ok(FollowWrite.CHANGED))
        assertEquals(ready(false), vm.follows.value[a])
        assertEquals(listOf("a"), users(vm))
        assertEquals(listOf(EventName.FOLLOW_LIST_FOLLOWED to followParams, EventName.FOLLOW_LIST_UNFOLLOWED to followParams), analytics.events)
    }

    @Test
    fun `フォローに失敗したら状態を変えずに知らせ、断られたときは理由を出さない`() {
        val vm = loaded("a")
        analytics.events.clear()
        vm.setFollowing(a, true)
        follows.writes.completeLast(AppResult.Err(AppError.PermissionDenied))
        assertEquals(ready(false), vm.follows.value[a])
        assertEquals(R.string.follow_failed, vm.state.value.notice?.title)
        assertNull(vm.state.value.notice?.reason)
        assertEquals(emptyList(), analytics.events)
    }

    @Test
    fun `オフラインの間は書かない`() {
        val vm = loaded("a")
        online.value = false
        vm.setFollowing(a, true)
        assertEquals(emptyList(), follows.writes.calls)
    }

    // ── 計測 ──

    @Test
    fun `画面名は、呼ばれるたびに1回送る`() {
        val vm = viewModel()
        assertEquals(emptyList(), analytics.screens)
        vm.onScreenShown()
        assertEquals(listOf(ScreenName.REACTED_USERS), analytics.screens)
    }
}
