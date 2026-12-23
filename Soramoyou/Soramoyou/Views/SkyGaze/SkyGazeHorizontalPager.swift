//
//  SkyGazeHorizontalPager.swift
//  Soramoyou
//
//  「空を仰ぐ」の中の横めくり（自前の UIScrollView のページ送りを包んだもの） ⭐️
//
//  縦のページ送り `SkyGazePager` の中に `TabView(.page)` の横めくりを置くと、縦から 30〜40 度の速い斜めの払いで、
//  縦にも横にも動かないことがあった（iOS 27 のシミュレーターと iPhone 17 Pro の指で起きた。横めくりの無いページでは起きない）。
//
//  この部品は `TabView(.page)` の代わりの横のページ送りで、中のスクロール（`SkyGazeHorizontalPagingScrollView`）が、
//  縦寄りの払い（縦から 45 度未満）を自分の pan の始まりで断る（`gestureRecognizerShouldBegin(_:)` で false を返す）。
//  断られた pan は失敗し、外の縦のページ送りの pan が払いを取れる。12/17 に iOS 27・iPhone 18 Pro のシミュレーターで測った
//  （長さ 231pt・0.115 秒の払いを各マス 3 回）。縦から 30・40 度は、TabView では縦に 1 回も進まず、この部品では 6 マス 18 回とも縦に進んだ。
//  50・60 度は横にめくれる（横の先が無い端の 50 度だけ、どちらにも動かない）。iPhone の指では、この部品をまだ測っていない（未確認）。
//  なぜ TabView では外の縦の pan が始まれないのか（UIKit の中の理由）は未確認のまま。
//
//  中の横めくりはこの部品にする（sky-gaze の design.md「縦のページ送り」の守ること 6）。今使っているのは 2 か所。色の見本（`SkyGazePagerSampleView`）と、
//  本番の 1 枚の中身（`SkyGazeSlideView`。複数枚の投稿の横めくり・5.3）。
//  本番の画面でも使うので `#if DEBUG` では包まない。
//

import SwiftUI
import UIKit

// MARK: - 横のページ送り

/// 「空を仰ぐ」の中の横めくり ⭐️
///
/// `TabView(selection:)` ＋ `.tabViewStyle(.page(indexDisplayMode: .never))` の代わりに使う。次を守る。
/// - 位置を外から決めるのは、作るときの 1 回だけ（`initialIndex`）。その後の SwiftUI の更新では位置に触らない
///   （払っている途中に、更新で位置を引き戻さないため）
/// - 何枚目に止まったかは、止まったときに、前に知らせた枚目と違えば 1 回だけ `onIndexChange` で知らせる
/// - 枠の大きさが変わったら（回転など）、今のページ（最後に止まったページ）の位置にぴったり合わせ直す
/// - 中身は 1 枚ずつ `UIHostingController` に入れ、容器（`PagerController`）の子として付ける。
///   全部のページを最初に作る（枚数が少ない前提。見本は 3 枚・本番は最大 10 枚＝投稿の写真は 10 枚まで
///   （`firestore.rules` の `isValidPost`・`PostView` の選べる枚数）。10 枚で入れ物を全部作る重さは、5.4 の 100 回の通し
///   （途中に 10 枚の投稿が混ざる。メモリを測る位置の前後は横長 1 枚）が落ちず、メモリが増え続けないことで見ただけ（時間は測っていない））
/// - 画面の外のページは隠す（読み上げの木に、見えていないページの文字を載せないため。`PagerController` の `updatePageVisibility()`）
///
/// 安全領域: 中身の `UIHostingController` は、画面の中の位置から安全領域を受け取る（スクロールは `contentInsetAdjustmentBehavior = .never`
/// なので、中身の安全領域を減らさない）。外側で `.ignoresSafeArea()` を付ければ、中身の色を `.ignoresSafeArea()` で画面の端まで塗れる。
/// 見本の横めくりのページ（横 1/3・横 2/3 の 2 枚）は、`TabView(...).ignoresSafeArea()` の形と 1 画素も違わなかった
/// （12/17・iPhone 18 Pro のシミュレーター）。横向き・ほかの機種は未確認。
struct SkyGazeHorizontalPager<Content: View>: UIViewControllerRepresentable {
    // MARK: - Properties

    /// ページの数
    let pageCount: Int
    /// 最初に見せるページ（0 始まり。範囲の外なら端に寄せる。作るときに 1 回だけ使う）
    let initialIndex: Int
    /// 止まったページが、前に知らせたページ（はじめは最初のページ）と違ったときに 1 回だけ呼ぶ（0 始まり）
    ///
    /// スクロールの delegate の知らせ（止まった）から呼ぶ。`updateUIViewController` から同期で呼ばれる道の外にある
    /// （SwiftUI の更新の途中で外の状態を変えないため）。
    let onIndexChange: @MainActor (Int) -> Void
    /// 1 枚の中身を作る（0 始まりの番号を渡す）
    let content: @MainActor (Int) -> Content

    // MARK: - Initialization

    /// 初期化
    /// - Parameters:
    ///   - pageCount: ページの数
    ///   - initialIndex: 最初に見せるページ（0 始まり。作るときに 1 回だけ使う）
    ///   - onIndexChange: 止まったページが前と違ったときに 1 回だけ呼ぶ
    ///   - content: 1 枚の中身
    init(
        pageCount: Int,
        initialIndex: Int,
        onIndexChange: @escaping @MainActor (Int) -> Void,
        @ViewBuilder content: @escaping @MainActor (Int) -> Content
    ) {
        self.pageCount = pageCount
        self.initialIndex = initialIndex
        self.onIndexChange = onIndexChange
        self.content = content
    }

    // MARK: - UIViewControllerRepresentable

    func makeUIViewController(context: Context) -> PagerController {
        PagerController(
            pageCount: pageCount,
            initialIndex: initialIndex,
            onIndexChange: onIndexChange,
            content: content
        )
    }

    func updateUIViewController(_ controller: PagerController, context: Context) {
        // 知らせ先と中身の作り方は、毎回新しいものに替える（外の状態を写した最新のクロージャを使うため）
        controller.onIndexChange = onIndexChange
        controller.content = content
        // `initialIndex` はここでは使わない（作った後の位置は、利用者の払いだけで決める。払っている途中に引き戻さないため）
        controller.update(pageCount: pageCount)
    }

    // MARK: - 容器

    /// 横のスクロールと、1 枚ずつの中身（`UIHostingController`）を子として持つ容器 ⭐️
    ///
    /// スクロールの `delegate` にはなるが、スクロールの pan の `delegate` は差し替えない
    /// （UIKit のヘッダーが「差し替えない」と書いている。差し替えると UIScrollView が動かなくなる）。
    /// 縦寄りの払いを断るのは、pan の delegate でなく、スクロールの下位クラスの `gestureRecognizerShouldBegin(_:)`。
    @MainActor
    final class PagerController: UIViewController, UIScrollViewDelegate {
        // MARK: - 外から受け取るもの

        /// 止まったページが前と違ったときの知らせ先
        var onIndexChange: @MainActor (Int) -> Void
        /// 1 枚の中身を作る
        var content: @MainActor (Int) -> Content

        // MARK: - State（private）

        /// 横のスクロール（縦寄りの払いを、自分の pan の始まりで断る。init で作る）
        private let scrollView: SkyGazeHorizontalPagingScrollView
        /// 1 枚ずつの中身の入れ物（並びの順＝ページの番号の順）
        private var hosts: [UIHostingController<Content>] = []
        /// ページの数（外から最後に受け取った値。0 未満は 0 にする）
        private var pageCount: Int
        /// 今のページ（0 始まり）。最後に止まって知らせたページ（はじめは最初のページ）
        ///
        /// 枠の大きさが変わったときは、この位置に合わせ直す。知らせるかどうかも、これと比べて決める（変わっていれば 1 回だけ）。
        private var currentIndex: Int
        /// 最後に並べ直したときの枠の大きさ（まだ並べていなければ .zero）
        ///
        /// 大きさが変わったときだけ位置を合わせ直す。スクロールの最中もレイアウトは何度も走りうるので、
        /// 毎回合わせ直すと、払いを自分で引き戻してしまうため。
        private var laidOutSize: CGSize = .zero
        /// ページの数が変わって、中身の枠とスクロールの中身の大きさを並べ直す必要がある間だけ立つ印
        private var needsPageFrames = false
        /// ページの数が減って今のページが無くなり、位置を合わせ直す必要がある間だけ立つ印
        private var needsOffsetReset = false
        /// 自分で位置や大きさを変えている間だけ立つ印（その間に届く `scrollViewDidScroll` で知らせないため）
        private var isAdjustingLayout = false

        // MARK: - Initialization

        /// 初期化
        /// - Parameters:
        ///   - pageCount: ページの数
        ///   - initialIndex: 最初に見せるページ（範囲の外なら端に寄せる）
        ///   - onIndexChange: 止まったページが前と違ったときの知らせ先
        ///   - content: 1 枚の中身を作る
        init(
            pageCount: Int,
            initialIndex: Int,
            onIndexChange: @escaping @MainActor (Int) -> Void,
            content: @escaping @MainActor (Int) -> Content
        ) {
            let count = max(pageCount, 0)
            scrollView = SkyGazeHorizontalPagingScrollView()
            self.pageCount = count
            // `Self` でなく型の名前で呼ぶ（super.init の前なので、self を通さずに呼ぶため）
            currentIndex = PagerController.clampedIndex(initialIndex, pageCount: count)
            self.onIndexChange = onIndexChange
            self.content = content
            super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        // MARK: - Lifecycle

        override func viewDidLoad() {
            super.viewDidLoad()
            // 1 枚ずつ止まる・横だけ・目盛りなし
            scrollView.isPagingEnabled = true
            scrollView.showsHorizontalScrollIndicator = false
            scrollView.showsVerticalScrollIndicator = false
            // 安全領域でスクロールの余白を足さない（足すと、中身の高さ＝枠の高さでも縦に動けてしまい、中身の安全領域も減るため）
            scrollView.contentInsetAdjustmentBehavior = .never
            // 縦には動かない（中身の高さも枠の高さにそろえる。`layoutPages()`）
            scrollView.alwaysBounceVertical = false
            // ステータスバーのタップで、先頭へ動かす相手にならない（2026-12-19 指揮の決定）。
            // 外の縦のページ送りの中のスクロールも false にしている（`SkyGazePager` の `attach(to:)`）。こちらが true のままだと、
            // 横めくりのページでは、窓の中で true のスクロールがこれ 1 つになり、ステータスバーのタップを受ける相手になる
            // （直す前に見本で測ると、6 枚目でこれだけが true だった。12/19。タップで何が起きるかは確かめていない）
            scrollView.scrollsToTop = false
            // スクロールの delegate になる（止まったことを知るため）。pan の delegate は差し替えない
            scrollView.delegate = self
            view.addSubview(scrollView)
            syncHosts()
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            layoutPages()
        }

        // MARK: - 包みから呼ぶ口

        /// 外からページの数を受け取り、中身を今の作り方で描き直す（位置は変えない）
        ///
        /// ページの数が変わったときは、中身を足し引きして並べ直す。今のページが無くなったら最後のページへ寄せるが、
        /// そのときは知らせない（`updateUIViewController` から同期で呼ばれる道なので、外の状態を変えないため）。
        /// 色の見本では数が変わらない。本番では `SkyGazeSlideView` が写真の数を渡すので、数が変わると通る
        /// （見ているのは単体の 1 本だけ。UI テストと実機では未確認）。
        /// - Parameter newCount: ページの数
        func update(pageCount newCount: Int) {
            let count = max(newCount, 0)
            if count != pageCount {
                pageCount = count
                let clamped = PagerController.clampedIndex(currentIndex, pageCount: count)
                if clamped != currentIndex {
                    currentIndex = clamped
                    needsOffsetReset = true
                }
                needsPageFrames = true
                viewIfLoaded?.setNeedsLayout()
            }
            // まだ view を読んでいなければ、ここでは何もしない（`viewDidLoad` で、今の数と作り方で作る）
            guard isViewLoaded else { return }
            syncHosts()
        }

        // MARK: - UIScrollViewDelegate

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            updatePageVisibility()
            // 下の 3 つの「止まった」の知らせが来なかったときの備え（例: 減速の途中で指を置いて止め、離したとき。
            // その道で didEndDecelerating が来るかは未確認）。指も減速も無い・1 枚にぴったり止まっている、のときだけ知らせる
            reportSettledPage(requiresIdle: true)
        }

        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            // 減速しないなら、ここで止まっている（減速するなら didEndDecelerating を待つ）
            if !decelerate {
                reportSettledPage(requiresIdle: false)
            }
        }

        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
            reportSettledPage(requiresIdle: false)
        }

        func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
            // 自分では動きつきで位置を変えないが、VoiceOver のページ送りなど、外から動きつきで動いたときのため（来るかは未確認）
            reportSettledPage(requiresIdle: false)
        }

        // MARK: - 並べる（private）

        /// 中身の入れ物を、ページの数にそろえる（足りなければ足し、多ければ外す）。残る入れ物は、今の作り方で描き直す
        ///
        /// 子の付け外しは、UIKit のヘッダーの順で行う。
        /// - 付ける: `addChild` → view を足す → `didMove(toParent:)`
        /// - 外す: `willMove(toParent: nil)` → view を外す → `removeFromParent`
        private func syncHosts() {
            while hosts.count > pageCount, let host = hosts.popLast() {
                host.willMove(toParent: nil)
                host.view.removeFromSuperview()
                host.removeFromParent()
            }
            for (index, host) in hosts.enumerated() {
                host.rootView = content(index)
            }
            while hosts.count < pageCount {
                let host = UIHostingController(rootView: content(hosts.count))
                // 入れ物の地の色は透明にする（`TabView(.page)` のページと同じく、中身が塗らないところは後ろが見えるように）
                host.view.backgroundColor = .clear
                addChild(host)
                scrollView.addSubview(host.view)
                host.didMove(toParent: self)
                hosts.append(host)
                needsPageFrames = true
            }
        }

        /// 枠の大きさに合わせて、スクロールと中身を並べる
        ///
        /// - 枠の大きさが変わったとき: 全部を並べ直し、今のページ（`currentIndex`）の位置にぴったり合わせ直す
        /// - ページの数だけが変わったとき: 中身の枠とスクロールの中身の大きさだけを並べ直す（位置は、今のページが無くなったときだけ合わせ直す）
        /// - どちらでもないとき: 何もしない（スクロールの最中に何度も走っても、位置を引き戻さない）
        private func layoutPages() {
            let size = view.bounds.size
            // まだ大きさが決まっていない（0）間は並べない（幅 0 では位置が決められないため）
            guard size.width > 0, size.height > 0 else { return }
            let sizeChanged = size != laidOutSize
            guard sizeChanged || needsPageFrames || needsOffsetReset else { return }

            isAdjustingLayout = true
            defer { isAdjustingLayout = false }

            if sizeChanged {
                scrollView.frame = view.bounds
            }
            for (index, host) in hosts.enumerated() {
                host.view.frame = CGRect(x: CGFloat(index) * size.width, y: 0, width: size.width, height: size.height)
            }
            // 中身の高さ＝枠の高さ（縦には動かない）
            scrollView.contentSize = CGSize(width: size.width * CGFloat(hosts.count), height: size.height)
            if sizeChanged || needsOffsetReset {
                scrollView.contentOffset = CGPoint(x: CGFloat(currentIndex) * size.width, y: 0)
            }
            laidOutSize = size
            needsPageFrames = false
            needsOffsetReset = false
            updatePageVisibility()
        }

        /// 画面に少しでも出ているページだけを見せ、画面の外のページは隠す（`isHidden`）
        ///
        /// 全部のページをスクロールに並べているので、隠さないと、画面の外のページの文字（「横 2 / 3」など）も読み上げの木に載り、
        /// 読み上げの文字で読む測る道具や VoiceOver が、見えていないページを拾ってしまう。
        /// `TabView(.page)` も、画面の外のページは読み上げに出さないと見ている（未確認）ので、それに合わせる。
        /// 隠すかどうかは位置が変わるたびに（`scrollViewDidScroll`・並べ直し）決め直す。`scrollViewDidScroll` はその位置で描かれる前に
        /// 呼ばれるので、払って出てくるページが一瞬欠けることは無いはず（未確認）。
        private func updatePageVisibility() {
            let visibleRect = scrollView.bounds
            for host in hosts {
                let overlap = host.view.frame.intersection(visibleRect)
                let isOnScreen = !overlap.isNull && overlap.width > SkyGazeHorizontalPagerPosition.visibleWidthTolerance
                // 同じ値を入れ直さない（読み上げの木を無駄に作り直させないため）
                if host.view.isHidden == isOnScreen {
                    host.view.isHidden = !isOnScreen
                }
            }
        }

        // MARK: - 知らせる（private）

        /// 1 枚にぴったり止まっていて、そのページが今のページと違えば、今のページにして 1 回だけ知らせる
        ///
        /// 自分で位置や大きさを変えている間（`isAdjustingLayout`）は知らせない（`updateUIViewController` から同期で呼ばれる道を含むため）。
        /// - Parameter requiresIdle: true なら、指で触られている・引かれている・減速している間は知らせない（`scrollViewDidScroll` からの備え）。
        ///   「止まった」の知らせ（didEndDecelerating など）からは false で呼び、状態を見ずに位置だけで決める
        ///   （その知らせの中で、スクロールの状態（減速している など）がもう下りているかは未確認。見ると、知らせ損ねうるため）
        private func reportSettledPage(requiresIdle: Bool) {
            guard !isAdjustingLayout else { return }
            if requiresIdle, scrollView.isTracking || scrollView.isDragging || scrollView.isDecelerating {
                return
            }
            guard let index = alignedIndex(), index != currentIndex else { return }
            currentIndex = index
            onIndexChange(index)
        }

        /// 今の位置が、どれか 1 枚にぴったり止まっていれば、その番号（ずれている・測れないときは nil）
        private func alignedIndex() -> Int? {
            let width = scrollView.bounds.width
            guard width > 0, !hosts.isEmpty else { return nil }
            let offset = scrollView.contentOffset.x
            let index = Int((offset / width).rounded())
            guard hosts.indices.contains(index),
                  abs(offset - CGFloat(index) * width) <= SkyGazeHorizontalPagerPosition.settledOffsetTolerance
            else { return nil }
            return index
        }

        /// 番号を、ページの範囲に寄せる（ページが無ければ 0）
        private static func clampedIndex(_ index: Int, pageCount: Int) -> Int {
            guard pageCount > 0 else { return 0 }
            return min(max(index, 0), pageCount - 1)
        }
    }
}

// MARK: - 中のスクロール

/// `SkyGazeHorizontalPager` の中の横のスクロール。縦寄りの払いを、自分の pan の始まりで断る ⭐️
///
/// pan が始まろうとすると、UIKit はスクロール自身の `gestureRecognizerShouldBegin(_:)` を聞いてくる
/// （UIScrollView の下位クラスでこの口を上書きする、広く使われている形）。ここを上書きして、縦寄りなら false を返す
/// （UIView・UIGestureRecognizer のヘッダー: false を返すと、その払いは失敗に移る）。
/// この上書きが効いていることは、見本の測定で確かめた（効かなければ、ほかに手を入れない TabView と同じく縦に進まないはずが、
/// 縦から 30・40 度は全部縦に進んだ。
/// ファイルの冒頭の説明）。ただし、スクロールが自分の pan の delegate だから呼ばれるのかは、UIScrollView のヘッダーに書かれていない
/// （「pan の delegate を差し替えない」とだけある）ので未確認。
/// pan の delegate は差し替えない。公開の API だけを使い、内部の型の名前や KVC には頼らない。
private final class SkyGazeHorizontalPagingScrollView: UIScrollView {
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        // 自分の pan のときだけ見る。それ以外は super に任せる。
        // UIView のヘッダーによると、この口は、指が当たった view として、ほかの払い（外の縦のスクロールの pan など）について
        // 聞かれることもある。そちらの答えは今までどおりにする（変えると、外の縦のめくりまで変わってしまうため）
        guard gestureRecognizer === panGestureRecognizer, isVerticalLeaning else {
            return super.gestureRecognizerShouldBegin(gestureRecognizer)
        }
        // 縦寄り。この pan は失敗し、外の縦のページ送りの pan が払いを取れる（見本で縦に進むことを確かめた。ファイルの冒頭の説明）
        return false
    }

    /// 自分の pan の動きが縦寄り（縦の成分が横より大きい＝縦から 45 度未満）か
    ///
    /// 向きの線は `SkyGazeHorizontalPagerDirection.verdict(for:)` の 1 か所だけに書く（45 度の線を 2 か所に書かないため）。
    /// 1. 始点からの動き（`translation`）で決める
    /// 2. 動きがまだ小さくて決まらない（6pt 未満。動き 0 を含む）なら、速さ（`velocity`）で決める。
    ///    速さ（pt/秒）を同じ見立てに通すのは、向きの線をそろえるため。6 のしきい値は、速さでは「ほぼ止まっている（6pt/秒 未満）」の意味になる
    /// 3. 速さでも決まらない（ほぼ止まっている）なら、縦寄りとはみなさない（super に任せる。減速の途中で指を置いて止める操作などを
    ///    断らないため）
    ///
    /// 座標は window（`nil`）で読む。スクロール自身や外のページは払いの間に動きうるが、window は動かないので、
    /// 画面の上の指の動きそのものを読める。
    private var isVerticalLeaning: Bool {
        let pan = panGestureRecognizer
        switch SkyGazeHorizontalPagerDirection.verdict(for: pan.translation(in: nil)) {
        case .vertical:
            return true
        case .notVertical:
            return false
        case .undecided:
            return SkyGazeHorizontalPagerDirection.verdict(for: pan.velocity(in: nil)) == .vertical
        }
    }
}

// MARK: - 向きの見立て

/// 払いが「縦寄りか」の見立て ⭐️（中のスクロールが、自分の pan を断るかを決めるのに使う）
///
/// 値も、45 度ちょうどの扱いも、前に縦のページ送りの側で使っていた見分け役（12/17 に外した）と同じ。
/// どの actor にも縛られない型にして、`verdict(for:)` を状態から切り離した関数にしている（後で単体の試験からそのまま呼べるように）。
enum SkyGazeHorizontalPagerDirection {
    /// 始点からの動きを見た見立て
    enum Verdict: Equatable {
        /// まだ動きが小さく、決めない
        case undecided
        /// 縦寄り（縦から 45 度未満）
        case vertical
        /// 縦寄りではない（45 度ちょうどを含む）
        case notVertical
    }

    /// 向きを決め始める、始点からの動きの長さ（pt）
    ///
    /// 小さすぎると、指を置いたときのわずかなぶれで向きを決めてしまうので、0 にはしない。
    /// 6pt は、前の見分け役の値をそのまま残している（値を変えずに移すため）。中のスクロールの pan が始まろうとする時点では、
    /// 指はふつうこれより長く動いている（`UIScrollView` の pan が動き出す長さは経験則で約 10pt。未確認）ので、多くは動きで決まり、
    /// 決まらないときだけ速さを見る（`SkyGazeHorizontalPagingScrollView` の `isVerticalLeaning`）。
    nonisolated static let decisionDistance: CGFloat = 6

    /// 始点からの動きで、見立てを決める（副作用なし・状態を持たない）
    /// - Parameter translation: 始点からの動き（x が横・y が縦。向きの正負は問わない）
    /// - Returns: 見立て
    nonisolated static func verdict(for translation: CGPoint) -> Verdict {
        let horizontal = abs(translation.x)
        let vertical = abs(translation.y)
        // 動きがまだ小さい間は決めない（置いた指のわずかなぶれで、向きを取り違えないように）
        guard hypot(horizontal, vertical) >= decisionDistance else { return .undecided }
        // 縦の成分が横より大きい＝縦から 45 度未満。ちょうど 45 度（同じ大きさ）は縦寄りとみなさない
        return vertical > horizontal ? .vertical : .notVertical
    }
}

// MARK: - 位置の許し

/// `SkyGazeHorizontalPager` が位置を見るときの許し（総称型の中には static な値を置けないので、外に置く）
private enum SkyGazeHorizontalPagerPosition {
    /// ページの左端と、見えている左端のずれ（絶対値）がこれ以下なら、1 枚にぴったり止まっているとみなす
    /// （pt。`SkyGazePager` が見えているページを位置から測るときの許しと同じ 0.5）
    static let settledOffsetTolerance: CGFloat = 0.5
    /// ページが画面に出ている幅がこれを超えたら「画面に出ている」とみなす（pt。止まっているときの、隣のページとの境目の小数の誤差で、
    /// 隣のページを読み上げに載せないため）
    static let visibleWidthTolerance: CGFloat = 0.5
}
