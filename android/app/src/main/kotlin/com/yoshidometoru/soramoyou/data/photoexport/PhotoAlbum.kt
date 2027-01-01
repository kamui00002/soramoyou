// ☁️ 端末の写真アプリの「そらもよう」のアルバムに写真を足す（android-photo-save-share 条件 3・5・13）
package com.yoshidometoru.soramoyou.data.photoexport

import android.content.ContentResolver
import android.content.ContentValues
import android.net.Uri
import android.os.Environment
import android.provider.MediaStore
import java.io.IOException
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter

/** 写真アプリのアルバム。 */
fun interface PhotoAlbum {
    /** これから書く写真の場所を作る。[PendingPhoto.publish] するまで、ほかのアプリには見えない。 */
    fun create(): PendingPhoto
}

/** 書いている途中の写真 1 枚。失敗は例外で知らせる。 */
interface PendingPhoto {
    fun write(jpeg: ByteArray)

    /** 写真アプリに見えるようにする。 */
    fun publish()

    /** 書きかけを消す。例外を投げない。 */
    fun discard()
}

/**
 * この端末で使うアルバム。Android 9 以下では null（保存に権限が要るので、保存そのものを出さない。2027-01-01 の利用者の決定）。
 *
 * @param sdkInt 端末の API レベル（`Build.VERSION.SDK_INT`）。
 */
fun photoAlbumFor(sdkInt: Int, create: () -> PhotoAlbum): PhotoAlbum? = if (sdkInt >= API_WITHOUT_PERMISSION) create() else null

/** 自分の写真を、権限なしで足せるようになった API レベル（Android 10）。 */
private const val API_WITHOUT_PERMISSION = 29

/**
 * [PhotoAlbum] の本番の実装（API 29 以上）。自分のアプリが足す写真だけに触るので、権限は要らない。
 * 書いている間は `IS_PENDING` を 1 にして隠す（developer.android.com の「Access media files from shared storage」）。
 *
 * @param report 書きかけを消せなかったときの記録（例外の型の名前だけを渡す）。
 */
class MediaStorePhotoAlbum(
    private val resolver: ContentResolver,
    private val report: (where: String, type: String) -> Unit,
) : PhotoAlbum {

    override fun create(): PendingPhoto {
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, "soramoyou_${LocalDateTime.now().format(NAME_FORMAT)}.jpg")
            put(MediaStore.MediaColumns.MIME_TYPE, "image/jpeg")
            put(MediaStore.MediaColumns.RELATIVE_PATH, "${Environment.DIRECTORY_PICTURES}/$ALBUM_NAME")
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val collection = MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        return Pending(resolver.insert(collection, values) ?: throw IOException("写真の場所を作れない"))
    }

    private inner class Pending(private val uri: Uri) : PendingPhoto {
        override fun write(jpeg: ByteArray) {
            (resolver.openOutputStream(uri, "w") ?: throw IOException("写真を書けない")).use { it.write(jpeg) }
        }

        override fun publish() {
            val values = ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }
            if (resolver.update(uri, values, null, null) != 1) throw IOException("写真を見えるようにできない")
        }

        override fun discard() {
            try {
                resolver.delete(uri, null, null)
            } catch (e: Exception) {
                report("PhotoAlbum.discard", e.javaClass.simpleName)
            }
        }
    }

    companion object {
        /** 写真アプリに出るアルバムの名前（アプリの名前と同じ）。 */
        const val ALBUM_NAME = "そらもよう"

        private val NAME_FORMAT: DateTimeFormatter = DateTimeFormatter.ofPattern("yyyyMMdd_HHmmss")
    }
}
