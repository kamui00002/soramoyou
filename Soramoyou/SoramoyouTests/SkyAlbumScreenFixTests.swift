//
//  SkyAlbumScreenFixTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの、2026-12-27 の画面の直しのうち、入出力の無い決め方のテスト
//
//  - L1〜L4：件数の画面で、ボタンの位置が変わったかを比べる値（SkyAlbumHomeViewModel.layout(of:)）
//  - V1〜V5：VoiceOver で読む、写真 1 枚のボタンの文（SkyAlbumCopy.photoLabel と、区画の呼び名）
//  - 「もう一度」の動きは SkyAlbumHomeActionsReadyTests の R8〜R10
//  - 限り：画面が一瞬ボタンを隠して出し直すことと、VoiceOver が本当に読むことは、このテストでは流れない（画面で見る）
//

@testable import Soramoyou
import XCTest

@MainActor
final class SkyAlbumScreenFixTests: XCTestCase {
    private typealias Home = SkyAlbumHomeViewModel

    // MARK: - 並びの比べ方

    /// 件数の画面の中身から、並びだけを取り出す
    private func layout(_ counts: SkyRecordCounts, albumTitle: String = "空", bytes: Int64 = 1000) -> Home.ScanContent {
        let extras = Home.OverviewExtras(
            offersRescan: false, lowPower: false, albumTitle: albumTitle, storageBytes: bytes, offersAutoAdd: false
        )
        return Home.layout(of: Home.overviewContent(counts, ending: nil, applied: nil, extras: extras))
    }

    private func counts(
        sky: Int, awaitingReview: Int = 0, added: Int = 0, pending: [SkyPendingReason: Int] = [:]
    ) -> SkyRecordCounts {
        SkyRecordCounts(
            sky: sky, hold: 0, nonSky: 0, awaitingReview: awaitingReview, added: added, autoAdded: 0, excluded: 0, pending: pending
        )
    }

    /// L1：枚数・名前・大きさの値だけが変わったときは、同じ並び（隠さない）
    func testValuesDoNotChangeLayout() {
        XCTAssertEqual(
            layout(counts(sky: 3, awaitingReview: 1, added: 1, pending: [.loadFailed: 1])),
            layout(counts(sky: 9, awaitingReview: 4, added: 5, pending: [.loadFailed: 7]), albumTitle: "別の名前", bytes: 5_000_000)
        )
    }

    /// L2：確かめていない写真が 0 枚から 1 枚になると、操作が増えるので、違う並び
    func testNewActionChangesLayout() {
        XCTAssertNotEqual(layout(counts(sky: 1)), layout(counts(sky: 1, awaitingReview: 1)))
    }

    /// L3：操作が同じでも、行が増えたら違う並び（行の増減でも隠すと利用者が選んだ）
    func testNewLineAloneChangesLayout() {
        let before = layout(counts(sky: 1))
        let after = layout(counts(sky: 1, pending: [.loadFailed: 1]))
        XCTAssertEqual(before.actions, after.actions, "前提：操作は同じ")
        XCTAssertNotEqual(before, after)
    }

    /// L4：判定できなかった理由が別の理由に替わると、違う並び
    func testOtherReasonChangesLayout() {
        XCTAssertNotEqual(
            layout(counts(sky: 1, pending: [.loadFailed: 1])),
            layout(counts(sky: 1, pending: [.iCloudOnly: 1]))
        )
    }

    // MARK: - 読み上げの文（2026-12-27 に利用者が承認した言い方）

    /// V1・V2：確認の画面の空と保留
    func testReviewLabels() {
        XCTAssertEqual(
            SkyAlbumCopy.photoLabel(
                group: SkyAlbumReviewViewModel.photoName(of: .sky), number: 3, action: SkyAlbumCopy.text(.dropButton)
            ),
            "空の写真、3枚目、入れない"
        )
        XCTAssertEqual(
            SkyAlbumCopy.photoLabel(
                group: SkyAlbumReviewViewModel.photoName(of: .hold), number: 3, action: SkyAlbumCopy.text(.adoptButton)
            ),
            "保留の写真、3枚目、入れる"
        )
    }

    /// V3〜V5：一覧の画面（見出しで分けていなければ画面の題、分けていれば見出しを頭に付ける）
    func testManageLabels() {
        let plain = SkyAlbumManageViewModel.Section(title: nil, ids: [])
        let automatic = SkyAlbumManageViewModel.Section(title: .autoAddedSectionTitle, ids: [])
        XCTAssertEqual(
            SkyAlbumCopy.photoLabel(
                group: SkyAlbumManageViewModel.photoName(of: plain, kind: .added), number: 3,
                action: SkyAlbumCopy.text(.removeButton)
            ),
            "アルバムに入れた写真、3枚目、アルバムから外す"
        )
        XCTAssertEqual(
            SkyAlbumCopy.photoLabel(
                group: SkyAlbumManageViewModel.photoName(of: plain, kind: .excluded), number: 1,
                action: SkyAlbumCopy.text(.undoExcludeButton)
            ),
            "アルバムに入れない写真、1枚目、候補に戻す"
        )
        XCTAssertEqual(
            SkyAlbumCopy.photoLabel(
                group: SkyAlbumManageViewModel.photoName(of: automatic, kind: .added), number: 1,
                action: SkyAlbumCopy.text(.removeButton)
            ),
            "自動で入れた写真、1枚目、アルバムから外す"
        )
    }
}
