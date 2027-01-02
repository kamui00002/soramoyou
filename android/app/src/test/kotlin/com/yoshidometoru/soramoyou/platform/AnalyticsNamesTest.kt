// ⭐️ 分析のイベント名・画面名を iOS 版の文字列に固定する単体テスト（タスク 4.1・要件 15.2・15.4）
package com.yoshidometoru.soramoyou.platform

import com.yoshidometoru.soramoyou.data.model.FollowListKind
import com.yoshidometoru.soramoyou.feature.camera.CameraFailure
import com.yoshidometoru.soramoyou.feature.camera.FlashMode
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * イベント名と画面名は、PostHog・Firebase Analytics 上で iOS 版と同じ行に並ぶ文字列である。
 * 1 文字でも違うと両 OS を同じ物差しで比べられなくなる。また、iOS 版に無いイベントを新設しない（タスク 4.1）ため、
 * 名前の集合は閉じている（コンストラクタが private で、ここに挙げた定数しか作れない）。
 *
 * 根拠（読んだ現物）:
 * - `post_completed`：Soramoyou/Soramoyou/ViewModels/PostViewModel.swift:653
 * - `error_occurred`：Soramoyou/Soramoyou/Services/LoggingService.swift:149
 * - `retry_operation`：Soramoyou/Soramoyou/Services/LoggingService.swift:166
 * - `post_decode_failed`：origin/main の Soramoyou/Soramoyou/Services/PostDocumentDecoder.swift:83（iOS PR #150）
 * - 「ホーム」「投稿」「プロフィール」：Soramoyou/Soramoyou/Views/MainTabView.swift:29, 30, 33（Tab.title）
 * - 「ギャラリー」「検索」：同 :58, 59（組1 でタブを足したときに加えた）
 * - 「編集」：Soramoyou/Soramoyou/Views/EditView.swift:347
 * - `follow_list_opened` と「フォロワー一覧」「フォロー中一覧」：Soramoyou/Soramoyou/Views/FollowListView.swift
 * - `follow_list_followed`・`follow_list_unfollowed`・`follower_removed`：Soramoyou/Soramoyou/ViewModels/FollowListViewModel.swift
 * - `tag_follow_toggled`：Soramoyou/Soramoyou/ViewModels/TagDetailViewModel.swift
 */
class AnalyticsNamesTest {

    @Test
    fun `イベント名はiOS版の36の文字列と一致する`() {
        assertEquals("post_completed", EventName.POST_COMPLETED.value)
        assertEquals("error_occurred", EventName.ERROR_OCCURRED.value)
        assertEquals("retry_operation", EventName.RETRY_OPERATION.value)
        assertEquals("post_decode_failed", EventName.POST_DECODE_FAILED.value)
        assertEquals("music_played", EventName.MUSIC_PLAYED.value)
        assertEquals("music_play_failed", EventName.MUSIC_PLAY_FAILED.value)
        assertEquals("gallery_filter_selected", EventName.GALLERY_FILTER_SELECTED.value)
        assertEquals("gallery_sort_changed", EventName.GALLERY_SORT_CHANGED.value)
        assertEquals("gallery_color_searched", EventName.GALLERY_COLOR_SEARCHED.value)
        assertEquals("gallery_shuffle_toggled", EventName.GALLERY_SHUFFLE_TOGGLED.value)
        assertEquals("gallery_layout_toggled", EventName.GALLERY_LAYOUT_TOGGLED.value)
        assertEquals("ranking_loaded", EventName.RANKING_LOADED.value)
        assertEquals("tag_detail_opened", EventName.TAG_DETAIL_OPENED.value)
        assertEquals("daily_pick_shown", EventName.DAILY_PICK_SHOWN.value)
        assertEquals("daily_pick_tapped", EventName.DAILY_PICK_TAPPED.value)
        assertEquals("daily_pick_unavailable", EventName.DAILY_PICK_UNAVAILABLE.value)
        assertEquals("sky_calendar_viewed", EventName.SKY_CALENDAR_VIEWED.value)
        assertEquals("streak_chip_tapped", EventName.STREAK_CHIP_TAPPED.value)
        assertEquals("sky_zukan_viewed", EventName.SKY_ZUKAN_VIEWED.value)
        assertEquals("follow_list_opened", EventName.FOLLOW_LIST_OPENED.value)
        assertEquals("follow_list_followed", EventName.FOLLOW_LIST_FOLLOWED.value)
        assertEquals("follow_list_unfollowed", EventName.FOLLOW_LIST_UNFOLLOWED.value)
        assertEquals("follower_removed", EventName.FOLLOWER_REMOVED.value)
        assertEquals("tag_follow_toggled", EventName.TAG_FOLLOW_TOGGLED.value)
        assertEquals("home_feed_segment_changed", EventName.HOME_FEED_SEGMENT_CHANGED.value)
        assertEquals("for_you_feed_loaded", EventName.FOR_YOU_FEED_LOADED.value)
        assertEquals("favorite_toggled", EventName.FAVORITE_TOGGLED.value)
        assertEquals("favorites_viewed", EventName.FAVORITES_VIEWED.value)
        assertEquals("comment_decode_failed", EventName.COMMENT_DECODE_FAILED.value)
        assertEquals("reacted_users_loaded", EventName.REACTED_USERS_LOADED.value)
        assertEquals("camera_opened", EventName.CAMERA_OPENED.value)
        assertEquals("camera_capture", EventName.CAMERA_CAPTURE.value)
        assertEquals("camera_error", EventName.CAMERA_ERROR.value)
        assertEquals("mood_selected", EventName.MOOD_SELECTED.value)
        assertEquals("frame_style_selected", EventName.FRAME_STYLE_SELECTED.value)
        assertEquals("post_with_mood", EventName.POST_WITH_MOOD.value)
    }

    @Test
    fun `イベント名は36だけで重複しない`() {
        // 増やすときは、iOS 版と同時に名前を決める（設計書の分析イベント一覧の注記）。増減したらここで気づく
        assertEquals(
            setOf(
                "post_completed", "error_occurred", "retry_operation", "post_decode_failed", "music_played", "music_play_failed",
                "gallery_filter_selected", "gallery_sort_changed", "gallery_color_searched", "gallery_shuffle_toggled", "gallery_layout_toggled",
                "ranking_loaded", "tag_detail_opened", "daily_pick_shown", "daily_pick_tapped", "daily_pick_unavailable",
                "sky_calendar_viewed", "streak_chip_tapped", "sky_zukan_viewed",
                "follow_list_opened", "follow_list_followed", "follow_list_unfollowed", "follower_removed", "tag_follow_toggled",
                "home_feed_segment_changed", "for_you_feed_loaded", "favorite_toggled", "favorites_viewed", "comment_decode_failed",
                "reacted_users_loaded", "camera_opened", "camera_capture", "camera_error",
                "mood_selected", "frame_style_selected", "post_with_mood",
            ),
            EventName.entries.map { it.value }.toSet(),
        )
        assertEquals(36, EventName.entries.size)
    }

    @Test
    fun `曲のイベント名は、iOS版が送る文字列と同じ`() {
        // 曲 PR 8：iOS の送り口（設計書 docs/design-music.md §6）を読み、名前がそのまま書かれていることを確かめる
        val button = File(System.getProperty("user.dir"), "../../Soramoyou/Soramoyou/Views/Components/PostMusicButton.swift").readText()
        val player = File(System.getProperty("user.dir"), "../../Soramoyou/Soramoyou/Services/MusicPlayer.swift").readText()
        assertTrue("logEvent(\"${EventName.MUSIC_PLAYED.value}\"" in button, "iOS の PostMusicButton.swift に music_played の送信が無い")
        assertTrue("logEvent(\"${EventName.MUSIC_PLAY_FAILED.value}\"" in player, "iOS の MusicPlayer.swift に music_play_failed の送信が無い")
    }

    @Test
    fun `空カメラのイベント名と項目は、iOS版が送る文字列と同じ`() {
        fun ios(path: String) = File(System.getProperty("user.dir"), "../../Soramoyou/$path").readText()
        val service = ios("Soramoyou/Services/CameraCaptureService.swift")
        val models = ios("Packages/SkyCamera/Sources/SkyCamera/SkyCameraModels.swift")

        listOf(EventName.CAMERA_OPENED, EventName.CAMERA_CAPTURE, EventName.CAMERA_ERROR).forEach {
            assertTrue("\"${it.value}\"" in service, "iOS の CameraCaptureService.swift に ${it.value} の送信が無い")
        }
        listOf(
            CameraEventParam.AUTHORIZATION, CameraEventParam.GRID_ENABLED, CameraEventParam.HORIZON_ENABLED, CameraEventParam.IS_LEVEL,
            CameraEventParam.ROLL_DEG, CameraEventParam.SAVED_TO_LIBRARY, CameraEventParam.ZOOM, CameraEventParam.FLASH_MODE, CameraEventParam.REASON,
        ).forEach { assertTrue("\"$it\": " in service, "iOS の CameraCaptureService.swift に項目 $it が無い") }
        assertTrue("\"reason\": \"${CameraEventParam.REASON_DECODE_FAILED}\"" in service)
        assertTrue("    case ${CameraEventParam.AUTHORIZATION_AUTHORIZED}\n    case ${CameraEventParam.AUTHORIZATION_DENIED}\n" in models)
        CameraFailure.entries.forEach { assertTrue("return \"${it.reason}\"" in models, "iOS に失敗の理由 ${it.reason} が無い") }
        FlashMode.entries.forEach { assertTrue("    case ${it.raw}\n" in models, "iOS にフラッシュの値 ${it.raw} が無い") }
    }

    @Test
    fun `気分のイベント名と項目は、iOS版が送る文字列と同じ`() {
        fun ios(path: String) = File(System.getProperty("user.dir"), "../../Soramoyou/Soramoyou/$path").readText()
        val selector = ios("Views/Components/MoodSelectorView.swift")
        val post = ios("ViewModels/PostViewModel.swift")
        val mood = MoodEventParam.MOOD
        val style = MoodEventParam.FRAME_STYLE

        val expected = listOf(
            selector to "logEvent(\"${EventName.MOOD_SELECTED.value}\", parameters: [\"$mood\": mood.rawValue])",
            selector to "logEvent(\"${EventName.FRAME_STYLE_SELECTED.value}\", parameters: [\"$style\": style.rawValue])",
            post to "logEvent(\"${EventName.POST_WITH_MOOD.value}\", parameters: [\n                    \"$mood\": mood.rawValue,",
            post to "\"$style\": selectedFrameStyle.rawValue",
            // ふつうのキャプションの有無（額縁のひとことではない）
            post to "\"${MoodEventParam.HAS_CAPTION}\": !caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty",
            post to "\"${MoodEventParam.HAS_CUSTOM_TEXT_COLOR}\": frameTextColorHex != nil",
            post to "\"${MoodEventParam.FONT_STYLE}\": frameFontStyle?.rawValue ?? \"${MoodEventParam.FONT_STYLE_DEFAULT}\"",
        )
        assertEquals(emptyList(), expected.filterNot { (source, text) -> text in source }.map { it.second })
    }

    @Test
    fun `フォローのイベント名・画面名・項目は、iOS版が送る文字列と同じ`() {
        fun ios(path: String) = File(System.getProperty("user.dir"), "../../Soramoyou/Soramoyou/$path").readText()
        val view = ios("Views/FollowListView.swift")
        val list = ios("ViewModels/FollowListViewModel.swift")
        val tag = ios("ViewModels/TagDetailViewModel.swift")
        val listType = FollowEventParam.LIST_TYPE
        val isOwnList = FollowEventParam.IS_OWN_LIST

        val expected = listOf(
            view to "logEvent(\"${EventName.FOLLOW_LIST_OPENED.value}\"",
            view to "\"$listType\": viewModel.listType.rawValue",
            view to "\"$isOwnList\": viewModel.ownUserId == viewModel.targetUserId",
            view to "? \"${ScreenName.FOLLOWERS_LIST.value}\" : \"${ScreenName.FOLLOWING_LIST.value}\"",
            list to "wasFollowing ? \"${EventName.FOLLOW_LIST_UNFOLLOWED.value}\" : \"${EventName.FOLLOW_LIST_FOLLOWED.value}\"",
            list to "\"$listType\": listType.rawValue",
            list to "\"$isOwnList\": isOwnFollowersList",
            list to "logEvent(\"${EventName.FOLLOWER_REMOVED.value}\")",
            // iOS の list_type の値は、enum の case 名がそのまま rawValue になる
            list to "case ${FollowListKind.FOLLOWERS.analyticsValue}\n",
            list to "case ${FollowListKind.FOLLOWING.analyticsValue}\n",
            tag to "logEvent(\"${EventName.TAG_FOLLOW_TOGGLED.value}\"",
            tag to "\"${FollowEventParam.STATE}\": alreadyFollowing ? \"${FollowEventParam.STATE_UNFOLLOWED}\" : " +
                "\"${FollowEventParam.STATE_FOLLOWED}\"",
        )
        assertEquals(emptyList(), expected.filterNot { (source, text) -> text in source }.map { it.second })

        // 上の突き合わせは、定数の値どうしが入れ替わっても通る組があるので、値を 1 つずつ固定する
        assertEquals("list_type", FollowEventParam.LIST_TYPE)
        assertEquals("followers", FollowListKind.FOLLOWERS.analyticsValue)
        assertEquals("following", FollowListKind.FOLLOWING.analyticsValue)
        assertEquals("is_own_list", FollowEventParam.IS_OWN_LIST)
        assertEquals("state", FollowEventParam.STATE)
        assertEquals("followed", FollowEventParam.STATE_FOLLOWED)
        assertEquals("unfollowed", FollowEventParam.STATE_UNFOLLOWED)
    }

    @Test
    fun `組4のイベント名・画面名・項目は、iOS版が送る文字列と同じ`() {
        fun ios(path: String) = File(System.getProperty("user.dir"), "../../Soramoyou/Soramoyou/$path").readText()
        val home = ios("Views/HomeView.swift")
        val forYou = ios("ViewModels/ForYouFeedViewModel.swift")
        val forYouSource = ios("Services/ForYouFeedSourceBuilder.swift")
        val favorite = ios("ViewModels/FavoriteManager.swift")
        val favorites = ios("ViewModels/FavoritesViewModel.swift")
        val favoritesView = ios("Views/FavoritesView.swift")
        val decoder = ios("Services/FirestoreDocumentDecoder.swift")
        val comment = ios("Models/Comment.swift")
        val reacted = ios("ViewModels/ReactedUsersViewModel.swift")
        val reactedView = ios("Views/ReactedUsersView.swift")

        val expected = listOf(
            home to "logEvent(\"${EventName.HOME_FEED_SEGMENT_CHANGED.value}\"",
            home to "\"${HomeFeedEventParam.SEGMENT}\": newSegment.analyticsValue",
            home to "\"${HomeFeedEventParam.VIA}\": via.rawValue",
            home to "case .all: \"${HomeFeedEventParam.SEGMENT_ALL}\"",
            home to "case .forYou: \"${HomeFeedEventParam.SEGMENT_FOR_YOU}\"",
            // iOS の via の値は、enum の case 名がそのまま rawValue になる
            home to "case ${HomeFeedEventParam.VIA_TAP}\n",
            home to "case ${HomeFeedEventParam.VIA_SWIPE}\n",
            forYou to "logEvent(\"${EventName.FOR_YOU_FEED_LOADED.value}\"",
            forYou to "\"${ForYouEventParam.POST_COUNT}\": posts.count",
            forYou to "\"${ForYouEventParam.FOLLOWEE_COUNT}\": sources.followeeCount",
            forYou to "\"${ForYouEventParam.TAG_COUNT}\": sources.tagCount",
            forYou to "\"${ForYouEventParam.TAG_SOURCE}\": sources.tagSource",
            forYouSource to "return (followedTags, \"${ForYouEventParam.TAG_SOURCE_FOLLOWED}\")",
            forYouSource to "inferred.isEmpty ? \"${ForYouEventParam.TAG_SOURCE_NONE}\" : \"${ForYouEventParam.TAG_SOURCE_INFERRED}\"",
            favorite to "logEvent(\"${EventName.FAVORITE_TOGGLED.value}\"",
            favorite to "\"${FavoriteEventParam.IS_FAVORITED}\": willFavorite",
            favorite to "\"${FavoriteEventParam.SOURCE}\": source",
            favorite to "\"${FavoriteEventParam.IS_OWN_POST}\": post.userId == userId",
            favorites to "logEvent(\"${EventName.FAVORITES_VIEWED.value}\"",
            favorites to "\"${FavoriteEventParam.COUNT}\": posts.count",
            favorites to "\"${FavoriteEventParam.UNAVAILABLE_COUNT}\": unavailableCount",
            favorites to "\"${FavoriteEventParam.STALLED_WITH_MORE}\": stalledWithMore",
            favoritesView to ": \"${ScreenName.FAVORITES.value}\")",
            decoder to "case .comment: \"${EventName.COMMENT_DECODE_FAILED.value}\"",
            comment to "throw CommentModelError.$COMMENT_DECODE_REASON_MISSING_REQUIRED_FIELDS",
            reacted to "logEvent(\"${EventName.REACTED_USERS_LOADED.value}\"",
            reacted to "\"${ReactedUsersEventParam.USER_COUNT}\": reactedUsers.count",
            reacted to "\"${ReactedUsersEventParam.POST_WINDOW}\": postIds.count",
            reacted to "\"${ReactedUsersEventParam.LIKE_COUNT}\": likes.count",
            reacted to "\"${FollowEventParam.LIST_TYPE}\": \"${FollowEventParam.LIST_TYPE_REACTED_USERS}\"",
            reactedView to "logScreen(\"${ScreenName.REACTED_USERS.value}\")",
        )
        assertEquals(emptyList(), expected.filterNot { (source, text) -> text in source }.map { it.second })
    }

    @Test
    fun `画面名はiOS版の13の文字列と一致する`() {
        assertEquals("ホーム", ScreenName.HOME.value)
        assertEquals("投稿", ScreenName.POST.value)
        assertEquals("編集", ScreenName.EDIT.value)
        assertEquals("プロフィール", ScreenName.PROFILE.value)
        assertEquals("ギャラリー", ScreenName.GALLERY.value)
        assertEquals("検索", ScreenName.SEARCH.value)
        assertEquals("タグ詳細", ScreenName.TAG_DETAIL.value)
        assertEquals("空カレンダー", ScreenName.SKY_CALENDAR.value)
        assertEquals("空図鑑", ScreenName.SKY_ZUKAN.value)
        assertEquals("フォロワー一覧", ScreenName.FOLLOWERS_LIST.value)
        assertEquals("フォロー中一覧", ScreenName.FOLLOWING_LIST.value)
        assertEquals("私のお気に入りの空", ScreenName.FAVORITES.value)
        assertEquals("反応してくれた人", ScreenName.REACTED_USERS.value)
    }

    @Test
    fun `画面名は13だけで重複しない`() {
        assertEquals(
            setOf("ホーム", "投稿", "編集", "プロフィール", "ギャラリー", "検索", "タグ詳細", "空カレンダー", "空図鑑", "フォロワー一覧", "フォロー中一覧") +
                setOf("私のお気に入りの空", "反応してくれた人"),
            ScreenName.entries.map { it.value }.toSet(),
        )
        assertEquals(13, ScreenName.entries.size)
    }
}
