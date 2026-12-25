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
    /// 送られた解析イベント
    private var events: [(name: String, parameters: [String: Any])] = []

    override func setUp() async throws {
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

    func localAudioURL(for _: MusicTrack) async throws -> URL {
        try await withCheckedThrowingContinuation {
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
