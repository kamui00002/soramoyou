//
//  SkyGazeAdTrialView.swift
//  Soramoyou
//
//  「空を仰ぐ」の縦めくりに、Google のテスト広告を 1 枚だけ載せる試し（sky-gaze 10.2・DEBUG だけ） ⭐️☁️
//
//  確かめたいのは「`SkyGazePager` が入れ物を作り直しても、広告が押せるままか」の 1 点。
//  `SkyGazePager` は、隣を聞かれるたびに新しい入れ物を作り、中身もたびたび描き直す。広告の SDK は
//  「この広告は、このビューに付いている」と覚えるので、新しいビューへ渡し直さないと、見えるのに押せない広告になりうる。
//
//  起動の引数:
//  - `-SkyGazeAdTrial`: この画面を出す
//  - `-SkyGazeAdTrialSkipRebind`: わざと、2 つ目からのビューに広告を渡さない（陽性対照。押しても「押された」が来なくなるはず）
//
//  並び: 空 1〜10 → 広告 → 空 12〜20。空 9 から始める。今の `SkyGazePage` は変えず、広告の場所は決めた ID の投稿で代わりをする。
//
//  判定は見た目でなく、左上の計測（SDK の知らせを数えた物）で行う。UI テスト（SkyGazeAdTrialUITests）が識別子で読む。
//
//  ⚠️ `AdService.initialize()` は呼ばない（その中で ATT の確認が出るため）。SDK をここで直に始める。
//  ⚠️ 広告の ID は Google が公開しているテスト用だけ。本番の ID は書かない。
//  ⚠️ テスト広告を読むので、通信がいる。
//

#if DEBUG
    import AVFoundation
    import GoogleMobileAds
    import SwiftUI
    import UIKit

    // MARK: - 画面

    /// テスト広告 1 枚の試しの画面 ⭐️（DEBUG だけ）
    struct SkyGazeAdTrialView: View {
        // MARK: - Properties

        /// 広告と、SDK の知らせの記録の持ち主
        @StateObject private var model = SkyGazeAdTrialModel()
        /// 今のページ（空 9 から始める。広告の 2 枚手前）
        @State private var currentPage: SkyGazePage? = SkyGazeAdTrialModel.startPage

        // MARK: - Body

        var body: some View {
            ZStack(alignment: .topLeading) {
                Color.black
                    .ignoresSafeArea()

                // 広告は読めてから並べる（空白のページを出さない、という本番の決まりと同じ順）
                if let nativeAd = model.nativeAd {
                    SkyGazePager(
                        pages: model.pages,
                        currentPage: currentPage,
                        onSettle: { currentPage = $0 },
                        content: { page in
                            SkyGazeAdTrialPageContent(
                                page: page,
                                nativeAd: nativeAd,
                                model: model,
                                redrawCount: model.redrawCount
                            )
                        }
                    )
                    .ignoresSafeArea()
                }

                hud
            }
            .task {
                await model.start()
            }
        }

        // MARK: - 計測と操作

        /// 左上の計測と、試しの操作
        private var hud: some View {
            VStack(alignment: .leading, spacing: 2) {
                VStack(alignment: .leading, spacing: 1) {
                    row("page", pageLabel, SkyGazeAdTrialIdentifier.current)
                    row("ad", model.loadState, SkyGazeAdTrialIdentifier.loadState)
                    row("impressions", "\(model.impressionCount)", SkyGazeAdTrialIdentifier.impressions)
                    row("clicks", "\(model.clickCount)", SkyGazeAdTrialIdentifier.clicks)
                    row("views made", "\(model.madeViewCount)", SkyGazeAdTrialIdentifier.madeViews)
                    row("redraws", "\(model.redrawCount)", SkyGazeAdTrialIdentifier.redraws)
                    row("audio", model.audioState, SkyGazeAdTrialIdentifier.audio)
                }
                // 計測の文字は、めくる指と押す指の邪魔をしない
                .allowsHitTesting(false)

                HStack {
                    Button("描き直す") {
                        model.redraw()
                    }
                    .accessibilityIdentifier(SkyGazeAdTrialIdentifier.redrawButton)
                    Button("空を足す") {
                        model.appendSky()
                    }
                    .accessibilityIdentifier(SkyGazeAdTrialIdentifier.appendButton)
                }
                .frame(minHeight: 44)
            }
            .font(.caption2.monospacedDigit())
            .foregroundColor(.white)
            .padding(6)
            .background(Color.black.opacity(0.6))
        }

        /// 計測の 1 行（値だけを読み上げの名前にして、UI テストがそのまま比べられるようにする）
        private func row(_ title: String, _ value: String, _ identifier: String) -> some View {
            Text("\(title): \(value)")
                .accessibilityLabel(value)
                .accessibilityIdentifier(identifier)
        }

        /// 今のページの名前（投稿の ID。広告は ad）
        private var pageLabel: String {
            guard case let .post(id) = currentPage else { return "none" }
            return id
        }
    }

    /// 計測の識別子（UI テストが読む）
    enum SkyGazeAdTrialIdentifier {
        static let current = "SkyGazeAdTrial.current"
        static let loadState = "SkyGazeAdTrial.loadState"
        static let impressions = "SkyGazeAdTrial.impressions"
        static let clicks = "SkyGazeAdTrial.clicks"
        static let madeViews = "SkyGazeAdTrial.madeViews"
        static let redraws = "SkyGazeAdTrial.redraws"
        static let audio = "SkyGazeAdTrial.audio"
        static let redrawButton = "SkyGazeAdTrial.redrawButton"
        static let appendButton = "SkyGazeAdTrial.appendButton"
        /// 広告の行動ボタン
        static let callToAction = "SkyGazeAdTrial.callToAction"
    }

    // MARK: - 1 枚の中身

    /// 空の代わりの色の面か、広告 ⭐️
    private struct SkyGazeAdTrialPageContent: View {
        let page: SkyGazePage
        let nativeAd: NativeAd
        let model: SkyGazeAdTrialModel
        /// 描き直した回数（値が変わると、SwiftUI が中身を作り直しに来る）
        let redrawCount: Int

        var body: some View {
            ZStack {
                (isAd ? Color.indigo : Color.teal)
                    .ignoresSafeArea()
                if isAd {
                    SkyGazeAdTrialNativeAdView(nativeAd: nativeAd, model: model, redrawCount: redrawCount)
                        .padding(.horizontal, 16)
                        // 左上の計測と、画面の下の端を避ける
                        .padding(.top, 200)
                        .padding(.bottom, 80)
                } else {
                    Text(title)
                        .font(.largeTitle)
                        .foregroundColor(.white)
                }
            }
        }

        private var isAd: Bool {
            page == SkyGazeAdTrialModel.adPage
        }

        private var title: String {
            guard case let .post(id) = page else { return "" }
            return id
        }
    }

    // MARK: - 広告のビュー

    /// SDK の `NativeAdView` の包み ⭐️☁️
    ///
    /// 守る順（公式）: 中身を入れ終えてから、最後に `nativeAd` を渡す。
    /// 渡し直しを省くのは、そのビューに同じ広告がもう付いているときだけ。覚えておくのをビューごとにするのは、
    /// 「この広告は渡し済み」と広告の側で覚えると、作り直した新しいビューに渡し忘れるため（それが陽性対照の版）。
    private struct SkyGazeAdTrialNativeAdView: UIViewRepresentable {
        let nativeAd: NativeAd
        let model: SkyGazeAdTrialModel
        let redrawCount: Int

        func makeUIView(context _: Context) -> SkyGazeAdTrialAdView {
            model.recordMadeView()
            return SkyGazeAdTrialAdView()
        }

        func updateUIView(_ view: SkyGazeAdTrialAdView, context _: Context) {
            // このビューに同じ広告が付いていれば、何もしない（描き直しのたびに渡し直さない）
            guard view.nativeAd !== nativeAd else { return }
            view.fill(with: nativeAd)
            guard model.shouldBind() else { return }
            view.nativeAd = nativeAd
        }

        // dismantleUIView で `nativeAd` を nil に戻さない。
        // 古いビューの片付けが新しいビューより後に来ると、新しい方の登録まで外すおそれがあるため
    }

    /// 広告の部品を並べたビュー（試しなので、見た目は必ず出す物だけ）
    private final class SkyGazeAdTrialAdView: NativeAdView {
        private let badge = UILabel()
        private let media = MediaView()
        private let icon = UIImageView()
        private let headline = UILabel()
        private let callToAction = UILabel()

        override init(frame: CGRect) {
            super.init(frame: frame)
            build()
        }

        @available(*, unavailable)
        required init?(coder _: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        /// 広告の中身を入れる（`nativeAd` を渡すのは、呼ぶ側がこの後にする）
        func fill(with nativeAd: NativeAd) {
            media.mediaContent = nativeAd.mediaContent
            headline.text = nativeAd.headline
            icon.image = nativeAd.icon?.image
            icon.isHidden = nativeAd.icon == nil
            callToAction.text = nativeAd.callToAction
        }

        private func build() {
            badge.text = "広告"
            badge.font = .preferredFont(forTextStyle: .caption1)
            badge.textColor = .black
            badge.backgroundColor = .systemYellow
            headline.font = .preferredFont(forTextStyle: .headline)
            headline.textColor = .white
            headline.numberOfLines = 0
            callToAction.font = .preferredFont(forTextStyle: .headline)
            callToAction.textColor = .white
            callToAction.textAlignment = .center
            callToAction.backgroundColor = .systemBlue
            callToAction.accessibilityIdentifier = SkyGazeAdTrialIdentifier.callToAction
            media.contentMode = .scaleAspectFit

            let titleRow = UIStackView(arrangedSubviews: [icon, headline])
            titleRow.spacing = 8
            titleRow.alignment = .center
            let stack = UIStackView(arrangedSubviews: [badge, media, titleRow, callToAction])
            stack.axis = .vertical
            stack.spacing = 12
            stack.translatesAutoresizingMaskIntoConstraints = false
            // 札は文字の幅だけにして、SDK が右上に足す AdChoices の印に重ねない
            stack.alignment = .leading
            addSubview(stack)

            NSLayoutConstraint.activate([
                stack.topAnchor.constraint(equalTo: topAnchor),
                stack.leadingAnchor.constraint(equalTo: leadingAnchor),
                stack.trailingAnchor.constraint(equalTo: trailingAnchor),
                stack.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor),
                media.widthAnchor.constraint(equalTo: stack.widthAnchor),
                // 画像は縦横とも 120pt 以上（公式の決まり）
                media.heightAnchor.constraint(equalToConstant: 200),
                titleRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
                icon.widthAnchor.constraint(equalToConstant: 40),
                icon.heightAnchor.constraint(equalToConstant: 40),
                callToAction.widthAnchor.constraint(equalTo: stack.widthAnchor),
                callToAction.heightAnchor.constraint(equalToConstant: 48),
            ])

            // どのビューがどの材料かを SDK に教える（押せるのは、ここで教えた部品だけになる）
            mediaView = media
            iconView = icon
            headlineView = headline
            callToActionView = callToAction
            // 押すのは SDK が受けるので、部品の側では受けない（公式の決まり）
            callToAction.isUserInteractionEnabled = false
        }
    }

    // MARK: - 広告と記録の持ち主

    /// テスト広告を 1 枚読み、SDK の知らせを数える ⭐️☁️
    @MainActor
    private final class SkyGazeAdTrialModel: NSObject, ObservableObject {
        // MARK: - 並び

        /// Google が公開しているテスト用の広告 ID（ネイティブ）
        private static let testAdUnitID = "ca-app-pub-3940256099942544/3986624511"
        /// 陽性対照の起動の引数
        private static let skipRebindArgument = "-SkyGazeAdTrialSkipRebind"
        /// 広告の場所（今の `SkyGazePage` を変えずに試すため、決めた ID の投稿で代わりをする）
        static let adPage = SkyGazePage.post("ad")
        static let startPage = SkyGazePage.post("sky-9")

        /// 空 1〜10 → 広告 → 空 12〜20
        @Published private(set) var pages: [SkyGazePage] =
            (1 ... 10).map { .post("sky-\($0)") } + [adPage] + (12 ... 20).map { .post("sky-\($0)") }

        // MARK: - 記録

        /// 読めた広告（ここがしっかり持つ。ビューが捨てられても残る）
        @Published private(set) var nativeAd: NativeAd?
        /// waiting／loaded／failed:理由
        @Published private(set) var loadState = "waiting"
        /// SDK の「表示された」の数
        @Published private(set) var impressionCount = 0
        /// SDK の「押された」の数
        @Published private(set) var clickCount = 0
        /// 作った広告のビューの数
        @Published private(set) var madeViewCount = 0
        /// 描き直した回数
        @Published private(set) var redrawCount = 0
        /// 音声の窓口が、SDK を始める前から変わっていなければ same
        @Published private(set) var audioState = "unknown"

        /// 広告を頼む部品（読み終わるまで持っていないと、知らせが来ない）
        private var adLoader: AdLoader?
        /// SDK を始める前の、音声の窓口の設定
        private var audioBefore = ""
        /// どれかのビューに渡したことがあるか（陽性対照だけが使う）
        private var hasBoundOnce = false
        private var hasStarted = false
        private let skipsRebind = ProcessInfo.processInfo.arguments.contains(skipRebindArgument)

        // MARK: - 操作

        /// SDK を始めて、広告を 1 枚頼む
        func start() async {
            guard !hasStarted else { return }
            hasStarted = true
            audioBefore = Self.audioDescription()
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                MobileAds.shared.start { _ in
                    continuation.resume()
                }
            }
            // 広告の先を開く画面には、窓の一番上の画面を渡す（1 枚の入れ物は、めくると捨てられるため）
            let loader = AdLoader(
                adUnitID: Self.testAdUnitID,
                rootViewController: Self.topViewController(),
                adTypes: [.native],
                options: nil
            )
            loader.delegate = self
            adLoader = loader
            loader.load(Request())
        }

        /// 中身を描き直させる
        func redraw() {
            redrawCount += 1
            refreshAudioState()
        }

        /// 並びの最後に空を 1 枚足す（読み足しの代わり。`SkyGazePager` が前後を聞き直す）
        func appendSky() {
            pages.append(.post("sky-\(pages.count + 1)"))
        }

        /// 作ったビューを数える
        ///
        /// 画面の更新の途中で呼ばれるので、数えるのは次の番に回す（途中で状態を変えると、SwiftUI が警告を出すため）
        func recordMadeView() {
            Task { @MainActor in
                self.madeViewCount += 1
            }
        }

        /// 新しいビューに広告を渡すか（陽性対照の版だけ、2 つ目から渡さない）
        func shouldBind() -> Bool {
            if skipsRebind, hasBoundOnce {
                return false
            }
            hasBoundOnce = true
            return true
        }

        // MARK: - Private Methods

        /// 音声の窓口を読み直して、始める前と比べる（読むだけ。設定は変えない）
        private func refreshAudioState() {
            let now = Self.audioDescription()
            audioState = now == audioBefore ? "same" : "changed:\(audioBefore)->\(now)"
        }

        private static func audioDescription() -> String {
            let session = AVAudioSession.sharedInstance()
            return "\(session.category.rawValue)/\(session.mode.rawValue)/\(session.categoryOptions.rawValue)"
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

    // MARK: - SDK の知らせ

    /// SDK は知らせをメインスレッドで呼ぶ。`@preconcurrency` は、もし別のスレッドで呼ばれたら黙って進まず、その場で止める印
    extension SkyGazeAdTrialModel: @preconcurrency AdLoaderDelegate, @preconcurrency NativeAdLoaderDelegate,
        @preconcurrency NativeAdDelegate
    {
        func adLoader(_: AdLoader, didReceive nativeAd: NativeAd) {
            nativeAd.delegate = self
            self.nativeAd = nativeAd
            loadState = "loaded"
            refreshAudioState()
            print("🧪 広告の試し: 読めた 動画=\(nativeAd.mediaContent.hasVideoContent) 見出し=\(nativeAd.headline ?? "なし")")
        }

        func adLoader(_: AdLoader, didFailToReceiveAdWithError error: any Error) {
            // ここで頼み直さない（公式が強く止めている）
            loadState = "failed:\((error as NSError).code)"
            print("🧪 広告の試し: 読めなかった \(error.localizedDescription)")
        }

        func nativeAdDidRecordImpression(_: NativeAd) {
            impressionCount += 1
            refreshAudioState()
            print("🧪 広告の試し: 表示された \(impressionCount) 回目")
        }

        func nativeAdDidRecordClick(_: NativeAd) {
            clickCount += 1
            print("🧪 広告の試し: 押された \(clickCount) 回目")
        }

        func nativeAdWillPresentScreen(_: NativeAd) {
            print("🧪 広告の試し: アプリの中で広告の先を開く")
        }

        func nativeAdDidDismissScreen(_: NativeAd) {
            refreshAudioState()
            print("🧪 広告の試し: 広告の先を閉じた")
        }
    }
#endif
