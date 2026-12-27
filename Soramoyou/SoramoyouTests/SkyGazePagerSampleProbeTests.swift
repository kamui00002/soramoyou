//
//  SkyGazePagerSampleProbeTests.swift
//  SoramoyouTests
//
//  「空を仰ぐ」の見本（DEBUG だけ）の計測が、真ん中に見えている子をどう読むか（`SkyGazePagerSampleProbe.visiblePage(of:)`）の単体試験 ⭐️
//  （sky-gaze 4.2・ものさしの側）
//
//  並びが空になると、縦のページ送り（SkyGazePager）は「空の画面」（型がちょうど UIViewController）を置く。
//  計測はそれを "none" と読み、外の今のページが無い（a = "none"）ときと一致させる（2026-12-19 指揮の決定「案 1」）。
//  決定の条件をここで固定する:
//  - c を "none" にするのは、型がちょうど UIViewController のときだけ。UIHostingController などほかの型・下位の型は "unknown" のまま
//  - (ア) 並びが空で a = "none"・c = "none" は一致として読める
//  - (イ) 外の今のページがあるのに空の画面が見えている（a がページの文字・c が "none"）は、食い違いとして読める
//
//  ⚠️ (ア)(イ) は、判定（`judge`。private）そのものは呼んでいない。判定が比べる 2 つの値
//     （`label(of: 外の今のページ)` と、ここで読む c の文字）が、一致・食い違いになることを確かめている。
//     判定の決まり（`label(of: current) != visibleLabel` で数える）は 4.1 のまま変えていない。
//

#if DEBUG
    @testable import Soramoyou
    import SwiftUI
    import UIKit
    import XCTest

    @MainActor
    final class SkyGazePagerSampleProbeTests: XCTestCase {
        private typealias Probe = SkyGazePagerSampleProbe

        // MARK: - 見本の 1 枚

        /// 見本の 1 枚の入れ物なら、その中身のページと、その文字（4.1 のまま）
        func test見本の1枚ならそのページ() {
            let host = UIHostingController(rootView: Self.slide(.post("5")))
            let visible = Probe.visiblePage(of: host)
            XCTAssertEqual(visible.page, .post("5"))
            XCTAssertEqual(visible.label, "5")
        }

        /// 1 巡・続きの失敗のページも、見本の 1 枚としてそのまま読む
        func test見本の1枚なら終わりと続きの失敗も読む() {
            XCTAssertEqual(Probe.visiblePage(of: UIHostingController(rootView: Self.slide(.finished))).label, "finished")
            XCTAssertEqual(Probe.visiblePage(of: UIHostingController(rootView: Self.slide(.loadFailed))).label, "loadFailed")
        }

        // MARK: - 空の画面

        /// 型がちょうど UIViewController（ページ送りの空の画面）なら、ページ無し・"none"
        func test型がちょうどUIViewControllerならnone() {
            let visible = Probe.visiblePage(of: UIViewController())
            XCTAssertNil(visible.page)
            XCTAssertEqual(visible.label, "none")
        }

        // MARK: - それ以外は今までどおり "unknown"

        /// 見本の 1 枚でない UIHostingController は "unknown"（黙って通る道を増やさない）
        func testほかのUIHostingControllerはunknown() {
            let visible = Probe.visiblePage(of: UIHostingController(rootView: Text("x")))
            XCTAssertNil(visible.page)
            XCTAssertEqual(visible.label, "unknown")
        }

        /// UIViewController の下位の型は、ちょうどの型でないので "unknown"
        func testUIViewControllerの下位の型はunknown() {
            let visible = Probe.visiblePage(of: Subclass())
            XCTAssertNil(visible.page)
            XCTAssertEqual(visible.label, "unknown")
        }

        // MARK: - 判定が比べる 2 つの値

        /// (ア) 並びが空（外の今のページが無い）で空の画面が見えているとき、判定が比べる 2 つは同じ文字になる
        func test並びが空で空の画面ならaとcは一致() {
            let current: SkyGazePage? = nil
            XCTAssertEqual(Probe.label(of: current), Probe.visiblePage(of: UIViewController()).label)
        }

        /// (イ) 外の今のページがあるのに空の画面が見えているとき、判定が比べる 2 つは違う文字になる（食い違いとして数えられる）
        func test今のページがあるのに空の画面ならaとcは食い違う() {
            let blank = Probe.visiblePage(of: UIViewController()).label
            for current in [SkyGazePage.post("4"), .finished, .loadFailed] {
                XCTAssertNotEqual(Probe.label(of: current), blank, "a=\(Probe.label(of: current)) と空の画面の c が同じになった")
            }
        }

        // MARK: - Helpers

        /// UIViewController の下位の型（ちょうどの型でないことを確かめるため）
        private final class Subclass: UIViewController {}

        /// 見本の 1 枚を作る（横めくりの位置は 0・知らせは使わない）
        private static func slide(_ page: SkyGazePage) -> SkyGazePagerSampleSlide {
            SkyGazePagerSampleSlide(page: page, initialInnerIndex: 0, onInnerIndexChange: { _ in })
        }
    }
#endif
