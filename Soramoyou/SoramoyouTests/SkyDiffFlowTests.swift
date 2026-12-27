//
//  SkyDiffFlowTests.swift ⭐️
//  SoramoyouTests
//
//  判定し直しても状態を変えないことを、差分の流れで確かめる（Kiro sky-photo-auto-album タスク 19.4・要件 10.10・10.11・16.10）
//
//  - 出荷のコードは足さない。差分スキャン（タスク 20.1）がつなぐ順に、出荷の規則をテストの中でつなぐ：
//    変更の列と書き込みの窓を SkyChangeHistoryMerge.changes で畳む → SkyAlbumRules.diffPlan →
//    toMark を記録へ・toRemove を記録から外す・latestToken を保存 → toJudge を、場面に書いた判定器の答えで
//    SkyAlbumRules.mergeJudgement に合わせる。履歴が使えない回は SkyAlbumRules.fullResyncPlan に回す
//  - 係・本物のスキャン・偽物の写真ライブラリは使わない（係とつないだ流れはタスク 20.2）
//  - 場面は台本（表の 1 行でなく、回を重ねる）。変更の列は場面ごとに 1 本で、回ごとに保存した印より後だけを読む。
//    判定し直しの回は列に何も足さない（2 回目の入力を手で書くと、空と空の一致で緑に化けるため）
//  - 期待は、回ごとの道筋・判定した写真の並び・印を立てた記録と、最後の記録（まるごと）と、写真ごとの判定した回数。
//    期待は手で書いた（規則と同じ計算で期待を作らない）
//  - 陽性対照は SkyDiffFlowPositiveControlTests（本物の規則を包んで 1 か所だけ変え、同じ台本に流す）
//  - 形は 2026-12-24 に利用者が承認した（4 問とも推し）
//

import Foundation
@testable import Soramoyou
import XCTest

final class SkyDiffFlowTests: XCTestCase {
    /// 本物の規則で、どの場面も期待どおり（台本の形の破れも、ここでだけ見る）
    func testDiffFlowHolds() {
        let scenes = SkyDiffFlowTable.scenes
        let found = SkyRuleTable.holdProblems(
            labels: scenes.map(\.label),
            problems: SkyDiffFlowTable.shapeProblems(scenes) + SkyDiffFlowTable.problems(scenes, .real)
        )
        XCTAssertEqual(found, [])
    }
}

// MARK: - 流れでつなぐ規則

/// 差分の流れでつなぐ規則（本物は出荷の規則。陽性対照は、本物を包んで 1 か所だけ変える）
struct SkyDiffFlowRules {
    /// 変更の列を差分に畳む（列・読み始めた印・書き込みの窓）
    var changes: ([SkyChangeHistoryEntry], SkyChangeToken, [SkySelfWriteWindow]) throws -> SkyLibraryChanges
    /// 差分から計画を決める（差分・範囲の写真・今ある写真・記録・版・記録を書き換える時刻）
    var diffPlan: (
        SkyLibraryChanges, [SkyPhotoID], Set<SkyPhotoID>, SkyRecordIndex, SkyClassifierVersion, Date
    ) -> SkyDiffPlan
    /// 履歴が使えないときの計画を決める（範囲の写真・今ある写真・記録・版・記録を書き換える時刻）
    var fullResyncPlan: ([SkyPhotoID], Set<SkyPhotoID>, SkyRecordIndex, SkyClassifierVersion, Date) -> SkyDiffPlan
    /// 1 枚の判定の結果を記録に合わせる（結果・写真・記録・時刻）
    var mergeJudgement: (SkyJudgeOutcome, SkyPhotoID, SkyRecordIndex, Date) -> SkyPhotoRecord

    /// 出荷の規則そのまま（クロージャを持つ型なので、共有の static let にせず毎回組む）
    static var real: SkyDiffFlowRules {
        SkyDiffFlowRules(
            changes: { entries, since, windows in
                try SkyChangeHistoryMerge.changes(entries, since: since, selfWrites: windows)
            },
            diffPlan: { changes, library, existing, records, version, date in
                SkyAlbumRules.diffPlan(
                    // 日時を比べられない写真で流す（日時のある流れは SkyAlbumModificationDateFlowTests・タスク21.5）
                    changes, library: library, existing: existing, modificationDates: [:], records: records,
                    version: version, at: date
                )
            },
            fullResyncPlan: { library, existing, records, version, date in
                SkyAlbumRules.fullResyncPlan(
                    library: library, existing: existing, records: records, version: version, at: date
                )
            },
            mergeJudgement: { outcome, id, records, date in
                SkyAlbumRules.mergeJudgement(outcome, modificationDate: nil, for: id, in: records, at: date)
            }
        )
    }
}

// MARK: - 台本の形

/// 差分の流れの 1 回（入力の「この回の前に列に足される件」と、この回の期待）
struct SkyDiffFlowRound {
    /// この回の前に、変更の列の後ろに足される件（判定し直しの回は空。2 回目の入力は書かずに、保存した印から導く）
    let arriving: [SkyChangeHistoryEntry]
    /// 期待：履歴が使えず、全件の突き合わせに回ったか
    let resynced: Bool
    /// 期待：判定した写真（判定した並びのまま）
    let judged: [SkyPhotoID]
    /// 期待：印を立てた記録
    let marked: [SkyPhotoRecord]
}

/// 差分の流れの場面（台本）
struct SkyDiffFlowScene {
    /// 場面の名前（破れの文に出るので、場面ごとに違う名前にする）
    let label: String
    /// 今スキャンの範囲にある写真（新しい順。識別子の順と違えてある）
    let library: [SkyPhotoID]
    /// 今もライブラリにある写真（差分と全件の突き合わせの existing は、記録の写真のうち、ここにあるもの）
    let present: Set<SkyPhotoID>
    /// 始めの記録
    let records: [SkyPhotoRecord]
    /// 本機能の書き込みの窓（記録の pendingSelfWrites の代わり。どの回にも同じものを渡す）
    let windows: [SkySelfWriteWindow]
    /// 判定器の答え（写真ごと。n 回目の判定は n 番目の答えで、尽きたら最後の答え）。
    /// 本物では判定しない写真にも書く（壊した作りが判定したときに、落ちずに記録へ出すため）
    let answers: [SkyPhotoID: [SkyJudgeOutcome]]
    /// 回ごとの入力と期待（回の数はここで決める。静かになるまで回すと、壊した作りで止まらなくなるため）
    let rounds: [SkyDiffFlowRound]
    /// 期待：最後の記録（まるごと）
    let finalRecords: [SkyPhotoRecord]
    /// 期待：写真ごとの判定した回数（書かない写真は 0 回）
    let judgeCounts: [SkyPhotoID: Int]
}

/// 場面の 1 回を流して見えたもの
struct SkyDiffFlowObserved: Equatable {
    /// 履歴が使えず、全件の突き合わせに回ったか
    let resynced: Bool
    /// 判定した写真（計画の toJudge の並びのまま）
    let judged: [SkyPhotoID]
    /// 印を立てた記録（計画の toMark）
    let marked: [SkyPhotoRecord]
    /// 流れを続けられなかった理由（保存した印が列に無い・履歴が使えない以外のエラー）。続けられたら nil
    let broken: String?
}

/// 場面を流した結果
struct SkyDiffFlowResult {
    /// 回ごとに見えたもの（台本の回と同じ数）
    let observed: [SkyDiffFlowObserved]
    /// 最後の記録
    let records: SkyRecordIndex
    /// 写真ごとの判定した回数（判定した写真だけ）
    let judgeCounts: [SkyPhotoID: Int]
}

// MARK: - 流れと台本

/// 差分の流れの台本と、流して破れを集める道具
enum SkyDiffFlowTable {
    /// 場面の名前（陽性対照の期待の破れでも使う）
    enum Label {
        static let swing = "窓の外の更新で判定が振れる"
        static let insideOnly = "窓の中だけの更新"
        static let afterWindow = "直後の印の後に 1 件"
        static let pendingRejudge = "判定し直しが未処理で返る"
        static let resync = "印が残ったまま履歴が使えない"
    }

    // MARK: 流す

    /// 場面を、渡された規則で台本の回の数だけ流す
    ///
    /// - 1 回の流れ：保存した印より後の件を読む → 畳む → 計画を決める（履歴が使えなければ全件の突き合わせ）→
    ///   toMark を記録へ・toRemove を記録から外す・印を保存（20.1 では 1 回の保存）→ toJudge を、台本の答えで記録に合わせる。
    ///   合わせるのは、印を書いた後の記録（印を立てる前の記録で合わせると、未処理が返ったときに印が消えるため）
    /// - 全件の突き合わせの回も、保存する印を列の最後の件の印まで進める（20.1 は、写真の並びを読む前に読んだ今の印を保存する。
    ///   台本では、その間に何も届かないので同じ印になる。進めるので、次の回は差分に戻る。2026-12-25 に利用者が期待の変更を承認した）
    /// - 日時は回ごと・段ごとに違える（印を立てる時刻と合わせる時刻）。同じだと、判定し直しを 1 回多くしても
    ///   最後の記録が変わらず、赤にならないため
    static func run(_ scene: SkyDiffFlowScene, _ rules: SkyDiffFlowRules) -> SkyDiffFlowResult {
        var records = SkyFixture.index(scene.records)
        // 変更の列（場面ごとに 1 本。回の前に届いた件を後ろに足していく）
        var history: [SkyChangeHistoryEntry] = []
        // 保存した印（始めは読み始めの印）
        var saved = startToken
        var calls: [SkyPhotoID: Int] = [:]
        var observed: [SkyDiffFlowObserved] = []
        for (offset, round) in scene.rounds.enumerated() {
            let number = offset + 1
            history += round.arriving
            // 保存した印より後の件だけを読む（判定し直しの回は何も届いていないので、ここで空になる）
            guard let unread = entries(after: saved, in: history) else {
                observed.append(SkyDiffFlowObserved(resynced: false, judged: [], marked: [], broken: "保存した印が列に無い"))
                continue
            }
            let plan: SkyDiffPlan
            let resynced: Bool
            // 次に保存する印（全件の突き合わせの回は、列の最後の件の印＝今の印の代わり）
            let latest: SkyChangeToken?
            // 記録の写真のうち、今もライブラリにある写真（差分でも全件の突き合わせでも、同じ読み方で渡す）
            let existing = Set(records.keys).intersection(scene.present)
            do {
                let changes = try rules.changes(unread, saved, scene.windows)
                plan = rules.diffPlan(
                    changes, scene.library, existing, records, SkyFixture.currentVersion, markDate(number)
                )
                resynced = false
                latest = changes.latestToken
            } catch SkyAlbumError.historyUnavailable {
                // 履歴が使えない＝全件の突き合わせ（6.5）
                plan = rules.fullResyncPlan(
                    scene.library, existing, records, SkyFixture.currentVersion, markDate(number)
                )
                resynced = true
                latest = history.last?.token
            } catch {
                observed.append(SkyDiffFlowObserved(resynced: false, judged: [], marked: [], broken: "履歴が使えない以外のエラー"))
                continue
            }
            // 印を立てた記録を書き、消えた写真の記録を外し、印を保存する（20.1 では 1 回の保存で書く）
            for record in plan.toMark {
                records[record.id] = record
            }
            for id in plan.toRemove {
                records[id] = nil
            }
            if let latest {
                saved = latest
            }
            // 判定する写真を、台本の答えで記録に合わせる（印を書いた後の記録で合わせる）
            for id in plan.toJudge {
                let count = calls[id, default: 0]
                calls[id] = count + 1
                records[id] = rules.mergeJudgement(answer(in: scene, for: id, call: count), id, records, judgeDate(number))
            }
            observed.append(SkyDiffFlowObserved(resynced: resynced, judged: plan.toJudge, marked: plan.toMark, broken: nil))
        }
        return SkyDiffFlowResult(observed: observed, records: records, judgeCounts: calls)
    }

    /// 保存した印より後の件。読み始めの印なら列の全部。列に無い印なら nil（流れの破れにする。空で返すと止まって見えるため）
    private static func entries(after saved: SkyChangeToken, in history: [SkyChangeHistoryEntry]) -> [SkyChangeHistoryEntry]? {
        if saved == startToken {
            return history
        }
        guard let position = history.firstIndex(where: { $0.token == saved }) else {
            return nil
        }
        return Array(history[(position + 1)...])
    }

    /// 台本の判定器の答え（n 回目の判定は n 番目の答え。尽きたら最後の答え）
    private static func answer(in scene: SkyDiffFlowScene, for id: SkyPhotoID, call: Int) -> SkyJudgeOutcome {
        guard let answers = scene.answers[id], let last = answers.last else {
            // 台本に答えの無い写真（台本の形の確かめで破れにする）。落とさずに未処理を返す
            return .pending(.loadFailed)
        }
        return call < answers.count ? answers[call] : last
    }

    // MARK: 破れ

    /// 場面を流し、期待と違った所の破れを、場面の順に返す（空なら守れている）
    static func problems(_ scenes: [SkyDiffFlowScene], _ rules: SkyDiffFlowRules) -> [String] {
        scenes.flatMap { problems(in: $0, rules) }
    }

    /// 1 つの場面の破れ。回ごとに「道筋・判定した写真・印を立てた記録」、最後に「最後の記録・判定した回数」の順
    static func problems(in scene: SkyDiffFlowScene, _ rules: SkyDiffFlowRules) -> [String] {
        let result = run(scene, rules)
        var found: [String] = []
        // run は台本の回と同じ数だけ見えたものを返す
        for (offset, pair) in zip(scene.rounds, result.observed).enumerated() {
            let (expected, actual) = pair
            let prefix = "\(scene.label) 回\(offset + 1)"
            if let broken = actual.broken {
                found.append("\(prefix)：\(broken)")
                continue
            }
            if actual.resynced != expected.resynced {
                found.append("\(prefix)：道筋")
            }
            if actual.judged != expected.judged {
                found.append("\(prefix)：判定した写真")
            }
            if actual.marked != expected.marked {
                found.append("\(prefix)：印を立てた記録")
            }
        }
        if result.records != SkyFixture.index(scene.finalRecords) {
            found.append("\(scene.label)：最後の記録")
        }
        // 0 回の写真は、書いても書かなくても同じにして比べる
        if result.judgeCounts.filter({ $0.value > 0 }) != scene.judgeCounts.filter({ $0.value > 0 }) {
            found.append("\(scene.label)：判定した回数")
        }
        return found
    }

    /// 台本の形の破れ（本物の確かめにだけ入れる。陽性対照の破れには入れない）
    ///
    /// - 1 回目の判定する写真が空の場面は、空と空の一致で緑に化けるので破れにする
    /// - 最後の回の判定する写真か印を立てた記録が空でない場面は、止まったかを見ていないので破れにする
    /// - 範囲の写真に判定器の答えが無い場面は、壊した作りが判定したときに台本の外へ出るので破れにする
    static func shapeProblems(_ scenes: [SkyDiffFlowScene]) -> [String] {
        scenes.flatMap { scene -> [String] in
            var found: [String] = []
            if scene.rounds.first?.judged.isEmpty ?? true {
                found.append("\(scene.label)：1 回目の判定する写真が空")
            }
            if let last = scene.rounds.last, !(last.judged.isEmpty && last.marked.isEmpty) {
                found.append("\(scene.label)：最後の回が空でない")
            }
            if scene.library.contains(where: { scene.answers[$0]?.isEmpty ?? true }) {
                found.append("\(scene.label)：判定器の答えの無い写真がある")
            }
            return found
        }
    }

    // MARK: 見本の値

    /// 見本の印（h0 が読み始めの印、h1 から列の件の印）
    static func token(_ number: Int) -> SkyChangeToken {
        SkyChangeToken(archived: Data("h\(number)".utf8))
    }

    /// 読み始めの印（始めに保存してある印）
    static var startToken: SkyChangeToken {
        token(0)
    }

    /// その回の、印を立てる時刻（diffPlan に渡す）
    static func markDate(_ round: Int) -> Date {
        SkyFixture.date(TimeInterval(round) * 100)
    }

    /// その回の、判定の結果を記録に合わせる時刻（印を立てる時刻より後）
    static func judgeDate(_ round: Int) -> Date {
        SkyFixture.date(TimeInterval(round) * 100 + 50)
    }

    /// 番号の写真を、書いた順に並べる
    private static func ids(_ numbers: Int...) -> [SkyPhotoID] {
        numbers.map { SkyFixture.photo($0) }
    }

    /// 番号の写真の集合
    private static func photoSet(_ numbers: [Int]) -> Set<SkyPhotoID> {
        Set(numbers.map { SkyFixture.photo($0) })
    }

    /// 列の 1 件（印は h(number)・詳細はどちらもある）
    private static func entry(
        _ number: Int,
        inserted: [Int] = [],
        updated: [Int] = [],
        albumsUpdated: [Int] = []
    ) -> SkyChangeHistoryEntry {
        SkyChangeHistoryEntry(
            token: token(number),
            photos: SkyChangeSets(inserted: photoSet(inserted), updated: photoSet(updated), deleted: []),
            albums: SkyChangeSets(inserted: [], updated: Set(albumsUpdated.map { SkyFixture.album($0) }), deleted: [])
        )
    }

    /// 写真の詳細が無い件（PhotoKit が詳細を出せなかった件。1 件でもあれば履歴が使えない）
    private static func detailless(_ number: Int) -> SkyChangeHistoryEntry {
        SkyChangeHistoryEntry(token: token(number), photos: nil, albums: SkyChangeSets(inserted: [], updated: [], deleted: []))
    }

    /// 書き込みの窓（直前の印・直後の印の番号と、窓の写真の番号）
    private static func window(_ before: Int, _ after: Int, _ photoNumbers: [Int]) -> SkySelfWriteWindow {
        SkySelfWriteWindow(before: token(before), after: token(after), ids: photoSet(photoNumbers))
    }

    /// 台本の 1 回
    private static func round(
        arriving: [SkyChangeHistoryEntry] = [],
        resynced: Bool = false,
        judged: [SkyPhotoID],
        marked: [SkyPhotoRecord] = []
    ) -> SkyDiffFlowRound {
        SkyDiffFlowRound(arriving: arriving, resynced: resynced, judged: judged, marked: marked)
    }

    // MARK: 台本

    /// 場面の台本（期待は手で書いた）
    static var scenes: [SkyDiffFlowScene] {
        [swing, insideOnly, afterWindow, pendingRejudge, resync]
    }

    /// (a) 窓の外の更新で、除外・追加済み（手）・追加済み（自動）の判定が逆に振れる（10.10）。
    /// 関係と確認の選択はそのまま・印は下り・判定は新しい物。次の回は何も判定せず、印も立てない
    private static var swing: SkyDiffFlowScene {
        SkyDiffFlowScene(
            label: Label.swing,
            library: ids(3, 1, 2),
            present: photoSet([1, 2, 3]),
            records: [
                // 確認の画面で外した空＝除外
                SkyFixture.record(1, SkyFixture.judged(.sky), membership: .excluded, reviewChoice: .dropped),
                // 採った保留＝手の追加済み
                SkyFixture.record(2, SkyFixture.judged(.hold), membership: .added(automatically: false), reviewChoice: .adopted),
                // 高信頼度の空＝自動の追加済み
                SkyFixture.record(3, SkyFixture.judged(.sky, highConfidence: true), membership: .added(automatically: true)),
            ],
            windows: [],
            answers: [
                // 除外の写真が高信頼度の空に、追加済みの写真が非該当に振れる
                SkyFixture.photo(1): [SkyFixture.judged(.sky, highConfidence: true)],
                SkyFixture.photo(2): [SkyFixture.judged(.nonSky)],
                SkyFixture.photo(3): [SkyFixture.judged(.nonSky)],
            ],
            rounds: [
                round(
                    arriving: [entry(1, updated: [1, 2]), entry(2, updated: [3])],
                    judged: ids(3, 1, 2),
                    marked: [
                        SkyFixture.record(
                            3, SkyFixture.judged(.sky, highConfidence: true),
                            membership: .added(automatically: true), needsRejudge: true, updatedAt: markDate(1)
                        ),
                        SkyFixture.record(
                            1, SkyFixture.judged(.sky),
                            membership: .excluded, reviewChoice: .dropped, needsRejudge: true, updatedAt: markDate(1)
                        ),
                        SkyFixture.record(
                            2, SkyFixture.judged(.hold),
                            membership: .added(automatically: false), reviewChoice: .adopted, needsRejudge: true, updatedAt: markDate(1)
                        ),
                    ]
                ),
                // 判定し直しの回（列に何も足さない）
                round(judged: []),
            ],
            finalRecords: [
                SkyFixture.record(
                    1, SkyFixture.judged(.sky, highConfidence: true),
                    membership: .excluded, reviewChoice: .dropped, updatedAt: judgeDate(1)
                ),
                SkyFixture.record(
                    2, SkyFixture.judged(.nonSky),
                    membership: .added(automatically: false), reviewChoice: .adopted, updatedAt: judgeDate(1)
                ),
                SkyFixture.record(3, SkyFixture.judged(.nonSky), membership: .added(automatically: true), updatedAt: judgeDate(1)),
            ],
            judgeCounts: [SkyFixture.photo(1): 1, SkyFixture.photo(2): 1, SkyFixture.photo(3): 1]
        )
    }

    /// (b) 窓の中だけの更新（本機能の書き込み・10.11）。その写真は 1 回も判定しない。
    /// 1 回目の判定する写真を空にしないため、記録の無い写真（直前の印の件で足された）を混ぜる
    private static var insideOnly: SkyDiffFlowScene {
        SkyDiffFlowScene(
            label: Label.insideOnly,
            library: ids(3, 2),
            present: photoSet([2, 3]),
            records: [
                // 本機能が専用アルバムに加えた写真
                SkyFixture.record(2, SkyFixture.judged(.sky), membership: .added(automatically: false)),
            ],
            // 直前の印が h1（列の 1 件目）、直後の印が h3（列の最後の件）
            windows: [window(1, 3, [2])],
            answers: [
                // 写真 2 は本物では判定しない（壊した作りが判定したときに、非該当に振れて記録に出る）
                SkyFixture.photo(2): [SkyFixture.judged(.nonSky)],
                SkyFixture.photo(3): [SkyFixture.judged(.sky)],
            ],
            rounds: [
                round(
                    arriving: [entry(1, inserted: [3]), entry(2, updated: [2], albumsUpdated: [1]), entry(3, updated: [2])],
                    judged: ids(3)
                ),
                round(judged: []),
            ],
            finalRecords: [
                SkyFixture.record(2, SkyFixture.judged(.sky), membership: .added(automatically: false)),
                SkyFixture.record(3, SkyFixture.judged(.sky), updatedAt: judgeDate(1)),
            ],
            judgeCounts: [SkyFixture.photo(2): 0, SkyFixture.photo(3): 1]
        )
    }

    /// (c) タスク 5.2 の形（窓＋直後の印の後に、窓の写真の更新が 1 件）。その写真をちょうど 1 回判定し、
    /// 次の回は判定しない（窓は広げず、1 回の判定し直しを許す・2026-12-24 の利用者の決定）
    private static var afterWindow: SkyDiffFlowScene {
        SkyDiffFlowScene(
            label: Label.afterWindow,
            library: ids(2, 1),
            present: photoSet([1, 2]),
            records: [
                // 採った保留を、本機能が専用アルバムに加えた
                SkyFixture.record(1, SkyFixture.judged(.hold), membership: .added(automatically: false), reviewChoice: .adopted),
                // 変更の無い写真（判定しない）
                SkyFixture.record(2, SkyFixture.judged(.nonSky)),
            ],
            // 直前の印が読み始めの印（h0）、直後の印が h2。h3 は直後の印の後の 1 件
            windows: [window(0, 2, [1])],
            answers: [
                SkyFixture.photo(1): [SkyFixture.judged(.sky)],
                SkyFixture.photo(2): [SkyFixture.judged(.sky)],
            ],
            rounds: [
                round(
                    arriving: [entry(1, updated: [1], albumsUpdated: [1]), entry(2, updated: [1]), entry(3, updated: [1])],
                    judged: ids(1),
                    marked: [
                        SkyFixture.record(
                            1, SkyFixture.judged(.hold),
                            membership: .added(automatically: false), reviewChoice: .adopted, needsRejudge: true, updatedAt: markDate(1)
                        ),
                    ]
                ),
                round(judged: []),
            ],
            finalRecords: [
                SkyFixture.record(
                    1, SkyFixture.judged(.sky),
                    membership: .added(automatically: false), reviewChoice: .adopted, updatedAt: judgeDate(1)
                ),
                SkyFixture.record(2, SkyFixture.judged(.nonSky)),
            ],
            judgeCounts: [SkyFixture.photo(1): 1, SkyFixture.photo(2): 0]
        )
    }

    /// (d) 判定し直しが未処理で返る（取り出せない）。印と関係が残り、列に何も足されなくても次の回で判定し、
    /// 判定できたら印が下りて止まる
    private static var pendingRejudge: SkyDiffFlowScene {
        SkyDiffFlowScene(
            label: Label.pendingRejudge,
            library: ids(1, 2),
            present: photoSet([1, 2]),
            records: [
                SkyFixture.record(1, SkyFixture.judged(.sky, highConfidence: true), membership: .added(automatically: true)),
                // 変更の無い写真（判定しない）
                SkyFixture.record(2, SkyFixture.judged(.hold), reviewChoice: .dropped),
            ],
            windows: [],
            answers: [
                // 1 回目は取り出せず、2 回目に判定できる
                SkyFixture.photo(1): [.pending(.loadFailed), SkyFixture.judged(.sky)],
                SkyFixture.photo(2): [SkyFixture.judged(.sky)],
            ],
            rounds: [
                round(
                    arriving: [entry(1, updated: [1])],
                    judged: ids(1),
                    marked: [
                        SkyFixture.record(
                            1, SkyFixture.judged(.sky, highConfidence: true),
                            membership: .added(automatically: true), needsRejudge: true, updatedAt: markDate(1)
                        ),
                    ]
                ),
                // 判定し直しの回（列に何も足さない）。印が残っているので判定する。印は立て直さない
                round(judged: ids(1)),
                round(judged: []),
            ],
            finalRecords: [
                SkyFixture.record(1, SkyFixture.judged(.sky), membership: .added(automatically: true), updatedAt: judgeDate(2)),
                SkyFixture.record(2, SkyFixture.judged(.hold), reviewChoice: .dropped),
            ],
            judgeCounts: [SkyFixture.photo(1): 2, SkyFixture.photo(2): 0]
        )
    }

    /// (e) 印が残ったまま履歴が使えなくなる（詳細なしの件）。全件の突き合わせへ回っても、印の残る写真は判定され、
    /// 関係は変わらず印が下りる。印を進めるので、次の回は差分に戻り、何も判定しない
    private static var resync: SkyDiffFlowScene {
        SkyDiffFlowScene(
            label: Label.resync,
            library: ids(2, 1),
            present: photoSet([1, 2]),
            records: [
                // 確認の画面で外した空＝除外
                SkyFixture.record(1, SkyFixture.judged(.sky), membership: .excluded, reviewChoice: .dropped),
                // 変更の無い写真（全件の突き合わせでも判定しない＝既知の制約）
                SkyFixture.record(2, SkyFixture.judged(.nonSky)),
            ],
            windows: [],
            answers: [
                // 1 回目は端末に無く（iCloud にしか無い）、2 回目に判定できる
                SkyFixture.photo(1): [.pending(.iCloudOnly), SkyFixture.judged(.nonSky)],
                SkyFixture.photo(2): [SkyFixture.judged(.sky)],
            ],
            rounds: [
                round(
                    arriving: [entry(1, updated: [1])],
                    judged: ids(1),
                    marked: [
                        SkyFixture.record(
                            1, SkyFixture.judged(.sky),
                            membership: .excluded, reviewChoice: .dropped, needsRejudge: true, updatedAt: markDate(1)
                        ),
                    ]
                ),
                // 詳細なしの件が届き、履歴が使えなくなる
                round(arriving: [detailless(2)], resynced: true, judged: ids(1)),
                // 列に何も足さない。印を進めたので、詳細なしの件はもう読まず、差分に戻る
                round(judged: []),
            ],
            finalRecords: [
                SkyFixture.record(
                    1, SkyFixture.judged(.nonSky),
                    membership: .excluded, reviewChoice: .dropped, updatedAt: judgeDate(2)
                ),
                SkyFixture.record(2, SkyFixture.judged(.nonSky)),
            ],
            judgeCounts: [SkyFixture.photo(1): 2, SkyFixture.photo(2): 0]
        )
    }
}
