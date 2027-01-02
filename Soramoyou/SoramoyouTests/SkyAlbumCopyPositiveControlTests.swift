//
//  SkyAlbumCopyPositiveControlTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの画面の文言の陽性対照（Kiro sky-photo-auto-album タスク13.2・タスク13.3・要件13.1〜13.8・要件10.15）
//
//  - 文言を 1 か所だけ壊した作り（SkyAlbumCopyRender）か、1 か所だけ書き間違えた表を、本物と同じ確かめ
//    （SkyAlbumCopyTests の SkyAlbumCopyTable）に流す
//  - 見つけた破れが、壊した所の分とぴったり同じで、本物の確かめ（破れが空）が XCTExpectFailure の中で赤になることを見る
//    （SkyRuleTable.assertFlawCaught）。期待の破れは、流す前に決めた（タスク13.2・タスク13.3 の承認済みの案の陽性対照の一覧どおり）
//  - 期待の「全行」は表の全ラベルから作り、例外の行（項目を当てた行）だけを手で書く。
//    手で書いた行の集まりは表の checks から作らない（案の文言の一覧の項目の列から写した）
//  - 壊した作りはこのファイルの中だけに置く（出荷版に切り替えの旗を置かない）
//  - 全行の末尾に語を足す作りでは、差し込んだボタンなどの文の末尾も変わるので、引の行（差し込みを持つ行）も赤になる。
//    その分は quoteRows から足す（ボタンの文と案内の文の両方から同じ語を消す作りでは、揃ったままなので赤にならない）
//  - 表に行を足したら、手で書いた行の集まりにも、その行の項目を足すこと
//

import Foundation
@testable import Soramoyou
import XCTest

final class SkyAlbumCopyPositiveControlTests: XCTestCase {
    // MARK: - 手で書いた行の集まり（案の文言の一覧の項目の列から写した）

    /// 要：要件の文と一致すべき行（要件4.2・要件4.7・要件5.1・要件5.14・要件7.1・要件9.1・要件17.14・要件17.15。11 行）
    private static let requirementRows: Set<String> = [
        "permissionContinueButton", "scanButton", "newPhotosButton", "skySectionTitle", "holdSectionTitle", "removeButton",
        "fullAccessOptionName", "fullAccessOptionLegacyName",
        // タスク23.6（2026-12-31 の承認済みの文。足し忘れていたので、利用者の承認を得て後から足した）
        "scanningNoteContinuing", "continuingTitle", "continuingSubtitle",
    ]

    /// 写：写真アプリの言葉を含むべき行（23 行）
    private static let photosAppRows: Set<String> = [
        "settingsSectionTitle", "featureName", "albumNameLabel", "confirmAddButton", "albumMissingTitle",
        "featureSubtitle", "distinction", "disableNote", "eraseConfirmMessage", "conflictMessage", "removeConfirmTitle",
        // タスク13.3
        "limitedReason", "createFailedTitle", "errorStoreUnreadable", "createdButNotRecorded",
        "explainOneAlbum", "explainFullAccess", "confirmAddSummary", "addedSummary",
        // タスク17.1（2026-12-10 の承認済みの案から写した）
        "onboardingDescription", "whatsNewDescription",
        // タスク24（2026-12-31 の承認済みの文）
        "whatsNewContinuingDescription",
        // タスク21.4（2026-12-26 の承認済みの案から写した。下の 4 つの集まりも同じ）
        "autoAddNote",
    ]

    /// ア：「アルバム」を含むべき行（45 行）
    private static let albumRows: Set<String> = [
        "settingsSectionTitle", "featureName", "reviewTitle", "addedListTitle", "excludedListTitle", "albumNameLabel",
        "dropHint", "confirmAddButton", "conflictTitle", "conflictUseButton", "conflictCreateButton", "removeButton",
        "removeConfirmMessage", "albumMissingTitle", "recreateButton",
        "featureSubtitle", "distinction", "disableNote", "eraseConfirmMessage", "conflictMessage", "removeConfirmTitle",
        // タスク13.3
        "limitedReason", "checkBeforeAddingNote", "rescanAvailableMessage", "retryAddButton", "createFailedTitle",
        "removeFailedTitle", "albumMissingMessage", "errorStoreUnreadable", "createdButNotRecorded",
        "explainOneAlbum", "explainFullAccess", "explainMayBeWrong", "addFailedCount", "confirmAddSummary", "addedSummary",
        // タスク17.1（2026-12-10 の承認済みの案から写した）
        "onboardingDescription", "whatsNewTitle", "whatsNewDescription",
        // タスク24
        "whatsNewContinuingDescription",
        // タスク21.4
        "autoAddToggleTitle", "autoAddExceptionNote", "autoAddOffNote", "autoAddedCountLabel", "autoAddNote",
    ]

    /// 削：削除の語を含んではいけない行（21 行）
    private static let noDeletionRows: Set<String> = [
        "disableButton", "dropButton", "dropHint", "undoChoiceButton", "removeButton", "removeConfirmMessage",
        "removeConfirmAction", "undoExcludeButton",
        "disableNote", "conflictMessage", "removeConfirmTitle",
        // タスク13.3（albumMissingTitle は、外す操作からもエラーの写しで届くので足した）
        "albumMissingTitle", "removeFailedTitle", "restoreFailedTitle", "albumMissingMessage",
        "errorPermission", "errorStorageFull", "errorDeclined", "errorTryAgain",
        // タスク21.4
        "autoAddOffNote", "autoAddNote",
    ]

    /// 残：「残ります」を含むべき行（6 行）
    private static let remainsRows: Set<String> = [
        "dropHint", "removeConfirmMessage", "disableNote", "eraseConfirmMessage",
        // タスク13.3
        "errorStoreUnreadable",
        // タスク21.4
        "autoAddOffNote",
    ]

    /// 引：ほかのキーの文を差し込む行と、差し込むキーの名前（表の checks と同じ順。7 行・11 か所。タスク13.3・タスク21.4）
    private static let quoteRows: [String: [String]] = [
        "permissionNextHint": ["permissionContinueButton"],
        "settingsHowTo": ["openSettingsButton", "fullAccessOptionName", "fullAccessOptionLegacyName"],
        "initialScanHint": ["scanButton"],
        "resumeHint": ["resumeButton"],
        "rescanAvailableMessage": ["rescanButton"],
        "createdButNotRecorded": ["conflictTitle", "conflictUseButton"],
        "autoAddExceptionNote": ["newPhotosButton", "rescanButton"],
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
            .union(quoteRows.keys).union([distinctionRow])
        let unknown = written.subtracting(labels).sorted().map { "\($0)：手で書いた行が表に無い" }
        return labels.flatMap { label in items(label).map { "\(label)：\($0)" } } + unknown
    }

    /// 要の行なら「要件の文と違う」（全行の文を変える作りでは、要の行も必ず赤になる）
    private static func requirementFlaw(_ label: String) -> [String] {
        requirementRows.contains(label) ? ["要件の文と違う"] : []
    }

    /// 引の行なら、差し込みごとに「差し込み X が無い」（全行の末尾に語を足す作りでは、差し込んだ文の末尾も変わり、
    /// 案内の文が抱える元の文と合わなくなるので、引の行も必ず赤になる）
    private static func quoteFlaw(_ label: String) -> [String] {
        (quoteRows[label] ?? []).map { "差し込み \($0) が無い" }
    }

    /// 全行の末尾に語を足した作りで、足した語に関係なく出る破れ（要の行の要と、引の行の引。rowProblems の順で要 → 引）
    private static func appendedFlaws(_ label: String) -> [String] {
        requirementFlaw(label) + quoteFlaw(label)
    }

    /// 全行の末尾に語を足した作りの期待：全行に同じ語の項目が出て、要の行と引の行にはその破れも出る
    private static func everyRow(_ items: [String]) -> [String] {
        textFlaws { items + appendedFlaws($0) }
    }

    // MARK: - 壊した作り

    /// 本物の文（116 行すべて。名前・数・大きさを含む文は入れた後の文）を変えた作り。印と写しはそのまま
    private static func mappingTexts(_ transform: @escaping (String) -> String) -> SkyAlbumCopyRender {
        let real = SkyAlbumCopyRender.real
        var render = real
        render.text = { transform(real.text($0)) }
        render.album = { transform(real.album($0, $1)) }
        render.explanation = { transform(real.explanation($0)) }
        render.count = { transform(real.count($0, $1)) }
        render.countAlbum = { transform(real.countAlbum($0, $1, $2)) }
        render.storageSize = { transform(real.storageSize($0)) }
        return render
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

    /// 説明の 1 行だけから、語をすべて消した作り（書いた順に消す。ほかの行と、ほかの文はそのまま）
    private static func removingFromExplanation(_ target: SkyAlbumCopy.Explanation, _ words: String...) -> SkyAlbumCopyRender {
        var render = SkyAlbumCopyRender.real
        render.explanation = { item in
            let text = SkyAlbumCopy.text(item)
            guard item == target else {
                return text
            }
            return words.reduce(text) { $0.replacingOccurrences(of: $1, with: "") }
        }
        return render
    }

    /// 説明の表の 1 行だけ、項目を書き換えた表（ほかの行はそのまま）
    private static func explanationRows(
        replacing target: SkyAlbumCopy.Explanation,
        with checks: [SkyAlbumCopyTable.Check]
    ) -> [SkyAlbumCopyTable.Row<SkyAlbumCopy.Explanation>] {
        SkyAlbumCopyTable.explanationRows.map { $0.key == target ? SkyAlbumCopyTable.Row(target, checks) : $0 }
    }

    // MARK: - 禁止語（要件13.2・要件13.3）

    /// 陽性対照：全行に「フォルダ」を足した作りでは、116 行の禁止語と、要の 11 行と、引の 7 行が赤になる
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

    // MARK: - 約束の語（要件13.7・要件10.15・タスク13.3）

    /// 陽性対照：全行に「必ず」を足した作りでは、116 行の約束の語と、要の 11 行と、引の 7 行が赤になる（精度の約束）
    func testTextPositiveControlPromiseSurelyFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.appending("必ず")),
            expected: Self.everyRow(["約束の語 必ず"]),
            "「必ず」を書いた文言では確かめが失敗するはず"
        )
    }

    /// 陽性対照：全行に「確実」を足した作りでは赤になる（精度の約束）
    func testTextPositiveControlPromiseCertainFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.appending("確実")),
            expected: Self.everyRow(["約束の語 確実"]),
            "「確実」を書いた文言では確かめが失敗するはず"
        )
    }

    /// 陽性対照：全行に「正確」を足した作りでは赤になる（精度の約束）
    func testTextPositiveControlPromiseAccurateFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.appending("正確")),
            expected: Self.everyRow(["約束の語 正確"]),
            "「正確」を書いた文言では確かめが失敗するはず"
        )
    }

    /// 陽性対照：全行に「100%」を足した作りでは赤になる（精度の約束）
    func testTextPositiveControlPromiseHundredPercentFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.appending("100%")),
            expected: Self.everyRow(["約束の語 100%"]),
            "「100%」を書いた文言では確かめが失敗するはず"
        )
    }

    /// 陽性対照：全行に「完璧」を足した作りでは赤になる（精度の約束）
    func testTextPositiveControlPromisePerfectFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.appending("完璧")),
            expected: Self.everyRow(["約束の語 完璧"]),
            "「完璧」を書いた文言では確かめが失敗するはず"
        )
    }

    /// 陽性対照：全行に「撮ってすぐ」を足した作りでは赤になる（時機の約束）
    func testTextPositiveControlPromiseRightAfterShootingFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.appending("撮ってすぐ")),
            expected: Self.everyRow(["約束の語 撮ってすぐ"]),
            "「撮ってすぐ」を書いた文言では確かめが失敗するはず"
        )
    }

    /// 陽性対照：全行に「撮影の直後」を足した作りでは赤になる（時機の約束）
    func testTextPositiveControlPromiseJustAfterCaptureFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.appending("撮影の直後")),
            expected: Self.everyRow(["約束の語 撮影の直後"]),
            "「撮影の直後」を書いた文言では確かめが失敗するはず"
        )
    }

    /// 陽性対照：全行に「すぐに追加」を足した作りでは赤になる（時機の約束）
    func testTextPositiveControlPromiseAddImmediatelyFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.appending("すぐに追加")),
            expected: Self.everyRow(["約束の語 すぐに追加"]),
            "「すぐに追加」を書いた文言では確かめが失敗するはず"
        )
    }

    /// 陽性対照：全行に「バックグラウンド」を足した作りでは赤になる（時機の約束）
    func testTextPositiveControlPromiseBackgroundFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.appending("バックグラウンド")),
            expected: Self.everyRow(["約束の語 バックグラウンド"]),
            "「バックグラウンド」を書いた文言では確かめが失敗するはず"
        )
    }

    /// 陽性対照：全行に「閉じていても」を足した作りでは赤になる（時機の約束）
    func testTextPositiveControlPromiseEvenWhenClosedFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.appending("閉じていても")),
            expected: Self.everyRow(["約束の語 閉じていても"]),
            "「閉じていても」を書いた文言では確かめが失敗するはず"
        )
    }

    // MARK: - 区：「お気に入り」は区別の行だけ（要件13.4）

    /// 陽性対照：全行に「お気に入り」を足した作りでは、区別の行を除く 115 行と、要の 11 行と、引の 7 行が赤になる
    func testTextPositiveControlFavoritesOutsideDistinctionFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.appending("お気に入り")),
            expected: Self.textFlaws { label in
                (label == Self.distinctionRow ? [] : ["区別の行の外にお気に入り"]) + Self.appendedFlaws(label)
            },
            "区別の行の外で「お気に入り」を書いた文言では確かめが失敗するはず"
        )
    }

    // MARK: - 写・ア（要件13.1）

    /// 陽性対照：写真アプリの 2 つの書き方を消した作りでは、写の 23 行が赤になる
    /// （差し込む文には写真アプリの語が無いので、引は揃ったまま）
    func testTextPositiveControlPhotosAppRemovedFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.removing("「写真」アプリ", "写真アプリ")),
            expected: Self.textFlaws { Self.photosAppRows.contains($0) ? ["写真アプリが無い"] : [] },
            "写真アプリの言葉が無い文言では確かめが失敗するはず"
        )
    }

    /// 陽性対照：「アルバム」を消した作りでは、アの 44 行と、removeButton の要が赤になる
    /// （差し込む「同じ名前のアルバムがあります」「今あるアルバムを使う」は、ボタンと案内の両方から消えるので、引は揃ったまま）
    func testTextPositiveControlAlbumRemovedFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.removing("アルバム")),
            // 要の行のうち「アルバム」を含むのは removeButton だけ（ほかの要の 7 行は文が変わらないので赤にならない）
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

    /// 陽性対照：全行に「削除」を足した作りでは、削の 21 行と、要の 11 行と、引の 7 行が赤になる
    /// （説明の explainNoChange は削を当てないので、「削除」があっても赤にならない＝要件13.6 の行）
    func testTextPositiveControlDeletionWordFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.appending("削除")),
            expected: Self.textFlaws { label in
                (Self.noDeletionRows.contains(label) ? ["削除の語 削除"] : []) + Self.appendedFlaws(label)
            },
            "外す系の行に「削除」を書いた文言では確かめが失敗するはず"
        )
    }

    /// 陽性対照：全行に「消す」を足した作りでは、削の 21 行（「消」として）と、要の 11 行と、引の 7 行が赤になる
    func testTextPositiveControlEraseWordFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.appending("消す")),
            expected: Self.textFlaws { label in
                (Self.noDeletionRows.contains(label) ? ["削除の語 消"] : []) + Self.appendedFlaws(label)
            },
            "外す系の行に「消す」を書いた文言では確かめが失敗するはず"
        )
    }

    /// 陽性対照：全行に「ゴミ箱」を足した作りでは、削の 21 行と、要の 11 行と、引の 7 行が赤になる
    func testTextPositiveControlTrashWordFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.appending("ゴミ箱")),
            expected: Self.textFlaws { label in
                (Self.noDeletionRows.contains(label) ? ["削除の語 ゴミ箱"] : []) + Self.appendedFlaws(label)
            },
            "外す系の行に「ゴミ箱」を書いた文言では確かめが失敗するはず"
        )
    }

    // MARK: - 残・ラ：写真が残ると言い切る（要件13.5・要件3.7・要件3.9）

    /// 陽性対照：「残ります」を消した作りでは、残の 6 行が赤になる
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

    // MARK: - 要：要件の文と一致（要件4.2・要件4.7・要件5.1・要件5.14・要件7.1・要件9.1・要件17.14・要件17.15）

    /// 陽性対照：全行の末尾に「。」を足した作りでは、要の 11 行と、引の 7 行だけが赤になる
    func testTextPositiveControlRequirementTextChangedFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.appending("。")),
            expected: Self.textFlaws { Self.appendedFlaws($0) },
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

    /// 陽性対照：全行の文を空にした作りでは、116 行の「文が空」と、含むべき語を当てた行（写・ア・別・残・ラ）と、
    /// 要の 11 行と、引の 7 行が赤になる（空の文の確かめが、pauseButton のほかの行でも効いていることを見る・タスク13.3）
    func testTextPositiveControlAllTextsEmptyFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(Self.mappingTexts { _ in "" }),
            // 項目の順は rowProblems と同じ（空 → 写 → ア → 別 → 残 → ラ → 要 → 引）。
            // 引は、差し込む文も空になり「」だけを探すが、空の文には無いので赤になる
            expected: Self.textFlaws { label in
                var items = ["文が空"]
                if Self.photosAppRows.contains(label) {
                    items.append("写真アプリが無い")
                }
                if Self.albumRows.contains(label) {
                    items.append("アルバムが無い")
                }
                if label == Self.distinctionRow {
                    items += ["区別にお気に入りが無い", "区別にウィジェットが無い"]
                }
                if Self.remainsRows.contains(label) {
                    items.append("残りますが無い")
                }
                if label == "removeConfirmMessage" {
                    items.append("写真ライブラリが無い")
                }
                return items + Self.appendedFlaws(label)
            },
            "空の文言では、どの行でも確かめが失敗するはず"
        )
    }

    // MARK: - 引：ほかのキーの文を差し込む（タスク13.3）

    /// 陽性対照：「設定アプリを開く」の文だけを変えた作り（案内の文は差し込まずに直書きした形のまま）では、
    /// settingsHowTo の差し込みの 1 マスだけが赤になる（openSettingsButton には要が無いので、ほかは赤にならない）
    func testTextPositiveControlQuotedButtonNotInsertedFails() {
        var render = SkyAlbumCopyRender.real
        render.text = { $0 == .openSettingsButton ? "設定を開く" : SkyAlbumCopy.text($0) }
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(render),
            expected: ["settingsHowTo：差し込み openSettingsButton が無い"],
            "ボタンの文を差し込まずに直書きした案内では確かめが失敗するはず"
        )
    }

    /// 陽性対照：「今あるアルバムを使う」の文だけを変えた作りでは、名前を含む createdButNotRecorded の差し込みの
    /// 1 マスだけが赤になる（名前を含む文の引も効いていることを見る。変えた文も「アルバム」を含むので、アは赤にならない）
    func testTextPositiveControlQuotedButtonInAlbumNameTextFails() {
        var render = SkyAlbumCopyRender.real
        render.text = { $0 == .conflictUseButton ? "このアルバムを使う" : SkyAlbumCopy.text($0) }
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.textProblems(render),
            expected: ["createdButNotRecorded：差し込み conflictUseButton が無い"],
            "名前を含む案内にボタンの文を差し込まないと確かめが失敗するはず"
        )
    }

    // MARK: - 名：名前は引数から

    /// 陽性対照：渡した名前を使わず、既定の名前（設定の名前）を直書きした作りでは、名前を含む 8 行とも 2 項目が赤になる
    func testNamePositiveControlHardcodedDefaultNameFails() {
        var render = SkyAlbumCopyRender.real
        render.album = { key, _ in SkyAlbumCopy.text(key, albumName: SkyAlbumConfiguration.current.albumTitle) }
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.nameProblems(render),
            expected: SkyAlbumCopyTable.albumLabels.flatMap { ["\($0)：渡した名前が無い", "\($0)：既定の名前がある"] },
            "既定の名前を直書きした文言では確かめが失敗するはず"
        )
    }

    /// 陽性対照：名前を落とした作り（空の名前を入れる）では、名前を含む 8 行とも「渡した名前が無い」だけが赤になる
    func testNamePositiveControlDroppedNameFails() {
        var render = SkyAlbumCopyRender.real
        render.album = { key, _ in SkyAlbumCopy.text(key, albumName: "") }
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.nameProblems(render),
            expected: SkyAlbumCopyTable.albumLabels.map { "\($0)：渡した名前が無い" },
            "名前を落とした文言では確かめが失敗するはず"
        )
    }

    /// 陽性対照：数と名前を含む文で、名前を落とした作り（空の名前を入れる）では、その 2 行の「渡した名前が無い」だけが赤になる
    func testNamePositiveControlCountAlbumDroppedNameFails() {
        var render = SkyAlbumCopyRender.real
        render.countAlbum = { key, count, _ in SkyAlbumCopy.text(key, count: count, albumName: "") }
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.nameProblems(render),
            expected: SkyAlbumCopyTable.countAlbumLabels.map { "\($0)：渡した名前が無い" },
            "数と名前を含む文で名前を落とすと確かめが失敗するはず"
        )
    }

    /// 陽性対照：数と名前を含む文で、既定の名前を直書きした作りでは、その 2 行とも 2 項目が赤になる
    func testNamePositiveControlCountAlbumHardcodedDefaultNameFails() {
        var render = SkyAlbumCopyRender.real
        render.countAlbum = { key, count, _ in
            SkyAlbumCopy.text(key, count: count, albumName: SkyAlbumConfiguration.current.albumTitle)
        }
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.nameProblems(render),
            expected: SkyAlbumCopyTable.countAlbumLabels.flatMap { ["\($0)：渡した名前が無い", "\($0)：既定の名前がある"] },
            "数と名前を含む文で既定の名前を直書きすると確かめが失敗するはず"
        )
    }

    // MARK: - 数：数は引数から・決まった書き方（タスク13.3）

    /// 陽性対照：数を 1 つ含む文で、渡した数を使わず決まった数（0）を出す作りでは、3 行とも 2 項目が赤になる
    func testNumberPositiveControlFixedCountFails() {
        var render = SkyAlbumCopyRender.real
        render.count = { key, _ in SkyAlbumCopy.text(key, count: 0) }
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.numberProblems(render),
            expected: SkyAlbumCopyTable.countRows.flatMap { ["\($0.label)：渡した数が無い", "\($0.label)：桁区切りが無い"] },
            "渡した数を使わない文言では確かめが失敗するはず"
        )
    }

    /// 陽性対照：数を 1 つ含む文で、桁区切りの「,」だけを落とした作りでは、3 行の「桁区切りが無い」だけが赤になる
    func testNumberPositiveControlWithoutGroupingFails() {
        var render = SkyAlbumCopyRender.real
        render.count = { SkyAlbumCopy.text($0, count: $1).replacingOccurrences(of: ",", with: "") }
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.numberProblems(render),
            expected: SkyAlbumCopyTable.countRows.map { "\($0.label)：桁区切りが無い" },
            "桁区切りの無い数では確かめが失敗するはず"
        )
    }

    /// 陽性対照：数と名前を含む文で、渡した数を使わず決まった数（0）を出す作りでは、2 行とも 2 項目が赤になる
    func testNumberPositiveControlCountAlbumFixedCountFails() {
        var render = SkyAlbumCopyRender.real
        render.countAlbum = { key, _, name in SkyAlbumCopy.text(key, count: 0, albumName: name) }
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.numberProblems(render),
            expected: SkyAlbumCopyTable.countAlbumLabels.flatMap { ["\($0)：渡した数が無い", "\($0)：桁区切りが無い"] },
            "数と名前を含む文で渡した数を使わないと確かめが失敗するはず"
        )
    }

    // MARK: - 説：説明の 5 項目（要件3.4・要件13.6・タスク13.3）

    /// 陽性対照：説1 の行から目印の語を消した作りでは、その行の 2 マスだけが赤になる
    func testExplanationPositiveControlOnDeviceDroppedFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.explanationProblems(Self.removingFromExplanation(.explainOnDevice, "iPhoneの中だけ", "送ることはありません")),
            expected: [
                "explainOnDevice：説1 の目印 iPhoneの中だけ が無い",
                "explainOnDevice：説1 の目印 送ることはありません が無い",
            ],
            "端末の中だけで判定すると書いていない説明では確かめが失敗するはず"
        )
    }

    /// 陽性対照：説2 の行から目印の語を消した作りでは、その行の 1 マスだけが赤になる
    func testExplanationPositiveControlOneAlbumDroppedFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.explanationProblems(Self.removingFromExplanation(.explainOneAlbum, "アルバムを1つ")),
            expected: ["explainOneAlbum：説2 の目印 アルバムを1つ が無い"],
            "アルバムを 1 つ作ると書いていない説明では確かめが失敗するはず"
        )
    }

    /// 陽性対照：説3 の行から目印の語を全部消した作りでは、その行の 4 マスが赤になる
    func testExplanationPositiveControlNoChangeDroppedFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.explanationProblems(Self.removingFromExplanation(.explainNoChange, "コピー", "変更", "削除", "一切")),
            expected: [
                "explainNoChange：説3 の目印 コピー が無い",
                "explainNoChange：説3 の目印 変更 が無い",
                "explainNoChange：説3 の目印 削除 が無い",
                "explainNoChange：説3 の目印 一切 が無い",
            ],
            "写真をコピー・変更・削除しないと書いていない説明では確かめが失敗するはず"
        )
    }

    /// 陽性対照：説3 の行から「一切」だけを消した作りでは、その 1 マスだけが赤になる（要件13.6 の「一切削除しない」）
    func testExplanationPositiveControlNeverWordDroppedFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.explanationProblems(Self.removingFromExplanation(.explainNoChange, "一切")),
            expected: ["explainNoChange：説3 の目印 一切 が無い"],
            "「一切削除しない」と書いていない説明では確かめが失敗するはず"
        )
    }

    /// 陽性対照：説4 の行から目印の語を消した作りでは、その行の 2 マスだけが赤になる
    func testExplanationPositiveControlFullAccessDroppedFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.explanationProblems(Self.removingFromExplanation(.explainFullAccess, "許可が要ります", "ため")),
            expected: [
                "explainFullAccess：説4 の目印 許可が要ります が無い",
                "explainFullAccess：説4 の目印 ため が無い",
            ],
            "全写真の許可が要ることと理由を書いていない説明では確かめが失敗するはず"
        )
    }

    /// 陽性対照：説5 の行から目印の語を消した作りでは、その行の 1 マスだけが赤になる
    func testExplanationPositiveControlMayBeWrongDroppedFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.explanationProblems(Self.removingFromExplanation(.explainMayBeWrong, "間違える")),
            expected: ["explainMayBeWrong：説5 の目印 間違える が無い"],
            "判定が間違えることもあると書いていない説明では確かめが失敗するはず"
        )
    }

    /// 陽性対照：説明の表で explainOneAlbum の項目を説1 と書き間違えた表では、説1 が 2 行・説2 が 0 行になり、
    /// その行が説1 の目印を持たない 2 マスも赤になる
    func testExplanationPositiveControlItemMislabeledAsOnDeviceFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.explanationProblems(
                .real,
                rows: Self.explanationRows(replacing: .explainOneAlbum, with: [.photosApp, .album, .explanationItem(.onDevice)])
            ),
            expected: [
                "説1：1 行でなく 2 行",
                "説2：1 行でなく 0 行",
                "explainOneAlbum：説1 の目印 iPhoneの中だけ が無い",
                "explainOneAlbum：説1 の目印 送ることはありません が無い",
            ],
            "5 項目のどれかが 1 行でない説明では確かめが失敗するはず"
        )
    }

    /// 陽性対照：説明の表で explainFullAccess の項目を説3 と書き間違えた表では、説3 が 2 行・説4 が 0 行になり、
    /// その行が説3 の目印を持たない 4 マスも赤になる
    func testExplanationPositiveControlItemMislabeledAsNoChangeFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.explanationProblems(
                .real,
                rows: Self.explanationRows(replacing: .explainFullAccess, with: [.photosApp, .album, .explanationItem(.noChange)])
            ),
            expected: [
                "説3：1 行でなく 2 行",
                "説4：1 行でなく 0 行",
                "explainFullAccess：説3 の目印 コピー が無い",
                "explainFullAccess：説3 の目印 変更 が無い",
                "explainFullAccess：説3 の目印 削除 が無い",
                "explainFullAccess：説3 の目印 一切 が無い",
            ],
            "5 項目のどれかが 1 行でない説明では確かめが失敗するはず"
        )
    }

    /// 陽性対照：説明の表で explainMayBeWrong の項目を書き忘れた表では、説5 が 0 行の 1 件だけが赤になる
    func testExplanationPositiveControlItemForgottenFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.explanationProblems(.real, rows: Self.explanationRows(replacing: .explainMayBeWrong, with: [.album])),
            expected: ["説5：1 行でなく 0 行"],
            "5 項目のどれかが欠けた説明では確かめが失敗するはず"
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
    /// （覆うの確かめの項のうち、名前を含む文の項が効いていることを見る）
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
    /// （覆うの確かめの項のうち、印の項が効いていることを見る）
    func testCoveragePositiveControlMissingSymbolRowFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.coverageProblems(
                symbolRows: SkyAlbumCopyTable.symbolRows.filter { $0.symbol != .removeFromAlbum }
            ),
            expected: ["removeFromAlbum：表に無い"],
            "印の表から抜けたキーがあると確かめが失敗するはず"
        )
    }

    /// 陽性対照：文の表から、タスク13.3 で足した errorTryAgain の行を抜いた表では、「表に無い」の 1 件だけが赤になる
    func testCoveragePositiveControlMissingNewKeyRowFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.coverageProblems(
                textRows: SkyAlbumCopyTable.textRows.filter { $0.key != .errorTryAgain }
            ),
            expected: ["errorTryAgain：表に無い"],
            "表から抜けた新しいキーがあると確かめが失敗するはず"
        )
    }

    /// 陽性対照：名前を含む文の表から、タスク13.3 で足した createdButNotRecorded の行を抜いた表では、「表に無い」の 1 件だけが赤になる
    func testCoveragePositiveControlMissingNewAlbumNameRowFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.coverageProblems(
                albumRows: SkyAlbumCopyTable.albumRows.filter { $0.key != .createdButNotRecorded }
            ),
            expected: ["createdButNotRecorded：表に無い"],
            "名前を含む文の表から抜けた新しいキーがあると確かめが失敗するはず"
        )
    }

    /// 陽性対照：説明の表から explainTiming の行を抜いた表では、「表に無い」の 1 件だけが赤になる（説明の項が効いていることを見る）
    func testCoveragePositiveControlMissingExplanationRowFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.coverageProblems(
                explanationRows: SkyAlbumCopyTable.explanationRows.filter { $0.key != .explainTiming }
            ),
            expected: ["explainTiming：表に無い"],
            "説明の表から抜けたキーがあると確かめが失敗するはず"
        )
    }

    /// 陽性対照：数を含む文の表から addFailedCount の行を抜いた表では、「表に無い」の 1 件だけが赤になる
    func testCoveragePositiveControlMissingCountRowFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.coverageProblems(
                countRows: SkyAlbumCopyTable.countRows.filter { $0.key != .addFailedCount }
            ),
            expected: ["addFailedCount：表に無い"],
            "数を含む文の表から抜けたキーがあると確かめが失敗するはず"
        )
    }

    /// 陽性対照：数と名前を含む文の表から addedSummary の行を抜いた表では、「表に無い」の 1 件だけが赤になる
    func testCoveragePositiveControlMissingCountAlbumRowFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.coverageProblems(
                countAlbumRows: SkyAlbumCopyTable.countAlbumRows.filter { $0.key != .addedSummary }
            ),
            expected: ["addedSummary：表に無い"],
            "数と名前を含む文の表から抜けたキーがあると確かめが失敗するはず"
        )
    }

    // 表を 1 つ空にした作り（タスク13.3）。上の「行を抜く」は 1 つのキーしか赤にしないので、
    // キーごとの「表に無い」のマスが全部効いていることを、表ごとに 1 本で見る

    /// 陽性対照：名前を含まない文の表を空にした表では、Key の全種類が「表に無い」になる
    func testCoveragePositiveControlEmptyTextTableFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.coverageProblems(textRows: []),
            expected: SkyAlbumCopy.Key.allCases.map { "\($0)：表に無い" },
            "名前を含まない文の表が空だと確かめが失敗するはず"
        )
    }

    /// 陽性対照：名前を含む文の表を空にした表では、AlbumNameKey の全種類が「表に無い」になる
    func testCoveragePositiveControlEmptyAlbumNameTableFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.coverageProblems(albumRows: []),
            expected: SkyAlbumCopy.AlbumNameKey.allCases.map { "\($0)：表に無い" },
            "名前を含む文の表が空だと確かめが失敗するはず"
        )
    }

    /// 陽性対照：印の表を空にした表では、Symbol の全種類が「表に無い」になる
    func testCoveragePositiveControlEmptySymbolTableFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.coverageProblems(symbolRows: []),
            expected: SkyAlbumCopy.Symbol.allCases.map { "\($0)：表に無い" },
            "印の表が空だと確かめが失敗するはず"
        )
    }

    /// 陽性対照：説明の表を空にした表では、Explanation の全種類が「表に無い」になる
    func testCoveragePositiveControlEmptyExplanationTableFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.coverageProblems(explanationRows: []),
            expected: SkyAlbumCopy.Explanation.allCases.map { "\($0)：表に無い" },
            "説明の表が空だと確かめが失敗するはず"
        )
    }

    /// 陽性対照：数を含む文の表を空にした表では、CountKey の全種類が「表に無い」になる
    func testCoveragePositiveControlEmptyCountTableFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.coverageProblems(countRows: []),
            expected: SkyAlbumCopy.CountKey.allCases.map { "\($0)：表に無い" },
            "数を含む文の表が空だと確かめが失敗するはず"
        )
    }

    /// 陽性対照：数と名前を含む文の表を空にした表では、CountAlbumKey の全種類が「表に無い」になる
    func testCoveragePositiveControlEmptyCountAlbumTableFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.coverageProblems(countAlbumRows: []),
            expected: SkyAlbumCopy.CountAlbumKey.allCases.map { "\($0)：表に無い" },
            "数と名前を含む文の表が空だと確かめが失敗するはず"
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

    // MARK: - 大きさ（要件12.9・タスク13.3）

    /// 陽性対照：いつも同じ文（どの行の期待とも違う「約1.0 KB」）を返す作りでは、大きさの表の 9 行が全部赤になる
    func testSizePositiveControlConstantTextFails() {
        var render = SkyAlbumCopyRender.real
        render.storageSize = { _ in "約1.0 KB" }
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.sizeProblems(render),
            expected: SkyAlbumCopyTable.sizeRows.map { "\($0.label)：期待と違う" },
            "大きさを見ずに同じ文を返す作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 写し：未処理の理由（要件6.4・タスク13.3）

    /// 陽性対照：loadFailed（読み込めなかった）を iCloudOnly の名前へ写した作りでは、その 1 行だけが赤になる
    func testPendingPositiveControlLoadFailedAsICloudOnlyFails() {
        var render = SkyAlbumCopyRender.real
        render.pendingKey = { $0 == .loadFailed ? .pendingICloudOnly : SkyAlbumCopy.pendingReasonKey($0) }
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.pendingProblems(render),
            expected: ["loadFailed：期待と違う"],
            "未処理の理由を取り違えた写しでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：理由を見ずにいつも同じキー（pendingLabel）を返す作りでは、4 行とも赤になる
    func testPendingPositiveControlConstantKeyFails() {
        var render = SkyAlbumCopyRender.real
        render.pendingKey = { _ in .pendingLabel }
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.pendingProblems(render),
            expected: SkyAlbumCopyTable.pendingRows.map { "\($0.label)：期待と違う" },
            "理由を見ない写しでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：写しの表から interrupted の行を抜いた表では、「表に無い」の 1 件だけが赤になる
    func testPendingPositiveControlMissingRowFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.pendingProblems(.real, rows: SkyAlbumCopyTable.pendingRows.filter { $0.input != .interrupted }),
            expected: ["interrupted：表に無い"],
            "写しの表から抜けた理由があると確かめが失敗するはず"
        )
    }

    /// 陽性対照：写しの表を空にした表では、「表が空」と、未処理の理由の全種類の「表に無い」が赤になる
    func testPendingPositiveControlEmptyTableFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.pendingProblems(.real, rows: []),
            expected: ["表が空"] + SkyPendingReason.allCases.map { "\($0)：表に無い" },
            "写しの表が空だと確かめが失敗するはず"
        )
    }

    // MARK: - 写し：エラー（要件13.8・タスク13.3）

    /// 陽性対照：storageFull（端末の記録の空き容量の不足）を errorStoreUnreadable（記録の消去を勧める文）へ写した作りでは、
    /// その 1 行だけが赤になる（design.md の記録の節「空き容量の不足を storeUnreadable と言わない」）
    func testErrorPositiveControlStorageFullAsStoreUnreadableFails() {
        var render = SkyAlbumCopyRender.real
        render.errorKey = { $0 == .storageFull ? .errorStoreUnreadable : SkyAlbumCopy.errorKey($0) }
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.errorProblems(render),
            expected: ["storageFull：期待と違う"],
            "空き容量の不足に記録の消去を勧める写しでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：cancelled（利用者が止めた）にも文を出す作りでは、その 1 行だけが赤になる
    func testErrorPositiveControlCancelledShownFails() {
        var render = SkyAlbumCopyRender.real
        render.errorKey = { $0 == .cancelled ? .errorTryAgain : SkyAlbumCopy.errorKey($0) }
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.errorProblems(render),
            expected: ["cancelled：期待と違う"],
            "利用者が止めたのに失敗の文を出す写しでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：エラーを見ずにいつも文を出さない（nil）作りでは、cancelled を除く 31 行が赤になる（タスク15.1 で 30→31）
    func testErrorPositiveControlAlwaysNoTextFails() {
        var render = SkyAlbumCopyRender.real
        render.errorKey = { _ in nil }
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.errorProblems(render),
            expected: SkyAlbumCopyTable.errorRows.filter { $0.input != .cancelled }.map { "\($0.label)：期待と違う" },
            "エラーを見ない写しでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：写しの表から saveFailed の行を抜いた表では、「表に無い」の 1 件だけが赤になる
    func testErrorPositiveControlMissingRowFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.errorProblems(.real, rows: SkyAlbumCopyTable.errorRows.filter { $0.input != .saveFailed }),
            expected: ["saveFailed：表に無い"],
            "写しの表から抜けたエラーの種類があると確かめが失敗するはず"
        )
    }

    /// 陽性対照：写しの表を空にした表では、「表が空」と、エラーの 12 種類の「表に無い」が赤になる（タスク15.1 で 11→12）
    func testErrorPositiveControlEmptyTableFails() {
        SkyRuleTable.assertFlawCaught(
            SkyAlbumCopyTable.errorProblems(.real, rows: []),
            expected: ["表が空"] + SkyAlbumCopyTable.errorCaseNames.map { "\($0)：表に無い" },
            "写しの表が空だと確かめが失敗するはず"
        )
    }
}
