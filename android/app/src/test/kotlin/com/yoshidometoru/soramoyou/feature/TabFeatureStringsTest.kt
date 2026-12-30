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
        ),
        // iOS のログイン後のタブには検索が無い（ギャラリーの虫めがねへ移した）ので、検索のタブが残るゲストのタブと比べる
        "Views/GuestTabView.swift" to listOf(
            Form("search_title", """case .search: "%s""""),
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
            Form("follow_following", """isFollowingTag ? "%s" : """),
            Form("follow_action", """isFollowingTag ? "フォロー中" : "%s""""),
            Form("tag_follow_a11y_unfollow", """isFollowingTag ? "%s" : """, "tag"),
            Form("tag_follow_a11y_follow", """ : "%s")""", "tag"),
        ),
        "Views/DailyPickCardView.swift" to listOf(
            Form("daily_pick_title", """titleLabel("%s")"""),
            Form("daily_pick_action", """Text("%s")"""),
            Form("daily_pick_hint", """.accessibilityHint("%s")"""),
        ),
        "Views/ProfileView.swift" to listOf(
            Form("calendar_open", """Text("%s")"""),
            Form("zukan_open", """Text("%s")"""),
            Form("follow_followers", """followersCount, label: "%s""""),
            Form("follow_following", """followingCount, label: "%s""""),
            Form("reacted_users_open", """Text("%s")"""),
            Form("favorites_title", """Text("%s")"""),
        ),
        "Views/HomeView.swift" to listOf(
            Form("for_you_segment_all", """case .all: "%s""""),
            Form("for_you_segment_for_you", """case .forYou: "%s""""),
            Form("for_you_empty_title", """title: "%s""""),
            Form("for_you_empty_message", """description: "%s""""),
        ),
        "Views/ReactedUsersView.swift" to listOf(
            Form("reacted_users_title", """.navigationTitle("%s")"""),
            Form("reacted_users_intro", """Text("%s")"""),
            Form("reacted_users_count", """Text("%s")""", "user.reactionCount"),
            Form("reacted_users_count", """.accessibilityValue("%s")""", "user.reactionCount"),
            Form("reacted_users_empty_title", """title: "%s""""),
            Form("reacted_users_empty_message", """description: "%s""""),
            Form("reacted_users_row_a11y", """.accessibilityLabel("%s")""", """profile?.displayName ?? "ユーザー""""),
        ),
        "Views/FavoritesView.swift" to listOf(
            Form("favorites_title", """guard viewModel.isViewingOtherUser else { return "%s" }"""),
            Form("favorites_empty_title", """title: "%s""""),
            // iOS は 2 行の文で、Android は 1 行目だけを出す（閉じる引用符の代わりに、改行の印まで見る）
            Form("favorites_empty_message", """description: "%s\n"""),
            Form("favorites_none_visible", """title: "%s""""),
            Form("favorites_has_more", """return "%s""""),
            Form("favorites_load_more", """loadMoreButton(title: "%s")"""),
            Form("favorites_load_more_failed", """Text("%s")"""),
        ),
        "Views/Components/PostReactionButtons.swift" to listOf(
            Form("favorites_action_remove", """isFavorited ? "%s" : """),
            Form("favorites_action_add", """isFavorited ? "お気に入りから外す" : "%s")"""),
        ),
        "Views/Components/CommentSection.swift" to listOf(
            Form("comment_title", """Text("%s")"""),
            Form("comment_hint", """TextField("%s", text:"""),
            Form("comment_length", """Text("%s")""", "commentText.count"),
            Form("comment_loading", """Text("%s")"""),
            Form("comment_empty_title", """Text("%s")"""),
            Form("comment_empty_message", """Text("%s")"""),
            Form("comment_load_more", """Text("%s")"""),
            Form("comment_delete_confirm_title", """.confirmationDialog("%s", isPresented:"""),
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
        "Views/UserProfileView.swift" to listOf(
            Form("follow_followers", """followersCount ?? 0, label: "%s")"""),
            Form("follow_following", """followingCount ?? 0, label: "%s")"""),
            Form("follow_following", """isFollowing ? "%s" : """),
            Form("follow_action", """isFollowing ? "フォロー中" : "%s""""),
        ),
        "ViewModels/FollowListViewModel.swift" to listOf(
            Form("follow_following", """isFollowingUser(userId) { return "%s" }"""),
            Form("follow_back", """isOwnFollowersList ? "%s" : """),
            Form("follow_action", """isOwnFollowersList ? "フォローバック" : "%s""""),
        ),
        "Views/FollowListView.swift" to listOf(
            Form("action_delete", """Text("%s")"""),
            Form("follow_remove_follower_action", """Button("%s", role: .destructive)"""),
            Form("follow_remove_confirm_title", """return "%s"""", "name"),
            Form("follow_remove_confirm_name_fallback", """[candidate.followerId]?.displayName ?? "%s""""),
            Form("follow_remove_confirm_message", """Text("%s")"""),
            Form("follow_a11y_remove", """.accessibilityLabel("%s")""", """profile?.displayName ?? "ユーザー""""),
        ),
        "ViewModels/TagDetailViewModel.swift" to listOf(
            Form("tag_follow_limit", """followErrorMessage = "%s"""", "User.maxFollowedTags"),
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
    fun `フォローの一覧の題と0件の文とフォローの失敗の文は、iOSの同じ分岐と一致する`() {
        // 題と説明は iOS で同じ書き方の分岐なので、var ごとに読み分ける（入れ替わりを見落とさない）
        fun ios(path: String, property: String) = UiTextSources.switchReturns(UiTextSources.iosSource(path), property)
        val listTitle = ios("ViewModels/FollowListViewModel.swift", "title")
        val emptyTitle = ios("Views/Components/EmptyStateView.swift", "title")
        val emptyMessage = ios("Views/Components/EmptyStateView.swift", "description")
        val error = ios("Services/FollowRepository.swift", "errorDescription")

        val expected = mapOf(
            "follow_followers" to listTitle["followers"],
            "follow_following" to listTitle["following"],
            "follow_empty_followers_title" to emptyTitle["followers"],
            "follow_empty_followers_message" to emptyMessage["followers"],
            "follow_empty_following_title" to emptyTitle["following"],
            "follow_empty_following_message" to emptyMessage["following"],
            "follow_failed" to error["followNotAllowed"],
        )
        expected.forEach { (name, text) ->
            assertNotNull(text, "$name に対応する iOS の文言が読めない")
            assertEquals(text, strings[name], "strings.xml の $name が iOS 版の文言と一致しない")
        }
    }

    @Test
    fun `一覧の行のフォローのボタンの読み上げは、iOSと同じ`() {
        // iOS は 1 つの文字列の中で分かれるので、分かれた先の両方を組み立てて比べる
        fun suffix(name: String): String {
            val value = assertNotNull(strings[name], "strings.xml に $name が無い")
            assertTrue(value.startsWith("%1\$s を"), "$name が名前の差し込みで始まらない: $value")
            return value.removePrefix("%1\$s を")
        }
        val label = ".accessibilityLabel(\"\\(displayName) を\\(isFollowing ? \"${suffix("follow_a11y_unfollow")}\" : " +
            "\"${suffix("follow_a11y_follow")}\")\")"
        assertTrue(label in UiTextSources.iosSource("Views/Components/UserRowComponents.swift"), label)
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
