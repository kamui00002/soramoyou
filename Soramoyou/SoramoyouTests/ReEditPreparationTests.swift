//
//  ReEditPreparationTests.swift
//  SoramoyouTests
//
//  再編集を始める前の支度（ReEditPreparation）の試験。
//  画面に出している投稿ではなく、読み直した投稿から控え（PostEditingContext）を作ることを固定する。
//  表示中の投稿が古いまま（ギャラリーの詳細は取り直さない）だと、1 回目の再編集の保存の前の値で控えを作り、
//  2 回目の保存で上書きしてしまうため。
//

@testable import Soramoyou
import UIKit
import XCTest

@MainActor
final class ReEditPreparationTests: XCTestCase {
    // MARK: - 読み直した投稿を使う

    /// 表示中の投稿が古くても、読み直した投稿の値で控えを作り、読み直した投稿の元画像を読む
    func testUsesLatestPostInsteadOfShownPost() async {
        let shown = makePost(caption: "保存する前", musicTrackId: "sora-001", originalPaths: ["originals/u1/public/a.jpg"])
        let latest = makePost(caption: "保存した後", musicTrackId: "sora-002", originalPaths: ["originals/u1/private/a.jpg"])
        var askedIds: [String] = []
        var readPaths: [String?] = []

        let result = await ReEditPreparation.prepare(
            shown: shown,
            fetchLatest: { id in
                askedIds.append(id)
                return latest
            },
            downloadOriginals: { infos in
                readPaths = infos.map(\.storagePath)
                return [UIImage()]
            }
        )

        guard case let .success(payload) = result else {
            return XCTFail("支度に失敗した: \(result)")
        }
        XCTAssertEqual(askedIds, ["post-1"], "表示中の投稿の ID で読み直していない")
        XCTAssertEqual(payload.post.caption, "保存した後")
        XCTAssertEqual(payload.editingContext.caption, "保存した後")
        XCTAssertEqual(payload.editingContext.musicTrackId, "sora-002")
        XCTAssertEqual(payload.editingContext.originalImages?.map(\.storagePath), ["originals/u1/private/a.jpg"])
        XCTAssertEqual(readPaths, ["originals/u1/private/a.jpg"], "読み直した投稿の元画像を読んでいない")
        XCTAssertEqual(payload.images.count, 1)
    }

    /// 元画像は order の順に渡す（編集画面の 1 枚目が投稿の 1 枚目になるように）
    func testPassesOriginalsInOrder() async {
        let latest = makePost(caption: nil, musicTrackId: nil, originalPaths: ["b", "a"], orders: [1, 0])
        var readPaths: [String?] = []

        _ = await ReEditPreparation.prepare(
            shown: latest,
            fetchLatest: { _ in latest },
            downloadOriginals: { infos in
                readPaths = infos.map(\.storagePath)
                return [UIImage(), UIImage()]
            }
        )

        XCTAssertEqual(readPaths, ["a", "b"])
    }

    // MARK: - 始めないとき

    /// 読み直せなければ、古い投稿で始めない（元画像も読まない）
    func testDoesNotStartWhenLatestCannotBeRead() async {
        let shown = makePost(caption: "保存する前", musicTrackId: nil, originalPaths: ["a"])
        var downloaded = false

        let result = await ReEditPreparation.prepare(
            shown: shown,
            fetchLatest: { _ in nil },
            downloadOriginals: { _ in
                downloaded = true
                return [UIImage()]
            }
        )

        XCTAssertEqual(result.failureValue, .postUnavailable)
        XCTAssertFalse(downloaded)
    }

    /// 読み直した投稿に元画像が無ければ始めない
    func testDoesNotStartWhenLatestHasNoOriginals() async {
        let shown = makePost(caption: nil, musicTrackId: nil, originalPaths: ["a"])
        let latest = makePost(caption: nil, musicTrackId: nil, originalPaths: [])

        let result = await ReEditPreparation.prepare(
            shown: shown,
            fetchLatest: { _ in latest },
            downloadOriginals: { _ in [UIImage()] }
        )

        XCTAssertEqual(result.failureValue, .noOriginals)
    }

    /// 読める元画像が 1 枚も無い（読み方が決まらない）ときは「見つからない」
    func testNoReadableOriginalsIsNotFound() async {
        let latest = makePost(caption: nil, musicTrackId: nil, originalPaths: ["a"])

        let result = await ReEditPreparation.prepare(
            shown: latest,
            fetchLatest: { _ in latest },
            downloadOriginals: { _ in nil }
        )

        XCTAssertEqual(result.failureValue, .noOriginals)
    }

    /// 元画像の読み込みに失敗した・0 枚だったときは「読み込みに失敗」
    func testDownloadFailureAndEmptyResultAreFailed() async {
        let latest = makePost(caption: nil, musicTrackId: nil, originalPaths: ["a"])

        let thrown = await ReEditPreparation.prepare(
            shown: latest,
            fetchLatest: { _ in latest },
            downloadOriginals: { _ in throw URLError(.notConnectedToInternet) }
        )
        let empty = await ReEditPreparation.prepare(
            shown: latest,
            fetchLatest: { _ in latest },
            downloadOriginals: { _ in [] }
        )

        XCTAssertEqual(thrown.failureValue, .downloadFailed)
        XCTAssertEqual(empty.failureValue, .downloadFailed)
    }

    /// 画面に出す文。元画像の 2 つは前の詳細画面の文と同じ（読み直しの失敗だけ新しい）
    func testMessages() {
        XCTAssertEqual(ReEditPreparationError.postUnavailable.message, "投稿を読み込めませんでした")
        XCTAssertEqual(ReEditPreparationError.noOriginals.message, "元画像が見つかりませんでした")
        XCTAssertEqual(ReEditPreparationError.downloadFailed.message, "元画像の読み込みに失敗しました")
    }

    // MARK: - 手助け

    private func makePost(caption: String?, musicTrackId: String?, originalPaths: [String], orders: [Int]? = nil) -> Post {
        let originals = originalPaths.enumerated().map { index, path in
            ImageInfo(url: "", width: 10, height: 10, order: orders?[index] ?? index, storagePath: path)
        }
        return Post(
            id: "post-1",
            userId: "u1",
            images: [ImageInfo(url: "", width: 10, height: 10, order: 0, storagePath: "posts/u1/public/x.jpg")],
            originalImages: originals.isEmpty ? nil : originals,
            caption: caption,
            musicTrackId: musicTrackId
        )
    }
}

private extension Result where Failure == ReEditPreparationError {
    /// 失敗の理由（成功なら nil）。試験で比べやすくするため
    var failureValue: ReEditPreparationError? {
        if case let .failure(error) = self { return error }
        return nil
    }
}
