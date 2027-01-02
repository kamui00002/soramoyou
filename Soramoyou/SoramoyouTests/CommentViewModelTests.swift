//
//  CommentViewModelTests.swift
//  SoramoyouTests
//
//  コメント投稿時に投稿者名・写真を Firestore プロフィールから取得して
//  非正規化保存する挙動（Option A）の検証
//

import XCTest
import FirebaseFirestore
@testable import Soramoyou

@MainActor
final class CommentViewModelTests: XCTestCase {

    /// プロフィールが取得できれば、その表示名・写真をコメントに焼き込んで保存する
    func testAddCommentDenormalizesAuthorNameAndPhoto() async {
        let firestore = MockFirestoreServiceForComments()
        firestore.userToReturn = User(
            id: "u1",
            email: "x@example.com",
            displayName: "Soumatou",
            photoURL: "https://example.com/a.jpg"
        )
        let auth = MockAuthService()
        auth.currentUserValue = User(id: "u1")
        let viewModel = CommentViewModel(firestoreService: firestore, authService: auth)

        let success = await viewModel.addComment(postId: "p1", content: "きれいな空")

        XCTAssertTrue(success)
        XCTAssertEqual(firestore.capturedAuthorName, "Soumatou")
        XCTAssertEqual(firestore.capturedAuthorPhotoURL, "https://example.com/a.jpg")
        // 楽観的更新で先頭に挿入されたコメントにも名前が乗る
        XCTAssertEqual(viewModel.comments.first?.authorName, "Soumatou")
        XCTAssertEqual(viewModel.comments.first?.authorPhotoURL, "https://example.com/a.jpg")
    }

    /// プロフィール取得に失敗してもコメント投稿自体は成功する（best-effort）
    func testAddCommentProceedsWhenProfileFetchFails() async {
        let firestore = MockFirestoreServiceForComments()
        firestore.fetchUserError = NSError(domain: "test", code: 1)
        let auth = MockAuthService()
        auth.currentUserValue = User(id: "u1")
        let viewModel = CommentViewModel(firestoreService: firestore, authService: auth)

        let success = await viewModel.addComment(postId: "p1", content: "きれいな空")

        XCTAssertTrue(success)
        XCTAssertNil(firestore.capturedAuthorName)
        XCTAssertNil(firestore.capturedAuthorPhotoURL)
    }

    /// 未ログインではコメントを投稿できない
    func testAddCommentFailsWhenNotAuthenticated() async {
        let firestore = MockFirestoreServiceForComments()
        let auth = MockAuthService()
        auth.currentUserValue = nil
        let viewModel = CommentViewModel(firestoreService: firestore, authService: auth)

        let success = await viewModel.addComment(postId: "p1", content: "きれいな空")

        XCTAssertFalse(success)
        XCTAssertNil(firestore.capturedAuthorName)
    }

    // MARK: - ページング（壊れたコメントをスキップしても続きを見失わない）

    /// 1 ページ目で壊れたコメントが 1 件スキップされて 19 件しか返らなくても、
    /// サーバー側に続きがあるなら「さらに読み込む」を出し続けること
    ///
    /// 変換できた件数（19）で「最後のページ」と決めると、それより古いコメントに辿り着けなくなる。
    func testFetchCommentsKeepsLoadMoreWhenPageHadSkippedComment() async {
        let firestore = MockFirestoreServiceForComments()
        firestore.commentPages = [(comments: makeComments(19), lastDocument: nil, hasMore: true)]
        let viewModel = CommentViewModel(firestoreService: firestore, authService: MockAuthService())

        await viewModel.fetchComments(postId: "p1")

        XCTAssertEqual(viewModel.comments.count, 19)
        XCTAssertTrue(viewModel.hasMoreComments)
    }

    /// 続きのページが丸ごと壊れていて 0 件でも、サーバー側に続きがあるなら読み込みを止めないこと
    func testLoadMoreKeepsLoadMoreWhenWholePageWasSkipped() async {
        let firestore = MockFirestoreServiceForComments()
        firestore.commentPages = [
            (comments: makeComments(20), lastDocument: nil, hasMore: true),
            (comments: [], lastDocument: nil, hasMore: true),
        ]
        let viewModel = CommentViewModel(firestoreService: firestore, authService: MockAuthService())

        await viewModel.fetchComments(postId: "p1")
        await viewModel.loadMoreComments(postId: "p1")

        XCTAssertEqual(viewModel.comments.count, 20)
        XCTAssertTrue(viewModel.hasMoreComments)
    }

    /// 最後のページを読んだら、追記したうえで「さらに読み込む」を消すこと（既存挙動の回帰防止）
    func testLoadMoreAppendsAndEndsOnLastPage() async {
        let firestore = MockFirestoreServiceForComments()
        firestore.commentPages = [
            (comments: makeComments(20), lastDocument: nil, hasMore: true),
            (comments: makeComments(3), lastDocument: nil, hasMore: false),
        ]
        let viewModel = CommentViewModel(firestoreService: firestore, authService: MockAuthService())

        await viewModel.fetchComments(postId: "p1")
        await viewModel.loadMoreComments(postId: "p1")

        XCTAssertEqual(viewModel.comments.count, 23)
        XCTAssertFalse(viewModel.hasMoreComments)
    }

    // MARK: - 読み込みの失敗と再読み込み（Sprint 1・PR #305）⭐️

    /// 読み込みが終わるまでは「終わった」印が立たない（「まだコメントはありません」を一瞬出さないため）
    func testInitialLoadIsNotFinishedBeforeFetching() {
        let viewModel = CommentViewModel(
            firestoreService: MockFirestoreServiceForComments(), authService: MockAuthService(),
            reportsPostDetailAnalytics: true, sendAnalytics: { _, _ in }
        )
        XCTAssertFalse(viewModel.hasFinishedInitialLoad)
        XCTAssertNil(viewModel.loadError)
    }

    /// 失敗したら種類を覚えて送り、再読み込みで成功したら消す
    func testFetchFailureThenReload() async {
        let firestore = MockFirestoreServiceForComments()
        firestore.fetchCommentsError = FirestoreServiceError.fetchFailed(
            NSError(domain: FirestoreErrorDomain, code: FirestoreErrorCode.deadlineExceeded.rawValue)
        )
        var sent: [(name: String, parameters: [String: Any]?)] = []
        let viewModel = CommentViewModel(
            firestoreService: firestore, authService: MockAuthService(),
            reportsPostDetailAnalytics: true,
            sendAnalytics: { name, parameters in sent.append((name, parameters)) }
        )

        await viewModel.fetchComments(postId: "p1")

        XCTAssertEqual(viewModel.loadError, .timeout)
        XCTAssertTrue(viewModel.hasFinishedInitialLoad)
        XCTAssertTrue(viewModel.comments.isEmpty)
        XCTAssertEqual(sent.map(\.name), ["post_detail_load_failed"])
        XCTAssertEqual(sent.first?.parameters?["target"] as? String, "comments")
        XCTAssertEqual(sent.first?.parameters?["error_type"] as? String, "timeout")

        firestore.fetchCommentsError = nil
        firestore.commentPages = [(comments: makeComments(2), lastDocument: nil, hasMore: false)]
        await viewModel.reload(postId: "p1")

        XCTAssertNil(viewModel.loadError)
        XCTAssertEqual(viewModel.comments.count, 2)
        XCTAssertEqual(sent.map(\.name), ["post_detail_load_failed", "post_detail_reload_tapped"])
        XCTAssertEqual(sent.last?.parameters?["target"] as? String, "comments")
    }

    /// 投稿詳細でない画面（空を仰ぐのコメントのシート）では、失敗は覚えるが計測は送らない
    func testFailureIsNotReportedOutsidePostDetail() async {
        let firestore = MockFirestoreServiceForComments()
        firestore.fetchCommentsError = URLError(.notConnectedToInternet)
        var sent: [String] = []
        let viewModel = CommentViewModel(
            firestoreService: firestore, authService: MockAuthService(),
            sendAnalytics: { name, _ in sent.append(name) }
        )

        await viewModel.fetchComments(postId: "p1")
        await viewModel.reload(postId: "p1")

        XCTAssertEqual(viewModel.loadError, .network, "再読み込みのボタンは出せるよう、失敗の種類は覚える")
        XCTAssertTrue(sent.isEmpty, "投稿詳細でない画面の失敗を post_detail_* として送らない")
    }

    // MARK: - Helpers

    /// テスト用のコメントを count 件作る
    private func makeComments(_ count: Int) -> [Comment] {
        (0 ..< count).map { index in
            Comment(userId: "u1", postId: "p1", content: "コメント\(index)")
        }
    }
}

/// CommentViewModel 専用のモック（必要メソッドのみ override・他は protocol extension のデフォルト）
private final class MockFirestoreServiceForComments: FirestoreServiceProtocol {
    var userToReturn: User?
    var fetchUserError: Error?
    var capturedAuthorName: String?
    var capturedAuthorPhotoURL: String?
    var addCommentWasCalled = false
    /// fetchComments を失敗させたいときに設定する（Sprint 1・PR #305）
    var fetchCommentsError: Error?
    /// fetchComments が返すページ（呼ばれるたびに先頭から 1 つずつ取り出す）
    var commentPages: [(comments: [Comment], lastDocument: DocumentSnapshot?, hasMore: Bool)] = []

    func fetchUser(userId: String) async throws -> User {
        if let error = fetchUserError { throw error }
        if let user = userToReturn { return user }
        throw NSError(domain: "MockFirestoreServiceForComments", code: 404)
    }

    func fetchComments(
        postId _: String,
        limit _: Int,
        lastDocument _: DocumentSnapshot?
    ) async throws -> (comments: [Comment], lastDocument: DocumentSnapshot?, hasMore: Bool) {
        if let fetchCommentsError { throw fetchCommentsError }
        guard !commentPages.isEmpty else {
            XCTFail("fetchComments が用意したページ数より多く呼ばれた")
            return (comments: [], lastDocument: nil, hasMore: false)
        }
        return commentPages.removeFirst()
    }

    func addComment(postId: String, userId: String, content: String, authorName: String?, authorPhotoURL: String?) async throws -> Comment {
        addCommentWasCalled = true
        capturedAuthorName = authorName
        capturedAuthorPhotoURL = authorPhotoURL
        return Comment(
            userId: userId,
            postId: postId,
            content: content,
            authorName: authorName,
            authorPhotoURL: authorPhotoURL
        )
    }
}
