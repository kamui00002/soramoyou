// ⭐️ 下のタブと、組2 の画面（ギャラリー・検索・今日のおすすめ・空カレンダー）の文言を iOS 版と 1 文字も違えないことの単体テスト（組1）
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
        "Views/ProfileView.swift" to listOf(Form("calendar_open", """Text("%s")""")),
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
    fun `連続日数の読み上げは、開く先の名前だけがiOSと違う`() {
        val android = assertNotNull(strings["streak_description"], "strings.xml に streak_description が無い")
        assertEquals(1, android.split("空カレンダー").size - 1, "替える所がちょうど 1 か所ではない")

        val ios = android.replace("空カレンダー", "空図鑑").replace("%1\$d", "\\(streak.currentStreak)")
        assertTrue(".accessibilityLabel(\"$ios\")" in UiTextSources.iosSource("Views/Components/SkyStreakChipView.swift"), ios)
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
