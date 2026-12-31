//
//  SkyAlbumTabBarInset.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの画面の下に、アプリのタブの帯の分の余白を取る（タスク22.2 の実機の確かめで見つけた重なりの直し）
//
//  - アプリのタブの帯（MainTabView の floatingTabBar）は、画面の中身の上に重ねて置いてある。余白を取らないと、
//    確認の画面の確定のボタンや、件数の画面の一番下のボタンが帯の裏に入り、押せない
//  - 入口は 2 つあり、帯が重なるのはプロフィールから開いたときだけ。設定から開いたときはシートの中なので帯が無く、
//    余白を取ると下が空いて見える。そのため、入口が isUnderTabBar を渡し、次の画面へも同じ値を渡していく
//    （既定値を付けない＝渡し忘れると組めなくなる）
//

import SwiftUI

extension View {
    /// 下に、アプリのタブの帯の分の余白を取る（送れる一覧は、最後の行が帯の上まで送れるようになる）
    ///
    /// 確認の画面のように自分の下の帯（safeAreaInset）を持つ画面では、その外側に付ける（自分の帯がタブの帯の上に乗る）
    /// - Parameter isUnderTabBar: タブの帯が重なる所に出ているか（プロフィールから開いたか）
    func skyAlbumTabBarInset(_ isUnderTabBar: Bool) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear
                // タブの帯の高さは約 94（投稿ボタンの枠 70・帯の上下の余白 16・帯の下の余白 8）。ホームの余白と同じ 100 にする
                .frame(height: isUnderTabBar ? 100 : 0)
                // 透明でも指を受け取るので、タブの帯の左右の隙間で送る手を止めない
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}
