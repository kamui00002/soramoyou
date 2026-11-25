//
//  SkyPhotoLibraryGateway.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの PhotoKit の窓口（Kiro sky-photo-auto-album タスク 8.1・設計の「PhotoKitの窓口」の節）
//
//  タスク 8.1 で作ったのは、許可の口の約束と、PhotoKit を呼ぶ前の門の 2 つだけ。
//  写真を取り出す・画像を取り出す・アルバムを読む・書くの操作は、タスク 8.2〜8.5 でこのファイルに足す。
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
