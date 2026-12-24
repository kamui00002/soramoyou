// ⭐️ 下のタブと、組2 の画面（ギャラリー・検索・今日のおすすめ・空カレンダー）と空図鑑の文言を iOS 版と 1 文字も違えないことの単体テスト（組1）
package com.yoshidometoru.soramoyou.feature

import androidx.compose.ui.graphics.Color
import com.yoshidometoru.soramoyou.ui.UiTextSources
import com.yoshidometoru.soramoyou.ui.theme.SkyColorPresets
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * 期待値はテストに直書きせず strings.xml から取り、iOS のソースの書き方の中にそのまま現れることを確かめる（SessionScreensStringsTest と同じ考え方）。
 * 値を差し込む文言は、差し込みの印を iOS の書き方（`\(…)`）に替えてから比べる。
 */
class TabFeatureStringsTest {

    private val strings = UiTextSources.readStrings()

    /**
     * 文言 1 つの突き合わせ。[pattern] は文言を `%s` に置いた iOS の書き方、[args] は 1 番目から順に差し込む iOS の `\(…)` の中身
     * （`!` で始まるものは `\(…)` で包まない。日付の書式の文字）。
     */
    private class Form(val name: String, val pattern: String, vararg val args: String)

    /** iOS のファイル → そのファイルにある文言。 */
    private val expectations: Map<String, List<Form>> = mapOf(
        "Views/MainTabView.swift" to listOf(
            Form("gallery_title", """case .gallery: return "%s""""),
            Form("search_title", """case .search: return "%s""""),
        ),
        "Views/Components/GalleryExploreHeader.swift" to listOf(
            Form("gallery_sort_newest", """sortChip(title: "%s", order: .newest)"""),
            Form("gallery_sort_popular", """sortChip(title: "%s", order: .popular)"""),
            Form("gallery_shuffle", """accessibilityLabel: "%s""""),
            Form("gallery_layout_toggle", """accessibilityLabel: "%s""""),
        ),
        "Services/RankingAggregator.swift" to listOf(
            Form("gallery_sort_weekly", """case .weekly: return "%s""""),
            Form("gallery_sort_monthly", """case .monthly: return "%s""""),
            Form("gallery_ranking_window_weekly", """case .weekly: return "%s""""),
            Form("gallery_ranking_window_monthly", """case .monthly: return "%s""""),
        ),
        "Views/GalleryView.swift" to listOf(
            Form("gallery_empty_title", """title: "%s""""),
            Form("gallery_empty_message", """description: "%s""""),
            Form("gallery_filtered_empty_title", """title: "%s""""),
            Form("gallery_filtered_empty_message", """description: "%s""""),
            Form("gallery_ranking_empty_title", """title: "%s"""", "period.windowDescription"),
            Form("gallery_ranking_empty_message", """description: "%s""""),
            Form("gallery_ranking_caption", """Text("%s")""", "period.windowDescription"),
            Form("gallery_ranking_limit", """ ? "%s" : """, "RankingService.rankingLimit"),
        ),
        "Views/Components/RankingListView.swift" to listOf(
            Form("gallery_ranking_description", """"%s"""", "entry.rank", "authorName(author)", "entry.likeCount"),
        ),
        "Views/SearchView.swift" to listOf(
            Form("search_hashtag_label", """Text("%s")"""),
            Form("search_hashtag_hint", """TextField("%s", text:"""),
            Form("search_color_label", """Text("%s")"""),
            Form("search_color_selected", """Text("%s")""", "selectedColor"),
            Form("search_color_clear", """Button("%s") {"""),
            Form("search_time_of_day_label", """Text("%s")"""),
            Form("search_sky_type_label", """Text("%s")"""),
            Form("search_action", """ : "%s")"""),
            Form("search_searching", """Text(viewModel.isLoading ? "%s" : """),
            Form("search_clear", """Text("%s")"""),
            Form("search_prompt", """Text("%s")"""),
        ),
        "Views/Components/EmptyStateView.swift" to listOf(
            Form("search_empty_title", """case .searchResults: "%s""""),
            Form("search_empty_message", """case .searchResults: "%s""""),
            Form("search_empty_action", """case .searchResults: "%s""""),
        ),
        "Views/TagDetailView.swift" to listOf(
            Form("tag_detail_title", """.navigationTitle("%s")""", "tag"),
            Form("tag_detail_empty", """Text("%s")""", "tag"),
        ),
        "Views/DailyPickCardView.swift" to listOf(
            Form("daily_pick_title", """titleLabel("%s")"""),
            Form("daily_pick_action", """Text("%s")"""),
            Form("daily_pick_hint", """.accessibilityHint("%s")"""),
        ),
        "Views/ProfileView.swift" to listOf(
            Form("calendar_open", """Text("%s")"""),
            Form("zukan_open", """Text("%s")"""),
        ),
        "Views/SkyCalendarDiaryView.swift" to listOf(
            Form("calendar_title", """guard isOtherUser else { return "%s" }"""),
            Form("calendar_intro_title", """Text("%s")"""),
            Form("calendar_intro_message", """return "%s""""),
            Form("calendar_month_empty_title", """Text("%s")"""),
            Form("calendar_month_empty_message", """Text("%s")"""),
            Form("calendar_no_caption", """Text("%s")"""),
            Form("calendar_post_images", """ ? "%s" : """, "post.images.count"),
            Form("calendar_day_title", """"%s"""", "day.year", "day.month", "day.day"),
            Form("calendar_cell_day", """.accessibilityLabel("%s\(""", "day"),
            Form("calendar_cell_today", """today ? "%s" : """),
            Form("calendar_cell_posts", """ : "%s")""", "postsForDay.count"),
        ),
        "Views/MonthCalendarGridView.swift" to listOf(
            Form("calendar_month_title", """formatter.dateFormat = "%s"""", "!yyyy", "!M"),
            Form("calendar_previous_month", """.accessibilityLabel("%s")"""),
            Form("calendar_next_month", """.accessibilityLabel("%s")"""),
        ),
        "Views/Components/SkyStreakChipView.swift" to listOf(
            Form("streak_days", """Text("%s")""", "streak.currentStreak"),
            Form("streak_not_yet_today", """Text("%s")"""),
            Form("streak_description", """.accessibilityLabel("%s")""", "streak.currentStreak"),
        ),
        "Views/SkyZukanView.swift" to listOf(
            Form("zukan_title", """.navigationTitle("%s")"""),
            Form("zukan_intro_title", """Text("%s")"""),
            Form("zukan_empty_title", """Text("%s")"""),
            Form("zukan_total", """Text("%s")""", "viewModel.state.totalPosts"),
            Form("zukan_progress", """Text("%s")""", "current", "total"),
            Form("zukan_stat_sky_types", """summaryStat(title: "%s", current:"""),
            Form("zukan_stat_times", """summaryStat(title: "%s", current:"""),
            Form("zukan_stat_seasons", """summaryStat(title: "%s", current:"""),
            Form("zukan_streak_none_title", """return "%s""""),
            Form("zukan_streak_none_message", """return "%s""""),
            Form("zukan_streak_posted_today", """? "%s""""),
            Form("zukan_streak_not_yet_today", """: "%s""""),
            Form("zukan_streak_longest", """Text("%s")"""),
            Form("zukan_matrix_title", """Text("%s")"""),
            Form("zukan_matrix_legend", """Text("%s")"""),
            Form("zukan_badges_title", """Text("%s")"""),
            Form("zukan_badges_message", """Text("%s")"""),
        ),
        "Views/SkyStreakCalendarView.swift" to listOf(
            Form("calendar_cell_day", """.accessibilityLabel("%s\(""", "day"),
            Form("calendar_cell_today", """today ? "%s" : """),
            Form("zukan_day_posted", """posted ? "%s" : """),
        ),
        "Views/OnThisDayCardView.swift" to listOf(
            Form("on_this_day_title", """Label("%s", systemImage:""", "memory.yearsAgo"),
            Form("on_this_day_more", """Text("%s")""", "viewModel.memories.count - 1"),
            Form("on_this_day_description", """.accessibilityLabel("%s")""", "memory.yearsAgo"),
        ),
    )

    /** [form] の文言を、iOS のソースに現れるはずの文字にする。 */
    private fun iosTextOf(form: Form): String {
        val value = assertNotNull(strings[form.name], "strings.xml に ${form.name} が無い")
        val text = form.args.foldIndexed(value) { i, filled, arg ->
            val slot = assertNotNull(
                Regex("%${i + 1}[$][ds]").findAll(filled).singleOrNull(),
                "${form.name} の ${i + 1} 番目の差し込みが 1 か所ではない",
            )
            filled.replaceRange(slot.range, if (arg.startsWith("!")) arg.drop(1) else "\\($arg)")
        }
        assertTrue(!Regex("%[0-9]").containsMatchIn(text), "${form.name} に、iOS の書き方へ替えていない差し込みが残っている: $text")
        return form.pattern.replace("%s", text)
    }

    @Test
    fun `タブと組2の画面の文言は、iOSの同じ場面の文言と一致する`() {
        // ずれた文言を 1 つで止めずに全て集める
        val missing = expectations.flatMap { (path, forms) ->
            val ios = UiTextSources.withoutCaseReturns(UiTextSources.iosSource(path))
            forms.filter { UiTextSources.withoutCaseReturns(iosTextOf(it)) !in ios }.map { "$path：${it.name}（${iosTextOf(it)}）" }
        }
        assertEquals(emptyList(), missing)
    }

    @Test
    fun `曜日の見出しは、iOSと同じ日曜始まりの7文字`() {
        val declaration = assertNotNull(
            Regex("""weekdaySymbols = \[(.*?)\]""").find(UiTextSources.iosSource("Views/MonthCalendarGridView.swift")),
            "iOS の曜日の並びが見つからない",
        )
        val ios = declaration.groupValues[1].split(", ").map { it.trim('"') }
        val names = listOf("sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday")

        assertEquals(ios, names.map { strings["calendar_weekday_$it"] })
    }

    @Test
    fun `空図鑑の案内と0件の説明は、地域を外した所だけがiOSと違う`() {
        val ios = UiTextSources.iosSource("Views/SkyZukanView.swift")
        listOf("zukan_intro_message", "zukan_empty_message").forEach { name ->
            val android = assertNotNull(strings[name], "strings.xml に $name が無い")
            assertEquals(1, android.split("季節ごと").size - 1, "$name の替える所がちょうど 1 か所ではない")
            val expected = android.replace("季節ごと", "季節・地域ごと")
            assertTrue("Text(\"$expected\")" in ios, expected)
        }
    }

    @Test
    fun `空図鑑のマスとバッジの読み上げは、iOSと同じ`() {
        // iOS は 1 つの文字列の中で分かれるので、分かれた先の両方を組み立てて比べる
        val collected = assertNotNull(strings["zukan_cell_collected"]).removePrefix("%1\$s・%2\$s ")
        val missing = assertNotNull(strings["zukan_cell_missing"]).removePrefix("%1\$s・%2\$s ")
        val cell = ".accessibilityLabel(\"\\(sky.displayName)・\\(time.displayName) \\(collected ? \"$collected\" : \"$missing\")\")"
        assertTrue(cell in UiTextSources.iosSource("Views/SkyZukanView.swift"), cell)

        val unlocked = assertNotNull(strings["zukan_badge_unlocked"]).removePrefix("%1\$s。")
        val locked = assertNotNull(strings["zukan_badge_locked"]).removePrefix("%1\$s。")
            .replace("%2\$d", "\\(progress.current)").replace("%3\$d", "\\(progress.total)")
        val badge = ".accessibilityLabel(\"\\(badge.title)。\\(unlocked ? \"$unlocked\" : \"$locked\")\")"
        assertTrue(badge in UiTextSources.iosSource("Views/Components/SkyBadgeView.swift"), badge)
    }

    @Test
    fun `色で探す8色は、iOSと同じ名前・同じ16進の文字・同じ並びで、丸の色は16進の文字の色`() {
        val block = UiTextSources.iosSource("Views/SearchView.swift").substringAfter("static let presets:").substringBefore("\n    ]")
        val ios = Regex("""\("(.+?)", "(#[0-9A-F]{6})"\)""").findAll(block).map { it.groupValues[1] to it.groupValues[2] }.toList()
        assertEquals(8, ios.size, "iOS の 8 色を読めていない")

        val names = listOf("blue", "red", "green", "yellow", "purple", "orange", "pink", "cyan").map { strings["color_preset_$it"] }
        assertEquals<List<Pair<String?, String>>>(ios, names.zip(SkyColorPresets.map { it.hex }))
        SkyColorPresets.forEach { preset ->
            assertEquals(Color(0xFF000000 or preset.hex.removePrefix("#").toLong(16)), preset.color, preset.hex)
        }
    }
}
