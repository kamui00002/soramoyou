//
//  SkyAlbumCoordinator.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの係（流れを組み立てる部分。Kiro sky-photo-auto-album タスク14.1・14.2・設計の「係と端末の状態」の節）
//
//  - タスク14.1 で作ったのは、本機能の状態と ON・OFF。状態の 7 つの場合分けは全部置くが、
//    14.1・14.2 の係が出すのは off・needsPermission・readyForInitialScan・idle・storeUnavailable の 5 つ
//    （scanning はタスク14.3、albumMissing はタスク14.4）
//  - 状態は、端末の記録の状態の行と、許可の状態（読むだけ）から決める（設計の「許可の状態と本機能の表示」の表）。
//    決め方は入出力の無い関数（SkyAlbumStateStep.decide）に分け、表のテストで確かめる
//  - 既定は OFF（要件3.2）。記録が無い端末では状態の行が初期値（OFF）なので off になる
//  - ON にしたら許可の確かめに進む（要件3.5）。確かめは許可の状態を読むだけで、許可を求めない（要件4.4）
//  - OFF にしたらスキャンを止める（要件3.6）。止めるのは、列に並ぶ前（前の操作を待たずに）。保存に失敗しても止める（安全側）
//  - OFF は、状態の行の isEnabled だけを差し替えて書く。ON は、isEnabled と、今の許可の状態（比べる基準・タスク14.2）を書く。
//    どちらも専用アルバムの ID・変更履歴の印・書き込みの窓・初回スキャン済み・自動追加の設定と、写真の記録には触れない。
//    記録の消去もアルバムの口も呼ばない（要件3.7）
//  - 全写真の許可を求めるのは、説明の「続ける」（requestPermissionFromExplanation）からだけ。ON・未決定のときだけ求める
//    （要件4.1〜4.3・4.10）。起動・復帰では読むだけで求めない（要件4.4）
//  - 復帰の処理（handleBecameActive）はすぐ戻り、確かめ直しを列に並べて裏で済ませ、表示を今に合わせる（要件4.11）。
//    許可の状態が変わったかは、状態の行に残した「最後に読んだ許可の状態」と比べる（起動をまたいで比べる・利用者の決定）。
//    比べるのは ON の間だけ（利用者の決定）。本機能を使ったことのない端末（置き場が無い）では置き場を開かない（利用者の決定）
//  - sky_album_permission_result は、許可を求めた後（requested=true）と、復帰で基準から変わったとき（requested=false）に、
//    基準を保存できたときだけ送る。基準が無ければ書くだけで送らない
//  - 状態の行が読めなければ書かない（読めない記録を初期値として上書きしない・P9）。表示は storeUnavailable
//  - ON で記録が無い（初回スキャン済みの印が無い）ときは、初回スキャンの前として扱う（要件10.14・利用者の決定）
//  - 計測（sky_album_enabled_changed）は、値が変わって保存できたときだけ送る（利用者の決定）。
//    同じ値のとき・読めないとき・保存できないときは送らない
//  - 係の操作（読み直し・ON・OFF・復帰の確かめ直し・許可を求める）は、呼ばれた順に 1 つずつ流す
//    （前の操作が終わるまで次を始めない）。ON→OFF を続けて呼ぶと、最後に呼んだ値が残る。
//    許可を求める操作も同じ列に通す（OS の許可の画面が閉じると復帰が来るので、同じ変化を 2 回送らないため）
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

/// 本機能の係（状態を持ち、流れを組み立てる。タスク14.1 の状態と ON・OFF、タスク14.2 の許可を求める流れと復帰）
@MainActor
final class SkyAlbumCoordinator: ObservableObject {
    // MARK: - Properties

    /// 本機能の今の状態（画面が読む）。作った直後は off（まだ何も読んでいない）
    @Published private(set) var state: SkyAlbumFeatureState = .off

    /// 許可の口（状態を読む。求めるのは説明の「続ける」からだけ）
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
    ///   - permission: 許可の口（状態を読む。求めるのは説明の「続ける」からだけ）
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
    /// - 状態の行を読み直し、OFF は isEnabled だけを、ON は isEnabled と今の許可の状態（比べる基準）を差し替えて書く。
    ///   読めなければ書かない（P9）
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

    /// 復帰の処理（起動の直後の .active も含む）。すぐ戻り、許可の確かめ直しを列に並べて裏で済ませる（要件4.4・4.11）
    ///
    /// - 許可は読むだけで求めない（要件4.4）
    /// - 置き場が無い（本機能を使ったことのない端末）なら、置き場を開かず off にする（何も作らず、何も送らない・利用者の決定）
    /// - 記録が読めなければ、比べず・書かず・送らない（P9）。表示は storeUnavailable
    /// - ON の間だけ、状態の行の基準と今の許可を比べる（OFF の間は比べず・書かず・送らない・利用者の決定）。
    ///   変わっていれば基準を今の値に書き、保存できて前の基準があれば sky_album_permission_result（requested=false）を送る。
    ///   基準が無ければ書くだけで送らない。基準の保存に失敗しても、表示は今の許可に合わせる（storeUnavailable にしない）
    /// - 列に並べるところまでは同じ関数の中で済ませる（並べた後に呼んだ ON・OFF・読み直しと順が入れ替わらないため）
    /// - Returns: 並べた確かめ直しの Task（本番は待たない。テストはこれで終わりを待つ）
    @discardableResult
    func handleBecameActive() -> Task<Void, Never> {
        schedule {
            await self.recheckAfterBecomingActive()
        }
    }

    /// 説明の画面で利用者が「続ける」を選んだ（要件4.1〜4.3）
    ///
    /// - 列の中で状態の行を読み、ON かつ今の許可が未決定のときだけ、全写真の許可を求める（要件4.10：制限・拒否・限定では求めない）
    /// - 求めた後は、答えの許可の状態を基準として書き、保存できたら sky_album_permission_result（requested=true）を送る
    /// - 記録が読めなければ求めない（表示は storeUnavailable）。ほかの場合も求めず、表示だけ今に合わせる
    func requestPermissionFromExplanation() async {
        await enqueue {
            await self.requestPermissionIfAllowed()
        }
    }

    // MARK: - Private Methods

    /// 復帰の確かめ直しの本体（列の中で呼ぶ）
    private func recheckAfterBecomingActive() async {
        // 使ったことのない端末では開かない（読むだけでも置き場ができるため）
        guard await store.storeExists() else {
            state = .off
            return
        }
        let stored: SkyAlbumStoreState
        switch await readState() {
        case let .success(value):
            stored = value
        case let .failure(error):
            // 読めない記録は、比べず・書かず・送らない（P9）
            state = .storeUnavailable(error)
            return
        }
        if stored.settings.isEnabled {
            let current = permission.currentStatus()
            if stored.lastSeenAuthorization != current {
                var changed = stored
                changed.lastSeenAuthorization = current
                // 基準の保存に失敗したら送らない（次の復帰でまた比べる）。表示は下で今の許可に合わせる
                if await save(changed), stored.lastSeenAuthorization != nil {
                    logEvent(.permissionResult(status: current, requested: false))
                }
            }
        }
        await refresh(stored: .success(stored))
    }

    /// 「続ける」の本体（列の中で呼ぶ）
    private func requestPermissionIfAllowed() async {
        let stored: SkyAlbumStoreState
        switch await readState() {
        case let .success(value):
            stored = value
        case let .failure(error):
            // 読めない記録では求めない（P9）
            state = .storeUnavailable(error)
            return
        }
        guard stored.settings.isEnabled, permission.currentStatus() == .notDetermined else {
            // OFF の間・決めた後（限定・拒否・制限・全写真）は求めない。表示だけ今に合わせる
            await refresh(stored: .success(stored))
            return
        }
        let result = await permission.requestFullAccess()
        var changed = stored
        changed.lastSeenAuthorization = result
        // 基準が同じなら書かずに送る。保存に失敗したら送らない（次の復帰で requested=false として 1 回届く）
        if changed == stored {
            logEvent(.permissionResult(status: result, requested: true))
        } else if await save(changed) {
            logEvent(.permissionResult(status: result, requested: true))
        }
        await refresh(stored: .success(stored))
    }

    /// 状態の行だけを書く。保存できたら true
    private func save(_ changed: SkyAlbumStoreState) async -> Bool {
        do {
            try await store.commit(SkyRecordBatch(state: changed))
            return true
        } catch {
            return false
        }
    }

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
        // isEnabled を差し替える（アルバムの ID・印・窓・初回スキャン済み・自動追加の設定はそのまま・要件3.7）
        var changed = stored
        changed.settings.isEnabled = enabled
        if enabled {
            // ON にしたら、今の許可の状態を比べる基準にする（OFF の間の変化は数えない・利用者の決定）。OFF では基準に触れない
            changed.lastSeenAuthorization = permission.currentStatus()
        }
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

    /// 操作を列に並べ、前の操作が終わってから流す（呼ばれた順に 1 つずつ）。終わるまで待つ
    private func enqueue(_ operation: @escaping @MainActor () async -> Void) async {
        await schedule(operation).value
    }

    /// 操作を列に並べ、並べた Task を返す（待たない）。並べるまでを同期で済ませるので、呼んだ順が列の順になる
    private func schedule(_ operation: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        let previous = lastOperation
        let task = Task { @MainActor in
            await previous?.value
            await operation()
        }
        lastOperation = task
        return task
    }

    /// 本機能のエラーはそのまま、それ以外は決めた種類にする（スキャンと同じ写し方）
    private static func featureError(_ error: Error, otherwise fallback: SkyAlbumError) -> SkyAlbumError {
        (error as? SkyAlbumError) ?? fallback
    }
}
