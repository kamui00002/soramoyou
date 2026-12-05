//
//  SkyAlbumHomeViewModel.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの最初の画面の状態（Kiro sky-photo-auto-album タスク15.1 の後半・タスク15.2・タスク15.3・
//  要件3.2・3.3・3.6〜3.9・4.1・4.2・4.5・4.6・4.7・4.9・4.10・5.1・5.12・5.14・6.4）
//
//  - 画面に出すものは 6 つ：読み込み中・説明の画面・許可の画面・初回の前の画面・件数の画面・仮の表示（Display）
//    - 読み込み中：係がまだ off で、この画面が開いたときの読みを終えていない間（2026-12-04 の問3 で利用者が決めた）
//    - 説明の画面：読み終えて off のとき（ON の操作より先に説明を出す・要件3.3。既定は OFF・要件3.2）
//    - 許可の画面：係が needsPermission のとき（タスク15.2）。未決定は理由の画面（OS の許可の画面の前に理由を出し、
//      「続ける」でだけ求める・要件4.1・4.2）、限定・拒否・制限はそれぞれの使えない画面（要件4.6・4.7・4.9・4.10）。
//      全写真は係の決め方では needsPermission にならないので、来たら仮の表示にする（安全側）
//    - 初回の前の画面：係が readyForInitialScan のとき（タスク15.3）。案内と「写真をスキャン」・「オフにする」（要件5.1・5.2）
//    - 件数の画面：係が idle のとき（タスク15.3）。記録の今の件数（この回の件数ではない）と「新しい写真を判定」・
//      「オフにする」・「記録を消す」（要件4.5・5.14・6.4・3.8・3.9）。最後の回が回し終えていれば、題に「判定が終わりました」を出す（要件5.12）
//    - 仮の表示：係がスキャン中・アルバムが消えた・記録が読めないとき。タスク15.4・タスク15.8 で置き換える
//  - 初回の前の画面と件数の画面の中身（題・並べる行・操作）も、入出力の無い関数（readyContent・overviewContent）で決める
//    （タスク15.3。どの件数・理由・注を出すかを、件数の表のテストと陽性対照で確かめるため）
//    - 件数の画面の行：空・保留・空ではない・判定できなかった（この 4 つは 0 枚でも出す）／判定できなかった理由ごとの件数
//      （1 枚以上の理由だけ・iCloud・読み込み・許可・途中の順）／判定できなかった写真が 1 枚以上なら、次にもう一度試すことの文／
//      iCloud にだけある写真が 1 枚以上なら、その注／まだ確かめていない写真（1 枚以上のとき）／オフにしても残ることの文（名前つき）。
//      0 枚の合計の行を出すこと・注を出す条件はタスク15.3 で Claudeが決めた
//    - 候補の確認と除外の一覧への入口は、行き先の画面と一緒にタスク15.6・タスク15.8 で足す（2026-12-05 の問3 で利用者が決めた）。
//      「もう一度ぜんぶ判定する」は、版が上がったときだけ知らせと一緒にタスク15.5 で出す（問1 で利用者が決めた）
//  - 終わった印は、係の最後の回（lastScan）の段階が completed のときだけ立てる（中断・止まったは立てない）。最後の回は、
//    次の回を始めたとき・オフ・記録の消去で消え、記録には残らない（アプリを閉じると消える）。画面を開き直しても、消えるまでは出る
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

/// 空写真の自動アルバムの最初の画面の状態（タスク15.1・タスク15.2・タスク15.3）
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
        /// 初回の前の画面（係が readyForInitialScan・タスク15.3）
        case readyToScan
        /// 件数の画面（係が idle・タスク15.3）。件数は記録の今の件数、finished は最後の回が回し終えたか
        case overview(SkyRecordCounts, finished: Bool)
        /// 仮の表示（係がスキャン中・アルバムが消えた・記録が読めない。タスク15.4・タスク15.8 で置き換える）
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

    /// 初回の前の画面と件数の画面に並べる行（タスク15.3）
    enum ScanLine: Hashable {
        /// 名前を含まない文（SkyAlbumCopy.text(_ key:)）
        case text(SkyAlbumCopy.Key)
        /// アルバムの名前を含む文（SkyAlbumCopy.text(_:albumName:)。名前は画面が ViewModel の albumName を渡す）
        case albumNameText(SkyAlbumCopy.AlbumNameKey)
        /// 区分の名前と枚数の行（名前は SkyAlbumCopy.text(_ key:)、枚数は CountKey.photoCount の文）
        case count(SkyAlbumCopy.Key, Int)
        /// 判定できなかった理由ごとの名前と枚数の行（count と同じ形。「判定できなかった」の下に下げて並べる）
        case reasonCount(SkyAlbumCopy.Key, Int)
        /// 数を 1 つ含む文（SkyAlbumCopy.text(_:count:)）
        case countText(SkyAlbumCopy.CountKey, Int)
    }

    /// 初回の前の画面と件数の画面の操作（タスク15.3）
    enum ScanAction: Hashable {
        /// 「写真をスキャン」（初回・要件5.1）
        case scan
        /// 「新しい写真を判定」（初回の後・要件5.14）
        case newPhotos
        /// 「オフにする」（要件3.6・3.7）
        case disable
        /// 「この端末の判定の記録を消す」（確定の確認を挟む・要件3.8・3.9）
        case erase
    }

    /// 初回の前の画面と件数の画面の中身（画面はこの順に並べる・タスク15.3）
    struct ScanContent: Equatable {
        /// 題のキー（nil なら題を出さない。ナビの題が本機能の名前）
        let title: SkyAlbumCopy.Key?
        /// 並べる行（この順）
        let lines: [ScanLine]
        /// 行の下に並べる操作（この順）
        let actions: [ScanAction]
    }

    // MARK: - Properties

    /// 今出すもの（係の状態と最後の回の写しと、開いたときの読みが終わったかで決める）
    @Published private(set) var display: Display

    /// 名前の文に渡すアルバムの名前（係の今の名前、無ければ設定の決まった名前）
    @Published private(set) var albumName: String

    /// 記録の消去の失敗（画面が失敗の窓を出す。nil なら出さない・タスク15.3）。
    /// 失敗すると係は storeUnavailable になって件数の画面ごと消えるので、表示と別に持つ
    @Published private(set) var eraseFailure: SkyAlbumError?

    /// 本機能の係
    private let coordinator: SkyAlbumCoordinator
    /// 設定の決まった名前（アルバムがまだ無いとき・係がまだ読んでいないときに使う）
    private let configuredAlbumTitle: String
    /// 係の状態の写し（作ったときに係から写し、あとは購読で流れてきた値だけで書き直す・タスク15.3）
    private var followedState: SkyAlbumFeatureState
    /// 係の最後の回の写し（followedState と同じ写し方・タスク15.3）
    private var followedLastScan: SkyScanProgress?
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
        // 状態と最後の回は、ここで 1 回だけ係から写す（あとは購読で流れてきた値だけで書き直し、係を読み直さない）
        followedState = coordinator.state
        followedLastScan = coordinator.lastScan
        display = Self.decideDisplay(state: coordinator.state, lastScan: coordinator.lastScan, hasLoaded: false)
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
        // 最後の回も追う（タスク15.3）。係は最後の回を入れた後に必ず状態を流すが、状態の購読の中で係の lastScan を
        // 読み直すと、この購読が無くても同じ結果になって確かめられないので、流れてきた値を写す
        coordinator.$lastScan
            .dropFirst()
            .sink { [weak self] lastScan in
                MainActor.assumeIsolated {
                    self?.follow(lastScan: lastScan)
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
    /// - 待つのは「読み込み中を外す」ためだけ。係が off 以外なら、待たずにもうその画面が出ている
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

    /// 許可の画面・初回の前の画面・件数の画面・仮の表示の「オフにする」（要件3.6・3.7。何も消さない）
    func disable() async {
        await coordinator.setEnabled(false)
    }

    /// 初回の前の画面の「写真をスキャン」（要件5.1・タスク15.3）。すぐ戻る
    ///
    /// 係の startScan(.initial) を呼ぶだけ（始めるかは係が列の中で決める）。進み具合と終わりは係の状態と最後の回の
    /// 変化として届き、購読で表示が変わる
    /// - Returns: 係が返した、列の操作を待つだけの Task（画面は待たない。テストはこれで終わりを待つ）
    @discardableResult
    func startInitialScan() -> Task<Void, Never> {
        coordinator.startScan(.initial)
    }

    /// 件数の画面の「新しい写真を判定」（要件5.14・タスク15.3）。すぐ戻る
    ///
    /// 係の startScan(.newPhotos) を呼ぶだけ（版が同じなら、対象は再スキャンと同じ＝SkyAlbumRules の scanTargets）
    /// - Returns: 係が返した、列の操作を待つだけの Task（画面は待たない。テストはこれで終わりを待つ）
    @discardableResult
    func judgeNewPhotos() -> Task<Void, Never> {
        coordinator.startScan(.newPhotos)
    }

    /// 件数の画面の「記録を消す」（確定の確認の後に呼ぶ・要件3.8・3.9・タスク15.3）
    ///
    /// 前の失敗を下ろしてから係の eraseRecords を呼び、返った失敗を持つ（nil＝消した）。消せたら係は off になり、
    /// 購読で説明の画面に戻る（消去の後は OFF に戻す＝タスク14.5 の利用者の決定）
    func eraseRecords() async {
        eraseFailure = nil
        eraseFailure = await coordinator.eraseRecords()
    }

    /// 消去の失敗の窓を閉じた（タスク15.3）
    func dismissEraseFailure() {
        eraseFailure = nil
    }

    // MARK: - 決め方（入出力の無い関数）

    /// 画面に出すものを決める
    /// - Parameters:
    ///   - state: 係の状態
    ///   - lastScan: 係の最後の回（タスク15.3。段階が completed のときだけ、件数の画面に終わった印を立てる）
    ///   - hasLoaded: 開いたときの読みが終わったか
    /// - Returns: off で読み終えていれば説明、まだなら読み込み中。needsPermission なら許可の画面（全写真なら仮の表示）。
    ///   readyForInitialScan なら初回の前の画面、idle なら件数の画面。ほかの off 以外は仮の表示。off 以外は待たない（問3）
    static func decideDisplay(state: SkyAlbumFeatureState, lastScan: SkyScanProgress?, hasLoaded: Bool) -> Display {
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
        case .readyForInitialScan:
            return .readyToScan
        case let .idle(counts):
            // 終わった印は回し終えた回だけ（中断・止まった・組めなかった回は立てない＝要件5.12 の「完了したら」）
            return .overview(counts, finished: lastScan?.phase == .completed)
        case .scanning, .albumMissing, .storeUnavailable:
            // スキャン中はタスク15.4、アルバムが消えたはタスク15.8、記録が読めないはタスク15.4 で置き換える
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

    /// 初回の前の画面の中身を決める（タスク15.3。画面はこの順に並べるだけ）
    ///
    /// 題なし（ナビの題が本機能の名前）・案内の文（「写真をスキャン」を押すと新しいものから順に判定する・要件5.1）。
    /// 操作は「写真をスキャン」と「オフにする」。記録を消す操作は置かない（記録の無い端末に消すボタンを出さないため・
    /// タスク15.3 で Claudeが決めた）
    /// - Returns: 題・行・操作
    static func readyContent() -> ScanContent {
        ScanContent(title: nil, lines: [.text(.initialScanHint)], actions: [.scan, .disable])
    }

    /// 件数の画面の中身を決める（タスク15.3。画面はこの順に並べるだけ）
    ///
    /// - 題：最後の回を回し終えていれば「判定が終わりました」（要件5.12）、そうでなければ題なし
    /// - 行：空・保留・空ではない・判定できなかった（合計）の 4 つは 0 枚でも出す（要件4.5・6.4）。
    ///   判定できなかった理由ごとの件数は、1 枚以上の理由だけを SkyPendingReason.allCases の順に出す（辞書は回さない＝順が決まらないため）。
    ///   判定できなかった写真が 1 枚以上なら次にもう一度試すことの文、iCloud にだけある写真が 1 枚以上なら、その注。
    ///   まだ確かめていない写真は 1 枚以上のときだけ（確かめる画面への入口はタスク15.6）。最後に、オフにしても残ることの文
    /// - 操作：「新しい写真を判定」・「オフにする」・「この端末の判定の記録を消す」（要件5.14・3.6・3.8）
    /// - Parameters:
    ///   - counts: 記録の今の件数（この回の件数ではない）
    ///   - finished: 最後の回を回し終えたか
    /// - Returns: 題・行・操作
    static func overviewContent(_ counts: SkyRecordCounts, finished: Bool) -> ScanContent {
        let pendingTotal = counts.pending.values.reduce(0, +)
        var lines: [ScanLine] = [
            .count(.skySectionTitle, counts.sky),
            .count(.holdSectionTitle, counts.hold),
            .count(.nonSkyLabel, counts.nonSky),
            .count(.pendingLabel, pendingTotal),
        ]
        for reason in SkyPendingReason.allCases {
            // 0 件の鍵は件数に入らない決め事だが、来ても出さない（1 枚以上の理由だけ）
            guard let count = counts.pending[reason], count >= 1 else {
                continue
            }
            lines.append(.reasonCount(SkyAlbumCopy.pendingReasonKey(reason), count))
        }
        if pendingTotal >= 1 {
            lines.append(.text(.pendingNote))
        }
        if let iCloudOnly = counts.pending[.iCloudOnly], iCloudOnly >= 1 {
            lines.append(.text(.iCloudOnlyNote))
        }
        if counts.awaitingReview >= 1 {
            lines.append(.countText(.awaitingReviewCount, counts.awaitingReview))
        }
        lines.append(.albumNameText(.disableNote))
        return ScanContent(
            title: finished ? .scanFinishedTitle : nil,
            lines: lines,
            actions: [.newPhotos, .disable, .erase]
        )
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

    /// 係の状態が変わった（流れてきた値を写して決め直す）
    private func follow(state: SkyAlbumFeatureState) {
        followedState = state
        redecide()
    }

    /// 係の最後の回が変わった（流れてきた値を写して決め直す・タスク15.3）
    private func follow(lastScan: SkyScanProgress?) {
        followedLastScan = lastScan
        redecide()
    }

    /// 係の今の名前が変わった（流れてきた値で書き直す）
    private func follow(albumTitle: String?) {
        albumName = Self.decideAlbumName(current: albumTitle, configured: configuredAlbumTitle)
    }

    /// 開いたときの読みが終わった（読み込み中を外す。写しは購読で今に合っているので、係を読み直さない）
    private func finishLoading() {
        hasLoaded = true
        redecide()
    }

    /// 写し（状態・最後の回）と読み終わりの印だけから、出すものを決め直す（決める口はここ 1 つ・タスク15.3）
    private func redecide() {
        display = Self.decideDisplay(state: followedState, lastScan: followedLastScan, hasLoaded: hasLoaded)
    }
}
