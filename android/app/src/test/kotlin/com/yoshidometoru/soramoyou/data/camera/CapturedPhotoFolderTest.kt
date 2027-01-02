// ⭐️ 撮った写真の一時ファイルの置き場の試験（android-sky-camera 条件 15）
package com.yoshidometoru.soramoyou.data.camera

import java.io.File
import java.nio.file.Files
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals
import kotlin.test.assertTrue

class CapturedPhotoFolderTest {

    private val root: File = Files.createTempDirectory("captured").toFile()
    private val directory = File(root, "captured_photos")
    private val folder = CapturedPhotoFolder(directory)

    @AfterTest
    fun cleanUp() {
        root.deleteRecursively()
    }

    @Test
    fun `写真ごとに別の場所を返し、消すと全部無くなり、その後もまた使える`() {
        val first = folder.newFile().apply { writeText("a") }
        val second = folder.newFile().apply { writeText("b") }
        assertNotEquals(first, second)
        assertEquals(directory, first.parentFile)

        folder.clear()
        assertFalse(first.exists() || second.exists())
        folder.newFile().writeText("c")
    }

    @Test
    fun `残った写真は、次の起動とログアウトで消し、ほかのアプリへ渡せる場所には置かない`() {
        val source = File("src/main/kotlin/com/yoshidometoru/soramoyou")
        val container = File(source, "di/AppContainer.kt").readText()
        assertTrue("CapturedPhotoFolder(java.io.File(appContext.cacheDir, \"captured_photos\"))" in container)
        assertTrue(Regex("""(?m)^\s*sessionManager\.register \{ .*capturedPhotoFolder\.clear\(\) \} \}$""").containsMatchIn(container))
        val activity = File(source, "MainActivity.kt").readText()
        assertTrue(Regex("""(?m)^\s*if \(savedInstanceState == null\) .*capturedPhotoFolder\.clear\(\) \}$""").containsMatchIn(activity))
        assertFalse("captured_photos" in File("src/main/res/xml/shared_photo_paths.xml").readText())
    }
}
