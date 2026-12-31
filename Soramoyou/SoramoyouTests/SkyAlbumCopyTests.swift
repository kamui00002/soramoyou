//
//  SkyAlbumCopyTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの画面の文言のテスト（Kiro sky-photo-auto-album タスク13.2・タスク13.3・要件13.1〜13.8・要件10.15）
//
//  - 文の中身そのものは写さない（文の正は SkyAlbumCopy の 1 か所だけ）。表には、行ごとに当てる項目
//    （写真アプリ・アルバム・削除の語が無い・残ります など）だけを書き、文がその項目を守るかを見る
//  - 項目は、タスク13.2 の承認済みの案（2026-11-30）とタスク13.3 の承認済みの案（2026-12-01）の文言の一覧の列から写した。
//    要件の文と一致すべき行（要の行）の期待の文は requirements.md から手で写した（実装から作らない）。
//    表を変えたら、陽性対照の期待も同時に変えること
//  - 確かめは 9 つに分ける（文の表・名前の表・印の表・表がキーの全種類を覆う・説明の 5 項目・数の表・大きさの表・
//    未処理の理由の写し・エラーの写し）。どれも「破れの一覧」を返し、本物では空、陽性対照
//    （SkyAlbumCopyPositiveControlTests）では壊した所の分とぴったり同じになることを見る。
//    表が空・行の名前が重なるときも破れにする（SkyRuleTable.holdProblems）
//  - 行の名前はキーの名前（"\(key)"）。名前が重なる＝同じキーの行が 2 つある、になるので、
//    「キーの全種類をちょうど 1 回ずつ覆う」の「1 回」は holdProblems の重なりの確かめで見る。
//    文の表は Key・AlbumNameKey・Explanation・CountKey・CountAlbumKey と大きさの 1 行で、行の名前を 1 つの空間にする
//    （キーの名前は、列挙をまたいでも重ならないように付けた）
//  - タスク13.3 で足したもの：約束の語（全行）・差し込み（引）・説明の 5 項目（文の表とは別の確かめ）・数の表・
//    大きさの表・写しの表 2 つ（未処理の理由・エラー）
//  - タスク17.1 で足したもの：文の表の 3 行（オンボーディングの 1 枚の本文・What's New の 1 枚の題と本文）
//  - 限り：語の部分一致しか見ない（「フォルダを作ると思わせる表現」「取り違えない」「約束に読める」の意味は機械では見られず、
//    利用者が読んで決める）。半角カナの「ﾌｫﾙﾀﾞ」・英語の folder・📑 は見ない。禁止語の一覧はテスト側の写しで、
//    お気に入り（FavoritesView）やオンボの文が変わると古くなる。画面が文言の型だけを読むかは、画面がまだ無いので見ていない
//

import Foundation
@testable import Soramoyou
import UIKit
import XCTest

// MARK: - 描き方（本物か、壊した作りか）

/// 文言の型から、文と印と写しを取り出す作り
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
    /// 説明の文（タスク13.3）
    var explanation: (SkyAlbumCopy.Explanation) -> String
    /// 数を 1 つ含む文（2 つ目の引数が数。タスク13.3）
    var count: (SkyAlbumCopy.CountKey, Int) -> String
    /// 数とアルバムの名前を含む文（2 つ目の引数が数、3 つ目が名前。タスク13.3）
    var countAlbum: (SkyAlbumCopy.CountAlbumKey, Int, String) -> String
    /// 端末の記録の大きさの文（引数はバイト。タスク13.3）
    var storageSize: (Int64) -> String
    /// 未処理の理由から、名前のキーへの写し（タスク13.3）
    var pendingKey: (SkyPendingReason) -> SkyAlbumCopy.Key
    /// エラーから、理由の文のキーへの写し（nil は文を出さない。タスク13.3）
    var errorKey: (SkyAlbumError) -> SkyAlbumCopy.Key?

    /// 本物の作り。text はオーバーロードがあるので、関数を直接渡さずクロージャで包む
    static var real: SkyAlbumCopyRender {
        SkyAlbumCopyRender(
            text: { SkyAlbumCopy.text($0) },
            album: { SkyAlbumCopy.text($0, albumName: $1) },
            symbol: { SkyAlbumCopy.symbol($0) },
            explanation: { SkyAlbumCopy.text($0) },
            count: { SkyAlbumCopy.text($0, count: $1) },
            countAlbum: { SkyAlbumCopy.text($0, count: $1, albumName: $2) },
            storageSize: { SkyAlbumCopy.storageSizeText(bytes: $0) },
            pendingKey: { SkyAlbumCopy.pendingReasonKey($0) },
            errorKey: { SkyAlbumCopy.errorKey($0) }
        )
    }
}

// MARK: - 表と確かめ

/// 文言の表と、9 つの確かめ
enum SkyAlbumCopyTable {
    // MARK: - 行と項目

    /// 文の行に当てる項目。禁止語・約束の語・区別の行の外の「お気に入り」・空の文は、全行に当てるのでここには書かない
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
        /// 引：ほかのキーの文を「」で囲んで含む（タスク13.3）。案内の文が、差し込んだボタンなどの今の文を持つこと
        case quotes(SkyAlbumCopy.Key)
        /// 説：要件3.4 の 5 項目のどれを書いた行か（タスク13.3）。文の表では見ず、説明の確かめ（explanationProblems）だけが見る
        /// （文の表に混ぜると、説2 の目印の「アルバム」を消す陽性対照など、タスク13.2 の陽性対照の期待まで変わるため）
        case explanationItem(ExplanationItem)
    }

    /// 要件3.4 の説明の 5 項目（説1〜説5）。目印の語は、タスク13.3 の承認済みの案（§3-3）から写した
    enum ExplanationItem: CaseIterable, Equatable {
        case onDevice, oneAlbum, noChange, fullAccess, mayBeWrong

        /// 破れの文に出す名前
        var label: String {
            switch self {
            case .onDevice: "説1"
            case .oneAlbum: "説2"
            case .noChange: "説3"
            case .fullAccess: "説4"
            case .mayBeWrong: "説5"
            }
        }

        /// その項目を書いた行が、全部含むべき目印の語
        var markers: [String] {
            switch self {
            // 写真を端末の中だけで解析し、画像を外部へ送らないこと
            case .onDevice: ["iPhoneの中だけ", "送ることはありません"]
            // 写真アプリに専用アルバムを 1 つ作ること
            case .oneAlbum: ["アルバムを1つ"]
            // 写真をコピー・変更・削除しないこと（要件13.6 の「アプリは写真を一切削除しない」も、この行に書く）
            case .noChange: ["コピー", "変更", "削除", "一切"]
            // 全写真の許可が要ることと、その理由
            case .fullAccess: ["許可が要ります", "ため"]
            // 判定は間違えることもあること（要件13.7）
            case .mayBeWrong: ["間違える"]
            }
        }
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

    // MARK: - 文の表（名前を含まない 95 行）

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
        // 自動追加（タスク21.4）。項目は 2026-12-26 の承認済みの案から写した（一覧の見出し 2 つは、画面の題が「アルバム」を持つ）
        Row(.autoAddToggleTitle, [.album]),
        Row(.autoAddExceptionNote, [.album, .quotes(.newPhotosButton), .quotes(.rescanButton)]),
        Row(.autoAddOffNote, [.album, .noDeletion, .remains]),
        Row(.autoAddedCountLabel, [.album]),
        Row(.autoAddedSectionTitle),
        Row(.confirmedSectionTitle),
        // 候補の確認
        Row(.skySectionTitle, [.requirement("空")]), // 要件7.1
        Row(.holdSectionTitle, [.requirement("保留")]), // 要件7.1
        Row(.holdSectionNote),
        // VoiceOver で読む呼び名（2026-12-27 に利用者が承認した言い方。つなげた文は SkyAlbumScreenFixTests が見る）
        Row(.skyPhotoName),
        Row(.holdPhotoName),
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
        // 外す操作からもエラーの写しで届く（albumMissing）ので、削も当てる（タスク13.3・2026-12-01 の Claude の決定）
        Row(.albumMissingTitle, [.photosApp, .album, .noDeletion]),
        Row(.recreateButton, [.album]),
        // 許可の状態ごとの説明（タスク13.3）
        Row(.permissionRationaleTitle),
        Row(.permissionNextHint, [.quotes(.permissionContinueButton)]),
        Row(.permissionOptionalNote),
        Row(.unavailableTitle),
        Row(.limitedReason, [.photosApp, .album]),
        Row(.deniedReason),
        Row(.restrictedReason),
        Row(.settingsHowTo, [.quotes(.openSettingsButton), .quotes(.fullAccessOptionName), .quotes(.fullAccessOptionLegacyName)]),
        // 要件4.7 は 2026-12-01 に「設定アプリで「フルアクセス」（iOS 16では「すべての写真」）に変える方法を示し…」へ
        // 直した（利用者の決定）。その文から手で写した
        Row(.fullAccessOptionName, [.requirement("フルアクセス")]), // 要件4.7
        Row(.fullAccessOptionLegacyName, [.requirement("すべての写真")]), // 要件4.7
        // スキャンの進み具合・件数・止まったとき（タスク13.3）
        Row(.initialScanHint, [.quotes(.scanButton)]),
        Row(.scanningTitle),
        Row(.scanningNote),
        Row(.scanningNoteContinuing, [.requirement("ほかのアプリに移っても、しばらく続きます。途中で止まったら、続きから再開できます。")]), // 要件17.15
        Row(.continuingTitle, [.requirement("空の写真の判定")]), // 要件17.14
        Row(.continuingSubtitle, [.requirement("そらもよう")]), // 要件17.14
        Row(.progressTotalLabel),
        Row(.progressJudgedLabel),
        Row(.nonSkyLabel),
        Row(.pendingLabel),
        Row(.pendingNote),
        Row(.pendingICloudOnly),
        Row(.pendingLoadFailed),
        Row(.pendingPermissionChanged),
        Row(.pendingInterrupted),
        Row(.iCloudOnlyNote),
        Row(.pausedTitle),
        Row(.resumeHint, [.quotes(.resumeButton)]),
        Row(.pausedThermalMessage),
        Row(.scanStoppedTitle),
        Row(.lowPowerNotice),
        Row(.scanFinishedTitle),
        Row(.checkBeforeAddingNote, [.album]),
        Row(.rescanAvailableMessage, [.album, .quotes(.rescanButton)]),
        Row(.storageUsageLabel),
        // 失敗したとき（タスク13.3）
        Row(.retryButton),
        Row(.retryAddButton, [.album]),
        Row(.createFailedTitle, [.photosApp, .album]),
        Row(.removeFailedTitle, [.album, .noDeletion]),
        Row(.restoreFailedTitle, [.noDeletion]),
        // 記録の消去の文なので「消」を含む（タスク13.2 の eraseRecordsButton と同じく、削を当てない）
        Row(.eraseFailedTitle),
        Row(.albumMissingMessage, [.album, .noDeletion]),
        // エラーの理由（タスク13.3）。外す操作から届く 4 つには削を当てる
        Row(.errorPermission, [.noDeletion]),
        Row(.errorStorageFull, [.noDeletion]),
        // 記録の消去を案内するので「消」を含む。削を当てず、アルバムと写真が残ることで言い切る（残）
        Row(.errorStoreUnreadable, [.photosApp, .album, .remains]),
        Row(.errorDeclined, [.noDeletion]),
        Row(.errorTryAgain, [.noDeletion]),
        // 新機能の案内（タスク17.1）。項目は 2026-12-10 の承認済みの案から写した（題は「アルバム」だけ。写真アプリの言葉は本文が持つ）
        Row(.onboardingDescription, [.photosApp, .album]),
        Row(.whatsNewTitle, [.album]),
        Row(.whatsNewDescription, [.photosApp, .album]),
        // タスク24（2026-12-31 の承認済みの文）
        Row(.whatsNewContinuingTitle, []),
        Row(.whatsNewContinuingDescription, [.photosApp, .album]),
    ]

    // MARK: - 文の表（名前を含む 8 行）

    /// 文の表では、設定の名前（SkyAlbumConfiguration.current.albumTitle。作る前の決まった名前）で描く。
    /// 名前の表では、ためしの名前で描く
    static let albumRows: [Row<SkyAlbumCopy.AlbumNameKey>] = [
        Row(.featureSubtitle, [.photosApp, .album]),
        Row(.distinction, [.photosApp, .album, .distinction]),
        Row(.disableNote, [.photosApp, .album, .noDeletion, .remains]),
        Row(.eraseConfirmMessage, [.photosApp, .album, .remains]),
        Row(.conflictMessage, [.photosApp, .album, .noDeletion]),
        Row(.removeConfirmTitle, [.photosApp, .album, .noDeletion]),
        // タスク13.3（タスク12.1 の申し送り）
        Row(.createdButNotRecorded, [.photosApp, .album, .quotes(.conflictTitle), .quotes(.conflictUseButton)]),
        // タスク21.4（後から外せることを言う文なので、削も当てる）
        Row(.autoAddNote, [.photosApp, .album, .noDeletion]),
    ]

    // MARK: - 文の表（説明の 6 行・タスク13.3）

    /// 説の項目は説明の確かめ（explanationProblems）だけが見る。写・アなどは文の表が見る
    static let explanationRows: [Row<SkyAlbumCopy.Explanation>] = [
        Row(.explainOnDevice, [.explanationItem(.onDevice)]),
        Row(.explainOneAlbum, [.photosApp, .album, .explanationItem(.oneAlbum)]),
        // 要件13.6 のため「削除」を書く唯一の行。削は当てない（外す周りの文ではない）
        Row(.explainNoChange, [.explanationItem(.noChange)]),
        Row(.explainFullAccess, [.photosApp, .album, .explanationItem(.fullAccess)]),
        Row(.explainMayBeWrong, [.album, .explanationItem(.mayBeWrong)]),
        // 要件10.15 の時機の文。5 項目の外（約束の語は全行の確かめで見る）
        Row(.explainTiming),
    ]

    // MARK: - 文の表（数を含む 6 行・タスク13.3）

    /// 文の表では、ためしの数（sampleCount）で描く
    static let countRows: [Row<SkyAlbumCopy.CountKey>] = [
        Row(.photoCount),
        Row(.awaitingReviewCount),
        Row(.addFailedCount, [.album]),
        Row(.photoNumber),
    ]

    /// 文の表では、ためしの数と設定の名前で描く
    static let countAlbumRows: [Row<SkyAlbumCopy.CountAlbumKey>] = [
        Row(.confirmAddSummary, [.photosApp, .album]),
        Row(.addedSummary, [.photosApp, .album]),
    ]

    /// 大きさの文の行の名前（文の表の最後の 1 行。全行の確かめだけを当て、ためしの大きさで描く）
    static let storageSizeLabel = "storageSizeText"

    // MARK: - 印の表

    static let symbolRows: [SymbolRow] = [
        SymbolRow(symbol: .settingsSection, forbidsTrash: false),
        SymbolRow(symbol: .removeFromAlbum, forbidsTrash: true),
    ]

    // MARK: - 行の名前（表の順）

    /// 文の表の行の名前（名前を含まない 95 行・名前を含む 8 行・説明 6 行・数 4 行・数と名前 2 行・大きさ 1 行の順。116 行）
    static var textLabels: [String] {
        var labels = textRows.map(\.label)
        labels += albumRows.map(\.label)
        labels += explanationRows.map(\.label)
        labels += countRows.map(\.label)
        labels += countAlbumRows.map(\.label)
        labels.append(storageSizeLabel)
        return labels
    }

    /// 名前を含む文（AlbumNameKey）の行の名前（8 行。タスク13.2 の名前の陽性対照は、これで期待を作る）
    static var albumLabels: [String] {
        albumRows.map(\.label)
    }

    /// 数と名前を含む文（CountAlbumKey）の行の名前（2 行）
    static var countAlbumLabels: [String] {
        countAlbumRows.map(\.label)
    }

    /// 名前の表の行の名前（名前を含む 8 行のあとに、数と名前を含む 2 行）
    static var nameLabels: [String] {
        albumLabels + countAlbumLabels
    }

    /// 数の表の行の名前（数を含む 4 行のあとに、数と名前を含む 2 行）
    static var numberLabels: [String] {
        countRows.map(\.label) + countAlbumLabels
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

    /// 約束の語（部分一致・この順に見る・タスク13.3）。精度を約束しない（要件13.7）5 つと、
    /// アプリを開いていない間の整理と撮影の直後の追加を約束しない（要件10.15）5 つ。部分一致なので「必ずしも」「不正確」も拾う
    static let promiseWords = [
        "必ず", "確実", "正確", "100%", "完璧",
        "撮ってすぐ", "撮影の直後", "すぐに追加", "バックグラウンド", "閉じていても",
    ]

    /// 外す系の行に書かない語（要件13.5）。「消」は「消す」「消えます」も拾う
    static let deletionWords = ["削除", "消", "ゴミ箱"]

    /// 区別の文（要件13.4）が含むべき 2 つの語
    static let distinctionWords = ["お気に入り", "ウィジェット"]

    /// 禁じる印の名前の頭。bookmark はアプリの🔖、folder はフォルダ、photo.stack はウィジェットの「アルバム」の印
    static let forbiddenSymbolPrefixes = ["bookmark", "folder", "photo.stack"]

    /// 名前の表で渡す、ためしのアルバムの名前（どの文にも元から含まれない語にする）
    static let sampleAlbumName = "ためしの名前"

    /// 文の表と数の表で渡す、ためしの数（どの文にも元から含まれない数にする。「1つ」と重なる 1 は使わない）
    static let sampleCount = 37

    /// 数の表で桁区切りを見るための、ためしの大きい数と、その決まった書き方（3 桁ごとに「,」）
    static let sampleLargeCount = 1_234_567
    static let sampleLargeCountText = "1,234,567"

    /// 文の表で大きさの文を描く、ためしの大きさ（バイト）
    static let sampleBytes: Int64 = 1_234_567

    // MARK: - 確かめ 1：文の表（要件13.1〜13.5・要件13.7・要件10.15）

    /// 文の表の破れ（表の行の順。行の中は rowProblems の項目の順）
    static func textProblems(_ render: SkyAlbumCopyRender) -> [String] {
        // 名前を含む文は、設定の名前（作る前の決まった名前）で描く。数を含む文はためしの数で、大きさはためしの大きさで描く
        let name = SkyAlbumConfiguration.current.albumTitle
        var rendered: [RenderedText] = []
        rendered += textRows.map { RenderedText(label: $0.label, text: render.text($0.key), checks: $0.checks) }
        rendered += albumRows.map { RenderedText(label: $0.label, text: render.album($0.key, name), checks: $0.checks) }
        rendered += explanationRows.map { RenderedText(label: $0.label, text: render.explanation($0.key), checks: $0.checks) }
        rendered += countRows.map { RenderedText(label: $0.label, text: render.count($0.key, sampleCount), checks: $0.checks) }
        rendered += countAlbumRows.map {
            RenderedText(label: $0.label, text: render.countAlbum($0.key, sampleCount, name), checks: $0.checks)
        }
        rendered.append(RenderedText(label: storageSizeLabel, text: render.storageSize(sampleBytes), checks: []))
        let problems = rendered.flatMap { row in
            rowProblems(row.text, row.checks, quoted: render.text).map { "\(row.label)：\($0)" }
        }
        return SkyRuleTable.holdProblems(labels: textLabels, problems: problems)
    }

    /// 描いた文の 1 行
    private struct RenderedText {
        let label: String
        let text: String
        let checks: [Check]
    }

    /// 1 行の破れの項目。順は固定（空の文 → 禁止語 → 約束の語 → 区 → 写 → ア → 別 → 削 → 残 → ラ → 要 → 引）。
    /// 陽性対照の期待はこの順で並べるので、順を変えたら陽性対照の期待も変えること。説の項目はここでは見ない
    /// - Parameter quoted: 引の項目で、差し込んだキーの今の文を引く口（陽性対照では壊した作りの文になる）
    private static func rowProblems(_ text: String, _ checks: [Check], quoted: (SkyAlbumCopy.Key) -> String) -> [String] {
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

        // 約束の語（全行・一覧の順。要件13.7・要件10.15）
        for word in promiseWords where text.contains(word) {
            found.append("約束の語 \(word)")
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

        // 引：差し込んだキーの今の文を「」で囲んで含む（差し込まずに直書きすると、ボタンの文を変えたときに古い名前が残る）
        for case let .quotes(key) in checks where !text.contains("「\(quoted(key))」") {
            found.append("差し込み \(key) が無い")
        }

        return found
    }

    // MARK: - 確かめ 2：名前の表（名前は引数から・既定の名前を直書きしない）

    /// 名前を含む 8 行と、数と名前を含む 2 行を、ためしの名前で描いた破れ。
    /// 渡した名前を含み、既定の名前（設定の名前）を含まないこと
    static func nameProblems(_ render: SkyAlbumCopyRender) -> [String] {
        let defaultName = SkyAlbumConfiguration.current.albumTitle
        var rendered: [(label: String, text: String)] = []
        rendered += albumRows.map { (label: $0.label, text: render.album($0.key, sampleAlbumName)) }
        rendered += countAlbumRows.map { (label: $0.label, text: render.countAlbum($0.key, sampleCount, sampleAlbumName)) }
        let problems = rendered.flatMap { row -> [String] in
            var found: [String] = []
            if !row.text.contains(sampleAlbumName) {
                found.append("渡した名前が無い")
            }
            if row.text.contains(defaultName) {
                found.append("既定の名前がある")
            }
            return found.map { "\(row.label)：\($0)" }
        }
        return SkyRuleTable.holdProblems(labels: nameLabels, problems: problems)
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
        symbolRows: [SymbolRow] = SkyAlbumCopyTable.symbolRows,
        explanationRows: [Row<SkyAlbumCopy.Explanation>] = SkyAlbumCopyTable.explanationRows,
        countRows: [Row<SkyAlbumCopy.CountKey>] = SkyAlbumCopyTable.countRows,
        countAlbumRows: [Row<SkyAlbumCopy.CountAlbumKey>] = SkyAlbumCopyTable.countAlbumRows
    ) -> [String] {
        var labels = textRows.map(\.label)
        labels += albumRows.map(\.label)
        labels += symbolRows.map(\.label)
        labels += explanationRows.map(\.label)
        labels += countRows.map(\.label)
        labels += countAlbumRows.map(\.label)
        var problems = missing(SkyAlbumCopy.Key.allCases, covered: textRows.map(\.key))
        problems += missing(SkyAlbumCopy.AlbumNameKey.allCases, covered: albumRows.map(\.key))
        problems += missing(SkyAlbumCopy.Symbol.allCases, covered: symbolRows.map(\.symbol))
        problems += missing(SkyAlbumCopy.Explanation.allCases, covered: explanationRows.map(\.key))
        problems += missing(SkyAlbumCopy.CountKey.allCases, covered: countRows.map(\.key))
        problems += missing(SkyAlbumCopy.CountAlbumKey.allCases, covered: countAlbumRows.map(\.key))
        return SkyRuleTable.holdProblems(labels: labels, problems: problems)
    }

    /// 全種類のうち、表に無いものの破れ（全種類の順）
    private static func missing<T: Equatable>(_ all: [T], covered: [T]) -> [String] {
        all.filter { !covered.contains($0) }.map { "\($0)：表に無い" }
    }

    // MARK: - 確かめ 5：説明の 5 項目（タスク13.3・要件3.4・要件13.6）

    /// 説明の破れ。① 説1〜説5 がちょうど 1 行ずつある ② 各行が、その項目の目印の語を全部含む。
    /// 「Explanation の全種類を表が覆う」は確かめ 4 が見る（画面は allCases を回すので、①②④で「画面の説明に 5 項目がそろう」）。
    /// 順は固定（項目ごとの行の数を説1〜説5 の順 → 行の順に目印の語）
    /// - Parameter rows: 説明の表（陽性対照は、項目を書き間違えた表を渡す）
    static func explanationProblems(
        _ render: SkyAlbumCopyRender,
        rows: [Row<SkyAlbumCopy.Explanation>] = SkyAlbumCopyTable.explanationRows
    ) -> [String] {
        var problems: [String] = []
        for item in ExplanationItem.allCases {
            let count = rows.filter { $0.checks.contains(.explanationItem(item)) }.count
            if count != 1 {
                problems.append("\(item.label)：1 行でなく \(count) 行")
            }
        }
        for row in rows {
            let text = render.explanation(row.key)
            for case let .explanationItem(item) in row.checks {
                for marker in item.markers where !text.contains(marker) {
                    problems.append("\(row.label)：\(item.label) の目印 \(marker) が無い")
                }
            }
        }
        return SkyRuleTable.holdProblems(labels: rows.map(\.label), problems: problems)
    }

    // MARK: - 確かめ 6：数の表（数は引数から・決まった書き方）

    /// 数の表の 1 行（数を入れて描く口）
    private struct NumberRow {
        let label: String
        let make: (Int) -> String
    }

    /// 数を含む 4 行と、数と名前を含む 2 行の破れ。ためしの数を含み（数を直書きしない）、
    /// 大きい数は 3 桁ごとに「,」を入れて書く（端末の言語に左右されない決まった書き方）。順は固定（渡した数 → 桁区切り）
    static func numberProblems(_ render: SkyAlbumCopyRender) -> [String] {
        let name = SkyAlbumConfiguration.current.albumTitle
        var rows: [NumberRow] = []
        for row in countRows {
            rows.append(NumberRow(label: row.label) { render.count(row.key, $0) })
        }
        for row in countAlbumRows {
            rows.append(NumberRow(label: row.label) { render.countAlbum(row.key, $0, name) })
        }
        let problems = rows.flatMap { row -> [String] in
            var found: [String] = []
            if !row.make(sampleCount).contains(String(sampleCount)) {
                found.append("渡した数が無い")
            }
            if !row.make(sampleLargeCount).contains(sampleLargeCountText) {
                found.append("桁区切りが無い")
            }
            return found.map { "\(row.label)：\($0)" }
        }
        return SkyRuleTable.holdProblems(labels: numberLabels, problems: problems)
    }

    // MARK: - 確かめ 7：大きさの表（要件12.9）

    /// 大きさの表。期待の文は、決まり（1000 で 1 段・小数 1 桁・四捨五入は 1 回・KB から TB・0 と負は 0・
    /// 数字と単位の間は半角の空白）から手で書いた（実装から作らない）。境目（ちょうど半分・単位が上がる所）を入れる
    static let sizeRows: [SkyRuleRow<Int64, String>] = [
        SkyRuleRow(label: "0バイト", input: 0, expected: "約0.0 KB"),
        SkyRuleRow(label: "負の数は0", input: -5, expected: "約0.0 KB"),
        SkyRuleRow(label: "KBで下がる", input: 1234, expected: "約1.2 KB"),
        SkyRuleRow(label: "KBでちょうど半分は上がる", input: 1250, expected: "約1.3 KB"),
        SkyRuleRow(label: "KBのいちばん上", input: 999_949, expected: "約999.9 KB"),
        SkyRuleRow(label: "丸めて1000.0KBならMB", input: 999_950, expected: "約1.0 MB"),
        SkyRuleRow(label: "MB", input: 1_234_567, expected: "約1.2 MB"),
        SkyRuleRow(label: "GBでちょうど半分は上がる", input: 1_250_000_000, expected: "約1.3 GB"),
        SkyRuleRow(label: "TB", input: 5_000_000_000_000, expected: "約5.0 TB"),
    ]

    /// 大きさの表の破れ（表の順。行の名前：期待と違う）
    static func sizeProblems(_ render: SkyAlbumCopyRender) -> [String] {
        SkyRuleTable.holdProblems(labels: sizeRows.map(\.label), problems: SkyRuleTable.problems(sizeRows, render.storageSize))
    }

    // MARK: - 確かめ 8：未処理の理由の写し（要件6.4）

    /// 未処理の理由 → 名前のキー（タスク13.3 の承認済みの案 §2-7 から手で書いた）
    static let pendingRows: [SkyRuleRow<SkyPendingReason, SkyAlbumCopy.Key>] = [
        SkyRuleRow(label: "iCloudOnly", input: .iCloudOnly, expected: .pendingICloudOnly),
        SkyRuleRow(label: "loadFailed", input: .loadFailed, expected: .pendingLoadFailed),
        SkyRuleRow(label: "permissionChanged", input: .permissionChanged, expected: .pendingPermissionChanged),
        SkyRuleRow(label: "interrupted", input: .interrupted, expected: .pendingInterrupted),
    ]

    /// 写しの破れ。順は固定（表に無い理由を全種類の順 → 写し先が違う行を表の順）
    /// - Parameter rows: 写しの表（陽性対照は、行を抜いた表を渡す）
    static func pendingProblems(
        _ render: SkyAlbumCopyRender,
        rows: [SkyRuleRow<SkyPendingReason, SkyAlbumCopy.Key>] = SkyAlbumCopyTable.pendingRows
    ) -> [String] {
        var problems = missing(SkyPendingReason.allCases, covered: rows.map(\.input))
        problems += SkyRuleTable.problems(rows, render.pendingKey)
        return SkyRuleTable.holdProblems(labels: rows.map(\.label), problems: problems)
    }

    // MARK: - 確かめ 9：エラーの写し（要件13.8）

    /// 許可の状態の全種類（種類が増えたら authorizationListGuard が組めなくなる）
    static let authorizations: [SkyLibraryAuthorization] = [.notDetermined, .restricted, .denied, .limited, .authorized]

    /// PhotoKit のエラーの種類の全種類（種類が増えたら failureListGuard が組めなくなる）
    static let failures: [SkyPhotoKitFailure] = [.accessDenied, .notEnoughSpace, .userCancelled, .operationInterrupted, .other]

    /// 許可の状態が増えたら、ここが組めなくなる（上の一覧に書き足す合図）
    private static func authorizationListGuard(_ status: SkyLibraryAuthorization) {
        switch status {
        case .notDetermined, .restricted, .denied, .limited, .authorized: break
        }
    }

    /// PhotoKit のエラーの種類が増えたら、ここが組めなくなる（上の一覧に書き足す合図）
    private static func failureListGuard(_ failure: SkyPhotoKitFailure) {
        switch failure {
        case .accessDenied, .notEnoughSpace, .userCancelled, .operationInterrupted, .other: break
        }
    }

    /// 本機能のエラーの種類の名前（12 個。種類が増えたら errorLabel が組めなくなるので、ここにも書き足す）
    static let errorCaseNames = [
        "permissionInsufficient", "albumMissing", "storageFull", "storeUnreadable", "historyUnavailable", "addFailed",
        "cancelled", "loadFailed", "createFailed", "removeFailed", "saveFailed", "classifierUnavailable",
    ]

    /// エラーの全種類（関連値のあるものは関連値も全部）＝32 行（タスク15.1 で classifierUnavailable を足した）。
    /// 期待は案の §2-7 から手で書いた expectedErrorKey
    static let errorRows: [SkyRuleRow<SkyAlbumError, SkyAlbumCopy.Key?>] = {
        var errors: [SkyAlbumError] = authorizations.map { .permissionInsufficient($0) }
        errors += [.albumMissing, .storageFull, .storeUnreadable, .historyUnavailable, .cancelled, .saveFailed, .classifierUnavailable]
        errors += failures.map { .addFailed($0) }
        errors += failures.map { .loadFailed($0) }
        errors += failures.map { .createFailed($0) }
        errors += failures.map { .removeFailed($0) }
        return errors.map { SkyRuleRow(label: errorLabel($0), input: $0, expected: expectedErrorKey($0)) }
    }()

    /// 破れの文に出すエラーの名前（種類が増えたら、ここが組めなくなる）
    private static func errorLabel(_ error: SkyAlbumError) -> String {
        switch error {
        case let .permissionInsufficient(status): "permissionInsufficient(\(status))"
        case .albumMissing: "albumMissing"
        case .storageFull: "storageFull"
        case .storeUnreadable: "storeUnreadable"
        case .historyUnavailable: "historyUnavailable"
        case let .addFailed(failure): "addFailed(\(failure))"
        case .cancelled: "cancelled"
        case let .loadFailed(failure): "loadFailed(\(failure))"
        case let .createFailed(failure): "createFailed(\(failure))"
        case let .removeFailed(failure): "removeFailed(\(failure))"
        case .saveFailed: "saveFailed"
        case .classifierUnavailable: "classifierUnavailable"
        }
    }

    /// 期待する写し先（案の §2-7 の表から手で書いた。nil は文を出さない）
    private static func expectedErrorKey(_ error: SkyAlbumError) -> SkyAlbumCopy.Key? {
        switch error {
        // 状態ごとに写さず全部同じ（状態ごとの区画は、係の状態 needsPermission から画面が出す）
        case .permissionInsufficient: .errorPermission
        case .albumMissing: .albumMissingTitle
        // 端末の記録の空き容量の不足。記録の消去を勧める errorStoreUnreadable にしない
        case .storageFull: .errorStorageFull
        case .storeUnreadable: .errorStoreUnreadable
        case .historyUnavailable: .errorTryAgain
        case .saveFailed: .errorTryAgain
        // 判定を組めなかった（タスク15.1）。もう一度を促す（2026-12-04 の利用者の決定）
        case .classifierUnavailable: .errorTryAgain
        // 利用者が止めたのは失敗でない
        case .cancelled: nil
        case let .addFailed(failure): expectedFailureKey(failure)
        case let .loadFailed(failure): expectedFailureKey(failure)
        // createFailed(.accessDenied) を許可の案内へ回すのは、タスク12.1 の申し送り
        case let .createFailed(failure): expectedFailureKey(failure)
        case let .removeFailed(failure): expectedFailureKey(failure)
        }
    }

    /// PhotoKit のエラーの種類ごとの期待（4 つの操作で同じ）
    private static func expectedFailureKey(_ failure: SkyPhotoKitFailure) -> SkyAlbumCopy.Key {
        switch failure {
        case .accessDenied: .errorPermission
        // 写真の側の空き容量の不足も、端末の記録と同じ文（どちらも同じ iPhone の空き容量）
        case .notEnoughSpace: .errorStorageFull
        case .userCancelled: .errorDeclined
        case .operationInterrupted: .errorTryAgain
        case .other: .errorTryAgain
        }
    }

    /// 写しの破れ。順は固定（表に例が無い種類を errorCaseNames の順 → 写し先が違う行を表の順）
    /// - Parameter rows: 写しの表（陽性対照は、行を抜いた表を渡す）
    static func errorProblems(
        _ render: SkyAlbumCopyRender,
        rows: [SkyRuleRow<SkyAlbumError, SkyAlbumCopy.Key?>] = SkyAlbumCopyTable.errorRows
    ) -> [String] {
        // 行の名前の「(」より前が種類の名前
        let covered = Set(rows.map { String($0.label.prefix { $0 != "(" }) })
        var problems = errorCaseNames.filter { !covered.contains($0) }.map { "\($0)：表に無い" }
        problems += SkyRuleTable.problems(rows, render.errorKey)
        return SkyRuleTable.holdProblems(labels: rows.map(\.label), problems: problems)
    }
}

// MARK: - 本物の確かめ

final class SkyAlbumCopyTests: XCTestCase {
    /// 文の 116 行が、行ごとの項目（禁止語なし・約束の語なし・区・空でない・写・ア・別・削・残・ラ・要・引）を守る
    /// （要件13.1〜13.5・要件13.7・要件10.15）
    func testTextsHoldTheirChecks() {
        XCTAssertEqual(SkyAlbumCopyTable.textProblems(.real), [])
    }

    /// 名前を含む 8 行と、数と名前を含む 2 行が、渡した名前を含み、既定の名前を直書きしていない
    func testAlbumNameTextsUseTheGivenName() {
        XCTAssertEqual(SkyAlbumCopyTable.nameProblems(.real), [])
    }

    /// 印の 2 行が、禁じる印（bookmark・folder・photo.stack、外す印は trash も）を使わず、実在する（要件13.3・要件13.5）
    func testSymbolsHoldTheirChecks() {
        XCTAssertEqual(SkyAlbumCopyTable.symbolProblems(.real), [])
    }

    /// 表が Key・AlbumNameKey・Symbol・Explanation・CountKey・CountAlbumKey の全種類を、ちょうど 1 回ずつ覆う
    /// （入れ忘れた文が確かめを素通りしないため）
    func testTablesCoverEveryKeyOnce() {
        XCTAssertEqual(SkyAlbumCopyTable.coverageProblems(), [])
    }

    /// 説明に要件3.4 の 5 項目が 1 行ずつあり、各行が目印の語を含む（要件3.4・要件13.6）
    func testExplanationHasFiveItems() {
        XCTAssertEqual(SkyAlbumCopyTable.explanationProblems(.real), [])
    }

    /// 数を含む 6 行が、渡した数を含み、大きい数を 3 桁ごとに「,」で区切る（要件13.8）
    func testCountTextsUseTheGivenNumber() {
        XCTAssertEqual(SkyAlbumCopyTable.numberProblems(.real), [])
    }

    /// 端末の記録の大きさの文が、決まりどおりの「約1.2 MB」の形になる（要件12.9）
    func testStorageSizeTexts() {
        XCTAssertEqual(SkyAlbumCopyTable.sizeProblems(.real), [])
    }

    /// 未処理の理由の 4 つが、それぞれの名前のキーへ写る（要件6.4）
    func testPendingReasonMapping() {
        XCTAssertEqual(SkyAlbumCopyTable.pendingProblems(.real), [])
    }

    /// エラーの 32 個が、案の §2-7 どおりの理由の文のキーへ写る（要件13.8。タスク15.1 で 31→32）
    func testErrorMapping() {
        XCTAssertEqual(Set(SkyAlbumCopyTable.authorizations).count, 5)
        XCTAssertEqual(Set(SkyAlbumCopyTable.failures).count, 5)
        XCTAssertEqual(SkyAlbumCopyTable.errorCaseNames.count, 12)
        XCTAssertEqual(SkyAlbumCopyTable.errorRows.count, 32)
        XCTAssertEqual(SkyAlbumCopyTable.errorProblems(.real), [])
    }
}
