// ⭐️☁️ 投稿に付いた曲の読み取りと、音声の端末への保存（曲 PR 8・設計書 docs/design-music.md §4.2）
package com.yoshidometoru.soramoyou.data.repository

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.data.model.MusicTrackId
import com.yoshidometoru.soramoyou.data.model.MusicTrackView
import com.yoshidometoru.soramoyou.data.remote.read.FirestoreReader
import com.yoshidometoru.soramoyou.data.remote.read.StorageReadClient
import com.yoshidometoru.soramoyou.data.remote.read.StorageReadFailure
import com.yoshidometoru.soramoyou.data.remote.write.DocRef
import java.io.File
import java.io.IOException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.withContext

/**
 * 用意した音声の大きさが、曲の `bytes` と違った（途中で切れた・差し替えの途中など）。
 * 分析イベント `music_play_failed` の `reason` を `size_mismatch` にするのは、この失敗のときだけ（設計書 §6）。
 */
val MUSIC_AUDIO_SIZE_MISMATCH: AppError = AppError.Unknown("MusicAudio.sizeMismatch")

/** 投稿に付いた曲の読み取り（設計書 §4.2 の MusicTrackRepository）。投稿詳細（PostDetailViewModel）が使う。 */
interface MusicTrackRepository {

    /** 公開中の曲だけを返す。取り下げ済み・無い・壊れている → Ok(null)。通信の失敗 → Err。 */
    suspend fun track(trackId: String): AppResult<MusicTrackView?>

    /** 音声を端末（cacheDir/music/{trackId}.m4a）に用意して返す。大きさが bytes と違えば捨てて Err。 */
    suspend fun localAudioFile(track: MusicTrackView): AppResult<File>
}

/**
 * [MusicTrackRepository] の実装。iOS の `MusicCatalogService` の `track(id:)` と `localAudioURL(for:)` を写す。
 *
 * - 曲は `musicTracks/{trackId}` を 1 件だけ読む（既定の読み取り元：サーバー優先。Android の Firestore はメモリだけのキャッシュ）。
 *   rules の musicTracks の read は誰にでも許すが、本番の rules が古いままなら拒否される。そのときも、曲なしの投稿として扱う（写真は見せる）。
 * - 音声は Storage の SDK でバイト列として読み、端末に保存する。保存した音声の大きさが `bytes` と同じなら、2 回目からは通信しない。
 * - 端末に保存する音声は誰でも聴ける公開の曲で、ログインしている人のデータではないので、ログアウトでは消さない（SessionManager に登録しない）。
 *   置き場は OS が容量の足りないときに消してよい cacheDir の下。
 *
 * @param reader Firestore の読み取りの入口。
 * @param storage Storage からバイト列を読む口。
 * @param cacheDirectory 音声の保存先のフォルダ（無ければ作る）。
 * @param io ファイルの読み書きを行うディスパッチャ（本番は Dispatchers.IO）。
 * @param reportUnreadable 曲の文書を読めなかった（読ませてもらえない・通信の失敗など。無い曲は除く）ときに、そのパスと失敗の種類を残す
 *   （本番は Logcat の警告。iOS も引けなかった原因を print で残す：PostMusicButton.swift の load）。
 * @param reportBroken 壊れた曲の文書を飛ばしたときに、そのパスを残す（本番は Logcat の警告。分析のイベントは iOS と同じ 2 つに閉じているため送らない）。
 */
internal class DefaultMusicTrackRepository(
    private val reader: FirestoreReader,
    private val storage: StorageReadClient,
    private val cacheDirectory: File,
    private val io: CoroutineDispatcher,
    private val reportUnreadable: (path: String, error: AppError) -> Unit,
    private val reportBroken: (path: String) -> Unit,
) : MusicTrackRepository {

    override suspend fun track(trackId: String): AppResult<MusicTrackView?> {
        // 形の違う ID（`/` 入りなど）は、そもそも曲として存在しえないので読まない（iOS と同じ）
        if (!MusicTrackId.isValid(trackId)) return AppResult.Ok(null)
        val ref = DocRef.musicTrack(trackId)
        return when (val result = reader.get(ref)) {
            is AppResult.Err -> when (result.error) {
                // 無い曲は、取り下げと同じふつうの状態。曲なしの投稿として扱い、記録もしない（iOS も無い曲は nil で、print しない）
                AppError.NotFound -> AppResult.Ok(null)
                // 読ませてもらえない曲も、曲なしの投稿として扱う（エラーは出さない）。ただし本番の rules が古いままなどの原因を
                // 後から追えるよう、どの文書で何の失敗かを残す
                AppError.PermissionDenied -> {
                    reportUnreadable(ref.path, result.error)
                    AppResult.Ok(null)
                }
                // 通信の失敗などはそのまま返す（画面は曲のボタンを出さない）。原因はここで残す
                else -> {
                    reportUnreadable(ref.path, result.error)
                    result
                }
            }
            is AppResult.Ok -> {
                val raw = result.value ?: return AppResult.Ok(null)
                val track = MusicTrackView.from(raw.id, raw.data)
                if (track == null) {
                    // 壊れた曲は黙って捨てず、どの文書かを残してから飛ばす（docs/tech-spec.md の「無言で落とさない」）
                    reportBroken(ref.path)
                    return AppResult.Ok(null)
                }
                // 下書き・取り下げ済みの曲は出さない
                AppResult.Ok(track.takeIf { it.isActive })
            }
        }
    }

    override suspend fun localAudioFile(track: MusicTrackView): AppResult<File> {
        // ID はそのままファイル名になる。MusicTrackView.from を通った曲は必ず通るが、作り方が増えても `../` を通さないよう、ここでも確かめる
        if (!MusicTrackId.isValid(track.trackId)) return AppResult.Err(AppError.Unknown("MusicAudio.invalidTrackId"))
        val file = File(cacheDirectory, "${track.trackId}.m4a")
        return try {
            // 保存済みで大きさが合えば、それを使う（通信しない）
            if (withContext(io) { file.isFile && file.length() == track.bytes }) return AppResult.Ok(file)
            val bytes = storage.getBytes(track.storagePath, MAX_AUDIO_BYTES)
            // 取ってきたものの大きさが違うときは保存しない（次に押されたときに、また取りに行く）
            if (bytes.size.toLong() != track.bytes) return AppResult.Err(MUSIC_AUDIO_SIZE_MISMATCH)
            withContext(io) { save(bytes, file) }
            AppResult.Ok(file)
        } catch (e: CancellationException) {
            throw e
        } catch (e: StorageReadFailure) {
            AppResult.Err(e.error)
        } catch (e: Exception) {
            // ファイルの読み書きの失敗など。押した画面を落とさず、失敗として返す（種類の名前だけを載せる）
            AppResult.Err(AppError.Unknown("MusicAudio.${e.javaClass.simpleName}"))
        }
    }

    /**
     * [bytes] を、いったん同じフォルダの一時ファイルに書いてから [file] の名前に置き換える（途中で落ちても、半端なファイルが
     * [file] の名前で残らない。iOS の `.atomic` と同じ狙い）。大きさの違う古いファイルがあっても、置き換えで上書きする
     * （同じフォルダの中の名前の置き換えは、置き換え先が既にあっても上書きする）。
     */
    private fun save(bytes: ByteArray, file: File) {
        // mkdirs は、同時に別の処理がフォルダを作ったときも false を返すので、結果でなく「フォルダになっているか」で確かめる
        cacheDirectory.mkdirs()
        if (!cacheDirectory.isDirectory) throw IOException("音声の保存先のフォルダを作れない")
        // ⚠️ createTempFile は接頭辞が 3 字未満だと例外を投げる。曲の ID は 1 字もありうる（[a-z0-9-]{1,64}）ので、
        //    決まった言葉を前に付けて 3 字以上にする
        val temp = File.createTempFile("music-${file.nameWithoutExtension}-", ".part", cacheDirectory)
        try {
            temp.writeBytes(bytes)
            if (!temp.renameTo(file)) throw IOException("音声の名前を置き換えられない")
        } finally {
            // 置き換えに成功していれば一時ファイルはもう無い。失敗したときだけ残りを消す
            temp.delete()
        }
    }

    private companion object {
        /** 読む上限。iOS の音声の読み取り（StorageService.downloadData）と同じ 5 MiB。30 秒の曲は 1 MiB に届かない。 */
        const val MAX_AUDIO_BYTES = 5L * 1024 * 1024
    }
}
