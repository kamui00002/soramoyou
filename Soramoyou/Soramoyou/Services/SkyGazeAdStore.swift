//
//  SkyGazeAdStore.swift
//  Soramoyou
//
//  「空を仰ぐ」の広告カードの広告を読み、ID で持つ部品 ⭐️
//
//  並び（SkyGazeAdList）は、広告の中身を知らずに ID だけを扱う。中身はここが持ち、画面が ID で引く。
//  AdMob の SDK に触るのは、読む部品（SkyGazeAdMobLoader）だけ。試験では、読む部品と時計を偽物に替える
//  （sky-gaze の design.md「広告カード」）。
//

import Foundation
import GoogleMobileAds

// MARK: - 届いた広告

/// 届いた広告 1 枚 ⭐️
///
/// クラスにしているのは、「画面の入れ物がまだ使っているか」を、参照の有無で分かるようにするため（SkyGazeAdStore の `lingering`）。
@MainActor
final class SkyGazeAdContent {
    /// SDK の広告。通信しない見本・試験では nil
    let nativeAd: NativeAd?

    init(nativeAd: NativeAd?) {
        self.nativeAd = nativeAd
    }
}

// MARK: - 読む部品の口

/// 広告を 1 枚読む部品への口
@MainActor
protocol SkyGazeAdLoading: AnyObject {
    /// 広告を 1 枚読む
    /// - Parameter completion: 終わったら 1 回だけ呼ぶ
    func load(completion: @escaping @MainActor (Result<SkyGazeAdContent, Error>) -> Void)
}

// MARK: - 持つ部品

/// 広告を 1 枚ずつ読み、ID で持つ部品 ⭐️（要件 15 の 13〜16）
@MainActor
final class SkyGazeAdStore: SkyGazeAdSource {
    // MARK: - Properties

    private(set) var isLoading = false

    /// 持っている広告（読めた順）
    private var held: [HeldAd] = []
    /// 手放したが、画面の入れ物がまだ映しているかもしれない広告
    ///
    /// 弱い参照なので、広告を支えるのは入れ物だけになり、入れ物が消えると広告も消える。
    /// 「入れ物が消えた」の知らせを待つ形にしないのは、知らせが抜けると広告が残り続けるため。
    private var lingering: [SkyGazeAdID: WeakContent] = [:]
    private let loader: SkyGazeAdLoading
    /// 今の時刻（試験で進められるように、外から受け取る）
    private let now: @MainActor () -> Date

    // MARK: - Initialization

    init(loader: SkyGazeAdLoading, now: @escaping @MainActor () -> Date = { Date() }) {
        self.loader = loader
        self.now = now
    }

    // MARK: - SkyGazeAdSource

    var loadedAdIDs: [SkyGazeAdID] {
        held.map(\.id)
    }

    var staleAdIDs: Set<SkyGazeAdID> {
        let now = now()
        return Set(held.filter { SkyGazeAdFreshness.isStale(loadedAt: $0.loadedAt, now: now) }.map(\.id))
    }

    func requestAd(completion: @escaping @MainActor (Bool) -> Void) {
        // 頼む側（SkyGazeAdList）も同じことを見ている。ここでも守るのは、2 枚より多く持たないため（要件 15 の 16）。
        // 頼んでいないので、「読めなかった」とは知らせない（知らせると、失敗の数に入ってしまう）
        guard !isLoading, held.count < SkyGazeAdPlanner.maxHeldAds else { return }
        isLoading = true
        loader.load { [weak self] result in
            self?.finishLoading(result, completion: completion)
        }
    }

    func releaseAds(_ ids: Set<SkyGazeAdID>) {
        // もう消えた分の印を片付ける
        lingering = lingering.filter { $0.value.content != nil }
        for ad in held where ids.contains(ad.id) {
            lingering[ad.id] = WeakContent(content: ad.content)
        }
        held.removeAll { ids.contains($0.id) }
    }

    // MARK: - 画面から引く

    /// この ID の広告の中身
    ///
    /// 手放した後も、入れ物が映している間は返す（描き直しで、消える前のカードが空白にならないように）。
    func content(for id: SkyGazeAdID) -> SkyGazeAdContent? {
        held.first { $0.id == id }?.content ?? lingering[id]?.content
    }

    // MARK: - Private Methods

    /// 読み終わった。知らせる前に、`isLoading` を戻し、広告を足し終える（知らせの中で並びを直すため）
    private func finishLoading(
        _ result: Result<SkyGazeAdContent, Error>,
        completion: @MainActor (Bool) -> Void
    ) {
        isLoading = false
        switch result {
        case let .success(content):
            held.append(HeldAd(id: SkyGazeAdID(), content: content, loadedAt: now()))
            completion(true)
        case .failure:
            completion(false)
        }
    }

    /// 持っている広告 1 枚
    private struct HeldAd {
        let id: SkyGazeAdID
        let content: SkyGazeAdContent
        let loadedAt: Date
    }

    /// 弱い参照の入れ物
    private struct WeakContent {
        weak var content: SkyGazeAdContent?
    }
}
