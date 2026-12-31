//
//  SkyGazeCommentRuleTests.swift
//  SoramoyouTests
//
//  「空を仰ぐ」のコメントのシートの決まりの試験 ⭐️（sky-gaze 6.3）
//
//  - 開くか（`SkyGazeCommentTarget.make`）: ログイン中は開く・ゲストは開かない（要件 10.3）
//  - 書きかけ（`SkyGazeCommentDraft`）: 同じ投稿をもう一度開けば残る・別の投稿を開いたら消える・送れたら消える
//    （tasks.md 6.3 の利用者の決定）
//  - 件数の増減（`SkyGazeCommentCount`）: 0 未満にしない
//
//  期待はどれも文字・数の書き下し（実装の式を写さない）。
//

@testable import Soramoyou
import XCTest

final class SkyGazeCommentRuleTests: XCTestCase {
    // MARK: - 開くか

    /// ログイン中は、押した投稿のシートを開く（投稿の ID と、投稿した人の uid を持つ）
    func testTarget_ログイン中は開く() {
        let target = SkyGazeCommentTarget.make(postID: "post-1", postUserID: "user-author", viewerUserId: "user-viewer")

        XCTAssertEqual(target, SkyGazeCommentTarget(postID: "post-1", postUserID: "user-author"))
        XCTAssertEqual(target?.id, "post-1", "シートの見分けは投稿の ID")
    }

    /// 自分の投稿でも開く（自分の投稿にもコメントできる）
    func testTarget_自分の投稿でも開く() {
        let target = SkyGazeCommentTarget.make(postID: "post-1", postUserID: "user-viewer", viewerUserId: "user-viewer")

        XCTAssertEqual(target, SkyGazeCommentTarget(postID: "post-1", postUserID: "user-viewer"))
    }

    /// ゲスト（見ている人の uid が nil）は開かない
    func testTarget_ゲストは開かない() {
        XCTAssertNil(SkyGazeCommentTarget.make(postID: "post-1", postUserID: "user-author", viewerUserId: nil))
    }

    // MARK: - 書きかけ

    /// まだ一度も開いていなければ、どの投稿の入力欄も空
    func testDraft_最初は空() {
        let draft = SkyGazeCommentDraft.empty

        XCTAssertNil(draft.postID)
        XCTAssertEqual(draft.text, "")
        XCTAssertEqual(draft.text(for: "post-1"), "")
    }

    /// 初めて開いたら、その投稿の空の書きかけになる
    func testDraft_初めて開くとその投稿の空の書きかけ() {
        let draft = SkyGazeCommentDraft.empty.opening(postID: "post-1")

        XCTAssertEqual(draft.postID, "post-1")
        XCTAssertEqual(draft.text(for: "post-1"), "")
    }

    /// 打った文字は、その投稿の入力欄に出る
    func testDraft_打った文字はその投稿の入力欄に出る() {
        let draft = SkyGazeCommentDraft.empty
            .opening(postID: "post-1")
            .editing(text: "きれい", postID: "post-1")

        XCTAssertEqual(draft.text(for: "post-1"), "きれい")
        XCTAssertEqual(draft.text, "きれい")
    }

    /// 同じ投稿をもう一度開いたら、書きかけは残る
    func testDraft_同じ投稿をもう一度開くと残る() {
        let draft = SkyGazeCommentDraft.empty
            .opening(postID: "post-1")
            .editing(text: "きれい", postID: "post-1")
            .opening(postID: "post-1")

        XCTAssertEqual(draft.postID, "post-1")
        XCTAssertEqual(draft.text(for: "post-1"), "きれい")
    }

    /// 別の投稿を開いたら、その投稿の入力欄は空で、前の投稿の書きかけも消える（戻って開いても空）
    func testDraft_別の投稿を開くと消える() {
        let openedOther = SkyGazeCommentDraft.empty
            .opening(postID: "post-1")
            .editing(text: "きれい", postID: "post-1")
            .opening(postID: "post-2")

        XCTAssertEqual(openedOther.postID, "post-2")
        XCTAssertEqual(openedOther.text(for: "post-2"), "", "別の投稿の入力欄は空")

        let backToFirst = openedOther.opening(postID: "post-1")
        XCTAssertEqual(backToFirst.text(for: "post-1"), "", "前の投稿へ戻って開いても、書きかけは消えている")
    }

    /// 送れたら（`CommentSection` が入力欄を空にする）、書きかけは消える。もう一度開いても空
    func testDraft_送れたら消える() {
        let draft = SkyGazeCommentDraft.empty
            .opening(postID: "post-1")
            .editing(text: "きれい", postID: "post-1")
            .editing(text: "", postID: "post-1")
            .opening(postID: "post-1")

        XCTAssertEqual(draft.text(for: "post-1"), "")
    }

    /// ほかの投稿の書きかけは、入力欄に出さない（読むと空）
    func testDraft_ほかの投稿の書きかけは入力欄に出ない() {
        let draft = SkyGazeCommentDraft.empty
            .opening(postID: "post-1")
            .editing(text: "きれい", postID: "post-1")

        XCTAssertEqual(draft.text(for: "post-2"), "")
    }

    /// ほかの投稿の入力欄からの書き込み（送信の途中で閉じて別の投稿を開いた後の「送れたので空にする」など）は、今の書きかけを変えない
    func testDraft_ほかの投稿からの書き込みは今の書きかけを変えない() {
        let draft = SkyGazeCommentDraft.empty
            .opening(postID: "post-2")
            .editing(text: "夕焼け", postID: "post-2")

        let written = draft.editing(text: "", postID: "post-1")

        XCTAssertEqual(written.postID, "post-2")
        XCTAssertEqual(written.text(for: "post-2"), "夕焼け")
    }

    // MARK: - 件数の増減

    /// 送れたら +1
    func testCount_プラス1() {
        XCTAssertEqual(SkyGazeCommentCount.applying(1, to: 0), 1)
        XCTAssertEqual(SkyGazeCommentCount.applying(1, to: 3), 4)
    }

    /// 消せたら −1
    func testCount_マイナス1() {
        XCTAssertEqual(SkyGazeCommentCount.applying(-1, to: 3), 2)
        XCTAssertEqual(SkyGazeCommentCount.applying(-1, to: 1), 0)
    }

    /// 0 未満にはしない
    func testCount_0未満にしない() {
        XCTAssertEqual(SkyGazeCommentCount.applying(-1, to: 0), 0)
        XCTAssertEqual(SkyGazeCommentCount.applying(-5, to: 2), 0)
    }
}
