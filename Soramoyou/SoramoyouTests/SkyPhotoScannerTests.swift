//
//  SkyPhotoScannerTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムのスキャンの台本のテスト（Kiro sky-photo-auto-album タスク11.2・タスク11.3・タスク11.4・要件16.10）
//
//  - 台本（SkyScannerScript）は場面ごとに、偽物の写真ライブラリ・判定・記録・端末の状態を組んでスキャンを流し、
//    7 つの項目（① 最後の記録 ② 保存のまとめ方 ③ 読み取りの呼び出し ④ 書かない ⑤ 同時に判定した数 ⑥ 流れ
//    ⑦ 知らせの受け取りを外す）を期待と比べる。⑦ は、走り終えた後に端末の状態の流れが 1 本も残っていないこと（タスク11.4）
//  - 陽性対照（SkyPhotoScannerPositiveControlTests）も同じ台本を流す（台本の写しを作らない）。破れの文は「場面：項目：違う」。
//    上限の時間までに流れが閉じなかった場面は、項目の後ろに「場面：流れが閉じない」を足す
//  - 期待は直に書く（スキャンと同じ計算で期待を作らない）。時計は止まった時計（どの場面でも同じ時刻を返す）
//  - 対象の並びが識別子の順と違う場面を置く（並べ替える作りを赤にするため）
//  - 未処理（タスク11.3）は場面12〜15 で見る。未処理の件数（理由ごと）は ⑥ の進み具合の中で比べる。
//    完了する場面の期待は「判定した数＋未処理の合計＝総数」で検算してある
//  - 場面16 は、合わせた記録が今の記録と等しくても書くこと（書かない条件を記録の等しさで決めないこと・タスク11.3）を見る
//  - 止める・一時止める（タスク11.4）は場面13・17〜36 で見る（31〜36 はテストの後の突き合わせで足した。
//    36 は、先に知らせの流れを取ってから温度を読む順を見る）。
//    止める操作は、取り出しの前に呼ぶ処理（何枚目かを決めて）か、流れてきた段階への反応（pausedThermal を受けて温度を下げる・
//    中断するなど）か、規則で始め直す前（場面31）で行う。どれも、操作がスキャンに受け付けられてから
//    次へ進む形にしてある（係の pause()・stop() はその場で受け付ける。端末の状態の知らせは、偽物の SkyScannerConditions が
//    読み手の受け取りを待つ）。止める知らせの時点で判定中の写真が、時間によらずに決まる場面だけを置く
//  - 待ちには全部上限を付ける（1 秒・waitSeconds）。本物は上限に当たらない。壊した作りで流れが閉じないときは、最後の操作から
//    1 秒で打ち切り、片付けの前に、その時点の記録・保存・呼び出し・流れ・知らせの流れの数を写して比べる（時間によらない形）
//  - ④ はアルバムを置いた場面（1・6・15）だけで、⑤ は同時数の場面（5）だけで見る（⑤ は時間の安全網が要るため）
//  - 同時に 1 枚の場面は ③ の並びまで比べる。同時に 2 枚以上の場面（5・29・30）は、並びを見ずに中身だけを比べる
//  - テストのモジュールで共有する名前は SkyScanner で始める（ほかのタスクのテストと名前をぶつけないため）
//

import Foundation
@testable import Soramoyou
import XCTest

// MARK: - テストで流すスキャンの口

/// テストで流すスキャン（本物と、陽性対照の壊した作りを、同じ台本に流すための口）
protocol SkyScannerUnderTest: Sendable {
    func start(kind: SkyScanKind, targets: [SkyPhotoID]) async -> AsyncStream<SkyScanProgress>
    /// 利用者の中断（タスク11.4）
    func pause() async
    /// 係が止める（背面・OFF。タスク11.4）
    func stop() async
}

/// 本物のスキャンも、テストの口で呼べるようにする（actor に隔離された口は、外から await で呼ぶ）
extension SkyPhotoScanner: SkyScannerUnderTest {}

/// スキャンに渡す偽物の一式
///
/// - 本物には library を読み取りの口としてだけ渡す（アルバムの口は渡さない・要件5.10）
/// - 壊した作りは、同じ library をアルバムの口としても使える（アルバムに書く作りを赤にするため）
/// - 端末の状態は、知らせの受け取りを待てる台本用の偽物（SkyScannerConditions・タスク11.4）
struct SkyScannerPorts: Sendable {
    let library: FakeSkyLibrary
    let classifier: FakeSkyClassifier
    let store: FakeSkyRecordStore
    let conditions: SkyScannerConditions
    let policy: SkyScanPolicy
    let now: @Sendable () -> Date
}

/// 偽物の一式から、テストで流すスキャンを組む
typealias SkyScannerFactory = @Sendable (SkyScannerPorts) -> any SkyScannerUnderTest

// MARK: - 台本の項目と場面

/// 台本で比べる項目（破れの文に出す名前つき。並びは破れを集める順）
enum SkyScannerItem: Int, CaseIterable, Sendable {
    case records = 1
    case commits
    case fetches
    case writes
    case overlap
    case progress
    case listening

    /// 破れの文に出す名前
    var label: String {
        switch self {
        case .records: "① 最後の記録"
        case .commits: "② 保存のまとめ方"
        case .fetches: "③ 読み取りの呼び出し"
        case .writes: "④ 書かない"
        case .overlap: "⑤ 同時に判定した数"
        case .progress: "⑥ 流れ"
        case .listening: "⑦ 知らせの受け取りを外す"
        }
    }
}

/// 場面の中でテストが行う操作（タスク11.4）。並べた順に 1 つずつ行い、どれもスキャンが受け付けてから次へ進む
enum SkyScannerAction: Sendable {
    /// 係の pause()（利用者の中断）
    case pause
    /// 係の stop()（背面・OFF）
    case stop
    /// 端末の状態の知らせを流す（スキャンが受け取り終えるまで待つ）
    case send(SkyDeviceConditionEvent)
    /// ここから保存を error で失敗させる
    case failCommits(SkyAlbumError)
    /// 進み具合の流れを手放す（読む処理を止める）。取り出しの前に呼ぶ処理の中では、
    /// その取り出しの子の処理が取り消されるまで待つ（取り消されなければ上限で進む）。
    /// 流れてきた段階への反応の中で使うと、読む処理が自分を止める（その後に届く進み具合は数えない・場面34）
    case release
}

/// 流れてきた段階への反応（その段階が初めて流れてきたときに 1 回だけ、操作を行う）
struct SkyScannerReaction: Sendable {
    let phase: SkyScanPhase
    let actions: [SkyScannerAction]
}

/// 取り出しの前に呼ぶ処理の種類（場面ごとに 1 つ）
enum SkyScannerHook: Sendable {
    /// 何もしない
    case none
    /// 取り出しの重なりを数える（場面5）。重なりが上限＋1 になったらすぐ放し、ならなければ時間の安全網で放す
    case overlapGauge
    /// number 枚目を取り出す前に、ほかの書き手として記録を 1 件書く（場面7。確認の画面が除外を書いた）
    case writeBeforeFetch(number: Int, record: SkyPhotoRecord)
    /// number 枚目を取り出す前から、保存を error で失敗させる（場面10）
    case commitFailsFromFetch(number: Int, error: SkyAlbumError)
    /// number 枚目を取り出す前に、偽物の許可を authorization に下げる（場面13。その 1 枚から、取り出しが許可の不足になる）
    case lowersPermissionBeforeFetch(number: Int, authorization: SkyLibraryAuthorization)
    /// number 枚目を取り出す前に、操作を順に行う（タスク11.4）。その写真は操作の間ずっと判定中のまま
    case actionsBeforeFetch(number: Int, actions: [SkyScannerAction])
    /// 2 枚目の取り出しが来たら、その中で操作を行う。来た取り出しの全部を、操作が済むまで待たせる（場面29。上限つき）
    case actionsWhenPaired([SkyScannerAction])
    /// p01 の取り出しは、2 枚目の取り出しが来るまで待ってから偽物の許可を authorization に下げる。
    /// ほかの取り出しは、自分の子の処理が取り消されるまで待つ（場面30。どちらも上限つき）
    case lowersPermissionWhenPaired(SkyLibraryAuthorization)
}

/// 場面の期待
struct SkyScannerExpectation: Sendable {
    /// ① 流し終えた後の記録の全部
    var records: [SkyPhotoRecord]
    /// ② 反映された保存ごとの写真の集合（state は無く、removals は空であること）
    var commits: [Set<SkyPhotoID>]
    /// ③ 写真ライブラリに来た呼び出しの全部
    var calls: [FakeSkyLibraryCall]
    /// ⑥ 流れてきた進み具合の全部（規則で始め直す場面は、1 回目と 2 回目をつなげたもの。
    /// start を重ねた場面の 2 つ目の流れは、何も流さずに閉じることを別に見る）
    var progress: [SkyScanProgress]
    /// ⑤ 同時に取り出した数の最大（測る場面だけ）
    var maxOverlap: Int?
}

/// 台本の場面
struct SkyScannerScene: Sendable {
    let number: Int
    let title: String
    let kind: SkyScanKind
    /// ライブラリの写真（新しい順。番号で書く）
    let library: [Int]
    /// スキャンに渡す対象（番号で書く。並びに意味がある）
    let targets: [Int]
    /// はじめの記録
    let records: [SkyPhotoRecord]
    /// 専用アルバムの中身（nil ならアルバムなし。あれば記録の状態にアルバム ID を入れる）
    let albumMembers: Set<Int>?
    let policy: SkyScanPolicy
    /// 判定の長辺（取り出しの長辺にこの値が使われるか）
    let inputLongSide: Int
    /// 写真ごとの判定の区分（決めていない写真は空）
    let verdicts: [Int: SkyVerdict]
    /// 判定器が投げる写真
    let classifierFailures: Set<Int>
    /// 写真ごとの取り出しの決め方（決めていない写真は取り出せる）
    let imageOutcomes: [Int: FakeSkyImageOutcome]
    let hook: SkyScannerHook
    /// はじめから記録を読めなくする（場面11）
    let recordsError: SkyAlbumError?
    /// 端末のはじめの温度（タスク11.4）
    let thermal: SkyThermalLevel
    /// 最初に知らせの流れを取ったときに変わる温度（知らせは送らない。流れを取る前に起きた変化の形。nil なら変えない・場面36）
    let thermalWhenSubscribed: SkyThermalLevel?
    /// 流れてきた段階への反応（タスク11.4）
    let reactions: [SkyScannerReaction]
    /// 流れが閉じたら、規則（タスク10.2 の scanTargets）で記録とライブラリから対象を出し直し、同じスキャンで始め直す（場面17・31）
    let restartsWithRules: Bool
    /// 規則で始め直す場面で、1 回目の流れが閉じた後・始め直す前に行う操作（場面31。走っていないときの pause()・stop()）
    let actionsBetweenRuns: [SkyScannerAction]
    /// 1 つ目の流れを読む前に、もう一度 start を呼ぶ（場面28）
    let startsTwice: Bool
    let expected: SkyScannerExpectation

    /// 破れの文に出す場面の名前
    var label: String {
        "場面\(number) \(title)"
    }
}

// MARK: - 台本

/// スキャンの台本（本物にも、壊した作りにも同じものを流す）
enum SkyScannerScript {
    /// 止まった時計の時刻（どの場面でも同じ。見本の日時 0 と違える）
    static let clock = SkyFixture.date(1000)

    /// 場面7 で、ほかの書き手（確認の画面）が除外を書いた時刻
    static let otherWriterDate = SkyFixture.date(10)

    /// 場面5：この数まで重なったら、待たせている取り出しをすぐ放す（上限は 2）
    static let overlapRelease = 3

    /// 場面5：重ならなければ、この秒数で放す（時間の安全網）
    static let overlapWaitSeconds: TimeInterval = 1

    /// タスク11.4 で足した待ちの上限（知らせの受け取り・2 枚目の取り出し・子の処理の取り消し・最後の操作の後に流れが閉じるまで）。
    /// 本物はどれにも当たらない。当たるのは壊した作りだけで、当たっても結果は時間によらない（その時点の写しで比べる）
    static let waitSeconds: TimeInterval = 1

    /// 流れが閉じるのを待つ上限（壊した作りが流れを閉じ忘れても止まらないため）。操作のある場面は、最後の操作から waitSeconds でも打ち切る
    static let streamTimeoutSeconds: TimeInterval = 20

    /// 本物のスキャンを組む
    static let real: SkyScannerFactory = { ports in
        SkyPhotoScanner(
            reader: ports.library, classifier: ports.classifier, store: ports.store,
            conditions: ports.conditions, policy: ports.policy, now: ports.now
        )
    }

    /// 台本を流し、期待と違った場面と項目の破れを、場面の順・項目の順に返す（空なら守れている）
    static func problems(_ make: SkyScannerFactory) async -> [String] {
        var found: [String] = []
        for scene in scenes {
            found += await problems(in: scene, make)
        }
        return found
    }

    /// 破れの文（「場面：項目：違う」の形）
    static func problem(_ scene: SkyScannerScene, _ item: SkyScannerItem) -> String {
        "\(scene.label)：\(item.label)：違う"
    }

    /// 場面の番号から破れの文を作る（陽性対照の期待を書くため。番号の場面が無ければ、そのことを文にする）
    static func problem(scene number: Int, _ item: SkyScannerItem) -> String {
        guard let scene = scenes.first(where: { $0.number == number }) else {
            return "場面\(number)：台本に無い"
        }
        return problem(scene, item)
    }

    /// 流れが閉じなかった場面の破れの文（陽性対照の期待を書くため。番号の場面が無ければ、そのことを文にする）
    static func hangProblem(scene number: Int) -> String {
        guard let scene = scenes.first(where: { $0.number == number }) else {
            return "場面\(number)：台本に無い"
        }
        return "\(scene.label)：流れが閉じない"
    }

    // MARK: 場面

    /// 台本の場面（番号の順）
    static let scenes: [SkyScannerScene] = [
        // 1 並びどおり：対象の並び（識別子の順と違える）のまま判定し、空・保留・非該当を 1 回でまとめて保存する。
        //   アルバムを置き、書かないことも見る
        scene(
            1, "並びどおり",
            library: [2, 3, 1], album: [], commitEvery: 100,
            verdicts: [2: .sky, 3: .hold, 1: .nonSky],
            expected: SkyScannerExpectation(
                records: [fresh(1, .nonSky), fresh(2, .sky), fresh(3, .hold)],
                commits: [ids(1, 2, 3)],
                calls: [fetch(2), fetch(3), fetch(1)],
                progress: [
                    progress(.initial, total: 3, judged: 3, sky: 1, hold: 1, nonSky: 1, .running),
                    progress(.initial, total: 3, judged: 3, sky: 1, hold: 1, nonSky: 1, .completed),
                ]
            )
        ),
        // 2 小分け：7 枚を 3 枚ごと（3・3・1）に保存する。余りの窓も保存する
        scene(
            2, "小分け",
            library: Array(1 ... 7), commitEvery: 3,
            expected: SkyScannerExpectation(
                records: (1 ... 7).map { fresh($0, .sky) },
                commits: [ids(1, 2, 3), ids(4, 5, 6), ids(7)],
                calls: (1 ... 7).map { fetch($0) },
                progress: [
                    progress(.initial, total: 7, judged: 3, sky: 3, hold: 0, nonSky: 0, .running),
                    progress(.initial, total: 7, judged: 6, sky: 6, hold: 0, nonSky: 0, .running),
                    progress(.initial, total: 7, judged: 7, sky: 7, hold: 0, nonSky: 0, .running),
                    progress(.initial, total: 7, judged: 7, sky: 7, hold: 0, nonSky: 0, .completed),
                ]
            )
        ),
        // 3 割り切れる：6 枚を 3 枚ごと。最後に空の保存をしない
        scene(
            3, "割り切れる",
            library: Array(1 ... 6), commitEvery: 3,
            expected: SkyScannerExpectation(
                records: (1 ... 6).map { fresh($0, .sky) },
                commits: [ids(1, 2, 3), ids(4, 5, 6)],
                calls: (1 ... 6).map { fetch($0) },
                progress: [
                    progress(.initial, total: 6, judged: 3, sky: 3, hold: 0, nonSky: 0, .running),
                    progress(.initial, total: 6, judged: 6, sky: 6, hold: 0, nonSky: 0, .running),
                    progress(.initial, total: 6, judged: 6, sky: 6, hold: 0, nonSky: 0, .completed),
                ]
            )
        ),
        // 4 対象が空：何も取り出さず保存せず、completed だけを流す（ライブラリに写真があっても見ない）
        scene(
            4, "対象が空",
            library: [1], targets: [], commitEvery: 100,
            expected: SkyScannerExpectation(
                records: [],
                commits: [],
                calls: [],
                progress: [
                    progress(.initial, total: 0, judged: 0, sky: 0, hold: 0, nonSky: 0, .completed),
                ]
            )
        ),
        // 5 同時数：4 枚を同時に 2 枚まで。取り出しの重なりの最大が 2（並びは比べない）
        scene(
            5, "同時数",
            library: Array(1 ... 4), maxConcurrent: 2, commitEvery: 100, hook: .overlapGauge,
            expected: SkyScannerExpectation(
                records: (1 ... 4).map { fresh($0, .sky) },
                commits: [ids(1, 2, 3, 4)],
                calls: (1 ... 4).map { fetch($0) },
                progress: [
                    progress(.initial, total: 4, judged: 4, sky: 4, hold: 0, nonSky: 0, .running),
                    progress(.initial, total: 4, judged: 4, sky: 4, hold: 0, nonSky: 0, .completed),
                ],
                maxOverlap: 2
            )
        ),
        // 6 関係と選択を保つ：再スキャン。除外・手の追加済み・自動の追加済み・採った保留・古い版と印。
        //   判定は今の版に置き換わり、関係と確認の選択は残り、印は下りる（タスク10.3）。アルバムを置き、書かないことも見る
        scene(
            6, "関係と選択を保つ",
            kind: .rescan, library: Array(1 ... 5),
            records: [
                SkyFixture.record(
                    1, SkyFixture.judged(.sky, version: SkyFixture.olderVersion),
                    membership: .excluded, reviewChoice: .dropped
                ),
                SkyFixture.record(
                    2, SkyFixture.judged(.sky, version: SkyFixture.olderVersion),
                    membership: .added(automatically: false)
                ),
                SkyFixture.record(
                    3, SkyFixture.judged(.sky, highConfidence: true, version: SkyFixture.olderVersion),
                    membership: .added(automatically: true)
                ),
                SkyFixture.record(4, SkyFixture.judged(.hold, version: SkyFixture.olderVersion), reviewChoice: .adopted),
                SkyFixture.record(5, SkyFixture.judged(.nonSky, version: SkyFixture.olderVersion), needsRejudge: true),
            ],
            album: [2, 3], commitEvery: 100,
            verdicts: [1: .sky, 2: .sky, 3: .sky, 4: .hold, 5: .sky],
            expected: SkyScannerExpectation(
                records: [
                    SkyFixture.record(1, SkyFixture.judged(.sky), membership: .excluded, reviewChoice: .dropped, updatedAt: clock),
                    SkyFixture.record(2, SkyFixture.judged(.sky), membership: .added(automatically: false), updatedAt: clock),
                    SkyFixture.record(3, SkyFixture.judged(.sky), membership: .added(automatically: true), updatedAt: clock),
                    SkyFixture.record(4, SkyFixture.judged(.hold), reviewChoice: .adopted, updatedAt: clock),
                    SkyFixture.record(5, SkyFixture.judged(.sky), updatedAt: clock),
                ],
                commits: [ids(1, 2, 3, 4, 5)],
                calls: (1 ... 5).map { fetch($0) },
                progress: [
                    progress(.rescan, total: 5, judged: 5, sky: 4, hold: 1, nonSky: 0, .running),
                    progress(.rescan, total: 5, judged: 5, sky: 4, hold: 1, nonSky: 0, .completed),
                ]
            )
        ),
        // 7 途中で変わった関係を戻さない：新しい写真の判定。4 枚を 2 枚ごと。
        //   3 枚目を取り出す前に、ほかの書き手（確認の画面）が 4 枚目（今の版・編集の印つき）を除外に書く。
        //   4 枚目は除外と外した選択のまま、判定と時刻だけが置き換わる。② の 2 つ目は、そのほかの書き手の保存
        scene(
            7, "途中で変わった関係を戻さない",
            kind: .newPhotos, library: Array(1 ... 4),
            records: [SkyFixture.record(4, SkyFixture.judged(.sky), needsRejudge: true)],
            commitEvery: 2,
            hook: .writeBeforeFetch(
                number: 3,
                record: SkyFixture.record(
                    4, SkyFixture.judged(.sky), membership: .excluded, reviewChoice: .dropped,
                    needsRejudge: true, updatedAt: otherWriterDate
                )
            ),
            expected: SkyScannerExpectation(
                records: [
                    fresh(1, .sky), fresh(2, .sky), fresh(3, .sky),
                    SkyFixture.record(4, SkyFixture.judged(.sky), membership: .excluded, reviewChoice: .dropped, updatedAt: clock),
                ],
                commits: [ids(1, 2), ids(4), ids(3, 4)],
                calls: (1 ... 4).map { fetch($0) },
                progress: [
                    progress(.newPhotos, total: 4, judged: 2, sky: 2, hold: 0, nonSky: 0, .running),
                    progress(.newPhotos, total: 4, judged: 4, sky: 4, hold: 0, nonSky: 0, .running),
                    progress(.newPhotos, total: 4, judged: 4, sky: 4, hold: 0, nonSky: 0, .completed),
                ]
            )
        ),
        // 8 渡された対象を選び直さない：今の版で判定済み（印なし）の写真も、渡されたら判定する。
        //   並びは識別子の順と違える
        scene(
            8, "渡された対象を選び直さない",
            library: [3, 1, 2],
            records: [
                SkyFixture.record(1, SkyFixture.judged(.sky)),
                SkyFixture.record(2, SkyFixture.judged(.nonSky)),
            ],
            commitEvery: 100,
            verdicts: [3: .sky, 1: .nonSky, 2: .sky],
            expected: SkyScannerExpectation(
                records: [
                    SkyFixture.record(1, SkyFixture.judged(.nonSky), updatedAt: clock),
                    SkyFixture.record(2, SkyFixture.judged(.sky), updatedAt: clock),
                    fresh(3, .sky),
                ],
                commits: [ids(1, 2, 3)],
                calls: [fetch(3), fetch(1), fetch(2)],
                progress: [
                    progress(.initial, total: 3, judged: 3, sky: 2, hold: 0, nonSky: 1, .running),
                    progress(.initial, total: 3, judged: 3, sky: 2, hold: 0, nonSky: 1, .completed),
                ]
            )
        ),
        // 9 取り出しの引数：長辺は判定の値（512）、縮小版は進め方の値（許さない）。既定の値（768・許す）に隠れないようにする
        scene(
            9, "取り出しの引数",
            library: [1, 2], commitEvery: 100, acceptsDegraded: false, inputLongSide: 512,
            expected: SkyScannerExpectation(
                records: [fresh(1, .sky), fresh(2, .sky)],
                commits: [ids(1, 2)],
                calls: [fetch(1, longSide: 512, acceptsDegraded: false), fetch(2, longSide: 512, acceptsDegraded: false)],
                progress: [
                    progress(.initial, total: 2, judged: 2, sky: 2, hold: 0, nonSky: 0, .running),
                    progress(.initial, total: 2, judged: 2, sky: 2, hold: 0, nonSky: 0, .completed),
                ]
            )
        ),
        // 10 保存できない：5 枚を 2 枚ごと。2 回目の保存で空き容量の不足。
        //   1 つ目の窓だけが残り、その場で stopped(空き容量の不足) を流す。5 枚目は取り出さない
        scene(
            10, "保存できない",
            library: Array(1 ... 5), commitEvery: 2,
            hook: .commitFailsFromFetch(number: 3, error: .storageFull),
            expected: SkyScannerExpectation(
                records: [fresh(1, .sky), fresh(2, .sky)],
                commits: [ids(1, 2)],
                calls: (1 ... 4).map { fetch($0) },
                progress: [
                    progress(.initial, total: 5, judged: 2, sky: 2, hold: 0, nonSky: 0, .running),
                    progress(.initial, total: 5, judged: 2, sky: 2, hold: 0, nonSky: 0, .stopped(.storageFull)),
                ]
            )
        ),
        // 11 記録を読めない：3 枚を 2 枚ごと。1 つ目の窓を判定した後で読めず、保存せずに stopped(読めない) を流す。
        //   前の記録（古い版の除外）はそのまま残り、3 枚目は取り出さない
        scene(
            11, "記録を読めない",
            library: Array(1 ... 3),
            records: [
                SkyFixture.record(
                    2, SkyFixture.judged(.sky, version: SkyFixture.olderVersion),
                    membership: .excluded, reviewChoice: .dropped
                ),
            ],
            commitEvery: 2, recordsError: .storeUnreadable,
            expected: SkyScannerExpectation(
                records: [
                    SkyFixture.record(
                        2, SkyFixture.judged(.sky, version: SkyFixture.olderVersion),
                        membership: .excluded, reviewChoice: .dropped
                    ),
                ],
                commits: [],
                calls: [fetch(1), fetch(2)],
                progress: [
                    progress(.initial, total: 3, judged: 0, sky: 0, hold: 0, nonSky: 0, .stopped(.storeUnreadable)),
                ]
            )
        ),
        // 12 取り出せない写真と判定器の失敗：再スキャン。同時に 1 枚・10 枚ごと・アルバムなし。
        //   端末に無い（p05・p02）・取り出しの失敗（p04）・判定器が投げる（p03）写真は、理由を付けた未処理にして、
        //   止めずにほかの写真の判定を続ける（要件6.2・6.3・タスク11.3）。判定器が投げた写真の理由は「取り出しの失敗」。
        //   p05・p04・p03 は記録が無いので、新しい未処理の記録を書く（時刻は止まった時計）。
        //   p02 は古い版で判定済みの記録のまま残し、書かない（規則が記録をそのまま返すので書き直さない）が、
        //   この回の未処理（端末に無い）として数える。判定した数 2＋未処理 4＝総数 6
        scene(
            12, "取り出せない写真と判定器の失敗",
            kind: .rescan, library: [6, 5, 4, 3, 2, 1],
            records: [SkyFixture.record(2, SkyFixture.judged(.sky, version: SkyFixture.olderVersion))],
            commitEvery: 10,
            verdicts: [6: .sky, 1: .hold],
            classifierFailures: [3],
            imageOutcomes: [5: .inCloudOnly, 4: .failed(.loadFailed(.other)), 2: .inCloudOnly],
            expected: SkyScannerExpectation(
                records: [
                    SkyFixture.record(1, SkyFixture.judged(.hold), updatedAt: clock),
                    SkyFixture.record(2, SkyFixture.judged(.sky, version: SkyFixture.olderVersion)),
                    freshPending(3, .loadFailed),
                    freshPending(4, .loadFailed),
                    freshPending(5, .iCloudOnly),
                    SkyFixture.record(6, SkyFixture.judged(.sky), updatedAt: clock),
                ],
                commits: [ids(1, 3, 4, 5, 6)],
                calls: [fetch(6), fetch(5), fetch(4), fetch(3), fetch(2), fetch(1)],
                progress: [
                    progress(
                        .rescan, total: 6, judged: 2, sky: 1, hold: 1, nonSky: 0,
                        pending: [.iCloudOnly: 2, .loadFailed: 2], .running
                    ),
                    progress(
                        .rescan, total: 6, judged: 2, sky: 1, hold: 1, nonSky: 0,
                        pending: [.iCloudOnly: 2, .loadFailed: 2], .completed
                    ),
                ]
            )
        ),
        // 13 途中で許可が下がる：5 枚を 2 枚ごと（2・2・1）。3 枚目を取り出す前に、偽物の許可を「拒否」に下げる。
        //   3 枚目で許可の不足に気づいて止める（タスク11.4・要件4.12）。気づいた 3 枚目は「許可が変わった」の未処理として
        //   新しい記録を書いて数え（2026-12-01 の利用者の決定②）、2 つ目の窓の 4 枚目は始めずに書かない。
        //   最後の段階は stopped(許可の不足〔拒否〕)。5 枚目は取り出さない
        scene(
            13, "途中で許可が下がる",
            library: Array(1 ... 5), commitEvery: 2,
            hook: .lowersPermissionBeforeFetch(number: 3, authorization: .denied),
            expected: SkyScannerExpectation(
                records: [fresh(1, .sky), fresh(2, .sky), freshPending(3, .permissionChanged)],
                commits: [ids(1, 2), ids(3)],
                calls: (1 ... 3).map { fetch($0) },
                progress: [
                    progress(.initial, total: 5, judged: 2, sky: 2, hold: 0, nonSky: 0, .running),
                    progress(
                        .initial, total: 5, judged: 2, sky: 2, hold: 0, nonSky: 0,
                        pending: [.permissionChanged: 1], .stopped(.permissionInsufficient(.denied))
                    ),
                ]
            )
        ),
        // 14 未処理の理由が変わる：新しい写真の判定。並びは識別子の順と違える（p02・p01）。
        //   p02 ははじめの記録が未処理（端末に無い）で、今回は取り出しの失敗（PhotoKit の中断の種類）。
        //   記録の理由は「取り出しの失敗」に、時刻は止まった時計に変わる（未処理→未処理は書く）。
        //   PhotoKit の中断の種類でも「途中で止まった」にはしない（途中で止まったはタスク11.4 の止め方だけが使う）。
        //   p01 は判定できる（非該当）。判定した数 1＋未処理 1＝総数 2
        scene(
            14, "未処理の理由が変わる",
            kind: .newPhotos, library: [2, 1],
            records: [SkyFixture.record(2, .pending(.iCloudOnly))],
            commitEvery: 100,
            verdicts: [1: .nonSky],
            imageOutcomes: [2: .failed(.loadFailed(.operationInterrupted))],
            expected: SkyScannerExpectation(
                records: [fresh(1, .nonSky), freshPending(2, .loadFailed)],
                commits: [ids(1, 2)],
                calls: [fetch(2), fetch(1)],
                progress: [
                    progress(
                        .newPhotos, total: 2, judged: 1, sky: 0, hold: 0, nonSky: 1,
                        pending: [.loadFailed: 1], .running
                    ),
                    progress(
                        .newPhotos, total: 2, judged: 1, sky: 0, hold: 0, nonSky: 1,
                        pending: [.loadFailed: 1], .completed
                    ),
                ]
            )
        ),
        // 15 判定済みだけ取り出せない窓：再スキャン。4 枚を 2 枚ごと。アルバムを置き、書かないことも見る。
        //   1 つ目の窓は、古い版で判定済みの記録の写真 2 枚（p01 は手で加えた追加済み・端末に無い／p02 は取り出しの失敗）。
        //   書く記録が無いので保存しない（記録は読む）が、running は流れて未処理が数えられる。
        //   2 つ目の窓（p03 保留・p04 空）は判定して保存する。判定した数 2＋未処理 2＝総数 4
        scene(
            15, "判定済みだけ取り出せない窓",
            kind: .rescan, library: Array(1 ... 4),
            records: [
                SkyFixture.record(
                    1, SkyFixture.judged(.sky, version: SkyFixture.olderVersion),
                    membership: .added(automatically: false)
                ),
                SkyFixture.record(2, SkyFixture.judged(.nonSky, version: SkyFixture.olderVersion)),
            ],
            album: [1], commitEvery: 2,
            verdicts: [3: .hold, 4: .sky],
            imageOutcomes: [1: .inCloudOnly, 2: .failed(.loadFailed(.other))],
            expected: SkyScannerExpectation(
                records: [
                    SkyFixture.record(
                        1, SkyFixture.judged(.sky, version: SkyFixture.olderVersion),
                        membership: .added(automatically: false)
                    ),
                    SkyFixture.record(2, SkyFixture.judged(.nonSky, version: SkyFixture.olderVersion)),
                    fresh(3, .hold),
                    fresh(4, .sky),
                ],
                commits: [ids(3, 4)],
                calls: (1 ... 4).map { fetch($0) },
                progress: [
                    progress(
                        .rescan, total: 4, judged: 0, sky: 0, hold: 0, nonSky: 0,
                        pending: [.iCloudOnly: 1, .loadFailed: 1], .running
                    ),
                    progress(
                        .rescan, total: 4, judged: 2, sky: 1, hold: 1, nonSky: 0,
                        pending: [.iCloudOnly: 1, .loadFailed: 1], .running
                    ),
                    progress(
                        .rescan, total: 4, judged: 2, sky: 1, hold: 1, nonSky: 0,
                        pending: [.iCloudOnly: 1, .loadFailed: 1], .completed
                    ),
                ]
            )
        ),
        // 16 同じ判定を書き直す：今の版で判定済み（空・関係なし・未決・印なし）で、時刻が止まった時計と同じ記録の写真 1 枚。
        //   今回も空と判定するので、合わせた記録ははじめの記録と等しい。それでも書く（保存の集合に入る）。
        //   書かない条件は「結果が未処理で、今の記録が判定済み」で決め、記録の等しさでは決めない（タスク11.3 の決め方の裏側）
        scene(
            16, "同じ判定を書き直す",
            library: [1],
            records: [SkyFixture.record(1, SkyFixture.judged(.sky), updatedAt: clock)],
            commitEvery: 100,
            expected: SkyScannerExpectation(
                records: [SkyFixture.record(1, SkyFixture.judged(.sky), updatedAt: clock)],
                commits: [ids(1)],
                calls: [fetch(1)],
                progress: [
                    progress(.initial, total: 1, judged: 1, sky: 1, hold: 0, nonSky: 0, .running),
                    progress(.initial, total: 1, judged: 1, sky: 1, hold: 0, nonSky: 0, .completed),
                ]
            )
        ),
        // 17 中断して規則で出し直す：5 枚を 2 枚ごと。3 枚目の取り出しの前に中断する（タスク11.4・要件5.6・5.8・5.9）。
        //   1 回目：1 つ目の窓（p01・p02）は保存済み。判定中の p03 は結果が返っても「途中で止まった」で書き、
        //   2 つ目の窓の p04 は始めずに書かない。pausedByUser で閉じる（2026-12-01 の利用者の決定①）。
        //   2 回目：規則（タスク10.2 の scanTargets）で記録とライブラリから対象を出し直すと、判定済みの p01・p02 は外れ、
        //   途中で止まった p03 と記録の無い p04・p05 が対象になる。件数は 0 から（総数 3）。前の記録（p01・p02）は残る
        scene(
            17, "中断して規則で出し直す",
            library: Array(1 ... 5), commitEvery: 2,
            hook: .actionsBeforeFetch(number: 3, actions: [.pause]),
            restartsWithRules: true,
            expected: SkyScannerExpectation(
                records: (1 ... 5).map { fresh($0, .sky) },
                commits: [ids(1, 2), ids(3), ids(3, 4), ids(5)],
                calls: [fetch(1), fetch(2), fetch(3), fetch(3), fetch(4), fetch(5)],
                progress: [
                    progress(.initial, total: 5, judged: 2, sky: 2, hold: 0, nonSky: 0, .running),
                    progress(
                        .initial, total: 5, judged: 2, sky: 2, hold: 0, nonSky: 0,
                        pending: [.interrupted: 1], .pausedByUser
                    ),
                    progress(.initial, total: 3, judged: 2, sky: 2, hold: 0, nonSky: 0, .running),
                    progress(.initial, total: 3, judged: 3, sky: 3, hold: 0, nonSky: 0, .running),
                    progress(.initial, total: 3, judged: 3, sky: 3, hold: 0, nonSky: 0, .completed),
                ]
            )
        ),
        // 18 中断で前の判定を残す：再スキャン。3 枚を 1 つの窓で。p02 は古い版で判定済み（保留）。
        //   p02 の取り出しの前に中断する。判定中の p02 は「途中で止まった」だが、今の記録が判定済みなので書かない
        //   （前の判定を残す・設計189行・R6）。p01 は判定して書き、p03 は始めずに書かない。判定した数 1＋未処理 1（総数 3）
        scene(
            18, "中断で前の判定を残す",
            kind: .rescan, library: [1, 2, 3],
            records: [SkyFixture.record(2, SkyFixture.judged(.hold, version: SkyFixture.olderVersion))],
            commitEvery: 100,
            hook: .actionsBeforeFetch(number: 2, actions: [.pause]),
            expected: SkyScannerExpectation(
                records: [fresh(1, .sky), SkyFixture.record(2, SkyFixture.judged(.hold, version: SkyFixture.olderVersion))],
                commits: [ids(1)],
                calls: [fetch(1), fetch(2)],
                progress: [
                    progress(
                        .rescan, total: 3, judged: 1, sky: 1, hold: 0, nonSky: 0,
                        pending: [.interrupted: 1], .pausedByUser
                    ),
                ]
            )
        ),
        // 19 メモリの警告で途中で止まったにする：4 枚を 3 枚ごと。p02 の取り出しの前にメモリの警告（要件12.3）。
        //   判定中の p02（記録なし）は「途中で止まった」の新しい記録を書き、p01 と 1 回で保存する。
        //   p03 は始めずに書かず、p04 は取り出さない。stopped(nil) で閉じる
        scene(
            19, "メモリの警告で途中で止まったにする",
            library: Array(1 ... 4), commitEvery: 3,
            hook: .actionsBeforeFetch(number: 2, actions: [.send(.memoryWarning)]),
            expected: SkyScannerExpectation(
                records: [fresh(1, .sky), freshPending(2, .interrupted)],
                commits: [ids(1, 2)],
                calls: [fetch(1), fetch(2)],
                progress: [
                    progress(.initial, total: 4, judged: 1, sky: 1, hold: 0, nonSky: 0, pending: [.interrupted: 1], .stopped(nil)),
                ]
            )
        ),
        // 20 メモリの警告で前の判定を残す：新しい写真の判定。p02 は今の版で判定済み（空・編集の印つき＝対象になる）。
        //   p02 の取り出しの前にメモリの警告。判定中の p02 は、今の記録が判定済みなので書かない（印も残る）。
        //   p01 は非該当と判定して書く。判定した数 1＋未処理 1＝総数 2
        scene(
            20, "メモリの警告で前の判定を残す",
            kind: .newPhotos, library: [1, 2],
            records: [SkyFixture.record(2, SkyFixture.judged(.sky), needsRejudge: true)],
            commitEvery: 100,
            verdicts: [1: .nonSky],
            hook: .actionsBeforeFetch(number: 2, actions: [.send(.memoryWarning)]),
            expected: SkyScannerExpectation(
                records: [fresh(1, .nonSky), SkyFixture.record(2, SkyFixture.judged(.sky), needsRejudge: true)],
                commits: [ids(1)],
                calls: [fetch(1), fetch(2)],
                progress: [
                    progress(
                        .newPhotos, total: 2, judged: 1, sky: 0, hold: 0, nonSky: 1,
                        pending: [.interrupted: 1], .stopped(nil)
                    ),
                ]
            )
        ),
        // 21 途中で温度が高くなる：5 枚を 2 枚ごと。p03 の取り出しの前に温度が「高い」（要件12.4）。
        //   判定中の p03 は終わるまで待って判定済みにし（途中で止まったにしない）、2 つ目の窓は p03 だけで保存して数え、
        //   running を流さずに pausedThermal を流して待つ。pausedThermal を受けたら、低電力をオンにし（何も変わらない・
        //   要件12.5・12.6 は係）、温度を「ふつう」に戻す。残りの p04・p05 を 2 枚の窓に分け直して続け、completed で閉じる
        scene(
            21, "途中で温度が高くなる",
            library: Array(1 ... 5), commitEvery: 2,
            hook: .actionsBeforeFetch(number: 3, actions: [.send(.thermalChanged(.high))]),
            reactions: [
                SkyScannerReaction(
                    phase: .pausedThermal,
                    actions: [.send(.lowPowerChanged(true)), .send(.thermalChanged(.normal))]
                ),
            ],
            expected: SkyScannerExpectation(
                records: (1 ... 5).map { fresh($0, .sky) },
                commits: [ids(1, 2), ids(3), ids(4, 5)],
                calls: (1 ... 5).map { fetch($0) },
                progress: [
                    progress(.initial, total: 5, judged: 2, sky: 2, hold: 0, nonSky: 0, .running),
                    progress(.initial, total: 5, judged: 3, sky: 3, hold: 0, nonSky: 0, .pausedThermal),
                    progress(.initial, total: 5, judged: 5, sky: 5, hold: 0, nonSky: 0, .running),
                    progress(.initial, total: 5, judged: 5, sky: 5, hold: 0, nonSky: 0, .completed),
                ]
            )
        ),
        // 22 始めから温度が高い：1 枚も取り出さずに pausedThermal を 1 回流して待つ（Claudeが決めた）。
        //   pausedThermal を受けたら温度を「ふつう」に戻す。p01・p02 を判定して completed で閉じる
        scene(
            22, "始めから温度が高い",
            library: [1, 2], commitEvery: 100,
            thermal: .high,
            reactions: [SkyScannerReaction(phase: .pausedThermal, actions: [.send(.thermalChanged(.normal))])],
            expected: SkyScannerExpectation(
                records: [fresh(1, .sky), fresh(2, .sky)],
                commits: [ids(1, 2)],
                calls: [fetch(1), fetch(2)],
                progress: [
                    progress(.initial, total: 2, judged: 0, sky: 0, hold: 0, nonSky: 0, .pausedThermal),
                    progress(.initial, total: 2, judged: 2, sky: 2, hold: 0, nonSky: 0, .running),
                    progress(.initial, total: 2, judged: 2, sky: 2, hold: 0, nonSky: 0, .completed),
                ]
            )
        ),
        // 23 温度の一時停止中に中断する：3 枚を 1 つの窓で。p02 の取り出しの前に温度が「高い」。
        //   p01・p02 を保存して数え、pausedThermal を流して待つ。pausedThermal を受けたら中断する。
        //   判定中の写真も保存していない判定も無いので、そのまま pausedByUser で閉じる（Claudeが決めた：利用者の決定①から導いた）
        scene(
            23, "温度の一時停止中に中断する",
            library: Array(1 ... 3), commitEvery: 100,
            hook: .actionsBeforeFetch(number: 2, actions: [.send(.thermalChanged(.high))]),
            reactions: [SkyScannerReaction(phase: .pausedThermal, actions: [.pause])],
            expected: SkyScannerExpectation(
                records: [fresh(1, .sky), fresh(2, .sky)],
                commits: [ids(1, 2)],
                calls: [fetch(1), fetch(2)],
                progress: [
                    progress(.initial, total: 3, judged: 2, sky: 2, hold: 0, nonSky: 0, .pausedThermal),
                    progress(.initial, total: 3, judged: 2, sky: 2, hold: 0, nonSky: 0, .pausedByUser),
                ]
            )
        ),
        // 24 温度の一時停止中に止める：始めから温度が高い。pausedThermal を受けたら係が止める（背面）。
        //   1 枚も取り出さずに stopped(nil) で閉じる（Claudeが決めた）
        scene(
            24, "温度の一時停止中に止める",
            library: [1, 2], commitEvery: 100,
            thermal: .high,
            reactions: [SkyScannerReaction(phase: .pausedThermal, actions: [.stop])],
            expected: SkyScannerExpectation(
                records: [],
                commits: [],
                calls: [],
                progress: [
                    progress(.initial, total: 2, judged: 0, sky: 0, hold: 0, nonSky: 0, .pausedThermal),
                    progress(.initial, total: 2, judged: 0, sky: 0, hold: 0, nonSky: 0, .stopped(nil)),
                ]
            )
        ),
        // 25 係が止める：4 枚を 2 枚ごと。p03 の取り出しの前に係が止める（背面に回った・D11）。
        //   1 つ目の窓は保存済み。判定中の p03 は「途中で止まった」で書き、p04 は始めずに書かない。stopped(nil) で閉じる
        scene(
            25, "係が止める",
            library: Array(1 ... 4), commitEvery: 2,
            hook: .actionsBeforeFetch(number: 3, actions: [.stop]),
            expected: SkyScannerExpectation(
                records: [fresh(1, .sky), fresh(2, .sky), freshPending(3, .interrupted)],
                commits: [ids(1, 2), ids(3)],
                calls: (1 ... 3).map { fetch($0) },
                progress: [
                    progress(.initial, total: 4, judged: 2, sky: 2, hold: 0, nonSky: 0, .running),
                    progress(.initial, total: 4, judged: 2, sky: 2, hold: 0, nonSky: 0, pending: [.interrupted: 1], .stopped(nil)),
                ]
            )
        ),
        // 26 止めるときの保存が空き容量の不足：3 枚を 1 つの窓で。p02 の取り出しの前に、保存を空き容量の不足にしてから中断する。
        //   止めるときの保存（p01 と途中で止まった p02）が通らないので、何も書かずに stopped(空き容量の不足) で閉じる
        //   （その窓は数えない・要件12.7）
        scene(
            26, "止めるときの保存が空き容量の不足",
            library: Array(1 ... 3), commitEvery: 100,
            hook: .actionsBeforeFetch(number: 2, actions: [.failCommits(.storageFull), .pause]),
            expected: SkyScannerExpectation(
                records: [],
                commits: [],
                calls: [fetch(1), fetch(2)],
                progress: [
                    progress(.initial, total: 3, judged: 0, sky: 0, hold: 0, nonSky: 0, .stopped(.storageFull)),
                ]
            )
        ),
        // 27 流れを手放す：3 枚を 1 つの窓で。p02 の取り出しの前に、進み具合を読む処理を止める（onTermination の .cancelled）。
        //   判定中の p02 は「途中で止まった」で書き、p01 と 1 回で保存する。p03 は始めずに書かない。
        //   それまでに流れてきた進み具合は無い（手放した後の stopped(nil) は届かない）
        scene(
            27, "流れを手放す",
            library: Array(1 ... 3), commitEvery: 100,
            hook: .actionsBeforeFetch(number: 2, actions: [.release]),
            expected: SkyScannerExpectation(
                records: [fresh(1, .sky), freshPending(2, .interrupted)],
                commits: [ids(1, 2)],
                calls: [fetch(1), fetch(2)],
                progress: []
            )
        ),
        // 28 start を重ねる：1 つ目の流れを読む前に、もう一度 start を呼ぶ。2 つ目の流れは何も流さずにすぐ閉じ、
        //   1 つ目は最後まで続ける（利用者が承認した案）
        scene(
            28, "start を重ねる",
            library: [1, 2], commitEvery: 100,
            startsTwice: true,
            expected: SkyScannerExpectation(
                records: [fresh(1, .sky), fresh(2, .sky)],
                commits: [ids(1, 2)],
                calls: [fetch(1), fetch(2)],
                progress: [
                    progress(.initial, total: 2, judged: 2, sky: 2, hold: 0, nonSky: 0, .running),
                    progress(.initial, total: 2, judged: 2, sky: 2, hold: 0, nonSky: 0, .completed),
                ]
            )
        ),
        // 29 同時 2 枚で中断する：4 枚を同時に 2 枚まで・1 つの窓で。2 枚とも取り出しの前で待たせてから中断する。
        //   判定中の 2 枚はどちらも「途中で止まった」で書き、p03・p04 は始めずに書かない（並びは比べない）
        scene(
            29, "同時 2 枚で中断する",
            library: Array(1 ... 4), maxConcurrent: 2, commitEvery: 100,
            hook: .actionsWhenPaired([.pause]),
            expected: SkyScannerExpectation(
                records: [freshPending(1, .interrupted), freshPending(2, .interrupted)],
                commits: [ids(1, 2)],
                calls: [fetch(1), fetch(2)],
                progress: [
                    progress(.initial, total: 4, judged: 0, sky: 0, hold: 0, nonSky: 0, pending: [.interrupted: 2], .pausedByUser),
                ]
            )
        ),
        // 30 同時 2 枚で許可が下がる：4 枚を同時に 2 枚まで・1 つの窓で。2 枚とも取り出しの前で待たせてから、p01 の中で
        //   偽物の許可を「限定」に下げる。気づいた p01 は「許可が変わった」、そのとき判定中の p02 は「途中で止まった」で書く
        //   （2026-12-01 の利用者の決定②）。p03・p04 は始めずに書かない。stopped(許可の不足〔限定〕) で閉じる
        scene(
            30, "同時 2 枚で許可が下がる",
            library: Array(1 ... 4), maxConcurrent: 2, commitEvery: 100,
            hook: .lowersPermissionWhenPaired(.limited),
            expected: SkyScannerExpectation(
                records: [freshPending(1, .permissionChanged), freshPending(2, .interrupted)],
                commits: [ids(1, 2)],
                calls: [fetch(1), fetch(2)],
                progress: [
                    progress(
                        .initial, total: 4, judged: 0, sky: 0, hold: 0, nonSky: 0,
                        pending: [.permissionChanged: 1, .interrupted: 1], .stopped(.permissionInsufficient(.limited))
                    ),
                ]
            )
        ),
        // 31 止まった後の中断と停止は何もしない：3 枚を 1 つの窓で。p02 の取り出しの前に中断し、pausedByUser で閉じる。
        //   閉じた後（走っていないとき）に、係が pause() と stop() を呼ぶ。どちらも何もしない（Claudeが決めた）。
        //   規則で対象を出し直して start し直すと、途中で止まった p02 と記録の無い p03 を普通に判定して、completed で閉じる
        scene(
            31, "止まった後の中断と停止は何もしない",
            library: Array(1 ... 3), commitEvery: 100,
            hook: .actionsBeforeFetch(number: 2, actions: [.pause]),
            restartsWithRules: true,
            actionsBetweenRuns: [.pause, .stop],
            expected: SkyScannerExpectation(
                records: (1 ... 3).map { fresh($0, .sky) },
                commits: [ids(1, 2), ids(2, 3)],
                calls: [fetch(1), fetch(2), fetch(2), fetch(3)],
                progress: [
                    progress(
                        .initial, total: 3, judged: 1, sky: 1, hold: 0, nonSky: 0,
                        pending: [.interrupted: 1], .pausedByUser
                    ),
                    progress(.initial, total: 2, judged: 2, sky: 2, hold: 0, nonSky: 0, .running),
                    progress(.initial, total: 2, judged: 2, sky: 2, hold: 0, nonSky: 0, .completed),
                ]
            )
        ),
        // 32 中断の後に止める：3 枚を 1 つの窓で。p02 の取り出しの前に、中断してから係が止める。
        //   最初の知らせ（中断）だけを使うので、pausedByUser で閉じる（Claudeが決めた）。判定中の p02 は「途中で止まった」で書く
        scene(
            32, "中断の後に止める",
            library: Array(1 ... 3), commitEvery: 100,
            hook: .actionsBeforeFetch(number: 2, actions: [.pause, .stop]),
            expected: SkyScannerExpectation(
                records: [fresh(1, .sky), freshPending(2, .interrupted)],
                commits: [ids(1, 2)],
                calls: [fetch(1), fetch(2)],
                progress: [
                    progress(
                        .initial, total: 3, judged: 1, sky: 1, hold: 0, nonSky: 0,
                        pending: [.interrupted: 1], .pausedByUser
                    ),
                ]
            )
        ),
        // 33 温度の一時停止中にメモリの警告：始めから温度が高い。pausedThermal を受けたら、メモリの警告を送る。
        //   1 枚も取り出さずに stopped(nil) で閉じる（Claudeが決めた）
        scene(
            33, "温度の一時停止中にメモリの警告",
            library: [1, 2], commitEvery: 100,
            thermal: .high,
            reactions: [SkyScannerReaction(phase: .pausedThermal, actions: [.send(.memoryWarning)])],
            expected: SkyScannerExpectation(
                records: [],
                commits: [],
                calls: [],
                progress: [
                    progress(.initial, total: 2, judged: 0, sky: 0, hold: 0, nonSky: 0, .pausedThermal),
                    progress(.initial, total: 2, judged: 0, sky: 0, hold: 0, nonSky: 0, .stopped(nil)),
                ]
            )
        ),
        // 34 温度の一時停止中に流れを手放す：始めから温度が高い。pausedThermal を受けたら、進み具合を読む処理を止める。
        //   1 枚も取り出さずに止まり、知らせの受け取りも外す（Claudeが決めた）。手放した後に届く進み具合は数えない
        //   （手放しで起きたスキャンが最後の段階を流すのと、流れが閉じるのとの、どちらが先かは時間で決まるため）
        scene(
            34, "温度の一時停止中に流れを手放す",
            library: [1, 2], commitEvery: 100,
            thermal: .high,
            reactions: [SkyScannerReaction(phase: .pausedThermal, actions: [.release])],
            expected: SkyScannerExpectation(
                records: [],
                commits: [],
                calls: [],
                progress: [
                    progress(.initial, total: 2, judged: 0, sky: 0, hold: 0, nonSky: 0, .pausedThermal),
                ]
            )
        ),
        // 35 走っている途中で低電力：3 枚を 2 枚ごと。p02 の取り出しの前に低電力をオンにする。
        //   何も変わらず、最後まで判定して completed で閉じる（要件12.5・12.6 は係の持ち分）
        scene(
            35, "走っている途中で低電力",
            library: Array(1 ... 3), commitEvery: 2,
            hook: .actionsBeforeFetch(number: 2, actions: [.send(.lowPowerChanged(true))]),
            expected: SkyScannerExpectation(
                records: (1 ... 3).map { fresh($0, .sky) },
                commits: [ids(1, 2), ids(3)],
                calls: (1 ... 3).map { fetch($0) },
                progress: [
                    progress(.initial, total: 3, judged: 2, sky: 2, hold: 0, nonSky: 0, .running),
                    progress(.initial, total: 3, judged: 3, sky: 3, hold: 0, nonSky: 0, .running),
                    progress(.initial, total: 3, judged: 3, sky: 3, hold: 0, nonSky: 0, .completed),
                ]
            )
        ),
        // 36 流れを取る前に温度が高くなる：始めは「ふつう」。知らせの流れを取ったときに、温度の今の値だけが「高い」に変わる
        //   （知らせは来ない。流れを取る前に起きた変化の形）。先に流れを取ってから温度を読むので「高い」を読み、
        //   1 枚も取り出さずに pausedThermal を流して待つ（タスク11.1・11.4）。pausedThermal を受けたら温度を「ふつう」に戻す。
        //   p01・p02 を判定して completed で閉じる
        scene(
            36, "流れを取る前に温度が高くなる",
            library: [1, 2], commitEvery: 100,
            thermalWhenSubscribed: .high,
            reactions: [SkyScannerReaction(phase: .pausedThermal, actions: [.send(.thermalChanged(.normal))])],
            expected: SkyScannerExpectation(
                records: [fresh(1, .sky), fresh(2, .sky)],
                commits: [ids(1, 2)],
                calls: [fetch(1), fetch(2)],
                progress: [
                    progress(.initial, total: 2, judged: 0, sky: 0, hold: 0, nonSky: 0, .pausedThermal),
                    progress(.initial, total: 2, judged: 2, sky: 2, hold: 0, nonSky: 0, .running),
                    progress(.initial, total: 2, judged: 2, sky: 2, hold: 0, nonSky: 0, .completed),
                ]
            )
        ),
    ]

    // MARK: 場面を書く道具

    /// 場面を組む。対象を渡さなければライブラリの並びのまま。同時に 1 枚・縮小版を許す・長辺 768・取り出しは全部できる。
    /// 端末のはじめの温度は「ふつう」（流れを取っても変わらない）・反応なし・始め直さない（始め直す前の操作なし）・start を重ねない
    private static func scene(
        _ number: Int,
        _ title: String,
        kind: SkyScanKind = .initial,
        library: [Int],
        targets: [Int]? = nil,
        records: [SkyPhotoRecord] = [],
        album: Set<Int>? = nil,
        maxConcurrent: Int = 1,
        commitEvery: Int,
        acceptsDegraded: Bool = true,
        inputLongSide: Int = 768,
        verdicts: [Int: SkyVerdict] = [:],
        classifierFailures: Set<Int> = [],
        imageOutcomes: [Int: FakeSkyImageOutcome] = [:],
        hook: SkyScannerHook = .none,
        recordsError: SkyAlbumError? = nil,
        thermal: SkyThermalLevel = .normal,
        thermalWhenSubscribed: SkyThermalLevel? = nil,
        reactions: [SkyScannerReaction] = [],
        restartsWithRules: Bool = false,
        actionsBetweenRuns: [SkyScannerAction] = [],
        startsTwice: Bool = false,
        expected: SkyScannerExpectation
    ) -> SkyScannerScene {
        SkyScannerScene(
            number: number,
            title: title,
            kind: kind,
            library: library,
            targets: targets ?? library,
            records: records,
            albumMembers: album,
            policy: SkyScanPolicy(maxConcurrent: maxConcurrent, commitEvery: commitEvery, acceptsDegraded: acceptsDegraded),
            inputLongSide: inputLongSide,
            verdicts: verdicts,
            classifierFailures: classifierFailures,
            imageOutcomes: imageOutcomes,
            hook: hook,
            recordsError: recordsError,
            thermal: thermal,
            thermalWhenSubscribed: thermalWhenSubscribed,
            reactions: reactions,
            restartsWithRules: restartsWithRules,
            actionsBetweenRuns: actionsBetweenRuns,
            startsTwice: startsTwice,
            expected: expected
        )
    }

    /// 新しく作られた記録（今の版の判定・関係なし・未決・印なし・止まった時計の時刻）
    private static func fresh(_ number: Int, _ verdict: SkyVerdict) -> SkyPhotoRecord {
        SkyFixture.record(number, SkyFixture.judged(verdict), updatedAt: clock)
    }

    /// 新しく作られた未処理の記録（その理由・関係なし・未決・印なし・止まった時計の時刻。タスク11.3）
    private static func freshPending(_ number: Int, _ reason: SkyPendingReason) -> SkyPhotoRecord {
        SkyFixture.record(number, .pending(reason), updatedAt: clock)
    }

    /// 写真の番号の集合
    private static func ids(_ numbers: Int...) -> Set<SkyPhotoID> {
        Set(numbers.map(SkyFixture.photo))
    }

    /// 判定用の画像の取り出しの呼び出し（既定は長辺 768・縮小版を許す）
    private static func fetch(_ number: Int, longSide: Int = 768, acceptsDegraded: Bool = true) -> FakeSkyLibraryCall {
        .classificationImage(SkyFixture.photo(number), longSide: longSide, acceptsDegraded: acceptsDegraded)
    }

    /// 進み具合（未処理の件数は理由ごと。既定は空＝未処理が 1 件も無い。1 件以上の理由だけを書く）
    private static func progress(
        _ kind: SkyScanKind,
        total: Int,
        judged: Int,
        sky: Int,
        hold: Int,
        nonSky: Int,
        pending: [SkyPendingReason: Int] = [:],
        _ phase: SkyScanPhase
    ) -> SkyScanProgress {
        SkyScanProgress(
            kind: kind, total: total, judged: judged, sky: sky, hold: hold, nonSky: nonSky,
            pending: pending, phase: phase
        )
    }

    // MARK: 流して比べる

    /// 保存 1 回分の形（写真の集合・取り除く写真・状態を書いたか）
    private struct BatchShape: Equatable {
        let ids: Set<SkyPhotoID>
        let removals: Set<SkyPhotoID>
        let writesState: Bool
    }

    /// 場面を 1 回流して見えたもの
    private struct Observation {
        /// ① 記録の全部（読めなければ nil）
        let records: [SkyPhotoRecord]?
        /// ② 反映された保存の形（来た順）
        let commits: [BatchShape]
        /// ③ 写真ライブラリに来た呼び出し（来た順）
        let calls: [FakeSkyLibraryCall]
        /// ④ 写真・印・アルバムの中身が変わらず、書く口の呼び出しが無い
        let wroteNothing: Bool
        /// ⑤ 同時に取り出した数の最大
        let maxOverlap: Int
        /// ⑥ 流れてきた進み具合（規則で始め直す場面は、1 回目と 2 回目をつなげたもの）
        let progress: [SkyScanProgress]
        /// ⑥ start を重ねた場面の 2 つ目の流れ（流れてきた進み具合と、閉じたか）。ほかの場面は nil
        let second: (progress: [SkyScanProgress], closed: Bool)?
        /// ⑦ 写しを取った時点で、まだ読まれている端末の状態の流れの数（走り終えていれば 0 のはず）
        let streamsLeft: Int
        /// 流れが上限の時間の中で閉じた（流れを手放す場面は、テストが手放したので閉じたものとする）
        let finished: Bool
    }

    /// 場面を流し、期待と違った項目の破れを項目の順に返す
    private static func problems(in scene: SkyScannerScene, _ make: SkyScannerFactory) async -> [String] {
        let seen = await observe(scene, make)
        let expected = scene.expected
        var broken: [SkyScannerItem] = []

        // ① 記録は識別子の順にそろえて比べる
        if seen.records.map(sortedByID) != sortedByID(expected.records) {
            broken.append(.records)
        }
        // ② 保存ごとの写真の集合。どの保存も、状態を書かず、取り除く写真が空
        let expectedCommits = expected.commits.map { BatchShape(ids: $0, removals: [], writesState: false) }
        if seen.commits != expectedCommits {
            broken.append(.commits)
        }
        // ③ 同時に 1 枚なら並びまで、2 枚以上なら中身だけを比べる
        let callsMatch = scene.policy.maxConcurrent == 1
            ? seen.calls == expected.calls
            : sameElements(seen.calls, expected.calls)
        if !callsMatch {
            broken.append(.fetches)
        }
        // ④ アルバムを置いた場面だけで見る
        if scene.albumMembers != nil, !seen.wroteNothing {
            broken.append(.writes)
        }
        // ⑤ 測る場面だけで見る
        if let overlap = expected.maxOverlap, seen.maxOverlap != overlap {
            broken.append(.overlap)
        }
        // ⑥ 段階の並び・種類・総数・数をまとめて比べる。start を重ねた場面は、2 つ目の流れが何も流さずに閉じたかも見る
        let secondIsQuiet = seen.second.map { $0.progress.isEmpty && $0.closed } ?? true
        if seen.progress != expected.progress || !secondIsQuiet {
            broken.append(.progress)
        }
        // ⑦ 走り終えた後に、端末の状態の流れが残っていない（打ち切った場面は、写しの時点でまだ読まれているので赤になる）
        if seen.streamsLeft != 0 {
            broken.append(.listening)
        }

        var found = broken.map { problem(scene, $0) }
        if !seen.finished {
            found.append("\(scene.label)：流れが閉じない")
        }
        return found
    }

    /// 場面の偽物を組んでスキャンを 1 回流し、見えたものを集める
    private static func observe(_ scene: SkyScannerScene, _ make: SkyScannerFactory) async -> Observation {
        // 写真ライブラリ（対象の写真は全部入れる。無い写真は取り出しの失敗になるため）
        let library = FakeSkyLibrary(photos: scene.library.map(SkyFixture.photo))
        var state = SkyAlbumStoreState.initial
        var albumID: SkyAlbumID?
        if let members = scene.albumMembers {
            let id = library.makeAlbum(titled: "テストのアルバム", members: Set(members.map(SkyFixture.photo)))
            albumID = id
            state.albumID = id
        }
        for (number, outcome) in scene.imageOutcomes {
            library.setImageOutcome(outcome, for: SkyFixture.photo(number))
        }

        // 判定（決めていない写真は空。判定の結果を決め忘れても投げないように、判定器が投げると決めた写真〔場面12〕のほかは全部判定できる）
        let classifier = FakeSkyClassifier(library: library, inputLongSide: scene.inputLongSide)
        classifier.fallback = SkyClassification(verdict: .sky, isHighConfidence: false)
        for (number, verdict) in scene.verdicts {
            classifier.setResult(SkyClassification(verdict: verdict, isHighConfidence: false), for: SkyFixture.photo(number))
        }
        for number in scene.classifierFailures {
            classifier.setFailure(for: SkyFixture.photo(number))
        }

        // 記録
        let store = FakeSkyRecordStore(records: scene.records, state: state)
        if let error = scene.recordsError {
            store.errors.records = error
        }

        // 端末の状態（はじめの温度と、流れを取ったときに変わる温度は場面ごと）と、場面を流す間のテストの側の状態（タスク11.4）
        let conditions = SkyScannerConditions(thermal: scene.thermal, thermalWhenSubscribed: scene.thermalWhenSubscribed)
        let stage = SkyScannerStage()

        // 取り出しの前の処理
        let gauge = OverlapGauge()
        library.setImageFetchHook(
            fetchHook(scene.hook, library: library, store: store, gauge: gauge, conditions: conditions, stage: stage)
        )

        // ④ の「前」は、アルバムを作った後で取る（準備でも印が進むため）
        let photosBefore = library.photos
        let tokenBefore = library.token
        let membersBefore = albumID.flatMap { library.members(of: $0) }

        let ports = SkyScannerPorts(
            library: library, classifier: classifier, store: store, conditions: conditions,
            policy: scene.policy, now: { SkyScannerScript.clock }
        )
        let scanner = make(ports)
        stage.setScanner(scanner)
        let targets = scene.targets.map(SkyFixture.photo)
        let stream = await scanner.start(kind: scene.kind, targets: targets)
        // start を重ねる場面：1 つ目の流れを読む前に、もう一度呼ぶ（場面28）
        var secondStream: AsyncStream<SkyScanProgress>?
        if scene.startsTwice {
            secondStream = await scanner.start(kind: scene.kind, targets: targets)
        }
        let first = await follow(stream, reactions: scene.reactions, stage: stage, conditions: conditions, store: store)
        var progress = first.progress
        var end = first.end
        // 規則で始め直す場面（場面17・31）：流れが閉じたら、記録とライブラリから規則（タスク10.2 の scanTargets）で対象を出し直し、
        // 同じスキャンで始め直す。2 回目の流れも 1 回目につなげて比べる
        if scene.restartsWithRules, end == .closed {
            // 走っていないときの操作（場面31）：流れが閉じた後、始め直す前に行う
            if !scene.actionsBetweenRuns.isEmpty {
                await perform(scene.actionsBetweenRuns, stage: stage, conditions: conditions, store: store)
            }
            let saved: [SkyPhotoRecord]
            do {
                saved = try await store.records(.all)
            } catch {
                saved = []
            }
            let again = SkyAlbumRules.scanTargets(
                library: library.photos, records: SkyFixture.index(saved), version: classifier.version
            )
            let restarted = await scanner.start(kind: scene.kind, targets: again)
            let rerun = await follow(restarted, reactions: [], stage: stage, conditions: conditions, store: store)
            progress += rerun.progress
            end = rerun.end
        }
        var second: (progress: [SkyScanProgress], closed: Bool)?
        if let secondStream {
            let read = await follow(secondStream, reactions: [], stage: stage, conditions: conditions, store: store)
            second = (read.progress, read.end == .closed)
        }
        // 流れを手放した場面（場面27・34）：走りが終わって知らせの受け取りが外れるまで待つ（上限は最後の操作から waitSeconds）
        if end == .released {
            _ = await waitUntilSettled(stage) { conditions.activeStreamCount == 0 }
        }

        // ここから写す。打ち切った場面も、片付けの前にここで写す（その時点の形で比べるので、時間によらない）。
        // 読めなくした記録も、確かめのために読めるように戻す
        store.errors = FakeSkyRecordStore.Errors()
        let records: [SkyPhotoRecord]?
        do {
            records = try await store.records(.all)
        } catch {
            records = nil
        }
        let streamsLeft = conditions.activeStreamCount

        let calls = library.calls
        let writeCalled = calls.contains { call in
            switch call {
            case .add, .remove, .createAlbum:
                true
            default:
                false
            }
        }
        let membersAfter = albumID.flatMap { library.members(of: $0) }
        let wroteNothing = library.photos == photosBefore && library.token == tokenBefore
            && membersAfter == membersBefore && !writeCalled
        let commits = store.commits.map { batch in
            BatchShape(ids: Set(batch.upserts.map(\.id)), removals: batch.removals, writesState: batch.state != nil)
        }

        // 打ち切った場面と、知らせの流れが残った場面（壊した作りだけ。手放しを無視して待ち続ける走りなど）は、写した後で片付ける
        // （進み具合を読むのをやめて流れを手放し、係が止める。この後の動きは写しに入らない）
        if end == .timedOut || streamsLeft != 0 {
            stage.cancelReader()
            await scanner.stop()
        }

        return Observation(
            records: records,
            commits: commits,
            calls: calls,
            wroteNothing: wroteNothing,
            maxOverlap: gauge.maxOverlap,
            progress: progress,
            second: second,
            streamsLeft: streamsLeft,
            finished: end != .timedOut
        )
    }

    /// 進み具合の流れを 1 本読み、流れてきた段階に反応を返しながら、閉じる・手放す・打ち切るのどれかまで待つ
    ///
    /// - 打ち切るのは、全体で streamTimeoutSeconds か、操作のある場面で最後の操作から waitSeconds が過ぎたとき。
    ///   打ち切っても、流れを読む処理は止めない（写しを取る前にスキャンを手放させないため。片付けは observe が写した後で行う）
    /// - Returns: 届いた進み具合（打ち切ったときは、その時点まで）と、終わり方
    private static func follow(
        _ stream: AsyncStream<SkyScanProgress>,
        reactions: [SkyScannerReaction],
        stage: SkyScannerStage,
        conditions: SkyScannerConditions,
        store: FakeSkyRecordStore
    ) async -> (progress: [SkyScanProgress], end: SkyScannerEnd) {
        let box = SkyScannerFollow()
        stage.beginFollow()
        let reader = Task {
            // 反応は、その段階が初めて流れてきたときに 1 回だけ行う
            var fired: Set<Int> = []
            // 反応の中で流れを手放したか（場面34）。手放した後に届く進み具合は数えない
            // （手放しで起きたスキャンが最後の段階を流すのと、流れが閉じるのとの、どちらが先かは時間で決まるため）
            var releasedByReaction = false
            for await progress in stream {
                guard !releasedByReaction else {
                    continue
                }
                box.append(progress)
                var reacted = false
                for (index, reaction) in reactions.enumerated() where reaction.phase == progress.phase && !fired.contains(index) {
                    fired.insert(index)
                    reacted = true
                    await SkyScannerScript.perform(reaction.actions, stage: stage, conditions: conditions, store: store)
                }
                // 反応の操作に手放しがあれば、この読む処理は止められている
                if reacted, Task.isCancelled {
                    releasedByReaction = true
                }
            }
            // 読む処理を止められて終わったなら手放した（場面27・34）、そうでなければ流れが閉じた
            box.end(Task.isCancelled ? .released : .closed)
        }
        stage.setReader(reader)
        let timer = Task {
            let start = Date()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 20_000_000)
                if stage.isSettled(since: start) {
                    box.end(.timedOut)
                    return
                }
            }
        }
        let end = await box.wait()
        timer.cancel()
        return (box.received, end)
    }

    /// 場面の中の操作を、並べた順に 1 つずつ行う（どれもスキャンが受け付けてから次へ進む）
    private static func perform(
        _ actions: [SkyScannerAction],
        stage: SkyScannerStage,
        conditions: SkyScannerConditions,
        store: FakeSkyRecordStore
    ) async {
        stage.actionStarted()
        for action in actions {
            switch action {
            case .pause:
                await stage.scanner?.pause()
            case .stop:
                await stage.scanner?.stop()
            case let .send(event):
                await conditions.send(event)
            case let .failCommits(error):
                store.errors.commit = error
            case .release:
                // 進み具合を読む処理を止める（流れを手放す）。読む処理がまだ置かれていなければ、置かれるまで待つ
                _ = await waitUntil(seconds: waitSeconds) { stage.hasReader }
                stage.cancelReader()
                // この取り出しの子の処理が取り消されるまで待つ（手放しをスキャンが受け付けた印。取り消されなければ上限で進む）。
                // 反応の中では、止めたのが読む処理そのもの（今の処理）なので、すぐ進む
                _ = await waitUntil(seconds: waitSeconds) { Task.isCancelled }
            }
        }
        stage.actionFinished()
    }

    /// 条件が立つまで待つ（上限 seconds）。立てば true
    static func waitUntil(seconds: TimeInterval, _ condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition() {
            guard Date() < deadline else {
                return false
            }
            await nap()
        }
        return true
    }

    /// 条件が立つか、上限（最後の操作から waitSeconds・全体で streamTimeoutSeconds）まで待つ。立てば true
    private static func waitUntilSettled(_ stage: SkyScannerStage, _ condition: () -> Bool) async -> Bool {
        let start = Date()
        while !condition() {
            guard !stage.isSettled(since: start) else {
                return false
            }
            await nap()
        }
        return true
    }

    /// 少し待つ（取り消された処理の中では眠れないので、代わりに順番を譲る）
    private static func nap() async {
        do {
            try await Task.sleep(nanoseconds: 1_000_000)
        } catch {
            await Task.yield()
        }
    }

    /// 取り出しの前に呼ぶ処理を作る（場面の種類ごと）
    private static func fetchHook(
        _ hook: SkyScannerHook,
        library: FakeSkyLibrary,
        store: FakeSkyRecordStore,
        gauge: OverlapGauge,
        conditions: SkyScannerConditions,
        stage: SkyScannerStage
    ) -> FakeSkyLibrary.ImageFetchHook? {
        switch hook {
        case .none:
            nil
        case .overlapGauge:
            { _, _ in
                gauge.enter()
                // 重なりが上限＋1 になったらすぐ放す。ならなければ安全網の秒数で放す（負荷の高い Mac でも、
                // 上限を見ない作りは重なりがそろった時点で放され、本物は上限まで重なったまま待つ）
                let deadline = Date().addingTimeInterval(SkyScannerScript.overlapWaitSeconds)
                while !gauge.isReleased, Date() < deadline {
                    try? await Task.sleep(nanoseconds: 10_000_000)
                }
                gauge.leave()
            }
        case let .writeBeforeFetch(number, record):
            { _, fetchNumber in
                guard fetchNumber == number else { return }
                // ほかの書き手の保存（失敗すれば ② と ① が期待と違って見える）
                try? await store.commit(SkyRecordBatch(upserts: [record]))
            }
        case let .commitFailsFromFetch(number, error):
            { _, fetchNumber in
                guard fetchNumber == number else { return }
                store.errors.commit = error
            }
        case let .lowersPermissionBeforeFetch(number, authorization):
            // ライブラリはこの処理を抱えるので、弱く持つ（互いに抱え合って残らないように）
            { [weak library] _, fetchNumber in
                guard fetchNumber == number else { return }
                // 下げた許可は戻さない（この 1 枚から後の取り出しは、全部が許可の不足になる）
                library?.authorization = authorization
            }
        case let .actionsBeforeFetch(number, actions):
            { _, fetchNumber in
                guard fetchNumber == number else { return }
                // 操作の間、この写真は判定中のまま（操作がスキャンに受け付けられてから取り出す）
                await SkyScannerScript.perform(actions, stage: stage, conditions: conditions, store: store)
            }
        case let .actionsWhenPaired(actions):
            { _, _ in
                // 2 枚目の取り出しが操作する。ほかの取り出しは、操作が済むまで待つ
                // （来た取り出しの全部を、止める知らせの時点で判定中にする。2 枚がそろわない作りでは、上限で進む）。
                // 待つ間も操作の途中として数える（最後の操作からの打ち切りを、待ちの途中で効かせないため）
                if stage.arrive() == 2 {
                    await SkyScannerScript.perform(actions, stage: stage, conditions: conditions, store: store)
                    stage.markPairDone()
                } else {
                    stage.actionStarted()
                    _ = await SkyScannerScript.waitUntil(seconds: SkyScannerScript.waitSeconds) { stage.pairDone }
                    stage.actionFinished()
                }
            }
        case let .lowersPermissionWhenPaired(authorization):
            { [weak library] photo, _ in
                _ = stage.arrive()
                // 待つ間も操作の途中として数える（最後の操作からの打ち切りを、待ちの途中で効かせないため）
                stage.actionStarted()
                if photo == SkyFixture.photo(1) {
                    // 2 枚目の取り出しが来て、判定中になるまで待ってから下げる（そろわない作りでは、上限で進む）
                    _ = await SkyScannerScript.waitUntil(seconds: SkyScannerScript.waitSeconds) { stage.arrivals >= 2 }
                    library?.authorization = authorization
                } else {
                    // p01 が許可の不足に気づいて止め、この子の処理が取り消されるまで、判定中のまま待つ（取り消されなければ上限で進む）
                    _ = await SkyScannerScript.waitUntil(seconds: SkyScannerScript.waitSeconds) { Task.isCancelled }
                }
                stage.actionFinished()
            }
        }
    }

    /// 記録を識別子の順に並べる
    private static func sortedByID(_ records: [SkyPhotoRecord]) -> [SkyPhotoRecord] {
        records.sorted { $0.id.rawValue < $1.id.rawValue }
    }

    /// 並びを見ずに、同じ呼び出しが同じ数だけあるか
    private static func sameElements(_ lhs: [FakeSkyLibraryCall], _ rhs: [FakeSkyLibraryCall]) -> Bool {
        guard lhs.count == rhs.count else {
            return false
        }
        var rest = rhs
        for call in lhs {
            guard let index = rest.firstIndex(of: call) else {
                return false
            }
            rest.remove(at: index)
        }
        return true
    }
}

// MARK: - 取り出しの重なりを数える道具

/// 取り出しの前の処理に入っている数を数え、最大を覚える（場面5）。鍵つき（いくつもの取り出しから同時に呼ばれる）
private final class OverlapGauge: @unchecked Sendable {
    private let lock = NSLock()
    private var current = 0
    private var peak = 0
    private var released = false

    /// 入った。重なりが上限＋1 に届いたら、待たせている取り出しを放す印を立てる
    func enter() {
        lock.withLock {
            current += 1
            peak = max(peak, current)
            if current >= SkyScannerScript.overlapRelease {
                released = true
            }
        }
    }

    /// 出た
    func leave() {
        lock.withLock {
            current -= 1
        }
    }

    /// 待たせている取り出しを放してよいか
    var isReleased: Bool {
        lock.withLock { released }
    }

    /// 重なりの最大
    var maxOverlap: Int {
        lock.withLock { peak }
    }
}

// MARK: - 流れを読む道具（タスク11.4）

/// 進み具合の流れの終わり方
private enum SkyScannerEnd: Sendable {
    /// スキャンが流れを閉じた
    case closed
    /// テストが流れを手放した（読む処理を止めた・場面27）
    case released
    /// 上限の時間までに閉じなかった（読む処理は止めずに残し、写した後で片付ける）
    case timedOut
}

/// 流れを 1 本読む間の、届いた進み具合と、終わり方（最初に決まった 1 つだけを使う）
private final class SkyScannerFollow: @unchecked Sendable {
    private let lock = NSLock()
    private var receivedValue: [SkyScanProgress] = []
    private var endValue: SkyScannerEnd?
    private var waiter: CheckedContinuation<SkyScannerEnd, Never>?

    /// 届いた進み具合（届いた順）
    var received: [SkyScanProgress] {
        lock.withLock { receivedValue }
    }

    /// 届いた進み具合を足す
    func append(_ progress: SkyScanProgress) {
        lock.withLock { receivedValue.append(progress) }
    }

    /// 終わり方を決める（2 回目からは何もしない）
    func end(_ value: SkyScannerEnd) {
        let waiting = lock.withLock { () -> CheckedContinuation<SkyScannerEnd, Never>? in
            guard endValue == nil else {
                return nil
            }
            endValue = value
            let taken = waiter
            waiter = nil
            return taken
        }
        waiting?.resume(returning: value)
    }

    /// 終わり方が決まるまで待つ
    func wait() async -> SkyScannerEnd {
        await withCheckedContinuation { (continuation: CheckedContinuation<SkyScannerEnd, Never>) in
            let ready = lock.withLock { () -> SkyScannerEnd? in
                if let endValue {
                    return endValue
                }
                waiter = continuation
                return nil
            }
            if let ready {
                continuation.resume(returning: ready)
            }
        }
    }
}

/// 場面を流す間の、テストの側の状態（取り出しの前の処理・流れを読む処理・テストの本体から同時に触られるので鍵つき）
private final class SkyScannerStage: @unchecked Sendable {
    private let lock = NSLock()
    private var scannerValue: (any SkyScannerUnderTest)?
    private var readerValue: Task<Void, Never>?
    /// 行っている途中の操作の数（途中の間は、最後の操作からの打ち切りを数えない）
    private var busy = 0
    /// 最後の操作を終えた時刻（流れを読み始めるたびに消す）
    private var lastActionValue: Date?
    private var arrivalCount = 0
    private var pairDoneValue = false

    /// 流しているスキャン（係の pause()・stop() を呼ぶため）
    var scanner: (any SkyScannerUnderTest)? {
        lock.withLock { scannerValue }
    }

    func setScanner(_ scanner: any SkyScannerUnderTest) {
        lock.withLock { scannerValue = scanner }
    }

    /// 流れを読む処理が置かれたか
    var hasReader: Bool {
        lock.withLock { readerValue != nil }
    }

    func setReader(_ reader: Task<Void, Never>) {
        lock.withLock { readerValue = reader }
    }

    /// 流れを読む処理を止める（流れを手放す）
    func cancelReader() {
        lock.withLock { readerValue }?.cancel()
    }

    /// 流れを 1 本読み始める（前の読む処理と、最後の操作の時刻を消す）
    func beginFollow() {
        lock.withLock {
            readerValue = nil
            lastActionValue = nil
        }
    }

    func actionStarted() {
        lock.withLock { busy += 1 }
    }

    func actionFinished() {
        lock.withLock {
            busy -= 1
            lastActionValue = Date()
        }
    }

    /// 打ち切ってよいか（全体で streamTimeoutSeconds か、操作の途中でなく、最後の操作から waitSeconds が過ぎた）
    func isSettled(since start: Date) -> Bool {
        lock.withLock {
            let now = Date()
            if now.timeIntervalSince(start) > SkyScannerScript.streamTimeoutSeconds {
                return true
            }
            guard busy == 0, let last = lastActionValue else {
                return false
            }
            return now.timeIntervalSince(last) > SkyScannerScript.waitSeconds
        }
    }

    /// 取り出しが来た（何枚目かを返す。場面29・30）
    func arrive() -> Int {
        lock.withLock {
            arrivalCount += 1
            return arrivalCount
        }
    }

    /// 来た取り出しの数
    var arrivals: Int {
        lock.withLock { arrivalCount }
    }

    /// 2 枚目の取り出しが操作を済ませた（場面29）
    func markPairDone() {
        lock.withLock { pairDoneValue = true }
    }

    var pairDone: Bool {
        lock.withLock { pairDoneValue }
    }
}

// MARK: - 端末の状態の偽物（台本用・タスク11.4）

/// スキャンの台本で使う端末の状態の偽物
///
/// - FakeSkyDeviceConditions（タスク10.1）と同じく、send で知らせを流し、温度と低電力の今の値も中身にそろえる。
///   events() は呼ぶたびに別の流れを返し、読む Task を止めた流れは外れる（activeStreamCount で見る・⑦）
/// - 加えて、流れごとに「読み手が次の知らせを求めた回数」を数え、send は、読み手がその知らせを受け取り終えて次を求めるか、
///   流れが外れるまで待つ（上限 waitSeconds）。スキャンは知らせを鍵の中でその場で受け付けてから次を求める形なので、
///   send が戻った時点で、スキャンはその知らせを受け付け終えている（知らせと、判定中の写真が終わる順を、時間に頼らずに決めるため）
/// - 外すのは、読む Task を止めたとき（AsyncStream(unfolding:onCancel:) の onCancel）。1 回も読まずに止められた流れも外れる。
///   FakeSkyDeviceConditions を包まずに別に置いたのは、包むと、1 回も読まずに止められたときに中の流れが外れないため
/// - 止めずに手放しただけの流れは外れない（スキャンは必ず読む Task を止めるので、台本ではこれで足りる）
/// - 「流れを取ったときに変わる温度」を渡すと、最初に events() を呼ばれたときに、温度の今の値だけをその値に変える（知らせは送らない。
///   流れを取る前に起きた変化の形・場面36）。先に流れを取ってから温度を読むスキャンは変わった後の値を読み、
///   先に温度を読むスキャンは変わる前の値を読んだまま、知らせも来ないので変化を落とす
final class SkyScannerConditions: SkyDeviceConditionsProviding, @unchecked Sendable {
    /// 1 本の流れの中身（鍵の中だけで触る）
    private final class Channel {
        /// まだ渡していない知らせ
        var queue: [SkyDeviceConditionEvent] = []
        /// 次の知らせを待っている読み手
        var waiter: CheckedContinuation<SkyDeviceConditionEvent?, Never>?
        /// 読み手が次の知らせを求めた回数
        var requests = 0
        /// この流れへ送った知らせの数
        var sent = 0
    }

    /// 読み手に渡すもの（今渡す知らせか、流れの終わり〔nil〕。または、来るまで待つ）
    private enum Delivery {
        case now(SkyDeviceConditionEvent?)
        case later
    }

    private let lock = NSLock()
    private var thermalValue: SkyThermalLevel
    private var lowPowerValue = false
    private var channels: [Int: Channel] = [:]
    private var made = 0
    /// 最初に流れを取ったときに変わる温度（1 回使ったら nil に戻す）
    private var thermalWhenSubscribedValue: SkyThermalLevel?

    /// - Parameters:
    ///   - thermal: はじめの温度（低電力ははじめオフ）
    ///   - thermalWhenSubscribed: 最初に流れを取ったときに変わる温度（知らせは送らない。nil なら変えない・場面36）
    init(thermal: SkyThermalLevel = .normal, thermalWhenSubscribed: SkyThermalLevel? = nil) {
        thermalValue = thermal
        thermalWhenSubscribedValue = thermalWhenSubscribed
    }

    var thermal: SkyThermalLevel {
        lock.withLock { thermalValue }
    }

    var isLowPowerMode: Bool {
        lock.withLock { lowPowerValue }
    }

    /// 今読まれている（外れていない）流れの数
    var activeStreamCount: Int {
        lock.withLock { channels.count }
    }

    func events() -> AsyncStream<SkyDeviceConditionEvent> {
        let number = lock.withLock { () -> Int in
            made += 1
            channels[made] = Channel()
            // 流れを取ったときに変わる温度（場面36）：今の値だけを変え、知らせは送らない
            if let level = thermalWhenSubscribedValue {
                thermalValue = level
                thermalWhenSubscribedValue = nil
            }
            return made
        }
        return AsyncStream(
            unfolding: { [self] in
                await self.nextEvent(on: number)
            },
            onCancel: { [self] in
                self.drop(number)
            }
        )
    }

    /// 知らせを流し、読み手がそれを受け取り終えて次の知らせを求めるか、流れが外れるまで待つ（上限 waitSeconds）。
    /// 温度・低電力の知らせなら、今の値も中身にそろえてから流す
    func send(_ event: SkyDeviceConditionEvent) async {
        let (handoffs, targets) = lock.withLock {
            () -> ([CheckedContinuation<SkyDeviceConditionEvent?, Never>], [(number: Int, sent: Int)]) in
            switch event {
            case let .thermalChanged(level):
                thermalValue = level
            case let .lowPowerChanged(isOn):
                lowPowerValue = isOn
            case .memoryWarning:
                break
            }
            var handoffs: [CheckedContinuation<SkyDeviceConditionEvent?, Never>] = []
            var targets: [(number: Int, sent: Int)] = []
            for number in channels.keys.sorted() {
                guard let channel = channels[number] else { continue }
                channel.sent += 1
                targets.append((number: number, sent: channel.sent))
                if let waiter = channel.waiter {
                    channel.waiter = nil
                    handoffs.append(waiter)
                } else {
                    channel.queue.append(event)
                }
            }
            return (handoffs, targets)
        }
        for waiter in handoffs {
            waiter.resume(returning: event)
        }
        _ = await SkyScannerScript.waitUntil(seconds: SkyScannerScript.waitSeconds) {
            self.lock.withLock {
                targets.allSatisfy { target in
                    // 外れた流れは待たない。外れていなければ、送った知らせの次を求めるまで待つ
                    guard let channel = self.channels[target.number] else {
                        return true
                    }
                    return channel.requests > target.sent
                }
            }
        }
    }

    /// 次の知らせを渡す（無ければ来るまで待つ）。外れた流れなら nil（流れの終わり）
    private func nextEvent(on number: Int) async -> SkyDeviceConditionEvent? {
        await withCheckedContinuation { (continuation: CheckedContinuation<SkyDeviceConditionEvent?, Never>) in
            let delivery = lock.withLock { () -> Delivery in
                guard let channel = channels[number] else {
                    return .now(nil)
                }
                channel.requests += 1
                guard channel.queue.isEmpty else {
                    return .now(channel.queue.removeFirst())
                }
                channel.waiter = continuation
                return .later
            }
            if case let .now(event) = delivery {
                continuation.resume(returning: event)
            }
        }
    }

    /// 読む Task が止められた流れを外す（待っている読み手には、流れの終わりを渡す）
    private func drop(_ number: Int) {
        let waiting = lock.withLock { () -> CheckedContinuation<SkyDeviceConditionEvent?, Never>? in
            let taken = channels[number]?.waiter
            channels[number] = nil
            return taken
        }
        waiting?.resume(returning: nil)
    }
}

// MARK: - 本物のスキャン

final class SkyPhotoScannerTests: XCTestCase {
    /// 本物のスキャンは、台本のどの場面のどの項目も期待どおり（場面が空でなく、場面の名前が重ならない）
    func testScannerScriptHolds() async {
        let problems = await SkyScannerScript.problems(SkyScannerScript.real)
        let found = SkyRuleTable.holdProblems(labels: SkyScannerScript.scenes.map(\.label), problems: problems)
        XCTAssertEqual(found, [])
    }
}
