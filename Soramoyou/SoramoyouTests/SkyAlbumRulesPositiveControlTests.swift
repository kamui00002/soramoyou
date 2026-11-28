//
//  SkyAlbumRulesPositiveControlTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの規則の陽性対照（Kiro sky-photo-auto-album タスク 10.2 から・要件 16.11）
//
//  - 規則を 1 か所だけ破った作りを、本物と同じ表（SkyAlbumRulesTests の表）に流す
//  - 見つけた破れが、壊した所の行の分とぴったり同じで、本物の確かめ（破れが空）が XCTExpectFailure の中で赤になることを見る
//    （SkyRuleTable.assertFlawCaught）。期待の破れは、流す前に表の行から手で決めた
//  - 壊した作りはこのファイルの中だけに置く（出荷版に切り替えの旗を置かない）
//

import Foundation
@testable import Soramoyou
import XCTest

final class SkyAlbumRulesPositiveControlTests: XCTestCase {
    // MARK: - 道具

    /// 壊した行の破れを、表の順に並べる（SkyRuleTable.problems の文の形）
    private static func broken(_ labels: String...) -> [String] {
        labels.map { "\($0)：期待と違う" }
    }

    // MARK: - スキャンの対象（タスク 10.2・R5 の前半）

    /// スキャンの対象の表を、壊した作りに流した破れ
    private func scanTargetsProblems(_ flawed: (SkyScanTargetsInput) -> [SkyPhotoID]) -> [String] {
        SkyRuleTable.problems(SkyScanTargetsTable.rows, flawed)
    }

    /// 本物と同じ絞り方で、1 か所だけ差し替えた作りを組む（何も渡さなければ本物と同じ決め方）
    /// - Parameters:
    ///   - unrecorded: 記録に無い写真を出すか
    ///   - pending: 未処理の写真を出すか
    ///   - judged: 判定済みの写真を出すか（記録の版・判定し直しの印から決める。nil なら本物と同じ決め方）
    private static func filtered(
        _ input: SkyScanTargetsInput,
        unrecorded: Bool = true,
        pending: Bool = true,
        judged: ((SkyClassifierVersion, Bool) -> Bool)? = nil
    ) -> [SkyPhotoID] {
        input.library.filter { id in
            guard let record = input.records[id] else {
                return unrecorded
            }
            switch record.outcome {
            case .pending:
                return pending
            case let .judged(_, version):
                if let judged {
                    return judged(version, record.needsRejudge)
                }
                return version == input.version && record.needsRejudge
            }
        }
    }

    /// 陽性対照（タスクの指定）：今の版で判定済みの写真を、印が無くても出す作りでは赤になる
    func testScanTargetsPositiveControlSameVersionJudgedIncludedFails() {
        let problems = scanTargetsProblems { input in
            Self.filtered(input, judged: { version, _ in version == input.version })
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("同じ版・印なし", "アルバムとの関係", "混ぜた並び"),
            "今の版で判定済みの写真も出す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：ほかの版で判定した写真を出す作りでは赤になる
    func testScanTargetsPositiveControlOtherVersionIncludedFails() {
        let problems = scanTargetsProblems { input in
            Self.filtered(input, judged: { version, needsRejudge in version != input.version || needsRejudge })
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                "古い版・印なし", "古い版・印あり", "方式だけ違う版・印あり", "Vision の版だけ違う版・印あり", "混ぜた並び"
            ),
            "ほかの版の写真も出す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：未処理の写真を出さない作りでは赤になる
    func testScanTargetsPositiveControlPendingDroppedFails() {
        let problems = scanTargetsProblems { input in
            Self.filtered(input, pending: false)
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("未処理（4 つの理由）", "アルバムとの関係", "混ぜた並び"),
            "未処理の写真を出さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：判定し直しの印を見ない作り（判定済みは全部出さない）では赤になる
    func testScanTargetsPositiveControlRejudgeMarkIgnoredFails() {
        let problems = scanTargetsProblems { input in
            Self.filtered(input, judged: { _, _ in false })
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("同じ版・印あり", "アルバムとの関係", "混ぜた並び"),
            "判定し直しの印を見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：記録に無い写真を出さない作りでは赤になる
    func testScanTargetsPositiveControlUnrecordedDroppedFails() {
        let problems = scanTargetsProblems { input in
            Self.filtered(input, unrecorded: false)
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("記録なし", "ライブラリに無い記録", "混ぜた並び"),
            "記録に無い写真を出さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：ライブラリの並び（新しい順）を保たず、識別子の順に並べ替える作りでは赤になる
    func testScanTargetsPositiveControlOrderBrokenFails() {
        let problems = scanTargetsProblems { input in
            SkyScanTargetsTable.rule(input).sorted { $0.rawValue < $1.rawValue }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("記録なし", "未処理（4 つの理由）", "同じ版・印あり", "アルバムとの関係", "混ぜた並び"),
            "識別子の順に並べ替える作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：版のうち規則の版だけを比べる作りでは赤になる
    func testScanTargetsPositiveControlRulesVersionOnlyComparedFails() {
        let problems = scanTargetsProblems { input in
            Self.filtered(input, judged: { version, needsRejudge in
                version.rulesVersion == input.version.rulesVersion && needsRejudge
            })
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("方式だけ違う版・印あり", "Vision の版だけ違う版・印あり"),
            "規則の版だけを比べる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：ライブラリに無い記録からも、未処理と印の付いた写真を足す作りでは赤になる
    func testScanTargetsPositiveControlRecordsOutsideLibraryAddedFails() {
        let problems = scanTargetsProblems { input in
            let inLibrary = Set(input.library)
            let extra = input.records.values
                .filter { record in
                    guard !inLibrary.contains(record.id) else {
                        return false
                    }
                    switch record.outcome {
                    case .pending:
                        return true
                    case let .judged(_, version):
                        return version == input.version && record.needsRejudge
                    }
                }
                .map(\.id)
                .sorted { $0.rawValue < $1.rawValue }
            return SkyScanTargetsTable.rule(input) + extra
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("ライブラリに無い記録", "空のライブラリ"),
            "ライブラリに無い記録の写真も足す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（利用者の決定の裏）：判定し直しの印があれば、ほかの版でも出す作りでは赤になる
    func testScanTargetsPositiveControlMarkOverridesOtherVersionFails() {
        let problems = scanTargetsProblems { input in
            Self.filtered(input, judged: { _, needsRejudge in needsRejudge })
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("古い版・印あり", "方式だけ違う版・印あり", "Vision の版だけ違う版・印あり", "混ぜた並び"),
            "印があればほかの版でも出す作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 再スキャンの対象（タスク 10.3・R5 の後半）

    /// 再スキャンの対象の表を、壊した作りに流した破れ
    private func rescanTargetsProblems(_ flawed: (SkyScanTargetsInput) -> [SkyPhotoID]) -> [String] {
        SkyRuleTable.problems(SkyRescanTargetsTable.rows, flawed)
    }

    /// 再スキャンの対象の本物と同じ絞り方で、1 か所だけ差し替えた作りを組む（何も渡さなければ本物と同じ決め方）
    /// - Parameters:
    ///   - unrecorded: 記録に無い写真を出すか
    ///   - pending: 未処理の写真を出すか
    ///   - judged: 判定済みの写真を出すか（記録の版・判定し直しの印から決める。nil なら本物と同じ決め方）
    ///   - albumMembers: 除外・追加済みの写真を出すか（false なら、関係のある写真を全部落とす）
    private static func rescanFiltered(
        _ input: SkyScanTargetsInput,
        unrecorded: Bool = true,
        pending: Bool = true,
        judged: ((SkyClassifierVersion, Bool) -> Bool)? = nil,
        albumMembers: Bool = true
    ) -> [SkyPhotoID] {
        input.library.filter { id in
            guard let record = input.records[id] else {
                return unrecorded
            }
            if !albumMembers, record.membership != .none {
                return false
            }
            switch record.outcome {
            case .pending:
                return pending
            case let .judged(_, version):
                if let judged {
                    return judged(version, record.needsRejudge)
                }
                return version != input.version || record.needsRejudge
            }
        }
    }

    /// 陽性対照（タスクの指定）：古い版を対象から外す作り（スキャンの対象と同じ規則）では赤になる
    func testRescanTargetsPositiveControlOlderVersionDroppedFails() {
        let problems = rescanTargetsProblems(SkyScanTargetsTable.rule)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                "古い版・印なし", "古い版・印あり", "方式だけ違う版・印なし", "Vision の版だけ違う版・印なし",
                "アルバムとの関係", "混ぜた並び"
            ),
            "古い版を対象から外す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：今の版で判定済みの写真を、印が無くても全部出す作り（全部判定し直す）では赤になる
    func testRescanTargetsPositiveControlSameVersionJudgedIncludedFails() {
        let problems = rescanTargetsProblems { input in
            Self.rescanFiltered(input, judged: { _, _ in true })
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("同じ版・印なし", "アルバムとの関係", "混ぜた並び"),
            "今の版で判定済みの写真も全部出す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：未処理の写真を出さない作りでは赤になる
    func testRescanTargetsPositiveControlPendingDroppedFails() {
        let problems = rescanTargetsProblems { input in
            Self.rescanFiltered(input, pending: false)
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("未処理（4 つの理由）", "混ぜた並び"),
            "未処理の写真を出さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（利用者の決定の裏）：記録に無い写真を出さない作り（タスクの文どおり古い版と未処理だけ）では赤になる
    func testRescanTargetsPositiveControlUnrecordedDroppedFails() {
        let problems = rescanTargetsProblems { input in
            Self.rescanFiltered(input, unrecorded: false)
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("記録なし", "ライブラリに無い記録", "混ぜた並び"),
            "記録に無い写真を出さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：判定し直しの印を見ない作り（今の版は印があっても出さない）では赤になる
    func testRescanTargetsPositiveControlRejudgeMarkIgnoredFails() {
        let problems = rescanTargetsProblems { input in
            Self.rescanFiltered(input, judged: { version, _ in version != input.version })
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("同じ版・印あり", "アルバムとの関係", "混ぜた並び"),
            "判定し直しの印を見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：ライブラリの並び（新しい順）を保たず、識別子の順に並べ替える作りでは赤になる
    func testRescanTargetsPositiveControlOrderBrokenFails() {
        let problems = rescanTargetsProblems { input in
            SkyRescanTargetsTable.rule(input).sorted { $0.rawValue < $1.rawValue }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                "記録なし", "未処理（4 つの理由）", "同じ版・印あり", "古い版・印なし", "古い版・印あり",
                "アルバムとの関係", "混ぜた並び"
            ),
            "識別子の順に並べ替える作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：版のうち規則の版だけを比べる作りでは赤になる
    func testRescanTargetsPositiveControlRulesVersionOnlyComparedFails() {
        let problems = rescanTargetsProblems { input in
            Self.rescanFiltered(input, judged: { version, needsRejudge in
                version.rulesVersion != input.version.rulesVersion || needsRejudge
            })
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("方式だけ違う版・印なし", "Vision の版だけ違う版・印なし"),
            "規則の版だけを比べる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：ライブラリに無い記録からも、対象になる写真を足す作りでは赤になる
    func testRescanTargetsPositiveControlRecordsOutsideLibraryAddedFails() {
        let problems = rescanTargetsProblems { input in
            let inLibrary = Set(input.library)
            let extra = input.records.values
                .filter { record in
                    guard !inLibrary.contains(record.id) else {
                        return false
                    }
                    switch record.outcome {
                    case .pending:
                        return true
                    case let .judged(_, version):
                        return version != input.version || record.needsRejudge
                    }
                }
                .map(\.id)
                .sorted { $0.rawValue < $1.rawValue }
            return SkyRescanTargetsTable.rule(input) + extra
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("ライブラリに無い記録", "空のライブラリ"),
            "ライブラリに無い記録の写真も足す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：除外と追加済みの写真を再スキャンしない作りでは赤になる
    func testRescanTargetsPositiveControlAlbumMembersDroppedFails() {
        let problems = rescanTargetsProblems { input in
            Self.rescanFiltered(input, albumMembers: false)
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("アルバムとの関係"),
            "除外と追加済みの写真を出さない作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 判定の結果を記録に合わせる（タスク 10.3・R6）

    /// 判定の結果を記録に合わせる表を、壊した作りに流した破れ
    private func mergeJudgementProblems(_ flawed: (SkyMergeJudgementInput) -> SkyPhotoRecord) -> [String] {
        SkyRuleTable.problems(SkyMergeJudgementTable.rows, flawed)
    }

    /// 本物の結果を 1 か所だけ書き換えた作りを、判定の結果を記録に合わせる表に流した破れ
    private func mergeJudgementChangedProblems(
        _ change: @escaping (inout SkyPhotoRecord, SkyMergeJudgementInput) -> Void
    ) -> [String] {
        mergeJudgementProblems { input in
            var record = SkyMergeJudgementTable.rule(input)
            change(&record, input)
            return record
        }
    }

    /// 陽性対照（タスクの指定）：判定し直すとアルバムとの関係を「関係なし」に戻す作りでは赤になる
    func testMergeJudgementPositiveControlMembershipResetFails() {
        let problems = mergeJudgementChangedProblems { record, _ in
            record.membership = .none
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                "追加済み（手）・古い版から", "追加済み（自動）・印あり", "除外・古い版から", "印ありの判定から途中で止まった"
            ),
            "アルバムとの関係を戻す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：自動の追加済みを、手の追加済みに均す作りでは赤になる
    func testMergeJudgementPositiveControlAutomaticAddedFlattenedFails() {
        let problems = mergeJudgementChangedProblems { record, _ in
            if case .added = record.membership {
                record.membership = .added(automatically: false)
            }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("追加済み（自動）・印あり", "印ありの判定から途中で止まった"),
            "自動の追加済みを手の追加済みに均す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（利用者の決定の裏）：判定済みの記録に未処理を上書きする作りでは赤になる
    func testMergeJudgementPositiveControlPendingOverwritesJudgedFails() {
        let problems = mergeJudgementProblems { input in
            guard let existing = input.records[input.id],
                  case .judged = existing.outcome,
                  case .pending = input.outcome
            else {
                return SkyMergeJudgementTable.rule(input)
            }
            var record = existing
            record.outcome = input.outcome
            record.updatedAt = input.date
            return record
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("古い版の判定から未処理", "印ありの判定から途中で止まった"),
            "判定済みに未処理を上書きする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：判定できても、判定し直しの印を下ろさない作りでは赤になる
    func testMergeJudgementPositiveControlRejudgeMarkKeptFails() {
        let problems = mergeJudgementChangedProblems { record, input in
            if case .judged = input.outcome, let existing = input.records[input.id] {
                record.needsRejudge = existing.needsRejudge
            }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("追加済み（自動）・印あり"),
            "判定し直しの印を下ろさない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（利用者の決定の裏）：判定し直すと、確認の選択を未決に戻す作りでは赤になる
    func testMergeJudgementPositiveControlReviewChoiceResetFails() {
        let problems = mergeJudgementChangedProblems { record, input in
            if case .judged = input.outcome {
                record.reviewChoice = .undecided
            }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("関係なし・古い版から", "除外・古い版から"),
            "確認の選択を未決に戻す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：前の記録があると、書き換えた時刻を変えない作りでは赤になる
    func testMergeJudgementPositiveControlUpdatedAtKeptFails() {
        let problems = mergeJudgementChangedProblems { record, input in
            if let existing = input.records[input.id] {
                record.updatedAt = existing.updatedAt
            }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                "関係なし・古い版から", "追加済み（手）・古い版から", "追加済み（自動）・印あり", "除外・古い版から",
                "未処理から未処理", "未処理から判定済み"
            ),
            "書き換えた時刻を変えない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：前の記録があると、判定の結果を置き換えない作りでは赤になる
    func testMergeJudgementPositiveControlOutcomeKeptFails() {
        let problems = mergeJudgementChangedProblems { record, input in
            if let existing = input.records[input.id] {
                record.outcome = existing.outcome
            }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                "関係なし・古い版から", "追加済み（手）・古い版から", "追加済み（自動）・印あり", "除外・古い版から",
                "未処理から未処理", "未処理から判定済み"
            ),
            "判定の結果を置き換えない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：写真の識別子を見ず、記録の一覧にある記録を使う作りでは赤になる
    func testMergeJudgementPositiveControlRecordPickedWithoutIDFails() {
        let problems = mergeJudgementProblems { input in
            let picked = input.records[input.id] ?? input.records.values.first
            let records = picked.map { [input.id: $0] } ?? [:]
            return SkyAlbumRules.mergeJudgement(input.outcome, for: input.id, in: records, at: input.date)
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("ほかの写真の記録だけ"),
            "識別子を見ずに記録を使う作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：記録の無い写真の記録を、判定し直しの印つきで作る作りでは赤になる
    func testMergeJudgementPositiveControlNewRecordMarkedFails() {
        let problems = mergeJudgementChangedProblems { record, input in
            if input.records[input.id] == nil {
                record.needsRejudge = true
            }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("記録なし・判定済み", "記録なし・未処理", "ほかの写真の記録だけ"),
            "記録の無い写真に印を付ける作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：判定の結果の高信頼度を落とす作りでは赤になる
    func testMergeJudgementPositiveControlHighConfidenceDroppedFails() {
        let problems = mergeJudgementChangedProblems { record, _ in
            if case let .judged(classification, version) = record.outcome {
                record.outcome = .judged(SkyClassification(verdict: classification.verdict, isHighConfidence: false), version)
            }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("記録なし・判定済み", "除外・古い版から"),
            "高信頼度を落とす作りでは確かめが失敗するはず"
        )
    }
}
