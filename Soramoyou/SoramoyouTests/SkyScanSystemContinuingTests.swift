//
//  SkyScanSystemContinuingTests.swift ⭐️☁️
//  SoramoyouTests
//
//  OS の続ける許可のつなぎのテストと陽性対照（Kiro sky-photo-auto-album タスク23.8・要件17.1・17.4・17.14）
//
//  - ID の決め事は、組んだアプリの本物の Info.plist と、本物の ID の作り手で見る（食い違うと、許可を頼めず黙って止まるため）
//  - 組み立ては、渡した口が係まで届くかと、本番の組み立てが OS の版に合う口を選ぶかを見る
//  - 限り：本物の許可が渡る所と、背面で続く所は、実機でしか見られない（タスク25.2）
//

import Foundation
@testable import Soramoyou
import XCTest

@available(iOS 26.0, *)
@MainActor
final class SkyScanSystemContinuingTests: XCTestCase {
    // MARK: - ID の決め事

    private static let labels = ["申告の「*」の前と、頼む ID の前半が同じ", "回ごとに ID が違う", "アプリの ID で始まる"]

    /// 申告と ID の作り手を見て、破れた決め事の名前を返す
    /// - Parameters:
    ///   - permitted: Info.plist の BGTaskSchedulerPermittedIdentifiers
    ///   - makeIdentifier: 回ごとの ID の作り手
    private static func problems(permitted: [String], makeIdentifier: () -> String) -> [String] {
        let first = makeIdentifier()
        let second = makeIdentifier()
        var found: [String] = []
        let isPermitted = permitted.contains { pattern in
            guard pattern.hasSuffix(".*") else { return false }
            let prefix = String(pattern.dropLast())
            return first.hasPrefix(prefix) && first.count > prefix.count
        }
        if !isPermitted {
            found.append(labels[0])
        }
        if first == second {
            found.append(labels[1])
        }
        if !first.hasPrefix((Bundle.main.bundleIdentifier ?? "（アプリの ID が無い）") + ".") {
            found.append(labels[2])
        }
        return found
    }

    /// 組んだアプリの Info.plist の申告
    private static var permitted: [String] {
        Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String] ?? []
    }

    func testIdentifierMatchesInfoPlist() {
        let problems = Self.problems(permitted: Self.permitted, makeIdentifier: SkyScanSystemContinuing.makeIdentifier)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: Self.labels, problems: problems), [], "申告：\(Self.permitted)")
    }

    func testPositiveControlMissingDeclarationFails() {
        SkyRuleTable.assertFlawCaught(
            Self.problems(permitted: [], makeIdentifier: SkyScanSystemContinuing.makeIdentifier),
            expected: [Self.labels[0]], "Info.plist に申告が無ければ失敗するはず"
        )
    }

    func testPositiveControlDifferentPrefixFails() {
        SkyRuleTable.assertFlawCaught(
            Self.problems(permitted: Self.permitted) { "com.yoshidometoru.Soramoyou.skyScan." + UUID().uuidString },
            expected: [Self.labels[0]], "ID の前半が申告と違えば失敗するはず"
        )
    }

    func testPositiveControlFixedIdentifierFails() {
        SkyRuleTable.assertFlawCaught(
            Self.problems(permitted: Self.permitted) { SkyScanSystemContinuing.identifierPrefix + "scan" },
            expected: [Self.labels[1]], "ID を使い回せば失敗するはず"
        )
    }

    // MARK: - 組み立て

    /// 渡した口に、判定 1 回で何回頼んだか
    private static func requestCount(
        _ make: @MainActor (SkyAlbumAssemblyParts, FakeSkyScanContinuing) -> SkyAlbumAssemblyParts
    ) async -> Int {
        let library = FakeSkyLibrary(photos: SkyAlbumAssemblyFixture.photos)
        let port = FakeSkyScanContinuing()
        let parts = SkyAlbumAssemblyParts(
            permission: library, store: FakeSkyRecordStore(), reader: library, albums: library, history: library,
            conditions: FakeSkyDeviceConditions(), vision: SkyAlbumAssemblyVision(),
            makeCoverageProvider: { SkyAlbumAssemblyCoverage() }, notificationCenter: NotificationCenter(),
            logEvent: { _ in }, recordError: { _, _ in }
        )
        let coordinator = SkyAlbumAssembly.coordinator(
            configuration: SkyAlbumAssemblyFixture.configuration, parts: make(parts, port)
        )
        await coordinator.setEnabled(true)
        await coordinator.startScan(.initial).value
        return port.requestCount
    }

    /// 組み立てに渡した口が、係まで届く
    func testAssemblyHandsPortToCoordinator() async {
        let count = await Self.requestCount { parts, port in
            var parts = parts
            parts.continuing = port
            return parts
        }
        XCTAssertEqual(count, 1)
    }

    /// 陽性対照：口を渡し忘れた組み立てでは、頼みが 1 回も来ない（上の 1 回が、渡した口への頼みだと分かる）
    func testPositiveControlForgottenPortIsNotAsked() async {
        let count = await Self.requestCount { parts, _ in parts }
        XCTAssertEqual(count, 0)
    }

    /// 本番の組み立ては、iOS 26 以上では OS に頼む口を選ぶ
    func testLiveAssemblyChoosesSystemPort() {
        XCTAssertTrue(SkyAlbumAssemblyParts.liveContinuing() is SkyScanSystemContinuing)
    }

    /// 選んだ口が、本番の部品に入っている（入れ忘れても、既定の何もしない口で組めてしまい、離れると止まるだけで気づけないため）
    func testLivePartsCarrySystemPort() {
        XCTAssertTrue(SkyAlbumAssemblyParts.live().continuing is SkyScanSystemContinuing)
    }

    // MARK: - OS に頼む

    #if targetEnvironment(simulator)
        /// シミュレーターでは断られる。そのとき何も呼ばれず、続けて頼んでも落ちない
        /// （同じ ID を 2 回登録すると OS がアプリを落とすので、使い回していれば、ここで試験ごと落ちる）
        func testRefusedRequestCallsNothing() async throws {
            let port = SkyScanSystemContinuing()
            var calls: [String] = []
            let cancels = (0 ..< 2).map { _ in
                port.request(
                    onGranted: { grant in
                        calls.append("渡った")
                        grant.complete(success: false)
                    },
                    onExpired: { calls.append("終わった") }
                )
            }
            try await Task.sleep(for: .seconds(2))
            for cancel in cancels {
                cancel()
            }
            XCTAssertEqual(calls, [])
        }
    #endif
}
