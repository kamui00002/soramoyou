# Design Document — sky-photo-auto-album（AI空写真の自動整理）⭐️

## Overview

**Purpose**: 端末の写真ライブラリから、空の写真を端末の中だけで見つける。利用者が確かめた写真だけを、写真アプリの専用アルバムへ加える。
**Users**: 設定画面で本機能を自分でONにした利用者。段階0では、テスト端末を使う開発者。
**Impact**: アプリで初めて全写真の許可（`.readWrite`）を求める。判定・スキャン・記録・規則・出口の部品は新しく作る。既存のコードで触れるのは、入口・復帰の処理・利用目的の文・`Info.plist`だけ。許可が入ると、投稿の写真選びで眠っていた処理が動く（16.1〜16.7）。

### Goals

- 判定の方式に依存しない作りとする。方式A・方式B・組み合わせ・将来のCore MLを、同じ口で差し替える（1.16・2.4）。
- 段階1だけで出荷しても成り立つ。段階2は、差分スキャンと自動追加を足すだけにする。
- PoCとスキャンが書き込まないこと（1.1・5.10）と、写真を消す操作を持たないこと（9.4）を、型で守る。
- 除外・入れ直さない・差分・版・写真の消失・アルバムの消失と改名の規則を、純粋な関数として持つ。陽性対照つきの自動テストで確かめる（16.10・16.11）。

### Non-Goals

- 方式・しきい値・判定の版・画像の大きさの値を決めること。PoCの後に利用者が決め、設定へ入れる。
- 空カレンダーへの出口（2.6の口だけを用意する）・動画・共有アルバム・写真の削除・フォルダの作成。
- アプリが閉じている間の整理（10.15）。`BGTaskScheduler`は、利用者が始めた判定を続ける許可（段階3・D24）のほかには使わない（D12）。
- 投稿の写真選び（`Services/ImagePickerService.swift`）の変更。回帰の確認だけを行う。

## 設計の前提

`.kiro/steering/`は無い。パスは、アプリのファイルなら`Soramoyou/Soramoyou/`から書く。`SoramoyouTests/`と`Soramoyou.xcodeproj/`は`Soramoyou/`から、`firestore.rules`はリポジトリの根からの相対で書く。行番号は、2026-11-23に`109be671`の現物で確かめた。調べの記録と出典は`research.md`にある。

| # | 事実 | 現物 | 設計への効き方 |
|---|---|---|---|
| P1 | ViewModelは`@MainActor`の`ObservableObject`。`@Observable`は0件 | `ViewModels/SoratomoLeaveViewModel.swift:109-110` | 新しいViewModelも同じ形 |
| P2 | アプリ全体の係は`.shared`で持ち、復帰の処理から呼ぶ | `SoramoyouApp.swift:113-125` | 本機能の係も`.shared`。復帰の処理へ1行だけ足す |
| P3 | ソースのフォルダは同期グループ。置いたファイルはすべてアプリのターゲットに入る | `Soramoyou.xcodeproj/project.pbxproj:106-115` | 段階0のコードは`#if DEBUG`で包む |
| P4 | ファイル全体を`#if DEBUG`で包む前例 | `Services/FirebaseEmulatorSwitch.swift:25`・`:148` | 段階0のファイルも同じ形 |
| P5 | 言語の版は5。Debugだけに`DEBUG`の印 | `project.pbxproj:546`・`:652` | 型付きの`throws`は使わず、失敗は本機能の列挙で表す |
| P6 | 計測の窓口は`logEvent`。キーに`auth`などを含むと値が伏せ字 | `Services/LoggingService.swift:118-130`・`:291-300` | 計測を型で組み、キーの禁じた文字をテストする |
| P7 | `recordError`は、生のエラーをCrashlyticsへ送る | `Services/LoggingService.swift:55-73` | PhotoKitのエラーは、本機能の型に直してから渡す |
| P8 | 計測を型で表す前例 | `Services/SoratomoAnalytics.swift:24-38`・`:472-488` | 同じ形の`SkyAlbumAnalytics`を作る |
| P9 | 前例の端末の記録は、壊れたJSONを空として扱う | `Persistence/RecipeCorpusStore.swift:44-52` | 本機能は読めない記録を上書きしない |
| P10 | 差し替えの前例は、関数とフォルダを渡す形 | `Services/SoratomoNotificationPrimer.swift:94-108`・`Persistence/RecipeCorpusStore.swift:30-40` | PhotoKitの窓口をprotocolにし、偽物に替える |
| P11 | 空の領域の口と既存の実装。格子は長辺192か384 | `Rendering/SkyMask/SkyMask.swift:60-70`・`HeuristicSkyMaskProvider.swift:29-31` | 方式Bは既存を変えずに包む |
| P12 | 設定画面の6つの区画・退会で端末の記録を消す前例 | `Views/SettingsView.swift:49-66`・`ViewModels/SettingsViewModel.swift:263-266`・`:305-308` | 区画を1つ足す。退会では記録を消してOFFに戻す（D5・3.12） |
| P13 | 利用目的の文はDebugとReleaseの2か所。`Info.plist`にPhotoKitのキーは無い | `project.pbxproj:631`・`:680`・`Info.plist:1-160` | 4.16・4.17・4.19で足す。`:630`・`:679`は変えない |
| P14 | プライバシーの申告はUserDefaultsだけ | `PrivacyInfo.xcprivacy:54-65` | 新しいRequired Reason APIを使わない |
| P15 | 外部編集情報の印の表示は投稿の詳細 | `Views/GalleryDetailView.swift:583-601` | 16.2の回帰の確認の場所 |

## 段階ごとの構成

| 段階 | 置き場 | 出荷版に入るもの | 次へ進む門 |
|---|---|---|---|
| 0 | `DebugTools/SkyAlbumLab/`（ファイル全体を`#if DEBUG`）・`SoramoyouTests/` | 無し | PoCと書き込みの試作の結果を見て、利用者が方式を決める（1.16・1.17） |
| 1 | `Models/`・`Services/`・`Persistence/`・`Utils/`・`ViewModels/`・`Views/SkyAlbum/` | 入口・許可・初回スキャン・再スキャン・確認・追加・除外・比べる・計測 | 16.9の手の確かめと15.5の着弾の確かめ |
| 2 | 段階1の部品に足す | 差分スキャン・自動追加のトグル | しきい値と1.22の結果が設定に入ること（D17） |
| 3 | `Services/SkyScanContinuation.swift`（新規）と、段階1の部品に足す | 利用者が始めた判定を、アプリを離れてもしばらく続ける（要件17・iOS 26以上） | 17.19の実機の確かめ |

- 段階0では、信号の部品（方式A・方式B）と、PoCが使う最小の値の型・判定の口・読み取り専用の窓口も`DebugTools/`に置く。段階1で、採った方式の部品とともに`Models/`・`Services/`へ移す（1.17）。
- 段階0では、`Info.plist`・利用目的の文・`PrivacyInfo.xcprivacy`を変えない（Releaseと共有のため）。PoCはテスト端末で、既存の利用目的の文のまま全写真の許可を得る。
- 段階1は、初回スキャンの前にOSの変更履歴の印を保存する。段階2はその印から差分を読むので、段階1の利用者もそのまま続けられる。段階1の復帰の処理は、許可の確かめ直し（4.11）だけ。段階1の新しい写真は、利用者が「新しい写真を判定」を選んだときに判定する（D9・5.14・5.15）。

## Requirements Traceability

| Requirement | Summary | Components | 段階 |
|---|---|---|---|
| 1.1, 1.2, 1.3, 1.15, 1.21 | 読むだけ・端末の中だけ・配る版に出さない | SkyClassifierPoCRunner（読み取りの口だけ）・`#if DEBUG`・目印の文字列の確かめ | 0 |
| 1.4, 1.5, 1.6, 1.7, 1.8 | 方式A・方式B・同じ写真・ラベルの一覧 | VisionLabelSignalExtractor・SkyCoverageSignalExtractor・SkyClassifierPoCRunner | 0 |
| 1.12, 1.13, 1.14, 1.19 | しきい値・区分・時間とメモリ・大きさごとの数字 | SkyClassifierPoCRunner（信号を1回取り、規則を掃引） | 0 |
| 1.9, 1.10, 1.11, 1.16, 1.17, 1.18 | 評価用写真の運用・利用者が決めるまで作らない | 開発者の運用手順（D18）・段階の門 | 0 |
| 1.20, 1.22, 1.23, 1.24, 1.25 | 書き込みの試作と片付け | SkyAlbumWriteProbe | 0 |
| 2.1, 2.2, 2.7, 2.8, 2.9, 2.10, 2.11 | 4つの区分と版の記録・範囲・位置情報なし・Live Photo・スクリーンショット | SkyPhotoScanner・SkyPhotoLibraryReading.scanTargets・SkyScanScope | 1 |
| 2.3, 2.4, 2.5, 2.6 | 出口の切り離し | SkyCandidateExit・PhotosAlbumExit | 1 |
| 3.1, 3.2, 3.3, 3.4 | 入口・既定はOFF・説明が先 | SettingsView・SkyAlbumSettingsEntry・ProfileView（プロフィールにも入口・2026-12-18の画面の直し）・SkyAlbumIntroView・SkyAlbumCopy | 1 |
| 3.5, 3.6, 3.7, 3.8, 3.9, 3.10, 3.11, 3.12 | ON・OFF・操作を並べる・記録の消去・退会とログアウト | SkyAlbumCoordinator.setEnabled・SkyAlbumHomeView・SkyAlbumRecordStoring.eraseAll・既存の退会の処理（D5）。追加済み・除外の一覧の入口は、件数の画面に 1 枚以上のときだけ出す（SkyAlbumHomeViewModel.overviewContent・3.8 からのずれ＝案で利用者が承認した・タスク15.8）。再スキャンの操作（「もう一度ぜんぶ判定する」）は、判定の版が上がったときだけ、知らせと一緒に件数の画面に出す（SkyAlbumHomeViewModel.offersRescan・OverviewExtras・3.8 からのずれ＝2026-12-05 に利用者が決めた・タスク15.5） | 1・2 |
| 4.1, 4.2, 4.3, 4.4 | 理由の後で求める・ほかの時機で求めない | SkyAlbumPermissionView・SkyLibraryPermissionProviding・許可の門 | 1 |
| 4.5, 4.6, 4.7, 4.8, 4.9, 4.10, 4.11 | 状態ごとの表示・復帰で確かめ直す | 許可の状態の表・SkyAlbumHomeViewModel・SkyAlbumCoordinator.handleBecameActive | 1 |
| 4.12, 4.13, 4.14, 4.15 | 許可が下がったとき・ほかの機能 | SkyPhotoScanner・SkyAlbumRules.reconcile・既存に触れない | 1 |
| 4.16, 4.17, 4.18, 4.19 | 利用目的の文・自動の選び直しの表示 | `project.pbxproj:631`・`:680`・`Info.plist`のキー | 1 |
| 5.1, 5.2, 5.3, 5.8, 5.9, 5.11, 5.12, 5.13, 5.14, 5.15 | 利用者が始める・続きだけ・画面を離れたとき・終わりの表示・上限なし・新しい写真の判定 | SkyAlbumHomeView・SkyAlbumCoordinator.startScan（D11）・SkyAlbumRules.scanTargets・SkyScanKind.newPhotos（D9） | 1 |
| 5.4, 5.5, 5.6, 5.7, 5.10 | 進み具合・中断・強制終了・書き込まない | SkyPhotoScanner・SkyAlbumRecordStoring.commit | 1 |
| 6.1, 6.2, 6.3, 6.4, 6.5, 6.6, 6.7 | iCloud・失敗・理由ごとの件数・再試行・通信なし・足さない | SkyPhotoLibraryReading.classificationImage・SkyPendingReason・SkyAlbumRules.scanTargets・diffPlan・applyPlan | 1・2 |
| 7.1, 7.2, 7.3, 7.4, 7.7, 7.8 | 候補・外す・採る・取り消し・枚数と追加先・選択を保つ | SkyAlbumReviewViewModel・SkyAlbumReviewView・SkyAlbumCoordinator.reviewCandidates・recordReviewChoice（D10。画面は記録を直接書かず、係の列を通す・タスク15.6）。枚数と追加先（7.7）は確認の画面の下の帯（SkyAlbumReviewViewModel.confirmBar・タスク15.7） | 1 |
| 7.5, 7.6, 7.9, 7.10, 7.11 | 足さない区分・除外の記録・縮小画像を残さない | SkyAlbumRules.applyPlan・reviewList・SkyPhotoLibraryReading.thumbnail | 1 |
| 8.1, 8.2, 8.3, 8.4, 8.5, 8.7, 8.21 | 作成とIDでの再利用・ほかに触れない・フォルダなし | PhotosAlbumExit・SkyAlbumAccessing（IDだけで操作） | 1 |
| 8.6, 8.8, 8.9, 8.10, 8.11, 8.22 | 同じ名前・消えたとき・作り直し | PhotosAlbumExit.prepare・recreate（D7）・SkyAlbumRules.afterRecreate・SkyAlbumCoordinator.refreshOnOpen・recreateAlbum・SkyAlbumConflictSheet（同じ名前の選択。SkyApplyOutcome.needsAlbumChoice の一覧を、確認の画面が出す・タスク15.7）・SkyAlbumHomeViewModel（アルバムが消えた画面＝albumMissingContent・作り直し＝recreateAlbum・窓に出す失敗＝recreateAlert）・SkyAlbumHomeView・SkyAlbumOverviewView（タスク15.8） | 1 |
| 8.12, 8.13, 8.14, 8.15, 8.16 | 改名・加えるだけ・重ねない | SkyAlbumAccessing.album・add・PhotosAlbumExit・件数の画面のアルバムの今の名前の行（係の albumTitle があるときだけ・SkyAlbumHomeViewModel.OverviewExtras・タスク15.5） | 1 |
| 8.23 | 写真があるアルバムでは先頭に新しい順で入れる | SkyAlbumWriteRules（並びの規則）・PhotoKitSkyLibrary の書き込み・SkyAlbumWriteProbe の並びの手（門） | 1 |
| 8.17, 8.18, 8.19, 8.20 | 失敗・断られた・終わりの表示 | SkyDeliveryResult・SkyAlbumRules.applyResult・SkyApplyVerdict（成功・失敗の分け方）・SkyAlbumReviewView（失敗の件数と理由・もう一度。自動ではやり直さない）・SkyAlbumCoordinator.lastApplied・SkyAlbumOverviewView（終わりの表示は最初の画面の件数の画面の先頭・タスク15.7） | 1 |
| 9.1, 9.2, 9.3, 9.4, 9.5 | アルバムから外す・削除の操作なし | SkyAlbumManageViewModel・SkyAlbumManageView（追加済みの一覧・外すの確認の吹き出し・タスク15.8）・SkyAlbumCoordinator.manageLists（読むだけ・タスク15.8）・removeFromAlbum・PhotosAlbumExit.removeFromAlbum（SkyAlbumAccessing.remove を通す） | 1 |
| 9.6, 9.7, 9.10, 9.13, 9.14 | 中身を比べる・比べない条件 | SkyAlbumRules.reconcile・SkyAlbumCoordinator.refreshOnOpen | 1・2 |
| 9.8, 9.9, 9.11, 9.12 | 入れ直さない・消えた写真・取り消し | SkyAlbumRules.reviewList・autoAddPlan・reconcile（D16）・restore・SkyAlbumCoordinator.refreshOnOpen・restoreExclusion・SkyAlbumManageViewModel・SkyAlbumManageView（除外の一覧と「候補に戻す」。確認なし・タスク15.8） | 1・2 |
| 10.1, 10.2, 10.3, 10.4, 10.16 | 差分スキャン・確認待ち・起動を待たせない | SkyAlbumCoordinator・SkyAlbumRules.diffPlan | 2 |
| 10.5, 10.6, 10.7, 10.8, 10.13, 10.14, 10.15 | 判定の版・再スキャン・端末の中だけ・約束しない | SkyClassifierVersion・SkyAlbumRules.rescanTargets・mergeJudgement・hasOtherVersion・SkyAlbumCoordinator.overviewDetails（10.7 の知らせの元・タスク15.5）・SkyAlbumHomeViewModel（知らせと「もう一度ぜんぶ判定する」・offersRescan・タスク15.5）・SkyAlbumRecordStore（バックアップから外す）・SkyAlbumCopy | 1 |
| 10.9, 10.10, 10.11, 10.12 | 変更履歴・自分の書き込み・消えた写真 | SkyPhotoChangeHistoryReading・SkyAlbumRules.diffPlan（書き込みの窓） | 2 |
| 11.1, 11.2, 11.8, 11.9, 11.10, 11.11, 11.12 | 別のトグル・決まるまで隠す・ラベルが無い端末では隠す・件数・一覧・OFF | SkyAlbumConfiguration・SkyAlbumHomeView・SkyAlbumOverviewView（スイッチと説明の札）・SkyAlbumHomeViewModel（スイッチと件数の行を出すか＝overviewContent・OverviewExtras.offersAutoAdd、切り替え＝setAutoAdd）・SkyAlbumManageView・SkyAlbumManageViewModel（一覧の見出し分け＝sections）・SkyAlbumCoordinator（画面はタスク21.4） | 2 |
| 11.3, 11.4, 11.5, 11.6, 11.7 | 自動追加の対象 | SkyAlbumRules.autoAddPlan・PhotosAlbumExit（確認なしで渡す形・タスク21.3） | 2 |
| 12.1, 12.2, 12.3, 12.4, 12.5, 12.6, 12.8 | 小さい画像・少しずつ・メモリ・温度・低電力・複製なし | SkyScanPolicy・SkyPhotoScanner・SkyDeviceConditionsProviding・SkyAlbumCoordinator・SkyAlbumHomeViewModel（件数の画面の低電力の文は、再スキャンを始められるときだけ・タスク15.5） | 1・2 |
| 12.7, 12.9, 12.10, 12.11 | 空き容量の不足・容量の目安・実測と許容値 | SkyAlbumError.storageFull・SkyAlbumRecordStoring.storageBytes・SkyAlbumCoordinator.overviewDetails・件数の画面の記録の大きさの行（タスク15.5）・開発者の運用手順 | 1 |
| 13.1, 13.2, 13.3, 13.4, 13.5, 13.6, 13.7, 13.8 | 文言 | SkyAlbumCopy・SkyAlbumCopyTests | 1 |
| 14.1, 14.2, 14.3, 14.4, 14.5, 14.6 | 端末の中だけ・残す項目・外へ出さない・判定・画像とログ | SkyAlbumRecordStore・SkyPhotoClassifying・SkyPhotoID・SkyAlbumError・SkyAlbumAnalytics | 1 |
| 15.1, 15.2, 15.3, 15.4, 15.5 | 計測・着弾の確かめ | SkyAlbumAnalytics・開発者の運用手順 | 1・2 |
| 16.1, 16.6, 16.7, 16.8 | 既存を変えない・保存できる・限定でも続く・iOS 16 | 既存に触れない・iOS 16のAPIだけで組む | 1 |
| 16.2, 16.3, 16.4, 16.5, 16.9 | 投稿の印と撮影日時・手の確かめ | 既存の`ImagePickerService`（変えない）・運用（D21） | 1 |
| 16.10, 16.11 | 規則の自動テストと陽性対照 | SkyAlbumRulesTests・SkyAlbumRulesPositiveControlTests | 1 |
| 17.1〜17.20 | アプリを離れても、判定をしばらく続ける | SkyScanContinuing・SkyScanContinuation（`Services/SkyScanContinuation.swift`）・SkyAlbumCoordinator・SkyPhotoScanner（1枚ごとの知らせ）・SkyAlbumHomeViewModel.scanningContent・SkyAlbumCopy・SkyAlbumAnalytics・`Info.plist` | 3 |

## Architecture

### Existing Architecture Analysis

- 画面とViewModelの形はP1、テストの差し替えはP10に合わせる。Visionはimportだけで、判定のコードは無い。PhotoKitは保存（`.addOnly`）と、投稿の写真の情報を引くことにだけ使う。全写真の読み書きは前例が無い。
- `HeuristicSkyMaskProvider`は、編集・空補正・空の置き換えで共有されている（`Rendering/SkyColorGate.swift:23-28`）。本機能は、この部品を変えずに包む。

### Architecture Pattern & Boundary Map

```mermaid
graph TB
    App[SoramoyouApp scenePhase] --> Coordinator
    Screens[SkyAlbum Views and ViewModels] --> Coordinator[SkyAlbumCoordinator]
    Coordinator --> Scanner[SkyPhotoScanner]
    Coordinator --> Rules[SkyAlbumRules pure]
    Coordinator --> Exit[PhotosAlbumExit]
    Coordinator --> Analytics[SkyAlbumAnalytics]
    Scanner --> Classifier[SkyPhotoClassifying]
    subgraph Ports
        Permission[Permission port]
        Reader[Reading port]
        History[Change history port]
        Albums[Album port]
        Store[Record store port]
        Conditions[Device conditions port]
    end
    Coordinator --> Permission
    Coordinator --> History
    Scanner --> Reader
    Scanner --> Store
    Scanner --> Conditions
    Exit --> Albums
    Exit --> Store
    Permission --> PhotoKit[PhotoKitSkyLibrary]
    Reader --> PhotoKit
    History --> PhotoKit
    Albums --> PhotoKit
    Store --> CoreData[CoreData store D8]
    Classifier --> Extractors[Vision or SkyMask extractors]
    Analytics --> Logging[LoggingService]
```

- **Selected pattern**: ポートとアダプター。PhotoKit・Core Data・Vision・端末の状態は、口（protocol）の向こうに置く。中心の規則（`SkyAlbumRules`）は、入出力を持たない純粋な関数にする。
- **境界**: スキャンは読み取りの口だけを持つ。アルバムに書くのは出口だけ。規則は、記録とライブラリの「見えたもの」から「すること」を返すだけ。
- **守る既存の型**: `ObservableObject`のViewModel・`.shared`の係・`LoggingService`の窓口・型で組む計測・日本語のコメント。
- **新しい部品の理由**: 出口の切り離し（2.3〜2.6）、書き込まないことの型での保証（1.1・5.10）、偽物でのテスト（16.10）。

### Technology Stack

| Layer | Choice / Version | Role in Feature | Notes |
|---|---|---|---|
| UI | SwiftUI（iOS 16.0+） | 説明・許可・スキャン・確認・管理の画面 | 既存と同じ |
| 写真 | PhotoKit（iOS 16.0+） | 許可・取得・縮小画像・アルバム・変更履歴 | 変更履歴は`fetchPersistentChanges(since:)`（iOS 16.0+） |
| 判定 | Vision `VNClassifyImageRequest`（iOS 13+）／既存の`HeuristicSkyMaskProvider` | 信号の取得（方式A・方式B） | Revision2はiOS 17+。組み合わせを採った（D15）。iOS 17以上はRevision2・iOS 16はRevision1（D13） |
| 記録 | Core Data（SQLiteの置き場・D8で決定） | 写真ごとの記録・アルバムID・変更履歴の印・ON/OFF | 新しい依存なし。モデルはコードで定義（D8） |
| 端末の状態 | `ProcessInfo`（温度・低電力）・メモリの警告 | スキャンの一時停止と停止 | リポジトリに前例なし。計測は既存の`logEvent`のまま |

## System Flows

### 許可の状態と本機能の表示

| `.readWrite`の状態 | 本機能OFF | 本機能ON |
|---|---|---|
| 未決定 | 説明だけ。求めない（4.4） | 説明と「続ける」。「続ける」でだけ求める（4.1・4.2） |
| 全写真 | 説明だけ | 初回スキャンの前（途中で止めた後も）なら初回スキャンの案内（10.14）。初回スキャン済みなら件数と操作（4.5） |
| 限定 | 説明だけ | 使えない理由と、設定アプリへの操作（4.6・4.7）。スキャンもアルバムの作成もしない（4.8） |
| 拒否 | 説明だけ | 使えないことと、設定アプリへの操作（4.9） |
| 制限 | 説明だけ | 端末の設定で制限されていると示す。求めない（4.10） |

- 起動・復帰・ほかの画面では、`authorizationStatus(for: .readWrite)`を読むだけで求めない（4.4）。
- 「ON・記録なし」（入れ直し・バックアップから戻した端末）は、初回スキャンの前として扱う。記録の消去の後は、状態の行も消えてOFFに戻る（14.5の案の問2で利用者が決めた）。「ON・未決定」（プライバシーのリセットの後など）は、起動時は何もせず、画面を開いたときに説明を出す。
- スキャン中・追加中に全写真から下がったら、処理を止めて記録を保つ（4.12）。中身の比較は行わない（4.13・4.14・9.13）。

### スキャンの状態

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> Running: 利用者が始める
    Running --> PausedByUser: 中断
    Running --> PausedThermal: 温度が高い
    PausedThermal --> Running: 温度が下がった
    PausedThermal --> PausedByUser: 中断
    PausedThermal --> Stopped: メモリの警告 背面へ D11 流れの手放し
    Running --> Stopped: メモリの警告 許可の低下 空き容量の不足 背面へ D11 流れの手放し
    PausedByUser --> Running: 再開 係が規則で対象を出し直して始め直す
    Stopped --> Running: 再開 係が規則で対象を出し直して始め直す
    Running --> Completed: 対象を判定し終えた
    Completed --> Idle
```

- 判定した写真は、小分けにまとめて保存する（5.7）。止まったときは、止める知らせの時点で判定中だった写真を、結果が返っても未処理（`interrupted`）にする。同時に2枚以上を判定していれば、全部がそうなる。それらと、その窓で判定し終えていた写真を、1回でまとめて保存する。始めていない写真は書かず、未判定のまま残す。判定中だった写真が前に判定済みなら書かず、前の判定を残す（R6）。許可の低下に気づいた1枚だけは`permissionChanged`にする（タスク11.4・2026-12-01の利用者の決定）。
- スキャンに再開の口は無い。中断（`pausedByUser`）と停止（`stopped`）は流れを閉じて終え、再開は係が規則で対象を出し直して`start`し直す（件数は0から始まる。2026-12-01の利用者の決定）。途中で止まった写真は未処理なので、次の対象に戻る。
- 再開の対象は、記録に無い写真・未処理の写真・判定し直しの印が付いた写真だけ（5.8・5.9・6.5）。古い版で判定した写真は、再スキャンとその再開のときだけ対象にする（10.6・R5）。
- 温度は`serious`以上を「高い」とし、`fair`以下に戻れば続ける（12.4）。アプリが背面に回ったら止める（D11）。続ける許可がある回だけは止めない（段階3・D24）。
- 低電力モードの間は、初回スキャンと再スキャンの前に、電池の減りが早まると示す（12.5）。差分スキャンは始めない（12.6）。

### 追加の確定（段階1）

```mermaid
sequenceDiagram
    participant User as 利用者
    participant Coord as SkyAlbumCoordinator
    participant Exit as PhotosAlbumExit
    participant Albums as Album port
    participant Store as Record store port
    User->>Coord: 枚数と追加先を見て確定
    Coord->>Exit: prepare
    Exit->>Albums: IDで読む または 同じ名前を探す
    Exit-->>Coord: ready または conflict または missing
    Coord-->>User: conflict なら 使うか作るかを選ばせる
    Coord->>Exit: deliver 確かめた写真
    Exit->>Albums: 中身を読み 入っている写真を飛ばす
    Exit->>Albums: 残りを1回の変更で加える
    Exit->>Store: 追加済みと除外を1回で保存
    Exit-->>Coord: SkyDeliveryResult 加えた枚数と名前を示す
```

- 1回の確定を、1回の`performChanges`にまとめる。公式は、呼ぶたびに確認を出すと書くため（`research.md`の§3）。
- 加えられなかった写真は、追加済みにしない（8.17）。確認の表示を断られたら、自動ではやり直さない（8.19）。
- アルバムが無く、同じ名前も無ければ作る（8.1）。消えた後は、利用者が作り直しを確定するまで作らない（8.9・8.10）。
- タスク12.1で、`prepare`は読むだけにした。図の`prepare`は、`needsCreation`と`unavailable`も返す。確定のとき、係は`needsCreation`なら`resolve(.createNew)`を、`conflict`なら利用者の選択を`resolve`に渡してから`deliver`を呼ぶ（2026-11-30の利用者の決定・タスク12.1）。
- タスク12.2で、図の`deliver`は`applyPlan`の計画（加える写真と除外）を受ける形にした（2026-12-01の利用者の決定）。中身を読んだ後、残りを読み取りの口（`existingIDs`）で今もある写真に絞ってから加える（図には読み取りの口を描いていない）。`SkyDeliveryResult`は加わった写真・もう入っていた写真・失敗だけを持ち、名前を持たない。終わりに示す名前は、係が`prepare`・`resolve`の返したアルバムから取る（8.20）。
- タスク12.3で、消えた後の作り直し（`recreate`）を足した。図には描いていない。係は`missing`を受けて消えたことを示し、利用者が作り直しを確定したときだけ`recreate`を呼ぶ（8.9・8.10）。戻した写真は確認の画面に出て、利用者が確定したときに`deliver`で新しいアルバムへ加わる（8.11・8.22）。

### 差分スキャンと中身の比較（段階2。比較は段階1から）

```mermaid
flowchart TD
    Trigger[起動 復帰 画面を開く] --> Gate{ON かつ 全写真 かつ 初回済み}
    Gate -- いいえ --> Done[何もしない]
    Gate -- はい --> Power{低電力 または 温度が高い}
    Power -- はい --> Compare[中身の比較だけ]
    Power -- いいえ --> History[保存した印から変更を読む]
    History -- 期限切れ 詳細なし --> Full[全件の突き合わせ]
    History -- 読めた --> Plan[diffPlan]
    Full --> Plan
    Plan --> Scan[足された 編集された 未処理を判定]
    Scan --> Auto{自動追加の条件}
    Auto -- 満たす --> Add[高信頼度の空だけ加える]
    Auto -- 満たさない --> Queue[確認待ちに置く]
    Plan --> Compare
    Compare --> Reconcile[reconcile 除外と消えた写真]
```

- 段階1では、画面を開いたときに中身の比較だけを行う（9.6）。段階2で、起動・復帰の差分を足す。差分は、起動の画面を出した後に裏で遅らせて始める（10.16）。始めるのは引き金`SkyAlbumDiffTrigger`で、起動したときと、背面に回ってから戻ったときだけ、3秒待って`startDiffScan()`を呼ぶ（コントロールセンターから戻っただけでは始めない）。待つ間に背面へ回ったら取り消す。次の復帰で待ち直す。背面に回ったことは、係と同じOSの知らせで受ける。
- 差分の順（2026-12-25に利用者が承認した・タスク20.1）: 図では比較を後ろに描いたが、作るのは比較が先。門→中身の比較（毎回）→低電力か高温ならここで終わり（印も進めない）→判定の版→変更履歴→写真の並び→記録の全部→今もある写真→「更新」が出た写真の編集日時（タスク21.5。読めなければ、今もある写真と同じく何も書かずに終わる）→規則→書き換え・取り除き・新しい印・窓の掃除を1回で保存→判定。変更履歴を写真の並びより先に読むのは、並びを読んだ後の変更を次の回に残すため。履歴が使えないときと印が無いときは、写真の並びの前に今の印を読み、全件の突き合わせの結果と一緒に保存する。
- 比較の後に差分へ続けるのは、比べ終えたとき（書く物が無いときも）・記録にアルバムのIDが無いとき・アルバムが消えたときだけ。読めない・書けない・許可が足りないときは続けない。どの読みの後でも、止める知らせ（OFF・中断・背面）が来ていたら何も書かない。1つでも読めなければ、空と読まずに、何も書かない。
- 差分の判定（2026-12-25に利用者が承認した・タスク20.1の段3）: 保存の後に、止まれ・譲れ・低電力・高温を見直し、どれも無くて判定する写真があるときだけ始める。計画で書く物が無くても、未処理の写真があれば判定する。空と保留は確認待ちに置き、自動追加がONのときだけ、続けて高信頼度の空を加える（次の項）。表示は「スキャン中」にせず、最後の回と確定の結果の覚えも変えない。途中で高温になったら、冷めるのを待たずに止める（待つと係の列がふさがるため）。判定の部品は、起動の後に組むことがある（タスク15.1の「初めてのスキャンまで組まない」を、差分でも緩める）。
- 自動追加（2026-12-26に利用者が案を承認した・タスク21.3）: 差分の判定が終わったら、列を空ける前に、その回で判定した写真だけを見て加える。順は、止まり方と札→設定の値→状態の行→その回の記録→`prepare`→規則（`autoAddPlan`・R9）→札をもう一度→`deliverAutomatically`を1回。高信頼度の空が1枚も無い回と、比較で消えたと分かったアルバムの回は、アルバムを読まない。加わった写真が1枚以上なら`sky_album_auto_added`を送る。加えられなかった写真は、頼み直さず確認待ちに残す。

  | 差分の終わり方 | 自動で加える |
  |---|---|
  | 回し終えた・利用者の操作に譲った・途中で高温・メモリの警告 | 判定できた分を加える |
  | 背面・本機能のOFF・自動追加のOFF・記録の消去・中断 | 加えない（確認待ちに残す） |
  | 本機能のエラーで止まった（許可の低下・保存や読みの失敗） | 加えない（Claudeが決めた） |

  自動追加のOFFは、真偽でなく番号で持つ。OFFの直後にONへ戻しても、前から走っていた差分は加えない。出口が渡し始めた後のOFFは間に合わず、その1回は入る（限り）。
- 差分が譲る操作（同じ承認）: 利用者の操作が来たら、並んでいる差分は始めず、判定中の差分は止める。残りは次の回に出る。譲る番号は止める世代と分ける（同じにすると、並んでいる利用者のスキャンまで消える）。差分は、自分あての止める知らせが届き終わるのを待ってから列を空ける（遅れて届くと、次の利用者のスキャンを止めるため）。背面に回った知らせの受け取りは、差分の間も付け、利用者のスキャンも差分も残っていないときだけ外す（D11）。

  | 操作 | 譲る | 並べ直す |
  |---|---|---|
  | `startScan`・`apply`・`removeFromAlbum`・`restoreExclusion`・`recreateAlbum`・`reviewCandidates`・`recordReviewChoice`・`manageLists` | する（スキャン中に断る口は、断らなかったときだけ） | しない（次の復帰） |
  | `refreshOnOpen`・`overviewDetails`・`setAutoAddEnabled` | する | する（すぐ後ろに。譲らせた差分があったときだけ。返る`Task`と値は、並べ直した差分を待たない） |
  | `setEnabled(false)`・`eraseRecords`・`pauseScan`・背面 | 止める世代で止める | しない |
  | `handleBecameActive`・`setEnabled(true)`・`requestPermissionFromExplanation`・`reloadState`・`thumbnail` | しない | — |

- 差分の計測（`kind`は`diff`・同じ承認）

  | 終わり方 | `sky_album_scan_started` | `sky_album_scan_finished`の`result` | `sky_album_error` |
  |---|---|---|---|
  | 回し終えた | 送る | `completed` | 送らない |
  | 譲った・背面・OFF・高温・メモリの警告 | 送る | `stopped` | 送らない |
  | 許可の低下・判定の保存や記録の読みの失敗 | 送る | `stopped` | 送る |
  | 始める前に止めた・判定する写真が無い | 送らない | 送らない | 送らない |
- 本機能の最初の画面を出したまま、アプリが裏から戻ったときも、開いたときと同じ比較をもう1回する（2026-12-18の画面の直し・利用者が選んだ）。写真アプリでアルバムを消して戻ったときに、開き直さずにアルバムが消えた画面を出すため。確認の画面・一覧の画面へ進んでいる間と、裏へ回らずに戻ったとき（コントロールセンターなど）と、開いたときの読みが終わる前は比べない。比べている間は件数の画面のボタンを出さない。アプリ全体の復帰の処理（許可の確かめ直しだけ）は変えない。
- **書き込みの窓**: 本機能が書く直前と直後の印を残す。その間に出た、本機能が書いた写真の「更新」は、判定し直す理由に数えない（10.11）。タスク5.2の実機（1.23）では、本機能が書いた写真の変更が履歴に出て、直後の印も列の中で見つかった。ただし外すときと1回目のもう一度の追加では、直後の印の後にも変更が1件出た。窓は広げない（2026-12-24の利用者の決定）。窓の外に出た分は、編集日時で絞る（1回の判定し直しを許す決定は、2026-12-27の利用者の決定で置き換えた・タスク21.5）。
- **編集日時で絞る（10.9・タスク21.5）**: 判定したときの写真の編集日時を記録に残し、「更新」が出た写真の今の編集日時と比べる。違うか、どちらかが無ければ判定し直す。同じなら判定し直さず、印も立てない。1枚の出し入れで、アルバムのほかの写真にも「更新」が出るため（iPadで測った）。「更新」は窓の中に出る回と後に出る回があり、窓の写真を広げるだけでは減らない。
- 全件の突き合わせで分かるのは、足された写真と消えた写真だけ。期限切れの間に編集された写真は判定し直さない（既知の制約）。未処理の写真と、今の版で判定し直しの印が残る写真は、履歴によらず判定する（タスク19.3）。

## Components and Interfaces

| Component | Layer | Intent | Req Coverage | Key Dependencies | Contracts |
|---|---|---|---|---|---|
| SkyClassifierPoCRunner | 段階0 | 評価用写真で方式ごとの数字を出す | 1.1〜1.19 | 読み取りの口（P0）・信号の部品（P0） | Batch |
| SkyAlbumWriteProbe | 段階0 | 専用アルバムへの書き込みを試す | 1.20〜1.25 | PhotoKit（P0） | Batch |
| VisionLabelSignalExtractor・SkyCoverageSignalExtractor | 判定 | 方式A・方式Bの信号 | 1.4, 1.5, 1.7, 14.4 | Vision・SkyMaskProviderProtocol（P0） | Service |
| ComposedSkyPhotoClassifier | 判定 | 信号と規則から判定する | 2.1, 2.2, 10.5 | 信号の部品・SkyVerdictPolicy（P0） | Service |
| PhotoKitSkyLibrary | アダプター | PhotoKitの4つの口と許可の門 | 2.7〜2.9, 4.4, 6.1〜6.3, 8.1〜8.16, 9.2〜9.4 | PhotoKit（P0） | Service |
| CoreDataSkyAlbumRecordStore | アダプター | 端末の記録（置き場はD8で決定） | 2.2, 3.9, 5.7, 10.13, 12.7, 12.9, 14.1, 14.2 | Core Data（P0） | Service・State |
| SkyPhotoScanner | 中心 | 少しずつ判定し、記録する | 5.4〜5.10, 6.1〜6.6, 12.1〜12.4 | 読み取り・判定・記録・端末の状態（P0） | Service・State |
| SkyAlbumRules | 中心 | 見えたものから、することを決める | 5.8, 7.5〜7.10, 8.8, 9.6〜9.14, 10.2〜10.12, 11.3〜11.7 | 無し | Service |
| PhotosAlbumExit | 中心 | 確かめた写真を専用アルバムへ渡す | 2.3〜2.6, 8.1〜8.20 | アルバムの口・読み取りの口（今もある写真の確かめ）・記録（P0） | Service |
| SystemDeviceConditions | アダプター | 温度・低電力・メモリの警告 | 12.3〜12.6 | ProcessInfo・UIApplication（P1） | Event |
| SkyAlbumCoordinator | 中心 | 状態の保持と流れの組み立て | 3.5〜3.7, 4.11, 5.11, 9.6, 10.1, 10.16, 11.10 | 上のすべて（P0） | State |
| SkyAlbumAnalytics | 計測 | イベントを型で送る | 14.3, 15.1〜15.4 | LoggingService（P1） | Event |
| SkyAlbumCopy | 文言 | 画面の文言を1か所に集める（説明・許可の状態ごとの説明・件数・エラーの写しも） | 3.4, 4.1, 4.6, 4.7, 4.9, 4.10, 4.12, 5.4, 5.12, 6.4, 7.7, 8.18, 8.20, 10.4, 10.7, 10.15, 12.4, 12.5, 12.7, 12.9, 13.1〜13.8 | 共通の型（SkyPendingReason・SkyAlbumError・SkyPhotoKitFailure。写しのため） | — |
| Home・Review・ManageのViewModelとView | UI | 状態と件数・候補の確認・追加済みと除外の一覧 | 3.8, 4.5〜4.10, 5.1〜5.12, 7.1〜7.11, 8.13, 8.20, 9.1〜9.12, 11.8, 11.9, 12.9 | Coordinator（P0） | State |
| Intro・Permission・ConflictSheet | UI | 説明・許可の理由・同じ名前の選択 | 3.3, 3.4, 4.1, 4.2, 8.6 | Coordinator（P0） | — |

### 共通の値の型（`Models/SkyAlbumModels.swift`）

```swift
/// 写真の識別子（PHAsset.localIdentifier）。description と debugDescription は中身を出さない（14.6）
struct SkyPhotoID: Hashable, Codable, Sendable, CustomStringConvertible, CustomDebugStringConvertible { let rawValue: String }
/// アルバムの識別子。SkyPhotoID と同じく中身を出さない
struct SkyAlbumID: Hashable, Codable, Sendable, CustomStringConvertible, CustomDebugStringConvertible { let rawValue: String }
enum SkyLibraryAuthorization: String, Sendable { case notDetermined, restricted, denied, limited, authorized }
enum SkyVerdict: String, Codable, Sendable { case sky, hold, nonSky }
struct SkyClassification: Equatable, Sendable { let verdict: SkyVerdict; let isHighConfidence: Bool }
enum SkyClassifierMethod: String, Codable, Sendable { case visionLabels, skyCoverage, combined, coreML }
/// 判定の版。組み合わせ（D15）・iOS 17以上はRevision2・iOS 16はRevision1（D13）
struct SkyClassifierVersion: Hashable, Codable, Sendable { let method: SkyClassifierMethod; let visionRevision: Int?; let rulesVersion: Int }
enum SkyPendingReason: String, Codable, Sendable, CaseIterable { case iCloudOnly, loadFailed, permissionChanged, interrupted }
enum SkyJudgeOutcome: Equatable, Sendable { case judged(SkyClassification, SkyClassifierVersion), pending(SkyPendingReason) }
enum SkyAlbumMembership: Equatable, Sendable { case none, added(automatically: Bool), excluded }
enum SkyReviewChoice: String, Codable, Sendable { case undecided, dropped, adopted }
struct SkyPhotoRecord: Equatable, Sendable {
    let id: SkyPhotoID
    var outcome: SkyJudgeOutcome
    var membership: SkyAlbumMembership
    var reviewChoice: SkyReviewChoice   // D10
    var needsRejudge: Bool              // 変更履歴で「編集された」と分かった（10.9）
    var updatedAt: Date
    var deletionNoticedAt: Date?        // 除外の写真が消えたと変更履歴で分かった時刻（9.16・R12・タスク18.2）
    var judgedModificationDate: Date?   // 判定したときの写真の編集日時（10.9・タスク21.5）。nil は比べられない
}
/// PhotoKit のエラーは種類だけを残し、userInfo を捨てる（14.3）
enum SkyPhotoKitFailure: String, Equatable, Sendable { case accessDenied, notEnoughSpace, userCancelled, operationInterrupted, other }
enum SkyAlbumError: Error, Equatable, Sendable {
    case permissionInsufficient(SkyLibraryAuthorization), albumMissing, storageFull, storeUnreadable
    case historyUnavailable, addFailed(SkyPhotoKitFailure), cancelled
    case loadFailed(SkyPhotoKitFailure)   // 画像を取り出せなかった（6.3・タスク8.3で足した）
    case createFailed(SkyPhotoKitFailure) // 専用アルバムを作れなかった（8.1・タスク8.4で足した）
    case removeFailed(SkyPhotoKitFailure) // 外せなかった（タスク8.5で足した）
    case saveFailed                       // 端末の記録に書けなかった（5.7・タスク9.1で足した）
    case classifierUnavailable            // 判定の部品を組めなかった（10.16・タスク15.1で足した）
}
```

- 識別子は、ログ・計測・エラーの文字列に入らない。`print`や文字列の補間で漏れても、伏せた文字だけが出る。
- 位置情報・撮影日時・ファイル名・数値のスコアを持つ型を作らない（2.8・14.2）。編集日時は、判定し直すかを比べるためだけに持ち、ログ・計測・エラー・画面に出さない（14.2・14.6・15.3・タスク21.5）。

### 判定（`Services/SkyPhotoClassifier.swift`）— 1.4, 1.5, 2.1, 2.2, 10.5, 14.4, 16.8

- 信号を取る部品と、信号から区分を決める規則を分ける。PoCは信号を1回取り、規則を差し替えて測る。出荷版は、採った部品と規則を組んだ`ComposedSkyPhotoClassifier`だけを使う。
- 判定は端末の中だけで行い、ネットワークに触れない（14.4）。組む部品は、PoCの後に組み合わせと決めた（D15。空とする条件は2026-12-16に見直した）。`SkyAlbumConfiguration`で組む。

```swift
/// 判定用の画像（メモリの上だけ）
struct SkyClassificationImage: @unchecked Sendable { let cgImage: CGImage; let orientation: CGImagePropertyOrientation; let isDegraded: Bool }
/// 空・雲に当たるラベルの信頼度と、空の面積。記録には残さない
struct SkySignals: Equatable, Sendable { var labelConfidences: [String: Float]; var skyCoverage: Double?; var maskConfidence: Double? }
protocol SkySignalExtracting: Sendable {
    var inputLongSide: Int { get }   // 768（D15）
    func signals(for image: SkyClassificationImage) async throws -> SkySignals
}
protocol SkyVerdictPolicy: Sendable {
    var version: SkyClassifierVersion { get }
    func classify(_ signals: SkySignals) -> SkyClassification
}
protocol SkyPhotoClassifying: Sendable {
    var version: SkyClassifierVersion { get }
    var inputLongSide: Int { get }
    func classify(_ image: SkyClassificationImage) async throws -> SkyClassification
}
struct ComposedSkyPhotoClassifier: SkyPhotoClassifying { init(extractors: [SkySignalExtracting], policy: SkyVerdictPolicy) }
```

- 方式Aは`VNImageRequestHandler`へ向きを渡す。空・雲に当たるラベルは、PoCで端末から読んで規則の側に持つ（1.7）。
- 方式Bは、`SkyMaskProviderProtocol`の`skyCoverage`と`confidence`だけを使う。既存の部品は変えない（P11）。
- 将来のCore MLは、新しい`SkySignalExtracting`を足すだけで、呼び出し側は変えない。
- Risks: 方式Aは、シミュレーターで誤った結果を返す報告がある。自動テストでは判定の部品を偽物にし、方式Aは実機でだけ測る。
- 上の1行書きから足したのは3つ（タスク7.2）。`judge`は判定して、記録に書く形（`SkyJudgeOutcome.judged`）で版を添えて返す（`SkyPhotoClassifying`の拡張）。`SkyVerdictThresholds`は屋内・書類・空の面積・保留・高信頼度の線を持つ（高信頼度の線が`nil`なら高信頼度を出さない。出荷版の設定には、2026-12-23にタスク18.3で0.70を入れた）。`SkyPhotoClassifierAssembly`は採った形で組む部品。規則の実装は`SkyCombinedVerdictPolicy`。
- 組み方の決め事（タスク7.2）。①屋内・書類のラベルが端末に無いときの版は、実際に使った方式（`skyCoverage`・revisionなし）と書く。②部品と版のrevisionは1つの値から作る。屋内・書類のラベルがあるかは、1枚の結果でなく端末のラベルの一覧で決め、無ければ方式Aの部品を組まない。③使えないrevisionは黙って面積だけにせず、エラーを投げる。
- 規則の見直し（2026-12-16・利用者の決定・タスク17.7）。振り分けの順は、①屋内・書類のラベルが線以上なら非該当、②空・雲のラベルが線未満なら非該当、③空の面積が線以上なら空、④残りは保留。線の型（`SkyVerdictThresholds`）の`hold`は、保留だけでなく空にも使う線になった（名前は変えない）。面積だけの形（`coverageOnly`）は変えない。試作の数え方（`SkyLabPoCEvaluator.holdOutcome`）は、測った数字の記録なので元の順のまま残す。違うのは、面積だけが届いた写真を試作は空・出荷版は非該当とする所だけで、テストで固定する。
- 見直しの後の限り。屋内・書類のラベルはあるのに空・雲のラベルが1つも無い端末があれば、組み合わせの形のまま、どの写真も非該当になる（見直しの前は、面積で空が出た）。測った端末（iOS 27.2.1）には、Revision1・2とも両方のラベルがあった。そういう端末があるかは確かめておらず、その場合の扱いは決めていない。

### PhotoKitの窓口（`Services/SkyPhotoLibraryGateway.swift`・`Services/PhotoKitSkyLibrary.swift`）— 1.1, 2.7〜2.9, 4.4, 5.10, 6.1〜6.3, 6.6, 7.11, 8.1〜8.16, 8.21, 8.23, 9.2〜9.4, 10.9, 12.8

- すべてのメソッドは、まず`authorizationStatus(for: .readWrite)`を読む。全写真でなければ、PhotoKitを呼ばずに`permissionInsufficient`を返す（4.4）。許可を求めるのは`requestFullAccess`だけ。
- 値の型だけを返し、`PHAsset`・`PHAssetCollection`・位置情報を外に出さない（2.8）。
- 写真を消す・アルバムを消す・写真を作るメソッドを持たない（8.14・9.4）。Inbound: スキャン・出口・係・PoC（P0）。External: PhotoKit（P0）。

```swift
protocol SkyLibraryPermissionProviding: Sendable {
    func currentStatus() -> SkyLibraryAuthorization                  // OS の画面を出さずに読む
    func requestFullAccess() async -> SkyLibraryAuthorization         // 説明の「続ける」からだけ（4.2・4.3）
}
struct SkyScanScope: Equatable, Sendable {                            // 型と値は「設定の値」の節（D1・D2・D3・D19）
    var includesLivePhotos: Bool; var excludesScreenshots: Bool; var createdOnOrAfter: Date?; var maximumCount: Int?
    var includesHiddenPhotos: Bool; var includesComputerSyncedPhotos: Bool; var includesNonRepresentativeBurstPhotos: Bool   // D19（タスク7.3で足した）
}
enum SkyImageFetchOutcome: Sendable { case image(SkyClassificationImage), inCloudOnly, failed(SkyAlbumError) }
protocol SkyPhotoLibraryReading: Sendable {
    func scanTargets(scope: SkyScanScope) async throws -> [SkyPhotoID]          // 静止画を新しい順に（2.7）
    func existingIDs(among ids: Set<SkyPhotoID>) async throws -> Set<SkyPhotoID> // 今もある写真（9.9・10.12）
    func modificationDates(of ids: Set<SkyPhotoID>) async throws -> [SkyPhotoID: Date] // 今の編集日時（10.9・タスク21.5）。無い写真・日時の無い写真は入れない
    func classificationImage(for id: SkyPhotoID, longSide: Int, acceptsDegraded: Bool) async -> SkyImageFetchOutcome
    func thumbnail(for id: SkyPhotoID, pixelSize: CGSize) async -> UIImage?     // メモリの上だけ（7.11）
}
struct SkyChangeToken: Equatable, Sendable { let archived: Data }              // NSSecureCoding で固めた印
struct SkySelfWriteWindow: Equatable, Sendable { let before: SkyChangeToken; let after: SkyChangeToken; let ids: Set<SkyPhotoID> }
struct SkyLibraryChanges: Equatable, Sendable {
    let inserted: Set<SkyPhotoID>; let updated: Set<SkyPhotoID>; let deleted: Set<SkyPhotoID>
    let changedAlbums: Set<SkyAlbumID>
    let updatedInsideSelfWrites: Set<SkyPhotoID>   // 書き込みの窓の中の更新（10.11）
    let latestToken: SkyChangeToken
}
protocol SkyPhotoChangeHistoryReading: Sendable {
    func currentToken() async throws -> SkyChangeToken
    /// 期限切れ・詳細なしは SkyAlbumError.historyUnavailable
    /// タスク19.1で足した（タスク8.5は currentToken だけを作った）
    func changes(since token: SkyChangeToken, selfWrites: [SkySelfWriteWindow]) async throws -> SkyLibraryChanges
}
struct SkyAlbumSnapshot: Equatable, Sendable { let id: SkyAlbumID; let title: String; let memberIDs: Set<SkyPhotoID> }
struct SkyAlbumSummary: Equatable, Sendable { let id: SkyAlbumID; let title: String; let photoCount: Int }
protocol SkyAlbumAccessing: Sendable {
    func album(id: SkyAlbumID) async throws -> SkyAlbumSnapshot?      // nil はライブラリに無い（8.8）
    func albums(titled title: String) async throws -> [SkyAlbumSummary]
    func createAlbum(titled title: String) async throws -> SkyAlbumID
    /// 1 回の変更で加える。成功なら全部、失敗なら何も加わらない
    func add(_ ids: [SkyPhotoID], to album: SkyAlbumID) async throws -> SkySelfWriteWindow
    func remove(_ ids: [SkyPhotoID], from album: SkyAlbumID) async throws -> SkySelfWriteWindow
}
```

- 取得では`includeAssetSourceTypes`を明示する。SDKのヘッダーでは既定が「なし」で、そのときは問い合わせの種類から推し量られる（`fetchAssets(with:)`は自分のライブラリ）。非表示の写真とバーストの残りも既定では入らないが、既定に頼らず範囲の値をそのまま写す（D19）。iCloud共有写真ライブラリの写真がどの種類で返るかは未確認で、段階1の実機の確かめで見る（2.9・D19）。
- `classificationImage`は`isNetworkAccessAllowed=false`で取る。端末に無ければ`inCloudOnly`、取れなければ`failed`（6.2・6.3）。`acceptsDegraded`が真なら、まず長辺768を高画質で頼み、端末に無いときだけ縮小版を使う（D14）。画像の値（`SkyClassificationImage`）に、写真の編集日時（`modificationDate: Date?`）を付ける。画像を頼む前に手に入れた`PHAsset`から取るので、画像より前の値になり、間の編集を見落とさない（10.9・タスク21.5）。
- `modificationDates(of:)`は、`existingIDs`と同じ条件で取り出す。渡した写真が空ならPhotoKitを呼ばない。全写真の許可でなければ投げ、空の結果に直さない（タスク21.5）。
- 名前での検索は、IDが無いときに同じ名前を見つけるためだけに使う（8.6）。名前の一致だけでは使わない（8.4）。
- PhotoKitのエラーは`SkyPhotoKitFailure`に直してから返す。状態を読む関数は差し替えられる形にし、門のテストで使う（P10）。
- 門は`SkyPhotoKitGate`（タスク8.1で足した）。PhotoKitを呼ぶ側をしまい込み、呼ばれるたびに許可を読んで、全写真の許可のときだけ`callPhotoKit`の閉じた処理の中で渡す。8.2〜8.5の操作は、この中でPhotoKitを呼ぶ。本物の許可の口は`PhotoKitSkyLibraryPermission`で、`authorizationStatus(for: .readWrite)`で読む（引数の無い読み方は、限定アクセスでも全写真の許可を返す）。
- 読む操作の決め事（タスク8.2）。①今もある写真の確かめには、スキャンの範囲を掛けない（非表示・バーストの残り・3つの取り出す元を全部入れる）。ただし、非表示の写真は返るとは限らない（下の「非表示の写真の扱い」）。②スクリーンショットとLive Photoは取り出した行の細かい種類で外し、枚数の上限は外した後に数える（`fetchLimit`は使わない。述語は公式の頁の表にあるキーだけで組む）。③本物のPhotoKitを呼ぶ側はファイルの外から作れず、外へ出すのは組み立ての口が門で包んだ読み手だけ。④読み手は門のエラーを空の集合へ直さず、そのまま投げる（空の集合は「全部消えた」の意味になる）。
- 画像を取り出す決め事（タスク8.3）。①縮小版の印は、どちらの段で取れたかで付ける（`PHImageResultIsDegradedKey`は「後でもっと良い画像が届く」の意味で、試作の実機では速い形式の約120pxの画像に付かなかった）。②縮小版の段へ行くのは、高画質の段が「端末に無い」（inCloud）で、縮小版を許すときだけ。エラー・取り消し・画像が無いだけでは行かない。inCloudはエラーより先に見る。画像とエラーが一緒なら失敗にする（試作と同じ順）。③門のエラーは、判定用の画像では`failed(permissionInsufficient(読んだ状態))`、縮小画像ではnilにする。④縮小画像も通信せず、同じ順で頼み、縮小版はいつも許す。形は枠を埋める形（aspectFill）で、大きさは目安（resizeModeのfast）。⑤写真は今もある写真と同じ条件で探し、無ければ`loadFailed(.other)`かnil。取り出しの失敗は`SkyAlbumError.loadFailed`で、PhotoKitのエラーの種類を持つ。⑥1回の頼みの返事を30秒待っても来なければ、`loadFailed(.other)`にする（時間切れを付けるのは2026-12-27の利用者の決定。長さはClaudeが決め、測っていない）。写真は未処理になり、次の回にまた試す。
- アルバムの操作の決め事（タスク8.4）。①専用アルバムとして扱うのは通常のアルバム（`.album`・`.albumRegular`）だけ。名前で探すときは取り出す引数で絞り、行を受ける関数でも種類を見る（IDでの取得は種類を識別子から推し量るので、IDで読む側も見る。アプリの作ったアルバムがこの種類で返ることは、タスク8.5の実機で見る）。②名前は文字列の完全一致（合成済みと分解済みは同じ、大文字と小文字・全角と半角・前後の空白は別）で、述語に名前を渡さない。同じ名前は全部返す。名前がnilなら一致させず、画面には空の文字列で出す。名前は伏せない（14.6の一覧に無い。ログに補間しないのは呼び手）。③中身と枚数は今もある写真と同じ条件で取り出す（非表示も頼む・`estimatedAssetCount`は使わない・静止画に絞らない）。写真アプリの見た目の枚数とずれうる。非表示の写真が返るかは、今もある写真と同じ（下の「非表示の写真の扱い」）。④作るときは1回の変更に作成だけを入れ、同じ名前があっても止めない。PhotoKitのエラーは門の処理の中で`createFailed`（PhotoKitのエラーの種類つき）に直し、仮の印が無い・空なら`createFailed(.other)`。頼み直さない。⑤門のエラーはnil・空の配列・`createFailed`に直さない。
- 非表示の写真の扱い（2026-12-08に説明を直した。動きは変えないと、案で利用者が承認した）。iOS 16から、非表示のアルバムを見るには認証が要る。この設定は初めからオン。オンの間は、`includeHiddenAssets`が`true`でも、OSは非表示の写真を返さない（公式の頁は[`PHAsset.isHidden`](https://developer.apple.com/documentation/photos/phasset/ishidden)）。そのため初期設定の端末では、非表示にした写真は、取り出しでは消えた写真と同じに見える。開いたときの比較で、追加済みは記録から取り除き、除外は記録に残して件数にだけ出さない（9.15・R12・タスク18.2）。追加済みのほうは、iOS 27.0のシミュレーターで1回見た。除外のほうは、偽物の写真ライブラリのテストで見ただけである。`true`は、認証をオフにした端末で効くので残す。取り出しの結果だけでは、非表示と削除を見分けられない。変更履歴では、消したときだけ「消えた」が出て、非表示にしたときは「更新」だけが出た（iPad・写真1枚・各1回。タスク18.2）。利用者に見える代償が1つ残る（読んだだけの見込み）。追加済みの写真は、非表示を戻すと候補に出る（アルバムには入ったまま）。確定し直すまで、アプリからは外せない（今のまま・9.9）。除外の写真は、非表示を戻しても除外のままにすると、2026-12-25に利用者が決めた（9.15・9.16・D16。下のR12）。
- 書き込みの決め事（タスク8.5）。①直前の印→書く→直後の印の3手は、1回の門の処理の中で行う。印を読むのもPhotoKitの呼び出しに数える。②加えるとき、頼んだ写真のどれかがライブラリに無ければ、書かずに`addFailed(.other)`。頼む写真が空なら、書かずに印だけ読む。③外すとき、無い写真はもう外れている扱いにする。全部無ければ書かない。④アルバムはIDで読む規則（8.4の①）と同じに取り出し、無ければ`albumMissing`。頼む前に編集できるかを見て（ヘッダーでは、許さない変更は例外になる）、できなければ`addFailed(.other)`か`removeFailed(.other)`。⑤PhotoKitのエラーは門の処理の中で`addFailed`・`removeFailed`（PhotoKitのエラーの種類つき）に直し、頼み直さない（8.19）。⑥直前の印が読めなければ、書かずに`historyUnavailable`。直後の印が読めないのは書けた後で、同じ`historyUnavailable`を返す（この語の「全件の突き合わせへ」の意味と重なるので、出口の`deliver`は中身を読み直し、加えようとした写真のうち入っていた写真を届いたとする・タスク12.2）。⑦窓の写真（`ids`）は、頼んだ写真の集合。
- 先頭に入れる決め事（8.23・2026-12-18の利用者の決定。案で利用者が承認した）。①並びは、写真ライブラリに触れない規則（`SkyAlbumWriteRules`）で決める。入力はアルバムの今の並びと頼まれた並び、出力は「書かない」「後ろに足す」「先頭に差し込む」のどれかと、その写真の並び。もうある写真はこの規則で外し、本番では差し込ませない（数が合わない・もうある写真を渡すと、Swiftの`catch`に来ない例外で落ちうるため）。頼まれた並びの重なりは1つにする。②アルバムの今の中身は、加える操作と同じ門の処理の中で、述語と並べ替えを付けずに取る（位置の数え始めをアルバムの先頭にそろえるため。非表示の写真の頼み方は、今もある写真と同じにする）。③中身が空なら、今の`addAssets`のまま（空のアルバムへ数千枚を入れる道は実機で確かめ済み）。中身があれば、取った中身を渡して変更の頼みを作り（`PHAssetCollectionChangeRequest(for:assets:)`）、`insertAssets`で位置`0..<n`に、頼まれた並び（新しい順）のまま差し込む。差し込む写真が残らなければ、変更を頼まない。中身があっても、アルバムが並べ替え（`rearrangeContent`）を許さなければ、後ろに足す（2026-12-20の利用者の決定。SDKのヘッダーは`insertAssets`で要る許しを書いていないので、試作と同じく、加えると並べ替えの両方を見る）。④窓口の口（`add`）・書き込みの窓・出口の流れは変えない。⑤Appleの文書に、`addAssets`で入る位置と、もうある写真を差し込んだときの動きは書かれていない。そのため、実装の前に段階0の試作の「並びの手」を門にする（「段階0の試作」の節）。
- 先頭に入れる決め事の限り。本物の並びは単体テストでは見られない（試作と実機だけ）。数千枚を一度に先頭へ差し込む重さは未確認で、実機の確かめに回す。iCloud写真での並びの同期は見ない。写真アプリの並べ替えがカスタム順でないときは、並びの違いは見えない（iOS 27のアルバムのメニューに並べ替えは無かった）。
- 変更履歴を読む決め事（タスク19.1・2026-12-24の利用者の決定。案で利用者が承認した）。①PhotoKitを呼ぶ側（`SkyPhotoKitChangeHistoryBackend`）は、印から後の変更を、返った順のまま値の型（`SkyChangeHistoryEntry`）に写すだけにする。件の詳細が取れなければ、その件を`nil`にして飛ばさない。②読み手は門の処理の中で1回だけ読み、写真ライブラリに触れない規則（`SkyChangeHistoryMerge`）で差分に畳む。頼み直さない。門のエラーはそのまま投げる。③期限切れ・詳細なし（1件でも）・印を戻せない・件の印を固められない・知らない印は、全体を`historyUnavailable`にする（全件の突き合わせへ・6.5）。④窓が覆うのは、直前の印の件の次の件から直後の印の件までで、窓の写真の更新だけ。直前の印が渡された印と同じなら、列の最初の件から覆う。直後の印より後の件は覆わない。窓の端が列に見つからない窓は使わず、前後が同じ印の窓は何も覆わない（迷う端は判定し直す側に倒す）。⑤窓の中と外の両方で更新された写真は`updated`だけに入れる。⑥足された・消えたは順番で打ち消さずにそのまま返す（読むのはタスク19.2）。アルバムは、足された・更新された・消えたの全部。⑦`latestToken`は列の最後の件の印で、列が空なら渡された印。

### 端末の記録（`Persistence/SkyAlbumRecordStore.swift`）— 2.2, 3.7, 3.9, 5.7, 7.8, 10.13, 12.7, 12.9, 14.1, 14.2

- 置き場は`Application Support/SkyAlbum/`。バックアップから外す印を、開いたときと保存のたびに、フォルダと中のファイルへ付ける（10.13）。付けられなくても投げない（保存は済んでいるため。次の保存で付け直す）。
- 1回の`commit`は、全部が反映されるか何も反映されない（5.7）。保存は裏の文脈で行い、メインスレッドを使わない（10.16）。
- 読めないときは上書きせず`storeUnreadable`を返す。利用者に記録の消去を選ばせる（P9）。記録の係は置き場を開かないまま作り、初めて使うとき、文脈の列の中で開く（開けなかったことは覚えず、次に使うときにまた開いてみる）。開く前に、主のファイルが0バイトのときと、主のファイルが無いのに付属のファイルが残るときは、開かないで`storeUnreadable`を返す（SQLiteが黙って空の記録として作り直すため・タスク9.2）。上書きしないのはファイルの単位で、開けるが1行だけ戻せない記録は、読むときだけ止まる（利用者の決定・タスク9.2）。
- 書き込みの失敗が空き容量の不足なら`storageFull`を返す（12.7）。空き容量を前もって測るAPIは使わない（P14）。見分け方は、SQLiteの「いっぱい」（`SQLITE_FULL`）・`fileWriteOutOfSpace`・`ENOSPC`の3つの印を、奥のエラーまでたどって見る。開くときの失敗にも同じ見分け方を使い、空き容量の不足を`storeUnreadable`と言わない（消去を勧めないため）。書き手はスキャン・出口・係だけで、どれも`commit`を通す。
- 消去は、文脈を空にし、置き場を外してからフォルダごと消す（開いたまま消すと、SQLiteが「開いたまま消された」と記録する）。読めない記録でも消せ、消した後も同じ係で使える。消せなければ`saveFailed`。容量の目安は、開かずにフォルダの中のファイルの大きさ（`fileSizeKey`）を足す。

```swift
struct SkyAlbumSettings: Equatable, Sendable { var isEnabled: Bool; var isAutoAddEnabled: Bool }   // どちらも既定 false（3.2・11.1）
struct SkyAlbumStoreState: Equatable, Sendable {
    var settings: SkyAlbumSettings; var albumID: SkyAlbumID?; var changeToken: SkyChangeToken?
    var pendingSelfWrites: [SkySelfWriteWindow]; var initialScanCompleted: Bool; var lastSeenAuthorization: SkyLibraryAuthorization?
}
struct SkyRecordBatch: Sendable { var upserts: [SkyPhotoRecord]; var removals: Set<SkyPhotoID>; var state: SkyAlbumStoreState? }
enum SkyRecordFilter: Sendable { case all, reviewCandidates, added, excluded, pending, ids(Set<SkyPhotoID>) }
struct SkyRecordCounts: Equatable, Sendable { var sky, hold, nonSky, awaitingReview, added, autoAdded, excluded: Int; var pending: [SkyPendingReason: Int] }
protocol SkyAlbumRecordStoring: Sendable {
    func loadState() async throws -> SkyAlbumStoreState
    func records(_ filter: SkyRecordFilter) async throws -> [SkyPhotoRecord]
    func counts(omitting unreachable: Set<SkyPhotoID>) async throws -> SkyRecordCounts   // 取れない除外を外して数える（9.15・タスク18.2）
    func commit(_ batch: SkyRecordBatch) async throws
    func eraseAll() async throws          // 記録・アルバムID・印を消す（3.9）
    func storageBytes() async -> Int64    // 置き場のファイルの大きさの合計（12.9）
    func storeExists() async -> Bool       // 置き場があるか（開かずに見る・タスク14.2）
}
```

- タスク9.1で作った口は`loadState`・`records`・`commit`の3つ。`eraseAll`と`storageBytes`は9.2で足した。`counts`はタスク14.1で足した。`storeExists`と、状態の行の`lastSeenAuthorization`はタスク14.2で足した。`SkyRecordFilter`も9.1では`all`と`ids`だけで、残りは使うタスクで足す。
- 件数の数え方（タスク14.1）：`sky`・`hold`・`nonSky`は判定済みの区分ごと（アルバムとの関係と判定の版によらない）。`awaitingReview`は確認の一覧の規則（R1の`reviewList`）と同じ絞り方。`added`は追加済みの全部（自動も含む）、`autoAdded`はそのうち自動。`excluded`は除外。`pending`は未処理の理由ごとで、1件以上の理由だけを入れる。状態の行は見ない。渡された写真（今は取れない除外）のうち、関係が除外の記録だけを、記録ごと外してから数える（どの数にも残さない。渡されても除外でない記録は数える・9.15・タスク18.2）。数え方は`SkyRecordCounts(tallying:omitting:)`の1か所で、偽物も同じ関数で数える。本物は全部の行を値の型に戻してから数え、1行でも戻せなければ`storeUnreadable`（`records`と同じ。飛ばして数えない）。
- 最後に読んだ許可の状態（タスク14.2）は、起動をまたいで許可の状態が変わったかを比べる基準。省ける文字の属性で、まだ読んでいなければ無い。知らない文字列は「まだ読んでいない」と見なさず、`storeUnreadable`を投げる（黙って基準が消えないため）。`storeExists`は、開かずにフォルダがあるかを見る。読む・数える・書くとフォルダができ、消去で無くなる（容量の目安を数えても、できない）。使ったことのない端末で、起動・復帰のたびと画面を開いたとき（タスク15.1の問7）に、空の置き場を作らないための口（置き場を開かないのは利用者の決定）
- 本物は`CoreDataSkyAlbumRecordStore(directory:model:sqlitePragmas:)`（置き場は`SkyAlbumRecordFiles.defaultDirectory`を渡す。`model`と`sqlitePragmas`はテストだけが渡す）。口の外に、置き場を外すだけの`close()`を持つ（テストの後片付けで使う・タスク9.2）。
- `commit`の決め事（タスク9.1）：同じ識別子が重なれば後ろのものを使い、取り除く写真は書き換えより優先する（記録に無い写真は何もしない）。状態を渡さなければ状態の行を変えない。`records`は写真の識別子の順に返す。知らない値と戻せない書き込みの窓の一覧は、飛ばさず既定の値にもせず`storeUnreadable`にする（変更履歴の印のバイトは中身を確かめない）。状態の行が2つ以上なら、`loadState`と、状態を渡した`commit`は`storeUnreadable`にする（`commit`は`saveFailed`のほかに`storeUnreadable`も投げうる。`records`と、状態を渡さない`commit`は状態の行を見ない）。Core Dataのエラーは中身を捨てて`saveFailed`にする（検証のエラーは落ちた行＝写真の識別子を抱えるため・14.3・14.6）。

### スキャン（`Services/SkyPhotoScanner.swift`）— 2.1, 2.2, 4.12, 5.4〜5.10, 6.1〜6.6, 12.1〜12.4, 12.7, 12.8

- 読み取りの口だけを持ち、アルバムと写真のどちらにも書かない（5.10）。
- 同時に判定する数と、まとめて保存する数は`SkyScanPolicy`で決める（12.2・D15）。端末の状態の知らせを受けたら、一時停止か停止にする（12.3・12.4）。
- 対象は`SkyAlbumRules`の`scanTargets`・`rescanTargets`・`diffPlan`が決める。スキャンは対象を選ばない。
- 止まった時点までに判定した写真は、すべて記録に残す。再スキャンの結果は`mergeJudgement`で合わせ、除外と追加済みを変えない（10.8）。
- `newPhotos`は、段階1の「新しい写真を判定」の操作（D9・5.14・5.15）。対象は`scanTargets`で決める。見つかった写真は確認待ちに置き、自動追加の対象にしない（R9）。計測の`kind`は`new_photos`。

```swift
enum SkyScanKind: String, Sendable, CaseIterable { case initial, newPhotos, diff, rescan }   // 型の置き場は共通の型のファイル（タスク13.1）
struct SkyScanPolicy: Equatable, Sendable { var maxConcurrent: Int; var commitEvery: Int; var acceptsDegraded: Bool }   // 型の置き場は設定のファイル（タスク7.3）
enum SkyScanPhase: Equatable, Sendable { case running, pausedByUser, pausedThermal, completed, stopped(SkyAlbumError?) }
struct SkyScanProgress: Equatable, Sendable {
    var kind: SkyScanKind; var total: Int; var judged: Int; var sky: Int; var hold: Int; var nonSky: Int
    var pending: [SkyPendingReason: Int]; var phase: SkyScanPhase
}
actor SkyPhotoScanner {
    init(reader: SkyPhotoLibraryReading, makeClassifier: @escaping @Sendable () throws -> any SkyPhotoClassifying,
         store: SkyAlbumRecordStoring, conditions: SkyDeviceConditionsProviding, policy: SkyScanPolicy,
         now: @escaping @Sendable () -> Date = { Date() })   // 判定を組む口を受ける（本番の組み立てが使う・タスク15.1）。作るときは組まない
    init(reader: SkyPhotoLibraryReading, classifier: SkyPhotoClassifying, store: SkyAlbumRecordStoring,
         conditions: SkyDeviceConditionsProviding, policy: SkyScanPolicy, now: @escaping @Sendable () -> Date = { Date() })   // 組んだ判定を渡す口（テスト）
    func classifierVersion() throws -> SkyClassifierVersion   // 判定の版（外からは async throws）。まだ組んでいなければ組む（タスク15.1）
    func start(kind: SkyScanKind, targets: [SkyPhotoID]) -> AsyncStream<SkyScanProgress>
    func pause(); func stop()
}
```

- タスク11.2で作ったのは、`SkyScanPhase`の`running`・`completed`・`stopped`と、`SkyScanProgress`と、`init(reader:classifier:store:policy:now:)`・`start`まで。タスク11.4で、`init`に`conditions`を足し、`pause`・`stop`と`pausedByUser`・`pausedThermal`を足した。`resume`は置かない（空の形も置かない。2026-12-01の利用者の決定）。タスク11.3では口の形を変えていない。`pending`は、この回の結果から理由ごとに数え、1件以上の理由だけを入れる（判定済みの記録のまま残った写真も、この回の未処理として数える。タスク11.3）。完了のときは`judged`と`pending`の合計が`total`になる。`judged`・`sky`・`hold`・`nonSky`は、判定できて保存した写真だけを数える。`now`は記録を書き換える時刻を読む時計で（`mergeJudgement`の`at`に渡す）、テストでは止まった時計を渡す。
- `start`は、渡された対象を`commitEvery`枚ずつの窓に分け、窓の中は`maxConcurrent`枚まで同時に判定する。窓の全部の写真に結果（判定済みか未処理）が付く。窓を判定し終えた直後に、その窓の全部の写真の記録を`records(.ids)`で1回読み、`mergeJudgement`で合わせる。判定済みの記録に未処理が来た写真は書かない（規則が記録をそのまま返すので、同じ記録を書き直さない）。書かない条件は「結果が未処理で、今の記録が判定済み」で決め、記録の等しさでは決めない（判定し直して同じ結果になった記録は書く）。未処理→未処理は書き（理由と時刻が今のものになる）、記録の無い写真の未処理は新しい未処理の記録として書く。書く記録があれば1回`commit`する（書く記録が無い窓は保存しないが、記録は読む。タスク11.3）。窓を終えるたびに`running`を流し（保存の無い窓でも流す）、渡された並びを1回回し終えたら`completed`を流す（対象を選び直さない）。記録を読めない・保存できないときは、その場で`stopped(そのエラー)`を流して終え、その窓は数えない（本機能のエラーでないものは`storeUnreadable`・`saveFailed`に直す）。保存に失敗した窓の判定は残らず、次に判定し直す（上の「止まった時点までに判定した写真は、すべて記録に残す」は、タスク11.4の止め方の決め事）。
- 取り出せない写真と判定器が投げた写真は、理由を付けた未処理にして、ほかの写真の判定を続ける（6.2・6.3・タスク11.3）。端末に無いは`iCloudOnly`、そのほかの取り出しの失敗（`loadFailed`のどの種類も）は`loadFailed`、判定器が投げたときも`loadFailed`（今の4つの理由に判定の失敗は無い。2026-12-01の利用者の決定）。理由の写し方は、利用者が承認した案に入っていた。許可の不足は`permissionChanged`にし、その1枚に気づいたら止める（4.12・タスク11.4。タスク11.3の案では、止めずに続けていた）。PhotoKitの中断（`operationInterrupted`）は`loadFailed`のまま（Claudeが決めた）。`interrupted`は、止める知らせの時点で判定中だった写真だけに使う（タスク11.4で使い始めた）。
- 始め方（タスク11.4・利用者が承認した案）：`start`の中で同期に「走っている」の印を立て、すでに走っていれば、2つ目の流れは何も流さずにすぐ閉じる。先に`events()`で流れを取り、その後で`thermal`を読む（タスク11.1の決まり）。どの道で終わっても知らせを読むのをやめ（受け取りが外れる）、印を下ろしてから進み具合の流れを閉じる。低電力の知らせでは何もしない（12.5・12.6は係の持ち分）。
- 温度の一時停止（12.4・利用者が承認した案）：走っている間に「高い」が来たら、新しい写真を始めない。判定中の写真は終わるまで待ち、判定済みにする（一時停止は止まったでないので、`interrupted`にしない）。その窓のここまでを、いつもの窓と同じ形で保存して数え、`running`を流さずに`pausedThermal`だけを流して待つ。「ふつう」に戻ったら、同じ並びの残りから続ける（数も続く。残りは`commitEvery`枚ずつの窓に分け直す）。始めから高いときは、1枚も取り出さずに`pausedThermal`を1回流して待つ（Claudeが決めた）。一時停止の保存で読めない・保存できないときは、そのエラーで止める（Claudeが決めた）。走っている間の「ふつう」と、一時停止中に重ねて来た「高い」は何もしない（Claudeが決めた）。
- 止め方（利用者が承認した案）：係の`pause()`・`stop()`（背面＝D11・OFF）、メモリの警告、許可の低下、進み具合の流れの手放し（`onTermination`が`.cancelled`のときだけ）で止める。新しい写真を始めない。取り消すのは判定の子の処理（取り出しと判定）だけで、保存の道筋は取り消さない。窓口と判定は取り消しを見ないので、子の処理が返るのを待ってから進む。最後の段階は、`pause()`なら`pausedByUser`、許可の低下なら`stopped(.permissionInsufficient(その状態))`、メモリの警告・`stop()`・手放しなら`stopped(nil)`、止めるときの読み・保存の失敗ならそのエラー（空き容量の不足もここ・12.7）。`interrupted`の写真は、この回の`pending`に数える（書かなかった写真も数える）。温度の一時停止中の`pause()`は`pausedByUser`、ほかの止める知らせは`stopped(nil)`で閉じる。走っていないときの`pause()`・`stop()`は何もしない（ここまでの3つはClaudeが決めた）。
- 細部（Claudeが決めた）：走りごとの印（鍵つき）が、止める理由・温度・判定中の写真を持つ。判定の子の処理は子の中で作る`Task`にし、止める知らせから、その場で取り消す。始めた印が付いていれば、取り出しの前の写真も判定中に数える。止める知らせは最初の1つだけを使う。止める知らせと温度は、新しい窓を始める前と、窓を保存し終えた後に見る。そのため、最後の窓を保存し終えた直後の`pause()`は、`completed`でなく`pausedByUser`になる。温度は、残りがあるときだけ一時停止にする。1枚も始めなかった窓は、読まずに頭へ戻る。
- 判定を遅らせる作り（タスク15.1・10.16）：判定の部品は、作るときにVisionのラベル一覧を読んで投げうる。そこでスキャンは作るときに組まず、組む口だけを持つ。初めて版を聞かれたときに、スキャンのactorの上（メインの外）で組む。組めたら覚えて2回目からは組まず、組めなかったら覚えない（次に聞かれたら組み直す。タスク15.1の問1で利用者が決めた）。部品のエラーは、新しい種類の`classifierUnavailable`に直す。判定を渡して作る今の口は残し、テストの作り方は変えない。問1のほかは、案で利用者が承認した。対象を決める版と記録に付く版を1つの判定から取ることは、今までの決まりのまま。Claudeが決めたのは次の3つ。版の口を`classifierVersion()`（actorの中では同期の`throws`）に替えた。組む間に`await`を挟まない（同時に2回組まない）。まだ組んでいないのに始めたときもそこで組み、組めなければ走っている印と端末の状態の流れを取らずに`stopped(classifierUnavailable)`を1つ流して閉じる（係はいつも先に版を聞くので係の道では起きない。スキャンを直接呼ぶ口の守り）。

### 規則（`Services/SkyAlbumRules.swift`）— 5.8, 5.9, 6.5, 6.7, 7.5, 7.6, 7.9, 7.10, 8.8, 8.9, 8.11, 8.17, 9.6〜9.14, 10.2, 10.3, 10.5〜10.12, 11.3〜11.7

```swift
enum SkyAlbumObservation: Equatable, Sendable { case unreadable, missing, present(SkyAlbumSnapshot) }   // 9.13・9.14・8.8
struct SkyReconcileResult: Equatable, Sendable { let newlyExcluded: Set<SkyPhotoID>; let vanished: Set<SkyPhotoID> }
struct SkyApplyPlan: Equatable, Sendable { let toAdd: [SkyPhotoID]; let toExclude: Set<SkyPhotoID> }
struct SkyDiffPlan: Equatable, Sendable { let toJudge: [SkyPhotoID]; let toMark: [SkyPhotoRecord]; let toRemove: Set<SkyPhotoID>; let shouldReconcile: Bool }   // toMark は 2026-12-24 に足した（タスク19.2）
typealias SkyRecordIndex = [SkyPhotoID: SkyPhotoRecord]
enum SkyAlbumRules {
    static func scanTargets(library: [SkyPhotoID], records: SkyRecordIndex, version: SkyClassifierVersion) -> [SkyPhotoID]
    static func rescanTargets(library: [SkyPhotoID], records: SkyRecordIndex, version: SkyClassifierVersion) -> [SkyPhotoID]
    /// スキャンの範囲に、ほかの版で判定した写真が 1 枚以上あるか（10.7 の知らせの元・タスク15.5）
    static func hasOtherVersion(library: [SkyPhotoID], records: SkyRecordIndex, version: SkyClassifierVersion) -> Bool
    static func mergeJudgement(_ outcome: SkyJudgeOutcome, modificationDate: Date?, for id: SkyPhotoID, in records: SkyRecordIndex, at date: Date) -> SkyPhotoRecord   // modificationDate はタスク21.5で足す
    static func modificationDateTargets(_ changes: SkyLibraryChanges, library: [SkyPhotoID], records: SkyRecordIndex, version: SkyClassifierVersion) -> Set<SkyPhotoID>   // 編集日時を読む写真（タスク21.5で足す）
    static func reviewList(_ records: [SkyPhotoRecord]) -> (sky: [SkyPhotoRecord], hold: [SkyPhotoRecord])
    static func applyPlan(_ records: [SkyPhotoRecord]) -> SkyApplyPlan
    static func applyResult(_ plan: SkyApplyPlan, delivered: Set<SkyPhotoID>, automatically: Bool, records: SkyRecordIndex, at date: Date) -> [SkyPhotoRecord]
    static func reconcile(added: Set<SkyPhotoID>, album: SkyAlbumObservation, existing: Set<SkyPhotoID>) -> SkyReconcileResult
    static func diffPlan(_ changes: SkyLibraryChanges, library: [SkyPhotoID], existing: Set<SkyPhotoID>, modificationDates: [SkyPhotoID: Date], records: SkyRecordIndex, version: SkyClassifierVersion, at date: Date) -> SkyDiffPlan   // library と date は 2026-12-24 に足した（タスク19.2）。existing は 2026-12-25 に足した（タスク18.2）
    static func fullResyncPlan(library: [SkyPhotoID], existing: Set<SkyPhotoID>, records: SkyRecordIndex, version: SkyClassifierVersion, at date: Date) -> SkyDiffPlan   // library を並びにし、existing を足した（2026-12-24・タスク19.3）。date は 2026-12-25 に足した（タスク18.2）
    static func autoAddPlan(_ judged: [SkyPhotoRecord], kind: SkyScanKind, settings: SkyAlbumSettings,
                            configuration: SkyAlbumConfiguration, builtVersion: SkyClassifierVersion?,
                            album: SkyAlbumObservation) -> [SkyPhotoID]   // builtVersion は 2026-12-23 に足した（タスク21.1）
    static func restore(_ record: SkyPhotoRecord, at date: Date) -> SkyPhotoRecord
    /// 作り直しの後。前の追加済みでライブラリに残るものを確認待ちに戻す（D7・8.22）
    static func afterRecreate(_ records: [SkyPhotoRecord], existing: Set<SkyPhotoID>, at date: Date) -> [SkyPhotoRecord]
}
```

**Invariants（テストで確かめる規則）**

- R1: 除外の写真は、`reviewList`と`autoAddPlan`のどちらにも出ない（7.10・9.8・11.5）。`reviewList`が出すのは、`membership`が無しの写真のうち、判定が空か保留のものだけ。追加済みの写真も出さない（9.1の一覧に出る。2026-11-28の利用者の決定・タスク10.4）。非該当と未処理も出さない。`reviewChoice`・判定の版・`needsRejudge`では絞らず、記録は書き換えずに渡された並びのまま返す（タスク10.4）。
- R2: `reconcile`は、`unreadable`と`missing`のとき何も返さない（4.13・9.13・9.14）。`newlyExcluded`と`vanished`を空にし、どちらのときも`added`と`existing`を見ない（見つからないときも、消えた写真を返さない。取り除くのは、読めたときの比べ方（R4）と差分スキャン（10.12）。読めないときは`existingIDs`も投げるので、呼ぶ側が空を渡しうる。タスク10.7）。どちらにするかは呼ぶ側が決め、許可が足りずに読めなければ`unreadable`、`album(id:)`が`nil`を返したときだけ`missing`にする（タスク14.4）。`present`の枝は、タスク10.7では何も返さない仮の枝で（2026-11-29の利用者の決定）、タスク10.8で比べ方（R3・R4）に置き換えた。
- R3: `reconcile`が見るのは追加済みの写真だけ。利用者が自分で入れた写真は外さない（9.10）。`present`のとき、追加済みのうちアルバムに無い写真を、`existing`にあれば`newlyExcluded`に入れる（9.7）。追加済みでない写真（自分で入れた写真・`existing`にだけある写真）と、アルバムの名前は見ない（名前が変わっても比べ方を変えない）。中身が空でも、読めたなら比べる（追加済みのうちライブラリに残る写真が、全部除外になる。`missing`とは読んだ様子だけで分かれる）。記録のアルバムIDと同じアルバムかは、呼ぶ側が確かめる（規則はIDを受け取らない）。`existing`は、追加済みを全部入れて読んだものを渡す（タスク10.8・タスク14.4）。
- R4: ライブラリから消えた写真は除外にせず、`vanished`に入れる（9.9・10.12）。`present`のときに入れるのは、追加済みのうち、アルバムに無く、`existing`にも無い写真だけ。アルバムにある追加済みは、`existing`に無くても入れない（アルバムに入っている写真はライブラリにある。2つの読み取りの間に消された・呼ぶ側が渡し忘れたときに、記録を取り除かないため。2026-11-29の利用者の決定・タスク10.8）。ライブラリから消えた除外の写真は、`reconcile`が追加済みしか受け取らないので扱わない。呼ぶ側が取り除くと2026-11-29に利用者が決めたが（タスク14.4）、2026-12-25の決定で、呼ぶ側は記録に残して件数にだけ出さない形に直した（R12・タスク18.2）。
- R5: 版が同じ判定済みの写真のうち、`needsRejudge`でないものは`scanTargets`と`diffPlan`に出ない（5.9・10.2）。古い版の写真は`rescanTargets`だけに出る（10.6）。古い版の写真は、`needsRejudge`でも`scanTargets`に出ない（2026-11-28の利用者の決定・タスク10.2）。版は等しいかだけで比べ、方式・Visionの版・規則の版のどれか1つでも違えばほかの版にする。`rescanTargets`が外すのは、今の版の判定済みのうち`needsRejudge`の無い写真だけ。記録に無い写真・未処理の写真・今の版で`needsRejudge`の写真も返す（止めた後の再開も同じ規則で続きになる。2026-11-28の利用者の決定・タスク10.3）。`hasOtherVersion`は、`library`にあって判定済みの写真のうち、今と違う版で判定したものが1枚以上あるかだけを見る。記録に無い写真・未処理・`needsRejudge`は見ず、`rescanTargets`が空かどうかでは決めない（新しい写真や未処理だけでも知らせが出てしまうため）。記録にあって`library`に無い写真は数えない（消した・非表示にした写真の古い記録で、再スキャンの後も知らせが消えなくなるため。タスク15.5）。
- R6: `mergeJudgement`は`membership`を変えない（10.8・10.10）。`reviewChoice`も変えず、判定済みの記録に未処理が来たら記録をそのまま返す（前の判定を残す。この2つは2026-11-28の利用者の決定・タスク10.3）。判定できたら`needsRejudge`を下ろす（タスク10.3）。判定できたら`judgedModificationDate`も今回の値にし（nilでも置き換える）、未処理が来たときは変えない（タスク21.5）。
- R7: `applyResult`は、加えられなかった写真を追加済みにしない（8.17）。保留は採られたときだけ`applyPlan`に入り、非該当と未処理は入らない（6.7・7.5・7.6）。`applyPlan`が見るのは`membership`が無しの写真だけで、除外と追加済みの写真は`toAdd`にも`toExclude`にも入れない。空は外していなければ`toAdd`に、外していれば`toExclude`に入れる（7.9。除外の写真は`applyPlan`で決め、`applyResult`は記録へ写すだけ。2026-11-28の利用者の決定・タスク10.5）。採っていない保留は、外した選択が残っていても`toExclude`に入れない（7の補足）。判定の版と`needsRejudge`では絞らず、`toAdd`は渡された並びのまま返す（タスク10.5）。`applyResult`は、`toAdd`のうち`delivered`にある写真だけを追加済みにし、届かなかった写真は書かない（記録がそのまま残るので、もう一度確定すればやり直せる・8.18）。`toExclude`は`delivered`によらず除外にする（1枚も加わらなかった回でも残す。2026-11-28の利用者の決定）。書き換えるのは`membership`と`updatedAt`だけで、`reviewChoice`・判定・版・`needsRejudge`は残す（`reviewChoice`を残すのは2026-11-28の利用者の決定）。手の追加済みか自動の追加済みかは、呼ぶ側が`automatically`で渡す（確認の画面からは手・自動追加からは自動。タスク21.3）。`delivered`は、アルバムに入っていると分かった写真と読む（`SkyDeliveryResult`の`delivered`と`alreadyPresent`を合わせて渡す。2026-11-28の利用者の決定）。計画に無い写真と、記録の無い写真は書かない。返すのは書き換えた記録だけで、並びは約束にしない（タスク10.6）。
- R8: `diffPlan`は`updatedInsideSelfWrites`を、判定し直しの理由に数えない（10.11）。数えないだけで外しはせず、記録なし・未処理・`needsRejudge`のどれかがあれば判定する。判定するのは、`library`（今スキャンの範囲にある写真・新しい順）にある写真のうち、記録の無い写真・未処理の写真・今の版で判定済みで`needsRejudge`か窓の外の更新（`updated`）がある写真で、並びは`library`のまま返す（変更履歴は範囲で絞らず、動画・スクリーンショットも出るので、`library`を渡すと2026-12-24に利用者が決めた）。ほかの版で判定した写真は、更新されても`needsRejudge`でも判定せず、印も立てない（再スキャンまで待つ・10.6。2026-12-24の利用者の決定）。`toMark`は、判定する写真のうち、今の版で`needsRejudge`が無く窓の外で更新された写真の記録に、`needsRejudge`を立て、`updatedAt`を渡した時刻にしたもの（呼ぶ側は、変更履歴の印を進める保存で一緒に書く。印を立てずに変更履歴の印だけを進めると、取り出せなかった編集済みの写真が二度と判定されないため。足すと2026-12-24に利用者が決めた）。`toRemove`は、`deleted`のうち記録があり、今`library`にも`existing`にも無い写真（消して戻した写真は、範囲の外にだけ戻っていても取り除かない・10.12・9.9。`existing`も見る形は2026-12-25に案で利用者が承認した・タスク20.1）。除外の写真はR12のとおりに扱い、すぐには取り除かない（2026-12-25の利用者の決定・タスク18.2で直した）。`shouldReconcile`は、`changedAlbums`が1つでもあればtrueにする。次の5つは2026-12-24にClaudeが決めた（案の後、design.mdの旧→新で利用者に示した）：`inserted`は読まない（足された写真は記録なしで入る）。`toMark`は`library`の並びで返し、変えるのは印と時刻だけ（アルバムとの関係・確認の選択・判定は変えない・10.10）。印の残る記録は立て直さない。`toRemove`に記録の無い写真は入れない。`library`の重なりは外さない（`scanTargets`と同じ）。
- R8（編集日時・タスク21.5・2026-12-27の利用者の決定）: 上の「窓の外の更新（`updated`）がある」今の版の写真は、編集日時が判定したときと違うか、比べられないときだけ判定し、`toMark`に入れる。比べられないのは、記録の`judgedModificationDate`が無いときと、`modificationDates`にその写真が無いとき。同じなら、判定も印も書き換えもしない。記録なし・未処理・`needsRejudge`の写真は、日時によらず判定する。日時を読む写真は`modificationDateTargets`が決める（`updated`にあり、`library`にあり、今の版で判定済みで、`needsRejudge`の無い写真）。
- R8（全件の突き合わせ・タスク19.3）: `fullResyncPlan`は、変更履歴が使えないとき（6.5）に使う。判定するのは`scanTargets`と同じ写真（`library`にある、記録の無い写真・未処理の写真・今の版で`needsRejudge`の写真。並びは`library`のまま）で、今の版で印の無い判定済みとほかの版は判定しない。`toMark`は、また取れた除外の、消えたと分かった時刻を外す分だけ（履歴が無いので、編集は分からない。R12・タスク18.2）。`toRemove`は、記録のある写真のうち`existing`にも`library`にも無い写真で、判定・版・印を問わず、除外の写真だけは入れない（10.12・9.15）。`existing`は、記録の写真を全部入れて`existingIDs(among:)`で読んだもの（範囲は掛けない）。`library`だけで決めると、範囲の外にあるだけの写真の除外まで消える（9.8）。`shouldReconcile`はいつもtrue（履歴が無いので、アルバムの変更があったかも分からない・9.6）。ここまでの形は2026-12-24に利用者が決めた。次の3つは2026-12-24にClaudeが決めた：判定する写真は`scanTargets`を呼んで決める。`existing`にあって記録の無い写真は見ない。`library`と`existing`が両方空なら、除外のほかの記録を全部取り除く（読めないときに空を渡さないのは呼ぶ側・タスク20.1。開いたときの比べ方と同じく、読めなければ比べず書かない）。除外の写真を取り除かないのは、2026-12-25の利用者の決定（R12・タスク18.2で直した）。
- R9: `autoAddPlan`は、`kind`が`diff`のときの高信頼度の空だけを返す。アルバムが`present`でないか、設定で自動追加が使えなければ空を返す（11.3〜11.7・11.11）。設定で使えるかは、この端末で組んだ判定の版（`builtVersion`）を渡して`offersAutoAdd(builtVersion:)`で見る（引数を足すと2026-12-23に利用者が決めた・タスク21.1）。本機能か自動追加のトグルがOFFでも空を返す（3.6・11.10。本機能のOFFを見るのは2026-12-23にClaudeが決めた）。高信頼度の空でも、関係なしでないもの（除外・追加済み）は返さない。確認の画面で外したまま確定していないものと、今回の判定でないもの（判定し直しの印が残る・`builtVersion`と違う版で判定した）も返さない（この2つは2026-12-23の利用者の決定）。アルバムの今の中身は見ず（もう入っている写真は加える所の規則が外す・8.23）、中身が空でも読めたなら返す。並びは渡されたままで、重なりは最初の1つにする（この2つと中身を見ないことは2026-12-23にClaudeが決めた）。規則は18の門より先に書いた（タスク18の決定）。D16と非表示の写真の除外の扱いは、どの記録を渡すか（タスク19・20）で決まり、この規則の中身は変わらない。
- R10: `restore`は、除外を確認待ちの候補に戻す（9.12）。除外の記録は`membership`を無しに、`reviewChoice`を未決にし（選び直してもらう。2026-11-28の利用者の決定・タスク10.4）、`updatedAt`を渡した時刻にする。版・`needsRejudge`は変えない。判定は、判定済みの非該当だけを保留（高信頼度なし）にし、ほかは変えない（非該当のままだと確認の一覧に出ない・R1。空にはせず、利用者が採ったときだけ入る保留にする。2026-12-08の利用者の決定・タスク15.5）。除外でない記録は、時刻も含めてそのまま返す（タスク10.4）。
- R11: `afterRecreate`は、前の追加済みでライブラリに残る写真だけを確認待ちの候補に戻す。除外は除外のまま残す（8.11・8.22）。追加済み（手で加えたか自動かと、判定は問わない）のうち`existing`にある写真だけを、`membership`を無しに、`reviewChoice`を未決にし（選び直してもらう。除外の取り消しと同じ。2026-11-30の利用者の決定・タスク10.9）、`updatedAt`を渡した時刻にする。版・`needsRejudge`は変えない。判定はR10と同じく、判定済みの非該当だけを保留にする（2026-12-08の利用者の決定・タスク15.5）。非該当・未処理と判定し直された追加済みも戻す（非該当は保留として戻る。追加済みのまま残すと、新しいアルバムと比べたとき除外になる・9.7）。除外・`membership`が無しの写真・`existing`に無い追加済み（追加済みのまま残り、新しいアルバムと比べると`vanished`へ入る・R4）・記録の無い写真は書かない。作り直したアルバムには入れない（入れるのは確認の画面で確定したときだけ・8.11）。返すのは書き換えた記録だけで、並びは約束にしない。`existing`は、追加済みを全部入れて読んだものを渡す（タスク10.9・タスク12.3）。
- R12（2026-12-25の利用者の決定・タスク18.2。規則・保存の形・件数は作った。変更履歴を使う部分は規則とテストだけで、本番で動くのは差分スキャン〔タスク20.1〕から）: 取れなくなった除外の写真は、記録から取り除かない（9.15）。開いたときの比較と`fullResyncPlan`では、除外の記録を取り除かない（取り出しの結果だけでは、消えたのか非表示なのかを見分けられないため）。`diffPlan`では、`deleted`にあって今も取れない除外の写真に、消えたと分かった時刻を付ける。その時刻から30日たっても取れないままなら取り除く（9.16）。また取れたら、時刻を外して除外のまま残す。取れない間は、除外の一覧と件数に出さない。追加済みと、関係なしの写真は、今までどおり取り除く（9.9・10.12）。この時刻は、14.2の「日時」に入る。
  - 利用者が決めた・案で承認した（2026-12-25）: 時刻は、写真ごとの記録に省ける日時（`deletionNoticedAt`）を1つ足して持つ（前の形の記録は「時刻なし」で読む）。取れない除外の写真は、係がメモリだけに覚え、件数を読むときに渡す（保存する項目は増やさない）。調べるのは、画面を開いたときと戻ったとき。変更履歴の「足された」と「消えた」の両方に出て、今は取れない除外は、残し続ける（時刻を付けず、あれば外す）。
  - Claudeが決めた（規則）: 時刻を付け外ししたら`updatedAt`も変える。`toMark`は、範囲の写真が先（`library`の並び）、範囲の外は後ろに識別子の順。同じ写真の書き換えは1件にまとめる。除外でない写真の取り除きは`existing`を見ない（範囲の外の穴は20.1で決める）。`restore`でも時刻を外す。
  - Claudeが決めた（開いたとき）: 取れない除外は、今もある写真にも、読んだアルバムにも無い除外とする（アルバムにある除外は件数に出す）。アルバムが消えた回と、記録にアルバムのIDが無い回（どちらもON・全写真・初回スキャン済みのとき）は、比べず・書かず、除外だけを読んで覚える。読めなければ前の覚えのまま。記録の消去で覚えも消す。比べる回に、また取れた除外の時刻を外す（1回の保存にまとめ、計測は送らず、確定の結果の覚えは残す）。新しく除外にするときの時刻は無し。
  - 除外の一覧は、写真の並びで記録を引き直すので（タスク15.8）、取れない写真は元から出ない。
  - `existing`は、記録の写真を全部入れて、範囲を掛けずに読んだものを渡す。読めなければ呼ばない（呼ぶ側＝20.1の約束）。空を渡すと、範囲の外にまた取れた除外の時刻が外れず、30日で取り除かれる。

### 出口（`Services/SkyAlbumExit.swift`）— 2.3〜2.6, 8.1〜8.12, 8.14〜8.20, 8.22, 11.3, 11.7

```swift
enum SkyAlbumAction: String, Sendable, CaseIterable { case created, reused }   // 計測の album。型の置き場は共通の型のファイル（タスク13.1）。出口の結果には入れず、係が決める（タスク12.2・タスク14.5）
struct SkyDeliveryResult: Equatable, Sendable {
    let delivered: Set<SkyPhotoID>; let alreadyPresent: Set<SkyPhotoID>; let failure: SkyAlbumError?
}
protocol SkyCandidateExit: Sendable { func deliver(_ plan: SkyApplyPlan) async -> SkyDeliveryResult }   // 投げない（失敗は failure）
enum SkyAlbumPreparation: Equatable, Sendable {
    case ready(SkyAlbumSnapshot), needsCreation, conflict([SkyAlbumSummary]), missing, unavailable(SkyAlbumError)
}
enum SkyAlbumChoice: Equatable, Sendable { case use(SkyAlbumID), createNew }
final class PhotosAlbumExit: SkyCandidateExit {
    init(albums: SkyAlbumAccessing, reader: SkyPhotoLibraryReading, store: SkyAlbumRecordStoring, title: String,
         now: @escaping @Sendable () -> Date = { Date() })              // reader は今もある写真の確かめだけ・now は記録を書き換える時刻
    func prepare() async -> SkyAlbumPreparation                          // conflict は IDが無く同じ名前がある（8.6）
    func resolve(_ choice: SkyAlbumChoice) async throws -> SkyAlbumSnapshot
    func deliver(_ plan: SkyApplyPlan) async -> SkyDeliveryResult        // 入っている写真を飛ばして1回で加え、記録と状態を1回で保存（8.16・タスク12.2）
    func deliverAutomatically(_ ids: [SkyPhotoID]) async -> SkyDeliveryResult   // 自動追加。deliver と同じ道で、記録だけ「自動」にする（11.3・タスク21.3）
    func recreate() async throws -> SkyAlbumSnapshot                     // 消えた後の作り直し（記録にIDがあって消えたときだけ）。前の追加済みは afterRecreate で確認待ちへ戻し、新しいIDと1回で保存（D7・タスク12.3）
    func removeFromAlbum(_ id: SkyPhotoID) async throws -> Bool          // 追加済みの写真を外し、除外の記録と窓を1回で保存。追加済みでなければ false（9.2・9.3・タスク14.5）
}
```

- タスク12.1で作ったのは、`SkyAlbumPreparation`・`SkyAlbumChoice`と、`PhotosAlbumExit`の`init`・`prepare`・`resolve`まで（準拠は付けず`Sendable`だけ）。タスク12.2で、`SkyCandidateExit`・`SkyDeliveryResult`と、`PhotosAlbumExit`の`SkyCandidateExit`への準拠・`deliver`を足した。同じタスクで、`init`に読み取りの口（`reader`。今もある写真の確かめだけに使う）と、記録を書き換える時刻を読む時計（`now`）を足した。`deliver`は計画（`SkyApplyPlan`）を受ける（2026-12-01の利用者の決定・タスク12.2）。渡し方の種類（`SkyDeliveryMode`）は置かず、確認なしで渡す形は、別の口`deliverAutomatically`としてタスク21.3で足した。結果に計測の`albumAction`は入れない（準備と選択の道筋を知っている係が決める・タスク14.5。案で利用者が承認した・タスク12.2）。タスク12.3で、`PhotosAlbumExit`に`recreate`を足した（`SkyCandidateExit`の口には入れない。案で利用者が承認した）。
- `prepare`は読むだけで、作らず記録も書かない。記録にIDがあるときは`album(id:)`だけで読み（ある→`ready`・無い→`missing`）、IDが無いときは`albums(titled:)`だけで探す（無い→`needsCreation`・ある→`conflict`）。許可が足りなければ、どちらも`unavailable(permissionInsufficient)`にする（4.14）。記録にIDが無いときに作ってIDを記録に残すのは、確定のときの`resolve(.createNew)`だけ（8.1の「初めて追加を確定したとき」。2026-11-30の利用者の決定・タスク12.1）。記録のIDのアルバムが消えた後に作るのは、利用者が作り直しを確定したときの`recreate`だけ（8.9・8.10・タスク12.3）。`resolve`は、記録にIDがあれば選択を見ずにそのアルバムを返し（無ければ`albumMissing`。記録は書かない）、`use`はIDで読めるかだけを見る（`conflict`の一覧にあったIDを渡すのは呼び手の約束）。記録は、読んだ状態の`albumID`だけを差し替えて1回で書く。作れたが書けなかったときは、作ったアルバムが残り、次の`prepare`は`conflict`になる。
- 8.8の「消えたことを表示し、自動追加を止める」は、出口では`missing`を返すところまで。消えたことを示すのはタスク14.4、アルバムが`present`でないときに`autoAddPlan`の返す値を空にするのはタスク21.2（R9）。

- `deliver`は、まず記録の状態を読む（読めなければライブラリを呼ばず、保存もせず、`failure`に入れて返す）。`toAdd`が空（除外だけ）なら、アルバムも読み取りの口も呼ばない。記録のIDで`album(id:)`だけを読み、IDが無い・`nil`なら作らず名前でも探さずに`albumMissing`、投げたらそのエラーを失敗にする（作るのは`resolve`と`recreate`だけ・8.1・8.4・8.9・4.14）。中身にもう入っている写真を`alreadyPresent`にして飛ばし（8.16）、残りを`existingIDs`で今もある写真に絞る（消えた写真は加えず、記録も書かない・タスク8.5の申し送り）。飛ばした後に残りが無ければ、確かめる写真が無いので`existingIDs`と`add`のどちらも呼ばない（タスク12.2）。残りを計画の並びのまま1回の`add`で加え、頼み直さない（8.19）。計画の並びは新しい順で、専用アルバムに写真があれば、窓口がこの並びのまま先頭に差し込む（8.23）。`add`が`historyUnavailable`を投げたら、中身を読み直し、加えようとした写真のうち入っていた写真を`delivered`にする（窓は無し・タスク8.5の⑥）。
- 最後に、計画の写真の記録を`records(.ids)`で読み、`applyResult`に`delivered`と`alreadyPresent`を合わせて渡す（R7。途中で止まった回も除外を残す・タスク10.6の利用者の決定）。書き込みの窓があれば、状態を読み直して`pendingSelfWrites`の後ろに足し、書き換えた記録と状態を1回の`commit`で書く（書くものが無ければ書かない）。記録や状態を読めない・保存できないときは保存せず、それを失敗にする。`failure`は最初の1つ（加える段の失敗が、記録の段の失敗より先）。保存できなかった回は、アルバムには加わっているが記録は変わらない（次の確定で、その写真は`alreadyPresent`になる）。
- `recreate`は、記録にIDがあってそのアルバムが消えたときだけの口（タスク12.3）。係は`prepare`の`missing`を受け、利用者が作り直しを確定したときだけ呼ぶ（8.9）。①記録の状態を読む（読めなければ何も呼ばずに投げる）。②記録にIDが無ければ、作らずに`albumMissing`を投げる（準備を読み直す合図）。③`album(id:)`で読み、あれば作らず書かずに、そのアルバムを返す（二度押しで2つ目を作らない。名前が変えられていても、そのまま返す・8.12）。許可が足りなければ、消えたと扱わずに投げる（4.14）。④消えていたら、作る前に`records(.all)`を読み、追加済みの写真だけを`existingIDs`で確かめる（追加済みが無ければ呼ばない）。読めない・確かめられないときは、作らずに投げる。⑤決まった名前で`createAlbum`を1回だけ呼ぶ（名前で探さない・8.4。頼み直さない）。⑥`afterRecreate`（R11）で戻した記録と、①で読んだ状態の`albumID`だけを差し替えた状態を、1回の`commit`で書く（8.10・8.22）。作った後に状態を読み直さない（作った後の失敗の口を増やさないため。Claudeが決め、案で利用者が承認した）。⑦作ったアルバム（新しいID・決まった名前・空の中身）を返す。新しいアルバムに写真は入れない（8.11）。エラーの写し方は`resolve`と同じ。流れは案で利用者が承認した（タスク12.3）。
- 作れたが書けなかったときは、作ったアルバムが残り（アルバムを消す口が無い）、記録は前のIDのままになる。次の`prepare`も`missing`になり、もう一度作り直すと、同じ名前の空のアルバムが増える。これは限りとして残す（2026-12-01の利用者の決定・タスク12.3）。①で読んでから保存するまでの間に別の書き手が状態を書くと、その分は消える（同時に書かせないのは係の仕事。`resolve`と同じ）。
- `removeFromAlbum`（タスク14.5）は、本機能の画面で利用者が外したときの口（`SkyCandidateExit`には入れない。受け取る口でなく、出口の持ち主の操作のため）。①状態とその写真の記録を読み、追加済みでなければ（記録が無いときも）アルバムを呼ばずに`false`。②記録にIDが無い・`album(id:)`が`nil`なら`albumMissing`（作らず、名前でも探さない）。許可が足りなければ投げたまま（4.14）。③`remove`を1回だけ呼ぶ（頼み直さない）。`historyUnavailable`なら中身を読み直し、外れていれば外せたとする（窓は無い）。まだ入っている・読み直せない（投げた・アルバムが無い）ときは`historyUnavailable`を投げる（`deliver`と同じ考え方）。④記録を除外（関係と時刻だけ）にし、窓があれば状態を読み直して後ろに足し、1回の`commit`で書く。ライブラリにもう無い写真は、窓口が書かずに前後が同じ印の窓を返すので、その窓もそのまま足す（段階2では何も覆わない）。書けなかったときはアルバムから外れたままになり、次に開いたときの比較が「写真アプリで外した」として数える（限り）。名前は見ない（8.12）。③④の端の2つ（窓口が返した窓をそのまま足す・読み直してアルバムが無いときもhistoryUnavailable）はClaudeが決めた。
- 改名（8.12）は型で守る。出口とアルバムの口に名前を変える口は無い。`prepare`・`resolve`・`deliver`・`recreate`は、IDで読んだアルバムを名前で見直さない（案で利用者が承認した・タスク12.3）。
- 名前は、組むときに受けた`title`だけを使い、設定の`albumTitle`を出口の中で読まない（名前はタスク17.10で決めた・D22）。渡された名前を使うことは、名前を違えた場面と陽性対照で確かめる。受け方で名前を見直さないことも、受け方の改名の場面と陽性対照で確かめる（どちらもタスク12.4）。渡された名前のアルバムが無く、2つの名前が違うときだけ設定の名前でも探す作りを赤にする場面は、まだ無い（読んで確かめた。前の名前を探すかと合わせて、タスク17.10で決める）。
- 確認なしで渡す形（11.3・11.7）は`deliverAutomatically`（タスク21.3）。`SkyCandidateExit`には入れない。`deliver`と同じ道を通るので、記録にIDが無い・消えたときは、何も作らずに`albumMissing`を返す。もう入っていた写真は「手」と記録し、`sky_album_auto_added`の数にも入れない（2026-12-27の利用者の決定。前は「自動」と記録していた）。
- 空カレンダーの出口は、同じ`SkyCandidateExit`の別の実装として後で足す（2.6）。判定と確認は、出口の種類で変わらない（2.4）。

### 係と端末の状態（`Services/SkyAlbumCoordinator.swift`・`Services/SkyDeviceConditions.swift`）— 3.5〜3.7, 4.11, 5.11, 8.8〜8.10, 8.13, 8.22, 9.6, 9.7, 9.9, 9.13, 9.14, 10.1, 10.16, 11.10, 12.3〜12.6

```swift
enum SkyAlbumFeatureState: Equatable {
    case off, readyForInitialScan, needsPermission(SkyLibraryAuthorization), scanning(SkyScanProgress)
    case idle(SkyRecordCounts), albumMissing(SkyRecordCounts), storeUnavailable(SkyAlbumError)
}
@MainActor
final class SkyAlbumCoordinator: ObservableObject {
    static let shared: SkyAlbumCoordinator                              // 本番の組み立て（`Services/SkyAlbumAssembly.swift`）。タスク15.1で足した（14.5の案の問1で利用者が決めた）
    @Published private(set) var state: SkyAlbumFeatureState
    @Published private(set) var lastScan: SkyScanProgress?             // 最後に走り終えた回の最後の進み具合（記録に残さない・タスク14.3。記録を消せたときも消す・タスク14.5）
    @Published private(set) var albumTitle: String?                     // 写真アプリでの今の名前（8.13）。読めたとき・作り直したとき・確定で決めたときに入れ、消えたと分かったとき・記録を消せたときにnil（タスク14.4・14.5）
    @Published private(set) var lastApplied: Int?                       // 最後の確定でアルバムに入っている写真の数（8.20・SkyApplyVerdict.added）。記録に残さない。次の確定・スキャンの始め・OFFの保存・記録の消去で消す（タスク15.7）。アルバムが消えたと分かったとき（開いたときの比較・外す途中）と、作り直して新しいアルバムを作ったときも消す（タスク15.8）。入れた写真が減ったとき（アプリで外せた・開いたときの比較で減ったと分かって書けた）も消す（2026-12-08の画面の直し）
    @Published private(set) var isAutoAddEnabled: Bool                  // 自動追加の今の設定（11.1）。状態の行を読めたとき・保存できたときに、stateより先に入れる。記録を消せたときはfalse（タスク21.3）
    // init は各ポート・スキャン・本機能の設定の値（範囲と自動追加の条件・タスク21.3）・出口（組み立てる側が設定の名前で作って渡す・タスク14.4）・時計・計測を送る口・ログの行の口（タスク14.5）を受け取る（テストで偽物に替える）
    func reloadState() async                                            // 記録と許可を読み直す（書かない・送らない。タスク14.1で足した）
    func setEnabled(_ enabled: Bool) async; func requestPermissionFromExplanation() async
    @discardableResult func setAutoAddEnabled(_ enabled: Bool) -> Task<Void, Never>   // すぐ戻る。並べた保存を返す。OFFは列に並ぶ前から効く（11.1・11.10・タスク21.3）。計測は送らない
    @discardableResult func startScan(_ kind: SkyScanKind) -> Task<Void, Never>   // すぐ戻る。列の操作を待つだけのTaskを返す（取り消しても止まらない・5.11）
    func pauseScan() async; @discardableResult func handleEnteredBackground() -> Task<Void, Never>   // 背面＝D11
    func needsLowPowerNotice(before kind: SkyScanKind) -> Bool          // 12.5（初回と再スキャンの前だけ）
    @discardableResult func handleBecameActive() -> Task<Void, Never>   // すぐ戻る。並べた確かめ直しを返す（テストが待つ）。4.11（段階2の差分は、引き金SkyAlbumDiffTriggerが別の口startDiffScanで始める）
    @discardableResult func startDiffScan() -> Task<Void, Never>        // すぐ戻る。並べた差分スキャンを返す（テストが待つ）。重ねて呼ばれても捨てずに並べる。9.6・10.1・10.9・10.12・6.5（タスク20.1）。置き場が無ければ開かない。保存の後に続けて判定し、利用者の操作に譲る（返すのは、列の操作を待つだけのTask）
    @discardableResult func refreshOnOpen() -> Task<Void, Never>      // すぐ戻る。並べた比べる操作を返す（テストが待つ）。9.6・9.9・8.8（タスク14.4）。置き場が無ければ開かない（タスク15.1の問7）。差分に譲らせたら、すぐ後ろに並べ直す（タスク20.1）
    func recreateAlbum() async -> SkyAlbumError?                       // 作り直しを確定したとき。画面が出す失敗を返す。8.9・8.10・8.22（タスク14.4）
    func apply(_ choices: [SkyPhotoID: SkyReviewChoice], shown: Set<SkyPhotoID>, shownAsHold: Set<SkyPhotoID>, albumChoice: SkyAlbumChoice?) async -> SkyApplyOutcome   // 追加の確定（タスク14.5）。確認の画面に出していた写真（shown）だけを扱う（画面を開いている間に差分が空と判定した写真を、見せずに加えないため・10.3・タスク20.1）。保留として見せた写真（shownAsHold）は、空へ変わっていても保留として扱い、採ったときだけ加える（7.5）。確認の画面と同じ写真・並び（スキャンの対象の並びで記録を引き直す・タスク15.7）
    func removeFromAlbum(_ id: SkyPhotoID) async -> SkyAlbumError?      // アルバムから外す（9.2・9.3）。画面が出す失敗を返す（タスク14.5）
    func restoreExclusion(_ id: SkyPhotoID) async -> SkyAlbumError?     // 除外の取り消し（9.12）。判定によらず戻す（タスク14.5）
    func eraseRecords() async -> SkyAlbumError?                         // 記録の消去（3.9）。スキャンを止めてから消し、OFFに戻る（タスク14.5）
    func reviewCandidates() async -> SkyReviewReadOutcome               // 候補の確認の画面に出す写真（7.1・7.8）。スキャンと同じ読みの並びで、ライブラリに無い写真は出さない。読めなくても送らない（タスク15.6）
    func recordReviewChoice(_ choice: SkyReviewChoice, for id: SkyPhotoID) async -> SkyReviewChoiceOutcome   // 押すたびに 1 枚の選択を書く（7.2〜7.4・7.8）。候補だけ・許可は見ない（タスク15.6）
    func beginDropping(_ id: SkyPhotoID)                                // 「入れない」を押したその場で呼ぶ。書き終わるまで、その写真を自動追加から外す（7.2・11.3）
    func endDropping(_ id: SkyPhotoID)                                  // 「入れない」を書き終えた（書けなかったときも呼ぶ）
    func thumbnail(for id: SkyPhotoID, pixelSize: CGSize) async -> UIImage?   // 縮小画像（7.1・7.11）。読む口をそのまま呼ぶ・列に並べない（タスク15.6）
    func manageLists() async -> SkyManageReadOutcome                     // 追加済み（手でも自動でも）と除外の一覧の画面に出す写真（9.1・9.11）。reviewCandidates と同じ読み方・並び。何も書かず、読めなくても送らない（タスク15.8）
    func overviewDetails() async -> SkyOverviewDetails?                  // 件数の画面の添え物（記録の大きさ＝12.9・ほかの版で判定した写真があるか＝10.7）。列に並べ、書かず・送らず・状態を変えない。初回スキャンの前などは nil（タスク15.5）。差分に譲らせたら、すぐ後ろに並べ直す（タスク20.1）
}
enum SkyManageReadOutcome: Equatable, Sendable {                         // 一覧を読んだ結果（タスク15.8）
    case read(added: [SkyPhotoID], autoAdded: Set<SkyPhotoID>, excluded: [SkyPhotoID])   // 読めた（addedとexcludedは新しい順。autoAddedはaddedのうち自動の分＝見出しを分けるため・11.9・タスク21.4）
    case notRead(SkyAlbumError?)                             // 読めなかった（nil は何もしなかった＝スキャン中・OFF）
}
struct SkyOverviewDetails: Equatable, Sendable {                         // 件数の画面の添え物（タスク15.5）
    let storageBytes: Int64                                  // 端末の記録の大きさ（目安）
    let hasOtherVersion: Bool                                // スキャンの範囲に、ほかの版で判定した写真が 1 枚以上あるか
    let offersAutoAdd: Bool                                  // 自動追加のトグルを出すか（11.2・11.11・11.12・タスク21.3）。判定を組めなければ false
}
enum SkyApplyOutcome: Equatable, Sendable {                              // 追加の確定の結果（タスク14.5）
    case applied(SkyDeliveryResult, attempted: Int)   // 渡した（failure が nil でなければ途中で止まった）。attempted＝計画の加える写真の数（失敗の件数を出すため・タスク15.7）
    case needsAlbumChoice([SkyAlbumSummary])   // 記録にIDが無く同じ名前がある。選ばせて albumChoice を付けて呼び直す（8.6）
    case notApplied(SkyAlbumError?)            // 渡さなかった（nil＝何もしなかった。エラー＝止まった理由）
}
enum SkyApplyVerdict: Equatable, Sendable {                              // 渡した結果の分け方（係と確認の画面の両方が使う・タスク15.7）
    case added(inAlbum: Int)                          // 成功。アルバムに入っている数＝加わった＋もう入っていた
    case failed(notAdded: Int, reason: SkyAlbumError) // 失敗があって、入らなかった写真（attempted − 加わった − もう入っていた）が1枚以上
    case nothing                                      // どちらでもない（画面は一覧を読み直すだけ）
    static func of(_ result: SkyDeliveryResult, attempted: Int) -> SkyApplyVerdict
}
struct SkyReviewCandidate: Equatable, Sendable { let id: SkyPhotoID; let choice: SkyReviewChoice }   // 確認の画面の 1 枚（タスク15.6）
enum SkyReviewReadOutcome: Equatable, Sendable {                         // 候補を読んだ結果（タスク15.6）
    case read(sky: [SkyReviewCandidate], hold: [SkyReviewCandidate])   // 読めた（どちらも新しい順）
    case notRead(SkyAlbumError?)                                       // 読まなかった（nil＝スキャン中・OFF。エラー＝読めなかった理由）
}
enum SkyReviewChoiceOutcome: Equatable, Sendable {                       // 1 枚の選択を書いた結果（タスク15.6）
    case recorded               // 記録がこの選択になった（同じ値で書かなかったときも）
    case skipped                // 何もしなかった（スキャン中・OFF・候補でない・記録が無い）。画面は記録の値に戻す
    case failed(SkyAlbumError)  // 書けなかった。画面は記録の値に戻し、理由の文を出す
}
enum SkyThermalLevel: Equatable, Sendable { case normal, high }
enum SkyDeviceConditionEvent: Equatable, Sendable { case thermalChanged(SkyThermalLevel), lowPowerChanged(Bool), memoryWarning }
protocol SkyDeviceConditionsProviding: Sendable {
    var thermal: SkyThermalLevel { get }
    var isLowPowerMode: Bool { get }
    func events() -> AsyncStream<SkyDeviceConditionEvent>
}
```

- `handleBecameActive`はすぐに戻り、許可の確かめ直しを係の列に並べて裏で行う（10.16。段階2の差分は、引き金`SkyAlbumDiffTrigger`が別の口`startDiffScan`で並べる・タスク20.1）。列に並べるまでを同期で済ませ、並べた`Task`を返す（本番は待たない。テストはこれで待つ）。
- OFFのときはスキャンを止め、自動追加もしない（3.6）。アルバムと記録は消さない（3.7）。
- スキャンは係が持つので、画面を離れても記録は失われない（5.11）。アプリが前面の間は続け、背面に回ったら止める（D11）。背面に回ったことは、スキャンの間だけ、係が自分でOSの知らせを受けて知る。前面に戻っても、自動で続けない（どちらも利用者の決定・タスク14.3）。ただし初回スキャンの後は、戻って3秒後の差分スキャンが、まだ判定していない写真を判定する（2026-12-26の利用者の決定）。表示は「止まりました」のまま残る。再スキャンの残り（古い版の写真）は、差分では判定しない。
- タスク14.1で作ったのは、`SkyAlbumFeatureState`（7つの場合分けを全部置き、出すのは`off`・`needsPermission`・`readyForInitialScan`・`idle`・`storeUnavailable`の5つ）・`state`・`reloadState`・`setEnabled`まで。`init`は許可の口・記録・スキャン・計測を送る口を受け取り、何も読まない（10.16）。出口・設定の値・端末の状態は、使うタスクで足す。`shared`は、本番の組み立てを作るタスク15.1で足す（14.5の案の問1で利用者が決めた。判定の部品は作るときにVisionのラベル一覧を読んで投げうるので、判定を初めてのスキャンまで遅らせる作りと、設定の名前で出口を作る確かめも15.1でまとめて作る）。
- 状態は、状態の行の読みの結果と許可の状態から、入出力の無い`SkyAlbumStateStep.decide`で決める（初回スキャン済みなら件数を読んで`idle`）。ON・OFFは状態の行を読み直し、OFFは`isEnabled`だけを、ONは`isEnabled`と今の許可の状態（基準・タスク14.2）を差し替えて書く。読めなければ書かない（P9）。同じ値なら書かない。計測は値が変わって保存できたときだけ送る（案で利用者が承認した）。係の操作は呼ばれた順に1つずつ流す。OFFはスキャンを止めてから列に並び（前の操作を待たない）、保存が失敗しても止める。
- タスク14.2で、`handleBecameActive`と`requestPermissionFromExplanation`を作った。許可を求めるのは説明の「続ける」からだけ。列の中で状態の行を読み、ONかつ未決定のときだけ求める（4.1〜4.3・4.10）。求めた後は答えを基準に書き、保存できたら`sky_album_permission_result`（`requested=true`）を送る。記録が読めなければ求めない。
- 復帰の確かめ直し（タスク14.2）：置き場が無ければ開かずに`off`。読めなければ比べず・書かず・送らない（P9）。ONの間だけ、基準と今の許可を比べる（起動をまたいで比べる・OFFの間は比べない。ここまでの3つは利用者の決定）。変わっていれば基準を書き、保存できて前の基準があれば送る（`requested=false`）。基準が無ければ書くだけ。基準の保存に失敗しても送らず、表示は今の許可に合わせる。求める操作と復帰は同じ列に通す（同じ変化を2回送らないため）。この4つはClaudeが決めた。
- タスク14.3で、`startScan`・`pauseScan`・`handleEnteredBackground`・`lastScan`・`needsLowPowerNotice`を作った。`init`には、写真を読む口・変更履歴の口・スキャンの範囲・端末の状態・知らせの係・経過時間の時計を足した（作るときは何も読まない）。スキャン全体を係の列の1つの操作にする。列の中で状態の行を読み、OFF・全写真でない・種類が合わないなら始めない（初回は初回スキャンの前だけ、新しい写真と再スキャンは済んだ後だけ、差分は段階1では始めない）。初回で変更履歴の印が無いときだけ、写真の並びを読む前に今の印を書く（読めなければ印なしで始める）。対象は規則で決める（再スキャンは`rescanTargets`、ほかは`scanTargets`。版はスキャンの`classifierVersion`）。閉じたら`sky_album_scan_finished`を送り、本機能のエラーで止まったら`sky_album_error`も送る（利用者の決定）。初回を回し終えたら、状態の行を読み直して初回スキャン済みを書く。`resumeScan`は置かない（再開は同じ種類で`startScan`し直す）。
- 止める知らせ（タスク14.3）：OFF・中断・背面は列に並ばず、最初のawaitの前に同期で世代を進めてから、スキャンに届ける。並んでいるスキャンは、awaitのたびとスキャンを始めた直後に世代を見比べ、変わっていれば始めない（表示だけ今に合わせ、計測は送らない）。`lastScan`は、次の回を始めたときと、OFFを保存できたときに消す。スキャン中は、復帰の確かめ直し・ON・OFFの保存・読み直しがスキャンの終わりを待つ（画面は読み直しを待って表示を止めないこと）。背面とエラーのほかは、Claudeが決めた。
- タスク14.4で、`refreshOnOpen`・`recreateAlbum`・`albumTitle`を作った。`init`には、出口（組み立てる側が設定の名前で作って渡す。係は名前を知らない）と時刻の時計を足した（作るときは何も読まない）。比べるのは、ON・全写真・初回スキャン済み・記録にアルバムのIDがあるときだけ（IDが無いときに準備を呼ばない＝名前で探さない）。準備の結果のうち、記録と同じIDで読めたときだけ比べ、見つからなければ消えたことを示し、許可の不足では消えたにしない（4.14）。比べるときは、追加済みと除外を合わせて1回で今もある写真を読む（投げたら比べず書かない）。`reconcile`の新しい除外と消えた追加済みを、1回の保存で書く。取れない除外（今もある写真にも、読んだアルバムにも無い除外）は、はじめは一緒に取り除いていたが、タスク18.2で、記録に残して件数にだけ出さない形に直した（R12）。保存できて新しい除外があれば`sky_album_removed`（`photos_app`）を送る。消えたことでは`sky_album_error`を送らない（利用者の決定）。作り直しは、利用者が確定したときだけ出口の`recreate`を呼び（係の操作を14.4に入れたのは利用者の決定）、作り直しの後は比べない。ほかはClaudeが決めた。
- 消えた表示（タスク14.4）：係は消えたと分かったアルバムのIDをメモリに覚え、`SkyAlbumStateStep.decide`に渡す。決め方は、ON・全写真・初回スキャン済みで状態の行のIDと同じときだけ、件数を読んで`albumMissing`にする。旗でなくIDで持つので、作り直し・記録の消去でIDが変わると外れる。アプリを閉じると忘れ、次に開いたときにまた確かめる。比べてアルバムを読めたときに覚えを外す。Claudeが決めた。
- タスク14.5で、`apply`・`SkyApplyOutcome`・`removeFromAlbum`・`restoreExclusion`・`eraseRecords`と、ログの行の口（`init`の`recordError`）を作った。決め事のうち、利用者が決めたのは次の（2026-12-04の案の問1〜問7）：`shared`は15.1へ回す／記録の消去の後はOFFに戻す／除外の取り消しは判定によらず戻す（非該当や未処理に判定し直された除外は、戻すとどの一覧にも出なくなる。取り消しの前に一言出すかはタスク15.8）／読めない記録を消したときに`sky_album_error`（`store_unreadable`）を1回送る／外した空だけの確定（加える写真が無い）と、途中で失敗した確定では`sky_album_applied`を送らない／書くときに前半（確定・ログの行・ON・OFFの送り）と後半（外す・取り消し・消去）に区切る。次は案で利用者が承認した（問8）：スキャン中の確定・外す・取り消しは列に並べずにすぐ返す（消去だけはOFFと同じくスキャンを止めてから消す。画面はスキャン中にこれらのボタンを出さない前提）／同じ名前のときは2段（1回目は一覧を返し、選択付きの2回目は列の中で準備を読み直し、選んだIDが一覧にあるかを見る）／アルバムから外す口は出口に足す／ON・OFFの読めない・保存できないでも`sky_album_error`を送る（利用者の操作の失敗は送り、読み直し・復帰・開いたときの受け身の読みは送らない）／引数の選択は渡す前に記録へ書き、候補でない写真の選択は捨てる／加える並びは記録の並び（写真のIDの順）／`added_count`は今回加わった写真だけ／作ったアルバムへの送れた最初の確定を「作った」にする（まだ送っていない作ったIDをメモリに覚える。アプリを閉じると忘れる）／作れたが記録に書けなかったことを係は見分けない／`sky_album_error`を送るときにいつもログの行も書く／消去で名前・最後の回・消えた覚え・作り直しの覚えを消す／外す・取り消し・消去の返り値は`SkyAlbumError?`。
- 失敗の写し（タスク14.5）：記録の失敗（読めない・書けない・空き容量の不足）だけを`storeUnavailable`にして送る。写真ライブラリの側の失敗（許可の不足・変更履歴・取り出し・作る・加える・外す）は記録が無事なので、表示を今に合わせて送る。記録のアルバムが消えたときは、そのIDを覚えて`albumMissing`にして送る（12/04の利用者の決定＝消えたことは追加の失敗で数える）。選んだアルバムが使う前に消えたときは、準備を読み直す合図として送らない。取り消しは送らない。ログの行の件数は写真の数（加えるはずだった写真・外そうとした1枚）で、係が最初に読む状態の行と、写真に関係しない失敗は0（Claudeが決めた）。外すのは追加済みの写真だけで、ON・全写真のときだけ。取り消しは記録だけの操作なので、ONなら許可を見ない（Claudeが決めた）。消去は、置き場が無ければ開かずに覚えを消してoffにする。置き場があれば状態の行と件数を読み（読めない記録かを知るためだけ。状態の行は読めるが1行だけ戻せない記録を見分けるため件数も読む・相談役の指摘）、消せたら読まずにoffにする（読むと置き場ができる）。`sky_album_enabled_changed`は送らない。ON・OFFも許可も見ない（退会のときも呼ぶ）。
- タスク15.1で、`shared`を作った（置き場は`Services/SkyAlbumAssembly.swift`。出口は設定の`albumTitle`で作って係に渡す。案で利用者が承認した）。組み立ての口は、設定の値と葉の部品（`SkyAlbumAssemblyParts`）を受け取る。`shared`は、今の端末の設定と本物の葉（`live()`）を渡すだけで、テストは同じ口に偽物の葉を渡す。作るときは何も読まない（Visionのラベル一覧・記録・許可）。葉の部品の形と、本物の部品の一覧は、Claudeが決めた。
- 判定を組めなかったとき（タスク15.1）：スキャンの開始で、判定の版を読むのを、初回の印を書く前へ動かした（案で利用者が承認した）。組めなかった回は、記録に何も書かず、始めない。`sky_album_error`（`unknown`）を送る（ここまでの2つは問1で利用者が決めた）。表示は今に合わせ、`storeUnavailable`にしない。止まった理由は最後の回に残す（この2つは案で利用者が承認した。文を出すのはタスク15.4）。Claudeが決めたのは次の4つ。最後の回の中身は、その種類・件数0・`stopped(classifierUnavailable)`。ログの行（件数0）も書く。始めていないので、`sky_album_scan_started`と`sky_album_scan_finished`は送らない。版を読む`await`の後も、止める知らせを見比べる（止める側が勝つ）。
- 開いたときの置き場（タスク15.1の問7）：画面を開いたときの比較でも、置き場が無ければ開かずに`off`へ戻す（復帰の確かめ直しと同じ決め方。説明を見ただけの端末に置き場を作らない）。問7で利用者が決め、直し方の案も利用者が承認した。`reloadState`は今も、読むと置き場ができる（本番で呼ぶ所は無い）。
- タスク15.7で、確定を確認の画面と同じ写真・並びにした（案で利用者が承認した）。`applyInQueue`は門の後で、スキャンの対象の並び（`scanTargets`）→記録の全部→`inLibraryOrder`の順に読み（`reviewCandidates`と同じ順）、引き直した記録から選択の保存・計画・計測の数を作る。非表示にした空の写真・消した写真は加えず、除外にもしない。加える並びは、14.5の「記録の並び（写真のIDの順）」から、新しい順に変わった。計測の`excluded_count`の「採らなかった保留」も、画面と同じ写真の保留だけになった（相談役の指摘でClaudeが決めた）。`scanTargets`が投げたら、表示を今に合わせて送り、ログの行は0件（Claudeが決めた）。
- 結果の分け方（タスク15.7）：`SkyApplyVerdict.of`を係と確認の画面の両方が使う。入らなかった枚数（attempted − 加わった − もう入っていた）が1枚以上で失敗があれば失敗、ほかでアルバムに入っている数が1枚以上なら成功、どちらでもなければ何もしない（Claudeが決めた）。直後の印が読めず全部入っていた回と、入ったが記録に書けなかった回（出口は加わった写真を`delivered`に入れて返す）は成功に分かれる（Claudeが決めた）。8.20の枚数は「加わった＋もう入っていた」（案で利用者が承認した。計測の`added_count`は今のまま加わった写真だけ）。係は成功の回だけ`lastApplied`に覚え、最初の画面が件数の画面の先頭に結果の文を出す（終わったら最初の画面に戻して結果を出す＝問3で利用者が決めた。覚えの置き場と消える時機はClaudeが決めた）。アルバムが消えた・作り直したときに消すのはタスク15.8で、入れた写真が減ったときに消すのはその後の画面の直しで足した（下の段）。
- 一覧と結果の覚え（タスク15.8）：一覧の画面は係の`manageLists`で読む。読み方は`reviewCandidates`と同じ（状態の行→OFF・全写真の門→`scanTargets`→記録の全部→`inLibraryOrder`）。関係で追加済み（手・自動の両方）と除外に分けて返す。書き込みはせず、読めないときも送らない（案で利用者が承認した）。結果の覚え（`lastApplied`）を消す時機は3つ足した。時機は、開いたときの比較・外す途中・作り直し（記録と違うアルバムを作った回）の3つ。前の2つはアルバムが消えたと分かったとき。どれも案で利用者が承認した。作り直すと前の写真は確認待ちへ戻り、「N枚…入れました」が嘘になるため。消す行は名前を消す行の隣に置いた（Claudeが決めた）。確定の途中の`decideAlbum`の消えたの所は、足さない（確定が列の先頭で先に消すため）。
- 入れた写真が減ったとき（2026-12-08の画面の直し）：結果の覚え（`lastApplied`）を、追加済みが減ったときにも消す。アプリでアルバムから外せた回は、1枚でも外したら消す（利用者が決めた）。開いたときの比較では、写真アプリで外した・消した写真があり、記録へ書けた回に消す（案で利用者が承認した）。追加済みでなかった回・外せなかった回・書けなかった回・消えた除外だけの回は消さない（案で利用者が承認した。タスク18.2からは、取れない除外があるだけの回は何も書かず、除外の時刻を外しただけの回も消さない）。外せたのに記録に書けなかった回は、次に開いたときの比較で消える（コードを読んだだけで流していない）。
- 帯とシートの字の色（2026-12-08の画面の直し）：確認の画面の下の帯と、同じ名前のアルバムのシートは、字を`.primary`にした。下地がOSの色で替わり、ライト表示では白っぽくなるため（案で利用者が承認した）。空色の下地に置く字と、札（`.ultraThinMaterial`）の白い字は変えていない。
- タブの帯の分の余白（2026-12-27・タスク22.2の途中の直し）：プロフィールから開いた画面には、アプリのタブの帯（`MainTabView`の`floatingTabBar`）が重なるので、`skyAlbumTabBarInset`で下に余白を取る。設定から開いた画面はシートで帯が無いので取らない。入口が`isUnderTabBar`を渡し、最初の画面から確認・一覧の画面へ渡していく。確認の画面では、確定の帯の外側に付ける。
- 件数の画面の添え物（タスク15.5）：`overviewDetails`は係の列に並べ、スキャン中の印では断らない（係は状態を件数に替えてから印を下ろすので、断るとスキャンの直後の読みが空振りする）。順は、置き場があるか→状態の行（ON・全写真・初回スキャン済みでなければ`nil`。読めないときも`nil`）→記録の大きさ→判定の版→記録の全部→ほかの版があるときだけ、スキャンの範囲の写真の並びを読んで`hasOtherVersion`で絞る（ふだんは写真の並びを読まない）。書かず・送らず・状態も最後の回も変えない（`refresh`を通さない。通すと画面がまた読む）。初回スキャン済みの端末では、この口が判定を組むことがある（「判定は初めてのスキャンまで組まない」を、この場合だけ緩める。2026-12-08の利用者の決定）。組めない・読めないときは「ほかの版なし」として大きさだけ返す（知らせを出さないだけ）。読む時機は最初の画面が決める。開いたときの読みが終わった後に1回、その後は件数でない状態から件数に替わったときだけ読み、件数から件数への流れでは読まない（確認の画面で1枚選ぶたびに件数が流れるため）。呼ぶのは最初の画面だけで、係の起動と復帰の処理は呼ばない（10.16）。画面を開いたまま復帰して、件数でない状態から件数に替わったときは、最初の画面が読む見込み（コードを読んだだけ）。
- 件数の画面のボタンを出す時機と戻ったときの位置（2026-12-18の画面の直し・どちらも利用者が選んだ）：添え物とオンに戻した後のアルバムの今の名前は、件数の画面が出た後に届く。届くと行が足されてボタンが下へずれる（2026-12-16の実機で押し間違えた）。最初の画面は`actionsReady`を持ち、添え物の読みを始めたら下ろし、返ったら（答えが`nil`でも）立てる。オンにした後の見比べ（`enable`の中の`refreshOnOpen`）の間も下ろしたまま。件数から件数への流れでは読まないので下ろさない。件数の画面は、下りている間、ボタンの場所に文の無い回る印を出す（件数の行は待たずに出す＝2026-12-04の問3は変えない）。確認の画面・一覧の画面から戻ったときは、離れている間に中身（題・行・操作）が変わっていれば先頭へ送り、変わっていなければ位置を変えない。下へ送ったまま確定すると先頭の結果の文が見えず、確定のボタンがあった所に別のボタンが来るため。
- 件数の画面を出したまま並びが変わったとき（2026-12-27の画面の直し・利用者が選んだ）：差分などで行か操作が増減すると、一瞬ボタンを隠して文の無い回る印を重ね、新しい並びで出し直す。並びは`layout(of:)`（題・行の種類・操作。枚数・名前・大きさの値は除く）で比べる。ボタンは取り除かずに隠す（開いている確認・一覧の画面の入口や、消去の確認の窓の根元を消さないため）。隠す長さは0.6秒（Claudeが決めた・測っていない）。`actionsReady`の意味は変えない。
- 記録が読めない・書けない画面の「もう一度」（2026-12-27の画面の直し・利用者が選んだ）：押すと開いたときと同じ比較（`refreshOnOpen`）をもう1回並べる。読み直しの間は、ボタンの代わりに回る印を出す（Claudeが決めた）。読めない記録では「もう一度」・「記録を消す」とし、効かない「オフにする」は置かない。ほかは「もう一度」・「オフにする」。記録がオフのままなら、説明の画面に戻る。
- VoiceOverの何枚目か（2026-12-27の画面の直し・利用者が選んだ）：確認の画面と一覧の画面の1枚ごとのボタンは、「空の写真、3枚目、入れない」のように、区画の呼び名・区画の中の番号・ボタンの文の順で読む（`photoLabel`）。見える文は変えない。
- 端末の状態の本物は`SystemDeviceConditions`。作るときに、知らせの係と、温度・低電力を聞く口を受け取る（既定は既定の係と`ProcessInfo`。テストで差し替える）。温度はserious以上を「高い」にし、OSが知らない段もseriousとの大小で振り分ける（12.4）。
- 温度と低電力は「高い／ふつう」「オン／オフ」が前と変わったときだけ流し、メモリの警告は来るたびに流す（12.3〜12.6）。知らせを受けたら中身は読まず、その場でOSへ聞き直す。
- `events()`は呼ぶたびに別の流れを返す。登録の前に温度を読み（SDKのヘッダーの決まり）、登録の後で温度と低電力を読み直して前の値にする。読むのをやめる（読む`Task`を止める・流れを手放す）と、受け取りを外す。
- 使う側は、先に`events()`で流れを取り、その後で今の値を読む（逆の順より取りこぼしのすき間が狭い。すき間は無くならない）。

### 続ける許可（`Services/SkyScanContinuation.swift`・段階3）— 17.1〜17.20

係はOSの型を知らない。OSの`BGContinuedProcessingTask`は、口の向こう側に置く。

```swift
/// 渡された許可（OSの札の代わりに持つ。テストでは偽物）
protocol SkyScanGrant: Sendable {
    func report(done: Int, total: Int)      // 進み具合。どのスレッドからでも呼べる
    func complete(success: Bool)            // 終わりを伝える。何度呼んでも、伝わるのは最初の1回だけ
}
/// 許可を頼む口
@MainActor protocol SkyScanContinuing {
    /// すぐ戻る。断られたら何も呼ばない。onGranted は多くて1回、onExpired はその後に多くて1回。どちらも主スレッド
    /// 返す口は、まだ渡されていない頼みを取り消す
    func request(
        onGranted: @escaping @MainActor (any SkyScanGrant) -> Void, onExpired: @escaping @MainActor () -> Void
    ) -> @MainActor () -> Void
}
struct SkyScanNoContinuing: SkyScanContinuing      // iOS 25以下。何もしない
@available(iOS 26.0, *) struct SkyScanSystemContinuing: SkyScanContinuing   // 本物
/// 1回の判定の「続ける」の状態（頼んだ → 渡された → 終わった）と、済んだ枚数
@MainActor final class SkyScanContinuation
```

**頼み方（本物）**

- IDは回ごとに`com.yoshidometoru.Soramoyou.skyAlbumScan.<UUID>`。`Info.plist`の`BGTaskSchedulerPermittedIdentifiers`には、末尾を`*`にした1つを足す。同じIDを2回登録するとOSがアプリを落とすので、使い回さない。
- 登録は、使うときに主スレッドの列（`using: .main`）で行う。`expirationHandler`は、札を渡された処理の中で、ほかの何より先に入れる（入れないと、期限切れのときに知らせが来ず、失敗として終わるため）。期限切れの知らせは主スレッドへ渡し直す。
- 頼み方は`.fail`（すぐ走れなければ断られる）。`.queue`だと、判定が終わった後に許可だけが渡り、中身の無い表示が出うる。
- iOS 27以上は`submitTaskRequest(_:)`（主スレッドから呼ばない決まり）、iOS 26は`submit(_:)`。どちらも主スレッドの外で呼ぶ。
- 題は「空の写真の判定」、副題は「そらもよう」（17.14）。OSの「…は15%完了しました」の文に入る前提の言い方にした。

**いつ頼むか（D24）**

利用者がボタンを押した時点（`startScan`の中・列に並べる前）で頼む。返事は待たない（17.2）。12/31の測定では、頼んでから約0.01秒で渡った。押してすぐ離れても続けられるように、写真の並びと記録を読み終えるのを待たずに頼む。渡る前に背面へ回ったら、今までどおり止まる（17.4）。

この時点では、判定を始められない回（OFF・許可なし・種類違い・判定を組めない・記録の失敗・世代違い）にも許可が渡りうる。`runScan`の全部を1つの関数で包み、どの道で戻っても、包んだ側の1か所で終わりを返す（17.12）。対象が0枚の回では、OSの表示が一瞬出て消えることがある。対象の枚数が決まるまでは、OSに枚数を知らせない。

**動きの表**

| きっかけ | 続ける許可 | 係の動き |
|---|---|---|
| 背面に回った | 無し | 今と同じ（世代を進めて止める・D11） |
| 背面に回った | あり | 世代を進めず、止めない。背面で続けている印を立てる。譲る番号（`yieldGeneration`）を進め、後ろに並んだ差分を始めさせない（17.5） |
| 前面に戻った | どちらでも | 背面で続けている印を下ろす |
| 許可が渡った | — | 済んだ枚数と対象の枚数を知らせ、画面の文を替える。もう終わった回・止まる途中の回なら、すぐ終わりを返す |
| 許可が終わった・前面 | あり→無し | 終わりを返し、判定は続ける（17.7）。その後に背面へ回れば止まる |
| 許可が終わった・背面 | あり→無し | 世代を進めて止める。判定中の写真を未処理にして保存した後で、終わりを返す（17.6） |
| 回し終えた・中断・OFF・記録の消去・失敗 | あり | 今の道のまま閉じ、最後に終わりを返す（17.12） |
| 温度が高い・背面 | あり | 今と同じく一時止める。進みが止まるので、OSが許可を終わらせうる。そのときは「許可が終わった・背面」 |
| メモリの警告 | あり | 今と同じく止まり、終わりを返す |

**終わりを返す順（17.12）**：流れが閉じる（写真の記録は保存済み） → `finishScan`（計測と最後の回） → 初回を回し終えた回なら初回スキャン済みの保存 → `complete` → 表示を今に合わせる。表示のための件数の読み直しは写真が多いと時間がかかるので、保存が済んだら先に返す。早く戻る道は、包んだ側が返す（`complete`は2回目から何もしない）。保存より先に返すと、OSがアプリを眠らせ、初回スキャン済みが残らない恐れがある（12/31の測定で、返した後に書く形の道具の結果が残らなかった。理由は未確認）。`success`は、回し終えて保存もできたときだけ`true`。

**背面で始めないもの（17.5）**：後ろに並んだ差分は、譲る番号で始めずに終わる（今の仕組み）。画面を開いたときの比較は、列の番が来たときに背面で続けている印が立っていれば、比べずに終わる。ボタンを押したときに判定中だった差分は、今の仕組みで先に譲る。譲る前の自動追加（判定できた分を入れる）は、渡す直前の確かめ（`mayAutoAdd`）に「背面で続けている印が立っていない」を足し、背面では入れない。どれも、次に戻った3秒後の差分スキャンが拾う（自動で入れなかった写真は、確認待ちに残る）。印を下ろす知らせ（`willEnterForegroundNotification`）は、背面の知らせと一緒に受け取り、印が立っている間は外さない。

**開き直した後の「再開」（17.20）**：最後の回（`lastScan`）はメモリだけなので、アプリが終わると「判定を止めました」は出せない。記録の形は変えず、今ある記録から見分ける。表示を今に合わせるとき、初回スキャンの前（`readyForInitialScan`）なら件数を読み、判定済み（空・保留・非該当）が1枚以上なら`@Published private(set) var hasUnfinishedInitialScan`を`true`にする（`state`より先に入れる。読めなければ`false`）。`readyContent`は、最後の回が無いか判定を組めなかった回のときに、この印を見て、「写真をスキャン」と`initialScanHint`の代わりに、「再開」（`resume(.initial)`）と`resumeHint`を出す。文は今あるものを使う。iOS 25以下でも同じに動く。「新しい写真を判定」の残りは差分スキャンが拾い、再スキャンの残りは、今ある「もう一度ぜんぶ判定する」が続きだけを判定するので、足さない。

**進み具合（17.11）**：`SkyPhotoScanner.start`に、1枚終えるごとに呼ぶ口（`onPhotoFinished`・既定は無し）を足す。呼ぶのは判定の子の処理が1つ返ったとき。進み具合の流れ・100枚ごとの保存（D15）・画面の更新は変えない。済んだ枚数は鍵つきの数え役が持ち、許可が渡った後は1枚ごとに`report`する。

**画面の文（17.15・17.16）**：係に`@Published private(set) var continuesAfterLeaving`（許可がある間だけ`true`）を足し、`scanningContent`が、今の文`scanningNote`か新しい`scanningNoteContinuing`（「ほかのアプリに移っても、しばらく続きます。途中で止まったら、続きから再開できます。」）を選ぶ。判定の始めは今の文で出て、許可が渡ると替わる。替わるときは、今ある決まりで、「中断」が一瞬隠れて出直すことがある。OSに渡す題も`SkyAlbumCopy`に置き、使わない言葉の試験に掛ける。画面を自動で消さない係（`SkyAlbumScreenAwake`）は変えない。

**計測（17.17）**：`scanFinished`に、利用者が始めた回だけ`ran_in_background`と`stopped_by_os`を足す（差分には付けない）。`ran_in_background`は、背面で続けている印が立っている間に1枚以上終えたか。`stopped_by_os`は、背面で許可が終わったために止まったか（その前に回し終えていれば`false`）。許可の終わりが、時間切れ・停止・問いへの無回答のどれかは、OSから分からないので分けない。

**限り**

- アプリが眠らないので、ほかの部品（広告・通信の見張りなど）も背面で動き続けうる。実機の確かめで、音や通信が続かないかを見る。
- OSの設定で「Appのバックグラウンド更新」を切った人には、許可が下りないことがある（ヘッダーの説明）。今までどおり止まる。
- 許可の終わりから、保存を終えるまでに使える時間は公開されていない。12/31に測る道具で、OSの表示から止めて0.16秒で保存を終えた（1回）。製品の道で、止めてから終わりを返すまでの秒は、実機の確かめで見る。間に合わなくても、失うのは保存前の100枚までの判定だけ（17.10）。
- 中断したときにOSの表示が「失敗」と出るかは、未確認。実機で見て、おかしければ`success`の決め方を利用者に聞く。

### 設定の値（`Services/SkyAlbumConfiguration.swift`）— 1.16, 11.2, 11.11, 11.12, 12.1, 12.2

```swift
struct SkyAlbumConfiguration: Equatable, Sendable {
    var classifier: SkyClassifierSettings          // 門6で決めた値（1.16・D13・D15）。判定の版は持たない
    var scanScope: SkyScanScope                    // D1・D2・D3・D19
    var scanPolicy: SkyScanPolicy                  // D14・D15
    var albumTitle: String                         // 「そらもよう｜空」（D22）
    var addShowsSystemConfirmation: Bool?          // 1.22の結果。true か nil の間は自動追加をしない（11.11）
    var highConfidenceThreshold: Double? { get }   // classifier.thresholds.highConfidenceCoverage を読む。nil の間は自動追加のトグルを出さない（11.2）
}
/// 判定を組むための値。iOS 17以上はRevision2・iOS 16はRevision1（D13）・長辺768・線と規則の版（D15）
struct SkyClassifierSettings: Equatable, Sendable { var visionRevision: Int; var inputLongSide: Int; var thresholds: SkyVerdictThresholds; var rulesVersion: Int }
```

- 上の1行書きは、タスク7.3で初めの案から3つ変えた。①`classifierVersion`を、判定を組むための値（`SkyClassifierSettings`）に置き換えた。実際の版は組んだ判定が決める（屋内・書類のラベルが無い端末では「空の面積・revisionなし」になる）ので、設定に版を持たせると組んだ判定の版と食い違いうる。版を比べるときは、組んだ判定の`version`を使う。②`highConfidenceThreshold`は別に持たず、規則の線の高信頼度から読む（同じ値の写しを持たない）。③`SkyScanScope`に、非表示・パソコンから同期した写真・バーストの残りの3つを足した（D19を値で表すため）。`SkyScanScope`と`SkyScanPolicy`の型は、値と同じ設定のファイルに置いた。規則の版の最初の値は1で、2026-12-16の規則の見直しで2に、2026-12-17の空の面積の線の見直しで3に上げた（D15）。2026-12-23に高信頼度の線を入れて4に上げた（D17・タスク18.3）。設定から判定を組む口（`makeClassifier`）も足した。

- 自動追加のトグルを出すのは、`highConfidenceThreshold`が入り、かつ`addShowsSystemConfirmation == false`のときだけ。値は本書で決めない。
- 自動追加の画面（2026-12-26に利用者が案を承認した・タスク21.4）:
  - トグルは件数の画面だけに、一覧の入口の後ろ・「オフにする」の前に、説明の文と一緒に札で出す。添え物（`overviewDetails`）を読めるまでと、読めなかったときは出さない。アルバムをまだ作っていなくても出す（入らないことは説明の文で言う・11.7）。オン・オフで説明の文を変えない（下のボタンがずれるため）。
  - 切り替え（`SkyAlbumHomeViewModel.setAutoAdd`）は、押した向きをすぐ見せ、保存が返るまでトグルだけを押せなくし、返ったら係の値に合わせる。保存の間の2回目は係を呼ばない。係の口は`Task`の外で呼ぶ（OFFを押したその場で効かせるため）。
  - 件数の行は`autoAdded`（今入っている自動の分の全部）。トグルを出す端末では0枚でも出し、出さない端末でも1枚以上なら出す。
  - 「アルバムに入れた写真」の一覧は、自動の写真が1枚以上あるときだけ「自動で入れた写真」「確かめて入れた写真」の見出しで分ける（0枚の区画は出さない。並びは新しい順のまま）。外し方は変えない。
  - 自動で入れるのに失敗しても、画面では知らせない（候補に残り、説明の文にも書くため）。
- トグルを出すかは`offersAutoAdd(builtVersion:)`で答える（タスク18.3）。線が入り、`addShowsSystemConfirmation == false`で、組んだ判定の版が組み合わせ（`.combined`）のときだけ`true`。屋内・書類のラベルが無い端末（版が「空の面積」）と、判定を組めなかったとき（`nil`）は出さない（11.12）。タスク21.2と21.4はこの口を呼ぶ。
- `scanScope`の値は2026-11-23に決めた。Live Photoを入れ（D1）、スクリーンショットを外す（D3）。期間と枚数の上限は`nil`にする（D2）。非表示・パソコンから同期した写真・バーストの残りは入れない（D19）。

### 文言（`Utils/SkyAlbumCopy.swift`）— 3.4, 10.15, 13.1〜13.8（許可・件数・エラーの文は 4.x・5.4・6.4・8.18・8.20・12.x の画面が使う）

```swift
enum SkyAlbumCopy {
    /// 名前を含まない文（78。タスク13.2の35＋タスク13.3の43）
    enum Key: CaseIterable, Sendable {
        case settingsSectionTitle, featureName                                   // 設定画面
        case enableButton, enableHint                                            // 説明の画面
        case permissionContinueButton, openSettingsButton                        // 許可の画面
        case scanButton, newPhotosButton, rescanButton, pauseButton, resumeButton, reviewTitle, addedListTitle, excludedListTitle
        case disableButton, eraseRecordsButton, eraseConfirmButton, albumNameLabel // 本機能の画面
        case skySectionTitle, holdSectionTitle, holdSectionNote, skyPhotoName, holdPhotoName, dropButton, dropHint, adoptButton, undoChoiceButton, confirmAddButton // 候補の確認
        case conflictTitle, conflictUseButton, conflictCreateButton              // 同じ名前のアルバム（8.6）
        case removeButton, removeConfirmMessage, removeConfirmAction, undoExcludeButton, albumMissingTitle, recreateButton // 追加済みと除外の一覧
        case permissionRationaleTitle, permissionNextHint, permissionOptionalNote, unavailableTitle, limitedReason, deniedReason, restrictedReason
        case settingsHowTo, fullAccessOptionName, fullAccessOptionLegacyName      // 許可の状態ごとの説明（タスク13.3）
        case initialScanHint, scanningTitle, scanningNote, progressTotalLabel, progressJudgedLabel, nonSkyLabel, pendingLabel, pendingNote
        case pendingICloudOnly, pendingLoadFailed, pendingPermissionChanged, pendingInterrupted, iCloudOnlyNote, pausedTitle, resumeHint
        case pausedThermalMessage, scanStoppedTitle, lowPowerNotice, scanFinishedTitle, checkBeforeAddingNote, rescanAvailableMessage, storageUsageLabel // スキャンの進み具合・件数・止まったとき（タスク13.3）
        case retryButton, retryAddButton, createFailedTitle, removeFailedTitle, restoreFailedTitle, eraseFailedTitle, albumMissingMessage // 失敗したとき（タスク13.3）
        case errorPermission, errorStorageFull, errorStoreUnreadable, errorDeclined, errorTryAgain // エラーの理由（errorKeyで引く・タスク13.3）
    }
    /// アルバムの名前を含む文（7）。名前は引数で受ける
    enum AlbumNameKey: CaseIterable, Sendable {
        case featureSubtitle, distinction, disableNote, eraseConfirmMessage, conflictMessage, removeConfirmTitle
        case createdButNotRecorded                                               // 作れたが記録に書けなかった（タスク12.1の申し送り・タスク13.3）
    }
    /// 印（SF Symbolsの名前）
    enum Symbol: CaseIterable, Sendable { case settingsSection, removeFromAlbum }
    /// 説明の画面に、この順で全部並べる文（3.4の5項目＋10.15の時機の文・タスク13.3）
    enum Explanation: CaseIterable, Sendable { case explainOnDevice, explainOneAlbum, explainNoChange, explainFullAccess, explainMayBeWrong, explainTiming }
    /// 数を1つ含む文／数とアルバムの名前を含む文（タスク13.3）
    enum CountKey: CaseIterable, Sendable { case photoCount, awaitingReviewCount, addFailedCount, photoNumber }
    enum CountAlbumKey: CaseIterable, Sendable { case confirmAddSummary, addedSummary }
    static func text(_ key: Key) -> String
    static func text(_ key: AlbumNameKey, albumName: String) -> String
    static func text(_ item: Explanation) -> String
    static func text(_ key: CountKey, count: Int) -> String
    static func text(_ key: CountAlbumKey, count: Int, albumName: String) -> String
    static func storageSizeText(bytes: Int64) -> String                   // 12.9。「約1.2 MB」
    static func pendingReasonKey(_ reason: SkyPendingReason) -> Key       // 6.4
    static func errorKey(_ error: SkyAlbumError) -> Key?                  // 13.8。cancelled は nil（文を出さない）
    static func symbol(_ symbol: Symbol) -> String
}
```

- 画面は文言をここからだけ読む。キーから文を引く関数にし（`default`の無い`switch`）、単体テストの表がキーの全種類をちょうど1回ずつ覆うかを確かめる（手書きの一覧は、入れ忘れても緑になるため・タスク13.2）。
- 名前を含む文は、名前を`albumName`で受ける。画面は係の`albumTitle`（写真アプリでの今の名前・8.13）を渡す。設定の`albumTitle`は作る前の決まった名前（D22）で、文言の型に直書きしない。アルバムがまだ無いときに渡す名前は、画面のタスク（15.x）で決める。タスク15.1で決めた。説明の画面の区別の文には、係の`albumTitle`があればそれを、無ければ設定の`albumTitle`を渡す（案で利用者が承認した）。設定画面の行の補足（`featureSubtitle`）には、設定の`albumTitle`を渡す（設定を開くだけで本番の係を作らないため。Claudeが決めた）。
- 機能の名前は「空の写真を写真アプリのアルバムへ」（2026-11-30の利用者の決定・タスク13.2）。言葉の決まり（13.1〜13.5）と禁じる言葉・印は、tasks.mdの13.2の結果の行。
- タスク13.2で作ったのは、名前・題・ボタン・区別の文（13.4）・外す／消すの確認（13.5・9.5・3.7・3.9）。タスク13.3で、説明の5項目と時機の文（3.4・13.6・13.7・10.15）・許可の状態ごとの説明（4.1・4.6・4.7・4.9・4.10・4.12）・件数・進み具合・結果・エラーの文（13.8）を同じ型と表に足した。文は合わせて97で、13.3の56は2026-12-01に利用者が承認した（案の55と、4.7の答えで足した1つ）。
- 説明は`Explanation`の全種類を、画面（タスク15.1）がこの順に回す（Keyに入れて画面用の並びを手で書くと、入れ忘れても緑になるため）。説明の画面には、区別の文（`AlbumNameKey.distinction`）を別に並べる。許可の理由の画面（4.1）の本文は`explainFullAccess`を使う。`featureSubtitle`は、説明の画面でなく設定画面の行の補足に置いた（文言の型の注釈と合わせた。タスク15.1でClaudeが決めた）。
- 数を含む文は、署名ごとに列挙を分ける（数1つ＝`CountKey`／数と名前＝`CountAlbumKey`）。数を2つ含む文は作らず、見出しの行と「{数}枚」の行に分ける（2026-12-01の利用者の決定）。数は3桁ごとに「,」を入れた決まった書き方にし、大きさは整数の計算だけで「約1.2 MB」の形にする（1000で1段・小数1桁・四捨五入は1回・KBからTB・0と負の数は「約0.0 KB」。どちらも端末の言語に左右されない。Claudeの決定）。
- 写し：`pendingReasonKey`は未処理の理由の4つを名前のキーへ写す（`loadFailed`は判定器が投げた写真も含むので「読み込めなかった写真」）。`errorKey`はエラーを理由の文のキーへ写し、失敗した操作の題は画面が選んでその下に添える。`permissionInsufficient`は状態ごとに写さず全部を`errorPermission`にする（状態ごとの区画は係の`needsPermission`から画面が出す。Claudeの決定）。`storageFull`と写真の側の`notEnoughSpace`は同じ`errorStorageFull`で、記録の消去を勧めない（上の記録の節の決まり）。`accessDenied`は許可の文へ回す（`createFailed(.accessDenied)`はタスク12.1の申し送り）。`cancelled`は`nil`。`classifierUnavailable`は`errorTryAgain`（タスク15.1の問1）。
- ほかのキーの文を差し込む文は、型の中で`text(Key.x)`を引いて差し込む（ボタンの文を変えても、案内が古い名前のまま残らない）。4.7の選択肢の名前は`fullAccessOptionName`（「フルアクセス」）と`fullAccessOptionLegacyName`（「すべての写真」）の2つに分け（括弧を重ねないため。Claudeの決定）、変え方の文（`settingsHowTo`）は両方を書く（2026-12-01の利用者の決定）。「フルアクセス」の根拠は、リポにあるiOS 27の実機の記録だけ（iOS 16〜26は見ていない）。
- 言葉の決まりの足し（タスク13.3）：約束の語10（精度の「必ず」「確実」「正確」「100%」「完璧」と、時機の「撮ってすぐ」「撮影の直後」「すぐに追加」「バックグラウンド」「閉じていても」）を全部の文で使わない（2026-12-01の利用者の決定）。「削除」を書くのは`explainNoChange`の1行だけ（13.6）。止まった理由（メモリの警告・アプリを閉じた）の文は持たない（`stopped(nil)`は理由を持たない。Claudeの決定）。
- `createdButNotRecorded`（作れたが記録に書けなかった）を出す条件は、エラーの種類だけでは見分けられない（記録を開くときの空き容量の不足も`storageFull`になる）ので、タスク14.5・15.7で決める。0枚のときの文・8.20の枚数・アルバムがまだ無いときに渡す名前・`storeUnreadable`の案内先も、画面のタスクで決める（Claudeの決定）。
- タスク15.7で決めた：`createdButNotRecorded`は出さない（係は見分けない。記録の失敗で確認の画面ごと戻される見込みで、次の確定で同じ名前の選択が出る。案で利用者が承認した）。入れる写真が0枚なら確定の帯を出さない（文を足さない。問1で利用者が決めた）。8.20の枚数は「加わった＋もう入っていた」（案で利用者が承認した）。アルバムがまだ無いときに渡す名前は、係の`albumTitle`、無ければ設定の`albumTitle`（15.1の決め方を使い回す。Claudeが決めた）。同じ名前の選択に「やめる」の文は足さず、下へ引いて閉じる（問2で利用者が決めた）。確定・同じ名前・失敗・終わりの文は、13.2・13.3で作った文だけを使う（文言は変えていない）。`storeUnreadable`の案内先は、まだ決めていない。

### 段階0の試作（`DebugTools/SkyAlbumLab/`・ファイル全体を`#if DEBUG`）— 1.1〜1.25

- **SkyClassifierPoCRunner**: 評価用写真を、正解の区分ごとのアルバムから読む（D18）。中身は試作の中の読み取り専用の関数で読み、アルバムの口は使わない（1.1）。写真ごとに信号を1回取り、しきい値と画像の大きさを掃引する。
- 出すのは、適合率・再現率・区分ごとの誤り・1枚の時間・ピークのメモリ（1.12〜1.14・1.19）。機種とiOSの版を添える。
- 方式Aの前に`supportedIdentifiers()`を記録する。空・雲のラベルが無ければ、方式Aの数字を出さない（1.7・1.8）。iOS 17以降の端末では、Revision1と2の両方を測る（D13）。
- **SkyAlbumWriteProbe**: 試作の素材の写真だけを使う（1.20）。作成・追加・外す・2回の追加で、確認の表示（開発者が見て記録）・編集日時・変更履歴・重なり・書く前後の印の見分けを記録する（1.22〜1.24）。
- **並びの手（8.23の門・2026-12-18に足す）**: 今の7つの手の順は変えず、別の並びとして足す。素材は3枚（上限3）。手は、作る→1枚目を後ろに足す→2枚目を後ろに足す（末尾に付くか＝今の動きの確かめ）→3枚目を先頭に差し込む→2枚を外して、2枚まとめて先頭に差し込む（並びが保たれるか）→もうある1枚を差し込む（落ちうるので最後）→片付け。手ごとに、素材の位置の数（識別子は書かない）・枚数と重なり・確認の表示・変更履歴・書く前後の印の見分けを記録する。片付けの前に、写真アプリの見た目の並びも開発者が見る（要件は見た目の先頭のため）。行き先：先頭に入る・確認の表示が出ない・印の見分けが`addAssets`と同じなら、実装へ進む。先頭に来ない・写真アプリの見た目が変わらない・確認の表示が出る・印の見分けが違うときは、実装せずに利用者に聞き直す。もうある写真で落ちる・重なるときは、本番では規則で必ず外すので記録だけにする（落ちなくても外す）。書いていない結果のときも、実装せずに聞き直す。
- 最後に試作のアルバムを片付ける（1.25）。アルバムを消す処理は、この試作の中にだけ置く。
- 結果は画面と、アプリの中のファイルに出す。評価用写真・正解・結果を、リポジトリと外部のサービスへ出さない（1.11）。
- 入口は、設定画面の`#if DEBUG`の行だけ。方式Bのシミュレーター用は`SoramoyouTests/SkyClassifierPoCHarnessTests.swift`に置く（入力のフォルダが無ければスキップ）。

## Data Models

### Domain Model

- 集約は「端末の記録」1つ。根は`SkyAlbumStoreState`で、`SkyPhotoRecord`の集まりを持つ。
- 写真ごとの状態は、判定（`SkyJudgeOutcome`）とアルバムとの関係（`SkyAlbumMembership`）の2つの軸で持つ。判定し直しても関係は変わらない（R6）。除外の出どころ（本機能の画面・写真アプリ）は記録に残さず、計測の`source`だけに出す（14.2）。

### Logical Data Model（Core Data・D8）

| エンティティ | 属性 | 備考 |
|---|---|---|
| SkyPhotoRecordEntity | photoID（String・一意・索引）・verdict（空・保留・非該当・未処理）・isHighConfidence | 判定の結果（2.1・11.3） |
| | versionMethod・versionRevision・versionRules・pendingReason | 判定の版（2.2）・未処理の理由（6.4） |
| | membership（無し・追加済み・自動の追加済み・除外）・reviewChoice・needsRejudge・updatedAt | 9・D10・10.9・14.2の日時 |
| | deletionNoticedAt（日時・省ける） | 除外の写真が消えたと分かった時刻（9.16・R12・タスク18.2）。無い記録は「時刻なし」 |
| | judgedModificationDate（日時・省ける） | 判定したときの写真の編集日時（10.9・14.2・タスク21.5）。無い記録は「比べられない」 |
| SkyAlbumStateEntity（1行） | isEnabled・isAutoAddEnabled・initialScanCompleted・albumID | ON/OFF・8.1 |
| | changeToken・pendingSelfWrites（Binary） | `NSSecureCoding`で固めた印・書き込みの窓（窓の一覧は、前後の印のバイトと写真の識別子をバイナリの属性リストに固める・タスク9.1） |
| | lastSeenAuthorization（String・省ける） | 最後に読んだ全写真の許可の状態（起動をまたいで比べる基準・タスク14.2）。知らない値は読めない記録 |

- 位置情報・撮影日時・ファイル名・スコアの数値・画像は持たない（2.8・14.2・14.5）。
- 写真が数万枚でも、1件ずつの更新と索引で引ける。全体を書き直すことは無い。
- 表の属性は、14.2の列挙にすべて入っている（2026-11-23に14.2を直した。編集日時は2026-12-27に足した）。属性を足すときは、14.2も直す。
- 自動の移行の2つの旗は明示する。省ける属性を足すだけの変更は自動で移せて記録が残り、型を変えるなど移せない変更は`storeUnreadable`になって主のファイルは変わらない（タスク9.2のシミュレーターのテスト。アプリを更新した端末では確かめていない）。

## Error Handling

| 種類 | 例 | 応え方 |
|---|---|---|
| 許可 | 全写真から下がった・未決定 | 処理を止め、記録を保つ。画面に許可の案内を出す（4.12）。勝手に求めない |
| アルバム | IDのアルバムが無い | `albumMissing`を表示し、自動追加を止める。作り直しは利用者が確定する（8.8・8.9） |
| 追加 | OSのエラー・断られた・空き容量 | 加えられなかった写真は追加済みにしない。件数とやり直しの操作を出す（8.17〜8.19） |
| 記録 | 読めない・空き容量の不足 | 上書きしない。`storeUnavailable`で消去を選ばせ、空き容量の不足を示す（12.7） |
| 取り出し・変更履歴 | iCloudにしか無い・失敗・判定器が投げた・印の期限切れ | 未処理に分けてほかを続ける（6.2・6.3。判定器が投げた写真は「取り出しに失敗した」の未処理・タスク11.3。前に判定済みの写真は前の判定を残す・R6）。履歴は全件の突き合わせに切り替える |
| 端末 | メモリの警告・温度 | 停止か一時停止にし、理由を示す（12.3・12.4） |
| 判定 | 判定の部品を組めなかった（Visionのラベル一覧が読めない・使えるrevisionが無い） | スキャンを始めず、記録に何も書かない。表示は今に合わせ（`storeUnavailable`にしない）、止まった理由（`classifierUnavailable`）を最後の回に残す。`sky_album_error`（`unknown`）を送り、次に始めたら組み直す（タスク15.1の問1） |

### Monitoring

- 計測は`SkyAlbumAnalytics`だけから送る。値は列挙・整数・真偽値だけで、自由な文字列の口を作らない（P8・15.2・15.3）。
- イベントは要件15の表の8つで、名前とパラメータは表のとおり。`reason`の`store_unreadable`（D20）と、`kind`の`new_photos`（D9）は表に足した。
- `ms_per_photo`は、平均を10ミリ秒単位に丸める（15.2）。整数で四捨五入し、判定が0枚の回は付けない（タスク13.1の利用者の決定）。
- `ran_in_background`・`stopped_by_os`（段階3・17.17）は真偽値で、利用者が始めた回の`sky_album_scan_finished`だけに付ける。背面は前面の約3〜5倍かかった（2026-12-31・1台）ので、`ms_per_photo`は`ran_in_background`で分けて読む。
- ログとCrashlyticsへ渡すのは、`SkyAlbumError`と件数だけ。識別子・アルバムID・名前を補間しない（14.6）。
- `reason`の写し：表の4つは名前どおり。`createFailed`と`addFailed`（写真の空き容量の不足も）は`add_failed`、`loadFailed`・`removeFailed`・`saveFailed`・`historyUnavailable`・`classifierUnavailable`（タスク15.1の問1）は`unknown`。`cancelled`は送らない（タスク13.1の利用者の決定）。
- 値の文字列は`rawValue`から作らず、`default`の無い写しの`switch`で決める（既存の型の`rawValue`はキャメルケースのため・タスク13.1）。
- ログとCrashlyticsへは`SkyAlbumAnalytics.record`が決まった文を`LoggingService.log`の警告で渡し、非致命のエラーとしては記録しない（タスク13.1の利用者の決定）。送る口は引数で差し替えられ、テストは本物へ送らない。

## Testing Strategy

すべてXCTestで書く。PhotoKit・記録・判定・端末の状態は、`SoramoyouTests/SkyAlbumFakes.swift`の偽物に替える。許可・読み取り・変更履歴・アルバムの4つの口は、1つの偽物の写真ライブラリが1つの中身でまとめて持つ（許可の低下と写真の消失を、どの口からも同じ形で見せるため）。偽物が口のコメントの約束を守るかは`SoramoyouTests/SkyAlbumFakesTests.swift`で確かめ、記録は同じ台本を本物の記録にも流して比べる。

- **規則（16.10）**: R1〜R11を表の形のテストで確かめる。写真の消失・アルバムの消失と改名・版の変化・書き込みの窓・編集日時（同じ・違う・比べられない）を含める。
- **先頭に入れる規則（8.23）**: 空のアルバム→後ろに足す・写真があるアルバム→新しい順のまま先頭・もうある写真を外す・全部もうある→書かない・頼まれた並びの重なり、を表の形のテストで確かめる。後ろに足す作りで赤になる陽性対照を付ける。偽物の写真ライブラリには、アルバムの並びを読む口だけを足す（中身の`memberIDs`は集合のまま変えず、今のテストの期待は動かさない）。
- **陽性対照（16.11）**: 規則を1つずつ破った作りをテストの中に置き、同じ表を流す。`XCTExpectFailure`の中で、毎回失敗することを確かめる。破る作りは次のとおり。
  - `reconcile`が`missing`でも除外にする（R2・タスク10.7で足した。同じタスクで足したほかの作りは、tasks.mdの10.7の結果の行）・自分で入れた写真も除外にする（R3）・消えた写真を除外にする（R4）。R3とR4はタスク10.8で足した（同じタスクで足したほかの作りは、tasks.mdの10.8の結果の行）
  - 除外を`reviewList`に残す（R1）・`mergeJudgement`が`membership`を戻す（R6）
  - `applyResult`が失敗した写真を追加済みにする（R7・タスク10.6で足した。同じタスクで足したほかの作りは、tasks.mdの10.6の結果の行）・`diffPlan`が窓の中の更新も数える（R8・タスク19.2で足した。同じタスクで足したほかの20の作りは、tasks.mdの19.2の結果の行）・`diffPlan`が編集日時を見ない、日時なしを同じと扱う（R8・タスク21.5で足す。ほかの作りはtasks.mdの21.5）・`fullResyncPlan`が消えた写真を除外にする（R8の全件の突き合わせ・タスク19.3で足した。同じタスクで足したほかの13の作りは、tasks.mdの19.3の結果の行）・`autoAddPlan`が保留を返す（R9）
  - `afterRecreate`が除外も確認待ちに戻す（R11・タスク10.9で足した。同じタスクで足したほかの作りは、tasks.mdの10.9の結果の行）
  - `scanTargets`が同じ版の判定済みも対象に入れる（R5・タスク10.2で足した。同じタスクで足したほかの8つの作りは、tasks.mdの10.2の結果の行）
  - `rescanTargets`が古い版を対象から外す（R5・タスク10.3で足した。同じタスクで足したほかの作りは、tasks.mdの10.3の結果の行）
  - `restore`が除外のまま残す（R10・タスク10.4で足した。同じタスクで足したほかの作りは、tasks.mdの10.4の結果の行）
  - `applyPlan`が採っていない保留を入れる（R7・タスク10.5で足した。同じタスクで足したほかの作りは、tasks.mdの10.5の結果の行）
- **記録**: 一時フォルダで保存してから開き直し、記録が残ること（5.7）。壊れたファイルで`storeUnreadable`になり、上書きしないこと。バックアップから外す印が付くこと（10.13）。
- **スキャン**: 偽物の読み取りで、中断・再開・メモリの警告・温度・許可の低下・iCloudにしか無い写真を流す（4.12・5.6〜5.9・6.2・12.3・12.4）。台本は36場面。タスク11.2で12場面（並び・窓・同時数・関係を保つ・保存できない・記録を読めない・取り出せない写真と判定器の失敗など）を作り、タスク11.3で、途中で許可が下がる（止めずに続ける）・未処理の理由が変わる・判定済みだけ取り出せない窓・同じ判定を書き直す、の4場面を足して、取り出せない写真と判定器の失敗の場面の期待を、未処理を書いて数える形に直した。未処理の件数は、進み具合の流れの中で比べる（陽性対照は、tasks.mdの11.2と11.3の結果の行）。タスク11.4で、途中で許可が下がる場面を止まる形に直し、14場面を足した（中断と規則での出し直し・メモリの警告・温度の一時停止・係の停止・止めるときの保存の失敗・流れの手放し・始める口を重ねる・同時2枚で止める、など）。その後、走っていないときの中断と停止・止める知らせの重なり・一時停止中のメモリの警告と手放し・走っている途中の低電力・流れを取る前の温度の変化（先に流れを取ってから温度を読む順）、の6場面を足した。項目は「知らせの受け取りを外す」を足して7つにした（陽性対照は、tasks.mdの11.4の結果の行）。
- **出口**: 偽物のアルバムと記録で台本を流す。項目は結果・呼び出し・記録の3つ。タスク12.1は準備10場面と選んだ結果の受け方13場面、タスク12.2は渡す15場面（全部を新しく加える・もう入っている・除外だけ・IDが無い・消えた・許可の不足・加えられない・消えた写真・直前と直後の印が読めない・状態や記録を読めない・保存できないなど）。タスク12.3は作り直し15場面（消えた・IDのアルバムがある〔名前の変更・二度押し〕・IDが無い・許可の不足・状態や記録を読めない・作れない・書けない・追加済みが無い・同じ名前の別のアルバムなど。続きの準備と渡す手も流す）と、改名1場面。陽性対照は、tasks.mdの12.1〜12.4の結果の行（入っている写真を飛ばさない作り＝タスク12.4の指定は、タスク12.2で前倒しした）。タスク12.4は、名前を違えた3場面と、設定の名前を出口の中で直に使う作りの陽性対照を足した。場面は名前を使う3か所（名前探し・受け方・作り直し）に1つずつで、前の場面の名前だけを差し替えた写し。場面は出口に渡す名前を持ち、既定は決まった名前。同じタスクで、受け方の改名の2場面（使うアルバムと記録のアルバムの名前が変えられた）と、受け方で名前を見直す作りの陽性対照も足した。
- **係**: 偽物の写真ライブラリ・偽物の記録・本物のスキャン（偽物の部品で組む）で台本を流す。項目は状態・記録・呼び出し・計測・スキャンの5つ（スキャンは走らせた場面だけ）。タスク14.1は16場面と、決め方の表と件数の表。16場面は、記録の無い端末での読み直し・OFFからON〔未決定・全写真で初回スキャンの前と済み・限定・拒否・制限〕・ONからOFF〔記録あり・スキャン中・記録を読めないスキャン中〕・ONのままON・保存の失敗〔ON・スキャン中のOFF〕・読めない記録・読めない件数・ONの保存待ちの間のOFF。陽性対照は、tasks.mdの14.1の結果の行。
- **窓口の門**: 全写真以外のとき、PhotoKitを呼ぶ関数が一度も呼ばれないこと（4.4）。門を外した作りでは呼ばれることを、陽性対照として確かめる。
- **計測と文言**: キーに`auth`・`token`・`secret`・`password`・`api_key`が無いこと（P6）。文言に「フォルダ」・🔖・お気に入り🔖の言葉が無いこと（13.2・13.3）。タスク13.2で、禁じる言葉・印の確かめと陽性対照を作った（文の表・名前の表・印の表・表がキーの全種類を覆う。陽性対照は、tasks.mdの13.2の結果の行）。タスク13.3で、約束の語（13.7・10.15）と差し込みを文の表の項目に足し、説明の5項目・数の表・大きさの表・未処理の理由とエラーの写しの確かめを足した（確かめは9つ。陽性対照は、tasks.mdの13.3の結果の行）。
- **段階0の目印**: PoCのファイルに独自の目印の文字列を置く。Releaseの成果物に無く、Debugにはあることを確かめる（1.3・1.21。Debugの側が陽性対照）。
- **実機（運用）**: 16.9の許可ごとの手の確かめ・12.10の実測・15.5の着弾。投稿の撮影日時と印（16.2〜16.5）は、既存のテストと手の確かめで見る（D21）。
- **Emulator**: 中身の増えた投稿を保存し、`firestore.rules:99-103`・`:164`を通ることを確かめる（16.6）。
- **続ける許可（段階3・17）**: 偽物の許可の口（渡す・断る・遅れて渡す・終わらせるを、テストが決める）と、知らせの係で確かめる。OSの本物はシミュレーターで動かないので、本物の口は薄くし、実機で確かめる。
  - 許可あり・なしの背面、前面と背面の許可の終わり、遅れて渡された許可、押した時点で頼む、写真の並びを読む間に背面へ回っても続く、始められなかった回と対象0枚も含めてどの終わり方でも終わりがちょうど1回、初回スキャン済みの保存の後に終わりを返す、背面で差分・比較・自動追加が始まらない、途中の記録があれば開き直した後も「再開」を出す、1枚ごとの知らせ、文の出し分け、計測の2つの値、`Info.plist`のIDと頼むIDの前半が同じ
  - 陽性対照: 許可があるのに止める・許可が無いのに続ける・保存の前に終わりを返す・終わりを返し忘れる・背面で並んだ差分を走らせる・背面で自動追加する・途中の記録があっても「写真をスキャン」を出す・前面の許可の終わりで止める・100枚ごとにしか知らせない

## Security, Privacy & Performance

- 画像・縮小画像・判定用の画像は、メモリの上だけで持つ（7.11・12.8・14.5）。判定の結果は、端末の記録だけに残す（14.1）。
- 本機能は情報を外へ送らないので、`PrivacyInfo.xcprivacy`の集めるデータの申告は変えない見込み。実装の後に、冒頭の手順でGrepし直す。
- `fileSizeKey`と`isExcludedFromBackup`は、Required Reason APIの一覧に無い（2026-11-23に読んだ一覧）。
- 公式は、バックアップから外す印を保証ではないと書く。古い記録が戻っても、アルバムIDと識別子が見つからず、8.8・9.9・10.12の規則で片付く。
- 判定は長辺を絞った画像で行う（12.1）。長辺は768にした（D15・方式Bの格子は長辺384まで）。同時数は実測の後に1のままと決め、許容値も同じ日に決めた（2026-12-23・D15・12.11・tasks.mdの17.8）。

## 判定表と代替案の要約

全文は`research.md`の「要件ごとの判定表」「代替案の比較」にある。

- **実現可能**: 2・3・5・12・13・14・15。**条件付き**: 1（方式Aは実機・ラベルの有無）・4（キーと許可の門）・6（縮小版の可否）・8（確認の表示・重なり）・10（1.23と期限切れ）・11（しきい値と1.22）・16（手の確かめで見る部分）。
- **要変更（軽微・2026-11-23に反映済み）**: 7.8と14.2（確認中の選択ほか）・16.2（投稿の詳細の画面）・15の表（D9・D20）。段階1の新しい写真（D9）は、5.14と5.15に足した。
- **決め直して作った（2026-12-25・タスク18.2）**: 最近削除した項目から戻した写真と、非表示を戻した写真の除外（9.9・9.15・9.16・D16・R12）。変更履歴を使う部分（30日で取り除く）が本番で動くのは、差分スキャン（タスク20.1）から。
- **解消済み**: 1.19・1.20〜1.25・2.9・9.6・10.9・10.11・13.3・13.4。
- **代替案**: ①Vision単体は工数Mで、精度はPoCで測る。②Core MLは工数L〜XLで、正解付けの人手が大きい。③写真アプリの検索への案内は工数Sだが、要件2〜11の大半が成り立たない。①と方式Bの組み合わせは、主体と一部の区別に効く見込み（PoCで測る）。

## 変わるファイルの一覧

### 新しく作るもの（置き場は案）

| path | 段階 | 中身 |
|---|---|---|
| `DebugTools/SkyAlbumLab/SkyClassifierPoCRunner.swift`・`SkyClassifierPoCView.swift` | 0 | PoCの試作（全体を`#if DEBUG`） |
| `DebugTools/SkyAlbumLab/SkyAlbumWriteProbe.swift`・`SkyAlbumWriteProbeView.swift` | 0 | 書き込みの試作（全体を`#if DEBUG`） |
| `DebugTools/SkyAlbumLab/VisionLabelSignalExtractor.swift`・`SkyCoverageSignalExtractor.swift` | 0→1 | 信号の部品。採った方だけを段階1で`Services/`へ移す |
| `Models/SkyAlbumModels.swift` | 0→1 | 値の型（段階0は`DebugTools/`に置き、段階1で移す） |
| `Services/SkyPhotoClassifier.swift` | 0→1 | 判定の口と組み合わせ（同上） |
| `Services/SkyPhotoLibraryGateway.swift`・`Services/PhotoKitSkyLibrary.swift` | 0→1 | PhotoKitの口と実装・許可の門（段階0は読み取りの口だけを`DebugTools/`に置く） |
| `Persistence/SkyAlbumRecordStore.swift` | 1 | 記録の口とCore Dataの実装（D8・モデルはコードで定義） |
| `Services/SkyPhotoScanner.swift`・`Services/SkyAlbumRules.swift` | 1 | スキャン・規則（純粋な関数） |
| `Services/SkyAlbumExit.swift` | 1 | 出口の口と専用アルバムの実装 |
| `Services/SkyDeviceConditions.swift` | 1 | 温度・低電力・メモリの警告 |
| `Services/SkyAlbumCoordinator.swift`・`Services/SkyAlbumConfiguration.swift` | 1 | 係と設定の値 |
| `Services/SkyAlbumAnalytics.swift`・`Utils/SkyAlbumCopy.swift` | 1 | 計測の型と窓口・画面の文言 |
| `Services/SkyAlbumAssembly.swift` | 1 | 本番の組み立て（`shared`と葉の部品。タスク15.1） |
| `Services/SkyScanContinuation.swift` | 3 | 続ける許可の口・何もしない口・1回の判定の状態と数え役 |
| `Services/SkyScanSystemContinuing.swift` | 3 | 続ける許可の本物（OSに頼む口） |
| `SoramoyouTests/SkyScanContinuationTests.swift` | 3 | 続ける許可の状態と数え役と、その陽性対照（許可と口の偽物もここ） |
| `SoramoyouTests/SkyAlbumCoordinatorContinuingTests.swift`・`SkyScanSystemContinuingTests.swift`・`SkyAlbumUnfinishedInitialScanTests.swift`・`SkyPhotoScannerFinishedCallTests.swift` | 3 | 離れても続ける係の動き・本物の口と組み立て・途中の初回の「再開」・1枚終えた知らせと、それぞれの陽性対照 |
| `ViewModels/SkyAlbumHomeViewModel.swift`・`SkyAlbumReviewViewModel.swift`・`SkyAlbumManageViewModel.swift` | 1 | 画面の状態。`SkyAlbumHomeViewModel`はタスク15.1で、`SkyAlbumReviewViewModel`はタスク15.6で作った。タスク15.7で、`SkyAlbumReviewViewModel`に確定（帯・失敗の文・同じ名前の選択・閉じる印）を、`SkyAlbumHomeViewModel`に結果の覚え（`lastApplied`）を足した。タスク15.8で、`SkyAlbumManageViewModel`（追加済み・除外の一覧・外す／戻す・閉じる印）を作り、`SkyAlbumHomeViewModel`にアルバムが消えた画面・作り直し・一覧の入口を足した。タスク15.5で、`SkyAlbumHomeViewModel`に件数の画面の足すもの（`OverviewExtras`＝知らせとボタンを出すか・低電力・係が読んだ名前・記録の大きさ）と、添え物の読み・「もう一度ぜんぶ判定する」（`rescan`）・「オンにする」の後の見比べを足した |
| `Views/SkyAlbum/`（Entry・Intro・Permission・Home・Review・Manage・ConflictSheet） | 1 | 画面。タスク15.1で、`SkyAlbumSettingsEntry`（設定の区画）・`SkyAlbumHomeView`（読み込み中・説明・仮の表示の出し分け）・`SkyAlbumIntroView`（説明）を作った。タスク15.6で、`SkyAlbumReviewView`（候補の確認）を作った。タスク15.7で、`SkyAlbumConflictSheet`（同じ名前のアルバムの選択）を作り、`SkyAlbumReviewView`に確定の帯・失敗の文・シート・成功で閉じる動きを、`SkyAlbumOverviewView`に結果の行を足した。タスク15.8で、`SkyAlbumManageView`（3 列の格子・外すの確認の吹き出し・失敗の窓・自分で閉じる）を作り、`SkyAlbumOverviewView`に作り直しのボタンと一覧の入口 2 つを、`SkyAlbumHomeView`にアルバムが消えた画面と作り直しの失敗の窓を足した（仮の表示は needsPermission(全写真) だけに残る）。タスク15.5で、`SkyAlbumOverviewView`に見出しと値の2段の行と「もう一度ぜんぶ判定する」を足し、`SkyAlbumHomeView`から件数の画面へ足すものと再スキャンの操作を渡すようにした |
| `SoramoyouTests/SkyAlbumFakes.swift`・`SkyAlbumFakesTests.swift`・`SkyAlbumRulesTests.swift`・`SkyAlbumRulesPositiveControlTests.swift` | 1 | 偽物とその確かめ・規則・陽性対照 |
| `SoramoyouTests/SkyAlbumRecordStoreTests.swift`・`SkyPhotoScannerTests.swift`・`SkyPhotoScannerPositiveControlTests.swift`・`PhotoKitSkyLibraryGateTests.swift` | 1 | 記録・スキャン（とその陽性対照）・門 |
| `SoramoyouTests/SkyAlbumExitTests.swift`・`SkyAlbumExitPositiveControlTests.swift` | 1 | 出口とその陽性対照 |
| `SoramoyouTests/SkyAlbumAnalyticsTests.swift`・`SkyAlbumCopyTests.swift`・`SkyAlbumCopyPositiveControlTests.swift` | 1 | 計測・文言（とその陽性対照） |
| `SoramoyouTests/SkyClassifierPoCHarnessTests.swift` | 0 | 方式Bのシミュレーター用（入力が無ければスキップ） |

### 手を入れる既存のファイル

| path | 段階 | 何を変えるか |
|---|---|---|
| `Soramoyou.xcodeproj/project.pbxproj:631`・`:680` | 1 | `NSPhotoLibraryUsageDescription`を、投稿の写真選びと空の写真の解析・整理を含む文にする（4.16・4.17） |
| `Info.plist` | 1 | `PHPhotoLibraryPreventAutomaticLimitedAccessAlert`を`true`で足す（4.19） |
| `Info.plist` | 3 | `BGTaskSchedulerPermittedIdentifiers`に`com.yoshidometoru.Soramoyou.skyAlbumScan.*`を足す。`UIBackgroundModes`は足さない（無しで許可が渡った・iOS 27.2.1の1台。iOS 26は未確認） |
| `Views/SettingsView.swift:49-66` | 0・1 | 段階0は`#if DEBUG`の試作の入口。段階1は本機能の区画（3.1）。区画は通知の次に挟み、`SkyAlbumSettingsEntry()`の呼び出しを足すだけにした（今の6つの並びと中身は変えない。置き場は問5で利用者が決め、形は案で利用者が承認した。タスク15.1） |
| `SoramoyouApp.swift:113-125` | 1 | `.active`で`SkyAlbumCoordinator.shared.handleBecameActive()`を呼ぶ（4.11）。段階2では、続けて`SkyAlbumDiffTrigger.shared.handleBecameActive()`も呼ぶ（10.1・タスク20.1の段4。差分を始めるかは引き金が決める） |
| `ViewModels/SettingsViewModel.swift:263-266`・`:305-308`（と、口の宣言・初期化の引数） | 1 | 退会で本機能の記録を消し、OFFに戻す（D5・3.12）。呼ぶのは差し替えのできる口で、既定は本番の係の`eraseRecords`（既存の退会のテストが本物の記録を消さないため。案で利用者が承認した・タスク14.6） |
| `Services/WhatsNewContent.swift` | 1 | 新機能の案内（`docs/pre-release-checklist.md`の§4） |
| `Views/OnboardingView.swift` | 1 | 新規の利用者への案内が要るかを判断し、要るときだけ足す（同§4） |
| `Views/ProfileView.swift` | 1 | 自分のプロフィールの導線の並び（「空カレンダーを見る」の下）に、本機能の入口を足す。見た目はほかの導線と同じで、文言と印は`SkyAlbumCopy`から読む。設定の区画の入口も残す（入口は2つ）。案内の文（オンボーディング・What's New）の最後の行は「プロフィールから」にした（2026-12-18の画面の直し・入口の置き場と案内の文は利用者が選んだ） |

### 回帰の対象（変えないが確かめる）

| path | 確かめること |
|---|---|
| `Services/ImagePickerService.swift:188-248`・`Views/ProfileEditView.swift:130` | 全写真・限定・拒否で、投稿とプロフィール画像の選択が今までどおり続くこと（16.1・16.7・16.9） |
| `Views/GalleryDetailView.swift:583-601` | HDR・Live Photo・パノラマの印（16.2） |
| `Models/ExternalEditInfo.swift:78-86`・`Services/CalendarDiaryService.swift:38` | 撮影日時の決まり方と、空カレンダーの日（16.3〜16.5） |
| `firestore.rules:99-103`・`:164` | 中身が増えた投稿を保存できること（16.6） |
| `Rendering/SkyMask/HeuristicSkyMaskProvider.swift` | 編集・空補正・空の置き換え（本機能は変えない） |
| `.addOnly`の3か所（`research.md`の§2） | 写真の保存の許可と文（4.18） |
| 既存のテスト（`ExternalEditInfoTests`・`PostViewModelCapturedAtTests`・`SkyColorGateTests`・`SoratomoAnalyticsTests`） | 緑のままであること |

## 未決の設計判断

★D1〜D10と、D11・D12・D16・D18〜D21は、2026-11-23に利用者が決めた（「利用者の決定」の列）。D13〜D15とD17は、PoCの後の2026-11-25に利用者が決めた（D15の保留の線は、同じ日にタスク5.3の後に決めた）。D15の空とする条件は、2026-12-16と2026-12-17に利用者が見直した（D17も、それに合わせて直した）。D22とD23は、2026-12-03に利用者が決めた（タスク17.10）。

| # | 問い | 既定の案 | 理由 | ほかの選択肢 | 利用者の決定 |
|---|---|---|---|---|---|
| ★D1 | Live Photoを対象にするか（未決事項5） | 静止画として入れる | iPhoneの写真の多くがLive Photoで、外すと空の写真を大きく取りこぼす見込み | 外す | 決定（11/23）: 既定の案（2.10） |
| ★D2 | 期間・枚数の上限（未決事項7） | 上限なし・新しい順 | 中断と再開ができ、新しい写真から結果が出る | 直近の数年・枚数の上限 | 決定（11/23）: 既定の案（5.13） |
| ★D3 | スクリーンショットを前もって外すか（未決事項8） | 判定の前に外し、数にも入れない | 誤りと時間を減らせる（`photoScreenshot`） | 判定して非該当にする | 決定（11/23）: 既定の案（2.11） |
| ★D4 | 非該当も一覧に出すか（未決事項9） | 段階1では出さない | 画面を簡単に保つ。記録は残るので後で足せる | 出して採れるようにする | 決定（11/23）: 既定の案（7の補足） |
| ★D5 | ログアウト・退会の記録（未決事項15） | ログアウトと別のアカウントはそのまま。退会では記録を消してOFFに戻し、アルバムは残す | 写真ライブラリは端末のもの。退会は既存の前例（P12）に合わせる | どれでも残す・どれでも消す | 決定（11/23）: 既定の案（3.11・3.12） |
| ★D6 | iCloudの写真を選んで取りに行く操作（未決事項16） | 段階1では作らない | 通信を使わない約束（6.1）を簡単に守る | 作る | 決定（11/23）: 既定の案（6の補足） |
| ★D7 | 作り直したアルバムへの入れ直し（未決事項20） | 前の追加済みを確認待ちの候補に戻し、確認の画面で選ばせる | 8.11を守りつつ、手間を減らす | 入れ直さない（記録を消す） | 決定（11/23）: 既定の案（8.22・R11） |
| ★D8 | 端末の記録の置き場 | Core Data | 依存が増えず、小分けの保存と強制終了への強さを自作しない（`research.md`の§7） | 追記型のJSON・SQLiteを直接・GRDB | 決定（11/23）: 既定の案 |
| ★D9 | 段階1の新しい写真 | 段階1に「まだ判定していない写真だけを判定する」手の操作を足す（要件の追加） | 足さないと、段階1では再スキャン（全件）でしか判定されない | 足さない・段階1と2を同時に出す | 決定（11/23）: 既定の案（5.14・5.15・`newPhotos`） |
| ★D10 | 確認中の選択を端末に残すか（7.8と14.2） | 残す（14.2の項目に足す要件の直し） | アプリを閉じても続きから確かめられる | 閉じるまでのメモリだけ（7.8を直す） | 決定（11/23）: 既定の案（7.8・14.2） |
| D11 | スキャン中に画面を離れたとき | アプリが前面の間は続け、背面に回ったら止める | 5.11を満たし、背面で電池を使わない | 画面を離れたら止める | 決定（11/23）: 既定の案。補足（12/03・タスク14.3）: 背面は、スキャンの間だけ係がOSの知らせで知る。前面に戻っても自動で続けない（どちらも利用者の決定）。補足（12/26・タスク20.1）: 「自動で続けない」は初回だけ。初回の後は、戻った後の差分スキャンが残りを判定する（利用者の決定）。補足（2026-12-28・1.20.0の実機の確かめで、利用者が「ほかの画面」をほかのアプリと読んで止まった）: 文を書き分け（`scanningNote`・`resumeHint`）、判定の間は画面を自動で消さない（`SkyAlbumScreenAwake`。温度で一時止めている間は含めない）。背面で止める決まりは変えない。背面でも続ける形（iOS 26以降の`BGContinuedProcessingTask`）は次の版で設計する（どちらも利用者の決定）。背面で判定が動くかは未確認。補足（2026-12-31・段階3）: 背面で判定が動くことは、実機1台・1000枚で確かめた（前面との差0枚）。続ける許可がある回だけは、背面に回っても止めない（D24・利用者の決定）。許可が無い回は、今までどおり止める |
| D12 | `BGTaskScheduler`を使うか | 使わない | 10.15で約束せず、前例も無い | 段階2で処理のタスクを足す | 決定（11/23）: 既定の案。補足（2026-12-31・段階3）: 利用者が始めた判定を続ける許可（`BGContinuedProcessingTask`）にだけ使う（D24）。差分スキャンや、開いていない間の整理には、今までどおり使わない |
| D13 | 判定の版のrevision | 版に含める。固定するかは、PoCで両方を測った後 | iOS 16はRevision1だけ | 端末の最新に任せる | 決定（11/25）: iOS 17以上はRevision2に固定し、iOS 16の端末だけRevision1にする。revisionは判定の版に含める（要件16の8はそのまま）。iOS 16の端末では測っていない |
| D14 | 縮小版で判定してよいか | 1.19の結果で決める | 最適化の端末で未処理が大半になりうる | — | 決定（11/25）: 縮小版でも判定する。取り方は、まず長辺768を高画質で頼み（通信なし）、端末に無いときだけ縮小版を使う。PoCは縮小版を許すと速い形式で頼み、原本がある写真でも長辺約120pxで届いた。この順の取り方は測っていない。補足（12/27・利用者）: 縮小版の判定は高信頼度にせず、自動追加に使わない（D17） |
| D15 | 画像の大きさ・しきい値・同時数・保存のまとめ | PoCと12.10の後に入れる | 実測が無い | — | 決定（11/25）: 長辺768。組み合わせにし、屋内・書類のラベルの信頼度が0.3以上なら非該当、そうでなければ空の面積が0.05以上で空とする。屋内・書類のラベルは、PoCと同じ語の当て方で端末のラベルの一覧から選ぶ。屋内・書類のラベルで外れず、空の面積が0.05未満の写真のうち、空・雲のラベルの信頼度（4つのうちいちばん高いもの）が0.10以上なら保留とする（タスク5.3の後に決めた。長辺768では、空が主体の取りこぼし11枚がRevision1・2とも全部保留に入り、空でない写真は入らなかった。ただし、空でない写真で保留の判定まで届いたのは1〜7枚だけ）。屋内・書類のラベルが1つも無い端末では、空の面積だけで判定する。同時に判定する数は1、保存は100枚ごと（タスク17.8で、保存のまとめは12-22に、同時数は12-23に、利用者がどちらもそのままと決めた）。見直し（12/16・利用者の決定・タスク17.7）: 空の面積が0.05以上で、空・雲のラベルの信頼度（4つのうちいちばん高いもの）も0.10以上の写真だけを空とする。面積だけが届いた写真は、空でなく非該当にする。保留になる写真（ラベルだけが届いた写真）と、屋内・書類のラベルの条件と、屋内・書類のラベルが1つも無い端末の扱いは変えない。規則の版は2にする。見込みと限りは`research.md`の§13。見直し（12/17・利用者の決定・タスク17.7）: 空の面積の線を0.05から0.50（画面の半分）に上げる。空の面積が0.50未満で、空・雲のラベルの信頼度が0.10以上の写真は保留とする。物（人・乗り物・建物・道など）のラベルは見ない。建物や道と空のコラボを撮る人もいるので、物が写っていることを理由に外さないため。屋内・書類の線0.3と、空・雲のラベルの線0.10は変えない。屋内・書類のラベルが1つも無い端末では、0.50未満は保留でなく非該当になる（面積だけの形には保留が無い。形は変えない）。規則の版は3にする。測った数と限りはtasks.mdの17.7 |
| D16 | 消えた写真の記録 | 9.9のとおりすぐ消す | 要件どおり | 30日だけ伏せて残し、戻った写真の除外を守る（要件の直し） | 決定（11/23）: 今は9.9のとおり。段階2の前に、消して戻した写真の識別子が同じかを確かめて決め直す（未決事項の22）。→ 決め直し（12/25）: 識別子は同じだった。除外だけを残し、消えたと変更履歴で分かった写真は30日で取り除く。非表示の写真は期限なし（9.15・9.16・R12） |
| D17 | 自動追加の表示 | しきい値と1.22の結果が入るまで出さない | 11.2・11.11 | — | 決定（11/25）: 高信頼度は、屋内・書類のラベルで外れず、空の面積が0.25以上の写真とする。追加のたびにOSの確認の表示は出ない前提にする（タスク5.2）。屋内・書類のラベルが1つも無い端末では、自動追加を出さない。トグルは段階2で出す（タスク18.3で設定に入れる）。目安の90%に届くかは、公開の後に`sky_album_applied`の`excluded_count`の割合で見る（外す手間を惜しむ人では、誤りが少なく出る。採らなかった保留も入るので〔要件15の補足〕、空の誤りより多く出る）。届かなければCore MLの専用モデルを検討する（未決事項の6）。補足（12/16）: D15の見直しで、高信頼度にも空・雲のラベルの信頼度0.10以上が要る（高信頼度は、空と判定した写真の中から選ぶため）。面積の線0.25は変えない。補足（12/17）: D15の見直しで、空の面積の線（0.50）が高信頼度の線（0.25）より高くなった。0.25のまま設定に入れると、空と判定した写真が全部高信頼度になる。タスク18.3で設定に入れる前に、線を決め直す（未決事項の6）。決定（12/23・利用者・タスク18.3）: 高信頼度の空の面積の線を0.25から0.70に上げる。空・雲のラベルの線0.10と、屋内・書類のラベルで外れないことは変えない。12/17の評価用写真では、面積0.70・ラベル0.10で主役135枚のうち67枚、主役でない15枚のうち2〜8枚が線を満たした（0.50では100枚と6〜12枚）。主役でない写真が少なく、同じ写真で線を選んだので、数は甘く出る。決定（12/27・利用者）: 端末に縮小版しか無い写真は、線を満たしても高信頼度にしない（空なら確認待ちに回す・D14） |
| D18 | 評価用写真の入れ方 | テスト端末の写真アプリに、正解ごとのアルバムを作る | 正解のファイルが要らず、端末から出ない（1.11） | アプリの中のフォルダに正解の一覧 | 決定（11/23）: 既定の案 |
| D19 | 取得の範囲 | 非表示・パソコンから同期した写真・バーストの残りは入れない | 同期した写真は編集も削除もできない（公式）。非表示とバーストの既定の扱いは未確認で、明示して外す | 入れる | 決定（11/23）: 既定の案 |
| D20 | `sky_album_error`の`reason`に`store_unreadable`を足すか | 足す（要件15の表の直し） | 記録が読めない人を数えられる | `unknown`に含める | 決定（11/23）: 既定の案（15の表） |
| D21 | 16.2〜16.7の自動テスト | `ImagePickerService`を変えず、手の確かめと既存のテストで見る | 変える範囲を広げない | 許可の状態を渡す継ぎ目を足す | 決定（11/23）: 既定の案 |
| D22 | 専用アルバムの名前（未決事項10） | 「そらもよう｜空」 | v0.1の案 | ほかの名前 | 決定（12/03）: 既定の案。写真アプリでの見え方は未確認。公開の後に名前を変えるとき前の名前のアルバムも探すかは、変えるときに決める |
| D23 | 審査での説明（未決事項17） | 審査メモに、全写真の許可の理由と試し方を書く | 初めて全写真を求めるため | 書かない | 決定（12/03）: 既定の案。文案は承認した（試し方は仮で、画面を作った後に確かめ直す）。文案はリポに置かない。文字数の上限に収める方法は、提出のときに決める |
| D24 | アプリを離れても続ける形（段階3） | iOS 26以上で、利用者が始めた1回だけに、OSの続ける許可を頼む。ボタンを押した時点で、`.fail`で頼む | 利用者の作業を続けるための仕組みで、進み具合と止める操作をOSが出す。押してすぐ離れても続く | 判定が走り出した後に頼む（始められない回に許可を取らずに済むが、押してすぐ離れると止まる）・順番待ちで頼む・背面のGPUの権限を足す（測った機種は非対応） | 決定（2026-12-31）: 作ること・約束の範囲・対象と、開き直した後も「再開」を出すことを利用者が決めた（要件17）。頼む時機と頼み方は、この設計の承認で決める |
