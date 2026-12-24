// ⭐️ 下のタブの切り替えの書き方（保存と復元・戻す先・押した瞬間の値で決めること）のソース検査（組1）
package com.yoshidometoru.soramoyou.feature.root

import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * Navigation の戻る履歴は JVM の単体テストでは動かせないので、書き方を固定する（SignedInNavHostSourceTest と同じ考え方）。
 * 動きの判断（どのタブを押したら何をするか）は純関数なので MainTabTest が見る。ここで見るのは、壊すと画面が消える書き方だけ。
 */
class MainTabNavigationSourceTest {

    /** コメントを除き、空白を 1 つにそろえたソース。 */
    private fun code(name: String): String {
        val file = File("src/main/kotlin/com/yoshidometoru/soramoyou/feature/root/$name")
        assertTrue(file.isFile, "$name が見つからない: ${file.absolutePath}")
        return file.readText()
            .replace(Regex("""/\*.*?\*/""", RegexOption.DOT_MATCHES_ALL), "")
            .replace(Regex("""//[^\n]*"""), "")
            .replace(Regex("""\s+"""), " ")
    }

    @Test
    fun `タブの切り替えは、根のグラフまで戻して保存し、前の画面を復元する`() {
        val code = code("MainTabNavigation.kt")

        // 開始の行き先（ホーム）まで戻す形にすると、ホームで開いた画面が切り替えで消えることがある（switchTab の注記）
        assertEquals(
            listOf("popUpTo(graph.id) { saveState = true } launchSingleTop = true restoreState = true"),
            Regex("""popUpTo\(.*?restoreState = true""").findAll(code).map { it.value }.toList(),
        )
        assertEquals(1, Regex("""\bnavigate\(""").findAll(code).count(), "タブの切り替えの外で、守りを通さずに画面を開いている")
    }

    @Test
    fun `一番上へ戻るのは、下に画面が無くなるまで（行き先を名指しで戻さない）`() {
        val code = code("MainTabNavigation.kt")

        assertTrue("while (!isAtTabRoot()) { if (!popBackStack()) return }" in code)
        assertTrue("fun NavHostController.isAtTabRoot(): Boolean = previousBackStackEntry == null" in code)
        assertEquals(1, Regex("""\bpopBackStack\b""").findAll(code).count(), "一番上へ戻る所の外で、戻る履歴を戻している")
    }

    @Test
    fun `端末の戻る操作でホームへ移るときも、タブの切り替えと同じ道を通る`() {
        assertTrue("if (backGoesHome(selectedTab(), isAtTabRoot())) switchTab(MainTab.HOME)" in code("MainTabNavigation.kt"))
        assertTrue("{ navController.goHomeFromTabRoot() }" in code("SoramoyouApp.kt"), "戻る操作がタブの切り替えを通っていない")
    }

    @Test
    fun `タブはタブの役割で、選んでいるかを伝える`() {
        assertTrue(".selectable(selected = selected, role = Role.Tab, onClick = onClick)" in code("MainTabBar.kt"))
    }
}
