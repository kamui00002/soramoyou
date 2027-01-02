//
//  GalleryView.swift ☁️⭐️
//  Soramoyou
//
//  Created on 2025-01-19.
//
//  AsyncContentViewを使用してエラー/ロード状態を統一的に表示する

import Kingfisher
import SwiftUI

struct GalleryView: View {
    @StateObject private var viewModel = GalleryViewModel()
    @EnvironmentObject private var likeManager: LikeManager
    @EnvironmentObject private var favoriteManager: FavoriteManager
    @State private var selectedPost: Post?
    @State private var isSaving = false
    @State private var saveResultMessage: String?
    @State private var showingSaveResult = false
    /// 検索（全面の画面）を開いているか ⭐️ sky-gaze 8.2
    @State private var isSearchPresented = false
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private let downloadService: ImageDownloadServiceProtocol = ImageDownloadService.shared

    /// デバイス向き・サイズに応じた列数
    private var columnCount: Int {
        if horizontalSizeClass == .regular {
            5 // iPad
        } else if verticalSizeClass == .compact {
            4 // ランドスケープiPhone
        } else {
            3 // ポートレートiPhone
        }
    }

    /// 正方形グリッド用の列定義
    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 2), count: columnCount)
    }

    /// 絞り込み・色モード・ランキングの有無に応じた空状態の文言
    private var emptyStateType: EmptyStateType {
        // ランキング: 期間中にいいねが1件も無い（または公開投稿へのいいねが無い）
        if let period = viewModel.effectiveSortOrder.rankingPeriod {
            return .custom(
                icon: "trophy",
                title: "\(period.windowDescription)のランキングはまだありません",
                description: "空の写真にいいねが集まると、ここに人気の空が並びます",
                actionTitle: nil
            )
        }
        if viewModel.hasActiveFilter || viewModel.isColorMode {
            return .custom(
                icon: "line.3.horizontal.decrease.circle",
                title: "条件に合う投稿がありません",
                description: "絞り込みや色の条件を変えてみてください",
                actionTitle: nil
            )
        }
        return .custom(
            icon: "photo.on.rectangle.angled",
            title: "まだ投稿がありません",
            description: "みんなの空の写真がここに表示されます",
            actionTitle: nil
        )
    }

    /// ViewModelの状態をLoadableStateとして取得
    /// PaginatedPostsViewModelの共通プロパティを活用
    private var galleryState: LoadableState<[Post]> {
        viewModel.loadableState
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

                VStack(spacing: 0) {
                    // 探索ヘッダー（絞り込み・並び替え・色で探す・シャッフル・レイアウト切替）
                    // ローディング/空状態でも操作できるよう AsyncContentView の外に置く
                    GalleryExploreHeader(viewModel: viewModel)

                    // AsyncContentViewで状態に応じた表示を統一 ⭐️
                    AsyncContentView(
                        state: galleryState,
                        loadingType: .initial,
                        emptyCheck: { $0.isEmpty },
                        emptyStateType: emptyStateType,
                        onRetry: {
                            await viewModel.refresh()
                        },
                        content: { _ in
                            // グリッド／モザイク表示（viewModel.postsを直接使用してページネーション対応）
                            galleryContent
                        }
                    )

                    // 画面下部に固定表示されるバナー広告
                    BannerAdContainer()
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    GradientTitleView(title: "ギャラリー", fontSize: 20)
                }
                // 検索を開く虫めがね（検索はタブからここへ移した）⭐️ sky-gaze 8.2
                ToolbarItem(placement: .navigationBarTrailing) {
                    searchButton
                }
            }
            .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
            .refreshable {
                await viewModel.refresh()
            }
            .onAppear {
                Task {
                    await viewModel.fetchPosts()
                }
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
            .sheet(item: $selectedPost) { post in
                GalleryDetailView(post: post) {
                    // 削除後にローカルの一覧から除去（ViewModel経由でカプセル化）
                    viewModel.removePost(postId: post.id)
                }
                .environmentObject(likeManager)
                .environmentObject(favoriteManager)
            }
            // 保存結果アラート
            .alert(saveResultMessage ?? "", isPresented: $showingSaveResult) {
                Button("OK") { saveResultMessage = nil }
            }
            // 保存中オーバーレイ
            .overlay {
                if isSaving {
                    ZStack {
                        Color.black.opacity(0.4)
                            .ignoresSafeArea()
                        VStack(spacing: 12) {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                .scaleEffect(1.2)
                            Text("保存中...")
                                .font(.subheadline)
                                .foregroundColor(.white)
                        }
                        .padding(24)
                        .background(
                            RoundedRectangle(cornerRadius: 12)
                                .fill(Color(UIColor.systemBackground).opacity(0.9))
                        )
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
        // 検索の全面の画面（要件 2.1・2.2）⭐️ sky-gaze 8.2
        // ツールバーのボタンの側に付けると、検索の中のいいねでこの body が回ってツールバーの中身が作り直されたとき、
        // 古い iOS（16〜18）で勝手に閉じたり環境の物が届かなかったりしないかを手元で確かめられない。そこで、ふつうのビューの木から出す。
        // 投稿の詳細の `.sheet(item:)` は中の ZStack に付いているので、同じビューに 2 つ重ねないよう、いちばん外に付ける。
        .fullScreenCover(isPresented: $isSearchPresented) {
            SearchView(onClose: { isSearchPresented = false })
                // 画面名 search（全面の画面なので、親.シート名ではなく自分の名前。camera と同じ扱い）
                .trackScreen(.search)
                .environmentObject(likeManager)
                .environmentObject(favoriteManager)
                // 検索にはタブバーが無い。タブの側が流した空きが全面の画面にも引き継がれ、広告が浮くのを防ぐ
                .environment(\.floatingTabBarInset, 0)
        }
    }

    // MARK: - 検索を開く ⭐️ sky-gaze 8.2

    /// ギャラリーの右上の虫めがね（押すと、検索を全面の画面で開く。要件 2.1・2.2）
    private var searchButton: some View {
        Button {
            openSearch()
        } label: {
            Image(systemName: "magnifyingglass")
                // 絵の大きさのままだと押せる所が小さいので、44pt 四方まで広げる
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("検索")
        .accessibilityIdentifier("Gallery.searchButton")
    }

    /// 検索を開く（要件 2.1・2.2）
    ///
    /// 画面名 search の記録は、開いた画面の `.trackScreen(.search)` が行う ⭐️（要件 2.4。旧: ここで logScreen("検索")）。
    /// ScreenTracker は「今の画面が変わったときだけ」記録するので、onAppear が重なっても 1 回のまま。
    /// 開く動きの間に続けて押されても 2 回開かないよう、開いていれば何もしない。
    private func openSearch() {
        guard !isSearchPresented else { return }
        isSearchPresented = true
    }

    // MARK: - Save Method

    private func savePostImage(post: Post) async {
        isSaving = true
        defer { isSaving = false }

        do {
            guard let urlString = post.images.first?.url else {
                saveResultMessage = "保存する画像がありません"
                showingSaveResult = true
                return
            }
            let image = try await downloadService.downloadImage(from: urlString)
            try await downloadService.saveToPhotoLibrary(image)
            saveResultMessage = "画像を保存しました"
            showingSaveResult = true
        } catch {
            saveResultMessage = error.userFriendlyMessage
            showingSaveResult = true
        }
    }

    // MARK: - Gallery Content（グリッド／モザイク切替）

    @ViewBuilder
    private var galleryContent: some View {
        ScrollView {
            // ランキング表示中は「何で順位を付けているか」を先頭で伝える
            if let period = viewModel.effectiveSortOrder.rankingPeriod {
                rankingCaption(period: period)
            }

            // ランキング中は表彰台＋縦リストの専用レイアウト（グリッド/モザイク切替は使わない）⭐️
            if viewModel.isRankingMode {
                rankingList
            } else {
                switch viewModel.layoutMode {
                case .grid:
                    gridLayout
                case .mosaic:
                    mosaicLayout
                }
            }

            // 追加読み込み中のインジケーター
            if viewModel.isLoadingMore {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    .padding()
            }

            // これ以上投稿がない場合
            if !viewModel.hasMorePosts, !viewModel.posts.isEmpty {
                Text(viewModel.isRankingMode ? "ランキングは上位\(RankingService.rankingLimit)件までです" : "すべての投稿を表示しました")
                    .font(.caption)
                    .foregroundColor(DesignTokens.Colors.textTertiary)
                    .padding()
            }
        }
    }

    /// ランキングの集計方法の説明（一覧の先頭に出す）
    private func rankingCaption(period: RankingPeriod) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "trophy.fill")
                .font(.caption)
            Text("\(period.windowDescription)に集まったいいねの数で順位を付けています")
                .font(.caption)
        }
        .foregroundColor(DesignTokens.Colors.textSecondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, DesignTokens.Spacing.md)
        .padding(.vertical, DesignTokens.Spacing.xs)
    }

    /// ランキング表示（1〜3 件目の表彰台 ＋ 4 件目以降の縦リスト）⭐️
    ///
    /// `selectedPost` と `savePostImage` はこの View の private なので、
    /// 部品にはクロージャで渡す（RecommendedSkiesSection の onSelect と同じ形）。
    /// ページネーション用の onAppear は付けない。ランキングは上位 30 件の一括取得で
    /// `hasMorePosts == false`・`loadMorePosts` も即 return するため、付けても何も起きない。
    private var rankingList: some View {
        RankingListView(
            entries: viewModel.rankingDisplayEntries,
            authorsByUserId: viewModel.authorsByUserId,
            onSelect: { post in
                selectedPost = post
            },
            onSave: { post in
                Task { await savePostImage(post: post) }
            }
        )
    }

    /// 正方形グリッド表示（従来）
    private var gridLayout: some View {
        LazyVGrid(columns: columns, spacing: 2) {
            ForEach(viewModel.posts) { post in
                galleryCell(post: post) {
                    GalleryGridItem(post: post)
                }
            }
        }
    }

    /// モザイク（Pinterest 風）表示
    /// ページネーションは各セル（galleryCell）の onAppear が担うため、
    /// MasonryVGrid 側の onItemAppear は使わない。
    private var mosaicLayout: some View {
        MasonryVGrid(
            items: viewModel.posts,
            columns: columnCount,
            spacing: 4,
            aspectRatio: { $0.thumbnailAspectRatio },
            content: { post in
                galleryCell(post: post) {
                    GalleryMosaicItem(post: post)
                }
            }
        )
        .padding(.horizontal, 4)
    }

    /// グリッド／モザイク共通のセル（タップで詳細・長押しで保存・ページネーション）
    private func galleryCell(post: Post, @ViewBuilder label: () -> some View) -> some View {
        Button {
            selectedPost = post
        } label: {
            label()
        }
        .buttonStyle(CardButtonStyle())
        .contextMenu {
            Button {
                Task { await savePostImage(post: post) }
            } label: {
                Label("写真に保存", systemImage: "square.and.arrow.down")
            }
        }
        .onAppear {
            // ページネーション: 最後の投稿が表示されたら次のページを読み込む
            if post.id == viewModel.posts.last?.id {
                Task {
                    await viewModel.loadMorePosts()
                }
            }
        }
    }
}

// MARK: - Gallery Grid Item

struct GalleryGridItem: View {
    let post: Post

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottomLeading) {
                // サムネイル画像
                if let firstImage = post.images.first {
                    // サムネイル（無ければ本体）を読み方（PostImageSource）で読む
                    if let image = KFImage.post(PostImageSource.resolve(firstImage, prefersThumbnail: true)) {
                        image
                            .placeholder {
                                Rectangle()
                                    .fill(Color.gray.opacity(0.3))
                                    .overlay(
                                        ProgressView()
                                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                    )
                            }
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: geometry.size.width, height: geometry.size.width)
                            .clipped()
                    }
                } else {
                    Rectangle()
                        .fill(Color.gray.opacity(0.3))
                        .overlay(
                            Image(systemName: "photo")
                                .foregroundColor(.gray)
                        )
                }

                // 複数画像インジケーター
                if post.images.count > 1 {
                    Image(systemName: "square.stack.fill")
                        .font(.caption)
                        .foregroundColor(.white)
                        .shadow(color: .black.opacity(0.5), radius: 2, x: 0, y: 1)
                        .padding(6)
                }

                // 編集設定があることを示すインジケーター
                if post.editSettings != nil {
                    HStack {
                        Spacer()
                        Image(systemName: "slider.horizontal.3")
                            .font(.caption)
                            .foregroundColor(.white)
                            .shadow(color: .black.opacity(0.5), radius: 2, x: 0, y: 1)
                            .padding(6)
                    }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.width)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

// MARK: - Gallery Mosaic Item

/// モザイク（masonry）表示用のセル。写真の縦横比を保ったまま表示する。
struct GalleryMosaicItem: View {
    let post: Post

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            // サムネイル画像（比率を保って角丸フレームいっぱいに敷く）
            if let firstImage = post.images.first,
               let image = KFImage.post(PostImageSource.resolve(firstImage, prefersThumbnail: true))
            {
                image
                    .placeholder {
                        Rectangle()
                            .fill(Color.gray.opacity(0.3))
                            .overlay(
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
                            )
                    }
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
            } else {
                Rectangle()
                    .fill(Color.gray.opacity(0.3))
                    .overlay(
                        Image(systemName: "photo")
                            .foregroundColor(.gray)
                    )
            }

            // 複数画像インジケーター
            if post.images.count > 1 {
                Image(systemName: "square.stack.fill")
                    .font(.caption)
                    .foregroundColor(.white)
                    .shadow(color: .black.opacity(0.5), radius: 2, x: 0, y: 1)
                    .padding(6)
            }

            // 編集設定があることを示すインジケーター
            if post.editSettings != nil {
                HStack {
                    Spacer()
                    Image(systemName: "slider.horizontal.3")
                        .font(.caption)
                        .foregroundColor(.white)
                        .shadow(color: .black.opacity(0.5), radius: 2, x: 0, y: 1)
                        .padding(6)
                }
            }
        }
        // 写真の縦横比でセルの高さが決まる（列幅は MasonryVGrid が均等配分）
        .aspectRatio(post.thumbnailAspectRatio, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

// MARK: - Post + サムネイル縦横比

extension Post {
    /// 先頭画像の縦横比（幅÷高さ）。モザイク表示のセル高さ算出に使う。
    ///
    /// 極端なパノラマ・縦長でレイアウトが崩れないよう、表示上の比率を 0.6〜1.7 に丸める。
    /// 寸法が欠落・不正な旧投稿は 1.0（正方形）にフォールバックする。
    var thumbnailAspectRatio: CGFloat {
        guard let first = images.first, first.width > 0, first.height > 0 else {
            return 1.0
        }
        let ratio = CGFloat(first.width) / CGFloat(first.height)
        return min(max(ratio, 0.6), 1.7)
    }
}

struct GalleryView_Previews: PreviewProvider {
    static var previews: some View {
        GalleryView()
    }
}
