//
//  SkyAlbumRecordStoreTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの端末の記録のテスト（Kiro sky-photo-auto-album タスク 9.1・9.2。確かめ 20 はタスク14.2）
//
//  - 記録は、確かめごとの一時フォルダの SQLite に置き、終わったら置き場を外してからフォルダを消す
//    （開いたまま消すと、SQLite が「開いたまま消された」と記録する）。写真ライブラリと本物の置き場には触れない
//  - 決まりを破った点を一覧に集める確かめを作り、本物の記録と、わざと壊した作りの両方に同じものを掛ける
//  - 名前に PositiveControl が付くテストが陽性対照。XCTExpectFailure で「本物と同じ確かめが失敗すること」を確かめ、
//    さらに見つけた破れの一覧が、壊した所の分だけであることを確かめる
//  - 壊した作り（BrokenRecordStore・壊したモデル）は、本物の部品（モデル・置き場のファイル・エラーの種類・当て方・読み方・写し方）を
//    組み直したもの。出荷版に切り替えの旗を置かないため、壊し方はこのファイルの中だけにある
//  - 確かめの行は、どれも少なくとも 1 つの陽性対照で赤になるようにする（「途中で失敗した」は予想外のエラーの受け皿で、
//    破れを増やすことはあっても隠さない）
//

import CoreData
@testable import Soramoyou

// SQLite の結果の番号（SQLITE_FULL）を名前で使うため
import SQLite3
import XCTest

final class SkyAlbumRecordStoreTests: XCTestCase {
    /// 記録を開く関数の形（本物は CoreDataSkyAlbumRecordStore の init）
    private typealias Opener = (URL) throws -> any TestRecordStore
    /// モデルと SQLite の設定を決めて、記録を開く関数を作る形（移行と空き容量の不足の確かめで使う）
    private typealias StoreFactory = (_ model: NSManagedObjectModel, _ sqlitePragmas: [String: String]) -> Opener
    private typealias PhotoKey = SkyAlbumRecordModel.PhotoKey
    private typealias StateKey = SkyAlbumRecordModel.StateKey

    // MARK: - 確かめ 1：開き直しても残る（5.7・7.8・14.2）

    /// 見本の記録と状態を書いて置き場を外してから、別の記録で開き直して読み、ちがう所を集める（空なら守れている）
    private func reopenViolations(_ open: @escaping Opener) async -> [String] {
        await Self.withScratch { scratch in
            let open = scratch.tracking(open)
            let directory = scratch.directory()
            do {
                try await Self.writeAndClose(SkyRecordBatch(upserts: Self.sampleRecords, state: Self.sampleState), with: open, in: directory)
                let reopened = try open(directory)
                let records = try await reopened.records(.all)
                let state = try await reopened.loadState()
                return Self.recordDifferences(records, expected: Self.sampleRecords)
                    + Self.stateDifferences(state, expected: Self.sampleState)
            } catch {
                return ["途中で失敗した: \(error)"]
            }
        }
    }

    // MARK: - 確かめ 2：全部か無しか（5.7）

    /// 写真の書き換え・新しい写真・取り除く写真・状態の 4 種を 1 回に入れ、最後に空の識別子で保存を失敗させる。
    /// 開き直して、失敗した 1 回の中身が 1 つも残っていないかを見る
    private func atomicViolations(_ open: @escaping Opener) async -> [String] {
        await Self.withScratch { scratch in
            let open = scratch.tracking(open)
            let directory = scratch.directory()
            return await Self.atomicProblems(open, in: directory)
        }
    }

    private static func atomicProblems(_ open: Opener, in directory: URL) async -> [String] {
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
    private func afterFailureViolations(_ open: @escaping Opener) async -> [String] {
        await Self.withScratch { scratch in
            await Self.afterFailureProblems(scratch.tracking(open), in: scratch.directory())
        }
    }

    private static func afterFailureProblems(_ open: Opener, in directory: URL) async -> [String] {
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
            // 除外の写真が消えたと分かった時刻（9.16・R12。2026-12-25 に利用者が承認して足した。14.2 の「日時」に入る）
            "deletionNoticedAt",
            // 判定したときの写真の編集日時（10.9。2026-12-27 に利用者が承認して足した。14.2 の「写真の編集日時」・タスク21.5）
            "judgedModificationDate",
        ]
        if photoProperties != expectedPhoto { problems.append("写真の記録: 項目の一覧がちがう") }
        let stateProperties = Set(state.map { Array($0.propertiesByName.keys) } ?? [])
        let expectedState: Set<String> = [
            "isEnabled", "isAutoAddEnabled", "initialScanCompleted", "albumID", "changeToken", "pendingSelfWrites",
            "lastSeenAuthorization",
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
        await Self.withScratch { scratch in
            await Self.duplicateRowProblems(model, in: scratch.directory(), scratch: scratch)
        }
    }

    private static func duplicateRowProblems(_ model: NSManagedObjectModel, in directory: URL, scratch: Scratch) async -> [String] {
        do {
            let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
            // 後片付けで、フォルダを消す前に置き場を外す
            scratch.track(coordinator)
            try SkyAlbumRecordFiles.addStore(to: coordinator, in: directory)
            let context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
            context.persistentStoreCoordinator = coordinator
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
    private func mainThreadViolations(_ open: @escaping Opener) async -> [String] {
        // ここだけは withScratch を通さない（commit をメインスレッドから呼ぶことを、閉じた処理の隔離に任せないため）
        let scratch = Scratch()
        let open = scratch.tracking(open)
        let directory = scratch.directory()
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
            await scratch.finish()
            return ["途中で失敗した: \(error)"]
        }
        await scratch.finish()
        let seen = flags.values
        var problems: [String] = []
        // 1 度も保存が見えなければ、スレッドを確かめられていない（空で緑にしない）
        if seen.isEmpty { problems.append("保存が見えない") }
        if seen.contains(true) { problems.append("メインスレッドで保存した") }
        return problems
    }

    // MARK: - 確かめ 7：初めの状態と、状態を渡さない保存（3.2・11.1）

    private func initialViolations(_ open: @escaping Opener) async -> [String] {
        await Self.withScratch { scratch in
            await Self.initialProblems(scratch.tracking(open), in: scratch.directory())
        }
    }

    private static func initialProblems(_ open: Opener, in directory: URL) async -> [String] {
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
    /// （知らない値の行は、件数を読むときも見る・タスク14.1）
    private func unreadableViolations(_ open: @escaping Opener) async -> [String] {
        await Self.withScratch { scratch in
            await Self.unreadableProblems(scratch.tracking(open), photoDirectory: scratch.directory(), stateDirectory: scratch.directory())
        }
    }

    private static func unreadableProblems(_ open: Opener, photoDirectory: URL, stateDirectory: URL) async -> [String] {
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
            if await !Self.throwsUnreadable({ _ = try await photoStore.counts(omitting: []) }) {
                problems.append("知らない値の行で件数が storeUnreadable を投げなかった")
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

    private func errorViolations(_ open: @escaping Opener) async -> [String] {
        await Self.withScratch { scratch in
            await Self.errorProblems(scratch.tracking(open), in: scratch.directory())
        }
    }

    private static func errorProblems(_ open: Opener, in directory: URL) async -> [String] {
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

    private func filterViolations(_ open: @escaping Opener) async -> [String] {
        await Self.withScratch { scratch in
            await Self.filterProblems(scratch.tracking(open), in: scratch.directory())
        }
    }

    private static func filterProblems(_ open: Opener, in directory: URL) async -> [String] {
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

    private func upsertViolations(_ open: @escaping Opener) async -> [String] {
        await Self.withScratch { scratch in
            await Self.upsertProblems(scratch.tracking(open), in: scratch.directory())
        }
    }

    private static func upsertProblems(_ open: Opener, in directory: URL) async -> [String] {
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

    // MARK: - 確かめ 12：読めない置き場を上書きしない（P9・タスク 9.2）

    /// 読めない置き場（中身が壊れたファイル・0 バイトのファイル・付属のファイルだけ）で、読むのも保存するのも storeUnreadable になり、
    /// フォルダのファイルの名前と中身が 1 バイトも変わらないか（記録を手放した後も）を見る
    private func corruptFileViolations(_ open: @escaping Opener) async -> [String] {
        await Self.withScratch { scratch in
            let open = scratch.tracking(open)
            var problems: [String] = []
            for (label, prepare) in Self.brokenFolderShapes {
                let directory = scratch.directory()
                do {
                    try prepare(directory)
                    let before = Self.folderContents(directory)
                    // 用意したファイルが無ければ、変わらないことを確かめられない（空で緑にしない）
                    if before.isEmpty { problems.append("\(label): 用意したファイルが無い") }
                    let store = try open(directory)
                    if await !Self.throwsUnreadable({ _ = try await store.loadState() }) {
                        problems.append("\(label): 状態を読むのが storeUnreadable でない")
                    }
                    if await !Self.throwsUnreadable({ _ = try await store.records(.all) }) {
                        problems.append("\(label): 記録を読むのが storeUnreadable でない")
                    }
                    if await !Self.throwsUnreadable({ try await store.commit(SkyRecordBatch(upserts: [Self.base1], state: Self.baseState)) }) {
                        problems.append("\(label): 保存が storeUnreadable でない")
                    }
                    if Self.folderContents(directory) != before { problems.append("\(label): ファイルが変わった") }
                    await store.close()
                    if Self.folderContents(directory) != before { problems.append("\(label): 手放した後にファイルが変わった") }
                } catch {
                    problems.append("\(label): 途中で失敗した: \(error)")
                }
            }
            return problems
        }
    }

    // MARK: - 確かめ 13：モデルを変えた日（自動で移せる変更と、移せない変更）

    /// 記録を書いた後に、属性を足したモデルで開くと記録が残り（自動で移せる）、型を変えたモデルで開くと
    /// storeUnreadable で、主のファイルが変わらないかを見る
    private func modelChangeViolations(_ factory: @escaping StoreFactory) async -> [String] {
        await Self.withScratch { scratch in
            var problems: [String] = []
            let writer = scratch.tracking(factory(SkyAlbumRecordModel.shared, [:]))
            do {
                let added = scratch.directory()
                try await Self.writeAndClose(SkyRecordBatch(upserts: Self.sampleRecords, state: Self.sampleState), with: writer, in: added)
                let migrated = try scratch.tracking(factory(Self.modelWithExtraAttribute(), [:]))(added)
                do {
                    let records = try await migrated.records(.all)
                    let state = try await migrated.loadState()
                    // 記録は識別子の順で返るので、並びに頼らず写真ごとに比べる（確かめ 1 と同じ比べ方）
                    let differences = Self.recordDifferences(records, expected: Self.sampleRecords)
                        + Self.stateDifferences(state, expected: Self.sampleState)
                    if !differences.isEmpty { problems.append("属性を足したモデルで記録が残らない") }
                } catch {
                    problems.append("属性を足したモデルで開けない")
                }

                let changed = scratch.directory()
                try await Self.writeAndClose(SkyRecordBatch(upserts: Self.sampleRecords, state: Self.sampleState), with: writer, in: changed)
                let mainFile = SkyAlbumRecordFiles.storeURL(in: changed)
                let before = try Data(contentsOf: mainFile)
                let refused = try scratch.tracking(factory(Self.modelWithChangedType(), [:]))(changed)
                if await !Self.throwsUnreadable({ _ = try await refused.loadState() }) {
                    problems.append("型を変えたモデルで storeUnreadable でない")
                }
                // 写真の行は書かない（陽性対照 V2 で作り直された置き場に、型を変えた属性へ文字の区分を入れると、
                // Core Data が例外を出してテストのプロセスごと落としうるため。状態の行は型を変えていない）
                if await !Self.throwsUnreadable({ try await refused.commit(SkyRecordBatch(state: Self.baseState)) }) {
                    problems.append("型を変えたモデルで保存が storeUnreadable でない")
                }
                await refused.close()
                // 付属の -shm は開くたびに作り直される索引なので、主のファイルだけを比べる
                if (try? Data(contentsOf: mainFile)) != before { problems.append("型を変えたモデルで主のファイルが変わった") }
                return problems
            } catch {
                return problems + ["途中で失敗した: \(error)"]
            }
        }
    }

    // MARK: - 確かめ 14：バックアップから外す印を、保存のたびに付け直す（10.13）

    /// 保存の後にフォルダと中のファイルへ印があるかを見て、印を外してからもう一度保存し、付け直されたかを見る
    private func backupViolations(_ open: @escaping Opener) async -> [String] {
        await Self.withScratch { scratch in
            let open = scratch.tracking(open)
            let directory = scratch.directory()
            do {
                var problems: [String] = []
                let store = try open(directory)
                try await store.commit(SkyRecordBatch(upserts: [Self.base1], state: Self.baseState))
                problems += Self.backupProblems(directory, "保存の後")
                Self.setBackupExclusion(directory, false)
                // 外せていなければ、付け直しを確かめられない（空で緑にしない）
                if Self.hasAnyBackupExclusion(directory) { problems.append("印を外せない") }
                try await store.commit(SkyRecordBatch(upserts: [Self.base2]))
                problems += Self.backupProblems(directory, "付け直し")
                return problems
            } catch {
                return ["途中で失敗した: \(error)"]
            }
        }
    }

    // MARK: - 確かめ 15：消去（3.9）

    /// 読める記録は、消すとフォルダが無くなり、同じ係で続けて使えるか。読めない記録も消せて、初期値から使えるかを見る
    private func eraseViolations(_ open: @escaping Opener) async -> [String] {
        await Self.withScratch { scratch in
            let open = scratch.tracking(open)
            var problems: [String] = []
            let readable = scratch.directory()
            do {
                let store = try open(readable)
                try await store.commit(SkyRecordBatch(upserts: Self.sampleRecords, state: Self.sampleState))
                try await store.eraseAll()
                if FileManager.default.fileExists(atPath: readable.path) { problems.append("消去の後にフォルダが残った") }
                let state = try await store.loadState()
                let records = try await store.records(.all)
                if state != .initial || !records.isEmpty { problems.append("消去の後に記録が残った") }
                try await store.commit(SkyRecordBatch(upserts: [Self.newC]))
                if try await store.records(.all) != [Self.newC] { problems.append("消去の後に同じ係で保存できない") }
            } catch {
                problems.append("読める記録の消去で途中で失敗した: \(error)")
            }
            let unreadable = scratch.directory()
            do {
                try Self.writeGarbage(unreadable)
                let store = try open(unreadable)
                do {
                    try await store.eraseAll()
                } catch {
                    problems.append("読めない記録を消せない")
                }
                if FileManager.default.fileExists(atPath: SkyAlbumRecordFiles.storeURL(in: unreadable).path) {
                    problems.append("読めない記録のファイルが残った")
                }
                do {
                    let state = try await store.loadState()
                    if state != .initial { problems.append("読めない記録の消去の後に初期値でない") }
                } catch {
                    problems.append("読めない記録の消去の後に開けない")
                }
            } catch {
                problems.append("読めない記録の消去で途中で失敗した: \(error)")
            }
            return problems
        }
    }

    // MARK: - 確かめ 16：容量の目安（12.9）

    /// 置き場が無いときは 0 で、数えても置き場を開かないか。保存の後は、フォルダの中のファイルの大きさの合計
    /// （このテストが別の口で数えたもの）と同じか。読めない記録も開かずに数えられるかを見る
    private func storageViolations(_ open: @escaping Opener) async -> [String] {
        await Self.withScratch { scratch in
            let open = scratch.tracking(open)
            var problems: [String] = []
            let fresh = scratch.directory()
            do {
                let store = try open(fresh)
                if await store.storageBytes() != 0 { problems.append("置き場が無いのに 0 でない") }
                if FileManager.default.fileExists(atPath: fresh.path) { problems.append("数えるのに置き場を開いた") }
                try await store.commit(SkyRecordBatch(upserts: Self.sampleRecords, state: Self.sampleState))
                // 付属のファイルが空なら、主のファイルだけを数える作りと見分けられない（空で緑にしない）
                if Self.fileSize(fresh.appendingPathComponent(SkyAlbumRecordFiles.storeFileName + "-wal")) == 0 {
                    problems.append("付属のファイルが空")
                }
                let counted = await store.storageBytes()
                if counted != Self.independentTotal(fresh) { problems.append("合計とちがう") }
            } catch {
                problems.append("途中で失敗した: \(error)")
            }
            let broken = scratch.directory()
            do {
                try Self.writeGarbage(broken)
                let store = try open(broken)
                if await store.storageBytes() != Int64(Self.garbage.count) { problems.append("読めない記録を数えられない") }
            } catch {
                problems.append("途中で失敗した: \(error)")
            }
            return problems
        }
    }

    // MARK: - 確かめ 17：空き容量の不足（12.7・5.7）

    /// SQLite のページの数の上限を小さくして、本物の「いっぱい」で保存を失敗させる。storageFull になり、
    /// 失敗した 1 回の中身が 1 つも残らず、その後の保存が詰まらないかを見る
    private func fullViolations(_ factory: @escaping StoreFactory) async -> [String] {
        await Self.withScratch { scratch in
            let open = scratch.tracking(factory(SkyAlbumRecordModel.shared, ["max_page_count": "\(Self.fullPageLimit)"]))
            let directory = scratch.directory()
            do {
                var problems: [String] = []
                let store = try open(directory)
                try await store.commit(SkyRecordBatch(upserts: [Self.base1, Self.base2], state: Self.baseState))
                do {
                    try await store.commit(SkyRecordBatch(upserts: Self.manyRecords, state: Self.sampleState))
                    problems.append("いっぱいの 1 回が成功した")
                } catch {
                    if (error as? SkyAlbumError) != .storageFull { problems.append("いっぱいで storageFull でない") }
                }
                let records = try await store.records(.all)
                let state = try await store.loadState()
                if records != [Self.base1, Self.base2] || state != Self.baseState { problems.append("いっぱいの 1 回の中身が残った") }
                // 取り除くだけの保存はページを増やさないので、いっぱいの近くでも通るはず（詰まっていないかを見る）
                do {
                    try await store.commit(SkyRecordBatch(removals: [Self.base2.id]))
                } catch {
                    problems.append("いっぱいの後の保存が失敗した")
                }
                return problems
            } catch {
                return ["途中で失敗した: \(error)"]
            }
        }
    }

    // MARK: - 確かめ 18：空き容量の不足の見分け方（エラーの表）

    /// 作ったエラーの表で、空き容量の不足の印を奥までたどって見つけるか、ほかのエラーを空き不足と見ないか、
    /// 開くとき・保存のときの種類が決めたとおりかを見る
    private static func errorTableViolations(
        isOutOfSpace: (Error) -> Bool, openError: (Error) -> SkyAlbumError, saveError: (Error) -> SkyAlbumError
    ) -> [String] {
        let full: [(String, NSError)] = [
            ("SQLite の領域の 13", NSError(domain: NSSQLiteErrorDomain, code: Int(SQLITE_FULL))),
            ("userInfo の SQLite の 13", NSError(domain: NSCocoaErrorDomain, code: 134_030, userInfo: [NSSQLiteErrorDomain: Int(SQLITE_FULL)])),
            ("奥の ENOSPC", NSError(domain: NSCocoaErrorDomain, code: 134_030, userInfo: [
                NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC)),
            ])),
            ("詳しいエラーの中の 640", NSError(domain: NSCocoaErrorDomain, code: 1560, userInfo: [
                NSDetailedErrorsKey: [NSError(domain: NSCocoaErrorDomain, code: CocoaError.Code.fileWriteOutOfSpace.rawValue)],
            ])),
            ("複数の奥の ENOSPC", NSError(domain: NSCocoaErrorDomain, code: 134_030, userInfo: [
                NSMultipleUnderlyingErrorsKey: [
                    NSError(domain: NSCocoaErrorDomain, code: 4),
                    NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC)),
                ],
            ])),
        ]
        let notFull: [(String, NSError)] = [
            ("壊れたファイル（26）", NSError(domain: NSCocoaErrorDomain, code: 259, userInfo: [NSSQLiteErrorDomain: 26])),
            ("開いたまま消された（6922）", NSError(domain: NSSQLiteErrorDomain, code: 6922)),
            ("検証の失敗", NSError(domain: NSCocoaErrorDomain, code: 1570)),
            ("モデルが合わない（134100）", NSError(domain: NSCocoaErrorDomain, code: 134_100)),
        ]
        var problems: [String] = []
        for (label, error) in full where !isOutOfSpace(error) {
            problems.append("\(label): 空き不足と見なかった")
        }
        for (label, error) in notFull where isOutOfSpace(error) {
            problems.append("\(label): 空き不足と見た")
        }
        if openError(full[2].1) != .storageFull { problems.append("開くときの空き不足が storageFull でない") }
        if openError(notFull[0].1) != .storeUnreadable { problems.append("開くときの壊れたファイルが storeUnreadable でない") }
        if saveError(full[0].1) != .storageFull { problems.append("保存の空き不足が storageFull でない") }
        if saveError(notFull[2].1) != .saveFailed { problems.append("保存の検証の失敗が saveFailed でない") }
        if saveError(SkyAlbumError.storeUnreadable) != .storeUnreadable { problems.append("本機能のエラーを変えた") }
        return problems
    }

    // MARK: - 確かめ 20：最後に読んだ許可の状態（タスク14.2）

    /// 許可の 5 つの状態と「まだ読んでいない」（nil）を 1 つずつ書いて置き場を外し、開き直して読み、書いた状態と同じかを見る。
    /// 知らない文字列を置き場に直に書くと、読むのが storeUnreadable になるか（nil にしない）を見る
    private func lastSeenViolations(_ open: @escaping Opener) async -> [String] {
        await Self.withScratch { scratch in
            let open = scratch.tracking(open)
            var problems: [String] = []
            let values: [SkyLibraryAuthorization?] = [.notDetermined, .restricted, .denied, .limited, .authorized, nil]
            for value in values {
                let label = value?.rawValue ?? "nil"
                let directory = scratch.directory()
                var written = Self.baseState
                written.lastSeenAuthorization = value
                do {
                    try await Self.writeAndClose(SkyRecordBatch(state: written), with: open, in: directory)
                    let read = try await open(directory).loadState()
                    if read != written { problems.append("\(label): 開き直すと違う") }
                } catch {
                    problems.append("\(label): 途中で失敗した: \(error)")
                }
            }
            let unknown = scratch.directory()
            do {
                try await Self.writeRawRow(in: unknown, entity: SkyAlbumRecordModel.stateEntityName) { row in
                    try SkyAlbumRecordCoding.write(Self.baseState, to: row)
                    row.setValue("bogus", forKey: StateKey.lastSeenAuthorization)
                }
                let store = try open(unknown)
                if await !Self.throwsUnreadable({ _ = try await store.loadState() }) {
                    problems.append("知らない許可の状態で storeUnreadable を投げなかった")
                }
            } catch {
                problems.append("知らない許可の状態の用意で途中で失敗した: \(error)")
            }
            return problems
        }
    }

    // MARK: - 確かめ 21：消えたと分かった時刻が無い頃の置き場（9.16・R12・タスク18.2）

    /// 時刻の属性が無い前のモデルで記録と状態を書き、今のモデルで開く。記録が時刻なしで全部読めて、
    /// その後に時刻を書いて開き直しても残るかを見る
    private func previousModelViolations(_ open: @escaping Opener) async -> [String] {
        await Self.withScratch { scratch in
            await Self.previousModelProblems(scratch.tracking(open), in: scratch.directory())
        }
    }

    private static func previousModelProblems(_ open: Opener, in directory: URL) async -> [String] {
        do {
            var problems: [String] = []
            try await writePreviousModelStore(in: directory)
            let store = try open(directory)
            do {
                let records = try await store.records(.all)
                let state = try await store.loadState()
                // 前のモデルには時刻が無いので、見本から時刻を外したものと比べる
                let expected = sampleRecords.map { sample in
                    var old = sample
                    old.deletionNoticedAt = nil
                    // 編集日時も、前のモデルには無い（タスク21.5）
                    old.judgedModificationDate = nil
                    return old
                }
                let differences = recordDifferences(records, expected: expected) + stateDifferences(state, expected: sampleState)
                if !differences.isEmpty { problems.append("前のモデルの記録が残らない") }
            } catch {
                await store.close()
                return ["前のモデルの置き場を開けない"]
            }
            try await store.commit(SkyRecordBatch(upserts: sampleRecords))
            await store.close()
            let reopened = try await open(directory).records(.all)
            if !recordDifferences(reopened, expected: sampleRecords).isEmpty { problems.append("移した後に書いた時刻が残らない") }
            return problems
        } catch {
            return ["途中で失敗した: \(error)"]
        }
    }

    // MARK: - 確かめ 19：本物の置き場の形（10.13）

    /// 置き場が Library/Application Support/SkyAlbum/ のフォルダか（作らずに、道の形だけを見る）
    private static func directoryViolations(_ url: URL) -> [String] {
        var problems: [String] = []
        if Array(url.standardizedFileURL.pathComponents.suffix(3)) != ["Library", "Application Support", "SkyAlbum"] {
            problems.append("Application Support の SkyAlbum でない")
        }
        if !url.hasDirectoryPath { problems.append("フォルダの形でない") }
        return problems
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

    func testUnreadableStoreIsNeverOverwritten() async {
        let problems = await corruptFileViolations(Self.openReal)
        XCTAssertEqual(problems, [])
    }

    func testModelChangeMigratesOrRefusesWithoutWriting() async {
        let problems = await modelChangeViolations(Self.realFactory)
        XCTAssertEqual(problems, [])
    }

    func testBackupExclusionIsReappliedOnEverySave() async {
        let problems = await backupViolations(Self.openReal)
        XCTAssertEqual(problems, [])
    }

    func testEraseAllRemovesTheFolderEvenWhenUnreadable() async {
        let problems = await eraseViolations(Self.openReal)
        XCTAssertEqual(problems, [])
    }

    func testStorageBytesSumsFilesWithoutOpening() async {
        let problems = await storageViolations(Self.openReal)
        XCTAssertEqual(problems, [])
    }

    func testStorageFullIsReportedAndNothingIsWritten() async {
        let problems = await fullViolations(Self.realFactory)
        XCTAssertEqual(problems, [])
    }

    func testOutOfSpaceErrorMapping() {
        let problems = Self.errorTableViolations(
            isOutOfSpace: SkyAlbumRecordErrors.isOutOfSpace,
            openError: SkyAlbumRecordErrors.openError(for:),
            saveError: SkyAlbumRecordErrors.saveError(for:)
        )
        XCTAssertEqual(problems, [])
    }

    func testDefaultDirectoryIsApplicationSupportSkyAlbum() {
        XCTAssertEqual(Self.directoryViolations(SkyAlbumRecordFiles.defaultDirectory), [])
    }

    func testLastSeenAuthorizationSurvivesReopenAndUnknownIsUnreadable() async {
        let problems = await lastSeenViolations(Self.openReal)
        XCTAssertEqual(problems, [])
    }

    // MARK: - 陽性対照（開き直し）

    func testPreviousModelStoreOpensWithoutDeletionTime() async {
        let problems = await previousModelViolations(Self.openReal)
        XCTAssertEqual(problems, [])
    }

    // MARK: - 陽性対照（消えたと分かった時刻が無い頃の置き場）

    /// 陽性対照 G1：自動で移さない作り（前のモデルの置き場を開けない）
    func testPreviousModelPositiveControlG1NoMigration() async {
        let open = Self.brokenFactory(migrates: false)(SkyAlbumRecordModel.shared, [:])
        let problems = await previousModelViolations(open)
        expectViolations(problems, ["前のモデルの置き場を開けない"])
    }

    /// 陽性対照 G2：自動で移さず、開けなければ消して作り直す作り（更新した日に前の記録が消える）
    func testPreviousModelPositiveControlG2RecreatesWithoutMigration() async {
        let open = Self.brokenFactory(migrates: false) { $0.openFailure = .recreate }(SkyAlbumRecordModel.shared, [:])
        let problems = await previousModelViolations(open)
        expectViolations(problems, ["前のモデルの記録が残らない"])
    }

    /// 陽性対照 G3：時刻を書かない写し方（移した後に書いた時刻が残らない）
    func testPreviousModelPositiveControlG3DropsDeletionTimeOnWrite() async {
        let open = Self.brokenOpener { $0.corruptBeforeSave = Self.dropsDeletionTime }
        let problems = await previousModelViolations(open)
        expectViolations(problems, ["移した後に書いた時刻が残らない"])
    }

    // MARK: - 陽性対照（開き直し）

    /// 陽性対照 R8：消えたと分かった時刻を書かない写し方（9.16）
    func testReopenPositiveControlR8DropsDeletionTimeOnWrite() async {
        let problems = await reopenViolations(Self.brokenOpener { $0.corruptBeforeSave = Self.dropsDeletionTime })
        expectViolations(problems, ["rec-cloud: 消えたと分かった時刻がちがう"])
    }

    /// 陽性対照 R9：消えたと分かった時刻を読まない写し方（9.16）
    func testReopenPositiveControlR9IgnoresDeletionTimeOnRead() async {
        let problems = await reopenViolations(Self.brokenOpener { $0.ignoresDeletionTime = true })
        expectViolations(problems, ["rec-cloud: 消えたと分かった時刻がちがう"])
    }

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
            + ["状態: 設定がちがう", "状態: アルバムIDがちがう", "状態: 変更履歴の印がちがう", "状態: 書き込みの窓がちがう", "状態: 初回スキャン済みがちがう",
               "状態: 最後に読んだ許可がちがう"]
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
        expectViolations(problems, ["知らない値の行で storeUnreadable を投げなかった", "知らない値の行で件数が storeUnreadable を投げなかった"])
    }

    /// 陽性対照 U2：戻せない窓を空の一覧にする作り
    func testUnreadablePositiveControlU2EmptiesWindows() async {
        let problems = await unreadableViolations(Self.brokenOpener { $0.emptiesUnreadableWindows = true })
        expectViolations(problems, ["戻せない窓で storeUnreadable を投げなかった"])
    }

    // MARK: - 陽性対照（保存の失敗の語）

    /// 陽性対照 E1：Core Data のエラーをそのまま投げる作り（識別子を抱えたまま外へ出る）
    func testErrorPositiveControlE1RethrowsRawError() async {
        let problems = await errorViolations(Self.brokenOpener { $0.errorMapping = .raw })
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

    // MARK: - 陽性対照（読めない置き場）

    /// 陽性対照 C1：開けなければ消して作り直す作り（既存のレシピの記録の形＝空として扱う）
    func testCorruptPositiveControlC1RecreatesOnOpenFailure() async {
        let problems = await corruptFileViolations(Self.brokenOpener { $0.openFailure = .recreate })
        let lines = ["状態を読むのが storeUnreadable でない", "記録を読むのが storeUnreadable でない", "保存が storeUnreadable でない",
                     "ファイルが変わった", "手放した後にファイルが変わった"]
        let expected = Self.brokenFolderShapes.flatMap { shape in lines.map { "\(shape.0): \($0)" } }
        expectViolations(problems, expected)
    }

    /// 陽性対照 C2：開く前の形の確かめをしない作り（0 バイトのファイルと付属のファイルだけを、SQLite が空の記録にする）
    func testCorruptPositiveControlC2SkipsShapeCheck() async {
        let problems = await corruptFileViolations(Self.brokenOpener { $0.checksBeforeOpening = false })
        let lines = ["状態を読むのが storeUnreadable でない", "記録を読むのが storeUnreadable でない", "保存が storeUnreadable でない",
                     "ファイルが変わった", "手放した後にファイルが変わった"]
        let expected = ["0 バイトのファイル", "付属のファイルだけ"].flatMap { shape in lines.map { "\(shape): \($0)" } }
        expectViolations(problems, expected)
    }

    // MARK: - 陽性対照（モデルを変えた日）

    /// 陽性対照 V1：自動で移さない作り（属性を足しただけでも開けない）
    func testModelChangePositiveControlV1NoMigration() async {
        let problems = await modelChangeViolations(Self.brokenFactory(migrates: false))
        expectViolations(problems, ["属性を足したモデルで開けない"])
    }

    /// 陽性対照 V2：開けなければ消して作り直す作り（型を変えた日に記録が消える）
    func testModelChangePositiveControlV2RecreatesOnOpenFailure() async {
        let problems = await modelChangeViolations(Self.brokenFactory { $0.openFailure = .recreate })
        expectViolations(problems, [
            "型を変えたモデルで storeUnreadable でない", "型を変えたモデルで保存が storeUnreadable でない", "型を変えたモデルで主のファイルが変わった",
        ])
    }

    /// 陽性対照 V3：自動で移さず、開けなければ消して作り直す作り（属性を足しただけの日にも記録が消える）
    func testModelChangePositiveControlV3RecreatesWithoutMigration() async {
        let problems = await modelChangeViolations(Self.brokenFactory(migrates: false) { $0.openFailure = .recreate })
        expectViolations(problems, [
            "属性を足したモデルで記録が残らない",
            "型を変えたモデルで storeUnreadable でない", "型を変えたモデルで保存が storeUnreadable でない", "型を変えたモデルで主のファイルが変わった",
        ])
    }

    // MARK: - 陽性対照（バックアップから外す印）

    /// 陽性対照 B1：印を付けない作り
    func testBackupPositiveControlB1NeverMarks() async {
        let problems = await backupViolations(Self.brokenOpener { $0.backupMarking = .never })
        expectViolations(problems, [
            "保存の後: フォルダに印が無い", "保存の後: 中のファイルに印が無い", "付け直し: フォルダに印が無い", "付け直し: 中のファイルに印が無い",
        ])
    }

    /// 陽性対照 B2：開いたときだけ印を付ける作り（保存のたびに付け直さない）
    func testBackupPositiveControlB2MarksOnlyOnOpen() async {
        let problems = await backupViolations(Self.brokenOpener { $0.backupMarking = .openOnly })
        expectViolations(problems, ["付け直し: フォルダに印が無い", "付け直し: 中のファイルに印が無い"])
    }

    // MARK: - 陽性対照（消去）

    /// 陽性対照 X1：行だけを消す作り（フォルダが残り、読めない記録は消せない）
    func testErasePositiveControlX1DeletesRowsOnly() async {
        let problems = await eraseViolations(Self.brokenOpener { $0.erase = .rowsOnly })
        expectViolations(problems, [
            "消去の後にフォルダが残った", "読めない記録を消せない", "読めない記録のファイルが残った", "読めない記録の消去の後に開けない",
        ])
    }

    /// 陽性対照 X2：開いてから消す作り（読めない記録は開けないので消せない）
    func testErasePositiveControlX2OpensBeforeErasing() async {
        let problems = await eraseViolations(Self.brokenOpener { $0.erase = .openFirst })
        expectViolations(problems, ["読めない記録を消せない", "読めない記録のファイルが残った", "読めない記録の消去の後に開けない"])
    }

    // MARK: - 陽性対照（容量の目安）

    /// 陽性対照 Z1：主のファイルだけを数える作り（付属のファイルを落とす）
    func testStoragePositiveControlZ1CountsMainFileOnly() async {
        let problems = await storageViolations(Self.brokenOpener { $0.counting = .mainFileOnly })
        expectViolations(problems, ["合計とちがう"])
    }

    /// 陽性対照 Z2：開いてから数える作り（置き場が無いのに作ってしまう）
    func testStoragePositiveControlZ2OpensToCount() async {
        let problems = await storageViolations(Self.brokenOpener { $0.counting = .opensFirst })
        expectViolations(problems, ["置き場が無いのに 0 でない", "数えるのに置き場を開いた"])
    }

    // MARK: - 陽性対照（空き容量の不足）

    /// 陽性対照 F1：保存の失敗をすべて saveFailed にする作り（9.1 の形）
    func testFullPositiveControlF1AllSaveFailed() async {
        let problems = await fullViolations(Self.brokenFactory { $0.errorMapping = .allSaveFailed })
        expectViolations(problems, ["いっぱいで storageFull でない"])
    }

    /// 陽性対照 F2：写真を 1 件ずつ保存する作り（いっぱいになるまでの分が残る）
    func testFullPositiveControlF2SavesPerRecord() async {
        let problems = await fullViolations(Self.brokenFactory { $0.saveMode = .perRecord })
        expectViolations(problems, ["いっぱいの 1 回の中身が残った"])
    }

    /// 陽性対照 F3：保存の失敗をすべて storageFull にする作り（検証の失敗まで空き不足と言う）
    func testErrorPositiveControlF3AllStorageFull() async {
        let problems = await errorViolations(Self.brokenOpener { $0.errorMapping = .allStorageFull })
        expectViolations(problems, ["保存の失敗が saveFailed でない"])
    }

    // MARK: - 陽性対照（エラーの表）

    /// 陽性対照 O1：いちばん外のエラーしか見ない見分け方
    func testErrorTablePositiveControlO1TopLevelOnly() {
        let topLevel: (Error) -> Bool = { error in
            let error = error as NSError
            return (error.domain == NSSQLiteErrorDomain && error.code & 0xFF == Int(SQLITE_FULL))
                || (error.domain == NSCocoaErrorDomain && error.code == CocoaError.Code.fileWriteOutOfSpace.rawValue)
                || (error.domain == NSPOSIXErrorDomain && error.code == Int(ENOSPC))
        }
        let problems = Self.errorTableViolations(
            isOutOfSpace: topLevel,
            openError: { topLevel($0) ? .storageFull : .storeUnreadable },
            saveError: { ($0 as? SkyAlbumError) ?? (topLevel($0) ? .storageFull : .saveFailed) }
        )
        expectViolations(problems, [
            "userInfo の SQLite の 13: 空き不足と見なかった", "奥の ENOSPC: 空き不足と見なかった",
            "詳しいエラーの中の 640: 空き不足と見なかった", "複数の奥の ENOSPC: 空き不足と見なかった",
            "開くときの空き不足が storageFull でない",
        ])
    }

    /// 陽性対照 O2：開けなければいつも storeUnreadable にする作り（空き不足でも消去を勧める）
    func testErrorTablePositiveControlO2OpenAlwaysUnreadable() {
        let problems = Self.errorTableViolations(
            isOutOfSpace: SkyAlbumRecordErrors.isOutOfSpace,
            openError: { _ in .storeUnreadable },
            saveError: SkyAlbumRecordErrors.saveError(for:)
        )
        expectViolations(problems, ["開くときの空き不足が storageFull でない"])
    }

    // MARK: - 陽性対照（最後に読んだ許可の状態・タスク14.2）

    /// 陽性対照 L1：最後に読んだ許可の状態を書かない写し方（保存の前に nil に戻す）では、5 つの状態が全部赤になる
    func testLastSeenPositiveControlL1DropsOnWrite() async {
        let open = Self.brokenOpener { store in
            store.corruptBeforeSave = Self.corruptStateRows { row in
                row.setValue(nil, forKey: StateKey.lastSeenAuthorization)
            }
        }
        let problems = await lastSeenViolations(open)
        expectViolations(problems, [
            "notDetermined: 開き直すと違う", "restricted: 開き直すと違う", "denied: 開き直すと違う",
            "limited: 開き直すと違う", "authorized: 開き直すと違う",
        ])
    }

    /// 陽性対照 L2：知らない許可の状態を、まだ読んでいない（nil）として読む作りでは赤になる
    func testLastSeenPositiveControlL2UnknownAsNil() async {
        let problems = await lastSeenViolations(Self.brokenOpener { $0.unknownAuthorizationAsNil = true })
        expectViolations(problems, ["知らない許可の状態で storeUnreadable を投げなかった"])
    }

    // MARK: - 陽性対照（本物の置き場の形）

    /// 陽性対照 H1：Caches に置く作り（消されうる場所）
    func testDirectoryPositiveControlH1Caches() {
        let caches = URL.cachesDirectory.appending(path: "SkyAlbum", directoryHint: .isDirectory)
        expectViolations(Self.directoryViolations(caches), ["Application Support の SkyAlbum でない"])
    }

    // MARK: - 道具

    /// 本物と同じ「破れなし」の確かめが失敗することと、破れの一覧が壊した所の分だけであることを確かめる
    private func expectViolations(_ problems: [String], _ expected: [String], line: UInt = #line) {
        XCTExpectFailure("壊した作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [], line: line)
        }
        XCTAssertEqual(problems, expected, line: line)
    }

    /// 本物の記録を開く（本物は置き場を開かずに作れる。開くのは最初に使うとき）
    private static func openReal(_ directory: URL) throws -> any TestRecordStore {
        CoreDataSkyAlbumRecordStore(directory: directory)
    }

    /// モデルと SQLite の設定を決めて、本物の記録を開く関数を作る
    private static let realFactory: StoreFactory = { model, sqlitePragmas in
        { directory in CoreDataSkyAlbumRecordStore(directory: directory, model: model, sqlitePragmas: sqlitePragmas) }
    }

    /// 壊した作りの記録を開く関数を作る（既定のままなら本物と同じ動き）
    private static func brokenOpener(
        model: NSManagedObjectModel = SkyAlbumRecordModel.shared,
        usesMainContext: Bool = false,
        memoryOnly: Bool = false,
        configure: @escaping (BrokenRecordStore) -> Void = { _ in }
    ) -> Opener {
        brokenFactory(usesMainContext: usesMainContext, memoryOnly: memoryOnly, configure: configure)(model, [:])
    }

    /// モデルと SQLite の設定を決めて、壊した作りの記録を開く関数を作る
    /// - Parameter migrates: false なら、置き場を開くときに自動で移さない（陽性対照 V1）
    private static func brokenFactory(
        usesMainContext: Bool = false,
        memoryOnly: Bool = false,
        migrates: Bool = true,
        configure: @escaping (BrokenRecordStore) -> Void = { _ in }
    ) -> StoreFactory {
        { model, sqlitePragmas in
            { directory in
                let store = BrokenRecordStore(
                    directory: directory, model: model, sqlitePragmas: sqlitePragmas,
                    usesMainContext: usesMainContext, memoryOnly: memoryOnly, migrates: migrates
                )
                configure(store)
                return store
            }
        }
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

    /// 写真の記録に、省ける属性を 1 つ足したモデル（自動で移せる変更）
    private static func modelWithExtraAttribute() -> NSManagedObjectModel {
        brokenModel { model in
            model.entitiesByName[SkyAlbumRecordModel.photoEntityName]?.properties.append(optionalAttribute("laterNote", .stringAttributeType))
        }
    }

    /// 判定の区分の型を文字から整数に変えたモデル（自動で移せない変更）
    private static func modelWithChangedType() -> NSManagedObjectModel {
        brokenModel { model in
            model.entitiesByName[SkyAlbumRecordModel.photoEntityName]?.attributesByName[PhotoKey.verdict]?.attributeType = .integer64AttributeType
        }
    }

    /// 消えたと分かった時刻の属性が無い、前のモデル（2026-12-25 に属性を足す前の形）。
    /// その後に足した編集日時の属性も無い（2026-12-27・タスク21.5）
    private static func previousModel() -> NSManagedObjectModel {
        brokenModel { model in
            model.entitiesByName[SkyAlbumRecordModel.photoEntityName]?.properties.removeAll {
                $0.name == PhotoKey.deletionNoticedAt || $0.name == PhotoKey.judgedModificationDate
            }
        }
    }

    /// 前のモデルで、見本の記録と状態を書いて置き場を外す
    ///
    /// 今の写し方は前のモデルに無い属性へ書くと落ちるので、今のモデルの（どこにも入れない）行に写してから、
    /// 前のモデルにある属性だけを移す
    private static func writePreviousModelStore(in directory: URL) async throws {
        let model = previousModel()
        for record in sampleRecords {
            try await writeRawRow(in: directory, entity: SkyAlbumRecordModel.photoEntityName, model: model) { row in
                try copyCommonAttributes(to: row) { SkyAlbumRecordCoding.write(record, to: $0) }
            }
        }
        try await writeRawRow(in: directory, entity: SkyAlbumRecordModel.stateEntityName, model: model) { row in
            try copyCommonAttributes(to: row) { try SkyAlbumRecordCoding.write(sampleState, to: $0) }
        }
    }

    /// 今のモデルの行に fill で写し、row のモデルにある属性だけを row へ移す
    private static func copyCommonAttributes(to row: NSManagedObject, _ fill: (NSManagedObject) throws -> Void) throws {
        let entity = try XCTUnwrap(SkyAlbumRecordModel.shared.entitiesByName[XCTUnwrap(row.entity.name)])
        let current = NSManagedObject(entity: entity, insertInto: nil)
        try fill(current)
        for name in row.entity.attributesByName.keys {
            row.setValue(current.value(forKey: name), forKey: name)
        }
    }

    /// 保存の前に、消えたと分かった時刻を消す（写し方の陽性対照 R8・G3）
    private static let dropsDeletionTime = corruptPhotoRows { $0.setValue(nil, forKey: PhotoKey.deletionNoticedAt) }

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

    /// 開いて 1 回書き、置き場を外す（開き直す前に、前の記録の置き場を閉じておく）
    private static func writeAndClose(_ batch: SkyRecordBatch, with open: Opener, in directory: URL) async throws {
        let store = try open(directory)
        try await store.commit(batch)
        await store.close()
    }

    /// 当て方を通さず、置き場に行を 1 つ直に書く（戻せない行を作るため）。書いたら置き場を外す
    private static func writeRawRow(
        in directory: URL, entity: String, model: NSManagedObjectModel = SkyAlbumRecordModel.shared,
        _ fill: @escaping @Sendable (NSManagedObject) throws -> Void
    ) async throws {
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        defer {
            for store in coordinator.persistentStores {
                try? coordinator.remove(store)
            }
        }
        try SkyAlbumRecordFiles.addStore(to: coordinator, in: directory)
        let context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        try await context.perform {
            let row = NSEntityDescription.insertNewObject(forEntityName: entity, into: context)
            try fill(row)
            try context.save()
            context.reset()
        }
    }

    /// 確かめ 1 回分の一時フォルダと記録を用意し、終わったら置き場を全部外してからフォルダを消す
    private static func withScratch(_ body: (Scratch) async -> [String]) async -> [String] {
        let scratch = Scratch()
        let problems = await body(scratch)
        await scratch.finish()
        return problems
    }

    /// 中身が壊れたファイル（SQLite の頭の文字が無い 8192 バイト）
    private static let garbage = Data((0 ..< 8192).map { UInt8(($0 * 37 + 11) % 256) })

    /// フォルダを作り、主のファイルに壊れた中身を書く
    private static func writeGarbage(_ directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try garbage.write(to: SkyAlbumRecordFiles.storeURL(in: directory))
    }

    /// 読めない置き場の形（名前と、フォルダに用意する関数）
    private static let brokenFolderShapes: [(String, (URL) throws -> Void)] = [
        ("壊れたファイル", { directory in try SkyAlbumRecordStoreTests.writeGarbage(directory) }),
        ("0 バイトのファイル", { directory in
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data().write(to: SkyAlbumRecordFiles.storeURL(in: directory))
        }),
        ("付属のファイルだけ", { directory in
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data().write(to: directory.appendingPathComponent(SkyAlbumRecordFiles.storeFileName + "-wal"))
        }),
    ]

    /// フォルダの中のファイルの名前と中身（無ければ空）
    private static func folderContents(_ directory: URL) -> [String: Data] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        var contents: [String: Data] = [:]
        for name in names {
            contents[name] = (try? Data(contentsOf: directory.appendingPathComponent(name))) ?? Data()
        }
        return contents
    }

    /// ファイルの大きさ（このテストが本物とは別の口で数える。無ければ 0）
    private static func fileSize(_ file: URL) -> Int64 {
        ((try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? NSNumber)?.int64Value ?? 0
    }

    /// フォルダの中のファイルの大きさの合計（このテストが本物とは別の口で数える）
    private static func independentTotal(_ directory: URL) -> Int64 {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.reduce(Int64(0)) { $0 + fileSize(directory.appendingPathComponent($1)) }
    }

    /// バックアップから外す印が、フォルダと中のファイルの全部にあるか（毎回作り直した URL で読む。URL は読んだ値を覚えるため）
    private static func backupProblems(_ directory: URL, _ label: String) -> [String] {
        var problems: [String] = []
        if !isExcludedFromBackup(URL(fileURLWithPath: directory.path, isDirectory: true)) {
            problems.append("\(label): フォルダに印が無い")
        }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        if names.isEmpty { problems.append("\(label): 中のファイルが無い") }
        if names.contains(where: { !isExcludedFromBackup(URL(fileURLWithPath: directory.appendingPathComponent($0).path)) }) {
            problems.append("\(label): 中のファイルに印が無い")
        }
        return problems
    }

    /// フォルダか中のファイルのどれかに、バックアップから外す印が残っているか
    private static func hasAnyBackupExclusion(_ directory: URL) -> Bool {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return isExcludedFromBackup(URL(fileURLWithPath: directory.path, isDirectory: true))
            || names.contains { isExcludedFromBackup(URL(fileURLWithPath: directory.appendingPathComponent($0).path)) }
    }

    private static func isExcludedFromBackup(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup) == true
    }

    /// フォルダと中のファイルの、バックアップから外す印を付ける・外す
    private static func setBackupExclusion(_ directory: URL, _ excluded: Bool) {
        var values = URLResourceValues()
        values.isExcludedFromBackup = excluded
        var folder = URL(fileURLWithPath: directory.path, isDirectory: true)
        try? folder.setResourceValues(values)
        for name in (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [] {
            var file = URL(fileURLWithPath: directory.appendingPathComponent(name).path)
            try? file.setResourceValues(values)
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
            if found.deletionNoticedAt != sample.deletionNoticedAt { problems.append("\(label): 消えたと分かった時刻がちがう") }
            if found.judgedModificationDate != sample.judgedModificationDate { problems.append("\(label): 編集日時がちがう") }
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
        if state.lastSeenAuthorization != expected.lastSeenAuthorization { problems.append("状態: 最後に読んだ許可がちがう") }
        return problems
    }

    // MARK: - 見本

    private static func record(
        _ rawID: String,
        _ outcome: SkyJudgeOutcome,
        _ membership: SkyAlbumMembership = .none,
        choice: SkyReviewChoice = .undecided,
        rejudge: Bool = false,
        at seconds: TimeInterval,
        deletionNoticedAt noticed: TimeInterval? = nil
    ) -> SkyPhotoRecord {
        SkyPhotoRecord(
            id: SkyPhotoID(rawValue: rawID),
            outcome: outcome,
            membership: membership,
            reviewChoice: choice,
            needsRejudge: rejudge,
            updatedAt: Date(timeIntervalSinceReferenceDate: seconds),
            deletionNoticedAt: noticed.map(Date.init(timeIntervalSinceReferenceDate:))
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
        // 消えたと分かった時刻は、更新の時刻とちがう値にする（取り違えた写し方を見つけるため）
        record("rec-cloud", .pending(.iCloudOnly), .excluded, at: 5000, deletionNoticedAt: 4500.5),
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
        initialScanCompleted: true,
        lastSeenAuthorization: .limited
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

    /// 空き容量の不足の確かめの、SQLite のページの数の上限（置き場を作る分と前もって書く 2 件は入り、5000 件は入らない大きさ）
    private static let fullPageLimit = 40
    /// 上限を超える 1 回分の写真
    private static let manyRecords: [SkyPhotoRecord] = (0 ..< 5000).map { index in
        record(String(format: "full-%04d", index), judged(.sky, .combined, revision: 2, rules: 1), at: 400)
    }
}

// MARK: - 壊した作り

/// 本物の部品を組み直し、決まりを 1 つずつ外せるようにした記録（陽性対照。既定のままなら本物と同じ動き）
///
/// 設定はテストが開いた直後に入れ、その後は変えない（@unchecked Sendable はそのため）
private final class BrokenRecordStore: TestRecordStore, @unchecked Sendable {
    /// 保存の分け方
    enum SaveMode { case once, perRecord, stateFirst, removalsFirst, never }
    /// 保存に失敗したときの片付け方
    enum FailureHandling { case rollback, keep, dropEmptyIDRows }
    /// 開けなかったときの扱い（recreate は、消して作り直す＝既存のレシピの記録の形）
    enum OpenFailure { case propagate, recreate }
    /// 保存の失敗の種類の決め方（raw は Core Data のエラーのまま）
    enum ErrorMapping { case real, raw, allSaveFailed, allStorageFull }
    /// バックアップから外す印の付け方
    enum BackupMarking { case everySave, openOnly, never }
    /// 消し方（rowsOnly は行だけ消してフォルダを残す・openFirst は開いてから消す）
    enum Erase { case real, rowsOnly, openFirst }
    /// 容量の数え方
    enum Counting { case real, mainFileOnly, opensFirst }

    private let directory: URL
    private let sqlitePragmas: [String: String]
    /// メモリにしか置かない（陽性対照 R3）
    private let memoryOnly: Bool
    /// 開くときに自動で移すか（陽性対照 V1 だけ false）
    private let migrates: Bool
    private let coordinator: NSPersistentStoreCoordinator
    private let context: NSManagedObjectContext

    var saveMode = SaveMode.once
    var failureHandling = FailureHandling.rollback
    var openFailure = OpenFailure.propagate
    /// 開く前の形の確かめ（0 バイトのファイル・付属のファイルだけ）をするか（陽性対照 C2 だけ false）
    var checksBeforeOpening = true
    var errorMapping = ErrorMapping.real
    var backupMarking = BackupMarking.everySave
    var erase = Erase.real
    var counting = Counting.real
    /// 当てた後・保存の前に、行を壊す（写し方の陽性対照）
    var corruptBeforeSave: ((NSManagedObjectContext) -> Void)?
    /// 当てる前に、中身を変える（当て方の陽性対照）
    var transform: ((SkyRecordBatch, NSManagedObjectContext) throws -> SkyRecordBatch)?
    var stateWhenEmpty = SkyAlbumStoreState.initial
    var writesInitialStateWhenNil = false
    var skipsUnreadableRows = false
    var emptiesUnreadableWindows = false
    /// 知らない許可の状態を、まだ読んでいない（nil）として読む（陽性対照 L2）
    var unknownAuthorizationAsNil = false
    var ignoresFilter = false
    var reversesOrder = false
    /// 消えたと分かった時刻を読まない（陽性対照 R9）
    var ignoresDeletionTime = false

    /// 本物と同じく、置き場を開かずに作る（usesMainContext はメインスレッドの文脈を使う＝陽性対照 T1）
    init(
        directory: URL, model: NSManagedObjectModel, sqlitePragmas: [String: String],
        usesMainContext: Bool, memoryOnly: Bool, migrates: Bool
    ) {
        self.directory = directory
        self.sqlitePragmas = sqlitePragmas
        self.memoryOnly = memoryOnly
        self.migrates = migrates
        coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        context = NSManagedObjectContext(concurrencyType: usesMainContext ? .mainQueueConcurrencyType : .privateQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
    }

    func loadState() async throws -> SkyAlbumStoreState {
        let context = context
        return try await context.perform { [self] in
            try openIfNeeded()
            defer { context.reset() }
            let rows = try SkyAlbumRecordQuery.stateRows(in: context)
            guard let row = rows.first else { return stateWhenEmpty }
            if unknownAuthorizationAsNil,
               let raw = row.value(forKey: SkyAlbumRecordModel.StateKey.lastSeenAuthorization) as? String,
               SkyLibraryAuthorization(rawValue: raw) == nil
            {
                // 知らない値を、まだ読んでいない（nil）に直してから読む（保存しないので、置き場は変わらない）
                row.setValue(nil, forKey: SkyAlbumRecordModel.StateKey.lastSeenAuthorization)
            }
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
            try openIfNeeded()
            defer { context.reset() }
            guard skipsUnreadableRows || ignoresFilter || reversesOrder else {
                let records = try SkyAlbumRecordQuery.records(filter, in: context)
                guard ignoresDeletionTime else { return records }
                return records.map { record in
                    var changed = record
                    changed.deletionNoticedAt = nil
                    return changed
                }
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

    /// 既定の旗なら本物と同じ（records が本物の読み方）。戻せない行を飛ばす旗のときは、件数も飛ばして数える
    func counts(omitting unreachable: Set<SkyPhotoID>) async throws -> SkyRecordCounts {
        try await SkyRecordCounts(tallying: records(.all), omitting: unreachable)
    }

    func commit(_ batch: SkyRecordBatch) async throws {
        let context = context
        try await context.perform { [self] in
            try openIfNeeded()
            do {
                var changed = try transform?(batch, context) ?? batch
                if writesInitialStateWhenNil, changed.state == nil { changed.state = .initial }
                try write(changed, in: context)
            } catch {
                cleanUp(in: context)
                throw saveError(for: error)
            }
            context.reset()
            if backupMarking == .everySave { SkyAlbumRecordFiles.excludeFromBackup(directory) }
        }
    }

    func eraseAll() async throws {
        let context = context
        try await context.perform { [self] in
            switch erase {
            case .real:
                try detachAndRemoveDirectory()
            case .rowsOnly:
                try openIfNeeded()
                for name in [SkyAlbumRecordModel.photoEntityName, SkyAlbumRecordModel.stateEntityName] {
                    for row in try context.fetch(NSFetchRequest<NSManagedObject>(entityName: name)) {
                        context.delete(row)
                    }
                }
                do {
                    try context.save()
                } catch {
                    context.rollback()
                    throw SkyAlbumError.saveFailed
                }
                context.reset()
            case .openFirst:
                try openIfNeeded()
                try detachAndRemoveDirectory()
            }
        }
    }

    func storageBytes() async -> Int64 {
        await context.perform { [self] in
            switch counting {
            case .real:
                return SkyAlbumRecordFiles.totalBytes(in: directory)
            case .mainFileOnly:
                let size = try? SkyAlbumRecordFiles.storeURL(in: directory).resourceValues(forKeys: [.fileSizeKey]).fileSize
                return Int64(size ?? 0)
            case .opensFirst:
                try? openIfNeeded()
                return SkyAlbumRecordFiles.totalBytes(in: directory)
            }
        }
    }

    func close() async {
        let context = context
        await context.perform { [self] in
            context.reset()
            for store in coordinator.persistentStores {
                try? coordinator.remove(store)
            }
        }
    }

    /// 本物と同じ見方（開かずに、フォルダがあるかだけを見る）
    func storeExists() async -> Bool {
        await context.perform { [self] in FileManager.default.fileExists(atPath: directory.path) }
    }

    /// 本物と同じ消し方（文脈を空にし、置き場を外してからフォルダごと消す）
    private func detachAndRemoveDirectory() throws {
        context.reset()
        for store in coordinator.persistentStores {
            do {
                try coordinator.remove(store)
            } catch {
                throw SkyAlbumError.saveFailed
            }
        }
        do {
            try SkyAlbumRecordFiles.removeDirectory(directory)
        } catch {
            throw SkyAlbumError.saveFailed
        }
    }

    /// まだ開いていなければ開く（文脈の列の中で呼ぶ。既定のままなら本物の openIfNeeded と同じ動き）
    private func openIfNeeded() throws {
        guard coordinator.persistentStores.isEmpty else { return }
        if memoryOnly {
            // 型は SQLite のまま、置き場を /dev/null にする（メモリにしか置かれない）。メモリの置き場の型（inMemory）は、
            // 一意の制約を扱うとヘッダーに書かれていない。扱えない置き場は、制約のあるモデルでは開くのを拒むとある（NSEntityDescription.h）
            do {
                _ = try coordinator.addPersistentStore(type: .sqlite, at: URL(fileURLWithPath: "/dev/null"))
            } catch {
                throw SkyAlbumError.storeUnreadable
            }
            return
        }
        do {
            try attach()
        } catch {
            guard openFailure == .recreate else { throw SkyAlbumRecordErrors.openError(for: error) }
            // 陽性対照：開けなければ消して作り直す（読めない記録を空として扱う）
            try? SkyAlbumRecordFiles.removeDirectory(directory)
            do {
                try attach()
            } catch {
                throw SkyAlbumRecordErrors.openError(for: error)
            }
        }
        if backupMarking != .never { SkyAlbumRecordFiles.excludeFromBackup(directory) }
    }

    private func attach() throws {
        if checksBeforeOpening { try SkyAlbumRecordFiles.checkBeforeOpening(directory) }
        if migrates {
            try SkyAlbumRecordFiles.addStore(to: coordinator, in: directory, sqlitePragmas: sqlitePragmas)
        } else {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            _ = try coordinator.addPersistentStore(
                type: .sqlite, at: SkyAlbumRecordFiles.storeURL(in: directory),
                options: [NSMigratePersistentStoresAutomaticallyOption: false, NSInferMappingModelAutomaticallyOption: false]
            )
        }
    }

    private func saveError(for error: Error) -> Error {
        switch errorMapping {
        case .real: SkyAlbumRecordErrors.saveError(for: error)
        case .raw: error
        case .allSaveFailed: (error as? SkyAlbumError) ?? SkyAlbumError.saveFailed
        case .allStorageFull: (error as? SkyAlbumError) ?? SkyAlbumError.storageFull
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

// MARK: - 後片付け

/// 記録の係と、後片付けで置き場を外す口（本物と壊した作りの両方が持つ）
private protocol TestRecordStore: SkyAlbumRecordStoring {
    /// 置き場を外す（消さない）
    func close() async
}

extension CoreDataSkyAlbumRecordStore: TestRecordStore {}

/// 確かめ 1 回分の一時フォルダと、そこで開いた記録を覚えておき、終わったら置き場を全部外してからフォルダを消す
///
/// 開いたまま消すと、SQLite が「開いたまま消された」と記録する（9.1 の回は 87 行）。外してから消せば出ない（9.2 で測った）
private final class Scratch: @unchecked Sendable {
    private let lock = NSLock()
    private var directories: [URL] = []
    private var stores: [any TestRecordStore] = []
    private var coordinators: [NSPersistentStoreCoordinator] = []

    /// 新しい一時フォルダの場所（作らない。作るのは記録か確かめの用意）
    func directory() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("SkyAlbumRecordStoreTests-\(UUID().uuidString)", isDirectory: true)
        lock.lock()
        directories.append(url)
        lock.unlock()
        return url
    }

    /// 開いた記録を覚える開き方にする
    func tracking(_ open: @escaping (URL) throws -> any TestRecordStore) -> (URL) throws -> any TestRecordStore {
        { [self] directory in
            let store = try open(directory)
            lock.lock()
            stores.append(store)
            lock.unlock()
            return store
        }
    }

    /// テストが直に作った調整役を覚える（後片付けで置き場を外す）
    func track(_ coordinator: NSPersistentStoreCoordinator) {
        lock.lock()
        coordinators.append(coordinator)
        lock.unlock()
    }

    /// 覚えた記録と調整役の置き場を全部外してから、フォルダを消す
    func finish() async {
        // 非同期の中では、範囲を区切った鍵の掛け方を使う（lock と unlock を分けて呼ぶと警告になる）
        let (stores, coordinators, directories) = lock.withLock { (self.stores, self.coordinators, self.directories) }
        for store in stores {
            await store.close()
        }
        for coordinator in coordinators {
            for store in coordinator.persistentStores {
                try? coordinator.remove(store)
            }
        }
        for directory in directories {
            try? FileManager.default.removeItem(at: directory)
        }
    }
}
