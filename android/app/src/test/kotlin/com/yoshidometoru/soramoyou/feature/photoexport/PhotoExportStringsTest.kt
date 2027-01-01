// ⭐️ 写真の保存と共有の文言が iOS 版と同じことの単体テスト（android-photo-save-share）
package com.yoshidometoru.soramoyou.feature.photoexport

import com.yoshidometoru.soramoyou.ui.UiTextSources
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class PhotoExportStringsTest {

    private val iosFile = "Views/HomeView.swift"

    @Test
    fun `メニューの項目・選ぶダイアログの題・保存できた文はiOSと同じ`() {
        UiTextSources.assertIosHasStrings(
            listOf(
                "action_save_photo" to "Label(\"%s\", systemImage: \"square.and.arrow.down\")",
                "action_share_photo" to "Label(\"%s\", systemImage: \"square.and.arrow.up\")",
                "photo_save_choice_title" to ".confirmationDialog(\"%s\", isPresented: \$showingSaveOptions)",
                "action_save_this_photo" to "Button(\"%s（編集済み）\")",
                "action_save_all_photos" to "Button(\"%s（編集済み）\")",
                "photo_saved_one" to "savedCount == 1 ? \"%s\"",
            ),
            iosFile,
        )
        val many = UiTextSources.readStrings().getValue("photo_saved_many").replace("%1\$d", "\\(savedCount)")
        assertTrue("\"$many\"" in UiTextSources.iosSource(iosFile), many)
    }

    @Test
    fun `一部だけ保存できた文は、全部の枚数、保存できた枚数の順`() {
        assertEquals("3枚中2枚を保存しました", UiTextSources.readStrings().getValue("photo_saved_partly").format(3, 2))
    }
}
