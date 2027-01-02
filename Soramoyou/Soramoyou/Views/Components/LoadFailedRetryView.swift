//
//  LoadFailedRetryView.swift ⭐️
//  Soramoyou
//
//  読み込みに失敗したときの「再読み込み」ボタン付きの表示
//  （投稿詳細の投稿者・コメントで使う。PostHog で読み込みエラーが約 20 人に出ていたための対策）
//

import SwiftUI

/// 読み込みに失敗した旨と「再読み込み」ボタン
struct LoadFailedRetryView: View {
    // MARK: - Properties

    /// 何が読めなかったか（例: 「コメントを読み込めませんでした」）
    let message: String
    /// 再読み込み中か（ボタンの代わりにくるくるを出す）
    let isLoading: Bool
    /// 「再読み込み」を押したとき
    let onRetry: () -> Void

    // MARK: - Body

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 13))
                .foregroundColor(.orange.opacity(0.9))
                .accessibilityHidden(true)

            Text(message)
                .font(.system(size: 13, design: .rounded))
                .foregroundColor(DesignTokens.Colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 8)

            if isLoading {
                ProgressView()
                    .tint(DesignTokens.Colors.skyBlue)
                    .accessibilityLabel("読み込み中")
            } else {
                Button(action: onRetry) {
                    Label("再読み込み", systemImage: "arrow.clockwise")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundColor(DesignTokens.Colors.skyBlue)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(
                            Capsule().fill(DesignTokens.Colors.skyBlue.opacity(0.12))
                        )
                }
                // 押しやすさのため、見た目より広く当たり判定を取る
                .contentShape(Rectangle())
                .accessibilityIdentifier("LoadFailedRetryButton")
            }
        }
        .padding(.vertical, 10)
    }
}
