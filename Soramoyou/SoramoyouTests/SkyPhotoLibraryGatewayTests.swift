//
//  SkyPhotoLibraryGatewayTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの、許可の口と PhotoKit を呼ぶ前の門のテスト（Kiro sky-photo-auto-album タスク 8.1〜8.4）
//
//  - 本物の許可の口（PhotoKitSkyLibraryPermission）と PhotoKit は呼ばない。
//    テストはアプリの中で動くので、触ると OS の許可の画面で止まりうる
//  - 門の決まりを破った点を一覧に集める確かめを 3 つ作り、本物の門と、わざと壊した作りの両方に同じものを掛ける
//  - 名前に PositiveControl が付くテストが陽性対照。XCTExpectFailure で「本物と同じ確かめが失敗すること」を確かめ、
//    さらに見つけた破れの一覧が、壊した所の分だけであることを確かめる
//  - タスク 8.2 で、読む操作（スキャンの対象・今もある写真）が門を通るかのテスト（SkyPhotoLibraryReaderTests）を足した。
//    偽物の許可の口をこのファイルで使い回すため、同じファイルに置く
//  - タスク 8.3 で、画像を取り出す操作（判定用の画像・縮小画像）が門を通るかのテスト（SkyPhotoLibraryImageReaderTests）を
//    足した。8.2 の確かめは「投げる」「識別子の並びを返す」が前提なので、別の確かめにした
//  - タスク 8.4 で、アルバムの操作（ID で読む・名前で探す・作る）が門を通るかのテスト（SkyAlbumAccessorTests）を足した。
//    アルバムの操作は別の約束（SkyAlbumAccessing）なので、偽物と確かめも別にした（偽物の許可の口は使い回す）
//

import Foundation
import Photos
@testable import Soramoyou
import UIKit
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
    /// 判定用の画像として返す値（タスク 8.3。向きと縮小版の印も、そのまま返るかを見る）
    static let imageAnswer = SkyClassificationImage(cgImage: SkyTestImages.first, orientation: .right, isDegraded: true)
    /// 縮小画像として返す値（タスク 8.3）
    static let thumbnailAnswer = UIImage(cgImage: SkyTestImages.second)

    private let lock = NSLock()
    private var scanCount = 0
    private var existingCount = 0
    private var imageCount = 0
    private var thumbnailCount = 0
    private var scopes: [SkyScanScope] = []
    private var idSets: [Set<SkyPhotoID>] = []
    private var imageArguments: [ImageArguments] = []
    private var thumbnailArguments: [ThumbnailArguments] = []

    /// 判定用の画像の操作が受け取った引数
    struct ImageArguments: Equatable {
        let id: SkyPhotoID
        let longSide: Int
        let acceptsDegraded: Bool
    }

    /// 縮小画像の操作が受け取った引数
    struct ThumbnailArguments: Equatable {
        let id: SkyPhotoID
        let pixelSize: CGSize
    }

    /// どの操作の側でも、呼ばれた回数の合計（タスク 8.3 の 2 つの操作も数える）
    var calls: Int { lock.withLock { scanCount + existingCount + imageCount + thumbnailCount } }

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

    /// その画像の操作の側が呼ばれた回数（タスク 8.3）
    func calls(of operation: ImageReaderOperation) -> Int {
        lock.withLock {
            switch operation {
            case .classificationImage: imageCount
            case .thumbnail: thumbnailCount
            }
        }
    }

    /// その画像の操作の側が、渡した引数をそのまま受け取ったか（1 回だけ呼ばれたときに見る・タスク 8.3）
    func receivedExpectedArgument(of operation: ImageReaderOperation) -> Bool {
        lock.withLock {
            switch operation {
            case .classificationImage: imageArguments == [ImageReaderOperation.passedImageArguments]
            case .thumbnail: thumbnailArguments == [ImageReaderOperation.passedThumbnailArguments]
            }
        }
    }

    func fetchClassificationImage(for id: SkyPhotoID, longSide: Int, acceptsDegraded: Bool) async -> SkyImageFetchOutcome {
        lock.withLock {
            imageCount += 1
            imageArguments.append(ImageArguments(id: id, longSide: longSide, acceptsDegraded: acceptsDegraded))
        }
        return .image(Self.imageAnswer)
    }

    func fetchThumbnail(for id: SkyPhotoID, pixelSize: CGSize) async -> UIImage? {
        lock.withLock {
            thumbnailCount += 1
            thumbnailArguments.append(ThumbnailArguments(id: id, pixelSize: pixelSize))
        }
        return Self.thumbnailAnswer
    }
}

// MARK: - 壊した読み手（陽性対照・このファイルの中だけ）

/// 陽性対照 A・B：片方の操作だけ門を通さず、PhotoKit の側を直に呼ぶ作り
private struct PartlyUngatedReader: ForwardsImageOperations {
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
private struct SwallowingReader: ForwardsImageOperations {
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
private struct ScopeReplacingReader: ForwardsImageOperations {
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
private struct RequestingReader: ForwardsImageOperations {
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

    // 画像の 2 つの操作（タスク 8.3）は 8.2 の確かめでは呼ばれない。いつも止める形にそろえておく
    func classificationImage(for _: SkyPhotoID, longSide _: Int, acceptsDegraded _: Bool) async -> SkyImageFetchOutcome {
        .failed(.permissionInsufficient(.denied))
    }

    func thumbnail(for _: SkyPhotoID, pixelSize _: CGSize) async -> UIImage? {
        nil
    }
}

/// 陽性対照 H：スキャンの対象を取る前に、ついでに今もある写真も（空の集合で）確かめる作り
private struct ScanAlsoCheckingReader: ForwardsImageOperations {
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

// MARK: - 壊した読み手が、壊していない操作を素通しする形（このファイルの中だけ）

/// 8.2 の壊した読み手が、タスク 8.3 で足した画像の 2 つの操作を、門で包んだ読み手へそのまま渡す形。
/// 8.2 の確かめでは画像の操作は呼ばれないので、ここでは壊さない
private protocol ForwardsImageOperations: SkyPhotoLibraryReading {
    var gated: SkyPhotoLibraryReader<RecordingReadingBackend> { get }
}

extension ForwardsImageOperations {
    func classificationImage(for id: SkyPhotoID, longSide: Int, acceptsDegraded: Bool) async -> SkyImageFetchOutcome {
        await gated.classificationImage(for: id, longSide: longSide, acceptsDegraded: acceptsDegraded)
    }

    func thumbnail(for id: SkyPhotoID, pixelSize: CGSize) async -> UIImage? {
        await gated.thumbnail(for: id, pixelSize: pixelSize)
    }
}

/// 8.3 の壊した読み手が、スキャンの対象と今もある写真の 2 つの操作を、門で包んだ読み手へそのまま渡す形。
/// 8.3 の確かめではこの 2 つは呼ばれないので、ここでは壊さない
private protocol ForwardsListOperations: SkyPhotoLibraryReading {
    var gated: SkyPhotoLibraryReader<RecordingReadingBackend> { get }
}

extension ForwardsListOperations {
    func scanTargets(scope: SkyScanScope) async throws -> [SkyPhotoID] {
        try await gated.scanTargets(scope: scope)
    }

    func existingIDs(among ids: Set<SkyPhotoID>) async throws -> Set<SkyPhotoID> {
        try await gated.existingIDs(among: ids)
    }
}

// MARK: - 画像を取り出す操作が門を通るか（タスク 8.3）

/// 画像を取り出す操作（判定用の画像・縮小画像）が、どちらも門を通って PhotoKit を呼ぶかのテスト
///
/// - 全写真でない 4 つの状態で、どちらの操作も PhotoKit を呼ぶ側を 1 度も呼ばず、許可を求めない（4.4・4.8）。
///   投げない操作なので、判定用の画像は failed(permissionInsufficient(その状態)) を、縮小画像は nil を返す
/// - 全写真の許可では、その操作の側を 1 回だけ呼び、引数と値をそのまま渡す
/// - 陽性対照は、片方の操作だけ門を通さない作り・門のエラーを「端末に無い」に直す作り・状態を取り替える作り・
///   引数を決めた値に取り替える作り・読む前に許可を求める作り・いつも止める作り・判定用の画像のついでに縮小画像も取る作り
///   （確かめのどの行も、どれかの陽性対照で赤になるようにする）
final class SkyPhotoLibraryImageReaderTests: XCTestCase {
    /// 全写真でない 4 つの状態（4.4・4.8）
    private static let nonFullStates: [SkyLibraryAuthorization] = [.notDetermined, .restricted, .denied, .limited]

    // MARK: - 確かめ（本物の読み手にも、壊した作りにも同じものを掛ける）

    /// 全写真でない状態ごと・操作ごとに 1 回呼び、決まりを破った点を集める（空なら守れている）
    private func blockingViolations(_ make: ReaderFactory) async -> [String] {
        var problems: [String] = []
        for operation in ImageReaderOperation.allCases {
            for state in Self.nonFullStates {
                let permission = FakePermission([state])
                let backend = RecordingReadingBackend()
                let reader = make(permission, backend)
                let result = await operation.invoke(on: reader)
                let name = "\(operation.rawValue)/\(state.rawValue)"
                if backend.calls != 0 { problems.append("\(name): PhotoKit を呼んだ") }
                if permission.requests != 0 { problems.append("\(name): 許可を求めた") }
                if result != operation.blockedResult(state) { problems.append("\(name): 止めたときの値でない") }
                if permission.reads != 1 { problems.append("\(name): 許可を読んだ回数が 1 でない") }
            }
        }
        return problems
    }

    /// 全写真の許可で操作ごとに 1 回呼び、決まりを破った点を集める
    /// - その操作の側を 1 回だけ呼び、ほかの操作の側を呼ばない
    /// - 引数（写真・長辺・縮小版を許すか・大きさ）と、PhotoKit の側が返した値をそのまま渡す
    /// - 許可を求めない・許可を 1 回だけ読む
    private func passThroughViolations(_ make: ReaderFactory) async -> [String] {
        var problems: [String] = []
        for operation in ImageReaderOperation.allCases {
            let permission = FakePermission([.authorized])
            let backend = RecordingReadingBackend()
            let reader = make(permission, backend)
            let result = await operation.invoke(on: reader)
            let name = operation.rawValue
            if backend.calls(of: operation) != 1 { problems.append("\(name): PhotoKit の側を 1 回だけ呼んでいない") }
            if backend.calls != backend.calls(of: operation) { problems.append("\(name): ほかの操作の側を呼んだ") }
            if !backend.receivedExpectedArgument(of: operation) { problems.append("\(name): 引数がそのまま渡らない") }
            if result != operation.expectedValue { problems.append("\(name): 値がそのまま返らない") }
            if permission.requests != 0 { problems.append("\(name): 許可を求めた") }
            if permission.reads != 1 { problems.append("\(name): 許可を読んだ回数が 1 でない") }
        }
        return problems
    }

    // MARK: - 本物の読み手

    func testImageReaderNeverCallsPhotoKitOrRequestsAccessUnlessFullAccess() async {
        let problems = await blockingViolations(RealReader.make)
        XCTAssertEqual(problems, [])
    }

    func testImageReaderPassesArgumentsAndValuesThroughWithFullAccess() async {
        let problems = await passThroughViolations(RealReader.make)
        XCTAssertEqual(problems, [])
    }

    // MARK: - 陽性対照

    /// 陽性対照 A：判定用の画像だけ門を通さない作りでは、判定用の画像の 4 つの状態だけで破れが出る
    func testBlockingPositiveControlAUngatedClassificationImage() async {
        let problems = await blockingViolations(ImagePartlyUngatedReader.maker(ungated: .classificationImage))
        XCTExpectFailure("判定用の画像が門を通らない作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, Self.ungatedProblems(of: .classificationImage))
    }

    /// 陽性対照 B：縮小画像だけ門を通さない作りでは、縮小画像の 4 つの状態だけで破れが出る
    func testBlockingPositiveControlBUngatedThumbnail() async {
        let problems = await blockingViolations(ImagePartlyUngatedReader.maker(ungated: .thumbnail))
        XCTExpectFailure("縮小画像が門を通らない作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, Self.ungatedProblems(of: .thumbnail))
    }

    /// 陽性対照 C：門のエラーを「端末に無い」に直す作りでは、許可が変わったことが未処理の理由に残らない
    func testBlockingPositiveControlCGateErrorAsInCloudOnly() async {
        let problems = await blockingViolations(InCloudSwallowingReader.make)
        XCTExpectFailure("門のエラーを端末に無いに直す作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, Self.nonFullStates.map { "classificationImage/\($0.rawValue): 止めたときの値でない" })
    }

    /// 陽性対照 D：門のエラーの状態を、いつも拒否に取り替える作りでは、拒否のほかの 3 つの状態で破れが出る
    func testBlockingPositiveControlDStateReplacingReader() async {
        let problems = await blockingViolations(StateReplacingReader.make)
        XCTExpectFailure("状態を取り替える作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        let expected = Self.nonFullStates.filter { $0 != .denied }.map { "classificationImage/\($0.rawValue): 止めたときの値でない" }
        XCTAssertEqual(problems, expected)
    }

    /// 陽性対照 E：引数を決めた値（長辺 768・縮小版を許す・決まった大きさ）に取り替える作りでは、引数がそのまま渡らない
    func testPassThroughPositiveControlEArgumentReplacingReader() async {
        let problems = await passThroughViolations(ImageArgumentReplacingReader.make)
        XCTExpectFailure("引数を取り替える作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["classificationImage: 引数がそのまま渡らない", "thumbnail: 引数がそのまま渡らない"])
    }

    /// 陽性対照 F：読む前に許可を求める作りでは、全写真でない 4 つの状態のどれでも「許可を求めた」が出る
    func testBlockingPositiveControlFRequestingReader() async {
        let problems = await blockingViolations(ImageRequestingReader.make)
        XCTExpectFailure("読む前に許可を求める作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        let expected = ImageReaderOperation.allCases.flatMap { operation in
            Self.nonFullStates.map { state in "\(operation.rawValue)/\(state.rawValue): 許可を求めた" }
        }
        XCTAssertEqual(problems, expected)
    }

    /// 陽性対照 G：読む前に許可を求める作りでは、全写真の許可のときも「許可を求めた」が出る
    func testPassThroughPositiveControlGRequestingReader() async {
        let problems = await passThroughViolations(ImageRequestingReader.make)
        XCTExpectFailure("読む前に許可を求める作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["classificationImage: 許可を求めた", "thumbnail: 許可を求めた"])
    }

    /// 陽性対照 H：いつも止める作りでは、全写真の許可でも呼ばず・渡さず・返さず・許可を読まない
    func testPassThroughPositiveControlHAlwaysBlockingReader() async {
        let problems = await passThroughViolations(ImageAlwaysBlockingReader.make)
        XCTExpectFailure("いつも止める作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        let expected = ImageReaderOperation.allCases.flatMap { operation in
            [
                "\(operation.rawValue): PhotoKit の側を 1 回だけ呼んでいない",
                "\(operation.rawValue): 引数がそのまま渡らない",
                "\(operation.rawValue): 値がそのまま返らない",
                "\(operation.rawValue): 許可を読んだ回数が 1 でない",
            ]
        }
        XCTAssertEqual(problems, expected)
    }

    /// 陽性対照 I：判定用の画像を取る前に、ついでに縮小画像も取る作りでは、ほかの操作の側を呼び、許可を 2 回読む
    func testPassThroughPositiveControlIClassificationAlsoFetchesThumbnail() async {
        let problems = await passThroughViolations(ThumbnailAlsoFetchingReader.make)
        XCTExpectFailure("ついでにほかの操作を呼ぶ作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["classificationImage: ほかの操作の側を呼んだ", "classificationImage: 許可を読んだ回数が 1 でない"])
    }

    /// 門を通さない操作で出るはずの破れ（陽性対照 A・B の答え）
    private static func ungatedProblems(of operation: ImageReaderOperation) -> [String] {
        nonFullStates.flatMap { state in
            [
                "\(operation.rawValue)/\(state.rawValue): PhotoKit を呼んだ",
                "\(operation.rawValue)/\(state.rawValue): 止めたときの値でない",
                "\(operation.rawValue)/\(state.rawValue): 許可を読んだ回数が 1 でない",
            ]
        }
    }
}

// MARK: - 画像の操作のテストの道具（このファイルの中だけ）

/// 確かめる画像の操作（タスク 8.3）
private enum ImageReaderOperation: String, CaseIterable {
    case classificationImage, thumbnail

    /// 渡す写真
    static let passedID = SkyPhotoID(rawValue: "photo-q")
    /// 渡す長辺と「縮小版を許すか」。決めた値（768・許す）と違う値にする（決めた値に取り替える作りを見分けるため）
    static let passedLongSide = 384
    static let passedAcceptsDegraded = false
    /// 渡す縮小画像の大きさ（取り替える作りの大きさと違う値）
    static let passedPixelSize = CGSize(width: 120, height: 90)

    static let passedImageArguments = RecordingReadingBackend.ImageArguments(
        id: passedID, longSide: passedLongSide, acceptsDegraded: passedAcceptsDegraded
    )
    static let passedThumbnailArguments = RecordingReadingBackend.ThumbnailArguments(id: passedID, pixelSize: passedPixelSize)

    /// 操作を 1 回呼び、返った値を比べられる形にする
    func invoke(on reader: any SkyPhotoLibraryReading) async -> ImageReaderResult {
        switch self {
        case .classificationImage:
            let outcome = await reader.classificationImage(
                for: Self.passedID, longSide: Self.passedLongSide, acceptsDegraded: Self.passedAcceptsDegraded
            )
            return .outcome(SkyImageOutcomeShape(outcome))
        case .thumbnail:
            let image = await reader.thumbnail(for: Self.passedID, pixelSize: Self.passedPixelSize)
            return .thumbnail(image.map { ObjectIdentifier($0) })
        }
    }

    /// 全写真でない状態で止めたときの値（判定用の画像は状態つきの failed・縮小画像は nil）
    func blockedResult(_ state: SkyLibraryAuthorization) -> ImageReaderResult {
        switch self {
        case .classificationImage: .outcome(.failed(.permissionInsufficient(state)))
        case .thumbnail: .thumbnail(nil)
        }
    }

    /// PhotoKit の側が返した値が、そのまま返ったときの形
    var expectedValue: ImageReaderResult {
        switch self {
        case .classificationImage: .outcome(SkyImageOutcomeShape(.image(RecordingReadingBackend.imageAnswer)))
        case .thumbnail: .thumbnail(ObjectIdentifier(RecordingReadingBackend.thumbnailAnswer))
        }
    }
}

/// 画像の操作の結果を、比べられる形にしたもの（画像は同じものかどうかだけを見る）
private enum ImageReaderResult: Equatable {
    case outcome(SkyImageOutcomeShape)
    case thumbnail(ObjectIdentifier?)
}

// MARK: - 壊した画像の読み手（陽性対照・このファイルの中だけ）

/// 陽性対照 A・B：片方の画像の操作だけ門を通さず、PhotoKit の側を直に呼ぶ作り
private struct ImagePartlyUngatedReader: ForwardsListOperations {
    let gated: SkyPhotoLibraryReader<RecordingReadingBackend>
    let backend: RecordingReadingBackend
    let ungated: ImageReaderOperation

    static func maker(ungated: ImageReaderOperation) -> ReaderFactory {
        { permission, backend in
            ImagePartlyUngatedReader(
                gated: SkyPhotoLibraryReader(permission: permission, backend: backend),
                backend: backend,
                ungated: ungated
            )
        }
    }

    func classificationImage(for id: SkyPhotoID, longSide: Int, acceptsDegraded: Bool) async -> SkyImageFetchOutcome {
        if ungated == .classificationImage {
            return await backend.fetchClassificationImage(for: id, longSide: longSide, acceptsDegraded: acceptsDegraded)
        }
        return await gated.classificationImage(for: id, longSide: longSide, acceptsDegraded: acceptsDegraded)
    }

    func thumbnail(for id: SkyPhotoID, pixelSize: CGSize) async -> UIImage? {
        if ungated == .thumbnail {
            return await backend.fetchThumbnail(for: id, pixelSize: pixelSize)
        }
        return await gated.thumbnail(for: id, pixelSize: pixelSize)
    }
}

/// 陽性対照 C：判定用の画像で、門のエラー（許可が足りない）を「端末に無い」に直す作り
private struct InCloudSwallowingReader: ForwardsListOperations {
    let gated: SkyPhotoLibraryReader<RecordingReadingBackend>

    static func make(_ permission: FakePermission, _ backend: RecordingReadingBackend) -> any SkyPhotoLibraryReading {
        InCloudSwallowingReader(gated: SkyPhotoLibraryReader(permission: permission, backend: backend))
    }

    func classificationImage(for id: SkyPhotoID, longSide: Int, acceptsDegraded: Bool) async -> SkyImageFetchOutcome {
        let outcome = await gated.classificationImage(for: id, longSide: longSide, acceptsDegraded: acceptsDegraded)
        if case .failed(.permissionInsufficient(_)) = outcome {
            return .inCloudOnly
        }
        return outcome
    }

    func thumbnail(for id: SkyPhotoID, pixelSize: CGSize) async -> UIImage? {
        await gated.thumbnail(for: id, pixelSize: pixelSize)
    }
}

/// 陽性対照 D：判定用の画像で、門のエラーの状態をいつも拒否に取り替える作り
private struct StateReplacingReader: ForwardsListOperations {
    let gated: SkyPhotoLibraryReader<RecordingReadingBackend>

    static func make(_ permission: FakePermission, _ backend: RecordingReadingBackend) -> any SkyPhotoLibraryReading {
        StateReplacingReader(gated: SkyPhotoLibraryReader(permission: permission, backend: backend))
    }

    func classificationImage(for id: SkyPhotoID, longSide: Int, acceptsDegraded: Bool) async -> SkyImageFetchOutcome {
        let outcome = await gated.classificationImage(for: id, longSide: longSide, acceptsDegraded: acceptsDegraded)
        if case .failed(.permissionInsufficient(_)) = outcome {
            return .failed(.permissionInsufficient(.denied))
        }
        return outcome
    }

    func thumbnail(for id: SkyPhotoID, pixelSize: CGSize) async -> UIImage? {
        await gated.thumbnail(for: id, pixelSize: pixelSize)
    }
}

/// 陽性対照 E：引数を、渡された値でなく決めた値（設定の長辺と縮小版の可否・決まった大きさ）に取り替えて呼ぶ作り
private struct ImageArgumentReplacingReader: ForwardsListOperations {
    let gated: SkyPhotoLibraryReader<RecordingReadingBackend>

    static func make(_ permission: FakePermission, _ backend: RecordingReadingBackend) -> any SkyPhotoLibraryReading {
        ImageArgumentReplacingReader(gated: SkyPhotoLibraryReader(permission: permission, backend: backend))
    }

    func classificationImage(for id: SkyPhotoID, longSide _: Int, acceptsDegraded _: Bool) async -> SkyImageFetchOutcome {
        let decided = SkyAlbumConfiguration.decided(runsIOS17OrLater: true)
        return await gated.classificationImage(
            for: id,
            longSide: decided.classifier.inputLongSide,
            acceptsDegraded: decided.scanPolicy.acceptsDegraded
        )
    }

    func thumbnail(for id: SkyPhotoID, pixelSize _: CGSize) async -> UIImage? {
        await gated.thumbnail(for: id, pixelSize: CGSize(width: 200, height: 200))
    }
}

/// 陽性対照 F・G：読む前に、いつも全写真の許可を求めてから門を通す作り
private struct ImageRequestingReader: ForwardsListOperations {
    let permission: FakePermission
    let gated: SkyPhotoLibraryReader<RecordingReadingBackend>

    static func make(_ permission: FakePermission, _ backend: RecordingReadingBackend) -> any SkyPhotoLibraryReading {
        ImageRequestingReader(permission: permission, gated: SkyPhotoLibraryReader(permission: permission, backend: backend))
    }

    func classificationImage(for id: SkyPhotoID, longSide: Int, acceptsDegraded: Bool) async -> SkyImageFetchOutcome {
        _ = await permission.requestFullAccess()
        return await gated.classificationImage(for: id, longSide: longSide, acceptsDegraded: acceptsDegraded)
    }

    func thumbnail(for id: SkyPhotoID, pixelSize: CGSize) async -> UIImage? {
        _ = await permission.requestFullAccess()
        return await gated.thumbnail(for: id, pixelSize: pixelSize)
    }
}

/// 陽性対照 H：許可を読まず、PhotoKit の側も呼ばずに、いつも止めたときの値を返す作り
private struct ImageAlwaysBlockingReader: SkyPhotoLibraryReading {
    static func make(_: FakePermission, _: RecordingReadingBackend) -> any SkyPhotoLibraryReading {
        ImageAlwaysBlockingReader()
    }

    func scanTargets(scope _: SkyScanScope) async throws -> [SkyPhotoID] {
        throw SkyAlbumError.permissionInsufficient(.denied)
    }

    func existingIDs(among _: Set<SkyPhotoID>) async throws -> Set<SkyPhotoID> {
        throw SkyAlbumError.permissionInsufficient(.denied)
    }

    func classificationImage(for _: SkyPhotoID, longSide _: Int, acceptsDegraded _: Bool) async -> SkyImageFetchOutcome {
        .failed(.permissionInsufficient(.denied))
    }

    func thumbnail(for _: SkyPhotoID, pixelSize _: CGSize) async -> UIImage? {
        nil
    }
}

/// 陽性対照 I：判定用の画像を取る前に、ついでに縮小画像も取る作り
private struct ThumbnailAlsoFetchingReader: ForwardsListOperations {
    let gated: SkyPhotoLibraryReader<RecordingReadingBackend>

    static func make(_ permission: FakePermission, _ backend: RecordingReadingBackend) -> any SkyPhotoLibraryReading {
        ThumbnailAlsoFetchingReader(gated: SkyPhotoLibraryReader(permission: permission, backend: backend))
    }

    func classificationImage(for id: SkyPhotoID, longSide: Int, acceptsDegraded: Bool) async -> SkyImageFetchOutcome {
        _ = await gated.thumbnail(for: id, pixelSize: CGSize(width: 1, height: 1))
        return await gated.classificationImage(for: id, longSide: longSide, acceptsDegraded: acceptsDegraded)
    }

    func thumbnail(for id: SkyPhotoID, pixelSize: CGSize) async -> UIImage? {
        await gated.thumbnail(for: id, pixelSize: pixelSize)
    }
}

// MARK: - アルバムの操作のテスト（タスク 8.4）

/// アルバムの操作（ID で読む・名前で探す・作る）が、どれも門を通って PhotoKit を呼ぶかのテスト
///
/// - 全写真でない 4 つの状態で、どの操作も PhotoKit を呼ぶ側を 1 度も呼ばず、許可を求めず、
///   permissionInsufficient(その状態) を投げる（nil・空の配列・createFailed に直さない・4.4・4.8・8.8）
/// - 全写真の許可では、その操作の側を 1 回だけ呼び、引数と値をそのまま渡す
/// - 全写真の許可で「無い」ときは、nil・空の配列を、投げずにそのまま返す（8.8）
/// - 作るときの PhotoKit のエラーは createFailed(種類) に直し、仮の印が無ければ createFailed(other)。頼み直さない
/// - 陽性対照は、確かめのどの行も、どれかの陽性対照で赤になるようにする
final class SkyAlbumAccessorTests: XCTestCase {
    /// 全写真でない 4 つの状態（4.4・4.8）
    private static let nonFullStates: [SkyLibraryAuthorization] = [.notDetermined, .restricted, .denied, .limited]

    // MARK: - 確かめ（本物にも、壊した作りにも同じものを掛ける）

    /// 全写真でない状態ごと・操作ごとに 1 回呼び、決まりを破った点を集める（空なら守れている）
    private func blockingViolations(_ make: AlbumAccessorFactory) async -> [String] {
        var problems: [String] = []
        for operation in AlbumOperation.allCases {
            for state in Self.nonFullStates {
                let permission = FakePermission([state])
                let backend = RecordingAlbumBackend()
                let accessor = make(permission, backend)
                let result = await operation.invoke(on: accessor)
                let name = "\(operation.rawValue)/\(state.rawValue)"
                if backend.calls != 0 { problems.append("\(name): PhotoKit を呼んだ") }
                if permission.requests != 0 { problems.append("\(name): 許可を求めた") }
                if result != .thrown(.permissionInsufficient(state)) { problems.append("\(name): 止めたときの値でない") }
                if permission.reads != 1 { problems.append("\(name): 許可を読んだ回数が 1 でない") }
            }
        }
        return problems
    }

    /// 全写真の許可で操作ごとに 1 回呼び、決まりを破った点を集める
    /// - その操作の側を 1 回だけ呼び、ほかの操作の側を呼ばない（作る前に名前で探して止める作りを見分けるため）
    /// - 引数（ID・名前）と、PhotoKit の側が返した値をそのまま渡す
    /// - 許可を求めない・許可を 1 回だけ読む
    private func passThroughViolations(_ make: AlbumAccessorFactory) async -> [String] {
        var problems: [String] = []
        for operation in AlbumOperation.allCases {
            let permission = FakePermission([.authorized])
            let backend = RecordingAlbumBackend()
            let accessor = make(permission, backend)
            let result = await operation.invoke(on: accessor)
            let name = operation.rawValue
            if backend.calls(of: operation) != 1 { problems.append("\(name): PhotoKit の側を 1 回だけ呼んでいない") }
            if backend.calls != backend.calls(of: operation) { problems.append("\(name): ほかの操作の側を呼んだ") }
            if !backend.receivedExpectedArgument(of: operation) { problems.append("\(name): 引数がそのまま渡らない") }
            if result != operation.expectedValue { problems.append("\(name): 値がそのまま返らない") }
            if permission.requests != 0 { problems.append("\(name): 許可を求めた") }
            if permission.reads != 1 { problems.append("\(name): 許可を読んだ回数が 1 でない") }
        }
        return problems
    }

    /// 全写真の許可で、PhotoKit の側が「無い」を返したときに読む・探すを 1 回ずつ呼び、決まりを破った点を集める（8.8）
    private func absenceViolations(_ make: AlbumAccessorFactory) async -> [String] {
        var problems: [String] = []
        let permission = FakePermission([.authorized])
        let backend = RecordingAlbumBackend(album: nil, albums: [])
        let accessor = make(permission, backend)
        if await AlbumOperation.album.invoke(on: accessor) != .album(nil) {
            problems.append("album: 無いときに nil を返さない")
        }
        if await AlbumOperation.albums.invoke(on: accessor) != .albums([]) {
            problems.append("albums: 無いときに空の配列を返さない")
        }
        return problems
    }

    /// 全写真の許可で、作るときの失敗の見本を 1 つずつ流し、決まりを破った点を集める
    /// - PhotoKit のエラーは createFailed(種類) に、仮の印が無い・空なら createFailed(other) にする
    /// - 作る頼みは 1 回だけ（頼み直すと、2 つ目のアルバムができうる）・許可を 1 回だけ読む
    private func creationFailureViolations(_ make: AlbumAccessorFactory) async -> [String] {
        var problems: [String] = []
        for sample in CreationFailureSample.all {
            let permission = FakePermission([.authorized])
            let backend = RecordingAlbumBackend(creation: sample.creation)
            let accessor = make(permission, backend)
            let result = await AlbumOperation.createAlbum.invoke(on: accessor)
            if result != .thrown(sample.expected) { problems.append("\(sample.name): 返したエラーがちがう") }
            if backend.calls(of: .createAlbum) != 1 { problems.append("\(sample.name): 作る頼みが 1 回でない") }
            if permission.reads != 1 { problems.append("\(sample.name): 許可を読んだ回数が 1 でない") }
        }
        return problems
    }

    // MARK: - 本物

    func testAlbumAccessorNeverCallsPhotoKitOrRequestsAccessUnlessFullAccess() async {
        let problems = await blockingViolations(RealAlbumAccessor.make)
        XCTAssertEqual(problems, [])
    }

    func testAlbumAccessorPassesArgumentsAndValuesThroughWithFullAccess() async {
        let problems = await passThroughViolations(RealAlbumAccessor.make)
        XCTAssertEqual(problems, [])
    }

    func testAlbumAccessorReturnsNilAndEmptyWhenMissingWithFullAccess() async {
        let problems = await absenceViolations(RealAlbumAccessor.make)
        XCTAssertEqual(problems, [])
    }

    func testAlbumAccessorConvertsCreationFailuresWithoutRetrying() async {
        let problems = await creationFailureViolations(RealAlbumAccessor.make)
        XCTAssertEqual(problems, [])
    }

    // MARK: - 陽性対照（止める側）

    /// 陽性対照 A：ID で読む操作だけ門を通さない作りでは、その操作の 4 つの状態だけで破れが出る
    func testBlockingPositiveControlAUngatedAlbum() async {
        let problems = await blockingViolations(PartlyUngatedAlbumAccessor.maker(ungated: .album))
        expectViolations(problems, Self.ungatedProblems(of: .album))
    }

    /// 陽性対照 B：名前で探す操作だけ門を通さない作り
    func testBlockingPositiveControlBUngatedAlbums() async {
        let problems = await blockingViolations(PartlyUngatedAlbumAccessor.maker(ungated: .albums))
        expectViolations(problems, Self.ungatedProblems(of: .albums))
    }

    /// 陽性対照 C：作る操作だけ門を通さない作り（全写真でなくてもアルバムができてしまう）
    func testBlockingPositiveControlCUngatedCreateAlbum() async {
        let problems = await blockingViolations(PartlyUngatedAlbumAccessor.maker(ungated: .createAlbum))
        expectViolations(problems, Self.ungatedProblems(of: .createAlbum))
    }

    /// 陽性対照 D：ID で読む操作で、門のエラーを nil（＝消えた）に直す作り
    func testBlockingPositiveControlDAlbumGateErrorAsMissing() async {
        let problems = await blockingViolations(MissingSwallowingAlbumAccessor.make)
        expectViolations(problems, Self.nonFullStates.map { "album/\($0.rawValue): 止めたときの値でない" })
    }

    /// 陽性対照 E：名前で探す操作で、門のエラーを空の配列（＝同じ名前が無い）に直す作り
    func testBlockingPositiveControlEAlbumsGateErrorAsEmpty() async {
        let problems = await blockingViolations(EmptySwallowingAlbumAccessor.make)
        expectViolations(problems, Self.nonFullStates.map { "albums/\($0.rawValue): 止めたときの値でない" })
    }

    /// 陽性対照 F：作る操作で、門のエラーも createFailed に包む作り（許可が変わったことが分からなくなる）
    func testBlockingPositiveControlFGateErrorWrappedAsCreateFailed() async {
        let problems = await blockingViolations(WrapAllCreatingAlbumAccessor.make)
        expectViolations(problems, Self.nonFullStates.map { "createAlbum/\($0.rawValue): 止めたときの値でない" })
    }

    /// 陽性対照 G：門のエラーの状態を、いつも拒否に取り替える作りでは、拒否のほかの 3 つの状態で破れが出る
    func testBlockingPositiveControlGStateReplacingAccessor() async {
        let problems = await blockingViolations(StateReplacingAlbumAccessor.make)
        let expected = AlbumOperation.allCases.flatMap { operation in
            Self.nonFullStates.filter { $0 != .denied }.map { "\(operation.rawValue)/\($0.rawValue): 止めたときの値でない" }
        }
        expectViolations(problems, expected)
    }

    /// 陽性対照 H：操作の前に許可を求める作りでは、全写真でない 4 つの状態のどれでも「許可を求めた」が出る
    func testBlockingPositiveControlHRequestingAccessor() async {
        let problems = await blockingViolations(RequestingAlbumAccessor.make)
        let expected = AlbumOperation.allCases.flatMap { operation in
            Self.nonFullStates.map { "\(operation.rawValue)/\($0.rawValue): 許可を求めた" }
        }
        expectViolations(problems, expected)
    }

    // MARK: - 陽性対照（通す側）

    /// 陽性対照 I：操作の前に許可を求める作りでは、全写真の許可のときも「許可を求めた」が出る
    func testPassThroughPositiveControlIRequestingAccessor() async {
        let problems = await passThroughViolations(RequestingAlbumAccessor.make)
        expectViolations(problems, AlbumOperation.allCases.map { "\($0.rawValue): 許可を求めた" })
    }

    /// 陽性対照 J：引数を決めた値（決まった ID・設定の専用アルバムの名前）に取り替える作り
    func testPassThroughPositiveControlJArgumentReplacingAccessor() async {
        let problems = await passThroughViolations(ArgumentReplacingAlbumAccessor.make)
        expectViolations(problems, AlbumOperation.allCases.map { "\($0.rawValue): 引数がそのまま渡らない" })
    }

    /// 陽性対照 K：いつも止める作りでは、全写真の許可でも呼ばず・渡さず・返さず・許可を読まない
    func testPassThroughPositiveControlKAlwaysBlockingAccessor() async {
        let problems = await passThroughViolations(AlwaysBlockingAlbumAccessor.make)
        let expected = AlbumOperation.allCases.flatMap { operation in
            [
                "\(operation.rawValue): PhotoKit の側を 1 回だけ呼んでいない",
                "\(operation.rawValue): 引数がそのまま渡らない",
                "\(operation.rawValue): 値がそのまま返らない",
                "\(operation.rawValue): 許可を読んだ回数が 1 でない",
            ]
        }
        expectViolations(problems, expected)
    }

    /// 陽性対照 L：作る前に同じ名前のアルバムを探し、あれば作らずに止める作り（試作の止め方を持ち込んだ作り）。
    /// 8.6 では、同じ名前があっても利用者が「新しく作る」を選べる
    func testPassThroughPositiveControlLCreateRefusesWhenSameTitleExists() async {
        let problems = await passThroughViolations(SameTitleRefusingAlbumAccessor.make)
        expectViolations(problems, [
            "createAlbum: PhotoKit の側を 1 回だけ呼んでいない",
            "createAlbum: ほかの操作の側を呼んだ",
            "createAlbum: 引数がそのまま渡らない",
            "createAlbum: 値がそのまま返らない",
        ])
    }

    // MARK: - 陽性対照（無いとき）

    /// 陽性対照 M：ID で読む操作で、無いときの nil を albumMissing に直して投げる作り
    func testAbsencePositiveControlMMissingAlbumThrows() async {
        let problems = await absenceViolations(MissingThrowingAlbumAccessor.make)
        expectViolations(problems, ["album: 無いときに nil を返さない"])
    }

    /// 陽性対照 N：名前で探す操作で、無いときの空の配列を albumMissing に直して投げる作り
    func testAbsencePositiveControlNEmptyAlbumsThrows() async {
        let problems = await absenceViolations(EmptyThrowingAlbumAccessor.make)
        expectViolations(problems, ["albums: 無いときに空の配列を返さない"])
    }

    // MARK: - 陽性対照（作るときの失敗）

    /// 陽性対照 O：作るときの PhotoKit のエラーを、直さずにそのまま投げる作り
    func testCreationPositiveControlORawPhotoKitError() async {
        let problems = await creationFailureViolations(RebuiltCreatingAlbumAccessor.maker(convert: { $0 }))
        expectViolations(problems, CreationFailureSample.photoKitErrorNames.map { "\($0): 返したエラーがちがう" })
    }

    /// 陽性対照 P：作るときの PhotoKit のエラーの種類を落とす作り（いつも createFailed(other)）
    func testCreationPositiveControlPDropsFailureKind() async {
        let problems = await creationFailureViolations(
            RebuiltCreatingAlbumAccessor.maker(convert: { _ in SkyAlbumError.createFailed(.other) })
        )
        expectViolations(problems, ["空き容量の不足", "取り消し", "拒否", "中断"].map { "\($0): 返したエラーがちがう" })
    }

    /// 陽性対照 Q：作るときの PhotoKit のエラーを、加えるときのエラー（addFailed）に直す作り
    func testCreationPositiveControlQConvertsToAddFailed() async {
        let problems = await creationFailureViolations(
            RebuiltCreatingAlbumAccessor.maker(convert: { SkyAlbumError.addFailed(SkyPhotoKitFailure($0)) })
        )
        expectViolations(problems, CreationFailureSample.photoKitErrorNames.map { "\($0): 返したエラーがちがう" })
    }

    /// 陽性対照 R：仮の印が無い・空でも、空の ID を返す作り
    func testCreationPositiveControlRAcceptsMissingPlaceholder() async {
        let problems = await creationFailureViolations(
            RebuiltCreatingAlbumAccessor.maker(makeID: { SkyAlbumID(rawValue: $0 ?? "") })
        )
        expectViolations(problems, ["印が無い: 返したエラーがちがう", "印が空: 返したエラーがちがう"])
    }

    /// 陽性対照 S：作れなかったら 1 回頼み直す作り（失敗が続くと同じエラーになるが、頼みと許可の読みが 2 回になる）
    func testCreationPositiveControlSRetriesOnce() async {
        let problems = await creationFailureViolations(RetryingAlbumAccessor.make)
        let expected = CreationFailureSample.all.flatMap { sample in
            ["\(sample.name): 作る頼みが 1 回でない", "\(sample.name): 許可を読んだ回数が 1 でない"]
        }
        expectViolations(problems, expected)
    }

    // MARK: - 道具

    /// 本物と同じ「破れなし」の確かめが失敗することと、破れの一覧が壊した所の分だけであることを確かめる
    private func expectViolations(_ problems: [String], _ expected: [String], line: UInt = #line) {
        XCTExpectFailure("壊した作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [], line: line)
        }
        XCTAssertEqual(problems, expected, line: line)
    }

    /// 門を通さない操作で出るはずの破れ（陽性対照 A〜C の答え）
    private static func ungatedProblems(of operation: AlbumOperation) -> [String] {
        nonFullStates.flatMap { state in
            [
                "\(operation.rawValue)/\(state.rawValue): PhotoKit を呼んだ",
                "\(operation.rawValue)/\(state.rawValue): 止めたときの値でない",
                "\(operation.rawValue)/\(state.rawValue): 許可を読んだ回数が 1 でない",
            ]
        }
    }
}

// MARK: - アルバムの操作のテストの道具（このファイルの中だけ）

/// 確かめるアルバムの操作（タスク 8.4）
private enum AlbumOperation: String, CaseIterable {
    case album, albums, createAlbum

    /// 渡す ID
    static let passedID = SkyAlbumID(rawValue: "album-p")
    /// 渡す名前。設定の専用アルバムの名前と違う値にする（決めた値に取り替える作りを見分けるため）
    static let passedTitle = "見本の名前"

    /// 操作を 1 回呼び、返った値か投げたエラーを、比べられる形にする
    func invoke(on accessor: any SkyAlbumAccessing) async -> AlbumResult {
        do {
            switch self {
            case .album:
                let snapshot = try await accessor.album(id: Self.passedID)
                return .album(snapshot)
            case .albums:
                let summaries = try await accessor.albums(titled: Self.passedTitle)
                return .albums(summaries)
            case .createAlbum:
                let id = try await accessor.createAlbum(titled: Self.passedTitle)
                return .created(id)
            }
        } catch let error as SkyAlbumError {
            return .thrown(error)
        } catch {
            return .thrownOther
        }
    }

    /// PhotoKit の側が返した値が、そのまま返ったときの形
    var expectedValue: AlbumResult {
        switch self {
        case .album: .album(RecordingAlbumBackend.snapshotAnswer)
        case .albums: .albums(RecordingAlbumBackend.summariesAnswer)
        case .createAlbum: .created(SkyAlbumID(rawValue: RecordingAlbumBackend.placeholderAnswer))
        }
    }
}

/// アルバムの操作の結果を、比べられる形にしたもの（本機能のエラーでないエラーは thrownOther）
private enum AlbumResult: Equatable {
    case album(SkyAlbumSnapshot?)
    case albums([SkyAlbumSummary])
    case created(SkyAlbumID)
    case thrown(SkyAlbumError)
    case thrownOther
}

/// 作るときの失敗の見本（PhotoKit の側の返し方と、返るはずのエラー）
private struct CreationFailureSample {
    let name: String
    let creation: RecordingAlbumBackend.Creation
    let expected: SkyAlbumError

    /// PhotoKit のエラー（番号の名前は SDK の PHError.h で確かめた）
    private static func photosError(_ code: PHPhotosError.Code) -> RecordingAlbumBackend.Creation {
        .failure(NSError(domain: PHPhotosErrorDomain, code: code.rawValue))
    }

    static let all: [CreationFailureSample] = [
        CreationFailureSample(name: "空き容量の不足", creation: photosError(.notEnoughSpace), expected: .createFailed(.notEnoughSpace)),
        CreationFailureSample(name: "取り消し", creation: photosError(.userCancelled), expected: .createFailed(.userCancelled)),
        CreationFailureSample(name: "拒否", creation: photosError(.accessUserDenied), expected: .createFailed(.accessDenied)),
        CreationFailureSample(name: "中断", creation: photosError(.operationInterrupted), expected: .createFailed(.operationInterrupted)),
        CreationFailureSample(name: "そのほかの番号", creation: photosError(.changeNotSupported), expected: .createFailed(.other)),
        // 番号は空き容量の不足と同じで、ドメインだけがちがう（推測で写さない）
        CreationFailureSample(
            name: "ほかのドメイン",
            creation: .failure(NSError(domain: NSCocoaErrorDomain, code: PHPhotosError.Code.notEnoughSpace.rawValue)),
            expected: .createFailed(.other)
        ),
        CreationFailureSample(name: "印が無い", creation: .placeholder(nil), expected: .createFailed(.other)),
        CreationFailureSample(name: "印が空", creation: .placeholder(""), expected: .createFailed(.other)),
    ]

    /// PhotoKit がエラーを投げる見本の名前（印の見本を除く）
    static var photoKitErrorNames: [String] {
        all.compactMap { sample in
            if case .failure = sample.creation { return sample.name }
            return nil
        }
    }
}

/// 偽物の許可の口と、記録する PhotoKit の側から、確かめるアルバムの操作を作る
private typealias AlbumAccessorFactory = (FakePermission, RecordingAlbumBackend) -> any SkyAlbumAccessing

/// 本物のアルバムの操作（SkyAlbumAccessor）を作る
private enum RealAlbumAccessor {
    static func make(_ permission: FakePermission, _ backend: RecordingAlbumBackend) -> any SkyAlbumAccessing {
        SkyAlbumAccessor(permission: permission, backend: backend)
    }
}

/// PhotoKit を呼ぶ側の偽物（アルバムの操作）。操作ごとに呼ばれた回数と受け取った引数を記録し、決まった値を返す
private final class RecordingAlbumBackend: SkyPhotoKitAlbumBackend, @unchecked Sendable {
    /// ID で読んだときに返す値
    static let snapshotAnswer = SkyAlbumSnapshot(
        id: SkyAlbumID(rawValue: "album-a"),
        title: "見本のアルバム",
        memberIDs: [SkyPhotoID(rawValue: "photo-m"), SkyPhotoID(rawValue: "photo-n")]
    )
    /// 名前で探したときに返す値（同じ名前が 2 つ）
    static let summariesAnswer = [
        SkyAlbumSummary(id: SkyAlbumID(rawValue: "album-s1"), title: "見本のアルバム", photoCount: 3),
        SkyAlbumSummary(id: SkyAlbumID(rawValue: "album-s2"), title: "見本のアルバム", photoCount: 0),
    ]
    /// 作ったときに返す仮の印の識別子
    static let placeholderAnswer = "album-created"

    /// 作るときの返し方
    enum Creation {
        case placeholder(String?)
        case failure(Error)
    }

    private let albumValue: SkyAlbumSnapshot?
    private let albumsValue: [SkyAlbumSummary]
    private let creation: Creation

    private let lock = NSLock()
    private var albumCount = 0
    private var albumsCount = 0
    private var creationCount = 0
    private var readIDs: [SkyAlbumID] = []
    private var searchedTitles: [String] = []
    private var createdTitles: [String] = []

    init(
        album: SkyAlbumSnapshot? = RecordingAlbumBackend.snapshotAnswer,
        albums: [SkyAlbumSummary] = RecordingAlbumBackend.summariesAnswer,
        creation: Creation = .placeholder(RecordingAlbumBackend.placeholderAnswer)
    ) {
        albumValue = album
        albumsValue = albums
        self.creation = creation
    }

    /// どの操作の側でも、呼ばれた回数の合計
    var calls: Int { lock.withLock { albumCount + albumsCount + creationCount } }

    /// その操作の側が呼ばれた回数
    func calls(of operation: AlbumOperation) -> Int {
        lock.withLock {
            switch operation {
            case .album: albumCount
            case .albums: albumsCount
            case .createAlbum: creationCount
            }
        }
    }

    /// その操作の側が、渡した引数をそのまま受け取ったか（1 回だけ呼ばれたときに見る）
    func receivedExpectedArgument(of operation: AlbumOperation) -> Bool {
        lock.withLock {
            switch operation {
            case .album: readIDs == [AlbumOperation.passedID]
            case .albums: searchedTitles == [AlbumOperation.passedTitle]
            case .createAlbum: createdTitles == [AlbumOperation.passedTitle]
            }
        }
    }

    func fetchAlbum(id: SkyAlbumID) -> SkyAlbumSnapshot? {
        lock.withLock {
            albumCount += 1
            readIDs.append(id)
        }
        return albumValue
    }

    func fetchAlbums(titled title: String) -> [SkyAlbumSummary] {
        lock.withLock {
            albumsCount += 1
            searchedTitles.append(title)
        }
        return albumsValue
    }

    func performAlbumCreation(titled title: String) async throws -> String? {
        lock.withLock {
            creationCount += 1
            createdTitles.append(title)
        }
        switch creation {
        case let .placeholder(identifier):
            return identifier
        case let .failure(error):
            throw error
        }
    }
}

// MARK: - 壊したアルバムの操作（陽性対照・このファイルの中だけ）

/// 壊した作りで、取り替えない操作を本物へそのまま渡すための形
private protocol ForwardsAlbumOperations: SkyAlbumAccessing {
    var gated: SkyAlbumAccessor<RecordingAlbumBackend> { get }
}

extension ForwardsAlbumOperations {
    func album(id: SkyAlbumID) async throws -> SkyAlbumSnapshot? {
        try await gated.album(id: id)
    }

    func albums(titled title: String) async throws -> [SkyAlbumSummary] {
        try await gated.albums(titled: title)
    }

    func createAlbum(titled title: String) async throws -> SkyAlbumID {
        try await gated.createAlbum(titled: title)
    }
}

/// 陽性対照 A〜C：1 つの操作だけ門を通さず、PhotoKit の側を直に呼ぶ作り
private struct PartlyUngatedAlbumAccessor: ForwardsAlbumOperations {
    let gated: SkyAlbumAccessor<RecordingAlbumBackend>
    let backend: RecordingAlbumBackend
    let ungated: AlbumOperation

    static func maker(ungated: AlbumOperation) -> AlbumAccessorFactory {
        { permission, backend in
            PartlyUngatedAlbumAccessor(
                gated: SkyAlbumAccessor(permission: permission, backend: backend),
                backend: backend,
                ungated: ungated
            )
        }
    }

    func album(id: SkyAlbumID) async throws -> SkyAlbumSnapshot? {
        if ungated == .album { return backend.fetchAlbum(id: id) }
        return try await gated.album(id: id)
    }

    func albums(titled title: String) async throws -> [SkyAlbumSummary] {
        if ungated == .albums { return backend.fetchAlbums(titled: title) }
        return try await gated.albums(titled: title)
    }

    func createAlbum(titled title: String) async throws -> SkyAlbumID {
        if ungated == .createAlbum {
            return try await SkyAlbumID(rawValue: backend.performAlbumCreation(titled: title) ?? "")
        }
        return try await gated.createAlbum(titled: title)
    }
}

/// 陽性対照 D：ID で読む操作で、門のエラー（許可が足りない）を nil に直す作り
private struct MissingSwallowingAlbumAccessor: ForwardsAlbumOperations {
    let gated: SkyAlbumAccessor<RecordingAlbumBackend>

    static func make(_ permission: FakePermission, _ backend: RecordingAlbumBackend) -> any SkyAlbumAccessing {
        MissingSwallowingAlbumAccessor(gated: SkyAlbumAccessor(permission: permission, backend: backend))
    }

    func album(id: SkyAlbumID) async throws -> SkyAlbumSnapshot? {
        do {
            return try await gated.album(id: id)
        } catch let error as SkyAlbumError {
            if case .permissionInsufficient = error { return nil }
            throw error
        }
    }
}

/// 陽性対照 E：名前で探す操作で、門のエラー（許可が足りない）を空の配列に直す作り
private struct EmptySwallowingAlbumAccessor: ForwardsAlbumOperations {
    let gated: SkyAlbumAccessor<RecordingAlbumBackend>

    static func make(_ permission: FakePermission, _ backend: RecordingAlbumBackend) -> any SkyAlbumAccessing {
        EmptySwallowingAlbumAccessor(gated: SkyAlbumAccessor(permission: permission, backend: backend))
    }

    func albums(titled title: String) async throws -> [SkyAlbumSummary] {
        do {
            return try await gated.albums(titled: title)
        } catch let error as SkyAlbumError {
            if case .permissionInsufficient = error { return [] }
            throw error
        }
    }
}

/// 陽性対照 F：作る操作で、門の外でエラーを受け、門のエラーも createFailed に包む作り
private struct WrapAllCreatingAlbumAccessor: ForwardsAlbumOperations {
    let gated: SkyAlbumAccessor<RecordingAlbumBackend>
    let gate: SkyPhotoKitGate<RecordingAlbumBackend>

    static func make(_ permission: FakePermission, _ backend: RecordingAlbumBackend) -> any SkyAlbumAccessing {
        WrapAllCreatingAlbumAccessor(
            gated: SkyAlbumAccessor(permission: permission, backend: backend),
            gate: SkyPhotoKitGate(permission: permission, backend: backend)
        )
    }

    func createAlbum(titled title: String) async throws -> SkyAlbumID {
        do {
            return try await gate.callPhotoKit { backend in
                guard let raw = try await backend.performAlbumCreation(titled: title), !raw.isEmpty else {
                    throw SkyAlbumError.createFailed(.other)
                }
                return SkyAlbumID(rawValue: raw)
            }
        } catch {
            throw SkyAlbumError.createFailed(SkyPhotoKitFailure(error))
        }
    }
}

/// 陽性対照 G：どの操作でも、門のエラーの状態をいつも拒否に取り替える作り
private struct StateReplacingAlbumAccessor: ForwardsAlbumOperations {
    let gated: SkyAlbumAccessor<RecordingAlbumBackend>

    static func make(_ permission: FakePermission, _ backend: RecordingAlbumBackend) -> any SkyAlbumAccessing {
        StateReplacingAlbumAccessor(gated: SkyAlbumAccessor(permission: permission, backend: backend))
    }

    func album(id: SkyAlbumID) async throws -> SkyAlbumSnapshot? {
        try await Self.replacingState { try await gated.album(id: id) }
    }

    func albums(titled title: String) async throws -> [SkyAlbumSummary] {
        try await Self.replacingState { try await gated.albums(titled: title) }
    }

    func createAlbum(titled title: String) async throws -> SkyAlbumID {
        try await Self.replacingState { try await gated.createAlbum(titled: title) }
    }

    private static func replacingState<T>(_ body: () async throws -> T) async throws -> T {
        do {
            return try await body()
        } catch let error as SkyAlbumError {
            if case .permissionInsufficient = error { throw SkyAlbumError.permissionInsufficient(.denied) }
            throw error
        }
    }
}

/// 陽性対照 H・I：どの操作の前にも、いつも全写真の許可を求めてから門を通す作り
private struct RequestingAlbumAccessor: ForwardsAlbumOperations {
    let permission: FakePermission
    let gated: SkyAlbumAccessor<RecordingAlbumBackend>

    static func make(_ permission: FakePermission, _ backend: RecordingAlbumBackend) -> any SkyAlbumAccessing {
        RequestingAlbumAccessor(permission: permission, gated: SkyAlbumAccessor(permission: permission, backend: backend))
    }

    func album(id: SkyAlbumID) async throws -> SkyAlbumSnapshot? {
        _ = await permission.requestFullAccess()
        return try await gated.album(id: id)
    }

    func albums(titled title: String) async throws -> [SkyAlbumSummary] {
        _ = await permission.requestFullAccess()
        return try await gated.albums(titled: title)
    }

    func createAlbum(titled title: String) async throws -> SkyAlbumID {
        _ = await permission.requestFullAccess()
        return try await gated.createAlbum(titled: title)
    }
}

/// 陽性対照 J：引数を、渡された値でなく決めた値（決まった ID・設定の専用アルバムの名前）に取り替えて呼ぶ作り
private struct ArgumentReplacingAlbumAccessor: ForwardsAlbumOperations {
    let gated: SkyAlbumAccessor<RecordingAlbumBackend>

    /// 設定の専用アルバムの名前（渡す名前の見本と違う）
    private static let decidedTitle = SkyAlbumConfiguration.decided(runsIOS17OrLater: true).albumTitle

    static func make(_ permission: FakePermission, _ backend: RecordingAlbumBackend) -> any SkyAlbumAccessing {
        ArgumentReplacingAlbumAccessor(gated: SkyAlbumAccessor(permission: permission, backend: backend))
    }

    func album(id _: SkyAlbumID) async throws -> SkyAlbumSnapshot? {
        try await gated.album(id: SkyAlbumID(rawValue: "album-fixed"))
    }

    func albums(titled _: String) async throws -> [SkyAlbumSummary] {
        try await gated.albums(titled: Self.decidedTitle)
    }

    func createAlbum(titled _: String) async throws -> SkyAlbumID {
        try await gated.createAlbum(titled: Self.decidedTitle)
    }
}

/// 陽性対照 K：許可を読まず、PhotoKit の側も呼ばずに、いつも止めたときの値を投げる作り
private struct AlwaysBlockingAlbumAccessor: SkyAlbumAccessing {
    static func make(_: FakePermission, _: RecordingAlbumBackend) -> any SkyAlbumAccessing {
        AlwaysBlockingAlbumAccessor()
    }

    func album(id _: SkyAlbumID) async throws -> SkyAlbumSnapshot? {
        throw SkyAlbumError.permissionInsufficient(.denied)
    }

    func albums(titled _: String) async throws -> [SkyAlbumSummary] {
        throw SkyAlbumError.permissionInsufficient(.denied)
    }

    func createAlbum(titled _: String) async throws -> SkyAlbumID {
        throw SkyAlbumError.permissionInsufficient(.denied)
    }
}

/// 陽性対照 L：作る前に同じ名前のアルバムを探し、あれば作らずに止める作り（試作の止め方）
private struct SameTitleRefusingAlbumAccessor: ForwardsAlbumOperations {
    let gated: SkyAlbumAccessor<RecordingAlbumBackend>

    static func make(_ permission: FakePermission, _ backend: RecordingAlbumBackend) -> any SkyAlbumAccessing {
        SameTitleRefusingAlbumAccessor(gated: SkyAlbumAccessor(permission: permission, backend: backend))
    }

    func createAlbum(titled title: String) async throws -> SkyAlbumID {
        let sameTitled = try await gated.albums(titled: title)
        guard sameTitled.isEmpty else { throw SkyAlbumError.createFailed(.other) }
        return try await gated.createAlbum(titled: title)
    }
}

/// 陽性対照 M：ID で読む操作で、無いときの nil を albumMissing に直して投げる作り
private struct MissingThrowingAlbumAccessor: ForwardsAlbumOperations {
    let gated: SkyAlbumAccessor<RecordingAlbumBackend>

    static func make(_ permission: FakePermission, _ backend: RecordingAlbumBackend) -> any SkyAlbumAccessing {
        MissingThrowingAlbumAccessor(gated: SkyAlbumAccessor(permission: permission, backend: backend))
    }

    func album(id: SkyAlbumID) async throws -> SkyAlbumSnapshot? {
        guard let snapshot = try await gated.album(id: id) else { throw SkyAlbumError.albumMissing }
        return snapshot
    }
}

/// 陽性対照 N：名前で探す操作で、無いときの空の配列を albumMissing に直して投げる作り
private struct EmptyThrowingAlbumAccessor: ForwardsAlbumOperations {
    let gated: SkyAlbumAccessor<RecordingAlbumBackend>

    static func make(_ permission: FakePermission, _ backend: RecordingAlbumBackend) -> any SkyAlbumAccessing {
        EmptyThrowingAlbumAccessor(gated: SkyAlbumAccessor(permission: permission, backend: backend))
    }

    func albums(titled title: String) async throws -> [SkyAlbumSummary] {
        let summaries = try await gated.albums(titled: title)
        guard !summaries.isEmpty else { throw SkyAlbumError.albumMissing }
        return summaries
    }
}

/// 陽性対照 O〜R：作る操作を門の中で組み直し、エラーの直し方か ID の取り出し方だけを取り替えた作り
/// （取り替えない方は本物と同じ形）
private struct RebuiltCreatingAlbumAccessor: ForwardsAlbumOperations {
    let gated: SkyAlbumAccessor<RecordingAlbumBackend>
    let gate: SkyPhotoKitGate<RecordingAlbumBackend>
    let convert: @Sendable (Error) -> Error
    let makeID: @Sendable (String?) throws -> SkyAlbumID

    /// 本物と同じエラーの直し方
    static let realConvert: @Sendable (Error) -> Error = { SkyAlbumError.createFailed(SkyPhotoKitFailure($0)) }
    /// 本物と同じ ID の取り出し方
    static let realMakeID: @Sendable (String?) throws -> SkyAlbumID = { placeholder in
        guard let raw = placeholder, !raw.isEmpty else { throw SkyAlbumError.createFailed(.other) }
        return SkyAlbumID(rawValue: raw)
    }

    static func maker(
        convert: @escaping @Sendable (Error) -> Error = RebuiltCreatingAlbumAccessor.realConvert,
        makeID: @escaping @Sendable (String?) throws -> SkyAlbumID = RebuiltCreatingAlbumAccessor.realMakeID
    ) -> AlbumAccessorFactory {
        { permission, backend in
            RebuiltCreatingAlbumAccessor(
                gated: SkyAlbumAccessor(permission: permission, backend: backend),
                gate: SkyPhotoKitGate(permission: permission, backend: backend),
                convert: convert,
                makeID: makeID
            )
        }
    }

    func createAlbum(titled title: String) async throws -> SkyAlbumID {
        try await gate.callPhotoKit { backend in
            let placeholder: String?
            do {
                placeholder = try await backend.performAlbumCreation(titled: title)
            } catch {
                throw convert(error)
            }
            return try makeID(placeholder)
        }
    }
}

/// 陽性対照 S：作れなかった（createFailed）ら、1 回だけ頼み直す作り
private struct RetryingAlbumAccessor: ForwardsAlbumOperations {
    let gated: SkyAlbumAccessor<RecordingAlbumBackend>

    static func make(_ permission: FakePermission, _ backend: RecordingAlbumBackend) -> any SkyAlbumAccessing {
        RetryingAlbumAccessor(gated: SkyAlbumAccessor(permission: permission, backend: backend))
    }

    func createAlbum(titled title: String) async throws -> SkyAlbumID {
        do {
            return try await gated.createAlbum(titled: title)
        } catch let error as SkyAlbumError {
            guard case .createFailed = error else { throw error }
            return try await gated.createAlbum(titled: title)
        }
    }
}
