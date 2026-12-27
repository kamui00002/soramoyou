// ⭐️ 空図鑑のバッジの並び・文言・条件・進み具合の単体テスト
package com.yoshidometoru.soramoyou.feature.zukan

import com.yoshidometoru.soramoyou.contract.model.SkyType
import com.yoshidometoru.soramoyou.contract.model.TimeOfDay
import com.yoshidometoru.soramoyou.ui.UiTextSources
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/** 並びと文言は iOS の Models/SkyBadge.swift のソースと、条件は SkyCollectionTests.swift の期待値と突き合わせる。 */
class SkyBadgeTest {

    @Test
    fun `バッジの並びと名前と説明は、iOSから全国の空を除いたものと同じ`() {
        val ios = Regex("""id: "(\w+)",\s*title: "(.+?)",\s*description: "(.+?)",""")
            .findAll(UiTextSources.iosSource("Models/SkyBadge.swift")).map { it.groupValues.drop(1) }.toList()
        assertEquals(11, ios.size, "iOS の 11 個を読めていない")
        assertEquals(1, ios.count { it[0] == "all_47" })

        // R の値は JVM の試験では名前に戻せないので、strings.xml の名前の決まり（zukan_badge_<id>）と、R の同じ名前の項目の値で確かめる
        val strings = UiTextSources.readStrings()
        val android = SkyBadge.entries.map { listOf(it.id, strings["zukan_badge_${it.id}"], strings["zukan_badge_${it.id}_description"]) }
        assertEquals<List<List<String?>>>(ios.filter { it[0] != "all_47" }, android)
        SkyBadge.entries.forEach { badge ->
            assertEquals(resourceId("zukan_badge_${badge.id}"), badge.titleRes, badge.id)
            assertEquals(resourceId("zukan_badge_${badge.id}_description"), badge.descriptionRes, badge.id)
        }
    }

    private fun resourceId(name: String): Int =
        assertNotNull(com.yoshidometoru.soramoyou.R.string::class.java.getField(name)).getInt(null)

    @Test
    fun `何も集めていなければ、どのバッジも達成していない`() {
        assertEquals(emptyList(), SkyBadge.entries.filter { it.isUnlocked(SkyCollection()) })
    }

    @Test
    fun `条件にちょうど届いたら達成し、1つ足りなければ達成しない`() {
        val allTypes = SkyType.entries.toSet()
        val table: Map<SkyBadge, Pair<SkyCollection, SkyCollection>> = mapOf(
            SkyBadge.FIRST_SKY to (SkyCollection() to SkyCollection(totalPosts = 1)),
            SkyBadge.COLLECTOR_10 to (SkyCollection(totalPosts = 9) to SkyCollection(totalPosts = 10)),
            SkyBadge.ALL_SKY_TYPES to (SkyCollection(skyTypes = allTypes - SkyType.STORM) to SkyCollection(skyTypes = allTypes)),
            SkyBadge.ALL_TIMES to
                (SkyCollection(timesOfDay = TimeOfDay.entries.toSet() - TimeOfDay.NIGHT) to SkyCollection(timesOfDay = TimeOfDay.entries.toSet())),
            SkyBadge.ALL_SEASONS to
                (SkyCollection(seasons = Season.entries.toSet() - Season.WINTER) to SkyCollection(seasons = Season.entries.toSet())),
            SkyBadge.SUNSET_HUNTER to (SkyCollection(skyTypes = allTypes - SkyType.SUNSET) to SkyCollection(skyTypes = setOf(SkyType.SUNSET))),
            SkyBadge.SUNRISE_HUNTER to (SkyCollection(skyTypes = allTypes - SkyType.SUNRISE) to SkyCollection(skyTypes = setOf(SkyType.SUNRISE))),
            SkyBadge.STREAK_3 to (SkyCollection(longestStreak = 2) to SkyCollection(longestStreak = 3)),
            SkyBadge.STREAK_7 to (SkyCollection(longestStreak = 6) to SkyCollection(longestStreak = 7)),
            SkyBadge.STREAK_30 to (SkyCollection(longestStreak = 29) to SkyCollection(longestStreak = 30)),
        )
        assertEquals(SkyBadge.entries.toSet(), table.keys)
        table.forEach { (badge, cases) ->
            assertFalse(badge.isUnlocked(cases.first), "${badge.id} が足りないのに達成した")
            assertTrue(badge.isUnlocked(cases.second), "${badge.id} が届いたのに達成していない")
        }
    }

    @Test
    fun `進み具合は、必要な数を超えない`() {
        assertEquals(BadgeProgress(10, 10), SkyBadge.COLLECTOR_10.progress(SkyCollection(totalPosts = 40)))
        assertEquals(BadgeProgress(7, 30), SkyBadge.STREAK_30.progress(SkyCollection(longestStreak = 7)))
        assertEquals(BadgeProgress(2, 5), SkyBadge.ALL_SKY_TYPES.progress(SkyCollection(skyTypes = setOf(SkyType.CLEAR, SkyType.SUNSET))))
    }

    @Test
    fun `画面に進み具合を出すのは、まだ達成していなくて2つ以上集めるバッジだけ`() {
        val collection = SkyCollection(totalPosts = 4, longestStreak = 3)

        assertEquals(BadgeProgress(4, 10), SkyBadge.COLLECTOR_10.visibleProgress(collection))
        assertEquals(null, SkyBadge.STREAK_3.visibleProgress(collection), "達成済み")
        assertEquals(null, SkyBadge.SUNSET_HUNTER.visibleProgress(collection), "1 つ集めるだけ")
    }
}
