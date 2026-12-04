//
//  ImagePickerService.swift
//  Soramoyou
//
//  Created on 2025-12-06.
//

import os
import Photos
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

private let logger = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "com.soramoyou.photo-editor",
    category: "ImagePickerService"
)

/// PHPickerViewControllerをSwiftUIで使用するためのUIViewControllerRepresentable
///
/// `pickedMetadata` には選択された各画像に対応する PHAsset 由来の外部編集情報を
/// 同じ index で格納する（写真Appで編集済みバッジ表示用）。⭐️ Issue #4
/// Photos ライブラリへのアクセス権限が無い場合や、PHAsset を解決できない場合は
/// 各要素は nil となる。
struct ImagePicker: UIViewControllerRepresentable {
    @Binding var selectedImages: [UIImage]
    @Binding var pickedMetadata: [ExternalEditInfo?]
    let maxSelectionCount: Int
    let onSelectionComplete: (() -> Void)?
    /// 読み込めなかった写真があったときに、その枚数を渡して呼ぶ（無ければ呼ばない）。
    /// 以前は読み込めない写真を黙って捨てていたため、利用者には「選んだのに出てこない」としか
    /// 見えなかった。画面側でメッセージを出せるように枚数を伝える。
    let onLoadFailure: ((Int) -> Void)?
    /// 元ファイルの EXIF（撮影日時）読み取りに使うサービス。テストで差し替えられるよう注入する。
    let imageService: ImageServiceProtocol

    /// メタデータのバインディングを必要としない呼び出し（プロフィール画像選択など）も
    /// 互換に保つためデフォルトの `.constant([])` を提供する。
    /// `imageService` も既定値付きなので、既存の 3 呼び出し元（PostView / UseRecipeButton /
    /// ProfileEditView）は無改修で通る。
    init(
        selectedImages: Binding<[UIImage]>,
        pickedMetadata: Binding<[ExternalEditInfo?]> = .constant([]),
        maxSelectionCount: Int,
        onSelectionComplete: (() -> Void)? = nil,
        onLoadFailure: ((Int) -> Void)? = nil,
        imageService: ImageServiceProtocol = ImageService()
    ) {
        self._selectedImages = selectedImages
        self._pickedMetadata = pickedMetadata
        self.maxSelectionCount = maxSelectionCount
        self.onSelectionComplete = onSelectionComplete
        self.onLoadFailure = onLoadFailure
        self.imageService = imageService
    }

    func makeUIViewController(context: Context) -> PHPickerViewController {
        // PHPhotoLibrary.shared() を渡すことで `result.assetIdentifier` が取得できる。
        // これがないと PHAsset を解決できず、写真Appで編集済みバッジが表示できない。
        var configuration = PHPickerConfiguration(photoLibrary: .shared())
        // 写真に加えてパノラマも一覧に並べる。`.images` だけだと、写真アプリで「パノラマ」に
        // 分類された写真が一覧に出てこなかった（2026-12-04 利用者の iPhone で確認。
        // メモアプリの写真選択には並ぶのに、そらもようの一覧には無かった）。
        // `.images` が本当はパノラマを含んでいても、足すだけなので何も減らない。
        configuration.filter = .any(of: [.images, .panoramas])
        configuration.selectionLimit = maxSelectionCount
        configuration.preferredAssetRepresentationMode = .current

        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {
        // 更新は不要
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let parent: ImagePicker

        init(_ parent: ImagePicker) {
            self.parent = parent
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            picker.dismiss(animated: true)

            guard !results.isEmpty else {
                return
            }

            // 選択された画像とメタ情報を順序を保って非同期に読み込む
            Task {
                var loadedImages: [UIImage] = []
                var loadedMetadata: [ExternalEditInfo?] = []
                // 読み込めなかった写真の枚数（最後に画面へ伝える）
                var failedCount = 0

                for result in results {
                    let provider = result.itemProvider
                    guard provider.hasItemConformingToTypeIdentifier(UTType.image.identifier)
                        || provider.canLoadObject(ofClass: UIImage.self)
                    else {
                        logger.error("画像として読めない項目が選ばれました")
                        failedCount += 1
                        continue
                    }

                    // ① 元ファイルを開き、EXIF の撮影日時を読む。あわせて、パノラマのような
                    //    巨大な写真（長辺が上限超え）だけは、ここで縮小した画像を作る。
                    //    UIImage は EXIF を保持しないため、撮影日時は元バイト列に触れるここで読み切る。
                    //    読めなければ nil（下で PHAsset.creationDate に補完される）。
                    let readout = await self.readSourceFile(from: provider, mode: .onlyIfOversized)
                    var image = readout.image

                    // ② 通常の大きさの写真は、これまでどおり UIImage として読む。
                    if image == nil {
                        do {
                            image = try await self.loadImage(from: provider)
                        } catch {
                            logger.error("画像の読み込みに失敗しました: \(error.localizedDescription)")
                        }
                    }

                    // ③ ②が失敗したら、元ファイルから作り直す（縮小つきなので巨大な写真でも読める）。
                    if image == nil {
                        image = await self.readSourceFile(from: provider, mode: .always).image
                    }

                    guard let image else {
                        logger.error("元ファイルからも画像を作れませんでした")
                        failedCount += 1
                        continue
                    }
                    loadedImages.append(image)

                    // PHAsset から外部編集情報を抽出（権限なし or 解決失敗でも EXIF 日時だけは運ぶ）
                    let meta = self.resolveExternalEditInfo(
                        from: result.assetIdentifier,
                        exifCapturedAt: readout.capturedAt
                    )
                    loadedMetadata.append(meta)
                }

                // Task の中で書き換えた var を MainActor.run へ渡すため、定数に写す
                let images = loadedImages
                let metadata = loadedMetadata
                let failures = failedCount
                await MainActor.run {
                    self.parent.selectedImages = images
                    self.parent.pickedMetadata = metadata
                    self.parent.onSelectionComplete?()
                    if failures > 0 {
                        self.parent.onLoadFailure?(failures)
                    }
                }
            }
        }

        private func loadImage(from provider: NSItemProvider) async throws -> UIImage {
            try await withCheckedThrowingContinuation { continuation in
                provider.loadObject(ofClass: UIImage.self) { object, error in
                    if let error {
                        continuation.resume(throwing: error)
                        return
                    }
                    if let image = object as? UIImage {
                        continuation.resume(returning: image)
                    } else {
                        continuation.resume(throwing: PhotoSelectionError.validationFailed)
                    }
                }
            }
        }

        /// 元ファイルを 1 回開いて読めたもの
        private struct SourceFileReadout {
            /// EXIF `DateTimeOriginal` 由来の撮影日時（無い・読めないときは nil）
            let capturedAt: Date?
            /// 元ファイルから作った画像（`mode` の方針で作らなかった・作れなかったときは nil）
            let image: UIImage?
        }

        /// 元ファイルを開き、EXIF の撮影日時と（方針に応じて）画像を読む。失敗しても throw しない。
        ///
        /// - `loadFileRepresentation` が渡す一時 URL は completion を抜けた時点で無効になる
        ///   （システムがファイルを消す）。そのため URL を外へ持ち出さず、completion の**中で同期に**
        ///   読み切り、結果（`Date` と `UIImage`）だけを持ち帰る。async 化しないのは意図的。
        /// - 画像は `PickedImageLoader` が ImageIO で作る。パノラマのような巨大な写真でも、
        ///   全体を展開せずに縮小した絵だけを作るので、少ないメモリで読める。
        /// - `loadFileRepresentation` は一時領域への書き出しを伴うため、iCloud にしか無い写真や
        ///   大きなファイルでは追加の待ちが出る可能性がある（未計測）。
        /// - 写真ライブラリ権限に依存しない（「選択した写真のみ」許可でも item provider から読める）。
        /// - EXIF を持たない（スクリーンショット等）・読み取り失敗は `capturedAt` が nil。呼び出し側が
        ///   `PHAsset.creationDate` に補完する。
        /// - Parameters:
        ///   - provider: 選ばれた写真の item provider
        ///   - mode: 画像を作る方針（巨大な写真だけ / 必ず）
        private func readSourceFile(
            from provider: NSItemProvider,
            mode: PickedImageLoader.DecodeMode
        ) async -> SourceFileReadout {
            let typeIdentifier = UTType.image.identifier
            guard provider.hasItemConformingToTypeIdentifier(typeIdentifier) else {
                return SourceFileReadout(capturedAt: nil, image: nil)
            }
            // `loadFileRepresentation` の completion は `@Sendable` で、`any ImageServiceProtocol` は
            // Sendable でないためそのままキャプチャすると警告になる。ImageService は `let` の
            // CIContext しか持たず、EXIF 読みはヘッダ I/O のみで共有状態に触れないので、
            // ここに限って unsafe を明示して渡す（プロトコル全体を Sendable にする変更は本 PR の範囲外）。
            nonisolated(unsafe) let imageService = self.parent.imageService
            return await withCheckedContinuation { continuation in
                provider.loadFileRepresentation(forTypeIdentifier: typeIdentifier) { url, error in
                    if let error {
                        logger.error("元ファイルの取得に失敗しました: \(error.localizedDescription)")
                        continuation.resume(returning: SourceFileReadout(capturedAt: nil, image: nil))
                        return
                    }
                    guard let url else {
                        continuation.resume(returning: SourceFileReadout(capturedAt: nil, image: nil))
                        return
                    }
                    // ⚠️ この closure を抜けると url は無効になる。ここで同期に読み切る。
                    var capturedAt: Date?
                    do {
                        capturedAt = try imageService.extractEXIFData(fileURL: url).capturedAt
                    } catch {
                        logger.debug("EXIF の読み取りに失敗しました: \(error.localizedDescription)")
                    }
                    let image = PickedImageLoader.loadImage(fileURL: url, mode: mode)
                    if image != nil, let size = PickedImageLoader.pixelSize(fileURL: url) {
                        // どの大きさの写真を元ファイルから作ったかを残す（パノラマの読み込み確認用）
                        logger.info("元ファイルから画像を作りました: \(size.width)x\(size.height)")
                    }
                    continuation.resume(returning: SourceFileReadout(capturedAt: capturedAt, image: image))
                }
            }
        }

        /// PHPickerResult.assetIdentifier から PHAsset を解決し、外部編集情報を抽出する。
        /// 権限なし・解決失敗時は、EXIF 由来の撮影日時があればそれだけを載せた
        /// `ExternalEditInfo` を返す（撮影日時は写真ライブラリ権限に依存しないため、
        /// ここで捨てると「選択した写真のみ」許可のユーザーで撮影日時が消える）。
        /// EXIF も無ければ従来どおり nil（バッジを出さないだけで、画像自体は使える）。
        private func resolveExternalEditInfo(from identifier: String?, exifCapturedAt: Date?) -> ExternalEditInfo? {
            // PHAsset を解決できない 3 経路（識別子なし / 権限なし / fetch 空）の共通フォールバック
            let exifOnly = exifCapturedAt.map { ExternalEditInfo(hasAdjustments: false, exifCapturedAt: $0) }

            guard let identifier, !identifier.isEmpty else {
                return exifOnly
            }

            // 権限ステータス確認（読み取り権限がなければ PHAsset.fetchAssets はからの結果になる）
            let status: PHAuthorizationStatus = if #available(iOS 14, *) {
                PHPhotoLibrary.authorizationStatus(for: .readWrite)
            } else {
                PHPhotoLibrary.authorizationStatus()
            }
            switch status {
            case .authorized, .limited:
                break
            default:
                logger.debug("写真ライブラリ権限なし。外部編集情報の取得をスキップします")
                return exifOnly
            }

            let fetched = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil)
            guard let asset = fetched.firstObject else {
                return exifOnly
            }

            // 公開された PHAssetMediaSubtype のフラグのみで HDR/パノラマ/Live Photo を判定する。
            // 「写真Appで編集済み」かどうかの厳密判定は PHContentEditingInput の取得が必要だが、
            // それは非同期 API のためここでは扱わず、最低限「特殊撮影フラグの有無」だけ参照する。
            //
            // ⚠️ 重要：以前は `asset.value(forKey: "hasAdjustments")` という KVC で
            // 非公開プロパティを参照していたが、App Store Review Guidelines 2.5.1
            // (private API 利用禁止) のリスクがあったため削除した。
            let subtypes = asset.mediaSubtypes
            let isHDR = subtypes.contains(.photoHDR)
            let isLivePhoto = subtypes.contains(.photoLive)
            let isPanorama = subtypes.contains(.photoPanorama)

            // hasAdjustments は「公開メタで編集の痕跡が確認できるか」の弱い判定として残す。
            // 厳密には formatIdentifier が分かるまで「編集済み」ラベルは出さない方針
            // （ExternalEditInfo.badgeLabel の仕様参照）。
            let hasAdjustments = false // 公開 API では確定できないため false で固定

            // formatIdentifier は PHAdjustmentData が必要で、その取得には
            // requestContentEditingInput(with:completionHandler:) という非同期 API が必須。
            // 同期コンテキストのここでは取得できないため nil とする（バッジ表示は出さない方針）。
            let formatIdentifier: String? = nil

            return ExternalEditInfo(
                hasAdjustments: hasAdjustments,
                formatIdentifier: formatIdentifier,
                isHDR: isHDR,
                isLivePhoto: isLivePhoto,
                isPanorama: isPanorama,
                creationDate: asset.creationDate,
                modificationDate: asset.modificationDate,
                exifCapturedAt: exifCapturedAt
            )
        }
    }
}

/// 写真選択の状態を管理するViewModel
@MainActor
class PhotoSelectionViewModel: ObservableObject {
    @Published var selectedImages: [UIImage] = []
    /// 選択された各画像に対応する外部編集情報（写真Appバッジ表示用）⭐️ Issue #4
    @Published var pickedMetadata: [ExternalEditInfo?] = []
    @Published var isShowingImagePicker = false
    @Published var errorMessage: String?
    @Published var isLoading = false

    var maxSelectionCount: Int {
        didSet {
            // 最大選択数を超えている場合は、超過分を削除
            if selectedImages.count > maxSelectionCount {
                selectedImages = Array(selectedImages.prefix(maxSelectionCount))
            }
        }
    }

    private let imageService: ImageServiceProtocol

    init(
        maxSelectionCount: Int = 10,
        imageService: ImageServiceProtocol = ImageService()
    ) {
        self.maxSelectionCount = maxSelectionCount
        self.imageService = imageService
    }

    /// 最大選択数を更新
    func updateMaxSelectionCount(_ count: Int) {
        maxSelectionCount = count
    }

    /// 写真選択を開始
    func startPhotoSelection() {
        errorMessage = nil
        isShowingImagePicker = true
    }

    /// 選択された画像を検証
    func validateSelectedImages() async throws {
        guard !selectedImages.isEmpty else {
            throw PhotoSelectionError.noImagesSelected
        }

        guard selectedImages.count <= maxSelectionCount else {
            throw PhotoSelectionError.tooManyImages(maxCount: maxSelectionCount)
        }

        // 各画像のサイズとファイルサイズを検証
        for (index, image) in selectedImages.enumerated() {
            // 解像度の検証（最大2048x2048）
            let maxSize: CGFloat = 2048
            if image.size.width > maxSize || image.size.height > maxSize {
                // リサイズが必要
                let resizedImage = try await imageService.resizeImage(
                    image,
                    maxSize: CGSize(width: maxSize, height: maxSize)
                )
                selectedImages[index] = resizedImage
            }

            // ファイルサイズの検証（最大5MB）
            if let imageData = image.jpegData(compressionQuality: 1.0),
               imageData.count > 5 * 1024 * 1024
            {
                // 圧縮が必要
                let compressedData = try await imageService.compressImage(image, quality: 0.85)
                if let compressedImage = UIImage(data: compressedData) {
                    selectedImages[index] = compressedImage
                } else {
                    throw PhotoSelectionError.imageTooLarge(index: index + 1)
                }
            }
        }
    }

    /// 選択された画像をクリア
    func clearSelection() {
        selectedImages.removeAll()
        pickedMetadata.removeAll() // ⭐️ Issue #4: メタも同期してクリア
        errorMessage = nil
    }

    /// 画像を削除
    func removeImage(at index: Int) {
        guard index < selectedImages.count else { return }
        selectedImages.remove(at: index)
        // メタも同じ index で除去（既に範囲内ならば）
        if pickedMetadata.indices.contains(index) {
            pickedMetadata.remove(at: index)
        }
    }
}

// MARK: - PhotoSelectionError

enum PhotoSelectionError: LocalizedError {
    case noImagesSelected
    case tooManyImages(maxCount: Int)
    case imageTooLarge(index: Int)
    case validationFailed

    var errorDescription: String? {
        switch self {
        case .noImagesSelected:
            "画像が選択されていません"
        case let .tooManyImages(maxCount):
            "選択できる画像は最大\(maxCount)枚までです"
        case let .imageTooLarge(index):
            "\(index)枚目の画像のサイズが大きすぎます"
        case .validationFailed:
            "画像の検証に失敗しました"
        }
    }
}
