//
//  SkyGazePager.swift
//  Soramoyou
//
//  「空を仰ぐ」の縦のページ送り（UIPageViewController の包み） ⭐️
//
//  1 枚ずつ縦に払ってめくる。SwiftUI の `.scrollTargetBehavior(.paging)` は iOS 17 からで、
//  横の `TabView(.page)` を回す形は読み上げの順・安全領域・中の横めくりが壊れやすいため、
//  iOS 16 で動く `UIPageViewController`（縦・スクロール）を包む（sky-gaze の design.md「縦のページ送り」）。
//
//  `SkyGazeViewModel` には直接つながない。並び・今のページ・止まったときの知らせ・中身の作り方を
//  外から受け取るだけにして、見本（DEBUG）からも本番の画面からも同じ形で使えるようにする。
//

import SwiftUI
import UIKit

// MARK: - ページ送り

/// 「空を仰ぐ」の縦のページ送り ⭐️
///
/// design.md「縦のページ送り」の「守ること」1〜4 を、ここで守る。
/// 1. ページは番号でなく `SkyGazePage` の値で引く（読み足し・ブロックで番号がずれるため）
/// 2. 「止まった」は、`didFinishAnimating` の `completed == true` か、静まったときに見えているページを測った結果で決める。
///    外へ知らせる口は `onSettle` 1 つで、1 回の停止につき 1 回だけ呼ぶ（Coordinator の説明の「didFinish が来ない・記録が古い道への備え」）
/// 3. 見えているページも `UIPageViewController` の記録も同じなら `setViewControllers` を呼ばない。払っている途中の並びと今のページの変更は、終わるまで待たせる
/// 4. 並びが変わったら `dataSource` を入れ直し、`UIPageViewController` が覚えた前後（特に「次は無い」）を捨てさせる
///
/// 今のページが外から変わった（例: ブロックで今のページが抜けて隣へ移った）ときは、アニメーションなしで移し、
/// `onSettle` は呼ばない（外が自分で決めた移動なので、知らせ返す必要が無い）。
struct SkyGazePager<Content: View>: UIViewControllerRepresentable {
    // MARK: - Properties

    /// 並び（この順に縦へ並べる）
    let pages: [SkyGazePage]
    /// 外から見た今のページ（nil なら空の画面を 1 枚置く）
    let currentPage: SkyGazePage?
    /// 払いが終わって、別のページに止まったときに 1 回だけ呼ぶ
    ///
    /// 呼ぶのは 2 か所だけ。`didFinishAnimating` の completed と、静まったときの見回りが見えているページを位置から測って、
    /// 外の今のページと違うと分かったとき（didFinish が来なかった・記録が古いままだった道。Coordinator の説明の「備え」）。
    /// どちらも `updateUIViewController` から同期で呼ばれる道の外にある（SwiftUI の更新の途中で外の状態を変えないため）。
    ///
    /// 受け手は、この中で今のページを同期で変えること（`SkyGazeViewModel.pageDidSettle` はそうしている）。
    /// 後から変えると、その間に別の理由で届いた update が古い今のページを運び、めくった先から元のページへ引き戻してしまう。
    let onSettle: @MainActor (SkyGazePage) -> Void
    /// 1 枚の中身を作る（並びから抜けたばかりのページを渡されることもあるので、どのページでも描けるようにする）
    let content: @MainActor (SkyGazePage) -> Content

    // MARK: - Initialization

    /// 初期化
    /// - Parameters:
    ///   - pages: 並び
    ///   - currentPage: 外から見た今のページ
    ///   - onSettle: 払いが終わって別のページに止まったときに 1 回だけ呼ぶ（外から今のページを変えたときは呼ばない）
    ///   - content: 1 枚の中身
    init(
        pages: [SkyGazePage],
        currentPage: SkyGazePage?,
        onSettle: @escaping @MainActor (SkyGazePage) -> Void,
        @ViewBuilder content: @escaping @MainActor (SkyGazePage) -> Content
    ) {
        self.pages = pages
        self.currentPage = currentPage
        self.onSettle = onSettle
        self.content = content
    }

    // MARK: - UIViewControllerRepresentable

    func makeCoordinator() -> Coordinator {
        Coordinator(onSettle: onSettle, content: content)
    }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let pageViewController = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .vertical)
        // 下地を黒にする（2026-12-19 利用者の決定）。途中で次を払うと、次のページが入る前の 1 コマだけ、
        // ページの無い所に後ろ（下地を塗らないと、その後ろの白い地）が帯のように見えることがあったため。
        // ⚠️ 余白の色は 5.1 で決まった（投稿ごとに違う色）。この下地（黒）を余白に合わせて見直すかは、まだ決めていない（tasks.md の 5.1「未確認のまま残すもの」）
        pageViewController.view.backgroundColor = .black
        context.coordinator.attach(to: pageViewController)
        context.coordinator.receive(pages: pages, currentPage: currentPage)
        return pageViewController
    }

    func updateUIViewController(_ pageViewController: UIPageViewController, context: Context) {
        let coordinator = context.coordinator
        // 知らせ先と中身の作り方は、毎回新しいものに替える（外の状態を写した最新のクロージャを使うため）
        coordinator.onSettle = onSettle
        coordinator.content = content
        // 中身の更新は払っている途中でもしてよい（ページの並びも位置も変えないので、めくりの邪魔にならない）
        coordinator.refreshContents()
        coordinator.receive(pages: pages, currentPage: currentPage)
    }

    static func dismantleUIViewController(_ pageViewController: UIPageViewController, coordinator: Coordinator) {
        coordinator.stopWatching()
    }

    // MARK: - 1 枚の入れ物

    /// 1 枚の中身を持つ入れ物。どのページかを不変の値で持つ（前後を引くときの手がかり）
    ///
    /// ページを入れ物の外（番号の表など）で覚えないのは、`UIPageViewController` が前後を勝手に作り直したり
    /// 捨てたりするため。入れ物そのものが自分のページを知っていれば、並びがずれても取り違えない。
    fileprivate final class PageHost: UIHostingController<Content> {
        /// このページ
        let page: SkyGazePage

        init(page: SkyGazePage, rootView: Content) {
            self.page = page
            super.init(rootView: rootView)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }
    }

    // MARK: - Coordinator

    /// `UIPageViewController` の dataSource と delegate。「払っている途中か」と「待たせた変更」を持つ ⭐️
    ///
    /// ## 払っている途中（待たせる間）
    /// 次のどちらかなら「途中」として、並びと今のページの変更を待たせる。
    /// - `willTransitionTo` を受けてから、`didFinishAnimating` を受けるまで（印 `isTransitionPending`）
    /// - 中のスクロール（`UIScrollView`）が、指で触られている・引かれている・減速している
    ///
    /// 印だけで決めないのは、速い連続の払いでは will と didFinish が対にならない（1 本目の didFinish の時点で、
    /// 2 本目の払いがもう動いている）ことがあるため。スクロールの状態も見ていれば、2 本目の途中で当ててしまわない。
    /// スクロールは状態を読むだけで、その `delegate` は奪わない（奪うと `UIPageViewController` が動かなくなる）。
    ///
    /// ## 待たせた変更を当てるきっかけ
    /// 次の update が来ることには頼らない（外の状態が変わらなければ update は来ないため）。
    /// 待たせる間だけ短い間隔で見回り（`startWatching`）、途中でなくなったら、その場で当てる。
    /// 見回りが回っている間に届いた変更と、見えているページをまだ知らせていない間に届いた変更も、その場では当てず見回りに任せる。
    /// 静まってから次の見回り（33 ms）までの間に、読み足しなど別の理由の update が来ると、下の「備え」で記録を合わせ直す前に、
    /// 古い今のページへ引き戻してしまうため。
    ///
    /// ## didFinish が来ない・記録が古い道への備え
    /// 速い連続の払い（払う→50 ms 後に 40 ms 触って離す、を 5 連続）をシミュレーターで流すと、次の 2 つが起きた（12/17 に測った）。
    /// - `willTransitionTo` だけ来て `didFinishAnimating` が来ない（20 回中 2〜9 回）。印が下りないと、以後の変更が永久に待たされる
    /// - 静まって 2.5 秒たっても、外の今のページが、画面に見えているページより 1 枚手前のまま残る（20 回中 2 回。位置のずれは常に 0）
    ///
    /// 後者は、`UIPageViewController` の記録（`viewControllers` の先頭＝`displayedPage`）が古いまま残り、食い違いに気づけないために起きていた。
    /// iOS 27 のシミュレーターで、合わせ直しが起きた 8 回とも `viewControllers` の先頭が見えているページより 1 枚古かった（12/17 に測った）。
    /// なぜ古く残るか（UIKit の中の理由）は未確認。そこで見回り（`applyIfQuiet`）は、次の順に扱う。
    /// 1. 印が立っている、または見えているページが 1 枚にぴったり止まっていない（ずれている）間は、スクロールが静まってから
    ///    `lostFinishGraceSeconds`（1 秒）まで待つ。ずれも待つのは、指を離した後の吸い付きが減速でなくただのアニメーションで動くことがあり、
    ///    その間はスクロールの isTracking・isDragging・isDecelerating が全部 false になって、途中なのに静まって見えるため
    /// 2. 1 秒を越えたら進む。印が立っていたなら、didFinish は失われたとみなして下ろす
    /// 3. 画面に本当に見えているページを位置から測り（`visiblePageReading()`）、外の今のページと違えば、見えているページの方に
    ///    記録（`requestedCurrent`）を合わせ、`onSettle` を 1 回呼ぶ。外の今のページへ引き戻さないのは、利用者には払った先が見えているので、
    ///    引き戻すと「めくったのに 1 秒後に勝手に戻る」と見えるため。ただし外から今のページが変わって、まだ当てていない間
    ///    （`isOutsideMovePending`）は合わせ直さない（外が決めた移動を優先する）
    /// 4. 待たせた変更を当てる（`applyRequested`）。`displayedPage` が古いままなら、ここでアニメーションなしで置き直し、記録もそろえる
    ///
    /// 1 秒にしているのは、指を離した後の吸い付きが終わるより十分長く、利用者が「止まらない」と気づくより短いため。
    @MainActor
    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
        // MARK: - 外から受け取るもの

        /// 払いが終わって別のページに止まったときの知らせ先
        var onSettle: @MainActor (SkyGazePage) -> Void
        /// 1 枚の中身を作る
        var content: @MainActor (SkyGazePage) -> Content

        // MARK: - State（private）

        /// 包んでいる `UIPageViewController`
        private weak var pageViewController: UIPageViewController?
        /// `UIPageViewController` の中のスクロール（状態を読むだけ。見つけたら覚える）
        private weak var scrollView: UIScrollView?
        /// `UIPageViewController` に今見せている並び（dataSource はこの並びで前後を答える）
        ///
        /// 外から受け取った並び（`requestedPages`）と別に持つのは、払っている途中は前後の答えを変えないため。
        /// 途中で答えが変わると、今めくっている先と、`UIPageViewController` が覚えた前後が食い違う。
        private var shownPages: [SkyGazePage] = []
        /// 外から最後に受け取った並び（途中の間はここに溜め、終わったら `shownPages` へ当てる）
        private var requestedPages: [SkyGazePage] = []
        /// 外から最後に受け取った今のページ
        ///
        /// 止まったページを知らせたときは、外がその値に変える前提で、先にここを止まったページにする。
        /// 外の update は知らせより後に届くので、ここを古いままにして当てると、今めくった先から元のページへ引き戻してしまうため。
        /// 外が受け入れなかった場合は、次の update で外の値に上書きされる。
        private var requestedCurrent: SkyGazePage?
        /// `willTransitionTo` を受けてから `didFinishAnimating` を受けるまで立つ印
        private var isTransitionPending = false
        /// 外から今のページが変わり、まだ当てていない間だけ立つ印（Coordinator の説明の「備え」の 3）
        ///
        /// `receive` で、受け取った今のページが `requestedCurrent` と違えば立て、`applyRequested` で当て終わったら下ろす。
        /// `didFinishAnimating` で `onSettle` を呼ぶときも下ろす（`requestedCurrent` を止まったページで上書きするため）。
        /// 立っている間は、見えているページへの合わせ直しをしない（外が決めた移動を、払いの名残で打ち消さないため）。
        private var isOutsideMovePending = false
        /// 印が立っている、または見えているページがずれている間に、スクロールが静まっていると初めて気づいた時刻
        /// （見張りに使う。待っていなければ nil）
        ///
        /// 印とずれのどちらで待っているかが入れ替わっても、時刻は引き継ぐ（待つ上限を伸ばし続けないため）。
        private var quietSinceWhileWaiting: CFTimeInterval?
        /// 待たせた変更を当てるための見回り（待つものが無い間は nil）
        private var watchTask: Task<Void, Never>?

        // MARK: - Initialization

        init(
            onSettle: @escaping @MainActor (SkyGazePage) -> Void,
            content: @escaping @MainActor (SkyGazePage) -> Content
        ) {
            self.onSettle = onSettle
            self.content = content
            super.init()
        }

        // MARK: - 包みから呼ぶ口

        /// 包む `UIPageViewController` を受け取り、dataSource と delegate になる
        ///
        /// 中のスクロールの `scrollsToTop` も、ここで false にする（ステータスバーのタップで、UIKit が中のスクロールを先頭へ動かし、
        /// `didFinishAnimating` なしでページが変わるのを防ぐため。2026-12-19 指揮の決定）。
        /// 直す前に見本で測ると、iOS 27 のシミュレーターでは UIPageViewController がもともと false にしていた（12/19）。
        /// それでも明示するのは、その既定値がどこにも書かれていない UIKit の中の決まりで、版で変わっても気づけないため。
        /// スクロールの状態を変えるだけで、`delegate` は奪わない（奪うと `UIPageViewController` が動かなくなる）。
        func attach(to pageViewController: UIPageViewController) {
            self.pageViewController = pageViewController
            pageViewController.dataSource = self
            pageViewController.delegate = self
            if let scrollView = findScrollView() {
                scrollView.scrollsToTop = false
            } else {
                // 見つからなければ、ステータスバーのタップを防げていない。黙らずにログに残す
                print("⚠️ SkyGazePager: UIPageViewController の中のスクロールが見つからず、scrollsToTop を false にできなかった")
            }
        }

        /// 外から並びと今のページを受け取る。途中なら待たせ、途中でなければその場で当てる
        ///
        /// 次のときも、その場では当てずに見回りへ任せる（Coordinator の説明の「待たせた変更を当てるきっかけ」）。
        /// - 見回りが回っている間
        /// - 見えているページが外の今のページと違い、まだ知らせていない間（`unreportedVisiblePage`）
        ///
        /// ここは `updateUIViewController` から同期で呼ばれるので、`onSettle` は絶対に呼ばない（SwiftUI の更新の途中で外の状態を変えないため）。
        /// - Parameters:
        ///   - pages: 並び
        ///   - currentPage: 外から見た今のページ
        func receive(pages: [SkyGazePage], currentPage: SkyGazePage?) {
            // 上書きする前の値と比べる（外から今のページが変わったかを、ここでしか見分けられないため）
            if currentPage != requestedCurrent {
                isOutsideMovePending = true
            }
            requestedPages = pages
            requestedCurrent = currentPage
            if isMoving || watchTask != nil || unreportedVisiblePage != nil {
                startWatching()
            } else {
                applyRequested()
            }
        }

        /// 生きている入れ物の中身を、今の作り方で描き直す（並びと位置は変えない）
        ///
        /// 見えている 1 枚だけでなく、`UIPageViewController` が先に作って持っている前後も描き直す
        /// （払って出てきたときに、古い中身が一瞬見えないように）。入れ物は子として持たれている分だけなので、100 枚進んでも溜まらない。
        func refreshContents() {
            guard let pageViewController else { return }
            for case let host as PageHost in pageViewController.children {
                host.rootView = content(host.page)
            }
        }

        /// 見回りを止める（画面から外されたとき）
        func stopWatching() {
            watchTask?.cancel()
            watchTask = nil
        }

        // MARK: - UIPageViewControllerDataSource

        func pageViewController(
            _ pageViewController: UIPageViewController,
            viewControllerBefore viewController: UIViewController
        ) -> UIViewController? {
            neighbor(of: viewController, offset: -1)
        }

        func pageViewController(
            _ pageViewController: UIPageViewController,
            viewControllerAfter viewController: UIViewController
        ) -> UIViewController? {
            neighbor(of: viewController, offset: 1)
        }

        // MARK: - UIPageViewControllerDelegate

        func pageViewController(
            _ pageViewController: UIPageViewController,
            willTransitionTo pendingViewControllers: [UIViewController]
        ) {
            isTransitionPending = true
            quietSinceWhileWaiting = nil
            // 途中に届く変更が無くても見回りを始める（didFinish が来なかったときに、印を下ろせるように）
            startWatching()
        }

        func pageViewController(
            _ pageViewController: UIPageViewController,
            didFinishAnimating finished: Bool,
            previousViewControllers: [UIViewController],
            transitionCompleted completed: Bool
        ) {
            isTransitionPending = false
            quietSinceWhileWaiting = nil

            // 「止まった」を知らせるのは、ここと、静まったときの見回りの合わせ直し（`applyIfQuiet`。didFinish が来なかった・
            // 記録が古かった道）の 2 か所だけ。ここで知らせるのは、次の 3 つがそろうときに限る。
            // - 払いが最後まで行った（completed。途中で戻ったときは、ページが変わっていない）
            // - 外の今のページと違う（同じページに止まったのを知らせると、外は何も変わらないのに数だけ増える）
            // - 止まったページが、待っている間に並びから抜けていない（抜けていたら知らせず、下の見回りで外の今のページへ合わせ直す）
            if completed,
               let page = displayedPage,
               page != requestedCurrent,
               requestedPages.contains(page)
            {
                requestedCurrent = page
                isOutsideMovePending = false
                onSettle(page)
            }
            // 待たせた変更は、ここで直に当てない（delegate の中で setViewControllers を呼ぶと、
            // UIPageViewController の後始末とぶつかることがあるため）。次の見回りで、静まっていれば当てる。
            // 途中で戻った（completed == false）ときも、ここを通るので当て忘れない
            startWatching()
        }

        // MARK: - 当てる（private）

        /// 外から受け取った並びと今のページを当てる（途中でないときだけ呼ぶ）
        ///
        /// - 今のページが並びにあれば、次のどちらかのときだけアニメーションなしで移す
        ///   - `UIPageViewController` の記録（`displayedPage`）が違う
        ///   - 位置から測った見えているページが違う（1 枚にぴったり止まっていて測れたときだけ比べる。動いている途中・測れないときは記録だけで決める）
        ///
        ///   両方を見るのは、記録だけ古い（画面は合っている）・画面だけ違う、のどちらも直すため（Coordinator の説明の「備え」）。
        ///   記録だけ古いときも、入れ物は新しく作って置き直す（同じ入れ物を 2 か所に置くと UIPageViewController が壊れるため）。
        ///   見えているページも記録も同じなら `setViewControllers` を呼ばない
        /// - 今のページが無い・並びに無いときは、空の画面を 1 枚置く（`UIPageViewController` は 0 枚を受け付けないため）
        /// - 並びが変わったら dataSource を入れ直す（読み足しの前に「次は無い」と覚えられていると、読み足しても進めないため）
        /// - 当て終わったら、外の変更を待つ印（`isOutsideMovePending`）を下ろす
        ///
        /// ここからは `onSettle` を呼ばない（`receive` を通じて `updateUIViewController` から同期で呼ばれるため）。
        private func applyRequested() {
            guard let pageViewController else { return }
            let pagesChanged = shownPages != requestedPages
            shownPages = requestedPages

            if let target = requestedCurrent, shownPages.contains(target) {
                var isVisiblePageDifferent = false
                if case let .settled(visiblePage) = visiblePageReading() {
                    isVisiblePageDifferent = visiblePage != target
                }
                if displayedPage != target || isVisiblePageDifferent {
                    pageViewController.setViewControllers([makeHost(for: target)], direction: .forward, animated: false)
                }
            } else if displayedPage != nil || pageViewController.viewControllers?.isEmpty ?? true {
                pageViewController.setViewControllers([makeBlankPage()], direction: .forward, animated: false)
            }

            if pagesChanged {
                // nil を挟んで入れ直すと、UIPageViewController は覚えた前後を捨て、次の払いで前後を聞き直す
                pageViewController.dataSource = nil
                pageViewController.dataSource = self
            }
            // 外から届いた今のページは、ここで当て終わった（空の画面を置いた・何も変えなかった場合も含む）
            isOutsideMovePending = false
        }

        // MARK: - 見回り（private）

        /// 待たせた変更を当てるための見回りを始める（もう回っていれば何もしない）
        ///
        /// 見回りは、途中の間と、待たせた変更・見えているページへの合わせ直しが残る間だけ回し、当て終わったら止める（ふだんは何も回さない）。
        private func startWatching() {
            guard watchTask == nil else { return }
            watchTask = Task { [weak self] in
                while !Task.isCancelled {
                    do {
                        try await Task.sleep(nanoseconds: SkyGazePagerTiming.watchIntervalNanoseconds)
                    } catch {
                        // 取り消された（画面から外された）。見回りをやめる
                        return
                    }
                    guard let self else { return }
                    if self.applyIfQuiet() {
                        self.watchTask = nil
                        return
                    }
                }
            }
        }

        /// 途中でなくなっていれば、見えているページへ記録を合わせ直してから、待たせた変更を当てる
        ///
        /// 印が立っている・見えているページがずれている間は、スクロールが静まってから `lostFinishGraceSeconds` まで待ち、
        /// 越えたら進む（印が立っていたなら、didFinish は失われたとみなして下ろす）。
        /// 進むとき、見えているページが外の今のページと違えば、見えているページの方に記録を合わせ、`onSettle` を 1 回呼ぶ
        /// （Coordinator の説明の「didFinish が来ない・記録が古い道への備え」）。
        /// - Returns: 当てたら true（見回りを止めてよい）
        private func applyIfQuiet() -> Bool {
            if isScrollBusy {
                quietSinceWhileWaiting = nil
                return false
            }
            // 印の値は、下ろす前に写しておく（見失いを数えるか・「見失いの直後か」をログに出すのに使う）
            let wasTransitionPending = isTransitionPending
            var isVisiblePageMisaligned = false
            if case .misaligned = visiblePageReading() {
                isVisiblePageMisaligned = true
            }
            if wasTransitionPending || isVisiblePageMisaligned {
                let now = CACurrentMediaTime()
                guard let quietSince = quietSinceWhileWaiting else {
                    quietSinceWhileWaiting = now
                    return false
                }
                guard now - quietSince >= SkyGazePagerTiming.lostFinishGraceSeconds else { return false }
                if wasTransitionPending {
                    isTransitionPending = false
                    #if DEBUG
                        SkyGazePagerDiagnostics.recordLostFinish()
                        print("⚠️ SkyGazePager: willTransitionTo の後に didFinishAnimating が来ないまま静まったので、印を下ろした（displayedPage=\(String(describing: displayedPage))）")
                    #endif
                } else {
                    // ずれだけで上限を越えたときは、見失いとして数えない（印は立っていないので、didFinish を失ってはいない）
                    #if DEBUG
                        print("⚠️ SkyGazePager: スクロールが静まって \(SkyGazePagerTiming.lostFinishGraceSeconds) 秒たっても、見えているページが 1 枚にぴったり止まっていないので、待つのをやめて進む（displayedPage=\(String(describing: displayedPage))）")
                    #endif
                }
            }
            quietSinceWhileWaiting = nil

            // 見えているページが外の今のページと違い、まだ知らせていなければ、見えているページの方に記録を合わせて知らせる（引き戻さない）。
            // `requestedCurrent` を先に変えるのは、`onSettle` の受け手が今のページを同期で変える前提で、続く applyRequested で古い今のページへ戻さないため
            if let page = unreportedVisiblePage {
                #if DEBUG
                    SkyGazePagerDiagnostics.recordQuietCorrection()
                    print("⚠️ SkyGazePager: 静まったときに見えているページが外の今のページと違ったので、見えているページに合わせ直した（外の今=\(String(describing: requestedCurrent))・displayedPage=\(String(describing: displayedPage))・見えている=\(page)・見失いの直後=\(wasTransitionPending)）")
                #endif
                requestedCurrent = page
                onSettle(page)
            }
            applyRequested()
            return true
        }

        // MARK: - 判定（private）

        /// 払っている途中か（Coordinator の説明の「払っている途中」）
        private var isMoving: Bool {
            isTransitionPending || isScrollBusy
        }

        /// 中のスクロールが、指で触られている・引かれている・減速している
        ///
        /// スクロールが見つからなければ静まっているとみなす（その場合は印だけで決める）。
        private var isScrollBusy: Bool {
            guard let scrollView = findScrollView() else { return false }
            return scrollView.isTracking || scrollView.isDragging || scrollView.isDecelerating
        }

        /// `UIPageViewController` の中のスクロールを探す（内部の型の名前には頼らず、公開の型 `UIScrollView` で探す）
        private func findScrollView() -> UIScrollView? {
            if let scrollView {
                return scrollView
            }
            guard let view = pageViewController?.view else { return nil }
            let found = view.subviews.lazy.compactMap { $0 as? UIScrollView }.first
            scrollView = found
            return found
        }

        /// `UIPageViewController` が記録している今のページ（`viewControllers` の先頭。空の画面なら nil）
        ///
        /// 画面に見えているページとは限らない。iOS 27 のシミュレーターで、合わせ直しが起きた 8 回とも、これが見えているページより 1 枚古かった
        /// （12/17 に測った。なぜ古く残るか＝UIKit の中の理由は未確認。Coordinator の説明の「備え」）。画面に見えているページは `visiblePageReading()` で測る。
        private var displayedPage: SkyGazePage? {
            (pageViewController?.viewControllers?.first as? PageHost)?.page
        }

        /// 画面に見えているページを位置から測った結果（`visiblePageReading()`）
        private enum VisiblePageReading {
            /// （ア）1 枚にぴったり止まっている、ページの入れ物（`PageHost`）のページ
            case settled(SkyGazePage)
            /// （イ）真ん中のページがずれている（まだ動いている途中）
            case misaligned
            /// （ウ）測れない（window に載っていない・空の画面・真ん中に重なる子が無い）。今までどおりの動きに落とし、待ち続けない
            case unmeasurable
        }

        /// 画面に本当に見えているページを、位置から測る（`displayedPage` の記録とは別の道）
        ///
        /// 子の view のうち、読み込み済み・window に載っている・隠れていない・枠（ページ送りの view の座標に直したもの）が
        /// 真ん中の点を含むものを選ぶ（複数なら、上端のずれが小さい方）。見本の計測（`SkyGazePagerSampleProbe` の `measure(in:)`）と
        /// 同じ考え方で、公開の型と値だけを使う（内部の型の名前に頼らない）。view を読み込ませないよう `viewIfLoaded` だけを読む。
        /// 選んだ子が入れ物（`PageHost`）でなければ、ずれに関係なく（ウ）にする（空の画面で待ち続けないため）。
        private func visiblePageReading() -> VisiblePageReading {
            guard let pageViewController,
                  let container = pageViewController.viewIfLoaded,
                  container.window != nil else { return .unmeasurable }
            let center = CGPoint(x: container.bounds.midX, y: container.bounds.midY)
            var best: (child: UIViewController, offset: CGFloat)?
            for child in pageViewController.children {
                guard let view = child.viewIfLoaded, view.window != nil, !view.isHidden else { continue }
                let frame = view.convert(view.bounds, to: container)
                guard frame.contains(center) else { continue }
                let offset = frame.minY - container.bounds.minY
                if let current = best, abs(current.offset) <= abs(offset) {
                    continue
                }
                best = (child, offset)
            }
            guard let best, let host = best.child as? PageHost else { return .unmeasurable }
            guard abs(best.offset) <= SkyGazePagerPosition.settledOffsetTolerance else { return .misaligned }
            return .settled(host.page)
        }

        /// 画面に見えているのに、外へまだ知らせていないページ（無ければ nil）
        ///
        /// 次が全部そろうときだけ返す（Coordinator の説明の「備え」の 3）。読むだけで、何も変えない（`receive` からも読むため）。
        /// - 外から今のページが変わって、まだ当てていない間ではない（`isOutsideMovePending`。外の変更を優先する）
        /// - 見えているページが、1 枚にぴったり止まったページの入れ物として測れた（（ア））
        /// - 外の今のページ（`requestedCurrent`）と違う
        /// - 外から最後に受け取った並び（`requestedPages`）にある（並びから抜けたページは知らせず、外の今のページへ移す）
        private var unreportedVisiblePage: SkyGazePage? {
            guard !isOutsideMovePending,
                  case let .settled(page) = visiblePageReading(),
                  page != requestedCurrent,
                  requestedPages.contains(page) else { return nil }
            return page
        }

        // MARK: - 入れ物を作る（private）

        /// 並びの中で、渡された入れ物から `offset` だけ離れたページの入れ物を作る
        ///
        /// 前後は、今見せている並び（`shownPages`）で答える。入れ物のページが並びに無い（抜けた）なら nil。
        private func neighbor(of viewController: UIViewController, offset: Int) -> UIViewController? {
            guard let host = viewController as? PageHost,
                  let index = shownPages.firstIndex(of: host.page) else { return nil }
            let neighborIndex = index + offset
            guard shownPages.indices.contains(neighborIndex) else { return nil }
            return makeHost(for: shownPages[neighborIndex])
        }

        /// 1 枚の入れ物を作る（毎回新しく作る。同じ入れ物を 2 か所に置くと UIPageViewController が壊れるため）
        private func makeHost(for page: SkyGazePage) -> PageHost {
            PageHost(page: page, rootView: content(page))
        }

        /// ページが無いときに置く空の画面（前後を持たない）
        private func makeBlankPage() -> UIViewController {
            let blank = UIViewController()
            blank.view.backgroundColor = .clear
            return blank
        }
    }
}

// MARK: - 待ち時間

/// `SkyGazePager` の待ち時間（総称型の中には static な値を置けないので、外に置く）
private enum SkyGazePagerTiming {
    /// 途中でなくなったかを見直す間隔（約 1/30 秒）
    static let watchIntervalNanoseconds: UInt64 = 33_000_000
    /// スクロールが静まってから、didFinishAnimating が来ない・見えているページがずれたまま、のときに待つ上限（秒。Coordinator の説明の「備え」）
    static let lostFinishGraceSeconds: CFTimeInterval = 1.0
}

// MARK: - 位置の許し

/// `SkyGazePager` が、見えているページを位置から測るときの許し（総称型の中には static な値を置けないので、外に置く）
private enum SkyGazePagerPosition {
    /// 真ん中のページの上端のずれ（絶対値）がこれ以下なら、1 枚にぴったり止まっているとみなす（pt。見本の計測の許しと同じ 0.5）
    static let settledOffsetTolerance: CGFloat = 0.5
}

// MARK: - 判定用の数（DEBUG だけ）

#if DEBUG
    /// sky-gaze 4.1（めくりの形を決める）の判定用の数 ⭐️（DEBUG だけ）
    ///
    /// 「印が立ったまま残る」と「静まったときに、見えているページが外の今のページと違う」が実際に起きたかを、見本の画面から数えられるようにする。
    /// 後者は見回りが見えているページへ合わせ直す（Coordinator の説明の「備え」）ので画面では気づきにくいが、知らせ（`onSettle`）が遅れる
    /// （印が立ったまま残った後なら、静まってから約 1 秒。そうでなければ次の見回りの約 33 ms）。
    /// 前者は、見えているページが外の今のページと同じなら合わせ直しを伴わない（印を下ろすだけ）ので、2 つを別に数える。
    @MainActor
    enum SkyGazePagerDiagnostics {
        /// willTransitionTo の後、スクロールが静まっても didFinishAnimating が来ず、見張りが印を下ろした回数
        fileprivate(set) static var lostFinishCount = 0
        /// 見回りが、静まったときに見えているページへ記録を合わせ直した回数（見回りから `onSettle` を呼んだ回数）
        fileprivate(set) static var quietCorrectionCount = 0

        /// 見張りが印を下ろしたことを数える
        fileprivate static func recordLostFinish() {
            lostFinishCount += 1
        }

        /// 見回りが見えているページへ記録を合わせ直したことを数える
        fileprivate static func recordQuietCorrection() {
            quietCorrectionCount += 1
        }
    }
#endif
