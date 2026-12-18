//
//  SkyAlbumSecondaryButton.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの画面の「小さいボタン」（灰色の下地の .bordered）の見た目（2026-12-18 の画面の直し）
//
//  - 字を濃い色（DesignTokens.Colors.textDark）にする。色を決めないと OS の青い字になり、
//    空色の背景（daySkyGradient）の上では字と下地の明るさの差が 1.1〜1.9 しかなく読みにくかった
//  - 白い字・下地を白っぽくする案も絵で見比べたが、どちらも 3.0 に届かなかった。濃い字だけが
//    ライト・ダークの両方で 4.5 以上になったので、利用者が濃い字を選んだ（2026-12-18）
//  - 色を直に決めると、押せないとき（.disabled）に OS が字を薄くしなくなる。
//    そのため、押せないときだけ自分で薄くする（isEnabled を見る）
//  - 赤い「この端末の判定の記録を消す」（role: .destructive）と、目立つボタン（.borderedProminent）には使わない
//

import SwiftUI

extension View {
    /// 空写真の自動アルバムの「小さいボタン」の形と字の色を付ける（.bordered＋濃い字）
    func skyAlbumSecondaryButton() -> some View {
        buttonStyle(.bordered)
            .modifier(SkyAlbumSecondaryButtonText())
    }
}

/// 小さいボタンの字の色。押せないときだけ薄くする
private struct SkyAlbumSecondaryButtonText: ViewModifier {
    /// 押せるか（親の .disabled がここまで届く）
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        // 押せないときの薄さは、OS の .bordered が押せないときに字を薄くするのに近い値にした
        content.foregroundStyle(DesignTokens.Colors.textDark.opacity(isEnabled ? 1 : 0.4))
    }
}
