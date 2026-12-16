//
//  SkyAlbumAssemblyPositiveControlTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの本番の組み立てと、判定を遅らせて組む作りの陽性対照（Kiro sky-photo-auto-album タスク15.1 の前半）
//
//  - 1 か所だけ壊した作りを、本物と同じ台本（SkyAlbumAssemblyTests の Y 場面・B 場面）に流し、見つけた破れが、
//    壊した所の分とぴったり同じで、本物の確かめ（破れが空）が XCTExpectFailure の中で赤になることを見る（SkyRuleTable.assertFlawCaught）。
//    期待の破れ（赤のマス）は、書いた後・流す前に、壊した流れを場面ごとにたどって手で決めた
//  - Y 場面に流す作り（Z4〜Z9）は、壊したスキャンの包み（FlawedLazyScanner）。判定を組む・覚える所だけを持ち、
//    組んだ判定を渡した本物のスキャン（init(reader:classifier:...)）で回す（回し方は本物と同じ）
//  - B 場面に流す作り（Z10・Z11）は、壊した組み立て（FlawedAssembly）。壊していない所は本物の組み立てと同じ
//  - J 場面（SkyAlbumAssemblyTests の係の段）の壊した作り（Z1〜Z3）は、壊した係の中に置く決まりなので
//    SkyAlbumCoordinatorPositiveControlTests にある
//  - 赤の無いマス（Y の 25 マス中 11）：Y1 の版・流れ・記録の版／Y2 の流れ／Y3 の流れ・記録の版／Y4 の版／
//    Y5 の組んだ回数・版・流れ・記録の版
//  - 赤の無いマス（B の 25 マス中 16。B4・B5 はタスク15.5 で足した）：B1 の記録の版・名前の呼び出し・アルバムの名前／
//    B2 の一覧を読んだ回数・記録の版・名前の呼び出し・アルバムの名前／B3 の一覧を読んだ回数・記録の版／
//    B4 の一覧を読んだ回数・記録の版・名前の呼び出し・アルバムの名前／B5 の記録の版・名前の呼び出し・アルバムの名前。
//    B2・B4 の「一覧を読むのは 1 回だけ」は、組み立ての段では赤になる作りを置いていない（同じ仕組みの赤は Y2 の Z5）。
//    添え物を読むときに「組まない」場面の、係の側の赤は EX 場面（SkyAlbumCoordinatorPositiveControlTests の Z163〜Z165）
//  - 赤の無いマスは、ほかの場面で同じ決め事が赤になるか、ここを変える作りを置いていない所（陽性対照が無いので、検証済みとは言わない）
//

import Foundation
@testable import Soramoyou
import XCTest

final class SkyAlbumAssemblyPositiveControlTests: XCTestCase {
    private typealias LazyItem = SkyLazyItem
    private typealias AssemblyItem = SkyAssemblyItem

    // MARK: - 道具

    /// 壊したスキャンの包みを Y 場面に流した破れ
    private static func lazyProblems(_ flaw: FlawedLazyScanner.Flaw) async -> [String] {
        await SkyLazyScannerScript.problems(SkyLazyScannerScript.allScenes) { ports in
            FlawedLazyScanner(flaw: flaw, ports: ports)
        }
    }

    /// Y 場面の赤のマスを、流し手の破れの文の形にし、場面の順・項目の順に並べる（台本に無い番号は、その番号の文を足す）
    private static func brokenLazy(_ marks: (String, [LazyItem])...) -> [String] {
        let scenes = SkyLazyScannerScript.allScenes
        var lines: [String] = []
        for scene in scenes {
            let items = marks.filter { $0.0 == scene.code }.flatMap(\.1)
            for item in LazyItem.allCases where items.contains(item) {
                lines.append(SkyLazyScannerScript.line(scene, item))
            }
        }
        for (code, _) in marks where !scenes.contains(where: { $0.code == code }) {
            lines.append("台本に無い場面：\(code)")
        }
        return lines
    }

    /// 壊した組み立てを B 場面に流した破れ
    private static func assemblyProblems(_ flaw: FlawedAssembly.Flaw) async -> [String] {
        await SkyAssemblyScript.problems(SkyAssemblyScript.allScenes, FlawedAssembly.maker(flaw))
    }

    /// B 場面の赤のマスを、流し手の破れの文の形にし、場面の順・項目の順に並べる（台本に無い番号は、その番号の文を足す）
    private static func brokenAssembly(_ marks: (String, [AssemblyItem])...) -> [String] {
        let scenes = SkyAssemblyScript.allScenes
        var lines: [String] = []
        for scene in scenes {
            let items = marks.filter { $0.0 == scene.code }.flatMap(\.1)
            for item in AssemblyItem.allCases where items.contains(item) {
                lines.append(SkyAssemblyScript.line(scene, item))
            }
        }
        for (code, _) in marks where !scenes.contains(where: { $0.code == code }) {
            lines.append("台本に無い場面：\(code)")
        }
        return lines
    }

    // MARK: - Y 場面（スキャンの段）

    /// 陽性対照 Z4（A1）：作るときに組む作りでは赤になる（作るのは主スレッドの上なので、主スレッドで組んだことにもなる）
    func testPositiveControlZ4BuildsAtInitFails() async {
        let problems = await Self.lazyProblems(.buildsAtInit)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenLazy(
                ("Y1", [.makeCount, .madeOnMainThread]),
                ("Y2", [.madeOnMainThread]),
                ("Y3", [.versions, .madeOnMainThread]),
                ("Y4", [.streamEnds, .madeOnMainThread]),
                ("Y5", [.madeOnMainThread])
            ),
            "作るときに組む作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z5（A2）：組んだ判定を覚えず、版を聞くたび・始めるたびに組み直す作りでは赤になる
    /// （2 回目からは古い版の判定になるので、対象を決めた版と記録の版がずれる）
    func testPositiveControlZ5BuildsEveryTimeFails() async {
        let problems = await Self.lazyProblems(.buildsEveryTime)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenLazy(("Y2", [.makeCount, .versions, .recordVersions])),
            "組んだ判定を覚えない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z6（A4）：組めなかったことを覚えて、以後は組まずに投げる作りでは赤になる
    func testPositiveControlZ6RemembersFailureFails() async {
        let problems = await Self.lazyProblems(.remembersFailure)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenLazy(
                ("Y3", [.makeCount, .versions]),
                ("Y4", [.makeCount, .streamEnds, .recordVersions])
            ),
            "組めなかったことを覚える作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z7（始めるときの守り）：組めなかったときに、何も流さずに閉じる作りでは赤になる
    func testPositiveControlZ7SilentStartFailureFails() async {
        let problems = await Self.lazyProblems(.silentStartFailure)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenLazy(("Y4", [.streamEnds])),
            "組めなかったのに何も流さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z8（始めるときの守り）：走っている印を立ててから組む作り（組めなかったら印が残る）では赤になる
    func testPositiveControlZ8MarksRunningBeforeBuildFails() async {
        let problems = await Self.lazyProblems(.marksRunningBeforeBuild)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenLazy(("Y4", [.makeCount, .streamEnds, .recordVersions])),
            "印を立ててから組む作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z9（A6）：組むのを主スレッドの上で行う作りでは赤になる
    func testPositiveControlZ9BuildsOnMainThreadFails() async {
        let problems = await Self.lazyProblems(.buildsOnMainThread)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenLazy(
                ("Y2", [.madeOnMainThread]),
                ("Y3", [.madeOnMainThread]),
                ("Y4", [.madeOnMainThread]),
                ("Y5", [.madeOnMainThread])
            ),
            "主スレッドの上で組む作りでは確かめが失敗するはず"
        )
    }

    // MARK: - B 場面（組み立ての段）

    /// 陽性対照 Z10（A1・A6）：組み立てるときに判定を組んでスキャンに渡す作りでは赤になる
    /// （組み立ては主スレッドの上なので、どの場面でも主スレッドで一覧を読んだことになる）
    func testPositiveControlZ10BuildsAtAssemblyFails() async {
        let problems = await Self.assemblyProblems(.buildsAtAssembly)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenAssembly(
                ("B1", [.listReads, .readOnMainThread]),
                ("B2", [.readOnMainThread]),
                ("B3", [.readOnMainThread]),
                ("B4", [.readOnMainThread]),
                ("B5", [.listReads, .readOnMainThread])
            ),
            "組み立てるときに判定を組む作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z11（A5・要件8.2）：出口を決まった名前で作る（設定の名前を見ない）作りでは赤になる
    func testPositiveControlZ11FixedAlbumTitleFails() async {
        let problems = await Self.assemblyProblems(.fixedAlbumTitle)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenAssembly(("B3", [.titleCalls, .albumTitle])),
            "出口に決まった名前を直書きする作りでは確かめが失敗するはず"
        )
    }
}

// MARK: - わざと壊したスキャンの包み（陽性対照用・このファイルの中だけ）

/// 判定を組む・覚える所だけを 1 か所壊したスキャンの包み。
/// 組んだ判定（か、組めなかったときの止まった流れ）を決めるまでが壊した所で、その後は、組んだ判定を渡した本物のスキャンで回す
private actor FlawedLazyScanner: SkyLazyScannerUnderTest {
    enum Flaw: Sendable {
        /// Z4：作るときに組む（組めたら覚える。組めなかったら覚えない）
        case buildsAtInit
        /// Z5：組んだ判定を覚えず、版を聞くたび・始めるたびに組み直す
        case buildsEveryTime
        /// Z6：組めなかったことを覚え、以後は組まずに投げる・止まったを流す
        case remembersFailure
        /// Z7：始めるときに組めなければ、何も流さずに閉じる
        case silentStartFailure
        /// Z8：始めるときに、走っている印を立ててから組む（組めなかったら印が残り、次の始めは何も流さずに閉じる）
        case marksRunningBeforeBuild
        /// Z9：組むのを主スレッドの上で行う
        case buildsOnMainThread
    }

    private let flaw: Flaw
    private let ports: SkyLazyScannerPorts
    /// 覚えた判定
    private var classifier: (any SkyPhotoClassifying)?
    /// 組めなかったことの覚え（Z6 だけが使う）
    private var failedOnce = false
    /// 走っている印（Z8 だけが使う。本物と同じく、走り終えたら下ろす）
    private var running = false

    init(flaw: Flaw, ports: SkyLazyScannerPorts) {
        // Z4：作るときに組む（self が組み上がる前に入れる）。作るのは主スレッドの上
        classifier = flaw == .buildsAtInit ? (try? ports.make()) : nil
        self.flaw = flaw
        self.ports = ports
    }

    func classifierVersion() async throws -> SkyClassifierVersion {
        try await prepared().version
    }

    func start(kind: SkyScanKind, targets: [SkyPhotoID]) async -> AsyncStream<SkyScanProgress> {
        if flaw == .marksRunningBeforeBuild {
            guard !running else {
                return Self.closedStream(nil)
            }
            running = true
        }
        let classifier: any SkyPhotoClassifying
        do {
            classifier = try await prepared()
        } catch {
            if flaw == .silentStartFailure {
                return Self.closedStream(nil)
            }
            let stopped = SkyScanProgress(
                kind: kind, total: targets.count, judged: 0, sky: 0, hold: 0, nonSky: 0, pending: [:],
                phase: .stopped(.classifierUnavailable)
            )
            return Self.closedStream(stopped)
        }
        // 組んだ判定を渡した本物のスキャンで回す（回し方は本物と同じ）。閉じる前に走っている印を下ろす（本物と同じ順）
        let scanner = SkyPhotoScanner(
            reader: ports.library, classifier: classifier, store: ports.store, conditions: ports.conditions,
            policy: ports.policy, now: ports.now
        )
        let inner = await scanner.start(kind: kind, targets: targets)
        return AsyncStream { continuation in
            Task {
                for await progress in inner {
                    continuation.yield(progress)
                }
                self.endRun()
                continuation.finish()
            }
        }
    }

    /// 覚えた判定を返す（壊した所はここ）
    private func prepared() async throws -> any SkyPhotoClassifying {
        if flaw == .buildsEveryTime {
            return try build()
        }
        if flaw == .remembersFailure, failedOnce {
            throw SkyAlbumError.classifierUnavailable
        }
        if let classifier {
            return classifier
        }
        do {
            let made: any SkyPhotoClassifying
            if flaw == .buildsOnMainThread {
                let make = ports.make
                made = try await MainActor.run {
                    try make()
                }
            } else {
                made = try ports.make()
            }
            classifier = made
            return made
        } catch {
            if flaw == .remembersFailure {
                failedOnce = true
            }
            throw SkyAlbumError.classifierUnavailable
        }
    }

    /// 組む（覚えない）
    private func build() throws -> any SkyPhotoClassifying {
        do {
            return try ports.make()
        } catch {
            throw SkyAlbumError.classifierUnavailable
        }
    }

    /// 走っている印を下ろす
    private func endRun() {
        running = false
    }

    /// 渡した進み具合を 1 つだけ流して（nil なら何も流さずに）閉じる流れ
    private static func closedStream(_ progress: SkyScanProgress?) -> AsyncStream<SkyScanProgress> {
        AsyncStream { continuation in
            if let progress {
                continuation.yield(progress)
            }
            continuation.finish()
        }
    }
}

// MARK: - わざと壊した組み立て（陽性対照用・このファイルの中だけ）

/// 1 か所だけ壊した組み立て。壊していない所は本物の SkyAlbumAssembly.coordinator と同じ
private enum FlawedAssembly {
    enum Flaw: Sendable {
        /// Z10：組み立てるときに判定を組み、組んだ判定をスキャンに渡す（組めなかったときだけ、組む口を渡す）
        case buildsAtAssembly
        /// Z11：出口を決まった名前（そらもよう｜空）で作る（設定の名前を見ない）
        case fixedAlbumTitle
    }

    /// 壊した組み立ての口
    static func maker(_ flaw: Flaw) -> SkyAssemblyFactory {
        { configuration, parts in
            coordinator(flaw, configuration: configuration, parts: parts)
        }
    }

    @MainActor
    private static func coordinator(
        _ flaw: Flaw, configuration: SkyAlbumConfiguration, parts: SkyAlbumAssemblyParts
    ) -> SkyAlbumCoordinator {
        let settings = configuration.classifier
        let vision = parts.vision
        let makeCoverageProvider = parts.makeCoverageProvider
        let makeClassifier: @Sendable () throws -> any SkyPhotoClassifying = {
            try settings.makeClassifier(vision: vision, coverageProvider: makeCoverageProvider())
        }
        let scanner = if flaw == .buildsAtAssembly, let built = try? makeClassifier() {
            // Z10：組み立てるときに組む
            SkyPhotoScanner(
                reader: parts.reader, classifier: built, store: parts.store, conditions: parts.conditions,
                policy: configuration.scanPolicy
            )
        } else {
            SkyPhotoScanner(
                reader: parts.reader, makeClassifier: makeClassifier, store: parts.store, conditions: parts.conditions,
                policy: configuration.scanPolicy
            )
        }
        // Z11：決まった名前を直書きする
        let title = flaw == .fixedAlbumTitle
            ? SkyAlbumConfiguration.decided(runsIOS17OrLater: true).albumTitle
            : configuration.albumTitle
        let exit = PhotosAlbumExit(albums: parts.albums, reader: parts.reader, store: parts.store, title: title)
        return SkyAlbumCoordinator(
            permission: parts.permission,
            store: parts.store,
            scanner: scanner,
            reader: parts.reader,
            history: parts.history,
            scope: configuration.scanScope,
            conditions: parts.conditions,
            exit: exit,
            notificationCenter: parts.notificationCenter,
            logEvent: parts.logEvent,
            recordError: parts.recordError
        )
    }
}
