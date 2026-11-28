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
}
