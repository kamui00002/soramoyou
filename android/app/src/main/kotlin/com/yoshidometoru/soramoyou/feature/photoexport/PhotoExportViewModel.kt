// ⭐️ 投稿詳細の「写真に保存」と「共有」の状態（android-photo-save-share 条件 1・2・4・5・6・9・10・11）
package com.yoshidometoru.soramoyou.feature.photoexport

import androidx.annotation.StringRes
import androidx.lifecycle.ViewModel
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.data.photoexport.PhotoExportFailure
import com.yoshidometoru.soramoyou.data.photoexport.PhotoExporter
import com.yoshidometoru.soramoyou.data.photoexport.PreparedShare
import java.io.File
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

/** 進めている作業。 */
enum class PhotoExportWork { SAVING, SHARING }

/** 終わった後に 1 回だけ出す知らせ。 */
sealed interface PhotoExportNotice {
    /** 全部保存できた。 */
    data class Saved(val count: Int) : PhotoExportNotice

    /** 一部だけ保存できた。[reason] は最後に失敗した 1 枚の理由。 */
    data class PartlySaved(val saved: Int, val total: Int, val reason: PhotoExportFailure) : PhotoExportNotice

    /** 1 枚もできなかった。 */
    data class Failed(val work: PhotoExportWork, val reason: PhotoExportFailure) : PhotoExportNotice
}

/**
 * 保存と共有の状態。
 *
 * @property photos 表示している投稿の全部の写真の URL（読めない写真は空の文字列）。表示できていなければ空。
 * @property shownIndex いま見ている写真の番号。
 * @property choosing 「この画像を保存」「すべての画像を保存」を選んでいる間の、「この画像」の URL。選んでいなければ null。
 * @property shareFile ほかのアプリへ渡す用意ができた写真。画面が共有の画面を開いたら null に戻す。
 */
data class PhotoExportUiState(
    val photos: List<String> = emptyList(),
    val shownIndex: Int = 0,
    val choosing: String? = null,
    val work: PhotoExportWork? = null,
    val notice: PhotoExportNotice? = null,
    val shareFile: File? = null,
) {
    /** いま見ている写真の URL。見えていなければ null（「写真に保存」「共有」を出さない）。 */
    val shownPhoto: String? get() = photos.getOrNull(shownIndex)?.takeIf { it.isNotBlank() }

    /** 保存か共有の途中か（共有の画面を開く直前も含む）。 */
    val busy: Boolean get() = work != null || shareFile != null
}

/**
 * 投稿詳細の写真の保存と共有。
 *
 * - 対象は、押したときに見ている 1 枚。途中でめくっても変わらない
 * - 途中で画面を離れたら [stop] で止める。ログアウトと画面を閉じたときは、[scope] ごと止まる
 * - 分析のイベントは送らない（iOS 版も送っていない。データ セーフティの答えも変わらない）
 *
 * @param isOnline 接続の有無。オフラインの間は始めない。
 * @param scope この ViewModel の viewModelScope。
 */
class PhotoExportViewModel(
    private val exporter: PhotoExporter,
    val isOnline: StateFlow<Boolean>,
    private val scope: CoroutineScope,
) : ViewModel(scope) {

    /** この端末で「写真に保存」を出すか。 */
    val canSave: Boolean = exporter.canSave

    private val mutableState = MutableStateFlow(PhotoExportUiState())
    val state: StateFlow<PhotoExportUiState> = mutableState.asStateFlow()

    private var job: Job? = null

    /** 表示している投稿の写真が決まった。表示できなくなったら空を渡す（途中の作業を止め、選ぶダイアログも閉じる）。 */
    fun onPhotos(urls: List<String>) {
        if (urls == mutableState.value.photos) return
        stop()
        mutableState.update { it.copy(photos = urls, choosing = null) }
    }

    /** めくって、見ている写真が変わった。 */
    fun onPhotoShown(index: Int) {
        mutableState.update { it.copy(shownIndex = index) }
    }

    /** 「写真に保存」を押した。1 枚の投稿ならすぐ保存し、2 枚以上なら選ばせる。 */
    fun requestSave() {
        val current = mutableState.value
        val photo = current.shownPhoto ?: return
        if (!canSave || !canStart()) return
        if (current.photos.size == 1) save(listOf(photo)) else mutableState.update { it.copy(choosing = photo) }
    }

    /** 「この画像を保存」を選んだ。 */
    fun saveChosen() {
        val photo = mutableState.value.choosing ?: return
        mutableState.update { it.copy(choosing = null) }
        saveConfirmed(listOf(photo))
    }

    /** 「すべての画像を保存」を選んだ。 */
    fun saveAll() {
        if (mutableState.value.choosing == null) return
        mutableState.update { it.copy(choosing = null) }
        saveConfirmed(mutableState.value.photos)
    }

    /** 選ぶダイアログを閉じた。 */
    fun cancelChoice() {
        mutableState.update { it.copy(choosing = null) }
    }

    /** 「共有」を押した。いま見ている 1 枚を用意する。 */
    fun share() {
        val photo = mutableState.value.shownPhoto ?: return
        start(PhotoExportWork.SHARING) {
            val prepared = exporter.prepareShare(photo)
            currentCoroutineContext().ensureActive()
            mutableState.update {
                when (prepared) {
                    is PreparedShare.Ready -> it.copy(work = null, shareFile = prepared.file)
                    is PreparedShare.Failed -> it.copy(work = null, notice = PhotoExportNotice.Failed(PhotoExportWork.SHARING, prepared.reason))
                }
            }
        }
    }

    /** 共有の画面を開いた（もう一度開かないように、用意した写真を下げる）。 */
    fun onShareOpened() {
        mutableState.update { it.copy(shareFile = null) }
    }

    fun dismissNotice() {
        mutableState.update { it.copy(notice = null) }
    }

    /** 途中の作業を止める。止めた作業の知らせも共有の画面も出さない。もう保存し終えた写真は残る。 */
    fun stop() {
        job?.cancel()
        job = null
        mutableState.update { it.copy(work = null, shareFile = null) }
    }

    private fun canStart(): Boolean = !mutableState.value.busy && isOnline.value

    /** 選ぶダイアログで決めた保存。選んでいる間にオフラインになっていたら、黙って閉じずに、できなかった理由を出す。 */
    private fun saveConfirmed(urls: List<String>) {
        if (isOnline.value) {
            save(urls)
        } else {
            mutableState.update { it.copy(notice = PhotoExportNotice.Failed(PhotoExportWork.SAVING, PhotoExportFailure.LOAD)) }
        }
    }

    private fun save(urls: List<String>) = start(PhotoExportWork.SAVING) {
        var saved = 0
        var failure: PhotoExportFailure? = null
        // 1 枚が失敗しても、残りは続ける。読めない写真（空の URL）も、保存できなかった枚数に数える
        for (url in urls) {
            val result = exporter.save(url)
            currentCoroutineContext().ensureActive()
            if (result == null) saved++ else failure = result
        }
        mutableState.update { it.copy(work = null, notice = saveNotice(saved, urls.size, failure)) }
    }

    private fun start(work: PhotoExportWork, block: suspend () -> Unit) {
        if (!canStart()) return
        // 印を先に付ける（二度押しの 2 回目を、作業が始まる前から断る）
        mutableState.update { it.copy(work = work, notice = null) }
        job = scope.launch { block() }
    }
}

/** 保存の結果の知らせ。[failure] は失敗が 1 枚も無ければ null。 */
private fun saveNotice(saved: Int, total: Int, failure: PhotoExportFailure?): PhotoExportNotice = when {
    failure == null -> PhotoExportNotice.Saved(saved)
    saved == 0 -> PhotoExportNotice.Failed(PhotoExportWork.SAVING, failure)
    else -> PhotoExportNotice.PartlySaved(saved, total, failure)
}

/** 文字列リソースと、差し込む数。 */
data class PhotoExportText(@param:StringRes val id: Int, val args: List<Int> = emptyList())

/** 知らせの見出し。 */
fun photoExportTitle(notice: PhotoExportNotice): PhotoExportText = when (notice) {
    is PhotoExportNotice.Saved ->
        if (notice.count == 1) {
            PhotoExportText(R.string.photo_saved_one)
        } else {
            PhotoExportText(R.string.photo_saved_many, listOf(notice.count))
        }
    is PhotoExportNotice.PartlySaved -> PhotoExportText(R.string.photo_saved_partly, listOf(notice.total, notice.saved))
    is PhotoExportNotice.Failed -> when (notice.work) {
        PhotoExportWork.SAVING -> PhotoExportText(R.string.photo_save_failed)
        PhotoExportWork.SHARING -> PhotoExportText(R.string.photo_share_failed)
    }
}

/** 知らせに添える、できなかった理由。全部できたときは null。 */
@StringRes
fun photoExportReason(notice: PhotoExportNotice): Int? {
    val reason = when (notice) {
        is PhotoExportNotice.Saved -> return null
        is PhotoExportNotice.PartlySaved -> notice.reason
        is PhotoExportNotice.Failed -> notice.reason
    }
    return when (reason) {
        PhotoExportFailure.LOAD -> R.string.photo_export_reason_load
        PhotoExportFailure.WRITE -> R.string.photo_export_reason_write
    }
}
