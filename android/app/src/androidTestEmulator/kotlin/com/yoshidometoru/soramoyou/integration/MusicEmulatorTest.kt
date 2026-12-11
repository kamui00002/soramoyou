// ⭐️ 投稿に付いた曲を、開発機のエミュレータと端末の再生の部品で確かめる結合テスト（曲 PR 8・設計書 docs/design-music.md §4.3）
package com.yoshidometoru.soramoyou.integration

import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.yoshidometoru.soramoyou.SoramoyouApplication
import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.data.model.MusicTrackView
import com.yoshidometoru.soramoyou.data.repository.PostLookup
import com.yoshidometoru.soramoyou.di.AppContainer
import com.yoshidometoru.soramoyou.feature.detail.MusicUiState
import com.yoshidometoru.soramoyou.feature.detail.PostDeleteUiState
import com.yoshidometoru.soramoyou.feature.detail.PostDetailScreen
import com.yoshidometoru.soramoyou.feature.detail.PostDetailViewModel
import com.yoshidometoru.soramoyou.feature.feed.LikeDisplay
import com.yoshidometoru.soramoyou.feature.moderation.ModerationHandlers
import com.yoshidometoru.soramoyou.feature.moderation.ModerationUiState
import com.yoshidometoru.soramoyou.ui.theme.SoramoyouTheme
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.sin
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/**
 * 実行の前に、開発機で `android/tools/start-firebase-emulators.sh` を起動しておく（rules はリポジトリのまま）。
 * 実行は `./gradlew :app:connectedEmulatorDebugAndroidTest`（仮想端末が要る）。
 *
 * - 曲と投稿は Firestore のエミュレータに、ルールを通さずに置く（[EmulatorBackend.seed]。曲を書くのは管理用スクリプトだけで、アプリには書く口が無い）。
 * - 音声は Storage のエミュレータに置かない。管理者として Storage へ直接送る口は、エミュレータ全体を落とした前例がある（[EmulatorBackend.storageObject] の注記）。
 *   そのため、Storage の本物の読み口は「無い音声を読むと NotFound になる」（読み取りのルールが music/ を許している）までを確かめ、
 *   鳴らす試験は、端末の保存先（cacheDir/music）に、試験の中で作ったサイン波の音声を置いて行う（大きさが合えば通信しない経路）。
 *   Storage から音声を取ってきて保存する成功の経路は、ここでは通らない（実機・本番の確かめに回す）。
 */
@RunWith(AndroidJUnit4::class)
class MusicEmulatorTest {

    @get:Rule
    val rule = createComposeRule()

    private val application = ApplicationProvider.getApplicationContext<SoramoyouApplication>()
    private val container: AppContainer = application.container

    /** 試験の曲の音声を置く場所（本番と同じ cacheDir/music/{trackId}.m4a）。 */
    private val audioFile = File(File(application.cacheDir, "music"), "$TRACK_ID.m4a")

    /** 試験で作った詳細の ViewModel のスコープ（終わったら止める）。 */
    private var scope: CoroutineScope? = null

    @Before
    fun resetEmulator() {
        // 前のテストのデータと、前の回に端末へ保存した音声を残さない
        EmulatorBackend.reset()
        audioFile.delete()
    }

    @After
    fun cleanUp() {
        // 鳴らしたままにしない（再生の部品はアプリで 1 つ。触るのはメインスレッドだけ）。端末に置いた音声も消す
        InstrumentationRegistry.getInstrumentation().runOnMainSync { container.musicPlayer.stop() }
        scope?.cancel()
        audioFile.delete()
    }

    @Test
    fun 曲つきの投稿は曲のIDを読み_公開中の曲だけを引ける() = runBlocking {
        EmulatorBackend.seed("musicTracks", TRACK_ID, track(isActive = true))
        EmulatorBackend.seed("musicTracks", DRAFT_ID, track(id = DRAFT_ID, isActive = false))
        EmulatorBackend.seed("posts", POST_ID, post(TRACK_ID))

        val found = (container.postReadRepository.fetch(PostId(POST_ID)) as AppResult.Ok).value as PostLookup.Found
        assertEquals(TRACK_ID, found.post.musicTrackId)
        assertEquals(
            AppResult.Ok(MusicTrackView(TRACK_ID, TITLE, "music/$TRACK_ID.m4a", AUDIO_BYTES, isActive = true)),
            container.musicTrackRepository.track(TRACK_ID),
        )
        // 下書き（取り下げ済みも同じ）と、無い曲は、曲なし
        assertEquals(AppResult.Ok(null), container.musicTrackRepository.track(DRAFT_ID))
        assertEquals(AppResult.Ok(null), container.musicTrackRepository.track("sora-none"))
    }

    @Test
    fun Storageに無い音声は_本物の読み口で無いという失敗になり_落ちない() = runBlocking {
        // 読み取りのルールが music/ を許していなければ PermissionDenied になる。NotFound は「読ませてもらえたが無い」
        val missing = MusicTrackView("sora-none", TITLE, "music/sora-none.m4a", AUDIO_BYTES, isActive = true)
        assertEquals(AppResult.Err(AppError.NotFound), container.musicTrackRepository.localAudioFile(missing))
    }

    @Test
    fun 詳細を開くと曲のボタンが出て_押すと鳴り_もう一度押すと止まる() {
        EmulatorBackend.seed("musicTracks", TRACK_ID, track(isActive = true))
        EmulatorBackend.seed("posts", POST_ID, post(TRACK_ID))
        // 端末に、曲の bytes と同じ大きさの音声を置く（Storage から取ってこない経路）
        audioFile.parentFile?.mkdirs()
        audioFile.writeBytes(sineWav())
        assertEquals(AUDIO_BYTES, audioFile.length())

        val viewModel = detailViewModel()
        rule.setContent {
            SoramoyouTheme {
                val state by viewModel.state.collectAsState()
                val music by viewModel.music.collectAsState()
                PostDetailScreen(
                    state = state,
                    authors = emptyMap(),
                    isOnline = true,
                    likes = LikeDisplay(emptySet(), emptyMap(), canLike = false),
                    deleteState = PostDeleteUiState(),
                    music = music,
                    onRetry = {},
                    onToggleLike = {},
                    onToggleMusic = viewModel::onToggleMusic,
                    onBack = {},
                    onOpenAuthor = {},
                    onRequestDelete = {},
                    onConfirmDelete = {},
                    onCancelDelete = {},
                    onDismissDeleteError = {},
                    moderation = ModerationUiState(),
                    moderationActions = emptySet(),
                    moderationHandlers = NO_MODERATION,
                )
            }
        }

        rule.waitUntil(TIMEOUT_MILLIS) { viewModel.music.value == MusicUiState.Ready(TITLE) }
        rule.onNodeWithContentDescription("曲 $TITLE を再生").performScrollTo().performClick()
        rule.waitUntil(TIMEOUT_MILLIS) { viewModel.music.value == MusicUiState.Playing(TITLE) }
        rule.onNodeWithContentDescription("曲 $TITLE を停止").assertExists()

        rule.onNodeWithContentDescription("曲 $TITLE を停止").performScrollTo().performClick()
        rule.waitUntil(TIMEOUT_MILLIS) { viewModel.music.value == MusicUiState.Ready(TITLE) }
        rule.onNodeWithContentDescription("曲 $TITLE を再生").assertExists()
    }

    /** アプリと同じ部品で作る、投稿 [POST_ID] の詳細の ViewModel（ログインしていない）。 */
    private fun detailViewModel(): PostDetailViewModel {
        val viewModelScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate).also { scope = it }
        return PostDetailViewModel(
            PostId(POST_ID),
            container.postReadRepository,
            container.authorProfileCache,
            container.likeStateStore,
            container.postDeleter,
            container.writeGate,
            container.analytics,
            container.networkMonitor.isOnline,
            { null },
            viewModelScope,
            container.moderationRepository,
            container.blockedUsers,
            container.musicTrackRepository,
            container.musicPlayer,
        )
    }

    private companion object {
        const val TRACK_ID = "sora-test"
        const val DRAFT_ID = "sora-draft"
        const val POST_ID = "MUSIC1"
        const val TITLE = "てすとのきょく"
        const val TIMEOUT_MILLIS = 20_000L

        /**
         * 試験の音声の長さ・標本化の周波数（8 kHz・16 bit・1 チャンネルの WAV。30 秒）。
         * ⚠️ 待ちの上限（[TIMEOUT_MILLIS] の 20 秒）より長くする。短いと、停止を押さなくても自然に流れ終わって「止まっている」に
         *    戻り、停止の確かめが空振りで通ってしまう。
         */
        const val SAMPLE_RATE = 8_000
        const val SECONDS = 30
        const val AUDIO_BYTES = 44L + SAMPLE_RATE * SECONDS * 2

        /** 通報・ブロックの操作は、この試験では使わない。 */
        val NO_MODERATION = ModerationHandlers(
            onRequestReport = {},
            onRequestBlock = {},
            onSubmitReport = {},
            onCancelReport = {},
            onConfirmBlock = {},
            onCancelBlock = {},
            onDismissReported = {},
            onDismissFailure = {},
        )

        /** 管理用スクリプトが書く形の曲（設計書 §1.1）。REST の `fields` の中身。 */
        fun track(id: String = TRACK_ID, isActive: Boolean): String =
            """"trackId":{"stringValue":"$id"},"title":{"stringValue":"$TITLE"},"mood":{"stringValue":"calm"},""" +
                """"durationSec":{"doubleValue":$SECONDS.0},"storagePath":{"stringValue":"music/$id.m4a"},""" +
                """"bytes":{"integerValue":"$AUDIO_BYTES"},"order":{"integerValue":"0"},"isActive":{"booleanValue":$isActive},""" +
                """"addedAt":{"timestampValue":"2026-12-11T00:00:00Z"}"""

        /** 曲 [trackId] の付いた公開の投稿（iOS が書く形。画像はエミュレータの Storage の URL の形）。 */
        fun post(trackId: String): String =
            """"userId":{"stringValue":"u1"},"visibility":{"stringValue":"public"},""" +
                """"createdAt":{"timestampValue":"2026-12-11T00:00:00Z"},"musicTrackId":{"stringValue":"$trackId"},""" +
                """"images":{"arrayValue":{"values":[{"mapValue":{"fields":{"url":{"stringValue":"http://10.0.2.2:9199/v0/b/demo-soramoyou.appspot.com/o/m.jpg"},"order":{"integerValue":"0"}}}}]}}"""

        /** 440 Hz のサイン波の WAV（試験の中で作る音声。本物の曲のファイルはリポジトリに入れない）。拡張子は .m4a のまま置くが、再生の部品は中身で形式を見分ける。 */
        fun sineWav(): ByteArray {
            val samples = SAMPLE_RATE * SECONDS
            val buffer = ByteBuffer.allocate(44 + samples * 2).order(ByteOrder.LITTLE_ENDIAN)
            buffer.put("RIFF".toByteArray()).putInt(36 + samples * 2).put("WAVE".toByteArray())
            buffer.put("fmt ".toByteArray()).putInt(16).putShort(1).putShort(1).putInt(SAMPLE_RATE).putInt(SAMPLE_RATE * 2).putShort(2).putShort(16)
            buffer.put("data".toByteArray()).putInt(samples * 2)
            repeat(samples) { i -> buffer.putShort((sin(2 * PI * 440 * i / SAMPLE_RATE) * 8_000).toInt().toShort()) }
            return buffer.array()
        }
    }
}
