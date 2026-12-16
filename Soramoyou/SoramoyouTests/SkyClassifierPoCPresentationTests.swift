//
//  SkyClassifierPoCPresentationTests.swift
//  SoramoyouTests
//
//  空写真の自動アルバム（段階0・PoC）の画面の、表示用の関数のテスト ⭐️
//  （Kiro sky-photo-auto-album タスク 2.2）
//
//  - 入出力なし（写真・Vision・ファイル・許可の画面は触らない）。画面の型とモデルは作らない
//  - どのテストにも「わざと壊した作りで赤になる」陽性対照を同じファイルに置く。
//    壊した作りはこのファイルの private な型にして、本体には入れない
//  - 名前に PositiveControl が付くテストが陽性対照（XCTExpectFailure で「失敗すること」を確かめる）
//  - 見本の値は手で書いた（本体の式を写していない）
//

#if DEBUG
    import Foundation
    @testable import Soramoyou
    import XCTest

    final class SkyClassifierPoCPresentationTests: XCTestCase {
        // MARK: - 見本

        private static let small = SkyLabPoCImageSize(longSide: 256, acceptsDegraded: false)
        private static let large = SkyLabPoCImageSize(longSide: 384, acceptsDegraded: false)
        private static let labelsRev1 = SkyLabPoCMethodKey(kind: .visionLabels, visionRevision: 1)
        private static let coverage = SkyLabPoCMethodKey(kind: .skyCoverage, visionRevision: nil)

        private func row(
            _ method: SkyLabPoCMethodKey, _ size: SkyLabPoCImageSize, threshold: Double
        ) -> SkyLabPoCEvaluationRow {
            SkyLabPoCEvaluationRow(
                method: method, size: size, threshold: threshold, exclusionThreshold: nil,
                comparableCount: 0, counts: [], metrics: []
            )
        }

        /// 方式A・小 0.5 → 方式A・大 0.5 → 方式B・小 0.5 → 方式A・小 0.6（方式A・小が 2 回出てくる）
        private var mixedRows: [SkyLabPoCEvaluationRow] {
            [
                row(Self.labelsRev1, Self.small, threshold: 0.5),
                row(Self.labelsRev1, Self.large, threshold: 0.5),
                row(Self.coverage, Self.small, threshold: 0.5),
                row(Self.labelsRev1, Self.small, threshold: 0.6),
            ]
        }

        // MARK: - V1 割合の表示（nil は「—」・0% と見分ける）

        private func assertPercentText(
            _ percent: (Double?) -> String, file: StaticString = #filePath, line: UInt = #line
        ) {
            XCTAssertEqual(percent(nil), "—", file: file, line: line)
            XCTAssertEqual(percent(0), "0.0%", file: file, line: line)
            XCTAssertEqual(percent(2.0 / 3.0), "66.7%", file: file, line: line)
            XCTAssertEqual(percent(1), "100.0%", file: file, line: line)
        }

        func testPercentShowsDashForNilAndOneDecimalPercent() {
            assertPercentText(SkyLabPoCPresentation.percent)
        }

        /// 陽性対照：nil（分母 0）を 0 として出す作りでは、「—」の確かめが失敗する
        func testPercentPositiveControlNilAsZeroFails() {
            XCTExpectFailure("nil を 0% と出す作りでは、「—」の確かめが失敗するはず") {
                assertPercentText(BrokenPresentation.percentNilAsZero)
            }
        }

        /// 陽性対照：100 を掛け忘れた作りでは、66.7% の確かめが失敗する
        func testPercentPositiveControlFractionNotScaledFails() {
            XCTExpectFailure("100 を掛け忘れた作りでは、割合の確かめが失敗するはず") {
                assertPercentText(BrokenPresentation.percentNotScaled)
            }
        }

        // MARK: - V2 行の絞り込み（方式と大きさの両方が合う行だけ・元の順）

        private func assertFilteredRows(
            _ filter: ([SkyLabPoCEvaluationRow], SkyLabPoCMethodKey, SkyLabPoCImageSize) -> [SkyLabPoCEvaluationRow],
            file: StaticString = #filePath, line: UInt = #line
        ) {
            let filtered = filter(mixedRows, Self.labelsRev1, Self.small)
            XCTAssertEqual(filtered.map(\.threshold), [0.5, 0.6], file: file, line: line)
            XCTAssertTrue(filtered.allSatisfy { $0.method == Self.labelsRev1 && $0.size == Self.small }, file: file, line: line)
        }

        func testRowsFilterKeepsOnlyMatchingMethodAndSizeInOrder() {
            assertFilteredRows { SkyLabPoCPresentation.rows($0, method: $1, size: $2) }
        }

        /// 陽性対照：大きさを見ない作りでは、大きい方の行が混ざって失敗する
        func testRowsFilterPositiveControlIgnoringSizeFails() {
            XCTExpectFailure("大きさを見ない作りでは、絞り込みの確かめが失敗するはず") {
                assertFilteredRows(BrokenPresentation.rowsIgnoringSize)
            }
        }

        // MARK: - V3 選べる方式と大きさ（初めに出てきた順・重なりなし）

        private func assertMethodsAndSizes(
            methods: [SkyLabPoCMethodKey], sizes: [SkyLabPoCImageSize],
            file: StaticString = #filePath, line: UInt = #line
        ) {
            XCTAssertEqual(methods, [Self.labelsRev1, Self.coverage], file: file, line: line)
            XCTAssertEqual(sizes, [Self.small, Self.large], file: file, line: line)
        }

        func testMethodsAndSizesInFirstSeenOrderWithoutDuplicates() {
            assertMethodsAndSizes(
                methods: SkyLabPoCPresentation.methods(in: mixedRows),
                sizes: SkyLabPoCPresentation.sizes(in: mixedRows)
            )
        }

        /// 陽性対照：重なりを除かない作りでは、同じ方式・大きさが何度も出て失敗する
        func testMethodsAndSizesPositiveControlWithoutDedupFails() {
            XCTExpectFailure("重なりを除かない作りでは、方式と大きさの確かめが失敗するはず") {
                assertMethodsAndSizes(
                    methods: BrokenPresentation.methodsWithoutDedup(mixedRows),
                    sizes: BrokenPresentation.sizesWithoutDedup(mixedRows)
                )
            }
        }

        // MARK: - V4 選びから Runner に渡す選択

        private func assertSelections(
            _ make: (SkyLabPoCChoice, [Int]) -> SkyLabPoCSelection,
            file: StaticString = #filePath, line: UInt = #line
        ) {
            let all = make(.all, [1, 2])
            XCTAssertEqual(all.visionRevisions, [1, 2], file: file, line: line)
            XCTAssertTrue(all.measuresCoverage, file: file, line: line)

            let visionOnly = make(.visionOnly(revision: 2), [1, 2])
            XCTAssertEqual(visionOnly.visionRevisions, [2], file: file, line: line)
            XCTAssertFalse(visionOnly.measuresCoverage, file: file, line: line)

            let coverageOnly = make(.coverageOnly, [1, 2])
            XCTAssertEqual(coverageOnly.visionRevisions, [], file: file, line: line)
            XCTAssertTrue(coverageOnly.measuresCoverage, file: file, line: line)
        }

        func testSelectionForEachChoice() {
            assertSelections { SkyLabPoCPresentation.selection(for: $0, measurableRevisions: $1) }
        }

        /// 陽性対照：方式A だけを選んでも面積を測る作りでは、1 つだけ選んだことにならず失敗する
        func testSelectionPositiveControlVisionOnlyKeepsCoverageFails() {
            XCTExpectFailure("方式A だけで面積も測る作りでは、選択の確かめが失敗するはず") {
                assertSelections(BrokenPresentation.selectionVisionOnlyKeepsCoverage)
            }
        }

        // MARK: - V5 選べる「測るもの」の並び

        private func assertChoices(
            _ choices: [SkyLabPoCChoice], file: StaticString = #filePath, line: UInt = #line
        ) {
            XCTAssertEqual(
                choices, [.all, .visionOnly(revision: 1), .visionOnly(revision: 2), .coverageOnly],
                file: file, line: line
            )
        }

        func testChoicesListAllThenEachRevisionThenCoverage() {
            assertChoices(SkyLabPoCPresentation.choices(measurableRevisions: [1, 2]))
        }

        /// 陽性対照：方式B だけの選びを落とした作りでは、並びの確かめが失敗する
        func testChoicesPositiveControlMissingCoverageOnlyFails() {
            XCTExpectFailure("方式B だけの選びが無い作りでは、並びの確かめが失敗するはず") {
                assertChoices(BrokenPresentation.choicesMissingCoverageOnly(measurableRevisions: [1, 2]))
            }
        }
    }

    // MARK: - わざと壊した作り（陽性対照だけで使う）

    private enum BrokenPresentation {
        /// nil を 0 として出す
        static func percentNilAsZero(_ value: Double?) -> String {
            String(format: "%.1f%%", (value ?? 0) * 100)
        }

        /// 100 を掛け忘れる
        static func percentNotScaled(_ value: Double?) -> String {
            guard let value else { return "—" }
            return String(format: "%.1f%%", value)
        }

        /// 方式だけ見て、大きさを見ない
        static func rowsIgnoringSize(
            _ rows: [SkyLabPoCEvaluationRow], _ method: SkyLabPoCMethodKey, _: SkyLabPoCImageSize
        ) -> [SkyLabPoCEvaluationRow] {
            rows.filter { $0.method == method }
        }

        /// 重なりを除かない
        static func methodsWithoutDedup(_ rows: [SkyLabPoCEvaluationRow]) -> [SkyLabPoCMethodKey] {
            rows.map(\.method)
        }

        static func sizesWithoutDedup(_ rows: [SkyLabPoCEvaluationRow]) -> [SkyLabPoCImageSize] {
            rows.map(\.size)
        }

        /// 方式A だけを選んでも面積を測る
        static func selectionVisionOnlyKeepsCoverage(_ choice: SkyLabPoCChoice, _ measurable: [Int]) -> SkyLabPoCSelection {
            switch choice {
            case .all:
                SkyLabPoCSelection(visionRevisions: measurable, measuresCoverage: true)
            case let .visionOnly(revision):
                SkyLabPoCSelection(visionRevisions: [revision], measuresCoverage: true)
            case .coverageOnly:
                SkyLabPoCSelection(visionRevisions: [], measuresCoverage: true)
            }
        }

        /// 方式B だけの選びを落とす
        static func choicesMissingCoverageOnly(measurableRevisions: [Int]) -> [SkyLabPoCChoice] {
            [.all] + measurableRevisions.map { SkyLabPoCChoice.visionOnly(revision: $0) }
        }
    }
#endif
