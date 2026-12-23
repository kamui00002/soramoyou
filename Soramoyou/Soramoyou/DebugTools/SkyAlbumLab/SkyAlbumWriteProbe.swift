//
//  SkyAlbumWriteProbe.swift
//  Soramoyou
//
//  空写真の自動アルバム（段階0）の書き込みの試作 ⭐️
//  （Kiro sky-photo-auto-album タスク 3・要件 1.20〜1.25・未決事項の 2 と 13）
//
//  - 試作の素材の写真（開発者が写真アプリの素材用アルバムに入れた写真）だけを使い、専用アルバムを
//    作る → 足す → 外す → 同じ写真を 2 回足す → （開発者が写真アプリでお気に入りを切り替える）→ 片付ける。
//    写真そのものは作らない・編集しない・消さない（写真の変更の要求はどこにも書かない）
//  - 1 つの操作＝1 回の performChanges。作成と追加を 1 回にまとめると、確認の表示と変更履歴を
//    どの操作のものか分けられないため
//  - 操作ごとに、書く直前と直後の変更履歴の印・素材の編集日時とお気に入り・アルバムの中身
//    （件数と異なる写真の数）を取り直し、直前の印からと直後の印からの変更履歴を読む（設計の「書き込みの窓」）
//  - 印の等しさは決め打ちしない（ヘッダーには NSCopying と NSSecureCoding しか書かれていない）。
//    固めた Data の一致と isEqual の一致を両方残し、「直前から」と「直後から」の件数の差でも見分けられるようにする
//  - OS の確認の表示が出たかは、コードからは分からないので、開発者が画面で見て付ける（1.22）
//  - アルバムを消すのは、この回に作ったアルバムだけ（作ったときの識別子・メモリの上だけ）。名前では消さない。
//    同じ名前のアルバムが既にあれば作らずに止める（アプリが途中で落ちたら、写真アプリで手で消す）
//  - 結果のファイルに残すのは件数・真偽・エラーの番号・所要時間だけ。識別子・アルバムの名前・日時の値は
//    残さない（結果の型がそもそも持たない）
//  - 許可の門：どの口も呼ばれるたびに許可を読み直し、全写真の許可でなければ PhotoKit を呼ばない。
//    許可を求める口はここに置かない（PoC の画面にある既存のボタンを使う）
//  - ネットワークを使わない。ファイル全体を DEBUG だけにする（App Store に出す版には入らない）
//

#if DEBUG
    import Foundation
    import Photos

    // MARK: - 設定

    /// 書き込みの試作の設定（1.20）
    struct SkyLabWriteProbeConfiguration: Sendable {
        /// 開発者が写真アプリに作り、試作の素材の写真だけを入れるアルバムの名前
        var materialAlbumTitle: String
        /// 試作が作る専用アルバムの名前（同じ名前のアルバムが既にあれば作らない）
        var probeAlbumTitle: String
        /// 素材の枚数の上限。これより多いときは、違うアルバムを掴んだとみなして止める
        var maximumMaterialCount: Int

        static let `default` = SkyLabWriteProbeConfiguration(
            materialAlbumTitle: "書き込みの試作・素材",
            probeAlbumTitle: "書き込みの試作・作ったアルバム",
            maximumMaterialCount: 3
        )
    }

    // MARK: - 識別子と印（中身を出さない）

    /// アルバムの識別子（PHAssetCollection.localIdentifier）。description・debugDescription・dump に中身を出さない
    struct SkyLabAlbumID: Hashable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
        let rawValue: String

        var description: String { "SkyLabAlbumID(<redacted>)" }
        var debugDescription: String { "SkyLabAlbumID(<redacted>)" }
        var customMirror: Mirror {
            Mirror(self, children: [Mirror.Child](), displayStyle: .struct)
        }
    }

    /// 変更履歴の印（PHPersistentChangeToken を NSSecureCoding で固めた Data）。中身を出さない。
    /// Data が同じなら同じ印とみなせるかは分からないので、isEqual での比べは backend に頼む
    struct SkyLabHistoryToken: Hashable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
        let archived: Data

        var description: String { "SkyLabHistoryToken(<redacted>)" }
        var debugDescription: String { "SkyLabHistoryToken(<redacted>)" }
        var customMirror: Mirror {
            Mirror(self, children: [Mirror.Child](), displayStyle: .struct)
        }
    }

    // MARK: - 変更履歴（メモリの上だけ）

    /// 1 つの変更の中の、ある種類のオブジェクトの増減
    struct SkyLabChangeSets<ID: Hashable & Sendable>: Equatable, Sendable {
        var inserted: Set<ID> = []
        var updated: Set<ID> = []
        var deleted: Set<ID> = []
    }

    /// 変更履歴の 1 件。changeDetails(for:) が取れなかった種類は nil
    struct SkyLabHistoryEntry: Equatable, Sendable {
        let token: SkyLabHistoryToken
        let assets: SkyLabChangeSets<SkyPhotoID>?
        let albums: SkyLabChangeSets<SkyLabAlbumID>?
    }

    /// 変更履歴を読めなかった理由（PHPhotosError の番号の写し）
    enum SkyLabHistoryFailure: Codable, Equatable, Sendable {
        /// 印が履歴より古い（3105）
        case tokenExpired
        /// 変更の詳細が無い（3210）
        case detailsUnavailable
        /// 固めた印を戻せない
        case tokenUnreadable
        case other(code: Int)
    }

    /// 印から読んだ変更履歴
    enum SkyLabHistoryRead: Equatable, Sendable {
        case entries([SkyLabHistoryEntry])
        case failed(SkyLabHistoryFailure)
    }

    // MARK: - 写真・アルバム・ライブラリの様子

    /// 素材の写真 1 枚の、操作の前か後の様子（メモリの上だけ・結果のファイルに書かない）
    struct SkyLabAssetState: Equatable, Sendable {
        let modificationDate: Date?
        let isFavorite: Bool
    }

    /// アルバムの中身の数（取り直したフェッチから数える）
    struct SkyLabAlbumCounts: Codable, Equatable, Sendable {
        /// フェッチの件数（同じ写真が重なって入っていれば、その分だけ多い）
        let count: Int
        /// 異なる写真の数
        let distinctCount: Int
        /// 素材のうち、入っている写真の数
        let materialsPresent: Int
    }

    /// アルバムを読んだ結果
    enum SkyLabAlbumReading: Codable, Equatable, Sendable {
        /// まだ作っていない
        case notApplicable
        /// ライブラリに無い（片付けの後はこれが期待）
        case missing
        case present(SkyLabAlbumCounts)
    }

    /// 写真ライブラリ全体の数（始めと片付けの後で比べる・1.20・1.25）
    struct SkyLabLibraryTotals: Codable, Equatable, Sendable {
        let assetCount: Int
        let albumCount: Int
    }

    // MARK: - 手順

    /// 試作の手。決まった順にしか進めない
    enum SkyLabWriteStep: String, Codable, CaseIterable, Sendable {
        /// 専用アルバムを作る
        case create
        /// 素材を足す
        case add
        /// 素材を外す
        case remove
        /// もう一度足す（1 回目）
        case addAgainFirst
        /// 同じ写真をもう一度足す（2 回目・重なるかの確かめ・1.24）
        case addAgainSecond
        /// 開発者が写真アプリでお気に入りを切り替える（前後の印だけ取る・未決事項の 13）
        case favorite
        /// 作ったアルバムを消す（1.25）
        case cleanup

        /// 決まった順（tasks.md のタスク 3 の並び）
        static let order: [SkyLabWriteStep] = [.create, .add, .remove, .addAgainFirst, .addAgainSecond, .favorite, .cleanup]

        /// 済んだ手の並びから次の手を決める。済んだ並びが決まった順の頭と違うときと、全部済んだときは nil
        static func next(after done: [SkyLabWriteStep]) -> SkyLabWriteStep? {
            guard done.count < order.count, Array(order.prefix(done.count)) == done else { return nil }
            return order[done.count]
        }
    }

    /// OS の確認の表示（開発者が画面で見て付ける）
    enum SkyLabConfirmationMark: String, Codable, CaseIterable, Sendable {
        case notRecorded
        case shown
        case notShown
    }

    // MARK: - 失敗

    /// 試作の失敗。識別子もアルバムの名前も持たせない
    enum SkyLabWriteError: Error, Equatable, Sendable {
        case permissionInsufficient(SkyLibraryAuthorization)
        case materialAlbumNotFound
        case materialAlbumAmbiguous(count: Int)
        case materialCountOutOfRange(count: Int)
        /// 素材の写真がライブラリに見つからない
        case materialMissing
        case probeAlbumAlreadyExists(count: Int)
        case notPrepared
        case stepOutOfOrder(expected: SkyLabWriteStep?)
        /// 作ったアルバムが無い（まだ作っていない・消えた）
        case albumMissing
        /// アルバムがその変更を許さない（canPerform が false・変更の要求が作れない）
        case editNotAllowed
        /// 作ったのに識別子が取れない
        case createdAlbumUnknown
        /// PhotoKit の失敗（PHPhotosErrorDomain なら isPhotosDomain が true）
        case photoKit(isPhotosDomain: Bool, code: Int)

        /// 結果のファイルに書く短い文字列（識別子・名前を含まない）
        var recordCode: String {
            switch self {
            case let .permissionInsufficient(state): "permission-\(state.rawValue)"
            case .materialAlbumNotFound: "material-album-not-found"
            case let .materialAlbumAmbiguous(count): "material-album-ambiguous-\(count)"
            case let .materialCountOutOfRange(count): "material-count-out-of-range-\(count)"
            case .materialMissing: "material-missing"
            case let .probeAlbumAlreadyExists(count): "probe-album-already-exists-\(count)"
            case .notPrepared: "not-prepared"
            case let .stepOutOfOrder(expected): "step-out-of-order-\(expected?.rawValue ?? "none")"
            case .albumMissing: "album-missing"
            case .editNotAllowed: "edit-not-allowed"
            case .createdAlbumUnknown: "created-album-unknown"
            case let .photoKit(isPhotosDomain, code): isPhotosDomain ? "photos-\(code)" : "other-domain-\(code)"
            }
        }
    }

    // MARK: - 結果（結果のファイルに書く・識別子・名前・日時の値を持たない）

    /// 変更履歴を 1 回読んだ記録
    struct SkyLabHistoryObservation: Codable, Equatable, Sendable {
        /// 操作の終わりから読むまでの秒数
        let secondsAfterOperation: Double
        /// 直前の印から読めなかった理由（読めたら nil。nil でないときは下の数は 0）
        let failure: SkyLabHistoryFailure?
        /// 直前の印から読んだ変更の件数
        let changesSinceBefore: Int
        /// 直後の印から読んだ変更の件数（読めなければ nil で、理由は failureSinceAfter）
        let changesSinceAfter: Int?
        let failureSinceAfter: SkyLabHistoryFailure?
        /// changeDetails(for:) が取れなかった変更の件数（写真の側・アルバムの側）
        let assetDetailsUnavailable: Int
        let albumDetailsUnavailable: Int
        /// 素材が「足された」「更新」「消えた」に出た変更の件数
        let materialInsertedChanges: Int
        let materialUpdatedChanges: Int
        let materialDeletedChanges: Int
        /// 素材以外の写真で、どれかの変更に出た写真の数（異なる写真の数。OS や同期の変更が混ざりうる）
        let otherAssetsChanged: Int
        /// 作ったアルバムが「足された」「更新」「消えた」に出た変更の件数（履歴を読めていることの陽性対照）
        let probeAlbumInsertedChanges: Int
        let probeAlbumUpdatedChanges: Int
        let probeAlbumDeletedChanges: Int
        /// ほかのアルバムで、どれかの変更に出たアルバムの数
        let otherAlbumsChanged: Int
        /// 直前の印からの列の中で、直後の印と一致した最初の位置（0 始まり）。Data の一致と isEqual の一致
        let afterTokenIndexByData: Int?
        let afterTokenIndexByObject: Int?
        /// isEqual で比べられなかった件数（印を戻せない）
        let objectComparisonUnavailable: Int
    }

    /// 1 つの操作の記録
    struct SkyLabWriteObservation: Codable, Equatable, Sendable {
        let step: SkyLabWriteStep
        let succeeded: Bool
        /// 失敗したときの短い文字列（SkyLabWriteError.recordCode）
        let failure: String?
        /// OS の確認の表示（開発者が画面で付ける）
        var confirmation: SkyLabConfirmationMark
        /// 操作（performChanges）の所要時間。お気に入りの手は nil
        let operationMilliseconds: Double?
        let materialCount: Int
        /// 素材のうち、編集日時が変わった数・お気に入りが変わった数（前か後を読めなかった写真は数えない）
        let modificationDateChanged: Int
        let favoriteChanged: Int
        /// 前か後を読めなかった素材の数
        let assetStateUnreadable: Int
        let albumBefore: SkyLabAlbumReading
        let albumAfter: SkyLabAlbumReading
        /// 直前の印と直後の印が同じか（Data の一致・isEqual の一致。比べられなければ nil）
        let beforeAndAfterTokensEqualByData: Bool
        let beforeAndAfterTokensEqualByObject: Bool?
        /// 操作の直後に読んだ変更履歴
        let historyRightAfter: SkyLabHistoryObservation
        /// 時間を置いて読み直した変更履歴（読み直したときだけ）
        var historyLater: SkyLabHistoryObservation?
    }

    /// 準備の結果
    struct SkyLabWritePreparation: Equatable, Sendable {
        let materialCount: Int
        let totalsAtStart: SkyLabLibraryTotals
    }

    /// 1 回分の結果（結果のファイルに書く）
    struct SkyLabWriteProbeResult: Codable, Equatable, Sendable {
        let device: SkyLabPoCDeviceInfo
        /// 試作を始めた日時（撮影日時ではない）
        let startedAt: Date
        var materialCount: Int?
        var totalsAtStart: SkyLabLibraryTotals?
        var totalsAfterCleanup: SkyLabLibraryTotals?
        var observations: [SkyLabWriteObservation]
        var notes: [String]
    }

    // MARK: - 集計（入出力を持たない・テストする）

    enum SkyLabWriteAnalysis {
        /// 始めてよいかを決める。素材は 1 枚以上・上限以下、同じ名前のアルバムは 0 個
        static func preflight(materialCount: Int, existingProbeAlbums: Int, maximumMaterialCount: Int) -> SkyLabWriteError? {
            if existingProbeAlbums > 0 { return .probeAlbumAlreadyExists(count: existingProbeAlbums) }
            if materialCount < 1 || materialCount > maximumMaterialCount {
                return .materialCountOutOfRange(count: materialCount)
            }
            return nil
        }

        /// 素材ごとに前と後を比べる。前か後が無い写真は unreadable に数え、変わった数には入れない
        static func stateChanges(
            materials: [SkyPhotoID],
            before: [SkyPhotoID: SkyLabAssetState],
            after: [SkyPhotoID: SkyLabAssetState]
        ) -> (modificationDateChanged: Int, favoriteChanged: Int, unreadable: Int) {
            var dateChanged = 0
            var favoriteChanged = 0
            var unreadable = 0
            for id in materials {
                guard let old = before[id], let new = after[id] else {
                    unreadable += 1
                    continue
                }
                if old.modificationDate != new.modificationDate { dateChanged += 1 }
                if old.isFavorite != new.isFavorite { favoriteChanged += 1 }
            }
            return (dateChanged, favoriteChanged, unreadable)
        }

        /// 取り直したアルバムの中身から数える（重なりは件数と異なる写真の数の差に出る）
        static func albumCounts(members: [SkyPhotoID], materials: Set<SkyPhotoID>) -> SkyLabAlbumCounts {
            let distinct = Set(members)
            return SkyLabAlbumCounts(
                count: members.count,
                distinctCount: distinct.count,
                materialsPresent: distinct.intersection(materials).count
            )
        }

        /// 変更履歴を集計する。
        /// - objectMatches: sinceBefore の各件の印が、直後の印と isEqual で一致したか（比べられなければ nil）。
        ///   sinceBefore が読めなかったときは空
        static func historyObservation(
            sinceBefore: SkyLabHistoryRead,
            sinceAfter: SkyLabHistoryRead,
            afterToken: SkyLabHistoryToken,
            objectMatches: [Bool?],
            materials: Set<SkyPhotoID>,
            probeAlbum: SkyLabAlbumID?,
            secondsAfterOperation: Double
        ) -> SkyLabHistoryObservation {
            let afterCount: Int?
            let afterFailure: SkyLabHistoryFailure?
            switch sinceAfter {
            case let .entries(entries):
                afterCount = entries.count
                afterFailure = nil
            case let .failed(failure):
                afterCount = nil
                afterFailure = failure
            }

            guard case let .entries(entries) = sinceBefore else {
                let failure: SkyLabHistoryFailure = if case let .failed(reason) = sinceBefore { reason } else { .other(code: 0) }
                return SkyLabHistoryObservation(
                    secondsAfterOperation: secondsAfterOperation,
                    failure: failure,
                    changesSinceBefore: 0,
                    changesSinceAfter: afterCount,
                    failureSinceAfter: afterFailure,
                    assetDetailsUnavailable: 0,
                    albumDetailsUnavailable: 0,
                    materialInsertedChanges: 0,
                    materialUpdatedChanges: 0,
                    materialDeletedChanges: 0,
                    otherAssetsChanged: 0,
                    probeAlbumInsertedChanges: 0,
                    probeAlbumUpdatedChanges: 0,
                    probeAlbumDeletedChanges: 0,
                    otherAlbumsChanged: 0,
                    afterTokenIndexByData: nil,
                    afterTokenIndexByObject: nil,
                    objectComparisonUnavailable: 0
                )
            }

            var assetUnavailable = 0
            var albumUnavailable = 0
            var materialInserted = 0
            var materialUpdated = 0
            var materialDeleted = 0
            var otherAssets: Set<SkyPhotoID> = []
            var probeInserted = 0
            var probeUpdated = 0
            var probeDeleted = 0
            var otherAlbums: Set<SkyLabAlbumID> = []

            for entry in entries {
                if let assets = entry.assets {
                    if !assets.inserted.isDisjoint(with: materials) { materialInserted += 1 }
                    if !assets.updated.isDisjoint(with: materials) { materialUpdated += 1 }
                    if !assets.deleted.isDisjoint(with: materials) { materialDeleted += 1 }
                    otherAssets.formUnion(assets.inserted.union(assets.updated).union(assets.deleted).subtracting(materials))
                } else {
                    assetUnavailable += 1
                }
                if let albums = entry.albums {
                    if let probe = probeAlbum {
                        if albums.inserted.contains(probe) { probeInserted += 1 }
                        if albums.updated.contains(probe) { probeUpdated += 1 }
                        if albums.deleted.contains(probe) { probeDeleted += 1 }
                    }
                    var others = albums.inserted.union(albums.updated).union(albums.deleted)
                    if let probe = probeAlbum { others.remove(probe) }
                    otherAlbums.formUnion(others)
                } else {
                    albumUnavailable += 1
                }
            }

            return SkyLabHistoryObservation(
                secondsAfterOperation: secondsAfterOperation,
                failure: nil,
                changesSinceBefore: entries.count,
                changesSinceAfter: afterCount,
                failureSinceAfter: afterFailure,
                assetDetailsUnavailable: assetUnavailable,
                albumDetailsUnavailable: albumUnavailable,
                materialInsertedChanges: materialInserted,
                materialUpdatedChanges: materialUpdated,
                materialDeletedChanges: materialDeleted,
                otherAssetsChanged: otherAssets.count,
                probeAlbumInsertedChanges: probeInserted,
                probeAlbumUpdatedChanges: probeUpdated,
                probeAlbumDeletedChanges: probeDeleted,
                otherAlbumsChanged: otherAlbums.count,
                afterTokenIndexByData: entries.firstIndex { $0.token == afterToken },
                afterTokenIndexByObject: objectMatches.firstIndex { $0 == true },
                objectComparisonUnavailable: objectMatches.filter { $0 == nil }.count
            )
        }

        /// 失敗を結果のファイルに書く短い文字列にする（試作の失敗でなければ NSError の番号だけ）
        static func failureRecord(_ error: Error) -> String {
            if let labError = error as? SkyLabWriteError { return labError.recordCode }
            let ns = error as NSError
            return ns.domain == PHPhotosErrorDomain ? "photos-\(ns.code)" : "unexpected-\(ns.code)"
        }
    }

    // MARK: - PhotoKit の口

    /// 書き込みの試作が使う口。テストでは偽物に替える。
    /// アルバムの作成・写真の追加と外し・アルバムの削除を持つ。写真の作成・編集・削除は持たない
    protocol SkyLabWriteBackend: Sendable {
        /// 素材用アルバム（名前が一致する通常のアルバムが 1 つだけ）の中の写真
        func materialIDs(inAlbumTitled title: String) async throws -> [SkyPhotoID]
        /// 名前が一致する通常のアルバムの数
        func albumCount(titled title: String) async throws -> Int
        func libraryTotals() async throws -> SkyLabLibraryTotals
        /// 写真を取り直して様子を読む（見つからない写真は含めない）
        func assetStates(for ids: [SkyPhotoID]) async throws -> [SkyPhotoID: SkyLabAssetState]
        /// アルバムを取り直し、中の写真を並びのまま返す（重なりがあればそのまま）。アルバムが無ければ nil
        func albumMembers(_ album: SkyLabAlbumID) async throws -> [SkyPhotoID]?
        func currentToken() async throws -> SkyLabHistoryToken
        func changes(since token: SkyLabHistoryToken) async throws -> SkyLabHistoryRead
        /// 2 つの印を戻して isEqual で比べる。戻せなければ nil
        func tokensEqualAsObjects(_ lhs: SkyLabHistoryToken, _ rhs: SkyLabHistoryToken) async throws -> Bool?
        /// 1 回の performChanges でアルバムを作る
        func createAlbum(titled title: String) async throws -> SkyLabAlbumID
        /// 1 回の performChanges で写真を足す
        func add(_ ids: [SkyPhotoID], to album: SkyLabAlbumID) async throws
        /// 1 回の performChanges で写真を外す（写真は消さない）
        func remove(_ ids: [SkyPhotoID], from album: SkyLabAlbumID) async throws
        /// 1 回の performChanges でアルバムを消す（中の写真は消さない）
        func deleteAlbum(_ album: SkyLabAlbumID) async throws
    }

    /// 許可の門。呼ばれるたびに許可を読み、authorized 以外なら backend を呼ばずに止める（覚えておかない）
    struct SkyLabGatedWriteBackend: SkyLabWriteBackend {
        private let authorization: @Sendable () -> SkyLibraryAuthorization
        private let backend: SkyLabWriteBackend

        init(authorization: @escaping @Sendable () -> SkyLibraryAuthorization, backend: SkyLabWriteBackend) {
            self.authorization = authorization
            self.backend = backend
        }

        /// 本物の組み立て。許可は OS の画面を出さずに読むだけ
        static func live() -> SkyLabGatedWriteBackend {
            SkyLabGatedWriteBackend(
                authorization: { SkyLibraryAuthorization(PHPhotoLibrary.authorizationStatus(for: .readWrite)) },
                backend: PhotoKitWriteLabBackend()
            )
        }

        private func requireFullAccess() throws {
            let state = authorization()
            guard state == .authorized else { throw SkyLabWriteError.permissionInsufficient(state) }
        }

        func materialIDs(inAlbumTitled title: String) async throws -> [SkyPhotoID] {
            try requireFullAccess()
            return try await backend.materialIDs(inAlbumTitled: title)
        }

        func albumCount(titled title: String) async throws -> Int {
            try requireFullAccess()
            return try await backend.albumCount(titled: title)
        }

        func libraryTotals() async throws -> SkyLabLibraryTotals {
            try requireFullAccess()
            return try await backend.libraryTotals()
        }

        func assetStates(for ids: [SkyPhotoID]) async throws -> [SkyPhotoID: SkyLabAssetState] {
            try requireFullAccess()
            return try await backend.assetStates(for: ids)
        }

        func albumMembers(_ album: SkyLabAlbumID) async throws -> [SkyPhotoID]? {
            try requireFullAccess()
            return try await backend.albumMembers(album)
        }

        func currentToken() async throws -> SkyLabHistoryToken {
            try requireFullAccess()
            return try await backend.currentToken()
        }

        func changes(since token: SkyLabHistoryToken) async throws -> SkyLabHistoryRead {
            try requireFullAccess()
            return try await backend.changes(since: token)
        }

        func tokensEqualAsObjects(_ lhs: SkyLabHistoryToken, _ rhs: SkyLabHistoryToken) async throws -> Bool? {
            try requireFullAccess()
            return try await backend.tokensEqualAsObjects(lhs, rhs)
        }

        func createAlbum(titled title: String) async throws -> SkyLabAlbumID {
            try requireFullAccess()
            return try await backend.createAlbum(titled: title)
        }

        func add(_ ids: [SkyPhotoID], to album: SkyLabAlbumID) async throws {
            try requireFullAccess()
            try await backend.add(ids, to: album)
        }

        func remove(_ ids: [SkyPhotoID], from album: SkyLabAlbumID) async throws {
            try requireFullAccess()
            try await backend.remove(ids, from: album)
        }

        func deleteAlbum(_ album: SkyLabAlbumID) async throws {
            try requireFullAccess()
            try await backend.deleteAlbum(album)
        }
    }

    // MARK: - 試作の流れ

    /// 1 回分の書き込みの試作。決まった順にしか進めず、消してよいのはこの回に作ったアルバムだけ
    actor SkyLabWriteProbeSession {
        /// 操作の前か後の様子（メモリの上だけ）
        private struct Snapshot {
            let token: SkyLabHistoryToken
            let states: [SkyPhotoID: SkyLabAssetState]
            let album: SkyLabAlbumReading
        }

        /// 最後の手の印（時間を置いた読み直しに使う）
        private struct LastStep {
            let before: SkyLabHistoryToken
            let after: SkyLabHistoryToken
            let endedAt: Date
        }

        private let backend: SkyLabWriteBackend
        private let configuration: SkyLabWriteProbeConfiguration
        private let now: @Sendable () -> Date

        private var materials: [SkyPhotoID] = []
        private var prepared = false
        /// この回に作ったアルバム（消してよいのはこれだけ・メモリの上だけ）。片付けの後も持ち続け、無いことを読む
        private var createdAlbum: SkyLabAlbumID?
        private(set) var done: [SkyLabWriteStep] = []
        private var favoriteBefore: Snapshot?
        private var lastStep: LastStep?

        init(backend: SkyLabWriteBackend, configuration: SkyLabWriteProbeConfiguration, now: @escaping @Sendable () -> Date) {
            self.backend = backend
            self.configuration = configuration
            self.now = now
        }

        /// 本物の組み立て（許可の門つき）
        static func live(configuration: SkyLabWriteProbeConfiguration = .default) -> SkyLabWriteProbeSession {
            SkyLabWriteProbeSession(backend: SkyLabGatedWriteBackend.live(), configuration: configuration, now: { Date() })
        }

        var nextStep: SkyLabWriteStep? {
            prepared ? SkyLabWriteStep.next(after: done) : nil
        }

        /// 素材を読み、同じ名前のアルバムが無いことを確かめ、始めの数を読む。1 回だけ
        func prepare() async throws -> SkyLabWritePreparation {
            guard !prepared else { throw SkyLabWriteError.stepOutOfOrder(expected: nextStep) }
            let ids = try await backend.materialIDs(inAlbumTitled: configuration.materialAlbumTitle)
            let existing = try await backend.albumCount(titled: configuration.probeAlbumTitle)
            if let problem = SkyLabWriteAnalysis.preflight(
                materialCount: ids.count,
                existingProbeAlbums: existing,
                maximumMaterialCount: configuration.maximumMaterialCount
            ) {
                throw problem
            }
            let totals = try await backend.libraryTotals()
            materials = ids
            prepared = true
            return SkyLabWritePreparation(materialCount: ids.count, totalsAtStart: totals)
        }

        /// お気に入りの手のほかを 1 つ進める。操作が失敗しても記録は返し、その手は済んだことにしない（やり直せる）。
        /// 前後の様子を読めないとき（許可が途中で変わったなど）は throw する
        func perform(_ step: SkyLabWriteStep) async throws -> SkyLabWriteObservation {
            guard prepared else { throw SkyLabWriteError.notPrepared }
            guard step != .favorite, step == nextStep else { throw SkyLabWriteError.stepOutOfOrder(expected: nextStep) }

            // 印は操作にいちばん近い所で取る（前は最後に、後は最初に）
            let before = try await snapshot(tokenFirst: false)
            let started = now()
            var failure: String?
            do {
                try await operate(step)
            } catch {
                failure = SkyLabWriteAnalysis.failureRecord(error)
            }
            let ended = now()
            let after = try await snapshot(tokenFirst: true)

            if failure == nil { done.append(step) }
            return try await observation(
                step: step,
                failure: failure,
                operationMilliseconds: ended.timeIntervalSince(started) * 1000,
                before: before,
                after: after,
                endedAt: ended
            )
        }

        /// お気に入りの手の前の印を取る。この後、開発者が写真アプリで素材のお気に入りを切り替えて戻る
        func beginFavorite() async throws {
            guard prepared else { throw SkyLabWriteError.notPrepared }
            guard nextStep == .favorite else { throw SkyLabWriteError.stepOutOfOrder(expected: nextStep) }
            favoriteBefore = try await snapshot(tokenFirst: false)
        }

        /// お気に入りの手の後の印を取り、記録を返す
        func finishFavorite() async throws -> SkyLabWriteObservation {
            guard nextStep == .favorite, let before = favoriteBefore else {
                throw SkyLabWriteError.stepOutOfOrder(expected: nextStep)
            }
            let ended = now()
            let after = try await snapshot(tokenFirst: true)
            favoriteBefore = nil
            done.append(.favorite)
            return try await observation(
                step: .favorite,
                failure: nil,
                operationMilliseconds: nil,
                before: before,
                after: after,
                endedAt: ended
            )
        }

        /// 最後の手の変更履歴を、同じ直前の印から読み直す（完了の直後に履歴へ出ているかは文書に無いため）
        func rereadLastHistory() async throws -> SkyLabHistoryObservation {
            guard let last = lastStep else { throw SkyLabWriteError.stepOutOfOrder(expected: nextStep) }
            return try await readHistory(before: last.before, after: last.after, endedAt: last.endedAt)
        }

        /// ライブラリ全体の数（片付けの後に読む）
        func totals() async throws -> SkyLabLibraryTotals {
            try await backend.libraryTotals()
        }

        // MARK: 中身

        private func operate(_ step: SkyLabWriteStep) async throws {
            switch step {
            case .create:
                guard createdAlbum == nil else { throw SkyLabWriteError.stepOutOfOrder(expected: nextStep) }
                // 準備の後に同じ名前のアルバムが作られていないかを、作る直前にもう一度見る
                let existing = try await backend.albumCount(titled: configuration.probeAlbumTitle)
                if existing > 0 { throw SkyLabWriteError.probeAlbumAlreadyExists(count: existing) }
                createdAlbum = try await backend.createAlbum(titled: configuration.probeAlbumTitle)
            case .add, .addAgainFirst, .addAgainSecond:
                guard let album = createdAlbum else { throw SkyLabWriteError.albumMissing }
                try await backend.add(materials, to: album)
            case .remove:
                guard let album = createdAlbum else { throw SkyLabWriteError.albumMissing }
                try await backend.remove(materials, from: album)
            case .cleanup:
                // 消すのは、この回に作ったアルバムだけ（名前では探さない）
                guard let album = createdAlbum else { throw SkyLabWriteError.albumMissing }
                try await backend.deleteAlbum(album)
            case .favorite:
                throw SkyLabWriteError.stepOutOfOrder(expected: nextStep)
            }
        }

        private func snapshot(tokenFirst: Bool) async throws -> Snapshot {
            var token: SkyLabHistoryToken?
            if tokenFirst { token = try await backend.currentToken() }
            let states = try await backend.assetStates(for: materials)
            let album: SkyLabAlbumReading = if let created = createdAlbum {
                if let members = try await backend.albumMembers(created) {
                    .present(SkyLabWriteAnalysis.albumCounts(members: members, materials: Set(materials)))
                } else {
                    .missing
                }
            } else {
                .notApplicable
            }
            let finalToken: SkyLabHistoryToken = if let token { token } else { try await backend.currentToken() }
            return Snapshot(token: finalToken, states: states, album: album)
        }

        private func observation(
            step: SkyLabWriteStep,
            failure: String?,
            operationMilliseconds: Double?,
            before: Snapshot,
            after: Snapshot,
            endedAt: Date
        ) async throws -> SkyLabWriteObservation {
            let history = try await readHistory(before: before.token, after: after.token, endedAt: endedAt)
            lastStep = LastStep(before: before.token, after: after.token, endedAt: endedAt)
            let changes = SkyLabWriteAnalysis.stateChanges(materials: materials, before: before.states, after: after.states)
            let equalByObject = try await backend.tokensEqualAsObjects(before.token, after.token)
            return SkyLabWriteObservation(
                step: step,
                succeeded: failure == nil,
                failure: failure,
                confirmation: .notRecorded,
                operationMilliseconds: operationMilliseconds,
                materialCount: materials.count,
                modificationDateChanged: changes.modificationDateChanged,
                favoriteChanged: changes.favoriteChanged,
                assetStateUnreadable: changes.unreadable,
                albumBefore: before.album,
                albumAfter: after.album,
                beforeAndAfterTokensEqualByData: before.token == after.token,
                beforeAndAfterTokensEqualByObject: equalByObject,
                historyRightAfter: history,
                historyLater: nil
            )
        }

        private func readHistory(
            before: SkyLabHistoryToken,
            after: SkyLabHistoryToken,
            endedAt: Date
        ) async throws -> SkyLabHistoryObservation {
            let sinceBefore = try await backend.changes(since: before)
            let sinceAfter = try await backend.changes(since: after)
            var matches: [Bool?] = []
            if case let .entries(entries) = sinceBefore {
                for entry in entries {
                    try await matches.append(backend.tokensEqualAsObjects(entry.token, after))
                }
            }
            return SkyLabWriteAnalysis.historyObservation(
                sinceBefore: sinceBefore,
                sinceAfter: sinceAfter,
                afterToken: after,
                objectMatches: matches,
                materials: Set(materials),
                probeAlbum: createdAlbum,
                secondsAfterOperation: now().timeIntervalSince(endedAt)
            )
        }
    }

    // MARK: - 本物の PhotoKit 実装（単体テストでは呼ばない・テスト端末の試作だけで使う）

    struct PhotoKitWriteLabBackend: SkyLabWriteBackend {
        private var library: PHPhotoLibrary { PHPhotoLibrary.shared() }

        /// 名前が一致する通常のアルバム（名前の絞り込みは Swift 側で行う・述語に名前を渡さない）
        private func regularAlbums(titled title: String) -> [PHAssetCollection] {
            let collections = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil)
            var matched: [PHAssetCollection] = []
            collections.enumerateObjects { collection, _, _ in
                if collection.localizedTitle == title { matched.append(collection) }
            }
            return matched
        }

        /// 識別子からアルバムを取り直す（取ったときの写しなので、毎回取り直す）
        private func collection(_ album: SkyLabAlbumID) -> PHAssetCollection? {
            PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [album.rawValue], options: nil).firstObject
        }

        /// 素材の写真を取り直す。全部見つからなければ止める（ほかの写真に触らないため）
        private func materialAssets(_ ids: [SkyPhotoID]) throws -> PHFetchResult<PHAsset> {
            let assets = PHAsset.fetchAssets(withLocalIdentifiers: ids.map(\.rawValue), options: nil)
            guard assets.count == Set(ids).count else { throw SkyLabWriteError.materialMissing }
            return assets
        }

        func materialIDs(inAlbumTitled title: String) async throws -> [SkyPhotoID] {
            let matched = regularAlbums(titled: title)
            guard !matched.isEmpty else { throw SkyLabWriteError.materialAlbumNotFound }
            guard matched.count == 1 else { throw SkyLabWriteError.materialAlbumAmbiguous(count: matched.count) }

            let options = PHFetchOptions()
            options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
            // 取得元を明示する（既定値は公式の頁に無い）
            options.includeAssetSourceTypes = [.typeUserLibrary]
            let assets = PHAsset.fetchAssets(in: matched[0], options: options)
            var ids: [SkyPhotoID] = []
            assets.enumerateObjects { asset, _, _ in
                ids.append(SkyPhotoID(rawValue: asset.localIdentifier))
            }
            return ids
        }

        func albumCount(titled title: String) async throws -> Int {
            regularAlbums(titled: title).count
        }

        func libraryTotals() async throws -> SkyLabLibraryTotals {
            SkyLabLibraryTotals(
                assetCount: PHAsset.fetchAssets(with: PHFetchOptions()).count,
                albumCount: PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil).count
            )
        }

        func assetStates(for ids: [SkyPhotoID]) async throws -> [SkyPhotoID: SkyLabAssetState] {
            // PHAsset は取ったときの写しなので、操作の後は必ず取り直す（編集日時を読むため）
            let fetched = PHAsset.fetchAssets(withLocalIdentifiers: ids.map(\.rawValue), options: nil)
            var states: [SkyPhotoID: SkyLabAssetState] = [:]
            fetched.enumerateObjects { asset, _, _ in
                states[SkyPhotoID(rawValue: asset.localIdentifier)] = SkyLabAssetState(
                    modificationDate: asset.modificationDate,
                    isFavorite: asset.isFavorite
                )
            }
            return states
        }

        func albumMembers(_ album: SkyLabAlbumID) async throws -> [SkyPhotoID]? {
            guard let collection = collection(album) else { return nil }
            let assets = PHAsset.fetchAssets(in: collection, options: nil)
            var members: [SkyPhotoID] = []
            assets.enumerateObjects { asset, _, _ in
                members.append(SkyPhotoID(rawValue: asset.localIdentifier))
            }
            return members
        }

        func currentToken() async throws -> SkyLabHistoryToken {
            try Self.archive(library.currentChangeToken)
        }

        func changes(since token: SkyLabHistoryToken) async throws -> SkyLabHistoryRead {
            guard let phToken = Self.unarchive(token) else { return .failed(.tokenUnreadable) }
            let result: PHPersistentChangeFetchResult
            do {
                result = try library.fetchPersistentChanges(since: phToken)
            } catch {
                return .failed(Self.historyFailure(error))
            }
            var entries: [SkyLabHistoryEntry] = []
            for change in result {
                // 印を固められなければ空の Data にする（どの印とも一致しない）
                let changeToken = (try? Self.archive(change.changeToken)) ?? SkyLabHistoryToken(archived: Data())
                // changeDetails(for:) は変更ごとに throw しうる。全体を止めず、その種類を nil にして数える
                let assetDetails = try? change.changeDetails(for: .asset)
                let albumDetails = try? change.changeDetails(for: .assetCollection)
                entries.append(SkyLabHistoryEntry(
                    token: changeToken,
                    assets: assetDetails.map { details in
                        SkyLabChangeSets(
                            inserted: Set(details.insertedLocalIdentifiers.map(SkyPhotoID.init(rawValue:))),
                            updated: Set(details.updatedLocalIdentifiers.map(SkyPhotoID.init(rawValue:))),
                            deleted: Set(details.deletedLocalIdentifiers.map(SkyPhotoID.init(rawValue:)))
                        )
                    },
                    albums: albumDetails.map { details in
                        SkyLabChangeSets(
                            inserted: Set(details.insertedLocalIdentifiers.map(SkyLabAlbumID.init(rawValue:))),
                            updated: Set(details.updatedLocalIdentifiers.map(SkyLabAlbumID.init(rawValue:))),
                            deleted: Set(details.deletedLocalIdentifiers.map(SkyLabAlbumID.init(rawValue:)))
                        )
                    }
                ))
            }
            return .entries(entries)
        }

        func tokensEqualAsObjects(_ lhs: SkyLabHistoryToken, _ rhs: SkyLabHistoryToken) async throws -> Bool? {
            guard let left = Self.unarchive(lhs), let right = Self.unarchive(rhs) else { return nil }
            return left.isEqual(right)
        }

        func createAlbum(titled title: String) async throws -> SkyLabAlbumID {
            // performChanges のクロージャからローカルの var を書き換えない（前例: Persistence/PhotoKitAdapter.swift の ErrorBox）
            let created = LabValueBox<String?>(nil)
            do {
                try await library.performChanges {
                    let request = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: title)
                    created.value = request.placeholderForCreatedAssetCollection.localIdentifier
                }
            } catch {
                throw Self.writeFailure(error)
            }
            guard let raw = created.value else { throw SkyLabWriteError.createdAlbumUnknown }
            return SkyLabAlbumID(rawValue: raw)
        }

        func add(_ ids: [SkyPhotoID], to album: SkyLabAlbumID) async throws {
            guard let collection = collection(album) else { throw SkyLabWriteError.albumMissing }
            // 許されない変更は例外になる（ヘッダーの注意）ので、先に確かめる
            guard collection.canPerform(.addContent) else { throw SkyLabWriteError.editNotAllowed }
            let assets = try materialAssets(ids)
            let applied = LabValueBox(false)
            do {
                try await library.performChanges {
                    guard let request = PHAssetCollectionChangeRequest(for: collection) else { return }
                    request.addAssets(assets)
                    applied.value = true
                }
            } catch {
                throw Self.writeFailure(error)
            }
            guard applied.value else { throw SkyLabWriteError.editNotAllowed }
        }

        func remove(_ ids: [SkyPhotoID], from album: SkyLabAlbumID) async throws {
            guard let collection = collection(album) else { throw SkyLabWriteError.albumMissing }
            guard collection.canPerform(.removeContent) else { throw SkyLabWriteError.editNotAllowed }
            let assets = try materialAssets(ids)
            let applied = LabValueBox(false)
            do {
                try await library.performChanges {
                    guard let request = PHAssetCollectionChangeRequest(for: collection) else { return }
                    // アルバムから外すだけ。写真は消さない
                    request.removeAssets(assets)
                    applied.value = true
                }
            } catch {
                throw Self.writeFailure(error)
            }
            guard applied.value else { throw SkyLabWriteError.editNotAllowed }
        }

        func deleteAlbum(_ album: SkyLabAlbumID) async throws {
            guard let collection = collection(album) else { throw SkyLabWriteError.albumMissing }
            guard collection.canPerform(.delete) else { throw SkyLabWriteError.editNotAllowed }
            do {
                try await library.performChanges {
                    // アルバムだけを消す（中の写真は消えない）
                    PHAssetCollectionChangeRequest.deleteAssetCollections([collection] as NSArray)
                }
            } catch {
                throw Self.writeFailure(error)
            }
        }

        // MARK: 印とエラーの写し

        static func archive(_ token: PHPersistentChangeToken) throws -> SkyLabHistoryToken {
            try SkyLabHistoryToken(archived: NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true))
        }

        static func unarchive(_ token: SkyLabHistoryToken) -> PHPersistentChangeToken? {
            try? NSKeyedUnarchiver.unarchivedObject(ofClass: PHPersistentChangeToken.self, from: token.archived)
        }

        static func historyFailure(_ error: Error) -> SkyLabHistoryFailure {
            let ns = error as NSError
            guard ns.domain == PHPhotosErrorDomain else { return .other(code: ns.code) }
            switch ns.code {
            case PHPhotosError.Code.persistentChangeTokenExpired.rawValue: return .tokenExpired
            case PHPhotosError.Code.persistentChangeDetailsUnavailable.rawValue: return .detailsUnavailable
            default: return .other(code: ns.code)
            }
        }

        static func writeFailure(_ error: Error) -> SkyLabWriteError {
            if let labError = error as? SkyLabWriteError { return labError }
            let ns = error as NSError
            return .photoKit(isPhotosDomain: ns.domain == PHPhotosErrorDomain, code: ns.code)
        }
    }

    /// performChanges のクロージャから値を外へ渡す箱。呼び出し側は performChanges が終わるまで
    /// サスペンドしているので、実行時の競合は起きない（前例: Persistence/PhotoKitAdapter.swift の ErrorBox）
    private final class LabValueBox<Value>: @unchecked Sendable {
        var value: Value

        init(_ value: Value) {
            self.value = value
        }
    }

    // MARK: - 結果のファイル

    enum SkyLabWriteProbeResultWriter {
        /// sky-album-write-probe-<yyyyMMdd-HHmmss>.json（試作を始めた日時から。撮影日時ではない）
        static func fileName(for date: Date) -> String {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyyMMdd-HHmmss"
            return "sky-album-write-probe-\(formatter.string(from: date)).json"
        }

        /// JSON で書く（書き方は PoC の結果のファイルと同じ）。書いたファイルの URL を返す
        @discardableResult
        static func write(_ result: SkyLabWriteProbeResult, to directory: URL) throws -> URL {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appendingPathComponent(fileName(for: result.startedAt))
            try SkyLabPoCResultWriter.encoder().encode(result).write(to: url, options: .atomic)
            return url
        }
    }

    // MARK: - 並びの手（要件 8.23 の門・タスク 17.11）

    //  - 今の 7 つの手（SkyLabWriteStep.order）と、その型・口・記録は変えない（今の試験が手の順と口の数を
    //    決め打ちしているため）。並びの手は、別の手の型・別の記録・別の流れとして置く
    //  - 素材は 3 枚ちょうど。撮影日時の新しい順に 1・2・3 の番号を付け、結果には番号の並びだけを書く
    //    （識別子・日時の値は書かない。日時はメモリの上で並べるのに使うだけ）
    //  - 役は、期待の並びが撮影日時の新しい順とも古い順とも違うように決める（写真アプリの見た目が
    //    日時で並んでいるのか、頼んだ並びのままなのかを見分けるため）:
    //      作る → 1 を後ろに足す（[1]）→ 3 を後ろに足す（[1,3]）→ 2 を先頭に差し込む（[2,1,3]）
    //      → 1 と 3 を外す（[2]）→ 3・1 の順で先頭に差し込む（前の 1・3 の逆。[3,1,2]）
    //      → もうある 2（位置 0 に無い写真）を先頭に差し込む（落ちうるので最後）→ 片付け
    //  - 設計の「2 枚を外して、2 枚まとめて先頭に差し込む」は、外す手と差し込む手に分ける
    //    （1 つの操作＝1 回の performChanges。確認の表示と変更履歴を手ごとに分けるため）
    //  - 作るアルバムの名前は今の手と分ける（落ちてアルバムが残っても、今の手を止めないため）

    extension SkyLabWriteProbeConfiguration {
        /// 並びの手の設定。素材のアルバムは今の手と同じ
        static let orderProbe = SkyLabWriteProbeConfiguration(
            materialAlbumTitle: SkyLabWriteProbeConfiguration.default.materialAlbumTitle,
            probeAlbumTitle: "書き込みの試作・並びのアルバム",
            maximumMaterialCount: 3
        )
    }

    /// 並びの手。決まった順にしか進めない
    enum SkyLabOrderStep: String, Codable, CaseIterable, Sendable {
        /// 専用アルバムを作る
        case create
        /// 1 枚目を後ろに足す（素材 1・addAssets）
        case appendFirst
        /// 2 枚目を後ろに足す（素材 3・addAssets・末尾に付くか＝今の動きの確かめ）
        case appendSecond
        /// 3 枚目を先頭に差し込む（素材 2・insertAssets）
        case insertThirdAtFront
        /// 足した 2 枚を外す（素材 1 と 3）
        case removeFirstTwo
        /// 外した 2 枚を、前と逆の順（素材 3・1）でまとめて先頭に差し込む（並びが保たれるか）
        case insertTwoAtFront
        /// もうアルバムにあって位置 0 に無い 1 枚（素材 2）を先頭に差し込む（落ちうるので最後）
        case insertExistingAtFront
        /// 作ったアルバムを消す
        case cleanup

        /// 決まった順（設計の「段階0の試作」の並びの手）
        static let order: [SkyLabOrderStep] = [
            .create, .appendFirst, .appendSecond, .insertThirdAtFront,
            .removeFirstTwo, .insertTwoAtFront, .insertExistingAtFront, .cleanup,
        ]

        /// 済んだ手の並びから次の手を決める。済んだ並びが決まった順の頭と違うときと、全部済んだときは nil
        static func next(after done: [SkyLabOrderStep]) -> SkyLabOrderStep? {
            guard done.count < order.count, Array(order.prefix(done.count)) == done else { return nil }
            return order[done.count]
        }

        /// この手で扱う素材の番号（撮影日時の新しい順に 1・2・3）。差し込む手は、この並びのまま頼む
        var targets: [Int] {
            switch self {
            case .create, .cleanup: []
            case .appendFirst: [1]
            case .appendSecond: [3]
            case .insertThirdAtFront: [2]
            case .removeFirstTwo: [1, 3]
            case .insertTwoAtFront: [3, 1]
            case .insertExistingAtFront: [2]
            }
        }
    }

    /// 並びの手だけの失敗。識別子もアルバムの名前も持たせない
    enum SkyLabOrderError: Error, Equatable, Sendable {
        /// 素材の撮影日時が無いか、同じ日時がある（新しい順の番号が決まらない）
        case materialDatesNotDistinct
        case stepOutOfOrder(expected: SkyLabOrderStep?)

        /// 結果のファイルに書く短い文字列
        var recordCode: String {
            switch self {
            case .materialDatesNotDistinct: "material-dates-not-distinct"
            case let .stepOutOfOrder(expected): "order-step-out-of-order-\(expected?.rawValue ?? "none")"
            }
        }
    }

    /// 並びの手の 1 つの操作の記録（結果のファイルに書く）。番号は撮影日時の新しい順に 1・2・3、素材でない写真は 0
    struct SkyLabOrderObservation: Codable, Equatable, Sendable {
        let step: SkyLabOrderStep
        let succeeded: Bool
        /// 失敗したときの短い文字列（SkyLabOrderAnalysis.failureRecord）
        let failure: String?
        /// OS の確認の表示（開発者が画面で付ける）
        var confirmation: SkyLabConfirmationMark
        /// 操作（performChanges）の所要時間
        let operationMilliseconds: Double
        /// この手で頼んだ素材の番号（頼んだ並び）
        let requested: [Int]
        let albumBefore: SkyLabAlbumReading
        let albumAfter: SkyLabAlbumReading
        /// アルバムの中の並び（番号）。作る前と、アルバムが無いときは nil
        let orderBefore: [Int]?
        let orderAfter: [Int]?
        /// 頼んだ並びが、後の並びの先頭・末尾にそのままあるか（頼んだ素材が無い手と、並びが無いときは nil）
        let requestedAtHead: Bool?
        let requestedAtTail: Bool?
        /// 素材のうち、編集日時が変わった数・前か後を読めなかった数
        let modificationDateChanged: Int
        let assetStateUnreadable: Int
        /// 直前の印と直後の印が同じか（Data の一致・isEqual の一致。比べられなければ nil）
        let beforeAndAfterTokensEqualByData: Bool
        let beforeAndAfterTokensEqualByObject: Bool?
        /// 操作の直後に読んだ変更履歴
        let historyRightAfter: SkyLabHistoryObservation
        /// 時間を置いて読み直した変更履歴（読み直したときだけ）
        var historyLater: SkyLabHistoryObservation?
    }

    /// 並びの手の 1 回分の結果（結果のファイルに書く・識別子・名前・日時の値を持たない）
    struct SkyLabOrderProbeResult: Codable, Equatable, Sendable {
        let device: SkyLabPoCDeviceInfo
        /// 試作を始めた日時（撮影日時ではない）
        let startedAt: Date
        var materialCount: Int?
        var totalsAtStart: SkyLabLibraryTotals?
        var totalsAfterCleanup: SkyLabLibraryTotals?
        /// 押して、まだ記録が返っていない手（アプリが落ちたときに、押したのか押していないのかを分けるため）
        var inProgress: SkyLabOrderStep?
        var observations: [SkyLabOrderObservation]
        var notes: [String]
    }

    // MARK: 並びの手の集計（入出力を持たない・テストする）

    enum SkyLabOrderAnalysis {
        /// 並びの手が使う素材の枚数（ちょうど）
        static let requiredMaterialCount = 3

        /// 始めてよいかを決める。素材は 3 枚ちょうど、同じ名前のアルバムは 0 個
        static func preflight(materialCount: Int, existingProbeAlbums: Int) -> SkyLabWriteError? {
            // 同じ名前のアルバムと、0 枚・多すぎは、今の手と同じ決まりで先に止める
            if let problem = SkyLabWriteAnalysis.preflight(
                materialCount: materialCount,
                existingProbeAlbums: existingProbeAlbums,
                maximumMaterialCount: requiredMaterialCount
            ) {
                return problem
            }
            // 役（1・2・3 の番号）が 3 枚を前提にしているので、1 枚・2 枚も止める
            if materialCount != requiredMaterialCount { return .materialCountOutOfRange(count: materialCount) }
            return nil
        }

        /// 撮影日時の新しい順に並べる。日時が無い写真か、同じ日時があれば nil（番号が決まらない）
        static func newestFirst(_ materials: [SkyPhotoID], creationDates: [SkyPhotoID: Date]) -> [SkyPhotoID]? {
            // 1 枚でも撮影日時が無ければ、その写真の番号が決まらない
            let dated = materials.compactMap { id in creationDates[id].map { (id: id, date: $0) } }
            guard dated.count == materials.count else { return nil }
            // 同じ日時があると、どちらを先にするかが決まらない（写真アプリの見た目でも見分けられない）
            guard Set(dated.map(\.date)).count == dated.count else { return nil }
            return dated.sorted { $0.date > $1.date }.map(\.id)
        }

        /// アルバムの中身を番号の並びにする（ranked の 0 番目が 1。素材でない写真は 0）
        static func numbers(members: [SkyPhotoID], ranked: [SkyPhotoID]) -> [Int] {
            // アルバムの中の位置ではなく、撮影日時の順位を番号にする（重なっていれば同じ番号が 2 回出る）
            members.map { member in ranked.firstIndex(of: member).map { $0 + 1 } ?? 0 }
        }

        /// 頼んだ並びが、並びの先頭・末尾にそのままあるか（頼んだ素材が無いか、並びが無ければ nil）
        static func placement(requested: [Int], in order: [Int]?) -> (head: Bool?, tail: Bool?) {
            guard !requested.isEmpty, let order else { return (nil, nil) }
            // 同じ写真が入っているかでなく、頼んだ順のまま並んでいるかを見る
            return (
                Array(order.prefix(requested.count)) == requested,
                Array(order.suffix(requested.count)) == requested
            )
        }

        /// 失敗を結果のファイルに書く短い文字列にする
        static func failureRecord(_ error: Error) -> String {
            if let orderError = error as? SkyLabOrderError { return orderError.recordCode }
            return SkyLabWriteAnalysis.failureRecord(error)
        }
    }

    // MARK: 並びの手の口

    /// 並びの手が足す口（撮影日時を読む・先頭に差し込む）。今の口（SkyLabWriteBackend）には足さない
    protocol SkyLabOrderOperations: Sendable {
        /// 写真を取り直して撮影日時を読む（日時が無い写真・見つからない写真は含めない）。日時はメモリの上だけ
        func creationDates(for ids: [SkyPhotoID]) async throws -> [SkyPhotoID: Date]
        /// 1 回の performChanges で、写真をアルバムの先頭（位置 0..<n）に、渡した並びのまま差し込む（写真は消さない）
        func insertAtFront(_ ids: [SkyPhotoID], of album: SkyLabAlbumID) async throws
    }

    /// 並びの手の口の許可の門。呼ばれるたびに許可を読み、authorized 以外なら backend を呼ばずに止める（覚えておかない）
    struct SkyLabGatedOrderOperations: SkyLabOrderOperations {
        private let authorization: @Sendable () -> SkyLibraryAuthorization
        private let backend: SkyLabOrderOperations

        init(authorization: @escaping @Sendable () -> SkyLibraryAuthorization, backend: SkyLabOrderOperations) {
            self.authorization = authorization
            self.backend = backend
        }

        /// 本物の組み立て。許可は OS の画面を出さずに読むだけ
        static func live() -> SkyLabGatedOrderOperations {
            SkyLabGatedOrderOperations(
                authorization: { SkyLibraryAuthorization(PHPhotoLibrary.authorizationStatus(for: .readWrite)) },
                backend: PhotoKitWriteLabBackend()
            )
        }

        /// 今の許可を 1 回だけ読み、全写真の許可でなければ止める（SkyLabGatedWriteBackend と同じ決まり）
        private func requireFullAccess() throws {
            let state = authorization()
            guard state == .authorized else { throw SkyLabWriteError.permissionInsufficient(state) }
        }

        func creationDates(for ids: [SkyPhotoID]) async throws -> [SkyPhotoID: Date] {
            try requireFullAccess()
            return try await backend.creationDates(for: ids)
        }

        func insertAtFront(_ ids: [SkyPhotoID], of album: SkyLabAlbumID) async throws {
            try requireFullAccess()
            try await backend.insertAtFront(ids, of: album)
        }
    }

    // MARK: 並びの手の流れ

    /// 並びの手の 1 回分。決まった順にしか進めず、消してよいのはこの回に作ったアルバムだけ
    actor SkyLabOrderProbeSession {
        /// 操作の前か後の様子（メモリの上だけ）
        private struct Snapshot {
            let token: SkyLabHistoryToken
            let states: [SkyPhotoID: SkyLabAssetState]
            let album: SkyLabAlbumReading
            let order: [Int]?
        }

        /// 最後の手の印（時間を置いた読み直しに使う）
        private struct LastStep {
            let before: SkyLabHistoryToken
            let after: SkyLabHistoryToken
            let endedAt: Date
        }

        private let backend: SkyLabWriteBackend
        private let orderOperations: SkyLabOrderOperations
        private let configuration: SkyLabWriteProbeConfiguration
        private let now: @Sendable () -> Date

        /// 撮影日時の新しい順に並べた素材（0 番目が番号 1）
        private var ranked: [SkyPhotoID] = []
        private var prepared = false
        /// この回に作ったアルバム（消してよいのはこれだけ・メモリの上だけ）
        private var createdAlbum: SkyLabAlbumID?
        private(set) var done: [SkyLabOrderStep] = []
        private var lastStep: LastStep?

        init(
            backend: SkyLabWriteBackend,
            orderOperations: SkyLabOrderOperations,
            configuration: SkyLabWriteProbeConfiguration,
            now: @escaping @Sendable () -> Date
        ) {
            self.backend = backend
            self.orderOperations = orderOperations
            self.configuration = configuration
            self.now = now
        }

        /// 本物の組み立て（どちらの口も許可の門つき）
        static func live(configuration: SkyLabWriteProbeConfiguration = .orderProbe) -> SkyLabOrderProbeSession {
            SkyLabOrderProbeSession(
                backend: SkyLabGatedWriteBackend.live(),
                orderOperations: SkyLabGatedOrderOperations.live(),
                configuration: configuration,
                now: { Date() }
            )
        }

        var nextStep: SkyLabOrderStep? {
            prepared ? SkyLabOrderStep.next(after: done) : nil
        }

        /// 素材を読み、3 枚ちょうどで同じ名前のアルバムが無いことを確かめ、撮影日時の新しい順に番号を付ける。1 回だけ
        func prepare() async throws -> SkyLabWritePreparation {
            guard !prepared else { throw SkyLabOrderError.stepOutOfOrder(expected: nextStep) }
            let ids = try await backend.materialIDs(inAlbumTitled: configuration.materialAlbumTitle)
            let existing = try await backend.albumCount(titled: configuration.probeAlbumTitle)
            if let problem = SkyLabOrderAnalysis.preflight(materialCount: ids.count, existingProbeAlbums: existing) {
                throw problem
            }
            let dates = try await orderOperations.creationDates(for: ids)
            guard let newestFirst = SkyLabOrderAnalysis.newestFirst(ids, creationDates: dates) else {
                throw SkyLabOrderError.materialDatesNotDistinct
            }
            let totals = try await backend.libraryTotals()
            ranked = newestFirst
            prepared = true
            return SkyLabWritePreparation(materialCount: ids.count, totalsAtStart: totals)
        }

        /// 手を 1 つ進める。操作が失敗しても記録は返し、その手は済んだことにしない（やり直せる）。
        /// 前後の様子を読めないとき（許可が途中で変わったなど）は throw する
        func perform(_ step: SkyLabOrderStep) async throws -> SkyLabOrderObservation {
            guard prepared else { throw SkyLabWriteError.notPrepared }
            guard step == nextStep else { throw SkyLabOrderError.stepOutOfOrder(expected: nextStep) }

            // 印は操作にいちばん近い所で取る（前は最後に、後は最初に）
            let before = try await snapshot(tokenFirst: false)
            let started = now()
            var failure: String?
            do {
                try await operate(step)
            } catch {
                failure = SkyLabOrderAnalysis.failureRecord(error)
            }
            let ended = now()
            let after = try await snapshot(tokenFirst: true)
            if failure == nil { done.append(step) }

            let history = try await readHistory(before: before.token, after: after.token, endedAt: ended)
            lastStep = LastStep(before: before.token, after: after.token, endedAt: ended)
            let changes = SkyLabWriteAnalysis.stateChanges(materials: ranked, before: before.states, after: after.states)
            let equalByObject = try await backend.tokensEqualAsObjects(before.token, after.token)
            let placement = SkyLabOrderAnalysis.placement(requested: step.targets, in: after.order)
            return SkyLabOrderObservation(
                step: step,
                succeeded: failure == nil,
                failure: failure,
                confirmation: .notRecorded,
                operationMilliseconds: ended.timeIntervalSince(started) * 1000,
                requested: step.targets,
                albumBefore: before.album,
                albumAfter: after.album,
                orderBefore: before.order,
                orderAfter: after.order,
                requestedAtHead: placement.head,
                requestedAtTail: placement.tail,
                modificationDateChanged: changes.modificationDateChanged,
                assetStateUnreadable: changes.unreadable,
                beforeAndAfterTokensEqualByData: before.token == after.token,
                beforeAndAfterTokensEqualByObject: equalByObject,
                historyRightAfter: history,
                historyLater: nil
            )
        }

        /// 最後の手の変更履歴を、同じ直前の印から読み直す
        func rereadLastHistory() async throws -> SkyLabHistoryObservation {
            guard let last = lastStep else { throw SkyLabOrderError.stepOutOfOrder(expected: nextStep) }
            return try await readHistory(before: last.before, after: last.after, endedAt: last.endedAt)
        }

        /// ライブラリ全体の数（片付けの後に読む）
        func totals() async throws -> SkyLabLibraryTotals {
            try await backend.libraryTotals()
        }

        // MARK: 中身

        /// 番号（1 始まり）を素材に戻す
        private func materials(_ numbers: [Int]) -> [SkyPhotoID] {
            numbers.map { ranked[$0 - 1] }
        }

        private func requireAlbum() throws -> SkyLabAlbumID {
            guard let createdAlbum else { throw SkyLabWriteError.albumMissing }
            return createdAlbum
        }

        private func operate(_ step: SkyLabOrderStep) async throws {
            switch step {
            case .create:
                guard createdAlbum == nil else { throw SkyLabOrderError.stepOutOfOrder(expected: nextStep) }
                // 準備の後に同じ名前のアルバムが作られていないかを、作る直前にもう一度見る
                let existing = try await backend.albumCount(titled: configuration.probeAlbumTitle)
                if existing > 0 { throw SkyLabWriteError.probeAlbumAlreadyExists(count: existing) }
                createdAlbum = try await backend.createAlbum(titled: configuration.probeAlbumTitle)
            case .appendFirst, .appendSecond:
                try await backend.add(materials(step.targets), to: requireAlbum())
            case .removeFirstTwo:
                try await backend.remove(materials(step.targets), from: requireAlbum())
            case .insertThirdAtFront, .insertTwoAtFront, .insertExistingAtFront:
                // 頼んだ並び（step.targets の順）のまま、アルバムの先頭に差し込む
                try await orderOperations.insertAtFront(materials(step.targets), of: requireAlbum())
            case .cleanup:
                // 消すのは、この回に作ったアルバムだけ（名前では探さない）
                try await backend.deleteAlbum(requireAlbum())
            }
        }

        private func snapshot(tokenFirst: Bool) async throws -> Snapshot {
            var token: SkyLabHistoryToken?
            if tokenFirst { token = try await backend.currentToken() }
            let states = try await backend.assetStates(for: ranked)
            var album: SkyLabAlbumReading = .notApplicable
            var order: [Int]?
            if let created = createdAlbum {
                if let members = try await backend.albumMembers(created) {
                    album = .present(SkyLabWriteAnalysis.albumCounts(members: members, materials: Set(ranked)))
                    order = SkyLabOrderAnalysis.numbers(members: members, ranked: ranked)
                } else {
                    album = .missing
                }
            }
            let finalToken: SkyLabHistoryToken = if let token { token } else { try await backend.currentToken() }
            return Snapshot(token: finalToken, states: states, album: album, order: order)
        }

        private func readHistory(
            before: SkyLabHistoryToken,
            after: SkyLabHistoryToken,
            endedAt: Date
        ) async throws -> SkyLabHistoryObservation {
            let sinceBefore = try await backend.changes(since: before)
            let sinceAfter = try await backend.changes(since: after)
            var matches: [Bool?] = []
            if case let .entries(entries) = sinceBefore {
                for entry in entries {
                    try await matches.append(backend.tokensEqualAsObjects(entry.token, after))
                }
            }
            return SkyLabWriteAnalysis.historyObservation(
                sinceBefore: sinceBefore,
                sinceAfter: sinceAfter,
                afterToken: after,
                objectMatches: matches,
                materials: Set(ranked),
                probeAlbum: createdAlbum,
                secondsAfterOperation: now().timeIntervalSince(endedAt)
            )
        }
    }

    // MARK: 並びの手の本物の PhotoKit 実装（単体テストでは呼ばない）

    extension PhotoKitWriteLabBackend: SkyLabOrderOperations {
        func creationDates(for ids: [SkyPhotoID]) async throws -> [SkyPhotoID: Date] {
            let fetched = PHAsset.fetchAssets(withLocalIdentifiers: ids.map(\.rawValue), options: nil)
            var dates: [SkyPhotoID: Date] = [:]
            fetched.enumerateObjects { asset, _, _ in
                if let date = asset.creationDate { dates[SkyPhotoID(rawValue: asset.localIdentifier)] = date }
            }
            return dates
        }

        func insertAtFront(_ ids: [SkyPhotoID], of album: SkyLabAlbumID) async throws {
            guard let collection = collection(album) else { throw SkyLabWriteError.albumMissing }
            // 許されない変更は例外になる（ヘッダーの注意）ので、先に確かめる。
            // 位置を決めて入れるので、足すことに加えて並べ替えも許されているかを見る
            guard collection.canPerform(.addContent), collection.canPerform(.rearrangeContent) else {
                throw SkyLabWriteError.editNotAllowed
            }
            // 取った結果は渡した順とは限らないので、頼んだ順（ids の順）の配列に並べ直す
            let fetched = try materialAssets(ids)
            var byID: [SkyPhotoID: PHAsset] = [:]
            fetched.enumerateObjects { asset, _, _ in
                byID[SkyPhotoID(rawValue: asset.localIdentifier)] = asset
            }
            let ordered = try ids.map { id -> PHAsset in
                guard let asset = byID[id] else { throw SkyLabWriteError.materialMissing }
                return asset
            }
            // 位置を正しく合わせるため、アルバムの今の中身を、絞り込み・並べ替えなしで取って渡す
            // （ヘッダーの説明：取った後に外から変えられても、位置を追える）
            let current = PHAsset.fetchAssets(in: collection, options: nil)
            let applied = LabValueBox(false)
            do {
                try await library.performChanges {
                    guard let request = PHAssetCollectionChangeRequest(for: collection, assets: current) else { return }
                    // 位置 0..<n に、並べ直した順のまま差し込む（写真は消さない）
                    request.insertAssets(ordered as NSArray, at: IndexSet(integersIn: 0 ..< ordered.count))
                    applied.value = true
                }
            } catch {
                throw Self.writeFailure(error)
            }
            guard applied.value else { throw SkyLabWriteError.editNotAllowed }
        }
    }

    // MARK: 並びの手の結果のファイル

    enum SkyLabOrderProbeResultWriter {
        /// sky-album-order-probe-<yyyyMMdd-HHmmss>.json（試作を始めた日時から。撮影日時ではない）
        static func fileName(for date: Date) -> String {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyyMMdd-HHmmss"
            return "sky-album-order-probe-\(formatter.string(from: date)).json"
        }

        /// JSON で書く（書き方は PoC の結果のファイルと同じ）。書いたファイルの URL を返す
        @discardableResult
        static func write(_ result: SkyLabOrderProbeResult, to directory: URL) throws -> URL {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appendingPathComponent(fileName(for: result.startedAt))
            try SkyLabPoCResultWriter.encoder().encode(result).write(to: url, options: .atomic)
            return url
        }
    }

    // MARK: - 識別子の手（タスク 18.2・未決事項の 22）

    //  - 写真アプリで消して「最近削除した項目」から戻した写真の識別子が、前と同じかだけを示す（値は出さない）
    //  - 読むだけ。写真ライブラリに書かない（performChanges を呼ばない・アルバムを作らない）ので、片付けは要らない
    //  - 手は 3 つ：写真を選んで覚える → 今を確かめる（写真アプリで消す・戻す・非表示にするたびに押す）→ 比べる
    //  - 覚えた識別子はメモリの上だけに置き、ファイルにも画面にも出さない（2026-12-23 の利用者の決定）。
    //    アプリが落ちたら、最初からやり直す
    //  - 今あるかは、本体の 9.9 と同じ条件（SkyScanFetchRules.existenceFetchOptions）で探す
    //    （9.9 で「消えた」とされるかと同じ物差しで見るため。試作の assetStates は条件を渡していない）
    //  - 今を確かめるたびに、前の印からの変更履歴で、覚えた写真が足された・更新・消えたに出た件数を数える
    //    （非表示にしたとき、削除と更新のどちらで出るかを見るため。2026-12-23 の利用者の決定で、この手に足した）
    //  - 「同じ」と答えるのは、覚えた後に「取れない」を見てから、また取れたときだけ。
    //    一度も取れないを見ていなければ、消えていなかったのと見分けられない

    /// 識別子の手の答え（値は持たない）
    enum SkyLabIdentityVerdict: String, CaseIterable, Sendable {
        /// まだ覚えていない（比べる相手が無い）
        case notComparable
        /// 覚えた識別子で今も取れるが、覚えた後に「取れない」を見ていない（消えていなかったのと見分けられない）
        case missingNotSeen
        /// 識別子は前と同じ（取れないを見た後に覚えた識別子でまた取れた、または選び直した写真の識別子が同じ）
        case same
        /// 識別子は前と違う（覚えた識別子で取れず、選び直した写真の識別子が違う）
        case different
        /// 覚えた識別子で取れず、選び直していない（まだ戻していないか、戻した写真を選んでいない）
        case notFound
    }

    /// 覚えた写真が、前の印からの変更履歴に出た件数（値は持たない）
    struct SkyLabIdentityHistory: Equatable, Sendable {
        /// 読めなかった理由（読めたら nil。nil でないときは下の数は 0）
        let failure: SkyLabHistoryFailure?
        /// 前の印からの変更の件数
        let changes: Int
        /// 覚えた写真が「足された」「更新」「消えた」に出た変更の件数
        let inserted: Int
        let updated: Int
        let deleted: Int
        /// 写真の詳細（changeDetails(for: .asset)）が取れなかった変更の件数
        let detailsUnavailable: Int
        /// 覚えた写真のほかで、どれかの変更に出た写真の数（異なる写真の数。OS や同期の変更も混ざりうる）
        let otherAssetsChanged: Int
    }

    /// 今を確かめた 1 回の記録（値は持たない・画面に出すだけ）
    struct SkyLabIdentityCheck: Equatable, Sendable {
        /// 覚えた識別子で今取れたか（本体の 9.9 と同じ条件）
        let presentNow: Bool
        let history: SkyLabIdentityHistory
    }

    /// 比べた 1 回の記録（選び直した写真の識別子は持たない）
    struct SkyLabIdentityComparison: Equatable, Sendable {
        /// 覚えた識別子で今取れたか（覚えていなくて探さなかったときは nil）
        let presentNow: Bool?
        /// 写真を選び直して比べたか
        let repicked: Bool
        let verdict: SkyLabIdentityVerdict
    }

    /// 識別子の手だけの失敗
    enum SkyLabIdentityError: Error, Equatable, Sendable {
        /// まだ写真を覚えていない
        case notRemembered

        /// 画面に出す短い文字列
        var recordCode: String {
            switch self {
            case .notRemembered: "identity-not-remembered"
            }
        }
    }

    // MARK: 識別子の手の集計（入出力を持たない・テストする）

    enum SkyLabIdentityAnalysis {
        /// 答えを決める
        /// - remembered: 覚えた写真（覚えていなければ nil）
        /// - sawMissing: 覚えた後に、覚えた識別子で「取れない」を見たか
        /// - presentNow: 覚えた識別子で今取れるか
        /// - repicked: 選び直した写真（選び直していなければ nil）
        static func verdict(
            remembered: SkyPhotoID?,
            sawMissing: Bool,
            presentNow: Bool,
            repicked: SkyPhotoID?
        ) -> SkyLabIdentityVerdict {
            // 覚えていなければ比べない（覚えも選び直しも無いときに、無いと無いを「同じ」にしない）
            guard let remembered else { return .notComparable }
            if presentNow {
                // 今取れる：前に取れないを見ていれば、同じ識別子で戻った。見ていなければ、消えていなかったのと見分けられない
                return sawMissing ? .same : .missingNotSeen
            }
            // 今は取れない：選び直した写真の識別子で見分ける
            guard let repicked else { return .notFound }
            return repicked == remembered ? .same : .different
        }

        /// 変更履歴から、覚えた写真が出た件数を数える（数え方は SkyLabWriteAnalysis.historyObservation の素材と同じ）
        static func history(_ read: SkyLabHistoryRead, remembered: SkyPhotoID) -> SkyLabIdentityHistory {
            let entries: [SkyLabHistoryEntry]
            switch read {
            case let .failed(failure):
                return SkyLabIdentityHistory(
                    failure: failure,
                    changes: 0,
                    inserted: 0,
                    updated: 0,
                    deleted: 0,
                    detailsUnavailable: 0,
                    otherAssetsChanged: 0
                )
            case let .entries(read):
                entries = read
            }

            var inserted = 0
            var updated = 0
            var deleted = 0
            var unavailable = 0
            var others: Set<SkyPhotoID> = []
            for entry in entries {
                // 写真の詳細が取れなかった変更は、別に数える（覚えた写真が出たかは分からない）
                guard let assets = entry.assets else {
                    unavailable += 1
                    continue
                }
                if assets.inserted.contains(remembered) { inserted += 1 }
                if assets.updated.contains(remembered) { updated += 1 }
                if assets.deleted.contains(remembered) { deleted += 1 }
                others.formUnion(assets.inserted.union(assets.updated).union(assets.deleted))
            }
            others.remove(remembered)
            return SkyLabIdentityHistory(
                failure: nil,
                changes: entries.count,
                inserted: inserted,
                updated: updated,
                deleted: deleted,
                detailsUnavailable: unavailable,
                otherAssetsChanged: others.count
            )
        }

        /// 失敗を画面に出す短い文字列にする
        static func failureRecord(_ error: Error) -> String {
            if let identityError = error as? SkyLabIdentityError { return identityError.recordCode }
            return SkyLabWriteAnalysis.failureRecord(error)
        }
    }

    // MARK: 識別子の手の口

    /// 識別子の手が足す口（識別子で今あるかを読む）。今の口（SkyLabWriteBackend）には足さない
    protocol SkyLabIdentityOperations: Sendable {
        /// 識別子の写真が今あるか。本体の 9.9 と同じ条件で探す（読むだけ）
        func isPresent(_ id: SkyPhotoID) async throws -> Bool
    }

    /// 識別子の手の口の許可の門。呼ばれるたびに許可を読み、authorized 以外なら backend を呼ばずに止める（覚えておかない）
    struct SkyLabGatedIdentityOperations: SkyLabIdentityOperations {
        private let authorization: @Sendable () -> SkyLibraryAuthorization
        private let backend: SkyLabIdentityOperations

        init(authorization: @escaping @Sendable () -> SkyLibraryAuthorization, backend: SkyLabIdentityOperations) {
            self.authorization = authorization
            self.backend = backend
        }

        /// 本物の組み立て。許可は OS の画面を出さずに読むだけ
        static func live() -> SkyLabGatedIdentityOperations {
            SkyLabGatedIdentityOperations(
                authorization: { SkyLibraryAuthorization(PHPhotoLibrary.authorizationStatus(for: .readWrite)) },
                backend: PhotoKitWriteLabBackend()
            )
        }

        /// 今の許可を 1 回だけ読み、全写真の許可でなければ止める（SkyLabGatedWriteBackend と同じ決まり）
        private func requireFullAccess() throws {
            let state = authorization()
            guard state == .authorized else { throw SkyLabWriteError.permissionInsufficient(state) }
        }

        func isPresent(_ id: SkyPhotoID) async throws -> Bool {
            try requireFullAccess()
            return try await backend.isPresent(id)
        }
    }

    // MARK: 識別子の手の流れ

    /// 識別子の手の 1 回分。読むだけで、写真ライブラリに書く口は呼ばない
    actor SkyLabIdentityProbeSession {
        /// 印と変更履歴を読む口（currentToken・changes だけを呼ぶ）
        private let backend: SkyLabWriteBackend
        private let identity: SkyLabIdentityOperations

        /// 覚えた写真（メモリの上だけ）
        private var remembered: SkyPhotoID?
        /// 前の印（覚えたときか、前に確かめたとき）
        private var lastToken: SkyLabHistoryToken?
        /// 覚えた後に、覚えた識別子で「取れない」を見たか
        private(set) var sawMissing = false

        init(backend: SkyLabWriteBackend, identity: SkyLabIdentityOperations) {
            self.backend = backend
            self.identity = identity
        }

        /// 本物の組み立て（どちらの口も許可の門つき）
        static func live() -> SkyLabIdentityProbeSession {
            SkyLabIdentityProbeSession(backend: SkyLabGatedWriteBackend.live(), identity: SkyLabGatedIdentityOperations.live())
        }

        var isRemembering: Bool {
            remembered != nil
        }

        /// 選んだ写真を覚え、この時点の印を取る。前に覚えた写真と「取れないを見た」は捨てる。
        /// 今取れるかを返す（覚えたばかりの写真が取れなければ、探し方が合っていない）
        func remember(_ id: SkyPhotoID) async throws -> Bool {
            // 読めずに止まったときに、前の写真の覚えを残さない（途中の状態を作らない）
            remembered = nil
            lastToken = nil
            sawMissing = false
            let token = try await backend.currentToken()
            let present = try await identity.isPresent(id)
            remembered = id
            lastToken = token
            return present
        }

        /// 覚えた識別子で今を確かめ、前の印からの変更履歴を数え、印を進める
        func check() async throws -> SkyLabIdentityCheck {
            guard let remembered, let previous = lastToken else { throw SkyLabIdentityError.notRemembered }
            // 次の印を先に取る（読んでいる間に来た変更を、次の回で取りこぼさないため。重なって 2 回数えることはありうる）
            let next = try await backend.currentToken()
            let read = try await backend.changes(since: previous)
            let present = try await identity.isPresent(remembered)
            lastToken = next
            if !present { sawMissing = true }
            return SkyLabIdentityCheck(presentNow: present, history: SkyLabIdentityAnalysis.history(read, remembered: remembered))
        }

        /// 覚えた識別子で今を確かめ、選び直した写真（選ばなければ nil）と比べる。覚えていなければ読まずに「比べられない」
        func compare(repicked: SkyPhotoID?) async throws -> SkyLabIdentityComparison {
            guard let remembered else {
                return SkyLabIdentityComparison(presentNow: nil, repicked: repicked != nil, verdict: .notComparable)
            }
            let present = try await identity.isPresent(remembered)
            // 答えは、この回より前に「取れない」を見たかで決める（今取れないときは、選び直しで見分ける）
            let verdict = SkyLabIdentityAnalysis.verdict(
                remembered: remembered,
                sawMissing: sawMissing,
                presentNow: present,
                repicked: repicked
            )
            if !present { sawMissing = true }
            return SkyLabIdentityComparison(presentNow: present, repicked: repicked != nil, verdict: verdict)
        }
    }

    // MARK: 識別子の手の本物の PhotoKit 実装（単体テストでは呼ばない）

    extension PhotoKitWriteLabBackend: SkyLabIdentityOperations {
        func isPresent(_ id: SkyPhotoID) async throws -> Bool {
            // 本体の 9.9（今もある写真を確かめる）と同じ条件で探す
            PHAsset.fetchAssets(withLocalIdentifiers: [id.rawValue], options: SkyScanFetchRules.existenceFetchOptions()).count > 0
        }
    }

    // Release に入らないことを確かめる目印（タスク 3・1.21。決まりは SkyAlbumLabMarks の説明）
    extension SkyAlbumLabMarks {
        static let writeProbe = "SKYALBUMLAB-MARK-WRITEPROBE"
    }
#endif
