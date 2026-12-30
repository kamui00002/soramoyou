//
//  SkyAlbumFetchRulesTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの、専用アルバムの種類と、名前・ID で選ぶ規則のテスト（Kiro sky-photo-auto-album タスク 8.4）
//
//  - 写真ライブラリには触れない。取り出した行（識別子・名前・種類）から選ぶだけの関数を呼ぶ
//  - 決まりを破った点を一覧に集める確かめを 4 つ作り、本物の規則と、わざと壊した作りの両方に同じものを掛ける
//  - 名前に PositiveControl が付くテストが陽性対照。XCTExpectFailure で「本物と同じ確かめが失敗すること」を確かめ、
//    さらに見つけた破れの一覧が、壊した所の分だけであることを確かめる
//  - 確かめの行は、どれも少なくとも 1 つの陽性対照で赤になるようにする
//

import Foundation
import Photos
@testable import Soramoyou
import XCTest

final class SkyAlbumFetchRulesTests: XCTestCase {
    // MARK: - 確かめ 1：専用アルバムとして扱う種類

    /// 種類の表を流し、決まりを破った点を集める（空なら守れている）
    /// - 名前で探すときに取り出す種類は、通常のアルバム（.album・.albumRegular）
    /// - 行を受ける判定は、通常のアルバムだけを扱う（共有・同期・取り込み・スマートアルバムは扱わない）
    private func kindViolations(_ rules: RulesUnderTest) -> [String] {
        var problems: [String] = []
        let searched = rules.searchedKind()
        if searched.type != .album || searched.subtype != .albumRegular {
            problems.append("取り出す種類が通常のアルバムでない")
        }
        for kind in Self.kinds {
            let row = SkyAlbumFetchRules.Row(id: SkyAlbumID(rawValue: "kind"), title: nil, type: kind.type, subtype: kind.subtype)
            let treated = rules.isRegularAlbum(row)
            if treated, !kind.isRegular { problems.append("\(kind.name): 専用アルバムとして扱った") }
            if !treated, kind.isRegular { problems.append("\(kind.name): 専用アルバムとして扱わなかった") }
        }
        return problems
    }

    // MARK: - 確かめ 2：名前で選ぶ

    /// 名前の見本の行から選び、決まりを破った点を集める
    /// - 入れるのは、同じ名前（見た目が同じ合成済み・分解済みの文字を含む）の通常のアルバムだけで、全部入れる
    /// - 取り出した順のまま返す
    private func titledViolations(_ rules: RulesUnderTest) -> [String] {
        var problems: [String] = []
        let chosen = rules.albumsTitled(Self.searchedTitle, Self.titleRows.map(\.row)).map(\.id)
        for sample in Self.titleRows {
            let included = chosen.contains(sample.row.id)
            if included, !sample.isIncluded { problems.append("\(sample.name): 入れた") }
            if !included, sample.isIncluded { problems.append("\(sample.name): 入れなかった") }
        }
        // 並び（入れるべき行が全部あるときだけ見る。足りないときは上の行で分かる）
        let expected = Self.titleRows.filter(\.isIncluded).map(\.row.id)
        if Set(chosen).isSuperset(of: expected), chosen.filter(expected.contains) != expected {
            problems.append("取り出した順でない")
        }
        return problems
    }

    // MARK: - 確かめ 3：ID で選ぶ

    /// ID の見本の組から選び、決まりを破った点を集める（8.7・8.8）
    /// - その ID の通常のアルバムだけを返す。ほかの ID・通常でない種類のアルバムは使わない
    private func idViolations(_ rules: RulesUnderTest) -> [String] {
        var problems: [String] = []
        for sample in Self.idSamples {
            let chosen = rules.albumByID(Self.wantedID, sample.rows)?.id
            if chosen != sample.expected { problems.append("\(sample.name): 選んだアルバムがちがう") }
        }
        return problems
    }

    // MARK: - 確かめ 4：画面に出す名前

    /// 名前の見本を流し、決まりを破った点を集める（名前が nil なら空の文字列・ほかはそのまま）
    private func displayTitleViolations(_ rules: RulesUnderTest) -> [String] {
        var problems: [String] = []
        if rules.displayTitle(nil) != "" { problems.append("名前が無いときに空の文字列でない") }
        if rules.displayTitle("見本の名前") != "見本の名前" { problems.append("名前をそのまま出さない") }
        return problems
    }

    // MARK: - 本物の規則

    func testOnlyRegularAlbumsAreDedicatedKind() {
        XCTAssertEqual(kindViolations(RulesUnderTest()), [])
    }

    func testAlbumsTitledChoosesAllSameNamedRegularAlbumsInOrder() {
        XCTAssertEqual(titledViolations(RulesUnderTest()), [])
    }

    func testAlbumByIDChoosesOnlyRegularAlbumWithThatID() {
        XCTAssertEqual(idViolations(RulesUnderTest()), [])
    }

    func testDisplayTitleUsesEmptyStringForMissingTitle() {
        XCTAssertEqual(displayTitleViolations(RulesUnderTest()), [])
    }

    // MARK: - 陽性対照（種類）

    /// 陽性対照 K1：種類（.album）だけを見て、細かい種類を見ない作り
    func testKindPositiveControlK1TypeOnly() {
        var rules = RulesUnderTest()
        rules.isRegularAlbum = { $0.type == .album }
        expectViolations(kindViolations(rules), [
            "共有アルバム: 専用アルバムとして扱った",
            "同期したアルバム: 専用アルバムとして扱った",
            "同期したイベント: 専用アルバムとして扱った",
            "同期した人物: 専用アルバムとして扱った",
            "取り込んだアルバム: 専用アルバムとして扱った",
            "マイフォトストリーム: 専用アルバムとして扱った",
        ])
    }

    /// 陽性対照 K2：細かい種類（.albumRegular）だけを見て、種類を見ない作り
    func testKindPositiveControlK2SubtypeOnly() {
        var rules = RulesUnderTest()
        rules.isRegularAlbum = { $0.subtype == .albumRegular }
        expectViolations(kindViolations(rules), ["種類がスマートアルバムで細かい種類が通常: 専用アルバムとして扱った"])
    }

    /// 陽性対照 K3：名前で探すときに、細かい種類を絞らずに取り出す作り
    func testKindPositiveControlK3SearchesAnySubtype() {
        var rules = RulesUnderTest()
        rules.searchedKind = { (.album, .any) }
        expectViolations(kindViolations(rules), ["取り出す種類が通常のアルバムでない"])
    }

    /// 陽性対照 K4：いつも扱わない作り
    func testKindPositiveControlK4NeverRegular() {
        var rules = RulesUnderTest()
        rules.isRegularAlbum = { _ in false }
        expectViolations(kindViolations(rules), ["通常のアルバム: 専用アルバムとして扱わなかった"])
    }

    /// 陽性対照 K5：種類を見ずに、いつも扱う作り
    func testKindPositiveControlK5AlwaysRegular() {
        var rules = RulesUnderTest()
        rules.isRegularAlbum = { _ in true }
        expectViolations(kindViolations(rules), Self.kinds.filter { !$0.isRegular }.map { "\($0.name): 専用アルバムとして扱った" })
    }

    // MARK: - 陽性対照（名前）

    /// 陽性対照 T1：大文字と小文字・全角と半角を同じにする作り
    func testTitledPositiveControlT1CaseAndWidthInsensitive() {
        var rules = RulesUnderTest()
        rules.albumsTitled = Self.titledBy { candidate, title in
            candidate?.compare(title, options: [.caseInsensitive, .widthInsensitive]) == .orderedSame
        }
        expectViolations(titledViolations(rules), ["大文字と小文字がちがう: 入れた", "縦棒が半角: 入れた"])
    }

    /// 陽性対照 T2：前後の空白を削ってから比べる作り
    func testTitledPositiveControlT2TrimsWhitespace() {
        var rules = RulesUnderTest()
        rules.albumsTitled = Self.titledBy { candidate, title in
            candidate?.trimmingCharacters(in: .whitespaces) == title
        }
        expectViolations(titledViolations(rules), ["前に空白: 入れた", "後ろに空白: 入れた"])
    }

    /// 陽性対照 T3：前方一致で比べる作り
    func testTitledPositiveControlT3PrefixMatch() {
        var rules = RulesUnderTest()
        rules.albumsTitled = Self.titledBy { candidate, title in
            candidate?.hasPrefix(title) ?? false
        }
        expectViolations(titledViolations(rules), ["後ろに空白: 入れた", "後ろに文字が続く: 入れた"])
    }

    /// 陽性対照 T4：名前だけを見て、種類を見ない作り
    func testTitledPositiveControlT4IgnoresKind() {
        var rules = RulesUnderTest()
        rules.albumsTitled = { title, rows in rows.filter { $0.title == title } }
        expectViolations(titledViolations(rules), [
            "共有アルバム: 入れた",
            "スマートアルバム: 入れた",
            "同期したアルバム: 入れた",
            "取り込んだアルバム: 入れた",
        ])
    }

    /// 陽性対照 T5：同じ名前の最初の 1 つだけを返す作り
    func testTitledPositiveControlT5FirstOnly() {
        var rules = RulesUnderTest()
        rules.albumsTitled = { title, rows in Array(SkyAlbumFetchRules.albums(titled: title, in: rows).prefix(1)) }
        expectViolations(titledViolations(rules), ["同じ名前の 2 つ目: 入れなかった", "分解済みの濁点: 入れなかった"])
    }

    /// 陽性対照 T6：Unicode のスカラーの並びで比べる作り（見た目が同じ分解済みの文字を別にする）
    func testTitledPositiveControlT6ComparesScalars() {
        var rules = RulesUnderTest()
        rules.albumsTitled = Self.titledBy { candidate, title in
            candidate.map { Array($0.unicodeScalars) == Array(title.unicodeScalars) } ?? false
        }
        expectViolations(titledViolations(rules), ["分解済みの濁点: 入れなかった"])
    }

    /// 陽性対照 T7：名前が nil のアルバムを、探した名前と同じにする作り
    func testTitledPositiveControlT7MissingTitleMatches() {
        var rules = RulesUnderTest()
        rules.albumsTitled = Self.titledBy { candidate, title in
            (candidate ?? title) == title
        }
        expectViolations(titledViolations(rules), ["名前が無い: 入れた"])
    }

    /// 陽性対照 T8：同じ名前が 2 つ以上なら何も返さない作り（試作の素材のアルバムの選び方）
    func testTitledPositiveControlT8EmptyWhenAmbiguous() {
        var rules = RulesUnderTest()
        rules.albumsTitled = { title, rows in
            let matched = SkyAlbumFetchRules.albums(titled: title, in: rows)
            return matched.count == 1 ? matched : []
        }
        expectViolations(titledViolations(rules), [
            "同じ名前の 1 つ目: 入れなかった",
            "同じ名前の 2 つ目: 入れなかった",
            "分解済みの濁点: 入れなかった",
        ])
    }

    /// 陽性対照 T9：取り出した順を逆にする作り
    func testTitledPositiveControlT9ReversesOrder() {
        var rules = RulesUnderTest()
        rules.albumsTitled = { title, rows in Array(SkyAlbumFetchRules.albums(titled: title, in: rows).reversed()) }
        expectViolations(titledViolations(rules), ["取り出した順でない"])
    }

    // MARK: - 陽性対照（ID）

    /// 陽性対照 I1：ID を見ずに、取り出した最初の通常のアルバムを使う作り
    func testIDPositiveControlI1IgnoresID() {
        var rules = RulesUnderTest()
        rules.albumByID = { _, rows in rows.first(where: SkyAlbumFetchRules.isRegularAlbum) }
        expectViolations(idViolations(rules), ["ほかの ID だけ: 選んだアルバムがちがう", "ほかの ID が先: 選んだアルバムがちがう"])
    }

    /// 陽性対照 I2：ID だけを見て、種類を見ない作り
    func testIDPositiveControlI2IgnoresKind() {
        var rules = RulesUnderTest()
        rules.albumByID = { id, rows in rows.first { $0.id == id } }
        expectViolations(idViolations(rules), ["スマートアルバム: 選んだアルバムがちがう", "共有アルバム: 選んだアルバムがちがう"])
    }

    /// 陽性対照 I3：いつも「無い」を返す作り
    func testIDPositiveControlI3AlwaysMissing() {
        var rules = RulesUnderTest()
        rules.albumByID = { _, _ in nil }
        expectViolations(idViolations(rules), ["通常のアルバム: 選んだアルバムがちがう", "ほかの ID が先: 選んだアルバムがちがう"])
    }

    // MARK: - 陽性対照（画面に出す名前）

    /// 陽性対照 D1：名前が nil のとき、設定の専用アルバムの名前を出す作り
    func testDisplayTitlePositiveControlD1MissingAsConfiguredTitle() {
        var rules = RulesUnderTest()
        rules.displayTitle = { $0 ?? SkyAlbumConfiguration.decided(runsIOS17OrLater: true).albumTitle }
        expectViolations(displayTitleViolations(rules), ["名前が無いときに空の文字列でない"])
    }

    /// 陽性対照 D2：いつも空の文字列を出す作り
    func testDisplayTitlePositiveControlD2AlwaysEmpty() {
        var rules = RulesUnderTest()
        rules.displayTitle = { _ in "" }
        expectViolations(displayTitleViolations(rules), ["名前をそのまま出さない"])
    }

    // MARK: - 道具

    /// 本物と同じ「破れなし」の確かめが失敗することと、破れの一覧が壊した所の分だけであることを確かめる
    private func expectViolations(_ problems: [String], _ expected: [String], line: UInt = #line) {
        XCTExpectFailure("壊した作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [], line: line)
        }
        XCTAssertEqual(problems, expected, line: line)
    }

    /// 種類は本物の判定で見て、名前の比べ方だけを取り替えた作り
    private static func titledBy(
        _ sameTitle: @escaping (String?, String) -> Bool
    ) -> (String, [SkyAlbumFetchRules.Row]) -> [SkyAlbumFetchRules.Row] {
        { title, rows in rows.filter { SkyAlbumFetchRules.isRegularAlbum($0) && sameTitle($0.title, title) } }
    }

    // MARK: - 見本の値（写真ライブラリの値ではない）

    /// 種類の見本（通常のアルバムだけが専用アルバムとして扱える）
    private struct KindSample {
        let name: String
        let type: PHAssetCollectionType
        let subtype: PHAssetCollectionSubtype
        let isRegular: Bool
    }

    private static let kinds: [KindSample] = [
        KindSample(name: "通常のアルバム", type: .album, subtype: .albumRegular, isRegular: true),
        KindSample(name: "共有アルバム", type: .album, subtype: .albumCloudShared, isRegular: false),
        KindSample(name: "同期したアルバム", type: .album, subtype: .albumSyncedAlbum, isRegular: false),
        KindSample(name: "同期したイベント", type: .album, subtype: .albumSyncedEvent, isRegular: false),
        KindSample(name: "同期した人物", type: .album, subtype: .albumSyncedFaces, isRegular: false),
        KindSample(name: "取り込んだアルバム", type: .album, subtype: .albumImported, isRegular: false),
        KindSample(name: "マイフォトストリーム", type: .album, subtype: .albumMyPhotoStream, isRegular: false),
        KindSample(name: "スマートアルバム", type: .smartAlbum, subtype: .smartAlbumUserLibrary, isRegular: false),
        KindSample(name: "種類がスマートアルバムで細かい種類が通常", type: .smartAlbum, subtype: .albumRegular, isRegular: false),
    ]

    /// 名前の見本の行
    private struct TitleSample {
        let name: String
        let row: SkyAlbumFetchRules.Row
        let isIncluded: Bool
    }

    /// 探す名前の見本（英字・全角の縦棒・濁点を含め、比べ方の違いが出るようにした）
    private static let searchedTitle = "Sky｜そらが"

    private static func titleRow(
        _ name: String,
        _ title: String?,
        _ type: PHAssetCollectionType = .album,
        _ subtype: PHAssetCollectionSubtype = .albumRegular,
        included: Bool
    ) -> TitleSample {
        TitleSample(
            name: name,
            row: SkyAlbumFetchRules.Row(id: SkyAlbumID(rawValue: "title-\(name)"), title: title, type: type, subtype: subtype),
            isIncluded: included
        )
    }

    /// 取り出した順に並んだ名前の見本の行
    private static let titleRows: [TitleSample] = [
        titleRow("同じ名前の 1 つ目", "Sky｜そらが", included: true),
        titleRow("大文字と小文字がちがう", "sky｜そらが", included: false),
        titleRow("同じ名前の 2 つ目", "Sky｜そらが", included: true),
        titleRow("縦棒が半角", "Sky|そらが", included: false),
        titleRow("前に空白", " Sky｜そらが", included: false),
        titleRow("後ろに空白", "Sky｜そらが ", included: false),
        titleRow("後ろに文字が続く", "Sky｜そらが2", included: false),
        titleRow("名前が無い", nil, included: false),
        // 「が」を「か」＋濁点の結合文字に分けた形（見た目は同じ）
        titleRow("分解済みの濁点", "Sky｜そらか\u{3099}", included: true),
        titleRow("共有アルバム", "Sky｜そらが", .album, .albumCloudShared, included: false),
        titleRow("スマートアルバム", "Sky｜そらが", .smartAlbum, .smartAlbumUserLibrary, included: false),
        titleRow("同期したアルバム", "Sky｜そらが", .album, .albumSyncedAlbum, included: false),
        titleRow("取り込んだアルバム", "Sky｜そらが", .album, .albumImported, included: false),
    ]

    /// ID の見本の組
    private struct IDSample {
        let name: String
        let rows: [SkyAlbumFetchRules.Row]
        let expected: SkyAlbumID?
    }

    /// 探す ID の見本
    private static let wantedID = SkyAlbumID(rawValue: "album-wanted")
    private static let otherID = SkyAlbumID(rawValue: "album-other")

    private static func idRow(
        _ id: SkyAlbumID,
        _ type: PHAssetCollectionType = .album,
        _ subtype: PHAssetCollectionSubtype = .albumRegular
    ) -> SkyAlbumFetchRules.Row {
        SkyAlbumFetchRules.Row(id: id, title: "見本", type: type, subtype: subtype)
    }

    private static let idSamples: [IDSample] = [
        IDSample(name: "通常のアルバム", rows: [idRow(wantedID)], expected: wantedID),
        IDSample(name: "ほかの ID だけ", rows: [idRow(otherID)], expected: nil),
        IDSample(name: "スマートアルバム", rows: [idRow(wantedID, .smartAlbum, .smartAlbumUserLibrary)], expected: nil),
        IDSample(name: "共有アルバム", rows: [idRow(wantedID, .album, .albumCloudShared)], expected: nil),
        IDSample(name: "ほかの ID が先", rows: [idRow(otherID), idRow(wantedID)], expected: wantedID),
    ]
}

// MARK: - 確かめに掛ける規則の形（このファイルの中だけ）

/// 本物の規則も壊した作りも、この形に合わせて確かめに掛ける（既定は本物）
private struct RulesUnderTest {
    var searchedKind: () -> (type: PHAssetCollectionType, subtype: PHAssetCollectionSubtype) = {
        (SkyAlbumFetchRules.searchedType, SkyAlbumFetchRules.searchedSubtype)
    }

    var isRegularAlbum: (SkyAlbumFetchRules.Row) -> Bool = SkyAlbumFetchRules.isRegularAlbum
    var albumsTitled: (String, [SkyAlbumFetchRules.Row]) -> [SkyAlbumFetchRules.Row] = SkyAlbumFetchRules.albums(titled:in:)
    var albumByID: (SkyAlbumID, [SkyAlbumFetchRules.Row]) -> SkyAlbumFetchRules.Row? = SkyAlbumFetchRules.album(_:in:)
    var displayTitle: (String?) -> String = SkyAlbumFetchRules.displayTitle
}
