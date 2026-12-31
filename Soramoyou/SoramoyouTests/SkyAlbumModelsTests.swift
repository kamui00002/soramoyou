//
//  SkyAlbumModelsTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの共通の値の型のテスト（Kiro sky-photo-auto-album タスク 7.1）
//
//  - 本物の PhotoKit（PHPhotoLibrary・PHAsset など）は呼ばない。PhotoKit のエラーは NSError を手で作る
//  - どのテストにも「わざと壊した作りで赤になる」陽性対照を同じファイルに置く。
//    壊した作りはこのファイルの private な型にして、本体には入れない
//  - 名前に PositiveControl が付くテストが陽性対照
//  - 見本の識別子は繰り返しの形にする（ランダムに見える UUID は GitGuardian が止める）
//

import Foundation
import Photos
@testable import Soramoyou
import XCTest

final class SkyAlbumModelsTests: XCTestCase {
    // MARK: - 見本

    private static let samplePhotoRaw = "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa/L0/001"
    private static let sampleAlbumRaw = "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb/L0/040"

    // MARK: - 1. 識別子が漏れないこと（14.6）

    /// 漏れを見る経路の一覧。どれか 1 つでも見本の中身が出れば漏れ
    private func leakPaths(_ v: some Any) -> [String] {
        var printed = ""
        print(v, to: &printed)
        var debugPrinted = ""
        debugPrint(v, to: &debugPrinted)
        var dumped = ""
        dump(v, to: &dumped)
        var dumpedHolder = ""
        dump(ModelsHolder(v: v), to: &dumpedHolder)
        return [
            String(describing: v),
            String(reflecting: v),
            "\(v)",
            "\([v])",
            String(describing: Optional(v)),
            "\(["k": v])",
            "\(ModelsHolder(v: v))",
            printed,
            debugPrinted,
            dumped,
            dumpedHolder,
        ]
    }

    /// Hashable のときは Set の経路も足す
    private func leakPathsHashable(_ v: some Hashable) -> [String] {
        leakPaths(v) + ["\(Set([v]))"]
    }

    /// 「どの経路にも見本の中身が含まれない」の確かめ（本物と壊した作りで同じものを使う）
    private func assertNoLeak(_ paths: [String], raw: String, file: StaticString = #filePath, line: UInt = #line) {
        for (i, path) in paths.enumerated() {
            XCTAssertFalse(path.contains(raw), "経路 \(i) で漏れた", file: file, line: line)
        }
    }

    func testPhotoIDDoesNotLeakRawValueOnAnyPath() {
        assertNoLeak(leakPathsHashable(SkyPhotoID(rawValue: Self.samplePhotoRaw)), raw: Self.samplePhotoRaw)
    }

    func testAlbumIDDoesNotLeakRawValueOnAnyPath() {
        assertNoLeak(leakPathsHashable(SkyAlbumID(rawValue: Self.sampleAlbumRaw)), raw: Self.sampleAlbumRaw)
    }

    /// 記録の型に入れても、記録の既定の表示から写真の識別子が漏れない
    func testPhotoRecordDoesNotLeakPhotoIDOnAnyPath() {
        assertNoLeak(leakPaths(Self.sampleRecord(id: SkyPhotoID(rawValue: Self.samplePhotoRaw))), raw: Self.samplePhotoRaw)
    }

    /// 陽性対照：中身を伏せない型では、どの経路も中身を含む（＝各経路が漏れを見つけられる）
    func testLeakDetectionPositiveControlEveryPathFindsLeakyID() {
        let paths = leakPathsHashable(LeakyModelsID(rawValue: Self.samplePhotoRaw))
        XCTAssertEqual(paths.count, 12)
        for (i, path) in paths.enumerated() {
            XCTAssertTrue(path.contains(Self.samplePhotoRaw), "経路 \(i) は漏れを見つけられない（検知器が効いていない）")
        }
    }

    /// 陽性対照：同じ「漏れていない」の確かめを、中身を伏せない型に掛けると失敗する
    func testLeakCheckPositiveControlFailsForLeakyID() {
        XCTExpectFailure("中身を伏せない型では assertNoLeak が失敗するはず") {
            assertNoLeak(leakPathsHashable(LeakyModelsID(rawValue: Self.samplePhotoRaw)), raw: Self.samplePhotoRaw)
        }
    }

    /// 陽性対照：中身を伏せない識別子を持つ記録では、記録の確かめが失敗する
    func testLeakCheckPositiveControlFailsForRecordHoldingLeakyID() {
        XCTExpectFailure("中身を伏せない識別子を持つ記録では assertNoLeak が失敗するはず") {
            assertNoLeak(leakPaths(LeakyModelsRecord(id: LeakyModelsID(rawValue: Self.samplePhotoRaw))), raw: Self.samplePhotoRaw)
        }
    }

    // MARK: - 2. PhotoKit のエラーを種類に直す（14.3）

    /// PhotoKit のドメインの番号と、期待する種類（番号は SDK の PHError.h の値をそのまま書く）
    private static let photosDomainTable: [(code: Int, expected: SkyPhotoKitFailure)] = [
        (3310, .accessDenied), // PHPhotosErrorAccessRestricted
        (3311, .accessDenied), // PHPhotosErrorAccessUserDenied
        (3305, .notEnoughSpace), // PHPhotosErrorNotEnoughSpace
        (3072, .userCancelled), // PHPhotosErrorUserCancelled
        (3301, .operationInterrupted), // PHPhotosErrorOperationInterrupted
        (-1, .other), // PHPhotosErrorInternalError
        (3105, .other), // PHPhotosErrorPersistentChangeTokenExpired（履歴の扱いは別のタスク）
        (3164, .other), // PHPhotosErrorNetworkAccessRequired
        (3201, .other), // PHPhotosErrorIdentifierNotFound
        (3210, .other), // PHPhotosErrorPersistentChangeDetailsUnavailable
    ]

    /// 種類として写す番号（ほかのドメインでは、同じ番号でも other になるはず）
    private static let mappedCodes = [3310, 3311, 3305, 3072, 3301]

    /// 表とずれた入力の名前の一覧（本物と壊した写し方で同じものを使う）
    private func mismatches(_ map: (Error) -> SkyPhotoKitFailure) -> [String] {
        var out: [String] = []
        for row in Self.photosDomainTable where map(NSError(domain: PHPhotosErrorDomain, code: row.code)) != row.expected {
            out.append("photos-\(row.code)")
        }
        for code in Self.mappedCodes where map(NSError(domain: NSCocoaErrorDomain, code: code)) != .other {
            out.append("cocoa-\(code)")
        }
        if map(ModelsSwiftOnlyError()) != .other {
            out.append("swift")
        }
        return out
    }

    func testPhotoKitFailureMappingMatchesTable() {
        XCTAssertEqual(mismatches { SkyPhotoKitFailure($0) }, [])
    }

    /// 陽性対照：「使用制限」を other に写す壊した写し方では、ずれの一覧が 3310 だけになる
    func testPhotoKitFailureMappingPositiveControlDetectsAccessRestrictedMappedToOther() {
        let broken: (Error) -> SkyPhotoKitFailure = { error in
            (error as NSError).code == 3310 ? .other : SkyPhotoKitFailure(error)
        }
        XCTAssertEqual(mismatches(broken), ["photos-3310"])
    }

    /// 陽性対照：ドメインを見ない壊した写し方では、ほかのドメインの同じ番号がずれとして出る
    func testPhotoKitFailureMappingPositiveControlDetectsDomainIgnored() {
        let broken: (Error) -> SkyPhotoKitFailure = { error in
            SkyPhotoKitFailure(NSError(domain: PHPhotosErrorDomain, code: (error as NSError).code))
        }
        XCTAssertEqual(mismatches(broken), Self.mappedCodes.map { "cocoa-\($0)" })
    }

    // MARK: - 3. 詳しい情報を捨てる（14.3）

    /// userInfo に見本の識別子を入れた PhotoKit のエラー
    private static func detailedPhotosError() -> NSError {
        NSError(domain: PHPhotosErrorDomain, code: 3311, userInfo: [
            PHLocalIdentifiersErrorKey: [samplePhotoRaw],
            NSLocalizedDescriptionKey: "denied for \(samplePhotoRaw)",
        ])
    }

    /// 種類に直した後のエラーには、見本の識別子がどの経路にも出ない
    /// （種類だけの型なので、捨てることは型の形で成り立つ。効いている確かめは 2. の表）
    func testAddFailedErrorDropsPhotoKitDetailOnAnyPath() {
        let error = SkyAlbumError.addFailed(SkyPhotoKitFailure(Self.detailedPhotosError()))
        XCTAssertEqual(error, .addFailed(.accessDenied))
        assertNoLeak(leakPaths(error), raw: Self.samplePhotoRaw)
    }

    /// 陽性対照：見本のエラーそのものの表示には見本の識別子が出る（下の対照が空振りでないこと）
    func testDetailPositiveControlSampleAppearsInOriginalError() {
        XCTAssertTrue("\(Self.detailedPhotosError())".contains(Self.samplePhotoRaw))
    }

    /// 陽性対照：NSError を抱えたままの壊したエラーでは、同じ確かめが失敗する
    func testDetailCheckPositiveControlFailsForErrorHoldingNSError() {
        XCTExpectFailure("NSError を抱えたままの型では assertNoLeak が失敗するはず") {
            assertNoLeak(leakPaths(LeakyModelsError.addFailed(Self.detailedPhotosError())), raw: Self.samplePhotoRaw)
        }
    }

    // MARK: - helper

    private static func sampleRecord(id: SkyPhotoID) -> SkyPhotoRecord {
        SkyPhotoRecord(
            id: id,
            outcome: .judged(
                SkyClassification(verdict: .sky, isHighConfidence: false),
                SkyClassifierVersion(method: .combined, visionRevision: 2, rulesVersion: 1)
            ),
            membership: .none,
            reviewChoice: .undecided,
            needsRejudge: false,
            updatedAt: Date(timeIntervalSince1970: 0)
        )
    }
}

// MARK: - 壊した作り（このファイルの中だけ）

private struct ModelsHolder<T> {
    let v: T
}

/// 中身を伏せない素の識別子（陽性対照）
private struct LeakyModelsID: Hashable {
    let rawValue: String
}

/// 中身を伏せない識別子を持つ記録（陽性対照）
private struct LeakyModelsRecord {
    let id: LeakyModelsID
}

/// PhotoKit のエラーを抱えたままのエラー（陽性対照）
private enum LeakyModelsError: Error {
    case addFailed(NSError)
}

/// PhotoKit でも Cocoa でもない、Swift だけのエラー
private struct ModelsSwiftOnlyError: Error {}
