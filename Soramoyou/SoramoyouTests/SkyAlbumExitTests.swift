//
//  SkyAlbumExitTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの出口（専用アルバムの準備と、同じ名前のアルバムの扱い）のテスト（Kiro sky-photo-auto-album タスク12.1・要件16.10）
//
//  - 偽物の写真ライブラリ（FakeSkyLibrary）と偽物の記録（FakeSkyRecordStore）で場面を組み、出口に流す（台本）
//  - 場面ごとに見る項目は 3 つ：結果（最後の 1 手の値か、投げたエラー）／呼び出し（偽物のライブラリに来た呼び出しの全部）／
//    記録（反映した commit の状態の並び・写真の記録の書き換えの数・commit を試みた回数）
//  - 破れの文は「場面・項目：期待と違う」。本物では破れが空になることを見る（SkyRuleTable.holdProblems を通す）
//  - 陽性対照は SkyAlbumExitPositiveControlTests。壊した出口は、そちらのファイルの中だけに置く
//  - 写真とアルバムの識別子は見本（p01・a01）。偽物のライブラリは、アルバムを作った順に a01, a02… と振り、消しても番号を戻さない。
//    期待の ID は、この順で直に書く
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
}

extension PhotosAlbumExit: SkyAlbumExitUnderTest {}

/// 出口を組む関数の形（アルバムの口・記録の口・決まった名前を受け取る。窓口のテストの AlbumAccessorFactory と同じ形）
typealias SkyAlbumExitFactory = (any SkyAlbumAccessing, any SkyAlbumRecordStoring, String) -> any SkyAlbumExitUnderTest

// MARK: - 場面の型

/// 場面の 1 手
enum SkyAlbumExitStep: Equatable {
    /// 準備を読む（prepare）
    case prepare
    /// 選んだ結果を受ける（resolve）
    case resolve(SkyAlbumChoice)
}

/// 場面の最後の 1 手の結果
enum SkyAlbumExitOutcome: Equatable {
    /// prepare が返した値
    case prepared(SkyAlbumPreparation)
    /// resolve が返した値
    case resolved(SkyAlbumSnapshot)
    /// resolve が投げた本機能のエラー
    case threw(SkyAlbumError)
    /// resolve が本機能のエラーでないものを投げた（出口は取り消しも cancelled に写すので、本物では来ない）
    case threwForeign
}

/// 場面の後の記録の様子
///
/// 最後の状態ではなく、書いた並びで見る（同じ値を書き直しても、ここで分かるようにするため）
struct SkyAlbumExitRecordTrace: Equatable {
    /// 反映した commit の状態の並び（来た順。状態を渡さなかった commit は nil。投げた commit は入らない）
    let writtenStates: [SkyAlbumStoreState?]
    /// 反映した commit の、写真の記録の書き換えと取り除きの数の合計（出口は写真の記録に触れない）
    let photoRecordChanges: Int
    /// commit を試みた回数（投げたものも数える）
    let commitAttempts: Int

    /// 何も書かず、試みてもいない
    static let untouched = SkyAlbumExitRecordTrace(writtenStates: [], photoRecordChanges: 0, commitAttempts: 0)

    /// 偽物の記録から写し取る
    static func of(_ store: FakeSkyRecordStore) -> SkyAlbumExitRecordTrace {
        let commits = store.commits
        return SkyAlbumExitRecordTrace(
            writtenStates: commits.map(\.state),
            photoRecordChanges: commits.reduce(0) { $0 + $1.upserts.count + $1.removals.count },
            commitAttempts: store.commitAttempts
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
    static let real: SkyAlbumExitFactory = { albums, store, title in
        PhotosAlbumExit(albums: albums, store: store, title: title)
    }

    /// 決まった名前（設定の albumTitle・要件8.2）。台本ではこの名前で出口を組む
    static let decidedTitle = SkyAlbumConfiguration.decided(runsIOS17OrLater: true).albumTitle

    /// 違う名前（利用者が作った別のアルバム）
    static let otherTitle = "旅行"

    /// 写真アプリで変えた後の名前（要件8.12）
    static let renamedTitle = "空の写真"

    /// 全部の場面（準備の場面 → 選んだ結果を受ける場面の順）
    static var allScenes: [SkyAlbumExitScene] {
        preparationScenes + resolutionScenes
    }

    // MARK: 流し手

    /// 場面を順に出口へ流し、期待と違った項目の破れを、場面の順・項目の順（結果・呼び出し・記録）に返す（空なら守れている）
    static func problems(_ scenes: [SkyAlbumExitScene], _ make: SkyAlbumExitFactory) async -> [String] {
        var found: [String] = []
        for scene in scenes {
            let (library, store) = scene.arrange()
            let exit = make(library, store, decidedTitle)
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
            if SkyAlbumExitRecordTrace.of(store) != scene.expectedRecord {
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

    /// 名前で探したアルバムの要約（名前はどれも決まった名前）
    private static func summary(_ number: Int, photoCount: Int = 0) -> SkyAlbumSummary {
        SkyAlbumSummary(id: albumID(number), title: decidedTitle, photoCount: photoCount)
    }

    /// 初期値でない状態（設定・変更履歴の印・書き込みの窓・初回スキャン済みを持つ）。
    /// ID だけを差し替えて書いたか（ほかの項目を残したか）を見分けるために使う
    private static func configured(_ albumID: SkyAlbumID?) -> SkyAlbumStoreState {
        SkyAlbumStoreState(
            settings: SkyAlbumSettings(isEnabled: true, isAutoAddEnabled: true),
            albumID: albumID,
            changeToken: SkyChangeToken(archived: Data("t1".utf8)),
            pendingSelfWrites: [
                SkySelfWriteWindow(
                    before: SkyChangeToken(archived: Data("t1".utf8)),
                    after: SkyChangeToken(archived: Data("t2".utf8)),
                    ids: [SkyFixture.photo(1)]
                ),
            ],
            initialScanCompleted: true
        )
    }

    /// 初期値の状態に ID だけを入れたもの（nil なら初期値のまま）
    private static func initial(_ albumID: SkyAlbumID?) -> SkyAlbumStoreState {
        var state = SkyAlbumStoreState.initial
        state.albumID = albumID
        return state
    }

    /// 反映した状態の並びと、試みた回数（写真の記録の書き換えは 0）
    private static func wrote(_ states: [SkyAlbumStoreState], attempts: Int) -> SkyAlbumExitRecordTrace {
        SkyAlbumExitRecordTrace(writtenStates: states, photoRecordChanges: 0, commitAttempts: attempts)
    }

    /// 場面を組む。名前は「番号 説明」にする
    private static func scene(
        _ code: String,
        _ summary: String,
        arrange: @escaping () -> (library: FakeSkyLibrary, store: FakeSkyRecordStore),
        steps: [SkyAlbumExitStep],
        outcome: SkyAlbumExitOutcome,
        calls: [FakeSkyLibraryCall],
        record: SkyAlbumExitRecordTrace
    ) -> SkyAlbumExitScene {
        SkyAlbumExitScene(
            code: code,
            label: "\(code) \(summary)",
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
}

// MARK: - 本物のテスト

/// 出口の準備と、選んだ結果の受け方のテスト（タスク12.1）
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
}
