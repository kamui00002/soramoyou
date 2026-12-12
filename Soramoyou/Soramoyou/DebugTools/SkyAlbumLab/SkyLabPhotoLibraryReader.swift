//
//  SkyLabPhotoLibraryReader.swift
//  Soramoyou
//
//  空写真の自動アルバム（段階0・PoC）の、写真ライブラリを「読むだけ」の窓口と許可の門 ⭐️
//  （Kiro sky-photo-auto-album タスク 1.1）
//
//  - 窓口は読む操作だけを持つ。アルバムの作成・写真の追加・変更・削除の操作は持たない（1.1）
//  - どのメソッドも呼ばれるたびに許可の状態を読み直し、全写真の許可（authorized）でなければ
//    PhotoKit を呼ばずに止める。覚えておかない（許可は途中で変わりうる。limited も止める）
//  - ここでは OS の許可の画面を出さない。全写真の許可は、PoC の画面（SkyClassifierPoCView・タスク 2.2）の
//    Debug だけのボタンを開発者が押して、既存の利用目的の文のまま得る（写真の選択では全写真の許可にならない）
//  - ネットワークを使わない。端末に無い写真は iCloud だけとして扱う（1.15）
//  - PHAsset・PHAssetCollection・位置情報・撮影日時を外に出さない。識別子をログに出さない
//  - ファイル全体を DEBUG だけにする（App Store に出す版には入らない）
//

#if DEBUG
    import CoreGraphics
    import Foundation
    import Photos
    import UIKit

    /// PoC が使う窓口。読むだけ
    protocol SkyLabPhotoReading: Sendable {
        /// 評価用の区分ごとのアルバムの写真（D18）
        func photoIDs(inAlbumTitled title: String) async throws -> [SkyPhotoID]
        func classificationImage(for id: SkyPhotoID, longSide: Int, acceptsDegraded: Bool) async throws -> SkyLabImageOutcome
    }

    /// PhotoKit を実際に呼ぶ側。テストでは偽物に替える
    protocol SkyLabPhotoKitBackend: Sendable {
        func photoIDs(inAlbumTitled title: String) async throws -> [SkyPhotoID]
        func classificationImage(for id: SkyPhotoID, longSide: Int, acceptsDegraded: Bool) async throws -> SkyLabImageOutcome
    }

    /// 許可の門。呼ばれるたびに許可を読み、authorized 以外なら backend を呼ばずに止める
    struct SkyLabGatedPhotoReader: SkyLabPhotoReading {
        private let authorization: @Sendable () -> SkyLibraryAuthorization
        private let backend: SkyLabPhotoKitBackend

        init(authorization: @escaping @Sendable () -> SkyLibraryAuthorization, backend: SkyLabPhotoKitBackend) {
            self.authorization = authorization
            self.backend = backend
        }

        /// 本物の組み立て。許可は OS の画面を出さずに読むだけ
        static func live() -> SkyLabGatedPhotoReader {
            SkyLabGatedPhotoReader(
                authorization: { SkyLibraryAuthorization(PHPhotoLibrary.authorizationStatus(for: .readWrite)) },
                backend: PhotoKitLabBackend()
            )
        }

        private func requireFullAccess() throws {
            let state = authorization()
            guard state == .authorized else {
                throw SkyLabReadError.permissionInsufficient(state)
            }
        }

        func photoIDs(inAlbumTitled title: String) async throws -> [SkyPhotoID] {
            try requireFullAccess()
            return try await backend.photoIDs(inAlbumTitled: title)
        }

        func classificationImage(for id: SkyPhotoID, longSide: Int, acceptsDegraded: Bool) async throws -> SkyLabImageOutcome {
            try requireFullAccess()
            return try await backend.classificationImage(for: id, longSide: longSide, acceptsDegraded: acceptsDegraded)
        }
    }

    /// 本物の PhotoKit 実装。単体テストでは呼ばない（実機・テスト端末の PoC だけで使う）
    struct PhotoKitLabBackend: SkyLabPhotoKitBackend {
        func photoIDs(inAlbumTitled title: String) async throws -> [SkyPhotoID] {
            // 名前の絞り込みは Swift 側で行う（述語に名前を渡さない）
            let collections = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil)
            var matched: [PHAssetCollection] = []
            collections.enumerateObjects { collection, _, _ in
                if collection.localizedTitle == title { matched.append(collection) }
            }
            guard !matched.isEmpty else { throw SkyLabReadError.albumNotFound }
            guard matched.count == 1 else { throw SkyLabReadError.albumAmbiguous(count: matched.count) }

            let options = PHFetchOptions()
            options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
            // 取得元を明示する（既定値は公式の頁に無い）。iCloud 共有写真ライブラリの写真の扱いは
            // 未確認なので、段階1の実機の確かめで見る
            options.includeAssetSourceTypes = [.typeUserLibrary]
            let assets = PHAsset.fetchAssets(in: matched[0], options: options)
            var ids: [SkyPhotoID] = []
            assets.enumerateObjects { asset, _, _ in
                ids.append(SkyPhotoID(rawValue: asset.localIdentifier))
            }
            return ids
        }

        func classificationImage(for id: SkyPhotoID, longSide: Int, acceptsDegraded: Bool) async throws -> SkyLabImageOutcome {
            let fetched = PHAsset.fetchAssets(withLocalIdentifiers: [id.rawValue], options: nil)
            guard let asset = fetched.firstObject else { return .unavailable }

            let options = PHImageRequestOptions()
            // ネットワークを使わない（1.15）。端末に無ければ画像が来ず、InCloud が true になる
            options.isNetworkAccessAllowed = false
            options.isSynchronous = false
            options.resizeMode = .exact
            options.deliveryMode = acceptsDegraded ? .fastFormat : .highQualityFormat
            let target = CGSize(width: longSide, height: longSide)

            return await withCheckedContinuation { (continuation: CheckedContinuation<SkyLabImageOutcome, Never>) in
                // requestImage はハンドラーを複数回呼びうる。継続は必ず 1 回だけ resume する
                let once = ResumeOnce()
                PHImageManager.default().requestImage(
                    for: asset, targetSize: target, contentMode: .aspectFit, options: options
                ) { image, info in
                    let degraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                    // 最高品質を求めたときは、縮小版の途中結果を無視して最終の 1 回を待つ
                    if degraded, !acceptsDegraded { return }
                    guard once.claim() else { return }

                    let inCloud = (info?[PHImageResultIsInCloudKey] as? Bool) ?? false
                    let cancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
                    let failed = info?[PHImageErrorKey] != nil
                    if image == nil, inCloud {
                        continuation.resume(returning: .inCloudOnly)
                    } else if cancelled || failed || image == nil {
                        continuation.resume(returning: .unavailable)
                    } else if let image, let cgImage = image.cgImage {
                        continuation.resume(returning: .image(SkyClassificationImage(
                            cgImage: cgImage,
                            orientation: CGImagePropertyOrientation(image.imageOrientation),
                            isDegraded: degraded
                        )))
                    } else {
                        continuation.resume(returning: .unavailable)
                    }
                }
            }
        }
    }

    /// 継続を 1 回だけ resume するための旗（ロックで守る）
    private final class ResumeOnce: @unchecked Sendable {
        private let lock = NSLock()
        private var used = false

        /// 初めて呼ばれたときだけ true
        func claim() -> Bool {
            lock.lock(); defer { lock.unlock() }
            if used { return false }
            used = true
            return true
        }
    }

    // Release に入らないことを確かめる目印（タスク 2.3。決まりは SkyAlbumLabMarks の説明）
    extension SkyAlbumLabMarks {
        static let reader = "SKYALBUMLAB-MARK-READER"
    }
#endif
