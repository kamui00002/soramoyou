//
//  OnboardingMusicPreviewTests.swift
//  SoramoyouTests
//
//  初回の案内の試し聴き（OnboardingMusicPreviewModel）を確かめる ⭐️
//  - 曲を読めたときだけボタンを出し、読むだけでは鳴らさないこと
//  - ページをめくる・案内を終えると止まり、音声を用意している途中でも後から鳴り出さないこと
//  - 計装 `onboarding_music_previewed` が「鳴らし始めるときだけ 1 回」送られること
//  一覧の部品・音声セッション・再生の部品を差し替えるので、音は出ず、通信もしない。
//  OnboardingView が実際に showPage / finish を呼ぶことは、ここでは見ていない（画面で確かめる）。
//

import FirebaseFirestore
@testable import Soramoyou
import XCTest

// 曲の再生の試験（MusicPlayerTests）と同じく、同じ名前の型と取り違えないようにアプリ側の型を指す
private typealias MusicPlayer = Soramoyou.MusicPlayer
private typealias MusicTrack = Soramoyou.MusicTrack

@MainActor
final class OnboardingMusicPreviewTests: XCTestCase {
    // MARK: - Setup

    private var catalog: FakePreviewCatalog!
    private var player: MusicPlayer!
    private var model: OnboardingMusicPreviewModel!
    /// 作られた再生の部品（作られた順）
    private var audioPlayers: [SilentPreviewPlayer] = []
    /// 送られた解析イベント（ボタンと再生の部品の両方から）
    private var events: [(name: String, parameters: [String: Any])] = []

    override func setUp() async throws {
        catalog = FakePreviewCatalog()
        audioPlayers = []
        events = []
        player = MusicPlayer(
            session: SilentPreviewSession(),
            makePlayer: { [unowned self] _ in
                let audioPlayer = SilentPreviewPlayer()
                audioPlayers.append(audioPlayer)
                return audioPlayer
            },
            notificationCenter: NotificationCenter(),
            // 試験の途中で失敗の表示が消えたり、時間切れが起きたりしないように長くする
            failureDuration: .seconds(60),
            loadTimeout: .seconds(60),
            logEvent: { [unowned self] in events.append(($0, $1)) }
        )
        model = OnboardingMusicPreviewModel(
            catalog: catalog,
            player: player,
            logEvent: { [unowned self] in events.append(($0, $1)) }
        )
    }

    private func makeTrack() throws -> MusicTrack {
        try MusicTrack(id: "sora-001", data: [
            "trackId": "sora-001",
            "title": "あさやけ",
            "mood": "calm",
            "durationSec": NSNumber(value: 30),
            "storagePath": "music/sora-001.m4a",
            "bytes": NSNumber(value: 8),
            "order": NSNumber(value: 0),
            "isActive": NSNumber(value: true),
            "addedAt": Timestamp(date: Date(timeIntervalSince1970: 1_780_000_000)),
        ])
    }

    /// 曲のあるページを開いて、ボタンが出たところまで進める
    private func openPreviewPage() async throws {
        let track = try makeTrack()
        catalog.track = track
        await model.showPage(previewTrackID: "sora-001")
        XCTAssertEqual(model.track, track, "前提: ボタンが出ている")
    }

    /// ボタンを押して、音声を用意している途中で止めておく。続きは `catalog.finishAudio()` で進める
    private func pressAndHoldAudio() async -> Task<Void, Never> {
        catalog.holdsAudio = true
        let press = Task { await model.toggle() }
        while !catalog.isAudioWaiting {
            await Task.yield()
        }
        XCTAssertEqual(player.state, .loading(trackId: "sora-001"), "前提: 用意している途中")
        return press
    }

    // MARK: - 出す・出さない

    /// ページを開くと曲の情報だけ読み、鳴らさず、音声も取らず、何も送らないこと
    func testOpeningPageLoadsTrackWithoutPlaying() async throws {
        XCTAssertNil(model.track, "開くまではボタンを出さない")

        try await openPreviewPage()

        XCTAssertEqual(catalog.lookedUpIds, ["sora-001"])
        XCTAssertEqual(catalog.audioRequestCount, 0)
        XCTAssertEqual(player.state, .idle)
        XCTAssertTrue(events.isEmpty)
    }

    /// 曲の無いページでは、曲の情報を読まないこと
    func testPageWithoutTrackDoesNotLoad() async {
        await model.showPage(previewTrackID: nil)

        XCTAssertNil(model.track)
        XCTAssertTrue(catalog.lookedUpIds.isEmpty)
    }

    /// 取り下げ済みの曲では、ボタンを出さず、何も送らないこと
    func testWithdrawnTrackShowsNoButton() async {
        await model.showPage(previewTrackID: "sora-001")

        XCTAssertNil(model.track)
        XCTAssertEqual(catalog.lookedUpIds, ["sora-001"], "読みに行ったうえで出さない")
        XCTAssertTrue(events.isEmpty)
    }

    /// 圏外などで読めなければボタンを出さず、次にそのページへ来たときに読み直すこと
    func testLookupFailureShowsNoButtonAndRetriesOnReturn() async throws {
        catalog.track = try makeTrack()
        catalog.lookupError = FakePreviewError()
        await model.showPage(previewTrackID: "sora-001")
        XCTAssertNil(model.track)

        catalog.lookupError = nil
        await model.showPage(previewTrackID: nil)
        await model.showPage(previewTrackID: "sora-001")

        XCTAssertNotNil(model.track)
    }

    /// 一度読めた曲は、ページを行き来しても読み直さないこと
    func testLoadedTrackIsNotLoadedAgain() async throws {
        try await openPreviewPage()

        await model.showPage(previewTrackID: nil)
        await model.showPage(previewTrackID: "sora-001")

        XCTAssertEqual(catalog.lookedUpIds, ["sora-001"])
        XCTAssertNotNil(model.track)
    }

    // MARK: - 押す

    /// 押すと 1 回だけ流れ（繰り返さない）、計装が曲の ID と曲名だけを付けて 1 回送られること
    func testPressPlaysOnceAndSendsEvent() async throws {
        try await openPreviewPage()

        await model.toggle()

        XCTAssertEqual(player.state, .playing(trackId: "sora-001"))
        XCTAssertEqual(audioPlayers.map(\.loops), [false])
        // 名前の並びを丸ごと比べるので、`music_track_previewed` が混ざっても赤になる
        XCTAssertEqual(events.map(\.name), ["onboarding_music_previewed"])
        XCTAssertEqual(events.first?.parameters as? [String: String], ["track_id": "sora-001", "track_title": "あさやけ"])
    }

    /// 鳴っている間にもう一度押すと止まり、計装は増えないこと
    func testPressAgainStopsWithoutSending() async throws {
        try await openPreviewPage()
        await model.toggle()

        await model.toggle()

        XCTAssertEqual(player.state, .idle)
        XCTAssertEqual(audioPlayers.map(\.isPlaying), [false])
        XCTAssertEqual(events.count, 1)
    }

    /// 音声を用意できなければ失敗になり、もう一度押せば鳴ること
    func testAudioFailureCanBeRetried() async throws {
        try await openPreviewPage()
        catalog.audioError = FakePreviewError()
        await model.toggle()
        XCTAssertEqual(player.state, .failed(trackId: "sora-001"))

        catalog.audioError = nil
        await model.toggle()

        XCTAssertEqual(player.state, .playing(trackId: "sora-001"))
    }

    // MARK: - ページをめくる・案内を終える

    /// 鳴っている間にページをめくると止まり、戻っても自動では鳴らないこと
    func testTurningPageStops() async throws {
        try await openPreviewPage()
        await model.toggle()
        XCTAssertEqual(player.state, .playing(trackId: "sora-001"), "前提: 鳴っている")

        await model.showPage(previewTrackID: nil)

        XCTAssertEqual(player.state, .idle)
        XCTAssertEqual(audioPlayers.map(\.isPlaying), [false])

        await model.showPage(previewTrackID: "sora-001")
        XCTAssertEqual(player.state, .idle, "戻っても、押すまで鳴らさない")
    }

    /// 音声を用意している途中にページをめくると、用意ができても鳴らないこと
    func testTurningPageWhileLoadingNeverPlays() async throws {
        try await openPreviewPage()
        let press = await pressAndHoldAudio()

        await model.showPage(previewTrackID: nil)
        catalog.finishAudio()
        await press.value

        XCTAssertEqual(player.state, .idle)
        XCTAssertTrue(audioPlayers.isEmpty)
    }

    /// めくった後に、まだ画面に残っているボタンを押されても、鳴らさず、何も送らないこと
    func testPressAfterTurningPageDoesNothing() async throws {
        try await openPreviewPage()
        await model.showPage(previewTrackID: nil)

        await model.toggle()

        XCTAssertEqual(player.state, .idle)
        XCTAssertEqual(catalog.audioRequestCount, 0)
        XCTAssertTrue(events.isEmpty)
    }

    /// 鳴っている間に案内を終える（スキップ・始める）と止まること
    func testFinishStops() async throws {
        try await openPreviewPage()
        await model.toggle()
        XCTAssertEqual(player.state, .playing(trackId: "sora-001"), "前提: 鳴っている")

        model.finish()

        XCTAssertEqual(player.state, .idle)
        XCTAssertEqual(audioPlayers.map(\.isPlaying), [false])
    }

    /// 案内を終えた後に、消えていく途中の画面に残ったボタンを押されても、鳴らさず、何も送らないこと
    func testPressAfterFinishDoesNothing() async throws {
        try await openPreviewPage()
        model.finish()

        await model.toggle()

        XCTAssertEqual(player.state, .idle)
        XCTAssertEqual(catalog.audioRequestCount, 0)
        XCTAssertTrue(events.isEmpty)
    }

    /// 音声を用意している途中に案内を終えると、用意ができても鳴らないこと
    func testFinishWhileLoadingNeverPlays() async throws {
        try await openPreviewPage()
        let press = await pressAndHoldAudio()

        model.finish()
        catalog.finishAudio()
        await press.value

        XCTAssertEqual(player.state, .idle)
        XCTAssertTrue(audioPlayers.isEmpty)
    }
}

// MARK: - 偽物

private struct FakePreviewError: Error {}

/// 決めた曲を返すだけの一覧の部品。音声はふだんすぐに用意できたことにする
@MainActor
private final class FakePreviewCatalog: MusicCatalogServiceProtocol {
    /// 引ける曲（nil は取り下げ済み）
    var track: MusicTrack?
    var lookupError: Error?
    var audioError: Error?
    /// true なら、音声の用意を `finishAudio` まで待たせる
    var holdsAudio = false
    private(set) var lookedUpIds: [String] = []
    private(set) var audioRequestCount = 0
    private var waitingAudio: CheckedContinuation<Void, Never>?

    var isAudioWaiting: Bool {
        waitingAudio != nil
    }

    func track(id: String) async throws -> MusicTrack? {
        lookedUpIds.append(id)
        if let lookupError { throw lookupError }
        return track
    }

    func localAudioURL(for track: MusicTrack) async throws -> URL {
        audioRequestCount += 1
        if let audioError { throw audioError }
        if holdsAudio {
            await withCheckedContinuation { waitingAudio = $0 }
        }
        return URL(fileURLWithPath: "/music/\(track.id).m4a")
    }

    /// 待たせている音声の用意を終わらせる
    func finishAudio() {
        waitingAudio?.resume()
        waitingAudio = nil
    }

    func selectableTracks(matching _: Mood?) async throws -> [MusicTrack] {
        fatalError("この試験では使いません")
    }
}

/// 何もしない音声セッション
@MainActor
private final class SilentPreviewSession: AudioSessionControlling {
    func activate() throws {}
    func deactivate() throws {}
}

/// 音を出さない再生の部品
@MainActor
private final class SilentPreviewPlayer: AudioPlaying {
    private(set) var isPlaying = false
    /// 繰り返すように頼まれたか（まだ鳴らしていなければ nil）
    private(set) var loops: Bool?
    var onFinish: (() -> Void)?

    func play(loops: Bool) -> Bool {
        self.loops = loops
        isPlaying = true
        return true
    }

    func stop() {
        isPlaying = false
    }
}
