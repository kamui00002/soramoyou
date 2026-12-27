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

// MARK: - ほかの版で判定した写真があるか（タスク15.5・10.7）

/// ほかの版で判定した写真があるかの規則の表。入力はスキャンの対象と同じ形（SkyScanTargetsInput）で、
/// 版は SkyFixture.currentVersion を今の版として渡す
enum SkyOtherVersionTable {
    typealias Row = SkyRuleRow<SkyScanTargetsInput, Bool>

    /// 本物の規則を、表の入力の形で呼ぶ
    static func rule(_ input: SkyScanTargetsInput) -> Bool {
        SkyAlbumRules.hasOtherVersion(library: input.library, records: input.records, version: input.version)
    }

    /// 表の 1 行。ライブラリは写真の番号で書く
    private static func row(_ label: String, library: [Int], records: [SkyPhotoRecord], expected: Bool) -> Row {
        Row(
            label: label,
            input: SkyScanTargetsInput(
                library: library.map(SkyFixture.photo),
                records: SkyFixture.index(records),
                version: SkyFixture.currentVersion
            ),
            expected: expected
        )
    }

    /// 表。行の名前は陽性対照の期待の破れにそのまま出る
    static let rows: [Row] = [
        // 記録に無い写真は「新しい写真」で、版が変わったのではない（再スキャンの対象には入るので、対象の有無では決められない）
        row("記録なし", library: [2, 1], records: [], expected: false),
        // 未処理の写真も同じ（版を持たない）
        row("未処理（4 つの理由）", library: [4, 2, 3, 1], records: [
            SkyFixture.record(1, .pending(.iCloudOnly)),
            SkyFixture.record(2, .pending(.loadFailed)),
            SkyFixture.record(3, .pending(.permissionChanged)),
            SkyFixture.record(4, .pending(.interrupted)),
        ], expected: false),
        // 今の版で判定済みなら、どの区分でも知らせない
        row("同じ版・印なし", library: [3, 1, 2], records: [
            SkyFixture.record(1, SkyFixture.judged(.sky)),
            SkyFixture.record(2, SkyFixture.judged(.hold)),
            SkyFixture.record(3, SkyFixture.judged(.nonSky)),
        ], expected: false),
        // 判定し直しの印（編集された）は、版とは別の話
        row("同じ版・印あり", library: [1], records: [
            SkyFixture.record(1, SkyFixture.judged(.sky), needsRejudge: true),
        ], expected: false),
        // 今の版の写真に、古い版が 1 枚混ざる
        row("古い版が混ざる", library: [2, 1], records: [
            SkyFixture.record(1, SkyFixture.judged(.sky)),
            SkyFixture.record(2, SkyFixture.judged(.sky, version: SkyFixture.olderVersion)),
        ], expected: true),
        // 混ざるのが並びの最後でも気づく
        row("最後の 1 枚だけ古い版", library: [3, 1, 2], records: [
            SkyFixture.record(1, SkyFixture.judged(.hold)),
            SkyFixture.record(2, SkyFixture.judged(.hold, version: SkyFixture.olderVersion)),
            SkyFixture.record(3, SkyFixture.judged(.sky)),
        ], expected: true),
        // 区分は見ない（古い版の「空ではない」が、新しい版で空になりうる）
        row("古い版の非該当", library: [1], records: [
            SkyFixture.record(1, SkyFixture.judged(.nonSky, version: SkyFixture.olderVersion)),
        ], expected: true),
        // 版は全部の項目で比べる：方式だけ違っても「ほかの版」
        row("方式だけ違う版", library: [1], records: [
            SkyFixture.record(1, SkyFixture.judged(.sky, version: SkyScanTargetsTable.methodOnlyVersion)),
        ], expected: true),
        // 版は全部の項目で比べる：Vision の版だけ違っても「ほかの版」（iOS を上げたときに起きる形）
        row("Vision の版だけ違う版", library: [1], records: [
            SkyFixture.record(1, SkyFixture.judged(.sky, version: SkyScanTargetsTable.revisionOnlyVersion)),
        ], expected: true),
        // アルバムとの関係は見ない（再スキャンは、除外も追加済みも判定し直す・10.8）
        row("除外の古い版", library: [1], records: [
            SkyFixture.record(1, SkyFixture.judged(.sky, version: SkyFixture.olderVersion), membership: .excluded),
        ], expected: true),
        row("追加済みの古い版", library: [1], records: [
            SkyFixture.record(1, SkyFixture.judged(.sky, version: SkyFixture.olderVersion), membership: .added(automatically: false)),
        ], expected: true),
        // 消した・非表示にした写真（2）の古い記録は数えない（再スキャンしても消えず、知らせが出続けるため）
        row("ライブラリに無い古い版", library: [1], records: [
            SkyFixture.record(1, SkyFixture.judged(.sky)),
            SkyFixture.record(2, SkyFixture.judged(.sky, version: SkyFixture.olderVersion)),
        ], expected: false),
        // 範囲の写真が 1 枚も無ければ、古い記録があっても知らせない
        row("空のライブラリ", library: [], records: [
            SkyFixture.record(1, SkyFixture.judged(.sky, version: SkyFixture.olderVersion)),
        ], expected: false),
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
        SkyAlbumRules.mergeJudgement(
            input.outcome, modificationDate: nil, for: input.id, in: input.records, at: input.date
        )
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

// MARK: - 確認の一覧（タスク 10.4・R1）

/// 確認の一覧の規則の出力（SkyAlbumRules.reviewList のタプルを、表で比べられる形に写したもの）
struct SkyReviewListOutput: Equatable {
    let sky: [SkyPhotoRecord]
    let hold: [SkyPhotoRecord]
}

/// 確認の一覧の規則の表。入力の記録の並びは、識別子の順と違えておく（並べ替える作りを赤にするため）
enum SkyReviewListTable {
    typealias Row = SkyRuleRow<[SkyPhotoRecord], SkyReviewListOutput>

    /// 本物の規則を、表の出力の形で呼ぶ
    static func rule(_ records: [SkyPhotoRecord]) -> SkyReviewListOutput {
        let list = SkyAlbumRules.reviewList(records)
        return SkyReviewListOutput(sky: list.sky, hold: list.hold)
    }

    /// 表の 1 行。期待は写真の番号で書き、入力の記録そのものを引いて組む（記録を書き換えずに返すことも確かめる）
    /// 番号を書き間違えると期待が短くなり、本物の確かめが赤になって気づける
    private static func row(_ label: String, records: [SkyPhotoRecord], sky: [Int], hold: [Int]) -> Row {
        let byID = SkyFixture.index(records)
        let pick = { (numbers: [Int]) in numbers.compactMap { byID[SkyFixture.photo($0)] } }
        return Row(label: label, input: records, expected: SkyReviewListOutput(sky: pick(sky), hold: pick(hold)))
    }

    /// 表。行の名前は陽性対照の期待の破れにそのまま出る。どの行にも、出る空と出る保留を置く
    static let rows: [Row] = [
        // 関係なしの空と保留は、それぞれの一覧に記録の並びのまま出る（7.1）。高信頼度でも空の一覧に出る
        row("空と保留", records: [
            SkyFixture.record(4, SkyFixture.judged(.sky, highConfidence: true)),
            SkyFixture.record(2, SkyFixture.judged(.hold)),
            SkyFixture.record(3, SkyFixture.judged(.sky)),
            SkyFixture.record(1, SkyFixture.judged(.hold)),
        ], sky: [4, 3], hold: [2, 1]),
        // 非該当は、段階 1 では一覧に出ない（D4）
        row("非該当", records: [
            SkyFixture.record(3, SkyFixture.judged(.nonSky)),
            SkyFixture.record(2, SkyFixture.judged(.hold)),
            SkyFixture.record(1, SkyFixture.judged(.sky)),
        ], sky: [1], hold: [2]),
        // 未処理は、4 つの理由のどれでも出ない（空でも保留でもない・7.1）
        row("未処理（4 つの理由）", records: [
            SkyFixture.record(6, .pending(.iCloudOnly)),
            SkyFixture.record(5, SkyFixture.judged(.sky)),
            SkyFixture.record(4, .pending(.loadFailed)),
            SkyFixture.record(3, .pending(.permissionChanged)),
            SkyFixture.record(2, SkyFixture.judged(.hold)),
            SkyFixture.record(1, .pending(.interrupted)),
        ], sky: [5], hold: [2]),
        // 除外は、空でも保留でも、選択によらず出ない（R1・7.10・9.8）
        row("除外", records: [
            SkyFixture.record(5, SkyFixture.judged(.sky), membership: .excluded, reviewChoice: .dropped),
            SkyFixture.record(4, SkyFixture.judged(.hold), membership: .excluded, reviewChoice: .adopted),
            SkyFixture.record(3, SkyFixture.judged(.sky, highConfidence: true), membership: .excluded),
            SkyFixture.record(2, SkyFixture.judged(.sky)),
            SkyFixture.record(1, SkyFixture.judged(.hold)),
        ], sky: [2], hold: [1]),
        // 追加済みは、手でも自動でも出ない（追加済みの一覧に出る・9.1。利用者の決定）。
        // 保留の追加済みは、空で入れた後に保留と判定し直すと起こる（関係は判定し直しで変わらない・R6）
        row("追加済み", records: [
            SkyFixture.record(6, SkyFixture.judged(.sky), membership: .added(automatically: false)),
            SkyFixture.record(5, SkyFixture.judged(.hold), membership: .added(automatically: true), reviewChoice: .adopted),
            SkyFixture.record(4, SkyFixture.judged(.sky, highConfidence: true), membership: .added(automatically: true)),
            SkyFixture.record(3, SkyFixture.judged(.hold), membership: .added(automatically: false)),
            SkyFixture.record(2, SkyFixture.judged(.sky)),
            SkyFixture.record(1, SkyFixture.judged(.hold)),
        ], sky: [2], hold: [1]),
        // 確認の選択では絞らず、選択も記録のまま返す（取り消し・7.4、続きから・7.8）。
        // 採った空と外した保留は、選んだ後に判定し直すと起こる（選択は判定し直しで変わらない・R6）
        row("確認の選択", records: [
            SkyFixture.record(4, SkyFixture.judged(.sky), reviewChoice: .dropped),
            SkyFixture.record(3, SkyFixture.judged(.hold), reviewChoice: .adopted),
            SkyFixture.record(2, SkyFixture.judged(.hold), reviewChoice: .dropped),
            SkyFixture.record(1, SkyFixture.judged(.sky), reviewChoice: .adopted),
        ], sky: [4, 1], hold: [3, 2]),
        // 判定の版と判定し直しの印は見ない（再スキャンの前の古い版の判定も、今の候補として出す）
        row("古い版・印あり", records: [
            SkyFixture.record(3, SkyFixture.judged(.sky, version: SkyFixture.olderVersion), needsRejudge: true),
            SkyFixture.record(2, SkyFixture.judged(.hold, version: SkyFixture.olderVersion)),
            SkyFixture.record(1, SkyFixture.judged(.sky), needsRejudge: true),
        ], sky: [3, 1], hold: [2]),
        // 全部の種類を混ぜても、出るものだけが記録の並びのまま出る
        row("混ぜた並び", records: [
            SkyFixture.record(8, SkyFixture.judged(.hold), reviewChoice: .adopted),
            SkyFixture.record(3, SkyFixture.judged(.sky), membership: .excluded, reviewChoice: .dropped),
            SkyFixture.record(6, SkyFixture.judged(.sky)),
            SkyFixture.record(1, SkyFixture.judged(.nonSky)),
            SkyFixture.record(7, .pending(.interrupted)),
            SkyFixture.record(2, SkyFixture.judged(.hold), membership: .added(automatically: true)),
            SkyFixture.record(
                5, SkyFixture.judged(.sky, version: SkyFixture.olderVersion), reviewChoice: .dropped, needsRejudge: true
            ),
            SkyFixture.record(4, SkyFixture.judged(.hold)),
        ], sky: [6, 5], hold: [8, 4]),
    ]
}

// MARK: - 除外の取り消し（タスク 10.4・R10）

/// 除外の取り消しの規則の入力（SkyAlbumRules.restore の引数をまとめたもの）
struct SkyRestoreInput {
    let record: SkyPhotoRecord
    let date: Date
}

/// 除外の取り消しの規則の表。取り消す写真はいつも 1 番で、前の記録の時刻は SkyFixture.date()
enum SkyRestoreTable {
    typealias Row = SkyRuleRow<SkyRestoreInput, SkyPhotoRecord>

    /// 記録を書き換える時刻（前の記録の時刻より後）
    static let restoredAt = SkyFixture.date(100)

    /// 本物の規則を、表の入力の形で呼ぶ
    static func rule(_ input: SkyRestoreInput) -> SkyPhotoRecord {
        SkyAlbumRules.restore(input.record, at: input.date)
    }

    /// 表の 1 行
    private static func row(_ label: String, record: SkyPhotoRecord, expected: SkyPhotoRecord) -> Row {
        Row(label: label, input: SkyRestoreInput(record: record, date: restoredAt), expected: expected)
    }

    /// 表。行の名前は陽性対照の期待の破れにそのまま出る
    static let rows: [Row] = [
        // 除外は、関係なし・未決になり、時刻が変わる。判定（高信頼度も）はそのまま（9.12・利用者の決定）
        row(
            "除外の空・外した",
            record: SkyFixture.record(
                1, SkyFixture.judged(.sky, highConfidence: true), membership: .excluded, reviewChoice: .dropped
            ),
            expected: SkyFixture.record(1, SkyFixture.judged(.sky, highConfidence: true), updatedAt: restoredAt)
        ),
        // 採った保留を入れた後に外した写真も、未決に戻る（選び直してもらう）
        row(
            "除外の保留・採った",
            record: SkyFixture.record(1, SkyFixture.judged(.hold), membership: .excluded, reviewChoice: .adopted),
            expected: SkyFixture.record(1, SkyFixture.judged(.hold), updatedAt: restoredAt)
        ),
        // 判定の版と判定し直しの印は変えない（次のスキャンの対象の決め方を変えないため）
        row(
            "除外の古い版・印あり",
            record: SkyFixture.record(
                1, SkyFixture.judged(.sky, highConfidence: true, version: SkyFixture.olderVersion),
                membership: .excluded, needsRejudge: true
            ),
            expected: SkyFixture.record(
                1, SkyFixture.judged(.sky, highConfidence: true, version: SkyFixture.olderVersion),
                needsRejudge: true, updatedAt: restoredAt
            )
        ),
        // 除外の後に非該当と判定し直された写真は、保留の候補として戻る（非該当のままだと一覧に出ない。15.5 の問2 で利用者が決めた）
        row(
            "除外の非該当",
            record: SkyFixture.record(1, SkyFixture.judged(.nonSky), membership: .excluded, reviewChoice: .dropped),
            expected: SkyFixture.record(1, SkyFixture.judged(.hold), updatedAt: restoredAt)
        ),
        // 保留にしても、版と印は変えず、高信頼度は付けない（非該当に高信頼度は付かない見込みだが、来ても落とす）
        row(
            "除外の非該当・高信頼度・古い版・印あり",
            record: SkyFixture.record(
                1, SkyFixture.judged(.nonSky, highConfidence: true, version: SkyFixture.olderVersion),
                membership: .excluded, needsRejudge: true
            ),
            expected: SkyFixture.record(
                1, SkyFixture.judged(.hold, version: SkyFixture.olderVersion), needsRejudge: true, updatedAt: restoredAt
            )
        ),
        // 未処理の除外は、未処理のまま関係なしに戻る（保留にしない。判定できていないため）
        row(
            "除外の未処理",
            record: SkyFixture.record(1, .pending(.iCloudOnly), membership: .excluded),
            expected: SkyFixture.record(1, .pending(.iCloudOnly), updatedAt: restoredAt)
        ),
        // 消えたと分かった時刻は除外だけの物なので、除外でなくなったら外す（R12）
        row(
            "除外・消えたと分かった時刻あり",
            record: SkyFixture.record(
                1, SkyFixture.judged(.sky), membership: .excluded, deletionNoticedAt: SkyFixture.date(10)
            ),
            expected: SkyFixture.record(1, SkyFixture.judged(.sky), updatedAt: restoredAt)
        ),
        // 除外でない記録は、時刻も含めて何も変わらない
        row(
            "関係なし・外した",
            record: SkyFixture.record(1, SkyFixture.judged(.sky), reviewChoice: .dropped),
            expected: SkyFixture.record(1, SkyFixture.judged(.sky), reviewChoice: .dropped)
        ),
        row(
            "追加済み（手）・採った",
            record: SkyFixture.record(
                1, SkyFixture.judged(.hold), membership: .added(automatically: false), reviewChoice: .adopted
            ),
            expected: SkyFixture.record(
                1, SkyFixture.judged(.hold), membership: .added(automatically: false), reviewChoice: .adopted
            )
        ),
        row(
            "追加済み（自動）・印あり",
            record: SkyFixture.record(
                1, SkyFixture.judged(.sky, highConfidence: true), membership: .added(automatically: true), needsRejudge: true
            ),
            expected: SkyFixture.record(
                1, SkyFixture.judged(.sky, highConfidence: true), membership: .added(automatically: true), needsRejudge: true
            )
        ),
        // 除外でない非該当は、保留にしない（取り消していない写真を候補に出さない・タスク15.5）
        row(
            "関係なしの非該当",
            record: SkyFixture.record(1, SkyFixture.judged(.nonSky)),
            expected: SkyFixture.record(1, SkyFixture.judged(.nonSky))
        ),
        row(
            "追加済みの非該当",
            record: SkyFixture.record(1, SkyFixture.judged(.nonSky), membership: .added(automatically: false)),
            expected: SkyFixture.record(1, SkyFixture.judged(.nonSky), membership: .added(automatically: false))
        ),
    ]
}

// MARK: - 追加する写真（タスク 10.5・R7 の前半）

/// 追加する写真の規則の表。入力の記録の並びは、識別子の順と違えておく（並べ替える作りを赤にするため）
enum SkyApplyPlanTable {
    typealias Row = SkyRuleRow<[SkyPhotoRecord], SkyApplyPlan>

    /// 本物の規則
    static func rule(_ records: [SkyPhotoRecord]) -> SkyApplyPlan {
        SkyAlbumRules.applyPlan(records)
    }

    /// 表の 1 行。期待は写真の番号で書く（加える写真は並び、除外として残す写真は集まり）
    private static func row(_ label: String, records: [SkyPhotoRecord], add: [Int], exclude: [Int]) -> Row {
        Row(
            label: label,
            input: records,
            expected: SkyApplyPlan(
                toAdd: add.map { SkyFixture.photo($0) },
                toExclude: Set(exclude.map { SkyFixture.photo($0) })
            )
        )
    }

    /// 表。行の名前は陽性対照の期待の破れにそのまま出る
    static let rows: [Row] = [
        // 外していない空は、未決でも採ったでも加える（高信頼度も・7.5）。外した空は除外の側に入る（7.9）。
        // 採った空は、保留で採った後に空と判定し直すと起こる（選択は判定し直しで変わらない・R6）
        row("空の候補", records: [
            SkyFixture.record(4, SkyFixture.judged(.sky)),
            SkyFixture.record(2, SkyFixture.judged(.sky), reviewChoice: .dropped),
            SkyFixture.record(3, SkyFixture.judged(.sky, highConfidence: true)),
            SkyFixture.record(1, SkyFixture.judged(.sky), reviewChoice: .adopted),
        ], add: [4, 3, 1], exclude: [2]),
        // 保留は、採ったものだけを加える（7.5）。未決の保留も外した保留も、除外にしない（保留のまま残す・7 の補足）。
        // 外した保留は、空で外した後に保留と判定し直すと起こる
        row("保留の選択", records: [
            SkyFixture.record(3, SkyFixture.judged(.hold)),
            SkyFixture.record(4, SkyFixture.judged(.hold), reviewChoice: .adopted),
            SkyFixture.record(1, SkyFixture.judged(.hold), reviewChoice: .dropped),
            SkyFixture.record(2, SkyFixture.judged(.hold), reviewChoice: .adopted),
        ], add: [4, 2], exclude: []),
        // 非該当は、選択によらず加えも除外もしない（7.6）。選択の残った非該当は、選んだ後に非該当と判定し直すと起こる
        row("非該当", records: [
            SkyFixture.record(4, SkyFixture.judged(.nonSky)),
            SkyFixture.record(3, SkyFixture.judged(.nonSky), reviewChoice: .adopted),
            SkyFixture.record(2, SkyFixture.judged(.nonSky), reviewChoice: .dropped),
            SkyFixture.record(1, SkyFixture.judged(.sky)),
        ], add: [1], exclude: []),
        // 未処理は、4 つの理由のどれでも加えない（6.7・7.6）
        row("未処理（4 つの理由）", records: [
            SkyFixture.record(6, .pending(.iCloudOnly)),
            SkyFixture.record(5, SkyFixture.judged(.sky)),
            SkyFixture.record(4, .pending(.loadFailed)),
            SkyFixture.record(3, .pending(.permissionChanged)),
            SkyFixture.record(2, SkyFixture.judged(.hold), reviewChoice: .adopted),
            SkyFixture.record(1, .pending(.interrupted)),
        ], add: [5, 2], exclude: []),
        // 除外は、空でも採った保留でも入れ直さない（7.10・9.8）。外した空の除外を、もう一度除外の側に入れない
        row("除外", records: [
            SkyFixture.record(5, SkyFixture.judged(.sky), membership: .excluded, reviewChoice: .dropped),
            SkyFixture.record(4, SkyFixture.judged(.hold), membership: .excluded, reviewChoice: .adopted),
            SkyFixture.record(3, SkyFixture.judged(.sky, highConfidence: true), membership: .excluded),
            SkyFixture.record(2, SkyFixture.judged(.sky)),
            SkyFixture.record(1, SkyFixture.judged(.hold), reviewChoice: .adopted),
        ], add: [2, 1], exclude: []),
        // 追加済みは、手でも自動でも加えない（もう入っている。確認の一覧にも出ない）
        row("追加済み", records: [
            SkyFixture.record(6, SkyFixture.judged(.sky), membership: .added(automatically: false)),
            SkyFixture.record(5, SkyFixture.judged(.hold), membership: .added(automatically: true), reviewChoice: .adopted),
            SkyFixture.record(4, SkyFixture.judged(.sky, highConfidence: true), membership: .added(automatically: true)),
            SkyFixture.record(3, SkyFixture.judged(.hold), membership: .added(automatically: false)),
            SkyFixture.record(2, SkyFixture.judged(.sky)),
            SkyFixture.record(1, SkyFixture.judged(.hold), reviewChoice: .adopted),
        ], add: [2, 1], exclude: []),
        // 判定の版と判定し直しの印では絞らない（確認の一覧に出した写真を、黙って加えない形にしない）
        row("古い版・印あり", records: [
            SkyFixture.record(3, SkyFixture.judged(.sky, version: SkyFixture.olderVersion), needsRejudge: true),
            SkyFixture.record(2, SkyFixture.judged(.hold, version: SkyFixture.olderVersion), reviewChoice: .adopted),
            SkyFixture.record(
                4, SkyFixture.judged(.sky, version: SkyFixture.olderVersion), reviewChoice: .dropped, needsRejudge: true
            ),
            SkyFixture.record(1, SkyFixture.judged(.sky), needsRejudge: true),
        ], add: [3, 2, 1], exclude: [4]),
        // 全部の種類を混ぜても、加える写真は記録の並びのまま（空と保留を分けない）、外した空だけが除外の側に入る
        row("混ぜた並び", records: [
            SkyFixture.record(8, SkyFixture.judged(.hold), reviewChoice: .adopted),
            SkyFixture.record(3, SkyFixture.judged(.sky), membership: .excluded, reviewChoice: .dropped),
            SkyFixture.record(6, SkyFixture.judged(.sky)),
            SkyFixture.record(1, SkyFixture.judged(.nonSky)),
            SkyFixture.record(7, .pending(.interrupted)),
            SkyFixture.record(2, SkyFixture.judged(.hold), membership: .added(automatically: true)),
            SkyFixture.record(
                5, SkyFixture.judged(.sky, version: SkyFixture.olderVersion), reviewChoice: .dropped, needsRejudge: true
            ),
            SkyFixture.record(4, SkyFixture.judged(.hold)),
        ], add: [8, 6], exclude: [5]),
    ]
}

// MARK: - 追加の結果を記録へ写す（タスク 10.6・R7 の後半）

/// 追加の結果を写す規則の入力（SkyAlbumRules.applyResult の引数をまとめたもの）
struct SkyApplyResultInput {
    let plan: SkyApplyPlan
    let delivered: Set<SkyPhotoID>
    /// 自動追加で加えたか（この表の行は、どれも確認の画面からの確定。自動追加の行は SkyAlbumAutoAddTests・タスク21.3）
    var automatically = false
    let records: SkyRecordIndex
    let date: Date
}

/// 追加の結果を写す規則の出力（返した記録を、識別子で引ける形と件数に写したもの）
///
/// 返す並びは約束にしない（保存の口は並びを見ず、除外の写真は集まりで来る）ので、識別子で引ける形で比べる。
/// 件数も持つのは、同じ写真を重ねて返したときに、引ける形では 1 つにまとまって見えなくなるため
struct SkyApplyResultOutput: Equatable {
    let records: [SkyPhotoID: SkyPhotoRecord]
    let count: Int

    init(_ written: [SkyPhotoRecord]) {
        records = SkyFixture.index(written)
        count = written.count
    }
}

/// 追加の結果を写す規則の表。前の記録の時刻は SkyFixture.date()、計画は applyPlan が作る形で手で書く
enum SkyApplyResultTable {
    typealias Row = SkyRuleRow<SkyApplyResultInput, SkyApplyResultOutput>

    /// 記録を書き換える時刻（前の記録の時刻より後）
    static let appliedAt = SkyFixture.date(100)

    /// 本物の規則を、表の入力の形で呼ぶ
    static func rule(_ input: SkyApplyResultInput) -> SkyApplyResultOutput {
        SkyApplyResultOutput(
            SkyAlbumRules.applyResult(
                input.plan, delivered: input.delivered, automatically: input.automatically, records: input.records, at: input.date
            )
        )
    }

    /// 表の 1 行。計画と届いた写真は写真の番号で書き、期待は書き込む記録だけを並べる（書かない写真は入れない）
    private static func row(
        _ label: String,
        records: [SkyPhotoRecord],
        add: [Int],
        exclude: [Int],
        delivered: [Int],
        expected: [SkyPhotoRecord]
    ) -> Row {
        Row(
            label: label,
            input: SkyApplyResultInput(
                plan: SkyApplyPlan(
                    toAdd: add.map { SkyFixture.photo($0) },
                    toExclude: Set(exclude.map { SkyFixture.photo($0) })
                ),
                delivered: Set(delivered.map { SkyFixture.photo($0) }),
                records: SkyFixture.index(records),
                date: appliedAt
            ),
            expected: SkyApplyResultOutput(expected)
        )
    }

    /// 表。行の名前は陽性対照の期待の破れにそのまま出る
    static let rows: [Row] = [
        // 届いた写真は手の追加済みに、外した空は除外になる。変わるのは関係と時刻だけで、
        // 確認の選択（採った・外した）と判定（高信頼度も）は残る（利用者の決定）
        row(
            "全部加わった",
            records: [
                SkyFixture.record(3, SkyFixture.judged(.sky)),
                SkyFixture.record(1, SkyFixture.judged(.hold), reviewChoice: .adopted),
                SkyFixture.record(4, SkyFixture.judged(.sky, highConfidence: true)),
                SkyFixture.record(2, SkyFixture.judged(.sky), reviewChoice: .dropped),
            ],
            add: [3, 1, 4], exclude: [2], delivered: [3, 1, 4],
            expected: [
                SkyFixture.record(3, SkyFixture.judged(.sky), membership: .added(automatically: false), updatedAt: appliedAt),
                SkyFixture.record(
                    1, SkyFixture.judged(.hold),
                    membership: .added(automatically: false), reviewChoice: .adopted, updatedAt: appliedAt
                ),
                SkyFixture.record(
                    4, SkyFixture.judged(.sky, highConfidence: true),
                    membership: .added(automatically: false), updatedAt: appliedAt
                ),
                SkyFixture.record(
                    2, SkyFixture.judged(.sky), membership: .excluded, reviewChoice: .dropped, updatedAt: appliedAt
                ),
            ]
        ),
        // 1 枚も加わらなかった（失敗した・断られた）ときは、加える写真を書かず（8.17・8.19）、除外だけを残す（利用者の決定）
        row(
            "1 枚も加わらなかった",
            records: [
                SkyFixture.record(2, SkyFixture.judged(.sky)),
                SkyFixture.record(1, SkyFixture.judged(.hold), reviewChoice: .adopted),
                SkyFixture.record(3, SkyFixture.judged(.sky), reviewChoice: .dropped),
            ],
            add: [2, 1], exclude: [3], delivered: [],
            expected: [
                SkyFixture.record(
                    3, SkyFixture.judged(.sky), membership: .excluded, reviewChoice: .dropped, updatedAt: appliedAt
                ),
            ]
        ),
        // 届いた写真だけを追加済みにし、届かなかった写真は書かない（関係なし・選択・時刻はそのまま＝やり直せる・8.18）
        row(
            "一部だけ加わった",
            records: [
                SkyFixture.record(4, SkyFixture.judged(.sky)),
                SkyFixture.record(2, SkyFixture.judged(.hold), reviewChoice: .adopted),
                SkyFixture.record(3, SkyFixture.judged(.sky, highConfidence: true)),
                SkyFixture.record(1, SkyFixture.judged(.sky), reviewChoice: .adopted),
            ],
            add: [4, 2, 3, 1], exclude: [], delivered: [2, 1],
            expected: [
                SkyFixture.record(
                    2, SkyFixture.judged(.hold),
                    membership: .added(automatically: false), reviewChoice: .adopted, updatedAt: appliedAt
                ),
                SkyFixture.record(
                    1, SkyFixture.judged(.sky),
                    membership: .added(automatically: false), reviewChoice: .adopted, updatedAt: appliedAt
                ),
            ]
        ),
        // 加える写真が無くても、外した空は除外になる（7.9）。計画に無い外した保留は書かない（保留のまま残す・7 の補足）
        row(
            "除外だけ",
            records: [
                SkyFixture.record(2, SkyFixture.judged(.sky), reviewChoice: .dropped),
                SkyFixture.record(1, SkyFixture.judged(.sky, highConfidence: true), reviewChoice: .dropped),
                SkyFixture.record(3, SkyFixture.judged(.hold), reviewChoice: .dropped),
            ],
            add: [], exclude: [2, 1], delivered: [],
            expected: [
                SkyFixture.record(
                    2, SkyFixture.judged(.sky), membership: .excluded, reviewChoice: .dropped, updatedAt: appliedAt
                ),
                SkyFixture.record(
                    1, SkyFixture.judged(.sky, highConfidence: true),
                    membership: .excluded, reviewChoice: .dropped, updatedAt: appliedAt
                ),
            ]
        ),
        // 判定の版と判定し直しの印は、加えても除外にしても変えない（次のスキャンの対象の決め方を変えないため）
        row(
            "古い版・印あり",
            records: [
                SkyFixture.record(3, SkyFixture.judged(.sky, version: SkyFixture.olderVersion), needsRejudge: true),
                SkyFixture.record(
                    2, SkyFixture.judged(.sky, version: SkyFixture.olderVersion), reviewChoice: .dropped, needsRejudge: true
                ),
                SkyFixture.record(1, SkyFixture.judged(.hold), reviewChoice: .adopted, needsRejudge: true),
            ],
            add: [3, 1], exclude: [2], delivered: [3],
            expected: [
                SkyFixture.record(
                    3, SkyFixture.judged(.sky, version: SkyFixture.olderVersion),
                    membership: .added(automatically: false), needsRejudge: true, updatedAt: appliedAt
                ),
                SkyFixture.record(
                    2, SkyFixture.judged(.sky, version: SkyFixture.olderVersion),
                    membership: .excluded, reviewChoice: .dropped, needsRejudge: true, updatedAt: appliedAt
                ),
            ]
        ),
        // 計画に無い写真が届いた側に来ても書かない。記録で外した空も、計画に無ければ除外にしない（除外は計画からだけ写す）
        row(
            "計画の外の写真",
            records: [
                SkyFixture.record(3, SkyFixture.judged(.sky)),
                SkyFixture.record(2, SkyFixture.judged(.sky)),
                SkyFixture.record(1, SkyFixture.judged(.sky), reviewChoice: .dropped),
            ],
            add: [3], exclude: [], delivered: [3, 2],
            expected: [
                SkyFixture.record(3, SkyFixture.judged(.sky), membership: .added(automatically: false), updatedAt: appliedAt),
            ]
        ),
        // 記録の引けない写真は、加える側でも除外の側でも飛ばす（判定が無く、記録を組めない）
        row(
            "記録の無い写真",
            records: [
                SkyFixture.record(2, SkyFixture.judged(.sky)),
            ],
            add: [3, 2], exclude: [1], delivered: [3, 2],
            expected: [
                SkyFixture.record(2, SkyFixture.judged(.sky), membership: .added(automatically: false), updatedAt: appliedAt),
            ]
        ),
    ]
}

// MARK: - アルバムの中身と照らし合わせる（タスク 10.7・10.8・R2〜R4）

/// アルバムの照合の規則の入力（SkyAlbumRules.reconcile の引数をまとめたもの）
struct SkyReconcileInput {
    let added: Set<SkyPhotoID>
    let album: SkyAlbumObservation
    let existing: Set<SkyPhotoID>
}

/// アルバムの照合の規則の表（読めない・見つからないはタスク 10.7、読めたときはタスク 10.8）
///
/// 読めないときの「今もある写真」は、許可が足りないと読めない（窓口は投げる）ので、呼ぶ側が空や古い集まりを渡しうる。
/// 表では、全部残る・一部が見えない・空に見えるの 3 つの形で渡し、どれでも何も返さないことを見る。
/// 読めたときは、追加済みの写真を「アルバムにあるか」「今もある写真に出るか」で振り分けた形と、
/// 追加済みでない写真（自分で入れた写真・今もある写真にだけ出る写真）が混ざる形を置く。期待は写真の番号で直に書く
enum SkyReconcileTable {
    typealias Row = SkyRuleRow<SkyReconcileInput, SkyReconcileResult>

    /// 何も返さない（新しく除外にする写真も、消えた写真も無い）
    static let nothing = SkyReconcileResult(newlyExcluded: [], vanished: [])

    /// 決まったアルバムの名前（読めたときの行のふつうの名前）
    static let decidedTitle = SkyAlbumConfiguration.decided(runsIOS17OrLater: true).albumTitle

    /// 写真アプリで変えた後の名前（名前が変わった行）
    static let renamedTitle = "空の写真"

    /// 本物の規則を、表の入力の形で呼ぶ
    static func rule(_ input: SkyReconcileInput) -> SkyReconcileResult {
        SkyAlbumRules.reconcile(added: input.added, album: input.album, existing: input.existing)
    }

    /// 期待の結果。新しく除外にする写真と消えた写真を、写真の番号で書く
    private static func result(excluded: [Int], vanished: [Int]) -> SkyReconcileResult {
        SkyReconcileResult(
            newlyExcluded: Set(excluded.map { SkyFixture.photo($0) }),
            vanished: Set(vanished.map { SkyFixture.photo($0) })
        )
    }

    /// 読めたときの表の 1 行。アルバムの中身も、写真の番号で書く（アルバムの識別子はどの行も同じ）
    private static func presentRow(
        _ label: String,
        title: String = decidedTitle,
        added: [Int],
        members: [Int],
        existing: [Int],
        expected: SkyReconcileResult
    ) -> Row {
        row(
            label,
            album: .present(SkyAlbumSnapshot(
                id: SkyFixture.album(1),
                title: title,
                memberIDs: Set(members.map { SkyFixture.photo($0) })
            )),
            added: added,
            existing: existing,
            expected: expected
        )
    }

    /// 表の 1 行。追加済みと今もある写真は、写真の番号で書く
    private static func row(
        _ label: String,
        album: SkyAlbumObservation,
        added: [Int],
        existing: [Int],
        expected: SkyReconcileResult
    ) -> Row {
        Row(
            label: label,
            input: SkyReconcileInput(
                added: Set(added.map { SkyFixture.photo($0) }),
                album: album,
                existing: Set(existing.map { SkyFixture.photo($0) })
            ),
            expected: expected
        )
    }

    /// 表。行の名前は陽性対照の期待の破れにそのまま出る
    static let rows: [Row] = [
        // 読めない（全写真の許可が無い）ときは比べない。除外を増やさず、追加済みを変えない（4.13・9.13）
        row("読めない・追加済みが全部残る", album: .unreadable, added: [3, 1, 2], existing: [1, 2, 3, 4], expected: nothing),
        // 読めた範囲が狭いと、追加済みの一部が消えたように見える。消えた写真として返さない（記録を取り除かない）
        row("読めない・一部が見えない", album: .unreadable, added: [3, 1, 2], existing: [2, 4], expected: nothing),
        // 今もある写真が空でも「全部消えた」と読まない（窓口が空の集まりに直さないのと同じ考え）
        row("読めない・ライブラリが空に見える", album: .unreadable, added: [2, 1], existing: [], expected: nothing),
        // 見つからない（許可はあるが、アルバムが無い）ときも比べない。アルバムごと消えたときに追加済みを全部除外にしない（9.14）
        row("見つからない・追加済みが全部残る", album: .missing, added: [3, 1, 2], existing: [1, 2, 3, 4], expected: nothing),
        // 見つからない間は、ライブラリから消えた追加済みも返さない（比べないので、取り除きもしない・タスク 14.4）
        row("見つからない・一部が消えた", album: .missing, added: [3, 1, 2], existing: [2, 4], expected: nothing),
        row("見つからない・全部消えた", album: .missing, added: [2, 1], existing: [3], expected: nothing),
        // 読めた：追加済みが全部アルバムに残っていれば、何もしない（9.6）
        presentRow(
            "読めた・追加済みが全部残る", added: [3, 1, 2], members: [1, 2, 3], existing: [1, 2, 3],
            expected: nothing
        ),
        // ライブラリに残っていてアルバムに無い追加済みは、写真アプリで外したとみなして除外にする（9.7）
        presentRow(
            "読めた・写真アプリで外した", added: [3, 1, 2], members: [2], existing: [1, 2, 3],
            expected: result(excluded: [1, 3], vanished: [])
        ),
        // ライブラリにもアルバムにも無い追加済みは、除外にせず消えた写真にする（9.9）
        presentRow(
            "読めた・ライブラリから消えた", added: [3, 1, 2], members: [2], existing: [2],
            expected: result(excluded: [], vanished: [1, 3])
        ),
        presentRow(
            "読めた・外したのと消えたのが混ざる", added: [4, 3, 1, 2], members: [2], existing: [1, 2],
            expected: result(excluded: [1], vanished: [3, 4])
        ),
        // 名前が変わっても、同じ中身なら同じ結果（名前は見ない・16.10）
        presentRow(
            "読めた・名前が変わった", title: renamedTitle, added: [4, 3, 1, 2], members: [2], existing: [1, 2],
            expected: result(excluded: [1], vanished: [3, 4])
        ),
        // アルバムにある追加済みは、今もある写真に出なくても消えた写真にしない（2026-11-29 の利用者の決定）
        presentRow(
            "読めた・アルバムにあるのにライブラリに無い", added: [2, 1], members: [1, 2], existing: [2],
            expected: nothing
        ),
        // 利用者が自分で入れた写真（5）は、除外にも消えた写真にもしない（9.10）。ふつうは今もある写真に出ない
        presentRow(
            "読めた・自分で入れた写真が今もある写真に出ない", added: [2, 1], members: [1, 5], existing: [1, 2],
            expected: result(excluded: [2], vanished: [])
        ),
        presentRow(
            "読めた・自分で入れた写真が今もある写真に出る", added: [2, 1], members: [1, 5], existing: [1, 2, 5],
            expected: result(excluded: [2], vanished: [])
        ),
        // 今もある写真に、追加済みでない写真（7）が混ざっても見ない（見るのは追加済みだけ）
        presentRow(
            "読めた・今もある写真に追加済みでない写真が混ざる", added: [2, 1], members: [1], existing: [1, 2, 7],
            expected: result(excluded: [2], vanished: [])
        ),
        // 中身が空でも、読めたなら比べる（「見つからない・追加済みが全部残る」と同じ追加済みと今もある写真で、全部除外になる）
        presentRow(
            "読めた・アルバムが空", added: [3, 1, 2], members: [], existing: [1, 2, 3, 4],
            expected: result(excluded: [1, 2, 3], vanished: [])
        ),
    ]
}

// MARK: - 作り直した後に確認待ちへ戻す（タスク 10.9・R11）

/// 作り直した後の規則の入力（SkyAlbumRules.afterRecreate の引数をまとめたもの）
struct SkyAfterRecreateInput {
    let records: [SkyPhotoRecord]
    let existing: Set<SkyPhotoID>
    let date: Date
}

/// 作り直した後の規則の出力。追加の結果を写す規則と同じ形（書き込む記録を識別子で引ける形と件数）で比べる
/// （返す並びは約束にしない。件数は、同じ写真を重ねて返したときに見分けるため）
typealias SkyAfterRecreateOutput = SkyApplyResultOutput

/// 作り直した後の規則の表。前の記録の時刻は SkyFixture.date()、入力の記録の並びは識別子の順と違えておく
enum SkyAfterRecreateTable {
    typealias Row = SkyRuleRow<SkyAfterRecreateInput, SkyAfterRecreateOutput>

    /// 記録を書き換える時刻（前の記録の時刻より後）
    static let recreatedAt = SkyFixture.date(100)

    /// 本物の規則を、表の入力の形で呼ぶ
    static func rule(_ input: SkyAfterRecreateInput) -> SkyAfterRecreateOutput {
        SkyAfterRecreateOutput(SkyAlbumRules.afterRecreate(input.records, existing: input.existing, at: input.date))
    }

    /// 表の 1 行。今もある写真は写真の番号で書き、期待は書き込む記録だけを並べる（書かない写真は入れない）
    private static func row(
        _ label: String,
        records: [SkyPhotoRecord],
        existing: [Int],
        expected: [SkyPhotoRecord]
    ) -> Row {
        Row(
            label: label,
            input: SkyAfterRecreateInput(
                records: records,
                existing: Set(existing.map { SkyFixture.photo($0) }),
                date: recreatedAt
            ),
            expected: SkyAfterRecreateOutput(expected)
        )
    }

    /// 表。行の名前は陽性対照の期待の破れにそのまま出る
    static let rows: [Row] = [
        // ライブラリに残る追加済みは、手も自動も、関係なし・未決になり、時刻が変わる。判定（高信頼度も）はそのまま
        // （8.22・選択を未決にするのは利用者の決定）
        row(
            "追加済みが全部残る",
            records: [
                SkyFixture.record(3, SkyFixture.judged(.sky), membership: .added(automatically: false)),
                SkyFixture.record(
                    1, SkyFixture.judged(.hold), membership: .added(automatically: false), reviewChoice: .adopted
                ),
                SkyFixture.record(2, SkyFixture.judged(.sky, highConfidence: true), membership: .added(automatically: true)),
            ],
            existing: [1, 2, 3],
            expected: [
                SkyFixture.record(3, SkyFixture.judged(.sky), updatedAt: recreatedAt),
                SkyFixture.record(1, SkyFixture.judged(.hold), updatedAt: recreatedAt),
                SkyFixture.record(2, SkyFixture.judged(.sky, highConfidence: true), updatedAt: recreatedAt),
            ]
        ),
        // ライブラリから消えた追加済み（2）は書かない（記録は追加済みのまま残り、新しいアルバムと比べたときに取り除かれる）
        row(
            "ライブラリから消えた追加済み",
            records: [
                SkyFixture.record(2, SkyFixture.judged(.sky), membership: .added(automatically: false)),
                SkyFixture.record(
                    1, SkyFixture.judged(.hold), membership: .added(automatically: false), reviewChoice: .adopted
                ),
            ],
            existing: [1],
            expected: [
                SkyFixture.record(1, SkyFixture.judged(.hold), updatedAt: recreatedAt),
            ]
        ),
        // 除外は、ライブラリに残っていても除外のまま（書かない・8.22 の補足）
        row(
            "ライブラリに残る除外",
            records: [
                SkyFixture.record(3, SkyFixture.judged(.sky), membership: .excluded, reviewChoice: .dropped),
                SkyFixture.record(1, SkyFixture.judged(.sky), membership: .added(automatically: false)),
                SkyFixture.record(2, SkyFixture.judged(.hold), membership: .excluded, reviewChoice: .adopted),
            ],
            existing: [1, 2, 3],
            expected: [
                SkyFixture.record(1, SkyFixture.judged(.sky), updatedAt: recreatedAt),
            ]
        ),
        // ライブラリから消えた除外も書かない（取り除くのは呼ぶ側・タスク 14.4）
        row(
            "ライブラリから消えた除外",
            records: [
                SkyFixture.record(2, SkyFixture.judged(.sky), membership: .excluded, reviewChoice: .dropped),
                SkyFixture.record(1, SkyFixture.judged(.sky), membership: .added(automatically: false)),
            ],
            existing: [1],
            expected: [
                SkyFixture.record(1, SkyFixture.judged(.sky), updatedAt: recreatedAt),
            ]
        ),
        // アルバムと関係なしの写真は、選択（外した・採った）も時刻もそのまま（書かない）
        row(
            "関係なしの写真",
            records: [
                SkyFixture.record(2, SkyFixture.judged(.sky), reviewChoice: .dropped),
                SkyFixture.record(3, SkyFixture.judged(.hold), reviewChoice: .adopted),
                SkyFixture.record(1, SkyFixture.judged(.sky), membership: .added(automatically: true)),
            ],
            existing: [1, 2, 3],
            expected: [
                SkyFixture.record(1, SkyFixture.judged(.sky), updatedAt: recreatedAt),
            ]
        ),
        // 判定の版と判定し直しの印は変えない（次のスキャンの対象の決め方を変えないため）
        row(
            "古い版・印あり",
            records: [
                SkyFixture.record(
                    2, SkyFixture.judged(.sky, version: SkyFixture.olderVersion),
                    membership: .added(automatically: false), reviewChoice: .adopted, needsRejudge: true
                ),
                SkyFixture.record(
                    1, SkyFixture.judged(.sky, highConfidence: true),
                    membership: .added(automatically: true), needsRejudge: true
                ),
            ],
            existing: [1, 2],
            expected: [
                SkyFixture.record(
                    2, SkyFixture.judged(.sky, version: SkyFixture.olderVersion), needsRejudge: true, updatedAt: recreatedAt
                ),
                SkyFixture.record(
                    1, SkyFixture.judged(.sky, highConfidence: true), needsRejudge: true, updatedAt: recreatedAt
                ),
            ]
        ),
        // 非該当に判定し直された追加済みと、未処理の追加済みも戻す（追加済みのまま残すと、新しいアルバムと比べたときに除外になる・9.7）。
        // 非該当は保留の候補として戻り（除外の取り消しと同じ。15.5 の問2 で利用者が決めた）、未処理は未処理のまま戻る（一覧に出ない）
        row(
            "判定し直された追加済み",
            records: [
                SkyFixture.record(
                    2, SkyFixture.judged(.nonSky), membership: .added(automatically: false), reviewChoice: .adopted
                ),
                SkyFixture.record(1, .pending(.iCloudOnly), membership: .added(automatically: true)),
            ],
            existing: [1, 2],
            expected: [
                SkyFixture.record(2, SkyFixture.judged(.hold), updatedAt: recreatedAt),
                SkyFixture.record(1, .pending(.iCloudOnly), updatedAt: recreatedAt),
            ]
        ),
        // 保留にしても、版と印は変えず、高信頼度は付けない（タスク15.5）
        row(
            "非該当の追加済み（自動）・高信頼度・古い版・印あり",
            records: [
                SkyFixture.record(
                    1, SkyFixture.judged(.nonSky, highConfidence: true, version: SkyFixture.olderVersion),
                    membership: .added(automatically: true), needsRejudge: true
                ),
            ],
            existing: [1],
            expected: [
                SkyFixture.record(
                    1, SkyFixture.judged(.hold, version: SkyFixture.olderVersion), needsRejudge: true, updatedAt: recreatedAt
                ),
            ]
        ),
        // 戻さない写真（除外の 3・関係なしの 2・ライブラリから消えた追加済みの 4）は、非該当でも保留にして書かない（タスク15.5）
        row(
            "戻さない非該当",
            records: [
                SkyFixture.record(3, SkyFixture.judged(.nonSky), membership: .excluded, reviewChoice: .dropped),
                SkyFixture.record(1, SkyFixture.judged(.sky), membership: .added(automatically: false)),
                SkyFixture.record(4, SkyFixture.judged(.nonSky), membership: .added(automatically: false)),
                SkyFixture.record(2, SkyFixture.judged(.nonSky)),
            ],
            existing: [1, 2, 3],
            expected: [
                SkyFixture.record(1, SkyFixture.judged(.sky), updatedAt: recreatedAt),
            ]
        ),
        // 今もある写真に記録の無い写真（5）が混ざっても、記録を作らない（見るのは記録の追加済みだけ）
        row(
            "今もある写真に記録の無い写真",
            records: [
                SkyFixture.record(1, SkyFixture.judged(.sky), membership: .added(automatically: false)),
            ],
            existing: [1, 5],
            expected: [
                SkyFixture.record(1, SkyFixture.judged(.sky), updatedAt: recreatedAt),
            ]
        ),
        // 追加済みがライブラリに 1 枚も無ければ、何も書かない
        row(
            "追加済みがライブラリに 1 枚も無い",
            records: [
                SkyFixture.record(2, SkyFixture.judged(.sky), membership: .added(automatically: false)),
                SkyFixture.record(1, SkyFixture.judged(.sky), membership: .added(automatically: true)),
            ],
            existing: [],
            expected: []
        ),
    ]
}

// MARK: - 自動で加える写真（タスク 21.1・21.2・R9）

/// 自動で加える写真の規則の入力（autoAddPlan の引数をまとめたもの）
struct SkyAutoAddInput {
    let judged: [SkyPhotoRecord]
    let kind: SkyScanKind
    let settings: SkyAlbumSettings
    let configuration: SkyAlbumConfiguration
    let builtVersion: SkyClassifierVersion?
    let album: SkyAlbumObservation
}

/// 自動で加える写真の表の見本の値。指定しない所は「止める条件に 1 つも当たらない」値にする
enum SkyAutoAddFixture {
    /// 本機能と自動追加の両方が ON
    static let bothOn = SkyAlbumSettings(isEnabled: true, isAutoAddEnabled: true)

    /// 出荷版の設定（高信頼度の線 0.70・追加のたびに OS の確認は出ない・タスク 18.3）
    static let decided = SkyAlbumConfiguration.decided(runsIOS17OrLater: true)

    /// 屋内・書類のラベルが無い端末で組んだ版（空の面積だけ・11.12）
    static let coverageVersion = SkyClassifierVersion(method: .skyCoverage, visionRevision: nil, rulesVersion: 2)

    /// Vision の版だけが今の版と違う版（版は等しいかだけを見ることの確かめ）
    static let otherRevisionVersion = SkyClassifierVersion(method: .combined, visionRevision: 1, rulesVersion: 2)

    /// 読めた専用アルバム。members はアルバムにもう入っている写真の番号
    static func present(_ members: [Int] = []) -> SkyAlbumObservation {
        .present(SkyAlbumSnapshot(
            id: SkyFixture.album(1),
            title: "見本",
            memberIDs: Set(members.map { SkyFixture.photo($0) })
        ))
    }

    /// 高信頼度の空の判定（既定は今の版）
    static func highSky(version: SkyClassifierVersion = SkyFixture.currentVersion) -> SkyJudgeOutcome {
        SkyFixture.judged(.sky, highConfidence: true, version: version)
    }

    /// 規則の入力。指定しない所は、差分スキャン・両方 ON・出荷版の設定・今の版・読めた空のアルバム
    static func input(
        _ judged: [SkyPhotoRecord],
        kind: SkyScanKind = .diff,
        settings: SkyAlbumSettings = bothOn,
        configuration: SkyAlbumConfiguration = decided,
        builtVersion: SkyClassifierVersion? = SkyFixture.currentVersion,
        album: SkyAlbumObservation = present()
    ) -> SkyAutoAddInput {
        SkyAutoAddInput(
            judged: judged,
            kind: kind,
            settings: settings,
            configuration: configuration,
            builtVersion: builtVersion,
            album: album
        )
    }

    /// 本物の規則
    static func rule(_ input: SkyAutoAddInput) -> [SkyPhotoID] {
        SkyAlbumRules.autoAddPlan(
            input.judged,
            kind: input.kind,
            settings: input.settings,
            configuration: input.configuration,
            builtVersion: input.builtVersion,
            album: input.album
        )
    }
}

/// 自動で加える写真を選ぶ表（タスク 21.1・R9 の前半）。止める条件には 1 つも当たらない入力だけを置く
///
/// - どの行にも、返るはずの高信頼度の空（1 番など）を混ぜる（いつも空を返す作りでも、どの行も赤になるように）
/// - 入力の記録の並びは、識別子の順と違えておく（並べ替える作りを赤にするため）
enum SkyAutoAddPickTable {
    typealias Row = SkyRuleRow<SkyAutoAddInput, [SkyPhotoID]>

    /// 表の 1 行。期待は写真の番号の並びで書く
    private static func row(_ label: String, judged: [SkyPhotoRecord], expected: [Int]) -> Row {
        Row(label: label, input: SkyAutoAddFixture.input(judged), expected: expected.map { SkyFixture.photo($0) })
    }

    /// 表。行の名前は陽性対照の期待の破れにそのまま出る
    static let rows: [Row] = [
        // 関係なしで外していない高信頼度の空は、未決でも採ったでも返す（11.3）。並びは渡されたまま
        row("高信頼度の空", judged: [
            SkyFixture.record(3, SkyAutoAddFixture.highSky()),
            SkyFixture.record(1, SkyAutoAddFixture.highSky(), reviewChoice: .adopted),
            SkyFixture.record(2, SkyAutoAddFixture.highSky()),
        ], expected: [3, 1, 2]),
        // 高信頼度に届かない空は、未決でも採ったでも返さない（11.4）
        row("高信頼度でない空", judged: [
            SkyFixture.record(2, SkyFixture.judged(.sky)),
            SkyFixture.record(3, SkyFixture.judged(.sky), reviewChoice: .adopted),
            SkyFixture.record(1, SkyAutoAddFixture.highSky()),
        ], expected: [1]),
        // 保留は、採ったものも、高信頼度の印が付いていても返さない（11.4。採った保留が入るのは確認の画面の確定だけ・7.5）
        row("保留", judged: [
            SkyFixture.record(4, SkyFixture.judged(.hold)),
            SkyFixture.record(3, SkyFixture.judged(.hold), reviewChoice: .adopted),
            SkyFixture.record(2, SkyFixture.judged(.hold, highConfidence: true)),
            SkyFixture.record(1, SkyAutoAddFixture.highSky()),
        ], expected: [1]),
        // 非該当は、高信頼度の印が付いていても返さない
        row("非該当", judged: [
            SkyFixture.record(3, SkyFixture.judged(.nonSky)),
            SkyFixture.record(2, SkyFixture.judged(.nonSky, highConfidence: true)),
            SkyFixture.record(1, SkyAutoAddFixture.highSky()),
        ], expected: [1]),
        // 未処理は、4 つの理由のどれでも返さない
        row("未処理（4 つの理由）", judged: [
            SkyFixture.record(5, .pending(.iCloudOnly)),
            SkyFixture.record(4, .pending(.loadFailed)),
            SkyFixture.record(3, .pending(.permissionChanged)),
            SkyFixture.record(2, .pending(.interrupted)),
            SkyFixture.record(1, SkyAutoAddFixture.highSky()),
        ], expected: [1]),
        // 除外は、高信頼度の空でも入れ直さない（9.8・11.5）。選択が未決でも採ったでも同じ
        row("除外", judged: [
            SkyFixture.record(3, SkyAutoAddFixture.highSky(), membership: .excluded),
            SkyFixture.record(2, SkyAutoAddFixture.highSky(), membership: .excluded, reviewChoice: .adopted),
            SkyFixture.record(1, SkyAutoAddFixture.highSky()),
        ], expected: [1]),
        // 追加済みは、手でも自動でも返さない（もう入っている）
        row("追加済み（手と自動）", judged: [
            SkyFixture.record(3, SkyAutoAddFixture.highSky(), membership: .added(automatically: false)),
            SkyFixture.record(2, SkyAutoAddFixture.highSky(), membership: .added(automatically: true)),
            SkyFixture.record(1, SkyAutoAddFixture.highSky()),
        ], expected: [1]),
        // 確認の画面で外したまま確定していない写真は返さない（2026-12-23 の利用者の決定）
        row("外した選択（未確定）", judged: [
            SkyFixture.record(2, SkyAutoAddFixture.highSky(), reviewChoice: .dropped),
            SkyFixture.record(1, SkyAutoAddFixture.highSky()),
        ], expected: [1]),
        // 判定し直しの印が残る記録（判定し直せず、前の判定が残った）は返さない（2026-12-23 の利用者の決定）
        row("判定し直しの印", judged: [
            SkyFixture.record(2, SkyAutoAddFixture.highSky(), needsRejudge: true),
            SkyFixture.record(1, SkyAutoAddFixture.highSky()),
        ], expected: [1]),
        // この端末で組んだ版と違う版で判定した記録は返さない（2026-12-23 の利用者の決定）。
        // 規則の版だけ違う（3）・Vision の版だけ違う（2）のどちらも、ほかの版にする
        row("ほかの版", judged: [
            SkyFixture.record(3, SkyAutoAddFixture.highSky(version: SkyFixture.olderVersion)),
            SkyFixture.record(2, SkyAutoAddFixture.highSky(version: SkyAutoAddFixture.otherRevisionVersion)),
            SkyFixture.record(1, SkyAutoAddFixture.highSky()),
        ], expected: [1]),
        // 同じ写真が重なったら、最初の 1 つだけを残す
        row("重なり", judged: [
            SkyFixture.record(2, SkyAutoAddFixture.highSky()),
            SkyFixture.record(1, SkyAutoAddFixture.highSky()),
            SkyFixture.record(2, SkyAutoAddFixture.highSky()),
        ], expected: [2, 1]),
        // 全部の種類を混ぜても、関係なしで外していない、今の版の高信頼度の空だけが、渡された並びのまま出る
        row("混ぜた並び", judged: [
            SkyFixture.record(8, SkyFixture.judged(.hold), reviewChoice: .adopted),
            SkyFixture.record(3, SkyAutoAddFixture.highSky(), membership: .excluded),
            SkyFixture.record(11, SkyAutoAddFixture.highSky(), reviewChoice: .adopted),
            SkyFixture.record(1, SkyFixture.judged(.nonSky)),
            SkyFixture.record(7, .pending(.interrupted)),
            SkyFixture.record(2, SkyAutoAddFixture.highSky(), membership: .added(automatically: true)),
            SkyFixture.record(5, SkyAutoAddFixture.highSky(), reviewChoice: .dropped),
            SkyFixture.record(6, SkyAutoAddFixture.highSky()),
            SkyFixture.record(9, SkyAutoAddFixture.highSky(), needsRejudge: true),
            SkyFixture.record(10, SkyAutoAddFixture.highSky(version: SkyFixture.olderVersion)),
            SkyFixture.record(4, SkyFixture.judged(.sky)),
        ], expected: [11, 6]),
    ]
}

/// 自動追加を止める条件の表（タスク 21.2・R9 の後半）。記録はどの行も「返るはずの高信頼度の空 2 枚」にする
/// （止める条件だけが結果を決めるように。空の面積の端末の行だけは、記録の版を組んだ版にそろえる）
enum SkyAutoAddGateTable {
    typealias Row = SkyRuleRow<SkyAutoAddInput, [SkyPhotoID]>

    /// どの行にも渡す記録（高信頼度の空 2 枚・並びは識別子の順と違える）
    private static func twoHighSkies(version: SkyClassifierVersion = SkyFixture.currentVersion) -> [SkyPhotoRecord] {
        [
            SkyFixture.record(2, SkyAutoAddFixture.highSky(version: version)),
            SkyFixture.record(1, SkyAutoAddFixture.highSky(version: version)),
        ]
    }

    /// 出荷版の設定から 1 か所だけ変えた設定
    private static func configuration(_ change: (inout SkyAlbumConfiguration) -> Void) -> SkyAlbumConfiguration {
        var configuration = SkyAutoAddFixture.decided
        change(&configuration)
        return configuration
    }

    /// 表。行の名前は陽性対照の期待の破れにそのまま出る
    static let rows: [Row] = [
        // 止める条件に 1 つも当たらなければ、渡された並びのまま返す（読めた空のアルバムでも返す）
        Row(label: "差分・全部そろう", input: SkyAutoAddFixture.input(twoHighSkies()), expected: SkyFixture.photos(1 ... 2).reversed()),
        // 差分スキャンのほかの結果は、自動追加が ON でも返さない（必ず利用者が確かめる・11.6）
        Row(label: "初回スキャン", input: SkyAutoAddFixture.input(twoHighSkies(), kind: .initial), expected: []),
        Row(label: "新しい写真の判定", input: SkyAutoAddFixture.input(twoHighSkies(), kind: .newPhotos), expected: []),
        Row(label: "再スキャン", input: SkyAutoAddFixture.input(twoHighSkies(), kind: .rescan), expected: []),
        // 自動追加のトグルが OFF なら返さない（11.10）
        Row(
            label: "自動追加の OFF",
            input: SkyAutoAddFixture.input(
                twoHighSkies(), settings: SkyAlbumSettings(isEnabled: true, isAutoAddEnabled: false)
            ),
            expected: []
        ),
        // 本機能が OFF なら、自動追加のトグルが残っていても返さない（3.6。2026-12-23 に Claude が決めた）
        Row(
            label: "本機能の OFF",
            input: SkyAutoAddFixture.input(
                twoHighSkies(), settings: SkyAlbumSettings(isEnabled: false, isAutoAddEnabled: true)
            ),
            expected: []
        ),
        // アルバムが無い（消えた）・読めないときは返さない（自動追加のためにアルバムを作らない・11.7）
        Row(label: "アルバムが見つからない", input: SkyAutoAddFixture.input(twoHighSkies(), album: .missing), expected: []),
        Row(label: "アルバムが読めない", input: SkyAutoAddFixture.input(twoHighSkies(), album: .unreadable), expected: []),
        // アルバムの今の中身は見ない（もう入っている写真を外すのは、加える所の規則・8.23。2026-12-23 に Claude が決めた）
        Row(
            label: "アルバムにもう入っている写真",
            input: SkyAutoAddFixture.input(twoHighSkies(), album: SkyAutoAddFixture.present([2])),
            expected: SkyFixture.photos(1 ... 2).reversed()
        ),
        // 設定の値がトグルを出さない形なら返さない（offersAutoAdd・タスク 18.3）。
        // 高信頼度の線が無い（11.2）・追加のたびに OS の確認が出る、またはまだ分からない（11.11）
        Row(
            label: "高信頼度の線なし",
            input: SkyAutoAddFixture.input(
                twoHighSkies(), configuration: configuration { $0.classifier.thresholds.highConfidenceCoverage = nil }
            ),
            expected: []
        ),
        Row(
            label: "確認の表示が出る",
            input: SkyAutoAddFixture.input(
                twoHighSkies(), configuration: configuration { $0.addShowsSystemConfirmation = true }
            ),
            expected: []
        ),
        Row(
            label: "確認の表示がまだ分からない",
            input: SkyAutoAddFixture.input(
                twoHighSkies(), configuration: configuration { $0.addShowsSystemConfirmation = nil }
            ),
            expected: []
        ),
        // 屋内・書類のラベルが無く「空の面積」で組んだ端末では返さない（11.12）。
        // 記録の版を組んだ版にそろえ、版の違いでなく、この条件だけで止まることを見る
        Row(
            label: "空の面積だけの端末",
            input: SkyAutoAddFixture.input(
                twoHighSkies(version: SkyAutoAddFixture.coverageVersion), builtVersion: SkyAutoAddFixture.coverageVersion
            ),
            expected: []
        ),
        // 判定を組めなかった端末では返さない
        Row(label: "判定を組めなかった", input: SkyAutoAddFixture.input(twoHighSkies(), builtVersion: nil), expected: []),
    ]
}

// MARK: - 差分で判定する写真（タスク 19.2・R8）

/// 差分の規則の入力（diffPlan の引数をまとめたもの）
struct SkyDiffPlanInput {
    let changes: SkyLibraryChanges
    let library: [SkyPhotoID]
    let existing: Set<SkyPhotoID>
    let records: SkyRecordIndex
    let version: SkyClassifierVersion
    let date: Date
}

/// 差分の表の見本の値（消えたと分かった時刻の値は、全件の突き合わせの表でも使う）
enum SkyDiffPlanFixture {
    /// 書き換えた記録に書く時刻（記録の見本の時刻 SkyFixture.date() と違えておく）
    static let markedAt = SkyFixture.date(60)

    // 消えたと分かった時刻。30 日は 2,592,000 秒（規則の定数は使わず、markedAt から手で引いた値）
    /// markedAt のちょうど 30 日前
    static let noticedExactly30DaysAgo = SkyFixture.date(-2_591_940)
    /// markedAt の 30 日前より 1 秒あと（まだ 30 日たっていない）
    static let noticedJustUnder30DaysAgo = SkyFixture.date(-2_591_939)
    /// markedAt の 40 日と 1 分前
    static let noticedLongAgo = SkyFixture.date(-3_456_000)
    /// markedAt の 50 秒前
    static let noticedRecently = SkyFixture.date(10)

    /// Vision の版だけが今の版と違う版（版は等しいかだけを見ることの確かめ）
    static let otherRevisionVersion = SkyClassifierVersion(method: .combined, visionRevision: 1, rulesVersion: 2)

    /// 差分。写真とアルバムは番号で書く（次に保存する印は、この規則では読まない）
    static func changes(
        inserted: [Int] = [],
        updated: [Int] = [],
        deleted: [Int] = [],
        inside: [Int] = [],
        albums: [Int] = []
    ) -> SkyLibraryChanges {
        SkyLibraryChanges(
            inserted: Set(inserted.map { SkyFixture.photo($0) }),
            updated: Set(updated.map { SkyFixture.photo($0) }),
            deleted: Set(deleted.map { SkyFixture.photo($0) }),
            changedAlbums: Set(albums.map { SkyFixture.album($0) }),
            updatedInsideSelfWrites: Set(inside.map { SkyFixture.photo($0) }),
            latestToken: SkyChangeToken(archived: Data([0x01]))
        )
    }

    /// 印を立てた記録（判定し直しの印を立て、時刻だけを markedAt にする。ほかは渡した記録のまま）
    static func marked(_ record: SkyPhotoRecord) -> SkyPhotoRecord {
        var marked = record
        marked.needsRejudge = true
        marked.updatedAt = markedAt
        return marked
    }

    /// 消えたと分かった時刻を付けた記録（ほかに変えるのは、書き換えた時刻だけ）
    static func noticed(_ record: SkyPhotoRecord) -> SkyPhotoRecord {
        var noticed = record
        noticed.deletionNoticedAt = markedAt
        noticed.updatedAt = markedAt
        return noticed
    }

    /// 消えたと分かった時刻を外した記録（除外のまま。ほかに変えるのは、書き換えた時刻だけ）
    static func returned(_ record: SkyPhotoRecord) -> SkyPhotoRecord {
        var returned = record
        returned.deletionNoticedAt = nil
        returned.updatedAt = markedAt
        return returned
    }

    /// 本物の規則
    static func rule(_ input: SkyDiffPlanInput) -> SkyDiffPlan {
        SkyAlbumRules.diffPlan(
            input.changes,
            library: input.library,
            existing: input.existing,
            // この表は、日時を比べられない写真（更新が出たら判定し直す側）で見る。日時の表は SkyAlbumModificationDateRulesTests（タスク21.5）
            modificationDates: [:],
            records: input.records,
            version: input.version,
            at: input.date
        )
    }
}

/// 差分の規則の表（タスク 19.2・R8）。版は SkyFixture.currentVersion を今の版として渡す
///
/// - どの行にも、返るはずの写真（判定する写真など）を混ぜる（空の計画を返す作りでも、どの行も赤になるように）
/// - ライブラリの並びは、識別子の順と違えておく（並べ替える作りを赤にするため）
/// - 取れなくなった除外の写真の行は R12（9.15・9.16・2026-12-25 の利用者の決定・タスク 18.2）。除外でない写真は 9.9 のまま
/// - 今ある写真（existing）は、書かなければ「ライブラリの並びにある、記録の写真」になる
enum SkyDiffPlanTable {
    typealias Row = SkyRuleRow<SkyDiffPlanInput, SkyDiffPlan>

    /// 表の 1 行。ライブラリ・今ある写真・判定する写真・取り除く写真は番号で書き、書き換えた記録は記録で書く
    private static func row(
        _ label: String,
        changes: SkyLibraryChanges = SkyDiffPlanFixture.changes(),
        library: [Int],
        existing: [Int]? = nil,
        records: [SkyPhotoRecord],
        judge: [Int],
        mark: [SkyPhotoRecord] = [],
        remove: [Int] = [],
        reconcile: Bool = false
    ) -> Row {
        Row(
            label: label,
            input: SkyDiffPlanInput(
                changes: changes,
                library: library.map { SkyFixture.photo($0) },
                existing: existing.map { Set($0.map { SkyFixture.photo($0) }) }
                    ?? Set(library.map { SkyFixture.photo($0) }).intersection(records.map(\.id)),
                records: SkyFixture.index(records),
                version: SkyFixture.currentVersion,
                date: SkyDiffPlanFixture.markedAt
            ),
            expected: SkyDiffPlan(
                toJudge: judge.map { SkyFixture.photo($0) },
                toMark: mark,
                toRemove: Set(remove.map { SkyFixture.photo($0) }),
                shouldReconcile: reconcile
            )
        )
    }

    // 印を立てる行の記録（期待にも同じ記録を marked で使う）
    private static let updatedSky = SkyFixture.record(1, SkyFixture.judged(.sky), membership: .excluded)
    private static let updatedHold = SkyFixture.record(
        2, SkyFixture.judged(.hold), membership: .added(automatically: true), reviewChoice: .adopted
    )
    private static let updatedNonSky = SkyFixture.record(3, SkyFixture.judged(.nonSky))
    private static let outsideHold = SkyFixture.record(2, SkyFixture.judged(.hold))
    private static let mixedSky = SkyFixture.record(1, SkyFixture.judged(.sky))

    /// 除外の空の記録（消えたと分かった時刻は、渡したときだけ付く）
    private static func excluded(
        _ number: Int,
        version: SkyClassifierVersion = SkyFixture.currentVersion,
        noticed: Date? = nil
    ) -> SkyPhotoRecord {
        SkyFixture.record(
            number, SkyFixture.judged(.sky, version: version), membership: .excluded, deletionNoticedAt: noticed
        )
    }

    // 時刻を外すのと判定し直しの印が重なる行の記録（期待にも使う）。どれも除外で、消えたと分かった時刻がある
    private static let backSky = excluded(1, noticed: SkyDiffPlanFixture.noticedRecently)
    private static let backOlder = excluded(4, version: SkyFixture.olderVersion, noticed: SkyDiffPlanFixture.noticedRecently)
    private static let backPending = SkyFixture.record(
        5, .pending(.loadFailed), membership: .excluded, deletionNoticedAt: SkyDiffPlanFixture.noticedRecently
    )
    private static let backMarked = SkyFixture.record(
        6, SkyFixture.judged(.hold), membership: .excluded, needsRejudge: true,
        deletionNoticedAt: SkyDiffPlanFixture.noticedRecently
    )

    /// 表。行の名前は陽性対照の期待の破れにそのまま出る
    static let rows: [Row] = [
        // 足された写真は、記録が無いので、ライブラリの並びのまま判定する
        row(
            "足された写真（記録なし）",
            changes: SkyDiffPlanFixture.changes(inserted: [1, 2, 3]),
            library: [3, 1, 2], records: [], judge: [3, 1, 2]
        ),
        // 範囲の外の写真（動画・スクリーンショット・範囲の外の日付）は、足されても判定しない
        row(
            "範囲の外の足された写真",
            changes: SkyDiffPlanFixture.changes(inserted: [1, 2, 4, 5]),
            library: [2, 1], records: [], judge: [2, 1]
        ),
        // 未処理は、変更が無くても、4 つの理由のどれでも判定する
        row("未処理（4 つの理由）", library: [4, 2, 3, 1], records: [
            SkyFixture.record(1, .pending(.iCloudOnly)),
            SkyFixture.record(2, .pending(.loadFailed)),
            SkyFixture.record(3, .pending(.permissionChanged)),
            SkyFixture.record(4, .pending(.interrupted)),
        ], judge: [4, 2, 3, 1]),
        // 窓の外の更新は、今の版の判定済みを判定し直し、印を立てる（10.9）。印の記録は関係と確認の選択を変えない（10.10）
        row(
            "窓の外の更新（同じ版）",
            changes: SkyDiffPlanFixture.changes(updated: [1, 2, 3]),
            library: [3, 1, 2], records: [updatedSky, updatedHold, updatedNonSky],
            judge: [3, 1, 2],
            mark: [updatedNonSky, updatedSky, updatedHold].map(SkyDiffPlanFixture.marked)
        ),
        // 窓の中の更新だけの写真は、判定し直す理由に数えない（10.11・R8）
        row(
            "窓の中の更新だけ",
            changes: SkyDiffPlanFixture.changes(updated: [2], inside: [1]),
            library: [2, 1], records: [SkyFixture.record(1, SkyFixture.judged(.sky)), outsideHold],
            judge: [2], mark: [SkyDiffPlanFixture.marked(outsideHold)]
        ),
        // 窓の中の更新に出ても、ほかの理由（未処理・記録なし・印あり）があれば判定する（「数えない」は「外す」ではない）
        row(
            "窓の中の更新でも、ほかの理由があれば判定",
            changes: SkyDiffPlanFixture.changes(inserted: [2], inside: [1, 2, 3]),
            library: [3, 1, 2], records: [
                SkyFixture.record(1, .pending(.loadFailed)),
                SkyFixture.record(3, SkyFixture.judged(.sky), needsRejudge: true),
            ],
            judge: [3, 1, 2]
        ),
        // 今の版で判定済みで、印も更新も無い写真は判定しない（10.2）
        row("更新の無い同じ版", library: [2, 1, 3], records: [
            SkyFixture.record(1, SkyFixture.judged(.sky)),
            SkyFixture.record(2, SkyFixture.judged(.nonSky)),
            SkyFixture.record(3, .pending(.interrupted)),
        ], judge: [3]),
        // 印の残る写真（前に判定し直せなかった）は、変更が無くても判定する。印は立て直さない
        row("印の残る同じ版", library: [2, 1], records: [
            SkyFixture.record(1, SkyFixture.judged(.hold), needsRejudge: true),
            SkyFixture.record(2, SkyFixture.judged(.sky), membership: .excluded, needsRejudge: true),
        ], judge: [2, 1]),
        // ほかの版の写真は、更新されても印があっても判定せず、印も立てない（再スキャンまで待つ・10.6）。
        // 規則の版だけ違う（1・4）・Vision の版だけ違う（2）のどちらも、ほかの版にする
        row(
            "ほかの版",
            changes: SkyDiffPlanFixture.changes(updated: [1, 2]),
            library: [2, 4, 1, 3], records: [
                SkyFixture.record(1, SkyFixture.judged(.sky, version: SkyFixture.olderVersion)),
                SkyFixture.record(2, SkyFixture.judged(.hold, version: SkyDiffPlanFixture.otherRevisionVersion)),
                SkyFixture.record(4, SkyFixture.judged(.sky, version: SkyFixture.olderVersion), needsRejudge: true),
            ],
            judge: [3]
        ),
        // 消えた写真は、記録があれば、追加済みも未処理も取り除く（10.12・9.9）。
        // 除外だけは取り除かず、消えたと分かった時刻を付ける（9.15・9.16・R12）
        row(
            "消えた写真（記録あり）",
            changes: SkyDiffPlanFixture.changes(deleted: [1, 2, 3]),
            library: [4], records: [
                excluded(1),
                SkyFixture.record(2, SkyFixture.judged(.sky), membership: .added(automatically: true)),
                SkyFixture.record(3, .pending(.iCloudOnly)),
            ],
            judge: [4], mark: [SkyDiffPlanFixture.noticed(excluded(1))], remove: [2, 3]
        ),
        // 記録の無い消えた写真は、取り除く写真に入れない
        row(
            "消えた写真（記録なし）",
            changes: SkyDiffPlanFixture.changes(deleted: [5, 6]),
            library: [1], records: [SkyFixture.record(1, .pending(.permissionChanged))],
            judge: [1]
        ),
        // 消して戻した写真（今もライブラリにある）は取り除かず、今の版の判定済みなので判定もしない（除外が残る）
        row(
            "消して戻した写真（今も範囲にある）",
            changes: SkyDiffPlanFixture.changes(inserted: [1], deleted: [1]),
            library: [2, 1], records: [
                SkyFixture.record(1, SkyFixture.judged(.sky), membership: .excluded),
                SkyFixture.record(2, .pending(.loadFailed)),
            ],
            judge: [2]
        ),
        // 除外でない写真も、消して戻して今も範囲にあれば取り除かない（今ある写真に渡し忘れても、範囲にあれば残す）
        row(
            "消して戻した写真（除外でない）",
            changes: SkyDiffPlanFixture.changes(inserted: [1], deleted: [1]),
            library: [2, 1], existing: [],
            records: [SkyFixture.record(1, SkyFixture.judged(.sky), membership: .added(automatically: true))],
            judge: [2]
        ),
        // 足されて消えた写真（今は無い）は、記録があれば取り除き、判定しない
        row(
            "足されて消えた写真（今は無い）",
            changes: SkyDiffPlanFixture.changes(inserted: [2], deleted: [2]),
            library: [1], records: [SkyFixture.record(2, .pending(.interrupted))],
            judge: [1], remove: [2]
        ),
        // 除外でない写真が、消して戻して範囲の外にだけある（今ある写真に出る 2・3）なら、記録を残す。
        // 今も無い 4 だけを取り除く（タスク 20.1 で直した 19.2 の限りの穴。全件の突き合わせと同じ決め方）
        row(
            "消して戻した写真（範囲の外・除外でない）",
            changes: SkyDiffPlanFixture.changes(deleted: [2, 3, 4]),
            library: [], existing: [2, 3], records: [
                SkyFixture.record(2, SkyFixture.judged(.sky), membership: .added(automatically: false)),
                SkyFixture.record(3, SkyFixture.judged(.hold)),
                SkyFixture.record(4, SkyFixture.judged(.sky)),
            ],
            judge: [], remove: [4]
        ),
        // 範囲の外に出た写真（非表示にした写真など）の更新は、判定せず、印も立てず、取り除きもしない
        row(
            "範囲の外に出た写真の更新（非表示など）",
            changes: SkyDiffPlanFixture.changes(updated: [1]),
            library: [2], records: [SkyFixture.record(1, SkyFixture.judged(.sky), membership: .excluded)],
            judge: [2]
        ),
        // 取れないまま 30 日たった除外は取り除く（ちょうど 30 日の 1・ずっと前の 3・また消えたと出た 5）。
        // 1 秒足りない 2 は残す。もう時刻のある 4 は、また消えたと出ても、前の時刻のまま書き換えない
        row(
            "消えた除外の期限（30 日）",
            changes: SkyDiffPlanFixture.changes(deleted: [4, 5]),
            library: [], records: [
                excluded(1, noticed: SkyDiffPlanFixture.noticedExactly30DaysAgo),
                excluded(2, noticed: SkyDiffPlanFixture.noticedJustUnder30DaysAgo),
                excluded(3, noticed: SkyDiffPlanFixture.noticedLongAgo),
                excluded(4, noticed: SkyDiffPlanFixture.noticedRecently),
                excluded(5, noticed: SkyDiffPlanFixture.noticedLongAgo),
            ],
            judge: [], remove: [1, 3, 5]
        ),
        // 30 日を過ぎていても、今範囲にあれば取り除かず、時刻を外して除外のまま残す。今ある写真に渡し忘れても同じ
        row(
            "また取れた除外（範囲にある）",
            library: [1], existing: [],
            records: [excluded(1, version: SkyFixture.olderVersion, noticed: SkyDiffPlanFixture.noticedLongAgo)],
            judge: [],
            mark: [SkyDiffPlanFixture.returned(excluded(1, version: SkyFixture.olderVersion))]
        ),
        // 範囲の外でも、今ある写真なら取れる：1 は時刻を外し、消して戻した 3 には時刻を付けない
        row(
            "また取れた除外（範囲の外・今もある）",
            changes: SkyDiffPlanFixture.changes(deleted: [3]),
            library: [], existing: [1, 3],
            records: [excluded(1, noticed: SkyDiffPlanFixture.noticedLongAgo), excluded(3)],
            judge: [], mark: [SkyDiffPlanFixture.returned(excluded(1))]
        ),
        // 足された・消えたの両方に出て、今は取れない除外は、どちらが後か分からないので残し続ける
        // （時刻を付けず、あれば外す。2026-12-25 の利用者の決定）
        row(
            "足されたと消えたの両方に出て、取れない除外",
            changes: SkyDiffPlanFixture.changes(inserted: [1, 3], deleted: [1, 3]),
            library: [],
            records: [excluded(1, noticed: SkyDiffPlanFixture.noticedLongAgo), excluded(3)],
            judge: [], mark: [SkyDiffPlanFixture.returned(excluded(1))]
        ),
        // 時刻を外すのと判定し直しの印が同じ写真（1）に重なっても、書き換えは 1 件。
        // 判定しない写真（ほかの版の 4）も、印の残る写真（6）も、未処理（5）も、取れたら時刻を外す
        row(
            "時刻を外すのと判定し直しの印の重なり",
            changes: SkyDiffPlanFixture.changes(updated: [1, 4]),
            library: [3, 6, 1, 5, 4], records: [backSky, backOlder, backPending, backMarked],
            judge: [3, 6, 1, 5],
            mark: [
                SkyDiffPlanFixture.returned(backMarked),
                SkyDiffPlanFixture.returned(SkyDiffPlanFixture.marked(backSky)),
                SkyDiffPlanFixture.returned(backPending),
                SkyDiffPlanFixture.returned(backOlder),
            ]
        ),
        // 書き換えた記録の並びは、範囲の写真が先（ライブラリの並び）、範囲の外の写真は後ろに識別子の順
        row(
            "範囲の外の書き換えの並び",
            changes: SkyDiffPlanFixture.changes(deleted: [8, 2]),
            library: [9], existing: [9, 5], records: [
                excluded(8), excluded(2),
                excluded(5, noticed: SkyDiffPlanFixture.noticedRecently),
                excluded(9, version: SkyFixture.olderVersion, noticed: SkyDiffPlanFixture.noticedRecently),
            ],
            judge: [],
            mark: [
                SkyDiffPlanFixture.returned(excluded(9, version: SkyFixture.olderVersion)),
                SkyDiffPlanFixture.noticed(excluded(2)),
                SkyDiffPlanFixture.returned(excluded(5)),
                SkyDiffPlanFixture.noticed(excluded(8)),
            ]
        ),
        // アルバムの変更が 1 つでもあれば、中身を比べる
        row(
            "アルバムの変更",
            changes: SkyDiffPlanFixture.changes(albums: [1, 2]),
            library: [1], records: [], judge: [1], reconcile: true
        ),
        // 全部の種類を混ぜても、ライブラリの並びのまま判定し、印は窓の外で更新された今の版の写真だけに立てる。
        // 消えた除外（5）は取り除かずに時刻を付け、更新だけ出た取れない除外（11・非表示など）は何も変えない
        row(
            "混ぜた並び",
            changes: SkyDiffPlanFixture.changes(
                inserted: [2, 8], updated: [1, 7, 11], deleted: [5, 10], inside: [4], albums: [1]
            ),
            library: [9, 2, 6, 4, 1, 7, 3], records: [
                mixedSky,
                SkyFixture.record(3, .pending(.iCloudOnly)),
                SkyFixture.record(4, SkyFixture.judged(.hold)),
                SkyFixture.record(5, SkyFixture.judged(.sky), membership: .excluded),
                SkyFixture.record(6, SkyFixture.judged(.nonSky)),
                SkyFixture.record(7, SkyFixture.judged(.sky, version: SkyFixture.olderVersion)),
                SkyFixture.record(9, SkyFixture.judged(.hold), needsRejudge: true),
                SkyFixture.record(11, SkyFixture.judged(.sky), membership: .excluded),
            ],
            judge: [9, 2, 1, 3],
            mark: [SkyDiffPlanFixture.marked(mixedSky), SkyDiffPlanFixture.noticed(excluded(5))],
            reconcile: true
        ),
    ]
}

// MARK: - 履歴が使えないときの全件の突き合わせ（タスク 19.3・6.5・10.12）

/// 全件の突き合わせの規則の入力（fullResyncPlan の引数をまとめたもの）
struct SkyFullResyncPlanInput {
    let library: [SkyPhotoID]
    let existing: Set<SkyPhotoID>
    let records: SkyRecordIndex
    let version: SkyClassifierVersion
    let date: Date
}

/// 全件の突き合わせの規則の表（タスク 19.3）。版は SkyFixture.currentVersion を今の版として渡す
///
/// - 期待はどの行も「判定し直しの印を立てる記録は無い・アルバムの中身は比べる（shouldReconcile は true）」。
///   書き換える記録（toMark）は、また取れた除外の、消えたと分かった時刻を外したものだけ（R12）
/// - どの行にも、判定する写真か取り除く写真を混ぜる（空の計画を返す作りが、比べるかでなく中身で赤になるように）
/// - ライブラリの並びは、識別子の順と違えておく（並べ替える作りを赤にするため）
/// - existing は「記録の写真のうち今もある写真」なので、ふつうは library にある記録の写真も入れておく
///   （わざと入れ忘れたのは「範囲にあって、今ある写真に渡し忘れた写真」の行と、「また取れた除外」の行の写真 6）
/// - 取れなくなった除外の写真は取り除かない（9.15・R12・2026-12-25 の利用者の決定・タスク 18.2）
enum SkyFullResyncPlanTable {
    typealias Row = SkyRuleRow<SkyFullResyncPlanInput, SkyDiffPlan>

    /// 本物の規則
    static func rule(_ input: SkyFullResyncPlanInput) -> SkyDiffPlan {
        SkyAlbumRules.fullResyncPlan(
            library: input.library,
            existing: input.existing,
            records: input.records,
            version: input.version,
            at: input.date
        )
    }

    /// 除外の空の記録（消えたと分かった時刻は、渡したときだけ付く）
    private static func excluded(
        _ number: Int,
        version: SkyClassifierVersion = SkyFixture.currentVersion,
        noticed: Date? = nil
    ) -> SkyPhotoRecord {
        SkyFixture.record(
            number, SkyFixture.judged(.sky, version: version), membership: .excluded, deletionNoticedAt: noticed
        )
    }

    /// 表の 1 行。ライブラリ・今ある写真・判定する写真・取り除く写真は番号で書き、書き換えた記録は記録で書く
    private static func row(
        _ label: String,
        library: [Int],
        existing: [Int],
        records: [SkyPhotoRecord],
        judge: [Int],
        mark: [SkyPhotoRecord] = [],
        remove: [Int] = []
    ) -> Row {
        Row(
            label: label,
            input: SkyFullResyncPlanInput(
                library: library.map { SkyFixture.photo($0) },
                existing: Set(existing.map { SkyFixture.photo($0) }),
                records: SkyFixture.index(records),
                version: SkyFixture.currentVersion,
                date: SkyDiffPlanFixture.markedAt
            ),
            expected: SkyDiffPlan(
                toJudge: judge.map { SkyFixture.photo($0) },
                toMark: mark,
                toRemove: Set(remove.map { SkyFixture.photo($0) }),
                shouldReconcile: true
            )
        )
    }

    /// 表。行の名前は陽性対照の期待の破れにそのまま出る
    static let rows: [Row] = [
        // 足された写真は、記録が無いので、ライブラリの並びのまま判定する（今の版の判定済みは判定しない）
        row(
            "足された写真（記録なし）",
            library: [3, 1, 2], existing: [2], records: [SkyFixture.record(2, SkyFixture.judged(.sky))],
            judge: [3, 1]
        ),
        // 未処理は、4 つの理由のどれでも、もう一度判定する（6.5）
        row("未処理（4 つの理由）", library: [4, 2, 3, 1], existing: [1, 2, 3, 4], records: [
            SkyFixture.record(1, .pending(.iCloudOnly)),
            SkyFixture.record(2, .pending(.loadFailed)),
            SkyFixture.record(3, .pending(.permissionChanged)),
            SkyFixture.record(4, .pending(.interrupted)),
        ], judge: [4, 2, 3, 1]),
        // 今の版で印の残る写真は判定する。印の記録は toMark に入れ直さない
        row("今の版で印あり（印は立て直さない）", library: [2, 1], existing: [1, 2], records: [
            SkyFixture.record(1, SkyFixture.judged(.hold), needsRejudge: true),
            SkyFixture.record(2, SkyFixture.judged(.sky), membership: .excluded, needsRejudge: true),
        ], judge: [2, 1]),
        // 今の版で印の無い判定済みは判定しない（期限切れの間に編集されていても分からない＝既知の制約）
        row("今の版で印なし（期限切れの間の編集は拾わない）", library: [2, 1, 3], existing: [1, 3], records: [
            SkyFixture.record(1, SkyFixture.judged(.sky)),
            SkyFixture.record(3, SkyFixture.judged(.sky), membership: .added(automatically: true)),
        ], judge: [2]),
        // ほかの版の写真は、印があっても無くても判定しない（再スキャンまで待つ・10.6）。
        // 規則の版だけ違う（1・4）・Vision の版だけ違う（2・5）のどちらにも、印のある記録と無い記録を置く
        row("ほかの版", library: [2, 4, 1, 3, 5], existing: [1, 2, 4, 5], records: [
            SkyFixture.record(1, SkyFixture.judged(.sky, version: SkyFixture.olderVersion)),
            SkyFixture.record(
                2, SkyFixture.judged(.hold, version: SkyDiffPlanFixture.otherRevisionVersion), needsRejudge: true
            ),
            SkyFixture.record(4, SkyFixture.judged(.sky, version: SkyFixture.olderVersion), needsRejudge: true),
            SkyFixture.record(5, SkyFixture.judged(.nonSky, version: SkyDiffPlanFixture.otherRevisionVersion)),
        ], judge: [3]),
        // 消えた写真（範囲にも今ある写真にも無い・記録あり）は取り除く（10.12）
        row(
            "消えた写真（関係なし）",
            library: [3], existing: [], records: [SkyFixture.record(1, SkyFixture.judged(.sky))],
            judge: [3], remove: [1]
        ),
        // 消えた追加済みは、手で加えたものも自動のものも、除外にせず取り除く（タスクの指定）
        row("消えた追加済み（除外にしない）", library: [3], existing: [], records: [
            SkyFixture.record(1, SkyFixture.judged(.sky), membership: .added(automatically: false)),
            SkyFixture.record(2, SkyFixture.judged(.sky), membership: .added(automatically: true)),
        ], judge: [3], remove: [1, 2]),
        // 取れない除外は取り除かず、時刻も付けない（履歴が無いので、消えたのか非表示なのかを見分けられない・9.15・R12）
        row(
            "消えた除外",
            library: [3], existing: [], records: [excluded(1)],
            judge: [3]
        ),
        // また取れた除外は、消えたと分かった時刻を外して残す。今ある写真に渡し忘れても、範囲にあれば取れる（6）。
        // 範囲の外の写真（5・3）は後ろに識別子の順。取れないままの 4 は、30 日を過ぎていてもここでは取り除かない
        row(
            "また取れた除外",
            library: [2, 6, 1], existing: [1, 3, 5], records: [
                excluded(1, noticed: SkyDiffPlanFixture.noticedLongAgo),
                excluded(3, noticed: SkyDiffPlanFixture.noticedRecently),
                excluded(4, noticed: SkyDiffPlanFixture.noticedLongAgo),
                excluded(5, noticed: SkyDiffPlanFixture.noticedRecently),
                excluded(6, version: SkyFixture.olderVersion, noticed: SkyDiffPlanFixture.noticedRecently),
            ],
            judge: [2],
            mark: [
                excluded(6, version: SkyFixture.olderVersion), excluded(1), excluded(3), excluded(5),
            ].map(SkyDiffPlanFixture.returned)
        ),
        // 消えた写真は、未処理・ほかの版・印ありでも、判定せずに取り除く
        row("消えた未処理・ほかの版・印あり", library: [3], existing: [], records: [
            SkyFixture.record(1, .pending(.iCloudOnly)),
            SkyFixture.record(2, SkyFixture.judged(.sky, version: SkyFixture.olderVersion)),
            SkyFixture.record(4, SkyFixture.judged(.hold), needsRejudge: true),
        ], judge: [3], remove: [1, 2, 4]),
        // 範囲の外にあるだけの写真（今もある）は、取り除かず、未処理でも判定しない（除外が残る・9.8）
        row(
            "範囲の外にあるだけの写真（スクリーンショットなど）",
            library: [2], existing: [1, 3, 4], records: [
                SkyFixture.record(1, SkyFixture.judged(.sky), membership: .excluded),
                SkyFixture.record(3, .pending(.loadFailed)),
                SkyFixture.record(4, SkyFixture.judged(.sky), membership: .added(automatically: true)),
            ],
            judge: [2]
        ),
        // 範囲にある写真は、今ある写真に入れ忘れても取り除かない（判定は規則どおり）
        row("範囲にあって、今ある写真に渡し忘れた写真", library: [2, 1], existing: [], records: [
            SkyFixture.record(1, .pending(.loadFailed)),
            SkyFixture.record(2, SkyFixture.judged(.sky)),
        ], judge: [1]),
        // 今ある写真にあって記録の無い写真（範囲の外）は、判定も取り除きもしない
        row(
            "今ある写真にあって、記録の無い写真",
            library: [2], existing: [1, 3], records: [SkyFixture.record(3, SkyFixture.judged(.sky))],
            judge: [2]
        ),
        // 全部の種類を混ぜても、ライブラリの並びのまま判定し、消えた写真（除外の 5 のほか）だけを取り除く
        row("混ぜた並び", library: [9, 2, 6, 4, 1, 7, 3], existing: [1, 3, 4, 6, 7, 8, 9], records: [
            SkyFixture.record(1, SkyFixture.judged(.sky)),
            SkyFixture.record(3, .pending(.iCloudOnly)),
            SkyFixture.record(4, SkyFixture.judged(.hold), needsRejudge: true),
            SkyFixture.record(5, SkyFixture.judged(.sky), membership: .excluded),
            SkyFixture.record(6, SkyFixture.judged(.nonSky)),
            SkyFixture.record(7, SkyFixture.judged(.sky, version: SkyFixture.olderVersion)),
            SkyFixture.record(8, .pending(.interrupted)),
            SkyFixture.record(9, SkyFixture.judged(.sky), membership: .excluded, needsRejudge: true),
            SkyFixture.record(10, SkyFixture.judged(.sky), membership: .added(automatically: true)),
        ], judge: [9, 2, 4, 3], remove: [10]),
        // 範囲も今ある写真も空なら、除外のほかの記録を全部取り除く（読めなかったときに空を渡さないのは呼ぶ側・タスク 20.1）
        row("全部消えた（範囲も今ある写真も空）", library: [], existing: [], records: [
            SkyFixture.record(1, SkyFixture.judged(.sky), membership: .excluded),
            SkyFixture.record(2, .pending(.interrupted)),
            SkyFixture.record(3, SkyFixture.judged(.sky), membership: .added(automatically: true)),
        ], judge: [], remove: [2, 3]),
        // 記録が空なら、範囲の写真を全部、ライブラリの並びのまま判定する
        row("記録が空", library: [3, 1, 2], existing: [], records: [], judge: [3, 1, 2]),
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

    // MARK: - ほかの版で判定した写真があるか（タスク15.5・10.7）

    /// スキャンの範囲に、今と違う版で判定した写真が 1 枚以上あるときだけ true
    /// （新しい写真・未処理・判定し直しの印・ライブラリに無い写真の古い記録では true にならない）
    func testHasOtherVersionHolds() {
        SkyRuleTable.assertHolds(SkyOtherVersionTable.rows, SkyOtherVersionTable.rule)
    }

    // MARK: - 判定の結果を記録に合わせる（タスク 10.3・R6）

    /// アルバムとの関係と確認の選択を変えず、判定済みの写真に未処理が来たら前の判定を残す
    func testMergeJudgementHolds() {
        SkyRuleTable.assertHolds(SkyMergeJudgementTable.rows, SkyMergeJudgementTable.rule)
    }

    // MARK: - 確認の一覧（タスク 10.4・R1）

    /// 関係なしで判定が空か保留の写真だけが、記録のまま並びどおりに出る（除外・追加済み・非該当・未処理は出ない）
    func testReviewListHolds() {
        SkyRuleTable.assertHolds(SkyReviewListTable.rows, SkyReviewListTable.rule)
    }

    // MARK: - 除外の取り消し（タスク 10.4・R10）

    /// 除外だけが関係なし・未決に戻り（非該当は保留になる・タスク15.5）、ほかの記録は何も変わらない
    func testRestoreHolds() {
        SkyRuleTable.assertHolds(SkyRestoreTable.rows, SkyRestoreTable.rule)
    }

    // MARK: - 追加する写真（タスク 10.5・R7 の前半）

    /// 関係なしの写真のうち、外していない空と採った保留だけが記録の並びのまま加わり、外した空だけが除外の側に入る
    func testApplyPlanHolds() {
        SkyRuleTable.assertHolds(SkyApplyPlanTable.rows, SkyApplyPlanTable.rule)
    }

    // MARK: - 追加の結果を記録へ写す（タスク 10.6・R7 の後半）

    /// 計画の加える写真のうち届いた写真だけが手の追加済みに、除外の写真は届き方によらず除外になり、
    /// 変わるのは関係と時刻だけ（届かなかった写真・計画の外の写真・記録の無い写真は書かない）
    func testApplyResultHolds() {
        SkyRuleTable.assertHolds(SkyApplyResultTable.rows, SkyApplyResultTable.rule)
    }

    // MARK: - アルバムの中身と照らし合わせる（タスク 10.7・10.8・R2〜R4）

    /// アルバムを読めない・見つからないときは、追加済みと今もある写真によらず、除外にする写真も消えた写真も返さない。
    /// 読めたときは、追加済みのうちライブラリに残ってアルバムに無い写真だけが除外に、ライブラリにもアルバムにも無い写真だけが
    /// 消えた写真になり、追加済みでない写真とアルバムの名前は結果を変えない
    func testReconcileHolds() {
        SkyRuleTable.assertHolds(SkyReconcileTable.rows, SkyReconcileTable.rule)
    }

    // MARK: - 作り直した後に確認待ちへ戻す（タスク 10.9・R11）

    /// 追加済み（手も自動も・判定によらず）のうちライブラリに残る写真だけが、関係なし・未決・渡した時刻になり、
    /// 非該当だけが保留になり（タスク15.5）、ほかの判定・版・印は変わらない
    /// （除外・関係なし・ライブラリから消えた写真・記録の無い写真は書かない）
    func testAfterRecreateHolds() {
        SkyRuleTable.assertHolds(SkyAfterRecreateTable.rows, SkyAfterRecreateTable.rule)
    }

    // MARK: - 自動で加える写真（タスク 21.1・21.2・R9）

    /// 関係なしで外していない、今の版で判定し直しの印の無い高信頼度の空だけが、渡された並びのまま重ならずに出る
    /// （保留・高信頼度に届かない空・非該当・未処理・除外・追加済みは出ない）
    func testAutoAddPlanPickHolds() {
        SkyRuleTable.assertHolds(SkyAutoAddPickTable.rows, SkyAutoAddFixture.rule)
    }

    /// 差分スキャンでない・本機能か自動追加が OFF・設定がトグルを出さない形・アルバムを読めない／見つからないときは、
    /// 何も出ない（アルバムの今の中身は見ない）
    func testAutoAddPlanGateHolds() {
        SkyRuleTable.assertHolds(SkyAutoAddGateTable.rows, SkyAutoAddFixture.rule)
    }

    // MARK: - 差分で判定する写真（タスク 19.2・R8）

    /// ライブラリにある、記録なし・未処理・今の版で印ありか窓の外で更新された写真だけが、並びのまま判定に入り、
    /// 窓の外で更新された今の版の写真にだけ印が立ち、消えて今は無い記録のある写真だけが取り除かれ、
    /// アルバムの変更があるときだけ中身を比べる（窓の中の更新・ほかの版・範囲の外の写真は判定しない）
    func testDiffPlanHolds() {
        SkyRuleTable.assertHolds(SkyDiffPlanTable.rows, SkyDiffPlanFixture.rule)
    }

    // MARK: - 履歴が使えないときの全件の突き合わせ（タスク 19.3・6.5・10.12）

    /// ライブラリにある、記録なし・未処理・今の版で印ありの写真だけが並びのまま判定に入り（scanTargets と同じ）、
    /// 印を立てる記録は無く、記録のうち今ある写真にも範囲にも無い写真だけが（除外にされずに）取り除かれ、
    /// アルバムの中身はいつも比べる（今の版で印なし・ほかの版・範囲の外にあるだけの写真は判定も取り除きもしない）
    func testFullResyncPlanHolds() {
        SkyRuleTable.assertHolds(SkyFullResyncPlanTable.rows, SkyFullResyncPlanTable.rule)
    }
}
