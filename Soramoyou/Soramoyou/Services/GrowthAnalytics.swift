//
//  GrowthAnalytics.swift
//  Soramoyou
//
//  成長施策（Sprint 1）の計測イベント 12 個を型で表す ⭐️
//
//  ■ 名前の決まり（12/14 確定版）
//  イベント名・プロパティ名・値は Android 版と揃えるため、ここに書いた文字列から変えない。
//  文字列はこのファイルの `GrowthEventName` / `GrowthPropertyName` と各列挙の `rawValue` にだけ書き、
//  呼び出し側では文字列を直接書かない（名前の定義は 1 か所）。
//  変えるときは GrowthAnalyticsTests の期待値と、Android 側の同じ定数も同時に変えること。
//
//  ■ 送り方
//  既存の計測の窓口（`LoggingService.logEvent`）から送るので、Firebase Analytics と PostHog の両方に届く
//  （SoratomoAnalytics と同じ作り）。自由な文字列を入れる口は作らない（PII を入れないため）。
//

import AppTrackingTransparency
import Foundation

// MARK: - イベント名（1 か所にまとめる）

/// Sprint 1 で足した計測イベントの名前（Android と共通）
enum GrowthEventName {
    /// 初めての投稿が完了した時（1 人 1 回）
    static let firstPostCompleted = "first_post_completed"
    /// 投稿完了ごと（既存イベント。`is_first` / `open_day_count` を足した）
    static let postCompleted = "post_completed"
    /// 「明日の空」カードを表示した時
    static let tomorrowCardShown = "tomorrow_card_shown"
    /// 「明日の空」カードをタップした時
    static let tomorrowCardTapped = "tomorrow_card_tapped"
    /// 図鑑を開いた時
    static let zukanViewed = "zukan_viewed"
    /// 課金画面を表示した時
    static let paywallViewed = "paywall_viewed"
    /// 購入に成功した時だけ
    static let purchaseCompleted = "purchase_completed"
    /// 購入の結果（成功・失敗・復元・キャンセル）
    static let purchaseResult = "purchase_result"
    /// 広告を表示した時
    static let adShown = "ad_shown"
    /// リワード広告を最後まで見た時
    static let adRewardCompleted = "ad_reward_completed"
    /// 通知許可のダイアログの答え
    static let notificationOptinResult = "notification_optin_result"
    /// ATT（トラッキング許可）のダイアログの答え
    static let attResult = "att_result"

    /// 投稿詳細で、投稿者・コメントの読み込みに失敗した（Sprint 1 の追加・PR #305）
    static let postDetailLoadFailed = "post_detail_load_failed"
    /// 投稿詳細の「再読み込み」ボタンを押した（Sprint 1 の追加・PR #305）
    static let postDetailReloadTapped = "post_detail_reload_tapped"

    /// Android と揃える 12 個すべて（テストで重複・取りこぼしを確かめるため）
    static let all: [String] = [
        firstPostCompleted, postCompleted, tomorrowCardShown, tomorrowCardTapped,
        zukanViewed, paywallViewed, purchaseCompleted, purchaseResult,
        adShown, adRewardCompleted, notificationOptinResult, attResult,
    ]
}

/// Sprint 1 で足した計測プロパティの名前（Android と共通）
enum GrowthPropertyName {
    /// `post_completed`: 初めての投稿か
    static let isFirst = "is_first"
    /// `post_completed`: アプリを開いた日数（カレンダーの日数ではない）
    static let openDayCount = "open_day_count"
    /// `paywall_viewed`: どこから課金画面を開いたか
    static let source = "source"
    /// `purchase_result` / `notification_optin_result` / `att_result`: 結果
    static let result = "result"
    /// `ad_shown`: 広告の種類
    static let type = "type"
    /// `post_detail_load_failed` / `post_detail_reload_tapped`: 何の読み込みか（author / comments）
    static let target = "target"
    /// `post_detail_load_failed`: エラーの種類（network / timeout / not_found / unknown）。エラー文そのものは送らない
    static let errorType = "error_type"
}

// MARK: - プロパティの値（列挙の値だけ）

/// `paywall_viewed` の `source`
enum PaywallSource: String, CaseIterable {
    case zukan, settings, share
}

/// `purchase_result` の `result`
enum PurchaseResult: String, CaseIterable {
    case completed, failed, restored, cancelled
}

/// `ad_shown` の `type`
enum AdType: String, CaseIterable {
    case interstitial, rewarded, banner
}

/// `notification_optin_result` の `result`
enum NotificationOptinResult: String, CaseIterable {
    case granted, denied

    /// 通知許可ダイアログの答え（許可されたか）から値を決める
    init(granted: Bool) {
        self = granted ? .granted : .denied
    }
}

/// `att_result` の `result`
enum ATTResult: String, CaseIterable {
    case authorized, denied, restricted

    /// ATT の状態から値を決める。まだ決まっていない（notDetermined）・未知の状態は nil（＝送らない）
    init?(status: ATTrackingManager.AuthorizationStatus) {
        switch status {
        case .authorized: self = .authorized
        case .denied: self = .denied
        case .restricted: self = .restricted
        case .notDetermined: return nil
        @unknown default: return nil
        }
    }
}

/// `post_detail_load_failed` / `post_detail_reload_tapped` の `target`
enum PostDetailLoadTarget: String, CaseIterable {
    /// 投稿者（公開プロフィール）
    case author
    /// コメント一覧（最初のページ）
    case comments
}

// MARK: - イベント

/// Sprint 1 の計測イベント（名前とプロパティの組を型で決める）
enum GrowthEvent: Equatable {
    case firstPostCompleted
    case postCompleted(isFirst: Bool, openDayCount: Int)
    case tomorrowCardShown
    case tomorrowCardTapped
    case zukanViewed
    case paywallViewed(source: PaywallSource)
    case purchaseCompleted
    case purchaseResult(PurchaseResult)
    case adShown(type: AdType)
    case adRewardCompleted
    case notificationOptinResult(NotificationOptinResult)
    case attResult(ATTResult)
    case postDetailLoadFailed(target: PostDetailLoadTarget, errorType: LoadErrorType)
    case postDetailReloadTapped(target: PostDetailLoadTarget)

    /// イベント名
    var name: String {
        switch self {
        case .firstPostCompleted: GrowthEventName.firstPostCompleted
        case .postCompleted: GrowthEventName.postCompleted
        case .tomorrowCardShown: GrowthEventName.tomorrowCardShown
        case .tomorrowCardTapped: GrowthEventName.tomorrowCardTapped
        case .zukanViewed: GrowthEventName.zukanViewed
        case .paywallViewed: GrowthEventName.paywallViewed
        case .purchaseCompleted: GrowthEventName.purchaseCompleted
        case .purchaseResult: GrowthEventName.purchaseResult
        case .adShown: GrowthEventName.adShown
        case .adRewardCompleted: GrowthEventName.adRewardCompleted
        case .notificationOptinResult: GrowthEventName.notificationOptinResult
        case .attResult: GrowthEventName.attResult
        case .postDetailLoadFailed: GrowthEventName.postDetailLoadFailed
        case .postDetailReloadTapped: GrowthEventName.postDetailReloadTapped
        }
    }

    /// プロパティ（値は列挙の値・数値・真偽値だけ。SoratomoAnalyticsValue を流用する）
    var parameters: [String: SoratomoAnalyticsValue] {
        switch self {
        case .firstPostCompleted, .tomorrowCardShown, .tomorrowCardTapped,
             .zukanViewed, .purchaseCompleted, .adRewardCompleted:
            [:]
        case let .postCompleted(isFirst, openDayCount):
            [
                GrowthPropertyName.isFirst: .bool(isFirst),
                GrowthPropertyName.openDayCount: .int(openDayCount),
            ]
        case let .paywallViewed(source):
            [GrowthPropertyName.source: .value(source.rawValue)]
        case let .purchaseResult(result):
            [GrowthPropertyName.result: .value(result.rawValue)]
        case let .adShown(type):
            [GrowthPropertyName.type: .value(type.rawValue)]
        case let .notificationOptinResult(result):
            [GrowthPropertyName.result: .value(result.rawValue)]
        case let .attResult(result):
            [GrowthPropertyName.result: .value(result.rawValue)]
        case let .postDetailLoadFailed(target, errorType):
            [
                GrowthPropertyName.target: .value(target.rawValue),
                GrowthPropertyName.errorType: .value(errorType.rawValue),
            ]
        case let .postDetailReloadTapped(target):
            [GrowthPropertyName.target: .value(target.rawValue)]
        }
    }

    /// `LoggingService.logEvent` に渡す形（プロパティが無いときは nil）
    var loggingParameters: [String: Any]? {
        let parameters = parameters
        return parameters.isEmpty ? nil : parameters.mapValues(\.loggingValue)
    }
}

// MARK: - 送る窓口

/// Sprint 1 の計測を送る窓口 ⭐️
///
/// 画面や機能がまだ無いイベント（明日の空カード・課金画面・購入・リワード広告・全画面広告）も、
/// 作ったときに 1 行で呼べるよう関数だけ用意してある。
enum GrowthAnalytics {
    /// 送り先（`LoggingService.logEvent` と同じ形）
    typealias Sender = (_ name: String, _ parameters: [String: Any]?) -> Void

    /// 既定の送り先（Firebase Analytics と PostHog の両方に届く）
    static let defaultSender: Sender = { name, parameters in
        LoggingService.shared.logEvent(name, parameters: parameters)
    }

    /// イベントを送る
    /// - Parameters:
    ///   - event: 送るイベント
    ///   - send: 送り先（テストでは記録用の関数を渡す）
    static func log(_ event: GrowthEvent, send: Sender = defaultSender) {
        send(event.name, event.loggingParameters)
    }

    // MARK: 投稿

    /// 初めての投稿が完了した（`post_completed` の `is_first` が true のときだけ呼ぶ）
    static func logFirstPostCompleted(send: Sender = defaultSender) {
        log(.firstPostCompleted, send: send)
    }

    /// 既存の `post_completed` に足すプロパティ（`is_first` / `open_day_count`）
    ///
    /// `post_completed` は既存のイベントで、`is_reedit` や `photo_source` など多くの属性を持っている。
    /// それらを壊さないよう、イベントを別に送るのではなく、既存の属性にこの 2 つを足して送る。
    static func postCompletedParameters(isFirst: Bool, openDayCount: Int) -> [String: Any] {
        GrowthEvent.postCompleted(isFirst: isFirst, openDayCount: openDayCount).loggingParameters ?? [:]
    }

    // MARK: 明日の空カード（カードは未実装。関数だけ）

    /// 「明日の空」カードを表示した
    static func logTomorrowCardShown(send: Sender = defaultSender) {
        log(.tomorrowCardShown, send: send)
    }

    /// 「明日の空」カードをタップした
    static func logTomorrowCardTapped(send: Sender = defaultSender) {
        log(.tomorrowCardTapped, send: send)
    }

    // MARK: 図鑑

    /// 図鑑を開いた
    static func logZukanViewed(send: Sender = defaultSender) {
        log(.zukanViewed, send: send)
    }

    // MARK: 課金（課金画面・購入は未実装。関数だけ）

    /// 課金画面を表示した
    static func logPaywallViewed(source: PaywallSource, send: Sender = defaultSender) {
        log(.paywallViewed(source: source), send: send)
    }

    /// 購入の結果を送る。成功（completed）のときは `purchase_completed` も合わせて送る
    ///
    /// `purchase_completed` は「購入成功時のみ」のイベントなので、呼び出し側で 2 回呼び分けなくて済むよう
    /// ここで一緒に送る（成功時は purchase_result → purchase_completed の順に 2 つ届く）。
    static func logPurchaseResult(_ result: PurchaseResult, send: Sender = defaultSender) {
        log(.purchaseResult(result), send: send)
        if result == .completed {
            log(.purchaseCompleted, send: send)
        }
    }

    // MARK: 広告

    /// 広告を表示した（バナーは AdMob が表示を記録したとき＝自動更新のたびにも届く）
    static func logAdShown(type: AdType, send: Sender = defaultSender) {
        log(.adShown(type: type), send: send)
    }

    /// リワード広告を最後まで見た（リワード広告は未実装。関数だけ）
    static func logAdRewardCompleted(send: Sender = defaultSender) {
        log(.adRewardCompleted, send: send)
    }

    // MARK: 許可ダイアログ

    /// 通知許可のダイアログに答えた（ダイアログを実際に出したときだけ呼ぶ）
    static func logNotificationOptinResult(granted: Bool, send: Sender = defaultSender) {
        log(.notificationOptinResult(NotificationOptinResult(granted: granted)), send: send)
    }

    /// ATT のダイアログに答えた（ダイアログを実際に出したときだけ呼ぶ）。
    /// 答えが notDetermined のまま（ダイアログが出なかった等）のときは送らない
    /// - Returns: 送ったか
    @discardableResult
    static func logATTResult(status: ATTrackingManager.AuthorizationStatus, send: Sender = defaultSender) -> Bool {
        guard let result = ATTResult(status: status) else { return false }
        log(.attResult(result), send: send)
        return true
    }
}

// MARK: - 投稿詳細の読み込み

extension GrowthAnalytics {
    /// 投稿詳細で読み込みに失敗した（種類だけを送る。エラー文は送らない）
    static func logPostDetailLoadFailed(
        target: PostDetailLoadTarget,
        errorType: LoadErrorType,
        send: Sender = defaultSender
    ) {
        log(.postDetailLoadFailed(target: target, errorType: errorType), send: send)
    }

    /// 投稿詳細の「再読み込み」を押した
    static func logPostDetailReloadTapped(target: PostDetailLoadTarget, send: Sender = defaultSender) {
        log(.postDetailReloadTapped(target: target), send: send)
    }
}

// MARK: - 初めての投稿の判定

/// 「初めての投稿か」の決まり（`post_completed` の `is_first` と `first_post_completed`）⭐️
enum FirstPostDecision {
    /// 初めての投稿か
    ///
    /// - 再編集は投稿が増えないので常に false（問い合わせもしない）
    /// - この端末で投稿済み（`FirstPostCardRecord.hasPosted`）なら false（問い合わせもしない）
    /// - それ以外は、投稿を作ったあとにサーバーで自分の投稿を数え、ちょうど 1 件なら true
    ///   （別の端末・入れ直したアプリで既に投稿している人を「初めて」と数えないため）
    /// - 数えるのに失敗したら false（「初めて」を多く数えるより、取りこぼす方を選ぶ）
    /// - Parameters:
    ///   - isReedit: 再編集か
    ///   - hasPostedOnThisDevice: この端末で投稿済みか
    ///   - countOwnPosts: 自分の投稿を数える（投稿を作ったあとに呼ぶ）
    /// - Returns: 初めての投稿なら true
    static func isFirstPost(
        isReedit: Bool,
        hasPostedOnThisDevice: Bool,
        countOwnPosts: () async throws -> Int
    ) async -> Bool {
        guard !isReedit, !hasPostedOnThisDevice else { return false }
        do {
            return try await countOwnPosts() == 1
        } catch {
            // 計測のための問い合わせなので、失敗しても投稿は止めない。黙って捨てずログに残す
            print("⚠️ 初めての投稿かを数えられませんでした error=\(error.localizedDescription)")
            return false
        }
    }
}

// MARK: - アプリを開いた日数

/// アプリを開いた日数を数える係 ⭐️
///
/// 「インストールから何日目か」ではなく、「アプリを開いた日が何日あったか」を数える
/// （1 日に何回開いても 1、3 日開かなかった日があっても増えない）。
/// `post_completed` の `open_day_count` と、後で作る全画面広告を出すかの判定に使う。
/// 端末ごとの値（ログインしているアカウントには紐づけない）。日の区切りは端末の時刻帯の 0 時。
final class AppOpenDayCounter {
    static let shared = AppOpenDayCounter()

    /// 保存先
    private let defaults: UserDefaults
    /// 開いた日数を置く鍵
    static let countKey = "analytics.openDay.count"
    /// 最後に数えた日（"yyyy-MM-dd"）を置く鍵
    static let lastDayKey = "analytics.openDay.lastDay"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// これまでにアプリを開いた日数（まだ一度も数えていなければ 0）
    var count: Int {
        defaults.integer(forKey: Self.countKey)
    }

    /// アプリを開いたことを残す。同じ日に何度呼んでも 1 日として数える
    /// - Parameters:
    ///   - now: 今の時刻
    ///   - timeZone: 日の区切りに使う時刻帯
    /// - Returns: 今日を含めた、アプリを開いた日数
    @discardableResult
    func recordOpen(now: Date = Date(), timeZone: TimeZone = .current) -> Int {
        let today = FirstPostCardRules.dayKey(for: now, timeZone: timeZone)
        guard defaults.string(forKey: Self.lastDayKey) != today else {
            return count
        }
        let newCount = count + 1
        defaults.set(newCount, forKey: Self.countKey)
        defaults.set(today, forKey: Self.lastDayKey)
        return newCount
    }
}
