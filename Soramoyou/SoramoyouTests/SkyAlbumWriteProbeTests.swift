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
#endif
