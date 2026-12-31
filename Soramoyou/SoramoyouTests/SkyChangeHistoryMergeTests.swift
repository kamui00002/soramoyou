//
//  SkyChangeHistoryMergeTests.swift ⭐️
//  SoramoyouTests
//
//  変更履歴の列を差分に畳む規則（SkyChangeHistoryMerge）の表のテストと陽性対照
//  （Kiro sky-photo-auto-album タスク 19.1・要件 10.9・10.11・16.10・16.11）
//
//  - 表は 1 行ごとに、変更の列・読み始めた印・書き込みの窓を渡し、差分か「履歴が使えない」かを比べる
//  - 陽性対照は、本物と同じ決め方を 1 か所ずつ差し替えられる写し（SkyHistoryMergeReplica）を同じ表に流し、
//    破れが壊した所の行とぴったり同じで、本物の確かめ（破れが空）が XCTExpectFailure の中で赤になることを見る。
//    期待の破れは、流す前に表の行から手で決めた
//  - 写しはこのファイルの中だけに置く（出荷版に切り替えの旗を置かない）
//  - 印は見本の短い文字列（h0 が読み始めの印、h1 から列の件の印）。写真は p01 から、アルバムは a01 から
//

import Foundation
@testable import Soramoyou
import XCTest

final class SkyChangeHistoryMergeTests: XCTestCase {
    /// 本物の規則で、どの行も期待どおり
    func testHistoryMergeHolds() {
        SkyRuleTable.assertHolds(SkyHistoryMergeTable.rows, SkyHistoryMergeTable.rule)
    }

    // MARK: - 陽性対照

    /// 壊した行の破れを、表の順に並べる（SkyRuleTable.problems の文の形）
    private static func broken(_ labels: String...) -> [String] {
        labels.map { "\($0)：期待と違う" }
    }

    /// 表を、1 か所だけ壊した写しに流した破れ
    private func problems(_ change: (inout SkyHistoryMergeReplica) -> Void) -> [String] {
        var replica = SkyHistoryMergeReplica()
        change(&replica)
        return SkyRuleTable.problems(SkyHistoryMergeTable.rows, replica.run)
    }

    /// 陽性対照：窓を見ない作り（窓の中の更新も判定し直す側に入れる）では赤になる
    func testHistoryMergePositiveControlIgnoresWindowsFails() {
        let found = problems { $0.usesWindows = false }
        SkyRuleTable.assertFlawCaught(
            found,
            expected: Self.broken("窓の中ほどの、窓の写真の更新", "直後の印の件の、窓の写真の更新", "直前の印が読み始めの印の窓", "窓が 2 つ"),
            "窓を見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：位置を見ない作り（使える窓なら、列のどの件でも窓の写真の更新を覆う）では赤になる
    func testHistoryMergePositiveControlIgnoresPositionFails() {
        let found = problems { $0.checksPosition = false }
        SkyRuleTable.assertFlawCaught(
            found,
            expected: Self.broken("直前の印の件の、窓の写真の更新", "直後の印の次の件の、窓の写真の更新", "窓の中と外の両方で更新"),
            "位置を見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：窓の写真を見ない作り（窓の中の件なら、どの写真の更新も覆う）では赤になる
    func testHistoryMergePositiveControlIgnoresWindowPhotosFails() {
        let found = problems { $0.checksWindowPhotos = false }
        SkyRuleTable.assertFlawCaught(
            found,
            expected: Self.broken("窓の中の、窓の写真でない写真の更新"),
            "窓の写真を見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：境目を前へずらす作り（直前の印の件も窓の中にする）では赤になる
    func testHistoryMergePositiveControlIncludesBeforePageFails() {
        let found = problems { $0.includesBeforePage = true }
        SkyRuleTable.assertFlawCaught(
            found,
            expected: Self.broken("直前の印の件の、窓の写真の更新"),
            "直前の印の件も窓の中にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：境目を後ろへずらす作り（直後の印の次の件も窓の中にする＝12/24 の決定と逆）では赤になる
    func testHistoryMergePositiveControlIncludesPageAfterAfterFails() {
        let found = problems { $0.includesPageAfterAfter = true }
        SkyRuleTable.assertFlawCaught(
            found,
            expected: Self.broken("直後の印の次の件の、窓の写真の更新", "窓の中と外の両方で更新"),
            "直後の印の次の件も窓の中にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：詳細なしを見ない作り（詳細の無い件を、変更なしとして読む）では赤になる
    func testHistoryMergePositiveControlIgnoresMissingDetailsFails() {
        let found = problems { $0.checksDetails = false }
        SkyRuleTable.assertFlawCaught(
            found,
            expected: Self.broken("写真の詳細なしの件", "アルバムの詳細なしの件"),
            "詳細なしを見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：窓の中と外の両方で更新された写真を、窓の中の側だけに入れる作りでは赤になる
    func testHistoryMergePositiveControlInsideWinsFails() {
        let found = problems { $0.outsideWins = false }
        SkyRuleTable.assertFlawCaught(
            found,
            expected: Self.broken("窓の中と外の両方で更新"),
            "両方で更新された写真を窓の中にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：次に保存する印を、いつも読み始めの印にする作りでは赤になる
    func testHistoryMergePositiveControlLatestIsSinceFails() {
        let found = problems { $0.latestFromEntries = false }
        SkyRuleTable.assertFlawCaught(
            found,
            expected: Self.broken(
                "足された", "更新（窓なし）", "消えた", "アルバムの変更", "足されて消えた", "消えて足された", "足されて更新",
                "窓の中ほどの、窓の写真の更新", "窓の中の、窓の写真でない写真の更新", "直前の印の件の、窓の写真の更新",
                "直後の印の件の、窓の写真の更新", "直後の印の次の件の、窓の写真の更新", "窓の中と外の両方で更新",
                "直前の印が読み始めの印の窓", "直後の印が列に無い窓", "直前の印が列に無い窓", "前後が同じ印の窓", "窓が 2 つ",
                "最後の件の印"
            ),
            "次に保存する印を読み始めの印にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：見つからない端も使う作り（直前の印が無ければ列の頭から、直後の印が無ければ列の終わりまで覆う）では赤になる
    func testHistoryMergePositiveControlUsesUnfoundEndsFails() {
        let found = problems { $0.requiresBothEnds = false }
        SkyRuleTable.assertFlawCaught(
            found,
            expected: Self.broken("直後の印が列に無い窓", "直前の印が列に無い窓", "前後が同じ印の窓"),
            "見つからない端も使う作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：足された・消えたを順番で打ち消す作り（後の出来事だけを残す）では赤になる
    func testHistoryMergePositiveControlCancelsByOrderFails() {
        let found = problems { $0.cancelsByOrder = true }
        SkyRuleTable.assertFlawCaught(
            found,
            expected: Self.broken("足されて消えた", "消えて足された"),
            "足された・消えたを順番で打ち消す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：消えたアルバムを数えない作りでは赤になる
    func testHistoryMergePositiveControlSkipsDeletedAlbumsFails() {
        let found = problems { $0.countsDeletedAlbums = false }
        SkyRuleTable.assertFlawCaught(
            found,
            expected: Self.broken("アルバムの変更"),
            "消えたアルバムを数えない作りでは確かめが失敗するはず"
        )
    }
}

// MARK: - 表の入力と出力（このファイルの中だけ）

/// 表の 1 行の入力（変更の列・読み始めた印・書き込みの窓）
struct SkyHistoryMergeInput {
    let entries: [SkyChangeHistoryEntry]
    let since: SkyChangeToken
    let selfWrites: [SkySelfWriteWindow]
}

/// 表の 1 行の出力（差分・履歴が使えない・ほかのエラー）
enum SkyHistoryMergeOutcome: Equatable {
    case changes(SkyLibraryChanges)
    case unavailable
    case otherError
}

/// 畳む規則の表（行の名前は破れの文に出るので、行ごとに違う名前にする）
enum SkyHistoryMergeTable {
    /// 本物の規則を、表の形の関数にする
    static func rule(_ input: SkyHistoryMergeInput) -> SkyHistoryMergeOutcome {
        do {
            return try .changes(SkyChangeHistoryMerge.changes(input.entries, since: input.since, selfWrites: input.selfWrites))
        } catch SkyAlbumError.historyUnavailable {
            return .unavailable
        } catch {
            return .otherError
        }
    }

    // MARK: 見本の値

    /// 見本の印（h0 が読み始めの印、h1 から列の件の印）
    static func token(_ number: Int) -> SkyChangeToken {
        SkyChangeToken(archived: Data("h\(number)".utf8))
    }

    /// 番号の写真の集合
    private static func photos(_ numbers: [Int]) -> Set<SkyPhotoID> {
        Set(numbers.map { SkyFixture.photo($0) })
    }

    /// 番号のアルバムの集合
    private static func albums(_ numbers: [Int]) -> Set<SkyAlbumID> {
        Set(numbers.map { SkyFixture.album($0) })
    }

    /// 列の 1 件（印は h(number)・詳細はどちらもある）
    private static func entry(
        _ number: Int,
        inserted: [Int] = [],
        updated: [Int] = [],
        deleted: [Int] = [],
        albumsInserted: [Int] = [],
        albumsUpdated: [Int] = [],
        albumsDeleted: [Int] = []
    ) -> SkyChangeHistoryEntry {
        SkyChangeHistoryEntry(
            token: token(number),
            photos: SkyChangeSets(inserted: photos(inserted), updated: photos(updated), deleted: photos(deleted)),
            albums: SkyChangeSets(inserted: albums(albumsInserted), updated: albums(albumsUpdated), deleted: albums(albumsDeleted))
        )
    }

    /// 詳細の片方が無い件（写真の詳細が無いか、アルバムの詳細が無いか。ある方は変更なし）
    private static func detailless(_ number: Int, missingPhotos: Bool) -> SkyChangeHistoryEntry {
        SkyChangeHistoryEntry(
            token: token(number),
            photos: missingPhotos ? nil : SkyChangeSets(inserted: [], updated: [], deleted: []),
            albums: missingPhotos ? SkyChangeSets(inserted: [], updated: [], deleted: []) : nil
        )
    }

    /// 書き込みの窓（直前の印・直後の印の番号と、窓の写真の番号）
    private static func window(_ before: Int, _ after: Int, _ photoNumbers: [Int]) -> SkySelfWriteWindow {
        SkySelfWriteWindow(before: token(before), after: token(after), ids: photos(photoNumbers))
    }

    /// 期待の差分（指定しない集合は空。latest は次に保存する印の番号）
    private static func expect(
        inserted: [Int] = [],
        updated: [Int] = [],
        deleted: [Int] = [],
        albums albumNumbers: [Int] = [],
        inside: [Int] = [],
        latest: Int
    ) -> SkyHistoryMergeOutcome {
        .changes(SkyLibraryChanges(
            inserted: photos(inserted),
            updated: photos(updated),
            deleted: photos(deleted),
            changedAlbums: albums(albumNumbers),
            updatedInsideSelfWrites: photos(inside),
            latestToken: token(latest)
        ))
    }

    /// 1 行を作る（読み始めの印はいつも h0）
    private static func row(
        _ label: String,
        _ entries: [SkyChangeHistoryEntry],
        windows: [SkySelfWriteWindow] = [],
        _ expected: SkyHistoryMergeOutcome
    ) -> SkyRuleRow<SkyHistoryMergeInput, SkyHistoryMergeOutcome> {
        SkyRuleRow(label: label, input: SkyHistoryMergeInput(entries: entries, since: token(0), selfWrites: windows), expected: expected)
    }

    // MARK: 表

    /// 窓の行の多くは、窓 h1〜h3・窓の写真 p01。p09 は窓と関係の無い足された写真（列の頭の件を埋める）
    static let rows: [SkyRuleRow<SkyHistoryMergeInput, SkyHistoryMergeOutcome>] = [
        // 窓の無い 1 件ずつ
        row("空の列", [], expect(latest: 0)),
        row("足された", [entry(1, inserted: [1])], expect(inserted: [1], latest: 1)),
        row("更新（窓なし）", [entry(1, updated: [1])], expect(updated: [1], latest: 1)),
        row("消えた", [entry(1, deleted: [1])], expect(deleted: [1], latest: 1)),
        row(
            "アルバムの変更",
            [entry(1, albumsInserted: [1], albumsUpdated: [2], albumsDeleted: [3])],
            expect(albums: [1, 2, 3], latest: 1)
        ),
        // 同じ写真が 2 つの集合に出る（順番で打ち消さない）
        row("足されて消えた", [entry(1, inserted: [1]), entry(2, deleted: [1])], expect(inserted: [1], deleted: [1], latest: 2)),
        row("消えて足された", [entry(1, deleted: [1]), entry(2, inserted: [1])], expect(inserted: [1], deleted: [1], latest: 2)),
        row("足されて更新", [entry(1, inserted: [1]), entry(2, updated: [1])], expect(inserted: [1], updated: [1], latest: 2)),
        // 書き込みの窓
        row(
            "窓の中ほどの、窓の写真の更新",
            [entry(1, inserted: [9]), entry(2, updated: [1]), entry(3, albumsUpdated: [1])],
            windows: [window(1, 3, [1])],
            expect(inserted: [9], albums: [1], inside: [1], latest: 3)
        ),
        row(
            "窓の中の、窓の写真でない写真の更新",
            [entry(1, inserted: [9]), entry(2, updated: [2]), entry(3, albumsUpdated: [1])],
            windows: [window(1, 3, [1])],
            expect(inserted: [9], updated: [2], albums: [1], latest: 3)
        ),
        row(
            "直前の印の件の、窓の写真の更新",
            [entry(1, updated: [1]), entry(2, albumsUpdated: [1]), entry(3, albumsUpdated: [1])],
            windows: [window(1, 3, [1])],
            expect(updated: [1], albums: [1], latest: 3)
        ),
        row(
            "直後の印の件の、窓の写真の更新",
            [entry(1, inserted: [9]), entry(2, albumsUpdated: [1]), entry(3, updated: [1])],
            windows: [window(1, 3, [1])],
            expect(inserted: [9], albums: [1], inside: [1], latest: 3)
        ),
        row(
            "直後の印の次の件の、窓の写真の更新",
            [entry(1, inserted: [9]), entry(2, albumsUpdated: [1]), entry(3, albumsUpdated: [1]), entry(4, updated: [1])],
            windows: [window(1, 3, [1])],
            expect(inserted: [9], updated: [1], albums: [1], latest: 4)
        ),
        row(
            "窓の中と外の両方で更新",
            [entry(1, inserted: [9]), entry(2, updated: [1]), entry(3, albumsUpdated: [1]), entry(4, updated: [1])],
            windows: [window(1, 3, [1])],
            expect(inserted: [9], updated: [1], albums: [1], latest: 4)
        ),
        row(
            "直前の印が読み始めの印の窓",
            [entry(1, updated: [1])],
            windows: [window(0, 1, [1])],
            expect(inside: [1], latest: 1)
        ),
        row(
            "直後の印が列に無い窓",
            [entry(1, inserted: [9]), entry(2, updated: [1])],
            windows: [window(1, 7, [1])],
            expect(inserted: [9], updated: [1], latest: 2)
        ),
        row(
            "直前の印が列に無い窓",
            [entry(1, inserted: [9]), entry(2, updated: [1])],
            windows: [window(8, 2, [1])],
            expect(inserted: [9], updated: [1], latest: 2)
        ),
        row(
            "前後が同じ印の窓",
            [entry(1, inserted: [9]), entry(2, updated: [1])],
            windows: [window(1, 1, [1])],
            expect(inserted: [9], updated: [1], latest: 2)
        ),
        row(
            "窓が 2 つ",
            [entry(1, updated: [1]), entry(2, inserted: [9]), entry(3, updated: [2])],
            windows: [window(0, 1, [1]), window(2, 3, [2])],
            expect(inserted: [9], inside: [1, 2], latest: 3)
        ),
        // 詳細なし（1 件でもあれば全体が使えない）
        row("写真の詳細なしの件", [entry(1, inserted: [1]), detailless(2, missingPhotos: true)], .unavailable),
        row("アルバムの詳細なしの件", [entry(1, inserted: [1]), detailless(2, missingPhotos: false)], .unavailable),
        // 次に保存する印
        row(
            "最後の件の印",
            [entry(1, inserted: [1]), entry(2, inserted: [2]), entry(3, albumsUpdated: [1])],
            expect(inserted: [1, 2], albums: [1], latest: 3)
        ),
    ]
}

// MARK: - 畳む規則の、壊せる写し（このファイルの中だけ）

/// SkyChangeHistoryMerge と同じ決め方を、1 か所ずつ差し替えられる形で組んだ写し（何も変えなければ本物と同じ決め方）
///
/// - 写しが本物と同じかは、本物を同じ表に流す testHistoryMergeHolds と、陽性対照の「壊した所の行だけが赤」で見る
///   （写しが本物とずれていれば、壊していない行も赤になる）
private struct SkyHistoryMergeReplica {
    /// 窓を見るか
    var usesWindows = true
    /// 窓の写真だけを覆うか（false なら、窓の中の件のどの写真の更新も覆う）
    var checksWindowPhotos = true
    /// 窓の位置を見るか（false なら、使える窓は列のどの件も覆う）
    var checksPosition = true
    /// 直前の印の件も窓の中にするか
    var includesBeforePage = false
    /// 直後の印の次の件も窓の中にするか
    var includesPageAfterAfter = false
    /// 詳細の無い件で、全体を使えないにするか（false なら、無い詳細を変更なしとして読む）
    var checksDetails = true
    /// 窓の中と外の両方で更新された写真を、判定し直す側に入れるか（false なら窓の中の側だけに入れる）
    var outsideWins = true
    /// 次に保存する印を列の最後の件の印にするか（false なら、いつも読み始めの印）
    var latestFromEntries = true
    /// 窓の両端が見つかったときだけ窓を使うか（false なら、無い直前の印は列の頭、無い直後の印は列の終わりとする）
    var requiresBothEnds = true
    /// 足された・消えたを順番で打ち消すか（後の出来事だけを残す）
    var cancelsByOrder = false
    /// 消えたアルバムも数えるか
    var countsDeletedAlbums = true

    /// 写しの決め方で畳む
    func run(_ input: SkyHistoryMergeInput) -> SkyHistoryMergeOutcome {
        let entries = input.entries
        let empty = SkyChangeSets<SkyPhotoID>(inserted: [], updated: [], deleted: [])
        let emptyAlbums = SkyChangeSets<SkyAlbumID>(inserted: [], updated: [], deleted: [])
        // 窓が覆う件と、その件で覆う写真（窓の写真を見ないときは、覆う件の番号だけを持つ）
        var covered: [Int: Set<SkyPhotoID>] = [:]
        var coveredAll: Set<Int> = []
        if usesWindows {
            for window in input.selfWrites {
                let first: Int
                if window.before == input.since {
                    first = 0
                } else if let position = entries.firstIndex(where: { $0.token == window.before }) {
                    first = includesBeforePage ? position : position + 1
                } else if !requiresBothEnds {
                    first = 0
                } else {
                    continue
                }
                var last: Int
                if let position = entries[first...].firstIndex(where: { $0.token == window.after }) {
                    last = position
                } else if !requiresBothEnds {
                    last = entries.count - 1
                } else {
                    continue
                }
                if includesPageAfterAfter {
                    last = min(last + 1, entries.count - 1)
                }
                guard first <= last else { continue }
                let positions = checksPosition ? Array(first ... last) : Array(entries.indices)
                for position in positions {
                    if checksWindowPhotos {
                        covered[position, default: []].formUnion(window.ids)
                    } else {
                        coveredAll.insert(position)
                    }
                }
            }
        }

        var inserted: Set<SkyPhotoID> = []
        var updated: Set<SkyPhotoID> = []
        var inside: Set<SkyPhotoID> = []
        var deleted: Set<SkyPhotoID> = []
        var albums: Set<SkyAlbumID> = []
        for (position, entry) in entries.enumerated() {
            if checksDetails, entry.photos == nil || entry.albums == nil {
                return .unavailable
            }
            let photos = entry.photos ?? empty
            let albumSets = entry.albums ?? emptyAlbums
            if cancelsByOrder {
                inserted.subtract(photos.deleted)
                deleted.subtract(photos.inserted)
            }
            inserted.formUnion(photos.inserted)
            deleted.formUnion(photos.deleted)
            let shield = coveredAll.contains(position) ? photos.updated : (covered[position] ?? [])
            updated.formUnion(photos.updated.subtracting(shield))
            inside.formUnion(photos.updated.intersection(shield))
            albums.formUnion(albumSets.inserted.union(albumSets.updated))
            if countsDeletedAlbums {
                albums.formUnion(albumSets.deleted)
            }
        }
        return .changes(SkyLibraryChanges(
            inserted: inserted,
            updated: outsideWins ? updated : updated.subtracting(inside),
            deleted: deleted,
            changedAlbums: albums,
            updatedInsideSelfWrites: outsideWins ? inside.subtracting(updated) : inside,
            latestToken: latestFromEntries ? (entries.last?.token ?? input.since) : input.since
        ))
    }
}
