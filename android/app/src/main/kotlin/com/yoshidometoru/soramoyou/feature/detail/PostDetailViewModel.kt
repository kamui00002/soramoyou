// ⭐️ 投稿詳細の画面の状態：投稿 1 件の取得・表示できない投稿・失敗と再試行・自分の投稿の削除・通報とブロック・投稿の曲（タスク 10.2・24・29.2・要件 5.1・5.5・10.11・11.1・11.4・11.7・16.2・16.3・曲 PR 8）
package com.yoshidometoru.soramoyou.feature.detail

import androidx.lifecycle.ViewModel
import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.WriteCapability
import com.yoshidometoru.soramoyou.data.model.AuthorDisplay
import com.yoshidometoru.soramoyou.data.model.MusicTrackView
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.data.remote.write.WriteGate
import com.yoshidometoru.soramoyou.data.repository.AuthorProfileCache
import com.yoshidometoru.soramoyou.data.repository.BlockedUsers
import com.yoshidometoru.soramoyou.data.repository.LikeCountOverride
import com.yoshidometoru.soramoyou.data.repository.LikeStateStore
import com.yoshidometoru.soramoyou.data.repository.MUSIC_AUDIO_SIZE_MISMATCH
import com.yoshidometoru.soramoyou.data.repository.ModerationRepository
import com.yoshidometoru.soramoyou.data.repository.MusicTrackRepository
import com.yoshidometoru.soramoyou.data.repository.PostDeleter
import com.yoshidometoru.soramoyou.data.repository.PostLookup
import com.yoshidometoru.soramoyou.data.repository.PostReadRepository
import com.yoshidometoru.soramoyou.data.repository.ShownPostsListener
import com.yoshidometoru.soramoyou.feature.moderation.ModerationAction
import com.yoshidometoru.soramoyou.feature.moderation.ModerationUiState
import com.yoshidometoru.soramoyou.feature.moderation.PostModeration
import com.yoshidometoru.soramoyou.platform.AnalyticsFacade
import com.yoshidometoru.soramoyou.platform.EventName
import com.yoshidometoru.soramoyou.platform.MusicPlayer
import com.yoshidometoru.soramoyou.platform.ParamValue
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.launchIn
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

/** 投稿詳細の画面の状態。 */
sealed interface PostDetailUiState {

    /** 投稿を読んでいる（要件 16.2）。 */
    data object Loading : PostDetailUiState

    /** 表示できる投稿。 */
    data class Loaded(val post: PostView) : PostDetailUiState

    /** 削除済み・閲覧の権限が無い・変換できない投稿と、開いた後にほかの画面で消した・投稿者をブロックした投稿（要件 5.5）。文言は 1 つで、再試行は出さない。 */
    data object Unavailable : PostDetailUiState

    /**
     * 取得自体の失敗（通信断など）。再試行を出す。
     * @property failedWhileOffline 失敗した時点でオフラインだったか（OfflineContent を出すのはこのときだけ：StateContents.kt の契約）。
     */
    data class Failed(val error: AppError, val failedWhileOffline: Boolean) : PostDetailUiState
}

/**
 * 自分の投稿の削除の状態（タスク 24・要件 10.11）。
 *
 * @property available 削除の操作を出すか。表示できている投稿がいまのユーザーの投稿で、かつ削除の書き込みが有効なビルドのときだけ true。
 * @property confirming 確認のダイアログを出しているか。
 * @property deleting 削除中か（ボタンを押せなくして「削除しています」を出す）。
 * @property error 削除の失敗（「削除に失敗しました」のダイアログで理由を出す）。ダイアログを閉じたら null。
 * @property deleted 削除が終わったか（画面が詳細を閉じる。iOS の `dismiss()`）。
 */
data class PostDeleteUiState(
    val available: Boolean = false,
    val confirming: Boolean = false,
    val deleting: Boolean = false,
    val error: AppError? = null,
    val deleted: Boolean = false,
)

/**
 * 投稿に付いた曲のボタンの状態（曲 PR 8・設計書 docs/design-music.md §4.2）。[title] はボタンに出す曲名。
 * 曲の ID が無い・取り下げ済み・曲を引けなかった投稿は [None]（ボタンを出さず、エラーも出さない。写真は今までどおり見せる）。
 */
sealed interface MusicUiState {
    /** 曲なし・取り下げ済み・引けなかった → ボタンを出さない。 */
    data object None : MusicUiState

    /** 止まっている（▶）。 */
    data class Ready(val title: String) : MusicUiState

    /** 音声を端末に用意している（くるくる）。押すと止まる。 */
    data class Loading(val title: String) : MusicUiState

    /** 鳴っている（❚❚）。押すと止まる。 */
    data class Playing(val title: String) : MusicUiState

    /** 用意できなかった・鳴らせなかった。文言を出して、押せば再試行。 */
    data class Failed(val title: String) : MusicUiState
}

/** `music_play_failed` の `reason`：音声を用意できなかった（通信・Storage の失敗。大きさの違い以外の用意の失敗は全てこれ）。 */
const val MUSIC_FAILURE_NETWORK = "network"

/** `music_play_failed` の `reason`：取ってきた音声の大きさが曲の `bytes` と違った。 */
const val MUSIC_FAILURE_SIZE_MISMATCH = "size_mismatch"

/** `music_play_failed` の `reason`：端末の音声を鳴らせなかった。 */
const val MUSIC_FAILURE_PLAYBACK = "playback"

/** 計装 `music_played` の項目（設計書 §6。iOS の `PostMusicButtonModel.playedParameters` と同じ 3 つ）。 */
fun musicPlayedParams(track: MusicTrackView, isOwnPost: Boolean): Map<String, ParamValue> = mapOf(
    "track_id" to ParamValue.S(track.trackId),
    "track_title" to ParamValue.S(track.title),
    "is_own_post" to ParamValue.B(isOwnPost),
)

/** 計装 `music_play_failed` の項目（設計書 §6。iOS の `MusicPlayer.fail` と同じ 2 つ）。[reason] は MUSIC_FAILURE_ のどれか。 */
fun musicPlayFailedParams(track: MusicTrackView, reason: String): Map<String, ParamValue> = mapOf(
    "track_id" to ParamValue.S(track.trackId),
    "reason" to ParamValue.S(reason),
)

/** 日時の書式。iOS の `date.formatted(date: .abbreviated, time: .shortened)` を日本語の端末で出したものと同じ形（例「2026年10月5日 8:42」）。 */
private val DETAIL_DATE_FORMAT: DateTimeFormatter = DateTimeFormatter.ofPattern("yyyy年M月d日 H:mm", Locale.JAPAN)

/**
 * 投稿詳細に出す日時（撮影日時・投稿日時）の文字列。[zone] は端末のタイムゾーン（iOS も端末のタイムゾーンで出す）。
 * タイムゾーンを引数にして、単体テストで書式を固定する。
 */
fun detailDateText(instant: Instant, zone: ZoneId): String = DETAIL_DATE_FORMAT.format(instant.atZone(zone))

/**
 * 投稿詳細の画面の ViewModel（設計書の PostDetailScreen の状態）。作った時点で [postId] の投稿を読む。
 *
 * - 表示できる投稿なら、投稿者の名前とアイコンを [AuthorProfileCache.ensure] で取りに行く（取得を待たずに表示する）。
 * - 表示できる投稿なら、その 1 件のいいね済みを [LikeStateStore.refresh] で確かめる（要件 9.2。iOS の詳細も表示のたびに 1 件だけ確かめる）。
 * - 削除済み・権限なしは、表示できない旨にして記録しない（あり得る状態で、失敗ではないため）。
 * - 変換できない投稿は、表示できない旨にしたうえで `error_occurred` で記録する（設計書のエラー処理の表：1 件飛ばし以外の
 *   変換の失敗は system_error）。`post_decode_failed` は一覧で 1 件飛ばしたときだけのイベントで、取得元の値も iOS と同じ 3 つに
 *   閉じているため使わない。記録には理由の定数だけを載せ、投稿 ID（パス）は載せない。
 * - 取得自体の失敗は記録し、失敗した時点の接続で、エラーかオフラインの表示にする。再試行で読み直す。
 * - 画面名は送らない（iOS が計測している 4 つの画面に投稿詳細は無い：ScreenName）。
 * - ログアウトで状態を捨てる仕組みは持たない。ログアウトするとログイン後のナビゲーションごと捨てられ、この画面には戻れないため。
 * - 自分の投稿で、削除の書き込みが有効なビルドだけ、削除を出す（[deleteState]。要件 10.11）。押すと確認を求め、確かめたら
 *   [PostDeleter] で消す。オフラインの間は押せない（2026-10-11 ユーザー判断）。失敗の記録は PostDeleter が済ませるので、ここでは記録しない。
 *   削除は画面を離れても最後まで進む（PostDeleter が文書の削除から先を取り消さない）。消した投稿は知らせで一覧から除かれる。
 * - 他人の投稿を表示できたときだけ、通報とブロックの操作を出す（[moderationActions]・[moderation]。要件 11.1・11.7。判定は
 *   moderationActionsFor の 1 か所で、フィードと同じ）。ブロックできたら投稿者を知らせ（下に残っているフィードが除く）、
 *   [ModerationUiState.blockedAuthor] で詳細を閉じる合図を出す（iOS の dismiss()：HomeView.swift:1258-1264）。
 * - 曲の付いた投稿を表示できたら、その曲を引いて、公開中なら曲のボタンを出す（[music]。曲 PR 8）。押したときだけ鳴らし、もう一度押すと止める。
 *   画面を離れた・アプリが裏に回った（画面が [stopMusic] を呼ぶ）・この ViewModel が捨てられた、で止める。電話などは再生の部品が止める。
 *   止めるのは、この画面が鳴らしている曲だけ（再生の部品はアプリで 1 つ。別の画面の曲は止めない）。
 * - ほかの画面で、表示している投稿を消した・投稿者をブロックした、の知らせを受けたら、表示できない旨に替える（[hideIfGone]）。
 *   詳細が別のタブに残っている間も受け取れるよう、画面でなくこの ViewModel の [scope] で集める（下のタブを切り替えても残る）。
 *   この画面で行った削除・ブロックでは替えない（今までどおり、終わったら画面が詳細を閉じる）。
 *
 * @param likeStateStore いいねの表示状態（アプリ全体で 1 つ）。
 * @param postDeleter 自分の投稿の削除（アプリ全体で 1 つ）。
 * @param writeGate 書き込みの可否。いいねの書き込みが無効なビルドでは、いいねのボタンを押せなくする（[canLike]）。
 *   削除の書き込みが無効なビルドでは、削除を出さない（[PostDeleteUiState.available]）。
 * @param isOnline 接続の有無（NetworkMonitor.isOnline）。
 * @param currentUid いまログインしているユーザーの uid（いなければ null）。投稿を読めたときに、自分の投稿かを決めるのに読む。
 * @param scope この ViewModel の viewModelScope（RootViewModel と同じ理由で外から渡す）。
 * @param moderationRepository 通報・ブロックの書き込み（[moderation] が使う。失敗の記録も行う）。
 * @param blockedUsers ブロックできたことの知らせ（アプリ全体で 1 つ）。この画面のブロックを流し、ほかの画面のブロックを受ける。
 * @param musicTrackRepository 投稿に付いた曲の読み取りと、音声の端末への保存。
 * @param musicPlayer 曲を鳴らす部品（アプリ全体で 1 つ）。
 * @param deletedPosts 自分が消した投稿の知らせ（DeletedPosts.events）。
 * @param shownPosts 表示する投稿を 1 ページ読むたびに、いいねの確認と並べて呼ぶ口（お気に入りの確認）。既定は何もしない。
 */
class PostDetailViewModel(
    private val postId: PostId,
    private val repository: PostReadRepository,
    private val authorProfileCache: AuthorProfileCache,
    private val likeStateStore: LikeStateStore,
    private val postDeleter: PostDeleter,
    writeGate: WriteGate,
    private val analytics: AnalyticsFacade,
    val isOnline: StateFlow<Boolean>,
    private val currentUid: () -> Uid?,
    private val scope: CoroutineScope,
    moderationRepository: ModerationRepository,
    blockedUsers: BlockedUsers,
    private val musicTrackRepository: MusicTrackRepository,
    private val musicPlayer: MusicPlayer,
    deletedPosts: Flow<PostId> = emptyFlow(),
    private val shownPosts: ShownPostsListener = ShownPostsListener.NONE,
) : ViewModel(scope) {

    private val mutableState = MutableStateFlow<PostDetailUiState>(PostDetailUiState.Loading)

    val state: StateFlow<PostDetailUiState> = mutableState.asStateFlow()

    /** 投稿者の表示（uid → 名前とアイコン）。まだ入っていない uid は読み込み中。 */
    val authors: StateFlow<Map<Uid, AuthorDisplay>> = authorProfileCache.authors

    /** いいね済みの投稿（全画面で共有）。 */
    val liked: StateFlow<Set<PostId>> = likeStateStore.liked

    /** 押した結果のいいね数（全画面で共有）。画面は displayedLikeCount で数を出す。 */
    val likeCountOverrides: StateFlow<Map<PostId, LikeCountOverride>> = likeStateStore.countOverrides

    /** いいねのボタンを押せるか（このビルドでいいねの書き込みが有効か）。 */
    val canLike: Boolean = writeGate.isEnabled(WriteCapability.LIKE)

    /** このビルドで自分の投稿の削除の書き込みが有効か（ビルド時に決まるので、作った時点で 1 回だけ読む）。 */
    private val canDelete: Boolean = writeGate.isEnabled(WriteCapability.POST_DELETE)

    private val mutableDeleteState = MutableStateFlow(PostDeleteUiState())

    /** 自分の投稿の削除の状態。 */
    val deleteState: StateFlow<PostDeleteUiState> = mutableDeleteState.asStateFlow()

    /**
     * 通報・ブロックの操作（要件 11.1〜11.4・11.6・11.7）。画面は [PostModeration.state] でダイアログを出し、
     * [PostModeration.handlers] で操作を呼ぶ。ブロックできたら [ModerationUiState.blockedAuthor] が入る（画面が詳細を閉じる）。
     */
    val moderation: PostModeration = PostModeration(moderationRepository, writeGate, isOnline, currentUid, blockedUsers, scope)

    private val mutableModerationActions = MutableStateFlow<Set<ModerationAction>>(emptySet())

    /** 表示している投稿に出す通報・ブロックの操作。読み込み中・表示できない・失敗・自分の投稿では空。 */
    val moderationActions: StateFlow<Set<ModerationAction>> = mutableModerationActions.asStateFlow()

    /** 読み込み中か（作った直後の取得と再試行の二重の実行を防ぐ）。 */
    private var loading = false

    private val mutableMusic = MutableStateFlow<MusicUiState>(MusicUiState.None)

    /** 投稿に付いた曲のボタンの状態。曲なし・取り下げ済み・引けなかった投稿では [MusicUiState.None]。 */
    val music: StateFlow<MusicUiState> = mutableMusic.asStateFlow()

    /** ボタンに出している曲（公開中で、音声の置き場が分かったもの）。ボタンを出していなければ null。 */
    private var musicTrack: MusicTrackView? = null

    /** 表示している投稿が、いまのユーザーの投稿か（計装 `music_played` の `is_own_post`）。 */
    private var isOwnPost = false

    /**
     * 鳴らす操作の番号。押す・止めるたびに進める（iOS の `operationNumber`）。音声の用意を待つ間に止められた・押し直されたことと、
     * 古い再生の「止まった」の知らせが遅れて届いたことを、番号が変わったことで知る（止めた後に鳴り出す・状態を上書きする、を防ぐ）。
     */
    private var musicOperation = 0

    /** この投稿を消した知らせを受けたか。消した投稿は戻らないので、true になったら戻さない。 */
    private var postDeleted = false

    /** この画面を開いた後に、知らせで受けたブロックの uid。読み込み中は投稿者が分からないので、読めたときに照らし合わせるために残す。 */
    private var blockedAuthors: Set<Uid> = emptySet()

    init {
        // 読み込みより先に集め始める（読み込み中の知らせを落とさない）
        deletedPosts.onEach { deleted ->
            if (deleted == postId) {
                postDeleted = true
                hideIfGone()
            }
        }.launchIn(scope)
        blockedUsers.events.onEach { author ->
            blockedAuthors = blockedAuthors + author
            hideIfGone()
        }.launchIn(scope)
        // この画面のブロックを送っている間は知らせを見送るので、送り終えて（失敗して）詳細を閉じないと決まったら見直す
        moderation.state.onEach { hideIfGone() }.launchIn(scope)
        load()
    }

    /** 知らせで受けた削除・ブロックに [post] が当たるか。 */
    private fun isGone(post: PostView): Boolean = postDeleted || post.userId in blockedAuthors

    /**
     * この画面で行った削除・ブロックの途中か、終わったところか。終わったら画面が詳細を閉じるので、知らせで表示を替えない
     * （閉じる間に「表示できません」が見えるのを防ぐ）。知らせは、終わった印が付く前にも後にも届きうるので、両方を見る。
     */
    private fun isClosingBySelf(): Boolean {
        val delete = mutableDeleteState.value
        val block = moderation.state.value
        return delete.deleting || delete.deleted || block.sendingAction == ModerationAction.BLOCK || block.blockedAuthor != null
    }

    /**
     * 知らせで受けた削除・ブロックに当たっていれば、表示できない旨に替える。曲を止めて片付け、削除・通報・ブロックの操作と、
     * 出していた確認も下げる。読み込み中・失敗の表示では投稿者が分からないので、消した投稿だけを替える（ブロックは読めたときに [load] が見る）。
     */
    private fun hideIfGone() {
        val gone = when (val current = mutableState.value) {
            is PostDetailUiState.Loaded -> isGone(current.post)
            PostDetailUiState.Loading, is PostDetailUiState.Failed -> postDeleted
            PostDetailUiState.Unavailable -> false
        }
        if (!gone || isClosingBySelf()) return
        mutableState.value = PostDetailUiState.Unavailable
        clearMusic()
        isOwnPost = false
        mutableDeleteState.value = PostDeleteUiState()
        mutableModerationActions.value = emptySet()
        moderation.cancelReport()
        moderation.cancelBlock()
    }

    /** 曲のボタンを片付ける（鳴っていれば止める）。 */
    private fun clearMusic() {
        stopMusic()
        musicTrack = null
        mutableMusic.value = MusicUiState.None
    }

    /**
     * 曲のボタンを押した。止まっている・失敗していれば鳴らし、用意している・鳴っていれば止める。ボタンを出していなければ何もしない。
     * 鳴らし始める押下のたびに `music_played` を 1 回送る（失敗の後の押し直しも数える。止めるときは送らない：iOS と同じ）。
     */
    fun onToggleMusic() {
        val track = musicTrack ?: return
        when (mutableMusic.value) {
            is MusicUiState.Loading, is MusicUiState.Playing -> {
                stopMusic()
                return
            }
            MusicUiState.None -> return
            is MusicUiState.Ready, is MusicUiState.Failed -> Unit
        }
        analytics.logEvent(EventName.MUSIC_PLAYED, musicPlayedParams(track, isOwnPost))
        val operation = ++musicOperation
        mutableMusic.value = MusicUiState.Loading(track.title)
        scope.launch {
            val result = musicTrackRepository.localAudioFile(track)
            // ⚠️ 待っている間に止められた（画面を離れた・押し直した）なら何もしない。この確かめが無いと、離れた後に鳴り出す
            if (operation != musicOperation) return@launch
            when (result) {
                is AppResult.Err -> failMusic(
                    track,
                    if (result.error == MUSIC_AUDIO_SIZE_MISMATCH) MUSIC_FAILURE_SIZE_MISMATCH else MUSIC_FAILURE_NETWORK,
                )
                is AppResult.Ok -> {
                    val started = musicPlayer.play(result.value) {
                        // 最後まで流れた・電話などで止まった・別の画面の曲に替えられた。この押下の再生のときだけ「止まっている」に戻す
                        if (operation == musicOperation && mutableMusic.value is MusicUiState.Playing) {
                            mutableMusic.value = MusicUiState.Ready(track.title)
                        }
                    }
                    if (started) mutableMusic.value = MusicUiState.Playing(track.title) else failMusic(track, MUSIC_FAILURE_PLAYBACK)
                }
            }
        }
    }

    /**
     * この画面の曲を止める（画面を離れた・アプリが裏に回った・この ViewModel が捨てられた）。用意している途中なら、用意できても鳴らさない。
     * 鳴らしていない・別の画面が鳴らしている、ときは何もしない（再生の部品はアプリで 1 つなので、他の画面の曲を止めない）。
     */
    fun stopMusic() {
        // 状態は 1 回だけ読み、曲名と「鳴っていたか」を同じ値から決める
        val state = mutableMusic.value
        val title = when (state) {
            is MusicUiState.Loading -> state.title
            is MusicUiState.Playing -> state.title
            else -> return
        }
        val wasPlaying = state is MusicUiState.Playing
        // 先に番号を進めてから止める（止めたことで届く「止まった」の知らせを、古い操作のものとして捨てるため）
        musicOperation++
        mutableMusic.value = MusicUiState.Ready(title)
        if (wasPlaying) musicPlayer.stop()
    }

    /** ViewModel が捨てられた（詳細を閉じた）。鳴らしていれば止める。 */
    override fun onCleared() {
        stopMusic()
        super.onCleared()
    }

    /** 曲を用意できなかった・鳴らせなかった。記録して、文言を出す（押せば再試行）。 */
    private fun failMusic(track: MusicTrackView, reason: String) {
        analytics.logEvent(EventName.MUSIC_PLAY_FAILED, musicPlayFailedParams(track, reason))
        mutableMusic.value = MusicUiState.Failed(track.title)
    }

    /**
     * 表示できた投稿 [post] の曲 [trackId] を引く。公開中なら曲のボタンを出す。引けなかったら出さない（iOS と同じく、通信の失敗でもエラーは出さない）。
     * 引けなかった原因は、リポジトリが Logcat に残す（MusicTrackRepository の reportUnreadable）。
     */
    private suspend fun loadMusic(post: PostView, trackId: String) {
        val result = musicTrackRepository.track(trackId)
        // 引いている間に、ほかの画面で消した・投稿者をブロックしたなら、ボタンを出さない
        if (isGone(post)) return
        when (result) {
            is AppResult.Err -> Unit
            is AppResult.Ok -> result.value?.let { track ->
                musicTrack = track
                mutableMusic.value = MusicUiState.Ready(track.title)
            }
        }
    }

    /** 失敗の後に読み直す。読み込み中は何もしない。 */
    fun retry() {
        load()
    }

    /** 表示している投稿のいいねを押す（要件 9.7〜9.9）。表示できる投稿が無ければ何もしない。 */
    fun toggleLike() {
        val post = (mutableState.value as? PostDetailUiState.Loaded)?.post ?: return
        scope.launch { likeStateStore.toggle(post.postId, post.likesCount) }
    }

    /** 削除を押した。確認のダイアログを出す。削除を出していない・削除中・削除の後・オフラインの間は何もしない。 */
    fun requestDelete() {
        mutableDeleteState.update { state ->
            val ready = state.available && !state.deleting && !state.deleted && isOnline.value
            if (ready) state.copy(confirming = true) else state
        }
    }

    /** 確認のダイアログを閉じた（キャンセル・外を押した・戻る操作）。 */
    fun cancelDelete() {
        mutableDeleteState.update { it.copy(confirming = false) }
    }

    /**
     * 確認のダイアログで「削除」を押した。ダイアログを閉じて削除を始める。ダイアログを出していなければ何もしない（二度押しを通さない）。
     * ダイアログを出している間にオフラインになっても止めない（読み直しがサーバーに届かず `Network` の失敗になり、理由を出す）。
     */
    fun confirmDelete() {
        val post = (mutableState.value as? PostDetailUiState.Loaded)?.post ?: return
        var start = false
        mutableDeleteState.update { state ->
            start = state.confirming && !state.deleting
            if (start) state.copy(confirming = false, deleting = true, error = null) else state
        }
        if (!start) return
        scope.launch {
            val result = postDeleter.delete(post.postId)
            mutableDeleteState.update { state ->
                when (result) {
                    is AppResult.Ok -> state.copy(deleting = false, deleted = true)
                    is AppResult.Err -> state.copy(deleting = false, error = result.error)
                }
            }
            // 削除の間に見送った知らせ（ほかの画面で先に消した）があれば、失敗を出さずに表示できない旨にする
            hideIfGone()
        }
    }

    /** 削除の失敗のダイアログを閉じた。 */
    fun dismissDeleteError() {
        mutableDeleteState.update { it.copy(error = null) }
    }

    private fun load() {
        if (loading) return
        loading = true
        // 読み直すときは、前に出していた曲のボタンを片付ける（鳴っていれば止める）。読めたら曲を引き直す
        clearMusic()
        mutableState.value = PostDetailUiState.Loading
        scope.launch {
            val next = when (val result = repository.fetch(postId)) {
                is AppResult.Err -> {
                    analytics.logError(result.error, CONTEXT)
                    // 読んでいる間に消した投稿は、読み直しても出ないので再試行を出さない
                    if (postDeleted) {
                        PostDetailUiState.Unavailable
                    } else {
                        PostDetailUiState.Failed(result.error, failedWhileOffline = !isOnline.value)
                    }
                }
                is AppResult.Ok -> when (val lookup = result.value) {
                    // 読んでいる間に、ほかの画面で消した・投稿者をブロックした投稿は、読めても出さない（名前・いいね・曲も取りに行かない）
                    is PostLookup.Found -> if (isGone(lookup.post)) {
                        PostDetailUiState.Unavailable
                    } else {
                        scope.launch { authorProfileCache.ensure(setOf(lookup.post.userId)) }
                        scope.launch { likeStateStore.refresh(listOf(lookup.post.postId)) }
                        scope.launch { shownPosts.onShown(listOf(lookup.post.postId)) }
                        // 曲の付いた投稿だけ、曲を引く（取得を待たずに投稿を表示する。ボタンは引けてから出る）
                        lookup.post.musicTrackId?.let { trackId -> scope.launch { loadMusic(lookup.post, trackId) } }
                        PostDetailUiState.Loaded(lookup.post)
                    }
                    PostLookup.Deleted, PostLookup.NoPermission -> PostDetailUiState.Unavailable
                    is PostLookup.Unreadable -> {
                        analytics.logError(AppError.Unknown("PostDecode.${lookup.reason}"), CONTEXT)
                        PostDetailUiState.Unavailable
                    }
                }
            }
            loading = false
            mutableState.value = next
            // 削除を出すのは、表示できた投稿がいまのユーザーの投稿のときだけ
            val own = next is PostDetailUiState.Loaded && next.post.userId == currentUid()
            isOwnPost = own
            mutableDeleteState.update { it.copy(available = canDelete && own) }
            // 通報・ブロックを出すのは、表示できた投稿が他人の投稿のときだけ（判定はフィードと同じ 1 か所）
            mutableModerationActions.value = if (next is PostDetailUiState.Loaded) moderation.actionsFor(next.post) else emptySet()
        }
    }

    private companion object {
        /** 記録の発生箇所。 */
        const val CONTEXT = "PostDetailViewModel.load"
    }
}
