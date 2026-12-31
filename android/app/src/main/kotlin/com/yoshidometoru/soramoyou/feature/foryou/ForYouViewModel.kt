// ⭐️ 「あなた向け」の画面の状態：選んだ側・読み始めの条件・先頭と続き・ブロックと削除・計測（android-for-you 要件 1〜9）
package com.yoshidometoru.soramoyou.feature.foryou

import androidx.lifecycle.ViewModel
import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.WriteCapability
import com.yoshidometoru.soramoyou.data.model.AuthorDisplay
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.data.remote.write.WriteGate
import com.yoshidometoru.soramoyou.data.repository.AuthorProfileCache
import com.yoshidometoru.soramoyou.data.repository.BlockedUsers
import com.yoshidometoru.soramoyou.data.repository.FollowEdits
import com.yoshidometoru.soramoyou.data.repository.ForYouCursor
import com.yoshidometoru.soramoyou.data.repository.ForYouMerger
import com.yoshidometoru.soramoyou.data.repository.ForYouRepository
import com.yoshidometoru.soramoyou.data.repository.ForYouSetup
import com.yoshidometoru.soramoyou.data.repository.ForYouTagSource
import com.yoshidometoru.soramoyou.data.repository.ForYouTags
import com.yoshidometoru.soramoyou.data.repository.LikeCountOverride
import com.yoshidometoru.soramoyou.data.repository.LikeStateStore
import com.yoshidometoru.soramoyou.data.repository.MergeMode
import com.yoshidometoru.soramoyou.data.repository.MergeResult
import com.yoshidometoru.soramoyou.data.repository.ModerationRepository
import com.yoshidometoru.soramoyou.data.repository.SessionState
import com.yoshidometoru.soramoyou.data.repository.ShownPostsListener
import com.yoshidometoru.soramoyou.data.repository.forYouStreamsOf
import com.yoshidometoru.soramoyou.feature.moderation.PostModeration
import com.yoshidometoru.soramoyou.platform.AnalyticsFacade
import com.yoshidometoru.soramoyou.platform.EventName
import com.yoshidometoru.soramoyou.platform.ForYouEventParam
import com.yoshidometoru.soramoyou.platform.HomeFeedEventParam
import com.yoshidometoru.soramoyou.platform.ParamValue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.launchIn
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

/** 一覧の位置。先頭に見えている項目の番号と、そのずれ。 */
internal data class ForYouListPosition(val index: Int = 0, val offset: Int = 0)

/**
 * ホームの「あなた向け」の状態と、ホームで選んだ側。
 *
 * - **選ばれるまで何も読まない。** 読み始めるのは [advanceIfVisible] だけで、作った時点でも、ページが組み立てられただけでも読まない
 * - 選んだ側（[selected]）はここだけが持ち、保存しない。だからタブの行き来や回転では残り、アプリを開き直すと「すべて」に戻る
 * - 混ぜる途中の状態（続きの起点）は変えない値で、成功したときだけ置き換える。続きに失敗したら、同じ位置から読み直せる
 * - 先頭から読み直すたびに世代を進め、古い世代の結果は捨てる
 * - この端末でフォロー・解除をしたら、次に見えたときに先頭から 1 回読み直す。読み始める前に番号を控えるので、読み込みの途中の変更も拾う
 * - 新しく作った投稿は差し込まない（次の先頭からの読み込みで当たれば出る）
 *
 * @param likeStateStore いいねの状態。「すべて」と同じ物を使うので、どちらで押しても両方に出る。
 * @param deletedPosts 自分が消した投稿の知らせ。
 * @param shownPosts 表示する投稿を 1 ページ読むたびに、いいねの確認と並べて呼ぶ口。
 */
internal class ForYouViewModel(
    private val repository: ForYouRepository,
    private val authorProfileCache: AuthorProfileCache,
    private val likeStateStore: LikeStateStore,
    writeGate: WriteGate,
    private val analytics: AnalyticsFacade,
    val isOnline: StateFlow<Boolean>,
    private val session: StateFlow<SessionState>,
    private val scope: CoroutineScope,
    moderationRepository: ModerationRepository,
    blockedUsers: BlockedUsers,
    deletedPosts: Flow<PostId>,
    private val followEdits: FollowEdits,
    private val shownPosts: ShownPostsListener,
) : ViewModel(scope) {

    private val mutableSelected = MutableStateFlow(HomeFeedSegment.ALL)

    /** ホームで選んだ側。 */
    val selected: StateFlow<HomeFeedSegment> = mutableSelected.asStateFlow()

    private val mutableState = MutableStateFlow(ForYouUiState())

    val state: StateFlow<ForYouUiState> = mutableState.asStateFlow()

    /** 投稿者の表示。まだ入っていない uid は読み込み中。 */
    val authors: StateFlow<Map<Uid, AuthorDisplay>> = authorProfileCache.authors

    val liked: StateFlow<Set<PostId>> = likeStateStore.liked

    val likeCountOverrides: StateFlow<Map<PostId, LikeCountOverride>> = likeStateStore.countOverrides

    /** いいねのボタンを押せるか。 */
    val canLike: Boolean = writeGate.isEnabled(WriteCapability.LIKE)

    /** 通報とブロック。「すべて」と同じ部品を、自分の分として 1 つ持つ。 */
    val moderation: PostModeration = PostModeration(moderationRepository, writeGate, isOnline, ::viewer, blockedUsers, scope)

    private val merger = ForYouMerger(fetch = repository::page)

    /** 続きの起点。先頭をまだ読めていなければ null。 */
    private var cursor: ForYouCursor? = null

    /** 先頭から読み直すたび（とログアウト）に進める。始めたときの値と違えば、その結果は捨てる。 */
    private var generation = 0L

    /** 最後に先頭から読み始めたときの、フォローの変更の番号。一度も読んでいなければ null。 */
    private var startedRevision: Long? = null

    /** ホームが前に出ているか。 */
    private var homeResumed = false

    /** ブロック中の人。先頭で読んだ一覧と、その後この端末でブロックした人。 */
    private var blocked: Set<Uid> = emptySet()

    /** いまの先頭からの読み込みを始めた後にブロックした人。サーバーの一覧は、その前の状態で返りうるので足し直す。 */
    private var blockedSinceRefresh: Set<Uid> = emptySet()

    /** ブロックの一覧を最後に読めた人。読めなかったとき、同じ人なら前の一覧で続けてよい。 */
    private var blockedLoadedFor: Uid? = null

    /** このログインの間に自分が消した投稿。読み込みの途中や手元に残った分も、足す前に除く。 */
    private var deleted: Set<PostId> = emptySet()

    /** 一覧の位置と、そのときの一覧の番号。 */
    private var savedPosition: Pair<Long, ForYouListPosition>? = null

    init {
        session.filter { it == SessionState.SignedOut }.onEach { reset() }.launchIn(scope)
        deletedPosts.onEach(::removeDeleted).launchIn(scope)
        blockedUsers.events.onEach(::excludeBlocked).launchIn(scope)
        // 書き込みが遅れて届き、もう「あなた向け」が見えているときも、その場で読み直す
        followEdits.revision.onEach { advanceIfVisible() }.launchIn(scope)
    }

    // ── 選んだ側と見えているか ──

    /** 切り替えを押した。同じ側なら何もしない。 */
    fun onSegmentPressed(segment: HomeFeedSegment) = select(segment, HomeFeedEventParam.VIA_TAP)

    /** めくりが [segment] で止まった。押した後に止まったときは同じ側なので、何もしない。 */
    fun onPageSettled(segment: HomeFeedSegment) = select(segment, HomeFeedEventParam.VIA_SWIPE)

    private fun select(segment: HomeFeedSegment, via: String) {
        if (segment == mutableSelected.value) return
        mutableSelected.value = segment
        analytics.logEvent(
            EventName.HOME_FEED_SEGMENT_CHANGED,
            mapOf(HomeFeedEventParam.SEGMENT to ParamValue.S(segment.analyticsValue), HomeFeedEventParam.VIA to ParamValue.S(via)),
        )
        advanceIfVisible()
    }

    /** ホームが前に出た（開いた・タブや上の画面から戻った）。 */
    fun onHomeResumed() {
        homeResumed = true
        advanceIfVisible()
    }

    /** ホームが前から外れた。 */
    fun onHomePaused() {
        homeResumed = false
    }

    /**
     * 見えていて、読むものがあれば読む。読み始めはここだけで決める。
     * - 一度も読んでいないか、読み始めた後にフォローが変わっていれば、先頭から
     * - 投稿がまだ 0 件で続きがあれば、続きを（0 件とは言わずに読み進める）
     * 失敗の後は、フォローが変わらない限り自動では読まない。
     */
    private fun advanceIfVisible() {
        val current = mutableState.value
        if (mutableSelected.value != HomeFeedSegment.FOR_YOU || !homeResumed || current.loading != ForYouLoading.NONE) return
        if (startedRevision != followEdits.revision.value) {
            refresh()
        } else if (current.posts.isEmpty() && !current.ended && current.error == null) {
            loadMore()
        }
    }

    // ── 先頭から ──

    /** 先頭から読み直して置き換える（最初の表示・引っ張って更新・再試行・自動の読み直し）。前の投稿は、結果が出るまで残す。 */
    fun refresh() {
        val me = viewer() ?: return
        val gen = ++generation
        // 何かを読む前に控える。読み終わった後に控えると、途中の変更を見逃す
        startedRevision = followEdits.revision.value
        blockedSinceRefresh = emptySet()
        mutableState.update { it.copy(loading = ForYouLoading.HEAD, started = true, error = null) }
        scope.launch { loadHead(me, gen) }
    }

    private suspend fun loadHead(me: Uid, gen: Long) {
        val setup = repository.prepare(me)
        if (gen != generation) return
        // 途中で抜けても記録が欠けないように、先に全部残す
        recordFailures(setup)
        when (val result = setup.blocked) {
            is AppResult.Ok -> {
                blocked = result.value + blockedSinceRefresh
                blockedLoadedFor = me
            }
            is AppResult.Err -> if (blockedLoadedFor != me) return failHead(failureOf(result.error))
        }
        val followees = when (val result = setup.followees) {
            is AppResult.Ok -> result.value
            is AppResult.Err -> return failHead(failureOf(result.error))
        }
        val tags = (setup.tags as? AppResult.Ok)?.value ?: ForYouTags(emptyList(), ForYouTagSource.NONE)
        val tagFailure = (setup.tags as? AppResult.Err)?.let { failureOf(it.error) }

        val streams = forYouStreamsOf(followees, tags.tags)
        val result = merger.advance(ForYouCursor.startOf(streams), MergeMode.HEAD) { it in blocked }
        if (gen != generation) return
        val advanced = when (result) {
            is MergeResult.Advanced -> result
            is MergeResult.Failed -> error("先頭からの読み込みは、失敗した本を外して続ける")
        }
        advanced.failures.forEach { analytics.logError(it, CONTEXT_REFRESH) }
        val partial = tagFailure ?: advanced.failures.firstOrNull()?.let(::failureOf)
        val posts = visible(advanced.posts)
        when {
            // 1 ページも読めた本が無い
            streams.isNotEmpty() && !advanced.anyPageRead -> return failHead(failureOf(advanced.failures.first()))
            // 一部を読めないまま 0 件で読み終えた。「0 件」と言い切れない
            posts.isEmpty() && advanced.cursor.ended && partial != null -> return failHead(partial)
        }
        cursor = advanced.cursor
        mutableState.update {
            it.copy(
                posts = posts,
                loading = ForYouLoading.NONE,
                ended = advanced.cursor.ended,
                partialError = partial,
                followsAny = followees.isNotEmpty() || tags.source == ForYouTagSource.FOLLOWED,
                listNumber = it.listNumber + 1,
            )
        }
        logLoaded(posts.size, followees.size, tags)
        onPageShown(posts)
        advanceIfVisible()
    }

    /** 先頭からの読み込みが全面の失敗に終わった。前の投稿も続きの起点も捨てる。途中でフォローが変わっていれば読み直す。 */
    private fun failHead(failure: ForYouFailure) {
        cursor = null
        mutableState.update {
            it.copy(posts = emptyList(), loading = ForYouLoading.NONE, ended = false, error = failure, partialError = null)
        }
        advanceIfVisible()
    }

    // ── 続き ──

    /** 続きを読んで末尾に足す。読み込み中・続きなし・先頭を読めていないときは何もしない。続きの失敗の再試行もこれ。 */
    fun loadMore() {
        val current = mutableState.value
        val start = cursor ?: return
        if (current.loading != ForYouLoading.NONE || current.ended) return
        val gen = generation
        mutableState.update { it.copy(loading = ForYouLoading.MORE, error = null) }
        scope.launch {
            val result = merger.advance(start, MergeMode.MORE) { it in blocked }
            if (gen != generation) return@launch
            when (result) {
                is MergeResult.Failed -> {
                    result.errors.forEach { analytics.logError(it, CONTEXT_LOAD_MORE) }
                    // 起点は触らない。再試行は、失敗する前と同じ位置から始まる
                    val failure = failureOf(result.errors.first())
                    mutableState.update { it.copy(loading = ForYouLoading.NONE, error = failure) }
                }
                is MergeResult.Advanced -> {
                    val added = visible(result.posts)
                    cursor = result.cursor
                    mutableState.update {
                        it.copy(posts = it.posts + added, loading = ForYouLoading.NONE, ended = result.cursor.ended)
                    }
                    onPageShown(added)
                }
            }
            advanceIfVisible()
        }
    }

    // ── 投稿の操作と、ほかの画面からの知らせ ──

    /** 投稿 [post] のいいねを押す。基準の数は、画面が持っているその投稿の likesCount。 */
    fun toggleLike(post: PostView) {
        scope.launch { likeStateStore.toggle(post.postId, post.likesCount) }
    }

    /** ブロックした人の投稿を除く。続きにも、読み込みの途中の結果にも出さない。 */
    private fun excludeBlocked(uid: Uid) {
        blocked = blocked + uid
        blockedSinceRefresh = blockedSinceRefresh + uid
        mutableState.update { state -> state.copy(posts = state.posts.filterNot { it.userId == uid }) }
        // 最後の 1 件が消えて続きがあれば、読み進める
        advanceIfVisible()
    }

    private fun removeDeleted(postId: PostId) {
        deleted = deleted + postId
        mutableState.update { state -> state.copy(posts = state.posts.filterNot { it.postId == postId }) }
        advanceIfVisible()
    }

    /** 未ログインになった。読み込みの途中の結果も含めて、次の人に何も残さない。 */
    private fun reset() {
        generation++
        cursor = null
        startedRevision = null
        blocked = emptySet()
        blockedSinceRefresh = emptySet()
        blockedLoadedFor = null
        deleted = emptySet()
        savedPosition = null
        mutableSelected.value = HomeFeedSegment.ALL
        mutableState.value = ForYouUiState()
    }

    // ── 一覧の位置 ──

    /** ページが画面から外れるときの位置を覚える。[listNumber] がいまの一覧のものでなければ捨てる。 */
    fun savePosition(listNumber: Long, position: ForYouListPosition) {
        if (listNumber == mutableState.value.listNumber) savedPosition = listNumber to position
    }

    /** 一覧 [listNumber] の始めの位置。覚えた位置が別の一覧のものなら先頭。 */
    fun positionOf(listNumber: Long): ForYouListPosition =
        savedPosition?.takeIf { it.first == listNumber }?.second ?: ForYouListPosition()

    // ── 小さな部品 ──

    private fun viewer(): Uid? = (session.value as? SessionState.SignedIn)?.uid

    private fun failureOf(error: AppError) = ForYouFailure(error, offline = !isOnline.value)

    /** 読んでいる間にブロック・削除した分を除く。 */
    private fun visible(posts: List<PostView>): List<PostView> = posts.filterNot { it.userId in blocked || it.postId in deleted }

    /** 増えた投稿の、投稿者・いいね・お気に入りを確かめる。待たずに一覧を出す。 */
    private fun onPageShown(added: List<PostView>) {
        if (added.isEmpty()) return
        val uids = added.mapTo(mutableSetOf()) { it.userId }
        val postIds = added.map { it.postId }
        scope.launch { authorProfileCache.ensure(uids) }
        scope.launch { likeStateStore.refresh(postIds) }
        scope.launch { shownPosts.onShown(postIds) }
    }

    /** 読み始めの失敗を記録する。自分の文書の失敗は、ブロックとタグの両方に出るが 1 回だけ。 */
    private fun recordFailures(setup: ForYouSetup) {
        val user = setup.blocked as? AppResult.Err
        if (user != null) {
            analytics.logError(user.error, CONTEXT_VIEWER)
        } else {
            (setup.tags as? AppResult.Err)?.let { analytics.logError(it.error, CONTEXT_INFERRED_TAGS) }
        }
        (setup.followees as? AppResult.Err)?.let { analytics.logError(it.error, CONTEXT_FOLLOWEES) }
    }

    private fun logLoaded(postCount: Int, followeeCount: Int, tags: ForYouTags) {
        analytics.logEvent(
            EventName.FOR_YOU_FEED_LOADED,
            mapOf(
                ForYouEventParam.POST_COUNT to ParamValue.L(postCount.toLong()),
                ForYouEventParam.FOLLOWEE_COUNT to ParamValue.L(followeeCount.toLong()),
                ForYouEventParam.TAG_COUNT to ParamValue.L(tags.tags.size.toLong()),
                ForYouEventParam.TAG_SOURCE to ParamValue.S(tags.source.analyticsValue),
            ),
        )
    }

    internal companion object {
        /** 失敗の記録の発生箇所。相手の uid・タグ・投稿の ID は入れない。 */
        const val CONTEXT_VIEWER = "ForYouViewModel.viewer"
        const val CONTEXT_FOLLOWEES = "ForYouViewModel.followees"
        const val CONTEXT_INFERRED_TAGS = "ForYouViewModel.inferredTags"
        const val CONTEXT_REFRESH = "ForYouViewModel.refresh"
        const val CONTEXT_LOAD_MORE = "ForYouViewModel.loadMore"
    }
}

/** 計測に送る、選んだ側の値。 */
private val HomeFeedSegment.analyticsValue: String
    get() = when (this) {
        HomeFeedSegment.ALL -> HomeFeedEventParam.SEGMENT_ALL
        HomeFeedSegment.FOR_YOU -> HomeFeedEventParam.SEGMENT_FOR_YOU
    }

/** 計測に送る、タグの出所の値。 */
private val ForYouTagSource.analyticsValue: String
    get() = when (this) {
        ForYouTagSource.FOLLOWED -> ForYouEventParam.TAG_SOURCE_FOLLOWED
        ForYouTagSource.INFERRED -> ForYouEventParam.TAG_SOURCE_INFERRED
        ForYouTagSource.NONE -> ForYouEventParam.TAG_SOURCE_NONE
    }
