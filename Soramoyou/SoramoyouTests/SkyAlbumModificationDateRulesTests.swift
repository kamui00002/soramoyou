//
//  SkyAlbumModificationDateRulesTests.swift ⭐️
//  SoramoyouTests
//
//  判定し直しを写真の編集日時で絞る規則の表と陽性対照（Kiro sky-photo-auto-album タスク21.5・R6・R8・要件 10.9）
//
//  - 前からある表（SkyDiffPlanTable・SkyMergeJudgementTable）には行を足さず、日時の行だけをこのファイルに置く
//    （足すと、前からある陽性対照の「期待の破れ」が変わるため）
//  - 陽性対照は、本物の規則に渡す入力か、返った結果を 1 か所だけ変えた作り
//

import Foundation
@testable import Soramoyou
import XCTest

// MARK: - 見本

private enum Sample {
    /// 判定したときの編集日時（端数あり）
    static let judgedAt = SkyFixture.date(10.123)
    static let later = SkyFixture.date(20.5)
    static let earlier = SkyFixture.date(5.25)
    /// 規則に渡す、記録を書き換える時刻
    static let now = SkyFixture.date(100)

    /// 判定済みの空の記録
    static func record(
        _ number: Int, date: Date?, version: SkyClassifierVersion = SkyFixture.currentVersion, needsRejudge: Bool = false
    ) -> SkyPhotoRecord {
        var record = SkyFixture.record(number, SkyFixture.judged(.sky, version: version), needsRejudge: needsRejudge)
        record.judgedModificationDate = date
        return record
    }

    /// 判定し直しの印を立てた記録（変わるのは印と時刻だけ＝判定したときの編集日時は残る）
    static func marked(_ record: SkyPhotoRecord) -> SkyPhotoRecord {
        var marked = record
        marked.needsRejudge = true
        marked.updatedAt = now
        return marked
    }

    /// 窓の外で updated・窓の中で inside が更新された差分
    static func changes(updated: Set<Int>, inside: Set<Int> = []) -> SkyLibraryChanges {
        SkyLibraryChanges(
            inserted: [], updated: Set(updated.map { SkyFixture.photo($0) }), deleted: [], changedAlbums: [],
            updatedInsideSelfWrites: Set(inside.map { SkyFixture.photo($0) }), latestToken: SkyChangeToken(archived: Data([1]))
        )
    }
}

// MARK: - 差分の表

private struct PlanInput {
    var changes: SkyLibraryChanges
    var dates: [SkyPhotoID: Date]
    var records: SkyRecordIndex
}

private enum PlanTable {
    typealias Row = SkyRuleRow<PlanInput, SkyDiffPlan>

    /// 写真 1 の記録と、今の編集日時の 1 行。記録の無い写真 9 をいつも混ぜる（空の計画を返す作りでも赤になるように）
    private static func row(
        _ label: String, record: SkyPhotoRecord, current: Date?, updated: Set<Int> = [1], inside: Set<Int> = [],
        judges: Bool, marks: [SkyPhotoRecord]
    ) -> Row {
        var dates: [SkyPhotoID: Date] = [:]
        dates[SkyFixture.photo(1)] = current
        return Row(
            label: label,
            input: PlanInput(
                changes: Sample.changes(updated: updated, inside: inside), dates: dates, records: SkyFixture.index([record])
            ),
            expected: SkyDiffPlan(
                toJudge: (judges ? [9, 1] : [9]).map { SkyFixture.photo($0) }, toMark: marks, toRemove: [], shouldReconcile: false
            )
        )
    }

    private static let dated = Sample.record(1, date: Sample.judgedAt)
    private static let undated = Sample.record(1, date: nil)
    private static let older = Sample.record(1, date: Sample.judgedAt, version: SkyFixture.olderVersion)
    private static let waiting = Sample.record(1, date: Sample.judgedAt, needsRejudge: true)
    private static let pending = SkyFixture.record(1, .pending(.loadFailed))
    /// 消えたと分かった時刻のある除外（また取れたので、時刻を外す）
    private static let returned: (before: SkyPhotoRecord, after: SkyPhotoRecord) = {
        var before = SkyFixture.record(
            1, SkyFixture.judged(.sky), membership: .excluded, deletionNoticedAt: SkyFixture.date(50)
        )
        before.judgedModificationDate = Sample.judgedAt
        var after = before
        after.deletionNoticedAt = nil
        after.updatedAt = Sample.now
        return (before, after)
    }()

    static let rows: [Row] = [
        row("同じ日時", record: dated, current: Sample.judgedAt, judges: false, marks: []),
        row("新しい日時", record: dated, current: Sample.later, judges: true, marks: [Sample.marked(dated)]),
        // 新しいかでなく、違うかで見る（元に戻す操作などで、前の日時に戻る場合に備える）
        row("古い日時", record: dated, current: Sample.earlier, judges: true, marks: [Sample.marked(dated)]),
        row("前の日時なし", record: undated, current: Sample.judgedAt, judges: true, marks: [Sample.marked(undated)]),
        row("今の日時が結果に無い", record: dated, current: nil, judges: true, marks: [Sample.marked(dated)]),
        row("前も今も日時なし", record: undated, current: nil, judges: true, marks: [Sample.marked(undated)]),
        // ここから下は、日時で変わらない写真
        row("更新が出ていない", record: dated, current: Sample.later, updated: [], judges: false, marks: []),
        row("窓の中の更新だけ", record: dated, current: Sample.later, updated: [], inside: [1], judges: false, marks: []),
        row("ほかの版", record: older, current: Sample.later, judges: false, marks: []),
        row("印の残る写真の同じ日時", record: waiting, current: Sample.judgedAt, judges: true, marks: []),
        row("未処理", record: pending, current: Sample.judgedAt, judges: true, marks: []),
        // 判定はしないが、消えたと分かった時刻は外す
        row(
            "また取れた除外の同じ日時", record: returned.before, current: Sample.judgedAt, judges: false, marks: [returned.after]
        ),
    ]

    static func rule(_ input: PlanInput) -> SkyDiffPlan {
        SkyAlbumRules.diffPlan(
            input.changes, library: [SkyFixture.photo(9), SkyFixture.photo(1)], existing: [SkyFixture.photo(1)],
            modificationDates: input.dates, records: input.records, version: SkyFixture.currentVersion, at: Sample.now
        )
    }
}

// MARK: - 判定の結果を合わせる表

private struct MergeInput {
    let outcome: SkyJudgeOutcome
    let date: Date?
    let records: SkyRecordIndex
}

private enum MergeTable {
    typealias Row = SkyRuleRow<MergeInput, SkyPhotoRecord>

    private static let judged = SkyFixture.judged(.hold)
    private static let failed = SkyJudgeOutcome.pending(.loadFailed)

    private static func row(
        _ label: String, before: SkyPhotoRecord?, _ outcome: SkyJudgeOutcome, date: Date?, expected: SkyPhotoRecord
    ) -> Row {
        Row(
            label: label, input: MergeInput(outcome: outcome, date: date, records: SkyFixture.index(before.map { [$0] } ?? [])),
            expected: expected
        )
    }

    /// 合わせた後の記録
    private static func merged(_ outcome: SkyJudgeOutcome, date: Date?) -> SkyPhotoRecord {
        var record = SkyFixture.record(1, outcome, updatedAt: Sample.now)
        record.judgedModificationDate = date
        return record
    }

    static let rows: [Row] = [
        row("記録なしから判定済み", before: nil, judged, date: Sample.judgedAt, expected: merged(judged, date: Sample.judgedAt)),
        row("記録なしから未処理", before: nil, failed, date: Sample.judgedAt, expected: merged(failed, date: nil)),
        row(
            "判定済みから判定済み", before: Sample.record(1, date: Sample.judgedAt), judged, date: Sample.later,
            expected: merged(judged, date: Sample.later)
        ),
        // 日時の無い画像で判定した：前の日時を残さない
        row(
            "判定済みから日時なしの判定済み", before: Sample.record(1, date: Sample.judgedAt), judged, date: nil,
            expected: merged(judged, date: nil)
        ),
        // 判定し直せなかった：前の判定と、前の日時を残す
        row(
            "判定済みから未処理", before: Sample.record(1, date: Sample.judgedAt, needsRejudge: true), failed, date: nil,
            expected: Sample.record(1, date: Sample.judgedAt, needsRejudge: true)
        ),
        row(
            "未処理から判定済み", before: SkyFixture.record(1, .pending(.iCloudOnly)), judged, date: Sample.judgedAt,
            expected: merged(judged, date: Sample.judgedAt)
        ),
        row(
            "未処理から未処理", before: SkyFixture.record(1, .pending(.iCloudOnly)), failed, date: Sample.judgedAt,
            expected: merged(failed, date: nil)
        ),
    ]

    static func rule(_ input: MergeInput) -> SkyPhotoRecord {
        SkyAlbumRules.mergeJudgement(
            input.outcome, modificationDate: input.date, for: SkyFixture.photo(1), in: input.records, at: Sample.now
        )
    }
}

// MARK: - テスト

final class SkyAlbumModificationDateRulesTests: XCTestCase {
    private static func broken(_ labels: String...) -> [String] {
        labels.map { "\($0)：期待と違う" }
    }

    // MARK: 差分で判定し直す写真（R8）

    func testDiffPlanComparesModificationDates() {
        SkyRuleTable.assertHolds(PlanTable.rows, PlanTable.rule)
    }

    /// 陽性対照（タスクの指定）：日時を見ない作り（直す前と同じく、更新が出たら必ず判定し直す）
    func testDiffPlanPositiveControlDatesIgnoredFails() {
        let problems = SkyRuleTable.problems(PlanTable.rows) { input in
            var changed = input
            changed.dates = [:]
            return PlanTable.rule(changed)
        }
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.broken("同じ日時", "また取れた除外の同じ日時"),
            "日時を見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（タスクの指定）：更新が出ても判定し直さない作り
    func testDiffPlanPositiveControlUpdatesIgnoredFails() {
        let problems = SkyRuleTable.problems(PlanTable.rows) { input in
            var changed = input
            changed.changes = Sample.changes(updated: [])
            return PlanTable.rule(changed)
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("新しい日時", "古い日時", "前の日時なし", "今の日時が結果に無い", "前も今も日時なし"),
            "更新が出ても判定し直さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（タスクの指定）：日時の無い写真を「同じ」と扱う作り
    func testDiffPlanPositiveControlMissingDateAsSameFails() {
        let problems = SkyRuleTable.problems(PlanTable.rows) { input in
            var changed = input
            let comparable = input.records.values.allSatisfy { $0.judgedModificationDate != nil && input.dates[$0.id] != nil }
            // 比べられない写真の更新を、無かったことにする（＝同じと扱う）
            if !comparable {
                changed.changes = Sample.changes(updated: [])
            }
            return PlanTable.rule(changed)
        }
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.broken("前の日時なし", "今の日時が結果に無い", "前も今も日時なし"),
            "日時なしを同じと扱う作りでは確かめが失敗するはず"
        )
    }

    // MARK: 編集日時を読む写真（R8）

    /// 日時で結果が変わる写真だけを読む
    func testModificationDateTargetsAreOnlyPhotosDecidedByDate() {
        let records = SkyFixture.index([
            Sample.record(1, date: Sample.judgedAt),
            Sample.record(2, date: nil),
            Sample.record(3, date: Sample.judgedAt, needsRejudge: true),
            Sample.record(4, date: Sample.judgedAt, version: SkyFixture.olderVersion),
            SkyFixture.record(5, .pending(.loadFailed)),
            Sample.record(7, date: Sample.judgedAt),
            Sample.record(8, date: Sample.judgedAt),
            Sample.record(9, date: Sample.judgedAt),
        ])
        // 6 は記録なし・7 は範囲に無い・8 は窓の中だけ・9 は更新なし
        let library = [9, 8, 6, 5, 4, 3, 2, 1].map { SkyFixture.photo($0) }
        let targets = SkyAlbumRules.modificationDateTargets(
            Sample.changes(updated: [1, 2, 3, 4, 5, 6, 7], inside: [8]), library: library, records: records,
            version: SkyFixture.currentVersion
        )
        XCTAssertEqual(targets, [SkyFixture.photo(1), SkyFixture.photo(2)])
    }

    // MARK: 判定の結果を合わせる（R6）

    func testMergeJudgementKeepsModificationDateOfJudgedImage() {
        SkyRuleTable.assertHolds(MergeTable.rows, MergeTable.rule)
    }

    /// 陽性対照（タスクの指定）：判定しても日時を書かない作り（前の日時のまま）
    func testMergeJudgementPositiveControlDateNotWrittenFails() {
        let problems = SkyRuleTable.problems(MergeTable.rows) { input in
            var record = MergeTable.rule(input)
            record.judgedModificationDate = input.records[SkyFixture.photo(1)]?.judgedModificationDate
            return record
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("記録なしから判定済み", "判定済みから判定済み", "判定済みから日時なしの判定済み", "未処理から判定済み"),
            "判定しても日時を書かない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（タスクの指定）：未処理が来たら日時を消す作り
    func testMergeJudgementPositiveControlDateDroppedByPendingFails() {
        let problems = SkyRuleTable.problems(MergeTable.rows) { input in
            var record = MergeTable.rule(input)
            if case .pending = input.outcome {
                record.judgedModificationDate = nil
            }
            return record
        }
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.broken("判定済みから未処理"), "未処理で日時を消す作りでは確かめが失敗するはず"
        )
    }
}
