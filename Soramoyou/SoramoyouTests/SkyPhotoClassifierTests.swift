//
//  SkyPhotoClassifierTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの判定（組み合わせの規則・部品と規則を組んだ判定・組み方）のテスト
//  （Kiro sky-photo-auto-album タスク 7.2）
//
//  - 本物の Vision と本物の空の領域の部品は呼ばない。部品・規則・Vision・空の領域の部品は、このファイルの偽物に替える
//    （方式Aはシミュレーターで誤った結果を返す報告があるため、本物は実機でだけ通す）
//  - どのテストにも「わざと壊した作りで赤になる」陽性対照を同じファイルに置く。
//    壊した作りはこのファイルの private な型にして、本体には入れない
//  - 名前に PositiveControl が付くテストが陽性対照（XCTExpectFailure で「失敗すること」を確かめる）
//  - 線の値は、門 6 で決めた値（屋内・書類 0.3・空の面積 0.05・空と保留のラベル 0.10）をこのファイルの見本として使う。
//    出荷版の値の置き場はタスク 7.3 の設定
//  - 2026-12-16 に規則が変わり（D15 の見直し・利用者の決定・タスク 17.7）、期待も変えた。
//    旧：空の面積が線以上なら空 → 新：空の面積と空・雲のラベルの両方が線以上のときだけ空（面積だけなら非該当）。
//    屋内・書類で外れる写真と、保留になる写真と、面積だけで決める端末の期待は変えていない
//  - 壊した規則（BrokenVerdictPolicy）は、本物の規則の写しを 1 点だけ壊したもの。規則を変えたら写しも直す。
//    写しが古いままだと、どの陽性対照も「古い規則だから赤」で通ってしまうので、壊さない写しが表に合うことも見る
//  - 0.3・0.10・0.05 は Float にすると大きい側に丸まるので、丸めの確かめはそれでは効かない。
//    丸めの確かめだけは、小さい側に丸まる 0.7 の線で行う
//  - 最後の節は、試作で測った振り分け（SkyLabPoCEvaluator.holdOutcome）との突き合わせ（DEBUG だけ）。
//    試作は門 6 の時の規則のまま残すので、今の規則との差が決めた所だけかを見る
//  - 見本のラベル名は読める語にする（ランダムに見える文字列は GitGuardian が止める）
//

import CoreGraphics
import CoreImage
import Foundation
import ImageIO
@testable import Soramoyou
import XCTest

final class SkyPhotoClassifierTests: XCTestCase {
    // MARK: - 見本

    /// 門 6 で決めた線（見本）。高信頼度の線はまだ無い
    private static let decided = SkyVerdictThresholds(exclusion: 0.3, coverage: 0.05, hold: 0.10, highConfidenceCoverage: nil)

    private static func combined(_ thresholds: SkyVerdictThresholds = decided) -> SkyCombinedVerdictPolicy {
        SkyCombinedVerdictPolicy(mode: .combined(visionRevision: 2), thresholds: thresholds, rulesVersion: 1)
    }

    private static func coverageOnly(_ thresholds: SkyVerdictThresholds = decided) -> SkyCombinedVerdictPolicy {
        SkyCombinedVerdictPolicy(mode: .coverageOnly, thresholds: thresholds, rulesVersion: 1)
    }

    private static func broken(
        _ flaw: PolicyFlaw, mode: SkyCombinedVerdictPolicy.Mode = .combined(visionRevision: 2),
        _ thresholds: SkyVerdictThresholds = decided, rulesVersion: Int = 1
    ) -> BrokenVerdictPolicy {
        BrokenVerdictPolicy(flaw: flaw, mode: mode, thresholds: thresholds, rulesVersion: rulesVersion)
    }

    private func makeImage() throws -> SkyClassificationImage {
        let space = CGColorSpaceCreateDeviceRGB()
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        let cgImage = try XCTUnwrap(context.makeImage())
        return SkyClassificationImage(cgImage: cgImage, orientation: .up, isDegraded: false)
    }

    private func indexSet(_ values: [Int]) -> IndexSet {
        var set = IndexSet()
        for value in values {
            set.insert(value)
        }
        return set
    }

    // MARK: - 規則の表の形

    private struct Row {
        let name: String
        let labels: [String: Float]
        let coverage: Double?
        let expected: SkyVerdict
    }

    /// 表と食い違った行の名前の一覧
    private func verdictMismatches(_ policy: any SkyVerdictPolicy, table: [Row]) -> [String] {
        table.filter { row in
            let signals = SkySignals(labelConfidences: row.labels, skyCoverage: row.coverage, maskConfidence: nil)
            return policy.classify(signals).verdict != row.expected
        }.map(\.name)
    }

    // MARK: - 1. 組み合わせの規則の表（D15）

    private static let combinedTable: [Row] = [
        Row(name: "屋内のラベルがちょうど線・面積も空のラベルも大きい→非該当", labels: ["indoor": 0.3, "sky": 0.9], coverage: 0.9, expected: .nonSky),
        Row(name: "書類のラベルが線を超え・空のラベルも高い→非該当", labels: ["document": 0.8, "blue_sky": 0.9], coverage: 0.6, expected: .nonSky),
        Row(name: "屋内のラベルが線の下・面積も空のラベルもちょうど線→空", labels: ["indoor": 0.29, "sky": 0.10], coverage: 0.05, expected: .sky),
        Row(name: "面積は大きい・空のラベルが線のすぐ下→非該当", labels: ["sky": Float(0.10).nextDown], coverage: 0.9, expected: .nonSky),
        Row(name: "面積は大きい・空のラベルが無い→非該当", labels: [:], coverage: 0.9, expected: .nonSky),
        Row(name: "面積が線の下・空のラベルがちょうど線→保留", labels: ["sky": 0.10], coverage: 0.0499, expected: .hold),
        Row(name: "面積が線の下・雲のラベルが線の下→非該当", labels: ["cloudy": 0.09], coverage: 0.0499, expected: .nonSky),
        Row(name: "空・雲のラベルはいちばん高いもので見る→空", labels: ["sky": 0.02, "cloudy": 0.12], coverage: 0.6, expected: .sky),
        Row(name: "空・雲のラベルはいちばん高いもので見る→保留", labels: ["sky": 0.02, "cloudy": 0.12], coverage: 0.0, expected: .hold),
        Row(name: "屋内の語の一部だけ当たるラベルは数えない→空", labels: ["bedroom": 0.9, "sky": 0.5], coverage: 0.6, expected: .sky),
        Row(name: "空の語の一部だけ当たるラベルは数えない→非該当", labels: ["skyscraper": 0.9], coverage: 0.6, expected: .nonSky),
        Row(name: "ラベルも面積も無い→非該当", labels: [:], coverage: nil, expected: .nonSky),
        Row(name: "面積が届かず空のラベルだけ→保留", labels: ["night_sky": 0.5], coverage: nil, expected: .hold),
    ]

    func testCombinedTableGivesExpectedVerdicts() {
        XCTAssertEqual(verdictMismatches(Self.combined(), table: Self.combinedTable), [])
    }

    /// 壊す前の写しが、今の規則の 4 つの表に合う（写しが古いと、下の陽性対照が何を壊しても赤になってしまうため）
    func testUnbrokenCopyMatchesCurrentRule() {
        XCTAssertEqual(verdictMismatches(Self.broken(.unbroken), table: Self.combinedTable), [])
        XCTAssertEqual(verdictMismatches(Self.broken(.unbroken, Self.roundingLines), table: Self.roundingTable), [])
        XCTAssertEqual(verdictMismatches(Self.broken(.unbroken, mode: .coverageOnly), table: Self.coverageOnlyTable), [])
        XCTAssertEqual(highConfidenceMismatches { Self.broken(.unbroken, mode: $0, $1) }, [])
    }

    /// 陽性対照：空・雲のラベルを見ずに面積だけで空にする作り（2026-12-16 より前の規則）では、
    /// 面積だけが届いた 3 行が「空」になって赤になる
    func testCombinedTablePositiveControlSkyWithoutLabelFails() {
        let mismatches = verdictMismatches(Self.broken(.skyWithoutLabel), table: Self.combinedTable)
        XCTAssertEqual(mismatches, [
            "面積は大きい・空のラベルが線のすぐ下→非該当",
            "面積は大きい・空のラベルが無い→非該当",
            "空の語の一部だけ当たるラベルは数えない→非該当",
        ])
        XCTExpectFailure("面積だけで空にする作りでは表の確かめが失敗するはず") {
            XCTAssertEqual(mismatches, [])
        }
    }

    /// 陽性対照：面積と空のラベルを屋内・書類より先に見る作りでは、1 行目が「空」になって赤になる
    func testCombinedTablePositiveControlCoverageBeforeExclusionFails() {
        let mismatches = verdictMismatches(Self.broken(.coverageBeforeExclusion), table: Self.combinedTable)
        XCTExpectFailure("面積を先に見る作りでは表の確かめが失敗するはず") {
            XCTAssertEqual(mismatches, [])
        }
    }

    /// 陽性対照：保留を出さない作りでは、保留の行が「非該当」になって赤になる
    func testCombinedTablePositiveControlNoHoldFails() {
        let mismatches = verdictMismatches(Self.broken(.noHold), table: Self.combinedTable)
        XCTExpectFailure("保留を出さない作りでは表の確かめが失敗するはず") {
            XCTAssertEqual(mismatches, [])
        }
    }

    /// 陽性対照：等しいときに線を満たさない作り（> で比べる）では、「ちょうど線」の行が外れて赤になる
    func testCombinedTablePositiveControlStrictLinesFails() {
        let mismatches = verdictMismatches(Self.broken(.strictLines), table: Self.combinedTable)
        XCTExpectFailure("> で比べる作りでは表の確かめが失敗するはず") {
            XCTAssertEqual(mismatches, [])
        }
    }

    /// 陽性対照：ラベルのいちばん低いもので見る作りでは、2 つのラベルの行が「非該当」になって赤になる
    func testCombinedTablePositiveControlLowestLabelFails() {
        let mismatches = verdictMismatches(Self.broken(.lowestLabel), table: Self.combinedTable)
        XCTExpectFailure("いちばん低いラベルで見る作りでは表の確かめが失敗するはず") {
            XCTAssertEqual(mismatches, [])
        }
    }

    // MARK: - 2. ラベルの線は Float に丸めて比べる

    /// 小さい側に丸まる 0.7 の線で作る（0.3 と 0.10 は大きい側に丸まるので、丸めの有無で結果が変わらない）
    private static let roundingLines = SkyVerdictThresholds(exclusion: 0.7, coverage: 0.05, hold: 0.7, highConfidenceCoverage: nil)

    private static let roundingTable: [Row] = [
        Row(name: "屋内のラベルが Float の 0.7・線 0.7→非該当", labels: ["indoor": 0.7, "sky": 0.9], coverage: 0.9, expected: .nonSky),
        Row(name: "空のラベルが Float の 0.7・線 0.7・面積は大きい→空", labels: ["sky": 0.7], coverage: 0.9, expected: .sky),
        Row(name: "空のラベルが Float の 0.7・線 0.7・面積は 0→保留", labels: ["sky": 0.7], coverage: 0.0, expected: .hold),
    ]

    func testLabelLinesAreRoundedToFloatBeforeComparing() {
        XCTAssertEqual(verdictMismatches(Self.combined(Self.roundingLines), table: Self.roundingTable), [])
    }

    /// 陽性対照：線を Double のまま比べる作りでは、Float の 0.7 が線に届かず 3 行とも赤になる
    func testRoundingPositiveControlNoFloatRoundingFails() {
        let mismatches = verdictMismatches(Self.broken(.noFloatRounding, Self.roundingLines), table: Self.roundingTable)
        XCTAssertEqual(mismatches, Self.roundingTable.map(\.name))
        XCTExpectFailure("丸めない作りでは「ちょうど 0.7」の確かめが失敗するはず") {
            XCTAssertEqual(mismatches, [])
        }
    }

    // MARK: - 3. 屋内・書類のラベルが無い端末は、空の面積だけで決める（保留も出さない・D15）

    private static let coverageOnlyTable: [Row] = [
        Row(name: "空のラベルが高くても面積が線の下→非該当（保留にしない）", labels: ["blue_sky": 0.9], coverage: 0.01, expected: .nonSky),
        Row(name: "屋内のラベルが届いても面積が線以上→空（外さない）", labels: ["indoor": 0.9], coverage: 0.5, expected: .sky),
        Row(name: "面積がちょうど線→空", labels: [:], coverage: 0.05, expected: .sky),
        Row(name: "面積が届かない→非該当", labels: [:], coverage: nil, expected: .nonSky),
    ]

    func testCoverageOnlyModeNeitherHoldsNorExcludes() {
        XCTAssertEqual(verdictMismatches(Self.coverageOnly(), table: Self.coverageOnlyTable), [])
    }

    /// 陽性対照：形を見ずにいつも組み合わせの規則を使う作りでは、1 行目が保留・2 行目と 3 行目が非該当になって赤になる
    func testCoverageOnlyPositiveControlIgnoringModeFails() {
        let mismatches = verdictMismatches(Self.broken(.ignoresMode, mode: .coverageOnly), table: Self.coverageOnlyTable)
        XCTExpectFailure("形を見ない作りでは面積だけの表の確かめが失敗するはず") {
            XCTAssertEqual(mismatches, [])
        }
    }

    // MARK: - 4. 版は実際に使った方式・revision・規則の版を書く（D13）

    /// 規則の版は 3 にする（既定に見えやすい 1 と取り違えないため）
    private func versionMismatches(_ makePolicy: (SkyCombinedVerdictPolicy.Mode) -> any SkyVerdictPolicy) -> [String] {
        var problems: [String] = []
        if makePolicy(.combined(visionRevision: 2)).version
            != SkyClassifierVersion(method: .combined, visionRevision: 2, rulesVersion: 3)
        {
            problems.append("組み合わせの版に方式・revision・規則の版がそろっていない")
        }
        if makePolicy(.coverageOnly).version != SkyClassifierVersion(method: .skyCoverage, visionRevision: nil, rulesVersion: 3) {
            problems.append("面積だけの版が「空の面積・revision なし」になっていない")
        }
        return problems
    }

    func testVersionNamesMethodRevisionAndRulesVersion() {
        let problems = versionMismatches { SkyCombinedVerdictPolicy(mode: $0, thresholds: Self.decided, rulesVersion: 3) }
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：組み合わせの版に revision を入れ忘れる作りでは赤になる
    func testVersionPositiveControlMissingRevisionFails() {
        let problems = versionMismatches { Self.broken(.versionWithoutRevision, mode: $0, rulesVersion: 3) }
        XCTExpectFailure("revision を入れ忘れる作りでは版の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
    }

    /// 陽性対照：面積だけの端末でも「組み合わせ」と書く作りでは赤になる
    func testVersionPositiveControlAlwaysCombinedFails() {
        let problems = versionMismatches { Self.broken(.versionAlwaysCombined, mode: $0, rulesVersion: 3) }
        XCTExpectFailure("いつも組み合わせと書く作りでは版の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
    }

    // MARK: - 5. 高信頼度は線が入るまで出さない（D17・タスク 18.3）

    /// 見本の線は 0.6（設計の値はタスク 18.3 で設定に入れる。ここでは線の有無と形だけを見る）
    private static let highLine = SkyVerdictThresholds(exclusion: 0.3, coverage: 0.05, hold: 0.10, highConfidenceCoverage: 0.6)

    private func highConfidenceMismatches(
        _ makePolicy: (SkyCombinedVerdictPolicy.Mode, SkyVerdictThresholds) -> any SkyVerdictPolicy
    ) -> [String] {
        typealias Case = (name: String, mode: SkyCombinedVerdictPolicy.Mode, lines: SkyVerdictThresholds,
                          labels: [String: Float], coverage: Double, expected: SkyClassification)
        let cases: [Case] = [
            ("線が無い間は面積が大きくても高信頼度にしない", .combined(visionRevision: 2), Self.decided, ["sky": 0.5], 0.9,
             SkyClassification(verdict: .sky, isHighConfidence: false)),
            ("線ちょうどの面積→高信頼度", .combined(visionRevision: 2), Self.highLine, ["sky": 0.5], 0.6,
             SkyClassification(verdict: .sky, isHighConfidence: true)),
            ("線の下の面積→空だが高信頼度でない", .combined(visionRevision: 2), Self.highLine, ["sky": 0.5], 0.59,
             SkyClassification(verdict: .sky, isHighConfidence: false)),
            ("屋内のラベルで外れた写真は高信頼度でない", .combined(visionRevision: 2), Self.highLine, ["indoor": 0.5, "sky": 0.5], 0.9,
             SkyClassification(verdict: .nonSky, isHighConfidence: false)),
            ("空のラベルが届かない写真は、面積が大きくても高信頼度でない", .combined(visionRevision: 2), Self.highLine, ["sky": 0.09], 0.9,
             SkyClassification(verdict: .nonSky, isHighConfidence: false)),
            ("面積だけの端末は高信頼度を出さない", .coverageOnly, Self.highLine, [:], 0.9,
             SkyClassification(verdict: .sky, isHighConfidence: false)),
        ]
        return cases.filter { item in
            let signals = SkySignals(labelConfidences: item.labels, skyCoverage: item.coverage, maskConfidence: nil)
            return makePolicy(item.mode, item.lines).classify(signals) != item.expected
        }.map(\.name)
    }

    func testHighConfidenceStaysOffUntilLineIsSet() {
        let mismatches = highConfidenceMismatches { SkyCombinedVerdictPolicy(mode: $0, thresholds: $1, rulesVersion: 1) }
        XCTAssertEqual(mismatches, [])
    }

    /// 陽性対照：線が無いと「高信頼度」にする作りでは、1 行目が赤になる
    func testHighConfidencePositiveControlWithoutLineFails() {
        let mismatches = highConfidenceMismatches { Self.broken(.highWithoutLine, mode: $0, $1) }
        XCTExpectFailure("線が無いのに高信頼度にする作りでは確かめが失敗するはず") {
            XCTAssertEqual(mismatches, [])
        }
    }

    /// 陽性対照：空・雲のラベルを見ない作りでは、ラベルが届かない写真まで高信頼度になって赤になる
    func testHighConfidencePositiveControlSkyWithoutLabelFails() {
        let mismatches = highConfidenceMismatches { Self.broken(.skyWithoutLabel, mode: $0, $1) }
        XCTAssertEqual(mismatches, ["空のラベルが届かない写真は、面積が大きくても高信頼度でない"])
        XCTExpectFailure("空・雲のラベルを見ない作りでは確かめが失敗するはず") {
            XCTAssertEqual(mismatches, [])
        }
    }

    /// 陽性対照：面積だけの端末でも高信頼度を出す作りでは、最後の行が赤になる
    func testHighConfidencePositiveControlInCoverageOnlyFails() {
        let mismatches = highConfidenceMismatches { Self.broken(.highInCoverageOnly, mode: $0, $1) }
        XCTExpectFailure("面積だけの端末で高信頼度を出す作りでは確かめが失敗するはず") {
            XCTAssertEqual(mismatches, [])
        }
    }

    // MARK: - 6. 部品と規則を組んだ判定：信号をまとめ、規則の版を添える（2.1・2.2）

    /// 偽物の規則の版と答え。既定に見えやすい値（組み合わせ・revision なし・版 1）と違う値にする
    /// （同じ値どうしの一致で緑に化けないように）
    private static let recordingVersion = SkyClassifierVersion(method: .coreML, visionRevision: 9, rulesVersion: 7)
    private static let recordingAnswer = SkyClassification(verdict: .hold, isHighConfidence: true)

    /// 4 つの部品。長辺のいちばん大きいものを 2 つ目に置く（先頭の長辺を使う作りと見分けるため）。
    /// 空のラベルは 2 つ目がいちばん高く、最後にいちばん低い値が来る（最後の値を使う作りと見分けるため）
    private func makeFourExtractors() -> [FakeExtractor] {
        [
            FakeExtractor(inputLongSide: 384, labels: ["sky": 0.2, "indoor": 0.1]),
            FakeExtractor(inputLongSide: 768, labels: ["sky": 0.4]),
            FakeExtractor(inputLongSide: 384, coverage: 0.01, maskConfidence: 0.8),
            FakeExtractor(inputLongSide: 256, labels: ["sky": 0.05], coverage: 0.7, maskConfidence: 0.2),
        ]
    }

    private static let expectedMerged = SkySignals(
        labelConfidences: ["sky": 0.4, "indoor": 0.1], skyCoverage: 0.01, maskConfidence: 0.8
    )

    private func composedMismatches(
        _ classifier: any SkyPhotoClassifying, extractors: [FakeExtractor], policy: RecordingPolicy
    ) async throws -> [String] {
        var problems: [String] = []
        let outcome = try await classifier.judge(makeImage())
        if outcome != .judged(Self.recordingAnswer, Self.recordingVersion) {
            problems.append("結果に規則の版が添えられていない")
        }
        if classifier.version != Self.recordingVersion {
            problems.append("判定の版が規則の版と違う")
        }
        if policy.received != [Self.expectedMerged] {
            problems.append("信号のまとめ方が違う")
        }
        if extractors.map(\.callCount) != [1, 1, 1, 1] {
            problems.append("部品を 1 回ずつ呼んでいない")
        }
        if classifier.inputLongSide != 768 {
            problems.append("長辺がいちばん大きい部品のものでない")
        }
        return problems
    }

    /// 縮小版しか無い写真は、区分はそのままで高信頼度にしない（自動追加に使わない）。元の大きさの写真は高信頼度のまま
    func testComposedNeverMarksDegradedImageHighConfidence() async throws {
        let high = SkyClassification(verdict: .sky, isHighConfidence: true)
        let classifier = ComposedSkyPhotoClassifier(
            extractors: makeFourExtractors(), policy: RecordingPolicy(version: Self.recordingVersion, answer: high)
        )
        let full = try makeImage()
        let degraded = SkyClassificationImage(cgImage: full.cgImage, orientation: full.orientation, isDegraded: true)

        let fromFull = try await classifier.classify(full)
        let fromDegraded = try await classifier.classify(degraded)

        XCTAssertEqual(fromFull, high)
        XCTAssertEqual(fromDegraded, SkyClassification(verdict: .sky, isHighConfidence: false))
    }

    func testComposedMergesSignalsAndAttachesPolicyVersion() async throws {
        let extractors = makeFourExtractors()
        let policy = RecordingPolicy(version: Self.recordingVersion, answer: Self.recordingAnswer)
        let classifier = ComposedSkyPhotoClassifier(extractors: extractors, policy: policy)
        let problems = try await composedMismatches(classifier, extractors: extractors, policy: policy)
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：版を添え忘れた作り（規則の版でなく決まった版を名乗る）では赤になる
    func testComposedPositiveControlForgettingVersionFails() async throws {
        let extractors = makeFourExtractors()
        let policy = RecordingPolicy(version: Self.recordingVersion, answer: Self.recordingAnswer)
        let broken = BrokenComposedClassifier(flaw: .forgetsVersion, extractors: extractors, policy: policy)
        let problems = try await composedMismatches(broken, extractors: extractors, policy: policy)
        XCTExpectFailure("版を添え忘れた作りでは確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
    }

    /// 陽性対照：後の部品の値で上書きする作りでは、まとめた信号が違って赤になる
    func testComposedPositiveControlLastValueWinsFails() async throws {
        let extractors = makeFourExtractors()
        let policy = RecordingPolicy(version: Self.recordingVersion, answer: Self.recordingAnswer)
        let broken = BrokenComposedClassifier(flaw: .lastValueWins, extractors: extractors, policy: policy)
        let problems = try await composedMismatches(broken, extractors: extractors, policy: policy)
        XCTExpectFailure("後の値で上書きする作りでは確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
    }

    /// 陽性対照：先頭の部品の長辺を使う作りでは、384 になって赤になる
    func testComposedPositiveControlFirstLongSideFails() async throws {
        let extractors = makeFourExtractors()
        let policy = RecordingPolicy(version: Self.recordingVersion, answer: Self.recordingAnswer)
        let broken = BrokenComposedClassifier(flaw: .firstLongSide, extractors: extractors, policy: policy)
        let problems = try await composedMismatches(broken, extractors: extractors, policy: policy)
        XCTExpectFailure("先頭の長辺を使う作りでは確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
    }

    // MARK: - 7. 部品のエラーはそのまま投げ、規則を呼ばない

    private func errorMismatches(_ classifier: any SkyPhotoClassifying, policy: RecordingPolicy) async throws -> [String] {
        var problems: [String] = []
        do {
            _ = try await classifier.judge(makeImage())
            problems.append("投げなかった")
        } catch let error as FakeError {
            if error != .boom { problems.append("違うエラーを投げた") }
        } catch {
            problems.append("違うエラーを投げた")
        }
        if !policy.received.isEmpty {
            problems.append("部品が失敗したのに規則を呼んだ")
        }
        return problems
    }

    private func makeFailingExtractors() -> [FakeExtractor] {
        [
            FakeExtractor(inputLongSide: 768, labels: ["sky": 0.4]),
            FakeExtractor(inputLongSide: 768, error: .boom),
            FakeExtractor(inputLongSide: 768, coverage: 0.6),
        ]
    }

    func testComposedRethrowsExtractorErrorWithoutCallingPolicy() async throws {
        let policy = RecordingPolicy(version: Self.recordingVersion, answer: Self.recordingAnswer)
        let classifier = ComposedSkyPhotoClassifier(extractors: makeFailingExtractors(), policy: policy)
        let problems = try await errorMismatches(classifier, policy: policy)
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：失敗した部品を飛ばして判定する作りでは赤になる
    func testComposedErrorPositiveControlSwallowingErrorFails() async throws {
        let policy = RecordingPolicy(version: Self.recordingVersion, answer: Self.recordingAnswer)
        let broken = BrokenComposedClassifier(flaw: .swallowsError, extractors: makeFailingExtractors(), policy: policy)
        let problems = try await errorMismatches(broken, policy: policy)
        XCTExpectFailure("エラーを飲む作りでは確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
    }

    // MARK: - 8. 組み方：屋内・書類のラベルがある端末は組み合わせ（Vision は 1 枚 1 回・語は合わせて選ぶ）

    private typealias MakeClassifier = (
        _ revision: Int, _ inputLongSide: Int, _ thresholds: SkyVerdictThresholds, _ rulesVersion: Int,
        _ vision: any SkyLabVisionClassifying, _ coverageProvider: any SkyMaskProviderProtocol
    ) throws -> ComposedSkyPhotoClassifier

    private static let realMake: MakeClassifier = { revision, inputLongSide, thresholds, rulesVersion, vision, provider in
        try SkyPhotoClassifierAssembly.make(
            revision: revision, inputLongSide: inputLongSide, thresholds: thresholds, rulesVersion: rulesVersion,
            vision: vision, coverageProvider: provider
        )
    }

    private static func brokenMake(_ flaw: AssemblyFlaw) -> MakeClassifier {
        { revision, inputLongSide, thresholds, rulesVersion, vision, provider in
            try BrokenAssembly.make(
                flaw: flaw, revision: revision, inputLongSide: inputLongSide, thresholds: thresholds,
                rulesVersion: rulesVersion, vision: vision, coverageProvider: provider
            )
        }
    }

    /// 端末のラベルの一覧に屋内・書類がある。1 枚の結果は「空 0.2・屋内 0.5・犬 0.9」、面積は 0.6
    private func combinedAssemblyMismatches(_ make: MakeClassifier) async throws -> [String] {
        let vision = FakeVision(
            supported: indexSet([1, 2]),
            identifiers: ["dog", "blue_sky", "indoor", "document", "skyscraper", "cloudy"],
            scores: [
                SkyLabLabelScore(identifier: "blue_sky", confidence: 0.2),
                SkyLabLabelScore(identifier: "indoor", confidence: 0.5),
                SkyLabLabelScore(identifier: "dog", confidence: 0.9),
            ]
        )
        let mask = FakeMaskProvider(coverage: 0.6, confidence: 0.9)
        let classifier = try make(2, 768, Self.decided, 3, vision, mask)
        let expectedVersion = SkyClassifierVersion(method: .combined, visionRevision: 2, rulesVersion: 3)

        var problems: [String] = []
        if classifier.version != expectedVersion {
            problems.append("版が組み合わせ・revision 2・規則の版 3 になっていない")
        }
        let outcome = try await classifier.judge(makeImage())
        if outcome != .judged(SkyClassification(verdict: .nonSky, isHighConfidence: false), expectedVersion) {
            problems.append("屋内のラベルで非該当になっていない")
        }
        if vision.classifyRevisions != [2] {
            problems.append("Vision を revision 2 で 1 回だけ呼んでいない")
        }
        if vision.identifierRevisions != [2] {
            problems.append("ラベルの一覧を revision 2 で 1 回だけ読んでいない")
        }
        if mask.callCount != 1 {
            problems.append("空の領域の部品を 1 回だけ呼んでいない")
        }
        if classifier.inputLongSide != 768 {
            problems.append("長辺が渡した値になっていない")
        }
        return problems
    }

    func testAssemblyCombinesWhenIndoorLabelsExist() async throws {
        let problems = try await combinedAssemblyMismatches(Self.realMake)
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：空・雲の語だけで Vision の部品を用意する作りでは、屋内のラベルが信号に届かず赤になる
    func testAssemblyPositiveControlSkyWordsOnlyFails() async throws {
        let problems = try await combinedAssemblyMismatches(Self.brokenMake(.skyWordsOnly))
        XCTExpectFailure("空・雲の語だけで用意する作りでは確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
    }

    /// 陽性対照：版の revision を部品と別の値（1 に固定）にする作りでは赤になる
    func testAssemblyPositiveControlVersionRevisionFixedFails() async throws {
        let problems = try await combinedAssemblyMismatches(Self.brokenMake(.versionRevisionFixedToOne))
        XCTExpectFailure("版の revision を固定する作りでは確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
    }

    // MARK: - 9. 組み方：屋内・書類のラベルが無い端末は面積だけ（Vision を組まない）

    /// 端末のラベルの一覧に屋内・書類が無い。1 枚の結果は「空 0.9」、面積は 0.01
    private func coverageOnlyAssemblyMismatches(_ make: MakeClassifier) async throws -> [String] {
        let vision = FakeVision(
            supported: indexSet([1, 2]),
            identifiers: ["dog", "blue_sky", "cloudy"],
            scores: [SkyLabLabelScore(identifier: "blue_sky", confidence: 0.9)]
        )
        let mask = FakeMaskProvider(coverage: 0.01, confidence: 0.9)
        let classifier = try make(2, 768, Self.decided, 3, vision, mask)
        let expectedVersion = SkyClassifierVersion(method: .skyCoverage, visionRevision: nil, rulesVersion: 3)

        var problems: [String] = []
        if classifier.version != expectedVersion {
            problems.append("版が「空の面積・revision なし」になっていない")
        }
        let outcome = try await classifier.judge(makeImage())
        if outcome != .judged(SkyClassification(verdict: .nonSky, isHighConfidence: false), expectedVersion) {
            problems.append("空のラベルで保留にしている")
        }
        if !vision.classifyRevisions.isEmpty {
            problems.append("使わない Vision の分類を呼んだ")
        }
        if vision.identifierRevisions != [2] {
            problems.append("ラベルの一覧を revision 2 で 1 回だけ読んでいない")
        }
        if classifier.inputLongSide != 768 {
            problems.append("長辺が渡した値になっていない")
        }
        return problems
    }

    func testAssemblyFallsBackToCoverageOnlyWithoutIndoorLabels() async throws {
        let problems = try await coverageOnlyAssemblyMismatches(Self.realMake)
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：屋内・書類のラベルが無くてもいつも組み合わせにする作りでは、保留が出て赤になる
    func testAssemblyPositiveControlAlwaysCombinedFails() async throws {
        let problems = try await coverageOnlyAssemblyMismatches(Self.brokenMake(.alwaysCombined))
        XCTExpectFailure("いつも組み合わせにする作りでは確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
    }

    // MARK: - 10. 組み方：使えない revision は黙って面積だけにせず、そのまま投げる

    private func unsupportedMismatches(_ make: MakeClassifier) -> [String] {
        let vision = FakeVision(supported: indexSet([1]), identifiers: ["blue_sky", "indoor"])
        let mask = FakeMaskProvider(coverage: 0.6, confidence: 0.9)
        var problems: [String] = []
        do {
            _ = try make(2, 768, Self.decided, 3, vision, mask)
            problems.append("投げなかった")
        } catch let error as SkyLabVisionError {
            if error != .revisionUnsupported(2) { problems.append("違うエラーを投げた") }
        } catch {
            problems.append("違うエラーを投げた")
        }
        if !vision.identifierRevisions.isEmpty {
            problems.append("使えない revision でラベルの一覧を読んだ")
        }
        return problems
    }

    func testAssemblyRethrowsUnsupportedRevision() {
        XCTAssertEqual(unsupportedMismatches(Self.realMake), [])
    }

    /// 陽性対照：用意の失敗を飲んで面積だけにする作りでは、投げずに赤になる
    func testAssemblyPositiveControlSwallowingPrepareErrorFails() {
        let problems = unsupportedMismatches(Self.brokenMake(.swallowsPrepareError))
        XCTExpectFailure("用意の失敗を飲む作りでは確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
    }
}

// MARK: - 11. 試作で測った振り分けとの突き合わせ（DEBUG だけ）

#if DEBUG
    extension SkyPhotoClassifierTests {
        /// 組の名前（「屋内0.29・面積0.5・空なし」の形）
        private static func pocCaseName(indoor: Float?, coverage: Double?, sky: Float?) -> String {
            "屋内\(indoor.map { "\($0)" } ?? "なし")・面積\(coverage.map { "\($0)" } ?? "なし")・空\(sky.map { "\($0)" } ?? "なし")"
        }

        /// 門 6 の数字を出した試作の振り分け（SkyLabPoCEvaluator.holdOutcome）と、出荷版の規則の区分が
        /// 食い違う組を、「組の名前：試作の区分→規則の区分」で返す。屋内 3 通り × 面積 5 通り × 空のラベル 4 通り＝60 組。
        /// 試作の「外れた」と「残り」は非該当、「空」は空、「保留」は保留に当たる。
        /// これは突き合わせで、規則の正しさの陽性対照は上の節にある
        private func pocDifferences(_ policy: any SkyVerdictPolicy) -> [String] {
            let plan = SkyLabPoCEvaluationPlan(
                measuredVisionRevisions: [2], visionRevisionsWithSkyLabels: [2], combinedRevisions: [2],
                measuresCoverage: true,
                skyMatcher: .poCDefault, exclusionMatcher: SkyLabPoCConfiguration.defaultExclusionMatcher,
                thresholds: SkyLabPoCEvaluator.defaultThresholds,
                exclusionThresholds: SkyLabPoCEvaluator.defaultExclusionThresholds
            )
            let holdPlan = SkyLabPoCEvaluator.defaultHoldPlan
            let size = SkyLabPoCImageSize(longSide: 768, acceptsDegraded: false)

            var differences: [String] = []
            for indoor in [nil, 0.29, 0.3] as [Float?] {
                // 面積は、今の出荷版の線 0.50（2026-12-17 の見直し・D15）の両側を通る
                for coverage in [nil, 0.0, 0.4999, 0.5, 0.9] as [Double?] {
                    for sky in [nil, 0.09, 0.10, 0.9] as [Float?] {
                        var labels: [String: Float] = [:]
                        if let indoor { labels["indoor"] = indoor }
                        if let sky { labels["blue_sky"] = sky }
                        let sample = SkyLabPoCSample(truth: .noSky, size: size, visionLabels: [2: labels], skyCoverage: coverage)
                        let poc = SkyLabPoCEvaluator.holdOutcome(
                            sample, revision: 2, holdThreshold: Self.pocLines.hold, plan: plan, holdPlan: holdPlan
                        )
                        let pocVerdict: SkyVerdict = switch poc {
                        case .excluded, .rest: .nonSky
                        case .sky: .sky
                        case .held: .hold
                        }
                        let signals = SkySignals(labelConfidences: labels, skyCoverage: coverage, maskConfidence: nil)
                        let verdict = policy.classify(signals).verdict
                        if verdict != pocVerdict {
                            let name = Self.pocCaseName(indoor: indoor, coverage: coverage, sky: sky)
                            differences.append("\(name)：\(pocVerdict.rawValue)→\(verdict.rawValue)")
                        }
                    }
                }
            }
            return differences
        }

        /// 決めた差（2026-12-16 の見直し・D15）：屋内・書類で外れず、面積が届き、空・雲のラベルが届かない組だけが、
        /// 試作では空・今の規則では非該当になる。屋内 2 通り × 面積 2 通り × 空のラベル 2 通り＝8 組
        private static var decidedPoCDifferences: [String] {
            var names: [String] = []
            for indoor in [nil, 0.29] as [Float?] {
                for coverage in [0.5, 0.9] as [Double?] {
                    for sky in [nil, 0.09] as [Float?] {
                        names.append("\(pocCaseName(indoor: indoor, coverage: coverage, sky: sky))：sky→nonSky")
                    }
                }
            }
            return names
        }

        /// 線は、試作の保留の計画と同じく出荷版の設定から取る（タスク 7.3 で試作の定数を消した）
        private static var pocLines: SkyVerdictThresholds {
            SkyAlbumConfiguration.current.classifier.thresholds
        }

        /// 60 組のうち、試作と違うのは決めた 8 組だけ（残りの 52 組は、門 6 で測った振り分けと同じ）
        func testPolicyDiffersFromPoCHoldOutcomeOnlyInDecidedCases() {
            let policy = SkyCombinedVerdictPolicy(mode: .combined(visionRevision: 2), thresholds: Self.pocLines, rulesVersion: 1)
            XCTAssertEqual(Self.decidedPoCDifferences.count, 8)
            XCTAssertEqual(pocDifferences(policy), Self.decidedPoCDifferences)
        }

        /// 陽性対照：面積と空のラベルを屋内・書類より先に見る作りでは、決めた差のほかにも食い違って赤になる
        /// （突き合わせが「何を渡しても同じ」になっていないことの確かめ）
        func testPoCDifferencesPositiveControlCoverageBeforeExclusionFails() {
            let differences = pocDifferences(Self.broken(.coverageBeforeExclusion, Self.pocLines))
            XCTExpectFailure("屋内・書類を後で見る作りでは突き合わせが失敗するはず") {
                XCTAssertEqual(differences, Self.decidedPoCDifferences)
            }
        }

        /// 陽性対照：面積だけで空にする作り（2026-12-16 より前の規則）は試作とすべて同じなので、決めた差が出ずに赤になる
        func testPoCDifferencesPositiveControlSkyWithoutLabelFails() {
            let differences = pocDifferences(Self.broken(.skyWithoutLabel, Self.pocLines))
            XCTAssertEqual(differences, [])
            XCTExpectFailure("面積だけで空にする作りでは突き合わせが失敗するはず") {
                XCTAssertEqual(differences, Self.decidedPoCDifferences)
            }
        }
    }
#endif

// MARK: - 偽物と壊した作り（このファイルの中だけ）

private enum FakeError: Error, Equatable {
    case boom
}

/// 決まった信号を返し、呼ばれた回数を数える偽物の部品
private final class FakeExtractor: SkySignalExtracting, @unchecked Sendable {
    private let lock = NSLock()
    let inputLongSide: Int
    private let result: SkySignals
    private let error: FakeError?
    private var count = 0

    init(
        inputLongSide: Int, labels: [String: Float] = [:], coverage: Double? = nil,
        maskConfidence: Double? = nil, error: FakeError? = nil
    ) {
        self.inputLongSide = inputLongSide
        result = SkySignals(labelConfidences: labels, skyCoverage: coverage, maskConfidence: maskConfidence)
        self.error = error
    }

    var callCount: Int { lock.withLock { count } }

    func signals(for _: SkyClassificationImage) async throws -> SkySignals {
        lock.withLock { count += 1 }
        if let error { throw error }
        return result
    }
}

/// 受け取った信号を記録し、決まった答えを返す偽物の規則
private final class RecordingPolicy: SkyVerdictPolicy, @unchecked Sendable {
    private let lock = NSLock()
    let version: SkyClassifierVersion
    private let answer: SkyClassification
    private var recorded: [SkySignals] = []

    init(version: SkyClassifierVersion, answer: SkyClassification) {
        self.version = version
        self.answer = answer
    }

    var received: [SkySignals] { lock.withLock { recorded } }

    func classify(_ signals: SkySignals) -> SkyClassification {
        lock.withLock { recorded.append(signals) }
        return answer
    }
}

/// 呼ばれた revision を記録する偽物の Vision
private final class FakeVision: SkyLabVisionClassifying, @unchecked Sendable {
    private let lock = NSLock()
    private let supported: IndexSet
    private let identifiers: [String]
    private let scores: [SkyLabLabelScore]
    private var recordedIdentifierRevisions: [Int] = []
    private var recordedClassifyRevisions: [Int] = []

    init(supported: IndexSet, identifiers: [String], scores: [SkyLabLabelScore] = []) {
        self.supported = supported
        self.identifiers = identifiers
        self.scores = scores
    }

    var identifierRevisions: [Int] { lock.withLock { recordedIdentifierRevisions } }
    var classifyRevisions: [Int] { lock.withLock { recordedClassifyRevisions } }

    func supportedRevisions() -> IndexSet { supported }

    func supportedIdentifiers(revision: Int) throws -> [String] {
        lock.withLock { recordedIdentifierRevisions.append(revision) }
        return identifiers
    }

    func classify(_: SkyClassificationImage, revision: Int) throws -> [SkyLabLabelScore] {
        lock.withLock { recordedClassifyRevisions.append(revision) }
        return scores
    }
}

/// 決まった面積を返し、呼ばれた回数を数える偽物の空の領域の部品
private final class FakeMaskProvider: SkyMaskProviderProtocol, @unchecked Sendable {
    private let lock = NSLock()
    private let coverage: Double
    private let confidence: Double
    private var count = 0

    init(coverage: Double, confidence: Double) {
        self.coverage = coverage
        self.confidence = confidence
    }

    var callCount: Int { lock.withLock { count } }

    func makeSkyMask(for image: CIImage, quality _: SkyMaskQuality) async throws -> SkyMask {
        lock.withLock { count += 1 }
        // マスクの中身は部品が使わないので、受け取った画像をそのまま入れる
        return SkyMask(mask: image, skyCoverage: coverage, confidence: confidence)
    }
}

/// 規則の壊し方（陽性対照用）。どれも本物と 1 点だけ違う
private enum PolicyFlaw {
    /// 壊さない（この写しが今の規則と同じかの確かめだけに使う）
    case unbroken
    /// 空・雲のラベルを見ず、面積だけで空にする（2026-12-16 より前の規則）
    case skyWithoutLabel
    /// 面積と空・雲のラベルを、屋内・書類より先に見る
    case coverageBeforeExclusion
    /// 保留を出さない
    case noHold
    /// 等しいときに線を満たさない（> で比べる）
    case strictLines
    /// ラベルのいちばん低いもので見る
    case lowestLabel
    /// ラベルの線を Float に丸めない
    case noFloatRounding
    /// 形を見ず、いつも組み合わせの規則を使う
    case ignoresMode
    /// 組み合わせの版に revision を入れない
    case versionWithoutRevision
    /// 面積だけの形でも版に「組み合わせ」と書く
    case versionAlwaysCombined
    /// 高信頼度の線が無いと高信頼度にする
    case highWithoutLine
    /// 面積だけの形でも高信頼度を出す
    case highInCoverageOnly
}

/// 壊した規則（陽性対照用）
private struct BrokenVerdictPolicy: SkyVerdictPolicy {
    let flaw: PolicyFlaw
    let mode: SkyCombinedVerdictPolicy.Mode
    let thresholds: SkyVerdictThresholds
    let rulesVersion: Int

    var version: SkyClassifierVersion {
        switch mode {
        case let .combined(revision):
            SkyClassifierVersion(
                method: .combined, visionRevision: flaw == .versionWithoutRevision ? nil : revision, rulesVersion: rulesVersion
            )
        case .coverageOnly:
            SkyClassifierVersion(
                method: flaw == .versionAlwaysCombined ? .combined : .skyCoverage, visionRevision: nil, rulesVersion: rulesVersion
            )
        }
    }

    func classify(_ signals: SkySignals) -> SkyClassification {
        let coverage = signals.skyCoverage ?? 0
        let line: (Double) -> Double = flaw == .noFloatRounding ? { $0 } : { Double(Float($0)) }
        let meets: (Double, Double) -> Bool = flaw == .strictLines ? { $0 > $1 } : { $0 >= $1 }
        let pick: (VisionSkyLabelMatcher) -> Double = { matcher in
            let values = signals.labelConfidences.filter { matcher.matches($0.key) }.map { Double($0.value) }
            return (flaw == .lowestLabel ? values.min() : values.max()) ?? 0
        }
        let usesCombinedRule: Bool = switch mode {
        case .combined: true
        case .coverageOnly: flaw == .ignoresMode
        }
        let nonSky = SkyClassification(verdict: .nonSky, isHighConfidence: false)

        guard usesCombinedRule else {
            guard meets(coverage, thresholds.coverage) else { return nonSky }
            let isHigh = flaw == .highInCoverageOnly ? (thresholds.highConfidenceCoverage.map { coverage >= $0 } ?? false) : false
            return SkyClassification(verdict: .sky, isHighConfidence: isHigh)
        }

        let excluded = meets(pick(.indoorDocument), line(thresholds.exclusion))
        let labelReached = meets(pick(.skyCloud), line(thresholds.hold))
        // 空は、面積と空・雲のラベルの両方が届いたときだけ（D15 の 2026-12-16 の見直し）
        let isSky = meets(coverage, thresholds.coverage) && (labelReached || flaw == .skyWithoutLabel)
        let isHigh = thresholds.highConfidenceCoverage.map { coverage >= $0 } ?? (flaw == .highWithoutLine)
        let sky = SkyClassification(verdict: .sky, isHighConfidence: isHigh)
        if flaw == .coverageBeforeExclusion {
            if isSky { return sky }
            if excluded { return nonSky }
        } else {
            if excluded { return nonSky }
            if isSky { return sky }
        }
        if flaw != .noHold, labelReached {
            return SkyClassification(verdict: .hold, isHighConfidence: false)
        }
        return nonSky
    }
}

/// 組んだ判定の壊し方（陽性対照用）
private enum ComposedFlaw {
    /// 規則の版でなく、決まった版を名乗る（版を添え忘れる）
    case forgetsVersion
    /// 後の部品の値で上書きする
    case lastValueWins
    /// 先頭の部品の長辺を使う
    case firstLongSide
    /// 失敗した部品を飛ばして判定する
    case swallowsError
}

/// 壊した組んだ判定（陽性対照用）
private struct BrokenComposedClassifier: SkyPhotoClassifying {
    let flaw: ComposedFlaw
    let extractors: [any SkySignalExtracting]
    let policy: any SkyVerdictPolicy

    var version: SkyClassifierVersion {
        flaw == .forgetsVersion ? SkyClassifierVersion(method: .combined, visionRevision: nil, rulesVersion: 1) : policy.version
    }

    var inputLongSide: Int {
        flaw == .firstLongSide ? (extractors.first?.inputLongSide ?? 0) : (extractors.map(\.inputLongSide).max() ?? 0)
    }

    func classify(_ image: SkyClassificationImage) async throws -> SkyClassification {
        var merged = SkySignals(labelConfidences: [:], skyCoverage: nil, maskConfidence: nil)
        for extractor in extractors {
            let signals: SkySignals
            do {
                signals = try await extractor.signals(for: image)
            } catch {
                if flaw == .swallowsError { continue }
                throw error
            }
            if flaw == .lastValueWins {
                merged.labelConfidences.merge(signals.labelConfidences) { _, new in new }
                if let coverage = signals.skyCoverage { merged.skyCoverage = coverage }
                if let confidence = signals.maskConfidence { merged.maskConfidence = confidence }
            } else {
                merged.labelConfidences.merge(signals.labelConfidences) { max($0, $1) }
                if merged.skyCoverage == nil { merged.skyCoverage = signals.skyCoverage }
                if merged.maskConfidence == nil { merged.maskConfidence = signals.maskConfidence }
            }
        }
        return policy.classify(merged)
    }
}

/// 組み方の壊し方（陽性対照用）
private enum AssemblyFlaw {
    /// 空・雲の語だけで Vision の部品を用意する
    case skyWordsOnly
    /// 版の revision を部品と別の値（1）にする
    case versionRevisionFixedToOne
    /// 屋内・書類のラベルが無くても、いつも組み合わせにする
    case alwaysCombined
    /// 用意の失敗を飲んで面積だけにする
    case swallowsPrepareError
}

/// 壊した組み方（陽性対照用）
private enum BrokenAssembly {
    static func make(
        flaw: AssemblyFlaw, revision: Int, inputLongSide: Int, thresholds: SkyVerdictThresholds, rulesVersion: Int,
        vision: any SkyLabVisionClassifying, coverageProvider: any SkyMaskProviderProtocol
    ) throws -> ComposedSkyPhotoClassifier {
        let coverage = SkyCoverageSignalExtractor(inputLongSide: inputLongSide, provider: coverageProvider)
        let coverageOnly = ComposedSkyPhotoClassifier(
            extractors: [coverage],
            policy: SkyCombinedVerdictPolicy(mode: .coverageOnly, thresholds: thresholds, rulesVersion: rulesVersion)
        )
        let matcher = flaw == .skyWordsOnly
            ? VisionSkyLabelMatcher.skyCloud
            : VisionSkyLabelMatcher(
                exactTokens: VisionSkyLabelMatcher.skyCloud.exactTokens.union(VisionSkyLabelMatcher.indoorDocument.exactTokens)
            )
        let setup: VisionLabelSetup
        do {
            setup = try VisionLabelSignalExtractor.prepare(
                revision: revision, inputLongSide: inputLongSide, matcher: matcher, vision: vision
            )
        } catch {
            if flaw == .swallowsPrepareError { return coverageOnly }
            throw error
        }
        guard case let .ready(labels) = setup else { return coverageOnly }
        let hasIndoor = labels.catalog.skyCloudIdentifiers.contains { VisionSkyLabelMatcher.indoorDocument.matches($0) }
        guard hasIndoor || flaw == .alwaysCombined else { return coverageOnly }
        let versionRevision = flaw == .versionRevisionFixedToOne ? 1 : labels.revision
        return ComposedSkyPhotoClassifier(
            extractors: [labels, coverage],
            policy: SkyCombinedVerdictPolicy(
                mode: .combined(visionRevision: versionRevision), thresholds: thresholds, rulesVersion: rulesVersion
            )
        )
    }
}
