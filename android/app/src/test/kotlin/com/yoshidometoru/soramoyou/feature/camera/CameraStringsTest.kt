// ⭐️ 空カメラの文言が iOS 版と同じことの試験（android-sky-camera）
package com.yoshidometoru.soramoyou.feature.camera

import com.yoshidometoru.soramoyou.ui.UiTextSources
import java.io.File
import kotlin.test.Test
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

class CameraStringsTest {

    @Test
    fun `入口と許可の文言はiOSの投稿の画面と同じ`() {
        UiTextSources.assertIosHasStrings(
            listOf(
                "compose_take_photo" to "Text(\"%s\")",
                "camera_denied_title" to ".alert(\"%s\", isPresented: ${'$'}showCameraDeniedAlert)",
                "camera_open_settings" to "Button(\"%s\")",
            ),
            "Views/PostView.swift",
        )
    }

    @Test
    fun `カメラの画面の文言はiOSの空カメラと同じ`() {
        val package_ = File(System.getProperty("user.dir"), "../../Soramoyou/Packages/SkyCamera/Sources/SkyCamera")
        val view = File(package_, "SkyCameraView.swift").readText()
        val models = File(package_, "SkyCameraModels.swift").readText()
        val strings = UiTextSources.readStrings()
        listOf(
            Triple("camera_close", ".accessibilityLabel(\"%s\")", view),
            Triple("camera_grid", "label: \"%s\"", view),
            Triple("camera_horizon", "label: \"%s\"", view),
            Triple("camera_shutter", ".accessibilityLabel(\"%s\")", view),
            Triple("camera_error_title", ": \"%s\", isPresented: ${'$'}model.isShowingError", view),
            Triple("camera_flash_off", "case .off: return \"%s\"", models),
            Triple("camera_flash_auto", "case .auto: return \"%s\"", models),
            Triple("camera_flash_on", "case .on: return \"%s\"", models),
        ).forEach { (name, pattern, source) ->
            val expected = pattern.replace("%s", assertNotNull(strings[name], "strings.xml に $name が無い"))
            assertTrue(expected in source, "iOS に「$expected」が無い（$name）")
        }
    }
}
