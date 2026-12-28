// ⭐️ 投稿詳細の画面の状態の単体テスト（タスク 10.2・24・29.2・要件 5.1・5.2・5.4・5.5・10.11・11.1・11.4・11.7・16.2・16.3）
package com.yoshidometoru.soramoyou.feature.detail

import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.ViewModelStore
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.WriteCapability
import com.yoshidometoru.soramoyou.data.model.MusicTrackView
import com.yoshidometoru.soramoyou.data.repository.BlockedUsers
import com.yoshidometoru.soramoyou.data.repository.DeletedPosts
import com.yoshidometoru.soramoyou.data.repository.MUSIC_AUDIO_SIZE_MISMATCH
import com.yoshidometoru.soramoyou.data.repository.MusicTrackRepository
import com.yoshidometoru.soramoyou.data.repository.PostDeleter
import com.yoshidometoru.soramoyou.data.repository.PostLookup
import com.yoshidometoru.soramoyou.data.repository.PostReadRepository
import com.yoshidometoru.soramoyou.data.repository.ShownPostsListener
import com.yoshidometoru.soramoyou.feature.FakeWriteGate
import com.yoshidometoru.soramoyou.feature.RecordingFeatureAnalytics
import com.yoshidometoru.soramoyou.feature.feed.FakeAuthorProfileCache
import com.yoshidometoru.soramoyou.feature.feed.FakeLikeStateStore
import com.yoshidometoru.soramoyou.feature.feed.post
import com.yoshidometoru.soramoyou.feature.immediateScope
import com.yoshidometoru.soramoyou.feature.moderation.FakeModerationRepository
import com.yoshidometoru.soramoyou.feature.moderation.ModerationAction
import com.yoshidometoru.soramoyou.platform.EventName
import com.yoshidometoru.soramoyou.platform.MusicPlayer
import com.yoshidometoru.soramoyou.platform.ParamValue
import java.io.File
import java.time.Instant
import java.time.ZoneId
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.launchIn
import kotlinx.coroutines.flow.onEach
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** 結果を外から渡すまで待つ、投稿 1 件の取得の偽物。 */
class FakePostReadRepository : PostReadRepository {
    val calls = mutableListOf<PostId>()
    val pending = mutableListOf<CompletableDeferred<AppResult<PostLookup>>>()
    override suspend fun fetch(postId: PostId): AppResult<PostLookup> {
        calls += postId
        return CompletableDeferred<AppResult<PostLookup>>().also { pending += it }.await()
    }
}

/** 結果を外から渡すまで待つ、自分の投稿の削除の偽物。 */
class FakePostDeleter : PostDeleter {
    val calls = mutableListOf<PostId>()
    val pending = mutableListOf<CompletableDeferred<AppResult<Unit>>>()
    override suspend fun delete(postId: PostId): AppResult<Unit> {
        calls += postId
        return CompletableDeferred<AppResult<Unit>>().also { pending += it }.await()
    }
}

/** 結果を外から渡すまで待つ、投稿の曲の読み取りの偽物（曲 PR 8）。 */
class FakeMusicTrackRepository : MusicTrackRepository {
    val trackCalls = mutableListOf<String>()
    val trackPending = mutableListOf<CompletableDeferred<AppResult<MusicTrackView?>>>()
    val audioCalls = mutableListOf<MusicTrackView>()
    val audioPending = mutableListOf<CompletableDeferred<AppResult<File>>>()
    override suspend fun track(trackId: String): AppResult<MusicTrackView?> {
        trackCalls += trackId
        return CompletableDeferred<AppResult<MusicTrackView?>>().also { trackPending += it }.await()
    }
    override suspend fun localAudioFile(track: MusicTrackView): AppResult<File> {
        audioCalls += track
        return CompletableDeferred<AppResult<File>>().also { audioPending += it }.await()
    }
}

/**
 * 曲を鳴らす部品の偽物（曲 PR 8）。本物と同じく、鳴らすときは前の曲を止めて前の持ち主に知らせ、止まったときは 1 回だけ知らせる。
 * @property startResult 鳴らし始められるか（false なら鳴らせなかったと返す）。
 */
class FakeMusicPlayer(var startResult: Boolean = true) : MusicPlayer {
    val played = mutableListOf<File>()
    var stopCalls = 0
    private var onStopped: (() -> Unit)? = null

    /** いま鳴っているか。 */
    val isPlaying: Boolean get() = onStopped != null

    override fun play(file: File, onStopped: () -> Unit): Boolean {
        stopPlayback()
        played += file
        if (!startResult) return false
        this.onStopped = onStopped
        return true
    }

    override fun stop() {
        stopCalls++
        stopPlayback()
    }

    /** 部品の側から止まった（最後まで流れた・電話などで音声フォーカスを失った）。 */
    fun stopFromSystem() = stopPlayback()

    private fun stopPlayback() {
        val callback = onStopped ?: return
        onStopped = null
        callback()
    }
}

class PostDetailViewModelTest {

    private val repository = FakePostReadRepository()
    private val authors = FakeAuthorProfileCache()
    private val analytics = RecordingFeatureAnalytics()
    private val online = MutableStateFlow(true)

    private val likes = FakeLikeStateStore()

    /** 表示した投稿の知らせ（お気に入りの確認に使う）で受け取った ID。 */
    private val shown = mutableListOf<List<PostId>>()

    private var gate = FakeWriteGate(setOf(WriteCapability.LIKE, WriteCapability.POST_DELETE))
    private val deleter = FakePostDeleter()
    private var signedIn: Uid? = Uid("me")
    private val moderationRepository = FakeModerationRepository()
    private val blockedUsers = BlockedUsers()
    private val deletedPosts = DeletedPosts()
    private val music = FakeMusicTrackRepository()
    private val player = FakeMusicPlayer()

    private fun viewModel(musicPlayer: MusicPlayer = player) =
        PostDetailViewModel(
            PostId("P1"),
            repository,
            authors,
            likes,
            deleter,
            gate,
            analytics,
            online,
            { signedIn },
            immediateScope(),
            moderationRepository,
            blockedUsers,
            music,
            musicPlayer,
            deletedPosts.events,
            ShownPostsListener { shown += it },
        )

    /** 公開中の曲（曲 PR 8）。 */
    private val track = MusicTrackView(trackId = "sora-001", title = "あさやけ", storagePath = "music/sora-001.m4a", bytes = 4L, isActive = true)

    /** 端末に用意できた音声（中身は読まない）。 */
    private val audio = File("sora-001.m4a")

    /** [author] の曲つきの投稿（P1）を読めて、曲も引けた状態の ViewModel。 */
    private fun loadedWithMusic(author: String = "alice", musicPlayer: MusicPlayer = player): PostDetailViewModel =
        viewModel(musicPlayer).also {
            repository.pending.last().complete(AppResult.Ok(PostLookup.Found(post("P1", author).copy(musicTrackId = "sora-001"))))
            music.trackPending.last().complete(AppResult.Ok(track))
        }

    /** 曲のイベントだけ（名前と項目）。 */
    private fun musicEvents() = analytics.events.filter { it.first == EventName.MUSIC_PLAYED || it.first == EventName.MUSIC_PLAY_FAILED }

    /** 自分の投稿（P1）を読めた状態の ViewModel。 */
    private fun loadedOwnPost(): PostDetailViewModel = viewModel().also {
        repository.pending.last().complete(AppResult.Ok(PostLookup.Found(post("P1", "me"))))
    }

    @Test
    fun `作った時点で投稿を読み、読めたら表示して投稿者の名前を取りに行く`() {
        val vm = viewModel()
        assertEquals(listOf(PostId("P1")), repository.calls)
        assertEquals(PostDetailUiState.Loading, vm.state.value)

        repository.pending.last().complete(AppResult.Ok(PostLookup.Found(post("P1", "alice"))))

        assertEquals(PostDetailUiState.Loaded(post("P1", "alice")), vm.state.value)
        assertEquals(listOf(setOf(Uid("alice"))), authors.ensureCalls)
        assertEquals(emptyList(), analytics.errors)
    }

    @Test
    fun `削除済み・権限なしは、表示できない旨にして記録しない`() {
        listOf(PostLookup.Deleted, PostLookup.NoPermission).forEach { lookup ->
            val vm = viewModel()
            repository.pending.last().complete(AppResult.Ok(lookup))
            assertEquals(PostDetailUiState.Unavailable, vm.state.value, lookup.toString())
        }
        assertEquals(emptyList(), analytics.errors)
    }

    @Test
    fun `変換できない投稿は、表示できない旨にして、投稿IDを含めずに理由だけを記録する`() {
        val vm = viewModel()
        repository.pending.last().complete(AppResult.Ok(PostLookup.Unreadable("missingRequiredFields")))

        assertEquals(PostDetailUiState.Unavailable, vm.state.value)
        val (error, context) = analytics.errors.single()
        assertEquals(AppError.Unknown("PostDecode.missingRequiredFields"), error)
        assertEquals("PostDetailViewModel.load", context)
        assertFalse("P1" in error.toString())
    }

    @Test
    fun `取得に失敗したら、失敗した時点の接続とともに出して記録し、再試行で読み直す`() {
        val vm = viewModel()
        online.value = false
        repository.pending.last().complete(AppResult.Err(AppError.Network))

        assertEquals(PostDetailUiState.Failed(AppError.Network, failedWhileOffline = true), vm.state.value)
        assertEquals(listOf<Pair<AppError, String>>(AppError.Network to "PostDetailViewModel.load"), analytics.errors)

        vm.retry()
        assertEquals(PostDetailUiState.Loading, vm.state.value)
        assertEquals(2, repository.calls.size)
        repository.pending.last().complete(AppResult.Ok(PostLookup.Found(post("P1"))))
        assertTrue(vm.state.value is PostDetailUiState.Loaded)
    }

    @Test
    fun `読み込み中の再試行は、二重に読まない`() {
        val vm = viewModel()
        vm.retry()
        assertEquals(1, repository.calls.size)
    }

    @Test
    fun `日時はiOSの日本語の短い書式と同じ形で、指定のタイムゾーンで出す`() {
        val instant = Instant.parse("2026-10-04T23:42:00Z")
        assertEquals("2026年10月5日 8:42", detailDateText(instant, ZoneId.of("Asia/Tokyo")))
        assertEquals("2026年10月4日 23:42", detailDateText(instant, ZoneId.of("UTC")))
    }

    // ── いいね（タスク 18.4・要件 9.2・9.7）──

    @Test
    fun `読めた投稿だけ、その1件のいいね済みを確かめる`() {
        val found = viewModel()
        repository.pending.last().complete(AppResult.Ok(PostLookup.Found(post("P1"))))
        assertEquals(listOf(listOf(PostId("P1"))), likes.refreshCalls)

        // 表示できない・読めなかった投稿では確かめない
        viewModel()
        repository.pending.last().complete(AppResult.Ok(PostLookup.Deleted))
        viewModel()
        repository.pending.last().complete(AppResult.Err(AppError.Network))
        assertEquals(1, likes.refreshCalls.size)
        assertEquals(likes.refreshCalls.toList(), shown.toList(), "表示した投稿の知らせも、読めた投稿だけ")
        assertTrue(found.state.value is PostDetailUiState.Loaded)
    }

    @Test
    fun `いいねを押すと、表示している投稿と、その投稿のいいね数を渡す。表示できる投稿が無ければ何もしない`() {
        val vm = viewModel()
        vm.toggleLike()
        assertTrue(likes.toggleCalls.isEmpty(), "読み込み中に押せている")

        repository.pending.last().complete(AppResult.Ok(PostLookup.Found(post("P1").copy(likesCount = 7))))
        vm.toggleLike()
        assertEquals(listOf(PostId("P1") to 7L), likes.toggleCalls)
    }

    @Test
    fun `いいねの書き込みが有効なビルドでだけ、いいねのボタンを押せる`() {
        assertTrue(viewModel().canLike)
        gate = FakeWriteGate(WriteCapability.entries.toSet() - WriteCapability.LIKE)
        assertFalse(viewModel().canLike)
    }

    // ── 自分の投稿の削除（要件 10.11・タスク 24）──

    @Test
    fun `自分の投稿で削除が有効なビルドだけ削除を出し、他人の投稿・無効なビルド・未ログイン・読めない投稿では出さない`() {
        assertTrue(loadedOwnPost().deleteState.value.available)

        val others = viewModel()
        assertFalse(others.deleteState.value.available, "読み込み中は出さない")
        repository.pending.last().complete(AppResult.Ok(PostLookup.Found(post("P1", "alice"))))
        assertFalse(others.deleteState.value.available, "他人の投稿")

        val unavailable = viewModel()
        repository.pending.last().complete(AppResult.Ok(PostLookup.NoPermission))
        assertFalse(unavailable.deleteState.value.available, "表示できない投稿")

        gate = FakeWriteGate(setOf(WriteCapability.LIKE))
        assertFalse(loadedOwnPost().deleteState.value.available, "削除の書き込みが無効なビルド")

        gate = FakeWriteGate(setOf(WriteCapability.LIKE, WriteCapability.POST_DELETE))
        signedIn = null
        assertFalse(loadedOwnPost().deleteState.value.available, "未ログイン")
    }

    @Test
    fun `削除を押すと確認を出し、キャンセルで閉じて何も消さない`() {
        val vm = loadedOwnPost()

        vm.requestDelete()
        assertTrue(vm.deleteState.value.confirming)

        vm.cancelDelete()
        assertFalse(vm.deleteState.value.confirming)
        assertEquals(emptyList(), deleter.calls)
    }

    @Test
    fun `オフラインの間と、削除を出していない投稿では、押しても確認を出さない`() {
        val vm = loadedOwnPost()
        online.value = false
        vm.requestDelete()
        assertFalse(vm.deleteState.value.confirming)

        online.value = true
        val others = viewModel()
        repository.pending.last().complete(AppResult.Ok(PostLookup.Found(post("P1", "alice"))))
        others.requestDelete()
        assertFalse(others.deleteState.value.confirming)
    }

    @Test
    fun `確認で削除を押すと閉じて削除中にし、成功したら削除済みにする。二度押しは1回だけ消す`() {
        val vm = loadedOwnPost()
        vm.requestDelete()

        vm.confirmDelete()
        vm.confirmDelete()

        assertEquals(PostDeleteUiState(available = true, deleting = true), vm.deleteState.value)
        assertEquals(listOf(PostId("P1")), deleter.calls)
        vm.requestDelete()
        assertFalse(vm.deleteState.value.confirming, "削除中は確認を出し直さない")

        deleter.pending.single().complete(AppResult.Ok(Unit))

        assertEquals(PostDeleteUiState(available = true, deleted = true), vm.deleteState.value)
        vm.requestDelete()
        assertFalse(vm.deleteState.value.confirming, "削除の後は確認を出さない")
    }

    @Test
    fun `確認を出していなければ、削除を始めない`() {
        val vm = loadedOwnPost()
        vm.confirmDelete()
        assertEquals(emptyList(), deleter.calls)
        assertFalse(vm.deleteState.value.deleting)
    }

    @Test
    fun `失敗したら理由を持ち、記録し直さず、閉じたら消え、もう一度押せる`() {
        val vm = loadedOwnPost()
        vm.requestDelete()
        vm.confirmDelete()

        deleter.pending.single().complete(AppResult.Err(AppError.Network))

        assertEquals(PostDeleteUiState(available = true, error = AppError.Network), vm.deleteState.value)
        assertEquals(emptyList(), analytics.errors, "記録は PostDeleter が済ませる")

        vm.dismissDeleteError()
        assertEquals(PostDeleteUiState(available = true), vm.deleteState.value)
        vm.requestDelete()
        assertTrue(vm.deleteState.value.confirming)
    }

    // ── 通報・ブロック（タスク 29.2・要件 11.1・11.4・11.7）──

    @Test
    fun `読めた投稿が他人の投稿なら通報とブロックを出し、自分の投稿なら出さない`() {
        gate = FakeWriteGate(setOf(WriteCapability.REPORT, WriteCapability.BLOCK, WriteCapability.POST_DELETE))
        val others = viewModel()
        assertEquals(emptySet(), others.moderationActions.value, "読み込み中は出さない")
        repository.pending.last().complete(AppResult.Ok(PostLookup.Found(post("P1", "alice"))))
        assertEquals(setOf(ModerationAction.REPORT, ModerationAction.BLOCK), others.moderationActions.value)

        val own = loadedOwnPost()
        assertEquals(emptySet(), own.moderationActions.value)
        assertTrue(own.deleteState.value.available, "自分の投稿には削除を出す")
    }

    @Test
    fun `表示できない・読めなかった投稿には、通報もブロックも出さない`() {
        gate = FakeWriteGate(setOf(WriteCapability.REPORT, WriteCapability.BLOCK))
        val unavailable = viewModel()
        repository.pending.last().complete(AppResult.Ok(PostLookup.Deleted))
        val failed = viewModel()
        repository.pending.last().complete(AppResult.Err(AppError.Network))

        assertEquals(emptySet(), unavailable.moderationActions.value)
        assertEquals(emptySet(), failed.moderationActions.value)
    }

    @Test
    fun `ブロックできたら投稿者を知らせ、詳細を閉じる合図を出す`() {
        gate = FakeWriteGate(setOf(WriteCapability.REPORT, WriteCapability.BLOCK))
        val notified = mutableListOf<Uid>()
        blockedUsers.events.onEach { notified += it }.launchIn(immediateScope())
        val vm = viewModel()
        val alice = post("P1", "alice")
        repository.pending.last().complete(AppResult.Ok(PostLookup.Found(alice)))

        vm.moderation.requestBlock(alice)
        vm.moderation.confirmBlock()
        moderationRepository.completeLast(AppResult.Ok(Unit))

        assertEquals(Uid("alice"), vm.moderation.state.value.blockedAuthor)
        assertEquals(listOf(Uid("alice")), notified)
        assertEquals(emptyList(), analytics.errors)
    }

    // ── ほかの画面での削除・ブロックの知らせ（詳細は下のタブを切り替えても残るので、開いたまま知らせが来る）──

    @Test
    fun `ほかの画面で投稿者をブロックしたら表示できない旨に替え、曲を止めて、通報とブロックの操作と確認を下げる`() {
        gate = FakeWriteGate(setOf(WriteCapability.REPORT, WriteCapability.BLOCK))
        val vm = loadedWithMusic(author = "alice")
        vm.onToggleMusic()
        music.audioPending.last().complete(AppResult.Ok(audio))
        assertTrue(player.isPlaying, "前提: 曲が鳴っている")
        vm.moderation.requestReport(post("P1", "alice"))
        assertTrue(vm.moderation.state.value.reportTarget != null, "前提: 通報の理由を選ばせている")

        blockedUsers.notify(Uid("alice"))

        assertEquals(PostDetailUiState.Unavailable, vm.state.value)
        assertFalse(player.isPlaying)
        assertEquals(MusicUiState.None, vm.music.value)
        assertEquals(emptySet(), vm.moderationActions.value)
        assertEquals(null, vm.moderation.state.value.reportTarget)
        assertEquals(null, vm.moderation.state.value.blockedAuthor, "この画面のブロックではないので、詳細を閉じる合図は出さない")
    }

    @Test
    fun `ほかの画面でこの投稿を消したら表示できない旨に替え、削除の操作と確認を下げる`() {
        val vm = loadedOwnPost()
        vm.requestDelete()
        assertTrue(vm.deleteState.value.confirming, "前提: 削除の確認を出している")

        deletedPosts.notify(PostId("P1"))

        assertEquals(PostDetailUiState.Unavailable, vm.state.value)
        assertEquals(PostDeleteUiState(), vm.deleteState.value)
        vm.confirmDelete()
        assertEquals(emptyList(), deleter.calls)
    }

    @Test
    fun `別の投稿の削除・別の人のブロックの知らせでは、表示を替えない`() {
        val vm = loadedWithMusic(author = "alice")

        deletedPosts.notify(PostId("P2"))
        blockedUsers.notify(Uid("bob"))

        assertTrue(vm.state.value is PostDetailUiState.Loaded)
        assertEquals(MusicUiState.Ready("あさやけ"), vm.music.value)
    }

    @Test
    fun `読み込み中に投稿者のブロックの知らせが来たら、後から投稿が読めても出さず、名前・いいね・曲を取りに行かない`() {
        val vm = viewModel()

        blockedUsers.notify(Uid("alice"))
        assertEquals(PostDetailUiState.Loading, vm.state.value, "読めるまでは投稿者が分からない")
        repository.pending.last().complete(AppResult.Ok(PostLookup.Found(post("P1", "alice").copy(musicTrackId = "sora-001"))))

        assertEquals(PostDetailUiState.Unavailable, vm.state.value)
        assertEquals(emptySet(), vm.moderationActions.value)
        assertEquals(emptyList(), authors.ensureCalls)
        assertTrue(likes.refreshCalls.isEmpty())
        assertEquals(emptyList(), music.trackCalls)
    }

    @Test
    fun `読み込み中にこの投稿の削除の知らせが来たら、後から読めても・失敗しても、表示できない旨のまま`() {
        listOf<AppResult<PostLookup>>(AppResult.Ok(PostLookup.Found(post("P1", "me"))), AppResult.Err(AppError.Network)).forEach { result ->
            val vm = viewModel()
            deletedPosts.notify(PostId("P1"))
            assertEquals(PostDetailUiState.Unavailable, vm.state.value, "結果を待たずに替える")
            repository.pending.last().complete(result)

            assertEquals(PostDetailUiState.Unavailable, vm.state.value, result.toString())
            assertFalse(vm.deleteState.value.available, result.toString())
        }
    }

    @Test
    fun `取得の失敗を出している間にこの投稿の削除の知らせが来たら、再試行を出さず表示できない旨に替える`() {
        val vm = viewModel()
        repository.pending.last().complete(AppResult.Err(AppError.Network))
        assertTrue(vm.state.value is PostDetailUiState.Failed, "前提: 失敗を出している")

        deletedPosts.notify(PostId("P1"))

        assertEquals(PostDetailUiState.Unavailable, vm.state.value)
    }

    @Test
    fun `ブロックの確認を出している間に、ほかの画面で同じ投稿者をブロックしたら、確認を下げる`() {
        gate = FakeWriteGate(setOf(WriteCapability.REPORT, WriteCapability.BLOCK))
        val vm = viewModel()
        val alice = post("P1", "alice")
        repository.pending.last().complete(AppResult.Ok(PostLookup.Found(alice)))
        vm.moderation.requestBlock(alice)
        assertTrue(vm.moderation.state.value.blockTarget != null, "前提: ブロックの確認を出している")

        blockedUsers.notify(Uid("alice"))

        assertEquals(PostDetailUiState.Unavailable, vm.state.value)
        assertEquals(null, vm.moderation.state.value.blockTarget)
    }

    @Test
    fun `曲を引いている間・用意している間に知らせが来たら、後から届いてもボタンを出さず鳴らさない`() {
        val finding = viewModel()
        repository.pending.last().complete(AppResult.Ok(PostLookup.Found(post("P1", "alice").copy(musicTrackId = "sora-001"))))
        blockedUsers.notify(Uid("alice"))
        music.trackPending.last().complete(AppResult.Ok(track))
        assertEquals(MusicUiState.None, finding.music.value)

        val preparing = loadedWithMusic(author = "bob")
        preparing.onToggleMusic()
        blockedUsers.notify(Uid("bob"))
        music.audioPending.last().complete(AppResult.Ok(audio))
        assertEquals(MusicUiState.None, preparing.music.value)
        assertEquals(emptyList(), player.played)
    }

    @Test
    fun `この画面で消したときは、知らせが先に来ても後に来ても表示を替えず、今までどおり閉じる合図だけを出す`() {
        val vm = loadedOwnPost()
        vm.requestDelete()
        vm.confirmDelete()

        deletedPosts.notify(PostId("P1")) // 本物の削除は、結果を返す前に知らせる
        assertTrue(vm.state.value is PostDetailUiState.Loaded, "削除中")
        deleter.pending.single().complete(AppResult.Ok(Unit))
        assertTrue(vm.deleteState.value.deleted)
        deletedPosts.notify(PostId("P1"))

        assertTrue(vm.state.value is PostDetailUiState.Loaded, "削除の後")
        assertEquals(PostDeleteUiState(available = true, deleted = true), vm.deleteState.value)
    }

    @Test
    fun `この画面でブロックしたときは、知らせが先に来ても後に来ても表示を替えず、今までどおり閉じる合図だけを出す`() {
        gate = FakeWriteGate(setOf(WriteCapability.REPORT, WriteCapability.BLOCK))
        val vm = viewModel()
        val alice = post("P1", "alice")
        repository.pending.last().complete(AppResult.Ok(PostLookup.Found(alice)))
        vm.moderation.requestBlock(alice)
        vm.moderation.confirmBlock()

        blockedUsers.notify(Uid("alice"))
        assertTrue(vm.state.value is PostDetailUiState.Loaded, "ブロックを送っている間")
        moderationRepository.completeLast(AppResult.Ok(Unit))
        blockedUsers.notify(Uid("alice"))

        assertTrue(vm.state.value is PostDetailUiState.Loaded, "ブロックの後")
        assertEquals(Uid("alice"), vm.moderation.state.value.blockedAuthor)
    }

    @Test
    fun `この画面の削除・ブロックが失敗したら、その間に見送った知らせで表示できない旨に替える`() {
        val deleting = loadedOwnPost()
        deleting.requestDelete()
        deleting.confirmDelete()
        deletedPosts.notify(PostId("P1"))
        deleter.pending.single().complete(AppResult.Err(AppError.NotFound))
        assertEquals(PostDetailUiState.Unavailable, deleting.state.value)
        assertEquals(PostDeleteUiState(), deleting.deleteState.value)

        gate = FakeWriteGate(setOf(WriteCapability.REPORT, WriteCapability.BLOCK))
        val blocking = viewModel()
        val alice = post("P1", "alice")
        repository.pending.last().complete(AppResult.Ok(PostLookup.Found(alice)))
        blocking.moderation.requestBlock(alice)
        blocking.moderation.confirmBlock()
        blockedUsers.notify(Uid("alice"))
        moderationRepository.completeLast(AppResult.Err(AppError.Network))
        assertEquals(PostDetailUiState.Unavailable, blocking.state.value)
        assertEquals(emptySet(), blocking.moderationActions.value)
    }

    // ============================================================
    // 投稿の曲（曲 PR 8・設計書 docs/design-music.md §4.3）
    // ============================================================

    @Test
    fun `曲の付いた投稿を表示できたら曲を引き、公開中ならボタンを出す。曲なしの投稿では引かない`() {
        val vm = viewModel()
        repository.pending.last().complete(AppResult.Ok(PostLookup.Found(post("P1", "alice").copy(musicTrackId = "sora-001"))))
        // 曲を引いている間はボタンを出さない（投稿は先に見せる）
        assertTrue(vm.state.value is PostDetailUiState.Loaded)
        assertEquals(MusicUiState.None, vm.music.value)
        assertEquals(listOf("sora-001"), music.trackCalls)

        music.trackPending.last().complete(AppResult.Ok(track))
        assertEquals(MusicUiState.Ready("あさやけ"), vm.music.value)

        val plain = viewModel()
        repository.pending.last().complete(AppResult.Ok(PostLookup.Found(post("P1", "alice"))))
        assertEquals(MusicUiState.None, plain.music.value)
        assertEquals(1, music.trackCalls.size)
    }

    @Test
    fun `取り下げ済み・通信の失敗で曲を引けなければ、ボタンを出さず、エラーも記録しない`() {
        listOf<AppResult<MusicTrackView?>>(AppResult.Ok(null), AppResult.Err(AppError.Network)).forEach { result ->
            val vm = viewModel()
            repository.pending.last().complete(AppResult.Ok(PostLookup.Found(post("P1", "alice").copy(musicTrackId = "sora-001"))))
            music.trackPending.last().complete(result)
            assertEquals(MusicUiState.None, vm.music.value, result.toString())
            // ボタンが無いので、押しても何も起きない
            vm.onToggleMusic()
            assertEquals(emptyList(), music.audioCalls)
        }
        assertEquals(emptyList(), analytics.errors)
        assertEquals(emptyList(), musicEvents())
    }

    @Test
    fun `押すと用意してから鳴らし、鳴らし始める押下ごとにmusic_playedを1回送る。最後まで流れたら止まっている状態に戻る`() {
        val vm = loadedWithMusic(author = "alice")

        vm.onToggleMusic()
        assertEquals(MusicUiState.Loading("あさやけ"), vm.music.value)
        assertEquals(listOf(track), music.audioCalls)
        // 送るのは押した時（鳴り始めた時ではない）。項目は iOS と同じ 3 つ
        assertEquals(
            listOf(
                EventName.MUSIC_PLAYED to mapOf(
                    "track_id" to ParamValue.S("sora-001"),
                    "track_title" to ParamValue.S("あさやけ"),
                    "is_own_post" to ParamValue.B(false),
                ),
            ),
            musicEvents(),
        )

        music.audioPending.last().complete(AppResult.Ok(audio))
        assertEquals(MusicUiState.Playing("あさやけ"), vm.music.value)
        assertEquals(listOf(audio), player.played)

        player.stopFromSystem()
        assertEquals(MusicUiState.Ready("あさやけ"), vm.music.value)
        // 自動では鳴り直さない
        assertEquals(1, player.played.size)
        assertEquals(1, musicEvents().size)
    }

    @Test
    fun `自分の投稿ではis_own_postをtrueで送る`() {
        val vm = loadedWithMusic(author = "me")
        vm.onToggleMusic()
        assertEquals(ParamValue.B(true), musicEvents().single().second["is_own_post"])
    }

    @Test
    fun `鳴っている間に押すと止まり、止めるときはmusic_playedを送らない`() {
        val vm = loadedWithMusic()
        vm.onToggleMusic()
        music.audioPending.last().complete(AppResult.Ok(audio))

        vm.onToggleMusic()

        assertEquals(MusicUiState.Ready("あさやけ"), vm.music.value)
        assertFalse(player.isPlaying)
        assertEquals(1, player.stopCalls)
        assertEquals(1, musicEvents().size)
    }

    @Test
    fun `用意している間に押すと止まり、後から用意が終わっても鳴らない`() {
        val vm = loadedWithMusic()
        vm.onToggleMusic()

        vm.onToggleMusic()
        assertEquals(MusicUiState.Ready("あさやけ"), vm.music.value)
        music.audioPending.last().complete(AppResult.Ok(audio))

        assertEquals(MusicUiState.Ready("あさやけ"), vm.music.value)
        assertEquals(emptyList(), player.played)
        // 鳴らしていない曲のために再生の部品を止めない（別の画面の曲を止めない）
        assertEquals(0, player.stopCalls)
    }

    @Test
    fun `押す・止める・押すと続いたとき、先の押下の用意が後から届いても鳴らさず、押し直した分だけ鳴らす`() {
        val vm = loadedWithMusic()
        vm.onToggleMusic() // 1 回目の押下（用意を始める）
        vm.onToggleMusic() // 止める
        vm.onToggleMusic() // 押し直す（2 本目の用意を始める）
        assertEquals(MusicUiState.Loading("あさやけ"), vm.music.value)
        assertEquals(2, music.audioPending.size)

        // 1 回目の用意が先に届いても、押し直した分を待っている間は鳴らさない（状態が「用意中」でも、古い押下の結果は捨てる）
        music.audioPending[0].complete(AppResult.Ok(audio))
        assertEquals(MusicUiState.Loading("あさやけ"), vm.music.value)
        assertEquals(emptyList(), player.played)

        // 押し直した分の用意が届いたら、1 回だけ鳴らす
        music.audioPending[1].complete(AppResult.Ok(audio))
        assertEquals(MusicUiState.Playing("あさやけ"), vm.music.value)
        assertEquals(1, player.played.size)
    }

    @Test
    fun `画面が見えなくなったら止まる（鳴っている間も、用意している間も）`() {
        // 鳴っている間：アプリが裏に回った・投稿者のプロフィールへ進んだ（画面が stopMusic を呼ぶ）
        val playing = loadedWithMusic()
        playing.onToggleMusic()
        music.audioPending.last().complete(AppResult.Ok(audio))
        playing.stopMusic()
        assertEquals(MusicUiState.Ready("あさやけ"), playing.music.value)
        assertFalse(player.isPlaying)

        // 用意している間：用意が終わっても鳴らない
        val loading = loadedWithMusic()
        loading.onToggleMusic()
        loading.stopMusic()
        music.audioPending.last().complete(AppResult.Ok(audio))
        assertEquals(MusicUiState.Ready("あさやけ"), loading.music.value)
        assertEquals(1, player.played.size)
    }

    @Test
    fun `詳細を閉じてViewModelが捨てられたら止まる`() {
        val store = ViewModelStore()
        val factory = viewModelFactory { initializer { loadedWithMusic() } }
        val vm = ViewModelProvider.create(store, factory)[PostDetailViewModel::class]
        vm.onToggleMusic()
        music.audioPending.last().complete(AppResult.Ok(audio))
        assertTrue(player.isPlaying)

        store.clear()

        assertFalse(player.isPlaying)
        assertEquals(1, player.stopCalls)
    }

    @Test
    fun `別の画面の曲に替えられたら止まっている状態に戻り、その後この画面が離れても別の画面の曲は止めない`() {
        // 再生の部品はアプリで 1 つ。詳細 A の曲が鳴っている所で、詳細 B の曲を鳴らす
        val first = loadedWithMusic()
        first.onToggleMusic()
        music.audioPending.last().complete(AppResult.Ok(audio))
        val second = loadedWithMusic()
        second.onToggleMusic()
        music.audioPending.last().complete(AppResult.Ok(File("other.m4a")))

        assertEquals(MusicUiState.Ready("あさやけ"), first.music.value)
        assertEquals(MusicUiState.Playing("あさやけ"), second.music.value)

        first.stopMusic()

        assertTrue(player.isPlaying)
        assertEquals(0, player.stopCalls)
        assertEquals(MusicUiState.Playing("あさやけ"), second.music.value)
    }

    @Test
    fun `用意できなければ失敗を出して理由を送り、押し直すとまた用意してmusic_playedを送る`() {
        val cases = listOf(
            AppResult.Err(AppError.Network) to MUSIC_FAILURE_NETWORK,
            AppResult.Err(AppError.Unknown("StorageRead(IndexOutOfBoundsException)")) to MUSIC_FAILURE_NETWORK,
            AppResult.Err(MUSIC_AUDIO_SIZE_MISMATCH) to MUSIC_FAILURE_SIZE_MISMATCH,
        )
        cases.forEach { (result, reason) ->
            analytics.events.clear()
            val vm = loadedWithMusic()
            vm.onToggleMusic()
            music.audioPending.last().complete(result)

            assertEquals(MusicUiState.Failed("あさやけ"), vm.music.value, reason)
            assertEquals(
                EventName.MUSIC_PLAY_FAILED to mapOf("track_id" to ParamValue.S("sora-001"), "reason" to ParamValue.S(reason)),
                musicEvents().last(),
            )

            // 押し直すと再試行する（鳴らし始める押下なので、もう一度数える）
            vm.onToggleMusic()
            assertEquals(MusicUiState.Loading("あさやけ"), vm.music.value, reason)
            assertEquals(2, musicEvents().count { it.first == EventName.MUSIC_PLAYED }, reason)
        }
        assertEquals(emptyList(), analytics.errors)
    }

    @Test
    fun `端末の音声を鳴らせなければ、再生の失敗として出して送る`() {
        val vm = loadedWithMusic(musicPlayer = FakeMusicPlayer(startResult = false))
        vm.onToggleMusic()
        music.audioPending.last().complete(AppResult.Ok(audio))

        assertEquals(MusicUiState.Failed("あさやけ"), vm.music.value)
        assertEquals(ParamValue.S(MUSIC_FAILURE_PLAYBACK), musicEvents().last().second["reason"])
    }
}
