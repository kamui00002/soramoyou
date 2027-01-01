// ⭐️ 写真の保存と共有で、権限が増えず、渡せるファイルが 1 つの場所に限られることの検査（android-photo-save-share 条件 7・13）
package com.yoshidometoru.soramoyou

import com.yoshidometoru.soramoyou.feature.photoexport.SHARED_PHOTOS_AUTHORITY_SUFFIX
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import org.w3c.dom.Element

class SharedPhotoManifestTest {

    private val manifest = parse(File("src/main/AndroidManifest.xml"))

    private fun parse(file: File): Element {
        assertTrue(file.isFile, "ファイルが見つからない: ${file.path}")
        return DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(file).documentElement
    }

    private fun Element.all(tag: String): List<Element> =
        getElementsByTagName(tag).let { list -> (0 until list.length).map { list.item(it) as Element } }

    @Test
    fun `アプリが宣言する権限は、接続の有無とカメラの2つだけ`() {
        val permissions = listOf("uses-permission", "uses-permission-sdk-23").flatMap { manifest.all(it) }
        assertEquals(
            listOf("android.permission.ACCESS_NETWORK_STATE", "android.permission.CAMERA"),
            permissions.map { it.getAttribute("android:name") },
        )
    }

    @Test
    fun `カメラとオートフォーカスは必須にせず、カメラの無い端末にもPlayで出す`() {
        val features = manifest.all("uses-feature").associate { it.getAttribute("android:name") to it.getAttribute("android:required") }
        assertEquals(mapOf("android.hardware.camera" to "false", "android.hardware.camera.autofocus" to "false"), features)
    }

    @Test
    fun `写真を渡す入口は1つで、外から開けず、渡した分だけ読む許しを出す`() {
        val provider = manifest.all("provider").single()
        assertEquals("androidx.core.content.FileProvider", provider.getAttribute("android:name"))
        assertEquals("false", provider.getAttribute("android:exported"))
        assertEquals("true", provider.getAttribute("android:grantUriPermissions"))
        // コードが使う名前と同じで、アプリ ID ごとに違う
        assertEquals("\${applicationId}$SHARED_PHOTOS_AUTHORITY_SUFFIX", provider.getAttribute("android:authorities"))
        val meta = provider.all("meta-data").single()
        assertEquals("android.support.FILE_PROVIDER_PATHS", meta.getAttribute("android:name"))
        assertEquals("@xml/shared_photo_paths", meta.getAttribute("android:resource"))
    }

    @Test
    fun `渡せる場所は、共有する写真だけを置くフォルダ1つ`() {
        val paths = parse(File("src/main/res/xml/shared_photo_paths.xml")).all("*").single()
        assertEquals("cache-path", paths.tagName)
        assertEquals("shared_photos/", paths.getAttribute("path"))
        val container = File("src/main/kotlin/com/yoshidometoru/soramoyou/di/AppContainer.kt").readText()
        assertTrue("SharedPhotoFolder(java.io.File(appContext.cacheDir, \"shared_photos\"))" in container)
    }

    @Test
    fun `渡した写真は、ログアウトと退会でも消す`() {
        val container = File("src/main/kotlin/com/yoshidometoru/soramoyou/di/AppContainer.kt").readText()
        assertTrue(Regex("""(?m)^\s*sessionManager\.register \{ .*sharedPhotoFolder\.clear\(\) \} \}$""").containsMatchIn(container))
    }
}
