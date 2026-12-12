//
//  SkyAlbumLabFoundationTests.swift
//  SoramoyouTests
//
//  空写真の自動アルバム（段階0・PoC）の土台のテスト ⭐️
//  （Kiro sky-photo-auto-album タスク 1.1）
//
//  - 本物の PhotoKit（PHPhotoLibrary・PHAsset・PHImageManager・PhotoKitLabBackend・live()）は
//    一切呼ばない。テストはアプリの中で動くので、触ると許可の画面で止まりうる
//  - どのテストにも「わざと壊した作りで赤になる」陽性対照を同じファイルに置く。
//    壊した作りはこのファイルの private な型にして、本体には入れない
//  - 名前に PositiveControl が付くテストが陽性対照（XCTExpectFailure で「失敗すること」を確かめる）
//  - 見本の識別子は繰り返しの形にする（ランダムに見える UUID は GitGuardian が止める）
//

#if DEBUG
    import Foundation
    import Photos
    @testable import Soramoyou
    import XCTest

    final class SkyAlbumLabFoundationTests: XCTestCase {
        // MARK: - 見本

        private static let sampleRaw = "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa/L0/001"

        // MARK: - 1. 識別子が漏れないこと

        /// 漏れを見る経路の一覧。どれか 1 つでも rawValue が出れば漏れ
        private func leakPaths(_ v: some Any) -> [String] {
            var dumped = ""
            dump(v, to: &dumped)
            var dumpedHolder = ""
            dump(Holder(v: v), to: &dumpedHolder)
            return [
                String(describing: v),
                String(reflecting: v),
                "\(v)",
                "\([v])",
                String(describing: Optional(v)),
                "\(["k": v])",
                "\(Holder(v: v))",
                dumped,
                dumpedHolder,
            ]
        }

        /// Hashable のときは Set の経路も足す
        private func leakPathsHashable(_ v: some Hashable) -> [String] {
            leakPaths(v) + ["\(Set([v]))"]
        }

        /// 「どの経路にも rawValue が含まれない」の確かめ（本物と壊した作りで同じものを使う）
        private func assertNoLeak(_ v: some Hashable, raw: String, file: StaticString = #filePath, line: UInt = #line) {
            for (i, path) in leakPathsHashable(v).enumerated() {
                XCTAssertFalse(path.contains(raw), "経路 \(i) で漏れた", file: file, line: line)
            }
        }

        func testSkyPhotoIDDoesNotLeakRawValueOnAnyPath() {
            assertNoLeak(SkyPhotoID(rawValue: Self.sampleRaw), raw: Self.sampleRaw)
        }

        /// 陽性対照：中身を伏せない型では、どの経路も rawValue を含む（＝各経路が漏れを見つけられる）
        func testLeakDetectionPositiveControlEveryPathFindsLeakyID() {
            let paths = leakPathsHashable(LeakyPhotoID(rawValue: Self.sampleRaw))
            XCTAssertEqual(paths.count, 10)
            for (i, path) in paths.enumerated() {
                XCTAssertTrue(path.contains(Self.sampleRaw), "経路 \(i) は漏れを見つけられない（検知器が効いていない）")
            }
        }

        /// 陽性対照：同じ「漏れていない」の確かめを壊した型に掛けると失敗する
        func testLeakCheckPositiveControlFailsForLeakyID() {
            XCTExpectFailure("中身を伏せない型では assertNoLeak が失敗するはず") {
                assertNoLeak(LeakyPhotoID(rawValue: Self.sampleRaw), raw: Self.sampleRaw)
            }
        }

        // MARK: - 2. 許可の状態の写し方

        private func mismatches(_ map: (PHAuthorizationStatus) -> SkyLibraryAuthorization) -> [SkyLibraryAuthorization] {
            let table: [(PHAuthorizationStatus, SkyLibraryAuthorization)] = [
                (.notDetermined, .notDetermined),
                (.restricted, .restricted),
                (.denied, .denied),
                (.limited, .limited),
                (.authorized, .authorized),
            ]
            return table.filter { map($0.0) != $0.1 }.map(\.1)
        }

        func testAuthorizationMappingMatchesAllFiveStatuses() {
            XCTAssertEqual(mismatches { SkyLibraryAuthorization($0) }, [])
        }

        /// 陽性対照：limited を authorized に写す壊した写し方では、ずれの一覧が [.limited] になる
        func testAuthorizationMappingPositiveControlDetectsLimitedMappedToAuthorized() {
            let broken: (PHAuthorizationStatus) -> SkyLibraryAuthorization = { status in
                status == .limited ? .authorized : SkyLibraryAuthorization(status)
            }
            XCTAssertEqual(mismatches(broken), [.limited])
        }

        // MARK: - 3. 許可の門

        private static let blockedStates: [SkyLibraryAuthorization] = [.notDetermined, .restricted, .denied, .limited]

        func testGateBlocksBothMethodsAndNeverCallsBackendUnlessAuthorized() async {
            for state in Self.blockedStates {
                let backend = CountingBackend()
                let reader = SkyLabGatedPhotoReader(authorization: { state }, backend: backend)
                let (idsError, imageError) = await errorsOfBothMethods(reader)
                XCTAssertEqual(idsError as? SkyLabReadError, .permissionInsufficient(state))
                XCTAssertEqual(imageError as? SkyLabReadError, .permissionInsufficient(state))
                XCTAssertEqual(backend.totalCalls, 0, "\(state) で backend が呼ばれた")
            }
        }

        func testGatePassesThroughWhenAuthorized() async throws {
            let backend = CountingBackend()
            let reader = SkyLabGatedPhotoReader(authorization: { .authorized }, backend: backend)
            let ids = try await reader.photoIDs(inAlbumTitled: "sample")
            let outcome = try await reader.classificationImage(for: Self.sampleID, longSide: 64, acceptsDegraded: false)
            XCTAssertEqual(ids, [Self.sampleID])
            guard case .inCloudOnly = outcome else { return XCTFail("backend の値がそのまま返っていない") }
            XCTAssertEqual(backend.idsCalls, 1)
            XCTAssertEqual(backend.imageCalls, 1)
        }

        func testGateReadsAuthorizationOnEveryCall() async throws {
            let backend = CountingBackend()
            let auth = SequencedAuthorization([.authorized, .denied])
            let reader = SkyLabGatedPhotoReader(authorization: { auth.next() }, backend: backend)
            _ = try await reader.photoIDs(inAlbumTitled: "sample")
            do {
                _ = try await reader.photoIDs(inAlbumTitled: "sample")
                XCTFail("2 回目は止まるはず")
            } catch {
                XCTAssertEqual(error as? SkyLabReadError, .permissionInsufficient(.denied))
            }
            XCTAssertEqual(backend.totalCalls, 1)
            XCTAssertEqual(auth.reads, 2, "許可の読み取り回数が呼び出しの回数と違う")
        }

        /// 陽性対照 A：門を外した作りでは、denied でも backend が呼ばれる
        func testGatePositiveControlAWithoutGateCallsBackendWhenDenied() async {
            let backend = CountingBackend()
            let reader = UngatedReader(backend: backend)
            _ = try? await reader.photoIDs(inAlbumTitled: "sample")
            let calls = backend.totalCalls
            XCTExpectFailure("門が無い作りでは「0 回」の確かめが失敗するはず") {
                XCTAssertEqual(calls, 0)
            }
        }

        /// 陽性対照 B：許可を覚える作りでは、2 回目も通ってしまう
        func testGatePositiveControlBRemembersAuthorizationAndLetsSecondCallThrough() async {
            let backend = CountingBackend()
            let auth = SequencedAuthorization([.authorized, .denied])
            let reader = RememberingReader(authorization: { auth.next() }, backend: backend)
            _ = try? await reader.photoIDs(inAlbumTitled: "sample")
            var secondError: Error?
            do {
                _ = try await reader.photoIDs(inAlbumTitled: "sample")
            } catch {
                secondError = error
            }
            XCTExpectFailure("覚える作りでは「2 回目は止まる」の確かめが失敗するはず") {
                XCTAssertEqual(secondError as? SkyLabReadError, .permissionInsufficient(.denied))
            }
        }

        /// 陽性対照 C：いつも止める作りでは、authorized でも backend に届かない
        /// （testGatePassesThroughWhenAuthorized の確かめが、通さない作りを見つけられること）
        func testGatePositiveControlCAlwaysBlockingReaderFailsPassThrough() async {
            let backend = CountingBackend()
            let reader = AlwaysBlockingReader(backend: backend)
            let ids = try? await reader.photoIDs(inAlbumTitled: "sample")
            let calls = backend.idsCalls
            XCTExpectFailure("いつも止める作りでは「backend の値がそのまま返る」の確かめが失敗するはず") {
                XCTAssertEqual(ids, [Self.sampleID])
                XCTAssertEqual(calls, 1)
            }
        }

        // MARK: - helper

        private static let sampleID = SkyPhotoID(rawValue: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa/L0/001")

        private func errorsOfBothMethods(_ reader: SkyLabPhotoReading) async -> (Error?, Error?) {
            var first: Error?
            var second: Error?
            do { _ = try await reader.photoIDs(inAlbumTitled: "sample") } catch { first = error }
            do {
                _ = try await reader.classificationImage(for: Self.sampleID, longSide: 64, acceptsDegraded: false)
            } catch { second = error }
            return (first, second)
        }
    }

    // MARK: - 偽物と壊した作り（このファイルの中だけ）

    private struct Holder<T> {
        let v: T
    }

    /// 中身を伏せない素の識別子（陽性対照）
    private struct LeakyPhotoID: Hashable {
        let rawValue: String
    }

    /// 呼ばれた回数を数える偽物の backend
    private final class CountingBackend: SkyLabPhotoKitBackend, @unchecked Sendable {
        private let lock = NSLock()
        private var ids = 0
        private var images = 0

        var idsCalls: Int { lock.lock(); defer { lock.unlock() }; return ids }
        var imageCalls: Int { lock.lock(); defer { lock.unlock() }; return images }
        var totalCalls: Int { idsCalls + imageCalls }

        func photoIDs(inAlbumTitled title: String) async throws -> [SkyPhotoID] {
            // async の中では lock()/unlock() を直接呼べない（Swift 6 でエラー）ので withLock を使う
            lock.withLock { ids += 1 }
            return [SkyPhotoID(rawValue: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa/L0/001")]
        }

        func classificationImage(for id: SkyPhotoID, longSide: Int, acceptsDegraded: Bool) async throws -> SkyLabImageOutcome {
            lock.withLock { images += 1 }
            return .inCloudOnly
        }
    }

    /// 決まった順に許可の状態を返し、読まれた回数を数える偽物（最後の状態を使い続ける）
    private final class SequencedAuthorization: @unchecked Sendable {
        private let lock = NSLock()
        private let states: [SkyLibraryAuthorization]
        private var count = 0

        init(_ states: [SkyLibraryAuthorization]) { self.states = states }

        var reads: Int { lock.lock(); defer { lock.unlock() }; return count }

        func next() -> SkyLibraryAuthorization {
            lock.lock(); defer { lock.unlock() }
            let state = states[min(count, states.count - 1)]
            count += 1
            return state
        }
    }

    /// 陽性対照 A：許可を見ずに backend を呼ぶ作り
    private struct UngatedReader: SkyLabPhotoReading {
        let backend: SkyLabPhotoKitBackend

        func photoIDs(inAlbumTitled title: String) async throws -> [SkyPhotoID] {
            try await backend.photoIDs(inAlbumTitled: title)
        }

        func classificationImage(for id: SkyPhotoID, longSide: Int, acceptsDegraded: Bool) async throws -> SkyLabImageOutcome {
            try await backend.classificationImage(for: id, longSide: longSide, acceptsDegraded: acceptsDegraded)
        }
    }

    /// 陽性対照 B：最初の 1 回だけ許可を読んで覚える作り
    private final class RememberingReader: SkyLabPhotoReading, @unchecked Sendable {
        private let lock = NSLock()
        private let authorization: @Sendable () -> SkyLibraryAuthorization
        private let backend: SkyLabPhotoKitBackend
        private var remembered: SkyLibraryAuthorization?

        init(authorization: @escaping @Sendable () -> SkyLibraryAuthorization, backend: SkyLabPhotoKitBackend) {
            self.authorization = authorization
            self.backend = backend
        }

        private func gate() throws {
            lock.lock(); defer { lock.unlock() }
            let state = remembered ?? authorization()
            remembered = state
            if state != .authorized { throw SkyLabReadError.permissionInsufficient(state) }
        }

        func photoIDs(inAlbumTitled title: String) async throws -> [SkyPhotoID] {
            try gate()
            return try await backend.photoIDs(inAlbumTitled: title)
        }

        func classificationImage(for id: SkyPhotoID, longSide: Int, acceptsDegraded: Bool) async throws -> SkyLabImageOutcome {
            try gate()
            return try await backend.classificationImage(for: id, longSide: longSide, acceptsDegraded: acceptsDegraded)
        }
    }

    /// 陽性対照 C：許可があっても必ず止める作り（backend は持つが呼ばない）
    private struct AlwaysBlockingReader: SkyLabPhotoReading {
        let backend: SkyLabPhotoKitBackend

        func photoIDs(inAlbumTitled _: String) async throws -> [SkyPhotoID] {
            throw SkyLabReadError.permissionInsufficient(.authorized)
        }

        func classificationImage(for _: SkyPhotoID, longSide _: Int, acceptsDegraded _: Bool) async throws -> SkyLabImageOutcome {
            throw SkyLabReadError.permissionInsufficient(.authorized)
        }
    }
#endif
