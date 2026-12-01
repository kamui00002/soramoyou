//
//  SkyAlbumCopyPositiveControlTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの画面の文言の陽性対照（Kiro sky-photo-auto-album タスク13.2・要件13.1〜13.5）
//
//  - 文言を 1 か所だけ壊した作り（SkyAlbumCopyRender）を、本物と同じ表と確かめ（SkyAlbumCopyTests の SkyAlbumCopyTable）に流す
//  - 見つけた破れが、壊した所の分とぴったり同じで、本物の確かめ（破れが空）が XCTExpectFailure の中で赤になることを見る
//    （SkyRuleTable.assertFlawCaught）。期待の破れは、流す前に決めた（タスク13.2 の承認済みの案の陽性対照の一覧どおり）
//  - 期待の「全行」は表の全ラベルから作り、例外の行（項目を当てた行）だけを手で書く。
//    手で書いた行の集まりは表の checks から作らない（案の文言の一覧の項目の列から写した）
//  - 壊した作りはこのファイルの中だけに置く（出荷版に切り替えの旗を置かない）
//  - タスク13.3 で表に行を足したら、手で書いた行の集まりにも、その行の項目を足すこと
//

import Foundation
@testable import Soramoyou
import XCTest

final class SkyAlbumCopyPositiveControlTests: XCTestCase {
    // MARK: - 手で書いた行の集まり（案の文言の一覧の項目の列から写した）

    /// 要：要件の文と一致すべき行（要件4.2・要件5.1・要件5.14・要件7.1・要件9.1）
    private static let requirementRows: Set<String> = [
        "permissionContinueButton", "scanButton", "newPhotosButton", "skySectionTitle", "holdSectionTitle", "removeButton",
    ]

    /// 写：写真アプリの言葉を含むべき行（11 行）
    private static let photosAppRows: Set<String> = [
        "settingsSectionTitle", "featureName", "albumNameLabel", "confirmAddButton", "albumMissingTitle",
        "featureSubtitle", "distinction", "disableNote", "eraseConfirmMessage", "conflictMessage", "removeConfirmTitle",
    ]

    /// ア：「アルバム」を含むべき行（21 行）
    private static let albumRows: Set<String> = [
        "settingsSectionTitle", "featureName", "reviewTitle", "addedListTitle", "excludedListTitle", "albumNameLabel",
        "dropHint", "confirmAddButton", "conflictTitle", "conflictUseButton", "conflictCreateButton", "removeButton",
        "removeConfirmMessage", "albumMissingTitle", "recreateButton",
        "featureSubtitle", "distinction", "disableNote", "eraseConfirmMessage", "conflictMessage", "removeConfirmTitle",
    ]

    /// 削：削除の語を含んではいけない行（11 行）
    private static let noDeletionRows: Set<String> = [
        "disableButton", "dropButton", "dropHint", "undoChoiceButton", "removeButton", "removeConfirmMessage",
        "removeConfirmAction", "undoExcludeButton",
        "disableNote", "conflictMessage", "removeConfirmTitle",
    ]

    /// 残：「残ります」を含むべき行（4 行）
    private static let remainsRows: Set<String> = [
        "dropHint", "removeConfirmMessage", "disableNote", "eraseConfirmMessage",
    ]

    /// 区別の行（別を当て、区の例外にする 1 行。要件13.4）
    private static let distinctionRow = "distinction"

    // MARK: - 期待の破れを作る道具

    /// 文の表の行の順（表の全ラベル）に、行ごとに期待する破れの項目を並べる（項目の順は rowProblems と同じに書く）。
    /// 手で書いた行の名前が表に無ければ、それも期待に入れる
    /// （入れておけば、見つけた破れと必ず食い違って赤になる＝行が表から消えたのを黙って落とさない）
    private static func textFlaws(_ items: (String) -> [String]) -> [String] {
        let labels = SkyAlbumCopyTable.textLabels
        let written = requirementRows.union(photosAppRows).union(albumRows).union(noDeletionRows).union(remainsRows)
            .union([distinctionRow])
        let unknown = written.subtracting(labels).sorted().map { "\($0)：手で書いた行が表に無い" }
        return labels.flatMap { label in items(label).map { "\(label)：\($0)" } } + unknown
    }

    /// 要の行なら「要件の文と違う」（全行の文を変える作りでは、要の行も必ず赤になる）
    private static func requirementFlaw(_ label: String) -> [String] {
        requirementRows.contains(label) ? ["要件の文と違う"] : []
    }

    /// 全行の末尾に語を足した作りの期待：全行に同じ禁止語の項目が出て、要の行には要の破れも出る
    private static func everyRow(_ items: [String]) -> [String] {
        textFlaws { items + requirementFlaw($0) }
    }

    // MARK: - 壊した作り

    /// 本物の文（41 行すべて。名前を含む文は名前を入れた後の文）を変えた作り。印はそのまま
    private static func mappingTexts(_ transform: @escaping (String) -> String) -> SkyAlbumCopyRender {
        let real = SkyAlbumCopyRender.real
        return SkyAlbumCopyRender(
            text: { transform(real.text($0)) },
            album: { transform(real.album($0, $1)) },
            symbol: real.symbol
        )
    }

    /// 全行の文の末尾に語を足した作り
    private static func appending(_ suffix: String) -> SkyAlbumCopyRender {
        mappingTexts { $0 + suffix }
    }

    /// 全行の文から語をすべて消した作り（書いた順に消す）
    private static func removing(_ words: String...) -> SkyAlbumCopyRender {
        mappingTexts { text in
            words.reduce(text) { $0.replacingOccurrences(of: $1, with: "") }
        }
    }

    /// 印を 2 つとも同じ名前に替えた作り
    private static func replacingSymbols(with name: String) -> SkyAlbumCopyRender {
        var render = SkyAlbumCopyRender.real
        render.symbol = { _ in name }
        return render
    }

    // MARK: - 禁止語（要件13.2・要件13.3）

    /// 陽性対照：全行に「フォルダ」を足した作りでは、41 行の禁止語と要の 6 行が赤になる
    func testTextPositiveControlFolderFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.appending("フォルダ")),
            expected: Self.everyRow(["禁止語 フォルダ"]),
            "「フォルダ」を書いた文言では確かめが失敗するはず"
        )
    }

    /// 陽性対照：全行に「フォルダー」を足した作りでも、部分一致で「フォルダ」として赤になる
    func testTextPositiveControlFolderWithLongVowelFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.appending("フォルダー")),
            expected: Self.everyRow(["禁止語 フォルダ"]),
            "「フォルダー」を書いた文言では確かめが失敗するはず"
        )
    }

    /// 陽性対照：全行に「あなたの空のアルバム」を足した作りでは、推しで足した「空のアルバム」も一緒に赤になる
    func testTextPositiveControlYourSkyAlbumFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.appending("あなたの空のアルバム")),
            expected: Self.everyRow(["禁止語 あなたの空のアルバム", "禁止語 空のアルバム"]),
            "お気に入り🔖の言葉（あなたの空のアルバム）を書いた文言では確かめが失敗するはず"
        )
    }

    /// 陽性対照：全行に「あなただけのアルバム」を足した作りでは、推しで足した「だけのアルバム」も一緒に赤になる
    func testTextPositiveControlOnlyYoursAlbumFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.appending("あなただけのアルバム")),
            expected: Self.everyRow(["禁止語 あなただけのアルバム", "禁止語 だけのアルバム"]),
            "お気に入り🔖の言葉（あなただけのアルバム）を書いた文言では確かめが失敗するはず"
        )
    }

    /// 陽性対照：全行に🔖（U+1F516）を足した作りでは赤になる
    func testTextPositiveControlBookmarkEmojiFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.appending("\u{1F516}")),
            expected: Self.everyRow(["禁止語 U+1F516"]),
            "🔖を書いた文言では確かめが失敗するはず"
        )
    }

    /// 陽性対照：全行に🔖＋U+FE0F（絵文字の表示の指定つき）を足した作りでも、スカラーで探すので赤になる
    func testTextPositiveControlBookmarkEmojiWithVariationSelectorFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.appending("\u{1F516}\u{FE0F}")),
            expected: Self.everyRow(["禁止語 U+1F516"]),
            "🔖＋U+FE0F を書いた文言でも確かめが失敗するはず"
        )
    }

    /// 陽性対照（推しで足した禁止語）：全行に「空のアルバム」を足した作りでは赤になる
    func testTextPositiveControlSkyAlbumFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.appending("空のアルバム")),
            expected: Self.everyRow(["禁止語 空のアルバム"]),
            "「空のアルバム」を書いた文言では確かめが失敗するはず"
        )
    }

    /// 陽性対照（推しで足した禁止語）：全行に「自分だけのアルバム」を足した作りでは、「だけのアルバム」として赤になる
    func testTextPositiveControlOnlyMineAlbumFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.appending("自分だけのアルバム")),
            expected: Self.everyRow(["禁止語 だけのアルバム"]),
            "「自分だけのアルバム」を書いた文言では確かめが失敗するはず"
        )
    }

    /// 陽性対照（推しで足した禁止語）：全行に「ブックマーク」を足した作りでは赤になる
    func testTextPositiveControlBookmarkWordFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.appending("ブックマーク")),
            expected: Self.everyRow(["禁止語 ブックマーク"]),
            "「ブックマーク」を書いた文言では確かめが失敗するはず"
        )
    }

    // MARK: - 区：「お気に入り」は区別の行だけ（要件13.4）

    /// 陽性対照：全行に「お気に入り」を足した作りでは、区別の行を除く 40 行と、要の 6 行が赤になる
    func testTextPositiveControlFavoritesOutsideDistinctionFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.appending("お気に入り")),
            expected: Self.textFlaws { label in
                (label == Self.distinctionRow ? [] : ["区別の行の外にお気に入り"]) + Self.requirementFlaw(label)
            },
            "区別の行の外で「お気に入り」を書いた文言では確かめが失敗するはず"
        )
    }

    // MARK: - 写・ア（要件13.1）

    /// 陽性対照：写真アプリの 2 つの書き方を消した作りでは、写の 11 行が赤になる
    func testTextPositiveControlPhotosAppRemovedFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.removing("「写真」アプリ", "写真アプリ")),
            expected: Self.textFlaws { Self.photosAppRows.contains($0) ? ["写真アプリが無い"] : [] },
            "写真アプリの言葉が無い文言では確かめが失敗するはず"
        )
    }

    /// 陽性対照：「アルバム」を消した作りでは、アの 21 行と、removeButton の要が赤になる
    func testTextPositiveControlAlbumRemovedFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.removing("アルバム")),
            // 要の行のうち「アルバム」を含むのは removeButton だけ（ほかの要の 5 行は文が変わらないので赤にならない）
            expected: Self.textFlaws { label in
                (Self.albumRows.contains(label) ? ["アルバムが無い"] : []) + (label == "removeButton" ? ["要件の文と違う"] : [])
            },
            "「アルバム」が無い文言では確かめが失敗するはず"
        )
    }

    // MARK: - 別：区別の文（要件13.4）

    /// 陽性対照：「ウィジェット」を消した作りでは、区別の行だけが赤になる
    func testTextPositiveControlDistinctionWithoutWidgetFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.removing("ウィジェット")),
            expected: Self.textFlaws { $0 == Self.distinctionRow ? ["区別にウィジェットが無い"] : [] },
            "ウィジェットとの区別が無い文言では確かめが失敗するはず"
        )
    }

    /// 陽性対照：「お気に入り」を消した作りでは、区別の行だけが赤になる
    func testTextPositiveControlDistinctionWithoutFavoritesFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.removing("お気に入り")),
            expected: Self.textFlaws { $0 == Self.distinctionRow ? ["区別にお気に入りが無い"] : [] },
            "お気に入りとの区別が無い文言では確かめが失敗するはず"
        )
    }

    // MARK: - 削：外す系の行に削除の語を書かない（要件13.5）

    /// 陽性対照：全行に「削除」を足した作りでは、削の 11 行と、要の 6 行が赤になる
    func testTextPositiveControlDeletionWordFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.appending("削除")),
            expected: Self.textFlaws { label in
                (Self.noDeletionRows.contains(label) ? ["削除の語 削除"] : []) + Self.requirementFlaw(label)
            },
            "外す系の行に「削除」を書いた文言では確かめが失敗するはず"
        )
    }

    /// 陽性対照：全行に「消す」を足した作りでは、削の 11 行（「消」として）と、要の 6 行が赤になる
    func testTextPositiveControlEraseWordFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.appending("消す")),
            expected: Self.textFlaws { label in
                (Self.noDeletionRows.contains(label) ? ["削除の語 消"] : []) + Self.requirementFlaw(label)
            },
            "外す系の行に「消す」を書いた文言では確かめが失敗するはず"
        )
    }

    /// 陽性対照：全行に「ゴミ箱」を足した作りでは、削の 11 行と、要の 6 行が赤になる
    func testTextPositiveControlTrashWordFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.appending("ゴミ箱")),
            expected: Self.textFlaws { label in
                (Self.noDeletionRows.contains(label) ? ["削除の語 ゴミ箱"] : []) + Self.requirementFlaw(label)
            },
            "外す系の行に「ゴミ箱」を書いた文言では確かめが失敗するはず"
        )
    }

    // MARK: - 残・ラ：写真が残ると言い切る（要件13.5・要件3.7・要件3.9）

    /// 陽性対照：「残ります」を消した作りでは、残の 4 行が赤になる
    func testTextPositiveControlRemainsRemovedFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.removing("残ります")),
            expected: Self.textFlaws { Self.remainsRows.contains($0) ? ["残りますが無い"] : [] },
            "写真が残ると書いていない文言では確かめが失敗するはず"
        )
    }

    /// 陽性対照：「写真ライブラリ」を消した作りでは、removeConfirmMessage だけが赤になる
    func testTextPositiveControlPhotoLibraryRemovedFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.removing("写真ライブラリ")),
            expected: Self.textFlaws { $0 == "removeConfirmMessage" ? ["写真ライブラリが無い"] : [] },
            "外した写真がライブラリに残ると書いていない文言では確かめが失敗するはず"
        )
    }

    // MARK: - 要：要件の文と一致（要件4.2・要件5.1・要件5.14・要件7.1・要件9.1）

    /// 陽性対照：全行の末尾に「。」を足した作りでは、要の 6 行だけが赤になる
    func testTextPositiveControlRequirementTextChangedFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.appending("。")),
            expected: Self.textFlaws { Self.requirementFlaw($0) },
            "要件の文と 1 字でも違う文言では確かめが失敗するはず"
        )
    }

    // MARK: - 空の文

    /// 陽性対照：pauseButton を空にした作りでは、その 1 マスだけが赤になる
    func testTextPositiveControlEmptyTextFails() {
        var render = SkyAlbumCopyRender.real
        render.text = { $0 == .pauseButton ? "" : SkyAlbumCopy.text($0) }
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(render),
            expected: Self.textFlaws { $0 == "pauseButton" ? ["文が空"] : [] },
            "空の文言では確かめが失敗するはず"
        )
    }

    // MARK: - 名：名前は引数から

    /// 陽性対照：渡した名前を使わず、既定の名前（今の設定の名前）を直書きした作りでは、6 行とも 2 項目が赤になる
    func testNamePositiveControlHardcodedDefaultNameFails() {
        var render = SkyAlbumCopyRender.real
        render.album = { key, _ in SkyAlbumCopy.text(key, albumName: SkyAlbumConfiguration.current.albumTitle) }
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.nameProblems(render),
            expected: SkyAlbumCopyTable.albumLabels.flatMap { ["\($0)：渡した名前が無い", "\($0)：既定の名前がある"] },
            "既定の名前を直書きした文言では確かめが失敗するはず"
        )
    }

    /// 陽性対照：名前を落とした作り（空の名前を入れる）では、6 行とも「渡した名前が無い」だけが赤になる
    func testNamePositiveControlDroppedNameFails() {
        var render = SkyAlbumCopyRender.real
        render.album = { key, _ in SkyAlbumCopy.text(key, albumName: "") }
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.nameProblems(render),
            expected: SkyAlbumCopyTable.albumLabels.map { "\($0)：渡した名前が無い" },
            "名前を落とした文言では確かめが失敗するはず"
        )
    }

    // MARK: - 覆：表がキーの全種類を覆う

    /// 陽性対照：文の表から recreateButton の行を抜いた表では、「表に無い」の 1 件だけが赤になる
    func testCoveragePositiveControlMissingRowFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.coverageProblems(
                textRows: SkyAlbumCopyTable.textRows.filter { $0.key != .recreateButton }
            ),
            expected: ["recreateButton：表に無い"],
            "表から抜けたキーがあると確かめが失敗するはず"
        )
    }

    /// 陽性対照：名前を含む文の表から removeConfirmTitle の行を抜いた表では、「表に無い」の 1 件だけが赤になる
    /// （覆うの確かめの 3 つの項のうち、名前を含む文の項が効いていることを見る）
    func testCoveragePositiveControlMissingAlbumNameRowFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.coverageProblems(
                albumRows: SkyAlbumCopyTable.albumRows.filter { $0.key != .removeConfirmTitle }
            ),
            expected: ["removeConfirmTitle：表に無い"],
            "名前を含む文の表から抜けたキーがあると確かめが失敗するはず"
        )
    }

    /// 陽性対照：印の表から removeFromAlbum の行を抜いた表では、「表に無い」の 1 件だけが赤になる
    /// （覆うの確かめの 3 つの項のうち、印の項が効いていることを見る）
    func testCoveragePositiveControlMissingSymbolRowFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.coverageProblems(
                symbolRows: SkyAlbumCopyTable.symbolRows.filter { $0.symbol != .removeFromAlbum }
            ),
            expected: ["removeFromAlbum：表に無い"],
            "印の表から抜けたキーがあると確かめが失敗するはず"
        )
    }

    // MARK: - 印（要件13.3・要件13.5）

    /// 陽性対照：印を bookmark（アプリの🔖の印）に替えた作りでは、印の 2 行が赤になる
    func testSymbolPositiveControlBookmarkFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.symbolProblems(Self.replacingSymbols(with: "bookmark")),
            expected: SkyAlbumCopyTable.symbolLabels.map { "\($0)：禁じる印 bookmark" },
            "🔖の印では確かめが失敗するはず"
        )
    }

    /// 陽性対照：印を folder.fill（フォルダの印）に替えた作りでは、印の 2 行が赤になる
    func testSymbolPositiveControlFolderFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.symbolProblems(Self.replacingSymbols(with: "folder.fill")),
            expected: SkyAlbumCopyTable.symbolLabels.map { "\($0)：禁じる印 folder" },
            "フォルダの印では確かめが失敗するはず"
        )
    }

    /// 陽性対照：印を photo.stack.fill（ウィジェットの「アルバム」の印）に替えた作りでは、印の 2 行が赤になる
    func testSymbolPositiveControlPhotoStackFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.symbolProblems(Self.replacingSymbols(with: "photo.stack.fill")),
            expected: SkyAlbumCopyTable.symbolLabels.map { "\($0)：禁じる印 photo.stack" },
            "ウィジェットの「アルバム」の印では確かめが失敗するはず"
        )
    }

    /// 陽性対照：印を trash に替えた作りでは、外す印（removeFromAlbum）だけが赤になる
    func testSymbolPositiveControlTrashForRemoveFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.symbolProblems(Self.replacingSymbols(with: "trash")),
            expected: ["removeFromAlbum：禁じる印 trash"],
            "外す操作にゴミ箱の印を使うと確かめが失敗するはず"
        )
    }

    /// 陽性対照：印を存在しない名前（禁じる印の頭で始まらない名前）に替えた作りでは、印の 2 行の「実在」だけが赤になる
    func testSymbolPositiveControlNonexistentNameFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.symbolProblems(Self.replacingSymbols(with: "skyalbumcopy.no.such.symbol")),
            expected: SkyAlbumCopyTable.symbolLabels.map { "\($0)：実在しない" },
            "存在しない印の名前では確かめが失敗するはず"
        )
    }
}
