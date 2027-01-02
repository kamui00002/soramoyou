//
//  SkyGazeAdCardTests.swift
//  SoramoyouTests
//
//  「空を仰ぐ」の広告カードの置き場所（純関数 `SkyGazeAdCardLayout`）と、空だけ表示・読み上げの広告の分の試験 ⭐️（sky-gaze 10.6）
//

@testable import Soramoyou
import UIKit
import XCTest

final class SkyGazeAdCardTests: XCTestCase {
    // MARK: - 見本

    /// 広告の部品に使える大きさ（おおよその値。iPhone SE の縦・iPhone 17 Pro の縦・iPad の縦）
    ///
    /// SE の高さ = 667 − 上 20 − タブバーなど 104 − 板の余白 24 − 「次の空へ」との間 16 − 「次の空へ」（一番大きい文字で約 55）
    private let portraitSizes = [
        CGSize(width: 319, height: 448),
        CGSize(width: 346, height: 640),
        CGSize(width: 764, height: 940),
    ]
    /// iPhone SE の横向き（「次の空へ」を右に置いた残り。高さ = 375 − タブバーなど 104 − 板の余白 24）
    private let landscapeSize = CGSize(width: 440, height: 247)
    private let categories: [UIContentSizeCategory] = [.large, .accessibilityExtraExtraExtraLarge]

    private func makeAssets(headline: Int = 13, callToAction: Int = 8, hasOptional: Bool = true) -> SkyGazeAdAssets {
        SkyGazeAdAssets(
            headline: String(repeating: "見", count: headline),
            callToAction: String(repeating: "押", count: callToAction),
            icon: UIImage(),
            body: hasOptional ? String(repeating: "説", count: 45) : nil,
            advertiser: hasOptional ? String(repeating: "主", count: 13) : nil,
            starRating: hasOptional ? 4.5 : nil
        )
    }

    private func visibleFrames(_ layout: SkyGazeAdCardLayout) -> [CGRect] {
        [layout.badge, layout.media, layout.headline, layout.callToAction]
            + [layout.icon, layout.body, layout.advertiser, layout.stars].compactMap { $0 }
    }

    /// 重ならず、全体の枠と使える大きさの中に収まる
    private func assertFits(
        _ layout: SkyGazeAdCardLayout, in available: CGSize, _ message: String, line: UInt = #line
    ) {
        let frames = visibleFrames(layout)
        let bounds = CGRect(origin: .zero, size: layout.size).insetBy(dx: -0.01, dy: -0.01)
        for (index, frame) in frames.enumerated() {
            XCTAssertTrue(bounds.contains(frame), "\(message): 全体からはみ出した \(frame)", line: line)
            for other in frames[(index + 1)...] {
                XCTAssertFalse(
                    frame.insetBy(dx: 0.01, dy: 0.01).intersects(other), "\(message): 重なった \(frame) \(other)", line: line
                )
            }
        }
        XCTAssertLessThanOrEqual(layout.size.height, available.height + 0.01, "\(message): 使える高さを越えた", line: line)
        XCTAssertLessThanOrEqual(layout.size.width, available.width + 0.01, "\(message): 使える幅を越えた", line: line)
    }

    // MARK: - 置き場所

    func testRequiredPartsFitInPortrait() {
        for size in portraitSizes {
            for category in categories {
                let fonts = SkyGazeAdCardFonts(category: category)
                XCTAssertEqual(SkyGazeAdCardLayout.arrangement(available: size, fonts: fonts), .stacked)
                let layout = SkyGazeAdCardLayout.make(
                    available: size, arrangement: .stacked, assets: makeAssets(), fonts: fonts
                )
                assertFits(layout, in: size, "\(size) \(category.rawValue)")
                XCTAssertGreaterThanOrEqual(layout.media.width, 120)
                XCTAssertGreaterThanOrEqual(layout.media.height, 120)
            }
        }
    }

    func testRequiredPartsFitInLandscape() {
        for category in categories {
            let fonts = SkyGazeAdCardFonts(category: category)
            XCTAssertEqual(SkyGazeAdCardLayout.arrangement(available: landscapeSize, fonts: fonts), .sideBySide)
            let layout = SkyGazeAdCardLayout.make(
                available: landscapeSize, arrangement: .sideBySide, assets: makeAssets(), fonts: fonts
            )
            assertFits(layout, in: landscapeSize, category.rawValue)
            XCTAssertGreaterThanOrEqual(layout.media.width, 120)
            XCTAssertGreaterThanOrEqual(layout.media.height, 120)
        }
    }

    /// 画面表示を拡大した iPhone SE（320×568）で、文字が最大でも、必ず出す物が重ならず、使える高さに収まる（要件 15 の 29）
    func testRequiredPartsFitOnTheNarrowestScreen() {
        let cases: [(CGSize, SkyGazeAdCardLayout.Arrangement)] = [
            // 横 = 568 − 左右の空き 56 − 「次の空へ」と間 約 171。高さ = 320 − タブバーなど 104 − 板の余白 24
            (CGSize(width: 341, height: 192), .sideBySide),
            // 横 = 320 − 56。高さ = 568 − 上 20 − 104 − 24 − 間 16 − 「次の空へ」約 55
            (CGSize(width: 264, height: 349), .stacked),
        ]
        var latin = makeAssets(hasOptional: false)
        latin = SkyGazeAdAssets(
            headline: String(repeating: "M", count: 25), callToAction: String(repeating: "M", count: 15), icon: latin.icon
        )
        for (size, arrangement) in cases {
            for category in categories {
                for assets in [makeAssets(), latin] {
                    let fonts = SkyGazeAdCardLayout.fittingFonts(
                        available: size, arrangement: arrangement, assets: assets, category: category
                    )
                    let layout = SkyGazeAdCardLayout.make(
                        available: size, arrangement: arrangement, assets: assets, fonts: fonts
                    )
                    assertFits(layout, in: size, "\(size) \(category.rawValue) \(assets.headline.prefix(1))")
                }
            }
        }
    }

    /// 入りきる画面では、利用者の文字の大きさのまま（下げない）
    func testFontsAreNotReducedWhenPartsFit() {
        for size in portraitSizes {
            for category in categories {
                let fonts = SkyGazeAdCardLayout.fittingFonts(
                    available: size, arrangement: .stacked, assets: makeAssets(), category: category
                )
                XCTAssertEqual(fonts.headline.pointSize, SkyGazeAdCardFonts(category: category).headline.pointSize)
            }
        }
    }

    /// 見出しか行動ボタンの文が無い広告は使わない（要件 15 の 21）
    func testAdWithoutRequiredTextsIsNotUsable() {
        XCTAssertTrue(SkyGazeAdAssets(headline: "見", callToAction: "押").hasRequiredTexts)
        for blank in ["", " \n"] {
            XCTAssertFalse(SkyGazeAdAssets(headline: blank, callToAction: "押").hasRequiredTexts)
            XCTAssertFalse(SkyGazeAdAssets(headline: "見", callToAction: blank).hasRequiredTexts)
        }
        XCTAssertEqual(SkyGazeAdLoadFailure(error: SkyGazeAdMissingTextError()), .other)
    }

    /// 枠に端数があると、画面に置くときの丸めで、部品が広告の枠から 1px 未満はみ出すことがある
    /// （2026-12-30 に、公式の検査が「部品が広告の枠の外」と警告した）
    func testFramesAreWholeNumbersAndStayInside() {
        let cases: [(CGSize, SkyGazeAdCardLayout.Arrangement)] = portraitSizes.map { ($0, .stacked) } + [
            (CGSize(width: 346.5, height: 640.3), .stacked),
            (landscapeSize, .sideBySide),
            (CGSize(width: 441, height: 247.5), .sideBySide),
        ]
        for (size, arrangement) in cases {
            for category in categories {
                let layout = SkyGazeAdCardLayout.make(
                    available: size,
                    arrangement: arrangement,
                    assets: makeAssets(),
                    fonts: SkyGazeAdCardFonts(category: category)
                )
                let bounds = CGRect(origin: .zero, size: layout.size)
                for frame in visibleFrames(layout) + [bounds] {
                    XCTAssertEqual(frame, frame.integral, "\(size) \(category.rawValue): 端数がある")
                    // 遊びを付けずに見る
                    XCTAssertTrue(bounds.contains(frame), "\(size) \(category.rawValue): はみ出した \(frame)")
                }
            }
        }
    }

    func testMediaSizeIsTheSameForEveryAd() {
        let fonts = SkyGazeAdCardFonts(category: .large)
        for size in portraitSizes {
            let long = SkyGazeAdCardLayout.make(
                available: size, arrangement: .stacked, assets: makeAssets(), fonts: fonts
            )
            let short = SkyGazeAdCardLayout.make(
                available: size,
                arrangement: .stacked,
                assets: SkyGazeAdAssets(headline: "見", callToAction: "押"),
                fonts: fonts
            )
            XCTAssertEqual(long.media, short.media)
        }
    }

    func testHeadlineAndCallToActionAreNotCutWithinTheOfficialLength() {
        for size in portraitSizes {
            for category in categories {
                let fonts = SkyGazeAdCardFonts(category: category)
                let assets = makeAssets()
                let layout = SkyGazeAdCardLayout.make(
                    available: size, arrangement: .stacked, assets: assets, fonts: fonts
                )
                XCTAssertGreaterThanOrEqual(
                    layout.headline.height,
                    SkyGazeAdCardLayout.textHeight(assets.headline, font: fonts.headline, width: layout.headline.width)
                )
                XCTAssertGreaterThanOrEqual(
                    layout.callToAction.height,
                    SkyGazeAdCardLayout.textHeight(
                        assets.callToAction, font: fonts.callToAction, width: layout.callToAction.width - 32
                    )
                )
            }
        }
    }

    func testOptionalPartsAreHiddenFromStarsThenAdvertiserThenBody() {
        let fonts = SkyGazeAdCardFonts(category: .large)
        var shown: [Int] = []
        // 高さを少しずつ減らし、出ている物の組が「全部 → 星が消える → 広告主も消える → 説明文も消える」の順だけになること
        for height in stride(from: CGFloat(640), through: 300, by: -2) {
            let layout = SkyGazeAdCardLayout.make(
                available: CGSize(width: 346, height: height), arrangement: .stacked, assets: makeAssets(), fonts: fonts
            )
            let parts = [layout.body != nil, layout.advertiser != nil, layout.stars != nil]
            let count = parts.filter { $0 }.count
            XCTAssertEqual(parts, (0 ..< 3).map { $0 < count }, "高さ \(height)")
            if shown.last != count {
                shown.append(count)
            }
        }
        XCTAssertEqual(shown, [3, 2, 1, 0])
    }

    func testMissingPartsHaveNoFrame() {
        let layout = SkyGazeAdCardLayout.make(
            available: portraitSizes[1],
            arrangement: .stacked,
            assets: SkyGazeAdAssets(headline: "見出し", callToAction: "開く"),
            fonts: SkyGazeAdCardFonts(category: .large)
        )
        XCTAssertNil(layout.icon)
        XCTAssertNil(layout.body)
        XCTAssertNil(layout.advertiser)
        XCTAssertNil(layout.stars)
        // アイコンが無ければ、見出しは左端から
        XCTAssertEqual(layout.headline.minX, 0)
    }

    func testTopRightIsLeftForAdChoices() {
        for category in categories {
            let layout = SkyGazeAdCardLayout.make(
                available: portraitSizes[0],
                arrangement: .stacked,
                assets: makeAssets(),
                fonts: SkyGazeAdCardFonts(category: category)
            )
            let space = CGRect(x: layout.size.width - 44, y: 0, width: 44, height: 24)
            for frame in visibleFrames(layout) {
                XCTAssertFalse(frame.intersects(space), "AdChoices の場所に重なった \(frame)")
            }
            // 札の段が印より低くなると、画像が印のすぐ下に詰まる
            XCTAssertGreaterThanOrEqual(layout.media.minY, space.maxY + SkyGazeAdCardLayout.spacing)
        }
    }

    func testMediaIsNeverSmallerThanTheOfficialMinimum() {
        // 縮めきった高さ。ここより低くなっても、画像は下限で止まり、ほかの必ず出す物も収まる
        let size = CGSize(width: 346, height: 320)
        let layout = SkyGazeAdCardLayout.make(
            available: size, arrangement: .stacked, assets: makeAssets(), fonts: SkyGazeAdCardFonts(category: .large)
        )
        XCTAssertEqual(layout.media.height, 120)
        assertFits(layout, in: size, "下限")
    }

    func testTextSizeStopsAtTheUpperLimit() {
        let limit = SkyGazeAdCardFonts(category: .accessibilityMedium)
        let largest = SkyGazeAdCardFonts(category: .accessibilityExtraExtraExtraLarge)
        XCTAssertEqual(largest.headline.pointSize, limit.headline.pointSize)
        XCTAssertGreaterThan(limit.headline.pointSize, SkyGazeAdCardFonts(category: .large).headline.pointSize)
    }

    // MARK: - 札の色

    /// 「広告」の札は、端末の「コントラストを上げる」やダークモードでも、黒い文字がはっきり読める明るい色のまま
    func testBadgeStaysBrightInEveryAppearance() {
        for style in [UIUserInterfaceStyle.light, .dark] {
            for contrast in [UIAccessibilityContrast.normal, .high] {
                let traits = UITraitCollection { mutableTraits in
                    mutableTraits.userInterfaceStyle = style
                    mutableTraits.accessibilityContrast = contrast
                }
                let color = SkyGazeAdCardColors.badge.resolvedColor(with: traits)
                // 黒との差（WCAG のコントラスト比）。7 は、小さな文字でも読みやすい目安（AAA）
                let ratio = (relativeLuminance(of: color) + 0.05) / 0.05
                XCTAssertGreaterThanOrEqual(ratio, 7, "見た目 \(style.rawValue)・コントラスト \(contrast.rawValue)")
            }
        }
    }

    /// 色の明るさ（WCAG の相対輝度。黒が 0・白が 1）
    private func relativeLuminance(of color: UIColor) -> CGFloat {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        XCTAssertTrue(color.getRed(&red, green: &green, blue: &blue, alpha: nil), "前提: 色の値を読める")
        let linear = [red, green, blue].map { value in
            value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
    }

    // MARK: - 空だけ表示

    func testAdPageKeepsTheCleanView() {
        let kind = SkyGazeChromePageKind.make(.ad(headline: nil))
        XCTAssertEqual(kind, .ad)
        XCTAssertTrue(SkyGazeChromeRule.isHidden(after: .pageChanged(kind), wasHidden: true))
        XCTAssertFalse(SkyGazeChromeRule.isHidden(after: .pageChanged(kind), wasHidden: false))
    }

    func testTappingTheAdPageDoesNotToggleTheCleanView() {
        for wasHidden in [true, false] {
            XCTAssertEqual(
                SkyGazeChromeRule.isHidden(after: .tap(pageKind: .ad, isVoiceOverRunning: false), wasHidden: wasHidden),
                wasHidden
            )
        }
    }

    // MARK: - 読み上げ

    func testAnnouncementStartsWithAdLabel() {
        let content = SkyGazeViewPageContent.make(page: .ad(SkyGazeAdID()), post: nil, adHeadline: "見本の見出し")
        XCTAssertEqual(
            SkyGazeVoiceOverRule.announcement(for: content, author: nil, viewerId: nil), "広告、見本の見出し"
        )
        // 見出しが引けなくても、広告だとは読む
        let withoutHeadline = SkyGazeViewPageContent.make(page: .ad(SkyGazeAdID()), post: nil)
        XCTAssertEqual(SkyGazeVoiceOverRule.announcement(for: withoutHeadline, author: nil, viewerId: nil), "広告")
    }
}
