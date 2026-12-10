//
//  WhatsNewContent.swift ⭐️
//  Soramoyou
//
//  アップデートで増えた新機能を、既存ユーザーに「1回だけ」紹介するための
//  コンテンツ定義・永続化キー・表示判定をまとめた single source of truth。
//
//  - 表示判定は純関数 `WhatsNewGate.shouldPresent` に隔離（テスト対象）。
//  - 新機能セットを更新したら `currentID` を新しい文字列に変えるだけで、
//    再び全既存ユーザーに「1回だけ」表示される（ビルド番号とは非連動にして
//    ビルド番号ドリフトでの誤発火を避ける）。
//

import SwiftUI

/// What's New（新機能紹介）のコンテンツと永続化キーの定義。
enum WhatsNewContent {
    /// 今回の新機能セットの識別子。
    /// 新機能を追加したら、この文字列を変更する（例: "2026-09-phase2"）。
    /// `lastSeenWhatsNewVersion` がこの値と一致していれば「既読」とみなす。
    // 2026-12-10: 次の版＝空写真の自動アルバム（Kiro sky-photo-auto-album タスク17.1）と、パノラマを選べるようにした直し（main feda977d）。
    //   1.18.0 の 4 ページ（今日のおすすめ・プロフィールに見せるもの・ホームのめくり・全画面の写真ビューア）は、
    //   1.18.0〜1.18.6 で出し切った（既読）ので載せない（利用者の決定 2026-12-10）。
    // 2026-10-28: 1.17.0 と 1.18.0 の枝を揃えたとき（main 2f273c8 を取り込んだ）、1.17.0 の今日のおすすめのページを前に残し、
    //   1.18.0 のページを後ろに並べた（利用者の決定 2026-10-28）。1.17.0 のページは 1.18.0 でも外さずに残す
    //   （利用者の決定 2026-10-29）。ID は 1.18.0 の値（1.17.0 の値は既読にした人に出ないので使えない）。
    // 2026-10-26: 1.17.0 = 今日のおすすめのそらもよう。1.16.0〜1.16.1 で出したリアクション＋プロフィールからブロックの
    //   2 ページは出し切った（既読）ので載せない。
    // 2026-10-24: 1.18.0 = プロフィールの見せる/見せない（PR-B・計画書 ~/.claude/plans/profile-visibility-toggles.md）。
    //   1.16.0 の 2 ページ（リアクション・プロフィールからブロック）は出し切った（既読）ので載せない。
    //   1.18.0 の What's New は 2 ページ（利用者の決定）→ 2026-10-28 に 3 ページ（全画面の写真ビューアが後から生まれたので足した・利用者の決定）。
    //   2 ページ目（ホームを左右にめくる・写真を 2 回タップでいいね）と 3 ページ目（全画面の写真ビューア）は
    //   PR-H が足した（pages では 1.17.0 のページの後ろなので 3. と 4.）。1.18.0 を出す前なら ID はこのままでよい（まだ公開していないので、既読にした人は検証用の端末だけ）。
    // 2026-10-21: そらとものリアクション（soratomo-reactions 8.4）。「プロフィールからブロック」（#192）はまだどの版でも
    //   出していないので、リアクションの後ろに 2 ページ目として残す（利用者の決定 2026-10-21・設計の U1 は
    //   「リアクションのページは 1 枚」と読む）。リアクションのページの文言は利用者が承認済み（tasks 10・2026-10-22）。
    // 2026-10-19: ほかの人のプロフィールの「…」からブロックできるようにした（C 項目 3・ブロックするとお互いのフォローも外れる）。
    //   1.15.0 のそらとも 2 ページは出し切った（既読）ので載せない（利用者の決定 2026-10-19）。
    // 2026-10-12: 1.15.0 = そらとも（友達グループで空を共有）の一般公開＋「グループを抜ける」（soratomo-public-launch 7.1）。
    //   1.13.0〜1.14.x は、クレームのある人だけに別の識別子で「先行公開」の紹介を出していた。1.15.0 で登録済みの
    //   全員が使えるようになったので、先行公開の紹介をやめ、全員向けのこの What's New に載せ直した。
    // ⚠️ 過去の値はすべて使えない（同じ ID のままページを足しても、既読の人には表示されない）。
    //    `WhatsNewGateTests.testCurrentIDDiffersFromPastIDs` が、下の一覧と違うことを確かめる（一覧に足したらテストにも足す）:
    //    - "2026-09-sky-camera"（空カメラ段階A＋空だけ編集）: 1.11.0 / 1.11.1 で全ユーザーが既読
    //    - "2026-09-sky-ae"（空優先AE 単独）: 検証用 build 102 のテスターが既読
    //    - "2026-09-ranking-recommended"（ランキング＋おすすめの空）: 未リリース。ページ構成が変わったので使わなかった
    //    - "2026-09-ranking-sky-ae"（いいねランキング＋私のおすすめの空＋空優先AE）: 1.12.0〜1.14.x で既読
    //    - "2026-10-soratomo-beta"（そらともの先行公開の紹介・別のキーで既読にしていた）: 紛らわしいので使わない
    //    - "2026-10-soratomo-public"（そらともの一般公開＋グループを抜ける）: 1.15.0 で既読
    //    - "2026-10-block-from-profile"（プロフィールからブロック単独）: 未リリース。リアクションと 2 ページにしたので使わなかった
    //    - "2026-10-soratomo-reactions"（そらとものリアクション＋プロフィールからブロック）: 1.16.0 / 1.16.1 で既読
    //    - "2026-10-daily-pick"（今日のおすすめのそらもよう）: 1.17.0 で既読
    //    - "2026-10-profile-visibility"（1.17.0 の今日のおすすめ＋1.18.0 の 3 ページ）: 1.18.0〜1.18.6 で既読
    static let currentID = "2026-12-sky-album"

    // MARK: - 永続化キー（UserDefaults / @AppStorage）

    /// 既読済みの What's New 識別子を保存するキー。
    static let lastSeenKey = "lastSeenWhatsNewVersion"

    /// オンボーディング完了フラグのキー（ContentView と共有。綴り厳密一致）。
    /// `true` = 旧バージョンからの既存ユーザー（オンボ済み）→ What's New 対象。
    static let onboardingCompletedKey = "hasCompletedOnboarding"

    /// Living Sky（空を動かす）初回コーチマークの既読フラグを保存するキー（EditView と共有）。
    /// What's New とは別枠の一度きり通知だが、永続化キーの置き場所はここに集約する運用に合わせる。
    static let hasSeenLivingSkyCoachMarkKey = "hasSeenLivingSkyCoachMark"

    // MARK: - 紹介ページ

    /// 今回の新機能紹介ページ（空写真の自動アルバムを出す版）
    ///
    /// 1. 空写真の自動アルバム（Kiro sky-photo-auto-album タスク17.1）。文は 2026-12-10 に利用者が承認した案。
    ///    題と本文は SkyAlbumCopy から読む（本機能の言葉の決まり＝要件13.1〜13.3・13.7 のテストに乗せるため。
    ///    置き場は利用者の決定 2026-12-10）。段階1 は写真を勝手に入れず、候補を確かめてから入れるので、
    ///    「入れる前に確かめられます」と書く。印は設定の区画と同じ（SkyAlbumCopy.symbol(.settingsSection)）。
    ///    配色はオンボーディングの 1 枚と揃えた青緑（Claude が決めた）。
    ///    新規ユーザー向けのオンボーディングにも 1 枚ある（OnboardingView の「写真アプリのアルバム」・利用者の決定 2026-12-05）。
    /// 2. パノラマも投稿できる（写真を選ぶ一覧にパノラマが並ぶようにした直し）。文と札「新機能」は 2026-12-10 に利用者が承認した案。
    ///    実機で見たのは「一覧に並ぶ → 選ぶ → 投稿」と、そらともの一覧に並ぶところまで。全画面での見え方は確かめていないので書かない。
    ///    ⚠️ 直しの本体（main feda977d）はこの枝にまだ無い。main を取り込む前に、この枝から出す版を作らないこと（宣伝が嘘になる）。
    ///    新規ユーザー向けのオンボーディングには入れない（新しく入れた人は「選べなかった」を知らないため・利用者の決定 2026-12-05）。
    ///    印は pano（パノラマ）。配色は朝焼けの黄色から青（Claude が決めた）。
    /// ⚠️ 1.18.0 の 4 ページは出し切った（既読）ので載せない（利用者の決定 2026-12-10）。
    static let pages: [WhatsNewPage] = [
        WhatsNewPage(
            icon: SkyAlbumCopy.symbol(.settingsSection),
            badge: "新機能",
            // 題と本文の改行は SkyAlbumCopy の文が持つ（言葉の途中で折れないよう、意味の切れ目で改行してある）
            title: SkyAlbumCopy.text(.whatsNewTitle),
            description: SkyAlbumCopy.text(.whatsNewDescription),
            gradientColors: [
                Color(red: 0.56, green: 0.86, blue: 0.78),
                Color(red: 0.24, green: 0.62, blue: 0.64),
            ]
        ),
        WhatsNewPage(
            icon: "pano",
            badge: "新機能",
            // 言葉の途中で折り返さないよう、意味の切れ目で改行する
            title: "パノラマも\n投稿できるように",
            // 改行はほかのページの "\n" と同じ（複数行の文字列で書いている）
            description: """
            写真を選ぶ画面に
            パノラマ写真も並ぶようになりました
            投稿にも、そらともにも使えます
            """,
            gradientColors: [
                Color(red: 0.99, green: 0.84, blue: 0.66),
                Color(red: 0.42, green: 0.58, blue: 0.88),
            ]
        ),
    ]
}

// MARK: - WhatsNewPage Model

/// What's New の1ページぶんのデータ。
struct WhatsNewPage: Identifiable {
    let id = UUID()
    /// SF Symbol 名（showsShootingDiagram=true のページでは未使用）
    let icon: String
    /// アイコン上のバッジ文言（例: "新機能"）
    let badge: String
    let title: String
    let description: String
    /// 背景グラデーション（OnboardingView と統一感のある配色）
    let gradientColors: [Color]
    /// true の場合、SF Symbol の代わりに「撮り方の図解」(ShootingGuideDiagram)を表示する。
    var showsShootingDiagram: Bool = false
}

// MARK: - WhatsNewGate（表示判定・純関数）

/// What's New を表示すべきかを判定する純関数。UI/永続化に非依存でテスト可能。
enum WhatsNewGate {
    /// 表示すべきかを返す。
    /// - Parameters:
    ///   - currentID: 現在の新機能セット識別子（`WhatsNewContent.currentID`）。
    ///   - lastSeenID: 既読済みの識別子（未読なら ""）。
    ///   - hasCompletedOnboarding: オンボーディング完了済みか。
    ///     新規ユーザー（false）にはオンボ自体で新機能が伝わるため表示しない。
    /// - Returns: 「オンボ完了済み（＝既存ユーザー）」かつ「未読」のときだけ true。
    static func shouldPresent(
        currentID: String,
        lastSeenID: String,
        hasCompletedOnboarding: Bool
    ) -> Bool {
        // 新規ユーザーには出さない（アップデートした既存ユーザー限定）
        guard hasCompletedOnboarding else { return false }
        // 同じ識別子を既読なら出さない（1回だけ）
        return lastSeenID != currentID
    }
}
