//
//  PickedImageLoaderTests.swift ⭐️
//  SoramoyouTests
//
//  写真ライブラリで選んだ写真の元ファイルを読む道具（PickedImageLoader.swift）のテスト
//  パノラマ（長辺 約 16000px）を選べるようにする修正で追加。
//
//  ⚠️ 期待値は 1 つずつ直に書く（実装の式から期待値を作って比べると、式が間違っていても緑になる）。
//  ⚠️ 「縮小する」は、上限を超える絵を実際にファイルへ書き出してから読んで確かめる。
//     上限以内の絵だけで確かめると、何も縮小しない実装でも緑になってしまう。
//

import ImageIO
@testable import Soramoyou
import UniformTypeIdentifiers
import XCTest

final class PickedImageLoaderTests: XCTestCase {
    /// テストで書き出した一時ファイル（終わったら消す）
    private var temporaryURLs: [URL] = []

    override func tearDown() {
        for url in temporaryURLs {
            try? FileManager.default.removeItem(at: url)
        }
        temporaryURLs = []
        super.tearDown()
    }

    // MARK: - 縮小が必要かの判定

    /// 長辺が上限（8192）を超えたときだけ縮小する（ちょうど 8192 は縮小しない）
    func testNeedsDownsamplingOnlyWhenLongEdgeExceedsLimit() {
        // 4800 万画素の通常写真: 縮小しない
        XCTAssertFalse(PickedImageLoader.needsDownsampling(pixelWidth: 8064, pixelHeight: 6048))
        // ちょうど上限: 縮小しない
        XCTAssertFalse(PickedImageLoader.needsDownsampling(pixelWidth: 8192, pixelHeight: 2000))
        // 上限を 1 だけ超える: 縮小する
        XCTAssertTrue(PickedImageLoader.needsDownsampling(pixelWidth: 8193, pixelHeight: 2000))
        // 横長パノラマ: 縮小する
        XCTAssertTrue(PickedImageLoader.needsDownsampling(pixelWidth: 16382, pixelHeight: 3854))
        // 縦長パノラマ（高さのほうが長い）: 縮小する
        XCTAssertTrue(PickedImageLoader.needsDownsampling(pixelWidth: 3854, pixelHeight: 16382))
    }

    // MARK: - 大きさをヘッダから読む

    /// 書き出したファイルの幅と高さがそのまま読める
    func testPixelSizeReadsWidthAndHeight() throws {
        let url = try writeJPEG(width: 1200, height: 300)
        let size = try XCTUnwrap(PickedImageLoader.pixelSize(fileURL: url))
        XCTAssertEqual(size.width, 1200)
        XCTAssertEqual(size.height, 300)
    }

    /// 画像ではないファイルは nil（落ちない）
    func testPixelSizeReturnsNilForNonImageFile() throws {
        let url = makeTemporaryURL(fileExtension: "jpg")
        try Data("これは画像ではありません".utf8).write(to: url)
        XCTAssertNil(PickedImageLoader.pixelSize(fileURL: url))
        XCTAssertNil(PickedImageLoader.loadImage(fileURL: url, mode: .always))
    }

    // MARK: - 画像を作る

    /// 上限以内の写真は、「巨大な写真だけ」の方針では作らない（これまでの読み込み経路に任せる）
    func testOnlyIfOversizedReturnsNilForNormalPhoto() throws {
        let url = try writeJPEG(width: 1200, height: 300)
        XCTAssertNil(PickedImageLoader.loadImage(fileURL: url, mode: .onlyIfOversized))
    }

    /// 上限以内の写真は、「必ず」の方針なら元の大きさのまま作る（拡大も縮小もしない）
    func testAlwaysKeepsOriginalSizeForNormalPhoto() throws {
        let url = try writeJPEG(width: 1200, height: 300)
        let image = try XCTUnwrap(PickedImageLoader.loadImage(fileURL: url, mode: .always))
        XCTAssertEqual(image.cgImage?.width, 1200)
        XCTAssertEqual(image.cgImage?.height, 300)
    }

    /// パノラマ相当（10000×2500）は長辺 8192 へ縮小し、縦横比 4:1 を保つ（8192×2048）
    func testOversizedPanoramaIsDownsampledKeepingAspectRatio() throws {
        let url = try writeJPEG(width: 10000, height: 2500)
        let image = try XCTUnwrap(PickedImageLoader.loadImage(fileURL: url, mode: .onlyIfOversized))
        XCTAssertEqual(image.cgImage?.width, 8192)
        XCTAssertEqual(image.cgImage?.height, 2048)
        // 向きは絵に焼き込むので、返る画像の向きは常に .up
        XCTAssertEqual(image.imageOrientation, .up)
    }

    /// 回転情報つき（EXIF の向き 6＝右へ 90 度）の写真は、向きを絵に焼き込む（幅と高さが入れ替わる）
    func testOrientationIsBakedIntoPixels() throws {
        let url = try writeJPEG(width: 1200, height: 300, exifOrientation: 6)
        let image = try XCTUnwrap(PickedImageLoader.loadImage(fileURL: url, mode: .always))
        XCTAssertEqual(image.cgImage?.width, 300)
        XCTAssertEqual(image.cgImage?.height, 1200)
        XCTAssertEqual(image.imageOrientation, .up)
    }

    // MARK: - Private Methods

    /// 一時ファイルの URL を作る（tearDown で消す）
    private func makeTemporaryURL(fileExtension: String) -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("PickedImageLoaderTests-\(UUID().uuidString)")
            .appendingPathExtension(fileExtension)
        temporaryURLs.append(url)
        return url
    }

    /// 指定した大きさの単色の JPEG を一時ファイルへ書き出す
    /// - Parameters:
    ///   - width: 幅（ピクセル）
    ///   - height: 高さ（ピクセル）
    ///   - exifOrientation: EXIF の向き（1〜8）。nil なら書かない
    private func writeJPEG(width: Int, height: Int, exifOrientation: Int? = nil) throws -> URL {
        // UIGraphicsImageRenderer は画面の倍率に左右されるので、CGContext でピクセル数を直に決める
        let context = try XCTUnwrap(CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        context.setFillColor(red: 0.4, green: 0.6, blue: 0.9, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let cgImage = try XCTUnwrap(context.makeImage())

        let url = makeTemporaryURL(fileExtension: "jpg")
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(
            url as CFURL,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ))
        var properties: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.8]
        if let exifOrientation {
            properties[kCGImagePropertyOrientation] = exifOrientation
        }
        CGImageDestinationAddImage(destination, cgImage, properties as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return url
    }
}
