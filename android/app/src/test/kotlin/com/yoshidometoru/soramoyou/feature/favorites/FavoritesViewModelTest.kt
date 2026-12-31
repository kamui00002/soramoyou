// ⭐️ お気に入りの一覧の状態の単体テスト（android-favorites 要件 3〜8・9.8）
package com.yoshidometoru.soramoyou.feature.favorites

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.remote.read.RawCursor
import com.yoshidometoru.soramoyou.data.repository.BlockedUsers
import com.yoshidometoru.soramoyou.data.repository.DefaultFavoriteStateStore
import com.yoshidometoru.soramoyou.data.repository.DeletedPosts
import com.yoshidometoru.soramoyou.data.repository.FavoritePostRead
import com.yoshidometoru.soramoyou.data.repository.FavoritesPage
import com.yoshidometoru.soramoyou.feature.RecordingFeatureAnalytics
import com.yoshidometoru.soramoyou.feature.feed.FakeBlockListRepository
import com.yoshidometoru.soramoyou.feature.feed.cursor
import com.yoshidometoru.soramoyou.feature.feed.post
import com.yoshidometoru.soramoyou.feature.immediateScope
import com.yoshidometoru.soramoyou.platform.EventName
import com.yoshidometoru.soramoyou.platform.ParamValue
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch

/**
 * 状態の置き場は本物を使い、読み書きは、テストが結果を渡すまで待つ偽物にする。
 * 投稿の ID は「投稿者-番号」の形で、投稿者は ID から決まる。
 */
class FavoritesViewModelTest {

    private var signedIn: Uid? = Uid("me")
    private val repository = FakeFavoriteRepository()
    private val blockList = FakeBlockListRepository()
    private val analytics = RecordingFeatureAnalytics()
    private val online = MutableStateFlow(true)
    private val blockedUsers = BlockedUsers()
    private val deletedPosts = DeletedPosts()
    private val presses = immediateScope()
    private val store = DefaultFavoriteStateStore(repository, analytics, { signedIn }, FakeSessionManager())

    private fun viewModel() = FavoritesViewModel(
        store, repository, blockList, analytics, online, { signedIn }, blockedUsers, deletedPosts.events, immediateScope(),
    )

    // ── 偽物の返事 ──

    private val gone = FavoritePostRead.Unavailable(author = null)
    private val lost = FavoritePostRead.Failed(AppError.Network)
    private val failed = AppResult.Err(AppError.Network)

    /** 待っている最後のページに返す。[more] は続きがあるか。 */
    private fun answerPage(vararg ids: String, more: Boolean = false, broken: Int = 0, next: RawCursor? = cursor("next")) {
        repository.pages.last().answer.complete(AppResult.Ok(FavoritesPage(ids.map(::PostId), broken, next, reachedEnd = !more)))
    }

    private fun failPage() = repository.pages.last().answer.complete(failed)

    /** 待っている投稿の読み取りに、無くなるまで返す。[special] に無い投稿は読めたことにする。 */
    private fun answerPosts(vararg special: Pair<String, FavoritePostRead>) {
        val results = special.toMap()
        while (true) {
            val call = repository.postReads.firstOrNull { !it.answer.isCompleted } ?: return
            call.answer.complete(call.request.map { results[it.value] ?: FavoritePostRead.Shown(post(it.value, it.value.substringBefore('-'))) })
        }
    }

    /** 先頭の [ids] を読み終えた一覧。 */
    private fun loaded(vararg ids: String, more: Boolean = false, next: RawCursor? = cursor("next")): FavoritesViewModel {
        val vm = viewModel()
        answerPage(*ids, more = more, next = next)
        answerPosts()
        return vm
    }

    /** 別の画面で 🔖 を押したところ（まだ通信中）。 */
    private fun press(id: String) {
        presses.launch { store.toggle(PostId(id)) }
    }

    private fun finishPress(result: AppResult<Unit> = AppResult.Ok(Unit)) = repository.writes.last().answer.complete(result)

    private fun FavoritesViewModel.ids() = state.value.visible.map { it.postId.value }
    private fun FavoritesViewModel.content() = favoritesContentOf(state.value)

    /** 末尾が見えているときに、自動で続きを読むか。 */
    private fun FavoritesViewModel.readsOnAtEnd() =
        state.value.visible.size.let { shouldLoadMoreAtEnd(state.value, lastVisibleIndex = it, totalItemsCount = it + 1) }

    private fun viewed(count: Long, unavailable: Long = 0, stalled: Boolean = false) = EventName.FAVORITES_VIEWED to mapOf(
        "count" to ParamValue.L(count),
        "unavailable_count" to ParamValue.L(unavailable),
        "stalled_with_more" to ParamValue.B(stalled),
    )

    private fun numbered(prefix: String, count: Int) = Array(count) { "$prefix-$it" }

    private fun requestedPosts() = repository.postReads.flatMap { call -> call.request.map { it.value } }

    // ── 先頭（要件 3.5・3.9・3.11・3.12・3.15・4.10・8.14・8.15）──

    @Test
    fun `開くと先頭を読み、届くまで読み込み中、届いた順に出して1回計測する`() {
        val vm = viewModel()
        assertEquals(listOf<RawCursor?>(null), repository.pages.map { it.request })
        assertEquals(FavoritesContent.LOADING, vm.content())

        answerPage("a-1", "b-1", "a-2")
        assertEquals(FavoritesContent.LOADING, vm.content(), "投稿がまだ届いていない")
        answerPosts("b-1" to gone)

        assertEquals(listOf("a-1", "a-2"), vm.ids())
        assertEquals(FavoritesContent.GRID, vm.content())
        assertEquals(1, vm.state.value.unavailableCount)
        assertFalse(vm.state.value.isRefreshing)
        assertEquals(listOf(viewed(count = 2, unavailable = 1)), analytics.events)
        assertEquals(emptyList(), analytics.errors, "表示できない投稿は記録しない")
    }

    @Test
    fun `1件も無ければ0件の表示、飛ばした文書だけなら表示できる空が無い表示になる`() {
        val vm = loaded()
        assertEquals(FavoritesContent.EMPTY, vm.content())

        vm.refresh()
        answerPage(broken = 1)
        assertEquals(FavoritesContent.NONE_HIDDEN, vm.content())
    }

    @Test
    fun `投稿は10件ずつ読み、30件届いて1件表示できなくても続きがある`() {
        val vm = viewModel()
        answerPage(*numbered("a", 30), more = true)
        assertEquals(listOf(10), repository.postReads.map { it.request.size })
        answerPosts("a-29" to gone)

        assertEquals(listOf(10, 10, 10), repository.postReads.map { it.request.size })
        assertEquals(29, vm.state.value.visible.size)
        assertTrue(vm.state.value.hasMore)
        assertTrue(vm.readsOnAtEnd())
        assertEquals(1, repository.pages.size, "見える空があれば、そこで止まる")
    }

    @Test
    fun `先頭の読み込みの失敗は、0件とせずに失敗かオフラインで出し、計測しない`() {
        val vm = viewModel()
        failPage()
        assertEquals(FavoritesContent.ERROR, vm.content())
        assertEquals(listOf<Pair<AppError, String>>(AppError.Network to "FavoritesViewModel.refresh"), analytics.errors)
        vm.loadMore()
        assertEquals(1, repository.pages.size, "先頭を読めていないので、続きは読まない")

        online.value = false
        vm.refresh()
        assertEquals(FavoritesContent.LOADING, vm.content())
        failPage()
        assertEquals(FavoritesContent.OFFLINE, vm.content())

        // 見える空が 1 件も無いまま、投稿の読み取りで一時的な失敗に当たったとき
        online.value = true
        vm.refresh()
        answerPage("a-1", "a-2")
        answerPosts("a-1" to gone, "a-2" to lost)
        assertEquals(FavoritesContent.ERROR, vm.content())
        assertEquals(0, vm.state.value.unavailableCount, "新しい結果は捨てる")
        assertEquals(emptyList(), analytics.events)
    }

    // ── 続き（要件 3.7〜3.10・3.17・4.4・4.7〜4.9）──

    @Test
    fun `3ページを、抜けも重なりも無く読む`() {
        val first = cursor("c1")
        val second = cursor("c2")
        val vm = loaded("a-1", "a-2", more = true, next = first)
        vm.loadMore()
        vm.loadMore()
        assertEquals(2, repository.pages.size, "読み込み中は重ねない")
        answerPage("a-2", "a-3", "a-3", more = true, next = second)
        answerPosts()
        vm.loadMore()
        answerPage("a-4")
        answerPosts()

        assertEquals(listOf(null, first, second), repository.pages.map { it.request })
        assertEquals(listOf("a-1", "a-2", "a-3", "a-4"), vm.ids())
        assertEquals(listOf("a-1", "a-2", "a-3", "a-4"), requestedPosts(), "読んだ投稿は読み直さない")
        vm.loadMore()
        assertEquals(3, repository.pages.size, "続きが無い")
        assertEquals(1, analytics.events.size, "続きでは計測しない")
    }

    @Test
    fun `途中で一時的に失敗したら手前までを出し、再試行は失敗した投稿から続ける`() {
        val vm = viewModel()
        answerPage(*numbered("a", 12))
        answerPosts("a-1" to gone, "a-3" to lost)

        assertEquals(listOf("a-0", "a-2"), vm.ids())
        assertEquals(1, vm.state.value.unavailableCount, "失敗した投稿は件数に入れない")
        assertEquals(AppError.Network, vm.state.value.moreError)
        assertFalse(vm.readsOnAtEnd())
        assertEquals("FavoritesViewModel.refresh", analytics.errors.single().second)

        val before = repository.postReads.size
        vm.loadMore()
        assertEquals(AppError.Network, vm.state.value.moreError, "終わるまで印を残す")
        answerPosts()

        assertEquals("a-3", repository.postReads[before].request.first().value)
        assertEquals(1, repository.pages.size, "ページは読み直さない")
        assertEquals(numbered("a", 12).filter { it != "a-1" }, vm.ids())
        assertEquals(1, vm.state.value.unavailableCount)
        assertNull(vm.state.value.moreError)
        assertFalse(vm.state.value.hasMore)
    }

    @Test
    fun `続きのページの失敗は空を残し、もう一度同じ起点から読める`() {
        val first = cursor("c1")
        val vm = loaded("a-1", more = true, next = first)
        vm.loadMore()
        failPage()

        assertEquals(listOf("a-1"), vm.ids())
        assertEquals(AppError.Network, vm.state.value.moreError)
        assertFalse(vm.readsOnAtEnd())
        assertEquals("FavoritesViewModel.loadMore", analytics.errors.single().second)

        vm.loadMore()
        assertEquals(first, repository.pages.last().request)
        answerPage("a-2")
        answerPosts()
        assertEquals(listOf("a-1", "a-2"), vm.ids())
    }

    @Test
    fun `見える空が無いまま続きがあれば5ページまで読んで止まり、押せばまた読む`() {
        val vm = viewModel()
        fun readEmptyPages(prefix: String) = repeat(5) {
            answerPage("$prefix-$it", more = true)
            answerPosts("$prefix-$it" to gone)
        }
        readEmptyPages("x")

        assertEquals(5, repository.pages.size)
        assertEquals(FavoritesContent.NONE_HAS_MORE, vm.content())
        assertTrue(vm.state.value.stalled)
        assertEquals(listOf(viewed(count = 0, unavailable = 5, stalled = true)), analytics.events)

        vm.loadMore()
        assertEquals(FavoritesContent.LOADING, vm.content())
        readEmptyPages("y")
        assertEquals(10, repository.pages.size)
        assertEquals(10, vm.state.value.unavailableCount)

        vm.loadMore()
        answerPage("a-1", more = true)
        answerPosts()
        assertEquals(listOf("a-1"), vm.ids())
        assertFalse(vm.state.value.stalled)
    }

    @Test
    fun `続きを読む間に1件外して1件増えても、止まったとはみなさない`() {
        val vm = loaded("a-1", "a-2", more = true)
        vm.loadMore()
        press("a-1")
        answerPage("a-3", more = true)
        answerPosts()
        assertEquals(listOf("a-2", "a-3"), vm.ids())
        assertFalse(vm.state.value.stalled)
    }

    // ── 更新（要件 3.13・3.14・3.16・3.20）──

    @Test
    fun `更新は届くまで前の空を残して置き換え、新しく保存した空はそのとき足す`() {
        val vm = loaded("a-1", "a-2")
        press("a-3")
        finishPress()
        assertEquals(listOf("a-1", "a-2"), vm.ids(), "保存しただけでは足さない")

        vm.refresh()
        assertEquals(listOf("a-1", "a-2"), vm.ids())
        assertTrue(vm.state.value.isRefreshing)
        answerPage("a-3", "a-1")
        answerPosts()
        assertEquals(listOf("a-3", "a-1"), vm.ids())
        assertEquals(2, analytics.events.count { it.first == EventName.FAVORITES_VIEWED })
    }

    @Test
    fun `更新に失敗したら、前の空と続きの位置を残して知らせる`() {
        val first = cursor("c1")
        val vm = loaded("a-1", more = true, next = first)
        vm.refresh()
        failPage()

        assertEquals(listOf("a-1"), vm.ids())
        assertEquals(AppError.Network, vm.state.value.notice)
        assertNull(vm.state.value.error)
        assertEquals(1, analytics.events.size, "失敗では計測しない")
        vm.dismissNotice()
        assertNull(vm.state.value.notice)

        vm.loadMore()
        assertEquals(first, repository.pages.last().request)
    }

    @Test
    fun `更新で1件でも出せたら置き換え、途中の失敗は末尾の失敗にする`() {
        val vm = loaded("a-1")
        vm.refresh()
        answerPage("a-2", "a-3")
        answerPosts("a-3" to lost)
        assertEquals(listOf("a-2"), vm.ids())
        assertEquals(AppError.Network, vm.state.value.moreError)
        assertNull(vm.state.value.notice)
        assertEquals(2, analytics.events.size)
    }

    @Test
    fun `続きの失敗の後に更新も失敗したら、自動で続きを読まない（再試行の途中の更新でも同じ）`() {
        for (whileRetrying in listOf(false, true)) {
            val vm = loaded("a-1", more = true)
            vm.loadMore()
            failPage()
            if (whileRetrying) vm.loadMore()

            vm.refresh()
            assertFalse(vm.state.value.isLoadingMore, "捨てた読み込みの印が残らない")
            failPage()
            assertEquals(AppError.Network, vm.state.value.moreError, "再試行の途中: $whileRetrying")
            assertFalse(vm.readsOnAtEnd())
        }
    }

    @Test
    fun `続きを読み込むの表示中に更新が失敗しても、自動で続きを読まない`() {
        val vm = loaded("a-1", more = true)
        vm.loadMore()
        repeat(5) {
            answerPage("x-$it", more = true)
            answerPosts("x-$it" to gone)
        }
        assertTrue(vm.state.value.stalled)
        vm.refresh()
        failPage()
        assertTrue(vm.state.value.stalled)
        assertFalse(vm.readsOnAtEnd())
    }

    @Test
    fun `更新の前に始めた読み込みの結果は、先頭も続きも捨てる`() {
        val vm = loaded("a-1", more = true)
        vm.loadMore()
        val oldMore = repository.pages.last()
        vm.refresh()
        val oldHead = repository.pages.last()
        vm.refresh()

        oldMore.answer.complete(AppResult.Ok(FavoritesPage(listOf(PostId("old-1")), 0, null, reachedEnd = true)))
        oldHead.answer.complete(failed)
        assertEquals(listOf("a-1"), vm.ids())
        assertTrue(vm.state.value.isRefreshing)
        assertNull(vm.state.value.notice)

        answerPage("a-2")
        answerPosts()
        assertEquals(listOf("a-2"), vm.ids())
        assertFalse("old-1" in requestedPosts())
        assertEquals(emptyList(), analytics.errors)
    }

    @Test
    fun `前に外した空をiPhoneで保存し直していたら、更新で出る`() {
        val vm = loaded("a-1", "a-2")
        press("a-1")
        finishPress()
        assertEquals(listOf("a-2"), vm.ids())

        vm.refresh()
        answerPage("a-1", "a-2")
        answerPosts()
        assertEquals(listOf("a-1", "a-2"), vm.ids())
    }

    // ── ブロック（要件 5）──

    @Test
    fun `ブロックの一覧を一度も読めていなければ、空を読まずに失敗にし、重ねて記録しない`() {
        blockList.result = failed
        val vm = viewModel()
        assertEquals(0, repository.pages.size)
        assertEquals(FavoritesContent.ERROR, vm.content())
        assertEquals(emptyList(), analytics.errors)
        assertEquals(1, repository.settings.size, "見せる設定は、一覧と別に読む")

        blockList.result = AppResult.Ok(setOf(Uid("bob")))
        vm.refresh()
        answerPage("a-1", "bob-1")
        answerPosts("bob-1" to FavoritePostRead.Unavailable(Uid("bob")))
        assertEquals(listOf("a-1"), vm.ids())
        assertEquals(0, vm.state.value.unavailableCount)
    }

    @Test
    fun `ブロックの一覧を読めなくても、前に読めていれば、その後にブロックした人を足して続ける`() {
        blockList.result = AppResult.Ok(setOf(Uid("bob")))
        val vm = loaded("a-1", "bob-1", "carol-1")
        assertEquals(listOf("a-1", "carol-1"), vm.ids())
        blockedUsers.notify(Uid("carol"))
        assertEquals(listOf("a-1"), vm.ids())

        blockList.result = failed
        vm.refresh()
        answerPage("bob-2", "carol-2", "a-2")
        answerPosts()
        assertEquals(listOf("a-2"), vm.ids())
    }

    @Test
    fun `読み直しの途中でブロックした人は、古い一覧が届いても出さず、続きにも出さない`() {
        val vm = loaded("a-1", "bob-1", more = true)
        blockList.holds = true
        vm.refresh()
        blockedUsers.notify(Uid("bob"))
        blockList.completeLast(AppResult.Ok(emptySet()))
        answerPage("a-1", "bob-1", more = true)
        answerPosts()
        assertEquals(listOf("a-1"), vm.ids())

        vm.loadMore()
        answerPage("bob-2", "a-2")
        answerPosts()
        assertEquals(listOf("a-1", "a-2"), vm.ids())
    }

    @Test
    fun `ブロックした人の空だけなら理由を言わずに出し、ブロックを解いて読み直すと戻る`() {
        blockList.result = AppResult.Ok(setOf(Uid("bob")))
        val vm = loaded("bob-1")
        assertEquals(FavoritesContent.NONE_HIDDEN, vm.content())
        assertEquals(0, vm.state.value.unavailableCount)

        blockList.result = AppResult.Ok(emptySet())
        vm.refresh()
        answerPage("bob-1")
        answerPosts()
        assertEquals(listOf("bob-1"), vm.ids())
        assertEquals(0, repository.writes.size, "お気に入りの文書は消さない")
    }

    @Test
    fun `更新を2回続けたとき、前の更新のブロックの一覧と見せる設定は入らない`() {
        val vm = loaded("a-1", "bob-1")
        blockList.holds = true
        vm.refresh()
        vm.refresh()
        val (oldSetting, newSetting) = repository.settings.takeLast(2)
        val (oldBlocks, newBlocks) = blockList.pending

        newBlocks.complete(AppResult.Ok(emptySet()))
        newSetting.answer.complete(AppResult.Ok(false))
        oldBlocks.complete(AppResult.Ok(setOf(Uid("bob"))))
        oldSetting.answer.complete(AppResult.Ok(true))
        answerPage("a-1", "bob-1")
        answerPosts()

        assertEquals(listOf("a-1", "bob-1"), vm.ids())
        assertEquals(FollowerVisibility.OFF, vm.state.value.visibility)
    }

    // ── 開いている間に外す・消す（要件 3.18・3.19・3.21・3.24・4.12）──

    @Test
    fun `外した空をすぐに除き、解除に失敗したら元の位置へ戻す`() {
        val vm = loaded("a-1", "a-2", "a-3")
        press("a-2")
        assertEquals(listOf("a-1", "a-3"), vm.ids())
        finishPress(failed)
        assertEquals(listOf("a-1", "a-2", "a-3"), vm.ids())
        assertEquals(1, repository.pages.size, "読み直さない")
    }

    @Test
    fun `全部外して続きも無ければ、0件の表示になる`() {
        val vm = loaded("a-1")
        press("a-1")
        finishPress()
        assertEquals(FavoritesContent.EMPTY, vm.content())
        assertEquals(1, repository.pages.size)
    }

    @Test
    fun `自分が消した空はすぐに除き、表示できない空に数える`() {
        val vm = loaded("me-1", "a-1")
        deletedPosts.notify(PostId("me-1"))
        assertEquals(listOf("a-1"), vm.ids())
        assertEquals(1, vm.state.value.unavailableCount)

        // 読み込みの途中で消した空も出さない
        vm.refresh()
        answerPage("me-2", "a-1")
        deletedPosts.notify(PostId("me-2"))
        answerPosts()
        assertEquals(listOf("a-1"), vm.ids())
        assertEquals(1, vm.state.value.unavailableCount)
        assertEquals(0, repository.writes.size)
    }

    @Test
    fun `外す・消す・ブロックで見える空が無くなり、続きがあれば読む`() {
        val events = listOf<() -> Unit>(
            { press("me-1") },
            { deletedPosts.notify(PostId("me-1")) },
            { blockedUsers.notify(Uid("me")) },
        )
        for (event in events) {
            val vm = loaded("me-1", more = true)
            val before = repository.pages.size
            event()
            assertEquals(before + 1, repository.pages.size)
            assertEquals(FavoritesContent.LOADING, vm.content())
            answerPage("a-9")
            answerPosts()
            assertEquals(listOf("a-9"), vm.ids())
            // 次の出来事のために、押した分を元へ戻しておく
            if (repository.writes.any { !it.answer.isCompleted }) finishPress(failed)
        }
    }

    @Test
    fun `見える空が無くなっても、続きの失敗の表示中は読まず、続きを読み込むの表示中なら1回読む`() {
        val failedMore = loaded("a-1", more = true)
        failedMore.loadMore()
        failPage()
        press("a-1")
        finishPress()
        assertEquals(2, repository.pages.size)
        assertEquals(FavoritesContent.NONE_MORE_FAILED, failedMore.content())

        repository.pages.clear()
        val stalled = loaded("b-1", more = true)
        stalled.loadMore()
        repeat(5) {
            answerPage("x-$it", more = true)
            answerPosts("x-$it" to gone)
        }
        assertEquals(6, repository.pages.size)
        press("b-1")
        assertEquals(7, repository.pages.size)
    }

    @Test
    fun `全面の失敗の後に空が戻ったら格子に戻り、もう一度0件になったら続きを読む`() {
        val vm = loaded("a-1", more = true)
        vm.refresh()
        press("a-1")
        failPage()
        assertEquals(FavoritesContent.ERROR, vm.content())
        assertEquals(2, repository.pages.size, "失敗の表示中は読まない")

        finishPress(failed)
        assertEquals(listOf("a-1"), vm.ids())
        assertEquals(FavoritesContent.GRID, vm.content())

        press("a-1")
        assertEquals(3, repository.pages.size)
        assertEquals(FavoritesContent.LOADING, vm.content())
    }

    // ── 見せる設定（要件 6）──

    @Test
    fun `見せる設定は読むたびに入れ替え、読み直している間は前の値を保ち、読めなければ記録する`() {
        val vm = loaded("a-1")
        assertEquals(FollowerVisibility.UNKNOWN_YET, vm.state.value.visibility)
        val steps = listOf(
            AppResult.Ok(true) to FollowerVisibility.ON,
            failed to FollowerVisibility.FAILED,
            AppResult.Ok(false) to FollowerVisibility.OFF,
        )
        for ((result, expected) in steps) {
            repository.settings.last().answer.complete(result)
            assertEquals(expected, vm.state.value.visibility)
            vm.refresh()
            assertEquals(expected, vm.state.value.visibility, "読み直している間")
        }
        assertEquals(listOf<Pair<AppError, String>>(AppError.Network to "FavoritesViewModel.visibility"), analytics.errors)
    }

    @Test
    fun `見せる設定と一覧は、もう一方を待たず、失敗にも引きずられない`() {
        val vm = viewModel()
        repository.settings.last().answer.complete(AppResult.Ok(true))
        assertEquals(FollowerVisibility.ON, vm.state.value.visibility)
        assertEquals(FavoritesContent.LOADING, vm.content())
        failPage()
        assertEquals(FollowerVisibility.ON, vm.state.value.visibility)

        vm.refresh()
        repository.settings.last().answer.complete(failed)
        answerPage("a-1")
        answerPosts()
        assertEquals(listOf("a-1"), vm.ids())
        assertEquals(FollowerVisibility.FAILED, vm.state.value.visibility)
    }

    // ── ログアウト（要件 7.10・7.11）──

    @Test
    fun `ログアウトや別の人のログインの後に届いた結果は、出さず、記録も計測もしない`() {
        for (next in listOf(null, Uid("other"))) {
            // stage の結果と見せる設定を待っている間に、人が替わる
            for (stage in listOf("ブロックの一覧", "ページ", "ページの失敗", "投稿")) {
                signedIn = Uid("me")
                blockList.holds = stage == "ブロックの一覧"
                repository.pages.clear()
                val vm = viewModel()
                if (stage == "投稿") answerPage("a-1")
                signedIn = next

                when (stage) {
                    "ブロックの一覧" -> blockList.completeLast(AppResult.Ok(emptySet()))
                    "ページ" -> answerPage("a-1")
                    "ページの失敗" -> failPage()
                    else -> answerPosts()
                }
                answerPosts()
                repository.settings.last().answer.complete(failed)

                assertEquals(emptyList(), vm.ids(), "$stage・次の人: $next")
                assertEquals(FollowerVisibility.UNKNOWN_YET, vm.state.value.visibility)
                if (blockList.holds) assertEquals(0, repository.pages.size, "次の人の一覧を読まない")
            }
        }
        assertEquals(emptyList(), analytics.errors)
        assertEquals(emptyList(), analytics.events)
    }
}
