//
//  SkyGazeScreenSampleView.swift
//  Soramoyou
//
//  「空を仰ぐ」の本物の画面（`SkyGazeView`）を、手元の Firebase Emulator の投稿で通しで動かす持ち手（sky-gaze 5.4・DEBUG だけ） ⭐️
//
//  起動の引数 `-SkyGazeScreen` のときだけ、ContentView の代わりに出る（SoramoyouApp.swift の `SkyGazePreviewSwitch`）。
//  色の見本（`-SkyGazePreview`）・写真の見本（`-SkyGazePhotoSample`）とは別の画面で、あちらは変えない。
//
//  守ること:
//  - 見る人はゲストに固定する（`loadIfNeeded(viewerId: nil)`）。端末に残ったログインに左右されないため
//  - Emulator に繋がっていない（`FirebaseEmulatorSwitch.isActive` が false）ときは、VM を作らず、読ませずに
//    「Emulator に繋がっていません」とだけ出して止まる（手で起動して本番を読むのを防ぐ）
//  - 投稿は本物の読み方（`SkyGazeViewModel` → `SkyGazeFeed` → Firestore）で読み、写真は本物の道（URL → `KFImage.post`）で読む。
//    Emulator に投稿と写真を置くのは、UI テストの下ごしらえ（`UITestEmulatorSeeder.resetAndSeedSkyGaze`）
//
//  左下の小さい文字が計測。UI テスト（SkyGazeScreenUITests）は、ここを識別子（SkyGazeScreenSample.*）で読む。
//  - current: 今のページ（投稿の ID・finished・loadFailed。無ければ none）
//  - index: 今のページが並びの何番目か（0 始まり。無ければ -1）
//  - pageCount: 並びのページの数（1 巡した・続きを読めない、の印のページも数える）
//  - phase: 画面全体の状態（loading・ready・empty・failed）
//  - next: 今のページの次の 2 ページ（カンマ区切り。無ければ none）。先読みの決まりの定数は使わず、ここで 2 と数える
//    （試験が「先読みの数」と比べる物差しなので、決まりの側と同じ定数を使うと、決まりが変わっても一緒に動いてしまうため）
//  - prefetchCount・prefetchURLs: 先読みの部品が今持っている URL の数と一覧（`SkyGazePhotoPrefetcherDiagnostics`。一覧は空白区切り・無ければ none）
//  - prefetchFinished: そのうち読み終えた数（試験が、遅れて届く先読みがキャッシュへ入り終わるのを待ってから、キャッシュを空にするため）
//  - memoryRaw・memoryCleared: 「キャッシュを空に」を押した回数と、そのときのアプリのメモリ（MB。`task_vm_info` の `phys_footprint`）。
//    memoryRaw は空にする直前、memoryCleared は空にして 1 秒待った後。"回数:MB" の形にし、試験は回数で古い値を読んでいないことを確かめる
//  - around: 今のページと前後 2 ページずつ（5 ページ）の、投稿の写真の枚数と 1 枚目の大きさ（"枚数:幅x高さ" のカンマ区切り。
//    投稿でないページは finished・loadFailed、並びの外は none、投稿が引けなければ missing）。
//    メモリを測る位置の前後が、本当に同じ形の投稿だったかを試験が確かめる（形が違えば、木に載る写真の量が違って比べにならないため）
//  - screen: 本物の画面を木に置いているか（attached・detached）
//
//  ボタン（計測の下）:
//  - キャッシュを空に: Kingfisher のメモリのキャッシュを空にする（ディスクは消さない）。その前後のメモリを測る
//  - 画面を外す／画面を戻す: 本物の画面を木から外す・戻す（外すと先読みの部品の `stopAll()` が呼ばれることを、計測の数で見る。
//    外した状態でメモリを測ると「画面の外に残り続ける分」の参考になる。VM は持ち手が持つので、戻すと同じ位置から出る）
//
//  ほかの起動の引数:
//  - `-SkyGazeScreenFixedOrder`: 読む順を固定する（ID の昇順に、1 ページの中も並べ替えずに読む）。
//    100 枚の通しで、メモリを測る位置の前後に毎回同じ形の投稿を並べるため（sky-gaze 5.4 の ④・指揮の決定 (A)）。
//    付けないときは、本番と同じランダムな読み方のまま
//

#if DEBUG
    import Darwin
    import Kingfisher
    import SwiftUI

    // MARK: - 入口

    /// 本物の画面の通しの持ち手 ⭐️（DEBUG だけ）
    ///
    /// Emulator に繋がっていなければ、中身（VM と画面）を作らない。
    struct SkyGazeScreenSampleView: View {
        var body: some View {
            if FirebaseEmulatorSwitch.isActive {
                SkyGazeScreenSampleContent()
            } else {
                // 本番を読まないよう、ここで止まる（VM も作らない＝通信の部品にも触らない）
                ZStack {
                    Color.black
                        .ignoresSafeArea()
                    Text("Emulator に繋がっていません")
                        .font(.callout.weight(.semibold))
                        .foregroundColor(.white)
                        .accessibilityIdentifier(SkyGazeScreenSampleIdentifier.notConnected)
                }
            }
        }
    }

    // MARK: - 識別子

    /// 持ち手の識別子（UI テストが読む）
    enum SkyGazeScreenSampleIdentifier {
        /// 計測・ボタンの識別子の頭
        static let prefix = "SkyGazeScreenSample."
        /// 「Emulator に繋がっていません」
        static let notConnected = "SkyGazeScreenSample.notConnected"
    }

    // MARK: - 中身

    /// Emulator に繋がっているときの中身（VM・本物の画面・計測）
    private struct SkyGazeScreenSampleContent: View {
        // MARK: - Constants

        /// 読む順を固定する起動の引数（ファイルの冒頭の説明）
        static let fixedOrderArgument = "-SkyGazeScreenFixedOrder"
        /// 読む順を固定するときの始まりの位置
        ///
        /// 前半は「この ID 以上」なので、どの ID よりも小さい値にすると、全部の投稿が前半に入り、ID の昇順に読む（後半は空）。
        /// 投稿の ID は英数字で始まる（本番は大文字の UUID・UI テストの種は 16 進の 2 文字）ので、"0" はどれより小さいか同じ。
        /// 空の文字は Firestore の文書の ID として使えないので使わない。
        static let fixedOrderStartID = "0"

        // MARK: - Properties

        /// 並び・今のページ・読み込みの状態（PR 5 ではタブの側が持つものを、ここで持つ）
        @StateObject private var viewModel: SkyGazeViewModel
        /// 音オン・オフと、いつ鳴らすかを決める部品（sky-gaze 7.3。PR 5 ではタブの側が持つものを、ここで持つ）
        /// 見本の操作を、本番の計測に混ぜない（logEvent は何もしない。下の `SkyGazeView` も同じ）
        @StateObject private var sound = SkyGazeSoundController(logEvent: { _, _ in })
        /// メモリの計測
        @StateObject private var meter = SkyGazeScreenSampleMeter()
        /// 本物の画面を木に置いているか（「画面を外す／画面を戻す」で切り替える）
        @State private var isScreenAttached = true
        /// 空だけ表示か（sky-gaze 6.2。本番ではタブの側が持つものを、ここで持つ。本物のタブバーの代わりに計測の「空だけ」で出す）
        @State private var isChromeHidden = false

        // MARK: - Initialization

        /// 初期化（起動の引数で、読む順を固定するかを決める）
        /// - Parameter arguments: 起動の引数
        init(arguments: [String] = ProcessInfo.processInfo.arguments) {
            // 固定するときだけ、始まりの位置と並べ替え（並べ替えない）を決めた順番を作らせる。
            // VM と SkyGazeFeed は変えず、VM の既存の口（makeFeed）に渡すだけ。固定しないときは nil（本番と同じランダムな読み方）
            var fixedOrderFeed: (@MainActor (FirestoreServiceProtocol) -> SkyGazeFeed)?
            if arguments.contains(Self.fixedOrderArgument) {
                let startID = Self.fixedOrderStartID
                fixedOrderFeed = { service in
                    SkyGazeFeed(firestoreService: service, startID: startID, shuffle: { posts in posts })
                }
            }
            let makeFeed = fixedOrderFeed
            _viewModel = StateObject(wrappedValue: SkyGazeViewModel(makeFeed: makeFeed))
        }

        // MARK: - Body

        var body: some View {
            // 計測の文字は左下（画面の上の段に出る、複数枚の投稿のドットに重ねないため）
            ZStack(alignment: .bottomLeading) {
                if isScreenAttached {
                    // 見本には全面の画面を重ねるタブもタブバーも無いので、hostCover は .none・下の空きは 0（8.1）
                    SkyGazeView(
                        viewModel: viewModel,
                        sound: sound,
                        isChromeHidden: $isChromeHidden,
                        hostCover: .none,
                        bottomInset: 0,
                        logEvent: { _, _ in }
                    )
                } else {
                    // 外した後の地（何も読まない）
                    Color.black
                        .ignoresSafeArea()
                }

                SkyGazeScreenSampleHUD(
                    viewModel: viewModel,
                    meter: meter,
                    isScreenAttached: $isScreenAttached,
                    isChromeHidden: isChromeHidden
                )
            }
            .task {
                // 見る人はゲストに固定（viewerId は nil）。いいね・お気に入りの状態は読まない（ゲストでは VM も呼ばない）
                await viewModel.loadIfNeeded(viewerId: nil)
            }
        }
    }

    // MARK: - メモリの計測

    /// 「キャッシュを空に」と、その前後のアプリのメモリの計測 ⭐️（DEBUG だけ）
    @MainActor
    private final class SkyGazeScreenSampleMeter: ObservableObject {
        // MARK: - Constants

        /// 空にしてからメモリを測るまで待つ時間（1 秒。解放が落ち着くのを待つ）
        static let settleNanoseconds: UInt64 = 1_000_000_000

        // MARK: - Properties

        /// 空にする直前のメモリ（"押した回数:MB"。まだ押していなければ "0:-"）
        @Published private(set) var rawText = "0:-"
        /// 空にして待った後のメモリ（"押した回数:MB"。まだ測っていなければ "0:-"）
        @Published private(set) var clearedText = "0:-"
        /// 「キャッシュを空に」を押した回数
        private var pressCount = 0

        // MARK: - Methods

        /// 今のメモリを測り、Kingfisher のメモリのキャッシュを空にし、待ってからもう一度測る
        ///
        /// 空にするのはメモリのキャッシュだけ（ディスクは消さない）。標準のキャッシュ（URL で読む公開の写真の置き場）と、
        /// 公開以外の写真の専用のキャッシュ（`PostStorageImageCache.shared`）の 2 つ。画面の木に載っている写真は、ここでは消えない。
        func clearCacheAndMeasure() {
            pressCount += 1
            let number = pressCount
            // 空にする前（生の数。記録だけ）
            rawText = "\(number):\(Self.footprintText())"
            ImageCache.default.clearMemoryCache()
            PostStorageImageCache.shared.clearMemoryCache()
            Task { [weak self] in
                do {
                    try await Task.sleep(nanoseconds: Self.settleNanoseconds)
                } catch {
                    // 取り消された（持ち手が消えた）。測らない
                    return
                }
                guard let self else { return }
                self.clearedText = "\(number):\(Self.footprintText())"
            }
        }

        /// 今のアプリのメモリの文字（MB・小数 1 桁。測れなければ "unknown"）
        private static func footprintText() -> String {
            guard let megabytes = footprintMegabytes() else { return "unknown" }
            return String(format: "%.1f", megabytes)
        }

        /// 今のアプリのメモリ（MB）。`task_vm_info` の `phys_footprint`（Xcode のメモリの表示と同じ物差し）
        /// - Returns: MB。読めなければ nil（ログに残す）
        private static func footprintMegabytes() -> Double? {
            var info = task_vm_info_data_t()
            var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
            let result = withUnsafeMutablePointer(to: &info) { pointer in
                pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { reboundPointer in
                    task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), reboundPointer, &count)
                }
            }
            guard result == KERN_SUCCESS else {
                print("⚠️ SkyGazeScreenSampleMeter: task_info が失敗した（\(result)）")
                return nil
            }
            return Double(info.phys_footprint) / 1_048_576
        }
    }

    // MARK: - 計測の表示

    /// 左下の計測の表示とボタン（値ごとに識別子を付け、値の文字だけを読めるようにする）
    private struct SkyGazeScreenSampleHUD: View {
        // MARK: - Constants

        /// 「次」に出すページの数（先読みの決まりの定数は使わない。ファイルの冒頭の説明）
        private static let nextPageCount = 2
        /// 「前後」に出す、今のページの前と後ろのページの数（それぞれ 2。メモリを測る位置の前後の形を確かめる範囲）
        private static let aroundPageCount = 2

        // MARK: - Properties

        @ObservedObject var viewModel: SkyGazeViewModel
        @ObservedObject var meter: SkyGazeScreenSampleMeter
        @Binding var isScreenAttached: Bool
        /// 空だけ表示か（sky-gaze 6.2。本物のタブバーの代わりの目印として「空だけ」の行に出す）
        let isChromeHidden: Bool
        /// 先読みの部品が持っている URL（`SkyGazePhotoPrefetcherDiagnostics` の写し。知らせが来るたびに写す）
        @State private var prefetchURLs: [URL] = SkyGazePhotoPrefetcherDiagnostics.heldURLs
        /// そのうち、読み終えた先読みの数（同じく写し）
        @State private var prefetchFinishedCount: Int = SkyGazePhotoPrefetcherDiagnostics.finishedCount

        // MARK: - Body

        var body: some View {
            VStack(alignment: .leading, spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    row("今", Self.label(of: viewModel.currentPage), key: "current")
                    row("位置", "\(currentIndex)", key: "index")
                    row("ページの数", "\(viewModel.pages.count)", key: "pageCount")
                    row("状態", phaseLabel, key: "phase")
                    row("次", nextLabel, key: "next")
                    row("先読み", "\(prefetchURLs.count)", key: "prefetchCount")
                    row("読み終えた先読み", "\(prefetchFinishedCount)", key: "prefetchFinished")
                    row("空にする前", meter.rawText, key: "memoryRaw")
                    row("空にした後", meter.clearedText, key: "memoryCleared")
                    row("前後", aroundLabel, key: "around")
                    row("画面", isScreenAttached ? "attached" : "detached", key: "screen")
                    row("空だけ", isChromeHidden ? "hidden" : "shown", key: "chromeHidden")
                    // 先読みの URL の一覧は長いので画面には出さず、読み上げの要素だけにする
                    // （形は接続先の目印 `FirebaseConnectionMarker` と同じ。UI テストから要素として見えている実績のある形）
                    Color.clear
                        .frame(width: 1, height: 1)
                        .contentShape(Rectangle())
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(prefetchURLsText)
                        .accessibilityIdentifier("\(SkyGazeScreenSampleIdentifier.prefix)prefetchURLs")
                        .allowsHitTesting(false)
                }
                .font(.caption2.monospacedDigit())
                .foregroundColor(.white)
                // 計測の文字は払いの邪魔をしない（読み上げの要素としては残るので、UI テストから読める）
                .allowsHitTesting(false)

                HStack(spacing: 8) {
                    button("キャッシュを空に", key: "clearCacheButton") {
                        meter.clearCacheAndMeasure()
                    }
                    // 外す・戻すを行き来できる 1 つのボタン（今の状態は計測の「画面」で読む）
                    button(isScreenAttached ? "画面を外す" : "画面を戻す", key: "screenToggleButton") {
                        isScreenAttached.toggle()
                    }
                }
            }
            .padding(6)
            .background(Color.black.opacity(0.55))
            .cornerRadius(6)
            .padding(.horizontal, 8)
            .onAppear {
                // 知らせを受け取り始める前に変わっていた分を拾う
                prefetchURLs = SkyGazePhotoPrefetcherDiagnostics.heldURLs
                prefetchFinishedCount = SkyGazePhotoPrefetcherDiagnostics.finishedCount
            }
            .onReceive(NotificationCenter.default.publisher(for: SkyGazePhotoPrefetcherDiagnostics.didChangeNotification)) { _ in
                prefetchURLs = SkyGazePhotoPrefetcherDiagnostics.heldURLs
                prefetchFinishedCount = SkyGazePhotoPrefetcherDiagnostics.finishedCount
            }
        }

        // MARK: - Private

        /// 今のページが並びの何番目か（0 始まり。無ければ -1）
        private var currentIndex: Int {
            guard let currentPage = viewModel.currentPage else { return -1 }
            return viewModel.pages.firstIndex(of: currentPage) ?? -1
        }

        /// 画面全体の状態の文字
        private var phaseLabel: String {
            switch viewModel.phase {
            case .loading:
                "loading"
            case .ready:
                "ready"
            case .empty:
                "empty"
            case .failed:
                "failed"
            }
        }

        /// 今のページの次の 2 ページの文字（カンマ区切り。無ければ none）
        private var nextLabel: String {
            let index = currentIndex
            guard index >= 0 else { return "none" }
            let next = viewModel.pages.dropFirst(index + 1).prefix(Self.nextPageCount)
            guard !next.isEmpty else { return "none" }
            return next.map { Self.label(of: $0) }.joined(separator: ",")
        }

        /// 今のページと前後 2 ページずつの、投稿の写真の枚数と 1 枚目の大きさの文字（カンマ区切り。今のページが無ければ none）
        ///
        /// 1 ページは "枚数:幅x高さ"（幅と高さは投稿に保存された 1 枚目の値）。投稿でないページは finished・loadFailed、
        /// 並びの外は none、投稿が引けなければ missing、写真が無ければ "0:-"。
        private var aroundLabel: String {
            let index = currentIndex
            guard index >= 0 else { return "none" }
            let pages = viewModel.pages
            return (index - Self.aroundPageCount ... index + Self.aroundPageCount).map { position -> String in
                guard pages.indices.contains(position) else { return "none" }
                let page = pages[position]
                guard case .post = page else { return Self.label(of: page) }
                guard let post = viewModel.post(for: page) else { return "missing" }
                guard let first = post.images.first else { return "0:-" }
                return "\(post.images.count):\(first.width)x\(first.height)"
            }.joined(separator: ",")
        }

        /// 先読みの URL の一覧の文字（空白区切り。無ければ none）
        private var prefetchURLsText: String {
            guard !prefetchURLs.isEmpty else { return "none" }
            return prefetchURLs.map(\.absoluteString).joined(separator: " ")
        }

        /// ページの文字（投稿の ID・finished・loadFailed。無ければ none）
        private static func label(of page: SkyGazePage?) -> String {
            guard let page else { return "none" }
            switch page {
            case let .post(id):
                return id
            case .ad:
                return "ad"
            case .finished:
                return "finished"
            case .loadFailed:
                return "loadFailed"
            }
        }

        /// 1 行（見出しと値。値の Text にだけ識別子を付ける）
        private func row(_ title: String, _ value: String, key: String) -> some View {
            HStack(spacing: 4) {
                Text(title)
                Text(value)
                    .accessibilityIdentifier("\(SkyGazeScreenSampleIdentifier.prefix)\(key)")
            }
        }

        /// 計測の下のボタン（44pt の高さ以上）
        private func button(_ title: String, key: String, action: @escaping () -> Void) -> some View {
            Button(action: action) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 44)
                    .overlay(
                        Capsule()
                            .stroke(Color.white.opacity(0.8), lineWidth: 1)
                    )
                    .contentShape(Capsule())
            }
            .accessibilityIdentifier("\(SkyGazeScreenSampleIdentifier.prefix)\(key)")
        }
    }
#endif
