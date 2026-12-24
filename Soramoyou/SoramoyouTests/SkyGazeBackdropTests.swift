//
//  SkyGazeBackdropTests.swift
//  SoramoyouTests
//
//  「空を仰ぐ」の写真の余白の色を決める純関数（`SkyGazeBackdrop`）の単体試験 ⭐️（sky-gaze 5.1）
//
//  design.md「写真と余白」節の表と「細かい決め」（2026-12-20）を、上から順に当てる決まりとして固定する。
//  1. 文字を 1 つずつ `UIColor(hex:)` と同じ読み方で読み、読めない文字は 1 つずつ捨てる。並びは保存された順のまま。透明度は使わない
//  2. 読めた色が 0 個 → 標準の 3 色
//  3. 読めた色が全部 #000000 → 標準の 3 色（直す前の古い投稿が全部 #000000 で保存されているため）
//  4. 読めた色が 1 個 → その色と、赤・緑・青をそれぞれ 0.7 倍にした色の 2 色（この順）
//  5. 読めた色が 2 個以上 → そのまま（順も数も変えない）
//
//  判断は `source(for:)` を 0〜1 の数字で細かく見る（`Color` 同士の比べは当てにしにくいため）。
//  `colors(for:)` は、標準の 3 色がギャラリーと同じ定数であることと、数・赤緑青の並び・不透明であることを見る。
//  期待の値は、16 進の値を自分で 255 で割った数字で書く（実装の式を写さない）。
//

@testable import Soramoyou
import SwiftUI
import UIKit
import XCTest

final class SkyGazeBackdropTests: XCTestCase {
    private typealias Backdrop = SkyGazeBackdrop
    private typealias RGB = SkyGazeBackdrop.RGB

    // MARK: - 見本の色

    /// 成分を比べるときの許し幅（`UIColor` を通した往復のわずかなずれで落ちないように。1/255 ≒ 0.0039 より十分小さい）
    private static let accuracy = 1e-6

    /// #3366CC（0x33 = 51・0x66 = 102・0xCC = 204 → 51/255 = 0.2・102/255 = 0.4・204/255 = 0.8）
    private static let blue = RGB(red: 0.2, green: 0.4, blue: 0.8)
    /// #3366CC の赤・緑・青をそれぞれ 0.7 倍した色（0.2 × 0.7 = 0.14・0.4 × 0.7 = 0.28・0.8 × 0.7 = 0.56）
    private static let blueDarkened = RGB(red: 0.14, green: 0.28, blue: 0.56)
    /// #CCFF99（0xCC = 204・0xFF = 255・0x99 = 153 → 0.8・1.0・0.6）
    private static let lime = RGB(red: 0.8, green: 1.0, blue: 0.6)
    /// #000000
    private static let black = RGB(red: 0, green: 0, blue: 0)

    /// 5 色の見本（成分が 0x33 の倍数なので、どれも 0.2 刻みのきりのよい数字になる）
    private static let fiveHexes = ["#FFCC99", "#CC9966", "#996633", "#663300", "#3366CC"]
    /// `fiveHexes` を読んだ色（保存された順のまま）
    private static let fiveColors = [
        RGB(red: 1.0, green: 0.8, blue: 0.6), // #FFCC99
        RGB(red: 0.8, green: 0.6, blue: 0.4), // #CC9966
        RGB(red: 0.6, green: 0.4, blue: 0.2), // #996633
        RGB(red: 0.4, green: 0.2, blue: 0.0), // #663300
        RGB(red: 0.2, green: 0.4, blue: 0.8), // #3366CC
    ]

    // MARK: - 決まり 2: 読めた色が 0 個 → 標準

    /// 色が保存されていない（nil）なら標準
    func testNilは標準() {
        XCTAssertEqual(Backdrop.source(for: nil), .standard)
    }

    /// 空の配列なら標準
    func test空の配列は標準() {
        XCTAssertEqual(Backdrop.source(for: []), .standard)
    }

    /// 全部読めない文字なら標準（桁の数が違う・16 進でない・空の文字・途中に空白）
    func test全部読めない文字は標準() {
        XCTAssertEqual(Backdrop.source(for: ["zzz"]), .standard)
        XCTAssertEqual(
            Backdrop.source(for: ["", "#12345", "#1234567", "#GGGGGG", "ばつ", "#33 66CC"]),
            .standard
        )
    }

    /// 標準のときの `colors(for:)` は、ギャラリーの下地と同じ `DesignTokens.Colors.daySkyGradient` の 3 色
    func test標準のときの色はギャラリーと同じ3色() {
        let standard = DesignTokens.Colors.daySkyGradient
        XCTAssertEqual(standard.count, 3, "標準の空のグラデーションは 3 色の前提")
        XCTAssertEqual(Backdrop.colors(for: nil), standard, "nil")
        XCTAssertEqual(Backdrop.colors(for: []), standard, "空の配列")
        XCTAssertEqual(Backdrop.colors(for: ["zzz"]), standard, "全部読めない")
        XCTAssertEqual(Backdrop.colors(for: ["#000000"]), standard, "全部 #000000")
    }

    // MARK: - 決まり 5: 読めた色が 2 個以上 → そのまま

    /// 2 色は保存された順のまま（逆に並べれば逆のまま）
    func test2色は保存された順のまま() {
        assertSaved(["#3366CC", "#CCFF99"], [Self.blue, Self.lime])
        assertSaved(["#CCFF99", "#3366CC"], [Self.lime, Self.blue])
    }

    /// 5 色は保存された順のまま、数も 5 のまま
    func test5色は保存された順のまま数も同じ() {
        assertSaved(Self.fiveHexes, Self.fiveColors)
    }

    // MARK: - 決まり 4: 読めた色が 1 個 → その色と 0.7 倍の色

    /// 1 色は [その色, 赤・緑・青をそれぞれ 0.7 倍した色] の 2 色（この順）
    func test1色はその色と各成分を0点7倍した色の2色() {
        assertSaved(["#3366CC"], [Self.blue, Self.blueDarkened])
    }

    /// 暗くする倍率は 0.7（design.md「細かい決め」の値）
    func test暗くする倍率は0点7() {
        XCTAssertEqual(Backdrop.darkeningFactor, 0.7)
    }

    // MARK: - 決まり 1: 読めない文字は 1 つずつ捨てる

    /// 読めない文字が混じっても、それだけを捨て、残った色の数で決める（並びは保存された順のまま）
    func test読めない文字が混じると捨てて残りの数で決める() {
        // 残りが 1 色 → 1 色の行
        assertSaved(["zzz", "#3366CC"], [Self.blue, Self.blueDarkened])
        // 残りが 2 色 → そのまま
        // #112233 = 17/255・34/255・51/255、#445566 = 68/255・85/255・102/255
        assertSaved(
            ["#112233", "ばつ", "#445566"],
            [
                RGB(red: 17.0 / 255, green: 34.0 / 255, blue: 51.0 / 255),
                RGB(red: 68.0 / 255, green: 85.0 / 255, blue: 102.0 / 255),
            ]
        )
    }

    /// 先頭のシャープなし・前後の空白・小文字も、#3366CC と同じに読める（`UIColor(hex:)` と同じ読み方）
    func test先頭のシャープなしと前後の空白と小文字も同じに読める() {
        assertSaved(["3366CC"], [Self.blue, Self.blueDarkened])
        assertSaved([" #3366cc "], [Self.blue, Self.blueDarkened])
        assertSaved(["#3366cc"], [Self.blue, Self.blueDarkened])
    }

    /// 8 桁は透明度を捨てて、不透明の #3366CC として読む（透明度 0x80 でも 0x00 でも同じ）
    func test8桁は透明度を捨てて不透明の色として読む() {
        assertSaved(["#3366CC80"], [Self.blue, Self.blueDarkened])
        assertSaved(["#3366CC00"], [Self.blue, Self.blueDarkened])
    }

    // MARK: - 決まり 3: 読めた色が全部 #000000 → 標準

    /// 読めた色が全部 #000000 なら、1 個でも複数でも標準（読めない文字を捨てた残りが全部黒でも同じ）
    func test読めた色が全部黒なら標準() {
        XCTAssertEqual(Backdrop.source(for: ["#000000"]), .standard, "1 個")
        XCTAssertEqual(Backdrop.source(for: ["#000000", "#000000", "#000000"]), .standard, "3 個")
        XCTAssertEqual(Backdrop.source(for: ["000000", "zzz"]), .standard, "読めない文字を捨てた残りが黒 1 個")
        // 8 桁でも透明度は使わないので、赤・緑・青が全部 0 なら黒として扱う
        XCTAssertEqual(Backdrop.source(for: ["#00000080"]), .standard, "8 桁の黒")
    }

    /// #000000 が混じるだけ（全部ではない）なら、標準にせず、保存された順のまま使う
    func test黒が混じるだけならそのまま() {
        assertSaved(["#000000", "#3366CC"], [Self.black, Self.blue])
        assertSaved(["#3366CC", "#000000"], [Self.blue, Self.black])
    }

    /// ほぼ黒（#010101）はちょうど 0 ではないので標準にしない（1 色の行になる）
    func testほぼ黒は標準にしない() {
        // 0x01 = 1 → 1/255、その 0.7 倍は 0.7/255
        assertSaved(
            ["#010101"],
            [
                RGB(red: 1.0 / 255, green: 1.0 / 255, blue: 1.0 / 255),
                RGB(red: 0.7 / 255, green: 0.7 / 255, blue: 0.7 / 255),
            ]
        )
    }

    // MARK: - colors(for:)

    /// `colors(for:)` の色の数は、`source(for:)` の色の数と合う（1 色のとき 2、5 色のとき 5、標準のとき 3）
    func test色の数がsourceの色の数と合う() {
        XCTAssertEqual(Backdrop.colors(for: ["#3366CC"]).count, 2, "1 色")
        XCTAssertEqual(Backdrop.colors(for: Self.fiveHexes).count, 5, "5 色")
        XCTAssertEqual(Backdrop.colors(for: nil).count, 3, "標準")

        // どの入力でも、source の色の数（標準なら標準の 3 色の数）と合う
        let inputs: [[String]?] = [
            nil, [], ["zzz"], ["#000000"], ["#3366CC"], ["#3366CC", "#CCFF99"], ["#000000", "#3366CC"], Self.fiveHexes,
        ]
        for input in inputs {
            let expectedCount: Int = switch Backdrop.source(for: input) {
            case .standard:
                DesignTokens.Colors.daySkyGradient.count
            case let .saved(colors):
                colors.count
            }
            XCTAssertEqual(
                Backdrop.colors(for: input).count,
                expectedCount,
                "\(String(describing: input)) の色の数"
            )
        }
    }

    /// 保存された色は、赤・緑・青を入れ違えずに `Color` になる（16 進に戻して比べる）
    ///
    /// 0.7 倍の色の 16 進は自分で計算した値: 0.14 × 255 = 35.7 → 36 = 0x24、0.28 × 255 = 71.4 → 71 = 0x47、
    /// 0.56 × 255 = 142.8 → 143 = 0x8F。どれも四捨五入の境目（.5）から離れている。
    func test保存された色は赤緑青を入れ違えずにColorになる() {
        XCTAssertEqual(Backdrop.colors(for: ["#3366CC"]).map { $0.toHexString() }, ["#3366CC", "#24478F"])
        XCTAssertEqual(Backdrop.colors(for: ["#112233", "#445566"]).map { $0.toHexString() }, ["#112233", "#445566"])
    }

    /// 8 桁の透明度があっても、`colors(for:)` の色はどれも不透明（透明度 1）
    func test保存された色のColorは不透明() {
        for input in [["#3366CC80"], ["#3366CC00"], ["#112233", "#44556600"]] {
            let colors = Backdrop.colors(for: input)
            XCTAssertFalse(colors.isEmpty, "\(input) の色が無い")
            for (index, color) in colors.enumerated() {
                var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
                XCTAssertTrue(
                    UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha),
                    "\(input)[\(index)] の成分を取り出せない"
                )
                // 許し幅（Double）と型をそろえるため、CGFloat の透明度を Double にしてから比べる
                XCTAssertEqual(Double(alpha), 1, accuracy: Self.accuracy, "\(input)[\(index)] の透明度")
            }
        }
    }

    // MARK: - Helpers

    /// `source(for:)` が `.saved` で、中の色が期待どおり（数と、赤・緑・青のそれぞれ）かを確かめる
    /// - Parameters:
    ///   - skyColors: 入力（`Post.skyColors` の形）
    ///   - expected: 期待の色の並び（上から下の順）
    private func assertSaved(
        _ skyColors: [String]?,
        _ expected: [RGB],
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let label = String(describing: skyColors)
        let source = Backdrop.source(for: skyColors)
        guard case let .saved(actual) = source else {
            XCTFail("\(label) は saved のはずが \(source) だった", file: file, line: line)
            return
        }
        XCTAssertEqual(actual.count, expected.count, "\(label) の色の数", file: file, line: line)
        for (index, (got, want)) in zip(actual, expected).enumerated() {
            XCTAssertEqual(got.red, want.red, accuracy: Self.accuracy, "\(label)[\(index)] の赤", file: file, line: line)
            XCTAssertEqual(got.green, want.green, accuracy: Self.accuracy, "\(label)[\(index)] の緑", file: file, line: line)
            XCTAssertEqual(got.blue, want.blue, accuracy: Self.accuracy, "\(label)[\(index)] の青", file: file, line: line)
        }
    }
}
