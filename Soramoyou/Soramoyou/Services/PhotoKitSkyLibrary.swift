//
//  PhotoKitSkyLibrary.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの、本物の PhotoKit を呼ぶ側（Kiro sky-photo-auto-album タスク 8.1・8.2・設計の「PhotoKitの窓口」の節）
//
//  タスク 8.1 で作ったのは、本物の許可の口。タスク 8.2 で、写真を読む操作（スキャンの対象・今もある写真）と、
//  本物の組み立ての口を足した。画像・アルバム・書き込みの操作は、タスク 8.3〜8.5 でこのファイルに足す
//  （足す操作は、SkyPhotoLibraryGateway.swift の門 SkyPhotoKitGate を通して呼ばれる形にする）。
//
//  - 本物の許可の口と、写真ライブラリを読む本物の操作は、単体テストでは呼ばない
//    （テストはアプリの中で動くので、触ると OS の許可の画面で止まりうる）
//  - 取り出す条件を組む関数（SkyScanFetchRules）は、PHFetchOptions を組むだけ・取り出した行から選ぶだけで、
//    写真ライブラリに触れない。こちらは単体テストで呼ぶ
//  - 本物の読む操作（PhotoKitSkyLibraryReadingBackend）はこのファイルの外から作れない。外へ出すのは、
//    組み立ての口（SkyPhotoLibraryAssembly）が門で包んだ読み手だけ（門を通さずに PhotoKit に触れないため）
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

// MARK: - 取り出す条件（写真ライブラリに触れない・単体テストで呼ぶ）

/// スキャンの対象と、今もある写真を取り出す条件（2.7〜2.11・5.13・9.9・D1・D3・D19）
///
/// 既定値は SDK のヘッダー（PHFetchOptions.h・PHAsset.h）と公式の頁で確かめた（2026-11-26）。
/// 非表示の写真とバーストの残りは既定で入らない。取り出す元の種類は既定が「なし」で、そのときは問い合わせの
/// 種類から推し量られる。既定に頼らず、どれも明示して写す
enum SkyScanFetchRules {
    /// 取り出した 1 枚の行（識別子と細かい種類だけ。写真の本体・位置情報・撮影日時は持たない・2.8）
    struct Row: Equatable, Sendable {
        let id: SkyPhotoID
        let mediaSubtypes: PHAssetMediaSubtype
    }

    /// スキャンの対象を取り出す条件を組む
    ///
    /// - 取り出す元は自分のライブラリ。共有アルバム（typeCloudShared）は入れない（2.7）。
    ///   パソコンから同期した写真（typeiTunesSynced）は範囲の値で決める（D19）
    /// - iCloud 共有写真ライブラリの写真がどの種類で返るかは、公式の頁に無い（段階1の実機の確かめで見る・2.9）
    /// - 静止画だけにする（動画を外す・2.7）。Live Photo は静止画の種類なので残る（2.10・D1 の外す・入れるは selectScanTargets）
    /// - 新しい順（撮影日時の新しい方から・5.13）。撮影日時は並べる条件に使うだけで、外へ出さない
    /// - 枚数の上限は fetchLimit に入れない（スクリーンショットを外した後に数えるため・2.11）
    /// - 述語は、公式の頁の表にあるキー（mediaType・creationDate）だけで組む（表に無い述語は実行時の例外になる）
    static func scanFetchOptions(for scope: SkyScanScope) -> PHFetchOptions {
        let options = PHFetchOptions()

        var sources: PHAssetSourceType = .typeUserLibrary
        if scope.includesComputerSyncedPhotos {
            sources.insert(.typeiTunesSynced)
        }
        options.includeAssetSourceTypes = sources

        // 既定はどちらも「入れない」だが、範囲の値をそのまま写す（D19）
        options.includeHiddenAssets = scope.includesHiddenPhotos
        options.includeAllBurstAssets = scope.includesNonRepresentativeBurstPhotos

        let image = PHAssetMediaType.image.rawValue
        if let earliest = scope.createdOnOrAfter {
            // 期間の上限は、範囲に日付があるときだけ足す（決めた値は nil＝上限なし・5.13）
            options.predicate = NSPredicate(format: "mediaType == %d AND creationDate >= %@", image, earliest as NSDate)
        } else {
            // 形は試作で実機を通ったものと同じ
            options.predicate = NSPredicate(format: "mediaType == %d", image)
        }

        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        return options
    }

    /// 取り出した行（新しい順）から、スキャンの対象を選ぶ
    ///
    /// - スクリーンショットは判定の前に外し、枚数にも数えない（2.11・D3）
    /// - Live Photo は範囲の値で入れる・外す（2.10・D1）
    /// - 枚数の上限は、外した後に数える。nil は上限なし（5.13・D2）
    /// - 並びは変えない（新しい順は取り出す条件で決まる）
    static func selectScanTargets(from rows: [Row], scope: SkyScanScope) -> [SkyPhotoID] {
        var targets: [SkyPhotoID] = []
        for row in rows {
            if scope.excludesScreenshots, row.mediaSubtypes.contains(.photoScreenshot) {
                continue
            }
            if !scope.includesLivePhotos, row.mediaSubtypes.contains(.photoLive) {
                continue
            }
            if let limit = scope.maximumCount, targets.count >= limit {
                break
            }
            targets.append(row.id)
        }
        return targets
    }

    /// 今もある写真を確かめる条件を組む（9.9・10.12）
    ///
    /// 今もライブラリにあるかを見るだけなので、スキャンの範囲を掛けない。
    /// 非表示にしただけの写真・バーストの残り・同期した写真を「消えた」にしない（消えたにすると記録から取り除かれる）。
    /// ヘッダーには識別子での取得は既定で非表示も含むとあるが、条件を渡すときの扱いは書かれていないので明示する
    static func existenceFetchOptions() -> PHFetchOptions {
        let options = PHFetchOptions()
        options.includeHiddenAssets = true
        options.includeAllBurstAssets = true
        options.includeAssetSourceTypes = [.typeUserLibrary, .typeCloudShared, .typeiTunesSynced]
        return options
    }
}

// MARK: - 本物の読む操作（このファイルの外から作れない）

/// 本物の PhotoKit で写真を読む側。門の中でだけ呼ばれる（作るのは SkyPhotoLibraryAssembly だけ）
private struct PhotoKitSkyLibraryReadingBackend: SkyPhotoKitReadingBackend {
    func fetchScanTargets(scope: SkyScanScope) -> [SkyPhotoID] {
        let assets = PHAsset.fetchAssets(with: SkyScanFetchRules.scanFetchOptions(for: scope))
        var rows: [SkyScanFetchRules.Row] = []
        rows.reserveCapacity(assets.count)
        assets.enumerateObjects { asset, _, _ in
            // 識別子と細かい種類だけを取り出す。PHAsset は外へ出さない（2.8）
            rows.append(SkyScanFetchRules.Row(id: SkyPhotoID(rawValue: asset.localIdentifier), mediaSubtypes: asset.mediaSubtypes))
        }
        return SkyScanFetchRules.selectScanTargets(from: rows, scope: scope)
    }

    func fetchExistingIDs(among ids: Set<SkyPhotoID>) -> Set<SkyPhotoID> {
        // 確かめる写真が無ければ PhotoKit を呼ばない（許可は門が読み済み）
        guard !ids.isEmpty else { return [] }
        let assets = PHAsset.fetchAssets(
            withLocalIdentifiers: ids.map(\.rawValue),
            options: SkyScanFetchRules.existenceFetchOptions()
        )
        var found: Set<SkyPhotoID> = []
        assets.enumerateObjects { asset, _, _ in
            found.insert(SkyPhotoID(rawValue: asset.localIdentifier))
        }
        // 渡した識別子の中だけを返す
        return found.intersection(ids)
    }
}

// MARK: - 本物の組み立て（ここ 1 か所）

/// 本物の窓口を組む口。PhotoKit を呼ぶ側はここで作って門に預け、外へは門で包んだ読み手だけを返す
enum SkyPhotoLibraryAssembly {
    /// 本物の読み手（使うのはスキャン・タスク 9 から）
    static func liveReader() -> any SkyPhotoLibraryReading {
        SkyPhotoLibraryReader(permission: PhotoKitSkyLibraryPermission(), backend: PhotoKitSkyLibraryReadingBackend())
    }
}
