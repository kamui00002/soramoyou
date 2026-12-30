// ⭐️ キーボードの分の余白を、根の画面の 1 か所で付けていることのソース検査
package com.yoshidometoru.soramoyou.feature.root

import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * 本文の領域は、根の Scaffold の中身の修飾子 1 つで決まる（ログイン前の画面も、ログイン後の全部の画面も、これを受け取る）。
 * 次の 3 つを、この順で付けていることを確かめる。順が変わると、余白が二重になるか、キーボードの下に本文が入る。
 *
 * 1. padding(padding)：Scaffold が決めた余白（システムバー・広告の枠・下のタブ）
 * 2. consumeWindowInsets(padding)：1 で空けた分は「済んだ」と、中の部品に知らせる
 * 3. imePadding()：キーボードの高さのうち、2 の残りだけを空ける。中の画面が自分で付ける imePadding は、済んだ扱いになって 0 になる
 *
 * 実際の見え方（入力欄がキーボードの上に出るか）は JVM では確かめられないので、端末で見る。
 * 窓の側の設定（adjustResize）は MainActivityManifestTest が見る。
 */
class KeyboardInsetsSourceTest {

    private val appSource = File("src/main/kotlin/com/yoshidometoru/soramoyou/feature/root/SoramoyouApp.kt")

    /** 本文の修飾子の、点から始まる呼び出しの並び（注釈の行は除く）。見つからなければ空。 */
    private fun bodyModifierCalls(source: String): List<String> {
        val code = source.lines().filterNot { it.trimStart().startsWith("//") }.joinToString("\n")
        val chain = Regex("""\{\s*padding\s*->\s*val\s+modifier\s*=\s*Modifier((?:\s*\.\w+\([^()]*\))+)""").find(code) ?: return emptyList()
        return Regex("""\.(\w+\([^()]*\))""").findAll(chain.groupValues[1]).map { it.groupValues[1] }.toList()
    }

    private val expected = listOf("fillMaxSize()", "padding(padding)", "consumeWindowInsets(padding)", "imePadding()")

    @Test
    fun `根の本文は、余白・済んだ印・キーボードの余白の順で付ける`() {
        assertEquals(expected, bodyModifierCalls(appSource.readText()))
    }

    @Test
    fun `陽性対照：済んだ印が無い形と、順が逆の形を見分ける`() {
        fun source(vararg calls: String) = "Scaffold { padding ->\n    val modifier = Modifier\n" +
            calls.joinToString("\n") { "        // 注釈\n        .$it" } + "\n    when (screen) {}\n}"

        assertEquals(expected, bodyModifierCalls(source(*expected.toTypedArray())))
        assertEquals(expected - "consumeWindowInsets(padding)", bodyModifierCalls(source("fillMaxSize()", "padding(padding)", "imePadding()")))
        assertEquals(
            listOf("fillMaxSize()", "imePadding()", "consumeWindowInsets(padding)", "padding(padding)"),
            bodyModifierCalls(source("fillMaxSize()", "imePadding()", "consumeWindowInsets(padding)", "padding(padding)")),
        )
    }
}
