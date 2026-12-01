//
//  SkyAlbumCopy.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの画面の文言（Kiro sky-photo-auto-album タスク13.2・要件13.1〜13.5）
//
//  - 本機能の画面は、文言をここからだけ読む（画面に日本語を直接書かない）。
//    単体テスト（SkyAlbumCopyTests）が、実際に出る文言を 1 か所で確かめられるようにするため
//  - 前例は SoratomoNotificationPrimerCopy。前例から変えたのは、キーから文を引く関数にしたこと
//    （CaseIterable のキー＋default の無い switch）。手書きの一覧だと入れ忘れても緑になり、
//    キーにしておけば、テストの表がキーの全種類を覆うかを確かめられるため
//  - アルバムの名前を含む文は、名前を引数（albumName:）で受ける。名前は SkyAlbumConfiguration の
//    albumTitle だけに置く（仮の名前・タスク17.10 で決める）。ここに名前を直書きしない
//  - 言葉の決まり（要件13.1〜13.5）
//    - 名前・説明・追加先の文には「写真アプリ」（または「「写真」アプリ」）と「アルバム」の両方を入れる（要件13.1）
//    - 「フォルダ」・お気に入り🔖の言葉（「あなたの空のアルバム」「あなただけのアルバム」）・🔖を使わない（要件13.2・13.3）。
//      まぎらわしい「空のアルバム」「だけのアルバム」「ブックマーク」も使わない
//    - 「お気に入り」は、別のものだと示す文（distinction）でだけ使う。distinction には「お気に入り」と
//      「ウィジェット」の両方を入れる（要件13.4）。「ウィジェット」は、ほかの文で使うことを禁じない（要件13.4 は区別を示すことだけを求める）
//    - 「アルバムから外す」の周りの文には「削除」「消」「ゴミ箱」を書かない。否定の形（削除されません）でも書かず、
//      「写真は写真ライブラリに残ります」で言い切る（要件13.5）
//  - 説明の 5 項目・許可の状態ごとの説明・件数・進み具合・結果・エラーの文は、タスク13.3 で足す
//  - import は Foundation だけ（SwiftUI を入れない。文言はただの文字列で、画面の部品に頼らない）
//

import Foundation

// MARK: - 文言

/// 空写真の自動アルバムの画面の文言と印
///
/// 使い方：`SkyAlbumCopy.text(.scanButton)`・
/// `SkyAlbumCopy.text(.featureSubtitle, albumName: name)`（name は呼び手が渡す。画面は、係が持つ写真アプリでの今の名前を渡す・要件8.13）・
/// `SkyAlbumCopy.symbol(.settingsSection)`
enum SkyAlbumCopy {
    // MARK: - キー（名前を含まない文）

    /// 名前を含まない文のキー
    enum Key: CaseIterable, Sendable {
        // MARK: 設定画面（タスク15.1・要件3.1）

        /// 設定画面の区画の題
        case settingsSectionTitle
        /// 本機能の名前（設定画面の行の題・説明の画面の題・本機能の画面の題で共用）
        case featureName

        // MARK: 説明の画面（タスク15.1。説明の 5 項目はタスク13.3）

        /// 本機能をオンにする操作
        case enableButton
        /// 「オンにする」の VoiceOver の補足
        case enableHint

        // MARK: 許可の画面（タスク15.2）

        /// 理由を読んで許可へ進む操作（要件4.2 の文言）
        case permissionContinueButton
        /// 設定アプリを開く操作
        case openSettingsButton

        // MARK: 本機能の画面（タスク15.3〜15.5）

        /// 初回スキャンを始める操作（要件5.1 の文言）
        case scanButton
        /// 新しい写真だけを判定する操作（要件5.14 の文言）
        case newPhotosButton
        /// すべての写真を判定し直す操作
        case rescanButton
        /// スキャンを中断する操作
        case pauseButton
        /// 中断したスキャンを再開する操作
        case resumeButton
        /// 候補の確認への入口と、候補の確認の画面の題
        case reviewTitle
        /// アルバムに入れた写真の一覧の題
        case addedListTitle
        /// アルバムに入れない写真（除外）の一覧の題
        case excludedListTitle
        /// 本機能をオフにする操作（オフにしても何も消さないので、削除の語を書かない）
        case disableButton
        /// この端末の判定の記録を消す操作（消すのは記録だけ。写真とアルバムは残る）
        case eraseRecordsButton
        /// 判定の記録を消す確認の、確定の操作
        case eraseConfirmButton
        /// 「写真」アプリでのアルバムの名前を示す欄の見出し（要件8.13）
        case albumNameLabel

        // MARK: 候補の確認（タスク15.6・タスク15.7。枚数つきの確定の文はタスク13.3）

        /// 「空」の候補の区画の題（要件7.1 の文言）
        case skySectionTitle
        /// 「保留」の候補の区画の題（要件7.1 の文言）
        case holdSectionTitle
        /// 「保留」の区画の補足
        case holdSectionNote
        /// 候補から 1 枚外す操作（アルバムに入れないだけ。写真は残る）
        case dropButton
        /// 「入れない」の VoiceOver の補足
        case dropHint
        /// 保留の写真をアルバムに入れる候補にする操作
        case adoptButton
        /// 選んだ「入れる」「入れない」を元に戻す操作
        case undoChoiceButton
        /// 確かめた写真を「写真」アプリのアルバムへ入れる操作
        case confirmAddButton

        // MARK: 同じ名前のアルバム（要件8.6）

        /// 同じ名前のアルバムがあるときの題
        case conflictTitle
        /// 今あるアルバムを使う操作
        case conflictUseButton
        /// 新しいアルバムを作る操作
        case conflictCreateButton

        // MARK: 追加済みと除外の一覧（タスク15.8）

        /// 追加済みの写真を 1 枚ずつアルバムから外す操作（要件9.1 の文言）
        case removeButton
        /// 「アルバムから外す」の確認の説明（要件13.5。削除の語を書かず、写真が残ることで言い切る）
        case removeConfirmMessage
        /// 「アルバムから外す」の確認の、確定の操作
        case removeConfirmAction
        /// 除外した写真を候補に戻す操作（要件9.12）
        case undoExcludeButton
        /// 専用アルバムが見つからないときの題（要件8.8）
        case albumMissingTitle
        /// 専用アルバムを作り直す操作（要件8.10）
        case recreateButton
    }

    // MARK: - キー（アルバムの名前を含む文）

    /// アルバムの名前を含む文のキー。名前は引数で受ける（ここに名前を直書きしない）
    enum AlbumNameKey: CaseIterable, Sendable {
        /// 設定画面の行の補足（タスク15.1・要件3.1）
        case featureSubtitle
        /// 専用アルバムが、お気に入り🔖やウィジェットの「アルバム」とは別のものだと示す文（要件13.4）
        case distinction
        /// オフにしても、アルバムと写真と記録が残ることの説明（要件3.7）
        case disableNote
        /// 判定の記録を消す確認の説明。消すのは記録だけで、アルバムと写真は残る（要件3.9）
        case eraseConfirmMessage
        /// 同じ名前のアルバムがあるときの説明（要件8.6）
        case conflictMessage
        /// 「アルバムから外す」の確認の題（要件13.5・要件9.5）
        case removeConfirmTitle
    }

    // MARK: - 印（SF Symbols）

    /// 本機能で使う印。お気に入り🔖の印（bookmark）・フォルダの印（folder）・
    /// ウィジェットの「アルバム」の印（photo.stack）は使わない。外す操作に trash の印も使わない
    enum Symbol: CaseIterable, Sendable {
        /// 設定画面の本機能の行の印
        case settingsSection
        /// 「アルバムから外す」の印
        case removeFromAlbum
    }

    // MARK: - 文を引く

    /// 名前を含まない文を返す
    /// - Parameter key: 文のキー
    /// - Returns: 画面に出す文
    static func text(_ key: Key) -> String {
        // default を書かない（キーが増えたら、ここが組めなくなる＝文を書き足す合図）
        switch key {
        // 設定画面
        case .settingsSectionTitle: "写真アプリのアルバム"
        case .featureName: "空の写真を写真アプリのアルバムへ"
        // 説明の画面
        case .enableButton: "オンにする"
        case .enableHint: "次に、写真の許可が要る理由を説明します"
        // 許可の画面
        case .permissionContinueButton: "続ける"
        case .openSettingsButton: "設定アプリを開く"
        // 本機能の画面
        case .scanButton: "写真をスキャン"
        case .newPhotosButton: "新しい写真を判定"
        case .rescanButton: "もう一度ぜんぶ判定する"
        case .pauseButton: "中断"
        case .resumeButton: "再開"
        case .reviewTitle: "アルバムに入れる写真を確かめる"
        case .addedListTitle: "アルバムに入れた写真"
        case .excludedListTitle: "アルバムに入れない写真"
        case .disableButton: "オフにする"
        case .eraseRecordsButton: "この端末の判定の記録を消す"
        case .eraseConfirmButton: "記録を消す"
        case .albumNameLabel: "「写真」アプリでのアルバムの名前"
        // 候補の確認
        case .skySectionTitle: "空"
        case .holdSectionTitle: "保留"
        case .holdSectionNote: "空かもしれない写真"
        case .dropButton: "入れない"
        case .dropHint: "この写真をアルバムに入れません。写真はそのまま残ります"
        case .adoptButton: "入れる"
        case .undoChoiceButton: "元に戻す"
        case .confirmAddButton: "「写真」アプリのアルバムに入れる"
        // 同じ名前のアルバム
        case .conflictTitle: "同じ名前のアルバムがあります"
        case .conflictUseButton: "今あるアルバムを使う"
        case .conflictCreateButton: "新しいアルバムを作る"
        // 追加済みと除外の一覧
        case .removeButton: "アルバムから外す"
        case .removeConfirmMessage: "アルバムから外れるだけで、写真は写真ライブラリに残ります。外した写真は、このアルバムに入れ直しません。"
        case .removeConfirmAction: "外す"
        case .undoExcludeButton: "候補に戻す"
        case .albumMissingTitle: "「写真」アプリのアルバムが見つかりません"
        case .recreateButton: "アルバムを作り直す"
        }
    }

    /// アルバムの名前を含む文を返す
    /// - Parameters:
    ///   - key: 文のキー
    ///   - albumName: アルバムの名前（呼び手が渡す。画面は、係が持つ写真アプリでの今の名前を渡す・要件8.13。
    ///     設定の albumTitle は作る前の決まった名前で、改名されると今の名前と違う。
    ///     アルバムがまだ無いときに渡す名前は、画面のタスク15.x で決める）
    /// - Returns: 画面に出す文
    static func text(_ key: AlbumNameKey, albumName: String) -> String {
        // default を書かない（上の text(_:) と同じ理由）
        switch key {
        case .featureSubtitle:
            "iPhoneの「写真」アプリに「\(albumName)」というアルバムを作り、選んだ空の写真を入れます"
        case .distinction:
            "「\(albumName)」は、iPhoneの「写真」アプリの中にできるアルバムです。そらもようの中の「お気に入り」や、ウィジェットの「アルバム」表示とは別のものです。"
        case .disableNote:
            "オフにしても、「写真」アプリのアルバム「\(albumName)」と写真は残ります。判定の記録も残ります。"
        case .eraseConfirmMessage:
            "判定の記録だけを消します。「写真」アプリのアルバム「\(albumName)」と写真は、そのまま残ります。"
        case .conflictMessage:
            "「写真」アプリに「\(albumName)」というアルバムが、すでにあります。そのアルバムを使うか、新しく作るかを選んでください。新しく作る場合、今あるアルバムには触れません。"
        case .removeConfirmTitle:
            "「写真」アプリのアルバム「\(albumName)」から外しますか？"
        }
    }

    /// 印の名前（SF Symbols の名前）を返す
    /// - Parameter symbol: 印のキー
    /// - Returns: `Image(systemName:)` に渡す名前
    static func symbol(_ symbol: Symbol) -> String {
        // default を書かない（上の text(_:) と同じ理由）
        switch symbol {
        case .settingsSection: "rectangle.stack"
        case .removeFromAlbum: "rectangle.stack.badge.minus"
        }
    }
}
