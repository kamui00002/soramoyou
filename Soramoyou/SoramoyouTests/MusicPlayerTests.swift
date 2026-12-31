//
//  MusicPlayerTests.swift
//  SoramoyouTests
//
//  曲を鳴らす部品の状態の移り変わりと、音声セッションの取り方・手放し方を確かめる ⭐️
//  音を鳴らす部分・音声セッション・音声の用意を差し替えるので、音は出ず、通信もしない。
//  音声の用意は、試験が合図するまで待たせる（「読み込み中に別の曲を押す」などを、狙った順番で起こすため）。
//

import AVFAudio
import FirebaseFirestore
@testable import Soramoyou
import UIKit
import XCTest

// AVFAudio が連れてくる AudioToolbox にも同じ名前の型があり、そのままではどちらか決まらずビルドできない
private typealias MusicPlayer = Soramoyou.MusicPlayer
private typealias MusicTrack = Soramoyou.MusicTrack

@MainActor
final class MusicPlayerTests: XCTestCase {
    // MARK: - Setup

    private var session: FakeAudioSession!
    private var catalog: ManualMusicCatalog!
    private var notificationCenter: NotificationCenter!
    /// 作られた再生の部品（作られた順）
    private var players: [FakeAudioPlayer] = []
    /// 次に作る再生の部品が、鳴らし始めに失敗するか
    private var playSucceeds = true
    /// 今、音が出る先
    private var outputPorts: [AVAudioSession.Port] = [.builtInSpeaker]
    /// 今、通話中に見えるか。
    /// 省いたときの既定は本物の音声セッションを読み、試験を流す端末の様子で結果が変わりうるので、ここで固定する
    private var isCallVisible = false
    /// 送られた解析イベント
    private var events: [(name: String, parameters: [String: Any])] = []

    override func setUp() async throws {
        outputPorts = [.builtInSpeaker]
        isCallVisible = false
        session = FakeAudioSession()
        catalog = ManualMusicCatalog()
        notificationCenter = NotificationCenter()
        players = []
        playSucceeds = true
        events = []
    }

    /// - Parameters:
    ///   - failureDuration: 失敗の表示を出しておく長さ（既定は長くして、試験の途中で消えないように）
    ///   - loadTimeout: 音声の用意を待つ長さ（既定は長くして、時間切れの試験以外では起きないように）
    private func makePlayer(failureDuration: Duration = .seconds(60), loadTimeout: Duration = .seconds(60)) -> MusicPlayer {
        MusicPlayer(
            session: session,
            makePlayer: { [unowned self] url in
                let player = FakeAudioPlayer(url: url, playSucceeds: playSucceeds)
                players.append(player)
                return player
            },
            currentOutputPorts: { [unowned self] in outputPorts },
            isVoiceCallActive: { [unowned self] in isCallVisible },
            notificationCenter: notificationCenter,
            failureDuration: failureDuration,
            loadTimeout: loadTimeout,
            logEvent: { [unowned self] in events.append(($0, $1)) }
        )
    }

    private func track(_ id: String) throws -> MusicTrack {
        try MusicTrack(id: id, data: [
            "trackId": id,
            "title": "曲 \(id)",
            "mood": "calm",
            "durationSec": NSNumber(value: 30),
            "storagePath": "music/\(id).m4a",
            "bytes": NSNumber(value: 8),
            "order": NSNumber(value: 0),
            "isActive": NSNumber(value: true),
            "addedAt": Timestamp(date: Date(timeIntervalSince1970: 1_780_000_000)),
        ])
    }

    /// ▶ を押して、音声の用意を頼むところまで進める
    private func press(_ track: MusicTrack, on player: MusicPlayer) async -> Task<Void, Never> {
        let requestCount = catalog.requestCount
        let task = Task { await player.toggle(track, catalog: catalog) }
        while catalog.requestCount == requestCount {
            await Task.yield()
        }
        return task
    }

    /// ▶ を押して、鳴り始めるところまで進める
    private func startPlaying(_ track: MusicTrack, on player: MusicPlayer) async {
        let task = await press(track, on: player)
        catalog.finish(.success(Self.url(of: track)))
        await task.value
        XCTAssertEqual(player.state, .playing(trackId: track.id), "前提: 鳴っている")
    }

    private static func url(of track: MusicTrack) -> URL {
        URL(fileURLWithPath: "/music/\(track.id).m4a")
    }

    // MARK: - 押す

    /// 押すと読み込み中になり、用意ができたら鳴ること（用意ができるまでは音声セッションを取らない）
    func testToggleLoadsThenPlays() async throws {
        let player = makePlayer()
        let track = try track("sora-001")

        let task = await press(track, on: player)
        XCTAssertEqual(player.state, .loading(trackId: "sora-001"))
        XCTAssertEqual(session.calls, [], "読み込み中は、他のアプリの音楽を止めない")

        catalog.finish(.success(Self.url(of: track)))
        await task.value
        XCTAssertEqual(player.state, .playing(trackId: "sora-001"))
        XCTAssertEqual(players.map(\.url), [Self.url(of: track)])
        XCTAssertEqual(players.map(\.isPlaying), [true])
        XCTAssertEqual(session.calls, [.activate])
    }

    /// 鳴っている曲をもう一度押すと止まり、音声セッションを手放すこと
    func testToggleSameTrackStops() async throws {
        let player = makePlayer()
        let track = try track("sora-001")
        await startPlaying(track, on: player)

        await player.toggle(track, catalog: catalog)

        XCTAssertEqual(player.state, .idle)
        XCTAssertEqual(players.map(\.isPlaying), [false])
        XCTAssertEqual(session.calls, [.activate, .deactivate])
        XCTAssertEqual(catalog.requestCount, 1, "止めるときは、音声を用意し直さない")
    }

    /// 別の曲を押すと、前の曲が止まって、その曲だけが鳴ること
    func testToggleAnotherTrackSwitches() async throws {
        let player = makePlayer()
        try await startPlaying(track("sora-001"), on: player)

        try await startPlaying(track("sora-002"), on: player)

        XCTAssertEqual(players.map(\.isPlaying), [false, true])
        XCTAssertEqual(session.calls, [.activate, .deactivate, .activate])
    }

    // MARK: - 読み込み中の追い越し

    /// 読み込み中に止めたら（シートを閉じたなど）、用意ができても鳴らないこと
    func testStopWhileLoadingNeverPlays() async throws {
        let player = makePlayer()
        let track = try track("sora-001")
        let task = await press(track, on: player)

        player.stop()
        catalog.finish(.success(Self.url(of: track)))
        await task.value

        XCTAssertEqual(player.state, .idle)
        XCTAssertTrue(players.isEmpty)
        XCTAssertEqual(session.calls, [])
    }

    /// 読み込み中に別の曲を押したら、先に頼んだ曲は、用意ができても鳴らないこと
    func testSwitchWhileLoadingPlaysOnlyLastTrack() async throws {
        let player = makePlayer()
        let first = try track("sora-001")
        let second = try track("sora-002")
        let firstTask = await press(first, on: player)
        let secondTask = await press(second, on: player)

        catalog.finish(.success(Self.url(of: first)))
        await firstTask.value
        XCTAssertEqual(player.state, .loading(trackId: "sora-002"))

        catalog.finish(.success(Self.url(of: second)))
        await secondTask.value
        XCTAssertEqual(player.state, .playing(trackId: "sora-002"))
        XCTAssertEqual(players.map(\.url), [Self.url(of: second)])
    }

    /// 読み込み中に「止める → 同じ曲をもう一度押す」としても、二重に鳴らないこと
    ///
    /// 状態（読み込み中の曲の ID）だけを見ると、1 回目と 2 回目を区別できない
    func testPressingSameTrackAgainWhileLoadingPlaysOnce() async throws {
        let player = makePlayer()
        let track = try track("sora-001")
        let firstTask = await press(track, on: player)
        await player.toggle(track, catalog: catalog)
        XCTAssertEqual(player.state, .idle, "読み込み中にもう一度押すと、やめる")
        let secondTask = await press(track, on: player)

        catalog.finish(.success(Self.url(of: track)))
        await firstTask.value
        XCTAssertEqual(player.state, .loading(trackId: "sora-001"))

        catalog.finish(.success(Self.url(of: track)))
        await secondTask.value
        XCTAssertEqual(player.state, .playing(trackId: "sora-001"))
        XCTAssertEqual(players.count, 1)
    }

    /// 止めた後に届いた失敗は、画面にも解析にも出さないこと
    func testFailureAfterStopIsIgnored() async throws {
        let player = makePlayer()
        let task = try await press(track("sora-001"), on: player)

        player.stop()
        catalog.finish(.failure(URLError(.notConnectedToInternet)))
        await task.value

        XCTAssertEqual(player.state, .idle)
        XCTAssertTrue(events.isEmpty)
    }

    // MARK: - ひとりでに止まる

    /// 最後まで流れたら止まり、音声セッションを手放すこと（繰り返さない）
    func testFinishingReturnsToIdle() async throws {
        let player = makePlayer()
        try await startPlaying(track("sora-001"), on: player)

        players[0].finish()

        XCTAssertEqual(player.state, .idle)
        XCTAssertEqual(session.calls, [.activate, .deactivate])
        XCTAssertEqual(players.count, 1)
    }

    /// 電話などの割り込みが始まったら止まること
    func testInterruptionBeganStops() async throws {
        let player = makePlayer()
        try await startPlaying(track("sora-001"), on: player)

        postInterruption(.began)

        XCTAssertEqual(player.state, .idle)
        XCTAssertEqual(players.map(\.isPlaying), [false])
        XCTAssertEqual(session.calls, [.activate, .deactivate])
    }

    /// 割り込みが終わった通知では、鳴っている曲を止めないこと
    func testInterruptionEndedDoesNotStop() async throws {
        let player = makePlayer()
        try await startPlaying(track("sora-001"), on: player)

        postInterruption(.ended)

        XCTAssertEqual(player.state, .playing(trackId: "sora-001"))
    }

    /// アプリを閉じたら止まること
    func testEnteringBackgroundStops() async throws {
        let player = makePlayer()
        try await startPlaying(track("sora-001"), on: player)

        notificationCenter.post(name: UIApplication.didEnterBackgroundNotification, object: nil)

        XCTAssertEqual(player.state, .idle)
        XCTAssertEqual(players.map(\.isPlaying), [false])
        XCTAssertEqual(session.calls, [.activate, .deactivate])
    }

    /// 割り込みの通知がメイン以外のスレッドで届いても、落ちずに止まること（メインへ送り直して止める）
    func testInterruptionFromBackgroundThreadStops() async throws {
        let player = makePlayer()
        try await startPlaying(track("sora-001"), on: player)

        let center = notificationCenter!
        let typeValue = AVAudioSession.InterruptionType.began.rawValue
        await Task.detached {
            XCTAssertFalse(Thread.isMainThread, "前提: メイン以外から送る")
            center.post(
                name: AVAudioSession.interruptionNotification,
                object: nil,
                userInfo: [AVAudioSessionInterruptionTypeKey: NSNumber(value: typeValue)]
            )
        }.value

        // メインへ送り直した分を待つ（止まらないときに試験ごと止まらないよう、5 秒で見切る）
        let deadline = ContinuousClock.now + .seconds(5)
        while player.state != .idle, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(player.state, .idle)
        XCTAssertEqual(players.map(\.isPlaying), [false])
        XCTAssertEqual(session.calls, [.activate, .deactivate])
    }

    /// 割り込みが始まった・アプリを閉じた、のたびに「外から止められた回数」が 1 ずつ増えること。
    /// 鳴っていなくても増えること（「空を仰ぐ」が待っている間は、まだ何も鳴っていないため。sky-gaze 7.2）
    func testExternalStopCountIncreasesOnInterruptionAndBackground() async throws {
        let player = makePlayer()
        XCTAssertEqual(player.externalStopCount, 0)

        // 鳴っていないとき
        postInterruption(.began)
        XCTAssertEqual(player.externalStopCount, 1)
        notificationCenter.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        XCTAssertEqual(player.externalStopCount, 2)

        // 鳴っているとき
        try await startPlaying(track("sora-001"), on: player)
        postInterruption(.began)
        XCTAssertEqual(player.externalStopCount, 3)
        XCTAssertEqual(player.state, .idle, "数えるだけで、止めていない")
    }

    /// 割り込みの終わり・自分で止めた・別の曲に替えた、では「外から止められた回数」が増えないこと
    func testExternalStopCountIgnoresOtherStops() async throws {
        let player = makePlayer()
        let first = try track("sora-001")
        let second = try track("sora-002")

        await startPlaying(first, on: player)
        postInterruption(.ended)
        XCTAssertEqual(player.externalStopCount, 0, "割り込みの終わりで増えた")

        player.stop()
        XCTAssertEqual(player.state, .idle, "前提: 止まっている")
        XCTAssertEqual(player.externalStopCount, 0, "stop() で増えた")

        await startPlaying(first, on: player)
        await player.toggle(first, catalog: catalog)
        XCTAssertEqual(player.state, .idle, "前提: 止まっている")
        XCTAssertEqual(player.externalStopCount, 0, "toggle で止めて増えた")

        await startPlaying(first, on: player)
        let task = await requestPlay(second, on: player)
        catalog.finish(.success(Self.url(of: second)))
        await task.value
        XCTAssertEqual(player.state, .playing(trackId: "sora-002"), "前提: 別の曲に替わっている")
        XCTAssertEqual(player.externalStopCount, 0, "play で別の曲に替えて増えた")

        // 陽性対照: 同じ組み立てで、割り込みが始まれば増える
        postInterruption(.began)
        XCTAssertEqual(player.externalStopCount, 1)
    }

    private func postInterruption(_ type: AVAudioSession.InterruptionType) {
        // OS が入れるのと同じく、数（NSNumber）で渡す
        notificationCenter.post(
            name: AVAudioSession.interruptionNotification,
            object: nil,
            userInfo: [AVAudioSessionInterruptionTypeKey: NSNumber(value: type.rawValue)]
        )
    }

    /// 何も鳴らしていないときに止めても、音声セッションに触らないこと（試聴せずにシートを閉じたとき）
    func testStopWhenIdleDoesNotTouchSession() {
        let player = makePlayer()

        player.stop()

        XCTAssertEqual(player.state, .idle)
        XCTAssertEqual(session.calls, [])
    }

    // MARK: - 失敗

    /// 音声を取ってこられなければ failed になり、理由を送ること。音声セッションは取らない
    func testDownloadFailure() async throws {
        let player = makePlayer()
        let task = try await press(track("sora-001"), on: player)

        catalog.finish(.failure(URLError(.notConnectedToInternet)))
        await task.value

        XCTAssertEqual(player.state, .failed(trackId: "sora-001"))
        XCTAssertEqual(session.calls, [])
        assertFailureEvent(reason: "network")
    }

    /// 音声の大きさが違うときは、理由が size_mismatch になること
    func testSizeMismatchFailure() async throws {
        let player = makePlayer()
        let task = try await press(track("sora-001"), on: player)

        catalog.finish(.failure(MusicCatalogError.sizeMismatch))
        await task.value

        XCTAssertEqual(player.state, .failed(trackId: "sora-001"))
        assertFailureEvent(reason: "size_mismatch")
    }

    /// 音声の用意が決めた長さを過ぎても終わらなければ failed になること（圏外で ▶ を押したとき）。
    /// 遅れて音声が届いても鳴らさないこと
    func testLoadTimeoutFails() async throws {
        let player = makePlayer(loadTimeout: .milliseconds(50))
        let track = try track("sora-001")
        let task = await press(track, on: player)

        // 時間切れを待つ（時間切れが起きないときに試験ごと止まらないよう、5 秒で見切る）
        let deadline = ContinuousClock.now + .seconds(5)
        while player.state == .loading(trackId: "sora-001"), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(player.state, .failed(trackId: "sora-001"))
        XCTAssertEqual(session.calls, [], "失敗しても音声セッションは取らない")
        assertFailureEvent(reason: "network")

        catalog.finish(.success(Self.url(of: track)))
        await task.value
        XCTAssertEqual(player.state, .failed(trackId: "sora-001"), "遅れて届いた音声で鳴り出した")
        XCTAssertTrue(players.isEmpty)
    }

    /// 時間内に用意できて鳴り始めたら、決めた長さが過ぎても失敗にしないこと（見張りを取り消している）
    func testPlayingIsNotFailedByLoadTimeout() async throws {
        // 用意を返すまでに時間切れが来ないよう、上の試験より長めにする
        let player = makePlayer(loadTimeout: .milliseconds(200))
        let track = try track("sora-001")
        await startPlaying(track, on: player)

        try await Task.sleep(for: .milliseconds(600))

        XCTAssertEqual(player.state, .playing(trackId: "sora-001"))
        XCTAssertTrue(events.isEmpty, "鳴っているのに失敗を送った")
    }

    /// 読み込み中に止めたら（別の曲を押した・シートを閉じた）、決めた長さが過ぎても失敗にしないこと
    func testStopWhileLoadingIsNotFailedByLoadTimeout() async throws {
        let player = makePlayer(loadTimeout: .milliseconds(50))
        let track = try track("sora-001")
        let task = await press(track, on: player)

        player.stop()
        try await Task.sleep(for: .milliseconds(500))

        XCTAssertEqual(player.state, .idle)
        XCTAssertTrue(events.isEmpty, "止めた曲の失敗を送った")

        // 待たせたままの用意を終わらせておく
        catalog.finish(.success(Self.url(of: track)))
        await task.value
        XCTAssertEqual(player.state, .idle)
    }

    /// 鳴らし始められなければ failed になり、取った音声セッションを手放すこと
    func testPlaybackFailureReleasesSession() async throws {
        playSucceeds = false
        let player = makePlayer()
        let track = try track("sora-001")
        let task = await press(track, on: player)

        catalog.finish(.success(Self.url(of: track)))
        await task.value

        XCTAssertEqual(player.state, .failed(trackId: "sora-001"))
        XCTAssertEqual(session.calls, [.activate, .deactivate])
        assertFailureEvent(reason: "playback")
    }

    private func assertFailureEvent(reason: String, line: UInt = #line) {
        XCTAssertEqual(events.map(\.name), ["music_play_failed"], line: line)
        XCTAssertEqual(events.first?.parameters as? [String: String], ["track_id": "sora-001", "reason": reason], line: line)
    }

    /// 失敗の表示は、決めた長さが過ぎると消えること
    func testFailureDisappearsAfterDuration() async throws {
        let player = makePlayer(failureDuration: .milliseconds(50))
        let task = try await press(track("sora-001"), on: player)
        catalog.finish(.failure(URLError(.notConnectedToInternet)))
        await task.value
        XCTAssertEqual(player.state, .failed(trackId: "sora-001"))

        try await Task.sleep(for: .milliseconds(500))

        XCTAssertEqual(player.state, .idle)
    }

    /// 失敗の表示中に押し直して鳴り始めたら、前の失敗の後始末で止まらないこと
    func testRetryIsNotClearedByPreviousFailure() async throws {
        let player = makePlayer(failureDuration: .milliseconds(50))
        let track = try track("sora-001")
        let task = await press(track, on: player)
        catalog.finish(.failure(URLError(.notConnectedToInternet)))
        await task.value
        await startPlaying(track, on: player)

        try await Task.sleep(for: .milliseconds(500))

        XCTAssertEqual(player.state, .playing(trackId: "sora-001"))
    }

    // MARK: - 頭から鳴らす（「空を仰ぐ」の play。sky-gaze 7.1）

    /// `play` を呼んで、音声の用意を頼むところまで進める（`press` の `play` 版）
    private func requestPlay(_ track: MusicTrack, on player: MusicPlayer, loops: Bool = true) async -> Task<Void, Never> {
        let requestCount = catalog.requestCount
        let task = Task { await player.play(track, catalog: catalog, loops: loops) }
        while catalog.requestCount == requestCount {
            await Task.yield()
        }
        return task
    }

    /// `play(loops: true)` で鳴らすと、繰り返しの指定が再生の部品まで届くこと
    func testPlayWithLoopsPassesLoopsToPlayer() async throws {
        let player = makePlayer()
        let track = try track("sora-001")

        let task = await requestPlay(track, on: player, loops: true)
        XCTAssertEqual(player.state, .loading(trackId: "sora-001"))
        catalog.finish(.success(Self.url(of: track)))
        await task.value

        XCTAssertEqual(player.state, .playing(trackId: "sora-001"))
        XCTAssertEqual(players.map(\.loops), [true])
        XCTAssertEqual(players.map(\.isPlaying), [true])
        XCTAssertEqual(session.calls, [.activate])
    }

    /// `play(loops: false)` なら繰り返さないこと（渡した値がそのまま届く。いつも繰り返すのではない）
    func testPlayWithoutLoopsDoesNotLoop() async throws {
        let player = makePlayer()
        let track = try track("sora-001")

        let task = await requestPlay(track, on: player, loops: false)
        catalog.finish(.success(Self.url(of: track)))
        await task.value

        XCTAssertEqual(player.state, .playing(trackId: "sora-001"))
        XCTAssertEqual(players.map(\.loops), [false])
    }

    /// `toggle` は今までどおり繰り返さないこと（投稿の詳細と、曲を選ぶシート。要件 9 の 11）
    func testToggleDoesNotLoop() async throws {
        let player = makePlayer()

        try await startPlaying(track("sora-001"), on: player)

        XCTAssertEqual(players.map(\.loops), [false])
    }

    /// 同じ曲が鳴っていても、`play` は止めたままにせず、頭から鳴らし直すこと
    func testPlaySameTrackRestartsFromBeginning() async throws {
        let player = makePlayer()
        let track = try track("sora-001")
        let firstTask = await requestPlay(track, on: player)
        catalog.finish(.success(Self.url(of: track)))
        await firstTask.value
        XCTAssertEqual(player.state, .playing(trackId: "sora-001"), "前提: 鳴っている")

        let secondTask = await requestPlay(track, on: player)
        XCTAssertEqual(players.map(\.isPlaying), [false], "用意を待つ間に、前の再生が鳴り続けている")
        catalog.finish(.success(Self.url(of: track)))
        await secondTask.value

        XCTAssertEqual(player.state, .playing(trackId: "sora-001"))
        // 新しい再生の部品で鳴らす＝途中からの続きではなく、頭から鳴る
        XCTAssertEqual(players.map(\.isPlaying), [false, true])
        XCTAssertEqual(session.calls, [.activate, .deactivate, .activate])
    }

    /// `play` の読み込み中に止めたら（次の空へ払ったなど）、用意ができても鳴らないこと（要件 9 の 12）
    func testStopWhilePlayIsLoadingNeverPlays() async throws {
        let player = makePlayer()
        let track = try track("sora-001")
        let task = await requestPlay(track, on: player)
        XCTAssertEqual(player.state, .loading(trackId: "sora-001"), "前提: 読み込み中")

        player.stop()
        catalog.finish(.success(Self.url(of: track)))
        await task.value

        XCTAssertEqual(player.state, .idle)
        XCTAssertTrue(players.isEmpty)
        XCTAssertEqual(session.calls, [])
    }

    /// `play` の読み込み中に別の曲を `play` したら、後の曲だけが鳴ること（要件 9 の 5・12）
    func testPlayAnotherTrackWhileLoadingPlaysOnlyLastTrack() async throws {
        let player = makePlayer()
        let first = try track("sora-001")
        let second = try track("sora-002")
        let firstTask = await requestPlay(first, on: player)
        let secondTask = await requestPlay(second, on: player)

        catalog.finish(.success(Self.url(of: first)))
        await firstTask.value
        XCTAssertEqual(player.state, .loading(trackId: "sora-002"))
        XCTAssertTrue(players.isEmpty, "先に頼んだ曲が鳴り出した")

        catalog.finish(.success(Self.url(of: second)))
        await secondTask.value
        XCTAssertEqual(player.state, .playing(trackId: "sora-002"))
        XCTAssertEqual(players.map(\.url), [Self.url(of: second)])
    }

    /// 繰り返しで鳴らした曲も、電話などの割り込みが始まったら止まること（要件 9 の 8）
    func testInterruptionStopsLoopingTrack() async throws {
        let player = makePlayer()
        let track = try track("sora-001")
        let task = await requestPlay(track, on: player, loops: true)
        catalog.finish(.success(Self.url(of: track)))
        await task.value
        XCTAssertEqual(player.state, .playing(trackId: "sora-001"), "前提: 鳴っている")
        XCTAssertEqual(players.map(\.loops), [true], "前提: 繰り返しで鳴らしている")

        postInterruption(.began)

        XCTAssertEqual(player.state, .idle)
        XCTAssertEqual(players.map(\.isPlaying), [false])
        XCTAssertEqual(session.calls, [.activate, .deactivate])
    }

    // MARK: - 曲の合間に音声セッションを持ったままにする（要件 9 の 15）

    /// `play` で鳴らしてから、音だけ止めて、音声セッションを持ったままにする
    private func playAndKeepSession(_ track: MusicTrack, on player: MusicPlayer, line: UInt = #line) async {
        let task = await requestPlay(track, on: player)
        catalog.finish(.success(Self.url(of: track)))
        await task.value
        XCTAssertEqual(player.state, .playing(trackId: track.id), "前提: 鳴っている", line: line)

        player.stopKeepingSession()
        XCTAssertEqual(player.state, .idle, "前提: 止まっている", line: line)
        XCTAssertEqual(players.last?.isPlaying, false, "前提: 音が止まっている", line: line)
        XCTAssertEqual(session.calls, [.activate], "前提: 音声セッションは持ったまま", line: line)
    }

    /// 音だけ止めた後に `play` で次の曲を鳴らすまで、音声セッションを 1 回も手放さないこと
    func testKeptSessionIsNotReleasedBeforeNextPlay() async throws {
        let player = makePlayer()
        let second = try track("sora-002")
        try await playAndKeepSession(track("sora-001"), on: player)

        let task = await requestPlay(second, on: player)
        XCTAssertEqual(session.calls, [.activate], "読み込みの間に手放した")
        catalog.finish(.success(Self.url(of: second)))
        await task.value

        XCTAssertEqual(player.state, .playing(trackId: "sora-002"))
        XCTAssertEqual(players.map(\.isPlaying), [false, true])
        // 2 回目の activate は、OS の側で外されていた場合に備えて呼ぶ分
        XCTAssertEqual(session.calls, [.activate, .activate])

        player.stop()
        XCTAssertEqual(session.calls, [.activate, .activate, .deactivate], "stop() は今までどおり手放す")
    }

    /// 読み込み中に音だけ止めたら、用意ができても鳴らず、音声セッションも取らないこと
    func testStopKeepingSessionWhileLoadingNeverPlays() async throws {
        let player = makePlayer()
        let track = try track("sora-001")
        let task = await requestPlay(track, on: player)

        player.stopKeepingSession()
        catalog.finish(.success(Self.url(of: track)))
        await task.value

        XCTAssertEqual(player.state, .idle)
        XCTAssertTrue(players.isEmpty)
        XCTAssertEqual(session.calls, [])
    }

    /// 持ったままの音声セッションを 1 回だけ手放すこと。持っていなければ何も呼ばないこと
    func testReleaseKeptSessionReleasesOnce() async throws {
        let player = makePlayer()
        player.releaseKeptSession()
        XCTAssertEqual(session.calls, [], "持っていないのに手放した")

        try await playAndKeepSession(track("sora-001"), on: player)
        player.releaseKeptSession()
        XCTAssertEqual(session.calls, [.activate, .deactivate])

        player.releaseKeptSession()
        XCTAssertEqual(session.calls, [.activate, .deactivate], "二重に手放した")
    }

    /// 用意している間と鳴っている間は、`releaseKeptSession` で手放さないこと（ほかの画面の曲を邪魔しない）
    func testReleaseKeptSessionDoesNothingWhileActive() async throws {
        let player = makePlayer()
        let second = try track("sora-002")
        try await playAndKeepSession(track("sora-001"), on: player)

        let task = await requestPlay(second, on: player)
        player.releaseKeptSession()
        XCTAssertEqual(player.state, .loading(trackId: "sora-002"))
        XCTAssertEqual(session.calls, [.activate], "用意している間に手放した")

        catalog.finish(.success(Self.url(of: second)))
        await task.value
        player.releaseKeptSession()
        XCTAssertEqual(player.state, .playing(trackId: "sora-002"))
        XCTAssertEqual(session.calls, [.activate, .activate], "鳴っている間に手放した")
    }

    /// 持ったまま次の曲の読み込みに失敗したら、手放すこと
    func testDownloadFailureReleasesKeptSession() async throws {
        let player = makePlayer()
        let track = try track("sora-001")
        await playAndKeepSession(track, on: player)

        let task = await requestPlay(track, on: player)
        catalog.finish(.failure(URLError(.notConnectedToInternet)))
        await task.value

        XCTAssertEqual(player.state, .failed(trackId: "sora-001"))
        XCTAssertEqual(session.calls, [.activate, .deactivate])
        assertFailureEvent(reason: "network")
    }

    /// 持ったまま次の曲の用意が時間切れになったら、手放すこと
    func testLoadTimeoutReleasesKeptSession() async throws {
        // 1 曲目が鳴るまでに時間切れが来ないよう、長めにする
        let player = makePlayer(loadTimeout: .milliseconds(500))
        let track = try track("sora-001")
        await playAndKeepSession(track, on: player)

        let task = await requestPlay(track, on: player)
        // 時間切れが起きないときに試験ごと止まらないよう、5 秒で見切る
        let deadline = ContinuousClock.now + .seconds(5)
        while player.state == .loading(trackId: "sora-001"), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(player.state, .failed(trackId: "sora-001"))
        XCTAssertEqual(session.calls, [.activate, .deactivate])

        // 待たせたままの用意を終わらせておく
        catalog.finish(.success(Self.url(of: track)))
        await task.value
        XCTAssertEqual(session.calls, [.activate, .deactivate])
    }

    /// 持ったまま次の曲を鳴らし始められなかったら、手放すこと
    func testPlaybackFailureReleasesKeptSession() async throws {
        let player = makePlayer()
        let track = try track("sora-001")
        await playAndKeepSession(track, on: player)

        playSucceeds = false
        let task = await requestPlay(track, on: player)
        catalog.finish(.success(Self.url(of: track)))
        await task.value

        XCTAssertEqual(player.state, .failed(trackId: "sora-001"))
        XCTAssertEqual(session.calls, [.activate, .activate, .deactivate])
        assertFailureEvent(reason: "playback")
    }

    /// 持ったままで鳴っていないときも、割り込みが始まったら手放すこと
    func testInterruptionReleasesKeptSession() async throws {
        let player = makePlayer()
        try await playAndKeepSession(track("sora-001"), on: player)

        postInterruption(.began)

        XCTAssertEqual(session.calls, [.activate, .deactivate])
    }

    /// 持ったままで鳴っていないときも、アプリを閉じたら手放すこと
    func testEnteringBackgroundReleasesKeptSession() async throws {
        let player = makePlayer()
        try await playAndKeepSession(track("sora-001"), on: player)

        notificationCenter.post(name: UIApplication.didEnterBackgroundNotification, object: nil)

        XCTAssertEqual(session.calls, [.activate, .deactivate])
    }

    // MARK: - 割り込みの間（要件 9 の 14）

    /// 割り込みの間は、利用者が押したのでない `play` が、音声を読まず、鳴らさず、失敗も知らせないこと。
    /// 割り込みが終わった後の `play` は鳴ること
    func testAutomaticPlayDuringInterruptionNeverStarts() async throws {
        let player = makePlayer()
        let track = try track("sora-001")
        // 印の確かめが無くなったときに、試験が待ち続けず赤になるよう、頼まれたらすぐ返す
        catalog.immediateResult = .success(Self.url(of: track))
        postInterruption(.began)

        await player.play(track, catalog: catalog, loops: true)

        XCTAssertEqual(player.state, .idle)
        XCTAssertEqual(catalog.requestCount, 0, "割り込みの間に音声を読んだ")
        XCTAssertTrue(players.isEmpty)
        XCTAssertEqual(session.calls, [])
        XCTAssertTrue(events.isEmpty, "割り込みの間に鳴らさないのは失敗ではない")

        postInterruption(.ended)
        XCTAssertEqual(player.state, .idle, "割り込みが終わっただけで鳴った")
        await player.play(track, catalog: catalog, loops: true)
        XCTAssertEqual(player.state, .playing(trackId: "sora-001"))
    }

    /// 割り込みの終わりが来なくても、利用者が押した `play` は鳴り、その後は押したのでない `play` も鳴ること
    func testUserInitiatedPlayClearsInterruption() async throws {
        let player = makePlayer()
        let track = try track("sora-001")
        catalog.immediateResult = .success(Self.url(of: track))
        postInterruption(.began)
        XCTAssertTrue(player.isInterrupted, "前提: 割り込みの間")

        await player.play(track, catalog: catalog, loops: true, userInitiated: true)
        XCTAssertEqual(player.state, .playing(trackId: "sora-001"))

        await player.play(track, catalog: catalog, loops: true)
        XCTAssertEqual(player.state, .playing(trackId: "sora-001"))
        XCTAssertEqual(players.map(\.isPlaying), [false, true])
    }

    /// 割り込みの終わりが来なくても、`toggle` は今までどおり鳴り、その後は押したのでない `play` も鳴ること
    func testToggleClearsInterruption() async throws {
        let player = makePlayer()
        let track = try track("sora-001")
        catalog.immediateResult = .success(Self.url(of: track))
        postInterruption(.began)
        XCTAssertTrue(player.isInterrupted, "前提: 割り込みの間")

        await player.toggle(track, catalog: catalog)
        XCTAssertEqual(player.state, .playing(trackId: "sora-001"))

        await player.play(track, catalog: catalog, loops: true)
        XCTAssertEqual(player.state, .playing(trackId: "sora-001"))
        XCTAssertEqual(players.map(\.isPlaying), [false, true])
    }

    /// アプリが止められていたことを後から知らせる割り込みでは、今までどおり止めて数えるが、印は立てないこと
    func testAppSuspensionInterruptionDoesNotBlockPlay() async throws {
        let player = makePlayer()
        let track = try track("sora-001")
        await startPlaying(track, on: player)

        notificationCenter.post(
            name: AVAudioSession.interruptionNotification,
            object: nil,
            userInfo: [
                AVAudioSessionInterruptionTypeKey: NSNumber(value: AVAudioSession.InterruptionType.began.rawValue),
                // `appWasSuspended` の値。名前で書くと非推奨の警告が出る
                AVAudioSessionInterruptionReasonKey: NSNumber(value: 1),
            ]
        )
        XCTAssertEqual(player.state, .idle)
        XCTAssertEqual(player.externalStopCount, 1)

        catalog.immediateResult = .success(Self.url(of: track))
        await player.play(track, catalog: catalog, loops: true)
        XCTAssertEqual(player.state, .playing(trackId: "sora-001"), "印が立って鳴らない")
    }

    /// 音声セッションを持ったまま割り込みが始まったら手放し、その後の押したのでない `play` では取り直さないこと
    func testAutomaticPlayAfterKeptSessionWasInterruptedDoesNotActivate() async throws {
        let player = makePlayer()
        let track = try track("sora-001")
        await playAndKeepSession(track, on: player)

        postInterruption(.began)
        XCTAssertEqual(session.calls, [.activate, .deactivate])

        catalog.immediateResult = .success(Self.url(of: track))
        await player.play(track, catalog: catalog, loops: true)
        XCTAssertEqual(player.state, .idle)
        XCTAssertEqual(session.calls, [.activate, .deactivate], "割り込みの間に取り直した")
    }

    /// 割り込みの通知が来ていなくても、通話中に見える間は、利用者が押したのでない `play` が、音声を読まず、鳴らさず、
    /// 失敗も知らせないこと（要件 9 の 14）。持ったままの音声セッションは手放すこと（要件 9 の 15）
    func testAutomaticPlayDuringVisibleCallNeverStartsAndReleasesKeptSession() async throws {
        let player = makePlayer()
        let track = try track("sora-001")
        await playAndKeepSession(track, on: player)
        // 通話の確かめが無くなったときに、試験が待ち続けず赤になるよう、頼まれたらすぐ返す
        catalog.immediateResult = .success(Self.url(of: track))
        isCallVisible = true
        XCTAssertFalse(player.isInterrupted, "前提: 割り込みの印は立っていない（通話中に見えることだけで控える）")

        await player.play(track, catalog: catalog, loops: true, userInitiated: false)

        XCTAssertEqual(player.state, .idle, "通話中に自動で鳴った、または失敗の表示を出した")
        XCTAssertEqual(catalog.requestCount, 1, "通話中に音声を読んだ（1 回は、前提で鳴らした分）")
        XCTAssertEqual(players.count, 1, "通話中に再生の部品を作った（1 つは、前提で鳴らした分）")
        XCTAssertEqual(session.calls, [.activate, .deactivate], "持ったままの音声セッションを手放していない、または取り直した")
        XCTAssertTrue(events.isEmpty, "通話中に鳴らさないのは失敗ではない")
    }

    /// 通話中に見えていても、利用者が押した `play` は鳴ること（要件 9 の 14）
    func testUserInitiatedPlayDuringVisibleCallPlays() async throws {
        let player = makePlayer()
        let track = try track("sora-001")
        catalog.immediateResult = .success(Self.url(of: track))
        isCallVisible = true
        XCTAssertTrue(player.holdsAutomaticPlay, "前提: 自動で鳴らす分は控える様子になっている")

        await player.play(track, catalog: catalog, loops: true, userInitiated: true)

        XCTAssertEqual(player.state, .playing(trackId: "sora-001"), "利用者が押した分まで控えた")
        XCTAssertEqual(players.map(\.isPlaying), [true])
        XCTAssertEqual(session.calls, [.activate])
    }

    /// 通話中に見えなくなれば、利用者が押したのでない `play` もまた鳴ること（要件 9 の 14。控えたままにならない）
    func testAutomaticPlayWorksAgainAfterVisibleCallEnds() async throws {
        let player = makePlayer()
        let track = try track("sora-001")
        catalog.immediateResult = .success(Self.url(of: track))
        isCallVisible = true

        await player.play(track, catalog: catalog, loops: true, userInitiated: false)
        XCTAssertEqual(player.state, .idle, "通話中に自動で鳴った")
        XCTAssertTrue(players.isEmpty, "通話中に再生の部品を作った")

        isCallVisible = false
        await player.play(track, catalog: catalog, loops: true, userInitiated: false)
        XCTAssertEqual(player.state, .playing(trackId: "sora-001"), "通話が終わっても控えたまま")
        XCTAssertEqual(players.map(\.isPlaying), [true])
    }

    /// 利用者が押したのでない `play` が音声の用意を待っている間に、通話中に見えるようになったら、
    /// 用意ができても鳴らさず、失敗も知らせないこと（要件 9 の 14。端末に無い曲は通信で取るので、待つ間に着信が始まることがある）
    func testAutomaticPlayNeverStartsWhenCallBecomesVisibleWhileLoading() async throws {
        let player = makePlayer()
        let track = try track("sora-001")

        let task = await requestPlay(track, on: player)
        XCTAssertEqual(player.state, .loading(trackId: "sora-001"), "前提: 音声の用意を待っている")
        isCallVisible = true
        catalog.finish(.success(Self.url(of: track)))
        await task.value

        XCTAssertEqual(player.state, .idle, "用意を待つ間に通話中に見えるようになったのに鳴った、または失敗の表示を出した")
        XCTAssertTrue(players.isEmpty, "通話中に再生の部品を作った")
        XCTAssertEqual(session.calls, [], "通話中に音声セッションを取った")
        XCTAssertTrue(events.isEmpty, "通話中に鳴らさないのは失敗ではない")
    }

    /// 音声セッションを持ったまま次の曲の用意を待っている間に、通話中に見えるようになったら、
    /// 鳴らさずに、持ったままの音声セッションを手放すこと（要件 9 の 14・9 の 15）
    func testAutomaticPlayReleasesKeptSessionWhenCallBecomesVisibleWhileLoading() async throws {
        let player = makePlayer()
        let second = try track("sora-002")
        try await playAndKeepSession(track("sora-001"), on: player)

        let task = await requestPlay(second, on: player)
        XCTAssertEqual(player.state, .loading(trackId: "sora-002"), "前提: 次の曲の用意を待っている")
        isCallVisible = true
        catalog.finish(.success(Self.url(of: second)))
        await task.value

        XCTAssertEqual(player.state, .idle, "用意を待つ間に通話中に見えるようになったのに鳴った、または失敗の表示を出した")
        XCTAssertEqual(players.count, 1, "通話中に再生の部品を作った（1 つは、前提で鳴らした分）")
        XCTAssertEqual(session.calls, [.activate, .deactivate], "持ったままの音声セッションを手放していない、または取り直した")
        XCTAssertTrue(events.isEmpty, "通話中に鳴らさないのは失敗ではない")
    }

    /// `toggle`（詳細画面や曲を選ぶシートで押した分）は、音声の用意を待つ間に通話中に見えるようになっても鳴ること（要件 9 の 14）
    func testToggleStartsEvenWhenCallBecomesVisibleWhileLoading() async throws {
        let player = makePlayer()
        let track = try track("sora-001")

        let task = await press(track, on: player)
        XCTAssertEqual(player.state, .loading(trackId: "sora-001"), "前提: 音声の用意を待っている")
        isCallVisible = true
        catalog.finish(.success(Self.url(of: track)))
        await task.value

        XCTAssertEqual(player.state, .playing(trackId: "sora-001"), "押した分まで控えた")
        XCTAssertEqual(players.map(\.isPlaying), [true])
        XCTAssertEqual(session.calls, [.activate])
    }

    /// 利用者が押した `play` は、音声の用意を待つ間に通話中に見えるようになっても鳴ること（要件 9 の 14）
    func testUserInitiatedPlayStartsEvenWhenCallBecomesVisibleWhileLoading() async throws {
        let player = makePlayer()
        let track = try track("sora-001")

        let requestCount = catalog.requestCount
        let task = Task { await player.play(track, catalog: catalog, loops: true, userInitiated: true) }
        while catalog.requestCount == requestCount {
            await Task.yield()
        }
        XCTAssertEqual(player.state, .loading(trackId: "sora-001"), "前提: 音声の用意を待っている")
        isCallVisible = true
        catalog.finish(.success(Self.url(of: track)))
        await task.value

        XCTAssertEqual(player.state, .playing(trackId: "sora-001"), "利用者が押した分まで控えた")
        XCTAssertEqual(players.map(\.isPlaying), [true])
        XCTAssertEqual(session.calls, [.activate])
    }

    /// アプリを閉じただけでは、割り込みの間の印を立てもせず、下ろしもしないこと
    func testEnteringBackgroundDoesNotChangeInterruption() {
        let player = makePlayer()
        notificationCenter.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        XCTAssertFalse(player.isInterrupted, "閉じただけで立った")

        postInterruption(.began)
        notificationCenter.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        XCTAssertTrue(player.isInterrupted, "閉じただけで下りた")
    }

    // MARK: - 出力先が無くなった（要件 9 の 16）

    private func postRouteChange(_ reason: AVAudioSession.RouteChangeReason) {
        // OS が入れるのと同じく、数（NSNumber）で渡す
        notificationCenter.post(
            name: AVAudioSession.routeChangeNotification,
            object: nil,
            userInfo: [AVAudioSessionRouteChangeReasonKey: NSNumber(value: reason.rawValue)]
        )
    }

    /// イヤホンなどが無くなって本体から鳴る状態になったら、止まって回数が増えること。
    /// 鳴っていなくても増えること。「外から止められた回数」は増えないこと
    func testOutputDeviceLostStops() async throws {
        let player = makePlayer()
        try await startPlaying(track("sora-001"), on: player)

        outputPorts = [.builtInSpeaker]
        postRouteChange(.oldDeviceUnavailable)
        XCTAssertEqual(player.state, .idle)
        XCTAssertEqual(players.map(\.isPlaying), [false])
        XCTAssertEqual(session.calls, [.activate, .deactivate])
        XCTAssertEqual(player.outputDeviceLostCount, 1)

        // 鳴っていないとき（受話口でも同じ）
        outputPorts = [.builtInReceiver]
        postRouteChange(.oldDeviceUnavailable)
        XCTAssertEqual(player.outputDeviceLostCount, 2)

        XCTAssertEqual(player.externalStopCount, 0, "割り込みとして数えた")
    }

    /// 前の出力先が無くなり、今の出力先が 1 つも読めないときも、止まって回数が増えること（黙る側に倒す）
    func testOutputDeviceLostWithNoReadableOutputStops() async throws {
        let player = makePlayer()
        try await startPlaying(track("sora-001"), on: player)

        outputPorts = []
        postRouteChange(.oldDeviceUnavailable)

        XCTAssertEqual(player.state, .idle)
        XCTAssertEqual(players.map(\.isPlaying), [false])
        XCTAssertEqual(session.calls, [.activate, .deactivate])
        XCTAssertEqual(player.outputDeviceLostCount, 1)
    }

    /// 別の理由の通知では、本体から鳴っていても止まらないこと
    func testOtherRouteChangesDoNotStop() async throws {
        let player = makePlayer()
        try await startPlaying(track("sora-001"), on: player)

        for reason in [AVAudioSession.RouteChangeReason.newDeviceAvailable, .categoryChange, .override, .unknown] {
            postRouteChange(reason)
            XCTAssertEqual(player.state, .playing(trackId: "sora-001"), "理由 \(reason.rawValue) で止まった")
        }
        XCTAssertEqual(player.outputDeviceLostCount, 0)

        // 陽性対照: 同じ組み立てで、理由だけを変えれば止まる
        postRouteChange(.oldDeviceUnavailable)
        XCTAssertEqual(player.state, .idle)
    }

    /// 前の出力先が無くなっても、外の出力先が残っていれば止まらないこと
    func testOutputDeviceLostWithAnotherDeviceDoesNotStop() async throws {
        let player = makePlayer()
        try await startPlaying(track("sora-001"), on: player)

        outputPorts = [.headphones]
        postRouteChange(.oldDeviceUnavailable)

        XCTAssertEqual(player.state, .playing(trackId: "sora-001"))
        XCTAssertEqual(player.outputDeviceLostCount, 0)
    }

    /// 出力先の通知がメイン以外のスレッドで届いても、落ちずに止まること
    func testOutputDeviceLostFromBackgroundThreadStops() async throws {
        let player = makePlayer()
        try await startPlaying(track("sora-001"), on: player)

        let center = notificationCenter!
        let reasonValue = AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
        await Task.detached {
            XCTAssertFalse(Thread.isMainThread, "前提: メイン以外から送る")
            center.post(
                name: AVAudioSession.routeChangeNotification,
                object: nil,
                userInfo: [AVAudioSessionRouteChangeReasonKey: NSNumber(value: reasonValue)]
            )
        }.value

        // メインへ送り直した分を待つ（止まらないときに試験ごと止まらないよう、5 秒で見切る）
        let deadline = ContinuousClock.now + .seconds(5)
        while player.state != .idle, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(player.state, .idle)
        XCTAssertEqual(player.outputDeviceLostCount, 1)
        XCTAssertEqual(session.calls, [.activate, .deactivate])
    }
}

// MARK: - 偽物

/// 呼ばれた順番を覚えるだけの音声セッション
@MainActor
private final class FakeAudioSession: AudioSessionControlling {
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
private final class FakeAudioPlayer: AudioPlaying {
    let url: URL
    private let playSucceeds: Bool
    private(set) var isPlaying = false
    /// 鳴らすときに渡された、繰り返しの指定（まだ鳴らすように言われていなければ nil）
    private(set) var loops: Bool?
    var onFinish: (() -> Void)?

    init(url: URL, playSucceeds: Bool) {
        self.url = url
        self.playSucceeds = playSucceeds
    }

    func play(loops: Bool) -> Bool {
        self.loops = loops
        isPlaying = playSucceeds
        return playSucceeds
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

/// 音声の用意を、試験が合図するまで待たせる偽物。合図は、頼まれた順に返す
@MainActor
private final class ManualMusicCatalog: MusicCatalogServiceProtocol {
    private var waiting: [CheckedContinuation<URL, Error>] = []
    private(set) var requestCount = 0
    /// 入れておくと、合図を待たずにこの結果を返す（「頼まれないこと」を見る試験で、頼まれたときに待ち続けないため）
    var immediateResult: Result<URL, Error>?

    func localAudioURL(for _: MusicTrack) async throws -> URL {
        if let immediateResult {
            requestCount += 1
            return try immediateResult.get()
        }
        return try await withCheckedThrowingContinuation {
            waiting.append($0)
            requestCount += 1
        }
    }

    /// いちばん前に頼まれた分に結果を返す
    func finish(_ result: Result<URL, Error>) {
        waiting.removeFirst().resume(with: result)
    }

    func selectableTracks(matching _: Mood?) async throws -> [MusicTrack] {
        fatalError("この試験では使いません")
    }

    func track(id _: String) async throws -> MusicTrack? {
        fatalError("この試験では使いません")
    }
}
