//
//  SkyAlbumHomeActionsReadyTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの件数の画面で、ボタンを出してよいか（SkyAlbumHomeViewModel.actionsReady）のテスト
//  （2026-12-18 の画面の直し・利用者が「ボタンだけ後から出す」を選んだ）
//
//  - 件数の画面は、添え物（記録の大きさ・判定のしかたが新しくなった知らせ）と、オンに戻した後のアルバムの今の名前が、画面が出た後に
//    届く。届くと札の行が増えてボタンが下へずれる（2026-12-16 の実機で、押したつもりと別のボタンが開いた）。届くまで、画面はボタンの
//    場所に回る印を出す。その元がこの値
//  - 場面は R1〜R4。偽物で組んだ本物の係に ViewModel を載せ、読みを止めている間と、読み終えた後の値を見る。期待は直に書く
//    - R1 開いた後の添え物の読みの間は出さず、読み終えたら出す
//    - R2 スキャンで件数でなくなり、件数に戻って添え物を読み直す間は出さず、読み終えたら出す
//    - R3 件数のまま件数が変わる（確定）ときは、添え物を読み直さないので、出したまま
//    - R4 オンに戻した後は、添え物を読み終えていても、アルバムと見比べる読み（今の名前が届く）が終わるまで出さない
//  - 止め方：添え物の読みは、ほかの版の記録があるときだけ写真の並び（scanTargets）を読み、開いたときの見比べはそれを読まない
//    （台本の N29・N33 の「写真の並びを読んだ回数」と同じ数え方）。そこで止める。R4 は、オンにした後の見比べがアルバムを読む所で止める
//  - 「前提」の項目は、止めた所に届いたか・止めている間にどこまで進んだかを見る（届かなければ、確かめになっていないので赤にする）
//  - 陽性対照は、残る形では置いていない（壊した写し SkyAlbumHomeViewModelPositiveControlTests の Flawed にも、この値は入れていない）。
//    書いた後、2026-12-18 に ViewModel を手で 2 通りに壊して流し、赤を確かめてから戻した：いつも出す → R1・R2・R4 の「途中」が赤
//    （R3 は緑）／オンにした後の見比べを待たず、件数の状態が流れるたびに下ろす → R3 と R4 が赤。壊した形はどこにも残していない
//  - 限り：添え物の読みの答えが nil のとき（件数の画面のときは、係は返さない見込み）は、場面を置いていない（検証済みとは言わない）。
//    画面がボタンの代わりに回る印を出すことと、戻ったときに先頭へ送ることは、このテストでは流れない（シミュレーターで見る）
//  - R5〜R7（2026-12-18 の画面の直し⑥・利用者が「画面を出したまま戻ったら見比べる」を選んだ）：最初の画面を出したまま、アプリが裏から
//    戻ったとき（refreshAfterReturn）に、開いたときと同じ比較をもう 1 回する
//    - R5 写真アプリでアルバムを消して戻ると、開き直さずにアルバムが消えた画面になる
//    - R6 戻ったときの比較の間は、件数の画面のボタンを出さない（比べた結果で行やボタンが変わりうるため・R1〜R4 と同じ決まり）
//    - R7 開いたときの読みが終わる前は、比べ直さない（その読みがもう比べている）
//    - 止め方：開いたときの比較がアルバムを読むのが 1 回目、戻ったときの比較が 2 回目（台本の「アルバムを読んだ回数」と同じ数え方）
//    - 陽性対照：書いた後、何もしない形で R5・R6 が赤、開いた読みの前でも比べ・比べる間の印を立てない形で R6・R7 が赤になるのを
//      手で確かめてから戻した（壊した形は残していない）
//    - 限り：画面が「裏から戻った」と「この画面が見えている」を見分けること（scenePhase・onAppear）は、このテストでは流れない
//

import Foundation
@testable import Soramoyou
import XCTest

/// 件数の画面のボタンを出してよいか（R1〜R4）と、画面を出したまま戻ったときの比較（R5〜R7）のテスト
@MainActor
final class SkyAlbumHomeActionsReadyTests: XCTestCase {
    private typealias Script = SkyAlbumCoordinatorScript
    private typealias OpenScript = SkyAlbumCoordinatorOpenScript
    private typealias ScanScript = SkyAlbumCoordinatorScanScript
    private typealias HomeScript = SkyAlbumHomeScript

    // MARK: - 場面

    /// R1：開いた後の添え物の読みの間は出さず、読み終えたら出す
    func testHiddenWhileDetailsAfterOpen() async {
        // ほかの版の記録があるので、添え物の読みが写真の並びを読む（1 回目＝開いた後の添え物）
        let rig = makeRig(
            storeState: OpenScript.onState,
            records: [HomeScript.olderRecord(1), HomeScript.olderRecord(2)],
            albumTitle: HomeScript.renamedTitle
        )
        let hold = Hold()
        rig.library.setCallHook { call in
            guard case .scanTargets = call, hold.count() == 1 else {
                return
            }
            await hold.stop()
        }
        let model = makeModel(rig)
        await ScanScript.wait(model.open(), upTo: Script.streamTimeoutSeconds)
        await hold.reached.wait(upTo: Script.waitSeconds)

        var problems: [String] = []
        if !hold.arrived || !Self.isOverview(model.display) {
            problems.append("R1 前提：件数の画面で添え物の読みを止められていない")
        }
        if model.actionsReady {
            problems.append("R1 読みの途中：ボタンを出している")
        }
        hold.release.fire()
        await waitForDetails(model)
        if !model.actionsReady {
            problems.append("R1 読み終えた後：ボタンを出していない")
        }
        rig.library.setCallHook(nil)
        XCTAssertEqual(problems, [])
    }

    /// R2：スキャンで件数でなくなり、件数に戻って添え物を読み直す間は出さず、読み終えたら出す
    func testHiddenWhileDetailsAfterScan() async {
        // p02 は iCloud にだけあって判定し直せないので、再スキャンの後もほかの版の記録が残り、添え物がまた写真の並びを読む
        // （1 回目＝開いた後の添え物・2 回目＝再スキャン・3 回目＝再スキャンの後の添え物。台本の N30 と同じ形）
        let rig = makeRig(
            storeState: OpenScript.onState,
            records: [HomeScript.olderRecord(1), HomeScript.olderRecord(2)],
            albumTitle: HomeScript.renamedTitle,
            inCloudOnly: [SkyFixture.photo(2)]
        )
        let hold = Hold()
        rig.library.setCallHook { call in
            guard case .scanTargets = call, hold.count() == 3 else {
                return
            }
            await hold.stop()
        }
        let model = makeModel(rig)
        await ScanScript.wait(model.open(), upTo: Script.streamTimeoutSeconds)
        await waitForDetails(model)

        var problems: [String] = []
        if !model.actionsReady {
            problems.append("R2 開いて読み終えた後：ボタンを出していない")
        }
        await ScanScript.wait(model.rescan(), upTo: Script.streamTimeoutSeconds)
        await hold.reached.wait(upTo: Script.waitSeconds)
        if !hold.arrived || !Self.isOverview(model.display) {
            problems.append("R2 前提：再スキャンの後の件数の画面で、添え物の読みを止められていない")
        }
        if model.actionsReady {
            problems.append("R2 読み直しの途中：ボタンを出している")
        }
        hold.release.fire()
        await waitForDetails(model)
        if !model.actionsReady {
            problems.append("R2 読み直した後：ボタンを出していない")
        }
        rig.library.setCallHook(nil)
        XCTAssertEqual(problems, [])
    }

    /// R3：件数のまま件数が変わる（確定）ときは、添え物を読み直さないので、出したまま
    func testStaysShownWhenCountsChange() async {
        let rig = makeRig(storeState: OpenScript.onState, records: [], albumTitle: HomeScript.renamedTitle)
        // 前置き：新しい写真の判定を回し終える（2 枚とも空で、確かめを待つ＝台本の N32 と同じ形）
        await ScanScript.wait(rig.coordinator.startScan(.newPhotos), upTo: Script.streamTimeoutSeconds)
        let model = makeModel(rig)
        await ScanScript.wait(model.open(), upTo: Script.streamTimeoutSeconds)
        await waitForDetails(model)

        var problems: [String] = []
        if rig.coordinator.lastScan?.phase != .completed {
            problems.append("R3 前提：前置きのスキャンを回し終えていない")
        }
        if !model.actionsReady {
            problems.append("R3 開いて読み終えた後：ボタンを出していない")
        }
        let before = model.display
        // 確認の画面で確定した形（流し手が係を直に呼ぶ・台本の applyAll と同じ）
        _ = await rig.coordinator.apply([:])
        await waitForDetails(model)
        if model.display == before || !Self.isOverview(model.display) {
            problems.append("R3 前提：確定で件数が変わっていない")
        }
        if !model.actionsReady {
            problems.append("R3 確定の後：ボタンを出していない")
        }
        XCTAssertEqual(problems, [])
    }

    /// R4：オンに戻した後は、添え物を読み終えていても、アルバムと見比べる読み（今の名前が届く）が終わるまで出さない
    func testHiddenUntilNameAfterEnable() async {
        // オフの端末（台本の N35 と同じ形）。開いたときはオフなのでアルバムを読まない。オンにした後の見比べが最初にアルバムを読む
        let rig = makeRig(
            storeState: OpenScript.offState,
            records: [OpenScript.added(1)],
            albumTitle: HomeScript.renamedTitle
        )
        let hold = Hold()
        rig.library.setCallHook { call in
            guard case .album = call, hold.count() == 1 else {
                return
            }
            await hold.stop()
        }
        let model = makeModel(rig)
        await ScanScript.wait(model.open(), upTo: Script.streamTimeoutSeconds)

        var problems: [String] = []
        if model.display != .intro {
            problems.append("R4 前提：説明の画面から始まっていない")
        }
        let enabling = Task {
            await model.enable()
        }
        await hold.reached.wait(upTo: Script.waitSeconds)
        // 見比べを止めている間に、添え物の読みが終わるまで待つ（終わっていないと、見比べを待つ決まりの確かめにならない）
        await waitForDetails(model, upTo: Script.waitSeconds)
        if !hold.arrived || !Self.isOverview(model.display) || model.overviewExtras.storageBytes == nil {
            problems.append("R4 前提：件数の画面で、添え物を読み終え、見比べを止めた形になっていない")
        }
        if model.actionsReady {
            problems.append("R4 見比べの途中：ボタンを出している")
        }
        hold.release.fire()
        await ScanScript.wait(enabling, upTo: Script.streamTimeoutSeconds)
        await waitForDetails(model)
        if model.overviewExtras.albumTitle != HomeScript.renamedTitle {
            problems.append("R4 前提：見比べの後に今の名前が届いていない")
        }
        if !model.actionsReady {
            problems.append("R4 見比べの後：ボタンを出していない")
        }
        rig.library.setCallHook(nil)
        XCTAssertEqual(problems, [])
    }

    /// R5：写真アプリでアルバムを消して戻ると、開き直さずにアルバムが消えた画面になる
    func testReturnFindsDeletedAlbum() async {
        let rig = makeRig(storeState: OpenScript.onState, records: [OpenScript.added(1)], albumTitle: HomeScript.renamedTitle)
        let model = makeModel(rig)
        await ScanScript.wait(model.open(), upTo: Script.streamTimeoutSeconds)
        await waitForDetails(model)

        var problems: [String] = []
        if !Self.isOverview(model.display) {
            problems.append("R5 前提：件数の画面から始まっていない")
        }
        // 写真アプリでアルバム（a01）を消した形
        rig.library.deleteAlbum(SkyFixture.album(1))
        if let comparing = model.refreshAfterReturn() {
            await ScanScript.wait(comparing, upTo: Script.streamTimeoutSeconds)
        }
        if model.display != .albumMissing {
            problems.append("R5 戻った後：アルバムが消えた画面になっていない")
        }
        XCTAssertEqual(problems, [])
    }

    /// R6：戻ったときの比較の間は、件数の画面のボタンを出さない
    func testHiddenWhileComparingAfterReturn() async {
        let rig = makeRig(storeState: OpenScript.onState, records: [OpenScript.added(1)], albumTitle: HomeScript.renamedTitle)
        // 1 回目のアルバムの読みは開いたときの比較、2 回目が戻ったときの比較
        let hold = Hold()
        rig.library.setCallHook { call in
            guard case .album = call, hold.count() == 2 else {
                return
            }
            await hold.stop()
        }
        let model = makeModel(rig)
        await ScanScript.wait(model.open(), upTo: Script.streamTimeoutSeconds)
        await waitForDetails(model)

        var problems: [String] = []
        if !model.actionsReady {
            problems.append("R6 開いて読み終えた後：ボタンを出していない")
        }
        let comparing = model.refreshAfterReturn()
        await hold.reached.wait(upTo: Script.waitSeconds)
        if !hold.arrived || !Self.isOverview(model.display) {
            problems.append("R6 前提：件数の画面で、戻ったときの比較を止められていない")
        }
        if model.actionsReady {
            problems.append("R6 比較の途中：ボタンを出している")
        }
        hold.release.fire()
        if let comparing {
            await ScanScript.wait(comparing, upTo: Script.streamTimeoutSeconds)
        }
        if !model.actionsReady {
            problems.append("R6 比較の後：ボタンを出していない")
        }
        rig.library.setCallHook(nil)
        XCTAssertEqual(problems, [])
    }

    /// R7：開いたときの読みが終わる前は、比べ直さない
    func testNoCompareBeforeOpenFinishes() async {
        let rig = makeRig(storeState: OpenScript.onState, records: [OpenScript.added(1)], albumTitle: HomeScript.renamedTitle)
        // 開いたときの比較を、アルバムを読む所（1 回目）で止める
        let hold = Hold()
        rig.library.setCallHook { call in
            guard case .album = call, hold.count() == 1 else {
                return
            }
            await hold.stop()
        }
        let model = makeModel(rig)
        let opening = model.open()
        await hold.reached.wait(upTo: Script.waitSeconds)

        var problems: [String] = []
        if !hold.arrived {
            problems.append("R7 前提：開いたときの比較を止められていない")
        }
        let comparing = model.refreshAfterReturn()
        if comparing != nil {
            problems.append("R7 読みの途中：比べ直しを並べた")
        }
        hold.release.fire()
        await ScanScript.wait(opening, upTo: Script.streamTimeoutSeconds)
        if let comparing {
            await ScanScript.wait(comparing, upTo: Script.streamTimeoutSeconds)
        }
        let albumReads = rig.library.calls.filter { call in
            if case .album = call { return true }
            return false
        }.count
        if albumReads != 1 {
            problems.append("R7 読み終えた後：アルバムを読んだ回数が 1 でない")
        }
        rig.library.setCallHook(nil)
        XCTAssertEqual(problems, [])
    }

    // MARK: - 「もう一度」（2026-12-27 の画面の直し。陽性対照は残していない）

    /// R8：記録が読めない画面で「もう一度」を押し、読めたら件数の画面に替わる。2 回押しても読み直しは 1 回・読み終えるまでボタンを出さない
    func testRetryRecoversToOverview() async {
        let rig = makeRig(storeState: OpenScript.onState, records: [OpenScript.added(1)], albumTitle: HomeScript.renamedTitle)
        rig.store.errors.loadState = .storeUnreadable
        let hold = Hold()
        rig.library.setCallHook { call in
            guard case .album = call, hold.count() == 1 else {
                return
            }
            await hold.stop()
        }
        let model = makeModel(rig)
        await ScanScript.wait(model.open(), upTo: Script.streamTimeoutSeconds)

        var problems: [String] = []
        if model.display != .storeUnavailable(.storeUnreadable) || model.isRetrying {
            problems.append("R8 前提：記録が読めない画面から始まっていない")
        }
        rig.store.errors.loadState = nil
        let first = model.retry()
        let second = model.retry()
        await hold.reached.wait(upTo: Script.waitSeconds)
        if !hold.arrived {
            problems.append("R8 前提：読み直しを止められていない")
        }
        if !model.isRetrying || model.actionsReady {
            problems.append("R8 読み直しの途中：回る印を出していない")
        }
        hold.release.fire()
        await ScanScript.wait(first, upTo: Script.streamTimeoutSeconds)
        await ScanScript.wait(second, upTo: Script.streamTimeoutSeconds)
        await waitForDetails(model)
        if !Self.isOverview(model.display) || model.isRetrying || !model.actionsReady {
            problems.append("R8 読み直した後：件数の画面でボタンが出ていない")
        }
        let albumReads = rig.library.calls.filter { call in
            if case .album = call { return true }
            return false
        }.count
        if albumReads != 1 {
            problems.append("R8 読み直した後：アルバムを読んだ回数が 1 でない")
        }
        rig.library.setCallHook(nil)
        XCTAssertEqual(problems, [])
    }

    /// R9：「もう一度」でまた読めなければ、同じ画面のままで、回る印を下ろす（また押せる）
    func testRetryFailingAgainStays() async {
        let rig = makeRig(storeState: OpenScript.onState, records: [OpenScript.added(1)], albumTitle: HomeScript.renamedTitle)
        rig.store.errors.loadState = .storeUnreadable
        let model = makeModel(rig)
        await ScanScript.wait(model.open(), upTo: Script.streamTimeoutSeconds)

        let task = model.retry()
        XCTAssertTrue(model.isRetrying, "押した直後に回る印を出していない")
        await ScanScript.wait(task, upTo: Script.streamTimeoutSeconds)

        XCTAssertEqual(model.display, .storeUnavailable(.storeUnreadable))
        XCTAssertFalse(model.isRetrying)
    }

    /// R10：記録がオフのままなら、「もう一度」で説明の画面に戻る（オンを保存できなかった後など。不具合ではない）
    func testRetryWithOffRecordShowsIntro() async {
        let rig = makeRig(storeState: OpenScript.offState, records: [], albumTitle: nil)
        rig.store.errors.loadState = .storeUnreadable
        let model = makeModel(rig)
        await ScanScript.wait(model.open(), upTo: Script.streamTimeoutSeconds)
        XCTAssertEqual(model.display, .storeUnavailable(.storeUnreadable), "前提：記録が読めない画面から始まっていない")

        rig.store.errors.loadState = nil
        await ScanScript.wait(model.retry(), upTo: Script.streamTimeoutSeconds)

        XCTAssertEqual(model.display, .intro)
        XCTAssertFalse(model.isRetrying)
    }

    // MARK: - 組み立て

    /// 場面の偽物と係
    private struct Rig {
        let library: FakeSkyLibrary
        let store: FakeSkyRecordStore
        let conditions: FakeSkyDeviceConditions
        let coordinator: SkyAlbumCoordinator
    }

    /// 偽物の写真ライブラリ（p01・p02・全写真）と記録で、本物の係を組む（台本 SkyAlbumHomeScript の流し手と同じ組み方）
    /// - Parameters:
    ///   - storeState: はじめの状態の行
    ///   - records: はじめの写真の記録
    ///   - albumTitle: 写真アプリにある専用アルバム（a01）の名前。nil ならアルバムを作らない
    ///   - inCloudOnly: iCloud にしか無い写真（判定用の画像を取り出せない）
    private func makeRig(
        storeState: SkyAlbumStoreState,
        records: [SkyPhotoRecord],
        albumTitle: String?,
        inCloudOnly: [SkyPhotoID] = []
    ) -> Rig {
        let library = FakeSkyLibrary(photos: Script.scanPhotos, authorization: .authorized)
        if let albumTitle {
            // 最初に作るアルバムは a01（見本の状態の行のアルバムの ID と同じ）
            library.makeAlbum(titled: albumTitle)
        }
        for photo in inCloudOnly {
            library.setImageOutcome(.inCloudOnly, for: photo)
        }
        let store = FakeSkyRecordStore(records: records, state: storeState)
        // 記録の大きさ（0 バイトは既定の値と見分けられないので使わない）
        store.storageBytesValue = 1000
        let classifier = FakeSkyClassifier(library: library)
        classifier.fallback = SkyClassification(verdict: .sky, isHighConfidence: false)
        let conditions = FakeSkyDeviceConditions()
        // 止まった時計（スキャンが書き換える時刻）。@Sendable の中では値を写して使う
        let stoppedClock = Script.clock
        let scanner = SkyPhotoScanner(
            reader: library, classifier: classifier, store: store, conditions: conditions, policy: Script.policy,
            now: { stoppedClock }
        )
        let parts = Script.parts(
            library: library, store: store, scanner: scanner, conditions: conditions, notificationCenter: NotificationCenter(),
            log: SkyAlbumCoordinatorEventLog()
        )
        let coordinator = SkyAlbumCoordinator(
            permission: parts.permission, store: parts.store, scanner: parts.scanner, reader: parts.reader,
            history: parts.history, configuration: parts.configuration, conditions: parts.conditions, exit: parts.exit,
            notificationCenter: parts.notificationCenter, uptime: parts.uptime, now: parts.now, logEvent: parts.logEvent,
            recordError: parts.recordError
        )
        return Rig(library: library, store: store, conditions: conditions, coordinator: coordinator)
    }

    /// 係に本物の ViewModel を載せる（名前は設定の決まった名前・端末の状態は係と同じ偽物）
    private func makeModel(_ rig: Rig) -> SkyAlbumHomeViewModel {
        SkyAlbumHomeViewModel(
            coordinator: rig.coordinator, configuredAlbumTitle: HomeScript.decidedTitle, conditions: rig.conditions
        )
    }

    /// 最後に始めた添え物の読みの終わりを待つ（上限つき。読みを始めていなければすぐ戻る）
    private func waitForDetails(_ model: SkyAlbumHomeViewModel, upTo seconds: TimeInterval = Script.streamTimeoutSeconds) async {
        guard let task = model.detailsTask else {
            return
        }
        await ScanScript.wait(task, upTo: seconds)
    }

    /// 件数の画面か
    private static func isOverview(_ display: SkyAlbumHomeViewModel.Display) -> Bool {
        if case .overview = display {
            return true
        }
        return false
    }
}

/// 門のある口の呼び出しを数え、決めた回で止める（止めた所に届いたら reached が鳴り、release が鳴るまで返さない）
///
/// 合図の wait(upTo:) は、時間切れになると自分で鳴る（SkyAlbumCoordinatorSignal の上限の安全網）。そのため、届いたかは reached の
/// hasFired でなく arrived で見る（hasFired だと、届かずに時間切れになっても真になり、前提の確かめが空になる）
private final class Hold: @unchecked Sendable {
    private let lock = NSLock()
    private var calls = 0
    private var didArrive = false
    /// 止めた所に届いた（待つための合図。時間切れでも鳴る）
    let reached = SkyAlbumCoordinatorSignal()
    /// 止めた呼び出しを放す
    let release = SkyAlbumCoordinatorSignal()

    /// 止めた所に本当に届いたか（時間切れでは立たない）
    var arrived: Bool {
        lock.withLock { didArrive }
    }

    /// 数えた呼び出しの番号（1 から）を返す
    func count() -> Int {
        lock.withLock {
            calls += 1
            return calls
        }
    }

    /// 届いたことを覚えて知らせ、放すまで待つ（上限つき。放し忘れても止まらない）
    func stop() async {
        lock.withLock { didArrive = true }
        reached.fire()
        await release.wait(upTo: SkyAlbumCoordinatorScript.streamTimeoutSeconds)
    }
}
