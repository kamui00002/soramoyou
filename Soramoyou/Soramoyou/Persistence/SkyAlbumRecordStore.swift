//
//  SkyAlbumRecordStore.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの端末の記録（Kiro sky-photo-auto-album タスク 9.1・D8）
//
//  - 記録は Core Data（SQLite）で端末の中だけに置く。サーバーへ送らない（14.1）
//  - モデルはコードで定義する（PR で差分を読めるように）。持つ項目は 14.2 の一覧の中だけで、
//    位置情報・撮影日時・ファイル名・数値のスコア・画像を持たない（2.8・14.2）
//  - 1 回の commit は、全部が反映されるか、何も反映されないかのどちらか（5.7）。
//    書くのも読むのも、裏の文脈 1 つの列の中だけで行い、メインスレッドを使わない（10.16）
//  - 確認中の選択（外す・採る）も残し、アプリを閉じた後も続きから確かめられる（7.8・D10）
//  - Core Data のエラーは外へそのまま出さない。検証のエラーは落ちた行（写真の識別子を含む）を抱えるため（14.3・14.6）
//  - タスク 9.1 で作ったのは「状態を読む」「記録を読む」「1 回で保存」の 3 つだけ。
//    置き場（Application Support/SkyAlbum/）・バックアップから外す印・読めない記録を上書きしないこと・
//    空き容量の不足・消去・容量の目安はタスク 9.2、件数と残りの絞り込みは使うタスク（14.1・15.3）で足す
//

import CoreData
import Foundation

// MARK: - 記録の値の型

/// 本機能の設定。どちらも既定は OFF（3.2・11.1）
struct SkyAlbumSettings: Equatable, Sendable {
    var isEnabled: Bool
    var isAutoAddEnabled: Bool

    /// 記録が無いときの設定（どちらも OFF）
    static let initial = SkyAlbumSettings(isEnabled: false, isAutoAddEnabled: false)
}

/// 端末の記録の根の 1 行（設定・専用アルバムの ID・変更履歴の印・書き込みの窓・初回スキャン済み）
struct SkyAlbumStoreState: Equatable, Sendable {
    var settings: SkyAlbumSettings
    /// 専用アルバムの ID（8.1）。まだ作っていなければ nil
    var albumID: SkyAlbumID?
    /// 変更履歴の印（タスク 14.3 で、初回スキャンの前に残す）
    var changeToken: SkyChangeToken?
    /// 本機能が書き込んだ前後の印（10.11）。段階1は残すだけで、段階2の差分で使う
    var pendingSelfWrites: [SkySelfWriteWindow]
    var initialScanCompleted: Bool

    /// 記録が無いときの状態（全部 OFF・nil・空）
    static let initial = SkyAlbumStoreState(
        settings: .initial, albumID: nil, changeToken: nil, pendingSelfWrites: [], initialScanCompleted: false
    )
}

/// 1 回の commit で書く中身。全部が反映されるか、何も反映されない（5.7）
///
/// - upserts: 写真の識別子で探し、あれば書き換え、無ければ足す。同じ識別子が重なれば、後ろのものを使う
/// - removals: 記録から取り除く写真。upserts と重なれば、取り除く方を使う。記録に無い写真は何もしない
/// - state: nil なら状態の行を変えない
struct SkyRecordBatch: Sendable {
    var upserts: [SkyPhotoRecord]
    var removals: Set<SkyPhotoID>
    var state: SkyAlbumStoreState?

    init(upserts: [SkyPhotoRecord] = [], removals: Set<SkyPhotoID> = [], state: SkyAlbumStoreState? = nil) {
        self.upserts = upserts
        self.removals = removals
        self.state = state
    }
}

/// 記録を読むときの絞り込み
///
/// タスク 9.1 で作ったのは all と ids だけ。確認待ち・追加済み・除外・未処理は、使うタスク（14.1・15.3）で足す
enum SkyRecordFilter: Equatable, Sendable {
    case all
    case ids(Set<SkyPhotoID>)
}

// MARK: - 記録の口

/// 端末の記録（D8）。本物は CoreDataSkyAlbumRecordStore
///
/// タスク 9.1 で作ったのは loadState・records・commit の 3 つ。消去（eraseAll）と容量の目安（storageBytes）は
/// タスク 9.2、件数（counts）は使うタスクで足す
protocol SkyAlbumRecordStoring: Sendable {
    /// 状態の 1 行を読む。まだ無ければ SkyAlbumStoreState.initial
    /// - Throws: 行を値の型に戻せなければ storeUnreadable
    func loadState() async throws -> SkyAlbumStoreState
    /// 写真ごとの記録を、写真の識別子の順に読む
    /// - Throws: 1 行でも値の型に戻せなければ storeUnreadable（飛ばさない。除外が黙って消えるため）
    func records(_ filter: SkyRecordFilter) async throws -> [SkyPhotoRecord]
    /// 1 回分の中身を書く。全部が反映されるか、何も反映されない（5.7）
    /// - Throws: 書けなければ saveFailed（何も反映されていない）
    func commit(_ batch: SkyRecordBatch) async throws
}

// MARK: - モデル（コードで定義）

/// 記録のモデル。属性を変えたら、要件の 14.2 と設計の Logical Data Model も直す
enum SkyAlbumRecordModel {
    /// 写真ごとの記録の実体
    static let photoEntityName = "SkyPhotoRecordEntity"
    /// 状態の 1 行の実体
    static let stateEntityName = "SkyAlbumStateEntity"
    /// 写真の識別子の索引の名前
    static let photoIDIndexName = "bySkyPhotoID"

    /// 写真ごとの記録の属性の名前
    enum PhotoKey {
        static let photoID = "photoID"
        static let verdict = "verdict"
        static let isHighConfidence = "isHighConfidence"
        static let versionMethod = "versionMethod"
        static let versionRevision = "versionRevision"
        static let versionRules = "versionRules"
        static let pendingReason = "pendingReason"
        static let membership = "membership"
        static let reviewChoice = "reviewChoice"
        static let needsRejudge = "needsRejudge"
        static let updatedAt = "updatedAt"
    }

    /// 状態の 1 行の属性の名前
    enum StateKey {
        static let isEnabled = "isEnabled"
        static let isAutoAddEnabled = "isAutoAddEnabled"
        static let initialScanCompleted = "initialScanCompleted"
        static let albumID = "albumID"
        static let changeToken = "changeToken"
        static let pendingSelfWrites = "pendingSelfWrites"
    }

    /// 本物が使うモデル（1 つだけ作って使い回す）
    static let shared: NSManagedObjectModel = make()

    /// モデルを組む（テストでは、組んだものを壊して陽性対照に使う）
    ///
    /// - 行は NSManagedObject のまま名前で読み書きする（子クラスを作らない。モデルを複数組んでも、どの子クラスか迷わない）
    static func make() -> NSManagedObjectModel {
        let photoID = attribute(PhotoKey.photoID, .stringAttributeType, optional: false)
        // PhotoKit の識別子は空にならない。空の識別子は、呼び手の誤りとして保存の検証で落とす
        photoID.setValidationPredicates([NSPredicate(format: "length > 0")], withValidationWarnings: ["写真の識別子が空"])

        let photo = NSEntityDescription()
        photo.name = photoEntityName
        photo.properties = [
            photoID,
            // 判定の区分（空・保留・非該当）か、未処理（SkyAlbumRecordCoding.pendingVerdict）
            attribute(PhotoKey.verdict, .stringAttributeType, optional: false),
            attribute(PhotoKey.isHighConfidence, .booleanAttributeType, optional: false),
            // 判定の版（未処理のときは無い）
            attribute(PhotoKey.versionMethod, .stringAttributeType, optional: true),
            attribute(PhotoKey.versionRevision, .integer64AttributeType, optional: true),
            attribute(PhotoKey.versionRules, .integer64AttributeType, optional: true),
            // 未処理の理由（判定したときは無い）
            attribute(PhotoKey.pendingReason, .stringAttributeType, optional: true),
            attribute(PhotoKey.membership, .stringAttributeType, optional: false),
            attribute(PhotoKey.reviewChoice, .stringAttributeType, optional: false),
            attribute(PhotoKey.needsRejudge, .booleanAttributeType, optional: false),
            // 記録を書き換えた時刻（撮影日時ではない）
            attribute(PhotoKey.updatedAt, .dateAttributeType, optional: false),
        ]
        // 写真の識別子は一意（同じ写真の行を 2 つにしない）。衝突は混ぜずに保存の失敗にする（文脈の既定の決め方のまま）
        photo.uniquenessConstraints = [[PhotoKey.photoID]]

        let state = NSEntityDescription()
        state.name = stateEntityName
        state.properties = [
            attribute(StateKey.isEnabled, .booleanAttributeType, optional: false),
            attribute(StateKey.isAutoAddEnabled, .booleanAttributeType, optional: false),
            attribute(StateKey.initialScanCompleted, .booleanAttributeType, optional: false),
            attribute(StateKey.albumID, .stringAttributeType, optional: true),
            // PHPersistentChangeToken を NSSecureCoding で固めたバイト（SkyChangeToken.archived）
            attribute(StateKey.changeToken, .binaryDataAttributeType, optional: true),
            // 書き込みの窓の一覧を固めたバイト（SkyAlbumRecordCoding.encodeWindows）
            attribute(StateKey.pendingSelfWrites, .binaryDataAttributeType, optional: false),
        ]

        let model = NSManagedObjectModel()
        model.entities = [photo, state]
        // 索引はモデルの最後に付ける（ヘッダーの注意：実体の形を変えると、付けた索引が落ちる）
        photo.indexes = [
            NSFetchIndexDescription(name: photoIDIndexName, elements: [
                NSFetchIndexElementDescription(property: photoID, collationType: .binary),
            ]),
        ]
        return model
    }

    private static func attribute(_ name: String, _ type: NSAttributeType, optional: Bool) -> NSAttributeDescription {
        let attribute = NSAttributeDescription()
        attribute.name = name
        attribute.attributeType = type
        attribute.isOptional = optional
        return attribute
    }
}

// MARK: - 置き場を開く

/// 記録の置き場を開く（タスク 9.1 はフォルダを引数でもらう。実際の置き場とバックアップの印はタスク 9.2）
enum SkyAlbumRecordContainer {
    /// 置き場のファイルの名前（フォルダの中に、SQLite が作る付属のファイルと一緒に置かれる）
    static let storeFileName = "SkyAlbumRecords.sqlite"

    /// フォルダの中の SQLite の置き場を開いた入れ物を返す
    /// - Parameter model: 既定は本物のモデル（テストでは壊したモデルを渡して陽性対照に使う）
    /// - Throws: フォルダを作れない・置き場を開けなければ、そのエラー（本機能の種類に直すのは呼び手）
    static func make(directory: URL, model: NSManagedObjectModel = SkyAlbumRecordModel.shared) throws -> NSPersistentContainer {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let container = NSPersistentContainer(name: "SkyAlbumRecords", managedObjectModel: model)
        let description = NSPersistentStoreDescription(url: directory.appendingPathComponent(storeFileName))
        description.type = NSPersistentStore.StoreType.sqlite.rawValue
        // 開き終わるまで待つ（既定）。開けたかを、この関数の中で確かめるため
        description.shouldAddStoreAsynchronously = false
        container.persistentStoreDescriptions = [description]
        var loadError: Error?
        // 待つ形なので、閉じた処理は戻る前に呼ばれる
        container.loadPersistentStores { _, error in loadError = error }
        if let loadError { throw loadError }
        return container
    }
}

// MARK: - 本物の記録

/// 端末の記録の本物（Core Data・SQLite）
///
/// - 書くのも読むのも、裏の文脈 1 つの列（perform）の中だけ。メインスレッドを使わない（10.16）
/// - 列は 1 つなので、commit どうしが混ざらない（1 回分を当てて保存するまでが 1 つの処理）
/// - 行（NSManagedObject）は列の外へ出さず、列の中で値の型に直す
final class CoreDataSkyAlbumRecordStore: SkyAlbumRecordStoring {
    /// 入れ物（置き場とモデルを持つ。文脈が使う間、持ち続ける）
    private let container: NSPersistentContainer
    /// 書き手と読み手の文脈（裏の列）
    private let context: NSManagedObjectContext

    /// 開いた入れ物から作る（テストでは、壊したモデルの入れ物などを渡せる）
    init(container: NSPersistentContainer) {
        self.container = container
        context = container.newBackgroundContext()
    }

    /// フォルダの中の置き場を開く
    /// - Throws: 開けなければ storeUnreadable（Core Data のエラーは捨てる。読めない記録を上書きしないことの確かめはタスク 9.2）
    static func open(directory: URL) throws -> CoreDataSkyAlbumRecordStore {
        let container: NSPersistentContainer
        do {
            container = try SkyAlbumRecordContainer.make(directory: directory)
        } catch {
            throw SkyAlbumError.storeUnreadable
        }
        return CoreDataSkyAlbumRecordStore(container: container)
    }

    func loadState() async throws -> SkyAlbumStoreState {
        let context = context
        return try await context.perform {
            // 読んだ行は値の型に直してから手放す（文脈に溜めない）
            defer { context.reset() }
            return try SkyAlbumRecordQuery.state(in: context)
        }
    }

    func records(_ filter: SkyRecordFilter) async throws -> [SkyPhotoRecord] {
        let context = context
        return try await context.perform {
            defer { context.reset() }
            return try SkyAlbumRecordQuery.records(filter, in: context)
        }
    }

    func commit(_ batch: SkyRecordBatch) async throws {
        let context = context
        try await context.perform {
            do {
                try SkyAlbumRecordCommit.apply(batch, in: context)
                // 保存は 1 回だけ（SQLite の 1 つのまとまりになる・5.7）
                try context.save()
            } catch {
                // 当てかけの中身を捨てる（次の commit に混ぜない）
                context.rollback()
                throw SkyAlbumRecordCommit.featureError(for: error)
            }
            // 書いた行を文脈から手放す（数万枚でもメモリに溜めない）
            context.reset()
        }
    }
}

// MARK: - 当てる・読む（文脈の列の中で呼ぶ部品）

/// 1 回分の中身を文脈に当てる（保存はしない）。文脈の列の中で呼ぶ
enum SkyAlbumRecordCommit {
    static func apply(_ batch: SkyRecordBatch, in context: NSManagedObjectContext) throws {
        // 同じ識別子が重なれば後ろのものを使い、取り除く写真はそれより優先する
        var latest: [SkyPhotoID: SkyPhotoRecord] = [:]
        for record in batch.upserts {
            latest[record.id] = record
        }
        for id in batch.removals {
            latest[id] = nil
        }
        let existing = try SkyAlbumRecordQuery.photoRows(for: Set(latest.keys).union(batch.removals), in: context)
        for (id, record) in latest {
            let row = existing[id] ?? NSEntityDescription.insertNewObject(
                forEntityName: SkyAlbumRecordModel.photoEntityName, into: context
            )
            SkyAlbumRecordCoding.write(record, to: row)
        }
        for id in batch.removals {
            if let row = existing[id] { context.delete(row) }
        }
        if let state = batch.state {
            let rows = try SkyAlbumRecordQuery.stateRows(in: context)
            // 1 行のはずが複数あれば、どれが正しいか分からないので書かない
            guard rows.count <= 1 else { throw SkyAlbumError.storeUnreadable }
            let row = rows.first ?? NSEntityDescription.insertNewObject(
                forEntityName: SkyAlbumRecordModel.stateEntityName, into: context
            )
            try SkyAlbumRecordCoding.write(state, to: row)
        }
    }

    /// 保存の失敗を本機能の種類に直す。本機能のエラーはそのまま、Core Data のエラーは中身を捨てて saveFailed にする
    /// （空き容量の不足を storageFull に分けるのはタスク 9.2）
    static func featureError(for error: Error) -> SkyAlbumError {
        (error as? SkyAlbumError) ?? .saveFailed
    }
}

/// 記録を文脈から読む（文脈の列の中で呼ぶ）。行を値の型に戻せなければ storeUnreadable
enum SkyAlbumRecordQuery {
    static func state(in context: NSManagedObjectContext) throws -> SkyAlbumStoreState {
        let rows = try stateRows(in: context)
        switch rows.count {
        case 0:
            return .initial
        case 1:
            return try SkyAlbumRecordCoding.state(from: rows[0])
        default:
            // 1 行のはずが複数＝どれが正しいか分からない
            throw SkyAlbumError.storeUnreadable
        }
    }

    static func records(_ filter: SkyRecordFilter, in context: NSManagedObjectContext) throws -> [SkyPhotoRecord] {
        let request = NSFetchRequest<NSManagedObject>(entityName: SkyAlbumRecordModel.photoEntityName)
        if case let .ids(ids) = filter {
            request.predicate = NSPredicate(format: "%K IN %@", SkyAlbumRecordModel.PhotoKey.photoID, ids.map(\.rawValue))
        }
        request.sortDescriptors = [NSSortDescriptor(key: SkyAlbumRecordModel.PhotoKey.photoID, ascending: true)]
        let rows: [NSManagedObject]
        do {
            rows = try context.fetch(request)
        } catch {
            throw SkyAlbumError.storeUnreadable
        }
        // 1 行でも戻せなければ投げる（飛ばすと、除外や追加済みが黙って消える）
        return try rows.map(SkyAlbumRecordCoding.record(from:))
    }

    /// 写真の識別子で行を探す（当てる前に、書き換えるか足すかを決めるため）
    static func photoRows(for ids: Set<SkyPhotoID>, in context: NSManagedObjectContext) throws -> [SkyPhotoID: NSManagedObject] {
        guard !ids.isEmpty else { return [:] }
        let request = NSFetchRequest<NSManagedObject>(entityName: SkyAlbumRecordModel.photoEntityName)
        request.predicate = NSPredicate(format: "%K IN %@", SkyAlbumRecordModel.PhotoKey.photoID, ids.map(\.rawValue))
        var result: [SkyPhotoID: NSManagedObject] = [:]
        for row in try context.fetch(request) {
            guard let rawValue = row.value(forKey: SkyAlbumRecordModel.PhotoKey.photoID) as? String else {
                throw SkyAlbumError.storeUnreadable
            }
            result[SkyPhotoID(rawValue: rawValue)] = row
        }
        return result
    }

    static func stateRows(in context: NSManagedObjectContext) throws -> [NSManagedObject] {
        do {
            return try context.fetch(NSFetchRequest<NSManagedObject>(entityName: SkyAlbumRecordModel.stateEntityName))
        } catch {
            throw SkyAlbumError.storeUnreadable
        }
    }
}

// MARK: - 値の型と行の写し方

/// 値の型と行（NSManagedObject）の写し方。知らない値・戻せないバイトは、既定の値にせず storeUnreadable にする
enum SkyAlbumRecordCoding {
    /// 判定の区分の列に入れる「未処理」の値（SkyVerdict の値と重ならない）
    static let pendingVerdict = "pending"

    /// アルバムとの関係の列の値
    enum MembershipValue: String {
        case notInAlbum = "none"
        case added
        case autoAdded
        case excluded

        init(_ membership: SkyAlbumMembership) {
            switch membership {
            case .none: self = .notInAlbum
            case let .added(automatically): self = automatically ? .autoAdded : .added
            case .excluded: self = .excluded
            }
        }

        var membership: SkyAlbumMembership {
            switch self {
            case .notInAlbum: .none
            case .added: .added(automatically: false)
            case .autoAdded: .added(automatically: true)
            case .excluded: .excluded
            }
        }
    }

    /// 書き込みの窓を固めるための写し（SkySelfWriteWindow は Codable でないので、窓口のファイルに触らずここで写す）
    private struct StoredWindow: Codable {
        let before: Data
        let after: Data
        /// 頼んだ写真の識別子（順で中身が変わらないよう、並べて固める）
        let ids: [String]
    }

    static func write(_ record: SkyPhotoRecord, to row: NSManagedObject) {
        typealias Key = SkyAlbumRecordModel.PhotoKey
        row.setValue(record.id.rawValue, forKey: Key.photoID)
        switch record.outcome {
        case let .judged(classification, version):
            row.setValue(classification.verdict.rawValue, forKey: Key.verdict)
            row.setValue(classification.isHighConfidence, forKey: Key.isHighConfidence)
            row.setValue(version.method.rawValue, forKey: Key.versionMethod)
            row.setValue(version.visionRevision.map { Int64($0) }, forKey: Key.versionRevision)
            row.setValue(Int64(version.rulesVersion), forKey: Key.versionRules)
            row.setValue(nil, forKey: Key.pendingReason)
        case let .pending(reason):
            row.setValue(pendingVerdict, forKey: Key.verdict)
            row.setValue(false, forKey: Key.isHighConfidence)
            row.setValue(nil, forKey: Key.versionMethod)
            row.setValue(nil, forKey: Key.versionRevision)
            row.setValue(nil, forKey: Key.versionRules)
            row.setValue(reason.rawValue, forKey: Key.pendingReason)
        }
        row.setValue(MembershipValue(record.membership).rawValue, forKey: Key.membership)
        row.setValue(record.reviewChoice.rawValue, forKey: Key.reviewChoice)
        row.setValue(record.needsRejudge, forKey: Key.needsRejudge)
        row.setValue(record.updatedAt, forKey: Key.updatedAt)
    }

    static func record(from row: NSManagedObject) throws -> SkyPhotoRecord {
        typealias Key = SkyAlbumRecordModel.PhotoKey
        guard
            let rawID = row.value(forKey: Key.photoID) as? String,
            let verdictValue = row.value(forKey: Key.verdict) as? String,
            let isHighConfidence = row.value(forKey: Key.isHighConfidence) as? Bool,
            let membershipValue = (row.value(forKey: Key.membership) as? String).flatMap(MembershipValue.init(rawValue:)),
            let reviewChoice = (row.value(forKey: Key.reviewChoice) as? String).flatMap(SkyReviewChoice.init(rawValue:)),
            let needsRejudge = row.value(forKey: Key.needsRejudge) as? Bool,
            let updatedAt = row.value(forKey: Key.updatedAt) as? Date
        else {
            throw SkyAlbumError.storeUnreadable
        }

        let outcome: SkyJudgeOutcome
        if verdictValue == pendingVerdict {
            guard let reason = (row.value(forKey: Key.pendingReason) as? String).flatMap(SkyPendingReason.init(rawValue:)) else {
                throw SkyAlbumError.storeUnreadable
            }
            outcome = .pending(reason)
        } else {
            guard
                let verdict = SkyVerdict(rawValue: verdictValue),
                let method = (row.value(forKey: Key.versionMethod) as? String).flatMap(SkyClassifierMethod.init(rawValue:)),
                let rules = row.value(forKey: Key.versionRules) as? Int64
            else {
                throw SkyAlbumError.storeUnreadable
            }
            let revision = (row.value(forKey: Key.versionRevision) as? Int64).map { Int($0) }
            outcome = .judged(
                SkyClassification(verdict: verdict, isHighConfidence: isHighConfidence),
                SkyClassifierVersion(method: method, visionRevision: revision, rulesVersion: Int(rules))
            )
        }

        return SkyPhotoRecord(
            id: SkyPhotoID(rawValue: rawID),
            outcome: outcome,
            membership: membershipValue.membership,
            reviewChoice: reviewChoice,
            needsRejudge: needsRejudge,
            updatedAt: updatedAt
        )
    }

    static func write(_ state: SkyAlbumStoreState, to row: NSManagedObject) throws {
        typealias Key = SkyAlbumRecordModel.StateKey
        row.setValue(state.settings.isEnabled, forKey: Key.isEnabled)
        row.setValue(state.settings.isAutoAddEnabled, forKey: Key.isAutoAddEnabled)
        row.setValue(state.initialScanCompleted, forKey: Key.initialScanCompleted)
        row.setValue(state.albumID?.rawValue, forKey: Key.albumID)
        row.setValue(state.changeToken?.archived, forKey: Key.changeToken)
        try row.setValue(encodeWindows(state.pendingSelfWrites), forKey: Key.pendingSelfWrites)
    }

    static func state(from row: NSManagedObject) throws -> SkyAlbumStoreState {
        typealias Key = SkyAlbumRecordModel.StateKey
        guard
            let isEnabled = row.value(forKey: Key.isEnabled) as? Bool,
            let isAutoAddEnabled = row.value(forKey: Key.isAutoAddEnabled) as? Bool,
            let initialScanCompleted = row.value(forKey: Key.initialScanCompleted) as? Bool,
            let windowsData = row.value(forKey: Key.pendingSelfWrites) as? Data
        else {
            throw SkyAlbumError.storeUnreadable
        }
        return try SkyAlbumStoreState(
            settings: SkyAlbumSettings(isEnabled: isEnabled, isAutoAddEnabled: isAutoAddEnabled),
            albumID: (row.value(forKey: Key.albumID) as? String).map(SkyAlbumID.init(rawValue:)),
            changeToken: (row.value(forKey: Key.changeToken) as? Data).map(SkyChangeToken.init(archived:)),
            pendingSelfWrites: decodeWindows(windowsData),
            initialScanCompleted: initialScanCompleted
        )
    }

    /// 書き込みの窓の一覧を、バイナリの属性リストに固める
    static func encodeWindows(_ windows: [SkySelfWriteWindow]) throws -> Data {
        let stored = windows.map { window in
            StoredWindow(before: window.before.archived, after: window.after.archived, ids: window.ids.map(\.rawValue).sorted())
        }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return try encoder.encode(stored)
    }

    /// 固めたバイトを窓の一覧に戻す。戻せなければ storeUnreadable（空の一覧にしない）
    static func decodeWindows(_ data: Data) throws -> [SkySelfWriteWindow] {
        let stored: [StoredWindow]
        do {
            stored = try PropertyListDecoder().decode([StoredWindow].self, from: data)
        } catch {
            throw SkyAlbumError.storeUnreadable
        }
        return stored.map { window in
            SkySelfWriteWindow(
                before: SkyChangeToken(archived: window.before),
                after: SkyChangeToken(archived: window.after),
                ids: Set(window.ids.map(SkyPhotoID.init(rawValue:)))
            )
        }
    }
}
