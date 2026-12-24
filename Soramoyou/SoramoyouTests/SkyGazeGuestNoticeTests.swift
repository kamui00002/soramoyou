//
//  SkyGazeGuestNoticeTests.swift
//  SoramoyouTests
//
//  「空を仰ぐ」のゲストへの案内の決まりの試験 ⭐️（sky-gaze 6.5・要件 10.3・10.5）
//
//  - ゲスト × 5 つの操作: 見出しは「ログインが必要です」、本文は 2026-12-24 の利用者の決定と一字一句同じ
//  - ログイン中 × 5 つの操作: 案内を出さない（nil）
//  - 通報とブロックは同じ文、いいね・お気に入り・コメントは互いに違う文
//  - 「…」のメニューの項目のうち、門を通すのは通報・ブロックだけ（「詳しく見る」は通さない）
//
//  期待の文はどれも試験の中に直に書く（本番の定数を引かない。定数が変わったら、ここが落ちて気づけるように）。
//

@testable import Soramoyou
import XCTest

final class SkyGazeGuestNoticeTests: XCTestCase {
    // MARK: - 期待（書き下し）

    /// 見出し
    private static let expectedTitle = "ログインが必要です"

    // MARK: - ゲスト

    /// 操作は 5 つ（操作が増えたのに、下の 1 本ずつの試験を足し忘れると、ここが落ちる）
    func testActions_5つ() {
        XCTAssertEqual(SkyGazeGuestAction.allCases, [.like, .favorite, .comment, .report, .block])
    }

    /// ゲストのいいね: 案内の見出しと本文
    func testGuest_いいね() throws {
        try assertGuestNotice(for: .like, message: "ログインすると、空にいいねできます。")
    }

    /// ゲストのお気に入り: 案内の見出しと本文
    func testGuest_お気に入り() throws {
        try assertGuestNotice(for: .favorite, message: "ログインすると、空をお気に入りに保存できます。")
    }

    /// ゲストのコメント: 案内の見出しと本文
    func testGuest_コメント() throws {
        try assertGuestNotice(for: .comment, message: "ログインすると、コメントを読んだり書いたりできます。")
    }

    /// ゲストの通報: 案内の見出しと本文（詳細画面と同じ文）
    func testGuest_通報() throws {
        try assertGuestNotice(for: .report, message: "ログインすると、投稿の通報とユーザーのブロックができます。")
    }

    /// ゲストのブロック: 案内の見出しと本文（詳細画面と同じ文）
    func testGuest_ブロック() throws {
        try assertGuestNotice(for: .block, message: "ログインすると、投稿の通報とユーザーのブロックができます。")
    }

    // MARK: - ログイン中

    /// ログイン中は 5 つとも案内を出さない
    func testSignedIn_5つとも案内なし() {
        for action in SkyGazeGuestAction.allCases {
            XCTAssertNil(SkyGazeGuestNotice.make(for: action, viewerUserId: "user-viewer"), "ログイン中なのに \(action) で案内が出た")
        }
    }

    /// 空の文字の uid でも「ログイン中」として扱う（門は nil かどうかだけを見る。6.3・6.4 の門と同じ物差し）
    func testSignedIn_空の文字のuidも案内なし() {
        for action in SkyGazeGuestAction.allCases {
            XCTAssertNil(SkyGazeGuestNotice.make(for: action, viewerUserId: ""), "uid が空の文字のときに \(action) で案内が出た")
        }
    }

    // MARK: - 文どうしの関係

    /// 通報とブロックは同じ案内（同じ文）
    func testReportAndBlock_同じ文() throws {
        let report = try XCTUnwrap(SkyGazeGuestNotice.make(for: .report, viewerUserId: nil))
        let block = try XCTUnwrap(SkyGazeGuestNotice.make(for: .block, viewerUserId: nil))
        XCTAssertEqual(report, block)
        XCTAssertEqual(report.message, block.message)
    }

    /// いいね・お気に入り・コメントは互いに違う文で、通報・ブロックの文とも違う
    func testLikeFavoriteComment_互いに違う文() throws {
        let like = try XCTUnwrap(SkyGazeGuestNotice.make(for: .like, viewerUserId: nil)).message
        let favorite = try XCTUnwrap(SkyGazeGuestNotice.make(for: .favorite, viewerUserId: nil)).message
        let comment = try XCTUnwrap(SkyGazeGuestNotice.make(for: .comment, viewerUserId: nil)).message
        let reportOrBlock = try XCTUnwrap(SkyGazeGuestNotice.make(for: .report, viewerUserId: nil)).message
        XCTAssertEqual(Set([like, favorite, comment, reportOrBlock]).count, 4, "文が重なっている（\([like, favorite, comment, reportOrBlock])）")
    }

    // MARK: - 「…」のメニューの項目

    /// 門を通すのは通報・ブロックだけ。「詳しく見る」は通さない（ゲストも詳細画面を開ける）
    func testMenuItem_通報とブロックだけ門を通す() {
        XCTAssertNil(SkyGazeGuestAction.make(menuItem: .showDetail))
        XCTAssertEqual(SkyGazeGuestAction.make(menuItem: .report), .report)
        XCTAssertEqual(SkyGazeGuestAction.make(menuItem: .block), .block)
    }

    // MARK: - 補助

    /// ゲスト（uid が nil）で、渡した操作の案内の見出しと本文が期待と一字一句同じか
    private func assertGuestNotice(for action: SkyGazeGuestAction, message: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let notice = try XCTUnwrap(SkyGazeGuestNotice.make(for: action, viewerUserId: nil), "ゲストなのに \(action) で案内が出ない", file: file, line: line)
        XCTAssertEqual(SkyGazeGuestNotice.title, Self.expectedTitle, file: file, line: line)
        XCTAssertEqual(notice.message, message, file: file, line: line)
    }
}
