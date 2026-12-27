// ⭐️ 空図鑑の画面の状態の単体テスト
package com.yoshidometoru.soramoyou.feature.zukan

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.model.SkyType
import com.yoshidometoru.soramoyou.contract.model.TimeOfDay
import com.yoshidometoru.soramoyou.data.repository.CreatedPosts
import com.yoshidometoru.soramoyou.data.repository.DeletedPosts
import com.yoshidometoru.soramoyou.data.repository.SessionState
import com.yoshidometoru.soramoyou.feature.RecordingFeatureAnalytics
import com.yoshidometoru.soramoyou.feature.calendar.FakeOwnCalendarPostsSource
import com.yoshidometoru.soramoyou.feature.calendar.TOKYO
import com.yoshidometoru.soramoyou.feature.calendar.at
import com.yoshidometoru.soramoyou.feature.calendar.day
import com.yoshidometoru.soramoyou.feature.calendar.post
import com.yoshidometoru.soramoyou.feature.immediateScope
import com.yoshidometoru.soramoyou.platform.EventName
import com.yoshidometoru.soramoyou.platform.ParamValue
import com.yoshidometoru.soramoyou.platform.ScreenName
import kotlinx.coroutines.flow.MutableStateFlow
import java.time.ZoneId
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** 期待値は iOS の `SkyCollectionViewModelTests` から取り、読み直し・知らせ・ログアウトは空カレンダー（SkyCalendarViewModelTest）にそろえる。 */
class SkyZukanViewModelTest {

    private val source = FakeOwnCalendarPostsSource()
    private val analytics = RecordingFeatureAnalytics()
    private val online = MutableStateFlow(true)
    private val session = MutableStateFlow<SessionState>(SessionState.SignedIn(Uid("me"), "me@example.com", isAnonymous = false))
    private val created = CreatedPosts()
    private val deleted = DeletedPosts()
    private var now = at(2026, 6, 10)
    private var zone: ZoneId = TOKYO

    private fun viewModel() = SkyZukanViewModel(
        source = source,
        analytics = analytics,
        isOnline = online,
        session = session,
        scope = immediateScope(),
        createdPosts = created.events,
        deletedPosts = deleted.events,
        zone = { zone },
        now = { now },
    )

    @Test
    fun `作った時点で1回読み、読み終えたら集計と連続日数を出す`() {
        val vm = viewModel()
        assertEquals(listOf(Uid("me")), source.calls)
        assertEquals(ZukanContent.LOADING, zukanContentOf(vm.state.value))

        source.completeLast(
            post("1", createdAt = at(2026, 6, 10)).copy(skyType = SkyType.CLEAR, timeOfDay = TimeOfDay.MORNING),
            post("2", createdAt = at(2026, 6, 9)).copy(skyType = SkyType.SUNSET, timeOfDay = TimeOfDay.EVENING),
        )

        val state = vm.state.value
        assertEquals(ZukanContent.COLLECTION, zukanContentOf(state))
        assertEquals(2, state.collection.totalPosts)
        assertEquals(setOf(SkyType.CLEAR, SkyType.SUNSET), state.collection.skyTypes)
        assertEquals(2, state.streak.currentStreak)
        assertEquals(day(2026, 6, 10), state.today)
    }

    @Test
    fun `連続日数は投稿日で数え、連続のバッジには過去最長を使う`() {
        val vm = viewModel()

        // 投稿日は 6/1〜6/3 の 3 日連続（今は途切れている）。撮影日はどれも同じ日
        source.completeLast(*Array(3) { post("$it", createdAt = at(2026, 6, 1 + it), capturedAt = at(2026, 1, 1)) })

        val state = vm.state.value
        assertEquals(0, state.streak.currentStreak)
        assertEquals(3, state.collection.longestStreak)
        assertTrue(SkyBadge.STREAK_3.isUnlocked(state.collection))
        assertEquals(setOf(day(2026, 6, 1), day(2026, 6, 2), day(2026, 6, 3)), state.streak.postedDays)
        assertEquals(setOf(Season.WINTER), state.collection.seasons, "季節は撮影日で決める")
    }

    @Test
    fun `投稿が0件なら、空の案内を出す`() {
        val vm = viewModel()

        source.completeLast()

        assertEquals(ZukanContent.EMPTY, zukanContentOf(vm.state.value))
    }

    @Test
    fun `失敗したら記録して再試行の表示を出し、図鑑を見たことにはしない`() {
        val vm = viewModel()

        source.completeLast(AppResult.Err(AppError.PermissionDenied))

        assertEquals(ZukanContent.ERROR, zukanContentOf(vm.state.value))
        assertEquals(0, vm.state.value.collection.totalPosts)
        assertEquals(listOf<Pair<AppError, String>>(AppError.PermissionDenied to "SkyZukanViewModel.load"), analytics.errors)
        assertTrue(analytics.events.isEmpty())
    }

    @Test
    fun `オフラインで失敗したらオフラインの表示になり、再試行で読めたら図鑑を出す`() {
        val vm = viewModel()
        online.value = false
        source.completeLast(AppResult.Err(AppError.Network))
        assertEquals(ZukanContent.OFFLINE, zukanContentOf(vm.state.value))

        vm.retry()
        assertEquals(ZukanContent.LOADING, zukanContentOf(vm.state.value))
        source.completeLast(post("1", createdAt = at(2026, 6, 10)))

        assertEquals(ZukanContent.COLLECTION, zukanContentOf(vm.state.value))
        assertEquals(2, source.calls.size)
        assertEquals(1, analytics.events.size)
    }

    @Test
    fun `見た記録は、読み込みに成功したときに枚数と達成したバッジの数を付けて1回だけ送る`() {
        val vm = viewModel()
        assertTrue(analytics.events.isEmpty(), "読み終えるまでは送らない")

        // 達成するのは first_sky・sunset_hunter・streak_3 の 3 つ（連続の分も数えた後の数）
        source.completeLast(*Array(3) { post("$it", createdAt = at(2026, 6, 8 + it, 18)).copy(skyType = SkyType.SUNSET) })
        val expected = EventName.SKY_ZUKAN_VIEWED to mapOf<String, ParamValue>("total_posts" to ParamValue.L(3), "unlocked_badges" to ParamValue.L(3))
        assertEquals(listOf(expected), analytics.events)

        // 知らせの反映と、日付が変わった後の数え直しでは送らない
        created.notify(post("new", createdAt = at(2026, 6, 10)))
        deleted.notify(PostId("0"))
        now = at(2026, 6, 11)
        vm.onResumed()
        assertEquals(1, analytics.events.size)
    }

    @Test
    fun `画面を開いた記録は、画面名の空図鑑だけ`() {
        val vm = viewModel()

        vm.onScreenShown()

        assertEquals(listOf(ScreenName.SKY_ZUKAN), analytics.screens)
        assertTrue(analytics.events.isEmpty())
    }

    @Test
    fun `作った・消した投稿は、読み直さずに反映する`() {
        val vm = viewModel()
        source.completeLast()

        created.notify(post("1", createdAt = at(2026, 6, 10)).copy(skyType = SkyType.STORM))
        assertEquals(setOf(SkyType.STORM), vm.state.value.collection.skyTypes)
        assertTrue(vm.state.value.streak.didPostToday)

        deleted.notify(PostId("1"))
        assertEquals(ZukanContent.EMPTY, zukanContentOf(vm.state.value))
        assertEquals(1, source.calls.size)
    }

    @Test
    fun `読み込みの途中で投稿した分は、読み終えた結果に入る`() {
        val vm = viewModel()

        created.notify(post("made", createdAt = at(2026, 6, 10)).copy(skyType = SkyType.STORM))
        assertEquals(0, vm.state.value.collection.totalPosts, "読み終えるまでは出さない")
        source.completeLast(post("old", createdAt = at(2026, 6, 9)).copy(skyType = SkyType.CLEAR))

        val state = vm.state.value
        assertEquals(2, state.collection.totalPosts)
        assertEquals(setOf(SkyType.STORM, SkyType.CLEAR), state.collection.skyTypes)
        assertEquals(2, state.streak.currentStreak)
    }

    @Test
    fun `画面がまた前に出たとき、日付が変わっていれば読み直さずに今日と連続日数を進める`() {
        val vm = viewModel()
        source.completeLast(post("1", createdAt = at(2026, 6, 10)))
        assertTrue(vm.state.value.streak.didPostToday)

        now = at(2026, 6, 12)
        assertEquals(day(2026, 6, 10), vm.state.value.today, "画面がまた前に出るまでは、前の日のまま")
        vm.onResumed()

        assertEquals(day(2026, 6, 12), vm.state.value.today)
        assertEquals(0, vm.state.value.streak.currentStreak)
        assertEquals(1, source.calls.size)
    }

    @Test
    fun `時間帯が変わっていたら、今日・投稿日・季節・時間帯をまとめて数え直す`() {
        val utc = ZoneId.of("UTC")
        // UTC の 5/31 16 時＝日本の 6/1 1 時
        now = at(2026, 5, 31, 16, zone = utc)
        val vm = viewModel()
        source.completeLast(post("1", createdAt = now))
        assertEquals(day(2026, 6, 1), vm.state.value.today)
        assertEquals(setOf(Season.SUMMER), vm.state.value.collection.seasons)

        zone = utc
        vm.onResumed()

        val state = vm.state.value
        assertEquals(day(2026, 5, 31), state.today)
        assertEquals(setOf(day(2026, 5, 31)), state.streak.postedDays)
        assertEquals(setOf(Season.SPRING), state.collection.seasons)
        assertEquals(setOf(TimeOfDay.AFTERNOON), state.collection.timesOfDay)
    }

    @Test
    fun `ログアウトしたら状態を捨て、読んでいる途中の結果も書き戻さない`() {
        val vm = viewModel()

        session.value = SessionState.SignedOut
        source.completeLast(post("1", createdAt = at(2026, 6, 10)))

        assertEquals(0, vm.state.value.collection.totalPosts)
        assertFalse(vm.state.value.isLoading)
        assertTrue(analytics.events.isEmpty())
    }
}
