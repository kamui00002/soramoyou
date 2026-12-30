//
//  SkyGazeVoiceOver.swift
//  Soramoyou
//
//  「空を仰ぐ」の VoiceOver の「次の空」「前の空」と、進んだ先の読み上げ ⭐️（sky-gaze 6.6・要件 13.1）
//
//  VoiceOver が動いているときは、縦の払い（1 本指の上下）が読み上げの操作に取られて、ページ送りで次の空へ進めない。
//  そこで、1 ページの中身の全体を「入れ物」にして、読み上げの操作（ローター・上下の 1 本指の払い）に「次の空」「前の空」を足す
//  （design.md 154 行）。
//
//  ここに置く物:
//  - 操作の種類と名前（`SkyGazeVoiceOverStep`）: 「次の空」「前の空」（一字も変えない）
//  - 決まり（`SkyGazeVoiceOverRule`。副作用なしの関数）:
//    - 行き先: 並びの中の隣（次は +1・前は −1）。端の外・並びに無いページは nil（その側の操作は出さない）
//    - 進んだ先で読む文:
//      - 投稿のページ: 「投稿者 名前」＋札（時間帯 → 空の種類 → 場所）を「、」でつなぐ（例「投稿者 そらさん、夕方、夕焼け、東京都 渋谷区」）
//        - 言葉は重ね表示の読み上げと同じ物（`SkyGazeOverlayContent`）。ゲストは撮った人を抜く（要件 10.5）
//        - 何も無ければ「空の写真」。自分の投稿でも「投稿者 名前」（「のプロフィールを開く」は付けない＝ここは押す所ではないため）
//      - 1 巡したページ: 今ある文「すべての空を見終わりました」（`SkyGazeViewMessage.finished`。写しは作らない）
//      - 続きを読めないページ: 「続きを読み込めませんでした」（読み上げだけに使う文。画面には出さない＝要件 12.4 はボタンだけのまま）
//      - 投稿が引けないページ（余白だけ）: 知らせない
//  - 知らせの出し方（`SkyGazeVoiceOverAnnouncer`）: 差し替えられる 1 か所。実機で聞いて直すならここだけ
//  - 付け方（`SkyGazeVoiceOverPaging`。ViewModifier）: 1 ページの中身の全体に付ける。本番の画面と DEBUG の見本で同じ物を使う
//    操作は `accessibilityActions { }` で 1 回だけ付け、行き先がある側の操作だけを中に並べる（中身の側に枝を作らない＝
//    行き先の有無が変わっても、ページの中身の木を作り直さず、何枚目か・写真の読み込みの状態を消さないため）
//
//  行き先は「操作を選んだページ」から数える（VM の今のページからではない）。
//  読み上げの焦点が、縦のページ送りが木に載せている隣のページの要素に移っていても、そのページの隣へ進むため。
//
//  本番の部品なので `#if DEBUG` では包まない。
//  ⚠️ このファイルの識別子と型の名前には、DEBUG の入口の起動の引数の文字を入れない（本番の部品のため）。
//

import SwiftUI
import UIKit

// MARK: - 操作の種類

/// VoiceOver の操作の種類 ⭐️（「次の空」「前の空」）
enum SkyGazeVoiceOverStep: Equatable, CaseIterable {
    /// 次の空（並びの次のページへ）
    case next
    /// 前の空（並びの前のページへ）
    case previous

    /// 操作の名前（読み上げのローターに出る文字。2026-12-24 の決定どおり、一字も変えない）
    var actionName: String {
        switch self {
        case .next:
            "次の空"
        case .previous:
            "前の空"
        }
    }
}

// MARK: - 決まり（純関数）

/// VoiceOver の操作の決まり ⭐️（行き先と、進んだ先で読む文。副作用なし）
///
/// 単体の試験（`SkyGazeVoiceOverRuleTests`）で固定する。
enum SkyGazeVoiceOverRule {
    /// 続きを読めないページへ進んだときに読む文（読み上げだけに使う。画面には出さない＝要件 12.4 はボタンだけのまま）
    static let loadFailedAnnouncement = "続きを読み込めませんでした"
    /// 投稿のページで、撮った人も札も無いときに読む文（1 枚の中身の写真の読み上げの名前と同じ言葉）
    static let photoOnlyAnnouncement = "空の写真"
    /// 撮った人と札をつなぐ文字（読点。VoiceOver は読点で短く区切って読む）
    static let separator = "、"

    /// 操作を選んだページから、行き先のページを決める（副作用なし）
    ///
    /// - Parameters:
    ///   - page: 操作を選んだページ（この中身のページ。VM の今のページではない）
    ///   - pages: 縦のページ送りの並び（VM の `pages`）
    ///   - step: 次か前か
    /// - Returns: 行き先のページ。`page` が並びに無い・端の外なら nil（その側の操作は出さない）
    nonisolated static func destination(from page: SkyGazePage, in pages: [SkyGazePage], step: SkyGazeVoiceOverStep) -> SkyGazePage? {
        guard let index = pages.firstIndex(of: page) else { return nil }
        let target: Int = switch step {
        case .next:
            index + 1
        case .previous:
            index - 1
        }
        guard pages.indices.contains(target) else { return nil }
        return pages[target]
    }

    /// 進んだ先のページで読む文を決める（副作用なし）
    ///
    /// - Parameters:
    ///   - content: 進んだ先のページに何を出すか（`SkyGazeViewPageContent.make(page:post:)` の結果）
    ///   - author: 撮った人の公開プロフィール（`SkyGazeViewModel.author(for:)` の結果。まだ・読めない・ゲストは nil）
    ///   - viewerId: 見ている人の uid（ゲストは nil）
    /// - Returns: 読む文。知らせないなら nil（投稿が引けないページ）
    nonisolated static func announcement(for content: SkyGazeViewPageContent, author: PublicProfile?, viewerId: String?) -> String? {
        switch content {
        case let .slide(post):
            // 言葉は重ね表示と同じ決まり（撮った人を出すか・名前・札の並びと文字）から作る
            let overlay = SkyGazeOverlayContent.make(post: post, author: author, viewerId: viewerId)
            var parts: [String] = []
            if let author = overlay.author {
                // 自分の投稿でも「投稿者 名前」だけ（「のプロフィールを開く」は、押せる欄の読み上げにだけ付ける）
                parts.append(author.spokenName)
            }
            parts.append(contentsOf: overlay.tags.map(\.text))
            return parts.isEmpty ? photoOnlyAnnouncement : parts.joined(separator: separator)
        case let .ad(headline):
            // 広告だと先に分かるよう、「広告」から読む（要件 15 の 32）
            return [SkyGazeAdCardText.badge, headline ?? ""].filter { !$0.isEmpty }.joined(separator: separator)
        case .finished:
            // 画面に出している文と同じ（写しを作らない）
            return SkyGazeViewMessage.finished
        case .loadFailed:
            return loadFailedAnnouncement
        case .blank:
            // 投稿が引けないページ（並びから抜けたばかりなど）は、読むものが無いので知らせない
            return nil
        }
    }
}

// MARK: - 知らせの出し方

/// 進んだ先の文を VoiceOver に読ませる口 ⭐️（差し替えられる 1 か所）
///
/// 本番は `live`。試験や見本で、読んだ文を数えたいときは別の閉包を渡す。
struct SkyGazeVoiceOverAnnouncer {
    /// 文を読ませる
    let announce: @MainActor (String) -> Void

    /// 移ってから知らせるまで待つ時間（秒）
    ///
    /// ページ送りが行き先のページへ移り、新しいページの中身が読み上げの木に載るのを待つ。
    static let delaySeconds: Double = 0.3

    /// 本番の出し方
    ///
    /// 約 0.3 秒待ってから、次の 2 つをこの順に出す:
    /// 1. `.screenChanged`（画面の中身が大きく変わったと伝える。design.md の「画面の変化を知らせる」）。
    ///    VoiceOver は焦点を新しい画面の最初の要素へ移し、その要素を読む
    /// 2. `.announcement`（進んだ先の文）。`accessibilitySpeechQueueAnnouncement: true` を付けて「順番待ち」にする。
    ///    付けないと、1 の焦点の読み上げが始まった時点で、こちらの文が途中で切られることがある
    ///
    /// ⚠️ 実機で聞いて、文が切れる・二重に読む・焦点がおかしい所へ飛ぶなら、直すのはここだけ（待つ時間・出す順・出す物）。
    static let live = SkyGazeVoiceOverAnnouncer { text in
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(SkyGazeVoiceOverAnnouncer.delaySeconds * 1_000_000_000))
            UIAccessibility.post(notification: .screenChanged, argument: nil)
            let queued = NSAttributedString(
                string: text,
                attributes: [.accessibilitySpeechQueueAnnouncement: true]
            )
            UIAccessibility.post(notification: .announcement, argument: queued)
        }
    }
}

// MARK: - 付け方（本番の画面と DEBUG の見本で共有）

/// 1 ページの中身の全体に、VoiceOver の「次の空」「前の空」を付ける ⭐️
///
/// - 中身を「入れ物」にする（`.accessibilityElement(children: .contain)`。中の部品はそのまま読み上げの対象に残り、入れ物自体は止まらない）
/// - 入れ物に識別子を付ける（UI テストが「付いている」ことを見るため。HomeView のカードの "PostCard" と同じ作り）
/// - 行き先がある側の操作だけを出す（端では、その側の操作を出さない）
///
/// 操作は `accessibilityActions { }`（iOS 16.0 から）で 1 回だけ付け、その閉包の中で、行き先がある側の `Button` だけを並べる。
/// ⚠️ 前例（HomeView の「いいね」の操作）は `if let` で `content` の枝を分ける形だが、ここでは使わない。
///    この部品は全員のページに付くので、行き先の有無が変わる（読み足しが届く・1 巡や続きを読めないページが足される・先頭のページが抜ける）
///    たびに枝が切り替わると、ページの中身の木ごと作り直され、何枚目か・写真の読み込みの状態などが消える見込みのため。
///    `content` の側には分岐を作らず、操作の中身だけを変える。
///
/// 操作を選んだら、行き先を `move` に渡し（今のページを変える）、`announcement` が文を返したら `announcer` で読ませる。
struct SkyGazeVoiceOverPaging: ViewModifier {
    /// この中身のページ（行き先はここから数える）
    let page: SkyGazePage
    /// 縦のページ送りの並び
    let pages: [SkyGazePage]
    /// 行き先へ移す（本番は VM の `pageDidSettle`）
    let move: @MainActor (SkyGazePage) -> Void
    /// 行き先で読む文を決める（nil なら知らせない）
    let announcement: @MainActor (SkyGazePage) -> String?
    /// 文を読ませる口（既定は本番の出し方）
    var announcer: SkyGazeVoiceOverAnnouncer = .live

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(Self.identifier(for: page))
            // 操作は 1 回だけ付ける（content の枝を分けない）。出る順は 次の空 → 前の空。
            // ⚠️ SwiftUI は、この閉包に書いた順と逆の順で操作を出す（2026-12-24・シミュレーター F37CBCBC の iOS 27.0〔24A434〕で、
            //    単体の試験から測った）。出る順を 次の空 → 前の空 にするため、書く順を逆（前の空 → 次の空）にしている。
            //    ほかの iOS の版で同じ順かは未確認。順は SkyGazeVoiceOverPagingTests が見張る
            .accessibilityActions {
                if let perform = performer(for: .previous) {
                    Button(SkyGazeVoiceOverStep.previous.actionName) { perform() }
                }
                if let perform = performer(for: .next) {
                    Button(SkyGazeVoiceOverStep.next.actionName) { perform() }
                }
            }
    }

    /// 操作を選んだときの処理（行き先が無ければ nil＝その側の操作は付けない）
    ///
    /// 広告カードの「次の空へ」のボタンも、これを呼ぶ（移り方と読み上げを同じにするため）。
    func performer(for step: SkyGazeVoiceOverStep) -> (() -> Void)? {
        guard let destination = SkyGazeVoiceOverRule.destination(from: page, in: pages, step: step) else { return nil }
        // 描いたときの値を閉包に写す（選んだときに、この中身のページの隣へ進むため）
        let move = move
        let announcement = announcement
        let announcer = announcer
        return {
            move(destination)
            if let text = announcement(destination) {
                announcer.announce(text)
            }
        }
    }

    /// 入れ物の識別子（UI テストが読む）
    /// - Parameter page: この中身のページ
    /// - Returns: 投稿は "SkyGazeVoiceOver.page.<投稿の ID>"、広告カードは "…ad"、1 巡は "…finished"、続きを読めないは "…loadFailed"
    static func identifier(for page: SkyGazePage) -> String {
        switch page {
        case let .post(id):
            "SkyGazeVoiceOver.page.\(id)"
        case .ad:
            "SkyGazeVoiceOver.page.ad"
        case .finished:
            "SkyGazeVoiceOver.page.finished"
        case .loadFailed:
            "SkyGazeVoiceOver.page.loadFailed"
        }
    }
}
