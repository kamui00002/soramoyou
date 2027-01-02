//
//  PostViewModel.swift
//  Soramoyou
//
//  Created on 2025-12-06.
//

import Combine
import Foundation
import UIKit

@MainActor
class PostViewModel: ObservableObject {
    @Published var selectedImages: [UIImage] = []
    @Published var editedImages: [UIImage] = []
    @Published var editSettings: EditSettings?
    /// 投稿に添付する完全な編集レシピ。
    /// パーソナルAI編集のコーパス記録・Post.attachedRecipe への添付に使う（旧 editSettings は残す）。
    /// ※ v1 は「代表1枚」: 複数画像投稿でも現在の編集レシピ1件のみを扱う（画像ごとのレシピ配列は将来対応）。
    private var editRecipe: EditRecipe?
    /// 画像ごとの独立した編集レシピ（EditView「次へ」経由・EditViewModel.currentEditRecipes()）。
    /// 学習コーパスへの記録に使う。未設定（下書き経路など）なら空のまま。
    private var editRecipes: [EditRecipe] = []
    /// 各画像の外部編集情報（写真Appバッジ表示用）⭐️ Issue #4
    /// 配列の index は selectedImages と対応する。Photos ライブラリ権限なしや
    /// 解決失敗時は対応する要素が nil。
    @Published var externalEditInfos: [ExternalEditInfo?] = []
    @Published var caption: String = ""
    /// 機能1: 投稿にまとう気分（mood）。nil=未選択。フレーム＋キャプションの世界観を決める。
    @Published var selectedMood: Mood?
    /// 選択中の枠スタイル（mood の色 × この形で焼き込む。mood 未選択時は無視）
    @Published var selectedFrameStyle: FrameStyle = .classic
    /// 機能1: フレーム（額縁）に焼き込む一言。通常の `caption`（ハッシュタグ用）とは完全に別。
    /// フレームには **この値のみ** を焼く（caption は一切フレームに出さない）。mood 選択時のみ意味を持つ。
    @Published var frameCaption: String = ""
    /// 機能1: フレーム文字色（"#RRGGBB"）。nil=おまかせ（style 自動色）。mood 選択時のみ意味を持つ。
    @Published var frameTextColorHex: String?
    /// 機能1: フレーム文字フォント。nil=mood 既定フォント。mood 選択時のみ意味を持つ。
    @Published var frameFontStyle: FrameFontStyle?
    /// 投稿種別。.single=通常 / .collage=配置写真 / .panorama=広角合成。
    /// 入口（PostView のモード選択）で確定し、savePost の畳み込み・保存メタ分岐を駆動する。
    @Published var postKind: PostKind = .single
    /// 写真の出どころ（ライブラリ / 空カメラ）。計装のみに使い、Firestore には保存しない。
    /// 合成投稿・下書きからの再開は常に `.library` になる（既知の制約）。
    var photoSource: PhotoSource = .library
    /// 配置写真のレイアウト（postKind==.collage のとき有効）。
    @Published var collageLayout: CollageLayout = .grid2x2
    /// 配置写真の各パネルの一言ラベル（朝/昼/夜/雨 など・任意。index は selectedImages と対応）。
    @Published var panelLabels: [String] = ["", "", "", ""]
    @Published var hashtags: [String] = []
    @Published var location: Location?
    @Published var visibility: Visibility = .public
    @Published var saveOriginalImages: Bool = false // オリジナル画像も保存するかどうか
    @Published var isUploading = false
    @Published var uploadProgress: Double = 0.0
    @Published var errorMessage: String?
    @Published var isPostSaved = false

    // 自動抽出された情報
    @Published var extractedInfo: ExtractedImageInfo?

    // AI空タイプ判定結果 ☁️
    @Published var skyTypeClassificationResult: SkyTypeClassificationResult?
    @Published var isClassifyingSkyType = false
    @Published var userSelectedSkyType: SkyType? // ユーザーが手動選択した場合

    private let imageService: ImageServiceProtocol
    private let skyTypeClassifier: SkyTypeClassifierProtocol
    /// 主要色・色温度を空の部分から取るための空マスク生成（テストではモックを注入する）
    private let skyMaskProvider: SkyMaskProviderProtocol
    private let storageService: StorageServiceProtocol
    private let firestoreService: FirestoreServiceProtocol
    private let userId: String?
    /// 自分の投稿を数える口（`post_completed` の `is_first` を決めるため・Sprint 1 計測）⭐️
    /// 本番は Firestore の count 集計（読み取り 1 回）。新規投稿で、この端末でまだ投稿していないときだけ呼ばれる
    private let countOwnPosts: (String) async throws -> Int

    /// 再編集対象の投稿コンテキスト（非nil＝既存投稿の上書き更新モード）。
    /// savePost はこの有無で createPost / updatePost を切り替える。
    private var editingContext: PostEditingContext?
    /// 上書き更新する既存投稿 ID（再編集モードのときのみ非nil）。
    var editingPostId: String? { editingContext?.postId }
    /// 再編集で引き継ぐ、元の投稿の曲の ID（新規投稿と、曲の無い投稿の再編集では nil）。
    /// 曲の一覧には問い合わせず ID をそのまま持つので、取り下げ済みの曲でも消えない。
    private(set) var preservedMusicTrackId: String?

    /// 選べる曲（並び済み）。空のとき（0 件・取得に失敗）は、投稿画面に「曲」の節を出さない
    @Published private(set) var musicTracks: [MusicTrack] = []
    /// 今付いている曲（画面に出す曲）。
    /// 再編集で、元の曲が一覧に無い（取り下げ済み）ときは nil のまま。ID は `preservedMusicTrackId` に残っている
    @Published private(set) var selectedMusicTrack: MusicTrack?
    /// 利用者が曲を選ぶシートで、曲を選んだ・外したか
    private var didTouchMusic = false
    /// 曲の一覧と音声を用意する部品（シートの試聴でも使う）
    let musicCatalog: any MusicCatalogServiceProtocol

    private var uploadedImageURLs: [String] = []
    private var uploadedThumbnailURLs: [String] = []
    /// `private(set)`（private でない）なのは、再編集で原画像を移したとき、写した先だけが
    /// 後片付け（rollbackUploadedImages）の対象に入ることをテストから確かめるため（@testable import・URL 側の E）
    private(set) var uploadedOriginalImageURLs: [String] = [] // オリジナル画像のパス

    init(
        userId: String? = nil,
        imageService: ImageServiceProtocol = ImageService(),
        storageService: StorageServiceProtocol = StorageService(),
        firestoreService: FirestoreServiceProtocol = FirestoreService(),
        skyTypeClassifier: SkyTypeClassifierProtocol = SkyTypeClassifier(),
        skyMaskProvider: SkyMaskProviderProtocol = HeuristicSkyMaskProvider(),
        musicCatalog: any MusicCatalogServiceProtocol = MusicCatalogService(),
        countOwnPosts: ((String) async throws -> Int)? = nil
    ) {
        self.userId = userId
        // nil なら本番の Firestore で数える（FirestoreServiceProtocol に足すと既存のモックを全部直すことになるため、口を分けた）
        self.countOwnPosts = countOwnPosts ?? { userId in
            try await FirestoreService().countPosts(userId: userId)
        }
        self.imageService = imageService
        self.storageService = storageService
        self.firestoreService = firestoreService
        self.skyTypeClassifier = skyTypeClassifier
        self.skyMaskProvider = skyMaskProvider
        self.musicCatalog = musicCatalog
    }

    // MARK: - Image Management

    /// 選択された画像と、各画像の外部編集情報（PHAsset / 元ファイル EXIF 由来）をまとめて設定する。
    ///
    /// 抽出（`extractImageInfo()`）は撮影日時を `externalEditInfos` から決めるため、
    /// **両方が揃ってから**起動しなければならない。旧 `setExternalEditInfos` は抽出 Task の
    /// 起動後に別途呼ばれており、順序依存で偶然成立していた。入口を 1 つに統合して
    /// 「揃ってから始まる」ことを呼び出しの形で強制する。
    /// - Parameter externalEditInfos: index は `images` と対応。既定 [] は下書き・テスト等の互換用。
    func setSelectedImages(_ images: [UIImage], externalEditInfos: [ExternalEditInfo?] = []) {
        selectedImages = images
        editedImages = []
        // ⭐️ Issue #4: 写真Appバッジ表示用。extractImageInfo() より前に代入する（撮影日時の出所）。
        self.externalEditInfos = externalEditInfos
        extractImageInfo()
        // 解像度・ファイルサイズを非同期でバリデーション（必要に応じてリサイズ・圧縮）
        Task { @MainActor in
            await validateAndNormalizeSelectedImages()
        }
    }

    /// 選択画像の解像度・ファイルサイズを検証し、必要に応じてリサイズ・圧縮する
    private func validateAndNormalizeSelectedImages() async {
        let maxDimension: CGFloat = 2048
        let maxBytes = 5 * 1024 * 1024
        for index in selectedImages.indices {
            let image = selectedImages[index]
            do {
                var normalized = image
                if image.size.width > maxDimension || image.size.height > maxDimension {
                    normalized = try await imageService.resizeImage(
                        normalized,
                        maxSize: CGSize(width: maxDimension, height: maxDimension)
                    )
                }
                if let data = normalized.jpegData(compressionQuality: 1.0),
                   data.count > maxBytes
                {
                    let compressed = try await imageService.compressImage(normalized, quality: 0.85)
                    if let compressedImage = UIImage(data: compressed) {
                        normalized = compressedImage
                    }
                }
                selectedImages[index] = normalized
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// 編集済み画像を設定
    /// - Parameter editRecipes: 画像ごとの独立した編集レシピ（EditView「次へ」経由）。
    ///   既定値 [] は下書き読込等の旧呼び出し互換のため（未指定なら recipesToRecordInCorpus() が
    ///   editRecipe へフォールバックする）。
    func setEditedImages(
        _ images: [UIImage],
        editSettings: EditSettings,
        editRecipe: EditRecipe? = nil,
        editRecipes: [EditRecipe] = []
    ) {
        editedImages = images
        self.editSettings = editSettings
        self.editRecipe = editRecipe
        self.editRecipes = editRecipes
    }

    // MARK: - Post Info Management

    /// 再編集モードの seed を流し込む（既存投稿の値を投稿情報画面へ復元）。
    /// 以降 savePost は createPost ではなく updatePost（postId 上書き・カウント/作成日時保持）を行う。
    func seedForEditing(_ context: PostEditingContext) {
        editingContext = context
        caption = context.caption ?? ""
        frameCaption = context.frameCaption ?? ""
        frameTextColorHex = context.frameTextColorHex
        frameFontStyle = context.frameFontStyle
        selectedMood = context.mood
        selectedFrameStyle = context.frameStyle
        visibility = context.visibility
        hashtags = context.hashtags
        location = context.location
        preservedMusicTrackId = context.musicTrackId
    }

    /// キャプションを設定
    func setCaption(_ caption: String) {
        self.caption = caption
        extractHashtags(from: caption)
    }

    /// ハッシュタグを抽出
    /// ⚠️ TextEditor の束縛 setter から毎キーストローク呼ぶと、@Published hashtags の更新が
    ///   入力中の再描画レースを起こし「打った文字が表示されない」不具合になる（実機で再現）。
    ///   そのため呼び出しは `$viewModel.caption` 直接束縛＋`.onChange` から行うこと。
    func extractHashtags(from text: String) {
        let hashtagPattern = #"#(\w+)"#
        let regex = try? NSRegularExpression(pattern: hashtagPattern, options: [])
        let nsString = text as NSString
        let results = regex?.matches(in: text, options: [], range: NSRange(location: 0, length: nsString.length))

        hashtags = results?.compactMap { result in
            if result.numberOfRanges > 1 {
                let range = result.range(at: 1)
                return nsString.substring(with: range)
            }
            return nil
        } ?? []
    }

    /// 位置情報を設定
    func setLocation(_ location: Location) {
        self.location = location
    }

    /// 公開設定を設定
    func setVisibility(_ visibility: Visibility) {
        self.visibility = visibility
    }

    // MARK: - Music

    /// 選べる曲をサーバーから取り直す（投稿画面を開いたときと、曲を選ぶシートを開くたびに呼ぶ）
    ///
    /// 失敗しても投稿の流れは止めない。前に取れた一覧があれば、それを使い続ける。
    func loadMusicTracks() async {
        do {
            musicTracks = try await musicCatalog.selectableTracks(matching: selectedMood)
        } catch {
            ErrorHandler.logError(error, context: "PostViewModel.loadMusicTracks", userId: userId)
            return
        }
        // 再編集で曲に触っていない間は、元の曲を「今付いている曲」として画面に出す。
        // ⚠️ 出すだけ。ここで didTouchMusic を立てると、取り下げ済みの曲の ID が保存で消える
        if !didTouchMusic {
            selectedMusicTrack = musicTracks.first { $0.id == preservedMusicTrackId }
        }
    }

    /// 曲を選ぶシートで選んだ曲を、投稿に付ける
    /// - Parameter track: 付ける曲。nil は「曲なし」（再編集では、元の曲を外す）
    func selectMusicTrack(_ track: MusicTrack?) {
        selectedMusicTrack = track
        didTouchMusic = true
    }

    /// 投稿に書く曲の ID
    /// - 利用者が曲を選んだ → その曲
    /// - 利用者が「曲なし」を選んだ → nil
    /// - 再編集で、曲に触っていない → 元の投稿の ID をそのまま（取り下げ済みの曲でも消さない）
    private var resolvedMusicTrackId: String? {
        didTouchMusic ? selectedMusicTrack?.id : preservedMusicTrackId
    }

    /// 計装 `music_picker_opened` の項目
    var musicPickerOpenedParameters: [String: Any] {
        [
            "available_count": musicTracks.count,
            "post_mood": selectedMood?.rawValue ?? "none",
            "is_reedit": editingPostId != nil,
        ]
    }

    /// 計装 `post_completed` に足す、曲の項目。
    /// 曲名と気分は、一覧から引けたときだけ付ける（再編集で残した、取り下げ済みの曲は ID だけになる）
    var musicParametersForPostCompleted: [String: Any] {
        guard let trackId = resolvedMusicTrackId else { return ["has_music": false] }
        var parameters: [String: Any] = ["has_music": true, "music_track_id": trackId]
        if let track = selectedMusicTrack {
            parameters["music_track_title"] = track.title
            parameters["music_track_mood"] = track.mood?.rawValue ?? "none"
        }
        return parameters
    }

    // MARK: - Image Info Extraction

    /// 画像情報の自動抽出の段階（エラー計装用）☁️
    ///
    /// 3 つの抽出処理を 1 つの do/catch で囲んでいるため、`error_occurred` の
    /// `error_context` が `PostViewModel.extractImageInfo` の 1 種類しか出ず、
    /// 「どの段階で落ちたか」を運用で切り分けられなかった。
    /// 特にエラー文言「画像処理に失敗しました」は `ImageServiceError.processingFailed` と
    /// `SkyTypeClassifierError.processingFailed` という **別々の 2 型・計 4 箇所**から出るため、
    /// `error_description` だけでは出所を特定できない。
    ///
    /// `rawValue` はそのまま `error_context` の接尾辞になる（例: `PostViewModel.extractImageInfo.colors`）。
    /// 既存の `型名.メソッド名` 規約を接頭辞として保つことで、分析側では前方一致で
    /// 「抽出全体の失敗数」も、完全一致で「段階ごとの失敗数」も取れる。
    /// 撮影日時（旧 `.exif` 段階）はピッカー時点で元ファイルから読み終えており、ここでは
    /// 画像に触らず同期で決まるため、失敗しうる段階ではなくなった（列挙から除去）。
    private enum ImageInfoExtractionStage: String {
        /// 主要色の抽出（`ImageService.extractColors`）
        case colors
        /// 色温度の計算（`ImageService.calculateColorTemperature`）
        case colorTemperature = "color_temperature"
        /// AI 空タイプ判定（`SkyTypeClassifier.classify`）
        case skyType = "sky_type"
        /// 解析用画像の作成と空マスク生成（`SkyMaskProviderProtocol.makeSkyMask`）。
        /// 失敗しても抽出は止めず、画像全体からの計算で続行する（内側で catch して記録するだけ）。
        case skyMask = "sky_mask"
    }

    /// 主要色・色温度を空の部分から取る最低カバレッジ（`EditViewModel.skyCorrectionMinCoverage` と同値）
    private static let skyColorMinCoverage: Double = 0.05
    /// 主要色・色温度を空の部分から取る最低信頼度（`EditViewModel.skyCorrectionMinConfidence` と同値）
    private static let skyColorMinConfidence: Double = 0.3
    /// 解析用画像の長辺（px）。従来の `extractColors` / `calculateColorTemperature` の縮小サイズと同じ。
    private static let analysisImageLongSide: CGFloat = 512

    /// マスク生成と色のサンプリングに共用する解析用 CIImage を作る。
    ///
    /// - 長辺 512 以下に縮小する（`ImageService.resizeImage`。向きは焼き込まれない）
    /// - 向きを `.oriented` で焼き込む（空マスク provider は `.up` 前提。縦撮り `.right` で縦横を取り違えない）
    /// - `.oriented` は `.right` 系で origin が非ゼロの extent を返しうるので (0,0) に揃える
    ///
    /// マスクとサンプリングで同じインスタンスを使うことで、両者の座標がずれないことを構造で保証する。
    private func makeAnalysisCIImage(from image: UIImage) async throws -> CIImage {
        let side = Self.analysisImageLongSide
        let resized = try await imageService.resizeImage(image, maxSize: CGSize(width: side, height: side))
        guard let cgImage = resized.cgImage else {
            throw ImageServiceError.invalidImage
        }
        let oriented = CIImage(cgImage: cgImage).oriented(CGImagePropertyOrientation(resized.imageOrientation))
        let extent = oriented.extent
        guard extent.origin != .zero else { return oriented }
        return oriented.transformed(by: CGAffineTransform(translationX: -extent.origin.x, y: -extent.origin.y))
    }

    /// 画像情報の自動抽出 Task。テストが完了を待てるように保持する
    /// （`await vm.imageInfoExtractionTask?.value`）。本体側は参照しない。
    private(set) var imageInfoExtractionTask: Task<Void, Never>?

    /// 画像情報を抽出
    private func extractImageInfo() {
        guard let firstImage = selectedImages.first else { return }

        // 撮影日時は元ファイルの EXIF（無ければ写真ライブラリの作成日時）から、ピッカー時点で
        // 読んで `externalEditInfos` に載せてある。UIImage からは EXIF を読めない（再エンコードで
        // 消える＝旧実装が全投稿で撮影日時を落としていた原因）ため、ここでは画像に触らず同期で決める。
        // 先頭 1 枚を代表とする意味論は従来どおり。
        //
        // 合成投稿（collage / panorama）は素材複数枚を1枚に畳むため、特定の1枚の撮影日時・時間帯を
        // 代表させる意味を持たない（`createPost` の `postKind.isComposite ? nil : ...` と同じ規則）。
        // 抽出のこの時点で落としておくことで、投稿情報画面の「撮影時刻」表示・学習コーパスに渡す
        // `capturedAt`・`post_completed` の `captured_at_source` が、実際に保存される値（nil）と
        // 食い違わない。
        // ⚠️ `postKind` は `setSelectedImages(_:externalEditInfos:)` より前に設定されている前提
        //    （`PostInfoView.init` がその順序で呼ぶ）。
        let resolved = postKind.isComposite ? nil : (externalEditInfos.first ?? nil)?.resolvedCapturedAt
        let capturedAt = resolved?.date
        let capturedAtSource = resolved?.source ?? .none
        // 時間帯の判定。`TimeOfDay.from` は投稿端末のタイムゾーンで「時」を取る（アプリ全体の規約）。
        // EXIF の `OffsetTimeOriginal` を使えば撮影の瞬間そのものは正しく求まるが、海外で撮影して
        // 帰国後に投稿すると、判定に使う「時」は端末（投稿地）のタイムゾーンになり撮影地の時計とは
        // ずれる。既知の制約として残す（撮影地のタイムゾーンを運ぶかどうかは別途判断）。
        let timeOfDay = capturedAt.map { TimeOfDay.from(date: $0) }

        imageInfoExtractionTask = Task { [weak self] in
            guard let self else { return }
            // 失敗した段階を `error_context` に載せるため、各処理の直前で更新する。
            // ⚠️ 色・色温度の2段階は「最初の失敗で以降を中断」のまま。これらは
            //    `ExtractedImageInfo` の非Optionalな土台であり、段階ごとに catch して
            //    部分成功を許すと `extractedInfo` の中身の意味が変わってしまうため。
            //    例外は最後の空タイプ判定のみで、そこだけは内側で catch して先へ進む
            //    （理由は該当箇所のコメント参照）。したがって外側の catch に届く `stage` は
            //    .colors / .colorTemperature のいずれかになる。
            var stage: ImageInfoExtractionStage = .colors
            do {
                // 空マスク（ベストエフォート）。解析用画像を 1 つ作り、マスク生成と色のサンプリングの
                // 両方に同じものを使う。失敗しても抽出は止めず、画像全体からの計算で続行する。
                var analysisImage: CIImage?
                var skyMask: SkyMask?
                do {
                    let image = try await makeAnalysisCIImage(from: firstImage)
                    analysisImage = image
                    skyMask = try await skyMaskProvider.makeSkyMask(for: image, quality: .preview)
                } catch {
                    ErrorHandler.logError(error, context: "PostViewModel.extractImageInfo.\(ImageInfoExtractionStage.skyMask.rawValue)")
                }
                // 空がある程度写っていて、判定に確信があるときだけ空の部分から色を取る。
                // それ以外は nil を渡し、画像全体から計算する（従来と同じ値）。
                let colorMask: CIImage? = skyMask.flatMap { mask in
                    mask.skyCoverage >= Self.skyColorMinCoverage && mask.confidence >= Self.skyColorMinConfidence
                        ? mask.mask
                        : nil
                }

                let colors: [String]
                let colorTemperature: Int
                if let analysisImage {
                    // 色の抽出
                    colors = try await imageService.extractColors(from: analysisImage, maxCount: 5, skyMask: colorMask)

                    // 色温度の計算
                    stage = .colorTemperature
                    colorTemperature = try await imageService.calculateColorTemperature(from: analysisImage, skyMask: colorMask)
                } else {
                    // 解析用画像を作れなかった（CGImage を持たない UIImage 等）ときは従来の経路で計算する
                    colors = try await imageService.extractColors(firstImage, maxCount: 5)

                    stage = .colorTemperature
                    colorTemperature = try await imageService.calculateColorTemperature(firstImage)
                }

                // AI空タイプ判定（新しい分類器を使用）☁️
                // ⚠️ ここだけはベストエフォートにして、失敗を do ブロックの外へ伝播させない。
                //    空タイプは Optional（ユーザーが投稿画面で手動選択できる）なのに対し、
                //    EXIF・色・色温度はこの時点で既に取得できている。判定の失敗で抜けると
                //    下の extractedInfo の代入ごと失われ、取得済みの情報まで道連れになる。
                //    実際にそれが起きていた（判定が構造的に必ず失敗しており、全投稿で
                //    撮影日時・時間帯・空の色・色温度が欠落）。原因は修正済みだが、
                //    「判定1つの失敗が無関係な4項目を巻き添えにする」構造自体を残さない。
                stage = .skyType
                isClassifyingSkyType = true
                var classifiedSkyType: SkyType?
                do {
                    let classificationResult = try await skyTypeClassifier.classify(firstImage, timeOfDay: timeOfDay)
                    skyTypeClassificationResult = classificationResult
                    classifiedSkyType = classificationResult.skyType
                } catch {
                    // 握りつぶさず、従来と同じ段階付き context で記録する（黙って効かない状態を作らない）。
                    ErrorHandler.logError(error, context: "PostViewModel.extractImageInfo.\(ImageInfoExtractionStage.skyType.rawValue)")
                }
                isClassifyingSkyType = false

                extractedInfo = ExtractedImageInfo(
                    capturedAt: capturedAt,
                    timeOfDay: timeOfDay,
                    skyColors: colors,
                    colorTemperature: colorTemperature,
                    skyType: classifiedSkyType,
                    capturedAtSource: capturedAtSource,
                    skyCoverage: skyMask?.skyCoverage,
                    colorsFromSky: colorMask != nil
                )
            } catch {
                isClassifyingSkyType = false
                // エラーをログに記録（自動抽出はオプションだが、ログ基盤には記録する）
                // 失敗した段階まで含めて記録し、どの処理が落ちたかを分析側で特定できるようにする
                ErrorHandler.logError(error, context: "PostViewModel.extractImageInfo.\(stage.rawValue)")
            }
        }
    }

    /// `post_completed` の `from_first_post_card` に載せる値を決める ⭐️
    ///
    /// - 新規投稿: 「最初の1枚」カードのボタンから始めていれば true。印は 1 回読んだら下ろす
    /// - 再編集: 常に false。印は下ろさない（カードから始めた新規投稿の途中で、別の投稿を再編集することがあるため）
    /// - カードを押した利用者と投稿した利用者が違う（同じ起動中にアカウントを切り替えた）: false
    /// - Parameters:
    ///   - isReedit: 再編集（上書き更新）か
    ///   - userId: 投稿した利用者の uid
    ///   - attribution: カードのボタンから始めたかを覚えている係
    /// - Returns: 計装に載せる値
    static func firstPostCardCompletionFlag(
        isReedit: Bool,
        userId: String,
        attribution: FirstPostCardAttribution
    ) -> Bool {
        guard !isReedit else { return false }
        return attribution.consume(userId: userId)
    }

    /// `post_completed` の `captured_at_source` に載せる値を、保存値（`Post.capturedAt`）を起点に決める。
    ///
    /// `has_captured_at`（`post.capturedAt != nil`）は保存された値そのものを見るのに対し、
    /// 従来の `captured_at_source` は抽出結果（`extractedInfo?.capturedAtSource`）を見ていたため、
    /// 次の2パターンで指標が食い違っていた。
    /// - 配置写真（collage/panorama）: 保存値は必ず nil だが、抽出結果は EXIF/asset を持ちうる
    ///   （抽出は合成前の素材に対して行われるため）→ `false` / `exif` のような矛盾が出る。
    /// - 再編集（`editingContext != nil`）: 保存値は元投稿の撮影日時を引き継ぐが、抽出はやり直さない
    ///   ため `extractedInfo` は nil → `true` / `none` のような矛盾が出る。
    ///
    /// この関数は保存値を起点にすることで、`has_captured_at == true` ⇔ `source != .none` が
    /// 常に成り立つようにする。
    /// - Parameters:
    ///   - savedCapturedAt: 実際に保存される `Post.capturedAt`（合成投稿は nil・再編集は元投稿の値）。
    ///   - isReedit: `editingContext != nil`（再編集かどうか）。
    ///   - extractedSource: 今回の抽出結果の出所（新規投稿のときのみ意味を持つ）。
    /// - Returns: 計装用の出所。再編集で「抽出はしていないが保存値はある」場合は `.preserved`。
    static func capturedAtSourceForEvent(
        savedCapturedAt: Date?,
        isReedit: Bool,
        extractedSource: CapturedAtSource?
    ) -> CapturedAtSource {
        guard savedCapturedAt != nil else {
            return .none
        }
        if isReedit {
            return .preserved
        }
        return extractedSource ?? .none
    }

    // MARK: - Sky Type Management ☁️

    /// ユーザーがAI判定結果を採用
    func acceptAISkyType() {
        guard let result = skyTypeClassificationResult else { return }
        userSelectedSkyType = nil // AI判定を使用
        updateExtractedInfoSkyType(result.skyType)
    }

    /// ユーザーが手動で空タイプを選択
    func selectSkyType(_ skyType: SkyType) {
        userSelectedSkyType = skyType
        updateExtractedInfoSkyType(skyType)
    }

    /// extractedInfoのskyTypeを更新
    private func updateExtractedInfoSkyType(_ skyType: SkyType) {
        guard let info = extractedInfo else { return }
        extractedInfo = ExtractedImageInfo(
            capturedAt: info.capturedAt,
            timeOfDay: info.timeOfDay,
            skyColors: info.skyColors,
            colorTemperature: info.colorTemperature,
            skyType: skyType,
            capturedAtSource: info.capturedAtSource, // 再構築で出所を落とさない（計装用）
            skyCoverage: info.skyCoverage, // 同上（計装用）
            colorsFromSky: info.colorsFromSky // 同上（計装用）
        )
    }

    /// 現在有効な空タイプを取得
    var effectiveSkyType: SkyType? {
        if let userSelected = userSelectedSkyType {
            return userSelected
        }
        return skyTypeClassificationResult?.skyType ?? extractedInfo?.skyType
    }

    // MARK: - Post Save

    /// 投稿種別が「配置写真(collage)」かどうかの述語。
    /// ⚠️ 本 PR で新規追加した corpusSkyType 算出行のみで使用する。ファイル内に既にある
    /// `postKind == .collage` の直書き箇所（folded 判定・imagesToUpload 分岐・isCollage 変数等）は
    /// スコープ外のため置換しない。既存箇所の置換は別タスクで行う。
    private var isCollagePost: Bool { postKind == .collage }

    /// この投稿の画像ごとの編集レシピ（中立・重複も含む生の一覧）。
    /// 複数画像投稿では画像ごとの editRecipes（EditView「次へ」経由）を優先し、
    /// 未設定（下書き経路など）の場合は単数の editRecipe にフォールバックする。
    /// コーパス記録（`recipesToRecordInCorpus`）と `post_completed` の計装で同じ出所を使うための単一ソース。
    private var postedRecipes: [EditRecipe] {
        editRecipes.isEmpty ? (editRecipe.map { [$0] } ?? []) : editRecipes
    }

    /// パーソナルAI編集の学習コーパスに記録する対象レシピ一覧を返す（中立レシピ・重複レシピは除外）。
    /// 複数画像投稿では画像ごとの editRecipes（EditView「次へ」経由）を優先し、
    /// 未設定（下書き経路など）の場合は従来どおり単数の editRecipe にフォールバックする。
    ///
    /// 重複除去（B案）:
    /// 「あなたの定番」の代表値計算は savedAt 降順ランクに 0.8^k の減衰重みを付けるため
    /// （`PersonalRecipeProfile.recencyDecay`）、同一レシピをN枚に適用した投稿がN件記録されると
    /// 上位ランクを独占し（10枚で理論重みの最大89%）、過去の学習を1回の投稿で上書きしてしまう。
    /// ほぼ同一のN件は情報量が1件分しかないので、`PersonalDefaultCandidateProvider.isSimilar` で
    /// 既に採用したレシピと"ほぼ同じ"と判定されたものは記録しない＝1件に畳む。
    /// 画像ごとに本当に異なる編集は isSimilar が偽になり全件記録される。
    /// collage（配置写真）も同じ扱い（畳み込み後は1枚の見た目なのにNパネル分が全体定番だけを
    /// 膨張させる問題＝G2 も同時解消）。
    func recipesToRecordInCorpus() -> [EditRecipe] {
        let source = postedRecipes
        let nonNeutral = source.filter { !$0.isNeutral }

        var deduped: [EditRecipe] = []
        for recipe in nonNeutral {
            let isDuplicate = deduped.contains { PersonalDefaultCandidateProvider.isSimilar($0, recipe) }
            if !isDuplicate {
                deduped.append(recipe)
            }
        }
        return deduped
    }

    /// 投稿を保存
    func savePost() async throws {
        guard let userId else {
            throw PostViewModelError.userNotAuthenticated
        }

        guard !editedImages.isEmpty else {
            throw PostViewModelError.noImages
        }

        isUploading = true
        uploadProgress = 0.0
        errorMessage = nil
        uploadedImageURLs = []
        uploadedThumbnailURLs = []
        uploadedOriginalImageURLs = []

        defer {
            isUploading = false
        }

        do {
            // 1a. 配置写真(collage)は複数枚を1枚に畳む（v1。広角合成は手前のフローで畳み込み済み）。
            //     畳み込みは非破壊（editedImages は書き換えない）＝リトライ・再投稿での二重合成を防ぐ。
            let folded = foldImagesIfNeeded(editedImages)
            // collage は「1枚に並べて必ず成功」が約束。万一 compose に失敗（folded が1枚にならない）したら、
            // 4枚バラ撒き＋collageメタ不整合の投稿を作らず、明示エラーで中断する（中途半端な保存を防ぐ）。
            if postKind == .collage, folded.count != 1 {
                throw PostViewModelError.collageCompositionFailed
            }

            // 1b. mood フレーム＋一言を焼き込む（mood 選択時のみ）。
            //     配置写真モードとは排他（二重額縁を避けるため collage では mood を焼かない）。
            let imagesToUpload = (postKind == .collage) ? folded : composeMoodFrameIfNeeded(folded)

            // 2. 編集済み画像をアップロード（リトライ可能）
            let imageURLs = try await RetryableOperation.executeIfRetryable(
                operationName: "PostViewModel.uploadImages"
            ) { [self] in
                try await uploadImages(imagesToUpload)
            }

            // 2. オリジナル画像をアップロード（ユーザーが選択した場合のみ）。
            //    合成投稿(collage/panorama)は素材N枚を原画像として残さない（images=合成1枚との非対称・
            //    再編集導線が postKind を運べず "panorama"/"collage" が消える破綻を防ぐ）。
            var originalImageURLs: [UploadedOriginalImage]? = nil
            if saveOriginalImages, !selectedImages.isEmpty, !postKind.isComposite {
                originalImageURLs = try await RetryableOperation.executeIfRetryable(
                    operationName: "PostViewModel.uploadOriginalImages"
                ) { [self] in
                    try await uploadOriginalImages()
                }
            }

            // 2. 再編集で原画像があれば、新しい公開範囲のフォルダへ移す（URL 側の E）。
            //    写した先は後片付けの対象に入る。移す前の原画像は、投稿の更新が成り立った後に消す
            let relocatedOriginals = try await relocateOriginalImagesForEditing()

            // 3. Firestoreに投稿データを保存
            let post = try await createPost(
                imageURLs: imageURLs,
                originalImageURLs: originalImageURLs,
                editingOriginalImages: relocatedOriginals?.images
            )

            // 3. 投稿を保存 or 更新（リトライ可能）。再編集モードは既存 doc を上書き更新する。
            if let editing = editingContext {
                _ = try await RetryableOperation.executeIfRetryable(
                    operationName: "PostViewModel.updatePost"
                ) { [self] in
                    try await firestoreService.updatePost(post)
                }
                // 更新成功後、旧 Storage の孤児ファイルをベストエフォート削除（失敗はログに残す＝投稿更新は成立済み）。
                // 再アップロードで画像 URL は変わるため Kingfisher の URL キャッシュは自然に更新される。
                // 原画像を別のフォルダへ移したときは、移す前の原画像もここで消す（URL 側の E）
                await deleteReplacedFiles(editing.oldStoragePaths + (relocatedOriginals?.oldPathsToDelete ?? []))
            } else {
                _ = try await RetryableOperation.executeIfRetryable(
                    operationName: "PostViewModel.createPost"
                ) { [self] in
                    try await firestoreService.createPost(post)
                }
            }

            // ウィジェット用ローカルキャッシュへ best-effort で書き出す（失敗しても投稿成功は妨げない）。
            // 焼き込み済みの実画像（imagesToUpload の代表1枚）を使い、自分の投稿だけをローカル化する。
            if let widgetImage = imagesToUpload.first {
                WidgetCacheManager.shared.cacheOnPost(image: widgetImage, post: post)
            }

            // パーソナルAI編集の学習コーパスへ記録（端末内・投稿成功時のみ・ベストエフォート）。
            // 記録に失敗しても投稿成功は妨げない。skyType は AI判定 or ユーザー選択を使う。
            // ⚠️ 未編集（中立）レシピは学習データを薄めるため記録しない（recipesToRecordInCorpus 内でゲート）。
            // 再編集（上書き更新）ではコーパスへ重複記録しない（新規投稿のみ学習に使う）。
            // 複数枚投稿では画像ごとの editRecipes を記録する（旧実装は最後の1枚しか記録されず、
            // 学習コーパスが投稿枚数分の情報を取りこぼしていた不具合の修正）。ただし見た目上ほぼ同じ
            // レシピは isSimilar で1件に畳んでから記録する（recipesToRecordInCorpus 内の重複除去）。
            if editingContext == nil {
                // collage（配置写真）は素材N枚を1枚に畳んで保存する特別扱いのため、createPost の
                // skyType 決定式（isCollage ? nil : effectiveSkyType）と揃える。揃えないと
                // 「複数素材の空タイプを1値で表せない」collage 由来のレコードが特定の空タイプ配下の
                // 候補として学習データを汚染してしまう。
                let corpusSkyType: SkyType? = isCollagePost ? nil : effectiveSkyType
                let recipesToRecord = recipesToRecordInCorpus()
                if !recipesToRecord.isEmpty {
                    // append(_:userId:) をN回呼ぶとN回の全読み書きが走るため、
                    // append(contentsOf:userId:) で読み込み1回・書き込み1回にまとめる（G7）。
                    let entries = recipesToRecord.map {
                        RecipeCorpusEntry(recipe: $0, skyType: corpusSkyType, capturedAt: extractedInfo?.capturedAt)
                    }
                    RecipeCorpusStore().append(contentsOf: entries, userId: userId)
                }
            }

            // 投稿完了の母数イベント（種別を問わず「投稿が1件成立した」ら必ず1回だけ出す）。
            // post_mode_selected は「モードを切り替えた」操作の計測であり、既定の .single からは
            // 発火しない（selectMode の guard で弾かれる）ため母数には使えない。母数はここが正。
            // ⚠️ savePost は再編集（updatePost）でもここに到達する。新規投稿の母数を膨らませないよう、
            //    is_reedit で必ず区別する（PostHog 側でどちらにも絞れるよう、除外ではなく属性で持つ）。
            // PII は入れない（原則4）: 位置は Bool のみ・キャプション本文やハッシュタグは送らない。
            var postCompletedParameters: [String: Any] = [
                "post_kind": postKind.rawValue,
                "is_reedit": editingContext != nil,
                // 実際に投稿された画像の枚数。合成系は畳み込み後なので常に 1 になる
                // （collage=直上の foldImagesIfNeeded / panorama=合成時に PostView が
                //   selectedImages を合成済み1枚へ差し替え済み）。素材の枚数ではない。
                "image_count": imagesToUpload.count,
                "visibility": visibility.rawValue,
                "has_mood": selectedMood != nil,
                "mood": selectedMood?.rawValue ?? "none",
                "has_caption": !caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                "has_location": location != nil,
                "saved_original_images": saveOriginalImages,
                // 撮影日時が付いたか・その出所（exif / asset / preserved / none）。旧実装は EXIF が
                // 構造的に読めず全投稿で欠落していたため、再発を運用（PostHog）で検知できるようにする。
                // 出所は保存値（has_captured_at と同じ post.capturedAt）を起点に決める
                // （capturedAtSourceForEvent 参照。抽出結果をそのまま見ると合成投稿・再編集で食い違う）。
                "has_captured_at": post.capturedAt != nil,
                "captured_at_source": Self.capturedAtSourceForEvent(
                    savedCapturedAt: post.capturedAt,
                    isReedit: editingContext != nil,
                    extractedSource: extractedInfo?.capturedAtSource
                ).rawValue,
                // 主要色・色温度を空の部分から取れたか。⚠️ これは「抽出」の結果であり保存値ではない
                // （配置写真は色を保存しない・再編集は元投稿の色を保持する）。保存値との突き合わせは
                // post_kind / is_reedit で分析側が絞る。撮影日時（isComposite）と色（isCollage）の
                // 分岐の非対称は意図的なもので、ここでは揃えない。
                "colors_from_sky": extractedInfo?.colorsFromSky ?? false,
                // 判定ゲート: アプリ内カメラ経由の投稿比率を見るための属性。
                "photo_source": photoSource.rawValue,
                // 編集の適用範囲「空だけ」を使った投稿か（いずれかの画像で使っていれば true）。
                // `edit_scope_changed` はトグル操作の回数で、「全体」に戻した場合も数えるため、
                // 投稿で実際に使われた比率はこの属性でしか測れない。空マスク改善（案A）の出荷判断にも使う。
                "edit_scope_sky_only": postedRecipes.contains { $0.isSkyOnlyScope },
            ]
            // 空の被覆率はマスクを生成できたときだけ載せる（小数 2 桁。取れないときはキー自体を出さない）
            if let skyCoverage = extractedInfo?.skyCoverage {
                postCompletedParameters["sky_coverage"] = (skyCoverage * 100).rounded() / 100
            }
            postCompletedParameters.merge(musicParametersForPostCompleted) { _, new in new }
            // 「最初の1枚」カードのボタンから始めた投稿か ⭐️
            // 新規投稿のときだけ印を取り出して下ろす（再編集では読まない＝印を残したまま false を送る）。
            // 値の作り方は firstPostCardCompletionFlag に分け、単体テストで確かめる
            postCompletedParameters["from_first_post_card"] = Self.firstPostCardCompletionFlag(
                isReedit: editingContext != nil,
                userId: userId,
                attribution: .shared
            )
            // Sprint 1 計測: 初めての投稿か（is_first）と、アプリを開いた日数（open_day_count）を足す ⭐️
            // markPosted より前に読む（読む前に立てると、初めての投稿でも「投稿済み」に見えてしまう）
            let isReedit = editingContext != nil
            let isFirstPost = await FirstPostDecision.isFirstPost(
                isReedit: isReedit,
                hasPostedOnThisDevice: FirstPostCardStore.shared.record(for: userId).hasPosted,
                countOwnPosts: { try await self.countOwnPosts(userId) }
            )
            // recordOpen は同じ日なら数えない。起動時に数え損ねていても、今日の分がここで入る
            let openDayCount = AppOpenDayCounter.shared.recordOpen()
            postCompletedParameters.merge(
                GrowthAnalytics.postCompletedParameters(isFirst: isFirstPost, openDayCount: openDayCount)
            ) { _, new in new }
            LoggingService.shared.logEvent(GrowthEventName.postCompleted, parameters: postCompletedParameters)
            if isFirstPost {
                GrowthAnalytics.logFirstPostCompleted()
            }

            // 1 枚投稿したら「最初の1枚」カードを二度と出さない ⭐️
            // サーバーの postsCount の数え直しを待たずに、この端末ではすぐ消す（ホームに戻った瞬間にまた出ないように）
            if editingContext == nil {
                FirstPostCardStore.shared.markPosted(userId: userId)
            }

            // 機能1: mood 付き投稿を計装（LoggingService ファサード経由・PII なし）
            if let mood = selectedMood {
                LoggingService.shared.logEvent("post_with_mood", parameters: [
                    "mood": mood.rawValue,
                    "frame_style": selectedFrameStyle.rawValue,
                    "has_caption": !caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    // フレーム文字のカスタム選択（PII なし・bool/列挙のみ）
                    "has_custom_text_color": frameTextColorHex != nil,
                    "font_style": frameFontStyle?.rawValue ?? "default",
                ])
            }

            // v1: 配置写真投稿を計装（PII なし・列挙/boolのみ）
            if postKind == .collage {
                LoggingService.shared.logEvent("collage_created", parameters: [
                    "layout": collageLayout.rawValue,
                    "panel_count": min(4, selectedImages.count),
                    "has_labels": panelLabels.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty },
                ])
            }

            // 4. 投稿作成を通知（プロフィール画面の自動更新用）☁️
            NotificationCenter.default.post(name: .postCreated, object: nil)

            isPostSaved = true
            uploadProgress = 1.0
        } catch {
            // エラーをログに記録
            ErrorHandler.logError(error, context: "PostViewModel.savePost", userId: userId)

            // エラー時はアップロード済み画像を削除（ロールバック）
            await rollbackUploadedImages()

            // ユーザーフレンドリーなメッセージを設定
            errorMessage = error.userFriendlyMessage
            throw error
        }
    }

    /// 画像をアップロード
    ///
    /// 🔧 2026-04-24 修正 (ultrareview bug_002):
    /// アップロード時の Storage パスを返すようにし、Post.images[].storagePath として
    /// Firestore に永続化する。投稿削除時に URL から不正なパスを組み立てる問題を解消。
    /// 公開以外（フォロワー限定・非公開）は URL を取らずに上げ、url を ""・thumbnail を nil で返す（置き場は返す・URL 側の C-3）。
    /// `internal`（private でない）なのは公開範囲ごとの URL の書き方の検証テストから直接呼ぶため（@testable import・URL 側の C-3）。
    func uploadImages(_ imagesToUpload: [UIImage]) async throws -> [UploadedImage] {
        guard let userId else {
            throw PostViewModelError.userNotAuthenticated
        }

        var uploaded: [UploadedImage] = []
        let totalImages = Double(imagesToUpload.count)

        // visibility に基づいてサブパスを決定（storage.rules に合わせる）
        let visibilityPath = switch visibility {
        case .public:
            "public"
        case .followers:
            "followers"
        case .private:
            "private"
        }

        // URL を Firestore に書くのは公開だけ（URL 側の C-3）。置き場のサブパスと同じ時点の visibility で決める
        let writesDownloadURL = visibility == .public

        for (index, image) in imagesToUpload.enumerated() {
            // 画像を圧縮・リサイズ
            let resizedImage = try await imageService.resizeImage(
                image,
                maxSize: CGSize(width: 2048, height: 2048)
            )

            // 注意: StorageService で再圧縮されるため、ここでは圧縮せずに渡す
            // （二重圧縮による画質劣化を防ぐ）

            // 画像をアップロード（storage.rules のパス形式: posts/{userId}/{visibility}/{imageId}）
            let imageId = UUID().uuidString
            let imagePath = "posts/\(userId)/\(visibilityPath)/\(imageId).jpg"
            try await storageService.uploadImageWithoutURL(resizedImage, path: imagePath)
            uploadedImageURLs.append(imagePath)

            // サムネイルをアップロード（storage.rules のパス形式: thumbnails/{userId}/{visibility}/{imageId}）
            let thumbnailBasePath = "\(userId)/\(visibilityPath)/\(imageId)_thumb.jpg"
            let thumbnailFullPath = "thumbnails/\(thumbnailBasePath)"
            try await storageService.uploadThumbnailWithoutURL(resizedImage, path: thumbnailBasePath)
            uploadedThumbnailURLs.append(thumbnailFullPath)

            // 公開のときだけ URL を取って Firestore に書く（URL 側の C-3）。
            // 公開以外は url を ""・サムネイルを nil にし、読む側は storagePath / thumbnailStoragePath を使う（C-1・C-2）
            let imageURL: String
            let thumbnailURL: String?
            if writesDownloadURL {
                imageURL = try await storageService.downloadURL(path: imagePath).absoluteString
                // サムネイルの URL は thumbnails/ 付きの置き場で取る（uploadThumbnailWithoutURL に渡した thumbnailBasePath ではない）
                thumbnailURL = try await storageService.downloadURL(path: thumbnailFullPath).absoluteString
            } else {
                imageURL = ""
                thumbnailURL = nil
            }

            // サイズはリサイズ後の実サイズを記録する（アップロードされる画像と一致させる）
            uploaded.append(UploadedImage(
                url: imageURL,
                thumbnail: thumbnailURL,
                width: Int(resizedImage.size.width),
                height: Int(resizedImage.size.height),
                storagePath: imagePath,
                thumbnailStoragePath: thumbnailFullPath
            ))

            // 進捗を更新（オリジナル画像保存時は70%まで、保存しない場合は90%まで）
            let progressMax = saveOriginalImages ? 0.7 : 0.9
            uploadProgress = Double(index + 1) / totalImages * progressMax
        }

        return uploaded
    }

    /// オリジナル画像をアップロード
    /// 公開以外（フォロワー限定・非公開）は URL を取らずに上げ、url を "" で返す（置き場は返す・URL 側の C-3）。
    /// `internal`（private でない）なのは公開範囲ごとの URL の書き方の検証テストから直接呼ぶため（@testable import・URL 側の C-3）。
    func uploadOriginalImages() async throws -> [UploadedOriginalImage] {
        guard let userId else {
            throw PostViewModelError.userNotAuthenticated
        }

        // 配列のスナップショットを取得（async待機中の変更を防ぐ）
        let imagesToUpload = selectedImages

        var uploaded: [UploadedOriginalImage] = []
        let totalImages = Double(imagesToUpload.count)

        // visibility に基づいてサブパスを決定
        let visibilityPath = switch visibility {
        case .public:
            "public"
        case .followers:
            "followers"
        case .private:
            "private"
        }

        // URL を Firestore に書くのは公開だけ（URL 側の C-3）。置き場のサブパスと同じ時点の visibility で決める
        let writesDownloadURL = visibility == .public

        for (index, image) in imagesToUpload.enumerated() {
            // オリジナル画像を圧縮・リサイズ
            let resizedImage = try await imageService.resizeImage(
                image,
                maxSize: CGSize(width: 2048, height: 2048)
            )

            // オリジナル画像をアップロード（storage.rules のパス形式: originals/{userId}/{visibility}/{imageId}）
            let imageId = UUID().uuidString
            let imagePath = "originals/\(userId)/\(visibilityPath)/\(imageId).jpg"
            try await storageService.uploadImageWithoutURL(resizedImage, path: imagePath)
            uploadedOriginalImageURLs.append(imagePath)

            // 公開のときだけ URL を取って Firestore に書く（URL 側の C-3）。公開以外は url を ""（読む側は storagePath を使う）
            let imageURL = if writesDownloadURL {
                try await storageService.downloadURL(path: imagePath).absoluteString
            } else {
                ""
            }

            // サイズはリサイズ後の実サイズを記録する（アップロードされる画像と一致させる）
            uploaded.append(UploadedOriginalImage(
                url: imageURL,
                width: Int(resizedImage.size.width),
                height: Int(resizedImage.size.height),
                storagePath: imagePath
            ))

            // 進捗を更新（70% 〜 90%）
            uploadProgress = 0.7 + (Double(index + 1) / totalImages * 0.2)
        }

        return uploaded
    }

    /// 再編集で、原画像を新しい公開範囲のフォルダへ移す（URL 側の E）。
    /// - 今のフォルダは置き場（`originals/{uid}/{公開範囲}/{ファイル名}`）の 3 つ目で判定する。元の公開範囲では判定しない
    ///   （E より前に公開範囲を変えた投稿は、置き場と公開範囲がずれたまま残っているため）
    /// - 違えば同じファイル名で新しいフォルダへ中身のまま写し（やり直しても孤児が増えない）、写した先を後片付けの対象に入れる。
    ///   移す前の置き場は `oldPathsToDelete` で返し、投稿の更新が成り立った後に消す（先に消すと、更新の失敗で原画像を失う）
    /// - 公開になるときだけ URL を取り、それ以外は url を ""。同じフォルダのままなら写さず、URL だけ公開範囲に合わせる
    /// - 置き場が分からない・形が違う・持ち主が違う原画像は触らない
    /// - Returns: nil＝再編集でない・原画像が無い・合成投稿（createPost は今までどおり）
    /// `internal`（private でない）なのはテストから直接呼ぶため（@testable import）。
    /// savePost を丸ごと通すと、テストの土台のアプリから post_completed が送られてしまう
    func relocateOriginalImagesForEditing() async throws -> RelocatedOriginalImages? {
        // 合成投稿は原画像を残さない（createPost で nil になる）ので、写すと孤児になる＝移さない
        guard !postKind.isComposite, let originals = editingContext?.originalImages else { return nil }
        guard let userId else {
            throw PostViewModelError.userNotAuthenticated
        }

        // 置き場のフォルダ名は Visibility の rawValue と同じ（public / followers / private・storage.rules に合わせる）
        let newFolder = visibility.rawValue
        // URL を Firestore に書くのは公開だけ（URL 側の C-3）
        let writesDownloadURL = visibility == .public

        var images: [ImageInfo] = []
        var oldPathsToDelete: [String] = []
        for original in originals {
            // 置き場を解決する（storagePath が無い旧データは URL から取り出す）。形と持ち主が合わなければ触らない
            guard let path = StorageService.resolveStoragePath(for: original) else {
                images.append(original)
                continue
            }
            let components = path.components(separatedBy: "/")
            guard components.count == 4,
                  components[0] == "originals",
                  components[1] == userId,
                  Visibility(rawValue: components[2]) != nil
            else {
                images.append(original)
                continue
            }

            if components[2] == newFolder {
                // 同じフォルダのまま：写さない。URL だけ公開範囲に合わせる（合っていればそのまま）
                if writesDownloadURL, original.url.isEmpty {
                    let url = try await storageService.downloadURL(path: path).absoluteString
                    images.append(Self.originalImage(original, url: url, storagePath: path))
                } else if !writesDownloadURL, !original.url.isEmpty {
                    // E より前に書かれた古い URL を消す。読む側が困らないよう置き場は必ず入れる（旧データは URL から取り出した値）
                    images.append(Self.originalImage(original, url: "", storagePath: path))
                } else {
                    images.append(original)
                }
                continue
            }

            // 違うフォルダ：同じファイル名で新しいフォルダへ中身のまま写す（JPEG にし直さない＝画質を落とさない）
            let newPath = "originals/\(userId)/\(newFolder)/\(components[3])"
            let data = try await storageService.downloadData(path: path)
            try await storageService.uploadDataWithoutURL(data, path: newPath)
            // 投稿の更新が失敗したら後片付け（rollbackUploadedImages）で消えるよう、写した先を登録する（移す前のものは登録しない）
            uploadedOriginalImageURLs.append(newPath)
            let url = if writesDownloadURL {
                try await storageService.downloadURL(path: newPath).absoluteString
            } else {
                ""
            }
            images.append(Self.originalImage(original, url: url, storagePath: newPath))
            oldPathsToDelete.append(path)
        }
        return RelocatedOriginalImages(images: images, oldPathsToDelete: oldPathsToDelete)
    }

    /// 原画像の url と置き場だけを差し替えた ImageInfo（ほかの値はそのまま）
    private static func originalImage(_ image: ImageInfo, url: String, storagePath: String) -> ImageInfo {
        ImageInfo(
            url: url,
            thumbnail: image.thumbnail,
            width: image.width,
            height: image.height,
            order: image.order,
            storagePath: storagePath,
            thumbnailStoragePath: image.thumbnailStoragePath,
            externalEditInfo: image.externalEditInfo
        )
    }

    /// 投稿の更新が成り立った後に、使わなくなった Storage のファイルを消す（ベストエフォート・URL 側の E）。
    /// 失敗しても投稿の更新は成り立っているので投げない（外の catch に入ると、写した原画像まで後片付けで消してしまう）。
    /// 残ったファイル（孤児）に気づけるよう、失敗はログに残す。
    /// `internal`（private でない）なのはテストから直接呼ぶため（@testable import）
    func deleteReplacedFiles(_ paths: [String]) async {
        for path in paths {
            do {
                try await storageService.deleteImage(path: path)
            } catch {
                ErrorHandler.logError(error, context: "PostViewModel.deleteReplacedFiles path=\(path)", userId: userId)
            }
        }
    }

    /// 投稿データを作成
    /// アップロード済み URL から Post を構築する（純粋・副作用なし）。
    /// `internal`（private でない）なのは collage 分岐の検証テストから直接呼ぶため（@testable import）。
    /// - Parameter editingOriginalImages: 再編集で新しい公開範囲のフォルダへ移した後の原画像
    ///   （relocateOriginalImagesForEditing の結果・URL 側の E）。nil なら元投稿の原画像をそのまま使う
    func createPost(
        imageURLs: [UploadedImage],
        originalImageURLs: [UploadedOriginalImage]? = nil,
        editingOriginalImages: [ImageInfo]? = nil
    ) throws -> Post {
        guard let userId else {
            throw PostViewModelError.userNotAuthenticated
        }

        // ImageInfo配列を作成（アップロード時に収集したサイズ情報を使用）
        // 外部編集情報は selectedImages と同じ index で externalEditInfos から取得 ⭐️ Issue #4
        // 合成投稿(collage/panorama)は端末内で生成した新規画像で、特定の素材1枚に紐づかない。
        // 素材1枚目の外部編集情報を合成画像へ誤付与しないよう nil 化する
        // （ギャラリーの「写真Appで編集済み」等のバッジ誤表示を防ぐ。collage が抽出メタを付けない方針と同趣旨）。
        let imageInfos = imageURLs.enumerated().map { index, uploaded -> ImageInfo in
            let externalEditInfo: ExternalEditInfo? = postKind.isComposite
                ? nil
                : (externalEditInfos.indices.contains(index) ? externalEditInfos[index] : nil)
            return ImageInfo(
                url: uploaded.url,
                thumbnail: uploaded.thumbnail,
                width: uploaded.width,
                height: uploaded.height,
                order: index,
                storagePath: uploaded.storagePath,
                thumbnailStoragePath: uploaded.thumbnailStoragePath,
                externalEditInfo: externalEditInfo
            )
        }

        // オリジナル画像のImageInfo配列を作成（オプション）
        var originalImageInfos: [ImageInfo]? = nil
        if let originalURLs = originalImageURLs {
            originalImageInfos = originalURLs.enumerated().map { index, uploaded in
                ImageInfo(
                    url: uploaded.url,
                    thumbnail: nil,
                    width: uploaded.width,
                    height: uploaded.height,
                    order: index,
                    storagePath: uploaded.storagePath,
                    thumbnailStoragePath: nil
                )
            }
        }

        // 投稿データを作成（effectiveSkyTypeを使用 ☁️）
        // キャプションは前後の空白・改行を除去して保存する。空白のみのキャプションは
        // 焼き込み側（composeMoodFrameIfNeeded）と判定を揃えて nil 扱いにし、
        // 「保存値あり／焼き込みなし」の不一致を防ぐ。
        let trimmedCaption = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        // フレーム用コメントは通常 caption と別保存。mood 未選択時はフレーム自体が出ないので nil。
        let trimmedFrameCaption = frameCaption.trimmingCharacters(in: .whitespacesAndNewlines)
        // 再編集モード（既存投稿の上書き）では ID・カウント・作成日時・抽出メタを元投稿から保持する。
        let editing = editingContext
        // 原画像の中身は再編集で変わらない＝再アップロードしない。公開範囲に合わせて別のフォルダへ移した後のもの
        // （editingOriginalImages・URL 側の E）があればそれを、無ければ元投稿のものをそのまま引き継ぐ。
        // 新規投稿時のみ、ユーザーが保存を選んだ場合に今回アップロードした原画像を使う。
        let finalOriginalImages = editingOriginalImages ?? editing?.originalImages ?? originalImageInfos

        // 配置写真(collage)は「合成済み1枚」を保存する特別扱い:
        // - 原画像(素材N枚)は残さない（images=1枚との非対称・再編集破綻を防ぐ。広角合成 panorama も同様）
        // - 抽出メタ(時間帯/空種別/色温度/撮影日時/空色)は1値で表せないので付けない（検索の歪み防止）
        let isCollage = (postKind == .collage)
        // 保存するラベル: collage かつ非空ラベルがあるときのみ。
        // 枚数ソースは「素材枚数」selectedImages。imageInfos は collage では畳み込み後=1枚なので
        // それを使うとパネル2〜4のラベルが欠落する（レビュー指摘の data-loss を修正）。
        let savedPanelLabels: [String]? = {
            guard isCollage else { return nil }
            let count = max(1, min(4, selectedImages.count))
            let trimmed = (0 ..< count).map { i -> String in
                i < panelLabels.count ? panelLabels[i].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            }
            return trimmed.contains { !$0.isEmpty } ? trimmed : nil
        }()

        let post = Post(
            id: editing?.postId ?? UUID().uuidString,
            userId: userId,
            images: imageInfos,
            // 合成投稿(collage/panorama)は原画像を残さない＝再編集導線を出さない（postKind 消失防止）。
            originalImages: postKind.isComposite ? nil : finalOriginalImages,
            editSettings: editSettings,
            attachedRecipe: editRecipe,
            caption: trimmedCaption.isEmpty ? nil : trimmedCaption,
            mood: selectedMood,
            // frameId = "mood_style"（色=mood × 形=style）。mood 未選択なら nil。
            frameId: selectedMood.map { "\($0.rawValue)_\(selectedFrameStyle.rawValue)" },
            frameCaption: (selectedMood != nil && !trimmedFrameCaption.isEmpty) ? trimmedFrameCaption : nil,
            // 文字色・フォントは mood 選択時のみ保存（おまかせ/既定は nil＝焼き込み側の自動解決へ委ねる）。
            frameTextColorHex: selectedMood != nil ? frameTextColorHex : nil,
            frameFontStyle: selectedMood != nil ? frameFontStyle : nil,
            // 曲は mood の有無に関係なく残す。updatePost は全体の上書きなので、ここで渡さないと再編集で黙って消える。
            musicTrackId: resolvedMusicTrackId,
            // 投稿種別: .single は nil 保存（旧投稿とドキュメント形状を一致＝後方互換）。
            postKind: postKind == .single ? nil : postKind,
            collageLayout: isCollage ? collageLayout : nil,
            panelLabels: savedPanelLabels,
            hashtags: hashtags.isEmpty ? nil : hashtags,
            location: location,
            // 再編集時はメタを再導出せず元投稿の値を保持。新規時は抽出値を使用。配置写真は付けない。
            skyColors: isCollage ? nil : (editing?.skyColors ?? extractedInfo?.skyColors),
            // 撮影日時・時間帯は合成投稿(collage/panorama)全体で付けない。合成画像は端末内生成で
            // 特定の素材 1 枚に紐づかず、素材 1 枚目の撮影日時を合成画像のものとして保存すると誤りになる。
            capturedAt: postKind.isComposite ? nil : (editing?.capturedAt ?? extractedInfo?.capturedAt),
            timeOfDay: postKind.isComposite ? nil : (editing?.timeOfDay ?? extractedInfo?.timeOfDay),
            skyType: isCollage ? nil : (editing?.skyType ?? effectiveSkyType), // 再編集=保持 / 新規=選択 or AI判定
            colorTemperature: isCollage ? nil : (editing?.colorTemperature ?? extractedInfo?.colorTemperature),
            visibility: visibility,
            // カウント・作成日時は再編集で不変（Firestore ルール isValidPostUpdate 要件）。新規は既定(0/now)。
            likesCount: editing?.likesCount ?? 0,
            commentsCount: editing?.commentsCount ?? 0,
            createdAt: editing?.createdAt ?? Date()
        )

        return post
    }

    /// 配置写真(collage)モードのとき、複数の編集済み画像を1枚に畳む（非破壊）。
    ///
    /// - postKind==.collage: SkyCollageCompositor で 2×2 / 縦4 に並べた1枚を返す（P3/HDR維持）。
    ///   合成失敗（compositor が nil）時は安全側で元配列をそのまま返す（投稿は継続）。
    /// - それ以外（single/panorama）: 素通し。広角合成(panorama)は手前のプレビュー画面で
    ///   既に1枚に畳まれた状態で editedImages に入っている前提。
    private func foldImagesIfNeeded(_ images: [UIImage]) -> [UIImage] {
        guard postKind == .collage, images.count >= 2 else { return images }
        let labels = panelLabels.map { $0.isEmpty ? nil : $0 }
        if let collaged = SkyCollageCompositor.composeToUIImage(photos: images, labels: labels, layout: collageLayout) {
            return [collaged]
        }
        return images
    }

    /// mood / キャプションがあれば編集済み画像へフレーム＋キャプションを焼き込む（非破壊）。
    ///
    /// - mood も caption も無ければ入力をそのまま返す（passthrough）。
    /// - Display P3 / HDR を保つため、CIImage 空間で orientation を適用し、合成結果は
    ///   `CIContextPool` の outputColorSpace(Display P3) で UIImage 化する
    ///   （`UIImage(ciImage:)` / UIGraphicsImageRenderer 経由は広色域を落とすため使わない）。
    /// - フル解像度合成のメモリスパイクを避けるため 1 枚ずつ `autoreleasepool` で囲む。
    private func composeMoodFrameIfNeeded(_ images: [UIImage]) -> [UIImage] {
        // フレームに焼くのは frameCaption（専用欄）のみ。通常 caption（ハッシュタグ用）は一切焼かない。
        let trimmedFrameCaption = frameCaption.trimmingCharacters(in: .whitespacesAndNewlines)
        let frameText = trimmedFrameCaption.isEmpty ? nil : trimmedFrameCaption

        // 額縁＋下プレートは mood 選択時のみ生成する。mood 未選択なら何も焼かず素通し
        // （写真の上に文字が浮く旧挙動を排除＝完全分離）。
        guard let mood = selectedMood else { return images }

        // 文字色（おまかせ=nil）・フォント（mood 既定=nil）の上書き。解析不可な hex は nil 扱い＝自動色。
        let colorOverride = frameTextColorHex.flatMap { UIColor(hex: $0) }
        let fontOverride = frameFontStyle

        var result: [UIImage] = []
        result.reserveCapacity(images.count)
        for image in images {
            // フル解像度合成のメモリスパイクを避けるため 1 枚ずつ autoreleasepool で囲む。
            // 合成本体（向き正規化・P3 維持）は ImageCompositor.composeToUIImage に集約。
            autoreleasepool {
                result.append(
                    ImageCompositor.composeToUIImage(base: image, mood: mood, caption: frameText,
                                                     style: selectedFrameStyle,
                                                     captionColor: colorOverride, fontStyle: fontOverride)
                )
            }
        }
        return result
    }

    /// アップロード済み画像をロールバック
    private func rollbackUploadedImages() async {
        // アップロード済み画像を削除
        for path in uploadedImageURLs {
            try? await storageService.deleteImage(path: path)
        }

        for path in uploadedThumbnailURLs {
            try? await storageService.deleteImage(path: path)
        }

        // オリジナル画像も削除
        for path in uploadedOriginalImageURLs {
            try? await storageService.deleteImage(path: path)
        }

        uploadedImageURLs = []
        uploadedThumbnailURLs = []
        uploadedOriginalImageURLs = []
    }

    // MARK: - Draft Management

    /// 下書きを保存
    func saveDraft() async throws {
        guard let userId else {
            throw PostViewModelError.userNotAuthenticated
        }

        guard !selectedImages.isEmpty else {
            throw PostViewModelError.noImages
        }

        // ImageInfo配列を作成（編集済み画像がない場合は元画像を使用）
        let imagesToUse = editedImages.isEmpty ? selectedImages : editedImages
        let imageInfos = imagesToUse.enumerated().map { index, image in
            ImageInfo(
                url: "", // 下書きではURLは空
                width: Int(image.size.width),
                height: Int(image.size.height),
                order: index
            )
        }

        // 下書きデータを作成
        let draft = Draft(
            id: UUID().uuidString,
            userId: userId,
            images: imageInfos,
            editedImages: editedImages.isEmpty ? nil : imageInfos,
            editSettings: editSettings,
            caption: caption.isEmpty ? nil : caption,
            hashtags: hashtags.isEmpty ? nil : hashtags,
            location: location,
            visibility: visibility
        )

        _ = try await firestoreService.saveDraft(draft)
    }

    /// 下書きを読み込み
    func loadDraft(_ draft: Draft) {
        // 下書きデータをViewModelに設定
        // 注意: 下書きには画像データが含まれていないため、画像は別途読み込む必要がある
        caption = draft.caption ?? ""
        hashtags = draft.hashtags ?? []
        location = draft.location
        visibility = draft.visibility
        editSettings = draft.editSettings
    }

    // MARK: - Reset

    /// すべてのデータをリセット
    func reset() {
        selectedImages = []
        editedImages = []
        editSettings = nil
        externalEditInfos = [] // ⭐️ Issue #4
        caption = ""
        selectedMood = nil
        selectedFrameStyle = .classic
        frameCaption = ""
        frameTextColorHex = nil
        frameFontStyle = nil
        postKind = .single
        collageLayout = .grid2x2
        panelLabels = ["", "", "", ""]
        editingContext = nil
        preservedMusicTrackId = nil
        selectedMusicTrack = nil
        didTouchMusic = false
        hashtags = []
        location = nil
        visibility = .public
        saveOriginalImages = false
        extractedInfo = nil
        skyTypeClassificationResult = nil // ☁️
        isClassifyingSkyType = false // ☁️
        userSelectedSkyType = nil // ☁️
        isPostSaved = false
        errorMessage = nil
        uploadedImageURLs = []
        uploadedThumbnailURLs = []
        uploadedOriginalImageURLs = []
    }
}

// MARK: - ExtractedImageInfo

struct ExtractedImageInfo {
    let capturedAt: Date?
    let timeOfDay: TimeOfDay?
    let skyColors: [String]
    let colorTemperature: Int?
    let skyType: SkyType?
    /// `capturedAt` の出所（計装 `post_completed.captured_at_source` 用）。
    /// 既定 `.none` なので、出所を持たない既存の生成箇所（テスト等）は無改修で通る。
    var capturedAtSource: CapturedAtSource = .none
    /// 空マスクの被覆率 0...1（計装 `post_completed.sky_coverage` 用）。マスクを生成できなかったときは nil。
    var skyCoverage: Double?
    /// `skyColors` / `colorTemperature` を空の部分から求めたか（計装 `post_completed.colors_from_sky` 用）。
    /// false は画像全体から求めた（空が少ない・確信が低い・マスク生成に失敗した）ことを表す。
    var colorsFromSky: Bool = false
}

// MARK: - アップロード結果 Value Object

/// 編集済み本体画像のアップロード結果。
/// Storage パスを保持することで、投稿削除時に URL から不正なパスを組み立てる問題を回避する。
struct UploadedImage {
    let url: String
    let thumbnail: String?
    let width: Int
    let height: Int
    let storagePath: String
    let thumbnailStoragePath: String
}

/// オリジナル画像（編集前）のアップロード結果。サムネイル生成は行わない。
struct UploadedOriginalImage {
    let url: String
    let width: Int
    let height: Int
    let storagePath: String
}

/// 再編集で原画像を新しい公開範囲のフォルダへ移した結果（URL 側の E）。
struct RelocatedOriginalImages {
    /// Firestore に書く原画像（移した分は新しい置き場。公開以外は url を ""）
    let images: [ImageInfo]
    /// 投稿の更新が成り立った後に消す、移す前の置き場
    let oldPathsToDelete: [String]
}

// MARK: - PostViewModelError

enum PostViewModelError: LocalizedError {
    case userNotAuthenticated
    case noImages
    case imageCompressionFailed
    case uploadFailed
    case saveFailed
    case collageCompositionFailed

    var errorDescription: String? {
        switch self {
        case .userNotAuthenticated:
            "ログインが必要です"
        case .noImages:
            "画像が選択されていません"
        case .imageCompressionFailed:
            "画像の圧縮に失敗しました"
        case .uploadFailed:
            "画像のアップロードに失敗しました"
        case .saveFailed:
            "投稿の保存に失敗しました"
        case .collageCompositionFailed:
            "配置写真の作成に失敗しました。写真を選び直してお試しください"
        }
    }
}
