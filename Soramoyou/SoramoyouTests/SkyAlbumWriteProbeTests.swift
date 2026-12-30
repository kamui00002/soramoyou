//
//  SkyAlbumWriteProbeTests.swift
//  SoramoyouTests
//
//  空写真の自動アルバム（段階0）の書き込みの試作のテスト ⭐️
//  （Kiro sky-photo-auto-album タスク 3）
//
//  - 本物の PhotoKit（PHPhotoLibrary・PhotoKitWriteLabBackend・SkyLabGatedWriteBackend.live()・
//    SkyLabWriteProbeSession.live()・SkyAlbumWriteProbeModel）は一切呼ばない。テストはアプリの中で動くので、
//    触ると許可の画面で止まり、シミュレーターの写真ライブラリに書いてしまう
//  - 写真ライブラリの代わりに、メモリの上の偽物（FakeWriteLibrary）を使う。偽物の振る舞い
//    （重なりを許さない・足しても写真は更新されない）は本物と同じとは限らない＝本物はタスク 5.2 で通す
//  - 名前に PositiveControl が付くテストが陽性対照。XCTExpectFailure で「壊した作りでは失敗すること」を確かめる
//  - 見本の識別子は繰り返しの形にする（ランダムに見える UUID は GitGuardian が止める）
//

#if DEBUG
    import Foundation
    import Photos
    @testable import Soramoyou
    import XCTest

    final class SkyAlbumWriteProbeTests: XCTestCase {
        // MARK: - 見本

        private static let material = SkyPhotoID(rawValue: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa/L0/001")
        private static let otherPhoto = SkyPhotoID(rawValue: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa/L0/002")
        private static let otherPhoto2 = SkyPhotoID(rawValue: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa/L0/003")
        private static let foreignAlbum = SkyLabAlbumID(rawValue: "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb/L0/040")
        private static let probeAlbum = SkyLabAlbumID(rawValue: "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb/L0/050")
        private static let configuration = SkyLabWriteProbeConfiguration(
            materialAlbumTitle: "見本の素材のアルバム",
            probeAlbumTitle: "見本の作るアルバム",
            maximumMaterialCount: 3
        )

        private static func token(_ number: Int) -> SkyLabHistoryToken {
            SkyLabHistoryToken(archived: Data("t\(number)".utf8))
        }

        // MARK: - 1. 許可の門

        private static let blockedStates: [SkyLibraryAuthorization] = [.notDetermined, .restricted, .denied, .limited]

        /// 口を 12 個とも 1 回ずつ呼び、それぞれのエラーを返す（成功なら nil）
        private func errorsOfAllMethods(_ backend: SkyLabWriteBackend) async -> [Error?] {
            let id = Self.material
            let album = Self.probeAlbum
            let token = Self.token(0)
            return await [
                errorOf { _ = try await backend.materialIDs(inAlbumTitled: "t") },
                errorOf { _ = try await backend.albumCount(titled: "t") },
                errorOf { _ = try await backend.libraryTotals() },
                errorOf { _ = try await backend.assetStates(for: [id]) },
                errorOf { _ = try await backend.albumMembers(album) },
                errorOf { _ = try await backend.currentToken() },
                errorOf { _ = try await backend.changes(since: token) },
                errorOf { _ = try await backend.tokensEqualAsObjects(token, token) },
                errorOf { _ = try await backend.createAlbum(titled: "t") },
                errorOf { try await backend.add([id], to: album) },
                errorOf { try await backend.remove([id], from: album) },
                errorOf { try await backend.deleteAlbum(album) },
            ]
        }

        private func errorOf(_ operation: () async throws -> Void) async -> Error? {
            do {
                try await operation()
                return nil
            } catch {
                return error
            }
        }

        func testGateBlocksEveryMethodAndNeverCallsBackendUnlessAuthorized() async {
            for state in Self.blockedStates {
                let backend = CountingWriteBackend()
                let gate = SkyLabGatedWriteBackend(authorization: { state }, backend: backend)
                let errors = await errorsOfAllMethods(gate)
                XCTAssertEqual(errors.count, 12)
                for (index, error) in errors.enumerated() {
                    XCTAssertEqual(error as? SkyLabWriteError, .permissionInsufficient(state), "\(state) の口 \(index) が止まらない")
                }
                XCTAssertEqual(backend.calls, 0, "\(state) で backend が呼ばれた")
            }
        }

        func testGatePassesEveryMethodThroughWhenAuthorized() async {
            let backend = CountingWriteBackend()
            let gate = SkyLabGatedWriteBackend(authorization: { .authorized }, backend: backend)
            let errors = await errorsOfAllMethods(gate)
            XCTAssertEqual(errors.compactMap { $0 }.count, 0)
            XCTAssertEqual(backend.calls, 12)
        }

        func testGateReadsAuthorizationOnEveryCall() async {
            let backend = CountingWriteBackend()
            let auth = SequencedWriteAuthorization([.authorized, .denied])
            let gate = SkyLabGatedWriteBackend(authorization: { auth.next() }, backend: backend)
            let first = await errorOf { _ = try await gate.libraryTotals() }
            let second = await errorOf { try await gate.deleteAlbum(Self.probeAlbum) }
            XCTAssertNil(first)
            XCTAssertEqual(second as? SkyLabWriteError, .permissionInsufficient(.denied))
            XCTAssertEqual(backend.calls, 1)
            XCTAssertEqual(auth.reads, 2, "許可の読み取り回数が呼び出しの回数と違う")
        }

        /// 陽性対照 A：門を外した作りでは、denied でも backend が呼ばれる
        func testGatePositiveControlAWithoutGateCallsBackendWhenDenied() async {
            let backend = CountingWriteBackend()
            let broken = BrokenWriteGate(mode: .ungated, authorization: { .denied }, backend: backend)
            _ = await errorsOfAllMethods(broken)
            let calls = backend.calls
            XCTExpectFailure("門が無い作りでは「0 回」の確かめが失敗するはず") {
                XCTAssertEqual(calls, 0)
            }
        }

        /// 陽性対照 B：許可を覚える作りでは、2 回目も通ってしまう
        func testGatePositiveControlBRemembersAuthorizationAndLetsSecondCallThrough() async {
            let backend = CountingWriteBackend()
            let auth = SequencedWriteAuthorization([.authorized, .denied])
            let broken = BrokenWriteGate(mode: .remembering, authorization: { auth.next() }, backend: backend)
            _ = await errorOf { _ = try await broken.libraryTotals() }
            let second = await errorOf { try await broken.deleteAlbum(Self.probeAlbum) }
            XCTExpectFailure("覚える作りでは「2 回目は止まる」の確かめが失敗するはず") {
                XCTAssertEqual(second as? SkyLabWriteError, .permissionInsufficient(.denied))
            }
        }

        /// 陽性対照 C：いつも止める作りでは、authorized でも backend に届かない
        func testGatePositiveControlCAlwaysBlockingGateFailsPassThrough() async {
            let backend = CountingWriteBackend()
            let broken = BrokenWriteGate(mode: .alwaysBlocking, authorization: { .authorized }, backend: backend)
            let errors = await errorsOfAllMethods(broken)
            let failures = errors.compactMap { $0 }.count
            let calls = backend.calls
            XCTExpectFailure("いつも止める作りでは「全部通る」の確かめが失敗するはず") {
                XCTAssertEqual(failures, 0)
                XCTAssertEqual(calls, 12)
            }
        }

        // MARK: - 2. 手の順

        /// 済んだ並び → 次の手の表。ずれた行の番号を返す
        private func orderMismatches(_ next: ([SkyLabWriteStep]) -> SkyLabWriteStep?) -> [Int] {
            let order = SkyLabWriteStep.order
            var table: [([SkyLabWriteStep], SkyLabWriteStep?)] = []
            for count in 0 ... order.count {
                table.append((Array(order.prefix(count)), count < order.count ? order[count] : nil))
            }
            // 頭が決まった順と違う並び（飛ばした・入れ替えた）は止める
            table.append(([.add], nil))
            table.append(([.create, .remove], nil))
            table.append(([.create, .add, .add], nil))
            return table.enumerated().filter { next($0.element.0) != $0.element.1 }.map(\.offset)
        }

        func testStepOrderFollowsTasksOrderAndStopsOnWrongPrefix() {
            XCTAssertEqual(
                SkyLabWriteStep.order,
                [.create, .add, .remove, .addAgainFirst, .addAgainSecond, .favorite, .cleanup]
            )
            XCTAssertEqual(orderMismatches { SkyLabWriteStep.next(after: $0) }, [])
        }

        /// 陽性対照：外す手を飛ばす作りと、済んだ数だけで次を決める作りでは、表がずれる
        func testStepOrderPositiveControlDetectsSkippedRemoveAndPrefixBlindness() {
            let skipsRemove: ([SkyLabWriteStep]) -> SkyLabWriteStep? = { done in
                let next = SkyLabWriteStep.next(after: done)
                return next == .remove ? .addAgainFirst : next
            }
            let countOnly: ([SkyLabWriteStep]) -> SkyLabWriteStep? = { done in
                done.count < SkyLabWriteStep.order.count ? SkyLabWriteStep.order[done.count] : nil
            }
            let skipped = orderMismatches(skipsRemove)
            let blind = orderMismatches(countOnly)
            XCTExpectFailure("壊した作りでは、ずれの一覧が空にならないはず") {
                XCTAssertEqual(skipped, [])
                XCTAssertEqual(blind, [])
            }
        }

        // MARK: - 3. 始めてよいか

        private func preflightMismatches(
            _ preflight: (Int, Int, Int) -> SkyLabWriteError?
        ) -> [Int] {
            let table: [(Int, Int, SkyLabWriteError?)] = [
                (1, 0, nil),
                (3, 0, nil),
                (0, 0, .materialCountOutOfRange(count: 0)),
                (4, 0, .materialCountOutOfRange(count: 4)),
                (1, 1, .probeAlbumAlreadyExists(count: 1)),
                (0, 2, .probeAlbumAlreadyExists(count: 2)),
            ]
            return table.enumerated().filter { preflight($0.element.0, $0.element.1, 3) != $0.element.2 }.map(\.offset)
        }

        func testPreflightRequiresOneToMaximumMaterialsAndNoSameNamedAlbum() {
            XCTAssertEqual(
                preflightMismatches {
                    SkyLabWriteAnalysis.preflight(materialCount: $0, existingProbeAlbums: $1, maximumMaterialCount: $2)
                },
                []
            )
        }

        /// 陽性対照：同じ名前のアルバムを見ない作りでは、表がずれる
        func testPreflightPositiveControlDetectsIgnoringSameNamedAlbum() {
            let broken: (Int, Int, Int) -> SkyLabWriteError? = { materials, _, maximum in
                SkyLabWriteAnalysis.preflight(materialCount: materials, existingProbeAlbums: 0, maximumMaterialCount: maximum)
            }
            let mismatches = preflightMismatches(broken)
            XCTExpectFailure("同じ名前を見ない作りでは、ずれの一覧が空にならないはず") {
                XCTAssertEqual(mismatches, [])
            }
        }

        // MARK: - 4. 素材の前後の比べ

        private typealias StateChanges = (modificationDateChanged: Int, favoriteChanged: Int, unreadable: Int)

        private func stateChangeMismatches(
            _ compare: ([SkyPhotoID], [SkyPhotoID: SkyLabAssetState], [SkyPhotoID: SkyLabAssetState]) -> StateChanges
        ) -> [Int] {
            let id = Self.material
            let early = Date(timeIntervalSince1970: 1000)
            let late = Date(timeIntervalSince1970: 2000)
            let plain = SkyLabAssetState(modificationDate: early, isFavorite: false)
            let table: [(SkyLabAssetState?, SkyLabAssetState?, StateChanges)] = [
                (plain, plain, (0, 0, 0)),
                (plain, SkyLabAssetState(modificationDate: late, isFavorite: false), (1, 0, 0)),
                (SkyLabAssetState(modificationDate: nil, isFavorite: false), plain, (1, 0, 0)),
                (plain, SkyLabAssetState(modificationDate: early, isFavorite: true), (0, 1, 0)),
                (plain, SkyLabAssetState(modificationDate: late, isFavorite: true), (1, 1, 0)),
                (plain, nil, (0, 0, 1)),
                (nil, plain, (0, 0, 1)),
            ]
            return table.enumerated().filter { row in
                let (before, after, expected) = row.element
                let result = compare([id], before.map { [id: $0] } ?? [:], after.map { [id: $0] } ?? [:])
                return result.modificationDateChanged != expected.modificationDateChanged
                    || result.favoriteChanged != expected.favoriteChanged
                    || result.unreadable != expected.unreadable
            }.map(\.offset)
        }

        func testStateChangesCountDateAndFavoriteChangesAndUnreadable() {
            XCTAssertEqual(
                stateChangeMismatches { SkyLabWriteAnalysis.stateChanges(materials: $0, before: $1, after: $2) },
                []
            )
        }

        /// 陽性対照：前と前を比べる作り（取り直していない作り）では、表がずれる
        func testStateChangesPositiveControlDetectsComparingBeforeWithBefore() {
            let broken: ([SkyPhotoID], [SkyPhotoID: SkyLabAssetState], [SkyPhotoID: SkyLabAssetState]) -> StateChanges = {
                materials, before, after in
                let result = SkyLabWriteAnalysis.stateChanges(materials: materials, before: before, after: before)
                // 読めなかった数だけは後の側も見る（日時とお気に入りの比べだけを壊す）
                let unreadable = materials.filter { before[$0] == nil || after[$0] == nil }.count
                return (result.modificationDateChanged, result.favoriteChanged, unreadable)
            }
            let mismatches = stateChangeMismatches(broken)
            XCTExpectFailure("前と前を比べる作りでは、ずれの一覧が空にならないはず") {
                XCTAssertEqual(mismatches, [])
            }
        }

        // MARK: - 5. アルバムの中身の数

        func testAlbumCountsSeparateDuplicatesFromDistinctPhotos() {
            let id = Self.material
            let other = Self.otherPhoto
            XCTAssertEqual(
                SkyLabWriteAnalysis.albumCounts(members: [id, id, other], materials: [id]),
                SkyLabAlbumCounts(count: 3, distinctCount: 2, materialsPresent: 1)
            )
            XCTAssertEqual(
                SkyLabWriteAnalysis.albumCounts(members: [], materials: [id]),
                SkyLabAlbumCounts(count: 0, distinctCount: 0, materialsPresent: 0)
            )
        }

        /// 陽性対照：件数をそのまま「異なる写真の数」にする作りでは、重なりが見えない
        func testAlbumCountsPositiveControlDetectsCountUsedAsDistinct() {
            let id = Self.material
            let members = [id, id, Self.otherPhoto]
            let broken = SkyLabAlbumCounts(
                count: members.count,
                distinctCount: members.count,
                materialsPresent: Set(members).intersection([id]).count
            )
            XCTExpectFailure("件数を異なる数にする作りでは、確かめが失敗するはず") {
                XCTAssertEqual(broken, SkyLabAlbumCounts(count: 3, distinctCount: 2, materialsPresent: 1))
            }
        }

        // MARK: - 6. 変更履歴の集計

        /// 直前の印から 3 件。直後の印は 2 件目の印（位置 1）。3 件目は操作の後に来た、ほかの写真の変更
        private static var scenarioEntries: [SkyLabHistoryEntry] {
            [
                SkyLabHistoryEntry(
                    token: token(1),
                    assets: SkyLabChangeSets(),
                    albums: SkyLabChangeSets(inserted: [probeAlbum])
                ),
                SkyLabHistoryEntry(
                    token: token(2),
                    assets: SkyLabChangeSets(updated: [material, otherPhoto]),
                    albums: SkyLabChangeSets(updated: [probeAlbum, foreignAlbum])
                ),
                SkyLabHistoryEntry(
                    token: token(3),
                    assets: SkyLabChangeSets(inserted: [otherPhoto2]),
                    albums: nil
                ),
            ]
        }

        private static let scenarioExpected = SkyLabHistoryObservation(
            secondsAfterOperation: 1.5,
            failure: nil,
            changesSinceBefore: 3,
            changesSinceAfter: 1,
            failureSinceAfter: nil,
            assetDetailsUnavailable: 0,
            albumDetailsUnavailable: 1,
            materialInsertedChanges: 0,
            materialUpdatedChanges: 1,
            materialDeletedChanges: 0,
            otherAssetsChanged: 2,
            probeAlbumInsertedChanges: 1,
            probeAlbumUpdatedChanges: 1,
            probeAlbumDeletedChanges: 0,
            otherAlbumsChanged: 1,
            afterTokenIndexByData: 1,
            afterTokenIndexByObject: 1,
            objectComparisonUnavailable: 1
        )

        func testHistoryObservationCountsScenario() {
            let entries = Self.scenarioEntries
            let observation = SkyLabWriteAnalysis.historyObservation(
                sinceBefore: .entries(entries),
                sinceAfter: .entries([entries[2]]),
                afterToken: Self.token(2),
                objectMatches: [false, true, nil],
                materials: [Self.material],
                probeAlbum: Self.probeAlbum,
                secondsAfterOperation: 1.5
            )
            XCTAssertEqual(observation, Self.scenarioExpected)
        }

        func testHistoryObservationKeepsFailuresAndZeroCounts() {
            let observation = SkyLabWriteAnalysis.historyObservation(
                sinceBefore: .failed(.tokenExpired),
                sinceAfter: .failed(.detailsUnavailable),
                afterToken: Self.token(2),
                objectMatches: [],
                materials: [Self.material],
                probeAlbum: Self.probeAlbum,
                secondsAfterOperation: 0
            )
            XCTAssertEqual(observation.failure, .tokenExpired)
            XCTAssertEqual(observation.failureSinceAfter, .detailsUnavailable)
            XCTAssertNil(observation.changesSinceAfter)
            XCTAssertEqual(observation.changesSinceBefore, 0)
            XCTAssertNil(observation.afterTokenIndexByData)
            XCTAssertNil(observation.afterTokenIndexByObject)
        }

        /// 陽性対照：このシナリオは、よくある壊れ方（最後の位置を返す・最初に比べられた位置を返す・
        /// 更新を数えない・素材を引かない）を見分けられる
        func testHistoryObservationPositiveControlScenarioDetectsBrokenCounting() {
            let entries = Self.scenarioEntries
            let materials: Set<SkyPhotoID> = [Self.material]
            let expected = Self.scenarioExpected

            // 最後の位置を返す作り
            let lastIndex: Int? = entries.indices.last
            // 比べられた（nil でない）最初の位置を返す作り
            let firstCompared: Int? = [false, true, nil].firstIndex { $0 != nil }
            // 更新を数えない作り（足された写真だけを見る）
            let insertedOnly = entries.filter { !($0.assets?.inserted.isDisjoint(with: materials) ?? true) }.count
            // 素材を引かない作り
            let allAssets = entries.reduce(into: Set<SkyPhotoID>()) { set, entry in
                if let assets = entry.assets { set.formUnion(assets.inserted.union(assets.updated).union(assets.deleted)) }
            }.count

            XCTExpectFailure("壊した作りの値は、期待と一致しないはず") {
                XCTAssertEqual(lastIndex, expected.afterTokenIndexByData)
                XCTAssertEqual(firstCompared, expected.afterTokenIndexByObject)
                XCTAssertEqual(insertedOnly, expected.materialUpdatedChanges)
                XCTAssertEqual(allAssets, expected.otherAssetsChanged)
            }
        }

        // MARK: - 7. 流れ全体（偽物の写真ライブラリ）

        private static let expectedAlbumAfter: [SkyLabAlbumReading] = [
            .present(SkyLabAlbumCounts(count: 0, distinctCount: 0, materialsPresent: 0)), // 作る
            .present(SkyLabAlbumCounts(count: 1, distinctCount: 1, materialsPresent: 1)), // 足す
            .present(SkyLabAlbumCounts(count: 0, distinctCount: 0, materialsPresent: 0)), // 外す
            .present(SkyLabAlbumCounts(count: 1, distinctCount: 1, materialsPresent: 1)), // もう一度足す（1 回目）
            .present(SkyLabAlbumCounts(count: 1, distinctCount: 1, materialsPresent: 1)), // 2 回目（偽物は重ねない）
            .present(SkyLabAlbumCounts(count: 1, distinctCount: 1, materialsPresent: 1)), // お気に入り
            .missing, // 片付け
        ]

        private func makeSession(_ library: FakeWriteLibrary) -> SkyLabWriteProbeSession {
            let clock = FakeClock()
            return SkyLabWriteProbeSession(backend: library, configuration: Self.configuration, now: { clock.tick() })
        }

        /// 決まった順に全部の手を流す。お気に入りの手の間に、開発者の代わりに偽物でお気に入りを切り替える
        private func runFullSequence(_ library: FakeWriteLibrary) async throws -> [SkyLabWriteObservation] {
            let session = makeSession(library)
            _ = try await session.prepare()
            var observations: [SkyLabWriteObservation] = []
            for step in [SkyLabWriteStep.create, .add, .remove, .addAgainFirst, .addAgainSecond] {
                try await observations.append(session.perform(step))
            }
            try await session.beginFavorite()
            library.toggleFavorite(Self.material)
            try await observations.append(session.finishFavorite())
            try await observations.append(session.perform(.cleanup))
            let next = await session.nextStep
            XCTAssertNil(next, "全部済んだのに次の手がある")
            return observations
        }

        /// 手ごとのアルバムの後の様子が期待と違う手の番号
        private func albumMismatches(_ observations: [SkyLabWriteObservation]) -> [Int] {
            guard observations.count == Self.expectedAlbumAfter.count else { return [-1] }
            return observations.indices.filter { observations[$0].albumAfter != Self.expectedAlbumAfter[$0] }
        }

        func testFullSequenceRecordsAlbumContentsAtEveryStep() async throws {
            let library = FakeWriteLibrary(materials: [Self.material], configuration: Self.configuration)
            let observations = try await runFullSequence(library)
            XCTAssertEqual(observations.map(\.step), SkyLabWriteStep.order)
            XCTAssertTrue(observations.allSatisfy(\.succeeded))
            XCTAssertEqual(albumMismatches(observations), [])
            XCTAssertEqual(observations[0].albumBefore, .notApplicable)
        }

        func testFullSequenceCleansUpOnlyTheAlbumCreatedThisRun() async throws {
            let library = FakeWriteLibrary(materials: [Self.material], configuration: Self.configuration)
            _ = try await runFullSequence(library)
            XCTAssertEqual(library.createdIDs.count, 1)
            XCTAssertEqual(library.deletedIDs, library.createdIDs)
            XCTAssertTrue(library.albumExists(Self.foreignAlbum), "ほかのアルバムが消えた")
            XCTAssertTrue(library.albumExists(FakeWriteLibrary.materialAlbum), "素材のアルバムが消えた")
        }

        func testFullSequenceHistoryShowsAlbumChangesAndFavoriteAsUpdate() async throws {
            let library = FakeWriteLibrary(materials: [Self.material], configuration: Self.configuration)
            let observations = try await runFullSequence(library)
            // 偽物は 1 つの操作で 1 件だけ履歴を足すので、直後の印はいつも位置 0・直後からは 0 件
            for observation in observations {
                XCTAssertEqual(observation.historyRightAfter.changesSinceBefore, 1, "\(observation.step)")
                XCTAssertEqual(observation.historyRightAfter.changesSinceAfter, 0, "\(observation.step)")
                XCTAssertEqual(observation.historyRightAfter.afterTokenIndexByData, 0, "\(observation.step)")
                XCTAssertEqual(observation.historyRightAfter.afterTokenIndexByObject, 0, "\(observation.step)")
                XCTAssertFalse(observation.beforeAndAfterTokensEqualByData, "\(observation.step)")
            }
            XCTAssertEqual(observations[0].historyRightAfter.probeAlbumInsertedChanges, 1)
            XCTAssertEqual(observations[1].historyRightAfter.probeAlbumUpdatedChanges, 1)
            XCTAssertEqual(observations[6].historyRightAfter.probeAlbumDeletedChanges, 1)
            let favorite = observations[5]
            XCTAssertNil(favorite.operationMilliseconds)
            XCTAssertEqual(favorite.favoriteChanged, 1)
            XCTAssertEqual(favorite.modificationDateChanged, 1)
            XCTAssertEqual(favorite.historyRightAfter.materialUpdatedChanges, 1)
            XCTAssertEqual(observations[1].modificationDateChanged, 0, "偽物は足しても写真を更新しない")
        }

        /// 陽性対照：足したつもりで足していない作り（変更の要求が作れず黙って戻る）を、手ごとの数で見つけられる
        func testFullSequencePositiveControlDetectsSilentAddFailure() async throws {
            let library = FakeWriteLibrary(materials: [Self.material], configuration: Self.configuration)
            library.quirk = .addDoesNothing
            let observations = try await runFullSequence(library)
            let mismatches = albumMismatches(observations)
            XCTExpectFailure("足さない作りでは、アルバムの数のずれが空にならないはず") {
                XCTAssertEqual(mismatches, [])
            }
        }

        /// 陽性対照：ほかのアルバムを消す作りを、片付けの確かめで見つけられる
        func testFullSequencePositiveControlDetectsDeletingAnotherAlbum() async throws {
            let library = FakeWriteLibrary(materials: [Self.material], configuration: Self.configuration)
            library.quirk = .deleteHitsForeignAlbum
            _ = try await runFullSequence(library)
            let deleted = library.deletedIDs
            let created = library.createdIDs
            let foreignExists = library.albumExists(Self.foreignAlbum)
            XCTExpectFailure("ほかのアルバムを消す作りでは、片付けの確かめが失敗するはず") {
                XCTAssertEqual(deleted, created)
                XCTAssertTrue(foreignExists)
            }
        }

        // MARK: - 8. 止め方とやり直し

        func testStepsBeforePrepareOrOutOfOrderAreRefusedWithoutWriting() async throws {
            let library = FakeWriteLibrary(materials: [Self.material], configuration: Self.configuration)
            let session = makeSession(library)
            let beforePrepare = await errorOf { _ = try await session.perform(.create) }
            XCTAssertEqual(beforePrepare as? SkyLabWriteError, .notPrepared)
            _ = try await session.prepare()
            let skipped = await errorOf { _ = try await session.perform(.add) }
            let favorite = await errorOf { _ = try await session.perform(.favorite) }
            let earlyFavorite = await errorOf { try await session.beginFavorite() }
            let secondPrepare = await errorOf { _ = try await session.prepare() }
            XCTAssertEqual(skipped as? SkyLabWriteError, .stepOutOfOrder(expected: .create))
            XCTAssertEqual(favorite as? SkyLabWriteError, .stepOutOfOrder(expected: .create))
            XCTAssertEqual(earlyFavorite as? SkyLabWriteError, .stepOutOfOrder(expected: .create))
            XCTAssertEqual(secondPrepare as? SkyLabWriteError, .stepOutOfOrder(expected: .create))
            XCTAssertEqual(library.mutationCount, 0)
        }

        func testPrepareRefusesWhenSameNamedAlbumAlreadyExists() async {
            let library = FakeWriteLibrary(materials: [Self.material], configuration: Self.configuration)
            library.addForeignAlbum(titled: Self.configuration.probeAlbumTitle)
            let session = makeSession(library)
            let error = await errorOf { _ = try await session.prepare() }
            XCTAssertEqual(error as? SkyLabWriteError, .probeAlbumAlreadyExists(count: 1))
            XCTAssertEqual(library.createdIDs, [])
            XCTAssertEqual(library.deletedIDs, [])
        }

        func testCreateRechecksSameNamedAlbumRightBeforeCreating() async throws {
            let library = FakeWriteLibrary(materials: [Self.material], configuration: Self.configuration)
            let session = makeSession(library)
            _ = try await session.prepare()
            library.addForeignAlbum(titled: Self.configuration.probeAlbumTitle)
            let observation = try await session.perform(.create)
            XCTAssertFalse(observation.succeeded)
            XCTAssertEqual(observation.failure, "probe-album-already-exists-1")
            XCTAssertEqual(library.createdIDs, [])
            let next = await session.nextStep
            XCTAssertEqual(next, .create)
        }

        func testFailedOperationIsRecordedAndCanBeRetried() async throws {
            let library = FakeWriteLibrary(materials: [Self.material], configuration: Self.configuration)
            let session = makeSession(library)
            _ = try await session.prepare()
            _ = try await session.perform(.create)
            library.failNextAdd = .photoKit(isPhotosDomain: true, code: 3072)
            let failed = try await session.perform(.add)
            XCTAssertFalse(failed.succeeded)
            XCTAssertEqual(failed.failure, "photos-3072")
            XCTAssertEqual(failed.albumAfter, .present(SkyLabAlbumCounts(count: 0, distinctCount: 0, materialsPresent: 0)))
            let stillAdd = await session.nextStep
            XCTAssertEqual(stillAdd, .add)
            let retried = try await session.perform(.add)
            XCTAssertTrue(retried.succeeded)
            let next = await session.nextStep
            XCTAssertEqual(next, .remove)
        }

        func testRereadUsesTheSameBeforeTokenAndSeesLateChanges() async throws {
            let library = FakeWriteLibrary(materials: [Self.material], configuration: Self.configuration)
            let session = makeSession(library)
            _ = try await session.prepare()
            _ = try await session.perform(.create)
            let added = try await session.perform(.add)
            library.appendUnrelatedChange(Self.otherPhoto)
            let later = try await session.rereadLastHistory()
            XCTAssertEqual(added.historyRightAfter.changesSinceBefore, 1)
            XCTAssertEqual(later.changesSinceBefore, 2)
            XCTAssertEqual(later.changesSinceAfter, 1)
            XCTAssertEqual(later.afterTokenIndexByData, 0)
            XCTAssertEqual(later.otherAssetsChanged, 1)
            XCTAssertGreaterThan(later.secondsAfterOperation, added.historyRightAfter.secondsAfterOperation)
        }

        // MARK: - 9. 結果のファイル

        /// 結果のファイルに出てはいけない文字列（識別子・アルバムの名前・印の中身）
        private func forbiddenStrings(_ library: FakeWriteLibrary) -> [String] {
            var strings = [
                Self.material.rawValue,
                Self.configuration.materialAlbumTitle,
                Self.configuration.probeAlbumTitle,
                FakeWriteLibrary.materialAlbum.rawValue,
                Self.foreignAlbum.rawValue,
            ]
            strings += library.createdIDs.map(\.rawValue)
            strings += (0 ... 9).map { Self.token($0).archived.base64EncodedString() }
            return strings
        }

        private func leaks(in json: String, of forbidden: [String]) -> [String] {
            forbidden.filter { json.contains($0) || json.contains($0.replacingOccurrences(of: "/", with: "\\/")) }
        }

        func testResultFileHasNoIdentifiersTitlesOrTokens() async throws {
            let library = FakeWriteLibrary(materials: [Self.material], configuration: Self.configuration)
            let observations = try await runFullSequence(library)
            let result = SkyLabWriteProbeResult(
                device: SkyLabPoCDeviceInfo(modelIdentifier: "iPhone0,0", systemVersion: "0.0.0"),
                startedAt: Date(timeIntervalSince1970: 0),
                materialCount: 1,
                totalsAtStart: nil,
                totalsAfterCleanup: nil,
                observations: observations,
                notes: []
            )
            let json = try String(decoding: SkyLabPoCResultWriter.encoder().encode(result), as: UTF8.self)
            XCTAssertEqual(leaks(in: json, of: forbiddenStrings(library)), [])
            XCTAssertTrue(json.contains("addAgainSecond"), "記録の中身が書かれていない")
        }

        /// 陽性対照：識別子・名前・印をそのまま持つ記録なら、漏れの確かめが見つける
        func testResultFilePositiveControlDetectsLeakyRecord() throws {
            let library = FakeWriteLibrary(materials: [Self.material], configuration: Self.configuration)
            let leaky = LeakyRecord(
                photo: Self.material.rawValue,
                albumTitle: Self.configuration.probeAlbumTitle,
                album: Self.foreignAlbum.rawValue,
                token: Self.token(3).archived
            )
            let json = try String(decoding: SkyLabPoCResultWriter.encoder().encode(leaky), as: UTF8.self)
            let found = leaks(in: json, of: forbiddenStrings(library))
            XCTAssertEqual(found.count, 4, "漏れの確かめが、漏らした 4 つを見つけられない")
            XCTExpectFailure("漏らす記録では「漏れが無い」の確かめが失敗するはず") {
                XCTAssertEqual(found, [])
            }
        }

        func testWriterUsesProbeFileNameAndRoundTrips() throws {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("SkyAlbumWriteProbeTests-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let result = SkyLabWriteProbeResult(
                device: SkyLabPoCDeviceInfo(modelIdentifier: "iPhone0,0", systemVersion: "0.0.0"),
                startedAt: Date(timeIntervalSince1970: 1_800_000_000),
                materialCount: 1,
                totalsAtStart: SkyLabLibraryTotals(assetCount: 10, albumCount: 2),
                totalsAfterCleanup: SkyLabLibraryTotals(assetCount: 10, albumCount: 2),
                observations: [],
                notes: ["見本"]
            )
            let url = try SkyLabWriteProbeResultWriter.write(result, to: directory)
            XCTAssertTrue(url.lastPathComponent.hasPrefix("sky-album-write-probe-"))
            XCTAssertTrue(url.lastPathComponent.hasSuffix(".json"))
            let decoded = try SkyLabPoCResultWriter.decoder().decode(SkyLabWriteProbeResult.self, from: Data(contentsOf: url))
            XCTAssertEqual(decoded, result)
        }

        // MARK: - 10. アルバムの識別子が漏れないこと

        private func leakPaths(_ value: some Hashable) -> [String] {
            var dumped = ""
            dump(value, to: &dumped)
            return [
                String(describing: value),
                String(reflecting: value),
                "\(value)",
                "\([value])",
                String(describing: Optional(value)),
                "\(["k": value])",
                "\(Set([value]))",
                dumped,
            ]
        }

        func testAlbumIDDoesNotLeakRawValueOnAnyPath() {
            let raw = Self.probeAlbum.rawValue
            for (index, path) in leakPaths(Self.probeAlbum).enumerated() {
                XCTAssertFalse(path.contains(raw), "経路 \(index) で漏れた")
            }
        }

        /// 陽性対照：中身を伏せない型では、どの経路も rawValue を含む（＝各経路が漏れを見つけられる）
        func testAlbumIDLeakDetectionPositiveControlEveryPathFindsLeakyID() {
            let raw = Self.probeAlbum.rawValue
            let paths = leakPaths(LeakyAlbumID(rawValue: raw))
            XCTAssertEqual(paths.count, 8)
            for (index, path) in paths.enumerated() {
                XCTAssertTrue(path.contains(raw), "経路 \(index) は漏れを見つけられない")
            }
        }

        // MARK: - 11. 失敗の書き方

        func testFailureRecordUsesShortCodesWithoutIdentifiers() {
            XCTAssertEqual(SkyLabWriteAnalysis.failureRecord(SkyLabWriteError.permissionInsufficient(.limited)), "permission-limited")
            XCTAssertEqual(SkyLabWriteAnalysis.failureRecord(SkyLabWriteError.editNotAllowed), "edit-not-allowed")
            XCTAssertEqual(
                SkyLabWriteAnalysis.failureRecord(SkyLabWriteError.photoKit(isPhotosDomain: false, code: -1)),
                "other-domain--1"
            )
            XCTAssertEqual(
                SkyLabWriteAnalysis.failureRecord(NSError(domain: PHPhotosErrorDomain, code: 3072)),
                "photos-3072"
            )
            XCTAssertEqual(SkyLabWriteAnalysis.failureRecord(NSError(domain: "見本", code: 7)), "unexpected-7")
        }

        // MARK: - 12. 並びの手：見本（要件 8.23 の門・タスク 17.11）

        //  素材のアルバムの並びは、撮影日時の順と違う並びにする（番号付けが日時を見ていることを確かめるため）。
        //  撮影日時の新しい順の番号は、Newest が 1・Middle が 2・Oldest が 3

        private static let orderOldest = SkyPhotoID(rawValue: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa/L0/011")
        private static let orderNewest = SkyPhotoID(rawValue: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa/L0/012")
        private static let orderMiddle = SkyPhotoID(rawValue: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa/L0/013")
        private static let orderMaterials = [orderOldest, orderNewest, orderMiddle]
        private static let orderDates: [SkyPhotoID: Date] = [
            orderOldest: Date(timeIntervalSince1970: 1_700_000_000),
            orderNewest: Date(timeIntervalSince1970: 1_700_200_000),
            orderMiddle: Date(timeIntervalSince1970: 1_700_100_000),
        ]
        private static let orderConfiguration = SkyLabWriteProbeConfiguration(
            materialAlbumTitle: "見本の素材のアルバム",
            probeAlbumTitle: "見本の並びのアルバム",
            maximumMaterialCount: 3
        )

        // MARK: - 13. 並びの手：手の順

        /// 済んだ並び → 次の手の表。ずれた行の番号を返す
        private func orderStepMismatches(_ next: ([SkyLabOrderStep]) -> SkyLabOrderStep?) -> [Int] {
            let order = SkyLabOrderStep.order
            var table: [([SkyLabOrderStep], SkyLabOrderStep?)] = []
            for count in 0 ... order.count {
                table.append((Array(order.prefix(count)), count < order.count ? order[count] : nil))
            }
            // 頭が決まった順と違う並び（飛ばした・入れ替えた・重ねた）は止める
            table.append(([.appendFirst], nil))
            table.append(([.create, .insertThirdAtFront], nil))
            table.append(([.create, .appendFirst, .appendFirst], nil))
            return table.enumerated().filter { next($0.element.0) != $0.element.1 }.map(\.offset)
        }

        func testOrderStepsFollowDesignAndStopOnWrongPrefix() {
            XCTAssertEqual(
                SkyLabOrderStep.order,
                [
                    .create, .appendFirst, .appendSecond, .insertThirdAtFront,
                    .removeFirstTwo, .insertTwoAtFront, .insertExistingAtFront, .cleanup,
                ]
            )
            XCTAssertEqual(orderStepMismatches { SkyLabOrderStep.next(after: $0) }, [])
        }

        /// 陽性対照：落ちうる手を飛ばす作りと、済んだ数だけで次を決める作りでは、表がずれる
        func testOrderStepsPositiveControlDetectsSkippedRiskyStepAndPrefixBlindness() {
            let skipsRisky: ([SkyLabOrderStep]) -> SkyLabOrderStep? = { done in
                let next = SkyLabOrderStep.next(after: done)
                return next == .insertExistingAtFront ? .cleanup : next
            }
            let countOnly: ([SkyLabOrderStep]) -> SkyLabOrderStep? = { done in
                done.count < SkyLabOrderStep.order.count ? SkyLabOrderStep.order[done.count] : nil
            }
            let skipped = orderStepMismatches(skipsRisky)
            let blind = orderStepMismatches(countOnly)
            XCTExpectFailure("壊した作りでは、ずれの一覧が空にならないはず") {
                XCTAssertEqual(skipped, [])
                XCTAssertEqual(blind, [])
            }
        }

        // MARK: - 14. 並びの手：役の決め方（結果が見分けられる形か）

        /// 理想の写真ライブラリ（足すと後ろ・差し込むと先頭・外すと消える・重ねる）で、手ごとの後の並びを出す
        private static func idealOrders(_ targets: (SkyLabOrderStep) -> [Int]) -> [[Int]] {
            var album: [Int] = []
            var orders: [[Int]] = []
            for step in SkyLabOrderStep.order {
                let numbers = targets(step)
                switch step {
                case .create, .cleanup:
                    break
                case .appendFirst, .appendSecond:
                    album.append(contentsOf: numbers)
                case .removeFirstTwo:
                    album.removeAll { numbers.contains($0) }
                case .insertThirdAtFront, .insertTwoAtFront, .insertExistingAtFront:
                    album.insert(contentsOf: numbers, at: 0)
                }
                orders.append(album)
            }
            return orders
        }

        /// 役の決め方が、結果を見分けられる形かを確かめ、外れた決まりの名前を返す
        private func roleViolations(_ targets: (SkyLabOrderStep) -> [Int]) -> [String] {
            let orders = Self.idealOrders(targets)
            let position = { (step: SkyLabOrderStep) in SkyLabOrderStep.order.firstIndex(of: step) ?? 0 }
            let after = { (step: SkyLabOrderStep) in orders[position(step)] }
            let before = { (step: SkyLabOrderStep) in position(step) > 0 ? orders[position(step) - 1] : [] }
            let byDate: Set<[Int]> = [[1, 2, 3], [3, 2, 1]]
            var violations: [String] = []
            // 3 枚そろった後の並びは、撮影日時の新しい順とも古い順とも違う（写真アプリの見た目で、日時の並びと見分けるため）
            if byDate.contains(after(.insertThirdAtFront)) { violations.append("insertThird-looks-like-date-order") }
            if byDate.contains(after(.insertTwoAtFront)) { violations.append("insertTwo-looks-like-date-order") }
            // 外した 2 枚を、外す前のアルバムの中の順と逆で差し込む（並びが保たれるかを見分けるため）
            let two = targets(.insertTwoAtFront)
            let relative = before(.removeFirstTwo).filter { two.contains($0) }
            if two.count != 2 || Set(two) != Set(targets(.removeFirstTwo)) || relative != Array(two.reversed()) {
                violations.append("insertTwo-not-reversed")
            }
            // もうある 1 枚は、直前のアルバムにあって位置 0 に無い（動いたのか、何も起きないのかを見分けるため）
            let existing = targets(.insertExistingAtFront)
            let current = before(.insertExistingAtFront)
            if existing.count != 1 || !current.contains(existing[0]) || current.first == existing[0] {
                violations.append("existing-indistinguishable")
            }
            // 3 枚とも使う
            if Set(SkyLabOrderStep.order.flatMap(targets)) != [1, 2, 3] { violations.append("not-all-materials") }
            return violations
        }

        func testOrderRolesMakeResultsDistinguishable() {
            XCTAssertEqual(roleViolations { $0.targets }, [])
            XCTAssertEqual(
                Self.idealOrders { $0.targets },
                [[], [1], [1, 3], [2, 1, 3], [2], [3, 1, 2], [2, 3, 1, 2], [2, 3, 1, 2]]
            )
        }

        /// 陽性対照：日時の順に見える決め方・2 枚を前と同じ順で差し込む決め方・位置 0 の写真を「もうある 1 枚」に
        /// する決め方は、どれも見つけられる
        func testOrderRolesPositiveControlDetectsIndistinguishableRoles() {
            let dateLike = roleViolations { step in
                switch step {
                case .appendFirst: [2]
                case .insertThirdAtFront: [1]
                case .removeFirstTwo: [2, 3]
                case .insertTwoAtFront: [3, 2]
                default: step.targets
                }
            }
            let sameOrder = roleViolations { $0 == .insertTwoAtFront ? [1, 3] : $0.targets }
            let headExisting = roleViolations { $0 == .insertExistingAtFront ? [3] : $0.targets }
            XCTAssertEqual(dateLike, ["insertThird-looks-like-date-order", "insertTwo-looks-like-date-order"])
            XCTExpectFailure("見分けられない決め方では、外れた決まりの一覧が空にならないはず") {
                XCTAssertEqual(dateLike, [])
                XCTAssertEqual(sameOrder, [])
                XCTAssertEqual(headExisting, [])
            }
        }

        // MARK: - 15. 並びの手：始めてよいか・番号の付け方・先頭と末尾

        private func orderPreflightMismatches(_ preflight: (Int, Int) -> SkyLabWriteError?) -> [Int] {
            let table: [(Int, Int, SkyLabWriteError?)] = [
                (3, 0, nil),
                (0, 0, .materialCountOutOfRange(count: 0)),
                (1, 0, .materialCountOutOfRange(count: 1)),
                (2, 0, .materialCountOutOfRange(count: 2)),
                (4, 0, .materialCountOutOfRange(count: 4)),
                (3, 1, .probeAlbumAlreadyExists(count: 1)),
            ]
            return table.enumerated().filter { preflight($0.element.0, $0.element.1) != $0.element.2 }.map(\.offset)
        }

        func testOrderPreflightRequiresExactlyThreeMaterialsAndNoSameNamedAlbum() {
            XCTAssertEqual(
                orderPreflightMismatches { SkyLabOrderAnalysis.preflight(materialCount: $0, existingProbeAlbums: $1) },
                []
            )
        }

        /// 陽性対照：今の手の始め方（1〜3 枚なら通す）では、表がずれる
        func testOrderPreflightPositiveControlDetectsAcceptingFewerMaterials() {
            let mismatches = orderPreflightMismatches {
                SkyLabWriteAnalysis.preflight(materialCount: $0, existingProbeAlbums: $1, maximumMaterialCount: 3)
            }
            XCTExpectFailure("1〜3 枚を通す作りでは、ずれの一覧が空にならないはず") {
                XCTAssertEqual(mismatches, [])
            }
        }

        private func newestFirstMismatches(_ rank: ([SkyPhotoID], [SkyPhotoID: Date]) -> [SkyPhotoID]?) -> [Int] {
            let old = Self.orderOldest
            let new = Self.orderNewest
            let mid = Self.orderMiddle
            let dates = Self.orderDates
            let table: [([SkyPhotoID], [SkyPhotoID: Date], [SkyPhotoID]?)] = [
                ([old, new, mid], dates, [new, mid, old]),
                // 並べる前の順に関わらない
                ([mid, old, new], dates, [new, mid, old]),
                // 日時の無い写真がある
                ([old, new, mid], dates.filter { $0.key != mid }, nil),
                // 同じ日時がある
                ([old, new, mid], [old: dates[old] ?? Date(), new: dates[old] ?? Date(), mid: dates[mid] ?? Date()], nil),
            ]
            return table.enumerated().filter { rank($0.element.0, $0.element.1) != $0.element.2 }.map(\.offset)
        }

        func testNewestFirstRanksByCreationDateAndRefusesMissingOrTiedDates() {
            XCTAssertEqual(newestFirstMismatches { SkyLabOrderAnalysis.newestFirst($0, creationDates: $1) }, [])
        }

        /// 陽性対照：古い順に並べる作りと、同じ日時を見ない作りでは、表がずれる
        func testNewestFirstPositiveControlDetectsAscendingAndTieBlindness() {
            let sorted: ([SkyPhotoID], [SkyPhotoID: Date], Bool) -> [SkyPhotoID]? = { materials, dates, newestFirst in
                let dated = materials.compactMap { id in dates[id].map { (id, $0) } }
                guard dated.count == materials.count else { return nil }
                return dated.sorted { newestFirst ? $0.1 > $1.1 : $0.1 < $1.1 }.map(\.0)
            }
            let ascending = newestFirstMismatches { sorted($0, $1, false) }
            let tieBlind = newestFirstMismatches { sorted($0, $1, true) }
            XCTAssertEqual(tieBlind, [3], "同じ日時を見ない作りは、同じ日時の行だけがずれるはず")
            XCTExpectFailure("壊した作りでは、ずれの一覧が空にならないはず") {
                XCTAssertEqual(ascending, [])
                XCTAssertEqual(tieBlind, [])
            }
        }

        func testOrderNumbersFollowCreationRankNotAlbumPosition() {
            let ranked = [Self.orderNewest, Self.orderMiddle, Self.orderOldest]
            XCTAssertEqual(
                SkyLabOrderAnalysis.numbers(members: [Self.orderOldest, Self.orderNewest, Self.otherPhoto], ranked: ranked),
                [3, 1, 0]
            )
            XCTAssertEqual(SkyLabOrderAnalysis.numbers(members: [Self.orderMiddle, Self.orderMiddle], ranked: ranked), [2, 2])
            XCTAssertEqual(SkyLabOrderAnalysis.numbers(members: [], ranked: ranked), [])
        }

        /// 陽性対照：アルバムの中の位置を番号にする作りでは、確かめが失敗する
        func testOrderNumbersPositiveControlDetectsAlbumPositionUsedAsNumber() {
            let members = [Self.orderOldest, Self.orderNewest, Self.otherPhoto]
            let broken = members.indices.map { $0 + 1 }
            XCTExpectFailure("位置を番号にする作りでは、確かめが失敗するはず") {
                XCTAssertEqual(broken, [3, 1, 0])
            }
        }

        private func placementMismatches(_ place: ([Int], [Int]?) -> (head: Bool?, tail: Bool?)) -> [Int] {
            let table: [([Int], [Int]?, Bool?, Bool?)] = [
                ([2], [2, 1, 3], true, false),
                ([3, 1], [3, 1, 2], true, false),
                // 同じ写真でも、順が違えば先頭ではない
                ([1, 3], [3, 1, 2], false, false),
                ([3], [1, 3], false, true),
                ([1], [1], true, true),
                ([1, 3], [2], false, false),
                ([], [1, 2], nil, nil),
                ([2], nil, nil, nil),
            ]
            return table.enumerated().filter { row in
                let result = place(row.element.0, row.element.1)
                return result.head != row.element.2 || result.tail != row.element.3
            }.map(\.offset)
        }

        func testOrderPlacementComparesHeadAndTailInRequestedOrder() {
            XCTAssertEqual(placementMismatches { SkyLabOrderAnalysis.placement(requested: $0, in: $1) }, [])
        }

        /// 陽性対照：順を見ずに、同じ写真が入っているかだけを見る作りでは、表がずれる
        func testOrderPlacementPositiveControlDetectsOrderBlindness() {
            let broken: ([Int], [Int]?) -> (head: Bool?, tail: Bool?) = { requested, order in
                guard !requested.isEmpty, let order else { return (nil, nil) }
                return (
                    Set(order.prefix(requested.count)) == Set(requested),
                    Set(order.suffix(requested.count)) == Set(requested)
                )
            }
            let mismatches = placementMismatches(broken)
            XCTExpectFailure("順を見ない作りでは、ずれの一覧が空にならないはず") {
                XCTAssertEqual(mismatches, [])
            }
        }

        // MARK: - 16. 並びの手：許可の門

        /// 並びの手の口を 2 つとも 1 回ずつ呼び、それぞれのエラーを返す（成功なら nil）
        private func errorsOfOrderOperations(_ operations: SkyLabOrderOperations) async -> [Error?] {
            await [
                errorOf { _ = try await operations.creationDates(for: [Self.material]) },
                errorOf { try await operations.insertAtFront([Self.material], of: Self.probeAlbum) },
            ]
        }

        func testOrderGateBlocksBothOperationsAndNeverCallsBackendUnlessAuthorized() async {
            for state in Self.blockedStates {
                let backend = CountingOrderOperations()
                let gate = SkyLabGatedOrderOperations(authorization: { state }, backend: backend)
                let errors = await errorsOfOrderOperations(gate)
                XCTAssertEqual(errors.count, 2)
                for (index, error) in errors.enumerated() {
                    XCTAssertEqual(error as? SkyLabWriteError, .permissionInsufficient(state), "\(state) の口 \(index) が止まらない")
                }
                XCTAssertEqual(backend.calls, 0, "\(state) で backend が呼ばれた")
            }
        }

        func testOrderGatePassesWhenAuthorizedAndReadsAuthorizationOnEveryCall() async {
            let backend = CountingOrderOperations()
            let auth = SequencedWriteAuthorization([.authorized, .authorized, .denied])
            let gate = SkyLabGatedOrderOperations(authorization: { auth.next() }, backend: backend)
            let errors = await errorsOfOrderOperations(gate)
            let third = await errorOf { try await gate.insertAtFront([Self.material], of: Self.probeAlbum) }
            XCTAssertEqual(errors.compactMap { $0 }.count, 0)
            XCTAssertEqual(third as? SkyLabWriteError, .permissionInsufficient(.denied))
            XCTAssertEqual(backend.calls, 2)
            XCTAssertEqual(auth.reads, 3, "許可の読み取り回数が呼び出しの回数と違う")
        }

        /// 陽性対照：門を通さない作りでは、denied でも backend が呼ばれる
        func testOrderGatePositiveControlUngatedCallsBackendWhenDenied() async {
            let backend = CountingOrderOperations()
            let broken = UngatedOrderOperations(backend: backend)
            _ = await errorsOfOrderOperations(broken)
            let calls = backend.calls
            XCTExpectFailure("門が無い作りでは「0 回」の確かめが失敗するはず") {
                XCTAssertEqual(calls, 0)
            }
        }

        // MARK: - 17. 並びの手：流れ全体（偽物の写真ライブラリ）

        /// 手ごとの後の並び（番号）。偽物は、もうある写真も重ねて差し込む
        private static let expectedOrderAfter: [[Int]?] = [
            [], // 作る
            [1], // 1 を後ろに足す
            [1, 3], // 3 を後ろに足す
            [2, 1, 3], // 2 を先頭に差し込む
            [2], // 1 と 3 を外す
            [3, 1, 2], // 3・1 をまとめて先頭に差し込む
            [2, 3, 1, 2], // もうある 2 を先頭に差し込む
            nil, // 片付け
        ]

        /// 手ごとの、頼んだ並びが後の並びの先頭・末尾にあるか
        private static let expectedPlacement: [(head: Bool?, tail: Bool?)] = [
            (nil, nil),
            (true, true),
            (false, true),
            (true, false),
            (false, false),
            (true, false),
            (true, true),
            (nil, nil),
        ]

        private func makeOrderLibrary() -> FakeWriteLibrary {
            let library = FakeWriteLibrary(materials: Self.orderMaterials, configuration: Self.orderConfiguration)
            library.setCreationDates(Self.orderDates)
            return library
        }

        private func makeOrderSession(_ library: FakeWriteLibrary) -> SkyLabOrderProbeSession {
            let clock = FakeClock()
            return SkyLabOrderProbeSession(
                backend: library,
                orderOperations: library,
                configuration: Self.orderConfiguration,
                now: { clock.tick() }
            )
        }

        /// 決まった順に全部の手を流す
        private func runOrderSequence(_ library: FakeWriteLibrary) async throws -> [SkyLabOrderObservation] {
            let session = makeOrderSession(library)
            _ = try await session.prepare()
            var observations: [SkyLabOrderObservation] = []
            for step in SkyLabOrderStep.order {
                try await observations.append(session.perform(step))
            }
            let next = await session.nextStep
            XCTAssertNil(next, "全部済んだのに次の手がある")
            return observations
        }

        /// 後の並び・先頭と末尾が期待と違う手の番号
        private func orderSequenceMismatches(_ observations: [SkyLabOrderObservation]) -> [Int] {
            guard observations.count == Self.expectedOrderAfter.count else { return [-1] }
            return observations.indices.filter { index in
                let observation = observations[index]
                let placement = Self.expectedPlacement[index]
                return observation.orderAfter != Self.expectedOrderAfter[index]
                    || observation.requestedAtHead != placement.head
                    || observation.requestedAtTail != placement.tail
            }
        }

        func testOrderSequenceRecordsOrderAndPlacementAtEveryStep() async throws {
            let library = makeOrderLibrary()
            let observations = try await runOrderSequence(library)
            XCTAssertEqual(observations.map(\.step), SkyLabOrderStep.order)
            XCTAssertTrue(observations.allSatisfy(\.succeeded))
            XCTAssertEqual(orderSequenceMismatches(observations), [])
            XCTAssertEqual(observations.map(\.requested), SkyLabOrderStep.order.map(\.targets))
            XCTAssertNil(observations[0].orderBefore)
            XCTAssertEqual(observations[0].albumBefore, .notApplicable)
            // 次の手の前の並びは、前の手の後の並びと同じ
            for index in 1 ..< observations.count {
                XCTAssertEqual(observations[index].orderBefore, observations[index - 1].orderAfter, "\(observations[index].step)")
            }
            // もうある 1 枚を差し込んだ後の重なりは、件数と異なる写真の数の差に出る（偽物は重ねる）
            XCTAssertEqual(observations[6].albumAfter, .present(SkyLabAlbumCounts(count: 4, distinctCount: 3, materialsPresent: 3)))
            XCTAssertEqual(observations[7].albumAfter, .missing)
        }

        func testOrderSequenceHistoryShowsEveryWriteAndCleansUpOnlyItsAlbum() async throws {
            let library = makeOrderLibrary()
            let observations = try await runOrderSequence(library)
            XCTAssertEqual(observations[0].historyRightAfter.probeAlbumInsertedChanges, 1)
            for observation in observations[1 ... 6] {
                XCTAssertEqual(observation.historyRightAfter.probeAlbumUpdatedChanges, 1, "\(observation.step)")
                XCTAssertEqual(observation.historyRightAfter.changesSinceBefore, 1, "\(observation.step)")
                XCTAssertEqual(observation.historyRightAfter.afterTokenIndexByData, 0, "\(observation.step)")
                XCTAssertFalse(observation.beforeAndAfterTokensEqualByData, "\(observation.step)")
            }
            XCTAssertEqual(observations[7].historyRightAfter.probeAlbumDeletedChanges, 1)
            XCTAssertEqual(library.createdIDs.count, 1)
            XCTAssertEqual(library.deletedIDs, library.createdIDs)
            XCTAssertTrue(library.albumExists(Self.foreignAlbum), "ほかのアルバムが消えた")
            XCTAssertTrue(library.albumExists(FakeWriteLibrary.materialAlbum), "素材のアルバムが消えた")
        }

        /// 陽性対照：先頭でなく後ろに足す差し込み（今の addAssets と同じ動き）を、並びの表で見つけられる
        func testOrderSequencePositiveControlDetectsInsertThatAppends() async throws {
            let library = makeOrderLibrary()
            library.orderQuirk = .insertAppends
            let mismatches = try await orderSequenceMismatches(runOrderSequence(library))
            XCTExpectFailure("後ろに足す差し込みでは、ずれの一覧が空にならないはず") {
                XCTAssertEqual(mismatches, [])
            }
        }

        /// 陽性対照：頼んだ順を無視する差し込み（逆の順で入れる）を、並びの表で見つけられる
        func testOrderSequencePositiveControlDetectsInsertThatIgnoresRequestedOrder() async throws {
            let library = makeOrderLibrary()
            library.orderQuirk = .insertReversesRequest
            let mismatches = try await orderSequenceMismatches(runOrderSequence(library))
            XCTExpectFailure("頼んだ順を無視する差し込みでは、ずれの一覧が空にならないはず") {
                XCTAssertEqual(mismatches, [])
            }
        }

        // MARK: - 18. 並びの手：止め方

        func testOrderPrepareRefusesWrongCountAndUndatedOrTiedMaterialsWithoutWriting() async throws {
            let two = FakeWriteLibrary(materials: Array(Self.orderMaterials.prefix(2)), configuration: Self.orderConfiguration)
            two.setCreationDates(Self.orderDates)
            let twoSession = makeOrderSession(two)
            let twoError = await errorOf { _ = try await twoSession.prepare() }
            XCTAssertEqual(twoError as? SkyLabWriteError, .materialCountOutOfRange(count: 2))

            let tied = makeOrderLibrary()
            let sameDate = Date(timeIntervalSince1970: 1_700_000_000)
            tied.setCreationDates([Self.orderOldest: sameDate, Self.orderNewest: sameDate, Self.orderMiddle: sameDate])
            let tiedSession = makeOrderSession(tied)
            let tiedError = await errorOf { _ = try await tiedSession.prepare() }
            XCTAssertEqual(tiedError as? SkyLabOrderError, .materialDatesNotDistinct)
            let tiedNext = await tiedSession.nextStep
            XCTAssertNil(tiedNext, "番号が決まらないのに手が進められる")

            let undated = FakeWriteLibrary(materials: Self.orderMaterials, configuration: Self.orderConfiguration)
            let undatedSession = makeOrderSession(undated)
            let undatedError = await errorOf { _ = try await undatedSession.prepare() }
            XCTAssertEqual(undatedError as? SkyLabOrderError, .materialDatesNotDistinct)

            XCTAssertEqual(two.mutationCount + tied.mutationCount + undated.mutationCount, 0)
        }

        func testOrderStepsBeforePrepareOrOutOfOrderAreRefusedWithoutWriting() async throws {
            let library = makeOrderLibrary()
            let session = makeOrderSession(library)
            let beforePrepare = await errorOf { _ = try await session.perform(.create) }
            XCTAssertEqual(beforePrepare as? SkyLabWriteError, .notPrepared)
            _ = try await session.prepare()
            let skipped = await errorOf { _ = try await session.perform(.insertThirdAtFront) }
            let secondPrepare = await errorOf { _ = try await session.prepare() }
            XCTAssertEqual(skipped as? SkyLabOrderError, .stepOutOfOrder(expected: .create))
            XCTAssertEqual(secondPrepare as? SkyLabOrderError, .stepOutOfOrder(expected: .create))
            XCTAssertEqual(library.mutationCount, 0)
        }

        // MARK: - 19. 並びの手：結果のファイルと失敗の書き方

        func testOrderResultFileHasNoIdentifiersTitlesDatesOrTokens() async throws {
            let library = makeOrderLibrary()
            let observations = try await runOrderSequence(library)
            let result = SkyLabOrderProbeResult(
                device: SkyLabPoCDeviceInfo(modelIdentifier: "iPhone0,0", systemVersion: "0.0.0"),
                startedAt: Date(timeIntervalSince1970: 0),
                materialCount: 3,
                totalsAtStart: nil,
                totalsAfterCleanup: nil,
                inProgress: .insertExistingAtFront,
                observations: observations,
                notes: []
            )
            let json = try String(decoding: SkyLabPoCResultWriter.encoder().encode(result), as: UTF8.self)
            let formatter = ISO8601DateFormatter()
            var forbidden = forbiddenStrings(library)
            forbidden += Self.orderMaterials.map(\.rawValue)
            forbidden += [Self.orderConfiguration.materialAlbumTitle, Self.orderConfiguration.probeAlbumTitle]
            forbidden += Self.orderDates.values.map { formatter.string(from: $0) }
            XCTAssertEqual(leaks(in: json, of: forbidden), [])
            XCTAssertTrue(json.contains("insertTwoAtFront"), "記録の中身が書かれていない")
        }

        func testOrderWriterUsesOrderFileNameAndRoundTrips() throws {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("SkyAlbumWriteProbeTests-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let result = SkyLabOrderProbeResult(
                device: SkyLabPoCDeviceInfo(modelIdentifier: "iPhone0,0", systemVersion: "0.0.0"),
                startedAt: Date(timeIntervalSince1970: 1_800_000_000),
                materialCount: 3,
                totalsAtStart: SkyLabLibraryTotals(assetCount: 10, albumCount: 2),
                totalsAfterCleanup: nil,
                inProgress: .create,
                observations: [],
                notes: ["見本"]
            )
            let url = try SkyLabOrderProbeResultWriter.write(result, to: directory)
            XCTAssertTrue(url.lastPathComponent.hasPrefix("sky-album-order-probe-"))
            XCTAssertTrue(url.lastPathComponent.hasSuffix(".json"))
            let decoded = try SkyLabPoCResultWriter.decoder().decode(SkyLabOrderProbeResult.self, from: Data(contentsOf: url))
            XCTAssertEqual(decoded, result)
        }

        func testOrderFailureRecordUsesShortCodes() {
            XCTAssertEqual(
                SkyLabOrderAnalysis.failureRecord(SkyLabOrderError.materialDatesNotDistinct),
                "material-dates-not-distinct"
            )
            XCTAssertEqual(
                SkyLabOrderAnalysis.failureRecord(SkyLabOrderError.stepOutOfOrder(expected: .cleanup)),
                "order-step-out-of-order-cleanup"
            )
            XCTAssertEqual(SkyLabOrderAnalysis.failureRecord(SkyLabWriteError.editNotAllowed), "edit-not-allowed")
            XCTAssertEqual(SkyLabOrderAnalysis.failureRecord(NSError(domain: PHPhotosErrorDomain, code: 3300)), "photos-3300")
        }
    }

    // MARK: - 識別子の手（タスク 18.2・未決事項の 22）

    //  - 本物の PhotoKit（PhotoKitWriteLabBackend・SkyLabGatedIdentityOperations.live()・SkyLabIdentityProbeSession.live()・
    //    SkyAlbumIdentityProbeModel・写真選び）は一切呼ばない。偽物の写真ライブラリ（FakeWriteLibrary）を使う
    //  - 偽物の「外から消す・戻す・非表示にする」で、変更履歴に何で出るかと識別子が変わるかは、テストが決めた値。
    //    本物で何が起きるかを見るのは段 2（テスト端末）で、ここで見るのは、起きたことを正しく数えて答えるかだけ
    //  - 名前に PositiveControl が付くテストが陽性対照。XCTExpectFailure で「壊した作りでは失敗すること」を確かめる

    final class SkyAlbumIdentityProbeTests: XCTestCase {
        // MARK: 見本

        private static let photo = SkyPhotoID(rawValue: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa/L0/001")
        /// 戻した写真が別の識別子になったときの見本
        private static let restoredAsNew = SkyPhotoID(rawValue: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa/L0/021")
        /// 偽物の写真ライブラリに初めからある、ほかの写真（FakeWriteLibrary の初期値）
        private static let otherPhoto = SkyPhotoID(rawValue: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa/L0/002")
        private static let configuration = SkyLabWriteProbeConfiguration(
            materialAlbumTitle: "見本の素材のアルバム",
            probeAlbumTitle: "見本の作るアルバム",
            maximumMaterialCount: 3
        )

        private func makeLibrary() -> FakeWriteLibrary {
            FakeWriteLibrary(materials: [Self.photo], configuration: Self.configuration)
        }

        private func makeSession(_ library: FakeWriteLibrary, identity: SkyLabIdentityOperations? = nil) -> SkyLabIdentityProbeSession {
            SkyLabIdentityProbeSession(backend: library, identity: identity ?? library)
        }

        private func errorOf(_ operation: () async throws -> Void) async -> Error? {
            do {
                try await operation()
                return nil
            } catch {
                return error
            }
        }

        /// 件数の見本（書かなかった数は 0）
        private static func history(
            changes: Int,
            inserted: Int = 0,
            updated: Int = 0,
            deleted: Int = 0,
            unavailable: Int = 0,
            others: Int = 0
        ) -> SkyLabIdentityHistory {
            SkyLabIdentityHistory(
                failure: nil,
                changes: changes,
                inserted: inserted,
                updated: updated,
                deleted: deleted,
                detailsUnavailable: unavailable,
                otherAssetsChanged: others
            )
        }

        // MARK: 1. 答えの表

        private typealias VerdictRule = (SkyPhotoID?, Bool, Bool, SkyPhotoID?) -> SkyLabIdentityVerdict

        private static func realVerdict(
            _ remembered: SkyPhotoID?,
            _ sawMissing: Bool,
            _ presentNow: Bool,
            _ repicked: SkyPhotoID?
        ) -> SkyLabIdentityVerdict {
            SkyLabIdentityAnalysis.verdict(remembered: remembered, sawMissing: sawMissing, presentNow: presentNow, repicked: repicked)
        }

        /// 覚えた写真・取れないを見たか・今取れるか・選び直した写真 → 答え、の表。ずれた行の番号を返す
        private func verdictMismatches(_ rule: VerdictRule) -> [Int] {
            let remembered = Self.photo
            let other = Self.restoredAsNew
            let table: [(SkyPhotoID?, Bool, Bool, SkyPhotoID?, SkyLabIdentityVerdict)] = [
                // 0: 覚えも選び直しも無い（無いと無いを「同じ」にしない）
                (nil, false, false, nil, .notComparable),
                // 1: 覚えていなければ、選び直しても比べない
                (nil, true, true, other, .notComparable),
                // 2・3: 取れないを見ずに取れた＝消えていなかったのと見分けられない
                (remembered, false, true, nil, .missingNotSeen),
                (remembered, false, true, remembered, .missingNotSeen),
                // 4: 取れないを見た後に、覚えた識別子でまた取れた
                (remembered, true, true, nil, .same),
                // 5: 今取れるなら、別の写真を選び直しても答えは「同じ」
                (remembered, true, true, other, .same),
                // 6: 取れないが、選び直した写真の識別子が同じ
                (remembered, true, false, remembered, .same),
                // 7: 取れず、選び直した写真の識別子が違う
                (remembered, true, false, other, .different),
                // 8: 比べるときに初めて取れないを見ても、選び直しで見分けられる
                (remembered, false, false, other, .different),
                // 9: 取れず、選び直していない
                (remembered, true, false, nil, .notFound),
            ]
            return table.enumerated()
                .filter { rule($0.element.0, $0.element.1, $0.element.2, $0.element.3) != $0.element.4 }
                .map(\.offset)
        }

        func testVerdictFollowsTable() {
            XCTAssertEqual(verdictMismatches(Self.realVerdict), [])
        }

        /// 陽性対照：いつも「同じ」・取れないを見たかを見ない・無いと無いを「同じ」にする作りは、それぞれ狙った行でずれる
        func testVerdictPositiveControlDetectsAlwaysSameIgnoringMissingAndEmptyEqualsEmpty() {
            let alwaysSame: VerdictRule = { _, _, _, _ in .same }
            let ignoresMissing: VerdictRule = { remembered, _, presentNow, repicked in
                Self.realVerdict(remembered, true, presentNow, repicked)
            }
            let emptyEqualsEmpty: VerdictRule = { remembered, sawMissing, presentNow, repicked in
                if remembered == repicked { return .same }
                return Self.realVerdict(remembered, sawMissing, presentNow, repicked)
            }
            let broken = [alwaysSame, ignoresMissing, emptyEqualsEmpty].map(verdictMismatches)
            // それぞれの作りが、狙った行で落ちること（表に見分ける力があることの確かめ）
            XCTAssertEqual(broken[0], [0, 1, 2, 3, 7, 8, 9])
            XCTAssertEqual(broken[1], [2, 3])
            XCTAssertEqual(broken[2], [0, 3])
            for mismatches in broken {
                XCTExpectFailure("壊した作りでは、ずれの一覧が空にならないはず") {
                    XCTAssertEqual(mismatches, [])
                }
            }
        }

        // MARK: 2. 変更履歴の件数

        private typealias HistoryRule = (SkyLabHistoryRead, SkyPhotoID) -> SkyLabIdentityHistory

        private static func entry(_ number: Int, _ assets: SkyLabChangeSets<SkyPhotoID>?) -> SkyLabHistoryEntry {
            SkyLabHistoryEntry(token: SkyLabHistoryToken(archived: Data("t\(number)".utf8)), assets: assets, albums: SkyLabChangeSets())
        }

        /// 変更履歴 → 覚えた写真（Self.photo）の件数、の表。ずれた行の番号を返す
        private func historyMismatches(_ rule: HistoryRule) -> [Int] {
            let photo = Self.photo
            let new = Self.restoredAsNew
            let other = Self.otherPhoto
            let table: [(SkyLabHistoryRead, SkyLabIdentityHistory)] = [
                // 0: 変更なし
                (.entries([]), Self.history(changes: 0)),
                // 1: 消した → 消えた 1
                (.entries([Self.entry(1, SkyLabChangeSets(deleted: [photo]))]), Self.history(changes: 1, deleted: 1)),
                // 2: 同じ識別子で戻した → 足された 1
                (.entries([Self.entry(1, SkyLabChangeSets(inserted: [photo]))]), Self.history(changes: 1, inserted: 1)),
                // 3: 違う識別子で戻した → 覚えた写真は 0、ほかの写真が 1
                (.entries([Self.entry(1, SkyLabChangeSets(inserted: [new]))]), Self.history(changes: 1, others: 1)),
                // 4: 非表示が更新で出た（ほかの写真の更新と一緒）
                (.entries([Self.entry(1, SkyLabChangeSets(updated: [photo, other]))]), Self.history(changes: 1, updated: 1, others: 1)),
                // 5: 件数は変更の数・ほかの写真は異なる写真の数・写真の詳細が無い変更は別に数える
                (
                    .entries([
                        Self.entry(1, SkyLabChangeSets(updated: [other])),
                        Self.entry(2, SkyLabChangeSets(updated: [photo, other])),
                        Self.entry(3, nil),
                    ]),
                    Self.history(changes: 3, updated: 1, unavailable: 1, others: 1)
                ),
                // 6: 読めなかったら理由だけ（数は 0）
                (
                    .failed(.tokenExpired),
                    SkyLabIdentityHistory(
                        failure: .tokenExpired,
                        changes: 0,
                        inserted: 0,
                        updated: 0,
                        deleted: 0,
                        detailsUnavailable: 0,
                        otherAssetsChanged: 0
                    )
                ),
            ]
            return table.enumerated().filter { rule($0.element.0, photo) != $0.element.1 }.map(\.offset)
        }

        func testHistoryCountsTheRememberedPhotoByKind() {
            XCTAssertEqual(historyMismatches { SkyLabIdentityAnalysis.history($0, remembered: $1) }, [])
        }

        /// 陽性対照：覚えた写真を取り違える作り（ほかの写真を数える）では、表がずれる
        func testHistoryPositiveControlDetectsCountingTheWrongPhoto() {
            let mismatches = historyMismatches { read, _ in SkyLabIdentityAnalysis.history(read, remembered: Self.otherPhoto) }
            XCTAssertEqual(mismatches, [1, 2, 5])
            XCTExpectFailure("取り違える作りでは、ずれの一覧が空にならないはず") {
                XCTAssertEqual(mismatches, [])
            }
        }

        // MARK: 3. 許可の門

        func testIdentityGateBlocksAndNeverCallsBackendUnlessAuthorized() async {
            for state in [SkyLibraryAuthorization.notDetermined, .restricted, .denied, .limited] {
                let backend = CountingIdentityOperations()
                let gate = SkyLabGatedIdentityOperations(authorization: { state }, backend: backend)
                let error = await errorOf { _ = try await gate.isPresent(Self.photo) }
                XCTAssertEqual(error as? SkyLabWriteError, .permissionInsufficient(state), "\(state) で止まらない")
                XCTAssertEqual(backend.calls, 0, "\(state) で backend が呼ばれた")
            }
        }

        func testIdentityGatePassesWhenAuthorizedAndReadsAuthorizationOnEveryCall() async {
            let backend = CountingIdentityOperations()
            let auth = SequencedWriteAuthorization([.authorized, .denied])
            let gate = SkyLabGatedIdentityOperations(authorization: { auth.next() }, backend: backend)
            let first = await errorOf { _ = try await gate.isPresent(Self.photo) }
            let second = await errorOf { _ = try await gate.isPresent(Self.photo) }
            XCTAssertNil(first)
            XCTAssertEqual(second as? SkyLabWriteError, .permissionInsufficient(.denied))
            XCTAssertEqual(backend.calls, 1)
            XCTAssertEqual(auth.reads, 2, "許可の読み取り回数が呼び出しの回数と違う")
        }

        /// 陽性対照：門を通さない作りでは、denied でも backend が呼ばれる
        func testIdentityGatePositiveControlUngatedCallsBackendWhenDenied() async {
            let backend = CountingIdentityOperations()
            let broken = UngatedIdentityOperations(backend: backend)
            _ = await errorOf { _ = try await broken.isPresent(Self.photo) }
            let calls = backend.calls
            XCTExpectFailure("門が無い作りでは「0 回」の確かめが失敗するはず") {
                XCTAssertEqual(calls, 0)
            }
        }

        // MARK: 4. 流れ（偽物の写真ライブラリ）

        func testCompareWithoutDeletingAnswersMissingNotSeen() async throws {
            let library = makeLibrary()
            let session = makeSession(library)
            let presentAtRemember = try await session.remember(Self.photo)
            let check = try await session.check()
            let comparison = try await session.compare(repicked: nil)
            XCTAssertTrue(presentAtRemember, "覚えたばかりの写真が取れない")
            XCTAssertEqual(check, SkyLabIdentityCheck(presentNow: true, history: Self.history(changes: 0)))
            XCTAssertEqual(comparison, SkyLabIdentityComparison(presentNow: true, repicked: false, verdict: .missingNotSeen))
        }

        func testDeleteThenRestoreWithSameIdentifierAnswersSame() async throws {
            let library = makeLibrary()
            let session = makeSession(library)
            _ = try await session.remember(Self.photo)
            library.removePhotoExternally(Self.photo, reportedAs: .deleted)
            let afterDelete = try await session.check()
            library.addPhotoExternally(Self.photo, reportedAs: .inserted)
            let afterRestore = try await session.check()
            let comparison = try await session.compare(repicked: nil)
            XCTAssertEqual(afterDelete, SkyLabIdentityCheck(presentNow: false, history: Self.history(changes: 1, deleted: 1)))
            // 印が進んでいるので、2 回目には前の「消えた」が出ない
            XCTAssertEqual(afterRestore, SkyLabIdentityCheck(presentNow: true, history: Self.history(changes: 1, inserted: 1)))
            XCTAssertEqual(comparison, SkyLabIdentityComparison(presentNow: true, repicked: false, verdict: .same))
        }

        func testRestoreWithNewIdentifierAnswersNotFoundThenDifferentAfterRepick() async throws {
            let library = makeLibrary()
            let session = makeSession(library)
            _ = try await session.remember(Self.photo)
            library.removePhotoExternally(Self.photo, reportedAs: .deleted)
            _ = try await session.check()
            library.addPhotoExternally(Self.restoredAsNew, reportedAs: .inserted)
            let afterRestore = try await session.check()
            let withoutRepick = try await session.compare(repicked: nil)
            let withRepick = try await session.compare(repicked: Self.restoredAsNew)
            XCTAssertEqual(afterRestore, SkyLabIdentityCheck(presentNow: false, history: Self.history(changes: 1, others: 1)))
            XCTAssertEqual(withoutRepick, SkyLabIdentityComparison(presentNow: false, repicked: false, verdict: .notFound))
            XCTAssertEqual(withRepick, SkyLabIdentityComparison(presentNow: false, repicked: true, verdict: .different))
        }

        func testHiddenPhotoIsCountedAsReportedUpdateOrDelete() async throws {
            let cases: [(ExternalPhotoChange, SkyLabIdentityHistory)] = [
                (.updated, Self.history(changes: 1, updated: 1)),
                (.deleted, Self.history(changes: 1, deleted: 1)),
            ]
            for (change, expected) in cases {
                let library = makeLibrary()
                let session = makeSession(library)
                _ = try await session.remember(Self.photo)
                // 非表示にして OS が返さなくなった代わり（変更履歴に何で出るかは、偽物ではテストが決める）
                library.removePhotoExternally(Self.photo, reportedAs: change)
                let check = try await session.check()
                XCTAssertEqual(check, SkyLabIdentityCheck(presentNow: false, history: expected), "\(change)")
            }
        }

        func testRememberingAgainForgetsTheMissingSeenBefore() async throws {
            let library = makeLibrary()
            let session = makeSession(library)
            _ = try await session.remember(Self.photo)
            library.removePhotoExternally(Self.photo, reportedAs: .deleted)
            _ = try await session.check()
            let sawMissingBefore = await session.sawMissing
            library.addPhotoExternally(Self.photo, reportedAs: .inserted)
            _ = try await session.remember(Self.photo)
            let sawMissingAfter = await session.sawMissing
            let comparison = try await session.compare(repicked: nil)
            XCTAssertTrue(sawMissingBefore)
            XCTAssertFalse(sawMissingAfter, "覚え直しても、前に見た「取れない」が残っている")
            XCTAssertEqual(comparison.verdict, .missingNotSeen)
        }

        func testStepsBeforeRememberingAreRefusedOrNotComparable() async throws {
            let library = makeLibrary()
            let session = makeSession(library)
            let error = await errorOf { _ = try await session.check() }
            let comparison = try await session.compare(repicked: Self.photo)
            let remembering = await session.isRemembering
            XCTAssertEqual(error as? SkyLabIdentityError, .notRemembered)
            XCTAssertEqual(comparison, SkyLabIdentityComparison(presentNow: nil, repicked: true, verdict: .notComparable))
            XCTAssertFalse(remembering)
        }

        func testIdentityStepsNeverWriteToTheLibrary() async throws {
            let library = makeLibrary()
            let session = makeSession(library)
            _ = try await session.remember(Self.photo)
            library.removePhotoExternally(Self.photo, reportedAs: .deleted)
            _ = try await session.check()
            library.addPhotoExternally(Self.restoredAsNew, reportedAs: .inserted)
            _ = try await session.check()
            _ = try await session.compare(repicked: nil)
            _ = try await session.compare(repicked: Self.restoredAsNew)
            XCTAssertEqual(library.mutationCount, 0, "識別子の手が写真ライブラリに書いた")
        }

        /// 陽性対照：書き込みが写真ライブラリに届けば数える（「0 回」の確かめが効いていること）
        func testNeverWritePositiveControlCountsAWriteThatReachedTheLibrary() async throws {
            let library = makeLibrary()
            _ = try await library.createAlbum(titled: Self.configuration.probeAlbumTitle)
            let count = library.mutationCount
            XCTExpectFailure("書き込みが届いた後は「0 回」の確かめが失敗するはず") {
                XCTAssertEqual(count, 0)
            }
        }

        /// 陽性対照：識別子で探さずにいつも「取れる」と答える作りでは、違う識別子で戻った写真を「違う」と答えられない
        func testFlowPositiveControlDetectsPresenceThatIgnoresDeletion() async throws {
            let library = makeLibrary()
            let session = makeSession(library, identity: AlwaysPresentIdentity())
            _ = try await session.remember(Self.photo)
            library.removePhotoExternally(Self.photo, reportedAs: .deleted)
            _ = try await session.check()
            library.addPhotoExternally(Self.restoredAsNew, reportedAs: .inserted)
            let comparison = try await session.compare(repicked: Self.restoredAsNew)
            XCTExpectFailure("いつも取れると答える作りでは「違う」と答えられないはず") {
                XCTAssertEqual(comparison.verdict, .different)
            }
        }

        /// 陽性対照：印を進めない読み方なら、2 回目の確かめにも前の「消えた」が出る（「0」の確かめが効いていること）
        func testHistoryPositiveControlNonAdvancingTokenCountsTheOldDeletionAgain() async throws {
            let library = makeLibrary()
            let session = makeSession(library)
            let start = try await library.currentToken()
            _ = try await session.remember(Self.photo)
            library.removePhotoExternally(Self.photo, reportedAs: .deleted)
            _ = try await session.check()
            library.addPhotoExternally(Self.photo, reportedAs: .inserted)
            let second = try await session.check()
            let stale = try await SkyLabIdentityAnalysis.history(library.changes(since: start), remembered: Self.photo)
            XCTAssertEqual(second.history.deleted, 0)
            XCTExpectFailure("印を進めない読み方では、前の「消えた」がまた数えられるはず") {
                XCTAssertEqual(stale.deleted, 0)
            }
        }

        // MARK: 5. 記録に識別子が出ない

        /// 文字列にする経路（description・debugDescription・dump）を全部つなげる
        private func renderedText(_ value: Any) -> String {
            var dumped = ""
            dump(value, to: &dumped)
            return [String(describing: value), String(reflecting: value), dumped].joined(separator: "\n")
        }

        func testRecordsDoNotCarryIdentifiers() async throws {
            let library = makeLibrary()
            let session = makeSession(library)
            _ = try await session.remember(Self.photo)
            library.removePhotoExternally(Self.photo, reportedAs: .deleted)
            let first = try await session.check()
            library.addPhotoExternally(Self.restoredAsNew, reportedAs: .inserted)
            let second = try await session.check()
            let comparison = try await session.compare(repicked: Self.restoredAsNew)
            let text = renderedText([first, second]) + renderedText(comparison)
            XCTAssertEqual(comparison.verdict, .different, "記録の中身が見本どおりでない")
            for raw in [Self.photo.rawValue, Self.restoredAsNew.rawValue] {
                XCTAssertFalse(text.contains(raw), "記録に識別子が出た")
            }
        }

        /// 陽性対照：識別子をそのまま持つ記録なら、同じ確かめが見つける
        func testRecordLeakPositiveControlFindsLeakyRecord() {
            let text = renderedText(LeakyIdentityRecord(photo: Self.photo.rawValue, presentNow: false))
            XCTExpectFailure("識別子を持つ記録では「出ない」の確かめが失敗するはず") {
                XCTAssertFalse(text.contains(Self.photo.rawValue))
            }
        }

        // MARK: 6. 失敗の書き方

        func testFailureRecordUsesShortCodes() {
            XCTAssertEqual(SkyLabIdentityAnalysis.failureRecord(SkyLabIdentityError.notRemembered), "identity-not-remembered")
            XCTAssertEqual(SkyLabIdentityAnalysis.failureRecord(SkyLabWriteError.permissionInsufficient(.limited)), "permission-limited")
        }
    }

    // MARK: - 偽物と壊した作り（このファイルの中だけ）

    /// 呼ばれた回数を数える偽物の backend（値は何でもよい）
    private final class CountingWriteBackend: SkyLabWriteBackend, @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0

        var calls: Int { lock.withLock { count } }

        private func hit() {
            lock.withLock { count += 1 }
        }

        func materialIDs(inAlbumTitled _: String) async throws -> [SkyPhotoID] { hit(); return [] }
        func albumCount(titled _: String) async throws -> Int { hit(); return 0 }
        func libraryTotals() async throws -> SkyLabLibraryTotals { hit(); return SkyLabLibraryTotals(assetCount: 0, albumCount: 0) }
        func assetStates(for _: [SkyPhotoID]) async throws -> [SkyPhotoID: SkyLabAssetState] { hit(); return [:] }
        func albumMembers(_: SkyLabAlbumID) async throws -> [SkyPhotoID]? { hit(); return nil }
        func currentToken() async throws -> SkyLabHistoryToken { hit(); return SkyLabHistoryToken(archived: Data()) }
        func changes(since _: SkyLabHistoryToken) async throws -> SkyLabHistoryRead { hit(); return .entries([]) }
        func tokensEqualAsObjects(_: SkyLabHistoryToken, _: SkyLabHistoryToken) async throws -> Bool? { hit(); return nil }
        func createAlbum(titled _: String) async throws -> SkyLabAlbumID { hit(); return SkyLabAlbumID(rawValue: "x") }
        func add(_: [SkyPhotoID], to _: SkyLabAlbumID) async throws { hit() }
        func remove(_: [SkyPhotoID], from _: SkyLabAlbumID) async throws { hit() }
        func deleteAlbum(_: SkyLabAlbumID) async throws { hit() }
    }

    /// 決まった順に許可の状態を返し、読まれた回数を数える偽物（最後の状態を使い続ける）
    private final class SequencedWriteAuthorization: @unchecked Sendable {
        private let lock = NSLock()
        private let states: [SkyLibraryAuthorization]
        private var count = 0

        init(_ states: [SkyLibraryAuthorization]) { self.states = states }

        var reads: Int { lock.withLock { count } }

        func next() -> SkyLibraryAuthorization {
            lock.withLock {
                let state = states[min(count, states.count - 1)]
                count += 1
                return state
            }
        }
    }

    /// 陽性対照の壊した門（門が無い・許可を覚える・いつも止める）
    private final class BrokenWriteGate: SkyLabWriteBackend, @unchecked Sendable {
        enum Mode { case ungated, remembering, alwaysBlocking }

        private let lock = NSLock()
        private let mode: Mode
        private let authorization: @Sendable () -> SkyLibraryAuthorization
        private let backend: SkyLabWriteBackend
        private var remembered: SkyLibraryAuthorization?

        init(mode: Mode, authorization: @escaping @Sendable () -> SkyLibraryAuthorization, backend: SkyLabWriteBackend) {
            self.mode = mode
            self.authorization = authorization
            self.backend = backend
        }

        private func check() throws {
            switch mode {
            case .ungated:
                return
            case .alwaysBlocking:
                throw SkyLabWriteError.permissionInsufficient(.authorized)
            case .remembering:
                let state = lock.withLock { () -> SkyLibraryAuthorization in
                    let state = remembered ?? authorization()
                    remembered = state
                    return state
                }
                if state != .authorized { throw SkyLabWriteError.permissionInsufficient(state) }
            }
        }

        func materialIDs(inAlbumTitled title: String) async throws -> [SkyPhotoID] {
            try check(); return try await backend.materialIDs(inAlbumTitled: title)
        }

        func albumCount(titled title: String) async throws -> Int { try check(); return try await backend.albumCount(titled: title) }
        func libraryTotals() async throws -> SkyLabLibraryTotals { try check(); return try await backend.libraryTotals() }
        func assetStates(for ids: [SkyPhotoID]) async throws -> [SkyPhotoID: SkyLabAssetState] {
            try check(); return try await backend.assetStates(for: ids)
        }

        func albumMembers(_ album: SkyLabAlbumID) async throws -> [SkyPhotoID]? { try check(); return try await backend.albumMembers(album) }
        func currentToken() async throws -> SkyLabHistoryToken { try check(); return try await backend.currentToken() }
        func changes(since token: SkyLabHistoryToken) async throws -> SkyLabHistoryRead {
            try check(); return try await backend.changes(since: token)
        }

        func tokensEqualAsObjects(_ lhs: SkyLabHistoryToken, _ rhs: SkyLabHistoryToken) async throws -> Bool? {
            try check(); return try await backend.tokensEqualAsObjects(lhs, rhs)
        }

        func createAlbum(titled title: String) async throws -> SkyLabAlbumID { try check(); return try await backend.createAlbum(titled: title) }
        func add(_ ids: [SkyPhotoID], to album: SkyLabAlbumID) async throws { try check(); try await backend.add(ids, to: album) }
        func remove(_ ids: [SkyPhotoID], from album: SkyLabAlbumID) async throws { try check(); try await backend.remove(ids, from: album) }
        func deleteAlbum(_ album: SkyLabAlbumID) async throws { try check(); try await backend.deleteAlbum(album) }
    }

    /// 呼ばれるたびに 0.5 秒進む時計
    private final class FakeClock: @unchecked Sendable {
        private let lock = NSLock()
        private var seconds: TimeInterval = 1_800_000_000

        func tick() -> Date {
            lock.withLock {
                seconds += 0.5
                return Date(timeIntervalSince1970: seconds)
            }
        }
    }

    /// メモリの上の写真ライブラリ。変更のたびに履歴を 1 件足す。印は「t<履歴の件数>」
    private final class FakeWriteLibrary: SkyLabWriteBackend, @unchecked Sendable {
        enum Quirk { case none, addDoesNothing, deleteHitsForeignAlbum }

        static let materialAlbum = SkyLabAlbumID(rawValue: "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb/L0/041")
        static let foreignAlbum = SkyLabAlbumID(rawValue: "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb/L0/040")

        private struct Album {
            var title: String
            var members: [SkyPhotoID]
        }

        private let lock = NSLock()
        private var albums: [SkyLabAlbumID: Album]
        private var states: [SkyPhotoID: SkyLabAssetState]
        private var history: [SkyLabHistoryEntry] = []
        private var created: [SkyLabAlbumID] = []
        private var deleted: [SkyLabAlbumID] = []
        private var mutations = 0
        private var nextAlbumNumber = 50
        private var foreignNumber = 60
        private var storedQuirk: Quirk = .none
        private var storedFailNextAdd: SkyLabWriteError?
        /// 並びの手が読む撮影日時（テストが決める）と、差し込みの壊し方（陽性対照）
        fileprivate var creation: [SkyPhotoID: Date] = [:]
        fileprivate var storedOrderQuirk: OrderQuirk = .none

        /// 並びの手の差し込みの壊し方（陽性対照）
        enum OrderQuirk { case none, insertAppends, insertReversesRequest }

        init(materials: [SkyPhotoID], configuration: SkyLabWriteProbeConfiguration) {
            let other = SkyPhotoID(rawValue: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa/L0/002")
            albums = [
                Self.materialAlbum: Album(title: configuration.materialAlbumTitle, members: materials),
                Self.foreignAlbum: Album(title: "ほかのアルバム", members: [other]),
            ]
            var initial: [SkyPhotoID: SkyLabAssetState] = [:]
            for id in materials + [other] {
                initial[id] = SkyLabAssetState(modificationDate: Date(timeIntervalSince1970: 1000), isFavorite: false)
            }
            states = initial
        }

        // MARK: テストから見る・変える

        var quirk: Quirk {
            get { lock.withLock { storedQuirk } }
            set { lock.withLock { storedQuirk = newValue } }
        }

        var failNextAdd: SkyLabWriteError? {
            get { lock.withLock { storedFailNextAdd } }
            set { lock.withLock { storedFailNextAdd = newValue } }
        }

        var createdIDs: [SkyLabAlbumID] { lock.withLock { created } }
        var deletedIDs: [SkyLabAlbumID] { lock.withLock { deleted } }
        /// 作成・追加・外し・削除が写真ライブラリに届いた回数（届かずに止まった呼び出しは数えない）
        var mutationCount: Int { lock.withLock { mutations } }

        func albumExists(_ album: SkyLabAlbumID) -> Bool {
            lock.withLock { albums[album] != nil }
        }

        /// 開発者が写真アプリでお気に入りを切り替えた代わり（編集日時も進む見込みで進める）
        func toggleFavorite(_ id: SkyPhotoID) {
            lock.withLock {
                guard let state = states[id] else { return }
                states[id] = SkyLabAssetState(
                    modificationDate: (state.modificationDate ?? Date(timeIntervalSince1970: 0)).addingTimeInterval(60),
                    isFavorite: !state.isFavorite
                )
                history.append(SkyLabHistoryEntry(
                    token: token(history.count + 1),
                    assets: SkyLabChangeSets(updated: [id]),
                    albums: SkyLabChangeSets()
                ))
            }
        }

        /// 操作の後に、ほかの写真の変更が履歴へ来た代わり
        func appendUnrelatedChange(_ id: SkyPhotoID) {
            lock.withLock {
                history.append(SkyLabHistoryEntry(
                    token: token(history.count + 1),
                    assets: SkyLabChangeSets(updated: [id]),
                    albums: SkyLabChangeSets()
                ))
            }
        }

        /// 外から（写真アプリで）アルバムが作られた代わり
        func addForeignAlbum(titled title: String) {
            lock.withLock {
                foreignNumber += 1
                albums[SkyLabAlbumID(rawValue: "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb/L0/0\(foreignNumber)")] = Album(title: title, members: [])
            }
        }

        private func token(_ number: Int) -> SkyLabHistoryToken {
            SkyLabHistoryToken(archived: Data("t\(number)".utf8))
        }

        /// 変更を 1 件記録する（lock の中から呼ぶ）
        private func record(albums changed: SkyLabChangeSets<SkyLabAlbumID>) {
            mutations += 1
            history.append(SkyLabHistoryEntry(token: token(history.count + 1), assets: SkyLabChangeSets(), albums: changed))
        }

        // MARK: SkyLabWriteBackend

        func materialIDs(inAlbumTitled title: String) async throws -> [SkyPhotoID] {
            try lock.withLock {
                let matched = albums.values.filter { $0.title == title }
                guard !matched.isEmpty else { throw SkyLabWriteError.materialAlbumNotFound }
                guard matched.count == 1 else { throw SkyLabWriteError.materialAlbumAmbiguous(count: matched.count) }
                return matched[0].members
            }
        }

        func albumCount(titled title: String) async throws -> Int {
            lock.withLock { albums.values.filter { $0.title == title }.count }
        }

        func libraryTotals() async throws -> SkyLabLibraryTotals {
            lock.withLock { SkyLabLibraryTotals(assetCount: states.count, albumCount: albums.count) }
        }

        func assetStates(for ids: [SkyPhotoID]) async throws -> [SkyPhotoID: SkyLabAssetState] {
            lock.withLock { states.filter { ids.contains($0.key) } }
        }

        func albumMembers(_ album: SkyLabAlbumID) async throws -> [SkyPhotoID]? {
            lock.withLock { albums[album]?.members }
        }

        func currentToken() async throws -> SkyLabHistoryToken {
            lock.withLock { token(history.count) }
        }

        func changes(since token: SkyLabHistoryToken) async throws -> SkyLabHistoryRead {
            lock.withLock {
                let text = String(decoding: token.archived, as: UTF8.self)
                guard text.hasPrefix("t"), let number = Int(text.dropFirst()), number <= history.count else {
                    return .failed(.tokenUnreadable)
                }
                return .entries(Array(history[number...]))
            }
        }

        func tokensEqualAsObjects(_ lhs: SkyLabHistoryToken, _ rhs: SkyLabHistoryToken) async throws -> Bool? {
            lhs == rhs
        }

        func createAlbum(titled title: String) async throws -> SkyLabAlbumID {
            lock.withLock {
                nextAlbumNumber += 1
                let id = SkyLabAlbumID(rawValue: "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb/L0/0\(nextAlbumNumber)")
                albums[id] = Album(title: title, members: [])
                created.append(id)
                record(albums: SkyLabChangeSets(inserted: [id]))
                return id
            }
        }

        func add(_ ids: [SkyPhotoID], to album: SkyLabAlbumID) async throws {
            try lock.withLock {
                if let failure = storedFailNextAdd {
                    storedFailNextAdd = nil
                    throw failure
                }
                guard var target = albums[album] else { throw SkyLabWriteError.albumMissing }
                if storedQuirk == .addDoesNothing { return }
                // 偽物は重ねない（本物がどうかはタスク 5.2 で確かめる）
                for id in ids where !target.members.contains(id) {
                    target.members.append(id)
                }
                albums[album] = target
                record(albums: SkyLabChangeSets(updated: [album]))
            }
        }

        func remove(_ ids: [SkyPhotoID], from album: SkyLabAlbumID) async throws {
            try lock.withLock {
                guard var target = albums[album] else { throw SkyLabWriteError.albumMissing }
                target.members.removeAll { ids.contains($0) }
                albums[album] = target
                record(albums: SkyLabChangeSets(updated: [album]))
            }
        }

        func deleteAlbum(_ album: SkyLabAlbumID) async throws {
            try lock.withLock {
                guard albums[album] != nil else { throw SkyLabWriteError.albumMissing }
                let target = storedQuirk == .deleteHitsForeignAlbum ? Self.foreignAlbum : album
                albums[target] = nil
                deleted.append(target)
                record(albums: SkyLabChangeSets(deleted: [target]))
            }
        }
    }

    /// 並びの手の口を、偽物の写真ライブラリに足す（素材の撮影日時を返す・先頭に差し込む）
    extension FakeWriteLibrary: SkyLabOrderOperations {
        var orderQuirk: OrderQuirk {
            get { lock.withLock { storedOrderQuirk } }
            set { lock.withLock { storedOrderQuirk = newValue } }
        }

        /// 素材の撮影日時を決める（並びの手の番号付けに使う）
        func setCreationDates(_ dates: [SkyPhotoID: Date]) {
            lock.withLock { creation = dates }
        }

        func creationDates(for ids: [SkyPhotoID]) async throws -> [SkyPhotoID: Date] {
            lock.withLock { creation.filter { ids.contains($0.key) } }
        }

        func insertAtFront(_ ids: [SkyPhotoID], of album: SkyLabAlbumID) async throws {
            try lock.withLock {
                guard var target = albums[album] else { throw SkyLabWriteError.albumMissing }
                switch storedOrderQuirk {
                case .none:
                    // 偽物は、もうある写真も重ねて差し込む（本物がどうかは試作で見る）
                    target.members.insert(contentsOf: ids, at: 0)
                case .insertAppends:
                    target.members.append(contentsOf: ids)
                case .insertReversesRequest:
                    target.members.insert(contentsOf: ids.reversed(), at: 0)
                }
                albums[album] = target
                record(albums: SkyLabChangeSets(updated: [album]))
            }
        }
    }

    /// 並びの手の口が呼ばれた回数を数える偽物（値は何でもよい）
    private final class CountingOrderOperations: SkyLabOrderOperations, @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0

        var calls: Int { lock.withLock { count } }

        func creationDates(for _: [SkyPhotoID]) async throws -> [SkyPhotoID: Date] {
            lock.withLock { count += 1 }
            return [:]
        }

        func insertAtFront(_: [SkyPhotoID], of _: SkyLabAlbumID) async throws {
            lock.withLock { count += 1 }
        }
    }

    /// 陽性対照の壊した門（許可を読まずに通す）
    private struct UngatedOrderOperations: SkyLabOrderOperations {
        let backend: SkyLabOrderOperations

        func creationDates(for ids: [SkyPhotoID]) async throws -> [SkyPhotoID: Date] {
            try await backend.creationDates(for: ids)
        }

        func insertAtFront(_ ids: [SkyPhotoID], of album: SkyLabAlbumID) async throws {
            try await backend.insertAtFront(ids, of: album)
        }
    }

    /// 中身を伏せない素のアルバムの識別子（陽性対照）
    private struct LeakyAlbumID: Hashable {
        let rawValue: String
    }

    /// 識別子・名前・印をそのまま持つ記録（陽性対照）
    private struct LeakyRecord: Codable {
        let photo: String
        let albumTitle: String
        let album: String
        let token: Data
    }

    // MARK: 識別子の手の偽物と壊した作り

    /// 外から（写真アプリで）写真を消した・戻した・非表示にしたときに、変更履歴に何で出たか（偽物ではテストが決める）
    private enum ExternalPhotoChange {
        case inserted
        case updated
        case deleted
    }

    /// 識別子の手の口を、偽物の写真ライブラリに足す（今あるか＝偽物のライブラリにあるか）
    extension FakeWriteLibrary: SkyLabIdentityOperations {
        func isPresent(_ id: SkyPhotoID) async throws -> Bool {
            lock.withLock { states[id] != nil }
        }

        /// 写真アプリで消した（または非表示にして OS が返さなくなった）代わり。試作の書き込みには数えない
        func removePhotoExternally(_ id: SkyPhotoID, reportedAs change: ExternalPhotoChange) {
            lock.withLock {
                states[id] = nil
                appendExternalChange(id, change)
            }
        }

        /// 写真アプリで戻した代わり（id は戻った後の識別子）。試作の書き込みには数えない
        func addPhotoExternally(_ id: SkyPhotoID, reportedAs change: ExternalPhotoChange) {
            lock.withLock {
                states[id] = SkyLabAssetState(modificationDate: Date(timeIntervalSince1970: 1000), isFavorite: false)
                appendExternalChange(id, change)
            }
        }

        /// 変更履歴に 1 件足す（lock の中から呼ぶ）
        private func appendExternalChange(_ id: SkyPhotoID, _ change: ExternalPhotoChange) {
            let assets: SkyLabChangeSets<SkyPhotoID> = switch change {
            case .inserted: SkyLabChangeSets(inserted: [id])
            case .updated: SkyLabChangeSets(updated: [id])
            case .deleted: SkyLabChangeSets(deleted: [id])
            }
            history.append(SkyLabHistoryEntry(token: token(history.count + 1), assets: assets, albums: SkyLabChangeSets()))
        }
    }

    /// 識別子の手の口が呼ばれた回数を数える偽物（いつも「ある」と答える）
    private final class CountingIdentityOperations: SkyLabIdentityOperations, @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0

        var calls: Int { lock.withLock { count } }

        func isPresent(_: SkyPhotoID) async throws -> Bool {
            lock.withLock { count += 1 }
            return true
        }
    }

    /// 陽性対照の壊した門（許可を読まずに通す）
    private struct UngatedIdentityOperations: SkyLabIdentityOperations {
        let backend: SkyLabIdentityOperations

        func isPresent(_ id: SkyPhotoID) async throws -> Bool {
            try await backend.isPresent(id)
        }
    }

    /// 陽性対照の壊した口（識別子で探さず、いつも「ある」と答える）
    private struct AlwaysPresentIdentity: SkyLabIdentityOperations {
        func isPresent(_: SkyPhotoID) async throws -> Bool {
            true
        }
    }

    /// 識別子をそのまま持つ記録（陽性対照）
    private struct LeakyIdentityRecord {
        let photo: String
        let presentNow: Bool
    }
#endif
