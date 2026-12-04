//
//  SkyAlbumHomeView.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの最初の画面（Kiro sky-photo-auto-album タスク15.1 の後半・タスク15.2・要件3.2・3.3・3.5・3.6・4.1・4.2）
//
//  - 設定画面の区画（SkyAlbumSettingsEntry）から開く。出すものは ViewModel の display で決める
//    - 読み込み中：文なしの ProgressView（読み込み中の文のキーは無いので、文を足さない）
//    - 説明の画面：SkyAlbumIntroView（「オンにする」で係の setEnabled(true)）
//    - 許可の画面：SkyAlbumPermissionView（タスク15.2。中身は ViewModel の permissionContent。
//      「続ける」で係の requestPermissionFromExplanation、「オフにする」で係の setEnabled(false)）
//    - 仮の表示：本機能の名前と「オフにする」だけ（2026-12-04 の問2 で利用者が決めた。文言は今のキーだけ）。
//      許可の画面以外の off 以外で出す。操作と件数はタスク15.3 で、この仮の表示を置き換える
//  - 開いたら ViewModel の open を呼ぶ（係の refreshOnOpen は ViewModel が 1 回だけ呼ぶ）
//  - ViewModel は @StateObject の autoclosure で作る。この画面の init は係に触らない
//    （NavigationLink は行き先の画面の init を設定画面の描画のたびに呼ぶので、設定を開いただけで本番の係を作らないため）
//  - 文言は SkyAlbumCopy からだけ読む（画面に日本語を直接書かない）
//

import SwiftUI

/// 空写真の自動アルバムの最初の画面（タスク15.1・タスク15.2）
struct SkyAlbumHomeView: View {
    // MARK: - Properties

    /// 画面の状態（本番の係で作る。作るのはこの画面が出たとき）
    @StateObject private var viewModel = SkyAlbumHomeViewModel()

    // MARK: - Body

    var body: some View {
        ZStack {
            // 背景グラデーション（設定画面と同じ）
            LinearGradient(
                colors: DesignTokens.Colors.daySkyGradient,
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            content
        }
        .navigationTitle(SkyAlbumCopy.text(.featureName))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            // 開いたときの読み（係の refreshOnOpen は ViewModel が 1 回だけ呼ぶ。待たない）
            viewModel.open()
        }
    }

    // MARK: - Private Views

    /// display ごとの中身
    @ViewBuilder
    private var content: some View {
        switch viewModel.display {
        case .loading:
            ProgressView()
        case .intro:
            SkyAlbumIntroView(albumName: viewModel.albumName) {
                Task {
                    await viewModel.enable()
                }
            }
        case let .permission(kind):
            SkyAlbumPermissionView(
                content: SkyAlbumHomeViewModel.permissionContent(kind),
                onContinue: {
                    Task {
                        await viewModel.continueToPermission()
                    }
                },
                onDisable: {
                    Task {
                        await viewModel.disable()
                    }
                }
            )
        case .provisional:
            provisionalView
        }
    }

    /// 仮の表示（本機能の名前と「オフにする」だけ。タスク15.3 で置き換える）
    private var provisionalView: some View {
        VStack(spacing: DesignTokens.Spacing.lg) {
            Text(SkyAlbumCopy.text(.featureName))
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundColor(DesignTokens.Colors.textPrimary)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)

            Button {
                Task {
                    await viewModel.disable()
                }
            } label: {
                Text(SkyAlbumCopy.text(.disableButton))
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, DesignTokens.Spacing.md)
            }
            .buttonStyle(.bordered)
        }
        .padding()
    }
}
