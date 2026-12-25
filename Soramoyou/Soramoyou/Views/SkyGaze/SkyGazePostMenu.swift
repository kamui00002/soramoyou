//
//  SkyGazePostMenu.swift
//  Soramoyou
//
//  「空を仰ぐ」の「…」のメニュー（詳しく見る・通報・ブロック） ⭐️（sky-gaze 6.4・要件 6.9・11.1・11.2）
//
//  ここに置く物:
//  - 何を出すか（`SkyGazePostMenuContent.items`）: いつも「詳しく見る」。他の人の投稿（ゲストも）なら加えて「この投稿を通報」「このユーザーをブロック」。
//    自分の投稿は「詳しく見る」だけ（編集・削除は詳細画面の中）
//  - 押した後どうなるか（`SkyGazePostMenuState`。値の型で、移り方は全部副作用なしの関数）:
//    - 詳しく見る → 今までの詳細画面（`PostDetailView`）を全画面で開く。閉じたら、その投稿を 1 回だけ読み直す（design.md 127 行）
//    - 通報 → 「通報理由を選択」→ 送れたときだけ「通報しました」。失敗は「エラー」＋理由の文
//    - ブロック → 「ユーザーをブロック」の確認 → 保存できたら何も出さない（`.userBlocked` の知らせで VM がその人の投稿を抜く＝要件 11.2）。失敗は「エラー」
//    - ゲスト（見ている人の uid が nil）は、通報・ブロックを押しても理由の選択・確認へ進まず、何も送らない（「ログインが必要です」の案内は 6.5）
//  - 「…」のボタン（`SkyGazePostMenuButton`。置くのは重ね表示の右上＝空だけ表示の決まりがそのまま効く）
//  - ダイアログ・詳細画面の付け方（`SkyGazePostMenuPresenter`）。本番の画面と DEBUG の見本で同じ物を使う
//
//  文言は詳細画面（HomeView の PostDetailView）と一字一句同じにする（tasks.md 6.4）。送るのは `PostDetailViewModel` の
//  `submitReport`・`blockPostAuthor`（design.md 232 行）。「送れたか」は返り値だけで決める（「reportError が空＝送れた」で決めない）。
//
//  ⚠️ このファイルの識別子と型の名前には、DEBUG の入口の起動の引数の文字を入れない（本番の部品のため）。
//

import SwiftUI

// MARK: - メニューの項目

/// 「…」のメニューの項目 ⭐️
enum SkyGazePostMenuItem: CaseIterable, Equatable {
    /// 詳しく見る（今までの詳細画面を開く。要件 6.9）
    case showDetail
    /// この投稿を通報（要件 11.1）
    case report
    /// このユーザーをブロック（要件 11.1・11.2）
    case block

    /// 項目の文字（詳細画面のメニューと同じ文言）
    var title: String {
        switch self {
        case .showDetail:
            "詳しく見る"
        case .report:
            "この投稿を通報"
        case .block:
            "このユーザーをブロック"
        }
    }

    /// 項目のアイコン（通報・ブロックは詳細画面と同じ）
    var systemImage: String {
        switch self {
        case .showDetail:
            "info.circle"
        case .report:
            "flag"
        case .block:
            "hand.raised"
        }
    }

    /// 赤で出すか（通報・ブロックは詳細画面と同じく destructive）
    var isDestructive: Bool {
        switch self {
        case .showDetail:
            false
        case .report, .block:
            true
        }
    }
}

/// 「…」のメニューに何を出すか ⭐️（純関数）
enum SkyGazePostMenuContent {
    /// メニューの項目を決める（副作用なし）
    ///
    /// - 自分の投稿: 「詳しく見る」だけ（編集・削除は詳細画面の中にある）
    /// - 他の人の投稿: 「詳しく見る」「この投稿を通報」「このユーザーをブロック」
    /// - ゲスト（`viewerUserId` が nil）: 他の人の投稿と同じ 3 つ（要件 10.3 でゲストも押せる。押した後に進まないのは `SkyGazePostMenuState`）
    /// - Parameters:
    ///   - postUserID: 投稿した人の uid
    ///   - viewerUserId: 見ている人の uid（ゲストは nil）
    /// - Returns: 並べる項目（上から順）
    nonisolated static func items(postUserID: String, viewerUserId: String?) -> [SkyGazePostMenuItem] {
        if let viewerUserId, viewerUserId == postUserID {
            return [.showDetail]
        }
        return [.showDetail, .report, .block]
    }
}

// MARK: - 送った結果

/// 通報・ブロックを送った結果 ⭐️（`PostDetailViewModel` の返り値と、そのときの理由の文）
struct SkyGazePostActionResult: Equatable {
    /// 送れた（保存できた）か（`submitReport`・`blockPostAuthor` の返り値）
    let succeeded: Bool
    /// 失敗の理由の文（`PostDetailViewModel.reportError`。送れたとき・ゲストで送らなかったときは nil）
    let errorMessage: String?
}

/// 送った後に出す知らせ ⭐️（文言は詳細画面と同じ）
enum SkyGazePostMenuAlert: Equatable {
    /// 通報を送れた（「通報しました」）
    case reportSent
    /// 送れなかった（「エラー」＋理由の文）
    case failed(message: String)

    /// 見出し
    var title: String {
        switch self {
        case .reportSent:
            Self.reportSentTitle
        case .failed:
            Self.failedTitle
        }
    }

    /// 本文
    var message: String {
        switch self {
        case .reportSent:
            Self.reportSentMessage
        case let .failed(message):
            message
        }
    }

    /// 「通報しました」（詳細画面と同じ）
    static let reportSentTitle = "通報しました"
    /// 通報を送れたときの本文（詳細画面と同じ）
    static let reportSentMessage = "ご報告ありがとうございます。内容を確認いたします。"
    /// 失敗の見出し（詳細画面・プロフィールのブロックの失敗と同じ）
    static let failedTitle = "エラー"
}

// MARK: - 押した後の状態（値の型・移り方は副作用なし）

/// 「…」のメニューを押した後の状態 ⭐️（持ち主は画面＝`SkyGazeView`。ページの中に持たせない）
///
/// どのダイアログ・画面を出しているかを 1 つの値にまとめ、移り方（押した・送った・閉じた）を副作用なしの関数で決める。
/// 単体の試験（`SkyGazePostMenuTests`）はこの関数を固定する。
///
/// ⚠️ 送った後の知らせ（`alert`）だけは、画面ではこの値に書き込まない。`afterReport`・`afterBlock` が返した `alert` を、
/// 付け方の部品（`SkyGazePostMenuPresenter`）の別の @State に写して出す。理由は `alert` の説明を参照。
struct SkyGazePostMenuState {
    /// 「通報理由を選択」を出している投稿（nil なら出していない）
    private(set) var reportTarget: Post?
    /// 「ユーザーをブロック」の確認を出している投稿（nil なら出していない）
    private(set) var blockTarget: Post?
    /// 全画面で開いている詳細画面の投稿（nil なら開いていない）
    var detailPost: Post?
    /// 最後に開いた詳細画面の投稿の ID（閉じたときの読み直しに使う。全画面の onDismiss には投稿が来ないため、開いたときに控える）
    private(set) var openedDetailPostID: String?
    /// 送った後の知らせ（`afterReport`・`afterBlock` が返す結果。nil なら出さない）
    ///
    /// 画面はこの値を、付け方の部品の別の @State（`resultAlert`）に写して持つ。
    /// 理由: ダイアログの isPresented の set は閉じるときに 2 回呼ばれることがあり、2 回目は古い控えを読んで
    /// この値を丸ごと書き戻す。同じ値の中に知らせを置くと、立てた直後に消える（6.4 の UI テストで 10 回に 1 回起きた。
    /// 記録では、送った後に知らせを立てた 3 ms 後に、2 回目の set が知らせの無い古い値を読んでいた）。
    var alert: SkyGazePostMenuAlert?

    /// 何も出していない
    init() {}

    /// メニューの項目を押したときの状態（副作用なし）
    ///
    /// 投稿は押したときのものを控える（確認に答えたときの「今のページ」では引かない）。
    /// - Parameters:
    ///   - item: 押した項目
    ///   - post: その「…」の投稿
    ///   - viewerUserId: 見ている人の uid（ゲストは nil）
    /// - Returns: 押した後の状態。ゲストが通報・ブロックを押したときは今のまま（何も出さない・何も送らない）
    nonisolated func selecting(_ item: SkyGazePostMenuItem, post: Post, viewerUserId: String?) -> SkyGazePostMenuState {
        var next = self
        switch item {
        case .showDetail:
            // ゲストも開ける（今までの詳細画面はゲストでも開ける）
            next.detailPost = post
            next.openedDetailPostID = post.id
        case .report:
            // ゲストは理由の選択へ進まない（案内は 6.5）
            guard viewerUserId != nil else { return self }
            next.reportTarget = post
        case .block:
            // ゲストは確認へ進まない（案内は 6.5）
            guard viewerUserId != nil else { return self }
            next.blockTarget = post
        }
        return next
    }

    /// 「通報理由を選択」を閉じたとき（理由を選んだ・キャンセル・外を押した）の状態（副作用なし）
    nonisolated func closingReportReasons() -> SkyGazePostMenuState {
        var next = self
        next.reportTarget = nil
        return next
    }

    /// 「ユーザーをブロック」の確認を閉じたとき（ブロック・キャンセル）の状態（副作用なし）
    nonisolated func closingBlockConfirmation() -> SkyGazePostMenuState {
        var next = self
        next.blockTarget = nil
        return next
    }

    /// 通報を送った後の状態（副作用なし）
    ///
    /// - 送れた: 「通報しました」
    /// - 送れず、理由の文がある: 「エラー」＋理由
    /// - 送れず、理由の文が無い（uid が取れなかった）: 何も出さない（詳細画面と同じ。案内は 6.5）
    nonisolated func afterReport(_ result: SkyGazePostActionResult) -> SkyGazePostMenuState {
        var next = self
        if result.succeeded {
            next.alert = .reportSent
        } else if let message = Self.nonEmpty(result.errorMessage) {
            next.alert = .failed(message: message)
        }
        return next
    }

    /// ブロックを保存した後の状態（副作用なし）
    ///
    /// - 保存できた: 何も出さない（`.userBlocked` の知らせで、VM がその人の投稿を抜く）
    /// - 保存できず、理由の文がある: 「エラー」＋理由（投稿は残る）
    /// - 保存できず、理由の文が無い（uid が取れなかった）: 何も出さない
    nonisolated func afterBlock(_ result: SkyGazePostActionResult) -> SkyGazePostMenuState {
        var next = self
        if !result.succeeded, let message = Self.nonEmpty(result.errorMessage) {
            next.alert = .failed(message: message)
        }
        return next
    }

    /// 詳細画面を閉じたときの状態と、読み直す投稿の ID（副作用なし）
    /// - Returns: 閉じた後の状態と、読み直す投稿の ID（開いていなければ nil＝読み直さない。1 回開いたら 1 回だけ返す）
    nonisolated func closingDetail() -> (state: SkyGazePostMenuState, refreshPostID: String?) {
        var next = self
        next.detailPost = nil
        next.openedDetailPostID = nil
        return (next, openedDetailPostID)
    }

    /// 前後の空白を除いて、空なら nil にする
    private nonisolated static func nonEmpty(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }
}

// MARK: - 「…」のボタン

/// 「…」のボタン ⭐️（重ね表示の右上。押すとメニューが開く）
///
/// 白の「…」に影を付け、押せる範囲は 44pt 四方以上（重ね表示のほかのボタンと同じ数）。読み上げの名前は「メニュー」。
struct SkyGazePostMenuButton: View {
    /// この 1 枚の投稿の ID（識別子に入れる）
    let postID: String
    /// 並べる項目（`SkyGazePostMenuContent.items` の結果）
    let items: [SkyGazePostMenuItem]
    /// 項目を押したとき
    let onSelect: (SkyGazePostMenuItem) -> Void

    var body: some View {
        Menu {
            ForEach(items, id: \.self) { item in
                Button(role: item.isDestructive ? .destructive : nil) {
                    onSelect(item)
                } label: {
                    Label(item.title, systemImage: item.systemImage)
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(PostReactionOverlayMetrics.iconFont)
                .foregroundColor(.white)
                .shadow(
                    color: PostReactionOverlayMetrics.shadowColor,
                    radius: PostReactionOverlayMetrics.shadowRadius,
                    x: 0,
                    y: PostReactionOverlayMetrics.shadowYOffset
                )
                // 44pt 四方の枠と contentShape は label の中に付ける（押せる範囲を広げるため。重ね表示のボタンと同じ）
                .frame(minWidth: PostReactionOverlayMetrics.minTapSize, minHeight: PostReactionOverlayMetrics.minTapSize)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(Self.accessibilityLabel)
        .accessibilityIdentifier(Self.identifier(postID: postID))
    }

    /// 読み上げの名前
    static let accessibilityLabel = "メニュー"

    /// 「…」のボタンの識別子（UI テストが読む）
    static func identifier(postID: String) -> String {
        "SkyGazeOverlay.menuButton.\(postID)"
    }
}

// MARK: - 送り手の持ち主

/// 通報・ブロックを送る `PostDetailViewModel` の持ち主（付け方の部品が `@StateObject` で 1 つだけ持つための入れ物）
///
/// @Published を持たないので、中身を使っても画面は描き直されない（`SkyGazePhotoPrefetchOwner` と同じ考え）。
@MainActor
final class SkyGazePostActionOwner: ObservableObject {
    /// 送り手（本番は `PostDetailViewModel()`。DEBUG の見本は偽の Firestore と認証を差した物）
    let viewModel: PostDetailViewModel

    init(viewModel: PostDetailViewModel) {
        self.viewModel = viewModel
    }
}

// MARK: - ダイアログ・詳細画面の付け方（本番の画面と DEBUG の見本で共有）

/// 「…」のメニューの後に出すダイアログと詳細画面を、画面の全体に付ける ⭐️
///
/// ページの中でなく画面の全体に付ける（ページの入れ物は縦の払いで作り直されるので、出している状態を持たせない。プロフィール・コメントと同じ理由）。
/// 修飾子が多いので、ダイアログごとに小さい部品へ分ける（body の型チェックを軽くするため）。
struct SkyGazePostMenuPresenter<Detail: View>: ViewModifier {
    /// 押した後の状態（持ち主は外＝画面）
    @Binding var state: SkyGazePostMenuState
    /// 通報・ブロックを送る物の持ち主
    @StateObject private var owner: SkyGazePostActionOwner
    /// 送った後の知らせ（「通報しました」・「エラー」）。`state` とは別の置き場に持つ
    ///
    /// 理由: ダイアログの isPresented の set は閉じるときに 2 回呼ばれることがあり、2 回目は古い控えを読んで
    /// `state` を丸ごと書き戻す。知らせを `state` の中に置くと、送った後に立てた直後に消える（6.4 で 10 回に 1 回起きた）。
    /// ここに置けば、`state` を古い控えで書き戻されても知らせは消えない。画面の全体に付く部品なので、ページの作り直しでも消えない
    @State private var resultAlert: SkyGazePostMenuAlert?
    /// 詳細画面の中身を作る（本番は `PostDetailView` に環境 2 つを入れ直した物）
    private let makeDetail: (Post) -> Detail
    /// 詳細画面を閉じたとき（投稿の ID）。持ち主が、その投稿を 1 回読み直す
    private let onDetailClosed: (String) -> Void
    /// 詳細画面の閉じる動きが終わったとき（7.3。`onDetailClosed` は読み直す ID があるときだけなので、必ず呼ばれる口を別に持つ）
    private let onDetailDismissed: () -> Void

    /// 初期化
    /// - Parameters:
    ///   - state: 押した後の状態（持ち主は外）
    ///   - makeViewModel: 送り手を作る（画面が出ている間に 1 回だけ呼ぶ。本番は `PostDetailViewModel()`）
    ///   - makeDetail: 詳細画面の中身を作る
    ///   - onDetailClosed: 詳細画面を閉じたとき
    ///   - onDetailDismissed: 詳細画面の閉じる動きが終わったとき（閉じるたびに必ず 1 回。音の配線へ「閉じ終わった」を伝えるため）
    init(
        state: Binding<SkyGazePostMenuState>,
        makeViewModel: @escaping @MainActor () -> PostDetailViewModel,
        makeDetail: @escaping (Post) -> Detail,
        onDetailClosed: @escaping (String) -> Void,
        onDetailDismissed: @escaping () -> Void
    ) {
        _state = state
        // 自動の閉包なので、作るのは最初の 1 回だけ
        _owner = StateObject(wrappedValue: SkyGazePostActionOwner(viewModel: makeViewModel()))
        self.makeDetail = makeDetail
        self.onDetailClosed = onDetailClosed
        self.onDetailDismissed = onDetailDismissed
    }

    func body(content: Content) -> some View {
        content
            .modifier(SkyGazeReportReasonDialog(state: $state, resultAlert: $resultAlert, viewModel: owner.viewModel))
            .modifier(SkyGazeBlockConfirmation(state: $state, resultAlert: $resultAlert, viewModel: owner.viewModel))
            .modifier(SkyGazePostMenuResultAlert(alert: $resultAlert))
            .fullScreenCover(
                item: Binding(
                    get: { state.detailPost },
                    set: { state.detailPost = $0 }
                ),
                onDismiss: {
                    // 閉じたら、その投稿を 1 回だけ読み直す（onDismiss には投稿が来ないので、開いたときに控えた ID を使う）
                    let closed = state.closingDetail()
                    state = closed.state
                    if let id = closed.refreshPostID {
                        onDetailClosed(id)
                    }
                    // 読み直す ID の有無に関わらず、閉じ終わったことを必ず伝える
                    onDetailDismissed()
                },
                content: { post in
                    makeDetail(post)
                }
            )
    }
}

/// 「通報理由を選択」（詳細画面と同じ文言・同じ並び）
private struct SkyGazeReportReasonDialog: ViewModifier {
    @Binding var state: SkyGazePostMenuState
    /// 送った後の知らせの置き場（`state` とは別。理由は `SkyGazePostMenuPresenter.resultAlert`）
    @Binding var resultAlert: SkyGazePostMenuAlert?
    let viewModel: PostDetailViewModel

    func body(content: Content) -> some View {
        content
            .confirmationDialog(
                "通報理由を選択",
                isPresented: Binding(
                    get: { state.reportTarget != nil },
                    set: { if !$0 { state = state.closingReportReasons() } }
                ),
                presenting: state.reportTarget
            ) { post in
                ForEach(ReportReason.allCases, id: \.self) { reason in
                    Button(reason.displayName) {
                        // 押したときの投稿（presenting で渡された物）を送る
                        Task { @MainActor in
                            let sent = await viewModel.submitReport(post: post, reason: reason)
                            // 何を出すかは純関数が決める。結果は state に書かず、別の置き場に写す（state は古い控えで書き戻されうるため）
                            if let alert = state.afterReport(SkyGazePostActionResult(succeeded: sent, errorMessage: viewModel.reportError)).alert {
                                resultAlert = alert
                            }
                        }
                    }
                }
                Button("キャンセル", role: .cancel) {}
            }
    }
}

/// 「ユーザーをブロック」の確認（詳細画面と同じ文言）
private struct SkyGazeBlockConfirmation: ViewModifier {
    @Binding var state: SkyGazePostMenuState
    /// 送った後の知らせの置き場（`state` とは別。理由は `SkyGazePostMenuPresenter.resultAlert`）
    @Binding var resultAlert: SkyGazePostMenuAlert?
    let viewModel: PostDetailViewModel

    func body(content: Content) -> some View {
        content
            .alert(
                "ユーザーをブロック",
                isPresented: Binding(
                    get: { state.blockTarget != nil },
                    set: { if !$0 { state = state.closingBlockConfirmation() } }
                ),
                presenting: state.blockTarget
            ) { post in
                Button("キャンセル", role: .cancel) {}
                Button("ブロック", role: .destructive) {
                    // 保存できたら何も出さない（.userBlocked の知らせで、VM がその人の投稿を抜く）
                    Task { @MainActor in
                        let saved = await viewModel.blockPostAuthor(post: post)
                        // 何を出すかは純関数が決める。結果は state に書かず、別の置き場に写す（通報と同じ理由）
                        if let alert = state.afterBlock(SkyGazePostActionResult(succeeded: saved, errorMessage: viewModel.reportError)).alert {
                            resultAlert = alert
                        }
                    }
                }
            } message: { _ in
                // 本文は詳細画面と一字一句同じ（プロフィール・ギャラリー・そらともとも同じ）
                Text(SkyGazePostMenuPresenterText.blockMessage)
            }
    }
}

/// 送った後の知らせ（「通報しました」・「エラー」）
///
/// 読むのも書くのも、付け方の部品の別の置き場（`resultAlert`）だけ。`state` には触らない（理由は `SkyGazePostMenuPresenter.resultAlert`）
private struct SkyGazePostMenuResultAlert: ViewModifier {
    @Binding var alert: SkyGazePostMenuAlert?

    func body(content: Content) -> some View {
        content
            .alert(
                alert?.title ?? "",
                isPresented: Binding(
                    get: { alert != nil },
                    set: { if !$0 { alert = nil } }
                ),
                presenting: alert
            ) { _ in
                Button("OK") { alert = nil }
            } message: { alert in
                Text(alert.message)
            }
    }
}

/// 付け方の部品の文言
enum SkyGazePostMenuPresenterText {
    /// ブロックの確認の本文（詳細画面と一字一句同じ）
    static let blockMessage = "この人の投稿が、ホーム・ギャラリー・そらともに表示されなくなります。お互いのフォローも外れます。ブロックしたことは相手に知らされません"
}
