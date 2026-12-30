//
//  SkyGazeAdCard.swift
//  Soramoyou
//
//  「空を仰ぐ」の広告カード 1 枚に出す材料（文とアイコン）と、広告の中身の組 ⭐️
//
//  画面は SDK の `NativeAd` から文を直に読まず、ここの値を読む。通信しない見本・試験でも、同じ画面に文を出せるようにするため
//  （sky-gaze の design.md「広告カード」）。
//

import GoogleMobileAds
import UIKit

/// 広告カードに出す材料 ⭐️（要件 15 の 21・22）
struct SkyGazeAdAssets {
    /// 見出し（必ず出す）
    let headline: String
    /// 行動ボタンの文（必ず出す）
    let callToAction: String
    /// アイコン（届いたときは必ず出す）
    var icon: UIImage?
    /// 説明文（届いて、入りきるときだけ出す。下の 2 つも同じ）
    var body: String?
    /// 広告主の名前
    var advertiser: String?
    /// 星の数
    var starRating: Double?
}

extension SkyGazeAdAssets {
    /// SDK の広告から材料を取り出す ☁️（空の文字は「届いていない」とみなす）
    init(nativeAd: NativeAd) {
        self.init(
            headline: nativeAd.headline ?? "",
            callToAction: nativeAd.callToAction ?? "",
            icon: nativeAd.icon?.image,
            body: Self.nonEmpty(nativeAd.body),
            advertiser: Self.nonEmpty(nativeAd.advertiser),
            starRating: nativeAd.starRating?.doubleValue
        )
    }

    /// 必ず出す文（見出し・行動ボタン）がそろっているか
    ///
    /// 欠けた広告を出すと、文の無いボタンが押せてしまう。読む所で「読めなかった」に回す（要件 15 の 21）。
    var hasRequiredTexts: Bool {
        [headline, callToAction].allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private static func nonEmpty(_ text: String?) -> String? {
        guard let text, !text.isEmpty else { return nil }
        return text
    }
}

/// 広告カード 1 枚の中身 ⭐️
///
/// `content` をここで強く持つので、画面がこの値を持つ間は、手放した広告の中身も消えない（SkyGazeAdStore の `lingering`）。
struct SkyGazeAdCard {
    /// 広告の中身
    let content: SkyGazeAdContent
    /// 出す材料
    let assets: SkyGazeAdAssets
}
