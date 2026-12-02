//
//  SkyAlbumCoordinator.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの係（流れを組み立てる部分。Kiro sky-photo-auto-album タスク14.1・設計の「係と端末の状態」の節）
//
//  - タスク14.1 で作るのは、本機能の状態と ON・OFF だけ。状態の 7 つの場合分けは全部置くが、
//    14.1 の係が出すのは off・needsPermission・readyForInitialScan・idle・storeUnavailable の 5 つ
//    （scanning はタスク14.3、albumMissing はタスク14.4）
//  - 状態は、端末の記録の状態の行と、許可の状態（読むだけ）から決める（設計の「許可の状態と本機能の表示」の表）。
//    決め方は入出力の無い関数（SkyAlbumStateStep.decide）に分け、表のテストで確かめる
//  - 既定は OFF（要件3.2）。記録が無い端末では状態の行が初期値（OFF）なので off になる
//  - ON にしたら許可の確かめに進む（要件3.5）。確かめは許可の状態を読むだけで、許可を求めない（要件4.4。求めるのはタスク14.2）
//  - OFF にしたらスキャンを止める（要件3.6）。止めるのは、列に並ぶ前（前の操作を待たずに）。保存に失敗しても止める（安全側）
//  - OFF でも ON でも、状態の行の isEnabled だけを差し替えて書く。専用アルバムの ID・変更履歴の印・書き込みの窓・
//    初回スキャン済み・自動追加の設定と、写真の記録には触れない。記録の消去もアルバムの口も呼ばない（要件3.7）
//  - 状態の行が読めなければ書かない（読めない記録を初期値として上書きしない・P9）。表示は storeUnavailable
//  - ON で記録が無い（初回スキャン済みの印が無い）ときは、初回スキャンの前として扱う（要件10.14・利用者の決定）
//  - 計測（sky_album_enabled_changed）は、値が変わって保存できたときだけ送る（利用者の決定）。
//    同じ値のとき・読めないとき・保存できないときは送らない
//  - 係の操作（読み直し・ON・OFF）は、呼ばれた順に 1 つずつ流す（前の操作が終わるまで次を始めない）。
//    ON→OFF を続けて呼ぶと、最後に呼んだ値が残る
//  - 作るときは何も読まない・開かない（要件10.16。記録の係も置き場を開かずに作れる）。作った直後の state は off
//    （読む前のちらつきの扱いは、画面のタスク15.1 で決める）
//  - 本番の組み立て（shared）は、組み立てを作るタスク（15.1 か 14.5 の早い方）で足す（利用者の決定）
//  - ログは出さない（写真やアルバムの識別子を補間しないため・要件14.6）
//

import Combine
import Foundation

// MARK: - 本機能の状態

/// 本機能の状態（設計の SkyAlbumFeatureState。画面はこの値で表示を決める）
enum SkyAlbumFeatureState: Equatable {
    /// 本機能が OFF（既定・要件3.2）
    case off
    /// ON・全写真の許可あり・初回スキャンの前（要件10.14）
    case readyForInitialScan
    /// ON だが全写真の許可が無い（未決定・限定・拒否・制限。要件4.5〜4.10）
    case needsPermission(SkyLibraryAuthorization)
    /// スキャン中（タスク14.3 で使う）
    case scanning(SkyScanProgress)
    /// ON・全写真の許可あり・初回スキャン済み（件数と操作を出す・要件4.5）
    case idle(SkyRecordCounts)
    /// 専用アルバムが見つからない（タスク14.4 で使う）
    case albumMissing(SkyRecordCounts)
    /// 記録が読めない・書けない（読めない記録を空として扱わない・P9）
    case storeUnavailable(SkyAlbumError)
}

// MARK: - 状態の決め方

/// 状態の決め方の 1 歩目の結果（入出力の無い関数で決める）
///
/// 件数は、状態の行と許可だけでは決まらないので、要るときだけ「件数を読む」を返す
/// （OFF の間や許可が無い間に、記録の全部を読まないため）
enum SkyAlbumStateStep: Equatable {
    /// 状態が決まった
    case decided(SkyAlbumFeatureState)
    /// 件数を読んで idle にする（読めなければ storeUnavailable）
    case readCounts

    /// 状態の行の読みの結果と、許可の状態から決める（設計の「許可の状態と本機能の表示」の表）
    ///
    /// - 状態の行が読めない → storeUnavailable（OFF にしない・P9。空き容量の不足もそのエラーのまま）
    /// - OFF → off（許可によらない・要件3.2）
    /// - ON・全写真でない → needsPermission(その状態)（未決定・限定・拒否・制限。要件4.5〜4.10）
    /// - ON・全写真・初回スキャンの前 → readyForInitialScan（記録が無いときも・要件10.14）
    /// - ON・全写真・初回スキャン済み → 件数を読む
    /// - Parameters:
    ///   - stored: 状態の行の読みの結果
    ///   - authorization: 全写真（読み書き）の許可の今の状態
    static func decide(
        stored: Result<SkyAlbumStoreState, SkyAlbumError>,
        authorization: SkyLibraryAuthorization
    ) -> SkyAlbumStateStep {
        let state: SkyAlbumStoreState
        switch stored {
        case let .success(value):
            state = value
        case let .failure(error):
            return .decided(.storeUnavailable(error))
        }
        guard state.settings.isEnabled else {
            return .decided(.off)
        }
        guard authorization == .authorized else {
            return .decided(.needsPermission(authorization))
        }
        guard state.initialScanCompleted else {
            return .decided(.readyForInitialScan)
        }
        return .readCounts
    }
}

// MARK: - 係

/// 本機能の係（状態を持ち、流れを組み立てる。タスク14.1 では状態と ON・OFF だけ）
@MainActor
final class SkyAlbumCoordinator: ObservableObject {
    // MARK: - Properties

    /// 本機能の今の状態（画面が読む）。作った直後は off（まだ何も読んでいない）
    @Published private(set) var state: SkyAlbumFeatureState = .off

    /// 許可の口（状態を読むだけに使う。14.1 では許可を求めない）
    private let permission: any SkyLibraryPermissionProviding
    /// 端末の記録
    private let store: any SkyAlbumRecordStoring
    /// スキャン（OFF のときに止める。始めるのはタスク14.3）
    private let scanner: SkyPhotoScanner
    /// 計測を送る口（既定は SkyAlbumAnalytics.log。テストは記録するだけの口を渡す）
    private let logEvent: (SkyAlbumEvent) -> Void
    /// 最後に並べた操作（次の操作は、これが終わるのを待ってから始める）
    private var lastOperation: Task<Void, Never>?

    // MARK: - Init

    /// 何も読まずに作る（要件10.16）
    /// - Parameters:
    ///   - permission: 許可の口（状態を読むだけに使う）
    ///   - store: 端末の記録
    ///   - scanner: スキャン（OFF で止める）
    ///   - logEvent: 計測を送る口（既定は既存の窓口へ送る SkyAlbumAnalytics.log）
    init(
        permission: any SkyLibraryPermissionProviding,
        store: any SkyAlbumRecordStoring,
        scanner: SkyPhotoScanner,
        logEvent: @escaping (SkyAlbumEvent) -> Void = { SkyAlbumAnalytics.log($0) }
    ) {
        self.permission = permission
        self.store = store
        self.scanner = scanner
        self.logEvent = logEvent
    }

    // MARK: - 操作

    /// 記録と許可を読み直して、状態を今に合わせる（何も書かない・計測も送らない。設計に無い口を足した）
    func reloadState() async {
        await enqueue {
            await self.refresh(stored: self.readState())
        }
    }

    /// 本機能を ON・OFF にする（要件3.5〜3.7）
    ///
    /// - OFF は、列に並ぶ前にスキャンを止める（前の操作を待たない・保存に失敗しても止める）
    /// - 状態の行を読み直し、isEnabled だけを差し替えて書く。読めなければ書かない（P9）
    /// - 同じ値なら書かず、計測も送らない。保存できたときだけ計測を送る
    /// - Parameter enabled: ON にするなら true
    func setEnabled(_ enabled: Bool) async {
        if !enabled {
            // 走っていなければ何もしない（スキャンの決め事）
            await scanner.stop()
        }
        await enqueue {
            await self.applyEnabled(enabled)
        }
    }

    // MARK: - Private Methods

    /// ON・OFF の本体（列の中で呼ぶ）
    private func applyEnabled(_ enabled: Bool) async {
        let stored: SkyAlbumStoreState
        switch await readState() {
        case let .success(value):
            stored = value
        case let .failure(error):
            // 読めない記録は上書きしない（P9）
            state = .storeUnavailable(error)
            return
        }
        guard stored.settings.isEnabled != enabled else {
            // 同じ値なら書かず、計測も送らない（表示は今に合わせる）
            await refresh(stored: .success(stored))
            return
        }
        // isEnabled だけを差し替える（アルバムの ID・印・窓・初回スキャン済み・自動追加の設定はそのまま・要件3.7）
        var changed = stored
        changed.settings.isEnabled = enabled
        do {
            try await store.commit(SkyRecordBatch(state: changed))
        } catch {
            // 保存できなければ記録は前のまま。計測は送らない
            state = .storeUnavailable(Self.featureError(error, otherwise: .saveFailed))
            return
        }
        logEvent(.enabledChanged(enabled: enabled))
        await refresh(stored: .success(changed))
    }

    /// 状態の行を読む（本機能のエラーでないものは storeUnreadable にする）
    private func readState() async -> Result<SkyAlbumStoreState, SkyAlbumError> {
        do {
            return try await .success(store.loadState())
        } catch {
            return .failure(Self.featureError(error, otherwise: .storeUnreadable))
        }
    }

    /// 状態の行の読みの結果と今の許可から、状態を決める（要れば件数を読む）
    private func refresh(stored: Result<SkyAlbumStoreState, SkyAlbumError>) async {
        switch SkyAlbumStateStep.decide(stored: stored, authorization: permission.currentStatus()) {
        case let .decided(decided):
            state = decided
        case .readCounts:
            do {
                state = try await .idle(store.counts())
            } catch {
                state = .storeUnavailable(Self.featureError(error, otherwise: .storeUnreadable))
            }
        }
    }

    /// 操作を列に並べ、前の操作が終わってから流す（呼ばれた順に 1 つずつ）
    private func enqueue(_ operation: @escaping @MainActor () async -> Void) async {
        let previous = lastOperation
        let task = Task { @MainActor in
            await previous?.value
            await operation()
        }
        lastOperation = task
        await task.value
    }

    /// 本機能のエラーはそのまま、それ以外は決めた種類にする（スキャンと同じ写し方）
    private static func featureError(_ error: Error, otherwise fallback: SkyAlbumError) -> SkyAlbumError {
        (error as? SkyAlbumError) ?? fallback
    }
}
