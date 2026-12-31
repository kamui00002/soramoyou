//
//  PickedImageLoader.swift ⭐️
//  Soramoyou
//
//  写真ライブラリで選んだ写真の「元ファイル」を、メモリに載せても安全な大きさで UIImage にする。
//
//  なぜ必要か:
//  - iPhone のパノラマ写真は最大で約 16000×3900px（約 6300 万画素）ある。
//    そのまま UIImage に展開すると 1 枚で約 250MB を使い、読み込みに失敗したり、
//    編集画面でメモリ不足になったりする。
//  - ImageIO の「サムネイル生成」は、全体を展開せずに縮小した絵だけを作れる。
//    そのため、巨大な写真でも少ないメモリで読める。
//
//  UIKit の画面に依存しない（ファイルの URL だけで動く）ので、単体テストできる。
//

import ImageIO
import UIKit

/// 写真ライブラリで選んだ写真の元ファイルを読むための道具
enum PickedImageLoader {
    /// 読み込む写真の長辺の上限（ピクセル）
    ///
    /// - 4800 万画素の通常写真（8064×6048）はこの値を超えないので、これまでどおり縮小されない。
    /// - パノラマ（長辺 約 16000px）だけが、この値まで縮小される。
    ///   例: 16382×3854 → 8192×1927（約 1600 万画素・展開しても約 63MB）
    static let MAX_LONG_EDGE_PIXELS = 8192

    /// 元ファイルから画像を作るかどうかの方針
    enum DecodeMode {
        /// 長辺が上限を超える写真だけ、縮小して作る（超えない写真は作らず nil を返す）
        case onlyIfOversized
        /// 大きさに関係なく必ず作る（上限を超える写真は縮小する）
        case always
    }

    /// 長辺が上限を超えているか（＝縮小が必要か）
    /// - Parameters:
    ///   - pixelWidth: 写真の幅（ピクセル）
    ///   - pixelHeight: 写真の高さ（ピクセル）
    /// - Returns: 長辺が `MAX_LONG_EDGE_PIXELS` を超えていれば true
    static func needsDownsampling(pixelWidth: Int, pixelHeight: Int) -> Bool {
        max(pixelWidth, pixelHeight) > MAX_LONG_EDGE_PIXELS
    }

    /// 元ファイルの大きさ（ピクセル）を、絵を展開せずにヘッダだけから読む
    /// - Parameter fileURL: 元ファイルの URL
    /// - Returns: 幅と高さ。画像として開けない・大きさが書かれていないときは nil
    static func pixelSize(fileURL: URL) -> (width: Int, height: Int)? {
        guard let source = makeSource(fileURL: fileURL) else { return nil }
        return pixelSize(of: source)
    }

    /// 元ファイルから UIImage を作る
    ///
    /// - 長辺が上限を超える写真は、上限まで縮小して作る（縦横比は保つ）。
    /// - 写真の向き（EXIF の回転情報）は絵に焼き込む。返す UIImage の向きは常に `.up`。
    /// - 上限より小さい写真を拡大することはない。
    /// - Parameters:
    ///   - fileURL: 元ファイルの URL（`loadFileRepresentation` の一時ファイルなど）
    ///   - mode: 作るかどうかの方針
    /// - Returns: 作った画像。方針が `.onlyIfOversized` で上限以内のとき、または読めないときは nil
    static func loadImage(fileURL: URL, mode: DecodeMode) -> UIImage? {
        guard let source = makeSource(fileURL: fileURL) else { return nil }

        // 「巨大な写真だけ」の方針では、大きさが分かり、かつ上限以内なら何も作らない。
        // 大きさが読めない写真は、安全側に倒して縮小つきで作る。
        if mode == .onlyIfOversized,
           let size = pixelSize(of: source),
           !needsDownsampling(pixelWidth: size.width, pixelHeight: size.height)
        {
            return nil
        }

        let options: [CFString: Any] = [
            // ファイルに埋め込まれた小さなサムネイルではなく、必ず本体の絵から作る
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            // 写真の向きを絵に焼き込む（焼き込まないと横倒しになる）
            kCGImageSourceCreateThumbnailWithTransform: true,
            // 長辺の上限。これより小さい写真はそのままの大きさで返る
            kCGImageSourceThumbnailMaxPixelSize: MAX_LONG_EDGE_PIXELS,
            // この場で展開まで済ませる（一時ファイルは呼び出し元を抜けると消えるため）
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }

    // MARK: - Private Methods

    /// 絵を展開しない設定で、元ファイルを開く
    private static func makeSource(fileURL: URL) -> CGImageSource? {
        let options: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(fileURL as CFURL, options as CFDictionary),
              CGImageSourceGetCount(source) > 0
        else {
            return nil
        }
        return source
    }

    /// 開いた元ファイルの大きさ（ピクセル）をヘッダから読む
    private static func pixelSize(of source: CGImageSource) -> (width: Int, height: Int)? {
        let options: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, options as CFDictionary) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0
        else {
            return nil
        }
        return (width, height)
    }
}
