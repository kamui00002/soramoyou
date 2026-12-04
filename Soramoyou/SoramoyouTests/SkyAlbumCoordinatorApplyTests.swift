//
//  SkyAlbumCoordinatorApplyTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの係の、追加の確定のテスト（Kiro sky-photo-auto-album タスク14.5 の前半）
//
//  - 係の台本（P 場面＝追加の確定）：偽物の写真ライブラリ（許可・読み取り・アルバムの口を兼ねる）・偽物の記録・
//    本物の出口（同じ偽物で組む）・本物のスキャン（P18 だけが走らせる）で場面を組み、係に流す。
//    見る項目は 7 つ：状態／記録／呼び出し／計測／名前（14.4 の台本と同じ）／返り値（確定の返り値の並び）／
//    ログの行（エラーの種類と件数の並び）。どの場面も 7 つ全部を見る
//  - 専用アルバムは場面ごとに偽物の写真ライブラリに作る（作った順に a01・a02。消えた場面は作ってから消す）
//  - 「選んだアルバムが resolve の前に消える」「準備と渡すの間に消える」「準備の直前に許可が下がる」は、
//    偽物の写真ライブラリのアルバムを ID で読む呼び出しの、決めた回の前に呼ぶ処理で作る（時間に頼らない）
//  - P18 は、新しい写真のスキャンの 1 枚目の取り出しの前の処理の中で確定し、確定が返るか 1 秒たったら放す（V21 と同じ形。
//    本物はすぐ返るので待たない。列に並べる作りは 1 秒に当たる）。確定の終わりはスキャンの後に待つ
//  - 期待は直に書く（係や規則と同じ計算で作らない）。記録の時刻は、係と出口が書く止まった時計（2000 秒）・スキャンの時計（1000 秒）・
//    見本の時刻（0 秒）で見分ける。書き込みの窓の印は、偽物の写真ライブラリの印（アルバムを作る・消す・加えるたびに 1 つ進む）を
//    場面ごとに手で数えた
//  - 陽性対照は SkyAlbumCoordinatorPositiveControlTests（壊した係は、そちらのファイルの中だけに置く）
//  - 本物と陽性対照のファイルで共有するもの（場面・流し手）だけを internal にし、名前を SkyAlbumCoordinatorApply で始める
//

import Foundation
@testable import Soramoyou
import XCTest

// MARK: - 場面の型

/// P 場面で見る項目（破れの文に出す名前）
enum SkyAlbumCoordinatorApplyItem: String, CaseIterable {
    case state = "状態"
    case record = "記録"
    case calls = "呼び出し"
    case events = "計測"
    case title = "名前"
    case returned = "返り値"
    case lines = "ログの行"
}

/// P 場面の 1 手
enum SkyAlbumCoordinatorApplyStep: Equatable {
    /// 確定する（apply）。返り値を覚える
    case apply([SkyPhotoID: SkyReviewChoice], SkyAlbumChoice?)
    /// 画面を開いたとき（refreshOnOpen）。返った Task の終わりを待つ
    case open
    /// 作り直しを確定した（recreateAlbum）。返り値は覚えない（14.4 の台本で見る）
    case recreate
    /// 加える口の失敗を決め直す（nil で外す）
    case setAddFailure(SkyPhotoKitFailure?)
    /// 新しい写真のスキャンを始め、1 枚目の取り出しの前の処理の中で確定する（確定が返るか 1 秒たったら放す）。
    /// スキャンの終わりを待ってから、確定の終わりを待って返り値を覚える
    case applyDuringScan([SkyPhotoID: SkyReviewChoice])
}

/// 専用アルバムのはじめの様子（偽物の写真ライブラリに、並べた順に作る）
enum SkyAlbumCoordinatorApplyAlbum: Equatable {
    /// この名前と中身で作る
    case present(title: String, members: Set<SkyPhotoID>)
    /// 決まった名前で作ってから、写真アプリで消した（ID は使ったので、次に作るアルバムは次の番号）
    case deleted
}

/// 偽物の写真ライブラリの、アルバムを ID で読む呼び出しの前にすること（決めた回の前に 1 回だけ）
enum SkyAlbumCoordinatorApplyCallAction: Equatable, Sendable {
    /// number 回目の読みの前に、読もうとしたアルバムを写真アプリで消す
    case deleteAlbumBeforeAlbumRead(number: Int)
    /// number 回目の読みの前に、許可をこの状態に下げる
    case lowerBeforeAlbumRead(SkyLibraryAuthorization, number: Int)
}

/// P 場面の期待
struct SkyAlbumCoordinatorApplyExpectation {
    let state: SkyAlbumFeatureState
    let record: SkyAlbumCoordinatorRecordTrace
    let calls: [FakeSkyLibraryCall]
    let events: [SkyAlbumEvent]
    /// 場面の後の albumTitle
    let title: String?
    /// 確定の返り値の並び
    let returned: [SkyApplyOutcome]
    /// ログの行の並び（既定は無し）
    var lines: [SkyAlbumCoordinatorLogLine] = []
}

/// P 場面
struct SkyAlbumCoordinatorApplyScene {
    /// 場面の番号（P1 など。陽性対照が赤のマスを書くときに使う）
    let code: String
    /// 場面の短い説明
    let title: String
    /// 全写真（読み書き）の許可のはじめの状態
    var authorization: SkyLibraryAuthorization = .authorized
    /// はじめの状態の行（既定は ON・初回スキャン済み・アルバムの ID は a01）
    var storeState: SkyAlbumStoreState = SkyAlbumCoordinatorOpenScript.onState
    /// はじめの写真の記録
    var records: [SkyPhotoRecord] = []
    /// 偽物の記録に決めておくエラー
    var errors = FakeSkyRecordStore.Errors()
    /// 写真ライブラリの写真（新しい順）
    var photos: [SkyPhotoID] = []
    /// 専用アルバムのはじめの様子（並べた順に a01・a02）
    var albums: [SkyAlbumCoordinatorApplyAlbum] = []
    /// 真なら、アルバムを作る口が createFailed(.other) で断る
    var createFails = false
    /// 加える口のはじめの失敗（nil なら断らない）
    var addFailure: SkyPhotoKitFailure?
    /// 真なら、加える・外すの直後の印だけを読めない（書いたものは残る）
    var historyUnavailableAfterWrite = false
    /// アルバムを ID で読む呼び出しの前にすること
    var callAction: SkyAlbumCoordinatorApplyCallAction?
    /// 係に流す手（順に）
    let steps: [SkyAlbumCoordinatorApplyStep]
    let expected: SkyAlbumCoordinatorApplyExpectation

    /// 破れの文に出す名前
    var label: String {
        "\(code) \(title)"
    }
}

/// P 場面を流した結果
struct SkyAlbumCoordinatorApplyOutcome {
    let state: SkyAlbumFeatureState
    let record: SkyAlbumCoordinatorRecordTrace
    let calls: [FakeSkyLibraryCall]
    let events: [SkyAlbumEvent]
    let title: String?
    let returned: [SkyApplyOutcome]
    let lines: [SkyAlbumCoordinatorLogLine]
}

/// アルバムを ID で読んだ回数を数える（呼び出しの前に呼ぶ処理から数える）
private final class SkyAlbumCoordinatorApplyCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    /// 1 つ進めて、進めた後の値を返す（1 から）
    func next() -> Int {
        lock.withLock { () -> Int in
            count += 1
            return count
        }
    }
}

/// 確定の Task と、その返り値を覚える（取り出しの前の処理から書く）
private final class SkyAlbumCoordinatorApplyTaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storedTask: Task<SkyApplyOutcome, Never>?
    private var storedValue: SkyApplyOutcome?

    func set(_ task: Task<SkyApplyOutcome, Never>) {
        lock.withLock { storedTask = task }
    }

    var task: Task<SkyApplyOutcome, Never>? {
        lock.withLock { storedTask }
    }

    func setValue(_ value: SkyApplyOutcome) {
        lock.withLock { storedValue = value }
    }

    var value: SkyApplyOutcome? {
        lock.withLock { storedValue }
    }
}

// MARK: - 台本

/// 係の追加の確定の台本（P 場面の表と流し手）
enum SkyAlbumCoordinatorApplyScript {
    private typealias Script = SkyAlbumCoordinatorScript
    private typealias OpenScript = SkyAlbumCoordinatorOpenScript
    private typealias ScanScript = SkyAlbumCoordinatorScanScript

    // MARK: 見本の値

    /// ON・基準は全写真・初回スキャン済み・アルバムの ID は a01 の状態の行（印・窓〔t1→t2・p05〕・自動追加の設定あり）
    static let onState = OpenScript.onState

    /// onState の OFF
    static let offState = OpenScript.offState

    /// onState からアルバムの ID を外したもの（初回スキャン済みだが、まだ追加を確定していない）
    static let noAlbumState = OpenScript.noAlbumState

    /// onState のアルバムの ID を a02 に差し替えたもの
    static let a02State = OpenScript.recreatedState

    /// 決まった名前（出口を組む名前）
    static let decidedTitle = OpenScript.decidedTitle

    /// 決まった名前と違う名前（同じ名前の一覧に出ないアルバム）
    static let otherTitle = OpenScript.renamedTitle

    /// 写真の識別子
    static func photo(_ number: Int) -> SkyPhotoID {
        SkyFixture.photo(number)
    }

    /// 写真の並び（番号の順）
    static func photos(_ numbers: Int...) -> [SkyPhotoID] {
        numbers.map(SkyFixture.photo)
    }

    /// 写真の集まり
    static func members(_ numbers: Int...) -> Set<SkyPhotoID> {
        Set(numbers.map(SkyFixture.photo))
    }

    /// 確認の画面の選択（写真の番号と選択）
    static func choices(_ pairs: (Int, SkyReviewChoice)...) -> [SkyPhotoID: SkyReviewChoice] {
        Dictionary(uniqueKeysWithValues: pairs.map { (SkyFixture.photo($0.0), $0.1) })
    }

    // MARK: 記録

    /// 関係なしの空（未決・見本の時刻。確認待ち）
    static func plain(_ number: Int) -> SkyPhotoRecord {
        SkyFixture.record(number, SkyFixture.judged(.sky))
    }

    /// 関係なしの保留（未決・見本の時刻。確認待ち）
    static func hold(_ number: Int) -> SkyPhotoRecord {
        SkyFixture.record(number, SkyFixture.judged(.hold))
    }

    /// 関係なしの非該当（見本の時刻）
    static func nonSky(_ number: Int) -> SkyPhotoRecord {
        SkyFixture.record(number, SkyFixture.judged(.nonSky))
    }

    /// 関係なしで外した空（見本の時刻。確認待ち）
    static func droppedSky(_ number: Int) -> SkyPhotoRecord {
        SkyFixture.record(number, SkyFixture.judged(.sky), reviewChoice: .dropped)
    }

    /// 手で加えた空（採った・見本の時刻）
    static func added(_ number: Int) -> SkyPhotoRecord {
        OpenScript.added(number)
    }

    /// 除外の空（外した・見本の時刻）
    static func excluded(_ number: Int) -> SkyPhotoRecord {
        OpenScript.excluded(number)
    }

    /// 確定で手の追加済みにした写真（関係と時刻だけを書き換えたもの。選択は渡したときのまま）
    static func addedNow(_ number: Int, _ verdict: SkyVerdict = .sky, choice: SkyReviewChoice = .undecided) -> SkyPhotoRecord {
        SkyFixture.record(
            number, SkyFixture.judged(verdict), membership: .added(automatically: false), reviewChoice: choice,
            updatedAt: Script.openClock
        )
    }

    /// 確定で除外にした外した空（係と出口の時刻）
    static func excludedNow(_ number: Int) -> SkyPhotoRecord {
        SkyFixture.record(number, SkyFixture.judged(.sky), membership: .excluded, reviewChoice: .dropped, updatedAt: Script.openClock)
    }

    /// 選択だけを書いた写真（関係なし・係の時刻）
    static func chosen(_ number: Int, _ verdict: SkyVerdict, _ choice: SkyReviewChoice) -> SkyPhotoRecord {
        SkyFixture.record(number, SkyFixture.judged(verdict), reviewChoice: choice, updatedAt: Script.openClock)
    }

    // MARK: 呼び出し

    /// アルバムを ID で読む呼び出し
    static func albumCall(_ number: Int) -> FakeSkyLibraryCall {
        .album(SkyFixture.album(number))
    }

    /// 決まった名前でアルバムを探す呼び出し
    static let titledCall = FakeSkyLibraryCall.albums(titled: SkyAlbumCoordinatorScript.albumTitle)

    /// 決まった名前でアルバムを作る呼び出し
    static let createCall = FakeSkyLibraryCall.createAlbum(titled: SkyAlbumCoordinatorScript.albumTitle)

    /// 今もある写真を読む呼び出し（渡した写真の集まり）
    static func existingCall(_ numbers: Int...) -> FakeSkyLibraryCall {
        .existingIDs(Set(numbers.map(SkyFixture.photo)))
    }

    /// 加える呼び出し（渡した並びのまま）
    static func addCall(_ numbers: [Int], to album: Int) -> FakeSkyLibraryCall {
        .add(numbers.map(SkyFixture.photo), to: SkyFixture.album(album))
    }

    // MARK: 状態の行・件数・返り値

    /// 偽物の写真ライブラリの印（番号から作る。偽物と同じ形）
    static func token(_ number: Int) -> SkyChangeToken {
        SkyChangeToken(archived: Data("t\(number)".utf8))
    }

    /// 書き込みの窓（直前の印・直後の印・加えた写真）
    static func window(_ before: Int, _ after: Int, _ numbers: Int...) -> SkySelfWriteWindow {
        SkySelfWriteWindow(before: token(before), after: token(after), ids: Set(numbers.map(SkyFixture.photo)))
    }

    /// 状態の行に、書き込みの窓を後ろに足したもの
    static func appending(_ state: SkyAlbumStoreState, _ windows: SkySelfWriteWindow...) -> SkyAlbumStoreState {
        var changed = state
        changed.pendingSelfWrites.append(contentsOf: windows)
        return changed
    }

    /// 件数（書かない数は 0）
    static func counts(
        sky: Int = 0, hold: Int = 0, nonSky: Int = 0, awaitingReview: Int = 0, added: Int = 0, excluded: Int = 0
    ) -> SkyRecordCounts {
        SkyAlbumCoordinatorTables.counts(
            sky: sky, hold: hold, nonSky: nonSky, awaitingReview: awaitingReview, added: added, excluded: excluded
        )
    }

    /// 記録の様子の期待（状態の行は既定で onState のまま）
    static func trace(
        _ writtenStates: [SkyAlbumStoreState?], attempts: Int, state: SkyAlbumStoreState = onState, records: [SkyPhotoRecord]
    ) -> SkyAlbumCoordinatorRecordTrace {
        Script.trace(writtenStates, attempts: attempts, state: state, records: records)
    }

    /// 同じ名前の一覧の 1 つ（決まった名前）
    static func summary(_ album: Int, count: Int) -> SkyAlbumSummary {
        SkyAlbumSummary(id: SkyFixture.album(album), title: decidedTitle, photoCount: count)
    }

    /// 渡した結果の返り値
    static func delivered(_ numbers: [Int], already: [Int] = [], failure: SkyAlbumError? = nil) -> SkyApplyOutcome {
        .applied(
            SkyDeliveryResult(
                delivered: Set(numbers.map(SkyFixture.photo)), alreadyPresent: Set(already.map(SkyFixture.photo)), failure: failure
            )
        )
    }

    /// 確定の計測
    static func applied(_ added: Int, _ excluded: Int, _ adoptedHold: Int, _ album: SkyAlbumAction) -> SkyAlbumEvent {
        .applied(addedCount: added, excludedCount: excluded, adoptedHoldCount: adoptedHold, album: album)
    }

    /// ログの行
    static func line(_ error: SkyAlbumError, _ count: Int) -> SkyAlbumCoordinatorLogLine {
        SkyAlbumCoordinatorLogLine(error: error, count: count)
    }

    /// 記録のエラー
    static func errors(loadState: SkyAlbumError? = nil, records: SkyAlbumError? = nil, commit: SkyAlbumError? = nil) -> FakeSkyRecordStore.Errors {
        var errors = FakeSkyRecordStore.Errors()
        errors.loadState = loadState
        errors.records = records
        errors.commit = commit
        return errors
    }

    // MARK: 場面

    /// 渡す場面（P1〜P10：アルバムが決まって渡す）
    static let deliverScenes: [SkyAlbumCoordinatorApplyScene] = [
        // P1 初めての確定で作る：p02 を外し・保留 p03 を採り・保留 p04 は採らない。選択を先に 1 回で書き（状態なし）、
        //   作ったアルバム a01 の ID を書き、p01・p03 を記録の並びで加えて、結果と除外 p02 と窓（t1→t2）を 1 回で書く。
        //   excluded_count は外した空 1＋採らなかった保留 1＝2・採った保留 1・作った
        SkyAlbumCoordinatorApplyScene(
            code: "P1", title: "初めての確定で作る",
            storeState: noAlbumState, records: [plain(1), plain(2), hold(3), hold(4)], photos: photos(1, 2, 3, 4),
            steps: [.apply(choices((2, .dropped), (3, .adopted)), nil)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 2, hold: 2, awaitingReview: 1, added: 2, excluded: 1)),
                record: trace(
                    [nil, onState, appending(onState, window(1, 2, 1, 3))], attempts: 3,
                    state: appending(onState, window(1, 2, 1, 3)),
                    records: [addedNow(1), excludedNow(2), addedNow(3, .hold, choice: .adopted), hold(4)]
                ),
                calls: [titledCall, createCall, albumCall(1), existingCall(1, 3), addCall([1, 3], to: 1)],
                events: [applied(2, 2, 1, .created)], title: decidedTitle, returned: [delivered([1, 3])]
            )
        ),
        // P2 記録のアルバム a01 を使い回す：準備と渡すで a01 を 2 回読む。使い回した
        SkyAlbumCoordinatorApplyScene(
            code: "P2", title: "記録のアルバムを使い回す",
            records: [plain(1), added(5)], photos: photos(1, 5), albums: [.present(title: decidedTitle, members: members(5))],
            steps: [.apply([:], nil)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 2, added: 2)),
                record: trace(
                    [appending(onState, window(1, 2, 1))], attempts: 1, state: appending(onState, window(1, 2, 1)),
                    records: [addedNow(1), added(5)]
                ),
                calls: [albumCall(1), albumCall(1), existingCall(1), addCall([1], to: 1)],
                events: [applied(1, 0, 0, .reused)], title: decidedTitle, returned: [delivered([1])]
            )
        ),
        // P3 同じ名前のアルバム a01 があるのに「新しく作る」を選んだ：a02 を作って ID を書き、a02 へ渡す。作った
        SkyAlbumCoordinatorApplyScene(
            code: "P3", title: "同じ名前があるのに新しく作る",
            storeState: noAlbumState, records: [plain(1)], photos: photos(1, 5),
            albums: [.present(title: decidedTitle, members: members(5))],
            steps: [.apply([:], .createNew)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 1, added: 1)),
                record: trace(
                    [a02State, appending(a02State, window(2, 3, 1))], attempts: 2, state: appending(a02State, window(2, 3, 1)),
                    records: [addedNow(1)]
                ),
                calls: [titledCall, createCall, albumCall(2), existingCall(1), addCall([1], to: 2)],
                events: [applied(1, 0, 0, .created)], title: decidedTitle, returned: [delivered([1])]
            )
        ),
        // P4 選択（使う a05）が付いているが、同じ名前のアルバムが無い（準備は needsCreation）：選択によらず作る（8.1）
        SkyAlbumCoordinatorApplyScene(
            code: "P4", title: "選択付きで同じ名前が無い",
            storeState: noAlbumState, records: [plain(1)], photos: photos(1),
            steps: [.apply([:], .use(SkyFixture.album(5)))],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 1, added: 1)),
                record: trace(
                    [onState, appending(onState, window(1, 2, 1))], attempts: 2, state: appending(onState, window(1, 2, 1)),
                    records: [addedNow(1)]
                ),
                calls: [titledCall, createCall, albumCall(1), existingCall(1), addCall([1], to: 1)],
                events: [applied(1, 0, 0, .created)], title: decidedTitle, returned: [delivered([1])]
            )
        ),
        // P5 消えたと分かった後に作り直し（a02）、確定する：作り直しの後の最初の確定は「作った」、次の確定（保留 p03 を採る）は
        //   「使い回した」。作り直しで p01 は確認待ちに戻り（未決）、1 回目で加わる。1 回目の excluded_count は採らなかった保留 p03 の 1
        SkyAlbumCoordinatorApplyScene(
            code: "P5", title: "作り直しの後の確定",
            records: [added(1), hold(3)], photos: photos(1, 3), albums: [.deleted],
            steps: [.open, .recreate, .apply([:], nil), .apply(choices((3, .adopted)), nil)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 1, hold: 1, added: 2)),
                record: trace(
                    [a02State, appending(a02State, window(3, 4, 1)), nil, appending(a02State, window(3, 4, 1), window(4, 5, 3))],
                    attempts: 4, state: appending(a02State, window(3, 4, 1), window(4, 5, 3)),
                    records: [addedNow(1), addedNow(3, .hold, choice: .adopted)]
                ),
                calls: [
                    albumCall(1), albumCall(1), existingCall(1), createCall,
                    albumCall(2), albumCall(2), existingCall(1), addCall([1], to: 2),
                    albumCall(2), albumCall(2), existingCall(3), addCall([3], to: 2),
                ],
                events: [applied(1, 1, 0, .created), applied(1, 0, 1, .reused)], title: decidedTitle,
                returned: [delivered([1]), delivered([3])]
            )
        ),
        // P6 初めての確定で a01 を作れたが、加える口が断った：applied は送らず error(add_failed)・ログの行は加わらなかった 1 枚。
        //   断るのをやめてやり直すと、作ったアルバムへの最初の送れた確定なので「作った」
        SkyAlbumCoordinatorApplyScene(
            code: "P6", title: "作れた後に渡すのが失敗してやり直す",
            storeState: noAlbumState, records: [plain(1)], photos: photos(1), addFailure: .other,
            steps: [.apply([:], nil), .setAddFailure(nil), .apply([:], nil)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 1, added: 1)),
                record: trace(
                    [onState, appending(onState, window(1, 2, 1))], attempts: 2, state: appending(onState, window(1, 2, 1)),
                    records: [addedNow(1)]
                ),
                calls: [
                    titledCall, createCall, albumCall(1), existingCall(1), addCall([1], to: 1),
                    albumCall(1), albumCall(1), existingCall(1), addCall([1], to: 1),
                ],
                events: [.error(.addFailed), applied(1, 0, 0, .created)], title: decidedTitle,
                returned: [delivered([], failure: .addFailed(.other)), delivered([1])],
                lines: [line(.addFailed(.other), 1)]
            )
        ),
        // P7 外した空だけ（p01 を外す）：アルバムを読まず作らず、選択と除外を書く。applied は送らない（問5）
        SkyAlbumCoordinatorApplyScene(
            code: "P7", title: "外した空だけ",
            records: [plain(1), added(5)], photos: photos(1, 5), albums: [.present(title: decidedTitle, members: members(5))],
            steps: [.apply(choices((1, .dropped)), nil)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 2, added: 1, excluded: 1)),
                record: trace([nil, nil], attempts: 2, records: [excludedNow(1), added(5)]),
                calls: [], events: [], title: nil, returned: [delivered([])]
            )
        ),
        // P8 p01 はもうアルバムに入っていた：p01 を飛ばして p02 だけ加え、両方を追加済みにする。added_count は今回加わった 1
        SkyAlbumCoordinatorApplyScene(
            code: "P8", title: "もう入っていた写真",
            records: [plain(1), plain(2)], photos: photos(1, 2), albums: [.present(title: decidedTitle, members: members(1))],
            steps: [.apply([:], nil)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 2, added: 2)),
                record: trace(
                    [appending(onState, window(1, 2, 2))], attempts: 1, state: appending(onState, window(1, 2, 2)),
                    records: [addedNow(1), addedNow(2)]
                ),
                calls: [albumCall(1), albumCall(1), existingCall(2), addCall([2], to: 1)],
                events: [applied(1, 0, 0, .reused)], title: decidedTitle, returned: [delivered([2], already: [1])]
            )
        ),
        // P9 引数の選択が記録の選択を上書きする（記録で外した p01 を未決にして加える）。候補でない写真
        //   （非該当 p02・追加済み p03・除外 p04・記録の無い p09）の選択は捨てる（書かない・加えない）
        SkyAlbumCoordinatorApplyScene(
            code: "P9", title: "選択の上書きと、候補でない写真の選択",
            records: [droppedSky(1), nonSky(2), added(3), excluded(4)], photos: photos(1, 2, 3, 4),
            albums: [.present(title: decidedTitle, members: members(3))],
            steps: [.apply(choices((1, .undecided), (2, .adopted), (3, .dropped), (4, .adopted), (9, .adopted)), nil)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 3, nonSky: 1, added: 2, excluded: 1)),
                record: trace(
                    [nil, appending(onState, window(1, 2, 1))], attempts: 2, state: appending(onState, window(1, 2, 1)),
                    records: [addedNow(1), nonSky(2), added(3), excluded(4)]
                ),
                calls: [albumCall(1), albumCall(1), existingCall(1), addCall([1], to: 1)],
                events: [applied(1, 0, 0, .reused)], title: decidedTitle, returned: [delivered([1])]
            )
        ),
        // P10 記録にアルバムの ID があるとき、選択（新しく作る）は見ない：作らず a01 を使い回す
        SkyAlbumCoordinatorApplyScene(
            code: "P10", title: "記録のアルバムがあれば選択を見ない",
            records: [plain(1)], photos: photos(1), albums: [.present(title: decidedTitle, members: [])],
            steps: [.apply([:], .createNew)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 1, added: 1)),
                record: trace(
                    [appending(onState, window(1, 2, 1))], attempts: 1, state: appending(onState, window(1, 2, 1)),
                    records: [addedNow(1)]
                ),
                calls: [albumCall(1), albumCall(1), existingCall(1), addCall([1], to: 1)],
                events: [applied(1, 0, 0, .reused)], title: decidedTitle, returned: [delivered([1])]
            )
        ),
    ]

    /// 同じ名前のアルバムから選ぶ場面（P11〜P14）
    static let choiceScenes: [SkyAlbumCoordinatorApplyScene] = [
        // P11 記録に ID が無く、同じ名前のアルバム a01 がある・選択なし：作らず一覧を返す（送らない）。選択（p02 を外す）は先に書く
        SkyAlbumCoordinatorApplyScene(
            code: "P11", title: "同じ名前があって選択なし",
            storeState: noAlbumState, records: [plain(1), plain(2)], photos: photos(1, 2, 5),
            albums: [.present(title: decidedTitle, members: members(5))],
            steps: [.apply(choices((2, .dropped)), nil)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 2, awaitingReview: 2)),
                record: trace([nil], attempts: 1, state: noAlbumState, records: [plain(1), chosen(2, .sky, .dropped)]),
                calls: [titledCall], events: [], title: nil, returned: [.needsAlbumChoice([summary(1, count: 1)])]
            )
        ),
        // P12 P11 の後に一覧の a01 を「使う」で呼び直す：準備を読み直し、a01 の ID を書いて渡す。使い回した。
        //   2 回目の選択は空でも、1 回目に書いた p02 の外したが効く（excluded_count 1）
        SkyAlbumCoordinatorApplyScene(
            code: "P12", title: "一覧のアルバムを使う",
            storeState: noAlbumState, records: [plain(1), plain(2)], photos: photos(1, 2, 5),
            albums: [.present(title: decidedTitle, members: members(5))],
            steps: [.apply(choices((2, .dropped)), nil), .apply([:], .use(SkyFixture.album(1)))],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 2, added: 1, excluded: 1)),
                record: trace(
                    [nil, onState, appending(onState, window(1, 2, 1))], attempts: 3, state: appending(onState, window(1, 2, 1)),
                    records: [addedNow(1), excludedNow(2)]
                ),
                calls: [titledCall, titledCall, albumCall(1), albumCall(1), existingCall(1), addCall([1], to: 1)],
                events: [applied(1, 1, 0, .reused)], title: decidedTitle,
                returned: [.needsAlbumChoice([summary(1, count: 1)]), delivered([1])]
            )
        ),
        // P13 一覧に無い a02（違う名前のアルバム）を「使う」で呼んだ：使わず、読み直した一覧を返す（送らない）
        SkyAlbumCoordinatorApplyScene(
            code: "P13", title: "一覧に無いアルバムを使う",
            storeState: noAlbumState, records: [plain(1)], photos: photos(1, 5),
            albums: [.present(title: decidedTitle, members: members(5)), .present(title: otherTitle, members: [])],
            steps: [.apply([:], .use(SkyFixture.album(2)))],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 1, awaitingReview: 1)),
                record: trace([], attempts: 0, state: noAlbumState, records: [plain(1)]),
                calls: [titledCall], events: [], title: nil, returned: [.needsAlbumChoice([summary(1, count: 1)])]
            )
        ),
        // P14 一覧の a01 を「使う」で呼んだが、出口が a01 を読む直前に写真アプリで消された：送らず、消えた覚えも立てない
        //   （記録のアルバムではない・準備を読み直す合図）。表示は idle のまま
        SkyAlbumCoordinatorApplyScene(
            code: "P14", title: "選んだアルバムが使う前に消える",
            storeState: noAlbumState, records: [plain(1)], photos: photos(1, 5),
            albums: [.present(title: decidedTitle, members: members(5))],
            callAction: .deleteAlbumBeforeAlbumRead(number: 1),
            steps: [.apply([:], .use(SkyFixture.album(1)))],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 1, awaitingReview: 1)),
                record: trace([], attempts: 0, state: noAlbumState, records: [plain(1)]),
                calls: [titledCall, albumCall(1)], events: [], title: nil, returned: [.notApplied(.albumMissing)]
            )
        ),
    ]

    /// 止まる・渡さない場面（P15〜P28）
    static let stopScenes: [SkyAlbumCoordinatorApplyScene] = [
        // P15 準備で読めた a01 が、渡す段で読む直前に消された：除外 p02 は書く。消えた覚えを立てて albumMissing・名前は nil。
        //   applied は送らず error(album_missing)・ログの行は加わらなかった 1 枚
        SkyAlbumCoordinatorApplyScene(
            code: "P15", title: "準備と渡すの間に消える",
            records: [plain(1), plain(2), added(5)], photos: photos(1, 2, 5),
            albums: [.present(title: decidedTitle, members: members(5))],
            callAction: .deleteAlbumBeforeAlbumRead(number: 2),
            steps: [.apply(choices((2, .dropped)), nil)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .albumMissing(counts(sky: 3, awaitingReview: 1, added: 1, excluded: 1)),
                record: trace([nil, nil], attempts: 2, records: [plain(1), excludedNow(2), added(5)]),
                calls: [albumCall(1), albumCall(1)], events: [.error(.albumMissing)], title: nil,
                returned: [delivered([], failure: .albumMissing)], lines: [line(.albumMissing, 1)]
            )
        ),
        // P16 記録のアルバム a01 が消えていた（準備が missing）：作らず、覚えて albumMissing。error(album_missing)
        //   （消えたことは追加の失敗で数える・12/04 の利用者の決定）
        SkyAlbumCoordinatorApplyScene(
            code: "P16", title: "アルバムが消えていた",
            records: [plain(1)], photos: photos(1), albums: [.deleted],
            steps: [.apply([:], nil)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .albumMissing(counts(sky: 1, awaitingReview: 1)),
                record: trace([], attempts: 0, records: [plain(1)]),
                calls: [albumCall(1)], events: [.error(.albumMissing)], title: nil,
                returned: [.notApplied(.albumMissing)], lines: [line(.albumMissing, 1)]
            )
        ),
        // P17 確定する写真が無い（保留 p01 は採らない・非該当 p02 は候補でない）：何も書かず・呼ばず・送らない
        SkyAlbumCoordinatorApplyScene(
            code: "P17", title: "確定する写真が無い",
            records: [hold(1), nonSky(2)], photos: photos(1, 2), albums: [.present(title: decidedTitle, members: [])],
            steps: [.apply(choices((2, .adopted)), nil)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(hold: 1, nonSky: 1, awaitingReview: 1)),
                record: trace([], attempts: 0, records: [hold(1), nonSky(2)]),
                calls: [], events: [], title: nil, returned: [.notApplied(nil)]
            )
        ),
        // P18 新しい写真のスキャン中に確定：列に並べずにすぐ notApplied(nil)。スキャンは最後まで走り、確定は何もしない
        SkyAlbumCoordinatorApplyScene(
            code: "P18", title: "スキャン中に確定",
            photos: photos(1, 2), albums: [.present(title: decidedTitle, members: [])],
            steps: [.applyDuringScan([:])],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 2, awaitingReview: 2)),
                record: trace([nil], attempts: 1, records: [ScanScript.judged(1, .sky), ScanScript.judged(2, .sky)]),
                calls: [ScanScript.scanTargetsCall, ScanScript.fetch(1), ScanScript.fetch(2)],
                events: [
                    .scanStarted(kind: .newPhotos, totalCount: 2),
                    ScanScript.finished(.newPhotos, .completed, sky: 2, ms: ScanScript.ms(100)),
                ],
                title: nil, returned: [.notApplied(nil)]
            )
        ),
        // P19 OFF：何も書かず（選択も）・呼ばず・送らない。off・notApplied(nil)
        SkyAlbumCoordinatorApplyScene(
            code: "P19", title: "OFF",
            storeState: offState, records: [plain(1)], photos: photos(1), albums: [.present(title: decidedTitle, members: [])],
            steps: [.apply(choices((1, .dropped)), nil)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .off, record: trace([], attempts: 0, state: offState, records: [plain(1)]),
                calls: [], events: [], title: nil, returned: [.notApplied(nil)]
            )
        ),
        // P20 ON・限定（始める前から許可が無い）：書かず・呼ばず・送らない。needsPermission・返り値は許可の不足
        SkyAlbumCoordinatorApplyScene(
            code: "P20", title: "限定のときに確定",
            authorization: .limited, records: [plain(1)], photos: photos(1),
            albums: [.present(title: decidedTitle, members: [])],
            steps: [.apply(choices((1, .dropped)), nil)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .needsPermission(.limited), record: trace([], attempts: 0, records: [plain(1)]),
                calls: [], events: [], title: nil, returned: [.notApplied(.permissionInsufficient(.limited))]
            )
        ),
        // P21 状態の行が読めない：storeUnavailable・error(store_unreadable)・ログの行は 0 件（写真に関係しない）
        SkyAlbumCoordinatorApplyScene(
            code: "P21", title: "状態の行が読めない",
            records: [plain(1)], errors: errors(loadState: .storeUnreadable), photos: photos(1),
            albums: [.present(title: decidedTitle, members: [])],
            steps: [.apply(choices((1, .dropped)), nil)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .storeUnavailable(.storeUnreadable), record: trace([], attempts: 0, records: [plain(1)]),
                calls: [], events: [.error(.storeUnreadable)], title: nil, returned: [.notApplied(.storeUnreadable)],
                lines: [line(.storeUnreadable, 0)]
            )
        ),
        // P22 記録が読めない：storeUnavailable・error(store_unreadable)・ログの行は 0 件
        SkyAlbumCoordinatorApplyScene(
            code: "P22", title: "記録が読めない",
            records: [plain(1)], errors: errors(records: .storeUnreadable), photos: photos(1),
            albums: [.present(title: decidedTitle, members: [])],
            steps: [.apply(choices((1, .dropped)), nil)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .storeUnavailable(.storeUnreadable), record: trace([], attempts: 0, records: [plain(1)]),
                calls: [], events: [.error(.storeUnreadable)], title: nil, returned: [.notApplied(.storeUnreadable)],
                lines: [line(.storeUnreadable, 0)]
            )
        ),
        // P23 選択の保存に失敗：渡さない。storeUnavailable(保存の失敗)・error(unknown)・ログの行は 0 件
        SkyAlbumCoordinatorApplyScene(
            code: "P23", title: "選択の保存の失敗",
            records: [plain(1), plain(2)], errors: errors(commit: .saveFailed), photos: photos(1, 2),
            albums: [.present(title: decidedTitle, members: [])],
            steps: [.apply(choices((2, .dropped)), nil)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .storeUnavailable(.saveFailed), record: trace([], attempts: 1, records: [plain(1), plain(2)]),
                calls: [], events: [.error(.unknown)], title: nil, returned: [.notApplied(.saveFailed)],
                lines: [line(.saveFailed, 0)]
            )
        ),
        // P24 加える口が断った：選択と除外 p02 は書く（失敗した回も除外を残す）。記録は無事なので表示は idle（storeUnavailable にしない）。
        //   applied は送らず error(add_failed)・ログの行は加わらなかった 1 枚
        SkyAlbumCoordinatorApplyScene(
            code: "P24", title: "加える口の失敗",
            records: [plain(1), plain(2)], photos: photos(1, 2), albums: [.present(title: decidedTitle, members: [])],
            addFailure: .other,
            steps: [.apply(choices((2, .dropped)), nil)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 2, awaitingReview: 1, excluded: 1)),
                record: trace([nil, nil], attempts: 2, records: [plain(1), excludedNow(2)]),
                calls: [albumCall(1), albumCall(1), existingCall(1), addCall([1], to: 1)],
                events: [.error(.addFailed)], title: decidedTitle, returned: [delivered([], failure: .addFailed(.other))],
                lines: [line(.addFailed(.other), 1)]
            )
        ),
        // P25 準備がアルバムを読む直前に許可を限定に下げる：消えたにしない。needsPermission・error(permission_changed)
        SkyAlbumCoordinatorApplyScene(
            code: "P25", title: "準備の直前に許可が下がる",
            records: [plain(1)], photos: photos(1), albums: [.present(title: decidedTitle, members: [])],
            callAction: .lowerBeforeAlbumRead(.limited, number: 1),
            steps: [.apply([:], nil)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .needsPermission(.limited), record: trace([], attempts: 0, records: [plain(1)]),
                calls: [albumCall(1)], events: [.error(.permissionChanged)], title: nil,
                returned: [.notApplied(.permissionInsufficient(.limited))], lines: [line(.permissionInsufficient(.limited), 1)]
            )
        ),
        // P26 作る口が断った：記録は無事なので idle・error(add_failed)・返り値は作る口の失敗
        SkyAlbumCoordinatorApplyScene(
            code: "P26", title: "作る口の失敗",
            storeState: noAlbumState, records: [plain(1)], photos: photos(1), createFails: true,
            steps: [.apply([:], nil)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 1, awaitingReview: 1)),
                record: trace([], attempts: 0, state: noAlbumState, records: [plain(1)]),
                calls: [titledCall, createCall], events: [.error(.addFailed)], title: nil,
                returned: [.notApplied(.createFailed(.other))], lines: [line(.createFailed(.other), 1)]
            )
        ),
        // P27 作れたが ID を書けない：作ったアルバムは残る（出口の限り）。storeUnavailable(保存の失敗)・error(unknown)
        SkyAlbumCoordinatorApplyScene(
            code: "P27", title: "作れたが ID を書けない",
            storeState: noAlbumState, records: [plain(1)], errors: errors(commit: .saveFailed), photos: photos(1),
            steps: [.apply([:], nil)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .storeUnavailable(.saveFailed),
                record: trace([], attempts: 1, state: noAlbumState, records: [plain(1)]),
                calls: [titledCall, createCall], events: [.error(.unknown)], title: nil,
                returned: [.notApplied(.saveFailed)], lines: [line(.saveFailed, 1)]
            )
        ),
        // P28 加えた直後の印が読めない：中身を読み直して入っていた p01 を追加済みにする（窓は無い）。写真は入ったが、
        //   失敗のある回なので applied は送らず error(unknown)（問6 の限り）・ログの行は 0 件（加わらなかった写真は無い）
        SkyAlbumCoordinatorApplyScene(
            code: "P28", title: "加えた直後の印が読めない",
            records: [plain(1)], photos: photos(1), albums: [.present(title: decidedTitle, members: [])],
            historyUnavailableAfterWrite: true,
            steps: [.apply([:], nil)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 1, added: 1)), record: trace([nil], attempts: 1, records: [addedNow(1)]),
                calls: [albumCall(1), albumCall(1), existingCall(1), addCall([1], to: 1), albumCall(1)],
                events: [.error(.unknown)], title: decidedTitle, returned: [delivered([1], failure: .historyUnavailable)],
                lines: [line(.historyUnavailable, 0)]
            )
        ),
    ]

    /// 全部の場面（番号の順）
    static var allScenes: [SkyAlbumCoordinatorApplyScene] {
        (deliverScenes + choiceScenes + stopScenes).sorted { order($0.code) < order($1.code) }
    }

    /// 場面の並びの鍵（番号の数の部分。P12 → 12）
    private static func order(_ code: String) -> Int {
        Int(code.dropFirst()) ?? 0
    }

    // MARK: 流し手

    /// 場面を順に係へ流し、期待と違った項目の破れを、場面の順・項目の順に返す（空なら守れている）
    @MainActor
    static func problems(_ scenes: [SkyAlbumCoordinatorApplyScene], _ make: SkyAlbumCoordinatorFactory) async -> [String] {
        var found: [String] = []
        for scene in scenes {
            let outcome = await run(scene, make)
            let expected = scene.expected
            if outcome.state != expected.state {
                found.append(line(scene, .state))
            }
            if outcome.record != expected.record {
                found.append(line(scene, .record))
            }
            if outcome.calls != expected.calls {
                found.append(line(scene, .calls))
            }
            if outcome.events != expected.events {
                found.append(line(scene, .events))
            }
            if outcome.title != expected.title {
                found.append(line(scene, .title))
            }
            if outcome.returned != expected.returned {
                found.append(line(scene, .returned))
            }
            if outcome.lines != expected.lines {
                found.append(line(scene, .lines))
            }
        }
        return found
    }

    /// 破れの文
    static func line(_ scene: SkyAlbumCoordinatorApplyScene, _ item: SkyAlbumCoordinatorApplyItem) -> String {
        "\(scene.label)・\(item.rawValue)：期待と違う"
    }

    /// 1 つの場面を組んで流す
    @MainActor
    private static func run(_ scene: SkyAlbumCoordinatorApplyScene, _ make: SkyAlbumCoordinatorFactory) async -> SkyAlbumCoordinatorApplyOutcome {
        let library = FakeSkyLibrary(photos: scene.photos, authorization: scene.authorization)
        // アルバムは写真アプリの操作として作る（許可の門を通らない・呼び出しに残らない）
        for album in scene.albums {
            switch album {
            case let .present(title, members):
                library.makeAlbum(titled: title, members: members)
            case .deleted:
                let made = library.makeAlbum(titled: decidedTitle)
                library.deleteAlbum(made)
            }
        }
        var failures = library.failures
        if scene.createFails {
            failures.createAlbum = .other
        }
        failures.add = scene.addFailure
        failures.historyUnavailableAfterWrite = scene.historyUnavailableAfterWrite
        library.failures = failures
        let store = FakeSkyRecordStore(records: scene.records, state: scene.storeState)
        store.errors = scene.errors
        let classifier = FakeSkyClassifier(library: library)
        classifier.fallback = SkyClassification(verdict: .sky, isHighConfidence: false)
        let conditions = FakeSkyDeviceConditions()
        // 止まった時計（スキャンが書き換える時刻）。@Sendable の中では値を写して使う
        let stoppedClock = Script.clock
        let scanner = SkyPhotoScanner(
            reader: library, classifier: classifier, store: store, conditions: conditions,
            policy: Script.policy, now: { stoppedClock }
        )
        let log = SkyAlbumCoordinatorEventLog()
        let coordinator = make(
            Script.parts(
                library: library, store: store, scanner: scanner, conditions: conditions,
                notificationCenter: NotificationCenter(), log: log
            )
        )
        installCallHook(scene.callAction, library: library)
        var returned: [SkyApplyOutcome] = []

        for step in scene.steps {
            switch step {
            case let .apply(choices, albumChoice):
                await returned.append(coordinator.apply(choices, albumChoice: albumChoice))
            case .open:
                await ScanScript.wait(coordinator.refreshOnOpen(), upTo: Script.streamTimeoutSeconds)
            case .recreate:
                _ = await coordinator.recreateAlbum()
            case let .setAddFailure(failure):
                var changed = library.failures
                changed.add = failure
                library.failures = changed
            case let .applyDuringScan(choices):
                if let outcome = await applyDuringScan(choices, coordinator: coordinator, library: library) {
                    returned.append(outcome)
                }
            }
        }
        await settle(conditions)
        library.setCallHook(nil)
        library.setImageFetchHook(nil)
        return await SkyAlbumCoordinatorApplyOutcome(
            state: coordinator.state,
            record: .of(store),
            calls: library.calls,
            events: log.events,
            title: coordinator.albumTitle,
            returned: returned,
            lines: log.lines
        )
    }

    /// アルバムを ID で読む呼び出しの、決めた回の前に呼ぶ処理を置く
    private static func installCallHook(_ action: SkyAlbumCoordinatorApplyCallAction?, library: FakeSkyLibrary) {
        guard let action else {
            return
        }
        let counter = SkyAlbumCoordinatorApplyCounter()
        library.setCallHook { call in
            guard case let .album(id) = call else {
                return
            }
            let number = counter.next()
            switch action {
            case let .deleteAlbumBeforeAlbumRead(target):
                if number == target {
                    library.deleteAlbum(id)
                }
            case let .lowerBeforeAlbumRead(authorization, target):
                if number == target {
                    library.authorization = authorization
                }
            }
        }
    }

    /// 新しい写真のスキャンを始め、1 枚目の取り出しの前の処理の中で確定する。確定が返るか 1 秒たったら放す。
    /// スキャンの終わりを待ってから、確定の終わりを待って返り値を返す（終わらなければ nil）
    @MainActor
    private static func applyDuringScan(
        _ choices: [SkyPhotoID: SkyReviewChoice],
        coordinator: any SkyAlbumCoordinatorUnderTest,
        library: FakeSkyLibrary
    ) async -> SkyApplyOutcome? {
        let box = SkyAlbumCoordinatorApplyTaskBox()
        library.setImageFetchHook { _, fetchNumber in
            guard fetchNumber == 1 else {
                return
            }
            let task = Task { @MainActor in
                await coordinator.apply(choices, albumChoice: nil)
            }
            box.set(task)
            await waitValue(task, into: box, upTo: Script.waitSeconds)
        }
        await ScanScript.wait(coordinator.startScan(.newPhotos), upTo: Script.streamTimeoutSeconds)
        guard let task = box.task else {
            return nil
        }
        await waitValue(task, into: box, upTo: Script.streamTimeoutSeconds)
        return box.value
    }

    /// 確定の Task が終わるか、seconds たつまで待つ。終わっていれば返り値を覚える
    private static func waitValue(
        _ task: Task<SkyApplyOutcome, Never>, into box: SkyAlbumCoordinatorApplyTaskBox, upTo seconds: TimeInterval
    ) async {
        let finished = SkyAlbumCoordinatorSignal()
        let watcher = Task {
            await box.setValue(task.value)
            finished.fire()
        }
        await finished.wait(upTo: seconds)
        watcher.cancel()
    }

    /// スキャンが走り終えるまで待つ（端末の状態の流れが全部外れるまで・上限 20 秒）。スキャンを走らせない場面はすぐ戻る
    private static func settle(_ conditions: FakeSkyDeviceConditions) async {
        let deadline = Date().addingTimeInterval(Script.streamTimeoutSeconds)
        while conditions.activeStreamCount > 0, Date() < deadline {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }
}

// MARK: - 本物のテスト

/// 係の追加の確定のテスト（タスク14.5 の前半）
///
/// 本物の係を台本に流し、どの場面のどの項目も期待どおりかを見る。場面の番号の重なりと空の表も破れにする
final class SkyAlbumCoordinatorApplyTests: XCTestCase {
    /// 渡す台本（P1〜P10）
    @MainActor
    func testApplyDeliverScriptHolds() async {
        let scenes = SkyAlbumCoordinatorApplyScript.deliverScenes
        let problems = await SkyAlbumCoordinatorApplyScript.problems(scenes, SkyAlbumCoordinatorScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }

    /// 同じ名前のアルバムから選ぶ台本（P11〜P14）
    @MainActor
    func testApplyAlbumChoiceScriptHolds() async {
        let scenes = SkyAlbumCoordinatorApplyScript.choiceScenes
        let problems = await SkyAlbumCoordinatorApplyScript.problems(scenes, SkyAlbumCoordinatorScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }

    /// 止まる・渡さない台本（P15〜P28）
    @MainActor
    func testApplyStopScriptHolds() async {
        let scenes = SkyAlbumCoordinatorApplyScript.stopScenes
        let problems = await SkyAlbumCoordinatorApplyScript.problems(scenes, SkyAlbumCoordinatorScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }

    /// 全部の P 場面の番号が重ならない（陽性対照の赤のマスが場面を見分けられるように）
    func testApplySceneCodesAreUnique() {
        let codes = SkyAlbumCoordinatorApplyScript.allScenes.map(\.code)
        XCTAssertEqual(Set(codes).count, codes.count)
    }
}
