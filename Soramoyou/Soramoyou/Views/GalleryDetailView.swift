//
//  GalleryDetailView.swift ☁️⭐️
//  Soramoyou
//
//  Created on 2025-01-19.
//
//  エラー/ロード状態の統一対応・セキュリティ改善

import Kingfisher
import SwiftUI

struct GalleryDetailView: View {
    let post: Post
    /// 投稿削除時に呼ばれるコールバック（一覧からの除去などに使用）
    var onPostDeleted: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var likeManager: LikeManager
    @EnvironmentObject private var favoriteManager: FavoriteManager
    /// 投稿者情報の取得にはPostDetailViewModelを使用（GalleryDetailViewModelとの二重定義を解消）
    @StateObject private var viewModel = PostDetailViewModel()
    /// 投稿詳細の計測（読み込みの失敗・再読み込み）を送る ⭐️（空を仰ぐのシートは送らない）
    @StateObject private var commentViewModel = CommentViewModel(reportsPostDetailAnalytics: true)
    @State private var commentText = ""
    @State private var showingOriginalImage = false
    @State private var showingReportSheet = false
    @State private var showingBlockConfirmation = false
    @State private var showingReportConfirmation = false
    @State private var showingDeleteConfirmation = false
    @State private var showingSaveOptions = false
    @State private var showingShareSheet = false
    @State private var isSaving = false
    @State private var saveResultMessage: String?
    @State private var showingSaveResult = false
    @State private var shareImages: [UIImage] = []
    /// 再編集（投稿済み画像の上書き）起動ペイロード。non-nil で EditView を全画面提示。
    @State private var editLaunch: ReEditLaunchPayload?
    /// 元画像ダウンロード中フラグ（編集準備中の二重起動防止＋表示用）。
    @State private var isPreparingEdit = false
    /// タップされたハッシュタグ。non-nil でタグ詳細画面を全画面提示する ⭐️
    @State private var selectedTag: String?
    /// おすすめの空の追加 / 外すの結果（non-nil でアラートを出す）⭐️
    @State private var recommendationOutcome: RecommendationManager.Outcome?
    /// 「このレシピで編集」の編集画面（全面）を出しているか。曲を止めるのに使う ⭐️ docs/design-music.md §3.8
    @State private var isRecipeEditorShown = false

    private let downloadService: ImageDownloadServiceProtocol = ImageDownloadService.shared

    // オリジナル画像が利用可能かどうか
    private var hasOriginalImages: Bool {
        post.originalImages != nil && !(post.originalImages?.isEmpty ?? true)
    }

    /// ⚠️ Xcode 27 の Swift コンパイラは、この body の修飾子チェーンを一続きの式として
    ///    型チェックしきれず「unable to type-check this expression in reasonable time」で落ちる。
    ///    そこで「中身＋ツールバー」と「アラート・ダイアログ群」の 2 つの式に割っている。
    ///    付ける相手（スクロール本体）も順序も元のままなので、見た目・ふるまいは変わらない。
    var body: some View {
        screenBody
            // PostHog の $screen_name に入れる画面名 ⭐️（一覧は ScreenTracking.swift の AppScreen）
            .trackScreen(.myPostDetail)
    }

    /// 画面の中身（画面名の記録 `.trackScreen` を外側に付けるため body から分けた）
    @ViewBuilder
    private var screenBody: some View {
        NavigationView {
            withDialogs(contentWithToolbar)
                // おすすめの空の結果アラート ⭐️（withDialogs のチェーンを伸ばさないよう、ここで 1 つだけ足す）
                .recommendationOutcomeAlert($recommendationOutcome)
        }
        .navigationViewStyle(.stack)
    }

    /// 画面の中身（スクロール本体・ツールバー・全画面カバーまで）。
    private var contentWithToolbar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // 投稿者情報 ☁️
                // InlineLoadingViewを使用して統一されたローディング表示
                if let user = viewModel.author {
                    authorSection(user: user)
                } else if viewModel.isLoadingAuthor || !viewModel.hasFinishedAuthorLoad {
                    // ⭐️ 読み込みが始まる前の一瞬も「読み込み中」にする（名無しの表示を一瞬出さない）
                    InlineLoadingView(message: "投稿者情報を読み込み中...")
                        .padding()
                } else {
                    // 取得失敗時（publicProfiles 未作成の旧アカウント等）でも著者ブロックを
                    // 消さず、プレースホルダ（灰色アイコン＋「ユーザー」）を表示する。
                    // このビューは自分のアルバムからのみ開かれるため、旧アカウントで
                    // 「今まで出ていた自分の名前が消える」回帰を防ぐのが主目的。
                    authorSection(user: nil)
                    // ⭐️ 電波などで読めなかったときは再読み込みを出す（無いもの＝not_found には出さない）
                    if viewModel.authorLoadError?.isRetryable == true {
                        LoadFailedRetryView(
                            message: "投稿者を読み込めませんでした",
                            isLoading: viewModel.isLoadingAuthor
                        ) {
                            Task { await viewModel.reloadAuthor(userId: post.userId) }
                        }
                        .padding(.horizontal)
                    }
                }

                // 画像表示（編集前後切り替え対応）
                imageSection

                // 編集前後切り替えボタン
                if hasOriginalImages {
                    toggleButton
                }

                // 編集設定表示
                if let editSettings = post.editSettings {
                    editSettingsSection(editSettings: editSettings)
                }

                // このレシピで編集（レシピ共有）⭐️
                // attachedRecipe 付き投稿（v1.7.0 以降）でのみ表示。
                // 中立レシピ・未ログイン時の非表示ゲートはコンポーネント内部で行う。
                if let recipe = post.attachedRecipe {
                    // 編集画面を出したら曲を止めるため、出した・閉じたを受け取る
                    UseRecipeButton(recipe: recipe, postId: post.id) { shown in
                        isRecipeEditorShown = shown
                    }
                }

                // 外部アプリ（写真App等）の編集情報・撮影特性表示 ⭐️ Issue #4
                if hasAnyExternalEditInfo {
                    externalEditInfoSection
                }

                // 投稿情報
                postInfoSection

                // 空の種類・時間帯・色温度
                skyInfoSection

                // ⚠️ この VStack の中身はもう 10 個ある（iOS 16 では 1 つの並びに 10 個まで）。
                //    曲のボタンを足すために、統計情報と 2 つを Group でまとめる（Group は並びの中でほどけるので見た目は同じ）
                Group {
                    // 曲を聴くボタン（曲つきの投稿だけ・いいねの行のすぐ上）⭐️ 設計は docs/design-music.md §3.8
                    // 押したときだけ鳴る。曲が無い・取り下げ済みの投稿では何も描かない
                    // タグ詳細・再編集・レシピの編集画面を全面で重ねたら止める（全面で重ねても onDisappear は呼ばれないため、ここで教える）
                    PostMusicButton(
                        musicTrackId: post.musicTrackId,
                        isOwnPost: viewModel.isOwnPost(post),
                        isCovered: selectedTag != nil || editLaunch != nil || isRecipeEditorShown
                    )

                    // 統計情報
                    statsSection
                }

                // コメントセクション
                CommentSection(
                    postId: post.id,
                    postUserId: post.userId,
                    commentViewModel: commentViewModel,
                    commentText: $commentText
                )
            }
            .padding()
        }
        .background(DesignTokens.Colors.detailBackground)
        .navigationTitle("投稿詳細")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(DesignTokens.Colors.detailBackground, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button("閉じる") {
                    dismiss()
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    // 写真に保存
                    Button {
                        showingSaveOptions = true
                    } label: {
                        Label("写真に保存", systemImage: "square.and.arrow.down")
                    }

                    // 共有
                    Button {
                        Task { await shareCurrentImage() }
                    } label: {
                        Label("共有", systemImage: "square.and.arrow.up")
                    }

                    // 私のおすすめの空に追加 / から外す（公開投稿のみ表示）⭐️
                    RecommendMenuButton(post: post, source: "gallery_detail") { outcome in
                        recommendationOutcome = outcome
                    }

                    Divider()

                    // 自分の投稿には編集・削除を、他人の投稿には通報・ブロックを表示する
                    if viewModel.isOwnPost(post) {
                        // 再編集: 元画像(originalImages)を持つ投稿のみ。
                        // 旧投稿(元画像なし)は再編集すると焼き込み済み画像を再び焼く＝二重焼きになるため非表示。
                        if hasOriginalImages {
                            // Menu はタップで即閉じるためラベル切替/.disabled は見えない。
                            // 二重起動防止は prepareReEdit() 内の guard、DL 中表示は overlay が担う。
                            Button {
                                Task { await prepareReEdit() }
                            } label: {
                                Label("編集", systemImage: "slider.horizontal.3")
                            }
                        }
                        Button(role: .destructive) {
                            showingDeleteConfirmation = true
                        } label: {
                            Label("投稿を削除", systemImage: "trash")
                        }
                    } else {
                        Button(role: .destructive) {
                            showingReportSheet = true
                        } label: {
                            Label("この投稿を通報", systemImage: "flag")
                        }

                        Button(role: .destructive) {
                            showingBlockConfirmation = true
                        } label: {
                            Label("このユーザーをブロック", systemImage: "hand.raised")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                // UI テスト（AppStoreReviewUITests）が「…」メニューを見つけるための目印。見た目と読み上げは変わらない
                .accessibilityIdentifier("PostMenuButton")
            }
        }
        .onAppear {
            Task {
                await viewModel.loadAuthor(userId: post.userId)
                await commentViewModel.fetchComments(postId: post.id)
            }
            // ⚠️ ギャラリーは一覧側で checkLikeStatus を呼んでいないため、
            //    詳細で 1 read ずつ足して ♥ と 🔖 の表示をサーバー値に合わせる（♥ は issue #145）。⭐️
            Task { await likeManager.checkLikeStatus(for: [post]) }
            Task { await favoriteManager.checkFavoriteStatus(for: [post]) }
            // 「…」メニューの「おすすめの空に追加 / から外す」の表示用（読み込み済みなら何もしない）⭐️
            Task { await RecommendationManager.shared.load() }
        }
        // 再編集: 元画像＋レシピをエディタへ。保存時は既存投稿を上書き更新する。
        // item: 方式で「画像が確実に揃ってから」EditView を構築する（stale-state 回避）。
        .fullScreenCover(item: $editLaunch) { launch in
            EditView(
                images: launch.images,
                userId: launch.post.userId, // 自分の投稿のみ編集可なので post.userId = 自分
                initialRecipe: launch.post.attachedRecipe,
                editingContext: launch.editingContext
            )
        }
        // ハッシュタグ → タグ詳細画面 ⭐️
        // この画面は NavigationView 配下ではなくシート上に載るため、
        // .navigationDestination ではなく全画面カバーで開く（UserProfileView と同じ方式）。
        .fullScreenCover(item: Binding<IdentifiableString?>(
            get: { selectedTag.map(IdentifiableString.init) },
            set: { selectedTag = $0?.id }
        )) { wrapper in
            TagDetailView(tag: wrapper.id, source: "gallery_detail", likeManager: likeManager, favoriteManager: favoriteManager)
        }
    }

    /// アラート・ダイアログ・シート・オーバーレイをまとめて付け直す。
    /// 元と同じ相手（スクロール本体）に、同じ順序で適用する。
    private func withDialogs(_ content: some View) -> some View {
        content
            // 投稿削除確認アラート
            .alert("投稿を削除", isPresented: $showingDeleteConfirmation) {
                Button("削除", role: .destructive) {
                    Task {
                        let success = await viewModel.deletePost(post)
                        if success {
                            onPostDeleted?()
                            dismiss()
                        }
                        // 失敗時は viewModel.deleteError がセットされ、下の alert で表示
                    }
                }
                Button("キャンセル", role: .cancel) {}
            } message: {
                Text("この投稿を削除しますか？この操作は取り消せません。")
            }
            // 削除失敗アラート
            .alert("削除に失敗しました", isPresented: Binding(
                get: { viewModel.deleteError != nil },
                set: { if !$0 { viewModel.deleteError = nil } }
            )) {
                Button("OK") { viewModel.deleteError = nil }
            } message: {
                Text(viewModel.deleteError ?? "")
            }
            // 通報理由選択シート
            .confirmationDialog("通報理由を選択", isPresented: $showingReportSheet) {
                ForEach(ReportReason.allCases, id: \.self) { reason in
                    Button(reason.displayName) {
                        Task {
                            // 送れたときだけ「通報しました」を出す（失敗は下の「エラー」のアラート）。
                            // ⚠️「reportError が空＝送れた」で判定しないこと（ゲストは何も送らずに空のまま抜けるため）
                            if await viewModel.submitReport(post: post, reason: reason) {
                                showingReportConfirmation = true
                            }
                        }
                    }
                }
                Button("キャンセル", role: .cancel) {}
            }
            // ブロック確認アラート
            .alert("ユーザーをブロック", isPresented: $showingBlockConfirmation) {
                Button("キャンセル", role: .cancel) {}
                Button("ブロック", role: .destructive) {
                    Task {
                        // 保存できたときだけ閉じる（失敗は下の「エラー」のアラートで出て、画面は残す）
                        if await viewModel.blockPostAuthor(post: post) {
                            dismiss()
                        }
                    }
                }
            } message: {
                // 本文はプロフィール・ホーム・そらともと同じ（C 項目 3・利用者が承認済み 2026-10-19）
                Text("この人の投稿が、ホーム・ギャラリー・そらともに表示されなくなります。お互いのフォローも外れます。ブロックしたことは相手に知らされません")
            }
            // 通報完了アラート
            .alert("通報しました", isPresented: $showingReportConfirmation) {
                Button("OK") {}
            } message: {
                Text("ご報告ありがとうございます。内容を確認いたします。")
            }
            // 通報・ブロックの失敗 ⭐️（以前は reportError を出す所が無く、失敗しても何も出なかった）
            // 見出しはプロフィールのブロックの失敗と同じ「エラー」。
            // ゲストの「ログインが必要です」は付けない（この画面の開き元はログイン後の MainTabView のギャラリーだけ）
            .alert("エラー", isPresented: Binding(
                get: { viewModel.reportError != nil },
                set: { if !$0 { viewModel.reportError = nil } }
            )) {
                Button("OK") { viewModel.reportError = nil }
            } message: {
                Text(viewModel.reportError ?? "")
            }
            // 保存オプション選択
            .confirmationDialog("保存オプション", isPresented: $showingSaveOptions) {
                Button("この画像を保存（編集済み）") {
                    Task { await saveImage(edited: true, all: false) }
                }
                if hasOriginalImages {
                    Button("この画像を保存（オリジナル）") {
                        Task { await saveImage(edited: false, all: false) }
                    }
                }
                if post.images.count > 1 {
                    Button("すべての画像を保存（編集済み）") {
                        Task { await saveImage(edited: true, all: true) }
                    }
                }
                if hasOriginalImages, (post.originalImages?.count ?? 0) > 1 {
                    Button("すべての画像を保存（オリジナル）") {
                        Task { await saveImage(edited: false, all: true) }
                    }
                }
                Button("キャンセル", role: .cancel) {}
            }
            // 保存結果アラート
            .alert(saveResultMessage ?? "", isPresented: $showingSaveResult) {
                Button("OK") { saveResultMessage = nil }
            }
            // 共有シート
            .sheet(isPresented: $showingShareSheet) {
                ImageShareSheet(images: shareImages)
                    .trackScreen(.myPostDetailShare)
            }
            // 保存中／再編集の元画像DL中オーバーレイ（G1: Menu 内ボタンの「準備中…」は見えないため）
            .overlay {
                if isSaving || isPreparingEdit {
                    ZStack {
                        Color.black.opacity(0.4)
                            .ignoresSafeArea()
                        VStack(spacing: 12) {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                .scaleEffect(1.2)
                            Text(isPreparingEdit ? "編集の準備中..." : "保存中...")
                                .font(.subheadline)
                                .foregroundColor(.white)
                        }
                        .padding(24)
                        .background(
                            RoundedRectangle(cornerRadius: 12)
                                .fill(DesignTokens.Colors.detailBackground.opacity(0.9))
                        )
                    }
                }
            }
    }

    // MARK: - Save / Share Methods

    /// 画像を写真ライブラリに保存
    private func saveImage(edited: Bool, all: Bool) async {
        isSaving = true
        defer { isSaving = false }

        do {
            let urlStrings: [String]
            if edited {
                urlStrings = all ? post.images.map(\.url) : [post.images.first?.url].compactMap { $0 }
            } else {
                let originals = post.originalImages ?? []
                urlStrings = all ? originals.map(\.url) : [originals.first?.url].compactMap { $0 }
            }

            let savedCount = try await downloadService.downloadAndSaveImages(from: urlStrings)
            saveResultMessage = savedCount == 1 ? "画像を保存しました" : "\(savedCount)枚の画像を保存しました"
            showingSaveResult = true
        } catch {
            saveResultMessage = error.userFriendlyMessage
            showingSaveResult = true
        }
    }

    /// 現在表示中の画像を共有シートで共有
    /// 再編集: 投稿を読み直し、その元画像(originalImages)を order 順に DL して、読み直した投稿の seed を付けてエディタを起動する。
    /// この画面の `post` は `let` で取り直さないので、再編集を保存した後にここから開き直すと古い値で控えを作ってしまう。
    /// それを避けるため必ず読み直す（ReEditPreparation）。
    /// 失敗・元画像なしのときはエラーを表示して起動しない。
    @MainActor
    private func prepareReEdit() async {
        guard !isPreparingEdit, hasOriginalImages else { return }
        isPreparingEdit = true
        defer { isPreparingEdit = false }

        let result = await ReEditPreparation.prepare(
            shown: post,
            fetchLatest: { await viewModel.refreshPost(postId: $0) },
            downloadOriginals: { infos in
                let urls = infos.map(\.url).filter { !$0.isEmpty }
                guard !urls.isEmpty else { return nil }
                return try await downloadService.downloadImages(from: urls)
            }
        )
        switch result {
        case let .success(payload):
            editLaunch = payload
        case let .failure(error):
            saveResultMessage = error.message
            showingSaveResult = true
        }
    }

    private func shareCurrentImage() async {
        isSaving = true
        defer { isSaving = false }

        do {
            let urlString: String
            if showingOriginalImage, let original = post.originalImages?.first {
                urlString = original.url
            } else if let first = post.images.first {
                urlString = first.url
            } else {
                saveResultMessage = "共有する画像がありません"
                showingSaveResult = true
                return
            }

            let image = try await downloadService.downloadImage(from: urlString)
            shareImages = [image]
            showingShareSheet = true
        } catch {
            saveResultMessage = error.userFriendlyMessage
            showingSaveResult = true
        }
    }

    // MARK: - Image Section

    private var imageSection: some View {
        Group {
            if showingOriginalImage, let originalImages = post.originalImages, !originalImages.isEmpty {
                // オリジナル画像を表示（複数枚はスワイプで切り替え）
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: "photo")
                            .foregroundColor(.orange)
                        Text("編集前")
                            .font(.caption)
                            .fontWeight(.semibold)
                            .foregroundColor(.orange)
                    }

                    multiImageCarousel(images: originalImages)
                }
            } else if !post.images.isEmpty {
                // 編集後の画像を表示（複数枚はスワイプで切り替え）
                VStack(alignment: .leading, spacing: 8) {
                    if hasOriginalImages {
                        HStack {
                            Image(systemName: "slider.horizontal.3")
                                .foregroundColor(.blue)
                            Text("編集後")
                                .font(.caption)
                                .fontWeight(.semibold)
                                .foregroundColor(.blue)
                        }
                    }

                    multiImageCarousel(images: post.images)
                }
            }
        }
    }

    // MARK: - Multi Image Carousel ⭐️

    // 複数画像投稿を横スワイプで閲覧可能にするカルーセル。
    // 縦長・横長が混在しても画像が切れないよう、配列内で最も縦長な
    // アスペクト比に TabView 全体の高さを合わせる。
    @ViewBuilder
    private func multiImageCarousel(images: [ImageInfo]) -> some View {
        let aspect = carouselAspectRatio(for: images)
        TabView {
            ForEach(Array(images.enumerated()), id: \.offset) { _, info in
                GalleryDetailImageView(imageInfo: info)
            }
        }
        // 1枚のときはドット非表示、複数のときだけインジケーターを出す
        .tabViewStyle(.page(indexDisplayMode: images.count > 1 ? .always : .never))
        .indexViewStyle(.page(backgroundDisplayMode: .always))
        .aspectRatio(aspect, contentMode: .fit)
    }

    /// 画像配列の中で最も縦長なアスペクト比（width / height）を返す。
    /// SwiftUI の `.aspectRatio(_:contentMode:)` は width:height の比率を取るため、
    /// 最も小さい width/height（=最も縦長）を採用すれば、どの画像も切れずに収まる。
    private func carouselAspectRatio(for images: [ImageInfo]) -> CGFloat {
        let ratios = images.compactMap { info -> CGFloat? in
            guard info.width > 0, info.height > 0 else { return nil }
            return CGFloat(info.width) / CGFloat(info.height)
        }
        return ratios.min() ?? 1.0
    }

    // MARK: - Toggle Button

    private var toggleButton: some View {
        Button(action: {
            withAnimation(.easeInOut(duration: 0.3)) {
                showingOriginalImage.toggle()
            }
        }) {
            HStack {
                Image(systemName: showingOriginalImage ? "slider.horizontal.3" : "photo")
                Text(showingOriginalImage ? "編集後を表示" : "編集前を表示")
            }
            .font(.body)
            .fontWeight(.medium)
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding()
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(
                        LinearGradient(
                            colors: showingOriginalImage ? [Color.blue, Color.blue.opacity(0.8)] : [Color.orange, Color.orange.opacity(0.8)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
            )
        }
    }

    // MARK: - External Edit Info Section ⭐️ Issue #4

    /// 投稿の画像群に1つでも外部編集情報があるか
    private var hasAnyExternalEditInfo: Bool {
        post.images.contains { $0.externalEditInfo != nil }
    }

    /// 写真Appや他社アプリ由来の編集情報・HDR/Live/Pano フラグ等を表示
    private var externalEditInfoSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "photo.badge.checkmark")
                    .foregroundColor(DesignTokens.Colors.skyBlue)
                Text("撮影・外部編集情報")
                    .font(.headline)
                    .foregroundColor(.white)
            }

            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(post.images.enumerated()), id: \.offset) { index, info in
                    if let ext = info.externalEditInfo {
                        externalEditInfoRow(index: index, info: ext)
                    }
                }

                // Apple 純正写真App編集の場合は、数値が取得不可な旨を注記
                if post.images.contains(where: {
                    $0.externalEditInfo?.formatIdentifier == "com.apple.photo"
                }) {
                    Text("※ iPhone「写真」アプリの調整値（露出 / コントラスト等）は Apple の API で公開されていないため、本アプリでは数値を取得できません。")
                        .font(.caption2)
                        .foregroundColor(.white.opacity(0.55))
                        .padding(.top, 4)
                }
            }
            .padding()
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(DesignTokens.Colors.detailCardBackground)
            )
        }
    }

    private func externalEditInfoRow(index: Int, info: ExternalEditInfo) -> some View {
        HStack(alignment: .top, spacing: 8) {
            // 複数枚の場合は何枚目かを示す
            if post.images.count > 1 {
                Text("画像\(index + 1)")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(DesignTokens.Colors.textSecondary)
                    .frame(width: 50, alignment: .leading)
            }

            VStack(alignment: .leading, spacing: 4) {
                if let badge = info.badgeLabel {
                    Label(badge, systemImage: "wand.and.stars")
                        .font(.caption.weight(.medium))
                        .foregroundColor(DesignTokens.Colors.selectionAccent)
                }
                if !info.subtypeBadges.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(info.subtypeBadges, id: \.self) { sub in
                            Text(sub)
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    Capsule()
                                        .fill(DesignTokens.Colors.skyBlue.opacity(0.25))
                                )
                                .foregroundColor(.white)
                        }
                    }
                }
                // 撮影日時の優先順位（EXIF → 写真ライブラリの作成日時）は
                // `ExternalEditInfo.resolvedCapturedAt` に一本化されている（表示側で再実装しない）。
                if let date = info.resolvedCapturedAt?.date {
                    Text("撮影: \(date.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption2)
                        .foregroundColor(.white.opacity(0.6))
                }
            }
            Spacer()
        }
    }

    // MARK: - Edit Settings Section

    private func editSettingsSection(editSettings: EditSettings) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "slider.horizontal.3")
                    .foregroundColor(DesignTokens.Colors.skyBlue)
                Text("編集設定")
                    .font(.headline)
                    .foregroundColor(.white)
            }

            VStack(alignment: .leading, spacing: 8) {
                // 適用フィルター
                if let filter = editSettings.appliedFilter {
                    editSettingRow(icon: "camera.filters", label: "フィルター", value: filter.displayName)
                }

                // 各編集パラメータ
                if let brightness = editSettings.brightness, brightness != 0 {
                    editSettingRow(icon: "sun.max", label: "明るさ", value: formatValue(brightness))
                }

                if let contrast = editSettings.contrast, contrast != 0 {
                    editSettingRow(icon: "circle.lefthalf.filled", label: "コントラスト", value: formatValue(contrast))
                }

                if let saturation = editSettings.saturation, saturation != 0 {
                    editSettingRow(icon: "drop.fill", label: "彩度", value: formatValue(saturation))
                }

                if let exposure = editSettings.exposure, exposure != 0 {
                    editSettingRow(icon: "plusminus.circle", label: "露出", value: formatValue(exposure))
                }

                if let highlight = editSettings.highlight, highlight != 0 {
                    editSettingRow(icon: "sun.max.fill", label: "ハイライト", value: formatValue(highlight))
                }

                if let shadow = editSettings.shadow, shadow != 0 {
                    editSettingRow(icon: "shadow", label: "シャドウ", value: formatValue(shadow))
                }

                if let warmth = editSettings.warmth, warmth != 0 {
                    editSettingRow(icon: "thermometer", label: "暖かみ", value: formatValue(warmth))
                }

                if let sharpness = editSettings.sharpness, sharpness != 0 {
                    editSettingRow(icon: "triangle", label: "シャープネス", value: formatValue(sharpness))
                }

                if let vignette = editSettings.vignette, vignette != 0 {
                    editSettingRow(icon: "viewfinder", label: "ビネット", value: formatValue(vignette))
                }
            }
            .padding()
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(DesignTokens.Colors.detailCardBackground)
            )
        }
    }

    private func editSettingRow(icon: String, label: String, value: String) -> some View {
        HStack {
            Image(systemName: icon)
                .frame(width: 24)
                .foregroundColor(DesignTokens.Colors.textSecondary)
            Text(label)
                .foregroundColor(.white)
            Spacer()
            Text(value)
                .foregroundColor(DesignTokens.Colors.skyBlue)
                .fontWeight(.medium)
        }
        .font(.subheadline)
    }

    private func formatValue(_ value: Float) -> String {
        let percentage = Int(value * 100)
        return percentage >= 0 ? "+\(percentage)%" : "\(percentage)%"
    }

    // MARK: - Post Info Section

    private var postInfoSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            // キャプション
            if let caption = post.caption {
                Text(caption)
                    .font(.body)
                    .foregroundColor(.white)
            }

            // ハッシュタグ（タップでタグ詳細画面へ）⭐️
            if let hashtags = post.hashtags, !hashtags.isEmpty {
                HashtagChipRow(hashtags: hashtags, style: .detail, layout: .scroll) { tag in
                    selectedTag = tag
                }
            }

            // 位置情報
            if let location = post.location {
                HStack {
                    Image(systemName: "location.fill")
                        .foregroundColor(DesignTokens.Colors.skyBlue)
                    if let city = location.city, let prefecture = location.prefecture {
                        Text("\(prefecture) \(city)")
                            .font(.body)
                            .foregroundColor(.white)
                    }
                    if let landmark = location.landmark {
                        Text("（\(landmark)）")
                            .font(.caption)
                            .foregroundColor(DesignTokens.Colors.textSecondary)
                    }
                }
            }
        }
    }

    // MARK: - Sky Info Section

    private var skyInfoSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let skyType = post.skyType {
                Label(skyType.displayName, systemImage: "cloud.fill")
                    .font(.body)
                    .foregroundColor(DesignTokens.Colors.textSecondary)
            }
            if let timeOfDay = post.timeOfDay {
                Label(timeOfDay.displayName, systemImage: "clock.fill")
                    .font(.body)
                    .foregroundColor(DesignTokens.Colors.textSecondary)
            }
            if let colorTemperature = post.colorTemperature {
                Label("\(colorTemperature)K", systemImage: "thermometer")
                    .font(.body)
                    .foregroundColor(DesignTokens.Colors.textSecondary)
            }
        }
    }

    // MARK: - Stats Section

    private var statsSection: some View {
        HStack(spacing: 24) {
            // いいね — 共通部品（触覚・弾み・数字の入れ替わりは部品の中）⭐️ PR-H
            PostLikeButton(
                isLiked: likeManager.isLiked(post.id),
                count: likeManager.likeCount(for: post),
                style: .detail,
                action: {
                    Task { await likeManager.toggleLike(post: post, source: "gallery_detail", method: .button) }
                }
            )

            Label("\(post.commentsCount)", systemImage: "bubble.right.fill")
                .font(.headline)
                .foregroundColor(DesignTokens.Colors.textSecondary)

            Spacer()

            // お気に入り（🔖）ボタン ⭐️ 件数は出さない（自分だけのプライベート保存）
            // 共通部品（触覚・弾み・読み上げのラベルは部品の中）⭐️ PR-H
            PostFavoriteButton(
                isFavorited: favoriteManager.isFavorited(post.id),
                style: .detail,
                action: {
                    Task { await favoriteManager.toggleFavorite(post: post, source: "gallery_detail") }
                }
            )
        }
    }

    // MARK: - Author Section

    /// 投稿者ヘッダー。
    /// 引数は `User` ではなく `PublicProfile`（他人の `users` は権限で読めないため）。
    /// 表示に使うのは displayName / photoURL の 2 つだけなので、公開プロフィールで足りる。
    /// nil の場合（取得失敗）は灰色アイコン＋「ユーザー」のプレースホルダになる。
    private func authorSection(user: PublicProfile?) -> some View {
        HStack(spacing: 12) {
            // プロフィール画像
            if let url = StorageImageURL.url(from: user?.photoURL) {
                KFImage(url)
                    .placeholder {
                        Circle()
                            .fill(Color.gray.opacity(0.3))
                            .overlay(
                                Image(systemName: "person.fill")
                                    .foregroundColor(.gray)
                            )
                    }
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 50, height: 50)
                    .clipShape(Circle())
            } else {
                Circle()
                    .fill(Color.gray.opacity(0.3))
                    .frame(width: 50, height: 50)
                    .overlay(
                        Image(systemName: "person.fill")
                            .foregroundColor(.gray)
                    )
            }

            // ユーザー情報 ☁️
            // PublicProfile には email 等の機密フィールドが型として存在しないため、
            // 誤って表示するリスクは構造的に発生しない（HomeView の authorSection と統一）
            VStack(alignment: .leading, spacing: 4) {
                Text(user?.displayName ?? "ユーザー")
                    .font(.headline)
                    .foregroundColor(.white)
            }

            Spacer()
        }
        .padding()
        .background(DesignTokens.Colors.detailCardBackground)
        .cornerRadius(12)
    }
}

// MARK: - Gallery Detail Image View

struct GalleryDetailImageView: View {
    let imageInfo: ImageInfo

    var body: some View {
        // フルサイズ画像を読み方（PostImageSource）で読んで表示
        if let image = KFImage.post(PostImageSource.resolve(imageInfo, prefersThumbnail: false)) {
            image
                .placeholder {
                    Rectangle()
                        .fill(Color.gray.opacity(0.3))
                        .overlay(
                            ProgressView()
                        )
                }
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(maxWidth: .infinity)
                .cornerRadius(12)
        } else {
            Rectangle()
                .fill(Color.gray.opacity(0.3))
                .frame(height: 300)
                .overlay(
                    Image(systemName: "photo")
                        .foregroundColor(.gray)
                )
                .cornerRadius(12)
        }
    }
}

struct GalleryDetailView_Previews: PreviewProvider {
    static var previews: some View {
        GalleryDetailView(post: Post(
            id: "preview",
            userId: "user1",
            images: [ImageInfo(url: "https://example.com/image.jpg", width: 100, height: 100, order: 0)],
            editSettings: EditSettings(brightness: 0.2, contrast: 0.1, saturation: -0.1, appliedFilter: .warm)
        ))
    }
}
