# Research & Design Decisions — sky-photo-auto-album（AI空写真の自動整理）⭐️

## Summary

- **Feature**: `sky-photo-auto-album`
- **Discovery Scope**: Complex Integration。既存のiOSアプリに、全写真の読み書き（PhotoKit）とVisionの分類という新しい依存を足す。full discoveryで調べた。
- **Key Findings**:
  - OSの変更履歴（`fetchPersistentChanges(since:)`）はiOS 16から使える。写真ごとの「足された・更新された・消えた」と、アルバムの変更を別々に返す。印（`PHPersistentChangeToken`）は`NSSecureCoding`に従い、保存して次の起動で使える。
  - 公式は「`performChanges`を呼ぶたびに確認を出す」「複数の変更は1つのまとまりにする」と書く。アルバムへの追加で実際に出るかは書かれていない。要件1の22の書き込みの試作で確かめる。
  - `VNClassifyImageRequestRevision2`はiOS 17から。iOS 16の端末ではRevision1だけが動く。ラベルの一覧は公開されていない。
  - `HeuristicSkyMaskProvider`は、入力を長辺192か384の格子に縮めてから判定する。方式Bには、長辺384より大きい画像は要らない見込み。
  - 端末の記録は、数万件・小分けの保存・強制終了への強さが要る。前例のJSONは全体を書き直す形で、UserDefaultsは量に向かない。Core Data（SQLite）を既定の案にする（利用者の決定が要る）。

本書の行番号は、2026-11-23に`109be671`の現物で確かめた。gapの報告（2026-11-23のvalidate-gap）の行番号のうち、本書の作成で読み直していないものは「gapの報告による」と書く。

## Research Log

### 1. OSの変更履歴（差分と「編集された」の検知）

- **Context**: 要件10の9・11。2026-11-23に、利用者が「編集された」の検知をOSの変更履歴に任せると決めた。
- **Sources**: 公式の頁（`fetchPersistentChanges(since:)`・`PHPersistentChange`・`PHPersistentObjectChangeDetails`）。
- **Sources**: 公式の頁（`PHPersistentChangeToken`・`PHObjectType`・`PHPhotosError.Code`）。
- **Findings**:
  - `fetchPersistentChanges(since:)`・`currentChangeToken`は、どちらもiOS 16.0+。戻りは変更の列で、1件ごとに`changeToken`と`changeDetails(for:)`を持つ。
  - `changeDetails(for:)`は`insertedLocalIdentifiers`・`updatedLocalIdentifiers`・`deletedLocalIdentifiers`を返す。種類は`.asset`・`.assetCollection`・`.collectionList`の3つ。
  - 印は`NSSecureCoding`と`NSCopying`に従う。公式は「起動をまたいで状態を追い、保存できる」と書く。
  - 失敗には`persistentChangeTokenExpired`（履歴より古い）と`persistentChangeDetailsUnavailable`（詳細が無い）がある。
  - 「更新」に、アルバムへの出し入れやお気に入りの切り替えが入るかは、公式に書かれていない（未確認）。
  - 編集日時（`modificationDate`）は、編集のほかでも変わるという報告がある。Appleの担当者は、内容のハッシュを勧めている（forum 793303）。
- **Implications**: 差分は保存した印から読む。期限切れ・詳細なしのときは、全件の突き合わせに切り替える。本機能の書き込みが「更新」として出る場合に備える。書く前後の印の間に出た、その写真の更新は数えない（design.mdの「書き込みの窓」）。書いた直後の印を履歴の列の中で見分けられるかは未確認で、書き込みの試作の記録に足す。2026-12-27に、「更新」が出た写真を編集日時で絞る形へ決め直した（タスク21.5）。

### 2. 許可と限定アクセス

- **Sources**: `PHAuthorizationStatus.limited`の公式の頁・要件書・gapの報告。
- **Findings**:
  - 限定アクセスでは、ユーザーアルバムを作れず、取り出せない（"You can't create or fetch user albums."。要件書とgapの報告による。本書の作成では頁を読み直していない）。
  - `Info.plist`に`PHPhotoLibraryPreventAutomaticLimitedAccessAlert`を`true`で足すと、選び直しの表示をOSが自動で出さなくなる。
  - 未決定のまま許可が要る操作をすると、OSが自動で許可を求める（gapの報告による）。
  - 既存のアプリは、`.readWrite`の状態を読むだけである（`Services/ImagePickerService.swift:199`）。
  - 許可を求めるのは`.addOnly`の3か所だけである。`Services/CameraCaptureService.swift:47`・`Services/ImageDownloadService.swift:241`・`Rendering/LivingSky/LivingSkyVideoExporter.swift:233`。
- **Implications**: PhotoKitを呼ぶ前は、必ず`authorizationStatus(for: .readWrite)`を見る門を通す。門の置き場は窓口の1か所だけにする（4の4）。`Info.plist`のキーはアプリ全体に効くので、限定アクセスの人の投稿の写真選びも回帰の対象にする。

### 3. 専用アルバムへの書き込み

- **Sources**: Requesting Changes to the Photo Library・forumの検索。
- **Findings**:
  - 追加は`PHAssetCollectionChangeRequest`の`addAssets(_:)`で行う。作ったアルバムは、仮の印（placeholder）の`localIdentifier`で後から取り出す。
  - 公式は "For each call to performChanges… Photos shows an alert asking the user for permission to edit the contents of the photo library." と書く。続けて、複数の変更を1つのまとまりにするよう勧める。
  - 変更のまとまりは、1回で全部が反映される単位（atomic update）と書かれている。
  - 入っている写真をもう一度足したときの動きは、公式に書かれていない（未確認）。forumの答えは「先に中身を見て、入っている写真を飛ばす」。
- **Implications**: 1回の確定を、1回の`performChanges`にまとめる。足す前にアルバムの中身を読み、入っている写真を飛ばす（8の16を1の24の結果に頼らない）。確認の表示の有無は、実行時には分からない。そのため11の11は、1の22の結果で決める設定にする。

### 4. 判定用の画像とiCloud

- **Sources**: `isNetworkAccessAllowed`・`requestImage(for:targetSize:contentMode:options:resultHandler:)`の公式の頁。
- **Findings**:
  - `isNetworkAccessAllowed`の既定は`false`。端末に無い画像は、`PHImageResultIsInCloudKey`で分かる。
  - 非同期の取得では、低品質の画像も先に届きうる（`PHImageResultIsDegradedKey`。gapの報告による）。
  - 「ストレージを最適化」の端末で、端末にある縮小版の大きさは公開されていない（未確認）。
- **Implications**: 取り出しの結果を「画像（縮小版かどうかの印つき）・iCloudにしか無い・失敗」の型で返す。縮小版で判定してよいかは、1の19の結果で決める設定にする。

### 5. Visionの分類（方式A）

- **Sources**: `VNClassifyImageRequest`・`VNClassifyImageRequestRevision2`・`supportedIdentifiers()`の公式の頁・forum 773992。
- **Findings**:
  - `VNClassifyImageRequest`はiOS 13から。`supportedIdentifiers()`はiOS 15から。`knownClassifications(forRevision:)`は非推奨の印が付いている。
  - Revision2はiOS 17.0+。最低iOS 16.0の端末では、Revision1だけが動く。
  - ラベルの一覧と、空・雲に当たるラベルの有無は、公開の文書で確かめられなかった（未確認）。
  - シミュレーターでは、`VNClassifyImageRequest`が誤った結果を返したという報告がある。DTSは、機能そのものは実機で試すよう答えている（forum 773992）。
  - 精度と再現率でしきい値を引く関数（`hasMinimumPrecision(_:forRecall:)`）がある。曲線はAppleのデータの値である（gapの報告による）。
- **Implications**: 方式Aは実機だけで測る。判定の版にrevisionを入れる。revisionを固定するかは、未決の設計判断に置く。

### 6. 既存の空の領域の判定（方式B）

- **Findings**:
  - `SkyMaskProviderProtocol`は、Core MLへの差し替えを前もって想定した口である（`Rendering/SkyMask/SkyMask.swift:53-59`）。
  - 判定の格子は長辺192（プレビュー）か384（書き出し）で、入力が大きければ縮める（`Rendering/SkyMask/HeuristicSkyMaskProvider.swift:29-31`・`:134-140`）。
  - 白い雲の条件は、彩度0.15未満かつ明度0.65以上（`:42-47`）。明るい灰色の壁を空とみなした記録がある（`Rendering/SkyColorGate.swift:13-16`）。
  - 対策のSkyColorGateは空補正だけの後処理で、マスクを作る側は変えていない（`Rendering/SkyColorGate.swift:23-28`）。方式Bは、対策の無い素の判定を測ることになる。
  - 重い処理は`Task.detached(priority: .userInitiated)`で動く（`HeuristicSkyMaskProvider.swift:103`）。
  - `skyCoverage`と`confidence`は、平滑化の前の格子から出す（`:186-188`）。
- **Implications**: 方式Bは、既存の部品を変えずに包む（編集の回帰を避ける）。優先度は部品の中で決まるので、スキャンの側で同時に判定する数を絞る。白い書類・壁の誤りは、評価用写真で測る（1の10）。

### 7. 端末の記録の置き場

| 案 | 数万件 | 小分けの保存（5の7） | メインスレッドを使わない（10の16） | テストで置き場を替える | 新しい依存 | 前例 |
|---|---|---|---|---|---|---|
| UserDefaultsにJSON | 不向き（全体を1つの値で持つ） | 毎回全体を書く | 不可（同期のAPI） | 可（`SoratomoHiddenContent.swift:172-175`） | 無し | あり |
| 1つのJSONファイル | 書き直しが重い（見込み） | 毎回全体を書く | 可 | 可（`RecipeCorpusStore.swift:30-40`） | 無し | あり |
| 追記型のJSON（1行1件）＋まとめ直し | 可 | 追記だけ | 可 | 可 | 無し | 無し（まとめ直しを自作） |
| Core Data（SQLite） | 可 | 1回の保存が全部か無しの単位 | 可（裏の文脈） | 可（一時フォルダ・メモリ上の置き場） | 無し（OSの部品） | 無し |
| SQLiteを直接 | 可 | 可 | 可 | 可 | 無し | 無し（SQLを手で書く） |
| GRDBなどの外部のライブラリ | 可 | 可 | 可 | 可 | あり（SwiftPM） | 無し |

- リポジトリに、SwiftData・Core Data・SQLiteを使う箇所は無い（gapの報告による）。SwiftDataはiOS 17からなので、最低iOS 16.0では単独で使えない。
- 既存の`RecipeCorpusStore`は、壊れたJSONを空として扱う（`RecipeCorpusStore.swift:50-51`）。本機能で同じ扱いをすると、除外が黙って消え、9の8を破る。読めないときは上書きせず、利用者に知らせる。
- **既定の案**: Core Data。OSの部品で依存が増えず、1件ずつの更新と強制終了への強さを、自作せずに得られる。テストは一時フォルダかメモリ上の置き場で書ける。

### 8. 端末の状態（温度・低電力・メモリ）

- `ProcessInfo.thermalState`はiOS 11+。公式は、高い状態では資源の使用を減らすよう書く。
- `isLowPowerModeEnabled`はiOS 9+で、変化は`NSProcessInfoPowerStateDidChange`で届く。公式は、低電力の間は活動を減らすよう書く。
- メモリの警告は`UIApplication.didReceiveMemoryWarningNotification`で受ける（標準のAPI。本書の作成では公式の頁を読んでいない）。
- リポジトリでは、温度・低電力・メモリの警告を、どこでも扱っていない（2026-11-23にGrepで0件）。

### 9. プライバシーの申告（Required Reason API）

- 公式の一覧（2026-11-23に読んだ）では、ファイルの日時の分類は`creationDate`・`modificationDate`・`contentModificationDateKey`・`creationDateKey`・`stat`系など。空き容量の分類は`volumeAvailableCapacityKey`系・`systemFreeSize`・`statfs`系など。
- 2026-12-27に一覧を読み直した。`modificationDate`と`creationDate`は、ファイルの属性の名前（`FileAttributeKey`）のもの。写真ライブラリの`PHAsset.modificationDate`は、読めた範囲には載っていない（頁の後ろの約2割は要約だけで、原文は見ていない）。申告の追記は要らない見込み。
- `fileSizeKey`と`isExcludedFromBackup`は、どちらの一覧にも無い。
- 今の申告はUserDefaultsだけ（`PrivacyInfo.xcprivacy:54-65`）。
- **Implications**: 12の7は、書き込みの失敗で空き容量の不足に気づく（空き容量のAPIを使わない）。12の9は、置き場のファイルの大きさ（`fileSizeKey`）から出す。申告の追記は要らない見込み。実装の後に、`PrivacyInfo.xcprivacy`の冒頭の手順でGrepし直す。

### 10. バックアップと別の端末への移行

- 公式は、バックアップから外す印（`isExcludedFromBackup`）を、フォルダにも付けられると書く。ただし「外すための手引きで、バックアップや戻した端末に現れないことを保証しない」とも書く。
- UserDefaultsはバックアップに入る（一般の仕様。本書の作成では公式の頁を読んでいない）。
- **Implications**: 記録とON・OFFの設定を、印を付けたフォルダにまとめて置く（10の13）。それでも古い記録が戻った場合は、アルバムIDが見つからず8の8の表示になる。写真の識別子も見つからず、9の9・10の12で記録から外れる。既存の規則で自然に片付く。

### 11. テストの継ぎ目

- テストはすべてXCTestで、テストで`import Photos`する箇所は無い（gapの報告による）。
- 差し替えの前例は3つある。
  - 関数を渡す形（`Services/SoratomoNotificationPrimer.swift:94-108`）
  - UserDefaultsを渡す形（`Services/SoratomoHiddenContent.swift:172-175`）
  - フォルダを渡す形（`Persistence/RecipeCorpusStore.swift:30-40`）
- 投稿の外部編集情報を作る`resolveExternalEditInfo`は`private`で、PhotoKitを直接呼ぶ（`Services/ImagePickerService.swift:188-248`）。許可の状態を差し替えるテストは、今は書けない。
- **Implications**: PhotoKitの窓口は、アプリの値の型だけを返すprotocolにする（偽物は`PHAsset`を作れないため）。規則は純粋な関数にし、陽性対照はXCTestの`XCTExpectFailure`で包む。16の2〜7は、手の確かめ（16の9）と既存のテストで確かめる。

### 12. PoCの結果と門6の決定（2026-11-25）

- **Context**: タスク5.1・5.2の実機の結果を、門6（タスク6）で利用者に示し、方式と値を決めてもらった。
- **Sources**: tasks.mdのタスク5.1・5.2・5.3の結果の行。端末の中の結果のファイル（リポジトリに入れない）。
- **Findings**:
  - 測ったのはiPhone 17 Pro（iOS 27.2.1）の1台だけ。評価用写真は、写真アプリの検索で集めた223枚（空が主体91・空は一部61・空でない71）と、検索を使わずに足した24枚（空が主体4・空でない20）。
  - 空が主体と空は一部を空と数えると、決めた形（組み合わせ・長辺768・屋内・書類0.3・空の面積0.05）は、空152枚中142枚を空とし、空でない71枚中3枚を空とした（Revision1と2で同じ数）。足した分では、空が主体4枚中3枚と、空でない20枚中5枚を空とした。
  - 取りこぼした10枚は、どれも空が主体で、空の面積が0.05未満だった。方式A（Revision2・長辺768）はラベル0.10まで空が主体の91枚を全部拾い、空でない写真は71枚中3枚・足した20枚中2枚を拾った。保留に回す形で混じる空でない写真は、多くてもこの数になる。
  - 屋内・書類のラベルを先に外すと、空の面積だけのときに71枚中29枚あった空でない写真の誤りが、3枚になった。空の写真は1枚も外れなかった。足した分では、20枚中11枚の誤りが5枚になった。
  - 空が主体だけを空と数えると、どの方式も適合率0.9に届かない。方式Aは、空は一部の写真をほぼ全部空とした。組み合わせも、空が主体と空は一部を空の面積で分けられない。利用者の付け方が、空の面積だけで決まっていないためと見られる。
  - PoCは縮小版を許すと速い形式で頼むので、原本がある写真でも長辺約120pxで届いた。決めた形のRevision2は数が変わらず、Revision1は誤りが増えた（71枚中3→6枚・20枚中5→9枚）。方式Bは、同じしきい値で比べるとほぼ同じ数だった。
  - 書き込みの試作（写真1枚）では、OSの確認の表示はアルバムを消すときだけ出た。変更履歴には、追加・外す・お気に入りの切り替えが、どれも写真の「更新」として出た。編集日時は、お気に入りの切り替えでだけ変わった。
  - 1枚の時間の中央値は、組み合わせで約22〜44ms。試作全体のメモリのいちばん高い値は、方式A（Revision1）194.7MB・方式A（Revision2）168.1MB・方式B 142.2MB。組み合わせだけの値と、大きさごとの内訳は測っていない。
  - タスク5.3（247枚を1回で流した）では、決めた形で空にならず、屋内・書類のラベルでも外れなかった写真のうち、空・雲のラベルの信頼度が線以上のものを保留と数えた。長辺768・線0.10では、Revision1と2のどちらでも、空が主体の取りこぼし11枚が全部保留に入り、空でない写真は入らなかった。線0.05では、Revision1で空でない写真が2枚入った。線0.20では、縮小版を許すRevision2で保留が9枚に減った。空は一部の61枚は、どの形でもすべて空だった。
- **Limits**: しきい値は同じ写真の中で選んだので甘い。1回目の写真は写真アプリの検索（Appleの判定）で集めたので、方式Aと屋内・書類のラベルが有利になる。実際のライブラリは空でない写真がずっと多いので、実際の適合率はこの結果から言えない。足した分は枚数が少なく、空でない写真に、空が画面の端に少しだけ写った写真（今の定義では空）が混じる。方式の数字に陽性対照はない。iOS 16の端末と、本当に縮小版しか無い写真では測っていない。タスク5.3で、保留の判定まで届いた空でない写真は、91枚のうち長辺768でRevision2の1枚・Revision1の7枚だけなので、空でない写真が保留に混じらないとは言えない。
- **Implications**: 決めた値は、design.mdのD13〜D15・D17と、requirements.mdの未決事項の1・2・4・6・13に書いた。保留の線（0.10）は、タスク5.3で測った後に決め、design.mdのD15と、requirements.mdの用語の「保留」と未決事項の1に書いた。

### 13. 実機の初回スキャンで分かったことと、空の決め方の見直し（2026-12-16）

- **Context**: タスク17.7で、利用者のiPhoneの実際の写真ライブラリを、決めた形（§12）で最後まで判定した。専用アルバムに入れる前に、確認の画面を見た。
- **Sources**: 確認の画面の見た目。§12の数字。判定の規則のコード。枚数と写真の中身は、利用者の私物なので書かない。
- **Findings**:
  - 「空」の区画に、空でない写真が多く混じっていた。見たのは新しい方の一部だけなので、全体の割合は言えない。§12のLimitsに書いた心配（実際のライブラリは空でない写真がずっと多い）のとおりになった。
  - 原因の見立て：決めた規則は、屋内・書類のラベルで外れなければ、空・雲のラベルを見ずに空の面積だけで空とする。空の面積は色や明るさで見る部品の値なので、空に似た色の面がある写真も届く。コードと仕様を読んだだけの見立てで、誤った写真の信号の値は1枚も見ていない。
- **Decision**: 利用者が2026-12-16に、専用アルバムに入れる前に決め方を見直すことと、空の面積と空・雲のラベルの両方が届いた写真だけを空とすることを決めた。採らなかった案は、空・雲のラベルだけで決めることと、専用モデルを作ること。
- **見込み（§12の数字からの計算で、新しく測っていない）**: 両方が届く写真は、片方だけが届く写真より多くならない。Revision2・長辺768でラベル0.10に届いた空でない写真は、71枚中3枚・足した20枚中2枚だったので、重ねた形の誤りは多くてもこの数になる。空の側は、Revision2のラベル0.10が、1回目の空が主体91枚と空は一部61枚を全部拾っていたので、その写真では、空だったものが減らない計算になる。
- **Limits**: 重ねた形そのものは、試作でも実機でも測っていない。§12の写真は写真アプリの検索（Appleの判定）で集めたので、空・雲のラベルに有利に出ている。空・雲のラベルが0.10に届かない本物の空は非該当になり、段階1ではどの一覧にも出ない（取りこぼしても利用者が気づけない）。Revision1（iOS 16）では、ラベル0.10の数字をここに書いておらず、見込みは言えない。実際のライブラリで空でない写真がどれだけ減るかは、判定し直すまで分からない。
- **Implications**: design.mdのD15・D17と判定の節、requirements.mdの用語の「空」「高信頼度」と未決事項の1・6に書いた。規則の版を2に上げたので、前の版で判定した写真は、利用者が再スキャンするまで前の結果のまま残る（要件10の6）。

## 要件ごとの判定表（2026-11-23の要件書に対して）

gapの報告の§2を土台に、11/23の直しを反映した。「解消済み」は、直しで条件が要件に入ったもの。

| 要件 | 判定 | 根拠と条件 |
|---|---|---|
| 1 PoC | 条件付き | 方式Aは実機だけで測る（forum 773992）。空・雲のラベルが無ければ、1の8のとおり方式Aの数字は出ない（未確認）。縮小版の大きさの評価（1の19）と書き込みの試作（1の20〜25）は、**解消済み** |
| 2 候補の部品 | 実現可能 | 動画は取得で外す。共有アルバムは`includeAssetSourceTypes`を明示して外す（既定値は公式の頁に無い）。iCloud共有写真ライブラリの扱いは**解消済み**（2の9）。ただし、その写真が取得でどの種類になるかは未確認 |
| 3 入口・ON/OFF | 実現可能 | `Views/SettingsView.swift:49-66`に区画を足す。退会の前例は`ViewModels/SettingsViewModel.swift:263-266`・`:305-308`。退会とログアウトの記録の扱いは未決事項15 |
| 4 許可 | 条件付き | 4の6は公式で裏付け。4の19は`Info.plist`のキーが条件。4の4は、PhotoKitに触れる前に状態を見る門が条件。設定アプリで許可を変えるとアプリが終了させられるかは未確認（終了されても5の7で吸収する） |
| 5 初回スキャン | 実現可能 | 小分けに保存する（Core Dataの1回の保存）。強制終了の後も、保存済みの分は残る |
| 6 iCloud | 条件付き | `isNetworkAccessAllowed=false`と`PHImageResultIsInCloudKey`で見分けられる。縮小版で判定してよいかは、1の19の結果で決める。決まらないと、最適化の端末では未処理が大半になりうる（見込み） |
| 7 候補の確認 | 実現可能／要変更（軽微） | 縮小画像はメモリの上だけで持つ。7の8で選択を端末に残すと、14の2の項目の一覧に「確認中の選択」が無い（どちらかを直す案。design.mdの未決の設計判断） |
| 8 専用アルバム | 条件付き | 作成・追加・IDでの取り出し・名前での検索は公開のAPIでできる。8の19は、1の22で確認の表示の有無を確かめる。8の16は、先に中身を見て飛ばすので、1の24の結果に頼らない |
| 9 外す・入れ直さない | 実現可能／要変更（軽微） | `removeAssets`と中身の比較で満たす。段階1の比べる時機は**解消済み**（9の6）。9の9で記録をすぐ消すと、「最近削除した項目」から戻した写真の除外が失われ、9の8を破りうる（未確認・未決の設計判断） |
| 10 差分 | 条件付き | 起点は`SoramoyouApp.swift:113-125`。「編集された」の検知は**解消済み**（10の9・11をOSの変更履歴に。2026-12-27に編集日時で絞る形へ決め直した）。条件は1の23の結果と、印の期限切れのときの全件の突き合わせ。段階1だけで出すと、新しい写真は再スキャン（全件）でしか判定されない（未決の設計判断） |
| 11 自動追加 | 条件付き | しきい値（PoCの後）と、1の22の確認の表示の有無の2つ次第。どちらも実行時には分からないので、設定で表示を切り替える（11の2・11の11） |
| 12 重さ・電池 | 実現可能（前例なし） | 温度・低電力・メモリは標準のAPIで受けられる。12の7は書き込みの失敗で気づく。12の9は`fileSizeKey`で出す。どちらも申告の追記は要らない見込み |
| 13 文言 | 実現可能 | 13の3・4は**解消済み**（実際の文言とウィジェットの「アルバム」に直した）。文言を1か所に集めて、禁じる言葉をテストで確かめる |
| 14 記録・プライバシー | 実現可能（制約） | `LoggingService`の伏せ字は、メール・パスワード・トークンの形だけを消す（`Services/LoggingService.swift:250-277`）。`recordError`は生のエラーをCrashlyticsへ送る（`:55-73`）。識別子は型で隠し、PhotoKitのエラーは本機能の型に直してから記録する |
| 15 計測 | 実現可能 | `logEvent`（`Services/LoggingService.swift:118-130`）はFirebaseとPostHogの両方へ送る。キーに`auth`などを含むと値が伏せ字になる（`:291-300`）。表のキーはどれも当たらない |
| 16 非干渉 | 条件付き／要変更（軽微） | 外部編集情報は`posts/{id}.images[i].externalEditInfo`に入る（`Models/ImageInfo.swift:72-74`）。写真の項目のルールは`url`と`thumbnail`だけを見る（`firestore.rules:99-103`）。投稿の必須の項目は`hasAll`だけ（`:164`）。中身が増えても拒まれない見込み（Emulatorで確かめる）。16の2の「投稿の画面」は、実際の表示が投稿の詳細（`Views/GalleryDetailView.swift:583-601`）。16の2〜7は自動テストを書けず、16の9の手の確かめで見る |

## 代替案の比較（判定の方式）

| 観点 | ① Vision単体（方式A） | ② Core MLの専用モデル | ③ 写真アプリの検索への案内 | ①＋方式Bの組み合わせ |
|---|---|---|---|---|
| 工数 | M（PoCを含む）。Visionはimportだけあり、判定のコードは新しく書く | L〜XL。学習用の正解付け（評価用とは別：1の18）・Create ML・同梱・版の管理 | S（説明の画面だけ） | M〜L。①と方式Bの両方を測り、合わせ方の規則を決める |
| 精度 | PoCで測る。根拠のある見込み：汎用の分類なので、空が主体か一部かを面積で分けにくい。iOS 16はRevision1だけで、OSの版で結果が違いうる | PoCで測る。根拠のある見込み：空に特化できるが、学習データの量と偏りで決まる | アプリでは測れない（写真アプリの検索に依存） | PoCで測る。根拠のある見込み：①で屋内・書類を弾き、方式Bで空の面積を見れば、主体と一部の区別に効く |
| 体験 | 端末の中だけ・通信なし。全写真の許可が要る | ①と同じ。アプリの容量が増える（大きさは未確認） | 利用者が手で検索・選択・追加する。全写真の許可は要らない。要件2〜11の大半（差分・除外・自動追加）は成り立たない | ①と同じ。1枚の判定の時間は①と方式Bの合計（PoCで測る） |
| 費用 | 0 | 道具は0、正解付けの人手の時間が大きい | 0 | 0 |

- 方式B単体：白っぽい明るい画素を雲とみなす（§6）。白い書類・壁・スクリーンショットを空とみなしやすい見込み。スクリーンショットは、判定の前に`mediaSubtypes.photoScreenshot`で外せる（未決事項8の材料）。
- 写真アプリの検索を、アプリから開く公開の方法は確かめられなかった（未確認）。③は、①〜の全部が目安に届かないときの退き場所として残す（未決事項6の選択肢）。
- ②に進むときは、`SkyMaskProviderProtocol`か、本書の判定の口（design.mdの`SkySignalExtracting`）に新しい実装を足す。呼び出し側は変えない。

## Architecture Pattern Evaluation

| Option | Description | Strengths | Risks / Limitations | Notes |
|---|---|---|---|---|
| A 既存に足す | `ImageService`に判定、`SettingsView`に画面を直に書く | 新しいファイルが少ない | `ImageService`が膨らむ。PhotoKitを差し替えられず、16の10のテストが書けない | 採らない |
| B 新しい部品の束（ポートとアダプター） | 判定・スキャン・記録・出口・規則を新しく作り、PhotoKitとVisionを口の向こうに置く | 2の出口の切り離しと16の10のテストに合う。既存に触れるのは入口・復帰の処理・設定の文だけ | 新しいファイルが多い | **採る**（gapの報告のおすすめ） |
| C B＋ローカルのパッケージ | 純粋な規則を`Soramoyou/Packages/`のSwiftPMに置く | 使い捨てのSwiftPMで先にテストできる | `HeuristicSkyMaskProvider`は`CIContextPool`に依存し、パッケージへ移すと編集に響く | 規則だけを後でパッケージに移す余地は残す |

## Design Decisions

### Decision: 判定を「信号を取る部品」と「信号から決める規則」に分ける

- **Context**: 方式はPoCの後に利用者が決める（1の16）。PoCでは、同じ写真に対してしきい値を変えて測る（1の12）。
- **Alternatives**: 1. 方式ごとに判定の部品を1つずつ作る。2. 信号（ラベルの信頼度・空の面積）を取る部品と、しきい値で決める規則を分ける。
- **Selected**: 2。PoCは信号を1回取り、規則を差し替えて測る。出荷版は、採った信号の部品と規則を組み合わせた判定の部品を使う。
- **Rationale**: PoCで測った部品と、出荷する部品が同じになる。組み合わせや将来のCore MLも、同じ口に足せる。
- **Follow-up**: しきい値・版・画像の大きさは、PoCの後に設定へ入れる。

### Decision: PhotoKitの窓口を3つのprotocolに分け、値の型だけを返す

- **Context**: 1の1・5の10（書き込まない）、4の4（勝手に許可を求めない）、16の10（自動テスト）。
- **Selected**: 許可・読み取り（判定用の画像・存在の確認・変更履歴）・アルバムの3つ。スキャンとPoCは、読み取りだけに依存する。
- **Rationale**: 書き込まないことを、型の上で保証できる。偽物は`PHAsset`を作れないので、識別子を包んだ値の型で受け渡す。位置情報を返す口を持たない（2の8）。

### Decision: 記録の置き場はCore Data（既定の案・利用者の決定が要る）

- **Context**: 5の7・10の16・12の7・12の9・14の1・10の13。
- **Selected**: Core Data（SQLiteの置き場）。モデルはコードで定義する（差分をPRで読めるように）。置き場は`Application Support`の専用のフォルダで、バックアップから外す印を付ける。
- **Trade-offs**: 前例が無く、学ぶことが増える。代わりに、小分けの保存と強制終了への強さを自作しない。

### Decision: 確認の表示の有無と自動追加のトグルは、実行時でなく設定で決める

- **Context**: 11の2・11の11。`performChanges`は成功か失敗しか返さず、表示が出たかはアプリから分からない。
- **Selected**: 1の22の結果と、PoCの後のしきい値を設定に入れる。どちらかが決まっていなければ、トグルを出さない。

### Decision: 段階0のコードは`#if DEBUG`の中に置く

- **Context**: 1の3・1の21・1の17。`Soramoyou/Soramoyou/`は同期グループで、置いたファイルはすべてアプリのターゲットに入る（`project.pbxproj:106-134`）。
- **Selected**: 新しいフォルダ`DebugTools/SkyAlbumLab/`のファイルを、全体で`#if DEBUG`に包む（前例：`Services/FirebaseEmulatorSwitch.swift:25`・`:148`）。PoCで使う信号の部品も、方式が決まるまで同じフォルダに置く。
- **Follow-up**: Releaseの成果物に目印の文字列が無く、Debugにはあることを確かめる（陽性対照）。段階0では`Info.plist`と利用目的の文を変えない（Releaseと共有のため）。

## Risks & Mitigations

- 確認の表示が追加のたびに出る — 1の22で先に確かめる。出る場合は、1回の確定を1回の変更にまとめ、自動追加を出さない（11の11）。
- 変更履歴の「更新」が、本機能の書き込みやお気に入りの切り替えでも出る — 書き込みの窓で自分の書き込みを数えない。ほかの理由の更新は判定し直すが、除外と追加済みは変えない（10の10）ので、害は電池だけに限られる。
  - 2026-12-27に実機で、1枚の出し入れでアルバムのほぼ全部を判定し直す重さが見つかり、編集日時で絞る形に決め直した（未決事項の13・タスク21.5）。§1の「編集日時は、編集のほかでも変わる」は今も正しく、その分は判定し直す側に残る。
- 方式Aがシミュレーターで正しく動かない — 方式Aは実機だけで測る。自動テストでは判定の部品を偽物にする。
- iOS 16と17以降で判定が変わる — 判定の版にrevisionを入れる。固定するかは未決。
- 記録が壊れて除外が消える — 読めないときは上書きしない。利用者に知らせて、消去を選ばせる。
- EXIFの無い写真で、許可が入ると投稿の撮影日時が変わる — 未決事項11。16の9の手の確かめと、既存の`ExternalEditInfoTests`・`PostViewModelCapturedAtTests`で見る。
- Crashlyticsやログに識別子が出る — 識別子の型の説明の文字を伏せ、PhotoKitのエラーを本機能の型に直してから記録する。テストで確かめる。

## References

- [fetchPersistentChanges(since:)](https://developer.apple.com/documentation/photos/phphotolibrary/fetchpersistentchanges(since:)) — iOS 16.0+・期限切れの失敗
- [PHPersistentChange](https://developer.apple.com/documentation/photos/phpersistentchange)・[PHPersistentObjectChangeDetails](https://developer.apple.com/documentation/photos/phpersistentobjectchangedetails)・[PHPersistentChangeToken](https://developer.apple.com/documentation/photos/phpersistentchangetoken)・[PHObjectType](https://developer.apple.com/documentation/photos/phobjecttype)
- [currentChangeToken](https://developer.apple.com/documentation/photos/phphotolibrary/currentchangetoken)・[PHPhotosError.Code](https://developer.apple.com/documentation/photos/phphotoserror-swift.struct/code)
- [Requesting Changes to the Photo Library](https://developer.apple.com/documentation/photokit/requesting-changes-to-the-photo-library) — 確認の表示・1つのまとまり
- [PHAuthorizationStatus.limited](https://developer.apple.com/documentation/photos/phauthorizationstatus/limited) — 自動の選び直しを止めるキー
- [Delivering an Enhanced Privacy Experience](https://developer.apple.com/documentation/photokit/delivering-an-enhanced-privacy-experience-in-your-photos-app) — 限定アクセスではアルバムを扱えない
- [isNetworkAccessAllowed](https://developer.apple.com/documentation/photos/phimagerequestoptions/isnetworkaccessallowed)・[includeAssetSourceTypes](https://developer.apple.com/documentation/photos/phfetchoptions/includeassetsourcetypes)・[photoScreenshot](https://developer.apple.com/documentation/photos/phassetmediasubtype/photoscreenshot)
- [VNClassifyImageRequest](https://developer.apple.com/documentation/vision/vnclassifyimagerequest)・[supportedIdentifiers()](https://developer.apple.com/documentation/vision/vnclassifyimagerequest/supportedidentifiers())・[VNClassifyImageRequestRevision2](https://developer.apple.com/documentation/vision/vnclassifyimagerequestrevision2)
- [Classifying images for categorization and search](https://developer.apple.com/documentation/vision/classifying-images-for-categorization-and-search)
- [thermalState](https://developer.apple.com/documentation/foundation/processinfo/thermalstate-swift.property)・[isLowPowerModeEnabled](https://developer.apple.com/documentation/foundation/processinfo/islowpowermodeenabled)
- [NSPrivacyAccessedAPIType](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitype) — Required Reason APIの一覧
- [isExcludedFromBackup](https://developer.apple.com/documentation/foundation/urlresourcevalues/isexcludedfrombackup)・[Optimizing Your App's Data for iCloud Backup](https://developer.apple.com/documentation/foundation/optimizing-your-app-s-data-for-icloud-backup)
- [forum 793303（modificationDate）](https://developer.apple.com/forums/thread/793303)・[forum 773992（シミュレーターでのVision）](https://developer.apple.com/forums/thread/773992)
