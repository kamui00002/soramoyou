//
//  SkyAlbumPermissionView.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの許可の画面（Kiro sky-photo-auto-album タスク15.2・要件4.1・4.2・4.6・4.7・4.9・4.10）
//
//  - 係が needsPermission のときに、最初の画面（SkyAlbumHomeView）から出す。理由の画面（未決定）と、
//    限定・拒否・制限の使えない画面の 4 つ
//  - 何を出すか（題・並べる文・操作）は、ViewModel の permissionContent で決める。この画面は、返った中身を順に並べるだけ
//    （どの理由を出すか・どの操作を出すかを、表のテストと陽性対照で確かめられるようにするため）
//  - 「続ける」と「オフにする」は呼び手に返す（ViewModel が係を呼ぶ）。「設定アプリを開く」は、この画面が
//    このアプリの設定の画面を開く（前例は SoratomoNotificationPrimerView の openURL）
//  - 先頭の操作（「続ける」か「設定アプリを開く」）を目立つボタンにし、「オフにする」は普通のボタンにする
//  - 文言は SkyAlbumCopy からだけ読む（画面に日本語を直接書かない）
//

import SwiftUI
import UIKit

/// 空写真の自動アルバムの許可の画面（タスク15.2）
struct SkyAlbumPermissionView: View {
    // MARK: - Properties

    /// 出す中身（ViewModel の permissionContent が決めたもの）
    let content: SkyAlbumHomeViewModel.PermissionContent
    /// 「続ける」を押したとき
    let onContinue: () -> Void
    /// 「オフにする」を押したとき
    let onDisable: () -> Void

    /// URL を開く口（設定アプリを開くのに使う）
    @Environment(\.openURL) private var openURL

    // MARK: - Body

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
                // 題
                Text(SkyAlbumCopy.text(content.title))
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundColor(DesignTokens.Colors.textPrimary)
                    .accessibilityAddTraits(.isHeader)

                // 文（中身の順に）
                card {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                        ForEach(content.lines, id: \.self) { line in
                            Text(Self.text(line))
                                .font(.system(size: 15, weight: .regular, design: .rounded))
                                .foregroundColor(DesignTokens.Colors.textPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                // 操作（中身の順に。先頭だけ目立たせる）
                ForEach(Array(content.actions.enumerated()), id: \.element) { index, action in
                    actionButton(action, isPrimary: index == 0 && action != .disable)
                }
            }
            .padding()
        }
    }

    // MARK: - Private Views

    /// 操作のボタン
    /// - Parameters:
    ///   - action: 操作
    ///   - isPrimary: 目立つボタンにするか
    @ViewBuilder
    private func actionButton(_ action: SkyAlbumHomeViewModel.PermissionAction, isPrimary: Bool) -> some View {
        let button = Button {
            perform(action)
        } label: {
            Text(Self.title(of: action))
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .frame(maxWidth: .infinity)
                .padding(.vertical, DesignTokens.Spacing.md)
        }
        if isPrimary {
            button.buttonStyle(.borderedProminent)
        } else {
            // 小さいボタンは濃い字（空色の背景の上で読めるように。2026-12-18 の画面の直し）
            button.skyAlbumSecondaryButton()
        }
    }

    /// 文を載せる札（説明の画面の札と同じ見た目）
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

    // MARK: - Private Methods

    /// 操作を流す
    private func perform(_ action: SkyAlbumHomeViewModel.PermissionAction) {
        // default を書かない（操作が増えたら、ここが組めなくなる）
        switch action {
        case .continueToPermission:
            onContinue()
        case .openSettings:
            openSettings()
        case .disable:
            onDisable()
        }
    }

    /// 設定アプリの、このアプリの設定の画面を開く（「写真」の許可はここから変える・要件4.7・4.9）
    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else {
            return
        }
        openURL(url)
    }

    /// 文の中身を引く
    private static func text(_ line: SkyAlbumHomeViewModel.PermissionLine) -> String {
        // default を書かない（文の種類が増えたら、ここが組めなくなる）
        switch line {
        case let .text(key):
            SkyAlbumCopy.text(key)
        case let .explanation(item):
            SkyAlbumCopy.text(item)
        }
    }

    /// 操作のボタンの文を引く
    private static func title(of action: SkyAlbumHomeViewModel.PermissionAction) -> String {
        // default を書かない（操作が増えたら、ここが組めなくなる）
        switch action {
        case .continueToPermission:
            SkyAlbumCopy.text(.permissionContinueButton)
        case .openSettings:
            SkyAlbumCopy.text(.openSettingsButton)
        case .disable:
            SkyAlbumCopy.text(.disableButton)
        }
    }
}
