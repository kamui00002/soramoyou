// ⭐️ タグ詳細の画面の状態の単体テスト：先頭・続きの取得、ブロックの除外と 0 件のページの先読み、失敗の表示と記録、画面名と計測
package com.yoshidometoru.soramoyou.feature.search

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.WriteCapability
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.data.remote.read.RawCursor
import com.yoshidometoru.soramoyou.data.repository.BlockedUsers
import com.yoshidometoru.soramoyou.data.repository.DeletedPosts
import com.yoshidometoru.soramoyou.data.repository.SessionState
import com.yoshidometoru.soramoyou.data.repository.ShownPostsListener
import com.yoshidometoru.soramoyou.feature.FakeWriteGate
import com.yoshidometoru.soramoyou.feature.RecordingFeatureAnalytics
import com.yoshidometoru.soramoyou.feature.feed.FakeAuthorProfileCache
import com.yoshidometoru.soramoyou.feature.feed.FakeBlockListRepository
import com.yoshidometoru.soramoyou.feature.feed.FakeLikeStateStore
import com.yoshidometoru.soramoyou.feature.feed.FeedContent
import com.yoshidometoru.soramoyou.feature.feed.cursor
import com.yoshidometoru.soramoyou.feature.feed.feedContentOf
import com.yoshidometoru.soramoyou.feature.feed.page
import com.yoshidometoru.soramoyou.feature.feed.post
import com.yoshidometoru.soramoyou.feature.feed.posts
import com.yoshidometoru.soramoyou.feature.immediateScope
import com.yoshidometoru.soramoyou.platform.EventName
import com.yoshidometoru.soramoyou.platform.ParamValue
import com.yoshidometoru.soramoyou.platform.ScreenName
import kotlinx.coroutines.flow.MutableStateFlow
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue

/**
 * 期待値の出どころ（iOS）：
 * - BlockedAuthorPagingTests.swift:69-102（タグ詳細：ブロック中の投稿者だけのページを読み飛ばして次のページを読む）
 * - TagDetailViewModel.swift:53・:80-87（1 ページ 20 件・タグで読む）・PaginatedPostsViewModel.swift（世代・続きの有無・失敗）
 * - TagDetailView.swift:118-122（画面名とイベント）
 */
class TagDetailViewModelTest {

    private val repository = FakeTagFeedRepository()
    private val blockList = FakeBlockListRepository()
    private val authors = FakeAuthorProfileCache()
    private val likes = FakeLikeStateStore()

    /** 表示した投稿の知らせ（お気に入りの確認に使う）で受け取った ID。 */
    private val shown = mutableListOf<List<PostId>>()

    private val analytics = RecordingFeatureAnalytics()
    private val online = MutableStateFlow(true)
    private val session = MutableStateFlow<SessionState>(SessionState.SignedIn(Uid("me"), "me@example.com", isAnonymous = false))
    private val blockedUsers = BlockedUsers()
    private val deleted = DeletedPosts()
    private val tag = "夕焼け"

    private val tagFollows = FakeTagFollowRepository()
    private var gate = FakeWriteGate(setOf(WriteCapability.LIKE))

    private fun viewModel(tag: String = this.tag) = TagDetailViewModel(
        tag,
        repository,
        blockList,
        authors,
        likes,
        gate,
        analytics,
        online,
        session,
        immediateScope(),
        blockedUsers,
        tagFollows,
        deleted.events,
        ShownPostsListener { shown += it },
    )

    private fun ids(vm: TagDetailViewModel): List<String> = vm.state.value.posts.map { it.postId.value }

    private fun by(author: String, prefix: String, count: Int, from: Int = 0): List<PostView> =
        List(count) { post("$prefix-${from + it}", author) }

    // ── タグのフォロー（android-follow 要件 6.14・8.2） ──

    @Test
    fun `一覧が失敗しても、タグのフォローの状態は読めて押せる`() {
        gate = FakeWriteGate(setOf(WriteCapability.LIKE, WriteCapability.FOLLOW))
        val vm = viewModel()
        repository.completeLast(AppResult.Err(AppError.Network))
        tagFollows.statuses.completeLast(AppResult.Ok(false))

        assertEquals(FeedContent.ERROR, feedContentOf(vm.state.value))
        vm.tagFollow.setFollowing(true)
        assertEquals(listOf(tag to true), tagFollows.writes.calls)
    }

    @Test
    fun `FOLLOWが無効なビルドと未ログインでは、タグのフォローの状態を読まない`() {
        viewModel()
        gate = FakeWriteGate(setOf(WriteCapability.LIKE, WriteCapability.FOLLOW))
        session.value = SessionState.SignedOut
        viewModel()

        assertEquals(emptyList(), tagFollows.statuses.calls)
    }

    // ── 先頭から ──

    @Test
    fun `作った時点で、そのタグの先頭のページを、タグを変えずに読む`() {
        val vm = viewModel(" Sky/空 ")

        assertEquals(listOf<Pair<String, RawCursor?>>(" Sky/空 " to null), repository.calls)
        assertTrue(vm.state.value.isRefreshing)
        assertEquals(FeedContent.LOADING, feedContentOf(vm.state.value))

        repository.completeLast(page(posts("a", 2)))

        assertEquals(posts("a", 2), vm.state.value.posts)
        assertFalse(vm.state.value.isRefreshing)
        assertEquals(FeedContent.LIST, feedContentOf(vm.state.value))
    }

    @Test
    fun `そのタグの投稿が無ければ0件の表示になる`() {
        val vm = viewModel()

        repository.completeLast(page(emptyList(), reachedEnd = true))

        assertEquals(FeedContent.EMPTY, feedContentOf(vm.state.value))
    }

    @Test
    fun `引っ張って更新すると先頭から読み直して置き換える`() {
        val vm = viewModel()
        repository.completeLast(page(posts("a", 20)))
        vm.loadMore()
        repository.completeLast(page(posts("b", 20)))

        vm.refresh()
        repository.completeLast(page(posts("c", 3)))

        assertNull(repository.calls.last().second)
        assertEquals(posts("c", 3), vm.state.value.posts)
    }

    // ── 続き ──

    @Test
    fun `続きは前のページの生の起点から読んで末尾に足す`() {
        val vm = viewModel()
        val first = cursor("first")
        repository.completeLast(page(posts("a", 20), next = first))

        vm.loadMore()
        repository.completeLast(page(posts("b", 5), reachedEnd = true))

        assertSame(first, repository.calls[1].second)
        assertEquals(posts("a", 20) + posts("b", 5), vm.state.value.posts)
        assertTrue(vm.state.value.reachedEnd)
    }

    @Test
    fun `続きなしなら、続きを読まない。取得中にもう一度呼んでも二重には読まない`() {
        val vm = viewModel()
        repository.completeLast(page(posts("a", 3), reachedEnd = true))
        vm.loadMore()
        assertEquals(1, repository.calls.size)

        val other = viewModel()
        repository.completeLast(page(posts("b", 20)))
        other.loadMore()
        other.loadMore()
        assertEquals(1 + 2, repository.calls.size)
    }

    @Test
    fun `続きに、もう一覧にある投稿が入っていても、二重に並べない`() {
        val vm = viewModel()
        repository.completeLast(page(posts("a", 20)))
        vm.loadMore()

        repository.completeLast(page(listOf(post("a-3")) + posts("b", 2), reachedEnd = true))

        assertEquals(posts("a", 20).map { it.postId.value } + listOf("b-0", "b-1"), ids(vm))
    }

    // ── ブロック（BlockedAuthorPagingTests.swift:69-102）──

    @Test
    fun `追加読み込みで、1ページ全部がブロック中の投稿者でも、止まらずに次のページまで読む`() {
        blockList.result = AppResult.Ok(setOf(Uid("blocked")))
        repository.queued += page(by("other", "p0", 20), next = cursor("c1"))
        repository.queued += page(by("blocked", "p1", 20, from = 100), next = cursor("c2"))
        repository.queued += page(by("other", "p2", 3, from = 200), next = cursor("c3"), reachedEnd = true)
        val vm = viewModel()

        vm.loadMore()

        assertEquals(20 + 3, vm.state.value.posts.size)
        assertFalse(vm.state.value.posts.any { it.userId == Uid("blocked") })
        assertTrue(vm.state.value.reachedEnd)
        assertEquals(3, repository.calls.size)
    }

    @Test
    fun `1ページ目が全部ブロック中の投稿者でも、空の画面にせず次のページを読む`() {
        blockList.result = AppResult.Ok(setOf(Uid("blocked")))
        val second = by("other", "q", 3, from = 100)
        repository.queued += page(by("blocked", "p", 20), next = cursor("c1"))
        repository.queued += page(second, next = cursor("c2"), reachedEnd = true)

        val vm = viewModel()

        assertEquals(second, vm.state.value.posts)
        assertTrue(vm.state.value.reachedEnd)
        assertEquals(2, repository.calls.size)
    }

    @Test
    fun `0件のページが続いても、先読みは上限（0件のページの後に3ページ）で止める`() {
        blockList.result = AppResult.Ok(setOf(Uid("blocked")))
        repeat(10) { repository.queued += page(by("blocked", "p$it", 20), next = cursor("c$it")) }

        val vm = viewModel()

        assertEquals(1 + 3, repository.calls.size)
        assertTrue(vm.state.value.posts.isEmpty())
        assertFalse(vm.state.value.reachedEnd)
        assertFalse(vm.state.value.isRefreshing)
        // 続きがあるので、0件の表示でなく一覧のまま（末尾が見えたことで続きを読む）
        assertEquals(FeedContent.LIST, feedContentOf(vm.state.value))
    }

    @Test
    fun `ブロック中の一覧を読めなければ、直前の集合のまま除く`() {
        blockList.result = AppResult.Ok(setOf(Uid("blocked")))
        repository.queued += page(by("other", "a", 1))
        val vm = viewModel()
        blockList.result = AppResult.Err(AppError.Network)
        repository.queued += page(by("blocked", "x", 1) + by("other", "y", 1), reachedEnd = true)

        vm.refresh()

        assertEquals(listOf("y-0"), ids(vm))
    }

    @Test
    fun `ブロック中の一覧を一度も読めていなければ、投稿を読まずに失敗の表示にし、再試行で読める`() {
        blockList.result = AppResult.Err(AppError.Network)
        val vm = viewModel()

        assertTrue(repository.calls.isEmpty())
        assertFalse(vm.state.value.isRefreshing)
        assertEquals(FeedContent.ERROR, feedContentOf(vm.state.value))
        // 記録は BlockListRepository が済ませているので、重ねて記録しない
        assertTrue(analytics.errors.isEmpty())
        // 続きの取得からも、投稿を読み始めない
        vm.loadMore()
        assertTrue(repository.calls.isEmpty())

        blockList.result = AppResult.Ok(setOf(Uid("blocked")))
        repository.queued += page(by("blocked", "x", 1) + by("other", "y", 1), reachedEnd = true)
        vm.refresh()

        assertNull(vm.state.value.error)
        assertEquals(listOf("y-0"), ids(vm))
    }

    @Test
    fun `ブロック中の一覧を一度も読めていないときの失敗も、オフラインならオフラインの表示になる`() {
        blockList.result = AppResult.Err(AppError.Network)
        online.value = false

        val vm = viewModel()

        assertEquals(FeedContent.OFFLINE, feedContentOf(vm.state.value))
    }

    @Test
    fun `ログアウトの後は、前に読めたブロック中の一覧の印を使わない`() {
        repository.queued += page(posts("a", 2), reachedEnd = true)
        val vm = viewModel()
        val signedIn = session.value
        session.value = SessionState.SignedOut
        session.value = signedIn
        blockList.result = AppResult.Err(AppError.Network)

        vm.refresh()

        assertEquals(1, repository.calls.size)
        assertEquals(FeedContent.ERROR, feedContentOf(vm.state.value))
    }

    @Test
    fun `別のアカウントに替わったら、前の人の分を読めていても、投稿を出さずに失敗の表示にする`() {
        repository.queued += page(posts("a", 2), reachedEnd = true)
        val vm = viewModel()
        session.value = SessionState.SignedIn(Uid("other"), "other@example.com", isAnonymous = false)
        blockList.result = AppResult.Err(AppError.Network)

        vm.refresh()

        assertEquals(1, repository.calls.size)
        assertTrue(vm.state.value.posts.isEmpty())
        assertEquals(FeedContent.ERROR, feedContentOf(vm.state.value))
    }

    @Test
    fun `ブロックの知らせを受けたら、表示中の一覧からすぐ除き、続きのページからも除く`() {
        val vm = viewModel()
        repository.completeLast(page(by("x", "a", 1) + by("y", "b", 1)))

        blockedUsers.notify(Uid("x"))
        assertEquals(listOf("b-0"), ids(vm))

        vm.loadMore()
        repository.completeLast(page(by("x", "c", 1) + by("y", "d", 1), reachedEnd = true))

        assertEquals(listOf("b-0", "d-0"), ids(vm))
    }

    @Test
    fun `読み直しの途中に届いたブロックの知らせは、サーバーの一覧に無くても消えない`() {
        val vm = viewModel()
        repository.completeLast(page(posts("a", 2), reachedEnd = true))
        blockList.holds = true

        vm.refresh()
        blockedUsers.notify(Uid("x"))
        blockList.completeLast(AppResult.Ok(emptySet()))
        repository.completeLast(page(by("x", "p", 1) + by("y", "q", 1), reachedEnd = true))

        assertEquals(listOf("q-0"), ids(vm))
    }

    @Test
    fun `自分が消した投稿は、一覧から除く`() {
        val vm = viewModel()
        repository.completeLast(page(posts("a", 3)))

        deleted.notify(PostId("a-1"))

        assertEquals(listOf("a-0", "a-2"), ids(vm))
    }

    // ── 失敗（PaginatedPostsViewModel.swift の fetchPosts・loadMorePosts の catch）──

    @Test
    fun `先頭の取得の失敗は、発生箇所つきで記録し、一覧を空にして失敗を表示する`() {
        val vm = viewModel()

        repository.completeLast(AppResult.Err(AppError.PermissionDenied))

        assertEquals(listOf<Pair<AppError, String>>(AppError.PermissionDenied to "TagDetailViewModel.refresh"), analytics.errors)
        assertEquals(AppError.PermissionDenied, vm.state.value.error)
        assertTrue(vm.state.value.posts.isEmpty())
        assertFalse(vm.state.value.isRefreshing)
        assertEquals(FeedContent.ERROR, feedContentOf(vm.state.value))
    }

    @Test
    fun `オフラインで失敗したら、オフラインの表示になり、再試行で読み直せる`() {
        val vm = viewModel()
        online.value = false

        repository.completeLast(AppResult.Err(AppError.Network))

        assertEquals(FeedContent.OFFLINE, feedContentOf(vm.state.value))

        online.value = true
        vm.refresh()
        repository.completeLast(page(posts("a", 2), reachedEnd = true))

        assertNull(vm.state.value.error)
        assertEquals(posts("a", 2), vm.state.value.posts)
    }

    @Test
    fun `続きの失敗では、それまでの一覧を残し、同じ起点で再試行できる`() {
        val vm = viewModel()
        val first = cursor("first")
        repository.completeLast(page(posts("a", 20), next = first))
        vm.loadMore()

        repository.completeLast(AppResult.Err(AppError.Network))

        assertEquals(20, vm.state.value.posts.size)
        assertEquals(AppError.Network, vm.state.value.error)
        assertEquals(listOf<Pair<AppError, String>>(AppError.Network to "TagDetailViewModel.loadMore"), analytics.errors)

        vm.loadMore()
        repository.completeLast(page(posts("b", 2), reachedEnd = true))

        assertSame(first, repository.calls.last().second)
        assertEquals(22, vm.state.value.posts.size)
        assertNull(vm.state.value.error)
    }

    // ── 世代・ログアウト ──

    @Test
    fun `読み直しを始めたら、古い取得の結果は後から届いても捨てる`() {
        val vm = viewModel()
        vm.refresh()

        repository.pending[1].complete(page(posts("new", 2), reachedEnd = true))
        repository.pending[0].complete(page(posts("old", 5), reachedEnd = true))

        assertEquals(posts("new", 2), vm.state.value.posts)
        assertFalse(vm.state.value.isRefreshing)
    }

    @Test
    fun `ログアウトしたら一覧を捨て、取得中の結果は書き戻さない`() {
        val vm = viewModel()

        session.value = SessionState.SignedOut
        repository.completeLast(page(posts("late", 2)))

        assertTrue(vm.state.value.posts.isEmpty())
        assertFalse(vm.state.value.isRefreshing)
    }

    // ── 投稿者・いいね ──

    @Test
    fun `読んだページの投稿者の名前といいね済みを読む。ブロックで除いた投稿は含めない`() {
        blockList.result = AppResult.Ok(setOf(Uid("blocked")))
        repository.queued += page(by("u1", "a", 1) + by("blocked", "b", 1) + by("u2", "c", 1), reachedEnd = true)

        viewModel()

        assertEquals(listOf(setOf(Uid("u1"), Uid("u2"))), authors.ensureCalls)
        assertEquals(listOf(listOf(PostId("a-0"), PostId("c-0"))), likes.refreshCalls)
        assertEquals(likes.refreshCalls.toList(), shown.toList(), "表示した投稿の知らせも、同じ ID で 1 回")
    }

    // ── 画面名と計測 ──

    @Test
    fun `画面を見せたら、画面名とイベントを送る。項目は流入元だけで、タグの文字は入れない`() {
        val vm = viewModel(" 他人が書いた文字 ")

        vm.onScreenShown()

        assertEquals(listOf(ScreenName.TAG_DETAIL), analytics.screens)
        assertEquals(
            listOf(EventName.TAG_DETAIL_OPENED to mapOf<String, ParamValue>("source" to ParamValue.S("post_detail"))),
            analytics.events,
        )
    }

    @Test
    fun `いいねを押すと、その投稿と基準の数で押す`() {
        val vm = viewModel()

        vm.toggleLike(post("a").copy(likesCount = 4))

        assertEquals(listOf(PostId("a") to 4L), likes.toggleCalls)
    }
}
