//
//  SkyGazePhotoLoading.swift
//  Soramoyou
//
//  「空を仰ぐ」の写真の読み方（縮める大きさ・倍率・縮め方）を 1 か所で作る ⭐️（sky-gaze 5.2）
//
//  表示（`SkyGazeSlideView` の `KFImage`）と先読み（`SkyGazePhotoPrefetcher` の `ImagePrefetcher`）は、
//  必ずここで作った同じ値を使う。Kingfisher 8.6.2 のキャッシュの鍵は「読み先の鍵＋縮め方の名前（大きさ入り）」なので、
//  大きさが 1 pt でもずれると別物として扱われ、先読みした写真を表示でもう一度読んでしまう（design.md「写真の読み方の細かい決め」）。
//  倍率は鍵に入らないが、先読みと表示でずれると、先に入った方の解像度の写真が出続けるので、これも同じ値を使う。
//
//  守ること:
//  - 縮める大きさは「端末の画面の大きさ 1 つ」に固定する。表示のたびに枠の大きさを測って渡さない
//  - 画面の向きに依らない値にする（短い辺 × 長い辺）。このアプリは横向きにも回るので、回るたびに縮め方の名前が変わると二度読むため
//  - `cacheOriginalImage` は使わない（元の大きさの写真を端末に貯めない。100 枚見ると最大 500MB ほどになりうるため）
//  - `KFImage.post` が付けるキャッシュの行き先（`targetCache`）は変えない（縮め方と倍率だけを足す）
//
//  本番の画面でも使うので `#if DEBUG` では包まない。
//

import Kingfisher
import SwiftUI
import UIKit

// MARK: - 写真の読み方

/// 「空を仰ぐ」の写真の読み方（縮める大きさ・倍率・縮め方） ⭐️
///
/// 表示と先読みの両方が `current` から取る。値を直に作るのは試験だけ（`init(screenSize:scale:)`）。
struct SkyGazePhotoLoading {
    // MARK: - Properties

    /// 縮める大きさ（ポイント。短い辺 × 長い辺の縦向きの形にそろえた、端末の画面の大きさ）
    let targetSize: CGSize
    /// 倍率（端末の画面の倍率。縮めた写真のピクセルの長辺は「長い辺 × 倍率」になる）
    let scaleFactor: CGFloat

    // MARK: - Initialization

    /// 画面の大きさと倍率から作る
    ///
    /// 大きさは向きに依らないよう、短い辺 × 長い辺の形にそろえる（横向きの値を渡しても同じ値になる）。
    /// - Parameters:
    ///   - screenSize: 画面の大きさ（ポイント。縦向きでも横向きでもよい）
    ///   - scale: 画面の倍率
    init(screenSize: CGSize, scale: CGFloat) {
        let shorter = min(screenSize.width, screenSize.height)
        let longer = max(screenSize.width, screenSize.height)
        targetSize = CGSize(width: shorter, height: longer)
        scaleFactor = scale
    }

    // MARK: - 表示と先読みが使う値

    /// 縮め方（Kingfisher の `DownsamplingImageProcessor`）
    ///
    /// 名前（`identifier`）に大きさが入り、それがキャッシュの鍵の一部になる。
    /// Kingfisher はピクセルの長辺を「大きさの長い方 × 倍率」に縮める（8.6.2 の `downsampledImage` を現物で確認）。
    var processor: DownsamplingImageProcessor {
        DownsamplingImageProcessor(size: targetSize)
    }

    /// 先読み（`ImagePrefetcher`）に渡す設定（縮め方と倍率だけ。キャッシュの行き先と元の写真の保存は足さない）
    var prefetchOptions: KingfisherOptionsInfo {
        [.processor(processor), .scaleFactor(scaleFactor)]
    }

    /// 表示用の `KFImage` を作る（読み先は `KFImage.post` に任せ、縮め方と倍率だけを足す）
    ///
    /// `KFImage(url)` を直に作らない（URL の決まりの確かめを通すため。design.md「守る境界」）。
    /// `KFImage.post` が付けたキャッシュの行き先（Storage のパスで読む写真の専用のキャッシュ）は、そのまま残る。
    /// - Parameter source: `PostImageSource.resolve` が返した読み方
    /// - Returns: 表示用の `KFImage`（読めないときは nil）
    @MainActor
    func displayImage(for source: PostImageSource) -> KFImage? {
        guard let image = KFImage.post(source) else { return nil }
        return applied(to: image)
    }

    /// 作った `KFImage` に、縮め方と倍率を付ける（表示の道はすべてここを通す）
    /// - Parameter image: 読み先の決まった `KFImage`
    /// - Returns: 縮め方と倍率を付けた `KFImage`
    @MainActor
    func applied(to image: KFImage) -> KFImage {
        image
            .setProcessor(processor)
            .scaleFactor(scaleFactor)
    }

    // MARK: - 端末の値

    /// 端末の画面から作った値（最初に読んだときに 1 回だけ作り、その後は変えない）
    ///
    /// 1 回で固定するのは、表示と先読みが途中で違う値を読まないため（違うと別物として扱われ、二度読む）。
    /// 画面は window scene から取る（`UIScreen.main` は iOS 26 で非推奨のため）。
    /// 取れなかったとき（ふつうは無い。画面が出る前に読まれたときだけ）は、控えの値で固定し、ログに残す。
    @MainActor
    static let current: SkyGazePhotoLoading = {
        if let screen = UIApplication.shared.connectedScenes.lazy.compactMap({ ($0 as? UIWindowScene)?.screen }).first {
            return SkyGazePhotoLoading(screenSize: screen.bounds.size, scale: screen.scale)
        }
        print("⚠️ SkyGazePhotoLoading: 画面（window scene）が見つからず、控えの大きさ \(fallbackScreenSize)・倍率 \(fallbackScale) で固定した")
        return SkyGazePhotoLoading(screenSize: fallbackScreenSize, scale: fallbackScale)
    }()

    // MARK: - Constants

    /// 画面が見つからなかったときの控えの大きさ（ポイント。今の iPhone で一番大きい画面に合わせ、写真が粗くならない側に倒す）
    static let fallbackScreenSize = CGSize(width: 440, height: 956)
    /// 画面が見つからなかったときの控えの倍率
    static let fallbackScale: CGFloat = 3
}
