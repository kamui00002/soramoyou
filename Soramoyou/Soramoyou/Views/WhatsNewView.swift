//
//  WhatsNewView.swift ☀️
//  Soramoyou
//
//  アップデートで増えた新機能を、既存ユーザーに「1回だけ」紹介するシート。
//  OnboardingView と統一感のある空デザイン（グラデーション＋雲）を踏襲する。
//  既読化は呼び出し側の `.sheet(onDismiss:)` に集約しているため、
//  本ビューは「閉じる意思」を `onClose` で伝えるだけに徹する。
//

import SwiftUI

/// 新機能紹介シート（What's New）
struct WhatsNewView: View {
    /// 閉じる操作。呼び出し側で sheet を閉じ、onDismiss 側で既読化される。
    let onClose: () -> Void

    /// 表示するページ（既定は全員向けの What's New）
    var pages: [WhatsNewPage] = WhatsNewContent.pages

    /// 上部の見出し
    var headline = "アップデートで新機能が増えました"

    @State private var currentPage = 0

    /// iPad などの広い画面でコンテンツが間延びしないよう最大幅を制限する
    private let maxContentWidth: CGFloat = 500

    var body: some View {
        screenBody
            // PostHog の $screen_name に入れる画面名 ⭐️（一覧は ScreenTracking.swift の AppScreen）
            .trackScreen(.whatsNew)
    }

    /// 画面の中身（画面名の記録 `.trackScreen` を外側に付けるため body から分けた）
    @ViewBuilder
    private var screenBody: some View {
        ZStack {
            // 背景グラデーション（現在ページの配色）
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
                header

                // ページコンテンツ
                TabView(selection: $currentPage) {
                    ForEach(Array(pages.enumerated()), id: \.element.id) { index, page in
                        pageView(for: page)
                            .tag(index)
                    }
                }
                .tabViewStyle(PageTabViewStyle(indexDisplayMode: .never))

                bottomControls
            }
        }
    }

    // MARK: - Header ☀️

    /// 上部: 見出し＋閉じるボタン
    private var header: some View {
        HStack {
            Text(headline)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundColor(.white.opacity(0.9))
                .shadow(DesignTokens.Shadow.text)

            Spacer()

            Button(action: {
                let impact = UIImpactFeedbackGenerator(style: .light)
                impact.impactOccurred()
                onClose()
            }) {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(Color.white.opacity(0.2)))
            }
            .accessibilityLabel("閉じる")
        }
        .padding(.horizontal, DesignTokens.Spacing.screenMargin)
        .padding(.top, DesignTokens.Spacing.md)
    }

    // MARK: - Page View ☀️

    /// ページの詰め具合。縦に短い画面では、アイコンの光と間隔を縮めて、文字を全部見せる
    private struct PageLayout {
        /// アイコン（光の円・記号・図解）の縮め具合。1 のときは今までどおり（光の円が 200pt）
        let iconScale: CGFloat
        /// アイコン・新機能バッジ・タイトル・説明文のあいだの間隔
        let spacing: CGFloat

        /// 今までの見た目（iPhone 17 Pro・16e など、縦に長い画面）
        static let regular = PageLayout(iconScale: 1, spacing: DesignTokens.Spacing.lg)
        /// 縦に短い画面（iPhone SE・8 Plus など）
        static let compact = PageLayout(iconScale: 0.6, spacing: DesignTokens.Spacing.md)
    }

    /// 各ページのコンテンツ。画面の高さに入るものを、上から順に選ぶ（文字は「…」で切らない）
    ///
    /// 2026-12-11: 光の円（200pt）と間隔が縮まないため、縦に短い画面では文字の方が削られていた。
    /// iPhone SE（375×667）では題も説明も 1 行に、13 mini（375×812）では説明の 4 行目が「…」で切れた。
    private func pageView(for page: WhatsNewPage) -> some View {
        ViewThatFits(in: .vertical) {
            // 1. 今までの見た目
            pageContent(for: page, layout: .regular)
            // 2. 縦に短い画面: アイコンの光と間隔を縮める
            pageContent(for: page, layout: .compact)
            // 3. それでも入らない画面（文字を大きく見せる「拡大表示」の SE など）: 縮めた形をスクロールで全部読めるようにする
            ScrollView(.vertical, showsIndicators: false) {
                pageContent(for: page, layout: .compact)
            }
        }
    }

    /// 1 ページぶんの中身（アイコン＋新機能バッジ＋タイトル＋説明）
    ///
    /// 左右の余白と幅の制限は、`pageView` でなくここに付ける。外側に付けると ScrollView が文字の幅しか持たず、
    /// 横向きで左右の端をなぞっても動かない。
    private func pageContent(for page: WhatsNewPage, layout: PageLayout) -> some View {
        VStack(spacing: layout.spacing) {
            // minLength 0: 入るかを測るとき、空きの分を数えないため（nil だと既定の間隔ぶんを残す）
            Spacer(minLength: 0)

            pageIcon(for: page)
                // 描く大きさを縮め（scaleEffect）、場所の大きさも同じだけ縮める（frame）
                .scaleEffect(layout.iconScale)
                .frame(width: 200 * layout.iconScale, height: 200 * layout.iconScale)

            // 新機能バッジ
            Text(page.badge)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundColor(page.gradientColors[0])
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.white))
                .shadow(color: .black.opacity(0.15), radius: 4, x: 0, y: 2)

            // タイトル（縦は縮めない＝「…」で切らない。入らないときは上の ViewThatFits が次の形を選ぶ）
            Text(page.title)
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .shadow(DesignTokens.Shadow.text)

            // 説明文（タイトルと同じく、縦は縮めない）
            Text(page.description)
                .font(.system(size: 17, weight: .medium, design: .rounded))
                .foregroundColor(.white.opacity(0.9))
                .multilineTextAlignment(.center)
                .lineSpacing(6)
                .fixedSize(horizontal: false, vertical: true)
                .shadow(DesignTokens.Shadow.text)

            Spacer(minLength: 0)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, DesignTokens.Spacing.xl)
        .frame(maxWidth: maxContentWidth)
        .frame(maxWidth: .infinity)
    }

    /// アイコン（グロー付き・光の円 200pt が基準の大きさ）。撮り方の図解を持つページは図解を表示する。
    private func pageIcon(for page: WhatsNewPage) -> some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color.white.opacity(0.4), Color.white.opacity(0)],
                        center: .center,
                        startRadius: 30,
                        endRadius: 100
                    )
                )
                .frame(width: 200, height: 200)
                .blur(radius: 20)

            if page.showsShootingDiagram {
                ShootingGuideDiagram(tint: .white, size: 180)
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

    /// ページインジケーターと主ボタン（次へ / さっそく使う）
    private var bottomControls: some View {
        VStack(spacing: DesignTokens.Spacing.lg) {
            // ページインジケーター
            HStack(spacing: 8) {
                ForEach(0 ..< pages.count, id: \.self) { index in
                    Circle()
                        .fill(currentPage == index ? Color.white : Color.white.opacity(0.4))
                        .frame(
                            width: currentPage == index ? 10 : 8,
                            height: currentPage == index ? 10 : 8
                        )
                        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: currentPage)
                }
            }

            // 主ボタン
            Button(action: primaryAction) {
                HStack(spacing: DesignTokens.Spacing.sm) {
                    Text(isLastPage ? "さっそく使う" : "次へ")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                    Image(systemName: isLastPage ? "arrow.right" : "chevron.right")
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
        }
        .frame(maxWidth: maxContentWidth)
        .frame(maxWidth: .infinity)
        .padding(.bottom, DesignTokens.Spacing.xxl)
    }

    // MARK: - Helpers

    /// 最終ページかどうか
    private var isLastPage: Bool {
        currentPage == pages.count - 1
    }

    /// 主ボタンの動作: 最終ページなら閉じる、それ以外は次ページへ
    private func primaryAction() {
        let impact = UIImpactFeedbackGenerator(style: isLastPage ? .medium : .light)
        impact.impactOccurred()
        if isLastPage {
            onClose()
        } else {
            withAnimation {
                currentPage += 1
            }
        }
    }

    // MARK: - Clouds Decoration ☀️

    /// 装飾的な雲（OnboardingView と共通の CloudShape を流用）
    private var cloudsDecoration: some View {
        GeometryReader { geometry in
            ZStack {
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

// MARK: - Preview ☀️

struct WhatsNewView_Previews: PreviewProvider {
    static var previews: some View {
        WhatsNewView(onClose: {})
    }
}
