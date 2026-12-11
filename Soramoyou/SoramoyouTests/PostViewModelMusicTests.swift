//
//  PostViewModelMusicTests.swift
//  SoramoyouTests
//
//  ⭐️ 投稿に曲を付ける・外す・差し替えると、そのとおりに書かれることと、
//  曲つきの投稿を再編集して保存しても、曲が残ることを確かめる。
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

    private let catalog = FakeMusicCatalog()

    private func makeViewModel() -> PostViewModel {
        PostViewModel(
            userId: "u1",
            imageService: MockImageService(),
            storageService: MockStorageServiceForRelocate(),
            firestoreService: MockFirestoreService(),
            musicCatalog: catalog
        )
    }

    /// 再編集の画面を開いたところ（元の投稿を読み込み済み）の ViewModel
    private func makeReEditViewModel(musicTrackId: String?) throws -> PostViewModel {
        let viewModel = makeViewModel()
        try viewModel.seedForEditing(PostEditingContext(post: Post(from: storedData(musicTrackId: musicTrackId))))
        return viewModel
    }

    /// 選べる曲
    private func track(_ id: String, title: String, mood: String = "calm") throws -> MusicTrack {
        try MusicTrack(id: id, data: [
            "trackId": id,
            "title": title,
            "mood": mood,
            "durationSec": NSNumber(value: 30),
            "storagePath": "music/\(id).m4a",
            "bytes": NSNumber(value: 8),
            "order": NSNumber(value: 0),
            "isActive": NSNumber(value: true),
            "addedAt": Timestamp(date: Date(timeIntervalSince1970: 1_780_000_000)),
        ])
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

    /// 新規投稿で曲を選ぶと、その曲の ID が書かれること
    func testNewPostWritesSelectedTrackId() throws {
        let viewModel = makeViewModel()

        try viewModel.selectMusicTrack(track("sora-001", title: "あさやけ"))

        XCTAssertEqual(try dataToSave(from: viewModel)["musicTrackId"] as? String, "sora-001")
    }

    /// 選んだ後に「曲なし」に戻すと、キーごと書かれないこと
    func testNewPostWritesNoKeyAfterDeselecting() throws {
        let viewModel = makeViewModel()
        try viewModel.selectMusicTrack(track("sora-001", title: "あさやけ"))

        viewModel.selectMusicTrack(nil)

        XCTAssertFalse(try dataToSave(from: viewModel).keys.contains("musicTrackId"))
    }

    /// 曲を選んだ後に reset() すると、次の新規投稿にその曲が付かず、次の再編集で元の曲が残ること
    func testResetClearsSelectedTrack() throws {
        let viewModel = makeViewModel()
        try viewModel.selectMusicTrack(track("sora-001", title: "あさやけ"))

        viewModel.reset()

        XCTAssertNil(viewModel.selectedMusicTrack)
        XCTAssertFalse(try dataToSave(from: viewModel).keys.contains("musicTrackId"))

        // 「触った」の印も消えていないと、ここで元の曲が消える
        try viewModel.seedForEditing(PostEditingContext(post: Post(from: storedData(musicTrackId: "sora-009"))))
        XCTAssertEqual(try dataToSave(from: viewModel)["musicTrackId"] as? String, "sora-009")
    }

    // MARK: - 再編集で付ける・外す・差し替える

    /// 曲の無い投稿に、再編集で曲を付けられること
    func testReEditAddsTrack() throws {
        let viewModel = try makeReEditViewModel(musicTrackId: nil)

        try viewModel.selectMusicTrack(track("sora-002", title: "ひこうき雲"))

        XCTAssertEqual(try dataToSave(from: viewModel)["musicTrackId"] as? String, "sora-002")
    }

    /// 再編集で別の曲に差し替えられること
    func testReEditReplacesTrack() throws {
        let viewModel = try makeReEditViewModel(musicTrackId: "sora-001")

        try viewModel.selectMusicTrack(track("sora-002", title: "ひこうき雲"))

        XCTAssertEqual(try dataToSave(from: viewModel)["musicTrackId"] as? String, "sora-002")
    }

    /// 再編集で「曲なし」にすると、`musicTrackId` のキーが消えること
    func testReEditRemovesTrack() async throws {
        catalog.tracks = try .success([track("sora-001", title: "あさやけ")])
        let viewModel = try makeReEditViewModel(musicTrackId: "sora-001")
        await viewModel.loadMusicTracks()

        viewModel.selectMusicTrack(nil)

        let saved = try dataToSave(from: viewModel)
        XCTAssertEqual(saved["postId"] as? String, "p1")
        XCTAssertFalse(saved.keys.contains("musicTrackId"))
    }

    // MARK: - 一覧の読み込み

    /// 投稿の気分を渡して一覧を取り、返ってきた順のまま出すこと
    func testLoadMusicTracksPassesPostMood() async throws {
        catalog.tracks = try .success([track("sora-002", title: "ひこうき雲"), track("sora-001", title: "あさやけ")])
        let viewModel = makeViewModel()
        viewModel.selectedMood = .wistful

        await viewModel.loadMusicTracks()

        XCTAssertEqual(catalog.requestedMoods, [.wistful])
        XCTAssertEqual(viewModel.musicTracks.map(\.id), ["sora-002", "sora-001"])
        XCTAssertNil(viewModel.selectedMusicTrack, "新規投稿では、読み込んだだけで曲が付かない")
    }

    /// 再編集では、元の曲が「今付いている曲」として出て、触らずに保存しても残ること
    func testLoadMusicTracksShowsTrackOfReEditedPost() async throws {
        catalog.tracks = try .success([track("sora-002", title: "ひこうき雲"), track("sora-001", title: "あさやけ")])
        let viewModel = try makeReEditViewModel(musicTrackId: "sora-001")

        await viewModel.loadMusicTracks()

        XCTAssertEqual(viewModel.selectedMusicTrack?.title, "あさやけ")
        XCTAssertEqual(try dataToSave(from: viewModel)["musicTrackId"] as? String, "sora-001")
    }

    /// 元の曲が取り下げ済み（一覧に無い）なら、曲なしに見えるが、触らずに保存すると ID は残ること
    func testReEditKeepsWithdrawnTrackId() async throws {
        catalog.tracks = try .success([track("sora-002", title: "ひこうき雲")])
        let viewModel = try makeReEditViewModel(musicTrackId: "sora-001")

        await viewModel.loadMusicTracks()

        XCTAssertNil(viewModel.selectedMusicTrack)
        XCTAssertEqual(try dataToSave(from: viewModel)["musicTrackId"] as? String, "sora-001")
    }

    /// シートを開き直して一覧を取り直しても、利用者が選んだ結果（別の曲・曲なし）が元の曲に戻らないこと
    func testReloadKeepsUsersChoice() async throws {
        let second = try track("sora-002", title: "ひこうき雲")
        catalog.tracks = try .success([track("sora-001", title: "あさやけ"), second])
        let viewModel = try makeReEditViewModel(musicTrackId: "sora-001")
        await viewModel.loadMusicTracks()

        viewModel.selectMusicTrack(second)
        await viewModel.loadMusicTracks()
        XCTAssertEqual(viewModel.selectedMusicTrack?.id, "sora-002")

        viewModel.selectMusicTrack(nil)
        await viewModel.loadMusicTracks()
        XCTAssertNil(viewModel.selectedMusicTrack)
        XCTAssertFalse(try dataToSave(from: viewModel).keys.contains("musicTrackId"))
    }

    /// 一覧が取れないときは空のまま（「曲」の節が出ない）で、投稿を止めるエラーも出さないこと
    func testLoadFailureLeavesTracksEmptyWithoutAlert() async throws {
        catalog.tracks = .failure(URLError(.notConnectedToInternet))
        let viewModel = try makeReEditViewModel(musicTrackId: "sora-001")

        await viewModel.loadMusicTracks()

        XCTAssertEqual(viewModel.musicTracks, [])
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertEqual(try dataToSave(from: viewModel)["musicTrackId"] as? String, "sora-001", "再編集の曲は残る")
    }

    /// 取り直しに失敗しても、前に取れた一覧を使い続けること（シートを開いたときに圏外だった）
    func testReloadFailureKeepsPreviousTracks() async throws {
        catalog.tracks = try .success([track("sora-001", title: "あさやけ")])
        let viewModel = makeViewModel()
        await viewModel.loadMusicTracks()

        catalog.tracks = .failure(URLError(.notConnectedToInternet))
        await viewModel.loadMusicTracks()

        XCTAssertEqual(viewModel.musicTracks.map(\.id), ["sora-001"])
    }

    // MARK: - 計装（design-music.md §6）

    /// 曲なしの投稿は `has_music=false` だけを送ること
    func testPostCompletedParametersWithoutMusic() {
        let parameters = makeViewModel().musicParametersForPostCompleted

        XCTAssertEqual(parameters as NSDictionary, ["has_music": false])
    }

    /// 選んだ曲の ID・曲名・気分を送ること
    func testPostCompletedParametersWithSelectedTrack() throws {
        let viewModel = makeViewModel()
        try viewModel.selectMusicTrack(track("sora-001", title: "あさやけ", mood: "wistful"))

        XCTAssertEqual(viewModel.musicParametersForPostCompleted as NSDictionary, [
            "has_music": true,
            "music_track_id": "sora-001",
            "music_track_title": "あさやけ",
            "music_track_mood": "wistful",
        ])
    }

    /// 再編集で触っていない曲は、一覧から引けたら曲名と気分も、取り下げ済みなら ID だけを送ること
    func testPostCompletedParametersOfUntouchedReEdit() async throws {
        // アプリが知らない気分の曲は "none"
        catalog.tracks = try .success([track("sora-001", title: "あさやけ", mood: "unknown")])
        let published = try makeReEditViewModel(musicTrackId: "sora-001")
        await published.loadMusicTracks()
        XCTAssertEqual(published.musicParametersForPostCompleted as NSDictionary, [
            "has_music": true,
            "music_track_id": "sora-001",
            "music_track_title": "あさやけ",
            "music_track_mood": "none",
        ])

        let withdrawn = try makeReEditViewModel(musicTrackId: "sora-009")
        await withdrawn.loadMusicTracks()
        XCTAssertEqual(withdrawn.musicParametersForPostCompleted as NSDictionary, [
            "has_music": true,
            "music_track_id": "sora-009",
        ])
    }

    /// シートを開いたイベントに、曲の数・投稿の気分・再編集かどうかが入ること
    func testMusicPickerOpenedParameters() async throws {
        catalog.tracks = try .success([track("sora-001", title: "あさやけ"), track("sora-002", title: "ひこうき雲")])
        let newPost = makeViewModel()
        await newPost.loadMusicTracks()
        XCTAssertEqual(newPost.musicPickerOpenedParameters as NSDictionary, [
            "available_count": 2, "post_mood": "none", "is_reedit": false,
        ])

        let reEdit = try makeReEditViewModel(musicTrackId: nil)
        await reEdit.loadMusicTracks()
        XCTAssertEqual(reEdit.musicPickerOpenedParameters as NSDictionary, [
            "available_count": 2, "post_mood": "calm", "is_reedit": true,
        ])
    }

    /// 試聴のイベントと行の読み上げ（知らない気分は、イベントでは "none"・読み上げでは省く）
    func testPickerRowTexts() throws {
        let calm = try track("sora-001", title: "あさやけ")
        let unknownMood = try track("sora-002", title: "ひこうき雲", mood: "unknown")

        XCTAssertEqual(MusicPickerSheet.previewedParameters(for: calm) as NSDictionary, [
            "track_id": "sora-001", "track_title": "あさやけ", "track_mood": "calm",
        ])
        XCTAssertEqual(MusicPickerSheet.previewedParameters(for: unknownMood)["track_mood"] as? String, "none")

        let justAdded = calm.addedAt.addingTimeInterval(60)
        let longAfter = calm.addedAt.addingTimeInterval(365 * 24 * 60 * 60)
        XCTAssertEqual(MusicPickerSheet.accessibilityLabel(for: calm, now: justAdded), "あさやけ、穏やか、新着")
        XCTAssertEqual(MusicPickerSheet.accessibilityLabel(for: unknownMood, now: longAfter), "ひこうき雲")
    }
}

// MARK: - 偽物

/// 決めた一覧を返すだけの偽物
private final class FakeMusicCatalog: MusicCatalogServiceProtocol {
    /// 返す一覧（または失敗）
    var tracks: Result<[MusicTrack], Error> = .success([])
    /// 一覧を取るときに渡された気分（呼ばれた順）
    private(set) var requestedMoods: [Mood?] = []

    func selectableTracks(matching mood: Mood?) async throws -> [MusicTrack] {
        requestedMoods.append(mood)
        return try tracks.get()
    }

    func track(id _: String) async throws -> MusicTrack? {
        fatalError("この試験では使いません")
    }

    func localAudioURL(for _: MusicTrack) async throws -> URL {
        fatalError("この試験では使いません")
    }
}
