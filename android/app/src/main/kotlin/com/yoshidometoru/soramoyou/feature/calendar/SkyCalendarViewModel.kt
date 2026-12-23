// ⭐️ 空カレンダーの画面の状態：自分の投稿を読んで暦日ごとにまとめる（iOS: ViewModels/CalendarDiaryViewModel.swift の本人用）
package com.yoshidometoru.soramoyou.feature.calendar

import androidx.lifecycle.ViewModel
import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.data.repository.SessionState
import com.yoshidometoru.soramoyou.platform.AnalyticsFacade
import com.yoshidometoru.soramoyou.platform.EventName
import com.yoshidometoru.soramoyou.platform.ScreenName
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.launchIn
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

/**
 * 空カレンダーの画面の状態。
 *
 * @property postsByDay 暦日ごとの投稿（新しい順）。投稿が無い日はキーが無い。
 * @property isLoading 読み込み中（最初の表示・再試行）。
 * @property error 直前の読み込みの失敗。次を始めたら消す。
 * @property failedWhileOffline [error] が起きた時点でオフラインだったか（OfflineContent を出すのはこのときだけ）。
 */
data class SkyCalendarUiState(
    val postsByDay: Map<LocalDate, List<PostView>> = emptyMap(),
    val isLoading: Boolean = true,
    val error: AppError? = null,
    val failedWhileOffline: Boolean = false,
)

/** 空カレンダーの画面に出す表示。 */
enum class CalendarContent { LOADING, ERROR, OFFLINE, MONTH }

/** [state] のときに出す表示。読み込み中が先、次に失敗（オフラインだったかで分ける）、それ以外は月の表。 */
fun calendarContentOf(state: SkyCalendarUiState): CalendarContent = when {
    state.isLoading -> CalendarContent.LOADING
    state.error != null -> if (state.failedWhileOffline) CalendarContent.OFFLINE else CalendarContent.ERROR
    else -> CalendarContent.MONTH
}

/**
 * 開いた日の一覧を閉じてよいか。読み込みが済んで（月の表を出せる状態で）、その日の投稿が [openedDayPostCount] 件に減っていれば閉じる。
 * 読み込み中・失敗のあいだは閉じない（プロセスの復元の後は、読み終わるまで投稿が見えないだけ）。
 */
fun shouldCloseOpenedDay(content: CalendarContent, openedDayPostCount: Int): Boolean =
    content == CalendarContent.MONTH && openedDayPostCount == 0

/**
 * 空カレンダーの画面の ViewModel。iOS の `CalendarDiaryViewModel`（本人用だけ。他人の空カレンダーは作らない）を写し、次の点だけ変える。
 *
 * - 読み込みは、作ったときに 1 回。回転・詳細から戻る・タブの行き来では読み直さない（ViewModel が残るため）。再試行は失敗の表示から
 * - 自分が作った・消した投稿は、知らせを受けて、読み直さずに反映する（[OwnPostsBook]。iOS は作った知らせで読み直す）
 * - 取得の失敗は、ここで記録して画面に出す（iOS は警告の表示と記録）
 * - 画面を開いたことの記録は [onScreenShown]（呼ぶのは、戻る履歴の 1 枚ごとに 1 回）
 * - ログアウトしたら状態を捨て、読んでいる途中の結果も書き戻さない
 * - 「今日」は [today] に持つ。画面が時計を直に読むと、開いたまま日付が変わっても今日の輪と「次の月」が前の日のままになる。
 *   [onResumed]（画面がまた前に出たとき）で取り直す
 * - 「今日」と日ごとのまとめは、いつも同じ時間帯（[currentZone]）で数える。端末の時間帯が変わっていたら、[onResumed] で両方を一緒に替える
 *   （片方だけ替えると、今日の輪と写真の並ぶ日が食い違う）
 *
 * @param isOnline 失敗した時点で接続が無かったかを残すのに使う（画面の OfflineContent の出し分け）。
 */
class SkyCalendarViewModel(
    private val source: OwnCalendarPostsSource,
    private val analytics: AnalyticsFacade,
    val isOnline: StateFlow<Boolean>,
    private val session: StateFlow<SessionState>,
    private val scope: CoroutineScope,
    createdPosts: Flow<PostView> = emptyFlow(),
    deletedPosts: Flow<PostId> = emptyFlow(),
    private val zone: () -> ZoneId = { ZoneId.systemDefault() },
    private val now: () -> Instant = { Instant.now() },
) : ViewModel(scope) {

    private val mutableState = MutableStateFlow(SkyCalendarUiState())

    val state: StateFlow<SkyCalendarUiState> = mutableState.asStateFlow()

    /** 「今日」と日ごとのまとめに使っている時間帯。替えるのは [onResumed] だけ。 */
    private var currentZone: ZoneId = zone()

    private val mutableToday = MutableStateFlow(currentDate())

    /** 今日の暦日（[currentZone] の時間帯で）。今日の輪・読み上げの「今日」・次の月へ進めるかの基準。 */
    val today: StateFlow<LocalDate> = mutableToday.asStateFlow()

    private val book = OwnPostsBook()

    private var generation = 0L

    /** 読み込みが成功して、[book] の中身を出してよいか。 */
    private var loaded = false

    init {
        session
            .filter { it == SessionState.SignedOut }
            .onEach {
                generation++
                loaded = false
                book.clear()
                mutableState.value = SkyCalendarUiState(isLoading = false)
            }
            .launchIn(scope)
        createdPosts.onEach { post ->
            book.created(post)
            publish()
        }.launchIn(scope)
        deletedPosts.onEach { postId ->
            book.deleted(postId)
            publish()
        }.launchIn(scope)
        refresh()
    }

    /**
     * 自分の空カレンダーを開いた記録（iOS: SkyCalendarDiaryView.swift:111-112）。イベント `sky_calendar_viewed` と画面名「空カレンダー」の両方。
     * 2 つは役割が違う（前者は機能別の既存の数・後者は全画面の画面計測）ので、iOS と同じく併せて送る。
     */
    fun onScreenShown() {
        analytics.logEvent(EventName.SKY_CALENDAR_VIEWED)
        analytics.logScreen(ScreenName.SKY_CALENDAR)
    }

    /** 画面がまた前に出た（アプリに戻った・詳細から戻った）。日付が変わっていれば [today] を進め、時間帯が変わっていれば日ごとのまとめもやり直す。読み直しはしない。 */
    fun onResumed() {
        val latestZone = zone()
        val zoneChanged = latestZone != currentZone
        currentZone = latestZone
        mutableToday.value = currentDate()
        if (zoneChanged) publish()
    }

    /** 失敗の表示の「再試行」。もう一度読む。 */
    fun retry() = refresh()

    private fun refresh() {
        val uid = (session.value as? SessionState.SignedIn)?.uid
        if (uid == null) {
            mutableState.update { it.copy(isLoading = false) }
            return
        }
        val gen = ++generation
        book.beginRefresh()
        mutableState.update { it.copy(isLoading = true, error = null, failedWhileOffline = false) }
        scope.launch {
            val result = source.load(uid)
            if (gen != generation) return@launch
            when (result) {
                is AppResult.Ok -> {
                    book.replaceWith(result.value)
                    loaded = true
                    // 表を先に埋めてから読み込み中を外す（空の表が一瞬出ないように）
                    publish()
                    mutableState.update { it.copy(isLoading = false, error = null, failedWhileOffline = false) }
                }
                is AppResult.Err -> {
                    analytics.logError(result.error, CONTEXT)
                    loaded = false
                    mutableState.update {
                        it.copy(isLoading = false, error = result.error, failedWhileOffline = !isOnline.value, postsByDay = emptyMap())
                    }
                }
            }
        }
    }

    private fun currentDate(): LocalDate = now().atZone(currentZone).toLocalDate()

    /** いまの一覧を暦日ごとにまとめ直す。読めていないあいだは出さない。 */
    private fun publish() {
        if (!loaded) return
        val grouped = CalendarDiaryService.groupByDay(book.posts, currentZone)
        mutableState.update { it.copy(postsByDay = grouped) }
    }

    private companion object {
        const val CONTEXT = "SkyCalendarViewModel.load"
    }
}
