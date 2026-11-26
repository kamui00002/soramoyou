//
//  SkyAlbumRecordStoreTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの端末の記録のテスト（Kiro sky-photo-auto-album タスク 9.1）
//
//  - 記録は、確かめごとの一時フォルダの SQLite に置き、終わったら消す。写真ライブラリには触れない
//  - 決まりを破った点を一覧に集める確かめを作り、本物の記録と、わざと壊した作りの両方に同じものを掛ける
//  - 名前に PositiveControl が付くテストが陽性対照。XCTExpectFailure で「本物と同じ確かめが失敗すること」を確かめ、
//    さらに見つけた破れの一覧が、壊した所の分だけであることを確かめる
//  - 壊した作り（BrokenRecordStore・壊したモデル）は、本物の部品（モデル・入れ物・当て方・読み方・写し方）を組み直したもの。
//    出荷版に切り替えの旗を置かないため、壊し方はこのファイルの中だけにある
//  - 確かめの行は、どれも少なくとも 1 つの陽性対照で赤になるようにする（「途中で失敗した」は予想外のエラーの受け皿で、
//    破れを増やすことはあっても隠さない）
//

import CoreData
@testable import Soramoyou
import XCTest

final class SkyAlbumRecordStoreTests: XCTestCase {
    /// 記録を開く関数の形（本物は CoreDataSkyAlbumRecordStore.open）
    private typealias Opener = (URL) throws -> any SkyAlbumRecordStoring
    private typealias PhotoKey = SkyAlbumRecordModel.PhotoKey
    private typealias StateKey = SkyAlbumRecordModel.StateKey

    // MARK: - 確かめ 1：開き直しても残る（5.7・7.8・14.2）

    /// 見本の記録と状態を書いてから、別の記録で開き直して読み、ちがう所を集める（空なら守れている）
    private func reopenViolations(_ open: Opener) async -> [String] {
        let directory = Self.makeDirectory()
        defer { Self.remove(directory) }
        do {
            try await Self.writeAndRelease(SkyRecordBatch(upserts: Self.sampleRecords, state: Self.sampleState), with: open, in: directory)
            let reopened = try open(directory)
            let records = try await reopened.records(.all)
            let state = try await reopened.loadState()
            return Self.recordDifferences(records, expected: Self.sampleRecords)
                + Self.stateDifferences(state, expected: Self.sampleState)
        } catch {
            return ["途中で失敗した: \(error)"]
        }
    }

    // MARK: - 確かめ 2：全部か無しか（5.7）

    /// 写真の書き換え・新しい写真・取り除く写真・状態の 4 種を 1 回に入れ、最後に空の識別子で保存を失敗させる。
    /// 開き直して、失敗した 1 回の中身が 1 つも残っていないかを見る
    private func atomicViolations(_ open: Opener) async -> [String] {
        let directory = Self.makeDirectory()
        defer { Self.remove(directory) }
        do {
            var problems: [String] = []
            do {
                let store = try open(directory)
                try await store.commit(SkyRecordBatch(upserts: [Self.base1, Self.base2], state: Self.baseState))
                do {
                    try await store.commit(Self.failingBatch)
                    problems.append("空の識別子の 1 回が成功した")
                } catch {
                    // 失敗するのが正しい（中身は開き直して見る）
                }
            }
            let reopened = try open(directory)
            let records = try await reopened.records(.all)
            let state = try await reopened.loadState()
            let ids = Set(records.map(\.id))
            if !ids.isDisjoint(with: [Self.newA.id, Self.newB.id]) { problems.append("失敗した 1 回の新しい写真が残った") }
            if records.first(where: { $0.id == Self.base1.id }) != Self.base1 { problems.append("失敗した 1 回の書き換えが残った") }
            if !ids.contains(Self.base2.id) { problems.append("失敗した 1 回の取り除きが残った") }
            if state != Self.baseState { problems.append("失敗した 1 回の状態が残った") }
            return problems
        } catch {
            return ["途中で失敗した: \(error)"]
        }
    }

    // MARK: - 確かめ 3：失敗した後の保存

    /// 失敗した 1 回の後に別の 1 回を保存し、開き直して、詰まっていないかと、前の中身が混ざっていないかを見る
    private func afterFailureViolations(_ open: Opener) async -> [String] {
        let directory = Self.makeDirectory()
        defer { Self.remove(directory) }
        do {
            var problems: [String] = []
            do {
                let store = try open(directory)
                try await store.commit(SkyRecordBatch(upserts: [Self.base1, Self.base2], state: Self.baseState))
                try? await store.commit(Self.failingBatch)
                do {
                    try await store.commit(SkyRecordBatch(upserts: [Self.newC]))
                } catch {
                    problems.append("失敗の後の保存が失敗した")
                }
            }
            let reopened = try open(directory)
            let records = try await reopened.records(.all)
            let state = try await reopened.loadState()
            if !records.contains(Self.newC) { problems.append("失敗の後の保存が残っていない") }
            let carriedOver = records.contains { [Self.newA.id, Self.newB.id].contains($0.id) }
                || records.first(where: { $0.id == Self.base1.id }) != Self.base1
                || !records.contains(Self.base2)
                || state != Self.baseState
            if carriedOver { problems.append("失敗した 1 回の中身が後の保存に混ざった") }
            return problems
        } catch {
            return ["途中で失敗した: \(error)"]
        }
    }

    // MARK: - 確かめ 4：モデルの形（14.2・一意の索引）

    /// 実体と項目の一覧が決めた一覧とぴったり同じか、写真の識別子に一意の制約と索引があるかを見る
    ///
    /// 項目の一覧はこのテストに文字で書く（出荷版の名前の定数から作らない。両方を同時に足すと気づけないため）
    private static func modelViolations(_ model: NSManagedObjectModel) -> [String] {
        var problems: [String] = []
        let photoName = SkyAlbumRecordModel.photoEntityName
        let stateName = SkyAlbumRecordModel.stateEntityName
        if Set(model.entitiesByName.keys) != [photoName, stateName] { problems.append("実体の一覧がちがう") }
        let photo = model.entitiesByName[photoName]
        let state = model.entitiesByName[stateName]
        let photoProperties = Set(photo.map { Array($0.propertiesByName.keys) } ?? [])
        let expectedPhoto: Set<String> = [
            "photoID", "verdict", "isHighConfidence", "versionMethod", "versionRevision", "versionRules",
            "pendingReason", "membership", "reviewChoice", "needsRejudge", "updatedAt",
        ]
        if photoProperties != expectedPhoto { problems.append("写真の記録: 項目の一覧がちがう") }
        let stateProperties = Set(state.map { Array($0.propertiesByName.keys) } ?? [])
        let expectedState: Set<String> = [
            "isEnabled", "isAutoAddEnabled", "initialScanCompleted", "albumID", "changeToken", "pendingSelfWrites",
        ]
        if stateProperties != expectedState { problems.append("状態: 項目の一覧がちがう") }
        let constraints = (photo?.uniquenessConstraints ?? []).map { $0.compactMap { $0 as? String } }
        if constraints != [["photoID"]] { problems.append("写真の識別子に一意の制約が無い") }
        let indexed = (photo?.indexes ?? []).contains { $0.elements.map(\.propertyName) == ["photoID"] }
        if !indexed { problems.append("写真の識別子に索引が無い") }
        return problems
    }

    // MARK: - 確かめ 5：同じ識別子の 2 行を SQLite が拒む

    /// 同じ写真の行を 2 つ足して保存し、保存できてしまうかを見る（当て方を通さず、行を直に足す）
    ///
    /// 当て方は「探してから書き換える」ので、同じ識別子を 2 回 commit して 1 行になるのは、制約が無くても成り立つ。
    /// 制約そのものが効いていることは、この確かめで見る
    private func duplicateRowViolations(_ model: NSManagedObjectModel) async -> [String] {
        let directory = Self.makeDirectory()
        defer { Self.remove(directory) }
        do {
            let container = try SkyAlbumRecordContainer.make(directory: directory, model: model)
            let context = container.newBackgroundContext()
            let saved = await context.perform {
                for _ in 0 ..< 2 {
                    let row = NSEntityDescription.insertNewObject(forEntityName: SkyAlbumRecordModel.photoEntityName, into: context)
                    SkyAlbumRecordCoding.write(Self.base1, to: row)
                }
                do {
                    try context.save()
                    return true
                } catch {
                    context.rollback()
                    return false
                }
            }
            return saved ? ["同じ識別子の 2 行を保存できた"] : []
        } catch {
            return ["途中で失敗した: \(error)"]
        }
    }

    // MARK: - 確かめ 6：保存はメインスレッドで走らない（10.16）

    /// メインスレッドから commit を呼び、保存の直前の知らせがどのスレッドで来たかを見る
    @MainActor
    private func mainThreadViolations(_ open: Opener) async -> [String] {
        let directory = Self.makeDirectory()
        defer { Self.remove(directory) }
        let flags = SaveThreadFlags()
        let token = NotificationCenter.default.addObserver(
            forName: .NSManagedObjectContextWillSave, object: nil, queue: nil
        ) { _ in
            // 知らせは保存する文脈のスレッドで、その場で呼ばれる（queue: nil）
            flags.append(Thread.isMainThread)
        }
        defer { NotificationCenter.default.removeObserver(token) }
        do {
            let store = try open(directory)
            try await store.commit(SkyRecordBatch(upserts: [Self.base1], state: Self.baseState))
        } catch {
            return ["途中で失敗した: \(error)"]
        }
        let seen = flags.values
        var problems: [String] = []
        // 1 度も保存が見えなければ、スレッドを確かめられていない（空で緑にしない）
        if seen.isEmpty { problems.append("保存が見えない") }
        if seen.contains(true) { problems.append("メインスレッドで保存した") }
        return problems
    }

    // MARK: - 確かめ 7：初めの状態と、状態を渡さない保存（3.2・11.1）

    private func initialViolations(_ open: Opener) async -> [String] {
        let directory = Self.makeDirectory()
        defer { Self.remove(directory) }
        do {
            var problems: [String] = []
            let store = try open(directory)
            let initial = try await store.loadState()
            if initial != .initial { problems.append("開いたばかりの状態が初期値でない") }
            try await store.commit(SkyRecordBatch(state: Self.sampleState))
            try await store.commit(SkyRecordBatch(upserts: [Self.base1]))
            let kept = try await store.loadState()
            if kept != Self.sampleState { problems.append("状態を渡さない保存で状態が変わった") }
            return problems
        } catch {
            return ["途中で失敗した: \(error)"]
        }
    }

    // MARK: - 確かめ 8：戻せない行は飛ばさず storeUnreadable

    /// 知らない値の行と、戻せない窓のバイトを置き場に直に書き、読むと storeUnreadable になるかを見る
    private func unreadableViolations(_ open: Opener) async -> [String] {
        let photoDirectory = Self.makeDirectory()
        let stateDirectory = Self.makeDirectory()
        defer {
            Self.remove(photoDirectory)
            Self.remove(stateDirectory)
        }
        do {
            var problems: [String] = []
            try await Self.writeRawRow(in: photoDirectory, entity: SkyAlbumRecordModel.photoEntityName) { row in
                SkyAlbumRecordCoding.write(Self.base1, to: row)
                row.setValue("bogus", forKey: PhotoKey.membership)
            }
            let photoStore = try open(photoDirectory)
            if await !Self.throwsUnreadable({ _ = try await photoStore.records(.all) }) {
                problems.append("知らない値の行で storeUnreadable を投げなかった")
            }
            try await Self.writeRawRow(in: stateDirectory, entity: SkyAlbumRecordModel.stateEntityName) { row in
                try SkyAlbumRecordCoding.write(Self.sampleState, to: row)
                row.setValue(Data([0x00, 0x01, 0x02]), forKey: StateKey.pendingSelfWrites)
            }
            let stateStore = try open(stateDirectory)
            if await !Self.throwsUnreadable({ _ = try await stateStore.loadState() }) {
                problems.append("戻せない窓で storeUnreadable を投げなかった")
            }
            return problems
        } catch {
            return ["途中で失敗した: \(error)"]
        }
    }

    // MARK: - 確かめ 9：保存の失敗は saveFailed（Core Data のエラーを外へ出さない・14.3・14.6）

    private func errorViolations(_ open: Opener) async -> [String] {
        let directory = Self.makeDirectory()
        defer { Self.remove(directory) }
        do {
            let store = try open(directory)
            do {
                try await store.commit(SkyRecordBatch(upserts: [Self.emptyRecord]))
                return ["空の識別子の保存が成功した"]
            } catch {
                return (error as? SkyAlbumError) == .saveFailed ? [] : ["保存の失敗が saveFailed でない"]
            }
        } catch {
            return ["途中で失敗した: \(error)"]
        }
    }

    // MARK: - 確かめ 10：絞り込みと並び順

    private func filterViolations(_ open: Opener) async -> [String] {
        let directory = Self.makeDirectory()
        defer { Self.remove(directory) }
        let first = Self.record("filter-a", .pending(.interrupted), at: 10)
        let second = Self.record("filter-b", .pending(.interrupted), at: 10)
        let third = Self.record("filter-c", .pending(.interrupted), at: 10)
        do {
            var problems: [String] = []
            let store = try open(directory)
            try await store.commit(SkyRecordBatch(upserts: [third, first, second]))
            let picked = try await store.records(.ids([first.id, third.id]))
            if Set(picked.map(\.id)) != [first.id, third.id] { problems.append("絞り込みがちがう") }
            let none = try await store.records(.ids([]))
            if !none.isEmpty { problems.append("空の絞り込みで記録が出た") }
            let all = try await store.records(.all)
            if all.map(\.id) != [first.id, second.id, third.id] { problems.append("識別子の順でない") }
            return problems
        } catch {
            return ["途中で失敗した: \(error)"]
        }
    }

    // MARK: - 確かめ 11：書き換え・重なり・取り除く写真

    private func upsertViolations(_ open: Opener) async -> [String] {
        let directory = Self.makeDirectory()
        defer { Self.remove(directory) }
        let before = Self.record("upsert-1", .pending(.iCloudOnly), at: 10)
        let after = Self.record("upsert-1", Self.judged(.sky, .combined, revision: 2, rules: 1), .excluded, choice: .adopted, at: 20)
        let earlier = Self.record("upsert-2", .pending(.loadFailed), choice: .dropped, at: 30)
        let later = Self.record("upsert-2", .pending(.loadFailed), choice: .adopted, at: 40)
        let gone = Self.record("upsert-3", .pending(.interrupted), at: 50)
        do {
            var problems: [String] = []
            let store = try open(directory)
            try await store.commit(SkyRecordBatch(upserts: [before]))
            try await store.commit(SkyRecordBatch(upserts: [after]))
            let rewritten = try await store.records(.ids([before.id]))
            if rewritten != [after] { problems.append("書き換えが残っていない") }
            try await store.commit(SkyRecordBatch(upserts: [earlier, later]))
            let overlapped = try await store.records(.ids([earlier.id]))
            if overlapped != [later] { problems.append("重なりで後ろのものを使わなかった") }
            try await store.commit(SkyRecordBatch(upserts: [gone], removals: [gone.id]))
            let removed = try await store.records(.ids([gone.id]))
            if !removed.isEmpty { problems.append("取り除く方を使わなかった") }
            return problems
        } catch {
            return ["途中で失敗した: \(error)"]
        }
    }

    // MARK: - 本物の記録

    func testRecordsAndStateSurviveReopen() async {
        let problems = await reopenViolations(Self.openReal)
        XCTAssertEqual(problems, [])
    }

    func testCommitIsAllOrNothing() async {
        let problems = await atomicViolations(Self.openReal)
        XCTAssertEqual(problems, [])
    }

    func testCommitAfterFailureIsClean() async {
        let problems = await afterFailureViolations(Self.openReal)
        XCTAssertEqual(problems, [])
    }

    func testModelHasOnlyAllowedPropertiesAndUniqueIndex() {
        XCTAssertEqual(Self.modelViolations(SkyAlbumRecordModel.shared), [])
    }

    func testDuplicatePhotoRowsAreRejected() async {
        let problems = await duplicateRowViolations(SkyAlbumRecordModel.shared)
        XCTAssertEqual(problems, [])
    }

    @MainActor
    func testSaveRunsOffMainThread() async {
        let problems = await mainThreadViolations(Self.openReal)
        XCTAssertEqual(problems, [])
    }

    func testInitialStateAndCommitWithoutState() async {
        let problems = await initialViolations(Self.openReal)
        XCTAssertEqual(problems, [])
    }

    func testUnreadableRowsThrowStoreUnreadable() async {
        let problems = await unreadableViolations(Self.openReal)
        XCTAssertEqual(problems, [])
    }

    func testSaveFailureIsSaveFailed() async {
        let problems = await errorViolations(Self.openReal)
        XCTAssertEqual(problems, [])
    }

    func testFilterAndOrder() async {
        let problems = await filterViolations(Self.openReal)
        XCTAssertEqual(problems, [])
    }

    func testUpsertOverlapAndRemoval() async {
        let problems = await upsertViolations(Self.openReal)
        XCTAssertEqual(problems, [])
    }

    // MARK: - 陽性対照（開き直し）

    /// 陽性対照 R1：自動で加えた印を落とす写し方
    func testReopenPositiveControlR1DropsAutomaticFlag() async {
        let open = Self.brokenOpener { store in
            store.corruptBeforeSave = Self.corruptPhotoRows { row in
                if row.value(forKey: PhotoKey.membership) as? String == SkyAlbumRecordCoding.MembershipValue.autoAdded.rawValue {
                    row.setValue(SkyAlbumRecordCoding.MembershipValue.added.rawValue, forKey: PhotoKey.membership)
                }
            }
        }
        let problems = await reopenViolations(open)
        expectViolations(problems, ["rec-auto: アルバムとの関係がちがう"])
    }

    /// 陽性対照 R2：確認中の選択を残さない写し方（7.8）
    func testReopenPositiveControlR2DropsReviewChoice() async {
        let open = Self.brokenOpener { store in
            store.corruptBeforeSave = Self.corruptPhotoRows { row in
                row.setValue(SkyReviewChoice.undecided.rawValue, forKey: PhotoKey.reviewChoice)
            }
        }
        let problems = await reopenViolations(open)
        expectViolations(problems, ["rec-hold: 確認中の選択がちがう", "rec-nonsky: 確認中の選択がちがう"])
    }

    /// 陽性対照 R3：メモリにしか置かない入れ物（開き直すと何も残らない）
    func testReopenPositiveControlR3MemoryOnly() async {
        let problems = await reopenViolations(Self.brokenOpener(memoryOnly: true))
        let expected = ["記録の数がちがう"]
            + Self.sampleRecords.map { "\($0.id.rawValue): 記録が無い" }
            + ["状態: 設定がちがう", "状態: アルバムIDがちがう", "状態: 変更履歴の印がちがう", "状態: 書き込みの窓がちがう", "状態: 初回スキャン済みがちがう"]
        expectViolations(problems, expected)
    }

    /// 陽性対照 R4：書き込みの窓を残さない写し方（10.11）
    func testReopenPositiveControlR4DropsSelfWriteWindows() async {
        let open = Self.brokenOpener { store in
            store.corruptBeforeSave = Self.corruptStateRows { row in
                row.setValue(try? SkyAlbumRecordCoding.encodeWindows([]), forKey: StateKey.pendingSelfWrites)
            }
        }
        let problems = await reopenViolations(open)
        expectViolations(problems, ["状態: 書き込みの窓がちがう"])
    }

    /// 陽性対照 R5：判定の版の revision を落とす写し方（2.2）
    func testReopenPositiveControlR5DropsVisionRevision() async {
        let open = Self.brokenOpener { store in
            store.corruptBeforeSave = Self.corruptPhotoRows { row in
                row.setValue(nil, forKey: PhotoKey.versionRevision)
            }
        }
        let problems = await reopenViolations(open)
        expectViolations(problems, ["rec-sky: 判定がちがう", "rec-nonsky: 判定がちがう", "rec-auto: 判定がちがう"])
    }

    /// 陽性対照 R6：判定し直しの印を残さない写し方（10.9）
    func testReopenPositiveControlR6DropsRejudgeFlag() async {
        let open = Self.brokenOpener { store in
            store.corruptBeforeSave = Self.corruptPhotoRows { row in
                row.setValue(false, forKey: PhotoKey.needsRejudge)
            }
        }
        let problems = await reopenViolations(open)
        expectViolations(problems, ["rec-hold: 判定し直しの印がちがう"])
    }

    /// 陽性対照 R7：更新の時刻を秒に丸める写し方
    func testReopenPositiveControlR7RoundsUpdatedAt() async {
        let open = Self.brokenOpener { store in
            store.corruptBeforeSave = Self.corruptPhotoRows { row in
                if let date = row.value(forKey: PhotoKey.updatedAt) as? Date {
                    let rounded = Date(timeIntervalSinceReferenceDate: date.timeIntervalSinceReferenceDate.rounded(.down))
                    row.setValue(rounded, forKey: PhotoKey.updatedAt)
                }
            }
        }
        let problems = await reopenViolations(open)
        expectViolations(problems, ["rec-sky: 更新の時刻がちがう", "rec-auto: 更新の時刻がちがう"])
    }

    // MARK: - 陽性対照（全部か無しか）

    /// 陽性対照 A1：写真を 1 件ずつ保存する作り（タスクの陽性対照）
    func testAtomicPositiveControlA1SavesPerRecord() async {
        let problems = await atomicViolations(Self.brokenOpener { $0.saveMode = .perRecord })
        expectViolations(problems, ["失敗した 1 回の新しい写真が残った", "失敗した 1 回の書き換えが残った"])
    }

    /// 陽性対照 A2：状態だけを先に別の保存にする作り
    func testAtomicPositiveControlA2SavesStateFirst() async {
        let problems = await atomicViolations(Self.brokenOpener { $0.saveMode = .stateFirst })
        expectViolations(problems, ["失敗した 1 回の状態が残った"])
    }

    /// 陽性対照 A3：取り除く写真だけを先に別の保存にする作り
    func testAtomicPositiveControlA3SavesRemovalsFirst() async {
        let problems = await atomicViolations(Self.brokenOpener { $0.saveMode = .removalsFirst })
        expectViolations(problems, ["失敗した 1 回の取り除きが残った"])
    }

    /// 陽性対照 A4：空の識別子を検証で落とさないモデル（失敗が起きないと、全部が残る）
    func testAtomicPositiveControlA4ModelWithoutEmptyIDCheck() async {
        let problems = await atomicViolations(Self.brokenOpener(model: Self.modelWithoutEmptyIDCheck()))
        expectViolations(problems, [
            "空の識別子の 1 回が成功した",
            "失敗した 1 回の新しい写真が残った",
            "失敗した 1 回の書き換えが残った",
            "失敗した 1 回の取り除きが残った",
            "失敗した 1 回の状態が残った",
        ])
    }

    // MARK: - 陽性対照（失敗した後の保存）

    /// 陽性対照 K1：失敗しても当てかけの中身を捨てない作り（次の保存が詰まる）
    func testAfterFailurePositiveControlK1KeepsFailedChanges() async {
        let problems = await afterFailureViolations(Self.brokenOpener { $0.failureHandling = .keep })
        expectViolations(problems, ["失敗の後の保存が失敗した", "失敗の後の保存が残っていない"])
    }

    /// 陽性対照 K2：失敗した行（空の識別子）だけを捨てる作り（残りが次の保存に混ざる）
    func testAfterFailurePositiveControlK2DropsOnlyTheBadRow() async {
        let problems = await afterFailureViolations(Self.brokenOpener { $0.failureHandling = .dropEmptyIDRows })
        expectViolations(problems, ["失敗した 1 回の中身が後の保存に混ざった"])
    }

    // MARK: - 陽性対照（モデルの形）

    /// 陽性対照 M1：写真の記録に撮影日時の項目を足したモデル（14.2）
    func testModelPositiveControlM1ExtraPhotoAttribute() {
        let model = Self.brokenModel { model in
            model.entitiesByName[SkyAlbumRecordModel.photoEntityName]?.properties.append(Self.optionalAttribute("creationDate", .dateAttributeType))
        }
        expectViolations(Self.modelViolations(model), ["写真の記録: 項目の一覧がちがう"])
    }

    /// 陽性対照 M2：写真の識別子に一意の制約が無いモデル
    func testModelPositiveControlM2NoUniquenessConstraint() {
        expectViolations(Self.modelViolations(Self.modelWithoutUniqueness()), ["写真の識別子に一意の制約が無い"])
    }

    /// 陽性対照 M3：写真の識別子に索引が無いモデル
    func testModelPositiveControlM3NoIndex() {
        let model = Self.brokenModel(keepsIndexes: false) { model in
            model.entitiesByName[SkyAlbumRecordModel.photoEntityName]?.indexes = []
        }
        expectViolations(Self.modelViolations(model), ["写真の識別子に索引が無い"])
    }

    /// 陽性対照 M4：状態に位置の項目を足し、画像の実体も足したモデル（14.2）
    func testModelPositiveControlM4ExtraStateAttributeAndEntity() {
        let model = Self.brokenModel { model in
            model.entitiesByName[SkyAlbumRecordModel.stateEntityName]?.properties.append(Self.optionalAttribute("locationName", .stringAttributeType))
            let image = NSEntityDescription()
            image.name = "SkyAlbumImageEntity"
            image.properties = [Self.optionalAttribute("thumbnail", .binaryDataAttributeType)]
            model.entities.append(image)
        }
        expectViolations(Self.modelViolations(model), ["実体の一覧がちがう", "状態: 項目の一覧がちがう"])
    }

    // MARK: - 陽性対照（同じ識別子の 2 行）

    /// 陽性対照 D1：一意の制約が無いモデル（同じ写真の行が 2 つ保存できてしまう）
    func testDuplicateRowsPositiveControlD1NoUniquenessConstraint() async {
        let problems = await duplicateRowViolations(Self.modelWithoutUniqueness())
        expectViolations(problems, ["同じ識別子の 2 行を保存できた"])
    }

    // MARK: - 陽性対照（メインスレッド）

    /// 陽性対照 T1：メインスレッドの文脈で保存する作り
    @MainActor
    func testMainThreadPositiveControlT1UsesMainContext() async {
        let problems = await mainThreadViolations(Self.brokenOpener(usesMainContext: true))
        expectViolations(problems, ["メインスレッドで保存した"])
    }

    /// 陽性対照 T2：保存しない作り（保存が見えないのに緑にならないこと）
    @MainActor
    func testMainThreadPositiveControlT2NeverSaves() async {
        let problems = await mainThreadViolations(Self.brokenOpener { $0.saveMode = .never })
        expectViolations(problems, ["保存が見えない"])
    }

    // MARK: - 陽性対照（初めの状態）

    /// 陽性対照 I1：記録が無いときに ON を返す作り（3.2）
    func testInitialPositiveControlI1StartsEnabled() async {
        let open = Self.brokenOpener { store in
            store.stateWhenEmpty = SkyAlbumStoreState(
                settings: SkyAlbumSettings(isEnabled: true, isAutoAddEnabled: false),
                albumID: nil, changeToken: nil, pendingSelfWrites: [], initialScanCompleted: false
            )
        }
        let problems = await initialViolations(open)
        expectViolations(problems, ["開いたばかりの状態が初期値でない"])
    }

    /// 陽性対照 I2：状態を渡さない保存で、状態を初期値に書き戻す作り
    func testInitialPositiveControlI2OverwritesStateWhenNil() async {
        let problems = await initialViolations(Self.brokenOpener { $0.writesInitialStateWhenNil = true })
        expectViolations(problems, ["状態を渡さない保存で状態が変わった"])
    }

    // MARK: - 陽性対照（戻せない行）

    /// 陽性対照 U1：戻せない行を飛ばす作り（compactMap と try? の形）
    func testUnreadablePositiveControlU1SkipsRows() async {
        let problems = await unreadableViolations(Self.brokenOpener { $0.skipsUnreadableRows = true })
        expectViolations(problems, ["知らない値の行で storeUnreadable を投げなかった"])
    }

    /// 陽性対照 U2：戻せない窓を空の一覧にする作り
    func testUnreadablePositiveControlU2EmptiesWindows() async {
        let problems = await unreadableViolations(Self.brokenOpener { $0.emptiesUnreadableWindows = true })
        expectViolations(problems, ["戻せない窓で storeUnreadable を投げなかった"])
    }

    // MARK: - 陽性対照（保存の失敗の語）

    /// 陽性対照 E1：Core Data のエラーをそのまま投げる作り（識別子を抱えたまま外へ出る）
    func testErrorPositiveControlE1RethrowsRawError() async {
        let problems = await errorViolations(Self.brokenOpener { $0.rethrowsRawError = true })
        expectViolations(problems, ["保存の失敗が saveFailed でない"])
    }

    /// 陽性対照 E2：空の識別子を検証で落とさないモデル
    func testErrorPositiveControlE2ModelWithoutEmptyIDCheck() async {
        let problems = await errorViolations(Self.brokenOpener(model: Self.modelWithoutEmptyIDCheck()))
        expectViolations(problems, ["空の識別子の保存が成功した"])
    }

    // MARK: - 陽性対照（絞り込みと並び順）

    /// 陽性対照 S1：絞り込みを見ない作り
    func testFilterPositiveControlS1IgnoresFilter() async {
        let problems = await filterViolations(Self.brokenOpener { $0.ignoresFilter = true })
        expectViolations(problems, ["絞り込みがちがう", "空の絞り込みで記録が出た"])
    }

    /// 陽性対照 S2：逆の順に並べる作り
    func testFilterPositiveControlS2ReversesOrder() async {
        let problems = await filterViolations(Self.brokenOpener { $0.reversesOrder = true })
        expectViolations(problems, ["識別子の順でない"])
    }

    // MARK: - 陽性対照（書き換え・重なり・取り除く写真）

    /// 陽性対照 P1：もうある写真を書き換えない作り（無いときだけ足す）
    func testUpsertPositiveControlP1InsertsOnly() async {
        let open = Self.brokenOpener { store in
            store.transform = { batch, context in
                let existing = try SkyAlbumRecordQuery.photoRows(for: Set(batch.upserts.map(\.id)), in: context)
                var changed = batch
                changed.upserts = batch.upserts.filter { existing[$0.id] == nil }
                return changed
            }
        }
        let problems = await upsertViolations(open)
        expectViolations(problems, ["書き換えが残っていない"])
    }

    /// 陽性対照 P2：重なりで先のものを使う作り
    func testUpsertPositiveControlP2FirstWins() async {
        let open = Self.brokenOpener { store in
            store.transform = { batch, _ in
                var seen: Set<SkyPhotoID> = []
                var changed = batch
                changed.upserts = batch.upserts.filter { seen.insert($0.id).inserted }
                return changed
            }
        }
        let problems = await upsertViolations(open)
        expectViolations(problems, ["重なりで後ろのものを使わなかった"])
    }

    /// 陽性対照 P3：書き換えと取り除くが重なると、書き換えを使う作り
    func testUpsertPositiveControlP3UpsertBeatsRemoval() async {
        let open = Self.brokenOpener { store in
            store.transform = { batch, _ in
                var changed = batch
                changed.removals.subtract(batch.upserts.map(\.id))
                return changed
            }
        }
        let problems = await upsertViolations(open)
        expectViolations(problems, ["取り除く方を使わなかった"])
    }

    // MARK: - 道具

    /// 本物と同じ「破れなし」の確かめが失敗することと、破れの一覧が壊した所の分だけであることを確かめる
    private func expectViolations(_ problems: [String], _ expected: [String], line: UInt = #line) {
        XCTExpectFailure("壊した作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [], line: line)
        }
        XCTAssertEqual(problems, expected, line: line)
    }

    /// 本物の記録を開く
    private static func openReal(_ directory: URL) throws -> any SkyAlbumRecordStoring {
        try CoreDataSkyAlbumRecordStore.open(directory: directory)
    }

    /// 壊した作りの記録を開く関数を作る（既定のままなら本物と同じ動き）
    private static func brokenOpener(
        model: NSManagedObjectModel = SkyAlbumRecordModel.shared,
        usesMainContext: Bool = false,
        memoryOnly: Bool = false,
        configure: @escaping (BrokenRecordStore) -> Void = { _ in }
    ) -> Opener {
        { directory in
            let container = try memoryOnly
                ? SkyAlbumRecordStoreTests.memoryContainer()
                : SkyAlbumRecordContainer.make(directory: directory, model: model)
            let store = BrokenRecordStore(container: container, usesMainContext: usesMainContext)
            configure(store)
            return store
        }
    }

    /// メモリにしか置かない入れ物（陽性対照 R3）
    ///
    /// 型は SQLite のまま、置き場を /dev/null にする（メモリにしか置かれない）。メモリの置き場の型（inMemory）は、
    /// 一意の制約を扱うとヘッダーに書かれていない。扱えない置き場は、制約のあるモデルでは開くのを拒むとある（NSEntityDescription.h）
    private static func memoryContainer() throws -> NSPersistentContainer {
        let container = NSPersistentContainer(name: "SkyAlbumRecordsInMemory", managedObjectModel: SkyAlbumRecordModel.shared)
        let description = NSPersistentStoreDescription(url: URL(fileURLWithPath: "/dev/null"))
        description.type = NSPersistentStore.StoreType.sqlite.rawValue
        description.shouldAddStoreAsynchronously = false
        container.persistentStoreDescriptions = [description]
        var loadError: Error?
        container.loadPersistentStores { _, error in loadError = error }
        if let loadError { throw loadError }
        return container
    }

    /// 本物のモデルを組んでから壊す
    /// - Parameter keepsIndexes: 壊した後に索引を付け直すか（実体の形を変えると索引が落ちることがあるため。索引を壊すときだけ false）
    private static func brokenModel(keepsIndexes: Bool = true, _ change: (NSManagedObjectModel) -> Void) -> NSManagedObjectModel {
        let model = SkyAlbumRecordModel.make()
        let photo = model.entitiesByName[SkyAlbumRecordModel.photoEntityName]
        let indexes = photo?.indexes ?? []
        change(model)
        // 落ちたときだけ付け直す（落ちていないのに同じ名前の索引を付けると、Core Data が NSInvalidArgumentException で落ちる）
        if keepsIndexes, photo?.indexes.isEmpty == true { photo?.indexes = indexes }
        return model
    }

    private static func modelWithoutUniqueness() -> NSManagedObjectModel {
        brokenModel { model in
            model.entitiesByName[SkyAlbumRecordModel.photoEntityName]?.uniquenessConstraints = []
        }
    }

    private static func modelWithoutEmptyIDCheck() -> NSManagedObjectModel {
        brokenModel { model in
            model.entitiesByName[SkyAlbumRecordModel.photoEntityName]?
                .attributesByName[PhotoKey.photoID]?
                .setValidationPredicates(nil, withValidationWarnings: nil)
        }
    }

    private static func optionalAttribute(_ name: String, _ type: NSAttributeType) -> NSAttributeDescription {
        let attribute = NSAttributeDescription()
        attribute.name = name
        attribute.attributeType = type
        attribute.isOptional = true
        return attribute
    }

    /// 保存の前に、写真の記録の行を壊す
    private static func corruptPhotoRows(_ change: @escaping (NSManagedObject) -> Void) -> (NSManagedObjectContext) -> Void {
        { context in
            for row in context.insertedObjects.union(context.updatedObjects)
                where row.entity.name == SkyAlbumRecordModel.photoEntityName
            {
                change(row)
            }
        }
    }

    /// 保存の前に、状態の行を壊す
    private static func corruptStateRows(_ change: @escaping (NSManagedObject) -> Void) -> (NSManagedObjectContext) -> Void {
        { context in
            for row in context.insertedObjects.union(context.updatedObjects)
                where row.entity.name == SkyAlbumRecordModel.stateEntityName
            {
                change(row)
            }
        }
    }

    /// 開いて 1 回書き、その記録を手放す（開き直す前に、前の記録を残さない）
    private static func writeAndRelease(_ batch: SkyRecordBatch, with open: Opener, in directory: URL) async throws {
        let store = try open(directory)
        try await store.commit(batch)
    }

    /// 当て方を通さず、置き場に行を 1 つ直に書く（戻せない行を作るため）
    private static func writeRawRow(
        in directory: URL, entity: String, _ fill: @escaping @Sendable (NSManagedObject) throws -> Void
    ) async throws {
        let container = try SkyAlbumRecordContainer.make(directory: directory)
        let context = container.newBackgroundContext()
        try await context.perform {
            let row = NSEntityDescription.insertNewObject(forEntityName: entity, into: context)
            try fill(row)
            try context.save()
        }
    }

    /// 読む操作が storeUnreadable を投げるか
    private static func throwsUnreadable(_ body: () async throws -> Void) async -> Bool {
        do {
            try await body()
            return false
        } catch {
            return (error as? SkyAlbumError) == .storeUnreadable
        }
    }

    private static func makeDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("SkyAlbumRecordStoreTests-\(UUID().uuidString)", isDirectory: true)
    }

    private static func remove(_ directory: URL) {
        try? FileManager.default.removeItem(at: directory)
    }

    /// 写真ごとの記録を見本と比べ、ちがう所を、見本の順・項目の順に並べる
    private static func recordDifferences(_ records: [SkyPhotoRecord], expected: [SkyPhotoRecord]) -> [String] {
        var problems: [String] = []
        if records.count != expected.count { problems.append("記録の数がちがう") }
        let byID = Dictionary(records.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for sample in expected {
            let label = sample.id.rawValue
            guard let found = byID[sample.id] else {
                problems.append("\(label): 記録が無い")
                continue
            }
            if found.outcome != sample.outcome { problems.append("\(label): 判定がちがう") }
            if found.membership != sample.membership { problems.append("\(label): アルバムとの関係がちがう") }
            if found.reviewChoice != sample.reviewChoice { problems.append("\(label): 確認中の選択がちがう") }
            if found.needsRejudge != sample.needsRejudge { problems.append("\(label): 判定し直しの印がちがう") }
            if found.updatedAt != sample.updatedAt { problems.append("\(label): 更新の時刻がちがう") }
        }
        return problems
    }

    /// 状態を見本と比べ、ちがう所を項目の順に並べる
    private static func stateDifferences(_ state: SkyAlbumStoreState, expected: SkyAlbumStoreState) -> [String] {
        var problems: [String] = []
        if state.settings != expected.settings { problems.append("状態: 設定がちがう") }
        if state.albumID != expected.albumID { problems.append("状態: アルバムIDがちがう") }
        if state.changeToken != expected.changeToken { problems.append("状態: 変更履歴の印がちがう") }
        if state.pendingSelfWrites != expected.pendingSelfWrites { problems.append("状態: 書き込みの窓がちがう") }
        if state.initialScanCompleted != expected.initialScanCompleted { problems.append("状態: 初回スキャン済みがちがう") }
        return problems
    }

    // MARK: - 見本

    private static func record(
        _ rawID: String,
        _ outcome: SkyJudgeOutcome,
        _ membership: SkyAlbumMembership = .none,
        choice: SkyReviewChoice = .undecided,
        rejudge: Bool = false,
        at seconds: TimeInterval
    ) -> SkyPhotoRecord {
        SkyPhotoRecord(
            id: SkyPhotoID(rawValue: rawID),
            outcome: outcome,
            membership: membership,
            reviewChoice: choice,
            needsRejudge: rejudge,
            updatedAt: Date(timeIntervalSinceReferenceDate: seconds)
        )
    }

    private static func judged(
        _ verdict: SkyVerdict, high: Bool = false, _ method: SkyClassifierMethod, revision: Int?, rules: Int
    ) -> SkyJudgeOutcome {
        .judged(
            SkyClassification(verdict: verdict, isHighConfidence: high),
            SkyClassifierVersion(method: method, visionRevision: revision, rulesVersion: rules)
        )
    }

    /// 開き直しの見本。区分・方式・未処理の理由・アルバムとの関係・確認中の選択の、すべての場合を含める。
    /// 秒の端数は rec-sky と rec-auto だけに付ける（陽性対照 R7 の行を、壊した所の分だけにするため）
    private static let sampleRecords: [SkyPhotoRecord] = [
        record("rec-sky", judged(.sky, high: true, .combined, revision: 2, rules: 1), at: 1000.25),
        record("rec-hold", judged(.hold, .skyCoverage, revision: nil, rules: 3), .added(automatically: false),
               choice: .adopted, rejudge: true, at: 2000),
        record("rec-nonsky", judged(.nonSky, .visionLabels, revision: 1, rules: 1), choice: .dropped, at: 3000),
        record("rec-auto", judged(.sky, high: true, .coreML, revision: 2, rules: 2), .added(automatically: true), at: 4000.125),
        record("rec-cloud", .pending(.iCloudOnly), .excluded, at: 5000),
        record("rec-load", .pending(.loadFailed), at: 6000),
        record("rec-perm", .pending(.permissionChanged), at: 7000),
        record("rec-stop", .pending(.interrupted), at: 8000),
    ]

    /// 開き直しの見本の状態（どの項目も初期値とちがう）
    private static let sampleState = SkyAlbumStoreState(
        settings: SkyAlbumSettings(isEnabled: true, isAutoAddEnabled: true),
        albumID: SkyAlbumID(rawValue: "album-sample"),
        changeToken: SkyChangeToken(archived: Data([1, 2, 3])),
        pendingSelfWrites: [
            SkySelfWriteWindow(
                before: SkyChangeToken(archived: Data([4])), after: SkyChangeToken(archived: Data([5])),
                ids: [SkyPhotoID(rawValue: "rec-sky"), SkyPhotoID(rawValue: "rec-auto")]
            ),
            SkySelfWriteWindow(
                before: SkyChangeToken(archived: Data([6])), after: SkyChangeToken(archived: Data([7])),
                ids: [SkyPhotoID(rawValue: "rec-hold")]
            ),
        ],
        initialScanCompleted: true
    )

    /// 失敗の確かめの、前もって書いておく中身
    private static let base1 = record("base-1", judged(.sky, .combined, revision: 2, rules: 1), at: 100)
    private static let base2 = record("base-2", .pending(.iCloudOnly), at: 100)
    private static let baseState = SkyAlbumStoreState(
        settings: SkyAlbumSettings(isEnabled: true, isAutoAddEnabled: false),
        albumID: nil, changeToken: nil, pendingSelfWrites: [], initialScanCompleted: false
    )

    /// 失敗する 1 回の中身（書き換え・新しい写真 2 つ・取り除く写真・状態。最後に空の識別子）
    private static let base1Changed = record(
        "base-1", judged(.sky, .combined, revision: 2, rules: 1), .added(automatically: false), choice: .adopted, at: 200
    )
    private static let newA = record("new-a", judged(.hold, .combined, revision: 2, rules: 1), at: 200)
    private static let newB = record("new-b", .pending(.loadFailed), at: 200)
    private static let emptyRecord = record("", .pending(.interrupted), at: 200)
    private static let failingBatch = SkyRecordBatch(
        upserts: [base1Changed, newA, newB, emptyRecord], removals: [base2.id], state: sampleState
    )

    /// 失敗の後に保存する中身
    private static let newC = record("new-c", judged(.nonSky, .combined, revision: 2, rules: 1), at: 300)
}

// MARK: - 壊した作り

/// 本物の部品を組み直し、決まりを 1 つずつ外せるようにした記録（陽性対照。既定のままなら本物と同じ動き）
///
/// 設定はテストが開いた直後に入れ、その後は変えない（@unchecked Sendable はそのため）
private final class BrokenRecordStore: SkyAlbumRecordStoring, @unchecked Sendable {
    /// 保存の分け方
    enum SaveMode { case once, perRecord, stateFirst, removalsFirst, never }
    /// 保存に失敗したときの片付け方
    enum FailureHandling { case rollback, keep, dropEmptyIDRows }

    /// 入れ物（文脈が使う間、持ち続ける）
    private let container: NSPersistentContainer
    private let context: NSManagedObjectContext

    var saveMode = SaveMode.once
    var failureHandling = FailureHandling.rollback
    var rethrowsRawError = false
    /// 当てた後・保存の前に、行を壊す（写し方の陽性対照）
    var corruptBeforeSave: ((NSManagedObjectContext) -> Void)?
    /// 当てる前に、中身を変える（当て方の陽性対照）
    var transform: ((SkyRecordBatch, NSManagedObjectContext) throws -> SkyRecordBatch)?
    var stateWhenEmpty = SkyAlbumStoreState.initial
    var writesInitialStateWhenNil = false
    var skipsUnreadableRows = false
    var emptiesUnreadableWindows = false
    var ignoresFilter = false
    var reversesOrder = false

    init(container: NSPersistentContainer, usesMainContext: Bool) {
        self.container = container
        context = usesMainContext ? container.viewContext : container.newBackgroundContext()
    }

    func loadState() async throws -> SkyAlbumStoreState {
        let context = context
        return try await context.perform { [self] in
            defer { context.reset() }
            let rows = try SkyAlbumRecordQuery.stateRows(in: context)
            guard let row = rows.first else { return stateWhenEmpty }
            guard emptiesUnreadableWindows else { return try SkyAlbumRecordQuery.state(in: context) }
            // 戻せない窓を、空の一覧にして読む
            let windows = (row.value(forKey: SkyAlbumRecordModel.StateKey.pendingSelfWrites) as? Data)
                .flatMap { try? SkyAlbumRecordCoding.decodeWindows($0) } ?? []
            return SkyAlbumStoreState(
                settings: SkyAlbumSettings(
                    isEnabled: row.value(forKey: SkyAlbumRecordModel.StateKey.isEnabled) as? Bool ?? false,
                    isAutoAddEnabled: row.value(forKey: SkyAlbumRecordModel.StateKey.isAutoAddEnabled) as? Bool ?? false
                ),
                albumID: (row.value(forKey: SkyAlbumRecordModel.StateKey.albumID) as? String).map(SkyAlbumID.init(rawValue:)),
                changeToken: (row.value(forKey: SkyAlbumRecordModel.StateKey.changeToken) as? Data).map(SkyChangeToken.init(archived:)),
                pendingSelfWrites: windows,
                initialScanCompleted: row.value(forKey: SkyAlbumRecordModel.StateKey.initialScanCompleted) as? Bool ?? false
            )
        }
    }

    func records(_ filter: SkyRecordFilter) async throws -> [SkyPhotoRecord] {
        let context = context
        return try await context.perform { [self] in
            defer { context.reset() }
            guard skipsUnreadableRows || ignoresFilter || reversesOrder else {
                return try SkyAlbumRecordQuery.records(filter, in: context)
            }
            let request = NSFetchRequest<NSManagedObject>(entityName: SkyAlbumRecordModel.photoEntityName)
            if !ignoresFilter, case let .ids(ids) = filter {
                request.predicate = NSPredicate(format: "%K IN %@", SkyAlbumRecordModel.PhotoKey.photoID, ids.map(\.rawValue))
            }
            request.sortDescriptors = [NSSortDescriptor(key: SkyAlbumRecordModel.PhotoKey.photoID, ascending: !reversesOrder)]
            let rows = try context.fetch(request)
            if skipsUnreadableRows {
                return rows.compactMap { try? SkyAlbumRecordCoding.record(from: $0) }
            }
            return try rows.map(SkyAlbumRecordCoding.record(from:))
        }
    }

    func commit(_ batch: SkyRecordBatch) async throws {
        let context = context
        try await context.perform { [self] in
            do {
                var changed = try transform?(batch, context) ?? batch
                if writesInitialStateWhenNil, changed.state == nil { changed.state = .initial }
                try write(changed, in: context)
            } catch {
                cleanUp(in: context)
                throw rethrowsRawError ? error : SkyAlbumRecordCommit.featureError(for: error)
            }
            context.reset()
        }
    }

    private func write(_ batch: SkyRecordBatch, in context: NSManagedObjectContext) throws {
        switch saveMode {
        case .once:
            try SkyAlbumRecordCommit.apply(batch, in: context)
            corruptBeforeSave?(context)
            try context.save()
        case .perRecord:
            for record in batch.upserts {
                try SkyAlbumRecordCommit.apply(SkyRecordBatch(upserts: [record]), in: context)
                try context.save()
            }
            try SkyAlbumRecordCommit.apply(SkyRecordBatch(removals: batch.removals, state: batch.state), in: context)
            try context.save()
        case .stateFirst:
            try SkyAlbumRecordCommit.apply(SkyRecordBatch(state: batch.state), in: context)
            try context.save()
            try SkyAlbumRecordCommit.apply(SkyRecordBatch(upserts: batch.upserts, removals: batch.removals), in: context)
            try context.save()
        case .removalsFirst:
            try SkyAlbumRecordCommit.apply(SkyRecordBatch(removals: batch.removals), in: context)
            try context.save()
            try SkyAlbumRecordCommit.apply(SkyRecordBatch(upserts: batch.upserts, state: batch.state), in: context)
            try context.save()
        case .never:
            try SkyAlbumRecordCommit.apply(batch, in: context)
            context.rollback()
        }
    }

    private func cleanUp(in context: NSManagedObjectContext) {
        switch failureHandling {
        case .rollback:
            context.rollback()
        case .keep:
            break
        case .dropEmptyIDRows:
            for row in context.insertedObjects
                where row.entity.name == SkyAlbumRecordModel.photoEntityName
                && row.value(forKey: SkyAlbumRecordModel.PhotoKey.photoID) as? String == ""
            {
                context.delete(row)
            }
        }
    }
}

/// 保存の直前の知らせが来たスレッドを集める（知らせはどのスレッドからも来うるので、鍵で守る）
private final class SaveThreadFlags: @unchecked Sendable {
    private let lock = NSLock()
    private var flags: [Bool] = []

    func append(_ flag: Bool) {
        lock.lock()
        flags.append(flag)
        lock.unlock()
    }

    var values: [Bool] {
        lock.lock()
        defer { lock.unlock() }
        return flags
    }
}
