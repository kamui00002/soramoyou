// ⭐️ ほかのアプリへ渡す写真の一時ファイルの置き場（android-photo-save-share 条件 7）
package com.yoshidometoru.soramoyou.data.photoexport

import java.io.File
import java.io.IOException
import java.util.UUID

/**
 * ほかのアプリへ渡す写真を、いつも 1 枚だけ置く場所。渡せるのは [directory] の下だけ（res/xml/shared_photo_paths.xml）。
 *
 * - 置く前に、前に渡した写真を消す
 * - 場所は毎回違う名前のフォルダにする。同じ場所に置くと、前に渡した相手が、次の写真まで読めてしまう
 */
class SharedPhotoFolder(private val directory: File) {

    /** 前の写真を消してから、[jpeg] を置く。書けなければ、書きかけを消して例外を投げる。 */
    @Synchronized
    fun put(jpeg: ByteArray): File {
        clear()
        val folder = File(directory, UUID.randomUUID().toString())
        try {
            if (!folder.mkdirs()) throw IOException("共有する写真の置き場を作れない")
            return File(folder, FILE_NAME).apply { writeBytes(jpeg) }
        } catch (e: IOException) {
            clear()
            throw e
        }
    }

    /** 渡した写真を消す。 */
    @Synchronized
    fun clear() {
        directory.deleteRecursively()
    }

    private companion object {
        /** 受け取った側に見えるファイル名。 */
        const val FILE_NAME = "soramoyou.jpg"
    }
}
