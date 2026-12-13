//
//  PostInfoView.swift
//  Soramoyou
//
//  Created on 2025-12-06.
//

import MapKit
import os
import SwiftUI

private let logger = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "com.soramoyou.photo-editor",
    category: "PostInfoView"
)

struct PostInfoView: View {
    @StateObject private var viewModel: PostViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var showLocationPicker = false
    @State private var showMapView = false
    @State private var showMusicPicker = false
    @State private var selectedLandmark: MKMapItem?
    /// onAppear フォールバック生成を一度だけ実行するためのフラグ。
    /// onAppear は SwiftUI の仕様で複数回発火しうるため、二重生成を防ぐ。
    @State private var hasGeneratedFallback = false

    private let locationService: LocationServiceProtocol
    private let userId: String?
    /// 保存（投稿・再編集の更新）が終わり、完了の演出の後でこの画面を閉じる直前に呼ぶ。
    /// 呼んだ側（EditView）がこれを受けて、新しい投稿も再編集も編集画面を閉じる（残った編集画面からもう一度保存させないため）
    private let onPostSaved: () -> Void

    init(
        images: [UIImage],
        editedImages: [UIImage],
        editSettings: EditSettings,
        editRecipe: EditRecipe? = nil,
        // 複数枚投稿時、各画像の編集レシピ全件を学習コーパスへ記録するための配列。
        // 既定値 [] により、editRecipes を渡さない既存呼び出し（下書き経路等）は無改修で互換を保つ。
        editRecipes: [EditRecipe] = [],
        userId: String?,
        externalEditInfos: [ExternalEditInfo?] = [],
        editingContext: PostEditingContext? = nil,
        postKind: PostKind = .single,
        photoSource: PhotoSource = .library,
        locationService: LocationServiceProtocol = LocationService(),
        onPostSaved: @escaping () -> Void = {}
    ) {
        // ⚠️ PostViewModel の生成と初期設定は、必ずこの `wrappedValue:` の中で完結させること。
        //    `StateObject(wrappedValue:)` は @autoclosure @escaping であり、SwiftUI は
        //    このビューの identity につき**一度だけ**評価する。
        //    init 本体で組み立ててから渡す書き方だと、親（EditView の `.fullScreenCover(item:)` の
        //    content closure）の body 再評価のたびに init が走り、そのたびに使い捨ての
        //    PostViewModel が生成される。`setSelectedImages` は `extractImageInfo()` を起動するため、
        //    捨てられるインスタンスが毎回 EXIF・主要色・色温度・AI空タイプ判定のパイプラインを
        //    走らせていた（1投稿で抽出が複数回走る原因。回数は body 再評価回数に依存し非決定的）。
        //    戻り値型を明示しているのは、複数文クロージャの型推論に依存させないため
        //    （`wrappedValue:` 側が autoclosure なので、推論の失敗はここでは分かりにくい）。
        _viewModel = StateObject(wrappedValue: { () -> PostViewModel in
            let postViewModel = PostViewModel(userId: userId)
            // 投稿種別（通常/配置写真/広角合成）を入口モードから引き継ぐ。savePost の畳み込み・保存メタを駆動。
            postViewModel.postKind = postKind
            // 写真の出どころ（計装のみ・Firestore には保存しない）。
            postViewModel.photoSource = photoSource
            // 画像と各画像の外部編集情報（写真Appバッジ表示用 ⭐️ Issue #4・元ファイル EXIF の撮影日時）を
            // 同時に渡す。抽出（extractImageInfo）は撮影日時を外部編集情報から決めるため、
            // 画像だけ先に渡して後から情報を足す形にはしない（順序依存の再発防止）。
            postViewModel.setSelectedImages(images, externalEditInfos: externalEditInfos)
            if !editedImages.isEmpty {
                // 通常経路: EditView から生成済みの編集後画像を受け取る（全編集を保持）。
                // editRecipes は複数枚投稿時の学習コーパス記録用（既定 [] は下書き経路等の互換維持）。
                postViewModel.setEditedImages(editedImages, editSettings: editSettings, editRecipe: editRecipe, editRecipes: editRecipes)
            }
            // 再編集（投稿済み画像の上書き更新）の場合は、元投稿の caption / frameCaption / mood /
            // 枠スタイル / 公開範囲 / ハッシュタグ / 保持メタを seed する。以降 savePost は updatePost になる。
            if let editingContext {
                postViewModel.seedForEditing(editingContext)
            }
            // 編集済み画像が無い場合（下書き編集など）は onAppear で editSettings を適用して再生成する。
            // ⚠️ ここで再生成 Task を起こさないこと。生成は onAppear 側の責務に寄せてある
            //    （かつて init 本体で副作用を起こし、editSettings 未適用の素通し画像が確定する
            //      不具合があった）。上記のとおり使い捨てインスタンス自体は解消済みだが、
            //    「生成の起点を1箇所に保つ」方針は維持する。
            return postViewModel
        }())
        self.locationService = locationService
        self.userId = userId
        self.onPostSaved = onPostSaved
    }

    var body: some View {
        NavigationView {
            ZStack {
                // 空のグラデーション背景
                LinearGradient(
                    colors: [
                        Color(red: 0.68, green: 0.85, blue: 0.90),
                        Color(red: 0.53, green: 0.81, blue: 0.98),
                        Color(red: 0.39, green: 0.58, blue: 0.93),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 24) {
                        // 編集済み画像がない場合は生成中表示
                        if viewModel.editedImages.isEmpty {
                            VStack {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                Text("画像を生成中...")
                                    .foregroundColor(.white)
                            }
                            .padding()
                        } else {
                            // 編集済み写真のプレビュー
                            photoPreviewSection
                        }

                        // キャプション入力
                        captionSection

                        // 公開設定（見つけやすいようキャプションのすぐ後に置く。非公開を選べることが伝わっていなかったため）
                        visibilitySection

                        // 機能1: 配置写真モードはレイアウト＋ラベル、それ以外は気分(mood)選択（排他）
                        if viewModel.postKind == .collage {
                            collageArrangeSection
                        } else {
                            moodSection
                        }

                        // 曲（選べる曲があるときだけ出る）
                        musicSection

                        // ハッシュタグ表示
                        hashtagSection

                        // 位置情報
                        locationSection

                        // AI空タイプ判定セクション ☁️
                        skyTypeSection

                        // 自動抽出された情報
                        extractedInfoSection

                        // オリジナル画像保存オプション
                        originalImagesSaveSection

                        // アクションボタン
                        actionButtons
                    }
                    .padding()
                }
            }
            .navigationTitle("投稿情報")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("キャンセル") {
                        dismiss()
                    }
                    // 保存中は灰色にして、押せないことを見せる（白のままだと、押しても反応しないだけに見える）
                    .foregroundColor(viewModel.isUploading ? .gray : .white)
                    // 保存中は（新しい投稿も再編集も）キャンセルを押せなくする。
                    // 保存（下の「投稿」「更新する」の Task）は画面を閉じても続くので、途中で閉じると保存は裏で成功するのに
                    // 完了の演出が出ず `onPostSaved` が呼ばれない。すると編集画面が残り、「次へ」からもう一度保存できてしまう
                    // （新しい投稿は同じ写真の投稿がもう 1 件でき、再編集は最初の控えの古い値で上書きする）。
                    // ⚠️ アプリ側に保存の時間切れは無いので、通信が悪いと保存が終わるか失敗するまで待つことになる（利用者の決定）。
                    .disabled(viewModel.isUploading)
                }
            }
            .sheet(isPresented: $showMapView) {
                MapView(
                    selectedLandmark: $selectedLandmark,
                    onLandmarkSelected: { landmark in
                        if let landmark {
                            // 地図で選んだ場所にも市区町村・都道府県を入れる。
                            // ⚠️ 以前は city / prefecture を nil 固定にしていたため、ランドマークで
                            //    場所を付けた投稿は空図鑑の「全国の空」バッジに数えられなかった
                            //    （バッジは location.prefecture を 47 都道府県名と照合して数える）。
                            let location = Location(
                                latitude: landmark.placemark.coordinate.latitude,
                                longitude: landmark.placemark.coordinate.longitude,
                                city: landmark.placemark.locality,
                                prefecture: landmark.placemark.administrativeArea,
                                landmark: landmark.name
                            )
                            viewModel.setLocation(location)
                        }
                        showMapView = false
                    }
                )
            }
            // ⚠️ musicSection に付けない。シートを開いている間に曲が 0 件になると節ごと消え、シートも閉じてしまう
            .sheet(isPresented: $showMusicPicker) {
                MusicPickerSheet(viewModel: viewModel)
            }
            .task {
                await viewModel.loadMusicTracks()
            }
            .alert("エラー", isPresented: Binding(errorMessage: $viewModel.errorMessage)) {
                Button("OK") {
                    viewModel.errorMessage = nil
                }
            } message: {
                if let errorMessage = viewModel.errorMessage {
                    Text(errorMessage)
                }
            }
            // 投稿完了は、以前ここにあった alert（OK で閉じる）をやめ、
            // NavigationView の外側に重ねる PostCompletionOverlay に替えた（body の末尾）
            .onAppear {
                // 編集済み画像がない場合（下書き経路など）は editSettings から再生成する。
                // onAppear は複数回発火しうるため hasGeneratedFallback で一度だけに限定する
                // （フラグは await 前に同期で立て、二重発火時の競合を防ぐ）。
                guard viewModel.editedImages.isEmpty,
                      !viewModel.selectedImages.isEmpty,
                      !hasGeneratedFallback else { return }
                hasGeneratedFallback = true
                Task {
                    let editViewModel = EditViewModel(images: viewModel.selectedImages, userId: userId)
                    if let editSettings = viewModel.editSettings {
                        editViewModel.editSettings = editSettings
                    }
                    do {
                        let generatedImages = try await editViewModel.generateFinalImages()
                        // ⚠️ 下書き経路: editViewModel.editRecipe は editSettings(lossy)から再構築されるため
                        //    toneCurve/crop/ダイナミックレンジを含まない。この経路のコーパス記録は lossy になる（既知）。
                        viewModel.setEditedImages(generatedImages, editSettings: viewModel.editSettings ?? EditSettings(), editRecipe: editViewModel.editRecipe)
                    } catch {
                        viewModel.errorMessage = "画像の生成に失敗しました"
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
        // 投稿完了の演出（チェックマークが描かれる重ね表示 → 約 1.2 秒で自動で閉じる）
        // ⚠️ NavigationView の「外側」に重ねる。内側だとナビゲーションバーの「キャンセル」が幕の外に残り、表示中に押せてしまう
        .overlay {
            if viewModel.isPostSaved {
                PostCompletionOverlay(
                    // 文言は以前の alert の message と同じ（新規＝投稿が完了しました／再編集＝投稿を更新しました）
                    message: viewModel.editingPostId != nil ? "投稿を更新しました" : "投稿が完了しました",
                    onFinish: {
                        // 保存できたことを呼んだ側に知らせてから、画面を閉じる（以前の alert の OK と同じ）
                        onPostSaved()
                        dismiss()
                    }
                )
            }
        }
    }

    // MARK: - Photo Preview Section

    private var photoPreviewSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("写真プレビュー")
                .font(.headline)
                .foregroundColor(.white)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(Array(viewModel.editedImages.enumerated()), id: \.offset) { _, image in
                        Image(uiImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 100, height: 100)
                            .clipped()
                            .cornerRadius(12)
                            .shadow(color: .black.opacity(0.2), radius: 5, x: 0, y: 3)
                    }
                }
            }
        }
    }

    // MARK: - Caption Section

    private var captionSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("キャプション")
                .font(.headline)
                .foregroundColor(.white)

            // ⚠️ インライン Binding(get:set:) ＋ setter 内 extractHashtags（@Published更新）は、
            //   実機の実キーボード入力中に再描画レースを起こし「打った文字が表示されない」不具合になる。
            //   直接束縛にして、ハッシュタグ抽出は入力確定後の .onChange で行う。
            TextEditor(text: $viewModel.caption)
                .frame(height: 100)
                .padding(8)
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(.white.opacity(0.2))
                        .background(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(.white.opacity(0.4), lineWidth: 1)
                        )
                )
                .foregroundColor(.primary)
                .scrollContentBackground(.hidden)
                .onChange(of: viewModel.caption) { newValue in
                    viewModel.extractHashtags(from: newValue)
                }

            Text("ハッシュタグは「#」で始まる単語で自動的に抽出されます")
                .font(.caption)
                .foregroundColor(.white.opacity(0.8))
        }
    }

    // MARK: - Mood Section（機能1）

    /// 気分（mood）選択セクション。肥大化と型チェック負荷を避けるため本体は
    /// MoodSelectorView に分離。選んだ mood の世界観でフレーム＋キャプションが投稿画像に焼き込まれる。
    private var moodSection: some View {
        MoodSelectorView(
            selectedMood: $viewModel.selectedMood,
            selectedFrameStyle: $viewModel.selectedFrameStyle,
            frameCaption: $viewModel.frameCaption,
            frameTextColorHex: $viewModel.frameTextColorHex,
            frameFontStyle: $viewModel.frameFontStyle,
            previewImage: viewModel.editedImages.first
        )
    }

    /// 配置写真セクション（v1）。レイアウト選択＋各パネルの一言ラベル。気分フレームとは排他。
    private var collageArrangeSection: some View {
        CollageArrangeView(
            layout: $viewModel.collageLayout,
            labels: $viewModel.panelLabels,
            previewImages: viewModel.editedImages
        )
    }

    // MARK: - Music Section

    /// 曲のセクション。選べる曲が 0 件・一覧が取れないときは、節ごと出さない（投稿は今までどおりできる）。
    @ViewBuilder
    private var musicSection: some View {
        if !viewModel.musicTracks.isEmpty {
            let selectedTitle = viewModel.selectedMusicTrack?.title
            VStack(alignment: .leading, spacing: 12) {
                Text("曲")
                    .font(.headline)
                    .foregroundColor(.white)

                Button {
                    showMusicPicker = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "music.note")
                        Text(selectedTitle ?? "曲をつける")
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 8)
                        if selectedTitle != nil {
                            Text("変更")
                                .font(.caption)
                        }
                        Image(systemName: "chevron.right")
                            .font(.caption)
                    }
                    .font(.body)
                    .foregroundColor(.white)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(selectedTitle.map { "\($0)、変更" } ?? "曲をつける")
                // 投稿中は押せない（位置情報のボタンと同じ理由。完了すると画面ごと閉じる）
                .disabled(viewModel.isUploading)
            }
            .padding()
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(.white.opacity(0.15))
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(.white.opacity(0.3), lineWidth: 1)
                    )
            )
        }
    }

    // MARK: - Hashtag Section

    private var hashtagSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("ハッシュタグ")
                .font(.headline)
                .foregroundColor(.white)

            if viewModel.hashtags.isEmpty {
                Text("ハッシュタグはありません")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.7))
            } else {
                // ⚠️ ここは投稿作成中のプレビューなので、チップの見た目だけ共通化し
                //    タップ遷移はさせない（投稿中に他画面へ飛ぶと入力内容が失われるため）。
                HashtagChipRow(hashtags: viewModel.hashtags, style: .editor, layout: .flow)
            }
        }
    }

    // MARK: - Location Section

    private var locationSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("位置情報")
                .font(.headline)
                .foregroundColor(.white)

            if let location = viewModel.location {
                VStack(alignment: .leading, spacing: 8) {
                    if let landmark = location.landmark {
                        Text("ランドマーク: \(landmark)")
                            .font(.body)
                            .foregroundColor(.white)
                    }
                    if let city = location.city, let prefecture = location.prefecture {
                        Text("\(prefecture) \(city)")
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.8))
                    }
                    Text("緯度: \(location.latitude, specifier: "%.6f"), 経度: \(location.longitude, specifier: "%.6f")")
                        .font(.caption2)
                        .foregroundColor(.white.opacity(0.7))

                    Button("位置情報を変更") {
                        showLocationPicker = true
                    }
                    .font(.caption)
                    .foregroundColor(.white)
                }
                .padding()
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(.white.opacity(0.15))
                        .background(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(.white.opacity(0.3), lineWidth: 1)
                        )
                )
            } else {
                Button(action: {
                    Task {
                        await addLocation()
                    }
                }) {
                    HStack {
                        Image(systemName: "location")
                        Text("位置情報を追加")
                    }
                    .font(.body)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(.white.opacity(0.15))
                            .background(
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(.white.opacity(0.3), lineWidth: 1)
                            )
                    )
                }
                // 投稿中は押せない（投稿・下書き保存のボタンと同じ）。完了の重ね表示は約 1.2 秒で画面ごと閉じるので、
                // 投稿中に開いた地図や位置情報のエラーの下に隠れたまま閉じるのを防ぐ
                .disabled(viewModel.isUploading)
            }

            Button(action: {
                showMapView = true
            }) {
                HStack {
                    Image(systemName: "map")
                    Text("地図からランドマークを選択")
                }
                .font(.body)
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding()
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(.white.opacity(0.15))
                        .background(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(.white.opacity(0.3), lineWidth: 1)
                        )
                )
            }
            // 投稿中は押せない（上の「位置情報を追加」と同じ理由）
            .disabled(viewModel.isUploading)
        }
    }

    // MARK: - Helper Methods ☁️

    /// 16進数カラーコードをColorに変換
    private func hexToColor(_ hex: String) -> Color {
        var hexSanitized = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        hexSanitized = hexSanitized.replacingOccurrences(of: "#", with: "")

        var rgb: UInt64 = 0
        Scanner(string: hexSanitized).scanHexInt64(&rgb)

        let r = Double((rgb & 0xFF0000) >> 16) / 255.0
        let g = Double((rgb & 0x00FF00) >> 8) / 255.0
        let b = Double(rgb & 0x0000FF) / 255.0

        return Color(red: r, green: g, blue: b)
    }

    // MARK: - Sky Type Section ☁️

    private var skyTypeSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("空のタイプ")
                .font(.headline)
                .foregroundColor(.white)

            VStack(alignment: .leading, spacing: 16) {
                // AI判定結果
                if viewModel.isClassifyingSkyType {
                    // 判定中
                    HStack(spacing: 12) {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        Text("🤖 AIが空を分析中...")
                            .font(.subheadline)
                            .foregroundColor(.white)
                    }
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(.white.opacity(0.1))
                    )
                } else if let result = viewModel.skyTypeClassificationResult {
                    // AI判定結果を表示
                    aiSuggestionView(result: result)
                }

                // 手動選択オプション
                manualSkyTypeSelector
            }
            .padding()
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(.white.opacity(0.15))
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(.white.opacity(0.3), lineWidth: 1)
                    )
            )
        }
    }

    /// AI判定結果表示ビュー
    private func aiSuggestionView(result: SkyTypeClassificationResult) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            // ヘッダー
            HStack {
                Image(systemName: "cpu")
                    .foregroundColor(.cyan)
                Text("AI自動判定")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundColor(.white)

                Spacer()

                // 信頼度バッジ
                Text("\(result.confidencePercentage)%")
                    .font(.caption)
                    .fontWeight(.bold)
                    .foregroundColor(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        Capsule()
                            .fill(confidenceColor(result.confidence))
                    )
            }

            // 判定結果
            HStack(spacing: 12) {
                Image(systemName: result.skyType.iconName)
                    .font(.system(size: 28))
                    .foregroundColor(.white)
                    .frame(width: 44, height: 44)
                    .background(
                        Circle()
                            .fill(.white.opacity(0.2))
                    )

                VStack(alignment: .leading, spacing: 4) {
                    Text(result.skyType.displayName)
                        .font(.title3)
                        .fontWeight(.bold)
                        .foregroundColor(.white)

                    Text(result.details)
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.8))
                }

                Spacer()
            }

            // 主要色表示
            if !result.dominantColors.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("検出された主要色")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.7))

                    HStack(spacing: 8) {
                        ForEach(result.dominantColors.prefix(4), id: \.hex) { color in
                            VStack(spacing: 2) {
                                Circle()
                                    .fill(hexToColor(color.hex))
                                    .frame(width: 24, height: 24)
                                    .overlay(
                                        Circle()
                                            .stroke(Color.white.opacity(0.3), lineWidth: 1)
                                    )
                                Text("\(Int(color.percentage * 100))%")
                                    .font(.system(size: 9))
                                    .foregroundColor(.white.opacity(0.7))
                            }
                        }
                    }
                }
            }

            // アクションボタン
            if viewModel.userSelectedSkyType == nil {
                Button(action: {
                    viewModel.acceptAISkyType()
                }) {
                    HStack {
                        Image(systemName: "checkmark.circle.fill")
                        Text("この判定を採用")
                    }
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color(red: 0.39, green: 0.58, blue: 0.93))
                    )
                }
            } else {
                HStack {
                    Image(systemName: "hand.tap")
                        .foregroundColor(.white.opacity(0.7))
                    Text("手動選択中")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.7))
                }
            }
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.2, green: 0.3, blue: 0.5).opacity(0.6),
                            Color(red: 0.3, green: 0.4, blue: 0.6).opacity(0.4),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(
                            LinearGradient(
                                colors: [.white.opacity(0.3), .white.opacity(0.1)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                )
        )
    }

    /// 手動選択オプション
    private var manualSkyTypeSelector: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("または手動で選択:")
                .font(.caption)
                .foregroundColor(.white.opacity(0.7))

            LazyVGrid(columns: [
                GridItem(.flexible()),
                GridItem(.flexible()),
                GridItem(.flexible()),
            ], spacing: 10) {
                ForEach(SkyType.allCases, id: \.self) { skyType in
                    SkyTypeButton(
                        skyType: skyType,
                        isSelected: viewModel.effectiveSkyType == skyType,
                        isUserSelected: viewModel.userSelectedSkyType == skyType,
                        action: {
                            viewModel.selectSkyType(skyType)
                        }
                    )
                }
            }
        }
    }

    /// 信頼度に応じた色を返す
    private func confidenceColor(_ confidence: Double) -> Color {
        switch confidence {
        case 0.8...:
            Color(red: 0.2, green: 0.7, blue: 0.4) // 緑
        case 0.6 ..< 0.8:
            Color(red: 0.9, green: 0.7, blue: 0.2) // 黄色
        default:
            Color(red: 0.8, green: 0.4, blue: 0.3) // オレンジ
        }
    }

    // MARK: - Extracted Info Section

    private var extractedInfoSection: some View {
        Group {
            if let info = viewModel.extractedInfo {
                VStack(alignment: .leading, spacing: 12) {
                    Text("自動抽出された情報")
                        .font(.headline)
                        .foregroundColor(.white)

                    VStack(alignment: .leading, spacing: 12) {
                        // 撮影時刻
                        if let capturedAt = info.capturedAt {
                            HStack {
                                Image(systemName: "camera")
                                    .foregroundColor(.white.opacity(0.8))
                                Text("撮影時刻: \(formatDate(capturedAt))")
                                    .font(.body)
                                    .foregroundColor(.white)
                            }
                        }

                        // 時間帯
                        if let timeOfDay = info.timeOfDay {
                            HStack {
                                Image(systemName: "clock")
                                    .foregroundColor(.white.opacity(0.8))
                                Text("時間帯: \(timeOfDay.displayName)")
                                    .font(.body)
                                    .foregroundColor(.white)
                            }
                        }

                        // 空の種類
                        if let skyType = info.skyType {
                            HStack {
                                Image(systemName: "cloud")
                                    .foregroundColor(.white.opacity(0.8))
                                Text("空の種類: \(skyType.displayName)")
                                    .font(.body)
                                    .foregroundColor(.white)
                            }
                        }

                        // 色温度
                        if let colorTemperature = info.colorTemperature {
                            HStack {
                                Image(systemName: "thermometer")
                                    .foregroundColor(.white.opacity(0.8))
                                Text("色温度: \(colorTemperature)K")
                                    .font(.body)
                                    .foregroundColor(.white)
                            }
                        }

                        // 主要色
                        if !info.skyColors.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("主要色")
                                    .font(.subheadline)
                                    .foregroundColor(.white.opacity(0.8))

                                HStack(spacing: 12) {
                                    ForEach(info.skyColors.prefix(5), id: \.self) { colorHex in
                                        ColorCircle(colorHex: colorHex)
                                    }
                                }
                            }
                        }
                    }
                    .padding()
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(.white.opacity(0.15))
                            .background(
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(.white.opacity(0.3), lineWidth: 1)
                            )
                    )
                }
            }
        }
    }

    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.locale = Locale(identifier: "ja_JP")
        return formatter.string(from: date)
    }

    // MARK: - Visibility Section

    private var visibilitySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("公開設定")
                .font(.headline)
                .foregroundColor(.white)

            Picker("公開設定", selection: $viewModel.visibility) {
                ForEach(Visibility.allCases, id: \.self) { visibility in
                    Text(visibility.displayName).tag(visibility)
                }
            }
            .pickerStyle(SegmentedPickerStyle())
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(.white.opacity(0.2))
            )

            // 「フォロワーのみ」「非公開」を選んだときに、誰の画面に表示されるかを書く（公開では出さない）⭐️（C 項目 4）
            // 文は Visibility.selectionNote に置く（テストで文を固定するため）。
            // lineLimit は付けない（文字を大きくしても切らずに折り返す）
            if let note = viewModel.visibility.selectionNote {
                Text(note)
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.7))
            }
        }
    }

    // MARK: - Original Images Save Section

    private var originalImagesSaveSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("保存オプション")
                .font(.headline)
                .foregroundColor(.white)

            VStack(alignment: .leading, spacing: 8) {
                Toggle(isOn: $viewModel.saveOriginalImages) {
                    HStack {
                        Image(systemName: "photo.on.rectangle")
                            .foregroundColor(.white.opacity(0.8))
                        Text("オリジナル画像も保存する")
                            .foregroundColor(.white)
                    }
                }
                .toggleStyle(SwitchToggleStyle(tint: Color(red: 0.39, green: 0.58, blue: 0.93)))

                Text("オンにすると、ギャラリーで編集前後の比較ができます")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.7))
            }
            .padding()
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(.white.opacity(0.15))
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(.white.opacity(0.3), lineWidth: 1)
                    )
            )
        }
    }

    // MARK: - Action Buttons

    /// 保存ボタンの表示名（新規投稿＝「投稿」/ 再編集＝「更新」）。
    private var saveButtonTitle: String {
        let editing = viewModel.editingPostId != nil
        if viewModel.isUploading { return editing ? "更新中..." : "投稿中..." }
        return editing ? "更新する" : "投稿"
    }

    private var actionButtons: some View {
        VStack(spacing: 12) {
            Button(action: {
                Task {
                    do {
                        try await viewModel.savePost()
                    } catch {
                        // エラーは既にviewModel.errorMessageに設定されている
                    }
                }
            }) {
                HStack {
                    if viewModel.isUploading {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    } else {
                        Image(systemName: "paperplane.fill")
                    }
                    Text(saveButtonTitle)
                }
                .font(.headline)
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding()
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(.white.opacity(viewModel.isUploading ? 0.15 : 0.25))
                        .background(
                            RoundedRectangle(cornerRadius: 14)
                                .stroke(.white.opacity(0.5), lineWidth: 1)
                        )
                )
                .shadow(color: .black.opacity(0.1), radius: 8, x: 0, y: 4)
            }
            .disabled(viewModel.isUploading)

            if viewModel.isUploading {
                ProgressView(value: viewModel.uploadProgress)
                    .progressViewStyle(LinearProgressViewStyle(tint: .white))
            }

            Button(action: {
                Task {
                    do {
                        try await viewModel.saveDraft()
                        // 下書き保存成功のメッセージを表示（簡易版）
                    } catch {
                        // エラーは既にviewModel.errorMessageに設定されている
                    }
                }
            }) {
                Text("下書き保存")
                    .font(.body)
                    .foregroundColor(.white.opacity(0.9))
            }
            .disabled(viewModel.isUploading)
        }
    }

    // MARK: - Helper Methods

    private func addLocation() async {
        do {
            let location = try await locationService.getCurrentLocation()
            let geocode = try await locationService.reverseGeocode(location: location)

            let locationData = Location(
                latitude: location.coordinate.latitude,
                longitude: location.coordinate.longitude,
                city: geocode.city,
                prefecture: geocode.prefecture
            )

            viewModel.setLocation(locationData)
        } catch {
            viewModel.errorMessage = error.userFriendlyMessage
        }
    }
}

// MARK: - Flow Layout

struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let result = FlowResult(
            in: proposal.replacingUnspecifiedDimensions().width,
            subviews: subviews,
            spacing: spacing
        )
        return result.size
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        let result = FlowResult(
            in: bounds.width,
            subviews: subviews,
            spacing: spacing
        )
        for (index, subview) in subviews.enumerated() {
            subview.place(at: CGPoint(x: bounds.minX + result.frames[index].minX,
                                      y: bounds.minY + result.frames[index].minY),
                          proposal: .unspecified)
        }
    }

    struct FlowResult {
        var size: CGSize = .zero
        var frames: [CGRect] = []

        init(in maxWidth: CGFloat, subviews: Subviews, spacing: CGFloat) {
            var currentX: CGFloat = 0
            var currentY: CGFloat = 0
            var lineHeight: CGFloat = 0

            for subview in subviews {
                let size = subview.sizeThatFits(.unspecified)

                if currentX + size.width > maxWidth, currentX > 0 {
                    currentX = 0
                    currentY += lineHeight + spacing
                    lineHeight = 0
                }

                frames.append(CGRect(x: currentX, y: currentY, width: size.width, height: size.height))
                lineHeight = max(lineHeight, size.height)
                currentX += size.width + spacing
            }

            size = CGSize(width: maxWidth, height: currentY + lineHeight)
        }
    }
}

// MARK: - Map View

struct MapView: View {
    @Binding var selectedLandmark: MKMapItem?
    let onLandmarkSelected: (MKMapItem?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""
    @State private var searchResults: [MKMapItem] = []
    @State private var region = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503), // 東京
        span: MKCoordinateSpan(latitudeDelta: 0.1, longitudeDelta: 0.1)
    )

    private let locationService: LocationServiceProtocol

    init(
        selectedLandmark: Binding<MKMapItem?>,
        onLandmarkSelected: @escaping (MKMapItem?) -> Void,
        locationService: LocationServiceProtocol = LocationService()
    ) {
        _selectedLandmark = selectedLandmark
        self.onLandmarkSelected = onLandmarkSelected
        self.locationService = locationService
    }

    var body: some View {
        NavigationView {
            VStack {
                // 検索バー
                HStack {
                    TextField("ランドマークを検索", text: $searchText)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .onSubmit {
                            Task {
                                await searchLandmarks()
                            }
                        }

                    Button("検索") {
                        Task {
                            await searchLandmarks()
                        }
                    }
                }
                .padding()

                // 地図表示
                Map(coordinateRegion: $region, annotationItems: searchResults.map { MapItemWrapper(item: $0) }) { wrapper in
                    MapAnnotation(coordinate: wrapper.item.placemark.coordinate) {
                        Button(action: {
                            selectedLandmark = wrapper.item
                            onLandmarkSelected(wrapper.item)
                        }) {
                            Image(systemName: "mappin.circle.fill")
                                .foregroundColor(.red)
                                .font(.title)
                        }
                    }
                }

                // 検索結果リスト
                if !searchResults.isEmpty {
                    List(searchResults, id: \.self) { item in
                        Button(action: {
                            selectedLandmark = item
                            onLandmarkSelected(item)
                        }) {
                            VStack(alignment: .leading) {
                                Text(item.name ?? "不明")
                                    .font(.headline)
                                if let address = item.placemark.title {
                                    Text(address)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                    .frame(height: 200)
                }
            }
            .navigationTitle("ランドマーク選択")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完了") {
                        dismiss()
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func searchLandmarks() async {
        guard !searchText.isEmpty else { return }

        do {
            let results = try await locationService.searchLandmarks(query: searchText, region: region)
            searchResults = results
        } catch {
            // エラーハンドリング（簡易版）
            logger.error("ランドマーク検索エラー: \(error.localizedDescription)")
        }
    }
}

// MARK: - MapItemWrapper

struct MapItemWrapper: Identifiable {
    let id = UUID()
    let item: MKMapItem
}

// MARK: - Color Circle

struct ColorCircle: View {
    let colorHex: String

    var body: some View {
        VStack(spacing: 4) {
            Circle()
                .fill(hexToColor(colorHex))
                .frame(width: 40, height: 40)
                .overlay(
                    Circle()
                        .stroke(Color.gray.opacity(0.3), lineWidth: 1)
                )

            Text(colorHex)
                .font(.caption2)
                .foregroundColor(.secondary)
        }
    }

    private func hexToColor(_ hex: String) -> Color {
        var hexSanitized = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        hexSanitized = hexSanitized.replacingOccurrences(of: "#", with: "")

        var rgb: UInt64 = 0
        Scanner(string: hexSanitized).scanHexInt64(&rgb)

        let r = Double((rgb & 0xFF0000) >> 16) / 255.0
        let g = Double((rgb & 0x00FF00) >> 8) / 255.0
        let b = Double(rgb & 0x0000FF) / 255.0

        return Color(red: r, green: g, blue: b)
    }
}

// MARK: - Sky Type Button ☁️

struct SkyTypeButton: View {
    let skyType: SkyType
    let isSelected: Bool
    let isUserSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: {
            // 軽いタップの触覚（今までの直書きと同じ impact light）
            Haptics.play(.tap)
            action()
        }) {
            VStack(spacing: 6) {
                Image(systemName: skyType.iconName)
                    .font(.system(size: 20))
                    .foregroundColor(isSelected ? .white : .white.opacity(0.7))

                Text(skyType.displayName)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(isSelected ? .white : .white.opacity(0.7))

                // ユーザー選択インジケーター
                if isUserSelected {
                    Image(systemName: "hand.tap.fill")
                        .font(.system(size: 8))
                        .foregroundColor(.cyan)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(isSelected ? Color(red: 0.39, green: 0.58, blue: 0.93) : .white.opacity(0.1))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(
                                isSelected ? Color.white.opacity(0.4) : Color.white.opacity(0.2),
                                lineWidth: 1
                            )
                    )
            )
        }
        .buttonStyle(.plain)
        .scaleEffect(isSelected ? 1.02 : 1.0)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isSelected)
    }
}

struct PostInfoView_Previews: PreviewProvider {
    static var previews: some View {
        PostInfoView(
            images: [],
            editedImages: [],
            editSettings: EditSettings(),
            userId: nil
        )
    }
}
