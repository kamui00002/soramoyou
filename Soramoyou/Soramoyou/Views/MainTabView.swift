//
//  MainTabView.swift
//  Soramoyou
//
//  Created on 2025-12-06.
//

import SwiftUI
import UIKit

struct MainTabView: View {
    @State private var selectedTab: Tab = .home
    @Namespace private var tabAnimation
    /// 投稿タブへ移ったあとに開くもの（空カメラ・写真の選択）⭐️
    /// ホームの「最初の1枚」カードのボタンで入れ、PostView が表示されたときに 1 回だけ取り出して下ろす
    @State private var pendingPostEntry: PostEntryAction?

    // What's New（新機能紹介）の表示制御
    @AppStorage(WhatsNewContent.onboardingCompletedKey) private var hasCompletedOnboarding = false
    @AppStorage(WhatsNewContent.lastSeenKey) private var lastSeenWhatsNewVersion = ""
    /// いま出している紹介の種類（nil = 出していない）。全画面カバーは `item:` で駆動し、中身は引数で受け取る
    /// （`isPresented:` と別の @State で種類を持つと、カバーの中身が古い種類のまま評価され、
    ///   そらともの紹介を出したつもりで全員向けのページが出ることがある。2026-10-06 にシミュレータで実測）
    /// ⚠️ 1.15.0 で種類は全員向けの 1 つになったが、実機で直した経緯があるので `item:` の形は変えない
    @State private var presentedWhatsNew: WhatsNewKind?
    /// 紹介を出しているか（`presentedWhatsNew` から導く）
    private var showWhatsNew: Bool { presentedWhatsNew != nil }
    /// 直前に出した紹介の種類。閉じた後の既読化で使う（onDismiss の時点で `presentedWhatsNew` は nil になっている）。
    /// 全画面カバーは 1 枚だけにして、中身を種類で切り替える
    /// （カバーを 2 枚にすると、同時に出そうとしたときに片方が表示に失敗する）
    @State private var whatsNewKind: WhatsNewKind = .general

    /// 紹介の種類（1.15.0 でそらともの先行公開の紹介をやめ、全員向けの 1 つになった・soratomo-public-launch 7.1）
    enum WhatsNewKind: Identifiable {
        /// 全員向けの What's New（`WhatsNewContent.currentID`）
        case general

        var id: Self { self }
    }

    // そらとも（友達グループで空を共有）⭐️ tasks 14.1
    /// そらともを使えるかの判定（SoramoyouApp が注入。ログイン時の評価は ContentView）
    @EnvironmentObject private var soratomoGate: SoratomoFeatureGate
    /// そらともへの遷移を決めるルーター（全画面のカバーの表示と、通知の保留の行き先を持つ）
    @ObservedObject private var soratomoRouter = SoratomoRouter.shared

    // 空を仰ぐ（空の写真を 1 枚ずつ全画面でめくるタブ）⭐️ sky-gaze 8.1
    /// 並び・今のページ・読み込みの状態。
    /// タブの中身は `switch selectedTab` で作り直されるので、画面でなくここが持つ（別のタブから戻っても続きから見るため。要件 5.5）
    @StateObject private var skyGazeViewModel = SkyGazeViewModel(ads: SkyGazeAdSupply.live())
    /// 音オン・オフと、いつ鳴らすかを決める部品（音オンをタブの行き来で保つため、ここが持つ。要件 9.9）
    @StateObject private var skyGazeSound = SkyGazeSoundController()
    /// 空だけ表示か（タブバーも一緒に消すため、ここが持つ。いつ消す・いつ戻すを決めるのは「空を仰ぐ」の画面の側）
    @State private var isSkyGazeChromeHidden = false
    /// この画面が重ねる全面の画面（そらとも・お知らせ）が閉じ終わった回数。
    /// 進めないと「空を仰ぐ」の側の「覆われている扱い」が下りず、閉じた後に次の空へ進んでも曲が鳴らない（要件 9.8・9.9）
    @State private var hostCoverDismissCount = 0
    /// 自作のタブバーの高さ（下の余白も含む）。「空を仰ぐ」の重ね表示を、タブバーに重ねないために測る（要件 6.8）
    @State private var tabBarHeight: CGFloat = 0
    /// 見ている人の uid を読むため（ContentView の分岐と同じ物。通信はしない）
    @EnvironmentObject private var authViewModel: AuthViewModel
    /// いいねの状態（「空を仰ぐ」で読み込んだ投稿の分も、全画面で共有する同じ物へ読み込む。要件 6.2）
    @EnvironmentObject private var likeManager: LikeManager
    /// お気に入り（🔖）の状態（likeManager と同じ理由）
    @EnvironmentObject private var favoriteManager: FavoriteManager

    /// 中央の投稿ボタンが、タブバーの上へ出る量（pt）。
    /// ずらす所（`postButton`）と、「空を仰ぐ」の下に空ける量の両方で使う（片方だけ変わって重なるのを防ぐため）
    private nonisolated static let postButtonLift: CGFloat = 10

    enum Tab: Int, CaseIterable {
        case home = 0
        case gallery = 1
        case post = 2
        case skyGaze = 3
        case profile = 4

        var title: String {
            switch self {
            case .home: "ホーム"
            case .post: "投稿"
            case .gallery: "ギャラリー"
            case .skyGaze: "空を仰ぐ"
            case .profile: "プロフィール"
            }
        }

        var icon: String {
            switch self {
            case .home: "house"
            case .post: "plus"
            case .gallery: "photo.on.rectangle.angled"
            case .skyGaze: "sun.haze"
            case .profile: "person"
            }
        }

        var selectedIcon: String {
            switch self {
            case .home: "house.fill"
            case .post: "plus"
            case .gallery: "photo.on.rectangle.angled.fill"
            case .skyGaze: "sun.haze.fill"
            case .profile: "person.fill"
            }
        }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            // メインコンテンツ
            Group {
                switch selectedTab {
                case .home:
                    // 「最初の1枚」カードのボタン → 開くものを預けてから投稿タブへ移す ⭐️
                    // （預けるのが先。タブの切り替えで PostView が作られた時点で取り出せるように）
                    HomeView(onStartFirstPost: { action in
                        pendingPostEntry = action
                        withAnimation(DesignTokens.Animation.bouncySpring) {
                            selectedTab = .post
                        }
                    })
                case .gallery:
                    GalleryView()
                case .post:
                    PostView(entryAction: $pendingPostEntry)
                case .skyGaze:
                    skyGazeTab
                case .profile:
                    ProfileView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // タブの中の広告を、タブバーと投稿ボタンのはみ出しより上に出すための空き（タブバーは浮いているので、広告が裏に潜るため）。
            // そらともの全面の画面にはタブバーが無いので、下の fullScreenCover より内側に付けて、そちらへは流さない
            .environment(\.floatingTabBarInset, Self.skyGazeBottomInset(tabBarHeight: tabBarHeight))
            // そらともの根の画面を全画面で出す口 ⭐️ tasks 14.1
            // ⚠️ What's New の fullScreenCover（外側の ZStack に付いている）とは別の階層（タブの中身の Group）に付ける。
            //    同じビューに 2 つ付けると片方しか出ないため。What's New の表示中は canPresent を false にして待つ
            .fullScreenCover(isPresented: $soratomoRouter.isPresented, onDismiss: {
                // 閉じる動きが終わった（「空を仰ぐ」の曲が、覆われている扱いをここまで保つ。sky-gaze 8.1）
                hostCoverDismissCount += 1
            }) {
                SoratomoRootView(router: .shared, dependencies: .live)
            }

            // カスタムフローティングタブバー
            floatingTabBar
                .background(tabBarHeightReader)
                // 「空を仰ぐ」で空だけ表示のときは、タブバーも消す（要件 7.1・7.2）⭐️ sky-gaze 8.1
                // 重ね表示と同じ部品を使い、消え方をそろえる（濃さだけを変え、指を受けず、読み上げからも外す。位置は動かさない）
                .modifier(SkyGazeChromeFade(isHidden: Self.isTabBarHidden(
                    selectedTab: selectedTab,
                    isSkyGazeChromeHidden: isSkyGazeChromeHidden
                )))
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .task {
            // 画面計測: 起動直後に表示されているタブを1回だけ記録する（切替は下の onChange が拾う）。
            // ⭐️ `selectedTab` を単一の真実源にすることで、各画面側の `.onAppear`
            //    （SwiftUI の仕様で複数回発火しうる）に依存せず「切替1回＝イベント1回」を保証できる。
            //    このタブバーは TabView ではなく `switch selectedTab` で View を出し分けており、
            //    切替のたびに各画面が作り直される＝onAppear 方式だと重複計上の温床になる。
            LoggingService.shared.logScreen(selectedTab.title)
            await maybeShowWhatsNew()
        }
        .onChange(of: selectedTab) { newTab in
            // タブ切替。画面名は Tab.title の日本語をそのまま使う（PostHog 上の表示名）。
            LoggingService.shared.logScreen(newTab.title)
        }
        // iPad では .sheet が中央フォームカードになり全画面グラデが崩れるため、
        // 全プラットフォームで全画面になる .fullScreenCover を使う（オンボ用途にも適切）。
        .fullScreenCover(item: $presentedWhatsNew, onDismiss: handleWhatsNewDismiss) { kind in
            switch kind {
            case .general:
                WhatsNewView(onClose: { presentedWhatsNew = nil })
            }
        }
        // そらともの通知の保留の行き先を、表示できる状況になったら開く ⭐️ tasks 14.1
        // （タブの画面の表示時・判定が決まった時・通知のタップが届いた時。
        //   What's New を閉じた時は handleWhatsNewDismiss から呼ぶ）
        .onAppear {
            resolveSoratomoPending()
        }
        .onChange(of: soratomoGate.state) { _ in
            resolveSoratomoPending()
        }
        .onChange(of: soratomoRouter.pending) { _ in
            resolveSoratomoPending()
        }
    }

    // MARK: - What's New（新機能紹介）

    /// アップデートした既存ユーザーにのみ、新機能紹介を1回だけ表示する。
    /// ATT/AdMob 等のシステムダイアログと衝突しないよう少し待ってから出す。
    /// 猶予の後に What's New を出してよいか ⭐️ tasks 14.1（レビューで足した）
    ///
    /// そらとも（友達グループで空を共有）の全画面が先に出ているときは出さない。出そうとすると、子のカバーの表示中に
    /// 親から 2 枚目を出すことになり、表示に失敗して `showWhatsNew` が true のまま残りうる。残ると、この起動の間は
    /// そらともの通知の保留が解決されなくなる（canPresent がずっと false）。出さなかった場合は既読にならないので、
    /// 次回の起動で出る（design.md の Risks に書いた挙動と同じ）。
    static func canShowWhatsNewAfterDelay(lastSeenID: String, currentID: String, isSoratomoPresented: Bool) -> Bool {
        lastSeenID != currentID && !isSoratomoPresented
    }

    private func maybeShowWhatsNew() async {
        guard WhatsNewGate.shouldPresent(
            currentID: WhatsNewContent.currentID,
            lastSeenID: lastSeenWhatsNewVersion,
            hasCompletedOnboarding: hasCompletedOnboarding
        ) else { return }

        // 起動直後は ATT/AdMob ダイアログが先に出るため、その猶予を与える
        try? await Task.sleep(nanoseconds: 1_500_000_000)

        // 猶予中に既読化された場合・そらともの全画面が先に出ている場合・すでに何かを出している場合は出さない
        guard !showWhatsNew, Self.canShowWhatsNewAfterDelay(
            lastSeenID: lastSeenWhatsNewVersion,
            currentID: WhatsNewContent.currentID,
            isSoratomoPresented: soratomoRouter.isPresented
        ) else { return }

        whatsNewKind = .general
        presentedWhatsNew = .general
        LoggingService.shared.logEvent(
            "whats_new_shown",
            parameters: ["version": WhatsNewContent.currentID]
        )
    }

    /// シートが閉じられたら（×・スワイプ・「さっそく使う」いずれでも）既読化する。
    /// 既読化を1箇所に集約し、どの閉じ方でも「1回だけ」を保証する。
    private func handleWhatsNewDismiss() {
        let version: String
        switch whatsNewKind {
        case .general:
            version = WhatsNewContent.currentID
            lastSeenWhatsNewVersion = version
        }
        LoggingService.shared.logEvent(
            "whats_new_dismissed",
            parameters: ["version": version]
        )
        // 閉じる動きが終わった（そらともの全面の画面と同じ回数に足す。sky-gaze 8.1）
        hostCoverDismissCount += 1
        // What's New の表示中に待たせていた、そらともの通知の行き先をもう一度試す ⭐️ tasks 14.1
        // （onDismiss は閉じるアニメーションの後に呼ばれるので、ここなら次の全画面を出せる）
        resolveSoratomoPending()
    }

    // MARK: - そらとも ⭐️ tasks 14.1

    /// そらともの通知の保留の行き先を、いまの状況で開くか・破棄するか・待つかをルーターに決めさせる
    ///
    /// この画面はログイン済みのときだけ出る（ContentView の分岐）ので、ログイン状態は `.signedIn` で渡す。
    /// 未ログインの保留の破棄は ContentView が行う。
    /// - 判定前（unknown）: ルーターが保留のまま待つ（判定が決まると onChange でもう一度呼ばれる）
    /// - 使えない（匿名）: ルーターが破棄して `flag_off` を記録する（そらともの画面は出さない）
    /// - 使える（登録済み）: What's New の表示中は `canPresent = false` で待ち、閉じたら開く
    ///
    /// ⚠️ design.md の Risks のとおり、待ち合わせは What's New だけ。タブの中のほかのシートの表示中や、
    ///    What's New の 1.5 秒の待ちの間にそらともが先に出た場合の挙動は、実機で確かめる。
    private func resolveSoratomoPending() {
        soratomoRouter.resolvePending(
            session: .signedIn,
            gate: soratomoGate.state,
            canPresent: !showWhatsNew
        )
    }

    // MARK: - 空を仰ぐ ⭐️ sky-gaze 8.1

    /// この画面が重ねている全面の画面の状態を、「空を仰ぐ」へ渡す形にする（副作用なし。単体の試験で固定する）
    ///
    /// 全面で重ねても「空を仰ぐ」の `onDisappear` は呼ばれないので、ここから伝えないと、覆われても曲が鳴り続ける（要件 9.8）。
    /// - Parameters:
    ///   - isSoratomoPresented: そらともの全面の画面を出しているか
    ///   - isWhatsNewPresented: お知らせ（What's New）の全面の画面を出しているか
    ///   - dismissCount: どちらかが閉じ終わった回数（数えたままを渡す）
    /// - Returns: どちらかが出ていれば「覆われている」。回数はそのまま
    nonisolated static func skyGazeHostCover(
        isSoratomoPresented: Bool,
        isWhatsNewPresented: Bool,
        dismissCount: Int
    ) -> SkyGazeHostCover {
        SkyGazeHostCover(
            isCovered: isSoratomoPresented || isWhatsNewPresented,
            dismissCount: dismissCount
        )
    }

    /// タブバーを隠すか（副作用なし。単体の試験で固定する）
    ///
    /// 空だけ表示かだけでなくタブも見るのは、ほかのタブでタブバーが消えたまま動けなくなるのを防ぐため。
    /// - Parameters:
    ///   - selectedTab: 選んでいるタブ
    ///   - isSkyGazeChromeHidden: 「空を仰ぐ」が空だけ表示か
    /// - Returns: 「空を仰ぐ」のタブで空だけ表示のときだけ true
    nonisolated static func isTabBarHidden(selectedTab: Tab, isSkyGazeChromeHidden: Bool) -> Bool {
        selectedTab == .skyGaze && isSkyGazeChromeHidden
    }

    /// 「空を仰ぐ」の画面の下に空ける量（副作用なし。単体の試験で固定する）。ほかのタブの広告の下に空ける量にも、同じ物を使う
    ///
    /// 投稿ボタンは `.offset` で上へずらしているので、はみ出す分は、測ったタブバーの高さに入らない。その分を足す。
    /// - Parameter tabBarHeight: 測ったタブバーの高さ（下の余白も含む）
    /// - Returns: 空ける量（pt）
    nonisolated static func skyGazeBottomInset(tabBarHeight: CGFloat) -> CGFloat {
        tabBarHeight + postButtonLift
    }

    /// 「空を仰ぐ」のタブの中身（画面に、下の空きと、最初の読み込みを付けた物）
    private var skyGazeTab: some View {
        SkyGazeView(
            viewModel: skyGazeViewModel,
            sound: skyGazeSound,
            isChromeHidden: $isSkyGazeChromeHidden,
            hostCover: Self.skyGazeHostCover(
                isSoratomoPresented: soratomoRouter.isPresented,
                isWhatsNewPresented: showWhatsNew,
                dismissCount: hostCoverDismissCount
            ),
            // 重ね表示をタブバーに重ねないための空き（要件 6.8）。
            // 外から safeAreaInset を付けても、UIKit のページ送りに載るページの中までは届かなかったので、値で渡す。
            // 空だけ表示でタブバーが消えても、量は変えない（戻るときに重ね表示の位置が動かないように）
            bottomInset: Self.skyGazeBottomInset(tabBarHeight: tabBarHeight)
        )
        .task {
            // 最初に開いたときだけ読む（2 回目からは VM が何もしないので、戻っても同じ並び・同じ位置のまま。要件 5.5）。
            // 別のタブへ移ってこの task が取り消されても、読み込みは VM の中の Task で最後まで走る
            await skyGazeViewModel.loadIfNeeded(
                viewerId: authViewModel.currentUser?.id,
                checkReactions: { [likeManager, favoriteManager] posts in
                    await likeManager.checkLikeStatus(for: posts)
                    await favoriteManager.checkFavoriteStatus(for: posts)
                }
            )
        }
    }

    /// タブバーの高さを測る部品（タブバーの背景に敷く。見た目には何も足さない）
    ///
    /// PreferenceKey で親へ渡さず、その場で書き込む。背景の中に置いた preference が親へ届かなかった実測が
    /// このリポジトリにあるため（`HorizontalScrollEdgeFade.swift` の冒頭）。
    private var tabBarHeightReader: some View {
        GeometryReader { proxy in
            Color.clear
                .onAppear {
                    tabBarHeight = proxy.size.height
                }
                .onChange(of: proxy.size.height) { newHeight in
                    tabBarHeight = newHeight
                }
        }
    }

    // MARK: - Floating Tab Bar ☀️

    private var floatingTabBar: some View {
        HStack(spacing: 0) {
            ForEach(Tab.allCases, id: \.rawValue) { tab in
                if tab == .post {
                    // 中央の投稿ボタン（特別デザイン）
                    postButton
                } else {
                    // 通常のタブボタン
                    tabButton(for: tab)
                }
            }
        }
        .padding(.horizontal, DesignTokens.Spacing.sm)
        .padding(.vertical, DesignTokens.Spacing.sm)
        .background(
            ZStack {
                // ブラー背景
                RoundedRectangle(cornerRadius: DesignTokens.Radius.xxl)
                    .fill(.ultraThinMaterial)

                // グラデーションボーダー
                RoundedRectangle(cornerRadius: DesignTokens.Radius.xxl)
                    .stroke(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.4),
                                Color.white.opacity(0.1),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            }
        )
        .shadow(DesignTokens.Shadow.floating)
        .padding(.horizontal, DesignTokens.Spacing.lg)
        .padding(.bottom, DesignTokens.Spacing.sm)
    }

    // MARK: - Tab Button

    private func tabButton(for tab: Tab) -> some View {
        Button(action: {
            withAnimation(DesignTokens.Animation.smoothSpring) {
                selectedTab = tab
            }
            // ハプティックフィードバック
            let impact = UIImpactFeedbackGenerator(style: .light)
            impact.impactOccurred()
        }) {
            VStack(spacing: 4) {
                ZStack {
                    // 選択時の背景
                    if selectedTab == tab {
                        Circle()
                            .fill(DesignTokens.Colors.selectionAccent.opacity(0.15))
                            .frame(width: 44, height: 44)
                            .matchedGeometryEffect(id: "tabBackground", in: tabAnimation)
                    }

                    Image(systemName: selectedTab == tab ? tab.selectedIcon : tab.icon)
                        .font(.system(size: 20, weight: selectedTab == tab ? .semibold : .regular))
                        .foregroundColor(
                            selectedTab == tab
                                ? DesignTokens.Colors.selectionAccent
                                : DesignTokens.Colors.textTertiary
                        )
                        .frame(width: 44, height: 44)
                }

                Text(tab.title)
                    .font(.system(size: DesignTokens.Typography.tabLabelSize, weight: .medium, design: .rounded))
                    .foregroundColor(
                        selectedTab == tab
                            ? DesignTokens.Colors.selectionAccent
                            : DesignTokens.Colors.textTertiary
                    )
                    // 幅 375pt の画面では「プロフィール」が 2 行に折り返したので、1 行に収まるまで少し縮める（全タブ共通）
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            // 押せる範囲をボタン全体に広げる。
            // `.plain` のボタンは描いてある所しか指を受けず、絵と文字の間を押しても反応しなかった
            // （「空を仰ぐ」はボタンの真ん中がちょうどそこに当たる）。
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Post Button (Center)

    private var postButton: some View {
        Button(action: {
            withAnimation(DesignTokens.Animation.bouncySpring) {
                selectedTab = .post
            }
            // ハプティックフィードバック
            let impact = UIImpactFeedbackGenerator(style: .medium)
            impact.impactOccurred()
        }) {
            ZStack {
                // グロー効果
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                DesignTokens.Colors.accentGradient[0].opacity(0.4),
                                Color.clear,
                            ],
                            center: .center,
                            startRadius: 15,
                            endRadius: 35
                        )
                    )
                    .frame(width: 70, height: 70)
                    .blur(radius: 10)

                // メインボタン
                Circle()
                    .fill(
                        LinearGradient(
                            colors: DesignTokens.Colors.accentGradient,
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 52, height: 52)
                    .overlay(
                        Circle()
                            .stroke(Color.white.opacity(0.3), lineWidth: 1)
                    )
                    .shadow(DesignTokens.Shadow.button)

                Image(systemName: "plus")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundColor(.white)
            }
            .scaleEffect(selectedTab == .post ? 1.1 : 1.0)
        }
        .buttonStyle(.plain)
        .offset(y: -Self.postButtonLift)
    }
}

struct MainTabView_Previews: PreviewProvider {
    static var previews: some View {
        MainTabView()
            .environmentObject(AuthViewModel())
            // 「空を仰ぐ」のタブと、その中の画面が読む ⭐️ sky-gaze 8.1
            .environmentObject(LikeManager())
            .environmentObject(FavoriteManager())
            // そらともの判定（Preview では常に未ログイン扱いの窓口。入口もカバーも出ない）⭐️
            .environmentObject(SoratomoFeatureGate(provider: SoratomoEntryMainTabPreviewProvider()))
    }
}

/// Preview 用のアカウントの窓口（ログインしていない扱い。FirebaseAuth を呼ばない）⭐️
@MainActor
private struct SoratomoEntryMainTabPreviewProvider: SoratomoAccountProviding {
    func currentAccountKind() -> SoratomoAccountKind? { nil }
}
