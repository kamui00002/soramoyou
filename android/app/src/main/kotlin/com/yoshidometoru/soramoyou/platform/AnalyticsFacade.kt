// ⭐️ 分析イベントの単一の送信窓口の型（タスク 4.1・要件 15.1・15.2・15.4・15.5）
package com.yoshidometoru.soramoyou.platform

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.Uid

/**
 * 分析イベントの名前。iOS 版の実際の文字列をそのまま使う（設計書「分析イベント一覧」）。
 *
 * コンストラクタを private にして、下の定数（[entries] の 6 つ）しか作れないようにしている。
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

        /** 送ってよいイベント名の全て。 */
        val entries: List<EventName> =
            listOf(
                POST_COMPLETED, ERROR_OCCURRED, RETRY_OPERATION, POST_DECODE_FAILED, MUSIC_PLAYED, MUSIC_PLAY_FAILED,
                GALLERY_FILTER_SELECTED, GALLERY_SORT_CHANGED, GALLERY_COLOR_SEARCHED, GALLERY_SHUFFLE_TOGGLED, GALLERY_LAYOUT_TOGGLED,
                RANKING_LOADED, TAG_DETAIL_OPENED, DAILY_PICK_SHOWN, DAILY_PICK_TAPPED, DAILY_PICK_UNAVAILABLE,
                SKY_CALENDAR_VIEWED, STREAK_CHIP_TAPPED, SKY_ZUKAN_VIEWED,
            )
    }
}

/**
 * PostHog に送る画面名。iOS 版が計測している画面のうちの 9 つだけ（設計書「画面名」・Q10）。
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

        /** 送ってよい画面名の全て。 */
        val entries: List<ScreenName> = listOf(HOME, POST, EDIT, PROFILE, GALLERY, SEARCH, TAG_DETAIL, SKY_CALENDAR, SKY_ZUKAN)
    }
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
