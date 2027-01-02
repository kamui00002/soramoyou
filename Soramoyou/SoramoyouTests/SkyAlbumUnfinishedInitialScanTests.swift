//
//  SkyAlbumUnfinishedInitialScanTests.swift ⭐️
//  SoramoyouTests
//
//  アプリを開き直した後も、初回スキャンの途中なら「再開」を出すことのテストと陽性対照（Kiro sky-photo-auto-album タスク23.5・要件17.20）
//
//  - 係：記録なし・未処理だけ・判定済みあり・件数が読めない・記録の消去の後を、係と画面の係（ViewModel）の両方の値で見る
//  - 画面の中身：途中の記録の有無と、最後の回の終わり方の組み合わせ
//

import Combine
import Foundation
@testable import Soramoyou
import XCTest

@MainActor
final class SkyAlbumUnfinishedInitialScanTests: XCTestCase {
    private typealias Script = SkyAlbumCoordinatorScript
    private typealias Records = SkyAlbumCoordinatorApplyScript
    private typealias Model = SkyAlbumHomeViewModel
    private typealias Rule = (SkyRecordCounts) -> Bool
    private typealias Content = @MainActor (Model.ScanEnding?, Bool, Bool) -> Model.ScanContent

    // MARK: 判定済みがあるかの数え方

    /// 未処理だけなら途中ではない。空・保留・非該当のどれか 1 枚で途中になる
    private func ruleProblems(_ rule: Rule) -> [String] {
        let rows: [(String, [SkyPhotoRecord], Bool)] = [
            ("記録なし", [], false),
            ("未処理だけ", [Records.pendingRecord(1), Records.pendingRecord(2)], false),
            ("空が1枚", [Records.plain(1)], true),
            ("保留が1枚", [Records.hold(1)], true),
            ("非該当が1枚", [Records.nonSky(1)], true),
            ("未処理と非該当", [Records.pendingRecord(1), Records.nonSky(2)], true),
        ]
        return rows.compactMap { title, records, expected in
            rule(SkyRecordCounts(tallying: records, omitting: [])) == expected ? nil : title
        }
    }

    func test判定済みが1枚以上のときだけ途中とみなす() {
        XCTAssertEqual(ruleProblems { $0.hasJudged }, [])
    }

    func test陽性対照_未処理も数える作りは表で落ちる() {
        XCTAssertEqual(ruleProblems { $0.hasJudged || !$0.pending.isEmpty }, ["未処理だけ"])
    }

    // MARK: 係と画面の係

    private func makeCoordinator(_ store: FakeSkyRecordStore) -> SkyAlbumCoordinator {
        let library = Records.makeLibrary(photos: SkyFixture.photos(1 ... 3), albums: [])
        let clock = Script.clock
        let scanner = SkyPhotoScanner(
            reader: library, classifier: FakeSkyClassifier(library: library), store: store, conditions: SkyScannerConditions(),
            policy: Script.policy, now: { clock }
        )
        let parts = Script.parts(
            library: library, store: store, scanner: scanner, conditions: FakeSkyDeviceConditions(),
            notificationCenter: NotificationCenter(), log: SkyAlbumCoordinatorEventLog()
        )
        return SkyAlbumCoordinator(
            permission: parts.permission, store: parts.store, scanner: parts.scanner, reader: parts.reader,
            history: parts.history, configuration: parts.configuration, conditions: parts.conditions, exit: parts.exit,
            notificationCenter: parts.notificationCenter, uptime: parts.uptime, now: parts.now, logEvent: parts.logEvent,
            recordError: parts.recordError
        )
    }

    func test開いたときの記録で途中かどうかが決まる() async {
        struct Row {
            let title: String
            let records: [SkyPhotoRecord]
            var countsFail = false
            let expected: Bool
        }
        let rows = [
            Row(title: "記録なし", records: [], expected: false),
            Row(title: "未処理だけ", records: [Records.pendingRecord(1)], expected: false),
            Row(title: "判定済みあり", records: [Records.nonSky(1), Records.pendingRecord(2)], expected: true),
            Row(title: "件数が読めない", records: [Records.plain(1)], countsFail: true, expected: false),
        ]
        for row in rows {
            let store = FakeSkyRecordStore(records: row.records, state: SkyAlbumCoordinatorScanScript.tokenState)
            if row.countsFail {
                store.errors.counts = .storeUnreadable
            }
            let coordinator = makeCoordinator(store)
            let model = Model(
                coordinator: coordinator, configuredAlbumTitle: "空", conditions: FakeSkyDeviceConditions()
            )
            await coordinator.refreshOnOpen().value

            XCTAssertEqual(coordinator.state, .readyForInitialScan, row.title)
            XCTAssertEqual(coordinator.hasUnfinishedInitialScan, row.expected, row.title)
            XCTAssertEqual(model.hasUnfinishedInitialScan, row.expected, row.title)
        }
    }

    func test状態が変わる前に途中の印が届く() async {
        let store = FakeSkyRecordStore(records: [Records.plain(1)], state: SkyAlbumCoordinatorScanScript.tokenState)
        let coordinator = makeCoordinator(store)
        var seen: [Bool] = []
        let watching = coordinator.$state.dropFirst().sink { state in
            MainActor.assumeIsolated {
                if state == .readyForInitialScan {
                    seen.append(coordinator.hasUnfinishedInitialScan)
                }
            }
        }
        await coordinator.refreshOnOpen().value
        watching.cancel()

        XCTAssertFalse(seen.isEmpty)
        XCTAssertFalse(seen.contains(false))
    }

    func test記録を消した後は途中にしない() async {
        let store = FakeSkyRecordStore(records: [Records.plain(1)], state: SkyAlbumCoordinatorScanScript.tokenState)
        let coordinator = makeCoordinator(store)
        await coordinator.refreshOnOpen().value
        XCTAssertTrue(coordinator.hasUnfinishedInitialScan, "前提：消す前は途中")

        let failure = await coordinator.eraseRecords()
        XCTAssertNil(failure)
        XCTAssertFalse(coordinator.hasUnfinishedInitialScan)

        await coordinator.setEnabled(true)
        XCTAssertEqual(coordinator.state, .readyForInitialScan)
        XCTAssertFalse(coordinator.hasUnfinishedInitialScan, "オンにし直しても、記録は無い")
    }

    // MARK: 画面の中身

    private func contentProblems(_ content: Content) -> [String] {
        let round = SkyAlbumHomeOverviewTable.roundProgress(.initial, total: 5, judged: 2, sky: 2, .pausedByUser)
        let resume: [Model.ScanAction] = [.resume(.initial), .disable]
        let scan: [Model.ScanAction] = [.scan, .disable]
        var problems: [String] = []
        func check(_ title: String, _ value: Model.ScanContent, _ actions: [Model.ScanAction], hint: SkyAlbumCopy.Key) {
            let other: SkyAlbumCopy.Key = hint == .resumeHint ? .initialScanHint : .resumeHint
            if value.actions != actions || !value.lines.contains(.text(hint)) || value.lines.contains(.text(other)) {
                problems.append(title)
            }
        }
        check("最後の回なし・途中", content(nil, false, true), resume, hint: .resumeHint)
        check("最後の回なし・途中でない", content(nil, false, false), scan, hint: .initialScanHint)
        check("組めなかった回・途中", content(.classifierUnavailable, false, true), resume, hint: .resumeHint)
        check("組めなかった回・途中でない", content(.classifierUnavailable, false, false), scan, hint: .initialScanHint)
        // 最後の回があるときは、印によらず今の表示のまま
        for ending in [Model.ScanEnding.paused(round), .stopped(round)] {
            for lowPower in [false, true]
                where content(ending, lowPower, true) != Model.readyContent(ending: ending, lowPower: lowPower) {
                problems.append("最後の回あり")
            }
        }
        // 低電力の行は、途中でも落とさない（「再開」の案内の前）
        if content(nil, true, true).lines != [.text(.lowPowerNotice), .text(.resumeHint)] {
            problems.append("途中・低電力")
        }
        return problems
    }

    func test途中なら再開を出し最後の回があるときは変えない() {
        XCTAssertEqual(
            contentProblems { Model.readyContent(ending: $0, lowPower: $1, hasUnfinished: $2) }, []
        )
    }

    func test陽性対照_途中でも写真をスキャンを出す作りは表で落ちる() {
        XCTAssertEqual(
            contentProblems { ending, lowPower, _ in Model.readyContent(ending: ending, lowPower: lowPower) },
            ["最後の回なし・途中", "組めなかった回・途中", "途中・低電力"]
        )
    }
}
