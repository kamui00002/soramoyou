//
//  SkyGazeSoundController.swift
//  Soramoyou
//
//  「空を仰ぐ」の音オン・オフと、いつ鳴らすかを決める部品 ⭐️
//  （sky-gaze の requirements.md 要件 9・12.2、design.md「曲（SkyGazeSoundController）」）
//
//  - 自分から鳴らし始めるきっかけは 2 つだけ: 音のボタンと、音オンのときにページが止まったこと（要件 9.3・9.4・9.9）。
//    画面に戻った・曲名が届いた・再生の部品の状態が変わった、では鳴らさない
//  - 音オフの間は、曲名だけを引き、音声は読まない（要件 12.2）
//  - 止めるのは、自分が鳴らした曲のときだけ。ほかの画面が鳴らし始めた曲は止めない
//  - 音を出す部分と、電話・アプリを閉じたときに止める動きは MusicPlayer が受け持つ。
//    ここでは端末の音の窓口に触らず、割り込みの通知も受け取らない（design.md「守る境界」）。
//    鳴らす前の待ちの間に止められた分は、MusicPlayer が数えた「外から止められた回数」を見比べて知る
//  - 電話などの割り込みの間、または通話中に見える間は、ページが止まっても鳴らさない。止めるのは MusicPlayer で、
//    ここは「利用者が音のボタンを押した分か」を伝え、その間に進んだ分は、待つ間に割り込みや通話が終わっても鳴らさない（要件 9.14）
//  - 次の曲へ移る間は、音だけ止めてもらい、ほかのアプリの音楽を合間に鳴らさない。鳴らさないと決まったら手放してもらう（要件 9.15）
//  - イヤホンや Bluetooth が切れたら音オフにする。これも MusicPlayer が数えた回数で知る（要件 9.16）
//  - 曲だけの絞り込み・次の曲へ送る口・曲の一覧・連続再生は持たない（要件 9.13）
//

import Combine
import Foundation

/// 「空を仰ぐ」の音オン・オフと、いつ鳴らすかを決める部品
///
/// 画面はこの部品だけを観測すればよい。曲名が届いた・音オン/オフが変わった・再生の部品の状態が変わった、の
/// どれでも `objectWillChange` が流れる。
@MainActor
final class SkyGazeSoundController: ObservableObject {
    // MARK: - Published Properties

    /// 音オンか。アプリを起動した後は必ず音オフで始まる（要件 9.1）。保存しない
    @Published private(set) var isSoundOn = false
    /// 曲を引いた結果（曲の ID → 結果）。この部品が生きている間だけ覚える
    ///
    /// 引くのに失敗した曲は入れない（次に頼まれたら、また引くため）。
    /// @Published にしているのは、曲名が投稿より後から届いたときにも画面を描き直すため。
    @Published private var lookUpResults: [String: LookUpResult] = [:]

    // MARK: - Dependencies

    private let catalog: any MusicCatalogServiceProtocol
    private let player: MusicPlayer
    private let settleDelay: Duration
    private let waitForDelay: @MainActor (Duration) async throws -> Void
    private let logEvent: (String, [String: Any]) -> Void

    // MARK: - State（private）

    /// 引けた曲と「無い」を分けて覚える（どちらも、もう一度は引かない）
    private enum LookUpResult {
        /// 公開中の曲
        case found(MusicTrack)
        /// 取り下げ済み・一覧に無い・形の違う ID
        case unavailable
    }

    /// 自分が最後に鳴らすよう頼んだ曲
    private struct OwnPlayback: Equatable {
        let track: MusicTrack
        /// 再生の部品に頼み終えたか
        ///
        /// 音のボタンは、頼む処理を Task に載せる。その Task が動き出すまでの間は、再生の部品はまだ止まったままに見える。
        /// その間にもう一度押されたとき、「鳴っていない」と取り違えて鳴らし直さないために持つ。
        let hasBegun: Bool
    }

    /// 自分が鳴らした曲。自分で止めたら nil に戻す
    /// （残すと、後でほかの画面が同じ曲を鳴らしたときに、自分の曲と取り違えて止めてしまう）
    ///
    /// 変わるときに画面へ知らせる。`isOwnPlaybackActive` はこの値で決まるため。
    /// 押した直後に電話が来たときなどは、「これから頼む」印が消えるだけで、再生の部品の状態は変わらない。
    /// 知らせないと画面が描き直されず、くるくるが残る（sky-gaze 7.3）
    private var ownPlayback: OwnPlayback? {
        willSet {
            // 同じ値の入れ直し（止まっているときの後始末など）では、無駄に描き直させない
            if newValue != ownPlayback {
                objectWillChange.send()
            }
        }
    }

    /// 合図の番号。音オンでページが止まった・音のボタン・`suspend` のたびに進める。
    /// 待ちや曲を引く処理から戻ったときに番号が変わっていたら、後から別の合図が来ているので鳴らさない（要件 9.12）
    private var requestNumber = 0
    /// 今の合図を受けたときの、再生の部品が外から止められた回数（電話などの割り込み・アプリを閉じた）。
    /// 鳴らす直前に増えていたら、待っている間に外から止められているので鳴らさない（要件 9.8・9.9）。
    /// 合図のたびに写し直すので、前の割り込みのせいで新しい合図が捨てられることはない
    private var externalStopCountAtRequest = 0
    /// 今の合図を受けたときに、電話などの割り込みの間だったか、または通話中に見えたか（再生の部品の `holdsAutomaticPlay` の写し）。
    /// 割り込みの始まりより後に来た合図では、上の回数はもう増えた後なので、回数を見比べるだけでは分からない。
    /// 鳴らす直前に再生の部品の印を見ても、待っている間に割り込みが終わると下りているので、合図のときに写しておく（要件 9.14）
    private var wasInterruptedAtRequest = false
    /// 音オフにし終えた分の、出力先が無くなった回数。再生の部品の数がこれと違えば、まだ音オフにしていない（要件 9.16）
    private var handledOutputDeviceLostCount: Int
    /// 曲を引いている途中の処理（曲の ID → 処理）。同じ ID を同時に二重に引かないため
    private var lookUpTasks: [String: Task<Void, Never>] = [:]
    /// 最後に始めた再生の処理（待つ → 曲を引く → 鳴らす）。読むだけの口で、試験が終わりを待つのに使う
    ///
    /// 古い処理は `cancel()` せず、番号で捨てる。取り消しは音声の用意まで伝わり、
    /// 利用者が進んだだけなのに「曲を読み込めない」失敗として扱われるおそれがあるため。残っても 0.3 秒待って終わるだけで済む。
    private(set) var playbackTask: Task<Void, Never>?
    private var cancellables: Set<AnyCancellable> = []

    // MARK: - Initialization

    /// 初期化（作っただけでは、曲を引かず、鳴らさない）
    /// - Parameters:
    ///   - catalog: 曲の情報を引き、音声を端末に用意する部品
    ///   - player: 曲を鳴らす部品。省くと `MusicPlayer.shared`（詳細画面・曲を選ぶシートと同じもの）
    ///   - settleDelay: ページが止まってから鳴らすまでの待ち
    ///   - waitForDelay: 待ち方。試験では、合図するまで止まる偽物を渡す（実時間に頼らないため）
    ///   - logEvent: 解析イベントの送り口（名前と項目。`MusicPlayer` と同じ形）
    init(
        catalog: any MusicCatalogServiceProtocol = MusicCatalogService(),
        // 引数の初期値の式は MainActor の外で評価されるため、そこでは `.shared` を読めない（Swift 6 では誤り）。
        // nil を受けて、MainActor の中の init 本体で選ぶ（PostMusicButtonModel と同じ形）
        player: MusicPlayer? = nil,
        settleDelay: Duration = .milliseconds(300),
        waitForDelay: @escaping @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        logEvent: @escaping (String, [String: Any]) -> Void = { name, parameters in
            LoggingService.shared.logEvent(name, parameters: parameters)
        }
    ) {
        let resolvedPlayer: MusicPlayer = player ?? .shared
        self.catalog = catalog
        self.player = resolvedPlayer
        self.settleDelay = settleDelay
        self.waitForDelay = waitForDelay
        self.logEvent = logEvent
        // 再生の部品はアプリで 1 つなので、この部品を作る前に無くなった分は数えない
        handledOutputDeviceLostCount = resolvedPlayer.outputDeviceLostCount

        // 再生の部品の変化を、自分の変化として画面へ伝える（画面がこの部品だけを観測すれば済むように）。
        // 出力先が無くなった分は、ここで音オフにもする（要件 9.16）。
        // それ以外は伝えるだけで、ここから鳴らし始めることはしない（要件 9.9）
        resolvedPlayer.objectWillChange
            .sink { [weak self] _ in
                self?.turnOffIfOutputDeviceWasLost()
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)
    }

    // MARK: - 画面が読む口

    /// 画面が見た目を決めるための、再生の部品の状態
    var playerState: MusicPlayer.State {
        player.state
    }

    /// 覚えている公開中の曲
    /// - Parameter id: 投稿に付いた曲の ID
    /// - Returns: 曲。まだ引いていない・取り下げ済み・一覧に無い・引けなかった、は nil
    func track(id: String?) -> MusicTrack? {
        guard let id, case let .found(track) = lookUpResults[id] else { return nil }
        return track
    }

    // MARK: - 画面から呼ぶ口

    /// 曲名を引く（音オフでも引く。音声は読まない）。引いたことのある曲・引いている途中の曲は引かない
    /// - Parameter trackIds: 投稿に付いた曲の ID
    func lookUpTitles(for trackIds: [String]) {
        for trackId in trackIds {
            startLookUpIfNeeded(trackId)
        }
    }

    /// 今のページが変わって止まった。音オンなら、前の曲をその場で止め、少し待ってからこのページの曲を鳴らす
    /// - Parameters:
    ///   - trackId: そのページの投稿の曲の ID（曲が無い・投稿でないページは nil）
    ///   - isOwnPost: 見ている人の投稿か（計測の項目にだけ使う）
    func pageDidSettle(trackId: String?, isOwnPost: Bool = false) {
        // 念のため、出力先が無くなった分の音オフがまだなら、先に済ませる（要件 9.16）
        turnOffIfOutputDeviceWasLost()
        // 音オフなら何も始めない（音声を 1 回も読まない。要件 12.2）
        guard isSoundOn else { return }

        // 前の曲は待たずに止める（要件 9.5）。隣どうしが同じ曲でも、止めてから頭で鳴らし直す。
        // 次の曲があるなら音だけ止める。手放すと、次の曲までの間にほかのアプリの音楽が一瞬鳴るため（要件 9.15）
        let number = beginRequest()
        stopOwnPlayback(keepingSession: trackId != nil)
        guard let trackId else {
            // 前のページの待ちの間に持ったままの分も手放す
            player.releaseKeptSession()
            return
        }

        playbackTask = Task { [weak self, waitForDelay, settleDelay] in
            do {
                // 速く払っている間に、通り過ぎる曲の音声を読み込まないための待ち
                try await waitForDelay(settleDelay)
            } catch {
                // 待ちが取り消された。失敗ではないので、鳴らさずに終わるだけでよい
                return
            }
            guard let self else { return }
            await playSettledTrack(trackId, number: number, isOwnPost: isOwnPost)
        }
    }

    /// 音のボタンが押された（ボタンは、曲名が引けた投稿にしか出ない）
    ///
    /// - その曲を自分が鳴らしている（用意している途中も）: 止めて、音オフにする（要件 9.7）
    /// - それ以外（音オフ・音オンだが鳴っていない・失敗して止まっている）: 音オンにして、待たずに頭から鳴らす（要件 9.3）
    /// - Parameters:
    ///   - trackId: 押された投稿の曲の ID。覚えていない ID なら何もしない
    ///   - isOwnPost: 見ている人の投稿か（計測の項目にだけ使う）
    func soundButtonTapped(trackId: String, isOwnPost: Bool = false) {
        guard let track = track(id: trackId) else { return }

        let wasPlaying = isOwnPlaybackActive(trackId: trackId)
        let number = beginRequest()
        stopOwnPlayback()
        guard !wasPlaying else {
            isSoundOn = false
            // 待ちの間に続けて 2 回押したときは、まだ頼んでいないので上では止まらず、持ったままの分が残る（要件 9.15）
            player.releaseKeptSession()
            send(SkyGazeAnalytics.soundToggled(isOn: false))
            return
        }

        isSoundOn = true
        ownPlayback = OwnPlayback(track: track, hasBegun: false)
        playbackTask = Task { [weak self] in
            guard let self else { return }
            await play(track, number: number, userInitiated: true, isOwnPost: isOwnPost)
        }
        // 送るのは押したときだけ。イヤホンが外れて音オフになった分は、利用者の操作ではないので送らない
        send(SkyGazeAnalytics.soundToggled(isOn: true))
    }

    /// 別のタブへ移った・全面の画面を重ねた・アプリを閉じた
    ///
    /// 待っている再生をやめ、自分が鳴らした曲だけ止める（要件 9.8）。音オンは保つ。
    /// 戻ってきても、次にページが止まるか音のボタンが押されるまで鳴らさない（要件 9.9）。
    func suspend() {
        beginRequest()
        stopOwnPlayback()
        // 待ちの間に離れたときは、鳴っている曲が無いので上では止まらず、持ったままの分が残る（要件 9.15）
        player.releaseKeptSession()
    }

    // MARK: - Private Methods（鳴らす・止める）

    /// 出力先（イヤホンや Bluetooth）が無くなっていたら、音オフにして、待っている再生を捨てる（要件 9.16）
    ///
    /// ⚠️ 再生の部品の知らせの中（値が変わる直前）からも呼ぶ。ここでは回数を読むだけにして、止める・手放すは頼まない。
    ///    曲を止めるのと音声セッションを手放すのは、再生の部品がもう済ませている
    private func turnOffIfOutputDeviceWasLost() {
        guard player.outputDeviceLostCount != handledOutputDeviceLostCount else { return }
        handledOutputDeviceLostCount = player.outputDeviceLostCount
        beginRequest()
        // 「これから頼む」印が残っていると、鳴っている見た目のままになる
        ownPlayback = nil
        // 同じ値の入れ直しでも画面へ知らせが流れるので、音オンのときだけ変える
        if isSoundOn {
            isSoundOn = false
        }
    }

    /// 新しい合図を受けた印を付ける。これより前の合図で待っている再生は、番号が変わったことで鳴らなくなる
    /// - Returns: この合図の番号
    @discardableResult
    private func beginRequest() -> Int {
        requestNumber += 1
        externalStopCountAtRequest = player.externalStopCount
        wasInterruptedAtRequest = player.holdsAutomaticPlay
        playbackTask = nil
        return requestNumber
    }

    /// 待った後に、止まったページの曲を鳴らす。まだ引いていなければ、引いてから鳴らす
    private func playSettledTrack(_ trackId: String, number: Int, isOwnPost: Bool) async {
        // 待っている間に次の合図が来ていたら、曲も引かない
        guard number == requestNumber else { return }
        await startLookUpIfNeeded(trackId)?.value
        // 取り下げ済み・一覧に無い・引けなかったら、鳴らさずに終わる（音オンは保つ。要件 9.10）
        guard let track = track(id: trackId) else {
            // 次に鳴らす曲が無いので、持ったままの分を手放す（要件 9.15）。
            // 引いている間に次の合図が来ていたら、その合図が使うので触らない
            if number == requestNumber {
                player.releaseKeptSession()
            }
            return
        }
        await play(track, number: number, userInitiated: false, isOwnPost: isOwnPost)
    }

    /// 頭から繰り返しで鳴らす（要件 9.6）。別の合図が後から来ていたら鳴らさない
    ///
    /// ⚠️ 再生の部品に頼むのは、この 1 か所だけにする。頼む直前に、必ず番号を確かめるため。
    ///    再生の部品が追い越しを見分けるのは、`play` の中身が動き始めた後だけ。Task を作ってから動き出すまでの間や、
    ///    待っている間・曲を引いている間に止めた分は、ここで確かめないと後から鳴り出す。
    ///    電話などの割り込みやアプリを閉じた通知では番号が変わらないので、外から止められた回数も見比べる。
    /// - Parameters:
    ///   - userInitiated: 音のボタンを押した分か。ページが止まった分（false）は、割り込みの間、または通話中に見えた間は鳴らない（要件 9.14）
    ///   - isOwnPost: 見ている人の投稿か（計測の項目にだけ使う）
    private func play(_ track: MusicTrack, number: Int, userInitiated: Bool, isOwnPost: Bool) async {
        // 念のため、出力先が無くなった分の音オフがまだなら済ませる。番号が進むので、すぐ下で捨てられる（要件 9.16）
        turnOffIfOutputDeviceWasLost()
        // 後から別の合図が来ている。`ownPlayback` はその合図のものなので触らない
        guard number == requestNumber else { return }
        guard player.externalStopCount == externalStopCountAtRequest else {
            // 待っている間に外から止められた。音オンは保ち、次の合図まで鳴らさない（要件 9.8・9.9）。
            // 音のボタンの道では「これから頼む」印を先に置いている。残すと鳴っている扱いのままになり、
            // 次に押したときに、鳴らすのではなく音オフになってしまうので、ここで消す
            ownPlayback = nil
            return
        }
        // 割り込みの間、または通話中に見えた間に進んだ分は、待ちや曲を引く間に割り込みや通話が終わっても鳴らさない（何も触っていないのに鳴り出すため）。
        // 次に進むか音のボタンを押すまで待つ。ボタンを押した分は、割り込みの間でも鳴らしに行く（要件 9.14）
        guard userInitiated || !wasInterruptedAtRequest else {
            // 通話中に音のボタンで鳴らした後に進むと、`pageDidSettle` が音だけ止めて、音声セッションを持ったままにしている。
            // 鳴らさないと決まったので、ここで手放す（持ったままだと、ほかのアプリの音楽が再開できない。要件 9.15）
            player.releaseKeptSession()
            return
        }
        ownPlayback = OwnPlayback(track: track, hasBegun: true)
        await player.play(track, catalog: catalog, loops: true, userInitiated: userInitiated)

        // 再生の部品は、失敗・通話中・追い越しのどれでも、結果を返さずに戻る。本当に鳴っているかを見てから数える。
        // 番号も見るのは、追い越された後に、次の合図が同じ曲を鳴らしていることがあるため（状態だけだと二重に数える）。
        // 繰り返しはこの口を通らないので、1 回だけになる（要件 14.3）
        guard number == requestNumber, player.state == .playing(trackId: track.id) else { return }
        send(SkyGazeAnalytics.musicStarted(track, isOwnPost: isOwnPost, userInitiated: userInitiated))
    }

    /// 解析イベントを送る
    private func send(_ event: SkyGazeAnalytics.Event) {
        logEvent(event.name, event.parameters)
    }

    /// 自分が鳴らした曲が、今も鳴っている（用意している・これから頼む）か
    ///
    /// 画面が音のボタンの見た目を決めるのにも読む（ほかの画面が同じ曲を鳴らしているときは false）
    /// - Parameter trackId: 投稿に付いた曲の ID
    func isOwnPlaybackActive(trackId: String) -> Bool {
        guard let ownPlayback, ownPlayback.track.id == trackId else { return false }
        return !ownPlayback.hasBegun || player.isActive(ownPlayback.track)
    }

    /// 自分が鳴らした曲のときだけ止める（ほかの画面が鳴らし始めた曲は止めない）
    /// - Parameter keepingSession: true なら音だけ止める（すぐ次の曲を鳴らすとき。要件 9.15）
    private func stopOwnPlayback(keepingSession: Bool = false) {
        guard let stopping = ownPlayback else { return }
        ownPlayback = nil
        // まだ再生の部品に頼んでいない分は、番号が変わったことで頼まれずに終わる
        guard stopping.hasBegun, player.isActive(stopping.track) else { return }
        if keepingSession {
            player.stopKeepingSession()
        } else {
            player.stop()
        }
    }

    // MARK: - Private Methods（曲を引く）

    /// まだ結果を覚えていなければ引き始める
    /// - Returns: 引いている処理（途中のものがあればそれ）。もう結果を覚えていれば nil
    @discardableResult
    private func startLookUpIfNeeded(_ trackId: String) -> Task<Void, Never>? {
        guard lookUpResults[trackId] == nil else { return nil }
        if let running = lookUpTasks[trackId] { return running }

        let task = Task { [weak self] in
            guard let self else { return }
            await lookUp(trackId)
        }
        lookUpTasks[trackId] = task
        return task
    }

    /// 1 曲を引いて、結果を覚える
    private func lookUp(_ trackId: String) async {
        do {
            let track = try await catalog.track(id: trackId)
            lookUpResults[trackId] = track.map(LookUpResult.found) ?? .unavailable
        } catch {
            // 圏外で、曲の情報が端末にも残っていないときなど。
            // 「無い曲」とは覚えず、次に頼まれたらまた引く。写真は今までどおり見せる（要件 9.10）
            print("❌ 「空を仰ぐ」の曲を引けない id=\(trackId) error=\(error)")
        }
        lookUpTasks[trackId] = nil
    }
}
