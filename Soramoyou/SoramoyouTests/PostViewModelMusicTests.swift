//
//  PostViewModelMusicTests.swift
//  SoramoyouTests
//
//  ⭐️ 曲つきの投稿を再編集して保存しても、曲が残ることを確かめる。
//  再編集の保存（FirestoreService.updatePost）はドキュメント全体の上書きなので、
//  途中のどこか 1 か所でも曲の ID を写し忘れると、エラーも出ずに曲が消える。
//  そこで「Firestore から読んだ投稿 → 再編集の seed → ViewModel → 書き戻すデータ」を端から端まで通す。
//  savePost() を丸ごと通すと、テストの土台のアプリから本番の PostHog に post_completed が送られるため、
//  書き戻す投稿を作る createPost() を直接呼ぶ（PostViewModelRelocateOriginalsTests と同じ方針）。
//  設計は docs/design-music.md §3.4。
//

import FirebaseFirestore
@testable import Soramoyou
import XCTest

@MainActor
final class PostViewModelMusicTests: XCTestCase {
    // MARK: - Helpers

    private func makeViewModel() -> PostViewModel {
        PostViewModel(
            userId: "u1",
            imageService: MockImageService(),
            storageService: MockStorageServiceForRelocate(),
            firestoreService: MockFirestoreService()
        )
    }

    /// Firestore から読んだ形の投稿（気分つき・公開）。曲の ID が nil ならキーごと無い
    private func storedData(musicTrackId: String?) -> [String: Any] {
        var data: [String: Any] = [
            "postId": "p1",
            "userId": "u1",
            "images": [["url": "https://example.com/old.jpg", "width": 100, "height": 200, "order": 0]],
            "caption": "朝の空",
            "mood": "calm",
            "frameId": "calm_classic",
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

    /// 保存のときに Firestore へ書くデータ（画像はアップロード済みのものとして渡す）
    private func dataToSave(from viewModel: PostViewModel) throws -> [String: Any] {
        let uploaded = UploadedImage(
            url: "https://example.com/new.jpg",
            thumbnail: nil,
            width: 100,
            height: 200,
            storagePath: "posts/u1/public/new.jpg",
            thumbnailStoragePath: "thumbnails/u1/public/new_thumb.jpg"
        )
        return try viewModel.createPost(imageURLs: [uploaded]).toFirestoreData()
    }

    // MARK: - 再編集

    /// 曲つきの投稿を再編集して、何も触らずに保存しても曲が残ること
    func testReEditKeepsMusicTrackId() throws {
        let viewModel = makeViewModel()
        try viewModel.seedForEditing(PostEditingContext(post: Post(from: storedData(musicTrackId: "sora-001"))))

        let saved = try dataToSave(from: viewModel)

        XCTAssertEqual(saved["postId"] as? String, "p1", "同じ投稿への上書きになっている")
        XCTAssertEqual(saved["musicTrackId"] as? String, "sora-001")
    }

    /// 再編集でほかの項目（文・気分・公開範囲）を変えても、曲は残ること
    func testReEditKeepsMusicTrackIdWhenOtherFieldsChange() throws {
        let viewModel = makeViewModel()
        try viewModel.seedForEditing(PostEditingContext(post: Post(from: storedData(musicTrackId: "sora-001"))))
        viewModel.caption = "書き直した文"
        // 気分を外すとフレームの項目は消えるが、曲は気分と関係なく残す
        viewModel.selectedMood = nil
        viewModel.visibility = .private

        let saved = try dataToSave(from: viewModel)

        XCTAssertEqual(saved["caption"] as? String, "書き直した文")
        XCTAssertNil(saved["frameId"])
        XCTAssertEqual(saved["visibility"] as? String, "private")
        XCTAssertEqual(saved["musicTrackId"] as? String, "sora-001")
    }

    /// 曲の無い投稿を再編集しても、`musicTrackId` のキーが増えないこと
    func testReEditOfPostWithoutMusicWritesNoKey() throws {
        let viewModel = makeViewModel()
        try viewModel.seedForEditing(PostEditingContext(post: Post(from: storedData(musicTrackId: nil))))

        let saved = try dataToSave(from: viewModel)

        XCTAssertEqual(saved["postId"] as? String, "p1")
        XCTAssertFalse(saved.keys.contains("musicTrackId"))
    }

    // MARK: - 新規投稿

    /// 再編集の後に reset() すると、次の新規投稿に前の投稿の曲が付かないこと
    func testResetClearsMusicTrackIdForNextNewPost() throws {
        let viewModel = makeViewModel()
        try viewModel.seedForEditing(PostEditingContext(post: Post(from: storedData(musicTrackId: "sora-001"))))
        XCTAssertEqual(viewModel.preservedMusicTrackId, "sora-001")

        viewModel.reset()
        let saved = try dataToSave(from: viewModel)

        XCTAssertNotEqual(saved["postId"] as? String, "p1", "新規投稿になっている")
        XCTAssertFalse(saved.keys.contains("musicTrackId"))
    }
}
