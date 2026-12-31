//
//  SkyScanLoadProbeTests.swift
//  SoramoyouTests
//
//  空写真の自動アルバムのスキャンの重さを測る道具のテスト ⭐️
//  （Kiro sky-photo-auto-album タスク17.8・Debug だけ）
//
//  - 本物の PhotoKit・Vision・端末の状態・live() は呼ばない（偽物の写真ライブラリ・判定・端末の状態・時計で流す）。
//    出荷のスキャン（SkyPhotoScanner）と記録の係（CoreDataSkyAlbumRecordStore）は本物を、テストだけの一時フォルダで使う
//  - 時計は偽物。判定 1 枚ごとに偽の判定が時計を進める（本当には待たない。Mac の負荷で結果が揺れないため）
//  - 名前に PositiveControl が付くテストが陽性対照。XCTExpectFailure で「壊した作りでは失敗すること」を確かめる。
//    壊した作りはこのファイルの private な関数にして、本体には入れない
//  - 見本の識別子は繰り返しの形（SkyFixture）。ランダムに見える UUID は書かない（GitGuardian が止める）
//

#if DEBUG
    import Foundation
    @testable import Soramoyou
    import XCTest

    final class SkyScanLoadProbeTests: XCTestCase {
        // MARK: - 土台

        /// テストだけの一時フォルダ（道具のフォルダの頭とは違う名前にする）
        private var scratchBase: URL!

        override func setUpWithError() throws {
            try super.setUpWithError()
            scratchBase = FileManager.default.temporaryDirectory
                .appending(path: "ScanLoadTests-\(UUID().uuidString)", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: scratchBase, withIntermediateDirectories: true)
        }

        override func tearDownWithError() throws {
            if let scratchBase {
                try? FileManager.default.removeItem(at: scratchBase)
            }
            scratchBase = nil
            try super.tearDownWithError()
        }

        /// 道具のフォルダの頭を持つ、base の中の名前
        private func leftovers(in base: URL) -> [String] {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: base.path)) ?? []
            return names.filter { $0.hasPrefix(SkyScanLoadScratch.prefix) }.sorted()
        }

        /// 偽物の時計と値の口（見本は始めと終わりの 2 つだけになるよう、間隔を長くする）
        private func environment(
            clock: ProbeClock, thermal: ProcessInfo.ThermalState = .nominal
        ) -> SkyScanLoadEnvironment {
            SkyScanLoadEnvironment(
                uptime: { clock.now() },
                thermalState: { thermal },
                memory: { SkyLabPoCMemorySnapshot(physFootprint: 1000, lifetimePeak: 2000) },
                battery: { SkyScanLoadBattery(level: 0.5, isUnplugged: true) },
                isOptimized: true,
                sampleInterval: .seconds(3600)
            )
        }

        /// 出荷のスキャンを、偽物の写真 5 枚と、1 枚ごとに時計を step 秒進める偽の判定で組んだ係
        private func makeRunner(
            clock: ProbeClock, step: TimeInterval, thermal: ProcessInfo.ThermalState = .nominal,
            builds: ProbeCounter = ProbeCounter()
        ) -> SkyScanLoadRunner {
            let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 5))
            return SkyScanLoadRunner(
                parts: SkyScanLoadParts(
                    reader: library,
                    makeClassifier: {
                        builds.increment()
                        return ClockAdvancingClassifier(clock: clock, step: step)
                    },
                    conditions: FakeSkyDeviceConditions()
                ),
                environment: environment(clock: clock, thermal: thermal),
                configuration: .decided(runsIOS17OrLater: true),
                scratchBase: scratchBase
            )
        }

        // MARK: - 1. 出荷のスキャンで流して、1 枚あたりが計算どおり

        func testRunWithShippedScannerDividesElapsedByJudgedPhotos() async throws {
            let clock = ProbeClock()
            let runner = makeRunner(clock: clock, step: 0.1)
            let report = try await runner.run(SkyScanLoadRequest(maxConcurrent: 1, photoLimit: 3)) { _ in }.get()

            // 新しい順の先頭 3 枚だけを渡し、最後まで回し終える
            XCTAssertEqual(report.targetCount, 3)
            XCTAssertEqual(report.last?.phase, .completed)
            XCTAssertEqual(report.last?.judged, 3)
            // 1 枚 0.1 秒 × 3 枚＝0.3 秒。一時停止は無いので、1 枚あたり 100 ミリ秒
            XCTAssertEqual(report.elapsed, 0.3, accuracy: 1e-9)
            XCTAssertEqual(report.paused, 0)
            XCTAssertEqual(try XCTUnwrap(report.millisecondsPerPhoto), 100, accuracy: 1e-6)
            // 保存のまとめは設定の値のまま（ここで値の写しは作らず、設定と同じかだけを見る）
            XCTAssertEqual(report.commitEvery, SkyAlbumConfiguration.decided(runsIOS17OrLater: true).scanPolicy.commitEvery)
            XCTAssertTrue(report.isValid)
            // 使い捨ての記録は回の終わりに消える
            XCTAssertEqual(leftovers(in: scratchBase), [])
        }

        /// 陽性対照：判定の待ちが時計に届かない作りでは、1 枚あたりが 100 ミリ秒にならない
        func testRunPositiveControlJudgingThatDoesNotMoveClockFailsPerPhoto() async throws {
            let clock = ProbeClock()
            let runner = makeRunner(clock: clock, step: 0)
            let report = try await runner.run(SkyScanLoadRequest(maxConcurrent: 1, photoLimit: 3)) { _ in }.get()
            let perPhoto = report.millisecondsPerPhoto ?? -1
            XCTExpectFailure("待ちが時計に届かない作りでは、1 枚あたりが 100 ミリ秒にならないはず") {
                XCTAssertEqual(perPhoto, 100, accuracy: 1e-6)
            }
        }

        /// nominal でなければ、判定を組む前に断る（fair でも始めない）
        func testRunRefusesBeforeBuildingClassifierUnlessNominal() async {
            let builds = ProbeCounter()
            let runner = makeRunner(clock: ProbeClock(), step: 0.1, thermal: .fair, builds: builds)
            let result = await runner.run(SkyScanLoadRequest(maxConcurrent: 1, photoLimit: 3)) { _ in }
            XCTAssertEqual(result, .failure(.refused(.notNominal(.fair))))
            XCTAssertEqual(builds.value, 0)
            XCTAssertEqual(leftovers(in: scratchBase), [])
        }

        // MARK: - 2. 始めてよいか

        func testRefusalOnlyAllowsNominalAndValidRequestWhileIdle() {
            let request = SkyScanLoadRequest(maxConcurrent: 1, photoLimit: 10)
            XCTAssertNil(SkyScanLoadMath.refusal(thermal: .nominal, isRunning: false, request: request))
            XCTAssertEqual(SkyScanLoadMath.refusal(thermal: .fair, isRunning: false, request: request), .notNominal(.fair))
            XCTAssertEqual(
                SkyScanLoadMath.refusal(thermal: .serious, isRunning: false, request: request), .notNominal(.serious)
            )
            XCTAssertEqual(SkyScanLoadMath.refusal(thermal: .nominal, isRunning: true, request: request), .running)
            XCTAssertEqual(
                SkyScanLoadMath.refusal(
                    thermal: .nominal, isRunning: false, request: SkyScanLoadRequest(maxConcurrent: 0, photoLimit: 10)
                ),
                .invalidRequest
            )
            XCTAssertEqual(
                SkyScanLoadMath.refusal(
                    thermal: .nominal, isRunning: false, request: SkyScanLoadRequest(maxConcurrent: 1, photoLimit: 0)
                ),
                .invalidRequest
            )
        }

        /// 陽性対照：2 段（SkyThermalLevel）で比べる作りでは、fair でも始めてしまう
        func testRefusalPositiveControlTwoLevelThermalLetsFairThrough() {
            let refusal = brokenRefusalWithTwoLevels(thermal: .fair)
            XCTExpectFailure("2 段で比べる作りでは、fair を断らないはず") {
                XCTAssertEqual(refusal, .notNominal(.fair))
            }
        }

        // MARK: - 3. 温度の一時停止の秒と、それを引いた 1 枚あたり

        func testPausedSecondsRunFromPausedThermalToNormalNotice() {
            // 知らせで戻る：2 秒から 7 秒まで
            XCTAssertEqual(SkyScanLoadMath.pausedSeconds(Self.pausedThenResumed, endTime: 9), 5, accuracy: 1e-9)
            // 一時停止のまま止まった：止まった時刻まで
            XCTAssertEqual(
                SkyScanLoadMath.pausedSeconds(
                    [mark(1, .thermal(.high)), mark(2, .phase(.pausedThermal)), mark(4, .phase(.stopped(nil)))],
                    endTime: 6
                ),
                2,
                accuracy: 1e-9
            )
            // 一時停止のまま流れが閉じた：終わりまで
            XCTAssertEqual(
                SkyScanLoadMath.pausedSeconds([mark(1, .thermal(.high)), mark(2, .phase(.pausedThermal))], endTime: 6),
                4,
                accuracy: 1e-9
            )
            // 一時停止を流したときには、もう「ふつう」に戻っていた（スキャンは待たない）：数えない
            XCTAssertEqual(
                SkyScanLoadMath.pausedSeconds(
                    [
                        mark(1, .thermal(.high)), mark(1.5, .thermal(.normal)),
                        mark(2, .phase(.pausedThermal)), mark(3, .phase(.completed)),
                    ],
                    endTime: 3
                ),
                0,
                accuracy: 1e-9
            )
            // 2 回の一時停止を足す
            XCTAssertEqual(
                SkyScanLoadMath.pausedSeconds(
                    [
                        mark(1, .thermal(.high)), mark(2, .phase(.pausedThermal)), mark(3, .thermal(.normal)),
                        mark(4, .phase(.running)), mark(5, .thermal(.high)), mark(6, .phase(.pausedThermal)),
                        mark(9, .thermal(.normal)), mark(10, .phase(.completed)),
                    ],
                    endTime: 10
                ),
                4,
                accuracy: 1e-9
            )
            // 入った順が時刻の順でなくても、時刻の順に見る
            XCTAssertEqual(
                SkyScanLoadMath.pausedSeconds(
                    [mark(2, .phase(.pausedThermal)), mark(1, .thermal(.high)), mark(5, .thermal(.normal))],
                    endTime: 6
                ),
                3,
                accuracy: 1e-9
            )
        }

        func testReportSubtractsPauseBeforeDividingByJudged() {
            let report = makeReport(marks: Self.pausedThenResumed, elapsed: 9, judged: 4)
            // （9 − 5）秒 ÷ 4 枚＝1000 ミリ秒
            XCTAssertEqual(report.paused, 5, accuracy: 1e-9)
            XCTAssertEqual(try XCTUnwrap(report.millisecondsPerPhoto), 1000, accuracy: 1e-6)
            // 判定できた写真が 0 枚なら、1 枚あたりは出さない（0 で割らない）
            XCTAssertNil(makeReport(marks: [], elapsed: 9, judged: 0).millisecondsPerPhoto)
        }

        /// 陽性対照 A：一時停止を引かない作りでは、1 枚あたりが 1000 ミリ秒にならない
        func testPausePositiveControlAWithoutSubtractingPauseFailsPerPhoto() {
            let perPhoto = brokenPerPhotoIgnoringPause(elapsed: 9, judged: 4)
            XCTExpectFailure("一時停止を引かない作りでは、1 枚あたりが 1000 ミリ秒にならないはず") {
                XCTAssertEqual(perPhoto, 1000, accuracy: 1e-6)
            }
        }

        /// 陽性対照 B：一時停止の始めを「高い」の知らせから数える作りでは、秒が 5 にならない
        func testPausePositiveControlBCountingFromHighNoticeFailsPausedSeconds() {
            let paused = brokenPausedSecondsFromHighNotice(Self.pausedThenResumed, endTime: 9)
            XCTExpectFailure("「高い」の知らせから数える作りでは、一時停止が 5 秒にならないはず") {
                XCTAssertEqual(paused, 5, accuracy: 1e-9)
            }
        }

        // MARK: - 4. メモリの山

        func testRunPeakOnlyWhenLifetimePeakRoseDuringRun() {
            XCTAssertEqual(SkyScanLoadMath.runPeak(startLifetimePeak: 100, endLifetimePeak: 150), 150)
            // 起動直後の山のほうが高い（回の間に上がらなかった）：回の山は分からない
            XCTAssertNil(SkyScanLoadMath.runPeak(startLifetimePeak: 150, endLifetimePeak: 150))
            XCTAssertNil(SkyScanLoadMath.runPeak(startLifetimePeak: nil, endLifetimePeak: 150))
            XCTAssertNil(SkyScanLoadMath.runPeak(startLifetimePeak: 150, endLifetimePeak: nil))
            // 見本の使用量の最大は、読めた見本だけから取る
            let report = makeReport(
                marks: [], elapsed: 4, judged: 1,
                samples: [
                    sample(0, footprint: 300), sample(2, footprint: nil), sample(4, footprint: 500),
                ]
            )
            XCTAssertEqual(report.sampledMaxFootprint, 500)
        }

        /// 陽性対照：終わりの山をそのまま出す作りでは、上がらなかった回にも山が出てしまう
        func testRunPeakPositiveControlAlwaysUsingEndPeakFailsWhenPeakDidNotRise() {
            let peak = brokenRunPeakAlwaysEnd(startLifetimePeak: 150, endLifetimePeak: 150)
            XCTExpectFailure("終わりの山をそのまま出す作りでは、nil にならないはず") {
                XCTAssertNil(peak)
            }
        }

        // MARK: - 5. 電池

        func testBatteryDropOnlyWhenUnpluggedThroughoutAndReadable() {
            let unplugged = [sample(0, level: 0.80), sample(2, level: 0.79), sample(4, level: 0.75)]
            XCTAssertEqual(try XCTUnwrap(SkyScanLoadMath.batteryDrop(unplugged)), 0.05, accuracy: 1e-6)
            // 途中で 1 回でも電源につないだ回は無効
            XCTAssertNil(
                SkyScanLoadMath.batteryDrop(
                    [sample(0, level: 0.80), sample(2, level: 0.79, unplugged: false), sample(4, level: 0.75)]
                )
            )
            // 終わりの残りが読めなければ無効
            XCTAssertNil(SkyScanLoadMath.batteryDrop([sample(0, level: 0.80), sample(2, level: nil)]))
            XCTAssertNil(SkyScanLoadMath.batteryDrop([]))
        }

        /// 陽性対照：始めの見本だけで電源を見る作りでは、途中でつないだ回にも減りが出てしまう
        func testBatteryPositiveControlCheckingFirstSampleOnlyFailsWhenPluggedMidway() {
            let drop = brokenBatteryDropFirstSampleOnly(
                [sample(0, level: 0.80), sample(2, level: 0.79, unplugged: false), sample(4, level: 0.75)]
            )
            XCTExpectFailure("始めの見本だけで見る作りでは、nil にならないはず") {
                XCTAssertNil(drop)
            }
        }

        // MARK: - 6. 温度の段ごとの秒と、比べに使えるか

        func testThermalSecondsHoldEachSampleUntilNext() {
            let seconds = SkyScanLoadMath.thermalSeconds(
                [sample(0, thermal: .nominal), sample(2, thermal: .fair), sample(6, thermal: .serious)], endTime: 10
            )
            XCTAssertEqual(seconds, [.nominal: 2, .fair: 4, .serious: 4])
        }

        func testReportIsValidOnlyWhenCompletedInForegroundAndOptimized() {
            XCTAssertTrue(makeReport(marks: [], elapsed: 1, judged: 1).isValid)
            XCTAssertFalse(makeReport(marks: [], elapsed: 1, judged: 1, wentToBackground: true).isValid)
            XCTAssertFalse(makeReport(marks: [], elapsed: 1, judged: 1, isOptimized: false).isValid)
            XCTAssertFalse(makeReport(marks: [], elapsed: 1, judged: 1, phase: .stopped(nil)).isValid)
        }

        // MARK: - 7. 端末の状態の中継

        /// 中継は知らせをそのままスキャンへ渡し、温度とメモリの警告だけを時刻つきで控える（低電力は控えない）
        func testConditionsRecorderPassesNoticesThroughAndLogsThermalAndMemoryWarning() async {
            let inner = FakeSkyDeviceConditions()
            let log = SkyScanLoadLog()
            let clock = ProbeClock()
            let recorder = SkyScanLoadConditionsRecorder(inner: inner, log: log, uptime: { clock.now() })
            // 本物の流れは events() の中ですぐ取るので、この後に送った知らせは落ちない
            var iterator = recorder.events().makeAsyncIterator()
            inner.send(.thermalChanged(.high))
            inner.send(.lowPowerChanged(true))
            inner.send(.memoryWarning)
            var received: [SkyDeviceConditionEvent] = []
            for _ in 0 ..< 3 {
                if let event = await iterator.next() {
                    received.append(event)
                }
            }
            XCTAssertEqual(received, [.thermalChanged(.high), .lowPowerChanged(true), .memoryWarning])
            XCTAssertEqual(log.marks.map(\.kind), [.thermal(.high), .memoryWarning])
        }

        /// 陽性対照：控えずに渡すだけの作りでは、印が残らない
        func testConditionsRecorderPositiveControlPassingWithoutLoggingFails() async {
            let inner = FakeSkyDeviceConditions()
            let log = SkyScanLoadLog()
            let recorder = BrokenNonLoggingRecorder(inner: inner)
            var iterator = recorder.events().makeAsyncIterator()
            inner.send(.thermalChanged(.high))
            inner.send(.memoryWarning)
            _ = await iterator.next()
            _ = await iterator.next()
            let kinds = log.marks.map(\.kind)
            XCTExpectFailure("控えない作りでは、印が残らないはず") {
                XCTAssertEqual(kinds, [.thermal(.high), .memoryWarning])
            }
        }

        // MARK: - 8. 使い捨ての置き場

        func testScratchDirectoryIsFreshAndNeverTheRealStore() {
            let fileManager = FileManager.default
            let leftover = scratchBase.appending(path: SkyScanLoadScratch.prefix + "old", directoryHint: .isDirectory)
            let unrelated = scratchBase.appending(path: "keep", directoryHint: .isDirectory)
            XCTAssertNoThrow(try fileManager.createDirectory(at: leftover, withIntermediateDirectories: true))
            XCTAssertNoThrow(try fileManager.createDirectory(at: unrelated, withIntermediateDirectories: true))

            let first = SkyScanLoadScratch.freshDirectory(in: scratchBase)
            let second = SkyScanLoadScratch.freshDirectory(in: scratchBase)
            // 前の回の残りは消え、ほかのフォルダは残る
            XCTAssertFalse(fileManager.fileExists(atPath: leftover.path))
            XCTAssertTrue(fileManager.fileExists(atPath: unrelated.path))
            // 回ごとに違うフォルダで、base の中にあり、本物の記録の置き場ではない
            XCTAssertNotEqual(first, second)
            XCTAssertTrue(first.lastPathComponent.hasPrefix(SkyScanLoadScratch.prefix))
            XCTAssertEqual(first.deletingLastPathComponent().standardizedFileURL, scratchBase.standardizedFileURL)
            XCTAssertNotEqual(first.standardizedFileURL, SkyAlbumRecordFiles.defaultDirectory.standardizedFileURL)
        }

        /// 陽性対照：本物の置き場を返す作りでは、「本物の置き場ではない」の確かめが失敗する
        func testScratchPositiveControlReturningRealStoreFails() {
            let directory = brokenFreshDirectoryReturningRealStore(in: scratchBase)
            XCTExpectFailure("本物の置き場を返す作りでは、違うはずの確かめが失敗するはず") {
                XCTAssertNotEqual(directory.standardizedFileURL, SkyAlbumRecordFiles.defaultDirectory.standardizedFileURL)
                XCTAssertTrue(directory.lastPathComponent.hasPrefix(SkyScanLoadScratch.prefix))
            }
        }

        // MARK: - 9. 回の間だけ画面を消さない

        /// 始めると消さない側にし、終わると始めたときの値へ戻す（もともと消さない側なら、そのまま）
        @MainActor
        func testIdleTimerGuardKeepsScreenOnOnlyDuringRunAndRestoresPrevious() {
            let screen = ProbeIdleTimer(value: false)
            let guardOff = SkyScanLoadIdleTimerGuard(read: { screen.value }, write: { screen.value = $0 })
            // 始めていないのに終わりを呼んでも、何も書かない
            guardOff.end()
            XCTAssertEqual(screen.writes, [])
            guardOff.begin()
            XCTAssertTrue(screen.value)
            // 続けて始めても、控えるのは最初の値だけ（終わると最初の値へ戻る）
            guardOff.begin()
            guardOff.end()
            XCTAssertFalse(screen.value)
            XCTAssertEqual(screen.writes, [true, false])

            // もともと消さない側だったなら、終わっても消さない側のまま
            let alreadyOn = ProbeIdleTimer(value: true)
            let guardOn = SkyScanLoadIdleTimerGuard(read: { alreadyOn.value }, write: { alreadyOn.value = $0 })
            guardOn.begin()
            guardOn.end()
            XCTAssertTrue(alreadyOn.value)
        }

        /// 陽性対照：終わりにいつも「消す側」へ戻す作りでは、もともと消さない側だった値を変えてしまう
        @MainActor
        func testIdleTimerPositiveControlAlwaysTurningOffAtEndFailsWhenItWasOn() {
            let alreadyOn = ProbeIdleTimer(value: true)
            brokenIdleTimerRunAlwaysTurningOff(alreadyOn)
            let value = alreadyOn.value
            XCTExpectFailure("終わりにいつも消す側へ戻す作りでは、消さない側のままにならないはず") {
                XCTAssertTrue(value)
            }
        }

        // MARK: - 10. 「全部」で流す

        /// 「全部」を選ぶと、読み口が返した写真を全部流す（偽物の写真は 5 枚）
        func testRunWithAllPhotosLimitJudgesEveryPhoto() async throws {
            let clock = ProbeClock()
            let runner = makeRunner(clock: clock, step: 0.1)
            let request = SkyScanLoadRequest(maxConcurrent: 1, photoLimit: SkyScanLoadRequest.allPhotos)
            let report = try await runner.run(request) { _ in }.get()

            XCTAssertEqual(report.targetCount, 5)
            XCTAssertEqual(report.last?.phase, .completed)
            XCTAssertEqual(report.last?.judged, 5)
            XCTAssertTrue(report.isValid)
        }

        /// 枚数の選び肢の名前：「全部」の印は「全部」、ほかは数のまま。選び肢の最後が「全部」
        @MainActor
        func testLimitTitleShowsAllForAllPhotosAndNumberOtherwise() {
            XCTAssertEqual(SkyScanLoadPresentation.limitTitle(SkyScanLoadRequest.allPhotos), "全部")
            XCTAssertEqual(SkyScanLoadPresentation.limitTitle(3000), "3000")
            XCTAssertEqual(SkyScanLoadProbeModel.limitChoices.last, SkyScanLoadRequest.allPhotos)
        }

        // MARK: - 見本

        /// 2 秒に一時停止を流し、7 秒に「ふつう」が来て、9 秒に回し終えた
        private static let pausedThenResumed: [SkyScanLoadMark] = [
            SkyScanLoadMark(time: 1, kind: .thermal(.high)),
            SkyScanLoadMark(time: 2, kind: .phase(.pausedThermal)),
            SkyScanLoadMark(time: 7, kind: .thermal(.normal)),
            SkyScanLoadMark(time: 8, kind: .phase(.running)),
            SkyScanLoadMark(time: 9, kind: .phase(.completed)),
        ]

        private func mark(_ time: TimeInterval, _ kind: SkyScanLoadMark.Kind) -> SkyScanLoadMark {
            SkyScanLoadMark(time: time, kind: kind)
        }

        private func sample(
            _ time: TimeInterval,
            thermal: ProcessInfo.ThermalState = .nominal,
            footprint: UInt64? = 100,
            level: Float? = 0.5,
            unplugged: Bool = true
        ) -> SkyScanLoadSample {
            SkyScanLoadSample(
                time: time, thermal: thermal, physFootprint: footprint,
                battery: SkyScanLoadBattery(level: level, isUnplugged: unplugged)
            )
        }

        private func makeReport(
            marks: [SkyScanLoadMark],
            elapsed: TimeInterval,
            judged: Int,
            samples: [SkyScanLoadSample] = [],
            phase: SkyScanPhase = .completed,
            isOptimized: Bool = true,
            wentToBackground: Bool = false
        ) -> SkyScanLoadReport {
            SkyScanLoadMath.makeReport(
                request: SkyScanLoadRequest(maxConcurrent: 1, photoLimit: judged),
                commitEvery: 100,
                isOptimized: isOptimized,
                targetCount: judged,
                last: SkyScanProgress(
                    kind: .initial, total: judged, judged: judged, sky: judged, hold: 0, nonSky: 0, pending: [:],
                    phase: phase
                ),
                elapsed: elapsed,
                marks: marks,
                samples: samples,
                startMemory: nil,
                endMemory: nil,
                wentToBackground: wentToBackground
            )
        }

        // MARK: - 壊した作り（陽性対照だけで使う）

        /// 2 段で温度を見る作り（fair も「ふつう」になる）
        private func brokenRefusalWithTwoLevels(thermal: ProcessInfo.ThermalState) -> SkyScanLoadRefusal? {
            SkyThermalLevel(thermal) == .normal ? nil : .notNominal(thermal)
        }

        /// 一時停止を引かない作り
        private func brokenPerPhotoIgnoringPause(elapsed: TimeInterval, judged: Int) -> Double {
            elapsed * 1000 / Double(judged)
        }

        /// 一時停止の始めを「高い」の知らせから数える作り
        private func brokenPausedSecondsFromHighNotice(_ marks: [SkyScanLoadMark], endTime: TimeInterval) -> TimeInterval {
            var highAt: TimeInterval?
            var total: TimeInterval = 0
            for mark in marks.sorted(by: { $0.time < $1.time }) {
                switch mark.kind {
                case .thermal(.high):
                    highAt = mark.time
                case .thermal(.normal):
                    if let start = highAt {
                        total += mark.time - start
                        highAt = nil
                    }
                case .phase, .memoryWarning:
                    break
                }
            }
            if let start = highAt {
                total += endTime - start
            }
            return total
        }

        /// 本物の記録の置き場を返す作り
        private func brokenFreshDirectoryReturningRealStore(in _: URL) -> URL {
            SkyAlbumRecordFiles.defaultDirectory
        }

        /// 終わりの山をそのまま出す作り
        private func brokenRunPeakAlwaysEnd(startLifetimePeak _: Int64?, endLifetimePeak: Int64?) -> Int64? {
            endLifetimePeak
        }

        /// 回の始めに消さない側にし、終わりにいつも消す側へ戻す作り（始めたときの値を控えない）
        @MainActor
        private func brokenIdleTimerRunAlwaysTurningOff(_ screen: ProbeIdleTimer) {
            screen.value = true
            screen.value = false
        }

        /// 始めの見本だけで電源を見る作り
        private func brokenBatteryDropFirstSampleOnly(_ samples: [SkyScanLoadSample]) -> Float? {
            guard let first = samples.first, let last = samples.last, first.battery.isUnplugged,
                  let start = first.battery.level, let end = last.battery.level
            else {
                return nil
            }
            return start - end
        }
    }

    // MARK: - 偽物

    /// 偽物の時計（判定が進める）
    private final class ProbeClock: @unchecked Sendable {
        private let lock = NSLock()
        private var value: TimeInterval = 1000

        func now() -> TimeInterval {
            lock.withLock { value }
        }

        func advance(_ seconds: TimeInterval) {
            lock.withLock { value += seconds }
        }
    }

    /// 画面を消さない値の偽物（書いた値を順に控える）
    @MainActor
    private final class ProbeIdleTimer {
        var value: Bool {
            didSet {
                writes.append(value)
            }
        }

        private(set) var writes: [Bool] = []

        init(value: Bool) {
            self.value = value
        }
    }

    /// 控えずに渡すだけの中継（陽性対照だけで使う）
    private struct BrokenNonLoggingRecorder: SkyDeviceConditionsProviding {
        let inner: any SkyDeviceConditionsProviding

        var thermal: SkyThermalLevel {
            inner.thermal
        }

        var isLowPowerMode: Bool {
            inner.isLowPowerMode
        }

        func events() -> AsyncStream<SkyDeviceConditionEvent> {
            inner.events()
        }
    }

    /// 呼ばれた回数を数える
    private final class ProbeCounter: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0

        var value: Int {
            lock.withLock { count }
        }

        func increment() {
            lock.withLock { count += 1 }
        }
    }

    /// 1 枚ごとに時計を step 秒進めて、空を返す偽の判定（本当には待たない）
    private struct ClockAdvancingClassifier: SkyPhotoClassifying {
        let clock: ProbeClock
        let step: TimeInterval

        var version: SkyClassifierVersion {
            SkyFixture.currentVersion
        }

        var inputLongSide: Int {
            768
        }

        func classify(_: SkyClassificationImage) async throws -> SkyClassification {
            clock.advance(step)
            return SkyClassification(verdict: .sky, isHighConfidence: false)
        }
    }
#endif
