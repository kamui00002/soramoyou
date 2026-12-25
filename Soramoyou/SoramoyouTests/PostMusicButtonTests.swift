//
//  PostMusicButtonTests.swift
//  SoramoyouTests
//
//  詳細画面の曲のボタン（PostMusicButtonModel）を確かめる ⭐️
//  - 出す・出さないの決め方（曲が引けた／取り下げ済み／引けなかった）
//  - 押したときの動きと、計装 `music_played` が「鳴らし始めるときだけ 1 回」送られること
//  - 画面を離れたときに、この曲だけを止めること
//  - 見た目と読み上げの決め方（純関数）
//  一覧の部品・音声セッション・再生の部品を差し替えるので、音は出ず、通信もしない。
//

import FirebaseFirestore
@testable import Soramoyou
import XCTest

// 曲の再生の試験（MusicPlayerTests）と同じく、同じ名前の型と取り違えないようにアプリ側の型を指す
private typealias MusicPlayer = Soramoyou.MusicPlayer
private typealias MusicTrack = Soramoyou.MusicTrack

@MainActor
final class PostMusicButtonTests: XCTestCase {
    // MARK: - Setup

    private var catalog: FakePostMusicCatalog!
    private var session: SilentAudioSession!
    private var player: MusicPlayer!
    /// 作られた再生の部品（作られた順）
    private var audioPlayers: [SilentAudioPlayer] = []
    /// 送られた解析イベント（ボタンと再生の部品の両方から）
    private var events: [(name: String, parameters: [String: Any])] = []

    override func setUp() async throws {
        catalog = FakePostMusicCatalog()
        session = SilentAudioSession()
        audioPlayers = []
        events = []
        player = MusicPlayer(
            session: session,
            makePlayer: { [unowned self] url in
                let audioPlayer = SilentAudioPlayer(url: url)
                audioPlayers.append(audioPlayer)
                return audioPlayer
            },
            notificationCenter: NotificationCenter(),
            // 試験の途中で失敗の表示が消えたり、時間切れが起きたりしないように長くする
            failureDuration: .seconds(60),
            loadTimeout: .seconds(60),
            logEvent: { [unowned self] in events.append(($0, $1)) }
        )
    }

    private func makeModel() -> PostMusicButtonModel {
        PostMusicButtonModel(
            catalog: catalog,
            player: player,
            logEvent: { [unowned self] in events.append(($0, $1)) }
        )
    }

    private func track(_ id: String, title: String? = nil) throws -> MusicTrack {
        try MusicTrack(id: id, data: [
            "trackId": id,
            "title": title ?? "曲 \(id)",
            "mood": "calm",
            "durationSec": NSNumber(value: 30),
            "storagePath": "music/\(id).m4a",
            "bytes": NSNumber(value: 8),
            "order": NSNumber(value: 0),
            "isActive": NSNumber(value: true),
            "addedAt": Timestamp(date: Date(timeIntervalSince1970: 1_780_000_000)),
        ])
    }

    /// 曲を引き終えたボタンを作る
    private func loadedModel(_ track: MusicTrack) async -> PostMusicButtonModel {
        catalog.tracks[track.id] = track
        let model = makeModel()
        await model.load(trackId: track.id)
        XCTAssertEqual(model.phase, .ready(track), "前提: 曲が引けている")
        return model
    }

    /// 送られた `music_played` の項目（送られた順）
    private var playedEvents: [[String: Any]] {
        events.filter { $0.name == "music_played" }.map(\.parameters)
    }

    /// ボタンを押して、音声の用意を頼むところまで進める（MusicPlayerTests の press と同じ形）。
    /// `catalog.holdsAudio` が true なら、`catalog.finishAudio` を呼ぶまで用意は終わらない
    private func pressUntilAudioRequested(_ model: PostMusicButtonModel) async -> Task<Void, Never> {
        let requestCount = catalog.audioRequestCount
        let task = Task { await model.toggle(isOwnPost: false) }
        while catalog.audioRequestCount == requestCount {
            await Task.yield()
        }
        return task
    }

    // MARK: - 出す・出さない

    /// 公開中の曲が引けたら、その曲のボタンを出すこと。引くだけでは鳴らさず、何も送らないこと
    func testLoadShowsPublishedTrack() async throws {
        let track = try track("sora-001", title: "あさやけ")
        catalog.tracks["sora-001"] = track
        let model = makeModel()
        XCTAssertEqual(model.phase, .looking, "引き終わるまでは何も出さない")

        await model.load(trackId: "sora-001")

        XCTAssertEqual(model.phase, .ready(track))
        XCTAssertEqual(catalog.lookedUpIds, ["sora-001"])
        XCTAssertEqual(catalog.audioRequestCount, 0, "自動では鳴らさない（音声も用意しない）")
        XCTAssertEqual(player.state, .idle)
        XCTAssertTrue(events.isEmpty)
    }

    /// 取り下げ済み・一覧に無い ID（一覧の部品が nil を返す）は、ボタンを出さず、エラーも出さないこと
    func testLoadHidesWithdrawnTrack() async {
        let model = makeModel()

        await model.load(trackId: "sora-404")

        XCTAssertEqual(model.phase, .unavailable)
        XCTAssertTrue(events.isEmpty, "取り下げ済みは失敗として数えない")
    }

    /// 曲を引けない（圏外で端末にも写しが無いなど）ときは、落ちずにボタンを出さないこと
    func testLoadHidesWhenLookupFails() async {
        catalog.lookupError = FakeLookupError()
        let model = makeModel()

        await model.load(trackId: "sora-001")

        XCTAssertEqual(model.phase, .unavailable)
        XCTAssertEqual(player.state, .idle)
    }

    // MARK: - 押す

    /// 押すと鳴り、`music_played` が 1 回だけ、曲の ID・曲名・自分の投稿か、つきで送られること
    func testPressPlaysAndSendsMusicPlayedOnce() async throws {
        let model = try await loadedModel(track("sora-001", title: "あさやけ"))

        await model.toggle(isOwnPost: false)

        XCTAssertEqual(player.state, .playing(trackId: "sora-001"))
        XCTAssertEqual(audioPlayers.count, 1)
        XCTAssertEqual(playedEvents.count, 1)
        XCTAssertEqual(playedEvents.first?["track_id"] as? String, "sora-001")
        XCTAssertEqual(playedEvents.first?["track_title"] as? String, "あさやけ")
        XCTAssertEqual(playedEvents.first?["is_own_post"] as? Bool, false)
        XCTAssertEqual(Set(playedEvents.first.map { Array($0.keys) } ?? []), ["track_id", "track_title", "is_own_post"],
                       "項目は設計書 §6 の 3 つだけ")
    }

    /// 自分の投稿で押したときは `is_own_post` が true になること
    func testPressOnOwnPostSendsIsOwnPost() async throws {
        let model = try await loadedModel(track("sora-001"))

        await model.toggle(isOwnPost: true)

        XCTAssertEqual(playedEvents.first?["is_own_post"] as? Bool, true)
    }

    /// 鳴っているときにもう一度押すと止まり、`music_played` は増えないこと
    func testPressAgainStopsWithoutSending() async throws {
        let model = try await loadedModel(track("sora-001"))
        await model.toggle(isOwnPost: false)

        await model.toggle(isOwnPost: false)

        XCTAssertEqual(player.state, .idle)
        XCTAssertEqual(audioPlayers.map(\.isPlaying), [false])
        XCTAssertEqual(playedEvents.count, 1, "止めるときは送らない")
        XCTAssertEqual(catalog.audioRequestCount, 1, "止めるときは音声を用意し直さない")
    }

    /// 音声を用意している途中（くるくる）にもう一度押すと止まり、`music_played` は増えないこと。
    /// 後から用意ができても鳴らないこと
    func testPressAgainWhileLoadingStopsWithoutSending() async throws {
        let model = try await loadedModel(track("sora-001"))
        catalog.holdsAudio = true
        let firstPress = await pressUntilAudioRequested(model)
        XCTAssertEqual(player.state, .loading(trackId: "sora-001"), "前提: 用意している途中")

        await model.toggle(isOwnPost: false)

        XCTAssertEqual(player.state, .idle)
        XCTAssertEqual(playedEvents.count, 1, "用意している途中に押して止めるときは送らない")
        // 待たせた用意は必ず返して、1 回目の押しを終わらせる（返さないと、その処理が終わらないまま残る）
        catalog.finishAudio(.success(URL(fileURLWithPath: "/music/sora-001.m4a")))
        await firstPress.value
        XCTAssertEqual(player.state, .idle, "止めた後に用意ができても鳴らない")
        XCTAssertTrue(audioPlayers.isEmpty)
    }

    /// 音声を用意できなかったとき、`music_played` の後に `music_play_failed` が 1 回ずつ送られ、
    /// ボタンが失敗の見た目（▶ と、下に失敗の文）になること
    func testAudioFailureSendsPlayedThenFailed() async throws {
        let track = try track("sora-001")
        let model = await loadedModel(track)
        catalog.audioError = FakeAudioError()

        await model.toggle(isOwnPost: false)

        // 順も見る: `music_played` は押したとき（鳴らし始める前）に送る
        XCTAssertEqual(events.map(\.name), ["music_played", "music_play_failed"])
        XCTAssertEqual(PostMusicButtonModel.display(for: track, playerState: player.state), .failed)
        XCTAssertTrue(audioPlayers.isEmpty)
    }

    /// 最後まで流れて止まっても `music_played` は増えず、もう一度押すと、また 1 回送られること
    func testFinishingDoesNotSendAndPressingAgainSendsAgain() async throws {
        let model = try await loadedModel(track("sora-001"))
        await model.toggle(isOwnPost: false)

        audioPlayers[0].finish()

        XCTAssertEqual(player.state, .idle)
        XCTAssertEqual(playedEvents.count, 1, "最後まで流れたときは送らない")

        await model.toggle(isOwnPost: false)

        XCTAssertEqual(player.state, .playing(trackId: "sora-001"))
        XCTAssertEqual(playedEvents.count, 2, "鳴らし始めるたびに 1 回")
    }

    /// 別の画面の曲が鳴っているときに押すと、その曲に切り替わり、`music_played` が送られること
    func testPressSwitchesFromAnotherTrack() async throws {
        let other = try track("sora-002")
        await player.toggle(other, catalog: catalog)
        XCTAssertEqual(player.state, .playing(trackId: "sora-002"), "前提: 別の曲が鳴っている")
        let model = try await loadedModel(track("sora-001"))

        await model.toggle(isOwnPost: false)

        XCTAssertEqual(player.state, .playing(trackId: "sora-001"))
        XCTAssertEqual(audioPlayers.map(\.isPlaying), [false, true], "前の曲は止まる（2 曲は重ならない）")
        XCTAssertEqual(playedEvents.map { $0["track_id"] as? String }, ["sora-001"])
    }

    /// 曲を引き終える前（ボタンが出ていない）に押されても、何もしないこと
    func testPressBeforeLoadDoesNothing() async {
        let model = makeModel()

        await model.toggle(isOwnPost: false)

        XCTAssertEqual(player.state, .idle)
        XCTAssertEqual(catalog.audioRequestCount, 0)
        XCTAssertTrue(events.isEmpty)
    }

    /// 取り下げ済みの投稿で押されても、何もしないこと
    func testPressOnWithdrawnTrackDoesNothing() async {
        let model = makeModel()
        await model.load(trackId: "sora-404")

        await model.toggle(isOwnPost: false)

        XCTAssertEqual(player.state, .idle)
        XCTAssertTrue(events.isEmpty)
    }

    // MARK: - 画面を離れる

    /// 画面を離れると、この曲を止めて音声セッションを手放すこと
    func testStopIfActiveStopsThisTrack() async throws {
        let model = try await loadedModel(track("sora-001"))
        await model.toggle(isOwnPost: false)

        model.stopIfActive()

        XCTAssertEqual(player.state, .idle)
        XCTAssertEqual(audioPlayers.map(\.isPlaying), [false])
        XCTAssertEqual(session.calls, [.activate, .deactivate], "止まった後、他のアプリの音楽が再開できる")
        XCTAssertEqual(playedEvents.count, 1, "止めるときは送らない")
    }

    /// 音声を用意している途中（くるくる）に画面を離れても止まり、後から用意ができても鳴らないこと
    /// （押してすぐ詳細を閉じた・タグ詳細を開いた、とき、閉じた後に鳴り出さない）
    func testStopIfActiveWhileLoadingNeverPlays() async throws {
        let model = try await loadedModel(track("sora-001"))
        catalog.holdsAudio = true
        let press = await pressUntilAudioRequested(model)
        XCTAssertEqual(player.state, .loading(trackId: "sora-001"), "前提: 用意している途中")

        model.stopIfActive()

        XCTAssertEqual(player.state, .idle)
        // 待たせた用意は必ず返して、押した処理を終わらせる
        catalog.finishAudio(.success(URL(fileURLWithPath: "/music/sora-001.m4a")))
        await press.value
        XCTAssertEqual(player.state, .idle, "止めた後に用意ができても鳴らない")
        XCTAssertTrue(audioPlayers.isEmpty)
        XCTAssertEqual(playedEvents.count, 1, "止めるときは送らない")
    }

    /// 画面を離れても、別の画面で鳴らし始めた曲は止めないこと
    func testStopIfActiveLeavesAnotherTrack() async throws {
        let model = try await loadedModel(track("sora-001"))
        let other = try track("sora-002")
        await player.toggle(other, catalog: catalog)

        model.stopIfActive()

        XCTAssertEqual(player.state, .playing(trackId: "sora-002"))
        XCTAssertEqual(audioPlayers.map(\.isPlaying), [true])
    }

    /// 何も鳴っていないときに画面を離れても、音声セッションに触らないこと
    func testStopIfActiveWhenIdleDoesNothing() async throws {
        let model = try await loadedModel(track("sora-001"))

        model.stopIfActive()

        XCTAssertEqual(player.state, .idle)
        XCTAssertEqual(session.calls, [], "使っていない音声セッションを手放して、他のアプリに余計な合図を送らない")
    }

    // MARK: - 見た目と読み上げ（純関数）

    /// 再生の部品の状態から、この曲のボタンの見た目が決まること（他の曲の状態は「止まっている」）
    func testDisplay() throws {
        let track = try track("sora-001")
        let display = { (state: MusicPlayer.State) in PostMusicButtonModel.display(for: track, playerState: state) }

        XCTAssertEqual(display(.idle), .stopped)
        XCTAssertEqual(display(.loading(trackId: "sora-001")), .loading)
        XCTAssertEqual(display(.playing(trackId: "sora-001")), .playing)
        XCTAssertEqual(display(.failed(trackId: "sora-001")), .failed)
        XCTAssertEqual(display(.loading(trackId: "sora-002")), .stopped)
        XCTAssertEqual(display(.playing(trackId: "sora-002")), .stopped)
        XCTAssertEqual(display(.failed(trackId: "sora-002")), .stopped, "失敗の文は、失敗した曲のボタンにだけ出す")
    }

    /// 読み上げは、押すと鳴るときは「再生」、押すと止まるとき（用意している途中を含む）は「停止」
    func testAccessibilityLabel() {
        let label = { (display: PostMusicButtonModel.Display) in
            PostMusicButtonModel.accessibilityLabel(title: "あさやけ", display: display)
        }

        XCTAssertEqual(label(.stopped), "曲 あさやけ を再生")
        XCTAssertEqual(label(.failed), "曲 あさやけ を再生")
        XCTAssertEqual(label(.loading), "曲 あさやけ を停止")
        XCTAssertEqual(label(.playing), "曲 あさやけ を停止")
    }

    /// 読み上げの状態は、音声を用意している間（くるくる）だけ「読み込み中」、ほかは空であること
    func testAccessibilityValue() {
        XCTAssertEqual(PostMusicButtonModel.accessibilityValue(display: .loading), "読み込み中")
        XCTAssertEqual(PostMusicButtonModel.accessibilityValue(display: .stopped), "")
        XCTAssertEqual(PostMusicButtonModel.accessibilityValue(display: .playing), "")
        XCTAssertEqual(PostMusicButtonModel.accessibilityValue(display: .failed), "")
    }
}

// MARK: - 偽物

private struct FakeLookupError: Error {}

private struct FakeAudioError: Error {}

/// 決めた曲を返すだけの一覧の部品。音声はふだんすぐに用意できたことにする
///
/// `holdsAudio` を true にすると、音声の用意を試験が `finishAudio` で合図するまで待たせる（「用意している途中」を作るため）。
/// 待たせる置き場を、試験とボタンの両方から触るので、メインの上だけで動かす（MusicPlayerTests の ManualMusicCatalog と同じ）
@MainActor
private final class FakePostMusicCatalog: MusicCatalogServiceProtocol {
    /// ID から引ける曲（無い ID は nil＝取り下げ済み）
    var tracks: [String: MusicTrack] = [:]
    /// 曲を引くときに返す失敗（nil なら失敗しない）
    var lookupError: Error?
    /// 音声を用意するときに返す失敗（nil なら失敗しない）
    var audioError: Error?
    /// true なら、音声の用意を `finishAudio` まで待たせる
    var holdsAudio = false
    /// 引かれた ID（引かれた順）
    private(set) var lookedUpIds: [String] = []
    /// 音声の用意を頼まれた回数
    private(set) var audioRequestCount = 0
    /// 待たせている音声の用意（頼まれた順）
    private var waitingAudio: [CheckedContinuation<URL, Error>] = []

    func track(id: String) async throws -> MusicTrack? {
        lookedUpIds.append(id)
        if let lookupError { throw lookupError }
        return tracks[id]
    }

    func localAudioURL(for track: MusicTrack) async throws -> URL {
        if let audioError {
            audioRequestCount += 1
            throw audioError
        }
        guard holdsAudio else {
            audioRequestCount += 1
            return URL(fileURLWithPath: "/music/\(track.id).m4a")
        }
        // 回数を進めるのと、待つ置き場に入れるのを、同じ区切り（途中で他の処理が割り込まない所）で行う。
        // 試験は回数が進んだのを見てから `finishAudio` を呼ぶので、そのときには必ず置き場に入っている
        return try await withCheckedThrowingContinuation {
            waitingAudio.append($0)
            audioRequestCount += 1
        }
    }

    /// 待たせている音声の用意のうち、いちばん前の分に結果を返す
    func finishAudio(_ result: Result<URL, Error>) {
        waitingAudio.removeFirst().resume(with: result)
    }

    func selectableTracks(matching _: Mood?) async throws -> [MusicTrack] {
        fatalError("この試験では使いません")
    }
}

/// 呼ばれた順番を覚えるだけの音声セッション
@MainActor
private final class SilentAudioSession: AudioSessionControlling {
    enum Call {
        case activate
        case deactivate
    }

    private(set) var calls: [Call] = []

    func activate() throws {
        calls.append(.activate)
    }

    func deactivate() throws {
        calls.append(.deactivate)
    }
}

/// 音を出さない再生の部品
@MainActor
private final class SilentAudioPlayer: AudioPlaying {
    let url: URL
    private(set) var isPlaying = false
    var onFinish: (() -> Void)?

    init(url: URL) {
        self.url = url
    }

    func play(loops _: Bool) -> Bool {
        isPlaying = true
        return true
    }

    func stop() {
        isPlaying = false
    }

    /// 最後まで流れたことにする
    func finish() {
        isPlaying = false
        onFinish?()
    }
}
