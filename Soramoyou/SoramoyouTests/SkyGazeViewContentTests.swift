//
//  SkyGazeViewContentTests.swift
//  SoramoyouTests
//
//  「空を仰ぐ」の画面（`SkyGazeView`）が何を出すかの決まり（純関数）の試験 ⭐️（sky-gaze 5.4）
//
//  確かめること:
//  1. 画面の全体（`SkyGazeViewContent.make(phase:)`）: 読み込み中 → くるくる／投稿を出せる → 縦のページ送り／
//     0 件 → 「まだ空がありません」／最初の読み込みの失敗 → 「やり直す」
//  2. 縦のページ送りの 1 ページ（`SkyGazeViewPageContent.make(page:post:)`）: 投稿が引けた → 本物の 1 枚の中身／
//     引けない → 余白だけ／1 巡した → 「新しい順番で見る」／続きを読めない → 「やり直す」
//
//  0 件・最初の失敗・続きの失敗の画面は、UI テスト（SkyGazeScreenUITests）では出していない。ここが見張り。
//  期待の値は、ここに直接書く（入力から作った値どうしを比べると、何もしない実装でも緑になるため）。
//  通信・Firebase には触らない。
//

@testable import Soramoyou
import XCTest

final class SkyGazeViewContentTests: XCTestCase {
    // MARK: - 1. 画面の全体

    func testLoadingPhaseShowsTheSpinner() {
        XCTAssertEqual(SkyGazeViewContent.make(phase: .loading), .loading)
    }

    func testReadyPhaseShowsThePager() {
        XCTAssertEqual(SkyGazeViewContent.make(phase: .ready), .pages)
    }

    func testEmptyPhaseShowsTheNoSkyMessage() {
        XCTAssertEqual(SkyGazeViewContent.make(phase: .empty), .empty)
    }

    func testFailedPhaseShowsTheRetryWhateverTheError() {
        // 失敗の中身（電波・権限など）に依らず、同じ「やり直す」を出す
        let offline = NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet)
        let denied = NSError(domain: "FIRFirestoreErrorDomain", code: 7)
        XCTAssertEqual(SkyGazeViewContent.make(phase: .failed(offline)), .failed)
        XCTAssertEqual(SkyGazeViewContent.make(phase: .failed(denied)), .failed)
    }

    // MARK: - 2. 縦のページ送りの 1 ページ

    func testPostPageWithItsPostShowsTheSlideOfThatPost() {
        let post = Post(id: "sky-1", userId: "author-1", images: [])
        let content = SkyGazeViewPageContent.make(page: .post("sky-1"), post: post)
        guard case let .slide(shown) = content else {
            return XCTFail("投稿が引けたのに、本物の 1 枚の中身にならない: \(content)")
        }
        // 渡した投稿そのものを出す（ほかの投稿に取り違えない）
        XCTAssertEqual(shown.id, "sky-1")
        XCTAssertEqual(shown.userId, "author-1")
    }

    func testPostPageWithoutItsPostShowsOnlyTheBackdrop() {
        // 並びから抜けたばかりなどで、投稿が引けない
        let content = SkyGazeViewPageContent.make(page: .post("gone"), post: nil)
        guard case .blank = content else {
            return XCTFail("投稿が引けないのに、余白だけにならない: \(content)")
        }
    }

    func testFinishedPageShowsTheNewRoundButton() {
        let content = SkyGazeViewPageContent.make(page: .finished, post: nil)
        guard case .finished = content else {
            return XCTFail("1 巡した印のページなのに、「新しい順番で見る」にならない: \(content)")
        }
    }

    func testLoadFailedPageShowsTheRetryButton() {
        let content = SkyGazeViewPageContent.make(page: .loadFailed, post: nil)
        guard case .loadFailed = content else {
            return XCTFail("続きを読めない印のページなのに、「やり直す」にならない: \(content)")
        }
    }

    func testMarkerPagesIgnoreAnyPostHandedIn() {
        // 印のページ（1 巡した・続きを読めない）は、投稿が渡されても印のまま（投稿の中身を出さない）
        let post = Post(id: "sky-1", userId: "author-1", images: [])
        let finished = SkyGazeViewPageContent.make(page: .finished, post: post)
        guard case .finished = finished else {
            return XCTFail("1 巡した印のページに投稿を渡したら、印でなくなった: \(finished)")
        }
        let loadFailed = SkyGazeViewPageContent.make(page: .loadFailed, post: post)
        guard case .loadFailed = loadFailed else {
            return XCTFail("続きを読めない印のページに投稿を渡したら、印でなくなった: \(loadFailed)")
        }
    }
}
