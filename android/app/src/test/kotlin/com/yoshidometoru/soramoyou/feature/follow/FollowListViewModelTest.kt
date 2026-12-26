// ⭐️ フォロワー一覧・フォロー中一覧の状態の単体テスト（android-follow 要件 3・4・5・7.7・7.12・9.10〜9.12）
package com.yoshidometoru.soramoyou.feature.follow

import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.WriteCapability
import com.yoshidometoru.soramoyou.data.model.AuthorDisplay
import com.yoshidometoru.soramoyou.data.model.FollowListKind
import com.yoshidometoru.soramoyou.data.model.FollowPage
import com.yoshidometoru.soramoyou.data.model.FollowWrite
import com.yoshidometoru.soramoyou.data.model.PublicProfileView
import com.yoshidometoru.soramoyou.data.remote.read.RawCursor
import com.yoshidometoru.soramoyou.data.repository.BlockedUsers
import com.yoshidometoru.soramoyou.data.repository.DefaultFollowStateStore
import com.yoshidometoru.soramoyou.feature.FakeWriteGate
import com.yoshidometoru.soramoyou.feature.RecordingFeatureAnalytics
import com.yoshidometoru.soramoyou.feature.feed.FakeBlockListRepository
import com.yoshidometoru.soramoyou.feature.feed.FeedContent
import com.yoshidometoru.soramoyou.feature.feed.cursor
import com.yoshidometoru.soramoyou.feature.immediateScope
import com.yoshidometoru.soramoyou.feature.profile.FakeProfileRepository
import com.yoshidometoru.soramoyou.platform.EventName
import com.yoshidometoru.soramoyou.platform.ParamValue
import com.yoshidometoru.soramoyou.platform.ScreenName
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** 置き場は本物（DefaultFollowStateStore）を使い、読み書きの終わる時を偽物で止めて確かめる。 */
class FollowListViewModelTest {

    private val me = Uid("me")
    private val other = Uid("other")
    private val a = Uid("a")
    private val b = Uid("b")
    private val follows = FakeFollowRepository()
    private val blockList = FakeBlockListRepository()
    private val profiles = FakeProfileRepository()
    private val analytics = RecordingFeatureAnalytics()
    private val online = MutableStateFlow(true)
    private val blockedUsers = BlockedUsers()
    private var gate = FakeWriteGate(setOf(WriteCapability.FOLLOW))
    private val store = DefaultFollowStateStore(follows, { me }, blockedUsers, IgnoringSessionManager, immediateScope())
    private val owner = immediateScope()

    private fun viewModel(kind: FollowListKind = FollowListKind.FOLLOWERS, of: Uid = me) = FollowListViewModel(
        kind, of, follows, store, blockList, profiles, gate, analytics, online, { me }, blockedUsers, owner,
    )

    /** 先頭の [uids] と、自分のフォロー中 [following] を読み終えた一覧。 */
    private fun loaded(
        vararg uids: String,
        kind: FollowListKind = FollowListKind.FOLLOWERS,
        of: Uid = me,
        following: Set<Uid> = emptySet(),
    ): FollowListViewModel {
        val vm = viewModel(kind, of)
        follows.pages.completeLast(followPage(*uids))
        follows.ownFollowings.pending.lastOrNull()?.complete(AppResult.Ok(following))
        return vm
    }

    private fun rows(vm: FollowListViewModel): List<String> = vm.state.value.rows.map { it.uid.value }

    private fun content(vm: FollowListViewModel): FeedContent = followListContentOf(vm.state.value)

    private fun ready(isFollowing: Boolean, busy: Boolean = false) = FollowButtonState.Ready(isFollowing, busy)

    private fun event(name: EventName, listType: String, isOwn: Boolean) =
        name to mapOf("list_type" to ParamValue.S(listType), "is_own_list" to ParamValue.B(isOwn))

    private fun profile(uid: Uid) = PublicProfileView(uid, AuthorDisplay.Named("なまえ", null), bio = null, postsCount = 0)

    // ── 読み込み ──

    @Test
    fun `開くと先頭を読み、届くまで読み込み中、届いたら行を出す`() {
        val vm = viewModel(FollowListKind.FOLLOWING, other)
        assertEquals(listOf<Triple<FollowListKind, Uid, RawCursor?>>(Triple(FollowListKind.FOLLOWING, other, null)), follows.pages.calls)
        assertEquals(FeedContent.LOADING, content(vm))

        follows.pages.completeLast(followPage("a", "b"))
        assertEquals(listOf("a", "b"), rows(vm))
        assertEquals(FeedContent.LIST, content(vm))
        assertFalse(vm.state.value.isRefreshing)
    }

    @Test
    fun `1件も無ければ0件の表示になる`() {
        assertEquals(FeedContent.EMPTY, content(loaded()))
    }

    @Test
    fun `最初の読み込みの失敗は0件とせずに記録し、読み直せる`() {
        val vm = viewModel()
        follows.pages.completeLast(AppResult.Err(AppError.Network))
        assertEquals(FeedContent.ERROR, content(vm))
        assertEquals(listOf<Pair<AppError, String>>(AppError.Network to "FollowListViewModel.refresh"), analytics.errors)

        // 先頭を読めていない間は、続きを読まない
        vm.loadMore()
        assertEquals(1, follows.pages.calls.size)

        online.value = false
        vm.refresh()
        assertEquals(FeedContent.LOADING, content(vm))
        follows.pages.completeLast(AppResult.Err(AppError.Network))
        assertEquals(FeedContent.OFFLINE, content(vm))
    }

    @Test
    fun `続きは起点から読んで末尾に足し、同じフォロー文書は二重に並べない`() {
        val vm = viewModel()
        val first = cursor("c1")
        follows.pages.completeLast(followPage("a", "b", next = first))

        vm.loadMore()
        vm.loadMore()
        assertEquals(2, follows.pages.calls.size)
        assertEquals(first, follows.pages.calls.last().third)
        follows.pages.completeLast(followPage("b", "c"))

        assertEquals(listOf("a", "b", "c"), rows(vm))
        vm.loadMore()
        assertEquals(2, follows.pages.calls.size)
    }

    @Test
    fun `続きの失敗は行を残して末尾に出し、もう一度同じ起点から読める`() {
        val vm = viewModel()
        val first = cursor("c1")
        follows.pages.completeLast(followPage("a", next = first))
        vm.loadMore()
        follows.pages.completeLast(AppResult.Err(AppError.Network))

        assertEquals(listOf("a"), rows(vm))
        assertEquals(AppError.Network, vm.state.value.error)
        assertEquals("FollowListViewModel.loadMore", analytics.errors.single().second)

        vm.loadMore()
        assertNull(vm.state.value.error)
        assertEquals(first, follows.pages.calls.last().third)
    }

    @Test
    fun `引っ張って更新は一覧を置き換え、失敗したら行を残して知らせる`() {
        val vm = loaded("a", "b")
        vm.refresh()
        assertEquals(listOf("a", "b"), rows(vm))
        follows.pages.completeLast(followPage("c"))
        assertEquals(listOf("c"), rows(vm))

        vm.refresh()
        follows.pages.completeLast(AppResult.Err(AppError.Network))
        assertEquals(listOf("c"), rows(vm))
        assertNull(vm.state.value.error)
        assertEquals(R.string.follow_list_refresh_failed_title, vm.state.value.notice?.title)
        vm.dismissNotice()
        assertNull(vm.state.value.notice)
    }

    @Test
    fun `更新の前に始めた続きの結果は捨てる`() {
        val vm = viewModel()
        follows.pages.completeLast(followPage("a", next = cursor("c1")))
        vm.loadMore()
        vm.refresh()

        follows.pages.pending[1].complete(followPage("old"))
        assertEquals(listOf("a"), rows(vm))
        follows.pages.completeLast(followPage("b"))
        assertEquals(listOf("b"), rows(vm))
    }

    @Test
    fun `壊れた1件を飛ばして0行になっても、続きがあれば次を読む`() {
        val vm = viewModel()
        val first = cursor("c1")
        follows.pages.completeLast(AppResult.Ok(FollowPage(emptyList(), first, reachedEnd = false)))

        assertEquals(first, follows.pages.calls.last().third)
        follows.pages.completeLast(followPage("a"))
        assertEquals(listOf("a"), rows(vm))
    }

    // ── 行のプロフィール ──

    @Test
    fun `行の人のプロフィールを同時に8件まで読み、読めない人も行は残す`() {
        val vm = loaded(*Array(10) { "u$it" })
        assertEquals(8, profiles.publicProfiles.calls.size)

        profiles.publicProfiles.pending[0].complete(AppResult.Ok(profile(Uid("u0"))))
        profiles.publicProfiles.pending[1].complete(AppResult.Err(AppError.Network))

        assertEquals(10, profiles.publicProfiles.calls.size)
        assertEquals(setOf(Uid("u0")), vm.state.value.profiles.keys)
        assertEquals(10, vm.state.value.rows.size)

        // 読めなかった人も、次の読み直しでもう一度読む
        profiles.publicProfiles.pending.drop(2).forEach { it.complete(AppResult.Err(AppError.Network)) }
        vm.refresh()
        follows.pages.completeLast(followPage("u1"))
        assertEquals(Uid("u1"), profiles.publicProfiles.calls.last())
        assertEquals(11, profiles.publicProfiles.calls.size)
    }

    // ── ブロックした人 ──

    @Test
    fun `ブロック中の一覧を一度も読めなければ行を読まずに失敗とし、読めたことがあれば直前の一覧で続ける`() {
        blockList.result = AppResult.Err(AppError.Network)
        val vm = viewModel()
        assertEquals(FeedContent.ERROR, content(vm))
        assertEquals(emptyList(), follows.pages.calls)

        blockList.result = AppResult.Ok(setOf(a))
        vm.refresh()
        follows.pages.completeLast(followPage("a", "b"))
        assertEquals(listOf("b"), rows(vm))

        blockList.result = AppResult.Err(AppError.Network)
        vm.refresh()
        follows.pages.completeLast(followPage("a", "c"))
        assertEquals(listOf("c"), rows(vm))
    }

    @Test
    fun `全員がブロック中のページの次を読む`() {
        blockList.result = AppResult.Ok(setOf(a, b))
        val vm = viewModel()
        follows.pages.completeLast(followPage("a", "b", next = cursor("c1")))

        assertEquals(2, follows.pages.calls.size)
        assertEquals(FeedContent.LOADING, content(vm))
        follows.pages.completeLast(followPage("c"))
        assertEquals(listOf("c"), rows(vm))
    }

    @Test
    fun `0行のページが続いたら、続けて読むのは3ページまでで、0件とは出さない`() {
        blockList.result = AppResult.Ok(setOf(a))
        val vm = viewModel()
        val cursors = List(4) { cursor("c$it") }
        cursors.forEach { follows.pages.completeLast(followPage("a", next = it)) }

        assertEquals(4, follows.pages.calls.size)
        assertFalse(vm.state.value.isRefreshing)
        assertEquals(FeedContent.LIST, content(vm))
        vm.loadMore()
        assertEquals(cursors.last(), follows.pages.calls.last().third)
    }

    @Test
    fun `開いている間にブロックした人の行を消し、続きと、読んでいる途中の一覧からも除く`() {
        val vm = viewModel()
        follows.pages.completeLast(followPage("a", "b", next = cursor("c1")))
        blockedUsers.notify(a)
        assertEquals(listOf("b"), rows(vm))
        vm.loadMore()
        follows.pages.completeLast(followPage("a", "c"))
        assertEquals(listOf("b", "c"), rows(vm))

        // ブロック中の一覧を読んでいる間に届いた知らせは、古い一覧が返っても残す
        blockList.holds = true
        vm.refresh()
        blockedUsers.notify(b)
        blockList.completeLast(AppResult.Ok(emptySet()))
        follows.pages.completeLast(followPage("b", "c"))
        assertEquals(listOf("c"), rows(vm))
    }

    // ── 行のフォロー状態 ──

    @Test
    fun `自分のフォロー中を読み終えるまで確認中、読めたら入っているかで決め、自分の行には出さない`() {
        val vm = viewModel(of = other)
        follows.pages.completeLast(followPage("a", "b", "me"))
        assertEquals(FollowButtonState.Checking, vm.follows.value[a])

        follows.ownFollowings.completeLast(AppResult.Ok(setOf(a)))
        assertEquals(mapOf(a to ready(true), b to ready(false), me to FollowButtonState.Hidden), vm.follows.value)
    }

    @Test
    fun `自分のフォロー中一覧では読まず、続きの人も含めて全員をフォロー中とする`() {
        val vm = viewModel(FollowListKind.FOLLOWING)
        follows.pages.completeLast(followPage("a", next = cursor("c1")))
        vm.loadMore()
        follows.pages.completeLast(followPage("b"))

        assertEquals(emptyList(), follows.ownFollowings.calls)
        assertEquals(mapOf<Uid, FollowButtonState>(a to ready(true), b to ready(true)), vm.follows.value)
    }

    @Test
    fun `自分のフォロー中一覧で解除した人が、読み直したページにまた届いたら、フォロー中に戻す`() {
        val vm = loaded("a", kind = FollowListKind.FOLLOWING)
        vm.setFollowing(a, false)
        follows.writes.completeLast(AppResult.Ok(FollowWrite.CHANGED))
        assertEquals(ready(false), vm.follows.value[a])

        vm.refresh()
        follows.pages.completeLast(followPage("a"))

        assertEquals(ready(true), vm.follows.value[a])
    }

    @Test
    fun `自分のフォロー中を読めなければ、一覧を残してボタンを使えなくし、それだけを読み直せる`() {
        val vm = viewModel()
        follows.pages.completeLast(followPage("a"))
        follows.ownFollowings.completeLast(AppResult.Err(AppError.Network))

        assertEquals(FollowButtonState.Unavailable, vm.follows.value[a])
        assertTrue(vm.followLoadFailed.value)
        assertEquals(listOf("a"), rows(vm))
        assertEquals("FollowListViewModel.ownFollowing", analytics.errors.single().second)
        vm.setFollowing(a, true)
        assertEquals(emptyList(), follows.writes.calls)

        vm.retryOwnFollowing()
        assertFalse(vm.followLoadFailed.value)
        assertEquals(FollowButtonState.Checking, vm.follows.value[a])
        assertEquals(1, follows.pages.calls.size)
        follows.ownFollowings.completeLast(AppResult.Ok(setOf(a)))
        assertEquals(ready(true), vm.follows.value[a])
    }

    @Test
    fun `後から確かめた方を使う（プロフィールで押して戻ったときと、一覧を読み直したとき）`() {
        val vm = loaded("a", following = emptySet())
        // プロフィールで押した結果は、前に読んだ一覧より新しい
        owner.async { store.setFollowing(a, true) }
        follows.writes.completeLast(AppResult.Ok(FollowWrite.CHANGED))
        assertEquals(ready(true), vm.follows.value[a])

        // その後に読み直した一覧の方が新しい（別の端末で解除していた）
        vm.refresh()
        follows.pages.completeLast(followPage("a"))
        follows.ownFollowings.completeLast(AppResult.Ok(emptySet()))
        assertEquals(ready(false), vm.follows.value[a])
    }

    @Test
    fun `FOLLOWが無効なビルドでは、自分のフォロー中を読まず、フォローも削除も出さない`() {
        gate = FakeWriteGate(setOf(WriteCapability.BLOCK))
        val vm = viewModel()
        follows.pages.completeLast(followPage("a"))

        assertEquals(emptyList(), follows.ownFollowings.calls)
        assertEquals<Map<Uid, FollowButtonState>>(mapOf(a to FollowButtonState.Hidden), vm.follows.value)
        assertFalse(vm.followLoadFailed.value)
        assertFalse(vm.canRemove)
        vm.requestRemove(row("a"))
        assertNull(vm.state.value.removalCandidate)
    }

    // ── 行から押したとき ──

    @Test
    fun `通信中はその行だけが押せず、成功したら計測を送り、解除しても行は残る`() {
        val vm = loaded("a", "b", following = setOf(a))
        vm.setFollowing(a, false)
        vm.setFollowing(a, false)
        assertEquals(ready(true, busy = true), vm.follows.value[a])
        assertEquals(ready(false), vm.follows.value[b])
        assertEquals(listOf(a to false), follows.writes.calls)

        follows.writes.completeLast(AppResult.Ok(FollowWrite.CHANGED))
        assertEquals(ready(false), vm.follows.value[a])
        assertEquals(listOf("a", "b"), rows(vm))

        // 何も書かなかった成功（150 人に入らない相手など）でも送る
        vm.setFollowing(b, true)
        follows.writes.completeLast(AppResult.Ok(FollowWrite.UNCHANGED))
        assertEquals(ready(true), vm.follows.value[b])
        assertEquals(
            listOf(
                event(EventName.FOLLOW_LIST_UNFOLLOWED, "followers", isOwn = true),
                event(EventName.FOLLOW_LIST_FOLLOWED, "followers", isOwn = true),
            ),
            analytics.events,
        )
    }

    @Test
    fun `失敗したら押す前の表示に戻して知らせ、計測は送らない`() {
        val vm = loaded("a")
        vm.setFollowing(a, true)
        follows.writes.completeLast(AppResult.Err(AppError.PermissionDenied))

        assertEquals(ready(false), vm.follows.value[a])
        assertEquals(FollowFailureText(R.string.follow_failed, null), vm.state.value.notice)
        assertEquals(emptyList(), analytics.events)
    }

    @Test
    fun `オフラインの間は書かず、接続が戻れば押せる`() {
        val vm = loaded("a")
        online.value = false
        vm.setFollowing(a, true)
        vm.requestRemove(row("a"))
        assertEquals(emptyList(), follows.writes.calls)
        assertNull(vm.state.value.removalCandidate)

        online.value = true
        vm.setFollowing(a, true)
        assertEquals(1, follows.writes.calls.size)
    }

    @Test
    fun `画面を離れた後に書き終わっても、計測は落ちない`() {
        val vm = loaded("a", "b")
        vm.setFollowing(a, true)
        vm.requestRemove(row("b"))
        vm.confirmRemove()
        owner.cancel()
        follows.writes.completeLast(AppResult.Ok(FollowWrite.CHANGED))
        follows.removals.completeLast(AppResult.Ok(FollowWrite.CHANGED))

        assertEquals(listOf(EventName.FOLLOW_LIST_FOLLOWED, EventName.FOLLOWER_REMOVED), analytics.events.map { it.first })
    }

    // ── 開いたことの計測 ──

    @Test
    fun `開いたことは一覧の種類と自分の一覧かで送り、行の計測は自分のフォロワー一覧かで送る`() {
        val vm = loaded("a", kind = FollowListKind.FOLLOWING)
        vm.onScreenShown()
        vm.setFollowing(a, false)
        follows.writes.completeLast(AppResult.Ok(FollowWrite.CHANGED))

        assertEquals(listOf(ScreenName.FOLLOWING_LIST), analytics.screens)
        assertEquals(
            listOf(
                event(EventName.FOLLOW_LIST_OPENED, "following", isOwn = true),
                event(EventName.FOLLOW_LIST_UNFOLLOWED, "following", isOwn = false),
            ),
            analytics.events,
        )
    }

    // ── フォロワーの削除 ──

    @Test
    fun `削除とフォローバックは、自分のフォロワー一覧だけに出す`() {
        val own = FollowListKind.entries.associateWith { viewModel(it, me) }
        val others = FollowListKind.entries.associateWith { viewModel(it, other) }

        assertTrue(own.getValue(FollowListKind.FOLLOWERS).canRemove)
        assertTrue(own.getValue(FollowListKind.FOLLOWERS).isOwnFollowersList)
        val rest = listOf(own.getValue(FollowListKind.FOLLOWING)) + others.values
        assertEquals(listOf(false, false, false), rest.map { it.canRemove })
        assertEquals(listOf(false, false, false), rest.map { it.isOwnFollowersList })
    }

    @Test
    fun `取り消したら何も書かず、確認を出していなければ削除しない`() {
        val vm = loaded("a")
        vm.confirmRemove()
        vm.requestRemove(row("a"))
        assertEquals(row("a"), vm.state.value.removalCandidate)
        vm.cancelRemove()
        vm.confirmRemove()

        assertEquals(emptyList(), follows.removals.calls)
        assertEquals(listOf("a"), rows(vm))
    }

    @Test
    fun `削除の通信中は次の削除を始められず、成功したら行を消し、自分からのフォローは変えない`() {
        val vm = loaded("a", "b", following = setOf(a))
        vm.requestRemove(row("a"))
        vm.confirmRemove()
        vm.confirmRemove()
        vm.requestRemove(row("b"))
        assertTrue(vm.state.value.isRemoving)
        assertNull(vm.state.value.removalCandidate)
        assertEquals(listOf(a), follows.removals.calls)
        assertEquals(ready(true), vm.follows.value[a])

        follows.removals.completeLast(AppResult.Ok(FollowWrite.CHANGED))
        assertEquals(listOf("b"), rows(vm))
        assertFalse(vm.state.value.isRemoving)
        assertEquals(emptyList(), follows.writes.calls)
        assertEquals(listOf(EventName.FOLLOWER_REMOVED to emptyMap<String, ParamValue>()), analytics.events)
    }

    @Test
    fun `削除に成功したら読み上げる相手を持ち、次の確認を出すか読み直すと消す`() {
        val vm = loaded("a", "b", "c")
        assertNull(vm.state.value.removed)
        vm.requestRemove(row("a"))
        vm.confirmRemove()
        assertNull(vm.state.value.removed)
        follows.removals.completeLast(AppResult.Ok(FollowWrite.CHANGED))
        assertEquals(row("a"), vm.state.value.removed)

        // 同じ名前の人を続けて消しても読むように、いったん消してから入れ直す
        vm.requestRemove(row("b"))
        assertNull(vm.state.value.removed)
        vm.confirmRemove()
        follows.removals.completeLast(AppResult.Ok(FollowWrite.CHANGED))
        assertEquals(row("b"), vm.state.value.removed)

        vm.refresh()
        assertNull(vm.state.value.removed)
    }

    @Test
    fun `削除は1回だけ読み上げ、同じ人をもう一度削除したら、また読み上げる`() {
        val vm = loaded("a")
        repeat(2) {
            vm.requestRemove(row("a"))
            vm.confirmRemove()
            follows.removals.completeLast(AppResult.Ok(FollowWrite.CHANGED))
            assertEquals(row("a"), vm.state.value.removed)
            assertFalse(vm.state.value.removedAnnounced, "${it + 1} 回目の削除が、読み上げ済みになっている")

            vm.onRemovedAnnounced()
            // 読んだ後も相手は残す（画面が出している文を消さない）
            assertEquals(row("a"), vm.state.value.removed)
            assertTrue(vm.state.value.removedAnnounced)

            // もう一度フォローされて、読み直した一覧に戻ってくる（文書の ID は同じ）
            vm.refresh()
            follows.pages.completeLast(followPage("a"))
        }
    }

    @Test
    fun `削除に失敗したら行を残して知らせる`() {
        val vm = loaded("a")
        vm.requestRemove(row("a"))
        vm.confirmRemove()
        follows.removals.completeLast(AppResult.Err(AppError.Network))

        assertEquals(listOf("a"), rows(vm))
        assertFalse(vm.state.value.isRemoving)
        assertEquals(R.string.follower_remove_failed_title, vm.state.value.notice?.title)
        assertNull(vm.state.value.removed)
        assertEquals(emptyList(), analytics.events)
    }

    @Test
    fun `読み直しの途中で削除した人は、古い結果が届いても戻らない`() {
        val vm = loaded("a", "b")
        vm.requestRemove(row("a"))
        vm.confirmRemove()
        vm.refresh()
        follows.removals.completeLast(AppResult.Ok(FollowWrite.CHANGED))
        follows.pages.completeLast(followPage("a", "b"))

        assertEquals(listOf("b"), rows(vm))
    }
}
