// ⭐️ ホームの連続日数と「◯年前の今日の空」の状態の単体テスト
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
import com.yoshidometoru.soramoyou.platform.ParamValue
import kotlinx.coroutines.flow.MutableStateFlow
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * 「今」は 2026-06-04 12:00（日本）に固定する。投稿は、iOS のテスト（OnThisDayServiceTests.swift・SkyStreakCalculatorTests.swift）と
 * 同じ日付の組み立てを使う。偽物の読み込みは、テストが結果を渡すまで待つ（[FakeOwnCalendarPostsSource]）。
 * スコープは Unconfined なので、結果を渡すとその場で続きが進む。
 */
class CalendarHomeViewModelTest {

    private val source = FakeOwnCalendarPostsSource()
    private val analytics = RecordingFeatureAnalytics()
    private val session = MutableStateFlow<SessionState>(SessionState.SignedIn(Uid("me"), "me@example.com", isAnonymous = false))
    private val created = CreatedPosts()
    private val deleted = DeletedPosts()

    /** 「今」。日付またぎのテストだけが進める。 */
    private var currentTime = at(2026, 6, 4)

    private fun viewModel() = CalendarHomeViewModel(
        source = source,
        analytics = analytics,
        session = session,
        scope = immediateScope(),
        createdPosts = created.events,
        deletedPosts = deleted.events,
        now = { currentTime },
        zone = { TOKYO },
    )

    // ── 1 回だけ読む（連続日数と過去の今日の 2 つの口が、同じ ViewModel を共有する）──

    @Test
    fun `同じ更新の回数が 2 つの口から届いても、読むのは 1 回`() {
        val vm = viewModel()

        vm.onHomeShown(0) // 連続日数の口
        vm.onHomeShown(0) // 過去の今日の口

        assertEquals(listOf(Uid("me")), source.calls)
    }

    @Test
    fun `更新の回数が増えたら読み直す。2 つの口から届いても合わせて 1 回`() {
        val vm = viewModel()
        vm.onHomeShown(0)
        vm.onHomeShown(0)

        vm.onHomeShown(1)
        vm.onHomeShown(1)

        assertEquals(2, source.calls.size)
    }

    @Test
    fun `回転や戻りで同じ数がまた届いても、読み直さない`() {
        val vm = viewModel()
        vm.onHomeShown(3)
        source.completeLast(post("a", createdAt = at(2026, 6, 4)))

        vm.onHomeShown(3)

        assertEquals(1, source.calls.size)
    }

    // ── ホームがまた前に出たとき（日付またぎ・失敗後の読み直し）──

    @Test
    fun `日付が変わってホームへ戻ったら、読み直さずに連続日数と過去の今日を今日の日付で計算し直す`() {
        // 陽性対照 ⑯ で赤（onResumed の publish() を消すと、夜をまたいでも前の日のまま）
        val vm = viewModel()
        vm.onHomeShown(0)
        source.completeLast(
            post("today", createdAt = at(2026, 6, 4, 8)),
            post("lastYear", createdAt = at(2025, 6, 4)),
        )
        assertTrue(vm.state.value.streak.didPostToday, "前提: 6/4 には今日の投稿がある")
        assertEquals(1, vm.state.value.memories.size, "前提: 6/4 には去年の今日がある")

        currentTime = at(2026, 6, 5)
        vm.onResumed()

        assertEquals(1, vm.state.value.streak.currentStreak, "昨日（6/4）まで続いている")
        assertEquals(false, vm.state.value.streak.didPostToday, "今日（6/5）はまだ投稿していない")
        assertTrue(vm.state.value.memories.isEmpty(), "6/5 に当たる去年の投稿は無い")
        assertEquals(1, source.calls.size, "1000 件は読み直さない")

        currentTime = at(2026, 6, 7)
        vm.onResumed()

        assertEquals(0, vm.state.value.streak.currentStreak, "2 日以上空いたら連続は切れる")
    }

    @Test
    fun `日付が変わってホームへ戻ったとき、同じ更新の回数が 2 つの口から届いても計算し直す`() {
        // LaunchedEffect の onHomeShown も同じ数で届く。回転で作り直された後の戻りも、計算だけをやり直す
        val vm = viewModel()
        vm.onHomeShown(0)
        source.completeLast(post("today", createdAt = at(2026, 6, 4, 8)))

        currentTime = at(2026, 6, 5)
        vm.onHomeShown(0)
        vm.onHomeShown(0)

        assertEquals(false, vm.state.value.streak.didPostToday)
        assertEquals(1, source.calls.size)
    }

    @Test
    fun `同じ日のうちにホームへ戻っても、読み直さず、状態もそのまま`() {
        val vm = viewModel()
        vm.onHomeShown(0)
        source.completeLast(post("today", createdAt = at(2026, 6, 4, 8)))
        val before = vm.state.value

        vm.onResumed()
        vm.onResumed()

        assertEquals(before, vm.state.value)
        assertEquals(1, source.calls.size)
    }

    @Test
    fun `最初の読み込みが失敗したら、同じ数でホームへ戻ったときに 1 回だけ読み直す。2 つの口から続けて来ても 1 回`() {
        // 陽性対照 ⑰ で赤（失敗の枝の needsReload = true を消すと、引っ張って更新するまでカードが出ない）
        val vm = viewModel()
        vm.onHomeShown(0)
        source.completeLast(AppResult.Err(AppError.Network))
        assertEquals(CalendarHomeUiState(), vm.state.value)

        vm.onResumed() // 連続日数の口
        vm.onResumed() // 過去の今日の口

        assertEquals(2, source.calls.size, "失敗の後の戻りで、読みに行くのは 1 回だけ")
        source.completeLast(post("today", createdAt = at(2026, 6, 4, 8)))
        assertEquals(1, vm.state.value.streak.currentStreak)

        vm.onResumed()
        vm.onHomeShown(0)

        assertEquals(2, source.calls.size, "読めた後は、同じ数で戻っても読み直さない")
    }

    @Test
    fun `読み直しも失敗したら、次に戻ったときにまた読み直す`() {
        val vm = viewModel()
        vm.onHomeShown(0)
        source.completeLast(AppResult.Err(AppError.Network))
        vm.onResumed()
        source.completeLast(AppResult.Err(AppError.Network))

        vm.onHomeShown(0) // タブで戻った（同じ数）

        assertEquals(3, source.calls.size)
    }

    @Test
    fun `失敗の後の読み直しが進んでいる間に戻ってきても、重ねて読まない`() {
        // 陽性対照 ⑱ で赤（refresh の needsReload = false を消すと、2 回目の戻りで読み込みが重なる）
        val vm = viewModel()
        vm.onHomeShown(0)
        source.completeLast(AppResult.Err(AppError.Network))
        vm.onResumed()
        assertEquals(2, source.calls.size)

        vm.onResumed()

        assertEquals(2, source.calls.size)
    }

    // ── 表示するもの ──

    @Test
    fun `読んだ投稿から、連続日数と過去の今日を出す`() {
        val vm = viewModel()
        vm.onHomeShown(0)

        source.completeLast(
            post("today", createdAt = at(2026, 6, 4, 8), capturedAt = at(2026, 6, 4, 8)),
            post("yesterday", createdAt = at(2026, 6, 3)),
            // 去年の今日（撮影日が一致。投稿日は別）
            post("lastYear", createdAt = at(2025, 1, 1), capturedAt = at(2025, 6, 4)),
        )

        val state = vm.state.value
        assertEquals(2, state.streak.currentStreak)
        assertTrue(state.streak.didPostToday)
        assertEquals(listOf("lastYear"), state.memories.map { it.post.postId.value })
        assertEquals(1, state.memories.single().yearsAgo)
    }

    @Test
    fun `読み終えるまでは何も出さない`() {
        val vm = viewModel()

        vm.onHomeShown(0)

        assertEquals(CalendarHomeUiState(), vm.state.value)
    }

    @Test
    fun `読み直している間は、前の結果を出し続ける`() {
        val vm = viewModel()
        vm.onHomeShown(0)
        source.completeLast(post("today", createdAt = at(2026, 6, 4)))

        vm.onHomeShown(1)

        assertEquals(1, vm.state.value.streak.currentStreak)
    }

    // ── 知らせの反映（読み直さない）──

    @Test
    fun `自分が投稿したら、読み直さずに連続日数が増える`() {
        val vm = viewModel()
        vm.onHomeShown(0)
        source.completeLast(post("yesterday", createdAt = at(2026, 6, 3)))
        assertEquals(false, vm.state.value.streak.didPostToday)

        created.notify(post("today", createdAt = at(2026, 6, 4, 9)))

        assertEquals(2, vm.state.value.streak.currentStreak)
        assertTrue(vm.state.value.streak.didPostToday)
        assertEquals(1, source.calls.size)
    }

    @Test
    fun `自分が消したら、読み直さずに連続日数と過去の今日から除く`() {
        val vm = viewModel()
        vm.onHomeShown(0)
        source.completeLast(
            post("today", createdAt = at(2026, 6, 4)),
            post("lastYear", createdAt = at(2025, 6, 4)),
        )

        deleted.notify(PostId("today"))
        deleted.notify(PostId("lastYear"))

        assertEquals(SkyStreakState.EMPTY, vm.state.value.streak)
        assertTrue(vm.state.value.memories.isEmpty())
        assertEquals(1, source.calls.size)
    }

    @Test
    fun `読み直しの途中で投稿した分は、読み直しの結果が前の状態でも消えない`() {
        val vm = viewModel()
        vm.onHomeShown(0)
        source.completeLast(post("old", createdAt = at(2026, 6, 3)))
        vm.onHomeShown(1) // 読み直し中

        created.notify(post("made", createdAt = at(2026, 6, 4, 9)))
        source.completeLast(post("old", createdAt = at(2026, 6, 3))) // サーバーの結果には、まだ入っていない

        assertEquals(2, vm.state.value.streak.currentStreak)
    }

    @Test
    fun `最初の読み込みが終わる前に投稿しても、読み終えた後に入る`() {
        val vm = viewModel()
        vm.onHomeShown(0)

        created.notify(post("made", createdAt = at(2026, 6, 4, 9)))
        assertEquals(CalendarHomeUiState(), vm.state.value) // 読み終えるまでは、一部だけで数を出さない
        source.completeLast(post("old", createdAt = at(2026, 6, 3)))

        assertEquals(2, vm.state.value.streak.currentStreak)
    }

    // ── 失敗・ログアウト ──

    @Test
    fun `読めなかったらカードを出さず、失敗を記録する`() {
        val vm = viewModel()
        vm.onHomeShown(0)
        source.completeLast(post("today", createdAt = at(2026, 6, 4)))
        assertEquals(1, vm.state.value.streak.currentStreak)

        vm.onHomeShown(1)
        source.completeLast(AppResult.Err(AppError.Network))

        assertEquals(CalendarHomeUiState(), vm.state.value)
        assertEquals(listOf<Pair<AppError, String>>(AppError.Network to "CalendarHomeViewModel.load"), analytics.errors)
    }

    @Test
    fun `読めなかった間は、知らせを受けても一部だけで数を出さず、次に読めたときに出す`() {
        val vm = viewModel()
        vm.onHomeShown(0)
        source.completeLast(AppResult.Err(AppError.Network))

        created.notify(post("made", createdAt = at(2026, 6, 4, 9)))
        assertEquals(CalendarHomeUiState(), vm.state.value) // 一覧が読めていないので、1 件だけで「1 日連続」とは出さない
        vm.onHomeShown(1)
        // 投稿はサーバーに書いた後に知らせるので、後から始めた読み込みの結果には入っている
        source.completeLast(post("old", createdAt = at(2026, 6, 3)), post("made", createdAt = at(2026, 6, 4, 9)))

        assertEquals(2, vm.state.value.streak.currentStreak)
    }

    @Test
    fun `前の読み込みの結果は、新しい読み込みが始まっていたら捨てる`() {
        val vm = viewModel()
        vm.onHomeShown(0)
        vm.onHomeShown(1)

        source.pending[0].complete(AppResult.Ok(listOf(post("stale", createdAt = at(2026, 6, 4)))))
        assertEquals(CalendarHomeUiState(), vm.state.value)
        source.pending[1].complete(AppResult.Ok(listOf(post("fresh", createdAt = at(2026, 6, 3)))))

        assertEquals(1, vm.state.value.streak.currentStreak)
        assertEquals(false, vm.state.value.streak.didPostToday)
    }

    @Test
    fun `ログアウトしたら状態を捨て、読んでいる途中の結果も書き戻さない`() {
        val vm = viewModel()
        vm.onHomeShown(0)
        source.completeLast(post("today", createdAt = at(2026, 6, 4)))
        vm.onHomeShown(1)

        session.value = SessionState.SignedOut
        source.completeLast(post("today", createdAt = at(2026, 6, 4)))

        assertEquals(CalendarHomeUiState(), vm.state.value)
    }

    @Test
    fun `ログインしていないあいだは読まず、ログインしたあとの同じ数で読める`() {
        session.value = SessionState.Loading
        val vm = viewModel()

        vm.onHomeShown(0)
        assertTrue(source.calls.isEmpty())
        session.value = SessionState.SignedIn(Uid("me"), null, isAnonymous = false)
        vm.onHomeShown(0)

        assertEquals(1, source.calls.size)
    }

    // ── 計測 ──

    @Test
    fun `連続日数のカードを押したら、連続日数を付けて streak_chip_tapped を送る`() {
        // iOS: HomeView.swift:440-442（項目は current_streak だけ）
        val vm = viewModel()
        vm.onHomeShown(0)
        source.completeLast(post("a", createdAt = at(2026, 6, 3)), post("b", createdAt = at(2026, 6, 4)))

        vm.onStreakChipTapped()

        assertEquals(listOf(EventName.STREAK_CHIP_TAPPED to mapOf<String, ParamValue>("current_streak" to ParamValue.L(2))), analytics.events)
    }
}
