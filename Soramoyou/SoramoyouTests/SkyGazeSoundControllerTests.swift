//
//  SkyGazeSoundControllerTests.swift
//  SoramoyouTests
//
//  「空を仰ぐ」の音オン・オフと、いつ鳴らすか（SkyGazeSoundController）を確かめる ⭐️
//  （sky-gaze の requirements.md 要件 9・12.2、design.md「Testing Strategy」）
//
//  本物の MusicPlayer に、偽物の音声セッションと再生の部品を入れて使うので、音は出ず、通信もしない。
//  0.3 秒の待ち・曲を引く・音声の用意は、試験が合図するまで止められる偽物にする（実時間に頼らないため）。
//  「鳴らない」は、捨てられるはずの処理が終わるのを `playbackTask` で待ってから確かめる
//  （待たずに見ると、まだ動いていないだけでも緑になる）。
//

import AVFAudio
import Combine
import FirebaseFirestore
@testable import Soramoyou
import UIKit
import XCTest

// AVFAudio が連れてくる AudioToolbox にも同じ名前の型があり、そのままではどちらか決まらずビルドできない
private typealias MusicPlayer = Soramoyou.MusicPlayer
private typealias MusicTrack = Soramoyou.MusicTrack

@MainActor
final class SkyGazeSoundControllerTests: XCTestCase {
    // MARK: - Setup

    private var catalog: ManualSkyGazeCatalog!
    private var delay: ManualDelay!
    private var session: RecordingAudioSession!
    private var notificationCenter: NotificationCenter!
    private var player: MusicPlayer!
    /// 作られた再生の部品（作られた順）
    private var audioPlayers: [RecordingAudioPlayer] = []
    /// 今、通話中に見えるか。
    /// 省いたときの既定は本物の音声セッションを読み、試験を流す端末の様子で結果が変わりうるので、ここで固定する
    private var isCallVisible = false
    /// 音の部品が送った解析イベント（送られた順。sky-gaze 8.4）
    private var events: [(name: String, parameters: [String: Any])] = []

    override func setUp() async throws {
        isCallVisible = false
        events = []
        catalog = ManualSkyGazeCatalog()
        delay = ManualDelay()
        session = RecordingAudioSession()
        notificationCenter = NotificationCenter()
        audioPlayers = []
        player = MusicPlayer(
            session: session,
            makePlayer: { [unowned self] url in
                let audioPlayer = RecordingAudioPlayer(url: url)
                audioPlayers.append(audioPlayer)
                return audioPlayer
            },
            // イヤホンなどが無くなった後の、本体からしか鳴らない状態
            currentOutputPorts: { [.builtInSpeaker] },
            isVoiceCallActive: { [unowned self] in isCallVisible },
            notificationCenter: notificationCenter,
            // 試験の途中で失敗の表示が消えたり、時間切れが起きたりしないように長くする
            failureDuration: .seconds(60),
            loadTimeout: .seconds(60),
            logEvent: { _, _ in }
        )
        for id in ["sora-001", "sora-002", "sora-003", "sora-004"] {
            catalog.tracks[id] = try Self.makeTrack(id)
        }
    }

    private func makeController() -> SkyGazeSoundController {
        let delay = delay!
        return SkyGazeSoundController(
            catalog: catalog,
            player: player,
            waitForDelay: { try await delay.hold($0) },
            // 省くと本物の送り口になり、試験のたびに計測へ数が入ってしまう
            logEvent: { [unowned self] in events.append(($0, $1)) }
        )
    }

    private static func makeTrack(_ id: String) throws -> MusicTrack {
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

    // MARK: - Helpers

    private struct ConditionNotMet: Error {}

    /// 条件が成り立つまで進める。
    /// 30 秒は、壊れているときに試験ごと止まらないための見切りで、結果の判定には使わない
    private func waitUntil(_ message: String, line: UInt = #line, _ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(30)
        while !condition() {
            guard ContinuousClock.now < deadline else {
                XCTFail("待っても起きない: \(message)", line: line)
                throw ConditionNotMet()
            }
            await Task.yield()
        }
    }

    /// 曲名を引いて、届くまで進める
    private func lookUp(_ ids: [String], on controller: SkyGazeSoundController) async throws {
        controller.lookUpTitles(for: ids)
        try await waitUntil("曲名が届く") { ids.allSatisfy { controller.track(id: $0) != nil } }
    }

    /// 音のボタンを押して、その曲が鳴るところまで進める
    private func turnOn(_ id: String, on controller: SkyGazeSoundController, line: UInt = #line) async throws {
        controller.soundButtonTapped(trackId: id)
        let task = try XCTUnwrap(controller.playbackTask, line: line)
        await task.value
        XCTAssertEqual(player.state, .playing(trackId: id), "前提: 鳴っている", line: line)
        XCTAssertTrue(controller.isSoundOn, "前提: 音オン", line: line)
    }

    /// ページを止めて、待ちに入るところまで進める
    /// - Returns: 待っている再生の処理
    private func settle(
        _ id: String,
        on controller: SkyGazeSoundController,
        line: UInt = #line
    ) async throws -> Task<Void, Never> {
        let count = delay.requested.count
        controller.pageDidSettle(trackId: id)
        let task = try XCTUnwrap(controller.playbackTask, "待ちが始まらない", line: line)
        try await waitUntil("待ちに入る", line: line) { delay.requested.count == count + 1 }
        return task
    }

    /// ページを止めて、待ちが終わり、再生の処理が最後まで済むところまで進める
    private func settleAndFinish(
        _ id: String,
        on controller: SkyGazeSoundController,
        line: UInt = #line
    ) async throws {
        let task = try await settle(id, on: controller, line: line)
        delay.releaseNext(line: line)
        await task.value
    }

    private func postInterruptionBegan() {
        // OS が入れるのと同じく、数（NSNumber）で渡す
        notificationCenter.post(
            name: AVAudioSession.interruptionNotification,
            object: nil,
            userInfo: [
                AVAudioSessionInterruptionTypeKey: NSNumber(value: AVAudioSession.InterruptionType.began.rawValue),
            ]
        )
    }

    private func postInterruptionEnded() {
        notificationCenter.post(
            name: AVAudioSession.interruptionNotification,
            object: nil,
            userInfo: [
                AVAudioSessionInterruptionTypeKey: NSNumber(value: AVAudioSession.InterruptionType.ended.rawValue),
            ]
        )
    }

    /// イヤホンや Bluetooth が切れたことにする
    private func postOutputDeviceLost() {
        // OS が入れるのと同じく、数（NSNumber）で渡す
        notificationCenter.post(
            name: AVAudioSession.routeChangeNotification,
            object: nil,
            userInfo: [
                AVAudioSessionRouteChangeReasonKey: NSNumber(
                    value: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
                ),
            ]
        )
    }

    // MARK: - 音オフ

    /// 開いただけでは鳴らないこと（作る・曲名を引く・音オフでページが止まる）。要件 9.1
    func test開いただけでは鳴らない() async throws {
        let controller = makeController()
        XCTAssertFalse(controller.isSoundOn)

        try await lookUp(["sora-001"], on: controller)
        controller.pageDidSettle(trackId: "sora-001")

        XCTAssertNil(controller.playbackTask, "再生の処理を始めた")
        XCTAssertEqual(catalog.lookedUpIds, ["sora-001"], "曲名は音オフでも引く")
        XCTAssertEqual(catalog.audioRequestedIds, [])
        XCTAssertTrue(audioPlayers.isEmpty)
        XCTAssertEqual(session.calls, [], "他のアプリの音楽を止めない")
        XCTAssertFalse(controller.isSoundOn)

        // 陽性対照: 同じ組み立てで、ボタンを押せば鳴る
        try await turnOn("sora-001", on: controller)
        XCTAssertEqual(catalog.audioRequestedIds, ["sora-001"])
    }

    /// 音オフのまま何枚進んでも、音声を 1 回も読まないこと。要件 12.2
    func test音オフでは音声を読まない() async throws {
        let controller = makeController()
        try await lookUp(["sora-001", "sora-002", "sora-003"], on: controller)

        for id in ["sora-001", "sora-002", nil, "sora-003", "sora-004"] {
            controller.pageDidSettle(trackId: id)
            XCTAssertNil(controller.playbackTask, "音オフなのに再生の処理を始めた")
        }
        XCTAssertEqual(delay.requested, [], "音オフなのに待ちを始めた")
        XCTAssertEqual(catalog.audioRequestedIds, [])

        // 陽性対照: ボタンを押すと、押した曲だけを読む
        try await turnOn("sora-003", on: controller)
        XCTAssertEqual(catalog.audioRequestedIds, ["sora-003"])
    }

    // MARK: - 音オンで払う

    /// 音オンで払うと、前の曲がその場で止まり、待ちの後に次の曲が繰り返しで鳴ること。要件 9.3〜9.6
    func testオンで払うと次の曲が鳴る() async throws {
        let controller = makeController()
        try await lookUp(["sora-001", "sora-002"], on: controller)
        try await turnOn("sora-001", on: controller)
        XCTAssertEqual(delay.requested, [], "ボタンは待たずに鳴らす")

        controller.pageDidSettle(trackId: "sora-002")

        // ページが止まってからここまで一度も await していないので、「その場で」止まったことが分かる
        XCTAssertEqual(player.state, .idle)
        XCTAssertEqual(audioPlayers.map(\.isPlaying), [false])
        let task = try XCTUnwrap(controller.playbackTask)
        try await waitUntil("待ちに入る") { delay.requested.count == 1 }
        XCTAssertEqual(delay.requested, [.milliseconds(300)])
        XCTAssertEqual(catalog.audioRequestedIds, ["sora-001"], "待ちの間に次の音声を読んだ")

        delay.releaseNext()
        await task.value

        XCTAssertEqual(player.state, .playing(trackId: "sora-002"))
        XCTAssertEqual(audioPlayers.map(\.isPlaying), [false, true], "2 曲は重ならない")
        XCTAssertEqual(audioPlayers.map(\.loops), [true, true], "ボタンでも自動でも繰り返しで鳴らす")
        XCTAssertTrue(controller.isSoundOn)
    }

    /// 速く払うと、通り過ぎた曲の音声を読まないこと
    func test速く払うと通り過ぎた曲を読まない() async throws {
        let controller = makeController()
        try await lookUp(["sora-001", "sora-002", "sora-003", "sora-004"], on: controller)
        try await turnOn("sora-001", on: controller)

        let second = try await settle("sora-002", on: controller)
        let third = try await settle("sora-003", on: controller)
        let last = try await settle("sora-004", on: controller)
        // 通り過ぎた分の待ちも終わらせて、最後まで動かしてから見る
        delay.releaseNext()
        await second.value
        delay.releaseNext()
        await third.value
        XCTAssertEqual(catalog.audioRequestedIds, ["sora-001"], "通り過ぎた曲を読んだ")

        delay.releaseNext()
        await last.value

        XCTAssertEqual(catalog.audioRequestedIds, ["sora-001", "sora-004"])
        XCTAssertEqual(player.state, .playing(trackId: "sora-004"))
    }

    /// 隣どうしの投稿が同じ曲でも、止めてから待ちの後に頭から鳴らすこと
    func test同じ曲が続いても頭から鳴らす() async throws {
        let controller = makeController()
        try await lookUp(["sora-001"], on: controller)
        try await turnOn("sora-001", on: controller)

        let task = try await settle("sora-001", on: controller)
        XCTAssertEqual(player.state, .idle, "待ちの間は止まっている")
        delay.releaseNext()
        await task.value

        XCTAssertEqual(player.state, .playing(trackId: "sora-001"))
        XCTAssertEqual(audioPlayers.map(\.isPlaying), [false, true], "新しく頭から鳴らす")
    }

    /// 曲の無いページで止まると、前の曲が止まり、何も読まないこと。音オンは保つこと
    func test曲の無いページでは止まるだけ() async throws {
        let controller = makeController()
        try await lookUp(["sora-001", "sora-002"], on: controller)
        try await turnOn("sora-001", on: controller)

        controller.pageDidSettle(trackId: nil)

        XCTAssertEqual(player.state, .idle)
        XCTAssertEqual(audioPlayers.map(\.isPlaying), [false])
        XCTAssertNil(controller.playbackTask)
        XCTAssertEqual(delay.requested, [])
        XCTAssertEqual(catalog.audioRequestedIds, ["sora-001"])
        XCTAssertTrue(controller.isSoundOn)

        try await settleAndFinish("sora-002", on: controller)
        XCTAssertEqual(player.state, .playing(trackId: "sora-002"), "次の曲つきの空では鳴る")
    }

    /// 音声を用意している途中で次へ進んだら、前の曲を後から鳴らさないこと。要件 9.12
    func test用意の途中で進むと前の曲は鳴らない() async throws {
        let controller = makeController()
        try await lookUp(["sora-001", "sora-002"], on: controller)
        catalog.holdsAudio = true
        controller.soundButtonTapped(trackId: "sora-001")
        let first = try XCTUnwrap(controller.playbackTask)
        try await waitUntil("音声を頼む") { catalog.audioRequestedIds == ["sora-001"] }

        let second = try await settle("sora-002", on: controller)
        catalog.finishNextAudio()
        await first.value
        XCTAssertTrue(audioPlayers.isEmpty, "通り過ぎた曲が後から鳴った")
        XCTAssertEqual(player.state, .idle)

        catalog.holdsAudio = false
        delay.releaseNext()
        await second.value
        XCTAssertEqual(audioPlayers.map(\.url), [ManualSkyGazeCatalog.url(of: "sora-002")])
        XCTAssertEqual(player.state, .playing(trackId: "sora-002"))
    }

    // MARK: - 音のボタン

    /// 鳴っている曲のボタンを押すと、止まって音オフになり、次へ進んでも鳴らないこと。要件 9.7
    func testオフにすると次でも鳴らない() async throws {
        let controller = makeController()
        try await lookUp(["sora-001", "sora-002"], on: controller)
        try await turnOn("sora-001", on: controller)

        controller.soundButtonTapped(trackId: "sora-001")

        XCTAssertEqual(player.state, .idle)
        XCTAssertEqual(audioPlayers.map(\.isPlaying), [false])
        XCTAssertFalse(controller.isSoundOn)

        controller.pageDidSettle(trackId: "sora-002")
        XCTAssertNil(controller.playbackTask, "音オフなのに再生の処理を始めた")
        XCTAssertEqual(delay.requested, [])
        XCTAssertEqual(catalog.audioRequestedIds, ["sora-001"])

        // 陽性対照: もう一度オンにすれば鳴る
        try await turnOn("sora-002", on: controller)
    }

    /// 音声を用意している途中に押すと、音オフになり、用意ができても鳴らないこと
    func test用意中にボタンを押すと鳴らない() async throws {
        let controller = makeController()
        try await lookUp(["sora-001"], on: controller)
        catalog.holdsAudio = true
        controller.soundButtonTapped(trackId: "sora-001")
        let first = try XCTUnwrap(controller.playbackTask)
        try await waitUntil("音声を頼む") { catalog.audioRequestedIds == ["sora-001"] }
        XCTAssertEqual(player.state, .loading(trackId: "sora-001"), "前提: 用意している途中")

        controller.soundButtonTapped(trackId: "sora-001")
        XCTAssertEqual(player.state, .idle)
        XCTAssertFalse(controller.isSoundOn)

        catalog.finishNextAudio()
        await first.value
        XCTAssertEqual(player.state, .idle)
        XCTAssertTrue(audioPlayers.isEmpty)
    }

    /// 再生を頼む処理が動き出す前に、続けて 2 回押しても、「押す → やめる」になること
    func test続けて2回押すと音オフになる() async throws {
        let controller = makeController()
        try await lookUp(["sora-001"], on: controller)

        controller.soundButtonTapped(trackId: "sora-001")
        let first = try XCTUnwrap(controller.playbackTask)
        controller.soundButtonTapped(trackId: "sora-001")
        XCTAssertFalse(controller.isSoundOn)

        await first.value
        XCTAssertEqual(catalog.audioRequestedIds, [])
        XCTAssertEqual(player.state, .idle)

        // 陽性対照: 1 回だけなら鳴る
        try await turnOn("sora-001", on: controller)
    }

    /// 音オンで鳴っていない「待ち」のときに押すと、音オンのまま、待たずに鳴ること
    func test待ちでボタンを押すと鳴る() async throws {
        let controller = makeController()
        try await lookUp(["sora-001"], on: controller)
        try await turnOn("sora-001", on: controller)
        controller.suspend()
        XCTAssertEqual(player.state, .idle, "前提: 止まっている")

        try await turnOn("sora-001", on: controller)

        XCTAssertEqual(delay.requested, [], "ボタンは待たずに鳴らす")
        XCTAssertEqual(audioPlayers.map(\.isPlaying), [false, true])
    }

    /// 0.3 秒の待ちの間に押すと、すぐ鳴り、待ちが終わっても鳴らし直さないこと
    func test待ちの間のボタンですぐ鳴り二重に鳴らない() async throws {
        let controller = makeController()
        try await lookUp(["sora-001", "sora-002"], on: controller)
        try await turnOn("sora-001", on: controller)
        let waiting = try await settle("sora-002", on: controller)

        try await turnOn("sora-002", on: controller)
        delay.releaseNext()
        await waiting.value

        XCTAssertEqual(player.state, .playing(trackId: "sora-002"))
        XCTAssertEqual(catalog.audioRequestedIds, ["sora-001", "sora-002"], "待っていた分でもう一度鳴らした")
        XCTAssertEqual(audioPlayers.map(\.isPlaying), [false, true])
    }

    /// 音声を読み込めなくても音オンは保ち、もう一度押すと（音オフでなく）鳴らし直すこと
    func test失敗の後のボタンは鳴らし直す() async throws {
        let controller = makeController()
        try await lookUp(["sora-001"], on: controller)
        catalog.audioError = FakeSkyGazeError()
        controller.soundButtonTapped(trackId: "sora-001")
        await controller.playbackTask?.value
        XCTAssertEqual(controller.playerState, .failed(trackId: "sora-001"))
        XCTAssertTrue(controller.isSoundOn, "失敗しても音オンは保つ")

        catalog.audioError = nil
        try await turnOn("sora-001", on: controller)
        XCTAssertEqual(catalog.audioRequestedIds, ["sora-001", "sora-001"])
    }

    /// まだ引けていない曲の ID で押されても、何もしないこと
    func test引けていない曲のボタンは何もしない() async throws {
        let controller = makeController()

        controller.soundButtonTapped(trackId: "sora-001")

        XCTAssertFalse(controller.isSoundOn)
        XCTAssertNil(controller.playbackTask)

        // 陽性対照: 引けた後なら、同じ ID で鳴る
        try await lookUp(["sora-001"], on: controller)
        try await turnOn("sora-001", on: controller)
    }

    /// ボタンを押した直後（再生を頼む処理が動き出す前）に次のページで止まったら、押した曲は鳴らず、次の曲だけが鳴ること
    func test押した直後に次へ進むと古い曲は鳴らない() async throws {
        let controller = makeController()
        try await lookUp(["sora-001", "sora-002"], on: controller)
        controller.soundButtonTapped(trackId: "sora-001")
        let pressed = try XCTUnwrap(controller.playbackTask)

        // 押してからここまで await していないので、押した処理はまだ動き出していない
        controller.pageDidSettle(trackId: "sora-002")
        let next = try XCTUnwrap(controller.playbackTask)
        await pressed.value
        XCTAssertEqual(catalog.audioRequestedIds, [], "通り過ぎた曲の音声を読んだ")
        XCTAssertEqual(player.state, .idle)

        try await waitUntil("待ちに入る") { delay.requested.count == 1 }
        delay.releaseNext()
        await next.value

        XCTAssertEqual(catalog.audioRequestedIds, ["sora-002"])
        XCTAssertEqual(player.state, .playing(trackId: "sora-002"))
    }

    // MARK: - 離れる・割り込み

    /// 電話が来たら止まり、次へ進むまで鳴らないこと。音オンは保つこと。要件 9.8・9.9
    func test電話の後は次まで鳴らない() async throws {
        let controller = makeController()
        try await lookUp(["sora-001", "sora-002"], on: controller)
        try await turnOn("sora-001", on: controller)

        postInterruptionBegan()
        XCTAssertEqual(player.state, .idle)
        XCTAssertEqual(audioPlayers.map(\.isPlaying), [false])

        // 曲名が届いて画面が描き直されても、鳴り直さない
        try await lookUp(["sora-003"], on: controller)
        XCTAssertEqual(player.state, .idle)
        XCTAssertEqual(catalog.audioRequestedIds, ["sora-001"], "電話の後に、ひとりでに読み直した")
        XCTAssertEqual(delay.requested, [])
        XCTAssertTrue(controller.isSoundOn)

        postInterruptionEnded() // 通話が終わった（終わるまでは進んでも鳴らない。要件 9.14）
        try await settleAndFinish("sora-002", on: controller)
        XCTAssertEqual(player.state, .playing(trackId: "sora-002"))
        XCTAssertEqual(catalog.audioRequestedIds, ["sora-001", "sora-002"])
    }

    /// アプリを閉じて止まった後も、次へ進むまで鳴らず、音オンは保つこと。要件 9.8・9.9
    func testアプリを閉じた後は次まで鳴らない() async throws {
        let controller = makeController()
        try await lookUp(["sora-001", "sora-002"], on: controller)
        try await turnOn("sora-001", on: controller)

        notificationCenter.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        controller.suspend()

        XCTAssertEqual(player.state, .idle)
        XCTAssertNil(controller.playbackTask)
        XCTAssertEqual(session.calls, [.activate, .deactivate], "二重に手放さない")
        XCTAssertTrue(controller.isSoundOn)

        try await settleAndFinish("sora-002", on: controller)
        XCTAssertEqual(player.state, .playing(trackId: "sora-002"))
    }

    /// 画面を離れると止まり、音オンは保ち、次へ進むと鳴ること
    func test離れると止まり音オンは保つ() async throws {
        let controller = makeController()
        try await lookUp(["sora-001", "sora-002"], on: controller)
        try await turnOn("sora-001", on: controller)

        controller.suspend()

        XCTAssertEqual(player.state, .idle)
        XCTAssertEqual(audioPlayers.map(\.isPlaying), [false])
        XCTAssertEqual(session.calls, [.activate, .deactivate], "他のアプリの音楽が再開できる")
        XCTAssertNil(controller.playbackTask)
        XCTAssertTrue(controller.isSoundOn)

        try await settleAndFinish("sora-002", on: controller)
        XCTAssertEqual(player.state, .playing(trackId: "sora-002"))
    }

    /// 0.3 秒の待ちの間に離れたら、待ちが終わっても鳴らないこと
    func test待ちの間に離れると鳴らない() async throws {
        let controller = makeController()
        try await lookUp(["sora-001", "sora-002", "sora-003"], on: controller)
        try await turnOn("sora-001", on: controller)
        let waiting = try await settle("sora-002", on: controller)

        controller.suspend()
        delay.releaseNext()
        await waiting.value

        XCTAssertEqual(catalog.audioRequestedIds, ["sora-001"], "離れた後に音声を読んだ")
        XCTAssertEqual(player.state, .idle)
        XCTAssertTrue(controller.isSoundOn)

        try await settleAndFinish("sora-003", on: controller)
        XCTAssertEqual(player.state, .playing(trackId: "sora-003"))
    }

    /// ボタンを押した直後（再生を頼む処理が動き出す前）に離れても、鳴らず、音声も読まないこと
    func test押した直後に離れると鳴らない() async throws {
        let controller = makeController()
        try await lookUp(["sora-001"], on: controller)
        controller.soundButtonTapped(trackId: "sora-001")
        let pressed = try XCTUnwrap(controller.playbackTask)

        controller.suspend()
        await pressed.value

        XCTAssertEqual(catalog.audioRequestedIds, [])
        XCTAssertEqual(player.state, .idle)
        XCTAssertTrue(controller.isSoundOn)

        // 陽性対照: 離れなければ鳴る
        try await turnOn("sora-001", on: controller)
    }

    /// 0.3 秒の待ちの間に電話が来たら、待ちが終わっても鳴らず、音声も読まないこと。
    /// 音オンは保ち、その後に来た合図（次のページ）では鳴ること。要件 9.8・9.9
    func test待ちの間に電話が来ると鳴らない() async throws {
        let controller = makeController()
        try await lookUp(["sora-001", "sora-002", "sora-003"], on: controller)
        try await turnOn("sora-001", on: controller)
        let waiting = try await settle("sora-002", on: controller)

        postInterruptionBegan()
        // 待っていた処理を最後まで動かしてから見る（電話の直後は、まだ鳴っていないのが当たり前なので）
        delay.releaseNext()
        await waiting.value

        XCTAssertEqual(catalog.audioRequestedIds, ["sora-001"], "電話の後に音声を読んだ")
        XCTAssertEqual(audioPlayers.count, 1, "電話の後に鳴り出した")
        XCTAssertEqual(player.state, .idle)
        XCTAssertTrue(controller.isSoundOn)

        // 前の割り込みのせいで、新しい合図まで捨てないこと
        postInterruptionEnded() // 通話が終わった（終わるまでは進んでも鳴らない。要件 9.14）
        try await settleAndFinish("sora-003", on: controller)
        XCTAssertEqual(player.state, .playing(trackId: "sora-003"))
        XCTAssertEqual(catalog.audioRequestedIds, ["sora-001", "sora-003"])
    }

    /// 0.3 秒の待ちの間に「アプリを閉じた」通知だけが来た（画面の `suspend()` はまだ）ときも、鳴らないこと
    func test待ちの間に閉じた通知だけが来ても鳴らない() async throws {
        let controller = makeController()
        try await lookUp(["sora-001", "sora-002", "sora-003"], on: controller)
        try await turnOn("sora-001", on: controller)
        let waiting = try await settle("sora-002", on: controller)

        // わざと suspend() を呼ばない（通知のほうが先に届いた場合）
        notificationCenter.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        delay.releaseNext()
        await waiting.value

        XCTAssertEqual(catalog.audioRequestedIds, ["sora-001"], "閉じた後に音声を読んだ")
        XCTAssertEqual(audioPlayers.count, 1, "閉じた後に鳴り出した")
        XCTAssertEqual(player.state, .idle)
        XCTAssertTrue(controller.isSoundOn)

        try await settleAndFinish("sora-003", on: controller)
        XCTAssertEqual(player.state, .playing(trackId: "sora-003"))
    }

    /// 曲を引いている途中に電話が来たら、引けても鳴らず、音声も読まないこと。引けた曲名は覚えること
    func test引いている途中に電話が来ると鳴らない() async throws {
        let controller = makeController()
        try await lookUp(["sora-001"], on: controller)
        try await turnOn("sora-001", on: controller)
        catalog.holdsLookUps = true
        let waiting = try await settle("sora-002", on: controller)
        delay.releaseNext()
        try await waitUntil("曲を引き始める") { catalog.lookedUpIds == ["sora-001", "sora-002"] }

        postInterruptionBegan()
        catalog.holdsLookUps = false
        catalog.finishAllLookUps()
        await waiting.value

        XCTAssertEqual(controller.track(id: "sora-002")?.id, "sora-002", "引けた曲名を覚えていない")
        XCTAssertEqual(catalog.audioRequestedIds, ["sora-001"], "電話の後に音声を読んだ")
        XCTAssertEqual(audioPlayers.count, 1, "電話の後に鳴り出した")
        XCTAssertEqual(player.state, .idle)
        XCTAssertTrue(controller.isSoundOn)

        // 陽性対照: 同じ曲でも、次に止まれば鳴る
        postInterruptionEnded() // 通話が終わった（終わるまでは進んでも鳴らない。要件 9.14）
        try await settleAndFinish("sora-002", on: controller)
        XCTAssertEqual(player.state, .playing(trackId: "sora-002"))
    }

    /// ボタンを押した直後（再生を頼む処理が動き出す前）に電話が来たら、鳴らず、音声も読まないこと。
    /// 音オンは保ち、もう一度押すと（音オフにならず）鳴ること
    func test押した直後に電話が来ると鳴らない() async throws {
        let controller = makeController()
        try await lookUp(["sora-001"], on: controller)
        controller.soundButtonTapped(trackId: "sora-001")
        let pressed = try XCTUnwrap(controller.playbackTask)

        // 押してからここまで await していないので、押した処理はまだ動き出していない
        postInterruptionBegan()
        await pressed.value

        XCTAssertEqual(catalog.audioRequestedIds, [], "電話の後に音声を読んだ")
        XCTAssertTrue(audioPlayers.isEmpty, "電話の後に鳴り出した")
        XCTAssertEqual(player.state, .idle)
        XCTAssertTrue(controller.isSoundOn)

        // 「これから頼む」印が残っていると、ここで音オフになってしまう
        try await turnOn("sora-001", on: controller)
        XCTAssertEqual(catalog.audioRequestedIds, ["sora-001"])
    }

    /// 離れるとき・ページが止まったときに、ほかの画面が鳴らし始めた曲は止めないこと
    func testほかの画面の曲は止めない() async throws {
        let other = try Self.makeTrack("sora-002")
        let leaving = makeController()
        try await lookUp(["sora-001"], on: leaving)
        try await turnOn("sora-001", on: leaving)
        await player.toggle(other, catalog: catalog)
        XCTAssertEqual(player.state, .playing(trackId: "sora-002"), "前提: ほかの画面の曲が鳴っている")

        leaving.suspend()
        XCTAssertEqual(player.state, .playing(trackId: "sora-002"), "離れるときに止めた")

        // ページが止まったときも同じ（自分の曲の印が残っている状態から見るため、別に組み立てる）
        let settling = makeController()
        try await lookUp(["sora-001"], on: settling)
        try await turnOn("sora-001", on: settling)
        await player.toggle(other, catalog: catalog)
        XCTAssertEqual(player.state, .playing(trackId: "sora-002"), "前提: ほかの画面の曲が鳴っている")

        settling.pageDidSettle(trackId: nil)
        XCTAssertEqual(player.state, .playing(trackId: "sora-002"), "ページが止まったときに止めた")
    }

    /// 自分が止めた後に、ほかの画面が同じ曲を鳴らしても、自分の曲と取り違えて止めないこと
    func testほかの画面の同じ曲も止めない() async throws {
        let controller = makeController()
        try await lookUp(["sora-001"], on: controller)
        try await turnOn("sora-001", on: controller)
        controller.suspend()
        let same = try Self.makeTrack("sora-001")
        await player.toggle(same, catalog: catalog)
        XCTAssertEqual(player.state, .playing(trackId: "sora-001"), "前提: ほかの画面が同じ曲を鳴らしている")

        controller.suspend()

        XCTAssertEqual(player.state, .playing(trackId: "sora-001"))
        XCTAssertEqual(audioPlayers.map(\.isPlaying), [false, true])
    }

    // MARK: - 割り込みの間（要件 9.14）

    /// 割り込みが終わる前に進んでも、鳴らず、音声も読まないこと。音オンは保ち、終わった後に進むと鳴ること。要件 9.9・9.14
    func test割り込みの間に進んでも鳴らない() async throws {
        let controller = makeController()
        try await lookUp(["sora-001", "sora-002", "sora-003"], on: controller)
        try await turnOn("sora-001", on: controller)
        postInterruptionBegan()
        XCTAssertEqual(player.state, .idle)

        try await settleAndFinish("sora-002", on: controller)
        XCTAssertEqual(player.state, .idle)
        XCTAssertEqual(catalog.audioRequestedIds, ["sora-001"], "割り込みの間に音声を読んだ")
        XCTAssertEqual(audioPlayers.map(\.isPlaying), [false])
        XCTAssertEqual(session.calls, [.activate, .deactivate], "割り込みの間に音声セッションを取った")
        XCTAssertFalse(controller.isOwnPlaybackActive(trackId: "sora-002"), "鳴っている見た目になる")
        XCTAssertTrue(controller.isSoundOn)

        postInterruptionEnded()
        XCTAssertEqual(player.state, .idle, "割り込みが終わっただけで鳴った")
        try await settleAndFinish("sora-003", on: controller)
        XCTAssertEqual(player.state, .playing(trackId: "sora-003"))
    }

    /// 割り込みの終わりが来ないままでも、音のボタンを押せば（音オフにならず）鳴り、その後は進んでも鳴ること。要件 9.14
    func test割り込みの終わりが来なくてもボタンで鳴る() async throws {
        let controller = makeController()
        try await lookUp(["sora-001", "sora-002", "sora-003"], on: controller)
        try await turnOn("sora-001", on: controller)
        postInterruptionBegan()
        try await settleAndFinish("sora-002", on: controller)
        XCTAssertEqual(player.state, .idle, "前提: 割り込みの間なので鳴らない")

        try await turnOn("sora-002", on: controller)

        try await settleAndFinish("sora-003", on: controller)
        XCTAssertEqual(player.state, .playing(trackId: "sora-003"))
    }

    /// 割り込みの間に進み、0.3 秒の待ちの間に割り込みが終わっても、鳴らず、音声も読まないこと。
    /// 音オンは保ち、次に進むと鳴ること。要件 9.14
    func test割り込みの間に進み待ちの間に終わっても鳴らない() async throws {
        let controller = makeController()
        try await lookUp(["sora-001", "sora-002", "sora-003"], on: controller)
        try await turnOn("sora-001", on: controller)
        postInterruptionBegan()
        let waiting = try await settle("sora-002", on: controller)

        postInterruptionEnded()
        XCTAssertFalse(player.isInterrupted, "前提: 鳴らす直前には、割り込みはもう終わっている")
        // 待っていた処理を最後まで動かしてから見る（待ちの間は、まだ鳴っていないのが当たり前なので）
        delay.releaseNext()
        await waiting.value

        XCTAssertEqual(player.state, .idle, "何も触っていないのに鳴り出した")
        XCTAssertEqual(catalog.audioRequestedIds, ["sora-001"], "割り込みの間に進んだ分の音声を読んだ")
        XCTAssertEqual(audioPlayers.map(\.isPlaying), [false])
        XCTAssertFalse(controller.isOwnPlaybackActive(trackId: "sora-002"), "鳴っている見た目になる")
        XCTAssertTrue(controller.isSoundOn)

        // 陽性対照: 終わった後に進めば鳴る（鳴らないままにならない）
        try await settleAndFinish("sora-003", on: controller)
        XCTAssertEqual(player.state, .playing(trackId: "sora-003"))
    }

    /// 割り込みの間に進み、曲を引いている間に割り込みが終わっても、鳴らず、音声も読まないこと。要件 9.14
    func test割り込みの間に進み曲を引く間に終わっても鳴らない() async throws {
        let controller = makeController()
        try await lookUp(["sora-001"], on: controller)
        try await turnOn("sora-001", on: controller)
        catalog.holdsLookUps = true
        postInterruptionBegan()
        let waiting = try await settle("sora-002", on: controller)
        delay.releaseNext()
        try await waitUntil("曲を引き始める") { catalog.lookedUpIds == ["sora-001", "sora-002"] }

        postInterruptionEnded()
        XCTAssertFalse(player.isInterrupted, "前提: 鳴らす直前には、割り込みはもう終わっている")
        catalog.holdsLookUps = false
        catalog.finishAllLookUps()
        await waiting.value

        XCTAssertEqual(controller.track(id: "sora-002")?.id, "sora-002", "前提: 曲は引けている")
        XCTAssertEqual(player.state, .idle, "何も触っていないのに鳴り出した")
        XCTAssertEqual(catalog.audioRequestedIds, ["sora-001"], "割り込みの間に進んだ分の音声を読んだ")
        XCTAssertEqual(audioPlayers.map(\.isPlaying), [false])
        XCTAssertTrue(controller.isSoundOn)
    }

    /// 割り込みの通知が来ていなくても、通話中に見える間に進んだら、鳴らず、音声も読まないこと。
    /// 音オンは保ち、通話が終わった後に進むと鳴ること。要件 9.14
    func test通話中に見える間に進んでも鳴らない() async throws {
        let controller = makeController()
        try await lookUp(["sora-001", "sora-002", "sora-003"], on: controller)
        try await turnOn("sora-001", on: controller)
        // 音オンだが鳴っていない状態にする（音声セッションも持っていないので、着信しても割り込みの通知が来ない場面）
        controller.suspend()
        XCTAssertEqual(session.calls, [.activate, .deactivate], "前提: 音声セッションを持っていない")
        isCallVisible = true
        XCTAssertFalse(player.isInterrupted, "前提: 割り込みの印は立っていない")

        // 待っていた処理を最後まで動かしてから見る（待ちの間は、まだ鳴っていないのが当たり前なので）
        try await settleAndFinish("sora-002", on: controller)

        XCTAssertEqual(player.state, .idle, "通話中に自動で鳴った")
        XCTAssertEqual(catalog.audioRequestedIds, ["sora-001"], "通話中に音声を読んだ")
        XCTAssertEqual(audioPlayers.map(\.isPlaying), [false], "通話中に再生の部品を作った")
        XCTAssertEqual(session.calls, [.activate, .deactivate], "通話中に音声セッションを取った")
        XCTAssertFalse(controller.isOwnPlaybackActive(trackId: "sora-002"), "鳴っている見た目になる")
        XCTAssertTrue(controller.isSoundOn, "音オンを保っていない")

        // 陽性対照: 通話が終わった後に進めば鳴る
        isCallVisible = false
        try await settleAndFinish("sora-003", on: controller)
        XCTAssertEqual(player.state, .playing(trackId: "sora-003"))
    }

    /// 通話中に見える間に進み、0.3 秒の待ちの間に通話が終わっても、鳴らず、音声も読まないこと。
    /// 音オンは保ち、次に進むと鳴ること。要件 9.14
    func test通話中に見える間に進み待ちの間に終わっても鳴らない() async throws {
        let controller = makeController()
        try await lookUp(["sora-001", "sora-002", "sora-003"], on: controller)
        try await turnOn("sora-001", on: controller)
        controller.suspend()
        isCallVisible = true
        let waiting = try await settle("sora-002", on: controller)

        isCallVisible = false
        XCTAssertFalse(player.holdsAutomaticPlay, "前提: 鳴らす直前には、通話はもう終わっている")
        // 待っていた処理を最後まで動かしてから見る（待ちの間は、まだ鳴っていないのが当たり前なので）
        delay.releaseNext()
        await waiting.value

        XCTAssertEqual(player.state, .idle, "何も触っていないのに鳴り出した")
        XCTAssertEqual(catalog.audioRequestedIds, ["sora-001"], "通話中に進んだ分の音声を読んだ")
        XCTAssertEqual(audioPlayers.map(\.isPlaying), [false], "通話中に進んだ分の再生の部品を作った")
        XCTAssertFalse(controller.isOwnPlaybackActive(trackId: "sora-002"), "鳴っている見た目になる")
        XCTAssertTrue(controller.isSoundOn, "音オンを保っていない")

        // 陽性対照: 終わった後に進めば鳴る（鳴らないままにならない）
        try await settleAndFinish("sora-003", on: controller)
        XCTAssertEqual(player.state, .playing(trackId: "sora-003"))
    }

    /// 通話中に音のボタンで鳴らした後に次の曲へ進むと、次の曲は鳴らさず（要件 9.14）、
    /// 曲の合間のために持ったままにした音声セッションを手放すこと（要件 9.15。残すと、ほかのアプリの音楽が再開できない）
    func test通話中に押して鳴らした後に進むと鳴らさず手放す() async throws {
        let controller = makeController()
        try await lookUp(["sora-001", "sora-002"], on: controller)
        isCallVisible = true
        try await turnOn("sora-001", on: controller) // 押した分は、通話中でも鳴る

        let waiting = try await settle("sora-002", on: controller)
        XCTAssertEqual(session.calls, [.activate], "前提: 待ちの間は持ったまま")
        // 待っていた処理を最後まで動かしてから見る（待ちの間は、まだ鳴っていないのが当たり前なので）
        delay.releaseNext()
        await waiting.value

        // 「鳴っていない」と「手放した」を分けて見る（手放す所だけが抜けたときに、最後の 1 行だけが赤になるように）
        XCTAssertEqual(audioPlayers.map(\.isPlaying), [false], "鳴っていない、になっていない: 通話中に次の曲が鳴った")
        XCTAssertEqual(session.calls, [.activate, .deactivate], "手放した、になっていない: 音声セッションを持ったまま")
    }

    // MARK: - 曲の合間（要件 9.15）

    /// 音オンで曲の付いたページへ続けて進む間、音声セッションを 1 回も手放さないこと
    func test曲から曲へ進む間は手放さない() async throws {
        let controller = makeController()
        try await lookUp(["sora-001", "sora-002", "sora-003"], on: controller)
        try await turnOn("sora-001", on: controller)

        let second = try await settle("sora-002", on: controller)
        XCTAssertEqual(player.state, .idle, "前提: 前の曲は止まっている")
        XCTAssertEqual(session.calls, [.activate], "待ちの間に手放した")
        delay.releaseNext()
        await second.value
        XCTAssertEqual(player.state, .playing(trackId: "sora-002"))

        try await settleAndFinish("sora-003", on: controller)
        XCTAssertEqual(player.state, .playing(trackId: "sora-003"))
        XCTAssertEqual(session.calls, [.activate, .activate, .activate], "曲の合間に手放した")

        // 陽性対照: 離れれば手放す
        controller.suspend()
        XCTAssertEqual(session.calls.last, .deactivate)
    }

    /// 待ちの間に曲の無いページへ進んだら、持ったままの音声セッションを手放すこと
    func test待ちの間に曲の無いページへ進むと手放す() async throws {
        let controller = makeController()
        try await lookUp(["sora-001", "sora-002"], on: controller)
        try await turnOn("sora-001", on: controller)
        let waiting = try await settle("sora-002", on: controller)
        XCTAssertEqual(session.calls, [.activate], "前提: 持ったまま")

        controller.pageDidSettle(trackId: nil)

        XCTAssertEqual(session.calls, [.activate, .deactivate])
        delay.releaseNext()
        await waiting.value
        XCTAssertEqual(player.state, .idle)
        XCTAssertEqual(session.calls, [.activate, .deactivate])
    }

    /// 鳴っているときに曲の無いページへ進んだら、手放すこと
    func test曲の無いページへ進むと手放す() async throws {
        let controller = makeController()
        try await lookUp(["sora-001"], on: controller)
        try await turnOn("sora-001", on: controller)

        controller.pageDidSettle(trackId: nil)

        XCTAssertEqual(session.calls, [.activate, .deactivate])
    }

    /// 待ちの後に、曲が取り下げ済み・引けなかった、と分かったら手放すこと
    func test曲が引けないと手放す() async throws {
        let controller = makeController()
        try await lookUp(["sora-001"], on: controller)
        try await turnOn("sora-001", on: controller)

        try await settleAndFinish("sora-404", on: controller)
        XCTAssertEqual(session.calls, [.activate, .deactivate], "取り下げ済みで手放さない")

        try await turnOn("sora-001", on: controller)
        catalog.lookUpError = FakeSkyGazeError()
        try await settleAndFinish("sora-002", on: controller)
        XCTAssertEqual(session.calls, [.activate, .deactivate, .activate, .deactivate], "引けなかったときに手放さない")
        XCTAssertTrue(controller.isSoundOn)
    }

    /// 曲を引いている間に次の曲へ進んでいたら、前の曲が引けなくても手放さないこと（次の曲が使うため）
    func test通り過ぎた曲が引けなくても手放さない() async throws {
        let controller = makeController()
        try await lookUp(["sora-001", "sora-002"], on: controller)
        try await turnOn("sora-001", on: controller)
        catalog.holdsLookUps = true
        let stale = try await settle("sora-404", on: controller)
        delay.releaseNext()
        try await waitUntil("曲を引き始める") { catalog.lookedUpIds.contains("sora-404") }

        let next = try await settle("sora-002", on: controller)
        catalog.finishAllLookUps()
        await stale.value
        XCTAssertEqual(session.calls, [.activate], "通り過ぎた曲のせいで手放した")

        delay.releaseNext()
        await next.value
        XCTAssertEqual(player.state, .playing(trackId: "sora-002"))
        XCTAssertEqual(session.calls, [.activate, .activate])
    }

    /// 待ちの間に離れたら、持ったままの音声セッションを手放すこと
    func test待ちの間に離れると手放す() async throws {
        let controller = makeController()
        try await lookUp(["sora-001", "sora-002"], on: controller)
        try await turnOn("sora-001", on: controller)
        let waiting = try await settle("sora-002", on: controller)
        XCTAssertEqual(session.calls, [.activate], "前提: 持ったまま")

        controller.suspend()

        XCTAssertEqual(session.calls, [.activate, .deactivate])
        delay.releaseNext()
        await waiting.value
        XCTAssertEqual(session.calls, [.activate, .deactivate])
    }

    /// 音オフにしたら手放すこと。待ちの間に続けて 2 回押して（まだ頼んでいないまま）音オフにしたときも同じ
    func test音オフにすると手放す() async throws {
        let controller = makeController()
        try await lookUp(["sora-001", "sora-002"], on: controller)
        try await turnOn("sora-001", on: controller)
        controller.soundButtonTapped(trackId: "sora-001")
        XCTAssertFalse(controller.isSoundOn, "前提: 音オフ")
        XCTAssertEqual(session.calls, [.activate, .deactivate])

        try await turnOn("sora-001", on: controller)
        let waiting = try await settle("sora-002", on: controller)
        XCTAssertEqual(session.calls, [.activate, .deactivate, .activate], "前提: 持ったまま")
        controller.soundButtonTapped(trackId: "sora-002")
        let pressed = try XCTUnwrap(controller.playbackTask)
        controller.soundButtonTapped(trackId: "sora-002")

        XCTAssertFalse(controller.isSoundOn)
        XCTAssertEqual(session.calls, [.activate, .deactivate, .activate, .deactivate])
        delay.releaseNext()
        await waiting.value
        await pressed.value
        XCTAssertEqual(player.state, .idle)
    }

    // MARK: - 出力先が無くなった（要件 9.16）

    /// 鳴っている間にイヤホンなどが切れたら、止まって音オフになり、次へ進んでも鳴らないこと。ボタンを押すとまた鳴ること
    func test出力先が無くなると音オフになる() async throws {
        let controller = makeController()
        try await lookUp(["sora-001", "sora-002"], on: controller)
        try await turnOn("sora-001", on: controller)

        postOutputDeviceLost()

        XCTAssertEqual(player.state, .idle)
        XCTAssertFalse(controller.isSoundOn, "次に進む前に音オフになっていない")
        XCTAssertFalse(controller.isOwnPlaybackActive(trackId: "sora-001"), "鳴っている見た目のまま")
        XCTAssertEqual(session.calls, [.activate, .deactivate])

        controller.pageDidSettle(trackId: "sora-002")
        XCTAssertNil(controller.playbackTask, "音オフなのに再生の処理を始めた")
        XCTAssertEqual(catalog.audioRequestedIds, ["sora-001"])

        try await turnOn("sora-002", on: controller)
    }

    /// 0.3 秒の待ちの間に切れたら、待ちが終わっても鳴らず、音声も読まないこと
    func test待ちの間に出力先が無くなると鳴らない() async throws {
        let controller = makeController()
        try await lookUp(["sora-001", "sora-002"], on: controller)
        try await turnOn("sora-001", on: controller)
        let waiting = try await settle("sora-002", on: controller)

        postOutputDeviceLost()
        XCTAssertFalse(controller.isSoundOn)
        delay.releaseNext()
        await waiting.value

        XCTAssertEqual(catalog.audioRequestedIds, ["sora-001"], "切れた後に音声を読んだ")
        XCTAssertEqual(audioPlayers.count, 1, "切れた後に鳴り出した")
        XCTAssertEqual(player.state, .idle)
        XCTAssertEqual(session.calls, [.activate, .deactivate])
    }

    /// ボタンを押した直後（再生を頼む処理が動き出す前）に切れたら、鳴らず、鳴っている見た目も残らないこと
    func test押した直後に出力先が無くなると鳴らない() async throws {
        let controller = makeController()
        try await lookUp(["sora-001"], on: controller)
        controller.soundButtonTapped(trackId: "sora-001")
        let pressed = try XCTUnwrap(controller.playbackTask)

        postOutputDeviceLost()
        XCTAssertFalse(controller.isSoundOn)
        XCTAssertFalse(controller.isOwnPlaybackActive(trackId: "sora-001"), "くるくるが残る")
        await pressed.value

        XCTAssertEqual(catalog.audioRequestedIds, [])
        XCTAssertEqual(player.state, .idle)
    }

    /// この部品を作る前に切れた分では、音オフにしないこと（再生の部品はアプリで 1 つのため）
    func test作る前に無くなった分は数えない() async throws {
        postOutputDeviceLost()
        XCTAssertEqual(player.outputDeviceLostCount, 1, "前提: 数えている")

        let controller = makeController()
        try await lookUp(["sora-001"], on: controller)
        try await turnOn("sora-001", on: controller)
    }

    // MARK: - 曲を引く

    /// まだ引いていない曲のページで止まったら、待ちの後に自分で引いてから鳴らすこと
    func test引けていない曲は引いてから鳴らす() async throws {
        let controller = makeController()
        try await lookUp(["sora-001"], on: controller)
        try await turnOn("sora-001", on: controller)

        let task = try await settle("sora-002", on: controller)
        XCTAssertEqual(catalog.lookedUpIds, ["sora-001"], "待ちが終わる前に引いた")
        delay.releaseNext()
        await task.value

        XCTAssertEqual(catalog.lookedUpIds, ["sora-001", "sora-002"])
        XCTAssertEqual(player.state, .playing(trackId: "sora-002"))
    }

    /// 曲を引いている途中で次へ進んだら、引けても鳴らないこと。引けた曲名は覚えること
    func test引いている途中で進むと鳴らない() async throws {
        let controller = makeController()
        try await lookUp(["sora-001"], on: controller)
        try await turnOn("sora-001", on: controller)
        catalog.holdsLookUps = true
        let stale = try await settle("sora-002", on: controller)
        delay.releaseNext()
        try await waitUntil("曲を引き始める") { catalog.lookedUpIds == ["sora-001", "sora-002"] }

        controller.pageDidSettle(trackId: nil)
        catalog.finishAllLookUps()
        await stale.value

        XCTAssertEqual(controller.track(id: "sora-002")?.id, "sora-002", "前提: 曲は引けている")
        XCTAssertEqual(catalog.audioRequestedIds, ["sora-001"], "通り過ぎた曲の音声を読んだ")
        XCTAssertEqual(player.state, .idle)
    }

    /// 取り下げ済みの曲は鳴らさず、音オンを保ち、二度引かないこと。要件 9.10
    func test取り下げ済みは鳴らさず覚える() async throws {
        let controller = makeController()
        try await lookUp(["sora-001", "sora-002"], on: controller)
        try await turnOn("sora-001", on: controller)

        try await settleAndFinish("sora-404", on: controller)
        XCTAssertNil(controller.track(id: "sora-404"))
        XCTAssertEqual(player.state, .idle)
        XCTAssertTrue(controller.isSoundOn)

        try await settleAndFinish("sora-404", on: controller)
        XCTAssertEqual(catalog.lookedUpIds.filter { $0 == "sora-404" }.count, 1, "「無い」と分かった曲を引き直した")
        XCTAssertEqual(catalog.audioRequestedIds, ["sora-001"])

        try await settleAndFinish("sora-002", on: controller)
        XCTAssertEqual(player.state, .playing(trackId: "sora-002"), "次の空では鳴る")
    }

    /// 引くのに失敗したら鳴らさず、音オンを保ち、次に頼まれたら引き直して鳴らすこと
    func test引く失敗は覚えず引き直す() async throws {
        let controller = makeController()
        try await lookUp(["sora-001"], on: controller)
        try await turnOn("sora-001", on: controller)
        catalog.lookUpError = FakeSkyGazeError()

        try await settleAndFinish("sora-002", on: controller)
        XCTAssertNil(controller.track(id: "sora-002"))
        XCTAssertEqual(catalog.audioRequestedIds, ["sora-001"])
        XCTAssertEqual(player.state, .idle)
        XCTAssertTrue(controller.isSoundOn)

        catalog.lookUpError = nil
        try await settleAndFinish("sora-002", on: controller)
        XCTAssertEqual(catalog.lookedUpIds, ["sora-001", "sora-002", "sora-002"])
        XCTAssertEqual(player.state, .playing(trackId: "sora-002"))
    }

    /// 同じ ID は、同時にも、引けた後にも、二重に引かないこと
    func test同じ曲を二重に引かない() async throws {
        let controller = makeController()
        catalog.holdsLookUps = true

        controller.lookUpTitles(for: ["sora-001", "sora-001"])
        controller.lookUpTitles(for: ["sora-001", "sora-002"])
        // 引き始めは頼んだ順なので、最後に頼んだ 002 が届いた時点で、001 の余分があれば先に並んでいる
        try await waitUntil("002 を引き始める") { catalog.lookedUpIds.contains("sora-002") }
        XCTAssertEqual(catalog.lookedUpIds, ["sora-001", "sora-002"])

        catalog.holdsLookUps = false
        catalog.finishAllLookUps()
        try await waitUntil("曲名が届く") {
            controller.track(id: "sora-001") != nil && controller.track(id: "sora-002") != nil
        }

        // 引けた後に頼んでも引かない（003 は、頼みが動いたことを見るための目印）
        try await lookUp(["sora-001", "sora-002", "sora-003"], on: controller)
        XCTAssertEqual(catalog.lookedUpIds, ["sora-001", "sora-002", "sora-003"])
    }

    /// 曲名を引いている途中のページで止まったら、引き直さずに、その結果を待って鳴らすこと
    func test引いている途中の結果を待って鳴らす() async throws {
        let controller = makeController()
        try await lookUp(["sora-001"], on: controller)
        try await turnOn("sora-001", on: controller)
        catalog.holdsLookUps = true
        controller.lookUpTitles(for: ["sora-002"])
        let task = try await settle("sora-002", on: controller)
        delay.releaseNext()
        // 003 は、待ちが終わった後の処理が動くだけの間を置くための目印
        controller.lookUpTitles(for: ["sora-003"])
        try await waitUntil("003 を引き始める") { catalog.lookedUpIds.contains("sora-003") }
        XCTAssertEqual(player.state, .idle, "まだ引けていないので鳴らない")

        catalog.holdsLookUps = false
        catalog.finishAllLookUps()
        await task.value

        XCTAssertEqual(player.state, .playing(trackId: "sora-002"))
        XCTAssertEqual(catalog.lookedUpIds, ["sora-001", "sora-002", "sora-003"], "引いている途中の曲を引き直した")
    }

    /// `track(id:)` は、nil・引いていない曲では nil、引けた曲ではその曲を返すこと
    func test覚えている曲だけを返す() async throws {
        let controller = makeController()
        XCTAssertNil(controller.track(id: nil))
        XCTAssertNil(controller.track(id: "sora-001"))

        try await lookUp(["sora-001"], on: controller)

        XCTAssertEqual(controller.track(id: "sora-001")?.title, "曲 sora-001")
        XCTAssertNil(controller.track(id: "sora-002"))
    }

    // MARK: - 計測（sky-gaze 8.4・要件 14.1〜14.3）

    /// 音のボタンで鳴ったら、音オンと `music_played`（今の項目 + source）が 1 回ずつ送られること
    func testボタンで鳴るとmusic_playedを送る() async throws {
        let controller = makeController()
        try await lookUp(["sora-001"], on: controller)
        XCTAssertTrue(events.isEmpty, "曲名を引いただけで送った")

        controller.soundButtonTapped(trackId: "sora-001", isOwnPost: true)
        XCTAssertEqual(events.map(\.name), ["sky_gaze_sound_toggled"], "鳴る前に再生を数えた")
        await controller.playbackTask?.value

        XCTAssertEqual(player.state, .playing(trackId: "sora-001"), "前提: 鳴っている")
        XCTAssertEqual(events.map(\.name), ["sky_gaze_sound_toggled", "music_played"])
        XCTAssertEqual(events.first?.parameters["is_on"] as? Bool, true)
        XCTAssertEqual(
            events.last.map { $0.parameters as NSDictionary },
            ["track_id": "sora-001", "track_title": "曲 sora-001", "is_own_post": true, "source": "sky_gaze"] as NSDictionary
        )
    }

    /// 払って自動で鳴った分は `music_autoplayed` だけに入り、`music_played` にも音のボタンにも混ざらないこと
    func test払って鳴るとmusic_autoplayedだけを送る() async throws {
        let controller = makeController()
        try await lookUp(["sora-001", "sora-002"], on: controller)
        try await turnOn("sora-001", on: controller)
        events = []

        try await settleAndFinish("sora-002", on: controller)

        XCTAssertEqual(player.state, .playing(trackId: "sora-002"), "前提: 鳴っている")
        XCTAssertEqual(events.map(\.name), ["music_autoplayed"])
        XCTAssertEqual(
            events.last.map { $0.parameters as NSDictionary },
            ["track_id": "sora-002", "track_title": "曲 sora-002", "is_own_post": false] as NSDictionary
        )

        // 自分の投稿かは、止まったページの分を送る
        controller.pageDidSettle(trackId: "sora-001", isOwnPost: true)
        let task = try XCTUnwrap(controller.playbackTask)
        try await waitUntil("待ちに入る") { delay.requested.count == 2 }
        delay.releaseNext()
        await task.value
        XCTAssertEqual(events.map(\.name), ["music_autoplayed", "music_autoplayed"])
        XCTAssertEqual(events.last?.parameters["is_own_post"] as? Bool, true)
    }

    /// 押して止めたら音オフだけ、待ちのときに押し直したら音オンと再生が送られること
    func testボタンを押すたびに押した後の状態を送る() async throws {
        let controller = makeController()
        try await lookUp(["sora-001"], on: controller)
        try await turnOn("sora-001", on: controller)
        events = []

        controller.soundButtonTapped(trackId: "sora-001")
        XCTAssertEqual(events.map(\.name), ["sky_gaze_sound_toggled"])
        XCTAssertEqual(events.last?.parameters["is_on"] as? Bool, false)

        try await turnOn("sora-001", on: controller)
        controller.suspend()
        events = []
        try await turnOn("sora-001", on: controller)
        XCTAssertEqual(events.map(\.name), ["sky_gaze_sound_toggled", "music_played"])
        XCTAssertEqual(events.first?.parameters["is_on"] as? Bool, true)
    }

    /// 引けていない曲のボタンは何も起きないので、何も送らないこと
    func test引けていない曲のボタンは送らない() async throws {
        let controller = makeController()
        controller.soundButtonTapped(trackId: "sora-001")
        XCTAssertTrue(events.isEmpty)

        // 陽性対照: 引けた後なら送る
        try await lookUp(["sora-001"], on: controller)
        try await turnOn("sora-001", on: controller)
        XCTAssertEqual(events.map(\.name), ["sky_gaze_sound_toggled", "music_played"])
    }

    /// 音声を用意できず鳴らなかったら、再生を数えないこと（ボタンを押したことは数える）
    func test鳴らなかったら再生を数えない() async throws {
        let controller = makeController()
        try await lookUp(["sora-001", "sora-002"], on: controller)
        catalog.audioError = FakeSkyGazeError()

        controller.soundButtonTapped(trackId: "sora-001")
        await controller.playbackTask?.value
        XCTAssertEqual(player.state, .failed(trackId: "sora-001"), "前提: 失敗している")
        XCTAssertEqual(events.map(\.name), ["sky_gaze_sound_toggled"])

        try await settleAndFinish("sora-002", on: controller)
        XCTAssertEqual(player.state, .failed(trackId: "sora-002"), "前提: 失敗している")
        XCTAssertEqual(events.map(\.name), ["sky_gaze_sound_toggled"])
    }

    /// 音声を用意している間に着信が始まり、再生の部品が黙ってやめた分は数えないこと
    func test用意の間に着信が来て鳴らなかった分は数えない() async throws {
        let controller = makeController()
        try await lookUp(["sora-001", "sora-002"], on: controller)
        try await turnOn("sora-001", on: controller)
        events = []
        catalog.holdsAudio = true
        let task = try await settle("sora-002", on: controller)
        delay.releaseNext()
        try await waitUntil("音声を頼む") { catalog.audioRequestedIds == ["sora-001", "sora-002"] }

        isCallVisible = true
        catalog.finishNextAudio()
        await task.value

        XCTAssertEqual(player.state, .idle, "前提: 鳴っていない")
        XCTAssertTrue(events.isEmpty)
    }

    /// 追い越された処理が、後から来た合図で鳴っている同じ曲を、自分の分と取り違えて数えないこと
    func test追い越された分は同じ曲が鳴っていても数えない() async throws {
        let controller = makeController()
        try await lookUp(["sora-001"], on: controller)
        catalog.holdsAudio = true
        controller.soundButtonTapped(trackId: "sora-001")
        let pressed = try XCTUnwrap(controller.playbackTask)
        try await waitUntil("音声を頼む") { catalog.audioRequestedIds == ["sora-001"] }

        // 用意が終わらないうちに、同じ曲の付いた次の投稿へ進み、そちらが先に鳴る
        let settled = try await settle("sora-001", on: controller)
        catalog.holdsAudio = false
        delay.releaseNext()
        await settled.value
        XCTAssertEqual(player.state, .playing(trackId: "sora-001"), "前提: 後から来た方が鳴っている")

        catalog.finishNextAudio()
        await pressed.value

        XCTAssertEqual(events.map(\.name), ["sky_gaze_sound_toggled", "music_autoplayed"])
    }

    /// イヤホンが外れて音オフになったのは、利用者が押したのではないので数えないこと
    func testイヤホンが外れた音オフは数えない() async throws {
        let controller = makeController()
        try await lookUp(["sora-001"], on: controller)
        try await turnOn("sora-001", on: controller)
        events = []

        postOutputDeviceLost()

        XCTAssertFalse(controller.isSoundOn, "前提: 音オフになっている")
        XCTAssertTrue(events.isEmpty)
    }

    // MARK: - 画面への知らせ

    /// この部品だけを観測していれば、曲名が届いた・再生の部品の状態が変わった・音オン/オフが変わった、で知らせが来ること
    func test変化が画面へ伝わる() async throws {
        let controller = makeController()
        var changeCount = 0
        let observation = controller.objectWillChange.sink { _ in changeCount += 1 }
        defer { observation.cancel() }

        try await lookUp(["sora-001"], on: controller)
        XCTAssertGreaterThan(changeCount, 0, "曲名が届いた知らせが来ない")

        // 再生の部品だけを動かす（この部品の値は変わらないので、中継が無ければ増えない）
        changeCount = 0
        let other = try Self.makeTrack("sora-002")
        await player.toggle(other, catalog: catalog)
        XCTAssertGreaterThan(changeCount, 0, "再生の部品の変化が伝わらない")
        XCTAssertEqual(controller.playerState, .playing(trackId: "sora-002"))
        player.stop()

        // 音オンの変化は、再生の処理が動き出す前（await の前）に見る
        changeCount = 0
        controller.soundButtonTapped(trackId: "sora-001")
        XCTAssertGreaterThan(changeCount, 0, "音オンの知らせが来ない")
        await controller.playbackTask?.value
        XCTAssertEqual(controller.playerState, .playing(trackId: "sora-001"))
    }

    /// 押した直後に電話が来て「これから頼む」印が消えたら、知らせが流れ、鳴らしている扱いも消えること
    /// （知らせが無いと画面が描き直されず、くるくるが残る）
    func test押した直後の電話で画面へ知らせる() async throws {
        let controller = makeController()
        try await lookUp(["sora-001"], on: controller)
        controller.soundButtonTapped(trackId: "sora-001")
        let pressed = try XCTUnwrap(controller.playbackTask)
        XCTAssertTrue(controller.isOwnPlaybackActive(trackId: "sora-001"), "前提: これから頼む印が付いている")

        postInterruptionBegan()
        XCTAssertTrue(controller.isOwnPlaybackActive(trackId: "sora-001"), "前提: 印はまだ残っている")
        // 数え始めるのは電話の後。電話そのものも再生の部品の知らせを流すので、前から数えると、それだけで緑になる
        var changeCount = 0
        let observation = controller.objectWillChange.sink { _ in changeCount += 1 }
        defer { observation.cancel() }
        await pressed.value

        XCTAssertGreaterThan(changeCount, 0, "印が消えた知らせが来ない")
        XCTAssertFalse(controller.isOwnPlaybackActive(trackId: "sora-001"))
        XCTAssertEqual(player.state, .idle)
    }

    /// 自分が鳴らしている曲だけが true で、ほかの画面が同じ曲を鳴らしていても false のままなこと
    func testほかの画面の同じ曲は自分の曲と数えない() async throws {
        let controller = makeController()
        try await lookUp(["sora-001", "sora-002"], on: controller)
        let same = try Self.makeTrack("sora-001")
        await player.toggle(same, catalog: catalog)
        XCTAssertEqual(player.state, .playing(trackId: "sora-001"), "前提: ほかの画面が同じ曲を鳴らしている")

        XCTAssertFalse(controller.isOwnPlaybackActive(trackId: "sora-001"))

        // 陽性対照: 自分で鳴らせば、その曲だけ true。止めたら false に戻る
        try await turnOn("sora-001", on: controller)
        XCTAssertTrue(controller.isOwnPlaybackActive(trackId: "sora-001"))
        XCTAssertFalse(controller.isOwnPlaybackActive(trackId: "sora-002"))
        controller.suspend()
        XCTAssertFalse(controller.isOwnPlaybackActive(trackId: "sora-001"))
    }
}

// MARK: - 偽物

private struct FakeSkyGazeError: Error {}

/// 試験が合図するまで終わらない待ち。合図は、頼まれた順に返す。
/// 取り消しにはわざと反応しない（取り消しに頼らず、古い待ちが捨てられることを見るため）
@MainActor
private final class ManualDelay {
    /// 頼まれた待ちの長さ（頼まれた順）
    private(set) var requested: [Duration] = []
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func hold(_ duration: Duration) async throws {
        await withCheckedContinuation {
            waiting.append($0)
            requested.append(duration)
        }
    }

    /// いちばん前の待ちを終わらせる
    func releaseNext(line: UInt = #line) {
        guard !waiting.isEmpty else {
            XCTFail("終わらせる待ちが無い", line: line)
            return
        }
        waiting.removeFirst().resume()
    }
}

/// 決めた曲を返す一覧の部品。ふだんはすぐ返し、`holds…` を true にすると、試験が合図するまで待たせる
@MainActor
private final class ManualSkyGazeCatalog: MusicCatalogServiceProtocol {
    /// ID から引ける曲（無い ID は nil＝取り下げ済み）
    var tracks: [String: MusicTrack] = [:]
    /// 曲を引くときに返す失敗（nil なら失敗しない）
    var lookUpError: Error?
    /// 音声を用意するときに返す失敗（nil なら失敗しない）
    var audioError: Error?
    /// true なら、曲を引く処理を `finishAllLookUps` まで待たせる
    var holdsLookUps = false
    /// true なら、音声の用意を `finishNextAudio` まで待たせる
    var holdsAudio = false
    /// 引かれた ID（引かれた順）
    private(set) var lookedUpIds: [String] = []
    /// 音声の用意を頼まれた ID（頼まれた順）
    private(set) var audioRequestedIds: [String] = []
    private var waitingLookUps: [CheckedContinuation<Void, Never>] = []
    private var waitingAudio: [CheckedContinuation<Void, Never>] = []

    static func url(of id: String) -> URL {
        URL(fileURLWithPath: "/music/\(id).m4a")
    }

    func track(id: String) async throws -> MusicTrack? {
        if holdsLookUps {
            // 記録と、待つ置き場に入れるのを、同じ区切りで行う（試験は記録を見てから合図するため）
            await withCheckedContinuation {
                waitingLookUps.append($0)
                lookedUpIds.append(id)
            }
        } else {
            lookedUpIds.append(id)
        }
        if let lookUpError { throw lookUpError }
        return tracks[id]
    }

    func localAudioURL(for track: MusicTrack) async throws -> URL {
        if holdsAudio {
            await withCheckedContinuation {
                waitingAudio.append($0)
                audioRequestedIds.append(track.id)
            }
        } else {
            audioRequestedIds.append(track.id)
        }
        if let audioError { throw audioError }
        return Self.url(of: track.id)
    }

    /// 待たせている「曲を引く」を全部返す
    func finishAllLookUps() {
        let finishing = waitingLookUps
        waitingLookUps = []
        finishing.forEach { $0.resume() }
    }

    /// 待たせている音声の用意のうち、いちばん前の分を返す
    func finishNextAudio(line: UInt = #line) {
        guard !waitingAudio.isEmpty else {
            XCTFail("返す音声の用意が無い", line: line)
            return
        }
        waitingAudio.removeFirst().resume()
    }

    func selectableTracks(matching _: Mood?) async throws -> [MusicTrack] {
        fatalError("この試験では使いません")
    }
}

/// 呼ばれた順番を覚えるだけの音声セッション
@MainActor
private final class RecordingAudioSession: AudioSessionControlling {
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

/// 音を出さず、繰り返しの指定を覚える再生の部品
@MainActor
private final class RecordingAudioPlayer: AudioPlaying {
    let url: URL
    private(set) var isPlaying = false
    /// 受け取った繰り返しの指定（まだ鳴らしていなければ nil）
    private(set) var loops: Bool?
    var onFinish: (() -> Void)?

    init(url: URL) {
        self.url = url
    }

    func play(loops: Bool) -> Bool {
        self.loops = loops
        isPlaying = true
        return true
    }

    func stop() {
        isPlaying = false
    }
}
