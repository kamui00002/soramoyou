// ⭐️ AppContainer が、ブロックを送っている途中の相手をログアウトで捨てるように登録する結線の検査（Android のフォロー。design.md 決定14）
package com.yoshidometoru.soramoyou.di

import java.io.File
import kotlin.test.Test
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/**
 * 登録が無いと、前の人が送り始めたブロックの印がログアウトの後も残り、次の人がその相手をフォローできなくなる。
 * AppContainer は端末が無いと作れないので、ソースの文字列で確かめる（FirestoreMemoryCacheWiringTest と同じ）。
 * :app の単体テストの作業ディレクトリはモジュール直下（android/app）なので、`src/main/kotlin` を直接読む。
 */
class BlockedUsersSessionWiringTest {

    private val appContainer = File("src/main/kotlin", FirebaseInstanceCreationScanner.ALLOWED_PATH)

    /** `BlockedUsers()` を作る式に、続けて sessionManager への登録が付いているか。行の頭が注釈の行は数えない。 */
    private fun registers(source: String): Boolean {
        val code = source.lines().filterNot { it.trim().startsWith("//") || it.trim().startsWith("*") }.joinToString("\n")
        return Regex("""\bBlockedUsers\(\)\s*\.also\(sessionManager::register\)""").containsMatchIn(code)
    }

    @Test
    fun `本物のAppContainerは、BlockedUsersをsessionManagerへ登録する`() {
        assertTrue(appContainer.isFile, "AppContainer が見つからない: ${appContainer.absolutePath}")
        assertTrue(registers(appContainer.readText()), "BlockedUsers をログアウトで捨てる登録が無い")
    }

    @Test
    fun `陽性対照：登録が無いか、注釈の中にしか無ければ検出する`() {
        assertTrue(registers("val blockedUsers = BlockedUsers()\n    .also(sessionManager::register)"))
        assertFalse(registers("val blockedUsers = BlockedUsers()"))
        assertFalse(registers("// BlockedUsers().also(sessionManager::register)\nval blockedUsers = BlockedUsers()"))
    }
}
