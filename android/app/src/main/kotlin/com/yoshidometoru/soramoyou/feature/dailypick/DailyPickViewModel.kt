// ⭐️ ホームの「今日のおすすめのそらもよう」カードの状態（iOS: ViewModels/DailyPickViewModel.swift）
package com.yoshidometoru.soramoyou.feature.dailypick

import androidx.lifecycle.ViewModel
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.model.AuthorDisplay
import com.yoshidometoru.soramoyou.data.model.DailyPickView
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.data.remote.write.DocRef
import com.yoshidometoru.soramoyou.data.repository.AuthorProfileCache
import com.yoshidometoru.soramoyou.data.repository.BlockListRepository
import com.yoshidometoru.soramoyou.data.repository.BlockedUsers
import com.yoshidometoru.soramoyou.data.repository.PostLookup
import com.yoshidometoru.soramoyou.data.repository.PostReadRepository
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
import kotlinx.coroutines.flow.launchIn
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.launch
import java.time.Instant

/**
 * カードに出す 1 件（iOS: DailyPickItem）。
 *
 * @property post 出す投稿（公開・ブロックしていない投稿者のもの）。
 * @property author 投稿者の表示。取れていなければ null（カードは「ユーザー」と出す。iOS のゲスト・取得失敗と同じ）。
 * @property dateKey 出している文書の鍵（前日の文書なら前日の鍵）。
 * @property candidateIndex postIds の何番目か（0 始まり）。
 * @property isFallbackDay 今日の文書が無く、前日の文書から出しているか。
 */
internal data class DailyPickItem(
    val post: PostView,
    val author: AuthorDisplay?,
    val dateKey: String,
    val candidateIndex: Int,
    val isFallbackDay: Boolean,
) {
    /** カードに出す投稿者の名前。取れていなければ代替の名前（HomeView の投稿者欄と同じ「ユーザー」）。 */
    val authorName: String get() = author?.name ?: AuthorDisplay.FALLBACK_NAME

    /** カードに出す説明（投稿の文字）。無い・空白だけなら null で、カードは説明の行を出さない。 */
    val caption: String? get() = post.caption?.takeIf { it.isNotBlank() }
}

/**
 * ホームの一覧の上に出す「今日のおすすめのそらもよう」カードの状態。iOS の DailyPickViewModel（origin/main）の振る舞いを写す。
 *
 * 流れ：今日の文書 → 無ければ前日の文書 → ブロック中の一覧 → 候補を先頭から 1 件ずつ → 公開・ブロックしていない投稿者の最初の 1 件を出す。
 * 候補の分け方は [DailyPickResolver]、日付の鍵は [DailyPickKey]。出すものが無い・読み込み中・失敗では [item] は null で、
 * エラーの表示は出さない（カードが出ないだけ。iOS と同じ）。
 *
 * iOS から意図して変えた所：
 * - ゲスト（未ログイン）の枝は無い。Android は、ログイン後の画面にしかこのカードを置かない。ログアウトしたら状態を全部捨てる
 *   （前の人の名前やブロックの集合を、次の人に残さない）。計測の `is_guest` は常に false。
 * - ブロック中の一覧の取得に失敗したとき、同じ人でそれまでに 1 度でも読めていれば、その集合（と知らせで足した分）で続ける。
 *   1 度も読めていなければ、iOS と同じく止める（ブロック中の人の投稿を出す危険を取らない）。
 * - 自分が消した投稿の知らせ（[deletedPosts]）で、出している投稿が消えたら、ブロックと同じく次の候補へ替える（iOS に対応物は無い）。
 * - 投稿者の名前とアイコンは、名前の取得（[AuthorProfileCache.ensure]）を待ってから出す（iOS も待つ）。失敗しても代替の名前で出す。
 *
 * 失敗の記録：文書の読み取りと、候補の取得の一時的な失敗は [AnalyticsFacade.logError] に送る（`daily_pick_unavailable` は、
 * カードが出ていないときに 1 日 1 回だけで、失敗の種類が分からないため）。捨てた古い読み込みの失敗は送らない。
 * ブロック中の一覧の失敗は [BlockListRepository] が記録済みなので、ここでは記録し直さない。
 *
 * 読み込みの世代（[generation]）は、読み込みを始めるたび（と状態を捨てるたび）に進め、await から戻ったときに一致しなければ
 * 結果を捨てる（FeedViewModel と同じ考え方）。状態は全て主スレッドでだけ触る。
 *
 * @param pickReader 今日・前日の文書の読み取り。
 * @param postReadRepository 候補の投稿 1 件の取得。
 * @param blockListRepository 自分がブロック中のユーザーの一覧。
 * @param authorProfileCache 投稿者の名前とアイコン。
 * @param analytics 計測の送り先。投稿 ID・uid・投稿の文字は送らない。
 * @param session 認証状態。ログアウト・別の人への切り替えで状態を捨てる。
 * @param scope この ViewModel の viewModelScope（FeedViewModel と同じ理由で外から渡す）。
 * @param blockedUsers ブロックできたことの知らせ。
 * @param deletedPosts 自分が消した投稿の知らせ。
 * @param sessionLog `shown`・`unavailable` を同じ日の鍵で 1 回に抑える記録係。
 * @param reportUnreadable 変換できずに飛ばした候補の道と理由の定数を残す（本番は Logcat の警告：AppContainer）。計測には送らない。
 * @param now 「今」。日付の鍵に使う（試験で固定する）。
 */
internal class DailyPickViewModel(
    private val pickReader: DailyPickReader,
    private val postReadRepository: PostReadRepository,
    private val blockListRepository: BlockListRepository,
    private val authorProfileCache: AuthorProfileCache,
    private val analytics: AnalyticsFacade,
    private val session: StateFlow<SessionState>,
    private val scope: CoroutineScope,
    blockedUsers: BlockedUsers,
    deletedPosts: Flow<PostId> = emptyFlow(),
    private val sessionLog: DailyPickSessionLog = DailyPickSessionLog.shared,
    private val reportUnreadable: (path: String, reason: String) -> Unit,
    private val now: () -> Instant = { Instant.now() },
) : ViewModel(scope) {

    private val mutableItem = MutableStateFlow<DailyPickItem?>(null)

    /** カードに出す 1 件。null ならカードを出さない。 */
    val item: StateFlow<DailyPickItem?> = mutableItem.asStateFlow()

    /** 「同じ鍵なら取り直さない」ための鍵（今日の鍵と、見ている人）。 */
    private data class LoadKey(val today: String, val viewer: Uid)

    /**
     * 出している item の元になった文書と条件。ブロックの知らせで「同じ文書の次の候補」を探すとき、文書を読み直さずに続きから見るために持つ。
     *
     * @property pick 出している文書（前日の文書なら前日のもの）。
     * @property docKey 出している文書の鍵。
     * @property isFallbackDay 前日の文書から出しているか。
     * @property todayKey その読み込みの今日の鍵（`daily_pick_unavailable` の date_key に使う）。
     * @property viewer その読み込みで見ていた人。
     */
    private class Displayed(
        val pick: DailyPickView,
        val docKey: String,
        val isFallbackDay: Boolean,
        val todayKey: String,
        val viewer: Uid,
    )

    /** 文書 1 日分を読んだ結果。 */
    private sealed interface PickRead {
        data class Found(val pick: DailyPickView) : PickRead
        data object Missing : PickRead
        data object Failed : PickRead
        data object Superseded : PickRead
    }

    /** 候補を先頭（または途中）から見た結果。 */
    private sealed interface CandidateResult {
        /** 出す投稿が決まった。 */
        data class Found(val post: PostView, val index: Int, val author: AuthorDisplay?) : CandidateResult

        /** 全部「次へ」だった。 */
        data object AllSkipped : CandidateResult

        /** 一時的な失敗で止めた（次の候補を取りに行かない）。 */
        data object Stopped : CandidateResult

        /** 後から別の読み込みが始まったので、この結果は捨てる。 */
        data object Superseded : CandidateResult
    }

    /** [runLoad] 1 回ぶんの結果。 */
    private sealed interface LoadResult {
        data class Shown(val item: DailyPickItem, val context: Displayed) : LoadResult

        /** 出すものが無いと確定した（no_document・all_skipped）。 */
        data class Unavailable(val reason: String) : LoadResult

        /** 一時的な失敗で止めた（load_failed）。 */
        data object Failed : LoadResult

        data object Superseded : LoadResult
    }

    /** 出している item の元になった文書と条件（item が null のときは null）。 */
    private var displayed: Displayed? = null

    /** 「出した」か「出すものが無いと確定」で終わった最後の読み込みの鍵（一時的な失敗では null に戻す）。 */
    private var settledLoadKey: LoadKey? = null

    /** 進行中の読み込みの鍵（同じ鍵の読み込みを重ねないため。ブロックを受けた次の候補探しのときは null）。 */
    private var runningLoadKey: LoadKey? = null

    /** 読み込み（[load] か、ブロックなどを受けた次の候補探し）が進行中か。 */
    private var isResolving = false

    /** 読み込みの世代。始めるたび（と状態を捨てるたび）に 1 進め、await から戻ったときに一致しなければ結果を捨てる。 */
    private var generation = 0L

    /** 自分がブロックしている投稿者（ブロック中の一覧と、知らせで足した分）。 */
    private var blockedUserIds: Set<Uid> = emptySet()

    /**
     * 今の読み込みを始めた後に、知らせで受けた投稿者。ブロック中の一覧の読み込み中に届いた分も落とさないよう、読んだ一覧と合わせる。
     * 読み込みを始めるたびに空にする。それ以前の知らせは、サーバーの一覧にもう入っているので、残すと
     * ブロックを解除しても足し直され続ける（FeedViewModel の blockedSinceRefresh と同じ考え方。ViewModel はタブを行き来しても残る）。
     */
    private var blockedByNotification: Set<Uid> = emptySet()

    /** ブロック中の一覧を最後に読めた人。取得に失敗したとき、同じ人なら直前の集合で続けてよい。 */
    private var blockedLoadedFor: Uid? = null

    /** 自分が消した投稿（知らせで受けた分）。 */
    private var removedPostIds: Set<PostId> = emptySet()

    /** いま見ている人（認証状態から。変わったら状態を捨てる）。 */
    private var viewer: Uid? = (session.value as? SessionState.SignedIn)?.uid

    /** 前回 [onRefreshCount] で受けた引っ張って更新の回数。null は、まだ受けていない。 */
    private var seenRefreshCount: Int? = null

    init {
        session
            .onEach { state ->
                val uid = (state as? SessionState.SignedIn)?.uid
                if (uid != viewer) {
                    viewer = uid
                    discardState()
                }
            }
            .launchIn(scope)
        blockedUsers.events.onEach(::handleUserBlocked).launchIn(scope)
        deletedPosts.onEach(::handlePostDeleted).launchIn(scope)
    }

    // ── 読み込み ──

    /**
     * ホームを引っ張って更新した回数を受ける（画面の LaunchedEffect から呼ぶ）。前回から変わっていれば、同じ鍵でも取り直す。
     * 最初の 1 回は、回転やプロセスの復元で回数が 0 以外から始まっても取り直さない（普通の読み込みにする）。
     */
    fun onRefreshCount(count: Int) {
        val previous = seenRefreshCount
        seenRefreshCount = count
        load(force = previous != null && previous != count)
    }

    /**
     * 今日のおすすめを読み込む（画面が出たとき・アプリに戻ったときは force なし、引っ張って更新は force あり）。
     *
     * - 同じ（今日の鍵・見ている人）で「出した」か「出すものが無いと確定」していれば、force でない限り何もしない。
     * - 同じ鍵の読み込みが進行中なら、force でない限り重ねない。force は常に取り直し、後から始めた読み込みの結果だけを反映する。
     * - 一時的な失敗では、出している item を消さない（引っ張って更新の失敗でカードが消えないように）。次の呼び出しでは取り直す。
     * - ログインしていなければ何もしない（状態は認証状態の変化で捨ててある）。
     */
    fun load(force: Boolean = false) {
        val loadViewer = (session.value as? SessionState.SignedIn)?.uid ?: return
        val keys = DailyPickKey.keys(now())
        val loadKey = LoadKey(keys.today, loadViewer)
        if (!force) {
            // 同じ鍵で終わっていれば取り直さない（画面に戻るたび・onResume の重なりで、読み取りを増やさない）
            if (settledLoadKey == loadKey) return
            // 同じ鍵の読み込みが進行中なら重ねない（見ている人が変わったときは鍵が違うので、新しく始めて古い結果は世代で捨てる）
            if (isResolving && runningLoadKey == loadKey) return
        }
        val loadGeneration = ++generation
        // これから読む一覧には、ここまでの知らせ（と、設定での解除）が反映されている。ここから後の知らせだけを足し直す
        blockedByNotification = emptySet()
        isResolving = true
        runningLoadKey = loadKey
        scope.launch { finishLoad(loadKey, keys, loadViewer, loadGeneration) }
    }

    /** カードを押したときに呼ぶ（計測だけ。詳細を開くのは画面）。押すたびに送り、出しているものが無ければ何もしない。 */
    fun recordTapped() {
        val current = mutableItem.value ?: return
        val context = displayed ?: return
        analytics.logEvent(EventName.DAILY_PICK_TAPPED, itemParams(current, context.viewer))
    }

    private suspend fun finishLoad(loadKey: LoadKey, keys: DailyPickKey.Keys, loadViewer: Uid, loadGeneration: Long) {
        val result = resolveLoad(keys, loadViewer, loadGeneration)
        // 後から別の読み込み（force・見ている人の切り替え・次の候補探し）が始まっていたら、この結果は捨てる（進行中の印も後の方が片付ける）
        if (loadGeneration != generation) return
        isResolving = false
        runningLoadKey = null
        when (result) {
            is LoadResult.Shown -> {
                settledLoadKey = loadKey
                show(result.item, result.context)
            }
            is LoadResult.Unavailable -> {
                settledLoadKey = loadKey
                hide()
                logUnavailableIfFirst(result.reason, keys.today)
            }
            LoadResult.Failed -> {
                // 次の呼び出しで取り直す
                settledLoadKey = null
                // 出している item は消さない。ただし次の 2 つは下げる
                // - 別の人の読み込みで出したもの（前の人の名前や、今の人がブロックしている人の投稿を出し続けない）
                // - 今の集合では出せなくなったもの（読み直したブロック中の一覧に、出している投稿の投稿者が入っていた場合）
                val current = mutableItem.value
                val context = displayed
                if (current != null && context != null && (context.viewer != loadViewer || outcome(current.post) != DailyPickOutcome.SHOW)) {
                    hide()
                }
                // 「出せなかった」はカードが出ていないときだけ送る（item を残した失敗では、見ている人にはカードが出ている）
                if (mutableItem.value == null) logUnavailableIfFirst(REASON_LOAD_FAILED, keys.today)
            }
            LoadResult.Superseded -> Unit // 上の世代の判定で戻っているので、ここには来ない
        }
    }

    /** 今日の文書 → 無ければ前日の文書 → ブロック中の一覧 → 候補、の順に見て、出す 1 件を決める。 */
    private suspend fun resolveLoad(keys: DailyPickKey.Keys, loadViewer: Uid, loadGeneration: Long): LoadResult {
        // 1) 今日の文書。読み取りが失敗したらそこで止める＝前日に回らない
        //    （今日の文書があるのに一時的に読めないだけかもしれない。前日の 1 枚を出すと「全員に同じ 1 枚」が崩れる）
        var docKey = keys.today
        var isFallbackDay = false
        val pick: DailyPickView = when (val today = readPick(keys.today, loadGeneration)) {
            is PickRead.Found -> today.pick
            PickRead.Failed -> return LoadResult.Failed
            PickRead.Superseded -> return LoadResult.Superseded
            // 2) 今日の文書が無ければ前日の文書。こちらも失敗したら止める
            PickRead.Missing -> when (val fallback = readPick(keys.fallback, loadGeneration)) {
                is PickRead.Found -> {
                    docKey = keys.fallback
                    isFallbackDay = true
                    fallback.pick
                }
                PickRead.Missing -> return LoadResult.Unavailable(REASON_NO_DOCUMENT)
                PickRead.Failed -> return LoadResult.Failed
                PickRead.Superseded -> return LoadResult.Superseded
            }
        }

        // 3) ブロック中の一覧。失敗したら、同じ人で読めたことが無い限り止める＝ブロック中の人の投稿を出してしまう危険を取らない
        when (val blocked = blockListRepository.blockedIds()) {
            is AppResult.Ok -> {
                if (loadGeneration != generation) return LoadResult.Superseded
                // 読み込み中に知らせで受けた人も落とさない（サーバーの一覧はブロックの書き込みより前の状態で返りうる）
                blockedUserIds = blocked.value + blockedByNotification
                blockedLoadedFor = loadViewer
            }
            is AppResult.Err -> {
                if (loadGeneration != generation) return LoadResult.Superseded
                if (blockedLoadedFor != loadViewer) return LoadResult.Failed
            }
        }

        // 4) 候補を先頭から
        val context = Displayed(pick, docKey, isFallbackDay, keys.today, loadViewer)
        return when (val found = resolveCandidates(pick, 0, loadViewer, loadGeneration)) {
            is CandidateResult.Found -> LoadResult.Shown(
                DailyPickItem(found.post, found.author, docKey, found.index, isFallbackDay),
                context,
            )
            CandidateResult.AllSkipped -> LoadResult.Unavailable(REASON_ALL_SKIPPED)
            CandidateResult.Stopped -> LoadResult.Failed
            CandidateResult.Superseded -> LoadResult.Superseded
        }
    }

    /** 文書 [dateKey] を読む。読めなかった・世代が変わった場合は理由を返す。 */
    private suspend fun readPick(dateKey: String, loadGeneration: Long): PickRead {
        val result = pickReader.read(dateKey)
        if (loadGeneration != generation) return PickRead.Superseded
        return when (result) {
            is AppResult.Err -> {
                analytics.logError(result.error, CONTEXT)
                PickRead.Failed
            }
            is AppResult.Ok -> result.value?.let { PickRead.Found(it) } ?: PickRead.Missing
        }
    }

    /**
     * 候補を [startIndex] から順に取得して、出す 1 件を探す（[load] と、ブロック・削除を受けた次の候補探しで共用）。
     * [DailyPickOutcome.SHOW] で決まり・[DailyPickOutcome.SKIP] で次へ・[DailyPickOutcome.STOP] でそこで止める（次の候補を取りに行かない）。
     */
    private suspend fun resolveCandidates(pick: DailyPickView, startIndex: Int, loadViewer: Uid, loadGeneration: Long): CandidateResult {
        // 端末で見る数を抑える（DailyPickView は最大 5 件で作るが、手で作った値でも守る）
        val candidates = pick.postIds.take(DailyPickView.MAX_CANDIDATES)
        for (index in startIndex until candidates.size) {
            val lookup = postReadRepository.fetch(candidates[index])
            if (loadGeneration != generation) return CandidateResult.Superseded
            // 変換できない投稿は次へ回すだけで画面に何も出ないので、どの文書かを残す
            ((lookup as? AppResult.Ok)?.value as? PostLookup.Unreadable)?.let { reportUnreadable(DocRef.post(candidates[index]).path, it.reason) }
            when (DailyPickResolver.classify(lookup, blockedUserIds, removedPostIds)) {
                DailyPickOutcome.SKIP -> continue
                DailyPickOutcome.STOP -> {
                    // 止めるのは取得の一時的な失敗だけ（もう出せない投稿は次へ回り、失敗として記録しない）
                    if (lookup is AppResult.Err) analytics.logError(lookup.error, CONTEXT)
                    return CandidateResult.Stopped
                }
                DailyPickOutcome.SHOW -> Unit
            }
            // SHOW になるのは取得できた投稿だけ（分類は Found 以外を SHOW にしない）。念のため、取れなければ次へ
            val post = ((lookup as? AppResult.Ok)?.value as? PostLookup.Found)?.post ?: continue

            // 名前とアイコン。失敗しても止めない（ensure は代替の表示を入れて戻る）
            authorProfileCache.ensure(setOf(post.userId))
            if (loadGeneration != generation) return CandidateResult.Superseded
            val author = authorProfileCache.authors.value[post.userId]

            // 名前を待つ間にブロックや削除の知らせが届いていたら、同じ規則でもう一度見て次へ
            if (outcome(post) != DailyPickOutcome.SHOW) continue
            return CandidateResult.Found(post, index, author)
        }
        return CandidateResult.AllSkipped
    }

    /** 読めた投稿を、今のブロック済み・削除済みの集合で分類する。分類は [DailyPickResolver] だけで行う。 */
    private fun outcome(post: PostView): DailyPickOutcome = DailyPickResolver.classify(post, blockedUserIds, removedPostIds)

    // ── 出す・下げる・捨てる ──

    /** item を出し、`daily_pick_shown` を同じ date_key で 1 回だけ送る。 */
    private fun show(newItem: DailyPickItem, context: Displayed) {
        mutableItem.value = newItem
        displayed = context
        // 次の候補に替えたときは同じ date_key なので、ここで false になって重ねて送らない
        if (sessionLog.markFirst(EventName.DAILY_PICK_SHOWN, newItem.dateKey)) {
            analytics.logEvent(EventName.DAILY_PICK_SHOWN, itemParams(newItem, context.viewer))
        }
    }

    /** item を下げる。 */
    private fun hide() {
        mutableItem.value = null
        displayed = null
    }

    /** ログアウト・別の人への切り替えで、前の人の状態を全部捨てる。進行中の読み込みの結果は世代で捨てる。 */
    private fun discardState() {
        generation++
        isResolving = false
        runningLoadKey = null
        settledLoadKey = null
        blockedUserIds = emptySet()
        blockedByNotification = emptySet()
        blockedLoadedFor = null
        removedPostIds = emptySet()
        hide()
    }

    // ── ブロック・削除の知らせ ──

    /**
     * 投稿者がブロックされたとき。ブロック済みの集合に足し、出している投稿の投稿者なら、先にカードを下げてから
     * 同じ文書の次の候補（candidateIndex + 1 から）を探す（文書は読み直さない）。出している投稿の投稿者でなければ足すだけ。
     */
    private fun handleUserBlocked(uid: Uid) {
        blockedByNotification = blockedByNotification + uid
        blockedUserIds = blockedUserIds + uid
        replaceCurrentIfNotShowable()
    }

    /** 自分が投稿を消したとき。出している投稿なら、ブロックと同じく次の候補へ替える。 */
    private fun handlePostDeleted(postId: PostId) {
        removedPostIds = removedPostIds + postId
        replaceCurrentIfNotShowable()
    }

    /**
     * 出している投稿が、今のブロック・削除の集合で出せなくなっていたら、すぐに下げて次の候補を探す。
     * 見つかれば出し、無ければ下げたまま `unavailable`（all_skipped）、次が一時失敗なら下げたまま次の読み込みで取り直す。
     */
    private fun replaceCurrentIfNotShowable() {
        val current = mutableItem.value ?: return
        val context = displayed ?: return
        if (outcome(current.post) == DailyPickOutcome.SHOW) return

        // 次の候補を探している間も、カードが残って押せてしまわないよう、先に下げる
        hide()
        // 読み込みが進行中なら、その読み込みが新しい集合で選び直すので、ここでは下げるだけにする（2 本が同時に item を取り合わないため）
        if (isResolving) return

        val searchGeneration = ++generation
        isResolving = true
        runningLoadKey = null
        scope.launch {
            val result = resolveCandidates(context.pick, current.candidateIndex + 1, context.viewer, searchGeneration)
            // 探している間に読み込みが始まっていたら、そちらの結果に任せる
            if (searchGeneration != generation) return@launch
            isResolving = false
            when (result) {
                is CandidateResult.Found -> show(
                    DailyPickItem(result.post, result.author, context.docKey, result.index, context.isFallbackDay),
                    context,
                )
                CandidateResult.AllSkipped -> {
                    hide()
                    logUnavailableIfFirst(REASON_ALL_SKIPPED, context.todayKey)
                }
                CandidateResult.Stopped -> {
                    hide()
                    // 一時失敗の後は、次の読み込みで取り直す
                    settledLoadKey = null
                }
                CandidateResult.Superseded -> Unit
            }
        }
    }

    // ── 計測 ──

    /**
     * shown・tapped の項目。uid・名前・投稿の文字は入れない（iOS と同じ 5 つ。DailyPickViewModel.swift:488-496）。
     * `is_guest` は、Android にゲストが無いので常に false。
     */
    private fun itemParams(item: DailyPickItem, itemViewer: Uid): Map<String, ParamValue> = mapOf(
        PARAM_DATE_KEY to ParamValue.S(item.dateKey),
        "candidate_index" to ParamValue.L(item.candidateIndex.toLong()),
        "is_fallback_day" to ParamValue.B(item.isFallbackDay),
        PARAM_IS_GUEST to ParamValue.B(false),
        "is_own_post" to ParamValue.B(itemViewer == item.post.userId),
    )

    /**
     * `daily_pick_unavailable` を、同じ date_key（今日の鍵）で 1 回だけ送る。
     * 1 回の鍵は「イベント名と今日の鍵」だけで作り、理由は含めない。その日に最初に起きた理由だけが届き、
     * 後から別の理由で出せなかったときは送らない（「出せなかった日」を 1 日 1 回で数えるため）。
     */
    private fun logUnavailableIfFirst(reason: String, todayKey: String) {
        if (!sessionLog.markFirst(EventName.DAILY_PICK_UNAVAILABLE, todayKey)) return
        analytics.logEvent(
            EventName.DAILY_PICK_UNAVAILABLE,
            mapOf(
                "reason" to ParamValue.S(reason),
                PARAM_DATE_KEY to ParamValue.S(todayKey),
                PARAM_IS_GUEST to ParamValue.B(false),
            ),
        )
    }

    internal companion object {
        /** 今日の文書も前日の文書も無い（iOS: reasonNoDocument）。 */
        const val REASON_NO_DOCUMENT = "no_document"

        /** 候補が全部「次へ」だった（iOS: reasonAllSkipped）。 */
        const val REASON_ALL_SKIPPED = "all_skipped"

        /** 一時的な失敗（通信の断など）で止めた（iOS: reasonLoadFailed）。 */
        const val REASON_LOAD_FAILED = "load_failed"

        /** 失敗の記録の発生箇所。 */
        private const val CONTEXT = "DailyPickViewModel.load"

        private const val PARAM_DATE_KEY = "date_key"
        private const val PARAM_IS_GUEST = "is_guest"
    }
}
