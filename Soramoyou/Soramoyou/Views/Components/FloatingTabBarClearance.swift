//
//  FloatingTabBarClearance.swift
//  Soramoyou
//
//  自作のタブバー（`MainTabView`）の分の空きを、画面の下の広告の下に足す部品 ⭐️（sky-gaze 8.1）
//
//  自作のタブバーは画面の上に浮いているだけで、安全領域を狭めない。そのため、画面の下に置いた広告は裏に潜る。
//  空ける量はタブバーの持ち主しか知らないので、環境の値で流す。何も流さない所（システムのタブバーのゲストのタブなど）では 0。
//

import SwiftUI

/// 自作のタブバーの分として、下に空ける量の環境の値の鍵
private struct FloatingTabBarInsetKey: EnvironmentKey {
    /// 既定は 0（自作のタブバーが無い画面では空けない）
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    /// 自作のタブバーと投稿ボタンのはみ出しに重ねないために、下に空ける量（pt）
    ///
    /// ⚠️ 全面の画面やシートの中へも引き継がれる。タブバーの無い画面で広告を出すときは、出す側で 0 に戻す。
    var floatingTabBarInset: CGFloat {
        get { self[FloatingTabBarInsetKey.self] }
        set { self[FloatingTabBarInsetKey.self] = newValue }
    }
}

/// 下に、自作のタブバーの分の空きを足す（空きには何も描かないので、後ろの空の色がそのまま見える）
struct FloatingTabBarClearance: ViewModifier {
    @Environment(\.floatingTabBarInset) private var inset

    func body(content: Content) -> some View {
        content.padding(.bottom, inset)
    }
}
