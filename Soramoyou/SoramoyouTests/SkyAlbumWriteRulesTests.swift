//
//  SkyAlbumWriteRulesTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの、写真を加える・外すかを決める規則のテスト（Kiro sky-photo-auto-album タスク 8.5）
//
//  - 写真ライブラリには触れない。取り出したアルバムの行と、見つかった写真の識別子から決めるだけの関数を呼ぶ
//  - 決まりを破った点を一覧に集める確かめを 2 つ作り、本物の規則と、わざと壊した作りの両方に同じものを掛ける
//  - 名前に PositiveControl が付くテストが陽性対照。XCTExpectFailure で「本物と同じ確かめが失敗すること」を確かめ、
//    さらに見つけた破れの一覧が、壊した所の分だけであることを確かめる
//  - 確かめの行は、どれも少なくとも 1 つの陽性対照で赤になるようにする
//

import Foundation
import Photos
@testable import Soramoyou
import XCTest

final class SkyAlbumWriteRulesTests: XCTestCase {
    // MARK: - 確かめ 1：頼む前に確かめる変更の種類

    /// 加えるは「中身を加える」、外すは「中身を外す（ライブラリからは消さない）」で確かめる（9.3）
    private func editOperationViolations(_ editOperation: (SkyAlbumWriteRules.Kind) -> PHCollectionEditOperation) -> [String] {
        var problems: [String] = []
        if editOperation(.add) != .addContent { problems.append("加える: 中身を加える種類でない") }
        if editOperation(.remove) != .removeContent { problems.append("外す: 中身を外す種類でない") }
        return problems
    }

    // MARK: - 確かめ 2：書くか・何を書くか

    /// 見本の表を流し、決め方がちがう見本を集める（空なら守れている）
    /// - 見る順は、アルバム（通常のアルバムか）→ 許された変更 → 写真
    /// - 加える：1 枚でも無ければ書かない。重なりは 1 つにする。空なら書かない
    /// - 外す：無い写真はもう外れているものとし、ある写真だけを書く。1 枚も無ければ書かない
    private func planViolations(_ plan: PlanFunction) -> [String] {
        Self.samples.compactMap { sample in
            let decided = plan(sample.kind, sample.album, sample.canEdit, sample.requested, sample.found)
            return decided == sample.expected ? nil : "\(sample.name): 決め方がちがう"
        }
    }

    // MARK: - 本物の規則

    func testEditOperationIsAddOrRemoveContent() {
        XCTAssertEqual(editOperationViolations(\.editOperation), [])
    }

    func testPlanFollowsTheRules() {
        XCTAssertEqual(planViolations(SkyAlbumWriteRules.plan), [])
    }

    // MARK: - 陽性対照（変更の種類）

    /// 陽性対照 E1：外すときに「中身を消す」で確かめる作り（ライブラリから写真を消す側の種類）
    func testEditOperationPositiveControlE1RemoveAsDeleteContent() {
        let problems = editOperationViolations { $0 == .add ? .addContent : .deleteContent }
        expectViolations(problems, ["外す: 中身を外す種類でない"])
    }

    /// 陽性対照 E2：加えると外すの種類を取り違える作り
    func testEditOperationPositiveControlE2SwappedKinds() {
        let problems = editOperationViolations { $0 == .add ? .removeContent : .addContent }
        expectViolations(problems, ["加える: 中身を加える種類でない", "外す: 中身を外す種類でない"])
    }

    // MARK: - 陽性対照（書くか・何を書くか）

    /// 陽性対照 R1：アルバムの種類を見ない作り（スマートアルバムにも書こうとする）
    func testPlanPositiveControlR1IgnoresAlbumKind() {
        var broken = BrokenPlan()
        broken.checksKind = false
        expectViolations(planViolations(broken.plan), ["加える・スマートアルバム: 決め方がちがう", "外す・スマートアルバム: 決め方がちがう"])
    }

    /// 陽性対照 R2：許された変更を見ない作り（頼むと例外になる）
    func testPlanPositiveControlR2IgnoresEditability() {
        var broken = BrokenPlan()
        broken.checksEditable = false
        expectViolations(planViolations(broken.plan), ["加える・変更を許さない: 決め方がちがう", "外す・変更を許さない: 決め方がちがう"])
    }

    /// 陽性対照 R3：加えるときに、見つかった写真だけを加える作り（一部だけ加わる）
    func testPlanPositiveControlR3AddsPartially() {
        var broken = BrokenPlan()
        broken.addAllowsPartial = true
        expectViolations(planViolations(broken.plan), ["加える・一部が無い: 決め方がちがう"])
    }

    /// 陽性対照 R4：加えるときに、頼まれた配列の数と見つかった数を比べる作り（重なりがあると止まる）
    func testPlanPositiveControlR4AddComparesArrayCount() {
        var broken = BrokenPlan()
        broken.addComparesCounts = true
        expectViolations(planViolations(broken.plan), ["加える・重なり: 決め方がちがう"])
    }

    /// 陽性対照 R5：外すときも、1 枚でも無ければ止める作り（加えるの決まりを写した作り）
    func testPlanPositiveControlR5RemoveRequiresAll() {
        var broken = BrokenPlan()
        broken.removeRequiresAll = true
        expectViolations(planViolations(broken.plan), ["外す・一部が無い: 決め方がちがう", "外す・全部が無い: 決め方がちがう"])
    }

    /// 陽性対照 R6：書く写真が無くても、変更を頼む作り
    func testPlanPositiveControlR6WritesEmpty() {
        var broken = BrokenPlan()
        broken.writesEmpty = true
        expectViolations(planViolations(broken.plan), [
            "加える・空: 決め方がちがう",
            "外す・全部が無い: 決め方がちがう",
            "外す・空: 決め方がちがう",
        ])
    }

    /// 陽性対照 R7：アルバムより先に、許された変更を見る作り（アルバムが無いのに「変更を許さない」になる）
    func testPlanPositiveControlR7ChecksEditabilityFirst() {
        var broken = BrokenPlan()
        broken.editableFirst = true
        expectViolations(planViolations(broken.plan), ["加える・アルバムも変更も無い: 決め方がちがう"])
    }

    // MARK: - 道具

    /// 本物と同じ「破れなし」の確かめが失敗することと、破れの一覧が壊した所の分だけであることを確かめる
    private func expectViolations(_ problems: [String], _ expected: [String], line: UInt = #line) {
        XCTExpectFailure("壊した作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [], line: line)
        }
        XCTAssertEqual(problems, expected, line: line)
    }

    /// 書くかを決める関数の形（本物は SkyAlbumWriteRules.plan）
    private typealias PlanFunction = (
        SkyAlbumWriteRules.Kind, SkyAlbumFetchRules.Row?, Bool, [SkyPhotoID], Set<SkyPhotoID>
    ) -> SkyAlbumWriteRules.Plan

    /// 見本の 1 行
    private struct Sample {
        let name: String
        let kind: SkyAlbumWriteRules.Kind
        let album: SkyAlbumFetchRules.Row?
        let canEdit: Bool
        let requested: [SkyPhotoID]
        let found: Set<SkyPhotoID>
        let expected: SkyAlbumWriteRules.Plan
    }

    private static let target = SkyAlbumID(rawValue: "album-target")
    private static let regular = SkyAlbumFetchRules.Row(id: target, title: "見本のアルバム", type: .album, subtype: .albumRegular)
    private static let smart = SkyAlbumFetchRules.Row(id: target, title: nil, type: .smartAlbum, subtype: .smartAlbumFavorites)
    private static let photoA = SkyPhotoID(rawValue: "photo-a")
    private static let photoB = SkyPhotoID(rawValue: "photo-b")

    /// 見本の表（加える → 外すの順）
    private static let samples: [Sample] = [
        Sample(name: "加える・全部ある", kind: .add, album: regular, canEdit: true,
               requested: [photoA, photoB], found: [photoA, photoB], expected: .write([photoA, photoB])),
        Sample(name: "加える・重なり", kind: .add, album: regular, canEdit: true,
               requested: [photoA, photoA, photoB], found: [photoA, photoB], expected: .write([photoA, photoB])),
        Sample(name: "加える・一部が無い", kind: .add, album: regular, canEdit: true,
               requested: [photoA, photoB], found: [photoA], expected: .refuse(.photosMissing)),
        Sample(name: "加える・空", kind: .add, album: regular, canEdit: true,
               requested: [], found: [], expected: .nothingToWrite),
        Sample(name: "加える・アルバムが無い", kind: .add, album: nil, canEdit: true,
               requested: [photoA], found: [photoA], expected: .refuse(.albumMissing)),
        Sample(name: "加える・スマートアルバム", kind: .add, album: smart, canEdit: true,
               requested: [photoA], found: [photoA], expected: .refuse(.albumMissing)),
        Sample(name: "加える・変更を許さない", kind: .add, album: regular, canEdit: false,
               requested: [photoA], found: [photoA], expected: .refuse(.notEditable)),
        Sample(name: "加える・アルバムも変更も無い", kind: .add, album: nil, canEdit: false,
               requested: [photoA], found: [photoA], expected: .refuse(.albumMissing)),
        Sample(name: "外す・全部ある", kind: .remove, album: regular, canEdit: true,
               requested: [photoA, photoB], found: [photoA, photoB], expected: .write([photoA, photoB])),
        Sample(name: "外す・一部が無い", kind: .remove, album: regular, canEdit: true,
               requested: [photoA, photoB], found: [photoA], expected: .write([photoA])),
        Sample(name: "外す・全部が無い", kind: .remove, album: regular, canEdit: true,
               requested: [photoA], found: [], expected: .nothingToWrite),
        Sample(name: "外す・空", kind: .remove, album: regular, canEdit: true,
               requested: [], found: [], expected: .nothingToWrite),
        Sample(name: "外す・アルバムが無い", kind: .remove, album: nil, canEdit: true,
               requested: [photoA], found: [photoA], expected: .refuse(.albumMissing)),
        Sample(name: "外す・スマートアルバム", kind: .remove, album: smart, canEdit: true,
               requested: [photoA], found: [photoA], expected: .refuse(.albumMissing)),
        Sample(name: "外す・変更を許さない", kind: .remove, album: regular, canEdit: false,
               requested: [photoA], found: [photoA], expected: .refuse(.notEditable)),
    ]
}

/// 規則を組み直し、決まりを 1 つずつ外せるようにした作り（陽性対照 R1〜R7。既定のままなら本物と同じ決め方）
private struct BrokenPlan {
    var checksKind = true
    var checksEditable = true
    var addAllowsPartial = false
    var addComparesCounts = false
    var removeRequiresAll = false
    var writesEmpty = false
    var editableFirst = false

    func plan(
        _ kind: SkyAlbumWriteRules.Kind,
        _ album: SkyAlbumFetchRules.Row?,
        _ canEdit: Bool,
        _ requested: [SkyPhotoID],
        _ found: Set<SkyPhotoID>
    ) -> SkyAlbumWriteRules.Plan {
        let albumUsable = album.map { checksKind ? SkyAlbumFetchRules.isRegularAlbum($0) : true } ?? false
        if editableFirst, checksEditable, !canEdit { return .refuse(.notEditable) }
        guard albumUsable else { return .refuse(.albumMissing) }
        if !editableFirst, checksEditable, !canEdit { return .refuse(.notEditable) }
        let wanted = Set(requested)
        let present = found.intersection(wanted)
        switch kind {
        case .add:
            let complete = addComparesCounts ? found.count == requested.count : present == wanted
            if !complete, !addAllowsPartial { return .refuse(.photosMissing) }
            let targets = addAllowsPartial ? present : wanted
            return targets.isEmpty && !writesEmpty ? .nothingToWrite : .write(targets)
        case .remove:
            if removeRequiresAll, present != wanted { return .refuse(.photosMissing) }
            return present.isEmpty && !writesEmpty ? .nothingToWrite : .write(present)
        }
    }
}
