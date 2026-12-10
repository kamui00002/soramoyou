//
//  FirstPostCardView.swift ⭐️
//  Soramoyou
//
//  まだ投稿していない人に、ホームの一番上で「最初の1枚」へ案内するカード。
//  「今の空を撮る」で空カメラ、「写真から選ぶ」で写真の選択を、投稿タブに移って開く。
//  右上の×で閉じる（今日は出さない。3 回閉じたら以後出さない）。
//
//  出す・出さないは FirstPostCardViewModel が決める。このカードは見た目と押されたことの通知だけを持つ。
//

import SkyCamera
import SwiftUI

struct FirstPostCardView: View {
    /// 「今の空を撮る」「写真から選ぶ」が押されたとき（ホームが投稿タブへ移す）
    let onAction: (PostEntryAction) -> Void
    /// ×が押されたとき
    let onDismiss: () -> Void
    /// 空カメラのボタンを出すか（背面カメラが無い環境＝シミュレータでは出さない。投稿タブの「撮る」と同じ扱い）
    var isCameraAvailable: Bool = SkyCameraAvailability.isAvailable

    /// 文字とボタンの濃いそらいろ（今日のおすすめのカードと同じ色）
    ///
    /// すりガラスの上で約 4.9、白の上で約 6.9、この色の上の白い文字も約 6.9（いずれも 4.5 以上）。
    /// カードは明るい外観に固定しているので、ダークモードでも同じ比になる。
    private static let textColor = Color(red: 0.16, green: 0.33, blue: 0.72)

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
            HStack(alignment: .top, spacing: DesignTokens.Spacing.sm) {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
                    // 見出し
                    Label {
                        Text("最初の1枚を投稿しよう")
                    } icon: {
                        Image(systemName: "cloud.sun.fill")
                    }
                    .font(.headline.weight(.bold))
                    .accessibilityAddTraits(.isHeader)

                    // 本文
                    Text("今見えている空でも、前に撮った空でもOK")
                        .font(.subheadline)
                        // 大きな文字の設定でも切らずに折り返す
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundColor(Self.textColor)
                .frame(maxWidth: .infinity, alignment: .leading)

                closeButton
            }

            actionButtons
        }
        .padding(DesignTokens.Spacing.md)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.xl))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.xl)
                .stroke(DesignTokens.Colors.glassBorderSecondary, lineWidth: 1)
        )
        // カードの中だけ明るい外観に固定する（今日のおすすめのカードと同じ理由）。
        // ダークモードだとすりガラスが暗い灰色になり、濃いそらいろの文字のコントラストが 4.5 を下回るため。
        // ホームの背景はダークでも昼の空のままなので、カードもライトと同じ見た目にそろえる
        .environment(\.colorScheme, .light)
        // 中のボタンは 1 つずつ読み上げで操作できるようにまとめる
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("FirstPostCard")
    }

    // MARK: - Parts

    /// 右上の×（押せる所は 44pt 四方を確保する）
    private var closeButton: some View {
        Button(action: onDismiss) {
            Image(systemName: "xmark")
                .font(.body.weight(.semibold))
                .foregroundColor(Self.textColor)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // 見た目の余白を詰める（押せる範囲は 44pt のまま、カードの右上の角に寄せる）
        .padding(.top, -DesignTokens.Spacing.sm)
        .padding(.trailing, -DesignTokens.Spacing.sm)
        // 読み上げ名は「閉じる」だけにしない（What's New の「閉じる」と同じ名前になり、VoiceOver でどちらか分からない。
        // UI テストの dismissWhatsNewIfShown も app.buttons["閉じる"] で探すので、同じ名前だとこのカードを閉じてしまう）
        .accessibilityLabel("最初の1枚の案内を閉じる")
        .accessibilityHint("今日は表示しません")
        .accessibilityIdentifier("FirstPostCardDismissButton")
    }

    /// 「今の空を撮る」「写真から選ぶ」
    ///
    /// 横に並べて入るときは横、入らない（大きな文字の設定・小さい iPhone）ときは縦に積む。
    /// 入る形を上から順に試す（今日のおすすめのカードの見出しと同じ ViewThatFits の使い方）。
    private var actionButtons: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: DesignTokens.Spacing.sm) {
                buttons
            }
            VStack(spacing: DesignTokens.Spacing.sm) {
                buttons
            }
        }
    }

    /// ボタンの並び（横と縦の両方で同じものを使う）
    @ViewBuilder
    private var buttons: some View {
        if isCameraAvailable {
            Button {
                onAction(.camera)
            } label: {
                buttonLabel(title: "今の空を撮る", systemImage: "camera.fill")
                    .foregroundColor(.white)
                    .background(
                        RoundedRectangle(cornerRadius: DesignTokens.Radius.md)
                            .fill(Self.textColor)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("今の空を撮る")
            .accessibilityHint("投稿タブに移って、空カメラを開きます")
            .accessibilityIdentifier("FirstPostCardCameraButton")
        }

        Button {
            onAction(.library)
        } label: {
            buttonLabel(title: "写真から選ぶ", systemImage: "photo.on.rectangle")
                .foregroundColor(Self.textColor)
                .background(
                    RoundedRectangle(cornerRadius: DesignTokens.Radius.md)
                        .fill(Color.white)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: DesignTokens.Radius.md)
                        .stroke(Self.textColor.opacity(0.6), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("写真から選ぶ")
        .accessibilityHint("投稿タブに移って、写真の選択を開きます")
        .accessibilityIdentifier("FirstPostCardLibraryButton")
    }

    /// ボタンの中身（アイコン＋文字。高さは 44pt 以上）
    /// - Parameters:
    ///   - title: ボタンの文字
    ///   - systemImage: アイコン
    private func buttonLabel(title: String, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(.subheadline.weight(.bold))
            // 文字を最大にすると 1 行に入らないので、切らずに折り返す（1 行に決めると「写真から…」になる）。
            // 横に並べるかは ViewThatFits が折り返さない幅で選ぶので、標準の文字で 2 行になることはない
            .fixedSize(horizontal: false, vertical: true)
            // 折り返したときに文字が枠に付かないための余白（標準の文字では 44pt に収まり、高さは変わらない）
            .padding(.vertical, DesignTokens.Spacing.xs)
            .frame(maxWidth: .infinity, minHeight: 44)
            // 左右の余白は小さめ（iPhone SE の標準の文字サイズでも 2 つが横に並ぶように。入らなければ縦に積む）
            .padding(.horizontal, DesignTokens.Spacing.sm)
            .contentShape(Rectangle())
    }
}

// MARK: - Preview

struct FirstPostCardView_Previews: PreviewProvider {
    static var previews: some View {
        ZStack {
            LinearGradient(
                colors: DesignTokens.Colors.daySkyGradient,
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            FirstPostCardView(onAction: { _ in }, onDismiss: {}, isCameraAvailable: true)
                .padding()
        }
        .previewDisplayName("ライト")

        ZStack {
            LinearGradient(
                colors: DesignTokens.Colors.daySkyGradient,
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            FirstPostCardView(onAction: { _ in }, onDismiss: {}, isCameraAvailable: true)
                .padding()
        }
        .preferredColorScheme(.dark)
        .environment(\.dynamicTypeSize, .accessibility2)
        .previewDisplayName("ダーク・大きな文字")
    }
}
