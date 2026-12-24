// ⭐️ 検索の画面の状態の単体テスト：条件の選び方・検索の実行・ブロックの除外・失敗の表示と記録
package com.yoshidometoru.soramoyou.feature.search

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.WriteCapability
import com.yoshidometoru.soramoyou.contract.model.SkyType
import com.yoshidometoru.soramoyou.contract.model.TimeOfDay
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.data.remote.read.SearchCondition
import com.yoshidometoru.soramoyou.data.repository.BlockedUsers
import com.yoshidometoru.soramoyou.data.repository.DeletedPosts
import com.yoshidometoru.soramoyou.data.repository.SessionState
import com.yoshidometoru.soramoyou.feature.FakeWriteGate
import com.yoshidometoru.soramoyou.feature.RecordingFeatureAnalytics
import com.yoshidometoru.soramoyou.feature.feed.FakeAuthorProfileCache
import com.yoshidometoru.soramoyou.feature.feed.FakeBlockListRepository
import com.yoshidometoru.soramoyou.feature.feed.FakeLikeStateStore
import com.yoshidometoru.soramoyou.feature.feed.post
import com.yoshidometoru.soramoyou.feature.immediateScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.launchIn
import kotlinx.coroutines.flow.onEach
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * 画面そのもの（Compose）は単体テストできないので、振る舞いはこの ViewModel と searchContentOf で確かめる。
 * 偽の検索は、テストが結果を渡すまで待つ（[FakeSearchRepository]）。スコープは Unconfined なので、結果を渡すとその場で続きが進む。
 *
 * 期待値の出どころ（iOS）：
 * - SearchViewModelTests.swift:29-38（初期状態）・:57-98（チップで検索）・:100-114（複数条件）・:116-134（クリア）
 * - SearchViewModel.swift:34-87（performSearch：条件なしは読まない・世代で古い結果を捨てる・失敗の記録）・:140-145
 * - SearchView.swift:157・:206・:238（選んでいるチップをもう一度押すと外すだけ）
 */
class SearchViewModelTest {

    private val repository = FakeSearchRepository()
    private val blockList = FakeBlockListRepository()
    private val authors = FakeAuthorProfileCache()
    private val likes = FakeLikeStateStore()
    private val analytics = RecordingFeatureAnalytics()
    private val online = MutableStateFlow(true)
    private val session = MutableStateFlow<SessionState>(SessionState.SignedIn(Uid("me"), "me@example.com", isAnonymous = false))
    private val blockedUsers = BlockedUsers()
    private val deleted = DeletedPosts()
    private val blue = "#0000FF"

    private fun viewModel() = SearchViewModel(
        repository,
        blockList,
        authors,
        likes,
        FakeWriteGate(setOf(WriteCapability.LIKE)),
        analytics,
        online,
        session,
        immediateScope(),
        blockedUsers,
        deleted.events,
    )

    /** 検索を始めた知らせを受け取って貯める（受け始めた後の分だけ。Unconfined なので、受け始めはその場で済む）。 */
    private fun collectStarted(vm: SearchViewModel): List<Unit> {
        val received = mutableListOf<Unit>()
        vm.searchStarted.onEach { received += it }.launchIn(immediateScope())
        return received
    }

    private fun ids(vm: SearchViewModel): List<String> = vm.state.value.results.map { it.postId.value }

    // ── 初期状態（SearchViewModelTests.swift:29-38）──

    @Test
    fun `作った時点では、条件も結果も無く、読み込み中でもない`() {
        val vm = viewModel()

        assertEquals(SearchUiState(), vm.state.value)
        assertFalse(vm.state.value.criteria.hasCriteria)
        assertTrue(repository.plans.isEmpty())
    }

    // ── チップで検索（SearchViewModelTests.swift:57-98）──

    @Test
    fun `色のチップを押すと、他の条件とハッシュタグの入力を消して、その色だけで検索する`() {
        val vm = viewModel()
        vm.onHashtagChange("sky")
        vm.onTimeOfDayTapped(TimeOfDay.MORNING)
        repository.queued += AppResult.Ok(listOf(post("a")))

        vm.onColorTapped(blue)

        assertEquals(SearchCriteria(color = blue), vm.state.value.criteria)
        assertEquals(SearchReadPlan(SearchCondition.Color(blue)), repository.plans.last())
        assertEquals(listOf("a"), ids(vm))
        assertTrue(vm.state.value.criteria.hasCriteria)
    }

    @Test
    fun `時間帯のチップを押すと、その時間帯だけで検索する`() {
        val vm = viewModel()
        vm.onHashtagChange("sky")
        vm.onColorTapped(blue)
        repository.queued += AppResult.Ok(listOf(post("a")))

        vm.onTimeOfDayTapped(TimeOfDay.MORNING)

        assertEquals(SearchCriteria(timeOfDay = TimeOfDay.MORNING), vm.state.value.criteria)
        assertEquals(SearchReadPlan(SearchCondition.ByTimeOfDay(TimeOfDay.MORNING)), repository.plans.last())
        assertEquals(listOf("a"), ids(vm))
    }

    @Test
    fun `空の種類のチップを押すと、その空の種類だけで検索する`() {
        val vm = viewModel()
        vm.onTimeOfDayTapped(TimeOfDay.NIGHT)
        repository.queued += AppResult.Ok(listOf(post("a")))

        vm.onSkyTypeTapped(SkyType.CLEAR)

        assertEquals(SearchCriteria(skyType = SkyType.CLEAR), vm.state.value.criteria)
        assertEquals(SearchReadPlan(SearchCondition.BySkyType(SkyType.CLEAR)), repository.plans.last())
        assertEquals(listOf("a"), ids(vm))
    }

    @Test
    fun `選んでいるチップをもう一度押すと、選びを外すだけで、検索も結果の消去もしない`() {
        val vm = viewModel()
        repository.queued += AppResult.Ok(listOf(post("a")))
        vm.onColorTapped(blue)
        repository.queued += AppResult.Ok(listOf(post("z")))
        vm.onTimeOfDayTapped(TimeOfDay.EVENING)
        repository.queued += AppResult.Ok(listOf(post("y")))
        vm.onSkyTypeTapped(SkyType.SUNSET)
        val searches = repository.plans.size

        vm.onSkyTypeTapped(SkyType.SUNSET)

        assertNull(vm.state.value.criteria.skyType)
        assertEquals(searches, repository.plans.size)
        assertEquals(listOf("y"), ids(vm))
    }

    @Test
    fun `選んでいる色のチップをもう一度押すと、選びを外すだけで、検索も結果の消去もしない`() {
        val vm = viewModel()
        repository.queued += AppResult.Ok(listOf(post("a")))
        vm.onColorTapped(blue)
        val searches = repository.plans.size

        vm.onColorTapped(blue)

        assertNull(vm.state.value.criteria.color)
        assertEquals(searches, repository.plans.size)
        assertFalse(vm.state.value.isLoading)
        assertEquals(listOf("a"), ids(vm))
    }

    @Test
    fun `選んでいる時間帯のチップをもう一度押すと、選びを外すだけで、検索も結果の消去もしない`() {
        val vm = viewModel()
        repository.queued += AppResult.Ok(listOf(post("a")))
        vm.onTimeOfDayTapped(TimeOfDay.EVENING)
        val searches = repository.plans.size

        vm.onTimeOfDayTapped(TimeOfDay.EVENING)

        assertNull(vm.state.value.criteria.timeOfDay)
        assertEquals(searches, repository.plans.size)
        assertFalse(vm.state.value.isLoading)
        assertEquals(listOf("a"), ids(vm))
    }

    // ── 検索を始めた知らせ（画面が結果の所へ送る合図）──

    @Test
    fun `検索を始めたときに知らせを1回出す。チップでもボタンでも再試行でも出る`() {
        val vm = viewModel()
        val started = collectStarted(vm)
        repository.queued += AppResult.Err(AppError.Network)

        vm.onColorTapped(blue)
        assertEquals(1, started.size)
        vm.search()
        assertEquals(2, started.size)
    }

    @Test
    fun `選んでいるチップを外すだけでは、知らせを出さない`() {
        val vm = viewModel()
        repository.queued += AppResult.Ok(listOf(post("a")))
        vm.onColorTapped(blue)
        val started = collectStarted(vm)

        vm.onColorTapped(blue)
        vm.clearColor()

        assertTrue(started.isEmpty())
    }

    @Test
    fun `条件が無くて読まずに終わるときは、知らせを出さない`() {
        val vm = viewModel()
        val started = collectStarted(vm)

        vm.search()

        assertTrue(started.isEmpty())
    }

    @Test
    fun `知らせは再生しない。後から受け始めた画面には、前の検索の知らせは届かず、受け手がいなくても詰まらない`() {
        val vm = viewModel()
        repository.queued += AppResult.Ok(listOf(post("a")))
        repository.queued += AppResult.Ok(listOf(post("b")))
        vm.onColorTapped(blue)
        vm.onTimeOfDayTapped(TimeOfDay.MORNING)

        val started = collectStarted(vm)

        assertTrue(started.isEmpty())
        assertEquals(listOf("b"), ids(vm))
    }

    @Test
    fun `色のクリアは、選びを外すだけで検索しない`() {
        val vm = viewModel()
        repository.queued += AppResult.Ok(listOf(post("a")))
        vm.onColorTapped(blue)

        vm.clearColor()

        assertNull(vm.state.value.criteria.color)
        assertEquals(1, repository.plans.size)
        assertEquals(listOf("a"), ids(vm))
    }

    // ── 検索のボタン（SearchViewModelTests.swift:100-114・SearchViewModel.swift:34-70）──

    @Test
    fun `入力の条件のまま検索する。ハッシュタグは前後の空白を除いて渡し、他の条件は端末側で絞る形になる`() {
        val vm = viewModel()
        repository.queued += AppResult.Ok(listOf(post("a")))
        vm.onHashtagChange("  sky \n")
        vm.onTimeOfDayTapped(TimeOfDay.MORNING)
        vm.onHashtagChange("  sky \n")
        repository.queued += AppResult.Ok(listOf(post("b")))

        vm.search()

        assertEquals(
            SearchReadPlan(SearchCondition.Hashtag("sky"), timeOfDay = TimeOfDay.MORNING),
            repository.plans.last(),
        )
        assertEquals(listOf("b"), ids(vm))
        assertTrue(vm.state.value.criteria.hasCriteria)
    }

    @Test
    fun `条件が無ければ読まずに、結果と失敗を空にして終わる`() {
        val vm = viewModel()
        repository.queued += AppResult.Err(AppError.PermissionDenied)
        vm.onHashtagChange("sky")
        vm.search()
        assertEquals(AppError.PermissionDenied, vm.state.value.error)

        vm.clearHashtag()
        vm.search()

        assertEquals(1, repository.plans.size)
        assertTrue(vm.state.value.results.isEmpty())
        assertNull(vm.state.value.error)
        assertFalse(vm.state.value.isLoading)
    }

    @Test
    fun `検索を始めると前の結果を消して読み込み中になり、結果が届いたら出して読み込み中を外す`() {
        val vm = viewModel()
        repository.queued += AppResult.Ok(listOf(post("old")))
        vm.onColorTapped(blue)
        vm.onHashtagChange("sky")

        vm.search()

        assertTrue(vm.state.value.isLoading)
        assertTrue(vm.state.value.results.isEmpty())
        assertEquals(SearchContent.LOADING, searchContentOf(vm.state.value))

        repository.completeLast(AppResult.Ok(listOf(post("new"))))

        assertFalse(vm.state.value.isLoading)
        assertEquals(listOf("new"), ids(vm))
    }

    // ── クリア（SearchViewModelTests.swift:116-134）──

    @Test
    fun `クリアは、条件と結果と失敗を全て消す`() {
        val vm = viewModel()
        vm.onHashtagChange("sky")
        repository.queued += AppResult.Ok(listOf(post("a")))
        vm.search()
        vm.onTimeOfDayTapped(TimeOfDay.MORNING)
        repository.queued += AppResult.Err(AppError.Network)
        vm.search()

        vm.clear()

        assertEquals(SearchUiState(), vm.state.value)
        assertFalse(vm.state.value.criteria.hasCriteria)
    }

    @Test
    fun `クリアしたら、走っていた検索の結果は現れず、読み込み中も止まる`() {
        val vm = viewModel()
        vm.onColorTapped(blue)
        assertTrue(vm.state.value.isLoading)

        vm.clear()
        repository.completeLast(AppResult.Ok(listOf(post("late"))))

        assertEquals(SearchUiState(), vm.state.value)
    }

    // ── 古い検索の結果を捨てる（SearchViewModel.swift:25・:36・:71-84 の activeSearchToken）──

    @Test
    fun `新しい検索を始めたら、古い検索の結果は後から届いても捨てる`() {
        val vm = viewModel()
        vm.onColorTapped(blue)
        vm.onTimeOfDayTapped(TimeOfDay.NIGHT)

        repository.complete(1, AppResult.Ok(listOf(post("night"))))
        repository.complete(0, AppResult.Ok(listOf(post("blue"))))

        assertEquals(listOf("night"), ids(vm))
        assertFalse(vm.state.value.isLoading)
        assertEquals(SearchCriteria(timeOfDay = TimeOfDay.NIGHT), vm.state.value.criteria)
    }

    // ── 失敗（SearchViewModel.swift:75-80）──

    @Test
    fun `検索の失敗は、発生箇所つきで記録して表示し、結果は空のまま`() {
        val vm = viewModel()
        repository.queued += AppResult.Err(AppError.PermissionDenied)

        vm.onColorTapped(blue)

        assertEquals(listOf<Pair<AppError, String>>(AppError.PermissionDenied to "SearchViewModel.performSearch"), analytics.errors)
        assertEquals(AppError.PermissionDenied, vm.state.value.error)
        assertFalse(vm.state.value.failedWhileOffline)
        assertFalse(vm.state.value.isLoading)
        assertEquals(SearchContent.ERROR, searchContentOf(vm.state.value))
    }

    @Test
    fun `オフラインで失敗したら、オフラインの表示になる`() {
        val vm = viewModel()
        online.value = false
        repository.queued += AppResult.Err(AppError.Network)

        vm.onColorTapped(blue)

        assertTrue(vm.state.value.failedWhileOffline)
        assertEquals(SearchContent.OFFLINE, searchContentOf(vm.state.value))
    }

    @Test
    fun `再試行は同じ条件でもう一度読み、失敗を消す`() {
        val vm = viewModel()
        repository.queued += AppResult.Err(AppError.Network)
        vm.onColorTapped(blue)
        repository.queued += AppResult.Ok(listOf(post("a")))

        vm.search()

        assertEquals(2, repository.plans.size)
        assertNull(vm.state.value.error)
        assertEquals(listOf("a"), ids(vm))
    }

    // ── ブロック（Android の決まり。iOS の検索はブロックを除かない）──

    @Test
    fun `ブロック中のユーザーの投稿は、結果に出さない`() {
        blockList.result = AppResult.Ok(setOf(Uid("blocked")))
        val vm = viewModel()
        repository.queued += AppResult.Ok(listOf(post("a", "blocked"), post("b", "other")))

        vm.onColorTapped(blue)

        assertEquals(listOf("b"), ids(vm))
    }

    @Test
    fun `ブロック中の一覧を読めなければ、直前の集合のまま除く`() {
        blockList.result = AppResult.Ok(setOf(Uid("blocked")))
        val vm = viewModel()
        repository.queued += AppResult.Ok(emptyList())
        vm.onColorTapped(blue)
        blockList.result = AppResult.Err(AppError.Network)
        repository.queued += AppResult.Ok(listOf(post("a", "blocked"), post("b", "other")))

        vm.onTimeOfDayTapped(TimeOfDay.MORNING)

        assertEquals(listOf("b"), ids(vm))
    }

    @Test
    fun `ブロック中の一覧を一度も読めていなければ、検索せずに失敗の表示にし、再試行で読める`() {
        blockList.result = AppResult.Err(AppError.Network)
        val vm = viewModel()

        vm.onColorTapped(blue)

        assertTrue(repository.plans.isEmpty())
        assertTrue(vm.state.value.results.isEmpty())
        assertFalse(vm.state.value.isLoading)
        assertEquals(SearchContent.ERROR, searchContentOf(vm.state.value))
        // 記録は BlockListRepository が済ませているので、重ねて記録しない
        assertTrue(analytics.errors.isEmpty())

        blockList.result = AppResult.Ok(setOf(Uid("blocked")))
        repository.queued += AppResult.Ok(listOf(post("a", "blocked"), post("b", "other")))
        vm.search()

        assertNull(vm.state.value.error)
        assertEquals(listOf("b"), ids(vm))
    }

    @Test
    fun `ブロック中の一覧を一度も読めていないときの失敗も、オフラインならオフラインの表示になる`() {
        blockList.result = AppResult.Err(AppError.Network)
        online.value = false
        val vm = viewModel()

        vm.onColorTapped(blue)

        assertEquals(SearchContent.OFFLINE, searchContentOf(vm.state.value))
    }

    @Test
    fun `ログアウトの後は、前に読めたブロック中の一覧の印を使わない`() {
        val vm = viewModel()
        repository.queued += AppResult.Ok(listOf(post("a")))
        vm.onColorTapped(blue)
        val signedIn = session.value
        session.value = SessionState.SignedOut
        session.value = signedIn
        blockList.result = AppResult.Err(AppError.Network)

        vm.onColorTapped(blue)

        assertEquals(1, repository.plans.size)
        assertEquals(SearchContent.ERROR, searchContentOf(vm.state.value))
    }

    @Test
    fun `別のアカウントに替わったら、前の人の分を読めていても、検索せずに失敗の表示にする`() {
        val vm = viewModel()
        repository.queued += AppResult.Ok(listOf(post("a")))
        vm.onColorTapped(blue)
        session.value = SessionState.SignedIn(Uid("other"), "other@example.com", isAnonymous = false)
        blockList.result = AppResult.Err(AppError.Network)

        vm.search()

        assertEquals(1, repository.plans.size)
        assertTrue(vm.state.value.results.isEmpty())
        assertEquals(SearchContent.ERROR, searchContentOf(vm.state.value))
    }

    @Test
    fun `ブロックの知らせを受けたら、表示中の結果からすぐ除く`() {
        val vm = viewModel()
        repository.queued += AppResult.Ok(listOf(post("a", "x"), post("b", "y")))
        vm.onColorTapped(blue)

        blockedUsers.notify(Uid("x"))

        assertEquals(listOf("b"), ids(vm))
    }

    @Test
    fun `検索の途中に届いたブロックの知らせは、その検索の結果からも除く（ブロック中の一覧が古くても）`() {
        val vm = viewModel()
        blockList.holds = true
        vm.onColorTapped(blue)

        blockedUsers.notify(Uid("x"))
        blockList.completeLast(AppResult.Ok(emptySet()))
        repository.completeLast(AppResult.Ok(listOf(post("a", "x"), post("b", "y"))))

        assertEquals(listOf("b"), ids(vm))
    }

    // ── 消した投稿・重複・ログアウト ──

    @Test
    fun `自分が消した投稿は、結果から除く`() {
        val vm = viewModel()
        repository.queued += AppResult.Ok(listOf(post("a"), post("b")))
        vm.onColorTapped(blue)

        deleted.notify(PostId("a"))

        assertEquals(listOf("b"), ids(vm))
    }

    @Test
    fun `同じ投稿が重なって届いても、1つだけ並べる`() {
        val vm = viewModel()
        repository.queued += AppResult.Ok(listOf(post("a"), post("a"), post("b")))

        vm.onColorTapped(blue)

        assertEquals(listOf("a", "b"), ids(vm))
    }

    @Test
    fun `ログアウトしたら状態を捨て、走っていた検索の結果は書き戻さない`() {
        val vm = viewModel()
        vm.onColorTapped(blue)

        session.value = SessionState.SignedOut
        repository.completeLast(AppResult.Ok(listOf(post("late"))))

        assertEquals(SearchUiState(), vm.state.value)
    }

    // ── 結果の投稿者といいね ──

    @Test
    fun `結果の投稿者の名前といいね済みを読む`() {
        val vm = viewModel()
        repository.queued += AppResult.Ok(listOf(post("a", "u1"), post("b", "u2"), post("c", "u1")))

        vm.onColorTapped(blue)

        assertEquals(listOf(setOf(Uid("u1"), Uid("u2"))), authors.ensureCalls)
        assertEquals(listOf(listOf(PostId("a"), PostId("b"), PostId("c"))), likes.refreshCalls)
    }

    @Test
    fun `いいねを押すと、その投稿と基準の数で押す`() {
        val vm = viewModel()
        val target: PostView = post("a").copy(likesCount = 7)

        vm.toggleLike(target)

        assertEquals(listOf(PostId("a") to 7L), likes.toggleCalls)
    }
}
