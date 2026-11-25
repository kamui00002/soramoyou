//
//  SkyPhotoLibraryGatewayTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの、許可の口と PhotoKit を呼ぶ前の門のテスト（Kiro sky-photo-auto-album タスク 8.1・8.2）
//
//  - 本物の許可の口（PhotoKitSkyLibraryPermission）と PhotoKit は呼ばない。
//    テストはアプリの中で動くので、触ると OS の許可の画面で止まりうる
//  - 門の決まりを破った点を一覧に集める確かめを 3 つ作り、本物の門と、わざと壊した作りの両方に同じものを掛ける
//  - 名前に PositiveControl が付くテストが陽性対照。XCTExpectFailure で「本物と同じ確かめが失敗すること」を確かめ、
//    さらに見つけた破れの一覧が、壊した所の分だけであることを確かめる
//  - タスク 8.2 で、読む操作（スキャンの対象・今もある写真）が門を通るかのテスト（SkyPhotoLibraryReaderTests）を足した。
//    偽物の許可の口をこのファイルで使い回すため、同じファイルに置く
//

import Foundation
@testable import Soramoyou
import XCTest

final class SkyPhotoLibraryGatewayTests: XCTestCase {
    /// 全写真でない 4 つの状態（4.4・4.8）
    private static let nonFullStates: [SkyLibraryAuthorization] = [.notDetermined, .restricted, .denied, .limited]

    // MARK: - 確かめ（本物の門にも、壊した作りにも同じものを掛ける）

    /// 全写真でない状態ごとに 1 回呼び、門の決まりを破った点を集める（空なら守れている）
    /// - PhotoKit を呼ぶ側（backend）を 1 度も呼ばない（4.4・4.8）
    /// - 許可を求めない（求めるのは説明の「続ける」からだけ・4.2・4.3）
    /// - permissionInsufficient(その状態) を投げる
    /// - 許可の状態を 1 回だけ読む
    private func blockingViolations(_ make: GateFactory) async -> [String] {
        var problems: [String] = []
        for state in Self.nonFullStates {
            let permission = FakePermission([state])
            let backend = CountingBackend()
            let gate = make(permission, backend)
            var thrown: Error?
            do {
                _ = try await gate.callBackend()
            } catch {
                thrown = error
            }
            let name = state.rawValue
            if backend.calls != 0 { problems.append("\(name): PhotoKit を呼んだ") }
            if permission.requests != 0 { problems.append("\(name): 許可を求めた") }
            if (thrown as? SkyAlbumError) != .permissionInsufficient(state) {
                problems.append("\(name): 許可が足りないを返さない")
            }
            if permission.reads != 1 { problems.append("\(name): 許可を読んだ回数が 1 でない") }
        }
        return problems
    }

    /// 全写真の許可で 1 回呼び、決まりを破った点を集める
    /// - PhotoKit を呼ぶ側を 1 回だけ呼び、その値をそのまま返す（いつも止める作りが緑に化けないため）
    /// - 許可を求めない・許可を 1 回だけ読む
    private func passThroughViolations(_ make: GateFactory) async -> [String] {
        var problems: [String] = []
        let permission = FakePermission([.authorized])
        let backend = CountingBackend()
        let gate = make(permission, backend)
        var value: Int?
        var thrown: Error?
        do {
            value = try await gate.callBackend()
        } catch {
            thrown = error
        }
        if backend.calls != 1 { problems.append("PhotoKit を 1 回だけ呼んでいない") }
        if value != CountingBackend.answer { problems.append("PhotoKit の値がそのまま返らない") }
        if thrown != nil { problems.append("エラーを投げた") }
        if permission.requests != 0 { problems.append("許可を求めた") }
        if permission.reads != 1 { problems.append("許可を読んだ回数が 1 でない") }
        return problems
    }

    /// 許可が「全写真 → 拒否」と変わったときに 2 回呼び、決まりを破った点を集める（許可を覚えないか・4.12）
    private func rereadViolations(_ make: GateFactory) async -> [String] {
        var problems: [String] = []
        let permission = FakePermission([.authorized, .denied])
        let backend = CountingBackend()
        let gate = make(permission, backend)
        let first = try? await gate.callBackend()
        var secondError: Error?
        do {
            _ = try await gate.callBackend()
        } catch {
            secondError = error
        }
        if first != CountingBackend.answer { problems.append("1 回目が通らない") }
        if (secondError as? SkyAlbumError) != .permissionInsufficient(.denied) { problems.append("2 回目が止まらない") }
        if backend.calls != 1 { problems.append("PhotoKit を呼んだ回数が 1 でない") }
        if permission.reads != 2 { problems.append("許可を読んだ回数が 2 でない") }
        return problems
    }

    // MARK: - 本物の門

    func testGateNeverCallsPhotoKitOrRequestsAccessUnlessFullAccess() async {
        let problems = await blockingViolations(RealGate.make)
        XCTAssertEqual(problems, [])
    }

    func testGateCallsPhotoKitOnceWithFullAccess() async {
        let problems = await passThroughViolations(RealGate.make)
        XCTAssertEqual(problems, [])
    }

    func testGateReadsAuthorizationOnEveryCall() async {
        let problems = await rereadViolations(RealGate.make)
        XCTAssertEqual(problems, [])
    }

    // MARK: - 陽性対照

    /// 陽性対照 A：許可を読まずに PhotoKit を呼ぶ作り（門を外した作り）では、4 つの状態すべてで破れが出る
    func testBlockingPositiveControlAUngatedGateCallsPhotoKit() async {
        let problems = await blockingViolations(UngatedGate.make)
        XCTExpectFailure("門を外した作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        let expected = Self.nonFullStates.flatMap { state in
            [
                "\(state.rawValue): PhotoKit を呼んだ",
                "\(state.rawValue): 許可が足りないを返さない",
                "\(state.rawValue): 許可を読んだ回数が 1 でない",
            ]
        }
        XCTAssertEqual(problems, expected)
    }

    /// 陽性対照 B：限定アクセスも通す作りでは、限定アクセスの破れだけが出る
    func testBlockingPositiveControlBLimitedPassingGateCallsPhotoKitOnLimited() async {
        let problems = await blockingViolations(LimitedPassingGate.make)
        XCTExpectFailure("限定アクセスも通す作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["limited: PhotoKit を呼んだ", "limited: 許可が足りないを返さない"])
    }

    /// 陽性対照 C：未決定なら門の中で許可を求める作りでは、未決定で「許可を求めた」だけが出る
    func testBlockingPositiveControlCRequestingGateRequestsAccessWhenNotDetermined() async {
        let problems = await blockingViolations(RequestingGate.make)
        XCTExpectFailure("許可を求める作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["notDetermined: 許可を求めた"])
    }

    /// 陽性対照 D：いつも止める作りでは、全写真の許可でも PhotoKit に届かない
    func testPassThroughPositiveControlDAlwaysBlockingGateNeverCallsPhotoKit() async {
        let problems = await passThroughViolations(AlwaysBlockingGate.make)
        XCTExpectFailure("いつも止める作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["PhotoKit を 1 回だけ呼んでいない", "PhotoKit の値がそのまま返らない", "エラーを投げた"])
    }

    /// 陽性対照 E：最初の 1 回だけ許可を読んで覚える作りでは、拒否に変わった 2 回目も通ってしまう
    func testRereadPositiveControlERememberingGateLetsSecondCallThrough() async {
        let problems = await rereadViolations(RememberingGate.make)
        XCTExpectFailure("許可を覚える作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["2 回目が止まらない", "PhotoKit を呼んだ回数が 1 でない", "許可を読んだ回数が 2 でない"])
    }
}

// MARK: - 確かめに掛ける門の形（このファイルの中だけ）

/// 本物の門も壊した作りも、この形に合わせて確かめに掛ける
private protocol GateUnderTest {
    /// PhotoKit を呼ぶ操作を 1 回行い、PhotoKit を呼ぶ側が返した値を返す
    func callBackend() async throws -> Int
}

/// 偽物の許可の口と、数える backend から、確かめる門を作る
private typealias GateFactory = (FakePermission, CountingBackend) -> any GateUnderTest

/// 本物の門（SkyPhotoKitGate）を、確かめの形に合わせたもの
private struct RealGate: GateUnderTest {
    let gate: SkyPhotoKitGate<CountingBackend>

    static func make(_ permission: FakePermission, _ backend: CountingBackend) -> any GateUnderTest {
        RealGate(gate: SkyPhotoKitGate(permission: permission, backend: backend))
    }

    func callBackend() async throws -> Int {
        try await gate.callPhotoKit { backend in backend.touch() }
    }
}

// MARK: - 偽物（このファイルの中だけ）

/// 決まった順に許可の状態を返し、読まれた回数と求められた回数を数える偽物（最後の状態を使い続ける）
private final class FakePermission: SkyLibraryPermissionProviding, @unchecked Sendable {
    private let lock = NSLock()
    private let states: [SkyLibraryAuthorization]
    private var readCount = 0
    private var requestCount = 0

    init(_ states: [SkyLibraryAuthorization]) {
        self.states = states
    }

    var reads: Int { lock.withLock { readCount } }
    var requests: Int { lock.withLock { requestCount } }

    func currentStatus() -> SkyLibraryAuthorization {
        lock.withLock {
            let state = states[min(readCount, states.count - 1)]
            readCount += 1
            return state
        }
    }

    /// 求められた回数を数えるだけ。OS の画面は出さない（返す状態は拒否）
    func requestFullAccess() async -> SkyLibraryAuthorization {
        lock.withLock { requestCount += 1 }
        return .denied
    }
}

/// PhotoKit を呼ぶ側の偽物。呼ばれた回数を数え、決まった値を返す
private final class CountingBackend: @unchecked Sendable {
    /// 呼ばれたときに返す値（門がそのまま返すかを見るため）
    static let answer = 42

    private let lock = NSLock()
    private var count = 0

    var calls: Int { lock.withLock { count } }

    func touch() -> Int {
        lock.withLock { count += 1 }
        return Self.answer
    }
}

// MARK: - 壊した作り（陽性対照・このファイルの中だけ）

/// 陽性対照 A：許可を読まずに PhotoKit を呼ぶ作り
private struct UngatedGate: GateUnderTest {
    let permission: FakePermission
    let backend: CountingBackend

    static func make(_ permission: FakePermission, _ backend: CountingBackend) -> any GateUnderTest {
        UngatedGate(permission: permission, backend: backend)
    }

    func callBackend() async throws -> Int {
        backend.touch()
    }
}

/// 陽性対照 B：限定アクセスも通す作り（既存の写真選びの「読めるか」の判定を、門に持ち込んだ形）
private struct LimitedPassingGate: GateUnderTest {
    let permission: FakePermission
    let backend: CountingBackend

    static func make(_ permission: FakePermission, _ backend: CountingBackend) -> any GateUnderTest {
        LimitedPassingGate(permission: permission, backend: backend)
    }

    func callBackend() async throws -> Int {
        let state = permission.currentStatus()
        guard state == .authorized || state == .limited else {
            throw SkyAlbumError.permissionInsufficient(state)
        }
        return backend.touch()
    }
}

/// 陽性対照 C：未決定なら門の中で許可を求める作り（止めはするが、勝手に OS の画面を出す）
private struct RequestingGate: GateUnderTest {
    let permission: FakePermission
    let backend: CountingBackend

    static func make(_ permission: FakePermission, _ backend: CountingBackend) -> any GateUnderTest {
        RequestingGate(permission: permission, backend: backend)
    }

    func callBackend() async throws -> Int {
        let state = permission.currentStatus()
        if state == .notDetermined {
            _ = await permission.requestFullAccess()
        }
        guard state == .authorized else {
            throw SkyAlbumError.permissionInsufficient(state)
        }
        return backend.touch()
    }
}

/// 陽性対照 D：全写真の許可があっても必ず止める作り
private struct AlwaysBlockingGate: GateUnderTest {
    let permission: FakePermission
    let backend: CountingBackend

    static func make(_ permission: FakePermission, _ backend: CountingBackend) -> any GateUnderTest {
        AlwaysBlockingGate(permission: permission, backend: backend)
    }

    func callBackend() async throws -> Int {
        throw SkyAlbumError.permissionInsufficient(permission.currentStatus())
    }
}

/// 陽性対照 E：最初の 1 回だけ許可を読んで覚える作り
private final class RememberingGate: GateUnderTest, @unchecked Sendable {
    private let lock = NSLock()
    private let permission: FakePermission
    private let backend: CountingBackend
    private var remembered: SkyLibraryAuthorization?

    init(permission: FakePermission, backend: CountingBackend) {
        self.permission = permission
        self.backend = backend
    }

    static func make(_ permission: FakePermission, _ backend: CountingBackend) -> any GateUnderTest {
        RememberingGate(permission: permission, backend: backend)
    }

    func callBackend() async throws -> Int {
        let state: SkyLibraryAuthorization = lock.withLock {
            let state = remembered ?? permission.currentStatus()
            remembered = state
            return state
        }
        guard state == .authorized else {
            throw SkyAlbumError.permissionInsufficient(state)
        }
        return backend.touch()
    }
}

// MARK: - 読む操作が門を通るか（タスク 8.2）

/// 読む操作（スキャンの対象・今もある写真）が、どれも門を通って PhotoKit を呼ぶかのテスト
///
/// - 全写真でない 4 つの状態で、どの操作も PhotoKit を呼ぶ側を 1 度も呼ばず、許可を求めず、
///   値を返さずに permissionInsufficient(その状態) を投げる（4.4・4.8）
/// - 全写真の許可では、その操作の側を 1 回だけ呼び、引数と値をそのまま渡す
/// - 陽性対照は、片方の操作だけ門を通さない作り・門のエラーを空の集合に直す作り・引数を取り替える作り・
///   読む前に許可を求める作り・いつも止める作り・スキャンのついでに今もある写真も確かめる作り
///   （確かめのどの行も、どれかの陽性対照で赤になるようにする）
final class SkyPhotoLibraryReaderTests: XCTestCase {
    /// 全写真でない 4 つの状態（4.4・4.8）
    private static let nonFullStates: [SkyLibraryAuthorization] = [.notDetermined, .restricted, .denied, .limited]

    // MARK: - 確かめ（本物の読み手にも、壊した作りにも同じものを掛ける）

    /// 全写真でない状態ごと・操作ごとに 1 回呼び、決まりを破った点を集める（空なら守れている）
    private func blockingViolations(_ make: ReaderFactory) async -> [String] {
        var problems: [String] = []
        for operation in ReaderOperation.allCases {
            for state in Self.nonFullStates {
                let permission = FakePermission([state])
                let backend = RecordingReadingBackend()
                let reader = make(permission, backend)
                var returned = false
                var thrown: Error?
                do {
                    _ = try await operation.invoke(on: reader)
                    returned = true
                } catch {
                    thrown = error
                }
                let name = "\(operation.rawValue)/\(state.rawValue)"
                if backend.calls != 0 { problems.append("\(name): PhotoKit を呼んだ") }
                if permission.requests != 0 { problems.append("\(name): 許可を求めた") }
                if returned { problems.append("\(name): 値を返した") }
                if (thrown as? SkyAlbumError) != .permissionInsufficient(state) {
                    problems.append("\(name): 許可が足りないを返さない")
                }
                if permission.reads != 1 { problems.append("\(name): 許可を読んだ回数が 1 でない") }
            }
        }
        return problems
    }

    /// 全写真の許可で操作ごとに 1 回呼び、決まりを破った点を集める
    /// - その操作の側を 1 回だけ呼び、ほかの操作の側を呼ばない
    /// - 引数（範囲・識別子の集合）と、PhotoKit の側が返した値をそのまま渡す
    /// - エラーを投げない・許可を求めない・許可を 1 回だけ読む
    private func passThroughViolations(_ make: ReaderFactory) async -> [String] {
        var problems: [String] = []
        for operation in ReaderOperation.allCases {
            let permission = FakePermission([.authorized])
            let backend = RecordingReadingBackend()
            let reader = make(permission, backend)
            var value: [SkyPhotoID]?
            var thrown: Error?
            do {
                value = try await operation.invoke(on: reader)
            } catch {
                thrown = error
            }
            let name = operation.rawValue
            if backend.calls(of: operation) != 1 { problems.append("\(name): PhotoKit の側を 1 回だけ呼んでいない") }
            if backend.calls != backend.calls(of: operation) { problems.append("\(name): ほかの操作の側を呼んだ") }
            if !backend.receivedExpectedArgument(of: operation) { problems.append("\(name): 引数がそのまま渡らない") }
            if value != operation.expectedValue { problems.append("\(name): 値がそのまま返らない") }
            if thrown != nil { problems.append("\(name): エラーを投げた") }
            if permission.requests != 0 { problems.append("\(name): 許可を求めた") }
            if permission.reads != 1 { problems.append("\(name): 許可を読んだ回数が 1 でない") }
        }
        return problems
    }

    // MARK: - 本物の読み手

    func testReaderNeverCallsPhotoKitOrRequestsAccessUnlessFullAccess() async {
        let problems = await blockingViolations(RealReader.make)
        XCTAssertEqual(problems, [])
    }

    func testReaderPassesArgumentsAndValuesThroughWithFullAccess() async {
        let problems = await passThroughViolations(RealReader.make)
        XCTAssertEqual(problems, [])
    }

    // MARK: - 陽性対照

    /// 陽性対照 A：スキャンの対象だけ門を通さない作りでは、スキャンの対象の 4 つの状態だけで破れが出る
    func testBlockingPositiveControlAUngatedScanTargets() async {
        let problems = await blockingViolations(PartlyUngatedReader.maker(ungated: .scanTargets))
        XCTExpectFailure("スキャンの対象が門を通らない作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, Self.ungatedProblems(of: .scanTargets))
    }

    /// 陽性対照 B：今もある写真だけ門を通さない作りでは、今もある写真の 4 つの状態だけで破れが出る
    func testBlockingPositiveControlBUngatedExistingIDs() async {
        let problems = await blockingViolations(PartlyUngatedReader.maker(ungated: .existingIDs))
        XCTExpectFailure("今もある写真が門を通らない作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, Self.ungatedProblems(of: .existingIDs))
    }

    /// 陽性対照 C：今もある写真で門のエラーを空の集合に直す作りでは、「全部消えた」を返してしまう
    func testBlockingPositiveControlCExistingIDsSwallowsGateError() async {
        let problems = await blockingViolations(SwallowingReader.make)
        XCTExpectFailure("門のエラーを空の集合に直す作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        let expected = Self.nonFullStates.flatMap { state in
            [
                "existingIDs/\(state.rawValue): 値を返した",
                "existingIDs/\(state.rawValue): 許可が足りないを返さない",
            ]
        }
        XCTAssertEqual(problems, expected)
    }

    /// 陽性対照 D：スキャンの範囲を決めた値に取り替える作りでは、引数がそのまま渡らない
    func testPassThroughPositiveControlDScopeReplacingReader() async {
        let problems = await passThroughViolations(ScopeReplacingReader.make)
        XCTExpectFailure("範囲を取り替える作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["scanTargets: 引数がそのまま渡らない"])
    }

    /// 陽性対照 E：読む前に許可を求める作りでは、全写真でない 4 つの状態のどれでも「許可を求めた」が出る
    func testBlockingPositiveControlERequestingReader() async {
        let problems = await blockingViolations(RequestingReader.make)
        XCTExpectFailure("読む前に許可を求める作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        let expected = ReaderOperation.allCases.flatMap { operation in
            Self.nonFullStates.map { state in "\(operation.rawValue)/\(state.rawValue): 許可を求めた" }
        }
        XCTAssertEqual(problems, expected)
    }

    /// 陽性対照 F：読む前に許可を求める作りでは、全写真の許可のときも「許可を求めた」が出る
    func testPassThroughPositiveControlFRequestingReader() async {
        let problems = await passThroughViolations(RequestingReader.make)
        XCTExpectFailure("読む前に許可を求める作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["scanTargets: 許可を求めた", "existingIDs: 許可を求めた"])
    }

    /// 陽性対照 G：いつも止める作りでは、全写真の許可でも呼ばず・渡さず・返さず・投げ・許可を読まない
    func testPassThroughPositiveControlGAlwaysBlockingReader() async {
        let problems = await passThroughViolations(AlwaysBlockingReader.make)
        XCTExpectFailure("いつも止める作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        let expected = ReaderOperation.allCases.flatMap { operation in
            [
                "\(operation.rawValue): PhotoKit の側を 1 回だけ呼んでいない",
                "\(operation.rawValue): 引数がそのまま渡らない",
                "\(operation.rawValue): 値がそのまま返らない",
                "\(operation.rawValue): エラーを投げた",
                "\(operation.rawValue): 許可を読んだ回数が 1 でない",
            ]
        }
        XCTAssertEqual(problems, expected)
    }

    /// 陽性対照 H：スキャンのついでに今もある写真も確かめる作りでは、ほかの操作の側を呼び、許可を 2 回読む
    func testPassThroughPositiveControlHScanAlsoChecksExisting() async {
        let problems = await passThroughViolations(ScanAlsoCheckingReader.make)
        XCTExpectFailure("スキャンのついでにほかの操作を呼ぶ作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["scanTargets: ほかの操作の側を呼んだ", "scanTargets: 許可を読んだ回数が 1 でない"])
    }

    /// 門を通さない操作で出るはずの破れ（陽性対照 A・B の答え）
    private static func ungatedProblems(of operation: ReaderOperation) -> [String] {
        nonFullStates.flatMap { state in
            [
                "\(operation.rawValue)/\(state.rawValue): PhotoKit を呼んだ",
                "\(operation.rawValue)/\(state.rawValue): 値を返した",
                "\(operation.rawValue)/\(state.rawValue): 許可が足りないを返さない",
                "\(operation.rawValue)/\(state.rawValue): 許可を読んだ回数が 1 でない",
            ]
        }
    }
}

// MARK: - 読み手のテストの道具（このファイルの中だけ）

/// 確かめる読む操作
private enum ReaderOperation: String, CaseIterable {
    case scanTargets, existingIDs

    /// 渡す範囲。決めた値と違う値にする（取り替えた作りを見分けるため）
    static let passedScope: SkyScanScope = {
        var scope = SkyAlbumConfiguration.decided(runsIOS17OrLater: true).scanScope
        scope.includesHiddenPhotos = true
        scope.maximumCount = 7
        return scope
    }()

    /// 渡す識別子の集合
    static let passedIDs: Set<SkyPhotoID> = [
        SkyPhotoID(rawValue: "photo-a"), SkyPhotoID(rawValue: "photo-b"), SkyPhotoID(rawValue: "photo-c"),
    ]

    /// 操作を 1 回呼び、返った値を比べられる形（識別子の並び）にする
    func invoke(on reader: any SkyPhotoLibraryReading) async throws -> [SkyPhotoID] {
        switch self {
        case .scanTargets:
            try await reader.scanTargets(scope: Self.passedScope)
        case .existingIDs:
            try await reader.existingIDs(among: Self.passedIDs).sorted { $0.rawValue < $1.rawValue }
        }
    }

    /// PhotoKit の側が返した値が、そのまま返ったときの形
    var expectedValue: [SkyPhotoID] {
        switch self {
        case .scanTargets:
            RecordingReadingBackend.scanAnswer
        case .existingIDs:
            RecordingReadingBackend.existingAnswer.sorted { $0.rawValue < $1.rawValue }
        }
    }
}

/// 偽物の許可の口と、記録する PhotoKit の側から、確かめる読み手を作る
private typealias ReaderFactory = (FakePermission, RecordingReadingBackend) -> any SkyPhotoLibraryReading

/// 本物の読み手（SkyPhotoLibraryReader）を作る
private enum RealReader {
    static func make(_ permission: FakePermission, _ backend: RecordingReadingBackend) -> any SkyPhotoLibraryReading {
        SkyPhotoLibraryReader(permission: permission, backend: backend)
    }
}

/// PhotoKit を呼ぶ側の偽物。操作ごとに呼ばれた回数と、受け取った引数を記録し、決まった値を返す
private final class RecordingReadingBackend: SkyPhotoKitReadingBackend, @unchecked Sendable {
    /// スキャンの対象として返す値
    static let scanAnswer = [SkyPhotoID(rawValue: "photo-x"), SkyPhotoID(rawValue: "photo-y")]
    /// 今もある写真として返す値（渡した集合の一部）
    static let existingAnswer: Set<SkyPhotoID> = [SkyPhotoID(rawValue: "photo-b")]

    private let lock = NSLock()
    private var scanCount = 0
    private var existingCount = 0
    private var scopes: [SkyScanScope] = []
    private var idSets: [Set<SkyPhotoID>] = []

    /// どの操作の側でも、呼ばれた回数の合計
    var calls: Int { lock.withLock { scanCount + existingCount } }

    /// その操作の側が呼ばれた回数
    func calls(of operation: ReaderOperation) -> Int {
        lock.withLock {
            switch operation {
            case .scanTargets: scanCount
            case .existingIDs: existingCount
            }
        }
    }

    /// その操作の側が、渡した引数をそのまま受け取ったか（1 回だけ呼ばれたときに見る）
    func receivedExpectedArgument(of operation: ReaderOperation) -> Bool {
        lock.withLock {
            switch operation {
            case .scanTargets: scopes == [ReaderOperation.passedScope]
            case .existingIDs: idSets == [ReaderOperation.passedIDs]
            }
        }
    }

    func fetchScanTargets(scope: SkyScanScope) -> [SkyPhotoID] {
        lock.withLock {
            scanCount += 1
            scopes.append(scope)
        }
        return Self.scanAnswer
    }

    func fetchExistingIDs(among ids: Set<SkyPhotoID>) -> Set<SkyPhotoID> {
        lock.withLock {
            existingCount += 1
            idSets.append(ids)
        }
        return Self.existingAnswer
    }
}

// MARK: - 壊した読み手（陽性対照・このファイルの中だけ）

/// 陽性対照 A・B：片方の操作だけ門を通さず、PhotoKit の側を直に呼ぶ作り
private struct PartlyUngatedReader: SkyPhotoLibraryReading {
    let gated: SkyPhotoLibraryReader<RecordingReadingBackend>
    let backend: RecordingReadingBackend
    let ungated: ReaderOperation

    static func maker(ungated: ReaderOperation) -> ReaderFactory {
        { permission, backend in
            PartlyUngatedReader(
                gated: SkyPhotoLibraryReader(permission: permission, backend: backend),
                backend: backend,
                ungated: ungated
            )
        }
    }

    func scanTargets(scope: SkyScanScope) async throws -> [SkyPhotoID] {
        if ungated == .scanTargets {
            return backend.fetchScanTargets(scope: scope)
        }
        return try await gated.scanTargets(scope: scope)
    }

    func existingIDs(among ids: Set<SkyPhotoID>) async throws -> Set<SkyPhotoID> {
        if ungated == .existingIDs {
            return backend.fetchExistingIDs(among: ids)
        }
        return try await gated.existingIDs(among: ids)
    }
}

/// 陽性対照 C：今もある写真で、門のエラーを空の集合に直す作り
private struct SwallowingReader: SkyPhotoLibraryReading {
    let gated: SkyPhotoLibraryReader<RecordingReadingBackend>

    static func make(_ permission: FakePermission, _ backend: RecordingReadingBackend) -> any SkyPhotoLibraryReading {
        SwallowingReader(gated: SkyPhotoLibraryReader(permission: permission, backend: backend))
    }

    func scanTargets(scope: SkyScanScope) async throws -> [SkyPhotoID] {
        try await gated.scanTargets(scope: scope)
    }

    func existingIDs(among ids: Set<SkyPhotoID>) async throws -> Set<SkyPhotoID> {
        do {
            return try await gated.existingIDs(among: ids)
        } catch {
            return []
        }
    }
}

/// 陽性対照 D：スキャンの範囲を、渡された値でなく決めた値に取り替えて呼ぶ作り
private struct ScopeReplacingReader: SkyPhotoLibraryReading {
    let gated: SkyPhotoLibraryReader<RecordingReadingBackend>

    static func make(_ permission: FakePermission, _ backend: RecordingReadingBackend) -> any SkyPhotoLibraryReading {
        ScopeReplacingReader(gated: SkyPhotoLibraryReader(permission: permission, backend: backend))
    }

    func scanTargets(scope _: SkyScanScope) async throws -> [SkyPhotoID] {
        try await gated.scanTargets(scope: SkyAlbumConfiguration.decided(runsIOS17OrLater: true).scanScope)
    }

    func existingIDs(among ids: Set<SkyPhotoID>) async throws -> Set<SkyPhotoID> {
        try await gated.existingIDs(among: ids)
    }
}

/// 陽性対照 E・F：読む前に、いつも全写真の許可を求めてから門を通す作り
private struct RequestingReader: SkyPhotoLibraryReading {
    let permission: FakePermission
    let gated: SkyPhotoLibraryReader<RecordingReadingBackend>

    static func make(_ permission: FakePermission, _ backend: RecordingReadingBackend) -> any SkyPhotoLibraryReading {
        RequestingReader(permission: permission, gated: SkyPhotoLibraryReader(permission: permission, backend: backend))
    }

    func scanTargets(scope: SkyScanScope) async throws -> [SkyPhotoID] {
        _ = await permission.requestFullAccess()
        return try await gated.scanTargets(scope: scope)
    }

    func existingIDs(among ids: Set<SkyPhotoID>) async throws -> Set<SkyPhotoID> {
        _ = await permission.requestFullAccess()
        return try await gated.existingIDs(among: ids)
    }
}

/// 陽性対照 G：許可を読まず、PhotoKit の側も呼ばずに、いつも「許可が足りない」を投げる作り
private struct AlwaysBlockingReader: SkyPhotoLibraryReading {
    static func make(_: FakePermission, _: RecordingReadingBackend) -> any SkyPhotoLibraryReading {
        AlwaysBlockingReader()
    }

    func scanTargets(scope _: SkyScanScope) async throws -> [SkyPhotoID] {
        throw SkyAlbumError.permissionInsufficient(.denied)
    }

    func existingIDs(among _: Set<SkyPhotoID>) async throws -> Set<SkyPhotoID> {
        throw SkyAlbumError.permissionInsufficient(.denied)
    }
}

/// 陽性対照 H：スキャンの対象を取る前に、ついでに今もある写真も（空の集合で）確かめる作り
private struct ScanAlsoCheckingReader: SkyPhotoLibraryReading {
    let gated: SkyPhotoLibraryReader<RecordingReadingBackend>

    static func make(_ permission: FakePermission, _ backend: RecordingReadingBackend) -> any SkyPhotoLibraryReading {
        ScanAlsoCheckingReader(gated: SkyPhotoLibraryReader(permission: permission, backend: backend))
    }

    func scanTargets(scope: SkyScanScope) async throws -> [SkyPhotoID] {
        _ = try await gated.existingIDs(among: [])
        return try await gated.scanTargets(scope: scope)
    }

    func existingIDs(among ids: Set<SkyPhotoID>) async throws -> Set<SkyPhotoID> {
        try await gated.existingIDs(among: ids)
    }
}
