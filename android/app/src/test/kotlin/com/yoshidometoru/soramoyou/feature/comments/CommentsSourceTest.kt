// ⭐️ コメントの差し込み口が、段階の足りないビルドで何も作らないことのソース検査（android-comments 要件 7.2・10.1）
package com.yoshidometoru.soramoyou.feature.comments

import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals

class CommentsSourceTest {

    private val feature = File("src/main/kotlin/com/yoshidometoru/soramoyou/feature")

    /** コメントを除き、空白を 1 つにそろえたソース。 */
    private fun source(path: String): String = File(feature, path).readText()
        .replace(Regex("""/\*[\s\S]*?\*/|//[^\n]*"""), "")
        .replace(Regex("""\s+"""), " ")

    @Test
    fun `差し込み口は、ViewModel を作る前に、書き込みの可否を確かめて null を返す`() {
        val body = source("comments/CommentsSlot.kt").substringAfter("fun postCommentsSlot(").substringAfter("): PostCommentsSlot? { ")
        assertEquals("if (!container.writeGate.isEnabled(WriteCapability.COMMENT)) return null", body.substringBefore(" val "))
    }

    @Test
    fun `投稿詳細は、コメントがあるときだけキーボードの余白を足す`() {
        val screen = source("detail/PostDetailScreen.kt")
        assertEquals(1, Regex("""\.imePadding\(""").findAll(screen).count())
        val padded = "if (comments == null) { Modifier } else { Modifier " +
            ".consumeWindowInsets(WindowInsets.navigationBars.only(WindowInsetsSides.Bottom)) .imePadding() }"
        assertEquals(1, screen.split(padded).size - 1)
    }
}
