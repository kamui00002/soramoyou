//
//  SkyAlbumLabModels.swift
//  Soramoyou
//
//  空写真の自動アルバム（段階0・PoC）の最小の値の型と、判定の口 ⭐️
//  （Kiro sky-photo-auto-album タスク 1.1）
//
//  - 段階0は出荷版に入れない。ファイル全体を DEBUG だけにする（前例: Services/FirebaseEmulatorSwitch.swift）
//  - SkyPhotoID は中身（PHAsset の識別子）をログ・文字列の補間・dump に出さない（14.6）。
//    Codable は付けない。段階0は記録を持たず、結果のファイルに識別子を書かないため
//    （段階1のタスク 7.1 で足す）
//  - 判定の規則（SkyVerdict など）・アルバムの識別子・記録や変更履歴の型は、ここに作らない
//    （タスク 2.1 以降と段階1の仕事）
//

#if DEBUG
    import CoreGraphics
    import Foundation
    import ImageIO
    import Photos

    /// 写真の識別子（PHAsset.localIdentifier）。description・debugDescription・dump に中身を出さない
    struct SkyPhotoID: Hashable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
        let rawValue: String

        var description: String { "SkyPhotoID(<redacted>)" }
        var debugDescription: String { "SkyPhotoID(<redacted>)" }

        /// dump や構造体の既定の表示で rawValue が漏れないよう、子を持たない Mirror を返す
        var customMirror: Mirror {
            Mirror(self, children: [Mirror.Child](), displayStyle: .struct)
        }
    }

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

    /// 判定用の画像（メモリの上だけ）
    struct SkyClassificationImage: @unchecked Sendable {
        let cgImage: CGImage
        let orientation: CGImagePropertyOrientation
        let isDegraded: Bool
    }

    /// 空・雲に当たるラベルの信頼度と、空の面積。記録には残さない
    struct SkySignals: Equatable, Sendable {
        var labelConfidences: [String: Float]
        var skyCoverage: Double?
        var maskConfidence: Double?
    }

    /// 信号を取る部品の口（タスク 1.2・1.3 の部品がこれに従う）
    protocol SkySignalExtracting: Sendable {
        var inputLongSide: Int { get }
        func signals(for image: SkyClassificationImage) async throws -> SkySignals
    }

    /// 読み取りの失敗。識別子もアルバム名も持たせない
    enum SkyLabReadError: Error, Equatable, Sendable {
        case permissionInsufficient(SkyLibraryAuthorization)
        case albumNotFound
        case albumAmbiguous(count: Int)
    }

    /// 判定用の画像を 1 枚取った結果
    enum SkyLabImageOutcome: Sendable {
        case image(SkyClassificationImage)
        case inCloudOnly
        case unavailable
    }
#endif
