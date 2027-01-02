//
//  SkyPhotoScannerFinishedCallTests.swift ⭐️
//  SoramoyouTests
//
//  スキャンが 1 枚終えるごとに呼ぶ口のテストと陽性対照（Kiro sky-photo-auto-album タスク23.1・要件17.11）
//
//  - 見るのは 2 つ：① 呼ばれた回数が、始めた写真の数と同じ ② n 枚目を取り出す時点で、もう n-1 回呼ばれている
//    （窓の終わりにまとめて呼ぶ作りは、回数だけを合わせても ② で赤になる。② は同時に 1 枚の場面だけで見る）
//  - 進み具合の流れ・保存・数え方が変わらないことは、口を渡さない今の台本（SkyPhotoScannerTests）が見る
//

import Foundation
@testable import Soramoyou
import XCTest

final class SkyPhotoScannerFinishedCallTests: XCTestCase {
    // MARK: - 道具

    /// 口つきでスキャンを始める手（本物と、壊した作りを同じ場面に流すため）
    private typealias Starter = @Sendable (
        SkyPhotoScanner, [SkyPhotoID], @escaping @Sendable () -> Void
    ) async -> AsyncStream<SkyScanProgress>

    /// 本物：スキャンの口をそのまま使う
    private static let real: Starter = { scanner, targets, onPhotoFinished in
        await scanner.start(kind: .initial, targets: targets, onPhotoFinished: onPhotoFinished)
    }

    /// 壊した作り：窓 1 つを終えるごと（running が流れるごと）にしか呼ばない
    private static let oncePerWindow: Starter = { scanner, targets, onPhotoFinished in
        let source = await scanner.start(kind: .initial, targets: targets)
        return AsyncStream { continuation in
            Task {
                for await progress in source {
                    if progress.phase == .running {
                        onPhotoFinished()
                    }
                    continuation.yield(progress)
                }
                continuation.finish()
            }
        }
    }

    /// 呼ばれた回数と、取り出しのたびに見た回数（actor と子の処理から同時に触られるので鍵つき）
    private final class CallLog: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        private var beforeFetch: [Int] = []

        func finished() {
            lock.withLock { count += 1 }
        }

        func fetching() {
            lock.withLock { beforeFetch.append(count) }
        }

        var seen: (count: Int, beforeFetch: [Int]) {
            lock.withLock { (count, beforeFetch) }
        }
    }

    /// 途中で起こすこと
    private enum Event {
        case none
        /// 2 枚目を取り出す前に温度を上げ、一時停止したら下げる
        case heatsAndCools
        /// 2 枚目を取り出す前に中断する
        case pauses
    }

    /// 場面
    private struct Scene {
        let label: String
        let count: Int
        var maxConcurrent = 1
        var commitEvery = 3
        var event = Event.none
        /// 取り出せない写真・判定器が投げる写真・判定済みの記録がある写真を混ぜる
        var hasUnjudgeable = false
        /// 始めた写真の数（＝呼ばれるはずの回数）
        let started: Int
    }

    private static let scenes: [Scene] = [
        Scene(label: "窓をまたぐ（3・3・1）", count: 7, started: 7),
        Scene(label: "未処理も数える", count: 4, commitEvery: 100, hasUnjudgeable: true, started: 4),
        Scene(label: "温度の一時停止の後も続く", count: 6, event: .heatsAndCools, started: 6),
        Scene(label: "中断した写真も数え、始めていない写真は数えない", count: 5, commitEvery: 100, event: .pauses, started: 2),
        Scene(label: "同時に 2 枚", count: 5, maxConcurrent: 2, commitEvery: 100, started: 5),
    ]

    /// 場面を流し、期待と違った場面の名前を返す
    private static func problems(_ start: Starter) async -> [String] {
        var found: [String] = []
        for scene in scenes where await !holds(scene, start) {
            found.append(scene.label)
        }
        return found
    }

    /// 場面を 1 つ流し、①② がどちらも期待どおりなら true
    private static func holds(_ scene: Scene, _ start: Starter) async -> Bool {
        let targets = SkyFixture.photos(1 ... scene.count)
        let library = FakeSkyLibrary(photos: targets)
        let classifier = FakeSkyClassifier(library: library, inputLongSide: 768)
        classifier.fallback = SkyClassification(verdict: .sky, isHighConfidence: false)
        var records: [SkyPhotoRecord] = []
        if scene.hasUnjudgeable {
            // p01＝iCloud だけ（記録なし）・p02＝判定器が投げる・p03＝iCloud だけで判定済みの記録あり（書かない写真）・p04＝判定できる
            library.setImageOutcome(.inCloudOnly, for: SkyFixture.photo(1))
            classifier.setFailure(for: SkyFixture.photo(2))
            library.setImageOutcome(.inCloudOnly, for: SkyFixture.photo(3))
            records = [SkyFixture.record(3, SkyFixture.judged(.sky))]
        }
        let conditions = SkyScannerConditions()
        let scanner = SkyPhotoScanner(
            reader: library, classifier: classifier,
            store: FakeSkyRecordStore(records: records, state: .initial), conditions: conditions,
            policy: SkyScanPolicy(maxConcurrent: scene.maxConcurrent, commitEvery: scene.commitEvery, acceptsDegraded: true)
        )
        let log = CallLog()
        let event = scene.event
        library.setImageFetchHook { _, fetchNumber in
            log.fetching()
            guard fetchNumber == 2 else { return }
            switch event {
            case .none:
                break
            case .heatsAndCools:
                await conditions.send(.thermalChanged(.high))
            case .pauses:
                await scanner.pause()
            }
        }

        for await progress in await start(scanner, targets, { log.finished() }) where progress.phase == .pausedThermal {
            await conditions.send(.thermalChanged(.normal))
        }

        let seen = log.seen
        let inOrder = scene.maxConcurrent > 1 || seen.beforeFetch == Array(0 ..< scene.started)
        return seen.count == scene.started && inOrder
    }

    // MARK: - テスト

    /// 本物は、どの場面でも 1 枚終えるごとに 1 回ずつ呼ぶ
    func testCallsOncePerStartedPhoto() async {
        let problems = await Self.problems(Self.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: Self.scenes.map(\.label), problems: problems), [])
    }

    /// 陽性対照：窓ごとにしか呼ばない作りでは、全部の場面が赤になる
    func testPositiveControlOncePerWindowFails() async {
        let problems = await Self.problems(Self.oncePerWindow)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.scenes.map(\.label), "窓ごとにしか呼ばない作りでは確かめが失敗するはず"
        )
    }
}
