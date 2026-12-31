//
//  SkyDeviceConditionsTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの端末の状態の部品のテスト（Kiro sky-photo-auto-album タスク 11.1）
//
//  - 本物の部品（SystemDeviceConditions）に、このファイルの知らせの係（RecordingCenter）と偽物の OS（FakeSystem）を渡す。
//    知らせの名前は本物の名前で出す。.default の係には出さない（テストを載せたアプリの受け手が動くため）
//  - 知らせの受け取りは queue: nil なので、post が戻った時点で流れに入っている。待つ時間で「来ない」を確かめない。
//    「流れない」は、後から必ず流れる知らせを出して、最初に届くものが何かで見る
//  - どの確かめにも「わざと壊した作りで赤になる」陽性対照を同じファイルに置く。
//    名前に PositiveControl が付くテストが陽性対照（XCTExpectFailure で「失敗すること」を確かめる）。
//    壊した作り（FlawedDeviceConditions）は、このファイルの中だけに置く
//  - 本物の OS が温度・低電力・メモリの警告の知らせを出すことは、このテストでは確かめない（偽物の知らせだけ）
//

import Foundation
@testable import Soramoyou
import UIKit
import XCTest

final class SkyDeviceConditionsTests: XCTestCase {
    /// 部品の作り方（本物か、壊した作りか）
    private typealias Make = (_ center: RecordingCenter, _ system: FakeSystem) -> any SkyDeviceConditionsProviding

    private static let real: Make = { center, system in
        SystemDeviceConditions(
            center: center,
            readThermalState: { system.readThermal() },
            readLowPowerMode: { system.readLowPower() }
        )
    }

    private static func flawed(_ flaw: FlawedDeviceConditions.Flaw) -> Make {
        { center, system in FlawedDeviceConditions(flaw: flaw, center: center, system: system) }
    }

    // MARK: - 1. 温度の段の写し（12.4）

    /// nominal・fair はふつう、serious・critical・知らない上の段は高い
    private func thermalMappingProblems(_ map: (ProcessInfo.ThermalState) -> SkyThermalLevel) throws -> [String] {
        let unknownAbove = try XCTUnwrap(ProcessInfo.ThermalState(rawValue: ProcessInfo.ThermalState.critical.rawValue + 1))
        let table: [(String, ProcessInfo.ThermalState, SkyThermalLevel)] = [
            ("nominal", .nominal, .normal),
            ("fair", .fair, .normal),
            ("serious", .serious, .high),
            ("critical", .critical, .high),
            ("critical より上の知らない段", unknownAbove, .high),
        ]
        var problems: [String] = []
        for (name, state, expected) in table where map(state) != expected {
            problems.append("\(name)が\(expected)にならない")
        }
        return problems
    }

    func testThermalLevelMapsSeriousAndAboveToHigh() throws {
        XCTAssertEqual(try thermalMappingProblems { SkyThermalLevel($0) }, [])
    }

    /// 陽性対照：境目を 1 段下げた作り（fair から高い）では赤になる
    func testThermalLevelPositiveControlFairAsHighFails() throws {
        let problems = try thermalMappingProblems {
            $0.rawValue >= ProcessInfo.ThermalState.fair.rawValue ? .high : .normal
        }
        XCTExpectFailure("fair から高いにする作りでは確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
    }

    /// 陽性対照：境目を 1 段上げた作り（critical だけ高い）では赤になる
    func testThermalLevelPositiveControlCriticalOnlyFails() throws {
        let problems = try thermalMappingProblems {
            $0.rawValue >= ProcessInfo.ThermalState.critical.rawValue ? .high : .normal
        }
        XCTExpectFailure("critical だけを高いにする作りでは確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
    }

    /// 陽性対照：知らない段をふつうに倒す作り（4 段だけを並べる）では赤になる
    func testThermalLevelPositiveControlUnknownAsNormalFails() throws {
        let problems = try thermalMappingProblems { state in
            switch state {
            case .serious, .critical: .high
            default: .normal
            }
        }
        XCTExpectFailure("知らない段をふつうにする作りでは確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
    }

    // MARK: - 2. 今の値は読むたびに聞く

    /// 作った後に OS の値が変わっても、thermal・isLowPowerMode は今の値を返す
    private func currentValueProblems(_ make: Make) -> [String] {
        let system = FakeSystem()
        let conditions = make(RecordingCenter(system: system), system)
        var problems: [String] = []
        system.set(thermal: .critical, lowPower: true)
        if conditions.thermal != .high { problems.append("critical にした後で高いにならない") }
        if !conditions.isLowPowerMode { problems.append("低電力をオンにした後でオンにならない") }
        system.set(thermal: .fair, lowPower: false)
        if conditions.thermal != .normal { problems.append("fair にした後でふつうにならない") }
        if conditions.isLowPowerMode { problems.append("低電力をオフにした後でオフにならない") }
        return problems
    }

    func testCurrentValuesAreReadEachTime() {
        XCTAssertEqual(currentValueProblems(Self.real), [])
    }

    /// 陽性対照：作ったときの値を覚えて返す作りでは赤になる
    func testCurrentValuesPositiveControlCachedAtInitFails() {
        let problems = currentValueProblems(Self.flawed(.cachesValuesAtInit))
        XCTExpectFailure("作ったときの値を返す作りでは確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
    }

    // MARK: - 3. 知らせから流れへ

    /// 温度・低電力・メモリの警告の知らせが、聞き直した値で、出した順に流れる
    private func notificationProblems(_ make: Make) async -> [String] {
        let system = FakeSystem()
        let center = RecordingCenter(system: system)
        let conditions = make(center, system)
        let stream = conditions.events()

        // 温度と低電力の知らせを隣り合わせない（間にメモリの警告を挟む）。
        // 隣り合うと、名前を取り違えた作りでも同じ並びで流れて、確かめが見分けられない
        system.set(thermal: .serious)
        center.post(name: ProcessInfo.thermalStateDidChangeNotification, object: nil)
        center.post(name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
        system.set(lowPower: true)
        center.post(name: .NSProcessInfoPowerStateDidChange, object: nil)
        system.set(thermal: .nominal)
        center.post(name: ProcessInfo.thermalStateDidChangeNotification, object: nil)
        system.set(lowPower: false)
        center.post(name: .NSProcessInfoPowerStateDidChange, object: nil)

        let expected: [SkyDeviceConditionEvent] = [
            .thermalChanged(.high), .memoryWarning, .lowPowerChanged(true), .thermalChanged(.normal), .lowPowerChanged(false),
        ]
        let received = await Self.firstEvents(of: stream, count: expected.count)
        return received == expected ? [] : ["流れた知らせが違う：\(received)"]
    }

    func testNotificationsFlowWithFreshValuesInOrder() async {
        let problems = await notificationProblems(Self.real)
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：知らせを受けても聞き直さず、登録のときの値を流す作りでは赤になる
    func testNotificationsPositiveControlStaleValuesFails() async {
        let problems = await notificationProblems(Self.flawed(.doesNotReread))
        XCTExpectFailure("聞き直さない作りでは確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
    }

    /// 陽性対照：温度の受け取りを低電力の名前で登録した作りでは赤になる
    func testNotificationsPositiveControlThermalNameMixedUpFails() async {
        let problems = await notificationProblems(Self.flawed(.thermalNameMixedUp))
        XCTExpectFailure("温度の名前を取り違えた作りでは確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
    }

    /// 陽性対照：低電力の受け取りを温度の名前で登録した作りでは赤になる
    func testNotificationsPositiveControlLowPowerNameMixedUpFails() async {
        let problems = await notificationProblems(Self.flawed(.lowPowerNameMixedUp))
        XCTExpectFailure("低電力の名前を取り違えた作りでは確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
    }

    /// 陽性対照：メモリの警告の受け取りを背面に回ったときの名前で登録した作りでは赤になる
    func testNotificationsPositiveControlMemoryNameMixedUpFails() async {
        let problems = await notificationProblems(Self.flawed(.memoryNameMixedUp))
        XCTExpectFailure("メモリの警告の名前を取り違えた作りでは確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
    }

    // MARK: - 4. 段が同じなら流さない（2026-11-27 の利用者の決定）

    /// nominal→fair（どちらもふつう）と、低電力がオフのままの知らせは流さない。メモリの警告は流す
    private func unchangedProblems(_ make: Make) async -> [String] {
        let system = FakeSystem()
        let center = RecordingCenter(system: system)
        let conditions = make(center, system)
        let stream = conditions.events()

        system.set(thermal: .fair)
        center.post(name: ProcessInfo.thermalStateDidChangeNotification, object: nil)
        center.post(name: .NSProcessInfoPowerStateDidChange, object: nil)
        center.post(name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
        system.set(thermal: .serious)
        center.post(name: ProcessInfo.thermalStateDidChangeNotification, object: nil)

        // 段が同じ 2 つが流れなければ、最初に届くのはメモリの警告になる
        let expected: [SkyDeviceConditionEvent] = [.memoryWarning, .thermalChanged(.high)]
        let received = await Self.firstEvents(of: stream, count: expected.count)
        return received == expected ? [] : ["流れた知らせが違う：\(received)"]
    }

    func testUnchangedLevelsAreNotEmitted() async {
        let problems = await unchangedProblems(Self.real)
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：段が同じでも知らせのたびに流す作りでは赤になる
    func testUnchangedPositiveControlEmitsEveryNotificationFails() async {
        let problems = await unchangedProblems(Self.flawed(.emitsUnchanged))
        XCTExpectFailure("段が同じでも流す作りでは確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
    }

    // MARK: - 5. 呼ぶたびに別の流れ

    /// events() を 2 回呼ぶと、1 つの知らせが 2 つの流れの両方に届く
    private func twoStreamsProblems(_ make: Make) async -> [String] {
        let system = FakeSystem()
        let center = RecordingCenter(system: system)
        let conditions = make(center, system)
        let first = conditions.events()
        let second = conditions.events()

        system.set(thermal: .serious)
        center.post(name: ProcessInfo.thermalStateDidChangeNotification, object: nil)
        center.post(name: UIApplication.didReceiveMemoryWarningNotification, object: nil)

        var problems: [String] = []
        let fromFirst = await Self.firstEvents(of: first, count: 1)
        let fromSecond = await Self.firstEvents(of: second, count: 1)
        if fromFirst != [.thermalChanged(.high)] { problems.append("1 つ目の流れの最初が違う：\(fromFirst)") }
        if fromSecond != [.thermalChanged(.high)] { problems.append("2 つ目の流れの最初が違う：\(fromSecond)") }
        return problems
    }

    func testEachCallReturnsItsOwnStream() async {
        let problems = await twoStreamsProblems(Self.real)
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：1 つの流れを使い回す作りでは赤になる
    func testTwoStreamsPositiveControlSharedStreamFails() async {
        let problems = await twoStreamsProblems(Self.flawed(.sharesStream))
        XCTExpectFailure("流れを使い回す作りでは確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
    }

    // MARK: - 6. 読むのをやめたら受け取りを外す

    /// 読んでいる Task を止めると、3 つの受け取りが外れ、その後の知らせでは OS へ聞きに行かない
    private func terminationProblems(_ make: Make) async -> [String] {
        let system = FakeSystem()
        let center = RecordingCenter(system: system)
        let conditions = make(center, system)
        let stream = conditions.events()
        let reader = Task {
            for await _ in stream {}
        }
        reader.cancel()
        await reader.value

        var problems: [String] = []
        let afterStop = system.entries
        let removed = afterStop.filter { $0 == FakeSystem.removed }.count
        if removed != 3 { problems.append("外した数が 3 でない：\(removed)") }

        system.set(thermal: .critical, lowPower: true)
        center.post(name: ProcessInfo.thermalStateDidChangeNotification, object: nil)
        center.post(name: .NSProcessInfoPowerStateDidChange, object: nil)
        center.post(name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
        let afterPosts = system.entries
        if afterPosts != afterStop {
            problems.append("止めた後の知らせで動いた：\(afterPosts.dropFirst(afterStop.count))")
        }
        return problems
    }

    func testStoppingReaderRemovesObservers() async {
        let problems = await terminationProblems(Self.real)
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：読むのをやめても受け取りを外さない作りでは赤になる
    func testTerminationPositiveControlKeepsObserversFails() async {
        let problems = await terminationProblems(Self.flawed(.keepsObservers))
        XCTExpectFailure("受け取りを外さない作りでは確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
    }

    // MARK: - 7. 登録の前に温度を読む（SDK のヘッダーの決まり）

    /// events() の中で、温度を読むのが、どの登録よりも先
    private func readOrderProblems(_ make: Make) -> [String] {
        let system = FakeSystem()
        let conditions = make(RecordingCenter(system: system), system)
        _ = conditions.events()
        let entries = system.entries
        guard let firstRead = entries.firstIndex(of: FakeSystem.thermalRead) else {
            return ["温度を読んでいない：\(entries)"]
        }
        guard let firstAdd = entries.firstIndex(of: FakeSystem.added) else {
            return ["登録していない：\(entries)"]
        }
        return firstRead < firstAdd ? [] : ["温度を読む前に登録した：\(entries)"]
    }

    func testThermalIsReadBeforeRegistering() {
        XCTAssertEqual(readOrderProblems(Self.real), [])
    }

    /// 陽性対照：登録してから温度を読む作りでは赤になる
    func testReadOrderPositiveControlReadsAfterRegisteringFails() {
        let problems = readOrderProblems(Self.flawed(.readsAfterRegistering))
        XCTExpectFailure("登録の後で温度を読む作りでは確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
    }

    // MARK: - 8. 登録の後で前の値を読み直す（読んでから登録が済むまでのすき間）

    /// 登録の前に読んでから登録が済むまでの間に、知らせなしで高い・オンへ変わった後、ふつう・オフへ戻ったら、
    /// その戻りが流れる（使う側が今の値で読んだ「高い・オン」のまま止まらない）
    private func gapProblems(_ make: Make) async -> [String] {
        let system = FakeSystem()
        let center = RecordingCenter(system: system)
        let conditions = make(center, system)
        // 最初の登録のときに、知らせを出さずに値を変える（登録の前に読んだ後のすき間で変わったことにする）
        system.changeOnFirstRegistration(thermal: .serious, lowPower: true)
        let stream = conditions.events()

        // 温度と低電力の知らせは隣り合わせない（確かめ 3 と同じ理由）
        system.set(thermal: .nominal)
        center.post(name: ProcessInfo.thermalStateDidChangeNotification, object: nil)
        center.post(name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
        system.set(lowPower: false)
        center.post(name: .NSProcessInfoPowerStateDidChange, object: nil)

        let expected: [SkyDeviceConditionEvent] = [.thermalChanged(.normal), .memoryWarning, .lowPowerChanged(false)]
        let received = await Self.firstEvents(of: stream, count: expected.count)
        return received == expected ? [] : ["流れた知らせが違う：\(received)"]
    }

    func testValuesAreRereadAfterRegistering() async {
        let problems = await gapProblems(Self.real)
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：登録の前に読んだ値を前の値のまま使う作りでは赤になる
    func testGapPositiveControlNoRereadAfterRegisteringFails() async {
        let problems = await gapProblems(Self.flawed(.skipsRereadAfterRegistering))
        XCTExpectFailure("登録の後で読み直さない作りでは確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
    }

    // MARK: - 9. メモリの警告は来るたびに流す（2026-11-27 の利用者の決定）

    /// メモリの警告を 2 回続けて出すと、2 回とも流れる
    private func repeatedMemoryWarningProblems(_ make: Make) async -> [String] {
        let system = FakeSystem()
        let center = RecordingCenter(system: system)
        let conditions = make(center, system)
        let stream = conditions.events()

        center.post(name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
        center.post(name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
        system.set(thermal: .serious)
        center.post(name: ProcessInfo.thermalStateDidChangeNotification, object: nil)

        // 2 回目の警告を捨てる作りでは、2 番目に温度の知らせが届く
        let expected: [SkyDeviceConditionEvent] = [.memoryWarning, .memoryWarning, .thermalChanged(.high)]
        let received = await Self.firstEvents(of: stream, count: expected.count)
        return received == expected ? [] : ["流れた知らせが違う：\(received)"]
    }

    func testEveryMemoryWarningIsEmitted() async {
        let problems = await repeatedMemoryWarningProblems(Self.real)
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：同じ流れで 2 回目からのメモリの警告を捨てる作りでは赤になる
    func testMemoryWarningPositiveControlDropsRepeatsFails() async {
        let problems = await repeatedMemoryWarningProblems(Self.flawed(.dropsRepeatedMemoryWarnings))
        XCTExpectFailure("2 回目からのメモリの警告を捨てる作りでは確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
    }

    // MARK: - 流れを読む手伝い

    /// 流れの最初の count 個を読む。届かないときは 1 秒で読むのをやめて、届いた分だけ返す
    /// （判定は届いた中身で行う。時間切れは、壊した作りで止まり続けないための安全網）
    private static func firstEvents(
        of stream: AsyncStream<SkyDeviceConditionEvent>, count: Int
    ) async -> [SkyDeviceConditionEvent] {
        let reader = Task { () -> [SkyDeviceConditionEvent] in
            var received: [SkyDeviceConditionEvent] = []
            for await event in stream {
                received.append(event)
                if received.count == count { break }
            }
            return received
        }
        let safetyNet = Task {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            reader.cancel()
        }
        let received = await reader.value
        safetyNet.cancel()
        return received
    }
}

// MARK: - 偽物の OS（このファイルの中だけ）

/// 温度・低電力の今の値を持つ偽物の OS。読んだこと・登録・外したことを 1 本の記録に残す
private final class FakeSystem: @unchecked Sendable {
    static let thermalRead = "温度を読む"
    static let lowPowerRead = "低電力を読む"
    static let added = "登録"
    static let removed = "外す"

    private let lock = NSLock()
    private var thermalState: ProcessInfo.ThermalState = .nominal
    private var lowPower = false
    private var recorded: [String] = []
    /// 最初の登録のときに、知らせを出さずに当てる値の変化（確かめ 8 だけで使う）
    private var changeAtFirstRegistration: (thermal: ProcessInfo.ThermalState, lowPower: Bool)?

    var entries: [String] { lock.withLock { recorded } }

    /// 次の登録のときに 1 回だけ、知らせを出さずに値を変える
    func changeOnFirstRegistration(thermal: ProcessInfo.ThermalState, lowPower: Bool) {
        lock.withLock { changeAtFirstRegistration = (thermal, lowPower) }
    }

    /// 登録を記録する。変化が預けてあれば、そのときに 1 回だけ当てる
    func noteRegistration() {
        lock.withLock {
            recorded.append(Self.added)
            if let change = changeAtFirstRegistration {
                changeAtFirstRegistration = nil
                thermalState = change.thermal
                lowPower = change.lowPower
            }
        }
    }

    func set(thermal: ProcessInfo.ThermalState? = nil, lowPower: Bool? = nil) {
        lock.withLock {
            if let thermal { thermalState = thermal }
            if let lowPower { self.lowPower = lowPower }
        }
    }

    func readThermal() -> ProcessInfo.ThermalState {
        lock.withLock {
            recorded.append(Self.thermalRead)
            return thermalState
        }
    }

    func readLowPower() -> Bool {
        lock.withLock {
            recorded.append(Self.lowPowerRead)
            return lowPower
        }
    }

    func note(_ entry: String) {
        lock.withLock { recorded.append(entry) }
    }
}

/// 登録と外したことを偽物の OS の記録に残す知らせの係（知らせを届ける仕事は本物の係のまま）
private final class RecordingCenter: NotificationCenter, @unchecked Sendable {
    private let system: FakeSystem

    init(system: FakeSystem) {
        self.system = system
        super.init()
    }

    override func addObserver(
        forName name: NSNotification.Name?, object obj: Any?, queue: OperationQueue?,
        using block: @escaping @Sendable (Notification) -> Void
    ) -> NSObjectProtocol {
        system.noteRegistration()
        return super.addObserver(forName: name, object: obj, queue: queue, using: block)
    }

    override func removeObserver(_ observer: Any) {
        system.note(FakeSystem.removed)
        super.removeObserver(observer)
    }
}

// MARK: - わざと壊した作り（陽性対照用・このファイルの中だけ）

/// 1 か所だけ壊した端末の状態の部品。壊していない所は本物と同じ作り
/// （登録の前に温度を読む・登録の後で読み直す・聞き直す・段が前と変わったときだけ流す・メモリの警告は毎回流す・読むのをやめたら外す）
private final class FlawedDeviceConditions: SkyDeviceConditionsProviding, @unchecked Sendable {
    enum Flaw {
        /// 作ったときの値を覚えて、thermal・isLowPowerMode で返す
        case cachesValuesAtInit
        /// 知らせを受けても聞き直さず、登録のときの値を流す（段が同じかも比べない）
        case doesNotReread
        /// 温度の受け取りを低電力の名前で登録する
        case thermalNameMixedUp
        /// 低電力の受け取りを温度の名前で登録する
        case lowPowerNameMixedUp
        /// メモリの警告の受け取りを、背面に回ったときの名前で登録する
        case memoryNameMixedUp
        /// 1 つ目の流れを覚えて、2 回目からも同じ流れを返す
        case sharesStream
        /// 読むのをやめても受け取りを外さない
        case keepsObservers
        /// 段が同じでも、知らせのたびに流す
        case emitsUnchanged
        /// 登録してから温度を読む
        case readsAfterRegistering
        /// 登録の後で読み直さず、登録の前に読んだ値を前の値のまま使う
        case skipsRereadAfterRegistering
        /// 同じ流れで 2 回目からのメモリの警告を捨てる
        case dropsRepeatedMemoryWarnings
    }

    private let flaw: Flaw
    private let center: NotificationCenter
    private let system: FakeSystem
    private let cachedThermal: SkyThermalLevel
    private let cachedLowPower: Bool
    private let lock = NSLock()
    private var sharedStream: AsyncStream<SkyDeviceConditionEvent>?

    init(flaw: Flaw, center: NotificationCenter, system: FakeSystem) {
        self.flaw = flaw
        self.center = center
        self.system = system
        // 作ったときに読むのは、この壊し方のときだけ（ほかの壊し方で読むと、登録の前に読んだかの記録が狂う）
        if flaw == .cachesValuesAtInit {
            cachedThermal = SkyThermalLevel(system.readThermal())
            cachedLowPower = system.readLowPower()
        } else {
            cachedThermal = .normal
            cachedLowPower = false
        }
    }

    var thermal: SkyThermalLevel {
        flaw == .cachesValuesAtInit ? cachedThermal : SkyThermalLevel(system.readThermal())
    }

    var isLowPowerMode: Bool {
        flaw == .cachesValuesAtInit ? cachedLowPower : system.readLowPower()
    }

    func events() -> AsyncStream<SkyDeviceConditionEvent> {
        guard flaw == .sharesStream else { return makeStream() }
        return lock.withLock {
            if let sharedStream { return sharedStream }
            let stream = makeStream()
            sharedStream = stream
            return stream
        }
    }

    private func makeStream() -> AsyncStream<SkyDeviceConditionEvent> {
        let flaw = flaw
        let center = center
        let system = system
        return AsyncStream { continuation in
            let state = FlawedStreamState()
            let thermalName: NSNotification.Name = flaw == .thermalNameMixedUp
                ? .NSProcessInfoPowerStateDidChange : ProcessInfo.thermalStateDidChangeNotification
            let lowPowerName: NSNotification.Name = flaw == .lowPowerNameMixedUp
                ? ProcessInfo.thermalStateDidChangeNotification : .NSProcessInfoPowerStateDidChange
            let memoryName: NSNotification.Name = flaw == .memoryNameMixedUp
                ? UIApplication.didEnterBackgroundNotification : UIApplication.didReceiveMemoryWarningNotification

            if flaw != .readsAfterRegistering {
                state.setBaseline(thermal: SkyThermalLevel(system.readThermal()), lowPower: system.readLowPower())
            }
            let thermalToken = center.addObserver(forName: thermalName, object: nil, queue: nil) { _ in
                state.lock.withLock {
                    switch flaw {
                    case .doesNotReread:
                        continuation.yield(.thermalChanged(state.thermal))
                    case .emitsUnchanged:
                        continuation.yield(.thermalChanged(SkyThermalLevel(system.readThermal())))
                    default:
                        let now = SkyThermalLevel(system.readThermal())
                        guard now != state.thermal else { return }
                        state.thermal = now
                        continuation.yield(.thermalChanged(now))
                    }
                }
            }
            let lowPowerToken = center.addObserver(forName: lowPowerName, object: nil, queue: nil) { _ in
                state.lock.withLock {
                    switch flaw {
                    case .doesNotReread:
                        continuation.yield(.lowPowerChanged(state.lowPower))
                    case .emitsUnchanged:
                        continuation.yield(.lowPowerChanged(system.readLowPower()))
                    default:
                        let now = system.readLowPower()
                        guard now != state.lowPower else { return }
                        state.lowPower = now
                        continuation.yield(.lowPowerChanged(now))
                    }
                }
            }
            let memoryToken = center.addObserver(forName: memoryName, object: nil, queue: nil) { _ in
                state.lock.withLock {
                    if flaw == .dropsRepeatedMemoryWarnings {
                        guard !state.memoryWarned else { return }
                        state.memoryWarned = true
                    }
                    _ = continuation.yield(.memoryWarning)
                }
            }
            if flaw == .readsAfterRegistering {
                state.setBaseline(thermal: SkyThermalLevel(system.readThermal()), lowPower: system.readLowPower())
            }
            // 本物と同じ：登録の後で読み直して前の値を上書きする（この壊し方のときだけ読み直さない）
            if flaw != .skipsRereadAfterRegistering {
                state.setBaseline(thermal: SkyThermalLevel(system.readThermal()), lowPower: system.readLowPower())
            }
            state.tokens = [thermalToken, lowPowerToken, memoryToken]
            if flaw != .keepsObservers {
                continuation.onTermination = { _ in
                    let taken = state.takeTokens()
                    for token in taken {
                        center.removeObserver(token)
                    }
                }
            }
        }
    }
}

/// 壊した作りの 1 つの流れの前の値と札
private final class FlawedStreamState: @unchecked Sendable {
    let lock = NSLock()
    var thermal: SkyThermalLevel = .normal
    var lowPower = false
    /// この流れでメモリの警告を 1 回でも流したか（2 回目からを捨てる壊し方だけで使う）
    var memoryWarned = false
    var tokens: [NSObjectProtocol] = []

    func setBaseline(thermal: SkyThermalLevel, lowPower: Bool) {
        lock.withLock {
            self.thermal = thermal
            self.lowPower = lowPower
        }
    }

    func takeTokens() -> [NSObjectProtocol] {
        lock.withLock {
            let current = tokens
            tokens = []
            return current
        }
    }
}
