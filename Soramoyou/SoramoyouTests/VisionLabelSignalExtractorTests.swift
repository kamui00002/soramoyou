//
//  VisionLabelSignalExtractorTests.swift
//  SoramoyouTests
//
//  空写真の自動アルバム（段階0・PoC）の方式A（Vision のラベル）の部品のテスト ⭐️
//  （Kiro sky-photo-auto-album タスク 1.2）
//
//  - 本物の Vision（VNSkyLabVisionClassifier・VNClassifyImageRequest・supportedIdentifiers()・
//    VisionRevisionPlan.current）は一切呼ばない。方式Aはシミュレーターで誤った結果を返す報告があり、
//    本物はタスク 5.1 の実機でだけ通す。テストは偽物の SkyLabVisionClassifying だけを使う
//  - どのテストにも「わざと壊した作りで赤になる」陽性対照を同じファイルに置く。
//    壊した作りはこのファイルの private な型・関数にして、本体には入れない
//  - 名前に PositiveControl が付くテストが陽性対照（XCTExpectFailure で「失敗すること」を確かめる）
//  - 見本のラベル名は読める語にする（ランダムに見える文字列は GitGuardian が止める）
//

#if DEBUG
    import CoreGraphics
    import Foundation
    import ImageIO
    @testable import Soramoyou
    import XCTest

    final class VisionLabelSignalExtractorTests: XCTestCase {
        // MARK: - 見本

        private static let sampleIdentifiers = ["dog", "night_sky", "document", "blue_sky", "skyscraper", "cloudy"]
        private static let sampleSkyCloud = ["night_sky", "blue_sky", "cloudy"]

        private func indexSet(_ values: [Int]) -> IndexSet {
            var set = IndexSet()
            for value in values {
                set.insert(value)
            }
            return set
        }

        private func makeImage(orientation: CGImagePropertyOrientation = .up) throws -> SkyClassificationImage {
            let space = CGColorSpaceCreateDeviceRGB()
            let context = try XCTUnwrap(CGContext(
                data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.setFillColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
            let cgImage = try XCTUnwrap(context.makeImage())
            return SkyClassificationImage(cgImage: cgImage, orientation: orientation, isDegraded: false)
        }

        private func catalog(of setup: VisionLabelSetup) -> VisionLabelCatalog {
            switch setup {
            case let .ready(extractor): extractor.catalog
            case let .noSkyCloudLabels(catalog): catalog
            }
        }

        // MARK: - 1. 規則の表

        private static let matcherTable: [(String, Bool)] = [
            ("sky", true), ("blue_sky", true), ("night_sky", true), ("cloudy", true), ("clouds", true),
            ("Sky", true), ("SKY", true), ("night-sky", true),
            ("skyscraper", false), ("skyline", false), ("dog", false), ("document", false), ("", false),
        ]

        /// 表と食い違った identifier の一覧
        private func matcherMismatches(_ matches: (String) -> Bool) -> [String] {
            Self.matcherTable.filter { matches($0.0) != $0.1 }.map(\.0)
        }

        func testMatcherTableMatchesWholeTokensOnly() {
            XCTAssertEqual(matcherMismatches { VisionSkyLabelMatcher.poCDefault.matches($0) }, [])
        }

        /// 陽性対照：部分一致の規則では skyscraper・skyline に当たってしまい、表の確かめが赤になる
        func testMatcherTablePositiveControlSubstringRuleFails() {
            let broken: (String) -> Bool = { id in
                ["sky", "cloud"].contains { id.lowercased().contains($0) }
            }
            XCTAssertEqual(matcherMismatches(broken).sorted(), ["skyline", "skyscraper"])
            XCTExpectFailure("部分一致の規則では表の確かめが失敗するはず") {
                XCTAssertEqual(matcherMismatches(broken), [])
            }
        }

        // MARK: - 2. prepare が全ラベルを順のまま記録し、当たりを順のまま拾う

        private func assertRecordsAllInOrderAndReady(_ setup: VisionLabelSetup, file: StaticString = #filePath, line: UInt = #line) {
            let recorded = catalog(of: setup)
            XCTAssertEqual(recorded.allIdentifiers, Self.sampleIdentifiers, "全ラベルが順のまま記録されていない", file: file, line: line)
            XCTAssertEqual(recorded.skyCloudIdentifiers, Self.sampleSkyCloud, "当たりが順のまま拾われていない", file: file, line: line)
            guard case .ready = setup else {
                return XCTFail(".ready が返っていない", file: file, line: line)
            }
        }

        func testPrepareRecordsAllIdentifiersInOrderAndPicksMatchesInOrder() throws {
            let fake = FakeVision(supported: indexSet([1]), identifiers: Self.sampleIdentifiers)
            let setup = try VisionLabelSignalExtractor.prepare(revision: 1, inputLongSide: 64, vision: fake)
            assertRecordsAllInOrderAndReady(setup)
            XCTAssertEqual(catalog(of: setup).revision, 1)
            XCTAssertTrue(catalog(of: setup).hasSkyCloudLabels)
        }

        /// 陽性対照：当たりだけを allIdentifiers に入れる作りでは、全ラベルの記録の確かめが赤になる
        func testPreparePositiveControlRecordingOnlyMatchesFails() throws {
            let fake = FakeVision(supported: indexSet([1]), identifiers: Self.sampleIdentifiers)
            let setup = try BrokenPrepare.recordOnlyMatches(revision: 1, inputLongSide: 64, vision: fake)
            XCTExpectFailure("当たりだけを記録する作りでは「全ラベルを記録」の確かめが失敗するはず") {
                assertRecordsAllInOrderAndReady(setup)
            }
        }

        // MARK: - 3. 当たりが無いとき

        private func assertNoSkyCloudLabels(_ setup: VisionLabelSetup, file: StaticString = #filePath, line: UInt = #line) {
            guard case let .noSkyCloudLabels(recorded) = setup else {
                return XCTFail(".noSkyCloudLabels が返っていない", file: file, line: line)
            }
            XCTAssertEqual(recorded.allIdentifiers, ["dog", "document", "skyscraper"], "一覧が記録されたままではない", file: file, line: line)
            XCTAssertFalse(recorded.hasSkyCloudLabels, file: file, line: line)
        }

        func testPrepareReturnsNoSkyCloudLabelsButKeepsListWhenNothingMatches() throws {
            let fake = FakeVision(supported: indexSet([1]), identifiers: ["dog", "document", "skyscraper"])
            let setup = try VisionLabelSignalExtractor.prepare(revision: 1, inputLongSide: 64, vision: fake)
            assertNoSkyCloudLabels(setup)
        }

        /// 陽性対照：いつも .ready を返す作りでは、「当たりが無い」の確かめが赤になる
        func testPrepareNoLabelsPositiveControlAlwaysReadyFails() throws {
            let fake = FakeVision(supported: indexSet([1]), identifiers: ["dog", "document", "skyscraper"])
            let setup = try BrokenPrepare.alwaysReady(revision: 1, inputLongSide: 64, vision: fake)
            XCTExpectFailure("いつも .ready を返す作りでは「.noSkyCloudLabels」の確かめが失敗するはず") {
                assertNoSkyCloudLabels(setup)
            }
        }

        // MARK: - 4. signals は空・雲のラベルだけを返す

        private static let signalScores = [
            SkyLabLabelScore(identifier: "dog", confidence: 0.9),
            SkyLabLabelScore(identifier: "sky", confidence: 0.6),
            SkyLabLabelScore(identifier: "skyscraper", confidence: 0.5),
            SkyLabLabelScore(identifier: "cloudy", confidence: 0.3),
            SkyLabLabelScore(identifier: "sky", confidence: 0.8),
            SkyLabLabelScore(identifier: "sky", confidence: 0.7),
        ]

        private func makeReadyExtractor(
            fake: FakeVision, revision: Int = 1
        ) throws -> VisionLabelSignalExtractor {
            let setup = try VisionLabelSignalExtractor.prepare(revision: revision, inputLongSide: 64, vision: fake)
            guard case let .ready(extractor) = setup else {
                XCTFail("部品が用意できていない")
                throw FakeVisionError.boom
            }
            return extractor
        }

        private func skyFake() -> FakeVision {
            FakeVision(
                supported: indexSet([1]),
                identifiers: ["dog", "sky", "cloudy", "document"],
                scores: Self.signalScores
            )
        }

        /// 空・雲のラベルだけ・重複は大きい方・skyCoverage と maskConfidence は nil
        private func assertOnlySkyCloudWithMax(_ signals: SkySignals, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertEqual(signals.labelConfidences, ["sky": 0.8, "cloudy": 0.3], file: file, line: line)
            XCTAssertNil(signals.skyCoverage, file: file, line: line)
            XCTAssertNil(signals.maskConfidence, file: file, line: line)
        }

        func testSignalsReturnOnlySkyCloudLabelsAndNilCoverage() async throws {
            let extractor = try makeReadyExtractor(fake: skyFake())
            let signals = try await extractor.signals(for: makeImage())
            assertOnlySkyCloudWithMax(signals)
        }

        /// 陽性対照：全ラベルを返す作りでは、「空・雲だけ」の確かめが赤になる
        func testSignalsPositiveControlReturningAllLabelsFails() async throws {
            let broken = AllLabelsExtractor(vision: skyFake(), revision: 1)
            let signals = try await broken.signals(for: makeImage())
            XCTExpectFailure("全ラベルを返す作りでは「空・雲だけ」の確かめが失敗するはず") {
                assertOnlySkyCloudWithMax(signals)
            }
        }

        /// 陽性対照：同じ identifier の最後の値を使う作りでは、「大きい方」の確かめが赤になる
        func testSignalsPositiveControlLastValueWinsFails() async throws {
            let setup = try VisionLabelSignalExtractor.prepare(revision: 1, inputLongSide: 64, vision: skyFake())
            let recorded = catalog(of: setup)
            let broken = LastWinsExtractor(vision: skyFake(), catalog: recorded)
            let signals = try await broken.signals(for: makeImage())
            XCTExpectFailure("最後の値を使う作りでは「大きい方」の確かめが失敗するはず") {
                assertOnlySkyCloudWithMax(signals)
            }
        }

        // MARK: - 5. 向きがそのまま vision に届く

        private static let orientations: [CGImagePropertyOrientation] = [.up, .right, .leftMirrored, .down]

        private func orientationsSeen(by extractor: some SkySignalExtracting, fake: FakeVision) async throws -> [CGImagePropertyOrientation] {
            for orientation in Self.orientations {
                _ = try await extractor.signals(for: makeImage(orientation: orientation))
            }
            return fake.orientations
        }

        func testOrientationReachesVisionAsIs() async throws {
            let fake = skyFake()
            let extractor = try makeReadyExtractor(fake: fake)
            let seen = try await orientationsSeen(by: extractor, fake: fake)
            XCTAssertEqual(seen, Self.orientations)
        }

        /// 陽性対照：いつも .up を渡す作りでは、向きの確かめが赤になる
        func testOrientationPositiveControlAlwaysUpFails() async throws {
            let fake = skyFake()
            let broken = AlwaysUpExtractor(vision: fake, revision: 1)
            let seen = try await orientationsSeen(by: broken, fake: fake)
            XCTExpectFailure("いつも .up を渡す作りでは「向きがそのまま届く」の確かめが失敗するはず") {
                XCTAssertEqual(seen, Self.orientations)
            }
        }

        // MARK: - 6. 部品の revision が supportedIdentifiers と classify の両方に届く

        func testRevisionReachesBothSupportedIdentifiersAndClassify() async throws {
            let fake = FakeVision(supported: indexSet([1, 2]), identifiers: ["sky"], scores: [])
            let extractor = try makeReadyExtractor(fake: fake, revision: 2)
            _ = try await extractor.signals(for: makeImage())
            XCTAssertEqual(extractor.revision, 2)
            XCTAssertEqual(extractor.catalog.revision, 2)
            XCTAssertEqual(fake.identifierRevisions, [2])
            XCTAssertEqual(fake.classifyRevisions, [2])
        }

        /// 陽性対照：revision を 1 に固定する作りでは、「例 2 が両方に届く」の確かめが赤になる
        func testRevisionPositiveControlFixedToOneFails() async throws {
            let fake = FakeVision(supported: indexSet([1, 2]), identifiers: ["sky"], scores: [])
            let setup = try BrokenPrepare.fixedToRevisionOne(revision: 2, inputLongSide: 64, vision: fake)
            guard case let .ready(extractor) = setup else { return XCTFail("部品が用意できていない") }
            _ = try await extractor.signals(for: makeImage())
            let identifierRevisions = fake.identifierRevisions
            let classifyRevisions = fake.classifyRevisions
            XCTExpectFailure("revision を 1 に固定する作りでは「2 が両方に届く」の確かめが失敗するはず") {
                XCTAssertEqual(identifierRevisions, [2])
                XCTAssertEqual(classifyRevisions, [2])
            }
        }

        // MARK: - 7. 未対応の revision

        private func assertUnsupportedWithoutAskingIdentifiers(error: Error?, identifierCalls: Int, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertEqual(error as? SkyLabVisionError, .revisionUnsupported(2), file: file, line: line)
            XCTAssertEqual(identifierCalls, 0, "未対応なのに supportedIdentifiers が呼ばれた", file: file, line: line)
        }

        func testPrepareThrowsRevisionUnsupportedWithoutAskingIdentifiers() {
            let fake = FakeVision(supported: indexSet([1]), identifiers: ["sky"])
            var thrown: Error?
            do {
                _ = try VisionLabelSignalExtractor.prepare(revision: 2, inputLongSide: 64, vision: fake)
            } catch {
                thrown = error
            }
            assertUnsupportedWithoutAskingIdentifiers(error: thrown, identifierCalls: fake.identifierRevisions.count)
        }

        /// 陽性対照：対応の確かめを飛ばす作りでは、投げずに supportedIdentifiers を呼んでしまい赤になる
        func testPrepareUnsupportedPositiveControlSkippingCheckFails() {
            let fake = FakeVision(supported: indexSet([1]), identifiers: ["sky"])
            var thrown: Error?
            do {
                _ = try BrokenPrepare.skipSupportCheck(revision: 2, inputLongSide: 64, vision: fake)
            } catch {
                thrown = error
            }
            let calls = fake.identifierRevisions.count
            XCTExpectFailure("確かめを飛ばす作りでは「投げて、呼ばない」の確かめが失敗するはず") {
                assertUnsupportedWithoutAskingIdentifiers(error: thrown, identifierCalls: calls)
            }
        }

        // MARK: - 8. 測る revision の決め方

        private static let planTable: [(candidates: [Int], supported: [Int], expected: [Int])] = [
            ([1], [1], [1]),
            ([1, 2], [1, 2], [1, 2]),
            ([1, 2], [1], [1]),
            ([2, 1], [1, 2], [2, 1]),
            ([1, 2], [], []),
        ]

        private func planMismatches(_ plan: ([Int], IndexSet) -> [Int]) -> [[Int]] {
            Self.planTable.filter { plan($0.candidates, indexSet($0.supported)) != $0.expected }.map(\.candidates)
        }

        func testMeasurableRevisionsKeepsOnlySupportedInCandidateOrder() {
            let mismatches = planMismatches { VisionRevisionPlan.measurableRevisions(candidates: $0, supported: $1) }
            XCTAssertEqual(mismatches.count, 0)
        }

        /// 陽性対照：supported を見ない作りでは、[1,2]/[1] の行などで表の確かめが赤になる
        func testMeasurableRevisionsPositiveControlIgnoringSupportedFails() {
            let broken: ([Int], IndexSet) -> [Int] = { candidates, _ in candidates }
            XCTAssertEqual(planMismatches(broken).count, 2, "壊した作りは [1,2]/[1] と [1,2]/[] の 2 行で食い違うはず")
            XCTExpectFailure("supported を見ない作りでは表の確かめが失敗するはず") {
                XCTAssertEqual(planMismatches(broken).count, 0)
            }
        }

        // MARK: - 9. vision のエラーはそのまま投げる

        private func assertErrorPassedThrough(thrown: Error?, returned: SkySignals?, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertEqual(thrown as? FakeVisionError, .boom, "vision のエラーがそのまま投げられていない", file: file, line: line)
            XCTAssertNil(returned, file: file, line: line)
        }

        private func outcome(of extractor: some SkySignalExtracting) async throws -> (Error?, SkySignals?) {
            let image = try makeImage()
            do {
                return try await (nil, extractor.signals(for: image))
            } catch {
                return (error, nil)
            }
        }

        func testVisionErrorIsRethrownFromSignals() async throws {
            let fake = FakeVision(supported: indexSet([1]), identifiers: ["sky"], classifyError: .boom)
            let extractor = try makeReadyExtractor(fake: fake)
            let (thrown, returned) = try await outcome(of: extractor)
            assertErrorPassedThrough(thrown: thrown, returned: returned)
        }

        /// 陽性対照：エラーを捨てて空を返す作りでは、「そのまま投げる」の確かめが赤になる
        func testVisionErrorPositiveControlSwallowingErrorFails() async throws {
            let fake = FakeVision(supported: indexSet([1]), identifiers: ["sky"], classifyError: .boom)
            let broken = SwallowingExtractor(vision: fake, revision: 1)
            let (thrown, returned) = try await outcome(of: broken)
            XCTExpectFailure("エラーを捨てる作りでは「そのまま投げる」の確かめが失敗するはず") {
                assertErrorPassedThrough(thrown: thrown, returned: returned)
            }
        }
    }

    // MARK: - 偽物と壊した作り（このファイルの中だけ）

    private enum FakeVisionError: Error, Equatable {
        case boom
    }

    /// 呼ばれた revision・向き・回数を記録する偽物の Vision
    private final class FakeVision: SkyLabVisionClassifying, @unchecked Sendable {
        private let lock = NSLock()
        private let supported: IndexSet
        private let identifiers: [String]
        private let scores: [SkyLabLabelScore]
        private let classifyError: FakeVisionError?
        private var recordedIdentifierRevisions: [Int] = []
        private var recordedClassifyRevisions: [Int] = []
        private var recordedOrientations: [CGImagePropertyOrientation] = []

        init(supported: IndexSet, identifiers: [String], scores: [SkyLabLabelScore] = [], classifyError: FakeVisionError? = nil) {
            self.supported = supported
            self.identifiers = identifiers
            self.scores = scores
            self.classifyError = classifyError
        }

        var identifierRevisions: [Int] { lock.withLock { recordedIdentifierRevisions } }
        var classifyRevisions: [Int] { lock.withLock { recordedClassifyRevisions } }
        var orientations: [CGImagePropertyOrientation] { lock.withLock { recordedOrientations } }

        func supportedRevisions() -> IndexSet { supported }

        func supportedIdentifiers(revision: Int) throws -> [String] {
            lock.withLock { recordedIdentifierRevisions.append(revision) }
            return identifiers
        }

        func classify(_ image: SkyClassificationImage, revision: Int) throws -> [SkyLabLabelScore] {
            lock.withLock {
                recordedClassifyRevisions.append(revision)
                recordedOrientations.append(image.orientation)
            }
            if let classifyError { throw classifyError }
            return scores
        }
    }

    /// 壊した prepare（陽性対照用）
    private enum BrokenPrepare {
        /// 当たりだけを allIdentifiers に入れる作り
        static func recordOnlyMatches(revision: Int, inputLongSide: Int, vision: any SkyLabVisionClassifying) throws -> VisionLabelSetup {
            let all = try vision.supportedIdentifiers(revision: revision)
            let matched = all.filter { VisionSkyLabelMatcher.poCDefault.matches($0) }
            let catalog = VisionLabelCatalog(revision: revision, allIdentifiers: matched, skyCloudIdentifiers: matched)
            return .ready(VisionLabelSignalExtractor(revision: revision, inputLongSide: inputLongSide, catalog: catalog, vision: vision))
        }

        /// 当たりが無くてもいつも .ready を返す作り（空のカタログの部品を作る）
        static func alwaysReady(revision: Int, inputLongSide: Int, vision: any SkyLabVisionClassifying) throws -> VisionLabelSetup {
            let all = try vision.supportedIdentifiers(revision: revision)
            let catalog = VisionLabelCatalog(
                revision: revision,
                allIdentifiers: all,
                skyCloudIdentifiers: all.filter { VisionSkyLabelMatcher.poCDefault.matches($0) }
            )
            return .ready(VisionLabelSignalExtractor(revision: revision, inputLongSide: inputLongSide, catalog: catalog, vision: vision))
        }

        /// 渡された revision を無視して 1 に固定する作り
        static func fixedToRevisionOne(revision _: Int, inputLongSide: Int, vision: any SkyLabVisionClassifying) throws -> VisionLabelSetup {
            try VisionLabelSignalExtractor.prepare(revision: 1, inputLongSide: inputLongSide, vision: vision)
        }

        /// 対応する revision かどうかの確かめを飛ばす作り
        static func skipSupportCheck(revision: Int, inputLongSide: Int, vision: any SkyLabVisionClassifying) throws -> VisionLabelSetup {
            let all = try vision.supportedIdentifiers(revision: revision)
            let catalog = VisionLabelCatalog(
                revision: revision,
                allIdentifiers: all,
                skyCloudIdentifiers: all.filter { VisionSkyLabelMatcher.poCDefault.matches($0) }
            )
            return .ready(VisionLabelSignalExtractor(revision: revision, inputLongSide: inputLongSide, catalog: catalog, vision: vision))
        }
    }

    /// 壊した部品：絞り込まず全ラベルを返す
    private struct AllLabelsExtractor: SkySignalExtracting {
        let vision: any SkyLabVisionClassifying
        let revision: Int
        var inputLongSide: Int { 64 }

        func signals(for image: SkyClassificationImage) async throws -> SkySignals {
            let scores = try vision.classify(image, revision: revision)
            var all: [String: Float] = [:]
            for score in scores {
                all[score.identifier] = max(all[score.identifier] ?? 0, score.confidence)
            }
            return SkySignals(labelConfidences: all, skyCoverage: nil, maskConfidence: nil)
        }
    }

    /// 壊した部品：絞り込むが、同じ identifier は最後の値を使う
    private struct LastWinsExtractor: SkySignalExtracting {
        let vision: any SkyLabVisionClassifying
        let catalog: VisionLabelCatalog
        var inputLongSide: Int { 64 }

        func signals(for image: SkyClassificationImage) async throws -> SkySignals {
            let scores = try vision.classify(image, revision: catalog.revision)
            var result: [String: Float] = [:]
            for score in scores where catalog.skyCloudIdentifiers.contains(score.identifier) {
                result[score.identifier] = score.confidence
            }
            return SkySignals(labelConfidences: result, skyCoverage: nil, maskConfidence: nil)
        }
    }

    /// 壊した部品：向きを捨てて、いつも .up を渡す
    private struct AlwaysUpExtractor: SkySignalExtracting {
        let vision: any SkyLabVisionClassifying
        let revision: Int
        var inputLongSide: Int { 64 }

        func signals(for image: SkyClassificationImage) async throws -> SkySignals {
            let upright = SkyClassificationImage(cgImage: image.cgImage, orientation: .up, isDegraded: image.isDegraded)
            _ = try vision.classify(upright, revision: revision)
            return SkySignals(labelConfidences: [:], skyCoverage: nil, maskConfidence: nil)
        }
    }

    /// 壊した部品：vision のエラーを捨てて空を返す
    private struct SwallowingExtractor: SkySignalExtracting {
        let vision: any SkyLabVisionClassifying
        let revision: Int
        var inputLongSide: Int { 64 }

        func signals(for image: SkyClassificationImage) async throws -> SkySignals {
            let scores = (try? vision.classify(image, revision: revision)) ?? []
            var result: [String: Float] = [:]
            for score in scores {
                result[score.identifier] = score.confidence
            }
            return SkySignals(labelConfidences: result, skyCoverage: nil, maskConfidence: nil)
        }
    }
#endif
