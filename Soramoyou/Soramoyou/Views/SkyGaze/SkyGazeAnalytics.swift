//
//  SkyGazeAnalytics.swift
//  Soramoyou
//
//  「空を仰ぐ」の計測 ⭐️☁️（sky-gaze 8.4・要件 14.1〜14.3・design.md「計測」の表）
//
//  ここに置く物:
//  - 1 回の区切りと数え方（`SkyGazeSession`）: 副作用なし。いつ始まり、いつ終わり、何を数えるか
//  - 送るイベントの名前と項目（`SkyGazeAnalytics`）: 副作用なし
//  - 画面の動きを区切りへ伝える配線（`SkyGazeSessionWiring`）
//
//  画面を開いたこと（画面名）は、タブの側（`MainTabView`・`GuestTabView`）が記録する。ここでは送らない。
//  uid と表示名は送らない。項目名に auth・token などを入れない（`LoggingService` が値を伏せるため）。
//
//  本番の画面でも使うので `#if DEBUG` では包まない。
//  ⚠️ 型の名前と識別子には、DEBUG の入口の起動の引数の文字を入れない（`SkyGazeView.swift` の冒頭と同じ決まり）。
//

import SwiftUI

// MARK: - 1 回の区切りと数え方

/// 「空を仰ぐ」を見ている 1 回の区切りと数え方 ⭐️（副作用なし。単体の試験で固定する）
///
/// - 始まり: 画面に出ていて、アプリが前にいる（`.active`）とき
/// - 終わり: 画面が消えた（別のタブへ移った など）・アプリが裏へ回った（`.background`）。戻ったら新しい 1 回
/// - コントロールセンターなどの一時的な `.inactive` では、終わらせず、新しく始めもしない
///
/// 終わりのまとめを返したら中身を空にするので、同じ 1 回を 2 度返すことはない。
struct SkyGazeSession {
    // MARK: - Types

    /// ある時点の画面の様子
    ///
    /// 1 つの値にまとめて見張る。別々に見張ると、同時に変わったときに、どちらが先に届くかで数が変わるため
    struct Snapshot: Equatable {
        /// 今のページ（まだ無ければ nil）
        let page: SkyGazePage?
        /// 音オンか
        let isSoundOn: Bool
        /// 空だけ表示か
        let isChromeHidden: Bool
        /// アプリの状態
        let scenePhase: ScenePhase
    }

    /// 終わった 1 回のまとめ
    struct Summary: Equatable {
        /// 見た投稿の数（同じ投稿は 1 回だけ数える）
        let slidesViewed: Int
        /// 音オンの時間があったか（前の回から音オンのままで入った場合も含む）
        let usedSound: Bool
        /// 空だけ表示の時間があったか
        let usedCleanView: Bool
        /// 1 巡したページまで着いたか
        let finishedRound: Bool
        /// 止まった広告カードの数（同じ広告は 1 回だけ数える。見た投稿の数には入れない。要件 15 の 36）
        var adsViewed = 0
        /// 最後のページが広告カードだったか
        var endedOnAd = false
        /// 広告を押したか
        var adTapped = false
    }

    /// 途中の数
    private struct Progress {
        var postIDs: Set<String> = []
        var usedSound = false
        var usedCleanView = false
        var finishedRound = false
        var adIDs: Set<SkyGazeAdID> = []
        /// 今のページが広告カードか（終わりの知らせには画面の様子が付かないので、数えるたびに覚える）
        var isOnAd = false
        var adTapped = false
    }

    // MARK: - Properties

    /// 画面に出ているか。ゲストの標準の TabView では、別のタブへ移っても画面が裏に残り、変化が届くことがあるので、ここで見分ける
    private var isOnScreen = false
    /// 今の 1 回の途中の数（始まっていなければ nil）
    private var progress: Progress?

    // MARK: - 起きたことを受け取る口

    /// 画面に出た。最初のページは「止まった」の知らせなしで届くので、出たときの様子もここで数える
    mutating func screenAppeared(_ snapshot: Snapshot) {
        isOnScreen = true
        record(snapshot)
    }

    /// 画面の様子が変わった
    /// - Returns: アプリが裏へ回って 1 回が終わったら、そのまとめ。それ以外は nil
    mutating func changed(to snapshot: Snapshot) -> Summary? {
        guard isOnScreen else { return nil }
        if snapshot.scenePhase == .background {
            return end()
        }
        record(snapshot)
        return nil
    }

    /// 画面が消えた
    /// - Returns: 1 回が続いていたら、そのまとめ。もう終わっていれば nil
    mutating func screenDisappeared() -> Summary? {
        isOnScreen = false
        return end()
    }

    /// 広告が押された（1 回が終わった後に届いた分は、まとめに付けない）
    mutating func adTapped() {
        progress?.adTapped = true
    }

    // MARK: - Private Methods

    /// 今の様子を数に足す（まだ始まっていなければ、アプリが前にいるときだけ始める）
    private mutating func record(_ snapshot: Snapshot) {
        // 裏から戻る途中の .inactive では始めない（前に戻らずまた裏へ回ったときに、見ていない 1 回を数えないため）
        guard var updated = progress ?? (snapshot.scenePhase == .active ? Progress() : nil) else { return }
        updated.isOnAd = false
        switch snapshot.page {
        case let .post(id):
            updated.postIDs.insert(id)
        case .finished:
            updated.finishedRound = true
        case let .ad(id):
            // 見た投稿の数には入れず、別に数える（要件 15 の 36）
            updated.adIDs.insert(id)
            updated.isOnAd = true
        case .loadFailed, nil:
            break
        }
        // 一度使ったら、後でやめても「使った回」のまま
        updated.usedSound = updated.usedSound || snapshot.isSoundOn
        updated.usedCleanView = updated.usedCleanView || snapshot.isChromeHidden
        progress = updated
    }

    /// 今の 1 回を終わらせて、まとめを返す（始まっていなければ nil）
    private mutating func end() -> Summary? {
        guard let ended = progress else { return nil }
        progress = nil
        return Summary(
            slidesViewed: ended.postIDs.count,
            usedSound: ended.usedSound,
            usedCleanView: ended.usedCleanView,
            finishedRound: ended.finishedRound,
            adsViewed: ended.adIDs.count,
            endedOnAd: ended.isOnAd,
            adTapped: ended.adTapped
        )
    }
}

// MARK: - 送るイベント

/// 「空を仰ぐ」が送るイベントの名前と項目 ⭐️（副作用なし。送るのは呼び手）
enum SkyGazeAnalytics {
    /// 送るイベント
    struct Event {
        let name: String
        let parameters: [String: Any]
    }

    /// 1 回が終わった
    static func sessionEnded(_ summary: SkyGazeSession.Summary) -> Event {
        Event(name: "sky_gaze_session_ended", parameters: [
            "slides_viewed": summary.slidesViewed,
            "used_sound": summary.usedSound,
            "used_clean_view": summary.usedCleanView,
            "finished_round": summary.finishedRound,
            "ads_viewed": summary.adsViewed,
            "ended_on_ad": summary.endedOnAd,
            "ad_tapped": summary.adTapped,
        ])
    }

    // 広告の見出し・広告主は送らない（要件 15 の 37）。`ad_click` など、Firebase の予約名は使わない

    /// 広告が表示された（SDK が記録したとき）
    /// - Parameter position: 何枚目の投稿の後の広告か。分からなければ nil（項目ごと省く）
    static func adShown(position: Int?) -> Event {
        var parameters: [String: Any] = ["type": "native", "placement": "sky_gaze"]
        parameters["position"] = position
        return Event(name: "ad_shown", parameters: parameters)
    }

    /// 広告が押された（SDK が記録したとき）
    /// - Parameter position: `adShown` と同じ
    static func adTapped(position: Int?) -> Event {
        Event(name: "sky_gaze_ad_tapped", parameters: position.map { ["position": $0] } ?? [:])
    }

    /// 広告を読めなかった（1 回の頼みごとに 1 回）
    static func adLoadFailed(_ reason: SkyGazeAdLoadFailure) -> Event {
        Event(name: "sky_gaze_ad_load_failed", parameters: ["reason": reason.rawValue])
    }

    /// 音のボタンを押した
    /// - Parameter isOn: 押した後に音オンか
    static func soundToggled(isOn: Bool) -> Event {
        Event(name: "sky_gaze_sound_toggled", parameters: ["is_on": isOn])
    }

    /// 写真・余白を押して、空だけ表示を切り替えた
    /// - Returns: 送るイベント。押しても変わらなかった（VoiceOver が動いている間など）なら nil
    static func cleanViewToggled(from wasHidden: Bool, to isHidden: Bool) -> Event? {
        guard wasHidden != isHidden else { return nil }
        return Event(name: "sky_gaze_clean_view_toggled", parameters: ["is_hidden": isHidden])
    }

    /// コメントの件数が変わった
    /// - Parameter delta: 増減（送れたら +1・消せたら −1）
    /// - Returns: 送るイベント。消したときは nil
    static func commentAdded(delta: Int, isOwnPost: Bool) -> Event? {
        guard delta > 0 else { return nil }
        return Event(name: "sky_gaze_comment_added", parameters: ["is_own_post": isOwnPost])
    }

    /// 曲が鳴り始めた
    ///
    /// 自動で鳴った分を `music_played` に混ぜない。「再生された曲の順位」は、利用者が押した数として読む約束のため（design.md「計測」）。
    /// - Parameter userInitiated: 音のボタンを押した分か（false はページが止まって自動で鳴った分）
    @MainActor
    static func musicStarted(_ track: MusicTrack, isOwnPost: Bool, userInitiated: Bool) -> Event {
        // 項目は投稿の詳細の曲のボタンと同じ物を使う（写しを作ると、片方だけ変わるおそれがあるため）
        var parameters = PostMusicButtonModel.playedParameters(for: track, isOwnPost: isOwnPost)
        guard userInitiated else {
            return Event(name: "music_autoplayed", parameters: parameters)
        }
        parameters["source"] = SkyGazeView.analyticsSource
        return Event(name: "music_played", parameters: parameters)
    }

    /// 見ている人の投稿か（投稿が引けない・ゲストは false）
    static func isOwnPost(_ post: Post?, viewerUserId: String?) -> Bool {
        // nil どうしを「同じ人」と取り違えないよう、先に両方があることを確かめる
        guard let post, let viewerUserId else { return false }
        return post.userId == viewerUserId
    }
}

// MARK: - 画面の動きを区切りへ伝える

/// 画面の動き（出た・変わった・消えた）を `SkyGazeSession` へ伝え、1 回が終わったら送る ⭐️
///
/// 値でなく、並びと音の部品そのもの・束縛を受け取る。標準の TabView の裏に残った画面が戻るとき、
/// `onAppear` は裏にいる間の変化を受け取る前のクロージャで動くおそれがある。値で持つと、
/// 離れるときに戻した「空だけ表示」を、まだ続いていると取り違えて数えてしまうため。
struct SkyGazeSessionWiring: ViewModifier {
    // MARK: - Properties

    /// 並び（今のページを読む）
    @ObservedObject var viewModel: SkyGazeViewModel
    /// 音の部品（音オンかを読む）
    @ObservedObject var sound: SkyGazeSoundController
    /// 空だけ表示か（読むだけ）
    @Binding var isChromeHidden: Bool
    /// 解析イベントの送り口（名前と項目）
    let logEvent: (String, [String: Any]) -> Void

    /// アプリの状態（裏へ回ったかを見る）
    @Environment(\.scenePhase) private var scenePhase
    /// 途中の数の持ち主
    @StateObject private var owner = SkyGazeSessionOwner()

    /// 今の画面の様子
    private var snapshot: SkyGazeSession.Snapshot {
        SkyGazeSession.Snapshot(
            page: viewModel.currentPage,
            isSoundOn: sound.isSoundOn,
            isChromeHidden: isChromeHidden,
            scenePhase: scenePhase
        )
    }

    // MARK: - Body

    func body(content: Content) -> some View {
        content
            .onAppear {
                owner.session.screenAppeared(snapshot)
            }
            .onChange(of: snapshot) { newSnapshot in
                sendIfEnded(owner.session.changed(to: newSnapshot))
            }
            .onReceive(viewModel.adTaps) {
                owner.session.adTapped()
            }
            .onDisappear {
                sendIfEnded(owner.session.screenDisappeared())
            }
    }

    // MARK: - Private Methods

    /// 1 回が終わっていたら送る
    private func sendIfEnded(_ summary: SkyGazeSession.Summary?) {
        guard let summary else { return }
        let event = SkyGazeAnalytics.sessionEnded(summary)
        logEvent(event.name, event.parameters)
    }
}

/// 途中の数の持ち主（`@StateObject` で画面に 1 つだけ持たせるための入れ物）
///
/// @Published を持たないので、数えるたびに画面が描き直されることはない（先読みの部品の持ち主と同じ考え）。
@MainActor
private final class SkyGazeSessionOwner: ObservableObject {
    var session = SkyGazeSession()
}
