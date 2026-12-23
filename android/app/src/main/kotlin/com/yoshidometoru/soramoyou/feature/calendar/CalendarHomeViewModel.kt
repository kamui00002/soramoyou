// ⭐️ ホームの「◯日連続」と「◯年前の今日の空」の状態：自分の投稿を 1 回読んで、2 枚のカードに配る（iOS: ViewModels/OnThisDayViewModel.swift）
package com.yoshidometoru.soramoyou.feature.calendar

import androidx.lifecycle.ViewModel
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.data.repository.SessionState
import com.yoshidometoru.soramoyou.platform.AnalyticsFacade
import com.yoshidometoru.soramoyou.platform.EventName
import com.yoshidometoru.soramoyou.platform.ParamValue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.launchIn
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.launch
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

/**
 * ホームの 2 枚のカードに出すもの。
 *
 * @property streak 連続日数。読めなかった・投稿が無いときは [SkyStreakState.EMPTY]（カードは出さない）。
 * @property memories 今日と同じ月日の過去の投稿（新しい年の順）。無ければ空（カードは出さない）。
 */
data class CalendarHomeUiState(
    val streak: SkyStreakState = SkyStreakState.EMPTY,
    val memories: List<OnThisDayMemory> = emptyList(),
)

/**
 * ホームの連続日数と過去の今日の ViewModel。iOS の `OnThisDayViewModel`（連続日数のチップも、同じ 1 回の取得から出す）を写し、次の点だけ変える。
 *
 * - 2 枚のカードは同じ ViewModel を共有し、ホームを開いたときと [onHomeShown] の数が変わったときに、合わせて 1 回だけ読む
 *   （2 つの口から同じ数が届いても 1 回。iOS の `guard !isLoading` の代わり）。回転・戻り・タブの行き来では、同じ数が届くので読み直さない
 *   （iOS はホームが出るたびに読み直す）。数が増えたときは、読んでいる途中の結果を捨てて読み直す（世代で見分ける。FeedViewModel と同じ）
 * - ホームがまた前に出たとき（[onResumed]）は、読み直さず、今日の日付で計算だけをやり直す。ViewModel は夜をまたいでも残るので、
 *   やり直さないと「今日も撮ろう」や「◯年前の今日」が前の日のまま残る（iOS はホームが出るたびに作り直されて直る）
 * - 前の読み込みが失敗していたときだけ、同じ数でも次に出たときに 1 回読み直す（iOS はホームが出るたびに読み直すので、電波が戻れば出る）
 * - 自分が作った・消した投稿は、知らせを受けて、読み直さずに反映する（[OwnPostsBook]）。投稿してホームへ戻っても、連続日数が古いまま残らない
 * - 読めなかったときは、iOS と同じくカードを出さない（前の結果は残さない）。ただし失敗は記録する（iOS はしない）。
 *   読めなかった間は、知らせを受けても何も出さない（読めていない一覧の途中の数だけを出して、少なく見せない）。
 *   次の読み込みは知らせの後に始まるので、その結果に入っている
 * - ログアウトしたら状態を捨て、読んでいる途中の結果も書き戻さない
 *
 * 「今」と時間帯は、計算のたびに [now]・[zone] から読む（端末の時間帯を変えても追いつく）。
 *
 * @param session 認証状態。ログイン中の uid を読むのと、未ログインになったら捨てるのに使う。
 * @param scope この ViewModel の viewModelScope（FeedViewModel と同じ理由で外から渡す）。
 */
class CalendarHomeViewModel(
    private val source: OwnCalendarPostsSource,
    private val analytics: AnalyticsFacade,
    private val session: StateFlow<SessionState>,
    private val scope: CoroutineScope,
    createdPosts: Flow<PostView> = emptyFlow(),
    deletedPosts: Flow<PostId> = emptyFlow(),
    private val now: () -> Instant = { Instant.now() },
    private val zone: () -> ZoneId = { ZoneId.systemDefault() },
) : ViewModel(scope) {

    private val mutableState = MutableStateFlow(CalendarHomeUiState())

    val state: StateFlow<CalendarHomeUiState> = mutableState.asStateFlow()

    private val book = OwnPostsBook()

    /** 読み直すたび（とログアウト）に 1 進める。始めたときの値と違えば、その結果は捨てる。 */
    private var generation = 0L

    /** 直前の読み込みが成功して、[book] の中身を出してよいか。 */
    private var loaded = false

    /** 最後に読みに行ったときの、ホームの更新の回数。同じ数なら読まない。 */
    private var lastRequested: Int? = null

    /**
     * 直前の読み込みが失敗して、次にホームが出たとき（同じ数でも）読み直してよいか。
     * 読み込みを始めたときに下ろすので、2 つの口から続けて呼ばれても、読むのは 1 回（進行中の読み込みを別に持たない）。
     */
    private var needsReload = false

    /** 最後に表示用を計算したときの暦日と時間帯。変わっていなければ [onResumed] は計算し直さない。 */
    private var publishedKey: Pair<LocalDate, ZoneId>? = null

    init {
        session
            .filter { it == SessionState.SignedOut }
            .onEach {
                generation++
                loaded = false
                needsReload = false
                publishedKey = null
                lastRequested = null
                book.clear()
                mutableState.value = CalendarHomeUiState()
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
    }

    /**
     * ホームが出ている。[refreshCount]（引っ張って更新した回数）が前に読みに行ったときと同じなら読み直さない
     * （前の読み込みが失敗していたときと、日付が変わっていたときの扱いは [onResumed]）。
     * 2 枚のカードがそれぞれ呼ぶので、同じ数は 1 回だけ読む。
     */
    fun onHomeShown(refreshCount: Int) {
        if (lastRequested == refreshCount) {
            onResumed()
            return
        }
        lastRequested = refreshCount
        refresh()
    }

    /**
     * ホームがまた前に出た（画面に戻った・アプリに戻った）。2 枚のカードがそれぞれ呼んでよい。
     *
     * - 前の読み込みが失敗していれば、1 回だけ読み直す（始めた時点で印を下ろすので、続けて呼ばれても重ならない）
     * - そうでなければ、読み直さずに、暦日か時間帯が前回の計算から変わっているときだけ計算をやり直す
     *   （1000 件を読み直すのは、引っ張って更新したときだけ）
     */
    fun onResumed() {
        if (needsReload) {
            refresh()
            return
        }
        if (loaded && publishedKey != currentKey()) publish()
    }

    /** 連続日数のカードを押した（iOS: HomeView.swift:440-442）。項目は連続日数だけ。 */
    fun onStreakChipTapped() {
        analytics.logEvent(
            EventName.STREAK_CHIP_TAPPED,
            mapOf("current_streak" to ParamValue.L(mutableState.value.streak.currentStreak.toLong())),
        )
    }

    private fun refresh() {
        val uid = (session.value as? SessionState.SignedIn)?.uid
        if (uid == null) {
            // まだログイン中でない。次に呼ばれたときに読めるよう、読みに行ったことにしない
            lastRequested = null
            return
        }
        val gen = ++generation
        needsReload = false
        book.beginRefresh()
        scope.launch {
            val result = source.load(uid)
            if (gen != generation) return@launch
            when (result) {
                is AppResult.Ok -> {
                    book.replaceWith(result.value)
                    loaded = true
                }
                is AppResult.Err -> {
                    analytics.logError(result.error, CONTEXT)
                    loaded = false
                    // 同じ数で戻ってきても、次に出たときに 1 回読み直す（読めるまで、カードが出ないままにならないように）
                    needsReload = true
                }
            }
            publish()
        }
    }

    /** いまの一覧から、2 枚のカードに出すものを計算し直す。読めていないときは何も出さない。 */
    private fun publish() {
        mutableState.value = if (!loaded) {
            publishedKey = null
            CalendarHomeUiState()
        } else {
            val instant = now()
            val timeZone = zone()
            publishedKey = instant.atZone(timeZone).toLocalDate() to timeZone
            CalendarHomeUiState(
                streak = SkyStreakCalculator.calculate(book.posts, instant, timeZone),
                memories = OnThisDayService.memories(book.posts, instant, timeZone),
            )
        }
    }

    /** いまの暦日と時間帯。表示用の計算が前回から変わったかを見る鍵。 */
    private fun currentKey(): Pair<LocalDate, ZoneId> {
        val timeZone = zone()
        return now().atZone(timeZone).toLocalDate() to timeZone
    }

    private companion object {
        const val CONTEXT = "CalendarHomeViewModel.load"
    }
}
