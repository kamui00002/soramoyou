//
//  SkyGazeViewMessageTests.swift
//  SoramoyouTests
//
//  「空を仰ぐ」の画面の状態の板に載せる文（純関数 `SkyGazeViewMessage`）の試験 ⭐️（sky-gaze 6.1）
//
//  確かめること（文言は 2026-12-23 の利用者の決定。一字も変えない）:
//  1. 最初の読み込みの失敗 → 「空を読み込めませんでした。通信環境を確認して、もう一度お試しください。」（要件 12.3）。
//     読み込み中・0 件・投稿を出せる、には文を出さない
//  2. 1 巡したページ → 「すべての空を見終わりました」（要件 5.4）。
//     続きを読めないページはボタンだけ（要件 12.4）。投稿のページ・余白だけのページにも文を出さない
//
//  0 件・最初の失敗・続きの失敗の画面は、UI テスト（SkyGazeScreenUITests）では出していない。ここが見張り。
//  期待の文は、ここに直接書く（実装の定数と比べると、定数を書き換えても緑になるため）。
//  通信・Firebase には触らない。
//

@testable import Soramoyou
import XCTest

final class SkyGazeViewMessageTests: XCTestCase {
    // MARK: - 1. 画面の全体

    func testFirstLoadFailureShowsTheReason() {
        XCTAssertEqual(
            SkyGazeViewMessage.text(for: SkyGazeViewContent.failed),
            "空を読み込めませんでした。通信環境を確認して、もう一度お試しください。"
        )
    }

    func testOtherScreenStatesShowNoMessage() {
        XCTAssertNil(SkyGazeViewMessage.text(for: SkyGazeViewContent.loading))
        XCTAssertNil(SkyGazeViewMessage.text(for: SkyGazeViewContent.empty))
        XCTAssertNil(SkyGazeViewMessage.text(for: SkyGazeViewContent.pages))
    }

    func testBlockListFailureShowsTheSameReason() {
        // ブロックの一覧の失敗も、最初の読み込みの失敗と同じ `.failed` になり、失敗の種類では文を変えない
        // （VM は失敗を `phase = .failed(error)` にする。何のエラーでも出すものは同じ）
        let content = SkyGazeViewContent.make(phase: .failed(URLError(.notConnectedToInternet)))
        XCTAssertEqual(
            SkyGazeViewMessage.text(for: content),
            "空を読み込めませんでした。通信環境を確認して、もう一度お試しください。"
        )
        let otherContent = SkyGazeViewContent.make(phase: .failed(NSError(domain: "FIRFirestoreErrorDomain", code: 7)))
        XCTAssertEqual(
            SkyGazeViewMessage.text(for: otherContent),
            "空を読み込めませんでした。通信環境を確認して、もう一度お試しください。"
        )
    }

    // MARK: - 2. 縦のページ送りの 1 ページ

    func testFinishedPageShowsThatEverySkyWasSeen() {
        XCTAssertEqual(SkyGazeViewMessage.text(for: SkyGazeViewPageContent.finished), "すべての空を見終わりました")
    }

    func testLoadFailedPageShowsOnlyTheButton() {
        XCTAssertNil(SkyGazeViewMessage.text(for: SkyGazeViewPageContent.loadFailed))
    }

    func testPostAndBlankPagesShowNoMessage() {
        let post = Post(id: "post-1", userId: "author-1", images: [])
        XCTAssertNil(SkyGazeViewMessage.text(for: SkyGazeViewPageContent.slide(post)))
        XCTAssertNil(SkyGazeViewMessage.text(for: SkyGazeViewPageContent.blank))
    }
}
