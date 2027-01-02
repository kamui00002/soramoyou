// ⭐️ 写真の保存と共有を、本物の写真のデータベースと FileProvider で通す（android-photo-save-share 条件 3・5・6・7・12）
package com.yoshidometoru.soramoyou.data.photoexport

import android.content.ContentUris
import android.content.Context
import android.graphics.Bitmap
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import androidx.core.content.FileProvider
import androidx.exifinterface.media.ExifInterface
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.yoshidometoru.soramoyou.data.remote.read.RemoteImageUrlPolicy
import com.yoshidometoru.soramoyou.feature.photoexport.SHARED_PHOTOS_AUTHORITY_SUFFIX
import java.io.ByteArrayInputStream
import java.io.File
import java.io.IOException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

/**
 * Firebase のエミュレータは使わない（写真を読む口だけを、位置情報入りの見本に差し替える）。Android 10 以上の AVD で流す。
 * 足した写真だけを、番号で覚えて消す（端末にある、ほかの写真には触らない）。
 */
@RunWith(AndroidJUnit4::class)
class PhotoExportDeviceTest {

    private val context: Context = ApplicationProvider.getApplicationContext()
    private val url = "http://10.0.2.2:9199/v0/b/demo-soramoyou.appspot.com/o/a.jpg?alt=media"
    private val sharedDirectory = File(context.cacheDir, "shared_photos")
    private val reports = mutableListOf<String>()
    private lateinit var before: Set<Long>

    @Before
    fun rememberPhotos() {
        assumeTrue(Build.VERSION.SDK_INT >= 29)
        before = photoIds()
    }

    @After
    fun deleteAddedPhotos() {
        if (::before.isInitialized) (photoIds() - before).forEach { context.contentResolver.delete(uriOf(it), null, null) }
        sharedDirectory.deleteRecursively()
    }

    private fun uriOf(id: Long): Uri = ContentUris.withAppendedId(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, id)

    /** このアプリが足した写真の番号（書きかけも含む）。 */
    @Suppress("DEPRECATION")
    private fun photoIds(): Set<Long> {
        val collection = MediaStore.setIncludePending(MediaStore.Images.Media.EXTERNAL_CONTENT_URI)
        return context.contentResolver.query(collection, arrayOf(MediaStore.MediaColumns._ID), null, null, null)!!.use { cursor ->
            buildSet { while (cursor.moveToNext()) add(cursor.getLong(0)) }
        }
    }

    /** 位置情報と、90 度の向きを入れた JPEG。 */
    private fun photoWithLocation(): ByteArray {
        val file = File.createTempFile("gps", ".jpg", context.cacheDir)
        try {
            file.outputStream().use { Bitmap.createBitmap(64, 48, Bitmap.Config.ARGB_8888).compress(Bitmap.CompressFormat.JPEG, 90, it) }
            ExifInterface(file).apply {
                setLatLong(35.0, 139.0)
                setAttribute(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_ROTATE_90.toString())
                saveAttributes()
            }
            return file.readBytes()
        } finally {
            file.delete()
        }
    }

    private fun exifOf(bytes: ByteArray) = ExifInterface(ByteArrayInputStream(bytes))

    private fun exporter(album: PhotoAlbum) = DefaultPhotoExporter(
        policy = RemoteImageUrlPolicy.EMULATOR,
        source = { photoWithLocation() },
        album = album,
        sharedPhotos = SharedPhotoFolder(sharedDirectory),
        io = Dispatchers.IO,
        report = { where, type -> reports += "$where $type" },
    )

    private val album = MediaStorePhotoAlbum(context.contentResolver) { where, type -> reports += "$where $type" }

    @Test
    fun saves_into_the_album_without_location() = runBlocking {
        // 陽性対照：元の写真には位置情報が入っている
        assertNotNull(exifOf(photoWithLocation()).latLong)

        assertNull(exporter(album).save(url))

        val added = uriOf((photoIds() - before).single())
        val columns = arrayOf(MediaStore.MediaColumns.RELATIVE_PATH, MediaStore.MediaColumns.IS_PENDING, MediaStore.MediaColumns.MIME_TYPE)
        context.contentResolver.query(added, columns, null, null, null)!!.use { cursor ->
            assertEquals(true, cursor.moveToFirst())
            assertEquals("Pictures/そらもよう/", cursor.getString(0))
            assertEquals(0, cursor.getInt(1))
            assertEquals("image/jpeg", cursor.getString(2))
        }
        val exif = exifOf(context.contentResolver.openInputStream(added)!!.use { it.readBytes() })
        assertNull(exif.latLong)
        assertEquals(90, exif.rotationDegrees)
        assertEquals(emptyList<String>(), reports)
    }

    @Test
    fun leaves_nothing_behind_when_writing_fails() = runBlocking {
        val failing = PhotoAlbum {
            val real = album.create()
            // 陽性対照：書きかけの行は、消すまでは見つかる
            assertEquals(1, (photoIds() - before).size)
            object : PendingPhoto by real {
                override fun write(jpeg: ByteArray) {
                    real.write(jpeg.copyOf(10))
                    throw IOException("x")
                }
            }
        }
        assertEquals(PhotoExportFailure.WRITE, exporter(failing).save(url))
        assertEquals(before, photoIds())
    }

    @Test
    fun shares_only_the_prepared_photo() = runBlocking {
        val authority = context.packageName + SHARED_PHOTOS_AUTHORITY_SUFFIX
        val file = (exporter(album).prepareShare(url) as PreparedShare.Ready).file
        val uri = FileProvider.getUriForFile(context, authority, file)
        val shared = context.contentResolver.openInputStream(uri)!!.use { it.readBytes() }
        assertNull(exifOf(shared).latLong)
        assertEquals(90, exifOf(shared).rotationDegrees)

        // 渡す場所の外のファイルは、渡す名前を作れない
        for (outside in listOf(File(context.cacheDir, "music/a.m4a"), File(context.noBackupFilesDir, "a.jpg"), File(context.filesDir, "a.jpg"))) {
            assertThrows(IllegalArgumentException::class.java) { FileProvider.getUriForFile(context, authority, outside) }
        }
    }
}
