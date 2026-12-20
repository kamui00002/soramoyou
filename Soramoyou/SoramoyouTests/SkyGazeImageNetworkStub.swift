//
//  SkyGazeImageNetworkStub.swift
//  SoramoyouTests
//
//  「空を仰ぐ」の写真の読み込みの試験（sky-gaze 5.2）で使う、通信の代わりと数える口 ⭐️
//
//  Kingfisher の通信の部品（`ImageDownloader`）の `sessionConfiguration` に、この `URLProtocol` を入れて使う。
//  本物の通信はしない（決めたホスト `sky-gaze-test.invalid` の URL だけを受け、ほかは受けない）。
//  - URL ごとに、届いた回数（通信の回数）・返す前に取り消された回数を数える
//  - 返す絵（JPEG）を URL ごとに決める。「すぐ返す」と「試験が放すまで止めておく」を選べる
//  台帳は試験の間で共有なので、試験ごとに新しい URL（`makeURL()`）を使う。
//

import Foundation
import Kingfisher
import UIKit
import XCTest

// MARK: - 通信の代わり

/// 決めたホストの URL だけを受け、台帳に従って絵を返す（または止めておく）`URLProtocol`
final class SkyGazeImageURLProtocol: URLProtocol {
    // MARK: - Constants

    /// 受けるホスト（本物には存在しない名前）
    static let host = "sky-gaze-test.invalid"

    /// 台帳（試験の間で共有。URL ごとに分けて持つ）
    static let ledger = SkyGazeImageNetworkLedger()

    // MARK: - Properties

    /// `startLoading` が呼ばれたスレッド（知らせは、このスレッドで返す）
    private var clientThread: Thread?

    // MARK: - URLProtocol

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == host
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        clientThread = Thread.current
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        switch Self.ledger.begin(url: url, protocolInstance: self) {
        case let .respond(data):
            deliver(data)
        case .hold:
            // 試験が `release(_:)` を呼ぶまで返さない
            break
        case .missing:
            client?.urlProtocol(self, didFailWithError: URLError(.fileDoesNotExist))
        }
    }

    override func stopLoading() {
        Self.ledger.stopped(protocolInstance: self)
    }

    // MARK: - 返す

    /// 止めておいた返事を返す（`startLoading` と同じスレッドで）
    func deliverLater(_ data: Data) {
        guard let clientThread else {
            deliver(data)
            return
        }
        perform(#selector(deliverOnClientThread(_:)), on: clientThread, with: data as NSData, waitUntilDone: false)
    }

    @objc private func deliverOnClientThread(_ data: NSData) {
        deliver(data as Data)
    }

    /// 200 の返事と絵を返して終える
    private func deliver(_ data: Data) {
        guard let url = request.url,
              let response = HTTPURLResponse(
                  url: url,
                  statusCode: 200,
                  httpVersion: "HTTP/1.1",
                  headerFields: ["Content-Type": "image/jpeg", "Content-Length": "\(data.count)"]
              )
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
}

// MARK: - 台帳

/// URL ごとの返し方と、数（届いた回数・返す前に取り消された回数）
final class SkyGazeImageNetworkLedger: @unchecked Sendable {
    /// 届いたときの扱い
    enum Action {
        /// すぐ返す
        case respond(Data)
        /// 試験が放すまで止めておく
        case hold
        /// 返し方が決まっていない（失敗させる）
        case missing
    }

    /// URL ごとの返し方
    private struct Plan {
        let data: Data
        var isHeld: Bool
    }

    private let lock = NSLock()
    private var plans: [URL: Plan] = [:]
    private var startCounts: [URL: Int] = [:]
    private var cancelCounts: [URL: Int] = [:]
    /// 止めておいて、まだ返していない通信
    private var held: [URL: [SkyGazeImageURLProtocol]] = [:]

    /// URL に返す絵を決める
    /// - Parameters:
    ///   - url: URL
    ///   - data: 返す絵
    ///   - holdUntilReleased: true なら、`release(_:)` を呼ぶまで返さない
    func register(_ url: URL, data: Data, holdUntilReleased: Bool = false) {
        lock.lock()
        defer { lock.unlock() }
        plans[url] = Plan(data: data, isHeld: holdUntilReleased)
    }

    /// 止めておいた通信を全部返し、以後はすぐ返す
    func release(_ url: URL) {
        lock.lock()
        let waiting = held[url] ?? []
        held[url] = nil
        let data = plans[url]?.data
        plans[url]?.isHeld = false
        lock.unlock()
        guard let data else { return }
        for protocolInstance in waiting {
            protocolInstance.deliverLater(data)
        }
    }

    /// 届いた回数（通信の回数）
    func startCount(_ url: URL) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return startCounts[url] ?? 0
    }

    /// 返す前に取り消された回数
    func cancelCount(_ url: URL) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return cancelCounts[url] ?? 0
    }

    /// 通信が届いた（数えて、扱いを返す）
    fileprivate func begin(url: URL, protocolInstance: SkyGazeImageURLProtocol) -> Action {
        lock.lock()
        defer { lock.unlock() }
        startCounts[url, default: 0] += 1
        guard let plan = plans[url] else { return .missing }
        if plan.isHeld {
            held[url, default: []].append(protocolInstance)
            return .hold
        }
        return .respond(plan.data)
    }

    /// 通信が終わった・取り消された（止めておいたまま終わったなら、取り消しとして数える）
    fileprivate func stopped(protocolInstance: SkyGazeImageURLProtocol) {
        lock.lock()
        defer { lock.unlock() }
        guard let url = protocolInstance.request.url,
              var waiting = held[url],
              let index = waiting.firstIndex(where: { $0 === protocolInstance }) else { return }
        waiting.remove(at: index)
        held[url] = waiting.isEmpty ? nil : waiting
        cancelCounts[url, default: 0] += 1
    }
}

// MARK: - 試験の道具

/// 写真の読み込みの試験の道具（試験専用のキャッシュと通信の部品・絵・待つ）
enum SkyGazeImageTestKit {
    /// 試験ごとに新しい URL を作る（台帳は共有なので、試験の間で混ざらないように）
    static func makeURL(_ name: String = "photo") -> URL {
        URL(string: "https://\(SkyGazeImageURLProtocol.host)/\(UUID().uuidString)/\(name).jpg")!
    }

    /// 試験専用のキャッシュ（名前を毎回変える。標準のキャッシュに混ぜない）
    static func makeCache() -> ImageCache {
        ImageCache(name: "SkyGazeTest-\(UUID().uuidString)")
    }

    /// 試験専用の通信の部品（通信の代わり `SkyGazeImageURLProtocol` を入れる。名前を毎回変える）
    static func makeDownloader() -> ImageDownloader {
        let downloader = ImageDownloader(name: "SkyGazeTest-\(UUID().uuidString)")
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SkyGazeImageURLProtocol.self] + (configuration.protocolClasses ?? [])
        downloader.sessionConfiguration = configuration
        return downloader
    }

    /// 決めたピクセルの大きさの JPEG を作る（単色の地に枠を描くだけ。描けなければ試験を落とす）
    static func jpeg(width: Int, height: Int) throws -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: width, height: height)
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.systemTeal.setFill()
            context.cgContext.fill(CGRect(origin: .zero, size: size))
            UIColor.white.setStroke()
            context.cgContext.setLineWidth(20)
            context.cgContext.stroke(CGRect(origin: .zero, size: size).insetBy(dx: 10, dy: 10))
        }
        return try XCTUnwrap(image.jpegData(compressionQuality: 0.8), "試験の絵を JPEG にできなかった")
    }

    /// 画面（window scene の screen）の大きさと倍率（試験が期待の値を自分で作るのに使う。本番の値を写さない）
    @MainActor
    static func screen() throws -> (size: CGSize, scale: CGFloat) {
        let screen = try XCTUnwrap(
            UIApplication.shared.connectedScenes.lazy.compactMap { ($0 as? UIWindowScene)?.screen }.first,
            "試験のホストのアプリに画面（window scene）が無い"
        )
        return (screen.bounds.size, screen.scale)
    }

    /// 条件がそろうまで待つ（main を止めずに 20ms ずつ見る。時間を越えたら試験を落とす）
    @MainActor
    static func waitUntil(
        timeout: TimeInterval = 10,
        _ message: @autoclosure () -> String,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ condition: () -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() > deadline {
                XCTFail("待ちきれなかった（\(timeout) 秒）: \(message())", file: file, line: line)
                throw CancellationError()
            }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    /// Kingfisher の標準の道で 1 枚読む（表示と同じ道＝`KingfisherManager.shared`）
    @MainActor
    static func retrieve(_ url: URL, options: KingfisherOptionsInfo) async throws -> RetrieveImageResult {
        try await withCheckedThrowingContinuation { continuation in
            KingfisherManager.shared.retrieveImage(with: .network(url), options: options) { result in
                continuation.resume(with: result.mapError { $0 as Error })
            }
        }
    }
}
