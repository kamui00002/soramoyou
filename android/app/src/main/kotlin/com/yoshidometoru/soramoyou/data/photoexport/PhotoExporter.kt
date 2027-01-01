// ⭐️ 投稿の写真 1 枚を、写真アプリへの保存と、ほかのアプリへの共有のために用意する（android-photo-save-share 条件 3・5・7・8・12）
package com.yoshidometoru.soramoyou.data.photoexport

import com.yoshidometoru.soramoyou.data.remote.read.RemoteImageUrlPolicy
import com.yoshidometoru.soramoyou.data.remote.read.remoteImageUrlOf
import java.io.File
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext

/** 保存・共有できなかった理由。 */
enum class PhotoExportFailure {
    /** 写真を読めなかった（通信など）。 */
    LOAD,

    /** 端末に書けなかった（空きが無いなど）。 */
    WRITE,
}

/** 共有の用意の結果。 */
sealed interface PreparedShare {
    data class Ready(val file: File) : PreparedShare
    data class Failed(val reason: PhotoExportFailure) : PreparedShare
}

/** 写真の保存と共有の用意。取り消された場合は例外（CancellationException）で抜ける。 */
interface PhotoExporter {
    /** この端末で「写真に保存」を出すか。 */
    val canSave: Boolean

    /** [url] の写真を写真アプリに足す。できたら null。 */
    suspend fun save(url: String): PhotoExportFailure?

    /** [url] の写真を、ほかのアプリへ渡せる場所に置く。 */
    suspend fun prepareShare(url: String): PreparedShare
}

/**
 * [PhotoExporter] の実装。
 *
 * - 読む直前に、[policy] でもう一度 URL を確かめる（画面に届く URL は確かめ済みだが、読む口でも守る）
 * - 位置情報を落とせない写真（JPEG として読めないもの）は、読めなかった扱いにして外へ出さない
 *
 * @param album 写真アプリのアルバム。null なら保存できない端末。
 * @param report 失敗の記録。写真の URL は秘密の文字を含むので、例外の型の名前だけを渡す。
 */
class DefaultPhotoExporter(
    private val policy: RemoteImageUrlPolicy,
    private val source: PhotoSource,
    private val album: PhotoAlbum?,
    private val sharedPhotos: SharedPhotoFolder,
    private val io: CoroutineDispatcher,
    private val report: (where: String, type: String) -> Unit,
) : PhotoExporter {

    override val canSave: Boolean = album != null

    override suspend fun save(url: String): PhotoExportFailure? {
        if (album == null) return PhotoExportFailure.WRITE
        val jpeg = load(url) ?: return PhotoExportFailure.LOAD
        val done = attempt("PhotoExporter.save") {
            withContext(io) {
                val photo = album.create()
                var published = false
                try {
                    photo.write(jpeg)
                    // 書いている間に取り消されたら、見えるようにせずに消す
                    currentCoroutineContext().ensureActive()
                    photo.publish()
                    published = true
                } finally {
                    if (!published) photo.discard()
                }
            }
        }
        return if (done == null) PhotoExportFailure.WRITE else null
    }

    override suspend fun prepareShare(url: String): PreparedShare {
        val jpeg = load(url) ?: return PreparedShare.Failed(PhotoExportFailure.LOAD)
        val file = attempt("PhotoExporter.prepareShare") { withContext(io) { sharedPhotos.put(jpeg) } }
        return file?.let(PreparedShare::Ready) ?: PreparedShare.Failed(PhotoExportFailure.WRITE)
    }

    /** 位置情報などを落とした写真。読めなければ null。 */
    private suspend fun load(url: String): ByteArray? {
        val allowed = remoteImageUrlOf(url, policy) ?: return null
        return attempt("PhotoExporter.load") {
            source.read(allowed)?.let { bytes -> withContext(io) { jpegWithoutMetadata(bytes) } }
        }
    }

    /** [block] の結果。失敗したら記録して null。取り消しはそのまま投げる。 */
    private suspend fun <T : Any> attempt(where: String, block: suspend () -> T?): T? = try {
        block()
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        report(where, e.javaClass.simpleName)
        null
    }
}
