//
//  SkyAlbumIntroView.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの説明の画面（Kiro sky-photo-auto-album タスク15.1 の後半・要件3.3・3.4・13.4・10.15）
//
//  - ON の操作（「オンにする」）より先に、説明を全部出す（要件3.3）
//  - 説明は SkyAlbumCopy.Explanation の全種類を、この順に回す（要件3.4 の 5 項目＋要件10.15 の時機の文・タスク13.3 の申し送り）。
//    手で並べないのは、入れ忘れても気づけないため
//  - 区別の文（AlbumNameKey.distinction・要件13.4）は、説明の後に別に並べる。名前は呼び手が渡す
//    （係の今の名前、無ければ設定の決まった名前＝SkyAlbumHomeViewModel.albumName）
//  - 文言は SkyAlbumCopy からだけ読む（画面に日本語を直接書かない）
//  - 「オンにする」は許可を求めない。押したら呼び手が係の setEnabled(true) を呼ぶ（未決定なら、係が needsPermission になり、
//    最初の画面が許可の理由の画面〔SkyAlbumPermissionView・タスク15.2〕を出す）
//

import SwiftUI

/// 空写真の自動アルバムの説明の画面（タスク15.1）
struct SkyAlbumIntroView: View {
    // MARK: - Properties

    /// 区別の文に渡すアルバムの名前
    let albumName: String
    /// 「オンにする」を押したとき
    let onEnable: () -> Void

    // MARK: - Body

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
                // 題（本機能の名前）
                Text(SkyAlbumCopy.text(.featureName))
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundColor(DesignTokens.Colors.textPrimary)
                    .accessibilityAddTraits(.isHeader)

                // 説明（Explanation の全種類を、この順に）
                card {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                        ForEach(SkyAlbumCopy.Explanation.allCases, id: \.self) { item in
                            Text(SkyAlbumCopy.text(item))
                                .font(.system(size: 15, weight: .regular, design: .rounded))
                                .foregroundColor(DesignTokens.Colors.textPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                // 区別の文（お気に入り・ウィジェットの「アルバム」とは別のもの・要件13.4）
                card {
                    Text(SkyAlbumCopy.text(.distinction, albumName: albumName))
                        .font(.system(size: 14, weight: .regular, design: .rounded))
                        .foregroundColor(DesignTokens.Colors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                // オンにする（説明の後に置く・要件3.3）
                Button(action: onEnable) {
                    Text(SkyAlbumCopy.text(.enableButton))
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, DesignTokens.Spacing.md)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityHint(SkyAlbumCopy.text(.enableHint))
            }
            .padding()
        }
    }

    // MARK: - Private Views

    /// 文を載せる札（設定画面の区画の札と同じ見た目）
    private func card(@ViewBuilder content: () -> some View) -> some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(DesignTokens.Spacing.md)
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
