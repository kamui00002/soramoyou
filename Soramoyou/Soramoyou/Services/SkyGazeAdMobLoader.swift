//
//  SkyGazeAdMobLoader.swift
//  Soramoyou
//
//  「空を仰ぐ」の広告カードの広告を、AdMob から 1 枚読む部品 ⭐️☁️
//
//  ⚠️ `AdService.initialize()` は呼ばない（その中で、追跡の許可（ATT）の確認が出るため。要件 15 の 20）。
//  SDK が始まる前に頼まないことは、「今、出してよいか」の判定の側で守る。
//

import Foundation
import GoogleMobileAds
import UIKit

/// AdMob からネイティブ広告を 1 枚読む ⭐️☁️
@MainActor
final class SkyGazeAdMobLoader: NSObject, SkyGazeAdLoading {
    // MARK: - Properties

    private let adUnitID: String
    /// SDK の読む部品（読み終わるまで持っていないと、知らせが来ない）
    private var adLoader: AdLoader?
    /// 終わったら呼ぶ処理（呼んだら nil＝1 回だけ呼ぶ）
    private var completion: (@MainActor (Result<SkyGazeAdContent, Error>) -> Void)?

    // MARK: - Initialization

    init(adUnitID: String) {
        self.adUnitID = adUnitID
        super.init()
    }

    // MARK: - SkyGazeAdLoading

    func load(completion: @escaping @MainActor (Result<SkyGazeAdContent, Error>) -> Void) {
        self.completion = completion
        // 広告の先を開く画面には、窓の一番上の画面を渡す（めくる 1 枚の入れ物は、離れると捨てられるため）
        let adLoader = AdLoader(
            adUnitID: adUnitID,
            rootViewController: Self.topViewController(),
            adTypes: [.native],
            options: nil
        )
        adLoader.delegate = self
        self.adLoader = adLoader
        adLoader.load(Request())
    }

    // MARK: - Private Methods

    private func finish(_ result: Result<SkyGazeAdContent, Error>) {
        let completion = completion
        self.completion = nil
        completion?(result)
    }

    /// 今の窓の一番上の画面
    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        var top = scenes.flatMap(\.windows).first(where: \.isKeyWindow)?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}

/// 届いた広告に、見出しか行動ボタンの文が無かった（計測の理由は `other` になる）
struct SkyGazeAdMissingTextError: Error {}

// MARK: - SDK の知らせ

/// SDK は知らせをメインスレッドで呼ぶ。`@preconcurrency` は、もし別のスレッドで呼ばれたら黙って進まず、その場で止める印
extension SkyGazeAdMobLoader: @preconcurrency AdLoaderDelegate, @preconcurrency NativeAdLoaderDelegate {
    func adLoader(_: AdLoader, didReceive nativeAd: NativeAd) {
        // 並びに入れてから気づくと空白のページが残るので、ここで落とす
        guard SkyGazeAdAssets(nativeAd: nativeAd).hasRequiredTexts else {
            finish(.failure(SkyGazeAdMissingTextError()))
            return
        }
        finish(.success(SkyGazeAdContent(nativeAd: nativeAd)))
    }

    func adLoader(_: AdLoader, didFailToReceiveAdWithError error: any Error) {
        // ここで頼み直さない（公式が強く止めている）。次に頼む時機は SkyGazeAdList が決める
        finish(.failure(error))
    }
}
