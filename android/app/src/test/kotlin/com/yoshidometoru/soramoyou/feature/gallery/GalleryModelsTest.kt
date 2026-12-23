// ⭐️ ギャラリーの探索状態・写真の比・列数・色の絞り込み・表示文言の単体テスト。期待値は iOS のテストと式から写した
package com.yoshidometoru.soramoyou.feature.gallery

import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.model.SkyType
import com.yoshidometoru.soramoyou.contract.model.TimeOfDay
import com.yoshidometoru.soramoyou.data.model.AuthorDisplay
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class GalleryModelsTest {

    // ── 並び順の値（GalleryRankingTests.swift:330-340）──

    @Test
    fun `並び順の計測の値とランキングの期間`() {
        assertEquals(RankingPeriod.WEEKLY, GallerySortOrder.WEEKLY_RANKING.rankingPeriod)
        assertEquals(RankingPeriod.MONTHLY, GallerySortOrder.MONTHLY_RANKING.rankingPeriod)
        assertNull(GallerySortOrder.POPULAR.rankingPeriod)
        assertNull(GallerySortOrder.NEWEST.rankingPeriod)
        assertEquals(
            listOf("newest", "popular", "weekly_ranking", "monthly_ranking"),
            GallerySortOrder.entries.map { it.analyticsValue },
        )
    }

    // ── 絞り込み（GalleryViewModelTests.swift:159-262）──

    @Test
    fun `同じ時間帯をもう一度選ぶと解除する`() {
        val selected = GallerySelection().toggledTimeOfDay(TimeOfDay.MORNING)
        assertEquals(TimeOfDay.MORNING, selected.timeOfDay)
        assertTrue(selected.hasActiveFilter)

        val cleared = selected.toggledTimeOfDay(TimeOfDay.MORNING)
        assertNull(cleared.timeOfDay)
        assertTrue(!cleared.hasActiveFilter)
    }

    @Test
    fun `時間帯と空の種類は互いを外さず、同時に選べる`() {
        val both = GallerySelection().toggledTimeOfDay(TimeOfDay.MORNING).toggledSkyType(SkyType.CLEAR)

        assertEquals(TimeOfDay.MORNING, both.timeOfDay)
        assertEquals(SkyType.CLEAR, both.skyType)
    }

    @Test
    fun `絞り込み中は見かけの並び順が新着になるが、選んでいた並び順は残り、解除すると戻る`() {
        val popular = GallerySelection().withSortOrder(GallerySortOrder.POPULAR)
        assertNotNull(popular)

        val filtered = popular.toggledTimeOfDay(TimeOfDay.MORNING)
        assertEquals(GallerySortOrder.NEWEST, filtered.effectiveSortOrder)
        assertEquals(GallerySortOrder.POPULAR, filtered.sortOrder)

        assertEquals(GallerySortOrder.POPULAR, filtered.toggledTimeOfDay(TimeOfDay.MORNING).effectiveSortOrder)
    }

    @Test
    fun `絞り込み中は新着以外の並び順を選べない（null）が、新着は選べる`() {
        val filtered = GallerySelection().toggledSkyType(SkyType.STORM)

        assertNull(filtered.withSortOrder(GallerySortOrder.POPULAR))
        assertNull(filtered.withSortOrder(GallerySortOrder.WEEKLY_RANKING))
        assertNotNull(filtered.withSortOrder(GallerySortOrder.NEWEST))
    }

    @Test
    fun `ランキングを選んだあとに絞り込むと、見かけは新着に戻り、ランキングではなくなる`() {
        val ranking = requireNotNull(GallerySelection().withSortOrder(GallerySortOrder.WEEKLY_RANKING))
        assertTrue(ranking.isRankingMode)
        assertEquals(RankingPeriod.WEEKLY, ranking.rankingPeriod)

        val filtered = ranking.toggledTimeOfDay(TimeOfDay.MORNING)

        assertEquals(GallerySortOrder.NEWEST, filtered.effectiveSortOrder)
        assertTrue(!filtered.isRankingMode)
        assertEquals(GallerySortOrder.WEEKLY_RANKING, filtered.sortOrder)
    }

    // ── 色で探す（GalleryViewModel.swift:262-317 の排他）──

    @Test
    fun `色を選ぶと絞り込みが外れて並び順が新着に戻り、同じ色をもう一度選ぶと解除する`() {
        val before = requireNotNull(GallerySelection().withSortOrder(GallerySortOrder.POPULAR)).copy(timeOfDay = TimeOfDay.NIGHT)

        val colored = before.toggledColor("#0000FF")

        assertEquals("#0000FF", colored.color)
        assertTrue(colored.isColorMode)
        assertNull(colored.timeOfDay)
        assertNull(colored.skyType)
        assertEquals(GallerySortOrder.NEWEST, colored.sortOrder)

        assertNull(colored.toggledColor("#0000FF").color)
    }

    @Test
    fun `別の色を選ぶと色が替わる`() {
        assertEquals("#FF0000", GallerySelection().toggledColor("#0000FF").toggledColor("#FF0000").color)
    }

    @Test
    fun `時間帯・空の種類・並び順を選ぶと色は外れる`() {
        val colored = GallerySelection().toggledColor("#0000FF")

        assertNull(colored.toggledTimeOfDay(TimeOfDay.MORNING).color)
        assertNull(colored.toggledSkyType(SkyType.CLEAR).color)
        assertNull(colored.withSortOrder(GallerySortOrder.POPULAR)?.color)
    }

    // ── 空の文言の種類（GalleryView.swift:43-65）──

    @Test
    fun `空の文言は、ランキング、絞り込みか色、ふつう、の順で決める`() {
        val ranking = requireNotNull(GallerySelection().withSortOrder(GallerySortOrder.MONTHLY_RANKING))

        assertEquals(GalleryEmptyKind.RANKING, galleryEmptyKindOf(ranking))
        assertEquals(GalleryEmptyKind.FILTERED, galleryEmptyKindOf(GallerySelection().toggledTimeOfDay(TimeOfDay.EVENING)))
        assertEquals(GalleryEmptyKind.FILTERED, galleryEmptyKindOf(GallerySelection().toggledColor("#FFA500")))
        assertEquals(GalleryEmptyKind.PLAIN, galleryEmptyKindOf(GallerySelection()))
        // ランキングを選んでから絞り込むと、見かけは新着なのでランキングの文言にはならない
        assertEquals(GalleryEmptyKind.FILTERED, galleryEmptyKindOf(ranking.toggledSkyType(SkyType.SUNSET)))
    }

    // ── 写真の比（GalleryView.swift:454-461）──

    @Test
    fun `写真の比は幅÷高さで、0_6から1_7に丸める`() {
        assertEquals(1024f / 768f, thumbnailAspectRatio(galleryPost("a", width = 1024, height = 768)), 1e-6f)
        // 極端なパノラマ（幅 ÷ 高さが 1.7 を超える）と縦長（0.6 を下回る）
        assertEquals(1.7f, thumbnailAspectRatio(galleryPost("b", width = 4000, height = 1000)))
        assertEquals(0.6f, thumbnailAspectRatio(galleryPost("c", width = 1000, height = 4000)))
    }

    @Test
    fun `寸法が欠けている・0・負の投稿は正方形`() {
        assertEquals(1f, thumbnailAspectRatio(galleryPost("a", width = null, height = 768)))
        assertEquals(1f, thumbnailAspectRatio(galleryPost("b", width = 1024, height = null)))
        assertEquals(1f, thumbnailAspectRatio(galleryPost("c", width = 0, height = 768)))
        assertEquals(1f, thumbnailAspectRatio(galleryPost("d", width = 1024, height = 0)))
        assertEquals(1f, thumbnailAspectRatio(galleryPost("e", width = -5, height = 768)))
        assertEquals(1f, thumbnailAspectRatio(galleryPost("f", width = 1024, height = -1)))
    }

    @Test
    fun `極端に大きい寸法でも落ちず、範囲に収まる`() {
        val huge = thumbnailAspectRatio(galleryPost("a", width = Long.MAX_VALUE, height = 1))
        val tiny = thumbnailAspectRatio(galleryPost("b", width = 1, height = Long.MAX_VALUE))

        assertEquals(1.7f, huge)
        assertEquals(0.6f, tiny)
    }

    // ── 列数（GalleryView.swift:23-31 の決め方）──

    @Test
    fun `列数は、縦が狭ければ4、横が広ければ5、それ以外は3`() {
        assertEquals(3, galleryColumnCount(widthDp = 411, heightDp = 891))
        assertEquals(4, galleryColumnCount(widthDp = 891, heightDp = 411))
        assertEquals(5, galleryColumnCount(widthDp = 800, heightDp = 1280))
        assertEquals(3, galleryColumnCount(widthDp = 599, heightDp = 480))
        assertEquals(5, galleryColumnCount(widthDp = 600, heightDp = 480))
        assertEquals(4, galleryColumnCount(widthDp = 1000, heightDp = 479))
    }

    // ── 重複を除く ──

    @Test
    fun `足すときに同じ投稿IDは足さず、入る側の重複も1件にする`() {
        val existing = listOf(galleryPost("A"), galleryPost("B"))
        val incoming = listOf(galleryPost("B"), galleryPost("C"), galleryPost("C"))

        assertEquals(listOf("A", "B", "C"), mergeDistinctPosts(existing, incoming).map { it.postId.value })
        assertEquals(listOf("A", "B"), distinctPosts(listOf(galleryPost("A"), galleryPost("B"), galleryPost("A"))).map { it.postId.value })
    }

    @Test
    fun `項目の鍵は投稿IDに印を付け、固定の項目と重ならない`() {
        val key = galleryPostKey(com.yoshidometoru.soramoyou.contract.PostId("footer"))

        assertEquals("post:footer", key)
        assertTrue(key != "footer" && key != "header" && key != "caption")
    }

    // ── 色の絞り込み（ColorMatchingTests.swift）──

    @Test
    fun `16進の色をRGBに直す`() {
        // :17-48
        assertEquals(Triple(1.0, 0.0, 0.0), ColorMatching.hexToRgb("#FF0000"))
        assertEquals(Triple(0.0, 1.0, 0.0), ColorMatching.hexToRgb("00FF00"))
        assertEquals(Triple(0.0, 0.0, 1.0), ColorMatching.hexToRgb("#0000FF"))
        // :68-76 前後の空白を除く
        assertEquals(Triple(1.0, 0.0, 0.0), ColorMatching.hexToRgb("  #FF0000  "))
    }

    @Test
    fun `読めない色はnull`() {
        assertNull(ColorMatching.hexToRgb("#FFF")) // :50
        assertNull(ColorMatching.hexToRgb("")) // :56
        assertNull(ColorMatching.hexToRgb("#GGGGGG")) // :62
        assertNull(ColorMatching.hexToRgb("#FF00000")) // 7 桁
    }

    @Test
    fun `色の距離`() {
        val red = Triple(1.0, 0.0, 0.0)
        val green = Triple(0.0, 1.0, 0.0)
        // :79-107
        assertEquals(0.0, ColorMatching.distance(red, red), 0.001)
        assertEquals(Math.sqrt(2.0), ColorMatching.distance(red, green), 0.001)
        assertEquals(Math.sqrt(3.0), ColorMatching.distance(Triple(0.0, 0.0, 0.0), Triple(1.0, 1.0, 1.0)), 0.001)
    }

    @Test
    fun `色の絞り込みは、近い色の投稿だけを残し、色の無い投稿は除く`() {
        val red = galleryPost("red", skyColors = listOf("#FF0000"))
        val blue = galleryPost("blue", skyColors = listOf("#0000FF"))
        val none = galleryPost("none", skyColors = null)
        val multi = galleryPost("multi", skyColors = listOf("#0000FF", "#FF0000"))

        // :111-127
        assertEquals(listOf("red", "multi"), ColorMatching.filterPostsByDistance(listOf(red, blue, none, multi), "#FF0000", 0.5).map { it.postId.value })
        // :129-142 しきい値が大きければ、色のある投稿は全部
        assertEquals(listOf("red", "blue"), ColorMatching.filterPostsByDistance(listOf(red, blue), "#FF0000", 2.0).map { it.postId.value })
        // :159-170 読めない色なら、絞らずにそのまま
        assertEquals(listOf("red"), ColorMatching.filterPostsByDistance(listOf(red), "invalid", 0.5).map { it.postId.value })
        assertEquals(0.3, ColorMatching.GALLERY_THRESHOLD, 0.0)
    }

    // ── 表示文言（RankingDisplayTextTests.swift）──

    @Test
    fun `投稿者名は、未取得・空・空白だけなら「ユーザー」で、前後の空白は除く`() {
        // :14-25
        assertEquals("ユーザー", rankingAuthorName(null))
        assertEquals("ユーザー", rankingAuthorName(AuthorDisplay.Fallback(null)))
        assertEquals("ユーザー", rankingAuthorName(AuthorDisplay.Named("  \n", null)))
        assertEquals("そら", rankingAuthorName(AuthorDisplay.Named(" そら ", null)))
    }

    @Test
    fun `副題は、場所の最初の1つ、なければキャプション`() {
        // :27-41
        assertEquals("みなとみらい", rankingSubtitle(listOf("みなとみらい", "横浜市", "神奈川県"), "夕焼け"))
        assertEquals("横浜市", rankingSubtitle(listOf(null, "横浜市", "神奈川県"), "夕焼け"))
        assertEquals("神奈川県", rankingSubtitle(listOf(null, null, "神奈川県"), "夕焼け"))
        // :43-49 空白だけの場所は無いものとして、キャプションへ
        assertEquals("朝の雲", rankingSubtitle(listOf("", "  "), "朝の雲"))
    }

    @Test
    fun `副題のキャプションは、改行と空行を空白1つでつなぐ`() {
        // :51-57
        assertEquals("きれいな空 #空 #雲", rankingSubtitle(emptyList(), "きれいな空\n\n#空 #雲"))
    }

    @Test
    fun `副題は、何も無ければnull`() {
        // :59-64
        assertNull(rankingSubtitle(emptyList(), null))
        assertNull(rankingSubtitle(emptyList(), " \n "))
    }

    // ── 作った投稿の差し込み（iOS に対応物は無い。iOS は画面が出るたびに先頭から読み直す）──

    private fun insertedIds(existing: List<String>, fresh: List<String>, created: String, atHead: Boolean = false): List<String> =
        insertCreatedPost(existing.map { galleryPost(it) }, fresh.map { galleryPost(it) }, PostId(created), atHead).map { it.postId.value }

    @Test
    fun `作った投稿は、読み直したページで前にある投稿の直後に入れ、前に無ければ先頭に入れる。ほかの新しい投稿は足さない`() {
        // 新着：先頭
        assertEquals(listOf("new", "a", "b"), insertedIds(listOf("a", "b"), listOf("new", "a", "b"), "new"))
        // 前にあるのが一覧に無い投稿だけでも、先頭。その投稿は足さない
        assertEquals(listOf("new", "a", "b"), insertedIds(listOf("a", "b"), listOf("other", "new", "a", "b"), "new"))
        // 人気順：いいねの多い投稿の後ろ
        assertEquals(listOf("a", "b", "new", "c"), insertedIds(listOf("a", "b", "c"), listOf("a", "b", "other", "new", "c"), "new"))
    }

    @Test
    fun `作った投稿は、先頭の指定があれば必ず先頭に入れる`() {
        assertEquals(listOf("new", "b", "a"), insertedIds(listOf("b", "a"), listOf("a", "new", "b"), "new", atHead = true))
    }

    @Test
    fun `作った投稿が、もう一覧にあるか、読み直したページに無ければ、一覧を変えない`() {
        assertEquals(listOf("a", "new"), insertedIds(listOf("a", "new"), listOf("new", "a"), "new"))
        assertEquals(listOf("a", "b"), insertedIds(listOf("a", "b"), listOf("other", "a", "b"), "new"))
    }

    @Test
    fun `メダルは順位で決める`() {
        // :66-72
        assertEquals(RankMedal.GOLD, RankMedal.of(1))
        assertEquals(RankMedal.SILVER, RankMedal.of(2))
        assertEquals(RankMedal.BRONZE, RankMedal.of(3))
        assertNull(RankMedal.of(4))
        assertNull(RankMedal.of(0))
    }
}
