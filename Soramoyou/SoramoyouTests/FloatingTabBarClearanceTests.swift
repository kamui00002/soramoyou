//
//  FloatingTabBarClearanceTests.swift
//  SoramoyouTests
//
//  広告の下に、自作のタブバーの分の空きを足す部品（`FloatingTabBarClearance`）の試験 ⭐️（sky-gaze 8.1）
//
//  確かめること:
//  1. 環境の値の既定は 0（ゲストのタブのように、何も流さない所では空けない）
//  2. 部品を付けた高さ 50 の物は、値を流さなければ 50 のまま、104 を流すと 154 になる
//  3. 途中で 0 を流し直した所から下では空けない（検索の全面の画面の戻し方と同じ形）
//
//  見ないもの: タブの画面が値を流しているか・検索で本当に 0 に戻しているか・広告に部品が付いているか・画面での位置。
//  通信・Firebase・広告の SDK には触らない（広告の代わりに、同じ高さの色を置く）。
//

@testable import Soramoyou
import SwiftUI
import XCTest

@MainActor
final class FloatingTabBarClearanceTests: XCTestCase {
    func testDefaultInsetIsZero() {
        XCTAssertEqual(EnvironmentValues().floatingTabBarInset, 0, accuracy: 0.001)
    }

    func testNoSpaceIsAddedWithoutInset() {
        XCTAssertEqual(height(of: banner), 50, accuracy: 0.5)
    }

    func testInsetIsAddedBelow() {
        XCTAssertEqual(height(of: banner.environment(\.floatingTabBarInset, 104)), 154, accuracy: 0.5)
    }

    func testInnerZeroOverridesOuterInset() {
        let view = banner
            .environment(\.floatingTabBarInset, 0)
            .environment(\.floatingTabBarInset, 104)
        XCTAssertEqual(height(of: view), 50, accuracy: 0.5)
    }

    // MARK: - Private Methods

    /// 広告の代わり（高さ 50）に、部品を付けた物
    private var banner: some View {
        Color.clear
            .frame(height: 50)
            .modifier(FloatingTabBarClearance())
    }

    /// 幅 320 の所に置いたときの高さ（窓に載せないので、安全領域は 0）
    private func height(of view: some View) -> CGFloat {
        UIHostingController(rootView: view)
            .sizeThatFits(in: CGSize(width: 320, height: 1000))
            .height
    }
}
