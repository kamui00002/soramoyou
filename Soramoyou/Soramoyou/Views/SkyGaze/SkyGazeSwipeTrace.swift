//
//  SkyGazeSwipeTrace.swift
//  Soramoyou
//
//  「払ってもページが替わらない」ときに、払いがどこまで届いたかを記録する係（sky-gaze 10.8・DEBUG だけ） ⭐️
//
//  見本（-SkyGazeAdSample）に `-SkyGazeSwipeTrace` を足したときだけ動く。見るだけで、払いにもページ送りにも手を出さない。
//  記録する順: touch（窓に指が届いた）→ pan（縦のスクロールが引かれた）→ offset（動いた幅）→ 今のページ（UI テストが別に読む）
//

#if DEBUG
    import Combine
    import UIKit
    import UIKit.UIGestureRecognizerSubclass

    /// 払いの記録係 ⭐️（DEBUG だけ）
    @MainActor
    final class SkyGazeSwipeTrace: NSObject {
        static let shared = SkyGazeSwipeTrace()
        static let isEnabled = ProcessInfo.processInfo.arguments.contains("-SkyGazeSwipeTrace")

        /// UI テストが記録を読む識別子
        static let identifier = "SkyGazeSwipeTrace.log"
        /// 残す記録の数（古い物から捨てる）
        private static let maxEntries = 60

        // MARK: - State（private）

        private let startTime = CACurrentMediaTime()
        private var entries: [String] = []
        private weak var scrollView: UIScrollView?
        private weak var pageViewController: UIPageViewController?
        private weak var window: UIWindow?
        private var observations: [NSKeyValueObservation] = []
        private var modelChanges: AnyCancellable?
        /// 払っている間と、その後に動いた範囲
        private var offsetRange: ClosedRange<CGFloat>?

        // MARK: - 始める

        /// 投稿の並びなどが変わったことも記録する（中身は読まない）
        func watch(_ viewModel: SkyGazeViewModel) {
            guard Self.isEnabled, modelChanges == nil else { return }
            modelChanges = viewModel.objectWillChange.sink { [weak self] _ in
                MainActor.assumeIsolated { self?.add("model") }
            }
        }

        /// 縦のページ送りを見つけて見張る（作り直されていたら付け直す。何度呼んでもよい）
        func attachIfNeeded() {
            guard Self.isEnabled else { return }
            let windows = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
            for window in windows {
                guard let found = Self.findPager(in: window) else { continue }
                watchTouches(in: window)
                if found.scrollView !== scrollView {
                    watchScroll(found.scrollView, of: found.pager)
                }
                return
            }
        }

        // MARK: - 見張る（private）

        private func watchTouches(in window: UIWindow) {
            guard window !== self.window else { return }
            self.window = window
            let watcher = SkyGazeTouchWatcher { [weak self] in self?.add($0) }
            watcher.cancelsTouchesInView = false
            watcher.delaysTouchesBegan = false
            watcher.delaysTouchesEnded = false
            window.addGestureRecognizer(watcher)
            // 記録は、描き直しを起こさないように、読まれたときに初めて文にする
            let label = SkyGazeTraceLabel(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
            label.text = { [weak self] in self?.summary ?? "" }
            label.isUserInteractionEnabled = false
            label.isAccessibilityElement = true
            label.accessibilityIdentifier = Self.identifier
            window.addSubview(label)
        }

        private func watchScroll(_ scrollView: UIScrollView, of pager: UIPageViewController) {
            self.scrollView?.panGestureRecognizer.removeTarget(self, action: #selector(panChanged))
            self.scrollView = scrollView
            pageViewController = pager
            scrollView.panGestureRecognizer.addTarget(self, action: #selector(panChanged))
            observations = [
                scrollView.observe(\.contentOffset) { [weak self] view, _ in
                    MainActor.assumeIsolated { self?.offsetChanged(view.contentOffset.y) }
                },
            ]
            add("attached \(state)")
        }

        @objc private func panChanged(_ pan: UIPanGestureRecognizer) {
            let y = Int(pan.translation(in: pan.view).y)
            let speed = Int(pan.velocity(in: pan.view).y)
            switch pan.state {
            case .began:
                offsetRange = nil
                add("pan began \(state)")
            case .ended:
                add("pan ended y=\(y) v=\(speed) \(state)")
            case .cancelled:
                add("pan CANCELLED y=\(y) v=\(speed) \(state)")
            case .failed:
                add("pan failed")
            default:
                break
            }
        }

        private func offsetChanged(_ y: CGFloat) {
            guard let range = offsetRange else {
                offsetRange = y ... y
                return
            }
            offsetRange = min(range.lowerBound, y) ... max(range.upperBound, y)
        }

        /// スクロールの今の状態（前後のページが用意されているかの手がかり）
        private var state: String {
            guard let scrollView else { return "no scroll" }
            let inset = scrollView.contentInset
            return "[off \(Int(scrollView.contentOffset.y)) size \(Int(scrollView.contentSize.height))"
                + " inset \(Int(inset.top))/\(Int(inset.bottom)) children \(pageViewController?.children.count ?? 0)"
                + " enabled \(scrollView.isScrollEnabled) dec \(scrollView.isDecelerating)]"
        }

        private func add(_ text: String) {
            entries.append("\(Int((CACurrentMediaTime() - startTime) * 1000)) \(text)")
            if entries.count > Self.maxEntries {
                entries.removeFirst(entries.count - Self.maxEntries)
            }
        }

        private var summary: String {
            let range = offsetRange.map { "\(Int($0.lowerBound))...\(Int($0.upperBound))" } ?? "none"
            return (entries + ["now \(state) moved \(range)"]).joined(separator: " | ")
        }

        // MARK: - 探す（private）

        private static func findPager(in view: UIView) -> (scrollView: UIScrollView, pager: UIPageViewController)? {
            if let pager = view.next as? UIPageViewController, pager.navigationOrientation == .vertical,
               let scrollView = view.subviews.lazy.compactMap({ $0 as? UIScrollView }).first
            {
                return (scrollView, pager)
            }
            return view.subviews.lazy.compactMap(findPager).first
        }
    }

    /// 窓に届いた指を記録するだけの見張り（認識はせず、いつも失敗で終わる）
    private final class SkyGazeTouchWatcher: UIGestureRecognizer {
        private let report: (String) -> Void
        private var startY: CGFloat = 0
        private var moveCount = 0

        init(report: @escaping (String) -> Void) {
            self.report = report
            super.init(target: nil, action: nil)
        }

        override func canPrevent(_: UIGestureRecognizer) -> Bool { false }
        override func canBePrevented(by _: UIGestureRecognizer) -> Bool { false }

        override func touchesBegan(_ touches: Set<UITouch>, with _: UIEvent) {
            guard let touch = touches.first else { return }
            startY = touch.location(in: view).y
            moveCount = 0
            report("touch began y=\(Int(startY)) on \(touch.view.map { "\(type(of: $0))".prefix(40) } ?? "nil")")
        }

        override func touchesMoved(_: Set<UITouch>, with _: UIEvent) {
            moveCount += 1
        }

        override func touchesEnded(_ touches: Set<UITouch>, with _: UIEvent) {
            let y = touches.first?.location(in: view).y ?? 0
            report("touch ended dy=\(Int(y - startY)) moves=\(moveCount)")
            state = .failed
        }

        override func touchesCancelled(_: Set<UITouch>, with _: UIEvent) {
            report("touch CANCELLED moves=\(moveCount)")
            state = .failed
        }
    }

    /// 読まれたときに文を作る、見えない札
    private final class SkyGazeTraceLabel: UIView {
        var text: () -> String = { "" }

        override var accessibilityLabel: String? {
            get { text() }
            set {}
        }
    }
#endif
