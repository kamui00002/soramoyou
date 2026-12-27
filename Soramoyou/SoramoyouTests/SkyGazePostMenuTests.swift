//
//  SkyGazePostMenuTests.swift
//  SoramoyouTests
//
//  「空を仰ぐ」の「…」のメニューの決まりの試験 ⭐️（sky-gaze 6.4・要件 6.9・10.3・11.1・11.2）
//
//  - 何を出すか（`SkyGazePostMenuContent.items`）: 自分の投稿・他の人の投稿・ゲスト
//  - 押した後どうなるか（`SkyGazePostMenuState`）: ゲストは進まない・送れたときだけ「通報しました」・失敗は「エラー」・
//    ブロックの成功は何も出さない・詳細画面を閉じたら 1 回だけ読み直す
//  - 文言（詳細画面と一字一句同じ）
//
//  期待はどれも書き下し（実装の式を写さない）。
//

@testable import Soramoyou
import XCTest

// 「…」のボタンの読み上げの名前（View の型の定数）を読むので、主スレッドで動かす
@MainActor
final class SkyGazePostMenuTests: XCTestCase {
    // MARK: - 何を出すか

    /// 他の人の投稿: 詳しく見る・通報・ブロックの 3 つ（この順）
    func testItems_他の人の投稿は3つ() {
        XCTAssertEqual(
            SkyGazePostMenuContent.items(postUserID: "user-author", viewerUserId: "user-viewer"),
            [.showDetail, .report, .block]
        )
    }

    /// 自分の投稿: 詳しく見るだけ
    func testItems_自分の投稿は詳しく見るだけ() {
        XCTAssertEqual(
            SkyGazePostMenuContent.items(postUserID: "user-viewer", viewerUserId: "user-viewer"),
            [.showDetail]
        )
    }

    /// ゲスト: 他の人の投稿と同じ 3 つ
    func testItems_ゲストは3つ() {
        XCTAssertEqual(
            SkyGazePostMenuContent.items(postUserID: "user-author", viewerUserId: nil),
            [.showDetail, .report, .block]
        )
    }

    /// 項目の文字とアイコン（通報・ブロックは詳細画面と同じ）
    func testItems_文字とアイコン() {
        XCTAssertEqual(SkyGazePostMenuItem.showDetail.title, "詳しく見る")
        XCTAssertEqual(SkyGazePostMenuItem.report.title, "この投稿を通報")
        XCTAssertEqual(SkyGazePostMenuItem.block.title, "このユーザーをブロック")
        XCTAssertEqual(SkyGazePostMenuItem.report.systemImage, "flag")
        XCTAssertEqual(SkyGazePostMenuItem.block.systemImage, "hand.raised")
        XCTAssertFalse(SkyGazePostMenuItem.showDetail.isDestructive)
        XCTAssertTrue(SkyGazePostMenuItem.report.isDestructive)
        XCTAssertTrue(SkyGazePostMenuItem.block.isDestructive)
    }

    // MARK: - 押した後（ログイン中）

    /// 詳しく見る: その投稿の詳細画面を開く
    func testSelecting_詳しく見るは詳細画面を開く() {
        let state = SkyGazePostMenuState().selecting(.showDetail, post: makePost("post-1"), viewerUserId: "user-viewer")

        XCTAssertEqual(state.detailPost?.id, "post-1")
        XCTAssertNil(state.reportTarget)
        XCTAssertNil(state.blockTarget)
        XCTAssertNil(state.alert)
    }

    /// 通報: 理由の選択を出す（まだ何も知らせない）
    func testSelecting_通報は理由の選択を出す() {
        let state = SkyGazePostMenuState().selecting(.report, post: makePost("post-1"), viewerUserId: "user-viewer")

        XCTAssertEqual(state.reportTarget?.id, "post-1")
        XCTAssertNil(state.blockTarget)
        XCTAssertNil(state.detailPost)
        XCTAssertNil(state.alert)
    }

    /// ブロック: 確認を出す（まだ何も知らせない）
    func testSelecting_ブロックは確認を出す() {
        let state = SkyGazePostMenuState().selecting(.block, post: makePost("post-1"), viewerUserId: "user-viewer")

        XCTAssertEqual(state.blockTarget?.id, "post-1")
        XCTAssertNil(state.reportTarget)
        XCTAssertNil(state.detailPost)
        XCTAssertNil(state.alert)
    }

    // MARK: - 押した後（ゲスト）

    /// ゲストの通報: 理由の選択へ進まない（何も出さない）
    func testSelecting_ゲストの通報は進まない() {
        let state = SkyGazePostMenuState().selecting(.report, post: makePost("post-1"), viewerUserId: nil)

        XCTAssertNil(state.reportTarget)
        XCTAssertNil(state.blockTarget)
        XCTAssertNil(state.detailPost)
        XCTAssertNil(state.alert)
    }

    /// ゲストのブロック: 確認へ進まない（何も出さない）
    func testSelecting_ゲストのブロックは進まない() {
        let state = SkyGazePostMenuState().selecting(.block, post: makePost("post-1"), viewerUserId: nil)

        XCTAssertNil(state.reportTarget)
        XCTAssertNil(state.blockTarget)
        XCTAssertNil(state.detailPost)
        XCTAssertNil(state.alert)
    }

    /// ゲストの詳しく見る: 開く
    func testSelecting_ゲストも詳しく見るは開く() {
        let state = SkyGazePostMenuState().selecting(.showDetail, post: makePost("post-1"), viewerUserId: nil)

        XCTAssertEqual(state.detailPost?.id, "post-1")
    }

    // MARK: - 閉じる

    /// 理由の選択・ブロックの確認を閉じると、出していない形に戻る
    func testClosing_理由の選択と確認を閉じる() {
        let reporting = SkyGazePostMenuState().selecting(.report, post: makePost("post-1"), viewerUserId: "user-viewer")
        XCTAssertNil(reporting.closingReportReasons().reportTarget)

        let blocking = SkyGazePostMenuState().selecting(.block, post: makePost("post-1"), viewerUserId: "user-viewer")
        XCTAssertNil(blocking.closingBlockConfirmation().blockTarget)
    }

    // MARK: - 通報を送った後

    /// 送れた: 「通報しました」
    func testAfterReport_送れたら通報しました() {
        let state = SkyGazePostMenuState().afterReport(SkyGazePostActionResult(succeeded: true, errorMessage: nil))

        XCTAssertEqual(state.alert, .reportSent)
        XCTAssertEqual(state.alert?.title, "通報しました")
        XCTAssertEqual(state.alert?.message, "ご報告ありがとうございます。内容を確認いたします。")
    }

    /// 送れず理由がある: 「エラー」＋理由
    func testAfterReport_失敗はエラーと理由() {
        let state = SkyGazePostMenuState().afterReport(SkyGazePostActionResult(succeeded: false, errorMessage: "通信できませんでした"))

        XCTAssertEqual(state.alert, .failed(message: "通信できませんでした"))
        XCTAssertEqual(state.alert?.title, "エラー")
        XCTAssertEqual(state.alert?.message, "通信できませんでした")
    }

    /// 送れず理由が無い（uid が取れなかった）: 何も出さない（「通報しました」を出さない）
    func testAfterReport_送れず理由が無いときは何も出さない() {
        XCTAssertNil(SkyGazePostMenuState().afterReport(SkyGazePostActionResult(succeeded: false, errorMessage: nil)).alert)
        XCTAssertNil(SkyGazePostMenuState().afterReport(SkyGazePostActionResult(succeeded: false, errorMessage: "  ")).alert)
    }

    // MARK: - ブロックを保存した後

    /// 保存できた: 何も出さない
    func testAfterBlock_保存できたら何も出さない() {
        XCTAssertNil(SkyGazePostMenuState().afterBlock(SkyGazePostActionResult(succeeded: true, errorMessage: nil)).alert)
    }

    /// 保存できたのに理由の文が残っていても、何も出さない（成功の判定を外すと「エラー」が出てしまう形を見張る）
    func testAfterBlock_保存できたら理由が残っていても何も出さない() {
        let result = SkyGazePostActionResult(succeeded: true, errorMessage: "前の失敗の理由")

        XCTAssertNil(SkyGazePostMenuState().afterBlock(result).alert)
    }

    /// 保存できず理由がある: 「エラー」＋理由
    func testAfterBlock_失敗はエラーと理由() {
        let state = SkyGazePostMenuState().afterBlock(SkyGazePostActionResult(succeeded: false, errorMessage: "保存できませんでした"))

        XCTAssertEqual(state.alert, .failed(message: "保存できませんでした"))
        XCTAssertEqual(state.alert?.title, "エラー")
    }

    /// 保存できず理由が無い（uid が取れなかった）: 何も出さない
    func testAfterBlock_保存できず理由が無いときは何も出さない() {
        XCTAssertNil(SkyGazePostMenuState().afterBlock(SkyGazePostActionResult(succeeded: false, errorMessage: nil)).alert)
    }

    // MARK: - 詳細画面を閉じた後

    /// 開いた投稿を 1 回だけ読み直す（2 回目は nil）
    func testClosingDetail_開いた投稿を1回だけ読み直す() {
        let opened = SkyGazePostMenuState().selecting(.showDetail, post: makePost("post-1"), viewerUserId: "user-viewer")

        let first = opened.closingDetail()
        XCTAssertEqual(first.refreshPostID, "post-1")
        XCTAssertNil(first.state.detailPost)

        let second = first.state.closingDetail()
        XCTAssertNil(second.refreshPostID, "2 回目は読み直さない")
    }

    /// 開いていなければ読み直さない
    func testClosingDetail_開いていなければ読み直さない() {
        XCTAssertNil(SkyGazePostMenuState().closingDetail().refreshPostID)
    }

    // MARK: - 文言

    /// ブロックの確認の本文（詳細画面と一字一句同じ）
    func testText_ブロックの確認の本文() {
        XCTAssertEqual(
            SkyGazePostMenuPresenterText.blockMessage,
            "この人の投稿が、ホーム・ギャラリー・そらともに表示されなくなります。お互いのフォローも外れます。ブロックしたことは相手に知らされません"
        )
    }

    /// 「…」の読み上げの名前
    func testText_メニューの読み上げの名前() {
        XCTAssertEqual(SkyGazePostMenuButton.accessibilityLabel, "メニュー")
    }

    // MARK: - Helpers

    /// 試験用の投稿
    private func makePost(_ id: String) -> Post {
        Post(
            id: id,
            userId: "user-author",
            images: [ImageInfo(url: "https://example.com/image.jpg", width: 1024, height: 768, order: 0)]
        )
    }
}
