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

// MARK: - 再スキャンの対象（タスク 10.3・R5 の後半）

/// 再スキャンの対象の規則の表。入力はスキャンの対象と同じ形（SkyScanTargetsInput）で、版は SkyFixture.currentVersion を今の版として渡す
enum SkyRescanTargetsTable {
    typealias Row = SkyRuleRow<SkyScanTargetsInput, [SkyPhotoID]>

    /// 本物の規則を、表の入力の形で呼ぶ
    static func rule(_ input: SkyScanTargetsInput) -> [SkyPhotoID] {
        SkyAlbumRules.rescanTargets(library: input.library, records: input.records, version: input.version)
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
        // 記録に無い写真も、ライブラリの並びのまま全部出る（再スキャンは対象をこの規則だけで決める・利用者の決定）
        row("記録なし", library: [3, 1, 2], records: [], expected: [3, 1, 2]),
        // 未処理は、4 つの理由のどれでも出る（6.5）
        row("未処理（4 つの理由）", library: [4, 2, 3, 1], records: [
            SkyFixture.record(1, .pending(.iCloudOnly)),
            SkyFixture.record(2, .pending(.loadFailed)),
            SkyFixture.record(3, .pending(.permissionChanged)),
            SkyFixture.record(4, .pending(.interrupted)),
        ], expected: [4, 2, 3, 1]),
        // 今の版で判定済み・印なしは、空・保留・非該当のどれでも出ない（10.2）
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
        // 古い版で判定した写真は、印が無くても出る（10.6）
        row("古い版・印なし", library: [2, 1], records: [
            SkyFixture.record(1, SkyFixture.judged(.sky, version: SkyFixture.olderVersion)),
            SkyFixture.record(2, SkyFixture.judged(.nonSky, version: SkyFixture.olderVersion)),
        ], expected: [2, 1]),
        // 古い版で印があっても、1 回だけ出る
        row("古い版・印あり", library: [2, 1], records: [
            SkyFixture.record(1, SkyFixture.judged(.sky, version: SkyFixture.olderVersion), needsRejudge: true),
            SkyFixture.record(2, SkyFixture.judged(.nonSky, version: SkyFixture.olderVersion), needsRejudge: true),
        ], expected: [2, 1]),
        // 版は全部の項目で比べる：方式だけ違っても「ほかの版」（印に頼らず出ることを見るので、印なし）
        row("方式だけ違う版・印なし", library: [1], records: [
            SkyFixture.record(1, SkyFixture.judged(.sky, version: SkyScanTargetsTable.methodOnlyVersion)),
        ], expected: [1]),
        // 版は全部の項目で比べる：Vision の版だけ違っても「ほかの版」
        row("Vision の版だけ違う版・印なし", library: [1], records: [
            SkyFixture.record(1, SkyFixture.judged(.sky, version: SkyScanTargetsTable.revisionOnlyVersion)),
        ], expected: [1]),
        // 記録にあってもライブラリに無い写真（範囲の外・消えた写真）は出ない
        row("ライブラリに無い記録", library: [1], records: [
            SkyFixture.record(2, .pending(.iCloudOnly)),
            SkyFixture.record(3, SkyFixture.judged(.sky, version: SkyFixture.olderVersion)),
        ], expected: [1]),
        // アルバムとの関係（除外・追加済み）は見ない（10.8）。どの関係でも、出る写真と出ない写真を両方置く
        row("アルバムとの関係", library: [5, 3, 4, 1, 2], records: [
            SkyFixture.record(1, SkyFixture.judged(.sky, version: SkyFixture.olderVersion), membership: .excluded),
            SkyFixture.record(2, SkyFixture.judged(.sky), membership: .excluded),
            SkyFixture.record(3, SkyFixture.judged(.sky, version: SkyFixture.olderVersion), membership: .added(automatically: false)),
            SkyFixture.record(4, SkyFixture.judged(.hold), membership: .added(automatically: true)),
            SkyFixture.record(5, SkyFixture.judged(.sky), membership: .added(automatically: true), needsRejudge: true),
        ], expected: [5, 3, 1]),
        // 全部の種類を混ぜても、ライブラリの並び（新しい順）のまま出る（5.13）
        row("混ぜた並び", library: [5, 2, 6, 4, 1, 3], records: [
            SkyFixture.record(2, .pending(.interrupted)),
            SkyFixture.record(3, SkyFixture.judged(.hold)),
            SkyFixture.record(4, SkyFixture.judged(.sky, version: SkyFixture.olderVersion), needsRejudge: true),
            SkyFixture.record(5, SkyFixture.judged(.nonSky), needsRejudge: true),
            SkyFixture.record(6, SkyFixture.judged(.sky, version: SkyFixture.olderVersion)),
        ], expected: [5, 2, 6, 4, 1]),
        // ライブラリが空なら、記録に未処理や古い版があっても何も出ない
        row("空のライブラリ", library: [], records: [
            SkyFixture.record(1, .pending(.iCloudOnly)),
        ], expected: []),
    ]
}

// MARK: - 判定の結果を記録に合わせる（タスク 10.3・R6）

/// 判定の結果を記録に合わせる規則の入力（SkyAlbumRules.mergeJudgement の引数をまとめたもの）
struct SkyMergeJudgementInput {
    let outcome: SkyJudgeOutcome
    let id: SkyPhotoID
    let records: SkyRecordIndex
    let date: Date
}

/// 判定の結果を記録に合わせる規則の表。判定する写真はいつも 1 番で、前の記録の時刻は SkyFixture.date()
enum SkyMergeJudgementTable {
    typealias Row = SkyRuleRow<SkyMergeJudgementInput, SkyPhotoRecord>

    /// 記録を書き換える時刻（前の記録の時刻より後）
    static let mergedAt = SkyFixture.date(100)

    /// 本物の規則を、表の入力の形で呼ぶ
    static func rule(_ input: SkyMergeJudgementInput) -> SkyPhotoRecord {
        SkyAlbumRules.mergeJudgement(input.outcome, for: input.id, in: input.records, at: input.date)
    }

    /// 表の 1 行
    private static func row(
        _ label: String,
        records: [SkyPhotoRecord],
        outcome: SkyJudgeOutcome,
        expected: SkyPhotoRecord
    ) -> Row {
        Row(
            label: label,
            input: SkyMergeJudgementInput(
                outcome: outcome,
                id: SkyFixture.photo(1),
                records: SkyFixture.index(records),
                date: mergedAt
            ),
            expected: expected
        )
    }

    /// 表。行の名前は陽性対照の期待の破れにそのまま出る
    static let rows: [Row] = [
        // 記録の無い写真は、関係なし・未決・印なしの記録になる（初回スキャン・新しい写真）
        row(
            "記録なし・判定済み",
            records: [],
            outcome: SkyFixture.judged(.sky, highConfidence: true),
            expected: SkyFixture.record(1, SkyFixture.judged(.sky, highConfidence: true), updatedAt: mergedAt)
        ),
        row(
            "記録なし・未処理",
            records: [],
            outcome: .pending(.iCloudOnly),
            expected: SkyFixture.record(1, .pending(.iCloudOnly), updatedAt: mergedAt)
        ),
        // ほかの写真の記録は使わない（写真の識別子で引く）
        row(
            "ほかの写真の記録だけ",
            records: [SkyFixture.record(2, SkyFixture.judged(.sky), membership: .excluded, reviewChoice: .dropped)],
            outcome: SkyFixture.judged(.hold),
            expected: SkyFixture.record(1, SkyFixture.judged(.hold), updatedAt: mergedAt)
        ),
        // 判定し直すと結果は置き換わり、確認の選択（採った）は残る（利用者の決定）
        row(
            "関係なし・古い版から",
            records: [SkyFixture.record(1, SkyFixture.judged(.hold, version: SkyFixture.olderVersion), reviewChoice: .adopted)],
            outcome: SkyFixture.judged(.sky),
            expected: SkyFixture.record(1, SkyFixture.judged(.sky), reviewChoice: .adopted, updatedAt: mergedAt)
        ),
        // 追加済み（手）は、非該当と判定し直しても追加済み（手）のまま（10.8）
        row(
            "追加済み（手）・古い版から",
            records: [
                SkyFixture.record(
                    1, SkyFixture.judged(.sky, version: SkyFixture.olderVersion), membership: .added(automatically: false)
                ),
            ],
            outcome: SkyFixture.judged(.nonSky),
            expected: SkyFixture.record(
                1, SkyFixture.judged(.nonSky), membership: .added(automatically: false), updatedAt: mergedAt
            )
        ),
        // 追加済み（自動）も自動のまま。編集された写真の判定し直しの印は下ろす（10.10）
        row(
            "追加済み（自動）・印あり",
            records: [
                SkyFixture.record(
                    1, SkyFixture.judged(.sky, highConfidence: true),
                    membership: .added(automatically: true), needsRejudge: true
                ),
            ],
            outcome: SkyFixture.judged(.hold),
            expected: SkyFixture.record(
                1, SkyFixture.judged(.hold), membership: .added(automatically: true), updatedAt: mergedAt
            )
        ),
        // 除外は、空と判定し直しても除外のまま。外した選択も残る（10.8）
        row(
            "除外・古い版から",
            records: [
                SkyFixture.record(
                    1, SkyFixture.judged(.sky, version: SkyFixture.olderVersion),
                    membership: .excluded, reviewChoice: .dropped
                ),
            ],
            outcome: SkyFixture.judged(.sky, highConfidence: true),
            expected: SkyFixture.record(
                1, SkyFixture.judged(.sky, highConfidence: true),
                membership: .excluded, reviewChoice: .dropped, updatedAt: mergedAt
            )
        ),
        // 判定済みの写真が未処理になったら、前の判定・版・選択・時刻をそのまま残す（利用者の決定）
        row(
            "古い版の判定から未処理",
            records: [SkyFixture.record(1, SkyFixture.judged(.hold, version: SkyFixture.olderVersion), reviewChoice: .adopted)],
            outcome: .pending(.iCloudOnly),
            expected: SkyFixture.record(1, SkyFixture.judged(.hold, version: SkyFixture.olderVersion), reviewChoice: .adopted)
        ),
        // 途中で止まっても、追加済み（自動）と判定し直しの印をそのまま残す（次の判定でまた試す）
        row(
            "印ありの判定から途中で止まった",
            records: [
                SkyFixture.record(1, SkyFixture.judged(.sky), membership: .added(automatically: true), needsRejudge: true),
            ],
            outcome: .pending(.interrupted),
            expected: SkyFixture.record(
                1, SkyFixture.judged(.sky), membership: .added(automatically: true), needsRejudge: true
            )
        ),
        // 未処理のままなら、理由と時刻だけが変わる
        row(
            "未処理から未処理",
            records: [SkyFixture.record(1, .pending(.iCloudOnly))],
            outcome: .pending(.loadFailed),
            expected: SkyFixture.record(1, .pending(.loadFailed), updatedAt: mergedAt)
        ),
        // 未処理の写真が判定できたら、判定済みになる
        row(
            "未処理から判定済み",
            records: [SkyFixture.record(1, .pending(.interrupted))],
            outcome: SkyFixture.judged(.nonSky),
            expected: SkyFixture.record(1, SkyFixture.judged(.nonSky), updatedAt: mergedAt)
        ),
    ]
}

final class SkyAlbumRulesTests: XCTestCase {
    // MARK: - スキャンの対象（タスク 10.2・R5 の前半）

    /// 記録に無い写真・未処理の写真・今の版で印の付いた写真だけが、ライブラリの並びのまま出る
    func testScanTargetsHolds() {
        SkyRuleTable.assertHolds(SkyScanTargetsTable.rows, SkyScanTargetsTable.rule)
    }

    // MARK: - 再スキャンの対象（タスク 10.3・R5 の後半）

    /// 今の版で判定済み・印なしの写真だけが外れ、ほかはライブラリの並びのまま出る
    func testRescanTargetsHolds() {
        SkyRuleTable.assertHolds(SkyRescanTargetsTable.rows, SkyRescanTargetsTable.rule)
    }

    // MARK: - 判定の結果を記録に合わせる（タスク 10.3・R6）

    /// アルバムとの関係と確認の選択を変えず、判定済みの写真に未処理が来たら前の判定を残す
    func testMergeJudgementHolds() {
        SkyRuleTable.assertHolds(SkyMergeJudgementTable.rows, SkyMergeJudgementTable.rule)
    }
}
