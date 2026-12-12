// ⭐️ 投稿に付いた曲（30 秒の切り出し）を 1 回だけ鳴らす部品（曲 PR 8・設計書 docs/design-music.md §4.1・§4.2）
package com.yoshidometoru.soramoyou.platform

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.os.Handler
import android.os.Looper
import java.io.File

/**
 * 端末のファイル 1 つを鳴らす部品。アプリ全体で 1 つ（AppContainer）にして、2 つの画面の曲が重ならないようにする。
 * 試験では偽物に差し替える。呼ぶのはメインスレッドだけ（画面の ViewModel から）。
 */
interface MusicPlayer {

    /**
     * [file] を頭から 1 回だけ鳴らす（繰り返さない）。鳴っている曲があれば、先にそれを止める。
     *
     * @param onStopped 鳴らし始められたときだけ、鳴り終わったときに 1 回呼ぶ。最後まで流れた・音声フォーカスを失った（電話など）・
     *   別の曲に替えられた・[stop] で止めた、のどれでも呼ぶ（自動で鳴り直すことはない）。
     * @return 鳴らし始められたら true。始められなければ false（このとき [onStopped] は呼ばない）。
     */
    fun play(file: File, onStopped: () -> Unit): Boolean

    /** 鳴っている曲を止める。鳴っていなければ何もしない。 */
    fun stop()
}

/**
 * [MusicPlayer] の本番の実装。OS の `MediaPlayer` で鳴らす（Media3 などの依存は足さない：設計書 §4.1）。
 *
 * - 鳴らす前に、音声フォーカス（＝今どのアプリが音を出してよいかの OS の札）を「一時的に」取る。他のアプリの音楽は止まり、
 *   止めて手放すと再開できる（iOS の `.notifyOthersOnDeactivation` と同じ狙い）。電話中などで取れなければ鳴らさない。
 * - フォーカスを失ったら（電話・他のアプリの再生）止める。少し音を下げてよいだけの一時的な喪失（通知音など）では止めない
 *   （音を下げるのは OS が行う）。フォーカスが戻っても自動では鳴り直さない（iOS と同じ）。
 * - 音の種類は「メディア」。消音（マナーモード）でも、利用者が押したときは鳴る（iOS の `.playback` と同じ）。
 *
 * @param context アプリの Context。
 * @param reportFailure 鳴らせなかった理由を残す（本番は Logcat の警告。値に利用者のデータは含めない）。
 */
class AndroidMusicPlayer(
    context: Context,
    private val reportFailure: (where: String, error: Exception) -> Unit,
) : MusicPlayer {

    private val audioManager: AudioManager =
        requireNotNull(context.applicationContext.getSystemService(AudioManager::class.java)) { "AudioManager を取得できない" }

    private val attributes: AudioAttributes = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_MEDIA)
        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
        .build()

    /** フォーカスの変化はメインスレッドで受ける（再生の状態を触るのはメインスレッドだけにするため）。 */
    private val mainHandler = Handler(Looper.getMainLooper())

    /** 鳴らしている間だけ持つ、再生とフォーカスの札と、止まったときの知らせ先。 */
    private var current: Playback? = null

    private class Playback(val player: MediaPlayer, val focus: AudioFocusRequest, val onStopped: () -> Unit)

    override fun play(file: File, onStopped: () -> Unit): Boolean {
        // 鳴っている曲があれば、先に止めて前の持ち主に知らせる（2 曲を重ねない）
        stop()
        val focus = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
            .setAudioAttributes(attributes)
            .setOnAudioFocusChangeListener({ change ->
                // 失った（他のアプリの再生）・一時的に失った（電話など）ときは止める。音を下げてよいだけのときは鳴らし続ける
                if (change == AudioManager.AUDIOFOCUS_LOSS || change == AudioManager.AUDIOFOCUS_LOSS_TRANSIENT) stop()
            }, mainHandler)
            .build()
        if (audioManager.requestAudioFocus(focus) != AudioManager.AUDIOFOCUS_REQUEST_GRANTED) {
            reportFailure("MusicPlayer.play.focus", IllegalStateException("音声フォーカスを取れない"))
            return false
        }
        val player = MediaPlayer()
        return try {
            player.setAudioAttributes(attributes)
            player.setDataSource(file.path)
            // 端末の中の 30 秒のファイルなので、用意は待たずに済む（同期で用意する）
            player.prepare()
            // 最後まで流れた・途中で読めなくなった、はどちらも止めたのと同じに扱う（鳴っていないのに「再生中」を残さない）
            player.setOnCompletionListener { stop() }
            player.setOnErrorListener { _, _, _ ->
                stop()
                true
            }
            player.start()
            current = Playback(player, focus, onStopped)
            true
        } catch (e: Exception) {
            // 音声として読めない・用意できない。札を手放し、再生の部品を捨てて「鳴らせなかった」と返す
            reportFailure("MusicPlayer.play", e)
            player.release()
            audioManager.abandonAudioFocusRequest(focus)
            false
        }
    }

    override fun stop() {
        val playback = current ?: return
        current = null
        try {
            playback.player.stop()
        } catch (e: IllegalStateException) {
            // 再生の部品が失敗の状態のときは stop を受け付けない。どのみち下で捨てるので、残すだけにする
            reportFailure("MusicPlayer.stop", e)
        }
        playback.player.release()
        // 音を止めてから札を手放す（止まっていた他のアプリの音楽が再開できる）
        audioManager.abandonAudioFocusRequest(playback.focus)
        playback.onStopped()
    }
}
