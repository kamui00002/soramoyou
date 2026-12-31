//
//  SkyGazeGuestNotice.swift
//  Soramoyou
//
//  「空を仰ぐ」でゲストが書き込むボタンを押したときの案内 ⭐️（sky-gaze 6.5・要件 10.3・10.5）
//
//  ここに置く物:
//  - 押したボタン（`SkyGazeGuestAction`）: いいね・お気に入り・コメント・通報・ブロックの 5 つ
//  - 出す案内（`SkyGazeGuestNotice`）と、出すかどうかの決まり（`SkyGazeGuestNotice.make`。副作用なしの関数）
//    - 見ている人の uid（`viewerUserId`）があれば案内は出さない（nil）。ゲスト（nil）のときだけ返す
//    - 門の物差しは 6.3（コメント）・6.4（「…」のメニュー）と同じ `viewerUserId`（`isSignedIn` は使わない。物差しを増やさないため）
//    - 通報とブロックは同じ案内（詳細画面と同じ文）
//  - 案内の付け方（`SkyGazeGuestNoticePresenter`）。本番の画面と DEBUG の見本で同じ物を使う
//
//  文言は 2026-12-24 の利用者の決定どおり（一字も変えない）。見出しは前例（HomeView の通報・ブロックの案内）どおり
//  「ログインが必要です」、ボタンは「OK」だけ。通報・ブロックの本文は HomeView の案内と一字一句同じ。
//
//  案内の状態は、画面の @State に、ほかの状態（メニューの状態・コメントの開く投稿）とは別に持つ。
//  ⚠️ ダイアログの isPresented の set は閉じるときに古い控えで値を丸ごと書き戻すことがある（6.4 で、同じ値の中に置いた知らせが消えた）。
//    別の置き場にしておけば、ほかの状態が書き戻されても案内は消えない。モデルの @Published にも置かない（6.4 の実行時の警告と同じ理由）。
//
//  本番の部品なので `#if DEBUG` では包まない。
//  ⚠️ このファイルの識別子と型の名前には、DEBUG の入口の起動の引数の文字を入れない（本番の部品のため）。
//

import SwiftUI

// MARK: - 押したボタン

/// ゲストが押しうる、書き込むボタン ⭐️（重ね表示のいいね・お気に入り・コメントと、「…」のメニューの通報・ブロック）
enum SkyGazeGuestAction: CaseIterable {
    /// いいね
    case like
    /// お気に入り（🔖）
    case favorite
    /// コメント（シートを開く。ゲストは読むのも書くのもできない＝要件 10.3）
    case comment
    /// この投稿を通報
    case report
    /// このユーザーをブロック
    case block

    /// 「…」のメニューの項目から、案内の門を通す操作を決める（副作用なし）
    ///
    /// 通報・ブロックだけが門を通る。「詳しく見る」は書き込まないので nil（ゲストも今までどおり詳細画面を開ける）。
    /// 本番の画面と DEBUG の見本で同じ対応を使うため、ここ 1 か所に置く。
    /// - Parameter menuItem: 押したメニューの項目
    /// - Returns: 門を通す操作。門を通さない項目は nil
    nonisolated static func make(menuItem: SkyGazePostMenuItem) -> SkyGazeGuestAction? {
        switch menuItem {
        case .showDetail:
            nil
        case .report:
            .report
        case .block:
            .block
        }
    }
}

// MARK: - 出す案内

/// ゲストに出す「ログインが必要です」の案内 ⭐️（本文は押したボタンごとに変える）
enum SkyGazeGuestNotice: Equatable {
    /// いいねを押した
    case like
    /// お気に入りを押した
    case favorite
    /// コメントを押した
    case comment
    /// 通報かブロックを押した（同じ文）
    case reportOrBlock

    /// 見出し（前例の HomeView の通報・ブロックの案内と同じ）
    static let title = "ログインが必要です"

    /// 本文（2026-12-24 の利用者の決定どおり）
    var message: String {
        switch self {
        case .like:
            "ログインすると、空にいいねできます。"
        case .favorite:
            "ログインすると、空をお気に入りに保存できます。"
        case .comment:
            "ログインすると、コメントを読んだり書いたりできます。"
        case .reportOrBlock:
            // HomeView の通報・ブロックの案内と一字一句同じ
            "ログインすると、投稿の通報とユーザーのブロックができます。"
        }
    }

    /// 押したボタンと見ている人から、出す案内を決める（副作用なし）
    ///
    /// - Parameters:
    ///   - action: 押したボタン
    ///   - viewerUserId: 見ている人の uid（ゲストは nil。6.3・6.4 の門と同じ物差し）
    /// - Returns: 出す案内。ログイン中（uid がある）なら nil＝案内を出さず、いつもどおり書き込む
    nonisolated static func make(for action: SkyGazeGuestAction, viewerUserId: String?) -> SkyGazeGuestNotice? {
        // ログイン中は案内を出さない（書き込みはいつもの口が受け持つ）
        guard viewerUserId == nil else { return nil }
        switch action {
        case .like:
            return .like
        case .favorite:
            return .favorite
        case .comment:
            return .comment
        case .report, .block:
            return .reportOrBlock
        }
    }
}

// MARK: - 付け方（本番の画面と DEBUG の見本で共有）

/// ゲストへの案内を画面の全体に付ける ⭐️
///
/// 見出しは「ログインが必要です」、ボタンは「OK」だけ、本文は案内ごとの文。閉じたら nil に戻す。
/// ページの中でなく画面の全体に付ける（ページの入れ物は縦の払いで作り直されるので、出している状態を持たせない。メニュー・コメントと同じ理由）。
struct SkyGazeGuestNoticePresenter: ViewModifier {
    /// 出している案内（nil なら出していない。持ち主は外＝画面の @State）
    @Binding var notice: SkyGazeGuestNotice?

    func body(content: Content) -> some View {
        content
            .alert(
                SkyGazeGuestNotice.title,
                isPresented: Binding(
                    get: { notice != nil },
                    set: { if !$0 { notice = nil } }
                ),
                presenting: notice
            ) { _ in
                // ボタンは「OK」だけ（前例どおり。ログイン画面へは運ばない）
                Button("OK") { notice = nil }
            } message: { notice in
                Text(notice.message)
            }
    }
}
