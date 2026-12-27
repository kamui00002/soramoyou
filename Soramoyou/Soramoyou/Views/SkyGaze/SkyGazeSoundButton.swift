//
//  SkyGazeSoundButton.swift
//  Soramoyou
//
//  「空を仰ぐ」の曲名と音のボタン、それと、画面の動きを音の部品へ伝える配線 ⭐️（sky-gaze 7.3・要件 9）
//
//  ここに置く物:
//  - 重ね表示に出す曲の値（`SkyGazeOverlaySound`）: 曲名と、音のボタンの見た目。見た目は純関数で決める
//  - 曲名と音のボタンの部品（`SkyGazeSoundRow`）: 重ね表示（`SkyGazeOverlay`）が左下の札の下に置く
//  - 曲名を引く範囲の決まり（`SkyGazeSoundPlan`）: 今のページと前後 1 枚ずつ
//  - 鳴らす合図を送ってよいかの決まり（`SkyGazeSoundGate`）: 画面が見えている間に起きたページの変化だけ送る
//  - 画面の動きを音の部品へ伝える配線（`SkyGazeSoundWiring`）: 本番の画面と DEBUG の見本が同じ物を付ける
//
//  いつ鳴らすか・いつ止めるかの中身は `SkyGazeSoundController` が決める。ここは合図を渡すだけ。
//  曲だけの絞り込み・次の曲へ送るボタン・曲の一覧は作らない（要件 9.13）。
//
//  本番の画面でも使うので `#if DEBUG` では包まない。
//  ⚠️ 型の名前と識別子には、DEBUG の入口の起動の引数の文字を入れない（`SkyGazeView.swift` の冒頭と同じ決まり）。
//

import SwiftUI

// 失敗を VoiceOver に知らせる口（`UIAccessibility.post`）のため
import UIKit

// MARK: - 重ね表示に出す曲の値

/// 重ね表示に出す曲の値（曲名と、音のボタンの見た目） ⭐️
///
/// 縦のページの中では環境や音の部品を直に読まず、この値だけを受け取る（`SkyGazeOverlay.swift` の冒頭の説明）。
struct SkyGazeOverlaySound: Equatable {
    // MARK: - Properties

    /// 曲名
    let title: String
    /// 音のボタンの見た目（投稿の詳細の曲のボタンと同じ 4 つ）
    let display: PostMusicButtonModel.Display

    // MARK: - 決める

    /// 投稿の曲の ID から、重ね表示に出す値を作る
    /// - Parameters:
    ///   - trackId: 投稿に付いた曲の ID
    ///   - controller: 音の部品（引けた曲と、再生の状態を読む）
    /// - Returns: 出す値。曲が無い・まだ引いていない・取り下げ済み・引けなかったは nil（曲名もボタンも出さない）
    @MainActor
    static func make(trackId: String?, controller: SkyGazeSoundController) -> SkyGazeOverlaySound? {
        guard let track = controller.track(id: trackId) else { return nil }
        return SkyGazeOverlaySound(
            title: track.title,
            display: display(
                for: track,
                playerState: controller.playerState,
                isOwnPlaybackActive: controller.isOwnPlaybackActive(trackId: track.id)
            )
        )
    }

    /// 再生の部品の状態と「自分が鳴らしているか」から、音のボタンの見た目を決める（副作用なし）
    ///
    /// - 自分が鳴らしていない: この曲の失敗なら `.failed`、それ以外は `.stopped`。
    ///   ほかの画面が同じ曲を鳴らしていても「音を出す」に見せる（押すと頭から鳴らし直す動きと合わせるため）
    /// - 自分が鳴らしている: この曲が鳴っていれば `.playing`、それ以外（用意中・まだ頼んでいない）は `.loading`
    /// - Parameters:
    ///   - track: 投稿の曲
    ///   - playerState: 再生の部品の状態
    ///   - isOwnPlaybackActive: その曲を「空を仰ぐ」が鳴らしている（用意している・これから頼む）か
    @MainActor
    static func display(
        for track: MusicTrack,
        playerState: MusicPlayer.State,
        isOwnPlaybackActive: Bool
    ) -> PostMusicButtonModel.Display {
        if isOwnPlaybackActive {
            return playerState == .playing(trackId: track.id) ? .playing : .loading
        }
        return playerState == .failed(trackId: track.id) ? .failed : .stopped
    }

    /// 音のボタンの読み上げの名前（押すと何が起きるか）
    static func buttonAccessibilityLabel(display: PostMusicButtonModel.Display) -> String {
        switch display {
        case .stopped, .failed:
            "音を出す"
        case .loading, .playing:
            "音を止める"
        }
    }

    /// 曲名の読み上げの名前（曲名だけだと何の文字か分からないので、頭に「曲」を付ける）
    static func titleAccessibilityLabel(title: String) -> String {
        "曲 \(title)"
    }
}

// MARK: - 曲名と音のボタン

/// 曲名と音のボタン ⭐️（重ね表示の左下・札の下）
///
/// 指を受けるのはボタンだけ。曲名と失敗の文は `allowsHitTesting(false)` にして、その上から始めた縦・横の払いを下の写真へ届ける。
struct SkyGazeSoundRow: View {
    // MARK: - Properties

    /// この 1 枚の投稿の ID（識別子に入れる。前後のページも木に載るので、隣のボタンと取り違えないため）
    let postID: String
    /// 出す値
    let sound: SkyGazeOverlaySound
    /// 音のボタンを押したとき
    let onTap: () -> Void

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: SkyGazeOverlayMetrics.leftColumnSpacing) {
            // 失敗の文はボタンの上に置く。左下の欄は下の端にそろえているので、
            // 下に置くと、文が出入りするたびにボタンが動き、押し直そうとした指から逃げるため
            if sound.display == .failed {
                failureText
            }
            HStack(spacing: SkyGazeOverlayMetrics.tagSpacing) {
                titleChip
                button
            }
        }
    }

    // MARK: - Subviews

    /// 「♪ 曲名」（札と同じ見た目。1 行で、長ければ切る）
    private var titleChip: some View {
        Text("♪ \(sound.title)")
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .foregroundColor(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(Color.black.opacity(SkyGazeOverlayMetrics.tagBackgroundOpacity))
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(SkyGazeOverlaySound.titleAccessibilityLabel(title: sound.title))
            .accessibilityAddTraits(.isStaticText)
            .accessibilityIdentifier(Self.titleIdentifier(postID: postID))
            .allowsHitTesting(false)
    }

    /// 音のボタン（見た目の数は、右の列のボタンと同じ）
    private var button: some View {
        Button(action: onTap) {
            icon
                .font(PostReactionOverlayMetrics.iconFont)
                .foregroundColor(.white)
                .shadow(
                    color: PostReactionOverlayMetrics.shadowColor,
                    radius: PostReactionOverlayMetrics.shadowRadius,
                    x: 0,
                    y: PostReactionOverlayMetrics.shadowYOffset
                )
                // 44pt 四方の枠と contentShape は label の中に付ける（押せる範囲を広げるため）
                .frame(minWidth: PostReactionOverlayMetrics.minTapSize, minHeight: PostReactionOverlayMetrics.minTapSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(SkyGazeOverlaySound.buttonAccessibilityLabel(display: sound.display))
        // 音声を用意している間だけ「読み込み中」を添える（くるくるは目でしか分からないため。投稿の詳細のボタンと同じ決まり）
        .accessibilityValue(PostMusicButtonModel.accessibilityValue(display: sound.display))
        .accessibilityIdentifier(Self.buttonIdentifier(postID: postID))
    }

    /// ボタンの記号（鳴っていない＝斜線つきのスピーカー・鳴っている＝スピーカー・用意中＝くるくる）
    @ViewBuilder
    private var icon: some View {
        switch sound.display {
        case .stopped, .failed:
            Image(systemName: "speaker.slash.fill")
        case .playing:
            Image(systemName: "speaker.wave.2.fill")
        case .loading:
            ProgressView()
                .progressViewStyle(.circular)
                .tint(.white)
        }
    }

    /// 音声を用意できなかったときの文（投稿の詳細と同じ文。約 3 秒で消えるのは再生の部品の動き）
    private var failureText: some View {
        Text(PostMusicButtonModel.failureMessage)
            .font(.caption.weight(.semibold))
            .foregroundColor(.white)
            // 長い文なので、文字が最大の設定でも、左下の欄（画面の半分弱）を埋めない大きさで止める。
            // VoiceOver には配線（`SkyGazeSoundWiring`）が読み上げでも伝える
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.black.opacity(SkyGazeOverlayMetrics.tagBackgroundOpacity))
            )
            .accessibilityIdentifier(Self.failureIdentifier(postID: postID))
            .allowsHitTesting(false)
    }

    // MARK: - 識別子（UI テストが読む）

    /// 曲名
    static func titleIdentifier(postID: String) -> String {
        "skyGazeSoundTitle.\(postID)"
    }

    /// 音のボタン
    static func buttonIdentifier(postID: String) -> String {
        "skyGazeSoundButton.\(postID)"
    }

    /// 失敗の文
    static func failureIdentifier(postID: String) -> String {
        "skyGazeSoundFailure.\(postID)"
    }
}

// MARK: - 曲名を引く範囲

/// どの投稿の曲名を引いておくかの決まり ⭐️（純関数）
enum SkyGazeSoundPlan {
    /// 今のページと前後 1 枚ずつの、投稿の曲の ID（並びの順・重なりは 1 回だけ）
    ///
    /// 前後も引くのは、払って着いたときに曲名がもう出ているようにするため（写真の先読みと同じ考え）。引くのは曲の情報だけで、音声は読まない。
    /// - Parameters:
    ///   - pages: 並び
    ///   - currentPage: 今のページ
    ///   - post: ページから投稿を引く口（`SkyGazeViewModel.post(for:)` と同じ形）
    /// - Returns: 曲の ID。今のページが無い・並びに無いなら空
    static func nearbyTrackIds(
        pages: [SkyGazePage],
        currentPage: SkyGazePage?,
        post: (SkyGazePage) -> Post?
    ) -> [String] {
        guard let currentPage, let index = pages.firstIndex(of: currentPage) else { return [] }
        var trackIds: [String] = []
        for page in pages[max(0, index - 1) ... min(pages.count - 1, index + 1)] {
            guard let trackId = post(page)?.musicTrackId, !trackIds.contains(trackId) else { continue }
            trackIds.append(trackId)
        }
        return trackIds
    }
}

// MARK: - 鳴らす合図を送ってよいか

/// 鳴らす合図（ページが止まった）を音の部品へ送ってよいかの決まり ⭐️（純関数）
///
/// 今のページは、利用者が払わなくても変わることがある。例えば「詳しく見る」の中で投稿者をブロックすると、
/// 詳細の後ろで今のページが次へ移る。そこで合図を送ると、音オンなら、見えていない画面の曲が鳴り出してしまう（要件 9.8・9.9）。
enum SkyGazeSoundGate {
    /// 配線から見た画面の状況
    ///
    /// ページと「見えているか」を 1 つの値にまとめる。別々に見張ると、同時に変わったときにどちらが先に届くかで結果が変わるため
    struct Situation: Equatable {
        /// 今のページ
        let page: SkyGazePage?
        /// 画面に出ているか（`onAppear` から `onDisappear` までの間）
        let isVisible: Bool
        /// 全面の画面を重ねているか（閉じる動きが終わるまでは、重ねている扱い）。
        /// 画面自身が重ねる分（プロフィール・詳しく見る）と、持ち主の側が重ねる分（そらとも・お知らせ）を合わせた値
        let isCovered: Bool
        /// アプリがバックグラウンドにいるか（通知センターなどを覗いた `.inactive` は含めない）
        let isBackground: Bool

        /// 鳴らしてよい状況か
        var canPlay: Bool {
            isVisible && !isCovered && !isBackground
        }
    }

    /// 鳴らす合図を送るか
    ///
    /// 前の状況も見るのは、「覆いが外れるのと同時にページが変わった」を、戻っただけで鳴り出す動きにしないため。
    /// 見えていない間に移った分は、後から送り直すこともしない（次へ進むか音のボタンを押すまで鳴らさない。要件 9.9）
    /// - Parameters:
    ///   - old: 前の状況（出た直後など、知らないときは nil）
    ///   - new: 新しい状況
    /// - Returns: 前の状況があり、前も後も鳴らしてよい状況で、ページが変わったときだけ true
    static func shouldSignalSettle(from old: Situation?, to new: Situation) -> Bool {
        guard let old else { return false }
        return old.canPlay && new.canPlay && old.page != new.page
    }

    /// 合図は送らずに、自分が鳴らしている曲だけ止めるか
    ///
    /// 前の状況を知らないと、ページが変わったかどうかが分からない。例えば「裏から戻る → 音のボタンを押す → 払う」で、
    /// 戻ったことが配線に届いていなければ、払ったときに初めて状況が届く。合図を送らないだけだと、払ったのに前の曲が鳴り続ける（要件 9.5）。
    /// 次の曲を鳴らすのではなく止めるだけにするのは、戻っただけのときと見分けられないため（要件 9.9。黙る側にしか働かない）
    ///
    /// 前の状況を知っていても、合図を送れない状況でページが変わったら、同じ理由で止める。例えば、全面の画面を重ねた印が下りないまま
    /// 音のボタンを押して払うと、合図は送られず、前の曲だけが残る。
    /// ページが変わったときだけに絞るのは、覆いが外れただけで、音のボタンで鳴らした曲まで切らないため
    /// - Parameters:
    ///   - old: 前の状況（出た直後など、知らないときは nil）
    ///   - new: 新しい状況
    /// - Returns: 前の状況を知らなければ、鳴らしてよい状況になったときだけ true。
    ///   知っていれば、ページが変わり、前か後のどちらかが鳴らしてはいけない状況のときだけ true（`shouldSignalSettle` と同時に true にはならない）
    static func shouldStopOwnPlayback(from old: Situation?, to new: Situation) -> Bool {
        guard let old else { return new.canPlay }
        return old.page != new.page && !(old.canPlay && new.canPlay)
    }

    /// 曲を用意できなかったことを、読み上げで伝えるか
    ///
    /// 画面に出ているかも見るのは、ゲストのタブが標準の TabView で、別のタブへ移っても画面が裏に残るため（sky-gaze 8.3）。
    /// 再生の部品はアプリで 1 つなので、ほかのタブの詳細画面で同じ曲が失敗すると、裏の画面にも届く。
    /// 詳細画面は自分で読み上げるので、ここでも読むと二重になる
    /// - Parameters:
    ///   - failedTrackId: 用意できなかった曲の ID
    ///   - currentTrackId: 今のページの投稿の曲の ID（曲が無ければ nil）
    ///   - isVisible: 画面に出ているか
    ///   - isCovered: 全面の画面を重ねているか（閉じる動きが終わるまでは、重ねている扱い）
    /// - Returns: 画面に出ていて、覆われておらず、今のページの曲のときだけ true
    static func shouldAnnounceFailure(
        failedTrackId: String,
        currentTrackId: String?,
        isVisible: Bool,
        isCovered: Bool
    ) -> Bool {
        isVisible && !isCovered && failedTrackId == currentTrackId
    }
}

// MARK: - 持ち主の側が重ねる全面の画面

/// 画面の持ち主（タブの側）が重ねる全面の画面の状態 ⭐️（sky-gaze 8.1・要件 9.8）
///
/// そらとも・お知らせ（What's New）の全面の画面は、「空を仰ぐ」の画面でなくタブの側が重ねる。
/// 全面で重ねても下の `onDisappear` は呼ばれない（2026-12-10 の実測）ので、画面は自分では気づけず、持ち主から受け取る。
/// 「覆われているか」だけでなく回数も要るのは、閉じる動きの終わりが `onDismiss` でしか分からないため（`SkyGazeSoundWiring` の `isCoverLatched`）。
/// 2 つを 1 つの値にまとめるのは、片方だけ渡し忘れるのを防ぐため
struct SkyGazeHostCover: Equatable {
    /// 全面の画面を重ねているか
    let isCovered: Bool
    /// 全面の画面が閉じ終わった（`onDismiss` が呼ばれた）回数。持ち主は数えて渡すだけでよい
    let dismissCount: Int

    /// 何も重ねていない（全面の画面を持たない持ち主が渡す）
    static let none = SkyGazeHostCover(isCovered: false, dismissCount: 0)

    /// 画面自身が重ねる分と、持ち主の側が重ねる分を合わせる（副作用なし）
    ///
    /// 音の配線の口は 1 組のままにし、合わせ方をここ 1 か所に置いて単体の試験で固定する。
    /// 回数を和にするのは、配線が見るのは「数が変わったか」だけで、どちらが閉じ終わっても変わる必要があるため
    /// （大きい方を取ると、小さい側が進んでも変わらず、閉じ終わったことが伝わらない）
    /// - Parameters:
    ///   - ownIsCovered: 画面自身が全面の画面（プロフィール・詳しく見る）を重ねているか
    ///   - ownDismissCount: 画面自身の全面の画面が閉じ終わった回数
    ///   - host: 持ち主の側の状態
    /// - Returns: 合わせた状態
    nonisolated static func merged(ownIsCovered: Bool, ownDismissCount: Int, host: SkyGazeHostCover) -> SkyGazeHostCover {
        SkyGazeHostCover(
            isCovered: ownIsCovered || host.isCovered,
            dismissCount: ownDismissCount + host.dismissCount
        )
    }
}

// MARK: - 画面の動きを音の部品へ伝える

/// 画面の動き（ページが変わった・消えた・全面の画面を重ねた・閉じた）を音の部品へ伝える ⭐️
///
/// 本番の `SkyGazeView` と DEBUG の見本の両方が付ける（伝える所を 2 か所に書かないため。`SkyGazeChromeAutoReveal` と同じ考え）。
/// 出たとき・画面に戻ったときには、曲名を引くだけで、鳴らす合図は送らない（要件 9.9）。
/// ページが変わった合図も、画面に出ていて、全面の画面で覆われておらず、バックグラウンドでない間の変化だけを送る（`SkyGazeSoundGate`）。
/// 見えていない間に移ったページは、戻っても鳴らさない。
/// コメントのシートを開いたことは受け取らない（鳴っている曲を止めない。要件 8.4）。
struct SkyGazeSoundWiring: ViewModifier {
    // MARK: - Types

    /// 曲名を引き直すきっかけ
    ///
    /// ページも入れるのは、曲の ID の並びが同じままページだけ進んだときにも、前に引けなかった曲を引き直すため
    private struct LookUpTarget: Equatable {
        let page: SkyGazePage?
        let trackIds: [String]
    }

    // MARK: - Properties

    /// 音の部品（持ち主は外）
    @ObservedObject var sound: SkyGazeSoundController
    /// 今のページ
    let currentPage: SkyGazePage?
    /// 曲名を引いておく曲の ID（`SkyGazeSoundPlan.nearbyTrackIds` の結果）
    let nearbyTrackIds: [String]
    /// 全面の画面を重ねているか。
    /// 画面自身が重ねる分（プロフィール・詳しく見る）と、持ち主の側が重ねる分（そらとも・お知らせ）を合わせた値を受け取る
    /// （合わせ方は `SkyGazeHostCover.merged`）。
    /// 全面で重ねても下の `onDisappear` は呼ばれない（2026-12-10 の実測）ので、画面の側から受け取る。
    /// 画面の側は、開いている物を持つ束縛が nil でないか、で決める（閉じる動きの終わりは下の `coverDismissCount` で知らせる）
    let isCovered: Bool
    /// 全面の画面が閉じ終わった（`onDismiss` が呼ばれた）回数。画面の側は数えて渡すだけで、使い方はこの配線が決める。
    /// 既定の値は付けない（渡し忘れると組めない）
    let coverDismissCount: Int
    /// ページから、投稿の曲の ID を引く口（投稿でないページ・曲なしは nil）
    ///
    /// 値でなく口で受け取る。iOS 16 の形の `onChange` では、変わる前に作ったクロージャが動くことがあり、
    /// 「今のページの曲の ID」を値で持つと、前のページの曲を渡してしまうおそれがあるため。
    let trackId: (SkyGazePage) -> String?
    /// ページの投稿が、見ている人の投稿かを引く口（計測の項目に使う。口で受け取る理由は、すぐ上と同じ）
    let isOwnPost: (SkyGazePage) -> Bool

    /// アプリの状態（閉じたかを見る）
    @Environment(\.scenePhase) private var scenePhase

    /// 画面に出ているか（`onAppear` から `onDisappear` までの間）
    @State private var isVisible = false
    /// 最後に見た画面の状況（まだ見ていない・画面が消えた後は nil）
    ///
    /// 前の状況は、`onChange` のクロージャが捕まえた値でなく、ここから読む。iOS 16 の形の `onChange` では
    /// 変わる前に作ったクロージャが動くことがあり、捕まえた値だと、それが前の物か後の物かをあてにできないため
    @State private var lastSituation: SkyGazeSoundGate.Situation?
    /// 全面の画面を重ねてから、閉じ終わるまでの印
    ///
    /// 渡される `isCovered` は、閉じる動きの「始まり」で false になる（束縛がそこで nil になるため）。
    /// 詳細の中で投稿者をブロックすると、閉じ始めた後の Task で今のページが次へ移る。`isCovered` だけで見ると、
    /// それを「見えている間の変化」と取り違え、戻っただけで次の曲が鳴り出すおそれがある（要件 9.9）。
    /// そこで、閉じる動きが終わる（`coverDismissCount` が変わる）まで、覆われている扱いを延ばす。
    /// 延ばすだけなので、合図を減らす（黙る）側にしか働かない。
    /// 本番の画面と見本に同じ理屈を 2 回書かないよう、ここ 1 か所に置く（UI テストは、見本を通してこの理屈を見張る）
    @State private var isCoverLatched = false

    /// 全面の画面で覆われている扱いか（重ねている間と、閉じる動きが終わるまで）
    private var isCoveredUntilDismissed: Bool {
        isCovered || isCoverLatched
    }

    /// 今の画面の状況
    private var situation: SkyGazeSoundGate.Situation {
        SkyGazeSoundGate.Situation(
            page: currentPage,
            isVisible: isVisible,
            isCovered: isCoveredUntilDismissed,
            isBackground: scenePhase == .background
        )
    }

    // MARK: - Body

    func body(content: Content) -> some View {
        content
            .onAppear {
                // 曲名を引くだけ。ここでは鳴らさない（画面に戻っただけで鳴り出さないため）
                sound.lookUpTitles(for: nearbyTrackIds)
                // これで下の状況が変わり、`lastSituation` に「出ている」が入る
                isVisible = true
            }
            .onChange(of: LookUpTarget(page: currentPage, trackIds: nearbyTrackIds)) { target in
                sound.lookUpTitles(for: target.trackIds)
            }
            // 曲の ID でなくページで見る（隣どうしが同じ曲でも、進むたびに頭から鳴らすため）。
            // ページだけでなく状況ごと見張り、見えている間に変わったときだけ合図を送る
            .onChange(of: situation) { newSituation in
                // 判定に使うのは、引数の新しい値と @State だけ（`situation` や `currentPage` をここで読み直さない）
                let previous = lastSituation
                lastSituation = newSituation
                // 前の状況を知らないまま鳴らしてよい状況になったときと、覆われているなど合図を送れない状況でページが変わったときは、
                // 止めるだけにする（払ったのに前の曲が鳴り続けないため）。
                // 最初に画面に出たときにもここを通るが、自分の曲がまだ無いので何も止まらない
                if SkyGazeSoundGate.shouldStopOwnPlayback(from: previous, to: newSituation) {
                    sound.suspend()
                }
                guard SkyGazeSoundGate.shouldSignalSettle(from: previous, to: newSituation) else { return }
                sound.pageDidSettle(
                    trackId: newSituation.page.flatMap(trackId),
                    isOwnPost: newSituation.page.map(isOwnPost) ?? false
                )
            }
            .onChange(of: isCovered) { covered in
                if covered {
                    // 閉じる動きが終わるまで、覆われている扱いを保つ（下ろすのは、すぐ下の「閉じ終わった」と `onDisappear`）
                    isCoverLatched = true
                    sound.suspend()
                }
            }
            .onChange(of: coverDismissCount) { _ in
                // 全面の画面が閉じ終わった
                isCoverLatched = false
            }
            .onChange(of: scenePhase) { newPhase in
                // 通知センターやアプリの切り替えを覗いた `.inactive` では止めない
                if newPhase == .background { sound.suspend() }
            }
            .onChange(of: sound.playerState) { newState in
                announceIfFailed(newState)
            }
            .onDisappear {
                isVisible = false
                // 前の状況を忘れる。画面がタブの裏に残っている間は、上の `onChange` が動かないことがある。
                // 覚えたままだと、裏で移ったページを、戻った直後に「見えている間の変化」と取り違えるため
                lastSituation = nil
                // 画面ごと消えると「閉じ終わった」が来ないおそれがある。印が立ったままだと、戻っても次の曲が二度と鳴らなくなるので、
                // ここでも下ろす（全面の画面がまだ開いていれば、渡される `isCovered` の側で覆われた扱いは続く）
                isCoverLatched = false
                // 繰り返しで鳴らすので、ここで止めないと、画面が消えた後も鳴り続ける
                sound.suspend()
            }
    }

    // MARK: - Private Methods

    /// 今のページの曲を用意できなかったら、VoiceOver に読み上げで伝える（文は約 3 秒で消えるため）
    ///
    /// 重ね表示の中でなくここで伝えるのは、前後のページも木に載っていて、同じ曲の付いた投稿が隣にあると二重に読むため
    private func announceIfFailed(_ state: MusicPlayer.State) {
        guard case let .failed(failedTrackId) = state,
              SkyGazeSoundGate.shouldAnnounceFailure(
                  failedTrackId: failedTrackId,
                  currentTrackId: currentPage.flatMap(trackId),
                  isVisible: isVisible,
                  isCovered: isCoveredUntilDismissed
              )
        else { return }
        UIAccessibility.post(notification: .announcement, argument: PostMusicButtonModel.failureMessage)
    }
}
