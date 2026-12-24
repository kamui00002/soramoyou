//
//  SkyGazeOverlayContentTests.swift
//  SoramoyouTests
//
//  「空を仰ぐ」の重ね表示が何を出すかの決まり（純関数 `SkyGazeOverlayContent`）の試験 ⭐️（sky-gaze 6.1）
//
//  確かめること:
//  1. 場所の文字（要件 6.6）: 両方ある → 「都道府県 市区町村」／都道府県だけ／市区町村だけ／どちらも無い → 札を出さない／
//     目印の名前（landmark）があっても出ない／空白だけの文字は無いのと同じ
//  2. 札（要件 6.5）: 投稿に保存されている物だけを、時間帯 → 空の種類 → 場所 の順に。アイコンと名前はホームのカードと同じ物
//  3. 撮った人（要件 6.3・10.5）: 引けた → 名前とアイコン／引けない（ログイン中）→ 「ユーザー」と既定のアイコン／
//     ゲスト → 欄そのものを出さない／自分の投稿 → 押しても開かない
//  4. 読み上げの名前（要件 13.2）: 「いいね、128 件」「コメント、3 件」・撮った人の欄
//  5. `.overlay` の見た目の、付いていないときの色は白
//
//  期待の値は、ここに直接書く（入力から作った値どうしを比べると、何もしない実装でも緑になるため）。
//  通信・Firebase には触らない。
//

@testable import Soramoyou
import SwiftUI
import XCTest

final class SkyGazeOverlayContentTests: XCTestCase {
    // MARK: - 1. 場所の文字

    func testPlaceShowsPrefectureAndCityWithASpace() {
        XCTAssertEqual(SkyGazeOverlayContent.placeText(prefecture: "東京都", city: "渋谷区"), "東京都 渋谷区")
    }

    func testPlaceShowsOnlyThePrefectureWhenCityIsMissing() {
        XCTAssertEqual(SkyGazeOverlayContent.placeText(prefecture: "東京都", city: nil), "東京都")
    }

    func testPlaceShowsOnlyTheCityWhenPrefectureIsMissing() {
        XCTAssertEqual(SkyGazeOverlayContent.placeText(prefecture: nil, city: "渋谷区"), "渋谷区")
    }

    func testPlaceIsNilWhenBothAreMissing() {
        XCTAssertNil(SkyGazeOverlayContent.placeText(prefecture: nil, city: nil))
    }

    func testPlaceTreatsBlankTextAsMissing() {
        XCTAssertNil(SkyGazeOverlayContent.placeText(prefecture: " ", city: ""))
        XCTAssertEqual(SkyGazeOverlayContent.placeText(prefecture: "", city: "渋谷区"), "渋谷区")
    }

    func testLandmarkIsNeverShownInThePlaceTag() {
        // 都道府県・市区町村と一緒に目印の名前と緯度・経度があっても、札は都道府県と市区町村だけ
        let post = makePost(location: Location(latitude: 35.6, longitude: 139.7, city: "渋谷区", prefecture: "東京都", landmark: "目印の名前"))
        let tags = SkyGazeOverlayContent.makeTags(post: post)
        XCTAssertEqual(tags, [SkyGazeOverlayContent.Tag(kind: .place, text: "東京都 渋谷区", systemImage: "location.fill")])
    }

    func testLandmarkOnlyLocationShowsNoPlaceTag() {
        // 目印の名前しか無い場所は、場所の札そのものを出さない
        let post = makePost(location: Location(latitude: 35.6, longitude: 139.7, city: nil, prefecture: nil, landmark: "目印の名前"))
        XCTAssertEqual(SkyGazeOverlayContent.makeTags(post: post), [])
    }

    // MARK: - 2. 札

    func testTagsAreInTheOrderTimeSkyPlaceWithTheHomeCardIconsAndNames() {
        let post = makePost(
            location: Location(latitude: 0, longitude: 0, city: "渋谷区", prefecture: "東京都"),
            timeOfDay: .evening,
            skyType: .sunset
        )
        XCTAssertEqual(
            SkyGazeOverlayContent.makeTags(post: post),
            [
                SkyGazeOverlayContent.Tag(kind: .timeOfDay, text: "夕方", systemImage: "sunset"),
                SkyGazeOverlayContent.Tag(kind: .skyType, text: "夕焼け", systemImage: "sunset.fill"),
                SkyGazeOverlayContent.Tag(kind: .place, text: "東京都 渋谷区", systemImage: "location.fill"),
            ]
        )
    }

    func testOnlySavedTagsAreShown() {
        // 空の種類だけが保存された投稿は、空の種類の札だけ
        let post = makePost(skyType: .cloudy)
        XCTAssertEqual(
            SkyGazeOverlayContent.makeTags(post: post),
            [SkyGazeOverlayContent.Tag(kind: .skyType, text: "曇り", systemImage: "cloud.fill")]
        )
    }

    func testNoTagsWhenNothingIsSaved() {
        XCTAssertEqual(SkyGazeOverlayContent.makeTags(post: makePost()), [])
    }

    // MARK: - 3. 撮った人

    func testSignedInViewerSeesTheAuthorsNameAndIcon() {
        let post = makePost(userId: "author-1")
        let profile = PublicProfile(id: "author-1", displayName: "そらの人", photoURL: "https://example.com/a.jpg")
        let content = SkyGazeOverlayContent.make(post: post, author: profile, viewerId: "viewer-1")
        XCTAssertEqual(
            content.author,
            SkyGazeOverlayContent.Author(name: "そらの人", photoURL: "https://example.com/a.jpg", opensProfile: true)
        )
    }

    func testSignedInViewerSeesFallbackNameWhenTheProfileIsMissing() {
        // 読めていない・読めなかった（author が nil）→ 「ユーザー」と既定のアイコン（photoURL が nil）
        let content = SkyGazeOverlayContent.make(post: makePost(userId: "author-1"), author: nil, viewerId: "viewer-1")
        XCTAssertEqual(content.author, SkyGazeOverlayContent.Author(name: "ユーザー", photoURL: nil, opensProfile: true))
    }

    func testSignedInViewerSeesFallbackNameWhenTheNameIsBlank() {
        let profile = PublicProfile(id: "author-1", displayName: "  ", photoURL: "")
        let content = SkyGazeOverlayContent.make(post: makePost(userId: "author-1"), author: profile, viewerId: "viewer-1")
        XCTAssertEqual(content.author, SkyGazeOverlayContent.Author(name: "ユーザー", photoURL: nil, opensProfile: true))
    }

    func testGuestNeverSeesTheAuthorRow() {
        // ゲストには、プロフィールが手元にあっても欄そのものを出さない（要件 10.5）
        let profile = PublicProfile(id: "author-1", displayName: "そらの人")
        let content = SkyGazeOverlayContent.make(post: makePost(userId: "author-1"), author: profile, viewerId: nil)
        XCTAssertNil(content.author)
    }

    func testGuestStillSeesTheTags() {
        // ゲストでも札は出す（撮った人の欄だけを出さない）
        let content = SkyGazeOverlayContent.make(post: makePost(skyType: .clear), author: nil, viewerId: nil)
        XCTAssertEqual(content.tags, [SkyGazeOverlayContent.Tag(kind: .skyType, text: "晴れ", systemImage: "sun.max.fill")])
    }

    func testOwnPostDoesNotOpenTheProfile() {
        let profile = PublicProfile(id: "me", displayName: "わたし")
        let content = SkyGazeOverlayContent.make(post: makePost(userId: "me"), author: profile, viewerId: "me")
        XCTAssertEqual(content.author, SkyGazeOverlayContent.Author(name: "わたし", photoURL: nil, opensProfile: false))
    }

    // MARK: - 4. 読み上げの名前

    func testLikeAccessibilityLabel() {
        XCTAssertEqual(SkyGazeOverlayContent.likeAccessibilityLabel(count: 128), "いいね、128 件")
        XCTAssertEqual(SkyGazeOverlayContent.likeAccessibilityLabel(count: 0), "いいね、0 件")
    }

    func testLikedButtonIsMarkedSelected() {
        // 付いているときだけ「選択済み」の印（名前は「いいね、128 件」のまま）
        XCTAssertEqual(SkyGazeOverlayContent.likeAccessibilityTraits(isLiked: true), .isSelected)
    }

    func testUnlikedButtonHasNoSelectedMark() {
        XCTAssertEqual(SkyGazeOverlayContent.likeAccessibilityTraits(isLiked: false), [])
    }

    func testCommentAccessibilityLabel() {
        XCTAssertEqual(SkyGazeOverlayContent.commentAccessibilityLabel(count: 3), "コメント、3 件")
    }

    func testAuthorAccessibilityLabel() {
        XCTAssertEqual(
            SkyGazeOverlayContent.Author(name: "そらの人", photoURL: nil, opensProfile: true).accessibilityLabel,
            "投稿者 そらの人 のプロフィールを開く"
        )
        XCTAssertEqual(
            SkyGazeOverlayContent.Author(name: "わたし", photoURL: nil, opensProfile: false).accessibilityLabel,
            "投稿者 わたし"
        )
    }

    // MARK: - 5. `.overlay` の色

    func testOverlayStyleOffColorIsWhite() {
        XCTAssertEqual(PostReactionButtonStyle.overlay.offColor, Color.white)
    }

    // MARK: - Helpers

    /// 試験用の投稿（写真は中身の無い 1 枚。札に関わる値だけを変えられる）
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
