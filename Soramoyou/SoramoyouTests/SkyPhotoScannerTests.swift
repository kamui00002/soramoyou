//
//  SkyPhotoScannerTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムのスキャンの台本のテスト（Kiro sky-photo-auto-album タスク11.2・タスク11.3・要件16.10）
//
//  - 台本（SkyScannerScript）は場面ごとに、偽物の写真ライブラリ・判定・記録を組んでスキャンを 1 回流し、
//    6 つの項目（① 最後の記録 ② 保存のまとめ方 ③ 読み取りの呼び出し ④ 書かない ⑤ 同時に判定した数 ⑥ 流れ）を期待と比べる
//  - 陽性対照（SkyPhotoScannerPositiveControlTests）も同じ台本を流す（台本の写しを作らない）。破れの文は「場面：項目：違う」
//  - 期待は直に書く（スキャンと同じ計算で期待を作らない）。時計は止まった時計（どの場面でも同じ時刻を返す）
//  - 対象の並びが識別子の順と違う場面を置く（並べ替える作りを赤にするため）
//  - 未処理（タスク11.3）は場面12〜15 で見る。未処理の件数（理由ごと）は ⑥ の進み具合の中で比べる。
//    完了する場面の期待は「判定した数＋未処理の合計＝総数」で検算してある
//  - 場面16 は、合わせた記録が今の記録と等しくても書くこと（書かない条件を記録の等しさで決めないこと・タスク11.3）を見る
//  - ④ はアルバムを置いた場面（1・6・15）だけで、⑤ は同時数の場面（5）だけで見る（⑤ は時間の安全網が要るため）
//  - 同時に 1 枚の場面は ③ の並びまで比べる。同時に 2 枚以上の場面（5）は、並びを見ずに中身だけを比べる
//  - テストのモジュールで共有する名前は SkyScanner で始める（ほかのタスクのテストと名前をぶつけないため）
//

import Foundation
@testable import Soramoyou
import XCTest

// MARK: - テストで流すスキャンの口

/// テストで流すスキャン（本物と、陽性対照の壊した作りを、同じ台本に流すための口）
protocol SkyScannerUnderTest: Sendable {
    func start(kind: SkyScanKind, targets: [SkyPhotoID]) async -> AsyncStream<SkyScanProgress>
}

/// 本物のスキャンも、テストの口で呼べるようにする（actor に隔離された start は、外から await で呼ぶ）
extension SkyPhotoScanner: SkyScannerUnderTest {}

/// スキャンに渡す偽物の一式
///
/// - 本物には library を読み取りの口としてだけ渡す（アルバムの口は渡さない・要件5.10）
/// - 壊した作りは、同じ library をアルバムの口としても使える（アルバムに書く作りを赤にするため）
struct SkyScannerPorts: Sendable {
    let library: FakeSkyLibrary
    let classifier: FakeSkyClassifier
    let store: FakeSkyRecordStore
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

    /// 破れの文に出す名前
    var label: String {
        switch self {
        case .records: "① 最後の記録"
        case .commits: "② 保存のまとめ方"
        case .fetches: "③ 読み取りの呼び出し"
        case .writes: "④ 書かない"
        case .overlap: "⑤ 同時に判定した数"
        case .progress: "⑥ 流れ"
        }
    }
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
}

/// 場面の期待
struct SkyScannerExpectation: Sendable {
    /// ① 流し終えた後の記録の全部
    var records: [SkyPhotoRecord]
    /// ② 反映された保存ごとの写真の集合（state は無く、removals は空であること）
    var commits: [Set<SkyPhotoID>]
    /// ③ 写真ライブラリに来た呼び出しの全部
    var calls: [FakeSkyLibraryCall]
    /// ⑥ 流れてきた進み具合の全部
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

    /// 流れが閉じるのを待つ上限（壊した作りが流れを閉じ忘れても止まらないため）
    static let streamTimeoutNanoseconds: UInt64 = 20_000_000_000

    /// 本物のスキャンを組む
    static let real: SkyScannerFactory = { ports in
        SkyPhotoScanner(
            reader: ports.library, classifier: ports.classifier, store: ports.store,
            policy: ports.policy, now: ports.now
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
        //   3〜5 枚目は「許可が変わった」の未処理として新しい記録を書き、数える。スキャンは止まらずに最後の窓まで回り、
        //   completed で終える（止めるのはタスク11.4）。判定した数 2＋未処理 3＝総数 5
        scene(
            13, "途中で許可が下がる",
            library: Array(1 ... 5), commitEvery: 2,
            hook: .lowersPermissionBeforeFetch(number: 3, authorization: .denied),
            expected: SkyScannerExpectation(
                records: [
                    fresh(1, .sky), fresh(2, .sky),
                    freshPending(3, .permissionChanged),
                    freshPending(4, .permissionChanged),
                    freshPending(5, .permissionChanged),
                ],
                commits: [ids(1, 2), ids(3, 4), ids(5)],
                calls: (1 ... 5).map { fetch($0) },
                progress: [
                    progress(.initial, total: 5, judged: 2, sky: 2, hold: 0, nonSky: 0, .running),
                    progress(
                        .initial, total: 5, judged: 2, sky: 2, hold: 0, nonSky: 0,
                        pending: [.permissionChanged: 2], .running
                    ),
                    progress(
                        .initial, total: 5, judged: 2, sky: 2, hold: 0, nonSky: 0,
                        pending: [.permissionChanged: 3], .running
                    ),
                    progress(
                        .initial, total: 5, judged: 2, sky: 2, hold: 0, nonSky: 0,
                        pending: [.permissionChanged: 3], .completed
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
    ]

    // MARK: 場面を書く道具

    /// 場面を組む。対象を渡さなければライブラリの並びのまま。同時に 1 枚・縮小版を許す・長辺 768・取り出しは全部できる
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
        /// ⑥ 流れてきた進み具合
        let progress: [SkyScanProgress]
        /// 流れが上限の時間の中で閉じた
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
        // ⑥ 段階の並び・種類・総数・数をまとめて比べる
        if seen.progress != expected.progress {
            broken.append(.progress)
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

        // 取り出しの前の処理
        let gauge = OverlapGauge()
        library.setImageFetchHook(fetchHook(scene.hook, library: library, store: store, gauge: gauge))

        // ④ の「前」は、アルバムを作った後で取る（準備でも印が進むため）
        let photosBefore = library.photos
        let tokenBefore = library.token
        let membersBefore = albumID.flatMap { library.members(of: $0) }

        let ports = SkyScannerPorts(
            library: library, classifier: classifier, store: store, policy: scene.policy, now: { SkyScannerScript.clock }
        )
        let scanner = make(ports)
        let stream = await scanner.start(kind: scene.kind, targets: scene.targets.map(SkyFixture.photo))
        let (progress, finished) = await collect(stream)

        // 読めなくした記録も、確かめのために読めるように戻す
        store.errors = FakeSkyRecordStore.Errors()
        let records: [SkyPhotoRecord]?
        do {
            records = try await store.records(.all)
        } catch {
            records = nil
        }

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

        return Observation(
            records: records,
            commits: store.commits.map { batch in
                BatchShape(ids: Set(batch.upserts.map(\.id)), removals: batch.removals, writesState: batch.state != nil)
            },
            calls: calls,
            wroteNothing: wroteNothing,
            maxOverlap: gauge.maxOverlap,
            progress: progress,
            finished: finished
        )
    }

    /// 流れを閉じるまで読む。上限の時間で閉じなければ、読むのをやめて finished を偽にする
    private static func collect(_ stream: AsyncStream<SkyScanProgress>) async -> (progress: [SkyScanProgress], finished: Bool) {
        let reader = Task { () -> (progress: [SkyScanProgress], finished: Bool) in
            var received: [SkyScanProgress] = []
            for await progress in stream {
                received.append(progress)
            }
            // 時間切れで止められたときは、閉じたのでなく読むのをやめた
            return (received, !Task.isCancelled)
        }
        let watchdog = Task {
            try? await Task.sleep(nanoseconds: SkyScannerScript.streamTimeoutNanoseconds)
            reader.cancel()
        }
        let result = await reader.value
        watchdog.cancel()
        return result
    }

    /// 取り出しの前に呼ぶ処理を作る（場面の種類ごと）
    private static func fetchHook(
        _ hook: SkyScannerHook,
        library: FakeSkyLibrary,
        store: FakeSkyRecordStore,
        gauge: OverlapGauge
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

// MARK: - 本物のスキャン

final class SkyPhotoScannerTests: XCTestCase {
    /// 本物のスキャンは、台本のどの場面のどの項目も期待どおり（場面が空でなく、場面の名前が重ならない）
    func testScannerScriptHolds() async {
        let problems = await SkyScannerScript.problems(SkyScannerScript.real)
        let found = SkyRuleTable.holdProblems(labels: SkyScannerScript.scenes.map(\.label), problems: problems)
        XCTAssertEqual(found, [])
    }
}
