//
//  OnboardingView.swift ☀️
//  Soramoyou
//
//  初回起動時に表示されるオンボーディング画面
//  アプリの主要機能を紹介し、ユーザーに使い方を説明する
//

import SwiftUI

/// オンボーディング画面
/// 初回起動時にアプリの機能を紹介する
struct OnboardingView: View {
    @Binding var hasCompletedOnboarding: Bool
    @State private var currentPage = 0
    /// 「空を奏でる」の試し聴き（曲を読む・鳴らす・止める）
    @StateObject private var musicPreview = OnboardingMusicPreviewModel()

    /// What's New 既読バージョン（新規ユーザーは完了時に既読化して二重紹介を防ぐ）
    @AppStorage(WhatsNewContent.lastSeenKey) private var lastSeenWhatsNewVersion = ""

    /// オンボーディングページの内容
    private let pages: [OnboardingPage] = [
        OnboardingPage(
            icon: "camera.fill",
            title: "空を撮る",
            description: "アプリのカメラで撮るか\n写真を選んで空を記録しよう",
            gradientColors: [
                Color(red: 0.53, green: 0.81, blue: 0.98),
                Color(red: 0.39, green: 0.58, blue: 0.93),
            ]
        ),
        // ⚠️ 空カメラは投稿画面の「撮る」ボタンの先にあり、新規ユーザーには What's New も出ないため、
        //    ここで案内する。1枚目「空を撮る」の直後に置き、1枚目のカメラアイコンと
        //    見た目が重ならないよう、アイコンではなくガイドの図解を出す。
        //    配色は What's New の「空カメラ」ページと揃えている。
        OnboardingPage(
            icon: "camera.viewfinder",
            title: "空カメラ",
            // 1.12.0: 空優先AE（明るい空の白飛び防止）も新規ユーザーにはここで伝える（What's New は出ないため）
            description: "投稿の「撮る」から、ガイド付きで\n明るい空も白く飛ばさずに撮れます",
            gradientColors: [
                Color(red: 0.45, green: 0.72, blue: 0.98),
                Color(red: 0.20, green: 0.35, blue: 0.75),
            ],
            showsCameraGuide: true
        ),
        // ⭐️ 空写真の自動アルバム（Kiro sky-photo-auto-album タスク17.1）。新規ユーザーには What's New が出ないので、ここで案内する
        //    （1 枚足すこと・文・置き場所は利用者の決定 2026-12-05）。「空カメラ」の次＝3 枚目に置き、
        //    お気に入りの 1 枚（「あなただけのアルバムに集めよう」）から離す（取り違えないため・要件13.3）。
        //    題・本文・印は SkyAlbumCopy から読む（題と印は設定の区画と同じ。言葉の決まりのテストに乗る・置き場は利用者の決定 2026-12-10）。
        //    配色は前後の「空カメラ」の青と「自由に編集」のオレンジに重ならない青緑で、What's New の 1 枚と揃えた（Claude が決めた）。
        // ⚠️ オンボはログイン前に出るので、本機能を出す版より前に出荷しないこと（そらともの 1 枚と同じ注意）。
        //    入口（プロフィール → 右上のメニュー → 設定 → 写真アプリのアルバム）は、ログインの後にしか見えない。
        OnboardingPage(
            icon: SkyAlbumCopy.symbol(.settingsSection),
            title: SkyAlbumCopy.text(.settingsSectionTitle),
            description: SkyAlbumCopy.text(.onboardingDescription),
            gradientColors: [
                Color(red: 0.56, green: 0.86, blue: 0.78),
                Color(red: 0.24, green: 0.62, blue: 0.64),
            ]
        ),
        OnboardingPage(
            icon: "slider.horizontal.3",
            title: "自由に編集",
            description: "10種類のフィルターと27種類の\n編集ツールで思い通りに",
            gradientColors: [
                Color(red: 0.98, green: 0.76, blue: 0.53),
                Color(red: 0.93, green: 0.52, blue: 0.39),
            ]
        ),
        // ⭐️ 1.19.0: 投稿に曲をつけられる・聴ける（docs/plan-music.md の PR 7）。新規ユーザーには What's New が出ないので、ここで案内する。
        //    「自由に編集」の次に置き、投稿するときの手順（撮る → 編集 → 曲 → 共有）と同じ並びにする。「みんなと共有」と
        //    「そらとも」は続けて読む並びなので、間には入れない（文・置き場所は利用者の決定 2026-12-17）。
        //    題は投稿情報の画面の欄の見出し（PostInfoView の「空を奏でる」）と同じ。アイコン・配色は 1.19.0 の What's New の曲の 1 枚と揃えた。
        // ⚠️ 曲が 1 曲も公開されていないと、出荷版には曲の欄が出ない。本番で曲を公開してから、この版を提出する（docs/design-music.md §5）。
        OnboardingPage(
            icon: "music.note",
            title: "空を奏でる",
            description: "投稿に、空に合う曲をつけられます\n開いて再生ボタンを押すと流れます\n曲は AI で作ったオリジナルです",
            gradientColors: [
                Color(red: 0.97, green: 0.68, blue: 0.72),
                Color(red: 0.48, green: 0.40, blue: 0.78),
            ],
            // 試し聴きの曲「うろこ雲の帰り道」（利用者が聴いて決めた 2026-12-30）。
            // ⚠️ この曲を取り下げると、試し聴きのボタンが出なくなる。替えるときは、ここの ID を直して新しい版を出す
            previewTrackID: "sora-014"
        ),
        OnboardingPage(
            icon: "square.and.arrow.up",
            title: "みんなと共有",
            description: "あなたの空の写真を投稿して\n世界中の空を楽しもう",
            gradientColors: [
                Color(red: 0.76, green: 0.53, blue: 0.98),
                Color(red: 0.58, green: 0.39, blue: 0.93),
            ]
        ),
        // ⭐️ 1.15.0: そらとも（友達グループで空を共有）を登録ユーザー全員に公開するのに合わせて追加（soratomo-public-launch 7.2）。
        //    新規ユーザーには What's New が出ないので、ここで案内する。「みんなと共有」（公開）の直後に置き、
        //    「身内だけで見せ合う」という違いが続けて読めるようにする。
        //    アイコン・配色・入口の言い方（ホーム右上のボタンから）は、全員向けの What's New の 1 ページ目
        //    （WhatsNewContent.pages の「そらとも」）と揃えている。
        //    入口はホーム右上のアイコンだけのボタン（SoratomoEntryButton）なので、文字では「右上のボタン」と書く。
        // ⚠️ オンボはログイン前に出るので、そらともを使えるかの判定で分けられない。一般公開の 1.15.0 より前に出荷しないこと。
        OnboardingPage(
            icon: "person.2.circle",
            title: "そらとも",
            description: "家族や友達だけの小さなグループで\n撮った空を見せ合えます\nホーム右上のボタンから始めよう",
            gradientColors: [
                Color(red: 0.55, green: 0.80, blue: 0.98),
                Color(red: 0.36, green: 0.58, blue: 0.90),
            ]
        ),
        OnboardingPage(
            icon: "square.grid.2x2.fill",
            title: "ホーム画面に飾る",
            description: "集めた空をウィジェットで\nホーム画面にいつも飾れます",
            gradientColors: [
                Color(red: 0.99, green: 0.78, blue: 0.45),
                Color(red: 0.96, green: 0.58, blue: 0.45),
            ]
        ),
        // ⭐️ 1.19.0 の次の版: 「空を仰ぐ」のタブ（sky-gaze 8.6）。新規ユーザーには What's New が出ないので、ここで案内する。
        //    「ホーム画面に飾る」の次に置き、ここから続く「見て楽しむ」話の始まりにする（文・置き場所は利用者の決定 2026-12-27）。
        //    ゲストのタブにもあるので、ログインしない人にも当てはまる。アイコン・配色は What's New の「空を仰ぐ」の 1 枚と揃えている。
        OnboardingPage(
            icon: "sun.haze.fill",
            title: "空を仰ぐ",
            description: "みんなの空を1枚ずつ眺めるタブです\n上に払うと、次の空に出会えます",
            gradientColors: [
                Color(red: 0.36, green: 0.42, blue: 0.80),
                Color(red: 0.86, green: 0.46, blue: 0.48),
            ]
        ),
        // ⚠️ 新規ユーザーには What's New が出ない（completeOnboarding で既読化される）ため、
        //    フォローと🔖お気に入りはここで案内する（issue #94）。最終ページの直前に置く。
        OnboardingPage(
            icon: "person.2.fill",
            title: "好きな空とつながる",
            description: "気になる人やタグをフォローすると\n「あなた向け」に新着が届きます",
            gradientColors: [
                Color(red: 0.35, green: 0.55, blue: 0.95),
                Color(red: 0.55, green: 0.80, blue: 0.98),
            ]
        ),
        OnboardingPage(
            icon: "bookmark.fill",
            title: "私のお気に入りの空",
            description: "🔖 で気になった空を\nあなただけのアルバムに集めよう",
            gradientColors: [
                Color(red: 0.98, green: 0.70, blue: 0.75),
                Color(red: 0.93, green: 0.49, blue: 0.62),
            ]
        ),
        // ⚠️ 1.12.0: いいねランキングと「私のおすすめの空」も新規ユーザーには What's New が出ないため、
        //    ここで 1 ページにまとめて案内する（2026-09-26 ユーザー決定: 1 ページ追加）。
        //    アイコン・配色は What's New の「いいねランキング」ページと揃えている。
        OnboardingPage(
            icon: "trophy.fill",
            title: "人気の空を見つける",
            description: "「週間」「月間」ランキングで人気の空を\n好きな空はプロフィールに飾れます",
            gradientColors: [
                Color(red: 0.98, green: 0.78, blue: 0.40),
                Color(red: 0.90, green: 0.45, blue: 0.35),
            ]
        ),
        OnboardingPage(
            icon: "sparkles",
            title: "さあ、始めよう",
            description: "そらもようで\n素敵な空の写真ライフを",
            gradientColors: [
                Color(red: 0.68, green: 0.85, blue: 0.90),
                Color(red: 0.53, green: 0.81, blue: 0.98),
            ]
        ),
    ]

    /// オンボーディング完了処理。
    /// 新規ユーザーは新機能をオンボで知るため、What's New を既読扱いにして
    /// 二重紹介を防ぐ（lastSeen を先に書いてから完了フラグを立て、順序依存を排除）。
    private func completeOnboarding() {
        musicPreview.finish()
        lastSeenWhatsNewVersion = WhatsNewContent.currentID
        withAnimation {
            hasCompletedOnboarding = true
        }
    }

    var body: some View {
        screenBody
            // PostHog の $screen_name に入れる画面名 ⭐️（一覧は ScreenTracking.swift の AppScreen）
            .trackScreen(.onboarding)
    }

    /// 画面の中身（画面名の記録 `.trackScreen` を外側に付けるため body から分けた）
    @ViewBuilder
    private var screenBody: some View {
        ZStack {
            // 背景グラデーション
            LinearGradient(
                colors: pages[currentPage].gradientColors,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 0.5), value: currentPage)

            // 装飾的な雲
            cloudsDecoration

            VStack(spacing: 0) {
                // ページコンテンツ
                TabView(selection: $currentPage) {
                    ForEach(0 ..< pages.count, id: \.self) { index in
                        pageView(for: pages[index])
                            .tag(index)
                    }
                }
                .tabViewStyle(PageTabViewStyle(indexDisplayMode: .never))

                // ページインジケーターとボタン
                bottomControls
            }
        }
        // 「次へ」でも指で払っても currentPage が変わるので、ここ 1 か所で止める・読むを決める。
        // ページの側の onAppear / onDisappear は、TabView が隣のページを先に作るので当てにしない
        .task(id: currentPage) {
            await musicPreview.showPage(previewTrackID: pages[currentPage].previewTrackID)
        }
    }

    // MARK: - Page View ☀️

    /// ページの詰め具合。小さい画面では、アイコンの光と間隔を縮めて、文字を全部見せる（WhatsNewView と同じ作り）
    private struct PageLayout {
        /// アイコン（光の円・記号・図解）の縮め具合。1 のときは今までどおり（光の円が 200pt）
        let iconScale: CGFloat
        /// アイコン・タイトル・説明文のあいだの間隔
        let spacing: CGFloat

        /// 今までの見た目（iPhone SE の標準の表示でも、この形で入る。
        /// ただし試し聴きのボタンがある「空を奏でる」だけは、SE では下の compact になる＝利用者の決定 2026-12-30）
        static let regular = PageLayout(iconScale: 1, spacing: DesignTokens.Spacing.xl)
        /// 小さい画面（文字を大きく見せる「拡大表示」の SE＝幅 320pt など）
        static let compact = PageLayout(iconScale: 0.6, spacing: DesignTokens.Spacing.md)
    }

    /// 各ページのコンテンツ。画面の高さに入るものを、上から順に選ぶ（文字は「…」で切らない）
    ///
    /// 2026-12-17: 光の円（200pt）と間隔が縮まないため、小さい画面では文字の方が削られていた。
    /// 「拡大表示」の iPhone SE（320×568）では、全部のページの説明が 1 行に、題も 3 ページが「…」で切れた。
    private func pageView(for page: OnboardingPage) -> some View {
        ViewThatFits(in: .vertical) {
            // 1. 今までの見た目
            pageContent(for: page, layout: .regular)
            // 2. 小さい画面: アイコンの光と間隔を縮める
            pageContent(for: page, layout: .compact)
            // 3. それでも入らない画面: 縮めた形をスクロールで全部読めるようにする
            ScrollView(.vertical, showsIndicators: false) {
                pageContent(for: page, layout: .compact)
                    // 幅いっぱいに広げる: 付けないと ScrollView が文字の幅しか持たず、横向きで左右の端をなぞっても動かない
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, DesignTokens.Spacing.xl)
    }

    /// 1 ページぶんの中身（アイコン＋タイトル＋説明）
    private func pageContent(for page: OnboardingPage, layout: PageLayout) -> some View {
        VStack(spacing: layout.spacing) {
            // minLength 0: 入るかを測るとき、空きの分を数えないため（nil だと既定の間隔ぶんを残す）
            Spacer(minLength: 0)

            pageIcon(for: page)
                // 描く大きさを縮め（scaleEffect）、場所の大きさも同じだけ縮める（frame）
                .scaleEffect(layout.iconScale)
                .frame(width: 200 * layout.iconScale, height: 200 * layout.iconScale)

            // タイトル（縦は縮めない＝「…」で切らない。入らないときは上の ViewThatFits が次の形を選ぶ）
            Text(page.title)
                .font(.system(size: 32, weight: .bold, design: .rounded))
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .shadow(DesignTokens.Shadow.text)

            // 説明文（タイトルと同じく、縦は縮めない）
            Text(page.description)
                .font(.system(size: 18, weight: .medium, design: .rounded))
                .foregroundColor(.white.opacity(0.9))
                .multilineTextAlignment(.center)
                .lineSpacing(6)
                .fixedSize(horizontal: false, vertical: true)
                .shadow(DesignTokens.Shadow.text)

            if page.previewTrackID != nil {
                OnboardingMusicPreviewButton(model: musicPreview)
            }

            Spacer(minLength: 0)
            Spacer(minLength: 0)
        }
    }

    /// アイコン（グロー付き・光の円 200pt が基準の大きさ）。空カメラのページだけはガイドの図解を表示する
    private func pageIcon(for page: OnboardingPage) -> some View {
        ZStack {
            // グロー効果
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color.white.opacity(0.4),
                            Color.white.opacity(0),
                        ],
                        center: .center,
                        startRadius: 30,
                        endRadius: 100
                    )
                )
                .frame(width: 200, height: 200)
                .blur(radius: 20)

            // アイコン（空カメラのページだけはガイドの図解）
            if page.showsCameraGuide {
                SkyCameraGuideIllustration(tint: .white, width: 170)
            } else {
                Image(systemName: page.icon)
                    .font(.system(size: 80))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [.white, .white.opacity(0.8)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .shadow(color: .black.opacity(0.2), radius: 10, x: 0, y: 5)
            }
        }
    }

    // MARK: - Bottom Controls ☀️

    /// ページインジケーターとボタン
    private var bottomControls: some View {
        VStack(spacing: DesignTokens.Spacing.lg) {
            // ページインジケーター
            HStack(spacing: 8) {
                ForEach(0 ..< pages.count, id: \.self) { index in
                    Circle()
                        .fill(currentPage == index ? Color.white : Color.white.opacity(0.4))
                        .frame(width: currentPage == index ? 10 : 8, height: currentPage == index ? 10 : 8)
                        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: currentPage)
                }
            }

            // ボタン
            if currentPage == pages.count - 1 {
                // 最後のページ: 始めるボタン
                Button(action: {
                    let impact = UIImpactFeedbackGenerator(style: .medium)
                    impact.impactOccurred()
                    completeOnboarding()
                }) {
                    HStack(spacing: DesignTokens.Spacing.sm) {
                        Text("始める")
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                        Image(systemName: "arrow.right")
                            .font(.system(size: 16, weight: .bold))
                    }
                    .foregroundColor(pages[currentPage].gradientColors[0])
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, DesignTokens.Spacing.md)
                    .background(
                        RoundedRectangle(cornerRadius: DesignTokens.Radius.button)
                            .fill(Color.white)
                    )
                    .shadow(color: .black.opacity(0.2), radius: 10, x: 0, y: 5)
                }
                .padding(.horizontal, DesignTokens.Spacing.xl)
            } else {
                // 次へボタン
                HStack {
                    // スキップボタン
                    Button(action: {
                        let impact = UIImpactFeedbackGenerator(style: .light)
                        impact.impactOccurred()
                        completeOnboarding()
                    }) {
                        Text("スキップ")
                            .font(.system(size: 16, weight: .medium, design: .rounded))
                            .foregroundColor(.white.opacity(0.8))
                    }

                    Spacer()

                    // 次へボタン
                    Button(action: {
                        let impact = UIImpactFeedbackGenerator(style: .light)
                        impact.impactOccurred()
                        withAnimation {
                            currentPage += 1
                        }
                    }) {
                        HStack(spacing: 4) {
                            Text("次へ")
                                .font(.system(size: 16, weight: .semibold, design: .rounded))
                            Image(systemName: "chevron.right")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, DesignTokens.Spacing.lg)
                        .padding(.vertical, DesignTokens.Spacing.sm)
                        .background(
                            Capsule()
                                .fill(Color.white.opacity(0.2))
                        )
                    }
                }
                .padding(.horizontal, DesignTokens.Spacing.xl)
            }
        }
        .padding(.bottom, DesignTokens.Spacing.xxl)
    }

    // MARK: - Clouds Decoration ☀️

    /// 装飾的な雲
    private var cloudsDecoration: some View {
        GeometryReader { geometry in
            ZStack {
                // 上部の雲
                CloudShape()
                    .fill(.white.opacity(0.3))
                    .frame(width: 200, height: 80)
                    .offset(x: -50, y: geometry.size.height * 0.1)
                    .blur(radius: 2)

                CloudShape()
                    .fill(.white.opacity(0.2))
                    .frame(width: 150, height: 60)
                    .offset(x: geometry.size.width - 100, y: geometry.size.height * 0.15)
                    .blur(radius: 2)

                // 下部の雲
                CloudShape()
                    .fill(.white.opacity(0.15))
                    .frame(width: 180, height: 70)
                    .offset(x: 30, y: geometry.size.height * 0.6)
                    .blur(radius: 3)
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: - Onboarding Page Model ☀️

/// オンボーディングページのデータモデル
struct OnboardingPage {
    /// SF Symbol 名（showsCameraGuide=true のページでは未使用）
    let icon: String
    let title: String
    let description: String
    let gradientColors: [Color]
    /// true の場合、SF Symbol の代わりに空カメラのガイド図解（SkyCameraGuideIllustration）を表示する。
    var showsCameraGuide: Bool = false
    /// このページで試し聴きできる曲の ID（`musicTracks` のドキュメント ID）。nil なら試し聴きのボタンを出さない。
    var previewTrackID: String?
}

// MARK: - Preview ☀️

struct OnboardingView_Previews: PreviewProvider {
    static var previews: some View {
        OnboardingView(hasCompletedOnboarding: .constant(false))
    }
}
