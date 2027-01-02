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
//  - 最初の読み込みの失敗: 理由の文と「やり直す」（design.md の Error Handling の表。文は `SkyGazeViewMessage` の 1 か所。6.1 で足した）
//  - 投稿を出せる: 縦のページ送り（`SkyGazePager`）。1 ページの中身は
//    - 投稿が引けた: 本物の 1 枚の中身（`SkyGazeSlideView`）の上に、重ね表示（`SkyGazeOverlay`。6.1）。`isCurrentPage` に「VM の今のページか」を渡す
//    - 投稿が引けない: 余白の色（標準の 3 色）だけ
//    - 1 巡した（`.finished`）: 「すべての空を見終わりました」と「新しい順番で見る」（要件 5.4。文は 6.1 で足した）
//    - 続きを読めない（`.loadFailed`）: 「やり直す」だけ（要件 12.4 はボタンだけ）
//  「文＋ボタン」の見た目は、1 枚の中身の「やり直す」と同じ部品（`SkyGazeActionPanel`）を使う。
//
//  重ね表示（6.1）の値の渡し方:
//  縦のページ送りの 1 ページは別の UIHostingController に載るので、ページの中では `@EnvironmentObject` を読まない。
//  この画面が LikeManager・FavoriteManager を環境から読み（観測する）、いいね済みか・件数・押したときの処理を、
//  値とクロージャで重ね表示へ渡す。どちらかが変わるとこの画面の body が回り、`SkyGazePager` の更新
//  （`updateUIViewController` → `refreshContents`）で、生きているページの中身を作り直す。
//  撮った人のプロフィールは、この画面が持つ状態（`profileUserId`）で全画面に開く（要件 6.4・design.md「コメント」の節）。
//
//  コメント（6.3・要件 8）: コメントのボタンで、下からコメントのシート（`SkyGazeCommentSheet`）を出す。
//  開く投稿（`commentTarget`）と書きかけ（`commentDraft`）はこの画面が持ち、シートの付け方は `SkyGazeCommentSheetPresenter` 1 つ。
//  ゲストには開かない（`SkyGazeCommentTarget.make`）。送れた・消せたら、VM の投稿の写しの件数を増減する（`applyCommentCountChange`）。
//
//  VoiceOver（6.6・要件 13.1）: 1 ページの中身の全体を入れ物にして、読み上げの操作に「次の空」「前の空」を付ける（`SkyGazeVoiceOverPaging`）。
//  VoiceOver が動いていると縦の払いが読み上げの操作に取られるため、その代わりの道。行き先は操作を選んだページの隣（端の側は出さない）で、
//  移すのはページ送りの onSettle と同じ VM の `pageDidSettle`。移った後に、進んだ先の文（「投稿者 名前、札…」など。決まりは
//  `SkyGazeVoiceOverRule`）を読み上げる。
//
//  曲（7.3・要件 9）: 音の部品（`SkyGazeSoundController`）は外から受け取る（音オンをタブの行き来で保つため）。
//  ページが変わった・消えた・全面の画面を重ねた・アプリを閉じた、を音の部品へ伝えるのは `SkyGazeSoundWiring` 1 つ。
//  重ね表示へは、曲名とボタンの見た目を値（`SkyGazeOverlaySound`）で渡す。画面に出た・戻っただけでは鳴らさない（要件 9.9）。
//  コメントのシートを開いても止めない（要件 8.4）。ゲストにも同じように出す（要件 10.2）。
//  全面の画面は、持ち主（タブの側）も重ねる（そらとも・お知らせ）。重ねられてもこの画面の onDisappear は呼ばれず、自分では気づけないので、
//  「覆われているか」と「閉じ終わった回数」を `hostCover` で受け取り、自分の分と合わせて `SkyGazeSoundWiring` へ渡す（8.1・要件 9.8）。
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

// 押したときに VoiceOver が動いているか（`UIAccessibility.isVoiceOverRunning`）を読むため（6.2）
import UIKit

// MARK: - 画面

/// 「空を仰ぐ」の画面の全体 ⭐️
///
/// VM を外から受け取り、状態に合わせて「読み込み中・0 件・失敗・縦のページ送り」のどれかを出す。
/// 縦のページ送りの止まった知らせは、そのまま VM の `pageDidSettle` へ渡す（今のページを変えるのは VM の 1 か所）。
struct SkyGazeView: View {
    // MARK: - Properties

    /// 並び・今のページ・読み込みの状態（持ち主は外。この画面は読むのと、ボタンとページ送りから VM の口を呼ぶだけ）
    @ObservedObject var viewModel: SkyGazeViewModel

    /// 音オン・オフと、いつ鳴らすかを決める部品（sky-gaze 7.3。持ち主は外＝音オンをタブの行き来で保つため）
    ///
    /// 曲名が届いた・音オン/オフ・再生の状態のどれが変わっても、この画面が描き直され、ページの中のボタンも作り直される。
    @ObservedObject var sound: SkyGazeSoundController

    /// 先読みの部品の持ち主（画面を出している間は 1 つだけ。描き直しのたびに作り直さない）
    @StateObject private var prefetchOwner = SkyGazePhotoPrefetchOwner()

    /// いいねの状態（ホーム・ギャラリーと同じ物を共有する。要件 6.2）
    ///
    /// 環境から読むのはこの画面だけで、ページの中（重ね表示）へは値とクロージャで渡す（ファイルの冒頭の説明）。
    /// 観測するので、いいねが変わるとこの画面が描き直され、ページ送りの更新でページの中身も作り直される。
    @EnvironmentObject private var likeManager: LikeManager
    /// お気に入り（🔖）の状態（likeManager と同じ理由で、この画面だけが環境から読む）
    @EnvironmentObject private var favoriteManager: FavoriteManager

    /// 全画面で開いている撮った人のプロフィール（撮った人の uid。nil なら開いていない）
    @State private var profileUserId: String?

    /// 全面の画面（プロフィール・詳しく見る）が閉じ終わった回数（sky-gaze 7.3）
    ///
    /// 開いている物を持つ状態（`profileUserId`・`postMenuState.detailPost`）は、閉じる動きの始まりで nil になる。
    /// 動きの終わりは `onDismiss` でしか分からないので、ここでは数えて音の配線（`SkyGazeSoundWiring`）へ渡すだけにする。
    @State private var coverDismissCount = 0

    /// コメントのシートで開いている投稿（nil なら閉じている。sky-gaze 6.3）
    ///
    /// プロフィールと同じく、ページの中でなくこの画面が持つ（ページの入れ物は縦の払いで作り直されるため）。
    @State private var commentTarget: SkyGazeCommentTarget?
    /// コメントの書きかけ（同じ投稿をもう一度開けば残る・別の投稿を開いたら消える。決まりは `SkyGazeCommentDraft`）
    ///
    /// ⚠️ この画面の body では文字を読まない（Binding のままシートへ渡す）。読むと 1 文字打つたびにこの画面の body が回り、
    ///    縦のページ送りのページを作り直すため。
    @State private var commentDraft = SkyGazeCommentDraft.empty

    /// 「…」のメニューを押した後の状態（通報の理由・ブロックの確認・知らせ・詳細画面。sky-gaze 6.4）
    ///
    /// プロフィール・コメントと同じく、ページの中でなくこの画面が持つ（ページの入れ物は縦の払いで作り直されるため）。
    /// 移り方は `SkyGazePostMenuState` の副作用なしの関数で決め、この画面は結果を書き込むだけ。
    @State private var postMenuState = SkyGazePostMenuState()

    /// ゲストに出している「ログインが必要です」の案内（nil なら出していない。sky-gaze 6.5・要件 10.3）
    ///
    /// ⚠️ `postMenuState`・`commentTarget` とは別の @State に持つ。ダイアログの isPresented の set は閉じるときに
    ///    古い控えで値を丸ごと書き戻すことがあり、同じ値の中に置くと出した直後に消える（6.4 の知らせで起きた）。
    @State private var guestNotice: SkyGazeGuestNotice?

    /// 空だけ表示か（重ね表示・上下の幕・何枚目かのドットを消しているか。sky-gaze 6.2・design.md の `isChromeHidden`）
    ///
    /// 持ち主は外（タブの側がタブバーを出し入れするため。本物のタブバーへの配線は 8.1・8.3）。
    /// いつ消す・いつ戻すは `SkyGazeChromeRule` の 1 か所で決め、この画面は結果を書き込むだけ。
    @Binding var isChromeHidden: Bool

    /// 持ち主（タブの側）が重ねている全面の画面の状態（そらとも・お知らせ。sky-gaze 8.1・要件 9.8）
    ///
    /// 全面で重ねてもこの画面の `onDisappear` は呼ばれないので、持ち主から受け取らないと、覆われても曲が鳴り続ける。
    /// この画面は読むだけで書き戻さないので、Binding でなく値で受け取る。
    let hostCover: SkyGazeHostCover

    /// 写真・重ね表示と、文・ボタンの下に空ける量（pt。自作のタブバーに重ねないため。sky-gaze 8.1・要件 6.8）
    ///
    /// 写真にも掛ける（タブバーの裏に潜ると、そこが切れて見えるため）。空だけ表示でも同じ量なので、行き来で写真は動かない。
    /// 余白の色と上下の幕には掛けない（画面いっぱいのまま）。
    let bottomInset: CGFloat

    /// 解析イベントの送り口（名前と項目。sky-gaze 8.4）
    private let logEvent: (String, [String: Any]) -> Void

    // MARK: - Initialization

    /// 初期化（ほかのファイルの持ち主から作れるよう、明示的に書く。private な状態を持つ型の自動の初期化子に頼らない）
    /// - Parameters:
    ///   - viewModel: 並び・今のページ・読み込みの状態（持ち主は外。読み込みを始める `loadIfNeeded` も持ち主が呼ぶ）
    ///   - sound: 音オン・オフと、いつ鳴らすかを決める部品（持ち主は外。既定の値は付けない＝渡し忘れると組めない）
    ///   - isChromeHidden: 空だけ表示か（持ち主は外。既定の値は付けない＝渡し忘れると組めない。`isCurrentPage` と同じ考え）
    ///   - hostCover: 持ち主が重ねている全面の画面の状態（重ねる物が無ければ `.none`。既定の値は付けない＝渡し忘れると組めない）
    ///   - bottomInset: 写真・重ね表示と、文・ボタンの下に空ける量（浮いたタブバーが無ければ 0。既定の値は付けない＝渡し忘れると組めない）
    ///   - logEvent: 解析イベントの送り口（省くと本物。DEBUG の見本は、計測に数を混ぜないよう、何もしない物を渡す）
    init(
        viewModel: SkyGazeViewModel,
        sound: SkyGazeSoundController,
        isChromeHidden: Binding<Bool>,
        hostCover: SkyGazeHostCover,
        bottomInset: CGFloat,
        logEvent: @escaping (String, [String: Any]) -> Void = { name, parameters in
            LoggingService.shared.logEvent(name, parameters: parameters)
        }
    ) {
        _viewModel = ObservedObject(wrappedValue: viewModel)
        _sound = ObservedObject(wrappedValue: sound)
        _isChromeHidden = isChromeHidden
        self.hostCover = hostCover
        self.bottomInset = bottomInset
        self.logEvent = logEvent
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
            prefetchOwner.isOnScreen = true
            prefetchOwner.prefetcher.update(targets: prefetchTargets)
        }
        .onChange(of: prefetchTargets) { newTargets in
            // 結果が変わったとき: 止まった・読み足した・並びを置き換えた、のどれでも、ここで部品へ渡す
            // （部品は、まだ要る先読みは止めずに、要らなくなった分だけ止める）
            // 画面が裏に残っている間（ゲストの標準の TabView）は渡さない。戻ったときは上の onAppear が渡す
            prefetchOwner.prefetcher.update(
                targets: SkyGazePhotoPrefetchPlan.targets(newTargets, isOnScreen: prefetchOwner.isOnScreen)
            )
        }
        .onDisappear {
            // 消えるとき: 先読みを全部止める（画面から外れた後も通信を続けないため）
            prefetchOwner.isOnScreen = false
            prefetchOwner.prefetcher.stopAll()
        }
        // 撮った人のプロフィール（要件 6.4）。開き方は HomeView の他ユーザープロフィールと同じ（全画面・NavigationView・「閉じる」）。
        // ページの中でなく、この画面に付ける（ページの入れ物は縦の払いで作り直されるので、開いた状態を持たせない）
        .fullScreenCover(item: Binding<IdentifiableString?>(
            get: { profileUserId.map(IdentifiableString.init) },
            set: { profileUserId = $0?.id }
        ), onDismiss: {
            // 閉じる動きが終わった（音の配線が、覆われている扱いをここまで保つ。7.3）
            coverDismissCount += 1
        }) { wrapper in
            profileView(userId: wrapper.id)
        }
        // コメントのシート（要件 8）。プロフィールと同じく、ページの中でなくこの画面に付ける。
        // 標準のシートのまま（後ろを触れる設定は付けない）＝開いている間は次の投稿へ進まず、空だけ表示も切り替わらない（要件 8.4）
        .modifier(SkyGazeCommentSheetPresenter(
            target: $commentTarget,
            draft: $commentDraft,
            makeViewModel: { CommentViewModel() },
            onCountChanged: { [viewModel] postID, delta in
                // 送れたら +1・消せたら −1 を、VM が持つ投稿の写しへ足す（重ね表示の件数は post.commentsCount のまま変わる）
                viewModel.applyCommentCountChange(postID: postID, delta: delta)
                // 送れたときだけ記録する（消したときは送らない。決まりは SkyGazeAnalytics。要件 14.2）
                send(SkyGazeAnalytics.commentAdded(
                    delta: delta,
                    isOwnPost: SkyGazeAnalytics.isOwnPost(viewModel.post(for: .post(postID)), viewerUserId: viewModel.viewerUserId)
                ))
            }
        ))
        // 「…」のメニューの後のダイアログと詳細画面（sky-gaze 6.4・要件 6.9・11.1・11.2）。ページの中でなくこの画面に付ける
        .modifier(postMenuPresenter)
        // ゲストへの「ログインが必要です」の案内（sky-gaze 6.5・要件 10.3）。メニューと同じく、ページの中でなくこの画面に付ける
        .modifier(SkyGazeGuestNoticePresenter(notice: $guestNotice))
        // 空だけ表示を必ず戻すきっかけ（画面が消えた・バックグラウンド・VoiceOver・投稿でないページ・読み込み中/0 件/失敗）。
        // 決め直すのは SkyGazeChromeRule だけ（6.2）
        .modifier(SkyGazeChromeAutoReveal(
            isChromeHidden: $isChromeHidden,
            screenContent: SkyGazeViewContent.make(phase: viewModel.phase),
            pageKind: currentPageKind
        ))
        // 曲: ページが変わった・消えた・全面の画面を重ねた・閉じた、を音の部品へ伝える（sky-gaze 7.3）
        .modifier(soundWiring)
        // 計測: 見ている 1 回の区切りと、その間の数（sky-gaze 8.4・要件 14.1）
        .modifier(sessionWiring)
        // 広告カード: 戻ってきたときに、古い広告を外す（要件 15 の 15）
        .modifier(SkyGazeAdReturnWiring(onReturn: { [viewModel] in viewModel.refreshAds(isReturning: true) }))
    }

    /// 見ている 1 回の区切りを計測へ伝える配線（sky-gaze 8.4。body の式を長くしないよう、`soundWiring` と同じく外へ出す）
    private var sessionWiring: SkyGazeSessionWiring {
        SkyGazeSessionWiring(
            viewModel: viewModel,
            sound: sound,
            isChromeHidden: $isChromeHidden,
            logEvent: logEvent
        )
    }

    /// 画面の動きを音の部品へ伝える配線（sky-gaze 7.3）
    ///
    /// この画面が重ねる全面の画面は、撮った人のプロフィールと「詳しく見る」の 2 つ。コメントのシートは入れない（開いても曲を止めない。要件 8.4）。
    /// 持ち主（タブの側）が重ねる分（`hostCover`）は、配線の口を増やさずに、ここで合わせてから渡す（8.1。合わせ方は `SkyGazeHostCover.merged`）。
    private var soundWiring: SkyGazeSoundWiring {
        let cover = SkyGazeHostCover.merged(
            ownIsCovered: profileUserId != nil || postMenuState.detailPost != nil,
            ownDismissCount: coverDismissCount,
            host: hostCover
        )
        return SkyGazeSoundWiring(
            sound: sound,
            currentPage: viewModel.currentPage,
            nearbyTrackIds: SkyGazeSoundPlan.nearbyTrackIds(
                pages: viewModel.pages,
                currentPage: viewModel.currentPage,
                post: { page in viewModel.post(for: page) }
            ),
            isCovered: cover.isCovered,
            coverDismissCount: cover.dismissCount,
            trackId: { [viewModel] page in viewModel.post(for: page)?.musicTrackId },
            isOwnPost: { [viewModel] page in
                SkyGazeAnalytics.isOwnPost(viewModel.post(for: page), viewerUserId: viewModel.viewerUserId)
            }
        )
    }

    /// 今のページの種類（空だけ表示から見て、投稿のページか）
    private var currentPageKind: SkyGazeChromePageKind {
        SkyGazeChromePageKind.make(viewModel.currentPage.map { page in
            SkyGazeViewPageContent.make(page: page, post: viewModel.post(for: page))
        })
    }

    /// 写真・余白を 1 回押したとき（空だけ表示の切り替え。決まりは SkyGazeChromeRule）
    ///
    /// VoiceOver が動いているかは、押したその時に読む（要件 7.4）。
    private func toggleChrome() {
        let wasHidden = isChromeHidden
        let isHidden = SkyGazeChromeRule.isHidden(
            after: .tap(pageKind: .post, isVoiceOverRunning: UIAccessibility.isVoiceOverRunning),
            wasHidden: wasHidden
        )
        isChromeHidden = isHidden
        // 記録するのは、利用者が切り替えたここだけ（画面の都合で戻す `SkyGazeChromeAutoReveal` では送らない。要件 14.1）
        send(SkyGazeAnalytics.cleanViewToggled(from: wasHidden, to: isHidden))
    }

    /// 解析イベントを送る（送る物が無ければ何もしない）
    private func send(_ event: SkyGazeAnalytics.Event?) {
        guard let event else { return }
        logEvent(event.name, event.parameters)
    }

    // MARK: - 縦のページ送り

    /// 縦のページ送り（投稿を出せるとき）
    private var pager: some View {
        // 保険（sky-gaze 6.1・指揮の決定）: いいね・お気に入りの変わる元（@Published）を、ここ（body の中）で 1 回読む。
        // 読んだ値は使わない。重ね表示がいいねの状態を読むのは下の content クロージャの中だけで、そのクロージャは
        // SwiftUI の body の外（SkyGazePager の updateUIViewController・ページを作るとき）で呼ばれる。
        // body の中で読んでおけば、「この画面の body はこの値に頼っている」ことがはっきりし、値が変わったときに body が回って
        // ページ送りの更新（refreshContents）が走り、出ているページのボタンが描き直される（ファイルの冒頭の説明）。
        let _ = (likeManager.likedPostIds, likeManager.likeCountOverrides, favoriteManager.favoritedPostIds)
        // 同じ理由で、空だけ表示か（6.2）もここで読む。ページの中で読むのは下の content クロージャの中だけのため
        let _ = isChromeHidden
        // 音のボタンの見た目を決める値（7.3）も、同じ理由でここで読む
        let _ = (sound.isSoundOn, sound.playerState)
        return SkyGazePager(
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

    /// 縦のページ送りの 1 ページ（中身に、VoiceOver の「次の空」「前の空」を付けた物。sky-gaze 6.6・要件 13.1）
    ///
    /// 行き先はこのページから数える（`SkyGazeVoiceOverPaging`）。移すのは VM の `pageDidSettle`（今のページを変える口は VM の pageDidSettle 1 つ。
    /// ページ送りの onSettle と同じ口）。ページ送りは「外から今のページが変わった」道で、アニメーションなしで移る（onSettle は呼ばれない）。
    /// 進んだ先で読む文は、行き先の中身・撮った人・見る人から `SkyGazeVoiceOverRule.announcement` で決める。
    private func pageView(for page: SkyGazePage) -> some View {
        let paging = SkyGazeVoiceOverPaging(
            page: page,
            pages: viewModel.pages,
            move: { [viewModel] destination in
                // 読み足しの Task は待たない（ページ送りの onSettle と同じ扱い）
                _ = viewModel.pageDidSettle(destination)
            },
            announcement: { [viewModel] destination in
                SkyGazeVoiceOverRule.announcement(
                    for: SkyGazeViewPageContent.make(
                        page: destination,
                        post: viewModel.post(for: destination),
                        adHeadline: viewModel.adCard(for: destination)?.assets.headline
                    ),
                    author: viewModel.author(for: destination),
                    viewerId: viewModel.viewerUserId
                )
            }
        )
        // 広告カードの「次の空へ」は、VoiceOver の「次の空」と同じ処理を呼ぶ（要件 15 の 26）
        return pageBody(for: page, onNext: { paging.performer(for: .next)?() })
            .modifier(paging)
    }

    /// 縦のページ送りの 1 ページの中身
    ///
    /// ページ送りは、並びから抜けたばかりのページでも描けるよう求める（`SkyGazePager.content` の説明）。
    /// 投稿が引けないページは、余白の色だけにする（固まらず、次へ払える）。
    /// `isCurrentPage` は呼ばれたときの VM の今のページで決める（ページ送りは、描き直しのたびにこの中身を作り直す）。
    @ViewBuilder
    private func pageBody(for page: SkyGazePage, onNext: @escaping () -> Void) -> some View {
        let content = SkyGazeViewPageContent.make(page: page, post: viewModel.post(for: page))
        switch content {
        case let .slide(post):
            // 重ね表示は 1 枚の中身の上に重ねる（縦のページと一緒に動き、中の横めくりとは一緒に動かない）
            ZStack {
                // 今のページでなくなったら、複数枚の横めくりが 1 枚目に戻る（5.3 の決まり。渡さないと組めない口）。
                // 空だけ表示（6.2）では、上下の幕とドットを消す。写真・余白の 1 回押しで切り替える
                SkyGazeSlideView(
                    post: post,
                    isCurrentPage: page == viewModel.currentPage,
                    showsScrims: !isChromeHidden,
                    showsPhotoDots: !isChromeHidden,
                    // タブバーの裏に潜ると、そこが切れて見えるため、写真もその上に収める。
                    // 空だけ表示でも同じ量なので、行き来で写真は動かない
                    photoBottomInset: bottomInset,
                    onTap: { toggleChrome() }
                )
                // 空だけ表示では重ね表示を消し、指も受けない（見えないボタンが押せないように。6.2）
                reactionOverlay(for: post, page: page)
                    // タブバーの分だけ、重ね表示を上げる（写真とは別の子なので、上の photoBottomInset と二重にはならない。要件 6.8）
                    .padding(.bottom, bottomInset)
                    .modifier(SkyGazeChromeFade(isHidden: isChromeHidden))
            }
        case .ad:
            // 余白・背景は押しても何も起きない。空だけ表示でも消さない（要件 15 の 24・31）
            ZStack {
                SkyGazeViewBackdrop()
                // 中身が引けない（手放されて消えた）ときは、余白の色だけにする
                if let card = viewModel.adCard(for: page) {
                    SkyGazeAdCardView(
                        card: card,
                        isCurrentPage: page == viewModel.currentPage,
                        bottomInset: bottomInset,
                        onNext: onNext
                    )
                }
            }
        case .blank:
            SkyGazeViewBackdrop()
        case .finished:
            ZStack {
                SkyGazeViewBackdrop()
                SkyGazeActionPanel(
                    message: Self.panelMessage(SkyGazeViewMessage.text(for: content), identifier: Self.finishedTextIdentifier),
                    buttonTitle: "新しい順番で見る",
                    buttonIdentifier: Self.newRoundButtonIdentifier
                ) {
                    // 新しい順番を作って最初から読む（古い順番の読み込みは VM が世代で捨てる）
                    Task { await viewModel.startNewRound() }
                }
                .padding(.bottom, bottomInset)
            }
        case .loadFailed:
            ZStack {
                SkyGazeViewBackdrop()
                // 文は足さない（要件 12.4 はボタンだけ。`SkyGazeViewMessage` も nil を返す）
                SkyGazeActionPanel(
                    message: Self.panelMessage(SkyGazeViewMessage.text(for: content), identifier: Self.loadMoreFailedTextIdentifier),
                    buttonTitle: "やり直す",
                    buttonIdentifier: Self.loadMoreRetryButtonIdentifier
                ) {
                    // 続きの読み込みだけをやり直す（読めている投稿と位置はそのまま）
                    Task { await viewModel.retryLoadMore() }
                }
                .padding(.bottom, bottomInset)
            }
        }
    }

    // MARK: - 重ね表示（6.1）

    /// 投稿のページの重ね表示（撮った人・札・いいね・コメント・お気に入り・曲名と音のボタン）
    ///
    /// いいね済みか・件数・お気に入り済みかは、ここ（ページの外の画面）で環境の物から読み、値で渡す。
    /// 何を出すか（撮った人を出すか・名前・札）は純関数 `SkyGazeOverlayContent.make` で決める。
    /// 名前は SwiftUI の `.overlay` 修飾子と取り違えないよう `reactionOverlay` にした。
    /// - Parameters:
    ///   - post: この 1 枚の投稿
    ///   - page: そのページ（撮った人を VM から引くのに使う）
    private func reactionOverlay(for post: Post, page: SkyGazePage) -> some View {
        SkyGazeOverlay(
            postID: post.id,
            content: SkyGazeOverlayContent.make(
                post: post,
                author: viewModel.author(for: page),
                viewerId: viewModel.viewerUserId
            ),
            isLiked: likeManager.isLiked(post.id),
            likeCount: likeManager.likeCount(for: post),
            commentCount: post.commentsCount,
            isFavorited: favoriteManager.isFavorited(post.id),
            onLike: {
                // ゲストは書き込まずに「ログインが必要です」の案内を出す（6.5・要件 10.3。LikeManager は呼ばない）
                if let notice = SkyGazeGuestNotice.make(for: .like, viewerUserId: viewModel.viewerUserId) {
                    guestNotice = notice
                    return
                }
                // 押した場所を「空を仰ぐ」と分かる形で記録する（design.md「計測」・要件 14.2）
                Task { await likeManager.toggleLike(post: post, source: Self.analyticsSource, method: .button) }
            },
            onComment: {
                // ゲストはシートを開かず、コメントも読まずに案内を出す（6.5・要件 10.3）
                if let notice = SkyGazeGuestNotice.make(for: .comment, viewerUserId: viewModel.viewerUserId) {
                    guestNotice = notice
                    return
                }
                // コメントのシートを開く（6.3）。ゲストには開かない決まりは SkyGazeCommentTarget.make にも残す（二重の門）
                commentTarget = SkyGazeCommentTarget.make(
                    postID: post.id,
                    postUserID: post.userId,
                    viewerUserId: viewModel.viewerUserId
                )
            },
            onFavorite: {
                // ゲストは書き込まずに案内を出す（いいねと同じ。FavoriteManager は呼ばない）
                if let notice = SkyGazeGuestNotice.make(for: .favorite, viewerUserId: viewModel.viewerUserId) {
                    guestNotice = notice
                    return
                }
                Task { await favoriteManager.toggleFavorite(post: post, source: Self.analyticsSource) }
            },
            onAuthor: {
                // 撮った人のプロフィールを全画面で開く（自分の投稿では重ね表示がこの口を呼ばない）
                profileUserId = post.userId
            },
            // 右上の「…」（6.4）。何を出すかは純関数、押した後どうなるかは SkyGazePostMenuState の 1 か所で決める
            menuItems: SkyGazePostMenuContent.items(postUserID: post.userId, viewerUserId: viewModel.viewerUserId),
            onMenuItem: { item in
                // ゲストの通報・ブロックは、理由の選択・確認へ進まずに案内を出す（6.5・要件 10.3）。「詳しく見る」はゲストも今までどおり開く
                if let action = SkyGazeGuestAction.make(menuItem: item),
                   let notice = SkyGazeGuestNotice.make(for: action, viewerUserId: viewModel.viewerUserId)
                {
                    guestNotice = notice
                    return
                }
                // 投稿は押したときのものを控える（ゲストの通報・ブロックを進めない決まりは selecting にも残す＝二重の門）
                postMenuState = postMenuState.selecting(item, post: post, viewerUserId: viewModel.viewerUserId)
            },
            // 曲名と音のボタン（7.3）。曲が引けた投稿だけに出す。ゲストも同じ（要件 10.2）
            sound: SkyGazeOverlaySound.make(trackId: post.musicTrackId, controller: sound),
            onSound: { [sound, viewModel] in
                // ボタンは曲が引けた投稿にしか出ないので、曲の ID は必ずある
                guard let trackId = post.musicTrackId else { return }
                sound.soundButtonTapped(
                    trackId: trackId,
                    isOwnPost: SkyGazeAnalytics.isOwnPost(post, viewerUserId: viewModel.viewerUserId)
                )
            }
        )
    }

    /// 「…」のメニューの後のダイアログと詳細画面の付け方（6.4）
    ///
    /// 送り手は本物の `PostDetailViewModel`（通報・ブロックの送り方と文言は詳細画面と同じ）。
    /// 詳細画面は今までの `PostDetailView`（ホーム・検索・タグと同じ方。ゲストも開ける）に、LikeManager・FavoriteManager を入れ直す。
    /// 閉じたら、その投稿を 1 回読み直す（自分の投稿の削除・再編集に追いつくため。design.md 127 行）。
    private var postMenuPresenter: SkyGazePostMenuPresenter<some View> {
        SkyGazePostMenuPresenter(
            state: $postMenuState,
            makeViewModel: { PostDetailViewModel() },
            makeDetail: { [likeManager, favoriteManager] post in
                PostDetailView(post: post)
                    .environmentObject(likeManager)
                    .environmentObject(favoriteManager)
            },
            onDetailClosed: { [viewModel] postID in
                // 読み直しの Task は待たない（無ければページを抜き、あれば差し替える）
                Task { await viewModel.refreshPost(id: postID) }
            },
            onDetailDismissed: {
                // 閉じる動きが終わった（プロフィールと同じ回数に足す。7.3）
                coverDismissCount += 1
            }
        )
    }

    /// 撮った人のプロフィール（HomeView の他ユーザープロフィールと同じ形）
    /// - Parameter userId: 撮った人の uid
    private func profileView(userId: String) -> some View {
        NavigationView {
            UserProfileView(
                targetUserId: userId,
                ownUserId: viewModel.viewerUserId,
                likeManager: likeManager,
                favoriteManager: favoriteManager
            )
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("閉じる") { profileUserId = nil }
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    /// 板に載せる文（文が無ければ nil）
    private static func panelMessage(_ text: String?, identifier: String) -> SkyGazeActionPanel.Message? {
        text.map { SkyGazeActionPanel.Message(text: $0, identifier: identifier) }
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
                .padding(.bottom, bottomInset)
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
                .padding(.bottom, bottomInset)
        }
    }

    /// 最初の読み込みの失敗（理由の文と「やり直す」。design.md の Error Handling の表・要件 12.3）
    ///
    /// ブロックの一覧の失敗もここに来る。失敗の種類では文を変えない（`userFriendlyMessage` は使わない。2026-12-23 利用者の決定）。
    private var failedView: some View {
        ZStack {
            SkyGazeViewBackdrop()
            SkyGazeActionPanel(
                message: Self.panelMessage(SkyGazeViewMessage.text(for: SkyGazeViewContent.failed), identifier: Self.failedTextIdentifier),
                buttonTitle: "やり直す",
                buttonIdentifier: Self.retryButtonIdentifier
            ) {
                // 同じ順番の続きから読み直す（まだ 1 枚も見せていないので、順番は作り直さない）
                Task { await viewModel.retry() }
            }
            .padding(.bottom, bottomInset)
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
    /// 最初の読み込みの失敗の理由の文（6.1）
    static let failedTextIdentifier = "SkyGazeView.failedText"
    /// 1 巡した後の「すべての空を見終わりました」（6.1）
    static let finishedTextIdentifier = "SkyGazeView.finishedText"
    /// 続きを読めないページの文（今は出さない。`SkyGazeViewMessage` が文を返すようになったときのための識別子）
    static let loadMoreFailedTextIdentifier = "SkyGazeView.loadMoreFailedText"

    // MARK: - 計測

    /// いいね・お気に入りの記録に付ける「どこで押したか」（design.md「計測」の source。要件 14.2）
    static let analyticsSource = "sky_gaze"
}

// MARK: - 文の決まり（純関数）

/// 画面の状態の板に載せる文 ⭐️（sky-gaze 6.1。文言は 2026-12-23 の利用者の決定どおり。一字も変えない）
///
/// 文が出る条件をここ 1 か所に集め、単体の試験（`SkyGazeViewMessageTests`）で固定する。
enum SkyGazeViewMessage {
    /// 1 巡した後の文（要件 5.4）
    static let finished = "すべての空を見終わりました"
    /// 最初の読み込みの失敗の文（要件 12.3。失敗の種類では変えない）
    static let firstLoadFailed = "空を読み込めませんでした。通信環境を確認して、もう一度お試しください。"

    /// 画面の全体の状態に出す文（最初の読み込みの失敗だけ。ほかは nil）
    /// - Parameter content: 画面の全体に出すもの
    /// - Returns: 文。出さないなら nil
    nonisolated static func text(for content: SkyGazeViewContent) -> String? {
        switch content {
        case .failed:
            firstLoadFailed
        case .loading, .empty, .pages:
            nil
        }
    }

    /// 縦のページ送りの 1 ページに出す文（1 巡したページだけ。続きを読めないページは要件 12.4 どおりボタンだけなので nil）
    /// - Parameter content: 1 ページに出すもの
    /// - Returns: 文。出さないなら nil
    nonisolated static func text(for content: SkyGazeViewPageContent) -> String? {
        switch content {
        case .finished:
            finished
        case .slide, .ad, .blank, .loadFailed:
            nil
        }
    }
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
    /// 広告カード（見出しは、進んだ先の読み上げに使う）
    case ad(headline: String?)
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
    ///   - adHeadline: 広告カードのページの、広告の見出し（読み上げの文を作るときだけ渡す）
    /// - Returns: 出すもの
    nonisolated static func make(page: SkyGazePage, post: Post?, adHeadline: String? = nil) -> SkyGazeViewPageContent {
        switch page {
        case .post:
            guard let post else { return .blank }
            return .slide(post)
        case .ad:
            return .ad(headline: adHeadline)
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
    /// 画面に出ているか（`onAppear` から `onDisappear` までの間）。
    /// 変わっても描き直す物が無いので、画面の @State でなくここに置く
    var isOnScreen = false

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
