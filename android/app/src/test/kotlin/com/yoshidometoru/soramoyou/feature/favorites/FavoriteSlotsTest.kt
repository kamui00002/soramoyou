// ⭐️ 🔖 の見た目・段階・置き場所の単体テスト（android-favorites 要件 2.1・2.2・7.6・8.4・8.5）
package com.yoshidometoru.soramoyou.feature.favorites

import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.WriteCapability
import com.yoshidometoru.soramoyou.feature.FakeWriteGate
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull

class FavoriteSlotsTest {

    @Test
    fun `保存済みは塗りつぶしと「外す」、未保存は輪郭と「追加」にする`() {
        assertEquals(FavoriteButtonLook(BookmarkFilled, R.string.favorites_action_remove), favoriteButtonLookOf(isSaved = true))
        assertEquals(FavoriteButtonLook(BookmarkOutlined, R.string.favorites_action_add), favoriteButtonLookOf(isSaved = false))
        assertFalse(BookmarkFilled == BookmarkOutlined, "色だけでなく形も違う")
    }

    @Test
    fun `お気に入りが無効なビルドでは null を返し、何も作らない`() {
        var created = false
        val others = WriteCapability.entries.toSet() - WriteCapability.FAVORITE
        assertNull(
            ifFavoritesEnabled(FakeWriteGate(others)) {
                created = true
                "🔖"
            },
        )
        assertFalse(created)
        assertEquals("🔖", ifFavoritesEnabled(FakeWriteGate(setOf(WriteCapability.FAVORITE))) { "🔖" })
    }

    @Test
    fun `プロフィールの入口は、お気に入りが無効なビルドでは出さない`() {
        assertNull(favoritesEntryOf(FakeWriteGate(WriteCapability.entries.toSet() - WriteCapability.FAVORITE), onOpen = {}))
        assertNotNull(favoritesEntryOf(FakeWriteGate(setOf(WriteCapability.FAVORITE)), onOpen = {}))
    }

    @Test
    fun `しおりを渡すのは、ホームとタグ詳細と投稿の詳細の3か所だけ`() {
        val feature = File("src/main/kotlin/com/yoshidometoru/soramoyou/feature")
        val calls = feature.walkTopDown().filter { it.extension == "kt" && it.name != "FavoriteSlots.kt" }.flatMap { file ->
            Regex("""favoriteBookmark\(container, FavoriteSource\.(\w+)\)""").findAll(file.readText()).map { file.name to it.groupValues[1] }
        }
        assertEquals(
            setOf("SoramoyouApp.kt" to "HOME_CARD", "SoramoyouApp.kt" to "POST_DETAIL", "SearchNavGraph.kt" to "TAG_DETAIL"),
            calls.toSet(),
        )
        assertEquals(3, calls.count())
    }
}
