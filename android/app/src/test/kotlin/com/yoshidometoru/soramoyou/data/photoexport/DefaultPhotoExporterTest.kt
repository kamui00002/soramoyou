// ⭐️ 写真の保存と共有の用意の単体テスト（android-photo-save-share 条件 3・5・7・8・12）
package com.yoshidometoru.soramoyou.data.photoexport

import com.yoshidometoru.soramoyou.data.remote.read.RemoteImageUrlPolicy
import java.io.File
import java.io.IOException
import kotlin.io.path.createTempDirectory
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertNotEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.runBlocking

class DefaultPhotoExporterTest {

    private val root: File = createTempDirectory("photo-export").toFile()
    private val sharedDirectory = File(root, "shared_photos")
    private val url = "http://10.0.2.2:9199/v0/b/demo-soramoyou.appspot.com/o/a.jpg?alt=media"

    /** 中身が空の、いちばん小さい JPEG の形。 */
    private val jpeg = byteArrayOf(0xFF.toByte(), 0xD8.toByte(), 0xFF.toByte(), 0xD9.toByte())
    private val comment = byteArrayOf(0xFF.toByte(), 0xFE.toByte(), 0, 3, 7)
    private val withComment = jpeg.copyOfRange(0, 2) + comment + jpeg.copyOfRange(2, 4)

    private val reads = mutableListOf<String>()
    private var bytes: () -> ByteArray? = { withComment }
    private val reports = mutableListOf<Pair<String, String>>()
    private val album = FakeAlbum()

    @AfterTest
    fun deleteFiles() {
        root.deleteRecursively()
    }

    private fun exporter(album: PhotoAlbum? = this.album, shared: File = sharedDirectory) = DefaultPhotoExporter(
        policy = RemoteImageUrlPolicy.EMULATOR,
        source = { reads += it; bytes() },
        album = album,
        sharedPhotos = SharedPhotoFolder(shared),
        io = Dispatchers.Unconfined,
        report = { where, type -> reports += where to type },
    )

    private class FakeAlbum : PhotoAlbum {
        val steps = mutableListOf<String>()
        var written: ByteArray? = null
        var failAt: String? = null
        var onWrite: () -> Unit = {}

        private fun step(name: String) {
            steps += name
            if (failAt == name) throw IOException("x")
        }

        override fun create(): PendingPhoto {
            step("create")
            return object : PendingPhoto {
                override fun write(jpeg: ByteArray) {
                    written = jpeg
                    step("write")
                    onWrite()
                }

                override fun publish() = step("publish")
                override fun discard() = step("discard")
            }
        }
    }

    @Test
    fun `保存は、付け足しを落とした写真を書いてから見えるようにする`() = runBlocking {
        assertNull(exporter().save(url))
        assertEquals(listOf("create", "write", "publish"), album.steps)
        assertContentEquals(jpeg, album.written)
    }

    @Test
    fun `書く・見えるようにする、のどちらで失敗しても、書きかけを消す`() = runBlocking {
        for (step in listOf("write", "publish")) {
            album.steps.clear()
            album.failAt = step
            assertEquals(PhotoExportFailure.WRITE, exporter().save(url))
            assertEquals("discard", album.steps.last())
        }
        album.failAt = "create"
        assertEquals(PhotoExportFailure.WRITE, exporter().save(url))
        assertEquals("PhotoExporter.save" to "IOException", reports.last())
    }

    @Test
    fun `書いている間に取り消されたら、見えるようにせずに消す`() = runBlocking {
        lateinit var job: Job
        album.onWrite = { job.cancel() }
        job = async(Dispatchers.Unconfined, start = CoroutineStart.LAZY) { exporter().save(url) }
        job.start()
        job.join()
        assertTrue(job.isCancelled)
        assertEquals(listOf("create", "write", "discard"), album.steps)
        assertEquals(emptyList(), reports)
    }

    @Test
    fun `このビルドのStorageの形でないURLは、読まない`() = runBlocking {
        for (bad in listOf("", "https://example.com/a.jpg", "file:///data/a.jpg", "$url#x")) {
            assertEquals(PhotoExportFailure.LOAD, exporter().save(bad))
            assertEquals(PreparedShare.Failed(PhotoExportFailure.LOAD), exporter().prepareShare(bad))
        }
        assertEquals(emptyList(), reads)
    }

    @Test
    fun `読めない・JPEGでない写真は、保存も共有もしない`() = runBlocking {
        val sources: List<() -> ByteArray?> = listOf({ null }, { throw IOException(url) }, { "<html>".toByteArray() })
        for (source in sources) {
            bytes = source
            assertEquals(PhotoExportFailure.LOAD, exporter().save(url))
            assertEquals(PreparedShare.Failed(PhotoExportFailure.LOAD), exporter().prepareShare(url))
        }
        assertEquals(emptyList(), album.steps)
        assertFalse(sharedDirectory.exists())
        // 記録には型の名前だけを渡す（URL は載せない）
        assertEquals(setOf("PhotoExporter.load" to "IOException"), reports.toSet())
    }

    @Test
    fun `共有は、付け足しを落とした写真を1枚だけ置き、次の共有で前の写真を消し、場所を変える`() = runBlocking {
        val first = assertIs<PreparedShare.Ready>(exporter().prepareShare(url)).file
        assertContentEquals(jpeg, first.readBytes())
        val second = assertIs<PreparedShare.Ready>(exporter().prepareShare(url)).file
        assertNotEquals(first, second)
        assertFalse(first.exists())
        assertEquals(listOf(second), sharedDirectory.walk().filter { it.isFile }.toList())

        SharedPhotoFolder(sharedDirectory).clear()
        assertFalse(second.exists())
    }

    @Test
    fun `共有の置き場に書けなければ、失敗にする`() = runBlocking {
        val file = File(root, "file").apply { writeText("x") }
        assertEquals(PreparedShare.Failed(PhotoExportFailure.WRITE), exporter(shared = File(file, "under")).prepareShare(url))
    }

    @Test
    fun `Android 9以下では保存を出さず、Android 10以上では出す`() = runBlocking {
        assertNull(photoAlbumFor(28) { error("作らない") })
        assertNotNull(photoAlbumFor(29) { album })
        assertFalse(exporter(album = null).canSave)
        assertEquals(PhotoExportFailure.WRITE, exporter(album = null).save(url))
        assertTrue(exporter().canSave)
    }
}
