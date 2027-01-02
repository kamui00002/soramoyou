// ⭐️ 分析イベントの単一の送信窓口の型（タスク 4.1・要件 15.1・15.2・15.4・15.5）
package com.yoshidometoru.soramoyou.platform

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.Uid

/**
 * 分析イベントの名前。iOS 版の実際の文字列をそのまま使う（設計書「分析イベント一覧」）。
 *
 * コンストラクタを private にして、下の定数（[entries]）しか作れないようにしている。
 * 「iOS 版に無いイベントを新設しない」（タスク 4.1・要件 15.2）をコンパイルで守るためである。
 * 増やすときは、iOS 版と同時に名前を決めてから、ここと [entries] に足す。
 */
@JvmInline
value class EventName private constructor(val value: String) {
    companion object {
        /** 投稿の成功時に 1 回（iOS: PostViewModel.swift:653）。 */
        val POST_COMPLETED = EventName("post_completed")

        /** 記録の対象となるエラーの発生時（iOS: LoggingService.swift:149）。送るのはタスク 4.2 の logError。 */
        val ERROR_OCCURRED = EventName("error_occurred")

        /** 自動の再試行を行ったとき（iOS: LoggingService.swift:166）。 */
        val RETRY_OPERATION = EventName("retry_operation")

        /** 読み込んだ投稿を 1 件変換できず飛ばしたとき（iOS: origin/main の PostDocumentDecoder.swift:83・PR #150）。 */
        val POST_DECODE_FAILED = EventName("post_decode_failed")

        /**
         * 投稿の詳細で、曲を鳴らし始める押下のたびに 1 回（止めるときは送らない。iOS: PostMusicButton.swift の `music_played`）。
         * 項目は `track_id`・`track_title`・`is_own_post`（設計書 docs/design-music.md §6）。曲 PR 8 で足した。
         */
        val MUSIC_PLAYED = EventName("music_played")

        /**
         * 曲の音声を用意できなかった・鳴らせなかったとき（iOS: MusicPlayer.swift の `music_play_failed`）。
         * 項目は `track_id`・`reason`（`network` / `size_mismatch` / `playback`）。曲 PR 8 で足した。
         */
        val MUSIC_PLAY_FAILED = EventName("music_play_failed")

        /** ギャラリーで絞り込みを選んだとき（iOS: GalleryViewModel.swift:273, 284）。 */
        val GALLERY_FILTER_SELECTED = EventName("gallery_filter_selected")

        /** ギャラリーの並べ替えを変えたとき（iOS: GalleryViewModel.swift:298）。 */
        val GALLERY_SORT_CHANGED = EventName("gallery_sort_changed")

        /** ギャラリーを色で絞ったとき（iOS: GalleryViewModel.swift:313）。 */
        val GALLERY_COLOR_SEARCHED = EventName("gallery_color_searched")

        /** ギャラリーのシャッフルを切り替えたとき（iOS: GalleryViewModel.swift:325）。 */
        val GALLERY_SHUFFLE_TOGGLED = EventName("gallery_shuffle_toggled")

        /** ギャラリーの並べ方を切り替えたとき（iOS: GalleryViewModel.swift:341）。 */
        val GALLERY_LAYOUT_TOGGLED = EventName("gallery_layout_toggled")

        /** 期間のランキングを読み終えたとき（iOS: GalleryViewModel.swift:428）。 */
        val RANKING_LOADED = EventName("ranking_loaded")

        /** タグ詳細を開いたとき（iOS: TagDetailView.swift:119）。 */
        val TAG_DETAIL_OPENED = EventName("tag_detail_opened")

        /** 今日のおすすめのカードを出したとき（同じ日の鍵で 1 回）（iOS: DailyPickViewModel.swift:86）。 */
        val DAILY_PICK_SHOWN = EventName("daily_pick_shown")

        /** 今日のおすすめのカードを押したとき（iOS: DailyPickViewModel.swift:88）。 */
        val DAILY_PICK_TAPPED = EventName("daily_pick_tapped")

        /** 今日のおすすめを出せなかったとき（同じ日の鍵で 1 回）（iOS: DailyPickViewModel.swift:90）。 */
        val DAILY_PICK_UNAVAILABLE = EventName("daily_pick_unavailable")

        /** 自分の空カレンダーを開いたとき（iOS: SkyCalendarDiaryView.swift:111）。 */
        val SKY_CALENDAR_VIEWED = EventName("sky_calendar_viewed")

        /** 自分の空図鑑を読み終えたとき（iOS: SkyCollectionViewModel.swift の load）。項目は `total_posts`・`unlocked_badges`。 */
        val SKY_ZUKAN_VIEWED = EventName("sky_zukan_viewed")

        /** ホームの連続日数を押したとき（iOS: HomeView.swift:440）。 */
        val STREAK_CHIP_TAPPED = EventName("streak_chip_tapped")

        /** フォロワー一覧・フォロー中一覧を開いたとき（iOS: FollowListView.swift の `.task`）。項目は [FollowEventParam] の LIST_TYPE・IS_OWN_LIST。 */
        val FOLLOW_LIST_OPENED = EventName("follow_list_opened")

        /** 一覧の行からのフォローの成功（iOS: FollowListViewModel.swift の `toggleFollow`）。項目は LIST_TYPE・IS_OWN_LIST。 */
        val FOLLOW_LIST_FOLLOWED = EventName("follow_list_followed")

        /** 一覧の行からの解除の成功（iOS: FollowListViewModel.swift の `toggleFollow`）。項目は LIST_TYPE・IS_OWN_LIST。 */
        val FOLLOW_LIST_UNFOLLOWED = EventName("follow_list_unfollowed")

        /** フォロワーの削除の成功（iOS: FollowListViewModel.swift の `removeFollower`）。項目は無い。 */
        val FOLLOWER_REMOVED = EventName("follower_removed")

        /** タグのフォローと解除の成功（iOS: TagDetailViewModel.swift の `toggleFollowTag`）。項目は STATE だけ（タグの文字は送らない）。 */
        val TAG_FOLLOW_TOGGLED = EventName("tag_follow_toggled")

        /** ホームの「すべて」と「あなた向け」を切り替えたとき（iOS: HomeView.swift）。項目は [HomeFeedEventParam]。 */
        val HOME_FEED_SEGMENT_CHANGED = EventName("home_feed_segment_changed")

        /** あなた向けの先頭を読み終えたとき。失敗では送らない（iOS: ForYouFeedViewModel.swift）。項目は [ForYouEventParam]。 */
        val FOR_YOU_FEED_LOADED = EventName("for_you_feed_loaded")

        /** お気に入りの保存・解除の成功（iOS: FavoriteManager.swift）。項目は [FavoriteEventParam] の IS_FAVORITED・SOURCE・IS_OWN_POST。 */
        val FAVORITE_TOGGLED = EventName("favorite_toggled")

        /** 自分のお気に入りの一覧を読み終えたとき（iOS: FavoritesViewModel.swift）。項目は [FavoriteEventParam] の COUNT・UNAVAILABLE_COUNT・STALLED_WITH_MORE。 */
        val FAVORITES_VIEWED = EventName("favorites_viewed")

        /** 読み込んだコメントを 1 件変換できず飛ばしたとき（iOS: FirestoreDocumentDecoder.swift）。送るのは [logCommentDecodeFailed]。 */
        val COMMENT_DECODE_FAILED = EventName("comment_decode_failed")

        /** 反応してくれた人の一覧を読み終えたとき（iOS: ReactedUsersViewModel.swift）。項目は [ReactedUsersEventParam]。 */
        val REACTED_USERS_LOADED = EventName("reacted_users_loaded")

        /** 空カメラを開こうとしたとき。許可が無くて開けなかったときも送る（iOS: CameraCaptureService.swift）。項目は [CameraEventParam]。 */
        val CAMERA_OPENED = EventName("camera_opened")

        /** 空カメラで 1 枚撮れたとき（iOS: CameraCaptureService.swift）。項目は [CameraEventParam]。 */
        val CAMERA_CAPTURE = EventName("camera_capture")

        /** 空カメラの準備か撮影に失敗したとき（iOS: CameraCaptureService.swift）。項目は [CameraEventParam.REASON]。 */
        val CAMERA_ERROR = EventName("camera_error")

        /** 気分を選んだとき。外したときは送らない（iOS: MoodSelectorView.swift）。項目は [MoodEventParam.MOOD]。 */
        val MOOD_SELECTED = EventName("mood_selected")

        /** 枠のスタイルを変えたとき。同じ物なら送らない（iOS: MoodSelectorView.swift）。項目は [MoodEventParam.FRAME_STYLE]。 */
        val FRAME_STYLE_SELECTED = EventName("frame_style_selected")

        /** 気分つきの投稿ができたとき（iOS: PostViewModel.swift）。項目は [MoodEventParam]。ひとことの中身は送らない。 */
        val POST_WITH_MOOD = EventName("post_with_mood")

        /** 送ってよいイベント名の全て。 */
        val entries: List<EventName> =
            listOf(
                POST_COMPLETED, ERROR_OCCURRED, RETRY_OPERATION, POST_DECODE_FAILED, MUSIC_PLAYED, MUSIC_PLAY_FAILED,
                GALLERY_FILTER_SELECTED, GALLERY_SORT_CHANGED, GALLERY_COLOR_SEARCHED, GALLERY_SHUFFLE_TOGGLED, GALLERY_LAYOUT_TOGGLED,
                RANKING_LOADED, TAG_DETAIL_OPENED, DAILY_PICK_SHOWN, DAILY_PICK_TAPPED, DAILY_PICK_UNAVAILABLE,
                SKY_CALENDAR_VIEWED, STREAK_CHIP_TAPPED, SKY_ZUKAN_VIEWED,
                FOLLOW_LIST_OPENED, FOLLOW_LIST_FOLLOWED, FOLLOW_LIST_UNFOLLOWED, FOLLOWER_REMOVED, TAG_FOLLOW_TOGGLED,
                HOME_FEED_SEGMENT_CHANGED, FOR_YOU_FEED_LOADED, FAVORITE_TOGGLED, FAVORITES_VIEWED, COMMENT_DECODE_FAILED, REACTED_USERS_LOADED,
                CAMERA_OPENED, CAMERA_CAPTURE, CAMERA_ERROR, MOOD_SELECTED, FRAME_STYLE_SELECTED, POST_WITH_MOOD,
            )
    }
}

/**
 * PostHog に送る画面名。iOS 版が計測している画面のうちの 13 だけ（設計書「画面名」・Q10）。
 * [EventName] と同じく、コンストラクタを private にして集合を閉じている。
 */
@JvmInline
value class ScreenName private constructor(val value: String) {
    companion object {
        /** フィード（iOS: MainTabView.swift:29 の Tab.home.title）。 */
        val HOME = ScreenName("ホーム")

        /** 写真の選択（iOS: MainTabView.swift:30 の Tab.post.title）。 */
        val POST = ScreenName("投稿")

        /** フィルター画面（iOS: EditView.swift:347）。 */
        val EDIT = ScreenName("編集")

        /** 自分のプロフィール（iOS: MainTabView.swift:33 の Tab.profile.title）。 */
        val PROFILE = ScreenName("プロフィール")

        /** ギャラリー（iOS: MainTabView.swift:58 の Tab.gallery.title）。 */
        val GALLERY = ScreenName("ギャラリー")

        /** 検索（iOS: MainTabView.swift:59 の Tab.search.title）。 */
        val SEARCH = ScreenName("検索")

        /** タグ詳細（iOS: TagDetailView.swift:118）。 */
        val TAG_DETAIL = ScreenName("タグ詳細")

        /** 自分の空カレンダー（iOS: SkyCalendarDiaryView.swift:112）。 */
        val SKY_CALENDAR = ScreenName("空カレンダー")

        /** 自分の空図鑑（iOS: SkyZukanView.swift の `.task`）。 */
        val SKY_ZUKAN = ScreenName("空図鑑")

        /** フォロワー一覧（iOS: FollowListView.swift の `.task`）。 */
        val FOLLOWERS_LIST = ScreenName("フォロワー一覧")

        /** フォロー中一覧（iOS: FollowListView.swift の `.task`）。 */
        val FOLLOWING_LIST = ScreenName("フォロー中一覧")

        /** 自分のお気に入りの一覧（iOS: FavoritesView.swift）。 */
        val FAVORITES = ScreenName("私のお気に入りの空")

        /** 反応してくれた人の一覧（iOS: ReactedUsersView.swift）。 */
        val REACTED_USERS = ScreenName("反応してくれた人")

        /** 送ってよい画面名の全て。 */
        val entries: List<ScreenName> = listOf(
            HOME, POST, EDIT, PROFILE, GALLERY, SEARCH, TAG_DETAIL, SKY_CALENDAR, SKY_ZUKAN, FOLLOWERS_LIST, FOLLOWING_LIST,
            FAVORITES, REACTED_USERS,
        )
    }
}

/** フォローのイベントの項目の名前と値（iOS 版の送り口と同じ）。uid・名前・文書 ID・タグの文字は項目にしない。 */
object FollowEventParam {
    /** 一覧の種類。値は `FollowListKind.analyticsValue`（`followers` か `following`）か、[LIST_TYPE_REACTED_USERS]。 */
    const val LIST_TYPE = "list_type"

    /** 反応してくれた人の一覧の行からフォロー・解除したときの [LIST_TYPE] の値（iOS: ReactedUsersViewModel.swift）。 */
    const val LIST_TYPE_REACTED_USERS = "reacted_users"

    /**
     * 真偽値。意味はイベントで違う（iOS と同じ）。`follow_list_opened` では「自分の一覧か」、
     * `follow_list_followed`・`follow_list_unfollowed` では「自分のフォロワー一覧か」。
     */
    const val IS_OWN_LIST = "is_own_list"

    /** `tag_follow_toggled` の結果。値は [STATE_FOLLOWED] か [STATE_UNFOLLOWED]。 */
    const val STATE = "state"
    const val STATE_FOLLOWED = "followed"
    const val STATE_UNFOLLOWED = "unfollowed"
}

/** `home_feed_segment_changed` の項目の名前と値（iOS: HomeView.swift）。 */
object HomeFeedEventParam {
    /** 切り替えた先。値は [SEGMENT_ALL] か [SEGMENT_FOR_YOU]。 */
    const val SEGMENT = "segment"
    const val SEGMENT_ALL = "all"
    const val SEGMENT_FOR_YOU = "for_you"

    /** 切り替え方。値は [VIA_TAP]（上の切り替えを押した）か [VIA_SWIPE]（横にめくった）。 */
    const val VIA = "via"
    const val VIA_TAP = "tap"
    const val VIA_SWIPE = "swipe"
}

/** `for_you_feed_loaded` の項目の名前と値（iOS: ForYouFeedViewModel.swift）。件数と出所の種類だけで、uid もタグの文字も入れない。 */
object ForYouEventParam {
    const val POST_COUNT = "post_count"
    const val FOLLOWEE_COUNT = "followee_count"
    const val TAG_COUNT = "tag_count"

    /** タグの出所。値は [TAG_SOURCE_FOLLOWED]（フォロー中）・[TAG_SOURCE_INFERRED]（自分の投稿から補った）・[TAG_SOURCE_NONE]。 */
    const val TAG_SOURCE = "tag_source"
    const val TAG_SOURCE_FOLLOWED = "followed"
    const val TAG_SOURCE_INFERRED = "inferred"
    const val TAG_SOURCE_NONE = "none"
}

/** お気に入りのイベントの項目の名前（iOS: FavoriteManager.swift・FavoritesViewModel.swift）。 */
object FavoriteEventParam {
    // favorite_toggled。SOURCE の値は FavoriteSource の raw
    const val IS_FAVORITED = "is_favorited"
    const val SOURCE = "source"
    const val IS_OWN_POST = "is_own_post"

    // favorites_viewed
    const val COUNT = "count"
    const val UNAVAILABLE_COUNT = "unavailable_count"
    const val STALLED_WITH_MORE = "stalled_with_more"
}

/** `reacted_users_loaded` の項目の名前（iOS: ReactedUsersViewModel.swift）。 */
object ReactedUsersEventParam {
    const val USER_COUNT = "user_count"
    const val POST_WINDOW = "post_window"
    const val LIKE_COUNT = "like_count"
}

/** 空カメラのイベントの項目の名前と値（iOS: CameraCaptureService.swift）。写真・場所・例外の文は入れない。 */
object CameraEventParam {
    // camera_opened
    const val AUTHORIZATION = "authorization"
    const val AUTHORIZATION_AUTHORIZED = "authorized"
    const val AUTHORIZATION_DENIED = "denied"

    // camera_capture
    const val GRID_ENABLED = "grid_enabled"
    const val HORIZON_ENABLED = "horizon_enabled"
    const val IS_LEVEL = "is_level"
    const val ROLL_DEG = "roll_deg"
    const val SAVED_TO_LIBRARY = "saved_to_library"
    const val ZOOM = "zoom"
    const val FLASH_MODE = "flash_mode"

    /** camera_error。値は決まった言葉だけ（CameraFailure の reason か [REASON_DECODE_FAILED]）。 */
    const val REASON = "reason"

    /** 撮れたが、編集で読めなかった。 */
    const val REASON_DECODE_FAILED = "decode_failed"
}

/** 気分フレームのイベントの項目の名前と値（iOS: MoodSelectorView.swift・PostViewModel.swift）。 */
object MoodEventParam {
    /** 値は `Mood.raw`。 */
    const val MOOD = "mood"

    /** 値は `FrameStyle.raw`。 */
    const val FRAME_STYLE = "frame_style"

    /** post_with_mood だけ。**ふつうの**キャプションの有無（額縁のひとことではない。iOS と同じ）。 */
    const val HAS_CAPTION = "has_caption"

    /** post_with_mood だけ。Android には字の色を選ぶ欄が無いので、いつも false。 */
    const val HAS_CUSTOM_TEXT_COLOR = "has_custom_text_color"

    /** post_with_mood だけ。Android には字の形を選ぶ欄が無いので、いつも [FONT_STYLE_DEFAULT]（iOS の「おまかせ」）。 */
    const val FONT_STYLE = "font_style"
    const val FONT_STYLE_DEFAULT = "default"
}

/**
 * イベントのパラメータの値。PostHog と Firebase Analytics の両方へ載せられる型だけを持つ。
 * 送信先ごとの型への変換は [toPostHogValue]・[toFirebaseValue] が行う。
 */
sealed interface ParamValue {
    data class S(val v: String) : ParamValue
    data class L(val v: Long) : ParamValue
    data class B(val v: Boolean) : ParamValue
    data class D(val v: Double) : ParamValue
}

/**
 * 分析イベントの単一の送信窓口（要件 15.1）。画面・ViewModel は PostHog や Firebase Analytics を直接呼ばず、ここだけを使う。
 * どのメソッドも例外を投げない。送信の失敗は窓口の中で握りつぶす（要件 15.9）。
 */
interface AnalyticsFacade {
    /** イベントを、浄化してから PostHog と Firebase Analytics の両方へ送る。 */
    fun logEvent(name: EventName, params: Map<String, ParamValue> = emptyMap())

    /** 画面表示を PostHog にだけ送る（iOS と同じ。LoggingService.swift:47-50）。 */
    fun logScreen(name: ScreenName)

    /**
     * クラッシュせずに失敗した処理を、発生箇所つきで記録する（要件 15.8・タスク 4.2）。
     * - 分析イベント `error_occurred`（`error_category`・`error_description`・`error_context`）を両方へ送る
     * - 分類が `system_error`・`business_error` なら、Crashlytics にも非致命エラーとして記録する
     *
     * [context] は発生箇所で、`クラス名.メソッド名[.段階]`（例：`HomeViewModel.fetchPosts`）の形にする。
     * 投稿の変換の失敗（1 件飛ばし）はここへ渡さず、[logPostDecodeFailed] を使う（Crashlytics へ送らないため）。
     */
    fun logError(error: AppError, context: String)

    /** 分析上のユーザーを uid だけで識別する（要件 15.5）。null（または空の uid）で識別を解除する（要件 15.7）。 */
    fun setUserId(uid: Uid?)
}
