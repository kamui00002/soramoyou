//
//  SkyAlbumSettingsEntry.swift ⭐️
//  Soramoyou
//
//  設定画面に置く、空写真の自動アルバムの区画（Kiro sky-photo-auto-album タスク15.1 の後半・要件3.1）
//
//  - 設定画面の VStack に 1 行で置く（通知の区画の次・2026-12-04 の問5 で利用者が決めた）。
//    遷移は NavigationLink だけで持ち、SettingsView に状態を足さない（試作の入口 SkyAlbumLabSettingsEntry と同じ形）
//  - 見出し＝区画の題（settingsSectionTitle）、行＝本機能の名前（featureName）と補足（featureSubtitle）。
//    印は Symbol.settingsSection を見出しと行の両方に使う（本機能の印は SkyAlbumCopy の Symbol だけから読み、直書きしない。
//    行の右の矢印 chevron.right は、設定画面のほかの行〔SettingsRow〕と同じ共通の印なので、そのまま書く）
//  - 行の補足に渡す名前は、設定の決まった名前（SkyAlbumConfiguration.current.albumTitle）。
//    係の今の名前を読むには本番の係（shared）に触る必要があり、設定を開くたびに本番の部品を作ることになるため、
//    ここでは触らない（補足の文も「…というアルバムを作り」＝作るときの名前の説明）
//  - 見た目は設定画面のほかの区画（sectionHeader と settingsCard）に合わせる
//  - 文言は SkyAlbumCopy からだけ読む（画面に日本語を直接書かない）
//

import SwiftUI

/// 設定画面に置く、空写真の自動アルバムの区画（タスク15.1）
struct SkyAlbumSettingsEntry: View {
    // MARK: - Body

    var body: some View {
        VStack(spacing: 0) {
            // 見出し（設定画面のほかの区画の見出しと同じ大きさと色）
            HStack {
                Image(systemName: SkyAlbumCopy.symbol(.settingsSection))
                    .font(.system(size: 14))
                    .accessibilityHidden(true)
                Text(SkyAlbumCopy.text(.settingsSectionTitle))
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                Spacer()
            }
            .foregroundColor(DesignTokens.Colors.textSecondary)
            .padding(.horizontal, DesignTokens.Spacing.sm)
            .padding(.bottom, DesignTokens.Spacing.xs)
            .accessibilityAddTraits(.isHeader)

            // 行（押すと本機能の最初の画面へ。行き先の画面の init は係に触らない）。設定はシートなので、タブの帯は重ならない
            NavigationLink(destination: SkyAlbumHomeView(isUnderTabBar: false)) {
                HStack(spacing: DesignTokens.Spacing.md) {
                    Image(systemName: SkyAlbumCopy.symbol(.settingsSection))
                        .font(.system(size: 18))
                        .foregroundColor(.blue)
                        .frame(width: 28, height: 28)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(SkyAlbumCopy.text(.featureName))
                            .font(.system(size: 16, weight: .medium, design: .rounded))
                            .foregroundColor(DesignTokens.Colors.textPrimary)
                        Text(SkyAlbumCopy.text(.featureSubtitle, albumName: SkyAlbumConfiguration.current.albumTitle))
                            .font(.system(size: 12, weight: .regular, design: .rounded))
                            .foregroundColor(DesignTokens.Colors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(DesignTokens.Colors.textTertiary)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, DesignTokens.Spacing.md)
                .padding(.vertical, DesignTokens.Spacing.md)
                .contentShape(Rectangle())
            }
            .buttonStyle(PlainButtonStyle())
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: DesignTokens.Radius.lg)
                        .fill(.ultraThinMaterial)
                    RoundedRectangle(cornerRadius: DesignTokens.Radius.lg)
                        .stroke(DesignTokens.Colors.glassBorderSecondary, lineWidth: 1)
                }
            )
        }
    }
}
