//
//  SkyAlbumCopyTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの画面の文言のテスト（Kiro sky-photo-auto-album タスク13.2・要件13.1〜13.5）
//
//  - 文の中身そのものは写さない（文の正は SkyAlbumCopy の 1 か所だけ）。表には、行ごとに当てる項目
//    （写真アプリ・アルバム・削除の語が無い・残ります など）だけを書き、文がその項目を守るかを見る
//  - 項目は、タスク13.2 の承認済みの案（2026-11-30）の文言の一覧の列から写した。要件の文と一致すべき行（要の行）の
//    期待の文は requirements.md から手で写した（実装から作らない）。表を変えたら、陽性対照の期待も同時に変えること
//  - 確かめは 4 つに分ける（文の表・名前の表・印の表・表がキーの全種類を覆う）。どれも「破れの一覧」を返し、
//    本物では空、陽性対照（SkyAlbumCopyPositiveControlTests）では壊した所の分とぴったり同じになることを見る。
//    表が空・行の名前が重なるときも破れにする（SkyRuleTable.holdProblems）
//  - 行の名前はキーの名前（"\(key)"）。名前が重なる＝同じキーの行が 2 つある、になるので、
//    「キーの全種類をちょうど 1 回ずつ覆う」の「1 回」は holdProblems の重なりの確かめで見る
//  - タスク13.3 では、説明の 5 項目・許可の状態ごとの説明・件数つきの文を、この表に行として足す
//  - 限り：語の部分一致しか見ない（「フォルダを作ると思わせる表現」「取り違えない」の意味は機械では見られず、
//    利用者が読んで決める）。半角カナの「ﾌｫﾙﾀﾞ」・英語の folder・📑 は見ない。禁止語の一覧はテスト側の写しで、
//    お気に入り（FavoritesView）やオンボの文が変わると古くなる。画面が文言の型だけを読むかは、画面がまだ無いので見ていない
//

import Foundation
@testable import Soramoyou
import UIKit
import XCTest

// MARK: - 描き方（本物か、壊した作りか）

/// 文言の型から、文と印を取り出す作り
///
/// 本物は SkyAlbumCopy をそのまま呼ぶ。陽性対照は、1 か所だけ壊した作りを同じ表に流す
/// （出荷版に切り替えの旗を置かないため、壊した作りはテストの中だけで組む）
struct SkyAlbumCopyRender {
    /// 名前を含まない文
    var text: (SkyAlbumCopy.Key) -> String
    /// アルバムの名前を含む文（2 つ目の引数が名前）
    var album: (SkyAlbumCopy.AlbumNameKey, String) -> String
    /// 印の名前
    var symbol: (SkyAlbumCopy.Symbol) -> String

    /// 本物の作り。text はオーバーロードがあるので、関数を直接渡さずクロージャで包む
    static var real: SkyAlbumCopyRender {
        SkyAlbumCopyRender(
            text: { SkyAlbumCopy.text($0) },
            album: { SkyAlbumCopy.text($0, albumName: $1) },
            symbol: { SkyAlbumCopy.symbol($0) }
        )
    }
}

// MARK: - 表と確かめ

/// 文言の表と、4 つの確かめ
enum SkyAlbumCopyTable {
    // MARK: - 行と項目

    /// 文の行に当てる項目。禁止語・区別の行の外の「お気に入り」・空の文は、全行に当てるのでここには書かない
    enum Check: Equatable {
        /// 写：「写真アプリ」か「「写真」アプリ」を含む（要件13.1）
        case photosApp
        /// ア：「アルバム」を含む（要件13.1）
        case album
        /// 別：「お気に入り」と「ウィジェット」の両方を含む（要件13.4）。この行だけ「お気に入り」を許す（区の例外）
        case distinction
        /// 削：「削除」「消」「ゴミ箱」を含まない（要件13.5）
        case noDeletion
        /// 残：「残ります」を含む（写真が残ると言い切る。要件13.5・要件3.7・要件3.9）
        case remains
        /// ラ：「写真ライブラリ」を含む（外しても写真はライブラリに残る。要件13.5）
        case photoLibrary
        /// 要：要件の文と一致する（期待の文は requirements.md から手で写す）
        case requirement(String)
    }

    /// 文の表の 1 行。行の名前はキーの名前
    struct Row<Key> {
        let key: Key
        let checks: [Check]

        /// 破れの文に出す行の名前（キーの名前。キーごとに違う）
        var label: String {
            "\(key)"
        }

        init(_ key: Key, _ checks: [Check] = []) {
            self.key = key
            self.checks = checks
        }
    }

    /// 印の表の 1 行
    struct SymbolRow {
        let symbol: SkyAlbumCopy.Symbol
        /// trash で始まる印も禁じるか（外す操作を、写真の削除と取り違えさせないため。要件13.5）
        let forbidsTrash: Bool

        /// 破れの文に出す行の名前（キーの名前）
        var label: String {
            "\(symbol)"
        }
    }

    // MARK: - 文の表（名前を含まない 35 行）

    static let textRows: [Row<SkyAlbumCopy.Key>] = [
        // 設定画面
        Row(.settingsSectionTitle, [.photosApp, .album]),
        Row(.featureName, [.photosApp, .album]),
        // 説明の画面
        Row(.enableButton),
        Row(.enableHint),
        // 許可の画面
        Row(.permissionContinueButton, [.requirement("続ける")]), // 要件4.2
        Row(.openSettingsButton),
        // 本機能の画面
        Row(.scanButton, [.requirement("写真をスキャン")]), // 要件5.1
        Row(.newPhotosButton, [.requirement("新しい写真を判定")]), // 要件5.14
        Row(.rescanButton),
        Row(.pauseButton),
        Row(.resumeButton),
        Row(.reviewTitle, [.album]),
        Row(.addedListTitle, [.album]),
        Row(.excludedListTitle, [.album]),
        Row(.disableButton, [.noDeletion]),
        Row(.eraseRecordsButton),
        Row(.eraseConfirmButton),
        Row(.albumNameLabel, [.photosApp, .album]),
        // 候補の確認
        Row(.skySectionTitle, [.requirement("空")]), // 要件7.1
        Row(.holdSectionTitle, [.requirement("保留")]), // 要件7.1
        Row(.holdSectionNote),
        Row(.dropButton, [.noDeletion]),
        Row(.dropHint, [.album, .noDeletion, .remains]),
        Row(.adoptButton),
        Row(.undoChoiceButton, [.noDeletion]),
        Row(.confirmAddButton, [.photosApp, .album]),
        // 同じ名前のアルバム
        Row(.conflictTitle, [.album]),
        Row(.conflictUseButton, [.album]),
        Row(.conflictCreateButton, [.album]),
        // 追加済みと除外の一覧
        Row(.removeButton, [.album, .noDeletion, .requirement("アルバムから外す")]), // 要件9.1
        Row(.removeConfirmMessage, [.album, .noDeletion, .remains, .photoLibrary]),
        Row(.removeConfirmAction, [.noDeletion]),
        Row(.undoExcludeButton, [.noDeletion]),
        Row(.albumMissingTitle, [.photosApp, .album]),
        Row(.recreateButton, [.album]),
    ]

    // MARK: - 文の表（名前を含む 6 行）

    /// 文の表では今の名前（SkyAlbumConfiguration.current.albumTitle）で描く。名前の表では、ためしの名前で描く
    static let albumRows: [Row<SkyAlbumCopy.AlbumNameKey>] = [
        Row(.featureSubtitle, [.photosApp, .album]),
        Row(.distinction, [.photosApp, .album, .distinction]),
        Row(.disableNote, [.photosApp, .album, .noDeletion, .remains]),
        Row(.eraseConfirmMessage, [.photosApp, .album, .remains]),
        Row(.conflictMessage, [.photosApp, .album, .noDeletion]),
        Row(.removeConfirmTitle, [.photosApp, .album, .noDeletion]),
    ]

    // MARK: - 印の表

    static let symbolRows: [SymbolRow] = [
        SymbolRow(symbol: .settingsSection, forbidsTrash: false),
        SymbolRow(symbol: .removeFromAlbum, forbidsTrash: true),
    ]

    // MARK: - 行の名前（表の順）

    /// 文の表の行の名前（名前を含まない 35 行のあとに、名前を含む 6 行）
    static var textLabels: [String] {
        textRows.map(\.label) + albumRows.map(\.label)
    }

    /// 名前の表の行の名前（名前を含む 6 行）
    static var albumLabels: [String] {
        albumRows.map(\.label)
    }

    /// 印の表の行の名前
    static var symbolLabels: [String] {
        symbolRows.map(\.label)
    }

    // MARK: - 言葉と印の決まり

    /// 禁止語（部分一致・この順に見る）。要件どおりの 3 つ（要件13.2・要件13.3）と、推しで足した 3 つ
    /// （「空のアルバム」「だけのアルバム」はお気に入り🔖の言葉に似せないため、「ブックマーク」は🔖の呼び名のため）。
    /// 部分一致なので「フォルダー」「自分だけのアルバム」も拾う
    static let forbiddenWords = ["フォルダ", "あなたの空のアルバム", "あなただけのアルバム", "空のアルバム", "だけのアルバム", "ブックマーク"]

    /// 🔖（U+1F516）。文字（書記素）でなくスカラーで探す（🔖＋U+FE0F は 1 つの書記素になり、文字の比べ方では見逃しうるため）
    static let bookmarkScalarValue: UInt32 = 0x1F516

    /// 外す系の行に書かない語（要件13.5）。「消」は「消す」「消えます」も拾う
    static let deletionWords = ["削除", "消", "ゴミ箱"]

    /// 区別の文（要件13.4）が含むべき 2 つの語
    static let distinctionWords = ["お気に入り", "ウィジェット"]

    /// 禁じる印の名前の頭。bookmark はアプリの🔖、folder はフォルダ、photo.stack はウィジェットの「アルバム」の印
    static let forbiddenSymbolPrefixes = ["bookmark", "folder", "photo.stack"]

    /// 名前の表で渡す、ためしのアルバムの名前（どの文にも元から含まれない語にする）
    static let sampleAlbumName = "ためしの名前"

    // MARK: - 確かめ 1：文の表（要件13.1〜13.5）

    /// 文の表の破れ（表の行の順。行の中は rowProblems の項目の順）
    static func textProblems(_ render: SkyAlbumCopyRender) -> [String] {
        // 名前を含む文は、今の名前で描く（画面は今の名前を出すため）
        let name = SkyAlbumConfiguration.current.albumTitle
        let rendered: [RenderedText] = textRows.map { RenderedText(label: $0.label, text: render.text($0.key), checks: $0.checks) }
            + albumRows.map { RenderedText(label: $0.label, text: render.album($0.key, name), checks: $0.checks) }
        let problems = rendered.flatMap { row in
            rowProblems(row.text, row.checks).map { "\(row.label)：\($0)" }
        }
        return SkyRuleTable.holdProblems(labels: textLabels, problems: problems)
    }

    /// 描いた文の 1 行
    private struct RenderedText {
        let label: String
        let text: String
        let checks: [Check]
    }

    /// 1 行の破れの項目。順は固定（空の文 → 禁止語 → 区 → 写 → ア → 別 → 削 → 残 → ラ → 要）。
    /// 陽性対照の期待はこの順で並べるので、順を変えたら陽性対照の期待も変えること
    private static func rowProblems(_ text: String, _ checks: [Check]) -> [String] {
        var found: [String] = []

        // 空の文（全行）
        if text.isEmpty {
            found.append("文が空")
        }

        // 禁止語（全行・一覧の順）。🔖 は最後にスカラーで探す
        for word in forbiddenWords where text.contains(word) {
            found.append("禁止語 \(word)")
        }
        if text.unicodeScalars.contains(where: { $0.value == bookmarkScalarValue }) {
            found.append("禁止語 U+1F516")
        }

        // 区：「お気に入り」は区別の行だけ（区別の行を除く全行。要件13.4 の文を書くため、区別の行では許す）
        if !checks.contains(.distinction), text.contains("お気に入り") {
            found.append("区別の行の外にお気に入り")
        }

        // 写：写真アプリの 2 つの書き方のどちらか
        if checks.contains(.photosApp), !text.contains("写真アプリ"), !text.contains("「写真」アプリ") {
            found.append("写真アプリが無い")
        }

        // ア
        if checks.contains(.album), !text.contains("アルバム") {
            found.append("アルバムが無い")
        }

        // 別：2 つの語のどちらが欠けたかを分けて出す
        if checks.contains(.distinction) {
            for word in distinctionWords where !text.contains(word) {
                found.append("区別に\(word)が無い")
            }
        }

        // 削：語ごとに出す
        if checks.contains(.noDeletion) {
            for word in deletionWords where text.contains(word) {
                found.append("削除の語 \(word)")
            }
        }

        // 残
        if checks.contains(.remains), !text.contains("残ります") {
            found.append("残りますが無い")
        }

        // ラ
        if checks.contains(.photoLibrary), !text.contains("写真ライブラリ") {
            found.append("写真ライブラリが無い")
        }

        // 要：要件の文とぴったり同じ
        for case let .requirement(want) in checks where text != want {
            found.append("要件の文と違う")
        }

        return found
    }

    // MARK: - 確かめ 2：名前の表（名前は引数から・既定の名前を直書きしない）

    /// 名前を含む 6 行を、ためしの名前で描いた破れ。渡した名前を含み、既定の名前（今の設定の名前）を含まないこと
    static func nameProblems(_ render: SkyAlbumCopyRender) -> [String] {
        let defaultName = SkyAlbumConfiguration.current.albumTitle
        let problems = albumRows.flatMap { row -> [String] in
            let text = render.album(row.key, sampleAlbumName)
            var found: [String] = []
            if !text.contains(sampleAlbumName) {
                found.append("渡した名前が無い")
            }
            if text.contains(defaultName) {
                found.append("既定の名前がある")
            }
            return found.map { "\(row.label)：\($0)" }
        }
        return SkyRuleTable.holdProblems(labels: albumLabels, problems: problems)
    }

    // MARK: - 確かめ 3：印の表（要件13.3・要件13.5）

    /// 印の破れ。順は固定（禁じる印の頭 → trash → 実在）
    static func symbolProblems(_ render: SkyAlbumCopyRender) -> [String] {
        let problems = symbolRows.flatMap { row -> [String] in
            let name = render.symbol(row.symbol)
            var found: [String] = []
            for prefix in forbiddenSymbolPrefixes where name.hasPrefix(prefix) {
                found.append("禁じる印 \(prefix)")
            }
            if row.forbidsTrash, name.hasPrefix("trash") {
                found.append("禁じる印 trash")
            }
            // 実：この OS の SF Symbols に、その名前の印がある（無い名前の印は画面に何も出ない）
            if UIImage(systemName: name) == nil {
                found.append("実在しない")
            }
            return found.map { "\(row.label)：\($0)" }
        }
        return SkyRuleTable.holdProblems(labels: symbolLabels, problems: problems)
    }

    // MARK: - 確かめ 4：表がキーの全種類をちょうど 1 回ずつ覆う

    /// 表に無いキーの破れ。2 回以上ある（行の名前が重なる）ときと表が空のときは、holdProblems が破れにする
    static func coverageProblems(
        textRows: [Row<SkyAlbumCopy.Key>] = SkyAlbumCopyTable.textRows,
        albumRows: [Row<SkyAlbumCopy.AlbumNameKey>] = SkyAlbumCopyTable.albumRows,
        symbolRows: [SymbolRow] = SkyAlbumCopyTable.symbolRows
    ) -> [String] {
        let labels = textRows.map(\.label) + albumRows.map(\.label) + symbolRows.map(\.label)
        let problems = missing(SkyAlbumCopy.Key.allCases, covered: textRows.map(\.key))
            + missing(SkyAlbumCopy.AlbumNameKey.allCases, covered: albumRows.map(\.key))
            + missing(SkyAlbumCopy.Symbol.allCases, covered: symbolRows.map(\.symbol))
        return SkyRuleTable.holdProblems(labels: labels, problems: problems)
    }

    /// 全種類のうち、表に無いものの破れ（全種類の順）
    private static func missing<T: Equatable>(_ all: [T], covered: [T]) -> [String] {
        all.filter { !covered.contains($0) }.map { "\($0)：表に無い" }
    }
}

// MARK: - 本物の確かめ

final class SkyAlbumCopyTests: XCTestCase {
    /// 文の 41 行が、行ごとの項目（禁止語なし・区・空でない・写・ア・別・削・残・ラ・要）を守る（要件13.1〜13.5）
    func testTextsHoldTheirChecks() {
        XCTAssertEqual(SkyAlbumCopyTable.textProblems(.real), [])
    }

    /// 名前を含む 6 行が、渡した名前を含み、既定の名前を直書きしていない
    func testAlbumNameTextsUseTheGivenName() {
        XCTAssertEqual(SkyAlbumCopyTable.nameProblems(.real), [])
    }

    /// 印の 2 行が、禁じる印（bookmark・folder・photo.stack、外す印は trash も）を使わず、実在する（要件13.3・要件13.5）
    func testSymbolsHoldTheirChecks() {
        XCTAssertEqual(SkyAlbumCopyTable.symbolProblems(.real), [])
    }

    /// 表が Key・AlbumNameKey・Symbol の全種類を、ちょうど 1 回ずつ覆う（入れ忘れた文が確かめを素通りしないため）
    func testTablesCoverEveryKeyOnce() {
        XCTAssertEqual(SkyAlbumCopyTable.coverageProblems(), [])
    }
}
