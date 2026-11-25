//
//  SkyCoverageSignalExtractor.swift
//  Soramoyou
//
//  空写真の自動アルバム（段階0・PoC）の方式B（空の面積）の信号の部品 ⭐️
//  （Kiro sky-photo-auto-album タスク 1.3）
//
//  - 既存の空の領域の部品（Rendering/SkyMask/ の SkyMaskProviderProtocol・HeuristicSkyMaskProvider）を
//    変えずに包み、空の面積の割合（skyCoverage）と確からしさ（confidence）だけを使う（1.5・P11）。
//    マスクの画像そのものは使わずに捨てる
//  - 端末の中だけで判定する。import は CoreGraphics・CoreImage・Foundation・ImageIO だけ
//    （Vision・Photos・UIKit・ネットワーク系は入れない。1.15）
//  - この部品は縮小しない。画像の大きさは呼び出し側が inputLongSide を見て決める
//    （provider が内部で解析の格子へ縮小する。方式Aの部品と同じ扱い）
//  - しきい値・判定・適合率・ファイル出力・print はここに作らない（タスク 2.1 の仕事）
//

#if DEBUG
    import CoreGraphics
    import CoreImage
    import Foundation
    import ImageIO

    /// 方式B（空の面積）の信号の部品。
    ///
    /// `@unchecked Sendable` にする理由：`SkySignalExtracting` は Sendable を求めるが、包む相手の
    /// `SkyMaskProviderProtocol` は Sendable でなく、既存の部品は変えられない（P11）。
    /// 本物の `HeuristicSkyMaskProvider` はステートレス（同ファイルの型の説明の「設計方針」に明記）で、
    /// この型が保存するのも let だけなので、同時に使っても状態は壊れない
    struct SkyCoverageSignalExtractor: SkySignalExtracting, @unchecked Sendable {
        /// PoC の既定の長辺。
        /// `HeuristicSkyMaskProvider.exportGridLongSide`（384）が private で参照できないので、値を写した
        /// （tasks.md タスク 1.3「既存の格子の上限（長辺384）を目安にする」）。既存の値が変わったら合わせる
        static let poCDefaultLongSide = 384

        /// provider に渡す品質。.export に固定する。
        /// 理由：.export の解析の格子は長辺 384 まで（.preview は 192）。大きさを変えて測るときは、
        /// 品質を替えるのでなく、呼び出し側が渡す画像の大きさ（inputLongSide）で掃引する
        static let maskQuality: SkyMaskQuality = .export

        /// 渡す画像の長辺。D15（画像の大きさ）は未決なので、作るときに受ける
        let inputLongSide: Int
        /// 空の領域の部品（本物は HeuristicSkyMaskProvider。テストでは偽物）
        let provider: any SkyMaskProviderProtocol

        init(
            inputLongSide: Int = SkyCoverageSignalExtractor.poCDefaultLongSide,
            provider: any SkyMaskProviderProtocol = HeuristicSkyMaskProvider()
        ) {
            self.inputLongSide = inputLongSide
            self.provider = provider
        }

        /// 画像の向きを焼き込んで provider に渡し、空の面積の割合と確からしさだけを返す。
        ///
        /// - 向き：provider は「.up 焼き込み済み」の画像を求める（SkyMask.swift の makeSkyMask の説明）。
        ///   ここで `oriented` で焼き込む。`oriented` は .right 系で extent の origin を 0 以外にしうるが、
        ///   provider が自分で正規化するので、ここではしない
        /// - 縮小しない：大きさは呼び出し側が決める
        /// - provider のエラーは包まずにそのまま投げる
        /// - labelConfidences は方式Bでは取れないので空にする
        ///
        /// ⚠️ maskConfidence（＝provider の confidence）は「空らしさ」ではない。
        ///   スコアが 0.2 以下か 0.8 以上の「白黒はっきりした」画素の割合なので、全面が地面の写真でも
        ///   1.0 近くになる。タスク 2.1 で空の判定に取り違えないこと（空の量を表すのは skyCoverage）
        /// ⚠️ image.isDegraded（端末に縮小版しか無い写真）はこの部品では見ない。記録するのはタスク 2.1
        func signals(for image: SkyClassificationImage) async throws -> SkySignals {
            let upright = CIImage(cgImage: image.cgImage).oriented(image.orientation)
            let mask = try await provider.makeSkyMask(for: upright, quality: Self.maskQuality)
            // マスクの画像（mask.mask）は使わずに捨てる（1.5：面積の割合と確からしさだけ）
            return SkySignals(labelConfidences: [:], skyCoverage: mask.skyCoverage, maskConfidence: mask.confidence)
        }
    }

    // Release に入らないことを確かめる目印（タスク 2.3。決まりは SkyAlbumLabMarks の説明）
    extension SkyAlbumLabMarks {
        static let coverage = "SKYALBUMLAB-MARK-COVERAGE"
    }
#endif
