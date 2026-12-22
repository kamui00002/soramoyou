//
//  SkyAlbumLabModels.swift
//  Soramoyou
//
//  空写真の自動アルバム（段階0・PoC）の最小の値の型と、試作だけで使う決め方 ⭐️
//  （Kiro sky-photo-auto-album タスク 1.1）
//
//  - 段階0は出荷版に入れない。ファイル全体を DEBUG だけにする（前例: Services/FirebaseEmulatorSwitch.swift）
//  - 写真の識別子（SkyPhotoID）と許可の状態（SkyLibraryAuthorization）は、段階1のタスク 7.1 で
//    出荷版の置き場（Models/SkyAlbumModels.swift）へ移した。試作もそちらを使う
//  - 判定の画像と信号の型・信号を取る部品の口は、タスク 7.2 で判定の部品と一緒に
//    出荷版の置き場（Services/SkyPhotoClassifier.swift）へ移した。試作もそちらを使う
//  - 方式Aと方式Bの信号の部品も、タスク 7.2 で Services/ へ移した（組み合わせで両方を採ったため）。
//    試作だけで使う決め方（両方の revision を測る VisionRevisionPlan・語の旧名 poCDefault）はここに残す
//

#if DEBUG
    import CoreGraphics
    import Foundation
    import ImageIO
    import Vision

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

    // MARK: - 試作だけで使う決め方（タスク 7.2 で信号の部品のファイルから移した）

    extension VisionSkyLabelMatcher {
        /// 試作の空・雲の語の旧名。語の正は出荷版の skyCloud（写しを作らない）
        static let poCDefault = VisionSkyLabelMatcher.skyCloud
    }

    /// 測る revision の決め方（D13）。試作は Revision1 と 2 の両方を測る。
    /// 出荷版は 1 つに固定する（iOS 17 以上は Revision2・iOS 16 は Revision1。値は SkyAlbumConfiguration）
    enum VisionRevisionPlan {
        /// 純粋関数：candidates のうち supported に含まれるものだけ（candidates の順）
        static func measurableRevisions(candidates: [Int], supported: IndexSet) -> [Int] {
            candidates.filter { supported.contains($0) }
        }

        /// 本物：candidates = [Revision1] ＋（iOS 17 以上なら [Revision2]）、supported = vision.supportedRevisions()。
        /// Revision2 の定数は iOS 17 以上でしか参照できないので #available の中に置く
        static func current(vision: any SkyLabVisionClassifying) -> [Int] {
            var candidates: [Int] = [VNClassifyImageRequestRevision1]
            if #available(iOS 17.0, *) {
                candidates.append(VNClassifyImageRequestRevision2)
            }
            return measurableRevisions(candidates: candidates, supported: vision.supportedRevisions())
        }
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
    /// - 信号の部品の 2 つのファイルは、タスク 7.2 で出荷版の置き場へ移したので目印を外した
    /// - 窓口の確かめの画面（タスク 8.5）のファイルにも同じ形で 1 つ足し、`all` に並べた
    /// - スキャンの重さを測る道具（タスク 17.8）のファイルにも同じ形で 1 つ足し、`all` に並べた
    enum SkyAlbumLabMarks {
        static let models = "SKYALBUMLAB-MARK-MODELS"

        /// 画面に出す並び（このフォルダのファイルの名前の順）
        static var all: [String] {
            [gatewayProbe, models, writeProbe, writeScreen, evaluation, runner, view, reader, scanLoadProbe]
        }
    }
#endif
