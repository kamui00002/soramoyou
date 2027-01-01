//
//  SkyGazeAdSampleView.swift
//  Soramoyou
//
//  「空を仰ぐ」の広告カードを、通信しない投稿と偽の広告で試す見本（sky-gaze 10.6・DEBUG だけ） ⭐️
//
//  本物の `SkyGazeView`・`SkyGazeViewModel`・広告を持つ部品（SkyGazeAdStore）を通す。偽物は、投稿の読み先と、広告を読む部品だけ。
//  ふだんは SDK の広告が無い（`nativeAd` は nil）ので、行動ボタンを押しても何も起きず、AdChoices の印も出ない。
//  本物の広告を同じカードに通すのは `-SkyGazeAdSampleLive`（Google のテスト広告を読むので、通信がいる）。
//  ⚠️ どの版でも `AdService.initialize()` は呼ばない（その中で ATT の確認が出るため）。
//
//  起動の引数:
//  - `-SkyGazeAdSample`: この画面を出す（投稿 10 枚の後が広告カード）
//  - `-SkyGazeAdSampleLong`: 広告の文を、切ってはいけない一番長い字数にする
//  - `-SkyGazeAdSampleTabBar`: 下にタブバーの代わりの帯を重ね、その分の空きを渡す
//  - `-SkyGazeAdSampleLive`: 本物の読む部品で、Google のテスト広告を読む
//

#if DEBUG
    import GoogleMobileAds
    import SwiftUI
    import UIKit

    // MARK: - 画面

    /// 広告カードの見本 ⭐️（DEBUG だけ）
    struct SkyGazeAdSampleView: View {
        @StateObject private var viewModel = SkyGazeAdSample.makeViewModel()
        /// 音も通信も無い偽の曲（操作を本番の計測に混ぜない。下の `SkyGazeView` も同じ）
        @StateObject private var sound = SkyGazeSampleSoundMode.silent
            .makeController(catalog: SkyGazeSampleMusicCatalog(mode: .silent))
        @State private var isChromeHidden = false
        /// 広告の部品に、SDK が足したビュー
        @State private var addedViews = "none"
        /// SDK が「押された」と記録した回数
        @State private var tapCount = 0
        /// これまでに見えた、別々の広告の部品の数
        @State private var adViewCount = 0
        @ObservedObject private var reports = SkyGazeAdSample.reports

        /// タブバーの代わりの帯の高さ（安全領域の上から。本物のタブバー 94 と、上へはみ出す投稿ボタン 10 の合計）
        private static let tabBarHeight: CGFloat = 104

        var body: some View {
            SkyGazeView(
                viewModel: viewModel,
                sound: sound,
                isChromeHidden: $isChromeHidden,
                hostCover: .none,
                bottomInset: SkyGazeAdSample.showsTabBar ? Self.tabBarHeight : 0,
                logEvent: { SkyGazeAdSample.reports.recordSession($0, $1) }
            )
            // カードの見た目を画像で見るので、計測は画面に出さず、読み上げの要素だけにする
            .overlay(alignment: .topLeading) {
                marker(pageLabel, SkyGazeAdSampleIdentifier.current)
                marker(isChromeHidden ? "hidden" : "shown", SkyGazeAdSampleIdentifier.chromeHidden)
                marker(soundLabel, SkyGazeAdSampleIdentifier.sound)
                marker(addedViews, SkyGazeAdSampleIdentifier.addedViews)
                marker("\(tapCount)", SkyGazeAdSampleIdentifier.taps)
                marker("\(reports.shownCount)", SkyGazeAdSampleIdentifier.shown)
                marker("\(adViewCount)", SkyGazeAdSampleIdentifier.adViews)
                marker("\(reports.returnCount)", SkyGazeAdSampleIdentifier.returns)
                marker(reports.sessionAdTapped, SkyGazeAdSampleIdentifier.sessionAdTapped)
            }
            // 本物の画面の計測と同じ口で数える
            .onReceive(viewModel.adTaps) { tapCount += 1 }
            .overlay(alignment: .bottom) {
                if SkyGazeAdSample.showsTabBar {
                    Color.gray.opacity(0.6)
                        .frame(height: Self.tabBarHeight)
                        .accessibilityElement()
                        .accessibilityIdentifier(SkyGazeAdSampleIdentifier.tabBar)
                }
            }
            .task {
                SkyGazeSwipeTrace.shared.watch(viewModel)
                // 画面が消えると、待ちが取り消されて終わる
                while !Task.isCancelled {
                    SkyGazeSwipeTrace.shared.attachIfNeeded()
                    addedViews = SkyGazeAdSample.describeAddedViews()
                    adViewCount = SkyGazeAdSample.countAdViews()
                    try? await Task.sleep(nanoseconds: 500_000_000)
                }
            }
            .task {
                if SkyGazeAdSample.isLive {
                    await SkyGazeAdSample.startSDK()
                }
                // 見る人はゲストに固定（端末に残ったログインに左右されないため）
                await viewModel.loadIfNeeded(viewerId: nil)
            }
        }

        /// 音オンか／鳴っているか
        private var soundLabel: String {
            let isPlaying = if case .playing = sound.playerState { true } else { false }
            return "\(sound.isSoundOn ? "on" : "off")/\(isPlaying ? "playing" : "silent")"
        }

        private var pageLabel: String {
            switch viewModel.currentPage {
            case let .post(id): id
            case .ad: "ad"
            case .finished: "finished"
            case .loadFailed: "loadFailed"
            case nil: "none"
            }
        }

        private func marker(_ value: String, _ identifier: String) -> some View {
            Color.clear
                .frame(width: 1, height: 1)
                .contentShape(Rectangle())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(value)
                .accessibilityIdentifier(identifier)
                .allowsHitTesting(false)
        }
    }

    /// 広告カードの見本の計測の識別子（UI テストが読む）
    enum SkyGazeAdSampleIdentifier {
        /// 今のページ（投稿の ID・ad・finished）
        static let current = "SkyGazeAdSample.current"
        /// 空だけ表示か（hidden／shown）
        static let chromeHidden = "SkyGazeAdSample.chromeHidden"
        /// 音（on/playing など）
        static let sound = "SkyGazeAdSample.sound"
        /// 広告の部品に SDK が足したビュー（型と枠。無ければ none）
        static let addedViews = "SkyGazeAdSample.addedViews"
        /// 広告が押された回数
        static let taps = "SkyGazeAdSample.taps"
        /// 計測へ送るはずだった「表示された」の数
        static let shown = "SkyGazeAdSample.shown"
        /// 見えた広告の部品の数（めくって作り直されると増える）
        static let adViews = "SkyGazeAdSample.adViews"
        /// 画面に出た・アプリが前に戻ったときの見直しの回数
        static let returns = "SkyGazeAdSample.returns"
        /// 最後に終わった 1 回のまとめの `ad_tapped`（まだ終わっていなければ none）
        static let sessionAdTapped = "SkyGazeAdSample.sessionAdTapped"
        /// タブバーの代わりの帯
        static let tabBar = "SkyGazeAdSample.tabBar"
    }

    /// 計測へ送るはずだった広告のイベントを数える（送らない）
    @MainActor
    final class SkyGazeAdSampleReports: ObservableObject {
        /// `position` が付いていた「表示された」の数
        @Published private(set) var shownCount = 0
        /// 戻ったときの見直し（フラグの読み直しの口）が呼ばれた回数
        @Published private(set) var returnCount = 0
        /// 最後に終わった 1 回のまとめの `ad_tapped`
        @Published private(set) var sessionAdTapped = "none"

        func recordReturn() {
            returnCount += 1
        }

        func recordSession(_ name: String, _ parameters: [String: Any]) {
            guard name == "sky_gaze_session_ended", let isTapped = parameters["ad_tapped"] as? Bool else { return }
            sessionAdTapped = "\(isTapped)"
        }

        func record(_ event: SkyGazeAnalytics.Event) {
            if event.name == "ad_shown", event.parameters["position"] is Int {
                shownCount += 1
            }
        }
    }

    // MARK: - 偽物

    /// 見本の投稿と、偽の広告
    @MainActor
    enum SkyGazeAdSample {
        private static let longArgument = "-SkyGazeAdSampleLong"

        static let isLive = ProcessInfo.processInfo.arguments.contains("-SkyGazeAdSampleLive")
        /// 計測へ送るはずだった物の数
        static let reports = SkyGazeAdSampleReports()
        static let showsTabBar = ProcessInfo.processInfo.arguments.contains("-SkyGazeAdSampleTabBar")

        /// SDK を直に始める（`AdService` は通さない）
        static func startSDK() async {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                MobileAds.shared.start { _ in
                    continuation.resume()
                }
            }
        }

        /// 窓にある広告の部品（自分で足した部品は 8 つ）に、SDK が足したビューの型・枠と、広告の部品の幅
        static func describeAddedViews() -> String {
            let windows = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
            guard let adView = windows.lazy.compactMap(findAdView).first else { return "none" }
            let added = adView.subviews.dropFirst(8).map { view in
                let frame = view.frame.integral
                return "\(type(of: view)) \(Int(frame.minX)),\(Int(frame.minY)),\(Int(frame.width)),\(Int(frame.height))"
            }
            return added.isEmpty ? "none" : added.joined(separator: "|") + "|width \(Int(adView.bounds.width))"
        }

        /// 前に見えた広告の部品（弱い参照。捨てられた後に同じ番地へ作り直されても、別の物と数えられる）
        private weak static var lastAdView: NativeAdView?
        private static var adViewCount = 0

        /// これまでに見えた、別々の広告の部品の数
        static func countAdViews() -> Int {
            let windows = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
            if let adView = windows.lazy.compactMap(findAdView).first, adView !== lastAdView {
                lastAdView = adView
                adViewCount += 1
            }
            return adViewCount
        }

        private static func findAdView(in view: UIView) -> NativeAdView? {
            (view as? NativeAdView) ?? view.subviews.lazy.compactMap(findAdView).first
        }

        static func makeViewModel() -> SkyGazeViewModel {
            let isLong = ProcessInfo.processInfo.arguments.contains(longArgument)
            let assets = isLong ? longAssets : standardAssets
            let loader: SkyGazeAdLoading = isLive
                ? SkyGazeAdMobLoader(adUnitID: SkyGazeAdUnit.testID)
                : SkyGazeAdSampleLoader()
            let store = SkyGazeAdStore(loader: loader)
            return SkyGazeViewModel(
                firestoreService: SkyGazeSampleFeedService(posts: makePosts()),
                ads: SkyGazeAdSupply(
                    source: store,
                    allowsAds: { true },
                    spacing: { .standard },
                    card: { id in
                        if isLive {
                            return SkyGazeAdSupply.liveCard(id, in: store)
                        }
                        return store.content(for: id).map { SkyGazeAdCard(content: $0, assets: assets) }
                    },
                    events: store.events.eraseToAnyPublisher(),
                    reloadFlagsIfNeeded: { reports.recordReturn() },
                    // 数えるだけで、どこへも送らない（見本の数を本番の計測に混ぜない）
                    report: { reports.record($0) }
                ),
                makeFeed: { service in
                    SkyGazeFeed(firestoreService: service, startID: "0", shuffle: { posts in posts })
                }
            )
        }

        /// ふつうの長さの広告
        static var standardAssets: SkyGazeAdAssets {
            SkyGazeAdAssets(
                headline: "見本の広告の見出し",
                callToAction: "インストール",
                icon: icon,
                body: "これは見本の広告です。実際の広告ではありません。",
                advertiser: "見本の広告主",
                starRating: 4.5
            )
        }

        /// 切ってはいけない一番長い字数の広告（日本語は半分の字数）
        static var longAssets: SkyGazeAdAssets {
            SkyGazeAdAssets(
                headline: String(repeating: "見", count: 13),
                callToAction: String(repeating: "押", count: 8),
                icon: icon,
                body: String(repeating: "説", count: 45),
                advertiser: String(repeating: "主", count: 13),
                starRating: 4.5
            )
        }

        private static var icon: UIImage {
            let size = CGSize(width: 80, height: 80)
            return UIGraphicsImageRenderer(size: size).image { context in
                UIColor.systemTeal.setFill()
                context.fill(CGRect(origin: .zero, size: size))
            }
        }

        /// 見本の投稿 30 枚（広告のすぐ前の 10 枚目だけに曲を付ける。写真の URL は空＝通信しない。「写真を読み込めませんでした」が出る）
        private static func makePosts() -> [Post] {
            (1 ... 30).map { number in
                Post(
                    id: String(format: "ad-sample-%02d", number),
                    userId: "sample",
                    images: [ImageInfo(url: "", width: 1000, height: 1000, order: 0)],
                    musicTrackId: number == 10 ? SkyGazeSampleMusicCatalog.firstTrackID : nil,
                    skyColors: ["#1E88E5", "#0D47A1"],
                    timeOfDay: .evening,
                    skyType: .sunset
                )
            }
        }
    }

    /// すぐに読める、偽の広告の読む部品（通信しない）
    @MainActor
    private final class SkyGazeAdSampleLoader: SkyGazeAdLoading {
        func load(completion: @escaping @MainActor (Result<SkyGazeAdContent, Error>) -> Void) {
            // 本物と同じく、頼んだ処理の後で知らせる
            Task { @MainActor in
                completion(.success(SkyGazeAdContent(nativeAd: nil)))
            }
        }
    }
#endif
