// ⭐️ タグ詳細の画面の状態：そのタグの投稿の先頭から・続きの取得、ブロックの除外、0 件のページの先読み、失敗の表示と記録（iOS: ViewModels/TagDetailViewModel.swift）
package com.yoshidometoru.soramoyou.feature.search

import androidx.lifecycle.ViewModel
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.WriteCapability
import com.yoshidometoru.soramoyou.data.model.AuthorDisplay
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.data.remote.read.RawCursor
import com.yoshidometoru.soramoyou.data.remote.write.WriteGate
import com.yoshidometoru.soramoyou.data.repository.AuthorProfileCache
import com.yoshidometoru.soramoyou.data.repository.BlockListRepository
import com.yoshidometoru.soramoyou.data.repository.BlockedUsers
import com.yoshidometoru.soramoyou.data.repository.LikeCountOverride
import com.yoshidometoru.soramoyou.data.repository.LikeStateStore
import com.yoshidometoru.soramoyou.data.repository.SessionState
import com.yoshidometoru.soramoyou.data.repository.ShownPostsListener
import com.yoshidometoru.soramoyou.data.repository.TagFollowRepository
import com.yoshidometoru.soramoyou.feature.feed.FeedUiState
import com.yoshidometoru.soramoyou.feature.feed.FeedViewModel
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

/**
 * タグ詳細の画面の ViewModel。iOS の `TagDetailViewModel`＋`PaginatedPostsViewModel` を写す。状態の型と表示の決め方は
 * フィードと同じもの（[FeedUiState]・feedContentOf）を使い、動きも [FeedViewModel] と同じ作りにする
 * （世代で古い結果を捨てる・変換前に読んだ件数で続きの有無を決める・ブロックで 0 件になったページは上限つきで次を読む）。
 * フィードと違う点：
 *
 * - 読むのは [tag] の公開投稿（[TagFeedRepository]）。タグは `#` を含まない保存されたままの文字で、変えずに渡す。
 * - 作った投稿の知らせは受けない（iOS のタグ詳細も受けない。次の読み直しで出る）。通報・ブロックの操作も無い（iOS のカードに「…」が無い）。
 * - 先読みの上限は [FeedViewModel] と同じ 3 ページ。iOS の `maxPagesPerLoad`（3）は「1 回の読み込みで読む総ページ数」で、
 *   ここは「0 件のページの後に続けて読む数」なので、最悪の読み込み数が 1 つ多い（FeedViewModel の PR #154 と同じ数え方）。
 * - ブロック中の uid の取得に失敗したら、直前の集合を保つ（iOS は空にする。FeedViewModel と同じ理由）。ただし、いま見ている人の一覧を
 *   一度も読めていなければ、投稿は読まずに取得の失敗として出す（再試行できる。DailyPickViewModel と同じ考え方。FeedViewModel とは違う）。
 * - 失敗の記録の発生箇所は `TagDetailViewModel.refresh`・`TagDetailViewModel.loadMore`（iOS は `.fetchPosts`・`.loadMorePosts`）。
 * - 同じ投稿を二重に並べない（続きの中に既にある投稿は足さない。一覧の鍵が重なると落ちるため）。
 * - タグのフォローは [tagFollow] が別に持つ（一覧が 0 件や失敗でも使えるように）。
 *
 * @param tag `#` を含まないタグ。
 * @param shownPosts 表示する投稿を 1 ページ読むたびに、いいねの確認と並べて呼ぶ口（お気に入りの確認）。既定は何もしない。
 */
class TagDetailViewModel(
    val tag: String,
    private val tagFeedRepository: TagFeedRepository,
    private val blockListRepository: BlockListRepository,
    private val authorProfileCache: AuthorProfileCache,
    private val likeStateStore: LikeStateStore,
    writeGate: WriteGate,
    private val analytics: AnalyticsFacade,
    val isOnline: StateFlow<Boolean>,
    private val session: StateFlow<SessionState>,
    private val scope: CoroutineScope,
    blockedUsers: BlockedUsers,
    tagFollowRepository: TagFollowRepository,
    deletedPosts: Flow<PostId> = emptyFlow(),
    private val shownPosts: ShownPostsListener = ShownPostsListener.NONE,
) : ViewModel(scope) {

    private val mutableState = MutableStateFlow(FeedUiState())

    val state: StateFlow<FeedUiState> = mutableState.asStateFlow()

    /** 投稿者の表示（uid → 名前とアイコン）。 */
    val authors: StateFlow<Map<Uid, AuthorDisplay>> = authorProfileCache.authors

    /** いいね済みの投稿（全画面で共有）。 */
    val liked: StateFlow<Set<PostId>> = likeStateStore.liked

    /** 押した結果のいいね数（全画面で共有）。 */
    val likeCountOverrides: StateFlow<Map<PostId, LikeCountOverride>> = likeStateStore.countOverrides

    /** いいねのボタンを押せるか。 */
    val canLike: Boolean = writeGate.isEnabled(WriteCapability.LIKE)

    /** このタグのフォローの状態。FOLLOW が無効なビルドでは、読まずボタンも出さない。 */
    val tagFollow: TagFollowController = TagFollowController(
        tag = tag,
        repository = tagFollowRepository,
        analytics = analytics,
        isOnline = isOnline,
        enabled = writeGate.isEnabled(WriteCapability.FOLLOW) && session.value is SessionState.SignedIn,
        scope = scope,
    )

    /** 先頭から読み直すたび（とログアウト）に 1 進める。取得を始めたときの値と違えば、その結果は捨てる。 */
    private var generation = 0L

    /** ブロック中の uid（先頭から読んだときに得た一覧と、この画面で知らせを受けた uid）。続きでも使い回す。 */
    private var blocked: Set<Uid> = emptySet()

    /** いまの読み直しを始めた後に、知らせで足したブロックの uid（FeedViewModel の blockedSinceRefresh と同じ理由）。 */
    private var blockedSinceRefresh: Set<Uid> = emptySet()

    /** ブロック中の一覧を最後に読めた人。取得に失敗したとき、同じ人なら直前の集合で続けてよい（DailyPickViewModel と同じ）。 */
    private var blockedLoadedFor: Uid? = null

    init {
        session
            .filter { it == SessionState.SignedOut }
            .onEach {
                generation++
                blocked = emptySet()
                blockedSinceRefresh = emptySet()
                blockedLoadedFor = null
                mutableState.value = FeedUiState()
            }
            .launchIn(scope)
        deletedPosts.onEach(::removeDeleted).launchIn(scope)
        blockedUsers.events.onEach(::excludeBlocked).launchIn(scope)
        refresh()
    }

    /**
     * 呼ぶたびに画面名「タグ詳細」と、イベント `tag_detail_opened` を送る（iOS: TagDetailView.swift:118-122）。
     * 画面が呼ぶのは戻る履歴の 1 枚ごとに 1 回（回転・戻りでは呼ばない：SearchNavGraph）。
     *
     * 項目は流入元の `source` だけ。iOS は `tag`（他の利用者が書いた文字）も送るが、自由な文字を分析に入れないので送らない。
     * Android でタグ詳細を開く入口は投稿の詳細だけなので、`source` は iOS の同じ入口の値 `post_detail`。
     */
    fun onScreenShown() {
        analytics.logScreen(ScreenName.TAG_DETAIL)
        analytics.logEvent(EventName.TAG_DETAIL_OPENED, mapOf("source" to ParamValue.S(SOURCE_POST_DETAIL)))
    }

    /** 投稿 [post] のいいねを押す。基準の数は、画面が持っているその投稿の likesCount。 */
    fun toggleLike(post: PostView) {
        scope.launch { likeStateStore.toggle(post.postId, post.likesCount) }
    }

    /** 先頭から読み直して置き換える（最初の表示・引っ張って更新・再試行）。取得中の続きの結果は捨てる。 */
    fun refresh() {
        val gen = ++generation
        // 一覧の取得を待つ間に知らせが届くので、空にするのは待つ前（launch の外）で行う
        blockedSinceRefresh = emptySet()
        mutableState.update { it.copy(isRefreshing = true, isLoadingMore = false, error = null, failedWhileOffline = false) }
        // 途中で人が替わっても、読んだ一覧を誰の分かと取り違えないよう、始めた時点の人を控える
        val viewer = currentViewer()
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
                    val offline = !isOnline.value
                    mutableState.update {
                        it.copy(
                            posts = emptyList(),
                            next = null,
                            reachedEnd = false,
                            isRefreshing = false,
                            error = result.error,
                            failedWhileOffline = offline,
                        )
                    }
                    return@launch
                }
            }
            load(after = null, gen = gen, context = "TagDetailViewModel.refresh")
        }
    }

    /** いま見ている人（ログインしていなければ null）。 */
    private fun currentViewer(): Uid? = (session.value as? SessionState.SignedIn)?.uid

    /** [viewer] のブロック中の一覧を、一度でも読めているか。ログインしていなければ false。 */
    private fun hasBlockedListFor(viewer: Uid?): Boolean = viewer != null && blockedLoadedFor == viewer

    /**
     * 続きを読んで末尾に足す。取得中・続きなし・先頭から読み直している間は何もしない。続きの失敗の再試行もこれ。
     * ブロック中の一覧をまだ読めていないときも何もしない（先頭からの再試行＝[refresh] で読む）。
     */
    fun loadMore() {
        val current = mutableState.value
        if (current.isLoadingMore || current.isRefreshing || current.reachedEnd) return
        if (!hasBlockedListFor(currentViewer())) return
        val gen = generation
        mutableState.update { it.copy(isLoadingMore = true, error = null, failedWhileOffline = false) }
        scope.launch { load(after = current.next, gen = gen, context = "TagDetailViewModel.loadMore") }
    }

    /** 自分が消した投稿 [postId] を一覧から除く。 */
    private fun removeDeleted(postId: PostId) {
        mutableState.update { state -> state.copy(posts = state.posts.filterNot { it.postId == postId }) }
    }

    /** ブロックした [uid] の投稿を、表示中の一覧から除き、続きのページでも除くように集合に足す（読み直さない）。 */
    private fun excludeBlocked(uid: Uid) {
        blocked = blocked + uid
        blockedSinceRefresh = blockedSinceRefresh + uid
        mutableState.update { state -> state.copy(posts = state.posts.filterNot { it.userId == uid }) }
    }

    /** [after] から 1 ページ読み、表示が 0 件で続きがあれば上限まで続けて読む。1 ページ読むごとに状態へ反映する。 */
    private suspend fun load(after: RawCursor?, gen: Long, context: String) {
        var cursor = after
        var followUps = 0
        while (true) {
            val result = tagFeedRepository.loadPage(tag, cursor)
            if (gen != generation) return
            when (result) {
                is AppResult.Err -> {
                    analytics.logError(result.error, context)
                    val offline = !isOnline.value
                    mutableState.update {
                        it.copy(
                            // 先頭からの取得の失敗では古い一覧を残さない（iOS も読み直しの前に空にする）
                            posts = if (cursor == null) emptyList() else it.posts,
                            next = if (cursor == null) null else it.next,
                            reachedEnd = if (cursor == null) false else it.reachedEnd,
                            isRefreshing = false,
                            isLoadingMore = false,
                            error = result.error,
                            failedWhileOffline = offline,
                        )
                    }
                    return
                }
                is AppResult.Ok -> {
                    val page = result.value.excludingAuthors(blocked)
                    val replace = cursor == null
                    var added: List<PostView> = emptyList()
                    mutableState.update {
                        // 既にある投稿は足さない（同じ投稿を二重に並べない）。先頭からのときは、ページの中の重なりだけ除く
                        val known = if (replace) emptySet() else it.posts.mapTo(mutableSetOf()) { post -> post.postId }
                        added = page.posts.filterNot { post -> post.postId in known }.distinctBy { post -> post.postId }
                        it.copy(
                            posts = if (replace) added else it.posts + added,
                            next = page.next,
                            reachedEnd = page.reachedEnd,
                        )
                    }
                    if (added.isNotEmpty()) {
                        val uids = added.mapTo(mutableSetOf()) { it.userId }
                        scope.launch { authorProfileCache.ensure(uids) }
                        val postIds = added.map { it.postId }
                        scope.launch { likeStateStore.refresh(postIds) }
                        scope.launch { shownPosts.onShown(postIds) }
                    }
                    // 表示が 0 件で続きがあるページだけ、上限まで続けて読む（続きの有無はページの reachedEnd だけで決める）
                    if (page.posts.isNotEmpty() || page.reachedEnd || followUps >= FeedViewModel.MAX_EMPTY_PAGE_FOLLOW_UPS) break
                    followUps++
                    cursor = page.next
                }
            }
        }
        mutableState.update { it.copy(isRefreshing = false, isLoadingMore = false) }
    }

    internal companion object {
        /** `tag_detail_opened` の流入元。iOS の同じ入口（投稿の詳細）の値（HomeView.swift:1315）。 */
        const val SOURCE_POST_DETAIL = "post_detail"
    }
}
