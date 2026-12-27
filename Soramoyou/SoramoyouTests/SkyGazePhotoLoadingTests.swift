//
//  SkyGazePhotoLoadingTests.swift
//  SoramoyouTests
//
//  「空を仰ぐ」の写真の読み方（`SkyGazePhotoLoading`）と、先読みから表示への受け渡しの試験 ⭐️（sky-gaze 5.2）
//
//  確かめること（design.md「写真の読み方の細かい決め」）:
//  1. 表示と先読みで鍵が同じ: 本番の関数で作った表示用の KFImage の縮め方の名前・倍率と、先読みの設定が一致する。
//     一致だけだと「何もしない加工の名前 "" どうし」でも通るので、名前の中身（大きさ）と倍率の値も直に見る
//  2. 二度読まない: 先読み → 表示と同じ設定で読む、を流して、通信の回数が 1 のまま。
//     先読みの途中で表示が始まっても 1 回（Kingfisher の通信の部品が、同じ URL の通信に相乗りさせる）
//  3. 縮めて読んでいる: 6000×1200 の絵を読んだ結果のピクセルの長辺が、画面の長辺 × 倍率以下
//
//  通信は `SkyGazeImageURLProtocol`（数える通信の代わり）、キャッシュは試験ごとに名前を変えた `ImageCache`。
//  本物の通信・Firebase には触らない。期待の値（画面の大きさと倍率）は、試験が window scene から自分で読む。
//

import Kingfisher
@testable import Soramoyou
import UIKit
import XCTest

@MainActor
final class SkyGazePhotoLoadingTests: XCTestCase {
    // MARK: - 部品

    /// 試験専用のキャッシュ（試験ごとに作り、終わったら空にする）
    private var cache: ImageCache!
    /// 試験専用の通信の部品（数える通信の代わりが入っている）
    private var downloader: ImageDownloader!

    /// 公開の本体のダウンロード URL（KFImage.post に渡す読み方の見本）
    private let publicURL = URL(string: "https://firebasestorage.googleapis.com/v0/b/demo/o/posts%2Fu1%2Fpublic%2Fa.jpg?alt=media&token=t1")!

    override func setUp() async throws {
        try await super.setUp()
        cache = SkyGazeImageTestKit.makeCache()
        downloader = SkyGazeImageTestKit.makeDownloader()
    }

    override func tearDown() async throws {
        cache.clearMemoryCache()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            cache.clearDiskCache { continuation.resume() }
        }
        cache = nil
        downloader = nil
        try await super.tearDown()
    }

    // MARK: - 1. 表示と先読みで鍵が同じ

    func testDisplayAndPrefetchUseTheSameProcessorAndScale() throws {
        let loading = SkyGazePhotoLoading.current
        let display = try XCTUnwrap(loading.displayImage(for: .remote(publicURL)), "公開の写真の表示用の KFImage が作れない")
        let prefetch = KingfisherParsedOptionsInfo(loading.prefetchOptions)

        // 表示と先読みの縮め方の名前と倍率が一致する（ずれると別物として扱われ、二度読む）
        XCTAssertEqual(display.options.processor.identifier, prefetch.processor.identifier)
        XCTAssertEqual(display.options.scaleFactor, prefetch.scaleFactor)

        // 名前の中身: 縮め方で、大きさは画面の大きさを縦向きの形（短い辺 × 長い辺）にしたもの
        // （"" どうしの一致＝縮め方を付け忘れても通る、を防ぐ）
        let screen = try SkyGazeImageTestKit.screen()
        let portrait = CGSize(
            width: min(screen.size.width, screen.size.height),
            height: max(screen.size.width, screen.size.height)
        )
        XCTAssertEqual(display.options.processor.identifier, "com.onevcat.Kingfisher.DownsamplingImageProcessor(\(portrait))")
        // 倍率は画面の倍率（1 のままだと粗い写真になる）
        XCTAssertEqual(display.options.scaleFactor, screen.scale)

        // 元の大きさの写真は貯めない（表示も先読みも）
        XCTAssertFalse(display.options.cacheOriginalImage)
        XCTAssertFalse(prefetch.cacheOriginalImage)
        // 先読みはキャッシュの行き先を足さない（本番は Kingfisher の標準＝KFImage.post が URL で読む写真と同じ置き場）
        XCTAssertNil(prefetch.targetCache)
    }

    func testDisplayKeepsTheCacheChosenByPostKFImage() throws {
        let loading = SkyGazePhotoLoading.current

        // 公開（URL で読む）は標準のキャッシュのまま（KFImage.post と同じ）
        let remote = try XCTUnwrap(loading.displayImage(for: .remote(publicURL)))
        XCTAssertNil(remote.options.targetCache)

        // 公開以外（Storage のパスで読む）は、KFImage.post が付けた専用のキャッシュのまま
        let storage = try XCTUnwrap(loading.displayImage(for: .storage("posts/u1/followers/a.jpg")))
        XCTAssertIdentical(storage.options.targetCache, PostStorageImageCache.shared, "専用のキャッシュが外れた")

        // 読めないものは作らない（画面は「写真を読み込めませんでした」を出す）
        let isMade = loading.displayImage(for: .unavailable) != nil
        XCTAssertFalse(isMade)
    }

    func testTargetSizeDoesNotDependOnOrientation() {
        // 横向きの値を渡しても、縦向きの形にそろう（回るたびに縮め方の名前が変わると二度読むため）
        let landscape = SkyGazePhotoLoading(screenSize: CGSize(width: 874, height: 402), scale: 3)
        let portrait = SkyGazePhotoLoading(screenSize: CGSize(width: 402, height: 874), scale: 3)

        XCTAssertEqual(landscape.targetSize, CGSize(width: 402, height: 874))
        XCTAssertEqual(portrait.targetSize, CGSize(width: 402, height: 874))
        XCTAssertEqual(landscape.processor.identifier, portrait.processor.identifier)
    }

    // MARK: - 2. 二度読まない（通信の回数）

    func testPrefetchThenDisplayDownloadsOnce() async throws {
        let loading = SkyGazePhotoLoading.current
        let url = SkyGazeImageTestKit.makeURL()
        try SkyGazeImageURLProtocol.ledger.register(url, data: SkyGazeImageTestKit.jpeg(width: 3000, height: 2000))
        let prefetcher = SkyGazePhotoPrefetcher(loading: loading, cache: cache, downloader: downloader)

        // 先読みして、読み終わるまで待つ
        prefetcher.update(targets: [url])
        try await SkyGazeImageTestKit.waitUntil("先読みが終わらない") { prefetcher.hasFinished(url) }
        XCTAssertEqual(SkyGazeImageURLProtocol.ledger.startCount(url), 1, "先読みで 1 回読んでいない")

        // 表示と同じ設定（本番の関数で作った表示用の KFImage の縮め方と倍率）で読む
        let display = try XCTUnwrap(loading.displayImage(for: .remote(url)))
        let result = try await SkyGazeImageTestKit.retrieve(url, options: [
            .processor(display.options.processor),
            .scaleFactor(display.options.scaleFactor),
            .targetCache(cache),
            .downloader(downloader),
        ])

        // 通信は 1 回のまま（表示はキャッシュから出た）
        XCTAssertEqual(SkyGazeImageURLProtocol.ledger.startCount(url), 1, "表示でもう一度読んだ（先読みと表示の鍵がずれている）")
        XCTAssertNotEqual(result.cacheType, .none, "表示がキャッシュから出ていない")
        prefetcher.stopAll()
    }

    func testDisplayStartedWhilePrefetchingJoinsTheSameDownload() async throws {
        let loading = SkyGazePhotoLoading.current
        let url = SkyGazeImageTestKit.makeURL()
        // 返事を止めておき、先読みの「途中」を作る
        try SkyGazeImageURLProtocol.ledger.register(url, data: SkyGazeImageTestKit.jpeg(width: 3000, height: 2000), holdUntilReleased: true)
        let prefetcher = SkyGazePhotoPrefetcher(loading: loading, cache: cache, downloader: downloader)

        prefetcher.update(targets: [url])
        try await SkyGazeImageTestKit.waitUntil("先読みの通信が届かない") {
            SkyGazeImageURLProtocol.ledger.startCount(url) == 1
        }

        // 先読みの途中で、表示と同じ設定で読み始める。
        // Kingfisher 8.6.2 は、キャッシュに無ければ同じ呼び出しの中で通信の部品へ渡し、同じ URL の通信が動いていれば相乗りさせる（現物で確認）。
        // なので、この呼び出しから戻った時点で、相乗りか新しい通信かが決まっている
        let display = try XCTUnwrap(loading.displayImage(for: .remote(url)))
        let finished = expectation(description: "表示の読み込みが終わる")
        let task = KingfisherManager.shared.retrieveImage(
            with: .network(url),
            options: [
                .processor(display.options.processor),
                .scaleFactor(display.options.scaleFactor),
                .targetCache(cache),
                .downloader(downloader),
            ]
        ) { result in
            if case let .failure(error) = result {
                XCTFail("表示の読み込みが失敗した: \(error)")
            }
            finished.fulfill()
        }
        XCTAssertNotNil(task, "表示が通信へ渡っていない（キャッシュから出た＝先読みの途中を作れていない）")

        // 止めておいた返事を放す
        SkyGazeImageURLProtocol.ledger.release(url)
        await fulfillment(of: [finished], timeout: 10)
        try await SkyGazeImageTestKit.waitUntil("先読みが終わらない") { prefetcher.hasFinished(url) }

        // 通信は 1 回だけ（表示は先読みの通信に相乗りした）
        XCTAssertEqual(SkyGazeImageURLProtocol.ledger.startCount(url), 1, "先読みの途中で表示が始まったら、もう一度読んだ")
        prefetcher.stopAll()
    }

    // MARK: - 3. 縮めて読んでいる

    func testPanoramaIsDownsampledToTheScreen() async throws {
        let loading = SkyGazePhotoLoading.current
        let url = SkyGazeImageTestKit.makeURL("panorama")
        try SkyGazeImageURLProtocol.ledger.register(url, data: SkyGazeImageTestKit.jpeg(width: 6000, height: 1200))

        // 表示と同じ設定で読む
        let display = try XCTUnwrap(loading.displayImage(for: .remote(url)))
        let result = try await SkyGazeImageTestKit.retrieve(url, options: [
            .processor(display.options.processor),
            .scaleFactor(display.options.scaleFactor),
            .targetCache(cache),
            .downloader(downloader),
        ])

        let cgImage = try XCTUnwrap(result.image.cgImage, "読んだ写真にピクセルの絵が無い")
        let longSide = max(cgImage.width, cgImage.height)
        let screen = try SkyGazeImageTestKit.screen()
        let limit = max(screen.size.width, screen.size.height) * screen.scale

        // 画面の長辺 × 倍率以下に縮んでいる（6000 のままなら縮め方が効いていない）
        XCTAssertLessThanOrEqual(CGFloat(longSide), limit, "長辺 \(longSide) px が、画面の長辺 × 倍率 \(limit) px を越えた")
        // 縮めすぎてもいない（倍率を付け忘れると、長辺が画面の長辺 × 1 になり粗くなる）
        XCTAssertGreaterThan(CGFloat(longSide), limit / 2, "長辺 \(longSide) px が、画面の長辺 × 倍率 \(limit) px の半分以下（倍率が効いていない）")
        // 縦横の比は保たれる（端を切って縮めていない。6000:1200 = 5:1）
        XCTAssertEqual(Double(cgImage.width) / Double(cgImage.height), 5.0, accuracy: 0.05)
    }
}
