// ⭐️ ギャラリーの画面の状態の単体テスト（探索の条件・取得とページ・ブロックの除外・ランキングの使い回し・失敗の表示）。
// 期待値は iOS の GalleryViewModelTests・GalleryRankingTests・BlockedAuthorPagingTests から写した（各テストに行番号）
package com.yoshidometoru.soramoyou.feature.gallery

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.model.SkyType
import com.yoshidometoru.soramoyou.contract.model.TimeOfDay
import com.yoshidometoru.soramoyou.contract.model.Visibility
import com.yoshidometoru.soramoyou.data.repository.BlockedUsers
import com.yoshidometoru.soramoyou.data.repository.CreatedPosts
import com.yoshidometoru.soramoyou.data.repository.DeletedPosts
import com.yoshidometoru.soramoyou.data.repository.SessionState
import com.yoshidometoru.soramoyou.feature.RecordingFeatureAnalytics
import com.yoshidometoru.soramoyou.feature.feed.FakeAuthorProfileCache
import com.yoshidometoru.soramoyou.feature.feed.FakeBlockListRepository
import com.yoshidometoru.soramoyou.feature.immediateScope
import com.yoshidometoru.soramoyou.platform.EventName
import com.yoshidometoru.soramoyou.platform.ParamValue
import kotlinx.coroutines.flow.MutableStateFlow
import java.time.Instant
import kotlin.random.Random
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue

/**
 * 偽物の取得は、テストが結果を渡すまで待つ（[FakeGalleryRepository]）。スコープは Unconfined なので、結果を渡すとその場で続きが進む。
 * Compose の画面テストの仕組みは無いので、画面の振る舞いはこの ViewModel と [galleryContentOf] で確かめる。
 */
class GalleryViewModelTest {

    private val repo = FakeGalleryRepository()
    private val blockList = FakeBlockListRepository()
    private val authors = FakeAuthorProfileCache()
    private val analytics = RecordingFeatureAnalytics()
    private val online = MutableStateFlow(true)
    private val session = MutableStateFlow<SessionState>(SessionState.SignedIn(Uid("me"), "me@example.com", isAnonymous = false))
    private val blockedUsers = BlockedUsers()
    private val deleted = DeletedPosts()
    private val created = CreatedPosts()
    private var nowValue: Instant = GALLERY_NOW

    private fun viewModel() = GalleryViewModel(
        repository = repo,
        blockListRepository = blockList,
        authorProfileCache = authors,
        analytics = analytics,
        isOnline = online,
        session = session,
        scope = immediateScope(),
        blockedUsers = blockedUsers.events,
        deletedPosts = deleted.events,
        createdPosts = created.events,
        now = { nowValue },
        random = Random(1),
    )

    /** 作って、最初の（絞り込みなし・新着の）ページに [posts] を渡した ViewModel。 */
    private fun loaded(posts: List<com.yoshidometoru.soramoyou.data.model.PostView> = galleryPosts("a", 3), reachedEnd: Boolean = true): GalleryViewModel {
        val vm = viewModel()
        repo.pages.completeLast(galleryPage(posts, reachedEnd = reachedEnd))
        return vm
    }

    private fun ids(vm: GalleryViewModel): List<String> = vm.state.value.posts.map { it.postId.value }

    private fun events(name: EventName) = analytics.events.filter { it.first == name }.map { it.second }

    // ── 最初の取得（GalleryViewModelTests.swift:31-57）──

    @Test
    fun `作った時点で先頭の新着のページを読み、読み終えたら投稿を出して読み込み中を外す`() {
        val vm = viewModel()
        assertEquals(listOf(FakeGalleryRepository.PageCall(GalleryPageSort.NEWEST, null, null, null)), repo.pageCalls)
        assertTrue(vm.state.value.isRefreshing)
        assertEquals(GalleryContent.LOADING, galleryContentOf(vm.state.value))

        repo.pages.completeLast(galleryPage(galleryPosts("a", 5), reachedEnd = true))

        assertEquals(5, vm.state.value.posts.size)
        assertFalse(vm.state.value.isRefreshing)
        assertEquals(GalleryContent.LIST, galleryContentOf(vm.state.value))
        assertEquals(GallerySortOrder.NEWEST, vm.state.value.selection.sortOrder)
        assertEquals(GalleryLayoutMode.GRID, vm.state.value.layoutMode)
        assertFalse(vm.state.value.isShuffled)
    }

    @Test
    fun `0件で続きなしなら空の表示`() {
        val vm = loaded(emptyList(), reachedEnd = true)

        assertEquals(GalleryContent.EMPTY, galleryContentOf(vm.state.value))
    }

    // ── 続きの取得（:91-124）──

    @Test
    fun `続きは前のページの生の起点から読んで末尾に足す`() {
        val first = galleryCursor("first")
        val vm = viewModel()
        repo.pages.completeLast(galleryPage(galleryPosts("a", 30), next = first))

        vm.loadMore()
        repo.pages.completeLast(galleryPage(galleryPosts("b", 10), reachedEnd = true))

        assertSame(first, repo.pageCalls[1].after)
        assertEquals(40, vm.state.value.posts.size)
        assertFalse(vm.state.value.isLoadingMore)
        assertTrue(vm.state.value.reachedEnd)
    }

    @Test
    fun `続きなしのページの後は読まず、取得中の二重読みもしない`() {
        val vm = loaded(galleryPosts("a", 30), reachedEnd = false)
        vm.loadMore()
        vm.loadMore()
        assertEquals(2, repo.pageCalls.size)

        repo.pages.completeLast(galleryPage(emptyList(), reachedEnd = true))
        vm.loadMore()

        assertEquals(2, repo.pageCalls.size)
        assertEquals(30, vm.state.value.posts.size)
    }

    @Test
    fun `ページの間で順位が動いて同じ投稿が届いても、二重に並べない`() {
        val vm = loaded(galleryPosts("a", 3), reachedEnd = false)

        vm.loadMore()
        repo.pages.completeLast(galleryPage(listOf(galleryPost("a-2", "u-a"), galleryPost("b-0")), reachedEnd = true))

        assertEquals(listOf("a-0", "a-1", "a-2", "b-0"), ids(vm))
    }

    // ── 引っ張って更新（:126-143）──

    @Test
    fun `引っ張って更新は、読み終えるまで今の一覧を残し、先頭から読んで置き換える`() {
        val vm = loaded(galleryPosts("a", 10), reachedEnd = false)

        vm.refresh()
        assertEquals(10, vm.state.value.posts.size)
        assertTrue(vm.state.value.isRefreshing)
        assertNull(repo.pageCalls.last().after)

        repo.pages.completeLast(galleryPage(galleryPosts("c", 15), reachedEnd = true))

        assertEquals(15, vm.state.value.posts.size)
        assertFalse(vm.state.value.isRefreshing)
    }

    // ── 失敗（:145-157）──

    @Test
    fun `先頭からの取得が失敗したら、記録して失敗の表示を出し、古い一覧は残さない`() {
        val vm = loaded(galleryPosts("a", 3), reachedEnd = false)

        vm.refresh()
        repo.pages.completeLast(AppResult.Err(AppError.PermissionDenied))

        assertTrue(vm.state.value.posts.isEmpty())
        assertEquals(AppError.PermissionDenied, vm.state.value.error)
        assertEquals(GalleryContent.ERROR, galleryContentOf(vm.state.value))
        assertEquals(listOf<Pair<AppError, String>>(AppError.PermissionDenied to "GalleryViewModel.fetchPosts"), analytics.errors)
    }

    @Test
    fun `オフラインで失敗したときだけオフラインの表示にする`() {
        online.value = false
        val vm = viewModel()

        repo.pages.completeLast(AppResult.Err(AppError.Network))

        assertTrue(vm.state.value.failedWhileOffline)
        assertEquals(GalleryContent.OFFLINE, galleryContentOf(vm.state.value))
    }

    @Test
    fun `続きの取得が失敗したら一覧を残して末尾に失敗を出し、もう一度呼ぶと再試行する`() {
        val vm = loaded(galleryPosts("a", 30), reachedEnd = false)

        vm.loadMore()
        repo.pages.completeLast(AppResult.Err(AppError.Network))
        assertEquals(30, vm.state.value.posts.size)
        assertEquals(AppError.Network, vm.state.value.error)
        assertEquals(GalleryContent.LIST, galleryContentOf(vm.state.value))
        assertEquals(listOf<Pair<AppError, String>>(AppError.Network to "GalleryViewModel.loadMorePosts"), analytics.errors)

        vm.loadMore()
        repo.pages.completeLast(galleryPage(galleryPosts("b", 2), reachedEnd = true))

        assertEquals(32, vm.state.value.posts.size)
        assertNull(vm.state.value.error)
    }

    // ── 絞り込み（:159-262）──

    @Test
    fun `時間帯で絞り込むと一覧を空にして読み直し、条件を渡して記録する`() {
        val vm = loaded()

        vm.selectTimeOfDay(TimeOfDay.MORNING)

        assertTrue(vm.state.value.posts.isEmpty())
        assertEquals(GalleryContent.LOADING, galleryContentOf(vm.state.value))
        assertEquals(FakeGalleryRepository.PageCall(GalleryPageSort.NEWEST, TimeOfDay.MORNING, null, null), repo.pageCalls.last())
        assertEquals(
            listOf(mapOf("filter_type" to ParamValue.S("time_of_day"), "value" to ParamValue.S("morning"))),
            events(EventName.GALLERY_FILTER_SELECTED),
        )
        repo.pages.completeLast(galleryPage(listOf(galleryPost("m-1")), reachedEnd = true))
        assertEquals(listOf("m-1"), ids(vm))
        assertTrue(vm.state.value.selection.hasActiveFilter)
    }

    @Test
    fun `同じ時間帯をもう一度選ぶと解除して読み直し、clearedを記録する`() {
        val vm = loaded()
        vm.selectTimeOfDay(TimeOfDay.MORNING)
        repo.pages.completeLast(galleryPage(listOf(galleryPost("m-1")), reachedEnd = true))

        vm.selectTimeOfDay(TimeOfDay.MORNING)

        assertNull(vm.state.value.selection.timeOfDay)
        assertEquals(FakeGalleryRepository.PageCall(GalleryPageSort.NEWEST, null, null, null), repo.pageCalls.last())
        assertEquals(ParamValue.S("cleared"), events(EventName.GALLERY_FILTER_SELECTED).last()["value"])
    }

    @Test
    fun `時間帯と空の種類を同時に絞り込むと、両方を渡す`() {
        val vm = loaded()

        vm.selectTimeOfDay(TimeOfDay.MORNING)
        vm.selectSkyType(SkyType.CLEAR)

        assertEquals(FakeGalleryRepository.PageCall(GalleryPageSort.NEWEST, TimeOfDay.MORNING, SkyType.CLEAR, null), repo.pageCalls.last())
        assertEquals(
            mapOf("filter_type" to ParamValue.S("sky_type"), "value" to ParamValue.S("clear")),
            events(EventName.GALLERY_FILTER_SELECTED).last(),
        )
    }

    // ── 並び替え（:264-289）──

    @Test
    fun `人気順を選ぶと人気の形で読み、記録する`() {
        val vm = loaded()

        vm.setSortOrder(GallerySortOrder.POPULAR)

        assertEquals(FakeGalleryRepository.PageCall(GalleryPageSort.POPULAR, null, null, null), repo.pageCalls.last())
        assertEquals(listOf(mapOf("sort" to ParamValue.S("popular"))), events(EventName.GALLERY_SORT_CHANGED))
    }

    @Test
    fun `絞り込み中は人気順を選べず、読まず、記録もしない。絞り込みを外すと選んだ人気順に戻る`() {
        val vm = loaded()
        vm.setSortOrder(GallerySortOrder.POPULAR)
        repo.pages.completeLast(galleryPage(galleryPosts("p", 2), reachedEnd = true))
        vm.selectTimeOfDay(TimeOfDay.MORNING)
        repo.pages.completeLast(galleryPage(galleryPosts("m", 2), reachedEnd = true))
        // 絞り込み中でも、選んでいた人気順は保たれ、読むのは新着
        assertEquals(GallerySortOrder.POPULAR, vm.state.value.selection.sortOrder)
        assertEquals(GalleryPageSort.NEWEST, repo.pageCalls.last().sort)
        val callsBefore = repo.pageCalls.size
        val eventsBefore = analytics.events.size

        vm.setSortOrder(GallerySortOrder.POPULAR)
        vm.setSortOrder(GallerySortOrder.WEEKLY_RANKING)

        assertEquals(callsBefore, repo.pageCalls.size)
        assertEquals(eventsBefore, analytics.events.size)
        assertTrue(repo.rankingCalls.isEmpty())

        vm.selectTimeOfDay(TimeOfDay.MORNING)
        assertEquals(GalleryPageSort.POPULAR, repo.pageCalls.last().sort)
    }

    // ── 色で探す（:291-318）──

    @Test
    fun `色で探すは色の形で一括で読み、続きは読まない`() {
        val vm = loaded()

        vm.selectColor("#0000FF")
        assertEquals(listOf("#0000FF"), repo.colorCalls)
        repo.colors.completeLast(AppResult.Ok(com.yoshidometoru.soramoyou.data.repository.FeedPage(galleryPosts("c", 30), null, 0, true)))

        assertEquals(30, vm.state.value.posts.size)
        assertTrue(vm.state.value.selection.isColorMode)
        assertTrue(vm.state.value.reachedEnd)
        assertEquals(listOf(mapOf("color" to ParamValue.S("#0000FF"))), events(EventName.GALLERY_COLOR_SEARCHED))

        val pageCallsBefore = repo.pageCalls.size
        vm.loadMore()
        assertEquals(30, vm.state.value.posts.size)
        assertEquals(pageCallsBefore, repo.pageCalls.size)
    }

    @Test
    fun `色を選ぶと絞り込みが外れ、同じ色をもう一度選ぶと解除して新着に戻る`() {
        val vm = loaded()
        vm.selectTimeOfDay(TimeOfDay.NIGHT)
        repo.pages.completeLast(galleryPage(galleryPosts("n", 2), reachedEnd = true))

        vm.selectColor("#FF0000")
        assertNull(vm.state.value.selection.timeOfDay)
        repo.colors.completeLast(AppResult.Ok(com.yoshidometoru.soramoyou.data.repository.FeedPage(galleryPosts("c", 2), null, 0, true)))

        vm.selectColor("#FF0000")
        assertEquals(FakeGalleryRepository.PageCall(GalleryPageSort.NEWEST, null, null, null), repo.pageCalls.last())
        assertEquals(ParamValue.S("cleared"), events(EventName.GALLERY_COLOR_SEARCHED).last()["color"])
    }

    @Test
    fun `色で探すが失敗したら、失敗の表示にする`() {
        val vm = loaded()

        vm.selectColor("#0000FF")
        repo.colors.completeLast(AppResult.Err(AppError.Network))

        assertEquals(GalleryContent.ERROR, galleryContentOf(vm.state.value))
        assertEquals(1, analytics.errors.size)
    }

    // ── シャッフル（:320-349）──

    @Test
    fun `シャッフルを入れると、取得済みの投稿を読み直さずに並べ替える。件数は変わらない`() {
        val vm = loaded(galleryPosts("a", 20))
        val before = ids(vm)

        vm.toggleShuffle()

        assertTrue(vm.state.value.isShuffled)
        assertEquals(20, vm.state.value.posts.size)
        assertEquals(before.toSet(), ids(vm).toSet())
        assertNotEquals(before, ids(vm))
        assertEquals(1, repo.pageCalls.size)
        assertEquals(listOf(mapOf("state" to ParamValue.S("on"))), events(EventName.GALLERY_SHUFFLE_TOGGLED))
    }

    @Test
    fun `シャッフルを切ると、元の並びに戻すために読み直す`() {
        val original = galleryPosts("a", 10)
        val vm = loaded(original)
        vm.toggleShuffle()

        vm.toggleShuffle()
        assertEquals(2, repo.pageCalls.size)
        repo.pages.completeLast(galleryPage(original, reachedEnd = true))

        assertFalse(vm.state.value.isShuffled)
        assertEquals(original.map { it.postId.value }, ids(vm))
        assertEquals(ParamValue.S("off"), events(EventName.GALLERY_SHUFFLE_TOGGLED).last()["state"])
    }

    @Test
    fun `シャッフル中に読んだ続きも、読んだ分だけ並べ替えて足す（見た写真は動かさない）`() {
        val first = galleryPosts("a", 5)
        val vm = loaded(first, reachedEnd = false)
        vm.toggleShuffle()
        val shuffledFirst = ids(vm)

        vm.loadMore()
        repo.pages.completeLast(galleryPage(galleryPosts("b", 20), reachedEnd = true))

        assertEquals(shuffledFirst, ids(vm).take(5))
        assertEquals((0 until 20).map { "b-$it" }.toSet(), ids(vm).drop(5).toSet())
    }

    // ── レイアウト（:351-360）──

    @Test
    fun `レイアウトを切り替えても読み直さず、記録する`() {
        val vm = loaded()

        vm.toggleLayoutMode()
        assertEquals(GalleryLayoutMode.MOSAIC, vm.state.value.layoutMode)
        vm.toggleLayoutMode()
        assertEquals(GalleryLayoutMode.GRID, vm.state.value.layoutMode)

        assertEquals(1, repo.pageCalls.size)
        assertEquals(
            listOf(mapOf("mode" to ParamValue.S("mosaic")), mapOf("mode" to ParamValue.S("grid"))),
            events(EventName.GALLERY_LAYOUT_TOGGLED),
        )
    }

    // ── ブロック（BlockedAuthorPagingTests.swift:109-181 ほか）──

    @Test
    fun `ブロック中の人の投稿は除いて出す`() {
        blockList.result = AppResult.Ok(setOf(Uid("bad")))
        val vm = viewModel()

        repo.pages.completeLast(galleryPage(listOf(galleryPost("a", "bad"), galleryPost("b", "ok")), reachedEnd = true))

        assertEquals(listOf("b"), ids(vm))
    }

    @Test
    fun `1ページ目がブロック中の人だけでも、空にせず次のページを読む`() {
        blockList.result = AppResult.Ok(setOf(Uid("bad")))
        val vm = viewModel()

        repo.pages.completeLast(galleryPage((0 until 30).map { galleryPost("x-$it", "bad") }, next = galleryCursor("c1")))
        assertEquals(2, repo.pageCalls.size)
        repo.pages.completeLast(galleryPage(galleryPosts("y", 3, "ok"), reachedEnd = true))

        assertEquals(listOf("y-0", "y-1", "y-2"), ids(vm))
        assertTrue(vm.state.value.reachedEnd)
        assertFalse(vm.state.value.isRefreshing)
    }

    @Test
    fun `続きの途中のページがブロック中の人だけでも、止まらずに次のページまで読む`() {
        blockList.result = AppResult.Ok(setOf(Uid("bad")))
        val vm = viewModel()
        repo.pages.completeLast(galleryPage(galleryPosts("a", 30, "ok"), next = galleryCursor("c1")))

        vm.loadMore()
        repo.pages.completeLast(galleryPage((0 until 30).map { galleryPost("x-$it", "bad") }, next = galleryCursor("c2")))
        repo.pages.completeLast(galleryPage(galleryPosts("y", 3, "ok"), reachedEnd = true))

        assertEquals(33, vm.state.value.posts.size)
        assertTrue(vm.state.value.posts.none { it.userId == Uid("bad") })
        assertTrue(vm.state.value.reachedEnd)
        assertEquals(3, repo.pageCalls.size)
    }

    @Test
    fun `表示が0件のページが続いても、1回の読み込みでは合計3ページまでで止める`() {
        blockList.result = AppResult.Ok(setOf(Uid("bad")))
        val vm = viewModel()
        fun blockedPage(name: String) = galleryPage((0 until 30).map { galleryPost("$name-$it", "bad") }, next = galleryCursor(name))

        repo.pages.completeLast(blockedPage("p1"))
        repo.pages.completeLast(blockedPage("p2"))
        repo.pages.completeLast(blockedPage("p3"))

        assertEquals(3, repo.pageCalls.size)
        assertFalse(vm.state.value.isRefreshing)
        assertFalse(vm.state.value.reachedEnd)
        assertTrue(vm.state.value.posts.isEmpty())
        // 続きがあるので、空の表示ではなく一覧（末尾が見えたら続きを読む）
        assertEquals(GalleryContent.LIST, galleryContentOf(vm.state.value))
    }

    @Test
    fun `ブロックの知らせを受けたら、表示中の一覧から読み直さずに除き、続きのページからも除く`() {
        val vm = loaded(listOf(galleryPost("a", "bad"), galleryPost("b", "ok")), reachedEnd = false)

        blockedUsers.notify(Uid("bad"))
        assertEquals(listOf("b"), ids(vm))

        vm.loadMore()
        repo.pages.completeLast(galleryPage(listOf(galleryPost("c", "bad"), galleryPost("d", "ok")), reachedEnd = true))
        assertEquals(listOf("b", "d"), ids(vm))
        assertEquals(1, blockList.calls)
    }

    @Test
    fun `読み直しの途中に届いたブロックの知らせは、サーバーの一覧に無くても消えない`() {
        val vm = loaded(galleryPosts("a", 2), reachedEnd = true)
        blockList.holds = true

        vm.refresh()
        blockedUsers.notify(Uid("bad"))
        blockList.completeLast(AppResult.Ok(emptySet()))
        repo.pages.completeLast(galleryPage(listOf(galleryPost("x", "bad"), galleryPost("y", "ok")), reachedEnd = true))

        assertEquals(listOf("y"), ids(vm))
    }

    @Test
    fun `ブロック中の一覧が読めないときは、直前の集合をそのまま使う`() {
        blockList.result = AppResult.Ok(setOf(Uid("bad")))
        val vm = loaded(listOf(galleryPost("a", "bad"), galleryPost("b", "ok")))
        blockList.result = AppResult.Err(AppError.Network)

        vm.refresh()
        repo.pages.completeLast(galleryPage(listOf(galleryPost("x", "bad"), galleryPost("y", "ok")), reachedEnd = true))

        assertEquals(listOf("y"), ids(vm))
    }

    // ── ブロック中の一覧をまだ読めていないとき（DailyPickViewModel の blockedLoadedFor と同じ決まり）──

    @Test
    fun `ブロック中の一覧を一度も読めていなければ、投稿を読まずに失敗の表示にし、再試行で読める`() {
        blockList.result = AppResult.Err(AppError.Network)
        val vm = viewModel()

        assertTrue(repo.pageCalls.isEmpty())
        assertEquals(AppError.Network, vm.state.value.error)
        assertFalse(vm.state.value.isRefreshing)
        assertEquals(GalleryContent.ERROR, galleryContentOf(vm.state.value))
        // 記録は BlockListRepository が済ませているので、重ねて記録しない
        assertTrue(analytics.errors.isEmpty())
        // 続きの取得からも、投稿を読み始めない
        vm.loadMore()
        assertTrue(repo.pageCalls.isEmpty())

        blockList.result = AppResult.Ok(setOf(Uid("bad")))
        vm.refresh()
        repo.pages.completeLast(galleryPage(listOf(galleryPost("x", "bad"), galleryPost("y", "ok")), reachedEnd = true))

        assertNull(vm.state.value.error)
        assertEquals(listOf("y"), ids(vm))
    }

    @Test
    fun `ブロック中の一覧を一度も読めていなければ、色で探す・ランキングも読まない。オフラインならオフラインの表示にする`() {
        blockList.result = AppResult.Err(AppError.Network)
        online.value = false
        val vm = viewModel()

        vm.selectColor("#0000FF")
        assertTrue(repo.colorCalls.isEmpty())
        assertEquals(GalleryContent.OFFLINE, galleryContentOf(vm.state.value))
        vm.setSortOrder(GallerySortOrder.WEEKLY_RANKING)
        assertTrue(repo.rankingCalls.isEmpty())
        assertEquals(GalleryContent.OFFLINE, galleryContentOf(vm.state.value))
    }

    @Test
    fun `ログアウトの後は、前に読めたブロック中の一覧の印を使わない`() {
        val vm = loaded(galleryPosts("a", 2))
        val signedIn = session.value
        session.value = SessionState.SignedOut
        session.value = signedIn
        blockList.result = AppResult.Err(AppError.Network)
        val calls = repo.pageCalls.size

        vm.refresh()

        assertEquals(calls, repo.pageCalls.size)
        assertEquals(GalleryContent.ERROR, galleryContentOf(vm.state.value))
    }

    @Test
    fun `別のアカウントに替わったら、前の人の分を読めていても、投稿を出さずに失敗の表示にする`() {
        val vm = loaded(galleryPosts("a", 2))
        session.value = SessionState.SignedIn(Uid("other"), "other@example.com", isAnonymous = false)
        blockList.result = AppResult.Err(AppError.Network)
        val calls = repo.pageCalls.size

        vm.refresh()

        assertEquals(calls, repo.pageCalls.size)
        assertTrue(vm.state.value.posts.isEmpty())
        assertEquals(GalleryContent.ERROR, galleryContentOf(vm.state.value))
    }

    // ── 作った投稿（ランキング以外では、今の並びを変えずにその 1 件だけを差し込む）──

    @Test
    fun `公開で作った投稿は、一覧を残したまま静かに読み直して先頭に入る。並び・読み進めたページ・続きの起点は変わらない`() {
        val secondCursor = galleryCursor("second")
        val vm = loaded(galleryPosts("a", 30), reachedEnd = false)
        vm.loadMore()
        repo.pages.completeLast(galleryPage(galleryPosts("b", 30), next = secondCursor))
        val before = ids(vm)

        created.notify(galleryPost("new", "me"))

        // 読んでいる間も、一覧も表示の状態も変わらない
        assertEquals(before, ids(vm))
        assertFalse(vm.state.value.isRefreshing)
        assertEquals(FakeGalleryRepository.PageCall(GalleryPageSort.NEWEST, null, null, null), repo.pageCalls.last())
        repo.pages.completeLast(galleryPage(listOf(galleryPost("other"), galleryPost("new", "me")) + galleryPosts("a", 28)))

        // ほかの人の新しい投稿は足さない（引っ張って更新で出る）
        assertEquals(listOf("new") + before, ids(vm))
        assertFalse(vm.state.value.reachedEnd)
        vm.loadMore()
        assertSame(secondCursor, repo.pageCalls.last().after)
    }

    @Test
    fun `シャッフル中に作った投稿は先頭に入り、見ている並びは動かない`() {
        val vm = loaded(galleryPosts("a", 20))
        vm.toggleShuffle()
        val shuffled = ids(vm)

        created.notify(galleryPost("new", "me"))
        repo.pages.completeLast(galleryPage(galleryPosts("a", 10) + galleryPost("new", "me") + galleryPosts("a", 20).drop(10), reachedEnd = true))

        assertEquals(listOf("new") + shuffled, ids(vm))
    }

    @Test
    fun `作った投稿の読み直しは、今の絞り込みで行い、条件に当たらなければ一覧を変えない`() {
        val vm = loaded()
        vm.selectTimeOfDay(TimeOfDay.MORNING)
        repo.pages.completeLast(galleryPage(galleryPosts("m", 2), reachedEnd = true))

        created.notify(galleryPost("new", "me"))
        assertEquals(FakeGalleryRepository.PageCall(GalleryPageSort.NEWEST, TimeOfDay.MORNING, null, null), repo.pageCalls.last())
        assertEquals(3, repo.pageCalls.size)
        repo.pages.completeLast(galleryPage(galleryPosts("m", 2), reachedEnd = true))

        assertEquals(listOf("m-0", "m-1"), ids(vm))
    }

    @Test
    fun `色で探している間に作った投稿は、色の形で読み直して差し込む`() {
        val vm = loaded()
        vm.selectColor("#0000FF")
        repo.colors.completeLast(galleryPage(galleryPosts("c", 2), reachedEnd = true))

        created.notify(galleryPost("new", "me"))
        assertEquals(listOf("#0000FF", "#0000FF"), repo.colorCalls)
        repo.colors.completeLast(galleryPage(listOf(galleryPost("new", "me")) + galleryPosts("c", 2), reachedEnd = true))

        assertEquals(listOf("new", "c-0", "c-1"), ids(vm))
    }

    @Test
    fun `公開でない投稿の知らせと、ランキングを出している間の知らせでは、読み直さない`() {
        val vm = loaded()
        created.notify(galleryPost("friends", "me", visibility = Visibility.FOLLOWERS))
        created.notify(galleryPost("secret", "me", visibility = Visibility.PRIVATE))
        created.notify(galleryPost("unknown", "me", visibility = null))
        assertEquals(1, repo.pageCalls.size)

        vm.setSortOrder(GallerySortOrder.WEEKLY_RANKING)
        repo.rankings.completeLast(rankingResult(RankingPeriod.WEEKLY, listOf(rankedEntry(1, "A", 5))))
        created.notify(galleryPost("new", "me"))

        assertEquals(1, repo.pageCalls.size)
        assertEquals(1, repo.rankingCalls.size)
        assertEquals(listOf("A"), ids(vm))
    }

    @Test
    fun `作った投稿の読み直しが失敗しても、一覧を残し、失敗の表示にせず、記録だけする`() {
        val vm = loaded(galleryPosts("a", 3))

        created.notify(galleryPost("new", "me"))
        repo.pages.completeLast(AppResult.Err(AppError.Network))

        assertEquals(listOf("a-0", "a-1", "a-2"), ids(vm))
        assertNull(vm.state.value.error)
        assertEquals(listOf<Pair<AppError, String>>(AppError.Network to "GalleryViewModel.fetchPosts"), analytics.errors)
    }

    @Test
    fun `続きを読んでいる途中に作った投稿が届いても、続きの結果を捨てない`() {
        val vm = loaded(galleryPosts("a", 3), reachedEnd = false)
        vm.loadMore()

        created.notify(galleryPost("new", "me"))
        repo.pages.completeLast(galleryPage(listOf(galleryPost("new", "me")) + galleryPosts("a", 3)))
        assertTrue(vm.state.value.isLoadingMore)
        // 待ちの並び：0＝最初の取得・1＝続き・2＝静かな読み直し
        repo.pages.pending[1].complete(galleryPage(galleryPosts("b", 2), reachedEnd = true))

        assertEquals(listOf("new", "a-0", "a-1", "a-2", "b-0", "b-1"), ids(vm))
        assertFalse(vm.state.value.isLoadingMore)
    }

    @Test
    fun `静かに読み直している途中に条件を替えたら、その結果は差し込まない`() {
        val vm = loaded(galleryPosts("a", 3))
        created.notify(galleryPost("new", "me"))
        val silent = repo.pages.pending.last()

        vm.selectTimeOfDay(TimeOfDay.MORNING)
        repo.pages.completeLast(galleryPage(galleryPosts("m", 2), reachedEnd = true))
        silent.complete(galleryPage(listOf(galleryPost("new", "me")) + galleryPosts("a", 3), reachedEnd = true))

        assertEquals(listOf("m-0", "m-1"), ids(vm))
    }

    @Test
    fun `先頭から読んでいる途中に作った投稿が届いたら、読み直しを始め直し、前の結果は使わない`() {
        val vm = viewModel()

        created.notify(galleryPost("new", "me"))
        assertEquals(2, repo.pageCalls.size)
        repo.pages.completeFirst(galleryPage(galleryPosts("a", 2), reachedEnd = true))
        assertTrue(vm.state.value.isRefreshing)
        repo.pages.completeLast(galleryPage(listOf(galleryPost("new", "me")) + galleryPosts("a", 2), reachedEnd = true))

        assertEquals(listOf("new", "a-0", "a-1"), ids(vm))
        assertFalse(vm.state.value.isRefreshing)
    }

    @Test
    fun `空の表示のときに作った投稿は、先頭からの読み直しで出る`() {
        val vm = loaded(emptyList())

        created.notify(galleryPost("new", "me"))
        repo.pages.completeLast(galleryPage(listOf(galleryPost("new", "me")), reachedEnd = true))

        assertEquals(listOf("new"), ids(vm))
    }

    @Test
    fun `静かに読み直している途中に、その投稿を消したら、差し込まない`() {
        val vm = loaded(galleryPosts("a", 2))
        created.notify(galleryPost("new", "me"))

        deleted.notify(PostId("new"))
        repo.pages.completeLast(galleryPage(listOf(galleryPost("new", "me")) + galleryPosts("a", 2), reachedEnd = true))

        assertEquals(listOf("a-0", "a-1"), ids(vm))
    }

    // ── 取得の途中に消した投稿 ──

    @Test
    fun `先頭からの取得と続きの取得の途中に消した投稿は、後から届いた結果に入っていても出さない`() {
        val vm = loaded(galleryPosts("a", 3), reachedEnd = false)

        vm.refresh()
        deleted.notify(PostId("a-1"))
        repo.pages.completeLast(galleryPage(galleryPosts("a", 3)))
        assertEquals(listOf("a-0", "a-2"), ids(vm))

        vm.loadMore()
        deleted.notify(PostId("b-0"))
        repo.pages.completeLast(galleryPage(galleryPosts("b", 2), reachedEnd = true))
        assertEquals(listOf("a-0", "a-2", "b-1"), ids(vm))
    }

    @Test
    fun `読んだページが消した投稿だけなら、続けて次のページを読む`() {
        val vm = viewModel()
        deleted.notify(PostId("gone"))

        repo.pages.completeLast(galleryPage(listOf(galleryPost("gone", "me"))))
        assertEquals(2, repo.pageCalls.size)
        repo.pages.completeLast(galleryPage(listOf(galleryPost("kept")), reachedEnd = true))

        assertEquals(listOf("kept"), ids(vm))
    }

    @Test
    fun `色で探す取得の途中に消した投稿は、後から届いた結果に入っていても出さない`() {
        val vm = loaded()
        vm.selectColor("#0000FF")

        deleted.notify(PostId("c-0"))
        repo.colors.completeLast(galleryPage(galleryPosts("c", 2), reachedEnd = true))

        assertEquals(listOf("c-1"), ids(vm))
    }

    @Test
    fun `週間の集計中に消して月間へ替えても、遅れて届いた週間の使い回しにも月間にも、消した投稿は戻らない`() {
        val vm = loaded(emptyList())
        vm.setSortOrder(GallerySortOrder.WEEKLY_RANKING)
        deleted.notify(PostId("B"))
        // 消した後に、別の期間の取得を始める（ここで消した ID を忘れると、遅れた週間で戻る）
        vm.setSortOrder(GallerySortOrder.MONTHLY_RANKING)

        repo.rankings.completeFirst(
            rankingResult(RankingPeriod.WEEKLY, listOf(rankedEntry(1, "A", 5), rankedEntry(2, "B", 4), rankedEntry(3, "C", 3))),
        )
        val weekly = vm.state.value.rankings.getValue(RankingPeriod.WEEKLY)
        assertEquals(listOf("A", "C"), weekly.entries.map { it.postId.value })
        // 順位は詰め直さない
        assertEquals(listOf(1, 3), weekly.entries.map { it.rank })

        repo.rankings.completeLast(rankingResult(RankingPeriod.MONTHLY, listOf(rankedEntry(1, "B", 9), rankedEntry(2, "C", 7))))
        assertEquals(listOf("C"), ids(vm))

        vm.setSortOrder(GallerySortOrder.WEEKLY_RANKING)
        assertEquals(listOf("A", "C"), ids(vm))
        assertEquals(2, repo.rankingCalls.size)
    }

    // ── 削除（GalleryRankingTests.swift:214-262）──

    @Test
    fun `自分が消した投稿は、読み直さずに一覧から除く`() {
        val vm = loaded(galleryPosts("a", 3))

        deleted.notify(PostId("a-1"))

        assertEquals(listOf("a-0", "a-2"), ids(vm))
    }

    // ── 世代・ログアウト ──

    @Test
    fun `条件を替えた後に、前の条件の結果が遅れて届いても書き戻さない`() {
        val vm = viewModel()
        vm.selectTimeOfDay(TimeOfDay.MORNING)

        repo.pages.completeLast(galleryPage(listOf(galleryPost("morning")), reachedEnd = true))
        repo.pages.completeFirst(galleryPage(listOf(galleryPost("old")), reachedEnd = true))

        assertEquals(listOf("morning"), ids(vm))
        assertFalse(vm.state.value.isRefreshing)
    }

    @Test
    fun `ログアウトしたら状態を捨て、取得中の結果も書き戻さない`() {
        val vm = loaded(galleryPosts("a", 3))
        vm.setSortOrder(GallerySortOrder.POPULAR)

        session.value = SessionState.SignedOut
        repo.pages.completeLast(galleryPage(galleryPosts("late", 2), reachedEnd = true))

        assertEquals(GalleryUiState().selection, vm.state.value.selection)
        assertTrue(vm.state.value.posts.isEmpty())
        assertFalse(vm.state.value.isRefreshing)
    }

    // ── ランキング（GalleryRankingTests.swift）──

    private fun ranked(vararg entries: RankedPost) = entries.toList()

    @Test
    fun `週間ランキングは期間とブロック中の人を渡して集計し、順位の順に出して記録する`() {
        blockList.result = AppResult.Ok(setOf(Uid("bad")))
        val vm = loaded(emptyList())
        val entries = ranked(rankedEntry(1, "A", 5), rankedEntry(2, "B", 3))

        vm.setSortOrder(GallerySortOrder.WEEKLY_RANKING)
        assertEquals(FakeGalleryRepository.RankingCall(RankingPeriod.WEEKLY, setOf(Uid("bad")), GALLERY_NOW), repo.rankingCalls.single())
        repo.rankings.completeLast(rankingResult(RankingPeriod.WEEKLY, entries))

        // :38-51
        assertTrue(vm.state.value.selection.isRankingMode)
        assertEquals(listOf("A", "B"), ids(vm))
        assertEquals(listOf(1, 2), vm.state.value.rankingEntries.map { it.rank })
        assertEquals(3, vm.state.value.rankingEntries.last().likeCount)
        assertEquals(listOf(mapOf("sort" to ParamValue.S("weekly_ranking"))), events(EventName.GALLERY_SORT_CHANGED))
        assertEquals(
            listOf(
                mapOf(
                    "period" to ParamValue.S("weekly"),
                    "entry_count" to ParamValue.L(2),
                    "like_count" to ParamValue.L(8),
                    "is_truncated" to ParamValue.B(false),
                ),
            ),
            events(EventName.RANKING_LOADED),
        )
    }

    @Test
    fun `ランキングは続きを読まない（ちょうど30件でも続きなし）`() {
        // :53-62
        val vm = loaded(emptyList())
        vm.setSortOrder(GallerySortOrder.MONTHLY_RANKING)
        repo.rankings.completeLast(rankingResult(RankingPeriod.MONTHLY, (1..30).map { rankedEntry(it, "P$it", 31 - it) }))

        assertTrue(vm.state.value.reachedEnd)
        val pageCalls = repo.pageCalls.size
        vm.loadMore()
        assertEquals(30, vm.state.value.posts.size)
        assertEquals(pageCalls, repo.pageCalls.size)
    }

    @Test
    fun `新着に戻したら順位は出さない`() {
        // :64-72
        val vm = loaded(emptyList())
        vm.setSortOrder(GallerySortOrder.WEEKLY_RANKING)
        repo.rankings.completeLast(rankingResult(RankingPeriod.WEEKLY, ranked(rankedEntry(1, "A", 5))))

        vm.setSortOrder(GallerySortOrder.NEWEST)
        repo.pages.completeLast(galleryPage(galleryPosts("n", 2), reachedEnd = true))

        assertFalse(vm.state.value.selection.isRankingMode)
        assertTrue(vm.state.value.rankingEntries.isEmpty())
    }

    @Test
    fun `順位は、いま表示している期間のものを出す`() {
        // :74-89
        val vm = loaded(emptyList())
        vm.setSortOrder(GallerySortOrder.WEEKLY_RANKING)
        repo.rankings.completeLast(rankingResult(RankingPeriod.WEEKLY, ranked(rankedEntry(1, "A", 5))))
        vm.setSortOrder(GallerySortOrder.MONTHLY_RANKING)
        repo.rankings.completeLast(rankingResult(RankingPeriod.MONTHLY, ranked(rankedEntry(1, "B", 9), rankedEntry(2, "A", 7))))

        val a = vm.state.value.rankingEntries.single { it.postId.value == "A" }
        assertEquals(2, a.rank)
        assertEquals(7, a.likeCount)
    }

    @Test
    fun `絞り込み中はランキングを選べず、ランキング中に絞り込むと新着になるが選択は保つ`() {
        // :91-112
        val vm = loaded(emptyList())
        vm.selectTimeOfDay(TimeOfDay.MORNING)
        repo.pages.completeLast(galleryPage(galleryPosts("m", 1), reachedEnd = true))
        vm.setSortOrder(GallerySortOrder.WEEKLY_RANKING)
        assertEquals(GallerySortOrder.NEWEST, vm.state.value.selection.sortOrder)
        assertTrue(repo.rankingCalls.isEmpty())

        val vm2 = loaded(emptyList())
        vm2.setSortOrder(GallerySortOrder.WEEKLY_RANKING)
        repo.rankings.completeLast(rankingResult(RankingPeriod.WEEKLY, ranked(rankedEntry(1, "A", 5))))
        vm2.selectTimeOfDay(TimeOfDay.MORNING)

        assertEquals(GallerySortOrder.NEWEST, vm2.state.value.selection.effectiveSortOrder)
        assertFalse(vm2.state.value.selection.isRankingMode)
        assertEquals(GallerySortOrder.WEEKLY_RANKING, vm2.state.value.selection.sortOrder)
    }

    @Test
    fun `ランキングではシャッフルを受け付けず、記録もしない。シャッフルが入っていても順位の順のまま`() {
        // :114-135
        val vm = loaded(galleryPosts("x", 3))
        vm.toggleShuffle()
        val shuffleEvents = events(EventName.GALLERY_SHUFFLE_TOGGLED).size

        vm.setSortOrder(GallerySortOrder.WEEKLY_RANKING)
        repo.rankings.completeLast(rankingResult(RankingPeriod.WEEKLY, (1..10).map { rankedEntry(it, "P$it", 11 - it) }))
        assertEquals((1..10).map { "P$it" }, ids(vm))

        vm.toggleShuffle()
        assertTrue(vm.state.value.isShuffled) // 入れたまま（ランキングの間は触れない）
        assertEquals(shuffleEvents, events(EventName.GALLERY_SHUFFLE_TOGGLED).size)
        assertEquals((1..10).map { "P$it" }, ids(vm))
    }

    @Test
    fun `ランキングは5分未満なら期間ごとに使い回し、5分を過ぎたら取り直し、使い回しのときは記録しない`() {
        // :137-156
        val vm = loaded(galleryPosts("n", 1))
        vm.setSortOrder(GallerySortOrder.WEEKLY_RANKING)
        repo.rankings.completeLast(rankingResult(RankingPeriod.WEEKLY, ranked(rankedEntry(1, "A", 5))))
        vm.setSortOrder(GallerySortOrder.NEWEST)
        repo.pages.completeLast(galleryPage(galleryPosts("n", 1), reachedEnd = true))

        nowValue = GALLERY_NOW.plusSeconds(5 * 60 - 1)
        vm.setSortOrder(GallerySortOrder.WEEKLY_RANKING)
        assertEquals(1, repo.rankingCalls.size)
        assertEquals(listOf("A"), ids(vm))
        assertEquals(1, events(EventName.RANKING_LOADED).size)

        vm.setSortOrder(GallerySortOrder.NEWEST)
        repo.pages.completeLast(galleryPage(galleryPosts("n", 1), reachedEnd = true))
        nowValue = GALLERY_NOW.plusSeconds(5 * 60 + 1)
        vm.setSortOrder(GallerySortOrder.WEEKLY_RANKING)
        assertEquals(2, repo.rankingCalls.size)
    }

    @Test
    fun `引っ張って更新は、ランキングの使い回しを使わず取り直し、取り直す間も順位を出し続ける`() {
        // :158-165
        val vm = loaded(emptyList())
        vm.setSortOrder(GallerySortOrder.WEEKLY_RANKING)
        repo.rankings.completeLast(rankingResult(RankingPeriod.WEEKLY, ranked(rankedEntry(1, "A", 5))))

        vm.refresh()

        assertEquals(2, repo.rankingCalls.size)
        assertEquals(listOf("A"), vm.state.value.rankingEntries.map { it.postId.value })
        repo.rankings.completeLast(rankingResult(RankingPeriod.WEEKLY, ranked(rankedEntry(1, "B", 6))))
        assertEquals(listOf("B"), ids(vm))
    }

    @Test
    fun `同じ期間の取得が重なったら、古い取得の結果で順位も一覧も上書きしない`() {
        // :167-186
        val vm = loaded(emptyList())
        vm.setSortOrder(GallerySortOrder.WEEKLY_RANKING)
        vm.refresh()

        repo.rankings.completeLast(rankingResult(RankingPeriod.WEEKLY, ranked(rankedEntry(1, "NEW", 5))))
        repo.rankings.completeFirst(rankingResult(RankingPeriod.WEEKLY, ranked(rankedEntry(1, "OLD", 1))))

        assertEquals(listOf("NEW"), ids(vm))
        assertEquals(5, vm.state.value.rankingEntries.single().likeCount)
        assertEquals(1, events(EventName.RANKING_LOADED).size)
    }

    @Test
    fun `ランキングの失敗は記録して失敗の表示にする`() {
        // :188-199
        val vm = loaded(emptyList())

        vm.setSortOrder(GallerySortOrder.WEEKLY_RANKING)
        repo.rankings.completeLast(AppResult.Err(AppError.Network))

        assertTrue(vm.state.value.posts.isEmpty())
        assertEquals(GalleryContent.ERROR, galleryContentOf(vm.state.value))
        assertEquals(listOf<Pair<AppError, String>>(AppError.Network to "GalleryViewModel.fetchPosts"), analytics.errors)
        assertTrue(events(EventName.RANKING_LOADED).isEmpty())
    }

    @Test
    fun `消した投稿は表示からも使い回しからも除き、順位は詰め直さず、往復しても戻ってこない`() {
        // :201-262
        val vm = loaded(emptyList())
        vm.setSortOrder(GallerySortOrder.WEEKLY_RANKING)
        repo.rankings.completeLast(rankingResult(RankingPeriod.WEEKLY, ranked(rankedEntry(1, "A", 5), rankedEntry(2, "B", 4), rankedEntry(3, "C", 3))))
        vm.setSortOrder(GallerySortOrder.MONTHLY_RANKING)
        repo.rankings.completeLast(rankingResult(RankingPeriod.MONTHLY, ranked(rankedEntry(1, "B", 9), rankedEntry(2, "C", 7))))
        vm.setSortOrder(GallerySortOrder.WEEKLY_RANKING)

        deleted.notify(PostId("B"))
        assertEquals(listOf("A", "C"), vm.state.value.rankingEntries.map { it.postId.value })
        assertEquals(listOf(1, 3), vm.state.value.rankingEntries.map { it.rank })

        vm.setSortOrder(GallerySortOrder.MONTHLY_RANKING)
        assertEquals(listOf("C"), ids(vm))
        vm.setSortOrder(GallerySortOrder.WEEKLY_RANKING)
        assertEquals(listOf("A", "C"), ids(vm))
        // 使い回しのまま（消したために集計し直していない）。集計した時刻も延ばしていない
        assertEquals(2, repo.rankingCalls.size)
        assertEquals(GALLERY_NOW, vm.state.value.rankings.getValue(RankingPeriod.WEEKLY).fetchedAt)
    }

    @Test
    fun `使い回しのランキングに入っている人をブロックしたら、次に出すときにも除く`() {
        val vm = loaded(emptyList())
        vm.setSortOrder(GallerySortOrder.WEEKLY_RANKING)
        repo.rankings.completeLast(rankingResult(RankingPeriod.WEEKLY, ranked(rankedEntry(1, "A", 5, "bad"), rankedEntry(2, "B", 4, "ok"))))
        vm.setSortOrder(GallerySortOrder.NEWEST)
        repo.pages.completeLast(galleryPage(emptyList(), reachedEnd = true))

        blockedUsers.notify(Uid("bad"))
        // 次の読み込みでは、サーバーのブロック中の一覧にもその人が入っている
        blockList.result = AppResult.Ok(setOf(Uid("bad")))
        vm.setSortOrder(GallerySortOrder.WEEKLY_RANKING)

        assertEquals(listOf("B"), ids(vm))
        assertEquals(listOf(2), vm.state.value.rankingEntries.map { it.rank })
        assertEquals(1, repo.rankingCalls.size)
    }

    @Test
    fun `投稿者の名前は、ランキングに出すときだけ、人ごとに1回読む`() {
        // :265-328
        val vm = loaded(galleryPosts("n", 2, "someone"))
        assertTrue(authors.ensureCalls.isEmpty())

        vm.setSortOrder(GallerySortOrder.WEEKLY_RANKING)
        repo.rankings.completeLast(
            rankingResult(
                RankingPeriod.WEEKLY,
                ranked(rankedEntry(1, "A", 5, "u1"), rankedEntry(2, "B", 4, "u1"), rankedEntry(3, "C", 3, "u2")),
            ),
        )

        assertEquals(listOf(setOf(Uid("u1"), Uid("u2"))), authors.ensureCalls)
    }

    @Test
    fun `ログアウトの後に届いたランキングは、使い回しにも一覧にも書かない`() {
        val vm = loaded(emptyList())
        vm.setSortOrder(GallerySortOrder.WEEKLY_RANKING)

        session.value = SessionState.SignedOut
        repo.rankings.completeLast(rankingResult(RankingPeriod.WEEKLY, ranked(rankedEntry(1, "A", 5))))

        assertTrue(vm.state.value.rankings.isEmpty())
        assertTrue(vm.state.value.posts.isEmpty())
        assertTrue(events(EventName.RANKING_LOADED).isEmpty())
    }

    @Test
    fun `数え漏らしの印は計測に載せる`() {
        val vm = loaded(emptyList())

        vm.setSortOrder(GallerySortOrder.MONTHLY_RANKING)
        repo.rankings.completeLast(rankingResult(RankingPeriod.MONTHLY, ranked(rankedEntry(1, "A", 5)), isTruncated = true))

        assertEquals(ParamValue.B(true), events(EventName.RANKING_LOADED).single()["is_truncated"])
        assertEquals(ParamValue.S("monthly"), events(EventName.RANKING_LOADED).single()["period"])
    }

    // ── ランキングの使い回しを引っ張って更新で捨てる（iOS: GalleryViewModel.swift:349-352 の rankingResults = [:]）──

    @Test
    fun `新着で引っ張って更新したら、使い回しの週間は捨てる。週間を開くと集計が2回目になる`() {
        val vm = loaded(emptyList())
        vm.setSortOrder(GallerySortOrder.WEEKLY_RANKING)
        repo.rankings.completeLast(rankingResult(RankingPeriod.WEEKLY, ranked(rankedEntry(1, "A", 5))))
        vm.setSortOrder(GallerySortOrder.NEWEST)
        repo.pages.completeLast(galleryPage(galleryPosts("n", 1), reachedEnd = true))

        vm.refresh()
        repo.pages.completeLast(galleryPage(galleryPosts("n", 1), reachedEnd = true))
        assertTrue(vm.state.value.rankings.isEmpty())

        vm.setSortOrder(GallerySortOrder.WEEKLY_RANKING)
        assertEquals(2, repo.rankingCalls.size)
        repo.rankings.completeLast(rankingResult(RankingPeriod.WEEKLY, ranked(rankedEntry(1, "B", 6))))
        assertEquals(listOf("B"), ids(vm))
    }

    @Test
    fun `月間を出して引っ張って更新したら、表示中の月間は読み終えるまで残し、使い回しの週間は捨てる`() {
        val vm = loaded(emptyList())
        vm.setSortOrder(GallerySortOrder.WEEKLY_RANKING)
        repo.rankings.completeLast(rankingResult(RankingPeriod.WEEKLY, ranked(rankedEntry(1, "A", 5))))
        vm.setSortOrder(GallerySortOrder.MONTHLY_RANKING)
        repo.rankings.completeLast(rankingResult(RankingPeriod.MONTHLY, ranked(rankedEntry(1, "B", 9))))

        vm.refresh()

        assertEquals(setOf(RankingPeriod.MONTHLY), vm.state.value.rankings.keys)
        assertEquals(listOf("B"), vm.state.value.rankingEntries.map { it.postId.value })
    }

    @Test
    fun `週間の更新が失敗したら、その週間の使い回しも捨て、週間を開き直すと取り直す`() {
        val vm = loaded(emptyList())
        vm.setSortOrder(GallerySortOrder.WEEKLY_RANKING)
        repo.rankings.completeLast(rankingResult(RankingPeriod.WEEKLY, ranked(rankedEntry(1, "A", 5))))

        vm.refresh()
        repo.rankings.completeLast(AppResult.Err(AppError.Network))
        assertTrue(RankingPeriod.WEEKLY !in vm.state.value.rankings)
        assertEquals(GalleryContent.ERROR, galleryContentOf(vm.state.value))

        vm.setSortOrder(GallerySortOrder.WEEKLY_RANKING)

        assertEquals(3, repo.rankingCalls.size)
        assertTrue(vm.state.value.posts.isEmpty())
        repo.rankings.completeLast(rankingResult(RankingPeriod.WEEKLY, ranked(rankedEntry(1, "C", 7))))
        assertEquals(listOf("C"), ids(vm))
    }

    @Test
    fun `更新の前に始まった別の期間の集計が、更新の後に届いても、使い回しには書かない`() {
        val vm = loaded(emptyList())
        vm.setSortOrder(GallerySortOrder.WEEKLY_RANKING)
        vm.setSortOrder(GallerySortOrder.MONTHLY_RANKING)
        vm.refresh()

        // 先頭の待ちは、更新の前に始めた週間の集計
        repo.rankings.completeFirst(rankingResult(RankingPeriod.WEEKLY, ranked(rankedEntry(1, "OLD", 1))))

        assertTrue(RankingPeriod.WEEKLY !in vm.state.value.rankings)
        assertTrue(events(EventName.RANKING_LOADED).isEmpty())
        repo.rankings.completeLast(rankingResult(RankingPeriod.MONTHLY, ranked(rankedEntry(1, "NEW", 5))))
        assertEquals(listOf("NEW"), ids(vm))
        assertEquals(setOf(RankingPeriod.MONTHLY), vm.state.value.rankings.keys)
    }

    // ── 色で探す・シャッフルのテストの穴 ──

    @Test
    fun `色で探すでも、ブロック中の人の投稿は除いて出す`() {
        blockList.result = AppResult.Ok(setOf(Uid("bad")))
        val vm = loaded()

        vm.selectColor("#0000FF")
        repo.colors.completeLast(
            AppResult.Ok(
                com.yoshidometoru.soramoyou.data.repository.FeedPage(
                    listOf(galleryPost("a", "bad"), galleryPost("b", "ok")),
                    null,
                    0,
                    true,
                ),
            ),
        )

        assertEquals(listOf("b"), ids(vm))
    }

    @Test
    fun `シャッフル中に読んだ続きは、読んだ分が元の並びと違う順で足される`() {
        val vm = loaded(galleryPosts("a", 5), reachedEnd = false)
        vm.toggleShuffle()

        vm.loadMore()
        repo.pages.completeLast(galleryPage(galleryPosts("b", 20), reachedEnd = true))

        assertNotEquals((0 until 20).map { "b-$it" }, ids(vm).drop(5))
    }

    @Test
    fun `シャッフル中に先頭から読み直したら、読み直した分も並べ替えて置き換える`() {
        val vm = loaded(galleryPosts("a", 5), reachedEnd = true)
        vm.toggleShuffle()

        vm.refresh()
        repo.pages.completeLast(galleryPage(galleryPosts("c", 20), reachedEnd = true))

        assertEquals((0 until 20).map { "c-$it" }.toSet(), ids(vm).toSet())
        assertNotEquals((0 until 20).map { "c-$it" }, ids(vm))
    }

    @Test
    fun `シャッフル中に色で探したら、結果も並べ替えて出す`() {
        val vm = loaded(galleryPosts("a", 5), reachedEnd = true)
        vm.toggleShuffle()

        vm.selectColor("#0000FF")
        repo.colors.completeLast(
            AppResult.Ok(com.yoshidometoru.soramoyou.data.repository.FeedPage(galleryPosts("c", 20), null, 0, true)),
        )

        assertEquals((0 until 20).map { "c-$it" }.toSet(), ids(vm).toSet())
        assertNotEquals((0 until 20).map { "c-$it" }, ids(vm))
    }
}
