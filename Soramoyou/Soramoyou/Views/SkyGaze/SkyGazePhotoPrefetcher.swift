//
//  SkyGazePhotoPrefetcher.swift
//  Soramoyou
//
//  「空を仰ぐ」の写真の先読み ⭐️（sky-gaze 5.2）
//
//  2 つに分ける。
//  - 何を先読みするかを決める純関数（`SkyGazePhotoPrefetchPlan`）: 今のページの次の 2 ページのうち、
//    投稿のページの 1 枚目（`images.first`）で、URL で読む公開の写真（`PostImageSource.remote`）だけを返す
//  - 先読みを回す部品（`SkyGazePhotoPrefetcher`）: 上の結果を受け取り、新しく要るものだけ始め、要らなくなったものだけ止める
//
//  守ること（design.md「写真と余白」と「写真の読み方の細かい決め」）:
//  - 3 枚より先へは読まない。飛ばしたページ（投稿でない・URL で読まない写真）の分を、3 ページ目から補わない（要件 12 の 1）
//  - URL で読む公開の写真だけを先読みする。Storage のパスで読む写真は表示のときに読む
//    （キャッシュの行き先の決まり＝`KFImage.post` と `ImageDownloadService.storageRequest` の 2 か所を、3 か所目に写さないため）
//  - 縮め方は表示と同じ（`SkyGazePhotoLoading`）。違うと別物として扱われ、二度読む
//  - まだ要る先読みは止めない（止めて始め直すと、途中まで読んだ分を捨てて読み直すため）
//
//  本物の画面（`SkyGazeView`）が、5.4 からこの部品を持って先読みする URL を渡している。`SkyGazeViewModel` は変えない（`post(for:)` を外から渡す）。
//  本番の画面でも使うので `#if DEBUG` では包まない。
//

import Foundation
import Kingfisher

// MARK: - 何を先読みするか

/// 何を先読みするかを決める純関数 ⭐️
///
/// 状態を持たない。並び・今のページ・ページから投稿を引く口を受け取り、先読みする URL を「今のページに近い順」で返す。
enum SkyGazePhotoPrefetchPlan {
    // MARK: - Constants

    /// 今のページから先に見るページの数（次の 2 ページ。要件 12 の 1「次の 2 枚まで」）
    static let lookaheadPageCount = 2

    // MARK: - Public Methods

    /// 先読みする写真の URL を返す（副作用なし）
    ///
    /// 決まり:
    /// 1. 今のページが nil・並びに無い → 空
    /// 2. 今のページの次から `lookaheadPageCount` ページだけを見る（末尾を越えた分は無いものとする）
    /// 3. その中で、投稿のページ（`.post`）で、投稿が引けて、1 枚目（`images.first`）の読み方が `.remote(URL)` のものだけを残す。
    ///    `.finished`・`.loadFailed`・引けない投稿・写真の無い投稿・`.storage`・`.unavailable` は飛ばす（3 ページ目から補わない）
    /// 4. 同じ URL が 2 回出たら、近い方の 1 回だけにする
    /// - Parameters:
    ///   - pages: 並び
    ///   - currentPage: 今のページ
    ///   - post: ページから投稿を引く口（`SkyGazeViewModel.post(for:)` と同じ形）
    ///   - policy: 通す URL の決まり（既定は今の Firebase の接続情報から作ったもの。試験では直に渡す）
    /// - Returns: 先読みする URL（今のページに近い順）
    static func urls(
        pages: [SkyGazePage],
        currentPage: SkyGazePage?,
        post: (SkyGazePage) -> Post?,
        policy: StorageImageURL.Policy? = StorageImageURL.live
    ) -> [URL] {
        // 決まり 1: 今のページが無い・並びに無いなら、何も先読みしない
        guard let currentPage, let currentIndex = pages.firstIndex(of: currentPage) else { return [] }

        // 決まり 2: 次から lookaheadPageCount ページだけ（末尾を越えた分は無い）
        let start = currentIndex + 1
        let end = min(pages.count, start + lookaheadPageCount)
        guard start < end else { return [] }

        var urls: [URL] = []
        for page in pages[start ..< end] {
            // 決まり 3: 投稿のページで、投稿が引けて、1 枚目があるものだけ
            guard case .post = page, let post = post(page), let firstImage = post.images.first else { continue }
            // 本体（サムネイルでない）の読み方。表示（SkyGazeSlideView）と同じ選び方
            guard case let .remote(url) = PostImageSource.resolve(firstImage, prefersThumbnail: false, policy: policy) else { continue }
            // 決まり 4: 同じ URL は 1 回だけ
            if !urls.contains(url) {
                urls.append(url)
            }
        }
        return urls
    }

    /// 先読みの部品へ渡す URL（副作用なし。画面に出ている間だけ渡す）
    ///
    /// ゲストのタブは標準の TabView で、別のタブへ移っても画面が裏に残る。裏にいる間に読み込みが終わると先読みする URL が変わり、
    /// 消えるときに止めた先読みが、見ていないのにまた始まってしまうため（sky-gaze 8.3）。
    /// - Parameters:
    ///   - urls: 先読みする URL（上の `urls` の結果）
    ///   - isOnScreen: 画面に出ているか（`onAppear` から `onDisappear` までの間）
    /// - Returns: 画面に出ていればそのまま、出ていなければ空
    static func targets(_ urls: [URL], isOnScreen: Bool) -> [URL] {
        isOnScreen ? urls : []
    }
}

// MARK: - 先読みを回す

/// 先読みを回す部品 ⭐️
///
/// URL 1 つにつき `ImagePrefetcher` を 1 個持つ。1 個にまとめないのは、`ImagePrefetcher.stop()` が持っている読み先を全部止めるため
/// （まとめると「まだ要るものは止めない」を守れない）。
///
/// - `update(targets:)` で、新しく要る URL の先読みだけを始め、要らなくなった URL の先読みだけを止める。
///   まだ要る URL は、読んでいる途中でも読み終えていても、何もしない（始め直さない）
/// - 読み終えた先読みも、要る間は覚えておく（同じ URL がまた届いても始め直さないため）。要らなくなったら忘れる
/// - 止めるのは先読みの分だけ。表示（`KFImage`）が同じ URL の読み込みに相乗りしていれば、Kingfisher は通信そのものを止めない
///   （8.6.2 の `SessionDelegate` は、待っている相手が残る間は通信を続ける。現物で確認）
///
/// 画面から外すときは `stopAll()` を呼ぶ（5.4 で画面につなぐ側の仕事）。
@MainActor
final class SkyGazePhotoPrefetcher {
    // MARK: - Types

    /// 1 つの URL の先読み
    private final class Entry {
        /// 先読みの本体（この URL 1 つだけを持つ）
        let prefetcher: ImagePrefetcher
        /// 始めた順の番号（終わりの知らせが、今の先読みのものかを見分ける）
        let number: Int
        /// 読み終えたか（成功・失敗・キャッシュにあって飛ばした、のどれでも true）
        var isFinished = false

        init(prefetcher: ImagePrefetcher, number: Int) {
            self.prefetcher = prefetcher
            self.number = number
        }
    }

    // MARK: - Properties

    /// 先読みに渡す設定（縮め方と倍率。試験のときだけ、キャッシュと通信の差し替えが足される）
    private let options: KingfisherOptionsInfo
    /// 先読みしている（または読み終えて、まだ要る）URL ごとの先読み
    private var entries: [URL: Entry] = [:]
    /// 最後に受け取った、先読みする URL（今のページに近い順。重なりは除いたもの）
    private(set) var targets: [URL] = []
    /// これまでに始めた先読みの数（番号を振るのに使う）
    private var startedCount = 0

    // MARK: - Initialization

    /// 初期化
    /// - Parameters:
    ///   - loading: 縮め方と倍率（nil なら端末の画面から作った値＝表示と同じ `SkyGazePhotoLoading.current`）
    ///   - cache: 入れるキャッシュ（nil なら Kingfisher の標準＝`KFImage.post` が URL で読む写真と同じ置き場。試験だけ差し替える）
    ///   - downloader: 通信の部品（nil なら Kingfisher の標準＝表示と同じ。試験だけ差し替える）
    init(
        loading: SkyGazePhotoLoading? = nil,
        cache: ImageCache? = nil,
        downloader: ImageDownloader? = nil
    ) {
        // 既定の値は init の中で読む（既定の引数の式は MainActor の外で評価されるため、そこでは `current` を読めない）
        var options = (loading ?? SkyGazePhotoLoading.current).prefetchOptions
        // 差し替えたときだけ足す（本番は足さない＝Kingfisher の標準のまま）
        if let cache {
            options.append(.targetCache(cache))
        }
        if let downloader {
            options.append(.downloader(downloader))
        }
        self.options = options
    }

    // MARK: - Public Methods

    /// 先読みする URL を受け取り、要らなくなったものだけ止め、新しく要るものだけ始める
    /// - Parameter targets: 先読みする URL（`SkyGazePhotoPrefetchPlan.urls` の結果。今のページに近い順）
    func update(targets newTargets: [URL]) {
        // 重なりを除く（近い方を残す）
        var ordered: [URL] = []
        for url in newTargets where !ordered.contains(url) {
            ordered.append(url)
        }
        let needed = Set(ordered)

        // 要らなくなったものだけ止めて忘れる（読み終えたものは止める物が無いので、忘れるだけ）
        for (url, entry) in entries where !needed.contains(url) {
            if !entry.isFinished {
                entry.prefetcher.stop()
            }
            entries[url] = nil
        }

        // 新しく要るものだけ始める（まだ要るものは、読んでいる途中でも何もしない）
        for url in ordered where entries[url] == nil {
            start(url)
        }
        targets = ordered
        #if DEBUG
            recordDiagnostics()
        #endif
    }

    /// 全部の先読みを止めて忘れる（画面から外すとき）
    func stopAll() {
        update(targets: [])
    }

    /// その URL の先読みが、まだ要るまま読み終えたか（成功・失敗・キャッシュにあって飛ばした、のどれでも true。試験が待つのに使う）
    func hasFinished(_ url: URL) -> Bool {
        entries[url]?.isFinished ?? false
    }

    // MARK: - Private Methods

    /// 1 つの URL の先読みを始める
    ///
    /// `ImagePrefetcher` は、始める前に「読み先の鍵＋縮め方の名前」でキャッシュを見て、あれば読まない（8.6.2 の現物で確認）。
    /// 終わりの知らせは main で届く（同上）が、この部品の状態は MainActor で変えるので、MainActor へ移ってから書く。
    private func start(_ url: URL) {
        startedCount += 1
        let number = startedCount
        let prefetcher = ImagePrefetcher(
            sources: [.network(url)],
            options: options,
            progressBlock: nil,
            completionHandler: { [weak self] _, _, _ in
                Task { @MainActor [weak self] in
                    self?.markFinished(url: url, number: number)
                }
            }
        )
        entries[url] = Entry(prefetcher: prefetcher, number: number)
        prefetcher.start()
    }

    /// 先読みが終わったことを覚える（その URL の今の先読みと同じ番号のものだけ。止めて忘れた後の古い知らせは捨てる）
    private func markFinished(url: URL, number: Int) {
        guard let entry = entries[url], entry.number == number else { return }
        entry.isFinished = true
        #if DEBUG
            recordDiagnostics()
        #endif
    }

    #if DEBUG
        /// 今持っている先読みを、DEBUG の計測へ写す（sky-gaze 5.4。持っているものが変わったとき・読み終えたときに呼ぶ）
        ///
        /// 受け取った値（targets）でなく、持っている先読み（entries）から写す（止め忘れた先読みが残っていれば、それも数に出るように）。
        /// 読み終えた数も写す（試験が、遅れて届く先読みを待ってからキャッシュを空にするため）。
        private func recordDiagnostics() {
            let needed = Set(targets)
            let heldURLs = targets.filter { entries[$0] != nil } + entries.keys.filter { !needed.contains($0) }
            let finishedCount = entries.values.filter(\.isFinished).count
            SkyGazePhotoPrefetcherDiagnostics.record(heldURLs: heldURLs, finishedCount: finishedCount)
        }
    #endif
}

// MARK: - 計測用の値（DEBUG だけ）

#if DEBUG
    /// sky-gaze 5.4 の計測用の値 ⭐️（DEBUG だけ）
    ///
    /// 本物の画面（`SkyGazeView`）が持つ先読みの部品が、今どの URL の先読みを持っているかを、
    /// 通しの持ち手の計測が読めるようにする（形は `SkyGazeSlideDiagnostics` と同じ。値を変えたら知らせる）。
    /// 部品は画面ごとに 1 つなので、最後に `update(targets:)` を呼んだ部品の値を持つ。
    @MainActor
    enum SkyGazePhotoPrefetcherDiagnostics {
        /// 値が変わったときの知らせ（持ち手の計測が受け取り、表示を描き直す）
        static let didChangeNotification = Notification.Name("SkyGazePhotoPrefetcherDiagnostics.didChange")

        /// 最後に `update(targets:)` を呼んだ部品が持っている先読みの URL（今のページに近い順）
        fileprivate(set) static var heldURLs: [URL] = []
        /// そのうち、読み終えた先読みの数（成功・失敗・キャッシュにあって飛ばした、のどれでも数える）
        fileprivate(set) static var finishedCount = 0

        /// 持っている先読みの URL と、読み終えた数を写し、知らせる
        fileprivate static func record(heldURLs urls: [URL], finishedCount count: Int) {
            heldURLs = urls
            finishedCount = count
            NotificationCenter.default.post(name: didChangeNotification, object: nil)
        }
    }
#endif
