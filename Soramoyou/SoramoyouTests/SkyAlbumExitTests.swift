//
//  SkyAlbumExitTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの出口（専用アルバムの準備・同じ名前のアルバムの扱い・確かめた写真を渡す部分・
//  消えた後の作り直しと改名・出口に渡す名前・アルバムから外す部分）のテスト
//  （Kiro sky-photo-auto-album タスク12.1〜タスク12.4・タスク14.5・要件16.10）
//
//  - 偽物の写真ライブラリ（FakeSkyLibrary。アルバムの口と読み取りの口を兼ねる）と偽物の記録（FakeSkyRecordStore）で場面を組み、
//    出口に流す（台本）
//  - 場面ごとに見る項目は 3 つ：結果（最後の 1 手の値か、投げたエラー）／呼び出し（偽物のライブラリに来た呼び出しの全部）／
//    記録（反映した commit の状態の並び・写真の記録の書き換えの数・commit を試みた回数・場面の後の写真の記録）
//  - 破れの文は「場面・項目：期待と違う」。本物では破れが空になることを見る（SkyRuleTable.holdProblems を通す）
//  - 陽性対照は SkyAlbumExitPositiveControlTests。壊した出口は、そちらのファイルの中だけに置く
//  - 写真とアルバムの識別子は見本（p01・a01）。偽物のライブラリは、アルバムを作った順に a01, a02… と振り、消しても番号を戻さない。
//    期待の ID は、この順で直に書く
//  - 出口は止まった時計（SkyFixture.date(500)）で記録を書き換える。見本の記録の時刻（SkyFixture.date() の 0 秒）と違えて、
//    書き換えたかを見分ける
//  - 変更履歴の印は、偽物のライブラリが変わるたびに t0 から 1 つ進む（アルバムを作る・消す・写真を消す・加える・外す・新しい写真を撮る）。
//    書き込みの窓の期待の印は、場面の組み方の手を数えて直に書く（組み方の行に、その手の後の印を書いておく）
//  - 期待は直に書く（出口や規則と同じ計算で作らない）
//  - 出口は場面ごとの名前で組む（既定は決まった名前＝設定の albumTitle）。名前を違えた場面（T1〜T3・タスク12.4）は、
//    前からの場面の名前だけを差し替えた写しで、出口が渡された名前を使うか（設定の名前を出口の中で直に使わないか）を見る
//  - タスク17.12 で、確定で入る並びの確かめ（O1・O2）を足した。台本の 3 項目は並びを見ないので、表の外の確かめにした
//    （表に項目を足すと、陽性対照の期待の破れが全部動くため）
//  - タスク14.5 で、追加済みの写真をアルバムから外す口（removeFromAlbum）の場面（M1〜M17）を末尾に足した。
//    結果は、外せたか（true・false）か投げたエラーで見る。読み直しの前にアルバムが消される場面（M11）と、
//    外している間に状態が書き換えられる場面（M17）は、偽物のライブラリの呼び出しの前に呼ぶ処理（setCallHook）で作る
//  - 本物と陽性対照のファイルで共有するもの（口・工場の型・場面・流し手・結果の型）だけを internal にし、
//    名前を SkyAlbumExit で始める（同じテストのモジュールに足すほかのファイルの名前とぶつけないため）
//

import Foundation
@testable import Soramoyou
import XCTest

// MARK: - テスト側の口

/// テストが出口を呼ぶ口。本物の PhotosAlbumExit も、陽性対照の壊した出口も、この口で同じ台本に流す
protocol SkyAlbumExitUnderTest: Sendable {
    func prepare() async -> SkyAlbumPreparation
    func resolve(_ choice: SkyAlbumChoice) async throws -> SkyAlbumSnapshot
    func deliver(_ plan: SkyApplyPlan) async -> SkyDeliveryResult
    /// 消えた後の作り直し（タスク12.3）
    func recreate() async throws -> SkyAlbumSnapshot
    /// アルバムから外す（タスク14.5）
    func removeFromAlbum(_ id: SkyPhotoID) async throws -> Bool
}

extension PhotosAlbumExit: SkyAlbumExitUnderTest {}

/// 出口を組む関数の形（アルバムの口・読み取りの口・記録の口・決まった名前・記録を書き換える時刻を読む時計を受け取る）
typealias SkyAlbumExitFactory = (
    any SkyAlbumAccessing,
    any SkyPhotoLibraryReading,
    any SkyAlbumRecordStoring,
    String,
    @escaping @Sendable () -> Date
) -> any SkyAlbumExitUnderTest

// MARK: - 場面の型

/// 場面の 1 手
enum SkyAlbumExitStep: Equatable {
    /// 準備を読む（prepare）
    case prepare
    /// 選んだ結果を受ける（resolve）
    case resolve(SkyAlbumChoice)
    /// 確かめた写真を渡す（deliver・タスク12.2）
    case deliver(SkyApplyPlan)
    /// 消えた後に作り直す（recreate・タスク12.3）
    case recreate
    /// アルバムから外す（removeFromAlbum・タスク14.5）
    case remove(SkyPhotoID)
}

/// 場面の最後の 1 手の結果
enum SkyAlbumExitOutcome: Equatable {
    /// prepare が返した値
    case prepared(SkyAlbumPreparation)
    /// resolve が返した値
    case resolved(SkyAlbumSnapshot)
    /// resolve・recreate・removeFromAlbum が投げた本機能のエラー
    case threw(SkyAlbumError)
    /// resolve・recreate・removeFromAlbum が本機能のエラーでないものを投げた（出口は取り消しも cancelled に写すので、本物では来ない）
    case threwForeign
    /// deliver が返した値（deliver は投げない）
    case delivered(SkyDeliveryResult)
    /// recreate が返した値（タスク12.3）
    case recreated(SkyAlbumSnapshot)
    /// removeFromAlbum が返した値（外して記録に書けたら true・追加済みでなければ false・タスク14.5）
    case removed(Bool)
}

/// 場面の後の記録の様子
///
/// 状態は、最後の値ではなく書いた並びで見る（同じ値を書き直しても、ここで分かるようにするため）。
/// 写真の記録は、書き換えの数と、場面の後の記録の両方で見る（渡す場面で、追加済み・除外・時刻を見分けるため）
struct SkyAlbumExitRecordTrace: Equatable {
    /// 反映した commit の状態の並び（来た順。状態を渡さなかった commit は nil。投げた commit は入らない）
    let writtenStates: [SkyAlbumStoreState?]
    /// 反映した commit の、写真の記録の書き換えと取り除きの数の合計（準備と受け方は写真の記録に触れない）
    let photoRecordChanges: Int
    /// commit を試みた回数（投げたものも数える）
    let commitAttempts: Int
    /// 場面の後の写真の記録（識別子の順。読めなければ nil）。準備と受け方の場面は記録を持たないので、いつも空
    let records: [SkyPhotoRecord]?

    /// 何も書かず、試みてもいない（写真の記録も持たない）
    static let untouched = SkyAlbumExitRecordTrace(writtenStates: [], photoRecordChanges: 0, commitAttempts: 0, records: [])

    /// 偽物の記録から写し取る
    ///
    /// 場面の後の写真の記録は、場面で決めたエラーを外してから読む（場面は終わっているので、外しても結果は変わらない。
    /// 外した後の読み取りは投げない）
    static func of(_ store: FakeSkyRecordStore) async -> SkyAlbumExitRecordTrace {
        let commits = store.commits
        let attempts = store.commitAttempts
        store.errors = FakeSkyRecordStore.Errors()
        let records = try? await store.records(.all)
        return SkyAlbumExitRecordTrace(
            writtenStates: commits.map(\.state),
            photoRecordChanges: commits.reduce(0) { $0 + $1.upserts.count + $1.removals.count },
            commitAttempts: attempts,
            records: records
        )
    }
}

/// 場面ごとに見る項目（破れの文に出す名前）
enum SkyAlbumExitItem: String, CaseIterable {
    case outcome = "結果"
    case calls = "呼び出し"
    case record = "記録"
}

/// 台本の 1 場面
struct SkyAlbumExitScene {
    /// 場面の番号（P1・R1 など。陽性対照が赤のマスを書くときに使う）
    let code: String
    /// 破れの文に出す名前（番号と、場面の短い説明）
    let label: String
    /// 出口に渡す名前（既定は決まった名前。名前を違えた場面だけ別の名前・タスク12.4）
    let title: String
    /// 偽物の写真ライブラリと記録を組む（場面ごとに新しく作る）
    let arrange: () -> (library: FakeSkyLibrary, store: FakeSkyRecordStore)
    /// 出口に流す手（結果として見るのは最後の 1 手）
    let steps: [SkyAlbumExitStep]
    /// 期待する結果
    let expectedOutcome: SkyAlbumExitOutcome
    /// 期待する呼び出し（偽物のライブラリに来た全部・来た順）
    let expectedCalls: [FakeSkyLibraryCall]
    /// 期待する記録の様子
    let expectedRecord: SkyAlbumExitRecordTrace
}

// MARK: - 台本

/// 出口の台本（場面の表と流し手）
enum SkyAlbumExitScript {
    /// 本物の出口（PhotosAlbumExit）を組む
    static let real: SkyAlbumExitFactory = { albums, reader, store, title, now in
        PhotosAlbumExit(albums: albums, reader: reader, store: store, title: title, now: now)
    }

    /// 止まった時計の時刻（秒）。見本の記録の時刻（0 秒）と違えて、出口が書き換えたかを見分ける
    static let deliveredSeconds: TimeInterval = 500

    /// 止まった時計（台本ではこの時計で出口を組む。準備と受け方は時計を使わない）
    static let stoppedClock: @Sendable () -> Date = { SkyFixture.date(deliveredSeconds) }

    /// 決まった名前（設定の albumTitle・要件8.2）。台本ではこの名前で出口を組む
    static let decidedTitle = SkyAlbumConfiguration.decided(runsIOS17OrLater: true).albumTitle

    /// 違う名前（利用者が作った別のアルバム）
    static let otherTitle = "旅行"

    /// 写真アプリで変えた後の名前（要件8.12）
    static let renamedTitle = "空の写真"

    /// 出口に渡す、決まった名前と違えた名前（名前を違えた場面だけで使う・タスク12.4）。
    /// 決まった名前・違う名前・変えた後の名前のどれとも違えておく
    static let passedTitle = "テスト用の空のアルバム"

    /// 全部の場面（準備の場面 → 選んだ結果を受ける場面 → 渡す場面 → 作り直しの場面 → 改名の場面 → 名前を違えた場面 →
    /// 外す場面の順）。タスク12.3・タスク12.4・タスク14.5 の場面は末尾に足した
    /// （陽性対照の期待の破れは場面の順に並ぶので、前の場面の並びを変えないため）
    static var allScenes: [SkyAlbumExitScene] {
        preparationScenes + resolutionScenes + deliveryScenes + recreationScenes + renameScenes + titleScenes + removalScenes
    }

    // MARK: 流し手

    /// 場面を順に出口へ流し、期待と違った項目の破れを、場面の順・項目の順（結果・呼び出し・記録）に返す（空なら守れている）
    ///
    /// 出口には、偽物のライブラリをアルバムの口と読み取りの口の両方として渡し、場面の名前（既定は決まった名前）と
    /// 止まった時計で組む
    static func problems(_ scenes: [SkyAlbumExitScene], _ make: SkyAlbumExitFactory) async -> [String] {
        var found: [String] = []
        for scene in scenes {
            let (library, store) = scene.arrange()
            let exit = make(library, library, store, scene.title, stoppedClock)
            var outcome: SkyAlbumExitOutcome?
            for step in scene.steps {
                outcome = await run(step, on: exit)
            }
            if outcome != scene.expectedOutcome {
                found.append(line(scene, .outcome))
            }
            if library.calls != scene.expectedCalls {
                found.append(line(scene, .calls))
            }
            if await SkyAlbumExitRecordTrace.of(store) != scene.expectedRecord {
                found.append(line(scene, .record))
            }
        }
        return found
    }

    /// 1 手を流して結果に写す
    private static func run(_ step: SkyAlbumExitStep, on exit: any SkyAlbumExitUnderTest) async -> SkyAlbumExitOutcome {
        switch step {
        case .prepare:
            return await .prepared(exit.prepare())
        case let .resolve(choice):
            do {
                return try await .resolved(exit.resolve(choice))
            } catch let error as SkyAlbumError {
                return .threw(error)
            } catch {
                return .threwForeign
            }
        case let .deliver(plan):
            return await .delivered(exit.deliver(plan))
        case .recreate:
            do {
                return try await .recreated(exit.recreate())
            } catch let error as SkyAlbumError {
                return .threw(error)
            } catch {
                return .threwForeign
            }
        case let .remove(id):
            do {
                return try await .removed(exit.removeFromAlbum(id))
            } catch let error as SkyAlbumError {
                return .threw(error)
            } catch {
                return .threwForeign
            }
        }
    }

    /// 破れの文（「場面・項目：期待と違う」。エラーや ID は補間しない）
    private static func line(_ scene: SkyAlbumExitScene, _ item: SkyAlbumExitItem) -> String {
        "\(scene.label)・\(item.rawValue)：期待と違う"
    }

    // MARK: 見本の値

    /// 見本のアルバムの識別子（偽物のライブラリが作った順の番号）
    private static func albumID(_ number: Int) -> SkyAlbumID {
        SkyFixture.album(number)
    }

    /// 見本の写真の識別子
    private static func photoID(_ number: Int) -> SkyPhotoID {
        SkyFixture.photo(number)
    }

    /// アルバムの様子（中身は写真の番号で書く）
    private static func snapshot(_ number: Int, title: String = decidedTitle, members: [Int] = []) -> SkyAlbumSnapshot {
        SkyAlbumSnapshot(id: albumID(number), title: title, memberIDs: Set(members.map { photoID($0) }))
    }

    /// 名前で探したアルバムの要約（名前は既定で決まった名前。名前を違えた場面だけ渡した名前・タスク12.4）
    private static func summary(_ number: Int, photoCount: Int = 0, title: String = decidedTitle) -> SkyAlbumSummary {
        SkyAlbumSummary(id: albumID(number), title: title, photoCount: photoCount)
    }

    /// 初期値でない状態がもとから持つ書き込みの窓（渡す場面で、窓を足したか＝前の窓を残したかを見分ける）
    private static let recordedWindow = SkySelfWriteWindow(
        before: SkyChangeToken(archived: Data("t1".utf8)),
        after: SkyChangeToken(archived: Data("t2".utf8)),
        ids: [SkyFixture.photo(1)]
    )

    /// 初期値でない状態（設定・変更履歴の印・書き込みの窓・初回スキャン済みを持つ）。
    /// ID だけを差し替えて書いたか（ほかの項目を残したか）を見分けるために使う
    /// - Parameter windows: 書き込みの窓の並び（既定はもとからある窓だけ。渡す場面の期待では、足した窓まで並べて直に書く）
    private static func configured(_ albumID: SkyAlbumID?, windows: [SkySelfWriteWindow] = [recordedWindow]) -> SkyAlbumStoreState {
        SkyAlbumStoreState(
            settings: SkyAlbumSettings(isEnabled: true, isAutoAddEnabled: true),
            albumID: albumID,
            changeToken: SkyChangeToken(archived: Data("t1".utf8)),
            pendingSelfWrites: windows,
            initialScanCompleted: true
        )
    }

    /// 初期値の状態に ID だけを入れたもの（nil なら初期値のまま）
    private static func initial(_ albumID: SkyAlbumID?) -> SkyAlbumStoreState {
        var state = SkyAlbumStoreState.initial
        state.albumID = albumID
        return state
    }

    /// 反映した状態の並びと、試みた回数（写真の記録の書き換えは 0・写真の記録は無い）
    private static func wrote(_ states: [SkyAlbumStoreState], attempts: Int) -> SkyAlbumExitRecordTrace {
        SkyAlbumExitRecordTrace(writtenStates: states, photoRecordChanges: 0, commitAttempts: attempts, records: [])
    }

    // MARK: 渡す場面の見本の値

    /// 見本の写真の識別子の並び（渡した並びのまま。計画と加える口の並びに使う）
    private static func photoList(_ numbers: [Int]) -> [SkyPhotoID] {
        numbers.map { photoID($0) }
    }

    /// 見本の写真の識別子の集まり
    private static func photoSet(_ numbers: [Int]) -> Set<SkyPhotoID> {
        Set(numbers.map { photoID($0) })
    }

    /// 追加を確定したときの計画（加える写真は渡した並びのまま）
    private static func plan(add: [Int], exclude: [Int] = []) -> SkyApplyPlan {
        SkyApplyPlan(toAdd: photoList(add), toExclude: photoSet(exclude))
    }

    /// 書き込みの窓（偽物のライブラリの印の番号と、頼んだ写真の番号）
    private static func window(_ before: Int, _ after: Int, _ numbers: [Int]) -> SkySelfWriteWindow {
        SkySelfWriteWindow(
            before: SkyChangeToken(archived: Data("t\(before)".utf8)),
            after: SkyChangeToken(archived: Data("t\(after)".utf8)),
            ids: photoSet(numbers)
        )
    }

    /// 見本の写真の記録（判定は今の版の空・高信頼度でない）。関係・確認の選択・時刻（秒）を決める
    private static func photoRecord(
        _ number: Int,
        _ membership: SkyAlbumMembership = .none,
        choice: SkyReviewChoice = .undecided,
        at seconds: TimeInterval = 0
    ) -> SkyPhotoRecord {
        SkyFixture.record(
            number, SkyFixture.judged(.sky),
            membership: membership, reviewChoice: choice, updatedAt: SkyFixture.date(seconds)
        )
    }

    /// 確認の候補の記録（関係なし・未決・0 秒）。計画の加える写真に使う
    private static func candidate(_ number: Int) -> SkyPhotoRecord {
        photoRecord(number)
    }

    /// 外した空の記録（関係なし・外した・0 秒）。計画の除外の写真に使う
    private static func dropped(_ number: Int) -> SkyPhotoRecord {
        photoRecord(number, choice: .dropped)
    }

    /// 出口が手の追加済みにした候補の記録（選択は未決のまま・時刻は止まった時計）
    private static func added(_ number: Int) -> SkyPhotoRecord {
        photoRecord(number, .added(automatically: false), at: deliveredSeconds)
    }

    /// 出口が除外にした外した空の記録（選択は外したのまま・時刻は止まった時計）
    private static func excluded(_ number: Int) -> SkyPhotoRecord {
        photoRecord(number, .excluded, choice: .dropped, at: deliveredSeconds)
    }

    /// 渡した結果（加わった写真・もう入っていた写真・失敗）
    private static func handed(_ delivered: [Int], present: [Int] = [], failure: SkyAlbumError? = nil) -> SkyAlbumExitOutcome {
        .delivered(SkyDeliveryResult(delivered: photoSet(delivered), alreadyPresent: photoSet(present), failure: failure))
    }

    /// 渡す場面の記録の様子（反映した状態の並び・写真の記録の書き換えの数・試みた回数・場面の後の写真の記録〔識別子の順〕）
    private static func recorded(
        _ states: [SkyAlbumStoreState?],
        changes: Int,
        attempts: Int,
        records: [SkyPhotoRecord]
    ) -> SkyAlbumExitRecordTrace {
        SkyAlbumExitRecordTrace(writtenStates: states, photoRecordChanges: changes, commitAttempts: attempts, records: records)
    }

    // MARK: 作り直しの場面の見本の値（タスク12.3）

    /// 前の追加済みの記録（時刻は 0 秒）。手で加えたか自動か・確認の選択を決める
    private static func previouslyAdded(
        _ number: Int,
        automatically: Bool = false,
        choice: SkyReviewChoice = .undecided
    ) -> SkyPhotoRecord {
        photoRecord(number, .added(automatically: automatically), choice: choice)
    }

    /// 除外のまま残る記録（外した・0 秒）。作り直しでは書かない（要件8.22 の補足）
    private static func keptExcluded(_ number: Int) -> SkyPhotoRecord {
        photoRecord(number, .excluded, choice: .dropped)
    }

    /// 作り直しで確認待ちに戻した記録（関係なし・未決・時刻は止まった時計。判定は見本のまま・タスク10.9 の規則）
    private static func returnedForReview(_ number: Int) -> SkyPhotoRecord {
        photoRecord(number, at: deliveredSeconds)
    }

    // MARK: 外す場面の見本の値（タスク14.5）

    /// 出口がアルバムから外して除外にした記録（関係だけを除外にし、時刻は止まった時計。確認の選択と判定はもとのまま）。
    /// 渡す場面の excluded(_:) は選択を「外した」に決めているので、外す場面ではこちらを使う
    private static func takenOut(_ number: Int, choice: SkyReviewChoice = .undecided) -> SkyPhotoRecord {
        photoRecord(number, .excluded, choice: choice, at: deliveredSeconds)
    }

    /// 外している間に自動追加を OFF にされた状態（ほかは初期値でない状態のまま・記録の ID は a01）。
    /// 出口が窓を足す前に状態を読み直すか（最初に読んだ状態に足して、外している間の書き換えを消してしまわないか）を見分ける（M17）
    private static func autoAddTurnedOff(windows: [SkySelfWriteWindow] = [recordedWindow]) -> SkyAlbumStoreState {
        var state = configured(albumID(1), windows: windows)
        state.settings.isAutoAddEnabled = false
        return state
    }

    /// 場面を組む。破れの文に出す名前は「番号 説明」にする。出口に渡す名前は、名前を違えた場面だけ渡す（既定は決まった名前）
    private static func scene(
        _ code: String,
        _ summary: String,
        title: String = decidedTitle,
        arrange: @escaping () -> (library: FakeSkyLibrary, store: FakeSkyRecordStore),
        steps: [SkyAlbumExitStep],
        outcome: SkyAlbumExitOutcome,
        calls: [FakeSkyLibraryCall],
        record: SkyAlbumExitRecordTrace
    ) -> SkyAlbumExitScene {
        SkyAlbumExitScene(
            code: code,
            label: "\(code) \(summary)",
            title: title,
            arrange: arrange,
            steps: steps,
            expectedOutcome: outcome,
            expectedCalls: calls,
            expectedRecord: record
        )
    }

    // MARK: 準備の場面（prepare・要件8.3・要件8.6〜8.8・要件8.12・要件4.14）

    /// 準備の場面。どの場面も記録を書かない（prepare は読むだけ）
    static let preparationScenes: [SkyAlbumExitScene] = [
        // 記録の ID で読み、あれば ready（要件8.3）
        scene(
            "P1", "記録の ID のアルバムがある",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 1))
                library.makeAlbum(titled: decidedTitle, members: [SkyFixture.photo(1)]) // a01
                return (library, FakeSkyRecordStore(state: configured(albumID(1))))
            },
            steps: [.prepare],
            outcome: .prepared(.ready(snapshot(1, members: [1]))),
            calls: [.album(albumID(1))],
            record: .untouched
        ),
        // 同じ名前の別のアルバムがあっても、ID の合うものだけを使う（要件8.7）
        scene(
            "P2", "記録の ID のアルバムと、同じ名前の別のアルバムがある",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 1))
                library.makeAlbum(titled: decidedTitle, members: [SkyFixture.photo(1)]) // a01
                library.makeAlbum(titled: decidedTitle) // a02
                return (library, FakeSkyRecordStore(state: configured(albumID(1))))
            },
            steps: [.prepare],
            outcome: .prepared(.ready(snapshot(1, members: [1]))),
            calls: [.album(albumID(1))],
            record: .untouched
        ),
        // 名前が変えられても同じ ID のアルバムを使い、今の名前のまま返す（要件8.12）
        scene(
            "P3", "記録の ID のアルバムの名前が変えられた",
            arrange: {
                let library = FakeSkyLibrary()
                let first = library.makeAlbum(titled: decidedTitle) // a01
                library.renameAlbum(first, to: renamedTitle)
                return (library, FakeSkyRecordStore(state: configured(albumID(1))))
            },
            steps: [.prepare],
            outcome: .prepared(.ready(snapshot(1, title: renamedTitle))),
            calls: [.album(albumID(1))],
            record: .untouched
        ),
        // 消えたら missing。同じ名前の別のアルバムを探さず、作らず、記録の ID を消さない（要件8.8・要件8.9）
        scene(
            "P4", "記録の ID のアルバムが消え、同じ名前の別のアルバムがある",
            arrange: {
                let library = FakeSkyLibrary()
                let first = library.makeAlbum(titled: decidedTitle) // a01
                library.deleteAlbum(first)
                library.makeAlbum(titled: decidedTitle) // a02
                return (library, FakeSkyRecordStore(state: configured(albumID(1))))
            },
            steps: [.prepare],
            outcome: .prepared(.missing),
            calls: [.album(albumID(1))],
            record: .untouched
        ),
        // 許可が足りずに取り出せないのは「消えた」ではない（要件4.14）
        scene(
            "P5", "記録に ID があり、限定アクセス",
            arrange: {
                let library = FakeSkyLibrary(authorization: .limited)
                library.makeAlbum(titled: decidedTitle) // a01
                return (library, FakeSkyRecordStore(state: configured(albumID(1))))
            },
            steps: [.prepare],
            outcome: .prepared(.unavailable(.permissionInsufficient(.limited))),
            calls: [.album(albumID(1))],
            record: .untouched
        ),
        // ID も同じ名前も無ければ needsCreation。ここでは作らない（作るのは確定のとき・要件8.1）
        scene(
            "P6", "記録に ID が無く、違う名前のアルバムだけがある",
            arrange: {
                let library = FakeSkyLibrary()
                library.makeAlbum(titled: otherTitle) // a01
                return (library, FakeSkyRecordStore(state: configured(nil)))
            },
            steps: [.prepare],
            outcome: .prepared(.needsCreation),
            calls: [.albums(titled: decidedTitle)],
            record: .untouched
        ),
        // 同じ名前があれば、選ばせるための一覧を返す。名前の一致だけで使わない（要件8.4・要件8.6）
        scene(
            "P7", "記録に ID が無く、同じ名前のアルバムが 1 つ",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 1))
                library.makeAlbum(titled: decidedTitle, members: [SkyFixture.photo(1)]) // a01
                return (library, FakeSkyRecordStore(state: configured(nil)))
            },
            steps: [.prepare],
            outcome: .prepared(.conflict([summary(1, photoCount: 1)])),
            calls: [.albums(titled: decidedTitle)],
            record: .untouched
        ),
        // 同じ名前が複数なら、取り出した順のまま全部を返す（最初の 1 つを使わない・要件8.7）
        scene(
            "P8", "記録に ID が無く、同じ名前のアルバムが 2 つ（間に違う名前）",
            arrange: {
                let library = FakeSkyLibrary()
                library.makeAlbum(titled: decidedTitle) // a01
                library.makeAlbum(titled: otherTitle) // a02
                library.makeAlbum(titled: decidedTitle) // a03
                return (library, FakeSkyRecordStore(state: configured(nil)))
            },
            steps: [.prepare],
            outcome: .prepared(.conflict([summary(1), summary(3)])),
            calls: [.albums(titled: decidedTitle)],
            record: .untouched
        ),
        // 許可が足りずに探せないのは「同じ名前が無い」ではない（要件4.14）
        scene(
            "P9", "記録に ID が無く、限定アクセス",
            arrange: {
                let library = FakeSkyLibrary(authorization: .limited)
                library.makeAlbum(titled: decidedTitle) // a01
                return (library, FakeSkyRecordStore(state: configured(nil)))
            },
            steps: [.prepare],
            outcome: .prepared(.unavailable(.permissionInsufficient(.limited))),
            calls: [.albums(titled: decidedTitle)],
            record: .untouched
        ),
        // 記録が読めなければ、ライブラリを呼ばずに止める（読めない記録を初期値で書き直さない）
        scene(
            "P10", "記録が読めない（同じ名前のアルバムはある）",
            arrange: {
                let library = FakeSkyLibrary()
                library.makeAlbum(titled: decidedTitle) // a01
                let store = FakeSkyRecordStore(state: configured(nil))
                store.errors.loadState = .storeUnreadable
                return (library, store)
            },
            steps: [.prepare],
            outcome: .prepared(.unavailable(.storeUnreadable)),
            calls: [],
            record: .untouched
        ),
    ]

    // MARK: 選んだ結果を受ける場面（resolve・要件8.1・要件8.4・要件8.6・要件8.9・要件4.14）

    /// 選んだ結果を受ける場面。prepare を呼ぶのは R8 だけ（R7 の続き）
    static let resolutionScenes: [SkyAlbumExitScene] = [
        // 作って、読んだ状態の ID だけを差し替えて記録する（要件8.1。ほかの項目を残すかを、初期値でない状態で見る）
        scene(
            "R1", "ID も同じ名前も無く、新しく作る",
            arrange: {
                let library = FakeSkyLibrary()
                library.makeAlbum(titled: otherTitle) // a01
                return (library, FakeSkyRecordStore(state: configured(nil)))
            },
            steps: [.resolve(.createNew)],
            outcome: .resolved(snapshot(2)),
            calls: [.createAlbum(titled: decidedTitle)],
            record: wrote([configured(albumID(2))], attempts: 1)
        ),
        // 新しく作るを選んだら、同じ名前があっても使わずに作る（要件8.6）
        scene(
            "R2", "同じ名前が 1 つあり、新しく作る",
            arrange: {
                let library = FakeSkyLibrary()
                library.makeAlbum(titled: decidedTitle) // a01
                return (library, FakeSkyRecordStore(state: .initial))
            },
            steps: [.resolve(.createNew)],
            outcome: .resolved(snapshot(2)),
            calls: [.createAlbum(titled: decidedTitle)],
            record: wrote([initial(albumID(2))], attempts: 1)
        ),
        // 選んだアルバムを ID で読み、中身のまま返して、ID だけを差し替えて記録する（要件8.6・要件8.7）
        scene(
            "R3", "同じ名前が 2 つあり、2 つ目を使う",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 2))
                library.makeAlbum(titled: decidedTitle) // a01
                library.makeAlbum(titled: decidedTitle, members: Set(SkyFixture.photos(1 ... 2))) // a02
                return (library, FakeSkyRecordStore(state: configured(nil)))
            },
            steps: [.resolve(.use(albumID(2)))],
            outcome: .resolved(snapshot(2, members: [1, 2])),
            calls: [.album(albumID(2))],
            record: wrote([configured(albumID(2))], attempts: 1)
        ),
        // 選んだアルバムが消えていたら albumMissing。記録しない
        scene(
            "R4", "使うアルバムが消えていた",
            arrange: {
                let library = FakeSkyLibrary()
                let first = library.makeAlbum(titled: decidedTitle) // a01
                library.deleteAlbum(first)
                return (library, FakeSkyRecordStore(state: .initial))
            },
            steps: [.resolve(.use(albumID(1)))],
            outcome: .threw(.albumMissing),
            calls: [.album(albumID(1))],
            record: .untouched
        ),
        // 作れなければ、そのエラーのまま投げる。頼み直さない（2 つ目を作らない）
        scene(
            "R5", "作れない（PhotoKit に断られた）",
            arrange: {
                let library = FakeSkyLibrary()
                library.failures.createAlbum = .accessDenied
                return (library, FakeSkyRecordStore(state: .initial))
            },
            steps: [.resolve(.createNew)],
            outcome: .threw(.createFailed(.accessDenied)),
            calls: [.createAlbum(titled: decidedTitle)],
            record: .untouched
        ),
        // 作るときの許可不足は、門のエラーのまま投げる（要件4.14）
        scene(
            "R6", "作るときに限定アクセス",
            arrange: {
                (FakeSkyLibrary(authorization: .limited), FakeSkyRecordStore(state: .initial))
            },
            steps: [.resolve(.createNew)],
            outcome: .threw(.permissionInsufficient(.limited)),
            calls: [.createAlbum(titled: decidedTitle)],
            record: .untouched
        ),
        // 作れたが書けなければ、書けなかったエラーを投げる（作ったアルバムは残る。作り直さない）
        scene(
            "R7", "作れたが、記録が空き容量の不足で書けない",
            arrange: {
                let store = FakeSkyRecordStore(state: .initial)
                store.errors.commit = .storageFull
                return (FakeSkyLibrary(), store)
            },
            steps: [.resolve(.createNew)],
            outcome: .threw(.storageFull),
            calls: [.createAlbum(titled: decidedTitle)],
            record: wrote([], attempts: 1)
        ),
        // R7 の後の準備は、作ったアルバムを黙って使わず、選ばせる一覧に出す（結果は prepare の値だけを見る）
        scene(
            "R8", "R7 の続きで準備を読む",
            arrange: {
                let store = FakeSkyRecordStore(state: .initial)
                store.errors.commit = .storageFull
                return (FakeSkyLibrary(), store)
            },
            steps: [.resolve(.createNew), .prepare],
            outcome: .prepared(.conflict([summary(1)])),
            calls: [.createAlbum(titled: decidedTitle), .albums(titled: decidedTitle)],
            record: wrote([], attempts: 1)
        ),
        // 記録が読めなければ、何もせずに投げる（作らない）
        scene(
            "R9", "記録が読めず、新しく作る",
            arrange: {
                let store = FakeSkyRecordStore(state: .initial)
                store.errors.loadState = .storeUnreadable
                return (FakeSkyLibrary(), store)
            },
            steps: [.resolve(.createNew)],
            outcome: .threw(.storeUnreadable),
            calls: [],
            record: .untouched
        ),
        // 記録に ID があれば、選択を見ずに記録のアルバムを返す。記録は書かない（二度押しで変えない）
        scene(
            "R10", "記録の ID のアルバムがあり、別のアルバムを使う",
            arrange: {
                let library = FakeSkyLibrary()
                library.makeAlbum(titled: decidedTitle) // a01
                library.makeAlbum(titled: decidedTitle) // a02
                return (library, FakeSkyRecordStore(state: configured(albumID(1))))
            },
            steps: [.resolve(.use(albumID(2)))],
            outcome: .resolved(snapshot(1)),
            calls: [.album(albumID(1))],
            record: .untouched
        ),
        // 記録の ID のアルバムが消えていたら、新しく作るを選んでも作らない（作り直しはタスク12.3・要件8.9）
        scene(
            "R11", "記録の ID のアルバムが消え、新しく作る",
            arrange: {
                let library = FakeSkyLibrary()
                let first = library.makeAlbum(titled: decidedTitle) // a01
                library.deleteAlbum(first)
                return (library, FakeSkyRecordStore(state: configured(albumID(1))))
            },
            steps: [.resolve(.createNew)],
            outcome: .threw(.albumMissing),
            calls: [.album(albumID(1))],
            record: .untouched
        ),
        // 記録の ID のアルバムが消えていたら、同じ名前の別のアルバムを選んでも使わない（要件8.4・要件8.9）
        scene(
            "R12", "記録の ID のアルバムが消え、同じ名前の別のアルバムを使う",
            arrange: {
                let library = FakeSkyLibrary()
                let first = library.makeAlbum(titled: decidedTitle) // a01
                library.deleteAlbum(first)
                library.makeAlbum(titled: decidedTitle) // a02
                return (library, FakeSkyRecordStore(state: configured(albumID(1))))
            },
            steps: [.resolve(.use(albumID(2)))],
            outcome: .threw(.albumMissing),
            calls: [.album(albumID(1))],
            record: .untouched
        ),
        // 使うときの許可不足は、門のエラーのまま投げる。読めていないので記録しない（要件4.14）
        scene(
            "R13", "ID が無く限定アクセスで、使う",
            arrange: {
                let library = FakeSkyLibrary(authorization: .limited)
                library.makeAlbum(titled: decidedTitle) // a01
                return (library, FakeSkyRecordStore(state: .initial))
            },
            steps: [.resolve(.use(albumID(1)))],
            outcome: .threw(.permissionInsufficient(.limited)),
            calls: [.album(albumID(1))],
            record: .untouched
        ),
    ]

    // MARK: 渡す場面（deliver・要件2.3・要件8.16〜8.19・要件4.14・タスク10.6・タスク8.5 の申し送り）

    /// 渡す場面。どの場面も 1 手（deliver）だけ
    ///
    /// - 計画の加える写真の並びは、識別子の順と違える（出口が並びを変えずに加える口へ渡すかを見る）
    /// - 写真の記録は、加える写真を確認の候補（関係なし・未決）、除外の写真を外した空にし、時刻は 0 秒にしておく
    /// - 状態は初期値でない状態（もとからある窓を 1 つ持つ）にして、窓を後ろに足したか（前の窓を残したか）を見る
    static let deliveryScenes: [SkyAlbumExitScene] = [
        // 全部を 1 回の変更で加え、追加済みと除外と窓を 1 回で保存する（要件8.16・タスク10.6）
        scene(
            "D1", "全部を新しく加える（除外もある）",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 4))
                library.makeAlbum(titled: decidedTitle) // a01・印 t1
                let store = FakeSkyRecordStore(
                    records: [candidate(1), candidate(2), candidate(3), dropped(4)],
                    state: configured(albumID(1))
                )
                return (library, store)
            },
            steps: [.deliver(plan(add: [3, 1, 2], exclude: [4]))],
            outcome: handed([1, 2, 3]),
            calls: [
                .album(albumID(1)),
                .existingIDs(photoSet([1, 2, 3])),
                .add(photoList([3, 1, 2]), to: albumID(1)),
            ],
            record: recorded(
                [configured(albumID(1), windows: [recordedWindow, window(1, 2, [1, 2, 3])])],
                changes: 4, attempts: 1,
                records: [added(1), added(2), added(3), excluded(4)]
            )
        ),
        // もう入っている写真は飛ばして重ねない。飛ばした写真も追加済みにする（要件8.16・2026-11-28 の利用者の決定）
        scene(
            "D2", "一部がもう入っている",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 3))
                library.makeAlbum(titled: decidedTitle, members: [SkyFixture.photo(2)]) // a01・印 t1
                let store = FakeSkyRecordStore(
                    records: [candidate(1), candidate(2), candidate(3)],
                    state: configured(albumID(1))
                )
                return (library, store)
            },
            steps: [.deliver(plan(add: [3, 2, 1]))],
            outcome: handed([1, 3], present: [2]),
            calls: [
                .album(albumID(1)),
                .existingIDs(photoSet([1, 3])),
                .add(photoList([3, 1]), to: albumID(1)),
            ],
            record: recorded(
                [configured(albumID(1), windows: [recordedWindow, window(1, 2, [1, 3])])],
                changes: 3, attempts: 1,
                records: [added(1), added(2), added(3)]
            )
        ),
        // 全部もう入っていれば、今もある写真を確かめず、加える口も呼ばず、窓も作らない。記録は追加済みにする
        // （要件8.16。確かめる写真が無いので、読み取りの口も呼ばない・タスク12.2）
        scene(
            "D3", "全部もう入っている",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 2))
                library.makeAlbum(titled: decidedTitle, members: Set(SkyFixture.photos(1 ... 2))) // a01・印 t1
                let store = FakeSkyRecordStore(records: [candidate(1), candidate(2)], state: configured(albumID(1)))
                return (library, store)
            },
            steps: [.deliver(plan(add: [2, 1]))],
            outcome: handed([], present: [1, 2]),
            calls: [.album(albumID(1))],
            record: recorded([nil], changes: 2, attempts: 1, records: [added(1), added(2)])
        ),
        // 加える写真が無ければ、アルバムが消えていても読まず、除外だけを書く（失敗にしない）
        scene(
            "D4", "除外だけ（記録の ID のアルバムは消えている）",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 1))
                let first = library.makeAlbum(titled: decidedTitle) // a01・印 t1
                library.deleteAlbum(first) // 印 t2
                let store = FakeSkyRecordStore(records: [dropped(1)], state: configured(albumID(1)))
                return (library, store)
            },
            steps: [.deliver(plan(add: [], exclude: [1]))],
            outcome: handed([]),
            calls: [],
            record: recorded([nil], changes: 1, attempts: 1, records: [excluded(1)])
        ),
        // 記録に ID が無ければ、作らず、同じ名前のアルバムも探さない。除外は残す（要件8.1・要件8.4・タスク10.6）
        scene(
            "D5", "記録に ID が無い（同じ名前のアルバムはある）",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 2))
                library.makeAlbum(titled: decidedTitle) // a01・印 t1
                let store = FakeSkyRecordStore(records: [candidate(1), dropped(2)], state: configured(nil))
                return (library, store)
            },
            steps: [.deliver(plan(add: [1], exclude: [2]))],
            outcome: handed([], failure: .albumMissing),
            calls: [],
            record: recorded([nil], changes: 1, attempts: 1, records: [candidate(1), excluded(2)])
        ),
        // 消えていたら、同じ名前の別のアルバムを使わず、作らない。除外は残す（要件8.4・要件8.9・タスク10.6）
        scene(
            "D6", "記録の ID のアルバムが消え、同じ名前の別のアルバムがある",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 2))
                let first = library.makeAlbum(titled: decidedTitle) // a01・印 t1
                library.deleteAlbum(first) // 印 t2
                library.makeAlbum(titled: decidedTitle) // a02・印 t3
                let store = FakeSkyRecordStore(records: [candidate(1), dropped(2)], state: configured(albumID(1)))
                return (library, store)
            },
            steps: [.deliver(plan(add: [1], exclude: [2]))],
            outcome: handed([], failure: .albumMissing),
            calls: [.album(albumID(1))],
            record: recorded([nil], changes: 1, attempts: 1, records: [candidate(1), excluded(2)])
        ),
        // 許可が足りずに読めないのは「消えた」ではない。エラーのまま返し、加えず、除外は残す（要件4.14・タスク10.6）
        scene(
            "D7", "限定アクセスでアルバムを読めない",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 2), authorization: .limited)
                library.makeAlbum(titled: decidedTitle) // a01・印 t1
                let store = FakeSkyRecordStore(records: [candidate(1), dropped(2)], state: configured(albumID(1)))
                return (library, store)
            },
            steps: [.deliver(plan(add: [1], exclude: [2]))],
            outcome: handed([], failure: .permissionInsufficient(.limited)),
            calls: [.album(albumID(1))],
            record: recorded([nil], changes: 1, attempts: 1, records: [candidate(1), excluded(2)])
        ),
        // 加えられなければ頼み直さず、加えようとした写真は追加済みにしない。もう入っていた写真と除外は書く
        // （要件8.17・要件8.19・タスク10.6）
        scene(
            "D8", "加えられない（断られた。もう入っていた写真と除外がある）",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 4))
                library.makeAlbum(titled: decidedTitle, members: [SkyFixture.photo(2)]) // a01・印 t1
                library.failures.add = .userCancelled
                let store = FakeSkyRecordStore(
                    records: [candidate(1), candidate(2), candidate(3), dropped(4)],
                    state: configured(albumID(1))
                )
                return (library, store)
            },
            steps: [.deliver(plan(add: [3, 2, 1], exclude: [4]))],
            outcome: handed([], present: [2], failure: .addFailed(.userCancelled)),
            calls: [
                .album(albumID(1)),
                .existingIDs(photoSet([1, 3])),
                .add(photoList([3, 1]), to: albumID(1)),
            ],
            record: recorded(
                [nil],
                changes: 2, attempts: 1,
                records: [candidate(1), added(2), candidate(3), excluded(4)]
            )
        ),
        // ライブラリから消えた写真は加えず、記録も書かない。残りだけを並びのまま加える（タスク8.5 の申し送り）
        scene(
            "D9", "ライブラリから消えた写真がある",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 3))
                library.makeAlbum(titled: decidedTitle) // a01・印 t1
                library.deletePhotos([SkyFixture.photo(2)]) // 印 t2
                let store = FakeSkyRecordStore(
                    records: [candidate(1), candidate(2), candidate(3)],
                    state: configured(albumID(1))
                )
                return (library, store)
            },
            steps: [.deliver(plan(add: [3, 2, 1]))],
            outcome: handed([1, 3]),
            calls: [
                .album(albumID(1)),
                .existingIDs(photoSet([1, 2, 3])),
                .add(photoList([3, 1]), to: albumID(1)),
            ],
            record: recorded(
                [configured(albumID(1), windows: [recordedWindow, window(2, 3, [1, 3])])],
                changes: 2, attempts: 1,
                records: [added(1), candidate(2), added(3)]
            )
        ),
        // 直後の印が読めないのは書けた後。中身を読み直し、入っていた写真を届いたとする。窓は無い（タスク8.5 の申し送り）
        scene(
            "D10", "直後の印が読めない（書けた後）",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 3))
                library.makeAlbum(titled: decidedTitle) // a01・印 t1
                library.failures.historyUnavailableAfterWrite = true
                let store = FakeSkyRecordStore(
                    records: [candidate(1), candidate(2), dropped(3)],
                    state: configured(albumID(1))
                )
                return (library, store)
            },
            steps: [.deliver(plan(add: [2, 1], exclude: [3]))],
            outcome: handed([1, 2], failure: .historyUnavailable),
            calls: [
                .album(albumID(1)),
                .existingIDs(photoSet([1, 2])),
                .add(photoList([2, 1]), to: albumID(1)),
                .album(albumID(1)),
            ],
            record: recorded([nil], changes: 3, attempts: 1, records: [added(1), added(2), excluded(3)])
        ),
        // 記録の状態を読めなければ、何も呼ばず、保存もしない（読めない記録を書き直さない）
        scene(
            "D11", "記録の状態を読めない（同じ名前のアルバムはある）",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 2))
                library.makeAlbum(titled: decidedTitle) // a01・印 t1
                let store = FakeSkyRecordStore(records: [candidate(1), dropped(2)], state: configured(albumID(1)))
                store.errors.loadState = .storeUnreadable
                return (library, store)
            },
            steps: [.deliver(plan(add: [1], exclude: [2]))],
            outcome: handed([], failure: .storeUnreadable),
            calls: [],
            record: recorded([], changes: 0, attempts: 0, records: [candidate(1), dropped(2)])
        ),
        // 加えた後に保存できなければ、加わった写真は結果に返し、失敗も返す。記録は何も変わらない（全部か無しか）
        scene(
            "D12", "加えた後に、空き容量の不足で保存できない",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 3))
                library.makeAlbum(titled: decidedTitle) // a01・印 t1
                let store = FakeSkyRecordStore(
                    records: [candidate(1), candidate(2), dropped(3)],
                    state: configured(albumID(1))
                )
                store.errors.commit = .storageFull
                return (library, store)
            },
            steps: [.deliver(plan(add: [2, 1], exclude: [3]))],
            outcome: handed([1, 2], failure: .storageFull),
            calls: [
                .album(albumID(1)),
                .existingIDs(photoSet([1, 2])),
                .add(photoList([2, 1]), to: albumID(1)),
            ],
            record: recorded([], changes: 0, attempts: 1, records: [candidate(1), candidate(2), dropped(3)])
        ),
        // 加えた後に写真の記録を読めなければ、保存しない（状態の窓も書かない）
        scene(
            "D13", "加えた後に、写真の記録を読めない",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 2))
                library.makeAlbum(titled: decidedTitle) // a01・印 t1
                let store = FakeSkyRecordStore(records: [candidate(1), dropped(2)], state: configured(albumID(1)))
                store.errors.records = .storeUnreadable
                return (library, store)
            },
            steps: [.deliver(plan(add: [1], exclude: [2]))],
            outcome: handed([1], failure: .storeUnreadable),
            calls: [
                .album(albumID(1)),
                .existingIDs(photoSet([1])),
                .add(photoList([1]), to: albumID(1)),
            ],
            record: recorded([], changes: 0, attempts: 0, records: [candidate(1), dropped(2)])
        ),
        // 加えられず、保存もできなければ、最初の失敗（加えられない）を返す
        scene(
            "D14", "加えられず、保存もできない",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 2))
                library.makeAlbum(titled: decidedTitle) // a01・印 t1
                library.failures.add = .notEnoughSpace
                let store = FakeSkyRecordStore(records: [candidate(1), dropped(2)], state: configured(albumID(1)))
                store.errors.commit = .saveFailed
                return (library, store)
            },
            steps: [.deliver(plan(add: [1], exclude: [2]))],
            outcome: handed([], failure: .addFailed(.notEnoughSpace)),
            calls: [
                .album(albumID(1)),
                .existingIDs(photoSet([1])),
                .add(photoList([1]), to: albumID(1)),
            ],
            record: recorded([], changes: 0, attempts: 1, records: [candidate(1), dropped(2)])
        ),
        // 直前の印が読めなければ書いていない。読み直して入っていなければ、届かなかったとする。除外は残す
        scene(
            "D15", "直前の印が読めない（書く前）",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 3))
                library.makeAlbum(titled: decidedTitle) // a01・印 t1
                library.failures.historyUnavailable = true
                let store = FakeSkyRecordStore(
                    records: [candidate(1), candidate(2), dropped(3)],
                    state: configured(albumID(1))
                )
                return (library, store)
            },
            steps: [.deliver(plan(add: [2, 1], exclude: [3]))],
            outcome: handed([], failure: .historyUnavailable),
            calls: [
                .album(albumID(1)),
                .existingIDs(photoSet([1, 2])),
                .add(photoList([2, 1]), to: albumID(1)),
                .album(albumID(1)),
            ],
            record: recorded([nil], changes: 1, attempts: 1, records: [candidate(1), candidate(2), excluded(3)])
        ),
    ]

    // MARK: 作り直しの場面（recreate・要件8.9〜8.12・要件8.22・要件4.14・タスク10.9・タスク12.3）

    /// 作り直しの場面（C1〜C11 は作り直しを 1 回か二度押し、C12〜C15 は作り直しの続き）
    ///
    /// - 写真の記録は、前の追加済み（手・自動・採った保留）・除外・関係なしを混ぜ、時刻は 0 秒にしておく。
    ///   偽物の記録は識別子の順に返すので、出口に届く記録の並びは識別子の順になる（組むときの並びと、
    ///   ライブラリの写真の並びだけを識別子の順と違えた）
    /// - 状態は初期値でない状態（もとからある窓を 1 つ持つ）にして、albumID だけを差し替えたか（ほかの項目を残したか）を見る
    /// - 作ったアルバムの番号は、偽物のライブラリが作った順（消しても戻らない）で直に書く
    static let recreationScenes: [SkyAlbumExitScene] = [
        // 消えたら、前の追加済みのうちライブラリに残る写真だけを確認待ちに戻し、新しい ID と 1 回で書く。
        // 除外・関係なし・ライブラリから消えた追加済みは書かない。新しいアルバムは空のまま返す
        // （要件8.10・要件8.11・要件8.22・タスク10.9 の規則 afterRecreate）
        scene(
            "C1", "記録の ID のアルバムが消えた（追加済みはライブラリに残る 2・消えた 1、除外と関係なしもある）",
            arrange: {
                let library = FakeSkyLibrary(photos: photoList([4, 1, 3, 2, 5]))
                library.makeAlbum(titled: decidedTitle, members: photoSet([2, 4, 5])) // a01・印 t1
                library.deletePhotos(photoSet([5])) // 印 t2
                library.deleteAlbum(albumID(1)) // 印 t3（作り直しで a02・印 t4）
                let store = FakeSkyRecordStore(
                    records: [
                        previouslyAdded(5), keptExcluded(3), previouslyAdded(2, automatically: true),
                        candidate(1), previouslyAdded(4, choice: .adopted),
                    ],
                    state: configured(albumID(1))
                )
                return (library, store)
            },
            steps: [.recreate],
            outcome: .recreated(snapshot(2)),
            calls: [.album(albumID(1)), .existingIDs(photoSet([2, 4, 5])), .createAlbum(titled: decidedTitle)],
            record: recorded(
                [configured(albumID(2))],
                changes: 2, attempts: 1,
                records: [candidate(1), returnedForReview(2), keptExcluded(3), returnedForReview(4), previouslyAdded(5)]
            )
        ),
        // 記録の ID のアルバムがあれば、作らず書かずに返す。名前が変えられていても、そのまま返して名前を戻さない（要件8.12）
        scene(
            "C2", "記録の ID のアルバムがあり、名前が変えられている",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 1))
                let first = library.makeAlbum(titled: decidedTitle, members: [SkyFixture.photo(1)]) // a01・印 t1
                library.renameAlbum(first, to: renamedTitle) // 印 t2
                return (library, FakeSkyRecordStore(records: [previouslyAdded(1)], state: configured(albumID(1))))
            },
            steps: [.recreate],
            outcome: .recreated(snapshot(1, title: renamedTitle, members: [1])),
            calls: [.album(albumID(1))],
            record: recorded([], changes: 0, attempts: 0, records: [previouslyAdded(1)])
        ),
        // 二度押し：1 回目で作り直した後の 2 回目は、記録の新しい ID のアルバムがあるので作らない（2 つ目を作らない）
        scene(
            "C3", "作り直しを 2 回続けて押す",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 2))
                let first = library.makeAlbum(titled: decidedTitle, members: [SkyFixture.photo(1)]) // a01・印 t1
                library.deleteAlbum(first) // 印 t2
                let store = FakeSkyRecordStore(records: [keptExcluded(2), previouslyAdded(1)], state: configured(albumID(1)))
                return (library, store)
            },
            steps: [.recreate, .recreate],
            outcome: .recreated(snapshot(2)),
            calls: [
                .album(albumID(1)), .existingIDs(photoSet([1])), .createAlbum(titled: decidedTitle),
                .album(albumID(2)),
            ],
            record: recorded(
                [configured(albumID(2))],
                changes: 1, attempts: 1,
                records: [returnedForReview(1), keptExcluded(2)]
            )
        ),
        // 記録に ID が無ければ作らない（作り直しは「ID があって消えた」ときだけ。準備を読み直す合図）。
        // 同じ名前のアルバムがあっても探さない（要件8.4）
        scene(
            "C4", "記録に ID が無い（同じ名前のアルバムはある）",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 1))
                library.makeAlbum(titled: decidedTitle, members: [SkyFixture.photo(1)]) // a01
                return (library, FakeSkyRecordStore(records: [previouslyAdded(1)], state: configured(nil)))
            },
            steps: [.recreate],
            outcome: .threw(.albumMissing),
            calls: [],
            record: recorded([], changes: 0, attempts: 0, records: [previouslyAdded(1)])
        ),
        // 許可が足りずに読めないのは「消えた」ではない。作らず、記録も書かずに、門のエラーのまま投げる（要件4.14）
        scene(
            "C5", "記録に ID があり、限定アクセス",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 1), authorization: .limited)
                library.makeAlbum(titled: decidedTitle, members: [SkyFixture.photo(1)]) // a01
                return (library, FakeSkyRecordStore(records: [previouslyAdded(1)], state: configured(albumID(1))))
            },
            steps: [.recreate],
            outcome: .threw(.permissionInsufficient(.limited)),
            calls: [.album(albumID(1))],
            record: recorded([], changes: 0, attempts: 0, records: [previouslyAdded(1)])
        ),
        // 記録の状態を読めなければ、何も呼ばずに投げる（読めない記録を書き直さない・作らない）
        scene(
            "C6", "記録の状態を読めない（記録の ID のアルバムは消えている）",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 1))
                let first = library.makeAlbum(titled: decidedTitle, members: [SkyFixture.photo(1)]) // a01
                library.deleteAlbum(first)
                let store = FakeSkyRecordStore(records: [previouslyAdded(1)], state: configured(albumID(1)))
                store.errors.loadState = .storeUnreadable
                return (library, store)
            },
            steps: [.recreate],
            outcome: .threw(.storeUnreadable),
            calls: [],
            record: recorded([], changes: 0, attempts: 0, records: [previouslyAdded(1)])
        ),
        // 消えた後に写真の記録を読めなければ、作らずに投げる（作ったアルバムだけが残らないよう、作る前に読む）
        scene(
            "C7", "記録の ID のアルバムが消え、写真の記録を読めない",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 1))
                let first = library.makeAlbum(titled: decidedTitle, members: [SkyFixture.photo(1)]) // a01
                library.deleteAlbum(first)
                let store = FakeSkyRecordStore(records: [previouslyAdded(1)], state: configured(albumID(1)))
                store.errors.records = .storeUnreadable
                return (library, store)
            },
            steps: [.recreate],
            outcome: .threw(.storeUnreadable),
            calls: [.album(albumID(1))],
            record: recorded([], changes: 0, attempts: 0, records: [previouslyAdded(1)])
        ),
        // 作れなければ、そのエラーのまま投げる。頼み直さず、記録も書かない（前の追加済みは追加済みのまま）
        scene(
            "C8", "記録の ID のアルバムが消え、作れない（PhotoKit に断られた）",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 2))
                let first = library.makeAlbum(titled: decidedTitle, members: [SkyFixture.photo(1)]) // a01
                library.deleteAlbum(first)
                library.failures.createAlbum = .accessDenied
                let store = FakeSkyRecordStore(records: [previouslyAdded(1), keptExcluded(2)], state: configured(albumID(1)))
                return (library, store)
            },
            steps: [.recreate],
            outcome: .threw(.createFailed(.accessDenied)),
            calls: [.album(albumID(1)), .existingIDs(photoSet([1])), .createAlbum(titled: decidedTitle)],
            record: recorded([], changes: 0, attempts: 0, records: [previouslyAdded(1), keptExcluded(2)])
        ),
        // 作れたが書けなければ、書けなかったエラーを投げる。作ったアルバムは残り（アルバムの口にアルバムを消す口が無い・設計の写真ライブラリの窓口の注）、
        // 記録は何も変わらない（新しい ID も、戻した記録も書かれない。全部か無しか）
        scene(
            "C9", "作れたが、記録が空き容量の不足で書けない",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 2))
                let first = library.makeAlbum(titled: decidedTitle, members: [SkyFixture.photo(1)]) // a01
                library.deleteAlbum(first)
                let store = FakeSkyRecordStore(records: [previouslyAdded(1), keptExcluded(2)], state: configured(albumID(1)))
                store.errors.commit = .storageFull
                return (library, store)
            },
            steps: [.recreate],
            outcome: .threw(.storageFull),
            calls: [.album(albumID(1)), .existingIDs(photoSet([1])), .createAlbum(titled: decidedTitle)],
            record: recorded([], changes: 0, attempts: 1, records: [previouslyAdded(1), keptExcluded(2)])
        ),
        // 追加済みが無ければ、今もある写真を確かめない。新しい ID だけを書く（書き換える写真の記録は無い）
        scene(
            "C10", "記録の ID のアルバムが消え、追加済みが無い（除外と関係なしだけ）",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 2))
                let first = library.makeAlbum(titled: decidedTitle) // a01
                library.deleteAlbum(first)
                let store = FakeSkyRecordStore(records: [candidate(2), keptExcluded(1)], state: configured(albumID(1)))
                return (library, store)
            },
            steps: [.recreate],
            outcome: .recreated(snapshot(2)),
            calls: [.album(albumID(1)), .createAlbum(titled: decidedTitle)],
            record: recorded([configured(albumID(2))], changes: 0, attempts: 1, records: [keptExcluded(1), candidate(2)])
        ),
        // 同じ名前の別のアルバムがあっても、名前で探さずに新しく作る（名前の一致だけで使わない・要件8.4）
        scene(
            "C11", "記録の ID のアルバムが消え、同じ名前の別のアルバムがある",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 1))
                let first = library.makeAlbum(titled: decidedTitle, members: [SkyFixture.photo(1)]) // a01
                library.deleteAlbum(first)
                library.makeAlbum(titled: decidedTitle, members: [SkyFixture.photo(1)]) // a02
                return (library, FakeSkyRecordStore(records: [previouslyAdded(1)], state: configured(albumID(1))))
            },
            steps: [.recreate],
            outcome: .recreated(snapshot(3)),
            calls: [.album(albumID(1)), .existingIDs(photoSet([1])), .createAlbum(titled: decidedTitle)],
            record: recorded([configured(albumID(3))], changes: 1, attempts: 1, records: [returnedForReview(1)])
        ),
        // 続き：作り直した後の準備は、新しい ID の空のアルバムで ready（前の追加済みは入れていない・要件8.11）
        scene(
            "C12", "作り直しの続きで準備を読む",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 2))
                let first = library.makeAlbum(titled: decidedTitle, members: [SkyFixture.photo(1)]) // a01
                library.deleteAlbum(first)
                let store = FakeSkyRecordStore(records: [previouslyAdded(1), keptExcluded(2)], state: configured(albumID(1)))
                return (library, store)
            },
            steps: [.recreate, .prepare],
            outcome: .prepared(.ready(snapshot(2))),
            calls: [
                .album(albumID(1)), .existingIDs(photoSet([1])), .createAlbum(titled: decidedTitle),
                .album(albumID(2)),
            ],
            record: recorded(
                [configured(albumID(2))],
                changes: 1, attempts: 1,
                records: [returnedForReview(1), keptExcluded(2)]
            )
        ),
        // 続き：確認の画面で戻した写真を選んで確定すると、新しい ID のアルバムに加わり、追加済みになる（要件8.11・要件8.22）
        scene(
            "C13", "作り直しの続きで、戻した写真を渡す",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 3))
                let first = library.makeAlbum(titled: decidedTitle, members: photoSet([1, 2])) // a01・印 t1
                library.deleteAlbum(first) // 印 t2（作り直しで a02・印 t3）
                let store = FakeSkyRecordStore(
                    records: [dropped(3), previouslyAdded(2, automatically: true), previouslyAdded(1)],
                    state: configured(albumID(1))
                )
                return (library, store)
            },
            steps: [.recreate, .deliver(plan(add: [2, 1], exclude: [3]))],
            outcome: handed([1, 2]),
            calls: [
                .album(albumID(1)), .existingIDs(photoSet([1, 2])), .createAlbum(titled: decidedTitle),
                .album(albumID(2)), .existingIDs(photoSet([1, 2])), .add(photoList([2, 1]), to: albumID(2)),
            ],
            record: recorded(
                [configured(albumID(2)), configured(albumID(2), windows: [recordedWindow, window(3, 4, [1, 2])])],
                changes: 5, attempts: 2,
                records: [added(1), added(2), excluded(3)]
            )
        ),
        // 続き（限り・利用者が決めた）：作れたが書けなかった後にもう一度作り直すと、記録は前の ID のままなので、また作る。
        // 同じ名前の空のアルバムが 2 つ（a02・a03）残る。偽物の記録は書けないままなので、2 回目も書けない形だけを流す
        scene(
            "C14", "作れたが書けなかった後に、もう一度作り直す",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 1))
                let first = library.makeAlbum(titled: decidedTitle, members: [SkyFixture.photo(1)]) // a01
                library.deleteAlbum(first)
                let store = FakeSkyRecordStore(records: [previouslyAdded(1)], state: configured(albumID(1)))
                store.errors.commit = .storageFull
                return (library, store)
            },
            steps: [.recreate, .recreate],
            outcome: .threw(.storageFull),
            calls: [
                .album(albumID(1)), .existingIDs(photoSet([1])), .createAlbum(titled: decidedTitle),
                .album(albumID(1)), .existingIDs(photoSet([1])), .createAlbum(titled: decidedTitle),
            ],
            record: recorded([], changes: 0, attempts: 2, records: [previouslyAdded(1)])
        ),
        // 続き：作れたが書けなかった後の準備は、記録が前の ID のままなので missing（作ったアルバムを名前で探して黙って使わない）
        scene(
            "C15", "作れたが書けなかった後に、準備を読む",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 1))
                let first = library.makeAlbum(titled: decidedTitle, members: [SkyFixture.photo(1)]) // a01
                library.deleteAlbum(first)
                let store = FakeSkyRecordStore(records: [previouslyAdded(1)], state: configured(albumID(1)))
                store.errors.commit = .storageFull
                return (library, store)
            },
            steps: [.recreate, .prepare],
            outcome: .prepared(.missing),
            calls: [
                .album(albumID(1)), .existingIDs(photoSet([1])), .createAlbum(titled: decidedTitle),
                .album(albumID(1)),
            ],
            record: recorded([], changes: 0, attempts: 1, records: [previouslyAdded(1)])
        ),
    ]

    // MARK: 改名の場面（要件8.12・タスク12.3・タスク12.4）

    /// 改名の場面。写真アプリで名前を変えられたアルバムを、ID で読んで今の名前のまま使うことを見る
    /// （名前で見直さない・名前を戻さない。出口に名前を変える口は無い）
    ///
    /// - N1（タスク12.3）：名前を変えられた記録の ID のアルバムと、決まった名前の別のアルバムがあるときに、
    ///   渡す口が ID のアルバムに加える
    /// - N2・N3（タスク12.4）：選んだ結果の受け方。「使う」で選んだアルバム（N2）と記録の ID のアルバム（N3）の
    ///   名前が変えられていても、ID で読んだアルバムを今の名前のまま返す（N3 は「新しく作る」を選んでも作らない）
    static let renameScenes: [SkyAlbumExitScene] = [
        scene(
            "N1", "記録の ID のアルバムの名前が変えられ、決まった名前の別のアルバムがあり、渡す",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 2))
                let first = library.makeAlbum(titled: decidedTitle) // a01・印 t1
                library.renameAlbum(first, to: renamedTitle) // 印 t2
                library.makeAlbum(titled: decidedTitle) // a02・印 t3
                let store = FakeSkyRecordStore(records: [candidate(1), candidate(2)], state: configured(albumID(1)))
                return (library, store)
            },
            steps: [.deliver(plan(add: [2, 1]))],
            outcome: handed([1, 2]),
            calls: [.album(albumID(1)), .existingIDs(photoSet([1, 2])), .add(photoList([2, 1]), to: albumID(1))],
            record: recorded(
                [configured(albumID(1), windows: [recordedWindow, window(3, 4, [1, 2])])],
                changes: 2, attempts: 1,
                records: [added(1), added(2)]
            )
        ),
        // 「使う」で選んだアルバムの名前が、同じ名前の一覧を見た後に変えられていても、ID で読んで今の名前と中身のまま返し、
        // ID を記録する（名前で見直して「無い」にしない・要件8.4・要件8.12）
        scene(
            "N2", "同じ名前の一覧の後で、使うアルバムの名前が変えられ、使う",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 1))
                let first = library.makeAlbum(titled: decidedTitle, members: [SkyFixture.photo(1)]) // a01
                library.renameAlbum(first, to: renamedTitle)
                return (library, FakeSkyRecordStore(state: configured(nil)))
            },
            steps: [.resolve(.use(albumID(1)))],
            outcome: .resolved(snapshot(1, title: renamedTitle, members: [1])),
            calls: [.album(albumID(1))],
            record: wrote([configured(albumID(1))], attempts: 1)
        ),
        // 記録の ID のアルバムの名前が変えられていても、「新しく作る」を選んでも作らず、今の名前のまま返す（書かない・要件8.12）
        scene(
            "N3", "記録の ID のアルバムの名前が変えられ、新しく作るを選ぶ",
            arrange: {
                let library = FakeSkyLibrary()
                let first = library.makeAlbum(titled: decidedTitle) // a01
                library.renameAlbum(first, to: renamedTitle)
                return (library, FakeSkyRecordStore(state: configured(albumID(1))))
            },
            steps: [.resolve(.createNew)],
            outcome: .resolved(snapshot(1, title: renamedTitle)),
            calls: [.album(albumID(1))],
            record: .untouched
        ),
    ]

    // MARK: 名前を違えた場面（要件8.2・要件8.4・タスク12.4）

    /// 名前を違えた場面。出口に決まった名前と違う名前を渡し、出口が名前を使う 3 か所（名前で探す・受け方で作る・
    /// 作り直しで作る）が、渡された名前を使うかを見る（設定の名前を出口の中で直に使わない。名前を決めるのはタスク17.10 で、
    /// 出口は渡された名前に従う）
    ///
    /// - どれも前からの場面の写しで、出口に渡す名前と、その名前のアルバム・期待の名前だけを差し替えた
    ///   （T1＝P7・T2＝R1・T3＝C10）。ほかの組み方と期待は写し元のまま
    /// - 渡す口（deliver）は名前を使わないので、場面を足さない
    static let titleScenes: [SkyAlbumExitScene] = [
        // 名前で探す口に渡された名前を渡し、その名前のアルバムを選ばせる一覧を返す（P7 の写し・要件8.4・要件8.6）
        scene(
            "T1", "渡した名前で、記録に ID が無く、同じ名前のアルバムが 1 つ",
            title: passedTitle,
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 1))
                library.makeAlbum(titled: passedTitle, members: [SkyFixture.photo(1)]) // a01
                return (library, FakeSkyRecordStore(state: configured(nil)))
            },
            steps: [.prepare],
            outcome: .prepared(.conflict([summary(1, photoCount: 1, title: passedTitle)])),
            calls: [.albums(titled: passedTitle)],
            record: .untouched
        ),
        // 渡された名前で作り、その名前のアルバムを返す（R1 の写し・要件8.1）
        scene(
            "T2", "渡した名前で、ID も同じ名前も無く、新しく作る",
            title: passedTitle,
            arrange: {
                let library = FakeSkyLibrary()
                library.makeAlbum(titled: otherTitle) // a01
                return (library, FakeSkyRecordStore(state: configured(nil)))
            },
            steps: [.resolve(.createNew)],
            outcome: .resolved(snapshot(2, title: passedTitle)),
            calls: [.createAlbum(titled: passedTitle)],
            record: wrote([configured(albumID(2))], attempts: 1)
        ),
        // 作り直しも、渡された名前で作り、その名前のアルバムを返す（C10 の写し・要件8.10）
        scene(
            "T3", "渡した名前で、記録の ID のアルバムが消え、追加済みが無い（除外と関係なしだけ）",
            title: passedTitle,
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 2))
                let first = library.makeAlbum(titled: passedTitle) // a01
                library.deleteAlbum(first)
                let store = FakeSkyRecordStore(records: [candidate(2), keptExcluded(1)], state: configured(albumID(1)))
                return (library, store)
            },
            steps: [.recreate],
            outcome: .recreated(snapshot(2, title: passedTitle)),
            calls: [.album(albumID(1)), .createAlbum(titled: passedTitle)],
            record: recorded([configured(albumID(2))], changes: 0, attempts: 1, records: [keptExcluded(1), candidate(2)])
        ),
    ]

    // MARK: 外す場面（removeFromAlbum・要件9.2・要件8.4・要件8.8・要件4.14・要件5.7・要件10.11・タスク14.5）

    /// アルバムから外す場面。どの場面も外す手だけ（M16 は 2 回続けて押す）
    ///
    /// - 外す写真の記録は、前の追加済み（時刻は 0 秒）にしておく。外した後は、関係だけを除外にし、時刻を止まった時計にして、
    ///   確認の選択と判定はもとのまま（M1 は選択を「採った」にして、残すかを見る）
    /// - 状態は初期値でない状態（もとからある窓を 1 つ持つ）にして、窓を後ろに足したか（前の窓を残したか）を見る。
    ///   もとからある窓は (t1, t2, p01) なので、窓を足す場面は新しい写真を撮って印を 1 つ余計に進め、足す窓と値を違えた
    /// - 偽物のライブラリは、ライブラリにもう無い写真を書かずに、前後が同じ印の窓を返す（M13）。
    ///   外すとき、アルバムに入っているかでなくライブラリにあるかで書くかを決め、書けば印を 1 つ進める
    static let removalScenes: [SkyAlbumExitScene] = [
        // 1 回の変更で外し、その写真の記録だけを除外にして（選択はもとのまま・時刻は時計）、窓を足した状態と 1 回で書く。
        // アルバムに残るほかの写真の記録には触れない（要件9.2・要件9.3・要件5.7）
        scene(
            "M1", "追加済みの写真を外す（アルバムにはほかの写真もある）",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 2))
                library.makeAlbum(titled: decidedTitle, members: photoSet([1, 2])) // a01・印 t1
                library.insertPhotos([SkyFixture.photo(3)]) // 新しい写真を撮った・印 t2（外すと t3）
                let store = FakeSkyRecordStore(
                    records: [previouslyAdded(1, choice: .adopted), previouslyAdded(2, automatically: true)],
                    state: configured(albumID(1))
                )
                return (library, store)
            },
            steps: [.remove(photoID(1))],
            outcome: .removed(true),
            calls: [.album(albumID(1)), .remove(photoList([1]), from: albumID(1))],
            record: recorded(
                [configured(albumID(1), windows: [recordedWindow, window(2, 3, [1])])],
                changes: 1, attempts: 1,
                records: [takenOut(1, choice: .adopted), previouslyAdded(2, automatically: true)]
            )
        ),
        // 追加済みでなければ（関係なし）、アルバムに入っていても外さず、何も呼ばず、書かない
        scene(
            "M2", "関係なしの写真（アルバムには写真アプリで入れてある）",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 1))
                library.makeAlbum(titled: decidedTitle, members: [SkyFixture.photo(1)]) // a01・印 t1
                return (library, FakeSkyRecordStore(records: [candidate(1)], state: configured(albumID(1))))
            },
            steps: [.remove(photoID(1))],
            outcome: .removed(false),
            calls: [],
            record: recorded([], changes: 0, attempts: 0, records: [candidate(1)])
        ),
        // 除外の写真は、もう外れているので、何も呼ばず、書かない（時刻も書き換えない）
        scene(
            "M3", "除外の写真",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 1))
                library.makeAlbum(titled: decidedTitle) // a01・印 t1
                return (library, FakeSkyRecordStore(records: [keptExcluded(1)], state: configured(albumID(1))))
            },
            steps: [.remove(photoID(1))],
            outcome: .removed(false),
            calls: [],
            record: recorded([], changes: 0, attempts: 0, records: [keptExcluded(1)])
        ),
        // 記録の無い写真（まだ判定していない）は、アルバムに入っていても外さず、何も呼ばず、書かない
        scene(
            "M4", "記録の無い写真（アルバムには写真アプリで入れてある）",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 2))
                library.makeAlbum(titled: decidedTitle, members: photoSet([1, 2])) // a01・印 t1
                return (library, FakeSkyRecordStore(records: [previouslyAdded(2)], state: configured(albumID(1))))
            },
            steps: [.remove(photoID(1))],
            outcome: .removed(false),
            calls: [],
            record: recorded([], changes: 0, attempts: 0, records: [previouslyAdded(2)])
        ),
        // 記録に ID が無ければ、同じ名前のアルバムを探さずに albumMissing（要件8.4・要件8.8）
        scene(
            "M5", "記録に ID が無い（同じ名前のアルバムはある）",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 1))
                library.makeAlbum(titled: decidedTitle, members: [SkyFixture.photo(1)]) // a01・印 t1
                return (library, FakeSkyRecordStore(records: [previouslyAdded(1)], state: configured(nil)))
            },
            steps: [.remove(photoID(1))],
            outcome: .threw(.albumMissing),
            calls: [],
            record: recorded([], changes: 0, attempts: 0, records: [previouslyAdded(1)])
        ),
        // 記録の ID のアルバムが消えていたら、同じ名前の別のアルバムから外さずに albumMissing。書かない（要件8.4・要件8.8）
        scene(
            "M6", "記録の ID のアルバムが消え、同じ名前の別のアルバムがある",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 1))
                let first = library.makeAlbum(titled: decidedTitle, members: [SkyFixture.photo(1)]) // a01・印 t1
                library.deleteAlbum(first) // 印 t2
                library.makeAlbum(titled: decidedTitle, members: [SkyFixture.photo(1)]) // a02・印 t3
                return (library, FakeSkyRecordStore(records: [previouslyAdded(1)], state: configured(albumID(1))))
            },
            steps: [.remove(photoID(1))],
            outcome: .threw(.albumMissing),
            calls: [.album(albumID(1))],
            record: recorded([], changes: 0, attempts: 0, records: [previouslyAdded(1)])
        ),
        // 許可が足りずに読めないのは「消えた」ではない。門のエラーのまま投げ、外さず、書かない（要件4.14）
        scene(
            "M7", "限定アクセス",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 1), authorization: .limited)
                library.makeAlbum(titled: decidedTitle, members: [SkyFixture.photo(1)]) // a01
                return (library, FakeSkyRecordStore(records: [previouslyAdded(1)], state: configured(albumID(1))))
            },
            steps: [.remove(photoID(1))],
            outcome: .threw(.permissionInsufficient(.limited)),
            calls: [.album(albumID(1))],
            record: recorded([], changes: 0, attempts: 0, records: [previouslyAdded(1)])
        ),
        // 外せなければ、そのエラーのまま投げる。頼み直さず、記録は追加済みのまま（除外を書かない）
        scene(
            "M8", "外せない（PhotoKit に断られた）",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 1))
                library.makeAlbum(titled: decidedTitle, members: [SkyFixture.photo(1)]) // a01・印 t1
                library.failures.remove = .userCancelled
                return (library, FakeSkyRecordStore(records: [previouslyAdded(1)], state: configured(albumID(1))))
            },
            steps: [.remove(photoID(1))],
            outcome: .threw(.removeFailed(.userCancelled)),
            calls: [.album(albumID(1)), .remove(photoList([1]), from: albumID(1))],
            record: recorded([], changes: 0, attempts: 0, records: [previouslyAdded(1)])
        ),
        // 直後の印が読めないのは書けた後。中身を読み直し、外れていれば外せたとして除外を書く。窓は無い（状態は書かない）
        scene(
            "M9", "直後の印が読めない（外れていた）",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 1))
                library.makeAlbum(titled: decidedTitle, members: [SkyFixture.photo(1)]) // a01・印 t1
                library.failures.historyUnavailableAfterWrite = true
                return (library, FakeSkyRecordStore(records: [previouslyAdded(1)], state: configured(albumID(1))))
            },
            steps: [.remove(photoID(1))],
            outcome: .removed(true),
            calls: [.album(albumID(1)), .remove(photoList([1]), from: albumID(1)), .album(albumID(1))],
            record: recorded([nil], changes: 1, attempts: 1, records: [takenOut(1)])
        ),
        // 直前の印が読めなければ書いていない。読み直してまだ入っていれば historyUnavailable を投げ、書かない
        scene(
            "M10", "直前の印が読めない（入ったまま）",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 1))
                library.makeAlbum(titled: decidedTitle, members: [SkyFixture.photo(1)]) // a01・印 t1
                library.failures.historyUnavailable = true
                return (library, FakeSkyRecordStore(records: [previouslyAdded(1)], state: configured(albumID(1))))
            },
            steps: [.remove(photoID(1))],
            outcome: .threw(.historyUnavailable),
            calls: [.album(albumID(1)), .remove(photoList([1]), from: albumID(1)), .album(albumID(1))],
            record: recorded([], changes: 0, attempts: 0, records: [previouslyAdded(1)])
        ),
        // 直後の印が読めず、読み直しでアルバムが無ければ（nil）、外れたと分からないので historyUnavailable を投げ、書かない
        // （無いアルバムを「写真が入っていない」と読まない）
        scene(
            "M11", "直後の印が読めず、読み直しの前にアルバムが消された",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 1))
                library.makeAlbum(titled: decidedTitle, members: [SkyFixture.photo(1)]) // a01・印 t1
                library.failures.historyUnavailableAfterWrite = true
                // 外す口が来た後の、アルバムを読む呼び出し（読み直し）の前に、写真アプリでアルバムを消す。
                // 何回目の読みかで数えず「外す口がもう来たか」で決める（アルバムを先に読まない作りでも、読み直しの前に消すため）。
                // ライブラリは弱く捕まえる（流し手は処理を外さないので、強く捕まえると互いに放さない）
                library.setCallHook { [weak library] call in
                    guard let library, case .album = call,
                          library.calls.contains(.remove(photoList([1]), from: albumID(1))),
                          library.members(of: albumID(1)) != nil
                    else {
                        return
                    }
                    library.deleteAlbum(albumID(1))
                }
                return (library, FakeSkyRecordStore(records: [previouslyAdded(1)], state: configured(albumID(1))))
            },
            steps: [.remove(photoID(1))],
            outcome: .threw(.historyUnavailable),
            calls: [.album(albumID(1)), .remove(photoList([1]), from: albumID(1)), .album(albumID(1))],
            record: recorded([], changes: 0, attempts: 0, records: [previouslyAdded(1)])
        ),
        // 外せたが書けなければ、書けなかったエラーを投げる。記録は何も変わらない（全部か無しか・要件5.7。
        // アルバムからは外れたまま＝限り）。頼み直さない
        scene(
            "M12", "外せたが、記録に書けない",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 1))
                library.makeAlbum(titled: decidedTitle, members: [SkyFixture.photo(1)]) // a01・印 t1
                let store = FakeSkyRecordStore(records: [previouslyAdded(1)], state: configured(albumID(1)))
                store.errors.commit = .saveFailed
                return (library, store)
            },
            steps: [.remove(photoID(1))],
            outcome: .threw(.saveFailed),
            calls: [.album(albumID(1)), .remove(photoList([1]), from: albumID(1))],
            record: recorded([], changes: 0, attempts: 1, records: [previouslyAdded(1)])
        ),
        // ライブラリから消えた追加済みの写真は、窓口が書かずに前後が同じ印の窓を返す。外せたとして除外にし、その窓も足す
        // （外せなかったとしない。アルバムにはもう無いため・タスク14.5）
        scene(
            "M13", "ライブラリから消えた追加済みの写真",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 2))
                library.makeAlbum(titled: decidedTitle, members: photoSet([1, 2])) // a01・印 t1
                library.deletePhotos(photoSet([1])) // アルバムからも消える・印 t2（外す口は書かないので t2 のまま）
                let store = FakeSkyRecordStore(
                    records: [previouslyAdded(1), previouslyAdded(2, automatically: true)],
                    state: configured(albumID(1))
                )
                return (library, store)
            },
            steps: [.remove(photoID(1))],
            outcome: .removed(true),
            calls: [.album(albumID(1)), .remove(photoList([1]), from: albumID(1))],
            record: recorded(
                [configured(albumID(1), windows: [recordedWindow, window(2, 2, [1])])],
                changes: 1, attempts: 1,
                records: [takenOut(1), previouslyAdded(2, automatically: true)]
            )
        ),
        // 記録の状態を読めなければ、何も呼ばずに投げる（読めない記録を書き直さない）
        scene(
            "M14", "記録の状態を読めない",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 1))
                library.makeAlbum(titled: decidedTitle, members: [SkyFixture.photo(1)]) // a01・印 t1
                let store = FakeSkyRecordStore(records: [previouslyAdded(1)], state: configured(albumID(1)))
                store.errors.loadState = .storeUnreadable
                return (library, store)
            },
            steps: [.remove(photoID(1))],
            outcome: .threw(.storeUnreadable),
            calls: [],
            record: recorded([], changes: 0, attempts: 0, records: [previouslyAdded(1)])
        ),
        // 写真の記録を読めなければ、追加済みかが分からないので、何も呼ばずに投げる（false にしない）
        scene(
            "M15", "写真の記録を読めない",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 1))
                library.makeAlbum(titled: decidedTitle, members: [SkyFixture.photo(1)]) // a01・印 t1
                let store = FakeSkyRecordStore(records: [previouslyAdded(1)], state: configured(albumID(1)))
                store.errors.records = .storeUnreadable
                return (library, store)
            },
            steps: [.remove(photoID(1))],
            outcome: .threw(.storeUnreadable),
            calls: [],
            record: recorded([], changes: 0, attempts: 0, records: [previouslyAdded(1)])
        ),
        // 二度押し：1 回目で除外にした後の 2 回目は、追加済みでないので何も呼ばず、書かずに false（2 回外さない）
        scene(
            "M16", "外すを 2 回続けて押す",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 1))
                library.makeAlbum(titled: decidedTitle, members: [SkyFixture.photo(1)]) // a01・印 t1
                library.insertPhotos([SkyFixture.photo(2)]) // 新しい写真を撮った・印 t2（外すと t3）
                return (library, FakeSkyRecordStore(records: [previouslyAdded(1)], state: configured(albumID(1))))
            },
            steps: [.remove(photoID(1)), .remove(photoID(1))],
            outcome: .removed(false),
            calls: [.album(albumID(1)), .remove(photoList([1]), from: albumID(1))],
            record: recorded(
                [configured(albumID(1), windows: [recordedWindow, window(2, 3, [1])])],
                changes: 1, attempts: 1,
                records: [takenOut(1)]
            )
        ),
        // 外している間に状態が書き換えられたら（利用者が自動追加を OFF にした）、窓は読み直した状態に足す
        // （最初に読んだ状態を丸ごと書き戻して、書き換えを消さない。渡す口と同じ）
        scene(
            "M17", "外している間に、自動追加が OFF にされた",
            arrange: {
                let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 1))
                library.makeAlbum(titled: decidedTitle, members: [SkyFixture.photo(1)]) // a01・印 t1
                library.insertPhotos([SkyFixture.photo(2)]) // 新しい写真を撮った・印 t2（外すと t3）
                let store = FakeSkyRecordStore(records: [previouslyAdded(1)], state: configured(albumID(1)))
                // 外す口の前に、自動追加を OFF にした状態を書く（この書き込みも、反映した commit の 1 回目に数える）。
                // 記録は弱く捕まえる
                library.setCallHook { [weak store] call in
                    guard let store, case .remove = call else {
                        return
                    }
                    try? await store.commit(SkyRecordBatch(state: autoAddTurnedOff()))
                }
                return (library, store)
            },
            steps: [.remove(photoID(1))],
            outcome: .removed(true),
            calls: [.album(albumID(1)), .remove(photoList([1]), from: albumID(1))],
            record: recorded(
                [autoAddTurnedOff(), autoAddTurnedOff(windows: [recordedWindow, window(2, 3, [1])])],
                changes: 1, attempts: 2,
                records: [takenOut(1)]
            )
        ),
    ]
}

// MARK: - 確定で入る並び（タスク17.12）

extension SkyAlbumExitScript {
    /// 確定で渡した写真が、アルバムのどこに入るかを見る（タスク17.12・要件8.23）。破れの文を返す（空なら守れている）
    ///
    /// 台本の 3 項目（結果・呼び出し・記録）は並びを見ないので、本物の出口に流した後で、偽物のアルバムの並びを別に読む。
    /// 偽物の加える口は、渡された規則（既定は本番の SkyAlbumWriteRules.placement）で入れ方と並びを決める。
    /// そのため、この確かめは規則から独立していない（規則そのものは SkyAlbumWriteRulesTests の表で見る）。期待の並びは直に書く
    /// - O1（D2 と同じ組み方）：写真が 1 枚あるアルバムへ 3 枚を渡す。もう入っている 1 枚を飛ばし、残り 2 枚を計画の並びのまま先頭に入れる
    /// - O2：空のアルバムへ確定し、もう一度確定する。1 回目は計画の並びのまま入り、2 回目の 3 枚は計画の並びのまま先頭に入る
    static func orderProblems(
        placement: @escaping FakeSkyLibrary.PlacementRule = {
            SkyAlbumWriteRules.placement(current: $0, requested: $1, canRearrange: $2)
        }
    ) async -> [String] {
        var problems: [String] = []

        // O1
        let first = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 3), placement: placement)
        first.makeAlbum(titled: decidedTitle, members: [photoID(2)]) // a01
        let firstStore = FakeSkyRecordStore(records: [candidate(1), candidate(2), candidate(3)], state: configured(albumID(1)))
        _ = await real(first, first, firstStore, decidedTitle, stoppedClock).deliver(plan(add: [3, 2, 1]))
        if first.order(of: albumID(1)) != photoList([3, 1, 2]) {
            problems.append("O1：並びが期待と違う")
        }

        // O2（同じ出口で 2 回確定する）
        let second = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 5), placement: placement)
        second.makeAlbum(titled: decidedTitle) // a01（空）
        let secondStore = FakeSkyRecordStore(records: (1 ... 5).map { candidate($0) }, state: configured(albumID(1)))
        let secondExit = real(second, second, secondStore, decidedTitle, stoppedClock)
        _ = await secondExit.deliver(plan(add: [4, 2]))
        if second.order(of: albumID(1)) != photoList([4, 2]) {
            problems.append("O2・1 回目：並びが期待と違う")
        }
        _ = await secondExit.deliver(plan(add: [5, 1, 3]))
        if second.order(of: albumID(1)) != photoList([5, 1, 3, 4, 2]) {
            problems.append("O2・2 回目：並びが期待と違う")
        }
        return problems
    }
}

// MARK: - 本物のテスト

/// 出口の準備と、選んだ結果の受け方（タスク12.1）と、確かめた写真を渡す部分（タスク12.2）と、
/// 消えた後の作り直しと改名（タスク12.3）と、出口に渡す名前（タスク12.4）と、アルバムから外す部分（タスク14.5）のテスト
///
/// 本物の出口を台本に流し、どの場面のどの項目も期待どおりかを見る。
/// 場面の番号の重なりと空の表も破れにする（番号が重ならなければ、破れの文に出す名前も重ならない）
final class SkyAlbumExitTests: XCTestCase {
    /// 準備の台本（P1〜P10）
    func testPreparationScriptHolds() async {
        let scenes = SkyAlbumExitScript.preparationScenes
        let problems = await SkyAlbumExitScript.problems(scenes, SkyAlbumExitScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }

    /// 選んだ結果を受ける台本（R1〜R13）
    func testResolutionScriptHolds() async {
        let scenes = SkyAlbumExitScript.resolutionScenes
        let problems = await SkyAlbumExitScript.problems(scenes, SkyAlbumExitScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }

    /// 渡す台本（D1〜D15・タスク12.2）
    func testDeliveryScriptHolds() async {
        let scenes = SkyAlbumExitScript.deliveryScenes
        let problems = await SkyAlbumExitScript.problems(scenes, SkyAlbumExitScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }

    /// 作り直しの台本（C1〜C15・タスク12.3）
    func testRecreationScriptHolds() async {
        let scenes = SkyAlbumExitScript.recreationScenes
        let problems = await SkyAlbumExitScript.problems(scenes, SkyAlbumExitScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }

    /// 改名の台本（N1・タスク12.3、N2・N3・タスク12.4）
    func testRenameScriptHolds() async {
        let scenes = SkyAlbumExitScript.renameScenes
        let problems = await SkyAlbumExitScript.problems(scenes, SkyAlbumExitScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }

    /// 名前を違えた台本（T1〜T3・タスク12.4）
    ///
    /// 渡す名前が決まった名前と同じになると、名前を違えた場面が写し元と同じになり、設定の名前を直に使う作りを見分けられない。
    /// そのため、先に 2 つの名前が違うことを確かめる
    func testTitleScriptHolds() async {
        XCTAssertNotEqual(SkyAlbumExitScript.passedTitle, SkyAlbumExitScript.decidedTitle)
        let scenes = SkyAlbumExitScript.titleScenes
        let problems = await SkyAlbumExitScript.problems(scenes, SkyAlbumExitScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }

    /// アルバムから外す台本（M1〜M17・タスク14.5）
    func testRemovalScriptHolds() async {
        let scenes = SkyAlbumExitScript.removalScenes
        let problems = await SkyAlbumExitScript.problems(scenes, SkyAlbumExitScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }

    /// 確定で入る並び（O1・O2・タスク17.12）。陽性対照は SkyAlbumExitPositiveControlTests の 99
    func testDeliveryOrderPutsNewPhotosAtFront() async {
        let problems = await SkyAlbumExitScript.orderProblems()
        XCTAssertEqual(problems, [])
    }
}
