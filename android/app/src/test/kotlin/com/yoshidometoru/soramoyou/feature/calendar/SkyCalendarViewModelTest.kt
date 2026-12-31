// ⭐️ 空カレンダーの画面の状態の単体テスト
package com.yoshidometoru.soramoyou.feature.calendar

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.repository.CreatedPosts
import com.yoshidometoru.soramoyou.data.repository.DeletedPosts
import com.yoshidometoru.soramoyou.data.repository.SessionState
import com.yoshidometoru.soramoyou.feature.RecordingFeatureAnalytics
import com.yoshidometoru.soramoyou.feature.immediateScope
import com.yoshidometoru.soramoyou.platform.EventName
import com.yoshidometoru.soramoyou.platform.ScreenName
import kotlinx.coroutines.flow.MutableStateFlow
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/**
 * 期待値は iOS の `CalendarDiaryViewModelTests`（Soramoyou/SoramoyouTests/CalendarDiaryViewModelTests.swift）から取る。
 * 偽物の読み込みは、テストが結果を渡すまで待つ。スコープは Unconfined なので、結果を渡すとその場で続きが進む。
 */
class SkyCalendarViewModelTest {

    private val source = FakeOwnCalendarPostsSource()
    private val analytics = RecordingFeatureAnalytics()
    private val online = MutableStateFlow(true)
    private val session = MutableStateFlow<SessionState>(SessionState.SignedIn(Uid("me"), "me@example.com", isAnonymous = false))
    private val created = CreatedPosts()
    private val deleted = DeletedPosts()

    private fun viewModel() = SkyCalendarViewModel(
        source = source,
        analytics = analytics,
        isOnline = online,
        session = session,
        scope = immediateScope(),
        createdPosts = created.events,
        deletedPosts = deleted.events,
        zone = { TOKYO },
    )

    private fun SkyCalendarViewModel.idsOn(date: java.time.LocalDate) = state.value.postsByDay[date]?.map { it.postId.value }

    @Test
    fun `作った時点で 1 回読み、読み終えたら暦日ごとにまとめて読み込み中を外す`() {
        // iOS: CalendarDiaryViewModelTests.swift:16-34
        val vm = viewModel()
        assertEquals(listOf(Uid("me")), source.calls)
        assertTrue(vm.state.value.isLoading)
        assertEquals(CalendarContent.LOADING, calendarContentOf(vm.state.value))

        source.completeLast(post("1", capturedAt = at(2026, 6, 1)))

        assertEquals(listOf("1"), vm.idsOn(day(2026, 6, 1)))
        assertEquals(null, vm.state.value.error)
        assertFalse(vm.state.value.isLoading)
        assertEquals(CalendarContent.MONTH, calendarContentOf(vm.state.value))
    }

    @Test
    fun `失敗したら表を出さず、失敗を記録して表示する`() {
        // iOS: CalendarDiaryViewModelTests.swift:36-52（失敗時は errorMessage を設定し、グルーピングはせず、読み込みは解除）
        val vm = viewModel()

        source.completeLast(AppResult.Err(AppError.PermissionDenied))

        assertEquals(AppError.PermissionDenied, vm.state.value.error)
        assertTrue(vm.state.value.postsByDay.isEmpty())
        assertFalse(vm.state.value.isLoading)
        assertEquals(CalendarContent.ERROR, calendarContentOf(vm.state.value))
        assertEquals(listOf<Pair<AppError, String>>(AppError.PermissionDenied to "SkyCalendarViewModel.load"), analytics.errors)
    }

    @Test
    fun `オフラインで失敗したら、オフラインの表示になる`() {
        val vm = viewModel()
        online.value = false

        source.completeLast(AppResult.Err(AppError.Network))

        assertTrue(vm.state.value.failedWhileOffline)
        assertEquals(CalendarContent.OFFLINE, calendarContentOf(vm.state.value))
    }

    @Test
    fun `再試行したら失敗の表示を消して読み直し、読めたら表を出す`() {
        val vm = viewModel()
        source.completeLast(AppResult.Err(AppError.Network))

        vm.retry()
        assertEquals(CalendarContent.LOADING, calendarContentOf(vm.state.value))
        assertEquals(null, vm.state.value.error)
        source.completeLast(post("1", capturedAt = at(2026, 6, 1)))

        assertEquals(2, source.calls.size)
        assertEquals(CalendarContent.MONTH, calendarContentOf(vm.state.value))
        assertEquals(listOf("1"), vm.idsOn(day(2026, 6, 1)))
    }

    @Test
    fun `投稿が無い月でも表は出す`() {
        // iOS は読み込み中だけ ProgressView で、0 件でも表と空の案内を出す（SkyCalendarDiaryView.swift:135-153）
        val vm = viewModel()

        source.completeLast()

        assertEquals(CalendarContent.MONTH, calendarContentOf(vm.state.value))
        assertTrue(vm.state.value.postsByDay.isEmpty())
    }

    @Test
    fun `自分が投稿したら、読み直さずにその日に入る`() {
        // iOS は .postCreated で読み直す（CalendarDiaryViewModelTests.swift:54-76）。Android は読み直さずに反映する
        val vm = viewModel()
        source.completeLast()

        created.notify(post("1", createdAt = at(2026, 6, 1), capturedAt = at(2026, 6, 1)))

        assertEquals(listOf("1"), vm.idsOn(day(2026, 6, 1)))
        assertEquals(1, source.calls.size)
    }

    @Test
    fun `再編集で同じ投稿を作り直したら、古い中身を置き換える`() {
        val vm = viewModel()
        source.completeLast(post("1", createdAt = at(2026, 6, 1), capturedAt = at(2026, 6, 1), caption = "古い"))

        created.notify(post("1", createdAt = at(2026, 6, 1), capturedAt = at(2026, 6, 1), caption = "新しい"))

        assertEquals(listOf("新しい"), vm.state.value.postsByDay[day(2026, 6, 1)]?.map { it.caption })
    }

    @Test
    fun `自分が消したら、読み直さずにその日から除き、空になった日のキーは残さない`() {
        val vm = viewModel()
        source.completeLast(post("1", capturedAt = at(2026, 6, 1)), post("2", capturedAt = at(2026, 6, 2)))

        deleted.notify(PostId("1"))

        assertEquals(setOf(day(2026, 6, 2)), vm.state.value.postsByDay.keys)
        assertEquals(1, source.calls.size)
    }

    @Test
    fun `読み込みの途中で投稿した分は、読み終えた結果に入る`() {
        val vm = viewModel()

        created.notify(post("made", createdAt = at(2026, 6, 1), capturedAt = at(2026, 6, 1)))
        assertTrue(vm.state.value.postsByDay.isEmpty()) // 読み終えるまでは出さない
        source.completeLast(post("old", capturedAt = at(2026, 5, 31)))

        assertEquals(listOf("made"), vm.idsOn(day(2026, 6, 1)))
        assertEquals(listOf("old"), vm.idsOn(day(2026, 5, 31)))
    }

    @Test
    fun `ログアウトしたら状態を捨て、読んでいる途中の結果も書き戻さない`() {
        val vm = viewModel()

        session.value = SessionState.SignedOut
        source.completeLast(post("1", capturedAt = at(2026, 6, 1)))

        assertTrue(vm.state.value.postsByDay.isEmpty())
        assertFalse(vm.state.value.isLoading)
    }

    @Test
    fun `画面を開いた記録は、sky_calendar_viewed と画面名の空カレンダーの両方`() {
        // iOS: SkyCalendarDiaryView.swift:111-112
        val vm = viewModel()

        vm.onScreenShown()

        assertEquals(listOf(EventName.SKY_CALENDAR_VIEWED), analytics.events.map { it.first })
        assertTrue(analytics.events.single().second.isEmpty(), "項目は付けない（iOS も付けない）")
        assertEquals(listOf(ScreenName.SKY_CALENDAR), analytics.screens)
    }

    @Test
    fun `読み込み中が先、次に失敗、それ以外は表`() {
        assertEquals(CalendarContent.LOADING, calendarContentOf(SkyCalendarUiState(isLoading = true, error = AppError.Network)))
        assertEquals(CalendarContent.OFFLINE, calendarContentOf(SkyCalendarUiState(isLoading = false, error = AppError.Network, failedWhileOffline = true)))
        assertEquals(CalendarContent.ERROR, calendarContentOf(SkyCalendarUiState(isLoading = false, error = AppError.Network)))
        assertEquals(CalendarContent.MONTH, calendarContentOf(SkyCalendarUiState(isLoading = false)))
    }

    @Test
    fun `今日は時間帯つきで持ち、画面がまた前に出たときに日付が変わっていれば進める。読み直しはしない`() {
        // 陽性対照 ⑲ で赤（onResumed の中身を消すと、日付が変わっても今日の輪が前の日のまま）
        var current = at(2026, 6, 30, 23) // 日本の 6/30 23 時
        val vm = SkyCalendarViewModel(
            source = source,
            analytics = analytics,
            isOnline = online,
            session = session,
            scope = immediateScope(),
            zone = { TOKYO },
            now = { current },
        )
        assertEquals(day(2026, 6, 30), vm.today.value)

        // UTC では 6/30 16 時だが、日本では 7/1 1 時（まとめ方と同じ時間帯で数える）
        current = at(2026, 6, 30, 16, zone = java.time.ZoneId.of("UTC"))
        assertEquals(day(2026, 6, 30), vm.today.value, "画面がまた前に出るまでは、前の日のまま")
        vm.onResumed()

        assertEquals(day(2026, 7, 1), vm.today.value)
        assertEquals(1, source.calls.size, "日付だけ進めて、読み直さない")
    }

    @Test
    fun `時間帯が変わっていたら、画面がまた前に出たときに、読み直さずに今日と日ごとのまとめを一緒に替える`() {
        val utc = java.time.ZoneId.of("UTC")
        var zone = TOKYO
        // UTC の 6/1 16 時＝日本の 6/2 1 時（時間帯で暦日が変わる時刻）
        val instant = at(2026, 6, 1, 16, zone = utc)
        val vm = SkyCalendarViewModel(
            source = source,
            analytics = analytics,
            isOnline = online,
            session = session,
            scope = immediateScope(),
            createdPosts = created.events,
            zone = { zone },
            now = { instant },
        )
        source.completeLast(post("1", createdAt = instant, capturedAt = instant))
        assertEquals(setOf(day(2026, 6, 2)), vm.state.value.postsByDay.keys)
        assertEquals(day(2026, 6, 2), vm.today.value)

        // 画面がまた前に出るまでは、今日もまとめも前の時間帯のまま（片方だけが先に替わらない）
        zone = utc
        created.notify(post("2", createdAt = instant, capturedAt = instant))
        assertEquals(setOf(day(2026, 6, 2)), vm.state.value.postsByDay.keys)
        assertEquals(day(2026, 6, 2), vm.today.value)

        vm.onResumed()

        assertEquals(setOf(day(2026, 6, 1)), vm.state.value.postsByDay.keys)
        assertEquals(setOf("1", "2"), vm.idsOn(day(2026, 6, 1))?.toSet())
        assertEquals(day(2026, 6, 1), vm.today.value)
        assertEquals(1, source.calls.size, "まとめをやり直すだけで、読み直さない")
    }

    @Test
    fun `読み込みの途中で時間帯が変わったら、読み終えたときに新しい時間帯でまとめる`() {
        val utc = java.time.ZoneId.of("UTC")
        var zone = TOKYO
        val instant = at(2026, 6, 1, 16, zone = utc)
        val vm = SkyCalendarViewModel(
            source = source,
            analytics = analytics,
            isOnline = online,
            session = session,
            scope = immediateScope(),
            zone = { zone },
            now = { instant },
        )

        zone = utc
        vm.onResumed()
        assertTrue(vm.state.value.postsByDay.isEmpty(), "読み終えるまでは出さない")
        source.completeLast(post("1", createdAt = instant, capturedAt = instant))

        assertEquals(setOf(day(2026, 6, 1)), vm.state.value.postsByDay.keys)
        assertEquals(day(2026, 6, 1), vm.today.value)
    }

    @Test
    fun `開いた日の一覧は、読み込みが済んでその日の投稿が無くなったときだけ閉じる`() {
        // 陽性対照 ⑳ で赤（shouldCloseOpenedDay を常に false にすると、全部消した後に同じ日へ投稿したとき、押していないのに一覧が開く）
        assertTrue(shouldCloseOpenedDay(CalendarContent.MONTH, 0))
        assertFalse(shouldCloseOpenedDay(CalendarContent.MONTH, 1), "投稿が残っていれば閉じない")
        assertFalse(shouldCloseOpenedDay(CalendarContent.LOADING, 0), "プロセスの復元の後、読み終わる前は閉じない")
        assertFalse(shouldCloseOpenedDay(CalendarContent.ERROR, 0), "失敗のあいだは閉じない")
        assertFalse(shouldCloseOpenedDay(CalendarContent.OFFLINE, 0), "オフラインの失敗のあいだは閉じない")
    }
}
