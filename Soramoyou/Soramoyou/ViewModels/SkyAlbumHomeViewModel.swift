//
//  SkyAlbumHomeViewModel.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの最初の画面の状態（Kiro sky-photo-auto-album タスク15.1 の後半・タスク15.2・要件3.2・3.3・4.1・4.2・4.6・4.7・4.9・4.10）
//
//  - 画面に出すものは 4 つ：読み込み中・説明の画面・許可の画面・仮の表示（Display）
//    - 読み込み中：係がまだ off で、この画面が開いたときの読みを終えていない間（2026-12-04 の問3 で利用者が決めた）
//    - 説明の画面：読み終えて off のとき（ON の操作より先に説明を出す・要件3.3。既定は OFF・要件3.2）
//    - 許可の画面：係が needsPermission のとき（タスク15.2）。未決定は理由の画面（OS の許可の画面の前に理由を出し、
//      「続ける」でだけ求める・要件4.1・4.2）、限定・拒否・制限はそれぞれの使えない画面（要件4.6・4.7・4.9・4.10）。
//      全写真は係の決め方では needsPermission にならないので、来たら仮の表示にする（安全側）
//    - 仮の表示：係がほかの off 以外のとき。15.3 で置き換える（問2 で利用者が決めた）
//  - 許可の画面の中身（題・並べる文・操作）は、入出力の無い関数（permissionContent）で決める。画面は返った値を順に並べるだけ
//    （どの理由を出すか・設定アプリの操作を出すか・「続ける」を出すかを、表のテストと陽性対照で確かめるため。
//    制限はシミュレーターで作れない見込みなので、ここでしか確かめられない・タスク15.2 の案）
//  - 許可の画面 4 つとも、下に「オフにする」を置く（2026-12-05 の問1 で利用者が決めた）
//  - 「続ける」は係の requestPermissionFromExplanation を呼ぶだけ（求めるかは係が決める＝ON・未決定のときだけ・タスク14.2）。
//    設定アプリから戻ったときに表示を今に合わせるのは、タスク16.2 の復帰の処理（2026-12-05 の問2 で利用者が決めた）
//  - 係がもう off 以外を持っていれば、読みの終わりを待たずに出す（問3。開いたときの読みは走っているスキャンの後ろに並び、
//    スキャンは温度の一時停止で終わりが無いこともあるので、待って表示を止めない＝タスク14.3・14.4 の申し送り）
//  - 開いたときは係の refreshOnOpen を 1 回だけ呼ぶ（タスク14.4 の申し送り。この ViewModel が生きている間に 1 回）
//  - 表示（display）と名前（albumName）は、計算で出さず @Published の持ち物にし、係の $state・$albumTitle の購読で書き直す。
//    計算プロパティにすると、係が変わっても画面に知らせが届かず描き直されない（テストは計算を読むので緑のまま）ため
//  - 名前の文に渡す名前は、係の今の名前（写真アプリでの名前・要件8.13）があればそれ、無ければ設定の決まった名前
//    （設計の「アルバムがまだ無いときに渡す名前は画面のタスクで決める」の答え）
//  - 本番の係（SkyAlbumCoordinator.shared）に触るのは、引数なしの init の中だけ。画面は @StateObject の
//    autoclosure でこの init を呼ぶので、設定画面を開いただけでは係を作らない（NavigationLink は行き先の画面の
//    init を設定画面の描画のたびに呼ぶため）
//

import Combine
import Foundation

/// 空写真の自動アルバムの最初の画面の状態（タスク15.1・タスク15.2）
@MainActor
final class SkyAlbumHomeViewModel: ObservableObject {
    // MARK: - Types

    /// 画面に出すもの
    enum Display: Equatable {
        /// 読み込み中（係が off で、開いたときの読みがまだ終わっていない）
        case loading
        /// 説明の画面（読み終えて off）
        case intro
        /// 許可の画面（係が needsPermission・タスク15.2）
        case permission(PermissionDisplay)
        /// 仮の表示（係がほかの off 以外。15.3 で置き換える）
        case provisional
    }

    /// 許可の画面の種類（タスク15.2）
    enum PermissionDisplay: Equatable, CaseIterable {
        /// 未決定：全写真の許可が要る理由と「続ける」（要件4.1・4.2）
        case rationale
        /// 限定：使えない理由と、設定アプリでの変え方・設定アプリへの操作（要件4.6・4.7）
        case limited
        /// 拒否：使えないことと、設定アプリでの変え方・設定アプリへの操作（要件4.9）
        case denied
        /// 制限：端末の設定で制限されていること。設定アプリの操作も「続ける」も出さない（要件4.10）
        case restricted
    }

    /// 許可の画面に並べる文（文言のキーの文か、説明の文）
    enum PermissionLine: Hashable {
        /// 名前を含まない文（SkyAlbumCopy.text(_ key:)）
        case text(SkyAlbumCopy.Key)
        /// 説明の文（SkyAlbumCopy.text(_ item:)。理由の画面の本文は説明の explainFullAccess を使う・設計の文言の節）
        case explanation(SkyAlbumCopy.Explanation)
    }

    /// 許可の画面の操作
    enum PermissionAction: Hashable {
        /// 「続ける」（全写真の許可を求める。求めるかは係が決める）
        case continueToPermission
        /// 「設定アプリを開く」
        case openSettings
        /// 「オフにする」（2026-12-05 の問1）
        case disable
    }

    /// 許可の画面の中身（画面はこの順に並べる）
    struct PermissionContent: Equatable {
        /// 題のキー
        let title: SkyAlbumCopy.Key
        /// 題の下に並べる文（この順）
        let lines: [PermissionLine]
        /// 文の下に並べる操作（この順）
        let actions: [PermissionAction]
    }

    // MARK: - Properties

    /// 今出すもの（係の状態と、開いたときの読みが終わったかで決める）
    @Published private(set) var display: Display

    /// 名前の文に渡すアルバムの名前（係の今の名前、無ければ設定の決まった名前）
    @Published private(set) var albumName: String

    /// 本機能の係
    private let coordinator: SkyAlbumCoordinator
    /// 設定の決まった名前（アルバムがまだ無いとき・係がまだ読んでいないときに使う）
    private let configuredAlbumTitle: String
    /// 開いたときの読みが終わったか
    private var hasLoaded = false
    /// 開いたときの読みを待つ Task（2 回目の open は、これを返すだけにする）
    private var openTask: Task<Void, Never>?
    /// 係の購読
    private var subscriptions: Set<AnyCancellable> = []

    // MARK: - Init

    /// 本番の係と、今の端末の設定の決まった名前で作る（画面が @StateObject の autoclosure で呼ぶ）
    convenience init() {
        self.init(coordinator: .shared, configuredAlbumTitle: SkyAlbumConfiguration.current.albumTitle)
    }

    /// 係と設定の決まった名前で作る（係の何も呼ばない。読むのは open から）
    /// - Parameters:
    ///   - coordinator: 本機能の係（テストは偽物の部品で組んだ係を渡す）
    ///   - configuredAlbumTitle: 設定の決まった名前
    init(coordinator: SkyAlbumCoordinator, configuredAlbumTitle: String) {
        self.coordinator = coordinator
        self.configuredAlbumTitle = configuredAlbumTitle
        display = Self.decideDisplay(state: coordinator.state, hasLoaded: false)
        albumName = Self.decideAlbumName(current: coordinator.albumTitle, configured: configuredAlbumTitle)

        // 係の変化を追う。@Published は値が入る「前」に流れるので、中で coordinator.state を読み直さず、
        // 流れてきた値を使う（読み直すと古い値になる）。receive(on:) を付けないのは、変更と同じ流れで直ちに書き直すため
        // （係はメインアクター。前例は SoratomoReactionViewModel）。dropFirst() は、購読した瞬間に流れる今の値を飛ばすため
        // （今の値は上で写した）
        coordinator.$state
            .dropFirst()
            .sink { [weak self] state in
                MainActor.assumeIsolated {
                    self?.follow(state: state)
                }
            }
            .store(in: &subscriptions)
        coordinator.$albumTitle
            .dropFirst()
            .sink { [weak self] title in
                MainActor.assumeIsolated {
                    self?.follow(albumTitle: title)
                }
            }
            .store(in: &subscriptions)
    }

    // MARK: - 操作

    /// 画面を開いた（onAppear から呼ぶ）。係の refreshOnOpen を 1 回だけ呼び、その終わりで読み込み中を外す
    ///
    /// - 2 回目からは、1 回目の Task を返すだけで、係を呼ばない
    /// - 待つのは「読み込み中を外す」ためだけ。係が off 以外なら、待たずにもう仮の表示が出ている
    /// - Returns: 開いたときの読みの終わりを待つ Task（画面は待たない。テストはこれで終わりを待つ）
    @discardableResult
    func open() -> Task<Void, Never> {
        if let openTask {
            return openTask
        }
        let comparing = coordinator.refreshOnOpen()
        let task = Task { [weak self] in
            await comparing.value
            self?.finishLoading()
        }
        openTask = task
        return task
    }

    /// 説明の画面の「オンにする」（要件3.5。許可は求めない。未決定なら、係が needsPermission になって理由の画面が出る）
    func enable() async {
        await coordinator.setEnabled(true)
    }

    /// 許可の理由の画面の「続ける」（要件4.2・タスク15.2）
    ///
    /// 係の requestPermissionFromExplanation を呼ぶだけ。求めるのは、係が列の中で ON・未決定を確かめたときだけ
    /// （要件4.3・4.10）。答えは係の状態の変化として届き、購読で表示が変わる
    func continueToPermission() async {
        await coordinator.requestPermissionFromExplanation()
    }

    /// 許可の画面・仮の表示の「オフにする」（要件3.6・3.7。何も消さない）
    func disable() async {
        await coordinator.setEnabled(false)
    }

    // MARK: - 決め方（入出力の無い関数）

    /// 画面に出すものを決める
    /// - Parameters:
    ///   - state: 係の状態
    ///   - hasLoaded: 開いたときの読みが終わったか
    /// - Returns: off で読み終えていれば説明、まだなら読み込み中。needsPermission なら許可の画面（全写真なら仮の表示）。
    ///   ほかの off 以外は仮の表示。off 以外は待たない（問3）
    static func decideDisplay(state: SkyAlbumFeatureState, hasLoaded: Bool) -> Display {
        // default を書かない（状態の種類が増えたら、ここが組めなくなる＝出すものを決める合図）
        switch state {
        case .off:
            return hasLoaded ? .intro : .loading
        case let .needsPermission(authorization):
            // 全写真は係の決め方では来ない（来たら、ほかの off 以外と同じ仮の表示にする＝安全側）
            guard let kind = permissionDisplay(for: authorization) else {
                return .provisional
            }
            return .permission(kind)
        case .readyForInitialScan, .scanning, .idle, .albumMissing, .storeUnavailable:
            // 操作と件数の画面はタスク15.3 で置き換える
            return .provisional
        }
    }

    /// 許可の状態から、許可の画面の種類を決める（タスク15.2）
    /// - Parameter authorization: 全写真（読み書き）の許可の今の状態
    /// - Returns: 許可の画面の種類。全写真は nil（許可の画面を出さない）
    static func permissionDisplay(for authorization: SkyLibraryAuthorization) -> PermissionDisplay? {
        // default を書かない（許可の種類が増えたら、ここが組めなくなる）
        switch authorization {
        case .notDetermined: .rationale
        case .limited: .limited
        case .denied: .denied
        case .restricted: .restricted
        case .authorized: nil
        }
    }

    /// 許可の画面の中身を決める（タスク15.2。画面はこの順に並べるだけ）
    ///
    /// - 理由の画面：本文は説明の explainFullAccess（設計の文言の節）、「続ける」を押すと OS の許可の画面が出ること（要件4.1・4.2）、
    ///   許可しなくてもほかの機能は使えること（要件4.15）。操作は「続ける」
    /// - 限定・拒否：使えない理由と、設定アプリでの変え方（要件4.6・4.7・4.9）。操作は「設定アプリを開く」
    /// - 制限：制限されていることだけ（要件4.10。設定アプリの操作も「続ける」も出さない＝文言の型の restrictedReason の注釈）
    /// - 4 つとも、最後に「オフにする」（2026-12-05 の問1）
    /// - Parameter kind: 許可の画面の種類
    /// - Returns: 題・文・操作
    static func permissionContent(_ kind: PermissionDisplay) -> PermissionContent {
        // default を書かない（種類が増えたら、ここが組めなくなる）
        switch kind {
        case .rationale:
            PermissionContent(
                title: .permissionRationaleTitle,
                lines: [.explanation(.explainFullAccess), .text(.permissionNextHint), .text(.permissionOptionalNote)],
                actions: [.continueToPermission, .disable]
            )
        case .limited:
            PermissionContent(
                title: .unavailableTitle,
                lines: [.text(.limitedReason), .text(.settingsHowTo)],
                actions: [.openSettings, .disable]
            )
        case .denied:
            PermissionContent(
                title: .unavailableTitle,
                lines: [.text(.deniedReason), .text(.settingsHowTo)],
                actions: [.openSettings, .disable]
            )
        case .restricted:
            PermissionContent(
                title: .unavailableTitle,
                lines: [.text(.restrictedReason)],
                actions: [.disable]
            )
        }
    }

    /// 名前の文に渡す名前を決める
    /// - Parameters:
    ///   - current: 係の今の名前（写真アプリでの名前。まだ読んでいない・アルバムが無いときは nil）
    ///   - configured: 設定の決まった名前
    /// - Returns: 今の名前があればそれ、無ければ決まった名前
    static func decideAlbumName(current: String?, configured: String) -> String {
        current ?? configured
    }

    // MARK: - Private Methods

    /// 係の状態が変わった（流れてきた値で書き直す）
    private func follow(state: SkyAlbumFeatureState) {
        display = Self.decideDisplay(state: state, hasLoaded: hasLoaded)
    }

    /// 係の今の名前が変わった（流れてきた値で書き直す）
    private func follow(albumTitle: String?) {
        albumName = Self.decideAlbumName(current: albumTitle, configured: configuredAlbumTitle)
    }

    /// 開いたときの読みが終わった（読み込み中を外す。係の Task は終わっているので、今の状態は確定している）
    private func finishLoading() {
        hasLoaded = true
        display = Self.decideDisplay(state: coordinator.state, hasLoaded: true)
    }
}
