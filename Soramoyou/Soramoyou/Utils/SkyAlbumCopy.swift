//
//  SkyAlbumCopy.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの画面の文言（Kiro sky-photo-auto-album タスク13.2・タスク13.3・要件13.1〜13.8・要件10.15）
//
//  - 本機能の画面は、文言をここからだけ読む（画面に日本語を直接書かない）。
//    単体テスト（SkyAlbumCopyTests）が、実際に出る文言を 1 か所で確かめられるようにするため
//  - 前例は SoratomoNotificationPrimerCopy。前例から変えたのは、キーから文を引く関数にしたこと
//    （CaseIterable のキー＋default の無い switch）。手書きの一覧だと入れ忘れても緑になり、
//    キーにしておけば、テストの表がキーの全種類を覆うかを確かめられるため
//  - アルバムの名前を含む文は、名前を引数（albumName:）で受ける。名前は SkyAlbumConfiguration の
//    albumTitle だけに置く（名前はタスク17.10 で「そらもよう｜空」に決まった）。ここに名前を直書きしない
//  - 言葉の決まり（要件13.1〜13.5）
//    - 名前・説明・追加先の文には「写真アプリ」（または「「写真」アプリ」）と「アルバム」の両方を入れる（要件13.1）
//    - 「フォルダ」・お気に入り🔖の言葉（「あなたの空のアルバム」「あなただけのアルバム」）・🔖を使わない（要件13.2・13.3）。
//      まぎらわしい「空のアルバム」「だけのアルバム」「ブックマーク」も使わない
//    - 「お気に入り」は、別のものだと示す文（distinction）でだけ使う。distinction には「お気に入り」と
//      「ウィジェット」の両方を入れる（要件13.4）。「ウィジェット」は、ほかの文で使うことを禁じない（要件13.4 は区別を示すことだけを求める）
//    - 「アルバムから外す」の周りの文には「削除」「消」「ゴミ箱」を書かない。否定の形（削除されません）でも書かず、
//      「写真は写真ライブラリに残ります」で言い切る（要件13.5）
//  - タスク13.3 で足したもの（2026-12-01 に利用者が 56 の文を承認）
//    - Key に 43（許可の状態ごとの説明・スキャンの進み具合と件数・失敗したとき・エラーの理由）、
//      AlbumNameKey に 1（専用アルバムを作れたが、端末の記録に書けなかったとき）
//    - Explanation：説明の画面に並べる 6 つ（要件3.4 の 5 項目＋要件10.15 の時機の文）。画面（タスク15.1）は allCases を
//      この順に回し、タスク13.2 の区別の文（AlbumNameKey.distinction・要件13.4）を別に並べる
//    - CountKey（数を 1 つ含む文）・CountAlbumKey（数とアルバムの名前を含む文）。数は 3 桁ごとに「,」を入れた
//      決まった書き方にする（「1,234枚」。端末の言語に左右されない）。数を 2 つ含む文は作らず、見出しの行と
//      「{数}枚」の行に分ける（2026-12-01 の利用者の決定）
//    - storageSizeText(bytes:)：端末の記録の大きさ（要件12.9）。「約1.2 MB」の形を、整数の計算だけで作る
//    - pendingReasonKey・errorKey：未処理の理由とエラーから、出す文のキーへの写し（どちらも default の無い switch）
//    - ほかのキーの文を差し込む文（「続ける」を押すと…など）は、ここで text(Key.x) を引いて差し込む
//      （ボタンの文を変えても、案内の文が古いボタンの名前のまま残らないようにするため）
//  - 約束しない（要件13.7・要件10.15）：精度の語（必ず・確実・正確・100%・完璧）と時機の語（撮ってすぐ・撮影の直後・
//    すぐに追加・バックグラウンド・閉じていても）を、どの文にも書かない。時機の文は「いつ判定するか」だけを肯定で書く
//  - 「削除」を書くのは Explanation.explainNoChange の 1 行だけ。要件13.6 が、説明に「アプリは写真を一切削除しない」と
//    書くことを求めるため（外す周りの文ではないので、要件13.5 の決まりに当たらない）
//  - タスク17.1 で足したもの（2026-12-10）：Key に 3（オンボーディングの 1 枚の本文・What's New の 1 枚の題と本文）。
//    読むのは本機能の画面の外（OnboardingView・WhatsNewContent）だが、同じ言葉の決まりとテストに乗せるため、
//    ここに置いた（置き場は 2026-12-10 に利用者が決めた）
//  - import は Foundation だけ（SwiftUI を入れない。文言はただの文字列で、画面の部品に頼らない）
//

import Foundation

// MARK: - 文言

/// 空写真の自動アルバムの画面の文言と印
///
/// 使い方：`SkyAlbumCopy.text(.scanButton)`・
/// `SkyAlbumCopy.text(.featureSubtitle, albumName: name)`（name は呼び手が渡す。画面は、係が持つ写真アプリでの今の名前を渡す・要件8.13）・
/// `SkyAlbumCopy.symbol(.settingsSection)`・
/// `SkyAlbumCopy.Explanation.allCases.map { SkyAlbumCopy.text($0) }`・`SkyAlbumCopy.text(.photoCount, count: n)`・
/// `SkyAlbumCopy.text(.addedSummary, count: n, albumName: name)`・`SkyAlbumCopy.storageSizeText(bytes: b)`・
/// `SkyAlbumCopy.errorKey(error).map { SkyAlbumCopy.text($0) }`
enum SkyAlbumCopy {
    // MARK: - キー（名前を含まない文）

    /// 名前を含まない文のキー
    enum Key: CaseIterable, Sendable {
        // MARK: 設定画面（タスク15.1・要件3.1）

        /// 設定画面の区画の題
        case settingsSectionTitle
        /// 本機能の名前（設定画面の行の題・説明の画面の題・本機能の画面の題で共用）
        case featureName

        // MARK: 説明の画面（タスク15.1。説明の 5 項目と時機の文は Explanation・タスク13.3）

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

        // MARK: 自動追加（タスク21.4。2026-12-26 に利用者が承認した文。アルバムの名前を含む説明は AlbumNameKey.autoAddNote）

        /// 自動追加のスイッチの題（要件11.1）
        case autoAddToggleTitle
        /// 自動では入れない写真の扱い（要件11.6・11.7。「新しい写真を判定」と「もう一度ぜんぶ判定する」の文を差し込む）
        case autoAddExceptionNote
        /// 自動追加をオフにしたときの説明（要件11.10。入れた写真は外さないので、削除の語を書かない）
        case autoAddOffNote
        /// 自動で入れた写真の件数の見出し（要件11.8。値は CountKey.photoCount で並べる）
        case autoAddedCountLabel
        /// 追加済みの一覧の、自動で入れた写真の見出し（要件11.9）
        case autoAddedSectionTitle
        /// 追加済みの一覧の、確かめて入れた写真の見出し（要件11.9）
        case confirmedSectionTitle

        // MARK: 候補の確認（タスク15.6・タスク15.7。枚数つきの確定の文は CountAlbumKey・タスク13.3）

        /// 「空」の候補の区画の題（要件7.1 の文言）
        case skySectionTitle
        /// 「保留」の候補の区画の題（要件7.1 の文言）
        case holdSectionTitle
        /// 「保留」の区画の補足
        case holdSectionNote
        /// VoiceOver で読む、「空」の区画の写真の呼び名（photoLabel の頭。2026-12-27 に利用者が承認した言い方）
        case skyPhotoName
        /// VoiceOver で読む、「保留」の区画の写真の呼び名（同上）
        case holdPhotoName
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

        // MARK: 許可の状態ごとの説明（タスク15.2・タスク13.3・要件4.1〜4.12）

        /// 許可の理由の画面の題（要件4.1。本文は Explanation.explainFullAccess を使う）
        case permissionRationaleTitle
        /// 「続ける」を押すと OS の許可の画面が出ることの案内（要件4.1・要件4.2。「続ける」の文を差し込む）
        case permissionNextHint
        /// 許可しなくても、そらもようのほかの機能は使えることの案内（要件4.15）
        case permissionOptionalNote
        /// 限定・拒否・制限で、本機能を使えないときの題（要件4.6・要件4.9・要件4.10）
        case unavailableTitle
        /// 限定アクセスで使えない理由（要件4.6。限定アクセスでは専用アルバムを作ることも開くこともできない）
        case limitedReason
        /// 許可が拒否されていて使えない理由（要件4.9）
        case deniedReason
        /// 端末の設定で制限されていて使えない理由（要件4.10。この状態では設定アプリの操作を出さず、許可も求めない）
        case restrictedReason
        /// 設定アプリで許可を変える方法（要件4.7・要件4.9。「設定アプリを開く」と、選択肢の 2 つの名前を差し込む）
        case settingsHowTo
        /// 設定アプリの選択肢の名前（今の iOS の表示。リポの実機の記録は iOS 27 で「フルアクセス」。要件4.7 の文と一致）
        case fullAccessOptionName
        /// 設定アプリの選択肢の名前（iOS 16 の表示。要件4.7 の文と一致）。選択肢の名前に括弧を重ねないよう、キーを分けた
        case fullAccessOptionLegacyName

        // MARK: スキャンの進み具合・件数・止まったとき（タスク15.3〜15.5・タスク13.3）

        /// 初回スキャンの前の案内（要件5.2・要件5.13・要件10.14。「写真をスキャン」の文を差し込む）
        case initialScanHint
        /// スキャン中の題（要件5.4）
        case scanningTitle
        /// スキャン中に画面を離れても続き、アプリを閉じると止まることの案内（要件5.11・D11・要件10.15）
        case scanningNote
        /// スキャン中に、ほかのアプリへ移ってもしばらく続くことの案内（続ける許可がある間だけ・要件17.15・17.16・タスク23.6）
        case scanningNoteContinuing
        /// 続ける許可で OS が出す進み具合の表示の題（OS の「…は15%完了しました」の文に入る・要件17.14）
        case continuingTitle
        /// 続ける許可で OS が出す進み具合の表示の副題（要件17.14）
        case continuingSubtitle
        /// 対象の総数の見出し（要件5.4。値は CountKey.photoCount で並べる）
        case progressTotalLabel
        /// 判定した数の見出し（要件5.4）
        case progressJudgedLabel
        /// 「非該当」の見出し（要件5.4。画面では「空ではない」と言い換える＝2026-12-01 の利用者の決定）
        case nonSkyLabel
        /// 「未処理」の見出し（要件5.4・要件6.4。画面では「判定できなかった」と言い換える＝nonSkyLabel と同じ決定）
        case pendingLabel
        /// 未処理の写真は、次の判定でもう一度試すことの案内（要件6.5）
        case pendingNote
        /// 未処理の理由の名前：iCloud にだけある（要件6.4・SkyPendingReason.iCloudOnly）
        case pendingICloudOnly
        /// 未処理の理由の名前：読み込めなかった（要件6.4・SkyPendingReason.loadFailed。
        /// 判定器が投げた写真もこの理由になるので、取り出しの失敗と両方を覆う言葉にした）
        case pendingLoadFailed
        /// 未処理の理由の名前：許可が変わった（要件6.4・SkyPendingReason.permissionChanged）
        case pendingPermissionChanged
        /// 未処理の理由の名前：途中で止まった（要件6.4・SkyPendingReason.interrupted）
        case pendingInterrupted
        /// iCloud にだけある写真は、ダウンロードせずに後回しにすることの案内（要件6.1）
        case iCloudOnlyNote
        /// 利用者が中断したときの題（要件5.6）
        case pausedTitle
        /// 「再開」で続きから判定することの案内（要件5.8。「再開」の文を差し込む）
        case resumeHint
        /// 温度が高くて一時止めたことと、その理由（要件12.4）
        case pausedThermalMessage
        /// スキャンが止まったときの題（要件4.12・要件12.3・要件12.7。理由の文は errorKey で引いて添える）
        case scanStoppedTitle
        /// 低電力モードの間、初回スキャンと再スキャンを始める前に出す知らせ（要件12.5）
        case lowPowerNotice
        /// スキャンが終わったときの題（要件5.12）
        case scanFinishedTitle
        /// 終わった後、アルバムに入れる前に確かめるよう促す文（要件5.12・要件13.7）
        case checkBeforeAddingNote
        /// 判定の版が上がったとき、再スキャンできることの知らせ（要件10.6〜10.8。「もう一度ぜんぶ判定する」の文を差し込む）
        case rescanAvailableMessage
        /// 端末の記録の大きさの見出し（要件12.9。値は storageSizeText(bytes:)）
        case storageUsageLabel

        // MARK: 失敗したとき（タスク15.5・タスク15.7・タスク15.8・タスク14.4・タスク13.3）

        /// 記録が読めない・書けない画面で、記録を読み直す操作（2026-12-27 に利用者が選んだ）
        case retryButton
        /// 追加に失敗した後のやり直しの操作（要件8.18）
        case retryAddButton
        /// 専用アルバムを作れなかったときの題（要件8.1・要件8.18）
        case createFailedTitle
        /// アルバムから外せなかったときの題（要件9.2。外す周りの文なので、削除の語を書かない）
        case removeFailedTitle
        /// 除外を候補に戻せなかったときの題（要件9.12）
        case restoreFailedTitle
        /// 判定の記録を消せなかったときの題（要件3.9）
        case eraseFailedTitle
        /// 専用アルバムが見つからないときの説明（要件8.8・要件8.22。題は albumMissingTitle）
        case albumMissingMessage

        // MARK: エラーの理由（errorKey で引く・タスク13.3・要件13.8）

        /// 許可が変わって止めた（要件4.12。permissionInsufficient と、PhotoKit に断られた accessDenied）
        case errorPermission
        /// iPhone の空き容量が足りない（要件12.7。端末の記録の storageFull と、写真の側の notEnoughSpace の両方。
        /// 記録の消去は勧めない＝design.md の記録の節の「空き容量の不足を storeUnreadable と言わない」）
        case errorStorageFull
        /// 端末の記録を読めない（storeUnreadable。記録の消去を案内し、アルバムと写真が残ることで言い切る）
        case errorStoreUnreadable
        /// OS の確認の表示で取りやめた（要件8.19。自動ではやり直さない）
        case errorDeclined
        /// そのほかの失敗（もう一度試してもらう）
        case errorTryAgain

        // MARK: 新機能の案内（タスク17.1。本機能の画面の外＝OnboardingView・WhatsNewContent から読む）

        /// オンボーディングの 1 枚の本文（2026-12-05 に利用者が承認した案）。
        /// 題は settingsSectionTitle、印は Symbol.settingsSection をそのまま使う（設定の区画と同じ言葉と印にするため）
        case onboardingDescription
        /// What's New の 1 枚の題（2026-12-10 に利用者が承認した案）。写真アプリの言葉は本文が持つ
        case whatsNewTitle
        /// What's New の 1 枚の本文（2026-12-10 に利用者が承認した案。3 行目は、自動で入れることも書く文に
        /// 2026-12-27 に利用者が変えた。1 行では iPhone の幅に入らないので「、」の後で改行する）
        case whatsNewDescription
        /// What's New の 1 枚の題：アプリを離れても判定がしばらく続く（タスク24・2026-12-31 に利用者が承認した文）
        case whatsNewContinuingTitle
        /// What's New の 1 枚の本文：同上。iOS 25 以下の人にも同じ 1 枚が出るので、使える版を本文に入れた
        case whatsNewContinuingDescription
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
        /// 専用アルバムを作れたが、端末の記録に書けなかったとき（タスク12.1 の申し送り・タスク13.3）。
        /// 次の準備は「同じ名前のアルバムがある」になるので、「今あるアルバムを使う」を選ぶよう案内する。
        /// エラーの種類だけでは「作った後か」を見分けられない（記録を開くときの空き容量の不足も storageFull になる）ので、
        /// 出す条件はタスク14.5・タスク15.7 で決める
        case createdButNotRecorded
        /// 自動追加の説明（タスク21.4・要件11.3・13.7）。確かめる前に入ることと、判定は間違えることと、後から外せることを言う。
        /// 判定する時機は「開いたときに判定した写真のうち」と範囲だけを言う（要件10.15）
        case autoAddNote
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

    // MARK: - 説明（タスク13.3・要件3.4・要件13.6・要件13.7・要件10.15）

    /// 説明の画面に、この順で全部並べる文。画面（タスク15.1）は allCases を回す
    ///
    /// - 要件3.4 の 5 項目を 1 項目 1 行で書き、最後に要件10.15 の時機の文を置く
    /// - Key に入れず別の列挙にしたのは、画面が allCases を回せば「説明に 5 項目がそろう」をテストで言い切れるから
    ///   （Key に入れて画面用の並びを手で書くと、入れ忘れても緑になる）
    /// - 説明の画面には、これに加えてタスク13.2 の区別の文（AlbumNameKey.distinction・要件13.4）を並べる
    enum Explanation: CaseIterable, Sendable {
        /// 5 項目の 1：写真を端末の中だけで判定し、外へ送らない
        case explainOnDevice
        /// 5 項目の 2：「写真」アプリに専用アルバムを 1 つ作る（作るのは初めて追加を確定したとき・要件8.1）
        case explainOneAlbum
        /// 5 項目の 3：写真をコピー・変更・削除しない（要件13.6「一切削除しない」もここに書く。削除の語を書く唯一の行）
        case explainNoChange
        /// 5 項目の 4：全写真の許可が要ることと、その理由（許可の理由の画面・要件4.1 の本文にも使う）
        case explainFullAccess
        /// 5 項目の 5：判定は間違えることもある（要件13.7）
        case explainMayBeWrong
        /// 時機の文（要件10.15）。禁じた時機の語を否定の形でも書かず、いつ判定するかだけを肯定で言い切る
        case explainTiming
    }

    // MARK: - 数を含む文（タスク13.3・要件13.8）

    /// 数を 1 つ含む文のキー。数は引数で受ける（数を直書きしない）
    enum CountKey: CaseIterable, Sendable {
        /// 「{数}枚」。見出しの行（空・保留・空ではない・判定できなかった・対象の写真 など）の隣に並べる値
        /// （要件5.4・要件5.12・要件6.4・要件7.1・要件4.5）
        case photoCount
        /// まだ確かめていない候補の件数（要件10.4）
        case awaitingReviewCount
        /// アルバムに入れられなかった写真の件数（要件8.18。下に errorKey の文を添える）
        case addFailedCount
        /// 「{数}枚目」。VoiceOver で、区画の何枚目の写真かを読む（photoLabel の中・2026-12-27 に利用者が承認した言い方）
        case photoNumber
    }

    /// 数とアルバムの名前を含む文のキー。数と名前は引数で受ける（どちらも直書きしない）
    enum CountAlbumKey: CaseIterable, Sendable {
        /// 追加を確定する前に、入れる枚数と追加先を示す文（要件7.7）
        case confirmAddSummary
        /// 追加が終わった後に、入れた枚数と、写真アプリでの見つけ方（アルバムの名前）を示す文（要件8.20）
        case addedSummary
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
        // 自動追加（タスク21.4）
        case .autoAddToggleTitle: "空の写真を自動でアルバムに入れる"
        case .autoAddExceptionNote:
            "「\(text(Key.newPhotosButton))」や「\(text(Key.rescanButton))」で見つけた写真と、自動で入れられなかった写真は、確かめる候補に出します。アルバムがまだ無いときも、自動では入れません。"
        case .autoAddOffNote: "オフにすると、自動で入れるのをやめます。もう入れた写真は、アルバムに残ります。"
        case .autoAddedCountLabel: "自動でアルバムに入れた写真"
        case .autoAddedSectionTitle: "自動で入れた写真"
        case .confirmedSectionTitle: "確かめて入れた写真"
        // 候補の確認
        case .skySectionTitle: "空"
        case .holdSectionTitle: "保留"
        // 空の面積の線を 0.50 にした（規則の版 3）ので、保留には「空が画面の半分より狭い写真」が多く入る。
        // その写真が保留にいる理由が分かるように、2 種類（空が狭い・空か自信がない）を両方言う（2026-12-18 の利用者の決定）
        case .holdSectionNote: "空が少しだけの写真や、空かもしれない写真"
        case .skyPhotoName: "空の写真"
        case .holdPhotoName: "保留の写真"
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
        // 許可の状態ごとの説明（ボタンや選択肢の名前は、ここで引いて差し込む。Key と型を書いて、別の text を引かないようにする）
        case .permissionRationaleTitle: "すべての写真へのアクセスの許可が要ります"
        case .permissionNextHint: "「\(text(Key.permissionContinueButton))」を押すと、iPhoneの許可の画面が出ます。"
        case .permissionOptionalNote: "許可しなくても、そらもようのほかの機能は、これまでどおり使えます。"
        case .unavailableTitle: "今は、この機能を使えません"
        case .limitedReason: "一部の写真だけへのアクセスでは、「写真」アプリのアルバムを作ったり開いたりできないため、この機能を使えません。"
        case .deniedReason: "写真へのアクセスが許可されていないため、この機能を使えません。"
        case .restrictedReason: "このiPhoneの設定で、写真へのアクセスが制限されているため、この機能を使えません。"
        case .settingsHowTo:
            "使うには、「\(text(Key.openSettingsButton))」を押して、「写真」で「\(text(Key.fullAccessOptionName))」（iOS 16では「\(text(Key.fullAccessOptionLegacyName))」）を選んでください。"
        case .fullAccessOptionName: "フルアクセス"
        case .fullAccessOptionLegacyName: "すべての写真"
        // スキャンの進み具合・件数・止まったとき
        case .initialScanHint: "「\(text(Key.scanButton))」を押すと、写真ライブラリの写真を、新しいものから順に判定します。"
        case .scanningTitle: "写真を判定しています"
        // 「ほかの画面」を、ほかのアプリのことと読んで止まってしまう人がいたので、どこまで続くかを書き分けた（2026-12-28 に利用者が選んだ）
        case .scanningNote: "そらもようの中なら、ほかの画面へ移っても続きます。ほかのアプリやホーム画面に移ると止まります。"
        // 続ける許可の 3 つは、2026-12-31 に利用者が承認した文（最後まで続くとは約束しない）
        case .scanningNoteContinuing: "ほかのアプリに移っても、しばらく続きます。途中で止まったら、続きから再開できます。"
        case .continuingTitle: "空の写真の判定"
        case .continuingSubtitle: "そらもよう"
        case .progressTotalLabel: "対象の写真"
        case .progressJudgedLabel: "判定した写真"
        case .nonSkyLabel: "空ではない"
        case .pendingLabel: "判定できなかった"
        case .pendingNote: "判定できなかった写真は、次に判定するときに、もう一度試します。"
        case .pendingICloudOnly: "iCloudにだけある写真"
        case .pendingLoadFailed: "読み込めなかった写真"
        case .pendingPermissionChanged: "許可が変わって判定できなかった写真"
        case .pendingInterrupted: "判定の途中で止まった写真"
        case .iCloudOnlyNote: "iCloudにだけある写真は、通信量を使わないよう、ダウンロードせずに後回しにします。"
        case .pausedTitle: "中断しました"
        // 再開すると件数が 0 から始まり、最初からに見えるので、数え直すことを足した（2026-12-28 に利用者が選んだ）
        case .resumeHint: "「\(text(Key.resumeButton))」を押すと、続きから判定します。枚数は、残りの写真で数え直します。"
        case .pausedThermalMessage: "iPhoneが熱くなっているため、判定を一時止めています。温度が下がったら、続きから判定します。"
        case .scanStoppedTitle: "判定を止めました"
        case .lowPowerNotice: "低電力モードがオンです。判定を始めると、電池の減りが早くなることがあります。"
        case .scanFinishedTitle: "判定が終わりました"
        case .checkBeforeAddingNote: "判定は間違えることがあります。アルバムに入れる前に、写真を確かめてください。"
        // 判定し直しの途中でアプリを閉じると「再開」が出せず（最後の回は記録に残らない）、この知らせがまた出る。押すと続きからなので、
        // 最初からに見えないよう、続きから判定することを 1 文足した（2026-12-18 の画面の直し⑦・利用者が「文だけ直す」を選んだ）
        case .rescanAvailableMessage:
            "判定のしかたが新しくなりました。「\(text(Key.rescanButton))」を押すと、前に判定した写真も判定し直します。途中で止まっていたときは、もう判定し直した写真を飛ばして、続きから判定します。アルバムに入れた写真と、入れないことにした写真は、そのままです。"
        case .storageUsageLabel: "この端末の判定の記録の大きさ"
        // 失敗したとき
        case .retryButton: "もう一度"
        case .retryAddButton: "もう一度アルバムに入れる"
        case .createFailedTitle: "「写真」アプリにアルバムを作れませんでした"
        case .removeFailedTitle: "アルバムから外せませんでした"
        case .restoreFailedTitle: "候補に戻せませんでした"
        case .eraseFailedTitle: "記録を消せませんでした"
        case .albumMissingMessage: "アルバムを作り直すと、前に入れた写真のうち、写真ライブラリに残っているものを、もう一度確かめてから入れられます。"
        // エラーの理由
        case .errorPermission: "写真へのアクセスの許可が変わったため、止めました。続けるには、すべての写真へのアクセスの許可が要ります。"
        case .errorStorageFull: "iPhoneの空き容量が足りません。空きができてから、もう一度お試しください。"
        case .errorStoreUnreadable: "この端末の判定の記録を読めませんでした。記録を消すと、最初から判定し直せます。「写真」アプリのアルバムと写真は残ります。"
        case .errorDeclined: "確認の表示で取りやめたため、そのままにしています。"
        case .errorTryAgain: "うまくいきませんでした。もう一度お試しください。"
        // 新機能の案内（改行の位置も承認した案のとおり。言葉の途中で折れないよう、意味の切れ目で改行する）。
        // 入口をプロフィールにも置いたので、最後の行を「プロフィールの設定から」→「プロフィールから」にした
        // （2026-12-18 の画面の直し④・利用者が選んだ。設定の入口も残っている）
        case .onboardingDescription: "iPhoneの空の写真を見つけて\n写真アプリのアルバムに入れます\nプロフィールから始めよう"
        case .whatsNewTitle: "空の写真を\nアルバムにまとめる"
        case .whatsNewDescription:
            "空の写真をこのiPhoneの中で探し\n「写真」アプリのアルバムに入れます\n確かめてから入れるか、\n自動で入れるか選べます\nプロフィールから"
        case .whatsNewContinuingTitle: "アプリを離れても\nしばらく判定します"
        case .whatsNewContinuingDescription:
            "写真アプリのアルバムに入れる\n空の写真を探している間、\nほかのアプリへ移っても、\nしばらく続きます（iOS 26以上）\n止まったら、続きから再開できます"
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
        case .createdButNotRecorded:
            "「写真」アプリにアルバム「\(albumName)」を作りましたが、この端末の記録に残せませんでした。次に入れるとき「\(text(Key.conflictTitle))」と出たら、「\(text(Key.conflictUseButton))」を選んでください。"
        case .autoAddNote:
            "オンにした後、そらもようを開いたときに自動で判定した写真のうち、空が大きく写っていると判定したものを、確かめる前に「写真」アプリのアルバム「\(albumName)」に入れます。判定は間違えることがあります。入れた写真は、あとからアルバムから外せます。"
        }
    }

    /// 説明の文を返す（タスク13.3・要件3.4・要件13.6・要件13.7・要件10.15）
    /// - Parameter item: 説明のキー
    /// - Returns: 画面に出す文
    static func text(_ item: Explanation) -> String {
        // default を書かない（上の text(_:) と同じ理由）
        switch item {
        case .explainOnDevice:
            "写真が空かどうかは、このiPhoneの中だけで判定します。この機能が、写真をインターネットへ送ることはありません。"
        case .explainOneAlbum:
            "はじめてアルバムに入れるときに、iPhoneの「写真」アプリにアルバムを1つ作ります。"
        case .explainNoChange:
            "写真をコピーしたり、変更したりはしません。アルバムに入れるのは、写真ライブラリにある写真そのものです。そらもようが写真を削除することは、一切ありません。"
        case .explainFullAccess:
            "空の写真を探すため、すべての写真へのアクセスの許可が要ります。一部の写真だけの許可では、「写真」アプリのアルバムを作ったり開いたりできないためです。"
        case .explainMayBeWrong:
            "判定は間違えることがあります。空の写真を見落としたり、空ではない写真を空と判定したりすることもあるので、アルバムに入れる前に確かめられます。"
        case .explainTiming:
            // 起動と復帰でも判定するようになった（タスク20.1）ので書き直した（2026-12-26 に利用者が承認した文）。
            // 高温や低電力では判定しないので、「こともあります」と言う
            "写真の判定は、この機能の画面から始めたときに行います。はじめの判定が終わった後は、そらもようを開いたときに、新しい写真を自動で判定することもあります。空か保留と判定された写真は、確かめる候補に出します。"
        }
    }

    /// 数を 1 つ含む文を返す（タスク13.3・要件13.8）
    /// - Parameters:
    ///   - key: 文のキー
    ///   - count: 文に入れる数（3 桁ごとに「,」を入れて書く）
    /// - Returns: 画面に出す文
    static func text(_ key: CountKey, count: Int) -> String {
        let number = countText(count)
        // default を書かない（上の text(_:) と同じ理由）
        return switch key {
        case .photoCount: "\(number)枚"
        case .awaitingReviewCount: "まだ確かめていない写真が\(number)枚あります"
        case .addFailedCount: "\(number)枚の写真を、アルバムに入れられませんでした。"
        case .photoNumber: "\(number)枚目"
        }
    }

    /// VoiceOver で読む、写真 1 枚のボタンの文を返す。例：「空の写真、3枚目、入れない」
    ///
    /// 縮小画像は読み上げから隠していて、ボタンの文だけではどの写真か分からないため、区画の名前と何枚目かを頭に付ける
    /// （2026-12-27 に利用者が選んだ。画面に見える文は変えない）
    /// - Parameters:
    ///   - group: 区画の呼び名のキー
    ///   - number: 区画の中で何枚目か（1 から）
    ///   - action: ボタンの文（画面に出しているもの）
    /// - Returns: 読み上げの文
    static func photoLabel(group: Key, number: Int, action: String) -> String {
        [text(group), text(CountKey.photoNumber, count: number), action].joined(separator: "、")
    }

    /// 数とアルバムの名前を含む文を返す（タスク13.3・要件7.7・要件8.20）
    /// - Parameters:
    ///   - key: 文のキー
    ///   - count: 文に入れる数（3 桁ごとに「,」を入れて書く）
    ///   - albumName: アルバムの名前（text(_:albumName:) と同じく呼び手が渡す。画面は、係が持つ写真アプリでの今の名前を渡す・
    ///     要件8.13。アルバムがまだ無いときに渡す名前は、画面のタスク15.x で決める）
    /// - Returns: 画面に出す文
    static func text(_ key: CountAlbumKey, count: Int, albumName: String) -> String {
        let number = countText(count)
        // default を書かない（上の text(_:) と同じ理由）
        return switch key {
        case .confirmAddSummary:
            "\(number)枚の写真を、「写真」アプリのアルバム「\(albumName)」に入れます。"
        case .addedSummary:
            "\(number)枚の写真を、「写真」アプリのアルバム「\(albumName)」に入れました。「写真」アプリで、この名前のアルバムを開くと見られます。"
        }
    }

    /// 端末の記録の大きさの文を返す（タスク13.3・要件12.9）。例：「約1.2 MB」
    ///
    /// 決まり（端末の言語に左右されず、期待の文を 1 字まで決められるよう、整数の計算だけで作る。
    /// ByteCountFormatter や formatted() は端末の言語で数字と単位の書き方が変わるので使わない）
    /// - 1000 で 1 段上がる十進の数え方（KB・MB・GB・TB。設定アプリの「iPhoneストレージ」と同じ数え方）
    /// - 小数 1 桁。丸めは四捨五入（ちょうど半分は上げる）を 1 回だけ（丸めを 2 回重ねると、ずれることがあるため）
    /// - いちばん小さい単位は KB。丸めた値が 1000.0 以上になる単位は使わず、1 つ上の単位にする（TB が上限）
    /// - 0 と負の数は「約0.0 KB」（負の大きさは無いので 0 とみなす）
    /// - 数字と単位の間は半角の空白 1 つ
    /// - Parameter bytes: 大きさ（バイト。SkyAlbumRecordStoring.storageBytes() の値）
    /// - Returns: 画面に出す文
    static func storageSizeText(bytes: Int64) -> String {
        let units = ["KB", "MB", "GB", "TB"]
        let value = max(bytes, 0)
        var index = 0
        // 0.1 KB（= 100 バイト）単位の数。単位を 1 つ上げるたびに 1000 倍の大きさで割り直す
        var divisor: Int64 = 100
        var tenths = roundedDivision(value, by: divisor)
        while tenths >= 10000, index < units.count - 1 {
            index += 1
            divisor *= 1000
            tenths = roundedDivision(value, by: divisor)
        }
        return "約\(tenths / 10).\(tenths % 10) \(units[index])"
    }

    /// 未処理の理由の名前のキーを返す（タスク13.3・要件6.4）
    /// - Parameter reason: 未処理の理由
    /// - Returns: 名前のキー（文は text(_:) で引く）
    static func pendingReasonKey(_ reason: SkyPendingReason) -> Key {
        // default を書かない（理由が増えたら、ここが組めなくなる＝名前を書き足す合図）
        switch reason {
        case .iCloudOnly: .pendingICloudOnly
        case .loadFailed: .pendingLoadFailed
        case .permissionChanged: .pendingPermissionChanged
        case .interrupted: .pendingInterrupted
        }
    }

    /// エラーの理由の文のキーを返す（タスク13.3・要件13.8）
    ///
    /// - 失敗した操作の題（addFailedCount・createFailedTitle・removeFailedTitle・scanStoppedTitle など）は画面が選び、
    ///   その下にこの文を添える
    /// - permissionInsufficient は状態（限定・拒否・制限）ごとに写さず、全部 errorPermission にする
    ///   （状態ごとの区画は、係の状態 needsPermission から画面が出す。2026-12-01 の Claude の決定）
    /// - storageFull（端末の記録）と notEnoughSpace（写真の側）は、どちらも errorStorageFull。記録の消去を勧めない
    /// - accessDenied は許可の案内へ回す（createFailed(.accessDenied) はタスク12.1 の申し送り）
    /// - Parameter error: 本機能のエラー
    /// - Returns: 文のキー。cancelled（利用者が止めた）は失敗でないので nil（文を出さない）
    static func errorKey(_ error: SkyAlbumError) -> Key? {
        // default を書かない（エラーの種類が増えたら、ここが組めなくなる＝写し先を決める合図）
        switch error {
        case .permissionInsufficient: .errorPermission
        case .albumMissing: .albumMissingTitle
        case .storageFull: .errorStorageFull
        case .storeUnreadable: .errorStoreUnreadable
        // 段階1 でも、アルバムへ書き込む門で印が読めないときに返る（design.md の書き込みの決め事 ⑥）
        case .historyUnavailable: .errorTryAgain
        case .saveFailed: .errorTryAgain
        // 判定を組めなかった（タスク15.1）。次に押したら組み直すので、もう一度を促す（2026-12-04 の利用者の決定）
        case .classifierUnavailable: .errorTryAgain
        case .cancelled: nil
        case let .addFailed(failure), let .loadFailed(failure), let .createFailed(failure), let .removeFailed(failure):
            failureKey(failure)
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

    // MARK: - 内側の道具

    /// PhotoKit のエラーの種類から、理由の文のキーを返す（errorKey の 4 つの操作で共通）
    private static func failureKey(_ failure: SkyPhotoKitFailure) -> Key {
        // default を書かない（種類が増えたら、ここが組めなくなる）
        switch failure {
        case .accessDenied: .errorPermission
        case .notEnoughSpace: .errorStorageFull
        case .userCancelled: .errorDeclined
        case .operationInterrupted, .other: .errorTryAgain
        }
    }

    /// 数を、端末の言語に左右されない決まった書き方にする（3 桁ごとに「,」。例：1234567 → "1,234,567"）
    private static func countText(_ count: Int) -> String {
        // magnitude は Int.min でも溢れない（符号は最後に付け直す）
        let digits = String(count.magnitude)
        var grouped = ""
        for (offset, digit) in digits.enumerated() {
            // 右から数えて 3 桁ごとの境目に「,」を置く（先頭には置かない）
            if offset > 0, (digits.count - offset) % 3 == 0 {
                grouped.append(",")
            }
            grouped.append(digit)
        }
        return count < 0 ? "-" + grouped : grouped
    }

    /// 割り算を四捨五入する（ちょうど半分は上げる）。value は 0 以上、divisor は 1 以上
    /// （value + divisor / 2 の形は value が大きいと溢れるので、商と余りで決める）
    private static func roundedDivision(_ value: Int64, by divisor: Int64) -> Int64 {
        value / divisor + (value % divisor * 2 >= divisor ? 1 : 0)
    }
}
