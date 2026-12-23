//
//  SkyGazeView.swift
//  Soramoyou
//
//  「空を仰ぐ」の画面の全体 ⭐️（sky-gaze 5.4。重ね表示・曲・コメントは PR 3 以降）
//
//  並び・今のページ・読み込みの状態は `SkyGazeViewModel` が持ち、この画面は外から受け取って描くだけにする
//  （VM の持ち主は外。PR 5 ではタブの側＝MainTabView・GuestTabView。design.md「状態（SkyGazeViewModel）」）。
//
//  何を出すか（決まりは純関数 `SkyGazeViewContent`・`SkyGazeViewPageContent` の 1 か所）:
//  - 最初の読み込み中: 白のくるくる
//  - 公開の投稿が 0 件: 「まだ空がありません」
//  - 最初の読み込みの失敗: 「やり直す」（design.md の Error Handling の表は「理由と『やり直す』」。理由の文言がまだ決まっていないので、今は出さない。6.1 で決める）
//  - 投稿を出せる: 縦のページ送り（`SkyGazePager`）。1 ページの中身は
//    - 投稿が引けた: 本物の 1 枚の中身（`SkyGazeSlideView`）。`isCurrentPage` に「VM の今のページか」を渡す
//    - 投稿が引けない: 余白の色（標準の 3 色）だけ
//    - 1 巡した（`.finished`）: 「新しい順番で見る」
//    - 続きを読めない（`.loadFailed`）: 「やり直す」
//  見た目の仕上げ（文字の大きさ・置き場・色）は 6.1。ここは最小の形にする。
//
//  先読み（`SkyGazePhotoPrefetcher`）はこの画面が持つ（5.2 から持ち越した仕事）:
//  - 先読みする URL（`SkyGazePhotoPrefetchPlan.urls`）を、出たとき（onAppear）と、結果が変わるたび（onChange）に渡す
//  - 消えるとき（onDisappear）に全部止める（`stopAll()`）
//  止まった知らせ（onSettle）だけには繋がない。最初のページ・読み足し・並びの置き換え（新しい順番）は、
//  どれも onSettle なしで届くため。
//
//  読み込みを始める（`loadIfNeeded`）のは、この画面ではなく VM の持ち主の仕事にする。
//  見る人の uid と、いいね・お気に入りの状態を読む処理を決めるのは持ち主のため。持ち主が呼ばなければ、読み込み中のまま。
//
//  本番の画面（PR 5 でタブが使う）なので `#if DEBUG` では包まない。
//  ⚠️ この画面の識別子と型の名前には、DEBUG の入口の起動の引数の文字を入れない
//    （Release に入口の文字が無いことを、組んだ物の中の文字で確かめるため）。
//

import SwiftUI

// MARK: - 画面

/// 「空を仰ぐ」の画面の全体 ⭐️
///
/// VM を外から受け取り、状態に合わせて「読み込み中・0 件・失敗・縦のページ送り」のどれかを出す。
/// 縦のページ送りの止まった知らせは、そのまま VM の `pageDidSettle` へ渡す（今のページを変えるのは VM の 1 か所）。
struct SkyGazeView: View {
    // MARK: - Properties

    /// 並び・今のページ・読み込みの状態（持ち主は外。この画面は読むのと、ボタンとページ送りから VM の口を呼ぶだけ）
    @ObservedObject var viewModel: SkyGazeViewModel

    /// 先読みの部品の持ち主（画面を出している間は 1 つだけ。描き直しのたびに作り直さない）
    @StateObject private var prefetchOwner = SkyGazePhotoPrefetchOwner()

    // MARK: - Initialization

    /// 初期化（ほかのファイルの持ち主から作れるよう、明示的に書く。private な状態を持つ型の自動の初期化子に頼らない）
    /// - Parameter viewModel: 並び・今のページ・読み込みの状態（持ち主は外。読み込みを始める `loadIfNeeded` も持ち主が呼ぶ）
    init(viewModel: SkyGazeViewModel) {
        _viewModel = ObservedObject(wrappedValue: viewModel)
    }

    // MARK: - Body

    var body: some View {
        // 先読みする URL（今のページの次の 2 ページの、投稿のページの 1 枚目。決まりは SkyGazePhotoPrefetchPlan の 1 か所）。
        // VM が変わるたびにこの画面が描き直されるので、ここで毎回作り、変わったときだけ下の onChange で部品へ渡す
        let prefetchTargets = SkyGazePhotoPrefetchPlan.urls(
            pages: viewModel.pages,
            currentPage: viewModel.currentPage,
            post: { page in viewModel.post(for: page) }
        )
        ZStack {
            switch SkyGazeViewContent.make(phase: viewModel.phase) {
            case .loading:
                loadingView
            case .empty:
                emptyView
            case .failed:
                failedView
            case .pages:
                pager
            }
        }
        // 先読みの出入りは、状態で中身が入れ替わっても残る外側（この ZStack）に付ける
        // （中身に付けると、読み込み中 → 投稿を出せる、の切り替えのたびに止めて始め直してしまう）
        .onAppear {
            // 出たとき: その時点の URL を渡す（最初のページは止まった知らせなしで届くので、ここと下の onChange で拾う）
            prefetchOwner.prefetcher.update(targets: prefetchTargets)
        }
        .onChange(of: prefetchTargets) { newTargets in
            // 結果が変わったとき: 止まった・読み足した・並びを置き換えた、のどれでも、ここで部品へ渡す
            // （部品は、まだ要る先読みは止めずに、要らなくなった分だけ止める）
            prefetchOwner.prefetcher.update(targets: newTargets)
        }
        .onDisappear {
            // 消えるとき: 先読みを全部止める（画面から外れた後も通信を続けないため）
            prefetchOwner.prefetcher.stopAll()
        }
    }

    // MARK: - 縦のページ送り

    /// 縦のページ送り（投稿を出せるとき）
    private var pager: some View {
        SkyGazePager(
            pages: viewModel.pages,
            currentPage: viewModel.currentPage,
            onSettle: { page in
                // 止まったページを VM へ渡す（VM がその場で今のページを変え、残りが少なければ読み足す）。
                // 読み足しの Task は待たない（返り値は使わない）
                _ = viewModel.pageDidSettle(page)
            }
        ) { page in
            pageView(for: page)
        }
        // 縦のページ送りは画面いっぱいに敷く（写真を安全領域の中に収めるのは 1 枚の中身の側。見本と同じ置き方）
        .ignoresSafeArea()
    }

    /// 縦のページ送りの 1 ページの中身
    ///
    /// ページ送りは、並びから抜けたばかりのページでも描けるよう求める（`SkyGazePager.content` の説明）。
    /// 投稿が引けないページは、余白の色だけにする（固まらず、次へ払える）。
    /// `isCurrentPage` は呼ばれたときの VM の今のページで決める（ページ送りは、描き直しのたびにこの中身を作り直す）。
    @ViewBuilder
    private func pageView(for page: SkyGazePage) -> some View {
        switch SkyGazeViewPageContent.make(page: page, post: viewModel.post(for: page)) {
        case let .slide(post):
            // 今のページでなくなったら、複数枚の横めくりが 1 枚目に戻る（5.3 の決まり。渡さないと組めない口）
            SkyGazeSlideView(post: post, isCurrentPage: page == viewModel.currentPage)
        case .blank:
            SkyGazeViewBackdrop()
        case .finished:
            ZStack {
                SkyGazeViewBackdrop()
                SkyGazeViewActionButton(title: "新しい順番で見る", identifier: Self.newRoundButtonIdentifier) {
                    // 新しい順番を作って最初から読む（古い順番の読み込みは VM が世代で捨てる）
                    Task { await viewModel.startNewRound() }
                }
            }
        case .loadFailed:
            ZStack {
                SkyGazeViewBackdrop()
                SkyGazeViewActionButton(title: "やり直す", identifier: Self.loadMoreRetryButtonIdentifier) {
                    // 続きの読み込みだけをやり直す（読めている投稿と位置はそのまま）
                    Task { await viewModel.retryLoadMore() }
                }
            }
        }
    }

    // MARK: - 画面全体の状態

    /// 最初の読み込み中（白のくるくる）
    private var loadingView: some View {
        ZStack {
            SkyGazeViewBackdrop()
            ProgressView()
                .progressViewStyle(.circular)
                .tint(.white)
                .accessibilityLabel("読み込み中")
                .accessibilityIdentifier(Self.loadingIdentifier)
        }
    }

    /// 公開の投稿が 0 件（文言は design.md「Error Handling」の表）
    private var emptyView: some View {
        ZStack {
            SkyGazeViewBackdrop()
            Text("まだ空がありません")
                .font(.callout.weight(.semibold))
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier(Self.emptyTextIdentifier)
                .modifier(SkyGazeViewPlate())
        }
    }

    /// 最初の読み込みの失敗（今は「やり直す」だけ。design.md の Error Handling の表は「理由と『やり直す』」だが、理由の文言がまだ決まっていないので、6.1 で足す）
    private var failedView: some View {
        ZStack {
            SkyGazeViewBackdrop()
            SkyGazeViewActionButton(title: "やり直す", identifier: Self.retryButtonIdentifier) {
                // 同じ順番の続きから読み直す（まだ 1 枚も見せていないので、順番は作り直さない）
                Task { await viewModel.retry() }
            }
        }
    }

    // MARK: - 識別子（UI テストが読む）

    /// 最初の読み込み中のくるくる
    static let loadingIdentifier = "SkyGazeView.loading"
    /// 「まだ空がありません」
    static let emptyTextIdentifier = "SkyGazeView.emptyText"
    /// 最初の読み込みの失敗の「やり直す」
    static let retryButtonIdentifier = "SkyGazeView.retryButton"
    /// 1 巡した後の「新しい順番で見る」
    static let newRoundButtonIdentifier = "SkyGazeView.newRoundButton"
    /// 続きを読めないページの「やり直す」
    static let loadMoreRetryButtonIdentifier = "SkyGazeView.loadMoreRetryButton"
}

// MARK: - 何を出すかの決まり（純関数）

/// 画面の全体に何を出すか ⭐️（`SkyGazePhase` から決める純関数の結果）
///
/// `SkyGazePhase` は失敗の中身（Error）を持つので比べられない。試験で比べられるよう、出すものだけの値にする。
enum SkyGazeViewContent: Equatable {
    /// 最初の読み込み中（くるくる）
    case loading
    /// 公開の投稿が 0 件（「まだ空がありません」）
    case empty
    /// 最初の読み込みの失敗（「やり直す」）
    case failed
    /// 縦のページ送り（投稿を 1 枚以上出せる）
    case pages

    /// 画面全体の状態から、出すものを決める（副作用なし）
    /// - Parameter phase: VM の画面全体の状態
    /// - Returns: 出すもの
    nonisolated static func make(phase: SkyGazePhase) -> SkyGazeViewContent {
        switch phase {
        case .loading:
            .loading
        case .ready:
            .pages
        case .empty:
            .empty
        case .failed:
            .failed
        }
    }
}

/// 縦のページ送りの 1 ページに何を出すか ⭐️（ページと、引いた投稿から決める純関数の結果）
enum SkyGazeViewPageContent {
    /// 本物の 1 枚の中身（引けた投稿）
    case slide(Post)
    /// 余白の色だけ（投稿のページなのに、投稿が引けない＝並びから抜けたばかりなど）
    case blank
    /// 1 巡した（「新しい順番で見る」）
    case finished
    /// 続きを読めない（「やり直す」）
    case loadFailed

    /// ページと、そのページから引いた投稿から、出すものを決める（副作用なし）
    /// - Parameters:
    ///   - page: 縦のページ送りの 1 ページ
    ///   - post: そのページから引いた投稿（`SkyGazeViewModel.post(for:)` の結果。引けなければ nil）
    /// - Returns: 出すもの
    nonisolated static func make(page: SkyGazePage, post: Post?) -> SkyGazeViewPageContent {
        switch page {
        case .post:
            guard let post else { return .blank }
            return .slide(post)
        case .finished:
            return .finished
        case .loadFailed:
            return .loadFailed
        }
    }
}

// MARK: - 先読みの部品の持ち主

/// 先読みの部品の持ち主（`@StateObject` で画面に 1 つだけ持たせるための入れ物）
///
/// `SkyGazePhotoPrefetcher` は ObservableObject ではないので、そのままでは `@StateObject` に入れられない。
/// `@State` に直に入れると、画面の値が作り直されるたびに新しい部品を作っては捨てる。
/// `@StateObject` は画面が出ている間は最初の 1 個を持ち続けるので、この入れ物に包む。
/// @Published を持たないので、中身を使っても画面は描き直されない。
@MainActor
private final class SkyGazePhotoPrefetchOwner: ObservableObject {
    /// 先読みの部品（縮め方と倍率は、表示と同じ `SkyGazePhotoLoading.current`）
    let prefetcher: SkyGazePhotoPrefetcher

    init() {
        prefetcher = SkyGazePhotoPrefetcher()
    }
}

// MARK: - 部品（最小の見た目。仕上げは 6.1）

/// 写真の無いページと画面全体の状態の下地（余白の標準の 3 色。画面いっぱい）
private struct SkyGazeViewBackdrop: View {
    var body: some View {
        LinearGradient(
            // 色の無い投稿と同じ標準の 3 色（数字の写しは作らない）
            colors: SkyGazeBackdrop.colors(for: nil),
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
    }
}

/// 白い文字とボタンの後ろに敷く、半透明の黒い板（明るい空の色の上でも白い文字を読めるようにする）
private struct SkyGazeViewPlate: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(Color.black.opacity(0.35))
            )
            .padding(.horizontal, 32)
    }
}

/// 画面の状態のボタン（「やり直す」「新しい順番で見る」）
///
/// 見た目は 1 枚の中身の「やり直す」に合わせる（白い文字・白い縁の丸い枠・44pt 四方以上）。仕上げは 6.1。
private struct SkyGazeViewActionButton: View {
    /// ボタンの文字（読み上げの名前にも使う）
    let title: String
    /// UI テストが読む識別子
    let identifier: String
    /// 押したときの処理
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.callout.weight(.semibold))
                .foregroundColor(.white)
                .padding(.horizontal, 20)
                // 指で押しやすい大きさ（44pt 四方以上）にする
                .frame(minWidth: 44, minHeight: 44)
                .overlay(
                    Capsule()
                        .stroke(Color.white.opacity(0.9), lineWidth: 1.5)
                )
                .contentShape(Capsule())
        }
        .accessibilityLabel(title)
        .accessibilityIdentifier(identifier)
        .modifier(SkyGazeViewPlate())
    }
}
