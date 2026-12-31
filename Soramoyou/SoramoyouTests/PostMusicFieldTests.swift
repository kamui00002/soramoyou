//
//  PostMusicFieldTests.swift
//  SoramoyouTests
//
//  ⭐️ 投稿に付けた曲の ID（Firestore `posts.musicTrackId`）の読み書きを確かめる。
//  - 曲なしのときは、キーごと書かない（"" や null を書かない）
//  - 無い・文字列でない・形の違う値は「曲なし」として読む（投稿は捨てない）
//  - 再編集の seed（PostEditingContext）に写る
//  設計は docs/design-music.md §1.2・§3.3・§3.4。
//

import FirebaseFirestore
@testable import Soramoyou
import XCTest

final class PostMusicFieldTests: XCTestCase {
    // MARK: - Helpers

    /// 曲の ID だけを変えられる投稿
    private func makePost(musicTrackId: String?) -> Post {
        Post(
            id: "p1",
            userId: "u1",
            images: [ImageInfo(url: "https://example.com/a.jpg", width: 100, height: 200, order: 0)],
            caption: "朝の空",
            musicTrackId: musicTrackId,
            visibility: .public
        )
    }

    /// Firestore から読んだ形の投稿。`musicTrackId` に入れる値だけを変えられる（nil ならキーごと無い）
    private func documentData(musicTrackId: Any?) -> [String: Any] {
        var data: [String: Any] = [
            "postId": "p1",
            "userId": "u1",
            "images": [["url": "https://example.com/a.jpg", "width": 100, "height": 200, "order": 0]],
            "caption": "朝の空",
            "visibility": "public",
            "likesCount": 3,
            "commentsCount": 1,
            "createdAt": Timestamp(date: Date(timeIntervalSince1970: 1_780_000_000)),
            "updatedAt": Timestamp(date: Date(timeIntervalSince1970: 1_780_000_000)),
        ]
        if let musicTrackId {
            data["musicTrackId"] = musicTrackId
        }
        return data
    }

    // MARK: - 書く

    /// 曲つきなら `musicTrackId` に文字列で入り、曲を外すとそのキーだけが消えること
    ///
    /// 更新（updatePost）はこのデータでドキュメント全体を上書きするので、キーが無ければ Firestore からも消える。
    func testKeyIsWrittenOnlyWhenMusicIsAttached() {
        let withMusic = makePost(musicTrackId: "sora-001").toFirestoreData()
        let withoutMusic = makePost(musicTrackId: nil).toFirestoreData()

        XCTAssertEqual(withMusic["musicTrackId"] as? String, "sora-001")
        XCTAssertEqual(
            Set(withMusic.keys).subtracting(withoutMusic.keys),
            ["musicTrackId"],
            "曲なしのときは \"\" や null を書かず、キーごと無くす"
        )
    }

    // MARK: - 読む

    /// 書いたデータを読み直しても、曲の ID が残ること
    func testMusicTrackIdRoundTrips() throws {
        let data = makePost(musicTrackId: "sora-001").toFirestoreData()

        XCTAssertEqual(try Post(from: data).musicTrackId, "sora-001")
    }

    /// `musicTrackId` の無い投稿（旧版・Android が書いた投稿）が、曲なしとして今までどおり読めること
    func testPostWithoutKeyIsReadAsNoMusic() throws {
        let post = try Post(from: documentData(musicTrackId: nil))

        XCTAssertNil(post.musicTrackId)
        XCTAssertEqual(post.caption, "朝の空")
        XCTAssertEqual(post.likesCount, 3)
    }

    /// 文字列でない・空・形の違う値は曲なしになり、投稿そのものは読めること
    func testInvalidValuesAreReadAsNoMusic() throws {
        // 先に、同じ土台で正しい値（上限の 64 字も）なら読めることを見る（土台が壊れていて全部 nil になるのを見逃さないため）
        XCTAssertEqual(try Post(from: documentData(musicTrackId: "sora-001")).musicTrackId, "sora-001")
        let longest = String(repeating: "a", count: 64)
        XCTAssertEqual(try Post(from: documentData(musicTrackId: longest)).musicTrackId, longest)

        let invalidValues: [(label: String, value: Any)] = [
            ("数値", NSNumber(value: 1)),
            ("null", NSNull()),
            ("配列", ["sora-001"]),
            ("空文字", ""),
            ("大文字", "Sora-001"),
            ("使えない記号", "sora_001"),
            ("パスに見える値", "../sora-001"),
            ("末尾の改行", "sora-001\n"),
            ("65 字", String(repeating: "a", count: 65)),
        ]
        for (label, value) in invalidValues {
            let post = try Post(from: documentData(musicTrackId: value))
            XCTAssertNil(post.musicTrackId, label)
            XCTAssertEqual(post.caption, "朝の空", "\(label): 曲の ID が壊れていても投稿は読める")
        }
    }

    // MARK: - 再編集の seed

    /// 再編集の seed に、曲の ID が写ること（曲なしは曲なしのまま）
    func testPostEditingContextCopiesMusicTrackId() {
        XCTAssertEqual(PostEditingContext(post: makePost(musicTrackId: "sora-001")).musicTrackId, "sora-001")
        XCTAssertNil(PostEditingContext(post: makePost(musicTrackId: nil)).musicTrackId)
    }
}
