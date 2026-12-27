//
//  PhotoKitSkyLibrary.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの、本物の PhotoKit を呼ぶ側（Kiro sky-photo-auto-album タスク 8.1〜8.5・設計の「PhotoKitの窓口」の節）
//
//  タスク 8.1 で作ったのは、本物の許可の口。タスク 8.2 で、写真を読む操作（スキャンの対象・今もある写真）と、
//  本物の組み立ての口を足した。タスク 8.3 で、判定用の画像と縮小画像を取り出す操作を足した。
//  タスク 8.4 で、アルバムの操作（ID で読む・名前で探す・作る）を足した。タスク 8.5 で、写真を加える・外す操作と、
//  変更履歴の今の印を読む操作を足した。タスク 19.1 で、印から後の変更を読む操作を足した
//  （どの操作も、SkyPhotoLibraryGateway.swift の門 SkyPhotoKitGate を通して呼ばれる形にする）。
//
//  - 本物の許可の口と、写真ライブラリを読む本物の操作は、単体テストでは呼ばない
//    （テストはアプリの中で動くので、触ると OS の許可の画面で止まりうる）
//  - 取り出す条件を組む関数（SkyScanFetchRules）は、PHFetchOptions を組むだけ・取り出した行から選ぶだけで、
//    写真ライブラリに触れない。こちらは単体テストで呼ぶ
//  - 画像を頼む条件と、返ってきた 1 回から次の手を決める規則（SkyImageFetchRules）も、写真ライブラリに触れない。
//    頼む操作を引数で受けるので、単体テストでは偽物の頼み方で呼ぶ
//  - 判定用の画像と縮小画像は、PHImageManager から受け取ってメモリの上で渡すだけで、端末に保存しない
//    （キャッシュの管理者も使わない・7.11・14.5）
//  - アルバムの種類と名前で選ぶ規則（SkyAlbumFetchRules）も、取り出した行から選ぶだけで写真ライブラリに触れない
//  - 本物の読む操作（PhotoKitSkyLibraryReadingBackend）とアルバムの操作（PhotoKitSkyAlbumBackend）は、
//    このファイルの外から作れない。外へ出すのは、組み立ての口（SkyPhotoLibraryAssembly）が門で包んだ側だけ
//    （門を通さずに PhotoKit に触れないため）
//  - アルバムの操作は、作る・加える・外すだけ。フォルダの頼み・名前の書き換え・アルバムの削除・写真の削除と作成は
//    持たない（8.5・8.14・8.21・9.4）。加える・外すは、渡された ID の通常のアルバムの変更の頼みだけを作る
//  - 加える・外すかを決める規則（SkyAlbumWriteRules）も、写真ライブラリに触れない。こちらは単体テストで呼ぶ
//  - 許可は全写真（.readWrite）の段で読む・求める。写真の保存で使う既存の .addOnly には触れない（4.18）
//

import Foundation
import Photos
import UIKit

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
    /// バーストの残り・同期した写真を「消えた」にしない（消えたにすると記録から取り除かれる）。
    ///
    /// 非表示の写真も頼むが、返るとは限らない（2026-12-08 に直した説明）：
    /// - iOS 16 から、非表示のアルバムは見るのに認証が要る（設定は初めからオン）。オンの間は includeHiddenAssets が true でも、
    ///   OS は非表示の写真を返さない（公式の PHAsset.isHidden の頁）。だから初期設定の端末では、非表示にした写真は「消えた」と同じ扱いになる
    /// - true は、その認証をオフにした人の端末で、非表示にしただけの写真を「消えた」にしないために残す（案で利用者が承認した）
    /// - ヘッダーには識別子での取得は既定で非表示も含むとあるが、条件を渡すときの扱いは書かれていないので明示する
    static func existenceFetchOptions() -> PHFetchOptions {
        let options = PHFetchOptions()
        options.includeHiddenAssets = true
        options.includeAllBurstAssets = true
        options.includeAssetSourceTypes = [.typeUserLibrary, .typeCloudShared, .typeiTunesSynced]
        return options
    }
}

// MARK: - 画像を頼む条件と次の手（写真ライブラリに触れない・単体テストで呼ぶ）

/// 判定用の画像と縮小画像を頼む条件と、返ってきた 1 回から次の手を決める規則（6.1〜6.3・7.11・12.1・D14）
///
/// SDK のヘッダー（PHImageManager.h）で確かめたこと（2026-11-26）：
/// - 通信は既定で「しない」。既定に頼らず明示する（6.1）
/// - 高画質の形式も速い形式も、結果は 1 回だけ届く。速い形式の結果は縮小版のことがある
/// - inCloud の印は「通信を許して頼み直せば取れる」＝端末に無い、の意味
/// - 縮小版の印のキー（PHImageResultIsDegradedKey）は「後でもっと良い画像が届く」の意味で、速い形式の結果には
///   付かないことがある（試作の実機で、長辺約 120px の画像に付かなかった）。だから縮小版の印は、
///   どちらの段で取れたかでこの規則が付ける（キーは読まない）
enum SkyImageFetchRules {
    /// 頼む段（D14）。まず高画質で頼み、端末に無いときだけ縮小版を頼む
    enum Stage: String, Sendable, CaseIterable {
        case highQuality, degraded
    }

    /// 1 回の頼みの条件
    struct ImageRequest {
        let options: PHImageRequestOptions
        let targetSize: CGSize
        let contentMode: PHImageContentMode
    }

    /// 返ってきた 1 回を値に直したもの。エラーは種類だけにする（14.3）
    struct Attempt: Sendable {
        let image: UIImage?
        let isInCloud: Bool
        let isCancelled: Bool
        let failure: SkyPhotoKitFailure?
    }

    /// 次の手
    enum Step: Sendable {
        /// この画像を渡す。縮小版の段で取れたら isDegraded が真
        case deliver(UIImage, isDegraded: Bool)
        /// 縮小版の段で頼み直す（高画質の段で、端末に無く、縮小版を許すときだけ）
        case tryDegraded
        /// 端末に無い（6.2）
        case inCloudOnly
        /// 取り出せなかった（6.3）
        case failed(SkyAlbumError)
    }

    // MARK: 頼む条件

    /// 判定用の画像の条件（12.1・D14）
    /// - どちらの段も通信しない（6.1）。結果は非同期で 1 回
    /// - 高画質の段は高画質の形式、縮小版の段は速い形式（速い形式は試作が実機で使った形）
    /// - 長辺 longSide の正方形に、縦横比を保って収める。exact で大きさを絞る（12.1。形は試作と同じ）
    static func classificationRequest(stage: Stage, longSide: Int) -> ImageRequest {
        ImageRequest(
            options: requestOptions(stage: stage, resizeMode: .exact),
            targetSize: CGSize(width: longSide, height: longSide),
            contentMode: .aspectFit
        )
    }

    /// 縮小画像の条件（7.1・7.11）
    /// - どちらの段も通信しない。結果は非同期で 1 回。段ごとの形式は判定用と同じ
    /// - 一覧の枠を埋める形（aspectFill）。大きさは目安にして速く読む（resizeMode の fast＝既定値）
    static func thumbnailRequest(stage: Stage, pixelSize: CGSize) -> ImageRequest {
        ImageRequest(
            options: requestOptions(stage: stage, resizeMode: .fast),
            targetSize: pixelSize,
            contentMode: .aspectFill
        )
    }

    /// 段ごとの頼み方の条件
    private static func requestOptions(stage: Stage, resizeMode: PHImageRequestOptionsResizeMode) -> PHImageRequestOptions {
        let options = PHImageRequestOptions()
        // 通信しない（6.1）。端末に無ければ画像が来ず、inCloud の印が付く
        options.isNetworkAccessAllowed = false
        options.isSynchronous = false
        options.resizeMode = resizeMode
        switch stage {
        case .highQuality:
            options.deliveryMode = .highQualityFormat
        case .degraded:
            options.deliveryMode = .fastFormat
        }
        return options
    }

    // MARK: 返ってきた 1 回を読む

    /// 画像と情報の辞書から、返ってきた 1 回を値に直す。縮小版の印のキーは読まない（型の説明の 4 つ目の点）
    static func attempt(image: UIImage?, info: [AnyHashable: Any]?) -> Attempt {
        Attempt(
            image: image,
            isInCloud: (info?[PHImageResultIsInCloudKey] as? Bool) ?? false,
            isCancelled: (info?[PHImageCancelledKey] as? Bool) ?? false,
            failure: (info?[PHImageErrorKey] as? Error).map(SkyPhotoKitFailure.init)
        )
    }

    // MARK: 次の手

    /// 返ってきた 1 回から、次の手を決める（6.2・6.3・D14）
    ///
    /// どの組でも、終わりの手か「縮小版を頼む」を返す。「次の結果を待つ」は作らない
    /// （どちらの形式も結果は 1 回なので、待つと止まる）。見る順は試作と同じ。
    /// 1. 画像が無く inCloud：高画質の段で縮小版を許すなら縮小版を頼み、ほかは「iCloud だけ」。
    ///    エラーより先に見る（逆だと、iCloud だけの写真が取り出しの失敗に数えられる・6.4）
    /// 2. 取り消し：cancelled
    /// 3. エラー：種類に直して loadFailed（画像があっても失敗にする）
    /// 4. 画像が無い：loadFailed(other)
    /// 5. 画像がある：渡す。縮小版の段で取れたら縮小版の印を付ける
    /// エラー・取り消し・画像が無いだけでは、縮小版を頼まない（端末に無いときだけ縮小版を使う・D14）
    static func nextStep(after attempt: Attempt, stage: Stage, acceptsDegraded: Bool) -> Step {
        if attempt.image == nil, attempt.isInCloud {
            return stage == .highQuality && acceptsDegraded ? .tryDegraded : .inCloudOnly
        }
        if attempt.isCancelled {
            return .failed(.cancelled)
        }
        if let failure = attempt.failure {
            return .failed(.loadFailed(failure))
        }
        guard let image = attempt.image else {
            return .failed(.loadFailed(.other))
        }
        return .deliver(image, isDegraded: stage == .degraded)
    }

    /// D14 の順で頼み、採った手を返す。request は、その段で 1 回頼み、返ってきた 1 回を返す
    /// - 高画質の段で取れた・失敗した・縮小版を許さないときは、縮小版の段を頼まない
    static func fetch(acceptsDegraded: Bool, request: (Stage) async -> Attempt) async -> Step {
        let firstAttempt = await request(.highQuality)
        let first = nextStep(after: firstAttempt, stage: .highQuality, acceptsDegraded: acceptsDegraded)
        guard case .tryDegraded = first else { return first }
        let secondAttempt = await request(.degraded)
        return nextStep(after: secondAttempt, stage: .degraded, acceptsDegraded: acceptsDegraded)
    }

    // MARK: 結果に直す

    /// 採った手を、判定用の画像の結果に直す
    /// - 画像は CGImage と向きにして渡す（向きは直さない。判定の部品が向きを受け取る）
    /// - CGImage の無い画像は、取り出しの失敗にする
    /// - 「縮小版を頼む」は fetch からは来ないが、来たら「iCloud だけ」にする
    /// - 編集日時は、渡された値をそのまま画像に付ける（付け忘れに気づくよう、引数に既定値を付けない・タスク21.5）
    static func classificationOutcome(_ step: Step, modificationDate: Date?) -> SkyImageFetchOutcome {
        switch step {
        case let .deliver(image, isDegraded):
            guard let cgImage = image.cgImage else { return .failed(.loadFailed(.other)) }
            return .image(SkyClassificationImage(
                cgImage: cgImage,
                orientation: CGImagePropertyOrientation(image.imageOrientation),
                isDegraded: isDegraded,
                modificationDate: modificationDate
            ))
        case .tryDegraded, .inCloudOnly:
            return .inCloudOnly
        case let .failed(error):
            return .failed(error)
        }
    }

    /// 採った手を、縮小画像に直す（渡す手のときだけ画像。縮小版でも出す）
    static func thumbnailImage(_ step: Step) -> UIImage? {
        if case let .deliver(image, _) = step { return image }
        return nil
    }

    /// 判定用の画像を、D14 の順で頼んで結果にする（acceptsDegraded は設定の値・D14）
    /// - Parameter modificationDate: 画像を頼む前に読んだ写真の編集日時（タスク21.5）
    static func classificationImage(
        acceptsDegraded: Bool, modificationDate: Date?, request: (Stage) async -> Attempt
    ) async -> SkyImageFetchOutcome {
        await classificationOutcome(
            fetch(acceptsDegraded: acceptsDegraded, request: request), modificationDate: modificationDate
        )
    }

    /// 縮小画像を、同じ順で頼む。縮小版はいつも許す
    /// （縮小版で判定した写真も、確認の一覧に出せるようにするため。設定の値は判定にだけ効く）
    static func thumbnail(request: (Stage) async -> Attempt) async -> UIImage? {
        await thumbnailImage(fetch(acceptsDegraded: true, request: request))
    }

    // MARK: 返事を待つ

    /// 1 回の頼みの返事を待つ長さ（秒・2026-12-27 の利用者の決定で時間切れを足した。長さは Claude が決め、測っていない）
    static let answerTimeout: TimeInterval = 30

    /// 1 回頼み、はじめに来た返事を返す。時間切れになったら、取り出しの失敗（loadFailed(other)）になる 1 回を返す
    ///
    /// 返事が来ないまま待ち続けると、スキャンの列が止まり、後ろに並ぶオフ・記録の消去・退会も進まない。
    /// 時間切れの写真は未処理になり、次の回にまた試す
    /// - 2 回目からの返事と、時間切れの後に来た返事は捨てる（継続を 2 回 resume すると落ちるため）
    /// - 時間切れでも、頼みは取り消さない（取り消したときに結果が来ないことがあるため）
    /// - Parameters:
    ///   - seconds: 待つ長さ（テストは短くする）
    ///   - start: 頼む処理。返事が来たら、渡された関数を呼ぶ
    static func firstAnswer(
        within seconds: TimeInterval = answerTimeout,
        start: (@escaping @Sendable (Attempt) -> Void) -> Void
    ) async -> Attempt {
        await withCheckedContinuation { (continuation: CheckedContinuation<Attempt, Never>) in
            let once = SkyResumeOnce()
            let timer = Task {
                // 返事が先に来ると取り消され、すぐ起きる。そのときは旗が使われているので、何もしない
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                guard once.claim() else { return }
                continuation.resume(returning: Attempt(image: nil, isInCloud: false, isCancelled: false, failure: .other))
            }
            start { attempt in
                guard once.claim() else { return }
                timer.cancel()
                continuation.resume(returning: attempt)
            }
        }
    }
}

// MARK: - アルバムを選ぶ規則（写真ライブラリに触れない・単体テストで呼ぶ）

/// 専用アルバムとして扱うアルバムの種類と、名前・ID で選ぶ規則（8.3〜8.7）
///
/// SDK のヘッダー（PHAssetCollection.h・PHCollection.h・PhotosTypes.h）で確かめたこと（2026-11-26）：
/// - ID での取得は、種類を識別子から推し量る（通常のアルバム以外も返りうる）
/// - 名前（localizedTitle）は nil がありうる
/// - 通常のアルバムは .album・.albumRegular。共有アルバム（.albumCloudShared）・同期したアルバム・
///   取り込んだアルバム・スマートアルバムは別の種類
enum SkyAlbumFetchRules {
    /// 名前で探すときに取り出すアルバムの種類（通常のアルバムだけ）
    static let searchedType: PHAssetCollectionType = .album
    static let searchedSubtype: PHAssetCollectionSubtype = .albumRegular

    /// 取り出した 1 つのアルバムの行（識別子・名前・種類だけ。中身の写真は持たない）
    struct Row: Equatable, Sendable {
        let id: SkyAlbumID
        let title: String?
        let type: PHAssetCollectionType
        let subtype: PHAssetCollectionSubtype
    }

    /// 専用アルバムとして扱える種類か（通常のアルバムだけ）
    /// 取り出す引数で絞っても、行を受けるここでも見る（ID での取得は種類で絞れないため）
    static func isRegularAlbum(_ row: Row) -> Bool {
        row.type == searchedType && row.subtype == searchedSubtype
    }

    /// ID で取り出した行から、その ID の通常のアルバムを選ぶ（8.7）。無ければ nil（8.8）
    static func album(_ id: SkyAlbumID, in rows: [Row]) -> Row? {
        rows.first { $0.id == id && isRegularAlbum($0) }
    }

    /// 取り出した行から、名前が同じ通常のアルバムを、取り出した順のまま全部選ぶ（8.6・8.7）
    ///
    /// - 比べ方は Swift の文字列の == だけ（見た目が同じ合成済み・分解済みの文字は同じにする）。
    ///   大文字と小文字・全角と半角・前後の空白は同じにしない。前方一致・部分一致も使わない
    /// - 名前が nil の行は、どの名前とも同じにしない
    /// - 同じ名前が複数あっても全部返す（どれを使うかは利用者が選ぶ・8.6）
    static func albums(titled title: String, in rows: [Row]) -> [Row] {
        rows.filter { isRegularAlbum($0) && $0.title == title }
    }

    /// 画面に出す今の名前（名前が nil なら空の文字列）
    static func displayTitle(_ title: String?) -> String {
        title ?? ""
    }
}

// MARK: - 加える・外すの規則（写真ライブラリに触れない・単体テストで呼ぶ）

/// 加える・外すを書くか、何を書くかを決める規則（8.14〜8.16・9.2・9.3）と、
/// 加える写真をアルバムのどこに入れるかを決める規則（8.23・タスク17.12）
///
/// SDK のヘッダー（PHAssetCollectionChangeRequest.h・PhotosTypes.h・PHCollection.h）で確かめたこと（2026-11-26）：
/// - アルバムが許さない変更を頼むと例外になる。頼む前に canPerformEditOperation で確かめる
/// - 中身を外す（removeContent）は「ライブラリからは消さない」、中身を消す（deleteContent）は別の操作
enum SkyAlbumWriteRules {
    /// 加えるか外すか
    enum Kind: String, Sendable {
        case add, remove

        /// 頼む前に確かめる、アルバムに許された変更の種類（消す側の deleteContent・delete は使わない）
        var editOperation: PHCollectionEditOperation {
            switch self {
            case .add: .addContent
            case .remove: .removeContent
            }
        }
    }

    /// 決めたこと
    enum Plan: Equatable, Sendable {
        /// この写真を 1 回の変更で書く
        case write(Set<SkyPhotoID>)
        /// 書くものが無い（変更を頼まない）
        case nothingToWrite
        /// 書かない（理由つき）
        case refuse(SkyAlbumWriteRefusal)
    }

    /// 書くかを決める。見る順は、アルバム → 許された変更 → 写真
    /// - Parameters:
    ///   - album: ID で選んだ行（SkyAlbumFetchRules.album の結果）。ここでも通常のアルバムかを見る
    ///   - canEdit: そのアルバムが kind の変更を許すか
    ///   - requested: 頼まれた写真（重なりは 1 つにする）
    ///   - found: 頼まれた写真のうち、今もある写真と同じ条件でライブラリに見つかった写真
    /// - 加える：1 枚でも無ければ書かない（一部だけ加えない）。全部あれば全部を書く
    /// - 外す：無い写真はもう外れているものとして、ある写真だけを書く。1 枚も無ければ書かない
    static func plan(
        _ kind: Kind,
        album: SkyAlbumFetchRules.Row?,
        canEdit: Bool,
        requested: [SkyPhotoID],
        found: Set<SkyPhotoID>
    ) -> Plan {
        guard let album, SkyAlbumFetchRules.isRegularAlbum(album) else { return .refuse(.albumMissing) }
        guard canEdit else { return .refuse(.notEditable) }
        let wanted = Set(requested)
        let present = found.intersection(wanted)
        switch kind {
        case .add:
            guard present == wanted else { return .refuse(.photosMissing) }
            return wanted.isEmpty ? .nothingToWrite : .write(wanted)
        case .remove:
            return present.isEmpty ? .nothingToWrite : .write(present)
        }
    }

    /// 加える写真の入れ方（8.16・8.23・設計の「先頭に入れる決め事」）
    enum Placement: Equatable, Sendable {
        /// 入れる写真が残らない（変更を頼まない）
        case nothingToWrite
        /// 後ろに足す（addAssets）。並びはこの配列の順
        case append([SkyPhotoID])
        /// 先頭（位置 0..<n）に差し込む（insertAssets）。並びはこの配列の順
        case insertAtFront([SkyPhotoID])
    }

    /// 加える写真の入れ方と並びを決める（plan が「書く」と決めた後に呼ぶ）
    /// - Parameters:
    ///   - current: アルバムの今の中身の並び（述語も並べ替えも付けずに取った順）
    ///   - requested: 頼まれた並び（新しい順）
    ///   - canRearrange: アルバムが並べ替え（rearrangeContent）を許すか
    /// - もうある写真は外す（数が合わない・もうある写真を渡すと、Swift の catch に来ない例外で落ちうるため）。
    ///   重なりは、先に出た位置を残して 1 つにする。並びは頼まれた順のまま変えない。残らなければ書かない
    /// - 中身が空なら、並べ替えを許すかに関係なく後ろに足す（空のアルバムへ数千枚を入れる道は、実機で確かめた addAssets のまま）
    /// - 中身があり、並べ替えを許すなら先頭に差し込む。許さなければ後ろに足す（2026-12-20 の利用者の決定）
    static func placement(current: [SkyPhotoID], requested: [SkyPhotoID], canRearrange: Bool) -> Placement {
        let present = Set(current)
        var seen: Set<SkyPhotoID> = []
        let list = requested.filter { !present.contains($0) && seen.insert($0).inserted }
        guard !list.isEmpty else { return .nothingToWrite }
        if current.isEmpty || !canRearrange {
            return .append(list)
        }
        return .insertAtFront(list)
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

    func fetchModificationDates(of ids: Set<SkyPhotoID>) -> [SkyPhotoID: Date] {
        // 読む写真が無ければ PhotoKit を呼ばない（許可は門が読み済み）
        guard !ids.isEmpty else { return [:] }
        // 今もある写真と同じ条件で取り出す
        let assets = PHAsset.fetchAssets(
            withLocalIdentifiers: ids.map(\.rawValue),
            options: SkyScanFetchRules.existenceFetchOptions()
        )
        var dates: [SkyPhotoID: Date] = [:]
        assets.enumerateObjects { asset, _, _ in
            let id = SkyPhotoID(rawValue: asset.localIdentifier)
            // 渡した識別子の中だけを返す。日時の無い写真は入らない（nil を入れても鍵はできない）
            if ids.contains(id) {
                dates[id] = asset.modificationDate
            }
        }
        return dates
    }

    func fetchClassificationImage(for id: SkyPhotoID, longSide: Int, acceptsDegraded: Bool) async -> SkyImageFetchOutcome {
        // ライブラリに無ければ（スキャンの後に消えたなど）、取り出しの失敗にする（6.3）
        guard let asset = Self.asset(for: id) else { return .failed(.loadFailed(.other)) }
        // 編集日時は、画像を頼む前に手に入れた写真から取る（後で読むと、画像を取る間の編集を見落とすため・10.9・タスク21.5）
        return await SkyImageFetchRules.classificationImage(
            acceptsDegraded: acceptsDegraded, modificationDate: asset.modificationDate
        ) { stage in
            await Self.requestImage(for: asset, SkyImageFetchRules.classificationRequest(stage: stage, longSide: longSide))
        }
    }

    func fetchThumbnail(for id: SkyPhotoID, pixelSize: CGSize) async -> UIImage? {
        guard let asset = Self.asset(for: id) else { return nil }
        return await SkyImageFetchRules.thumbnail { stage in
            await Self.requestImage(for: asset, SkyImageFetchRules.thumbnailRequest(stage: stage, pixelSize: pixelSize))
        }
    }

    /// 識別子で 1 枚を探す。今もある写真と同じ条件（非表示・バーストの残り・3 つの取り出す元を入れる）
    private static func asset(for id: SkyPhotoID) -> PHAsset? {
        PHAsset.fetchAssets(withLocalIdentifiers: [id.rawValue], options: SkyScanFetchRules.existenceFetchOptions()).firstObject
    }

    /// PHImageManager で 1 回頼み、返ってきた 1 回を値に直して返す
    /// - 受け取りは 1 回だけ・返事が来なければ時間切れにする（SkyImageFetchRules.firstAnswer）
    private static func requestImage(
        for asset: PHAsset,
        _ request: SkyImageFetchRules.ImageRequest
    ) async -> SkyImageFetchRules.Attempt {
        await SkyImageFetchRules.firstAnswer { answer in
            PHImageManager.default().requestImage(
                for: asset,
                targetSize: request.targetSize,
                contentMode: request.contentMode,
                options: request.options
            ) { image, info in
                answer(SkyImageFetchRules.attempt(image: image, info: info))
            }
        }
    }
}

/// 継続を 1 回だけ resume するための旗（ロックで守る）
private final class SkyResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var used = false

    /// 初めて呼ばれたときだけ true
    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if used { return false }
        used = true
        return true
    }
}

// MARK: - 本物のアルバムの操作（このファイルの外から作れない）

/// 本物の PhotoKit でアルバムを読む・探す・作る・加える・外す側。門の中でだけ呼ばれる（作るのは SkyPhotoLibraryAssembly だけ）
///
/// - 中身の写真と枚数は、今もある写真と同じ条件で取り出す（非表示・バーストの残り・3 つの取り出す元を入れる）。
///   今もある写真と食い違わせないため（片方だけが非表示の写真を返すと、「アルバムから外された」に見える）。
///   非表示の写真は、初期設定の端末ではどちらにも返らない（SkyScanFetchRules.existenceFetchOptions の説明）。
///   静止画には絞らない（アルバムの中身そのまま）
/// - 作るときは、1 回の変更に作成だけを入れる（写真を加えない・フォルダに入れない・8.21）。
///   同じ名前のアルバムがあっても止めない（使うか新しく作るかは利用者が選ぶ・8.6）
/// - 加える・外すときは、ID で読むときと同じ規則（SkyAlbumFetchRules.album）でアルバムを選び、
///   写真は今もある写真と同じ条件で探す。1 回の変更に、そのアルバムの変更の頼みを 1 つだけ入れる
///   （写真の変更の頼み・作成の頼み・名前の書き換えは入れない・8.14・8.15・8.21）
private struct PhotoKitSkyAlbumBackend: SkyPhotoKitAlbumBackend {
    func currentChangeToken() throws -> SkyChangeToken {
        try PhotoKitSkyChangeToken.current()
    }

    func fetchAlbum(id: SkyAlbumID) -> SkyAlbumSnapshot? {
        let found = Self.entries(PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id.rawValue], options: nil))
        guard let row = SkyAlbumFetchRules.album(id, in: found.rows), let collection = found.collections[row.id] else {
            return nil
        }
        return SkyAlbumSnapshot(
            id: row.id,
            title: SkyAlbumFetchRules.displayTitle(row.title),
            memberIDs: Self.memberIDs(of: collection)
        )
    }

    func fetchAlbums(titled title: String) -> [SkyAlbumSummary] {
        // 名前は述語に渡さず、取り出した行から Swift の側で選ぶ（試作と同じ）
        let found = Self.entries(PHAssetCollection.fetchAssetCollections(
            with: SkyAlbumFetchRules.searchedType,
            subtype: SkyAlbumFetchRules.searchedSubtype,
            options: nil
        ))
        return SkyAlbumFetchRules.albums(titled: title, in: found.rows).compactMap { row in
            guard let collection = found.collections[row.id] else { return nil }
            return SkyAlbumSummary(
                id: row.id,
                title: SkyAlbumFetchRules.displayTitle(row.title),
                photoCount: PHAsset.fetchAssets(in: collection, options: SkyScanFetchRules.existenceFetchOptions()).count
            )
        }
    }

    func performAlbumCreation(titled title: String) async throws -> String? {
        let created = SkyCreatedIdentifierBox()
        try await PHPhotoLibrary.shared().performChanges {
            // 作成だけ。写真を加えず、フォルダにも入れない（8.21）
            let request = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: title)
            // ヘッダーでは、この印の識別子で、変更が終わった後に作ったアルバムを取り出せる
            created.set(request.placeholderForCreatedAssetCollection.localIdentifier)
        }
        return created.value
    }

    func performAddition(_ ids: [SkyPhotoID], to album: SkyAlbumID) async throws -> SkyAlbumWriteAttempt {
        try await Self.performWrite(.add, ids: ids, album: album)
    }

    func performRemoval(_ ids: [SkyPhotoID], from album: SkyAlbumID) async throws -> SkyAlbumWriteAttempt {
        try await Self.performWrite(.remove, ids: ids, album: album)
    }

    /// 規則で決めてから、1 回の変更で加える・外す
    private static func performWrite(
        _ kind: SkyAlbumWriteRules.Kind,
        ids: [SkyPhotoID],
        album: SkyAlbumID
    ) async throws -> SkyAlbumWriteAttempt {
        let found = entries(PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [album.rawValue], options: nil))
        let row = SkyAlbumFetchRules.album(album, in: found.rows)
        let collection = row.flatMap { found.collections[$0.id] }
        // 許されない変更を頼むと例外になる（PHAssetCollectionChangeRequest.h）ので、頼む前に確かめる
        let canEdit = collection?.canPerform(kind.editOperation) ?? false
        let assets = assetsByID(ids)
        let plan = SkyAlbumWriteRules.plan(kind, album: row, canEdit: canEdit, requested: ids, found: Set(assets.keys))

        let targets: Set<SkyPhotoID>
        switch plan {
        case let .refuse(reason):
            return .refused(reason)
        case .nothingToWrite:
            return .completed
        case let .write(chosen):
            targets = chosen
        }
        guard let collection else { return .refused(.albumMissing) }

        // 加えるとき、アルバムに写真があれば、並びの規則で入れ方を決める（8.23・設計の「先頭に入れる決め事」）。
        // 中身は 1 回だけ取り、規則の入力と変更の頼みの両方に使う。述語も並べ替えも付けない（位置の数え始めをアルバムの先頭にそろえる）。
        // 非表示の写真の頼み方は、今もある写真と同じ。中身が空なら、下の今の形のまま加える
        if kind == .add {
            let current = PHAsset.fetchAssets(in: collection, options: SkyScanFetchRules.existenceFetchOptions())
            if current.count > 0 {
                return try await addToFilledAlbum(ids, assets: assets, collection: collection, current: current)
            }
        }

        // 頼まれた順のまま、重なりを 1 つにして並べる
        var seen: Set<SkyPhotoID> = []
        var ordered: [PHAsset] = []
        for id in ids where targets.contains(id) && seen.insert(id).inserted {
            if let asset = assets[id] { ordered.append(asset) }
        }
        let list = NSArray(array: ordered)
        let applied = SkyWriteAppliedFlag()
        try await PHPhotoLibrary.shared().performChanges {
            // このアルバムの変更の頼みだけを作る。写真の変更の頼みは作らない（写真そのものを変えない・8.15）
            guard let request = PHAssetCollectionChangeRequest(for: collection) else { return }
            switch kind {
            case .add:
                request.addAssets(list)
            case .remove:
                // アルバムから外すだけ。写真ライブラリからは消さない（9.3）
                request.removeAssets(list)
            }
            applied.mark()
        }
        // 変更の頼みが作れなかったときは、何も書いていない
        return applied.value ? .completed : .refused(.notEditable)
    }

    /// 写真があるアルバムに加える（8.16・8.23）。並びの規則で、先頭に差し込むか後ろに足すかと、その並びを決める
    /// - Parameters:
    ///   - assets: 頼まれた写真の表（plan で全部見つかっている）
    ///   - current: アルバムの今の中身（performWrite で 1 回だけ取ったもの。規則の入力と、変更の頼みの両方に使う）
    private static func addToFilledAlbum(
        _ ids: [SkyPhotoID],
        assets: [SkyPhotoID: PHAsset],
        collection: PHAssetCollection,
        current: PHFetchResult<PHAsset>
    ) async throws -> SkyAlbumWriteAttempt {
        var currentIDs: [SkyPhotoID] = []
        currentIDs.reserveCapacity(current.count)
        current.enumerateObjects { asset, _, _ in
            currentIDs.append(SkyPhotoID(rawValue: asset.localIdentifier))
        }
        // 位置を決めて入れるので、足すことに加えて並べ替えも許されているかを見る
        // （試作と同じ。SDK のヘッダーは insertAssets に要る許しを書いていない。足すことは plan で見た）
        let placement = SkyAlbumWriteRules.placement(
            current: currentIDs, requested: ids, canRearrange: collection.canPerform(.rearrangeContent)
        )
        let chosen: [SkyPhotoID]
        let atFront: Bool
        switch placement {
        case .nothingToWrite:
            // 入れる写真が残らない（全部もう入っている）。変更を頼まない
            return .completed
        case let .append(list):
            chosen = list
            atFront = false
        case let .insertAtFront(list):
            chosen = list
            atFront = true
        }
        // 規則の並びのまま写真に引き直す。数が合わなければ書かない（差し込む位置の数は、並べ終えた配列から取る）
        let ordered = chosen.compactMap { assets[$0] }
        guard ordered.count == chosen.count else { return .refused(.photosMissing) }
        let list = NSArray(array: ordered)
        let positions = IndexSet(integersIn: 0 ..< ordered.count)
        let applied = SkyWriteAppliedFlag()
        try await PHPhotoLibrary.shared().performChanges {
            // このアルバムの変更の頼みだけを作る。写真の変更の頼みは作らない（写真そのものを変えない・8.15）
            if atFront {
                // 取った中身を渡して頼む（ヘッダーの説明：取った後に外から変えられても、位置を追える）
                guard let request = PHAssetCollectionChangeRequest(for: collection, assets: current) else { return }
                // 位置 0..<n に、並べた順（新しい順）のまま差し込む
                request.insertAssets(list, at: positions)
            } else {
                guard let request = PHAssetCollectionChangeRequest(for: collection) else { return }
                request.addAssets(list)
            }
            applied.mark()
        }
        // 変更の頼みが作れなかったときは、何も書いていない
        return applied.value ? .completed : .refused(.notEditable)
    }

    /// 識別子で写真を探し、識別子から写真を引く表にする（今もある写真と同じ条件）
    private static func assetsByID(_ ids: [SkyPhotoID]) -> [SkyPhotoID: PHAsset] {
        // 探す写真が無ければ PhotoKit を呼ばない
        guard !ids.isEmpty else { return [:] }
        let result = PHAsset.fetchAssets(
            withLocalIdentifiers: Set(ids).map(\.rawValue),
            options: SkyScanFetchRules.existenceFetchOptions()
        )
        var assets: [SkyPhotoID: PHAsset] = [:]
        result.enumerateObjects { asset, _, _ in
            assets[SkyPhotoID(rawValue: asset.localIdentifier)] = asset
        }
        return assets
    }

    /// 取り出したアルバムを、行（識別子・名前・種類）と、識別子からアルバムを引く表にする
    private static func entries(
        _ result: PHFetchResult<PHAssetCollection>
    ) -> (rows: [SkyAlbumFetchRules.Row], collections: [SkyAlbumID: PHAssetCollection]) {
        var rows: [SkyAlbumFetchRules.Row] = []
        var collections: [SkyAlbumID: PHAssetCollection] = [:]
        result.enumerateObjects { collection, _, _ in
            let id = SkyAlbumID(rawValue: collection.localIdentifier)
            rows.append(SkyAlbumFetchRules.Row(
                id: id,
                title: collection.localizedTitle,
                type: collection.assetCollectionType,
                subtype: collection.assetCollectionSubtype
            ))
            collections[id] = collection
        }
        return (rows, collections)
    }

    /// アルバムの中身の写真の識別子（今もある写真と同じ条件）
    private static func memberIDs(of collection: PHAssetCollection) -> Set<SkyPhotoID> {
        let assets = PHAsset.fetchAssets(in: collection, options: SkyScanFetchRules.existenceFetchOptions())
        var ids: Set<SkyPhotoID> = []
        assets.enumerateObjects { asset, _, _ in
            ids.insert(SkyPhotoID(rawValue: asset.localIdentifier))
        }
        return ids
    }
}

/// 変更の処理の中から、作ったアルバムの仮の印の識別子を外へ渡す箱（ロックで守る）。
/// 前例は Persistence/PhotoKitAdapter.swift の ErrorBox と、試作の LabValueBox
private final class SkyCreatedIdentifierBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: String?

    var value: String? { lock.withLock { stored } }

    func set(_ identifier: String) {
        lock.withLock { stored = identifier }
    }
}

/// 変更の処理の中で、アルバムの変更の頼みを作れたかを外へ渡す旗（ロックで守る・SkyCreatedIdentifierBox と同じ形）
private final class SkyWriteAppliedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = false

    var value: Bool { lock.withLock { stored } }

    func mark() {
        lock.withLock { stored = true }
    }
}

// MARK: - 本物の変更履歴の印（このファイルの外から作れない）

/// 変更履歴の今の印を読んで固める（iOS 16 から・PHPhotoLibrary.h）
private enum PhotoKitSkyChangeToken {
    static func current() throws -> SkyChangeToken {
        // 印は NSSecureCoding（PHPersistentChangeToken.h）。固めたバイトで持つ（試作と同じ形）
        try SkyChangeToken(archived: NSKeyedArchiver.archivedData(
            withRootObject: PHPhotoLibrary.shared().currentChangeToken,
            requiringSecureCoding: true
        ))
    }

    /// 件の印を固める（タスク 19.1。今の印と同じ固め方）
    static func archive(_ token: PHPersistentChangeToken) throws -> SkyChangeToken {
        try SkyChangeToken(archived: NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true))
    }

    /// 固めた印を戻す（タスク 19.1）。戻せなければ投げる（本機能の種類に直すのは SkyChangeHistoryRead）
    static func unarchive(_ token: SkyChangeToken) throws -> PHPersistentChangeToken {
        guard let restored = try NSKeyedUnarchiver.unarchivedObject(
            ofClass: PHPersistentChangeToken.self,
            from: token.archived
        ) else {
            throw SkyAlbumError.historyUnavailable
        }
        return restored
    }
}

/// 本物の PhotoKit で変更履歴を読む側（今の印と、印から後の変更）。門の中でだけ呼ばれる（作るのは SkyPhotoLibraryAssembly だけ）
private struct PhotoKitSkyChangeTokenBackend: SkyPhotoKitChangeHistoryBackend {
    func currentChangeToken() throws -> SkyChangeToken {
        try PhotoKitSkyChangeToken.current()
    }

    /// 印から後の変更を、PhotoKit が返した順のまま写す（タスク 19.1。iOS 16 から・PHPhotoLibrary.h）
    ///
    /// - 印の期限切れ（PHPhotosError 3105）・詳細なし（3210）は fetchPersistentChanges が投げる。そのまま投げる
    /// - 件の印を固められなければ投げる（試作のように空のバイトで代えない。窓の端と比べられなくなるため）
    /// - 件ごとの詳細（changeDetails）が取れなければ、その種類を nil にして残す（飛ばさない。
    ///   畳む規則 SkyChangeHistoryMerge が全体を historyUnavailable にする）
    /// - 見るのは写真（.asset）とアルバム（.assetCollection）だけ。フォルダ（.collectionList）は見ない
    func changeHistory(since token: SkyChangeToken) throws -> [SkyChangeHistoryEntry] {
        let since = try PhotoKitSkyChangeToken.unarchive(token)
        let result = try PHPhotoLibrary.shared().fetchPersistentChanges(since: since)
        var entries: [SkyChangeHistoryEntry] = []
        for change in result {
            let changeToken = try PhotoKitSkyChangeToken.archive(change.changeToken)
            let photos = try? change.changeDetails(for: .asset)
            let albums = try? change.changeDetails(for: .assetCollection)
            entries.append(SkyChangeHistoryEntry(
                token: changeToken,
                photos: photos.map { details in
                    SkyChangeSets(
                        inserted: Set(details.insertedLocalIdentifiers.map(SkyPhotoID.init(rawValue:))),
                        updated: Set(details.updatedLocalIdentifiers.map(SkyPhotoID.init(rawValue:))),
                        deleted: Set(details.deletedLocalIdentifiers.map(SkyPhotoID.init(rawValue:)))
                    )
                },
                albums: albums.map { details in
                    SkyChangeSets(
                        inserted: Set(details.insertedLocalIdentifiers.map(SkyAlbumID.init(rawValue:))),
                        updated: Set(details.updatedLocalIdentifiers.map(SkyAlbumID.init(rawValue:))),
                        deleted: Set(details.deletedLocalIdentifiers.map(SkyAlbumID.init(rawValue:)))
                    )
                }
            ))
        }
        return entries
    }
}

// MARK: - 本物の組み立て（ここ 1 か所）

/// 本物の窓口を組む口。PhotoKit を呼ぶ側はここで作って門に預け、外へは門で包んだ側だけを返す
enum SkyPhotoLibraryAssembly {
    /// 本物の読み手（使うのはスキャン・タスク 9 から）
    static func liveReader() -> any SkyPhotoLibraryReading {
        SkyPhotoLibraryReader(permission: PhotoKitSkyLibraryPermission(), backend: PhotoKitSkyLibraryReadingBackend())
    }

    /// 本物のアルバムの操作（使うのは出口・タスク 12 から）
    static func liveAlbums() -> any SkyAlbumAccessing {
        SkyAlbumAccessor(permission: PhotoKitSkyLibraryPermission(), backend: PhotoKitSkyAlbumBackend())
    }

    /// 本物の変更履歴の読み手（使うのは初回スキャンの前・タスク 14.3 から）
    static func liveHistory() -> any SkyPhotoChangeHistoryReading {
        SkyPhotoChangeHistoryReader(permission: PhotoKitSkyLibraryPermission(), backend: PhotoKitSkyChangeTokenBackend())
    }
}
