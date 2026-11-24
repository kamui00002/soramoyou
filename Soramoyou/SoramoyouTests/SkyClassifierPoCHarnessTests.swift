//
//  SkyClassifierPoCHarnessTests.swift
//  SoramoyouTests
//
//  空写真の自動アルバム（段階0・PoC）の方式B（空の面積）のシミュレーター用の試し台 ⭐️
//  （Kiro sky-photo-auto-album タスク 1.3・design「段階0の試作」）
//
//  【使い方】Mac の /tmp/sky-album-poc/input/ の下に、正解の区分ごとのフォルダを作って写真を置く
//  （既存の目視ハーネスの /tmp/sky-replace-test/ とは別の場所）。
//    main/ ＝空が主体・partial/ ＝空は一部だけ・none/ ＝空でない
//  - 読むのは拡張子が jpg・jpeg・png・heic（大文字小文字を問わない）だけ。「.」で始まる隠しファイルは読まない
//  - シミュレーターのテストは Mac のファイルを直接読めるので、testRealPhotoFolderPrintsNumbersPerCategory を
//    -only-testing で流すと、区分ごとの数字がコンソールに出る。入力のフォルダが無ければ、このテストだけを飛ばす
//
//  【守ること】
//  - 写真はリポジトリに置かずコミットしない。外へ送らない（1.11）
//  - 出すのは件数と数字だけ。ファイル名・パス（root 以外）・撮影日時は出さない
//    （既存の目視ハーネスのような、ファイル名つきの print や PNG の書き出しはしない）
//  - 方式A（Vision のラベル）はシミュレーターで測らない（誤った結果を返す報告がある。実機のタスク 5.1）
//  - しきい値・適合率・再現率はここで出さない（タスク 2.1 の仕事）。ここは数字の分布を見るだけ
//  - 名前に PositiveControl が付くテストが陽性対照（XCTExpectFailure で「失敗すること」を確かめる）。
//    壊した作りはこのファイルの private な型にして、本体には入れない
//

#if DEBUG
    import CoreGraphics
    import Foundation
    import ImageIO
    @testable import Soramoyou
    import XCTest

    final class SkyClassifierPoCHarnessTests: XCTestCase {
        // MARK: - 定数

        /// 実写の入力フォルダ（無ければ testRealPhotoFolderPrintsNumbersPerCategory だけを飛ばす）
        private static let realInputRootPath = "/tmp/sky-album-poc/input"

        /// 空色（provider の「青空」に当たる）と、地面の茶色（「空でない」に当たる）
        private static let skyBlue: (red: CGFloat, green: CGFloat, blue: CGFloat) = (0.35, 0.55, 0.90)
        private static let groundBrown: (red: CGFloat, green: CGFloat, blue: CGFloat) = (0.45, 0.35, 0.25)

        /// 合成の入力フォルダに置くファイルの名前（報告の行にどれも入らないことを確かめる）。
        /// 区分の名前（main・partial・none）と、報告の行に出る語を含めない
        private static let syntheticBlueNames = ["synthetic-blue-first.png", "synthetic-blue-second.png"]
        private static let syntheticNoSky = (brown: "synthetic-brown-only.png", notImage: "broken.jpg", text: "notes.txt")
        private static let syntheticFileNames = syntheticBlueNames + [syntheticNoSky.brown, syntheticNoSky.notImage, syntheticNoSky.text]

        // MARK: - 一時フォルダと画像

        /// 一意な名前の一時フォルダを作り、テストの後に消す
        private func makeTemporaryRoot() throws -> URL {
            let root = FileManager.default.temporaryDirectory
                .appendingPathComponent("sky-album-poc-harness-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            addTeardownBlock {
                try? FileManager.default.removeItem(at: root)
            }
            return root
        }

        /// 区分のフォルダを作って返す
        private func makeCategoryFolder(_ category: SkyPoCTruthCategory, in root: URL) throws -> URL {
            let folder = root.appendingPathComponent(category.rawValue, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            return folder
        }

        /// 全面を 1 色で塗った画像
        private func makeSolidImage(width: Int, height: Int, color: (red: CGFloat, green: CGFloat, blue: CGFloat)) throws -> CGImage {
            let context = try XCTUnwrap(CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.setFillColor(red: color.red, green: color.green, blue: color.blue, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            return try XCTUnwrap(context.makeImage())
        }

        /// 画像を書く（type は "public.png" か "public.jpeg"。properties に EXIF の向きを入れられる）
        private func writeImage(_ image: CGImage, type: String, properties: [CFString: Any]? = nil, to url: URL) throws {
            let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, type as CFString, 1, nil))
            CGImageDestinationAddImage(destination, image, properties.map { $0 as CFDictionary })
            XCTAssertTrue(CGImageDestinationFinalize(destination), "画像の書き出しに失敗")
        }

        /// 合成の入力フォルダ。main に全面空色の PNG を 2 枚、none に全面茶色の PNG を 1 枚・
        /// 中身が画像でない broken.jpg・notes.txt を置く。partial のフォルダは作らない
        private func makeSyntheticRoot() throws -> URL {
            let root = try makeTemporaryRoot()
            let mainFolder = try makeCategoryFolder(.skyMain, in: root)
            let noSkyFolder = try makeCategoryFolder(.noSky, in: root)
            let blue = try makeSolidImage(width: 256, height: 256, color: Self.skyBlue)
            for name in Self.syntheticBlueNames {
                try writeImage(blue, type: "public.png", to: mainFolder.appendingPathComponent(name))
            }
            let brown = try makeSolidImage(width: 256, height: 256, color: Self.groundBrown)
            try writeImage(brown, type: "public.png", to: noSkyFolder.appendingPathComponent(Self.syntheticNoSky.brown))
            try Data("this file is plain text".utf8).write(to: noSkyFolder.appendingPathComponent(Self.syntheticNoSky.notImage))
            try Data("memo".utf8).write(to: noSkyFolder.appendingPathComponent(Self.syntheticNoSky.text))
            return root
        }

        // MARK: - 1. 実写のフォルダ（あれば数字を出す・無ければ飛ばす）

        /// assert は置かない。区分ごとの件数と数字だけをコンソールに出す（ファイル名・パスは出さない）
        func testRealPhotoFolderPrintsNumbersPerCategory() async throws {
            let root = URL(fileURLWithPath: Self.realInputRootPath, isDirectory: true)
            let extractor = SkyCoverageSignalExtractor()
            guard let report = await SkyPoCHarness.run(root: root, extractor: extractor) else {
                throw XCTSkip("実写の入力フォルダが無いので飛ばす: \(Self.realInputRootPath)")
            }
            print("=== 方式B（空の面積）PoC の試し台：長辺 \(extractor.inputLongSide)・品質 export ===")
            print("（maskConfidence は白黒のはっきり度で、空らしさではない）")
            SkyPoCHarness.reportLines(report).forEach { print($0) }
        }

        // MARK: - 2・3. 合成のフォルダ（毎回動く）

        /// 報告の行に、どのファイル名も（拡張子を除いた名前も）入っていないこと。
        /// 失敗の文には名前を出さず、行の番号だけを出す。行が無いと確かめが空回りするので、それも赤にする
        private func assertNoFileNames(in lines: [String], names: [String], file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertFalse(lines.isEmpty, "報告の行が無い（確かめが空回りする）", file: file, line: line)
            let needles = names.flatMap { [$0, ($0 as NSString).deletingPathExtension] }
            for (index, text) in lines.enumerated() {
                let leaked = needles.contains { text.contains($0) }
                XCTAssertFalse(leaked, "報告の \(index) 行目にファイル名が入った", file: file, line: line)
            }
        }

        func testSyntheticFolderCountsImagesAndKeepsNamesOutOfReport() async throws {
            let root = try makeSyntheticRoot()
            let maybeReport = await SkyPoCHarness.run(root: root, extractor: SkyCoverageSignalExtractor())
            let report = try XCTUnwrap(maybeReport, "合成のフォルダがあるのに報告が nil")

            let main = try XCTUnwrap(report.byCategory[.skyMain])
            XCTAssertEqual([main.found, main.unreadable, main.failed], [2, 0, 0], "main の見つけた・読めない・部品の失敗")

            // none は、テキストのファイルが拡張子で外れて 2 枚。中身が画像でないファイル 1 つが読めない
            let noSky = try XCTUnwrap(report.byCategory[.noSky])
            XCTAssertEqual([noSky.found, noSky.unreadable, noSky.failed], [2, 1, 0], "none の見つけた・読めない・部品の失敗")

            let partial = try XCTUnwrap(report.byCategory[.skyPartial])
            XCTAssertEqual(partial.found, 0, "フォルダの無い partial は 0 枚")
            XCTAssertNil(partial.coverage, "0 枚なら coverage の統計は nil")
            XCTAssertNil(partial.maskConfidence, "0 枚なら maskConfidence の統計は nil")

            let mainCoverage = try XCTUnwrap(main.coverage)
            let noSkyCoverage = try XCTUnwrap(noSky.coverage)
            XCTAssertGreaterThan(mainCoverage.mean, noSkyCoverage.mean, "空色の平均 coverage が茶色より大きいはず")

            let lines = SkyPoCHarness.reportLines(report)
            XCTAssertEqual(lines.count, SkyPoCTruthCategory.allCases.count, "区分ごとに 1 行")
            assertNoFileNames(in: lines, names: Self.syntheticFileNames)
        }

        /// 陽性対照：ファイル名を行に足す作り（既存の目視ハーネスの print の形）では、名前の確かめが赤になる
        func testReportLinesNamePositiveControlLinesWithFileNamesFail() async throws {
            let root = try makeSyntheticRoot()
            let maybeReport = await SkyPoCHarness.run(root: root, extractor: SkyCoverageSignalExtractor())
            let report = try XCTUnwrap(maybeReport, "合成のフォルダがあるのに報告が nil")
            let listing = try XCTUnwrap(SkyPoCHarness.listImages(root: root))
            let brokenLines = BrokenHarness.reportLinesWithFileNames(report, listing: listing)
            XCTExpectFailure("ファイル名を足す作りでは「名前が入っていない」の確かめが失敗するはず") {
                assertNoFileNames(in: brokenLines, names: Self.syntheticFileNames)
            }
        }

        // MARK: - 4. listImages の絞り込み・隠しファイル・名前順

        private static let listingExpectedMain = ["a-first.jpg", "b-second.PNG", "c-third.heic", "d-fourth.JPEG"]
        private static let listingExpectedNoSky = ["z-only.png"]

        /// main に、名前順と違う順で、画像の拡張子（大文字小文字まじり）・隠しファイル・画像でない拡張子を置く。
        /// 隠しファイルは画像の拡張子にする（.DS_Store だと拡張子で落ちて、除外を確かめたことにならない）
        private func makeListingRoot() throws -> URL {
            let root = try makeTemporaryRoot()
            let mainFolder = try makeCategoryFolder(.skyMain, in: root)
            let noSkyFolder = try makeCategoryFolder(.noSky, in: root)
            for name in ["d-fourth.JPEG", "f-notes.txt", "b-second.PNG", ".hidden.jpg", "a-first.jpg", "g-clip.mov", "c-third.heic"] {
                try Data().write(to: mainFolder.appendingPathComponent(name))
            }
            for name in Self.listingExpectedNoSky {
                try Data().write(to: noSkyFolder.appendingPathComponent(name))
            }
            return root
        }

        private func assertListingFiltersAndSorts(_ listing: [SkyPoCTruthCategory: [URL]]?, file: StaticString = #filePath, line: UInt = #line) {
            guard let listing else {
                return XCTFail("フォルダがあるのに一覧が nil", file: file, line: line)
            }
            let names = { (category: SkyPoCTruthCategory) in listing[category]?.map(\.lastPathComponent) }
            XCTAssertEqual(names(.skyMain), Self.listingExpectedMain, "main は画像の拡張子だけ・隠しファイル抜き・名前順のはず", file: file, line: line)
            XCTAssertEqual(names(.skyPartial), [String](), "フォルダの無い区分は空の配列のはず", file: file, line: line)
            XCTAssertEqual(names(.noSky), Self.listingExpectedNoSky, "none の一覧", file: file, line: line)
        }

        func testListImagesFiltersExtensionsSkipsHiddenAndSortsByName() throws {
            let root = try makeListingRoot()
            assertListingFiltersAndSorts(SkyPoCHarness.listImages(root: root))
        }

        /// 陽性対照：拡張子を絞らない作りでは、main に f-notes.txt と g-clip.mov が混ざって赤になる
        func testListImagesPositiveControlNotFilteringExtensionsFails() throws {
            let root = try makeListingRoot()
            let listing = BrokenHarness.listImagesWithoutExtensionFilter(root: root)
            XCTExpectFailure("拡張子を絞らない作りでは「画像の拡張子だけ」の確かめが失敗するはず") {
                assertListingFiltersAndSorts(listing)
            }
        }

        // MARK: - 5. listImages は root が無ければ nil

        /// 無い root と、フォルダでなくファイルの root を用意する
        private func makeMissingAndPlainFileRoots() throws -> (missing: URL, plainFile: URL) {
            let temp = try makeTemporaryRoot()
            let plainFile = temp.appendingPathComponent("plain-file")
            try Data().write(to: plainFile)
            return (temp.appendingPathComponent("not-here", isDirectory: true), plainFile)
        }

        /// root が無いときも、root がフォルダでなくファイルのときも nil
        private func assertMissingRootGivesNil(
            _ list: (URL) -> [SkyPoCTruthCategory: [URL]]?, roots: (missing: URL, plainFile: URL),
            file: StaticString = #filePath, line: UInt = #line
        ) {
            XCTAssertNil(list(roots.missing), "root が無いときは nil のはず", file: file, line: line)
            XCTAssertNil(list(roots.plainFile), "root がフォルダでないときは nil のはず", file: file, line: line)
        }

        func testListImagesReturnsNilWhenRootIsMissing() throws {
            let roots = try makeMissingAndPlainFileRoots()
            assertMissingRootGivesNil({ SkyPoCHarness.listImages(root: $0) }, roots: roots)
        }

        /// 陽性対照：無いときに空の辞書を返す作りでは、nil の確かめが 2 つとも赤になる
        func testListImagesMissingRootPositiveControlEmptyDictionaryFails() throws {
            let roots = try makeMissingAndPlainFileRoots()
            XCTExpectFailure("空の辞書を返す作りでは「nil」の確かめが失敗するはず") {
                assertMissingRootGivesNil({ BrokenHarness.listImagesEmptyWhenMissing(root: $0) }, roots: roots)
            }
        }

        // MARK: - 6. loadImage は EXIF の向きを焼き込んで .up で返す

        /// 生の 40×20 を EXIF の向き 6（.right）付きの JPEG で書いた写真を読むと、20×40・.up になる
        private func assertLoadedUpright(_ image: SkyClassificationImage?, file: StaticString = #filePath, line: UInt = #line) {
            guard let image else {
                return XCTFail("画像が読めていない", file: file, line: line)
            }
            XCTAssertEqual([image.cgImage.width, image.cgImage.height], [20, 40], "向きを焼き込んだ幅と高さのはず", file: file, line: line)
            XCTAssertEqual(image.orientation, .up, "焼き込み済みなので .up のはず（EXIF の向きを渡すと二重に回る）", file: file, line: line)
            XCTAssertFalse(image.isDegraded, "試し台の画像は isDegraded=false", file: file, line: line)
        }

        private func makeRotatedJPEG() throws -> URL {
            let url = try makeTemporaryRoot().appendingPathComponent("rotated-sample.jpg")
            let raw = try makeSolidImage(width: 40, height: 20, color: Self.skyBlue)
            try writeImage(raw, type: "public.jpeg", properties: [kCGImagePropertyOrientation: 6], to: url)
            return url
        }

        // maxPixelSize は生の長辺と同じ 40 にする（縮小版が拡大されるかどうかに頼らないため）
        func testLoadImageBakesExifOrientationAndReturnsUp() throws {
            let url = try makeRotatedJPEG()
            assertLoadedUpright(SkyPoCHarness.loadImage(url: url, maxPixelSize: 40))
        }

        /// 陽性対照：焼き込んだうえに EXIF の向き（.right）も渡す作り（二重回転）では、orientation が .right になって赤になる
        func testLoadImagePositiveControlPassingExifOrientationTooFails() throws {
            let url = try makeRotatedJPEG()
            let image = BrokenHarness.loadImageDoubleRotated(url: url, maxPixelSize: 40)
            XCTExpectFailure("EXIF の向きも渡す作りでは「.up」の確かめが失敗するはず") {
                assertLoadedUpright(image)
            }
        }

        // MARK: - 7. summarize の最小・中央値・最大・平均

        // 入力は並んでいない順にする（並べ替えずに真ん中を取る作りと答えが違うように）。
        // 値は 2 進で割り切れる数にしてあるので、和と平均に丸めの誤差が出ない（統計をそのまま == で比べてよい）
        // - 奇数個：並べると 0.125, 0.25, 0.5, 0.75, 0.875 → 中央値 0.5（並べないと真ん中は 0.875）
        // - 偶数個：並べると 0.125, 0.25, 0.5, 0.75 → 中央値 0.375（並べないと (0.125+0.5)/2 = 0.3125）
        private func assertSummaries(_ summarize: ([Double]) -> SkyPoCStats?, file: StaticString = #filePath, line: UInt = #line) {
            let odd = SkyPoCStats(count: 5, minimum: 0.125, median: 0.5, maximum: 0.875, mean: 0.5)
            XCTAssertEqual(summarize([0.75, 0.125, 0.875, 0.25, 0.5]), odd, "奇数個の統計", file: file, line: line)
            let even = SkyPoCStats(count: 4, minimum: 0.125, median: 0.375, maximum: 0.75, mean: 0.40625)
            XCTAssertEqual(summarize([0.75, 0.125, 0.5, 0.25]), even, "偶数個の統計", file: file, line: line)
            XCTAssertNil(summarize([]), "空なら nil のはず", file: file, line: line)
        }

        func testSummarizeGivesMinimumMedianMaximumAndMean() {
            assertSummaries { SkyPoCHarness.summarize($0) }
        }

        /// 陽性対照：並べ替えずに真ん中を取る作りでは、中央値が 0.875・0.3125 になって赤になる
        func testSummarizePositiveControlUnsortedMedianFails() {
            XCTExpectFailure("並べ替えない作りでは「中央値」の確かめが失敗するはず") {
                assertSummaries { BrokenHarness.summarizeWithoutSorting($0) }
            }
        }
    }

    // MARK: - 試し台の部品（このファイルの中だけ）

    /// 正解の区分（rawValue がフォルダの名前）。case 名に none を使わない（Optional.none と紛れるため）
    private enum SkyPoCTruthCategory: String, CaseIterable {
        case skyMain = "main" // 空が主体
        case skyPartial = "partial" // 空は一部だけ
        case noSky = "none" // 空でない
    }

    /// 数字の要約（median は、偶数個のときは真ん中 2 つの平均）
    private struct SkyPoCStats: Equatable {
        let count: Int
        let minimum: Double
        let median: Double
        let maximum: Double
        let mean: Double
    }

    /// 区分ごとの数字。ファイル名・パス・撮影日時は持たせない
    private struct SkyPoCCategoryReport {
        /// 見つけた枚数（拡張子で絞り、隠しファイルを除いた後）・画像として読めなかった枚数・部品（signals）が失敗した枚数
        let found: Int
        let unreadable: Int
        let failed: Int
        /// skyCoverage と maskConfidence の統計（0 枚なら nil）。maskConfidence は白黒のはっきり度で、空らしさではない
        let coverage: SkyPoCStats?
        let maskConfidence: SkyPoCStats?
    }

    /// 試し台の報告（区分ごと）
    private struct SkyPoCReport {
        let byCategory: [SkyPoCTruthCategory: SkyPoCCategoryReport]
    }

    /// 試し台の部品。写真の名前は報告に持たせず、print もしない（print するのはテストの側で、数字の行だけ）
    private enum SkyPoCHarness {
        /// 読む拡張子（小文字にして比べる）
        static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "heic"]

        /// 画像として数えるか（「.」で始まる隠しファイルを除き、拡張子で絞る）
        static func isListedImage(_ url: URL) -> Bool {
            !url.lastPathComponent.hasPrefix(".") && imageExtensions.contains(url.pathExtension.lowercased())
        }

        /// root の下の区分ごとのフォルダから、画像の URL を名前順に集める。
        /// root が無いかフォルダでなければ nil。区分のフォルダが無ければ空の配列
        static func listImages(root: URL) -> [SkyPoCTruthCategory: [URL]]? {
            listFiles(root: root, keep: isListedImage)
        }

        /// listImages の中身。keep で残すものを決める（壊した作りも同じ道を通るよう、ここだけを分けた）。
        /// 隠しファイルは keep の側で外す（options で隠さない＝除外をテストで確かめられるように）
        static func listFiles(root: URL, keep: (URL) -> Bool) -> [SkyPoCTruthCategory: [URL]]? {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isDirectory), isDirectory.boolValue else {
                return nil
            }
            var listing: [SkyPoCTruthCategory: [URL]] = [:]
            for category in SkyPoCTruthCategory.allCases {
                let folder = root.appendingPathComponent(category.rawValue, isDirectory: true)
                let contents = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [])) ?? []
                listing[category] = contents.filter(keep).sorted { $0.lastPathComponent < $1.lastPathComponent }
            }
            return listing
        }

        /// 長辺 maxPixelSize 以下の縮小版を、EXIF の向きを焼き込んで読む。
        /// 向きは焼き込み済みなので orientation は .up にする（EXIF の向きを渡すと二重に回る）
        static func loadImage(url: URL, maxPixelSize: Int) -> SkyClassificationImage? {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0 else {
                return nil
            }
            let options: [CFString: Any] = [
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceCreateThumbnailFromImageAlways: true,
            ]
            guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
                return nil
            }
            return SkyClassificationImage(cgImage: cgImage, orientation: .up, isDegraded: false)
        }

        /// 件数・最小・中央値（偶数個は真ん中 2 つの平均）・最大・平均。空なら nil
        static func summarize(_ values: [Double]) -> SkyPoCStats? {
            guard !values.isEmpty else { return nil }
            let sorted = values.sorted()
            let middle = sorted.count / 2
            let median = sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
            let mean = sorted.reduce(0, +) / Double(sorted.count)
            return SkyPoCStats(count: sorted.count, minimum: sorted[0], median: median, maximum: sorted[sorted.count - 1], mean: mean)
        }

        /// root の下の写真を 1 枚ずつ読み、部品の信号を 1 回ずつ取って、区分ごとに数える。
        /// root が無ければ nil。名前は報告に持たせない
        static func run(root: URL, extractor: SkyCoverageSignalExtractor) async -> SkyPoCReport? {
            guard let listing = listImages(root: root) else { return nil }
            var byCategory: [SkyPoCTruthCategory: SkyPoCCategoryReport] = [:]
            for category in SkyPoCTruthCategory.allCases {
                let urls = listing[category] ?? []
                var unreadable = 0
                var failed = 0
                var coverages: [Double] = []
                var confidences: [Double] = []
                for url in urls {
                    guard let image = loadImage(url: url, maxPixelSize: extractor.inputLongSide) else {
                        unreadable += 1
                        continue
                    }
                    do {
                        let signals = try await extractor.signals(for: image)
                        if let coverage = signals.skyCoverage { coverages.append(coverage) }
                        if let confidence = signals.maskConfidence { confidences.append(confidence) }
                    } catch {
                        // 部品の失敗は数だけ数える（エラーの文も出さない）
                        failed += 1
                    }
                }
                byCategory[category] = SkyPoCCategoryReport(
                    found: urls.count, unreadable: unreadable, failed: failed,
                    coverage: summarize(coverages), maskConfidence: summarize(confidences)
                )
            }
            return SkyPoCReport(byCategory: byCategory)
        }

        /// 区分ごとの数字だけの行（ファイル名・パスを入れない）
        static func reportLines(_ report: SkyPoCReport) -> [String] {
            SkyPoCTruthCategory.allCases.map { category in
                guard let entry = report.byCategory[category] else {
                    return "\(category.rawValue): 記録なし"
                }
                return "\(category.rawValue): 見つけた \(entry.found)・読めない \(entry.unreadable)・部品の失敗 \(entry.failed)"
                    + "・coverage \(describe(entry.coverage))・maskConfidence \(describe(entry.maskConfidence))"
            }
        }

        /// 統計を 1 つの文字列にする（数字だけ）
        static func describe(_ stats: SkyPoCStats?) -> String {
            guard let stats else { return "なし" }
            let numbers = [stats.minimum, stats.median, stats.maximum, stats.mean].map { String(format: "%.3f", $0) }
            return "件数 \(stats.count) 最小 \(numbers[0]) 中央 \(numbers[1]) 最大 \(numbers[2]) 平均 \(numbers[3])"
        }
    }

    // MARK: - 壊した作り（陽性対照用・このファイルの中だけ）

    private enum BrokenHarness {
        /// 報告の行にファイル名を足す作り（既存の目視ハーネスの print の形）。この行は print しない
        static func reportLinesWithFileNames(_ report: SkyPoCReport, listing: [SkyPoCTruthCategory: [URL]]) -> [String] {
            let named: [String] = SkyPoCTruthCategory.allCases.flatMap { category in
                (listing[category] ?? []).map { "\(category.rawValue): \($0.lastPathComponent)" }
            }
            return SkyPoCHarness.reportLines(report) + named
        }

        /// 拡張子を絞らない作り（隠しファイルの除外と名前順は本物と同じ）
        static func listImagesWithoutExtensionFilter(root: URL) -> [SkyPoCTruthCategory: [URL]]? {
            SkyPoCHarness.listFiles(root: root) { !$0.lastPathComponent.hasPrefix(".") }
        }

        /// root が無いときに nil でなく空の辞書を返す作り
        static func listImagesEmptyWhenMissing(root: URL) -> [SkyPoCTruthCategory: [URL]]? {
            SkyPoCHarness.listImages(root: root) ?? [:]
        }

        /// 向きを焼き込んだうえに、ファイルの EXIF の向きも orientation に入れて渡す作り（二重回転）
        static func loadImageDoubleRotated(url: URL, maxPixelSize: Int) -> SkyClassificationImage? {
            guard let baked = SkyPoCHarness.loadImage(url: url, maxPixelSize: maxPixelSize) else { return nil }
            return SkyClassificationImage(cgImage: baked.cgImage, orientation: exifOrientation(of: url), isDegraded: false)
        }

        /// ファイルの EXIF の向きを読む（読めなければ .up）
        private static func exifOrientation(of url: URL) -> CGImagePropertyOrientation {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
                  let raw = (properties[kCGImagePropertyOrientation as String] as? NSNumber)?.uint32Value,
                  let orientation = CGImagePropertyOrientation(rawValue: raw)
            else {
                return .up
            }
            return orientation
        }

        /// 並べ替えずに真ん中を取る作り（最小・最大・平均は本物と同じ）
        static func summarizeWithoutSorting(_ values: [Double]) -> SkyPoCStats? {
            guard let minimum = values.min(), let maximum = values.max() else { return nil }
            let middle = values.count / 2
            let median = values.count.isMultiple(of: 2) ? (values[middle - 1] + values[middle]) / 2 : values[middle]
            let mean = values.reduce(0, +) / Double(values.count)
            return SkyPoCStats(count: values.count, minimum: minimum, median: median, maximum: maximum, mean: mean)
        }
    }
#endif
