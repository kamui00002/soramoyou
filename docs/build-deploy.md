# ビルド・デプロイ・運用ガイド ☀️

## テスト・動作確認（コミット前必須）

### チェックリスト
- [ ] 実装した機能が正常に動作するか
- [ ] 既存機能に影響がないか
- [ ] エラー・警告が発生しないか（Xcodeコンソール確認）
- [ ] UI/UXが期待通りか（各デバイスサイズで確認）
- [ ] パフォーマンスに問題はないか
- [ ] メモリリークがないか（Instruments使用）
- [ ] 画像の読み込み・表示が正常か
- [ ] Firebase連携が正常に動作するか

### iOS開発時の確認方法
```bash
# Xcodeでビルド＆実行
# Command + R または ▶ボタン

# 確認すべきデバイス・OS
- iPhone SE (小画面)
- iPhone 14 Pro (標準)
- iPhone 14 Pro Max (大画面)
- iOS最小サポートバージョン
```

### テストの前にEmulatorを起動する（本番につながないため）⭐️
テスト（単体テスト・UIテスト）のときだけ、アプリはFirebaseの接続先をEmulator（手元のMacで動く偽物のFirebase）へ切り替える。プロジェクトIDも`demo-soramoyou-security`の偽物になる（`Soramoyou/Soramoyou/Services/FirebaseEmulatorSwitch.swift`）。

```bash
# 別のターミナルで起動したままにする（Java 21 以上が要る）。ID はアプリ側・functions の test:emulator と同じにする
firebase emulators:start --only auth,firestore,storage --project demo-soramoyou-security
```

- 最初に切り替わったかだけを確かめる：単体テストは`-only-testing:SoramoyouTests/FirebaseEmulatorSwitchTests`、UIテストは`-only-testing:SoramoyouUITests/FirebaseEmulatorUITests`。緑になってから、ほかを回す
- Emulatorを起動していないと、Firebaseを使うテストはつながらずに落ちる（本番へは行かない）。Firestoreの書き込みは失敗せずに待ち続けるので、`-test-timeouts-enabled YES`を付けて回す
- Functions（そらとも）のEmulatorは起動しない。関数を呼ぶテストは、つながらずに落ちる
- UIテストは、UIテストのターゲットにある同じ名前の`XCUIApplication`（`SoramoyouUITests/XCUIApplication.swift`）が、起動のたびに目印を渡す。モジュール名（Xcode 27では`XCUIAutomation`）を付けて元の型を直に書くと目印が渡らず本番につながるので、CIの`scripts/check-uitests-launch-guard.sh`が止める

### 確認項目詳細

#### 画像関連
- [ ] 写真選択が正常に動作
- [ ] 編集機能（フィルター・ツール）が正常に動作
- [ ] 画像圧縮が適切に行われている
- [ ] サムネイル生成が正常
- [ ] カメラロール保存が正常

#### Firebase関連
- [ ] 認証（ログイン・新規登録）が正常
- [ ] Firestoreへの保存・読み込みが正常
- [ ] Firebase Storageへの画像アップロードが正常
- [ ] セキュリティルールが正しく動作

#### UI/UX
- [ ] タブバーが正常に表示・動作
- [ ] 画面遷移がスムーズ
- [ ] AdMobバナー広告が適切に表示
- [ ] ダークモード対応（実装時）
- [ ] ローディング表示が適切

### Xcodeコンソールでの確認
```
# エラー・警告がないことを確認
# 特に以下をチェック
- Thread 1: signal SIGABRT（クラッシュ）
- EXC_BAD_ACCESS（メモリ関連エラー）
- Firebase関連のエラーログ
```

---

## PR作成時のガイドライン

### PRタイトル
```
[機能] 空の写真にフィルター機能を追加
[修正] アルバム画面のクラッシュを解消
[改善] 画像読み込み速度の向上
```

### PR本文に含める内容
```markdown
## 変更内容
- [具体的な変更内容を箇条書き]

## 実装詳細
- [技術的な詳細]

## テスト結果
- [x] iOS シミュレータで動作確認
- [x] 実機で動作確認
- [x] 既存機能への影響なし

## スクリーンショット（該当する場合）
[画像を添付]

## 備考
[特記事項があれば]
```

---

> 除外設定は実際の `.gitignore` を参照。新規ファイル作成時、GitHubに上げるべきでないものは必ず追記すること。

---

## Info.plist 必要な権限

⚠️ 実体は `project.pbxproj` の `INFOPLIST_KEY_*`（Debug / Release の両方）に置いている。
文言を変えるときは**両方**を直すこと。以下は現行の実文言。

```xml
<key>NSPhotoLibraryUsageDescription</key>
<string>空の写真を選んで投稿するために使います。「空の写真を写真アプリのアルバムへ」をオンにしたときは、写真が空かどうかをこのiPhoneの中だけで判定し、「写真」アプリのアルバムにまとめます。</string>

<key>NSPhotoLibraryAddUsageDescription</key>
<string>撮影・編集した写真を保存するために、カメラロールへの書き込みアクセスが必要です。</string>

<key>NSCameraUsageDescription</key>
<string>空を撮影して投稿するためにカメラを使用します。</string>

<key>NSLocationWhenInUseUsageDescription</key>
<string>投稿への位置情報の追加と、ゴールデンアワー通知の時刻計算のために位置情報を使用します。</string>
```

---

## 修正時の注意事項

### 慎重に確認すること
1. **影響範囲の確認**
   - 修正によって他の処理に問題がないか
   - 関連する機能すべてをチェック

2. **既存の期待動作を維持**
   - 他の動作も修正が必要な場合は対応
   - 既存機能が正常に動作するよう修正

3. **段階的な実装**
   - 大きな変更は小さく分割
   - 各ステップで動作確認

---

## デバッグ・トラブルシューティング

### エラー発生時の対応
1. **エラーメッセージを正確に確認**
2. **関連するコードを特定**
3. **段階的に原因を切り分け**
4. **修正後は必ず動作確認**

### よくある問題と対処

#### Firebase関連
```
問題: "Permission denied"
対処: Firestoreセキュリティルールを確認
```

---

## Issue作成時のガイドライン

### タイトル形式
```
[機能] 具体的な機能名
[修正] 具体的な問題
[改善] 具体的な改善内容
```

### Issue本文のテンプレート
```markdown
## 背景・目的
[なぜこのIssueが必要か]

## 実装内容
[何を実装するか（具体的に）]

## 期待される動作
[完成後の状態]

## 技術的な考慮事項
[注意すべき点、技術的な制約など]

## タスク
- [ ] ブランチ作成
- [ ] 実装
- [ ] テスト
- [ ] PR作成

## 備考
[その他の情報]
```

---

## 最終確認チェックリスト（作業完了前）

- [ ] 全ての機能が正常に動作する
- [ ] 既存機能に影響がない
- [ ] エラー・警告が表示されない
- [ ] コードに適切なコメントがある
- [ ] 不要なコンソールログを削除した
- [ ] `.gitignore`に必要なファイルを追加した
- [ ] コミットメッセージが適切
- [ ] PRの説明が十分
