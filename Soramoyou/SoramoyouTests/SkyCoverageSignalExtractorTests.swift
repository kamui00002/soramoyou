//
//  SkyCoverageSignalExtractorTests.swift
//  SoramoyouTests
//
//  空写真の自動アルバム（段階0・PoC）の方式B（空の面積）の部品のテスト ⭐️
//  （Kiro sky-photo-auto-album タスク 1.3）
//
//  - テスト 1〜4 は偽物の provider（FakeSkyMaskProvider）で、部品が「面積と確からしさを取り違えない・
//    向きを焼き込んでから渡す・品質は .export・provider のエラーをそのまま投げる」ことを確かめる
//  - テスト 5・6 は本物の HeuristicSkyMaskProvider（既定の init）を通す。既存の部品は変えない
//  - どのテストにも「わざと壊した作りで赤になる」陽性対照を同じファイルに置く。
//    壊した作りはこのファイルの private な型にして、本体には入れない
//  - 名前に PositiveControl が付くテストが陽性対照（XCTExpectFailure で「失敗すること」を確かめる）
//  - 確かめの中身はヘルパー関数 1 つにまとめ、本物と陽性対照で同じものを使う
//

#if DEBUG
    import CoreGraphics
    import CoreImage
    import Foundation
    import ImageIO
    @testable import Soramoyou
    import XCTest

    final class SkyCoverageSignalExtractorTests: XCTestCase {
        // MARK: - 見本の色（既存の SkyMaskProviderTests と同じ値）

        /// 空色。色相 約218°・彩度 約0.61・明度 0.90 で、provider の「青空」に当たる
        private static let skyBlue: (red: CGFloat, green: CGFloat, blue: CGFloat) = (0.35, 0.55, 0.90)
        /// 地面の茶色。明度 0.45 が朝夕の空の下限 0.55 に届かず、「空でない」に当たる
        private static let groundBrown: (red: CGFloat, green: CGFloat, blue: CGFloat) = (0.45, 0.35, 0.25)

        // MARK: - 見本の画像

        /// 生の画像を作る。x が 0..<blueColumns の縦の帯（高さ全部）を空色、残りを茶色で塗る。
        /// 帯は高さ全部を塗るので、CG の y の上下の向きは結果に関係しない
        private func makeRawImage(width: Int, height: Int, blueColumns: Int) throws -> CGImage {
            let space = CGColorSpaceCreateDeviceRGB()
            let context = try XCTUnwrap(CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            let brown = Self.groundBrown
            context.setFillColor(red: brown.red, green: brown.green, blue: brown.blue, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            if blueColumns > 0 {
                let blue = Self.skyBlue
                context.setFillColor(red: blue.red, green: blue.green, blue: blue.blue, alpha: 1)
                context.fill(CGRect(x: 0, y: 0, width: blueColumns, height: height))
            }
            return try XCTUnwrap(context.makeImage())
        }

        /// 判定用の画像を作る（isDegraded は false）
        private func makeImage(
            width: Int, height: Int, blueColumns: Int, orientation: CGImagePropertyOrientation
        ) throws -> SkyClassificationImage {
            try SkyClassificationImage(
                cgImage: makeRawImage(width: width, height: height, blueColumns: blueColumns),
                orientation: orientation,
                isDegraded: false
            )
        }

        /// 偽物のテストで使う小さな画像（中身は結果に関係しない）
        private func makeSmallImage() throws -> SkyClassificationImage {
            try makeImage(width: 8, height: 8, blueColumns: 4, orientation: .up)
        }

        // MARK: - 1. 面積と確からしさを取り違えずに入れる

        /// skyCoverage に provider の skyCoverage、maskConfidence に provider の confidence が入り、ラベルは空
        private func assertCoverageAndConfidencePassedThrough(_ signals: SkySignals, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertEqual(signals.skyCoverage, 0.62, "skyCoverage に provider の skyCoverage が入っていない", file: file, line: line)
            XCTAssertEqual(signals.maskConfidence, 0.81, "maskConfidence に provider の confidence が入っていない", file: file, line: line)
            XCTAssertTrue(signals.labelConfidences.isEmpty, "方式Bはラベルを返さないはず", file: file, line: line)
        }

        func testSignalsPassCoverageAndConfidenceThroughWithoutLabels() async throws {
            let fake = FakeSkyMaskProvider(coverage: 0.62, confidence: 0.81)
            let extractor = SkyCoverageSignalExtractor(provider: fake)
            let signals = try await extractor.signals(for: makeSmallImage())
            assertCoverageAndConfidencePassedThrough(signals)
        }

        /// 陽性対照：2 つを取り違えて入れる作りでは、skyCoverage が 0.81・maskConfidence が 0.62 になって赤になる
        func testPassThroughPositiveControlSwappedValuesFails() async throws {
            let fake = FakeSkyMaskProvider(coverage: 0.62, confidence: 0.81)
            let broken = BrokenCoverageExtractor(flaw: .swapsCoverageAndConfidence, provider: fake)
            let signals = try await broken.signals(for: makeSmallImage())
            XCTExpectFailure("取り違える作りでは「そのまま入れる」の確かめが失敗するはず") {
                assertCoverageAndConfidencePassedThrough(signals)
            }
        }

        // MARK: - 2. 向きを焼き込んでから provider に渡す

        /// 生の 40×20 を .right で渡したとき、provider が受け取った大きさが 20×40（表示の向き）であること。
        /// oriented の extent に小数の誤差が出ても取り違えないよう、丸めてから比べる
        private func assertProviderSawUprightSize(_ sizes: [CGSize], file: StaticString = #filePath, line: UInt = #line) {
            let rounded = sizes.map { CGSize(width: $0.width.rounded(), height: $0.height.rounded()) }
            XCTAssertEqual(rounded, [CGSize(width: 20, height: 40)], "provider に向きを焼き込んだ大きさが届いていない", file: file, line: line)
        }

        func testOrientationIsBakedInBeforeReachingProvider() async throws {
            let fake = FakeSkyMaskProvider()
            let extractor = SkyCoverageSignalExtractor(provider: fake)
            _ = try await extractor.signals(for: makeImage(width: 40, height: 20, blueColumns: 10, orientation: .right))
            assertProviderSawUprightSize(fake.sizes)
        }

        /// 陽性対照：向きを無視する作りでは、provider に 40×20 のまま届いて赤になる
        func testOrientationPositiveControlIgnoringOrientationFails() async throws {
            let fake = FakeSkyMaskProvider()
            let broken = BrokenCoverageExtractor(flaw: .ignoresOrientation, provider: fake)
            _ = try await broken.signals(for: makeImage(width: 40, height: 20, blueColumns: 10, orientation: .right))
            let sizes = fake.sizes
            XCTExpectFailure("向きを無視する作りでは「20×40 が届く」の確かめが失敗するはず") {
                assertProviderSawUprightSize(sizes)
            }
        }

        // MARK: - 3. 品質は .export に固定

        private func assertProviderSawExportQuality(_ qualities: [SkyMaskQuality], file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertEqual(qualities, [.export], "provider に .export が渡っていない", file: file, line: line)
        }

        func testProviderIsAskedForExportQuality() async throws {
            let fake = FakeSkyMaskProvider()
            let extractor = SkyCoverageSignalExtractor(provider: fake)
            _ = try await extractor.signals(for: makeSmallImage())
            assertProviderSawExportQuality(fake.qualities)
        }

        /// 陽性対照：.preview を渡す作りでは、provider が受け取った品質が [.preview] になって赤になる
        func testQualityPositiveControlPreviewQualityFails() async throws {
            let fake = FakeSkyMaskProvider()
            let broken = BrokenCoverageExtractor(flaw: .usesPreviewQuality, provider: fake)
            _ = try await broken.signals(for: makeSmallImage())
            let qualities = fake.qualities
            XCTExpectFailure(".preview を渡す作りでは「.export が渡る」の確かめが失敗するはず") {
                assertProviderSawExportQuality(qualities)
            }
        }

        // MARK: - 4. provider のエラーはそのまま投げる

        private func outcome(of extractor: some SkySignalExtracting) async throws -> (Error?, SkySignals?) {
            let image = try makeSmallImage()
            do {
                return try await (nil, extractor.signals(for: image))
            } catch {
                return (error, nil)
            }
        }

        private func assertMaskErrorRethrown(thrown: Error?, returned: SkySignals?, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertEqual(thrown as? SkyMaskError, .generationFailed, "provider のエラーがそのまま投げられていない", file: file, line: line)
            XCTAssertNil(returned, "エラーのときに信号が返った", file: file, line: line)
        }

        func testProviderErrorIsRethrownFromSignals() async throws {
            let fake = FakeSkyMaskProvider(error: .generationFailed)
            let extractor = SkyCoverageSignalExtractor(provider: fake)
            let (thrown, returned) = try await outcome(of: extractor)
            assertMaskErrorRethrown(thrown: thrown, returned: returned)
        }

        /// 陽性対照：エラーを飲んで coverage 0 を返す作りでは、thrown が nil・returned が信号になって赤になる
        func testProviderErrorPositiveControlSwallowingErrorFails() async throws {
            let fake = FakeSkyMaskProvider(error: .generationFailed)
            let broken = BrokenCoverageExtractor(flaw: .swallowsError, provider: fake)
            let (thrown, returned) = try await outcome(of: broken)
            XCTExpectFailure("エラーを飲む作りでは「そのまま投げる」の確かめが失敗するはず") {
                assertMaskErrorRethrown(thrown: thrown, returned: returned)
            }
        }

        // MARK: - 5. 本物の provider：向きを焼けば、表示の上 25% が空になる

        // 生の 256×128（横長）の左 25%（x 0..<64・高さ全部）を空色、残りを茶色に塗り、.right で渡す。
        // 公式文書では .right は「表示するには時計回りに 90° 回す」＝生の左端が表示の上端になる。
        // 正しく焼けば表示は 128×256 で上 25% が空 → 地平線は 64 行目の辺り → coverage ≈ 0.25。
        // 向きを無視すると、各行の空色が 25% で地平線の行の下限 0.30 に届かず、地平線は保険の 0.40 になり
        // coverage ≈ 0.25 × 0.44 ≈ 0.11 になる。
        // ⚠️ 50/50 の帯は使わない（横倒しでも各行 50% で 0.30 を超え、正立と同じ約 0.5 になって陽性対照が赤にならない）

        private func assertCoverageIsAboutQuarter(_ signals: SkySignals, file: StaticString = #filePath, line: UInt = #line) {
            guard let coverage = signals.skyCoverage else {
                return XCTFail("skyCoverage が nil", file: file, line: line)
            }
            XCTAssertTrue((0.18 ... 0.35).contains(coverage), "表示の上 25% が空のはずが coverage=\(coverage)", file: file, line: line)
        }

        private func makeLeftQuarterSkyRightOriented() throws -> SkyClassificationImage {
            try makeImage(width: 256, height: 128, blueColumns: 64, orientation: .right)
        }

        func testRealProviderSeesTopQuarterSkyAfterBakingRightOrientation() async throws {
            let extractor = SkyCoverageSignalExtractor()
            let signals = try await extractor.signals(for: makeLeftQuarterSkyRightOriented())
            assertCoverageIsAboutQuarter(signals)
        }

        /// 陽性対照：向きを無視する作り（生のまま渡す）では、coverage ≈ 0.11 で範囲外になって赤になる
        func testRealProviderOrientationPositiveControlIgnoringOrientationFails() async throws {
            let broken = BrokenCoverageExtractor(flaw: .ignoresOrientation, provider: HeuristicSkyMaskProvider())
            let signals = try await broken.signals(for: makeLeftQuarterSkyRightOriented())
            XCTExpectFailure("向きを無視する作りでは「上 25% が空」の確かめが失敗するはず") {
                assertCoverageIsAboutQuarter(signals)
            }
        }

        // MARK: - 6. 本物の provider：全面が地面でも confidence は高い（＝confidence は空らしさでない）

        // タスク 2.1 で maskConfidence を空の判定に取り違えないための記録。
        // 全面茶色では、どの画素もスコア 0（＝0.2 以下の「はっきり非空」）なので coverage ≈ 0・confidence ≈ 1.0

        private func assertLowCoverageButHighConfidence(_ signals: SkySignals, file: StaticString = #filePath, line: UInt = #line) {
            guard let coverage = signals.skyCoverage, let confidence = signals.maskConfidence else {
                return XCTFail("skyCoverage か maskConfidence が nil", file: file, line: line)
            }
            XCTAssertLessThan(coverage, 0.15, "全面が地面なのに coverage=\(coverage)", file: file, line: line)
            XCTAssertGreaterThan(confidence, 0.8, "全面が地面でも confidence（白黒のはっきり度）は高いはずが \(confidence)", file: file, line: line)
        }

        private func makeAllGround() throws -> SkyClassificationImage {
            try makeImage(width: 256, height: 256, blueColumns: 0, orientation: .up)
        }

        func testRealProviderAllGroundGivesLowCoverageButHighConfidence() async throws {
            let extractor = SkyCoverageSignalExtractor()
            let signals = try await extractor.signals(for: makeAllGround())
            assertLowCoverageButHighConfidence(signals)
        }

        /// 陽性対照：coverage と confidence を取り違える作りでは、coverage ≈ 1.0・confidence ≈ 0 になって赤になる
        func testRealProviderAllGroundPositiveControlSwappedValuesFails() async throws {
            let broken = BrokenCoverageExtractor(flaw: .swapsCoverageAndConfidence, provider: HeuristicSkyMaskProvider())
            let signals = try await broken.signals(for: makeAllGround())
            XCTExpectFailure("取り違える作りでは「coverage は低く confidence は高い」の確かめが失敗するはず") {
                assertLowCoverageButHighConfidence(signals)
            }
        }
    }

    // MARK: - 偽物と壊した作り（このファイルの中だけ）

    /// 受け取った画像の大きさと品質を記録し、決めた値を返す（または決めたエラーを投げる）偽物の provider。
    /// 記録は NSLock の withLock で守る（async の中で lock()/unlock() を直接呼ばない）
    private final class FakeSkyMaskProvider: SkyMaskProviderProtocol, @unchecked Sendable {
        private let lock = NSLock()
        private let coverage: Double
        private let confidence: Double
        private let error: SkyMaskError?
        private var recordedSizes: [CGSize] = []
        private var recordedQualities: [SkyMaskQuality] = []

        init(coverage: Double = 0.5, confidence: Double = 0.5, error: SkyMaskError? = nil) {
            self.coverage = coverage
            self.confidence = confidence
            self.error = error
        }

        var sizes: [CGSize] { lock.withLock { recordedSizes } }
        var qualities: [SkyMaskQuality] { lock.withLock { recordedQualities } }

        func makeSkyMask(for image: CIImage, quality: SkyMaskQuality) async throws -> SkyMask {
            lock.withLock {
                recordedSizes.append(image.extent.size)
                recordedQualities.append(quality)
            }
            if let error { throw error }
            // マスクの中身は部品が使わないので、受け取った画像をそのまま入れる
            return SkyMask(mask: image, skyCoverage: coverage, confidence: confidence)
        }
    }

    /// 壊し方（陽性対照用）。どれも本物と 1 点だけ違う
    private enum CoverageFlaw {
        /// skyCoverage と maskConfidence を取り違えて入れる
        case swapsCoverageAndConfidence
        /// 向きを焼き込まずに生のまま渡す
        case ignoresOrientation
        /// 品質に .preview を渡す
        case usesPreviewQuality
        /// provider のエラーを飲んで coverage 0 を返す
        case swallowsError
    }

    /// 壊した部品（陽性対照用）。
    /// `@unchecked Sendable` の理由は本物と同じ（SkyMaskProviderProtocol が Sendable でない・保存するのは let だけ）
    private struct BrokenCoverageExtractor: SkySignalExtracting, @unchecked Sendable {
        let flaw: CoverageFlaw
        let provider: any SkyMaskProviderProtocol
        var inputLongSide: Int { SkyCoverageSignalExtractor.poCDefaultLongSide }

        func signals(for image: SkyClassificationImage) async throws -> SkySignals {
            let raw = CIImage(cgImage: image.cgImage)
            let upright = raw.oriented(image.orientation)
            switch flaw {
            case .swapsCoverageAndConfidence:
                let mask = try await provider.makeSkyMask(for: upright, quality: .export)
                return SkySignals(labelConfidences: [:], skyCoverage: mask.confidence, maskConfidence: mask.skyCoverage)
            case .ignoresOrientation:
                let mask = try await provider.makeSkyMask(for: raw, quality: .export)
                return SkySignals(labelConfidences: [:], skyCoverage: mask.skyCoverage, maskConfidence: mask.confidence)
            case .usesPreviewQuality:
                let mask = try await provider.makeSkyMask(for: upright, quality: .preview)
                return SkySignals(labelConfidences: [:], skyCoverage: mask.skyCoverage, maskConfidence: mask.confidence)
            case .swallowsError:
                do {
                    let mask = try await provider.makeSkyMask(for: upright, quality: .export)
                    return SkySignals(labelConfidences: [:], skyCoverage: mask.skyCoverage, maskConfidence: mask.confidence)
                } catch {
                    return SkySignals(labelConfidences: [:], skyCoverage: 0, maskConfidence: 0)
                }
            }
        }
    }
#endif
