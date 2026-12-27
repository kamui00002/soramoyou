// ⭐️ 検索の画面の状態：条件の選択・検索の実行・ブロックの除外・失敗の表示と記録（iOS: ViewModels/SearchViewModel.swift）
package com.yoshidometoru.soramoyou.feature.search

import androidx.lifecycle.ViewModel
import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.WriteCapability
import com.yoshidometoru.soramoyou.contract.model.SkyType
import com.yoshidometoru.soramoyou.contract.model.TimeOfDay
import com.yoshidometoru.soramoyou.data.model.AuthorDisplay
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.data.remote.write.WriteGate
import com.yoshidometoru.soramoyou.data.repository.AuthorProfileCache
import com.yoshidometoru.soramoyou.data.repository.BlockListRepository
import com.yoshidometoru.soramoyou.data.repository.BlockedUsers
import com.yoshidometoru.soramoyou.data.repository.LikeCountOverride
import com.yoshidometoru.soramoyou.data.repository.LikeStateStore
import com.yoshidometoru.soramoyou.data.repository.SessionState
import com.yoshidometoru.soramoyou.platform.AnalyticsFacade
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.launchIn
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

/**
 * 検索の画面の状態（iOS の SearchViewModel の @Published 5 つ。SearchViewModel.swift:13-22）。
 *
 * @property criteria 入力欄と、選んだ色・時間帯・空の種類。
 * @property results 検索の結果（ブロック中のユーザーの投稿は除いてある）。新しい順。
 * @property isLoading 検索中。
 * @property error 直前の検索の失敗。次の検索を始めたら消す。
 * @property failedWhileOffline [error] が起きた時点でオフラインだったか（オフラインの表示を出すのはこのときだけ）。
 */
data class SearchUiState(
    val criteria: SearchCriteria = SearchCriteria(),
    val results: List<PostView> = emptyList(),
    val isLoading: Boolean = false,
    val error: AppError? = null,
    val failedWhileOffline: Boolean = false,
)

/**
 * 検索の画面の ViewModel。iOS の `SearchViewModel` の動きを写し、次の点だけ変える。
 *
 * - 色・時間帯・空の種類のチップは、選んでいないものを押すと、他の条件とハッシュタグの入力を消してその 1 つで検索する
 *   （iOS: searchByColor・searchByTimeOfDay・searchBySkyType）。選んでいるものをもう一度押すと、選びを外すだけで検索も結果の消去もしない
 *   （SearchView.swift:157・:206・:238）。ハッシュタグの入力と検索のボタンは、入力の条件のまま検索する（performSearch）。
 * - 検索を始めるたびに世代を 1 進め、古い世代の結果は捨てる（iOS の activeSearchToken）。iOS の clearSearch は走っている検索を止めず、
 *   クリアの後に結果が現れうるが、ここではクリアも世代を進めて、結果が現れないようにする（読み込み中の表示も止める）。
 * - ブロック中のユーザーの投稿は結果に出さない（iOS の検索は除かない。Android はどの一覧にも出さない決まり）。検索のたびに
 *   [BlockListRepository.blockedIds] を読み、読めたら、読み始めた後の知らせの分を足して置き換える。読めなければ直前の集合を保つ
 *   （空にすると、この画面でブロックした人の投稿が戻るため。FeedViewModel と同じ）。ただし、いま見ている人の一覧を一度も読めていなければ、
 *   検索せずに失敗の表示にする（再試行できる。DailyPickViewModel と同じ考え方）。知らせ（[blockedUsers]）を受けたら、表示中の結果からもすぐ除く。
 * - 結果の投稿者の名前（[AuthorProfileCache.ensure]）といいね済み（[LikeStateStore.refresh]）を読む。iOS の検索のカードは
 *   どちらも出さないが、Android のカードはいいねのボタンを必ず出すので、他の画面と同じく状態をそろえる。
 * - 失敗は iOS の警告のダイアログでなく、結果の欄の表示（[searchContentOf]）で出す。記録は iOS と同じ発生箇所 `SearchViewModel.performSearch`。
 * - 自分が消した投稿は、知らせ（[deletedPosts]）を受けて結果から除く。
 * - ログアウトしたら、状態を捨てて走っている検索の結果も書き戻さない。
 *
 * 画面名「検索」は ViewModel でなく、行き先の組み立て（SearchNavGraph）が戻る履歴の 1 枚ごとに 1 回送る。
 *
 * @param isOnline 接続の有無。失敗した時点の値を [SearchUiState.failedWhileOffline] に残す。
 * @param session 認証状態。未ログインになったら状態を捨てる。いま見ている人の uid もここから読む。
 * @param scope この ViewModel の viewModelScope（FeedViewModel と同じ理由で外から渡す）。
 */
class SearchViewModel(
    private val searchRepository: SearchRepository,
    private val blockListRepository: BlockListRepository,
    private val authorProfileCache: AuthorProfileCache,
    private val likeStateStore: LikeStateStore,
    writeGate: WriteGate,
    private val analytics: AnalyticsFacade,
    val isOnline: StateFlow<Boolean>,
    private val session: StateFlow<SessionState>,
    private val scope: CoroutineScope,
    blockedUsers: BlockedUsers,
    deletedPosts: Flow<PostId> = emptyFlow(),
) : ViewModel(scope) {

    private val mutableState = MutableStateFlow(SearchUiState())

    val state: StateFlow<SearchUiState> = mutableState.asStateFlow()

    private val mutableSearchStarted = MutableSharedFlow<Unit>(replay = 0, extraBufferCapacity = 1, onBufferOverflow = BufferOverflow.DROP_OLDEST)

    /**
     * 検索を実際に始めたときだけ出す 1 回きりの知らせ（画面が結果の所へ送る合図）。条件が無くて読まずに終わるときと、
     * 選びを外すだけの操作では出さない。再生しない（回転・詳細からの戻り・タブの行き来で、もう一度送らない）。
     * 受け手がいなくても詰まらない（古い知らせを捨てる）。状態でなく知らせにしているのは、状態から送ると上の戻りでも動くため。
     */
    val searchStarted: SharedFlow<Unit> = mutableSearchStarted

    /** 投稿者の表示（uid → 名前とアイコン）。 */
    val authors: StateFlow<Map<Uid, AuthorDisplay>> = authorProfileCache.authors

    /** いいね済みの投稿（全画面で共有）。 */
    val liked: StateFlow<Set<PostId>> = likeStateStore.liked

    /** 押した結果のいいね数（全画面で共有）。 */
    val likeCountOverrides: StateFlow<Map<PostId, LikeCountOverride>> = likeStateStore.countOverrides

    /** いいねのボタンを押せるか。 */
    val canLike: Boolean = writeGate.isEnabled(WriteCapability.LIKE)

    /** 検索を始めるたび（とクリア・ログアウト）に 1 進める。始めたときの値と違えば、その結果は捨てる。 */
    private var generation = 0L

    /** ブロック中の uid（検索のたびに読んだ一覧と、この画面で知らせを受けた uid）。 */
    private var blocked: Set<Uid> = emptySet()

    /** いまの検索を始めた後に、知らせで足したブロックの uid。一覧を読めたときに足す（FeedViewModel の blockedSinceRefresh と同じ理由）。 */
    private var blockedSinceSearch: Set<Uid> = emptySet()

    /** ブロック中の一覧を最後に読めた人。取得に失敗したとき、同じ人なら直前の集合で続けてよい（DailyPickViewModel と同じ）。 */
    private var blockedLoadedFor: Uid? = null

    init {
        session
            .filter { it == SessionState.SignedOut }
            .onEach {
                generation++
                blocked = emptySet()
                blockedSinceSearch = emptySet()
                blockedLoadedFor = null
                mutableState.value = SearchUiState()
            }
            .launchIn(scope)
        deletedPosts.onEach(::removeDeleted).launchIn(scope)
        blockedUsers.events.onEach(::excludeBlocked).launchIn(scope)
    }

    /** ハッシュタグの入力欄が変わった。検索はしない（iOS も検索のボタンか確定で始める）。 */
    fun onHashtagChange(text: String) {
        mutableState.update { it.copy(criteria = it.criteria.copy(hashtag = text)) }
    }

    /** 入力欄の × を押した（iOS: SearchView.swift:125）。 */
    fun clearHashtag() = onHashtagChange("")

    /** 色のチップを押した。選んでいる色なら外すだけ、そうでなければその色だけで検索する。 */
    fun onColorTapped(hex: String) {
        if (mutableState.value.criteria.color == hex) {
            mutableState.update { it.copy(criteria = it.criteria.copy(color = null)) }
        } else {
            mutableState.update { it.copy(criteria = SearchCriteria(color = hex)) }
            search()
        }
    }

    /** 時間帯のチップを押した。 */
    fun onTimeOfDayTapped(timeOfDay: TimeOfDay) {
        if (mutableState.value.criteria.timeOfDay == timeOfDay) {
            mutableState.update { it.copy(criteria = it.criteria.copy(timeOfDay = null)) }
        } else {
            mutableState.update { it.copy(criteria = SearchCriteria(timeOfDay = timeOfDay)) }
            search()
        }
    }

    /** 空の種類のチップを押した。 */
    fun onSkyTypeTapped(skyType: SkyType) {
        if (mutableState.value.criteria.skyType == skyType) {
            mutableState.update { it.copy(criteria = it.criteria.copy(skyType = null)) }
        } else {
            mutableState.update { it.copy(criteria = SearchCriteria(skyType = skyType)) }
            search()
        }
    }

    /** 色の選びを外す（「クリア」。iOS: SearchView.swift:180-182）。検索も結果の消去もしない。 */
    fun clearColor() {
        mutableState.update { it.copy(criteria = it.criteria.copy(color = null)) }
    }

    /**
     * 今の条件で検索する（iOS: performSearch）。条件が 1 つも無ければ、読まずに結果を空にして終わる。
     * 前の結果は検索を始めた時点で消す（iOS と同じ。読み込み中の表示になる）。
     */
    fun search() {
        val gen = ++generation
        val plan = searchPlanOf(mutableState.value.criteria)
        if (plan == null) {
            mutableState.update { it.copy(results = emptyList(), isLoading = false, error = null, failedWhileOffline = false) }
            return
        }
        // 一覧の取得を待つ間に知らせが届くので、空にするのは待つ前（launch の外）で行う
        blockedSinceSearch = emptySet()
        mutableState.update { it.copy(results = emptyList(), isLoading = true, error = null, failedWhileOffline = false) }
        // 状態を替えた後に知らせる（受けた画面が読み込み中の表示へ送れるように）
        mutableSearchStarted.tryEmit(Unit)
        // 途中で人が替わっても、読んだ一覧を誰の分かと取り違えないよう、始めた時点の人を控える
        val viewer = (session.value as? SessionState.SignedIn)?.uid
        scope.launch {
            val blockedResult = blockListRepository.blockedIds()
            if (gen != generation) return@launch
            when (blockedResult) {
                is AppResult.Ok -> {
                    blocked = blockedResult.value + blockedSinceSearch
                    blockedLoadedFor = viewer
                }
                is AppResult.Err -> if (viewer == null || blockedLoadedFor != viewer) {
                    // 記録は BlockListRepository が済ませているので、ここでは表示だけにする
                    val offline = !isOnline.value
                    mutableState.update { it.copy(isLoading = false, error = blockedResult.error, failedWhileOffline = offline) }
                    return@launch
                }
            }
            when (val result = searchRepository.search(plan)) {
                is AppResult.Err -> {
                    if (gen != generation) return@launch
                    analytics.logError(result.error, "SearchViewModel.performSearch")
                    val offline = !isOnline.value
                    mutableState.update { it.copy(isLoading = false, error = result.error, failedWhileOffline = offline) }
                }
                is AppResult.Ok -> {
                    if (gen != generation) return@launch
                    // 同じ投稿を二重に並べない（一覧の鍵が重なると落ちる）。ブロックは、読んでいる間に届いた分も含めて今の集合で除く
                    val visible = result.value.filterNot { it.userId in blocked }.distinctBy { it.postId }
                    mutableState.update { it.copy(results = visible, isLoading = false) }
                    if (visible.isNotEmpty()) {
                        val uids = visible.mapTo(mutableSetOf()) { it.userId }
                        scope.launch { authorProfileCache.ensure(uids) }
                        val postIds = visible.map { it.postId }
                        scope.launch { likeStateStore.refresh(postIds) }
                    }
                }
            }
        }
    }

    /** 条件も結果も失敗の表示も消す（「検索条件をクリア」「条件をクリア」。iOS: clearSearch）。走っている検索の結果は捨てる。 */
    fun clear() {
        generation++
        mutableState.value = SearchUiState()
    }

    /** 投稿 [post] のいいねを押す。基準の数は、画面が持っているその投稿の likesCount。 */
    fun toggleLike(post: PostView) {
        scope.launch { likeStateStore.toggle(post.postId, post.likesCount) }
    }

    /** 自分が消した投稿 [postId] を結果から除く。 */
    private fun removeDeleted(postId: PostId) {
        mutableState.update { state -> state.copy(results = state.results.filterNot { it.postId == postId }) }
    }

    /** ブロックした [uid] の投稿を、表示中の結果から除き、この後の検索でも除くように集合に足す（読み直さない）。 */
    private fun excludeBlocked(uid: Uid) {
        blocked = blocked + uid
        blockedSinceSearch = blockedSinceSearch + uid
        mutableState.update { state -> state.copy(results = state.results.filterNot { it.userId == uid }) }
    }
}
