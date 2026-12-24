//
//  SkyGazeVoiceOverRuleTests.swift
//  SoramoyouTests
//
//  「空を仰ぐ」の VoiceOver の決まり（純関数 `SkyGazeVoiceOverRule`）の試験 ⭐️（sky-gaze 6.6・要件 13.1）
//
//  確かめること:
//  1. 行き先: 真ん中から次・前／最初のページの前は nil／最後のページの次は nil／並びに無いページは nil／空の並びは nil／
//     投稿のページから 1 巡・続きを読めないページへ進める・戻れる
//  2. 進んだ先で読む文: 撮った人＋札を「、」でつなぐ（2026-12-24 の決定の形）／自分の投稿でも「のプロフィールを開く」が入らない／
//     プロフィールが引けない → 「投稿者 ユーザー」／ゲスト → 札だけ／何も無い → 「空の写真」／札なし → 「投稿者 名前」だけ／
//     1 巡 → 「すべての空を見終わりました」／続きを読めない → 「続きを読み込めませんでした」／余白だけ → 知らせない
//  3. 操作の名前: 「次の空」「前の空」
//  4. 入れ物の識別子の 3 通り
//
//  期待の文字は、ここに直接書く（入力から作った値どうしを比べると、何もしない実装でも緑になるため）。
//  通信・Firebase には触らない。
//

@testable import Soramoyou
import XCTest

final class SkyGazeVoiceOverRuleTests: XCTestCase {
    // MARK: - 1. 行き先

    /// 並び: 投稿 3 枚 → 1 巡
    private let pages: [SkyGazePage] = [.post("a"), .post("b"), .post("c"), .finished]

    func testNextFromTheMiddleIsTheFollowingPage() {
        XCTAssertEqual(SkyGazeVoiceOverRule.destination(from: .post("b"), in: pages, step: .next), .post("c"))
    }

    func testPreviousFromTheMiddleIsThePrecedingPage() {
        XCTAssertEqual(SkyGazeVoiceOverRule.destination(from: .post("b"), in: pages, step: .previous), .post("a"))
    }

    func testPreviousFromTheFirstPageIsNil() {
        XCTAssertNil(SkyGazeVoiceOverRule.destination(from: .post("a"), in: pages, step: .previous))
    }

    func testNextFromTheLastPageIsNil() {
        XCTAssertNil(SkyGazeVoiceOverRule.destination(from: .finished, in: pages, step: .next))
    }

    func testPageNotInTheListHasNoDestination() {
        // 並びから抜けたばかりのページ（ページ送りはまだ描いていることがある）からは、どちらへも進まない
        XCTAssertNil(SkyGazeVoiceOverRule.destination(from: .post("gone"), in: pages, step: .next))
        XCTAssertNil(SkyGazeVoiceOverRule.destination(from: .post("gone"), in: pages, step: .previous))
    }

    func testEmptyListHasNoDestination() {
        XCTAssertNil(SkyGazeVoiceOverRule.destination(from: .post("a"), in: [], step: .next))
        XCTAssertNil(SkyGazeVoiceOverRule.destination(from: .post("a"), in: [], step: .previous))
    }

    func testCanMoveToAndBackFromTheFinishedPage() {
        XCTAssertEqual(SkyGazeVoiceOverRule.destination(from: .post("c"), in: pages, step: .next), .finished)
        XCTAssertEqual(SkyGazeVoiceOverRule.destination(from: .finished, in: pages, step: .previous), .post("c"))
    }

    func testCanMoveToAndBackFromTheLoadFailedPage() {
        let withFailure: [SkyGazePage] = [.post("a"), .loadFailed]
        XCTAssertEqual(SkyGazeVoiceOverRule.destination(from: .post("a"), in: withFailure, step: .next), .loadFailed)
        XCTAssertEqual(SkyGazeVoiceOverRule.destination(from: .loadFailed, in: withFailure, step: .previous), .post("a"))
    }

    // MARK: - 2. 進んだ先で読む文

    func testSignedInWithAuthorAndThreeTagsJoinsThemWithCommas() {
        // 札の文字は時間帯（evening＝夕方）・空の種類（sunset＝夕焼け）の表示名と、場所の「都道府県 市区町村」
        let post = makePost(
            userId: "author-1",
            location: Location(latitude: 0, longitude: 0, city: "渋谷区", prefecture: "東京都"),
            timeOfDay: .evening,
            skyType: .sunset
        )
        let profile = PublicProfile(id: "author-1", displayName: "そらさん")
        XCTAssertEqual(
            SkyGazeVoiceOverRule.announcement(for: .slide(post), author: profile, viewerId: "viewer-1"),
            "投稿者 そらさん、夕方、夕焼け、東京都 渋谷区"
        )
    }

    func testOwnPostDoesNotSayOpenTheProfile() {
        let post = makePost(userId: "me", skyType: .clear)
        let profile = PublicProfile(id: "me", displayName: "わたし")
        let text = SkyGazeVoiceOverRule.announcement(for: .slide(post), author: profile, viewerId: "me")
        XCTAssertEqual(text, "投稿者 わたし、晴れ")
        XCTAssertFalse(text?.contains("のプロフィールを開く") ?? true, "自分の投稿に「のプロフィールを開く」が入った")
    }

    func testOtherPersonsPostDoesNotSayOpenTheProfileEither() {
        // 押せる欄の読み上げ（「…のプロフィールを開く」）とは違い、進んだ先の知らせには付けない
        let post = makePost(userId: "author-1", skyType: .clear)
        let profile = PublicProfile(id: "author-1", displayName: "そらさん")
        XCTAssertEqual(SkyGazeVoiceOverRule.announcement(for: .slide(post), author: profile, viewerId: "viewer-1"), "投稿者 そらさん、晴れ")
    }

    func testMissingProfileSaysTheFallbackName() {
        let post = makePost(userId: "author-1", skyType: .cloudy)
        let text = SkyGazeVoiceOverRule.announcement(for: .slide(post), author: nil, viewerId: "viewer-1")
        XCTAssertEqual(text, "投稿者 ユーザー、曇り")
        XCTAssertTrue(text?.hasPrefix("投稿者 ユーザー") ?? false)
    }

    func testGuestHearsOnlyTheTags() {
        // ゲストには撮った人を読まない（要件 10.5。プロフィールが手元にあっても）
        let post = makePost(userId: "author-1", timeOfDay: .evening, skyType: .sunset)
        let profile = PublicProfile(id: "author-1", displayName: "そらさん")
        XCTAssertEqual(SkyGazeVoiceOverRule.announcement(for: .slide(post), author: profile, viewerId: nil), "夕方、夕焼け")
    }

    func testGuestWithNoTagsHearsSkyPhoto() {
        let post = makePost(userId: "author-1")
        XCTAssertEqual(SkyGazeVoiceOverRule.announcement(for: .slide(post), author: nil, viewerId: nil), "空の写真")
    }

    func testSignedInWithNoTagsHearsOnlyTheAuthor() {
        let post = makePost(userId: "author-1")
        let profile = PublicProfile(id: "author-1", displayName: "そらさん")
        XCTAssertEqual(SkyGazeVoiceOverRule.announcement(for: .slide(post), author: profile, viewerId: "viewer-1"), "投稿者 そらさん")
    }

    func testFinishedPageSaysAllSkiesSeen() {
        XCTAssertEqual(SkyGazeVoiceOverRule.announcement(for: .finished, author: nil, viewerId: "viewer-1"), "すべての空を見終わりました")
    }

    func testLoadFailedPageSaysCouldNotLoadMore() {
        XCTAssertEqual(SkyGazeVoiceOverRule.announcement(for: .loadFailed, author: nil, viewerId: "viewer-1"), "続きを読み込めませんでした")
    }

    func testBlankPageSaysNothing() {
        XCTAssertNil(SkyGazeVoiceOverRule.announcement(for: .blank, author: nil, viewerId: "viewer-1"))
    }

    // MARK: - 3. 操作の名前

    func testActionNames() {
        XCTAssertEqual(SkyGazeVoiceOverStep.next.actionName, "次の空")
        XCTAssertEqual(SkyGazeVoiceOverStep.previous.actionName, "前の空")
    }

    // MARK: - 4. 入れ物の識別子

    func testContainerIdentifiers() {
        XCTAssertEqual(SkyGazeVoiceOverPaging.identifier(for: .post("post-1")), "SkyGazeVoiceOver.page.post-1")
        XCTAssertEqual(SkyGazeVoiceOverPaging.identifier(for: .finished), "SkyGazeVoiceOver.page.finished")
        XCTAssertEqual(SkyGazeVoiceOverPaging.identifier(for: .loadFailed), "SkyGazeVoiceOver.page.loadFailed")
    }

    // MARK: - Helpers

    /// 試験用の投稿（写真は中身の無い 1 枚。札に関わる値だけを変えられる。SkyGazeOverlayContentTests と同じ形）
    private func makePost(
        userId: String = "author-1",
        location: Location? = nil,
        timeOfDay: TimeOfDay? = nil,
        skyType: SkyType? = nil
    ) -> Post {
        Post(
            id: "post-1",
            userId: userId,
            images: [ImageInfo(url: "", width: 100, height: 100, order: 0)],
            location: location,
            timeOfDay: timeOfDay,
            skyType: skyType
        )
    }
}
