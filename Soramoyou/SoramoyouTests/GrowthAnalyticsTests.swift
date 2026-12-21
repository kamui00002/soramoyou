//
//  GrowthAnalyticsTests.swift
//  SoramoyouTests
//
//  Sprint 1 の計測イベント 12 個（GrowthAnalytics）のテスト ⭐️
//
//  期待値は 12/14 確定版の表（Android と共通の名前）を写したもの。
//  名前を変えると Android と揃わなくなるので、ここの文字列は表が変わったときだけ変えること。
//

import AppTrackingTransparency
@testable import Soramoyou
import XCTest

final class GrowthAnalyticsTests: XCTestCase {
    // MARK: - 12 イベントの名前とプロパティ

    /// 確定版の表の 12 イベント（1 つずつ値を入れた例）と、期待する名前・プロパティ
    private let table: [(event: GrowthEvent, name: String, parameters: [String: SoratomoAnalyticsValue])] = [
        (.firstPostCompleted, "first_post_completed", [:]),
        (
            .postCompleted(isFirst: true, openDayCount: 3), "post_completed",
            ["is_first": .bool(true), "open_day_count": .int(3)]
        ),
        (.tomorrowCardShown, "tomorrow_card_shown", [:]),
        (.tomorrowCardTapped, "tomorrow_card_tapped", [:]),
        (.zukanViewed, "zukan_viewed", [:]),
        (.paywallViewed(source: .zukan), "paywall_viewed", ["source": .value("zukan")]),
        (.purchaseCompleted, "purchase_completed", [:]),
        (.purchaseResult(.cancelled), "purchase_result", ["result": .value("cancelled")]),
        (.adShown(type: .banner), "ad_shown", ["type": .value("banner")]),
        (.adRewardCompleted, "ad_reward_completed", [:]),
        (.notificationOptinResult(.granted), "notification_optin_result", ["result": .value("granted")]),
        (.attResult(.restricted), "att_result", ["result": .value("restricted")]),
    ]

    func testTwelveEventsHaveFixedNamesAndParameters() {
        XCTAssertEqual(table.count, 12)
        for row in table {
            XCTAssertEqual(row.event.name, row.name)
            XCTAssertEqual(row.event.parameters, row.parameters, "\(row.name) のプロパティが表と違う")
        }
        // 名前は重複せず、定数の一覧と同じ
        XCTAssertEqual(Set(table.map(\.name)).count, 12)
        XCTAssertEqual(Set(GrowthEventName.all), Set(table.map(\.name)))
        XCTAssertEqual(GrowthEventName.all.count, 12)
    }

    // MARK: - 投稿詳細の読み込み（PR #305 で追加した 2 個）

    func testPostDetailLoadEvents() {
        XCTAssertEqual(
            GrowthEvent.postDetailLoadFailed(target: .comments, errorType: .notFound).name,
            "post_detail_load_failed"
        )
        XCTAssertEqual(
            GrowthEvent.postDetailLoadFailed(target: .comments, errorType: .notFound).parameters,
            ["target": .value("comments"), "error_type": .value("not_found")]
        )
        XCTAssertEqual(GrowthEvent.postDetailReloadTapped(target: .author).name, "post_detail_reload_tapped")
        XCTAssertEqual(GrowthEvent.postDetailReloadTapped(target: .author).parameters, ["target": .value("author")])
        XCTAssertEqual(PostDetailLoadTarget.allCases.map(\.rawValue), ["author", "comments"])
        // Android と揃える 12 個の一覧には入れない（iOS だけの調査用）
        XCTAssertFalse(GrowthEventName.all.contains("post_detail_load_failed"))
        XCTAssertFalse(GrowthEventName.all.contains("post_detail_reload_tapped"))
    }

    // MARK: - 値の一覧（Android と揃える）

    func testEnumValuesMatchSpec() {
        XCTAssertEqual(PaywallSource.allCases.map(\.rawValue), ["zukan", "settings", "share"])
        XCTAssertEqual(PurchaseResult.allCases.map(\.rawValue), ["completed", "failed", "restored", "cancelled"])
        XCTAssertEqual(AdType.allCases.map(\.rawValue), ["interstitial", "rewarded", "banner"])
        XCTAssertEqual(NotificationOptinResult.allCases.map(\.rawValue), ["granted", "denied"])
        XCTAssertEqual(ATTResult.allCases.map(\.rawValue), ["authorized", "denied", "restricted"])
    }

    func testNotificationOptinResultFromGranted() {
        XCTAssertEqual(NotificationOptinResult(granted: true), .granted)
        XCTAssertEqual(NotificationOptinResult(granted: false), .denied)
    }

    func testATTResultFromStatus() {
        XCTAssertEqual(ATTResult(status: .authorized), .authorized)
        XCTAssertEqual(ATTResult(status: .denied), .denied)
        XCTAssertEqual(ATTResult(status: .restricted), .restricted)
        // まだ決まっていないときは値にしない（＝送らない）
        XCTAssertNil(ATTResult(status: .notDetermined))
    }

    // MARK: - 送る窓口

    /// 送ったものを記録する
    private final class Recorder {
        var sent: [(name: String, parameters: [String: Any]?)] = []
        var send: GrowthAnalytics.Sender {
            { [unowned self] name, parameters in sent.append((name, parameters)) }
        }
    }

    func testEventsWithoutPropertiesSendNil() {
        let recorder = Recorder()
        GrowthAnalytics.logZukanViewed(send: recorder.send)
        GrowthAnalytics.logTomorrowCardShown(send: recorder.send)
        GrowthAnalytics.logTomorrowCardTapped(send: recorder.send)
        GrowthAnalytics.logAdRewardCompleted(send: recorder.send)
        GrowthAnalytics.logFirstPostCompleted(send: recorder.send)
        XCTAssertEqual(
            recorder.sent.map(\.name),
            ["zukan_viewed", "tomorrow_card_shown", "tomorrow_card_tapped", "ad_reward_completed", "first_post_completed"]
        )
        XCTAssertTrue(recorder.sent.allSatisfy { $0.parameters == nil })
    }

    func testPaywallAndAdSendProperties() {
        let recorder = Recorder()
        GrowthAnalytics.logPaywallViewed(source: .share, send: recorder.send)
        GrowthAnalytics.logAdShown(type: .interstitial, send: recorder.send)
        GrowthAnalytics.logNotificationOptinResult(granted: false, send: recorder.send)
        XCTAssertEqual(recorder.sent.map(\.name), ["paywall_viewed", "ad_shown", "notification_optin_result"])
        XCTAssertEqual(recorder.sent[0].parameters?["source"] as? String, "share")
        XCTAssertEqual(recorder.sent[1].parameters?["type"] as? String, "interstitial")
        XCTAssertEqual(recorder.sent[2].parameters?["result"] as? String, "denied")
    }

    /// 成功のときだけ purchase_completed も届く
    func testPurchaseResultAlsoSendsPurchaseCompletedOnlyOnSuccess() {
        let recorder = Recorder()
        GrowthAnalytics.logPurchaseResult(.completed, send: recorder.send)
        XCTAssertEqual(recorder.sent.map(\.name), ["purchase_result", "purchase_completed"])
        XCTAssertEqual(recorder.sent[0].parameters?["result"] as? String, "completed")

        for result in [PurchaseResult.failed, .restored, .cancelled] {
            let other = Recorder()
            GrowthAnalytics.logPurchaseResult(result, send: other.send)
            XCTAssertEqual(other.sent.map(\.name), ["purchase_result"], "\(result) で purchase_completed が出た")
            XCTAssertEqual(other.sent[0].parameters?["result"] as? String, result.rawValue)
        }
    }

    func testATTResultIsNotSentWhenNotDetermined() {
        let recorder = Recorder()
        XCTAssertFalse(GrowthAnalytics.logATTResult(status: .notDetermined, send: recorder.send))
        XCTAssertTrue(recorder.sent.isEmpty)

        XCTAssertTrue(GrowthAnalytics.logATTResult(status: .authorized, send: recorder.send))
        XCTAssertEqual(recorder.sent.map(\.name), ["att_result"])
        XCTAssertEqual(recorder.sent[0].parameters?["result"] as? String, "authorized")
    }

    /// 既存の post_completed に足すのは is_first と open_day_count の 2 つだけ
    func testPostCompletedParameters() {
        let parameters = GrowthAnalytics.postCompletedParameters(isFirst: false, openDayCount: 12)
        XCTAssertEqual(Set(parameters.keys), ["is_first", "open_day_count"])
        XCTAssertEqual(parameters["is_first"] as? Bool, false)
        XCTAssertEqual(parameters["open_day_count"] as? Int, 12)
    }

    // MARK: - 初めての投稿の判定

    private struct CountError: Error {}

    func testFirstPostWhenServerCountIsOne() async {
        let isFirst = await FirstPostDecision.isFirstPost(
            isReedit: false, hasPostedOnThisDevice: false, countOwnPosts: { 1 }
        )
        XCTAssertTrue(isFirst)
    }

    func testNotFirstPostWhenServerCountIsMoreThanOne() async {
        let isFirst = await FirstPostDecision.isFirstPost(
            isReedit: false, hasPostedOnThisDevice: false, countOwnPosts: { 5 }
        )
        XCTAssertFalse(isFirst)
    }

    /// 再編集・この端末で投稿済みのときは数えに行かない
    func testReeditOrPostedOnThisDeviceSkipsCounting() async {
        var calls = 0
        let reedit = await FirstPostDecision.isFirstPost(
            isReedit: true, hasPostedOnThisDevice: false, countOwnPosts: { calls += 1; return 1 }
        )
        let posted = await FirstPostDecision.isFirstPost(
            isReedit: false, hasPostedOnThisDevice: true, countOwnPosts: { calls += 1; return 1 }
        )
        XCTAssertFalse(reedit)
        XCTAssertFalse(posted)
        XCTAssertEqual(calls, 0)
    }

    /// 数えるのに失敗したら「初めて」とは数えない
    func testCountFailureIsNotFirst() async {
        let isFirst = await FirstPostDecision.isFirstPost(
            isReedit: false, hasPostedOnThisDevice: false, countOwnPosts: { throw CountError() }
        )
        XCTAssertFalse(isFirst)
    }

    // MARK: - アプリを開いた日数

    private var defaults: UserDefaults!
    private let suiteName = "GrowthAnalyticsTests.openDay"
    /// 東京（UTC+9・夏時間なし）。日付の区切りを決めて確かめるため固定する
    private let tokyo = TimeZone(secondsFromGMT: 9 * 60 * 60) ?? .current

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        super.tearDown()
    }

    /// 東京の時刻で日時を作る
    private func date(_ text: String) throws -> Date {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = tokyo
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return try XCTUnwrap(formatter.date(from: text))
    }

    func testOpenDayCountStartsAtZero() {
        XCTAssertEqual(AppOpenDayCounter(defaults: defaults).count, 0)
    }

    /// 同じ日に何度開いても 1 日
    func testSameDayCountsOnce() throws {
        let counter = AppOpenDayCounter(defaults: defaults)
        XCTAssertEqual(counter.recordOpen(now: try date("2026-12-20 08:00"), timeZone: tokyo), 1)
        XCTAssertEqual(counter.recordOpen(now: try date("2026-12-20 12:30"), timeZone: tokyo), 1)
        XCTAssertEqual(counter.recordOpen(now: try date("2026-12-20 23:59"), timeZone: tokyo), 1)
        XCTAssertEqual(counter.count, 1)
    }

    /// 開いた日だけ数える（開かなかった日は増えない＝カレンダーの日数ではない）
    func testCountsOpenedDaysNotCalendarDays() throws {
        let counter = AppOpenDayCounter(defaults: defaults)
        counter.recordOpen(now: try date("2026-12-01 09:00"), timeZone: tokyo)
        counter.recordOpen(now: try date("2026-12-02 09:00"), timeZone: tokyo)
        // 12/3〜12/9 は開いていない
        XCTAssertEqual(counter.recordOpen(now: try date("2026-12-10 09:00"), timeZone: tokyo), 3)
    }

    /// 0 時をまたいだら別の日
    func testMidnightStartsNewDay() throws {
        let counter = AppOpenDayCounter(defaults: defaults)
        counter.recordOpen(now: try date("2026-12-20 23:59"), timeZone: tokyo)
        XCTAssertEqual(counter.recordOpen(now: try date("2026-12-21 00:00"), timeZone: tokyo), 2)
    }

    /// 端末に残る（アプリを再起動しても続きから数える）
    func testCountPersistsAcrossInstances() throws {
        AppOpenDayCounter(defaults: defaults).recordOpen(now: try date("2026-12-20 09:00"), timeZone: tokyo)
        let reopened = AppOpenDayCounter(defaults: defaults)
        XCTAssertEqual(reopened.count, 1)
        XCTAssertEqual(reopened.recordOpen(now: try date("2026-12-21 09:00"), timeZone: tokyo), 2)
    }
}
