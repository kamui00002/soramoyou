//
//  PhotoKitSkyLibrary.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの、本物の PhotoKit を呼ぶ側（Kiro sky-photo-auto-album タスク 8.1・設計の「PhotoKitの窓口」の節）
//
//  タスク 8.1 で作ったのは、本物の許可の口だけ。PhotoKit を呼ぶ側の操作は、タスク 8.2〜8.5 でこのファイルに足す
//  （足す操作は、SkyPhotoLibraryGateway.swift の門 SkyPhotoKitGate を通して呼ばれる形にする）。
//
//  - 単体テストでは呼ばない（テストはアプリの中で動くので、触ると OS の許可の画面で止まりうる）
//  - 許可は全写真（.readWrite）の段で読む・求める。写真の保存で使う既存の .addOnly には触れない（4.18）
//

import Foundation
import Photos

/// 本物の許可の口（4.2・4.3）
struct PhotoKitSkyLibraryPermission: SkyLibraryPermissionProviding {
    /// 今の全写真の許可の状態を読む（読むだけで、OS の画面を出す操作ではない）
    func currentStatus() -> SkyLibraryAuthorization {
        // 引数の無い authorizationStatus() は使わない。SDK の説明によると、限定アクセスでも
        // authorized を返すので、門が限定アクセスを止められなくなる
        SkyLibraryAuthorization(PHPhotoLibrary.authorizationStatus(for: .readWrite))
    }

    /// 全写真の許可を求める。本機能でこれを呼ぶのは、説明の「続ける」の 1 か所だけにする（4.2・4.3）
    func requestFullAccess() async -> SkyLibraryAuthorization {
        await SkyLibraryAuthorization(PHPhotoLibrary.requestAuthorization(for: .readWrite))
    }
}
