//
//  SkyAlbumHomeViewModel.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの最初の画面の状態（Kiro sky-photo-auto-album タスク15.1 の後半・要件3.2・3.3）
//
//  - 画面に出すものは 3 つ：読み込み中・説明の画面・仮の表示（Display）
//    - 読み込み中：係がまだ off で、この画面が開いたときの読みを終えていない間（2026-12-04 の問3 で利用者が決めた）
//    - 説明の画面：読み終えて off のとき（ON の操作より先に説明を出す・要件3.3。既定は OFF・要件3.2）
//    - 仮の表示：係が off 以外のとき。15.2・15.3 で置き換える（問2 で利用者が決めた）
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

/// 空写真の自動アルバムの最初の画面の状態（タスク15.1）
@MainActor
final class SkyAlbumHomeViewModel: ObservableObject {
    // MARK: - Types

    /// 画面に出すもの
    enum Display: Equatable {
        /// 読み込み中（係が off で、開いたときの読みがまだ終わっていない）
        case loading
        /// 説明の画面（読み終えて off）
        case intro
        /// 仮の表示（係が off 以外。15.2・15.3 で置き換える）
        case provisional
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

    /// 説明の画面の「オンにする」（要件3.5。許可は求めない。許可の理由の画面はタスク15.2）
    func enable() async {
        await coordinator.setEnabled(true)
    }

    /// 仮の表示の「オフにする」（要件3.6・3.7。何も消さない）
    func disable() async {
        await coordinator.setEnabled(false)
    }

    // MARK: - 決め方（入出力の無い関数）

    /// 画面に出すものを決める
    /// - Parameters:
    ///   - state: 係の状態
    ///   - hasLoaded: 開いたときの読みが終わったか
    /// - Returns: off 以外なら仮の表示（待たない）、off で読み終えていれば説明、まだなら読み込み中
    static func decideDisplay(state: SkyAlbumFeatureState, hasLoaded: Bool) -> Display {
        guard state == .off else {
            return .provisional
        }
        return hasLoaded ? .intro : .loading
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
