//
//  CommentViewModelCountTests.swift
//  SoramoyouTests
//
//  コメントを送れた・消せたときの件数の知らせ（`CommentViewModel.onCountChanged`）の試験 ⭐️（sky-gaze 6.3・要件 8.3）
//
//  - 送れたら +1・消せたら −1 を 1 回だけ呼ぶ（一覧を変えた後に呼ぶ）
//  - 失敗（ログインしていない・文字数の外・通信の失敗）では呼ばない
//  - 渡さない（nil のまま）ときは、今までどおり送れて消せる（ホーム・ギャラリーの詳細画面の動きを変えない）
//
//  今ある CommentViewModelTests.swift には触らない（あちらのモックは消す・失敗の口を持たないので、ここに専用のモックを置く）。
//

import FirebaseFirestore
import Foundation
@testable import Soramoyou
import XCTest

@MainActor
final class CommentViewModelCountTests: XCTestCase {
    // MARK: - 送る

    /// 送れたら +1 を 1 回だけ呼ぶ。呼ぶときには、送ったコメントが一覧の先頭に入っている
    func testAddComment_送れたら一覧に入れた後に1を1回() async {
        let (viewModel, _) = makeViewModel()
        var deltas: [Int] = []
        var firstContentWhenCalled: String?
        viewModel.onCountChanged = { [weak viewModel] delta in
            deltas.append(delta)
            firstContentWhenCalled = viewModel?.comments.first?.content
        }

        let success = await viewModel.addComment(postId: "p1", content: "きれいな空")

        XCTAssertTrue(success, "前提: 送れた")
        XCTAssertEqual(deltas, [1])
        XCTAssertEqual(firstContentWhenCalled, "きれいな空", "知らせは一覧に入れた後")
    }

    /// 通信に失敗したら呼ばない
    func testAddComment_送る失敗では呼ばない() async {
        let (viewModel, firestore) = makeViewModel()
        firestore.addCommentError = NSError(domain: "test", code: 1)
        var deltas: [Int] = []
        viewModel.onCountChanged = { deltas.append($0) }

        let success = await viewModel.addComment(postId: "p1", content: "きれいな空")

        XCTAssertFalse(success, "前提: 送れなかった")
        XCTAssertTrue(firestore.addCommentWasCalled, "前提: 送ろうとはした（通信の失敗の道を通った）")
        XCTAssertEqual(deltas, [])
    }

    /// ログインしていなければ呼ばない
    func testAddComment_ログインしていないと呼ばない() async {
        let (viewModel, firestore) = makeViewModel(viewerID: nil)
        var deltas: [Int] = []
        viewModel.onCountChanged = { deltas.append($0) }

        let success = await viewModel.addComment(postId: "p1", content: "きれいな空")

        XCTAssertFalse(success)
        XCTAssertFalse(firestore.addCommentWasCalled, "前提: 送ろうとしていない")
        XCTAssertEqual(deltas, [])
    }

    /// 文字数の外（501 文字）なら呼ばない
    func testAddComment_文字数の外では呼ばない() async {
        let (viewModel, firestore) = makeViewModel()
        var deltas: [Int] = []
        viewModel.onCountChanged = { deltas.append($0) }

        let success = await viewModel.addComment(postId: "p1", content: String(repeating: "空", count: 501))

        XCTAssertFalse(success)
        XCTAssertFalse(firestore.addCommentWasCalled, "前提: 送ろうとしていない")
        XCTAssertEqual(deltas, [])
    }

    // MARK: - 消す

    /// 消せたら −1 を 1 回だけ呼ぶ。呼ぶときには、消したコメントが一覧から抜けている
    func testDeleteComment_消せたら一覧から抜いた後にマイナス1を1回() async {
        let (viewModel, firestore) = makeViewModel()
        let comment = Comment(userId: "u1", postId: "p1", content: "消すコメント")
        firestore.commentsToReturn = [comment]
        await viewModel.fetchComments(postId: "p1")
        XCTAssertEqual(viewModel.comments.count, 1, "前提: 一覧に 1 件")
        var deltas: [Int] = []
        var countWhenCalled: Int?
        viewModel.onCountChanged = { [weak viewModel] delta in
            deltas.append(delta)
            countWhenCalled = viewModel?.comments.count
        }

        await viewModel.deleteComment(comment)

        XCTAssertEqual(firestore.deletedCommentIDs, [comment.id], "前提: 消した")
        XCTAssertEqual(deltas, [-1])
        XCTAssertEqual(countWhenCalled, 0, "知らせは一覧から抜いた後")
    }

    /// 通信に失敗したら呼ばない（一覧からも抜かない）
    func testDeleteComment_消す失敗では呼ばない() async {
        let (viewModel, firestore) = makeViewModel()
        let comment = Comment(userId: "u1", postId: "p1", content: "消すコメント")
        firestore.commentsToReturn = [comment]
        await viewModel.fetchComments(postId: "p1")
        firestore.deleteCommentError = NSError(domain: "test", code: 1)
        var deltas: [Int] = []
        viewModel.onCountChanged = { deltas.append($0) }

        await viewModel.deleteComment(comment)

        XCTAssertTrue(firestore.deleteCommentWasCalled, "前提: 消そうとはした（通信の失敗の道を通った）")
        XCTAssertEqual(viewModel.comments.count, 1, "前提: 一覧に残っている")
        XCTAssertEqual(deltas, [])
    }

    /// ログインしていなければ呼ばない
    func testDeleteComment_ログインしていないと呼ばない() async {
        let (viewModel, firestore) = makeViewModel(viewerID: nil)
        let comment = Comment(userId: "u1", postId: "p1", content: "消すコメント")
        var deltas: [Int] = []
        viewModel.onCountChanged = { deltas.append($0) }

        await viewModel.deleteComment(comment)

        XCTAssertFalse(firestore.deleteCommentWasCalled, "前提: 消そうとしていない")
        XCTAssertEqual(deltas, [])
    }

    // MARK: - 渡さないとき（今までの呼び手）

    /// 既定は nil で、渡さなくても今までどおり送れて消せる
    func testOnCountChanged_既定はnilで渡さなくても送れて消せる() async {
        let (viewModel, firestore) = makeViewModel()
        XCTAssertNil(viewModel.onCountChanged, "既定は nil（今の呼び手の動きを変えない）")

        let success = await viewModel.addComment(postId: "p1", content: "きれいな空")
        XCTAssertTrue(success)
        XCTAssertEqual(viewModel.comments.map(\.content), ["きれいな空"])

        guard let sent = viewModel.comments.first else {
            return XCTFail("前提: 送ったコメントが一覧にある")
        }
        await viewModel.deleteComment(sent)
        XCTAssertEqual(firestore.deletedCommentIDs.count, 1, "前提: 消した")
        XCTAssertTrue(viewModel.comments.isEmpty)
    }

    // MARK: - Helpers

    /// 試験用の VM を作る
    /// - Parameter viewerID: 見ている人の uid（nil ならログインしていない）
    /// - Returns: VM と、その偽物の Firestore
    private func makeViewModel(viewerID: String? = "u1") -> (CommentViewModel, MockFirestoreServiceForCommentCount) {
        let firestore = MockFirestoreServiceForCommentCount()
        let auth = MockAuthService()
        auth.currentUserValue = viewerID.map { User(id: $0) }
        return (CommentViewModel(firestoreService: firestore, authService: auth), firestore)
    }
}

/// 件数の知らせの試験の専用のモック（使う口だけ上書き。ほかは試験のターゲットの既定の実装）
private final class MockFirestoreServiceForCommentCount: FirestoreServiceProtocol {
    /// fetchComments が返すコメント
    var commentsToReturn: [Comment] = []
    /// addComment で投げる失敗（nil なら送れる）
    var addCommentError: Error?
    /// deleteComment で投げる失敗（nil なら消せる）
    var deleteCommentError: Error?
    /// addComment が呼ばれたか
    private(set) var addCommentWasCalled = false
    /// deleteComment が呼ばれたか
    private(set) var deleteCommentWasCalled = false
    /// 消せたコメントの ID（呼ばれた順）
    private(set) var deletedCommentIDs: [String] = []

    func fetchUser(userId _: String) async throws -> User {
        // プロフィールは読めない（コメントの送信は止めない＝ best-effort の道）
        throw NSError(domain: "MockFirestoreServiceForCommentCount", code: 404)
    }

    func fetchComments(
        postId _: String,
        limit _: Int,
        lastDocument _: DocumentSnapshot?
    ) async throws -> (comments: [Comment], lastDocument: DocumentSnapshot?, hasMore: Bool) {
        (comments: commentsToReturn, lastDocument: nil, hasMore: false)
    }

    func addComment(postId: String, userId: String, content: String, authorName: String?, authorPhotoURL: String?) async throws -> Comment {
        addCommentWasCalled = true
        if let addCommentError {
            throw addCommentError
        }
        return Comment(userId: userId, postId: postId, content: content, authorName: authorName, authorPhotoURL: authorPhotoURL)
    }

    func deleteComment(commentId: String, postId _: String, userId _: String) async throws {
        deleteCommentWasCalled = true
        if let deleteCommentError {
            throw deleteCommentError
        }
        deletedCommentIDs.append(commentId)
    }
}
