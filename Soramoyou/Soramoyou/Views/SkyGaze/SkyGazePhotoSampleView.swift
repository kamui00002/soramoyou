//
//  SkyGazePhotoSampleView.swift
//  Soramoyou
//
//  「空を仰ぐ」の 1 枚の中身（写真と余白）を、通信しない「描いた絵」で試す見本（sky-gaze 5.2・DEBUG だけ） ⭐️
//
//  起動の引数 `-SkyGazePhotoSample` のときだけ、ContentView の代わりに出る（SoramoyouApp.swift の `SkyGazePreviewSwitch`）。
//  色の見本（`-SkyGazePreview`・`SkyGazePagerSampleView`）とは別の画面で、あちらは変えない。
//  縦のページ送り（`SkyGazePager`）の中身に、本番の 1 枚の中身（`SkyGazeSlideView`）をそのまま使う。
//  写真だけを、通信しない読み先（コードで描いた絵）に差し替える。縮め方・倍率・端を切らない形・状態の出し方は本番と同じ道を通る。
//
//  ページ（上から順）:
//  - 横長（3000×2000）・縦長（2000×3000）・正方形（2000×2000）・パノラマ（6000×1200）・縦のパノラマ（1200×6000）
//    縦のパノラマは、高さで大きさが決まる唯一の形（ほかは iPhone の縦向きでは幅で決まる）。写真が安全領域の上下に収まるかを、これで確かめる
//    四隅に色違いの四角、外周に白い枠、真ん中に丸と十字を描く（端が切れたら目で分かる）。余白の色が見えるよう、色のある skyColors を付ける
//  - 最初の 1 回だけ失敗し、「やり直す」を押すと読めるページ（やり直しの回数が 0 のときは必ず失敗する。ページを作り直すと、また 0 から）
//  - 読み込みが遅いページ（起動の引数 `-SkyGazePhotoSampleSlowSeconds <秒>` で待つ秒数を変えられる。既定 3 秒）
//  - 写真が 3 枚の投稿・10 枚の投稿（sky-gaze 5.3。横めくりと、何枚目かのドット ●○○ を試す。並びの最後に足した）
//    絵は枚目ごとに形と色を変える（横長 1500×1000・縦に長い 1000×2200・正方形 1200×1200 の繰り返し）。
//    縦に長い絵は安全領域の上の端まで届くので、明るい絵の上にドットが載ったときの見え方を確かめられる。
//    3 枚の投稿は、余白の色も明るくしてある（明るい空の上のドットの見え方を確かめる）
//  - 写真が 2 枚で、2 枚目が最初の 1 回だけ失敗する投稿（sky-gaze 5.3。横めくりのページの中の「やり直す」が、上に重ねた幕とドットに邪魔されずに押せるかを試す）
//
//  ほかの起動の引数:
//  - `-SkyGazePhotoSampleStart <ページの名前>`: 最初に見せるページ（landscape・portrait・square・panorama・vertical-panorama・fail-once・slow・multi-3・multi-10・multi-fail。既定は landscape）
//  - `-SkyGazePhotoSampleHUDAtBottom`: 計測の文字を左下に出す（既定は左上。左上だと、画面の上の段に出るドットに重なって見えないため。5.3）
//
//  左上の小さい文字が計測。UI テスト（SkyGazePhotoUITests）は、ここを識別子（SkyGazePhotoSample.*）で読む。
//  - current: 今のページ（`onSettle` で変わる）
//  - safeArea: 画面の安全領域の枠（画面の座標で "x,y,幅,高さ"。写真がこの中に収まっているかを UI テストが比べる）
//  - spinnerCounts: ページごとの、くるくるが画面に出た回数（`SkyGazeSlideDiagnostics`）
//
//  見本の写真は、起動ごとに違う鍵でメモリにだけ入れる（ディスクに残すと、次の起動で遅いページ・失敗のページがすぐ出てしまうため）。
//

#if DEBUG
    import Combine
    import Kingfisher
    import SwiftUI
    import UIKit

    // MARK: - 画面

    /// 写真と余白の見本 ⭐️（DEBUG だけ）
    struct SkyGazePhotoSampleView: View {
        // MARK: - Properties

        /// 並び・今のページ・写真の読み先
        @StateObject private var model = SkyGazePhotoSampleModel()

        // MARK: - Body

        var body: some View {
            // GeometryReader は安全領域の中に置かれるので、その枠が「画面の安全領域」になる（UI テストの物差し）
            GeometryReader { proxy in
                // 計測の文字は左上（起動の引数 `-SkyGazePhotoSampleHUDAtBottom` のときだけ左下。上の段のドットに重ねないため）
                ZStack(alignment: model.isHUDAtBottom ? .bottomLeading : .topLeading) {
                    SkyGazePager(
                        pages: model.pages,
                        currentPage: model.currentPage,
                        onSettle: { model.currentPage = $0 }
                    ) { page in
                        model.slide(for: page)
                    }
                    .ignoresSafeArea()

                    SkyGazePhotoSampleHUD(model: model, safeAreaFrame: proxy.frame(in: .global))
                        // 計測の文字は払いの邪魔をしない（読み上げの要素としては残るので、UI テストから読める）
                        .allowsHitTesting(false)
                }
            }
        }
    }

    // MARK: - ページの種類

    /// 見本のページの種類（名前は起動の引数 `-SkyGazePhotoSampleStart` でも使う）
    enum SkyGazePhotoSampleKind: String, CaseIterable {
        /// 横長（3000×2000）
        case landscape
        /// 縦長（2000×3000）
        case portrait
        /// 正方形（2000×2000）
        case square
        /// パノラマ（6000×1200）
        case panorama
        /// 縦のパノラマ（1200×6000。高さで大きさが決まる）
        case verticalPanorama = "vertical-panorama"
        /// 最初の 1 回だけ失敗し、やり直すと読める（絵は横長と同じ大きさ）
        case failOnce = "fail-once"
        /// 読み込みが遅い（絵は縦長と同じ大きさ）
        case slow
        /// 写真が 3 枚の投稿（横めくりと、何枚目かのドット。sky-gaze 5.3）
        case multi3 = "multi-3"
        /// 写真が 10 枚の投稿（1 投稿の上限。ドットが 10 個。sky-gaze 5.3）
        case multi10 = "multi-10"
        /// 写真が 2 枚の投稿。2 枚目は最初の 1 回だけ失敗し、やり直すと読める（横めくりのページの中の「やり直す」。sky-gaze 5.3）
        case multiFail = "multi-fail"

        /// 投稿の ID（識別子の後ろに付く。UI テストはこの名前で写真・くるくる・失敗の文・やり直すボタンを探す）
        var postID: String {
            "sample-\(rawValue)"
        }

        /// 写真の数（複数枚の種類だけ 2 以上。ほかは 1）
        var photoCount: Int {
            switch self {
            case .landscape, .portrait, .square, .panorama, .verticalPanorama, .failOnce, .slow:
                1
            case .multi3:
                3
            case .multi10:
                10
            case .multiFail:
                2
            }
        }

        /// 複数枚の種類の、絵の大きさ（ピクセル）の繰り返し（横長・縦に長い・正方形）
        ///
        /// 2 つ目の縦に長い形（1000×2200）は、iPhone の縦向きで高さが決まり、安全領域の上の端まで届く
        /// （上の段のドットが、絵の上に載る）。絵は小さめにする（見本を開くときに全部描くので、大きいと起動が遅くなるため）。
        private static let multiPixelSizes = [
            CGSize(width: 1500, height: 1000),
            CGSize(width: 1000, height: 2200),
            CGSize(width: 1200, height: 1200),
        ]

        /// 描く絵の大きさ（ピクセル）
        /// - Parameter photoIndex: 何枚目か（0 始まり。複数枚の種類だけ、枚目で形を変える）
        func pixelSize(photoIndex: Int) -> CGSize {
            switch self {
            case .landscape, .failOnce:
                CGSize(width: 3000, height: 2000)
            case .portrait, .slow:
                CGSize(width: 2000, height: 3000)
            case .square:
                CGSize(width: 2000, height: 2000)
            case .panorama:
                CGSize(width: 6000, height: 1200)
            case .verticalPanorama:
                CGSize(width: 1200, height: 6000)
            case .multi3, .multi10, .multiFail:
                Self.multiPixelSizes[photoIndex % Self.multiPixelSizes.count]
            }
        }

        /// 余白の色（投稿に保存された空の色の代わり。写真の地の色と見分けられる色にする）
        var skyColors: [String] {
            switch self {
            case .landscape:
                ["#FF8A65", "#5E35B1"]
            case .portrait:
                ["#1E88E5", "#0D47A1"]
            case .square:
                ["#26A69A"]
            case .panorama:
                ["#FFB74D", "#F06292", "#4FC3F7"]
            case .verticalPanorama:
                ["#AED581", "#33691E"]
            case .failOnce:
                ["#78909C", "#37474F"]
            case .slow:
                ["#90CAF9", "#1565C0"]
            case .multi3:
                // 明るい空（白に近い色）。この上でドットが見えるかを確かめる
                ["#E1F5FE", "#FFFFFF"]
            case .multi10:
                ["#FFCC80", "#EF5350"]
            case .multiFail:
                ["#B0BEC5", "#455A64"]
            }
        }

        /// 絵の地の色
        /// - Parameter photoIndex: 何枚目か（0 始まり。複数枚の種類だけ、枚目で色を変える）
        func fillColor(photoIndex: Int) -> UIColor {
            switch self {
            case .landscape:
                UIColor(red: 0.56, green: 0.77, blue: 1.0, alpha: 1)
            case .portrait:
                UIColor(red: 0.65, green: 0.84, blue: 0.65, alpha: 1)
            case .square:
                UIColor(red: 1.0, green: 0.88, blue: 0.51, alpha: 1)
            case .panorama:
                UIColor(red: 0.81, green: 0.58, blue: 0.85, alpha: 1)
            case .verticalPanorama:
                UIColor(red: 1.0, green: 0.8, blue: 0.6, alpha: 1)
            case .failOnce:
                UIColor(red: 0.95, green: 0.75, blue: 0.75, alpha: 1)
            case .slow:
                UIColor(red: 0.75, green: 0.85, blue: 0.95, alpha: 1)
            case .multi3, .multi10, .multiFail:
                // 枚目ごとに色相をずらした、明るい色（隣の枚目と見分けられ、明るい絵の上のドットの見え方も確かめられる）
                UIColor(hue: CGFloat(photoIndex % 10) / 10, saturation: 0.25, brightness: 1, alpha: 1)
            }
        }

        /// 絵に描く名前
        /// - Parameter photoIndex: 何枚目か（0 始まり。複数枚の種類だけ、「何枚中の何枚目か」を入れる）
        func title(photoIndex: Int) -> String {
            switch self {
            case .landscape:
                "横長"
            case .portrait:
                "縦長"
            case .square:
                "正方形"
            case .panorama:
                "パノラマ"
            case .verticalPanorama:
                "縦のパノラマ"
            case .failOnce:
                "1回だけ失敗"
            case .slow:
                "遅い"
            case .multi3, .multi10, .multiFail:
                "\(photoCount)枚の\(photoIndex + 1)"
            }
        }
    }

    /// 見本の絵 1 枚（ページの種類と、その中の何枚目か。描いた絵の置き場の鍵にも使う）
    struct SkyGazeSamplePicture: Hashable {
        /// ページの種類
        let kind: SkyGazePhotoSampleKind
        /// 何枚目か（0 始まり。写真が 1 枚の種類は 0 だけ）
        let photoIndex: Int
    }

    // MARK: - 並びと読み先

    /// 見本の並び・今のページ・写真の読み先 ⭐️（DEBUG だけ）
    @MainActor
    final class SkyGazePhotoSampleModel: ObservableObject {
        // MARK: - Constants

        /// 遅いページの待つ秒数を変える起動の引数
        static let slowSecondsArgument = "-SkyGazePhotoSampleSlowSeconds"
        /// 最初に見せるページを変える起動の引数
        static let startArgument = "-SkyGazePhotoSampleStart"
        /// 計測の文字を左下に出す起動の引数（既定は左上。上の段に出るドットに重ねないため。sky-gaze 5.3）
        static let hudAtBottomArgument = "-SkyGazePhotoSampleHUDAtBottom"
        /// 遅いページの待つ秒数の既定
        static let defaultSlowSeconds: Double = 3

        // MARK: - Properties

        /// 並び（種類の順）
        let pages: [SkyGazePage]
        /// 今のページ（`onSettle` で変わる）
        @Published var currentPage: SkyGazePage?
        /// 計測の文字を左下に出すか（起動の引数 `-SkyGazePhotoSampleHUDAtBottom`）
        let isHUDAtBottom: Bool

        /// 遅いページの待つ秒数
        private let slowSeconds: Double
        /// 起動ごとに変える鍵の頭（見本の写真を、前の起動のキャッシュと取り違えないため）
        private let launchToken = UUID().uuidString
        /// 種類ごとの投稿（余白の色と識別子に使う）
        private let postsByID: [String: (kind: SkyGazePhotoSampleKind, post: Post)]

        // MARK: - Initialization

        /// 初期化
        /// - Parameter arguments: 起動の引数（遅いページの秒数・最初のページを読む）
        init(arguments: [String] = ProcessInfo.processInfo.arguments) {
            var postsByID: [String: (kind: SkyGazePhotoSampleKind, post: Post)] = [:]
            for kind in SkyGazePhotoSampleKind.allCases {
                // 写真の情報の中身は使わない（読み先は見本の口で差し替える）。枚数だけは本番と同じく `images.count` で伝えるので、
                // 中身の無い写真の情報を枚数ぶん入れる（1 枚の種類は 1 つ。横めくりにするかは、本番と同じ決まりで決まる）
                let images = (0 ..< kind.photoCount).map { index in
                    let size = kind.pixelSize(photoIndex: index)
                    return ImageInfo(url: "", width: Int(size.width), height: Int(size.height), order: index)
                }
                postsByID[kind.postID] = (kind, Post(id: kind.postID, userId: "sample", images: images, skyColors: kind.skyColors))
            }
            self.postsByID = postsByID
            pages = SkyGazePhotoSampleKind.allCases.map { .post($0.postID) }
            isHUDAtBottom = arguments.contains(Self.hudAtBottomArgument)
            slowSeconds = Self.parseSlowSeconds(from: arguments)
            let startKind = Self.parseStartKind(from: arguments) ?? .landscape
            currentPage = .post(startKind.postID)
            // 絵は最初に全部描いておく（読み込みの時間を「描く時間」で伸ばさないため。
            // 伸びると、すぐ読めるはずのページでも 0.5 秒を越えて、くるくるが出てしまう）
            SkyGazeSampleDrawing.prepareAll()
        }

        // MARK: - 1 枚の中身

        /// 1 枚の中身（本番の `SkyGazeSlideView`。写真だけ、見本の読み先に差し替える）
        @ViewBuilder
        func slide(for page: SkyGazePage) -> some View {
            if case let .post(id) = page, let entry = postsByID[id] {
                SkyGazeSlideView(
                    post: entry.post,
                    // 本番と同じ口（今のページでなくなったら、複数枚の横めくりが 1 枚目に戻る）
                    isCurrentPage: page == currentPage,
                    samplePhotoProvider: { [launchToken, slowSeconds] photoIndex, retryCount in
                        Self.provider(
                            for: SkyGazeSamplePicture(kind: entry.kind, photoIndex: photoIndex),
                            retryCount: retryCount,
                            launchToken: launchToken,
                            slowSeconds: slowSeconds
                        )
                    }
                )
            } else {
                // 見本の並びは投稿のページだけなので、ふつうはここに来ない
                Color.black
                    .ignoresSafeArea()
            }
        }

        /// 計測に出す、今のページの名前（無ければ "none"）
        var currentLabel: String {
            guard case let .post(id) = currentPage else { return "none" }
            return id
        }

        // MARK: - Private Methods

        /// 絵（種類と何枚目か）とやり直しの回数から、写真の読み先を作る
        ///
        /// 鍵は「起動ごとの頭＋種類」（複数枚の種類だけ、後ろに何枚目かを付けて枚ごとに分ける）。
        /// 失敗のページは、やり直しの回数が 0 のときは必ず失敗し、1 以上で読める
        /// （ページを作り直すと回数が 0 に戻るので、また失敗する。読めた後はメモリのキャッシュから出る）。
        /// 2 枚目が失敗する投稿（multi-fail）は、2 枚目だけが同じ動きをする。
        private nonisolated static func provider(
            for picture: SkyGazeSamplePicture,
            retryCount: Int,
            launchToken: String,
            slowSeconds: Double
        ) -> any ImageDataProvider {
            let kind = picture.kind
            var cacheKey = "SkyGazePhotoSample-\(launchToken)-\(kind.rawValue)"
            if kind.photoCount > 1 {
                cacheKey += "-\(picture.photoIndex + 1)"
            }
            switch kind {
            case .failOnce where retryCount == 0:
                return SkyGazeSampleFailingPhotoProvider(cacheKey: cacheKey)
            case .multiFail where picture.photoIndex == 1 && retryCount == 0:
                return SkyGazeSampleFailingPhotoProvider(cacheKey: cacheKey)
            case .slow:
                return SkyGazeSampleDrawnPhotoProvider(cacheKey: cacheKey, picture: picture, delaySeconds: slowSeconds)
            default:
                return SkyGazeSampleDrawnPhotoProvider(cacheKey: cacheKey, picture: picture, delaySeconds: 0)
            }
        }

        /// 遅いページの待つ秒数を読む（無い・読めない・負の数なら既定）
        private static func parseSlowSeconds(from arguments: [String]) -> Double {
            guard let index = arguments.firstIndex(of: slowSecondsArgument),
                  arguments.indices.contains(index + 1),
                  let value = Double(arguments[index + 1]),
                  value >= 0 else { return defaultSlowSeconds }
            return value
        }

        /// 最初に見せるページを読む（無い・読めない名前なら nil）
        private static func parseStartKind(from arguments: [String]) -> SkyGazePhotoSampleKind? {
            guard let index = arguments.firstIndex(of: startArgument),
                  arguments.indices.contains(index + 1) else { return nil }
            return SkyGazePhotoSampleKind(rawValue: arguments[index + 1])
        }
    }

    // MARK: - 見本の写真の読み先

    /// コードで描いた絵を返す読み先（通信しない。遅いページは待ってから返す）
    struct SkyGazeSampleDrawnPhotoProvider: ImageDataProvider {
        /// キャッシュの鍵
        let cacheKey: String
        /// 描く絵（種類と何枚目か）
        let picture: SkyGazeSamplePicture
        /// 返すまで待つ秒数（0 なら待たない）
        let delaySeconds: Double

        func data(handler: @escaping @Sendable (Result<Data, any Error>) -> Void) {
            // Kingfisher はここを main から呼ぶことがある。大きな絵を描くので、main を止めないよう裏で描く
            let picture = picture
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + delaySeconds) {
                if let data = SkyGazeSampleDrawing.jpegData(for: picture) {
                    handler(.success(data))
                } else {
                    handler(.failure(SkyGazeSampleError.drawingFailed))
                }
            }
        }
    }

    /// 必ず失敗する読み先（失敗のページの、やり直す前）
    struct SkyGazeSampleFailingPhotoProvider: ImageDataProvider {
        /// キャッシュの鍵（読めたときと同じ鍵。読めた後は、キャッシュから出る）
        let cacheKey: String

        func data(handler: @escaping @Sendable (Result<Data, any Error>) -> Void) {
            DispatchQueue.global(qos: .userInitiated).async {
                handler(.failure(SkyGazeSampleError.intentionalFailure))
            }
        }
    }

    /// 見本の読み先の失敗
    enum SkyGazeSampleError: Error {
        /// 失敗のページで、わざと失敗させた
        case intentionalFailure
        /// 絵を描けなかった
        case drawingFailed
    }

    // MARK: - 絵を描く

    /// 見本の絵を描いて JPEG にする（絵ごとに 1 回だけ描き、後は写しを返す）
    enum SkyGazeSampleDrawing {
        /// 描いた絵の置き場（絵＝種類と何枚目か、ごと。どのスレッドからも読めるよう、鍵をかけて持つ）
        private final class Store: @unchecked Sendable {
            private let lock = NSLock()
            private var dataByPicture: [SkyGazeSamplePicture: Data] = [:]

            func data(for picture: SkyGazeSamplePicture, make: () -> Data?) -> Data? {
                lock.lock()
                defer { lock.unlock() }
                if let data = dataByPicture[picture] {
                    return data
                }
                let data = make()
                dataByPicture[picture] = data
                return data
            }
        }

        /// 描いた絵の置き場
        private static let store = Store()

        /// 絵の JPEG（描けなければ nil）
        static func jpegData(for picture: SkyGazeSamplePicture) -> Data? {
            store.data(for: picture) { draw(picture) }
        }

        /// 全部の種類の絵（複数枚の種類は全部の枚目）を描いておく（見本を開いたときに 1 回。描いた後は写しを返すだけになる）
        static func prepareAll() {
            for kind in SkyGazePhotoSampleKind.allCases {
                for photoIndex in 0 ..< kind.photoCount {
                    _ = jpegData(for: SkyGazeSamplePicture(kind: kind, photoIndex: photoIndex))
                }
            }
        }

        /// 絵を描く（地の色・外周の白い枠・四隅の色違いの四角・真ん中の丸と十字・名前と大きさ）
        private static func draw(_ picture: SkyGazeSamplePicture) -> Data? {
            let kind = picture.kind
            let size = kind.pixelSize(photoIndex: picture.photoIndex)
            let format = UIGraphicsImageRendererFormat()
            // 1 ピクセル＝1 点で描く（絵のピクセルの大きさを pixelSize にそろえる）
            format.scale = 1
            format.opaque = true
            let renderer = UIGraphicsImageRenderer(size: size, format: format)
            let image = renderer.image { context in
                let cgContext = context.cgContext
                let bounds = CGRect(origin: .zero, size: size)
                let shortSide = min(size.width, size.height)

                // 地の色
                kind.fillColor(photoIndex: picture.photoIndex).setFill()
                cgContext.fill(bounds)

                // 外周の白い枠（端が切れると、枠が途切れて見える）
                let borderWidth = shortSide * 0.03
                UIColor.white.setStroke()
                cgContext.setLineWidth(borderWidth)
                cgContext.stroke(bounds.insetBy(dx: borderWidth / 2, dy: borderWidth / 2))

                // 四隅の色違いの四角（左上 赤・右上 緑・左下 青・右下 黄）
                let markSize = shortSide * 0.16
                let marks: [(CGPoint, UIColor)] = [
                    (CGPoint(x: 0, y: 0), .systemRed),
                    (CGPoint(x: size.width - markSize, y: 0), .systemGreen),
                    (CGPoint(x: 0, y: size.height - markSize), .systemBlue),
                    (CGPoint(x: size.width - markSize, y: size.height - markSize), .systemYellow),
                ]
                for (origin, color) in marks {
                    color.setFill()
                    cgContext.fill(CGRect(origin: origin, size: CGSize(width: markSize, height: markSize)))
                }

                // 真ん中の丸と十字
                let center = CGPoint(x: bounds.midX, y: bounds.midY)
                let radius = shortSide * 0.12
                UIColor.black.setStroke()
                cgContext.setLineWidth(shortSide * 0.015)
                cgContext.strokeEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
                cgContext.move(to: CGPoint(x: center.x - radius * 1.4, y: center.y))
                cgContext.addLine(to: CGPoint(x: center.x + radius * 1.4, y: center.y))
                cgContext.move(to: CGPoint(x: center.x, y: center.y - radius * 1.4))
                cgContext.addLine(to: CGPoint(x: center.x, y: center.y + radius * 1.4))
                cgContext.strokePath()

                // 名前と大きさ（真ん中の丸の上）
                let text = "\(kind.title(photoIndex: picture.photoIndex)) \(Int(size.width))×\(Int(size.height))" as NSString
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: UIFont.boldSystemFont(ofSize: shortSide * 0.07),
                    .foregroundColor: UIColor.black,
                ]
                let textSize = text.size(withAttributes: attributes)
                text.draw(
                    at: CGPoint(x: center.x - textSize.width / 2, y: center.y - radius * 1.6 - textSize.height),
                    withAttributes: attributes
                )
            }
            return image.jpegData(compressionQuality: 0.9)
        }
    }

    // MARK: - 計測の表示

    /// 左上の計測の表示（値ごとに識別子を付け、値の文字だけを読めるようにする）
    private struct SkyGazePhotoSampleHUD: View {
        // MARK: - Properties

        @ObservedObject var model: SkyGazePhotoSampleModel
        /// 画面の安全領域の枠（画面の座標）
        let safeAreaFrame: CGRect
        /// ページごとの、くるくるが画面に出た回数（`SkyGazeSlideDiagnostics` の写し。知らせが来るたびに写す）
        @State private var spinnerCounts: [String: Int] = SkyGazeSlideDiagnostics.spinnerAppearCounts

        // MARK: - Body

        var body: some View {
            VStack(alignment: .leading, spacing: 1) {
                row("今", model.currentLabel, key: "current")
                row("安全領域", safeAreaText, key: "safeArea")
                row("くるくる", spinnerCountsText, key: "spinnerCounts")
            }
            .font(.caption2.monospacedDigit())
            .foregroundColor(.white)
            .padding(6)
            .background(Color.black.opacity(0.55))
            .cornerRadius(6)
            .padding(.horizontal, 8)
            .onReceive(NotificationCenter.default.publisher(for: SkyGazeSlideDiagnostics.didChangeNotification)) { _ in
                spinnerCounts = SkyGazeSlideDiagnostics.spinnerAppearCounts
            }
        }

        // MARK: - Private

        /// ページごとのくるくるの数の文字（"名前:回数" をカンマでつなぐ。全部のページを種類の順に出す）
        private var spinnerCountsText: String {
            SkyGazePhotoSampleKind.allCases
                .map { "\($0.postID):\(spinnerCounts[$0.postID] ?? 0)" }
                .joined(separator: ",")
        }

        /// 安全領域の枠の文字（"x,y,幅,高さ"。小数 2 桁）
        private var safeAreaText: String {
            String(
                format: "%.2f,%.2f,%.2f,%.2f",
                Double(safeAreaFrame.minX),
                Double(safeAreaFrame.minY),
                Double(safeAreaFrame.width),
                Double(safeAreaFrame.height)
            )
        }

        /// 1 行（見出しと値。値の Text にだけ識別子を付ける）
        private func row(_ title: String, _ value: String, key: String) -> some View {
            HStack(spacing: 4) {
                Text(title)
                Text(value)
                    .accessibilityIdentifier("SkyGazePhotoSample.\(key)")
            }
        }
    }
#endif
