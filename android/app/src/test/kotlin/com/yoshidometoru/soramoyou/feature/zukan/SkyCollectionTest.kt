// ⭐️ 空図鑑の集計（種類・時間帯・季節・表のマス）の単体テスト
package com.yoshidometoru.soramoyou.feature.zukan

import com.yoshidometoru.soramoyou.contract.model.SkyType
import com.yoshidometoru.soramoyou.contract.model.TimeOfDay
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.feature.calendar.TOKYO
import com.yoshidometoru.soramoyou.feature.calendar.at
import com.yoshidometoru.soramoyou.feature.calendar.post
import java.time.ZoneId
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** 期待値は iOS の `SkyCollectionTests`（Soramoyou/SoramoyouTests/SkyCollectionTests.swift）から取る。 */
class SkyCollectionTest {

    private fun aggregate(vararg posts: PostView, zone: ZoneId = TOKYO) =
        SkyCollectionAggregator.aggregate(posts.toList(), zone)

    @Test
    fun `季節は、3から5月が春、6から8月が夏、9から11月が秋、12から2月が冬`() {
        val expected = listOf(
            Season.WINTER, Season.WINTER, Season.SPRING, Season.SPRING, Season.SPRING, Season.SUMMER,
            Season.SUMMER, Season.SUMMER, Season.AUTUMN, Season.AUTUMN, Season.AUTUMN, Season.WINTER,
        )
        assertEquals(expected, (1..12).map { Season.fromMonth(it) })
    }

    @Test
    fun `投稿が無ければ何も集まっていない`() {
        assertEquals(SkyCollection(), aggregate())
    }

    @Test
    fun `わかる軸だけを数え、投稿の数には全部入れる`() {
        val collection = aggregate(
            post("1", capturedAt = at(2026, 7, 15)).copy(skyType = SkyType.SUNSET, timeOfDay = TimeOfDay.EVENING),
            post("2", capturedAt = at(2026, 4, 15)).copy(skyType = SkyType.CLEAR, timeOfDay = TimeOfDay.MORNING),
            post("3"),
        )

        assertEquals(3, collection.totalPosts)
        assertEquals(setOf(SkyType.SUNSET, SkyType.CLEAR), collection.skyTypes)
        assertEquals(setOf(TimeOfDay.EVENING, TimeOfDay.MORNING), collection.timesOfDay)
        assertEquals(setOf(Season.SUMMER, Season.SPRING), collection.seasons)
        assertTrue(collection.isCollected(SkyType.SUNSET, TimeOfDay.EVENING))
        assertFalse(collection.isCollected(SkyType.SUNSET, TimeOfDay.MORNING), "別々の投稿の種類と時間帯を組み合わせない")
    }

    @Test
    fun `同じ空は1つにまとめる`() {
        val collection = aggregate(
            *Array(5) { post("$it", capturedAt = at(2026, 7, 15)).copy(skyType = SkyType.CLEAR, timeOfDay = TimeOfDay.AFTERNOON) },
        )

        assertEquals(5, collection.totalPosts)
        assertEquals(setOf(SkyTimeCell(SkyType.CLEAR, TimeOfDay.AFTERNOON)), collection.skyTimeCells)
    }

    @Test
    fun `種類の無い投稿はマスを埋めないが、季節と時間帯には数える`() {
        val collection = aggregate(post("1", createdAt = at(2026, 10, 1, 8)))

        assertTrue(collection.skyTimeCells.isEmpty())
        assertTrue(collection.skyTypes.isEmpty())
        assertEquals(setOf(TimeOfDay.MORNING), collection.timesOfDay)
        assertEquals(setOf(Season.AUTUMN), collection.seasons)
    }

    @Test
    fun `時間帯は、保存済みの値、撮影日時、投稿日時の順に見る`() {
        val morning = at(2026, 7, 15, 8)
        val afternoon = at(2026, 7, 15, 14)

        assertEquals(setOf(TimeOfDay.NIGHT), aggregate(post("1", afternoon, morning).copy(timeOfDay = TimeOfDay.NIGHT)).timesOfDay)
        assertEquals(setOf(TimeOfDay.MORNING), aggregate(post("1", createdAt = afternoon, capturedAt = morning)).timesOfDay)
        assertEquals(setOf(TimeOfDay.AFTERNOON), aggregate(post("1", createdAt = afternoon)).timesOfDay)
    }

    @Test
    fun `季節は撮影日時を見て、無ければ投稿日時を見る`() {
        val summer = at(2026, 7, 15)
        val winter = at(2026, 1, 15)

        assertEquals(setOf(Season.SUMMER), aggregate(post("1", createdAt = winter, capturedAt = summer)).seasons)
        assertEquals(setOf(Season.WINTER), aggregate(post("1", createdAt = winter)).seasons)
    }

    @Test
    fun `日時がどちらも無い投稿は、季節に数えず、時間帯は保存済みの値があるときだけ数える`() {
        val none = aggregate(post("1").copy(skyType = SkyType.STORM))
        assertTrue(none.seasons.isEmpty() && none.timesOfDay.isEmpty() && none.skyTimeCells.isEmpty())

        val stored = aggregate(post("1").copy(skyType = SkyType.STORM, timeOfDay = TimeOfDay.NIGHT))
        assertTrue(stored.seasons.isEmpty())
        assertTrue(stored.isCollected(SkyType.STORM, TimeOfDay.NIGHT))
    }

    @Test
    fun `季節と時間帯は、渡した時間帯の暦と時で決める`() {
        // UTC の 5/31 16 時＝日本の 6/1 1 時
        val instant = at(2026, 5, 31, 16, zone = ZoneId.of("UTC"))

        val utc = aggregate(post("1", capturedAt = instant), zone = ZoneId.of("UTC"))
        val tokyo = aggregate(post("1", capturedAt = instant))

        assertEquals(Season.SPRING to TimeOfDay.AFTERNOON, utc.seasons.single() to utc.timesOfDay.single())
        assertEquals(Season.SUMMER to TimeOfDay.NIGHT, tokyo.seasons.single() to tokyo.timesOfDay.single())
    }
}
