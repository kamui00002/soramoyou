//
//  SkyGazeChrome.swift
//  Soramoyou
//
//  「空を仰ぐ」の「空だけ表示」（重ね表示・上下の幕・何枚目かのドットを消す）の決まりと、出し入れの部品 ⭐️（sky-gaze 6.2・要件 7・13.3）
//
//  いつ消す・いつ戻すは、純関数 `SkyGazeChromeRule.isHidden(after:wasHidden:)` の 1 か所で決める（単体の試験 `SkyGazeChromeRuleTests` で固定する）。
//  画面（本番の `SkyGazeView`・DEBUG の写真の見本）は、起きたこと（`SkyGazeChromeEvent`）を渡して結果を受け取るだけにする。
//
//  決まり（2026-12-23 利用者・指揮の決定。tasks.md の 6.2）:
//  - 投稿のページで 1 回押すと反転する。投稿のページでないページでは、押しても変えない
//  - VoiceOver が動いている間は、押しても消さない（要件 7.4）
//  - 消したまま次の投稿のページへ進んでも、消したまま（要件 7.3）
//  - 必ず戻す: 画面が消えた／アプリがバックグラウンドへ入った（.inactive では戻さない）／VoiceOver が入った／
//    投稿のページでないページ（1 巡した・続きを読めない・投稿が引けない余白だけ）に止まった／画面の全体が読み込み中・0 件・失敗になった。
//    戻した後は出たまま（また押せば消える）
//
//  出し入れはふわっと 0.2 秒（濃さだけ。位置は動かさないので、「視差効果を減らす」がオンでも同じ動き。要件 13.3）。
//  消えている間は指も受けず、読み上げからも外す（見えないボタンが押せないように）。
//
//  本番の画面でも使うので `#if DEBUG` では包まない。
//  ⚠️ 型の名前と識別子には、DEBUG の入口の起動の引数の文字を入れない（`SkyGazeView.swift` の冒頭と同じ決まり）。
//

import SwiftUI
import UIKit

// MARK: - ページの種類

/// 「空だけ表示」から見たページの種類（投稿のページか、それ以外か）
enum SkyGazeChromePageKind: Equatable {
    /// 投稿のページ（本物の 1 枚の中身が出ている）
    case post
    /// 広告カード（要件 15 の 31。押しても変えず、来ても今のまま）
    case ad
    /// 投稿のページでない（1 巡した・続きを読めない・投稿が引けない余白だけ）
    case other

    /// 1 ページに出すものから、種類を決める（副作用なし）
    /// - Parameter content: 1 ページに出すもの（今のページが無ければ nil）
    /// - Returns: 投稿の 1 枚の中身なら `.post`、それ以外（無いも含む）は `.other`
    nonisolated static func make(_ content: SkyGazeViewPageContent?) -> SkyGazeChromePageKind {
        guard let content else { return .other }
        switch content {
        case .slide:
            return .post
        case .ad:
            return .ad
        case .blank, .finished, .loadFailed:
            return .other
        }
    }
}

// MARK: - 起きたこと

/// 「空だけ表示」を決め直すきっかけ
enum SkyGazeChromeEvent {
    /// ページの空いている所（写真・余白）を 1 回押した
    /// - pageKind: 押したページの種類
    /// - isVoiceOverRunning: 押したときに VoiceOver が動いているか
    case tap(pageKind: SkyGazeChromePageKind, isVoiceOverRunning: Bool)
    /// 今のページが変わった（止まったページの種類）
    case pageChanged(SkyGazeChromePageKind)
    /// 画面の全体に出すものが変わった
    case screenChanged(SkyGazeViewContent)
    /// 画面が消えた（別のタブへ移った など）
    case disappeared
    /// アプリの状態が変わった
    case scenePhaseChanged(ScenePhase)
    /// VoiceOver が入った・切れた
    case voiceOverChanged(isRunning: Bool)
}

// MARK: - 決まり（純関数）

/// 「空だけ表示」の決まり ⭐️（いつ消す・いつ戻すは、ここ 1 か所）
enum SkyGazeChromeRule {
    /// 出し入れの時間（秒。2026-12-23 利用者の決定）
    static let fadeDuration: Double = 0.2

    /// 起きたことの後に、空だけ表示（重ね表示などを消している）か
    /// - Parameters:
    ///   - event: 起きたこと
    ///   - wasHidden: 起きる前に消していたか
    /// - Returns: 起きた後に消しているか
    nonisolated static func isHidden(after event: SkyGazeChromeEvent, wasHidden: Bool) -> Bool {
        switch event {
        case let .tap(pageKind, isVoiceOverRunning):
            // 投稿のページでないページでは、押しても変えない
            guard pageKind == .post else { return wasHidden }
            // VoiceOver が動いている間は消さない（要件 7.4）。消えていれば戻す側にだけ倒す
            if isVoiceOverRunning {
                return false
            }
            return !wasHidden
        case let .pageChanged(pageKind):
            // 次の投稿・広告カードへ進んでも消したまま（要件 7.3・15.31）。どちらでもないページに止まったら戻す
            return pageKind == .other ? false : wasHidden
        case let .screenChanged(content):
            // 投稿を出せる間だけ、今の状態を保つ。読み込み中・0 件・失敗になったら戻す
            return content == .pages ? wasHidden : false
        case .disappeared:
            // 画面が消えたら戻す（タブバーが消えたまま動けなくなるのを防ぐ）
            return false
        case let .scenePhaseChanged(phase):
            // バックグラウンドへ入ったときだけ戻す（通知センターやアプリの切り替えを覗いた .inactive では戻さない）
            return phase == .background ? false : wasHidden
        case let .voiceOverChanged(isRunning):
            // VoiceOver が入ったら戻す。切れたときは今のまま（入っている間は消えていないので、実際は出たまま）
            return isRunning ? false : wasHidden
        }
    }
}

// MARK: - 出し入れの見た目

/// 空だけ表示で消す物に付ける出し入れ（濃さだけを 0.2 秒で変える。消えている間は指を受けず、読み上げからも外す）
///
/// 位置・大きさは変えないので、「視差効果を減らす」がオンでも同じ動きにする（大きな動きを使わない。要件 13.3）。
/// 木からは外さない（外すと、出し入れのたびに中の状態＝ボタンの弾み待ちなどが捨てられるため）。
struct SkyGazeChromeFade: ViewModifier {
    /// 消しているか
    let isHidden: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isHidden ? 0 : 1)
            // 消えている間は指を受けない（見えないボタンが押せてはいけない）。指は下の写真へ届く
            .allowsHitTesting(!isHidden)
            .accessibilityHidden(isHidden)
            .animation(.easeInOut(duration: SkyGazeChromeRule.fadeDuration), value: isHidden)
    }
}

// MARK: - 必ず戻すきっかけ

/// 空だけ表示を「必ず戻す」きっかけを見張る部品（画面が消えた・バックグラウンド・VoiceOver・ページ・画面の全体）
///
/// 本番の `SkyGazeView` と DEBUG の写真の見本の両方が付ける（見張る所を 2 か所に書かないため）。
/// どのきっかけでも、決め直すのは `SkyGazeChromeRule` だけ。値が変わるときだけ書き込む（同じ値を書いて描き直しを起こさない）。
struct SkyGazeChromeAutoReveal: ViewModifier {
    /// 空だけ表示か（持ち主は外）
    @Binding var isChromeHidden: Bool
    /// 画面の全体に出すもの
    let screenContent: SkyGazeViewContent
    /// 今のページの種類
    let pageKind: SkyGazeChromePageKind

    /// アプリの状態（バックグラウンドへ入ったかを見る）
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .onChange(of: pageKind) { newKind in
                apply(.pageChanged(newKind))
            }
            .onChange(of: screenContent) { newContent in
                apply(.screenChanged(newContent))
            }
            .onChange(of: scenePhase) { newPhase in
                apply(.scenePhaseChanged(newPhase))
            }
            .onReceive(NotificationCenter.default.publisher(for: UIAccessibility.voiceOverStatusDidChangeNotification)) { _ in
                apply(.voiceOverChanged(isRunning: UIAccessibility.isVoiceOverRunning))
            }
            .onDisappear {
                apply(.disappeared)
            }
    }

    /// 決まりで決め直し、変わるときだけ書き込む
    private func apply(_ event: SkyGazeChromeEvent) {
        let next = SkyGazeChromeRule.isHidden(after: event, wasHidden: isChromeHidden)
        if next != isChromeHidden {
            isChromeHidden = next
        }
    }
}

// MARK: - 1 回押し

/// ページの空いている所（写真・余白）の 1 回押しを付ける部品（押したときの処理が無ければ何も付けない）
///
/// 付ける場所は、写真 1 枚の層（`SkyGazeSlidePhotoView`）。複数枚の投稿では、横めくりの各ページの中になる。
/// 横めくり・縦のページ送りのスクロールは、この層より外側（先祖）にあるので、ここで 1 回押しを受けても払いは止まらない
/// （6.1 で、横めくりより上に重ねた SwiftUI が指を受けると横の払いが止まると分かったため、上には重ねない）。
/// 中のボタン（「やり直す」）は、子の方が先に指を受けるので、ボタンを押しても切り替わらない。
struct SkyGazeChromeTap: ViewModifier {
    /// 押したときの処理（nil なら何も付けない＝今までと同じ木）
    let onTap: (() -> Void)?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let onTap {
            content
                // 層を受け取った大きさいっぱいに広げる（写真が読めなかったページでは、層の中身が「やり直す」の板だけになり、
                // 広げないと押せる範囲が板の大きさまで縮むため。中身は真ん中のまま）
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // 写真の外の余白（同じ層の中の空いた所）も押せるよう、層の四角全体を押せる形にする
                .contentShape(Rectangle())
                .onTapGesture(perform: onTap)
        } else {
            content
        }
    }
}
