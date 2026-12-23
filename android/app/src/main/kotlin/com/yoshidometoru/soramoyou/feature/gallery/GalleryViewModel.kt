// ⭐️ ギャラリーの画面の状態：探索の条件・先頭から／続きの取得・ランキングの使い回し・ブロックと削除の反映・失敗の表示と記録
package com.yoshidometoru.soramoyou.feature.gallery

import androidx.lifecycle.ViewModel
import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.model.SkyType
import com.yoshidometoru.soramoyou.contract.model.TimeOfDay
import com.yoshidometoru.soramoyou.contract.model.Visibility
import com.yoshidometoru.soramoyou.data.model.AuthorDisplay
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.data.remote.read.RawCursor
import com.yoshidometoru.soramoyou.data.repository.AuthorProfileCache
import com.yoshidometoru.soramoyou.data.repository.BlockListRepository
import com.yoshidometoru.soramoyou.data.repository.FeedPage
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
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import java.time.Instant
import kotlin.random.Random

/**
 * ギャラリーの画面の状態。どの表示を出すかは [galleryContentOf] で決める。
 *
 * @property selection 選んでいる条件（時間帯・空の種類・並び順・色）。
 * @property isShuffled 表示順をシャッフルしているか。
 * @property layoutMode 写真の並べ方（グリッド／モザイク）。
 * @property posts 表示する投稿（ブロック中の人の投稿・削除した投稿・変換できない投稿は除いてある。同じ投稿は 1 件だけ）。
 *   ランキング表示中は順位の順。
 * @property rankings 集計済みのランキング（期間ごと）。5 分は使い回す。順位の表示（[rankingDisplayEntries]）の元データ。
 *   「表示中の期間」ごとに分けて持つので、週間 → 月間とチップを続けて押しても、遅れて返った週間の結果が月間の一覧に週間の順位を付けない。
 * @property isRefreshing 先頭からの取得中（最初の表示・条件の変更・引っ張って更新・全面の再試行）。
 * @property isLoadingMore 続きの取得中。
 * @property reachedEnd 続きが無いと分かったか。ランキングと色で探すモードは、一括で読むので常に true。
 *   通常のページは、変換前に読んだ件数で決める（表示した件数では決めない）。
 * @property error 直前の取得の失敗。次の取得を始めたら消す。
 * @property failedWhileOffline [error] が起きた時点でオフラインだったか（OfflineContent を出すのはこのときだけ）。
 * @property next 続きの起点（直前に読んだページの、変換前の生の最後の 1 件）。
 */
data class GalleryUiState(
    val selection: GallerySelection = GallerySelection(),
    val isShuffled: Boolean = false,
    val layoutMode: GalleryLayoutMode = GalleryLayoutMode.GRID,
    val posts: List<PostView> = emptyList(),
    val rankings: Map<RankingPeriod, RankingResult> = emptyMap(),
    val isRefreshing: Boolean = false,
    val isLoadingMore: Boolean = false,
    val reachedEnd: Boolean = false,
    val error: AppError? = null,
    val failedWhileOffline: Boolean = false,
    internal val next: RawCursor? = null,
) {
    /** 表示中のランキング（ランキングを出していない、またはまだ読めていなければ null）。 */
    val currentRanking: RankingResult? get() = selection.rankingPeriod?.let { rankings[it] }

    /** 順位つきの表示用の並び。ランキングを出していなければ空。 */
    val rankingEntries: List<RankedPost> get() = rankingDisplayEntries(posts, currentRanking)
}

/** ギャラリーの画面に出す表示。投稿が 1 件でもあれば一覧を出す（続きの失敗・読み込み中は一覧の末尾に出す）。 */
enum class GalleryContent { LOADING, ERROR, OFFLINE, EMPTY, LIST }

/**
 * [state] のときに出す表示。ホームの feedContentOf と同じ決め方：「投稿がありません」は続きが無いと分かったときだけ出し、
 * 0 件のページの先読みを上限で止めた（まだ続きがある）ときは空の一覧を出して、一覧の末尾が見えたことで続きを読む。
 */
fun galleryContentOf(state: GalleryUiState): GalleryContent = when {
    state.posts.isNotEmpty() -> GalleryContent.LIST
    state.isRefreshing -> GalleryContent.LOADING
    state.error != null -> if (state.failedWhileOffline) GalleryContent.OFFLINE else GalleryContent.ERROR
    state.reachedEnd -> GalleryContent.EMPTY
    else -> GalleryContent.LIST
}

/**
 * ギャラリーの画面の ViewModel（iOS: GalleryViewModel と、その土台の PaginatedPostsViewModel）。FeedViewModel の作りに合わせ、
 * 次の点を iOS から写す・変える。
 *
 * - 取得のたびに世代を 1 進め、古い世代の結果は捨てる（iOS の fetchGeneration と同じ）。条件を替えた直後の取得では、
 *   一覧を空にして読み込み中の表示にする（iOS の fetchPosts と同じ）。引っ張って更新・再試行では、読み終えるまで今の一覧を残す
 *   （ホームと同じ。iOS は空にする）。取得の失敗では古い一覧を残さない。
 * - 読み込みは作ったときの 1 回だけ。iOS は画面が出るたびに読み直す（onAppear）が、タブの行き来・詳細から戻るでは読み直さない。
 * - ブロック中の一覧は、先頭から読むたびに読む（続きでは使い回す）。読めたら、読み直しを始めた後に知らせで足した uid を加えて置き換え、
 *   読めなければ直前の集合をそのまま使う（失敗で空にして、ブロックした人の投稿が戻らないように。FeedViewModel と同じ）。
 *   ただし、いま見ている人の一覧を一度も読めていなければ、投稿は読まずに取得の失敗として出す（再試行できる。DailyPickViewModel と同じ考え方）。
 *   知らせ（[blockedUsers]）を受けたら、表示中の一覧からもすぐ除く。ランキングの使い回しの中身からは除かないが、出すときに必ず除く。
 * - 表示が 0 件で続きがあるページは、続けて次のページを読む。1 回の読み込みで読むのは合計 [MAX_PAGES_PER_LOAD] ページまで
 *   （iOS の PaginatedPostsViewModel.maxPagesPerLoad と同じ。ホームの先読みは追加 3 回なので 1 ページ多い）。
 * - ランキングは [RANKING_CACHE_LIFETIME] の間、期間ごとに使い回す。引っ張って更新と再試行では使い回さず、取り直す
 *   （全期間の使い回しを捨てる。表示中の期間の分だけ読み終えるまで残し、取り直しが失敗したらそれも捨てる）。
 *   取得が重なったとき（同じ期間の取得中に引っ張って更新など）は、最後に始めた取得の結果だけを使い回しに書く。
 *   使い回しに書いたときだけ `ranking_loaded` を送る。削除した投稿は使い回しの中からも除く（順位は詰め直さない。iOS の #134 と同じ）。
 * - 自分が消した投稿は、消す前に始めた取得の結果が後から届いても出さない（どの表示でも、別の期間の遅れた集計でも）。
 * - 自分が公開で作った投稿の知らせ（[createdPosts]）を受けたら、ランキング以外では今の条件で静かに読み直し、その 1 件だけを差し込む。
 *   見ている人の並び・読み進めたページ・続きの起点・読み込み中の表示は変えない（[reflectCreated]）。
 * - 絞り込み中・色で探す間に使えない操作（並び替え・シャッフル）は [GallerySelection]・[toggleShuffle] の決まりで何もしない。
 * - 投稿者の名前とアイコンは、ランキングを出すときだけ読む（通常のグリッドは投稿者を出さないので、読み取りを増やさない）。
 * - ログアウトしたら状態を捨て、取得中の結果も書き戻さない。
 * - 投稿のいいねは、ギャラリーの一覧に出さない（ランキングに出す数は、期間中に付いたいいねを数えたもの）ので、いいねの状態は持たない。
 *
 * @param isOnline 接続の有無（NetworkMonitor.isOnline）。失敗した時点の値を [GalleryUiState.failedWhileOffline] に残す。
 * @param session 認証状態。未ログインになったら状態を捨てる。いま見ている人の uid もここから読む。
 * @param scope この ViewModel の viewModelScope（FeedViewModel と同じ理由で外から渡す）。
 * @param blockedUsers ブロックできたことの知らせ（BlockedUsers.events）。
 * @param deletedPosts 自分が消した投稿の知らせ（DeletedPosts.events）。
 * @param createdPosts 自分が作った投稿の知らせ（CreatedPosts.events）。
 * @param now 現在時刻（ランキングの集計と使い回しの期限に使う。試験で固定できるよう外から渡す）。
 * @param random シャッフルの乱数（試験で固定できるよう外から渡す）。
 */
class GalleryViewModel(
    private val repository: GalleryRepository,
    private val blockListRepository: BlockListRepository,
    private val authorProfileCache: AuthorProfileCache,
    private val analytics: AnalyticsFacade,
    val isOnline: StateFlow<Boolean>,
    private val session: StateFlow<SessionState>,
    private val scope: CoroutineScope,
    blockedUsers: Flow<Uid> = emptyFlow(),
    deletedPosts: Flow<PostId> = emptyFlow(),
    createdPosts: Flow<PostView> = emptyFlow(),
    private val now: () -> Instant = { Instant.now() },
    private val random: Random = Random.Default,
) : ViewModel(scope) {

    private val mutableState = MutableStateFlow(GalleryUiState())

    val state: StateFlow<GalleryUiState> = mutableState.asStateFlow()

    /** 投稿者の表示（uid → 名前とアイコン）。ランキングの表示に使う。 */
    val authors: StateFlow<Map<Uid, AuthorDisplay>> = authorProfileCache.authors

    /** 先頭から読み直すたび（とログアウト）に 1 進める。取得を始めたときの値と違えば、その結果は捨てる。 */
    private var generation = 0L

    /** ログアウトのたびに 1 進める。ランキングの使い回しへの書き込みを、別のログインへ持ち越さないため。 */
    private var epoch = 0L

    /** ランキングの取得を始めた回数（期間ごと）。最後に始めた取得だけが、使い回しに書ける。 */
    private val rankingRequestGenerations = mutableMapOf<RankingPeriod, Long>()

    /** ブロック中の uid（先頭から読んだときに得た一覧と、知らせで受けた uid）。続きの取得でも使い回す。 */
    private var blocked: Set<Uid> = emptySet()

    /** 読み直しを始めた後に、知らせで足したブロックの uid。一覧を置き換えるときに足す（FeedViewModel と同じ理由）。 */
    private var blockedSinceRefresh: Set<Uid> = emptySet()

    /** ブロック中の一覧を最後に読めた人。取得に失敗したとき、同じ人なら直前の集合で続けてよい（DailyPickViewModel と同じ）。 */
    private var blockedLoadedFor: Uid? = null

    /**
     * 自分が消した投稿の ID（知らせで受けた分）。取得の結果を、使い回しに書く前と一覧に出す前に、これで除く。
     * [blockedSinceRefresh] と違い、読み直しでは空にせず、ログアウトまで持つ。ランキングは期間ごとに別々に走り、条件を替えた後に
     * 前の期間の結果が使い回しへ届きうるので、読み直しで空にするとその結果で戻るため。削除には、ブロックの解除にあたるものが無く、
     * 持ち続けても困らない（増えるのは自分が消した件数だけ）。
     */
    private var deletedIds: Set<PostId> = emptySet()

    init {
        session
            .filter { it == SessionState.SignedOut }
            .onEach {
                generation++
                epoch++
                rankingRequestGenerations.clear()
                blocked = emptySet()
                blockedSinceRefresh = emptySet()
                blockedLoadedFor = null
                deletedIds = emptySet()
                mutableState.value = GalleryUiState()
            }
            .launchIn(scope)
        deletedPosts.onEach(::removeDeleted).launchIn(scope)
        blockedUsers.onEach(::excludeBlocked).launchIn(scope)
        createdPosts.onEach(::reflectCreated).launchIn(scope)
        startFetch(clearPosts = false, bypassRankingCache = false)
    }

    // ── 探索の操作（画面から呼ぶ）──

    /** 時間帯 [value] で絞り込む（同じ値をもう一度選ぶと解除）。 */
    fun selectTimeOfDay(value: TimeOfDay) {
        val selection = mutableState.value.selection.toggledTimeOfDay(value)
        mutableState.update { it.copy(selection = selection) }
        analytics.logEvent(
            EventName.GALLERY_FILTER_SELECTED,
            mapOf("filter_type" to ParamValue.S("time_of_day"), "value" to ParamValue.S(selection.timeOfDay?.raw ?: CLEARED)),
        )
        startFetch(clearPosts = true, bypassRankingCache = false)
    }

    /** 空の種類 [value] で絞り込む（同じ値をもう一度選ぶと解除）。 */
    fun selectSkyType(value: SkyType) {
        val selection = mutableState.value.selection.toggledSkyType(value)
        mutableState.update { it.copy(selection = selection) }
        analytics.logEvent(
            EventName.GALLERY_FILTER_SELECTED,
            mapOf("filter_type" to ParamValue.S("sky_type"), "value" to ParamValue.S(selection.skyType?.raw ?: CLEARED)),
        )
        startFetch(clearPosts = true, bypassRankingCache = false)
    }

    /** 並び順を [order] にする。絞り込み中に新着以外を選んだときは、記録も取得もせず何もしない。 */
    fun setSortOrder(order: GallerySortOrder) {
        val selection = mutableState.value.selection.withSortOrder(order) ?: return
        mutableState.update { it.copy(selection = selection) }
        analytics.logEvent(EventName.GALLERY_SORT_CHANGED, mapOf("sort" to ParamValue.S(order.analyticsValue)))
        startFetch(clearPosts = true, bypassRankingCache = false)
    }

    /** 色 [hex] で探す（同じ色をもう一度選ぶと解除）。色で探すと絞り込みは外れ、並び順は新着に戻る。 */
    fun selectColor(hex: String) {
        val selection = mutableState.value.selection.toggledColor(hex)
        mutableState.update { it.copy(selection = selection) }
        analytics.logEvent(EventName.GALLERY_COLOR_SEARCHED, mapOf("color" to ParamValue.S(selection.color ?: CLEARED)))
        startFetch(clearPosts = true, bypassRankingCache = false)
    }

    /**
     * 表示順のシャッフルを切り替える。ランキングは順位そのものが内容なので何もしない（記録もしない）。
     * 入れるときは、取得済みの投稿をその場で並べ替える（読み直さない）。切るときは、元の並びに戻すために読み直す。
     */
    fun toggleShuffle() {
        if (mutableState.value.selection.isRankingMode) return
        val on = !mutableState.value.isShuffled
        mutableState.update { it.copy(isShuffled = on) }
        analytics.logEvent(EventName.GALLERY_SHUFFLE_TOGGLED, mapOf("state" to ParamValue.S(if (on) "on" else "off")))
        if (on) {
            mutableState.update { it.copy(posts = it.posts.shuffled(random)) }
        } else {
            startFetch(clearPosts = true, bypassRankingCache = false)
        }
    }

    /** 写真の並べ方（グリッド／モザイク）を切り替える。読み直さない。 */
    fun toggleLayoutMode() {
        val next = if (mutableState.value.layoutMode == GalleryLayoutMode.GRID) GalleryLayoutMode.MOSAIC else GalleryLayoutMode.GRID
        mutableState.update { it.copy(layoutMode = next) }
        analytics.logEvent(
            EventName.GALLERY_LAYOUT_TOGGLED,
            mapOf("mode" to ParamValue.S(if (next == GalleryLayoutMode.MOSAIC) "mosaic" else "grid")),
        )
    }

    /**
     * 先頭から読み直す（引っ張って更新・全面の再試行）。取得中の続きの結果は捨てる。
     * ランキングの使い回しは全期間を捨てて取り直す（iOS の `rankingResults = [:]` と同じ）。ただし表示中の期間の分は、順位の表示が崩れないよう、
     * 読み終えるまで残す（読めたら置き換え、失敗したら [loadRanking] が消す）。
     * いま取得中のランキングも、これ以降は使い回しに書かせない（読み直す前に始まった別の期間の古い集計が、後から戻ってこないように）。
     */
    fun refresh() {
        RankingPeriod.entries.forEach { rankingRequestGenerations[it] = (rankingRequestGenerations[it] ?: 0L) + 1 }
        mutableState.update { state ->
            val shown = state.selection.rankingPeriod
            state.copy(rankings = if (shown == null) emptyMap() else state.rankings.filterKeys { it == shown })
        }
        startFetch(clearPosts = false, bypassRankingCache = true)
    }

    /**
     * 続きを読んで末尾に足す。取得中・続きなし・先頭から読み直している間は何もしない。続きの失敗の再試行もこれ。
     * 色で探す・ランキングは一括で読むので、続きは無い。ブロック中の一覧をまだ読めていないときも何もしない（先頭からの再試行＝[refresh] で読む）。
     */
    fun loadMore() {
        val current = mutableState.value
        if (current.selection.isColorMode || current.selection.isRankingMode) return
        if (current.isLoadingMore || current.isRefreshing || current.reachedEnd) return
        if (!hasBlockedListFor(currentViewer())) return
        val gen = generation
        val selection = current.selection
        mutableState.update { it.copy(isLoadingMore = true, error = null, failedWhileOffline = false) }
        scope.launch { loadNormal(selection, after = current.next, gen = gen, context = "GalleryViewModel.loadMorePosts") }
    }

    // ── 取得 ──

    /** いま見ている人（ログインしていなければ null）。 */
    private fun currentViewer(): Uid? = (session.value as? SessionState.SignedIn)?.uid

    /** [viewer] のブロック中の一覧を、一度でも読めているか。ログインしていなければ false。 */
    private fun hasBlockedListFor(viewer: Uid?): Boolean = viewer != null && blockedLoadedFor == viewer

    /** 取得したページから、ブロック中の人の投稿と、自分が消した投稿を除く。続きの有無と起点は変えない。 */
    private fun visiblePageOf(page: FeedPage): FeedPage {
        val unblocked = page.excludingAuthors(blocked)
        return unblocked.copy(posts = unblocked.posts.filterNot { it.postId in deletedIds })
    }

    /** 条件 [selection] で、サーバーに頼む並び順（絞り込み中は新着）。 */
    private fun pageSortOf(selection: GallerySelection): GalleryPageSort =
        if (selection.effectiveSortOrder == GallerySortOrder.POPULAR) GalleryPageSort.POPULAR else GalleryPageSort.NEWEST

    /**
     * 先頭から読み直して置き換える。[clearPosts] が true なら、読み始める前に一覧を空にする（条件を替えたとき）。
     * ブロック中の一覧を読めたら、読み直しを始めた後の知らせの分を足して置き換える。読めなければ、いま見ている人の分を
     * 一度でも読めていれば直前の集合で続け、読めていなければ投稿を読まずに失敗を表示する。
     */
    private fun startFetch(clearPosts: Boolean, bypassRankingCache: Boolean) {
        val gen = ++generation
        // 途中で人が替わっても、読んだ一覧を誰の分かと取り違えないよう、始めた時点の人を控える
        val viewer = currentViewer()
        // 一覧の取得を待つ間に知らせが届くので、空にするのは待つ前（launch の外）で行う
        blockedSinceRefresh = emptySet()
        mutableState.update {
            it.copy(
                posts = if (clearPosts) emptyList() else it.posts,
                next = if (clearPosts) null else it.next,
                isRefreshing = true,
                isLoadingMore = false,
                reachedEnd = false,
                error = null,
                failedWhileOffline = false,
            )
        }
        scope.launch {
            val result = blockListRepository.blockedIds()
            if (gen != generation) return@launch
            when (result) {
                is AppResult.Ok -> {
                    blocked = result.value + blockedSinceRefresh
                    blockedLoadedFor = viewer
                }
                is AppResult.Err -> if (!hasBlockedListFor(viewer)) {
                    // 記録は BlockListRepository が済ませているので、ここでは表示だけにする
                    showFailure(result.error, replacing = true)
                    return@launch
                }
            }
            // 世代が合っているので、条件は取得を始めたときのまま
            val selection = mutableState.value.selection
            val period = selection.rankingPeriod
            when {
                period != null -> loadRanking(period, gen, bypassRankingCache)
                selection.isColorMode -> loadColor(requireNotNull(selection.color), gen)
                else -> loadNormal(selection, after = null, gen = gen, context = "GalleryViewModel.fetchPosts")
            }
        }
    }

    /**
     * 新着・人気のページを [after] から 1 ページ読み、表示が 0 件で続きがあれば、合計 [MAX_PAGES_PER_LOAD] ページまで続けて読む。
     * [after] が null なら先頭からで、最初のページで一覧を置き換える。
     */
    private suspend fun loadNormal(selection: GallerySelection, after: RawCursor?, gen: Long, context: String) {
        var cursor = after
        var pagesRead = 0
        while (true) {
            val result = repository.loadPage(pageSortOf(selection), selection.timeOfDay, selection.skyType, cursor)
            if (gen != generation) return
            when (result) {
                is AppResult.Err -> {
                    fail(result.error, context, replacing = cursor == null)
                    return
                }
                is AppResult.Ok -> {
                    pagesRead++
                    val page = visiblePageOf(result.value)
                    val replace = cursor == null
                    // シャッフル中なら、新しく読んだ分だけを並べ替える（見た写真が飛び回らないように）。入れた直後の取得にも効くよう、適用時の値を見る
                    val shown = if (mutableState.value.isShuffled) page.posts.shuffled(random) else page.posts
                    mutableState.update {
                        it.copy(
                            posts = if (replace) distinctPosts(shown) else mergeDistinctPosts(it.posts, shown),
                            next = page.next,
                            reachedEnd = page.reachedEnd,
                        )
                    }
                    // 表示が 0 件で続きがあるページだけ、上限まで続けて読む（続きの有無はページの reachedEnd＝変換前に読んだ件数だけで決める）
                    if (page.posts.isNotEmpty() || page.reachedEnd || pagesRead >= MAX_PAGES_PER_LOAD) break
                    cursor = page.next
                }
            }
        }
        mutableState.update { it.copy(isRefreshing = false, isLoadingMore = false) }
    }

    /** 色 [color] で探す。一括で読み、続きは無い（ブロック中の人の投稿は除く）。 */
    private suspend fun loadColor(color: String, gen: Long) {
        val result = repository.loadColorPage(color)
        if (gen != generation) return
        when (result) {
            is AppResult.Err -> fail(result.error, "GalleryViewModel.fetchPosts", replacing = true)
            is AppResult.Ok -> {
                val page = visiblePageOf(result.value)
                val shown = if (mutableState.value.isShuffled) page.posts.shuffled(random) else page.posts
                mutableState.update {
                    it.copy(posts = distinctPosts(shown), next = null, reachedEnd = true, isRefreshing = false, isLoadingMore = false)
                }
            }
        }
    }

    /**
     * 期間 [period] のランキングを出す。使い回しが新しければそれを、無ければ（または [bypassCache]）集計し直す。
     * 一括で読むので続きは無い。シャッフルはしない。
     */
    private suspend fun loadRanking(period: RankingPeriod, gen: Long, bypassCache: Boolean) {
        val current = now()
        val cached = if (bypassCache) null else mutableState.value.rankings[period]?.takeIf { isRankingCacheFresh(it.fetchedAt, current) }
        val ranking = if (cached != null) {
            cached
        } else {
            val requestGeneration = (rankingRequestGenerations[period] ?: 0L) + 1
            rankingRequestGenerations[period] = requestGeneration
            val epochAtStart = epoch
            when (val result = repository.loadRanking(period, blocked, current)) {
                is AppResult.Err -> {
                    // 取り直しが失敗したら、その期間の使い回しも捨てる（古い順位が、次に開いたとき成功として出ないように。iOS は取り直す）。
                    // より新しい取得が始まっていたり、ログアウトをまたいだりした失敗では触らない
                    if (epoch == epochAtStart && rankingRequestGenerations[period] == requestGeneration) {
                        mutableState.update { it.copy(rankings = it.rankings - period) }
                    }
                    if (gen == generation) fail(result.error, "GalleryViewModel.fetchPosts", replacing = true)
                    return
                }
                is AppResult.Ok -> {
                    // 集計している間に消した投稿は、使い回しに書く前に除く（順位は詰め直さない。別の期間を見ている間に届いた結果でも同じ）
                    val loaded = result.value.copy(entries = result.value.entries.filterNot { it.postId in deletedIds })
                    // より新しい同じ期間の取得が始まっていたら、使い回しには書かない（古い結果で順位の元データを上書きしない）。
                    // ログアウトをまたいだ結果も書かない
                    if (epoch == epochAtStart && rankingRequestGenerations[period] == requestGeneration) {
                        mutableState.update { it.copy(rankings = it.rankings + (period to loaded)) }
                        // 読み取り量が上限に近づいていないかを運用で見るための計測（iOS: GalleryViewModel.swift:428）
                        analytics.logEvent(
                            EventName.RANKING_LOADED,
                            mapOf(
                                "period" to ParamValue.S(period.raw),
                                "entry_count" to ParamValue.L(loaded.entries.size.toLong()),
                                "like_count" to ParamValue.L(loaded.likeCount.toLong()),
                                "is_truncated" to ParamValue.B(loaded.isTruncated),
                            ),
                        )
                    }
                    loaded
                }
            }
        }
        if (gen != generation) return

        // 使い回しの中身にはブロック中の人の投稿が残りうるので、出すときに必ず除く（順位は詰め直さない）。消した投稿も、出す前にもう一度除く
        val shown = ranking.entries.map { it.post }.filter { it.userId !in blocked && it.postId !in deletedIds }
        mutableState.update {
            it.copy(posts = distinctPosts(shown), next = null, reachedEnd = true, isRefreshing = false, isLoadingMore = false)
        }
        if (shown.isNotEmpty()) {
            val uids = shown.mapTo(mutableSetOf()) { it.userId }
            scope.launch { authorProfileCache.ensure(uids) }
        }
    }

    /**
     * 取得の失敗を記録して状態に反映する（要件 4.12 と同じ：記録と表示はここ）。[replacing] が true（先頭からの取得）なら古い一覧を残さない。
     * 続きの取得の失敗は、一覧を残したまま末尾に失敗と再試行を出す。
     */
    private fun fail(error: AppError, context: String, replacing: Boolean) {
        analytics.logError(error, context)
        showFailure(error, replacing)
    }

    /** 取得の失敗を状態に反映する（記録はしない。記録が済んでいる失敗はこれだけを呼ぶ）。[replacing] の意味は [fail] と同じ。 */
    private fun showFailure(error: AppError, replacing: Boolean) {
        val offline = !isOnline.value
        mutableState.update {
            it.copy(
                posts = if (replacing) emptyList() else it.posts,
                next = if (replacing) null else it.next,
                reachedEnd = if (replacing) false else it.reachedEnd,
                isRefreshing = false,
                isLoadingMore = false,
                error = error,
                failedWhileOffline = offline,
            )
        }
    }

    // ── 知らせの反映 ──

    /**
     * 自分が作った投稿 [post] を、ランキング以外の表示に反映する。公開でない投稿はギャラリーに出ないので何もしない。
     * ランキングを出している間も何もしない（新着などへ戻るときに先頭から読み直すので、そこで出る）。
     *
     * - 投稿を並べているとき：今の一覧を残したまま、先頭のページ（色で探すでは全部）を静かに読み、[post] だけを差し込む（[insertCreated]）。
     * - 先頭から読んでいる途中：その取得は [post] を作る前に始めたものかもしれないので、同じ条件で始め直す（表示中の一覧は残る）。
     * - 投稿が 1 件も並んでいないとき（空・失敗の表示）：守る並びが無いので、ふつうに先頭から読み直す。
     */
    private fun reflectCreated(post: PostView) {
        if (post.visibility != Visibility.PUBLIC || currentViewer() == null) return
        val current = mutableState.value
        if (current.selection.isRankingMode) return
        if (current.isRefreshing || current.posts.isEmpty()) {
            startFetch(clearPosts = false, bypassRankingCache = false)
            return
        }
        // 世代は進めない（進めると、読んでいる途中の続きを捨ててしまう）。条件が替わる・読み直す・ログアウトすると世代が変わり、結果は捨てる
        val gen = generation
        val selection = current.selection
        scope.launch { insertCreated(post.postId, selection, gen) }
    }

    /**
     * 条件 [selection] で静かに読み直し、作った投稿 [postId] だけを今の一覧に差し込む（置く所は [insertCreatedPost]）。
     * 条件に当たらず、読んだ中に無ければ何も変えない。失敗したら記録だけして、一覧も失敗の表示も変えない（次の読み直しで出る）。
     */
    private suspend fun insertCreated(postId: PostId, selection: GallerySelection, gen: Long) {
        val color = selection.color
        val result = if (color != null) {
            repository.loadColorPage(color)
        } else {
            repository.loadPage(pageSortOf(selection), selection.timeOfDay, selection.skyType, after = null)
        }
        if (gen != generation) return
        when (result) {
            is AppResult.Err -> analytics.logError(result.error, "GalleryViewModel.fetchPosts")
            is AppResult.Ok -> {
                val fresh = visiblePageOf(result.value).posts
                mutableState.update { it.copy(posts = insertCreatedPost(it.posts, fresh, postId, atHead = it.isShuffled)) }
            }
        }
    }

    /**
     * 自分が消した投稿 [postId] を、表示中の一覧とランキングの使い回しから除く。使い回しは、順位を詰め直さず、
     * 集計した時刻もそのままにする（消してもキャッシュの寿命を延ばさない）。消した ID は覚えておき、取得中の結果からも除く（[deletedIds]）。
     */
    private fun removeDeleted(postId: PostId) {
        deletedIds = deletedIds + postId
        mutableState.update { state ->
            state.copy(
                posts = state.posts.filterNot { it.postId == postId },
                rankings = state.rankings.mapValues { (_, ranking) ->
                    if (ranking.entries.any { it.postId == postId }) {
                        ranking.copy(entries = ranking.entries.filterNot { it.postId == postId })
                    } else {
                        ranking
                    }
                },
            )
        }
    }

    /**
     * ブロックした [uid] の投稿を、表示中の一覧から除き、続きのページでも除くようにブロック中の集合に足す（読み直さない）。
     * 先頭からの読み直しの途中に届いても消えないように、その世代の知らせの分にも足す。
     */
    private fun excludeBlocked(uid: Uid) {
        blocked = blocked + uid
        blockedSinceRefresh = blockedSinceRefresh + uid
        mutableState.update { state -> state.copy(posts = state.posts.filterNot { it.userId == uid }) }
    }

    internal companion object {
        /** 1 回の読み込みで読むページの合計の上限（iOS: PaginatedPostsViewModel.maxPagesPerLoad）。 */
        const val MAX_PAGES_PER_LOAD = 3

        /** 絞り込み・色の計測で、解除したときの値。 */
        private const val CLEARED = "cleared"
    }
}
