//
//  SkyGazeSoundButtonTests.swift
//  SoramoyouTests
//
//  「空を仰ぐ」の音のボタンの見た目と、曲名を引く範囲の決まり（どちらも純関数）を確かめる ⭐️（sky-gaze 7.3）
//
//  確かめること:
//  1. 見た目: 自分が鳴らしていない → 止まっている（この曲の失敗だけ失敗）／自分が鳴らしている → 鳴っている・用意中。
//     別の曲の状態は無視する
//  2. 読み上げの名前: 「音を出す」「音を止める」「曲 （曲名）」
//  3. 曲名を引く範囲: 今のページと前後 1 枚ずつ。曲なし・投稿でないページは飛ばし、同じ曲は 1 回だけ
//  4. 鳴らす合図を送ってよいか（これも純関数）: 画面に出ていて、覆われておらず、バックグラウンドでない間に起きたページの変化だけ送る。
//     配線（SkyGazeSoundWiring）がこの決まりを正しく使っているかは、ここでは見ない（SkyGazeSoundUITests が見る）
//  5. 合図は送らずに自分の曲だけ止めるか（これも純関数）: 前の状況を知らないまま鳴らしてよい状況になったときと、
//     合図を送れない状況（覆われているなど）でページが変わったときだけ止める。
//     配線がこの決まりを呼んでいるかを見る試験は無い（tasks.md の 7.3「見張りが無い所」）
//
//  期待の値は、ここに直接書く。通信・Firebase には触らず、音も出さない。
//

import FirebaseFirestore
@testable import Soramoyou
import XCTest

// 曲の再生の試験（MusicPlayerTests）と同じく、同じ名前の型と取り違えないようにアプリ側の型を指す
private typealias MusicPlayer = Soramoyou.MusicPlayer
private typealias MusicTrack = Soramoyou.MusicTrack

@MainActor
final class SkyGazeSoundButtonTests: XCTestCase {
    // MARK: - Helpers

    private func makeTrack(_ id: String) throws -> MusicTrack {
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

    /// 曲 sora-001 の見た目
    private func display(_ state: MusicPlayer.State, isOwn: Bool) throws -> PostMusicButtonModel.Display {
        try SkyGazeOverlaySound.display(for: makeTrack("sora-001"), playerState: state, isOwnPlaybackActive: isOwn)
    }

    // MARK: - 1. 見た目

    /// 自分が鳴らしていなければ「止まっている」。ほかの画面が同じ曲を鳴らしていても同じ
    func test自分が鳴らしていなければ止まっている見た目() throws {
        XCTAssertEqual(try display(.idle, isOwn: false), .stopped)
        XCTAssertEqual(try display(.playing(trackId: "sora-001"), isOwn: false), .stopped, "ほかの画面が鳴らしている同じ曲")
        XCTAssertEqual(try display(.loading(trackId: "sora-001"), isOwn: false), .stopped, "ほかの画面が用意している同じ曲")
    }

    /// この曲の失敗は「失敗」
    func testこの曲の失敗は失敗の見た目() throws {
        XCTAssertEqual(try display(.failed(trackId: "sora-001"), isOwn: false), .failed)
    }

    /// 自分が鳴らしていて、この曲が鳴っていれば「鳴っている」
    func test自分の曲が鳴っていれば鳴っている見た目() throws {
        XCTAssertEqual(try display(.playing(trackId: "sora-001"), isOwn: true), .playing)
    }

    /// 自分が鳴らしていて、まだ鳴っていなければ「用意中」（再生の部品にまだ頼んでいないときも）
    func test自分の曲の用意中と頼む前は用意中の見た目() throws {
        XCTAssertEqual(try display(.loading(trackId: "sora-001"), isOwn: true), .loading)
        XCTAssertEqual(try display(.idle, isOwn: true), .loading, "まだ頼んでいない")
    }

    /// 別の曲の状態は、この曲の見た目に出さない
    func test別の曲の状態は無視する() throws {
        XCTAssertEqual(try display(.playing(trackId: "sora-002"), isOwn: false), .stopped)
        XCTAssertEqual(try display(.failed(trackId: "sora-002"), isOwn: false), .stopped)
        XCTAssertEqual(try display(.playing(trackId: "sora-002"), isOwn: true), .loading)
        XCTAssertEqual(try display(.failed(trackId: "sora-002"), isOwn: true), .loading)
    }

    // MARK: - 2. 読み上げの名前

    func test読み上げの名前() {
        XCTAssertEqual(SkyGazeOverlaySound.buttonAccessibilityLabel(display: .stopped), "音を出す")
        XCTAssertEqual(SkyGazeOverlaySound.buttonAccessibilityLabel(display: .failed), "音を出す")
        XCTAssertEqual(SkyGazeOverlaySound.buttonAccessibilityLabel(display: .loading), "音を止める")
        XCTAssertEqual(SkyGazeOverlaySound.buttonAccessibilityLabel(display: .playing), "音を止める")
        XCTAssertEqual(SkyGazeOverlaySound.titleAccessibilityLabel(title: "あさやけ"), "曲 あさやけ")
    }

    // MARK: - 3. 曲名を引く範囲

    /// 投稿 a〜e に曲を付けた並び（c は曲なし・最後は 1 巡した印）
    private let pages: [SkyGazePage] = [.post("a"), .post("b"), .post("c"), .post("d"), .post("e"), .finished]
    private let trackIds = ["a": "sora-001", "b": "sora-002", "d": "sora-004", "e": "sora-004"]

    private func nearby(_ currentPage: SkyGazePage?) -> [String] {
        SkyGazeSoundPlan.nearbyTrackIds(pages: pages, currentPage: currentPage) { page in
            guard case let .post(id) = page else { return nil }
            return Post(id: id, userId: "user", images: [], musicTrackId: trackIds[id])
        }
    }

    /// 今のページと前後 1 枚だけ。2 枚先の曲は入らず、曲なしは飛ばして補わない
    func test前後1枚ずつの曲を引く() {
        XCTAssertEqual(nearby(.post("a")), ["sora-001", "sora-002"], "先頭（前が無い）")
        XCTAssertEqual(nearby(.post("b")), ["sora-001", "sora-002"], "次の曲なしを飛ばし、その先からは補わない")
        XCTAssertEqual(nearby(.post("c")), ["sora-002", "sora-004"], "今のページが曲なし")
    }

    /// 同じ曲は 1 回だけ・投稿でないページは飛ばす・今のページが無ければ空
    func test同じ曲は1回だけで無いページは空() {
        XCTAssertEqual(nearby(.post("e")), ["sora-004"], "隣と同じ曲・次は投稿でない")
        XCTAssertEqual(nearby(.finished), ["sora-004"], "末尾（次が無い）")
        XCTAssertEqual(nearby(nil), [])
        XCTAssertEqual(nearby(.post("無い")), [])
    }

    // MARK: - 4. 鳴らす合図を送ってよいか

    /// 画面の状況（何も書かなければ「出ていて、覆われておらず、バックグラウンドでもない」）
    private func situation(
        _ pageID: String,
        isVisible: Bool = true,
        isCovered: Bool = false,
        isBackground: Bool = false
    ) -> SkyGazeSoundGate.Situation {
        SkyGazeSoundGate.Situation(
            page: .post(pageID),
            isVisible: isVisible,
            isCovered: isCovered,
            isBackground: isBackground
        )
    }

    /// 前の状況から新しい状況へ変わったとき、合図を送るか
    private func signals(from old: SkyGazeSoundGate.Situation?, to new: SkyGazeSoundGate.Situation) -> Bool {
        SkyGazeSoundGate.shouldSignalSettle(from: old, to: new)
    }

    /// 出ていて覆われていない間にページが変わったら送る（戻る向き・投稿でないページへも）
    func test見えている間のページの変化は送る() {
        XCTAssertTrue(signals(from: situation("a"), to: situation("b")))
        XCTAssertTrue(signals(from: situation("b"), to: situation("a")), "前へ戻った")
        let finished = SkyGazeSoundGate.Situation(page: .finished, isVisible: true, isCovered: false, isBackground: false)
        XCTAssertTrue(signals(from: situation("a"), to: finished), "投稿でないページへ進んだ（前の曲を止めるために送る）")
    }

    /// ページが同じなら送らない（覆いが外れた・戻ってきただけのとき）
    func testページが同じなら送らない() {
        XCTAssertFalse(signals(from: situation("a"), to: situation("a")))
        XCTAssertFalse(signals(from: situation("a", isCovered: true), to: situation("a")), "覆いが外れただけ")
        XCTAssertFalse(signals(from: situation("a", isBackground: true), to: situation("a")), "アプリに戻っただけ")
        XCTAssertFalse(signals(from: situation("a", isVisible: false), to: situation("a")), "画面に出ただけ")
    }

    /// 全面の画面で覆われている間の変化は送らない（詳細の中でブロックして、後ろのページが移ったとき）
    func test覆われている間の変化は送らない() {
        XCTAssertFalse(signals(from: situation("a", isCovered: true), to: situation("b", isCovered: true)))
    }

    /// 覆いが外れるのと同時の変化は送らない（戻っただけで鳴り出さないため）
    func test覆いが外れるのと同時の変化は送らない() {
        XCTAssertFalse(signals(from: situation("a", isCovered: true), to: situation("b")))
    }

    /// 覆うのと同時の変化は送らない（全面の画面の後ろで鳴り出さないため）
    func test覆うのと同時の変化は送らない() {
        XCTAssertFalse(signals(from: situation("a"), to: situation("b", isCovered: true)))
    }

    /// バックグラウンドの間・戻るのと同時・移るのと同時の変化は送らない
    func testバックグラウンドの間と行き来と同時の変化は送らない() {
        XCTAssertFalse(signals(from: situation("a", isBackground: true), to: situation("b", isBackground: true)), "バックグラウンドの間")
        XCTAssertFalse(signals(from: situation("a", isBackground: true), to: situation("b")), "戻るのと同時")
        XCTAssertFalse(signals(from: situation("a"), to: situation("b", isBackground: true)), "移るのと同時")
    }

    /// 画面に出ていない間・出るのと同時・消えるのと同時の変化は送らない
    func test画面に出ていない間の変化は送らない() {
        XCTAssertFalse(signals(from: situation("a", isVisible: false), to: situation("b", isVisible: false)), "出ていない間")
        XCTAssertFalse(signals(from: situation("a", isVisible: false), to: situation("b")), "出るのと同時")
        XCTAssertFalse(signals(from: situation("a"), to: situation("b", isVisible: false)), "消えるのと同時")
    }

    /// 前の状況を知らなければ送らない（出た直後）
    func test前の状況が無ければ送らない() {
        XCTAssertFalse(signals(from: nil, to: situation("a")))
    }

    /// 通知センターなどを覗いた `.inactive` は、バックグラウンドに数えない。その間の変化は送る
    ///
    /// `.inactive` を `isBackground: false` にするのは配線の側。ここで見るのは、その値なら門が止めないことだけ
    func testバックグラウンドでない非アクティブの間の変化は送る() {
        let old = situation("a", isBackground: false)
        let new = situation("b", isBackground: false)
        XCTAssertTrue(new.canPlay)
        XCTAssertTrue(signals(from: old, to: new))
    }

    // MARK: - 5. 前の状況を知らないときに、自分の曲だけ止めるか

    /// 前の状況を知らないまま鳴らしてよい状況になったら、止める（裏から戻る → 音のボタン → 払う、で前の曲を残さないため）
    func test前の状況が無いまま鳴らしてよい状況になったら止める() {
        XCTAssertTrue(SkyGazeSoundGate.shouldStopOwnPlayback(from: nil, to: situation("a")))
    }

    /// 前の状況を知らなくても、鳴らしてはいけない状況なら、ここでは止めない（消えた・覆った・閉じたときの止める道が別にある）
    func test前の状況が無くても鳴らしてはいけない状況なら止めない() {
        XCTAssertFalse(SkyGazeSoundGate.shouldStopOwnPlayback(from: nil, to: situation("a", isVisible: false)), "画面に出ていない")
        XCTAssertFalse(SkyGazeSoundGate.shouldStopOwnPlayback(from: nil, to: situation("a", isCovered: true)), "覆われている")
        XCTAssertFalse(SkyGazeSoundGate.shouldStopOwnPlayback(from: nil, to: situation("a", isBackground: true)), "バックグラウンド")
    }

    /// 前の状況を知っていれば止めない（ページの変化は合図の側が扱い、戻っただけなら止める物が無い）
    func test前の状況があれば止めない() {
        XCTAssertFalse(SkyGazeSoundGate.shouldStopOwnPlayback(from: situation("a"), to: situation("b")), "見えている間の変化")
        XCTAssertFalse(SkyGazeSoundGate.shouldStopOwnPlayback(from: situation("a", isVisible: false), to: situation("a")), "画面に出ただけ")
    }

    /// 覆われたままページが変わったら止める（合図が送られないので、音のボタンで鳴らした前の曲を残さないため）。
    /// ページが同じなら止めない（音のボタンで鳴らした曲を切らないため）
    func test覆われたままページが変わったら止める() {
        let covered = situation("a", isCovered: true)
        XCTAssertTrue(SkyGazeSoundGate.shouldStopOwnPlayback(from: covered, to: situation("b", isCovered: true)), "覆われたまま払った")
        XCTAssertFalse(SkyGazeSoundGate.shouldStopOwnPlayback(from: covered, to: covered), "覆われたままで、ページは同じ")
        XCTAssertFalse(SkyGazeSoundGate.shouldStopOwnPlayback(from: covered, to: situation("a")), "覆いが外れただけ")
    }
}
