//
//  SkyGazePhotoPagingTests.swift
//  SoramoyouTests
//
//  「空を仰ぐ」の、写真が複数枚ある投稿の試験 ⭐️（sky-gaze 5.3）
//
//  確かめること（要件 3 の 3・4、12 の 1 と、5.3 の利用者の決定）:
//  1. 決まりの純関数（`SkyGazePhotoPaging`）
//     - 横めくりと何枚目かのドットを使うのは、写真が 2 枚以上のときだけ
//     - 読むのは、今の枚目と左右の隣だけ（端・1 枚・10 枚）
//     - 読み上げの文は「3 枚中 1 枚目」の形
//     - i 枚目の写真の読み方は、`post.images[i]` から決まる（範囲の外は読めない）。本番の表示の道が通る関数を、通信せずに見る
//  2. 本物の 1 枚の中身（`SkyGazeSlideView`）を窓に載せて、読みに行った回数を数える
//     - 10 枚の投稿を開いた直後は、今の枚目（1 枚目）と右隣（2 枚目）の 2 回だけ。1 枚めくると、3 枚目の分が 1 回増える
//     - 窓の外へ出た写真は画面の木から外れる（戻ってきたら、もう一度読みに行く。木に残っていれば読みに行かない）
//     - 1 枚の投稿は、横めくりの部品を使わない
//     - 今のページでなくなったら、その場で（戻ってくる前に）横めくりが作り直され、1 枚目に戻る
//     - 写真の数が 10 → 3 → 10 と変わっても、見えている枚目と、読む窓がずれない
//
//  ⚠️ 2 では、ドットの読み上げの文（「10 枚中 3 枚目」）そのものは読んでいない。単体の試験では読み上げの木を当てにできないため。
//     代わりに、今の枚目を「横めくりのスクロールの位置」と「読む窓（どの枚目を読みに行ったか）」で見る
//     （文は、読む窓と同じ今の枚目から 1 の純関数で作る。文を画面で読むのは UI テスト）。
//
//  期待の値は、ここに直接書く（入力から作った値どうしを比べると、何もしない実装でも緑になるため）。
//
//  2 の数え方: 写真の読み先には、見本と同じ DEBUG の口（`samplePhotoProvider`）を使い、その読み先が
//  通信の代わり（`SkyGazeImageURLProtocol`）へ本当に取りに行く。数は台帳の「届いた回数」で見る。
//  本番の道（`post.images` の URL → `KFImage.post`）を通さないのは、URL の決まり（`StorageImageURL.live`）が
//  Firebase の接続情報頼みで、通信の代わりのホスト（`sky-gaze-test.invalid`）を通さないため。
//  確かめたいのは「どの枚目の `KFImage` が木に置かれて読み始めるか」で、それは読み先の種類に依らない。
//  本物の通信・Firebase には触らない。
//

import Kingfisher
@testable import Soramoyou
import SwiftUI
import UIKit
import XCTest

@MainActor
final class SkyGazePhotoPagingTests: XCTestCase {
    // MARK: - 部品

    /// 通信の代わり（`SkyGazeImageURLProtocol`）だけへ届く通信の口（試験ごとに作る）
    private var session: URLSession!
    /// 1 枚の中身を載せた窓（試験ごとに作り、終わったら外す）
    private var window: UIWindow?

    override func setUp() async throws {
        try await super.setUp()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SkyGazeImageURLProtocol.self] + (configuration.protocolClasses ?? [])
        session = URLSession(configuration: configuration)
    }

    override func tearDown() async throws {
        // 窓を外す（中の KFImage と横めくりを捨てる）
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
        // 見本の口で読んだ写真は、標準のキャッシュのメモリにだけ入る。試験の写真を残さない
        ImageCache.default.clearMemoryCache()
        session.invalidateAndCancel()
        session = nil
        try await super.tearDown()
    }

    // MARK: - 1. 決まりの純関数

    func testPagingIsUsedOnlyForTwoOrMorePhotos() {
        // 0 枚・1 枚は使わない（1 枚の投稿にドットを出さない）
        XCTAssertFalse(SkyGazePhotoPaging.isPaged(photoCount: 0))
        XCTAssertFalse(SkyGazePhotoPaging.isPaged(photoCount: 1))
        // 2 枚から使う
        XCTAssertTrue(SkyGazePhotoPaging.isPaged(photoCount: 2))
        XCTAssertTrue(SkyGazePhotoPaging.isPaged(photoCount: 3))
        XCTAssertTrue(SkyGazePhotoPaging.isPaged(photoCount: 10))
    }

    func testOnlyTheCurrentPhotoAndItsNeighborsAreLoaded() {
        // 10 枚: 左の端（右隣だけ）・真ん中（左右の隣）・右の端（左隣だけ）
        XCTAssertEqual(loadedIndices(current: 0, count: 10), [0, 1])
        XCTAssertEqual(loadedIndices(current: 1, count: 10), [0, 1, 2])
        XCTAssertEqual(loadedIndices(current: 5, count: 10), [4, 5, 6])
        XCTAssertEqual(loadedIndices(current: 8, count: 10), [7, 8, 9])
        XCTAssertEqual(loadedIndices(current: 9, count: 10), [8, 9])

        // 3 枚・2 枚
        XCTAssertEqual(loadedIndices(current: 0, count: 3), [0, 1])
        XCTAssertEqual(loadedIndices(current: 1, count: 3), [0, 1, 2])
        XCTAssertEqual(loadedIndices(current: 2, count: 3), [1, 2])
        XCTAssertEqual(loadedIndices(current: 0, count: 2), [0, 1])
        XCTAssertEqual(loadedIndices(current: 1, count: 2), [0, 1])

        // 1 枚（その 1 枚だけ）・0 枚（何も読まない）
        XCTAssertEqual(loadedIndices(current: 0, count: 1), [0])
        XCTAssertEqual(loadedIndices(current: 0, count: 0), [])

        // 今の枚目が範囲の外なら、端に寄せてから決める（写真の数が減った直後の備え）
        XCTAssertEqual(loadedIndices(current: 7, count: 3), [1, 2])
        XCTAssertEqual(loadedIndices(current: -4, count: 3), [0, 1])
    }

    func testPositionTextReadsHowManyAndWhichOne() {
        XCTAssertEqual(SkyGazePhotoPaging.positionText(currentIndex: 0, count: 3), "3 枚中 1 枚目")
        XCTAssertEqual(SkyGazePhotoPaging.positionText(currentIndex: 1, count: 3), "3 枚中 2 枚目")
        XCTAssertEqual(SkyGazePhotoPaging.positionText(currentIndex: 2, count: 3), "3 枚中 3 枚目")
        XCTAssertEqual(SkyGazePhotoPaging.positionText(currentIndex: 0, count: 2), "2 枚中 1 枚目")
        XCTAssertEqual(SkyGazePhotoPaging.positionText(currentIndex: 0, count: 10), "10 枚中 1 枚目")
        XCTAssertEqual(SkyGazePhotoPaging.positionText(currentIndex: 9, count: 10), "10 枚中 10 枚目")

        // 今の枚目が範囲の外なら、端に寄せる
        XCTAssertEqual(SkyGazePhotoPaging.positionText(currentIndex: 5, count: 3), "3 枚中 3 枚目")
        XCTAssertEqual(SkyGazePhotoPaging.positionText(currentIndex: -1, count: 3), "3 枚中 1 枚目")
    }

    func testPhotoSourceIsResolvedFromTheImageAtThatIndex() throws {
        // 通す URL の決まり（下の URL に合わせた試験用。既定の決まりは Firebase の接続情報頼みなので、直に渡す）
        let policy = StorageImageURL.Policy(
            scheme: "https",
            host: "firebasestorage.googleapis.com",
            ports: [nil, 443],
            bucket: "demo-bucket.appspot.com"
        )
        // 公開の写真 3 枚（1 枚目 a・2 枚目 b・3 枚目 c）
        let publicPost = Post(
            id: "p1",
            userId: "u1",
            images: ["a", "b", "c"].enumerated().map { index, name in
                ImageInfo(
                    url: "https://firebasestorage.googleapis.com/v0/b/demo-bucket.appspot.com/o/posts%2Fu1%2Fpublic%2F\(name).jpg?alt=media&token=t",
                    width: 3000,
                    height: 2000,
                    order: index,
                    storagePath: "posts/u1/public/\(name).jpg"
                )
            }
        )
        let urlA = try XCTUnwrap(URL(string: "https://firebasestorage.googleapis.com/v0/b/demo-bucket.appspot.com/o/posts%2Fu1%2Fpublic%2Fa.jpg?alt=media&token=t"))
        let urlB = try XCTUnwrap(URL(string: "https://firebasestorage.googleapis.com/v0/b/demo-bucket.appspot.com/o/posts%2Fu1%2Fpublic%2Fb.jpg?alt=media&token=t"))
        let urlC = try XCTUnwrap(URL(string: "https://firebasestorage.googleapis.com/v0/b/demo-bucket.appspot.com/o/posts%2Fu1%2Fpublic%2Fc.jpg?alt=media&token=t"))

        // i 枚目は images[i] の URL（1 枚目を使い回さない）
        XCTAssertEqual(SkyGazePhotoPaging.photoSource(of: publicPost, at: 0, policy: policy), .remote(urlA))
        XCTAssertEqual(SkyGazePhotoPaging.photoSource(of: publicPost, at: 1, policy: policy), .remote(urlB))
        XCTAssertEqual(SkyGazePhotoPaging.photoSource(of: publicPost, at: 2, policy: policy), .remote(urlC))

        // 範囲の外は読めない
        XCTAssertEqual(SkyGazePhotoPaging.photoSource(of: publicPost, at: 3, policy: policy), .unavailable)
        XCTAssertEqual(SkyGazePhotoPaging.photoSource(of: publicPost, at: -1, policy: policy), .unavailable)
        let emptyPost = Post(id: "p2", userId: "u1", images: [])
        XCTAssertEqual(SkyGazePhotoPaging.photoSource(of: emptyPost, at: 0, policy: policy), .unavailable)

        // 公開以外（フォロワー限定）の 2 枚目は、その枚目の Storage のパスで読む（URL で読まない）
        let followersPost = Post(
            id: "p3",
            userId: "u1",
            images: ["x", "y"].enumerated().map { index, name in
                ImageInfo(
                    url: "https://firebasestorage.googleapis.com/v0/b/demo-bucket.appspot.com/o/posts%2Fu1%2Ffollowers%2F\(name).jpg?alt=media&token=t",
                    width: 3000,
                    height: 2000,
                    order: index,
                    storagePath: "posts/u1/followers/\(name).jpg"
                )
            },
            visibility: .followers
        )
        XCTAssertEqual(SkyGazePhotoPaging.photoSource(of: followersPost, at: 0, policy: policy), .storage("posts/u1/followers/x.jpg"))
        XCTAssertEqual(SkyGazePhotoPaging.photoSource(of: followersPost, at: 1, policy: policy), .storage("posts/u1/followers/y.jpg"))
    }

    // MARK: - 2. 読みに行った回数（本物の 1 枚の中身を窓に載せる）

    func testOpeningTenPhotoPostLoadsTheCurrentAndNextPhotoThenOneMorePerPage() async throws {
        let urls = try registerPhotos(count: 10)
        try show(makeSlide(photoURLs: urls))

        // 開いた直後: 1 枚目（今の枚目）と 2 枚目（右隣）を読みに行く
        try await SkyGazeImageTestKit.waitUntil("1 枚目と 2 枚目を読みに行かない（今: \(startCounts(urls))）") {
            self.startCounts(urls)[0] == 1 && self.startCounts(urls)[1] == 1
        }
        // 余分な読み込みが遅れて始まる分を待つ（3 枚目より先を読んでいれば、ここまでに数が増える）
        try await Task.sleep(nanoseconds: Self.strayLoadWaitNanoseconds)
        XCTAssertEqual(startCounts(urls), [1, 1, 0, 0, 0, 0, 0, 0, 0, 0], "開いた直後に読みに行ったのが、今の枚目と右隣の 2 回だけでない")

        // 1 枚めくる（2 枚目へ）→ 3 枚目（新しい右隣）の分が 1 回増える
        let scrollView = try await laidOutPagingScrollView(pageCount: 10)
        move(scrollView, toPage: 1)
        try await SkyGazeImageTestKit.waitUntil("2 枚目へめくっても、3 枚目を読みに行かない（今: \(startCounts(urls))）") {
            self.startCounts(urls)[2] == 1
        }
        try await Task.sleep(nanoseconds: Self.strayLoadWaitNanoseconds)
        XCTAssertEqual(startCounts(urls), [1, 1, 1, 0, 0, 0, 0, 0, 0, 0], "1 枚めくった後に増えたのが、3 枚目の 1 回だけでない")
    }

    func testPhotoThatLeftTheWindowIsDroppedAndReadAgainWhenItComesBack() async throws {
        let urls = try registerPhotos(count: 10)
        try show(makeSlide(photoURLs: urls))
        try await SkyGazeImageTestKit.waitUntil("1 枚目と 2 枚目を読みに行かない（今: \(startCounts(urls))）") {
            self.startCounts(urls)[0] == 1 && self.startCounts(urls)[1] == 1
        }

        // 3 枚目まで進む（読む窓は 2・3・4 枚目。1 枚目は窓の外へ出る）
        let scrollView = try await laidOutPagingScrollView(pageCount: 10)
        move(scrollView, toPage: 1)
        try await SkyGazeImageTestKit.waitUntil("3 枚目を読みに行かない（今: \(startCounts(urls))）") {
            self.startCounts(urls)[2] == 1
        }
        move(scrollView, toPage: 2)
        try await SkyGazeImageTestKit.waitUntil("4 枚目を読みに行かない（今: \(startCounts(urls))）") {
            self.startCounts(urls)[3] == 1
        }
        try await Task.sleep(nanoseconds: Self.strayLoadWaitNanoseconds)
        XCTAssertEqual(startCounts(urls), [1, 1, 1, 1, 0, 0, 0, 0, 0, 0])

        // 読んだ写真をキャッシュから消す（見本の口の写真はメモリにだけ入る）。
        // 木に残っている写真は、キャッシュを消しても読み直さない（見張り役: 消しただけでは数が増えない）
        ImageCache.default.clearMemoryCache()
        try await Task.sleep(nanoseconds: Self.strayLoadWaitNanoseconds)
        XCTAssertEqual(startCounts(urls), [1, 1, 1, 1, 0, 0, 0, 0, 0, 0], "キャッシュを消しただけで読み直した")

        // 2 枚目へ戻る（読む窓は 1・2・3 枚目）→ 窓の外へ出ていた 1 枚目だけ、もう一度読みに行く。
        // 1 枚目が木に残っていたら（窓の外へ出た写真を外していなかったら）、読み込み済みのままで読みに行かない
        move(scrollView, toPage: 1)
        try await SkyGazeImageTestKit.waitUntil("窓へ戻った 1 枚目を読み直さない＝窓の外へ出ても木に残っていた（今: \(startCounts(urls))）") {
            self.startCounts(urls)[0] == 2
        }
        try await Task.sleep(nanoseconds: Self.strayLoadWaitNanoseconds)
        // 2・3 枚目はずっと木にあったので読み直さない。4 枚目は窓の外へ出ただけなので読みに行かない
        XCTAssertEqual(startCounts(urls), [2, 1, 1, 1, 0, 0, 0, 0, 0, 0])
    }

    func testSinglePhotoPostDoesNotUseTheHorizontalPager() async throws {
        // 見張り役: 2 枚の投稿では、横めくりのスクロールが見つかる（探し方そのものが効いている）
        let twoURLs = try registerPhotos(count: 2)
        try show(makeSlide(photoURLs: twoURLs))
        try await SkyGazeImageTestKit.waitUntil("2 枚の投稿の 1 枚目を読みに行かない") {
            self.startCounts(twoURLs)[0] == 1
        }
        _ = try await laidOutPagingScrollView(pageCount: 2)

        // 1 枚の投稿では、写真は読むが、横めくりのスクロールは無い
        let oneURL = try registerPhotos(count: 1)
        try show(makeSlide(photoURLs: oneURL))
        try await SkyGazeImageTestKit.waitUntil("1 枚の投稿の写真を読みに行かない") {
            self.startCounts(oneURL)[0] == 1
        }
        try await Task.sleep(nanoseconds: Self.strayLoadWaitNanoseconds)
        let shownWindow = try XCTUnwrap(window)
        XCTAssertNil(Self.pagingScrollView(in: shownWindow), "1 枚の投稿なのに、横めくりのスクロールがある")
        XCTAssertEqual(startCounts(oneURL), [1])
    }

    func testLeavingTheCurrentPageRebuildsThePagerAtTheFirstPhotoRightAway() async throws {
        let urls = try registerPhotos(count: 10)
        let stage = SlideStage(photoCount: 10)
        try show(StagedSlide(stage: stage) { photoCount, isCurrentPage in
            self.makeSlide(photoURLs: Array(urls.prefix(photoCount)), isCurrentPage: isCurrentPage)
        })
        try await SkyGazeImageTestKit.waitUntil("1 枚目と 2 枚目を読みに行かない（今: \(startCounts(urls))）") {
            self.startCounts(urls)[0] == 1 && self.startCounts(urls)[1] == 1
        }

        // 4 枚目まで進む（読む窓は 3・4・5 枚目）
        let oldScrollView = try await laidOutPagingScrollView(pageCount: 10)
        for page in 1 ... 3 {
            move(oldScrollView, toPage: page)
            try await SkyGazeImageTestKit.waitUntil("\(page + 2) 枚目を読みに行かない（今: \(startCounts(urls))）") {
                self.startCounts(urls)[page + 1] == 1
            }
        }
        try await Task.sleep(nanoseconds: Self.strayLoadWaitNanoseconds)
        XCTAssertEqual(startCounts(urls), [1, 1, 1, 1, 1, 0, 0, 0, 0, 0])
        XCTAssertEqual(oldScrollView.contentOffset.x, oldScrollView.bounds.width * 3, accuracy: 0.5, "4 枚目に動かせていない")
        // 読んだ写真をキャッシュから消す（この後、新しく木に置かれた写真は、読みに行くので数で分かる）
        ImageCache.default.clearMemoryCache()

        // 今のページでなくなる（縦のページ送りが止まって、今のページがほかへ移った）
        stage.isCurrentPage = false

        // 戻ってくる前に、その場で: 横めくりのスクロールが別の物に替わり、位置は 1 枚目
        var rebuilt: UIScrollView?
        try await SkyGazeImageTestKit.waitUntil(timeout: 3, "今のページでなくなっても、横めくりが作り直されない") {
            guard let window = self.window,
                  let scrollView = Self.pagingScrollView(in: window),
                  scrollView !== oldScrollView,
                  scrollView.bounds.width > 0,
                  abs(scrollView.contentSize.width - scrollView.bounds.width * 10) <= 0.5 else { return false }
            rebuilt = scrollView
            return true
        }
        let newScrollView = try XCTUnwrap(rebuilt)
        XCTAssertEqual(newScrollView.contentOffset.x, 0, accuracy: 0.5, "作り直した横めくりが 1 枚目にいない")
        // 読む窓も 1・2 枚目に戻っている（今の枚目が 1 枚目に戻った）
        try await SkyGazeImageTestKit.waitUntil(timeout: 3, "作り直した後に、1 枚目と 2 枚目を読みに行かない（今: \(startCounts(urls))）") {
            self.startCounts(urls)[0] == 2 && self.startCounts(urls)[1] == 2
        }
        try await Task.sleep(nanoseconds: Self.strayLoadWaitNanoseconds)
        // 数の期待（2026-12-22 に、利用者が「期待を事実に合わせる」と決めた。実装は変えていない）:
        // - 1・2 枚目はちょうど 2（作り直した横めくりの読む窓が、1 回ずつ読みに行った）
        // - 3〜5 枚目は 1 以上 2 以下。今のページでなくなった回に、古い横めくりの直前の窓（3〜5 枚目）の写真の層が、
        //   もう一度だけ現れて読みに行く（2026-12-22 の実測は [2,2,2,2,2,0,…]。なぜ現れるかは未確認）。
        //   ふつうはキャッシュから出る見込みだが、この試験は上でキャッシュを消しているので、数に出る。
        //   余分に読むのは、多くても 1 回ずつ（上限は残す。「見ない」にはしない）
        // - 6 枚目より先はちょうど 0（読む窓の外は、読みに行かない）
        let countsAfterLeaving = startCounts(urls)
        XCTAssertEqual(Array(countsAfterLeaving[0 ... 1]), [2, 2], "作り直した後に、1・2 枚目を読みに行った回数がちょうど 2 でない（今: \(countsAfterLeaving)）")
        for index in 2 ... 4 {
            XCTAssertTrue(
                (1 ... 2).contains(countsAfterLeaving[index]),
                "\(index + 1) 枚目を読みに行った回数が 1 以上 2 以下でない＝余分に 2 回以上読んだ（今: \(countsAfterLeaving)）"
            )
        }
        XCTAssertEqual(Array(countsAfterLeaving[5...]), [0, 0, 0, 0, 0], "6 枚目より先を読みに行った（今: \(countsAfterLeaving)）")
        XCTAssertFalse(stage.isCurrentPage, "まだ戻していないはず（ここまでが「戻ってくる前」）")

        // 今のページに戻っても、作り直さない（同じ横めくりのまま・1 枚目のまま・読み直さない）
        stage.isCurrentPage = true
        try await Task.sleep(nanoseconds: Self.strayLoadWaitNanoseconds)
        let shownWindow = try XCTUnwrap(window)
        XCTAssertTrue(Self.pagingScrollView(in: shownWindow) === newScrollView, "今のページに戻ったときにも、横めくりを作り直した")
        XCTAssertEqual(newScrollView.contentOffset.x, 0, accuracy: 0.5)
        // 戻しても、1 回も読みに行かない（戻す直前に控えた数と、全部の枚目で同じ）
        XCTAssertEqual(startCounts(urls), countsAfterLeaving, "今のページに戻ったときに、写真を読みに行った")
    }

    func testChangingThePhotoCountKeepsTheShownPhotoAndTheLoadWindowTogether() async throws {
        let urls = try registerPhotos(count: 10)
        let stage = SlideStage(photoCount: 10)
        try show(StagedSlide(stage: stage) { photoCount, isCurrentPage in
            self.makeSlide(photoURLs: Array(urls.prefix(photoCount)), isCurrentPage: isCurrentPage)
        })
        try await SkyGazeImageTestKit.waitUntil("1 枚目と 2 枚目を読みに行かない（今: \(startCounts(urls))）") {
            self.startCounts(urls)[0] == 1 && self.startCounts(urls)[1] == 1
        }

        // 6 枚目まで進む（読む窓は 5・6・7 枚目）
        let scrollView = try await laidOutPagingScrollView(pageCount: 10)
        for page in 1 ... 5 {
            move(scrollView, toPage: page)
            try await SkyGazeImageTestKit.waitUntil("\(page + 2) 枚目を読みに行かない（今: \(startCounts(urls))）") {
                self.startCounts(urls)[page + 1] == 1
            }
        }
        try await Task.sleep(nanoseconds: Self.strayLoadWaitNanoseconds)
        XCTAssertEqual(startCounts(urls), [1, 1, 1, 1, 1, 1, 1, 0, 0, 0])
        // 読んだ写真をキャッシュから消す（この後、新しく木に置かれた写真は、読みに行くので数で分かる）
        ImageCache.default.clearMemoryCache()

        // 写真が 3 枚に減る → 横めくりは 3 枚目（最後）へ寄る。読む窓は 2・3 枚目
        stage.photoCount = 3
        try await SkyGazeImageTestKit.waitUntil("3 枚に減った後に、2 枚目と 3 枚目を読みに行かない（今: \(startCounts(urls))）") {
            self.startCounts(urls)[1] == 2 && self.startCounts(urls)[2] == 2
        }
        _ = try await laidOutPagingScrollView(pageCount: 3)
        try await Task.sleep(nanoseconds: Self.strayLoadWaitNanoseconds)
        XCTAssertEqual(startCounts(urls), [1, 2, 2, 1, 1, 1, 1, 0, 0, 0])
        XCTAssertEqual(scrollView.contentOffset.x, scrollView.bounds.width * 2, accuracy: 0.5, "3 枚に減った後、横めくりが 3 枚目にいない")

        // 写真が 10 枚に戻る → 見えているのは 3 枚目のまま。読む窓も 2・3・4 枚目（前の 5・6・7 枚目へ戻らない）
        stage.photoCount = 10
        try await SkyGazeImageTestKit.waitUntil("10 枚に戻った後に、4 枚目を読みに行かない＝読む窓が見えている枚目とずれた（今: \(startCounts(urls))）") {
            self.startCounts(urls)[3] == 2
        }
        _ = try await laidOutPagingScrollView(pageCount: 10)
        try await Task.sleep(nanoseconds: Self.strayLoadWaitNanoseconds)
        // 2・3 枚目は木に残っていたので読み直さない。5・6・7 枚目（前の窓）は読みに行かない
        XCTAssertEqual(startCounts(urls), [1, 2, 2, 2, 1, 1, 1, 0, 0, 0])
        XCTAssertEqual(scrollView.contentOffset.x, scrollView.bounds.width * 2, accuracy: 0.5, "10 枚に戻った後、横めくりが 3 枚目にいない")
        let shownWindow = try XCTUnwrap(window)
        XCTAssertTrue(Self.pagingScrollView(in: shownWindow) === scrollView, "写真の数が変わっただけで、横めくりを作り直した")
    }

    // MARK: - 道具

    /// 余分な読み込みが遅れて始まるのを待つ時間（0.5 秒）
    private static let strayLoadWaitNanoseconds: UInt64 = 500_000_000

    /// 純関数に、範囲の外（-2 と、写真の数 +1 まで）も含めて聞き、読むと答えた枚目を並べる
    private func loadedIndices(current: Int, count: Int) -> [Int] {
        (-2 ... count + 1).filter { SkyGazePhotoPaging.shouldLoad(index: $0, currentIndex: current, count: count) }
    }

    /// 写真の URL を枚数ぶん作り、通信の代わりに返す絵を決める（試験ごとに新しい URL）
    private func registerPhotos(count: Int) throws -> [URL] {
        let data = try SkyGazeImageTestKit.jpeg(width: 300, height: 200)
        return (0 ..< count).map { index in
            let url = SkyGazeImageTestKit.makeURL("photo-\(index + 1)")
            SkyGazeImageURLProtocol.ledger.register(url, data: data)
            return url
        }
    }

    /// 枚目ごとの、通信の代わりに届いた回数（＝その写真を読みに行った回数）
    private func startCounts(_ urls: [URL]) -> [Int] {
        urls.map { SkyGazeImageURLProtocol.ledger.startCount($0) }
    }

    /// 本物の 1 枚の中身を作る（写真の数は `post.images.count`＝URL の数。読み先だけ、数える読み先に差し替える）
    private func makeSlide(photoURLs: [URL], isCurrentPage: Bool = true) -> SkyGazeSlideView {
        let images = photoURLs.indices.map { ImageInfo(url: "", width: 300, height: 200, order: $0) }
        let post = Post(id: "paging-test-\(UUID().uuidString)", userId: "u1", images: images)
        let photoSession: URLSession = session
        return SkyGazeSlideView(post: post, isCurrentPage: isCurrentPage, samplePhotoProvider: { photoIndex, _ in
            CountingPhotoProvider(url: photoURLs[photoIndex], session: photoSession)
        })
    }

    /// 1 枚の中身を、新しい窓に載せて見せる（前の窓は外す）
    private func show(_ slide: some View) throws {
        window?.isHidden = true
        window?.rootViewController = nil
        let scene = try XCTUnwrap(
            UIApplication.shared.connectedScenes.lazy.compactMap { $0 as? UIWindowScene }.first,
            "試験のホストのアプリに画面（window scene）が無い"
        )
        let newWindow = UIWindow(windowScene: scene)
        newWindow.rootViewController = UIHostingController(rootView: slide)
        // アプリの窓の手前に出す（キーの窓は奪わない）
        newWindow.windowLevel = UIWindow.Level.normal + 1
        newWindow.isHidden = false
        window = newWindow
    }

    /// 横めくりのスクロールが並び終わるまで待って返す（枠の幅が決まり、中身の幅がページの数ぶんになるまで）
    private func laidOutPagingScrollView(pageCount: Int) async throws -> UIScrollView {
        var found: UIScrollView?
        try await SkyGazeImageTestKit.waitUntil("横めくりのスクロールが見つからない・並び終わらない") {
            guard let window = self.window, let scrollView = Self.pagingScrollView(in: window) else { return false }
            let width = scrollView.bounds.width
            guard width > 0, abs(scrollView.contentSize.width - width * CGFloat(pageCount)) <= 0.5 else { return false }
            found = scrollView
            return true
        }
        return try XCTUnwrap(found)
    }

    /// 横めくりを、動きなしで渡したページ（0 始まり）へ動かす
    ///
    /// 動きなしで位置を変えると、スクロールは止まったままその場で delegate に知らせるので、横めくりの部品は
    /// 「1 枚にぴったり止まった」と見て `onIndexChange` を呼ぶ（指で払って止まったときと同じ口）。
    private func move(_ scrollView: UIScrollView, toPage page: Int) {
        scrollView.setContentOffset(CGPoint(x: scrollView.bounds.width * CGFloat(page), y: 0), animated: false)
    }

    /// 1 枚ずつ止まるスクロール（＝横めくりの中のスクロール）を、view の木から探す
    private static func pagingScrollView(in view: UIView) -> UIScrollView? {
        if let scrollView = view as? UIScrollView, scrollView.isPagingEnabled {
            return scrollView
        }
        for subview in view.subviews {
            if let found = pagingScrollView(in: subview) {
                return found
            }
        }
        return nil
    }
}

// MARK: - 外から変える値

/// 外（縦のページ送りの側）から変わる値の代わり（今のページか・写真の数）
@MainActor
private final class SlideStage: ObservableObject {
    /// 今のページか
    @Published var isCurrentPage = true
    /// 投稿の写真の数
    @Published var photoCount: Int

    init(photoCount: Int) {
        self.photoCount = photoCount
    }
}

/// 外から変わる値を見て、1 枚の中身を作り直す入れ物（縦のページ送りが `rootView` を入れ替えるのと同じく、同じ場所の中身だけが新しい値になる）
private struct StagedSlide: View {
    @ObservedObject var stage: SlideStage
    /// 写真の数と、今のページかから、1 枚の中身を作る
    let makeSlide: (Int, Bool) -> SkyGazeSlideView

    init(stage: SlideStage, makeSlide: @escaping (Int, Bool) -> SkyGazeSlideView) {
        self.stage = stage
        self.makeSlide = makeSlide
    }

    var body: some View {
        makeSlide(stage.photoCount, stage.isCurrentPage)
    }
}

// MARK: - 数える読み先

/// 通信の代わり（`SkyGazeImageURLProtocol`）へ本当に取りに行く読み先
///
/// Kingfisher は、キャッシュに無い写真を読むときにだけ `data(handler:)` を呼ぶ。そこから通信の代わりへ取りに行くので、
/// 台帳の「届いた回数」が、その写真を読みに行った回数になる。
private struct CountingPhotoProvider: ImageDataProvider {
    /// 取りに行く URL（通信の代わりのホスト）
    let url: URL
    /// 通信の代わりだけへ届く通信の口
    let session: URLSession

    /// キャッシュの鍵（URL ごと。試験ごとに URL が違うので、試験の間で混ざらない）
    var cacheKey: String {
        url.absoluteString
    }

    func data(handler: @escaping @Sendable (Result<Data, any Error>) -> Void) {
        session.dataTask(with: url) { data, _, error in
            if let data, error == nil {
                handler(.success(data))
            } else {
                handler(.failure(error ?? URLError(.badServerResponse)))
            }
        }.resume()
    }
}
