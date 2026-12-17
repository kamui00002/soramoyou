//
//  SkyClassifierPoCEvaluationTests.swift
//  SoramoyouTests
//
//  空写真の自動アルバム（段階0・PoC）の評価の計算のテスト ⭐️
//  （Kiro sky-photo-auto-album タスク 2.1）
//
//  - 入出力なし（写真・Vision・ファイルは触らない）。速い
//  - どのテストにも「わざと壊した作りで赤になる」陽性対照を同じファイルに置く。
//    壊した作りはこのファイルの private な型・関数にして、本体には入れない
//  - 名前に PositiveControl が付くテストが陽性対照（XCTExpectFailure で「失敗すること」を確かめる）
//  - 見本の数は手の計算で出した値（本体の式を写していない）
//

#if DEBUG
    import Foundation
    @testable import Soramoyou
    import XCTest

    final class SkyClassifierPoCEvaluationTests: XCTestCase {
        // MARK: - 見本

        private static let size = SkyLabPoCImageSize(longSide: 256, acceptsDegraded: false)
        private static let skyMatcher = VisionSkyLabelMatcher.poCDefault
        private static let exclusionMatcher = VisionSkyLabelMatcher(exactTokens: ["indoor", "document"])

        /// 主体 予測空8/空でない2・一部 予測空1/空でない3・空でない 予測空4/空でない6
        /// mainOnly: TP=8 FP=1+4=5 FN=2 / mainAndPartial: TP=9 FP=4 FN=2+3=5（FP と FN の数が違う表）
        private static let table: [SkyLabPoCCategoryCounts] = [
            SkyLabPoCCategoryCounts(truth: .skyMain, predictedSky: 8, predictedNotSky: 2),
            SkyLabPoCCategoryCounts(truth: .skyPartial, predictedSky: 1, predictedNotSky: 3),
            SkyLabPoCCategoryCounts(truth: .noSky, predictedSky: 4, predictedNotSky: 6),
        ]

        private func sample(
            _ truth: SkyLabTruth, labels: [String: Float]?, coverage: Double?, revision: Int = 1
        ) -> SkyLabPoCSample {
            SkyLabPoCSample(
                truth: truth, size: Self.size,
                visionLabels: labels.map { [revision: $0] } ?? [:], skyCoverage: coverage
            )
        }

        private func plan(
            measured: [Int] = [1], withSky: [Int] = [1], combined: [Int] = [1], coverage: Bool = true,
            thresholds: [Double] = [0.5], exclusion: [Double] = [0.5]
        ) -> SkyLabPoCEvaluationPlan {
            SkyLabPoCEvaluationPlan(
                measuredVisionRevisions: measured, visionRevisionsWithSkyLabels: withSky, combinedRevisions: combined,
                measuresCoverage: coverage, skyMatcher: Self.skyMatcher, exclusionMatcher: Self.exclusionMatcher,
                thresholds: thresholds, exclusionThresholds: exclusion
            )
        }

        // MARK: - E1 適合率と再現率

        private func assertMainOnlyMetrics(_ metrics: SkyLabPoCRuleMetrics, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertEqual(metrics.truePositive, 8, file: file, line: line)
            XCTAssertEqual(metrics.falsePositive, 5, file: file, line: line)
            XCTAssertEqual(metrics.falseNegative, 2, file: file, line: line)
            XCTAssertEqual(metrics.precision ?? -1, 8.0 / 13.0, accuracy: 1e-12, file: file, line: line)
            XCTAssertEqual(metrics.recall ?? -1, 0.8, accuracy: 1e-12, file: file, line: line)
        }

        func testMetricsPrecisionAndRecallMatchHandCalculation() {
            assertMainOnlyMetrics(SkyLabPoCEvaluator.metrics(counts: Self.table, rule: .mainOnly))
        }

        /// 陽性対照：適合率と再現率を取り違えた作りでは、手の計算と合わない
        func testMetricsPositiveControlSwappedPrecisionAndRecallFails() {
            let broken = BrokenMetrics.make(counts: Self.table, rule: .mainOnly, BrokenMetrics.Options(swapPrecisionRecall: true))
            XCTExpectFailure("取り違えた作りでは適合率・再現率の確かめが失敗するはず") {
                assertMainOnlyMetrics(broken)
            }
        }

        // MARK: - E2 分母 0

        /// 空の予測が 0 件の表（precision の分母 0）と、正解の空が 0 件の表（recall の分母 0）
        private func assertNilOnZeroDenominator(
            precisionZeroDenominator: SkyLabPoCRuleMetrics, recallZeroDenominator: SkyLabPoCRuleMetrics,
            file: StaticString = #filePath, line: UInt = #line
        ) {
            XCTAssertNil(precisionZeroDenominator.precision, file: file, line: line)
            XCTAssertEqual(precisionZeroDenominator.recall ?? -1, 0, file: file, line: line)
            XCTAssertNil(recallZeroDenominator.recall, file: file, line: line)
            XCTAssertEqual(recallZeroDenominator.precision ?? -1, 0, file: file, line: line)
        }

        /// precision の分母 0：空と予測した写真が 0 枚（TP+FP=0）。主体 0/3・空でない 0/5
        private static let noPredictedSky: [SkyLabPoCCategoryCounts] = [
            SkyLabPoCCategoryCounts(truth: .skyMain, predictedSky: 0, predictedNotSky: 3),
            SkyLabPoCCategoryCounts(truth: .skyPartial, predictedSky: 0, predictedNotSky: 0),
            SkyLabPoCCategoryCounts(truth: .noSky, predictedSky: 0, predictedNotSky: 5),
        ]
        /// recall の分母 0：正解の空が 0 枚（TP+FN=0）。空でない 2/3 だけ
        private static let noTruthSky: [SkyLabPoCCategoryCounts] = [
            SkyLabPoCCategoryCounts(truth: .skyMain, predictedSky: 0, predictedNotSky: 0),
            SkyLabPoCCategoryCounts(truth: .skyPartial, predictedSky: 0, predictedNotSky: 0),
            SkyLabPoCCategoryCounts(truth: .noSky, predictedSky: 2, predictedNotSky: 3),
        ]

        func testMetricsReturnNilWhenDenominatorIsZero() {
            assertNilOnZeroDenominator(
                precisionZeroDenominator: SkyLabPoCEvaluator.metrics(counts: Self.noPredictedSky, rule: .mainOnly),
                recallZeroDenominator: SkyLabPoCEvaluator.metrics(counts: Self.noTruthSky, rule: .mainOnly)
            )
        }

        /// 陽性対照：分母 0 で 0 を返す作りでは、nil の確かめが失敗する
        func testMetricsPositiveControlZeroInsteadOfNilFails() {
            let options = BrokenMetrics.Options(zeroForNil: true)
            let first = BrokenMetrics.make(counts: Self.noPredictedSky, rule: .mainOnly, options)
            let second = BrokenMetrics.make(counts: Self.noTruthSky, rule: .mainOnly, options)
            XCTExpectFailure("0 を返す作りでは nil の確かめが失敗するはず") {
                assertNilOnZeroDenominator(precisionZeroDenominator: first, recallZeroDenominator: second)
            }
        }

        // MARK: - E3 しきい値ちょうど

        func testScoreEqualToThresholdIsSky() throws {
            let samples = [sample(.skyMain, labels: ["blue_sky": 0.5], coverage: 0.5)]
            let rows = SkyLabPoCEvaluator.rows(samples: samples, plan: plan(thresholds: [0.5]))
            let coverageRow = try XCTUnwrap(rows.first { $0.method.kind == .skyCoverage })
            XCTAssertEqual(coverageRow.counts.first { $0.truth == .skyMain }?.predictedSky, 1)
            XCTAssertTrue(SkyLabPoCEvaluator.meetsThreshold(0.5, 0.5))
        }

        /// 陽性対照：`>` で比べる作りでは、ちょうどの写真が空にならない
        func testScoreThresholdPositiveControlStrictlyGreaterFails() {
            let brokenPredictsSky = BrokenComparison.strictlyGreater(0.5, 0.5)
            XCTExpectFailure("`>` で比べる作りでは「ちょうどは空」の確かめが失敗するはず") {
                XCTAssertTrue(brokenPredictsSky)
            }
        }

        /// ラベルの信頼度は Float。0.7 は Double の 0.7 より僅かに小さいので、Float に丸めずに比べると外れる
        func testFloatConfidenceEqualToThresholdIsSky() throws {
            let samples = [sample(.skyMain, labels: ["blue_sky": 0.7], coverage: 0.9)]
            let rows = SkyLabPoCEvaluator.rows(samples: samples, plan: plan(thresholds: [0.7]))
            let labelRow = try XCTUnwrap(rows.first { $0.method.kind == .visionLabels })
            XCTAssertEqual(labelRow.counts.first { $0.truth == .skyMain }?.predictedSky, 1)
        }

        /// 陽性対照：Float を丸めずに Double のしきい値と比べる作りでは、ちょうどが空にならない
        func testFloatConfidenceThresholdPositiveControlNaiveDoubleCompareFails() {
            let naive = SkyLabPoCEvaluator.meetsThreshold(SkyLabPoCEvaluator.visionSkyScore(["blue_sky": 0.7], skyMatcher: Self.skyMatcher), 0.7)
            XCTExpectFailure("丸めない比べ方では「Float の 0.7 はしきい値 0.7 で空」の確かめが失敗するはず") {
                XCTAssertTrue(naive)
            }
        }

        // MARK: - しきい値の刻み

        private static let expectedDefaultThresholds: [Double] = [
            0.05, 0.1, 0.15, 0.2, 0.25, 0.3, 0.35, 0.4, 0.45, 0.5, 0.55, 0.6, 0.65, 0.7, 0.75, 0.8, 0.85, 0.9, 0.95,
        ]

        func testDefaultThresholdsAreExactHundredths() {
            XCTAssertEqual(SkyLabPoCEvaluator.defaultThresholds, Self.expectedDefaultThresholds)
        }

        /// 陽性対照：0.05 を掛けて作る作りでは、浮動小数の誤差で値が合わない
        func testDefaultThresholdsPositiveControlMultipliedByFractionFails() {
            let broken = (1 ... 19).map { Double($0) * 0.05 }
            XCTExpectFailure("0.05 を掛けて作ると誤差で一致しないはず") {
                XCTAssertEqual(broken, Self.expectedDefaultThresholds)
            }
        }

        // MARK: - E4 rule ごとの数

        private func assertMainAndPartialMetrics(_ metrics: SkyLabPoCRuleMetrics, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertEqual(metrics.truePositive, 9, file: file, line: line)
            XCTAssertEqual(metrics.falsePositive, 4, file: file, line: line)
            XCTAssertEqual(metrics.falseNegative, 5, file: file, line: line)
        }

        func testRulesCountPartialDifferently() {
            assertMainOnlyMetrics(SkyLabPoCEvaluator.metrics(counts: Self.table, rule: .mainOnly))
            assertMainAndPartialMetrics(SkyLabPoCEvaluator.metrics(counts: Self.table, rule: .mainAndPartial))
        }

        /// 陽性対照：rule を見ずに partial をいつも空でないに数える作りでは、mainAndPartial の数が合わない
        func testRulesPositiveControlIgnoringRuleFails() {
            let broken = BrokenMetrics.make(counts: Self.table, rule: .mainAndPartial, BrokenMetrics.Options(ignoreRule: true))
            XCTExpectFailure("rule を見ない作りでは mainAndPartial の数が合わないはず") {
                assertMainAndPartialMetrics(broken)
            }
        }

        // MARK: - E5 区分ごとの誤り

        private func errors(_ metrics: SkyLabPoCRuleMetrics) -> [Int] { metrics.errorsByTruth.map(\.count) }

        func testErrorsByTruthFollowTheRule() {
            let mainOnly = SkyLabPoCEvaluator.metrics(counts: Self.table, rule: .mainOnly)
            XCTAssertEqual(mainOnly.errorsByTruth.map(\.truth), [.skyMain, .skyPartial, .noSky])
            // 主体は空でない予測の 2・一部と空でないは空の予測の 1 と 4
            XCTAssertEqual(errors(mainOnly), [2, 1, 4])
            // 一部も正解の空なので、一部は空でない予測の 3
            XCTAssertEqual(errors(SkyLabPoCEvaluator.metrics(counts: Self.table, rule: .mainAndPartial)), [2, 3, 4])
        }

        /// 陽性対照：予測の側で数える作り（正解の区分を見ない）では、数が合わない
        func testErrorsByTruthPositiveControlCountingByPredictionFails() {
            let broken = BrokenMetrics.make(counts: Self.table, rule: .mainOnly, BrokenMetrics.Options(errorsByPrediction: true))
            XCTExpectFailure("予測の側で数える作りでは区分ごとの誤りが合わないはず") {
                XCTAssertEqual(errors(broken), [2, 1, 4])
            }
        }

        // MARK: - E6 方式A の点数に屋内・書類を入れない

        func testVisionScoreIgnoresIndoorLabels() {
            let labels: [String: Float] = ["blue_sky": 0.4, "indoor": 0.9, "dog": 0.95]
            XCTAssertEqual(
                SkyLabPoCEvaluator.visionSkyScore(labels, skyMatcher: Self.skyMatcher), Double(Float(0.4))
            )
            XCTAssertEqual(
                SkyLabPoCEvaluator.exclusionScore(labels, exclusionMatcher: Self.exclusionMatcher), Double(Float(0.9))
            )
            XCTAssertEqual(SkyLabPoCEvaluator.visionSkyScore(["dog": 0.9], skyMatcher: Self.skyMatcher), 0)
        }

        /// 陽性対照：全ラベルの最大を取る作りでは、屋内の信頼度が方式A の点数になる
        func testVisionScorePositiveControlMaxOfAllLabelsFails() {
            let labels: [String: Float] = ["blue_sky": 0.4, "indoor": 0.9, "dog": 0.95]
            let broken = BrokenComparison.maxOfAllLabels(labels)
            XCTExpectFailure("全ラベルの最大を取る作りでは空のラベルだけの最大にならないはず") {
                XCTAssertEqual(broken, Double(Float(0.4)))
            }
        }

        // MARK: - E7 組み合わせ

        private func combinedCounts(_ rows: [SkyLabPoCEvaluationRow]) throws -> SkyLabPoCCategoryCounts {
            let row = try XCTUnwrap(rows.first { $0.method.kind == .combined })
            return try XCTUnwrap(row.counts.first { $0.truth == .skyMain })
        }

        func testCombinedExcludesIndoorEvenWhenCoverageIsLarge() throws {
            let samples = [
                sample(.skyMain, labels: ["blue_sky": 0.9, "indoor": 0.8], coverage: 0.9),
                sample(.skyMain, labels: ["blue_sky": 0.9], coverage: 0.9),
            ]
            let rows = SkyLabPoCEvaluator.rows(samples: samples, plan: plan(thresholds: [0.5], exclusion: [0.5]))
            let counts = try combinedCounts(rows)
            XCTAssertEqual(counts.predictedSky, 1)
            XCTAssertEqual(counts.predictedNotSky, 1)
        }

        /// 陽性対照：屋内を見ない作りでは、屋内の写真も空になる
        func testCombinedPositiveControlIgnoringIndoorFails() {
            let samples = [
                sample(.skyMain, labels: ["blue_sky": 0.9, "indoor": 0.8], coverage: 0.9),
                sample(.skyMain, labels: ["blue_sky": 0.9], coverage: 0.9),
            ]
            let brokenSky = samples.filter { BrokenComparison.combinedIgnoringIndoor($0, coverageThreshold: 0.5) }.count
            XCTExpectFailure("屋内を見ない作りでは屋内の写真が空になり、空の予測が 1 でなくなるはず") {
                XCTAssertEqual(brokenSky, 1)
            }
        }

        // MARK: - E8 比べる集合

        func testComparableSetDropsPhotoWhenAnyMeasuredSignalIsMissing() throws {
            let samples = [
                sample(.skyMain, labels: ["blue_sky": 0.9], coverage: 0.9),
                sample(.skyMain, labels: ["blue_sky": 0.9], coverage: nil),
            ]
            let thePlan = plan()
            XCTAssertEqual(SkyLabPoCEvaluator.comparableSamples(samples, size: Self.size, plan: thePlan).count, 1)
            let rows = SkyLabPoCEvaluator.rows(samples: samples, plan: thePlan)
            let visionRow = try XCTUnwrap(rows.first { $0.method.kind == .visionLabels })
            // 方式B だけが失敗した写真は、方式A の分母からも外れる
            XCTAssertEqual(visionRow.comparableCount, 1)
            XCTAssertTrue(rows.allSatisfy { $0.comparableCount == 1 })
        }

        /// 陽性対照：方式ごとに別の集合で数える作りでは、方式A の分母が 2 になる
        func testComparableSetPositiveControlPerMethodSetFails() {
            let samples = [
                sample(.skyMain, labels: ["blue_sky": 0.9], coverage: 0.9),
                sample(.skyMain, labels: ["blue_sky": 0.9], coverage: nil),
            ]
            let brokenDenominator = BrokenComparison.perMethodVisionDenominator(samples, revision: 1)
            XCTExpectFailure("方式ごとの集合では方式A の分母が 1 にならないはず") {
                XCTAssertEqual(brokenDenominator, 1)
            }
        }

        // MARK: - E9 方式A の行は空・雲のラベルがあった revision だけ

        func testVisionRowsAppearOnlyForRevisionsWithSkyLabels() {
            let samples = [
                SkyLabPoCSample(
                    truth: .skyMain, size: Self.size, visionLabels: [1: ["blue_sky": 0.9], 2: ["indoor": 0.9]],
                    skyCoverage: 0.9
                ),
            ]
            let rows = SkyLabPoCEvaluator.rows(
                samples: samples, plan: plan(measured: [1, 2], withSky: [1], combined: [1], thresholds: [0.5], exclusion: [0.5])
            )
            let visionRevisions = rows.filter { $0.method.kind == .visionLabels }.map(\.method.visionRevision)
            XCTAssertEqual(visionRevisions, [1])
            // 方式A（1 行）＋方式B（1 行）＋組み合わせ（revision 1 の 1 行）
            XCTAssertEqual(rows.map(\.method.kind), [.visionLabels, .skyCoverage, .combined])
        }

        /// 陽性対照：plan を見ずに測った revision の全部で行を出す作りでは、revision 2 の行も出る
        func testVisionRowsPositiveControlRowsForAllMeasuredRevisionsFails() {
            let samples = [
                SkyLabPoCSample(
                    truth: .skyMain, size: Self.size, visionLabels: [1: ["blue_sky": 0.9], 2: ["indoor": 0.9]],
                    skyCoverage: 0.9
                ),
            ]
            // 壊した作り：方式A の行を出す revision を、測った revision の全部にした plan
            let brokenPlan = plan(measured: [1, 2], withSky: [1, 2], combined: [1], thresholds: [0.5], exclusion: [0.5])
            let rows = SkyLabPoCEvaluator.rows(samples: samples, plan: brokenPlan)
            let visionRevisions = rows.filter { $0.method.kind == .visionLabels }.map(\.method.visionRevision)
            XCTExpectFailure("測った revision の全部で行を出す作りでは revision 2 の行が出てしまうはず") {
                XCTAssertEqual(visionRevisions, [1])
            }
        }

        // MARK: - 行の並びと数

        func testRowsAreOrderedBySizeThenMethodThenThreshold() {
            let other = SkyLabPoCImageSize(longSide: 768, acceptsDegraded: true)
            let samples = [
                sample(.skyMain, labels: ["blue_sky": 0.9], coverage: 0.9),
                SkyLabPoCSample(truth: .skyMain, size: other, visionLabels: [1: ["blue_sky": 0.9]], skyCoverage: 0.9),
            ]
            let rows = SkyLabPoCEvaluator.rows(
                samples: samples, plan: plan(thresholds: [0.3, 0.6], exclusion: [0.5])
            )
            // 大きさごとに 方式A 2 行・方式B 2 行・組み合わせ 2 行
            XCTAssertEqual(rows.count, 12)
            XCTAssertEqual(rows.prefix(6).map(\.size), Array(repeating: Self.size, count: 6))
            XCTAssertEqual(rows.suffix(6).map(\.size), Array(repeating: other, count: 6))
            XCTAssertEqual(rows.prefix(6).map(\.threshold), [0.3, 0.6, 0.3, 0.6, 0.3, 0.6])
            XCTAssertEqual(rows[0].counts.map(\.truth), SkyLabTruth.allCases)
            XCTAssertEqual(rows[0].metrics.map(\.rule), SkyLabPoCPositiveRule.allCases)
        }

        /// 陽性対照：大きさを 1 つに潰す作りでは、行の数が合わない
        func testRowsPositiveControlMergingSizesFails() {
            let merged = [
                sample(.skyMain, labels: ["blue_sky": 0.9], coverage: 0.9),
                SkyLabPoCSample(truth: .skyMain, size: Self.size, visionLabels: [1: ["blue_sky": 0.9]], skyCoverage: 0.9),
            ]
            let rows = SkyLabPoCEvaluator.rows(samples: merged, plan: plan(thresholds: [0.3, 0.6], exclusion: [0.5]))
            XCTExpectFailure("大きさを潰す作りでは行が 12 にならないはず") {
                XCTAssertEqual(rows.count, 12)
            }
        }

        // MARK: - E10 保留（タスク 5.3）

        /// 保留の見本の種類。revision 2 の行を、保留のしきい値 0.7（門番 0.3・面積 0.05）で数える。
        /// どの種類も、1 つの条件を壊すと行き先が変わるように作ってある
        private enum HoldKind {
            /// 面積 0.5・空のラベル 0.9 → 空（面積の条件を外すと保留になる）
            case coverageSky
            /// 面積 0.01・屋内 0.8・空のラベル 0.9 → 門番（門番を外すと保留になる）
            case excludedStrongSky
            /// 面積 0.01・雲のラベルがちょうど 0.7 → 保留（`>` や Float に丸めない比べ方では残りになる）
            case heldAtThreshold
            /// 面積 0.01・空のラベル 0.4 → 残り
            case weakSky
            /// 面積 0.01・revision 1 だけ空のラベル 0.95・revision 2 は空のラベルなし
            /// → revision 2 では残り（別の revision のラベルを見ると保留になる）
            case revisionDiffers
            /// 面積ちょうど 0.05・空のラベル 0.1 → 空（`>` では残りになる）
            case coverageAtThreshold
            /// 面積が測れなかった（比べる集合の外）・空のラベル 0.9（集合を見ないと保留に数えられる）
            case notComparable
        }

        private func holdSample(_ truth: SkyLabTruth, _ kind: HoldKind) -> SkyLabPoCSample {
            let (revision1, revision2, coverage): ([String: Float], [String: Float], Double?) = switch kind {
            case .coverageSky: (["blue_sky": 0.9], ["blue_sky": 0.9], 0.5)
            case .excludedStrongSky: (["indoor": 0.8, "blue_sky": 0.9], ["indoor": 0.8, "blue_sky": 0.9], 0.01)
            case .heldAtThreshold: (["cloudy": 0.7], ["cloudy": 0.7], 0.01)
            case .weakSky: (["sky": 0.4], ["sky": 0.4], 0.01)
            case .revisionDiffers: (["sky": 0.95], ["dog": 0.9], 0.01)
            case .coverageAtThreshold: (["sky": 0.1], ["sky": 0.1], 0.05)
            case .notComparable: (["blue_sky": 0.9], ["blue_sky": 0.9], nil)
            }
            return SkyLabPoCSample(
                truth: truth, size: Self.size, visionLabels: [1: revision1, 2: revision2], skyCoverage: coverage
            )
        }

        /// 主体：空 2・保留 3・残り 1 ／ 一部：空 2（面積 0.5 と ちょうど 0.05）・残り 2（版ちがい）／
        /// 空でない：門番 2・保留 1・残り 3 と、比べる集合の外の 1 枚
        private var holdSamples: [SkyLabPoCSample] {
            [
                holdSample(.skyMain, .coverageSky), holdSample(.skyMain, .coverageSky),
                holdSample(.skyMain, .heldAtThreshold), holdSample(.skyMain, .heldAtThreshold),
                holdSample(.skyMain, .heldAtThreshold),
                holdSample(.skyMain, .weakSky),
                holdSample(.skyPartial, .coverageSky), holdSample(.skyPartial, .coverageAtThreshold),
                holdSample(.skyPartial, .revisionDiffers), holdSample(.skyPartial, .revisionDiffers),
                holdSample(.noSky, .excludedStrongSky), holdSample(.noSky, .excludedStrongSky),
                holdSample(.noSky, .heldAtThreshold),
                holdSample(.noSky, .weakSky), holdSample(.noSky, .weakSky), holdSample(.noSky, .weakSky),
                holdSample(.noSky, .notComparable),
            ]
        }

        private static let holdPlan = SkyLabPoCHoldPlan(exclusionThreshold: 0.3, coverageThreshold: 0.05, holdThresholds: [0.7])

        /// revision 1 と 2 の両方を測り、両方で組み合わせを出す計画。
        /// 評価の行のしきい値は、保留の行と比べるために門 6 の線（面積 0.05・門番 0.3）にする
        private func holdEvaluationPlan() -> SkyLabPoCEvaluationPlan {
            plan(measured: [1, 2], withSky: [1, 2], combined: [1, 2], thresholds: [0.05], exclusion: [0.3])
        }

        /// 区分ごとの [門番, 空, 保留, 残り]
        private func holdTable(_ counts: [SkyLabPoCHoldCounts]) -> [[Int]] {
            counts.map { [$0.excluded, $0.sky, $0.held, $0.rest] }
        }

        /// 手の計算：revision 2・保留のしきい値 0.7 の、区分ごとの [門番, 空, 保留, 残り]
        private static let expectedHoldRevision2: [[Int]] = [[0, 2, 3, 1], [0, 2, 0, 2], [2, 0, 1, 3]]
        /// 手の計算：revision 1 では、版ちがいの 2 枚（一部）が保留になる
        private static let expectedHoldRevision1: [[Int]] = [[0, 2, 3, 1], [0, 2, 2, 0], [2, 0, 1, 3]]

        private func assertHoldRevision2(
            _ counts: [SkyLabPoCHoldCounts], comparable: Int, file: StaticString = #filePath, line: UInt = #line
        ) {
            XCTAssertEqual(counts.map(\.truth), SkyLabTruth.allCases, file: file, line: line)
            XCTAssertEqual(holdTable(counts), Self.expectedHoldRevision2, file: file, line: line)
            XCTAssertEqual(comparable, 16, file: file, line: line)
        }

        private func brokenHoldRevision2(_ options: BrokenHold.Options) -> (counts: [SkyLabPoCHoldCounts], comparable: Int) {
            BrokenHold.counts(
                holdSamples, size: Self.size, revision: 2, holdThreshold: 0.7,
                plan: holdEvaluationPlan(), holdPlan: Self.holdPlan, options
            )
        }

        func testHoldRowsMatchHandCalculation() throws {
            let rows = SkyLabPoCEvaluator.holdRows(samples: holdSamples, plan: holdEvaluationPlan(), holdPlan: Self.holdPlan)
            XCTAssertEqual(rows.map(\.visionRevision), [1, 2])
            let revision2 = try XCTUnwrap(rows.first { $0.visionRevision == 2 })
            assertHoldRevision2(revision2.counts, comparable: revision2.comparableCount)
            XCTAssertEqual(revision2.exclusionThreshold, 0.3)
            XCTAssertEqual(revision2.coverageThreshold, 0.05)
            XCTAssertEqual(revision2.holdThreshold, 0.7)
            let revision1 = try XCTUnwrap(rows.first { $0.visionRevision == 1 })
            XCTAssertEqual(holdTable(revision1.counts), Self.expectedHoldRevision1)
        }

        /// 陽性対照：空の面積の条件を外した作りでは、面積の大きい写真まで保留になり、手の計算と合わない
        func testHoldPositiveControlDroppingCoverageFails() {
            let broken = brokenHoldRevision2(BrokenHold.Options(dropCoverage: true))
            XCTExpectFailure("面積の条件を外す作りでは手の計算と合わないはず") {
                assertHoldRevision2(broken.counts, comparable: broken.comparable)
            }
        }

        /// 陽性対照：門番を外した作りでは、屋内の写真が保留になる
        func testHoldPositiveControlDroppingExclusionFails() {
            let broken = brokenHoldRevision2(BrokenHold.Options(dropExclusion: true))
            XCTExpectFailure("門番を外す作りでは手の計算と合わないはず") {
                assertHoldRevision2(broken.counts, comparable: broken.comparable)
            }
        }

        /// 陽性対照：別の revision のラベルを見る作りでは、版ちがいの写真が保留になる
        func testHoldPositiveControlReadingOtherRevisionFails() {
            let broken = brokenHoldRevision2(BrokenHold.Options(otherRevision: 1))
            XCTExpectFailure("別の revision のラベルを見る作りでは手の計算と合わないはず") {
                assertHoldRevision2(broken.counts, comparable: broken.comparable)
            }
        }

        /// 陽性対照：`>` で比べる作りでは、ちょうどの写真が保留にも空にもならない
        func testHoldPositiveControlStrictlyGreaterFails() {
            let broken = brokenHoldRevision2(BrokenHold.Options(strictlyGreater: true))
            XCTExpectFailure("`>` で比べる作りでは手の計算と合わないはず") {
                assertHoldRevision2(broken.counts, comparable: broken.comparable)
            }
        }

        /// 陽性対照：保留のしきい値を Float に丸めない作りでは、雲のラベル 0.7 の写真が保留にならない
        func testHoldPositiveControlWithoutFloatRoundingFails() {
            let broken = brokenHoldRevision2(BrokenHold.Options(noFloatRounding: true))
            XCTExpectFailure("丸めない作りでは手の計算と合わないはず") {
                assertHoldRevision2(broken.counts, comparable: broken.comparable)
            }
        }

        /// 陽性対照：比べる集合を見ない作りでは、面積が測れなかった写真まで数える
        func testHoldPositiveControlIgnoringComparableSetFails() {
            let broken = brokenHoldRevision2(BrokenHold.Options(ignoreComparableSet: true))
            XCTExpectFailure("比べる集合を見ない作りでは手の計算と合わないはず") {
                assertHoldRevision2(broken.counts, comparable: broken.comparable)
            }
        }

        /// 保留の行の「空」は、同じ revision・同じ線の組み合わせの行の「空」と同じ数。4 つの合計は区分の枚数
        private func assertHoldAgreesWithCombinedRow(
            _ hold: [SkyLabPoCHoldCounts], _ combined: SkyLabPoCEvaluationRow,
            file: StaticString = #filePath, line: UInt = #line
        ) {
            XCTAssertEqual(hold.map(\.sky), combined.counts.map(\.predictedSky), file: file, line: line)
            XCTAssertEqual(
                hold.map { $0.excluded + $0.sky + $0.held + $0.rest },
                combined.counts.map { $0.predictedSky + $0.predictedNotSky }, file: file, line: line
            )
        }

        private func combinedRevision2Row() throws -> SkyLabPoCEvaluationRow {
            try XCTUnwrap(SkyLabPoCEvaluator.rows(samples: holdSamples, plan: holdEvaluationPlan()).first {
                $0.method.kind == .combined && $0.method.visionRevision == 2
            })
        }

        func testHoldSkyCountEqualsCombinedRowAtTheSameLines() throws {
            let hold = try XCTUnwrap(
                SkyLabPoCEvaluator.holdRows(samples: holdSamples, plan: holdEvaluationPlan(), holdPlan: Self.holdPlan)
                    .first { $0.visionRevision == 2 }
            )
            try assertHoldAgreesWithCombinedRow(hold.counts, combinedRevision2Row())
        }

        /// 陽性対照：面積の条件を外した作りでは、「空」の数が組み合わせの行と合わない
        func testHoldSkyCountPositiveControlDroppingCoverageFails() throws {
            let broken = brokenHoldRevision2(BrokenHold.Options(dropCoverage: true))
            let combined = try combinedRevision2Row()
            XCTExpectFailure("面積の条件を外す作りでは「空」の数が組み合わせの行と合わないはず") {
                assertHoldAgreesWithCombinedRow(broken.counts, combined)
            }
        }

        private func holdOrderSamples(otherSize: SkyLabPoCImageSize) -> [SkyLabPoCSample] {
            [
                holdSample(.skyMain, .weakSky),
                SkyLabPoCSample(
                    truth: .skyMain, size: otherSize, visionLabels: [1: ["sky": 0.4], 2: ["sky": 0.4]], skyCoverage: 0.01
                ),
            ]
        }

        private static let holdOrderPlan = SkyLabPoCHoldPlan(
            exclusionThreshold: 0.3, coverageThreshold: 0.05, holdThresholds: [0.3, 0.6]
        )

        func testHoldRowsAreOrderedBySizeThenRevisionThenThreshold() throws {
            let other = SkyLabPoCImageSize(longSide: 768, acceptsDegraded: true)
            let rows = SkyLabPoCEvaluator.holdRows(
                samples: holdOrderSamples(otherSize: other), plan: holdEvaluationPlan(), holdPlan: Self.holdOrderPlan
            )
            // 大きさ 2 つ × revision 2 つ × 保留のしきい値 2 つ
            XCTAssertEqual(rows.count, 8)
            XCTAssertEqual(rows.map(\.size), Array(repeating: Self.size, count: 4) + Array(repeating: other, count: 4))
            XCTAssertEqual(rows.prefix(4).map(\.visionRevision), [1, 1, 2, 2])
            XCTAssertEqual(rows.prefix(4).map(\.holdThreshold), [0.3, 0.6, 0.3, 0.6])
            XCTAssertEqual(rows[0].counts.map(\.truth), SkyLabTruth.allCases)
            // 空のラベル 0.4：しきい値 0.3 で保留・0.6 で残り
            XCTAssertEqual(rows[0].counts.first { $0.truth == .skyMain }?.held, 1)
            XCTAssertEqual(rows[1].counts.first { $0.truth == .skyMain }?.rest, 1)
        }

        /// 陽性対照：大きさを 1 つに潰すと、行の数が合わない
        func testHoldRowsPositiveControlMergingSizesFails() {
            let rows = SkyLabPoCEvaluator.holdRows(
                samples: holdOrderSamples(otherSize: Self.size), plan: holdEvaluationPlan(), holdPlan: Self.holdOrderPlan
            )
            XCTExpectFailure("大きさを潰す作りでは行が 8 にならないはず") {
                XCTAssertEqual(rows.count, 8)
            }
        }

        // MARK: - E11 2 本の線（タスク 17.7 の後の測り直し）

        /// 2 本の線の見本の種類。revision 2 の行を、面積の線 0.4・ラベルの線 0.7（屋内・書類 0.3・保留 0.10）で数える。
        /// どの種類も、条件を 1 つ壊すと行き先が変わるように作ってある
        private enum LineKind {
            /// 面積 0.8・空のラベル 0.9 → 空
            case bothStrong
            /// 面積ちょうど 0.4・雲のラベルちょうど 0.7 → 空（`>` や Float に丸めない比べ方では保留になる）
            case bothAtLine
            /// 面積 0.9・空のラベル 0.3 → 保留（面積だけで空にすると空になる）
            case wideWeakLabel
            /// 面積 0.1・空のラベル 0.95 → 保留（ラベルだけで空にすると空になる）
            case smallStrongLabel
            /// 面積 0.9・空のラベル 0.05 → 残り（保留の線を見ないと保留に、面積を先に見ると空になる）
            case wideBelowHold
            /// 面積 0.1・空のラベルちょうど 0.1 → 保留（`>` では残りになる）
            case atHoldLine
            /// 面積 0.9・空のラベル 0.9・屋内ちょうど 0.3 → 屋内・書類（見ないと空になる）
            case excludedStrong
            /// 面積 0.9・revision 1 だけ空のラベル 0.95 → revision 2 では残り（別の revision を見ると空になる）
            case revisionDiffers
            /// 面積が測れなかった（比べる集合の外）・空のラベル 0.9
            case notComparable
        }

        private func lineSample(_ truth: SkyLabTruth, _ kind: LineKind) -> SkyLabPoCSample {
            let (revision1, revision2, coverage): ([String: Float], [String: Float], Double?) = switch kind {
            case .bothStrong: (["blue_sky": 0.9], ["blue_sky": 0.9], 0.8)
            case .bothAtLine: (["cloudy": 0.7], ["cloudy": 0.7], 0.4)
            case .wideWeakLabel: (["sky": 0.3], ["sky": 0.3], 0.9)
            case .smallStrongLabel: (["sky": 0.95], ["sky": 0.95], 0.1)
            case .wideBelowHold: (["sky": 0.05], ["sky": 0.05], 0.9)
            case .atHoldLine: (["sky": 0.1], ["sky": 0.1], 0.1)
            case .excludedStrong: (["indoor": 0.3, "sky": 0.9], ["indoor": 0.3, "sky": 0.9], 0.9)
            case .revisionDiffers: (["sky": 0.95], ["dog": 0.9], 0.9)
            case .notComparable: (["blue_sky": 0.9], ["blue_sky": 0.9], nil)
            }
            return SkyLabPoCSample(
                truth: truth, size: Self.size, visionLabels: [1: revision1, 2: revision2], skyCoverage: coverage
            )
        }

        /// 主体 5 枚：空 3・保留 2 ／ 一部 6 枚：空 1・保留 4・残り 1 ／
        /// 空でない 7 枚：屋内・書類 2・空 1・保留 1・残り 3 と、比べる集合の外の 1 枚
        private var lineSamples: [SkyLabPoCSample] {
            [
                lineSample(.skyMain, .bothStrong), lineSample(.skyMain, .bothStrong),
                lineSample(.skyMain, .bothAtLine),
                lineSample(.skyMain, .wideWeakLabel), lineSample(.skyMain, .smallStrongLabel),
                lineSample(.skyPartial, .bothStrong),
                lineSample(.skyPartial, .wideWeakLabel), lineSample(.skyPartial, .wideWeakLabel),
                lineSample(.skyPartial, .smallStrongLabel), lineSample(.skyPartial, .atHoldLine),
                lineSample(.skyPartial, .revisionDiffers),
                lineSample(.noSky, .excludedStrong), lineSample(.noSky, .excludedStrong),
                lineSample(.noSky, .bothAtLine), lineSample(.noSky, .wideWeakLabel),
                lineSample(.noSky, .wideBelowHold), lineSample(.noSky, .wideBelowHold),
                lineSample(.noSky, .wideBelowHold),
                lineSample(.noSky, .notComparable),
            ]
        }

        private static let linePlan = SkyLabPoCLinePlan(
            exclusionThreshold: 0.3, holdThreshold: 0.10, coverageThresholds: [0.4], skyLabelThresholds: [0.7]
        )

        /// 手の計算：revision 2・面積 0.4・ラベル 0.7 の、区分ごとの [屋内・書類, 空, 保留, 残り]
        private static let expectedLineRevision2: [[Int]] = [[0, 3, 2, 0], [0, 1, 4, 1], [2, 1, 1, 3]]
        /// 手の計算：revision 1 では、版ちがいの 1 枚（一部）が空になる
        private static let expectedLineRevision1: [[Int]] = [[0, 3, 2, 0], [0, 2, 4, 0], [2, 1, 1, 3]]

        private func assertLineRevision2(
            _ counts: [SkyLabPoCHoldCounts], comparable: Int, file: StaticString = #filePath, line: UInt = #line
        ) {
            XCTAssertEqual(counts.map(\.truth), SkyLabTruth.allCases, file: file, line: line)
            XCTAssertEqual(holdTable(counts), Self.expectedLineRevision2, file: file, line: line)
            XCTAssertEqual(comparable, 18, file: file, line: line)
        }

        private func brokenLineRevision2(_ kind: BrokenLine.Kind) -> (counts: [SkyLabPoCHoldCounts], comparable: Int) {
            BrokenLine.counts(
                lineSamples, size: Self.size, revision: 2, coverageThreshold: 0.4, skyLabelThreshold: 0.7,
                plan: holdEvaluationPlan(), linePlan: Self.linePlan, kind
            )
        }

        func testLineRowsMatchHandCalculation() throws {
            let rows = SkyLabPoCEvaluator.lineRows(
                samples: lineSamples, plan: holdEvaluationPlan(), linePlan: Self.linePlan
            )
            XCTAssertEqual(rows.map(\.visionRevision), [1, 2])
            let revision2 = try XCTUnwrap(rows.first { $0.visionRevision == 2 })
            assertLineRevision2(revision2.counts, comparable: revision2.comparableCount)
            XCTAssertEqual(revision2.exclusionThreshold, 0.3)
            XCTAssertEqual(revision2.holdThreshold, 0.10)
            XCTAssertEqual(revision2.coverageThreshold, 0.4)
            XCTAssertEqual(revision2.skyLabelThreshold, 0.7)
            let revision1 = try XCTUnwrap(rows.first { $0.visionRevision == 1 })
            XCTAssertEqual(holdTable(revision1.counts), Self.expectedLineRevision1)
        }

        /// 壊さない写しは手の計算に合う（写しが古いと、下の陽性対照がどれも赤になって意味が無くなるため）
        func testBrokenLineWithoutBreakMatchesHandCalculation() {
            let unbroken = brokenLineRevision2(.none)
            assertLineRevision2(unbroken.counts, comparable: unbroken.comparable)
        }

        /// 陽性対照：条件を 1 つずつ壊した作りでは、どれも手の計算と合わない
        func testLinePositiveControlsEachBreakFails() {
            for kind in BrokenLine.Kind.allCases where kind != .none {
                let broken = brokenLineRevision2(kind)
                XCTExpectFailure("壊した作り（\(kind)）では手の計算と合わないはず") {
                    assertLineRevision2(broken.counts, comparable: broken.comparable)
                }
            }
        }

        // MARK: 出荷版の規則との突き合わせ

        /// 今の線（出荷版の設定の値）のマスの振り分けと、出荷版の規則の区分が食い違う組の名前を返す。
        /// 屋内 4 通り × 面積 5 通り × 空のラベル 5 通り＝100 組。1 枚ずつの行を作り、行の数から区分を読む。
        /// 「屋内・書類」と「残り」は非該当、「空」は空、「保留」は保留に当たる
        private func shippedRuleDifferences(_ policy: any SkyVerdictPolicy) -> (differences: [String], cases: Int) {
            let lines = SkyAlbumConfiguration.current.classifier.thresholds
            let linePlan = SkyLabPoCLinePlan(
                exclusionThreshold: lines.exclusion, holdThreshold: lines.hold,
                coverageThresholds: [lines.coverage], skyLabelThresholds: [lines.hold]
            )
            let evaluationPlan = SkyLabPoCEvaluationPlan(
                measuredVisionRevisions: [2], visionRevisionsWithSkyLabels: [2], combinedRevisions: [2],
                measuresCoverage: true,
                skyMatcher: SkyLabPoCConfiguration.default.skyMatcher,
                exclusionMatcher: SkyLabPoCConfiguration.default.exclusionMatcher,
                thresholds: [0.5], exclusionThresholds: [0.5]
            )
            var differences: [String] = []
            var cases = 0
            for indoor in [nil, 0.29, 0.3, 0.9] as [Float?] {
                // 面積は、今の出荷版の線 0.50（2026-12-17 の見直し・D15）の両側を通る
                for coverage in [0.0, 0.4999, 0.5, 0.7, 0.9] {
                    for sky in [nil, 0.05, 0.09, 0.1, 0.9] as [Float?] {
                        cases += 1
                        var labels: [String: Float] = [:]
                        if let indoor { labels["indoor"] = indoor }
                        if let sky { labels["blue_sky"] = sky }
                        let sample = SkyLabPoCSample(
                            truth: .noSky, size: Self.size, visionLabels: [2: labels], skyCoverage: coverage
                        )
                        let row = SkyLabPoCEvaluator.lineRows(
                            samples: [sample], plan: evaluationPlan, linePlan: linePlan
                        ).first
                        let counts = row?.counts.first { $0.truth == .noSky }
                        let counted: SkyVerdict? = switch (counts?.excluded, counts?.sky, counts?.held, counts?.rest) {
                        case (1, 0, 0, 0), (0, 0, 0, 1): .nonSky
                        case (0, 1, 0, 0): .sky
                        case (0, 0, 1, 0): .hold
                        default: nil
                        }
                        let signals = SkySignals(labelConfidences: labels, skyCoverage: coverage, maskConfidence: nil)
                        if counted != policy.classify(signals).verdict {
                            differences.append(
                                "屋内\(indoor.map { "\($0)" } ?? "なし")・面積\(coverage)・空\(sky.map { "\($0)" } ?? "なし")"
                            )
                        }
                    }
                }
            }
            return (differences, cases)
        }

        /// 今の線のマスの数は、出荷版の規則が出す区分の数と同じ（違えば、この表から出荷版の線を選べない）
        func testLineRowAtCurrentLinesAgreesWithShippedPolicy() {
            let policy = SkyCombinedVerdictPolicy(
                mode: .combined(visionRevision: 2),
                thresholds: SkyAlbumConfiguration.current.classifier.thresholds,
                rulesVersion: SkyAlbumConfiguration.current.classifier.rulesVersion
            )
            let result = shippedRuleDifferences(policy)
            XCTAssertEqual(result.cases, 100)
            XCTAssertEqual(result.differences, [])
        }

        /// 陽性対照：面積を先に見て空にする規則（規則の版 1 の順）とは食い違って赤になる
        func testLineRowAgreementPositiveControlVersion1RuleFails() {
            let result = shippedRuleDifferences(
                BrokenLine.Version1Policy(thresholds: SkyAlbumConfiguration.current.classifier.thresholds)
            )
            XCTExpectFailure("版 1 の順の規則とは一致しないはず") {
                XCTAssertEqual(result.differences, [])
            }
        }

        // MARK: 表の全体の決まり

        /// 線を動かしても変わらない数と、線を上げたときの向き。
        /// ① 4 つの合計は区分の枚数 ② 屋内・書類と残りはどのマスでも同じ ③ どちらかの線を上げて空が増えることは無い
        private func assertLineInvariants(
            _ rows: [SkyLabPoCLineRow], file: StaticString = #filePath, line: UInt = #line
        ) {
            for (index, truth) in SkyLabTruth.allCases.enumerated() {
                let counts = rows.map { $0.counts[index] }
                XCTAssertEqual(
                    Set(counts.map { $0.excluded + $0.sky + $0.held + $0.rest }), [[5, 6, 7][index]],
                    "\(truth) の合計", file: file, line: line
                )
                XCTAssertEqual(Set(counts.map(\.excluded)).count, 1, "\(truth) の屋内・書類", file: file, line: line)
                XCTAssertEqual(Set(counts.map(\.rest)).count, 1, "\(truth) の残り", file: file, line: line)
                let increased = rows.contains { lower in
                    rows.contains { upper in
                        upper.coverageThreshold >= lower.coverageThreshold
                            && upper.skyLabelThreshold >= lower.skyLabelThreshold
                            && upper.counts[index].sky > lower.counts[index].sky
                    }
                }
                XCTAssertFalse(increased, "\(truth)：線を上げたら空が増えた", file: file, line: line)
            }
        }

        private func defaultLineRowsForRevision2() -> [SkyLabPoCLineRow] {
            SkyLabPoCEvaluator.lineRows(
                samples: lineSamples, plan: holdEvaluationPlan(), linePlan: SkyLabPoCEvaluator.defaultLinePlan
            ).filter { $0.visionRevision == 2 }
        }

        func testDefaultLineRowsKeepInvariants() {
            let rows = defaultLineRowsForRevision2()
            // 面積 19 段 × ラベル 18 段（0.10〜0.95）
            XCTAssertEqual(rows.count, 342)
            assertLineInvariants(rows)
            // 全部のマスが同じ数だと、上の確かめは何も見ていないことになる
            XCTAssertGreaterThan(Set(rows.map { $0.counts.map(\.sky) }).count, 1)
        }

        /// 陽性対照：面積を先に見て空にする作りでは、残りの数がマスごとに変わって赤になる
        func testLineInvariantsPositiveControlVersion1OrderFails() {
            let plan = SkyLabPoCEvaluator.defaultLinePlan
            let broken = plan.coverageThresholds.flatMap { coverage in
                plan.skyLabelThresholds.map { label -> SkyLabPoCLineRow in
                    let result = BrokenLine.counts(
                        lineSamples, size: Self.size, revision: 2, coverageThreshold: coverage,
                        skyLabelThreshold: label, plan: holdEvaluationPlan(), linePlan: plan, .coverageFirst
                    )
                    return SkyLabPoCLineRow(
                        visionRevision: 2, size: Self.size, exclusionThreshold: 0.3, holdThreshold: 0.10,
                        coverageThreshold: coverage, skyLabelThreshold: label,
                        comparableCount: result.comparable, counts: result.counts
                    )
                }
            }
            XCTExpectFailure("面積を先に見る作りでは、残りの数が変わるはず") {
                assertLineInvariants(broken)
            }
        }

        // MARK: 既定の線と、行の並び

        private func assertDefaultLinePlan(_ plan: SkyLabPoCLinePlan, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertEqual(plan.exclusionThreshold, 0.3, file: file, line: line)
            XCTAssertEqual(plan.holdThreshold, 0.10, file: file, line: line)
            XCTAssertEqual(plan.coverageThresholds, Self.expectedDefaultThresholds, file: file, line: line)
            XCTAssertEqual(plan.skyLabelThresholds, Array(Self.expectedDefaultThresholds.dropFirst()), file: file, line: line)
        }

        func testDefaultLinePlanStartsSkyLabelAtHoldLine() {
            assertDefaultLinePlan(SkyLabPoCEvaluator.defaultLinePlan)
        }

        /// 陽性対照：保留の線より低いラベルの線（0.05）も作る計画では、確かめが失敗する
        func testDefaultLinePlanPositiveControlBelowHoldLineFails() {
            let broken = SkyLabPoCLinePlan(
                exclusionThreshold: 0.3, holdThreshold: 0.10,
                coverageThresholds: SkyLabPoCEvaluator.defaultThresholds,
                skyLabelThresholds: SkyLabPoCEvaluator.defaultThresholds
            )
            XCTExpectFailure("保留の線より低い線を作る計画では確かめが失敗するはず") {
                assertDefaultLinePlan(broken)
            }
        }

        private static let lineOrderPlan = SkyLabPoCLinePlan(
            exclusionThreshold: 0.3, holdThreshold: 0.10, coverageThresholds: [0.2, 0.5], skyLabelThresholds: [0.3, 0.6]
        )

        func testLineRowsAreOrderedBySizeThenRevisionThenCoverageThenLabel() {
            let other = SkyLabPoCImageSize(longSide: 768, acceptsDegraded: true)
            let rows = SkyLabPoCEvaluator.lineRows(
                samples: holdOrderSamples(otherSize: other), plan: holdEvaluationPlan(), linePlan: Self.lineOrderPlan
            )
            // 大きさ 2 つ × revision 2 つ × 面積の線 2 つ × ラベルの線 2 つ
            XCTAssertEqual(rows.count, 16)
            XCTAssertEqual(rows.map(\.size), Array(repeating: Self.size, count: 8) + Array(repeating: other, count: 8))
            XCTAssertEqual(rows.prefix(8).map(\.visionRevision), [1, 1, 1, 1, 2, 2, 2, 2])
            XCTAssertEqual(rows.prefix(4).map(\.coverageThreshold), [0.2, 0.2, 0.5, 0.5])
            XCTAssertEqual(rows.prefix(4).map(\.skyLabelThreshold), [0.3, 0.6, 0.3, 0.6])
        }

        /// 陽性対照：大きさを 1 つに潰すと、行の数が合わない
        func testLineRowsPositiveControlMergingSizesFails() {
            let rows = SkyLabPoCEvaluator.lineRows(
                samples: holdOrderSamples(otherSize: Self.size), plan: holdEvaluationPlan(), linePlan: Self.lineOrderPlan
            )
            XCTExpectFailure("大きさを潰す作りでは行が 16 にならないはず") {
                XCTAssertEqual(rows.count, 16)
            }
        }

        /// 面積を測らない回では行を出さない（組み合わせの行が出る条件と同じ）
        func testLineRowsAreEmptyWithoutCoverage() {
            let withoutCoverage = plan(measured: [1, 2], withSky: [1, 2], combined: [], coverage: false)
            XCTAssertEqual(
                SkyLabPoCEvaluator.lineRows(samples: lineSamples, plan: withoutCoverage, linePlan: Self.linePlan), []
            )
        }

        // MARK: - E12 物も見る表（2 本の線で分かれなかった後の測り直し）

        // MARK: 見る物の語（結果を見る前に固定した・2026-12-17 に利用者が承認）

        private static let expectedObjectTokens: [Set<String>] = [
            ["people"],
            ["vehicle", "conveyance"],
            ["animal", "food"],
            ["building"],
            ["structure"],
            ["plant", "vegetation"],
            ["land", "road", "street"],
            ["people", "vehicle", "conveyance", "animal", "food", "building"],
        ]

        func testObjectGroupsUseTheFixedWords() {
            XCTAssertEqual(
                SkyLabPoCObjectGroup.allCases,
                [.people, .vehicle, .animalFood, .building, .structure, .plant, .ground, .together]
            )
            XCTAssertEqual(SkyLabPoCObjectGroup.allCases.map(\.exactTokens), Self.expectedObjectTokens)
            XCTAssertEqual(SkyLabPoCObjectGroup.allTokens.count, 12)
        }

        private func assertObjectWordsMatchWholeWords(
            _ matches: (SkyLabPoCObjectGroup, String) -> Bool, file: StaticString = #filePath, line: UInt = #line
        ) {
            XCTAssertTrue(matches(.vehicle, "vehicle_toy"), file: file, line: line)
            XCTAssertTrue(matches(.ground, "street_sign"), file: file, line: line)
            XCTAssertTrue(matches(.plant, "decorative_plant"), file: file, line: line)
            // 語の一部だけの当たりは取らない（island は land でなく、streetcar は street でない）
            XCTAssertFalse(matches(.ground, "island"), file: file, line: line)
            XCTAssertFalse(matches(.ground, "streetcar"), file: file, line: line)
        }

        func testObjectGroupsMatchWholeWordsOnly() {
            assertObjectWordsMatchWholeWords { $0.matcher.matches($1) }
        }

        /// 陽性対照：部分一致で当てる作りでは、island まで地面に数えて失敗する
        func testObjectGroupsPositiveControlSubstringMatchFails() {
            let words: [SkyLabPoCObjectGroup: [String]] = [
                .vehicle: ["vehicle", "conveyance"], .ground: ["land", "road", "street"], .plant: ["plant", "vegetation"],
            ]
            XCTExpectFailure("部分一致の作りでは、語の確かめが失敗するはず") {
                assertObjectWordsMatchWholeWords { group, identifier in
                    (words[group] ?? []).contains { identifier.contains($0) }
                }
            }
        }

        // MARK: 手で数えた見本

        /// 物も見る表の見本の種類。revision 2 の行を、組＝人・物の線 0.7・面積の上限 0.6
        /// （屋内・書類 0.3・保留 0.10・面積 0.05 は固定）で数える。条件を 1 つ壊すと行き先が変わるように作ってある
        private enum ObjectKind {
            /// 面積 0.9・人 0.9 → 空（広いので残す。上限を見ないと保留になる）
            case wideObject
            /// 面積ちょうど 0.6・人 0.9 → 空（上限を `<=` で比べると保留になる）
            case atLimit
            /// 面積 0.2・物なし → 空（物を見ずに面積だけで分けると保留になる）
            case narrowNoObject
            /// 面積 0.2・人 0.9 → 保留
            case narrowObject
            /// 面積 0.2・人ちょうど 0.7 → 保留（`>` や Float に丸めない比べ方では空になる）
            case objectAtLine
            /// 面積 0.2・人 0.3 → 空（線に届かない）
            case narrowWeakObject
            /// 面積 0.2・乗り物 0.9 → 人の組では空・乗り物とまとめの組では保留
            case otherGroup
            /// 面積 0.2・revision 1 だけ人 0.9 → revision 2 では空（別の revision を見ると保留になる）
            case revisionDiffers
            /// 面積 0.01・人 0.9 → 物を見る前から保留
            case shippedHold
            /// 面積 0.2・空のラベル 0.05・人 0.9 → 残り（物を先に見ると保留になる）
            case restWithObject
            /// 面積 0.2・屋内ちょうど 0.3・人 0.9 → 屋内・書類（物を先に見ると保留になる）
            case excludedWithObject
            /// 面積が測れなかった（比べる集合の外）・人 0.9
            case notComparable
        }

        private func objectSample(_ truth: SkyLabTruth, _ kind: ObjectKind, alsoInMain: Bool = false) -> SkyLabPoCSample {
            let skyAndPeople: [String: Float] = ["blue_sky": 0.9, "people": 0.9]
            let (revision1, revision2, coverage): ([String: Float], [String: Float], Double?) = switch kind {
            case .wideObject: (skyAndPeople, skyAndPeople, 0.9)
            case .atLimit: (skyAndPeople, skyAndPeople, 0.6)
            case .narrowNoObject: (["blue_sky": 0.9], ["blue_sky": 0.9], 0.2)
            case .narrowObject: (skyAndPeople, skyAndPeople, 0.2)
            case .objectAtLine: (["blue_sky": 0.9, "people": 0.7], ["blue_sky": 0.9, "people": 0.7], 0.2)
            case .narrowWeakObject: (["blue_sky": 0.9, "people": 0.3], ["blue_sky": 0.9, "people": 0.3], 0.2)
            case .otherGroup: (["blue_sky": 0.9, "vehicle": 0.9], ["blue_sky": 0.9, "vehicle": 0.9], 0.2)
            case .revisionDiffers: (skyAndPeople, ["blue_sky": 0.9], 0.2)
            case .shippedHold: (skyAndPeople, skyAndPeople, 0.01)
            case .restWithObject: (["sky": 0.05, "people": 0.9], ["sky": 0.05, "people": 0.9], 0.2)
            case .excludedWithObject:
                (["indoor": 0.3, "sky": 0.9, "people": 0.9], ["indoor": 0.3, "sky": 0.9, "people": 0.9], 0.2)
            case .notComparable: (skyAndPeople, skyAndPeople, nil)
            }
            return SkyLabPoCSample(
                truth: truth, size: Self.size, visionLabels: [1: revision1, 2: revision2], skyCoverage: coverage,
                alsoInMain: alsoInMain
            )
        }

        /// 主体 5 枚：空 4・保留 1 ／ 一部だけ 7 枚：空 3・保留 4 ／ 主体にもいる一部 3 枚（数えない）／
        /// 空でない 7 枚：屋内・書類 2・空 1・保留 1・残り 3 と、比べる集合の外の 1 枚
        private var objectSamples: [SkyLabPoCSample] {
            [
                objectSample(.skyMain, .wideObject), objectSample(.skyMain, .wideObject),
                objectSample(.skyMain, .narrowNoObject), objectSample(.skyMain, .atLimit),
                objectSample(.skyMain, .narrowObject),
                objectSample(.skyPartial, .narrowObject), objectSample(.skyPartial, .narrowObject),
                objectSample(.skyPartial, .objectAtLine), objectSample(.skyPartial, .narrowWeakObject),
                objectSample(.skyPartial, .otherGroup), objectSample(.skyPartial, .revisionDiffers),
                objectSample(.skyPartial, .shippedHold),
                objectSample(.skyPartial, .narrowNoObject, alsoInMain: true),
                objectSample(.skyPartial, .wideObject, alsoInMain: true),
                objectSample(.skyPartial, .wideObject, alsoInMain: true),
                objectSample(.noSky, .excludedWithObject), objectSample(.noSky, .excludedWithObject),
                objectSample(.noSky, .restWithObject), objectSample(.noSky, .restWithObject),
                objectSample(.noSky, .restWithObject),
                objectSample(.noSky, .narrowObject), objectSample(.noSky, .atLimit),
                objectSample(.noSky, .notComparable),
            ]
        }

        private static let objectPlan = SkyLabPoCObjectPlan(
            exclusionThreshold: 0.3, holdThreshold: 0.10, coverageThreshold: 0.05,
            groups: [.people, .vehicle, .together], objectThresholds: [0.7], coverageLimits: [0.6]
        )

        /// 手の計算：revision 2・組＝人 の、区分ごとの [屋内・書類, 空, 保留, 残り]
        private static let expectedObjectPeople: [[Int]] = [[0, 4, 1, 0], [0, 3, 4, 0], [2, 1, 1, 3]]
        /// 手の計算：組＝乗り物 では、乗り物の 1 枚（一部）だけが保留へ回る
        private static let expectedObjectVehicle: [[Int]] = [[0, 5, 0, 0], [0, 5, 2, 0], [2, 2, 0, 3]]
        /// 手の計算：まとめ では、人の分と乗り物の分の両方が保留へ回る
        private static let expectedObjectTogether: [[Int]] = [[0, 4, 1, 0], [0, 2, 5, 0], [2, 1, 1, 3]]
        /// 手の計算：物を見ないとき（今の出荷版の規則）
        private static let expectedObjectShipped: [[Int]] = [[0, 5, 0, 0], [0, 6, 1, 0], [2, 2, 0, 3]]

        private func assertObjectPeople(
            _ counts: [SkyLabPoCHoldCounts], comparable: Int, alsoInMain: Int,
            file: StaticString = #filePath, line: UInt = #line
        ) {
            XCTAssertEqual(counts.map(\.truth), SkyLabTruth.allCases, file: file, line: line)
            XCTAssertEqual(holdTable(counts), Self.expectedObjectPeople, file: file, line: line)
            XCTAssertEqual(comparable, 22, file: file, line: line)
            XCTAssertEqual(alsoInMain, 3, file: file, line: line)
        }

        private func objectTable(
            _ samples: [SkyLabPoCSample], revision: Int,
            plan objectPlan: SkyLabPoCObjectPlan = SkyClassifierPoCEvaluationTests.objectPlan
        ) throws -> SkyLabPoCObjectTable {
            let tables = SkyLabPoCEvaluator.objectTables(
                samples: samples, plan: holdEvaluationPlan(), objectPlan: objectPlan
            )
            return try XCTUnwrap(tables.first { $0.visionRevision == revision })
        }

        private func objectCounts(_ table: SkyLabPoCObjectTable, _ group: SkyLabPoCObjectGroup) throws -> [SkyLabPoCHoldCounts] {
            try XCTUnwrap(table.rows.first { $0.group == group }).counts
        }

        private func brokenObjectPeople(
            _ kind: BrokenObject.Kind
        ) -> (counts: [SkyLabPoCHoldCounts], comparable: Int, alsoInMain: Int) {
            BrokenObject.counts(
                objectSamples, size: Self.size, revision: 2, objectThreshold: 0.7, coverageLimit: 0.6,
                plan: holdEvaluationPlan(), objectPlan: Self.objectPlan, kind
            )
        }

        func testObjectTableMatchesHandCalculation() throws {
            let revision2 = try objectTable(objectSamples, revision: 2)
            try assertObjectPeople(
                objectCounts(revision2, .people), comparable: revision2.comparableCount,
                alsoInMain: revision2.alsoInMainCount
            )
            XCTAssertEqual(try holdTable(objectCounts(revision2, .vehicle)), Self.expectedObjectVehicle)
            XCTAssertEqual(try holdTable(objectCounts(revision2, .together)), Self.expectedObjectTogether)
            XCTAssertEqual(holdTable(revision2.shippedCounts), Self.expectedObjectShipped)
            XCTAssertEqual(
                [revision2.exclusionThreshold, revision2.holdThreshold, revision2.coverageThreshold], [0.3, 0.10, 0.05]
            )
            // revision 1 では、版ちがいの 1 枚（一部）も人で保留へ回る
            let revision1 = try objectTable(objectSamples, revision: 1)
            XCTAssertEqual(try holdTable(objectCounts(revision1, .people)), [[0, 4, 1, 0], [0, 2, 5, 0], [2, 1, 1, 3]])
        }

        /// 壊さない写しは手の計算に合う（写しが古いと、下の陽性対照がどれも赤になって意味が無くなるため）
        func testBrokenObjectWithoutBreakMatchesHandCalculation() {
            let unbroken = brokenObjectPeople(.none)
            assertObjectPeople(unbroken.counts, comparable: unbroken.comparable, alsoInMain: unbroken.alsoInMain)
        }

        /// 陽性対照：条件を 1 つずつ壊した作りでは、どれも手の計算と合わない
        func testObjectPositiveControlsEachBreakFails() {
            for kind in BrokenObject.Kind.allCases where kind != .none {
                let broken = brokenObjectPeople(kind)
                XCTExpectFailure("壊した作り（\(kind)）では手の計算と合わないはず") {
                    assertObjectPeople(broken.counts, comparable: broken.comparable, alsoInMain: broken.alsoInMain)
                }
            }
        }

        /// 比べた枚数 ＝ 3 区分の合計 ＋ 主体にもいるので数えなかった枚数（画面の数を検算する元）
        func testObjectTableTotalsAddUpToComparableCount() throws {
            let table = try objectTable(objectSamples, revision: 2)
            let counted = table.shippedCounts.reduce(0) { $0 + $1.excluded + $1.sky + $1.held + $1.rest }
            XCTAssertEqual(counted, 19)
            XCTAssertEqual(counted + table.alsoInMainCount, table.comparableCount)
        }

        // MARK: 出荷版の規則との突き合わせ

        /// 物の点数を付けた 1 枚ずつの振り分けと、出荷版の規則の区分が食い違う組の名前を返す
        /// （屋内 4 通り × 面積 5 通り × 空のラベル 5 通り＝100 組。物の線 0.5・上限なし）。
        /// shipped は、物を見ないときの数（shippedCounts）の食い違い
        private func objectRuleDifferences(people: Float) -> (withObject: [String], shipped: [String], cases: Int) {
            let classifier = SkyAlbumConfiguration.current.classifier
            let policy = SkyCombinedVerdictPolicy(
                mode: .combined(visionRevision: 2), thresholds: classifier.thresholds, rulesVersion: classifier.rulesVersion
            )
            let lines = classifier.thresholds
            let plan = SkyLabPoCObjectPlan(
                exclusionThreshold: lines.exclusion, holdThreshold: lines.hold, coverageThreshold: lines.coverage,
                groups: [.people], objectThresholds: [0.5], coverageLimits: [nil]
            )
            let evaluationPlan = SkyLabPoCEvaluationPlan(
                measuredVisionRevisions: [2], visionRevisionsWithSkyLabels: [2], combinedRevisions: [2],
                measuresCoverage: true,
                skyMatcher: SkyLabPoCConfiguration.default.skyMatcher,
                exclusionMatcher: SkyLabPoCConfiguration.default.exclusionMatcher,
                thresholds: [0.5], exclusionThresholds: [0.5]
            )
            func verdict(_ counts: [SkyLabPoCHoldCounts]?) -> SkyVerdict? {
                let counts = counts?.first { $0.truth == .noSky }
                return switch (counts?.excluded, counts?.sky, counts?.held, counts?.rest) {
                case (1, 0, 0, 0), (0, 0, 0, 1): .nonSky
                case (0, 1, 0, 0): .sky
                case (0, 0, 1, 0): .hold
                default: nil
                }
            }
            var withObject: [String] = []
            var shipped: [String] = []
            var cases = 0
            for indoor in [nil, 0.29, 0.3, 0.9] as [Float?] {
                // 面積は、今の出荷版の線 0.50（2026-12-17 の見直し・D15）の両側を通る
                for coverage in [0.0, 0.4999, 0.5, 0.7, 0.9] {
                    for sky in [nil, 0.05, 0.09, 0.1, 0.9] as [Float?] {
                        cases += 1
                        var labels: [String: Float] = ["people": people]
                        if let indoor { labels["indoor"] = indoor }
                        if let sky { labels["blue_sky"] = sky }
                        let sample = SkyLabPoCSample(
                            truth: .noSky, size: Self.size, visionLabels: [2: labels], skyCoverage: coverage
                        )
                        let table = SkyLabPoCEvaluator.objectTables(
                            samples: [sample], plan: evaluationPlan, objectPlan: plan
                        ).first
                        let expected = policy.classify(
                            SkySignals(labelConfidences: labels, skyCoverage: coverage, maskConfidence: nil)
                        ).verdict
                        let name = "屋内\(indoor.map { "\($0)" } ?? "なし")・面積\(coverage)・空\(sky.map { "\($0)" } ?? "なし")"
                        if verdict(table?.rows.first?.counts) != expected { withObject.append(name) }
                        if verdict(table?.shippedCounts) != expected { shipped.append(name) }
                    }
                }
            }
            return (withObject, shipped, cases)
        }

        /// 物の線に届かない写真は、今の出荷版の規則と同じ区分になる
        func testObjectTableBelowObjectLineAgreesWithShippedPolicy() {
            let result = objectRuleDifferences(people: 0.4)
            XCTAssertEqual(result.cases, 100)
            XCTAssertEqual(result.withObject, [])
            XCTAssertEqual(result.shipped, [])
        }

        /// 陽性対照：物の線に届く写真では、今の規則で「空」の 12 組だけが食い違う（保留へ回るため）。
        /// 物を見ないときの数は、そのときも今の規則と同じ
        func testObjectTableAgreementPositiveControlStrongObjectDiffers() {
            let result = objectRuleDifferences(people: 0.9)
            XCTAssertEqual(result.shipped, [])
            // 屋内が線に届かない 2 通り × 面積が届く 3 通り × 空のラベルが届く 2 通り
            XCTAssertEqual(result.withObject.count, 12)
            XCTExpectFailure("物の線に届く写真では、今の規則と食い違うはず") {
                XCTAssertEqual(result.withObject, [])
            }
        }

        // MARK: 2 本の線の表との突き合わせ（実機の検算と同じ形）

        /// 物の線 0.0 の行は、どの組でも、2 本の線の表の「面積の線＝上限・ラベルの線＝保留の線」と同じ数になる。
        /// 上限なしなら空は 0
        private func assertObjectLineMatchesLineTable(
            _ objectThreshold: Double, file: StaticString = #filePath, line: UInt = #line
        ) throws {
            // 主体にもいる写真は、2 本の線の表では一部にも数えるので、比べる見本から外しておく
            let samples = objectSamples.filter { !$0.alsoInMain }
            let table = try objectTable(samples, revision: 2, plan: SkyLabPoCEvaluator.defaultObjectPlan)
            let lineRows = SkyLabPoCEvaluator.lineRows(
                samples: samples, plan: holdEvaluationPlan(), linePlan: SkyLabPoCEvaluator.defaultLinePlan
            ).filter { $0.visionRevision == 2 && $0.skyLabelThreshold == 0.10 }
            for group in SkyLabPoCObjectGroup.allCases {
                for limit in [0.3, 0.4, 0.5, 0.6, 0.7] {
                    let row = try XCTUnwrap(table.rows.first {
                        $0.group == group && $0.objectThreshold == objectThreshold && $0.coverageLimit == limit
                    })
                    let lineRow = try XCTUnwrap(lineRows.first { $0.coverageThreshold == limit })
                    XCTAssertEqual(row.counts, lineRow.counts, "\(group)・\(limit)", file: file, line: line)
                }
                let unlimited = try XCTUnwrap(table.rows.first {
                    $0.group == group && $0.objectThreshold == objectThreshold && $0.coverageLimit == nil
                })
                XCTAssertEqual(unlimited.counts.map(\.sky), [0, 0, 0], "\(group)・上限なし", file: file, line: line)
            }
            // 今の出荷版の面積の線（2026-12-17 の見直し・D15 で 0.50）
            let shippedRow = try XCTUnwrap(lineRows.first { $0.coverageThreshold == 0.50 })
            XCTAssertEqual(table.shippedCounts, shippedRow.counts, file: file, line: line)
        }

        func testObjectLineZeroEqualsLineTableAtTheSameCoverage() throws {
            try assertObjectLineMatchesLineTable(0.0)
        }

        /// 陽性対照：物の線 0.1 の行では、物の無い写真が空に残るので合わない
        func testObjectLineZeroPositiveControlNextLineFails() throws {
            XCTExpectFailure("物の線 0.1 の行では、2 本の線の表と合わないはず")
            try assertObjectLineMatchesLineTable(0.1)
        }

        // MARK: 既存の行が変わらないこと

        /// 物のラベルと「主体にもいる」の印があっても無くても、前からある 3 種類の行は同じ数
        private func assertOlderRowsUnchanged(
            _ changed: [SkyLabPoCSample], file: StaticString = #filePath, line: UInt = #line
        ) {
            let plain = objectSamples.map { sample in
                SkyLabPoCSample(
                    truth: sample.truth, size: sample.size,
                    visionLabels: sample.visionLabels.mapValues { labels in
                        labels.filter { !["people", "vehicle"].contains($0.key) }
                    },
                    skyCoverage: sample.skyCoverage
                )
            }
            let plan = holdEvaluationPlan()
            XCTAssertEqual(
                SkyLabPoCEvaluator.rows(samples: changed, plan: plan),
                SkyLabPoCEvaluator.rows(samples: plain, plan: plan), file: file, line: line
            )
            XCTAssertEqual(
                SkyLabPoCEvaluator.holdRows(samples: changed, plan: plan, holdPlan: Self.holdPlan),
                SkyLabPoCEvaluator.holdRows(samples: plain, plan: plan, holdPlan: Self.holdPlan), file: file, line: line
            )
            XCTAssertEqual(
                SkyLabPoCEvaluator.lineRows(samples: changed, plan: plan, linePlan: Self.linePlan),
                SkyLabPoCEvaluator.lineRows(samples: plain, plan: plan, linePlan: Self.linePlan), file: file, line: line
            )
        }

        func testOlderRowsIgnoreObjectLabelsAndMainMark() {
            assertOlderRowsUnchanged(objectSamples)
        }

        /// 陽性対照：主体にもいる写真を前からの行でも外す作りでは、数が変わって失敗する
        func testOlderRowsPositiveControlDroppingMarkedSamplesFails() {
            XCTExpectFailure("印の付いた写真を前からの行でも外す作りでは、数が変わるはず") {
                assertOlderRowsUnchanged(objectSamples.filter { !$0.alsoInMain })
            }
        }

        // MARK: 表の全体の決まり

        /// 物の線を上げると空は増える（減らない）・面積の上限を上げると空は減る（増えない）。
        /// 2 本の線の表とは向きが違うので、確かめも別に書く。どのマスでも、区分の合計・屋内と書類・残りは同じ
        private func assertObjectInvariants(
            _ rows: [SkyLabPoCObjectRow], file: StaticString = #filePath, line: UInt = #line
        ) {
            func limit(_ row: SkyLabPoCObjectRow) -> Double { row.coverageLimit ?? .infinity }
            for group in SkyLabPoCObjectGroup.allCases {
                let ofGroup = rows.filter { $0.group == group }
                for (index, truth) in SkyLabTruth.allCases.enumerated() where !ofGroup.isEmpty {
                    let counts = ofGroup.map { $0.counts[index] }
                    XCTAssertEqual(
                        Set(counts.map { $0.excluded + $0.sky + $0.held + $0.rest }), [[5, 7, 7][index]],
                        "\(group)・\(truth) の合計", file: file, line: line
                    )
                    XCTAssertEqual(Set(counts.map(\.excluded)).count, 1, "\(group)・\(truth) の屋内・書類", file: file, line: line)
                    XCTAssertEqual(Set(counts.map(\.rest)).count, 1, "\(group)・\(truth) の残り", file: file, line: line)
                    let wrongWay = ofGroup.contains { lower in
                        ofGroup.contains { upper in
                            let higherObject = upper.objectThreshold >= lower.objectThreshold && limit(upper) == limit(lower)
                            let higherLimit = limit(upper) >= limit(lower) && upper.objectThreshold == lower.objectThreshold
                            return (higherObject && upper.counts[index].sky < lower.counts[index].sky)
                                || (higherLimit && upper.counts[index].sky > lower.counts[index].sky)
                        }
                    }
                    XCTAssertFalse(wrongWay, "\(group)・\(truth)：線や上限を動かした向きが逆", file: file, line: line)
                }
            }
        }

        func testDefaultObjectRowsKeepInvariants() throws {
            let table = try objectTable(objectSamples, revision: 2, plan: SkyLabPoCEvaluator.defaultObjectPlan)
            // 組 8 つ × 物の線 10 段 × 上限 6 つ
            XCTAssertEqual(table.rows.count, 480)
            assertObjectInvariants(table.rows)
            // 全部のマスが同じ数だと、上の確かめは何も見ていないことになる
            XCTAssertGreaterThan(Set(table.rows.filter { $0.group == .people }.map { $0.counts.map(\.sky) }).count, 1)
            // まとめは、入っているどの組よりも空が多くならない
            for row in table.rows where [.people, .vehicle, .animalFood, .building].contains(row.group) {
                let together = try XCTUnwrap(table.rows.first {
                    $0.group == .together && $0.objectThreshold == row.objectThreshold && $0.coverageLimit == row.coverageLimit
                })
                for (part, whole) in zip(row.counts, together.counts) {
                    XCTAssertLessThanOrEqual(whole.sky, part.sky)
                }
            }
        }

        /// 陽性対照：広い写真の方を保留へ回す作りでは、上限を動かした向きが逆になって赤になる
        func testObjectInvariantsPositiveControlReversedLimitFails() {
            let steps = [0.3, 0.5, 0.7]
            let broken: [SkyLabPoCObjectRow] = steps.flatMap { objectThreshold in
                steps.map { limit in
                    SkyLabPoCObjectRow(
                        group: .people, objectThreshold: objectThreshold, coverageLimit: limit,
                        counts: BrokenObject.counts(
                            objectSamples, size: Self.size, revision: 2, objectThreshold: objectThreshold,
                            coverageLimit: limit, plan: holdEvaluationPlan(), objectPlan: Self.objectPlan, .limitReversed
                        ).counts
                    )
                }
            }
            XCTExpectFailure("広い写真を保留へ回す作りでは、向きの確かめが失敗するはず") {
                assertObjectInvariants(broken)
            }
        }

        // MARK: 既定の線と、行の並び

        private func assertDefaultObjectPlan(
            _ plan: SkyLabPoCObjectPlan, file: StaticString = #filePath, line: UInt = #line
        ) {
            XCTAssertEqual(
                // 面積の線は 2026-12-17 の見直し（D15）で 0.05 から 0.50
                [plan.exclusionThreshold, plan.holdThreshold, plan.coverageThreshold], [0.3, 0.10, 0.50],
                file: file, line: line
            )
            XCTAssertEqual(plan.groups, SkyLabPoCObjectGroup.allCases, file: file, line: line)
            XCTAssertEqual(
                plan.objectThresholds, [0.0, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9], file: file, line: line
            )
            XCTAssertEqual(plan.coverageLimits, [0.3, 0.4, 0.5, 0.6, 0.7, nil], file: file, line: line)
        }

        func testDefaultObjectPlanUsesShippedLinesAndFixedSteps() {
            assertDefaultObjectPlan(SkyLabPoCEvaluator.defaultObjectPlan)
        }

        /// 陽性対照：0.1 を掛けて作る作りでは、浮動小数の誤差で値が合わない
        func testDefaultObjectPlanPositiveControlMultipliedByFractionFails() {
            // 掛け算の誤差だけで落ちるよう、3 本の線は答えと同じにする
            let broken = SkyLabPoCObjectPlan(
                exclusionThreshold: 0.3, holdThreshold: 0.10, coverageThreshold: 0.50,
                groups: SkyLabPoCObjectGroup.allCases,
                objectThresholds: (0 ... 9).map { Double($0) * 0.1 }, coverageLimits: [0.3, 0.4, 0.5, 0.6, 0.7, nil]
            )
            XCTExpectFailure("0.1 を掛けて作ると誤差で一致しないはず") {
                assertDefaultObjectPlan(broken)
            }
        }

        private static let objectOrderPlan = SkyLabPoCObjectPlan(
            exclusionThreshold: 0.3, holdThreshold: 0.10, coverageThreshold: 0.05,
            groups: [.people, .ground], objectThresholds: [0.2, 0.5], coverageLimits: [0.4, nil]
        )

        func testObjectTablesAreOrderedBySizeRevisionGroupLineThenLimit() throws {
            let other = SkyLabPoCImageSize(longSide: 768, acceptsDegraded: true)
            let tables = SkyLabPoCEvaluator.objectTables(
                samples: holdOrderSamples(otherSize: other), plan: holdEvaluationPlan(), objectPlan: Self.objectOrderPlan
            )
            XCTAssertEqual(tables.map(\.size), [Self.size, Self.size, other, other])
            XCTAssertEqual(tables.map(\.visionRevision), [1, 2, 1, 2])
            let rows = try XCTUnwrap(tables.first).rows
            let expectedGroups: [SkyLabPoCObjectGroup] = [
                .people, .people, .people, .people, .ground, .ground, .ground, .ground,
            ]
            XCTAssertEqual(rows.map(\.group), expectedGroups)
            XCTAssertEqual(rows.prefix(4).map(\.objectThreshold), [0.2, 0.2, 0.5, 0.5])
            XCTAssertEqual(rows.prefix(4).map(\.coverageLimit), [0.4, nil, 0.4, nil])
        }

        /// 陽性対照：大きさを 1 つに潰すと、表の数が合わない
        func testObjectTablesPositiveControlMergingSizesFails() {
            let tables = SkyLabPoCEvaluator.objectTables(
                samples: holdOrderSamples(otherSize: Self.size), plan: holdEvaluationPlan(), objectPlan: Self.objectOrderPlan
            )
            XCTExpectFailure("大きさを潰す作りでは表が 4 つにならないはず") {
                XCTAssertEqual(tables.count, 4)
            }
        }

        /// 面積を測らない回では表を出さない（組み合わせの行が出る条件と同じ）
        func testObjectTablesAreEmptyWithoutCoverage() {
            let withoutCoverage = plan(measured: [1, 2], withSky: [1, 2], combined: [], coverage: false)
            XCTAssertEqual(
                SkyLabPoCEvaluator.objectTables(samples: objectSamples, plan: withoutCoverage, objectPlan: Self.objectPlan),
                []
            )
        }
    }

    // MARK: - 壊した作り（このファイルの中だけ）

    /// 壊した metrics（陽性対照用）。本体の式を、わざと 1 か所ずつ壊して書き直したもの
    private enum BrokenMetrics {
        struct Options {
            var swapPrecisionRecall = false
            var zeroForNil = false
            var ignoreRule = false
            var errorsByPrediction = false
        }

        static func make(counts: [SkyLabPoCCategoryCounts], rule: SkyLabPoCPositiveRule, _ options: Options) -> SkyLabPoCRuleMetrics {
            func positive(_ truth: SkyLabTruth) -> Bool {
                options.ignoreRule ? truth == .skyMain : rule.isPositive(truth)
            }
            var truePositive = 0
            var falsePositive = 0
            var falseNegative = 0
            for entry in counts {
                if positive(entry.truth) {
                    truePositive += entry.predictedSky
                    falseNegative += entry.predictedNotSky
                } else {
                    falsePositive += entry.predictedSky
                }
            }
            var precision: Double? = truePositive + falsePositive > 0
                ? Double(truePositive) / Double(truePositive + falsePositive) : (options.zeroForNil ? 0 : nil)
            var recall: Double? = truePositive + falseNegative > 0
                ? Double(truePositive) / Double(truePositive + falseNegative) : (options.zeroForNil ? 0 : nil)
            if options.swapPrecisionRecall { (precision, recall) = (recall, precision) }
            let errors = counts.map { entry in
                SkyLabPoCTruthCount(
                    truth: entry.truth,
                    count: options.errorsByPrediction ? entry.predictedSky : (positive(entry.truth) ? entry.predictedNotSky : entry.predictedSky)
                )
            }
            return SkyLabPoCRuleMetrics(
                rule: rule, truePositive: truePositive, falsePositive: falsePositive, falseNegative: falseNegative,
                precision: precision, recall: recall, errorsByTruth: errors
            )
        }
    }

    /// 壊した比べ方・点数の作り方（陽性対照用）
    private enum BrokenComparison {
        /// `>` で比べる
        static func strictlyGreater(_ score: Double, _ threshold: Double) -> Bool { score > threshold }

        /// 全ラベルの最大を取る（屋内・書類も入る）
        static func maxOfAllLabels(_ labels: [String: Float]) -> Double {
            Double(labels.values.max() ?? 0)
        }

        /// 屋内を見ずに面積だけで空とする
        static func combinedIgnoringIndoor(_ sample: SkyLabPoCSample, coverageThreshold: Double) -> Bool {
            (sample.skyCoverage ?? 0) >= coverageThreshold
        }

        /// 方式A だけの集合（方式A の信号がある写真）で分母を数える
        static func perMethodVisionDenominator(_ samples: [SkyLabPoCSample], revision: Int) -> Int {
            samples.filter { $0.visionLabels[revision] != nil }.count
        }
    }

    /// 壊した保留の数え方（陽性対照用）。本体の振り分けを、わざと 1 か所ずつ壊して書き直したもの
    private enum BrokenHold {
        struct Options {
            var dropCoverage = false
            var dropExclusion = false
            /// nil でなければ、この revision のラベルを見る（行の revision を見ない）
            var otherRevision: Int?
            var strictlyGreater = false
            var noFloatRounding = false
            var ignoreComparableSet = false
        }

        static func counts(
            _ samples: [SkyLabPoCSample], size: SkyLabPoCImageSize, revision: Int, holdThreshold: Double,
            plan: SkyLabPoCEvaluationPlan, holdPlan: SkyLabPoCHoldPlan, _ options: Options
        ) -> (counts: [SkyLabPoCHoldCounts], comparable: Int) {
            let set = options.ignoreComparableSet
                ? samples.filter { $0.size == size }
                : SkyLabPoCEvaluator.comparableSamples(samples, size: size, plan: plan)

            func meets(_ score: Double, _ threshold: Double) -> Bool {
                options.strictlyGreater ? score > threshold : score >= threshold
            }
            func labelCut(_ threshold: Double) -> Double {
                options.noFloatRounding ? threshold : Double(Float(threshold))
            }
            func outcome(_ sample: SkyLabPoCSample) -> SkyLabPoCEvaluator.HoldOutcome {
                let labels = sample.visionLabels[options.otherRevision ?? revision] ?? [:]
                let excluded = SkyLabPoCEvaluator.exclusionScore(labels, exclusionMatcher: plan.exclusionMatcher)
                if !options.dropExclusion, meets(excluded, labelCut(holdPlan.exclusionThreshold)) { return .excluded }
                if !options.dropCoverage, meets(sample.skyCoverage ?? 0, holdPlan.coverageThreshold) { return .sky }
                let sky = SkyLabPoCEvaluator.visionSkyScore(labels, skyMatcher: plan.skyMatcher)
                if meets(sky, labelCut(holdThreshold)) { return .held }
                return .rest
            }

            let counts = SkyLabTruth.allCases.map { truth -> SkyLabPoCHoldCounts in
                let outcomes = set.filter { $0.truth == truth }.map(outcome)
                return SkyLabPoCHoldCounts(
                    truth: truth,
                    excluded: outcomes.filter { $0 == .excluded }.count,
                    sky: outcomes.filter { $0 == .sky }.count,
                    held: outcomes.filter { $0 == .held }.count,
                    rest: outcomes.filter { $0 == .rest }.count
                )
            }
            return (counts, set.count)
        }
    }

    /// 壊した 2 本の線の数え方（陽性対照用）。本体の振り分けを書き直し、1 か所ずつ壊したもの。
    /// `.none` は壊さない写しで、写しが古くなっていないことの確かめに使う
    private enum BrokenLine {
        enum Kind: CaseIterable {
            case none
            /// 面積の条件を外す（ラベルだけで空）
            case dropCoverage
            /// ラベルの線を外す（保留の線と面積だけで空）
            case dropSkyLabel
            /// どちらか片方が届けば空
            case eitherIsEnough
            /// 保留の線を見ない（残りが出ない）
            case dropHoldLine
            /// 面積を先に見て空にする（規則の版 1 の順）
            case coverageFirst
            /// 屋内・書類を見ない
            case dropExclusion
            /// `>` で比べる
            case strictlyGreater
            /// ラベルの線を Float に丸めない
            case noFloatRounding
            /// 面積の線とラベルの線を取り違える
            case swappedLines
            /// 別の revision（1）のラベルを見る
            case otherRevision
            /// 比べる集合を見ない
            case ignoreComparableSet
        }

        /// 規則の版 1 の順（面積が届けば、ラベルを見ずに空）の規則
        struct Version1Policy: SkyVerdictPolicy {
            let thresholds: SkyVerdictThresholds
            var version: SkyClassifierVersion {
                SkyClassifierVersion(method: .combined, visionRevision: 2, rulesVersion: 1)
            }

            func classify(_ signals: SkySignals) -> SkyClassification {
                let labels = signals.labelConfidences
                let excluded = SkyLabPoCEvaluator.exclusionScore(labels, exclusionMatcher: .indoorDocument)
                let sky = SkyLabPoCEvaluator.visionSkyScore(labels, skyMatcher: .skyCloud)
                let verdict: SkyVerdict = if excluded >= Double(Float(thresholds.exclusion)) {
                    .nonSky
                } else if (signals.skyCoverage ?? 0) >= thresholds.coverage {
                    .sky
                } else if sky >= Double(Float(thresholds.hold)) {
                    .hold
                } else {
                    .nonSky
                }
                return SkyClassification(verdict: verdict, isHighConfidence: false)
            }
        }

        static func counts(
            _ samples: [SkyLabPoCSample], size: SkyLabPoCImageSize, revision: Int,
            coverageThreshold: Double, skyLabelThreshold: Double,
            plan: SkyLabPoCEvaluationPlan, linePlan: SkyLabPoCLinePlan, _ kind: Kind
        ) -> (counts: [SkyLabPoCHoldCounts], comparable: Int) {
            let set = kind == .ignoreComparableSet
                ? samples.filter { $0.size == size }
                : SkyLabPoCEvaluator.comparableSamples(samples, size: size, plan: plan)

            func meets(_ score: Double, _ threshold: Double) -> Bool {
                kind == .strictlyGreater ? score > threshold : score >= threshold
            }
            func labelCut(_ threshold: Double) -> Double {
                kind == .noFloatRounding ? threshold : Double(Float(threshold))
            }
            func outcome(_ sample: SkyLabPoCSample) -> SkyLabPoCEvaluator.HoldOutcome {
                let labels = sample.visionLabels[kind == .otherRevision ? 1 : revision] ?? [:]
                let excluded = SkyLabPoCEvaluator.exclusionScore(labels, exclusionMatcher: plan.exclusionMatcher)
                let sky = SkyLabPoCEvaluator.visionSkyScore(labels, skyMatcher: plan.skyMatcher)
                let coverageLine = kind == .swappedLines ? skyLabelThreshold : coverageThreshold
                let labelLine = kind == .swappedLines ? coverageThreshold : skyLabelThreshold
                let wide = meets(sample.skyCoverage ?? 0, coverageLine)
                let strong = meets(sky, labelCut(labelLine))

                if kind != .dropExclusion, meets(excluded, labelCut(linePlan.exclusionThreshold)) { return .excluded }
                if kind == .coverageFirst, wide { return .sky }
                if kind != .dropHoldLine, !meets(sky, labelCut(linePlan.holdThreshold)) { return .rest }
                let isSky = switch kind {
                case .dropCoverage: strong
                case .dropSkyLabel: wide
                case .eitherIsEnough: wide || strong
                default: wide && strong
                }
                return isSky ? .sky : .held
            }

            let counts = SkyLabTruth.allCases.map { truth -> SkyLabPoCHoldCounts in
                let outcomes = set.filter { $0.truth == truth }.map(outcome)
                return SkyLabPoCHoldCounts(
                    truth: truth,
                    excluded: outcomes.filter { $0 == .excluded }.count,
                    sky: outcomes.filter { $0 == .sky }.count,
                    held: outcomes.filter { $0 == .held }.count,
                    rest: outcomes.filter { $0 == .rest }.count
                )
            }
            return (counts, set.count)
        }
    }

    /// 壊した「物も見る表」の数え方（陽性対照用）。本体の振り分けを書き直し、1 か所ずつ壊したもの。
    /// `.none` は壊さない写しで、写しが古くなっていないことの確かめに使う。
    /// 語は本体の組から取らず、ここに直に書く（本体の語が抜けても、写しが一緒に抜けないように）
    private enum BrokenObject {
        enum Kind: CaseIterable {
            case none
            /// 物を見ない（面積だけで保留へ回す）
            case dropObject
            /// 面積の上限を見ない（空が広くても保留へ回す）
            case dropLimit
            /// 上限ちょうどの写真も保留へ回す
            case limitInclusive
            /// 空が広い写真の方を保留へ回す
            case limitReversed
            /// 物の線を `>` で比べる
            case strictlyGreater
            /// 物の線を Float に丸めない
            case noFloatRounding
            /// 屋内・書類や空のラベルより先に物を見る
            case objectFirst
            /// 組を見分けず、どの物でも保留へ回す
            case anyObjectWord
            /// 保留へ回さず、捨てる
            case discardsInsteadOfHold
            /// 別の revision（1）のラベルを見る
            case otherRevision
            /// 主体にもいる写真を、一部にも数える
            case countsAlsoInMain
            /// 比べる集合を見ない
            case ignoreComparableSet
        }

        static func counts(
            _ samples: [SkyLabPoCSample], size: SkyLabPoCImageSize, revision: Int,
            objectThreshold: Double, coverageLimit: Double,
            plan: SkyLabPoCEvaluationPlan, objectPlan: SkyLabPoCObjectPlan, _ kind: Kind
        ) -> (counts: [SkyLabPoCHoldCounts], comparable: Int, alsoInMain: Int) {
            let set = kind == .ignoreComparableSet
                ? samples.filter { $0.size == size }
                : SkyLabPoCEvaluator.comparableSamples(samples, size: size, plan: plan)
            let counted = kind == .countsAlsoInMain ? set : set.filter { !$0.alsoInMain }
            let words: [String] = kind == .anyObjectWord ? ["people", "vehicle"] : ["people"]

            func labelCut(_ threshold: Double) -> Double { Double(Float(threshold)) }
            func outcome(_ sample: SkyLabPoCSample) -> SkyLabPoCEvaluator.HoldOutcome {
                let labels = sample.visionLabels[kind == .otherRevision ? 1 : revision] ?? [:]
                let coverage = sample.skyCoverage ?? 0
                let object = Double(words.compactMap { labels[$0] }.max() ?? 0)

                let objectLine = kind == .noFloatRounding ? objectThreshold : labelCut(objectThreshold)
                let hasObject = kind == .dropObject
                    || (kind == .strictlyGreater ? object > objectLine : object >= objectLine)
                let isNarrow = switch kind {
                case .dropLimit: true
                case .limitInclusive: coverage <= coverageLimit
                case .limitReversed: coverage >= coverageLimit
                default: coverage < coverageLimit
                }
                let toHold = hasObject && isNarrow

                if kind == .objectFirst, toHold { return .held }
                let excluded = SkyLabPoCEvaluator.exclusionScore(labels, exclusionMatcher: plan.exclusionMatcher)
                if excluded >= labelCut(objectPlan.exclusionThreshold) { return .excluded }
                let sky = SkyLabPoCEvaluator.visionSkyScore(labels, skyMatcher: plan.skyMatcher)
                if sky < labelCut(objectPlan.holdThreshold) { return .rest }
                if coverage < objectPlan.coverageThreshold { return .held }
                guard toHold else { return .sky }
                return kind == .discardsInsteadOfHold ? .rest : .held
            }

            let counts = SkyLabTruth.allCases.map { truth -> SkyLabPoCHoldCounts in
                let outcomes = counted.filter { $0.truth == truth }.map(outcome)
                return SkyLabPoCHoldCounts(
                    truth: truth,
                    excluded: outcomes.filter { $0 == .excluded }.count,
                    sky: outcomes.filter { $0 == .sky }.count,
                    held: outcomes.filter { $0 == .held }.count,
                    rest: outcomes.filter { $0 == .rest }.count
                )
            }
            return (counts, set.count, set.count - counted.count)
        }
    }
#endif
