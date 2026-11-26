//
//  SkyPhotoLibraryGateway.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの PhotoKit の窓口（Kiro sky-photo-auto-album タスク 8.1〜8.4・設計の「PhotoKitの窓口」の節）
//
//  タスク 8.1 で作ったのは、許可の口の約束と、PhotoKit を呼ぶ前の門の 2 つ。
//  タスク 8.2 で、写真を読む操作の約束（スキャンの対象・今もある写真）と、それを門を通して呼ぶ読み手を足した。
//  タスク 8.3 で、判定用の画像と縮小画像を取り出す操作を、同じ約束と読み手に足した。
//  タスク 8.4 で、アルバムの操作の約束（ID で読む・名前で探す・作る）と、それを門を通して呼ぶ側を足した。
//  写真を加える・外すの操作は、タスク 8.5 で同じ約束に足す。
//
//  - このファイルは Foundation と UIKit だけを import する（UIKit は縮小画像の UIImage と CGSize のため）。
//    Photos は import しない（約束の型に PHAsset・位置情報が出ないようにするため・2.8）
//
//  - 今の許可の状態は、OS の画面を出さずに読む。全写真の許可を求めるのは requestFullAccess だけで、
//    呼ぶのは説明の「続ける」からだけ（4.2・4.3）。門は許可を求めない（4.4）
//  - 窓口のどの操作も、PhotoKit を呼ぶ側（backend）に門を通してしか触れない。
//    門は backend をしまい込み、許可を読んで全写真の許可だったときだけ、閉じた処理の中で backend を渡す。
//    8.2〜8.5 で足す操作は、必ず SkyPhotoKitGate.callPhotoKit の中で PhotoKit を呼ぶこと
//  - 全写真の許可（authorized）でなければ、PhotoKit を呼ばずに permissionInsufficient を返す。
//    限定アクセス（limited）も止める（4.4・4.8。限定アクセスでは専用アルバムが扱えない）
//  - 許可は呼ばれるたびに読み直し、覚えておかない（スキャン中や追加中に下がりうる・4.12）
//  - 許可の口は差し替えられる形にする（単体テストでは偽物に替える・P10）
//

import Foundation
import UIKit

// MARK: - 許可の口

/// 写真ライブラリの許可を読む・求める口（4.2・4.3・4.4・4.8）。本物は PhotoKitSkyLibraryPermission
protocol SkyLibraryPermissionProviding: Sendable {
    /// 今の全写真（読み書き）の許可の状態。OS の画面を出さずに読む
    func currentStatus() -> SkyLibraryAuthorization
    /// 全写真の許可を求める。呼ぶのは説明の「続ける」からだけ（4.2・4.3）。門からは呼ばない
    func requestFullAccess() async -> SkyLibraryAuthorization
}

// MARK: - PhotoKit を呼ぶ前の門

/// PhotoKit を呼ぶ前の門（4.4・4.8）
///
/// - backend（PhotoKit を呼ぶ側）は外に出さない。触れるのは callPhotoKit に渡した処理の中だけ
/// - 呼ばれるたびに許可を 1 回読み、全写真の許可のときだけ処理を呼ぶ。それ以外は処理を呼ばずに
///   SkyAlbumError.permissionInsufficient(読んだ状態) を投げる
/// - 許可を求めない（未決定のままでも、ここで OS の画面を出さない）
struct SkyPhotoKitGate<Backend: Sendable>: Sendable {
    /// 許可の口（テストでは偽物に替える）
    private let permission: any SkyLibraryPermissionProviding
    /// PhotoKit を呼ぶ側。門を通した処理にだけ渡す
    private let backend: Backend

    init(permission: any SkyLibraryPermissionProviding, backend: Backend) {
        self.permission = permission
        self.backend = backend
    }

    /// 許可を読み、全写真の許可のときだけ body に backend を渡して呼ぶ
    /// - Parameter body: PhotoKit を呼ぶ処理。全写真の許可が無ければ呼ばれない
    /// - Returns: body が返した値
    /// - Throws: 全写真の許可でなければ permissionInsufficient(読んだ状態)。body のエラーはそのまま
    func callPhotoKit<T>(_ body: (Backend) async throws -> T) async throws -> T {
        // 覚えておかず、呼ばれるたびに読む（許可は途中で変わりうる・4.12）
        let state = permission.currentStatus()
        guard state == .authorized else {
            // 限定アクセスもここで止める（4.8）。許可は求めない（4.4）
            throw SkyAlbumError.permissionInsufficient(state)
        }
        return try await body(backend)
    }
}

// MARK: - 画像を取り出した結果

/// 判定用の画像を取り出した結果（6.1〜6.3・D14）
///
/// - image：判定用の画像。縮小版で取れたときは isDegraded が真
/// - inCloudOnly：端末に無い。通信しないので取りにいかない（6.1・6.2）
/// - failed：取り出せなかった・許可が足りなかった（6.3・4.12）。PhotoKit の詳しい情報は持たない（14.3）
enum SkyImageFetchOutcome: Sendable {
    case image(SkyClassificationImage)
    case inCloudOnly
    case failed(SkyAlbumError)
}

// MARK: - 写真を読む操作

/// 写真ライブラリを読む操作（2.7〜2.11・5.13・6.1〜6.3・7.11・9.9・10.12・12.1・14.5）。
/// 本物は SkyPhotoLibraryAssembly.liveReader()
///
/// タスク 8.2 で足したのは scanTargets と existingIDs の 2 つ。タスク 8.3 で classificationImage と thumbnail を足した
protocol SkyPhotoLibraryReading: Sendable {
    /// スキャンの対象を、新しい順に識別子だけで返す（2.7・2.8）。何を入れるかは scope の値で決まる
    /// - Throws: 全写真の許可でなければ permissionInsufficient(読んだ状態)
    func scanTargets(scope: SkyScanScope) async throws -> [SkyPhotoID]
    /// 渡した識別子のうち、今もライブラリにある写真だけを返す（9.9・10.12）。スキャンの範囲は掛けない
    /// （非表示にしただけ・バーストの残りの写真を「消えた」にしない）
    /// - Throws: 全写真の許可でなければ permissionInsufficient(読んだ状態)。空の集合に直さない
    ///   （空の集合は「全部消えた」の意味になり、記録から取り除かれてしまうため）
    func existingIDs(among ids: Set<SkyPhotoID>) async throws -> Set<SkyPhotoID>
    /// 判定用の画像を、通信せずに取り出す（6.1〜6.3・12.1・D14）。長辺は longSide に絞る。
    /// acceptsDegraded が真なら、まず高画質で頼み、端末に無いときだけ縮小版を使って印を付ける
    /// - Returns: 全写真の許可でなければ failed(permissionInsufficient(読んだ状態))。状態を落とさない
    ///   （未処理の理由を「許可が変わった」にするため。iCloud だけや読み込みの失敗に直さない）
    func classificationImage(for id: SkyPhotoID, longSide: Int, acceptsDegraded: Bool) async -> SkyImageFetchOutcome
    /// 一覧に出す縮小画像を、通信せずに取り出す（7.1・7.11・14.5）。メモリの上だけで持ち、端末に保存しない
    /// - Returns: 取り出せないとき・全写真の許可でないときは nil
    func thumbnail(for id: SkyPhotoID, pixelSize: CGSize) async -> UIImage?
}

/// PhotoKit を呼ぶ側の、読む操作の約束。門の中でだけ呼ばれる（呼ぶのは SkyPhotoLibraryReader だけ）
protocol SkyPhotoKitReadingBackend: Sendable {
    /// スキャンの対象を取り出す（許可は門が確かめ済み）
    func fetchScanTargets(scope: SkyScanScope) -> [SkyPhotoID]
    /// 今もある写真を取り出す（許可は門が確かめ済み）
    func fetchExistingIDs(among ids: Set<SkyPhotoID>) -> Set<SkyPhotoID>
    /// 判定用の画像を取り出す（許可は門が確かめ済み）
    func fetchClassificationImage(for id: SkyPhotoID, longSide: Int, acceptsDegraded: Bool) async -> SkyImageFetchOutcome
    /// 縮小画像を取り出す（許可は門が確かめ済み）
    func fetchThumbnail(for id: SkyPhotoID, pixelSize: CGSize) async -> UIImage?
}

/// 読む操作を、門（SkyPhotoKitGate）を通して呼ぶ読み手
///
/// - どの操作も、門の callPhotoKit の中でだけ PhotoKit を呼ぶ側に触れる
/// - 投げる操作（スキャンの対象・今もある写真）は、門のエラーをそのまま投げる（nil や空の値に直さない）
/// - 投げない操作（判定用の画像・縮小画像）は、門のエラーを判定用の画像では failed（読んだ状態のまま）に、
///   縮小画像では nil に直す
struct SkyPhotoLibraryReader<Backend: SkyPhotoKitReadingBackend>: SkyPhotoLibraryReading {
    /// 門。PhotoKit を呼ぶ側は門の中にしまい込み、この型には持たない
    private let gate: SkyPhotoKitGate<Backend>

    init(permission: any SkyLibraryPermissionProviding, backend: Backend) {
        gate = SkyPhotoKitGate(permission: permission, backend: backend)
    }

    func scanTargets(scope: SkyScanScope) async throws -> [SkyPhotoID] {
        try await gate.callPhotoKit { backend in backend.fetchScanTargets(scope: scope) }
    }

    func existingIDs(among ids: Set<SkyPhotoID>) async throws -> Set<SkyPhotoID> {
        try await gate.callPhotoKit { backend in backend.fetchExistingIDs(among: ids) }
    }

    func classificationImage(for id: SkyPhotoID, longSide: Int, acceptsDegraded: Bool) async -> SkyImageFetchOutcome {
        do {
            return try await gate.callPhotoKit { backend in
                await backend.fetchClassificationImage(for: id, longSide: longSide, acceptsDegraded: acceptsDegraded)
            }
        } catch {
            // 投げるのは門だけ（許可が足りない・読んだ状態つき）。状態を付けたまま failed に入れる。
            // 本機能のエラーでないものは来ない作りだが、来たら取り出しの失敗として扱う
            return .failed((error as? SkyAlbumError) ?? .loadFailed(.other))
        }
    }

    func thumbnail(for id: SkyPhotoID, pixelSize: CGSize) async -> UIImage? {
        // 門のエラー（許可が足りない）は「出せる縮小画像が無い」として nil にする
        try? await gate.callPhotoKit { backend in
            await backend.fetchThumbnail(for: id, pixelSize: pixelSize)
        }
    }
}

// MARK: - アルバムの操作

/// 専用アルバムの今の様子（8.3・8.13・8.16）。名前は写真アプリで変えられた今の名前（8.12）
///
/// - memberIDs は、アルバムに入っている写真の識別子（非表示にしただけの写真も入れる）
/// - 名前は伏せない（14.6 の一覧に名前は無い）。ログに補間しないのは呼び手の決まり（設計の Monitoring の行）
struct SkyAlbumSnapshot: Equatable, Sendable {
    let id: SkyAlbumID
    let title: String
    let memberIDs: Set<SkyPhotoID>
}

/// 名前で探したアルバムの要約（8.6 で、使うか新しく作るかを選ばせるため）
///
/// - photoCount は、中身と同じ条件で取り出した数（目安の数 estimatedAssetCount は使わない）
struct SkyAlbumSummary: Equatable, Sendable {
    let id: SkyAlbumID
    let title: String
    let photoCount: Int
}

/// 専用アルバムの操作（8.1・8.3〜8.7・8.21）。本物は SkyPhotoLibraryAssembly.liveAlbums()
///
/// タスク 8.4 で足したのは album・albums・createAlbum の 3 つ。写真を加える・外すはタスク 8.5 で足す。
/// - フォルダを作る操作・ほかのアルバムの名前や中身を変える操作・アルバムを消す操作を持たない（8.5・8.21・9.4）
/// - 名前で探す操作は、アルバム ID が無いときに同じ名前を見つけるためだけに使う（8.6）。
///   名前の一致だけで使うかは呼び手（出口）の決まりで、ここでは使わない（8.4）
protocol SkyAlbumAccessing: Sendable {
    /// アルバム ID で専用アルバムを読む（8.3・8.7）
    /// - Returns: 全写真の許可があって、その ID の通常のアルバムがライブラリに無いときだけ nil（8.8）
    /// - Throws: 全写真の許可でなければ permissionInsufficient(読んだ状態)。nil に直さない
    ///   （nil は「消えた」の意味になり、消えたことの表示と作り直しへ進んでしまうため）
    func album(id: SkyAlbumID) async throws -> SkyAlbumSnapshot?
    /// 名前が同じ通常のアルバムを探す（8.6・8.7）。取り出した順のまま返す
    /// - Throws: 全写真の許可でなければ permissionInsufficient(読んだ状態)。空の配列に直さない
    ///   （空の配列は「同じ名前が無い」の意味になり、作る側へ進んでしまうため）
    func albums(titled title: String) async throws -> [SkyAlbumSummary]
    /// 通常のアルバムを 1 つ作り、仮の印から取り出したアルバム ID を返す（8.1）。写真は加えない
    /// - Throws: 全写真の許可でなければ permissionInsufficient(読んだ状態)。作れなければ createFailed(種類)
    func createAlbum(titled title: String) async throws -> SkyAlbumID
}

/// PhotoKit を呼ぶ側の、アルバムの操作の約束。門の中でだけ呼ばれる（呼ぶのは SkyAlbumAccessor だけ）
protocol SkyPhotoKitAlbumBackend: Sendable {
    /// ID でアルバムを読む（許可は門が確かめ済み）
    func fetchAlbum(id: SkyAlbumID) -> SkyAlbumSnapshot?
    /// 名前が同じ通常のアルバムを探す（許可は門が確かめ済み）
    func fetchAlbums(titled title: String) -> [SkyAlbumSummary]
    /// 1 回の変更でアルバムを作り、仮の印の識別子をそのまま返す（許可は門が確かめ済み）
    /// - Returns: 変更の処理が印を残さなかったら nil
    /// - Throws: PhotoKit のエラーをそのまま（本機能の種類に直すのは SkyAlbumAccessor）
    func performAlbumCreation(titled title: String) async throws -> String?
}

/// アルバムの操作を、門（SkyPhotoKitGate）を通して呼ぶ側
///
/// - どの操作も、門の callPhotoKit の中でだけ PhotoKit を呼ぶ側に触れる
/// - 門のエラーはそのまま投げる（nil・空の配列・createFailed に直さない）
/// - 作るときの PhotoKit のエラーは、門の処理の中で createFailed(種類) に直す（門のエラーを包まないため）。
///   仮の印が無い・空なら createFailed(other)。頼み直さない（2 つ目のアルバムを作らないため）
struct SkyAlbumAccessor<Backend: SkyPhotoKitAlbumBackend>: SkyAlbumAccessing {
    /// 門。PhotoKit を呼ぶ側は門の中にしまい込み、この型には持たない
    private let gate: SkyPhotoKitGate<Backend>

    init(permission: any SkyLibraryPermissionProviding, backend: Backend) {
        gate = SkyPhotoKitGate(permission: permission, backend: backend)
    }

    func album(id: SkyAlbumID) async throws -> SkyAlbumSnapshot? {
        try await gate.callPhotoKit { backend in backend.fetchAlbum(id: id) }
    }

    func albums(titled title: String) async throws -> [SkyAlbumSummary] {
        try await gate.callPhotoKit { backend in backend.fetchAlbums(titled: title) }
    }

    func createAlbum(titled title: String) async throws -> SkyAlbumID {
        try await gate.callPhotoKit { backend in
            let placeholder: String?
            do {
                placeholder = try await backend.performAlbumCreation(titled: title)
            } catch {
                // PhotoKit のエラーは種類だけにする（14.3）。ここは門を通った後なので、門のエラーは来ない
                throw SkyAlbumError.createFailed(SkyPhotoKitFailure(error))
            }
            guard let raw = placeholder, !raw.isEmpty else {
                throw SkyAlbumError.createFailed(.other)
            }
            return SkyAlbumID(rawValue: raw)
        }
    }
}
