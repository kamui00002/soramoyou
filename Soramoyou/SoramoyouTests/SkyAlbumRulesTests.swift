//
//  SkyAlbumRulesTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの規則の表のテスト（Kiro sky-photo-auto-album タスク 10.2 から・要件 16.10）
//
//  - 表は規則ごとに 1 つだけ置き、陽性対照（SkyAlbumRulesPositiveControlTests）も同じ表を流す（表の写しを作らない）
//  - 確かめは SkyRuleTable.assertHolds（表が空でなく、行の名前が重ならず、どの行も期待どおり）
//  - ライブラリの並びは、識別子の順と違えておく（並べ替える作りを赤にするため）
//  - どの行にも、赤になる陽性対照を 1 つ以上置く。どの行が赤になるかは、陽性対照のファイルの期待の破れに書く
//

import Foundation
@testable import Soramoyou
import XCTest

// MARK: - スキャンの対象（タスク 10.2・R5 の前半）

/// スキャンの対象の規則の入力（SkyAlbumRules.scanTargets の引数をまとめたもの）
struct SkyScanTargetsInput {
    let library: [SkyPhotoID]
    let records: SkyRecordIndex
    let version: SkyClassifierVersion
}

/// スキャンの対象の規則の表。版は SkyFixture.currentVersion を今の版として渡す
enum SkyScanTargetsTable {
    typealias Row = SkyRuleRow<SkyScanTargetsInput, [SkyPhotoID]>

    /// 方式だけが今の版と違う版（規則の版と Vision の版は同じ）
    static let methodOnlyVersion = SkyClassifierVersion(method: .skyCoverage, visionRevision: 2, rulesVersion: 2)

    /// Vision の版だけが今の版と違う版（方式と規則の版は同じ）
    static let revisionOnlyVersion = SkyClassifierVersion(method: .combined, visionRevision: 1, rulesVersion: 2)

    /// 本物の規則を、表の入力の形で呼ぶ
    static func rule(_ input: SkyScanTargetsInput) -> [SkyPhotoID] {
        SkyAlbumRules.scanTargets(library: input.library, records: input.records, version: input.version)
    }

    /// 表の 1 行。ライブラリと期待は写真の番号で書く（並びに意味がある）
    private static func row(_ label: String, library: [Int], records: [SkyPhotoRecord], expected: [Int]) -> Row {
        Row(
            label: label,
            input: SkyScanTargetsInput(
                library: library.map(SkyFixture.photo),
                records: SkyFixture.index(records),
                version: SkyFixture.currentVersion
            ),
            expected: expected.map(SkyFixture.photo)
        )
    }

    /// 表。行の名前は陽性対照の期待の破れにそのまま出る
    static let rows: [Row] = [
        // 記録に無い写真は、ライブラリの並びのまま全部出る（5.8）
        row("記録なし", library: [3, 1, 2], records: [], expected: [3, 1, 2]),
        // 未処理は、4 つの理由のどれでも出る（5.15・6.5）
        row("未処理（4 つの理由）", library: [4, 2, 3, 1], records: [
            SkyFixture.record(1, .pending(.iCloudOnly)),
            SkyFixture.record(2, .pending(.loadFailed)),
            SkyFixture.record(3, .pending(.permissionChanged)),
            SkyFixture.record(4, .pending(.interrupted)),
        ], expected: [4, 2, 3, 1]),
        // 今の版で判定済みの写真は、空・保留・非該当のどれでも出ない（5.9）
        row("同じ版・印なし", library: [3, 1, 2], records: [
            SkyFixture.record(1, SkyFixture.judged(.sky)),
            SkyFixture.record(2, SkyFixture.judged(.hold)),
            SkyFixture.record(3, SkyFixture.judged(.nonSky)),
        ], expected: []),
        // 今の版で判定済みでも、判定し直しの印があれば出る
        row("同じ版・印あり", library: [3, 1, 2], records: [
            SkyFixture.record(1, SkyFixture.judged(.sky), needsRejudge: true),
            SkyFixture.record(2, SkyFixture.judged(.hold), needsRejudge: true),
            SkyFixture.record(3, SkyFixture.judged(.nonSky), needsRejudge: true),
        ], expected: [3, 1, 2]),
        // 古い版で判定した写真は出ない（再スキャンだけが扱う・10.6）
        row("古い版・印なし", library: [2, 1], records: [
            SkyFixture.record(1, SkyFixture.judged(.sky, version: SkyFixture.olderVersion)),
            SkyFixture.record(2, SkyFixture.judged(.nonSky, version: SkyFixture.olderVersion)),
        ], expected: []),
        // 古い版は、判定し直しの印があっても出ない（2026-11-28 の利用者の決定）
        row("古い版・印あり", library: [2, 1], records: [
            SkyFixture.record(1, SkyFixture.judged(.sky, version: SkyFixture.olderVersion), needsRejudge: true),
            SkyFixture.record(2, SkyFixture.judged(.nonSky, version: SkyFixture.olderVersion), needsRejudge: true),
        ], expected: []),
        // 版は全部の項目で比べる：方式だけ違っても「ほかの版」
        row("方式だけ違う版・印あり", library: [1], records: [
            SkyFixture.record(1, SkyFixture.judged(.sky, version: methodOnlyVersion), needsRejudge: true),
        ], expected: []),
        // 版は全部の項目で比べる：Vision の版だけ違っても「ほかの版」
        row("Vision の版だけ違う版・印あり", library: [1], records: [
            SkyFixture.record(1, SkyFixture.judged(.sky, version: revisionOnlyVersion), needsRejudge: true),
        ], expected: []),
        // 記録にあってもライブラリに無い写真（範囲の外・消えた写真）は出ない
        row("ライブラリに無い記録", library: [1], records: [
            SkyFixture.record(2, .pending(.iCloudOnly)),
            SkyFixture.record(3, SkyFixture.judged(.sky), needsRejudge: true),
        ], expected: [1]),
        // アルバムとの関係（除外・追加済み）は見ない（10.10）
        row("アルバムとの関係", library: [4, 1, 3, 2], records: [
            SkyFixture.record(1, .pending(.loadFailed), membership: .excluded),
            SkyFixture.record(2, SkyFixture.judged(.sky), membership: .excluded, needsRejudge: true),
            SkyFixture.record(3, SkyFixture.judged(.sky), membership: .added(automatically: false)),
            SkyFixture.record(4, SkyFixture.judged(.hold), membership: .added(automatically: true), needsRejudge: true),
        ], expected: [4, 1, 2]),
        // 全部の種類を混ぜても、ライブラリの並び（新しい順）のまま出る（5.13）
        row("混ぜた並び", library: [5, 2, 6, 4, 1, 3], records: [
            SkyFixture.record(2, .pending(.interrupted)),
            SkyFixture.record(3, SkyFixture.judged(.hold)),
            SkyFixture.record(4, SkyFixture.judged(.sky, version: SkyFixture.olderVersion), needsRejudge: true),
            SkyFixture.record(5, SkyFixture.judged(.nonSky), needsRejudge: true),
            SkyFixture.record(6, SkyFixture.judged(.sky, version: SkyFixture.olderVersion)),
        ], expected: [5, 2, 1]),
        // ライブラリが空なら、記録に未処理があっても何も出ない
        row("空のライブラリ", library: [], records: [
            SkyFixture.record(1, .pending(.iCloudOnly)),
        ], expected: []),
    ]
}

final class SkyAlbumRulesTests: XCTestCase {
    // MARK: - スキャンの対象（タスク 10.2・R5 の前半）

    /// 記録に無い写真・未処理の写真・今の版で印の付いた写真だけが、ライブラリの並びのまま出る
    func testScanTargetsHolds() {
        SkyRuleTable.assertHolds(SkyScanTargetsTable.rows, SkyScanTargetsTable.rule)
    }
}
