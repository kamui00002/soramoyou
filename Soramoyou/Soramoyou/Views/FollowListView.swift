//
//  FollowListView.swift
//  Soramoyou
//
//  フォロワー / フォロー中一覧画面 ⭐️ Issue #2（PR-5）
//
//  プロフィールのカウンタ（フォロワー / フォロー中）タップで push 遷移して開く。
//  行 = アバター + 表示名 + bio。行タップで UserProfileView へ。
//  「自分のフォロワー一覧」でのみ、確認ダイアログ付きの削除ボタンを出す。
//
//  ⚠️ この画面は必ず NavigationView の中で push される前提
//     （ProfileView / UserProfileView の呼び出し元はいずれも NavigationView 内）。
//

import SwiftUI

struct FollowListView: View {
    // MARK: - Properties

    @StateObject private var viewModel: FollowListViewModel

    /// 削除確認ダイアログの対象（nil なら非表示）
    @State private var removalCandidate: Follow?

    /// いいね・お気に入り（🔖）状態の共有ストア ⭐️ 1.18.0 PR-B
    ///
    /// この画面では読まず、行から開く UserProfileView に渡すためだけに持つ。
    /// UserProfileView → FollowListView → UserProfileView と入れ子になるので、ここも手渡しでつなぐ
    /// （UserProfileView は fullScreenCover の中で開かれることがあり、環境から読む形だと届く根拠が無い。
    ///  理由の詳細は UserProfileView の likeManager のコメント）。
    /// 値で何も描かないので @ObservedObject にしない（変わるたびに一覧を描き直さないため）。
    private let likeManager: LikeManager
    private let favoriteManager: FavoriteManager

    // MARK: - Initializer

    init(
        listType: FollowListType,
        targetUserId: String,
        ownUserId: String?,
        likeManager: LikeManager,
        favoriteManager: FavoriteManager
    ) {
        self.likeManager = likeManager
        self.favoriteManager = favoriteManager
        _viewModel = StateObject(
            wrappedValue: FollowListViewModel(
                listType: listType,
                targetUserId: targetUserId,
                ownUserId: ownUserId
            )
        )
    }

    // MARK: - Body

    var body: some View {
        screenBody
            // PostHog の $screen_name に入れる画面名 ⭐️（一覧は ScreenTracking.swift の AppScreen）
            .trackScreen(viewModel.listType == .followers ? .followers : .following)
    }

    /// 画面の中身（画面名の記録 `.trackScreen` を外側に付けるため body から分けた）
    @ViewBuilder
    private var screenBody: some View {
        ZStack {
            // 空のグラデーション背景（他画面と統一）
            LinearGradient(
                colors: DesignTokens.Colors.daySkyGradient,
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            contentSection
        }
        .navigationTitle(viewModel.listType.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
        .refreshable {
            await viewModel.fetchFirstPage()
        }
        // フォロワー削除・追加ページ取得のエラーは必ず見せる
        .alert("お知らせ", isPresented: Binding(errorMessage: $viewModel.errorMessage)) {
            Button("OK") { viewModel.errorMessage = nil }
        } message: {
            if let message = viewModel.errorMessage {
                Text(message)
            }
        }
        // フォロワー削除の確認ダイアログ（不可逆操作なので必ず挟む）
        // ⚠️ presenting: で候補を action クロージャの引数に束縛する。
        //    ボタン action 内で @State を読み直す形だと、OS 側の dismiss（binding の
        //    setter で removalCandidate = nil）が action より先に走った場合に
        //    サイレント no-op になるため、提示時点の値を引数で受け取る。
        .confirmationDialog(
            removalConfirmationTitle,
            isPresented: Binding(
                get: { removalCandidate != nil },
                set: { if !$0 { removalCandidate = nil } }
            ),
            titleVisibility: .visible,
            presenting: removalCandidate
        ) { candidate in
            Button("フォロワーから削除", role: .destructive) {
                Task { await viewModel.removeFollower(userId: candidate.followerId) }
            }
            Button("キャンセル", role: .cancel) {}
        } message: { _ in
            Text("相手に通知されません。相手はあなたを再びフォローできます。")
        }
        // ⚠️ 開いたイベントの計装は .task で行う。.onAppear は復帰のたびに複数回発火するため
        //    （cf. TagDetailView / SkyZukanView のコメント）。
        .task {
            // 画面名の記録は body の `.trackScreen` が行う（followers / following。旧: 「フォロワー一覧」「フォロー中一覧」）
            LoggingService.shared.logEvent("follow_list_opened", parameters: [
                "list_type": viewModel.listType.rawValue,
                "is_own_list": viewModel.ownUserId == viewModel.targetUserId,
            ])
            await viewModel.fetchFirstPage()
        }
    }

    /// 削除確認ダイアログのタイトル（表示名が取れていれば名前入りにする）
    private var removalConfirmationTitle: String {
        guard let candidate = removalCandidate else { return "フォロワーから削除しますか？" }
        let name = viewModel.profilesByUserId[candidate.followerId]?.displayName ?? "このユーザー"
        return "\(name)さんをフォロワーから削除しますか？"
    }

    // MARK: - Content

    /// ローディング / エラー / 空 / 一覧 の出し分け
    @ViewBuilder
    private var contentSection: some View {
        if viewModel.isLoading, viewModel.follows.isEmpty {
            LoadingStateView(type: .initial)
        } else if let error = viewModel.lastError, viewModel.follows.isEmpty {
            ErrorStateView(
                error: error,
                retryAction: { await viewModel.fetchFirstPage() },
                secondaryAction: nil,
                secondaryActionTitle: nil
            )
        } else if viewModel.follows.isEmpty {
            // 空状態は既存の EmptyStateView を文言込みでそのまま使う
            // （action を渡さないので「検索する」ボタンは出ない）
            EmptyStateView(
                type: viewModel.listType == .followers ? .followers : .following
            )
        } else {
            followList
        }
    }

    /// ユーザー一覧（ページング付き）
    private var followList: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(spacing: DesignTokens.Spacing.sm) {
                ForEach(viewModel.follows) { follow in
                    userRow(for: follow)
                        .onAppear { loadNextPageIfNeeded(currentFollow: follow) }
                }

                if viewModel.isLoadingMore {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        .padding(.vertical, DesignTokens.Spacing.lg)
                }

                // タブバー分の余白
                Spacer()
                    .frame(height: 60)
            }
            .padding(.horizontal, DesignTokens.Spacing.screenMargin)
            .padding(.top, DesignTokens.Spacing.sm)
        }
    }

    // MARK: - Row

    /// ユーザー 1 行分（タップでプロフィールへ・自分の行だけ遷移なし）
    @ViewBuilder
    private func userRow(for follow: Follow) -> some View {
        let userId = viewModel.displayUserId(for: follow)
        let profile = viewModel.profilesByUserId[userId]

        HStack(spacing: DesignTokens.Spacing.md) {
            if userId == viewModel.ownUserId {
                // 自分自身の行はプロフィールタブで見るほうが自然なので遷移させない
                // （HomeView / TagDetailView の onAuthorTapped と同じ方針）
                rowContent(profile: profile)
            } else {
                NavigationLink {
                    UserProfileView(
                        targetUserId: userId,
                        ownUserId: viewModel.ownUserId,
                        likeManager: likeManager,
                        favoriteManager: favoriteManager
                    )
                } label: {
                    // 行の余白・カード背景までタップ可能領域を広げる
                    // （rowContent だけだと名前部分しか反応せず「行タップで遷移」にならない）
                    rowContent(profile: profile)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(profile?.displayName ?? "ユーザー") のプロフィールを開く")
            }

            Spacer(minLength: 0)

            // フォロー / フォローバックのボタン ⭐️
            // 相互フォローへの導線。ゲストと自分自身の行には出さない。
            if viewModel.canToggleFollow(for: userId) {
                followButton(for: userId, profile: profile)
            }

            // フォロワー削除は「自分のフォロワー一覧」でのみ
            if viewModel.isOwnFollowersList {
                removeButton(for: follow, profile: profile)
            }
        }
        .padding(DesignTokens.Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.lg)
                .fill(.ultraThinMaterial.opacity(0.4))
        )
    }

    /// フォロー / フォローバックのボタン ⭐️（見た目は共通部品 `FollowActionButton`）
    ///
    /// 文言の出し分け（「フォローバック」は自分のフォロワー一覧でだけ成立する）は
    /// ViewModel の `followButtonTitle(for:)` に置いている。View の private に置くと
    /// テストで固定できず、判定の取り違えが検出できないため。
    private func followButton(for userId: String, profile: PublicProfile?) -> some View {
        FollowActionButton(
            title: viewModel.followButtonTitle(for: userId),
            isFollowing: viewModel.isFollowingUser(userId),
            isToggling: viewModel.isTogglingFollow(for: userId),
            displayName: profile?.displayName ?? "ユーザー"
        ) {
            Task { await viewModel.toggleFollow(userId: userId) }
        }
    }

    /// 行の中身（アバター + 表示名 + bio）
    private func rowContent(profile: PublicProfile?) -> some View {
        HStack(spacing: DesignTokens.Spacing.md) {
            UserAvatarView(photoURL: profile?.photoURL)

            VStack(alignment: .leading, spacing: 2) {
                Text(profile?.displayName ?? "ユーザー")
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                if let bio = profile?.bio, !bio.isEmpty {
                    Text(bio)
                        .font(.system(.caption, design: .rounded))
                        .foregroundColor(.white.opacity(0.7))
                        .lineLimit(1)
                }
            }
        }
    }

    /// フォロワー削除ボタン（確認ダイアログを開くだけ。削除自体は ViewModel が行う）
    private func removeButton(for follow: Follow, profile: PublicProfile?) -> some View {
        Button {
            removalCandidate = follow
        } label: {
            Text("削除")
                .font(.system(.caption, design: .rounded, weight: .semibold))
                .foregroundColor(.white)
                .padding(.horizontal, DesignTokens.Spacing.md)
                .padding(.vertical, DesignTokens.Spacing.xs)
                .background(
                    Capsule().fill(Color.white.opacity(0.15))
                )
        }
        .disabled(viewModel.isRemovingFollower)
        .accessibilityLabel("\(profile?.displayName ?? "ユーザー") をフォロワーから削除")
    }

    // MARK: - Pagination

    /// 一番下の行が見えたら次ページを読む
    private func loadNextPageIfNeeded(currentFollow: Follow) {
        guard currentFollow.id == viewModel.follows.last?.id,
              !viewModel.isLoadingMore,
              viewModel.hasMore
        else { return }

        Task { await viewModel.loadMore() }
    }
}
