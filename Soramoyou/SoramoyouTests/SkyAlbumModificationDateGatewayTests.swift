//
//  SkyAlbumModificationDateGatewayTests.swift ⭐️
//  SoramoyouTests
//
//  写真の編集日時の、窓口と置き場のテスト（Kiro sky-photo-auto-album タスク21.5・要件 10.9・14.2）
//
//  - 窓口：編集日時を読む操作が門を通ることと、判定用の画像に、渡した編集日時が付くこと。
//    本物の写真（PHAsset）から日時を読む 1 行は、ここでは見えない（写真ライブラリに触れないため。実機で見る）
//  - 置き場：本物の Core Data の置き場で、端数のある日時が往復することと、項目が無い頃の置き場が開けること
//

import CoreData
@testable import Soramoyou
import UIKit
import XCTest

// MARK: - 窓口

/// 編集日時だけに答える、PhotoKit を呼ぶ側の偽物
private final class DatesBackend: SkyPhotoKitReadingBackend, @unchecked Sendable {
    static let answer = [SkyFixture.photo(1): SkyFixture.date(10.123)]

    private let lock = NSLock()
    private var log: [Set<SkyPhotoID>] = []

    /// 渡された写真（来た順）
    var received: [Set<SkyPhotoID>] {
        lock.withLock { log }
    }

    func fetchModificationDates(of ids: Set<SkyPhotoID>) -> [SkyPhotoID: Date] {
        lock.withLock { log.append(ids) }
        return Self.answer
    }

    func fetchScanTargets(scope _: SkyScanScope) -> [SkyPhotoID] {
        []
    }

    func fetchExistingIDs(among _: Set<SkyPhotoID>) -> Set<SkyPhotoID> {
        []
    }

    func fetchClassificationImage(for _: SkyPhotoID, longSide _: Int, acceptsDegraded _: Bool) async -> SkyImageFetchOutcome {
        .inCloudOnly
    }

    func fetchThumbnail(for _: SkyPhotoID, pixelSize _: CGSize) async -> UIImage? {
        nil
    }
}

final class SkyAlbumModificationDateGatewayTests: XCTestCase {
    private typealias Read = (SkyPhotoLibraryReader<DatesBackend>, DatesBackend, Set<SkyPhotoID>) async throws -> [SkyPhotoID: Date]
    private static let ids: Set<SkyPhotoID> = [SkyFixture.photo(1), SkyFixture.photo(2)]

    /// 門の決まりを破った点を集める（全写真でなければ、呼ばずに読んだ状態を投げる。全写真なら、引数と値をそのまま渡す）
    private func gateViolations(_ read: Read) async -> [String] {
        var problems: [String] = []
        for state in [SkyLibraryAuthorization.notDetermined, .restricted, .denied, .limited] {
            let backend = DatesBackend()
            let reader = SkyPhotoLibraryReader(permission: FakeSkyLibrary(authorization: state), backend: backend)
            do {
                _ = try await read(reader, backend, Self.ids)
                problems.append("\(state.rawValue)：投げない")
            } catch {
                if (error as? SkyAlbumError) != .permissionInsufficient(state) { problems.append("\(state.rawValue)：エラーが違う") }
            }
            if !backend.received.isEmpty { problems.append("\(state.rawValue)：PhotoKit の側を呼んだ") }
        }
        let backend = DatesBackend()
        let reader = SkyPhotoLibraryReader(permission: FakeSkyLibrary(), backend: backend)
        let dates = try? await read(reader, backend, Self.ids)
        if dates != DatesBackend.answer { problems.append("全写真：値が違う") }
        if backend.received != [Self.ids] { problems.append("全写真：引数が違う") }
        return problems
    }

    func testModificationDatesGoThroughGate() async {
        let problems = await gateViolations { reader, _, ids in try await reader.modificationDates(of: ids) }
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：門を通さずに PhotoKit の側を呼ぶ作り
    func testModificationDatesPositiveControlUngated() async {
        let problems = await gateViolations { _, backend, ids in backend.fetchModificationDates(of: ids) }
        XCTExpectFailure("門を通さない作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["notDetermined", "restricted", "denied", "limited"].flatMap {
            ["\($0)：投げない", "\($0)：PhotoKit の側を呼んだ"]
        })
    }

    /// 陽性対照：許可の不足を、空の結果に直す作り
    func testModificationDatesPositiveControlSwallowsPermission() async {
        let problems = await gateViolations { reader, _, ids in await (try? reader.modificationDates(of: ids)) ?? [:] }
        XCTExpectFailure("空の結果に直す作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["notDetermined", "restricted", "denied", "limited"].map { "\($0)：投げない" })
    }

    // MARK: 判定用の画像に付く編集日時

    /// 高画質の画像でも縮小版の画像でも、渡した編集日時がそのまま付く（無ければ無いまま）
    func testClassificationImageCarriesModificationDate() async throws {
        typealias Rules = SkyImageFetchRules
        let ready = Rules.Attempt(image: UIImage(cgImage: SkyTestImages.first), isInCloud: false, isCancelled: false, failure: nil)
        let inCloud = Rules.Attempt(image: nil, isInCloud: true, isCancelled: false, failure: nil)
        for expected in [SkyFixture.date(10.123), nil] {
            for degraded in [false, true] {
                let outcome = await Rules.classificationImage(acceptsDegraded: true, modificationDate: expected) { stage in
                    stage == .highQuality && degraded ? inCloud : ready
                }
                guard case let .image(image) = outcome else {
                    XCTFail("画像が返らない（縮小版：\(degraded)）")
                    continue
                }
                XCTAssertEqual(image.isDegraded, degraded)
                XCTAssertEqual(image.modificationDate, expected, "縮小版：\(degraded)")
            }
        }
    }
}

// MARK: - 置き場

final class SkyAlbumModificationDateStoreTests: XCTestCase {
    private typealias PhotoKey = SkyAlbumRecordModel.PhotoKey

    /// 確かめ 1 回分の一時フォルダ
    private func makeDirectory() -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SkyAlbumModificationDate-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: directory)
        }
        return directory
    }

    private static func record(_ number: Int, date: Date?) -> SkyPhotoRecord {
        var record = SkyFixture.record(number, SkyFixture.judged(.sky), membership: .added(automatically: true))
        record.judgedModificationDate = date
        return record
    }

    /// 書いて置き場を外し、開き直して読む
    private func reopened(_ batches: [SkyRecordBatch], in directory: URL) async throws -> [SkyPhotoRecord] {
        let store = CoreDataSkyAlbumRecordStore(directory: directory)
        for batch in batches {
            try await store.commit(batch)
        }
        await store.close()
        return try await read(directory)
    }

    private func read(_ directory: URL) async throws -> [SkyPhotoRecord] {
        let store = CoreDataSkyAlbumRecordStore(directory: directory)
        do {
            let records = try await store.records(.all)
            await store.close()
            return records
        } catch {
            await store.close()
            throw error
        }
    }

    /// 端数のある日時が、保存して読み直しても等しい（丸めでずれると、全部「違う」になり判定し直す）
    func testFractionalDatesSurviveReopen() async throws {
        let written = [
            Self.record(1, date: Date(timeIntervalSince1970: 1_790_000_000.123_456_7)),
            Self.record(2, date: Date(timeIntervalSinceReferenceDate: 0.123)),
            Self.record(3, date: nil),
        ]
        let read = try await reopened([SkyRecordBatch(upserts: written)], in: makeDirectory())
        XCTAssertEqual(read, written)
    }

    /// 日時の無い画像で判定し直した写真に、前の日時が残らない
    func testMissingDateReplacesStoredDate() async throws {
        let read = try await reopened(
            [
                SkyRecordBatch(upserts: [Self.record(1, date: SkyFixture.date(10.123))]),
                SkyRecordBatch(upserts: [Self.record(1, date: nil)]),
            ],
            in: makeDirectory()
        )
        XCTAssertEqual(read, [Self.record(1, date: nil)])
    }

    /// 編集日時の項目が無い頃の置き場が開けて日時なしで読め、その後に書いた日時が残る
    func testStoreWithoutDateAttributeOpensAsUndated() async throws {
        let directory = makeDirectory()
        // 消えたと分かった時刻だけがある形（2026-12-25〜27 の開発版）。両方とも無い形は SkyAlbumRecordStoreTests の確かめ 21 で見る
        var old = Self.record(1, date: SkyFixture.date(10.123))
        old.membership = .excluded
        old.deletionNoticedAt = SkyFixture.date(20.5)
        try await writeOldRow(old, in: directory)

        var expected = old
        expected.judgedModificationDate = nil
        let opened = try await read(directory)
        XCTAssertEqual(opened, [expected])

        let rewritten = try await reopened([SkyRecordBatch(upserts: [old])], in: directory)
        XCTAssertEqual(rewritten, [old])
    }

    /// 編集日時の属性を外したモデルで、行を 1 つ直に書く
    private func writeOldRow(_ record: SkyPhotoRecord, in directory: URL) async throws {
        let model = SkyAlbumRecordModel.make()
        let photo = try XCTUnwrap(model.entitiesByName[SkyAlbumRecordModel.photoEntityName])
        let indexes = photo.indexes
        photo.properties.removeAll { $0.name == PhotoKey.judgedModificationDate }
        // 実体の形を変えると索引が落ちる。落ちたときだけ付け直す（二重に付けると Core Data が例外で落ちる）
        if photo.indexes.isEmpty { photo.indexes = indexes }

        let names = Array(photo.attributesByName.keys)
        XCTAssertFalse(names.contains(PhotoKey.judgedModificationDate), "前のモデルに編集日時の属性が残っている")

        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        let store = try SkyAlbumRecordFiles.addStore(to: coordinator, in: directory)
        let context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        try await context.perform {
            // 今の写し方は、前のモデルに無い属性へ書くと落ちるので、今のモデルの行に写してから、ある属性だけを移す
            let entity = try XCTUnwrap(SkyAlbumRecordModel.shared.entitiesByName[SkyAlbumRecordModel.photoEntityName])
            let current = NSManagedObject(entity: entity, insertInto: nil)
            SkyAlbumRecordCoding.write(record, to: current)
            let row = NSEntityDescription.insertNewObject(forEntityName: SkyAlbumRecordModel.photoEntityName, into: context)
            for name in names {
                row.setValue(current.value(forKey: name), forKey: name)
            }
            try context.save()
            context.reset()
        }
        try coordinator.remove(store)
    }
}
