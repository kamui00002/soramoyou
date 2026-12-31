//
//  SkyGazeAdCardLayout.swift
//  Soramoyou
//
//  「空を仰ぐ」の広告カードの、部品の置き場所の決まり ⭐️（要件 15 の 21〜23・29）
//
//  使える大きさ・文字の大きさ・広告の材料から、全部の部品の枠を決める純関数。画面は、決まった枠を当てはめるだけにする。
//
//  決まり:
//  - 必ず出す物（札・画像・見出し・行動ボタン・届いたアイコン）の場所を先に取る
//  - 画像の大きさは、同じ端末・同じ文字の大きさなら、どの広告でも同じ（見出しと行動ボタンが一番長い場合に合わせる）
//  - 枠はどれも整数にする（端数があると、画面に置くときの丸めで部品が広告の枠からはみ出し、公式の検査が警告する）
//  - 残りに、説明文 → 広告主 → 星の順で入れる（＝入りきらなければ、星 → 広告主 → 説明文の順に隠れる）
//

import UIKit

// MARK: - 文字

/// 広告カードの文字の大きさ（SwiftUI の accessibility1 を上限にする）
struct SkyGazeAdCardFonts {
    /// 上限（SwiftUI の `DynamicTypeSize.accessibility1` と同じ段）
    static let maximumCategory = UIContentSizeCategory.accessibilityMedium

    let badge: UIFont
    let headline: UIFont
    let body: UIFont
    let detail: UIFont
    let callToAction: UIFont
    /// 「次の空へ」
    let next: UIFont

    init(category: UIContentSizeCategory) {
        // `min` は使わない（iOS 16 では、この型を `Comparable` として扱えないため）
        let capped = category > Self.maximumCategory ? Self.maximumCategory : category
        let traits = UITraitCollection(preferredContentSizeCategory: capped)
        func font(_ style: UIFont.TextStyle) -> UIFont {
            UIFont.preferredFont(forTextStyle: style, compatibleWith: traits)
        }
        badge = font(.caption1)
        headline = font(.headline)
        body = font(.subheadline)
        detail = font(.footnote)
        callToAction = font(.headline)
        next = font(.callout)
    }
}

// MARK: - 置き場所

/// 広告カードの部品の枠 ⭐️（座標は、広告の部品＝`NativeAdView` の左上から）
struct SkyGazeAdCardLayout: Equatable {
    // MARK: - Constants

    /// 画像の縦横の下限（公式の決まり）
    static let minimumMediaSide: CGFloat = 120
    /// 画像の高さの上限（幅に対する割合。横長の画像が多いので、これより高くしても余白が増えるだけ）
    static let maximumMediaHeightRatio: CGFloat = 0.75
    /// 広告の部品の幅の上限（iPad で広がりすぎないように。縦に積むとき・左右に並べるとき）
    static let maximumStackedWidth: CGFloat = 520
    static let maximumSideBySideWidth: CGFloat = 680
    /// 左右に並べるときの、画像と文の間
    static let columnSpacing: CGFloat = 16
    /// 札の段の高さの下限と、右上に空ける幅（SDK が足す AdChoices の印のため）
    static let adChoicesSpace = CGSize(width: 44, height: 24)
    static let iconSide: CGFloat = 40
    /// 部品の間
    static let spacing: CGFloat = 8

    // MARK: - Properties

    /// 広告の部品の全体の大きさ
    var size = CGSize.zero
    var badge = CGRect.zero
    var media = CGRect.zero
    /// 届いていなければ nil（下の 3 つは、入りきらないときも nil）
    var icon: CGRect?
    var headline = CGRect.zero
    var body: CGRect?
    var advertiser: CGRect?
    var stars: CGRect?
    var callToAction = CGRect.zero

    // MARK: - 決める

    /// 並べ方
    enum Arrangement {
        /// 縦に積む（ふだん）
        case stacked
        /// 画像を左、文と行動ボタンを右に並べる（iPhone の横向きなど、低い画面）
        case sideBySide
    }

    /// 並べ方を決める（縦に積むと必ず出す物が入りきらない、横長の画面だけ、左右に並べる）
    /// - Parameter available: 縦に積むときに、広告の部品に使える大きさ
    static func arrangement(available: CGSize, fonts: SkyGazeAdCardFonts) -> Arrangement {
        let limits = Limits(textWidth: min(available.width, maximumStackedWidth), fonts: fonts)
        let isTooLow = available.height < limits.requiredHeight + minimumMediaSide + spacing
        return isTooLow && available.width > available.height ? .sideBySide : .stacked
    }

    /// 必ず出す物が入りきる、一番大きい文字を選ぶ ⭐️（要件 15 の 29）
    ///
    /// ふだんは利用者の文字の大きさのまま。画面表示を拡大した iPhone SE のような狭い画面で、この広告が入りきらないときだけ、
    /// 標準の大きさまで 1 段ずつ下げる（重なる・タブバーに潜るより、少し小さい方がよいため）。
    static func fittingFonts(
        available: CGSize,
        arrangement: Arrangement,
        assets: SkyGazeAdAssets,
        category: UIContentSizeCategory
    ) -> SkyGazeAdCardFonts {
        let steps: [UIContentSizeCategory] = [
            SkyGazeAdCardFonts.maximumCategory, .extraExtraExtraLarge, .extraExtraLarge, .extraLarge, .large,
        ]
        var fonts = SkyGazeAdCardFonts(category: category)
        for step in steps.filter({ $0 < category }) {
            let layout = make(available: available, arrangement: arrangement, assets: assets, fonts: fonts)
            if layout.size.height <= available.height { break }
            fonts = SkyGazeAdCardFonts(category: step)
        }
        return fonts
    }

    /// 部品の枠を決める
    /// - Parameters:
    ///   - available: 広告の部品に使える大きさ（「次の空へ」・板の余白・タブバーの分は、呼ぶ側が先に引く）
    ///   - arrangement: 並べ方
    ///   - assets: 広告の材料
    ///   - fonts: 文字の大きさ
    static func make(
        available: CGSize,
        arrangement: Arrangement,
        assets: SkyGazeAdAssets,
        fonts: SkyGazeAdCardFonts
    ) -> SkyGazeAdCardLayout {
        let isStacked = arrangement == .stacked
        let maximumWidth = isStacked ? maximumStackedWidth : maximumSideBySideWidth
        let width = max(minimumMediaSide, floor(min(available.width, maximumWidth)))
        let columnWidth = isStacked ? width : floor((width - columnSpacing) / 2)
        let limits = Limits(textWidth: columnWidth, fonts: fonts)
        let contentTop = limits.headerHeight + spacing
        // 画像の高さは広告の材料を見ない＝どの広告でも同じになる。
        // 縦に積むときは説明文なども入るように縮めるが、どちらの並べ方でも下限より小さくはしない
        let mediaRoom = available.height - (isStacked ? limits.requiredHeight + spacing + limits.optionalHeight : contentTop)
        let mediaHeight = max(minimumMediaSide, floor(min(columnWidth * maximumMediaHeightRatio, mediaRoom)))
        var layout = SkyGazeAdCardLayout()

        // 札（左上）。右上は AdChoices の印のために空ける
        layout.badge = CGRect(
            x: 0,
            y: floor((limits.headerHeight - limits.badgeSize.height) / 2),
            width: limits.badgeSize.width,
            height: limits.badgeSize.height
        )
        layout.media = CGRect(x: 0, y: contentTop, width: columnWidth, height: mediaHeight)

        // アイコンと見出し（低い方を、段の真ん中にそろえる）
        let textX = isStacked ? 0 : columnWidth + columnSpacing
        let titleTop = isStacked ? layout.media.maxY + spacing : contentTop
        let hasIcon = assets.icon != nil
        let headlineInset = hasIcon ? iconSide + spacing : 0
        let headlineHeight = min(
            textHeight(assets.headline, font: fonts.headline, width: columnWidth - headlineInset),
            limits.headlineHeight
        )
        let titleHeight = max(headlineHeight, hasIcon ? iconSide : 0)
        if hasIcon {
            layout.icon = CGRect(
                x: textX, y: titleTop + floor((titleHeight - iconSide) / 2), width: iconSide, height: iconSide
            )
        }
        layout.headline = CGRect(
            x: textX + headlineInset,
            y: titleTop + floor((titleHeight - headlineHeight) / 2),
            width: columnWidth - headlineInset,
            height: headlineHeight
        )

        // 入りきるときだけ出す物。1 つ入らなければ、その後ろも出さない（隠す順を守るため）
        let callToActionHeight = callToActionHeight(assets.callToAction, width: columnWidth, limits: limits, fonts: fonts)
        var bottom = titleTop + titleHeight
        let limitBottom = available.height - spacing - callToActionHeight
        var isFull = false
        func placeIfFits(_ text: String?, font: UIFont, maximumHeight: CGFloat) -> CGRect? {
            guard let text, !isFull else { return nil }
            let height = min(textHeight(text, font: font, width: columnWidth), maximumHeight)
            guard bottom + spacing + height <= limitBottom else {
                isFull = true
                return nil
            }
            let frame = CGRect(x: textX, y: bottom + spacing, width: columnWidth, height: height)
            bottom = frame.maxY
            return frame
        }
        layout.body = placeIfFits(assets.body, font: fonts.body, maximumHeight: limits.bodyHeight)
        layout.advertiser = placeIfFits(assets.advertiser, font: fonts.detail, maximumHeight: limits.advertiserHeight)
        layout.stars = placeIfFits(
            assets.starRating.map(starText), font: fonts.detail, maximumHeight: limits.starsHeight
        )

        layout.callToAction = CGRect(x: textX, y: bottom + spacing, width: columnWidth, height: callToActionHeight)
        layout.size = CGSize(width: width, height: max(layout.media.maxY, layout.callToAction.maxY))
        return layout
    }

    /// 星の数の文
    static func starText(_ rating: Double) -> String {
        "★ " + String(format: "%.1f", rating)
    }

    // MARK: - Private Methods

    private static func callToActionHeight(
        _ text: String, width: CGFloat, limits: Limits, fonts: SkyGazeAdCardFonts
    ) -> CGFloat {
        let textWidth = width - Limits.callToActionPadding.width * 2
        let height = textHeight(text, font: fonts.callToAction, width: textWidth) + Limits.callToActionPadding.height * 2
        return min(max(Limits.minimumCallToActionHeight, height), limits.callToActionHeight)
    }

    /// 文を、この幅で折り返したときの高さ
    static func textHeight(_ text: String, font: UIFont, width: CGFloat) -> CGFloat {
        ceil((text as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font],
            context: nil
        ).height)
    }

    /// 一番長い場合の高さ（これより短くは切らない）
    private struct Limits {
        static let minimumCallToActionHeight: CGFloat = 48
        static let callToActionPadding = CGSize(width: 16, height: 10)
        static let badgePadding = CGSize(width: 6, height: 2)

        let badgeSize: CGSize
        let headerHeight: CGFloat
        let headlineHeight: CGFloat
        let titleHeight: CGFloat
        let bodyHeight: CGFloat
        let advertiserHeight: CGFloat
        let starsHeight: CGFloat
        let callToActionHeight: CGFloat

        /// 画像のほかの、必ず出す物の高さ（札の段・見出しの段・行動ボタンと、その間の 2 つ）
        var requiredHeight: CGFloat {
            headerHeight + titleHeight + callToActionHeight + SkyGazeAdCardLayout.spacing * 2
        }

        /// 入りきるときだけ出す物の高さ（説明文・広告主・星と、その間）
        var optionalHeight: CGFloat {
            bodyHeight + advertiserHeight + starsHeight + SkyGazeAdCardLayout.spacing * 3
        }

        /// - Parameter width: 文を置く列の幅
        init(textWidth width: CGFloat, fonts: SkyGazeAdCardFonts) {
            let badgeText = (SkyGazeAdCardText.badge as NSString).size(withAttributes: [.font: fonts.badge])
            badgeSize = CGSize(
                width: ceil(badgeText.width) + Self.badgePadding.width * 2,
                height: ceil(badgeText.height) + Self.badgePadding.height * 2
            )
            headerHeight = max(badgeSize.height, SkyGazeAdCardLayout.adChoicesSpace.height)
            // 見出しの幅は、アイコンがある（＝狭い）場合で測る
            let headlineWidth = width - SkyGazeAdCardLayout.iconSide - SkyGazeAdCardLayout.spacing
            headlineHeight = Self.longest(characters: 25, font: fonts.headline, width: headlineWidth)
            titleHeight = max(headlineHeight, SkyGazeAdCardLayout.iconSide)
            bodyHeight = Self.longest(characters: 90, font: fonts.body, width: width)
            advertiserHeight = Self.longest(characters: 25, font: fonts.detail, width: width)
            starsHeight = SkyGazeAdCardLayout.textHeight(
                SkyGazeAdCardLayout.starText(5), font: fonts.detail, width: width
            )
            let callToActionText = Self.longest(
                characters: 15, font: fonts.callToAction, width: width - Self.callToActionPadding.width * 2
            )
            callToActionHeight = max(
                Self.minimumCallToActionHeight, callToActionText + Self.callToActionPadding.height * 2
            )
        }

        /// 公式の「これより短く切ってはいけない字数」の文の高さ（日本語などは半分の字数。高い方に合わせる）
        private static func longest(characters: Int, font: UIFont, width: CGFloat) -> CGFloat {
            let latin = String(repeating: "M", count: characters)
            let japanese = String(repeating: "国", count: (characters + 1) / 2)
            return max(
                SkyGazeAdCardLayout.textHeight(latin, font: font, width: width),
                SkyGazeAdCardLayout.textHeight(japanese, font: font, width: width)
            )
        }
    }
}

// MARK: - 文

/// 広告カードの決まった文
enum SkyGazeAdCardText {
    /// 札（読み上げにも使う）
    static let badge = "広告"
    /// 広告の部品の外のボタン
    static let next = "次の空へ"
}

// MARK: - 色

/// 広告カードの決まった色
enum SkyGazeAdCardColors {
    /// 「広告」の札の紙の色（標準の明るい黄色と同じ値に固定する）。文字は黒
    ///
    /// `systemYellow` は使わない。端末の「コントラストを上げる」がオンだと暗い黄土色に変わり、
    /// 黒い文字との差が、かえって小さくなるため
    static let badge = UIColor(red: 1, green: 204 / 255, blue: 0, alpha: 1)
}
