// ⭐️ アプリのカメラで撮った写真と、その一時ファイルの置き場（android-sky-camera 条件 9・10・15）
package com.yoshidometoru.soramoyou.data.camera

import java.io.File
import java.io.IOException
import java.time.Instant
import java.util.UUID

/**
 * 撮った写真 1 枚。
 *
 * @property file アプリの中の一時ファイル。編集へ写し終えたら消す。
 * @property shutterAt シャッターを押した時刻。写真に撮影日時が書かれていない端末で使う（CameraX 1.7.0 は自分では書き足さない）。
 * @property savedToAlbum 写真アプリにも残せたか。残さない端末（Android 9 以下）では null。
 */
data class CapturedPhoto(val file: File, val shutterAt: Instant, val savedToAlbum: Boolean?)

/** 撮った写真の一時ファイルの置き場。ほかのアプリへ渡す写真の置き場（shared_photos）とは分ける。 */
class CapturedPhotoFolder(private val directory: File) {

    /** これから撮る写真の場所。ファイルはまだ作らない。 */
    fun newFile(): File {
        if (!directory.isDirectory && !directory.mkdirs()) throw IOException("撮った写真の置き場を作れない")
        return File(directory, "${UUID.randomUUID()}.jpg")
    }

    /** 残っている写真を全部消す。 */
    fun clear() {
        directory.deleteRecursively()
    }
}
