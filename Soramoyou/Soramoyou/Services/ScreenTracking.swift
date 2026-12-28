//
//  ScreenTracking.swift
//  Soramoyou
//
//  PostHog の `$screen_name` に、人が読める画面名を入れる仕組み ⭐️
//
//  ■ なぜ要るか
//  PostHog の iOS SDK は、怒りタップ（`$rageclick`）や自動計測のタップ（`$autocapture`）に、
//  その時いちばん上にある UIViewController の型名を `$screen_name` として入れる。
//  SwiftUI だとこれが `PresentationHostingController<AnyView>` のような内部の型名になり、
//  どの画面で起きたのかが分からない。しかも手で `screen()` を呼んでも、これらのイベントでは上書きされない
//  （SDK は呼び出し側が入れた `$screen_name` を優先するため）。
//  そこで、送る直前のフック（`beforeSend`）で、今見えている画面の名前に付け替える。
//
//  ■ 画面名の決まり
//  - 名前は英語の短い固定名（スネークケース）。一覧はこのファイルの `AppScreen` だけで、勝手に増やさない。
//  - モーダルの小さなシート（共有・ピッカー・地図など）は「親画面.シート名」（例: `post_detail.share`）。
//    単独の画面として意味があるもの（図鑑・設定など）は、モーダルで出しても自分の名前（`zukan`）。
//  - 日本語の対応表は docs/analytics-screen-names.md。名前を足す・変えるときは必ず両方を変える。
//

import Foundation
import SwiftUI

// MARK: - 画面名の一覧（固定）

/// PostHog の `$screen_name` に入れる画面名（固定の一覧・日本語の対応表は docs/analytics-screen-names.md）
enum AppScreen: String, CaseIterable {
    // タブ（ログイン済み）
    case home
    case gallery
    case post
    case skyGaze = "sky_gaze"
    case profile
    /// 検索（ギャラリーの虫めがねから全面の画面で開く。以前はタブだった）
    case search

    // タブ（ゲスト）
    case guestHome = "guest_home"
    case guestSkyGaze = "guest_sky_gaze"
    case guestSearch = "guest_search"
    case guestSignupPrompt = "guest_signup_prompt"

    // 入口・案内
    case welcome
    case login
    case signUp = "sign_up"
    case onboarding
    case whatsNew = "whats_new"

    // 撮る・投稿する
    case camera
    case edit
    case postInfo = "post_info"
    case skyStitch = "sky_stitch"
    case drafts

    // 投稿を見る
    case postDetail = "post_detail"
    case myPostDetail = "my_post_detail"
    case tagDetail = "tag_detail"
    case reactedUsers = "reacted_users"

    // 集める・振り返る
    case zukan
    case favorites
    case userFavorites = "user_favorites"
    case skyCalendar = "sky_calendar"
    case userSkyCalendar = "user_sky_calendar"

    // 人
    case userProfile = "user_profile"
    case followers
    case following
    case profileEdit = "profile_edit"

    // 設定まわり
    case settings
    case editToolsSettings = "edit_tools_settings"
    case feedback
    case widgetGuide = "widget_guide"

    // そらとも（中の画面は SoratomoScreen が別に記録する）
    case soratomo

    // モーダル（親画面.シート名）
    case postDetailShare = "post_detail.share"
    case postDetailShareCard = "post_detail.share_card"
    case postDetailPhotoViewer = "post_detail.photo_viewer"
    case myPostDetailShare = "my_post_detail.share"
    case editSkyMotion = "edit.sky_motion"
    case editLivingSky = "edit.living_sky"
    case editPersonalDefault = "edit.personal_default"
    case postInfoMusicPicker = "post_info.music_picker"
    case postInfoMap = "post_info.map"
    case settingsPrivacyPolicy = "settings.privacy_policy"
    case settingsTerms = "settings.terms"
}

// MARK: - 今見えている画面の管理

/// 今見えている画面を覚えておく係 ⭐️
///
/// 画面が見えたら積み、消えたら取り除く。いちばん後に積まれた画面を「今の画面」とする。
/// シートを閉じたら、下にあった親画面が「今の画面」に戻る。
/// SwiftUI では、画面を切り替えたときに「新しい画面が見えた」と「古い画面が消えた」の順番が決まっていないので、
/// どちらの順でも同じ結果になるよう、画面ごとに id を持たせて取り除く。
/// 送る直前のフック（PostHog の SDK の裏の処理の列）からも読むので、鍵をかけて読み書きする。
final class ScreenTracker {
    static let shared = ScreenTracker()

    private let lock = NSLock()
    /// 見えている画面（後ろほど上）
    private var entries: [(id: UUID, screen: AppScreen)] = []
    /// 最後に `$screen` として記録した画面（同じ画面を続けて記録しないため）
    private var lastReported: AppScreen?

    /// 今の画面（どの画面も見えていなければ nil）
    var current: AppScreen? {
        lock.lock()
        defer { lock.unlock() }
        return entries.last?.screen
    }

    /// 画面が見えた
    /// - Returns: `$screen` として記録すべき画面（今の画面が変わったときだけ。変わらなければ nil）
    func appear(id: UUID, screen: AppScreen) -> AppScreen? {
        lock.lock()
        defer { lock.unlock() }
        // 同じ画面の「見えた」が続けて来ても積み直さない（SwiftUI の onAppear は複数回来ることがある）
        if !entries.contains(where: { $0.id == id }) {
            entries.append((id, screen))
        }
        return reportIfChanged()
    }

    /// 画面が消えた
    /// - Returns: `$screen` として記録すべき画面（下にあった画面に戻ったときなど。変わらなければ nil）
    func disappear(id: UUID) -> AppScreen? {
        lock.lock()
        defer { lock.unlock() }
        entries.removeAll { $0.id == id }
        return reportIfChanged()
    }

    /// 今の画面が前に記録した画面と違えば、それを返して覚え直す（鍵をかけた中で呼ぶ）
    private func reportIfChanged() -> AppScreen? {
        // 何も見えていない瞬間（切り替えの途中）は記録しない。前に記録した画面も忘れない
        guard let top = entries.last?.screen, top != lastReported else { return nil }
        lastReported = top
        return top
    }
}

// MARK: - 画面に付ける印

/// 画面に名前を付けて記録する（`.trackScreen(.zukan)` のように使う）
private struct ScreenTrackingModifier: ViewModifier {
    let screen: AppScreen
    /// この画面の id（同じ名前の画面が重なっても区別するため）
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear {
                if let reported = ScreenTracker.shared.appear(id: id, screen: screen) {
                    LoggingService.shared.logScreen(reported.rawValue)
                }
            }
            .onDisappear {
                if let reported = ScreenTracker.shared.disappear(id: id) {
                    LoggingService.shared.logScreen(reported.rawValue)
                }
            }
    }
}

extension View {
    /// この画面の名前を PostHog に記録する（`$screen` と、以降のイベントの `$screen_name`）
    /// - Parameter screen: 画面名（`AppScreen` の固定の一覧から選ぶ）
    func trackScreen(_ screen: AppScreen) -> some View {
        modifier(ScreenTrackingModifier(screen: screen))
    }
}

// MARK: - 送る直前の付け替え

/// 送る直前に `$screen_name` を今の画面名に付け替える決まり（純粋な関数だけ）⭐️
enum ScreenNameStamper {
    /// SDK の自動計測が型名を入れてくるイベント（元の値は `raw_screen_name` に残す）
    static let autocaptureEvents: Set<String> = ["$autocapture", "$rageclick"]

    /// 付け替えたあとのプロパティ
    /// - Parameters:
    ///   - event: イベント名
    ///   - properties: 元のプロパティ
    ///   - currentScreen: 今の画面（分からなければ nil＝何も変えない）
    /// - Returns: 付け替えたプロパティ
    static func stamped(event: String, properties: [String: Any], currentScreen: AppScreen?) -> [String: Any] {
        // `$screen` は自分の名前を持っている。セッションリプレイの記録（`$snapshot`）には触らない
        guard let currentScreen, event != "$screen", event != "$snapshot" else { return properties }
        var result = properties
        if autocaptureEvents.contains(event),
           let raw = properties["$screen_name"] as? String,
           raw != currentScreen.rawValue
        {
            // 元の型名も調べものに使えるよう残す（画面の特定には使わない）
            result["raw_screen_name"] = raw
        }
        result["$screen_name"] = currentScreen.rawValue
        return result
    }
}
