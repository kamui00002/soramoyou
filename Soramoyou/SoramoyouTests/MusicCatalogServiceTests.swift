//
//  MusicCatalogServiceTests.swift
//  SoramoyouTests
//
//  曲の一覧（絞り込み・並び・壊れた 1 件の扱い）と、音声の端末への保存を確かめる ⭐️
//  Firestore の読み口と Storage を差し替えるので、エミュレータも通信も使わない。
//

import FirebaseFirestore
@testable import Soramoyou
import UIKit
import XCTest

final class MusicCatalogServiceTests: XCTestCase {
    // MARK: - Setup

    private var dataSource: FakeMusicTrackDataSource!
    private var storage: FakeMusicStorageService!
    /// 音声の保存先（試験ごとに別の一時フォルダ。本物の Caches には触らない）
    private var cacheDirectory: URL!
    /// 送られた解析イベント
    private var events: EventRecorder!

    override func setUp() {
        super.setUp()
        dataSource = FakeMusicTrackDataSource()
        storage = FakeMusicStorageService()
        events = EventRecorder()
        cacheDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MusicCatalogServiceTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: cacheDirectory)
        super.tearDown()
    }

    private func makeService(includesDrafts: Bool = false) -> MusicCatalogService {
        let events = events!
        return MusicCatalogService(
            dataSource: dataSource,
            storage: storage,
            cacheDirectory: cacheDirectory,
            includesDrafts: includesDrafts,
            logEvent: { events.record(name: $0, parameters: $1) }
        )
    }

    /// 曲の文書を作る
    /// - Parameter day: 登録した日（大きいほど新しい）
    private func document(
        _ id: String,
        mood: String = "calm",
        order: Int = 0,
        day: Int = 0,
        isActive: Bool = true,
        bytes: Int = 8
    ) -> MusicTrackDocument {
        MusicTrackDocument(id: id, path: "musicTracks/\(id)", data: [
            "trackId": id,
            "title": "曲 \(id)",
            "mood": mood,
            "durationSec": NSNumber(value: 30),
            "storagePath": "music/\(id).m4a",
            "bytes": NSNumber(value: bytes),
            "order": NSNumber(value: order),
            "isActive": NSNumber(value: isActive),
            "addedAt": Timestamp(date: Date(timeIntervalSince1970: 1_780_000_000 + Double(day) * 86400)),
        ])
    }

    /// 題名（必須の項目）が欠けた、壊れた文書
    private func brokenDocument(_ id: String) -> MusicTrackDocument {
        var data = document(id).data
        data["title"] = nil
        return MusicTrackDocument(id: id, path: "musicTracks/\(id)", data: data)
    }

    private func track(_ id: String, bytes: Int) throws -> MusicTrack {
        try MusicTrack(id: id, data: document(id, bytes: bytes).data)
    }

    // MARK: - 並び

    /// 気分が合う曲 → order の大きい順 → 新しい順に並ぶこと
    func testSelectableTracksSortsByMoodThenOrderThenNewest() async throws {
        dataSource.documents = [
            document("other-old", mood: "dreamy", day: 1),
            document("match-old", mood: "calm", day: 2),
            document("other-pinned", mood: "dreamy", order: 9, day: 0),
            document("match-new", mood: "calm", day: 3),
            document("match-pinned", mood: "calm", order: 1, day: 0),
            document("other-new", mood: "wistful", day: 4),
        ]

        let tracks = try await makeService().selectableTracks(matching: .calm)

        XCTAssertEqual(tracks.map(\.id), [
            "match-pinned", "match-new", "match-old", "other-pinned", "other-new", "other-old",
        ])
    }

    /// 投稿の気分が未選択のときは、気分で並べ替えないこと（気分なしの曲を「合う」と数えて先頭に出さない）
    func testSelectableTracksIgnoresMoodWhenPostHasNoMood() async throws {
        dataSource.documents = [
            document("unknown-mood", mood: "thunderous", day: 1),
            document("newest", mood: "calm", day: 2),
        ]

        let tracks = try await makeService().selectableTracks(matching: nil)

        XCTAssertEqual(tracks.map(\.id), ["newest", "unknown-mood"])
    }

    // MARK: - 下書き

    /// 本番の設定（includesDrafts=false）では、下書き・取り下げ済みの曲を出さないこと
    func testSelectableTracksExcludesInactiveTracksInProduction() async throws {
        dataSource.documents = [document("active"), document("draft", isActive: false)]

        let tracks = try await makeService(includesDrafts: false).selectableTracks(matching: nil)

        XCTAssertEqual(tracks.map(\.id), ["active"])
    }

    /// 開発の設定（includesDrafts=true）では、下書きの曲も出すこと
    func testSelectableTracksIncludesDraftsInDevelopment() async throws {
        dataSource.documents = [document("active", day: 1), document("draft", day: 2, isActive: false)]

        let tracks = try await makeService(includesDrafts: true).selectableTracks(matching: nil)

        XCTAssertEqual(tracks.map(\.id), ["draft", "active"])
    }

    /// 既定値が、ビルドの種類と合っていること
    func testIncludesDraftsByDefaultOnlyInDebugBuild() {
        #if DEBUG
            XCTAssertTrue(MusicCatalogService.includesDraftsByDefault)
        #else
            XCTAssertFalse(MusicCatalogService.includesDraftsByDefault)
        #endif
    }

    // MARK: - 取り直し・壊れた 1 件・失敗

    /// 呼ぶたびに取り直すこと（公開した曲が、アプリを入れ直さずに出る）
    func testSelectableTracksRefetchesEveryTime() async throws {
        let service = makeService()
        dataSource.documents = [document("first")]
        _ = try await service.selectableTracks(matching: nil)

        dataSource.documents = [document("first", day: 0), document("second", day: 1)]
        let tracks = try await service.selectableTracks(matching: nil)

        XCTAssertEqual(tracks.map(\.id), ["second", "first"])
        XCTAssertEqual(dataSource.fetchAllCount, 2)
    }

    /// 壊れた 1 件だけを飛ばして残りを返し、パスと理由の入ったイベントを 1 回送ること
    func testSelectableTracksSkipsBrokenDocumentAndLogsItsPath() async throws {
        dataSource.documents = [document("a", day: 2), brokenDocument("broken"), document("c", day: 1)]

        let tracks = try await makeService().selectableTracks(matching: nil)

        XCTAssertEqual(tracks.map(\.id), ["a", "c"])
        XCTAssertEqual(events.recorded, [
            .init(
                name: "music_track_decode_failed",
                parameters: ["path": "musicTracks/broken", "error": "missingField(\"title\")"]
            ),
        ])
    }

    /// 一覧の取得の失敗（圏外など）が、呼び出し側に伝わること
    func testSelectableTracksThrowsWhenFetchFails() async {
        dataSource.error = FakeMusicNetworkError()

        do {
            _ = try await makeService().selectableTracks(matching: nil)
            XCTFail("取得に失敗したら throw すること")
        } catch {
            XCTAssertTrue(error is FakeMusicNetworkError)
        }
    }

    // MARK: - ID から引く

    /// 一覧を読んでいなければ、1 件だけ読むこと
    func testTrackFetchesSingleDocumentWithoutCatalog() async throws {
        dataSource.documents = [document("sora-001")]

        let track = try await makeService().track(id: "sora-001")

        XCTAssertEqual(track?.id, "sora-001")
        XCTAssertEqual(dataSource.fetchedIDs, ["sora-001"])
        XCTAssertEqual(dataSource.fetchAllCount, 0)
    }

    /// 直前の一覧で公開中なら、通信しないこと
    func testTrackUsesLastCatalogWithoutFetching() async throws {
        dataSource.documents = [document("sora-001")]
        let service = makeService()
        _ = try await service.selectableTracks(matching: nil)

        let track = try await service.track(id: "sora-001")

        XCTAssertEqual(track?.id, "sora-001")
        XCTAssertEqual(dataSource.fetchedIDs, [])
    }

    /// 一覧を読んだときは下書きだった曲・まだ無かった曲が、その後に公開されていれば引けること
    func testTrackRefetchesTrackPublishedAfterLastCatalog() async throws {
        dataSource.documents = [document("draft", isActive: false)]
        let service = makeService()
        _ = try await service.selectableTracks(matching: nil)

        dataSource.documents = [document("draft"), document("added")]
        let published = try await service.track(id: "draft")
        let added = try await service.track(id: "added")

        XCTAssertEqual(published?.id, "draft")
        XCTAssertEqual(added?.id, "added")
        XCTAssertEqual(dataSource.fetchedIDs, ["draft", "added"])
    }

    /// 取り下げ済みの曲は nil になること（下書きも選べる開発の設定でも同じ）
    func testTrackReturnsNilForInactiveTrack() async throws {
        dataSource.documents = [document("withdrawn", isActive: false)]

        for includesDrafts in [false, true] {
            let service = makeService(includesDrafts: includesDrafts)
            let withoutCatalog = try await service.track(id: "withdrawn")
            _ = try await service.selectableTracks(matching: nil)
            let withCatalog = try await service.track(id: "withdrawn")

            XCTAssertNil(withoutCatalog, "includesDrafts=\(includesDrafts)")
            XCTAssertNil(withCatalog, "includesDrafts=\(includesDrafts)")
        }
    }

    /// 無い曲は nil になること
    func testTrackReturnsNilForMissingTrack() async throws {
        let track = try await makeService().track(id: "sora-999")

        XCTAssertNil(track)
        XCTAssertEqual(dataSource.fetchedIDs, ["sora-999"])
    }

    /// 形の違う ID は、問い合わせずに nil になること
    func testTrackReturnsNilForInvalidIDWithoutFetching() async throws {
        let service = makeService()

        for id in ["", "a/b", "Sora_001"] {
            let track = try await service.track(id: id)
            XCTAssertNil(track, id)
        }
        XCTAssertEqual(dataSource.fetchedIDs, [])
    }

    /// 壊れた曲は throw せずに nil になり、イベントを送ること
    func testTrackReturnsNilAndLogsForBrokenDocument() async throws {
        dataSource.documents = [brokenDocument("broken")]

        let track = try await makeService().track(id: "broken")

        XCTAssertNil(track)
        XCTAssertEqual(events.recorded.map(\.name), ["music_track_decode_failed"])
    }

    /// 1 件の取得の失敗（圏外など）は、「無い曲」と混ぜずに throw すること
    func testTrackThrowsWhenFetchFails() async {
        dataSource.error = FakeMusicNetworkError()

        do {
            _ = try await makeService().track(id: "sora-001")
            XCTFail("取得に失敗したら throw すること")
        } catch {
            XCTAssertTrue(error is FakeMusicNetworkError)
        }
    }

    // MARK: - 音声

    /// 1 回目は Storage から読んで保存し、2 回目は通信しないこと（アプリを起動し直しても同じ）
    func testLocalAudioURLDownloadsOnceAndReusesSavedFile() async throws {
        let audio = Data(repeating: 1, count: 8)
        storage.data = audio
        let track = try track("sora-001", bytes: 8)

        let first = try await makeService().localAudioURL(for: track)
        // 別のインスタンス＝起動し直した後
        let second = try await makeService().localAudioURL(for: track)

        XCTAssertEqual(first, cacheDirectory.appendingPathComponent("sora-001.m4a"))
        XCTAssertEqual(second, first)
        XCTAssertEqual(try Data(contentsOf: second), audio)
        XCTAssertEqual(storage.downloadedPaths, ["music/sora-001.m4a"])
    }

    /// 保存してある音声の大きさが違えば、捨てて取り直すこと
    func testLocalAudioURLReplacesSavedFileWithWrongSize() async throws {
        let fileURL = cacheDirectory.appendingPathComponent("sora-001.m4a")
        try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        try Data(repeating: 9, count: 3).write(to: fileURL)
        let audio = Data(repeating: 1, count: 8)
        storage.data = audio

        let url = try await makeService().localAudioURL(for: track("sora-001", bytes: 8))

        XCTAssertEqual(url, fileURL)
        XCTAssertEqual(try Data(contentsOf: url), audio)
        XCTAssertEqual(storage.downloadedPaths, ["music/sora-001.m4a"])
    }

    /// 取ってきた音声の大きさが違えば、保存せずに throw し、次に呼ぶと取り直すこと
    func testLocalAudioURLThrowsAndDiscardsDownloadWithWrongSize() async throws {
        let service = makeService()
        let track = try track("sora-001", bytes: 8)
        let fileURL = cacheDirectory.appendingPathComponent("sora-001.m4a")
        storage.data = Data(repeating: 1, count: 7)

        do {
            _ = try await service.localAudioURL(for: track)
            XCTFail("大きさが違えば throw すること")
        } catch {
            guard case MusicCatalogError.sizeMismatch = error else {
                return XCTFail("sizeMismatch のはず: \(error)")
            }
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))

        storage.data = Data(repeating: 1, count: 8)
        _ = try await service.localAudioURL(for: track)
        XCTAssertEqual(storage.downloadedPaths.count, 2)
    }

    /// 音声の取得の失敗（圏外など）が、呼び出し側に伝わること
    func testLocalAudioURLThrowsWhenDownloadFails() async throws {
        storage.error = FakeMusicNetworkError()
        let track = try track("sora-001", bytes: 8)

        do {
            _ = try await makeService().localAudioURL(for: track)
            XCTFail("取得に失敗したら throw すること")
        } catch {
            XCTAssertTrue(error is FakeMusicNetworkError)
        }
    }
}

// MARK: - 偽物

/// 圏外などの、通信の失敗
private struct FakeMusicNetworkError: Error {}

/// 送られた解析イベントの記録
private final class EventRecorder {
    struct Event: Equatable {
        let name: String
        let parameters: [String: String]
    }

    private(set) var recorded: [Event] = []

    func record(name: String, parameters: [String: Any]) {
        recorded.append(Event(name: name, parameters: parameters.mapValues { String(describing: $0) }))
    }
}

/// `musicTracks` の偽の読み口
private final class FakeMusicTrackDataSource: MusicTrackDataSource {
    /// 置いてある文書
    var documents: [MusicTrackDocument] = []
    /// nil でなければ、どの読み取りも失敗させる
    var error: Error?
    /// 全件を読んだ回数
    private(set) var fetchAllCount = 0
    /// 1 件ずつ読んだ ID（呼ばれた順）
    private(set) var fetchedIDs: [String] = []

    func fetchAll() async throws -> [MusicTrackDocument] {
        fetchAllCount += 1
        if let error { throw error }
        return documents
    }

    func fetch(id: String) async throws -> MusicTrackDocument? {
        fetchedIDs.append(id)
        if let error { throw error }
        return documents.first { $0.id == id }
    }
}

/// 音声を返すだけの偽の Storage
private final class FakeMusicStorageService: StorageServiceProtocol {
    /// 返す中身
    var data = Data()
    /// nil でなければ、読み取りを失敗させる
    var error: Error?
    /// 読まれた置き場（呼ばれた順）
    private(set) var downloadedPaths: [String] = []

    func downloadData(path: String) async throws -> Data {
        downloadedPaths.append(path)
        if let error { throw error }
        return data
    }

    func uploadImage(_: UIImage, path _: String) async throws -> URL {
        fatalError("FakeMusicStorageService.uploadImage はこの試験では使いません")
    }

    func uploadThumbnail(_: UIImage, path _: String) async throws -> URL {
        fatalError("FakeMusicStorageService.uploadThumbnail はこの試験では使いません")
    }

    func deleteImage(path _: String) async throws {
        fatalError("FakeMusicStorageService.deleteImage はこの試験では使いません")
    }

    func uploadProgress(path _: String) -> AsyncStream<Double> {
        AsyncStream { $0.finish() }
    }
}
