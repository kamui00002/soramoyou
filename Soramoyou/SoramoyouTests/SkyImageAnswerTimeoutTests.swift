//
//  SkyImageAnswerTimeoutTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの、写真の取り出しの返事を待つ所のテスト（Kiro sky-photo-auto-album・12/27 のレビューの F6・F35）
//
//  - 返事が 0 回・1 回・2 回・時間切れの後の 4 つを見る。本物の PHImageManager は呼ばない（返事をいつ返すかを偽物が決める）
//  - 継続を 2 回 resume すると、確かめの失敗でなく実行時に落ちる。落ちずに終わることも、2 回の場面の確かめになる
//

@testable import Soramoyou
import XCTest

final class SkyImageAnswerTimeoutTests: XCTestCase {
    private typealias Rules = SkyImageFetchRules

    /// 端末に無い、という返事（時間切れの返事と見分けるため）
    private static let inCloud = Rules.Attempt(image: nil, isInCloud: true, isCancelled: false, failure: nil)
    private static let cancelled = Rules.Attempt(image: nil, isInCloud: false, isCancelled: true, failure: nil)

    /// 返事を後から返すために、渡された関数を取っておく箱
    private final class AnswerBox: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: (@Sendable (SkyImageFetchRules.Attempt) -> Void)?

        var answer: (@Sendable (SkyImageFetchRules.Attempt) -> Void)? {
            get { lock.withLock { stored } }
            set { lock.withLock { stored = newValue } }
        }
    }

    /// 返事が来なければ、時間切れで取り出しの失敗になる（未処理になり、次の回にまた試す）
    func testNoAnswerTimesOutAsLoadFailure() async {
        let attempt = await Rules.firstAnswer(within: 0.1) { _ in }

        guard case .failed(.loadFailed(.other)) = Rules.nextStep(after: attempt, stage: .highQuality, acceptsDegraded: true) else {
            return XCTFail("時間切れが取り出しの失敗になっていない：\(attempt)")
        }
    }

    /// 陽性対照：待つ長さを長くすると、同じ「返事なし」でもまだ戻らない（上の合格が、時間切れのおかげだと分かる）
    func testNoAnswerTimesOutPositiveControlLongWaitDoesNotReturn() async {
        let returned = expectation(description: "時間切れの前に戻った")
        returned.isInverted = true
        Task {
            // テストより少しだけ長く待たせ、後に残さない
            _ = await Rules.firstAnswer(within: 2) { _ in }
            returned.fulfill()
        }
        await fulfillment(of: [returned], timeout: 0.5)
    }

    /// 返事が来たら、時間切れを待たずにその返事を返す
    func testAnswerReturnsWithoutWaitingForTimeout() async {
        let startedAt = ProcessInfo.processInfo.systemUptime
        let attempt = await Rules.firstAnswer(within: 60) { answer in
            answer(Self.inCloud)
        }

        XCTAssertTrue(attempt.isInCloud)
        XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - startedAt, 30)
    }

    /// 返事が 2 回来たら、はじめの返事だけを使う
    func testSecondAnswerIsIgnored() async {
        let attempt = await Rules.firstAnswer(within: 60) { answer in
            answer(Self.inCloud)
            answer(Self.cancelled)
        }

        XCTAssertTrue(attempt.isInCloud)
        XCTAssertFalse(attempt.isCancelled)
    }

    /// 時間切れの後に来た返事は捨てる
    func testAnswerAfterTimeoutIsIgnored() async throws {
        let box = AnswerBox()
        let attempt = await Rules.firstAnswer(within: 0.1) { answer in
            box.answer = answer
        }
        XCTAssertEqual(attempt.failure, .other)

        // 2 回目の resume になると、ここで落ちる
        try XCTUnwrap(box.answer)(Self.inCloud)
    }
}
