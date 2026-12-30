// ⭐️ お気に入りの一覧の、見せる空・件数・画面の出し分けの単体テスト（android-favorites 要件 3・4・5）
package com.yoshidometoru.soramoyou.feature.favorites

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.repository.KnownFavorite
import com.yoshidometoru.soramoyou.feature.feed.post
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class FavoritesListStateTest {

    private val a = post("a", author = "alice")
    private val b = post("b", author = "bob")
    private val c = post("c", author = "alice")
    private val ended = Resume(emptyList(), cursor = null, reachedEnd = true)
    private val loaded = Loaded(listOf(a, b, c), emptyMap(), hasBroken = false, ended)

    private fun filter(
        saved: Map<String, Boolean> = emptyMap(),
        blocked: Set<String> = emptySet(),
        deleted: Set<String> = emptySet(),
    ) = FavoritesFilter(
        known = saved.entries.associate { PostId(it.key) to KnownFavorite(it.value, revision = 1) },
        blocked = blocked.mapTo(mutableSetOf(), ::Uid),
        deleted = deleted.mapTo(mutableSetOf(), ::PostId),
    )

    private fun shown(loaded: Loaded, filter: FavoritesFilter) = FavoritesUiState().withList(loaded, filter)

    private fun FavoritesUiState.ids() = visible.map { it.postId.value }

    // ── 見せる空（要件 3.18・3.19・4.12・5.1）──

    @Test
    fun `外した空・ブロックした人の空・消した空だけを除き、戻れば元の位置に出る`() {
        // 保存の状態が分からない投稿と、保存済みの投稿は見せる
        assertEquals(listOf("a", "b", "c"), shown(loaded, filter(saved = mapOf("a" to true))).ids())
        assertEquals(listOf("a", "c"), shown(loaded, filter(saved = mapOf("b" to false))).ids())
        assertEquals(listOf("a", "b", "c"), shown(loaded, filter(saved = mapOf("b" to true))).ids())
        assertEquals(listOf("b"), shown(loaded, filter(blocked = setOf("alice"))).ids())
        assertEquals(listOf("a", "b"), shown(loaded, filter(deleted = setOf("c"))).ids())
        assertEquals(
            emptyList(),
            shown(loaded, filter(saved = mapOf("b" to false), blocked = setOf("alice"), deleted = setOf("b"))).ids(),
        )
    }

    // ── 件数（要件 4.6・5.8）──

    @Test
    fun `件数には、投稿者が分からない投稿と自分が消した投稿を入れ、分かるブロックした人の投稿と外した投稿を入れない`() {
        val withUnavailable = loaded.copy(
            unavailable = mapOf(PostId("x") to null, PostId("y") to Uid("carol"), PostId("z") to Uid("dave")),
        )
        assertEquals(3, shown(withUnavailable, filter()).unavailableCount)
        assertEquals(2, shown(withUnavailable, filter(blocked = setOf("dave"))).unavailableCount)
        assertEquals(2, shown(withUnavailable, filter(saved = mapOf("x" to false))).unavailableCount)
        assertEquals(4, shown(withUnavailable, filter(deleted = setOf("a"))).unavailableCount)
        assertEquals(3, shown(withUnavailable, filter(deleted = setOf("a"), blocked = setOf("alice"))).unavailableCount)
        assertEquals(3, shown(withUnavailable, filter(deleted = setOf("a"), saved = mapOf("a" to false))).unavailableCount)
    }

    @Test
    fun `同じ投稿は、読めた分と表示できない分の両方にあっても1件と数える`() {
        val both = loaded.copy(unavailable = mapOf(a.postId to null))
        assertEquals(1, shown(both, filter(deleted = setOf("a"))).unavailableCount)
    }

    @Test
    fun `ブロックした人の空か飛ばした文書が残っていれば印を立て、それも外していれば立てない`() {
        val unavailable = loaded.copy(entries = emptyList(), unavailable = mapOf(PostId("x") to Uid("dave"), PostId("y") to null))
        assertFalse(shown(loaded, filter()).hasHiddenOrBroken)
        assertTrue(shown(loaded.copy(hasBroken = true), filter()).hasHiddenOrBroken)
        assertTrue(shown(loaded, filter(blocked = setOf("bob"))).hasHiddenOrBroken)
        assertFalse(shown(loaded, filter(blocked = setOf("bob"), saved = mapOf("b" to false))).hasHiddenOrBroken)
        assertTrue(shown(unavailable, filter(blocked = setOf("dave"))).hasHiddenOrBroken)
        assertFalse(shown(unavailable, filter(blocked = setOf("dave"), saved = mapOf("x" to false))).hasHiddenOrBroken)
        assertFalse(shown(unavailable, filter()).hasHiddenOrBroken)
    }

    @Test
    fun `見える空があれば全面の失敗を消し、無ければ残す`() {
        val failed = FavoritesUiState(error = AppError.Network, failedWhileOffline = true)
        assertNull(failed.withList(loaded, filter()).error)
        assertFalse(failed.withList(loaded, filter()).failedWhileOffline)

        val none = failed.withList(loaded.copy(entries = emptyList()), filter())
        assertEquals(AppError.Network, none.error)
        assertTrue(none.failedWhileOffline)
    }

    // ── 画面の表（要件 3.11・3.12・3.15・3.21・3.23・4.3・4.4・5.9・8.3）──

    @Test
    fun `画面の表のとおりに、上の行を優先して出す`() {
        // 全部の条件に当たる状態から、上の行の条件を 1 つずつ外していく。どの段でも、残りの一番上が出る
        var state = FavoritesUiState(
            visible = listOf(a),
            unavailableCount = 2,
            hasHiddenOrBroken = true,
            hasMore = true,
            moreError = AppError.Network,
            stalled = true,
            isRefreshing = true,
            error = AppError.PermissionDenied,
            failedWhileOffline = true,
        )
        val steps: List<Pair<FavoritesContent, (FavoritesUiState) -> FavoritesUiState>> = listOf(
            FavoritesContent.GRID to { it.copy(visible = emptyList()) },
            FavoritesContent.LOADING to { it.copy(isRefreshing = false) },
            FavoritesContent.OFFLINE to { it.copy(failedWhileOffline = false) },
            FavoritesContent.ERROR to { it.copy(error = null) },
            FavoritesContent.NONE_MORE_FAILED to { it.copy(moreError = null) },
            FavoritesContent.NONE_HAS_MORE to { it.copy(hasMore = false) },
            FavoritesContent.NONE_UNAVAILABLE to { it.copy(unavailableCount = 0) },
            FavoritesContent.NONE_HIDDEN to { it.copy(hasHiddenOrBroken = false) },
        )
        for ((expected, removeCondition) in steps) {
            assertEquals(expected, favoritesContentOf(state))
            state = removeCondition(state)
        }
        assertEquals(FavoritesContent.EMPTY, favoritesContentOf(state))
        assertEquals(FavoritesContent.LOADING, favoritesContentOf(state.copy(isLoadingMore = true)))
    }

    @Test
    fun `見える空を全部外しても、壊れた文書が残っていれば0件とは言わない`() {
        val removed = filter(saved = mapOf("a" to false, "b" to false, "c" to false))
        assertEquals(FavoritesContent.EMPTY, favoritesContentOf(shown(loaded, removed)))
        assertEquals(FavoritesContent.NONE_HIDDEN, favoritesContentOf(shown(loaded.copy(hasBroken = true), removed)))
    }

    // ── 続きを読むか（要件 3.6・3.10・3.17・3.24・4.8）──

    private val more = FavoritesUiState(visible = List(30) { post("p$it") }, hasMore = true)

    @Test
    fun `末尾から9件目が見えたら続きを読み、10件目までなら読まない`() {
        // 30 件と末尾の表示で 31 項目。末尾から 9 件目の空は位置 21
        assertTrue(shouldLoadMoreAtEnd(more, lastVisibleIndex = 21, totalItemsCount = 31))
        assertFalse(shouldLoadMoreAtEnd(more, lastVisibleIndex = 20, totalItemsCount = 31))
        // 先頭に見せる設定の文の 1 項目が増えても、数えるのは末尾から
        assertTrue(shouldLoadMoreAtEnd(more, lastVisibleIndex = 22, totalItemsCount = 32))
        assertFalse(shouldLoadMoreAtEnd(more, lastVisibleIndex = 21, totalItemsCount = 32))
        assertFalse(shouldLoadMoreAtEnd(more, lastVisibleIndex = -1, totalItemsCount = 0), "まだ測っていない")
    }

    /** 押されていないのに読んではいけない状態。 */
    private val stopped = listOf<(FavoritesUiState) -> FavoritesUiState>(
        { it.copy(hasMore = false) },
        { it.copy(moreError = AppError.Network) },
        { it.copy(error = AppError.Network) },
        { it.copy(isRefreshing = true) },
        { it.copy(isLoadingMore = true) },
    )

    @Test
    fun `末尾が見えていても、続きなし・失敗の後・読み込み中・続きを読み込むの表示中は読まない`() {
        for (change in stopped + { state: FavoritesUiState -> state.copy(stalled = true) }) {
            val state = change(more)
            assertFalse(shouldLoadMoreAtEnd(state, lastVisibleIndex = 30, totalItemsCount = 31), "$state")
        }
    }

    @Test
    fun `見える空が無くなったときだけ続きを読み、続きを読み込むの表示中でも読む`() {
        val emptied = more.copy(visible = emptyList())
        assertTrue(shouldLoadMoreAfterEmptied(hadVisible = true, emptied))
        assertTrue(shouldLoadMoreAfterEmptied(hadVisible = true, emptied.copy(stalled = true)))
        assertFalse(shouldLoadMoreAfterEmptied(hadVisible = false, emptied), "前から 0 件")
        assertFalse(shouldLoadMoreAfterEmptied(hadVisible = true, more), "まだ見える空がある")
        for (change in stopped) assertFalse(shouldLoadMoreAfterEmptied(hadVisible = true, change(emptied)))
    }
}
