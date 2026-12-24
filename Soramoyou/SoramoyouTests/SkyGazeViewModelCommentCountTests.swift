//
//  SkyGazeViewModelCommentCountTests.swift
//  SoramoyouTests
//
//  「空を仰ぐ」の VM の、コメント数の口（`applyCommentCountChange`）の試験 ⭐️（sky-gaze 6.3・要件 8.3）
//
//  - 送れたら +1・消せたら −1 が、並べた投稿の写しの `commentsCount` に入る（重ね表示のボタンはこの値を出す）
//  - 0 未満にはしない・並べていない ID なら何もしない・ほかの投稿は変えない
//  - 変わったら画面へ届く（objectWillChange が出る）。変わらないときは出さない
//
//  偽物の Firestore と順番を作る係は、SkyGazeFeedTests.swift・SkyGazeViewModelTests.swift の物を使う
//  （並べる投稿のコメント数は 0 から始まる）。
//

import Combine
import Foundation
@testable import Soramoyou
import XCTest

@MainActor
final class SkyGazeViewModelCommentCountTests: XCTestCase {
    /// 画面へ届いたかを数える購読（試験ごとに作り直す）
    private var cancellables: Set<AnyCancellable> = []

    override func tearDown() {
        cancellables = []
        super.tearDown()
    }

    // MARK: - 増減

    /// +1 で 1 になり、もう一度 +1 で 2、−1 で 1 に戻る
    func testApply_送れたらプラス1消せたらマイナス1() async {
        let viewModel = await makeLoadedViewModel()
        XCTAssertEqual(commentsCount(viewModel, "post-020"), 0, "前提: 0 から始まる")

        viewModel.applyCommentCountChange(postID: "post-020", delta: 1)
        XCTAssertEqual(commentsCount(viewModel, "post-020"), 1)

        viewModel.applyCommentCountChange(postID: "post-020", delta: 1)
        XCTAssertEqual(commentsCount(viewModel, "post-020"), 2)

        viewModel.applyCommentCountChange(postID: "post-020", delta: -1)
        XCTAssertEqual(commentsCount(viewModel, "post-020"), 1)
    }

    /// 0 のときに −1 が来ても 0 のまま（0 未満にしない）
    func testApply_0未満にしない() async {
        let viewModel = await makeLoadedViewModel()

        viewModel.applyCommentCountChange(postID: "post-020", delta: -1)

        XCTAssertEqual(commentsCount(viewModel, "post-020"), 0)
    }

    /// 変えた投稿だけが変わり、ほかの投稿は 0 のまま
    func testApply_ほかの投稿は変えない() async {
        let viewModel = await makeLoadedViewModel()

        viewModel.applyCommentCountChange(postID: "post-020", delta: 1)

        XCTAssertEqual(commentsCount(viewModel, "post-010"), 0)
        XCTAssertEqual(commentsCount(viewModel, "post-030"), 0)
    }

    /// 並べていない ID なら何もしない（並びも、ほかの投稿も変えない。画面へも届けない）
    func testApply_並べていないIDなら何もしない() async {
        let viewModel = await makeLoadedViewModel()
        let pagesBefore = viewModel.pages
        var changes = 0
        viewModel.objectWillChange.sink { changes += 1 }.store(in: &cancellables)

        viewModel.applyCommentCountChange(postID: "post-999", delta: 1)

        XCTAssertEqual(changes, 0, "画面へ届けない")
        XCTAssertEqual(viewModel.pages, pagesBefore, "並びは変えない")
        XCTAssertNil(viewModel.post(for: .post("post-999")), "並べていない投稿を足さない")
        XCTAssertEqual(commentsCount(viewModel, "post-010"), 0)
    }

    // MARK: - 画面へ届く

    /// 変わったら画面へ届く（objectWillChange が出る）
    func testApply_変わったら画面へ届く() async {
        let viewModel = await makeLoadedViewModel()
        var changes = 0
        viewModel.objectWillChange.sink { changes += 1 }.store(in: &cancellables)

        viewModel.applyCommentCountChange(postID: "post-020", delta: 1)

        XCTAssertGreaterThanOrEqual(changes, 1, "変わったら画面へ届く")
    }

    /// 変わらないとき（0 のまま −1）は画面へ届けない
    func testApply_変わらないときは画面へ届けない() async {
        let viewModel = await makeLoadedViewModel()
        var changes = 0
        viewModel.objectWillChange.sink { changes += 1 }.store(in: &cancellables)

        viewModel.applyCommentCountChange(postID: "post-020", delta: -1)

        XCTAssertEqual(changes, 0)
    }

    // MARK: - 読み直し

    /// 新しい順番で読み直すと、サーバーの値（偽物では 0）に戻る
    func testApply_新しい順番で読み直すとサーバーの値に戻る() async {
        let viewModel = await makeLoadedViewModel()
        viewModel.applyCommentCountChange(postID: "post-020", delta: 1)
        XCTAssertEqual(commentsCount(viewModel, "post-020"), 1, "前提: 増えた")

        await viewModel.startNewRound()

        XCTAssertEqual(commentsCount(viewModel, "post-020"), 0)
    }

    // MARK: - Helpers

    /// 投稿 post-010 〜 post-050 を並べ終えた VM（ゲストで読む＝ブロックの一覧と撮った人は読まない）
    private func makeLoadedViewModel() async -> SkyGazeViewModel {
        let ids = (1 ... 5).map { String(format: "post-%03d", $0 * 10) }
        let fake = SkyGazeFakeFirestoreService(ids: ids)
        let maker = SkyGazeFeedMaker(startIDs: ["post-000"], pageSize: 10)
        let viewModel = SkyGazeViewModel(
            firestoreService: fake,
            notificationCenter: NotificationCenter(),
            makeFeed: { maker.make($0) }
        )
        await viewModel.loadIfNeeded(viewerId: nil)
        XCTAssertNotNil(viewModel.post(for: .post("post-020")), "前提: 並べ終えた")
        return viewModel
    }

    /// 並べた投稿の写しのコメント数（並べていなければ nil）
    private func commentsCount(_ viewModel: SkyGazeViewModel, _ id: String) -> Int? {
        viewModel.post(for: .post(id))?.commentsCount
    }
}
