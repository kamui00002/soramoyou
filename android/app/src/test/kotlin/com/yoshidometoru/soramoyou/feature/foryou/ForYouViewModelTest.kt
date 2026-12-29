// ⭐️ 「あなた向け」の画面の状態の単体テスト（android-for-you 要件 1〜9・10.9）
package com.yoshidometoru.soramoyou.feature.foryou

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.WriteCapability
import com.yoshidometoru.soramoyou.data.remote.read.RawCursor
import com.yoshidometoru.soramoyou.data.repository.BlockedUsers
import com.yoshidometoru.soramoyou.data.repository.DeletedPosts
import com.yoshidometoru.soramoyou.data.repository.FollowEdits
import com.yoshidometoru.soramoyou.data.repository.ForYouPage
import com.yoshidometoru.soramoyou.data.repository.ForYouPost
import com.yoshidometoru.soramoyou.data.repository.ForYouRepository
import com.yoshidometoru.soramoyou.data.repository.ForYouSetup
import com.yoshidometoru.soramoyou.data.repository.ForYouStream
import com.yoshidometoru.soramoyou.data.repository.ForYouTagSource
import com.yoshidometoru.soramoyou.data.repository.ForYouTags
import com.yoshidometoru.soramoyou.data.repository.SessionState
import com.yoshidometoru.soramoyou.data.repository.ShownPostsListener
import com.yoshidometoru.soramoyou.feature.FakeWriteGate
import com.yoshidometoru.soramoyou.feature.RecordingFeatureAnalytics
import com.yoshidometoru.soramoyou.feature.feed.FakeAuthorProfileCache
import com.yoshidometoru.soramoyou.feature.feed.FakeLikeStateStore
import com.yoshidometoru.soramoyou.feature.feed.FeedContent
import com.yoshidometoru.soramoyou.feature.feed.post
import com.yoshidometoru.soramoyou.feature.immediateScope
import com.yoshidometoru.soramoyou.feature.moderation.FakeModerationRepository
import com.yoshidometoru.soramoyou.feature.moderation.ModerationAction
import com.yoshidometoru.soramoyou.platform.ParamValue
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.flow.MutableStateFlow

/** 偽物の読み取りは、テストが結果を渡すまで待つ。スコープは Unconfined なので、渡すとその場で続きが進む。 */
class ForYouViewModelTest {

    private val repository = FakeForYouRepository()
    private val authors = FakeAuthorProfileCache()
    private val likes = FakeLikeStateStore()
    private val analytics = RecordingFeatureAnalytics()
    private val online = MutableStateFlow(true)
    private val session = MutableStateFlow(signedIn("me"))
    private val moderationRepository = FakeModerationRepository()
    private val blockedUsers = BlockedUsers()
    private val deletedPosts = DeletedPosts()
    private val edits = FollowEdits()
    private val shown = mutableListOf<List<PostId>>()

    private fun signedIn(uid: String): SessionState = SessionState.SignedIn(Uid(uid), "$uid@example.com", isAnonymous = false)

    private fun viewModel() = ForYouViewModel(
        repository,
        authors,
        likes,
        FakeWriteGate(setOf(WriteCapability.LIKE, WriteCapability.REPORT, WriteCapability.BLOCK)),
        analytics,
        online,
        session,
        immediateScope(),
        moderationRepository,
        blockedUsers,
        deletedPosts.events,
        edits,
        ShownPostsListener { shown += it },
    )

    /** ホームが前に出て「あなた向け」を選んだところ（最初の読み込みが始まっている）。 */
    private fun opened() = viewModel().apply {
        onHomeResumed()
        onSegmentPressed(HomeFeedSegment.FOR_YOU)
    }

    private fun setup(
        followees: AppResult<List<Uid>> = AppResult.Ok(listOf(Uid("alice"))),
        tags: AppResult<ForYouTags> = AppResult.Ok(ForYouTags(emptyList(), ForYouTagSource.NONE)),
        blocked: AppResult<Set<Uid>> = AppResult.Ok(emptySet()),
    ) = ForYouSetup(blocked, followees, tags)

    private val oneTag = AppResult.Ok(ForYouTags(listOf("空"), ForYouTagSource.FOLLOWED))
    private var clock = 1_000_000L

    /** 呼ぶたびに古くなる日時を付けたページ。 */
    private fun page(vararg ids: String, author: String = "alice", more: Boolean = false): AppResult<ForYouPage> = AppResult.Ok(
        ForYouPage(
            ids.map { ForYouPost(post(it, author), Instant.ofEpochSecond(clock--)) },
            next = RawCursor(ids.lastOrNull() ?: "空のページ"),
            exhausted = !more,
        ),
    )

    private fun full(prefix: String, author: String = "alice") = page(*Array(20) { "$prefix$it" }, author = author, more = true)

    private val err = AppResult.Err(AppError.PermissionDenied)

    private fun ForYouViewModel.ids() = state.value.posts.map { it.postId.value }
    private fun ForYouViewModel.content() = forYouContentOf(state.value)
    private fun eventsNamed(name: String) = analytics.events.filter { it.first.value == name }.map { it.second }
    private fun contexts() = analytics.errors.map { it.second }

    // ── 選ばれるまで読まない（要件 1.2・2.1〜2.5）──

    @Test
    fun `選ばれるまでは、ホームが前に出てもフォローを変えても1件も読まない`() {
        val vm = viewModel()
        vm.onHomeResumed()
        edits.bump()

        assertEquals(HomeFeedSegment.ALL, vm.selected.value)
        assertEquals(0, repository.setups.size)
        assertEquals(0, repository.pages.size)
        assertEquals(FeedContent.LOADING, vm.content())
    }

    @Test
    fun `初めて選ぶと先頭から1回読み、前のフォローの変更の分は重ねて読まない`() {
        edits.bump()
        val vm = opened()
        assertEquals(1, repository.setups.size)

        repository.setups.last().complete(setup())
        repository.complete(page("a", "b"))

        assertEquals(listOf("a", "b"), vm.ids())
        assertEquals(FeedContent.LIST, vm.content())
        assertEquals(1, repository.setups.size)
    }

    @Test
    fun `選んでもホームが前に出ていなければ読まず、出たら読む`() {
        val vm = viewModel()
        vm.onSegmentPressed(HomeFeedSegment.FOR_YOU)
        assertEquals(0, repository.setups.size)
        vm.onHomeResumed()
        assertEquals(1, repository.setups.size)
    }

    @Test
    fun `読み込み中に行き来しても、始めた読み込みを続けて二重に読まない`() {
        val vm = opened()
        vm.onSegmentPressed(HomeFeedSegment.ALL)
        vm.onSegmentPressed(HomeFeedSegment.FOR_YOU)
        repository.setups.last().complete(setup())
        repository.complete(page("a"))
        vm.onSegmentPressed(HomeFeedSegment.ALL)
        vm.onPageSettled(HomeFeedSegment.FOR_YOU)

        assertEquals(1, repository.setups.size)
        assertEquals(listOf("a"), vm.ids())
    }

    // ── 計測（要件 1.5・9.8〜9.11・9.13）──

    @Test
    fun `切り替えは変わったときだけ、押したかめくったかを付けて送る`() {
        val vm = viewModel()
        vm.onSegmentPressed(HomeFeedSegment.ALL)
        vm.onPageSettled(HomeFeedSegment.ALL)
        assertEquals(emptyList(), analytics.events)

        vm.onSegmentPressed(HomeFeedSegment.FOR_YOU)
        vm.onPageSettled(HomeFeedSegment.FOR_YOU)
        vm.onPageSettled(HomeFeedSegment.ALL)

        assertEquals(
            listOf(
                mapOf("segment" to ParamValue.S("for_you"), "via" to ParamValue.S("tap")),
                mapOf("segment" to ParamValue.S("all"), "via" to ParamValue.S("swipe")),
            ),
            eventsNamed("home_feed_segment_changed"),
        )
    }

    @Test
    fun `先頭を読み終えたら、件数とタグの出所だけを1回送り、続きでは送らない`() {
        val vm = opened()
        repository.setups.last().complete(setup(tags = AppResult.Ok(ForYouTags(listOf("空", "雲"), ForYouTagSource.INFERRED))))
        repository.complete(full("a"), full("b"))
        assertEquals(
            listOf(
                mapOf(
                    "post_count" to ParamValue.L(20),
                    "followee_count" to ParamValue.L(1),
                    "tag_count" to ParamValue.L(2),
                    "tag_source" to ParamValue.S("inferred"),
                ),
            ),
            eventsNamed("for_you_feed_loaded"),
        )

        vm.loadMore()
        repository.complete(page("c"))
        assertTrue(vm.ids().size > 20)
        assertEquals(1, eventsNamed("for_you_feed_loaded").size)
        assertEquals(emptyList(), analytics.screens)
    }

    @Test
    fun `読んだページごとに、投稿者・いいね・お気に入りの確認を1回ずつ呼ぶ`() {
        val vm = opened()
        repository.setups.last().complete(setup())
        repository.complete(full("a"))
        vm.loadMore()
        repository.complete(page("b"))

        val pages = listOf(List(20) { PostId("a$it") }, listOf(PostId("b")))
        assertEquals(pages, shown)
        assertEquals(pages, likes.refreshCalls)
        assertEquals(listOf(setOf(Uid("alice")), setOf(Uid("alice"))), authors.ensureCalls)
    }

    // ── 読み直し（要件 4）──

    @Test
    fun `フォローを変えると、見えているその場で先頭から1回読み直し、繰り返さない`() {
        val vm = opened()
        repository.setups.last().complete(setup())
        repository.complete(page("a"))

        edits.bump()
        assertEquals(2, repository.setups.size)
        assertEquals(listOf("a"), vm.ids(), "読み直している間は前の投稿を残す")
        repository.setups.last().complete(setup())
        repository.complete(page("b"))

        assertEquals(listOf("b"), vm.ids())
        vm.onHomePaused()
        vm.onHomeResumed()
        assertEquals(2, repository.setups.size)
    }

    @Test
    fun `見えていない間に何回変えても、次に見えたときに1回だけ読み直す`() {
        val vm = opened()
        repository.setups.last().complete(setup())
        repository.complete(page("a"))
        vm.onHomePaused()
        edits.bump()
        edits.bump()
        assertEquals(1, repository.setups.size)

        vm.onHomeResumed()
        assertEquals(2, repository.setups.size)
    }

    @Test
    fun `読み込みの途中でフォローを変えたら、読み終えた後にもう1回読み直す`() {
        val vm = opened()
        edits.bump()
        assertEquals(1, repository.setups.size)
        repository.setups.last().complete(setup())
        repository.complete(page("a"))

        assertEquals(2, repository.setups.size)
        repository.setups.last().complete(setup())
        repository.complete(page("b"))
        assertEquals(2, repository.setups.size)
        assertEquals(listOf("b"), vm.ids())
    }

    @Test
    fun `途中でフォローを変えた読み込みが失敗しても、1回だけ読み直し、また失敗したら止まる`() {
        val vm = opened()
        edits.bump()
        repository.setups.last().complete(setup(followees = err))
        assertEquals(2, repository.setups.size)

        repository.setups.last().complete(setup(followees = err))
        assertEquals(2, repository.setups.size)
        assertEquals(FeedContent.ERROR, vm.content())
    }

    @Test
    fun `続きの途中でフォローを変えたら、成功でも失敗でも、終わった後に読み直す`() {
        listOf(page("b"), err).forEachIndexed { index, result ->
            val vm = opened()
            val before = repository.setups.size
            repository.setups.last().complete(setup())
            repository.complete(full("a$index"))
            vm.loadMore()
            edits.bump()
            assertEquals(before, repository.setups.size)
            repository.complete(result)
            assertEquals(before + 1, repository.setups.size)
            vm.onHomePaused()
        }
    }

    @Test
    fun `続きの途中で先頭から読み直したら、続きの結果を捨てる`() {
        val vm = opened()
        repository.setups.last().complete(setup())
        repository.complete(full("a"))
        vm.loadMore()
        val stale = repository.pages.last()

        vm.refresh()
        vm.loadMore()
        repository.setups.last().complete(setup())
        repository.complete(page("c"))
        stale.result.complete(page("b"))

        assertEquals(listOf("c"), vm.ids())
        assertEquals(ForYouLoading.NONE, vm.state.value.loading)
    }

    @Test
    fun `一覧を置き換えたら番号が進み、覚えた位置は使わない`() {
        val vm = opened()
        repository.setups.last().complete(setup())
        repository.complete(page("a"))
        val first = vm.state.value.listNumber
        vm.savePosition(first, ForYouListPosition(3, 40))
        assertEquals(ForYouListPosition(3, 40), vm.positionOf(first))

        vm.refresh()
        repository.setups.last().complete(setup())
        repository.complete(page("b"))
        val second = vm.state.value.listNumber
        vm.savePosition(first, ForYouListPosition(9, 9))

        assertTrue(second > first)
        assertEquals(ForYouListPosition(), vm.positionOf(second))
    }

    // ── 続き（要件 5）──

    @Test
    fun `続きの失敗は投稿を残して自動では読み直さず、再試行は同じ位置から読む`() {
        val vm = opened()
        repository.setups.last().complete(setup())
        repository.complete(full("a"))
        vm.loadMore()
        repository.complete(err)

        assertEquals(20, vm.ids().size)
        assertEquals(AppError.PermissionDenied, vm.state.value.error?.error)
        assertFalse(vm.state.value.ended)
        assertEquals(listOf(ForYouViewModel.CONTEXT_LOAD_MORE), contexts())
        val failed = repository.pages.last()
        vm.onHomePaused()
        vm.onHomeResumed()
        assertSame(failed, repository.pages.last())

        vm.loadMore()
        assertNull(vm.state.value.error, "読み始めたら前の失敗を消す")
        assertSame(failed.after, repository.pages.last().after)
        repository.complete(page("b"))
        assertEquals(List(20) { "a$it" } + "b", vm.ids())
        assertTrue(vm.state.value.ended)
    }

    @Test
    fun `続きを二重に読まず、続きが無ければ読まない`() {
        val vm = opened()
        vm.loadMore()
        assertEquals(0, repository.pages.size)
        repository.setups.last().complete(setup())
        repository.complete(full("a"))
        vm.loadMore()
        vm.loadMore()
        assertEquals(2, repository.pages.size)
        repository.complete(page("b"))
        vm.loadMore()
        assertEquals(2, repository.pages.size)
    }

    @Test
    fun `4ページ続けて空なら、0件とは言わずに続きを読む`() {
        val vm = opened()
        repository.setups.last().complete(setup())
        repeat(4) { repository.complete(page(more = true)) }

        assertEquals(FeedContent.LOADING, vm.content())
        assertEquals(5, repository.pages.size, "見えているので、続きを読み始めている")
        assertEquals(ParamValue.L(0), eventsNamed("for_you_feed_loaded").single()["post_count"])

        repository.complete(page())
        assertEquals(FeedContent.EMPTY, vm.content())
        assertEquals(1, eventsNamed("for_you_feed_loaded").size)
    }

    @Test
    fun `一部の失敗のまま4ページの上限で止まり、続きも0件で終わったら、全面の失敗にする`() {
        online.value = false
        val vm = opened()
        repository.setups.last().complete(setup(tags = err))
        repeat(4) { repository.complete(page(more = true)) }
        assertEquals(FeedContent.LOADING, vm.content())
        repository.complete(page())

        assertEquals(FeedContent.OFFLINE, vm.content())
        assertEquals(AppError.PermissionDenied, vm.state.value.toFeedUiState().error)
    }

    // ── 0 件・失敗（要件 6）──

    @Test
    fun `フォローもタグも無ければ、投稿を読まずに0件にして、フォローが無いと分かるようにする`() {
        val vm = opened()
        repository.setups.last().complete(setup(followees = AppResult.Ok(emptyList())))

        assertEquals(FeedContent.EMPTY, vm.content())
        assertFalse(vm.state.value.followsAny)
        assertEquals(0, repository.pages.size)
        assertEquals(ParamValue.S("none"), eventsNamed("for_you_feed_loaded").single()["tag_source"])
    }

    @Test
    fun `フォロー中の人かタグがあって0件なら、そう分かるようにし、補いのタグは数えない`() {
        val none = AppResult.Ok(emptyList<Uid>())
        val inferred = AppResult.Ok(ForYouTags(listOf("空"), ForYouTagSource.INFERRED))
        listOf(setup() to true, setup(none, oneTag) to true, setup(none, inferred) to false).forEach { (setup, followsAny) ->
            val vm = opened()
            repository.setups.last().complete(setup)
            repository.complete(page())
            assertEquals(FeedContent.EMPTY, vm.content())
            assertEquals(followsAny, vm.state.value.followsAny)
        }
    }

    @Test
    fun `フォロー中の人を読めなければ全面の失敗にして、読み終えた計測を送らない`() {
        val vm = opened()
        repository.setups.last().complete(setup(followees = err))

        assertEquals(FeedContent.ERROR, vm.content())
        assertEquals(0, repository.pages.size)
        assertEquals(listOf(ForYouViewModel.CONTEXT_FOLLOWEES), contexts())
        assertEquals(emptyList(), eventsNamed("for_you_feed_loaded"))

        vm.refresh()
        assertEquals(FeedContent.LOADING, vm.content())
        repository.setups.last().complete(setup())
        repository.complete(page("a"))
        assertEquals(FeedContent.LIST, vm.content())
    }

    @Test
    fun `自分の文書とフォロー中の人が両方読めなければ、記録は1つずつの2つ`() {
        opened()
        repository.setups.last().complete(setup(followees = err, tags = err, blocked = err))
        assertEquals(listOf(ForYouViewModel.CONTEXT_VIEWER, ForYouViewModel.CONTEXT_FOLLOWEES), contexts())
    }

    @Test
    fun `投稿の問い合わせが全部失敗したら、全面の失敗`() {
        val vm = opened()
        repository.setups.last().complete(setup(tags = oneTag))
        repository.complete(err, AppResult.Err(AppError.Network))

        assertEquals(FeedContent.ERROR, vm.content())
        assertEquals(listOf(ForYouViewModel.CONTEXT_REFRESH, ForYouViewModel.CONTEXT_REFRESH), contexts())
        assertEquals(emptyList(), eventsNamed("for_you_feed_loaded"))
    }

    @Test
    fun `一部だけ失敗したら、読めた投稿を出して知らせ、再試行で消える`() {
        val vm = opened()
        repository.setups.last().complete(setup(tags = oneTag))
        repository.complete(page("a"), err)

        assertEquals(listOf("a"), vm.ids())
        assertTrue(showsPartialFailure(vm.state.value))
        assertEquals(1, eventsNamed("for_you_feed_loaded").size)

        vm.refresh()
        assertTrue(showsPartialFailure(vm.state.value), "結果が出るまでは残す")
        repository.setups.last().complete(setup(tags = oneTag))
        repository.complete(page("a"), page("b"))
        assertFalse(showsPartialFailure(vm.state.value))
    }

    @Test
    fun `補いのタグを読めなければ、タグなしで続けて一部の失敗にする`() {
        val vm = opened()
        repository.setups.last().complete(setup(tags = err))
        repository.complete(page("a"))

        assertTrue(showsPartialFailure(vm.state.value))
        assertEquals(listOf(ForYouViewModel.CONTEXT_INFERRED_TAGS), contexts())
        val sent = eventsNamed("for_you_feed_loaded").single()
        assertEquals(ParamValue.L(0), sent["tag_count"])
        assertEquals(ParamValue.S("none"), sent["tag_source"])
    }

    @Test
    fun `一部の失敗のまま0件で読み終えたら、0件でなく全面の失敗`() {
        val vm = opened()
        repository.setups.last().complete(setup(tags = err))
        repository.complete(page())

        assertEquals(FeedContent.ERROR, vm.content())
        assertEquals(emptyList(), eventsNamed("for_you_feed_loaded"))
    }

    @Test
    fun `投稿が出ているときの読み直しが失敗したら、前の投稿を残さない`() {
        val vm = opened()
        repository.setups.last().complete(setup())
        repository.complete(page("a"))
        online.value = false
        vm.refresh()
        repository.setups.last().complete(setup(followees = AppResult.Err(AppError.Network)))

        assertEquals(emptyList(), vm.ids())
        assertEquals(FeedContent.OFFLINE, vm.content())
        vm.loadMore()
        assertEquals(1, repository.pages.size, "全面の失敗の後は、続きを読まない")
    }

    // ── ブロック（要件 7）──

    @Test
    fun `ブロックの一覧を一度も読めていなければ出さず、前に読めていればその一覧と後のブロックで続ける`() {
        val vm = opened()
        repository.setups.last().complete(setup(blocked = err, tags = err))
        assertEquals(FeedContent.ERROR, vm.content())
        assertEquals(0, repository.pages.size)

        vm.refresh()
        repository.setups.last().complete(setup(blocked = AppResult.Ok(setOf(Uid("bad")))))
        repository.complete(page("a"))
        blockedUsers.notify(Uid("worse"))
        vm.refresh()
        repository.setups.last().complete(setup(blocked = err, tags = err))
        val at = Instant.ofEpochSecond(10)
        val mixed = listOf(post("x", "bad"), post("y", "worse"), post("z", "alice")).map { ForYouPost(it, at) }
        repository.complete(AppResult.Ok(ForYouPage(mixed, next = null, exhausted = true)))

        assertEquals(listOf("z"), vm.ids())
        assertTrue(showsPartialFailure(vm.state.value))
    }

    @Test
    fun `ブロックすると読み直さずに消え、続きにも出ない`() {
        val vm = opened()
        repository.setups.last().complete(setup())
        repository.complete(full("a", author = "bad"))
        // 最後の 1 件まで消えたので、続きを読み始める
        blockedUsers.notify(Uid("bad"))
        assertEquals(emptyList(), vm.ids())
        assertEquals(FeedContent.LOADING, vm.content())
        assertEquals(1, repository.setups.size)
        assertEquals(2, repository.pages.size)

        repository.complete(page("b", author = "bad", more = true))
        repository.complete(page("c"))
        assertEquals(listOf("c"), vm.ids())
    }

    @Test
    fun `先頭の読み込みの途中でブロックした人は、読み終えた一覧にも出ない`() {
        // 一覧を読んでいる間と、投稿を読んでいる間の 2 つの時
        val before = opened()
        blockedUsers.notify(Uid("bad"))
        repository.setups.last().complete(setup())
        repository.complete(page("a", author = "bad"))
        assertEquals(emptyList(), before.ids())

        val during = opened()
        repository.setups.last().complete(setup())
        blockedUsers.notify(Uid("bad"))
        repository.complete(page("b", author = "bad"))
        assertEquals(emptyList(), during.ids())
    }

    @Test
    fun `1ページ目が届いた後、次のページを待つ間にブロックした人も出ない`() {
        val vm = opened()
        repository.setups.last().complete(setup())
        repository.complete(page("a", author = "bad", more = true))
        blockedUsers.notify(Uid("bad"))
        repository.complete(page("b"))
        assertEquals(listOf("b"), vm.ids())
    }

    @Test
    fun `ブロックを解除した人は、次の先頭からの読み込みで戻る`() {
        val vm = opened()
        repository.setups.last().complete(setup())
        repository.complete(page("a", "b"))
        blockedUsers.notify(Uid("alice"))
        assertEquals(FeedContent.EMPTY, vm.content())

        vm.refresh()
        repository.setups.last().complete(setup())
        repository.complete(page("a", "b"))
        assertEquals(listOf("a", "b"), vm.ids())
    }

    @Test
    fun `一部の失敗で出ていた最後の1件が消えたら、全面の失敗にする`() {
        val vm = opened()
        repository.setups.last().complete(setup(tags = err))
        repository.complete(page("a"))
        deletedPosts.notify(PostId("a"))
        assertEquals(FeedContent.ERROR, vm.content())
    }

    // ── 削除・いいね・通報（要件 4.9・8）──

    @Test
    fun `自分が消した投稿は、表示中からも、読み込みの途中の結果からも除く`() {
        val vm = opened()
        repository.setups.last().complete(setup())
        repository.complete(full("a"))
        deletedPosts.notify(PostId("a0"))
        assertFalse("a0" in vm.ids())

        vm.loadMore()
        deletedPosts.notify(PostId("b"))
        repository.complete(page("b", "c"))
        assertEquals("c", vm.ids().last())
        assertFalse("b" in vm.ids())

        vm.refresh()
        repository.setups.last().complete(setup())
        repository.complete(page("a0", "a1"))
        assertEquals(listOf("a1"), vm.ids())
    }

    @Test
    fun `いいねは「すべて」と同じ置き場を使い、自分の投稿には通報とブロックを出さない`() {
        val vm = opened()
        vm.toggleLike(post("a", "alice"))
        assertEquals(listOf(PostId("a") to 0L), likes.toggleCalls)
        assertSame(likes.liked, vm.liked)
        assertSame(likes.countOverrides, vm.likeCountOverrides)
        assertEquals(emptySet(), vm.moderation.actionsFor(post("mine", "me")))
        assertEquals(setOf(ModerationAction.REPORT, ModerationAction.BLOCK), vm.moderation.actionsFor(post("a", "alice")))
    }

    // ── ログアウト（要件 9.15）──

    @Test
    fun `ログアウトすると全部を捨て、後から届いた結果も出さず、次の人は「すべて」から始まる`() {
        val vm = opened()
        repository.setups.last().complete(setup(blocked = AppResult.Ok(setOf(Uid("bad")))))
        val late = repository.pages.last()
        session.value = SessionState.SignedOut
        late.result.complete(page("a"))

        assertEquals(ForYouUiState(), vm.state.value)
        assertEquals(HomeFeedSegment.ALL, vm.selected.value)
        assertEquals(1, eventsNamed("home_feed_segment_changed").size, "戻したことは計測に送らない")

        session.value = signedIn("other")
        assertEquals(1, repository.setups.size)
        vm.onSegmentPressed(HomeFeedSegment.FOR_YOU)
        assertEquals(listOf(Uid("me"), Uid("other")), repository.viewers)
        // 前の人のブロックの一覧は使い回さない
        repository.setups.last().complete(setup(blocked = err, tags = err))
        assertEquals(FeedContent.ERROR, vm.content())
    }

    /** 呼ばれた順に待ちを足し、テストが結果を渡すまで待つ偽物。 */
    private class FakeForYouRepository : ForYouRepository {
        class PageCall(val stream: ForYouStream, val after: RawCursor?, val result: CompletableDeferred<AppResult<ForYouPage>>)

        val viewers = mutableListOf<Uid>()
        val setups = mutableListOf<CompletableDeferred<ForYouSetup>>()
        val pages = mutableListOf<PageCall>()

        override suspend fun prepare(me: Uid): ForYouSetup {
            viewers += me
            return CompletableDeferred<ForYouSetup>().also { setups += it }.await()
        }

        override suspend fun page(stream: ForYouStream, after: RawCursor?): AppResult<ForYouPage> =
            PageCall(stream, after, CompletableDeferred()).also { pages += it }.result.await()

        /** 待っている最後の [results] の数だけの読み取りに、始めた順で結果を渡す。 */
        fun complete(vararg results: AppResult<ForYouPage>) {
            pages.takeLast(results.size).zip(results).forEach { (call, result) -> check(call.result.complete(result)) { "もう結果を渡した読み取り" } }
        }
    }
}
