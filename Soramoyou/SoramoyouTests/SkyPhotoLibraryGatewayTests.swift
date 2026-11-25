//
//  SkyPhotoLibraryGatewayTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの、許可の口と PhotoKit を呼ぶ前の門のテスト（Kiro sky-photo-auto-album タスク 8.1）
//
//  - 本物の許可の口（PhotoKitSkyLibraryPermission）と PhotoKit は呼ばない。
//    テストはアプリの中で動くので、触ると OS の許可の画面で止まりうる
//  - 門の決まりを破った点を一覧に集める確かめを 3 つ作り、本物の門と、わざと壊した作りの両方に同じものを掛ける
//  - 名前に PositiveControl が付くテストが陽性対照。XCTExpectFailure で「本物と同じ確かめが失敗すること」を確かめ、
//    さらに見つけた破れの一覧が、壊した所の分だけであることを確かめる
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
