// ⭐️ AppContainer が、フォローを変えた回数を 1 つだけ作り、人とタグの 2 つの部品に同じものを渡す結線の検査（組4 の土台）
package com.yoshidometoru.soramoyou.di

import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/**
 * 受け取る側の引数には既定値があるので、渡し忘れてもコンパイルが通り、単体テストも気づかない。本物の AppContainer は作れないので、
 * ソースの文字列で確かめる（考え方とコメントの除き方は InFlightWritesWiringTest と同じ）。
 */
class FollowEditsWiringTest {

    private val appContainer = File("src/main/kotlin", FirebaseInstanceCreationScanner.ALLOWED_PATH)

    /** [code] の中の `[name](` から、対応する閉じ括弧まで。ちょうど 1 か所であることも確かめる。 */
    private fun argumentsOf(code: String, name: String): String {
        val head = "$name("
        assertEquals(1, Regex.fromLiteral(head).findAll(code).count(), "$head が 1 か所ではない")
        val start = code.indexOf(head)
        var depth = 0
        for (i in start + head.length - 1 until code.length) {
            when (code[i]) {
                '(' -> depth++
                ')' -> if (--depth == 0) return code.substring(start, i + 1)
            }
        }
        error("$head の閉じ括弧が見つからない")
    }

    private fun sharesOneCounter(code: String): Boolean =
        Regex("""\bFollowEdits\(\)""").findAll(code).count() == 1 &&
            CONSUMERS.all { "edits = followEdits," in argumentsOf(code, it) }

    private fun withoutComments(source: String): String =
        source.replace(Regex("""/\*.*?\*/""", RegexOption.DOT_MATCHES_ALL), "").replace(Regex("""//[^\n]*"""), "")

    @Test
    fun `回数を1つだけ作り、人とタグのフォローに同じものを渡す`() {
        assertTrue(appContainer.isFile, "AppContainer が見つからない: ${appContainer.absolutePath}")
        assertTrue(sharesOneCounter(withoutComments(appContainer.readText())))
    }

    @Test
    fun `陽性対照：片方への受け渡しを消すと検出する`() {
        assertTrue(sharesOneCounter(FIXTURE))
        CONSUMERS.forEach { name ->
            val arguments = argumentsOf(FIXTURE, name)
            assertFalse(sharesOneCounter(FIXTURE.replace(arguments, arguments.replace("edits = followEdits,", ""))), name)
        }
    }

    private companion object {
        val CONSUMERS = listOf("DefaultTagFollowRepository", "DefaultFollowStateStore")

        /** 陽性対照の写し（本物の組み立てと同じ形）。 */
        val FIXTURE = """
            val followEdits = FollowEdits()
            val tagFollowRepository = DefaultTagFollowRepository(currentUid = currentUid, edits = followEdits,)
            val followStateStore = DefaultFollowStateStore(scope = appScope, edits = followEdits,)
        """.trimIndent()
    }
}
