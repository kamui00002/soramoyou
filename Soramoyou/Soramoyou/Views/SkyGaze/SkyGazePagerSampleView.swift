//
//  SkyGazePagerSampleView.swift
//  Soramoyou
//
//  「空を仰ぐ」の縦のページ送りを、見本の色の画面で試す（sky-gaze の 4.1・DEBUG だけ） ⭐️
//
//  起動の引数 `-SkyGazePreview` のときだけ、ContentView の代わりに出る（SoramoyouApp.swift）。
//  通信はしない。ページは色と大きな番号だけ。4.1 で「UIPageViewController の包みで、縦の払いが
//  必ず 1 枚にぴったり止まるか」を判定するために作った画面。
//  判定が済んだ後も、UI テストの起動先として残す（利用者の決定 2026-12-27・8.7）。
//
//  - 最初は 8 枚。今のページより後ろが 5 枚を切ったら、少し待ってから 8 枚足す（全部で 100 枚、最後は `.finished`）
//    待つ秒数は起動の引数 `-SkyGazeSampleLoadDelay <秒>` で変えられる（既定 0.4 秒）。
//    「読み足した直後の払い」「払っている途中に読み足しが届く」の両方が起こりうるようにするため
//  - 3 の倍数の番号のページは、中が横めくり（自前の横めくり `SkyGazeHorizontalPager`・3 色）
//  - 右上の「今のページを抜く」で、今のページを並びから抜く（ブロックの代わり）
//  - その下の「外から次へ」「外から前へ」で、古いページを並びに残したまま今のページだけを変える（VoiceOver の「次の空」「前の空」の代わり）
//  - 左上の小さい文字が計測。UI テスト（SkyGazePagerUITests）は、ここを識別子で読む
//
//  4.2（並びの変更に強いページ送り）で足した仕掛け。どれも、起動の引数か、その場面になったときだけ効く
//  （引数を付けずに起動すると、並び・ボタン・動きは 4.1 のまま）:
//  - `-SkyGazeSampleTotal <枚数>`: 全部の枚数を変える（既定 100）。1 巡（`.finished`）まで短く払えるようにするため
//  - `-SkyGazeSampleFailLoads <回数>`: 続きの読み込み（読み足し・やり直し）を、最初からこの回数だけ失敗させる（既定 0）。
//    失敗したら末尾に `.loadFailed` を 1 つだけ置き、左下に「やり直す」が出る（`SkyGazeViewModel` の続きの失敗と同じ変え方）
//  - 今のページが `.finished` のとき、左下に「新しい順番で」が出る。押すと、`SkyGazeViewModel.startNewRound` と同じく、
//    並びと今のページをいったん空にしてから、同じ投稿を別の順番で読み直す（待つ秒数は読み足しと同じ）
//  - `-SkyGazeSampleChangeButtons`: 左下に、並びを変える試験用のボタンを 5 つ出す
//    - 「途中で〜」の 3 つ: 押すと、次の縦の払いの途中（縦のページ送りの中のスクロールが動いている間）に、並びを 1 回だけ変える
//      （次を抜く・前を抜く・待たせた読み足しを届ける）。時刻でなく払いそのものをきっかけにするので、「払っている途中に並びが変わる」を毎回同じ形で作れる
//    - 「次を抜く」「前を抜く」: 押したその場で、今のページの次・前を抜く（止まっているときに、UIPageViewController が覚えているかもしれない隣を抜く）
//  - 新しいボタンは左下に置く（既存の試験の払いの始点＝真ん中と、縦の 0.35・0.68 の高さに掛からないように）
//  - 計測に「空の画面」の見分けを足した（ものさしの側の変更。`SkyGazePagerSampleProbe.visiblePage(of:)`）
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
            // 4.2 で足したボタンは左下に置く（ファイルの冒頭の説明。出す場面でなければ何も置かない）
            .overlay(alignment: .bottomLeading) {
                bottomControls
                    .padding(.horizontal, 8)
                    .padding(.bottom, 8)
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

        /// 左下のボタン（sky-gaze 4.2）。出す場面でなければ何も置かない
        ///
        /// - 「やり直す」: 末尾が `.loadFailed` のときだけ（本番では `.loadFailed` のページに出るボタンの代わり）
        /// - 「新しい順番で」: 今のページが `.finished` のときだけ（本番では `.finished` のページに出るボタンの代わり）
        /// - 「途中で〜」の 3 つと「次を抜く」「前を抜く」: 起動の引数 `-SkyGazeSampleChangeButtons` があるときだけ
        ///
        /// ボタンの見た目は、右上の小さいボタン（`outsideMoveButton`）と同じものを使う。
        @ViewBuilder
        private var bottomControls: some View {
            VStack(alignment: .leading, spacing: 6) {
                if model.showsChangeButtons {
                    HStack(spacing: 6) {
                        ForEach(SkyGazePagerSampleMidSwipeChange.allCases, id: \.self) { change in
                            outsideMoveButton(
                                title: change.buttonTitle,
                                identifier: "SkyGazeSample.arm.\(change.rawValue)",
                                isEnabled: model.armedMidSwipeChange == nil
                            ) {
                                model.arm(change)
                            }
                        }
                    }
                    HStack(spacing: 6) {
                        outsideMoveButton(
                            title: "次を抜く",
                            identifier: "SkyGazeSample.removeNextButton",
                            isEnabled: model.canRemoveNeighbor(offset: 1)
                        ) {
                            model.removeNeighbor(offset: 1)
                        }
                        outsideMoveButton(
                            title: "前を抜く",
                            identifier: "SkyGazeSample.removePreviousButton",
                            isEnabled: model.canRemoveNeighbor(offset: -1)
                        ) {
                            model.removeNeighbor(offset: -1)
                        }
                    }
                }
                HStack(spacing: 6) {
                    if model.pages.last == .loadFailed {
                        outsideMoveButton(
                            title: "やり直す",
                            identifier: "SkyGazeSample.retryButton",
                            isEnabled: model.canRetryLoadMore
                        ) {
                            model.retryLoadMore()
                        }
                    }
                    if model.currentPage == .finished {
                        outsideMoveButton(
                            title: "新しい順番で",
                            identifier: "SkyGazeSample.newRoundButton",
                            isEnabled: model.canStartNewRound
                        ) {
                            model.startNewRound()
                        }
                    }
                }
            }
        }
    }

    // MARK: - 払いの途中で当てる変更（試験の仕掛け）

    /// 次の縦の払いの途中で、並びを 1 回だけ変える仕掛けの種類 ⭐️（DEBUG だけ・sky-gaze 4.2）
    ///
    /// ボタンで仕込み、計測が持っている「縦のページ送りの中のスクロールの位置」の見張りが、スクロールが動いている
    /// （指で触られている・引かれている・減速している）と確かめてから当てる（`SkyGazePagerSampleProbe` の `fireMidSwipeChangeIfScrolling()`）。
    /// 当てる条件がそろわない払い（例: 次のページが無い）では当てず、仕込んだまま次の払いを待つ。
    enum SkyGazePagerSampleMidSwipeChange: String, CaseIterable {
        /// 今のページの次（上へ払ったときの行き先）を抜く（投稿のページのときだけ）
        case removeNext
        /// 今のページの前を抜く（投稿のページのときだけ。並びの番号が 1 つずれる）
        case removePrevious
        /// 届くのを待っている続きの読み込みを、待つ秒数を待たずに、払いの途中で届ける（待っている読み込みがあるときだけ当てる。
        /// 時間で届くはずだった分は捨てる）。試験では、読み足しを待つ秒数を長くして、読み込みを待たせてから仕込む
        case deliverLoad

        /// ボタンの文字（画面の幅に 3 つ並ぶよう短くする）
        var buttonTitle: String {
            switch self {
            case .removeNext:
                "途中で次を抜く"
            case .removePrevious:
                "途中で前を抜く"
            case .deliverLoad:
                "途中で読み足し"
            }
        }
    }

    // MARK: - 並び（見本の ViewModel）

    /// 見本の並び・今のページ・読み足し ⭐️（DEBUG だけ）
    ///
    /// 通信はしないが、並びの変わり方は `SkyGazeViewModel` に合わせる
    /// （止まったら今のページを変えて読み足しを判断する・抜いたら次へ、無ければ前へ）。
    /// 4.2 から、続きの失敗とやり直し（`.loadFailed`）・1 巡と新しい順番（`.finished`）も、`SkyGazeViewModel` と同じ変え方にする。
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
        ///
        /// 4.2 から、続きのやり直し（`retryLoadMore`）と、新しい順番の最初の読み込み（`startNewRound`）の間も立てる（どれも「読み込み中」）。
        @Published private(set) var isLoadingMore = false
        /// 次の縦の払いの途中で当てる変更（仕込んでいなければ nil。sky-gaze 4.2）
        @Published private(set) var armedMidSwipeChange: SkyGazePagerSampleMidSwipeChange?
        /// 払いの途中で変更を当てた回数（試験が「払いの途中で当たった」を前提として確かめる）
        @Published private(set) var midSwipeFiredCount = 0
        /// 最後に払いの途中で当てた変更と、そのときのスクロールの様子（記録用。まだなら "none"）
        @Published private(set) var lastMidSwipeFired = "none"

        // MARK: - Constants

        /// 最初に並べる枚数
        private static let initialPageCount = 8
        /// 1 回に読み足す枚数
        private static let batchSize = 8
        /// 全部の枚数の既定値（これを並べ終わったら、最後に `.finished` を置く）
        private static let defaultTotalPageCount = 100
        /// 全部の枚数を変える起動の引数（sky-gaze 4.2）
        private static let totalArgument = "-SkyGazeSampleTotal"
        /// 続きの読み込みを、最初からこの回数だけ失敗させる起動の引数（sky-gaze 4.2）
        private static let failLoadsArgument = "-SkyGazeSampleFailLoads"
        /// 左下に、並びを変える試験用のボタン（「途中で〜」・「次を抜く」「前を抜く」）を出す起動の引数（sky-gaze 4.2）
        private static let changeButtonsArgument = "-SkyGazeSampleChangeButtons"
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
        /// 全部の枚数（起動の引数 `-SkyGazeSampleTotal`。既定 100）
        private let totalPageCount: Int
        /// 左下に、並びを変える試験用のボタンを出すか（起動の引数 `-SkyGazeSampleChangeButtons`）
        let showsChangeButtons: Bool
        /// 続きの読み込みを、あと何回失敗させるか（起動の引数 `-SkyGazeSampleFailLoads`。新しい順番の最初の読み込みは数えない）
        private var failLoadsRemaining: Int
        /// 今の順番（投稿の番号をこの順に並べる。最初の順番は 1, 2, 3, …）
        ///
        /// 4.1 は「次に足す番号」だけを持っていたが、新しい順番（同じ投稿を別の順で読み直す）を作るために、順番そのものを持つ。
        private var order: [Int]
        /// 今の順番の中で、次に足す位置（0 始まり）
        private var nextOrderIndex: Int
        /// 何回目の順番か（最初は 0。新しい順番を作るたびに +1。順番をずらす量に使う）
        private var round = 0
        /// 続きの読み込みを始めるたびに +1 する数（待っている読み込みを見分けるため）
        private var loadGeneration = 0
        /// 届くのを待っている続きの読み込みの番号（`loadGeneration` の値。待っていなければ nil）
        ///
        /// 払いの途中で先に届けた（`deliverLoad`）ときは nil に戻し、後から時間で届いた分を捨てる（同じまとまりを 2 回足さないため）。
        private var pendingLoadGeneration: Int?
        /// 横めくりのページで、今何枚目を見ているか（0 始まり）
        ///
        /// 公開しない（@Published にしない）のは、横にめくるたびにページ送りの update を走らせないため。
        /// 入れ物が作り直されても同じ位置から見せられるよう、ページの外で覚える。
        private var innerIndexByPage: [SkyGazePage: Int] = [:]

        // MARK: - Initialization

        /// 初期化
        /// - Parameter arguments: 起動の引数（読み足しを待つ秒数・全部の枚数・失敗させる回数・並びを変えるボタンを読む）
        init(arguments: [String] = ProcessInfo.processInfo.arguments) {
            loadDelaySeconds = Self.parseLoadDelaySeconds(from: arguments)
            let total = Self.parseCount(from: arguments, argument: Self.totalArgument, defaultValue: Self.defaultTotalPageCount, minimum: 1)
            totalPageCount = total
            failLoadsRemaining = Self.parseCount(from: arguments, argument: Self.failLoadsArgument, defaultValue: 0, minimum: 0)
            showsChangeButtons = arguments.contains(Self.changeButtonsArgument)
            // 最初の 8 枚（全部が 8 枚以下なら全部と `.finished`）。既定（100 枚）では 4.1 と同じ 1〜8
            // （全部の値を入れ終わる前は self の値を読めないので、手元の値で作ってから入れる）
            let firstOrder = Self.makeOrder(total: total, round: 0)
            let first = Self.makeBatch(from: firstOrder, start: 0, count: Self.initialPageCount)
            order = firstOrder
            pages = first.pages
            currentPage = first.pages.first
            nextOrderIndex = first.nextIndex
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

        /// 続きの読み込みをやり直せるか（末尾が `.loadFailed` で、読み込み中でないとき。sky-gaze 4.2）
        var canRetryLoadMore: Bool {
            pages.last == .loadFailed && !isLoadingMore
        }

        /// 続きの読み込みをやり直す（`SkyGazeViewModel.retryLoadMore` の代わり。sky-gaze 4.2）
        ///
        /// やり直しの間は `.loadFailed` を残したまま、読み込み中にする。成功したら `.loadFailed` を新しい投稿（か `.finished`）に置き換え、
        /// 今のページが `.loadFailed` だったら、置き換わった最初のページへ移す（`appendBatch()`）。
        /// 失敗したら `.loadFailed` は 1 つのまま（`finishLoad()`）。今のページを変えても、ページ送りへは知らせない（`onSettle` は呼ばれない）。
        func retryLoadMore() {
            guard canRetryLoadMore else { return }
            startLoad()
        }

        /// 新しい順番で見始められるか（今のページが `.finished` で、読み込み中でないとき。sky-gaze 4.2）
        ///
        /// 本番の「新しい順番で見る」ボタンは `.finished` のページに出るので、それに合わせる
        /// （`SkyGazeViewModel.startNewRound` 自体はいつでも呼べる）。`.finished` は 1 巡し終えた後にしか並ばないので、走っている読み込みは無い。
        var canStartNewRound: Bool {
            currentPage == .finished && !isLoadingMore
        }

        /// 新しい順番で見始める（`SkyGazeViewModel.startNewRound` と同じ変え方。sky-gaze 4.2）
        ///
        /// 並びと今のページを先に空にしてから（ページ送りは空の画面を置く）、読み足しと同じ秒数だけ待って、
        /// 同じ投稿を別の順番で最初の 8 枚だけ並べ、先頭を今のページにする（`applyFirstBatchOfRound()`）。
        /// 横めくりの位置の覚えは捨てる（`SkyGazeViewModel.startRound` が前の順番の並びと投稿を全部捨てるのに合わせる）。
        /// 今のページを変えても、ページ送りへは知らせない（`onSettle` は呼ばれない）。待っている間は読み込み中にする。
        func startNewRound() {
            guard canStartNewRound else { return }
            round += 1
            order = Self.makeOrder(total: totalPageCount, round: round)
            nextOrderIndex = 0
            innerIndexByPage = [:]
            pages = []
            currentPage = nil
            isLoadingMore = true
            let nanoseconds = UInt64(loadDelaySeconds * 1_000_000_000)
            Task { [weak self] in
                do {
                    // 0 秒でも、この場では並べず、いったん手放してから並べる（空の並びを一度ページ送りへ渡すため）
                    try await Task.sleep(nanoseconds: nanoseconds)
                } catch {
                    // 取り消されることは無い作りだが、印が立ったまま残らないよう下ろしておく
                    print("⚠️ SkyGazePagerSample: 新しい順番の読み込みの待ちが取り消された error=\(error)")
                    self?.isLoadingMore = false
                    return
                }
                self?.applyFirstBatchOfRound()
            }
        }

        /// 今のページの隣（`offset` が 1 なら次・-1 なら前）を、その場で抜けるか（隣が投稿のページのときだけ。sky-gaze 4.2）
        func canRemoveNeighbor(offset: Int) -> Bool {
            neighborIndex(offset: offset) != nil
        }

        /// 今のページの隣を、その場で抜く（sky-gaze 4.2）
        ///
        /// 止まっているときに、UIPageViewController が覚えているかもしれない隣（前後の入れ物）を並びから抜く。今のページは変えない。
        /// ページ送りへは知らせない（`onSettle` は呼ばれない）。
        /// - Parameter offset: 1 なら次・-1 なら前
        func removeNeighbor(offset: Int) {
            guard let index = neighborIndex(offset: offset) else { return }
            removeOtherPage(at: index)
        }

        /// 次の縦の払いの途中で当てる変更を仕込む（sky-gaze 4.2。仕込んでいる間は、ほかを仕込めない）
        /// - Parameter change: 当てる変更
        func arm(_ change: SkyGazePagerSampleMidSwipeChange) {
            guard armedMidSwipeChange == nil else { return }
            armedMidSwipeChange = change
        }

        /// 仕込んだ変更を当てる（計測の見張りが、縦のページ送りの中のスクロールが動いていると確かめてから呼ぶ。sky-gaze 4.2）
        ///
        /// 当てる条件がそろわなければ何もせず、仕込んだまま次を待つ。当てたら仕込みを外し、回数と様子を記録に残す。
        /// - `removeNext`・`removePrevious`: 今のページの次・前が投稿のページのときだけ抜く。今のページは変えない
        /// - `deliverLoad`: 届くのを待っている続きの読み込みがあるときだけ、それを今終える（`finishLoad()`。失敗させる回数が残っていれば失敗になる）。
        ///   時間で届くはずだった分は捨てる
        /// - Parameter scrollState: 当てたときのスクロールの様子（記録用の文字）
        func fireArmedMidSwipeChange(scrollState: String) {
            guard let change = armedMidSwipeChange else { return }
            let target: String
            switch change {
            case .removeNext, .removePrevious:
                guard let neighbor = neighborIndex(offset: change == .removeNext ? 1 : -1) else { return }
                target = SkyGazePagerSampleProbe.label(of: pages[neighbor])
                removeOtherPage(at: neighbor)
            case .deliverLoad:
                guard pendingLoadGeneration != nil else { return }
                target = "並び \(pages.count) 枚へ"
                // 時間で届くはずだった分は、番号が合わなくなるので捨てられる（`startLoad()`）
                pendingLoadGeneration = nil
            }
            armedMidSwipeChange = nil
            midSwipeFiredCount += 1
            lastMidSwipeFired = "\(change.rawValue) \(target)・\(scrollState)"
            if change == .deliverLoad {
                // 仕込みを外してから終える（終えた後に始まる読み足しは、ふだんどおり時間で届ける）
                finishLoad()
            }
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

        /// 今のページより後ろが 5 枚を切っていたら、待ってから 8 枚足す（待っている間・1 巡した後・続きの失敗の後は何もしない）
        ///
        /// 末尾が `.loadFailed` の間は自動では読まない（`SkyGazeViewModel.isTailOpenForAutoLoad` と同じ。読み直すのは「やり直す」だけ）。
        private func loadMoreIfNeeded() {
            guard !isLoadingMore, pages.last != .finished, pages.last != .loadFailed else { return }
            guard remainingAfterCurrent < Self.loadMoreThreshold else { return }
            startLoad()
        }

        /// 続きの読み込みを 1 本始める（読み足しと、続きのやり直しの共通の口。sky-gaze 4.2 で読み足しから切り出した）
        ///
        /// 読み足しを待つ秒数だけ待ってから終える（`finishLoad()`）。
        /// 待っている間に、払いの途中で先に届けられた（`deliverLoad`）ときは、時間が来ても何もしない（番号で見分ける）。
        private func startLoad() {
            isLoadingMore = true
            loadGeneration += 1
            let generation = loadGeneration
            pendingLoadGeneration = generation
            let nanoseconds = UInt64(loadDelaySeconds * 1_000_000_000)
            Task { [weak self] in
                do {
                    // 0 秒でも、この場では足さず、いったん手放してから足す（止まった知らせの中で並びを変えないため）
                    try await Task.sleep(nanoseconds: nanoseconds)
                } catch {
                    // 取り消されることは無い作りだが、印が立ったまま残らないよう下ろしておく
                    print("⚠️ SkyGazePagerSample: 読み足しの待ちが取り消された error=\(error)")
                    self?.isLoadingMore = false
                    self?.pendingLoadGeneration = nil
                    return
                }
                // 先に届けられていたら（番号が合わない）、何もしない
                guard let self, self.pendingLoadGeneration == generation else { return }
                self.pendingLoadGeneration = nil
                self.finishLoad()
            }
        }

        /// 続きの読み込みを終える。失敗させる回数（`-SkyGazeSampleFailLoads`）が残っていれば失敗に、残っていなければ 8 枚足す
        ///
        /// 失敗は `SkyGazeViewModel.handleLoadFailure` と同じく、読めている投稿と今のページはそのまま、末尾に `.loadFailed` を 1 つだけ置く
        /// （やり直しの失敗では、もう末尾にあるので足さない）。わざと失敗させたことはログに残す。
        private func finishLoad() {
            guard failLoadsRemaining > 0 else {
                appendBatch()
                return
            }
            failLoadsRemaining -= 1
            print("⚠️ SkyGazePagerSample: \(Self.failLoadsArgument) で続きの読み込みを失敗させた（残り \(failLoadsRemaining) 回）")
            isLoadingMore = false
            if pages.last != .loadFailed {
                pages.append(.loadFailed)
            }
        }

        /// 次の 8 枚を足す（順番の最後に届いたら、最後に `.finished` を置く。既定の 100 枚では 4.1 と同じ足し方）
        ///
        /// 末尾が `.loadFailed`（続きのやり直しが成功した）なら、それを外して新しいページに置き換え、今のページが `.loadFailed` だったら、
        /// 置き換わった最初のページへ移す（`SkyGazeViewModel.appendAfterLoadedPages` と同じ。並びを先に変えてから今のページを変える）。
        private func appendBatch() {
            let batch = Self.makeBatch(from: order, start: nextOrderIndex, count: Self.batchSize)
            nextOrderIndex = batch.nextIndex
            let wasOnLoadFailed = currentPage == .loadFailed
            var updated = pages
            if updated.last == .loadFailed {
                updated.removeLast()
            }
            updated.append(contentsOf: batch.pages)
            pages = updated
            if wasOnLoadFailed {
                currentPage = batch.pages.first
            }
            isLoadingMore = false
            // 待っている間に先へ進んでいたら、続けて読み足す
            loadMoreIfNeeded()
        }

        /// 新しい順番の最初の 8 枚（全部が 8 枚以下なら全部と `.finished`）を並べ、先頭を今のページにする（sky-gaze 4.2）
        ///
        /// `SkyGazeViewModel.apply` の「まだ 1 枚も出していないとき」と同じく、並びを入れてから今のページを先頭にする。
        /// その後の読み足しは、ページが止まったときに判断する（起動の直後と同じ）。
        private func applyFirstBatchOfRound() {
            let batch = Self.makeBatch(from: order, start: 0, count: Self.initialPageCount)
            nextOrderIndex = batch.nextIndex
            pages = batch.pages
            currentPage = batch.pages.first
            isLoadingMore = false
        }

        /// 今のページの隣の位置（`offset` が 1 なら次・-1 なら前）。今のページが並びに無い・隣が無い・隣が投稿のページでないなら nil
        private func neighborIndex(offset: Int) -> Int? {
            guard let current = currentPage, let index = pages.firstIndex(of: current) else { return nil }
            let neighbor = index + offset
            guard pages.indices.contains(neighbor), Self.isPostPage(pages[neighbor]) else { return nil }
            return neighbor
        }

        /// 今のページ以外のページを 1 枚抜く（並びを変える試験用のボタンと、払いの途中の仕掛け用。今のページは変えない。sky-gaze 4.2）
        ///
        /// 抜いた後の読み足しは `SkyGazeViewModel.removePostPages` と同じく、今のページの後ろが 0 枚になったときだけ判断する。
        /// ⚠️ 4.1 の「今のページを抜く」（`removeCurrentPage`）は残り 5 枚未満で判断していて、ここと違う。そちらは変えていない。
        /// - Parameter index: 抜くページの位置（今のページでないこと）
        private func removeOtherPage(at index: Int) {
            let removed = pages.remove(at: index)
            innerIndexByPage[removed] = nil
            if remainingAfterCurrent == 0 {
                loadMoreIfNeeded()
            }
        }

        /// 順番の `start` から最大 `count` 枚のページを作る。順番の最後まで届いたら、最後に `.finished` も付ける（sky-gaze 4.2）
        /// - Parameters:
        ///   - order: 投稿の番号の順番
        ///   - start: 作り始める位置（0 始まり）
        ///   - count: 作る枚数の上限
        /// - Returns: 作ったページと、次に作り始める位置
        private static func makeBatch(from order: [Int], start: Int, count: Int) -> (pages: [SkyGazePage], nextIndex: Int) {
            let end = min(start + count, order.count)
            var batch = order[min(start, end) ..< end].map { SkyGazePage.post(String($0)) }
            if end >= order.count {
                batch.append(.finished)
            }
            return (batch, end)
        }

        /// 何回目の順番かから、投稿の番号の順番を作る（sky-gaze 4.2）
        ///
        /// 最初（0 回目）は 1, 2, …, 全部。2 回目からは、全部の半分ずつずらした所から始めて 1 周する
        /// （本番の読み方「ある位置から終わりまで → 先頭からその位置の手前まで」と同じ形を、試験から読めるよう決まった位置で作る）。
        /// 同じ投稿の ID が別の順番で戻ってくる（新しい番号は振らない。本番も同じ投稿を読み直すため）。
        /// - Parameters:
        ///   - total: 全部の枚数（1 以上）
        ///   - round: 何回目の順番か（0 始まり）
        private static func makeOrder(total: Int, round: Int) -> [Int] {
            let numbers = Array(1 ... total)
            let shift = (round * (total / 2)) % total
            return Array(numbers[shift...] + numbers[..<shift])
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

        /// 起動の引数から、`minimum` 以上の整数を読む（`-SkyGazeSampleTotal`・`-SkyGazeSampleFailLoads`。sky-gaze 4.2）
        ///
        /// 引数が無ければ既定値。読めない値・`minimum` 未満の値は既定値に戻し、そのことをログに残す（黙って別の値で動かさない）。
        /// - Parameters:
        ///   - arguments: 起動の引数
        ///   - argument: 読む引数の名前
        ///   - defaultValue: 既定値
        ///   - minimum: 受け付ける一番小さい値
        private static func parseCount(from arguments: [String], argument: String, defaultValue: Int, minimum: Int) -> Int {
            guard let index = arguments.firstIndex(of: argument) else { return defaultValue }
            guard arguments.indices.contains(index + 1),
                  let value = Int(arguments[index + 1]),
                  value >= minimum
            else {
                print("⚠️ SkyGazePagerSample: \(argument) の値が読めないので既定の \(defaultValue) にする")
                return defaultValue
            }
            return value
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
        /// 縦の UIPageViewController の中のスクロールの `scrollsToTop`（"1" / "0"。見つからなければ "-"）。判定のときに読む（sky-gaze 4.2）
        ///
        /// ステータスバーのタップで、縦のページ送りの中のスクロールが先頭へ動かされないかを確かめる試験が読む。
        /// タップしても動かなかったときに、「タップが届いていない」と「先頭へ動かす相手になっていない」を見分けるため、値そのものも出す。
        @Published private(set) var pagerScrollsToTop = "-"
        /// 窓の中で `scrollsToTop` が true のスクロールの数（隠れているもの・画面の外のものも数える。判定のときに読む。まだなら -1）
        ///
        /// UIKit は、ステータスバーのタップで先頭へ動かす相手を、`scrollsToTop` が true のスクロールから選ぶ
        /// （候補が 2 つ以上だと動かさない、とされる。画面の外のものまで数えるかは未確認なので、全部数えて出す）。
        @Published private(set) var scrollsToTopCount = -1
        /// 縦のページ送りの中のスクロールより下にあるスクロール（横めくりなど）の「全部の数/`scrollsToTop` が true の数」。判定のときに読む（まだなら "-"）
        ///
        /// 全部の数も出すのは、横めくりのページで「true が 0」と読めたときに、そもそもスクロールが 1 つも無かった（空で通った）のでないと分かるようにするため。
        @Published private(set) var innerScrollViews = "-"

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
            // scrollsToTop は判定のときだけ読む（窓の中の view を全部たどるので、払っている間の毎回の見回りではやらない）
            publishScrollsToTop(in: pager)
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
            let visible = Self.visiblePage(of: best.child)
            return Measured(page: visible.page, label: visible.label, offset: best.offset, isScrollBusy: isScrollBusy)
        }

        /// 真ん中に重なった子から、見えているページとその文字を決める ⭐️（ものさしの側。sky-gaze 4.2 で `measure(in:)` から切り出した）
        ///
        /// - 見本の 1 枚の入れ物（`UIHostingController<SkyGazePagerSampleSlide>`）なら、その中身のページとその文字（4.1 のまま）
        /// - 型がちょうど `UIViewController` なら、ページ無し・"none"。ページ送りが、並びが空・今のページが並びに無いときに置く空の画面
        ///   （`SkyGazePager` の `makeBlankPage()`）がこの型。並びが空になる場面（新しい順番など）で、a（"none"）と c を一致として読むため
        ///   （2026-12-19 指揮の決定「案 1」）。外の今のページがあるのに空の画面が見えているときは、a がページの文字・c が "none" になり、
        ///   判定（`judge`）は今までどおり食い違いとして数える（判定の決まりには触らない）
        /// - それ以外の型なら、ページ無し・"unknown"（4.1 のまま。黙って通る道を増やさない）。空の画面の型が将来変わったら、ここに落ちて
        ///   食い違いとして数えられる（気づける向き）
        ///
        /// 単体の試験（`SkyGazePagerSampleProbeTests`）から呼ぶので private にしない。
        /// - Parameter child: ページ送りの子のうち、真ん中に重なったもの
        /// - Returns: 見えているページ（無ければ nil）と、計測の文字
        static func visiblePage(of child: UIViewController) -> (page: SkyGazePage?, label: String) {
            if let host = child as? UIHostingController<SkyGazePagerSampleSlide> {
                let page = host.rootView.page
                return (page, label(of: page))
            }
            // 下位の型（UIHostingController など）は含めない。ちょうどこの型のときだけ
            if type(of: child) == UIViewController.self {
                return (nil, label(of: nil))
            }
            return (nil, "unknown")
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
                    // 試験の仕掛け（sky-gaze 4.2）。仕込まれていなければ何もしない
                    self?.fireMidSwipeChangeIfScrolling()
                }
            }
        }

        /// 仕込まれた変更があり、縦のページ送りの中のスクロールが動いていれば、並びに当てさせる（試験の仕掛け。sky-gaze 4.2）
        ///
        /// 上の見張り（位置が変わるたび）から呼ぶ。スクロールの状態を読むだけで、delegate は奪わない（UIPageViewController が使っている）。
        /// 動いている（指で触られている・引かれている・減速している）ときだけ当てるので、当てた時点は必ず払いの途中になる。
        /// 置き直しなどで位置だけが変わったとき（動いていない）は当てない。仕込まれていなければ、計測の動きは 4.1 のまま。
        private func fireMidSwipeChangeIfScrolling() {
            guard let model, model.armedMidSwipeChange != nil,
                  let scrollView = pager?.viewIfLoaded?.subviews.lazy.compactMap({ $0 as? UIScrollView }).first,
                  scrollView.isTracking || scrollView.isDragging || scrollView.isDecelerating
            else { return }
            let state = "tracking=\(scrollView.isTracking ? 1 : 0) dragging=\(scrollView.isDragging ? 1 : 0)"
                + " decelerating=\(scrollView.isDecelerating ? 1 : 0)"
            model.fireArmedMidSwipeChange(scrollState: state)
        }

        /// `scrollsToTop` の 3 つの値（縦のページ送りの中のスクロール・その下のスクロール・窓の中で true の数）を読んで出す
        ///
        /// 読むだけで、何も変えない。view を上からたどって `UIScrollView` を数える（内部の型の名前には頼らない）。
        private func publishScrollsToTop(in pager: UIPageViewController) {
            let pagerScrollView = pager.viewIfLoaded?.subviews.lazy.compactMap { $0 as? UIScrollView }.first
            publishIfChanged(\.pagerScrollsToTop, pagerScrollView.map { $0.scrollsToTop ? "1" : "0" } ?? "-")
            if let pagerScrollView {
                // 縦のページ送りの中のスクロールそのものは数えない（その下だけ）
                let inner = Self.scrollViews(under: pagerScrollView).filter { $0 !== pagerScrollView }
                publishIfChanged(\.innerScrollViews, "\(inner.count)/\(inner.filter(\.scrollsToTop).count)")
            } else {
                publishIfChanged(\.innerScrollViews, "-")
            }
            guard let window = pager.viewIfLoaded?.window else {
                publishIfChanged(\.scrollsToTopCount, -1)
                return
            }
            publishIfChanged(\.scrollsToTopCount, Self.scrollViews(under: window).filter(\.scrollsToTop).count)
        }

        /// view とその下にある `UIScrollView` を全部集める（view 自身も含む。隠れているものも含む）
        private static func scrollViews(under root: UIView) -> [UIScrollView] {
            var found: [UIScrollView] = []
            var queue: [UIView] = [root]
            while !queue.isEmpty {
                let view = queue.removeFirst()
                if let scrollView = view as? UIScrollView {
                    found.append(scrollView)
                }
                queue.append(contentsOf: view.subviews)
            }
            return found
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
            case .ad?:
                "ad"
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
                // ステータスバーのタップの試験が読む（sky-gaze 4.2。既存の試験の読み（Reading）には入れない）
                row("縦 scrollsToTop", probe.pagerScrollsToTop, key: "pagerScrollsToTop")
                row("scrollsToTop の数", String(probe.scrollsToTopCount), key: "scrollsToTopCount")
                row("中のスクロール 全部/true", probe.innerScrollViews, key: "innerScrollViews")
                // 払いの途中の仕掛け（sky-gaze 4.2）。並びを変えるボタンを出すときだけ
                if model.showsChangeButtons {
                    row("仕込み", model.armedMidSwipeChange?.rawValue ?? "none", key: "armedMidSwipe")
                    row("途中で当てた", String(model.midSwipeFiredCount), key: "midSwipeFiredCount")
                    row("途中で当てたもの", model.lastMidSwipeFired, key: "lastMidSwipeFired")
                }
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
            case .ad:
                "広告"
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
