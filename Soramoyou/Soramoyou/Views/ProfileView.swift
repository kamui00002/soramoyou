//
//  ProfileView.swift
//  Soramoyou
//
//  Created on 2025-12-06.
//

import Kingfisher
import SwiftUI

struct ProfileView: View {
    let userId: String?

    @StateObject private var viewModel: ProfileViewModel
    @EnvironmentObject private var likeManager: LikeManager
    @EnvironmentObject private var favoriteManager: FavoriteManager
    @State private var selectedPost: Post?
    @State private var showingEditProfile = false
    @State private var showingEditTools = false
    @State private var showingSettings = false
    @State private var showingZukan = false
    @State private var showingCalendarDiary = false
    @State private var displayMode: DisplayMode = .grid
    @State private var postToDelete: Post?
    @State private var showDeleteConfirmation = false
    @State private var isSaving = false
    @State private var saveResultMessage: String?
    @State private var showingSaveResult = false
    /// 引っ張って更新のたびに +1 する。おすすめの空の欄はこれが変わると取り直す ⭐️
    @State private var recommendationRefreshToken = 0
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private let downloadService: ImageDownloadServiceProtocol = ImageDownloadService.shared

    /// デバイス向き・サイズに応じてグリッド列数を決定
    private var gridColumnCount: Int {
        if horizontalSizeClass == .regular { return 5 } // iPad
        if verticalSizeClass == .compact { return 4 } // ランドスケープiPhone
        return 3 // ポートレートiPhone
    }

    enum DisplayMode {
        case grid
        case list
    }

    init(userId: String? = nil) {
        self.userId = userId
        _viewModel = StateObject(wrappedValue: ProfileViewModel(userId: userId))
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
                    ZStack {
                        if viewModel.isLoading, viewModel.user == nil {
                            // 初回読み込み中 ☁️
                            LoadingStateView(type: .initial)
                        } else if let user = viewModel.user {
                            // プロフィール表示
                            profileContent(user: user)
                        } else {
                            // ユーザー情報が取得できない場合 - リトライを促す
                            VStack(spacing: DesignTokens.Spacing.md) {
                                Image(systemName: "person.circle")
                                    .font(.system(size: 60))
                                    .foregroundColor(DesignTokens.Colors.textTertiary)
                                Text("プロフィールを読み込み中...")
                                    .font(.headline)
                                    .foregroundColor(DesignTokens.Colors.textSecondary)
                                Button("再読み込み") {
                                    Task {
                                        await viewModel.loadProfile()
                                        await viewModel.loadUserPosts()
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                            }
                        }
                    }

                    // 画面下部に固定表示されるバナー広告
                    BannerAdContainer()
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    GradientTitleView(title: "プロフィール", fontSize: 20)
                }
            }
            .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    if viewModel.isOwnProfile {
                        Menu {
                            Button(action: {
                                showingEditProfile = true
                            }) {
                                Label("プロフィール編集", systemImage: "pencil")
                            }

                            Button(action: {
                                showingEditTools = true
                            }) {
                                Label("編集ツールの並び替え", systemImage: "arrow.up.arrow.down")
                            }

                            Button(action: {
                                showingSettings = true
                            }) {
                                Label("設定", systemImage: "gearshape")
                            }

                            Divider()

                            Button(action: {
                                // 表示モード切り替え
                                displayMode = displayMode == .grid ? .list : .grid
                            }) {
                                Label(
                                    displayMode == .grid ? "リスト表示" : "グリッド表示",
                                    systemImage: displayMode == .grid ? "list.bullet" : "square.grid.2x2"
                                )
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .foregroundColor(.white)
                        }
                        // UI テスト（AppStoreReviewUITests）が自分のプロフィールの「…」メニュー（設定の入口）を
                        // 見つけるための目印。見た目と読み上げは変わらない
                        .accessibilityIdentifier("ProfileMenuButton")
                    } else {
                        // 他ユーザーのプロフィールの場合、表示モード切り替えのみ
                        Menu {
                            Button(action: {
                                displayMode = displayMode == .grid ? .list : .grid
                            }) {
                                Label(
                                    displayMode == .grid ? "リスト表示" : "グリッド表示",
                                    systemImage: displayMode == .grid ? "list.bullet" : "square.grid.2x2"
                                )
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .foregroundColor(.white)
                        }
                    }
                }
            }
            .task {
                // .taskを使用してビューのライフサイクルに紐づけた非同期処理 ☁️
                // Auth状態が復元されていない場合にuserIdを再取得
                // refreshUserIdIfNeeded が true を返した場合は内部でロード済みのため二重実行しない
                let alreadyLoaded = await viewModel.refreshUserIdIfNeeded()
                if !alreadyLoaded {
                    await viewModel.loadProfile()
                    await viewModel.loadUserPosts()
                }
                await likeManager.checkLikeStatus(for: viewModel.userPosts)
                await favoriteManager.checkFavoriteStatus(for: viewModel.userPosts)
            }
            .refreshable {
                recommendationRefreshToken += 1
                await viewModel.loadProfile()
                await viewModel.loadUserPosts()
                await likeManager.checkLikeStatus(for: viewModel.userPosts)
                await favoriteManager.checkFavoriteStatus(for: viewModel.userPosts)
            }
            // ⚠️ viewModel を共有するシート（プロフィール編集 ProfileEditView・編集装備 EditToolsSettingsView）は、
            //    同じ errorMessage に自分のアラートを付けている。シートを出している間に親の画面もアラートを
            //    出そうとすると、2 つの画面が同時にアラートを出そうとしてクラッシュする
            //    （NSInternalInconsistencyException「A view controller not containing an alert controller…」・1.10.1〜）。
            //    シートを出している間のエラーはシート側のアラートに任せる。
            //    viewModel を共有するシートを増やしたら、ここの条件にも足すこと。
            .alert("エラー", isPresented: Binding(
                get: { viewModel.errorMessage != nil && !showingEditProfile && !showingEditTools },
                set: { isPresented in
                    if !isPresented {
                        viewModel.errorMessage = nil
                    }
                }
            )) {
                Button("OK") {
                    viewModel.errorMessage = nil
                }
            } message: {
                if let errorMessage = viewModel.errorMessage {
                    Text(errorMessage)
                }
            }
            // 投稿削除確認アラート
            .alert("投稿を削除", isPresented: $showDeleteConfirmation) {
                Button("削除", role: .destructive) {
                    if let post = postToDelete {
                        Task { await viewModel.deletePost(post) }
                    }
                    postToDelete = nil
                }
                Button("キャンセル", role: .cancel) {
                    postToDelete = nil
                }
            } message: {
                Text("この投稿を削除しますか？この操作は取り消せません。")
            }
            // 下へスワイプして閉じた場合はキャンセルボタンを通らないので、閉じたときにも
            // プロフィール編集の入力を保存済みの値に戻す（次に開いたとき入力途中の値が残らないように）。
            .sheet(isPresented: $showingEditProfile, onDismiss: {
                viewModel.resetProfileEdit()
            }) {
                if viewModel.isOwnProfile {
                    ProfileEditView(viewModel: viewModel)
                }
            }
            .sheet(isPresented: $showingEditTools) {
                if viewModel.isOwnProfile {
                    EditToolsSettingsView(viewModel: viewModel)
                }
            }
            .sheet(isPresented: $showingSettings) {
                SettingsView()
            }
            .sheet(isPresented: $showingZukan) {
                if let uid = viewModel.user?.id {
                    SkyZukanView(userId: uid)
                }
            }
            .sheet(isPresented: $showingCalendarDiary) {
                if let uid = viewModel.user?.id {
                    SkyCalendarDiaryView(userId: uid)
                        .environmentObject(likeManager)
                        .environmentObject(favoriteManager)
                }
            }
            .sheet(item: $selectedPost) { post in
                PostDetailView(post: post)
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
    }

    // MARK: - Save Method

    private func savePostImage(post: Post) async {
        isSaving = true
        defer { isSaving = false }

        do {
            guard let imageInfo = post.images.first else {
                saveResultMessage = "保存する画像がありません"
                showingSaveResult = true
                return
            }
            // 公開以外は Storage のパスで読む（URL 側の C-2）
            let image = try await downloadService.downloadImage(from: PostImageSource.resolve(imageInfo, prefersThumbnail: false))
            try await downloadService.saveToPhotoLibrary(image)
            saveResultMessage = "画像を保存しました"
            showingSaveResult = true
        } catch {
            saveResultMessage = error.userFriendlyMessage
            showingSaveResult = true
        }
    }

    // MARK: - Profile Content

    private func profileContent(user: User) -> some View {
        ScrollView {
            VStack(spacing: 24) {
                // プロフィール情報セクション
                profileInfoSection(user: user)

                Divider()
                    .background(.white.opacity(0.3))

                // 投稿一覧セクション
                postsSection
            }
            .padding()
        }
    }

    // MARK: - Profile Info Section ☁️

    private func profileInfoSection(user: User) -> some View {
        VStack(spacing: DesignTokens.Spacing.md) {
            // プロフィール画像
            profileImageView(photoURL: user.photoURL)
                // UI テスト（AppStoreReviewUITests）がアイコンの表示を確かめるための目印。
                // 中身は写真か仮の絵のどちらか 1 枚の画像なので、その画像に付く。見た目と読み上げは変わらない
                .accessibilityIdentifier("profileImage")

            // 表示名
            if let displayName = user.displayName {
                Text(displayName)
                    .font(.title2)
                    .fontWeight(.bold)
                    .foregroundColor(DesignTokens.Colors.textPrimary)
                    .shadow(DesignTokens.Shadow.text)
            } else {
                Text("ユーザー")
                    .font(.title2)
                    .fontWeight(.bold)
                    .foregroundColor(DesignTokens.Colors.textSecondary)
            }

            // 自己紹介（空文字＝自己紹介を消した状態なので出さない）
            if let bio = user.bio, !bio.isEmpty {
                Text(bio)
                    .font(.body)
                    .foregroundColor(DesignTokens.Colors.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
            }

            // 統計情報
            statsSection(user: user)

            // 私のおすすめの空（最大3枚・他の人にも表示される）⭐️
            // 読み込み・追従は部品の中で行う（このビューの修飾子チェーンを伸ばさないため）
            if viewModel.isOwnProfile {
                OwnRecommendedSkiesSection(
                    ownerId: user.id,
                    refreshToken: recommendationRefreshToken
                ) { post in
                    selectedPost = post
                }
            }

            // 空コレクション図鑑への導線（柱2）⭐️
            Button {
                showingZukan = true
            } label: {
                HStack {
                    Image(systemName: "books.vertical.fill")
                    Text("空図鑑を見る")
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption)
                }
                .font(.subheadline.weight(.semibold))
                .foregroundColor(DesignTokens.Colors.textPrimary)
                .padding(DesignTokens.Spacing.md)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: DesignTokens.Radius.xl)
                        .fill(.ultraThinMaterial)
                )
            }

            // 「反応してくれた人」への導線 ⭐️
            // 自分の空に届いた反応を見せ、そのままフォローへ進めるための入口。
            // ⚠️ 一覧は「最近の投稿（最大30件）への反応」なので、文言もそれに合わせている。
            NavigationLink {
                ReactedUsersView(ownUserId: user.id, likeManager: likeManager, favoriteManager: favoriteManager)
            } label: {
                HStack {
                    Image(systemName: "heart.text.square")
                    Text("反応してくれた人を見る")
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption)
                }
                .font(.subheadline.weight(.semibold))
                .foregroundColor(DesignTokens.Colors.textPrimary)
                .padding(DesignTokens.Spacing.md)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: DesignTokens.Radius.xl)
                        .fill(.ultraThinMaterial)
                )
            }
            .buttonStyle(.plain)

            // 「私のお気に入りの空」への導線 ⭐️
            // 🔖 を付けた空だけが並ぶ、自分だけのアルバム。
            // push 遷移なので EnvironmentObject は継承される（再注入は不要）。
            NavigationLink {
                FavoritesView(ownUserId: user.id)
            } label: {
                HStack {
                    Image(systemName: "bookmark")
                    Text("私のお気に入りの空")
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption)
                }
                .font(.subheadline.weight(.semibold))
                .foregroundColor(DesignTokens.Colors.textPrimary)
                .padding(DesignTokens.Spacing.md)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: DesignTokens.Radius.xl)
                        .fill(.ultraThinMaterial)
                )
            }
            .buttonStyle(.plain)

            // 空カレンダー日記への導線 ⭐️
            Button {
                showingCalendarDiary = true
            } label: {
                HStack {
                    Image(systemName: "calendar")
                    Text("空カレンダーを見る")
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption)
                }
                .font(.subheadline.weight(.semibold))
                .foregroundColor(DesignTokens.Colors.textPrimary)
                .padding(DesignTokens.Spacing.md)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: DesignTokens.Radius.xl)
                        .fill(.ultraThinMaterial)
                )
            }

            // 空写真の自動アルバムへの導線 ⭐️（Kiro sky-photo-auto-album・2026-12-18 の画面の直し④・利用者が選んだ）
            // 入口が設定の 3 つ目の区画だけで見つけにくかったので、ほかの導線と同じ見た目でここにも置く（設定の入口も残す）。
            // 文言と印は SkyAlbumCopy からだけ読む（本機能の決まり）。行き先の画面の init は係に触らない
            // （NavigationLink は行き先の init を描画のたびに呼ぶので、プロフィールを描いただけで本番の係を作らないため）
            NavigationLink {
                // プロフィールはタブの中なので、下にタブの帯が重なる
                SkyAlbumHomeView(isUnderTabBar: true)
            } label: {
                HStack {
                    Image(systemName: SkyAlbumCopy.symbol(.settingsSection))
                    Text(SkyAlbumCopy.text(.featureName))
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption)
                }
                .font(.subheadline.weight(.semibold))
                .foregroundColor(DesignTokens.Colors.textPrimary)
                .padding(DesignTokens.Spacing.md)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: DesignTokens.Radius.xl)
                        .fill(.ultraThinMaterial)
                )
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Profile Image View ☁️

    private func profileImageView(photoURL: String?) -> some View {
        Group {
            if let photoURL, let url = URL(string: photoURL) {
                KFImage(url)
                    .placeholder {
                        Image(systemName: "person.circle.fill")
                            .font(.system(size: 100))
                            .foregroundColor(DesignTokens.Colors.textTertiary)
                    }
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 100, height: 100)
                    .clipShape(Circle())
                    .overlay(
                        Circle()
                            .stroke(DesignTokens.Colors.glassBorderSecondary, lineWidth: 2)
                    )
                    .shadow(DesignTokens.Shadow.medium)
            } else {
                Image(systemName: "person.circle.fill")
                    .font(.system(size: 100))
                    .foregroundColor(DesignTokens.Colors.textTertiary)
            }
        }
    }

    // MARK: - Stats Section ☁️

    private func statsSection(user: User) -> some View {
        HStack(spacing: 0) {
            // 投稿数
            statItem(value: user.postsCount, label: "投稿", icon: "photo.on.rectangle")

            // 区切り線
            Rectangle()
                .fill(DesignTokens.Colors.glassBorderSecondary)
                .frame(width: 1, height: 40)

            // フォロワー数（タップでフォロワー一覧へ ⭐️ PR-5）
            NavigationLink {
                FollowListView(
                    listType: .followers,
                    targetUserId: user.id,
                    ownUserId: user.id,
                    likeManager: likeManager,
                    favoriteManager: favoriteManager
                )
            } label: {
                statItem(value: user.followersCount, label: "フォロワー", icon: "person.2")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("フォロワー一覧を開く")

            // 区切り線
            Rectangle()
                .fill(DesignTokens.Colors.glassBorderSecondary)
                .frame(width: 1, height: 40)

            // フォロー数（タップでフォロー中一覧へ ⭐️ PR-5）
            NavigationLink {
                FollowListView(
                    listType: .following,
                    targetUserId: user.id,
                    ownUserId: user.id,
                    likeManager: likeManager,
                    favoriteManager: favoriteManager
                )
            } label: {
                statItem(value: user.followingCount, label: "フォロー中", icon: "heart")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("フォロー中一覧を開く")
        }
        .padding(.vertical, DesignTokens.Spacing.md)
        .frame(maxWidth: .infinity)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: DesignTokens.Radius.xl)
                    .fill(.ultraThinMaterial)

                RoundedRectangle(cornerRadius: DesignTokens.Radius.xl)
                    .stroke(
                        LinearGradient(
                            colors: [
                                DesignTokens.Colors.glassBorderAccentStart,
                                DesignTokens.Colors.glassBorderAccentEnd,
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            }
        )
        .shadow(DesignTokens.Shadow.card)
    }

    private func statItem(value: Int, label: String, icon: String) -> some View {
        VStack(spacing: DesignTokens.Spacing.xs) {
            Text("\(value)")
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundColor(DesignTokens.Colors.textPrimary)

            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10))
                Text(label)
                    // Dynamic Type 対応: .caption2 はユーザーの文字サイズ設定に追従
                    .font(.system(.caption2, design: .rounded, weight: .medium))
            }
            .foregroundColor(DesignTokens.Colors.textSecondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Posts Section ☁️

    private var postsSection: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
            // セクションヘッダー
            HStack {
                Text("投稿")
                    .font(.headline)
                    .foregroundColor(DesignTokens.Colors.textPrimary)

                Spacer()

                if viewModel.isLoadingPosts || viewModel.isLoadingMorePosts {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        .scaleEffect(0.8)
                }
            }

            // 投稿一覧
            if viewModel.userPosts.isEmpty {
                emptyPostsView
            } else {
                postsContentView
            }
        }
    }

    /// 投稿がない場合のEmpty State ☁️
    private var emptyPostsView: some View {
        EmptyStateView(
            type: viewModel.isOwnProfile ? .userPosts : .custom(
                icon: "photo.on.rectangle",
                title: "投稿がありません",
                description: "このユーザーはまだ投稿していません",
                actionTitle: nil
            )
        )
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
    }

    /// 最後の投稿が画面に出たら、続きの投稿を読み込む ⭐️
    ///
    /// 追加した投稿のいいね・お気に入り状態も確認する（初回読み込みと同じ扱いにしないと、
    /// 51 件目以降だけハートが常に空で表示される）。
    private func loadMorePostsIfLast(_ post: Post) {
        guard post.id == viewModel.userPosts.last?.id, viewModel.hasMorePosts else { return }
        Task {
            let added = await viewModel.loadMoreUserPosts()
            guard !added.isEmpty else { return }
            await likeManager.checkLikeStatus(for: added)
            await favoriteManager.checkFavoriteStatus(for: added)
        }
    }

    private var postsContentView: some View {
        Group {
            if displayMode == .grid {
                // グリッド表示
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: gridColumnCount), spacing: 8) {
                    ForEach(viewModel.userPosts) { post in
                        Button {
                            selectedPost = post
                        } label: {
                            PostGridItem(post: post)
                        }
                        .buttonStyle(CardButtonStyle())
                        .onAppear { loadMorePostsIfLast(post) }
                        .contextMenu {
                            Button {
                                Task { await savePostImage(post: post) }
                            } label: {
                                Label("写真に保存", systemImage: "square.and.arrow.down")
                            }
                            if viewModel.isOwnProfile {
                                Divider()
                                Button(role: .destructive) {
                                    postToDelete = post
                                    showDeleteConfirmation = true
                                } label: {
                                    Label("投稿を削除", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            } else {
                // リスト表示
                LazyVStack(spacing: 16) {
                    ForEach(viewModel.userPosts) { post in
                        PostCard(
                            post: post,
                            isLiked: likeManager.isLiked(post.id),
                            likeCount: likeManager.likeCount(for: post),
                            isFavorited: favoriteManager.isFavorited(post.id),
                            onLikeTapped: {
                                Task { await likeManager.toggleLike(post: post, source: "profile_list", method: .button) }
                            },
                            onFavoriteTapped: {
                                Task { await favoriteManager.toggleFavorite(post: post, source: "profile_list") }
                            },
                            onCardTapped: {
                                selectedPost = post
                            },
                            shareSource: "profile_list"
                        )
                        .onAppear { loadMorePostsIfLast(post) }
                        .contextMenu {
                            Button {
                                Task { await savePostImage(post: post) }
                            } label: {
                                Label("写真に保存", systemImage: "square.and.arrow.down")
                            }
                            if viewModel.isOwnProfile {
                                Divider()
                                Button(role: .destructive) {
                                    postToDelete = post
                                    showDeleteConfirmation = true
                                } label: {
                                    Label("投稿を削除", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Post Grid Item

struct PostGridItem: View {
    let post: Post

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Group {
                // 1 枚目の本体を表示（公開は URL、公開以外は Storage のパスで読む。判定は PostImageSource）
                if let firstImage = post.images.first, let image = KFImage.post(PostImageSource.resolve(firstImage, prefersThumbnail: false)) {
                    image
                        .placeholder {
                            Rectangle()
                                .fill(DesignTokens.Colors.glassTertiary)
                                .overlay(
                                    ProgressView()
                                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                )
                                .shimmer()
                        }
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(height: 120)
                        .clipped()
                } else {
                    Rectangle()
                        .fill(DesignTokens.Colors.glassTertiary)
                        .frame(height: 120)
                        .overlay(
                            Image(systemName: "photo")
                                .font(.system(size: 24))
                                .foregroundColor(DesignTokens.Colors.textTertiary)
                        )
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.md))
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.Radius.md)
                    .stroke(DesignTokens.Colors.glassBorderSecondary, lineWidth: 0.5)
            )

            // 複数画像インジケーター
            if post.images.count > 1 {
                Image(systemName: "square.on.square")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(6)
                    .background(
                        Circle()
                            .fill(Color.black.opacity(0.5))
                    )
                    .padding(6)
            }
        }
        .shadow(DesignTokens.Shadow.soft)
        // タップアニメーションはButtonStyle側で制御（DragGestureはScrollViewとの競合を回避）
        .contentShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.md))
    }
}

struct ProfileView_Previews: PreviewProvider {
    static var previews: some View {
        ProfileView()
    }
}
