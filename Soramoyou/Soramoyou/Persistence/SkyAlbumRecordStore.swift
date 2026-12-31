//
//  SkyAlbumRecordStore.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの端末の記録（Kiro sky-photo-auto-album タスク 9.1・9.2・D8）
//
//  - 記録は Core Data（SQLite）で端末の中だけに置く。サーバーへ送らない（14.1）
//  - モデルはコードで定義する（PR で差分を読めるように）。持つ項目は 14.2 の一覧の中だけで、
//    位置情報・撮影日時・ファイル名・数値のスコア・画像を持たない（2.8・14.2）
//  - 1 回の commit は、全部が反映されるか、何も反映されないかのどちらか（5.7）。
//    書くのも読むのも、裏の文脈 1 つの列の中だけで行い、メインスレッドを使わない（10.16）
//  - 確認中の選択（外す・採る）も残し、アプリを閉じた後も続きから確かめられる（7.8・D10）
//  - Core Data のエラーは外へそのまま出さない。検証のエラーは落ちた行（写真の識別子を含む）を抱えるため（14.3・14.6）
//  - 置き場は Application Support/SkyAlbum/。記録の係は置き場を開かずに作れ、最初に使うときに開く（タスク 9.2）。
//    開けなければ何も書かずに「記録が読めない」を返し、次に使うときにまた開いてみる（空として扱わない・P9）
//  - 空き容量の不足は storageFull に分ける（12.7）。空き容量を前もって測る API は使わない（P14）
//  - バックアップから外す印を、開いたときと保存のたびに、フォルダと中のファイルへ付け直す（10.13）
//  - 消去は、読めない記録でも置き場を外してからフォルダごと消す（3.9）。容量の目安は開かずに数える（12.9）
//  - 件数（counts）はタスク 14.1 で足した。全部の行を値の型に戻してから数える（records と同じ厳しさ）。
//    残りの絞り込みは足していない（15.3 の件数の画面は counts で足りる。15.6・15.8 の画面は、係が全部を読んで
//    写真ライブラリの並びで引き直す形にしたので、絞り込みを使わない）
//  - 状態の行の「最後に読んだ許可の状態」と、置き場があるかを開かずに見る口（storeExists）は、タスク14.2 で足した
//

import CoreData
import Foundation

// SQLite の結果の番号（SQLITE_FULL）を名前で使うため
import SQLite3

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
    /// 最後に読んだ全写真の許可の状態（タスク14.2）。起動をまたいで、許可の状態が変わったかを比べる基準。
    /// nil はまだ読んでいない。ON の保存・ON の間の復帰・許可を求めた後に書く（OFF の間は書かない）
    var lastSeenAuthorization: SkyLibraryAuthorization?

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
/// タスク 9.1 で作ったのは all と ids だけ。確認待ち・追加済み・除外・未処理は足していない（15.6・15.8 の画面は、係が
/// 全部を読んで写真ライブラリの並びで引き直す形にしたので、使わない）
enum SkyRecordFilter: Equatable, Sendable {
    case all
    case ids(Set<SkyPhotoID>)
}

/// 記録の件数（本機能の画面の件数・タスク 14.1）
///
/// - sky・hold・nonSky：判定済みの写真を区分ごとに数える（アルバムとの関係と判定の版によらない）
/// - awaitingReview：確認の画面に出す写真の数（規則の reviewList と同じ絞り方＝関係が無しで、判定が空か保留）
/// - added：追加済みの全部（自動で加えたものも含む）。autoAdded：そのうち自動で加えたもの
/// - excluded：除外の写真
/// - pending：未処理の写真を理由ごとに数える。1 件以上の理由だけを入れる（0 件の鍵は入れない）
struct SkyRecordCounts: Equatable, Sendable {
    var sky: Int
    var hold: Int
    var nonSky: Int
    var awaitingReview: Int
    var added: Int
    var autoAdded: Int
    var excluded: Int
    var pending: [SkyPendingReason: Int]

    /// 記録が 1 件も無いときの件数（全部 0・未処理の鍵なし）
    static let zero = SkyRecordCounts(
        sky: 0, hold: 0, nonSky: 0, awaitingReview: 0, added: 0, autoAdded: 0, excluded: 0, pending: [:]
    )
}

extension SkyRecordCounts {
    /// 記録の並びから数える（入出力なし。本物の記録と偽物の記録の両方がこれで数える）
    /// - Parameters:
    ///   - records: 端末の記録の全部
    ///   - unreachable: 今は取れない除外の写真（9.15・タスク 18.2）。除外の記録だけを、どの数からも外す
    ///     （渡されても、除外でない記録は数える。覚えた後に除外を取り消した写真などを落とさないため）
    init(tallying records: [SkyPhotoRecord], omitting unreachable: Set<SkyPhotoID>) {
        self = .zero
        // 取れない除外は、記録ごと外してから数える（判定の区分・未処理・確認待ちのどの数にも残さない）
        let counted = records.filter { !($0.membership == .excluded && unreachable.contains($0.id)) }
        for record in counted {
            switch record.outcome {
            case let .judged(classification, _):
                switch classification.verdict {
                case .sky: sky += 1
                case .hold: hold += 1
                case .nonSky: nonSky += 1
                }
            case let .pending(reason):
                pending[reason, default: 0] += 1
            }
            switch record.membership {
            case .none:
                break
            case let .added(automatically):
                added += 1
                if automatically { autoAdded += 1 }
            case .excluded:
                excluded += 1
            }
        }
        // 確認待ちは、確認の画面と同じ規則で数える（数え方を 2 か所に書かない・R1）
        let review = SkyAlbumRules.reviewList(counted)
        awaitingReview = review.sky.count + review.hold.count
    }

    /// 判定済み（空・保留・空ではない）の写真が 1 枚以上あるか（未処理だけなら false・要件17.20・タスク23.5）
    var hasJudged: Bool {
        sky + hold + nonSky >= 1
    }
}

// MARK: - 記録の口

/// 端末の記録（D8）。本物は CoreDataSkyAlbumRecordStore
///
/// どの操作も、置き場を開けなければ（開くときの空き容量の不足を除いて）storeUnreadable を投げ、何も書かない
protocol SkyAlbumRecordStoring: Sendable {
    /// 状態の 1 行を読む。まだ無ければ SkyAlbumStoreState.initial
    /// - Throws: 開けない・行を値の型に戻せなければ storeUnreadable。開くときの空き容量の不足は storageFull
    func loadState() async throws -> SkyAlbumStoreState
    /// 写真ごとの記録を、写真の識別子の順に読む
    /// - Throws: 開けない・1 行でも値の型に戻せなければ storeUnreadable（飛ばさない。除外が黙って消えるため）。
    ///   開くときの空き容量の不足は storageFull
    func records(_ filter: SkyRecordFilter) async throws -> [SkyPhotoRecord]
    /// 写真ごとの記録の件数（SkyRecordCounts の数え方・タスク 14.1）。状態の行は見ない
    /// - Parameter unreachable: 今は取れない除外の写真（9.15・タスク 18.2。除外の記録だけを、件数のどの数からも外す。
    ///   外す写真が無ければ空を渡す）
    /// - Throws: 開けない・1 行でも値の型に戻せなければ storeUnreadable（records と同じ。飛ばして数えない。
    ///   外す写真の行でも同じ）。開くときの空き容量の不足は storageFull
    func counts(omitting unreachable: Set<SkyPhotoID>) async throws -> SkyRecordCounts
    /// 1 回分の中身を書く。全部が反映されるか、何も反映されない（5.7）
    /// - Throws: 空き容量の不足なら storageFull、開けない・状態の行が複数なら storeUnreadable、ほかは saveFailed。
    ///   どれでも何も反映されていない
    func commit(_ batch: SkyRecordBatch) async throws
    /// 記録・専用アルバムの ID・変更履歴の印を、置き場ごと消す（3.9）。読めない記録でも消せる。
    /// 専用アルバムと写真ライブラリの写真には触れない。消した後も、同じ記録の係で続けて使える
    /// - Throws: 消せなければ saveFailed
    func eraseAll() async throws
    /// 置き場のファイルの大きさの合計（12.9）。置き場を開かずに数える。置き場が無ければ 0
    func storageBytes() async -> Int64
    /// 置き場があるか（タスク14.2）。置き場を開かずに見る（本機能を使ったことのない端末で、起動・復帰のたびに
    /// 空の置き場を作らないため）。読む・数える・書くと置き場ができ、消去で無くなる。容量の目安を数えても、できない
    func storeExists() async -> Bool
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
        static let deletionNoticedAt = "deletionNoticedAt"
        static let judgedModificationDate = "judgedModificationDate"
    }

    /// 状態の 1 行の属性の名前
    enum StateKey {
        static let isEnabled = "isEnabled"
        static let isAutoAddEnabled = "isAutoAddEnabled"
        static let initialScanCompleted = "initialScanCompleted"
        static let albumID = "albumID"
        static let changeToken = "changeToken"
        static let pendingSelfWrites = "pendingSelfWrites"
        static let lastSeenAuthorization = "lastSeenAuthorization"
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
            // 除外の写真が消えたと分かった時刻（9.16・R12・タスク18.2）。分かっていなければ無い。
            // 省ける属性を足すだけなので、前のモデルの置き場は自動で移せる（前の記録は「時刻なし」で読む）
            attribute(PhotoKey.deletionNoticedAt, .dateAttributeType, optional: true),
            // 判定したときの写真の編集日時（10.9・14.2・タスク21.5）。無ければ「比べられない」。
            // 省ける属性を足すだけなので、前のモデルの置き場は自動で移せる（前の記録は「日時なし」で読む）
            attribute(PhotoKey.judgedModificationDate, .dateAttributeType, optional: true),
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
            // 最後に読んだ許可の状態（SkyLibraryAuthorization の名前の文字列・タスク14.2）。まだ読んでいなければ無い。
            // 省ける属性を足すだけなので、前のモデルの置き場は自動で移せる（タスク9.2 の確かめ13 と同じ形）
            attribute(StateKey.lastSeenAuthorization, .stringAttributeType, optional: true),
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

// MARK: - 置き場のファイル

/// 記録の置き場のファイルの扱い（開く前の形の確かめ・開く・バックアップから外す印・大きさ・消す）
///
/// 本物の記録と、テストの壊した作りの両方が、この部品を組んで使う
enum SkyAlbumRecordFiles {
    /// 置き場のファイル（主のファイル）の名前。フォルダの中に、SQLite が作る付属のファイル（-wal・-shm）と一緒に置かれる
    static let storeFileName = "SkyAlbumRecords.sqlite"

    /// 本物の置き場（Application Support/SkyAlbum/・10.13）
    static var defaultDirectory: URL {
        URL.applicationSupportDirectory.appending(path: "SkyAlbum", directoryHint: .isDirectory)
    }

    /// フォルダの中の主のファイル
    static func storeURL(in directory: URL) -> URL {
        directory.appendingPathComponent(storeFileName, isDirectory: false)
    }

    /// 開く前に置き場の形を見る。SQLite が黙って空の記録として作り直してしまう形を、開く前に止める
    ///
    /// - 主のファイルが 0 バイト：SQLite は空のデータベースとして開き、新しい記録を書き始める（タスク 9.2 で測った）
    /// - 主のファイルが無いのに付属のファイルが残る：主が消えている＝記録が失われている（同じく新しく作り直される）
    /// - Throws: どちらかなら storeUnreadable（ファイルには触らない）
    static func checkBeforeOpening(_ directory: URL) throws {
        // 大きさは毎回作り直した URL で読む（URL は読んだ値を覚えておくため）
        if let size = try? storeURL(in: directory).resourceValues(forKeys: [.fileSizeKey]).fileSize {
            guard size > 0 else { throw SkyAlbumError.storeUnreadable }
            return
        }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        if names.contains(where: { $0.hasPrefix(storeFileName) }) {
            throw SkyAlbumError.storeUnreadable
        }
    }

    /// 置き場を開いて調整役に足す。フォルダが無ければ作る
    ///
    /// - 移行の 2 つの旗は明示する（属性を足すだけの変更は自動で移せ、型を変えるなど移せない変更は開けない。
    ///   開けないときにファイルが変わらないことは、タスク 9.2 のテストで確かめる）
    /// - Parameter sqlitePragmas: SQLite の設定（本物は空。テストはページの数の上限を渡して、空き容量の不足を起こす）
    /// - Throws: Core Data・ファイルのエラーのまま（本機能の種類に直すのは呼び手）
    @discardableResult
    static func addStore(
        to coordinator: NSPersistentStoreCoordinator, in directory: URL, sqlitePragmas: [String: String] = [:]
    ) throws -> NSPersistentStore {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var options: [AnyHashable: Any] = [
            NSMigratePersistentStoresAutomaticallyOption: true,
            NSInferMappingModelAutomaticallyOption: true,
        ]
        if !sqlitePragmas.isEmpty { options[NSSQLitePragmasOption] = sqlitePragmas }
        return try coordinator.addPersistentStore(type: .sqlite, at: storeURL(in: directory), options: options)
    }

    /// バックアップから外す印を、フォルダと中のファイルへ付ける（10.13）
    ///
    /// 付けられなくても投げない（保存は済んでいるので、commit の「投げたら何も反映されていない」を崩さないため。
    /// 次の保存でまた付け直す）。公式は、この印を保証ではないと書く
    static func excludeFromBackup(_ directory: URL) {
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var folder = directory
        try? folder.setResourceValues(values)
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files {
            var item = file
            try? item.setResourceValues(values)
        }
    }

    /// 置き場のファイルの大きさの合計（12.9）。開かずに、フォルダの中のファイルを足す（付属のファイルも含む）
    ///
    /// 大きさを読めないファイルは 0 として足す（目安のため）。フォルダが無ければ 0
    static func totalBytes(in directory: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .isRegularFileKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys))) ?? []
        return files.reduce(Int64(0)) { sum, file in
            let values = try? file.resourceValues(forKeys: keys)
            guard values?.isRegularFile == true else { return sum }
            return sum + Int64(values?.fileSize ?? 0)
        }
    }

    /// フォルダごと消す（無ければ何もしない）。置き場を調整役から外してから呼ぶ
    /// （開いたまま消すと、SQLite が「開いたまま消された」と記録する＝タスク 9.2 で測った）
    static func removeDirectory(_ directory: URL) throws {
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        try FileManager.default.removeItem(at: directory)
    }
}

// MARK: - エラーの種類を決める

/// Core Data・ファイルのエラーを本機能の種類に直す（中身は捨てる・14.3・14.6）
enum SkyAlbumRecordErrors {
    /// 開けなかったとき。本機能のエラーはそのまま、空き容量の不足なら storageFull（消去を勧めない）、ほかは storeUnreadable
    static func openError(for error: Error) -> SkyAlbumError {
        if let feature = error as? SkyAlbumError { return feature }
        return isOutOfSpace(error) ? .storageFull : .storeUnreadable
    }

    /// 保存できなかったとき。本機能のエラーはそのまま、空き容量の不足なら storageFull、ほかは saveFailed
    static func saveError(for error: Error) -> SkyAlbumError {
        if let feature = error as? SkyAlbumError { return feature }
        return isOutOfSpace(error) ? .storageFull : .saveFailed
    }

    /// エラーか、その奥のエラーのどこかに、空き容量の不足の印があるか
    ///
    /// 印は 3 つ：SQLite の「いっぱい」（SQLITE_FULL。Core Data はエラーの領域か userInfo の NSSQLiteErrorDomain に入れる）・
    /// ファイルの「空きが無い」（fileWriteOutOfSpace）・端末の仕組みの「空きが無い」（ENOSPC）。
    /// 奥のエラーは NSUnderlyingErrorKey・NSMultipleUnderlyingErrorsKey・NSDetailedErrorsKey をたどる（深さは 8 まで）
    static func isOutOfSpace(_ error: Error) -> Bool {
        isOutOfSpace(error as NSError, depth: 0)
    }

    private static func isOutOfSpace(_ error: NSError, depth: Int) -> Bool {
        guard depth < 8 else { return false }
        // SQLite の拡張の番号は、下の 8 ビットが元の番号
        if error.domain == NSSQLiteErrorDomain, error.code & 0xFF == Int(SQLITE_FULL) { return true }
        if let code = error.userInfo[NSSQLiteErrorDomain] as? Int, code & 0xFF == Int(SQLITE_FULL) { return true }
        if error.domain == NSCocoaErrorDomain, error.code == CocoaError.Code.fileWriteOutOfSpace.rawValue { return true }
        if error.domain == NSPOSIXErrorDomain, error.code == Int(ENOSPC) { return true }
        var children: [NSError] = []
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError { children.append(underlying) }
        if let multiple = error.userInfo[NSMultipleUnderlyingErrorsKey] as? [NSError] { children += multiple }
        if let detailed = error.userInfo[NSDetailedErrorsKey] as? [NSError] { children += detailed }
        return children.contains { isOutOfSpace($0, depth: depth + 1) }
    }
}

// MARK: - 本物の記録

/// 端末の記録の本物（Core Data・SQLite）
///
/// - 作るときは置き場を開かない。最初に使うとき、裏の文脈の列の中で開く（開けなくても消去は呼べる）
/// - 開けなければ何も書かずに投げる。失敗は覚えず、次に使うときにまた開いてみる（1 回の失敗で消去を勧め続けない）
/// - 書くのも読むのも消すのも、裏の文脈 1 つの列（perform）の中だけ。メインスレッドを使わない（10.16）
/// - 列は 1 つなので、commit と消去どうしが混ざらない（1 回分を当てて保存するまでが 1 つの処理）
/// - 行（NSManagedObject）は列の外へ出さず、列の中で値の型に直す
final class CoreDataSkyAlbumRecordStore: SkyAlbumRecordStoring {
    /// 置き場のフォルダ
    private let directory: URL
    /// SQLite の設定（本物は空）
    private let sqlitePragmas: [String: String]
    /// 調整役（置き場を足す・外す。置き場を持っていなければ、まだ開いていない）
    private let coordinator: NSPersistentStoreCoordinator
    /// 書き手と読み手の文脈（裏の列）
    private let context: NSManagedObjectContext

    /// 置き場を開かずに作る
    /// - Parameters:
    ///   - directory: 置き場のフォルダ（本物は SkyAlbumRecordFiles.defaultDirectory。テストは一時フォルダ）
    ///   - model: 既定は本物のモデル（テストでは属性を変えたモデルを渡して、移行を確かめる）
    ///   - sqlitePragmas: SQLite の設定（本物は渡さない。テストはページの数の上限を渡して、空き容量の不足を起こす）
    init(directory: URL, model: NSManagedObjectModel = SkyAlbumRecordModel.shared, sqlitePragmas: [String: String] = [:]) {
        self.directory = directory
        self.sqlitePragmas = sqlitePragmas
        coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
    }

    func loadState() async throws -> SkyAlbumStoreState {
        try await performOpened { context in try SkyAlbumRecordQuery.state(in: context) }
    }

    func records(_ filter: SkyRecordFilter) async throws -> [SkyPhotoRecord] {
        try await performOpened { context in try SkyAlbumRecordQuery.records(filter, in: context) }
    }

    func counts(omitting unreachable: Set<SkyPhotoID>) async throws -> SkyRecordCounts {
        // 全部の行を値の型に戻してから数える（1 行でも戻せなければ投げる＝records と同じ厳しさ）
        try await performOpened { context in
            try SkyRecordCounts(tallying: SkyAlbumRecordQuery.records(.all, in: context), omitting: unreachable)
        }
    }

    func commit(_ batch: SkyRecordBatch) async throws {
        let context = context
        let coordinator = coordinator
        let directory = directory
        let sqlitePragmas = sqlitePragmas
        try await context.perform {
            // 開けなければ、何も当てずに投げる（読めない記録を上書きしない）
            try Self.openIfNeeded(coordinator, directory: directory, sqlitePragmas: sqlitePragmas)
            do {
                try SkyAlbumRecordCommit.apply(batch, in: context)
                // 保存は 1 回だけ（SQLite の 1 つのまとまりになる・5.7）
                try context.save()
            } catch {
                // 当てかけの中身を捨てる（次の commit に混ぜない）
                context.rollback()
                throw SkyAlbumRecordErrors.saveError(for: error)
            }
            // 書いた行を文脈から手放す（数万枚でもメモリに溜めない）
            context.reset()
            // 保存のたびに付け直す（10.13）
            SkyAlbumRecordFiles.excludeFromBackup(directory)
        }
    }

    func eraseAll() async throws {
        let context = context
        let coordinator = coordinator
        let directory = directory
        try await context.perform {
            // 置き場を外してから消す（開いたまま消すと、SQLite が「開いたまま消された」と記録する）
            context.reset()
            for store in coordinator.persistentStores {
                do {
                    try coordinator.remove(store)
                } catch {
                    // 外せないまま消すと壊れるので、消さずに止める
                    throw SkyAlbumError.saveFailed
                }
            }
            do {
                try SkyAlbumRecordFiles.removeDirectory(directory)
            } catch {
                throw SkyAlbumError.saveFailed
            }
        }
    }

    func storageBytes() async -> Int64 {
        let directory = directory
        // 開かずに数える。列の中で数えるのは、保存の途中のファイルを数えないため
        return await context.perform { SkyAlbumRecordFiles.totalBytes(in: directory) }
    }

    func storeExists() async -> Bool {
        let directory = directory
        // 開かずに、フォルダがあるかだけを見る（主のファイルが無く付属のファイルだけ残る形も「ある」＝開いて読めない記録にする）。
        // 列の中で見るのは、消去の途中を見ないため
        return await context.perform { FileManager.default.fileExists(atPath: directory.path) }
    }

    /// 置き場を外す（消さない）。次に使うときにまた開く
    func close() async {
        let context = context
        let coordinator = coordinator
        await context.perform {
            context.reset()
            for store in coordinator.persistentStores {
                try? coordinator.remove(store)
            }
        }
    }

    /// まだ開いていなければ開く（文脈の列の中で呼ぶ）
    /// - Throws: 開く前の形の確かめに掛かれば storeUnreadable。開けなければ、空き容量の不足は storageFull、ほかは storeUnreadable
    static func openIfNeeded(_ coordinator: NSPersistentStoreCoordinator, directory: URL, sqlitePragmas: [String: String]) throws {
        guard coordinator.persistentStores.isEmpty else { return }
        try SkyAlbumRecordFiles.checkBeforeOpening(directory)
        do {
            try SkyAlbumRecordFiles.addStore(to: coordinator, in: directory, sqlitePragmas: sqlitePragmas)
        } catch {
            throw SkyAlbumRecordErrors.openError(for: error)
        }
        SkyAlbumRecordFiles.excludeFromBackup(directory)
    }

    /// 開いてから、文脈の列の中で読む。読んだ行は値の型に直してから手放す（文脈に溜めない）
    private func performOpened<T>(_ body: @escaping @Sendable (NSManagedObjectContext) throws -> T) async throws -> T {
        let context = context
        let coordinator = coordinator
        let directory = directory
        let sqlitePragmas = sqlitePragmas
        return try await context.perform {
            try Self.openIfNeeded(coordinator, directory: directory, sqlitePragmas: sqlitePragmas)
            defer { context.reset() }
            return try body(context)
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
        // nil も書く（また取れた写真の時刻を外すため）
        row.setValue(record.deletionNoticedAt, forKey: Key.deletionNoticedAt)
        // nil も書く（日時の無い画像で判定し直した写真に、前の日時を残さないため）
        row.setValue(record.judgedModificationDate, forKey: Key.judgedModificationDate)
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
            updatedAt: updatedAt,
            // 無ければ「時刻なし」（属性が無い頃の記録も、移した後はここが nil になる）
            deletionNoticedAt: row.value(forKey: Key.deletionNoticedAt) as? Date,
            // 無ければ「比べられない」（属性が無い頃の記録も、移した後はここが nil になる）
            judgedModificationDate: row.value(forKey: Key.judgedModificationDate) as? Date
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
        row.setValue(state.lastSeenAuthorization?.rawValue, forKey: Key.lastSeenAuthorization)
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
        // 最後に読んだ許可の状態：無ければ nil（まだ読んでいない）。知らない文字列は nil にせず読めない記録にする
        // （nil にすると「基準なし」として書き直され、黙って基準が消えるため）
        let lastSeenAuthorization: SkyLibraryAuthorization?
        if let rawAuthorization = row.value(forKey: Key.lastSeenAuthorization) as? String {
            guard let authorization = SkyLibraryAuthorization(rawValue: rawAuthorization) else {
                throw SkyAlbumError.storeUnreadable
            }
            lastSeenAuthorization = authorization
        } else {
            lastSeenAuthorization = nil
        }
        return try SkyAlbumStoreState(
            settings: SkyAlbumSettings(isEnabled: isEnabled, isAutoAddEnabled: isAutoAddEnabled),
            albumID: (row.value(forKey: Key.albumID) as? String).map(SkyAlbumID.init(rawValue:)),
            changeToken: (row.value(forKey: Key.changeToken) as? Data).map(SkyChangeToken.init(archived:)),
            pendingSelfWrites: decodeWindows(windowsData),
            initialScanCompleted: initialScanCompleted,
            lastSeenAuthorization: lastSeenAuthorization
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
