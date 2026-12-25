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

    private let session: any AudioSessionControlling
    private let makePlayer: @MainActor (URL) throws -> any AudioPlaying
    private let failureDuration: Duration
    private let loadTimeout: Duration
    private let logEvent: (String, [String: Any]) -> Void

    private var player: (any AudioPlaying)?
    /// 音声セッションを使っているか（使っていないのに手放して、他のアプリに余計な合図を送らないため）
    private var isSessionInUse = false
    /// 操作の番号。止めるたびに進める。
    /// 音声の用意を待っている間に「別の曲を押した・画面を閉じた」ことを、番号が変わったことで知る。
    private var operationNumber = 0
    private var cancellables: Set<AnyCancellable> = []

    /// - Parameters:
    ///   - session: 音声セッション
    ///   - makePlayer: 端末のファイルから、鳴らすものを作る
    ///   - notificationCenter: 割り込みと、アプリを閉じた合図を受け取る先
    ///   - failureDuration: 失敗の表示を出しておく長さ
    ///   - loadTimeout: 音声の用意を待つ長さ。過ぎたら失敗にする
    ///   - logEvent: 解析イベントの送り口（名前と項目）
    init(
        session: any AudioSessionControlling = SystemAudioSession(),
        makePlayer: @escaping @MainActor (URL) throws -> any AudioPlaying = { try SystemAudioPlayer(url: $0) },
        notificationCenter: NotificationCenter = .default,
        failureDuration: Duration = .seconds(3),
        loadTimeout: Duration = .seconds(30),
        logEvent: @escaping (String, [String: Any]) -> Void = { name, parameters in
            LoggingService.shared.logEvent(name, parameters: parameters)
        }
    ) {
        self.session = session
        self.makePlayer = makePlayer
        self.failureDuration = failureDuration
        self.loadTimeout = loadTimeout
        self.logEvent = logEvent

        // 電話などの割り込みが「始まった」ときと、アプリを閉じたときに止める（バックグラウンド再生はしない）。
        // 割り込みが「終わった」通知では何もしない（勝手に鳴り直さない）。
        let interruptionBegan = notificationCenter.publisher(for: AVAudioSession.interruptionNotification)
            .filter { notification in
                let type = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                return type == AVAudioSession.InterruptionType.began.rawValue
            }
        notificationCenter.publisher(for: UIApplication.didEnterBackgroundNotification)
            .merge(with: interruptionBegan)
            .sink { [weak self] _ in
                // どちらの通知も、ふだんは OS がメインスレッドで送る。そのときは、その場で止める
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
        let wasActive = isActive(track)
        stop()
        guard !wasActive else { return }

        // 試聴と投稿の詳細は、押したときに 1 回だけ鳴らす決まりなので、繰り返さない
        await prepareAndStart(track, catalog: catalog, loops: false)
    }

    /// 頭から鳴らす。鳴っている曲は止める。`toggle` と違い、同じ曲でも止めずに頭から鳴らす
    ///
    /// 「空を仰ぐ」は、同じ曲の付いた投稿が続いても、進むたびに頭から鳴らす。
    /// `toggle` を使うと、同じ曲のときに止まってしまうので、別の口にしている。
    /// - Parameters:
    ///   - track: 鳴らす曲
    ///   - catalog: 音声を端末に用意する部品
    ///   - loops: true なら、止めるまで繰り返す
    func play(_ track: MusicTrack, catalog: any MusicCatalogServiceProtocol, loops: Bool) async {
        // 先に止めて操作の番号を進める。前に頼んだ曲がまだ読み込み中でも、番号が変わるので後から鳴り出さない
        stop()
        await prepareAndStart(track, catalog: catalog, loops: loops)
    }

    /// 止める（用意している途中なら、用意できても鳴らさない）
    func stop() {
        operationNumber += 1
        // 音声セッションを手放す前に、必ず音を止める（鳴ったまま手放すと OS がエラーにする）
        player?.onFinish = nil
        player?.stop()
        player = nil
        releaseSession()
        state = .idle
    }

    // MARK: - Private Methods

    /// 電話などの割り込みが始まった・アプリを閉じた、で止める
    ///
    /// 先に数を進めてから止める。`stop()` が `state` を変えて知らせが流れた時点で、
    /// 読む側がもう新しい数を読めるようにするため
    private func stopFromOutside() {
        externalStopCount += 1
        stop()
    }

    /// 音声を端末に用意して、頭から鳴らす（`toggle` と `play(_:catalog:loops:)` が共有する）
    ///
    /// ⚠️ 必ず `stop()` の直後に呼ぶ。`stop()` が進めた番号を、この操作の番号として覚えるため。
    ///    間に await を挟むと、その間に来た別の操作と番号が同じになり、追い越しを見分けられない
    private func prepareAndStart(_ track: MusicTrack, catalog: any MusicCatalogServiceProtocol, loops: Bool) async {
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
            releaseSession()
            fail(track, reason: "playback", error: error)
        }
    }

    /// 失敗を知らせ、少し経ったら元に戻す
    private func fail(_ track: MusicTrack, reason: String, error: Error) {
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
