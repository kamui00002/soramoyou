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
//  タスク14.5 の後半で足したこと：
//  - 後半の場面（R＝アルバムから外す・U＝除外の取り消し・X＝記録の消去）を、同じ流し手で流す。P 場面の並び（allScenes）には入れず、
//    別の並び（manageScenes）にする（前半の陽性対照 C1〜C24 を後半の場面に流さないため。14.3・14.4 と同じく、場面をまたいだ赤のたどりはしない）
//  - 後半の場面は、7 つの項目に「最後の回」（lastScan）を足した 8 つを見る（消去で消す覚えの 1 つ。P 場面では見ない）。
//    返り値の項目は、確定の返り値の並びと、後半の操作の返り値の並び（operated）の両方を見る
//  - スキャン中の操作（R9・U7・X6）は、P18 と同じく 1 枚目の取り出しの前の処理の中で操作し、操作が返るか 1 秒たったら放す。
//    外す・取り消しの本物はすぐ返る。消去の本物はスキャンを止めてから列でスキャンの後ろに並ぶので、毎回 1 秒に当たる
//    （止める知らせは操作のはじめに届くので、結果は時間によらない）
//
//  タスク15.6 で足したこと：
//  - 候補の確認の場面（F＝候補を読む・O＝1 枚の選択を書く）を、同じ流し手で流す。P 場面の並びにも後半の並びにも入れず、
//    別の並び（reviewScenes）にする（14.5 の陽性対照 C・M を流さないため。場面をまたいだ赤のたどりはしない）
//  - F・O の場面は、後半の場面と同じ 8 項目を見る。返り値の項目で、読む口の返り値の並び（reviewed）と書く口の返り値の並び（chosen）も見る
//  - スキャン中の読み書き（F7・O7）は、R9・U7 と同じく 1 枚目の取り出しの前の処理の中で呼び、返るか 1 秒たったら放す（本物はすぐ返る）
//  - 「読む途中で許可が下がる」（F8）は、偽物の写真ライブラリのスキャンの範囲の読みの前に呼ぶ処理で作る（時間に頼らない）
//
//  タスク15.7 で足したこと：
//  - 確定は、確認の画面と同じく、スキャンの範囲の並びを読んでから記録を全部読み、その並びで引き直す。手順 3 まで進む確定の呼び出しの
//    先頭に、スキャンの範囲の読み（targetsCall）が足された（P1〜P17・P22〜P28）。返り値の「渡した」には計画の加える枚数（attempted）が付く
//  - 場面 P29〜P32（libraryScenes）：非表示の写真を加えない（偽物の写真ライブラリの非表示の写真で作る）・消した写真を計画に入れず
//    新しい順に加える・確定の途中で許可が下がる（F8 と同じ呼ぶ処理）・もう入っていた写真があって加える口が断る。allScenes に入れる
//    （14.5 の陽性対照 C も P29〜P32 に流れる）
//  - 場面 P33〜P38（appliedScenes）：確定の結果の覚え（lastApplied）が入る・入らない・消える時機（次の確定・スキャン・OFF・記録の消去）。
//    7 つの項目に「結果の覚え」（手ごとの lastApplied）を足して見る。allScenes には入れない（14.5 の陽性対照 C と 15.7 の Z97〜Z100 を
//    流さないため。新しい壊し方 Z105〜Z111 だけを P1〜P38 に流す）
//  - I 行（SkyApplyVerdictTable）：渡した確定の分け方（SkyApplyVerdict.of）を表で確かめる。陽性対照は Z101〜Z104
//
//  タスク15.8 で足したこと：
//  - 追加済みと除外の一覧を読む場面（B1〜B8・listReadScenes）を、同じ流し手で流す。ほかのどの並びにも入れない
//    （今の陽性対照を流さないため。場面をまたいだ赤のたどりはしない）。後半の場面と同じ 8 項目を見て、返り値の項目で
//    一覧を読む口の返り値の並び（listed）も見る。スキャン中の読み（B7）と、読む途中で許可が下がる（B8）は F7・F8 と同じ形
//  - 結果の覚えの場面に P39〜P41（アルバムが消えた・作り直したときに消す）を足した。どれも確定の後、3 回目のアルバムの読みの前に
//    写真アプリで消し（呼ぶ処理の .deleteAlbumBeforeAlbumRead(number: 3)）、比較も確定も挟まずに次の手を打つ
//    （消す 3 か所の陽性対照が、ほかの 2 か所に先回りされないため・相談役の指摘で決めた）
//
//  タスク15.8 の後の画面の直し（2026-12-08）で足したこと：
//  - 結果の覚えの場面に P42〜P46（入れた写真が減ったら消す）を足した。P42 はアプリで外す、P43 は外せない（追加済みでない・外す口が断る）、
//    P44 は開いたときに写真アプリで外したのが分かる、P45 は消えた除外だけ、P46 は開いたときに写真アプリで消したのが分かる。
//    P44〜P46 の減った写真は、はじめの記録とアルバムの食い違いで作る（確定は比べないので、開くまで気づかない。偽物の口を足さない）
//
//  タスク18.2（取れない除外を残す・9.15）で、P45 は何も書かない形に直し、P47（除外の消えた時刻を外しただけの回）を足した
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
    /// 最後の回（後半の場面だけで見る・タスク14.5 の後半）
    case lastScan = "最後の回"
    /// 確定の結果の覚え（手ごとの lastApplied。結果の覚えの場面だけで見る・タスク15.7）
    case lastApplied = "結果の覚え"
}

/// 後半の操作（タスク14.5 の後半）
enum SkyAlbumCoordinatorManageOperation: Equatable, Sendable {
    /// アルバムから外す（removeFromAlbum）
    case remove(SkyPhotoID)
    /// 除外を取り消す（restoreExclusion）
    case restore(SkyPhotoID)
    /// 記録を消す（eraseRecords）
    case erase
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
    /// 後半の操作をする。返り値を覚える（タスク14.5 の後半）
    case operate(SkyAlbumCoordinatorManageOperation)
    /// 新しい写真のスキャンを始め、1 枚目の取り出しの前の処理の中で後半の操作をする（操作が返るか 1 秒たったら放す）。
    /// スキャンの終わりを待ってから、操作の終わりを待って返り値を覚える（タスク14.5 の後半）
    case operateDuringScan(SkyAlbumCoordinatorManageOperation)
    /// 候補を読む（reviewCandidates）。返り値を覚える（タスク15.6）
    case readReview
    /// 1 枚の選択を書く（recordReviewChoice）。返り値を覚える（タスク15.6）
    case choose(SkyPhotoID, SkyReviewChoice)
    /// 新しい写真のスキャンを始め、1 枚目の取り出しの前の処理の中で候補を読む（読みが返るか 1 秒たったら放す）。
    /// スキャンの終わりを待ってから、読みの終わりを待って返り値を覚える（タスク15.6）
    case readReviewDuringScan
    /// 同じく、スキャン中に 1 枚の選択を書く（タスク15.6）
    case chooseDuringScan(SkyPhotoID, SkyReviewChoice)
    /// 新しい写真のスキャンを始め、走り終えるまで待つ（タスク15.7。結果の覚えを消す時機を見る）
    case scanNewPhotos
    /// OFF にする（setEnabled(false)・タスク15.7。結果の覚えを消す時機を見る）
    case disable
    /// 追加済みと除外の一覧を読む（manageLists）。返り値を覚える（タスク15.8）
    case readLists
    /// 新しい写真のスキャンを始め、1 枚目の取り出しの前の処理の中で一覧を読む（読みが返るか 1 秒たったら放す）。
    /// スキャンの終わりを待ってから、読みの終わりを待って返り値を覚える（タスク15.8。readReviewDuringScan と同じ形）
    case readListsDuringScan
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
    /// 最初のスキャンの範囲の読み（scanTargets）の前に、許可をこの状態に下げる（タスク15.6）
    case lowerBeforeScanTargets(SkyLibraryAuthorization)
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
    /// 後半の操作の返り値の並び（既定は無し・タスク14.5 の後半。返り値の項目で、確定の返り値と合わせて見る）
    var operated: [SkyAlbumError?] = []
    /// 場面の後の最後の回（既定は無し・後半の場面だけで見る）
    var lastScan: SkyScanProgress?
    /// 候補を読む口の返り値の並び（既定は無し・タスク15.6。返り値の項目で見る）
    var reviewed: [SkyReviewReadOutcome] = []
    /// 1 枚の選択を書く口の返り値の並び（既定は無し・タスク15.6。返り値の項目で見る）
    var chosen: [SkyReviewChoiceOutcome] = []
    /// 手ごとの、手の後の確定の結果の覚え（既定は無し・タスク15.7。結果の覚えの場面だけで見る）
    var appliedAfterSteps: [Int?] = []
    /// 一覧を読む口の返り値の並び（既定は無し・タスク15.8。返り値の項目で見る）
    var listed: [SkyManageReadOutcome] = []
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
    /// 写真ライブラリの非表示の写真（既定は無し。スキャンの対象に出ない・タスク15.7）
    var hiddenPhotos: [SkyPhotoID] = []
    /// 専用アルバムのはじめの様子（並べた順に a01・a02）
    var albums: [SkyAlbumCoordinatorApplyAlbum] = []
    /// 真なら、アルバムを作る口が createFailed(.other) で断る
    var createFails = false
    /// 加える口のはじめの失敗（nil なら断らない）
    var addFailure: SkyPhotoKitFailure?
    /// 外す口の失敗（nil なら断らない・タスク14.5 の後半）
    var removeFailure: SkyPhotoKitFailure?
    /// 真なら、印を読めない（加える・外すの直前の印から読めない＝書かない・タスク14.5 の後半）
    var historyUnavailable = false
    /// 真なら、加える・外すの直後の印だけを読めない（書いたものは残る）
    var historyUnavailableAfterWrite = false
    /// アルバムを ID で読む呼び出しの前にすること
    var callAction: SkyAlbumCoordinatorApplyCallAction?
    /// 真なら、最後の回の項目も見る（後半の場面だけ・タスク14.5 の後半）
    var checksLastScan = false
    /// 真なら、結果の覚えの項目も見る（結果の覚えの場面だけ・タスク15.7）
    var checksLastApplied = false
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
    /// 後半の操作の返り値の並び（タスク14.5 の後半）
    let operated: [SkyAlbumError?]
    /// 場面の後の最後の回（タスク14.5 の後半）
    let lastScan: SkyScanProgress?
    /// 候補を読む口の返り値の並び（タスク15.6）
    let reviewed: [SkyReviewReadOutcome]
    /// 1 枚の選択を書く口の返り値の並び（タスク15.6）
    let chosen: [SkyReviewChoiceOutcome]
    /// 手ごとの、手の後の確定の結果の覚え（タスク15.7）
    let appliedAfterSteps: [Int?]
    /// 一覧を読む口の返り値の並び（タスク15.8）
    let listed: [SkyManageReadOutcome]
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

/// 後半の操作の Task と、その返り値を覚える（取り出しの前の処理から書く・タスク14.5 の後半）
private final class SkyAlbumCoordinatorManageTaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storedTask: Task<SkyAlbumError?, Never>?
    /// 返り値（外側の nil は「まだ返っていない」、内側の nil は「失敗なし」）
    private var storedValue: SkyAlbumError??

    func set(_ task: Task<SkyAlbumError?, Never>) {
        lock.withLock { storedTask = task }
    }

    var task: Task<SkyAlbumError?, Never>? {
        lock.withLock { storedTask }
    }

    func setValue(_ value: SkyAlbumError?) {
        lock.withLock { storedValue = .some(value) }
    }

    var value: SkyAlbumError?? {
        lock.withLock { storedValue }
    }
}

/// スキャン中の候補の読み書きの Task と、その返り値を覚える（取り出しの前の処理から書く・タスク15.6。返り値の型を問わない形）
private final class SkyAlbumCoordinatorReviewTaskBox<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var storedTask: Task<Value, Never>?
    private var storedValue: Value?

    func set(_ task: Task<Value, Never>) {
        lock.withLock { storedTask = task }
    }

    var task: Task<Value, Never>? {
        lock.withLock { storedTask }
    }

    func setValue(_ value: Value) {
        lock.withLock { storedValue = value }
    }

    /// 返り値（nil は「まだ返っていない」）
    var value: Value? {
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

    /// スキャンの範囲の写真の並びを読む呼び出し（確定の手順 3 で、記録の全部より先に読む・タスク15.7）
    static let targetsCall = ScanScript.scanTargetsCall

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

    /// 記録の様子の期待（状態の行は既定で onState のまま。場面の後に置き場があるかは既定で「ある」・タスク14.5 の後半で exists を足した）
    static func trace(
        _ writtenStates: [SkyAlbumStoreState?], attempts: Int, state: SkyAlbumStoreState = onState, records: [SkyPhotoRecord],
        exists: Bool = true
    ) -> SkyAlbumCoordinatorRecordTrace {
        Script.trace(writtenStates, attempts: attempts, state: state, records: records, exists: exists)
    }

    /// 消した後の記録の様子（何も書かず〔書いた commit は writtenStates に並べる〕・状態の行は初期値・記録なし・置き場なし）
    static func erased(_ writtenStates: [SkyAlbumStoreState?] = [], attempts: Int = 0) -> SkyAlbumCoordinatorRecordTrace {
        trace(writtenStates, attempts: attempts, state: .initial, records: [], exists: false)
    }

    /// 同じ名前の一覧の 1 つ（決まった名前）
    static func summary(_ album: Int, count: Int) -> SkyAlbumSummary {
        SkyAlbumSummary(id: SkyFixture.album(album), title: decidedTitle, photoCount: count)
    }

    /// 渡した結果の返り値（attempted は計画の加える写真の数・タスク15.7。期待は直に書く）
    static func delivered(
        _ numbers: [Int], already: [Int] = [], failure: SkyAlbumError? = nil, attempted: Int
    ) -> SkyApplyOutcome {
        .applied(
            SkyDeliveryResult(
                delivered: Set(numbers.map(SkyFixture.photo)), alreadyPresent: Set(already.map(SkyFixture.photo)), failure: failure
            ),
            attempted: attempted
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

    /// 記録のエラー（件数の読みと消去はタスク14.5 の後半で足した）
    static func errors(
        loadState: SkyAlbumError? = nil, records: SkyAlbumError? = nil, commit: SkyAlbumError? = nil,
        counts: SkyAlbumError? = nil, eraseAll: SkyAlbumError? = nil
    ) -> FakeSkyRecordStore.Errors {
        var errors = FakeSkyRecordStore.Errors()
        errors.loadState = loadState
        errors.records = records
        errors.commit = commit
        errors.counts = counts
        errors.eraseAll = eraseAll
        return errors
    }

    // MARK: 後半の見本の値（タスク14.5 の後半）

    /// アルバムから外して除外にした写真（関係と時刻だけを書き換えたもの。選択は採ったのまま）
    static func removedNow(_ number: Int) -> SkyPhotoRecord {
        OpenScript.newlyExcluded(number)
    }

    /// 未決のまま確定で入れた後、アルバムから外して除外にした空（選択は未決のまま・係と出口の時刻・P42）
    static func takenOutNow(_ number: Int) -> SkyPhotoRecord {
        SkyFixture.record(number, SkyFixture.judged(.sky), membership: .excluded, updatedAt: Script.openClock)
    }

    /// 除外を取り消して確認待ちに戻した写真（関係なし・未決・係の時刻。判定はそのまま）
    static func restoredNow(_ number: Int, _ verdict: SkyVerdict = .sky) -> SkyPhotoRecord {
        SkyFixture.record(number, SkyFixture.judged(verdict), updatedAt: Script.openClock)
    }

    /// 除外の非該当（外した・見本の時刻。判定し直されて非該当になった除外）
    static func excludedNonSky(_ number: Int) -> SkyPhotoRecord {
        SkyFixture.record(number, SkyFixture.judged(.nonSky), membership: .excluded, reviewChoice: .dropped)
    }

    /// 外す呼び出し（渡した並びのまま）
    static func removeCall(_ numbers: [Int], from album: Int) -> FakeSkyLibraryCall {
        .remove(numbers.map(SkyFixture.photo), from: SkyFixture.album(album))
    }

    /// 本機能の画面でアルバムから外した計測（1 枚）
    static let removedInApp = SkyAlbumEvent.removed(count: 1, source: .inApp)

    /// 新しい写真のスキャンで、1 枚（p02）を空と判定して回し終えた最後の回（R9・U7）
    static let completedOnePhoto = ScanScript.progress(.newPhotos, total: 1, judged: 1, sky: 1, .completed)

    /// 新しい写真のスキャンで、1 枚（p02）を空と判定して回し終えた計測（R9・U7）
    static let scannedOnePhoto: [SkyAlbumEvent] = [
        .scanStarted(kind: .newPhotos, totalCount: 1),
        ScanScript.finished(.newPhotos, .completed, sky: 1, ms: ScanScript.ms(200)),
    ]

    // MARK: 候補の確認の見本の値（タスク15.6）

    /// 関係なしで採った保留（見本の時刻。確認待ち）
    static func adoptedHold(_ number: Int) -> SkyPhotoRecord {
        SkyFixture.record(number, SkyFixture.judged(.hold), reviewChoice: .adopted)
    }

    /// 読み込めずに未処理の写真（関係なし・未決・見本の時刻）
    static func pendingRecord(_ number: Int) -> SkyPhotoRecord {
        SkyFixture.record(number, .pending(.loadFailed))
    }

    /// 確認の画面に出す 1 枚（既定は未決）
    static func candidate(_ number: Int, _ choice: SkyReviewChoice = .undecided) -> SkyReviewCandidate {
        SkyReviewCandidate(id: SkyFixture.photo(number), choice: choice)
    }

    /// 候補の確認の 8 種の記録（F1）：空・保留・非該当・追加済み・除外・未処理・外した空・採った保留（識別子の順）
    static let reviewMix: [SkyPhotoRecord] = [
        plain(1), hold(2), nonSky(3), added(4), excluded(5), pendingRecord(6), droppedSky(7), adoptedHold(8),
    ]

    /// reviewMix の件数（空は p01・p04・p05・p07、保留は p02・p08。確認待ちは p01・p02・p07・p08）
    static let reviewMixCounts = ScanScript.counts(
        sky: 4, hold: 2, nonSky: 1, awaitingReview: 4, added: 1, excluded: 1, pending: [.loadFailed: 1]
    )

    // MARK: 一覧の見本の値（タスク15.8）

    /// 自動で加えた空（採った・見本の時刻）
    static func autoAdded(_ number: Int) -> SkyPhotoRecord {
        SkyFixture.record(number, SkyFixture.judged(.sky), membership: .added(automatically: true), reviewChoice: .adopted)
    }

    /// 一覧の 9 種の記録（B1）：空・手の追加済み・除外・自動の追加済み・保留・非該当・未処理・手の追加済み・除外（識別子の順）
    static let listMix: [SkyPhotoRecord] = [
        plain(1), added(2), excluded(3), autoAdded(4), hold(5), nonSky(6), pendingRecord(7), added(8), excluded(9),
    ]

    /// listMix の件数（空は p01・p02・p03・p04・p08・p09、保留は p05。確認待ちは p01・p05。追加済みは p02・p04・p08〔自動は p04〕、
    /// 除外は p03・p09）
    static let listMixCounts = ScanScript.counts(
        sky: 6, hold: 1, nonSky: 1, awaitingReview: 2, added: 3, autoAdded: 1, excluded: 2, pending: [.loadFailed: 1]
    )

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
                calls: [targetsCall, titledCall, createCall, albumCall(1), existingCall(1, 3), addCall([1, 3], to: 1)],
                events: [applied(2, 2, 1, .created)], title: decidedTitle, returned: [delivered([1, 3], attempted: 2)]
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
                calls: [targetsCall, albumCall(1), albumCall(1), existingCall(1), addCall([1], to: 1)],
                events: [applied(1, 0, 0, .reused)], title: decidedTitle, returned: [delivered([1], attempted: 1)]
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
                calls: [targetsCall, titledCall, createCall, albumCall(2), existingCall(1), addCall([1], to: 2)],
                events: [applied(1, 0, 0, .created)], title: decidedTitle, returned: [delivered([1], attempted: 1)]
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
                calls: [targetsCall, titledCall, createCall, albumCall(1), existingCall(1), addCall([1], to: 1)],
                events: [applied(1, 0, 0, .created)], title: decidedTitle, returned: [delivered([1], attempted: 1)]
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
                    targetsCall, albumCall(2), albumCall(2), existingCall(1), addCall([1], to: 2),
                    targetsCall, albumCall(2), albumCall(2), existingCall(3), addCall([3], to: 2),
                ],
                events: [applied(1, 1, 0, .created), applied(1, 0, 1, .reused)], title: decidedTitle,
                returned: [delivered([1], attempted: 1), delivered([3], attempted: 1)]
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
                    targetsCall, titledCall, createCall, albumCall(1), existingCall(1), addCall([1], to: 1),
                    targetsCall, albumCall(1), albumCall(1), existingCall(1), addCall([1], to: 1),
                ],
                events: [.error(.addFailed), applied(1, 0, 0, .created)], title: decidedTitle,
                returned: [delivered([], failure: .addFailed(.other), attempted: 1), delivered([1], attempted: 1)],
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
                calls: [targetsCall], events: [], title: nil, returned: [delivered([], attempted: 0)]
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
                calls: [targetsCall, albumCall(1), albumCall(1), existingCall(2), addCall([2], to: 1)],
                events: [applied(1, 0, 0, .reused)], title: decidedTitle, returned: [delivered([2], already: [1], attempted: 2)]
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
                calls: [targetsCall, albumCall(1), albumCall(1), existingCall(1), addCall([1], to: 1)],
                events: [applied(1, 0, 0, .reused)], title: decidedTitle, returned: [delivered([1], attempted: 1)]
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
                calls: [targetsCall, albumCall(1), albumCall(1), existingCall(1), addCall([1], to: 1)],
                events: [applied(1, 0, 0, .reused)], title: decidedTitle, returned: [delivered([1], attempted: 1)]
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
                calls: [targetsCall, titledCall], events: [], title: nil, returned: [.needsAlbumChoice([summary(1, count: 1)])]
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
                calls: [
                    targetsCall, titledCall, targetsCall, titledCall, albumCall(1), albumCall(1), existingCall(1), addCall([1], to: 1),
                ],
                events: [applied(1, 1, 0, .reused)], title: decidedTitle,
                returned: [.needsAlbumChoice([summary(1, count: 1)]), delivered([1], attempted: 1)]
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
                calls: [targetsCall, titledCall], events: [], title: nil, returned: [.needsAlbumChoice([summary(1, count: 1)])]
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
                calls: [targetsCall, titledCall, albumCall(1)], events: [], title: nil, returned: [.notApplied(.albumMissing)]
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
                calls: [targetsCall, albumCall(1), albumCall(1)], events: [.error(.albumMissing)], title: nil,
                returned: [delivered([], failure: .albumMissing, attempted: 1)], lines: [line(.albumMissing, 1)]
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
                calls: [targetsCall, albumCall(1)], events: [.error(.albumMissing)], title: nil,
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
                calls: [targetsCall], events: [], title: nil, returned: [.notApplied(nil)]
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
                calls: [targetsCall], events: [.error(.storeUnreadable)], title: nil, returned: [.notApplied(.storeUnreadable)],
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
                calls: [targetsCall], events: [.error(.unknown)], title: nil, returned: [.notApplied(.saveFailed)],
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
                calls: [targetsCall, albumCall(1), albumCall(1), existingCall(1), addCall([1], to: 1)],
                events: [.error(.addFailed)], title: decidedTitle,
                returned: [delivered([], failure: .addFailed(.other), attempted: 1)],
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
                calls: [targetsCall, albumCall(1)], events: [.error(.permissionChanged)], title: nil,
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
                calls: [targetsCall, titledCall, createCall], events: [.error(.addFailed)], title: nil,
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
                calls: [targetsCall, titledCall, createCall], events: [.error(.unknown)], title: nil,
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
                calls: [targetsCall, albumCall(1), albumCall(1), existingCall(1), addCall([1], to: 1), albumCall(1)],
                events: [.error(.unknown)], title: decidedTitle,
                returned: [delivered([1], failure: .historyUnavailable, attempted: 1)],
                lines: [line(.historyUnavailable, 0)]
            )
        ),
    ]

    /// 確認の画面と同じ写真・並びで確定する場面と、計画の枚数の場面（P29〜P32・タスク15.7）
    static let libraryScenes: [SkyAlbumCoordinatorApplyScene] = [
        // P29 非表示の写真（空 p02・p03 と保留 p04）は、加えず、外しても除外にせず、計測の数にも入れない：見える p01 だけを加える。
        //   p03 の外したは書かない（画面に出ていない写真の選択は捨てる）。excluded_count は 0（非表示の保留 p04 を数えない）
        SkyAlbumCoordinatorApplyScene(
            code: "P29", title: "非表示の写真は加えない",
            records: [plain(1), plain(2), plain(3), hold(4)], photos: photos(1), hiddenPhotos: photos(2, 3, 4),
            albums: [.present(title: decidedTitle, members: [])],
            steps: [.apply(choices((3, .dropped)), nil)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 3, hold: 1, awaitingReview: 3, added: 1)),
                record: trace(
                    [appending(onState, window(1, 2, 1))], attempts: 1, state: appending(onState, window(1, 2, 1)),
                    records: [addedNow(1), plain(2), plain(3), hold(4)]
                ),
                calls: [targetsCall, albumCall(1), albumCall(1), existingCall(1), addCall([1], to: 1)],
                events: [applied(1, 0, 0, .reused)], title: decidedTitle, returned: [delivered([1], attempted: 1)]
            )
        ),
        // P30 消した写真（p02）は計画に入れず、加える並びはライブラリの並び（新しい順＝p03・p01。写真の ID の順と違う）
        SkyAlbumCoordinatorApplyScene(
            code: "P30", title: "消した写真は計画に入れず新しい順に加える",
            records: [plain(1), plain(2), plain(3)], photos: photos(3, 1),
            albums: [.present(title: decidedTitle, members: [])],
            steps: [.apply([:], nil)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 3, awaitingReview: 1, added: 2)),
                record: trace(
                    [appending(onState, window(1, 2, 1, 3))], attempts: 1, state: appending(onState, window(1, 2, 1, 3)),
                    records: [addedNow(1), plain(2), addedNow(3)]
                ),
                calls: [targetsCall, albumCall(1), albumCall(1), existingCall(1, 3), addCall([3, 1], to: 1)],
                events: [applied(2, 0, 0, .reused)], title: decidedTitle, returned: [delivered([1, 3], attempted: 2)]
            )
        ),
        // P31 確定の途中で許可が限定に下がる（スキャンの範囲の読みの直前）：並びが読めないので、記録を読まず・書かず（選択も）、
        //   表示を今に合わせて送る。ログの行は 0 件（計画の前）
        SkyAlbumCoordinatorApplyScene(
            code: "P31", title: "確定の途中で許可が下がる",
            records: [plain(1)], photos: photos(1), albums: [.present(title: decidedTitle, members: [])],
            callAction: .lowerBeforeScanTargets(.limited),
            steps: [.apply(choices((1, .dropped)), nil)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .needsPermission(.limited), record: trace([], attempts: 0, records: [plain(1)]),
                calls: [targetsCall], events: [.error(.permissionChanged)], title: nil,
                returned: [.notApplied(.permissionInsufficient(.limited))], lines: [line(.permissionInsufficient(.limited), 0)]
            )
        ),
        // P32 もう入っていた写真（p01）があって、加える口が断った：p01 は追加済みにし（窓なし）、p02 は今のまま。
        //   applied は送らず error(add_failed)・ログの行は入らなかった p02 の 1 件（もう入っていた p01 を引く）。
        //   返り値の attempted は計画の 2（画面の失敗の件数＝2−0−1＝1）
        SkyAlbumCoordinatorApplyScene(
            code: "P32", title: "もう入っていた写真があって加える口が断る",
            records: [plain(1), plain(2)], photos: photos(1, 2), albums: [.present(title: decidedTitle, members: members(1))],
            addFailure: .other,
            steps: [.apply([:], nil)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 2, awaitingReview: 1, added: 1)),
                record: trace([nil], attempts: 1, records: [addedNow(1), plain(2)]),
                calls: [targetsCall, albumCall(1), albumCall(1), existingCall(2), addCall([2], to: 1)],
                events: [.error(.addFailed)], title: decidedTitle,
                returned: [delivered([], already: [1], failure: .addFailed(.other), attempted: 2)],
                lines: [line(.addFailed(.other), 1)]
            )
        ),
    ]

    /// 確定の結果の覚えの場面（P33〜P38・タスク15.7。P39〜P41 はタスク15.8、P42〜P46 はその後の画面の直し、P47 はタスク18.2）。
    /// 7 つの項目に「結果の覚え」（手ごとの lastApplied）を足した 8 つを見る。
    /// P 場面の並び（allScenes）には入れない（14.5 の陽性対照 C・15.7 の Z97〜Z100 を流さないため）
    static let appliedScenes: [SkyAlbumCoordinatorApplyScene] = [
        // P33 入ったら覚え、次の確定の始めで消す：1 回目は p02・p01 を新しい順に加えて 2 を覚える。2 回目は加える写真も除外も無く
        //   notApplied(nil)（始めに消したまま）
        SkyAlbumCoordinatorApplyScene(
            code: "P33", title: "入ったら覚え次の確定で消す",
            records: [plain(1), plain(2)], photos: photos(2, 1), albums: [.present(title: decidedTitle, members: [])],
            checksLastApplied: true,
            steps: [.apply([:], nil), .apply([:], nil)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 2, added: 2)),
                record: trace(
                    [appending(onState, window(1, 2, 1, 2))], attempts: 1, state: appending(onState, window(1, 2, 1, 2)),
                    records: [addedNow(1), addedNow(2)]
                ),
                calls: [targetsCall, albumCall(1), albumCall(1), existingCall(1, 2), addCall([2, 1], to: 1), targetsCall],
                events: [applied(2, 0, 0, .reused)], title: decidedTitle,
                returned: [delivered([1, 2], attempted: 2), .notApplied(nil)],
                appliedAfterSteps: [2, nil]
            )
        ),
        // P34 失敗の回は覚えない：P32 と同じ形（もう入っていた p01 があって、加える口が断る）
        SkyAlbumCoordinatorApplyScene(
            code: "P34", title: "失敗の回は覚えない",
            records: [plain(1), plain(2)], photos: photos(1, 2), albums: [.present(title: decidedTitle, members: members(1))],
            addFailure: .other, checksLastApplied: true,
            steps: [.apply([:], nil)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 2, awaitingReview: 1, added: 1)),
                record: trace([nil], attempts: 1, records: [addedNow(1), plain(2)]),
                calls: [targetsCall, albumCall(1), albumCall(1), existingCall(2), addCall([2], to: 1)],
                events: [.error(.addFailed)], title: decidedTitle,
                returned: [delivered([], already: [1], failure: .addFailed(.other), attempted: 2)],
                lines: [line(.addFailed(.other), 1)],
                appliedAfterSteps: [nil]
            )
        ),
        // P35 直後の印が読めず全部入った回は覚える：P28 と同じ道（窓は書かない・error(unknown)・ログの行は 0 件）で、
        //   入らなかった写真が無いので分け方は成功
        SkyAlbumCoordinatorApplyScene(
            code: "P35", title: "直後の印が読めず全部入った回は覚える",
            records: [plain(1), plain(2)], photos: photos(2, 1), albums: [.present(title: decidedTitle, members: [])],
            historyUnavailableAfterWrite: true, checksLastApplied: true,
            steps: [.apply([:], nil)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 2, added: 2)), record: trace([nil], attempts: 1, records: [addedNow(1), addedNow(2)]),
                calls: [targetsCall, albumCall(1), albumCall(1), existingCall(1, 2), addCall([2, 1], to: 1), albumCall(1)],
                events: [.error(.unknown)], title: decidedTitle,
                returned: [delivered([1, 2], failure: .historyUnavailable, attempted: 2)],
                lines: [line(.historyUnavailable, 0)],
                appliedAfterSteps: [2]
            )
        ),
        // P36 スキャンを始めると消す：P33 の形に、記録の無い写真 p03 を足す（新しい写真のスキャンが p03 だけを判定して回し終える）
        SkyAlbumCoordinatorApplyScene(
            code: "P36", title: "スキャンを始めると消す",
            records: [plain(1), plain(2)], photos: photos(3, 2, 1), albums: [.present(title: decidedTitle, members: [])],
            checksLastApplied: true,
            steps: [.apply([:], nil), .scanNewPhotos],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 3, awaitingReview: 1, added: 2)),
                record: trace(
                    [appending(onState, window(1, 2, 1, 2)), nil], attempts: 2, state: appending(onState, window(1, 2, 1, 2)),
                    records: [addedNow(1), addedNow(2), ScanScript.judged(3, .sky)]
                ),
                calls: [
                    targetsCall, albumCall(1), albumCall(1), existingCall(1, 2), addCall([2, 1], to: 1),
                    ScanScript.scanTargetsCall, ScanScript.fetch(3),
                ],
                events: [applied(2, 0, 0, .reused)] + scannedOnePhoto, title: decidedTitle,
                returned: [delivered([1, 2], attempted: 2)],
                appliedAfterSteps: [2, nil]
            )
        ),
        // P37 OFF で消す：P33 の形で、確定の後に OFF にする（OFF を書いて送る）
        SkyAlbumCoordinatorApplyScene(
            code: "P37", title: "OFF で消す",
            records: [plain(1), plain(2)], photos: photos(2, 1), albums: [.present(title: decidedTitle, members: [])],
            checksLastApplied: true,
            steps: [.apply([:], nil), .disable],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .off,
                record: trace(
                    [appending(onState, window(1, 2, 1, 2)), appending(offState, window(1, 2, 1, 2))], attempts: 2,
                    state: appending(offState, window(1, 2, 1, 2)), records: [addedNow(1), addedNow(2)]
                ),
                calls: [targetsCall, albumCall(1), albumCall(1), existingCall(1, 2), addCall([2, 1], to: 1)],
                events: [applied(2, 0, 0, .reused), .enabledChanged(enabled: false)], title: decidedTitle,
                returned: [delivered([1, 2], attempted: 2)],
                appliedAfterSteps: [2, nil]
            )
        ),
        // P38 記録を消すと消す：P33 の形で、確定の後に記録を消す（名前も消える・off）
        SkyAlbumCoordinatorApplyScene(
            code: "P38", title: "記録の消去で消す",
            records: [plain(1), plain(2)], photos: photos(2, 1), albums: [.present(title: decidedTitle, members: [])],
            checksLastApplied: true,
            steps: [.apply([:], nil), .operate(.erase)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .off, record: erased([appending(onState, window(1, 2, 1, 2))], attempts: 1),
                calls: [targetsCall, albumCall(1), albumCall(1), existingCall(1, 2), addCall([2, 1], to: 1)],
                events: [applied(2, 0, 0, .reused)], title: nil,
                returned: [delivered([1, 2], attempted: 2)], operated: [nil],
                appliedAfterSteps: [2, nil]
            )
        ),
        // P39〜P41 はタスク15.8（アルバムが消えた・作り直したときに消す）。どれも P33 の 1 回目の確定（2 を覚える）の後、
        //   3 回目のアルバムを ID で読む前に写真アプリで消し（確定の中の読みは 2 回）、比較も確定も挟まずに次の手を打つ
        //   （ほかの 2 か所が先に消さない＝消す所を 1 つずつ確かめる）
        // P39 開いたときに消えたと分かると消す：比べず、消えた覚えを立てて albumMissing・名前を消す（送らない・書かない）
        SkyAlbumCoordinatorApplyScene(
            code: "P39", title: "開いたときに消えたと分かると消す",
            records: [plain(1), plain(2)], photos: photos(2, 1), albums: [.present(title: decidedTitle, members: [])],
            callAction: .deleteAlbumBeforeAlbumRead(number: 3), checksLastApplied: true,
            steps: [.apply([:], nil), .open],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .albumMissing(counts(sky: 2, added: 2)),
                record: trace(
                    [appending(onState, window(1, 2, 1, 2))], attempts: 1, state: appending(onState, window(1, 2, 1, 2)),
                    records: [addedNow(1), addedNow(2)]
                ),
                calls: [targetsCall, albumCall(1), albumCall(1), existingCall(1, 2), addCall([2, 1], to: 1), albumCall(1)],
                events: [applied(2, 0, 0, .reused)], title: nil,
                returned: [delivered([1, 2], attempted: 2)],
                appliedAfterSteps: [2, nil]
            )
        ),
        // P40 外すの途中で消えたと分かると消す：R3 と同じ道（外す口がアルバムを読めずに albumMissing・書かない・
        //   error(album_missing)・ログの行は 1 枚・返り値 albumMissing）
        SkyAlbumCoordinatorApplyScene(
            code: "P40", title: "外すの途中で消えたと分かると消す",
            records: [plain(1), plain(2)], photos: photos(2, 1), albums: [.present(title: decidedTitle, members: [])],
            callAction: .deleteAlbumBeforeAlbumRead(number: 3), checksLastApplied: true,
            steps: [.apply([:], nil), .operate(.remove(photo(1)))],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .albumMissing(counts(sky: 2, added: 2)),
                record: trace(
                    [appending(onState, window(1, 2, 1, 2))], attempts: 1, state: appending(onState, window(1, 2, 1, 2)),
                    records: [addedNow(1), addedNow(2)]
                ),
                calls: [targetsCall, albumCall(1), albumCall(1), existingCall(1, 2), addCall([2, 1], to: 1), albumCall(1)],
                events: [applied(2, 0, 0, .reused), .error(.albumMissing)], title: nil,
                returned: [delivered([1, 2], attempted: 2)], lines: [line(.albumMissing, 1)], operated: [.albumMissing],
                appliedAfterSteps: [2, nil]
            )
        ),
        // P41 作り直すと消す：消えた覚えが無いまま出口が作る（W1 と同じ道）。前の追加済み p01・p02 は確認待ちに戻り、
        //   新しい ID（a02）を窓つきの状態の行に書く。名前は決まった名前・送らない
        SkyAlbumCoordinatorApplyScene(
            code: "P41", title: "作り直すと消す",
            records: [plain(1), plain(2)], photos: photos(2, 1), albums: [.present(title: decidedTitle, members: [])],
            callAction: .deleteAlbumBeforeAlbumRead(number: 3), checksLastApplied: true,
            steps: [.apply([:], nil), .recreate],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 2, awaitingReview: 2)),
                record: trace(
                    [appending(onState, window(1, 2, 1, 2)), appending(a02State, window(1, 2, 1, 2))], attempts: 2,
                    state: appending(a02State, window(1, 2, 1, 2)), records: [OpenScript.returned(1), OpenScript.returned(2)]
                ),
                calls: [
                    targetsCall, albumCall(1), albumCall(1), existingCall(1, 2), addCall([2, 1], to: 1), albumCall(1),
                    existingCall(1, 2), createCall,
                ],
                events: [applied(2, 0, 0, .reused)], title: decidedTitle,
                returned: [delivered([1, 2], attempted: 2)],
                appliedAfterSteps: [2, nil]
            )
        ),
        // P42〜P46 はタスク15.8 の後の画面の直し（入れた写真が減ったら消す）。どれも P33 の 1 回目の確定（2 を覚える）の後に次の手を打つ
        // P42 アプリでアルバムから外すと消す：R1 と同じ道（除外と、外した窓 t2→t3 を 1 回で書く）。選択は未決のまま
        SkyAlbumCoordinatorApplyScene(
            code: "P42", title: "アルバムから外すと消す",
            records: [plain(1), plain(2)], photos: photos(2, 1), albums: [.present(title: decidedTitle, members: [])],
            checksLastApplied: true,
            steps: [.apply([:], nil), .operate(.remove(photo(1)))],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 2, added: 1, excluded: 1)),
                record: trace(
                    [appending(onState, window(1, 2, 1, 2)), appending(onState, window(1, 2, 1, 2), window(2, 3, 1))], attempts: 2,
                    state: appending(onState, window(1, 2, 1, 2), window(2, 3, 1)), records: [takenOutNow(1), addedNow(2)]
                ),
                calls: [
                    targetsCall, albumCall(1), albumCall(1), existingCall(1, 2), addCall([2, 1], to: 1), albumCall(1),
                    removeCall([1], from: 1),
                ],
                events: [applied(2, 0, 0, .reused), removedInApp], title: decidedTitle,
                returned: [delivered([1, 2], attempted: 2)], operated: [nil],
                appliedAfterSteps: [2, nil]
            )
        ),
        // P43 外せなかった回は残す：記録の無い p09 を外す（追加済みでない＝何もしない・R2 と同じ道）→ 外す口が断る中で p01 を外す
        //   （書かない・error(unknown)・ログの行は 1 枚・R4 と同じ道）
        SkyAlbumCoordinatorApplyScene(
            code: "P43", title: "外せなかった回は残す",
            records: [plain(1), plain(2)], photos: photos(2, 1), albums: [.present(title: decidedTitle, members: [])],
            removeFailure: .other, checksLastApplied: true,
            steps: [.apply([:], nil), .operate(.remove(photo(9))), .operate(.remove(photo(1)))],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 2, added: 2)),
                record: trace(
                    [appending(onState, window(1, 2, 1, 2))], attempts: 1, state: appending(onState, window(1, 2, 1, 2)),
                    records: [addedNow(1), addedNow(2)]
                ),
                calls: [
                    targetsCall, albumCall(1), albumCall(1), existingCall(1, 2), addCall([2, 1], to: 1), albumCall(1),
                    removeCall([1], from: 1),
                ],
                events: [applied(2, 0, 0, .reused), .error(.unknown)], title: decidedTitle,
                returned: [delivered([1, 2], attempted: 2)], lines: [line(.removeFailed(.other), 1)],
                operated: [nil, .removeFailed(.other)],
                appliedAfterSteps: [2, 2, 2]
            )
        ),
        // P44 開いたときに写真アプリで外したのが分かると消す：前に入れた p03 はライブラリにあって、はじめからアルバムに無い
        //   （確定は比べないので 2 を覚える）。開くと V2 と同じ道で p03 を除外にして removed(1, photos_app)
        SkyAlbumCoordinatorApplyScene(
            code: "P44", title: "開いたときに写真アプリで外したのが分かると消す",
            records: [plain(1), plain(2), added(3)], photos: photos(3, 2, 1), albums: [.present(title: decidedTitle, members: [])],
            checksLastApplied: true,
            steps: [.apply([:], nil), .open],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 3, added: 2, excluded: 1)),
                record: trace(
                    [appending(onState, window(1, 2, 1, 2)), nil], attempts: 2, state: appending(onState, window(1, 2, 1, 2)),
                    records: [addedNow(1), addedNow(2), removedNow(3)]
                ),
                calls: [
                    targetsCall, albumCall(1), albumCall(1), existingCall(1, 2), addCall([2, 1], to: 1), albumCall(1),
                    existingCall(1, 2, 3),
                ],
                events: [applied(2, 0, 0, .reused), OpenScript.removed(1)], title: decidedTitle,
                returned: [delivered([1, 2], attempted: 2)],
                appliedAfterSteps: [2, nil]
            )
        ),
        // P45 消えた除外だけなら残す：除外の p04 はライブラリに無い。開くと V5 と同じ道で、何も書かず、p04 を件数にだけ出さない
        //   （9.15・タスク18.2。送らない）。入れた p01・p02 は減っていない
        SkyAlbumCoordinatorApplyScene(
            code: "P45", title: "消えた除外だけなら残す",
            records: [plain(1), plain(2), excluded(4)], photos: photos(2, 1), albums: [.present(title: decidedTitle, members: [])],
            checksLastApplied: true,
            steps: [.apply([:], nil), .open],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 2, added: 2)),
                record: trace(
                    [appending(onState, window(1, 2, 1, 2))], attempts: 1, state: appending(onState, window(1, 2, 1, 2)),
                    records: [addedNow(1), addedNow(2), excluded(4)]
                ),
                calls: [
                    targetsCall, albumCall(1), albumCall(1), existingCall(1, 2), addCall([2, 1], to: 1), albumCall(1),
                    existingCall(1, 2, 4),
                ],
                events: [applied(2, 0, 0, .reused)], title: decidedTitle,
                returned: [delivered([1, 2], attempted: 2)],
                appliedAfterSteps: [2, 2]
            )
        ),
        // P46 開いたときに写真アプリで消したのが分かると消す：前に入れた p03 はライブラリにもアルバムにも無い。
        //   開くと V3 と同じ道で p03 の記録を取り除く（除外は増えないので送らない）
        SkyAlbumCoordinatorApplyScene(
            code: "P46", title: "開いたときに写真アプリで消したのが分かると消す",
            records: [plain(1), plain(2), added(3)], photos: photos(2, 1), albums: [.present(title: decidedTitle, members: [])],
            checksLastApplied: true,
            steps: [.apply([:], nil), .open],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 2, added: 2)),
                record: trace(
                    [appending(onState, window(1, 2, 1, 2)), nil], attempts: 2, state: appending(onState, window(1, 2, 1, 2)),
                    records: [addedNow(1), addedNow(2)]
                ),
                calls: [
                    targetsCall, albumCall(1), albumCall(1), existingCall(1, 2), addCall([2, 1], to: 1), albumCall(1),
                    existingCall(1, 2, 3),
                ],
                events: [applied(2, 0, 0, .reused)], title: decidedTitle,
                returned: [delivered([1, 2], attempted: 2)],
                appliedAfterSteps: [2, nil]
            )
        ),
        // P47 また取れた除外の時刻を外しただけなら残す（タスク18.2）：除外の p04 はライブラリにあり、消えた時刻が付いている。
        //   開くと V28 と同じ道で時刻だけを外して書く（送らない）。入れた p01・p02 は減っていない
        SkyAlbumCoordinatorApplyScene(
            code: "P47", title: "除外の消えた時刻を外しただけなら残す",
            records: [plain(1), plain(2), OpenScript.noticed(4)], photos: photos(2, 1, 4),
            albums: [.present(title: decidedTitle, members: [])],
            checksLastApplied: true,
            steps: [.apply([:], nil), .open],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 3, added: 2, excluded: 1)),
                record: trace(
                    [appending(onState, window(1, 2, 1, 2)), nil], attempts: 2, state: appending(onState, window(1, 2, 1, 2)),
                    records: [addedNow(1), addedNow(2), OpenScript.reachableAgain(4)]
                ),
                calls: [
                    targetsCall, albumCall(1), albumCall(1), existingCall(1, 2), addCall([2, 1], to: 1), albumCall(1),
                    existingCall(1, 2, 4),
                ],
                events: [applied(2, 0, 0, .reused)], title: decidedTitle,
                returned: [delivered([1, 2], attempted: 2)],
                appliedAfterSteps: [2, 2]
            )
        ),
    ]

    // MARK: 後半の場面（タスク14.5 の後半）

    /// アルバムから外す場面（R1〜R12）
    static let removeScenes: [SkyAlbumCoordinatorApplyScene] = [
        // R1 追加済みの p01 を外す：アルバムの中身を読み、1 回で外し、除外の記録と窓（t1→t2・p01）を 1 回で書く。
        //   選択は採ったのまま・時刻は係と出口の時計。sky_album_removed（1 枚・in_app）。p02 は追加済みのまま
        SkyAlbumCoordinatorApplyScene(
            code: "R1", title: "アルバムから外す",
            records: [added(1), added(2)], photos: photos(1, 2), albums: [.present(title: decidedTitle, members: members(1, 2))],
            checksLastScan: true,
            steps: [.operate(.remove(photo(1)))],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 2, added: 1, excluded: 1)),
                record: trace(
                    [appending(onState, window(1, 2, 1))], attempts: 1, state: appending(onState, window(1, 2, 1)),
                    records: [removedNow(1), added(2)]
                ),
                calls: [albumCall(1), removeCall([1], from: 1)], events: [removedInApp], title: nil, returned: [],
                operated: [nil]
            )
        ),
        // R2 追加済みでない写真（関係なしの p01・除外の p02・記録の無い p09）を外す：何も呼ばず・書かず・送らない
        SkyAlbumCoordinatorApplyScene(
            code: "R2", title: "追加済みでない写真を外す",
            records: [plain(1), excluded(2)], photos: photos(1, 2), albums: [.present(title: decidedTitle, members: [])],
            checksLastScan: true,
            steps: [.operate(.remove(photo(1))), .operate(.remove(photo(2))), .operate(.remove(photo(9)))],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 2, awaitingReview: 1, excluded: 1)),
                record: trace([], attempts: 0, records: [plain(1), excluded(2)]),
                calls: [], events: [], title: nil, returned: [], operated: [nil, nil, nil]
            )
        ),
        // R3 記録のアルバム a01 が消えていた：外さず書かず、覚えて albumMissing。error(album_missing)・ログの行は外そうとした 1 枚
        SkyAlbumCoordinatorApplyScene(
            code: "R3", title: "アルバムが消えていた",
            records: [added(1)], photos: photos(1), albums: [.deleted],
            checksLastScan: true,
            steps: [.operate(.remove(photo(1)))],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .albumMissing(counts(sky: 1, added: 1)), record: trace([], attempts: 0, records: [added(1)]),
                calls: [albumCall(1)], events: [.error(.albumMissing)], title: nil, returned: [],
                lines: [line(.albumMissing, 1)], operated: [.albumMissing]
            )
        ),
        // R4 外す口が断った：書かない。記録は無事なので表示は idle。error(unknown)・ログの行は 1 枚
        SkyAlbumCoordinatorApplyScene(
            code: "R4", title: "外す口の失敗",
            records: [added(1)], photos: photos(1), albums: [.present(title: decidedTitle, members: members(1))],
            removeFailure: .other, checksLastScan: true,
            steps: [.operate(.remove(photo(1)))],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 1, added: 1)), record: trace([], attempts: 0, records: [added(1)]),
                calls: [albumCall(1), removeCall([1], from: 1)], events: [.error(.unknown)], title: nil, returned: [],
                lines: [line(.removeFailed(.other), 1)], operated: [.removeFailed(.other)]
            )
        ),
        // R5 外した直後の印が読めない：中身を読み直し、外れていたので外せたとする（窓は無い＝状態は書かない）。除外を書いて removed
        SkyAlbumCoordinatorApplyScene(
            code: "R5", title: "外した直後の印が読めない",
            records: [added(1)], photos: photos(1), albums: [.present(title: decidedTitle, members: members(1))],
            historyUnavailableAfterWrite: true, checksLastScan: true,
            steps: [.operate(.remove(photo(1)))],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 1, excluded: 1)), record: trace([nil], attempts: 1, records: [removedNow(1)]),
                calls: [albumCall(1), removeCall([1], from: 1), albumCall(1)], events: [removedInApp], title: nil, returned: [],
                operated: [nil]
            )
        ),
        // R6 外す直前の印が読めない（書かない）：読み直すとまだ入っているので、書かずに止まる。error(unknown)・ログの行は 1 枚
        SkyAlbumCoordinatorApplyScene(
            code: "R6", title: "外す直前の印が読めない",
            records: [added(1)], photos: photos(1), albums: [.present(title: decidedTitle, members: members(1))],
            historyUnavailable: true, checksLastScan: true,
            steps: [.operate(.remove(photo(1)))],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 1, added: 1)), record: trace([], attempts: 0, records: [added(1)]),
                calls: [albumCall(1), removeCall([1], from: 1), albumCall(1)], events: [.error(.unknown)], title: nil, returned: [],
                lines: [line(.historyUnavailable, 1)], operated: [.historyUnavailable]
            )
        ),
        // R7 外せたが記録に書けない：アルバムからは外れたまま（限り）。storeUnavailable(保存の失敗)・error(unknown)・ログの行は 1 枚
        SkyAlbumCoordinatorApplyScene(
            code: "R7", title: "外せたが記録に書けない",
            records: [added(1)], errors: errors(commit: .saveFailed), photos: photos(1),
            albums: [.present(title: decidedTitle, members: members(1))], checksLastScan: true,
            steps: [.operate(.remove(photo(1)))],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .storeUnavailable(.saveFailed), record: trace([], attempts: 1, records: [added(1)]),
                calls: [albumCall(1), removeCall([1], from: 1)], events: [.error(.unknown)], title: nil, returned: [],
                lines: [line(.saveFailed, 1)], operated: [.saveFailed]
            )
        ),
        // R8 出口がアルバムを読む直前に許可を限定に下げる：消えたにしない。needsPermission・error(permission_changed)・ログの行は 1 枚
        SkyAlbumCoordinatorApplyScene(
            code: "R8", title: "外す途中で許可が下がる",
            records: [added(1)], photos: photos(1), albums: [.present(title: decidedTitle, members: members(1))],
            callAction: .lowerBeforeAlbumRead(.limited, number: 1), checksLastScan: true,
            steps: [.operate(.remove(photo(1)))],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .needsPermission(.limited), record: trace([], attempts: 0, records: [added(1)]),
                calls: [albumCall(1)], events: [.error(.permissionChanged)], title: nil, returned: [],
                lines: [line(.permissionInsufficient(.limited), 1)], operated: [.permissionInsufficient(.limited)]
            )
        ),
        // R9 新しい写真のスキャン中に外す：列に並べずにすぐ nil。スキャンは p02 だけを判定して回し終え（p01 は今の版で判定済み）、
        //   外すのは何もしない（p01 は追加済みのまま）
        SkyAlbumCoordinatorApplyScene(
            code: "R9", title: "スキャン中に外す",
            records: [added(1)], photos: photos(1, 2), albums: [.present(title: decidedTitle, members: members(1))],
            checksLastScan: true,
            steps: [.operateDuringScan(.remove(photo(1)))],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 2, awaitingReview: 1, added: 1)),
                record: trace([nil], attempts: 1, records: [added(1), ScanScript.judged(2, .sky)]),
                calls: [ScanScript.scanTargetsCall, ScanScript.fetch(2)], events: scannedOnePhoto, title: nil, returned: [],
                operated: [nil], lastScan: completedOnePhoto
            )
        ),
        // R10 OFF：何も呼ばず・書かず・送らない
        SkyAlbumCoordinatorApplyScene(
            code: "R10", title: "OFF のときに外す",
            storeState: offState, records: [added(1)], photos: photos(1),
            albums: [.present(title: decidedTitle, members: members(1))], checksLastScan: true,
            steps: [.operate(.remove(photo(1)))],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .off, record: trace([], attempts: 0, state: offState, records: [added(1)]),
                calls: [], events: [], title: nil, returned: [], operated: [nil]
            )
        ),
        // R11 ON・限定（始める前から許可が無い）：呼ばず・書かず・送らない。返り値は許可の不足
        SkyAlbumCoordinatorApplyScene(
            code: "R11", title: "限定のときに外す",
            authorization: .limited, records: [added(1)], photos: photos(1),
            albums: [.present(title: decidedTitle, members: members(1))], checksLastScan: true,
            steps: [.operate(.remove(photo(1)))],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .needsPermission(.limited), record: trace([], attempts: 0, records: [added(1)]),
                calls: [], events: [], title: nil, returned: [], operated: [.permissionInsufficient(.limited)]
            )
        ),
        // R12 状態の行が読めない：storeUnavailable・error(store_unreadable)・ログの行は 0 件（係が最初に読む段は写真に関係しない）
        SkyAlbumCoordinatorApplyScene(
            code: "R12", title: "外すときに状態の行が読めない",
            records: [added(1)], errors: errors(loadState: .storeUnreadable), photos: photos(1),
            albums: [.present(title: decidedTitle, members: members(1))], checksLastScan: true,
            steps: [.operate(.remove(photo(1)))],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .storeUnavailable(.storeUnreadable), record: trace([], attempts: 0, records: [added(1)]),
                calls: [], events: [.error(.storeUnreadable)], title: nil, returned: [],
                lines: [line(.storeUnreadable, 0)], operated: [.storeUnreadable]
            )
        ),
    ]

    /// 除外の取り消しの場面（U1〜U9）
    static let restoreScenes: [SkyAlbumCoordinatorApplyScene] = [
        // U1 除外の p01 を取り消す：関係なし・未決・係の時刻に戻して 1 回で書く（状態の行は書かない）。呼ばず・送らない
        SkyAlbumCoordinatorApplyScene(
            code: "U1", title: "除外を取り消す",
            records: [excluded(1), plain(2)], photos: photos(1, 2), checksLastScan: true,
            steps: [.operate(.restore(photo(1)))],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 2, awaitingReview: 2)),
                record: trace([nil], attempts: 1, records: [restoredNow(1), plain(2)]),
                calls: [], events: [], title: nil, returned: [], operated: [nil]
            )
        ),
        // U2 除外でない写真（追加済みの p01・関係なしの p02・記録の無い p09）を取り消す：何も書かない
        SkyAlbumCoordinatorApplyScene(
            code: "U2", title: "除外でない写真を取り消す",
            records: [added(1), plain(2)], photos: photos(1, 2), checksLastScan: true,
            steps: [.operate(.restore(photo(1))), .operate(.restore(photo(2))), .operate(.restore(photo(9)))],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 2, awaitingReview: 1, added: 1)),
                record: trace([], attempts: 0, records: [added(1), plain(2)]),
                calls: [], events: [], title: nil, returned: [], operated: [nil, nil, nil]
            )
        ),
        // U3 非該当に判定し直された除外も戻す（問3：判定によらず戻す）。保留の候補として戻り、確認の一覧に出る（確認待ち 1・
        //   15.5 の問2 で利用者が決めた）
        SkyAlbumCoordinatorApplyScene(
            code: "U3", title: "非該当になった除外も戻す",
            records: [excludedNonSky(1)], photos: photos(1), checksLastScan: true,
            steps: [.operate(.restore(photo(1)))],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(hold: 1, awaitingReview: 1)), record: trace([nil], attempts: 1, records: [restoredNow(1, .hold)]),
                calls: [], events: [], title: nil, returned: [], operated: [nil]
            )
        ),
        // U4 書けない：storeUnavailable(保存の失敗)・error(unknown)・ログの行は 1 枚
        SkyAlbumCoordinatorApplyScene(
            code: "U4", title: "取り消しの保存の失敗",
            records: [excluded(1)], errors: errors(commit: .saveFailed), photos: photos(1), checksLastScan: true,
            steps: [.operate(.restore(photo(1)))],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .storeUnavailable(.saveFailed), record: trace([], attempts: 1, records: [excluded(1)]),
                calls: [], events: [.error(.unknown)], title: nil, returned: [],
                lines: [line(.saveFailed, 1)], operated: [.saveFailed]
            )
        ),
        // U5 その写真の記録が読めない：storeUnavailable・error(store_unreadable)・ログの行は 1 枚
        SkyAlbumCoordinatorApplyScene(
            code: "U5", title: "取り消す写真の記録が読めない",
            records: [excluded(1)], errors: errors(records: .storeUnreadable), photos: photos(1), checksLastScan: true,
            steps: [.operate(.restore(photo(1)))],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .storeUnavailable(.storeUnreadable), record: trace([], attempts: 0, records: [excluded(1)]),
                calls: [], events: [.error(.storeUnreadable)], title: nil, returned: [],
                lines: [line(.storeUnreadable, 1)], operated: [.storeUnreadable]
            )
        ),
        // U6 状態の行が読めない：storeUnavailable・error(store_unreadable)・ログの行は 0 件（係が最初に読む段）
        SkyAlbumCoordinatorApplyScene(
            code: "U6", title: "取り消すときに状態の行が読めない",
            records: [excluded(1)], errors: errors(loadState: .storeUnreadable), photos: photos(1), checksLastScan: true,
            steps: [.operate(.restore(photo(1)))],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .storeUnavailable(.storeUnreadable), record: trace([], attempts: 0, records: [excluded(1)]),
                calls: [], events: [.error(.storeUnreadable)], title: nil, returned: [],
                lines: [line(.storeUnreadable, 0)], operated: [.storeUnreadable]
            )
        ),
        // U7 新しい写真のスキャン中に取り消す：列に並べずにすぐ nil。スキャンは p02 だけを判定して回し終え、p01 は除外のまま
        SkyAlbumCoordinatorApplyScene(
            code: "U7", title: "スキャン中に取り消す",
            records: [excluded(1)], photos: photos(1, 2), checksLastScan: true,
            steps: [.operateDuringScan(.restore(photo(1)))],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 2, awaitingReview: 1, excluded: 1)),
                record: trace([nil], attempts: 1, records: [excluded(1), ScanScript.judged(2, .sky)]),
                calls: [ScanScript.scanTargetsCall, ScanScript.fetch(2)], events: scannedOnePhoto, title: nil, returned: [],
                operated: [nil], lastScan: completedOnePhoto
            )
        ),
        // U8 OFF：何も書かない
        SkyAlbumCoordinatorApplyScene(
            code: "U8", title: "OFF のときに取り消す",
            storeState: offState, records: [excluded(1)], photos: photos(1), checksLastScan: true,
            steps: [.operate(.restore(photo(1)))],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .off, record: trace([], attempts: 0, state: offState, records: [excluded(1)]),
                calls: [], events: [], title: nil, returned: [], operated: [nil]
            )
        ),
        // U9 ON・限定でも取り消す（記録だけの操作なので許可を見ない）。表示は needsPermission
        SkyAlbumCoordinatorApplyScene(
            code: "U9", title: "限定のときも取り消す",
            authorization: .limited, records: [excluded(1)], photos: photos(1), checksLastScan: true,
            steps: [.operate(.restore(photo(1)))],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .needsPermission(.limited), record: trace([nil], attempts: 1, records: [restoredNow(1)]),
                calls: [], events: [], title: nil, returned: [], operated: [nil]
            )
        ),
    ]

    /// 記録の消去の場面（X1〜X7）
    static let eraseScenes: [SkyAlbumCoordinatorApplyScene] = [
        // X1 ON・記録あり：開いて名前を写した後に消す。置き場ごと消え（状態の行は初期値＝OFF）、名前も消え、off。
        //   専用アルバムと写真には触れない（消去では呼ばない）。何も送らない（sky_album_enabled_changed も送らない）
        SkyAlbumCoordinatorApplyScene(
            code: "X1", title: "記録を消す",
            records: [added(1), excluded(2)], photos: photos(1, 2), albums: [.present(title: decidedTitle, members: members(1))],
            checksLastScan: true,
            steps: [.open, .operate(.erase)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .off, record: erased(), calls: [albumCall(1), existingCall(1, 2)], events: [], title: nil, returned: [],
                operated: [nil]
            )
        ),
        // X2 状態の行が読めない記録を消す：消せる（P9 の逃げ道）。off・error(store_unreadable) を 1 回（問4）・ログの行は 0 件
        SkyAlbumCoordinatorApplyScene(
            code: "X2", title: "状態の行が読めない記録を消す",
            records: [added(1)], errors: errors(loadState: .storeUnreadable), checksLastScan: true,
            steps: [.operate(.erase)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .off, record: erased(), calls: [], events: [.error(.storeUnreadable)], title: nil, returned: [],
                lines: [line(.storeUnreadable, 0)], operated: [nil]
            )
        ),
        // X3 状態の行は読めるが件数が読めない記録を消す：件数の読みで見分け、error(store_unreadable) を 1 回
        SkyAlbumCoordinatorApplyScene(
            code: "X3", title: "件数が読めない記録を消す",
            records: [added(1)], errors: errors(counts: .storeUnreadable), checksLastScan: true,
            steps: [.operate(.erase)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .off, record: erased(), calls: [], events: [.error(.storeUnreadable)], title: nil, returned: [],
                lines: [line(.storeUnreadable, 0)], operated: [nil]
            )
        ),
        // X4 置き場が無い（本機能を使ったことのない端末）：開かずに off・nil
        SkyAlbumCoordinatorApplyScene(
            code: "X4", title: "置き場が無いときに消す",
            storeState: .initial, checksLastScan: true,
            steps: [.operate(.erase)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .off, record: erased(), calls: [], events: [], title: nil, returned: [], operated: [nil]
            )
        ),
        // X5 消せない：記録は前のまま（名前の覚えも消さない）。storeUnavailable(保存の失敗)・error(unknown)・ログの行は 0 件
        SkyAlbumCoordinatorApplyScene(
            code: "X5", title: "消去の失敗",
            records: [added(1)], errors: errors(eraseAll: .saveFailed), photos: photos(1),
            albums: [.present(title: decidedTitle, members: members(1))], checksLastScan: true,
            steps: [.open, .operate(.erase)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .storeUnavailable(.saveFailed), record: trace([], attempts: 0, records: [added(1)]),
                calls: [albumCall(1), existingCall(1)], events: [.error(.unknown)], title: decidedTitle, returned: [],
                lines: [line(.saveFailed, 0)], operated: [.saveFailed]
            )
        ),
        // X6 新しい写真のスキャン中に消す：列に並ぶ前にスキャンを止め（p01 は途中で止まったで書かれ、止まったで閉じる）、
        //   止まった後に消す。最後の回も消える
        SkyAlbumCoordinatorApplyScene(
            code: "X6", title: "スキャン中に消す",
            photos: photos(1, 2), checksLastScan: true,
            steps: [.operateDuringScan(.erase)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .off, record: erased([nil], attempts: 1), calls: [ScanScript.scanTargetsCall, ScanScript.fetch(1)],
                events: [
                    .scanStarted(kind: .newPhotos, totalCount: 2), ScanScript.finished(.newPhotos, .stopped, pending: 1),
                ],
                title: nil, returned: [], operated: [nil]
            )
        ),
        // X7 OFF の間も消す（退会のときも呼ぶため。ON・OFF を見ない）
        SkyAlbumCoordinatorApplyScene(
            code: "X7", title: "OFF のときも消す",
            storeState: offState, records: [added(1)], checksLastScan: true,
            steps: [.operate(.erase)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .off, record: erased(), calls: [], events: [], title: nil, returned: [], operated: [nil]
            )
        ),
    ]

    /// 後半の全部の場面（外す → 取り消し → 消去の順。P 場面の allScenes には入れない）
    static var manageScenes: [SkyAlbumCoordinatorApplyScene] {
        removeScenes + restoreScenes + eraseScenes
    }

    // MARK: 候補の確認の場面（タスク15.6）

    /// 候補を読む場面（F1〜F8）
    static let reviewReadScenes: [SkyAlbumCoordinatorApplyScene] = [
        // F1 8 種の記録から候補を読む：ライブラリは新しい順（識別子の逆）。空は p07（外した）・p01、保留は p08（採った）・p02 の順。
        //   非該当・追加済み・除外・未処理は出さない。外した空も出す（7.4）。何も書かず・送らず、表示は件数の画面のまま
        SkyAlbumCoordinatorApplyScene(
            code: "F1", title: "候補を読む",
            records: reviewMix, photos: photos(8, 7, 6, 5, 4, 3, 2, 1), checksLastScan: true,
            steps: [.readReview],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(reviewMixCounts), record: trace([], attempts: 0, records: reviewMix),
                calls: [ScanScript.scanTargetsCall], events: [], title: nil, returned: [],
                reviewed: [.read(sky: [candidate(7, .dropped), candidate(1)], hold: [candidate(8, .adopted), candidate(2)])]
            )
        ),
        // F2 ライブラリに無い候補は出さない：p02（空）は記録にあるがライブラリに無い（消した・非表示にした）。並びは識別子の順と同じ
        SkyAlbumCoordinatorApplyScene(
            code: "F2", title: "ライブラリに無い候補は出さない",
            records: [plain(1), plain(2), hold(3)], photos: photos(1, 3), checksLastScan: true,
            steps: [.readReview],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(ScanScript.counts(sky: 2, hold: 1, awaitingReview: 3)),
                record: trace([], attempts: 0, records: [plain(1), plain(2), hold(3)]),
                calls: [ScanScript.scanTargetsCall], events: [], title: nil, returned: [],
                reviewed: [.read(sky: [candidate(1)], hold: [candidate(3)])]
            )
        ),
        // F3 状態の行が読めない：読まず、storeUnavailable にして理由を返す。受け身の読みなので送らない
        SkyAlbumCoordinatorApplyScene(
            code: "F3", title: "候補を読むときに状態の行が読めない",
            records: [plain(1)], errors: errors(loadState: .storeUnreadable), photos: photos(1), checksLastScan: true,
            steps: [.readReview],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .storeUnavailable(.storeUnreadable), record: trace([], attempts: 0, records: [plain(1)]),
                calls: [], events: [], title: nil, returned: [], reviewed: [.notRead(.storeUnreadable)]
            )
        ),
        // F4 記録の全部が読めない：写真の並びは読んだ後。空の一覧にせず、storeUnavailable にして理由を返す（送らない）
        SkyAlbumCoordinatorApplyScene(
            code: "F4", title: "候補の記録が読めない",
            records: [plain(1)], errors: errors(records: .storeUnreadable), photos: photos(1), checksLastScan: true,
            steps: [.readReview],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .storeUnavailable(.storeUnreadable), record: trace([], attempts: 0, records: [plain(1)]),
                calls: [ScanScript.scanTargetsCall], events: [], title: nil, returned: [], reviewed: [.notRead(.storeUnreadable)]
            )
        ),
        // F5 OFF：読まずに nil（写真の並びも読まない）
        SkyAlbumCoordinatorApplyScene(
            code: "F5", title: "OFF のときに候補を読む",
            storeState: offState, records: [plain(1)], photos: photos(1), checksLastScan: true,
            steps: [.readReview],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .off, record: trace([], attempts: 0, state: offState, records: [plain(1)]),
                calls: [], events: [], title: nil, returned: [], reviewed: [.notRead(nil)]
            )
        ),
        // F6 限定：写真の並びを読まずに許可の不足を返す。表示は needsPermission（送らない）
        SkyAlbumCoordinatorApplyScene(
            code: "F6", title: "限定のときに候補を読む",
            authorization: .limited, records: [plain(1)], photos: photos(1), checksLastScan: true,
            steps: [.readReview],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .needsPermission(.limited), record: trace([], attempts: 0, records: [plain(1)]),
                calls: [], events: [], title: nil, returned: [], reviewed: [.notRead(.permissionInsufficient(.limited))]
            )
        ),
        // F7 新しい写真のスキャン中に読む：列に並べずにすぐ nil。スキャンは p02 だけを判定して回し終える
        SkyAlbumCoordinatorApplyScene(
            code: "F7", title: "スキャン中に候補を読む",
            records: [plain(1)], photos: photos(1, 2), checksLastScan: true,
            steps: [.readReviewDuringScan],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 2, awaitingReview: 2)),
                record: trace([nil], attempts: 1, records: [plain(1), ScanScript.judged(2, .sky)]),
                calls: [ScanScript.scanTargetsCall, ScanScript.fetch(2)], events: scannedOnePhoto, title: nil, returned: [],
                lastScan: completedOnePhoto, reviewed: [.notRead(nil)]
            )
        ),
        // F8 写真の並びを読む直前に許可が限定へ下がる：門で止まった呼び出しが残り、許可の不足を返す。表示は needsPermission（送らない）
        SkyAlbumCoordinatorApplyScene(
            code: "F8", title: "候補を読む途中で許可が下がる",
            records: [plain(1)], photos: photos(1), callAction: .lowerBeforeScanTargets(.limited), checksLastScan: true,
            steps: [.readReview],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .needsPermission(.limited), record: trace([], attempts: 0, records: [plain(1)]),
                calls: [ScanScript.scanTargetsCall], events: [], title: nil, returned: [],
                reviewed: [.notRead(.permissionInsufficient(.limited))]
            )
        ),
    ]

    /// 1 枚の選択を書く場面（O1〜O9）
    static let reviewChoiceScenes: [SkyAlbumCoordinatorApplyScene] = [
        // O1 空を外す・保留を採る・外した空を元に戻す：押すたびに、その 1 枚の選択と係の時刻を 1 回で書く（状態の行は書かない）
        SkyAlbumCoordinatorApplyScene(
            code: "O1", title: "外す・採る・元に戻す",
            records: [plain(1), hold(2), droppedSky(3)], photos: photos(1, 2, 3), checksLastScan: true,
            steps: [.choose(photo(1), .dropped), .choose(photo(2), .adopted), .choose(photo(3), .undecided)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(ScanScript.counts(sky: 2, hold: 1, awaitingReview: 3)),
                record: trace(
                    [nil, nil, nil], attempts: 3,
                    records: [chosen(1, .sky, .dropped), chosen(2, .hold, .adopted), chosen(3, .sky, .undecided)]
                ),
                calls: [], events: [], title: nil, returned: [], chosen: [.recorded, .recorded, .recorded]
            )
        ),
        // O2 記録と同じ選択：書かずに recorded（記録はもうその選択）
        SkyAlbumCoordinatorApplyScene(
            code: "O2", title: "記録と同じ選択を書く",
            records: [droppedSky(1)], photos: photos(1), checksLastScan: true,
            steps: [.choose(photo(1), .dropped)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 1, awaitingReview: 1)), record: trace([], attempts: 0, records: [droppedSky(1)]),
                calls: [], events: [], title: nil, returned: [], chosen: [.recorded]
            )
        ),
        // O3 確認の候補でない写真（非該当・追加済み・除外・未処理・記録の無い p09）：どれも書かずに skipped
        SkyAlbumCoordinatorApplyScene(
            code: "O3", title: "候補でない写真の選択を書く",
            records: [nonSky(3), added(4), excluded(5), pendingRecord(6)], photos: photos(3, 4, 5, 6), checksLastScan: true,
            steps: [
                .choose(photo(3), .dropped), .choose(photo(4), .dropped), .choose(photo(5), .adopted),
                .choose(photo(6), .dropped), .choose(photo(9), .dropped),
            ],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(ScanScript.counts(sky: 2, nonSky: 1, added: 1, excluded: 1, pending: [.loadFailed: 1])),
                record: trace([], attempts: 0, records: [nonSky(3), added(4), excluded(5), pendingRecord(6)]),
                calls: [], events: [], title: nil, returned: [], chosen: [.skipped, .skipped, .skipped, .skipped, .skipped]
            )
        ),
        // O4 書けない：storeUnavailable(保存の失敗)・error(unknown)・ログの行は 1 枚
        SkyAlbumCoordinatorApplyScene(
            code: "O4", title: "選択の保存の失敗",
            records: [plain(1)], errors: errors(commit: .saveFailed), photos: photos(1), checksLastScan: true,
            steps: [.choose(photo(1), .dropped)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .storeUnavailable(.saveFailed), record: trace([], attempts: 1, records: [plain(1)]),
                calls: [], events: [.error(.unknown)], title: nil, returned: [], lines: [line(.saveFailed, 1)],
                chosen: [.failed(.saveFailed)]
            )
        ),
        // O5 その写真の記録が読めない：storeUnavailable・error(store_unreadable)・ログの行は 1 枚
        SkyAlbumCoordinatorApplyScene(
            code: "O5", title: "選ぶ写真の記録が読めない",
            records: [plain(1)], errors: errors(records: .storeUnreadable), photos: photos(1), checksLastScan: true,
            steps: [.choose(photo(1), .dropped)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .storeUnavailable(.storeUnreadable), record: trace([], attempts: 0, records: [plain(1)]),
                calls: [], events: [.error(.storeUnreadable)], title: nil, returned: [], lines: [line(.storeUnreadable, 1)],
                chosen: [.failed(.storeUnreadable)]
            )
        ),
        // O6 状態の行が読めない：storeUnavailable・error(store_unreadable)・ログの行は 0 件（係が最初に読む段）
        SkyAlbumCoordinatorApplyScene(
            code: "O6", title: "選択を書くときに状態の行が読めない",
            records: [plain(1)], errors: errors(loadState: .storeUnreadable), photos: photos(1), checksLastScan: true,
            steps: [.choose(photo(1), .dropped)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .storeUnavailable(.storeUnreadable), record: trace([], attempts: 0, records: [plain(1)]),
                calls: [], events: [.error(.storeUnreadable)], title: nil, returned: [], lines: [line(.storeUnreadable, 0)],
                chosen: [.failed(.storeUnreadable)]
            )
        ),
        // O7 新しい写真のスキャン中に書く：列に並べずにすぐ skipped。p01 は未決のまま、スキャンは p02 だけを判定して回し終える
        SkyAlbumCoordinatorApplyScene(
            code: "O7", title: "スキャン中に選択を書く",
            records: [plain(1)], photos: photos(1, 2), checksLastScan: true,
            steps: [.chooseDuringScan(photo(1), .dropped)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 2, awaitingReview: 2)),
                record: trace([nil], attempts: 1, records: [plain(1), ScanScript.judged(2, .sky)]),
                calls: [ScanScript.scanTargetsCall, ScanScript.fetch(2)], events: scannedOnePhoto, title: nil, returned: [],
                lastScan: completedOnePhoto, chosen: [.skipped]
            )
        ),
        // O8 OFF：何も書かずに skipped
        SkyAlbumCoordinatorApplyScene(
            code: "O8", title: "OFF のときに選択を書く",
            storeState: offState, records: [plain(1)], photos: photos(1), checksLastScan: true,
            steps: [.choose(photo(1), .dropped)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .off, record: trace([], attempts: 0, state: offState, records: [plain(1)]),
                calls: [], events: [], title: nil, returned: [], chosen: [.skipped]
            )
        ),
        // O9 ON・限定でも書く（記録だけの操作なので許可を見ない）。表示は needsPermission
        SkyAlbumCoordinatorApplyScene(
            code: "O9", title: "限定のときも選択を書く",
            authorization: .limited, records: [plain(1)], photos: photos(1), checksLastScan: true,
            steps: [.choose(photo(1), .dropped)],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .needsPermission(.limited), record: trace([nil], attempts: 1, records: [chosen(1, .sky, .dropped)]),
                calls: [], events: [], title: nil, returned: [], chosen: [.recorded]
            )
        ),
    ]

    /// 候補の確認の全部の場面（読む → 書くの順。P 場面と後半の場面の並びには入れない・タスク15.6）
    static var reviewScenes: [SkyAlbumCoordinatorApplyScene] {
        reviewReadScenes + reviewChoiceScenes
    }

    // MARK: 追加済みと除外の一覧を読む場面（タスク15.8）

    /// 一覧を読む場面（B1〜B8）。後半の場面と同じ 8 項目を見る。P・後半・候補の確認の並びには入れない（今の陽性対照を流さないため）。
    /// 括弧の中は案の「結果→表示の表」の行
    static let listReadScenes: [SkyAlbumCoordinatorApplyScene] = [
        // B1（R7）9 種の記録から一覧を読む：ライブラリは新しい順（識別子の逆）。追加済みは p08・p04（自動）・p02、除外は p09・p03 の順。
        //   空・保留・非該当・未処理は出さない。何も書かず・送らず、表示は件数の画面のまま
        SkyAlbumCoordinatorApplyScene(
            code: "B1", title: "一覧を読む",
            records: listMix, photos: photos(9, 8, 7, 6, 5, 4, 3, 2, 1), checksLastScan: true,
            steps: [.readLists],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(listMixCounts), record: trace([], attempts: 0, records: listMix),
                calls: [ScanScript.scanTargetsCall], events: [], title: nil, returned: [],
                listed: [.read(added: [photo(8), photo(4), photo(2)], autoAdded: [photo(4)], excluded: [photo(9), photo(3)])]
            )
        ),
        // B2（R7）ライブラリに無い写真は出さない：p02（追加済み）は非表示、p04（除外）は記録にあるがライブラリに無い（消した）。
        //   並びは識別子の順と同じ
        SkyAlbumCoordinatorApplyScene(
            code: "B2", title: "ライブラリに無い追加済みと除外は出さない",
            records: [added(1), added(2), excluded(3), excluded(4), autoAdded(5)], photos: photos(1, 3, 5),
            hiddenPhotos: photos(2), checksLastScan: true,
            steps: [.readLists],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(ScanScript.counts(sky: 5, added: 3, autoAdded: 1, excluded: 2)),
                record: trace([], attempts: 0, records: [added(1), added(2), excluded(3), excluded(4), autoAdded(5)]),
                calls: [ScanScript.scanTargetsCall], events: [], title: nil, returned: [],
                listed: [.read(added: [photo(1), photo(5)], autoAdded: [photo(5)], excluded: [photo(3)])]
            )
        ),
        // B3（R2）状態の行が読めない：読まず、storeUnavailable にして理由を返す。受け身の読みなので送らない
        SkyAlbumCoordinatorApplyScene(
            code: "B3", title: "一覧を読むときに状態の行が読めない",
            records: [added(1)], errors: errors(loadState: .storeUnreadable), photos: photos(1), checksLastScan: true,
            steps: [.readLists],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .storeUnavailable(.storeUnreadable), record: trace([], attempts: 0, records: [added(1)]),
                calls: [], events: [], title: nil, returned: [], listed: [.notRead(.storeUnreadable)]
            )
        ),
        // B4（R6）記録の全部が読めない：写真の並びは読んだ後。空の一覧にせず、storeUnavailable にして理由を返す（送らない）
        SkyAlbumCoordinatorApplyScene(
            code: "B4", title: "一覧の記録が読めない",
            records: [added(1)], errors: errors(records: .storeUnreadable), photos: photos(1), checksLastScan: true,
            steps: [.readLists],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .storeUnavailable(.storeUnreadable), record: trace([], attempts: 0, records: [added(1)]),
                calls: [ScanScript.scanTargetsCall], events: [], title: nil, returned: [], listed: [.notRead(.storeUnreadable)]
            )
        ),
        // B5（R3）OFF：読まずに nil（写真の並びも読まない）
        SkyAlbumCoordinatorApplyScene(
            code: "B5", title: "OFF のときに一覧を読む",
            storeState: offState, records: [added(1)], photos: photos(1), checksLastScan: true,
            steps: [.readLists],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .off, record: trace([], attempts: 0, state: offState, records: [added(1)]),
                calls: [], events: [], title: nil, returned: [], listed: [.notRead(nil)]
            )
        ),
        // B6（R4）限定：写真の並びを読まずに許可の不足を返す。表示は needsPermission（送らない）
        SkyAlbumCoordinatorApplyScene(
            code: "B6", title: "限定のときに一覧を読む",
            authorization: .limited, records: [added(1)], photos: photos(1), checksLastScan: true,
            steps: [.readLists],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .needsPermission(.limited), record: trace([], attempts: 0, records: [added(1)]),
                calls: [], events: [], title: nil, returned: [], listed: [.notRead(.permissionInsufficient(.limited))]
            )
        ),
        // B7（R1）新しい写真のスキャン中に読む：列に並べずにすぐ nil。スキャンは p02 だけを判定して回し終える
        SkyAlbumCoordinatorApplyScene(
            code: "B7", title: "スキャン中に一覧を読む",
            records: [added(1)], photos: photos(1, 2), checksLastScan: true,
            steps: [.readListsDuringScan],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .idle(counts(sky: 2, awaitingReview: 1, added: 1)),
                record: trace([nil], attempts: 1, records: [added(1), ScanScript.judged(2, .sky)]),
                calls: [ScanScript.scanTargetsCall, ScanScript.fetch(2)], events: scannedOnePhoto, title: nil, returned: [],
                lastScan: completedOnePhoto, listed: [.notRead(nil)]
            )
        ),
        // B8（R5）写真の並びを読む直前に許可が限定へ下がる：門で止まった呼び出しが残り、許可の不足を返す。表示は needsPermission（送らない）
        SkyAlbumCoordinatorApplyScene(
            code: "B8", title: "一覧を読む途中で許可が下がる",
            records: [added(1)], photos: photos(1), callAction: .lowerBeforeScanTargets(.limited), checksLastScan: true,
            steps: [.readLists],
            expected: SkyAlbumCoordinatorApplyExpectation(
                state: .needsPermission(.limited), record: trace([], attempts: 0, records: [added(1)]),
                calls: [ScanScript.scanTargetsCall], events: [], title: nil, returned: [],
                listed: [.notRead(.permissionInsufficient(.limited))]
            )
        ),
    ]

    /// 全部の場面（番号の順。P29〜P32 はタスク15.7 で足した）
    static var allScenes: [SkyAlbumCoordinatorApplyScene] {
        (deliverScenes + choiceScenes + stopScenes + libraryScenes).sorted { order($0.code) < order($1.code) }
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
            // 返り値は、確定の返り値と、後半の操作の返り値（タスク14.5 の後半）と、候補の読み書きの返り値（タスク15.6）と、
            // 一覧を読む口の返り値（タスク15.8）を全部見る
            if outcome.returned != expected.returned || outcome.operated != expected.operated
                || outcome.reviewed != expected.reviewed || outcome.chosen != expected.chosen
                || outcome.listed != expected.listed
            {
                found.append(line(scene, .returned))
            }
            if outcome.lines != expected.lines {
                found.append(line(scene, .lines))
            }
            // 最後の回は、後半の場面だけで見る（P 場面の項目は 7 つのまま）
            if scene.checksLastScan, outcome.lastScan != expected.lastScan {
                found.append(line(scene, .lastScan))
            }
            // 結果の覚えは、結果の覚えの場面だけで見る（タスク15.7。今の P・後半・候補の確認の場面の項目は変わらない）
            if scene.checksLastApplied, outcome.appliedAfterSteps != expected.appliedAfterSteps {
                found.append(line(scene, .lastApplied))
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
        let library = makeLibrary(
            photos: scene.photos, hiddenPhotos: scene.hiddenPhotos, authorization: scene.authorization, albums: scene.albums,
            createFails: scene.createFails, addFailure: scene.addFailure, removeFailure: scene.removeFailure,
            historyUnavailable: scene.historyUnavailable, historyUnavailableAfterWrite: scene.historyUnavailableAfterWrite
        )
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
        var operated: [SkyAlbumError?] = []
        var reviewed: [SkyReviewReadOutcome] = []
        var chosen: [SkyReviewChoiceOutcome] = []
        var appliedAfterSteps: [Int?] = []
        var listed: [SkyManageReadOutcome] = []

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
            case let .operate(operation):
                await operated.append(perform(operation, on: coordinator))
            case let .operateDuringScan(operation):
                if let outcome = await operateDuringScan(operation, coordinator: coordinator, library: library) {
                    operated.append(outcome)
                }
            case .readReview:
                await reviewed.append(coordinator.reviewCandidates())
            case let .choose(id, choice):
                await chosen.append(coordinator.recordReviewChoice(choice, for: id))
            case .readReviewDuringScan:
                if let outcome = await duringScan(coordinator: coordinator, library: library, { await $0.reviewCandidates() }) {
                    reviewed.append(outcome)
                }
            case let .chooseDuringScan(id, choice):
                let write: @Sendable @MainActor (any SkyAlbumCoordinatorUnderTest) async -> SkyReviewChoiceOutcome = {
                    await $0.recordReviewChoice(choice, for: id)
                }
                if let outcome = await duringScan(coordinator: coordinator, library: library, write) {
                    chosen.append(outcome)
                }
            case .scanNewPhotos:
                await ScanScript.wait(coordinator.startScan(.newPhotos), upTo: Script.streamTimeoutSeconds)
            case .disable:
                await coordinator.setEnabled(false)
            case .readLists:
                await listed.append(coordinator.manageLists())
            case .readListsDuringScan:
                if let outcome = await duringScan(coordinator: coordinator, library: library, { await $0.manageLists() }) {
                    listed.append(outcome)
                }
            }
            // 手の後の結果の覚え（タスク15.7。見るのは結果の覚えの場面だけ）
            appliedAfterSteps.append(coordinator.lastApplied)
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
            lines: log.lines,
            operated: operated,
            lastScan: coordinator.lastScan,
            reviewed: reviewed,
            chosen: chosen,
            appliedAfterSteps: appliedAfterSteps,
            listed: listed
        )
    }

    /// 場面の偽物の写真ライブラリを組む（写真・非表示の写真・許可・アルバムのはじめの様子・作る口・加える口・外す口・印の失敗）。
    /// P の流し手と、確認の画面の確定の台本（SkyAlbumReviewViewModelTests の K 場面）で使い回す（タスク15.7 で切り出した。P の振る舞いは変えない）
    static func makeLibrary(
        photos: [SkyPhotoID],
        hiddenPhotos: [SkyPhotoID] = [],
        authorization: SkyLibraryAuthorization = .authorized,
        albums: [SkyAlbumCoordinatorApplyAlbum],
        createFails: Bool = false,
        addFailure: SkyPhotoKitFailure? = nil,
        removeFailure: SkyPhotoKitFailure? = nil,
        historyUnavailable: Bool = false,
        historyUnavailableAfterWrite: Bool = false
    ) -> FakeSkyLibrary {
        let library = FakeSkyLibrary(photos: photos, hiddenPhotos: hiddenPhotos, authorization: authorization)
        // アルバムは写真アプリの操作として作る（許可の門を通らない・呼び出しに残らない）
        for album in albums {
            switch album {
            case let .present(title, members):
                library.makeAlbum(titled: title, members: members)
            case .deleted:
                let made = library.makeAlbum(titled: decidedTitle)
                library.deleteAlbum(made)
            }
        }
        var failures = library.failures
        if createFails {
            failures.createAlbum = .other
        }
        failures.add = addFailure
        failures.remove = removeFailure
        failures.historyUnavailable = historyUnavailable
        failures.historyUnavailableAfterWrite = historyUnavailableAfterWrite
        library.failures = failures
        return library
    }

    /// 新しい写真のスキャンを始め、1 枚目の取り出しの前の処理の中で候補の読み書きをする。読み書きが返るか 1 秒たったら放す。
    /// スキャンの終わりを待ってから、読み書きの終わりを待って返り値を返す（終わらなければ nil・タスク15.6。operateDuringScan と同じ形）
    @MainActor
    private static func duringScan<Value: Sendable>(
        coordinator: any SkyAlbumCoordinatorUnderTest,
        library: FakeSkyLibrary,
        _ operation: @escaping @Sendable @MainActor (any SkyAlbumCoordinatorUnderTest) async -> Value
    ) async -> Value? {
        let box = SkyAlbumCoordinatorReviewTaskBox<Value>()
        library.setImageFetchHook { _, fetchNumber in
            guard fetchNumber == 1 else {
                return
            }
            let task = Task { @MainActor in
                await operation(coordinator)
            }
            box.set(task)
            await waitReviewValue(task, into: box, upTo: Script.waitSeconds)
        }
        await ScanScript.wait(coordinator.startScan(.newPhotos), upTo: Script.streamTimeoutSeconds)
        guard let task = box.task else {
            return nil
        }
        await waitReviewValue(task, into: box, upTo: Script.streamTimeoutSeconds)
        return box.value
    }

    /// 候補の読み書きの Task が終わるか、seconds たつまで待つ。終わっていれば返り値を覚える（タスク15.6）
    private static func waitReviewValue<Value: Sendable>(
        _ task: Task<Value, Never>, into box: SkyAlbumCoordinatorReviewTaskBox<Value>, upTo seconds: TimeInterval
    ) async {
        let finished = SkyAlbumCoordinatorSignal()
        let watcher = Task {
            await box.setValue(task.value)
            finished.fire()
        }
        await finished.wait(upTo: seconds)
        watcher.cancel()
    }

    /// 後半の操作を 1 つ流し、返り値を返す（タスク14.5 の後半）
    @MainActor
    private static func perform(
        _ operation: SkyAlbumCoordinatorManageOperation, on coordinator: any SkyAlbumCoordinatorUnderTest
    ) async -> SkyAlbumError? {
        switch operation {
        case let .remove(id):
            await coordinator.removeFromAlbum(id)
        case let .restore(id):
            await coordinator.restoreExclusion(id)
        case .erase:
            await coordinator.eraseRecords()
        }
    }

    /// 新しい写真のスキャンを始め、1 枚目の取り出しの前の処理の中で後半の操作をする。操作が返るか 1 秒たったら放す。
    /// スキャンの終わりを待ってから、操作の終わりを待って返り値を返す（終わらなければ nil・タスク14.5 の後半）
    @MainActor
    private static func operateDuringScan(
        _ operation: SkyAlbumCoordinatorManageOperation,
        coordinator: any SkyAlbumCoordinatorUnderTest,
        library: FakeSkyLibrary
    ) async -> SkyAlbumError?? {
        let box = SkyAlbumCoordinatorManageTaskBox()
        library.setImageFetchHook { _, fetchNumber in
            guard fetchNumber == 1 else {
                return
            }
            let task = Task { @MainActor in
                await perform(operation, on: coordinator)
            }
            box.set(task)
            await waitOperation(task, into: box, upTo: Script.waitSeconds)
        }
        await ScanScript.wait(coordinator.startScan(.newPhotos), upTo: Script.streamTimeoutSeconds)
        guard let task = box.task else {
            return nil
        }
        await waitOperation(task, into: box, upTo: Script.streamTimeoutSeconds)
        return box.value
    }

    /// 後半の操作の Task が終わるか、seconds たつまで待つ。終わっていれば返り値を覚える（タスク14.5 の後半）
    private static func waitOperation(
        _ task: Task<SkyAlbumError?, Never>, into box: SkyAlbumCoordinatorManageTaskBox, upTo seconds: TimeInterval
    ) async {
        let finished = SkyAlbumCoordinatorSignal()
        let watcher = Task {
            await box.setValue(task.value)
            finished.fire()
        }
        await finished.wait(upTo: seconds)
        watcher.cancel()
    }

    /// アルバムを ID で読む呼び出しの、決めた回の前に呼ぶ処理を置く
    private static func installCallHook(_ action: SkyAlbumCoordinatorApplyCallAction?, library: FakeSkyLibrary) {
        guard let action else {
            return
        }
        let counter = SkyAlbumCoordinatorApplyCounter()
        if case let .lowerBeforeScanTargets(authorization) = action {
            // 最初のスキャンの範囲の読みの前に 1 回だけ下げる（タスク15.6。数えるのはスキャンの範囲の読みだけ）
            library.setCallHook { call in
                guard case .scanTargets = call, counter.next() == 1 else {
                    return
                }
                library.authorization = authorization
            }
            return
        }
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
            case .lowerBeforeScanTargets:
                // 上で別の処理を置いて戻るので、ここには来ない
                break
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

// MARK: - 渡した確定の分け方の表（タスク15.7）

/// 渡した確定の分け方の形（出口の結果と計画の加える写真の数から、成功・失敗・どちらでもない）
typealias SkyApplyVerdictDecider = @Sendable (_ result: SkyDeliveryResult, _ attempted: Int) -> SkyApplyVerdict

/// I 行：出口の結果（加わった・もう入っていた・失敗）と計画の加える写真の数から、分け方
struct SkyApplyVerdictRow {
    let code: String
    let title: String
    /// 加わった写真の番号
    let delivered: [Int]
    /// もう入っていた写真の番号
    let already: [Int]
    /// 止まった理由（nil なら失敗なし）
    let failure: SkyAlbumError?
    /// 計画の加える写真の数
    let attempted: Int
    let expected: SkyApplyVerdict

    /// 破れの文に出す名前
    var label: String {
        "\(code) \(title)"
    }
}

/// 渡した確定の分け方の表（I 行と流し手・タスク15.7。陽性対照は SkyAlbumCoordinatorPositiveControlTests の Z101〜Z104）
enum SkyApplyVerdictTable {
    /// 本物の分け方
    static let real: SkyApplyVerdictDecider = { result, attempted in
        SkyApplyVerdict.of(result, attempted: attempted)
    }

    /// 加える口が断った（other）
    private static let addOther = SkyAlbumError.addFailed(.other)

    /// I 行（I1〜I9）。期待は直に書く
    static let rows: [SkyApplyVerdictRow] = [
        SkyApplyVerdictRow(
            code: "I1", title: "全部加わった", delivered: [1, 2], already: [], failure: nil, attempted: 2, expected: .added(inAlbum: 2)
        ),
        SkyApplyVerdictRow(
            code: "I2", title: "もう入っていた写真がある", delivered: [1], already: [2], failure: nil, attempted: 2,
            expected: .added(inAlbum: 2)
        ),
        SkyApplyVerdictRow(
            code: "I3", title: "途中で失敗", delivered: [1], already: [], failure: addOther, attempted: 2,
            expected: .failed(notAdded: 1, reason: addOther)
        ),
        // P32 と同じ形（もう入っていた p01 があって、加える口が断る）
        SkyApplyVerdictRow(
            code: "I4", title: "もう入っていた写真があって失敗", delivered: [], already: [1], failure: addOther, attempted: 2,
            expected: .failed(notAdded: 1, reason: addOther)
        ),
        // T23：直後の印が読めず、読み直したら全部入っていた
        SkyApplyVerdictRow(
            code: "I5", title: "直後の印が読めず全部入っていた", delivered: [1, 2], already: [], failure: .historyUnavailable,
            attempted: 2, expected: .added(inAlbum: 2)
        ),
        SkyApplyVerdictRow(
            code: "I6", title: "何も入らず失敗なし", delivered: [], already: [], failure: nil, attempted: 0, expected: .nothing
        ),
        // 外した空だけの回で、記録に書けなかった
        SkyApplyVerdictRow(
            code: "I7", title: "外した空だけで記録の失敗", delivered: [], already: [], failure: .saveFailed, attempted: 0,
            expected: .nothing
        ),
        // T22：入ったが記録に書けなかった（出口は加わった写真を delivered に入れて返す）
        SkyApplyVerdictRow(
            code: "I8", title: "入ったが記録に書けない", delivered: [1, 2], already: [], failure: .saveFailed, attempted: 2,
            expected: .added(inAlbum: 2)
        ),
        SkyApplyVerdictRow(
            code: "I9", title: "何も入らず失敗", delivered: [], already: [], failure: addOther, attempted: 2,
            expected: .failed(notAdded: 2, reason: addOther)
        ),
    ]

    /// 行の出口の結果
    static func result(of row: SkyApplyVerdictRow) -> SkyDeliveryResult {
        SkyDeliveryResult(
            delivered: Set(row.delivered.map(SkyFixture.photo)), alreadyPresent: Set(row.already.map(SkyFixture.photo)),
            failure: row.failure
        )
    }

    /// 破れの文
    static func line(_ row: SkyApplyVerdictRow) -> String {
        "\(row.label)・分け方：期待と違う"
    }

    /// 表を流し、期待と違った行の破れを、行の順に返す（空なら守れている）
    static func problems(_ decide: SkyApplyVerdictDecider) -> [String] {
        rows.compactMap { row in
            decide(result(of: row), row.attempted) == row.expected ? nil : line(row)
        }
    }
}

// MARK: - 本物のテスト

/// 係の追加の確定のテスト（タスク14.5 の前半）と、外す・取り消し・消去のテスト（タスク14.5 の後半）と、
/// 候補の読み書きのテスト（タスク15.6）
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

    /// 確認の画面と同じ写真・並びで確定する台本と、計画の枚数の台本（P29〜P32・タスク15.7）
    @MainActor
    func testApplyLibraryScriptHolds() async {
        let scenes = SkyAlbumCoordinatorApplyScript.libraryScenes
        let problems = await SkyAlbumCoordinatorApplyScript.problems(scenes, SkyAlbumCoordinatorScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }

    /// 全部の P 場面の番号が重ならない（陽性対照の赤のマスが場面を見分けられるように）
    func testApplySceneCodesAreUnique() {
        let codes = SkyAlbumCoordinatorApplyScript.allScenes.map(\.code)
        XCTAssertEqual(Set(codes).count, codes.count)
    }

    /// アルバムから外す台本（R1〜R12・タスク14.5 の後半）
    @MainActor
    func testRemoveScriptHolds() async {
        let scenes = SkyAlbumCoordinatorApplyScript.removeScenes
        let problems = await SkyAlbumCoordinatorApplyScript.problems(scenes, SkyAlbumCoordinatorScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }

    /// 除外の取り消しの台本（U1〜U9・タスク14.5 の後半）
    @MainActor
    func testRestoreScriptHolds() async {
        let scenes = SkyAlbumCoordinatorApplyScript.restoreScenes
        let problems = await SkyAlbumCoordinatorApplyScript.problems(scenes, SkyAlbumCoordinatorScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }

    /// 記録の消去の台本（X1〜X7・タスク14.5 の後半）
    @MainActor
    func testEraseScriptHolds() async {
        let scenes = SkyAlbumCoordinatorApplyScript.eraseScenes
        let problems = await SkyAlbumCoordinatorApplyScript.problems(scenes, SkyAlbumCoordinatorScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }

    /// 後半の場面の番号が、後半どうしでも P 場面とも重ならない（陽性対照の赤のマスが場面を見分けられるように）
    func testManageSceneCodesAreUnique() {
        let codes = (SkyAlbumCoordinatorApplyScript.allScenes + SkyAlbumCoordinatorApplyScript.manageScenes).map(\.code)
        XCTAssertEqual(Set(codes).count, codes.count)
    }

    /// 候補を読む台本（F1〜F8・タスク15.6）
    @MainActor
    func testReviewReadScriptHolds() async {
        let scenes = SkyAlbumCoordinatorApplyScript.reviewReadScenes
        let problems = await SkyAlbumCoordinatorApplyScript.problems(scenes, SkyAlbumCoordinatorScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }

    /// 1 枚の選択を書く台本（O1〜O9・タスク15.6）
    @MainActor
    func testReviewChoiceScriptHolds() async {
        let scenes = SkyAlbumCoordinatorApplyScript.reviewChoiceScenes
        let problems = await SkyAlbumCoordinatorApplyScript.problems(scenes, SkyAlbumCoordinatorScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }

    /// 候補の確認の場面の番号が、候補の確認どうしでも、P 場面とも後半の場面とも重ならない（タスク15.6）。
    /// 結果の覚えの場面（P33〜P38・タスク15.7）も入れる
    func testReviewSceneCodesAreUnique() {
        let script = SkyAlbumCoordinatorApplyScript.self
        let codes = (script.allScenes + script.manageScenes + script.reviewScenes + script.appliedScenes).map(\.code)
        XCTAssertEqual(Set(codes).count, codes.count)
    }

    /// 確定の結果の覚えの台本（P33〜P38・タスク15.7。P39〜P41 はタスク15.8、P42〜P46 はその後の画面の直し、P47 はタスク18.2 で足した）
    @MainActor
    func testApplyResultScriptHolds() async {
        let scenes = SkyAlbumCoordinatorApplyScript.appliedScenes
        let problems = await SkyAlbumCoordinatorApplyScript.problems(scenes, SkyAlbumCoordinatorScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }

    /// 追加済みと除外の一覧を読む台本（B1〜B8・タスク15.8）
    @MainActor
    func testListReadScriptHolds() async {
        let scenes = SkyAlbumCoordinatorApplyScript.listReadScenes
        let problems = await SkyAlbumCoordinatorApplyScript.problems(scenes, SkyAlbumCoordinatorScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }

    /// 一覧を読む場面の番号が、一覧どうしでも、ほかの全部の場面とも重ならない（タスク15.8）
    func testListReadSceneCodesAreUnique() {
        let script = SkyAlbumCoordinatorApplyScript.self
        let codes = (script.allScenes + script.manageScenes + script.reviewScenes + script.appliedScenes + script.listReadScenes)
            .map(\.code)
        XCTAssertEqual(Set(codes).count, codes.count)
    }

    /// 渡した確定の分け方の表（I1〜I9・タスク15.7）：本物の分け方では、どの行も期待どおり
    func testApplyVerdictTableHolds() {
        let rows = SkyApplyVerdictTable.rows
        let problems = SkyApplyVerdictTable.problems(SkyApplyVerdictTable.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: rows.map(\.code), problems: problems), [])
    }
}
