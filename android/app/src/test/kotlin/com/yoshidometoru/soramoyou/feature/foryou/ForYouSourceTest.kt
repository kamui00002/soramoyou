// ⭐️ 「あなた向け」の画面のソースに、使わないと決めた部品が無いことを確かめる（android-for-you 要件 1.7。設計書の「選んだ側の持ち方」）
package com.yoshidometoru.soramoyou.feature.foryou

import com.yoshidometoru.soramoyou.ui.ScreenStyleScanner
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class ForYouSourceTest {

    private val root = File(System.getProperty("user.dir"), "src/main/kotlin/com/yoshidometoru/soramoyou")

    /** コメントを除いた、このフォルダのソース。 */
    private val sources: Map<String, String> = File(root, "feature/foryou").listFiles { file -> file.extension == "kt" }.orEmpty()
        .associate { it.name to it.readText().replace(Regex("""/\*[\s\S]*?\*/|//[^\n]*"""), "") }

    @Test
    fun `選んだ側を保存して戻す仕組みを使わない`() {
        assertTrue("ForYouSlot.kt" in sources && "HomeFeedPager.kt" in sources, "ソースを読めていない: ${sources.keys}")
        val banned = listOf("rememberSaveable", "SavedStateHandle", "rememberPagerState")
        assertEquals(emptyList(), sources.flatMap { (name, text) -> banned.filter { it in text }.map { "$name: $it" } })
    }

    @Test
    fun `ガラスの部品を使わない`() {
        assertEquals(emptyList(), ScreenStyleScanner.glassReferrers(root).filter { it.startsWith("feature/foryou/") })
    }
}
