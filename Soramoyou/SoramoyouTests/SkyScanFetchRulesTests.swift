//
//  SkyScanFetchRulesTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの、スキャンの対象と今もある写真を取り出す条件のテスト（Kiro sky-photo-auto-album タスク 8.2）
//
//  - 写真ライブラリには触れない。PHFetchOptions を組むだけの関数と、取り出した行から選ぶだけの関数を呼ぶ
//  - 述語は Foundation の evaluate で確かめる。これは PhotoKit が同じに解釈する証拠ではない（本物は実機で見る）
//  - 決まりを破った点を一覧に集める確かめを 3 つ作り、本物の条件と、わざと壊した作りの両方に同じものを掛ける
//  - 非表示・バーストの残りは、既定値と決めた値がどちらも「入れない」。決めた値だけで確かめると、値を写さない作りでも
//    緑になるので、範囲の値は true と false の両方で確かめる
//  - 名前に PositiveControl が付くテストが陽性対照。XCTExpectFailure で「本物と同じ確かめが失敗すること」を確かめ、
//    さらに見つけた破れの一覧が、壊した所の分だけであることを確かめる
//

import Foundation
import Photos
@testable import Soramoyou
import XCTest

final class SkyScanFetchRulesTests: XCTestCase {
    /// 決めたスキャンの範囲（値の正は設定のファイル）
    private static let decidedScope = SkyAlbumConfiguration.decided(runsIOS17OrLater: true).scanScope

    // MARK: - 確かめ 1：スキャンの対象を取り出す条件

    /// 取り出す条件を組み、決まりを破った点を集める（空なら守れている）
    private func fetchOptionsViolations(_ rules: RulesUnderTest) -> [String] {
        var problems: [String] = []
        let decided = rules.scanFetchOptions(Self.decidedScope)

        // 取り出す元（2.7・2.9）。明示して、自分のライブラリを入れ、共有アルバムを入れない
        let sources = decided.includeAssetSourceTypes
        if sources.isEmpty {
            problems.append("取り出す元を明示していない")
        } else {
            if !sources.contains(.typeUserLibrary) { problems.append("自分のライブラリを入れない") }
            if sources.contains(.typeCloudShared) { problems.append("共有アルバムを入れた") }
        }
        // 新しい順（2.7・5.13）
        if Self.sortKeys(decided) != ["creationDate/false"] { problems.append("新しい順でない") }
        // 静止画だけ（2.7）。古い写真も落とさない（期間の上限なし・5.13）
        if !Self.passes(decided, .image, Self.veryOld) { problems.append("静止画を落とした") }
        if Self.passes(decided, .video, Self.boundary) { problems.append("動画を入れた") }

        // 範囲の値を写すか（D19）。既定と同じ値だけでは分からないので、false と true の両方で見る
        for value in [false, true] {
            var hidden = Self.decidedScope
            hidden.includesHiddenPhotos = value
            if rules.scanFetchOptions(hidden).includeHiddenAssets != value {
                problems.append("非表示の値(\(value))を写していない")
            }
            var synced = Self.decidedScope
            synced.includesComputerSyncedPhotos = value
            if rules.scanFetchOptions(synced).includeAssetSourceTypes.contains(.typeiTunesSynced) != value {
                problems.append("同期した写真の値(\(value))を写していない")
            }
            var burst = Self.decidedScope
            burst.includesNonRepresentativeBurstPhotos = value
            if rules.scanFetchOptions(burst).includeAllBurstAssets != value {
                problems.append("バーストの残りの値(\(value))を写していない")
            }
        }

        // 期間の値（決めた値は nil。値が入ったときに写すか・D2）
        var dated = Self.decidedScope
        dated.createdOnOrAfter = Self.boundary
        let datedOptions = rules.scanFetchOptions(dated)
        if Self.passes(datedOptions, .image, Self.boundary.addingTimeInterval(-1))
            || !Self.passes(datedOptions, .image, Self.boundary)
        {
            problems.append("期間の値を写していない")
        }
        if Self.passes(datedOptions, .video, Self.boundary.addingTimeInterval(1)) {
            problems.append("期間つきで動画を入れた")
        }

        // 枚数の値は取り出す条件に入れない（スクリーンショットを外した後に数えるため・2.11）
        var limited = Self.decidedScope
        limited.maximumCount = 2
        if rules.scanFetchOptions(limited).fetchLimit != 0 { problems.append("枚数の上限を取得に入れた") }
        return problems
    }

    // MARK: - 確かめ 2：取り出した行から選ぶ

    /// 行から対象を選び、決まりを破った点を集める
    private func selectionViolations(_ rules: RulesUnderTest) -> [String] {
        var problems: [String] = []
        let rows = Self.mixedRows

        // 普通の静止画は、並びを変えずに全部残る
        let decided = rules.selectScanTargets(rows, Self.decidedScope)
        if decided.filter(Self.plainIDs.contains) != Self.plainIDs {
            problems.append("静止画の順か中身が違う")
        }

        // 範囲の値を写すか（D1・D3）。false と true の両方で見る
        for value in [false, true] {
            var live = Self.decidedScope
            live.includesLivePhotos = value
            if rules.selectScanTargets(rows, live).contains(Self.liveID) != value {
                problems.append("Live Photo の値(\(value))を写していない")
            }
            var shots = Self.decidedScope
            shots.excludesScreenshots = value
            let chosen = rules.selectScanTargets(rows, shots)
            let containsShots = Self.screenshotIDs.allSatisfy(chosen.contains)
            let containsNoShot = !Self.screenshotIDs.contains(where: chosen.contains)
            if value ? !containsNoShot : !containsShots {
                problems.append("スクリーンショットの値(\(value))を写していない")
            }
        }

        // 枚数の上限なし（5.13）
        let many = (0 ..< 1000).map { SkyScanFetchRules.Row(id: SkyPhotoID(rawValue: "many-\($0)"), mediaSubtypes: []) }
        if rules.selectScanTargets(many, Self.decidedScope).count != many.count {
            problems.append("枚数の上限をかけた")
        }

        // 上限があるときは、スクリーンショットを外した後に数える（2.11）
        var limited = Self.decidedScope
        limited.maximumCount = 2
        let limitedRows = [Self.shot1, Self.plain1, Self.shot2, Self.plain2, Self.plain3]
        if rules.selectScanTargets(limitedRows, limited) != [Self.plain1.id, Self.plain2.id] {
            problems.append("上限までの選び方が違う")
        }
        return problems
    }

    // MARK: - 確かめ 3：今もある写真を確かめる条件

    /// 今もある写真を確かめる条件を組み、決まりを破った点を集める
    private func existenceViolations(_ rules: RulesUnderTest) -> [String] {
        var problems: [String] = []
        let options = rules.existenceFetchOptions()
        // 見ているのは条件の値だけ。非表示のアルバムの認証がオンの端末（初期設定）では、true でも OS は非表示の写真を返さない
        // （公式の PHAsset.isHidden の頁）。この確かめが緑でも、非表示の写真が「消えた」にならないとは言えない
        if !options.includeHiddenAssets { problems.append("非表示にしただけの写真を消えたにする") }
        if !options.includeAllBurstAssets { problems.append("バーストの残りを消えたにする") }
        if options.includeAssetSourceTypes != [.typeUserLibrary, .typeCloudShared, .typeiTunesSynced] {
            problems.append("取り出す元を絞った")
        }
        if options.predicate != nil { problems.append("条件を掛けた") }
        if options.fetchLimit != 0 { problems.append("枚数の上限をかけた") }
        return problems
    }

    // MARK: - 本物の条件

    func testScanFetchOptionsFollowScope() {
        XCTAssertEqual(fetchOptionsViolations(RulesUnderTest()), [])
    }

    func testSelectionExcludesScreenshotsBeforeCountingAndKeepsOrder() {
        XCTAssertEqual(selectionViolations(RulesUnderTest()), [])
    }

    func testExistenceFetchOptionsDoNotApplyScanScope() {
        XCTAssertEqual(existenceViolations(RulesUnderTest()), [])
    }

    // MARK: - 陽性対照（取り出す条件）

    /// 陽性対照 F1：取り出す元を明示しない作り
    func testFetchOptionsPositiveControlF1NoExplicitSources() {
        var rules = RulesUnderTest()
        rules.scanFetchOptions = Self.tweaked { $0.includeAssetSourceTypes = [] }
        expectViolations(fetchOptionsViolations(rules), ["取り出す元を明示していない", "同期した写真の値(true)を写していない"])
    }

    /// 陽性対照 F2：共有アルバムも入れる作り
    func testFetchOptionsPositiveControlF2IncludesSharedAlbums() {
        var rules = RulesUnderTest()
        rules.scanFetchOptions = Self.tweaked { $0.includeAssetSourceTypes.insert(.typeCloudShared) }
        expectViolations(fetchOptionsViolations(rules), ["共有アルバムを入れた"])
    }

    /// 陽性対照 F3：非表示の値を写さない作り（既定のまま）。決めた値だけの確かめなら緑に化ける
    func testFetchOptionsPositiveControlF3HiddenNotMapped() {
        var rules = RulesUnderTest()
        rules.scanFetchOptions = Self.tweaked { $0.includeHiddenAssets = false }
        expectViolations(fetchOptionsViolations(rules), ["非表示の値(true)を写していない"])
    }

    /// 陽性対照 F4：同期した写真の値を写さない作り（いつも自分のライブラリだけ）
    func testFetchOptionsPositiveControlF4SyncedNotMapped() {
        var rules = RulesUnderTest()
        rules.scanFetchOptions = Self.tweaked { $0.includeAssetSourceTypes = .typeUserLibrary }
        expectViolations(fetchOptionsViolations(rules), ["同期した写真の値(true)を写していない"])
    }

    /// 陽性対照 F5：バーストの残りの値を写さない作り（既定のまま）。決めた値だけの確かめなら緑に化ける
    func testFetchOptionsPositiveControlF5BurstNotMapped() {
        var rules = RulesUnderTest()
        rules.scanFetchOptions = Self.tweaked { $0.includeAllBurstAssets = false }
        expectViolations(fetchOptionsViolations(rules), ["バーストの残りの値(true)を写していない"])
    }

    /// 陽性対照 F6：D19 の 3 つをいつも「入れる」にする作り（false の側の確かめが効くか）
    func testFetchOptionsPositiveControlF6AlwaysIncludesD19() {
        var rules = RulesUnderTest()
        rules.scanFetchOptions = Self.tweaked { options in
            options.includeHiddenAssets = true
            options.includeAllBurstAssets = true
            options.includeAssetSourceTypes.insert(.typeiTunesSynced)
        }
        expectViolations(
            fetchOptionsViolations(rules),
            ["非表示の値(false)を写していない", "同期した写真の値(false)を写していない", "バーストの残りの値(false)を写していない"]
        )
    }

    /// 陽性対照 F7：静止画の条件を落とした作り（動画も入る）
    func testFetchOptionsPositiveControlF7NoMediaTypeCondition() {
        var rules = RulesUnderTest()
        rules.scanFetchOptions = { scope in
            let options = SkyScanFetchRules.scanFetchOptions(for: scope)
            options.predicate = scope.createdOnOrAfter.map { NSPredicate(format: "creationDate >= %@", $0 as NSDate) }
            return options
        }
        expectViolations(fetchOptionsViolations(rules), ["動画を入れた", "期間つきで動画を入れた"])
    }

    /// 陽性対照 F8：古い順に並べる作り
    func testFetchOptionsPositiveControlF8OldestFirst() {
        var rules = RulesUnderTest()
        rules.scanFetchOptions = Self.tweaked { $0.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)] }
        expectViolations(fetchOptionsViolations(rules), ["新しい順でない"])
    }

    /// 陽性対照 F9：期間の値を写さない作り
    func testFetchOptionsPositiveControlF9PeriodNotMapped() {
        var rules = RulesUnderTest()
        rules.scanFetchOptions = Self.tweaked { $0.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue) }
        expectViolations(fetchOptionsViolations(rules), ["期間の値を写していない"])
    }

    /// 陽性対照 F10：枚数の上限を取り出す条件に入れる作り（スクリーンショットが枠を食う）
    func testFetchOptionsPositiveControlF10FetchLimitUsed() {
        var rules = RulesUnderTest()
        rules.scanFetchOptions = { scope in
            let options = SkyScanFetchRules.scanFetchOptions(for: scope)
            options.fetchLimit = scope.maximumCount ?? 0
            return options
        }
        expectViolations(fetchOptionsViolations(rules), ["枚数の上限を取得に入れた"])
    }

    /// 陽性対照 F11：自分のライブラリの代わりに、パソコンから同期した写真だけを取る作り
    /// （取り出す元は空でないので F1 の行では捕まらない。同期した写真を外す値も写らない）
    func testFetchOptionsPositiveControlF11SyncedInsteadOfUserLibrary() {
        var rules = RulesUnderTest()
        rules.scanFetchOptions = Self.tweaked { $0.includeAssetSourceTypes = .typeiTunesSynced }
        expectViolations(fetchOptionsViolations(rules), ["自分のライブラリを入れない", "同期した写真の値(false)を写していない"])
    }

    /// 陽性対照 F12：範囲に日付が無いのに期間を掛けて、古い写真を落とす作り（動画は入らないままなので、動画の行では捕まらない）
    func testFetchOptionsPositiveControlF12DropsOldPhotos() {
        var rules = RulesUnderTest()
        rules.scanFetchOptions = Self.tweaked {
            $0.predicate = NSPredicate(
                format: "mediaType == %d AND creationDate >= %@",
                PHAssetMediaType.image.rawValue,
                Self.boundary as NSDate
            )
        }
        expectViolations(fetchOptionsViolations(rules), ["静止画を落とした"])
    }

    // MARK: - 陽性対照（行から選ぶ）

    /// 陽性対照 S1：スクリーンショットを外さない作り
    func testSelectionPositiveControlS1KeepsScreenshots() {
        var rules = RulesUnderTest()
        rules.selectScanTargets = Self.selecting { $0.excludesScreenshots = false }
        expectViolations(selectionViolations(rules), ["スクリーンショットの値(true)を写していない", "上限までの選び方が違う"])
    }

    /// 陽性対照 S2：枚数の上限を、スクリーンショットを外す前に数える作り
    func testSelectionPositiveControlS2CountsScreenshotsTowardLimit() {
        var rules = RulesUnderTest()
        rules.selectScanTargets = { rows, scope in
            let head = scope.maximumCount.map { Array(rows.prefix($0)) } ?? rows
            var unlimited = scope
            unlimited.maximumCount = nil
            return SkyScanFetchRules.selectScanTargets(from: head, scope: unlimited)
        }
        expectViolations(selectionViolations(rules), ["上限までの選び方が違う"])
    }

    /// 陽性対照 S3：Live Photo をいつも外す作り
    func testSelectionPositiveControlS3AlwaysDropsLivePhotos() {
        var rules = RulesUnderTest()
        rules.selectScanTargets = Self.selecting { $0.includesLivePhotos = false }
        expectViolations(selectionViolations(rules), ["Live Photo の値(true)を写していない"])
    }

    /// 陽性対照 S4：Live Photo をいつも入れる作り
    func testSelectionPositiveControlS4AlwaysKeepsLivePhotos() {
        var rules = RulesUnderTest()
        rules.selectScanTargets = Self.selecting { $0.includesLivePhotos = true }
        expectViolations(selectionViolations(rules), ["Live Photo の値(false)を写していない"])
    }

    /// 陽性対照 S5：上限が無いときも 500 枚で切る作り
    func testSelectionPositiveControlS5CapsWithoutLimit() {
        var rules = RulesUnderTest()
        rules.selectScanTargets = Self.selecting { $0.maximumCount = $0.maximumCount ?? 500 }
        expectViolations(selectionViolations(rules), ["枚数の上限をかけた"])
    }

    /// 陽性対照 S6：スクリーンショットをいつも外す作り
    func testSelectionPositiveControlS6AlwaysDropsScreenshots() {
        var rules = RulesUnderTest()
        rules.selectScanTargets = Self.selecting { $0.excludesScreenshots = true }
        expectViolations(selectionViolations(rules), ["スクリーンショットの値(false)を写していない"])
    }

    /// 陽性対照 S7：並びを逆にする作り
    func testSelectionPositiveControlS7ReversesOrder() {
        var rules = RulesUnderTest()
        rules.selectScanTargets = { rows, scope in
            SkyScanFetchRules.selectScanTargets(from: rows.reversed(), scope: scope)
        }
        expectViolations(selectionViolations(rules), ["静止画の順か中身が違う", "上限までの選び方が違う"])
    }

    // MARK: - 陽性対照（今もある写真）

    /// 陽性対照 E1：スキャンの範囲で今もあるかを確かめる作り
    func testExistencePositiveControlE1UsesScanScope() {
        var rules = RulesUnderTest()
        rules.existenceFetchOptions = { SkyScanFetchRules.scanFetchOptions(for: Self.decidedScope) }
        expectViolations(
            existenceViolations(rules),
            ["非表示にしただけの写真を消えたにする", "バーストの残りを消えたにする", "取り出す元を絞った", "条件を掛けた"]
        )
    }

    /// 陽性対照 E2：非表示を含める指定だけを落とした作り
    func testExistencePositiveControlE2HiddenNotIncluded() {
        var rules = RulesUnderTest()
        rules.existenceFetchOptions = {
            let options = SkyScanFetchRules.existenceFetchOptions()
            options.includeHiddenAssets = false
            return options
        }
        expectViolations(existenceViolations(rules), ["非表示にしただけの写真を消えたにする"])
    }

    /// 陽性対照 E3：今もある写真の確かめに枚数の上限を掛ける作り（上限を超えた分が「消えた」になる）
    func testExistencePositiveControlE3FetchLimitUsed() {
        var rules = RulesUnderTest()
        rules.existenceFetchOptions = {
            let options = SkyScanFetchRules.existenceFetchOptions()
            options.fetchLimit = 100
            return options
        }
        expectViolations(existenceViolations(rules), ["枚数の上限をかけた"])
    }

    // MARK: - 道具

    /// 本物と同じ「破れなし」の確かめが失敗することと、破れの一覧が壊した所の分だけであることを確かめる
    private func expectViolations(_ problems: [String], _ expected: [String], line: UInt = #line) {
        XCTExpectFailure("壊した作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [], line: line)
        }
        XCTAssertEqual(problems, expected, line: line)
    }

    /// 本物の取り出す条件に、手を 1 つ加えた作り
    private static func tweaked(_ change: @escaping (PHFetchOptions) -> Void) -> (SkyScanScope) -> PHFetchOptions {
        { scope in
            let options = SkyScanFetchRules.scanFetchOptions(for: scope)
            change(options)
            return options
        }
    }

    /// 本物の選び方に、範囲を書き換えてから渡す作り
    private static func selecting(_ change: @escaping (inout SkyScanScope) -> Void) -> ([SkyScanFetchRules.Row], SkyScanScope) -> [SkyPhotoID] {
        { rows, scope in
            var changed = scope
            change(&changed)
            return SkyScanFetchRules.selectScanTargets(from: rows, scope: changed)
        }
    }

    /// 並べる条件を「キー/昇順か」の文字列に直す
    private static func sortKeys(_ options: PHFetchOptions) -> [String] {
        (options.sortDescriptors ?? []).map { "\($0.key ?? "")/\($0.ascending)" }
    }

    /// 述語を Foundation で評価し、その種類と撮影日時の写真が残るかを返す（述語なしは全部残る）
    private static func passes(_ options: PHFetchOptions, _ mediaType: PHAssetMediaType, _ created: Date) -> Bool {
        let values: [String: Any] = [
            "mediaType": NSNumber(value: mediaType.rawValue),
            "creationDate": created as NSDate,
        ]
        return options.predicate?.evaluate(with: values) ?? true
    }

    // MARK: - 見本の値（写真ライブラリの値ではない）

    /// 期間の境目（見本の日時）
    private static let boundary = Date(timeIntervalSince1970: 1_000_000_000)
    /// とても古い見本の日時
    private static let veryOld = Date(timeIntervalSince1970: 0)

    private static let plain1 = SkyScanFetchRules.Row(id: SkyPhotoID(rawValue: "plain-1"), mediaSubtypes: [])
    private static let plain2 = SkyScanFetchRules.Row(id: SkyPhotoID(rawValue: "plain-2"), mediaSubtypes: .photoPanorama)
    private static let plain3 = SkyScanFetchRules.Row(id: SkyPhotoID(rawValue: "plain-3"), mediaSubtypes: .photoHDR)
    private static let live = SkyScanFetchRules.Row(id: SkyPhotoID(rawValue: "live-1"), mediaSubtypes: .photoLive)
    private static let shot1 = SkyScanFetchRules.Row(id: SkyPhotoID(rawValue: "shot-1"), mediaSubtypes: .photoScreenshot)
    private static let shot2 = SkyScanFetchRules.Row(id: SkyPhotoID(rawValue: "shot-2"), mediaSubtypes: .photoScreenshot)

    /// 新しい順に並んだ見本の行（普通の静止画・Live Photo・スクリーンショットが混ざる）
    private static let mixedRows = [plain1, shot1, live, plain2, shot2, plain3]
    private static let plainIDs = [plain1.id, plain2.id, plain3.id]
    private static let liveID = live.id
    private static let screenshotIDs = [shot1.id, shot2.id]
}

// MARK: - 確かめに掛ける条件の形（このファイルの中だけ）

/// 本物の条件も壊した作りも、この形に合わせて確かめに掛ける（既定は本物）
private struct RulesUnderTest {
    var scanFetchOptions: (SkyScanScope) -> PHFetchOptions = SkyScanFetchRules.scanFetchOptions(for:)
    var selectScanTargets: ([SkyScanFetchRules.Row], SkyScanScope) -> [SkyPhotoID] = SkyScanFetchRules.selectScanTargets(from:scope:)
    var existenceFetchOptions: () -> PHFetchOptions = SkyScanFetchRules.existenceFetchOptions
}
