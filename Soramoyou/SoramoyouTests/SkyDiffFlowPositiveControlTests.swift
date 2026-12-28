//
//  SkyDiffFlowPositiveControlTests.swift ⭐️
//  SoramoyouTests
//
//  差分の流れの陽性対照（Kiro sky-photo-auto-album タスク 19.4・要件 10.10・10.11・16.11）
//
//  - 写しは作らず、本物の規則を包んで 1 か所だけ変えた作りを、本物と同じ台本（SkyDiffFlowTable.scenes）に流す
//    （SkyAlbumRulesPositiveControlTests の mergeJudgementChangedProblems と同じやり方）
//  - 見つけた破れが、壊した所の分とぴったり同じで、本物の確かめ（破れが空）が XCTExpectFailure の中で赤になることを見る
//    （SkyRuleTable.assertFlawCaught）。期待の破れは、流す前に台本から手で決めた
//  - 仮の本体は作らない（出荷のコードを足さないので、出荷側に仮が無い）。この陽性対照を「先に赤」の証拠にする
//  - 壊した作りはこのファイルの中だけに置く（出荷版に切り替えの旗を置かない）
//

import Foundation
@testable import Soramoyou
import XCTest

final class SkyDiffFlowPositiveControlTests: XCTestCase {
    // MARK: - 道具

    /// 壊した作りを、本物と同じ台本に流した破れ
    private static func problems(_ rules: SkyDiffFlowRules) -> [String] {
        SkyDiffFlowTable.problems(SkyDiffFlowTable.scenes, rules)
    }

    /// 回の項目の破れの文（SkyDiffFlowTable.problems の文の形）
    private static func inRound(_ scene: String, _ round: Int, _ item: String) -> String {
        "\(scene) 回\(round)：\(item)"
    }

    /// 場面の項目の破れの文（最後の記録・判定した回数）
    private static func inScene(_ scene: String, _ item: String) -> String {
        "\(scene)：\(item)"
    }

    /// 本物の「判定の結果を記録に合わせる」の結果を、1 か所だけ書き換えた作り
    ///
    /// - 書き換えるのは、前の記録があり、判定できたときだけ（記録の無い写真・未処理が返ったときには効かせない。
    ///   効かせると、壊した所と関係の無い場面まで赤になるため）
    /// - Parameter change: 本物の結果（書き換える）と、前の記録
    private static func mergeChanged(
        _ change: @escaping (inout SkyPhotoRecord, SkyPhotoRecord) -> Void
    ) -> SkyDiffFlowRules {
        var rules = SkyDiffFlowRules.real
        let real = rules.mergeJudgement
        rules.mergeJudgement = { outcome, id, records, date in
            var record = real(outcome, id, records, date)
            if case .judged = outcome, let existing = records[id] {
                change(&record, existing)
            }
            return record
        }
        return rules
    }

    // MARK: - 陽性対照

    /// 陽性対照（タスクの指定）：判定し直すと、除外を「関係なし」に戻す作りでは赤になる（10.10）
    ///
    /// 除外の写真を判定する場面は 2 つ（振れる場面の写真 1・履歴が使えない場面の写真 1）。戻った後は印も更新も無いので
    /// 次の回の判定は変わらず、赤は最後の記録だけに出る
    func testDiffFlowPositiveControlExclusionRestoredFails() {
        let found = Self.problems(Self.mergeChanged { record, existing in
            if existing.membership == .excluded {
                record.membership = .none
            }
        })
        SkyRuleTable.assertFlawCaught(
            found,
            expected: [
                Self.inScene(SkyDiffFlowTable.Label.swing, "最後の記録"),
                Self.inScene(SkyDiffFlowTable.Label.resync, "最後の記録"),
            ],
            "判定し直しで除外を戻す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：判定できても、判定し直しの印を下ろさない作り（回り続ける）では赤になる
    ///
    /// 印を立てて判定した写真は、次の回も印が残って判定され続ける。赤は、判定した次の回の判定した写真と、
    /// 最後の記録・判定した回数に出る。窓の中だけの場面は、判定したのが記録の無い写真だけなので赤にならない
    func testDiffFlowPositiveControlRejudgeMarkKeptFails() {
        let found = Self.problems(Self.mergeChanged { record, existing in
            record.needsRejudge = existing.needsRejudge
        })
        SkyRuleTable.assertFlawCaught(
            found,
            expected: [
                Self.inRound(SkyDiffFlowTable.Label.swing, 2, "判定した写真"),
                Self.inScene(SkyDiffFlowTable.Label.swing, "最後の記録"),
                Self.inScene(SkyDiffFlowTable.Label.swing, "判定した回数"),
                Self.inRound(SkyDiffFlowTable.Label.afterWindow, 2, "判定した写真"),
                Self.inScene(SkyDiffFlowTable.Label.afterWindow, "最後の記録"),
                Self.inScene(SkyDiffFlowTable.Label.afterWindow, "判定した回数"),
                Self.inRound(SkyDiffFlowTable.Label.pendingRejudge, 3, "判定した写真"),
                Self.inScene(SkyDiffFlowTable.Label.pendingRejudge, "最後の記録"),
                Self.inScene(SkyDiffFlowTable.Label.pendingRejudge, "判定した回数"),
                Self.inRound(SkyDiffFlowTable.Label.resync, 3, "判定した写真"),
                Self.inScene(SkyDiffFlowTable.Label.resync, "最後の記録"),
                Self.inScene(SkyDiffFlowTable.Label.resync, "判定した回数"),
            ],
            "判定し直しの印を下ろさない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：窓の中の更新も、判定し直す理由に数える作りでは赤になる（10.11）
    ///
    /// 本物の diffPlan に渡す差分の updated に、窓の中の更新を足す。窓の中だけの場面の写真 2 が 1 回目に印を立てて
    /// 判定される。直後の印の後に 1 件の場面は、窓の写真が窓の外でも更新されていて、もう updated にあるので変わらない
    func testDiffFlowPositiveControlInsideUpdatesCountedFails() {
        var rules = SkyDiffFlowRules.real
        let real = rules.diffPlan
        rules.diffPlan = { changes, library, existing, records, version, date in
            let counted = SkyLibraryChanges(
                inserted: changes.inserted,
                updated: changes.updated.union(changes.updatedInsideSelfWrites),
                deleted: changes.deleted,
                changedAlbums: changes.changedAlbums,
                updatedInsideSelfWrites: changes.updatedInsideSelfWrites,
                latestToken: changes.latestToken
            )
            return real(counted, library, existing, records, version, date)
        }
        let found = Self.problems(rules)
        SkyRuleTable.assertFlawCaught(
            found,
            expected: [
                Self.inRound(SkyDiffFlowTable.Label.insideOnly, 1, "判定した写真"),
                Self.inRound(SkyDiffFlowTable.Label.insideOnly, 1, "印を立てた記録"),
                Self.inScene(SkyDiffFlowTable.Label.insideOnly, "最後の記録"),
                Self.inScene(SkyDiffFlowTable.Label.insideOnly, "判定した回数"),
            ],
            "窓の中の更新も数える作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（窓を広げない決定の裏）：窓を直後の印の後まで広げる作りでは赤になる（2026-12-24 の利用者の決定）
    ///
    /// 本物の畳みに渡す窓のうち、直後の印が読んだ列にある窓の直後の印を、列の最後の件の印に差し替える。
    /// 直後の印の後に 1 件の場面で、窓の写真がちょうど 1 回の判定し直しを受けなくなる。窓の中だけの場面は、
    /// 直後の印がもう列の最後の件なので変わらない
    func testDiffFlowPositiveControlWindowWidenedFails() {
        var rules = SkyDiffFlowRules.real
        let real = rules.changes
        rules.changes = { entries, since, windows in
            let widened = windows.map { window -> SkySelfWriteWindow in
                guard let last = entries.last, entries.contains(where: { $0.token == window.after }) else {
                    return window
                }
                return SkySelfWriteWindow(before: window.before, after: last.token, ids: window.ids)
            }
            return try real(entries, since, widened)
        }
        let found = Self.problems(rules)
        SkyRuleTable.assertFlawCaught(
            found,
            expected: [
                Self.inRound(SkyDiffFlowTable.Label.afterWindow, 1, "判定した写真"),
                Self.inRound(SkyDiffFlowTable.Label.afterWindow, 1, "印を立てた記録"),
                Self.inScene(SkyDiffFlowTable.Label.afterWindow, "最後の記録"),
                Self.inScene(SkyDiffFlowTable.Label.afterWindow, "判定した回数"),
            ],
            "窓を直後の印の後まで広げる作りでは確かめが失敗するはず"
        )
    }
}
