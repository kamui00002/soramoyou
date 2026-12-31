//
//  SkyGazeActionPanel.swift
//  Soramoyou
//
//  「空を仰ぐ」の「文（無くてもよい）＋ボタン」を 1 枚の半透明の黒い板に載せる部品 ⭐️（sky-gaze 6.1）
//
//  5.4 までは、同じ見た目が 2 か所に別々に書いてあった（PR 2 のレビュー・2026-12-23）。
//  - 1 枚の中身（`SkyGazeSlideView`）の、写真が読めなかったときの「写真を読み込めませんでした」＋「やり直す」
//  - 画面の状態（`SkyGazeView`）の「やり直す」「新しい順番で見る」（ボタンだけを板に載せていた）
//  利用者の決定（2026-12-23）で、見た目は今の形のまま変えずに、この 1 つの部品にまとめた。
//  見た目の数（白い文字・白い縁の丸い枠・44pt 四方以上・後ろに `Color.black.opacity(0.35)`・角 14）は、
//  まとめる前の 2 か所と同じ値をそのまま写している。
//
//  識別子は呼び手から受け取る（UI テストが今の識別子を読んでいるので、ここでは決めない）。
//  板とボタン以外の所は指を受けない（板の外の縦の払いは、外の縦のページ送りへ届く）。
//  本番の画面でも使うので `#if DEBUG` では包まない。
//  ⚠️ 型の名前と識別子には、DEBUG の入口の起動の引数の文字を入れない（`SkyGazeView.swift` の冒頭と同じ決まり）。
//

import SwiftUI

// MARK: - 部品

/// 「文（無くてもよい）＋ボタン」を 1 枚の半透明の黒い板に載せる部品 ⭐️
///
/// 明るい空の色・写真の上でも白い文字が読めるよう、後ろに半透明の黒い板を敷く。
struct SkyGazeActionPanel: View {
    // MARK: - Types

    /// 板に載せる文（文と、その識別子を組で持つ。文だけあって識別子が無い、を作らないため）
    struct Message {
        /// 文
        let text: String
        /// UI テストが読む識別子
        let identifier: String
    }

    // MARK: - Properties

    /// ボタンの上に出す文（nil ならボタンだけ）
    let message: Message?
    /// ボタンの文字（読み上げの名前にも使う）
    let buttonTitle: String
    /// ボタンの識別子（UI テストが読む）
    let buttonIdentifier: String
    /// ボタンを押したときの処理
    let action: () -> Void

    // MARK: - Initialization

    /// 初期化
    /// - Parameters:
    ///   - message: ボタンの上に出す文（nil ならボタンだけ）
    ///   - buttonTitle: ボタンの文字（読み上げの名前にも使う）
    ///   - buttonIdentifier: ボタンの識別子
    ///   - action: ボタンを押したときの処理
    init(
        message: Message? = nil,
        buttonTitle: String,
        buttonIdentifier: String,
        action: @escaping () -> Void
    ) {
        self.message = message
        self.buttonTitle = buttonTitle
        self.buttonIdentifier = buttonIdentifier
        self.action = action
    }

    // MARK: - Body

    var body: some View {
        // 文とボタンの間は 12pt（まとめる前の 1 枚の中身の失敗の表示と同じ）。
        // 文が無いときは中身がボタン 1 つになるので、まとめる前の「ボタンだけを板に載せた形」と同じ大きさになる
        VStack(spacing: 12) {
            if let message {
                Text(message.text)
                    .font(.callout.weight(.semibold))
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier(message.identifier)
            }
            button
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        // 明るい空の色・写真の上でも白い文字が読めるよう、半透明の黒を敷く
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(Color.black.opacity(0.35))
        )
        .padding(.horizontal, 32)
    }

    // MARK: - Subviews

    /// ボタン（白い文字・白い縁の丸い枠・44pt 四方以上）
    private var button: some View {
        Button(action: action) {
            Text(buttonTitle)
                .font(.callout.weight(.semibold))
                .foregroundColor(.white)
                .padding(.horizontal, 20)
                // 指で押しやすい大きさ（44pt 四方以上）にする
                .frame(minWidth: 44, minHeight: 44)
                .overlay(
                    Capsule()
                        .stroke(Color.white.opacity(0.9), lineWidth: 1.5)
                )
                .contentShape(Capsule())
        }
        .accessibilityLabel(buttonTitle)
        .accessibilityIdentifier(buttonIdentifier)
    }
}
