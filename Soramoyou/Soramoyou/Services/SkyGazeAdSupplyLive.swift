//
//  SkyGazeAdSupplyLive.swift
//  Soramoyou
//
//  「空を仰ぐ」の広告カードの、本番の一式を組む所 ⭐️☁️
//
//  広告ユニット ID・「今、出してよいか」・間隔・カードの中身の引き方を、ここ 1 か所でつなぐ。
//  ⚠️ `AdService.initialize()` は呼ばない（その中で、追跡の許可（ATT）の確認が出るため。要件 15 の 20）。始まったかを読むだけ。
//

import Foundation

extension SkyGazeAdSupply {
    /// 本番の一式を作る（作っただけでは通信しない）
    ///
    /// タブの持ち主ごとに 1 つ作る。使い回すと、作り直す前の画面が置いた広告を手放す人がいなくなり、「2 枚まで」の枠が埋まったままになるため。
    /// - Returns: 使う広告ユニット ID が無ければ nil（広告カードを入れない）
    @MainActor
    static func live() -> SkyGazeAdSupply? {
        #if DEBUG
            let isDebugBuild = true
        #else
            let isDebugBuild = false
        #endif
        guard let adUnitID = SkyGazeAdUnit.id(
            isDebugBuild: isDebugBuild,
            productionID: AdService.skyGazeNativeAdUnitID
        ) else { return nil }

        let store = SkyGazeAdStore(loader: SkyGazeAdMobLoader(adUnitID: adUnitID))
        let flags = SkyGazeAdFlags.shared
        let isUITesting = ProcessInfo.processInfo.arguments.contains("UI_TESTING")
        return SkyGazeAdSupply(
            source: store,
            allowsAds: {
                // 止めるフラグは途中で変わるので、判定は聞かれるたびに組む
                let gate = SkyGazeAdGate(
                    isAdsEnabled: AdService.isAdsEnabled,
                    adUnitID: adUnitID,
                    isUITesting: isUITesting,
                    isStoppedRemotely: flags.isStopped,
                    // 広告を出さない人は、今はいない
                    isAdFreeUser: false
                )
                // SDK が始まる前に頼むと「読めなかった」に数えられ、3 回でその巡は出なくなるので、始まるまで頼まない
                return gate.allowsAds && AdService.shared.isInitialized
            },
            spacing: { flags.spacing },
            card: { id in liveCard(id, in: store) },
            events: store.events.eraseToAnyPublisher(),
            stopChanges: flags.stopChanges.eraseToAnyPublisher(),
            reloadFlagsIfNeeded: { flags.reloadIfNeeded() },
            report: { LoggingService.shared.logEvent($0.name, parameters: $0.parameters) }
        )
    }

    /// SDK の広告から、画面に出す中身を作る（見本の「本物のテスト広告」の版も、同じ道を通す）
    @MainActor
    static func liveCard(_ id: SkyGazeAdID, in store: SkyGazeAdStore) -> SkyGazeAdCard? {
        guard let content = store.content(for: id), let nativeAd = content.nativeAd else { return nil }
        return SkyGazeAdCard(content: content, assets: SkyGazeAdAssets(nativeAd: nativeAd))
    }
}
