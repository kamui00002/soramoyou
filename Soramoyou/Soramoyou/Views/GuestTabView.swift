//
//  GuestTabView.swift
//  Soramoyou
//
//  Created on 2025-12-06.
//

import SwiftUI

struct GuestTabView: View {
    @EnvironmentObject var authViewModel: AuthViewModel
    @State private var selectedTab: Tab = .home

    // 空を仰ぐ（空の写真を 1 枚ずつ全画面でめくるタブ）⭐️ sky-gaze 8.3
    /// 並び・今のページ・読み込みの状態（作っただけでは通信しない）。
    /// 別のタブから戻っても続きから見られるよう、画面でなくここが持つ（MainTabView と同じ。要件 5.5）
    @StateObject private var skyGazeViewModel = SkyGazeViewModel(ads: SkyGazeAdSupply.live())
    /// 音オン・オフと、いつ鳴らすかを決める部品（音オンをタブの行き来で保つため、ここが持つ。要件 9.9・10.2）
    @StateObject private var skyGazeSound = SkyGazeSoundController()
    /// 空だけ表示か（タブバーも一緒に消すため、ここが持つ。いつ消す・いつ戻すを決めるのは「空を仰ぐ」の画面の側）
    @State private var isSkyGazeChromeHidden = false
    /// 測った下の安全領域の覚え（空だけ表示でタブバーが消えても、写真を動かさないため）
    @State private var tabBarInsetMemory = TabBarInsetMemory()

    /// ゲストのタブ（並び順は、書いた順＝`allCases` の順。画面もこの順に並べる）⭐️ 要件 10.1
    enum Tab: CaseIterable {
        case home
        case skyGaze
        case search
        case login

        /// タブに出す名前
        var title: String {
            switch self {
            case .home: "ホーム"
            case .skyGaze: "空を仰ぐ"
            case .search: "検索"
            case .login: "ログイン"
            }
        }

        /// タブに出す絵（SF Symbols の名前）
        var icon: String {
            switch self {
            case .home: "house.fill"
            // ログイン後のタブと同じ絵にする（名前を 2 か所に書くと、片方だけ変わるおそれがあるため）
            case .skyGaze: MainTabView.Tab.skyGaze.icon
            case .search: "magnifyingglass"
            case .login: "person.crop.circle.badge.plus"
            }
        }

        /// ゲストタブの画面名（PostHog 上の表示名）☁️
        ///
        /// ⭐️ ログイン後の「ホーム」「検索」とは**あえて別名**にしている。
        ///    同名にするとログイン済みユーザーの画面数にゲストの閲覧が混ざり、
        ///    「ログイン済みだけの数」を後から取り出せなくなる（情報が失われる）。
        ///    別名にしておけば、合算も分離もダッシュボード側で選べる。
        var screenName: String {
            switch self {
            case .home: "ゲスト: ホーム"
            case .skyGaze: "ゲスト: 空を仰ぐ"
            case .search: "ゲスト: 検索"
            case .login: "ゲスト: ログイン促進"
            }
        }
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            // 順番を決めるのは `Tab` の 1 か所だけにするため、ここでは並べ直さない
            ForEach(Tab.allCases, id: \.self) { tab in
                content(for: tab)
                    .tabItem {
                        Image(systemName: tab.icon)
                        Text(tab.title)
                    }
                    .tag(tab)
            }
        }
        .tint(Color(red: 0.39, green: 0.58, blue: 0.93))
        .task {
            // 画面計測: 起動直後に表示されているタブを1回だけ記録する（切替は下の onChange が拾う）。
            // ⭐️ MainTabView と同じく `selectedTab` を単一の真実源にする。各画面側の `.onAppear`
            //    （SwiftUI の仕様で複数回発火しうる）に置く方式より重複計上に強い。
            //    GuestTabView と MainTabView は ContentView の排他分岐なので二重計上はしない。
            LoggingService.shared.logScreen(selectedTab.screenName)
        }
        .onChange(of: selectedTab) { newTab in
            // タブ切替。1引数クロージャ形式は本コードベース既存の書き方に合わせている
            // （deployment target は iOS 16.0 のため 2引数形式は使えない）。
            LoggingService.shared.logScreen(newTab.screenName)
        }
    }

    // MARK: - タブの中身

    /// タブの中身
    /// - Parameter tab: どのタブか
    @ViewBuilder
    private func content(for tab: Tab) -> some View {
        switch tab {
        case .home:
            // ホーム（空の写真一覧を閲覧可能）
            HomeView()
        case .skyGaze:
            skyGazeTab
        case .search:
            // 検索（タブの中身なので閉じる先が無い。`onClose` を渡さず、「閉じる」を出さない）
            SearchView()
        case .login:
            // ログイン促進タブ（投稿・プロフィールの代わり）
            GuestPromptView()
        }
    }

    // MARK: - 空を仰ぐ ⭐️ sky-gaze 8.3

    /// タブバーを隠すか（副作用なし。単体の試験で固定する）
    ///
    /// 空だけ表示かだけでなくタブも見るのは、ほかのタブでタブバーが消えたまま動けなくなるのを防ぐため（MainTabView と同じ考え）。
    /// - Parameters:
    ///   - selectedTab: 選んでいるタブ
    ///   - isSkyGazeChromeHidden: 「空を仰ぐ」が空だけ表示か
    /// - Returns: 「空を仰ぐ」のタブで空だけ表示のときだけ true
    nonisolated static func isTabBarHidden(selectedTab: Tab, isSkyGazeChromeHidden: Bool) -> Bool {
        selectedTab == .skyGaze && isSkyGazeChromeHidden
    }

    /// 下の安全領域を 1 回測った値 ⭐️
    ///
    /// 大きさと「タブバーが出ているか」も 1 つの値にまとめる。別々に見張ると、同時に変わったときに、どちらが先に届くかで結果が変わるため
    struct TabBarInsetReading: Equatable {
        /// 安全領域の外まで含めた、画面全体の大きさ（タブバーの出し入れでは変わらず、向きが変わると変わる）
        let containerSize: CGSize
        /// 下の安全領域（pt。標準のタブバーが出ていれば、その分も入る）
        let bottomInset: CGFloat
        /// 「空を仰ぐ」のタブが選ばれていて、空だけ表示でないか
        let isTabBarShown: Bool
    }

    /// タブバーが出ている間の下の安全領域を覚え、消えて減った分を出す ⭐️（副作用なし。単体の試験で固定する）
    ///
    /// 標準のタブバーは消えると下の安全領域が減り、写真の枠が下へ伸びて、写真が動いてしまう。減った分だけ下を空けて、位置を保つ。
    /// 戻すときも、安全領域が元の値に戻り切るまでは、足りない分を空け続ける。
    struct TabBarInsetMemory: Equatable {
        /// 最後に測った値（まだ測っていなければ nil）
        private(set) var latest: TabBarInsetReading?
        /// タブバーが出ている間の値（まだ測っていなければ nil）
        private(set) var shown: TabBarInsetReading?
        /// 一度消えた（別のタブへ移った）後、覚えた値までまだ戻っていないか
        private(set) var isWaitingForReturn = false

        /// 測った値を受け取った後の覚え
        ///
        /// 覚えるのは、タブバーが出ている間の値だけ。戻す動きの途中は、出ている扱いなのに値がまだ小さいので、
        /// 覚えた値に届くまでは覚え直さない（途中でもう一度消されたとき、足りない量になるため）。
        /// 大きさが変わっていたら、前の向きの値は当てにならないので、すぐ覚え直す。
        /// - Parameter reading: 測った値
        /// - Returns: 新しい覚え
        func updated(with reading: TabBarInsetReading) -> TabBarInsetMemory {
            var next = self
            next.latest = reading
            guard reading.isTabBarShown else {
                next.isWaitingForReturn = true
                return next
            }
            if isWaitingForReturn, let shown, Self.isSameSize(shown, reading), reading.bottomInset < shown.bottomInset {
                return next
            }
            next.shown = reading
            next.isWaitingForReturn = false
            return next
        }

        /// 写真と重ね表示の下に足す量（覚えた値に、今の値が足りない分。まだ測れていない・大きさが変わった・減っていないなら 0）
        ///
        /// タブバーを隠しているかは見ない。戻すために押した瞬間に 0 にすると、安全領域が戻るまでの 1 コマだけ、写真が下に飛ぶため。
        /// 戻り切れば、今の値と覚えた値が同じになり、自然に 0 になる。
        var compensation: CGFloat {
            guard let latest, let shown, Self.isSameSize(latest, shown) else { return 0 }
            return max(0, shown.bottomInset - latest.bottomInset)
        }

        /// 画面全体の大きさが同じか（足し算の小数の誤差で「変わった」と取り違えないよう、1pt 未満の差は同じとみなす）
        private static func isSameSize(_ lhs: TabBarInsetReading, _ rhs: TabBarInsetReading) -> Bool {
            abs(lhs.containerSize.width - rhs.containerSize.width) < 1
                && abs(lhs.containerSize.height - rhs.containerSize.height) < 1
        }
    }

    /// 下の安全領域を測る部品（「空を仰ぐ」の画面の背景に敷く。見た目には何も足さない）
    ///
    /// PreferenceKey で親へ渡さず、その場で書き込む（理由は `MainTabView` の `tabBarHeightReader` と同じ）。
    private var tabBarInsetReader: some View {
        GeometryReader { proxy in
            let insets = proxy.safeAreaInsets
            let reading = TabBarInsetReading(
                containerSize: CGSize(
                    width: proxy.size.width + insets.leading + insets.trailing,
                    height: proxy.size.height + insets.top + insets.bottom
                ),
                bottomInset: insets.bottom,
                isTabBarShown: selectedTab == .skyGaze && !isSkyGazeChromeHidden
            )
            Color.clear
                .onAppear {
                    rememberTabBarInset(reading)
                }
                .onChange(of: reading) { newReading in
                    rememberTabBarInset(newReading)
                }
        }
        // キーボードの分を、タブバーの高さと取り違えないため
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }

    /// 測った値を覚える（変わるときだけ書く。同じ値を書いて描き直しを繰り返さないため）
    private func rememberTabBarInset(_ reading: TabBarInsetReading) {
        let next = tabBarInsetMemory.updated(with: reading)
        if next != tabBarInsetMemory {
            tabBarInsetMemory = next
        }
    }

    /// 「空を仰ぐ」のタブの中身（画面に、タブバーの出し入れと、最初の読み込みを付けた物）
    private var skyGazeTab: some View {
        SkyGazeView(
            viewModel: skyGazeViewModel,
            sound: skyGazeSound,
            isChromeHidden: $isSkyGazeChromeHidden,
            // ゲストのタブは、全面の画面（そらとも・お知らせ）を重ねない
            hostCover: .none,
            // 標準のタブバーは、自分の分だけ安全領域を狭める。出切っている間もここで空けると二重に空くので 0 になる。
            // 空だけ表示で消えてから、戻って安全領域が元の値になるまでは、足りない分だけ空けて、行き来で写真を動かさない
            bottomInset: tabBarInsetMemory.compensation
        )
        .background(tabBarInsetReader)
        // 空だけ表示では、標準のタブバーも消す（要件 7.1・7.2）。標準のタブバーの出し入れは、TabView の中身の側に付ける
        .toolbar(
            Self.isTabBarHidden(selectedTab: selectedTab, isSkyGazeChromeHidden: isSkyGazeChromeHidden) ? .hidden : .visible,
            for: .tabBar
        )
        .task(id: selectedTab) {
            // 標準の TabView は、選んでいないタブの中身も持ち続ける。中身がいつ作られるかに頼らず、
            // このタブが選ばれているときだけ読み始める（ホームを見ているだけのゲストに通信させない）
            guard selectedTab == .skyGaze else { return }
            // 2 回目からは VM が何もしないので、戻っても同じ並び・同じ位置のまま（要件 5.5）。
            // いいね・お気に入りの状態を読む処理は渡さない（ゲストには自分の状態が無く、読む物が無いため）
            await skyGazeViewModel.loadIfNeeded(viewerId: nil)
        }
    }
}

/// ゲストユーザーにログインを促すビュー
struct GuestPromptView: View {
    @EnvironmentObject var authViewModel: AuthViewModel
    @State private var showLogin = false
    @State private var showSignUp = false

    var body: some View {
        NavigationView {
            ZStack {
                // 背景グラデーション
                LinearGradient(
                    colors: [
                        Color(red: 0.68, green: 0.85, blue: 0.90),
                        Color(red: 0.53, green: 0.81, blue: 0.98),
                        Color(red: 0.39, green: 0.58, blue: 0.93),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()

                VStack(spacing: 32) {
                    // アイコン
                    ZStack {
                        Circle()
                            .fill(Color.white.opacity(0.2))
                            .frame(width: 120, height: 120)

                        Image(systemName: "person.crop.circle.badge.plus")
                            .font(.system(size: 60))
                            .foregroundColor(.white)
                    }

                    // テキスト
                    VStack(spacing: 12) {
                        Text("アカウントを作成しよう")
                            .font(.title2)
                            .fontWeight(.bold)
                            .foregroundColor(.white)

                        Text("ログインすると空の写真を投稿したり、\nお気に入りを保存できます")
                            .font(.subheadline)
                            .foregroundColor(.white.opacity(0.9))
                            .multilineTextAlignment(.center)
                    }

                    // ボタン
                    VStack(spacing: 16) {
                        // 新規登録ボタン
                        Button(action: {
                            showSignUp = true
                        }) {
                            HStack(spacing: 10) {
                                Image(systemName: "person.badge.plus.fill")
                                Text("新規登録")
                                    .fontWeight(.semibold)
                            }
                            .foregroundColor(Color(red: 0.39, green: 0.58, blue: 0.93))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(
                                Capsule()
                                    .fill(Color.white)
                            )
                        }

                        // ログインボタン
                        Button(action: {
                            showLogin = true
                        }) {
                            HStack(spacing: 10) {
                                Image(systemName: "arrow.right.circle.fill")
                                Text("ログイン")
                                    .fontWeight(.semibold)
                            }
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(
                                Capsule()
                                    .stroke(Color.white, lineWidth: 2)
                            )
                        }

                        // ゲストモード終了
                        Button(action: {
                            authViewModel.isGuest = false
                        }) {
                            Text("ウェルカム画面に戻る")
                                .font(.subheadline)
                                .foregroundColor(.white.opacity(0.8))
                                .padding(.top, 8)
                        }
                    }
                    .padding(.horizontal, 32)
                }
            }
            .navigationBarHidden(true)
        }
        .navigationViewStyle(.stack)
        .sheet(isPresented: $showLogin) {
            LoginView()
        }
        .sheet(isPresented: $showSignUp) {
            SignUpView()
        }
    }
}

struct GuestTabView_Previews: PreviewProvider {
    static var previews: some View {
        GuestTabView()
            .environmentObject(AuthViewModel())
            // 「空を仰ぐ」のタブが読む ⭐️ sky-gaze 8.3
            .environmentObject(LikeManager())
            .environmentObject(FavoriteManager())
            // ホームのツールバーの「そらとも」の入口が判定を読む（Preview では常に未ログイン扱いで、入口は出ない）⭐️
            .environmentObject(SoratomoFeatureGate(provider: SoratomoEntryGuestPreviewProvider()))
    }
}

/// Preview 用のアカウントの窓口（ログインしていない扱い。FirebaseAuth を呼ばない）⭐️
@MainActor
private struct SoratomoEntryGuestPreviewProvider: SoratomoAccountProviding {
    func currentAccountKind() -> SoratomoAccountKind? { nil }
}
