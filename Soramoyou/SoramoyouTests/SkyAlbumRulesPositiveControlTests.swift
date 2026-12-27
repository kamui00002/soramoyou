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

    // MARK: - ほかの版で判定した写真があるか（タスク15.5・10.7）

    /// ほかの版で判定した写真があるかの表を、壊した作りに流した破れ
    private func otherVersionProblems(_ flawed: (SkyScanTargetsInput) -> Bool) -> [String] {
        SkyRuleTable.problems(SkyOtherVersionTable.rows, flawed)
    }

    /// 1 枚の記録が、今と違う版で判定したものか（記録が無い・未処理は違う。本物の規則と同じ見方）
    private static func isOtherVersion(_ record: SkyPhotoRecord?, _ input: SkyScanTargetsInput) -> Bool {
        guard let record, case let .judged(_, version) = record.outcome else {
            return false
        }
        return version != input.version
    }

    /// 陽性対照（案の罠2）：ライブラリを見ずに記録の全部で決める作りでは赤になる
    /// （消した・非表示にした写真の古い記録で、再スキャンの後も知らせが消えない）
    func testHasOtherVersionPositiveControlAllRecordsCountedFails() {
        let problems = otherVersionProblems { input in
            input.records.values.contains { Self.isOtherVersion($0, input) }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("ライブラリに無い古い版", "空のライブラリ"),
            "記録の全部で決める作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（案の罠1）：再スキャンの対象があるかで決める作りでは赤になる（新しい写真・未処理・印のある写真でも知らせが出る）
    func testHasOtherVersionPositiveControlRescanTargetsUsedFails() {
        let problems = otherVersionProblems { input in
            !SkyRescanTargetsTable.rule(input).isEmpty
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("記録なし", "未処理（4 つの理由）", "同じ版・印あり"),
            "再スキャンの対象があるかで決める作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：版を比べず、判定済みの写真があれば知らせる作りでは赤になる
    func testHasOtherVersionPositiveControlVersionIgnoredFails() {
        let problems = otherVersionProblems { input in
            input.library.contains { id in
                if case .judged? = input.records[id]?.outcome {
                    return true
                }
                return false
            }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("同じ版・印なし", "同じ版・印あり", "ライブラリに無い古い版"),
            "版を比べない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：版のうち規則の版だけを比べる作りでは赤になる（iOS を上げて Vision の版だけ変わったときに気づかない）
    func testHasOtherVersionPositiveControlRulesVersionOnlyComparedFails() {
        let problems = otherVersionProblems { input in
            input.library.contains { id in
                guard case let .judged(_, version)? = input.records[id]?.outcome else {
                    return false
                }
                return version.rulesVersion != input.version.rulesVersion
            }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("方式だけ違う版", "Vision の版だけ違う版"),
            "規則の版だけを比べる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：全部の写真がほかの版のときだけ知らせる作りでは赤になる（新しい版で 1 枚判定すると、知らせが消える）
    func testHasOtherVersionPositiveControlAllPhotosRequiredFails() {
        let problems = otherVersionProblems { input in
            !input.library.isEmpty && input.library.allSatisfy { Self.isOtherVersion(input.records[$0], input) }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("古い版が混ざる", "最後の 1 枚だけ古い版"),
            "全部がほかの版のときだけ知らせる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（10.8 の裏）：除外と追加済みの写真を数えない作りでは赤になる
    func testHasOtherVersionPositiveControlAlbumMembersIgnoredFails() {
        let problems = otherVersionProblems { input in
            input.library.contains { id in
                input.records[id]?.membership == SkyAlbumMembership.none && Self.isOtherVersion(input.records[id], input)
            }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("除外の古い版", "追加済みの古い版"),
            "除外と追加済みの写真を数えない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：非該当の写真を数えない作りでは赤になる（新しい版で空になりうる写真に気づかない）
    func testHasOtherVersionPositiveControlNonSkyIgnoredFails() {
        let problems = otherVersionProblems { input in
            input.library.contains { id in
                guard case let .judged(classification, _)? = input.records[id]?.outcome, classification.verdict != .nonSky else {
                    return false
                }
                return Self.isOtherVersion(input.records[id], input)
            }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("古い版の非該当"),
            "非該当の写真を数えない作りでは確かめが失敗するはず"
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
            return SkyAlbumRules.mergeJudgement(
                input.outcome, modificationDate: nil, for: input.id, in: records, at: input.date
            )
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

    // MARK: - 確認の一覧（タスク 10.4・R1）

    /// 確認の一覧の置き場（壊した作りを組む道具）
    private enum ReviewPlace {
        case sky, hold
    }

    /// 確認の一覧の表を、壊した作りに流した破れ
    private func reviewListProblems(_ flawed: ([SkyPhotoRecord]) -> SkyReviewListOutput) -> [String] {
        SkyRuleTable.problems(SkyReviewListTable.rows, flawed)
    }

    /// 記録ごとに置き場を決め、記録の並びのまま分ける（置き場が nil の記録は出さない）
    private static func split(
        _ records: [SkyPhotoRecord],
        _ place: (SkyPhotoRecord) -> ReviewPlace?
    ) -> SkyReviewListOutput {
        SkyReviewListOutput(
            sky: records.filter { place($0) == .sky },
            hold: records.filter { place($0) == .hold }
        )
    }

    /// 判定の区分だけで置き場を決める（アルバムとの関係は見ない。非該当と未処理は出さない）
    private static func verdictPlace(_ record: SkyPhotoRecord) -> ReviewPlace? {
        guard case let .judged(classification, _) = record.outcome else {
            return nil
        }
        switch classification.verdict {
        case .sky:
            return .sky
        case .hold:
            return .hold
        case .nonSky:
            return nil
        }
    }

    /// 本物と同じ置き場（関係なしで、判定が空か保留）
    private static func realPlace(_ record: SkyPhotoRecord) -> ReviewPlace? {
        record.membership == .none ? verdictPlace(record) : nil
    }

    /// 一覧の記録を 1 か所だけ書き換える
    private static func mapped(
        _ output: SkyReviewListOutput,
        _ change: (inout SkyPhotoRecord) -> Void
    ) -> SkyReviewListOutput {
        // change は逃がさない引数なので、変数に入れる閉包でなく、その場の繰り返しで書き換える
        var sky = output.sky
        var hold = output.hold
        for index in sky.indices {
            change(&sky[index])
        }
        for index in hold.indices {
            change(&hold[index])
        }
        return SkyReviewListOutput(sky: sky, hold: hold)
    }

    /// 陽性対照（タスクの指定・R1）：除外の写真も一覧に残す作りでは赤になる
    func testReviewListPositiveControlExcludedKeptFails() {
        let problems = reviewListProblems { records in
            Self.split(records) { record in
                if case .added = record.membership {
                    return nil
                }
                return Self.verdictPlace(record)
            }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("除外", "混ぜた並び"),
            "除外を一覧に残す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（利用者の決定の裏）：追加済みの写真も一覧に出す作りでは赤になる
    func testReviewListPositiveControlAddedShownFails() {
        let problems = reviewListProblems { records in
            Self.split(records) { record in
                record.membership == .excluded ? nil : Self.verdictPlace(record)
            }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("追加済み", "混ぜた並び"),
            "追加済みも一覧に出す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（D4 の裏）：非該当を保留の一覧に入れる作りでは赤になる
    func testReviewListPositiveControlNonSkyShownAsHoldFails() {
        let problems = reviewListProblems { records in
            Self.split(records) { record in
                if record.membership == .none, case let .judged(classification, _) = record.outcome,
                   classification.verdict == .nonSky
                {
                    return .hold
                }
                return Self.realPlace(record)
            }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("非該当", "混ぜた並び"),
            "非該当を保留に入れる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：未処理を保留の一覧に入れる作りでは赤になる
    func testReviewListPositiveControlPendingShownAsHoldFails() {
        let problems = reviewListProblems { records in
            Self.split(records) { record in
                if record.membership == .none, case .pending = record.outcome {
                    return .hold
                }
                return Self.realPlace(record)
            }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("未処理（4 つの理由）", "混ぜた並び"),
            "未処理を保留に入れる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：外した選択の写真を一覧から落とす作り（確定の前に取り消せない）では赤になる
    func testReviewListPositiveControlDroppedHiddenFails() {
        let problems = reviewListProblems { records in
            Self.split(records) { record in
                record.reviewChoice == .dropped ? nil : Self.realPlace(record)
            }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("確認の選択", "混ぜた並び"),
            "外した写真を落とす作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：採った保留だけを出す作り（追加する写真の決め方と取り違える）では赤になる
    func testReviewListPositiveControlOnlyAdoptedHoldShownFails() {
        let problems = reviewListProblems { records in
            Self.split(records) { record in
                let place = Self.realPlace(record)
                return place == .hold && record.reviewChoice != .adopted ? nil : place
            }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                "空と保留", "非該当", "未処理（4 つの理由）", "除外", "追加済み", "確認の選択", "古い版・印あり", "混ぜた並び"
            ),
            "採った保留だけを出す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：記録の並びを保たず、識別子の順に並べ替える作りでは赤になる
    func testReviewListPositiveControlOrderBrokenFails() {
        let problems = reviewListProblems { records in
            let real = SkyReviewListTable.rule(records)
            return SkyReviewListOutput(
                sky: real.sky.sorted { $0.id.rawValue < $1.id.rawValue },
                hold: real.hold.sorted { $0.id.rawValue < $1.id.rawValue }
            )
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("空と保留", "確認の選択", "古い版・印あり", "混ぜた並び"),
            "識別子の順に並べ替える作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：空と保留の一覧を取り違える作りでは赤になる
    func testReviewListPositiveControlSkyAndHoldSwappedFails() {
        let problems = reviewListProblems { records in
            let real = SkyReviewListTable.rule(records)
            return SkyReviewListOutput(sky: real.hold, hold: real.sky)
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                "空と保留", "非該当", "未処理（4 つの理由）", "除外", "追加済み", "確認の選択", "古い版・印あり", "混ぜた並び"
            ),
            "空と保留を取り違える作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：判定し直しの印が付いた写真を一覧に出さない作りでは赤になる
    func testReviewListPositiveControlMarkedHiddenFails() {
        let problems = reviewListProblems { records in
            Self.split(records) { record in
                record.needsRejudge ? nil : Self.realPlace(record)
            }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("古い版・印あり", "混ぜた並び"),
            "印の付いた写真を出さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：古い版で判定した写真を一覧に出さない作りでは赤になる
    func testReviewListPositiveControlOlderVersionHiddenFails() {
        let problems = reviewListProblems { records in
            Self.split(records) { record in
                if case let .judged(_, version) = record.outcome, version != SkyFixture.currentVersion {
                    return nil
                }
                return Self.realPlace(record)
            }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("古い版・印あり", "混ぜた並び"),
            "古い版の写真を出さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：一覧の記録の確認の選択を、未決に書き換えて返す作り（続きから確かめられない）では赤になる
    func testReviewListPositiveControlReviewChoiceResetFails() {
        let problems = reviewListProblems { records in
            Self.mapped(SkyReviewListTable.rule(records)) { record in
                record.reviewChoice = .undecided
            }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("確認の選択", "混ぜた並び"),
            "確認の選択を未決に書き換える作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 除外の取り消し（タスク 10.4・R10）

    /// 除外の取り消しの表を、壊した作りに流した破れ
    private func restoreProblems(_ flawed: (SkyRestoreInput) -> SkyPhotoRecord) -> [String] {
        SkyRuleTable.problems(SkyRestoreTable.rows, flawed)
    }

    /// 本物の結果を、除外の記録を戻すときだけ 1 か所書き換えた作りの破れ
    private func restoreChangedProblems(
        _ change: @escaping (inout SkyPhotoRecord, SkyRestoreInput) -> Void
    ) -> [String] {
        restoreProblems { input in
            var record = SkyRestoreTable.rule(input)
            if input.record.membership == .excluded {
                change(&record, input)
            }
            return record
        }
    }

    /// 本物が除外を戻す行（表の 1〜7 行目）。戻した記録の関係や時刻を変える作りは、どれもここで赤になる
    private static let restoredRows = broken(
        "除外の空・外した", "除外の保留・採った", "除外の古い版・印あり", "除外の非該当",
        "除外の非該当・高信頼度・古い版・印あり", "除外の未処理", "除外・消えたと分かった時刻あり"
    )

    /// 陽性対照（R12）：取り消しても、消えたと分かった時刻を残す作りでは赤になる
    func testRestorePositiveControlDeletionNoticeKeptFails() {
        let problems = restoreChangedProblems { record, input in
            record.deletionNoticedAt = input.record.deletionNoticedAt
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("除外・消えたと分かった時刻あり"),
            "消えたと分かった時刻を残す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（タスクの指定・R10）：取り消しても除外のまま残す作りでは赤になる
    func testRestorePositiveControlExclusionKeptFails() {
        let problems = restoreChangedProblems { record, _ in
            record.membership = .excluded
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.restoredRows,
            "取り消しても除外のまま残す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（利用者の決定の裏）：取り消しても、確認の選択を残す作りでは赤になる
    func testRestorePositiveControlReviewChoiceKeptFails() {
        let problems = restoreChangedProblems { record, input in
            record.reviewChoice = input.record.reviewChoice
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("除外の空・外した", "除外の保留・採った", "除外の非該当"),
            "確認の選択を残す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：取り消しても、書き換えた時刻を変えない作りでは赤になる
    func testRestorePositiveControlUpdatedAtKeptFails() {
        let problems = restoreChangedProblems { record, input in
            record.updatedAt = input.record.updatedAt
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.restoredRows,
            "書き換えた時刻を変えない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：除外でない記録も、関係なし・未決に戻す作りでは赤になる
    /// （除外の記録は本物に任せる。自分で組むと、非該当を保留にする所まで抜けて、壊した所が 2 つになる・タスク15.5）
    func testRestorePositiveControlNonExcludedResetFails() {
        let problems = restoreProblems { input in
            var record = SkyRestoreTable.rule(input)
            if input.record.membership != .excluded {
                record.membership = .none
                record.reviewChoice = .undecided
                record.updatedAt = input.date
            }
            return record
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                "関係なし・外した", "追加済み（手）・採った", "追加済み（自動）・印あり", "関係なしの非該当", "追加済みの非該当"
            ),
            "除外でない記録も戻す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：取り消すときに、判定し直しの印を下ろす作りでは赤になる
    func testRestorePositiveControlRejudgeMarkClearedFails() {
        let problems = restoreChangedProblems { record, _ in
            record.needsRejudge = false
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("除外の古い版・印あり", "除外の非該当・高信頼度・古い版・印あり"),
            "取り消すときに印を下ろす作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：取り消すときに、判定の結果の高信頼度を落とす作りでは赤になる
    func testRestorePositiveControlHighConfidenceDroppedFails() {
        let problems = restoreChangedProblems { record, _ in
            if case let .judged(classification, version) = record.outcome {
                record.outcome = .judged(SkyClassification(verdict: classification.verdict, isHighConfidence: false), version)
            }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("除外の空・外した", "除外の古い版・印あり"),
            "取り消すときに高信頼度を落とす作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（15.5 の問2 の裏・9.12）：非該当の除外を、非該当のまま戻す作り（15.5 の前の形）では赤になる
    func testRestorePositiveControlNonSkyKeptFails() {
        let problems = restoreChangedProblems { record, input in
            record.outcome = input.record.outcome
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("除外の非該当", "除外の非該当・高信頼度・古い版・印あり"),
            "非該当のまま戻す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（タスク15.5）：未処理の除外も保留にする作り（判定できていない写真を候補に出す）では赤になる
    func testRestorePositiveControlPendingMadeHoldFails() {
        let problems = restoreChangedProblems { record, _ in
            if case .pending = record.outcome {
                record.outcome = SkyFixture.judged(.hold)
            }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("除外の未処理"),
            "未処理も保留にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（タスク15.5）：保留にした写真に、前の高信頼度を残す作りでは赤になる
    func testRestorePositiveControlNonSkyHighConfidenceKeptFails() {
        let problems = restoreChangedProblems { record, input in
            record.outcome = Self.holdKeepingHighConfidence(record.outcome, before: input.record.outcome)
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("除外の非該当・高信頼度・古い版・印あり"),
            "保留に高信頼度を残す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（タスク15.5）：保留にした写真の版を、今の版に書き換える作り（次の再スキャンで判定し直さない）では赤になる
    func testRestorePositiveControlNonSkyVersionReplacedFails() {
        let problems = restoreChangedProblems { record, input in
            record.outcome = Self.holdWithCurrentVersion(record.outcome, before: input.record.outcome)
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("除外の非該当・高信頼度・古い版・印あり"),
            "保留の版を今の版にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（タスク15.5）：除外でない非該当も保留にする作りでは赤になる
    func testRestorePositiveControlNonExcludedNonSkyMadeHoldFails() {
        let problems = restoreProblems { input in
            var record = SkyRestoreTable.rule(input)
            if input.record.membership != .excluded, Self.isNonSky(record.outcome) {
                record.outcome = SkyFixture.judged(.hold)
            }
            return record
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("関係なしの非該当", "追加済みの非該当"),
            "除外でない非該当も保留にする作りでは確かめが失敗するはず"
        )
    }

    /// 判定済みの非該当か
    private static func isNonSky(_ outcome: SkyJudgeOutcome) -> Bool {
        if case let .judged(classification, _) = outcome {
            return classification.verdict == .nonSky
        }
        return false
    }

    /// 戻した判定のうち、非該当から保留にしたものだけ、前の高信頼度を残す（取り消しと作り直しの陽性対照で使う・タスク15.5）
    private static func holdKeepingHighConfidence(_ returned: SkyJudgeOutcome, before: SkyJudgeOutcome) -> SkyJudgeOutcome {
        guard isNonSky(before), case let .judged(old, _) = before, case let .judged(new, version) = returned else {
            return returned
        }
        return .judged(SkyClassification(verdict: new.verdict, isHighConfidence: old.isHighConfidence), version)
    }

    /// 戻した判定のうち、非該当から保留にしたものだけ、版を今の版にする（取り消しと作り直しの陽性対照で使う・タスク15.5）
    private static func holdWithCurrentVersion(_ returned: SkyJudgeOutcome, before: SkyJudgeOutcome) -> SkyJudgeOutcome {
        guard isNonSky(before), case let .judged(new, _) = returned else {
            return returned
        }
        return .judged(new, SkyFixture.currentVersion)
    }

    // MARK: - 追加する写真（タスク 10.5・R7 の前半）

    /// 追加する写真の表を、壊した作りに流した破れ
    private func applyPlanProblems(_ flawed: ([SkyPhotoRecord]) -> SkyApplyPlan) -> [String] {
        SkyRuleTable.problems(SkyApplyPlanTable.rows, flawed)
    }

    /// 記録ごとの決め方から、加える写真（記録の並びのまま）と除外として残す写真を組む
    /// 壊した作りは、どちらか一方の決め方だけを差し替える（表のどちらの項目の確かめが赤にしたかを見分けるため）
    private static func plan(
        _ records: [SkyPhotoRecord],
        adds: (SkyPhotoRecord) -> Bool,
        excludes: (SkyPhotoRecord) -> Bool
    ) -> SkyApplyPlan {
        SkyApplyPlan(
            toAdd: records.filter(adds).map(\.id),
            toExclude: Set(records.filter(excludes).map(\.id))
        )
    }

    /// 判定の区分（未処理は nil）
    private static func verdict(_ record: SkyPhotoRecord) -> SkyVerdict? {
        guard case let .judged(classification, _) = record.outcome else {
            return nil
        }
        return classification.verdict
    }

    /// 判定と選択だけで、加えるかを決める（アルバムとの関係は見ない）
    private static func choiceAdds(_ record: SkyPhotoRecord) -> Bool {
        switch verdict(record) {
        case .sky?:
            record.reviewChoice != .dropped
        case .hold?:
            record.reviewChoice == .adopted
        case .nonSky?, nil:
            false
        }
    }

    /// 本物と同じ加え方（関係なしの写真だけ）
    private static func realAdds(_ record: SkyPhotoRecord) -> Bool {
        record.membership == .none && choiceAdds(record)
    }

    /// 本物と同じ除外の決め方（関係なしで、外した空）
    private static func realExcludes(_ record: SkyPhotoRecord) -> Bool {
        record.membership == .none && verdict(record) == .sky && record.reviewChoice == .dropped
    }

    /// 今の版で判定したか（未処理は版が無いので、今の版として扱う）
    private static func isCurrentVersion(_ record: SkyPhotoRecord) -> Bool {
        guard case let .judged(_, version) = record.outcome else {
            return true
        }
        return version == SkyFixture.currentVersion
    }

    /// 陽性対照（タスクの指定・7.5）：採っていない保留も加える作りでは赤になる（変えるのは加え方）
    func testApplyPlanPositiveControlUnadoptedHoldAddedFails() {
        let problems = applyPlanProblems { records in
            Self.plan(
                records,
                adds: { record in
                    (record.membership == .none && Self.verdict(record) == .hold) || Self.realAdds(record)
                },
                excludes: Self.realExcludes
            )
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("保留の選択", "混ぜた並び"),
            "採っていない保留も加える作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（タスクの指定・6.7）：未処理も加える作りでは赤になる（変えるのは加え方）
    func testApplyPlanPositiveControlPendingAddedFails() {
        let problems = applyPlanProblems { records in
            Self.plan(
                records,
                adds: { record in
                    (record.membership == .none && Self.verdict(record) == nil) || Self.realAdds(record)
                },
                excludes: Self.realExcludes
            )
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("未処理（4 つの理由）", "混ぜた並び"),
            "未処理も加える作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（7.6）：非該当も加える作りでは赤になる（変えるのは加え方）
    func testApplyPlanPositiveControlNonSkyAddedFails() {
        let problems = applyPlanProblems { records in
            Self.plan(
                records,
                adds: { record in
                    (record.membership == .none && Self.verdict(record) == .nonSky) || Self.realAdds(record)
                },
                excludes: Self.realExcludes
            )
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("非該当", "混ぜた並び"),
            "非該当も加える作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（7 の補足）：区分を見ずに、外した写真を除外にする作り（外した保留も除外になる）では赤になる（変えるのは除外の決め方）
    func testApplyPlanPositiveControlDroppedAnyVerdictExcludedFails() {
        let problems = applyPlanProblems { records in
            Self.plan(
                records,
                adds: Self.realAdds,
                excludes: { record in
                    record.membership == .none && record.reviewChoice == .dropped
                }
            )
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("保留の選択", "非該当"),
            "区分を見ずに外した写真を除外にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（7.10・9.8）：除外の写真も加える作りでは赤になる（変えるのは加え方）
    func testApplyPlanPositiveControlExcludedAddedFails() {
        let problems = applyPlanProblems { records in
            Self.plan(
                records,
                adds: { record in
                    record.membership == .excluded ? Self.choiceAdds(record) : Self.realAdds(record)
                },
                excludes: Self.realExcludes
            )
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("除外"),
            "除外の写真も加える作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：追加済みの写真も加える作りでは赤になる（変えるのは加え方）
    func testApplyPlanPositiveControlAddedAddedAgainFails() {
        let problems = applyPlanProblems { records in
            Self.plan(
                records,
                adds: { record in
                    if case .added = record.membership {
                        return Self.choiceAdds(record)
                    }
                    return Self.realAdds(record)
                },
                excludes: Self.realExcludes
            )
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("追加済み"),
            "追加済みの写真も加える作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（7.2）：外した空も加える作りでは赤になる（変えるのは加え方）
    func testApplyPlanPositiveControlDroppedSkyAddedFails() {
        let problems = applyPlanProblems { records in
            Self.plan(
                records,
                adds: { record in
                    (record.membership == .none && Self.verdict(record) == .sky) || Self.realAdds(record)
                },
                excludes: Self.realExcludes
            )
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("空の候補", "古い版・印あり", "混ぜた並び"),
            "外した空も加える作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（7.9）：外した空を除外の側に入れない作りでは赤になる（変えるのは除外の決め方）
    func testApplyPlanPositiveControlDroppedSkyNotExcludedFails() {
        let problems = applyPlanProblems { records in
            Self.plan(records, adds: Self.realAdds, excludes: { _ in false })
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("空の候補", "古い版・印あり", "混ぜた並び"),
            "外した空を除外にしない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：除外の側でアルバムとの関係を見ない作り（除外の写真をもう一度除外の側に入れる）では赤になる（変えるのは除外の決め方）
    func testApplyPlanPositiveControlExclusionIgnoresMembershipFails() {
        let problems = applyPlanProblems { records in
            Self.plan(
                records,
                adds: Self.realAdds,
                excludes: { record in
                    Self.verdict(record) == .sky && record.reviewChoice == .dropped
                }
            )
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("除外", "混ぜた並び"),
            "除外の側で関係を見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：加える写真を、記録の並びでなく識別子の順に並べ替える作りでは赤になる（変えるのは加える並び）
    func testApplyPlanPositiveControlOrderBrokenFails() {
        let problems = applyPlanProblems { records in
            let real = SkyApplyPlanTable.rule(records)
            return SkyApplyPlan(toAdd: real.toAdd.sorted { $0.rawValue < $1.rawValue }, toExclude: real.toExclude)
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                "空の候補", "保留の選択", "未処理（4 つの理由）", "除外", "追加済み", "古い版・印あり", "混ぜた並び"
            ),
            "識別子の順に並べ替える作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：加える写真を、空を先に・保留を後に並べ替える作りでは赤になる（変えるのは加える並び）
    func testApplyPlanPositiveControlSkyBeforeHoldFails() {
        let problems = applyPlanProblems { records in
            let real = SkyApplyPlanTable.rule(records)
            let skyIDs = Set(records.filter { Self.verdict($0) == .sky }.map(\.id))
            return SkyApplyPlan(
                toAdd: real.toAdd.filter { skyIDs.contains($0) } + real.toAdd.filter { !skyIDs.contains($0) },
                toExclude: real.toExclude
            )
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("古い版・印あり", "混ぜた並び"),
            "空を先に並べる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：古い版で判定した写真を、加えも除外もしない作りでは赤になる（混ぜた並びでは除外の側だけが変わる）
    func testApplyPlanPositiveControlOlderVersionSkippedFails() {
        let problems = applyPlanProblems { records in
            Self.plan(
                records,
                adds: { Self.isCurrentVersion($0) && Self.realAdds($0) },
                excludes: { Self.isCurrentVersion($0) && Self.realExcludes($0) }
            )
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("古い版・印あり", "混ぜた並び"),
            "古い版の写真を候補にしない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：判定し直しの印が付いた写真を、加えも除外もしない作りでは赤になる（混ぜた並びでは除外の側だけが変わる）
    func testApplyPlanPositiveControlMarkedSkippedFails() {
        let problems = applyPlanProblems { records in
            Self.plan(
                records,
                adds: { !$0.needsRejudge && Self.realAdds($0) },
                excludes: { !$0.needsRejudge && Self.realExcludes($0) }
            )
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("古い版・印あり", "混ぜた並び"),
            "印の付いた写真を候補にしない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（7.5）：採った空を加えない作り（未決の空だけを加える）では赤になる（変えるのは加え方）
    func testApplyPlanPositiveControlAdoptedSkyNotAddedFails() {
        let problems = applyPlanProblems { records in
            Self.plan(
                records,
                adds: { record in
                    Self.realAdds(record) && !(Self.verdict(record) == .sky && record.reviewChoice == .adopted)
                },
                excludes: Self.realExcludes
            )
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("空の候補"),
            "採った空を加えない作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 追加の結果を記録へ写す（タスク 10.6・R7 の後半）

    /// 追加の結果を写す表を、壊した作りに流した破れ（壊した作りは書き込む記録の並びを返す）
    private func applyResultProblems(_ flawed: @escaping (SkyApplyResultInput) -> [SkyPhotoRecord]) -> [String] {
        SkyRuleTable.problems(SkyApplyResultTable.rows) { input in
            SkyApplyResultOutput(flawed(input))
        }
    }

    /// 本物の規則を、入力の一部だけ差し替えて呼ぶ（何も渡さなければ表の入力のまま）
    private static func realWritten(
        _ input: SkyApplyResultInput,
        plan: SkyApplyPlan? = nil,
        delivered: Set<SkyPhotoID>? = nil,
        records: SkyRecordIndex? = nil
    ) -> [SkyPhotoRecord] {
        SkyAlbumRules.applyResult(
            plan ?? input.plan,
            delivered: delivered ?? input.delivered,
            automatically: input.automatically,
            records: records ?? input.records,
            at: input.date
        )
    }

    /// 本物の結果のうち、加えた記録か除外の記録だけを 1 か所書き換えた作りの破れ
    /// （片方だけを変えるので、表のどちらの側の確かめが赤にしたかを見分けられる）
    private func applyResultChangedProblems(
        added: @escaping (inout SkyPhotoRecord, SkyApplyResultInput) -> Void = { _, _ in },
        excluded: @escaping (inout SkyPhotoRecord, SkyApplyResultInput) -> Void = { _, _ in }
    ) -> [String] {
        applyResultProblems { input in
            var written: [SkyPhotoRecord] = []
            for record in Self.realWritten(input) {
                var changed = record
                switch record.membership {
                case .added:
                    added(&changed, input)
                case .excluded:
                    excluded(&changed, input)
                case .none:
                    break
                }
                written.append(changed)
            }
            return written
        }
    }

    /// 前の記録の時刻（表の行は、計画の写真の記録をみな持つ行で使う）
    private static func previousUpdatedAt(_ record: SkyPhotoRecord, _ input: SkyApplyResultInput) -> Date {
        input.records[record.id]?.updatedAt ?? record.updatedAt
    }

    /// 陽性対照（タスクの指定・R7・8.17）：届かなかった写真も追加済みにする作りでは赤になる（変えるのは書かない側）
    func testApplyResultPositiveControlUndeliveredAddedFails() {
        let problems = applyResultProblems { input in
            Self.realWritten(input, delivered: input.delivered.union(input.plan.toAdd))
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("1 枚も加わらなかった", "一部だけ加わった", "古い版・印あり"),
            "届かなかった写真も追加済みにする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（利用者の決定の裏）：加えた写真を自動の追加済みにする作りでは赤になる（変えるのは追加の側）
    func testApplyResultPositiveControlAutomaticAddedFails() {
        let problems = applyResultChangedProblems(added: { record, _ in
            record.membership = .added(automatically: true)
        })
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("全部加わった", "一部だけ加わった", "古い版・印あり", "計画の外の写真", "記録の無い写真"),
            "自動の追加済みにする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：加えた写真の、書き換えた時刻を変えない作りでは赤になる（変えるのは追加の側）
    func testApplyResultPositiveControlAddedUpdatedAtKeptFails() {
        let problems = applyResultChangedProblems(added: { record, input in
            record.updatedAt = Self.previousUpdatedAt(record, input)
        })
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("全部加わった", "一部だけ加わった", "古い版・印あり", "計画の外の写真", "記録の無い写真"),
            "加えた写真の時刻を変えない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（利用者の決定の裏）：加えた写真の、確認の選択を未決に戻す作りでは赤になる（変えるのは追加の側）
    func testApplyResultPositiveControlAddedReviewChoiceResetFails() {
        let problems = applyResultChangedProblems(added: { record, _ in
            record.reviewChoice = .undecided
        })
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("全部加わった", "一部だけ加わった"),
            "加えた写真の選択を未決に戻す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（7.9）：外した空を除外にしない作りでは赤になる（変えるのは除外の側）
    func testApplyResultPositiveControlDroppedSkyNotExcludedFails() {
        let problems = applyResultProblems { input in
            Self.realWritten(input, plan: SkyApplyPlan(toAdd: input.plan.toAdd, toExclude: []))
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("全部加わった", "1 枚も加わらなかった", "除外だけ", "古い版・印あり"),
            "外した空を除外にしない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：除外の写真の、書き換えた時刻を変えない作りでは赤になる（変えるのは除外の側）
    func testApplyResultPositiveControlExcludedUpdatedAtKeptFails() {
        let problems = applyResultChangedProblems(excluded: { record, input in
            record.updatedAt = Self.previousUpdatedAt(record, input)
        })
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("全部加わった", "1 枚も加わらなかった", "除外だけ", "古い版・印あり"),
            "除外の写真の時刻を変えない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（利用者の決定の裏）：除外の写真の、確認の選択を未決に戻す作りでは赤になる（変えるのは除外の側）
    func testApplyResultPositiveControlExcludedReviewChoiceResetFails() {
        let problems = applyResultChangedProblems(excluded: { record, _ in
            record.reviewChoice = .undecided
        })
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("全部加わった", "1 枚も加わらなかった", "除外だけ", "古い版・印あり"),
            "除外の写真の選択を未決に戻す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（利用者の決定の裏）：1 枚も加わらなければ除外も書かない作りでは赤になる（変えるのは除外の側）
    func testApplyResultPositiveControlExclusionSkippedWhenNothingDeliveredFails() {
        let problems = applyResultProblems { input in
            let nothingDelivered = input.plan.toAdd.allSatisfy { !input.delivered.contains($0) }
            guard nothingDelivered else {
                return Self.realWritten(input)
            }
            return Self.realWritten(input, plan: SkyApplyPlan(toAdd: input.plan.toAdd, toExclude: []))
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("1 枚も加わらなかった", "除外だけ"),
            "1 枚も加わらなければ除外も書かない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（8.18）：届かなかった写真を、確認の選択を未決に戻して書く作りでは赤になる（変えるのは書かない側）
    func testApplyResultPositiveControlUndeliveredRewrittenFails() {
        let problems = applyResultProblems { input in
            var written = Self.realWritten(input)
            for id in input.plan.toAdd where !input.delivered.contains(id) {
                guard var record = input.records[id] else {
                    continue
                }
                record.reviewChoice = .undecided
                record.updatedAt = input.date
                written.append(record)
            }
            return written
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("1 枚も加わらなかった", "一部だけ加わった", "古い版・印あり"),
            "届かなかった写真を選択を未決に戻して書く作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：届いた写真を、計画によらず追加済みにする作りでは赤になる（変えるのは書かない側）
    func testApplyResultPositiveControlDeliveredOutsidePlanAddedFails() {
        let problems = applyResultProblems { input in
            let planned = Set(input.plan.toAdd)
            let outside = input.delivered.subtracting(planned).sorted { $0.rawValue < $1.rawValue }
            return Self.realWritten(input, plan: SkyApplyPlan(toAdd: input.plan.toAdd + outside, toExclude: input.plan.toExclude))
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("計画の外の写真"),
            "計画の外の届いた写真も追加済みにする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（7 の補足）：記録から外した写真を、区分によらず拾い直して除外にする作りでは赤になる（変えるのは書かない側）
    func testApplyResultPositiveControlDroppedPickedFromRecordsFails() {
        let problems = applyResultProblems { input in
            let picked = input.records.values
                .filter { $0.membership == .none && $0.reviewChoice == .dropped }
                .map(\.id)
            return Self.realWritten(
                input, plan: SkyApplyPlan(toAdd: input.plan.toAdd, toExclude: input.plan.toExclude.union(picked))
            )
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("除外だけ", "計画の外の写真"),
            "記録から外した写真を拾い直す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：記録の引けない写真に、記録を作って書く作りでは赤になる（変えるのは書かない側）
    func testApplyResultPositiveControlMissingRecordCreatedFails() {
        let problems = applyResultProblems { input in
            var records = input.records
            for id in input.plan.toAdd + Array(input.plan.toExclude) where records[id] == nil {
                records[id] = SkyPhotoRecord(
                    id: id,
                    outcome: .pending(.interrupted),
                    membership: .none,
                    reviewChoice: .undecided,
                    needsRejudge: false,
                    updatedAt: input.date
                )
            }
            return Self.realWritten(input, records: records)
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("記録の無い写真"),
            "記録の無い写真に記録を作る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：書き換えるときに、判定し直しの印を下ろす作りでは赤になる（追加の側と除外の側の両方を変える）
    func testApplyResultPositiveControlRejudgeMarkClearedFails() {
        let clear: (inout SkyPhotoRecord, SkyApplyResultInput) -> Void = { record, _ in
            record.needsRejudge = false
        }
        let problems = applyResultChangedProblems(added: clear, excluded: clear)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("古い版・印あり"),
            "書き換えるときに印を下ろす作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：書き換えるときに、判定の結果の高信頼度を落とす作りでは赤になる（追加の側と除外の側の両方を変える）
    func testApplyResultPositiveControlHighConfidenceDroppedFails() {
        let lower: (inout SkyPhotoRecord, SkyApplyResultInput) -> Void = { record, _ in
            if case let .judged(classification, version) = record.outcome {
                record.outcome = .judged(SkyClassification(verdict: classification.verdict, isHighConfidence: false), version)
            }
        }
        let problems = applyResultChangedProblems(added: lower, excluded: lower)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("全部加わった", "除外だけ"),
            "書き換えるときに高信頼度を落とす作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：書き込む記録を重ねて返す作りでは赤になる（出力の件数の確かめが効いているかを見る）
    func testApplyResultPositiveControlDuplicatedFails() {
        let problems = applyResultProblems { input in
            let written = Self.realWritten(input)
            return written + written
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                "全部加わった", "1 枚も加わらなかった", "一部だけ加わった", "除外だけ", "古い版・印あり", "計画の外の写真", "記録の無い写真"
            ),
            "書き込む記録を重ねて返す作りでは確かめが失敗するはず"
        )
    }

    // MARK: - アルバムを読めないとき・見つからないとき（タスク 10.7・R2）

    /// アルバムの照合の表を、壊した作りに流した破れ
    private func reconcileProblems(_ flawed: (SkyReconcileInput) -> SkyReconcileResult) -> [String] {
        SkyRuleTable.problems(SkyReconcileTable.rows, flawed)
    }

    /// ライブラリに残る追加済みの写真（アルバムを空として比べたら、除外にされる写真）
    private static func remaining(_ input: SkyReconcileInput) -> Set<SkyPhotoID> {
        input.added.intersection(input.existing)
    }

    /// ライブラリに無い追加済みの写真（アルバムを空として比べたら、消えた写真にされる写真）
    private static func absent(_ input: SkyReconcileInput) -> Set<SkyPhotoID> {
        input.added.subtracting(input.existing)
    }

    /// 本物の規則を呼び、アルバムの様子が observed のときだけ、除外にする写真か消えた写真の片方を差し替えた作りを組む
    ///
    /// 差し替える値は、本物の「読めた」の枝に頼らずここで数える（タスク 10.7 の時は、読めたときの枝が何も返さない仮の枝で、
    /// 頼むと壊した作りが赤にならなかった）。読めたときは本物のまま返すので、タスク 10.8 で足した行は赤にならない
    private static func reconciled(
        _ input: SkyReconcileInput,
        when observed: SkyAlbumObservation,
        newlyExcluded: ((SkyReconcileInput) -> Set<SkyPhotoID>)? = nil,
        vanished: ((SkyReconcileInput) -> Set<SkyPhotoID>)? = nil
    ) -> SkyReconcileResult {
        let real = SkyReconcileTable.rule(input)
        guard input.album == observed else {
            return real
        }
        return SkyReconcileResult(
            newlyExcluded: newlyExcluded?(input) ?? real.newlyExcluded,
            vanished: vanished?(input) ?? real.vanished
        )
    }

    /// 陽性対照（タスクの指定・R2・9.14）：見つからないときも、ライブラリに残る追加済みを除外にする作りでは赤になる（変えるのは除外の側）
    func testReconcilePositiveControlMissingRemainingExcludedFails() {
        let problems = reconcileProblems { input in
            Self.reconciled(input, when: .missing, newlyExcluded: Self.remaining)
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("見つからない・追加済みが全部残る", "見つからない・一部が消えた"),
            "見つからないときも除外にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（4.13・9.13）：読めないときも、ライブラリに残る追加済みを除外にする作りでは赤になる（変えるのは除外の側）
    func testReconcilePositiveControlUnreadableRemainingExcludedFails() {
        let problems = reconcileProblems { input in
            Self.reconciled(input, when: .unreadable, newlyExcluded: Self.remaining)
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("読めない・追加済みが全部残る", "読めない・一部が見えない"),
            "読めないときも除外にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（9.14・要件 9 の補足）：見つからないときに、追加済みを全部除外にする作りでは赤になる（変えるのは除外の側）
    func testReconcilePositiveControlMissingAllAddedExcludedFails() {
        let problems = reconcileProblems { input in
            Self.reconciled(input, when: .missing, newlyExcluded: { $0.added })
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("見つからない・追加済みが全部残る", "見つからない・一部が消えた", "見つからない・全部消えた"),
            "見つからないときに追加済みを全部除外にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（4.13）：読めないときに、追加済みを全部除外にする作りでは赤になる（変えるのは除外の側）
    func testReconcilePositiveControlUnreadableAllAddedExcludedFails() {
        let problems = reconcileProblems { input in
            Self.reconciled(input, when: .unreadable, newlyExcluded: { $0.added })
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("読めない・追加済みが全部残る", "読めない・一部が見えない", "読めない・ライブラリが空に見える"),
            "読めないときに追加済みを全部除外にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（R2）：見つからないときに、ライブラリに無い追加済みを消えた写真として返す作りでは赤になる（変えるのは消えた写真の側）
    func testReconcilePositiveControlMissingAbsentVanishedFails() {
        let problems = reconcileProblems { input in
            Self.reconciled(input, when: .missing, vanished: Self.absent)
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("見つからない・一部が消えた", "見つからない・全部消えた"),
            "見つからないときに消えた写真を返す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（4.13）：読めないときに、見えない追加済みを消えた写真として返す作りでは赤になる（変えるのは消えた写真の側）
    func testReconcilePositiveControlUnreadableAbsentVanishedFails() {
        let problems = reconcileProblems { input in
            Self.reconciled(input, when: .unreadable, vanished: Self.absent)
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("読めない・一部が見えない", "読めない・ライブラリが空に見える"),
            "読めないときに見えない写真を消えた写真にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（R2）：見つからないときに、追加済みを全部消えた写真として返す作りでは赤になる（変えるのは消えた写真の側）
    func testReconcilePositiveControlMissingAllAddedVanishedFails() {
        let problems = reconcileProblems { input in
            Self.reconciled(input, when: .missing, vanished: { $0.added })
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("見つからない・追加済みが全部残る", "見つからない・一部が消えた", "見つからない・全部消えた"),
            "見つからないときに追加済みを全部消えた写真にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（4.13）：読めないときに、追加済みを全部消えた写真として返す作りでは赤になる（変えるのは消えた写真の側）
    func testReconcilePositiveControlUnreadableAllAddedVanishedFails() {
        let problems = reconcileProblems { input in
            Self.reconciled(input, when: .unreadable, vanished: { $0.added })
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("読めない・追加済みが全部残る", "読めない・一部が見えない", "読めない・ライブラリが空に見える"),
            "読めないときに追加済みを全部消えた写真にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：読めない・見つからないを、空のアルバムとして比べる作りでは赤になる
    /// （呼ぶ側が読めなかったアルバムを中身の無いアルバムに直す形。除外の側と消えた写真の側の両方を変える）
    func testReconcilePositiveControlComparedAsEmptyAlbumFails() {
        let problems = reconcileProblems { input in
            switch input.album {
            case .unreadable, .missing:
                SkyReconcileResult(newlyExcluded: Self.remaining(input), vanished: Self.absent(input))
            case .present:
                SkyReconcileTable.rule(input)
            }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                "読めない・追加済みが全部残る", "読めない・一部が見えない", "読めない・ライブラリが空に見える",
                "見つからない・追加済みが全部残る", "見つからない・一部が消えた", "見つからない・全部消えた"
            ),
            "読めない・見つからないを空のアルバムとして比べる作りでは確かめが失敗するはず"
        )
    }

    // MARK: - アルバムを読めたときの比べ方（タスク 10.8・R3・R4）

    /// 本物の規則を呼び、アルバムを読めたときだけ、除外にする写真か消えた写真の片方を差し替えた作りを組む
    ///
    /// 差し替える値は、本物に頼らず入力（追加済み・アルバムの中身・今もある写真）から数える。
    /// 読めない・見つからないときは本物のまま返すので、タスク 10.7 の行は赤にならない
    private static func comparedWhenPresent(
        _ input: SkyReconcileInput,
        newlyExcluded: ((SkyReconcileInput, Set<SkyPhotoID>) -> Set<SkyPhotoID>)? = nil,
        vanished: ((SkyReconcileInput, Set<SkyPhotoID>) -> Set<SkyPhotoID>)? = nil
    ) -> SkyReconcileResult {
        let real = SkyReconcileTable.rule(input)
        guard case let .present(snapshot) = input.album else {
            return real
        }
        return SkyReconcileResult(
            newlyExcluded: newlyExcluded?(input, snapshot.memberIDs) ?? real.newlyExcluded,
            vanished: vanished?(input, snapshot.memberIDs) ?? real.vanished
        )
    }

    /// 読めたときの行を全部（表の順）。差の向きを取り違えた作りは、読めたときの行を全部赤にする
    private static let allPresentRowsBroken = broken(
        "読めた・追加済みが全部残る", "読めた・写真アプリで外した", "読めた・ライブラリから消えた",
        "読めた・外したのと消えたのが混ざる", "読めた・名前が変わった", "読めた・アルバムにあるのにライブラリに無い",
        "読めた・自分で入れた写真が今もある写真に出ない", "読めた・自分で入れた写真が今もある写真に出る",
        "読めた・今もある写真に追加済みでない写真が混ざる", "読めた・アルバムが空"
    )

    /// 陽性対照（9.7）：読めても除外にしない作り（タスク 10.7 の仮の枝と同じく除外を返さない作り）では赤になる（変えるのは除外の側）
    func testReconcilePositiveControlPresentNeverExcludesFails() {
        let problems = reconcileProblems { input in
            Self.comparedWhenPresent(input, newlyExcluded: { _, _ in [] })
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                "読めた・写真アプリで外した", "読めた・外したのと消えたのが混ざる", "読めた・名前が変わった",
                "読めた・自分で入れた写真が今もある写真に出ない", "読めた・自分で入れた写真が今もある写真に出る",
                "読めた・今もある写真に追加済みでない写真が混ざる", "読めた・アルバムが空"
            ),
            "読めても除外にしない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（タスクの指定・R4・9.9）：ライブラリから消えた写真も除外にする作りでは赤になる（変えるのは除外の側）
    func testReconcilePositiveControlPresentVanishedExcludedFails() {
        let problems = reconcileProblems { input in
            Self.comparedWhenPresent(input, newlyExcluded: { input, members in input.added.subtracting(members) })
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("読めた・ライブラリから消えた", "読めた・外したのと消えたのが混ざる", "読めた・名前が変わった"),
            "消えた写真も除外にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（タスクの指定・R3・9.10）：利用者が自分で入れた写真も除外にする作りでは赤になる（変えるのは除外の側）
    func testReconcilePositiveControlPresentSelfAddedExcludedFails() {
        let problems = reconcileProblems { input in
            Self.comparedWhenPresent(input, newlyExcluded: { input, members in
                input.added.subtracting(members).intersection(input.existing).union(members.subtracting(input.added))
            })
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("読めた・自分で入れた写真が今もある写真に出ない", "読めた・自分で入れた写真が今もある写真に出る"),
            "自分で入れた写真も除外にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（R3）：追加済みに絞らず、今もある写真のうちアルバムに無い写真を除外にする作りでは赤になる（変えるのは除外の側）
    func testReconcilePositiveControlPresentExistingNotAddedExcludedFails() {
        let problems = reconcileProblems { input in
            Self.comparedWhenPresent(input, newlyExcluded: { input, members in input.existing.subtracting(members) })
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("読めた・今もある写真に追加済みでない写真が混ざる", "読めた・アルバムが空"),
            "追加済みに絞らずに除外にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（9.7）：差の向きを取り違え、アルバムに残る追加済みを除外にする作りでは赤になる（変えるのは除外の側）
    func testReconcilePositiveControlPresentKeptExcludedFails() {
        let problems = reconcileProblems { input in
            Self.comparedWhenPresent(input, newlyExcluded: { input, members in
                input.added.intersection(input.existing).intersection(members)
            })
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.allPresentRowsBroken,
            "アルバムに残る写真を除外にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（R4・9.9）：ライブラリから消えた写真を返さない作りでは赤になる（変えるのは消えた写真の側）
    func testReconcilePositiveControlPresentNeverVanishesFails() {
        let problems = reconcileProblems { input in
            Self.comparedWhenPresent(input, vanished: { _, _ in [] })
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("読めた・ライブラリから消えた", "読めた・外したのと消えたのが混ざる", "読めた・名前が変わった"),
            "消えた写真を返さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（2026-11-29 の利用者の決定）：アルバムにある追加済みも、今もある写真に出なければ消えた写真にする作りでは
    /// 赤になる（変えるのは消えた写真の側）
    func testReconcilePositiveControlPresentInAlbumVanishedFails() {
        let problems = reconcileProblems { input in
            Self.comparedWhenPresent(input, vanished: { input, _ in input.added.subtracting(input.existing) })
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("読めた・アルバムにあるのにライブラリに無い"),
            "アルバムにある写真も消えた写真にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（R3・9.10）：利用者が自分で入れた写真も、今もある写真に出なければ消えた写真にする作りでは赤になる
    /// （変えるのは消えた写真の側）
    func testReconcilePositiveControlPresentSelfAddedVanishedFails() {
        let problems = reconcileProblems { input in
            Self.comparedWhenPresent(input, vanished: { input, members in
                input.added.subtracting(members).subtracting(input.existing)
                    .union(members.subtracting(input.added).subtracting(input.existing))
            })
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("読めた・自分で入れた写真が今もある写真に出ない"),
            "自分で入れた写真も消えた写真にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（9.7・9.8）：アルバムに無い追加済みを、ライブラリにあっても消えた写真にする作りでは赤になる
    /// （記録から取り除かれ、外した写真がまた候補に出うる。変えるのは消えた写真の側）
    func testReconcilePositiveControlPresentRemovedVanishedFails() {
        let problems = reconcileProblems { input in
            Self.comparedWhenPresent(input, vanished: { input, members in input.added.subtracting(members) })
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                "読めた・写真アプリで外した", "読めた・外したのと消えたのが混ざる", "読めた・名前が変わった",
                "読めた・自分で入れた写真が今もある写真に出ない", "読めた・自分で入れた写真が今もある写真に出る",
                "読めた・今もある写真に追加済みでない写真が混ざる", "読めた・アルバムが空"
            ),
            "アルバムに無い追加済みを全部消えた写真にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（9.9）：差の向きを取り違え、ライブラリに残る追加済みを消えた写真にする作りでは赤になる（変えるのは消えた写真の側）
    func testReconcilePositiveControlPresentRemainingVanishedFails() {
        let problems = reconcileProblems { input in
            Self.comparedWhenPresent(input, vanished: { input, _ in input.added.intersection(input.existing) })
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.allPresentRowsBroken,
            "ライブラリに残る写真を消えた写真にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（16.10・タスク 10.8）：アルバムの名前が決まった名前と違えば比べない作りでは赤になる（除外の側と消えた写真の側の両方）
    func testReconcilePositiveControlPresentRenamedNotComparedFails() {
        let problems = reconcileProblems { input in
            if case let .present(snapshot) = input.album, snapshot.title != SkyReconcileTable.decidedTitle {
                return SkyReconcileTable.nothing
            }
            return SkyReconcileTable.rule(input)
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("読めた・名前が変わった"),
            "名前が変わったら比べない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（9.7・9.14）：中身が空のアルバムを、見つからないとして扱う作りでは赤になる（除外の側と消えた写真の側の両方）
    func testReconcilePositiveControlPresentEmptyAsMissingFails() {
        let problems = reconcileProblems { input in
            if case let .present(snapshot) = input.album, snapshot.memberIDs.isEmpty {
                return SkyAlbumRules.reconcile(added: input.added, album: .missing, existing: input.existing)
            }
            return SkyReconcileTable.rule(input)
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("読めた・アルバムが空"),
            "空のアルバムを見つからないとして扱う作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 作り直した後に確認待ちへ戻す（タスク 10.9・R11）

    /// 作り直した後の表を、壊した作りに流した破れ（壊した作りは書き込む記録の並びを返す）
    private func afterRecreateProblems(_ flawed: @escaping (SkyAfterRecreateInput) -> [SkyPhotoRecord]) -> [String] {
        SkyRuleTable.problems(SkyAfterRecreateTable.rows) { input in
            SkyAfterRecreateOutput(flawed(input))
        }
    }

    /// 本物の規則を、入力の一部だけ差し替えて呼ぶ（何も渡さなければ表の入力のまま）
    private static func realRecreated(
        _ input: SkyAfterRecreateInput,
        records: [SkyPhotoRecord]? = nil,
        existing: Set<SkyPhotoID>? = nil
    ) -> [SkyPhotoRecord] {
        SkyAlbumRules.afterRecreate(records ?? input.records, existing: existing ?? input.existing, at: input.date)
    }

    /// 本物の結果の、書き込む記録だけを 1 か所書き換えた作りの破れ（change には前の記録も渡す）
    private func afterRecreateChangedProblems(
        _ change: @escaping (inout SkyPhotoRecord, SkyPhotoRecord) -> Void
    ) -> [String] {
        afterRecreateProblems { input in
            let previous = SkyFixture.index(input.records)
            return Self.realRecreated(input).map { record in
                var changed = record
                if let before = previous[record.id] {
                    change(&changed, before)
                }
                return changed
            }
        }
    }

    /// 本物が記録を書く行（表の 1〜10 行目）。書く記録の中身を変える作りは、どれもここで赤になる
    private static let afterRecreateWrittenRows = broken(
        "追加済みが全部残る", "ライブラリから消えた追加済み", "ライブラリに残る除外", "ライブラリから消えた除外",
        "関係なしの写真", "古い版・印あり", "判定し直された追加済み",
        "非該当の追加済み（自動）・高信頼度・古い版・印あり", "戻さない非該当", "今もある写真に記録の無い写真"
    )

    /// 陽性対照（タスクの指定・8.22 の補足）：除外も、追加済みと同じくライブラリに残れば確認待ちに戻す作りでは赤になる
    func testAfterRecreatePositiveControlRemainingExclusionRestoredFails() {
        let problems = afterRecreateProblems { input in
            // 除外の記録を追加済みに見せて本物の規則に渡す（ライブラリに残る除外だけが戻る）
            let treated = input.records.map { record -> SkyPhotoRecord in
                var treated = record
                if record.membership == .excluded {
                    treated.membership = .added(automatically: false)
                }
                return treated
            }
            return Self.realRecreated(input, records: treated)
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("ライブラリに残る除外", "戻さない非該当"),
            "ライブラリに残る除外も戻す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（タスクの指定・8.22 の補足）：除外を、ライブラリの有無によらず取り消しと同じく戻す作りでは赤になる
    func testAfterRecreatePositiveControlAllExclusionsRestoredFails() {
        let problems = afterRecreateProblems { input in
            let restored = input.records
                .filter { $0.membership == .excluded }
                .map { SkyAlbumRules.restore($0, at: input.date) }
            return Self.realRecreated(input) + restored
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("ライブラリに残る除外", "ライブラリから消えた除外", "戻さない非該当"),
            "除外を全部戻す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（8.22）：ライブラリの有無を見ずに、追加済みを全部戻す作りでは赤になる
    func testAfterRecreatePositiveControlExistingIgnoredFails() {
        let problems = afterRecreateProblems { input in
            Self.realRecreated(input, existing: Set(input.records.map(\.id)))
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("ライブラリから消えた追加済み", "戻さない非該当", "追加済みがライブラリに 1 枚も無い"),
            "ライブラリの有無を見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（8.22）：手の追加済みだけを戻し、自動の追加済みを残す作りでは赤になる
    func testAfterRecreatePositiveControlAutomaticAddedKeptFails() {
        let problems = afterRecreateProblems { input in
            let previous = SkyFixture.index(input.records)
            return Self.realRecreated(input).filter {
                previous[$0.id]?.membership != SkyAlbumMembership.added(automatically: true)
            }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                "追加済みが全部残る", "関係なしの写真", "古い版・印あり", "判定し直された追加済み",
                "非該当の追加済み（自動）・高信頼度・古い版・印あり"
            ),
            "自動の追加済みを残す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（8.22）：自動の追加済みだけを戻し、手の追加済みを残す作りでは赤になる
    /// （上の作りの鏡。手の追加済みだけを書く行でも、書き落としが赤になるかを見る）
    func testAfterRecreatePositiveControlManualAddedKeptFails() {
        let problems = afterRecreateProblems { input in
            let previous = SkyFixture.index(input.records)
            return Self.realRecreated(input).filter {
                previous[$0.id]?.membership != SkyAlbumMembership.added(automatically: false)
            }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                "追加済みが全部残る", "ライブラリから消えた追加済み", "ライブラリに残る除外", "ライブラリから消えた除外",
                "古い版・印あり", "判定し直された追加済み", "戻さない非該当", "今もある写真に記録の無い写真"
            ),
            "手の追加済みを残す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：アルバムと関係なしの記録も、未決・渡した時刻にして書く作りでは赤になる
    func testAfterRecreatePositiveControlUnrelatedRewrittenFails() {
        let problems = afterRecreateProblems { input in
            let unrelated = input.records
                .filter { $0.membership == .none }
                .map { record -> SkyPhotoRecord in
                    var rewritten = record
                    rewritten.reviewChoice = .undecided
                    rewritten.updatedAt = input.date
                    return rewritten
                }
            return Self.realRecreated(input) + unrelated
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("関係なしの写真", "戻さない非該当"),
            "関係なしの記録も書く作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（利用者の決定の裏）：戻すときに、前の確認の選択を残す作りでは赤になる
    func testAfterRecreatePositiveControlReviewChoiceKeptFails() {
        let problems = afterRecreateChangedProblems { record, before in
            record.reviewChoice = before.reviewChoice
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("追加済みが全部残る", "ライブラリから消えた追加済み", "古い版・印あり", "判定し直された追加済み"),
            "前の選択を残す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：戻すときに、書き換えた時刻を変えない作りでは赤になる
    func testAfterRecreatePositiveControlUpdatedAtKeptFails() {
        let problems = afterRecreateChangedProblems { record, before in
            record.updatedAt = before.updatedAt
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.afterRecreateWrittenRows,
            "戻すときに時刻を変えない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（8.22）：確認待ちに戻さず、追加済みのまま選択と時刻だけを書く作りでは赤になる
    func testAfterRecreatePositiveControlMembershipKeptFails() {
        let problems = afterRecreateChangedProblems { record, before in
            record.membership = before.membership
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.afterRecreateWrittenRows,
            "追加済みのまま残す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：戻すときに、判定し直しの印を下ろす作りでは赤になる
    func testAfterRecreatePositiveControlRejudgeMarkClearedFails() {
        let problems = afterRecreateChangedProblems { record, _ in
            record.needsRejudge = false
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("古い版・印あり", "非該当の追加済み（自動）・高信頼度・古い版・印あり"),
            "戻すときに印を下ろす作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：戻すときに、判定の結果の高信頼度を落とす作りでは赤になる
    func testAfterRecreatePositiveControlHighConfidenceDroppedFails() {
        let problems = afterRecreateChangedProblems { record, _ in
            if case let .judged(classification, version) = record.outcome {
                record.outcome = .judged(SkyClassification(verdict: classification.verdict, isHighConfidence: false), version)
            }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("追加済みが全部残る", "古い版・印あり"),
            "戻すときに高信頼度を落とす作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（9.7）：空と保留の追加済みだけを戻し、非該当・未処理の追加済みを残す作りでは赤になる
    /// （前の記録の判定で絞る。タスク15.5 から非該当は保留で返るので、返った記録の判定で絞ると、非該当を残す作りにならない）
    func testAfterRecreatePositiveControlNonCandidateKeptFails() {
        let problems = afterRecreateProblems { input in
            let previous = SkyFixture.index(input.records)
            return Self.realRecreated(input).filter { record in
                guard case let .judged(classification, _)? = previous[record.id]?.outcome else {
                    return false
                }
                return classification.verdict != .nonSky
            }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("判定し直された追加済み", "非該当の追加済み（自動）・高信頼度・古い版・印あり"),
            "非該当・未処理の追加済みを残す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（15.5 の問2 の裏）：非該当の追加済みを、非該当のまま戻す作り（15.5 の前の形）では赤になる
    func testAfterRecreatePositiveControlNonSkyKeptFails() {
        let problems = afterRecreateChangedProblems { record, before in
            record.outcome = before.outcome
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("判定し直された追加済み", "非該当の追加済み（自動）・高信頼度・古い版・印あり"),
            "非該当のまま戻す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（タスク15.5）：未処理の追加済みも保留にする作り（判定できていない写真を候補に出す）では赤になる
    func testAfterRecreatePositiveControlPendingMadeHoldFails() {
        let problems = afterRecreateChangedProblems { record, _ in
            if case .pending = record.outcome {
                record.outcome = SkyFixture.judged(.hold)
            }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("判定し直された追加済み"),
            "未処理も保留にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（タスク15.5）：保留にした写真に、前の高信頼度を残す作りでは赤になる
    func testAfterRecreatePositiveControlNonSkyHighConfidenceKeptFails() {
        let problems = afterRecreateChangedProblems { record, before in
            record.outcome = Self.holdKeepingHighConfidence(record.outcome, before: before.outcome)
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("非該当の追加済み（自動）・高信頼度・古い版・印あり"),
            "保留に高信頼度を残す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（タスク15.5）：保留にした写真の版を、今の版に書き換える作り（次の再スキャンで判定し直さない）では赤になる
    func testAfterRecreatePositiveControlNonSkyVersionReplacedFails() {
        let problems = afterRecreateChangedProblems { record, before in
            record.outcome = Self.holdWithCurrentVersion(record.outcome, before: before.outcome)
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("非該当の追加済み（自動）・高信頼度・古い版・印あり"),
            "保留の版を今の版にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（タスク15.5）：アルバムと関係なしの非該当も、保留にして書く作り（外れの写真が全部候補に出る）では赤になる
    func testAfterRecreatePositiveControlUnrelatedNonSkyMadeHoldFails() {
        let problems = afterRecreateProblems { input in
            let unrelated = input.records
                .filter { $0.membership == .none && Self.isNonSky($0.outcome) }
                .map { record -> SkyPhotoRecord in
                    var rewritten = record
                    rewritten.outcome = SkyFixture.judged(.hold)
                    rewritten.updatedAt = input.date
                    return rewritten
                }
            return Self.realRecreated(input) + unrelated
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("戻さない非該当"),
            "関係なしの非該当も保留にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：今もある写真のうち記録の無い写真に、記録を作って書く作りでは赤になる
    func testAfterRecreatePositiveControlMissingRecordCreatedFails() {
        let problems = afterRecreateProblems { input in
            let recorded = Set(input.records.map(\.id))
            let created = input.existing
                .subtracting(recorded)
                .sorted { $0.rawValue < $1.rawValue }
                .map { id in
                    SkyPhotoRecord(
                        id: id,
                        outcome: .pending(.interrupted),
                        membership: .none,
                        reviewChoice: .undecided,
                        needsRejudge: false,
                        updatedAt: input.date
                    )
                }
            return Self.realRecreated(input) + created
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("今もある写真に記録の無い写真"),
            "記録の無い写真に記録を作る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：書き込む記録を重ねて返す作りでは赤になる（出力の件数の確かめが効いているかを見る）
    func testAfterRecreatePositiveControlDuplicatedFails() {
        let problems = afterRecreateProblems { input in
            let written = Self.realRecreated(input)
            return written + written
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.afterRecreateWrittenRows,
            "書き込む記録を重ねて返す作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 自動で加える写真を選ぶ（タスク 21.1・R9 の前半）

    /// 選ぶ表を、1 か所だけ壊した写しに流した破れ
    private func autoAddPickProblems(_ change: (inout SkyAutoAddReplica) -> Void) -> [String] {
        var replica = SkyAutoAddReplica()
        change(&replica)
        return SkyRuleTable.problems(SkyAutoAddPickTable.rows, replica.run)
    }

    /// 陽性対照（タスクの指定）：保留も返す作りでは赤になる
    func testAutoAddPlanPositiveControlHoldReturnedFails() {
        let problems = autoAddPickProblems { replica in
            replica.classificationAccepted = { ($0.verdict == .sky && $0.isHighConfidence) || $0.verdict == .hold }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("保留", "混ぜた並び"),
            "保留も返す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（タスクの指定）：除外も返す作りでは赤になる
    func testAutoAddPlanPositiveControlExcludedReturnedFails() {
        let problems = autoAddPickProblems { replica in
            replica.membershipAccepted = { $0 == .none || $0 == .excluded }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("除外", "混ぜた並び"),
            "除外も返す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：高信頼度を見ない（空なら返す）作りでは赤になる
    func testAutoAddPlanPositiveControlHighConfidenceIgnoredFails() {
        let problems = autoAddPickProblems { replica in
            replica.classificationAccepted = { $0.verdict == .sky }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("高信頼度でない空", "混ぜた並び"),
            "高信頼度を見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：判定の区分を見ない（高信頼度の印だけを見る）作りでは赤になる
    func testAutoAddPlanPositiveControlVerdictIgnoredFails() {
        let problems = autoAddPickProblems { replica in
            replica.classificationAccepted = { $0.isHighConfidence }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("保留", "非該当"),
            "判定の区分を見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：追加済み（手と自動）も返す作りでは赤になる
    func testAutoAddPlanPositiveControlAddedReturnedFails() {
        let problems = autoAddPickProblems { replica in
            replica.membershipAccepted = { $0 != .excluded }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("追加済み（手と自動）", "混ぜた並び"),
            "追加済みも返す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：確認の画面で外した選択を見ない作りでは赤になる（2026-12-23 の利用者の決定）
    func testAutoAddPlanPositiveControlDroppedIgnoredFails() {
        let problems = autoAddPickProblems { replica in
            replica.checksDropped = false
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("外した選択（未確定）", "混ぜた並び"),
            "外した選択を見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：判定し直しの印を見ない作りでは赤になる（2026-12-23 の利用者の決定）
    func testAutoAddPlanPositiveControlRejudgeMarkIgnoredFails() {
        let problems = autoAddPickProblems { replica in
            replica.checksRejudge = false
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("判定し直しの印", "混ぜた並び"),
            "判定し直しの印を見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：判定の版を見ない作りでは赤になる（2026-12-23 の利用者の決定）
    func testAutoAddPlanPositiveControlVersionIgnoredFails() {
        let problems = autoAddPickProblems { replica in
            replica.versionAccepted = { _, _ in true }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("ほかの版", "混ぜた並び"),
            "判定の版を見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：版を規則の版だけで比べる作りでは赤になる（Vision の版だけ違う記録を返す）
    func testAutoAddPlanPositiveControlRulesVersionOnlyComparedFails() {
        let problems = autoAddPickProblems { replica in
            replica.versionAccepted = { version, built in version.rulesVersion == built?.rulesVersion }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("ほかの版"),
            "版を規則の版だけで比べる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：識別子の順に並べ替える作りでは赤になる
    func testAutoAddPlanPositiveControlSortedFails() {
        let problems = autoAddPickProblems { replica in
            replica.sortsByID = true
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("高信頼度の空", "重なり", "混ぜた並び"),
            "識別子の順に並べ替える作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：重なった写真をそのまま残す作りでは赤になる
    func testAutoAddPlanPositiveControlDuplicatesKeptFails() {
        let problems = autoAddPickProblems { replica in
            replica.keepsDuplicates = true
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("重なり"),
            "重なった写真を残す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：未処理の記録も返す作りでは赤になる（2026-12-23 夜に、別のコミットで足した）
    /// - 混ぜた並びにも未処理の 7 番があるので、そこも赤になる
    func testAutoAddPlanPositiveControlPendingReturnedFails() {
        let problems = autoAddPickProblems { replica in
            replica.returnsPending = true
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("未処理（4 つの理由）", "混ぜた並び"),
            "未処理も返す作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 自動追加を止める条件（タスク 21.2・R9 の後半）

    /// 止める条件の表を、1 か所だけ壊した写しに流した破れ
    private func autoAddGateProblems(_ change: (inout SkyAutoAddReplica) -> Void) -> [String] {
        var replica = SkyAutoAddReplica()
        change(&replica)
        return SkyRuleTable.problems(SkyAutoAddGateTable.rows, replica.run)
    }

    /// 陽性対照（タスクの指定）：初回スキャンの結果も返す作りでは赤になる
    func testAutoAddPlanPositiveControlInitialScanReturnedFails() {
        let problems = autoAddGateProblems { replica in
            replica.kinds = [.diff, .initial]
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("初回スキャン"),
            "初回スキャンの結果も返す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：スキャンの種類を見ない作りでは赤になる
    func testAutoAddPlanPositiveControlKindIgnoredFails() {
        let problems = autoAddGateProblems { replica in
            replica.kinds = Set(SkyScanKind.allCases)
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("初回スキャン", "新しい写真の判定", "再スキャン"),
            "スキャンの種類を見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（タスクの指定）：アルバムが消えても返す作りでは赤になる
    func testAutoAddPlanPositiveControlMissingAlbumReturnedFails() {
        let problems = autoAddGateProblems { replica in
            replica.albumAccepted = { album in
                if case .unreadable = album { return false }
                return true
            }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("アルバムが見つからない"),
            "アルバムが消えても返す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：アルバムを読めなくても返す作りでは赤になる
    func testAutoAddPlanPositiveControlUnreadableAlbumReturnedFails() {
        let problems = autoAddGateProblems { replica in
            replica.albumAccepted = { album in
                if case .missing = album { return false }
                return true
            }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("アルバムが読めない"),
            "アルバムを読めなくても返す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：自動追加のトグルを見ない作りでは赤になる
    func testAutoAddPlanPositiveControlAutoAddToggleIgnoredFails() {
        let problems = autoAddGateProblems { replica in
            replica.checksAutoAddToggle = false
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("自動追加の OFF"),
            "自動追加のトグルを見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：本機能の ON・OFF を見ない作りでは赤になる（2026-12-23 に Claude が決めた条件）
    func testAutoAddPlanPositiveControlEnabledIgnoredFails() {
        let problems = autoAddGateProblems { replica in
            replica.checksEnabled = false
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("本機能の OFF"),
            "本機能の ON・OFF を見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：設定の値（トグルを出すか・offersAutoAdd）を見ない作りでは赤になる。
    /// 判定を組めなかった行は、記録の版が組んだ版（nil）と違うので、この作りでも止まる
    func testAutoAddPlanPositiveControlOfferIgnoredFails() {
        let problems = autoAddGateProblems { replica in
            replica.checksOffer = false
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("高信頼度の線なし", "確認の表示が出る", "確認の表示がまだ分からない", "空の面積だけの端末"),
            "設定の値を見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：アルバムにもう入っている写真を外す作りでは赤になる（中身は見ない・2026-12-23 に Claude が決めた）
    func testAutoAddPlanPositiveControlAlbumMembersDroppedFails() {
        let problems = autoAddGateProblems { replica in
            replica.dropsAlbumMembers = true
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("アルバムにもう入っている写真"),
            "アルバムにもう入っている写真を外す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：設定の値を見ず、組んだ版が無いときは版を比べない作りでは赤になる（2026-12-23 夜に、別のコミットで足した）
    /// - 判定を組めなかった行は、止める所が 2 つ重なっている（設定の値・版を比べる所）。片方だけ外しても、
    ///   もう片方で止まるので赤にならない。だから、この対照は 2 つとも外す
    /// - 設定の値を見ないので、設定の値の 4 行も赤になる
    func testAutoAddPlanPositiveControlNoBuiltVersionReturnedFails() {
        let problems = autoAddGateProblems { replica in
            replica.checksOffer = false
            replica.versionAccepted = { version, built in built == nil || version == built }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                "高信頼度の線なし", "確認の表示が出る", "確認の表示がまだ分からない", "空の面積だけの端末", "判定を組めなかった"
            ),
            "設定の値を見ず、組んだ版が無いときは版を比べない作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 差分で判定する写真（タスク 19.2・R8）

    /// 差分の表を、1 か所だけ壊した写しに流した破れ
    private func diffPlanProblems(_ change: (inout SkyDiffPlanReplica) -> Void) -> [String] {
        var replica = SkyDiffPlanReplica()
        change(&replica)
        return SkyRuleTable.problems(SkyDiffPlanTable.rows, replica.run)
    }

    /// 差分の表の、アルバムの変更が無い行の全部（いつも比べる作りの期待の破れ）
    private static let diffRowsWithoutAlbumChange = [
        "足された写真（記録なし）", "範囲の外の足された写真", "未処理（4 つの理由）", "窓の外の更新（同じ版）",
        "窓の中の更新だけ", "窓の中の更新でも、ほかの理由があれば判定", "更新の無い同じ版", "印の残る同じ版", "ほかの版",
        "消えた写真（記録あり）", "消えた写真（記録なし）", "消して戻した写真（今も範囲にある）", "消して戻した写真（除外でない）",
        "足されて消えた写真（今は無い）", "消して戻した写真（範囲の外・除外でない）",
        "範囲の外に出た写真の更新（非表示など）", "消えた除外の期限（30 日）", "また取れた除外（範囲にある）",
        "また取れた除外（範囲の外・今もある）", "足されたと消えたの両方に出て、取れない除外",
        "時刻を外すのと判定し直しの印の重なり", "範囲の外の書き換えの並び",
    ]

    /// 陽性対照（タスクの指定）：窓の中の更新も、判定し直す理由に数える作りでは赤になる
    func testDiffPlanPositiveControlInsideSelfWritesCountedFails() {
        let problems = diffPlanProblems { replica in
            replica.countsInsideSelfWrites = true
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("窓の中の更新だけ", "混ぜた並び"),
            "窓の中の更新も数える作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：窓の中の更新に出た写真を、ほかの理由があっても判定から外す作りでは赤になる
    func testDiffPlanPositiveControlInsideSelfWritesDroppedFails() {
        let problems = diffPlanProblems { replica in
            replica.dropsInsideSelfWrites = true
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("窓の中の更新でも、ほかの理由があれば判定"),
            "窓の中の更新に出た写真を外す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：未処理の写真を判定しない作りでは赤になる
    func testDiffPlanPositiveControlPendingDroppedFails() {
        let problems = diffPlanProblems { replica in
            replica.judgesPending = false
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                "未処理（4 つの理由）", "窓の中の更新でも、ほかの理由があれば判定", "更新の無い同じ版",
                "消えた写真（記録なし）", "消して戻した写真（今も範囲にある）", "時刻を外すのと判定し直しの印の重なり", "混ぜた並び"
            ),
            "未処理の写真を判定しない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：記録に無い写真（足された写真）を判定しない作りでは赤になる
    func testDiffPlanPositiveControlUnrecordedDroppedFails() {
        let problems = diffPlanProblems { replica in
            replica.judgesUnrecorded = false
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                "足された写真（記録なし）", "範囲の外の足された写真", "窓の中の更新でも、ほかの理由があれば判定", "ほかの版",
                "消えた写真（記録あり）", "消して戻した写真（除外でない）", "足されて消えた写真（今は無い）",
                "範囲の外に出た写真の更新（非表示など）", "時刻を外すのと判定し直しの印の重なり", "アルバムの変更", "混ぜた並び"
            ),
            "記録に無い写真を判定しない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：範囲を見ない（足された写真は、ライブラリに無くても判定する）作りでは赤になる
    func testDiffPlanPositiveControlLibraryIgnoredForInsertedFails() {
        let problems = diffPlanProblems { replica in
            replica.judgesInsertedOutsideLibrary = true
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                "範囲の外の足された写真", "足されて消えた写真（今は無い）", "足されたと消えたの両方に出て、取れない除外", "混ぜた並び"
            ),
            "範囲を見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：窓の外の更新を見ない作りでは赤になる
    func testDiffPlanPositiveControlUpdatedIgnoredFails() {
        let problems = diffPlanProblems { replica in
            replica.readsUpdated = false
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                "窓の外の更新（同じ版）", "窓の中の更新だけ", "時刻を外すのと判定し直しの印の重なり", "混ぜた並び"
            ),
            "窓の外の更新を見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：更新された写真を判定に入れても、印を立てない作りでは赤になる
    /// （印が無いと、取り出せなかった編集済みの写真が二度と判定されない・2026-12-24 の利用者の決定）
    func testDiffPlanPositiveControlMarkNotSetFails() {
        let problems = diffPlanProblems { replica in
            replica.marksUpdated = false
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                "窓の外の更新（同じ版）", "窓の中の更新だけ", "時刻を外すのと判定し直しの印の重なり", "混ぜた並び"
            ),
            "印を立てない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：判定し直しの印を見ない作りでは赤になる
    func testDiffPlanPositiveControlRejudgeMarkIgnoredFails() {
        let problems = diffPlanProblems { replica in
            replica.readsMark = false
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                "窓の中の更新でも、ほかの理由があれば判定", "印の残る同じ版", "時刻を外すのと判定し直しの印の重なり", "混ぜた並び"
            ),
            "判定し直しの印を見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：判定の版を見ない作りでは赤になる（ほかの版も判定し直し、印を立てる）
    func testDiffPlanPositiveControlVersionIgnoredFails() {
        let problems = diffPlanProblems { replica in
            replica.versionAccepted = { _, _ in true }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("ほかの版", "時刻を外すのと判定し直しの印の重なり", "混ぜた並び"),
            "判定の版を見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：版を規則の版だけで比べる作りでは赤になる（Vision の版だけ違う記録を判定し直す）
    func testDiffPlanPositiveControlRulesVersionOnlyComparedFails() {
        let problems = diffPlanProblems { replica in
            replica.versionAccepted = { version, current in version.rulesVersion == current.rulesVersion }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("ほかの版"),
            "版を規則の版だけで比べる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：今の版で判定済みの写真を、更新も印も無くても判定する作りでは赤になる（10.2）
    func testDiffPlanPositiveControlUnchangedJudgedIncludedFails() {
        let problems = diffPlanProblems { replica in
            replica.judgesAllSameVersion = true
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                "窓の中の更新だけ", "更新の無い同じ版", "消して戻した写真（今も範囲にある）", "消して戻した写真（除外でない）", "混ぜた並び"
            ),
            "更新の無い同じ版も判定する作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：足された写真を、今の版の記録があっても判定し直す理由に数える作りでは赤になる
    func testDiffPlanPositiveControlInsertedCountedFails() {
        let problems = diffPlanProblems { replica in
            replica.insertedIsReason = true
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("消して戻した写真（今も範囲にある）", "消して戻した写真（除外でない）"),
            "足された写真を理由に数える作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：消えた写真（除外のほか）を取り除かない作りでは赤になる（10.12）
    func testDiffPlanPositiveControlDeletedKeptFails() {
        let problems = diffPlanProblems { replica in
            replica.removesDeleted = false
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                "消えた写真（記録あり）", "足されて消えた写真（今は無い）", "消して戻した写真（範囲の外・除外でない）"
            ),
            "消えた写真を取り除かない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：今ライブラリにあるかを見ずに、消えた写真（除外のほか）を取り除く作りでは赤になる（消して戻した写真の記録を失う）
    func testDiffPlanPositiveControlLibraryIgnoredForRemovalFails() {
        let problems = diffPlanProblems { replica in
            replica.checksLibraryForRemoval = false
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("消して戻した写真（除外でない）"),
            "今あるかを見ずに取り除く作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（タスク 20.1）：今ある写真（existing）を見ずに、範囲だけで消えた写真（除外のほか）を取り除く作り
    /// （19.2 の形）では赤になる（範囲の外にだけ戻った写真の記録を失う）
    func testDiffPlanPositiveControlExistingIgnoredForRemovalFails() {
        let problems = diffPlanProblems { replica in
            replica.checksExistingForRemoval = false
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("消して戻した写真（範囲の外・除外でない）"),
            "範囲だけを見て取り除く作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：記録の無い消えた写真も、取り除く写真に入れる作りでは赤になる
    func testDiffPlanPositiveControlUnrecordedRemovedFails() {
        let problems = diffPlanProblems { replica in
            replica.removesUnrecorded = true
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("消えた写真（記録なし）", "混ぜた並び"),
            "記録の無い消えた写真も取り除く作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：ライブラリに無い写真の更新にも、印を立てる作りでは赤になる
    func testDiffPlanPositiveControlOutsideLibraryMarkedFails() {
        let problems = diffPlanProblems { replica in
            replica.marksOutsideLibrary = true
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("範囲の外に出た写真の更新（非表示など）", "混ぜた並び"),
            "ライブラリに無い写真にも印を立てる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：判定する写真と印の記録を、識別子の順に並べ替える作りでは赤になる
    func testDiffPlanPositiveControlSortedFails() {
        let problems = diffPlanProblems { replica in
            replica.sortsByID = true
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                "足された写真（記録なし）", "範囲の外の足された写真", "未処理（4 つの理由）", "窓の外の更新（同じ版）",
                "窓の中の更新でも、ほかの理由があれば判定", "印の残る同じ版", "時刻を外すのと判定し直しの印の重なり",
                "範囲の外の書き換えの並び", "混ぜた並び"
            ),
            "識別子の順に並べ替える作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：アルバムの変更を見ない（比べない）作りでは赤になる
    func testDiffPlanPositiveControlAlbumChangeIgnoredFails() {
        let problems = diffPlanProblems { replica in
            replica.reconciles = { _ in false }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("アルバムの変更", "混ぜた並び"),
            "アルバムの変更を見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：アルバムの変更が無くても、いつも比べる作りでは赤になる
    func testDiffPlanPositiveControlAlwaysReconcileFails() {
        let problems = diffPlanProblems { replica in
            replica.reconciles = { _ in true }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.diffRowsWithoutAlbumChange.map { "\($0)：期待と違う" },
            "いつも比べる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：印を立てた記録の時刻を変えない作りでは赤になる
    func testDiffPlanPositiveControlMarkUpdatedAtKeptFails() {
        let problems = diffPlanProblems { replica in
            replica.touchesUpdatedAt = false
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("窓の外の更新（同じ版）", "窓の中の更新だけ", "混ぜた並び"),
            "印の記録の時刻を変えない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：印を立てるとき、アルバムとの関係を無しに戻す作りでは赤になる（10.10）
    func testDiffPlanPositiveControlMarkResetsMembershipFails() {
        let problems = diffPlanProblems { replica in
            replica.resetsMembershipOnMark = true
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("窓の外の更新（同じ版）", "時刻を外すのと判定し直しの印の重なり"),
            "印を立てるとき関係を戻す作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 取れなくなった除外の写真（タスク 18.2・R12・9.15・9.16）

    /// 陽性対照（9.15 の決定の裏）：消えた除外も、ほかの写真と同じくすぐ取り除く作り（18.2 の前の形）では赤になる
    func testDiffPlanPositiveControlExclusionRemovedAtOnceFails() {
        let problems = diffPlanProblems { replica in
            replica.keepsExclusions = false
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                "消えた写真（記録あり）", "消えた除外の期限（30 日）", "また取れた除外（範囲にある）",
                "また取れた除外（範囲の外・今もある）", "足されたと消えたの両方に出て、取れない除外",
                "時刻を外すのと判定し直しの印の重なり", "範囲の外の書き換えの並び", "混ぜた並び"
            ),
            "消えた除外をすぐ取り除く作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：除外でない写真も、時刻を付けて残す作りでは赤になる（9.9・10.12）
    func testDiffPlanPositiveControlAllKeptLikeExclusionsFails() {
        let problems = diffPlanProblems { replica in
            replica.treatsAllAsExclusions = true
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                "消えた写真（記録あり）", "足されて消えた写真（今は無い）", "消して戻した写真（範囲の外・除外でない）"
            ),
            "除外でない写真も残す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：消えた除外に時刻を付けない作り（いつまでも取り除けない）では赤になる
    func testDiffPlanPositiveControlDeletionNotNoticedFails() {
        let problems = diffPlanProblems { replica in
            replica.noticesDeletion = false
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("消えた写真（記録あり）", "範囲の外の書き換えの並び", "混ぜた並び"),
            "消えた除外に時刻を付けない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：また消えたと出たら時刻を付け直す作り（期限が延び続ける）では赤になる
    func testDiffPlanPositiveControlDeletionNoticeRenewedFails() {
        let problems = diffPlanProblems { replica in
            replica.renewsNotice = true
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("消えた除外の期限（30 日）"),
            "時刻を付け直す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：30 日を過ぎても取り除かない作りでは赤になる（9.16）
    func testDiffPlanPositiveControlExclusionNeverExpiresFails() {
        let problems = diffPlanProblems { replica in
            replica.isExpired = { _ in false }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("消えた除外の期限（30 日）"),
            "30 日を過ぎても取り除かない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：ちょうど 30 日では取り除かない作りでは赤になる（「30 日たっても」はちょうどを含む）
    func testDiffPlanPositiveControlExactly30DaysKeptFails() {
        let problems = diffPlanProblems { replica in
            replica.isExpired = { $0 > 2_592_000 }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("消えた除外の期限（30 日）"),
            "ちょうど 30 日を残す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：1 秒早く取り除く作りでは赤になる
    func testDiffPlanPositiveControlExpiredOneSecondEarlyFails() {
        let problems = diffPlanProblems { replica in
            replica.isExpired = { $0 >= 2_591_999 }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("消えた除外の期限（30 日）"),
            "1 秒早く取り除く作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：期限を、その回に消えたと出た写真だけで見る作りでは赤になる（消えたと出るのは 1 回だけなので、取り除けない）
    func testDiffPlanPositiveControlExpiryOnlyForDeletedFails() {
        let problems = diffPlanProblems { replica in
            replica.expiresOnlyDeleted = true
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("消えた除外の期限（30 日）"),
            "消えたと出た写真だけで期限を見る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：取れるようになったかを見ずに、30 日を過ぎた除外を取り除く作りでは赤になる（戻した写真が候補にまた出る）
    func testDiffPlanPositiveControlReturnIgnoredForExpiryFails() {
        let problems = diffPlanProblems { replica in
            replica.checksReturnBeforeExpiry = false
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                "また取れた除外（範囲にある）", "また取れた除外（範囲の外・今もある）", "足されたと消えたの両方に出て、取れない除外"
            ),
            "取れるかを見ずに取り除く作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：また取れても時刻を外さない作りでは赤になる（次に非表示にすると、前の時刻で取り除かれる）
    func testDiffPlanPositiveControlNoticeKeptAfterReturnFails() {
        let problems = diffPlanProblems { replica in
            replica.clearsOnReturn = false
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.diffRowsWithReturned.map { "\($0)：期待と違う" },
            "また取れても時刻を外さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：時刻を外すときに、除外も外す作りでは赤になる（9.15）
    func testDiffPlanPositiveControlExclusionLostOnReturnFails() {
        let problems = diffPlanProblems { replica in
            replica.resetsMembershipOnReturn = true
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.diffRowsWithReturned.map { "\($0)：期待と違う" },
            "時刻を外すときに除外も外す作りでは確かめが失敗するはず"
        )
    }

    /// 差分の表の、時刻を外す写真がある行
    private static let diffRowsWithReturned = [
        "また取れた除外（範囲にある）", "また取れた除外（範囲の外・今もある）", "足されたと消えたの両方に出て、取れない除外",
        "時刻を外すのと判定し直しの印の重なり", "範囲の外の書き換えの並び",
    ]

    /// 陽性対照：取れるかを範囲だけで見る作りでは赤になる（範囲の外に今もある除外を、取れないと読む）
    func testDiffPlanPositiveControlReturnByLibraryOnlyFails() {
        let problems = diffPlanProblems { replica in
            replica.checksExistingForReturn = false
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("また取れた除外（範囲の外・今もある）", "範囲の外の書き換えの並び"),
            "取れるかを範囲だけで見る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：取れるかを今ある写真だけで見る作りでは赤になる（渡し忘れた、範囲にある除外を取り除く）
    func testDiffPlanPositiveControlReturnByExistingOnlyFails() {
        let problems = diffPlanProblems { replica in
            replica.checksLibraryForReturn = false
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("また取れた除外（範囲にある）"),
            "取れるかを今ある写真だけで見る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（2026-12-25 の利用者の決定の裏）：両方に出た除外を、消えたほうに読む作りでは赤になる
    func testDiffPlanPositiveControlInsertedIgnoredForExclusionFails() {
        let problems = diffPlanProblems { replica in
            replica.readsInsertedForExclusion = false
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("足されたと消えたの両方に出て、取れない除外"),
            "両方に出た除外を消えたと読む作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：同じ写真の書き換え（印と時刻）を 2 件に分ける作りでは赤になる（後の 1 件が、前の 1 件を消す）
    func testDiffPlanPositiveControlRewriteSplitFails() {
        let problems = diffPlanProblems { replica in
            replica.splitsRewrites = true
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("時刻を外すのと判定し直しの印の重なり"),
            "書き換えを 2 件に分ける作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：消えたと分かった時刻を書き換えても、記録を書き換えた時刻を変えない作りでは赤になる
    func testDiffPlanPositiveControlNoticeUpdatedAtKeptFails() {
        let problems = diffPlanProblems { replica in
            replica.touchesUpdatedAtOnNotice = false
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("消えた写真（記録あり）")
                + Self.diffRowsWithReturned.map { "\($0)：期待と違う" }
                + Self.broken("混ぜた並び"),
            "書き換えた時刻を変えない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：範囲の外の写真の書き換えを、先に並べる作りでは赤になる
    func testDiffPlanPositiveControlOutsideRewritesFirstFails() {
        let problems = diffPlanProblems { replica in
            replica.outsideRewritesFirst = true
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("範囲の外の書き換えの並び", "混ぜた並び"),
            "範囲の外の書き換えを先に並べる作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 履歴が使えないときの全件の突き合わせ（タスク 19.3・6.5・10.12）

    /// 全件の突き合わせの表を、1 か所だけ壊した写しに流した破れ
    private func fullResyncPlanProblems(_ change: (inout SkyFullResyncPlanReplica) -> Void) -> [String] {
        var replica = SkyFullResyncPlanReplica()
        change(&replica)
        return SkyRuleTable.problems(SkyFullResyncPlanTable.rows, replica.run)
    }

    /// 全件の突き合わせの表の、消えた写真（除外でない・記録あり）がある行
    private static let fullResyncRowsWithVanished = [
        "消えた写真（関係なし）", "消えた追加済み（除外にしない）", "消えた未処理・ほかの版・印あり", "混ぜた並び",
        "全部消えた（範囲も今ある写真も空）",
    ]

    /// 陽性対照（9.15 の決定の裏）：取れない除外も取り除く作り（18.2 の前の形）では赤になる
    func testFullResyncPlanPositiveControlExclusionRemovedFails() {
        let problems = fullResyncPlanProblems { replica in
            replica.removesExclusions = true
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("消えた除外", "また取れた除外", "混ぜた並び", "全部消えた（範囲も今ある写真も空）"),
            "取れない除外も取り除く作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：取れない除外に、消えたと分かった時刻を付ける作りでは赤になる（非表示の写真まで 30 日で消える・R12）
    func testFullResyncPlanPositiveControlMissingExclusionNoticedFails() {
        let problems = fullResyncPlanProblems { replica in
            replica.noticesMissingExclusions = true
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("消えた除外", "混ぜた並び", "全部消えた（範囲も今ある写真も空）"),
            "取れない除外に時刻を付ける作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：30 日を過ぎた除外を、全件の突き合わせで取り除く作りでは赤になる（期限は差分だけで見る・R12）
    func testFullResyncPlanPositiveControlExclusionExpiredFails() {
        let problems = fullResyncPlanProblems { replica in
            replica.expiresExclusions = true
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("また取れた除外"),
            "30 日を過ぎた除外を取り除く作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：また取れた除外の時刻を外さない作りでは赤になる
    func testFullResyncPlanPositiveControlNoticeKeptAfterReturnFails() {
        let problems = fullResyncPlanProblems { replica in
            replica.returned = { _, _ in false }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("また取れた除外"),
            "また取れても時刻を外さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：取れるかを見ずに、除外の時刻を全部外す作りでは赤になる（消えた写真の期限が無くなる）
    func testFullResyncPlanPositiveControlNoticeAlwaysClearedFails() {
        let problems = fullResyncPlanProblems { replica in
            replica.returned = { _, _ in true }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("また取れた除外"),
            "取れるかを見ずに時刻を外す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：取れるかを範囲だけで見る作りでは赤になる
    func testFullResyncPlanPositiveControlReturnByLibraryOnlyFails() {
        let problems = fullResyncPlanProblems { replica in
            replica.returned = { inLibrary, _ in inLibrary }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("また取れた除外"),
            "取れるかを範囲だけで見る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：取れるかを今ある写真だけで見る作りでは赤になる
    func testFullResyncPlanPositiveControlReturnByExistingOnlyFails() {
        let problems = fullResyncPlanProblems { replica in
            replica.returned = { _, exists in exists }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("また取れた除外"),
            "取れるかを今ある写真だけで見る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：時刻を外しても、記録を書き換えた時刻を変えない作りでは赤になる
    func testFullResyncPlanPositiveControlNoticeUpdatedAtKeptFails() {
        let problems = fullResyncPlanProblems { replica in
            replica.touchesUpdatedAt = false
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("また取れた除外"),
            "書き換えた時刻を変えない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（タスクの指定）：消えた写真を取り除かず、除外にした記録を返す作りでは赤になる（10.12）
    /// - 除外にした記録は toMark に返す（全件の突き合わせの計画で、記録を書き換えて返す欄はそこだけのため）。
    ///   消えた写真のある行は、どれも toMark は空を期待するので赤になる
    func testFullResyncPlanPositiveControlVanishedExcludedFails() {
        let problems = fullResyncPlanProblems { replica in
            replica.excludesVanished = true
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.fullResyncRowsWithVanished.map { "\($0)：期待と違う" },
            "消えた写真を除外にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：消えた写真を記録に残す（取り除かない）作りでは赤になる
    func testFullResyncPlanPositiveControlVanishedKeptFails() {
        let problems = fullResyncPlanProblems { replica in
            replica.removesVanished = false
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.fullResyncRowsWithVanished.map { "\($0)：期待と違う" },
            "消えた写真を残す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：今ある写真（existing）を見ず、記録のうち範囲に無い写真を全部取り除く作りでは赤になる
    /// （範囲の外にあるだけの写真の除外まで消える・9.8）
    func testFullResyncPlanPositiveControlExistingIgnoredFails() {
        let problems = fullResyncPlanProblems { replica in
            replica.checksExisting = false
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                "範囲の外にあるだけの写真（スクリーンショットなど）", "今ある写真にあって、記録の無い写真", "混ぜた並び"
            ),
            "今ある写真を見ずに取り除く作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：範囲（library）を見ず、記録のうち今ある写真に無い写真を全部取り除く作りでは赤になる
    func testFullResyncPlanPositiveControlLibraryIgnoredForRemovalFails() {
        let problems = fullResyncPlanProblems { replica in
            replica.checksLibrary = false
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("範囲にあって、今ある写真に渡し忘れた写真"),
            "範囲を見ずに取り除く作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：未処理の写真を判定しない作りでは赤になる（6.5）
    func testFullResyncPlanPositiveControlPendingDroppedFails() {
        let problems = fullResyncPlanProblems { replica in
            replica.judgesPending = false
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("未処理（4 つの理由）", "範囲にあって、今ある写真に渡し忘れた写真", "混ぜた並び"),
            "未処理の写真を判定しない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：記録に無い写真（足された写真）を判定しない作りでは赤になる
    func testFullResyncPlanPositiveControlUnrecordedDroppedFails() {
        let problems = fullResyncPlanProblems { replica in
            replica.judgesUnrecorded = false
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                "足された写真（記録なし）", "今の版で印なし（期限切れの間の編集は拾わない）", "ほかの版",
                "消えた写真（関係なし）", "消えた追加済み（除外にしない）", "消えた除外", "また取れた除外", "消えた未処理・ほかの版・印あり",
                "範囲の外にあるだけの写真（スクリーンショットなど）", "今ある写真にあって、記録の無い写真", "混ぜた並び", "記録が空"
            ),
            "記録に無い写真を判定しない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：今の版で印のある写真を判定しない作り（タスクの文を字のとおりに読み、足された写真と未処理だけを判定する）では赤になる
    func testFullResyncPlanPositiveControlRejudgeMarkIgnoredFails() {
        let problems = fullResyncPlanProblems { replica in
            replica.readsMark = false
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("今の版で印あり（印は立て直さない）", "混ぜた並び"),
            "今の版で印のある写真を判定しない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：今の版で判定済みの写真を、印が無くても全部判定する作りでは赤になる（既知の制約を越えて判定し直す）
    func testFullResyncPlanPositiveControlUnmarkedJudgedIncludedFails() {
        let problems = fullResyncPlanProblems { replica in
            replica.judgesAllSameVersion = true
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                "足された写真（記録なし）", "今の版で印なし（期限切れの間の編集は拾わない）", "また取れた除外",
                "範囲にあって、今ある写真に渡し忘れた写真", "混ぜた並び"
            ),
            "今の版の判定済みを全部判定する作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：ほかの版で判定した写真も判定する作り（再スキャンの対象の決め方）では赤になる（10.6）
    func testFullResyncPlanPositiveControlOtherVersionJudgedFails() {
        let problems = fullResyncPlanProblems { replica in
            replica.judgesOtherVersions = true
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("ほかの版", "また取れた除外", "混ぜた並び"),
            "ほかの版も判定する作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：版を規則の版だけで比べる作りでは赤になる（Vision の版だけ違う、印のある記録を判定する）
    func testFullResyncPlanPositiveControlRulesVersionOnlyComparedFails() {
        let problems = fullResyncPlanProblems { replica in
            replica.versionAccepted = { version, current in version.rulesVersion == current.rulesVersion }
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("ほかの版"),
            "版を規則の版だけで比べる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：範囲の外の、今ある写真（existing にあって library に無い写真）も判定する作りでは赤になる
    func testFullResyncPlanPositiveControlExistingOutsideLibraryJudgedFails() {
        let problems = fullResyncPlanProblems { replica in
            replica.judgesExistingOutsideLibrary = true
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                "範囲の外にあるだけの写真（スクリーンショットなど）", "今ある写真にあって、記録の無い写真", "混ぜた並び"
            ),
            "範囲の外の今ある写真も判定する作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：判定する写真を、識別子の順に並べ替える作りでは赤になる
    func testFullResyncPlanPositiveControlSortedFails() {
        let problems = fullResyncPlanProblems { replica in
            replica.sortsByID = true
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                "足された写真（記録なし）", "未処理（4 つの理由）", "今の版で印あり（印は立て直さない）", "混ぜた並び", "記録が空"
            ),
            "識別子の順に並べ替える作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：印のある記録を、toMark に入れ直す作りでは赤になる
    func testFullResyncPlanPositiveControlRejudgeRemarkedFails() {
        let problems = fullResyncPlanProblems { replica in
            replica.remarksRejudge = true
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken("今の版で印あり（印は立て直さない）", "混ぜた並び"),
            "印のある記録を入れ直す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：アルバムの中身を比べない作りでは赤になる（9.6）
    /// - 表のどの行も比べるのを期待するので、全部の行が赤になる。この対照は、行の中身の確かめには数えない
    func testFullResyncPlanPositiveControlNoReconcileFails() {
        let problems = fullResyncPlanProblems { replica in
            replica.reconciles = false
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: SkyFullResyncPlanTable.rows.map { "\($0.label)：期待と違う" },
            "アルバムの中身を比べない作りでは確かめが失敗するはず"
        )
    }
}

// MARK: - 自動で加える写真の、壊せる写し（タスク 21.1・21.2）

/// autoAddPlan と同じ決め方を、1 か所ずつ差し替えられる形で組んだ写し（何も変えなければ本物と同じ決め方）
///
/// - 写しが本物と同じかは、本物を同じ表に流す testAutoAddPlanPickHolds・testAutoAddPlanGateHolds と、
///   陽性対照の「壊した所の行だけが赤」で見る（写しが本物とずれていれば、壊していない行も赤になる）
private struct SkyAutoAddReplica {
    /// 返してよいスキャンの種類
    var kinds: Set<SkyScanKind> = [.diff]
    /// 本機能の ON・OFF を見るか
    var checksEnabled = true
    /// 自動追加のトグルを見るか
    var checksAutoAddToggle = true
    /// 設定の値（offersAutoAdd）を見るか
    var checksOffer = true
    /// 返してよいアルバムの様子
    var albumAccepted: (SkyAlbumObservation) -> Bool = { album in
        if case .present = album { return true }
        return false
    }

    /// 返してよい判定
    var classificationAccepted: (SkyClassification) -> Bool = { $0.verdict == .sky && $0.isHighConfidence }
    /// 返してよいアルバムとの関係
    var membershipAccepted: (SkyAlbumMembership) -> Bool = { $0 == .none }
    /// 外した選択を見るか
    var checksDropped = true
    /// 判定し直しの印を見るか
    var checksRejudge = true
    /// 返してよい版（記録の版・組んだ版）
    var versionAccepted: (SkyClassifierVersion, SkyClassifierVersion?) -> Bool = { $0 == $1 }
    /// 識別子の順に並べ替えるか
    var sortsByID = false
    /// 重なった写真を残すか
    var keepsDuplicates = false
    /// アルバムにもう入っている写真を外すか
    var dropsAlbumMembers = false
    /// 未処理の記録も返すか（返すときも、アルバムとの関係・外した選択・判定し直しの印は見る。判定と版は未処理には無い）
    var returnsPending = false

    /// 写しの決め方で、自動で加える写真を返す
    func run(_ input: SkyAutoAddInput) -> [SkyPhotoID] {
        guard kinds.contains(input.kind) else { return [] }
        if checksEnabled, !input.settings.isEnabled { return [] }
        if checksAutoAddToggle, !input.settings.isAutoAddEnabled { return [] }
        if checksOffer, !input.configuration.offersAutoAdd(builtVersion: input.builtVersion) { return [] }
        guard albumAccepted(input.album) else { return [] }
        var members: Set<SkyPhotoID> = []
        if dropsAlbumMembers, case let .present(snapshot) = input.album {
            members = snapshot.memberIDs
        }
        var seen: Set<SkyPhotoID> = []
        var picked: [SkyPhotoID] = []
        for record in input.judged {
            // 判定の区分と版を見るのは、判定した記録だけ。未処理の記録は returnsPending のときだけ通す
            let outcomeAccepted: Bool = switch record.outcome {
            case let .judged(classification, version):
                classificationAccepted(classification) && versionAccepted(version, input.builtVersion)
            case .pending:
                returnsPending
            }
            guard outcomeAccepted,
                  membershipAccepted(record.membership),
                  !(checksDropped && record.reviewChoice == .dropped),
                  !(checksRejudge && record.needsRejudge),
                  !members.contains(record.id)
            else { continue }
            if keepsDuplicates || seen.insert(record.id).inserted {
                picked.append(record.id)
            }
        }
        return sortsByID ? picked.sorted { $0.rawValue < $1.rawValue } : picked
    }
}

// MARK: - 差分で判定する写真の、壊せる写し（タスク 19.2）

/// diffPlan と同じ決め方を、1 か所ずつ差し替えられる形で組んだ写し（何も変えなければ本物と同じ決め方）
///
/// - 写しが本物と同じかは、本物を同じ表に流す testDiffPlanHolds と、陽性対照の「壊した所の行だけが赤」で見る
///   （写しが本物とずれていれば、壊していない行も赤になる）
private struct SkyDiffPlanReplica {
    /// 窓の中の更新も、判定し直す理由に数えるか
    var countsInsideSelfWrites = false
    /// 窓の中の更新に出た写真を、判定する写真から外すか
    var dropsInsideSelfWrites = false
    /// 未処理の写真を判定するか
    var judgesPending = true
    /// 記録に無い写真を判定するか
    var judgesUnrecorded = true
    /// 足された写真を、ライブラリに無くても判定するか（識別子の順で後ろに足す）
    var judgesInsertedOutsideLibrary = false
    /// 窓の外の更新を読むか
    var readsUpdated = true
    /// 理由のある写真に印を立てるか（判定にはどちらでも入れる）
    var marksUpdated = true
    /// 判定し直しの印を読むか
    var readsMark = true
    /// 判定し直してよい版（記録の版・今の版）
    var versionAccepted: (SkyClassifierVersion, SkyClassifierVersion) -> Bool = { $0 == $1 }
    /// 今の版の判定済みを、理由が無くても判定するか
    var judgesAllSameVersion = false
    /// 足された写真も、判定し直す理由に数えるか
    var insertedIsReason = false
    /// 消えた写真（除外のほか）を取り除くか
    var removesDeleted = true
    /// 取り除く前に、今ライブラリにあるかを見るか
    var checksLibraryForRemoval = true
    /// 取り除く前に、今ある写真（existing）にあるかを見るか（タスク 20.1）
    var checksExistingForRemoval = true
    /// 記録の無い消えた写真も取り除くか
    var removesUnrecorded = false
    /// ライブラリに無い写真の更新にも、印を立てるか（識別子の順で後ろに足す）
    var marksOutsideLibrary = false
    /// 判定する写真と印の記録を、識別子の順に並べ替えるか
    var sortsByID = false
    /// アルバムの中身を比べるか
    var reconciles: (SkyLibraryChanges) -> Bool = { !$0.changedAlbums.isEmpty }
    /// 印を立てた記録の時刻を変えるか
    var touchesUpdatedAt = true
    /// 印を立てるとき、アルバムとの関係を無しに戻すか
    var resetsMembershipOnMark = false

    // 取れなくなった除外の写真（R12）
    /// 除外を、ほかの写真と分けて残すか（分けなければ、消えたらすぐ取り除き、時刻も見ない）
    var keepsExclusions = true
    /// 除外でない写真も、除外と同じく残すか
    var treatsAllAsExclusions = false
    /// 消えたと出た除外に時刻を付けるか
    var noticesDeletion = true
    /// もう時刻のある除外にも、付け直すか
    var renewsNotice = false
    /// 消えたと分かってからの秒数で、期限を過ぎたか
    var isExpired: (TimeInterval) -> Bool = { $0 >= 2_592_000 }
    /// 期限を、その回に消えたと出た写真だけで見るか
    var expiresOnlyDeleted = false
    /// 期限より先に、取れるようになったかを見るか
    var checksReturnBeforeExpiry = true
    /// また取れたら時刻を外すか
    var clearsOnReturn = true
    /// 時刻を外すとき、アルバムとの関係を無しに戻すか
    var resetsMembershipOnReturn = false
    /// 取れるかを、今ある写真（existing）で見るか
    var checksExistingForReturn = true
    /// 取れるかを、範囲（library）で見るか
    var checksLibraryForReturn = true
    /// 足されたと出た除外を、取れたのと同じに扱うか
    var readsInsertedForExclusion = true
    /// 同じ写真の、印を立てる書き換えと時刻の書き換えを、2 件に分けるか
    var splitsRewrites = false
    /// 時刻を付け外しした記録の、書き換えた時刻を変えるか
    var touchesUpdatedAtOnNotice = true
    /// 範囲の外の写真の書き換えを、範囲の写真より先に並べるか
    var outsideRewritesFirst = false

    /// 除外の写真にすること
    private enum ExclusionStep {
        case keep, notice, clear, remove
    }

    /// 除外として残す記録か
    private func isKeptAsExclusion(_ record: SkyPhotoRecord) -> Bool {
        keepsExclusions && (treatsAllAsExclusions || record.membership == .excluded)
    }

    /// 1 枚の除外にすることを決める（除外として残さない記録は keep）
    private func exclusionStep(
        _ record: SkyPhotoRecord,
        input: SkyDiffPlanInput,
        inLibrary: Set<SkyPhotoID>
    ) -> ExclusionStep {
        guard isKeptAsExclusion(record) else { return .keep }
        let isDeleted = input.changes.deleted.contains(record.id)
        let expired = record.deletionNoticedAt.map { isExpired(input.date.timeIntervalSince($0)) } ?? false
        if !checksReturnBeforeExpiry, expired { return .remove }
        let isBack = (checksExistingForReturn && input.existing.contains(record.id))
            || (checksLibraryForReturn && inLibrary.contains(record.id))
            || (readsInsertedForExclusion && input.changes.inserted.contains(record.id))
        if isBack {
            return clearsOnReturn && record.deletionNoticedAt != nil ? .clear : .keep
        }
        if expired, !expiresOnlyDeleted || isDeleted { return .remove }
        let canNotice = record.deletionNoticedAt == nil || renewsNotice
        return noticesDeletion && isDeleted && canNotice ? .notice : .keep
    }

    /// 時刻を付けた、または外した記録（ほかの書き換えの後の記録に重ねる）
    private func rewritten(_ record: SkyPhotoRecord, step: ExclusionStep, input: SkyDiffPlanInput) -> SkyPhotoRecord {
        var rewritten = record
        rewritten.deletionNoticedAt = step == .notice ? input.date : nil
        if touchesUpdatedAtOnNotice {
            rewritten.updatedAt = input.date
        }
        if step == .clear, resetsMembershipOnReturn {
            rewritten.membership = .none
        }
        return rewritten
    }

    /// 理由のある、今の版で印の無い判定済みの記録か
    private func markable(_ record: SkyPhotoRecord, input: SkyDiffPlanInput, reasons: Set<SkyPhotoID>) -> Bool {
        guard case let .judged(_, version) = record.outcome, versionAccepted(version, input.version) else {
            return false
        }
        return !(readsMark && record.needsRejudge) && reasons.contains(record.id)
    }

    /// 印を立てた記録
    private func marked(_ record: SkyPhotoRecord, input: SkyDiffPlanInput) -> SkyPhotoRecord {
        var marked = record
        marked.needsRejudge = true
        if touchesUpdatedAt {
            marked.updatedAt = input.date
        }
        if resetsMembershipOnMark {
            marked.membership = .none
        }
        return marked
    }

    /// 写しの決め方で、差分の計画を返す
    func run(_ input: SkyDiffPlanInput) -> SkyDiffPlan {
        let changes = input.changes
        var reasons: Set<SkyPhotoID> = readsUpdated ? changes.updated : []
        if countsInsideSelfWrites {
            reasons.formUnion(changes.updatedInsideSelfWrites)
        }
        if insertedIsReason {
            reasons.formUnion(changes.inserted)
        }
        let inLibrary = Set(input.library)
        var judge: [SkyPhotoID] = []
        var mark: [SkyPhotoRecord] = []
        var expired: Set<SkyPhotoID> = []
        for id in input.library {
            guard let record = input.records[id] else {
                if judgesUnrecorded {
                    judge.append(id)
                }
                continue
            }
            // 印を立てた記録（立てないなら nil）
            var markedRecord: SkyPhotoRecord?
            switch record.outcome {
            case .pending:
                if judgesPending {
                    judge.append(id)
                }
            case let .judged(_, version) where versionAccepted(version, input.version):
                if readsMark, record.needsRejudge {
                    judge.append(id)
                } else if reasons.contains(id) {
                    if marksUpdated {
                        markedRecord = marked(record, input: input)
                    }
                    judge.append(id)
                } else if judgesAllSameVersion {
                    judge.append(id)
                }
            case .judged:
                break
            }
            let step = exclusionStep(record, input: input, inLibrary: inLibrary)
            switch step {
            case .keep, .remove:
                if let markedRecord {
                    mark.append(markedRecord)
                }
                if step == .remove {
                    expired.insert(id)
                }
            case .notice, .clear:
                if splitsRewrites, let markedRecord {
                    mark.append(markedRecord)
                    mark.append(rewritten(record, step: step, input: input))
                } else {
                    mark.append(rewritten(markedRecord ?? record, step: step, input: input))
                }
            }
        }
        // 範囲の外の除外（識別子の順）
        var outside: [SkyPhotoRecord] = []
        for record in input.records.values.sorted(by: { $0.id.rawValue < $1.id.rawValue }) where !inLibrary.contains(record.id) {
            let step = exclusionStep(record, input: input, inLibrary: inLibrary)
            switch step {
            case .keep:
                break
            case .remove:
                expired.insert(record.id)
            case .notice, .clear:
                outside.append(rewritten(record, step: step, input: input))
            }
        }
        mark = outsideRewritesFirst ? outside + mark : mark + outside
        if judgesInsertedOutsideLibrary {
            judge += changes.inserted.subtracting(inLibrary).sorted { $0.rawValue < $1.rawValue }
        }
        if marksOutsideLibrary {
            mark += reasons.subtracting(inLibrary)
                .compactMap { input.records[$0] }
                .filter { markable($0, input: input, reasons: reasons) }
                .sorted { $0.id.rawValue < $1.id.rawValue }
                .map { marked($0, input: input) }
        }
        if dropsInsideSelfWrites {
            judge.removeAll { changes.updatedInsideSelfWrites.contains($0) }
        }
        // 除外のほかの消えた写真（除外は、上で決めた期限切れだけを取り除く）
        let removedAtOnce: Set<SkyPhotoID> = if removesDeleted {
            changes.deleted.filter { id in
                let record = input.records[id]
                return (removesUnrecorded || record != nil)
                    && !(record.map(isKeptAsExclusion) ?? false)
                    && !(checksLibraryForRemoval && inLibrary.contains(id))
                    && !(checksExistingForRemoval && input.existing.contains(id))
            }
        } else {
            []
        }
        let remove = removedAtOnce.union(expired)
        if sortsByID {
            judge.sort { $0.rawValue < $1.rawValue }
            mark.sort { $0.id.rawValue < $1.id.rawValue }
        }
        return SkyDiffPlan(toJudge: judge, toMark: mark, toRemove: remove, shouldReconcile: reconciles(changes))
    }
}

// MARK: - 全件の突き合わせの、壊せる写し（タスク 19.3）

/// fullResyncPlan と同じ決め方を、1 か所ずつ差し替えられる形で組んだ写し（何も変えなければ本物と同じ決め方）
///
/// - 本物は判定する写真を scanTargets で決めるが、写しは scanTargets を呼ばずに自分で絞る（呼ぶと判定の側を壊せないため）
/// - 写しが本物と同じかは、本物を同じ表に流す testFullResyncPlanHolds と、陽性対照の「壊した所の行だけが赤」で見る
///   （写しが本物とずれていれば、壊していない行も赤になる）
private struct SkyFullResyncPlanReplica {
    /// 記録に無い写真を判定するか
    var judgesUnrecorded = true
    /// 未処理の写真を判定するか
    var judgesPending = true
    /// 判定し直しの印を読むか（読まなければ、今の版で印のある写真を判定しない）
    var readsMark = true
    /// 今の版の判定済みを、印が無くても判定するか
    var judgesAllSameVersion = false
    /// ほかの版で判定した写真も判定するか（印によらない）
    var judgesOtherVersions = false
    /// 今の版とみなす版（記録の版・今の版）
    var versionAccepted: (SkyClassifierVersion, SkyClassifierVersion) -> Bool = { $0 == $1 }
    /// 範囲の外の今ある写真（existing にあって library に無い写真）も、同じ決め方で判定するか（識別子の順で後ろに足す）
    var judgesExistingOutsideLibrary = false
    /// 判定する写真を、識別子の順に並べ替えるか
    var sortsByID = false
    /// 今の版で印のある記録を、toMark に入れ直すか
    var remarksRejudge = false
    /// 消えた写真を取り除くか
    var removesVanished = true
    /// 消えた写真を決めるとき、今ある写真（existing）を見るか
    var checksExisting = true
    /// 消えた写真を決めるとき、範囲（library）を見るか
    var checksLibrary = true
    /// 消えた写真を取り除かず、除外にした記録を toMark に返すか（識別子の順）
    var excludesVanished = false
    /// アルバムの中身を比べるか
    var reconciles = true

    // 取れなくなった除外の写真（R12）
    /// 取れない除外も、消えた写真として取り除くか
    var removesExclusions = false
    /// 取れない、時刻の無い除外に、消えたと分かった時刻を付けるか
    var noticesMissingExclusions = false
    /// 取れないまま 30 日を過ぎた除外を取り除くか
    var expiresExclusions = false
    /// 除外がまた取れたか（範囲にあるか・今ある写真にあるか）
    var returned: (Bool, Bool) -> Bool = { $0 || $1 }
    /// 時刻を外した記録の、書き換えた時刻を変えるか
    var touchesUpdatedAt = true

    /// 写しの決め方で、全件の突き合わせの計画を返す
    func run(_ input: SkyFullResyncPlanInput) -> SkyDiffPlan {
        let inLibrary = Set(input.library)
        var scanned = input.library
        if judgesExistingOutsideLibrary {
            scanned += input.existing.subtracting(inLibrary).sorted { $0.rawValue < $1.rawValue }
        }
        var judge: [SkyPhotoID] = []
        var mark: [SkyPhotoRecord] = []
        for id in scanned {
            guard let record = input.records[id] else {
                if judgesUnrecorded {
                    judge.append(id)
                }
                continue
            }
            switch record.outcome {
            case .pending:
                if judgesPending {
                    judge.append(id)
                }
            case let .judged(_, version):
                guard versionAccepted(version, input.version) else {
                    if judgesOtherVersions {
                        judge.append(id)
                    }
                    continue
                }
                if readsMark, record.needsRejudge {
                    if remarksRejudge {
                        mark.append(record)
                    }
                    judge.append(id)
                } else if judgesAllSameVersion {
                    judge.append(id)
                }
            }
        }
        // 除外の写真：範囲の写真（ライブラリの並び）、範囲の外の写真（識別子の順）の順に見る
        var expired: Set<SkyPhotoID> = []
        let outsideIDs = Set(input.records.keys).subtracting(inLibrary).sorted { $0.rawValue < $1.rawValue }
        for id in input.library + outsideIDs {
            guard var record = input.records[id], record.membership == .excluded else { continue }
            if returned(inLibrary.contains(id), input.existing.contains(id)) {
                guard record.deletionNoticedAt != nil else { continue }
                record.deletionNoticedAt = nil
                if touchesUpdatedAt {
                    record.updatedAt = input.date
                }
                mark.append(record)
            } else if let noticed = record.deletionNoticedAt {
                if expiresExclusions, input.date.timeIntervalSince(noticed) >= 2_592_000 {
                    expired.insert(id)
                }
            } else if noticesMissingExclusions {
                record.deletionNoticedAt = input.date
                record.updatedAt = input.date
                mark.append(record)
            }
        }
        // 消えた写真：記録があり（除外のほか）、今ある写真にも範囲にも無い写真
        let vanished = Set(input.records.keys).filter { id in
            (removesExclusions || input.records[id]?.membership != .excluded)
                && !(checksExisting && input.existing.contains(id)) && !(checksLibrary && inLibrary.contains(id))
        }
        var remove = expired
        if excludesVanished {
            mark += vanished.sorted { $0.rawValue < $1.rawValue }.compactMap { input.records[$0] }.map { record in
                var excluded = record
                excluded.membership = .excluded
                return excluded
            }
        } else if removesVanished {
            remove.formUnion(vanished)
        }
        if sortsByID {
            judge.sort { $0.rawValue < $1.rawValue }
        }
        return SkyDiffPlan(toJudge: judge, toMark: mark, toRemove: remove, shouldReconcile: reconciles)
    }
}
