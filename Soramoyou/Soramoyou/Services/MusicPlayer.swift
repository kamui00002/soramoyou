//
//  MusicPlayer.swift
//  Soramoyou
//
//  投稿に付ける曲（30 秒の切り出し）を鳴らす部品 ⭐️
//  曲を選ぶシートの試聴と、投稿の詳細画面の両方で使う。設計は docs/design-music.md §3.7。
//
//  - `toggle` は、押したときだけ、1 曲を 1 回だけ流す（曲を選ぶシートと投稿の詳細画面が使う）
//  - `play(_:catalog:loops:)` は「空を仰ぐ」が使う（sky-gaze 7.1）。同じ空を見ている間、曲を繰り返せる。
//    いつ鳴らすか・いつ止めるかは呼ぶ側が決める。この部品が自分から鳴らし始めたり、次の曲へ送ったりはしない
//  - 電話などの割り込みの間は、自動で鳴らす分を鳴らし始めない。利用者が自分で押した分は鳴らしに行く（sky-gaze の要件 9 の 14）
//  - `stopKeepingSession()` と `releaseKeptSession()` も「空を仰ぐ」が使う。次の曲へ移る間、音声セッションを持ったままにして、
//    ほかのアプリの音楽が合間に鳴らないようにする（要件 9 の 15）
//  - イヤホンや Bluetooth が切れて本体のスピーカーから鳴る状態になったら、止めて回数を数える（要件 9 の 16）
//  - アプリの中で音声セッション（AVAudioSession）を触るのは、このファイルだけにする
//

import AVFAudio
import Combine
import UIKit

// MARK: - 音を出す部分（テストで差し替える）

/// 端末のファイル 1 つを鳴らすもの
@MainActor
protocol AudioPlaying: AnyObject {
    /// 最後まで流れたときに呼ばれる（`stop()` で止めたときは呼ばれない）
    var onFinish: (() -> Void)? { get set }

    /// 頭から鳴らす
    /// - Parameter loops: true なら、止めるまで繰り返す
    /// - Returns: 鳴らし始められたら true
    func play(loops: Bool) -> Bool

    /// 止める
    func stop()
}

/// 音声セッション（＝端末の音の使い方を OS に伝える窓口）
@MainActor
protocol AudioSessionControlling {
    /// 音を出す権利を取る（他のアプリの音楽は止まる）
    func activate() throws

    /// 音を出す権利を手放す（止まっていた他のアプリの音楽が再開できる）
    func deactivate() throws
}

// MARK: - MusicPlayer

/// 曲を 1 つだけ鳴らす
///
/// 鳴らす口は 2 つ。`toggle` は押すたびに「1 回だけ鳴らす・止める」を切り替え、
/// `play(_:catalog:loops:)` はいつも頭から鳴らし、繰り返しも選べる（「空を仰ぐ」が使う）。
/// どちらで鳴らしても、鳴るのは同時に 1 曲だけ
@MainActor
final class MusicPlayer: ObservableObject {
    /// アプリ全体で 1 つ（2 つの画面の曲が同時に鳴らないように）
    static let shared = MusicPlayer()

    enum State: Equatable {
        /// 止まっている
        case idle
        /// 音声を端末に用意している
        case loading(trackId: String)
        /// 鳴っている
        case playing(trackId: String)
        /// 用意できなかった（少し経つと idle に戻る）
        case failed(trackId: String)
    }

    @Published private(set) var state: State = .idle

    /// 電話などの割り込みが始まった・アプリを閉じた、で止めた回数（増えるだけ）
    ///
    /// 「空を仰ぐ」が、鳴らす前に待っている間に外から止められたことを知るために読む（sky-gaze 7.2）。
    /// そのとき鳴っていなくても増える（待っている間は、まだ何も鳴っていないため）。
    /// 利用者が押して止めた・曲が終わった・別の曲に替えた、では増えない。
    /// @Published にしないのは、画面に出す値ではなく、画面の描き直しを増やさないため。
    private(set) var externalStopCount = 0

    /// イヤホンや Bluetooth が切れて、音が本体のスピーカーから出る状態になった回数（増えるだけ）
    ///
    /// 「空を仰ぐ」が、音オフにするために読む（sky-gaze の要件 9 の 16）。そのとき鳴っていなくても増える。
    /// `externalStopCount` と分けているのは、割り込みの後は音オンを保ち（要件 9 の 9）、こちらは音オフにするため。
    /// @Published にしないのは、`externalStopCount` と同じ理由。
    private(set) var outputDeviceLostCount = 0

    /// 電話などの割り込みの間か（要件 9 の 14）。立っている間は、自動で鳴らす分を鳴らさない
    ///
    /// 割り込みの始まりで立て、終わりで下ろす。終わりの通知は来る保証が無く、残ると鳴らないままになるので、
    /// 利用者が自分で押したときも下ろす。アプリが前に戻っただけでは下ろさない（通話中に戻って進んだときに鳴らさないため）。
    /// @Published にしないのは、`externalStopCount` と同じ理由。
    private(set) var isInterrupted = false

    /// 自動で鳴らす分を、今は控えるか（要件 9 の 14）。割り込みの印が立っているか、OS に聞いて通話中に見えるとき
    ///
    /// 印だけだと、音声セッションを持っていない間の着信では立たず、着信の途中で下りることもある（実機で測った）。
    /// それで、`play` の入口と、音声の用意ができて鳴らす直前と、「空を仰ぐ」が合図を受けたときに、今の様子も聞く
    var holdsAutomaticPlay: Bool {
        isInterrupted || isVoiceCallActive()
    }

    private let session: any AudioSessionControlling
    private let makePlayer: @MainActor (URL) throws -> any AudioPlaying
    private let currentOutputPorts: @MainActor () -> [AVAudioSession.Port]
    private let isVoiceCallActive: @MainActor () -> Bool
    private let failureDuration: Duration
    private let loadTimeout: Duration
    private let logEvent: (String, [String: Any]) -> Void

    private var player: (any AudioPlaying)?
    /// 音声セッションを使っているか（使っていないのに手放して、他のアプリに余計な合図を送らないため）。
    /// `stopKeepingSession()` で音だけ止めた後は、`player` が nil でも true のまま残る
    private var isSessionInUse = false
    /// 操作の番号。止めるたびに進める。
    /// 音声の用意を待っている間に「別の曲を押した・画面を閉じた」ことを、番号が変わったことで知る。
    private var operationNumber = 0
    private var cancellables: Set<AnyCancellable> = []

    /// - Parameters:
    ///   - session: 音声セッション
    ///   - makePlayer: 端末のファイルから、鳴らすものを作る
    ///   - currentOutputPorts: 今、音が出る先の種類
    ///   - isVoiceCallActive: 今、通話中に見えるか
    ///   - notificationCenter: 割り込みと、アプリを閉じた合図と、音の出る先が変わった合図を受け取る先
    ///   - failureDuration: 失敗の表示を出しておく長さ
    ///   - loadTimeout: 音声の用意を待つ長さ。過ぎたら失敗にする
    ///   - logEvent: 解析イベントの送り口（名前と項目）
    init(
        session: any AudioSessionControlling = SystemAudioSession(),
        makePlayer: @escaping @MainActor (URL) throws -> any AudioPlaying = { try SystemAudioPlayer(url: $0) },
        currentOutputPorts: @escaping @MainActor () -> [AVAudioSession.Port] = {
            AVAudioSession.sharedInstance().currentRoute.outputs.map(\.portType)
        },
        isVoiceCallActive: @escaping @MainActor () -> Bool = {
            // `promptStyle` は、通話中・留守電の再生中・Siri が起きている間は `.normal` 以外になる（SDK のヘッダーの説明）。
            // SDK の説明では、ほかのアプリがマイクを使っている間も同じ扱いになる見込み（実機では未確認）。
            // 通話の状態を聞く部品（CallKit）は使わない決まりなので、音声セッションの目安で見分ける
            AVAudioSession.sharedInstance().promptStyle != .normal
        },
        notificationCenter: NotificationCenter = .default,
        failureDuration: Duration = .seconds(3),
        loadTimeout: Duration = .seconds(30),
        logEvent: @escaping (String, [String: Any]) -> Void = { name, parameters in
            LoggingService.shared.logEvent(name, parameters: parameters)
        }
    ) {
        self.session = session
        self.makePlayer = makePlayer
        self.currentOutputPorts = currentOutputPorts
        self.isVoiceCallActive = isVoiceCallActive
        self.failureDuration = failureDuration
        self.loadTimeout = loadTimeout
        self.logEvent = logEvent

        // 電話などの割り込みが「始まった」ときと、アプリを閉じたときに止める（バックグラウンド再生はしない）。
        // 割り込みが「終わった」通知では、割り込み中の印を下ろすだけにする（勝手に鳴り直さない）。
        notificationCenter.publisher(for: AVAudioSession.interruptionNotification)
            .compactMap { InterruptionChange($0) }
            .sink { [weak self] change in
                // 受け方は、すぐ下のアプリを閉じた通知と同じ
                if Thread.isMainThread {
                    MainActor.assumeIsolated { self?.handleInterruption(change) }
                } else {
                    Task { @MainActor in self?.handleInterruption(change) }
                }
            }
            .store(in: &cancellables)
        notificationCenter.publisher(for: UIApplication.didEnterBackgroundNotification)
            .sink { [weak self] _ in
                // 上の割り込みの通知も、この通知も、ふだんは OS がメインスレッドで送る。そのときは、その場で止める
                // （試験も同期で止まったことを見ている）。
                // ⚠️ メイン以外で届いたときに assumeIsolated を呼ぶと、製品版でも落ちる。
                //    手元の SDK のヘッダーにはどのスレッドで届くかの記述が無いので、メインへ送り直して止める
                if Thread.isMainThread {
                    MainActor.assumeIsolated { self?.stopFromOutside() }
                } else {
                    Task { @MainActor in self?.stopFromOutside() }
                }
            }
            .store(in: &cancellables)

        // イヤホンや Bluetooth が切れた合図（理由が「前の出力先が無くなった」のとき）だけを受ける（要件 9 の 16）。
        // つないだ・音の使い方を変えた、でも同じ通知が来るが、そのときは止めない
        notificationCenter.publisher(for: AVAudioSession.routeChangeNotification)
            .filter { notification in
                let reason = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
                return reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
            }
            .sink { [weak self] _ in
                // この通知はメイン以外のスレッドで届くことがある。受け方は上の割り込みと同じ
                if Thread.isMainThread {
                    MainActor.assumeIsolated { self?.stopIfOutputDeviceWasLost() }
                } else {
                    Task { @MainActor in self?.stopIfOutputDeviceWasLost() }
                }
            }
            .store(in: &cancellables)
    }

    /// この曲を鳴らしている（または用意している）か
    func isActive(_ track: MusicTrack) -> Bool {
        state == .loading(trackId: track.id) || state == .playing(trackId: track.id)
    }

    /// 同じ曲が鳴っていれば止める。別の曲・止まっていれば、その曲を頭から鳴らす
    /// - Parameters:
    ///   - track: 押された曲
    ///   - catalog: 音声を端末に用意する部品
    func toggle(_ track: MusicTrack, catalog: any MusicCatalogServiceProtocol) async {
        // いつも利用者が自分で押した分なので、割り込み中の印が残っていても下ろして鳴らしに行く（要件 9 の 14）
        isInterrupted = false
        let wasActive = isActive(track)
        stop()
        guard !wasActive else { return }

        // 試聴と投稿の詳細は、押したときに 1 回だけ鳴らす決まりなので、繰り返さない。
        // 押した分なので、音声の用意を待つ間に通話中に見えるようになっても鳴らす（`userInitiated` は必ず true）
        await prepareAndStart(track, catalog: catalog, loops: false, userInitiated: true)
    }

    /// 頭から鳴らす。鳴っている曲は止める。`toggle` と違い、同じ曲でも止めずに頭から鳴らす
    ///
    /// 「空を仰ぐ」は、同じ曲の付いた投稿が続いても、進むたびに頭から鳴らす。
    /// `toggle` を使うと、同じ曲のときに止まってしまうので、別の口にしている。
    /// - Parameters:
    ///   - track: 鳴らす曲
    ///   - catalog: 音声を端末に用意する部品
    ///   - loops: true なら、止めるまで繰り返す
    ///   - userInitiated: 利用者が自分で押したか。false（自動で鳴らす分）なら、割り込みの間、または通話中に見える間は鳴らさない（要件 9 の 14）
    func play(
        _ track: MusicTrack,
        catalog: any MusicCatalogServiceProtocol,
        loops: Bool,
        userInitiated: Bool = false
    ) async {
        if userInitiated {
            isInterrupted = false
        } else if holdsAutomaticPlay {
            // 音声も読まずにやめる。失敗ではないので、失敗の表示もイベントも出さない。
            // 持ったままの音声セッションがあれば、ここで手放す
            stop()
            return
        }

        // 先に止めて操作の番号を進める。前に頼んだ曲がまだ読み込み中でも、番号が変わるので後から鳴り出さない
        if player == nil {
            // 鳴っていない。音声セッションだけ持っているなら、持ったまま次を用意する（要件 9 の 15）
            stopKeepingSession()
        } else {
            stop()
        }
        await prepareAndStart(track, catalog: catalog, loops: loops, userInitiated: userInitiated)
    }

    /// 止める（用意している途中なら、用意できても鳴らさない）
    func stop() {
        haltPlayback()
        releaseSession()
        state = .idle
    }

    /// 音だけ止めて、音声セッションは持ったままにする（用意している途中なら、用意できても鳴らさない）
    ///
    /// 「空を仰ぐ」が、次の曲へ移るときに使う。手放すと、次の曲が鳴るまでの間に、ほかのアプリの音楽が一瞬鳴る（要件 9 の 15）。
    /// 音声セッションを使っていなければ、新しく取ることはしない。
    /// ⚠️ 続けて `play(_:catalog:loops:)` を呼ばないと決まったら、必ず `releaseKeptSession()` か `stop()` を呼ぶ。
    ///    持ったままだと、ほかのアプリの音楽が再開できない
    func stopKeepingSession() {
        haltPlayback()
        state = .idle
    }

    /// `stopKeepingSession()` で持ったままにした音声セッションを手放す（持っていなければ何もしない）
    ///
    /// 鳴っている・用意している間も何もしない。この部品はアプリで 1 つなので、ほかの画面が鳴らしている曲を邪魔しないため
    func releaseKeptSession() {
        switch state {
        case .loading, .playing:
            return
        case .idle, .failed:
            releaseSession()
        }
    }

    // MARK: - Private Methods

    /// 操作の番号を進めて、音を止める（音声セッションと `state` は、呼ぶ側が決める）
    private func haltPlayback() {
        operationNumber += 1
        // 音声セッションを手放す前に、必ず音を止める（鳴ったまま手放すと OS がエラーにする）
        player?.onFinish = nil
        player?.stop()
        player = nil
    }

    /// 電話などの割り込みが始まった・アプリを閉じた、で止める
    ///
    /// 先に数を進めてから止める。`stop()` が `state` を変えて知らせが流れた時点で、
    /// 読む側がもう新しい数を読めるようにするため
    private func stopFromOutside() {
        externalStopCount += 1
        stop()
    }

    /// 割り込みの始まりで止めて印を立て、終わりで印を下ろす（終わりでは鳴らさない・止めない）
    private func handleInterruption(_ change: InterruptionChange) {
        switch change {
        case let .began(isAppSuspension):
            // 止めた知らせが流れた時点で、読む側がもう新しい印を読めるように、先に立てる
            if !isAppSuspension {
                isInterrupted = true
            }
            stopFromOutside()
        case .ended:
            isInterrupted = false
        }
    }

    /// 前の出力先（イヤホンや Bluetooth）が無くなり、本体から鳴る状態なら止める（要件 9 の 16）
    ///
    /// 別のイヤホンなど、外の出力先が残っていれば止めない。出力先が 1 つも読めないときは、
    /// 外の出力先が残っていないので止める（スピーカーから急に鳴るより、黙る側に倒す）
    private func stopIfOutputDeviceWasLost() {
        let isOnlyBuiltIn = currentOutputPorts().allSatisfy { $0 == .builtInSpeaker || $0 == .builtInReceiver }
        guard isOnlyBuiltIn else { return }
        // 先に数を進めてから止めるのは、`stopFromOutside()` と同じ理由
        outputDeviceLostCount += 1
        stop()
    }

    /// 音声を端末に用意して、頭から鳴らす（`toggle` と `play(_:catalog:loops:)` が共有する）
    ///
    /// ⚠️ 必ず `stop()` か `stopKeepingSession()` の直後に呼ぶ。そこで進めた番号を、この操作の番号として覚えるため。
    ///    間に await を挟むと、その間に来た別の操作と番号が同じになり、追い越しを見分けられない
    /// - Parameter userInitiated: 利用者が自分で押したか。false（自動で鳴らす分）なら、音声の用意ができた後にも、
    ///   控える様子（割り込みの間、または通話中に見える）かを聞き、控えるなら鳴らさない（要件 9 の 14）
    private func prepareAndStart(
        _ track: MusicTrack,
        catalog: any MusicCatalogServiceProtocol,
        loops: Bool,
        userInitiated: Bool
    ) async {
        state = .loading(trackId: track.id)
        let operation = operationNumber
        // 見張り: 圏外などでは、音声の用意がなかなか返ってこない（アプリ側に待つ長さの上限が無い）。
        // `loadTimeout` を過ぎても同じ操作のままなら、番号を進めてから失敗にする。
        // 番号が変わるので、後から遅れて届いた用意の結果は、下の確かめで捨てられる（鳴り出さない）。
        let watchdog = Task { [weak self, loadTimeout] in
            do {
                try await Task.sleep(for: loadTimeout)
            } catch {
                // 用意が間に合って取り消された
                return
            }
            guard let self, operation == operationNumber else { return }
            operationNumber += 1
            fail(track, reason: "network", error: LoadError.timedOut)
        }
        let result: Result<URL, Error>
        do {
            result = try await .success(catalog.localAudioURL(for: track))
        } catch {
            result = .failure(error)
        }
        watchdog.cancel()
        // ⚠️ 待っている間に、別の曲が押された・止められた（シートを閉じたなど）・時間切れになったなら、何もしない。
        //    この確かめが無いと、閉じた後に鳴り出したり、2 曲が重なったりする。
        guard operation == operationNumber else { return }
        // 自動で鳴らす分は、鳴らす直前にもう 1 回、控える様子かを聞く（要件 9 の 14）。
        // `play` の入口で聞いた後、端末に無い曲は通信で取るので、待つ間に着信が始まることがある。
        // 鳴らさずに止めて、持ったままの音声セッションがあれば手放す。失敗ではないので、失敗の表示もイベントも出さない。
        // 利用者が押した分は、ここでは止めない（押せば鳴る、を保つ）
        if !userInitiated, holdsAutomaticPlay {
            stop()
            return
        }

        switch result {
        case let .success(url):
            start(track, url: url, loops: loops)
        case let .failure(error):
            let isSizeMismatch = if case MusicCatalogError.sizeMismatch = error { true } else { false }
            fail(track, reason: isSizeMismatch ? "size_mismatch" : "network", error: error)
        }
    }

    /// 端末に用意できた音声を鳴らす
    private func start(_ track: MusicTrack, url: URL, loops: Bool) {
        do {
            let player = try makePlayer(url)
            isSessionInUse = true
            try session.activate()
            guard player.play(loops: loops) else { throw PlaybackError.couldNotStart }
            // 繰り返すときも付けておく。最後まで流れた知らせは来ない見込みだが、
            // 途中で音声を読めなくなったときは来るので、鳴っていないのに「再生中」を残さず止められる
            player.onFinish = { [weak self] in self?.stop() }
            self.player = player
            state = .playing(trackId: track.id)
        } catch {
            fail(track, reason: "playback", error: error)
        }
    }

    /// 音声セッションを手放して失敗を知らせ、少し経ったら元に戻す
    private func fail(_ track: MusicTrack, reason: String, error: Error) {
        // 鳴らし始めに失敗した分だけでなく、読み込みの失敗・時間切れでも手放す。
        // 前の曲から持ったままのことがあり、残すとほかのアプリの音楽が再開できない（要件 9 の 15）
        releaseSession()
        print("❌ 曲を再生できない id=\(track.id) reason=\(reason) error=\(error)")
        logEvent("music_play_failed", ["track_id": track.id, "reason": reason])
        state = .failed(trackId: track.id)

        let operation = operationNumber
        Task { [weak self, failureDuration] in
            try? await Task.sleep(for: failureDuration)
            // 表示している間に押し直されていたら、その操作の状態を消さない
            guard let self, operation == operationNumber else { return }
            state = .idle
        }
    }

    private func releaseSession() {
        guard isSessionInUse else { return }
        isSessionInUse = false
        do {
            try session.deactivate()
        } catch {
            // 音はもう止まっているので、利用者には何も出さない
            print("⚠️ 音声セッションを手放せない error=\(error)")
        }
    }

    /// 割り込みの通知の中身（始まり・終わり）
    private enum InterruptionChange {
        /// - Parameter isAppSuspension: アプリが OS に止められていたことを、後から知らせる分か
        case began(isAppSuspension: Bool)
        case ended

        /// 理由「アプリが止められていた」の値（`AVAudioSession.InterruptionReason.appWasSuspended` と同じ 1）
        ///
        /// この分では印を立てない（終わりの通知が続かず、印が残るため）。
        /// SDK のヘッダーには「iOS 16 からはこの理由は来ない」とあるので、ふだんは通らない見込み。
        /// 名前で書くと、対応する最低の版（iOS 16）で非推奨の警告が出るので、値で書く
        private static let appWasSuspendedReason: UInt = 1

        /// 始まりでも終わりでもない通知なら nil
        init?(_ notification: Notification) {
            guard let typeValue = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt else { return nil }
            switch typeValue {
            case AVAudioSession.InterruptionType.began.rawValue:
                let reason = notification.userInfo?[AVAudioSessionInterruptionReasonKey] as? UInt
                self = .began(isAppSuspension: reason == Self.appWasSuspendedReason)
            case AVAudioSession.InterruptionType.ended.rawValue:
                self = .ended
            default:
                return nil
            }
        }
    }

    private enum PlaybackError: Error {
        case couldNotStart
    }

    private enum LoadError: Error {
        /// 音声の用意が `loadTimeout` までに終わらなかった
        case timedOut
    }
}

// MARK: - 本物

/// 本物の再生（`AVAudioPlayer`）
final class SystemAudioPlayer: NSObject, AudioPlaying, AVAudioPlayerDelegate {
    var onFinish: (() -> Void)?
    private let player: AVAudioPlayer

    /// - Throws: 音声として読めないファイルのとき
    init(url: URL) throws {
        player = try AVAudioPlayer(contentsOf: url)
        super.init()
        player.delegate = self
    }

    func play(loops: Bool) -> Bool {
        // -1 は「`stop()` を呼ぶまで繰り返す」、0 は「1 回だけ鳴らす」という AVAudioPlayer の決まり。
        // 鳴らし始める前に決めておく（1 回だけのときも、既定の値に頼らず毎回入れる）
        player.numberOfLoops = loops ? -1 : 0
        return player.play()
    }

    func stop() {
        player.stop()
    }

    func audioPlayerDidFinishPlaying(_: AVAudioPlayer, successfully _: Bool) {
        onFinish?()
    }

    /// 途中で音声を読めなくなったときも、最後まで流れたのと同じに扱う（鳴っていないのに「再生中」を残さない）
    func audioPlayerDecodeErrorDidOccur(_: AVAudioPlayer, error _: Error?) {
        onFinish?()
    }
}

/// 本物の音声セッション
struct SystemAudioSession: AudioSessionControlling {
    nonisolated init() {}

    func activate() throws {
        let session = AVAudioSession.sharedInstance()
        // `.playback` は消音スイッチが入っていても鳴る。最初の 1 回は必ず利用者が自分で押すので、それでよい
        // （「空を仰ぐ」が自動で鳴らすのも、音のボタンを押した後だけ）
        try session.setCategory(.playback)
        try session.setActive(true)
    }

    func deactivate() throws {
        let session = AVAudioSession.sharedInstance()
        // 既定（消音スイッチに従う）に戻す。残すと、「空を動かす」の動画まで消音中に鳴るようになる
        defer { try? session.setCategory(.soloAmbient) }
        // `.notifyOthersOnDeactivation` が、止まっていた他のアプリに「再開してよい」と伝える
        try session.setActive(false, options: .notifyOthersOnDeactivation)
    }
}
