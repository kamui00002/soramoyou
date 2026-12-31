//
//  SkyAlbumConfigurationTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの設定の値のテスト（Kiro sky-photo-auto-album タスク 7.3・18.3）
//
//  - 決めた値の表・OS ごとの revision・設定の値が判定の組み方まで届くか・自動追加のトグルを出す条件
//    （タスク 18.3）、の 4 つを見る
//  - どのテストにも「わざと壊した作りで赤になる」陽性対照を同じファイルに置く。
//    名前に PositiveControl が付くテストが陽性対照（XCTExpectFailure で「失敗すること」を確かめる）
//  - このファイルの数字（0.3・0.50・0.10・0.70・768 など）は答え合わせの見本で、設定の値の写しではない
//  - 本物の Vision と本物の空の領域の部品は呼ばない（このファイルの偽物に替える）
//  - 見本のラベル名は読める語にする（ランダムに見える文字列は GitGuardian が止める）
//

import CoreGraphics
import CoreImage
import Foundation
@testable import Soramoyou
import Vision
import XCTest

final class SkyAlbumConfigurationTests: XCTestCase {
    // MARK: - 1. 決めた値の表

    /// 決めた値の答え（iOS 17 以上の端末）。
    /// D1〜D3・D19（範囲）・D13〜D15（判定）・D14・D15（進め方）・D22 と 8.2（名前）・
    /// 11.2・11.11・D17（自動追加の線と確認の表示・タスク 18.3）
    private func decidedMismatches(_ configuration: SkyAlbumConfiguration) -> [String] {
        var problems: [String] = []
        let classifier = configuration.classifier
        if classifier.visionRevision != 2 { problems.append("revision が 2 でない") }
        if classifier.inputLongSide != 768 { problems.append("長辺が 768 でない") }
        if classifier.thresholds.exclusion != 0.3 { problems.append("屋内・書類の線が 0.3 でない") }
        // 2026-12-17 の見直し（D15）で 0.05 から 0.50 に上げた（空の範囲が画面の半分以上の写真だけを空にする）
        if classifier.thresholds.coverage != 0.50 { problems.append("空の面積の線が 0.50 でない") }
        if classifier.thresholds.hold != 0.10 { problems.append("保留の線が 0.10 でない") }
        // 2026-12-23 の決定（D17・タスク 18.3）で nil から 0.70 に入れた（空の面積が画面の 10 分の 7 以上の空を高信頼度にする）
        if classifier.thresholds.highConfidenceCoverage != 0.70 { problems.append("高信頼度の線が 0.70 でない") }
        // 2026-12-16 の規則の見直し（D15）で 1 から 2、2026-12-17 の空の面積の線の見直し（D15）で 2 から 3、
        // 2026-12-23 に高信頼度の線を入れて（D17・タスク 18.3）3 から 4 に上げた
        if classifier.rulesVersion != 4 { problems.append("規則の版が 4 でない") }

        let scope = configuration.scanScope
        if !scope.includesLivePhotos { problems.append("Live Photo を入れていない") }
        if !scope.excludesScreenshots { problems.append("スクリーンショットを外していない") }
        if scope.createdOnOrAfter != nil { problems.append("期間の上限がある") }
        if scope.maximumCount != nil { problems.append("枚数の上限がある") }
        if scope.includesHiddenPhotos { problems.append("非表示の写真を入れている") }
        if scope.includesComputerSyncedPhotos { problems.append("パソコンから同期した写真を入れている") }
        if scope.includesNonRepresentativeBurstPhotos { problems.append("バーストの残りを入れている") }

        let policy = configuration.scanPolicy
        if policy.maxConcurrent != 1 { problems.append("同時に判定する数が 1 でない") }
        if policy.commitEvery != 100 { problems.append("保存のまとめが 100 枚ごとでない") }
        if !policy.acceptsDegraded { problems.append("縮小版で判定しない") }

        // 縦棒は全角（U+FF5C）。半角の「|」と取り違えないよう、答えは番号で書く
        if configuration.albumTitle != "そらもよう\u{FF5C}空" { problems.append("アルバムの名前が違う") }
        // 2026-12-23 にタスク 5.2 の結果（OS の確認は片付けでだけ出た）を入れた（D17・タスク 18.3）
        if configuration.addShowsSystemConfirmation != false { problems.append("確認の表示の結果が「出ない」でない") }
        if configuration.highConfidenceThreshold != 0.70 { problems.append("自動追加の線が 0.70 でない") }
        return problems
    }

    func testDecidedValuesMatchDecisions() {
        XCTAssertEqual(decidedMismatches(.decided(runsIOS17OrLater: true)), [])
    }

    /// 陽性対照：値を 1 つずつ変えた設定では、どれも食い違いが出る（表が全部の値を見ていることの確かめ）
    func testDecidedValuesPositiveControlEachChangedValueFails() {
        let mutations: [(String, (inout SkyAlbumConfiguration) -> Void)] = [
            ("revision を 1 に", { $0.classifier.visionRevision = 1 }),
            ("長辺を 384 に", { $0.classifier.inputLongSide = 384 }),
            ("屋内・書類の線を 0.5 に", { $0.classifier.thresholds.exclusion = 0.5 }),
            ("空の面積の線を 0.25 に", { $0.classifier.thresholds.coverage = 0.25 }),
            ("空の面積の線を 0.05（12-17 の見直しの前の線）に", { $0.classifier.thresholds.coverage = 0.05 }),
            ("保留の線を 0.05 に", { $0.classifier.thresholds.hold = 0.05 }),
            ("高信頼度の線を 0.25（12-23 の決め直しの前の線）に", { $0.classifier.thresholds.highConfidenceCoverage = 0.25 }),
            ("高信頼度の線を nil（12-23 の前）に", { $0.classifier.thresholds.highConfidenceCoverage = nil }),
            ("高信頼度の線を 0.50（空の面積の線と同じ）に", { $0.classifier.thresholds.highConfidenceCoverage = 0.50 }),
            ("規則の版を 1（12-16 の見直しの前の版）に", { $0.classifier.rulesVersion = 1 }),
            ("規則の版を 2（12-17 の見直しの前の版）に", { $0.classifier.rulesVersion = 2 }),
            ("規則の版を 3（12-23 の高信頼度の線の前の版）に", { $0.classifier.rulesVersion = 3 }),
            ("Live Photo を外す", { $0.scanScope.includesLivePhotos = false }),
            ("スクリーンショットを入れる", { $0.scanScope.excludesScreenshots = false }),
            ("期間の上限を付ける", { $0.scanScope.createdOnOrAfter = Date(timeIntervalSince1970: 0) }),
            ("枚数の上限を付ける", { $0.scanScope.maximumCount = 1000 }),
            ("非表示を入れる", { $0.scanScope.includesHiddenPhotos = true }),
            ("同期した写真を入れる", { $0.scanScope.includesComputerSyncedPhotos = true }),
            ("バーストの残りを入れる", { $0.scanScope.includesNonRepresentativeBurstPhotos = true }),
            ("同時に 2 枚", { $0.scanPolicy.maxConcurrent = 2 }),
            ("50 枚ごとに保存", { $0.scanPolicy.commitEvery = 50 }),
            ("縮小版で判定しない", { $0.scanPolicy.acceptsDegraded = false }),
            ("名前の縦棒を半角に", { $0.albumTitle = "そらもよう|空" }),
            // 12-23 からは「出ない」（false）が決めた値なので、「出る」と「まだ分からない」の 2 つで崩す
            ("確認の表示を「出る」に", { $0.addShowsSystemConfirmation = true }),
            ("確認の表示を「まだ分からない」（nil）に", { $0.addShowsSystemConfirmation = nil }),
        ]
        for (name, mutate) in mutations {
            var configuration = SkyAlbumConfiguration.decided(runsIOS17OrLater: true)
            mutate(&configuration)
            let problems = decidedMismatches(configuration)
            XCTExpectFailure("\(name)の設定では表の確かめが失敗するはず") {
                XCTAssertEqual(problems, [])
            }
        }
    }

    // MARK: - 2. OS ごとの revision（D13）

    /// 選び方（OS が iOS 17 以上か → revision）を、Vision の定数と突き合わせる。
    /// iOS 16 の側は引数で通す（iOS 16 の端末では流していない）
    private func revisionMismatches(_ choose: (Bool) -> Int) -> [String] {
        var problems: [String] = []
        if choose(false) != VNClassifyImageRequestRevision1 {
            problems.append("iOS 16 で Revision1 になっていない")
        }
        if #available(iOS 17.0, *) {
            if choose(true) != VNClassifyImageRequestRevision2 {
                problems.append("iOS 17 以上で Revision2 になっていない")
            }
        } else {
            problems.append("この OS では Revision2 の定数を読めない（確かめられない）")
        }
        return problems
    }

    /// 設定の値の作り方を通して選ぶ（選び方の関数だけでなく、設定への配線も見る）
    private static let realChoose: (Bool) -> Int = { runsIOS17OrLater in
        SkyAlbumConfiguration.decided(runsIOS17OrLater: runsIOS17OrLater).classifier.visionRevision
    }

    func testVisionRevisionFollowsOSAndMatchesVisionConstants() {
        XCTAssertEqual(revisionMismatches(Self.realChoose), [])
    }

    /// 陽性対照：いつも新しい revision を選ぶ作り（端末の最新に任せる）では、iOS 16 の側で赤になる
    func testVisionRevisionPositiveControlAlwaysNewestFails() {
        let problems = revisionMismatches { _ in 2 }
        XCTExpectFailure("いつも 2 を選ぶ作りでは確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
    }

    /// 陽性対照：OS の分岐を逆にした作りでは赤になる
    func testVisionRevisionPositiveControlSwappedFails() {
        let problems = revisionMismatches { $0 ? 1 : 2 }
        XCTExpectFailure("分岐を逆にした作りでは確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
    }

    /// iOS 16 の設定は revision だけが違い、ほかの値は iOS 17 以上と同じ
    func testIOS16ConfigurationDiffersOnlyInRevision() {
        var configuration = SkyAlbumConfiguration.decided(runsIOS17OrLater: false)
        XCTAssertEqual(configuration.classifier.visionRevision, 1)
        configuration.classifier.visionRevision = 2
        XCTAssertEqual(configuration, .decided(runsIOS17OrLater: true))
    }

    /// この端末（シミュレーターは iOS 27）の設定は、iOS 17 以上の値になる。
    /// iOS 16 の端末で current が Revision1 を選ぶことは、この端末では通せない
    func testCurrentUsesValuesForRunningOS() throws {
        guard #available(iOS 17.0, *) else {
            throw XCTSkip("iOS 17 以上の端末でだけ確かめる")
        }
        XCTAssertEqual(SkyAlbumConfiguration.current, .decided(runsIOS17OrLater: true))
    }

    /// 陽性対照：iOS 16 の値と比べると赤になる（上の比較が revision を見分けていることの確かめ）
    func testCurrentPositiveControlIOS16ValuesFails() throws {
        guard #available(iOS 17.0, *) else {
            throw XCTSkip("iOS 17 以上の端末でだけ確かめる")
        }
        XCTExpectFailure("iOS 16 の値とは一致しないはず") {
            XCTAssertEqual(SkyAlbumConfiguration.current, .decided(runsIOS17OrLater: false))
        }
    }

    // MARK: - 3. 設定の値が判定の組み方まで届くか

    private struct Case {
        let name: String
        let labels: [SkyLabLabelScore]
        let coverage: Double
        let expected: SkyVerdict
        /// 高信頼度になるか（D17。2026-12-23 に線 0.70 を入れるまでは、どの例も false だった）
        let expectedHigh: Bool
    }

    /// 線の境目の 8 つ（屋内・書類 0.3・空の面積 0.50・空と保留のラベル 0.10・高信頼度の面積 0.70 の両側）。
    /// 空は、面積とラベルの両方が届いたときだけ（2026-12-16 の見直し・D15）。
    /// 面積の線は 2026-12-17 の見直し（D15）で 0.50。面積の境目を見ない例は、線ちょうどに乗らないよう 0.9 にする。
    /// 高信頼度は、空のうち面積が 0.70 以上のもの（2026-12-23 の決定・D17・タスク 18.3）
    private static let cases: [Case] = [
        Case(
            name: "面積 0.50・空 0.10（どちらもちょうど）", labels: [SkyLabLabelScore(identifier: "blue_sky", confidence: 0.10)],
            coverage: 0.50, expected: .sky, expectedHigh: false
        ),
        Case(
            name: "面積 0.9・空 0.09", labels: [SkyLabLabelScore(identifier: "blue_sky", confidence: 0.09)],
            coverage: 0.9, expected: .nonSky, expectedHigh: false
        ),
        Case(
            name: "面積 0.4999・空 0.10", labels: [SkyLabLabelScore(identifier: "blue_sky", confidence: 0.10)],
            coverage: 0.4999, expected: .hold, expectedHigh: false
        ),
        Case(
            name: "面積 0.4999・空 0.09", labels: [SkyLabLabelScore(identifier: "blue_sky", confidence: 0.09)],
            coverage: 0.4999, expected: .nonSky, expectedHigh: false
        ),
        Case(
            name: "屋内 0.3・面積 0.9・空 0.5",
            labels: [
                SkyLabLabelScore(identifier: "indoor", confidence: 0.3), SkyLabLabelScore(identifier: "blue_sky", confidence: 0.5),
            ],
            coverage: 0.9, expected: .nonSky, expectedHigh: false
        ),
        Case(
            name: "屋内 0.29・面積 0.9・空 0.5",
            labels: [
                SkyLabLabelScore(identifier: "indoor", confidence: 0.29), SkyLabLabelScore(identifier: "blue_sky", confidence: 0.5),
            ],
            // 2026-12-23 に線 0.70 を入れて、高信頼度に変わった（前は false）
            coverage: 0.9, expected: .sky, expectedHigh: true
        ),
        Case(
            name: "面積 0.70・空 0.10（高信頼度の線ちょうど）", labels: [SkyLabLabelScore(identifier: "blue_sky", confidence: 0.10)],
            coverage: 0.70, expected: .sky, expectedHigh: true
        ),
        Case(
            name: "面積 0.6999・空 0.10", labels: [SkyLabLabelScore(identifier: "blue_sky", confidence: 0.10)],
            coverage: 0.6999, expected: .sky, expectedHigh: false
        ),
    ]

    private typealias Build = (
        _ settings: SkyClassifierSettings, _ vision: any SkyLabVisionClassifying,
        _ coverageProvider: any SkyMaskProviderProtocol
    ) throws -> ComposedSkyPhotoClassifier

    private static let realBuild: Build = { settings, vision, provider in
        try settings.makeClassifier(vision: vision, coverageProvider: provider)
    }

    /// 設定の値の判定を組み、版・長辺・呼んだ revision と、境目の 8 つの区分と高信頼度を見る
    private func wiringMismatches(_ build: Build) async throws -> [String] {
        let settings = SkyAlbumConfiguration.decided(runsIOS17OrLater: true).classifier
        let expectedVersion = SkyClassifierVersion(method: .combined, visionRevision: 2, rulesVersion: 4)
        var problems: [String] = []
        for testCase in Self.cases {
            let vision = FakeVision(
                supported: [1, 2],
                identifiers: ["dog", "blue_sky", "cloudy", "indoor", "document"],
                scores: testCase.labels
            )
            let mask = FakeMaskProvider(coverage: testCase.coverage)
            let classifier = try build(settings, vision, mask)
            if classifier.version != expectedVersion {
                problems.append("\(testCase.name)：版が組み合わせ・revision 2・規則の版 4 でない")
            }
            if classifier.inputLongSide != 768 {
                problems.append("\(testCase.name)：長辺が 768 でない")
            }
            let outcome = try await classifier.judge(makeImage())
            let expected = SkyJudgeOutcome.judged(
                SkyClassification(verdict: testCase.expected, isHighConfidence: testCase.expectedHigh), expectedVersion
            )
            if outcome != expected {
                problems.append("\(testCase.name)：区分か高信頼度が違う")
            }
            if vision.classifyRevisions != [2] {
                problems.append("\(testCase.name)：Vision を revision 2 で 1 回だけ呼んでいない")
            }
        }
        return problems
    }

    func testSettingsReachClassifierAssembly() async throws {
        let problems = try await wiringMismatches(Self.realBuild)
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：設定の値を取り違えて組む作りでは、それぞれ赤になる
    func testWiringPositiveControlMiswiredSettingsFail() async throws {
        let flaws: [(String, Build)] = [
            ("屋内・書類と保留の線を取り違える", { settings, vision, provider in
                var thresholds = settings.thresholds
                thresholds.exclusion = settings.thresholds.hold
                thresholds.hold = settings.thresholds.exclusion
                return try SkyPhotoClassifierAssembly.make(
                    revision: settings.visionRevision, inputLongSide: settings.inputLongSide,
                    thresholds: thresholds, rulesVersion: settings.rulesVersion,
                    vision: vision, coverageProvider: provider
                )
            }),
            ("空の面積の線に保留の線を渡す", { settings, vision, provider in
                var thresholds = settings.thresholds
                thresholds.coverage = settings.thresholds.hold
                return try SkyPhotoClassifierAssembly.make(
                    revision: settings.visionRevision, inputLongSide: settings.inputLongSide,
                    thresholds: thresholds, rulesVersion: settings.rulesVersion,
                    vision: vision, coverageProvider: provider
                )
            }),
            ("revision を 1 に固定する", { settings, vision, provider in
                try SkyPhotoClassifierAssembly.make(
                    revision: 1, inputLongSide: settings.inputLongSide,
                    thresholds: settings.thresholds, rulesVersion: settings.rulesVersion,
                    vision: vision, coverageProvider: provider
                )
            }),
            ("長辺を 384 に固定する", { settings, vision, provider in
                try SkyPhotoClassifierAssembly.make(
                    revision: settings.visionRevision, inputLongSide: 384,
                    thresholds: settings.thresholds, rulesVersion: settings.rulesVersion,
                    vision: vision, coverageProvider: provider
                )
            }),
            ("規則の版を 0 に固定する", { settings, vision, provider in
                try SkyPhotoClassifierAssembly.make(
                    revision: settings.visionRevision, inputLongSide: settings.inputLongSide,
                    thresholds: settings.thresholds, rulesVersion: 0,
                    vision: vision, coverageProvider: provider
                )
            }),
            ("高信頼度の線を渡さない", { settings, vision, provider in
                var thresholds = settings.thresholds
                thresholds.highConfidenceCoverage = nil
                return try SkyPhotoClassifierAssembly.make(
                    revision: settings.visionRevision, inputLongSide: settings.inputLongSide,
                    thresholds: thresholds, rulesVersion: settings.rulesVersion,
                    vision: vision, coverageProvider: provider
                )
            }),
            ("高信頼度の線に空の面積の線を渡す", { settings, vision, provider in
                var thresholds = settings.thresholds
                thresholds.highConfidenceCoverage = settings.thresholds.coverage
                return try SkyPhotoClassifierAssembly.make(
                    revision: settings.visionRevision, inputLongSide: settings.inputLongSide,
                    thresholds: thresholds, rulesVersion: settings.rulesVersion,
                    vision: vision, coverageProvider: provider
                )
            }),
        ]
        for (name, build) in flaws {
            let problems = try await wiringMismatches(build)
            XCTExpectFailure("\(name)作りでは確かめが失敗するはず") {
                XCTAssertEqual(problems, [])
            }
        }
    }

    // MARK: - 4. 自動追加のトグルを出す条件（タスク 18.3・11.2・11.11・11.12）

    /// トグルを出すかを答える口（本物と、陽性対照の壊した作りを、同じ表に流す）
    private typealias OffersAutoAdd = (_ configuration: SkyAlbumConfiguration, _ builtVersion: SkyClassifierVersion?) -> Bool

    private static let realOffers: OffersAutoAdd = { configuration, builtVersion in
        configuration.offersAutoAdd(builtVersion: builtVersion)
    }

    /// 線の 2 通り（11.2）
    private static let offerLines: [(name: String, value: Double?)] = [("線なし", nil), ("線 0.70", 0.70)]

    /// 追加のたびに OS の確認が出るかの 3 通り（11.11。nil はまだ分からない）
    private static let offerConfirmations: [(name: String, value: Bool?)] = [
        ("確認は不明", nil), ("確認が出る", true), ("確認は出ない", false),
    ]

    /// 端末で組んだ判定の版の 3 通り（11.12。屋内・書類のラベルが無い端末は「空の面積」で組まれる。nil は組めなかった）
    private static let offerDevices: [(name: String, value: SkyClassifierVersion?)] = [
        ("組み合わせの端末", SkyClassifierVersion(method: .combined, visionRevision: 2, rulesVersion: 4)),
        ("屋内・書類のラベルが無い端末", SkyClassifierVersion(method: .skyCoverage, visionRevision: nil, rulesVersion: 4)),
        ("判定を組めなかった端末", nil),
    ]

    /// 2 × 3 × 3＝18 行のうち、トグルを出した行の名前と、流した行の数を返す。
    /// 線と確認の表示のほかは、決めた設定の値のまま（自動追加の条件に関わらない値は動かさない）
    private func offeredRows(_ offers: OffersAutoAdd) -> (shown: [String], rows: Int) {
        var shown: [String] = []
        var rows = 0
        for line in Self.offerLines {
            for confirmation in Self.offerConfirmations {
                for device in Self.offerDevices {
                    rows += 1
                    var configuration = SkyAlbumConfiguration.decided(runsIOS17OrLater: true)
                    configuration.classifier.thresholds.highConfidenceCoverage = line.value
                    configuration.addShowsSystemConfirmation = confirmation.value
                    if offers(configuration, device.value) {
                        shown.append("\(line.name)・\(confirmation.name)・\(device.name)")
                    }
                }
            }
        }
        return (shown, rows)
    }

    /// 出すのは、線があり・確認が出ないと分かっていて・組み合わせの端末の 1 行だけ。
    /// 「出る」行を答えに入れておく（「いつも出さない」作りが緑にならないように）
    private static let expectedOfferedRows = ["線 0.70・確認は出ない・組み合わせの端末"]

    func testAutoAddToggleOfferedOnlyWhenEveryConditionHolds() {
        let result = offeredRows(Self.realOffers)
        XCTAssertEqual(result.rows, 18)
        XCTAssertEqual(result.shown, Self.expectedOfferedRows)
    }

    /// 陽性対照：条件を 1 つずつ外した作りと、いつも同じ答えを返す作りでは、どれも表の確かめが赤になる
    func testAutoAddTogglePositiveControlEachDroppedConditionFails() {
        let flaws: [(String, OffersAutoAdd)] = [
            ("線を見ない", { configuration, builtVersion in
                configuration.addShowsSystemConfirmation == false && builtVersion?.method == .combined
            }),
            ("確認の表示がまだ分からない（nil）ときも出す", { configuration, builtVersion in
                configuration.highConfidenceThreshold != nil && configuration.addShowsSystemConfirmation != true
                    && builtVersion?.method == .combined
            }),
            ("確認の表示が出る（true）ときも出す", { configuration, builtVersion in
                configuration.highConfidenceThreshold != nil && configuration.addShowsSystemConfirmation != nil
                    && builtVersion?.method == .combined
            }),
            ("端末の判定の版を見ない", { configuration, _ in
                configuration.highConfidenceThreshold != nil && configuration.addShowsSystemConfirmation == false
            }),
            ("いつも出さない", { _, _ in false }),
            ("いつも出す", { _, _ in true }),
        ]
        for (name, offers) in flaws {
            let result = offeredRows(offers)
            XCTExpectFailure("\(name)作りでは表の確かめが失敗するはず") {
                XCTAssertEqual(result.shown, Self.expectedOfferedRows)
            }
        }
    }

    // MARK: - 見本の画像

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
}

// MARK: - 偽物（このファイルの中だけ）

/// 呼ばれた revision を記録する偽物の Vision
private final class FakeVision: SkyLabVisionClassifying, @unchecked Sendable {
    private let lock = NSLock()
    private let supported: IndexSet
    private let identifiers: [String]
    private let scores: [SkyLabLabelScore]
    private var recordedClassifyRevisions: [Int] = []

    init(supported: IndexSet, identifiers: [String], scores: [SkyLabLabelScore]) {
        self.supported = supported
        self.identifiers = identifiers
        self.scores = scores
    }

    var classifyRevisions: [Int] { lock.withLock { recordedClassifyRevisions } }

    func supportedRevisions() -> IndexSet { supported }

    func supportedIdentifiers(revision _: Int) throws -> [String] { identifiers }

    func classify(_: SkyClassificationImage, revision: Int) throws -> [SkyLabLabelScore] {
        lock.withLock { recordedClassifyRevisions.append(revision) }
        return scores
    }
}

/// 決まった面積を返す偽物の空の領域の部品
private final class FakeMaskProvider: SkyMaskProviderProtocol, @unchecked Sendable {
    private let coverage: Double

    init(coverage: Double) {
        self.coverage = coverage
    }

    func makeSkyMask(for image: CIImage, quality _: SkyMaskQuality) async throws -> SkyMask {
        // マスクの中身は部品が使わないので、受け取った画像をそのまま入れる
        SkyMask(mask: image, skyCoverage: coverage, confidence: 0.9)
    }
}
