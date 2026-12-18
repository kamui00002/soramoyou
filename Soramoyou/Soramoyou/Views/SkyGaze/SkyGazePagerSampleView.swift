//
//  SkyGazePagerSampleView.swift
//  Soramoyou
//
//  「空を仰ぐ」の縦のページ送りを、見本の色の画面で試す（sky-gaze の 4.1・DEBUG だけ） ⭐️
//
//  起動の引数 `-SkyGazePreview` のときだけ、ContentView の代わりに出る（SoramoyouApp.swift）。
//  通信はしない。ページは色と大きな番号だけ。4.1 で「UIPageViewController の包みで、縦の払いが
//  必ず 1 枚にぴったり止まるか」を判定するための画面で、判定が済んだら消す。
//
//  - 最初は 8 枚。今のページより後ろが 5 枚を切ったら、少し待ってから 8 枚足す（全部で 100 枚、最後は `.finished`）
//    待つ秒数は起動の引数 `-SkyGazeSampleLoadDelay <秒>` で変えられる（既定 0.4 秒）。
//    「読み足した直後の払い」「払っている途中に読み足しが届く」の両方が起こりうるようにするため
//  - 3 の倍数の番号のページは、中が横めくり（自前の横めくり `SkyGazeHorizontalPager`・3 色）
//  - 右上の「今のページを抜く」で、今のページを並びから抜く（ブロックの代わり）
//  - その下の「外から次へ」「外から前へ」で、古いページを並びに残したまま今のページだけを変える（VoiceOver の「次の空」「前の空」の代わり）
//  - 左上の小さい文字が計測。UI テスト（SkyGazePagerUITests）は、ここを識別子で読む
//
//  計測の a〜d（指揮の依頼の記号のまま）:
//  - a: 外から見た今のページ（見本が持つ今のページ。`onSettle` と「抜く」と「外から次へ／前へ」で変わる）
//       「抜く」は `onSettle` なしで移るので、a を最後の `onSettle` の値にすると偽の食い違いが出る。
//       そのため最後の `onSettle` の値は別に出し、判定は a と c で行う
//  - b: `onSettle` が呼ばれた回数
//  - c: 画面の真ん中に実際に見えているページと、その位置のずれ（pt）。a とは別の道で測る
//       （window から view controller をたどって縦の UIPageViewController を見つけ、その子の view のうち
//        真ん中に重なっているものの枠を、ページ送りの view の座標に直して読む）
//  - d: 「動きが止まって 0.3 秒以上たった」ときに 1 回判定し、a と c が食い違った回数・ずれが 0.5pt を超えた回数を数える。
//       判定した回数も出す（0 なら「測れていない」）
//

#if DEBUG
    import Combine
    import SwiftUI
    import UIKit

    // MARK: - 画面

    /// 縦のページ送りの見本 ⭐️（DEBUG だけ）
    struct SkyGazePagerSampleView: View {
        // MARK: - Properties

        /// 並び・今のページ・読み足し（ページ送りへ渡す側）
        @StateObject private var model = SkyGazePagerSampleModel()
        /// 計測（見えているページ・ずれ・判定）
        ///
        /// この画面は計測を購読しない（`@StateObject` でなく、参照を持つだけの `@State` にする）。
        /// `@StateObject` は持つだけでなく購読もするので、払いの間に変わり続けるずれのたびにこの `body` が走り、
        /// ページ送りの update（中身の入れ直し）まで走ってしまう。測る道具が、測られる側を揺らさないようにするため。
        /// 計測を購読して描くのは、左上の表示（`SkyGazePagerSampleHUD`）だけ。
        @State private var probe = SkyGazePagerSampleProbe()

        // MARK: - Body

        var body: some View {
            ZStack(alignment: .top) {
                SkyGazePager(
                    pages: model.pages,
                    currentPage: model.currentPage,
                    onSettle: { model.didSettle(on: $0) }
                ) { page in
                    // ⚠️ ここは SkyGazePagerSampleSlide をそのまま返す（修飾を足さない）。
                    //    計測が入れ物を UIHostingController<SkyGazePagerSampleSlide> として読み、中身のページを取り出すため
                    SkyGazePagerSampleSlide(
                        page: page,
                        initialInnerIndex: model.innerIndex(for: page),
                        onInnerIndexChange: { index in
                            model.setInnerIndex(index, for: page)
                            probe.wake()
                        }
                    )
                }
                .ignoresSafeArea()

                HStack(alignment: .top) {
                    SkyGazePagerSampleHUD(model: model, probe: probe)
                        // 計測の文字は払いの邪魔をしない（読み上げの要素としては残るので、UI テストから読める）
                        .allowsHitTesting(false)
                    Spacer(minLength: 8)
                    // 右上に縦に積む（払いの始まり＝画面の真ん中あたりに重ならないよう、小さく上に寄せる）
                    VStack(alignment: .trailing, spacing: 6) {
                        removeButton
                        outsideMoveButton(
                            title: "外から次へ",
                            identifier: "SkyGazeSample.nextButton",
                            isEnabled: model.canMoveToNextPage
                        ) {
                            model.moveToNextPage()
                        }
                        outsideMoveButton(
                            title: "外から前へ",
                            identifier: "SkyGazeSample.previousButton",
                            isEnabled: model.canMoveToPreviousPage
                        ) {
                            model.moveToPreviousPage()
                        }
                    }
                }
                .padding(.horizontal, 8)
            }
            .onAppear {
                probe.start(watching: model)
            }
        }

        // MARK: - Subviews

        /// 今のページを並びから抜くボタン（ブロックの代わり。払いの邪魔にならないよう右上に小さく置く）
        private var removeButton: some View {
            Button {
                model.removeCurrentPage()
            } label: {
                Text("今のページを抜く")
                    .font(.caption2)
                    .foregroundColor(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.55))
                    .cornerRadius(6)
            }
            .disabled(!model.canRemoveCurrentPage)
            .accessibilityIdentifier("SkyGazeSample.removeButton")
        }

        /// 外から今のページを次・前へ変える小さいボタン（VoiceOver の「次の空」「前の空」の代わり）
        ///
        /// 「今のページを抜く」と違い、古いページを並びに残したまま、外が今のページだけを変える道を試すために置く。
        /// - Parameters:
        ///   - title: ボタンの文字
        ///   - identifier: UI テストが探す識別子
        ///   - isEnabled: 押せるか（並びの端では押せない）
        ///   - action: 押したときにすること
        private func outsideMoveButton(
            title: String,
            identifier: String,
            isEnabled: Bool,
            action: @escaping () -> Void
        ) -> some View {
            Button(action: action) {
                Text(title)
                    .font(.caption2)
                    .foregroundColor(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.55))
                    .cornerRadius(6)
            }
            .disabled(!isEnabled)
            .accessibilityIdentifier(identifier)
        }
    }

    // MARK: - 並び（見本の ViewModel）

    /// 見本の並び・今のページ・読み足し ⭐️（DEBUG だけ）
    ///
    /// 通信はしないが、並びの変わり方は `SkyGazeViewModel` に合わせる
    /// （止まったら今のページを変えて読み足しを判断する・抜いたら次へ、無ければ前へ）。
    @MainActor
    final class SkyGazePagerSampleModel: ObservableObject {
        // MARK: - Published Properties

        /// 並び
        @Published private(set) var pages: [SkyGazePage]
        /// 外から見た今のページ（計測の a）
        @Published private(set) var currentPage: SkyGazePage?
        /// 最後に `onSettle` で受けたページ（a と分けて出す）
        @Published private(set) var lastSettledPage: SkyGazePage?
        /// `onSettle` が呼ばれた回数（計測の b）
        @Published private(set) var settleCount = 0
        /// 読み足しを待っているか
        @Published private(set) var isLoadingMore = false

        // MARK: - Constants

        /// 最初に並べる枚数
        private static let initialPageCount = 8
        /// 1 回に読み足す枚数
        private static let batchSize = 8
        /// 全部の枚数（これを並べ終わったら、最後に `.finished` を置く）
        private static let totalPageCount = 100
        /// 今のページより後ろがこの枚数を切ったら読み足す（`SkyGazeViewModel` と同じ 5）
        private static let loadMoreThreshold = 5
        /// 横めくりのページの、中の枚数
        static let innerPageCount = 3
        /// この数の倍数の番号のページを、横めくりのページにする
        private static let innerPageInterval = 3
        /// 読み足しを待つ秒数の既定値
        private static let defaultLoadDelaySeconds = 0.4
        /// 読み足しを待つ秒数を変える起動の引数
        private static let loadDelayArgument = "-SkyGazeSampleLoadDelay"

        // MARK: - State（private）

        /// 読み足しを待つ秒数
        private let loadDelaySeconds: Double
        /// 次に足すページの番号
        private var nextNumber: Int
        /// 横めくりのページで、今何枚目を見ているか（0 始まり）
        ///
        /// 公開しない（@Published にしない）のは、横にめくるたびにページ送りの update を走らせないため。
        /// 入れ物が作り直されても同じ位置から見せられるよう、ページの外で覚える。
        private var innerIndexByPage: [SkyGazePage: Int] = [:]

        // MARK: - Initialization

        /// 初期化
        /// - Parameter arguments: 起動の引数（読み足しを待つ秒数を読む）
        init(arguments: [String] = ProcessInfo.processInfo.arguments) {
            loadDelaySeconds = Self.parseLoadDelaySeconds(from: arguments)
            let first = (1 ... Self.initialPageCount).map { SkyGazePage.post(String($0)) }
            pages = first
            currentPage = first.first
            nextNumber = Self.initialPageCount + 1
        }

        // MARK: - 画面から呼ぶ口

        /// ページ送りが別のページに止まったとき（`onSettle`）
        ///
        /// `SkyGazeViewModel.pageDidSettle` と同じく、並びに無いページなら今のページは変えない。
        /// 数（b）と最後に受けたページは、並びにあるかに関係なく数える（知らせが来たこと自体を数えるため）。
        /// - Parameter page: 止まったページ
        func didSettle(on page: SkyGazePage) {
            settleCount += 1
            lastSettledPage = page
            guard pages.contains(page) else { return }
            currentPage = page
            loadMoreIfNeeded()
        }

        /// 今のページを抜けるか（投稿のページで、投稿がほかにも残るときだけ）
        ///
        /// 投稿が 1 枚も残らない形（`SkyGazeViewModel.resetAfterAllPostsRemoved`）は、4.1 では試さない。
        var canRemoveCurrentPage: Bool {
            guard let currentPage, case .post = currentPage else { return false }
            return pages.filter(Self.isPostPage).count > 1
        }

        /// 今のページを並びから抜く（ブロックの代わり）
        ///
        /// `SkyGazeViewModel.removePostPages` と同じく、次に残るページへ、無ければ前へ移す。
        /// 今のページを先に変えてから並びを変える（今のページが並びに無い瞬間を作らない）。
        /// ページ送りへは知らせない（`onSettle` は呼ばれない）ので、b は増えない。
        func removeCurrentPage() {
            guard canRemoveCurrentPage,
                  let removed = currentPage,
                  let index = pages.firstIndex(of: removed) else { return }
            let next = pages.indices.contains(index + 1) ? pages[index + 1] : nil
            let previous = index > 0 ? pages[index - 1] : nil
            currentPage = next ?? previous
            pages.remove(at: index)
            innerIndexByPage[removed] = nil
            loadMoreIfNeeded()
        }

        /// 外から次のページへ移せるか（今のページが並びにあり、その次があるときだけ）
        var canMoveToNextPage: Bool {
            guard let currentPage, let index = pages.firstIndex(of: currentPage) else { return false }
            return pages.indices.contains(index + 1)
        }

        /// 外から前のページへ移せるか（今のページが並びにあり、その前があるときだけ）
        var canMoveToPreviousPage: Bool {
            guard let currentPage, let index = pages.firstIndex(of: currentPage) else { return false }
            return index > 0
        }

        /// 外から今のページを並びの次へ変える（VoiceOver の「次の空」の代わり）
        ///
        /// 古いページは並びに残したまま、今のページだけを変える（「抜く」では古いページが並びから消えるので、この道を通らない）。
        /// ページ送りへは知らせない（`onSettle` は呼ばれない）ので、b と最後の `onSettle` は変わらない。
        /// 止まったときと同じく、次へ動かしたら読み足しを判断する。
        func moveToNextPage() {
            guard let current = currentPage,
                  let index = pages.firstIndex(of: current),
                  pages.indices.contains(index + 1) else { return }
            currentPage = pages[index + 1]
            loadMoreIfNeeded()
        }

        /// 外から今のページを並びの前へ変える（VoiceOver の「前の空」の代わり）
        ///
        /// `moveToNextPage` と同じく、古いページは並びに残し、`onSettle` は呼ばれない（b と最後の `onSettle` は変わらない）。
        func moveToPreviousPage() {
            guard let current = currentPage,
                  let index = pages.firstIndex(of: current),
                  index > 0 else { return }
            currentPage = pages[index - 1]
        }

        /// 横めくりのページで、今何枚目を見ているか（0 始まり。横めくりでないページは 0）
        func innerIndex(for page: SkyGazePage) -> Int {
            innerIndexByPage[page] ?? 0
        }

        /// 横めくりのページで、何枚目へめくったかを覚える
        func setInnerIndex(_ index: Int, for page: SkyGazePage) {
            innerIndexByPage[page] = index
        }

        /// 横めくりのページか（3 の倍数の番号）
        static func hasInnerPages(_ page: SkyGazePage) -> Bool {
            guard case let .post(id) = page, let number = Int(id) else { return false }
            return number % innerPageInterval == 0
        }

        // MARK: - 読み足し（private）

        /// 今のページより後ろが 5 枚を切っていたら、待ってから 8 枚足す（待っている間・1 巡した後は何もしない）
        private func loadMoreIfNeeded() {
            guard !isLoadingMore, pages.last != .finished else { return }
            guard remainingAfterCurrent < Self.loadMoreThreshold else { return }
            isLoadingMore = true
            let nanoseconds = UInt64(loadDelaySeconds * 1_000_000_000)
            Task { [weak self] in
                do {
                    // 0 秒でも、この場では足さず、いったん手放してから足す（止まった知らせの中で並びを変えないため）
                    try await Task.sleep(nanoseconds: nanoseconds)
                } catch {
                    // 取り消されることは無い作りだが、印が立ったまま残らないよう下ろしておく
                    print("⚠️ SkyGazePagerSample: 読み足しの待ちが取り消された error=\(error)")
                    self?.isLoadingMore = false
                    return
                }
                self?.appendBatch()
            }
        }

        /// 8 枚足す（100 枚に届いたら、最後に `.finished` を置く）
        private func appendBatch() {
            var added: [SkyGazePage] = []
            if nextNumber <= Self.totalPageCount {
                let lastNumber = min(nextNumber + Self.batchSize - 1, Self.totalPageCount)
                added = (nextNumber ... lastNumber).map { SkyGazePage.post(String($0)) }
                nextNumber = lastNumber + 1
            }
            if nextNumber > Self.totalPageCount {
                added.append(.finished)
            }
            pages.append(contentsOf: added)
            isLoadingMore = false
            // 待っている間に先へ進んでいたら、続けて読み足す
            loadMoreIfNeeded()
        }

        /// 今のページより後ろの枚数
        private var remainingAfterCurrent: Int {
            guard let currentPage, let index = pages.firstIndex(of: currentPage) else { return pages.count }
            return pages.count - index - 1
        }

        /// 投稿のページか
        private static func isPostPage(_ page: SkyGazePage) -> Bool {
            if case .post = page {
                return true
            }
            return false
        }

        /// 起動の引数から、読み足しを待つ秒数を読む
        ///
        /// `UserDefaults` 経由で読まないのは、指定なしと 0 を見分けられないため（どちらも 0 になる）。
        /// 読めない値・負の値は既定値に戻し、そのことをログに残す。
        private static func parseLoadDelaySeconds(from arguments: [String]) -> Double {
            guard let index = arguments.firstIndex(of: loadDelayArgument) else { return defaultLoadDelaySeconds }
            guard arguments.indices.contains(index + 1),
                  let value = Double(arguments[index + 1]),
                  value >= 0
            else {
                print("⚠️ SkyGazePagerSample: \(loadDelayArgument) の値が読めないので既定の \(defaultLoadDelaySeconds) 秒にする")
                return defaultLoadDelaySeconds
            }
            return value
        }
    }

    // MARK: - 計測

    /// 見えているページ・ずれ・止まり損ねを測る ⭐️（DEBUG だけ）
    ///
    /// ページ送りの知らせ（`onSettle`）とは別の道で測る。window から view controller をたどって縦の
    /// `UIPageViewController` を見つけ、その子の view のうち画面の真ん中に重なっているものの枠を読む。
    /// 内部の型の名前には頼らない（公開の型 `UIPageViewController`・`UIScrollView`・`UIHostingController` だけで探す）。
    ///
    /// 見回りは、動きがあったとき（中のスクロールの位置が変わった・並びが変わった・横にめくった）に起こされ、
    /// 判定を出して静まったら止まる。ずっと回し続けないのは、XCUITest の「画面が静まるのを待つ」を妨げないため。
    @MainActor
    final class SkyGazePagerSampleProbe: ObservableObject {
        // MARK: - Published Properties（左上の表示だけが読む）

        /// c: 真ん中に見えているページ（ページの文字。見つからなければ "none"・中身が読めなければ "unknown"）
        @Published private(set) var visibleLabel = "none"
        /// c: 真ん中に見えているページの、並びの中の位置（無ければ -1）
        @Published private(set) var visibleIndex = -1
        /// c: 真ん中に見えているページの上端の、ページ送りの上端からのずれ（pt。見つからなければ nan）
        @Published private(set) var visibleOffset = CGFloat.nan
        /// 真ん中に見えているページの横めくりの何枚目か（1 始まり。横めくりでなければ "-"）
        @Published private(set) var visibleInner = "-"
        /// d: 判定した回数
        @Published private(set) var judgeCount = 0
        /// d: 判定のとき a と c が食い違った回数
        @Published private(set) var pageMismatchCount = 0
        /// d: 判定のとき、ずれが 0.5pt を超えた（または見えているページが見つからなかった）回数
        @Published private(set) var offsetMissCount = 0
        /// ページ送りの見張りが、didFinish を見失って印を下ろした回数（`SkyGazePagerDiagnostics`）
        @Published private(set) var lostFinishCount = 0
        /// ページ送りの見回りが、静まったときに見えているページへ記録を合わせ直した回数（`SkyGazePagerDiagnostics`）
        @Published private(set) var quietCorrectionCount = 0

        // MARK: - Constants

        /// 見回りの間隔（約 1/30 秒）
        private static let tickNanoseconds: UInt64 = 33_000_000
        /// 動きが止まってから判定するまでの時間（秒）
        private static let stillSecondsBeforeJudge: CFTimeInterval = 0.3
        /// 最後に起こされてから、見回りを止めるまでの時間（秒）
        ///
        /// ページ送りの見張り（静まってから 1 秒）が印を下ろしたときの数を取りこぼさないよう、1 秒より長くする。
        private static let quietSecondsBeforeStop: CFTimeInterval = 1.5
        /// ずれの許し（pt）
        private static let offsetTolerance: CGFloat = 0.5

        // MARK: - State（private）

        /// 1 回の見回りで見たもの（変わったら「動いた」とみなし、静まるのを待ち直す）
        private struct Observation: Equatable {
            /// a
            let current: SkyGazePage?
            /// c のページの文字
            let visibleLabel: String
            /// c のずれ（0.1pt 単位に丸めた値。nan なら nil）
            let offsetTenths: Int?
            /// 横めくりの何枚目か
            let inner: String
            /// 中のスクロールが、指で触られている・引かれている・減速している
            let isScrollBusy: Bool
        }

        /// 並び（a と、並びの中の位置を読む）
        private weak var model: SkyGazePagerSampleModel?
        /// 見つけた縦の UIPageViewController
        private weak var pager: UIPageViewController?
        /// 中のスクロールの位置の見張り（動いたら起こされる）
        private var offsetObservation: NSKeyValueObservation?
        /// 並びの変化の見張り
        private var modelSubscription: AnyCancellable?
        /// 見回り（止まっている間は nil）
        private var loopTask: Task<Void, Never>?
        /// 最後に起こされた時刻
        private var lastWakeAt: CFTimeInterval = 0
        /// 前の見回りで見たもの
        private var lastObservation: Observation?
        /// 今の見たものになった時刻
        private var stillSince: CFTimeInterval = 0
        /// 今の見たもので判定した時刻（まだなら nil）
        private var judgedAt: CFTimeInterval?

        // MARK: - 画面から呼ぶ口

        /// 測り始める（画面が出たときに 1 回）
        /// - Parameter model: 並び
        func start(watching model: SkyGazePagerSampleModel) {
            guard self.model == nil else { return }
            self.model = model
            // 並びが変わったら起こす（変わる前に呼ばれるので、次の順番で見る）
            modelSubscription = model.objectWillChange.sink { [weak self] _ in
                Task { @MainActor in
                    self?.wake()
                }
            }
            wake()
        }

        /// 見回りを起こす（もう回っていれば、最後に起こされた時刻だけ進める）
        func wake() {
            lastWakeAt = CACurrentMediaTime()
            guard loopTask == nil else { return }
            loopTask = Task { [weak self] in
                await self?.runLoop()
            }
        }

        // MARK: - 見回り（private）

        /// 止めてよくなるまで、約 1/30 秒ごとに測る
        private func runLoop() async {
            while !Task.isCancelled {
                if tick() {
                    break
                }
                do {
                    try await Task.sleep(nanoseconds: Self.tickNanoseconds)
                } catch {
                    break
                }
            }
            loopTask = nil
        }

        /// 1 回測る
        /// - Returns: 見回りを止めてよければ true（今の見たもので判定済み、かつしばらく起こされていない）
        private func tick() -> Bool {
            let now = CACurrentMediaTime()
            guard let model else { return true }
            publishIfChanged(\.lostFinishCount, SkyGazePagerDiagnostics.lostFinishCount)
            publishIfChanged(\.quietCorrectionCount, SkyGazePagerDiagnostics.quietCorrectionCount)
            // まだ画面に出ていなければ、出るまで見回る
            guard let pager = findPager() else { return false }
            observeScrollIfNeeded(in: pager)

            let measured = measure(in: pager)
            publishIfChanged(\.visibleLabel, measured.label)
            publishIfChanged(\.visibleIndex, measured.page.flatMap { model.pages.firstIndex(of: $0) } ?? -1)
            if !(measured.offset.isNaN && visibleOffset.isNaN), measured.offset != visibleOffset {
                visibleOffset = measured.offset
            }
            let inner = innerLabel(of: measured.page, in: model)
            publishIfChanged(\.visibleInner, inner)

            let observation = Observation(
                current: model.currentPage,
                visibleLabel: measured.label,
                offsetTenths: measured.offset.isNaN ? nil : Int((measured.offset * 10).rounded()),
                inner: inner,
                isScrollBusy: measured.isScrollBusy
            )
            if observation != lastObservation {
                lastObservation = observation
                stillSince = now
                judgedAt = nil
                return false
            }
            if judgedAt != nil {
                // 判定済みでも、最後に起こされてから quietSecondsBeforeStop（1.5 秒）たつまでは回り続ける。
                // ページ送りの見張りは、静まってから約 1 秒後に didFinish の見失いを数えるので、すぐ止めるとその数を出しそびれる
                return now - lastWakeAt >= Self.quietSecondsBeforeStop
            }
            guard !observation.isScrollBusy, now - stillSince >= Self.stillSecondsBeforeJudge else { return false }
            judge(current: observation.current, visibleLabel: measured.label, offset: measured.offset)
            judgedAt = now
            return false
        }

        /// 動きが止まって 0.3 秒たった時点で 1 回判定する（d）
        private func judge(current: SkyGazePage?, visibleLabel: String, offset: CGFloat) {
            judgeCount += 1
            if Self.label(of: current) != visibleLabel {
                pageMismatchCount += 1
            }
            // nan（見えているページが見つからない）も、止まり損ねとして数える
            if !(abs(offset) <= Self.offsetTolerance) {
                offsetMissCount += 1
            }
        }

        // MARK: - 測る（private）

        /// 測った値
        private struct Measured {
            /// 真ん中に見えているページ（中身が読めなければ nil）
            let page: SkyGazePage?
            /// 真ん中に見えているページの文字
            let label: String
            /// 上端のずれ（pt。見つからなければ nan）
            let offset: CGFloat
            /// 中のスクロールが動いている
            let isScrollBusy: Bool
        }

        /// 真ん中に見えているページと、そのずれを測る
        ///
        /// 子の view のうち、window に載っていて、枠がページ送りの真ん中の点を含むものを選ぶ（複数なら、ずれの小さい方）。
        /// 中身のページは、入れ物を `UIHostingController<SkyGazePagerSampleSlide>` として読み、その中身の `page` から取る
        /// （ページ送りが知らせた値でなく、実際に描いている中身の値）。
        private func measure(in pager: UIPageViewController) -> Measured {
            let scrollView = pager.viewIfLoaded?.subviews.lazy.compactMap { $0 as? UIScrollView }.first
            let isScrollBusy = scrollView.map { $0.isTracking || $0.isDragging || $0.isDecelerating } ?? false
            guard let container = pager.viewIfLoaded else {
                return Measured(page: nil, label: "none", offset: .nan, isScrollBusy: isScrollBusy)
            }
            let center = CGPoint(x: container.bounds.midX, y: container.bounds.midY)
            var best: (child: UIViewController, offset: CGFloat)?
            for child in pager.children {
                guard let view = child.viewIfLoaded, view.window != nil, !view.isHidden else { continue }
                let frame = view.convert(view.bounds, to: container)
                guard frame.contains(center) else { continue }
                let offset = frame.minY - container.bounds.minY
                if let current = best, abs(current.offset) <= abs(offset) {
                    continue
                }
                best = (child, offset)
            }
            guard let best else {
                return Measured(page: nil, label: "none", offset: .nan, isScrollBusy: isScrollBusy)
            }
            guard let host = best.child as? UIHostingController<SkyGazePagerSampleSlide> else {
                return Measured(page: nil, label: "unknown", offset: best.offset, isScrollBusy: isScrollBusy)
            }
            let page = host.rootView.page
            return Measured(page: page, label: Self.label(of: page), offset: best.offset, isScrollBusy: isScrollBusy)
        }

        /// 真ん中に見えているページの横めくりの何枚目か（1 始まり。横めくりでなければ "-"）
        private func innerLabel(of page: SkyGazePage?, in model: SkyGazePagerSampleModel) -> String {
            guard let page, SkyGazePagerSampleModel.hasInnerPages(page) else { return "-" }
            return String(model.innerIndex(for: page) + 1)
        }

        /// 縦の UIPageViewController を探す（見つけたら覚え、画面から外れたら探し直す）
        ///
        /// まず window の rootViewController から子・出している画面をたどる。見つからなければ、
        /// view の並びを上からたどり、view の持ち主（`next`）が縦の UIPageViewController のものを探す。
        private func findPager() -> UIPageViewController? {
            if let pager, pager.viewIfLoaded?.window != nil {
                return pager
            }
            let windows = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
            guard let window = windows.first(where: { $0.isKeyWindow }) ?? windows.first else { return nil }
            let found = window.rootViewController.flatMap(Self.findVerticalPager(from:))
                ?? Self.findVerticalPager(inViewsOf: window)
            pager = found
            return found
        }

        /// view controller の木をたどって、縦の UIPageViewController を探す
        private static func findVerticalPager(from controller: UIViewController) -> UIPageViewController? {
            if let pageViewController = controller as? UIPageViewController,
               pageViewController.navigationOrientation == .vertical
            {
                return pageViewController
            }
            for child in controller.children {
                if let found = findVerticalPager(from: child) {
                    return found
                }
            }
            if let presented = controller.presentedViewController {
                return findVerticalPager(from: presented)
            }
            return nil
        }

        /// view の並びをたどって、持ち主が縦の UIPageViewController の view を探す
        private static func findVerticalPager(inViewsOf root: UIView) -> UIPageViewController? {
            var queue: [UIView] = [root]
            while !queue.isEmpty {
                let view = queue.removeFirst()
                if let pageViewController = view.next as? UIPageViewController,
                   pageViewController.navigationOrientation == .vertical
                {
                    return pageViewController
                }
                queue.append(contentsOf: view.subviews)
            }
            return nil
        }

        /// 中のスクロールの位置を見張り、動いたら見回りを起こす（1 回だけ付ける）
        ///
        /// スクロールの delegate は奪わない（UIPageViewController が使っている）。位置の変化を外から見るだけにする。
        private func observeScrollIfNeeded(in pager: UIPageViewController) {
            guard offsetObservation == nil,
                  let scrollView = pager.viewIfLoaded?.subviews.lazy.compactMap({ $0 as? UIScrollView }).first
            else { return }
            offsetObservation = scrollView.observe(\.contentOffset, options: []) { [weak self] _, _ in
                Task { @MainActor in
                    self?.wake()
                }
            }
        }

        /// 値が変わったときだけ出す（同じ値を入れ直して、左上の表示を無駄に描き直さない）
        private func publishIfChanged<Value: Equatable>(
            _ keyPath: ReferenceWritableKeyPath<SkyGazePagerSampleProbe, Value>,
            _ value: Value
        ) {
            if self[keyPath: keyPath] != value {
                self[keyPath: keyPath] = value
            }
        }

        /// ページを計測の文字にする（投稿は ID、それ以外は名前）
        static func label(of page: SkyGazePage?) -> String {
            switch page {
            case let .post(id)?:
                id
            case .finished?:
                "finished"
            case .loadFailed?:
                "loadFailed"
            case nil:
                "none"
            }
        }
    }

    // MARK: - 計測の表示

    /// 左上の計測の表示（値ごとに識別子を付け、値の文字だけを読めるようにする）
    private struct SkyGazePagerSampleHUD: View {
        // MARK: - Properties

        @ObservedObject var model: SkyGazePagerSampleModel
        @ObservedObject var probe: SkyGazePagerSampleProbe

        // MARK: - Body

        var body: some View {
            VStack(alignment: .leading, spacing: 1) {
                row("a 外の今", SkyGazePagerSampleProbe.label(of: model.currentPage), key: "current")
                row("最後の onSettle", SkyGazePagerSampleProbe.label(of: model.lastSettledPage), key: "lastSettled")
                row("b onSettle 回数", String(model.settleCount), key: "settleCount")
                row("c 見えている", probe.visibleLabel, key: "visible")
                row("c ずれ pt", offsetText, key: "visibleOffset")
                row("a の位置", String(currentIndex), key: "currentIndex")
                row("c の位置", String(probe.visibleIndex), key: "visibleIndex")
                row("d 判定", String(probe.judgeCount), key: "judgeCount")
                row("d a≠c", String(probe.pageMismatchCount), key: "pageMismatchCount")
                row("d ずれ>0.5", String(probe.offsetMissCount), key: "offsetMissCount")
                row("横", probe.visibleInner, key: "inner")
                row("並び", String(model.pages.count), key: "pageCount")
                row("読み足し中", model.isLoadingMore ? "1" : "0", key: "isLoading")
                row("didFinish 見失い", String(probe.lostFinishCount), key: "lostFinishCount")
                row("合わせ直し", String(probe.quietCorrectionCount), key: "quietCorrectionCount")
            }
            .font(.caption2.monospacedDigit())
            .foregroundColor(.white)
            .padding(6)
            .background(Color.black.opacity(0.55))
            .cornerRadius(6)
        }

        // MARK: - Private

        /// a の並びの中の位置（無ければ -1）
        private var currentIndex: Int {
            model.currentPage.flatMap { model.pages.firstIndex(of: $0) } ?? -1
        }

        /// ずれの文字（見つからなければ "nan"）
        private var offsetText: String {
            probe.visibleOffset.isNaN ? "nan" : String(format: "%.1f", Double(probe.visibleOffset))
        }

        /// 1 行（見出しと値。値の Text にだけ識別子を付ける）
        private func row(_ title: String, _ value: String, key: String) -> some View {
            HStack(spacing: 4) {
                Text(title)
                Text(value)
                    .accessibilityIdentifier("SkyGazeSample.\(key)")
            }
        }
    }

    // MARK: - 1 枚の中身

    /// 見本の 1 枚（色と大きな番号。3 の倍数の番号は、中が横めくり）
    struct SkyGazePagerSampleSlide: View {
        // MARK: - Properties

        /// このページ（計測が入れ物から読む）
        let page: SkyGazePage
        /// 横めくりで何枚目へめくったかの知らせ先
        private let onInnerIndexChange: @MainActor (Int) -> Void
        /// 横めくりで今何枚目か（0 始まり）
        @State private var innerIndex: Int

        // MARK: - Initialization

        /// 初期化
        /// - Parameters:
        ///   - page: このページ
        ///   - initialInnerIndex: 横めくりの最初の位置（入れ物が作り直されても同じ位置から見せる）
        ///   - onInnerIndexChange: 横めくりで何枚目へめくったかの知らせ先
        init(page: SkyGazePage, initialInnerIndex: Int, onInnerIndexChange: @escaping @MainActor (Int) -> Void) {
            self.page = page
            self.onInnerIndexChange = onInnerIndexChange
            _innerIndex = State(initialValue: initialInnerIndex)
        }

        // MARK: - Body

        var body: some View {
            if SkyGazePagerSampleModel.hasInnerPages(page) {
                innerPages
            } else {
                plainPage
            }
        }

        // MARK: - Subviews

        /// 横めくりでない 1 枚
        private var plainPage: some View {
            ZStack {
                color(for: page, inner: nil)
                    .ignoresSafeArea()
                Text(title)
                    .font(.system(size: 120, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
            }
        }

        /// 中が横めくりの 1 枚（何枚目かを文字で出す）
        ///
        /// 横めくりは自前の `SkyGazeHorizontalPager`（縦寄りの払いを中で断り、外の縦のめくりに渡す）。
        /// 止まったら `innerIndex` に入れ、下の `onChange` から `onInnerIndexChange` へ流す
        /// （部品の知らせから直に `onInnerIndexChange` も呼ぶと、onChange と合わせて 2 回届くため）。
        /// `initialIndex` は作るときに 1 回だけ使われるので、`innerIndex` が変わって update が来ても、位置は引き戻されない。
        private var innerPages: some View {
            SkyGazeHorizontalPager(
                pageCount: SkyGazePagerSampleModel.innerPageCount,
                initialIndex: innerIndex,
                onIndexChange: { index in
                    innerIndex = index
                },
                content: { index in
                    ZStack {
                        color(for: page, inner: index)
                            .ignoresSafeArea()
                        VStack(spacing: 8) {
                            Text(title)
                                .font(.system(size: 120, weight: .bold, design: .rounded))
                            Text("横 \(index + 1) / \(SkyGazePagerSampleModel.innerPageCount)")
                                .font(.title2.bold())
                        }
                        .foregroundColor(.white)
                    }
                }
            )
            .ignoresSafeArea()
            .onChange(of: innerIndex) { newIndex in
                onInnerIndexChange(newIndex)
            }
        }

        /// 大きく出す文字（投稿は番号）
        private var title: String {
            switch page {
            case let .post(id):
                id
            case .finished:
                "おわり"
            case .loadFailed:
                "読めない"
            }
        }

        /// ページの色（番号ごとに色相をずらし、隣と見分けやすくする。横めくりは中の位置でもずらす）
        private func color(for page: SkyGazePage, inner: Int?) -> Color {
            guard case let .post(id) = page, let number = Int(id) else { return Color.gray }
            let base = Double(number) * 0.13 + Double(inner ?? 0) * 0.33
            return Color(hue: base.truncatingRemainder(dividingBy: 1), saturation: 0.55, brightness: 0.75)
        }
    }
#endif
