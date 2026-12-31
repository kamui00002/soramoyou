//
//  SkyGazeCommentSheet.swift
//  Soramoyou
//
//  「空を仰ぐ」のコメントのシート ⭐️（sky-gaze 6.3・要件 8・design.md「コメント — 要件 8」）
//
//  重ね表示のコメントのボタンを押すと、下からシートが出る（高さは半分と全部。つまみで動かす・閉じる）。
//  中身は、ホーム・ギャラリーの詳細画面と同じ `CommentSection`（一覧と入力欄）をそのまま載せる（文言も見た目も変えない）。
//
//  決まり（tasks.md 6.3 の利用者の決定と指揮の決定）:
//  - コメントを読むのは、シートが出たときだけ（開くたびに 1 回。詳細画面と同じ）。ボタンを押すまでは 1 回も読まない（要件 8.5）
//  - 下地は詳細画面と同じ濃い紺（`DesignTokens.Colors.detailBackground`。`CommentSection` の文字が白のため）
//  - 閉じ方はつまみだけ（「閉じる」のボタンは足さない）
//  - 標準のシートのまま（後ろを触れる設定は付けない）＝開いている間は次の投稿へ進まず、空だけ表示も切り替わらない（要件 8.4）
//  - 書きかけは、同じ投稿のコメントをもう一度開けば残る。別の投稿のコメントを開いたら消える。送れたら消える
//    （決まりは `SkyGazeCommentDraft` の 1 か所。送れたら空にするのは `CommentSection` 自身）
//  - ゲスト（見ている人の uid が無い）は、押してもシートを開かず、読みもしない（要件 10.3。決まりは `SkyGazeCommentTarget.make` の 1 か所。
//    「ログインが必要です」の案内は、この手前で画面（`SkyGazeView`）が `SkyGazeGuestNotice` で出す＝前の門）
//  - 件数: 送れたら +1・消せたら −1 を `CommentViewModel.onCountChanged` で受け、持ち主（画面）が投稿の写しの件数へ足す
//    （0 未満にしない決まりは `SkyGazeCommentCount` の 1 か所）
//
//  シートを付けるのは、縦のページ送りの 1 ページの中ではなく、画面の全体（`SkyGazeView`）。
//  ページの入れ物は縦の払いで作り直されるので、開いた状態を持たせない（撮った人のプロフィールの全画面と同じ理由）。
//  付け方は `SkyGazeCommentSheetPresenter` 1 つにまとめ、本番の画面と DEBUG の見本の両方が同じ物を使う
//  （見本の UI テストが、本番と同じ「開く・書きかけ・件数」の道を通るようにするため）。
//
//  ⚠️ このファイルの識別子と型の名前には、DEBUG の入口の起動の引数の文字を入れない（本番の部品のため）。
//
//  iOS 16.0 で使える API だけを使う（このアプリの最低は 16.0。pbxproj の IPHONEOS_DEPLOYMENT_TARGET）:
//  - `presentationDetents`・`presentationDragIndicator` は 16.0 から（`MusicPickerSheet` に前例）
//  - 下地を付ける `presentationBackground` は 16.4 からなので使わず、中身の後ろに不透明の色を敷く
//    （`MusicPickerSheet` と同じ形。半分の高さのシートは新しい iOS では半透明になり、後ろの写真が透けるため）
//

import SwiftUI

// MARK: - シート

/// コメントのシートの中身 ⭐️（一覧と入力欄。下地は濃い紺・高さは半分と全部・つまみあり）
///
/// コメントの読み書きをする `CommentViewModel` は、このシートが 1 つ持つ（シートを開くたびに作り直される＝その投稿専用）。
/// 投稿ごとに分けるのは、送信の途中で閉じて別の投稿を開いても、件数の知らせが元の投稿へ届くようにするため
/// （知らせの行き先は、作ったときの投稿で決まる）。
struct SkyGazeCommentSheet: View {
    // MARK: - Properties

    /// どの投稿のコメントか
    let target: SkyGazeCommentTarget

    /// 入力欄の文字（書きかけ。持ち主は外＝画面。`CommentSection` が送れたら自分で空にする）
    @Binding var draftText: String

    /// コメントの読み書き（このシートが出ている間だけ持つ）
    @StateObject private var commentViewModel: CommentViewModel

    // MARK: - Initialization

    /// 初期化
    /// - Parameters:
    ///   - target: どの投稿のコメントか
    ///   - draftText: 入力欄の文字（書きかけ。持ち主は外）
    ///   - makeViewModel: コメントの読み書きの部品を作る（本番は `CommentViewModel()`。DEBUG の見本は通信しない偽物を渡す）。
    ///     シートが出ている間に 1 回だけ呼ぶ（`@StateObject` が最初の 1 個を持ち続けるため、描き直しでは呼ばない）
    ///   - onCountChanged: コメントを送れた（+1）・消せた（−1）ときに呼ぶ。失敗では呼ばない
    init(
        target: SkyGazeCommentTarget,
        draftText: Binding<String>,
        makeViewModel: @escaping @MainActor () -> CommentViewModel,
        onCountChanged: @escaping (Int) -> Void
    ) {
        self.target = target
        _draftText = draftText
        // 自動の閉包（@autoclosure）なので、作るのは最初の 1 回だけ。件数の知らせの行き先もそのときに付ける
        _commentViewModel = StateObject(wrappedValue: Self.makeCommentViewModel(makeViewModel, onCountChanged: onCountChanged))
    }

    // MARK: - Body

    var body: some View {
        // CommentSection は自分ではスクロールしないので、ここでスクロールに包む（詳細画面は画面全体の ScrollView の中に置いている）
        ScrollView {
            CommentSection(
                postId: target.postID,
                postUserId: target.postUserID,
                commentViewModel: commentViewModel,
                commentText: $draftText
            )
            // 詳細画面と同じ余白（詳細画面は CommentSection を含む VStack に .padding() を付けている）
            .padding()
        }
        .accessibilityIdentifier(Self.scrollIdentifier)
        // 下地は詳細画面と同じ濃い紺。中身の後ろに不透明に敷き、シートの下の端（ホームバーの所）まで伸ばす
        // （presentationBackground は iOS 16.4 からなので使わない。ファイルの冒頭の説明）
        .background(DesignTokens.Colors.detailBackground.ignoresSafeArea())
        // 高さは半分と全部（design.md「コメント」）。つまみで動かし、下へ払えば閉じる（「閉じる」のボタンは足さない）
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .task {
            // シートが出たときに 1 回だけ読む（開くたびに読み直す。詳細画面と同じ）。
            // ボタンを押すまでは、このシートが作られないので読まない（要件 8.5）
            await commentViewModel.fetchComments(postId: target.postID)
        }
    }

    // MARK: - Private

    /// コメントの読み書きの部品を作り、件数の知らせの行き先を付ける
    /// - Parameters:
    ///   - makeViewModel: 部品を作る
    ///   - onCountChanged: 件数の知らせの行き先
    /// - Returns: 知らせの行き先を付けた部品
    @MainActor
    private static func makeCommentViewModel(
        _ makeViewModel: @MainActor () -> CommentViewModel,
        onCountChanged: @escaping (Int) -> Void
    ) -> CommentViewModel {
        let viewModel = makeViewModel()
        viewModel.onCountChanged = onCountChanged
        return viewModel
    }

    // MARK: - 識別子（UI テストが読む）

    /// シートの中のスクロール（シートが出ているかを UI テストが見る）
    static let scrollIdentifier = "SkyGazeCommentSheet.scroll"
}

// MARK: - シートの付け方（本番の画面と DEBUG の見本で共有）

/// コメントのシートを、画面の全体に付ける ⭐️
///
/// - 開くのは `target` に値が入ったとき（`SkyGazeCommentTarget.make` が nil を返すゲストでは入らない）
/// - 開いたとき、書きかけの決まり（`SkyGazeCommentDraft.opening`）で「残す・消す」を決める
/// - 入力欄の文字は、書きかけのうち「開いている投稿の分」だけを読み書きする（`text(for:)`・`editing(text:postID:)`）
///
/// 書きかけの文字は、この部品の中では読まない（Binding のまま渡す）。
/// 持ち主の body が書きかけを読むと、1 文字打つたびに持ち主の body が回り、縦のページ送りのページを作り直すため。
struct SkyGazeCommentSheetPresenter: ViewModifier {
    /// 開いている投稿（nil なら閉じている。シートを下へ払って閉じると nil に戻る）
    @Binding var target: SkyGazeCommentTarget?
    /// 書きかけ（持ち主は外＝画面）
    @Binding var draft: SkyGazeCommentDraft
    /// コメントの読み書きの部品を作る（本番は `CommentViewModel()`）
    let makeViewModel: @MainActor () -> CommentViewModel
    /// 件数が変わったとき（投稿の ID と増減）。持ち主が投稿の写しの件数へ足す
    let onCountChanged: (_ postID: String, _ delta: Int) -> Void

    func body(content: Content) -> some View {
        content
            .sheet(item: $target) { target in
                SkyGazeCommentSheet(
                    target: target,
                    draftText: Self.draftText(for: target.postID, in: $draft),
                    makeViewModel: makeViewModel,
                    onCountChanged: { [onCountChanged] delta in
                        // 知らせの行き先は、シートを作ったときの投稿（送信の途中で閉じても、元の投稿へ届く）
                        onCountChanged(target.postID, delta)
                    }
                )
            }
            .onChange(of: target?.postID) { postID in
                // 開いたとき（nil → 投稿）だけ、書きかけを「残す・消す」の決まりに通す。閉じたとき（→ nil）は何もしない
                guard let postID else { return }
                draft = draft.opening(postID: postID)
            }
    }

    /// 書きかけのうち、渡した投稿の分の文字を読み書きする Binding
    ///
    /// 読むと、ほかの投稿の書きかけは空として見える。書くと、ほかの投稿の書きかけを上書きしない
    /// （送信の途中で閉じて別の投稿を開いた後に、`CommentSection` が「送れたので空にする」を書いても、今の書きかけを消さない）。
    /// - Parameters:
    ///   - postID: 開いている投稿の ID
    ///   - draft: 書きかけ（持ち主の Binding）
    /// - Returns: 入力欄に渡す Binding
    private static func draftText(for postID: String, in draft: Binding<SkyGazeCommentDraft>) -> Binding<String> {
        Binding(
            get: { draft.wrappedValue.text(for: postID) },
            set: { newText in draft.wrappedValue = draft.wrappedValue.editing(text: newText, postID: postID) }
        )
    }
}

// MARK: - 決まり（純関数・値の型）

/// コメントのシートで開く投稿 ⭐️（`.sheet(item:)` に渡す）
struct SkyGazeCommentTarget: Identifiable, Equatable {
    /// 投稿の ID
    let postID: String
    /// 投稿した人の uid（`CommentSection` が「投稿した人はほかの人のコメントも消せる」を決めるのに使う）
    let postUserID: String

    /// シートの見分け（投稿の ID）
    var id: String {
        postID
    }

    /// コメントのボタンを押したときに、開く投稿を決める（副作用なし）
    ///
    /// ゲスト（見ている人の uid が nil）には開かない（要件 10.3。Firestore のルールで、ゲストはコメントを読めないため）。
    /// 「ログインが必要です」の案内は、この手前で画面（`SkyGazeView`）が `SkyGazeGuestNotice` で出す（前の門）。ここは二重の門の後ろ側で、何も出さない。
    /// - Parameters:
    ///   - postID: 投稿の ID
    ///   - postUserID: 投稿した人の uid
    ///   - viewerUserId: 見ている人の uid（ゲストは nil）
    /// - Returns: 開く投稿。開かないなら nil
    nonisolated static func make(postID: String, postUserID: String, viewerUserId: String?) -> SkyGazeCommentTarget? {
        guard viewerUserId != nil else { return nil }
        return SkyGazeCommentTarget(postID: postID, postUserID: postUserID)
    }
}

/// コメントの書きかけ ⭐️（どの投稿の書きかけか・文字。「残す・消す」の決まりはここ 1 か所）
///
/// 持ち主は画面（`SkyGazeView`）。書きかけは 1 つだけ持つ（最後に開いた投稿の分）。
/// - 同じ投稿のコメントをもう一度開いた: 残す
/// - 別の投稿のコメントを開いた: 消す（その投稿の書きかけを空で始める）
/// - 送れた: `CommentSection` が入力欄を空にする（`editing(text: "", …)` が届く）
struct SkyGazeCommentDraft: Equatable {
    /// どの投稿の書きかけか（まだ一度も開いていなければ nil）
    private(set) var postID: String?
    /// 書きかけの文字
    private(set) var text: String

    /// 何も書いていない（まだ一度も開いていない）
    static let empty = SkyGazeCommentDraft(postID: nil, text: "")

    /// コメントのシートを開いたときの書きかけ（副作用なし）
    /// - Parameter postID: 開いた投稿の ID
    /// - Returns: 同じ投稿なら今のまま。別の投稿（か初めて）なら、その投稿の空の書きかけ
    nonisolated func opening(postID: String) -> SkyGazeCommentDraft {
        guard self.postID != postID else { return self }
        return SkyGazeCommentDraft(postID: postID, text: "")
    }

    /// 渡した投稿の入力欄に出す文字（副作用なし）
    /// - Parameter postID: 開いている投稿の ID
    /// - Returns: その投稿の書きかけなら文字。ほかの投稿の書きかけなら空
    nonisolated func text(for postID: String) -> String {
        self.postID == postID ? text : ""
    }

    /// 入力欄の文字が変わったときの書きかけ（副作用なし）
    /// - Parameters:
    ///   - text: 新しい文字
    ///   - postID: 文字が変わった入力欄の投稿の ID
    /// - Returns: 同じ投稿なら文字を替えた書きかけ。ほかの投稿なら今のまま（今の書きかけを上書きしない）
    nonisolated func editing(text: String, postID: String) -> SkyGazeCommentDraft {
        guard self.postID == postID else { return self }
        return SkyGazeCommentDraft(postID: postID, text: text)
    }
}

/// ボタンの件数の増減の決まり ⭐️（0 未満にしない。VM と DEBUG の見本で共有する）
enum SkyGazeCommentCount {
    /// 件数に増減を足す（副作用なし）
    /// - Parameters:
    ///   - delta: 増減（送れたら +1・消せたら −1）
    ///   - count: 今の件数
    /// - Returns: 足した件数（0 未満にはしない。並びを読み直せばサーバーの値に戻る）
    nonisolated static func applying(_ delta: Int, to count: Int) -> Int {
        max(0, count + delta)
    }
}
