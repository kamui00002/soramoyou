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

    // MARK: - Release に入らないことを確かめる目印（タスク 2.3）

    /// 試作のファイルごとの目印の文字列（タスク 2.3・要件 1.3・1.21）。
    /// Release で組んだアプリの中にこの文字列が 1 つも無く、Debug で組んだアプリには全部あることを、
    /// 組んだ .app の中のバイトを数えて確かめる（Debug の側が陽性対照）。
    /// - 目印は試作のファイルごとに 1 つ。そのファイルの `#if DEBUG` の中で、この型の extension に `static let` で足す
    /// - 型の名前は Release に残らないことがあるので、数えるのは文字列のリテラル
    ///   （英字だけ・16 バイト以上・補間も連結もしない）
    /// - 使われない文字列は、Debug かどうかと関係なく最適化で消えうる。
    ///   試作の画面（SkyClassifierPoCView の「この端末」の区画）が `all` を出して参照する
    /// - 同じ文字列をほかの所（テスト・ほかのターゲット・コメント）に書かない（数が狂う）
    /// - 書き込みの試作（タスク 3）のファイルにも同じ形で 1 つ足し、`all` に並べる
    enum SkyAlbumLabMarks {
        static let models = "SKYALBUMLAB-MARK-MODELS"

        /// 画面に出す並び（このフォルダのファイルの名前の順）
        static var all: [String] {
            [models, writeProbe, writeScreen, evaluation, runner, view, coverage, reader, vision]
        }
    }
#endif
