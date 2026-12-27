// ⭐️ 他人のプロフィールの、フォロー・人数・ブロックの状態の単体テスト（android-follow 要件 1・2・7・9.14）
package com.yoshidometoru.soramoyou.feature.profile

import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.WriteCapability
import com.yoshidometoru.soramoyou.data.model.AuthorDisplay
import com.yoshidometoru.soramoyou.data.model.FollowListKind
import com.yoshidometoru.soramoyou.data.model.FollowWrite
import com.yoshidometoru.soramoyou.data.model.PublicProfileView
import com.yoshidometoru.soramoyou.data.repository.BlockedUsers
import com.yoshidometoru.soramoyou.data.repository.DefaultFollowStateStore
import com.yoshidometoru.soramoyou.feature.FakeWriteGate
import com.yoshidometoru.soramoyou.feature.RecordingFeatureAnalytics
import com.yoshidometoru.soramoyou.feature.feed.FakeBlockListRepository
import com.yoshidometoru.soramoyou.feature.feed.page
import com.yoshidometoru.soramoyou.feature.feed.posts
import com.yoshidometoru.soramoyou.feature.follow.FakeFollowRepository
import com.yoshidometoru.soramoyou.feature.follow.FollowButtonState
import com.yoshidometoru.soramoyou.feature.follow.FollowListViewModel
import com.yoshidometoru.soramoyou.feature.follow.IgnoringSessionManager
import com.yoshidometoru.soramoyou.feature.follow.followPage
import com.yoshidometoru.soramoyou.feature.immediateScope
import com.yoshidometoru.soramoyou.feature.moderation.FakeModerationRepository
import com.yoshidometoru.soramoyou.feature.moderation.ModerationAction
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** 置き場は本物（DefaultFollowStateStore）を使い、読み書きの終わる時を偽物で止めて、画面が見る状態を確かめる。 */
class UserProfileFollowTest {

    private val target = Uid("someone")
    private val me = Uid("me")
    private val profiles = FakeProfileRepository()
    private val follows = FakeFollowRepository()
    private val moderation = FakeModerationRepository()
    private val analytics = RecordingFeatureAnalytics()
    private val online = MutableStateFlow(true)
    private val blockedUsers = BlockedUsers()
    private var gate = FakeWriteGate(setOf(WriteCapability.FOLLOW, WriteCapability.BLOCK))
    private val store = DefaultFollowStateStore(follows, { me }, blockedUsers, IgnoringSessionManager, immediateScope())
    private val owner = immediateScope()

    private fun viewModel(uid: Uid = target) =
        UserProfileViewModel(uid, profiles, analytics, online, store, gate, { me }, moderation, blockedUsers, owner)

    /** フォローの状態が [following]、フォロワーが [followers] 人の画面。 */
    private fun shown(following: Boolean = false, followers: Long = 10): UserProfileViewModel = viewModel().also {
        header(followers)
        follows.statuses.completeLast(AppResult.Ok(following))
    }

    private fun header(followers: Long) {
        val profile = PublicProfileView(target, AuthorDisplay.Named("くも", null), bio = null, postsCount = 0, followersCount = followers)
        profiles.publicProfiles.completeLast(AppResult.Ok(profile))
    }

    private fun followers(vm: UserProfileViewModel): Long = assertIs<ProfileHeaderState.Shown>(vm.header.value).followersCount

    private fun ready(isFollowing: Boolean, busy: Boolean = false) = FollowButtonState.Ready(isFollowing, busy)

    // ── 状態の読み取り ──

    @Test
    fun `開くと状態を読み、読み終えるまで確認中、読めたらその状態になる`() {
        val vm = viewModel()
        assertEquals(listOf(target), follows.statuses.calls)
        assertEquals(FollowButtonState.Checking, vm.follow.value)

        follows.statuses.completeLast(AppResult.Ok(true))
        assertEquals(ready(isFollowing = true), vm.follow.value)
    }

    @Test
    fun `読めなければ未フォローとせずに記録し、読み直しは状態だけを読んで見出しと投稿を残す`() {
        val vm = viewModel()
        header(followers = 10)
        profiles.publicPages.completeLast(page(posts("p", 2), reachedEnd = true))
        follows.statuses.completeLast(AppResult.Err(AppError.Network))

        assertEquals(FollowButtonState.Unavailable, vm.follow.value)
        assertEquals(listOf<Pair<AppError, String>>(AppError.Network to "UserProfileViewModel.loadFollow"), analytics.errors)
        vm.setFollowing(true)
        assertEquals(emptyList(), follows.writes.calls)

        vm.retryFollow()
        assertEquals(FollowButtonState.Checking, vm.follow.value)
        assertEquals(1, profiles.publicProfiles.calls.size)
        assertEquals(1, profiles.publicPages.calls.size)
        assertEquals(posts("p", 2), vm.posts.value.posts)
        assertEquals(10, followers(vm))
        follows.statuses.completeLast(AppResult.Ok(false))
        assertEquals(ready(isFollowing = false), vm.follow.value)
    }

    @Test
    fun `前に別の画面で確かめた状態は使わず、読み終えるまで確認中にする`() {
        shown(following = true)

        val second = viewModel()

        assertEquals(FollowButtonState.Checking, second.follow.value)
    }

    @Test
    fun `引っ張って更新では状態も読み直し、その間は前の状態を出し、読めなければ確認できませんにする`() {
        val vm = shown(following = true)

        vm.refresh()
        assertEquals(2, follows.statuses.calls.size)
        assertEquals(ready(isFollowing = true), vm.follow.value)

        follows.statuses.completeLast(AppResult.Err(AppError.Network))
        assertEquals(FollowButtonState.Unavailable, vm.follow.value)
    }

    @Test
    fun `更新の読み取りの間に押した結果は、読み取りが失敗しても残る`() {
        val vm = shown(following = false)
        vm.refresh()
        vm.setFollowing(true)
        follows.writes.completeLast(AppResult.Ok(FollowWrite.CHANGED))

        follows.statuses.completeLast(AppResult.Err(AppError.Network))

        assertEquals(ready(isFollowing = true), vm.follow.value)
    }

    @Test
    fun `FOLLOWが無効なビルドと自分のプロフィールでは、状態を読まずボタンも出さない`() {
        assertEquals(FollowButtonState.Hidden, viewModel(me).follow.value)
        gate = FakeWriteGate(setOf(WriteCapability.BLOCK))
        val vm = viewModel()
        vm.refresh()
        vm.retryFollow()

        assertEquals(FollowButtonState.Hidden, vm.follow.value)
        assertEquals(emptyList(), follows.statuses.calls)
    }

    // ── 押したとき ──

    @Test
    fun `押すと通信中になり、書けたら状態と人数が動く。投稿は読み直さず、計測も送らない`() {
        val vm = shown(following = false, followers = 10)

        vm.setFollowing(true)
        assertEquals(ready(isFollowing = false, busy = true), vm.follow.value)
        assertEquals(10, followers(vm))
        vm.setFollowing(true)
        assertEquals(listOf(target to true), follows.writes.calls)

        follows.writes.completeLast(AppResult.Ok(FollowWrite.CHANGED))
        assertEquals(ready(isFollowing = true), vm.follow.value)
        assertEquals(11, followers(vm))
        assertEquals(1, profiles.publicPages.calls.size)
        assertEquals(emptyList(), analytics.events)

        vm.setFollowing(false)
        follows.writes.completeLast(AppResult.Ok(FollowWrite.CHANGED))
        assertEquals(ready(isFollowing = false), vm.follow.value)
        assertEquals(10, followers(vm))
    }

    @Test
    fun `何も書かなかった成功では、状態だけがそろい、人数は動かない`() {
        val vm = shown(following = false, followers = 10)

        vm.setFollowing(true)
        follows.writes.completeLast(AppResult.Ok(FollowWrite.UNCHANGED))

        assertEquals(ready(isFollowing = true), vm.follow.value)
        assertEquals(10, followers(vm))
    }

    @Test
    fun `失敗したら状態と人数は押す前のままで、理由は権限の拒否のときだけ付けない`() {
        val vm = shown(following = false, followers = 10)

        vm.setFollowing(true)
        follows.writes.completeLast(AppResult.Err(AppError.PermissionDenied))
        assertEquals(ready(isFollowing = false), vm.follow.value)
        assertEquals(10, followers(vm))
        val denied = assertNotNull(vm.followFailure.value)
        assertEquals(R.string.follow_failed, denied.title)
        assertNull(denied.reason)

        vm.setFollowing(true)
        assertNull(vm.followFailure.value)
        follows.writes.completeLast(AppResult.Err(AppError.Network))
        assertNotNull(assertNotNull(vm.followFailure.value).reason)
        vm.dismissFollowFailure()
        assertNull(vm.followFailure.value)
    }

    @Test
    fun `オフラインの間は書かず、接続が戻れば開き直さずに押せる`() {
        val vm = shown(following = false)
        online.value = false
        vm.setFollowing(true)
        assertEquals(emptyList(), follows.writes.calls)

        online.value = true
        vm.setFollowing(true)
        assertEquals(listOf(target to true), follows.writes.calls)
    }

    @Test
    fun `画面を離れた後に書き終わっても、共有の状態には反映される`() {
        val vm = shown(following = false)
        vm.setFollowing(true)

        owner.cancel()
        follows.writes.completeLast(AppResult.Ok(FollowWrite.CHANGED))

        assertEquals(true, store.exact.value[target]?.isFollowing)
        assertEquals(emptySet(), store.inFlight.value)
    }

    // ── 人数 ──

    @Test
    fun `読み直した人数が同じなら動かした分を残し、違えば読んだ人数だけを出す`() {
        val vm = shown(following = false, followers = 10)
        vm.setFollowing(true)
        follows.writes.completeLast(AppResult.Ok(FollowWrite.CHANGED))

        vm.refresh()
        header(followers = 10)
        assertEquals(11, followers(vm))

        vm.refresh()
        header(followers = 15)
        assertEquals(15, followers(vm))
    }

    @Test
    fun `人数は0未満にしない`() {
        val vm = shown(following = true, followers = 0)
        vm.setFollowing(false)
        follows.writes.completeLast(AppResult.Ok(FollowWrite.CHANGED))

        assertEquals(0, followers(vm))
    }

    @Test
    fun `見出しを読む前に届いた増減は捨て、後から届いた人数をそのまま出す`() {
        val vm = viewModel()
        follows.statuses.completeLast(AppResult.Ok(false))
        vm.setFollowing(true)
        follows.writes.completeLast(AppResult.Ok(FollowWrite.CHANGED))

        header(followers = 11)

        assertEquals(11, followers(vm))
    }

    // ── ブロック ──

    @Test
    fun `他人なら、投稿が0件でも見出しが失敗してもブロックでき、自分には出さない`() {
        val vm = viewModel()
        profiles.publicProfiles.completeLast(AppResult.Err(AppError.Network))
        profiles.publicPages.completeLast(page(emptyList(), reachedEnd = true))

        assertTrue(vm.canBlock)
        vm.requestBlock()
        assertEquals(target, vm.moderation.state.value.blockUserTarget)
        assertFalse(viewModel(me).canBlock)
    }

    @Test
    fun `フォローの通信中は、ブロックの確認を出さない`() {
        val vm = shown()
        vm.setFollowing(true)
        vm.requestBlock()
        assertFalse(vm.moderation.state.value.confirmingBlock)

        follows.writes.completeLast(AppResult.Ok(FollowWrite.CHANGED))
        vm.requestBlock()
        assertTrue(vm.moderation.state.value.confirmingBlock)
    }

    @Test
    fun `ブロックの確認中と送信中は、フォローを書かない`() {
        val vm = shown()
        vm.requestBlock()
        vm.setFollowing(true)
        vm.moderation.confirmBlock()
        vm.setFollowing(true)

        assertEquals(emptyList(), follows.writes.calls)
        assertEquals(listOf(target), moderation.blockCalls)
    }

    @Test
    fun `ブロックに成功するとフォロー中が解け、失敗では何も変わらず、もう一度フォローを操作できる`() {
        val vm = shown(following = true)
        vm.requestBlock()
        vm.moderation.confirmBlock()
        moderation.completeLast(AppResult.Err(AppError.Network))
        assertEquals(ready(isFollowing = true), vm.follow.value)
        assertEquals(ModerationAction.BLOCK, vm.moderation.state.value.failure?.action)
        vm.moderation.dismissFailure()

        vm.requestBlock()
        vm.moderation.confirmBlock()
        moderation.completeLast(AppResult.Ok(Unit))
        assertEquals(ready(isFollowing = false), vm.follow.value)
        assertEquals(target, vm.moderation.state.value.blockedAuthor)
        // フォロー文書の削除はサーバーに任せる
        assertEquals(emptyList(), follows.writes.calls)
    }

    @Test
    fun `ブロックできた後は、画面が閉じるまでフォローを書かない`() {
        val vm = shown()
        vm.requestBlock()
        vm.moderation.confirmBlock()
        moderation.completeLast(AppResult.Ok(Unit))

        vm.setFollowing(true)

        assertEquals(emptyList(), follows.writes.calls)
    }

    @Test
    fun `別の画面でこの人をブロックできた後も、フォローを書かず、画面にも押せないと伝える`() {
        val vm = shown()

        blockedUsers.notify(Uid("another"))
        assertFalse(vm.followLocked.value, "ほかの人のブロックで止まった")

        blockedUsers.notify(target)
        vm.setFollowing(true)

        assertTrue(vm.followLocked.value)
        assertEquals(emptyList(), follows.writes.calls)
        // この画面からのブロックではないので、画面を閉じる合図は出さない
        assertNull(vm.moderation.state.value.blockedAuthor)
    }

    @Test
    fun `画面に渡す押せない印は、この画面のブロックの確認中・送信中・できた後に立ち、やめたか失敗したら下りる`() {
        val vm = shown()
        assertFalse(vm.followLocked.value)

        vm.requestBlock()
        assertTrue(vm.followLocked.value, "確認中")
        vm.moderation.cancelBlock()
        assertFalse(vm.followLocked.value, "やめた後")

        vm.requestBlock()
        vm.moderation.confirmBlock()
        assertTrue(vm.followLocked.value, "送信中")
        moderation.completeLast(AppResult.Err(AppError.Network))
        assertFalse(vm.followLocked.value, "失敗の後")
        vm.moderation.dismissFailure()

        vm.requestBlock()
        vm.moderation.confirmBlock()
        moderation.completeLast(AppResult.Ok(Unit))
        assertTrue(vm.followLocked.value, "できた後")
    }

    @Test
    fun `ブロックの送信中に画面を離れても、一覧からその人をフォローできず、失敗したら押せるようになる`() {
        val list = followersList()
        val vm = shown()
        vm.requestBlock()
        vm.moderation.confirmBlock()
        owner.cancel()

        list.setFollowing(target, true)
        assertEquals(emptyList(), follows.writes.calls)
        assertEquals<FollowButtonState?>(ready(isFollowing = false), list.follows.value[target])
        assertEquals(emptyList(), analytics.events)

        moderation.completeLast(AppResult.Err(AppError.Network))
        list.setFollowing(target, true)
        assertEquals(listOf(target to true), follows.writes.calls)
    }

    /** [target] が 1 行だけ並ぶ、自分のフォロワー一覧。プロフィールの下に残っている画面なので、別の scope で動かす。 */
    private fun followersList(): FollowListViewModel {
        val list = FollowListViewModel(
            FollowListKind.FOLLOWERS, me, follows, store, FakeBlockListRepository(), profiles, gate, analytics, online, { me }, blockedUsers, immediateScope(),
        )
        follows.pages.completeLast(followPage(target.value))
        follows.ownFollowings.completeLast(AppResult.Ok(emptySet()))
        return list
    }
}
