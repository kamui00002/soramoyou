//
//  SkyClassifierPoCRunnerTests.swift
//  SoramoyouTests
//
//  空写真の自動アルバム（段階0・PoC）の評価の流れのテスト ⭐️
//  （Kiro sky-photo-auto-album タスク 2.1）
//
//  - 本物の PhotoKit・Vision・空の領域の部品・live() は一切呼ばない（偽物の reader・vision・部品で流す）。
//    許可の画面を出さない・端末の写真に触らない
//  - どのテストにも「わざと壊した作りで赤になる」陽性対照を同じファイルに置く。
//    壊した作りはこのファイルの private な型・関数にして、本体には入れない
//  - 名前に PositiveControl が付くテストが陽性対照（XCTExpectFailure で「失敗すること」を確かめる）
//  - 見本の識別子は繰り返しの形にする（ランダムに見える UUID は GitGuardian が止める）。
//    アルバムの名前の見本は目立つ固定の文字列（結果に漏れていないかの確かめに使う）
//

#if DEBUG
    import CoreGraphics
    import Foundation
    import ImageIO
    @testable import Soramoyou
    import XCTest

    final class SkyClassifierPoCRunnerTests: XCTestCase {
        // MARK: - 組み立て

        private func makeRunner(
            reader: PoCFakeReader, vision: PoCFakeVision, coverage: PoCFakeCoverage
        ) -> SkyLabPoCRunner {
            SkyLabPoCRunner(
                reader: reader, vision: vision, coverageExtractor: coverage,
                memory: { nil },
                device: { SkyLabPoCDeviceInfo(modelIdentifier: "TestModel1,1", systemVersion: "0.0.0") },
                now: { Date(timeIntervalSince1970: 1_700_000_000) }
            )
        }

        private func configuration(
            sizes: [SkyLabPoCImageSize] = [PoCFixture.size256], timeout: Double = 5
        ) -> SkyLabPoCConfiguration {
            var configuration = SkyLabPoCConfiguration.default
            configuration.albumTitles = PoCFixture.titles
            configuration.sizes = sizes
            configuration.imageTimeoutSeconds = timeout
            return configuration
        }

        private func run(
            reader: PoCFakeReader = PoCFakeReader(),
            vision: PoCFakeVision = PoCFakeVision(),
            coverage: PoCFakeCoverage = PoCFakeCoverage(),
            sizes: [SkyLabPoCImageSize] = [PoCFixture.size256],
            timeout: Double = 5,
            selection: SkyLabPoCSelection = SkyLabPoCSelection(visionRevisions: [1], measuresCoverage: true)
        ) async -> SkyLabPoCResult {
            await makeRunner(reader: reader, vision: vision, coverage: coverage)
                .run(configuration: configuration(sizes: sizes, timeout: timeout), selection: selection)
        }

        private func tempDirectory() -> URL {
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("SkyLabPoCRunnerTests-\(UUID().uuidString)", isDirectory: true)
            addTeardownBlock { try? FileManager.default.removeItem(at: url) }
            return url
        }

        private func json(_ result: SkyLabPoCResult) throws -> String {
            try String(decoding: SkyLabPoCResultWriter.encoder().encode(result), as: UTF8.self)
        }

        // MARK: - R1 部品の呼び出し回数

        /// 写真 4 枚 × 大きさ 2 つ。部品（Vision 1 つ＋方式B）はしきい値の数（19）に依らず 8 回ずつ
        func testExtractorCallCountIsPhotosTimesSizesTimesExtractors() async {
            let vision = PoCFakeVision()
            let coverage = PoCFakeCoverage()
            let reader = PoCFakeReader()
            let result = await run(
                reader: reader, vision: vision, coverage: coverage,
                sizes: [PoCFixture.size256, PoCFixture.size768Degraded]
            )
            XCTAssertEqual(result.status.kind, .completed)
            XCTAssertEqual(reader.imageCalls.count, 8)
            XCTAssertEqual(vision.classifyCalls, 8)
            XCTAssertEqual(coverage.calls, 8)
            XCTAssertEqual(SkyLabPoCConfiguration.default.thresholds.count, 19)
        }

        /// 陽性対照：しきい値ごとに部品を呼び直す作りでは、呼び出しが 8 回にならない
        func testExtractorCallCountPositiveControlCallingPerThresholdFails() async throws {
            let coverage = PoCFakeCoverage()
            let image = try pocMakeImage(width: 4, height: 4, degraded: false)
            for _ in 0 ..< 8 {
                for _ in SkyLabPoCConfiguration.default.thresholds {
                    _ = try? await coverage.signals(for: image)
                }
            }
            let calls = coverage.calls
            XCTExpectFailure("しきい値ごとに呼び直す作りでは 8 回にならないはず") {
                XCTAssertEqual(calls, 8)
            }
        }

        // MARK: - R2 許可が足りなければ止まる

        private func permissionLimitedReader() -> PoCFakeReader {
            PoCFakeReader(albumErrors: [PoCFixture.partialTitle: .permissionInsufficient(.limited)])
        }

        func testInsufficientPermissionStopsBeforeAnyImageOrExtractorCall() async {
            let reader = permissionLimitedReader()
            let vision = PoCFakeVision()
            let coverage = PoCFakeCoverage()
            let result = await run(reader: reader, vision: vision, coverage: coverage)
            XCTAssertEqual(result.status.kind, .permissionInsufficient)
            XCTAssertEqual(result.status.authorization, "limited")
            XCTAssertEqual(reader.imageCalls.count, 0)
            XCTAssertEqual(vision.classifyCalls, 0)
            XCTAssertEqual(coverage.calls, 0)
            XCTAssertTrue(result.sizeCounts.isEmpty)
            XCTAssertTrue(result.rows.isEmpty)
        }

        /// 陽性対照：許可不足を飛ばして続ける作りでは、画像の取得が 0 回にならない
        func testInsufficientPermissionPositiveControlContinuingAnywayFails() async {
            let reader = permissionLimitedReader()
            for title in PoCFixture.titles.values.sorted() {
                let ids = await (try? reader.photoIDs(inAlbumTitled: title)) ?? []
                for id in ids {
                    _ = try? await reader.classificationImage(for: id, longSide: 256, acceptsDegraded: false)
                }
            }
            let imageCalls = reader.imageCalls.count
            XCTExpectFailure("許可不足を飛ばして続ける作りでは画像の取得が 0 回にならないはず") {
                XCTAssertEqual(imageCalls, 0)
            }
        }

        // MARK: - R3 戻らない 1 枚で止まらない

        func testNeverReturningPhotoTimesOutAndOthersAreCounted() async {
            let hang = PoCHangBox()
            addTeardownBlock { hang.releaseAll() }
            let reader = PoCFakeReader(handler: PoCFakeReader.hanging(on: PoCFixture.id2, box: hang))
            let result = await run(reader: reader, timeout: 0.3)
            XCTAssertEqual(result.status.kind, .completed)
            let counts = result.sizeCounts.first
            XCTAssertEqual(counts?.attempted, 4)
            XCTAssertEqual(counts?.timedOut, 1)
            XCTAssertEqual(counts?.images, 3)
            XCTAssertEqual(counts?.readFailed, 0)
        }

        /// 陽性対照：時間切れの無い作りでは、戻らない 1 枚で流れ全体が止まる（2 秒待って「終わった」旗を見る）
        func testNeverReturningPhotoPositiveControlWithoutTimeoutHangsFails() async throws {
            let hang = PoCHangBox()
            addTeardownBlock { hang.releaseAll() }
            let reader = PoCFakeReader(handler: PoCFakeReader.hanging(on: PoCFixture.id2, box: hang))
            let flag = PoCFlag()
            // 構造化しない Task で走らせる（止まったままでもテストが止まらないように）
            Task {
                for id in PoCFixture.allIDs {
                    _ = try? await reader.classificationImage(for: id, longSide: 256, acceptsDegraded: false)
                }
                flag.set()
            }
            try await Task.sleep(nanoseconds: 2_000_000_000)
            let finished = flag.value
            XCTExpectFailure("時間切れの無い作りでは 2 秒たっても終わらないはず") {
                XCTAssertTrue(finished)
            }
        }

        // MARK: - R4 縮小版のままでよい回

        func testDegradedSizePassesFlagAndCountsActualLongSide() async {
            let reader = PoCFakeReader(handler: PoCFakeReader.degradedWhenAllowed(width: 6, height: 3))
            let result = await run(reader: reader, sizes: [PoCFixture.size768Degraded])
            XCTAssertEqual(reader.imageCalls.count, 4)
            XCTAssertTrue(reader.imageCalls.allSatisfy { $0.acceptsDegraded && $0.longSide == 768 })
            let counts = result.sizeCounts.first
            XCTAssertEqual(counts?.degradedImages, 4)
            XCTAssertEqual(counts?.actualLongSide?.count, 4)
            XCTAssertEqual(counts?.actualLongSide?.maximum, 6)
        }

        /// 陽性対照：常に false を渡す作りでは、reader に true が渡らない
        func testDegradedSizePositiveControlAlwaysFalseFails() async {
            let reader = PoCFakeReader(handler: PoCFakeReader.degradedWhenAllowed(width: 6, height: 3))
            for id in PoCFixture.allIDs {
                _ = try? await reader.classificationImage(for: id, longSide: 768, acceptsDegraded: false)
            }
            let passedTrue = reader.imageCalls.filter(\.acceptsDegraded).count
            XCTExpectFailure("常に false を渡す作りでは true が 4 回渡らないはず") {
                XCTAssertEqual(passedTrue, 4)
            }
        }

        // MARK: - R5 iCloud だけ・取れない写真は分母に入れない

        private func cloudAndUnavailableReader() -> PoCFakeReader {
            PoCFakeReader(handler: PoCFakeReader.outcomes([PoCFixture.id2: .inCloudOnly, PoCFixture.id3: .unavailable]))
        }

        func testInCloudAndUnavailablePhotosAreCountedSeparatelyAndNotComparable() async {
            let vision = PoCFakeVision()
            let result = await run(reader: cloudAndUnavailableReader(), vision: vision)
            let counts = result.sizeCounts.first
            XCTAssertEqual(counts?.attempted, 4)
            XCTAssertEqual(counts?.images, 2)
            XCTAssertEqual(counts?.inCloudOnly, 1)
            XCTAssertEqual(counts?.unavailable, 1)
            XCTAssertEqual(counts?.comparable, 2)
            XCTAssertEqual(vision.classifyCalls, 2)
        }

        /// 陽性対照：iCloud だけの写真を「空でない」の信号として入れる作りでは、分母が 2 にならない
        func testInCloudPositiveControlTreatingThemAsNotSkyFails() {
            let size = PoCFixture.size256
            let real = (0 ..< 2).map { _ in
                SkyLabPoCSample(truth: .skyMain, size: size, visionLabels: [1: ["blue_sky": 0.8]], skyCoverage: 0.8)
            }
            // 壊した作り：画像の無い 2 枚も、空でない信号（空のラベル・面積 0）として入れる
            let fake = (0 ..< 2).map { _ in
                SkyLabPoCSample(truth: .noSky, size: size, visionLabels: [1: [:]], skyCoverage: 0)
            }
            let plan = SkyLabPoCEvaluationPlan(
                measuredVisionRevisions: [1], visionRevisionsWithSkyLabels: [1], combinedRevisions: [],
                measuresCoverage: true, skyMatcher: .poCDefault, exclusionMatcher: SkyLabPoCConfiguration.defaultExclusionMatcher,
                thresholds: [0.5], exclusionThresholds: [0.5]
            )
            let brokenComparable = SkyLabPoCEvaluator.comparableSamples(real + fake, size: size, plan: plan).count
            XCTExpectFailure("画像の無い写真を信号に入れる作りでは分母が 2 にならないはず") {
                XCTAssertEqual(brokenComparable, 2)
            }
        }

        // MARK: - R6 識別子とアルバムの名前が結果に漏れない

        /// JSONEncoder は「/」を「\/」と書くことがある（.withoutEscapingSlashes を付けていないとき）。
        /// 識別子の見本は「/」を含むので、そのまま探すと漏れていても当たらない（空振りの緑になる）。
        /// エンコーダの書き方に頼らないよう、「\/」を「/」に戻してから探す
        private func unescapingSlashes(_ text: String) -> String {
            text.replacingOccurrences(of: "\\/", with: "/")
        }

        private func assertNoLeak(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
            let plain = unescapingSlashes(text)
            for secret in PoCFixture.allIDs.map(\.rawValue) + Array(PoCFixture.titles.values) {
                XCTAssertFalse(plain.contains(secret), "漏れた", file: file, line: line)
            }
        }

        /// 壊した作り（陽性対照用）：notes に文字を足しただけの結果（ほかは元のまま）
        private func withExtraNotes(_ result: SkyLabPoCResult, _ extra: [String]) -> SkyLabPoCResult {
            SkyLabPoCResult(
                formatVersion: result.formatVersion, startedAt: result.startedAt, finishedAt: result.finishedAt,
                device: result.device, status: result.status, selection: result.selection, catalogs: result.catalogs,
                sizeCounts: result.sizeCounts, rows: result.rows, holdRows: result.holdRows,
                lineRows: result.lineRows, objectTables: result.objectTables,
                timings: result.timings, memory: result.memory,
                notes: result.notes + extra
            )
        }

        func testResultJSONDoesNotContainIdentifiersOrAlbumTitles() async throws {
            let result = await run()
            let text = try json(result)
            XCTAssertTrue(text.contains("\"formatVersion\""), "JSON が空でないこと")
            XCTAssertTrue(text.contains("\"rows\""))
            assertNoLeak(text)
        }

        /// 陽性対照：識別子の rawValue を結果に入れる作り・アルバムの名前を入れる作りでは、それぞれ漏れの確かめが失敗する。
        /// 識別子とアルバムの名前は別々の結果に入れる（一緒に入れると、アルバムの名前だけで赤になり、
        /// 識別子の検出が効いているかが分からないため）
        func testResultJSONPositiveControlLeakingIdentifierFails() async throws {
            let result = await run()
            let leakingID = try json(withExtraNotes(result, [PoCFixture.id1.rawValue]))
            let leakingTitle = try json(withExtraNotes(result, [PoCFixture.mainTitle]))
            XCTAssertTrue(unescapingSlashes(leakingID).contains(PoCFixture.id1.rawValue), "壊した作りの JSON には識別子が有る")
            XCTAssertTrue(leakingTitle.contains(PoCFixture.mainTitle), "壊した作りの JSON にはアルバムの名前が有る")
            XCTExpectFailure("識別子を入れる作りでは漏れの確かめが失敗するはず") {
                assertNoLeak(leakingID)
            }
            XCTExpectFailure("アルバムの名前を入れる作りでは漏れの確かめが失敗するはず") {
                assertNoLeak(leakingTitle)
            }
        }

        // MARK: - R7 1 回の分類で両方の語の信頼度が入る

        private func rowCounts(
            _ result: SkyLabPoCResult, kind: SkyLabPoCMethodKey.Kind, threshold: Double, exclusion: Double? = nil
        ) -> (sky: Int, notSky: Int)? {
            guard let row = result.rows.first(where: {
                $0.method.kind == kind && abs($0.threshold - threshold) < 1e-9
                    && ($0.exclusionThreshold == nil ? exclusion == nil : abs(($0.exclusionThreshold ?? 0) - (exclusion ?? -1)) < 1e-9)
            }) else { return nil }
            return (row.counts.reduce(0) { $0 + $1.predictedSky }, row.counts.reduce(0) { $0 + $1.predictedNotSky })
        }

        func testOneClassificationCarriesBothSkyAndIndoorConfidences() async throws {
            let vision = PoCFakeVision(
                identifiers: ["blue_sky", "indoor", "dog"],
                scores: [SkyLabLabelScore(identifier: "blue_sky", confidence: 0.8), SkyLabLabelScore(identifier: "indoor", confidence: 0.9)]
            )
            let result = await run(vision: vision, coverage: PoCFakeCoverage(coverage: 0.9))
            // 写真 4 枚 × 大きさ 1 つ × revision 1 つ ＝ 4 回だけ
            XCTAssertEqual(vision.classifyCalls, 4)
            // 方式A（空の点数 0.8）はしきい値 0.75 で 4 枚とも空
            let methodA = try XCTUnwrap(rowCounts(result, kind: .visionLabels, threshold: 0.75))
            XCTAssertEqual(methodA.sky, 4)
            // 同じ分類の屋内の信頼度 0.9 が効いて、組み合わせ（e=0.5）は面積 0.9 でも 4 枚とも空でない
            let combined = try XCTUnwrap(rowCounts(result, kind: .combined, threshold: 0.5, exclusion: 0.5))
            XCTAssertEqual(combined.sky, 0)
            XCTAssertEqual(combined.notSky, 4)
        }

        /// 陽性対照：部品を 2 つ作って 2 回分類する作りでは、分類が 1 回にならない
        func testOneClassificationPositiveControlTwoExtractorsClassifyTwiceFails() throws {
            let vision = PoCFakeVision()
            let image = try pocMakeImage(width: 4, height: 4, degraded: false)
            let skySetup = try VisionLabelSignalExtractor.prepare(
                revision: 1, inputLongSide: 256, matcher: .poCDefault, vision: vision
            )
            let exclusionSetup = try VisionLabelSignalExtractor.prepare(
                revision: 1, inputLongSide: 256, matcher: SkyLabPoCConfiguration.defaultExclusionMatcher, vision: vision
            )
            let expectation = XCTestExpectation(description: "2 つの部品で分類")
            Task {
                for setup in [skySetup, exclusionSetup] {
                    if case let .ready(extractor) = setup { _ = try? await extractor.signals(for: image) }
                }
                expectation.fulfill()
            }
            wait(for: [expectation], timeout: 5)
            let calls = vision.classifyCalls
            XCTExpectFailure("部品を 2 つ作る作りでは分類が 2 回になり、1 回の確かめが失敗するはず") {
                XCTAssertEqual(calls, 1)
            }
        }

        // MARK: - R8 空・雲のラベルが無く屋内だけの revision

        private func indoorOnlyVision() -> PoCFakeVision {
            PoCFakeVision(
                identifiers: ["indoor", "document", "dog"],
                scores: [SkyLabLabelScore(identifier: "indoor", confidence: 0.9)]
            )
        }

        func testRevisionWithOnlyIndoorLabelsIsNoSkyCloudLabelsAndHasNoMethodARows() async {
            let result = await run(vision: indoorOnlyVision())
            let catalog = result.catalogs.first
            XCTAssertEqual(catalog?.status, .noSkyCloudLabels)
            XCTAssertEqual(catalog?.skyIdentifiers, [])
            XCTAssertEqual(catalog?.exclusionIdentifiers, ["indoor", "document"])
            XCTAssertEqual(result.rows.filter { $0.method.kind == .visionLabels }.count, 0)
            XCTAssertEqual(result.rows.filter { $0.method.kind == .combined }.count, 0)
            XCTAssertGreaterThan(result.rows.filter { $0.method.kind == .skyCoverage }.count, 0)
        }

        /// 陽性対照：合わせた語の hasSkyCloudLabels で判断する作りでは、屋内だけでも ready になる
        func testNoSkyLabelsPositiveControlJudgingByCombinedMatcherFails() throws {
            let combined = VisionSkyLabelMatcher(
                exactTokens: VisionSkyLabelMatcher.poCDefault.exactTokens
                    .union(SkyLabPoCConfiguration.defaultExclusionMatcher.exactTokens)
            )
            let setup = try VisionLabelSignalExtractor.prepare(
                revision: 1, inputLongSide: 256, matcher: combined, vision: indoorOnlyVision()
            )
            var brokenStatus = SkyLabPoCCatalogRecord.Status.noSkyCloudLabels
            if case let .ready(extractor) = setup {
                brokenStatus = extractor.catalog.hasSkyCloudLabels ? .ready : .noSkyCloudLabels
            }
            XCTExpectFailure("合わせた語で判断する作りでは noSkyCloudLabels にならないはず") {
                XCTAssertEqual(brokenStatus, .noSkyCloudLabels)
            }
        }

        // MARK: - R9 メモリ

        func testMemorySnapshotWithFullCountHasPhysFootprint() throws {
            let snapshot = try XCTUnwrap(SkyLabPoCMemory.snapshot(requestedCount: SkyLabPoCMemory.fullCount))
            XCTAssertGreaterThan(snapshot.physFootprint, 0)
        }

        /// 陽性対照：count を 0 にした作りでは nil になる（＝正しい作りの確かめが赤になる）
        func testMemorySnapshotPositiveControlZeroCountReturnsNilFails() {
            let broken = SkyLabPoCMemory.snapshot(requestedCount: 0)
            XCTExpectFailure("count が 0 の作りでは nil になり、値の確かめが失敗するはず") {
                XCTAssertNotNil(broken)
            }
        }

        // MARK: - R10 結果のファイル

        func testResultWriterRoundTripsThroughFile() async throws {
            let result = await run()
            let directory = tempDirectory()
            let url = try SkyLabPoCResultWriter.write(result, to: directory)
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
            let decoded = try SkyLabPoCResultWriter.decoder().decode(SkyLabPoCResult.self, from: Data(contentsOf: url))
            XCTAssertEqual(decoded, result)
        }

        /// 陽性対照：日付の形を合わせない作り（書きは iso8601・読みは既定）では、元に戻らない
        func testResultWriterPositiveControlMismatchedDateStrategyFails() async throws {
            let result = await run()
            let directory = tempDirectory()
            let url = try SkyLabPoCResultWriter.write(result, to: directory)
            let decoded = try? JSONDecoder().decode(SkyLabPoCResult.self, from: Data(contentsOf: url))
            XCTExpectFailure("日付の形が合わない作りでは元の結果に戻らないはず") {
                XCTAssertEqual(decoded, result)
            }
        }

        // MARK: - R11 保留の行（タスク 5.3）

        /// 壊した作り（陽性対照用）：保留の行だけを差し替えた結果（ほかは元のまま）
        private func withHoldRows(_ result: SkyLabPoCResult, _ holdRows: [SkyLabPoCHoldRow]) -> SkyLabPoCResult {
            SkyLabPoCResult(
                formatVersion: result.formatVersion, startedAt: result.startedAt, finishedAt: result.finishedAt,
                device: result.device, status: result.status, selection: result.selection, catalogs: result.catalogs,
                sizeCounts: result.sizeCounts, rows: result.rows, holdRows: holdRows,
                lineRows: result.lineRows, objectTables: result.objectTables,
                timings: result.timings, memory: result.memory, notes: result.notes
            )
        }

        /// 既定の設定（門 6 の線）で、面積 0.01・空のラベル 0.8・屋内 0.1 の 4 枚を流した結果。
        /// 門番（0.3）で外れず、面積（0.50・2026-12-17 の見直し）で空にならないので、保留のしきい値 0.8 までは 4 枚とも保留、0.85 からは残り
        private func assertHoldRowsWithGate6Lines(
            _ result: SkyLabPoCResult, file: StaticString = #filePath, line: UInt = #line
        ) {
            XCTAssertEqual(result.holdRows.count, 19, file: file, line: line)
            XCTAssertTrue(
                result.holdRows.allSatisfy {
                    $0.visionRevision == 1 && $0.size == PoCFixture.size256 && $0.exclusionThreshold == 0.3
                        && $0.coverageThreshold == 0.50 && $0.comparableCount == 4
                },
                file: file, line: line
            )
            let at080 = result.holdRows.first { abs($0.holdThreshold - 0.8) < 1e-9 }
            XCTAssertEqual(at080?.counts.map(\.held), [2, 1, 1], file: file, line: line)
            let at085 = result.holdRows.first { abs($0.holdThreshold - 0.85) < 1e-9 }
            XCTAssertEqual(at085?.counts.map(\.rest), [2, 1, 1], file: file, line: line)
        }

        func testResultCarriesHoldRowsWithGate6Lines() async throws {
            let result = await run(coverage: PoCFakeCoverage(coverage: 0.01))
            assertHoldRowsWithGate6Lines(result)
            // 2 → 3：2 本の線の行を足した（2026-12-16 に利用者が承認）
            // 3 → 4：物も見る表を足した（2026-12-17 に利用者が承認）
            XCTAssertEqual(result.formatVersion, 4)
            XCTAssertTrue(try json(result).contains("\"holdRows\""))
        }

        /// 陽性対照：保留の行を結果に入れない作りでは、確かめが失敗する
        func testHoldRowsPositiveControlResultWithoutHoldRowsFails() async {
            let result = await run(coverage: PoCFakeCoverage(coverage: 0.01))
            let broken = withHoldRows(result, [])
            XCTExpectFailure("保留の行を入れない作りでは 19 行にならないはず") {
                assertHoldRowsWithGate6Lines(broken)
            }
        }

        // MARK: - R12 2 本の線の行（タスク 17.7 の後の測り直し）

        /// 壊した作り（陽性対照用）：2 本の線の行だけを差し替えた結果（ほかは元のまま）
        private func withLineRows(_ result: SkyLabPoCResult, _ lineRows: [SkyLabPoCLineRow]) -> SkyLabPoCResult {
            SkyLabPoCResult(
                formatVersion: result.formatVersion, startedAt: result.startedAt, finishedAt: result.finishedAt,
                device: result.device, status: result.status, selection: result.selection, catalogs: result.catalogs,
                sizeCounts: result.sizeCounts, rows: result.rows, holdRows: result.holdRows,
                lineRows: lineRows, objectTables: result.objectTables,
                timings: result.timings, memory: result.memory, notes: result.notes
            )
        }

        /// 既定の設定で、面積 0.5・空のラベル 0.8・屋内 0.1 の 4 枚を流した結果。
        /// 面積の線 0.50・ラベルの線 0.80 までは 4 枚とも空、どちらかを 1 段上げると 4 枚とも保留
        private func assertLineRowsWithCurrentLines(
            _ result: SkyLabPoCResult, file: StaticString = #filePath, line: UInt = #line
        ) {
            XCTAssertEqual(result.lineRows.count, 342, file: file, line: line)
            XCTAssertTrue(
                result.lineRows.allSatisfy {
                    $0.visionRevision == 1 && $0.size == PoCFixture.size256 && $0.exclusionThreshold == 0.3
                        && $0.holdThreshold == 0.10 && $0.comparableCount == 4
                },
                file: file, line: line
            )
            func row(_ coverage: Double, _ label: Double) -> SkyLabPoCLineRow? {
                result.lineRows.first {
                    abs($0.coverageThreshold - coverage) < 1e-9 && abs($0.skyLabelThreshold - label) < 1e-9
                }
            }
            XCTAssertEqual(row(0.5, 0.8)?.counts.map(\.sky), [2, 1, 1], file: file, line: line)
            XCTAssertEqual(row(0.55, 0.8)?.counts.map(\.held), [2, 1, 1], file: file, line: line)
            XCTAssertEqual(row(0.5, 0.85)?.counts.map(\.held), [2, 1, 1], file: file, line: line)
        }

        func testResultCarriesLineRows() async throws {
            let result = await run(coverage: PoCFakeCoverage(coverage: 0.5))
            assertLineRowsWithCurrentLines(result)
            XCTAssertTrue(try json(result).contains("\"lineRows\""))
        }

        /// 陽性対照：2 本の線の行を結果に入れない作りでは、確かめが失敗する
        func testLineRowsPositiveControlResultWithoutLineRowsFails() async {
            let result = await run(coverage: PoCFakeCoverage(coverage: 0.5))
            let broken = withLineRows(result, [])
            XCTExpectFailure("2 本の線の行を入れない作りでは 342 行にならないはず") {
                assertLineRowsWithCurrentLines(broken)
            }
        }

        // MARK: - R13 物も見る表（2 本の線で分かれなかった後の測り直し）

        /// 空 0.8・屋内 0.1・人 0.9 を返す Vision。listsPeople が false なら、ラベルの一覧に人が無い
        /// （部品は一覧から選んだラベルだけを返すので、人の信頼度は落ちる）
        private func peopleVision(listsPeople: Bool = true) -> PoCFakeVision {
            PoCFakeVision(
                identifiers: listsPeople ? ["blue_sky", "indoor", "people", "dog"] : ["blue_sky", "indoor", "dog"],
                scores: [
                    SkyLabLabelScore(identifier: "blue_sky", confidence: 0.8),
                    SkyLabLabelScore(identifier: "indoor", confidence: 0.1),
                    SkyLabLabelScore(identifier: "people", confidence: 0.9),
                ]
            )
        }

        /// 壊した作り（陽性対照用）：物も見る表だけを差し替えた結果（ほかは元のまま）
        private func withObjectTables(_ result: SkyLabPoCResult, _ tables: [SkyLabPoCObjectTable]) -> SkyLabPoCResult {
            SkyLabPoCResult(
                formatVersion: result.formatVersion, startedAt: result.startedAt, finishedAt: result.finishedAt,
                device: result.device, status: result.status, selection: result.selection, catalogs: result.catalogs,
                sizeCounts: result.sizeCounts, rows: result.rows, holdRows: result.holdRows,
                lineRows: result.lineRows, objectTables: tables,
                timings: result.timings, memory: result.memory, notes: result.notes
            )
        }

        /// 既定の設定で、面積 0.5・空のラベル 0.8・屋内 0.1・人 0.9 の 4 枚を流した結果。
        /// 人の組では、物の線 0.9 まで、上限が 0.5 より大きい列で 4 枚とも保留。上限 0.5 以下では空のまま（広い側）。
        /// 乗り物の組では、物の線 0.1 から 4 枚とも空のまま
        private func assertObjectTable(
            _ result: SkyLabPoCResult, file: StaticString = #filePath, line: UInt = #line
        ) {
            XCTAssertEqual(result.objectTables.count, 1, file: file, line: line)
            let table = result.objectTables.first
            XCTAssertEqual(table?.visionRevision, 1, file: file, line: line)
            XCTAssertEqual(table?.size, PoCFixture.size256, file: file, line: line)
            XCTAssertEqual(table?.exclusionThreshold, 0.3, file: file, line: line)
            XCTAssertEqual(table?.holdThreshold, 0.10, file: file, line: line)
            XCTAssertEqual(table?.coverageThreshold, 0.50, file: file, line: line)
            XCTAssertEqual(table?.comparableCount, 4, file: file, line: line)
            XCTAssertEqual(table?.alsoInMainCount, 0, file: file, line: line)
            XCTAssertEqual(table?.shippedCounts.map(\.sky), [2, 1, 1], file: file, line: line)
            XCTAssertEqual(table?.rows.count, 480, file: file, line: line)

            func row(_ group: SkyLabPoCObjectGroup, _ object: Double, _ limit: Double?) -> SkyLabPoCObjectRow? {
                table?.rows.first { $0.group == group && $0.objectThreshold == object && $0.coverageLimit == limit }
            }
            XCTAssertEqual(row(.people, 0.9, 0.6)?.counts.map(\.held), [2, 1, 1], file: file, line: line)
            XCTAssertEqual(row(.people, 0.9, 0.5)?.counts.map(\.sky), [2, 1, 1], file: file, line: line)
            XCTAssertEqual(row(.together, 0.9, nil)?.counts.map(\.held), [2, 1, 1], file: file, line: line)
            XCTAssertEqual(row(.vehicle, 0.1, nil)?.counts.map(\.sky), [2, 1, 1], file: file, line: line)
        }

        /// 物のラベルが、Vision の部品から表まで届く。分類は 1 枚につき 1 回・ラベルの一覧を取るのは revision ごとに 1 回のまま
        func testResultCarriesObjectTableFromOneClassification() async throws {
            let vision = peopleVision()
            let result = await run(vision: vision, coverage: PoCFakeCoverage(coverage: 0.5))
            assertObjectTable(result)
            XCTAssertEqual(vision.classifyCalls, 4)
            XCTAssertEqual(vision.identifierCalls, 1)
            XCTAssertTrue(try json(result).contains("\"objectTables\""))
        }

        /// 陽性対照：部品が物のラベルを返さない（一覧に入っていない）と、人の組が何も動かず、表の確かめが失敗する
        func testObjectTablePositiveControlLabelsDroppedByExtractorFails() async {
            let result = await run(vision: peopleVision(listsPeople: false), coverage: PoCFakeCoverage(coverage: 0.5))
            XCTExpectFailure("物のラベルが部品で落ちる作りでは、人の組の数が動かないはず") {
                assertObjectTable(result)
            }
        }

        /// 陽性対照：物も見る表を結果に入れない作りでは、確かめが失敗する
        func testObjectTablePositiveControlResultWithoutTableFails() async {
            let result = await run(vision: peopleVision(), coverage: PoCFakeCoverage(coverage: 0.5))
            let broken = withObjectTables(result, [])
            XCTExpectFailure("表を入れない作りでは、確かめが失敗するはず") {
                assertObjectTable(broken)
            }
        }

        /// 陽性対照：語ごとに部品を用意し直す作りでは、ラベルの一覧を 2 回取ることになる
        func testIdentifierCallsPositiveControlPreparingTwiceFails() throws {
            let vision = peopleVision()
            for matcher in [VisionSkyLabelMatcher.poCDefault, SkyLabPoCConfiguration.defaultExclusionMatcher] {
                _ = try VisionLabelSignalExtractor.prepare(
                    revision: 1, inputLongSide: 256, matcher: matcher, vision: vision
                )
            }
            let calls = vision.identifierCalls
            XCTExpectFailure("2 回用意する作りでは、一覧を取る回数が 1 にならないはず") {
                XCTAssertEqual(calls, 1)
            }
        }

        /// 「空が主体」に id1・id2、「空は一部」に id2・id3（id2 は両方）、「空でない」に id4
        private func overlappingReader() -> PoCFakeReader {
            PoCFakeReader(albums: [
                PoCFixture.mainTitle: [PoCFixture.id1, PoCFixture.id2],
                PoCFixture.partialTitle: [PoCFixture.id2, PoCFixture.id3],
                PoCFixture.noneTitle: [PoCFixture.id4],
            ])
        }

        /// 両方にいる 1 枚は、主体にだけ数える
        private func assertOverlapCountedOnce(
            _ table: SkyLabPoCObjectTable?, file: StaticString = #filePath, line: UInt = #line
        ) {
            XCTAssertEqual(table?.comparableCount, 5, file: file, line: line)
            XCTAssertEqual(table?.alsoInMainCount, 1, file: file, line: line)
            XCTAssertEqual(table?.shippedCounts.map(\.sky), [2, 1, 1], file: file, line: line)
        }

        func testPhotoInMainAndPartialIsCountedOnlyAsMain() async throws {
            let result = await run(
                reader: overlappingReader(), vision: peopleVision(), coverage: PoCFakeCoverage(coverage: 0.5)
            )
            assertOverlapCountedOnce(result.objectTables.first)
            // 前からの 2 本の線の表は、今までどおり両方に数える（前の測定と比べられるように）
            let lineRow = result.lineRows.first { $0.coverageThreshold == 0.05 && $0.skyLabelThreshold == 0.10 }
            XCTAssertEqual(lineRow?.counts.map(\.sky), [2, 2, 1])
            // 両方にいるかを見分けるのに使った識別子は、結果に残らない
            try assertNoLeak(json(result))
        }

        /// 陽性対照：両方にいる印を付けない作りでは、一部にも数えて失敗する
        func testPhotoInMainAndPartialPositiveControlUnmarkedFails() {
            let samples = [SkyLabTruth.skyMain, .skyMain, .skyPartial, .skyPartial, .noSky].map { truth in
                SkyLabPoCSample(
                    truth: truth, size: PoCFixture.size256, visionLabels: [1: ["blue_sky": 0.8]], skyCoverage: 0.5
                )
            }
            let plan = SkyLabPoCEvaluationPlan(
                measuredVisionRevisions: [1], visionRevisionsWithSkyLabels: [1], combinedRevisions: [1],
                measuresCoverage: true, skyMatcher: .poCDefault, exclusionMatcher: SkyLabPoCConfiguration.defaultExclusionMatcher,
                thresholds: [0.5], exclusionThresholds: [0.5]
            )
            let broken = SkyLabPoCEvaluator.objectTables(
                samples: samples, plan: plan, objectPlan: SkyLabPoCEvaluator.defaultObjectPlan
            ).first
            XCTExpectFailure("印を付けない作りでは、両方にいる写真を一部にも数えるはず") {
                assertOverlapCountedOnce(broken)
            }
        }

        // MARK: - 統計（median）

        func testStatsMedianOfEvenCountIsAverageOfMiddleTwo() throws {
            let stats = try XCTUnwrap(SkyLabPoCStats.make(from: [4, 1, 3, 2]))
            XCTAssertEqual(stats.count, 4)
            XCTAssertEqual(stats.minimum, 1)
            XCTAssertEqual(stats.maximum, 4)
            XCTAssertEqual(stats.median, 2.5)
            XCTAssertEqual(stats.mean, 2.5)
            XCTAssertNil(SkyLabPoCStats.make(from: []))
        }

        /// 陽性対照：真ん中の 1 つ（count / 2 番目）を取る作りでは、偶数個の median が合わない
        func testStatsPositiveControlUpperMiddleMedianFails() {
            let sorted = [1.0, 2.0, 3.0, 4.0]
            let broken = sorted[sorted.count / 2]
            XCTExpectFailure("偶数個で count / 2 番目を取る作りでは 2.5 にならないはず") {
                XCTAssertEqual(broken, 2.5)
            }
        }
    }

    // MARK: - 見本

    private enum PoCFixture {
        static let mainTitle = "LEAKMARK-ALBUM-MAIN"
        static let partialTitle = "LEAKMARK-ALBUM-PARTIAL"
        static let noneTitle = "LEAKMARK-ALBUM-NONE"
        static let titles: [SkyLabTruth: String] = [.skyMain: mainTitle, .skyPartial: partialTitle, .noSky: noneTitle]

        static let id1 = SkyPhotoID(rawValue: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa/L0/001")
        static let id2 = SkyPhotoID(rawValue: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa/L0/002")
        static let id3 = SkyPhotoID(rawValue: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa/L0/003")
        static let id4 = SkyPhotoID(rawValue: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa/L0/004")
        static let allIDs = [id1, id2, id3, id4]
        /// 主体 2 枚・一部 1 枚・空でない 1 枚
        static let albums: [String: [SkyPhotoID]] = [mainTitle: [id1, id2], partialTitle: [id3], noneTitle: [id4]]

        static let size256 = SkyLabPoCImageSize(longSide: 256, acceptsDegraded: false)
        static let size768Degraded = SkyLabPoCImageSize(longSide: 768, acceptsDegraded: true)
    }

    /// 小さな CGImage を作る（偽物の画像）
    private func pocMakeImage(width: Int, height: Int, degraded: Bool) throws -> SkyClassificationImage {
        let space = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { throw PoCFakeError.imageCreationFailed }
        context.setFillColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let cgImage = context.makeImage() else { throw PoCFakeError.imageCreationFailed }
        return SkyClassificationImage(cgImage: cgImage, orientation: .up, isDegraded: degraded)
    }

    private enum PoCFakeError: Error {
        case imageCreationFailed
    }

    // MARK: - 偽物

    /// 偽物の reader。呼ばれた回数と引数を記録する
    private final class PoCFakeReader: SkyLabPhotoReading, @unchecked Sendable {
        typealias ImageHandler = @Sendable (SkyPhotoID, Int, Bool) async throws -> SkyLabImageOutcome

        struct ImageCall {
            let longSide: Int
            let acceptsDegraded: Bool
        }

        private let lock = NSLock()
        private let albums: [String: [SkyPhotoID]]
        private let albumErrors: [String: SkyLabReadError]
        private let handler: ImageHandler
        private var recordedImageCalls: [ImageCall] = []

        init(
            albums: [String: [SkyPhotoID]] = PoCFixture.albums,
            albumErrors: [String: SkyLabReadError] = [:],
            handler: @escaping ImageHandler = PoCFakeReader.plainImages()
        ) {
            self.albums = albums
            self.albumErrors = albumErrors
            self.handler = handler
        }

        var imageCalls: [ImageCall] { lock.withLock { recordedImageCalls } }

        func photoIDs(inAlbumTitled title: String) async throws -> [SkyPhotoID] {
            if let error = albumErrors[title] { throw error }
            guard let ids = albums[title] else { throw SkyLabReadError.albumNotFound }
            return ids
        }

        func classificationImage(for id: SkyPhotoID, longSide: Int, acceptsDegraded: Bool) async throws -> SkyLabImageOutcome {
            lock.withLock { recordedImageCalls.append(ImageCall(longSide: longSide, acceptsDegraded: acceptsDegraded)) }
            return try await handler(id, longSide, acceptsDegraded)
        }

        // MARK: 画像の返し方

        /// 4x4 の画像をそのまま返す
        static func plainImages() -> ImageHandler {
            { _, _, _ in try .image(pocMakeImage(width: 4, height: 4, degraded: false)) }
        }

        /// 縮小版を許す呼び方なら、小さな縮小版の画像（isDegraded=true）を返す
        static func degradedWhenAllowed(width: Int, height: Int) -> ImageHandler {
            { _, _, allowsDegraded in
                try allowsDegraded
                    ? .image(pocMakeImage(width: width, height: height, degraded: true))
                    : .image(pocMakeImage(width: 4, height: 4, degraded: false))
            }
        }

        /// 識別子ごとに決めた結果を返す（指定の無い写真は 4x4 の画像）
        static func outcomes(_ table: [SkyPhotoID: SkyLabImageOutcome]) -> ImageHandler {
            { id, _, _ in
                if let outcome = table[id] { return outcome }
                return try .image(pocMakeImage(width: 4, height: 4, degraded: false))
            }
        }

        /// 指定の写真だけ、継続を持ったまま resume しない（戻らない）
        static func hanging(on hangingID: SkyPhotoID, box: PoCHangBox) -> ImageHandler {
            { id, _, _ in
                if id == hangingID { return await box.wait() }
                return try .image(pocMakeImage(width: 4, height: 4, degraded: false))
            }
        }
    }

    /// 戻らない仕事の継続を持ち続ける箱。テストの終わりに全部 resume して、継続の取りこぼし警告を出さない
    private final class PoCHangBox: @unchecked Sendable {
        private let lock = NSLock()
        private var continuations: [CheckedContinuation<SkyLabImageOutcome, Never>] = []

        func wait() async -> SkyLabImageOutcome {
            await withCheckedContinuation { continuation in
                lock.withLock { continuations.append(continuation) }
            }
        }

        func releaseAll() {
            let pending = lock.withLock { () -> [CheckedContinuation<SkyLabImageOutcome, Never>] in
                let copy = continuations
                continuations = []
                return copy
            }
            for continuation in pending {
                continuation.resume(returning: .unavailable)
            }
        }
    }

    /// 「終わった」旗
    private final class PoCFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false

        func set() { lock.withLock { done = true } }
        var value: Bool { lock.withLock { done } }
    }

    /// 偽物の Vision。classify の回数を数える
    private final class PoCFakeVision: SkyLabVisionClassifying, @unchecked Sendable {
        private let lock = NSLock()
        private let supported: IndexSet
        private let identifiers: [String]
        private let scores: [SkyLabLabelScore]
        private var classifyCount = 0
        private var identifierCount = 0

        init(
            supported: IndexSet = IndexSet([1]),
            identifiers: [String] = ["blue_sky", "indoor", "dog"],
            scores: [SkyLabLabelScore] = [
                SkyLabLabelScore(identifier: "blue_sky", confidence: 0.8),
                SkyLabLabelScore(identifier: "indoor", confidence: 0.1),
            ]
        ) {
            self.supported = supported
            self.identifiers = identifiers
            self.scores = scores
        }

        var classifyCalls: Int { lock.withLock { classifyCount } }
        /// ラベルの一覧を取った回数
        var identifierCalls: Int { lock.withLock { identifierCount } }

        func supportedRevisions() -> IndexSet { supported }

        func supportedIdentifiers(revision _: Int) throws -> [String] {
            lock.withLock { identifierCount += 1 }
            return identifiers
        }

        func classify(_: SkyClassificationImage, revision _: Int) throws -> [SkyLabLabelScore] {
            lock.withLock { classifyCount += 1 }
            return scores
        }
    }

    /// 偽物の方式B の部品。呼ばれた回数を数え、決めた面積を返す
    private final class PoCFakeCoverage: SkySignalExtracting, @unchecked Sendable {
        let inputLongSide = 384
        private let lock = NSLock()
        private let coverage: Double
        private var callCount = 0

        init(coverage: Double = 0.7) {
            self.coverage = coverage
        }

        var calls: Int { lock.withLock { callCount } }

        func signals(for _: SkyClassificationImage) async throws -> SkySignals {
            lock.withLock { callCount += 1 }
            return SkySignals(labelConfidences: [:], skyCoverage: coverage, maskConfidence: 1)
        }
    }
#endif
