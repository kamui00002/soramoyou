//
//  SkyGazeAdCardView.swift
//  Soramoyou
//
//  「空を仰ぐ」の広告カード 1 枚の画面（広告の部品と「次の空へ」） ⭐️☁️（要件 15 の 21〜32）
//
//  - 置き場所は `SkyGazeAdCardLayout` が決める。ここは当てはめるだけ
//  - 押せるのは、SDK に教えた広告の部品と「次の空へ」だけ。余白・背景は押しても何も起きない（空だけ表示の切り替えも付けない）
//  - 空だけ表示でも消さないので、出し入れの部品（`SkyGazeChromeFade`）は付けない
//  - 広告の結び付け方は、試し（tasks.md の 10.2）で決めた形: 中身を入れ終えてから最後に `nativeAd` を渡す・新しいビューには必ず渡す・
//    ビューが捨てられるときに nil に戻さない
//

import GoogleMobileAds
import SwiftUI
import UIKit

// MARK: - 画面

/// 広告カード 1 枚 ⭐️（背景は呼ぶ側が敷く）
struct SkyGazeAdCardView: View {
    // MARK: - Properties

    let card: SkyGazeAdCard
    /// 縦のページ送りの今のページか（変わると、広告の先を開く画面を入れ直す）
    let isCurrentPage: Bool
    /// 下に空ける量（投稿の写真と同じ。タブバーに潜らせないため）
    let bottomInset: CGFloat
    /// 「次の空へ」を押したときの処理（VoiceOver の「次の空」と同じ物を渡す）
    let onNext: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// 画面の左右の空き
    private static let edgePadding: CGFloat = 16
    /// 板の内側の空き
    private static let platePadding: CGFloat = 12
    /// 板と「次の空へ」の間（押し間違いを避けるため、部品の間より広くする）
    private static let nextSpacing: CGFloat = 16

    // MARK: - Body

    var body: some View {
        let category = UIContentSizeCategory(dynamicTypeSize)
        let fonts = SkyGazeAdCardFonts(category: category)
        let nextHeight = max(44, ceil(fonts.next.lineHeight) + 16)
        GeometryReader { proxy in
            let nextWidth = nextWidth(font: fonts.next)
            let plateSize = CGSize(
                width: proxy.size.width - (Self.edgePadding + Self.platePadding) * 2,
                height: proxy.size.height - Self.platePadding * 2
            )
            let stackedSize = CGSize(width: plateSize.width, height: plateSize.height - Self.nextSpacing - nextHeight)
            let arrangement = SkyGazeAdCardLayout.arrangement(available: stackedSize, fonts: fonts)
            // 低い画面では「次の空へ」も右に置き、高さを広告の部品に全部使う
            let isStacked = arrangement == .stacked
            let available = isStacked
                ? stackedSize
                : CGSize(width: plateSize.width - Self.nextSpacing - nextWidth, height: plateSize.height)
            // 狭い画面で入りきらない広告だけ、カードの中の文字を下げる（「次の空へ」は下げない）
            let cardFonts = SkyGazeAdCardLayout.fittingFonts(
                available: available, arrangement: arrangement, assets: card.assets, category: category
            )
            let layout = SkyGazeAdCardLayout.make(
                available: available, arrangement: arrangement, assets: card.assets, fonts: cardFonts
            )
            let container = isStacked
                ? AnyLayout(VStackLayout(spacing: Self.nextSpacing))
                : AnyLayout(HStackLayout(spacing: Self.nextSpacing))
            container {
                SkyGazeNativeAdView(card: card, layout: layout, fonts: cardFonts, isCurrentPage: isCurrentPage)
                    .frame(width: layout.size.width, height: layout.size.height)
                    .padding(Self.platePadding)
                    // 明るい空の色の上でも、白い文字と AdChoices の印が見えるようにする。
                    // 広告の部品の外に敷くのは、印が板の丸い角に掛からないようにするため
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.black.opacity(0.55)))
                nextButton(font: fonts.next, size: CGSize(width: nextWidth, height: nextHeight))
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .padding(.bottom, bottomInset)
    }

    /// 「次の空へ」（広告の部品の外。44pt 四方以上）
    private func nextButton(font: UIFont, size: CGSize) -> some View {
        Button(action: onNext) {
            Text(SkyGazeAdCardText.next)
                .font(Font(font))
                .foregroundColor(.white)
                .lineLimit(1)
                .frame(width: size.width, height: size.height)
                .background(Capsule().fill(Color.black.opacity(0.35)))
                .overlay(Capsule().stroke(Color.white.opacity(0.9), lineWidth: 1.5))
                .contentShape(Capsule())
        }
        .accessibilityIdentifier(Self.nextButtonIdentifier)
    }

    /// 「次の空へ」の幅（文字の幅に、左右 20 ずつの空きを足す）
    private func nextWidth(font: UIFont) -> CGFloat {
        ceil((SkyGazeAdCardText.next as NSString).size(withAttributes: [.font: font]).width) + 40
    }

    // MARK: - 識別子（UI テストが読む）

    static let badgeIdentifier = "SkyGazeAdCard.badge"
    static let headlineIdentifier = "SkyGazeAdCard.headline"
    static let callToActionIdentifier = "SkyGazeAdCard.callToAction"
    static let nextButtonIdentifier = "SkyGazeAdCard.nextButton"
}

// MARK: - 広告の部品

/// SDK の `NativeAdView` の包み ☁️
private struct SkyGazeNativeAdView: UIViewRepresentable {
    let card: SkyGazeAdCard
    let layout: SkyGazeAdCardLayout
    let fonts: SkyGazeAdCardFonts
    /// 止まったときに `updateUIView` を必ず通すために受け取る（値そのものは使わない）
    let isCurrentPage: Bool

    func makeUIView(context _: Context) -> SkyGazeAdCardUIView {
        SkyGazeAdCardUIView()
    }

    func updateUIView(_ view: SkyGazeAdCardUIView, context _: Context) {
        view.update(card: card, layout: layout, fonts: fonts)
    }

    // dismantleUIView で `nativeAd` を nil に戻さない。
    // 古いビューの片付けが新しいビューより後に来ると、新しい方の登録まで外すおそれがあるため
}

/// 広告の部品を並べたビュー ☁️
private final class SkyGazeAdCardUIView: NativeAdView {
    // MARK: - Properties

    private let badge = UILabel()
    private let media = MediaView()
    private let icon = UIImageView()
    private let headline = UILabel()
    private let body = UILabel()
    private let advertiser = UILabel()
    private let stars = UILabel()
    private let callToAction = UILabel()

    /// 映している広告の中身。強く持つ（手放された後も、このビューが映す間は消えないように）
    private var content: SkyGazeAdContent?
    private var cardLayout = SkyGazeAdCardLayout()

    // MARK: - Initialization

    override init(frame: CGRect) {
        super.init(frame: frame)
        build()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - 更新

    func update(card: SkyGazeAdCard, layout: SkyGazeAdCardLayout, fonts: SkyGazeAdCardFonts) {
        apply(fonts)
        cardLayout = layout
        placeParts()

        // 中身を入れて広告を渡すのは、このビューに初めて付けるときだけ（描き直しのたびに渡し直さない）
        if content !== card.content {
            content = card.content
            fill(with: card)
            registerOptionalParts(for: card.assets)
            // 必ず、中身を入れ終えた後の最後に渡す
            nativeAd = card.content.nativeAd
        }
        refreshPresenter()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        placeParts()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        refreshPresenter()
    }

    // MARK: - Private Methods

    /// 広告の先を開く画面を、今の窓の一番上に入れ直す
    ///
    /// 読んだとき（何枚も前）の一番上は、コメントのシートなど、もう閉じた画面かもしれないため。
    private func refreshPresenter() {
        guard let nativeAd = content?.nativeAd, var top = window?.rootViewController else { return }
        // 閉じている途中の画面は数えない（すぐ消えるため）
        while let presented = top.presentedViewController, !presented.isBeingDismissed {
            top = presented
        }
        nativeAd.rootViewController = top
    }

    private func fill(with card: SkyGazeAdCard) {
        let assets = card.assets
        media.mediaContent = card.content.nativeAd?.mediaContent
        icon.image = assets.icon
        headline.text = assets.headline
        body.text = assets.body
        advertiser.text = assets.advertiser
        stars.text = assets.starRating.map(SkyGazeAdCardLayout.starText)
        stars.accessibilityLabel = assets.starRating.map { "評価 " + String(format: "%.1f", $0) }
        callToAction.text = assets.callToAction
    }

    /// 届かないことがある材料は、届いた広告のときだけ SDK に教える（`nativeAd` を渡す前に呼ぶ）
    ///
    /// 材料の無い部品は大きさ 0 で同じ角に置かれる。それも教えると、検査役に「部品どうしが重なっている」と数えられるため。
    private func registerOptionalParts(for assets: SkyGazeAdAssets) {
        iconView = assets.icon == nil ? nil : icon
        bodyView = assets.body == nil ? nil : body
        advertiserView = assets.advertiser == nil ? nil : advertiser
        starRatingView = assets.starRating == nil ? nil : stars
    }

    private func apply(_ fonts: SkyGazeAdCardFonts) {
        badge.font = fonts.badge
        headline.font = fonts.headline
        body.font = fonts.body
        advertiser.font = fonts.detail
        stars.font = fonts.detail
        callToAction.font = fonts.callToAction
    }

    /// 決まった枠を当てはめる（枠の無い部品は隠す）
    private func placeParts() {
        badge.frame = cardLayout.badge
        media.frame = cardLayout.media
        headline.frame = cardLayout.headline
        callToAction.frame = cardLayout.callToAction
        let optionalParts: [(UIView, CGRect?)] = [
            (icon, cardLayout.icon),
            (body, cardLayout.body),
            (advertiser, cardLayout.advertiser),
            (stars, cardLayout.stars),
        ]
        for (part, frame) in optionalParts {
            part.isHidden = frame == nil
            part.frame = frame ?? .zero
        }
    }

    private func build() {
        badge.text = SkyGazeAdCardText.badge
        badge.textColor = .black
        badge.textAlignment = .center
        badge.backgroundColor = SkyGazeAdCardColors.badge
        badge.layer.cornerRadius = 4
        badge.clipsToBounds = true
        badge.accessibilityIdentifier = SkyGazeAdCardView.badgeIdentifier

        // 端を切らない（要件 15 の 23）。余った所は薄い黒で、画像の枠が分かるようにする
        media.contentMode = .scaleAspectFit
        media.backgroundColor = UIColor.black.withAlphaComponent(0.2)
        icon.contentMode = .scaleAspectFit
        icon.layer.cornerRadius = 8
        icon.clipsToBounds = true

        for label in [headline, body, advertiser, stars] {
            label.textColor = .white
        }
        for label in [headline, body, advertiser, callToAction] {
            // 行数は枠の高さで決まる。入りきらない分だけ、最後を「…」にする
            label.numberOfLines = 0
            label.lineBreakMode = .byTruncatingTail
        }
        headline.accessibilityIdentifier = SkyGazeAdCardView.headlineIdentifier

        callToAction.textColor = .black
        callToAction.textAlignment = .center
        callToAction.backgroundColor = .white
        callToAction.layer.cornerRadius = 12
        callToAction.clipsToBounds = true
        callToAction.accessibilityTraits = .button
        callToAction.accessibilityIdentifier = SkyGazeAdCardView.callToActionIdentifier
        // 押すのは SDK が受けるので、部品の側では受けない（公式の決まり）
        callToAction.isUserInteractionEnabled = false

        for part in [badge, media, icon, headline, body, advertiser, stars, callToAction] as [UIView] {
            addSubview(part)
        }

        // どのビューがどの材料かを SDK に教える（押せるのは、教えた部品だけになる。札は教えない）。
        // 届かないことがある材料は、広告ごとに `registerOptionalParts` で教える
        mediaView = media
        headlineView = headline
        callToActionView = callToAction
    }
}

// MARK: - 戻ってきたとき

/// 別のタブ・ほかのアプリから戻ったときに、広告カードを見直す部品（古い広告を外すため。要件 15 の 6・15）
struct SkyGazeAdReturnWiring: ViewModifier {
    let onReturn: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    /// 画面に出ているか。ゲストの標準の TabView では、別のタブへ移っても画面が裏に残るので、見ていない間に広告を頼まないために見分ける
    @State private var isOnScreen = false

    func body(content: Content) -> some View {
        content
            .onAppear {
                isOnScreen = true
                onReturn()
            }
            .onDisappear { isOnScreen = false }
            .onChange(of: scenePhase) { phase in
                if phase == .active, isOnScreen {
                    onReturn()
                }
            }
    }
}
