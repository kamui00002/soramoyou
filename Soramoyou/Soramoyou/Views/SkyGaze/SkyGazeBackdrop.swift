//
//  SkyGazeBackdrop.swift
//  Soramoyou
//
//  「空を仰ぐ」の写真の余白に敷く、上から下へのグラデーションの色を決める純関数 ⭐️（sky-gaze 5.1）
//
//  写真は `.scaledToFit` で端を切らずに見せる（要件 4 の 1）ので、写真の外側に余白ができる。
//  その余白を、投稿に保存された空の色（`Post.skyColors`・"#RRGGBB" の文字列の配列・最大 5・nil あり）の
//  グラデーションで埋める（要件 4 の 2）。色が無いときは、ギャラリーと同じ標準の 3 色で埋める（要件 4 の 3）。
//  決まりは design.md の「写真と余白」節の表と「細かい決め」（2026-12-20）に従う。
//
//  上下の黒い薄い幕（上 25%・下 45%）は、ここでは作らない（画面の側の仕事。5.2）。
//  本番の画面でも使うので `#if DEBUG` では包まない。
//

import SwiftUI
import UIKit

// MARK: - 余白の色

/// 「空を仰ぐ」の写真の余白に敷く、上から下へのグラデーションの色を決める ⭐️
///
/// 決まり（上から順に当てる）:
/// 1. 文字を 1 つずつ色として読む。読み方は既存の `UIColor(hex:)` に任せる（`#` なし・前後の空白・小文字・8 桁も読める）。
///    読めない文字は 1 つずつ捨てる。並びは保存された順のまま。透明度は使わない（8 桁でも不透明として扱う）
/// 2. 読めた色が 0 個（nil・空の配列・全部読めない）→ 標準の 3 色
/// 3. 読めた色が全部 `#000000`（赤・緑・青が全部 0。1 個でも複数でも）→ 標準の 3 色
/// 4. 読めた色が 1 個 → その色と、赤・緑・青をそれぞれ 0.7 倍にした色、の 2 色（この順）
/// 5. 読めた色が 2 個以上 → そのまま（順も数も変えない。`#000000` が混じっていても、全部でなければそのまま）
///
/// 判断は `source(for:)` だけが持ち、`colors(for:)` はその結果を `Color` にするだけ。
/// `Color` 同士の比べは当てにしにくいので、試験は 0〜1 の数字で返る `source(for:)` を細かく見る。
/// どの actor にも縛られない（状態を持たない関数なので、単体の試験からそのまま呼べるように）。
enum SkyGazeBackdrop {
    // MARK: - Types

    /// 不透明の色（赤・緑・青。どれも 0...1）
    ///
    /// 透明度は持たない。余白はいつも不透明に塗るため（design.md「細かい決め」）。
    struct RGB: Equatable {
        /// 赤（0...1）
        let red: Double
        /// 緑（0...1）
        let green: Double
        /// 青（0...1）
        let blue: Double
    }

    /// グラデーションの色の出どころ
    enum Source: Equatable {
        /// 投稿に保存された色から作った、上から下へのグラデーションの色の並び
        ///
        /// 保存された色が 1 個のときは、その色と少し暗くした色の 2 個がここに入る。
        /// 中の並びをそのまま `Color` にすれば、グラデーションの色になる形にしておく（`colors(for:)` が判断をしないで済むように）。
        case saved([RGB])
        /// 標準の 3 色（`DesignTokens.Colors.daySkyGradient`。ギャラリーの下地と同じ）
        case standard
    }

    // MARK: - Constants

    /// 保存された色が 1 個のとき、2 色目（少し暗くした色）を作るために、赤・緑・青のそれぞれへ掛ける倍率
    ///
    /// 1 色だけだとグラデーションにならず、ただの塗りつぶしになるので、下へ向かって少し暗くなる 2 色にする。
    /// 0.7 は design.md「細かい決め」（2026-12-20・指揮）の値。
    nonisolated static let darkeningFactor: Double = 0.7

    // MARK: - Public Methods

    /// 余白のグラデーションに使う色を、上から下への順で返す（副作用なし・状態を持たない）
    /// - Parameter skyColors: 投稿に保存された空の色（`Post.skyColors`。"#RRGGBB" の文字列の配列・nil あり）
    /// - Returns: 上から下へのグラデーションの色の並び（標準のときは `DesignTokens.Colors.daySkyGradient` の 3 色）
    nonisolated static func colors(for skyColors: [String]?) -> [Color] {
        switch source(for: skyColors) {
        case .standard:
            // 標準の 3 色は数字の写しを作らず、ギャラリーの下地と同じ定数をそのまま返す（色を変えるときに 1 か所で済むように）
            DesignTokens.Colors.daySkyGradient
        case let .saved(colors):
            // 判断は済んでいるので、ここでは数字を `Color` にするだけ（透明度は付けない＝不透明）
            colors.map { Color(red: $0.red, green: $0.green, blue: $0.blue) }
        }
    }

    /// 余白のグラデーションの色の出どころを決める（判断だけ。副作用なし・状態を持たない）
    /// - Parameter skyColors: 投稿に保存された空の色（`Post.skyColors`。"#RRGGBB" の文字列の配列・nil あり）
    /// - Returns: 保存された色から作った並び（`.saved`）か、標準の 3 色（`.standard`）
    nonisolated static func source(for skyColors: [String]?) -> Source {
        // 決まり 1: 1 つずつ色として読み、読めない文字だけを捨てる（並びは保存された順のまま）
        let readable = (skyColors ?? []).compactMap { rgb(fromHex: $0) }

        // 決まり 2: 読めた色が 0 個（nil・空の配列・全部読めない）なら標準の 3 色
        guard !readable.isEmpty else { return .standard }

        // 決まり 3: 読めた色が全部 #000000 なら標準の 3 色。
        // 色の取り出しの不具合を直す前（2026-08-14 より前）の投稿は、全部 #000000 で保存されているため（2026-12-20 利用者の決定）。
        // 1 個の行（決まり 4）より前に置く。後に置くと ["#000000"] が [黒, 黒] になってしまう。
        // 本当に真っ黒な夜空の写真も標準の色になる（承知のうえ）。ほぼ黒（#010101 など）は 0 でないので、ここには入らない
        guard !readable.allSatisfy({ isPureBlack($0) }) else { return .standard }

        // 決まり 4: 読めた色が 1 個なら、その色と、少し暗くした色の 2 色（この順＝上が元の色・下が暗い色）
        if readable.count == 1, let only = readable.first {
            return .saved([only, darkened(only)])
        }

        // 決まり 5: 読めた色が 2 個以上なら、そのまま（順も数も変えない。#000000 が混じっていても、全部でなければそのまま）
        return .saved(readable)
    }

    // MARK: - Private Methods

    /// 1 つの文字を色として読む。読めなければ nil
    ///
    /// 読み方は既存の `UIColor(hex:)` に任せる（読み方の決まりを 2 か所に書かないため。`#` なし・前後の空白・小文字・8 桁も同じに読める）。
    /// 8 桁の透明度は捨てる（余白はいつも不透明に塗るため）。成分の取り出しは `UIColor.toHexString()` と同じ `getRed` を使う。
    /// - Parameter hex: 保存された 1 つの色の文字（"#RRGGBB" など）
    /// - Returns: 不透明の色。読めなければ nil
    private nonisolated static func rgb(fromHex hex: String) -> RGB? {
        guard let color = UIColor(hex: hex) else { return nil }
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        // `UIColor(hex:)` が作る色は RGB の色なので、ふつうは成分を取り出せる。取り出せなかったときは、読めない文字と同じに捨てる
        guard color.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return nil }
        return RGB(red: Double(red), green: Double(green), blue: Double(blue))
    }

    /// 赤・緑・青が全部 0（#000000）か
    ///
    /// ちょうど 0 だけを黒とみなす（#000000 は 0 / 255 なので、ちょうど 0 になる）。ほぼ黒は黒とみなさない。
    /// - Parameter color: 調べる色
    /// - Returns: 全部 0 なら true
    private nonisolated static func isPureBlack(_ color: RGB) -> Bool {
        color.red == 0 && color.green == 0 && color.blue == 0
    }

    /// 赤・緑・青をそれぞれ `darkeningFactor` 倍にした色（少し暗くした色）を返す
    /// - Parameter color: 元の色
    /// - Returns: 少し暗くした色
    private nonisolated static func darkened(_ color: RGB) -> RGB {
        RGB(
            red: color.red * darkeningFactor,
            green: color.green * darkeningFactor,
            blue: color.blue * darkeningFactor
        )
    }
}
