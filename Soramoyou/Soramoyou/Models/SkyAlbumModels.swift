//
//  SkyAlbumModels.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの共通の値の型（Kiro sky-photo-auto-album タスク 7.1）
//  段階0の試作（DebugTools/SkyAlbumLab）にあった写真の識別子と許可の状態を、出荷版の置き場へ移した。
//  試作もこのファイルの型を使う。
//
//  - 写真とアルバムの識別子は、ログ・文字列の補間・dump に中身を出さない（14.6）
//  - PhotoKit のエラーは種類だけを残し、付いてくる詳しい情報（userInfo・説明の文）を捨てる（14.3）
//  - 位置情報・撮影日時・ファイル名・数値のスコアを持つ型を作らない（2.8・14.2）。
//    写真の編集日時は、判定し直すかを比べるためだけに持ち、ログ・計測・エラー・画面に出さない（14.2・14.6・15.3・タスク21.5）
//  - 判定の信号と画像の型（SkySignals など）は、タスク 7.2 で判定の部品と一緒に Services/SkyPhotoClassifier.swift へ移した
//

import Foundation
import Photos

// MARK: - 識別子

/// 写真の識別子（PHAsset.localIdentifier）。description・debugDescription・dump に中身を出さない（14.6）
///
/// - Codable は端末の記録に残すため（記録はタスク 10 以降）。書き出した中身は端末の外へ出さない
/// - CustomReflectable は、dump や構造体の既定の表示で rawValue が漏れないよう、子を持たない Mirror を返すため
struct SkyPhotoID: Hashable, Codable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    let rawValue: String

    var description: String { "SkyPhotoID(<redacted>)" }
    var debugDescription: String { "SkyPhotoID(<redacted>)" }

    var customMirror: Mirror {
        Mirror(self, children: [Mirror.Child](), displayStyle: .struct)
    }
}

/// アルバムの識別子（PHAssetCollection.localIdentifier）。SkyPhotoID と同じく中身を出さない（14.6）
struct SkyAlbumID: Hashable, Codable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    let rawValue: String

    var description: String { "SkyAlbumID(<redacted>)" }
    var debugDescription: String { "SkyAlbumID(<redacted>)" }

    var customMirror: Mirror {
        Mirror(self, children: [Mirror.Child](), displayStyle: .struct)
    }
}

// MARK: - 許可

/// 写真ライブラリの許可の状態（PHAuthorizationStatus の写し）
enum SkyLibraryAuthorization: String, Sendable {
    case notDetermined, restricted, denied, limited, authorized

    init(_ status: PHAuthorizationStatus) {
        switch status {
        case .notDetermined: self = .notDetermined
        case .restricted: self = .restricted
        case .denied: self = .denied
        case .limited: self = .limited
        case .authorized: self = .authorized
        @unknown default:
            // 知らない状態は、許可が無いものとして扱う（安全側）
            self = .denied
        }
    }
}

// MARK: - 判定の結果

/// 判定の区分（空・保留・非該当）
enum SkyVerdict: String, Codable, Sendable {
    case sky, hold, nonSky
}

/// 1 枚の判定の結果。数値のスコアは持たない（2.8・14.2）
struct SkyClassification: Equatable, Sendable {
    let verdict: SkyVerdict
    /// 自動追加の対象になる高信頼度か（D17・使うのは段階2）
    let isHighConfidence: Bool
}

/// 判定の方式
enum SkyClassifierMethod: String, Codable, Sendable {
    case visionLabels, skyCoverage, combined, coreML
}

/// 判定の版。組み合わせ（D15）・iOS 17以上はRevision2・iOS 16はRevision1（D13）
/// 版が上がると、これから判定する写真に新しい版を使う（10.5）
struct SkyClassifierVersion: Hashable, Codable, Sendable {
    let method: SkyClassifierMethod
    /// Vision のラベルの revision（ラベルを使わない方式では nil）
    let visionRevision: Int?
    /// 信号から区分を決める規則の版
    let rulesVersion: Int
}

/// まだ判定できていない理由（6.2・6.3）
enum SkyPendingReason: String, Codable, Sendable, CaseIterable {
    case iCloudOnly, loadFailed, permissionChanged, interrupted
}

/// 1 枚の判定の状態（判定した／まだ判定できていない）
enum SkyJudgeOutcome: Equatable, Sendable {
    case judged(SkyClassification, SkyClassifierVersion)
    case pending(SkyPendingReason)
}

// MARK: - アルバムとの関係・確認中の選択・記録

/// 専用アルバムとの関係。判定し直しても変わらない（R6）
enum SkyAlbumMembership: Equatable, Sendable {
    case none
    case added(automatically: Bool)
    case excluded
}

/// 確認の画面での選択（D10）
enum SkyReviewChoice: String, Codable, Sendable {
    case undecided, dropped, adopted
}

/// 写真 1 枚の記録。位置情報・撮影日時・ファイル名・数値のスコアを持たない（2.8・14.2）。
/// 編集日時は、判定し直すかを比べるためだけに持つ（10.9・タスク21.5）
struct SkyPhotoRecord: Equatable, Sendable {
    let id: SkyPhotoID
    var outcome: SkyJudgeOutcome
    var membership: SkyAlbumMembership
    /// 確認の画面での選択（D10）
    var reviewChoice: SkyReviewChoice
    /// 変更履歴で「編集された」と分かった（10.9）
    var needsRejudge: Bool
    /// 記録を書き換えた時刻（撮影日時ではない）
    var updatedAt: Date
    /// 除外の写真が消えたと、変更履歴で分かった時刻（9.16・R12。撮影日時ではない）。
    /// nil は、消えたと分かっていない（取れる写真・非表示などで取れないだけの写真・この項目が無い頃の記録）
    var deletionNoticedAt: Date?
    /// 判定したときの写真の編集日時（10.9・タスク21.5）。画像を頼む前に読んだ値。
    /// nil は比べられない（まだ判定できていない・日時の無い写真・この項目が無い頃の記録）＝更新が出たら判定し直す
    var judgedModificationDate: Date?
}

// MARK: - スキャンの種類・専用アルバムの扱い

/// スキャンの種類（タスク 13.1 で、計測の `kind` のために先に置いた。スキャンの部品もこの型を使う）
///
/// - initial: 初回スキャン（5.1）／newPhotos: まだ判定していない写真だけの判定（D9・5.14・5.15）
/// - diff: 起動・復帰のときの差分（段階 2・10.1）／rescan: 判定の版が上がった後の再スキャン（10.6）
/// - 計測の値（`new_photos` など）は rawValue から作らない（SkyAlbumAnalytics の写しで決める）
enum SkyScanKind: String, Sendable, CaseIterable {
    case initial, newPhotos, diff, rescan
}

/// 専用アルバムを新しく作ったか、前のものを使い回したか（タスク 13.1 で、計測の `album` のために先に置いた）。
/// 出口の渡す口の結果には入れない（タスク12.2）。準備と選択の道筋を知っている係が決める（タスク14.5）
enum SkyAlbumAction: String, Sendable, CaseIterable {
    case created, reused
}

// MARK: - エラー

/// PhotoKit のエラーの種類。付いてくる詳しい情報（userInfo・説明の文）は持たない（14.3）
enum SkyPhotoKitFailure: String, Equatable, Sendable {
    case accessDenied, notEnoughSpace, userCancelled, operationInterrupted, other

    /// PhotoKit のエラーを種類だけに直す（番号は SDK の PHError.h で確かめた値）
    /// - PHPhotosErrorDomain 以外のドメインは、同じ番号でも other にする（推測で写さない）
    /// - 元のエラーは持たないので、userInfo の識別子や説明の文はここで捨てられる
    init(_ error: Error) {
        let nsError = error as NSError
        guard nsError.domain == PHPhotosErrorDomain else {
            self = .other
            return
        }
        switch nsError.code {
        case PHPhotosError.Code.accessRestricted.rawValue, PHPhotosError.Code.accessUserDenied.rawValue:
            self = .accessDenied
        case PHPhotosError.Code.notEnoughSpace.rawValue:
            self = .notEnoughSpace
        case PHPhotosError.Code.userCancelled.rawValue:
            self = .userCancelled
        case PHPhotosError.Code.operationInterrupted.rawValue:
            self = .operationInterrupted
        default:
            self = .other
        }
    }
}

/// 本機能のエラー。識別子・アルバムの名前・PhotoKit の詳しい情報を持たない（14.3・14.6）
enum SkyAlbumError: Error, Equatable, Sendable {
    case permissionInsufficient(SkyLibraryAuthorization)
    case albumMissing
    case storageFull
    case storeUnreadable
    case historyUnavailable
    case addFailed(SkyPhotoKitFailure)
    case cancelled
    /// 写真の画像を取り出せなかった（6.3。タスク 8.3 で足した）。PhotoKit のエラーは種類だけを持つ
    case loadFailed(SkyPhotoKitFailure)
    /// 専用アルバムを作れなかった（8.1。タスク 8.4 で足した）。PhotoKit のエラーは種類だけを持つ
    case createFailed(SkyPhotoKitFailure)
    /// 専用アルバムから写真を外せなかった（9.2。タスク 8.5 で足した）。PhotoKit のエラーは種類だけを持つ
    case removeFailed(SkyPhotoKitFailure)
    /// 端末の記録に書けなかった（空き容量の不足でも、読めないのでもない。タスク 9.1 で足した）
    /// Core Data のエラーは検証に落ちた行（写真の識別子を含む）を抱えるので、中身を持たない（14.3・14.6）
    case saveFailed
    /// 判定を組めなかった（タスク15.1 で足した）。判定は初めて要るときまで遅らせて組むので、そのときに
    /// Vision のラベルの一覧が読めない・この OS で revision が使えないと、これになる。部品のエラーは持たない。
    /// スキャンを始めず、記録に何も書かない（2026-12-04 の利用者の決定）。件数の画面の添え物を読むとき（タスク15.5）は、
    /// 版の知らせを出さないだけで、このエラーは外に出ない
    case classifierUnavailable
}
