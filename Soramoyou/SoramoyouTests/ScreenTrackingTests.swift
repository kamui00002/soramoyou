//
//  ScreenTrackingTests.swift
//  SoramoyouTests
//
//  PostHog の画面名（AppScreen・ScreenTracker・ScreenNameStamper）と、
//  読み込みエラーの種類（LoadErrorType）のテスト ⭐️（Sprint 1・PR #305）
//

import FirebaseFirestore
@testable import Soramoyou
import XCTest

final class ScreenTrackingTests: XCTestCase {
    // MARK: - 画面名の一覧

    /// 名前はスネークケース（モーダルは「親.シート名」）で、重複しない
    func testScreenNamesAreSnakeCaseAndUnique() throws {
        let pattern = try NSRegularExpression(pattern: "^[a-z][a-z0-9_]*(\\.[a-z][a-z0-9_]*)?$")
        for screen in AppScreen.allCases {
            let name = screen.rawValue
            let range = NSRange(name.startIndex..., in: name)
            XCTAssertNotNil(pattern.firstMatch(in: name, range: range), "\(name) がスネークケースでない")
        }
        XCTAssertEqual(Set(AppScreen.allCases.map(\.rawValue)).count, AppScreen.allCases.count)
    }

    /// モーダルの親は、一覧にある画面名であること
    func testModalParentsAreKnownScreens() {
        let names = Set(AppScreen.allCases.map(\.rawValue))
        for screen in AppScreen.allCases where screen.rawValue.contains(".") {
            let parent = String(screen.rawValue.split(separator: ".")[0])
            XCTAssertTrue(names.contains(parent), "\(screen.rawValue) の親 \(parent) が一覧に無い")
        }
    }

    /// 依頼で例に挙がった名前が、その綴りで入っている
    func testRequestedExampleNames() {
        XCTAssertEqual(AppScreen.camera.rawValue, "camera")
        XCTAssertEqual(AppScreen.postDetail.rawValue, "post_detail")
        XCTAssertEqual(AppScreen.zukan.rawValue, "zukan")
        XCTAssertEqual(AppScreen.settings.rawValue, "settings")
    }

    // MARK: - 今見えている画面

    func testAppearReportsOnlyWhenTopChanges() {
        let tracker = ScreenTracker()
        let home = UUID()
        XCTAssertEqual(tracker.appear(id: home, screen: .home), .home)
        // 同じ画面の onAppear が重ねて来ても記録しない
        XCTAssertNil(tracker.appear(id: home, screen: .home))
        XCTAssertEqual(tracker.current, .home)
    }

    /// シートを閉じたら、下にあった親画面に戻る
    func testDismissingSheetRevealsParent() {
        let tracker = ScreenTracker()
        let detail = UUID()
        let share = UUID()
        _ = tracker.appear(id: detail, screen: .postDetail)
        XCTAssertEqual(tracker.appear(id: share, screen: .postDetailShare), .postDetailShare)
        XCTAssertEqual(tracker.disappear(id: share), .postDetail)
        XCTAssertEqual(tracker.current, .postDetail)
    }

    /// 切り替えで「新しい画面が見えた」が先に来ても、「古い画面が消えた」が先に来ても、結果は同じ
    func testSwitchOrderDoesNotMatter() {
        let appearFirst = ScreenTracker()
        let homeA = UUID()
        let galleryA = UUID()
        _ = appearFirst.appear(id: homeA, screen: .home)
        XCTAssertEqual(appearFirst.appear(id: galleryA, screen: .gallery), .gallery)
        XCTAssertNil(appearFirst.disappear(id: homeA))
        XCTAssertEqual(appearFirst.current, .gallery)

        let disappearFirst = ScreenTracker()
        let homeB = UUID()
        let galleryB = UUID()
        _ = disappearFirst.appear(id: homeB, screen: .home)
        // 何も見えていない瞬間は記録しない
        XCTAssertNil(disappearFirst.disappear(id: homeB))
        XCTAssertNil(disappearFirst.current)
        XCTAssertEqual(disappearFirst.appear(id: galleryB, screen: .gallery), .gallery)
        XCTAssertEqual(disappearFirst.current, .gallery)
    }

    /// 作り直し（消えてすぐ同じ画面が見えた）では、同じ名前を続けて記録しない
    func testRecreatingSameScreenDoesNotReportTwice() {
        let tracker = ScreenTracker()
        let first = UUID()
        _ = tracker.appear(id: first, screen: .home)
        _ = tracker.disappear(id: first)
        XCTAssertNil(tracker.appear(id: UUID(), screen: .home))
    }

    // MARK: - 送る直前の付け替え

    /// 怒りタップの内部の型名を、今の画面名に付け替える（元の型名は raw_screen_name に残す）
    func testRageClickScreenNameIsReplaced() {
        let result = ScreenNameStamper.stamped(
            event: "$rageclick",
            properties: ["$screen_name": "PresentationHostingController<AnyView>", "$touch_x": 10],
            currentScreen: .postDetail
        )
        XCTAssertEqual(result["$screen_name"] as? String, "post_detail")
        XCTAssertEqual(result["raw_screen_name"] as? String, "PresentationHostingController<AnyView>")
        XCTAssertEqual(result["$touch_x"] as? Int, 10)
    }

    /// 普通のイベントにも今の画面名を付ける（raw_screen_name は付けない）
    func testCustomEventGetsCurrentScreen() {
        let result = ScreenNameStamper.stamped(
            event: "post_completed",
            properties: ["$screen_name": "編集"],
            currentScreen: .postInfo
        )
        XCTAssertEqual(result["$screen_name"] as? String, "post_info")
        XCTAssertNil(result["raw_screen_name"])
    }

    /// `$screen` 自身・セッションリプレイ・画面が分からないときは変えない
    func testUntouchedCases() {
        let screen = ScreenNameStamper.stamped(
            event: "$screen", properties: ["$screen_name": "そらともタイムライン"], currentScreen: .soratomo
        )
        XCTAssertEqual(screen["$screen_name"] as? String, "そらともタイムライン")

        let snapshot = ScreenNameStamper.stamped(
            event: "$snapshot", properties: ["$screen_name": "X"], currentScreen: .home
        )
        XCTAssertEqual(snapshot["$screen_name"] as? String, "X")

        let unknown = ScreenNameStamper.stamped(
            event: "$rageclick", properties: ["$screen_name": "X"], currentScreen: nil
        )
        XCTAssertEqual(unknown["$screen_name"] as? String, "X")
        XCTAssertNil(unknown["raw_screen_name"])
    }

    // MARK: - 読み込みエラーの種類

    func testClassifyURLErrors() {
        XCTAssertEqual(LoadErrorType.classify(URLError(.notConnectedToInternet)), .network)
        XCTAssertEqual(LoadErrorType.classify(URLError(.networkConnectionLost)), .network)
        XCTAssertEqual(LoadErrorType.classify(URLError(.timedOut)), .timeout)
        XCTAssertNil(LoadErrorType.classify(URLError(.cancelled)), "取り消しはエラーとして数えない")
    }

    func testClassifyFirestoreErrors() {
        func firestore(_ code: Int) -> NSError {
            NSError(domain: FirestoreErrorDomain, code: code)
        }
        XCTAssertEqual(LoadErrorType.classify(firestore(FirestoreErrorCode.unavailable.rawValue)), .network)
        XCTAssertEqual(LoadErrorType.classify(firestore(FirestoreErrorCode.deadlineExceeded.rawValue)), .timeout)
        XCTAssertEqual(LoadErrorType.classify(firestore(FirestoreErrorCode.notFound.rawValue)), .notFound)
        XCTAssertEqual(LoadErrorType.classify(firestore(FirestoreErrorCode.permissionDenied.rawValue)), .unknown)
        XCTAssertNil(LoadErrorType.classify(firestore(FirestoreErrorCode.cancelled.rawValue)))
    }

    /// アプリのサービスが包んだエラーは中身で決める
    func testClassifyWrappedServiceErrors() {
        XCTAssertEqual(LoadErrorType.classify(FirestoreServiceError.notFound), .notFound)
        XCTAssertEqual(
            LoadErrorType.classify(FirestoreServiceError.fetchFailed(URLError(.timedOut))),
            .timeout
        )
        XCTAssertEqual(LoadErrorType.classify(FirestoreServiceError.unauthorized), .unknown)
    }

    func testClassifyOthers() {
        XCTAssertNil(LoadErrorType.classify(CancellationError()))
        XCTAssertEqual(LoadErrorType.classify(NSError(domain: "test", code: 1)), .unknown)
        // 下に抱えた元のエラーで決める
        let wrapped = NSError(
            domain: "outer", code: 1,
            userInfo: [NSUnderlyingErrorKey: NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut)]
        )
        XCTAssertEqual(LoadErrorType.classify(wrapped), .timeout)
    }

    func testRetryable() {
        XCTAssertEqual(LoadErrorType.allCases.map(\.rawValue), ["network", "timeout", "not_found", "unknown"])
        XCTAssertTrue(LoadErrorType.network.isRetryable)
        XCTAssertTrue(LoadErrorType.timeout.isRetryable)
        XCTAssertTrue(LoadErrorType.unknown.isRetryable)
        XCTAssertFalse(LoadErrorType.notFound.isRetryable)
    }
}
