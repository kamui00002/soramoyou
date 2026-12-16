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
#endif
