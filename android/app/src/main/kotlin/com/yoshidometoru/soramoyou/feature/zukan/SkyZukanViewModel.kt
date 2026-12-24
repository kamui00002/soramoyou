// ⭐️ 空図鑑の画面の状態：自分の投稿を 1 回読んで、集めた空と連続日数を出す（iOS: ViewModels/SkyCollectionViewModel.swift）
package com.yoshidometoru.soramoyou.feature.zukan

import androidx.lifecycle.ViewModel
import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.data.repository.SessionState
import com.yoshidometoru.soramoyou.feature.calendar.OwnCalendarPostsSource
import com.yoshidometoru.soramoyou.feature.calendar.OwnPostsBook
import com.yoshidometoru.soramoyou.feature.calendar.SkyStreakCalculator
import com.yoshidometoru.soramoyou.feature.calendar.SkyStreakState
import com.yoshidometoru.soramoyou.platform.AnalyticsFacade
import com.yoshidometoru.soramoyou.platform.EventName
import com.yoshidometoru.soramoyou.platform.ParamValue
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
 * 空図鑑の画面の状態。
 *
 * @property today [streak] を数えたときの今日の暦日。月の表の今日の輪と、次の月へ進めるかの基準。
 * @property isLoading 読み込み中（最初の表示・再試行）。
 * @property error 直前の読み込みの失敗。次を始めたら消す。
 * @property failedWhileOffline [error] が起きた時点でオフラインだったか。
 */
data class SkyZukanUiState(
    val today: LocalDate,
    val collection: SkyCollection = SkyCollection(),
    val streak: SkyStreakState = SkyStreakState.EMPTY,
    val isLoading: Boolean = true,
    val error: AppError? = null,
    val failedWhileOffline: Boolean = false,
)

/** 空図鑑の画面に出す表示。[EMPTY] は投稿が 0 件（案内と「まだ空を集めていません」だけ）。 */
enum class ZukanContent { LOADING, ERROR, OFFLINE, EMPTY, COLLECTION }

/** [state] のときに出す表示。読み込み中が先、次に失敗（オフラインだったかで分ける）、それ以外は投稿の有無で分ける。 */
fun zukanContentOf(state: SkyZukanUiState): ZukanContent = when {
    state.isLoading -> ZukanContent.LOADING
    state.error != null -> if (state.failedWhileOffline) ZukanContent.OFFLINE else ZukanContent.ERROR
    state.collection.totalPosts == 0 -> ZukanContent.EMPTY
    else -> ZukanContent.COLLECTION
}

/**
 * 空図鑑の画面の ViewModel。読み込みと知らせの扱いは、空カレンダー（SkyCalendarViewModel）と同じ。
 *
 * - 読み込みは、作ったときに 1 回。回転・タブの行き来では読み直さない。再試行は失敗の表示から
 * - 自分が作った・消した投稿は、知らせを受けて、読み直さずに反映する（[OwnPostsBook]）
 * - ログアウトしたら状態を捨て、読んでいる途中の結果も書き戻さない
 * - 今日・連続日数・季節・時間帯は、[publish] のたびに同じ「今」と同じ時間帯でまとめて数える（片方だけ替わって食い違わないように）。
 *   画面がまた前に出たとき（[onResumed]）、暦日か時間帯が変わっていれば数え直す
 * - `sky_zukan_viewed` は、読み込みに成功したときだけ送る（iOS と同じ）。知らせの反映や数え直しでは送らない
 */
class SkyZukanViewModel(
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

    private val mutableState = MutableStateFlow(SkyZukanUiState(today = currentKey().first))

    val state: StateFlow<SkyZukanUiState> = mutableState.asStateFlow()

    private val book = OwnPostsBook()

    /** 読み直すたび（とログアウト）に 1 進める。始めたときの値と違えば、その結果は捨てる。 */
    private var generation = 0L

    /** 読み込みが成功して、[book] の中身を出してよいか。 */
    private var loaded = false

    /** 最後に数えたときの暦日と時間帯。変わっていなければ [onResumed] は数え直さない。 */
    private var publishedKey: Pair<LocalDate, ZoneId>? = null

    init {
        session
            .filter { it == SessionState.SignedOut }
            .onEach {
                generation++
                loaded = false
                book.clear()
                mutableState.update { SkyZukanUiState(today = it.today, isLoading = false) }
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

    /** 画面名「空図鑑」を送る（iOS: SkyZukanView.swift の `.task`）。呼ぶのは、戻る履歴の 1 枚ごとに 1 回。 */
    fun onScreenShown() {
        analytics.logScreen(ScreenName.SKY_ZUKAN)
    }

    /** 画面がまた前に出た。暦日か時間帯が変わっていれば、読み直さずに数え直す。 */
    fun onResumed() {
        if (publishedKey != currentKey()) publish()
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
                    // 中身を先に埋めてから読み込み中を外す（0 件の案内が一瞬出ないように）
                    publish()
                    mutableState.update { it.copy(isLoading = false) }
                    logViewed()
                }
                is AppResult.Err -> {
                    analytics.logError(result.error, CONTEXT)
                    loaded = false
                    mutableState.update {
                        SkyZukanUiState(today = it.today, isLoading = false, error = result.error, failedWhileOffline = !isOnline.value)
                    }
                }
            }
        }
    }

    /** いまの一覧から数え直す。読めていないあいだは出さない。 */
    private fun publish() {
        if (!loaded) return
        val instant = now()
        val timeZone = zone()
        val date = instant.atZone(timeZone).toLocalDate()
        val streak = SkyStreakCalculator.calculate(book.posts, instant, timeZone)
        val collection = SkyCollectionAggregator.aggregate(book.posts, timeZone, streak.longestStreak)
        publishedKey = date to timeZone
        mutableState.update { it.copy(today = date, streak = streak, collection = collection) }
    }

    /** 図鑑を見た記録（iOS: SkyCollectionViewModel.swift の `sky_zukan_viewed`）。 */
    private fun logViewed() {
        val collection = mutableState.value.collection
        analytics.logEvent(
            EventName.SKY_ZUKAN_VIEWED,
            mapOf(
                "total_posts" to ParamValue.L(collection.totalPosts.toLong()),
                "unlocked_badges" to ParamValue.L(SkyBadge.entries.count { it.isUnlocked(collection) }.toLong()),
            ),
        )
    }

    /** いまの暦日と時間帯。 */
    private fun currentKey(): Pair<LocalDate, ZoneId> {
        val timeZone = zone()
        return now().atZone(timeZone).toLocalDate() to timeZone
    }

    private companion object {
        const val CONTEXT = "SkyZukanViewModel.load"
    }
}
