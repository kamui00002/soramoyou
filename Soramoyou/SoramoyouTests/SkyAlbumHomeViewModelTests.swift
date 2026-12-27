//
//  SkyAlbumHomeViewModelTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの最初の画面の状態（SkyAlbumHomeViewModel）のテスト（Kiro sky-photo-auto-album タスク15.1 の後半・
//  タスク15.2・タスク15.3・タスク15.4・タスク15.5・タスク15.8・要件3.2・3.3・3.5・3.6・3.8・3.9・4.1・4.2・4.4・4.5・4.6・4.7・4.9・4.10・
//  4.12・5.1・5.4〜5.6・5.8・5.12・5.14・6.4・8.8・8.13・8.22・9.1・9.11・10.7・12.4・12.5・12.7・12.9・2026-12-04 の問2・問3・
//  2026-12-05 の問1〜問3・2026-12-05 夜の問1・問2）
//
//  - 台本は N 場面（N1〜N24。N7〜N14 はタスク15.2 で足し、N2 の期待を理由の画面に直した。N15〜N20 はタスク15.3 で足し、
//    N3〜N7 の期待を初回の前の画面・件数の画面に直した。N21〜N24 はタスク15.4 で足し、表示の形〔終わり方・低電力〕と
//    N4 のスキャン中・N19 の記録が読めない画面・N16・N17 の押した直後の期待を直した）。偽物の写真ライブラリと記録で
//    組んだ本物の係に、ViewModel を載せて流し、場面ごとに決めた項目を見て、期待と違った項目の破れを「場面・項目：期待と違う」で
//    返す。本物では破れが空になることを見る（SkyRuleTable.holdProblems を通す）。期待は直に書く（本物と同じ計算で作らない）
//  - 許可の表（タスク15.2）：P 行（P1〜P5）は、係の needsPermission(許可の状態) をどの画面にするか。C 行（C1〜C4）は、
//    許可の画面の種類ごとの中身（題・文・操作）。N 場面は表示の種類だけを見るので、画面の中身（どの理由を出すか・
//    設定アプリの操作や「続ける」を出すか）はこの表でだけ確かめる。期待は直に書く
//  - 件数の表（タスク15.3・タスク15.4）：D 行（D1〜D16）は、係の状態と最後の回と低電力と押した後の印を、どの画面にするか
//    （最後の回の終わり方の写し・低電力は初回の前の画面だけ・押した後の印は初回の前と件数の画面だけ）。
//    H 行（H1〜H20）は、初回の前の画面・件数の画面・スキャン中・記録が読めない画面の中身（題・行・操作）。N 場面は件数を
//    表示の値として見るが、どの件数・理由・注・題・操作を並べるかはこの表でだけ確かめる（未処理の 4 つの理由・0 件の理由・
//    iCloud の注・候補 0 枚・この回の件数・温度の一時停止・止まった理由・低電力の行・「再開」の種類・記録の消去を出すか）。期待は直に書く
//    タスク15.6 で、まだ確かめていない写真が 1 枚以上の H3・H5・H15 の操作の先頭に、候補の確認への入口を足した
//    （D 行と N 場面は表示の種類だけを見るので変わらない。入口を押した後の画面の移り変わりは、このテストでは流れない）
//  - 片付け（タスク15.4）：ViewModel を手放した後、低電力の知らせの流れ（偽物の端末の状態の流れ）が上限つきで外れるか
//  - 見るのは、表示（開いた直後・読みの途中・読み終えた後・押した直後・スキャン中・操作の後）と名前・アルバムを読んだ回数・
//    許可を求めた回数・消去の失敗。
//    表示は ViewModel の持ち物（@Published）を読む。係の変化が購読で届かないと、操作の後の表示が変わらずに赤になる
//  - 「開いた直後」は open を呼んだ直後（主スレッドを手放す前）の表示。「読みの途中」は、開いたときの読みが終わっていないことを
//    偽物で保証してから読む表示（N3＝出口がアルバムを読むところで止める／N4＝開いたときの読みが、取り出しの前で止めた
//    スキャンの後ろに並ぶ）。どちらも、止めている間に主スレッドを手放してから読む
//  - 前提（N4）：スキャンを止めた後、係がスキャン中を写すまで待ってから ViewModel を作る（係の写しは流れの値より遅れて
//    主スレッドに乗るため。タスク14.3 のテストの揺れの直しと同じ考え）。写せなければ「前提」の項目が赤になる
//  - 陽性対照は SkyAlbumHomeViewModelPositiveControlTests（壊した ViewModel の写し）
//  - 前提（N20）：新しい写真の判定を回し終えてから ViewModel を作る（最後の回が回し終えた形を、作ったときに写すかを見る）。
//    回し終えられなければ「前提」の項目が赤になる
//  - 「押した直後」は、スキャンを始める操作（写真をスキャン・新しい写真を判定・再開）を呼んだ直後（主スレッドを手放す前）の表示を、
//    操作の順に並べたもの。「スキャン中」は、中断する場面（N21・N22）で 1 枚目の取り出しの前で止めている間に、場面の期待の表示に
//    なるまで上限つきで読み直した表示（係が始めたこと〔世代の確かめの後〕を見てから中断するため。期待に届かなければ上限のときの表示）
//  - 中断は、取り出しの前の口で止めている間に、台本の側（主スレッド）から ViewModel の pause を呼ぶ（口の中から ViewModel を呼ばない）。
//    取り出しの番号は偽物の写真ライブラリの通し番号なので、中断する場面は前置き・前の操作で取り出しの無い場面だけにする
//  - 低電力の切り替え（N24）は、偽物の端末の状態の send を Task.detached の中から呼ぶ（本物の OS の知らせは global queue で届く）。
//    送った後、場面の期待の表示になるまで上限つきで読み直す
//  - 限り：画面（SwiftUI の body）・説明の並び・設定画面の区画・「設定アプリを開く」で設定アプリが開くか・OS の許可の画面・
//    記録の消去の確定の確認の窓・消去の失敗の窓・本物の OS の低電力の知らせは、このテストでは流れない（シミュレーターで見る）。
//    off 以外の状態のうち、場面で通すのは idle・needsPermission（未決定・限定・拒否・制限）・readyForInitialScan・scanning・
//    storeUnavailable（N19＝記録を消せなかった・N23＝記録が読めない）だけ（albumMissing はタスク15.8 の N26〜N28 で流す。
//    今の N 場面の並びには入れていない）。
//    needsPermission(全写真) は係が出さないので、P5 の表だけで見る（場面では流れない）。
//    止まった回（D6・D7・D12）・組めなかった回（D2・D15）・温度の一時停止・空き容量の不足・許可の低下で止まった回は、
//    場面では流していない（表だけ）。中断した回は N21・N22 で流す
//  - 限り：メインの外で低電力の知らせを受けて落ちる作りは、陽性対照にしていない（落ちると XCTExpectFailure で受けられず、
//    テスト全体が止まるため）。N24 はメインの外から送るが、スレッドの違いで赤になる確かめではない
//  - タスク15.7 で足したこと：確定の結果の覚えの場面 N25（appliedScenes・項目に「結果の覚え」を足して見る）と、確定の結果の行の
//    H21〜H23（appliedRows）。どちらも今の並びには入れない（今の壊した作りを流さないため）。結果の覚えが消える時機は係（P33〜P38）で見る。
//    最初の画面が作ったときに係の結果の覚えを写すこと（確認の画面から戻った後・入り直した後に結果の文が出るかはここで決まる）と、
//    消えたことを写すことには、場面も陽性対照も無い（検証済みとは言わない）
//  - タスク15.8 で足したこと（どれも Claudeが決めた）：
//    - D9 の期待を、仮の表示からアルバムが消えた画面に直した（最後の回・押した後の印は見ない）
//    - H21・H22 の操作の期待に、追加済みの一覧への入口を足した（追加済みが 1 枚以上。先頭のスキャンの操作の後ろ）
//    - 一覧への入口とアルバムが消えた画面の中身の H 行 H24〜H28（manageRows）。入口は追加済み・除外がそれぞれ 1 枚以上のときだけ、
//      先頭のスキャンの操作（「新しい写真を判定」か「再開」）の後ろに、追加済み → 除外の順で出す
//    - 作り直しの窓の表 A1〜A8（SkyAlbumHomeRecreateTable）：係の recreateAlbum の返り値のうち、窓に出すもの
//      （許可の不足・作る口の失敗・取り消しだけ）
//    - アルバムが消えた場面 N26〜N28（missingScenes）：記録に ID（a01）がある ON の端末で、a01 を写真アプリで作ってから消した形で開く。
//      偽物はアルバムの番号を続きで振るので、作り直すと a02 になり、係の「作った」の分岐（記録と違う ID）を通る
//      （作らずに消えた形にすると、作り直しで記録と同じ a01 ができ、その分岐を通らない）。
//      項目に「作り直しの窓」を足した。この項目は今の N 場面でも比べる（今の場面は作り直さないので、nil どうしの比べ＝確かめになっていない）
//    - 新しい並び（manageRows・A 行・missingScenes）は、今の並びに入れない（今の壊した作りを流さないため。陽性対照の慣例）
//    - 限り：作り直しの間にボタンを押せないこと（isRecreating）・窓を閉じること（dismissRecreateFailure）・入口を押した後の画面の
//      移り変わりは、このテストでは流れない（シミュレーターで見る）
//  - タスク15.5 で足したこと（要件8.13・10.7・12.5・12.9。見ることの一覧は案で利用者が承認し、細かい形は Claudeが決めた）：
//    - 件数の画面に足すものの場面 N29〜N38（extrasScenes）。項目に「読み終えた後の足すもの」・「操作の後の足すもの」・
//      「写真の並びを読んだ回数」を足し、この場面だけで見る（checksExtras。今の N 場面では比べず、添え物の読みの終わりも待たない）。
//      「読み直さない」は、偽物の記録の大きさを操作ごとの直前に変え、画面が持つ値が新しいか古いかで見る（空どうしの緑にしない）。
//      同じ手の中で余分に読むこと（初めて開いたときの 2 回読み）は大きさでは分からないので、ほかの版の記録がある場面の
//      写真の並びを読んだ回数で見る（偽物がもう残している呼び出しから数える）
//    - 足すものの H 行 H29〜H37（extrasRows）と、知らせを出すかの V 行 V1〜V13（SkyAlbumHomeRescanOfferTable）。
//      件数の画面を渡す入力に足すものを足したが、テストの側にだけ「足すものなし」の既定値を付けたので、今の H 行は直していない
//    - 新しい並び（extrasScenes・extrasRows・V 行）は、今の並びに入れない（今の壊した作りを流さないため）
//    - 限り：添え物の読みの間に画面を閉じること・読みの答えが件数でなくなった後に届くこと・名前だけが変わったときの決め直し
//      （係は名前の後に必ず状態を流すので、抜けても同じになる見込み）は、場面を置いていない（検証済みとは言わない）。
//      行とボタンの見た目・読み上げ・本物の OS の低電力の知らせも、このテストでは流れない
//

import Foundation
@testable import Soramoyou
import XCTest

// MARK: - 画面の口

/// 最初の画面の状態の口（本物の ViewModel と、陽性対照の壊した ViewModel を、同じ台本に流す・タスク15.1）
@MainActor
protocol SkyAlbumHomeModelUnderTest: AnyObject {
    /// 今出すもの
    var display: SkyAlbumHomeViewModel.Display { get }
    /// 名前の文に渡すアルバムの名前
    var albumName: String { get }
    /// 記録の消去の失敗（タスク15.3）
    var eraseFailure: SkyAlbumError? { get }
    /// 画面を開いた
    @discardableResult
    func open() -> Task<Void, Never>
    /// 「オンにする」
    func enable() async
    /// 「続ける」（タスク15.2）
    func continueToPermission() async
    /// 「オフにする」
    func disable() async
    /// 「写真をスキャン」（タスク15.3）
    @discardableResult
    func startInitialScan() -> Task<Void, Never>
    /// 「新しい写真を判定」（タスク15.3）
    @discardableResult
    func judgeNewPhotos() -> Task<Void, Never>
    /// 確定の確認の後の「記録を消す」（タスク15.3）
    func eraseRecords() async
    /// 「中断」（タスク15.4）
    func pause() async
    /// 「再開」（タスク15.4。種類はボタンが持つ止まった回の種類）
    @discardableResult
    func resume(_ kind: SkyScanKind) -> Task<Void, Never>
    /// 係の最後の確定でアルバムに入っている写真の数（タスク15.7）
    var lastApplied: Int? { get }
    /// 作り直しの失敗の窓に出す失敗（タスク15.8。nil なら窓を出さない）
    var recreateFailure: SkyAlbumError? { get }
    /// 「アルバムを作り直す」（タスク15.8。作り直しの間の 2 回目は、走っている Task を返すだけ）
    @discardableResult
    func recreateAlbum() -> Task<Void, Never>
    /// 件数の画面に足すもの（タスク15.5）
    var overviewExtras: SkyAlbumHomeViewModel.OverviewExtras { get }
    /// 最後に始めた添え物の読みの Task（タスク15.5。まだ始めていなければ nil）
    var detailsTask: Task<Void, Never>? { get }
    /// 「もう一度ぜんぶ判定する」（タスク15.5）
    @discardableResult
    func rescan() -> Task<Void, Never>
}

extension SkyAlbumHomeViewModel: SkyAlbumHomeModelUnderTest {}

/// ViewModel を作る関数の形（係と、設定の決まった名前と、端末の状態の部品を受け取る。部品はタスク15.4 で足した）
typealias SkyAlbumHomeModelFactory = @MainActor (
    _ coordinator: SkyAlbumCoordinator, _ configuredAlbumTitle: String, _ conditions: any SkyDeviceConditionsProviding
) -> any SkyAlbumHomeModelUnderTest

// MARK: - 場面の型

/// N 場面の前置き（ViewModel を作る前に、係にさせておくこと）
enum SkyAlbumHomePreparation: Equatable {
    /// 何もしない（作った直後の係＝off・まだ何も読んでいない）
    case none
    /// 再スキャンを始め、1 枚目の取り出しの前で止め、係がスキャン中を写すまで待つ。
    /// 開いたときの読みは、このスキャンの後ろに並ぶ（「読みの途中」を読んでから放す）
    case scanHeld
    /// 新しい写真の判定を始め、回し終えるまで待つ（係の最後の回が回し終えた形のまま、ViewModel を作る・タスク15.3）
    case scanFinished
}

/// N 場面の操作（読み終えた後に、順に流す）
enum SkyAlbumHomeAction: Equatable {
    /// 「オンにする」
    case enable
    /// 「続ける」（タスク15.2）
    case continuePermission
    /// 「オフにする」
    case disable
    /// 「写真をスキャン」（タスク15.3。返った Task の終わりまで待つ）
    case scan
    /// 「新しい写真を判定」（タスク15.3。返った Task の終わりまで待つ）
    case newPhotos
    /// 確定の確認の後の「記録を消す」（タスク15.3）
    case erase
    /// 「写真をスキャン」を押し、1 枚目の取り出しの前で止めている間に「スキャン中」を読んでから「中断」を押す（タスク15.4。
    /// スキャンの終わりまで待つ）
    case scanThenPause
    /// 「新しい写真を判定」を押し、同じく 1 枚目の取り出しの前で「中断」を押す（タスク15.4）
    case newPhotosThenPause
    /// 「再開」（タスク15.4。種類は場面に書く＝画面がボタンの種類を渡すのと同じ口。返った Task の終わりまで待つ）
    case resume(SkyScanKind)
    /// 低電力モードを切り替える（タスク15.4。偽物の端末の状態の知らせを主スレッドの外から送り、期待の表示になるまで上限つきで読み直す）
    case lowPower(Bool)
    /// 流し手が係の apply([:]) を直に呼ぶ（確認の画面で確定した形・タスク15.7。返るまで待つ）
    case applyAll
    /// 「アルバムを作り直す」（タスク15.8。返った Task の終わりまで待つ）
    case recreate
    /// 「アルバムを作り直す」を、主スレッドを手放さずに続けて 2 回押す（タスク15.8。二度押し。返った 2 つの Task の終わりまで待つ。
    /// 間で待つと 1 回目が終わって印が下り、本物でも係を 2 回呼ぶので、間に await を挟まない）
    case recreateTwice
    /// 「もう一度ぜんぶ判定する」（タスク15.5。返った Task の終わりまで待つ）
    case rescan
}

/// N 場面で見る項目（破れの文に出す名前）
enum SkyAlbumHomeItem: String, CaseIterable {
    case premise = "前提"
    case atOpen = "開いた直後"
    case midRead = "読みの途中"
    case afterLoad = "読み終えた後"
    case atPress = "押した直後"
    case midScan = "スキャン中"
    case afterActions = "操作の後"
    case albumName = "名前"
    case albumReads = "アルバムを読んだ回数"
    case permissionRequests = "許可を求めた回数"
    case eraseFailure = "消去の失敗"
    /// 場面の後の ViewModel の確定の結果（結果の覚えの場面だけで見る・タスク15.7）
    case lastApplied = "結果の覚え"
    /// 場面の後の作り直しの失敗の窓（タスク15.8。どの場面でも見る。作り直さない場面は nil どうしの比べ）
    case recreateFailure = "作り直しの窓"
    /// 開いたときの読みと添え物の読みが終わった後の、件数の画面に足すもの（足すものの場面だけで見る・タスク15.5）
    case extrasAfterLoad = "読み終えた後の足すもの"
    /// 操作ごとの、添え物の読みまで終わった後の、件数の画面に足すもの（足すものの場面だけで見る・タスク15.5）
    case extrasAfterActions = "操作の後の足すもの"
    /// 偽物の写真ライブラリが写真の並びを読まれた回数（足すものの場面だけで見る・タスク15.5）
    case libraryReads = "写真の並びを読んだ回数"
}

/// N 場面の結果（と期待）
struct SkyAlbumHomeOutcome: Equatable {
    /// 前置きが整ったか（scanHeld：係がスキャン中のときに ViewModel を作れた。scanFinished：係の最後の回が回し終えた形のときに
    /// ViewModel を作れた。none：いつも true）
    let premise: Bool
    /// open を呼んだ直後の表示
    let atOpen: SkyAlbumHomeViewModel.Display
    /// 開いたときの読みが終わっていない間の表示（読みを止めた場面だけ。ほかは nil）
    let midRead: SkyAlbumHomeViewModel.Display?
    /// 開いたときの読みが終わった後の表示
    let afterLoad: SkyAlbumHomeViewModel.Display
    /// 操作ごとの、終わった後の表示（操作の順）
    let afterActions: [SkyAlbumHomeViewModel.Display]
    /// 場面の後の名前
    let albumName: String
    /// 偽物の写真ライブラリがアルバムを読まれた回数（係の refreshOnOpen が出口の準備でアルバムを読む）
    let albumReads: Int
    /// 偽物の写真ライブラリが全写真の許可を求められた回数
    let permissionRequests: Int
    /// 場面の後の記録の消去の失敗（タスク15.3。既定は無し）
    var eraseFailure: SkyAlbumError?
    /// スキャンを始める操作ごとの、押した直後（主スレッドを手放す前）の表示（操作の順・タスク15.4。既定は無し）
    var atPress: [SkyAlbumHomeViewModel.Display] = []
    /// 中断する場面で、1 枚目の取り出しの前で止めている間の表示（タスク15.4。ほかの場面は nil）
    var midScan: SkyAlbumHomeViewModel.Display?
    /// 場面の後の ViewModel の確定の結果（タスク15.7。既定は無し。結果の覚えの場面だけで見る）
    var lastApplied: Int?
    /// 場面の後の作り直しの失敗の窓（タスク15.8。既定は無し）
    var recreateFailure: SkyAlbumError?
    /// 読み終えた後の、件数の画面に足すもの（タスク15.5。足すものの場面だけで見る。ほかの場面は nil）
    var extrasAfterLoad: SkyAlbumHomeViewModel.OverviewExtras?
    /// 操作ごとの、終わった後の、件数の画面に足すもの（操作の順・タスク15.5。足すものの場面だけで見る。ほかの場面は空）
    var extrasAfterActions: [SkyAlbumHomeViewModel.OverviewExtras] = []
    /// 写真の並びを読まれた回数（タスク15.5。足すものの場面だけで見る。添え物の読みは、ほかの版の記録が 1 件以上あるときだけ 1 回読む。
    /// スキャンと確定も 1 回ずつ読む）
    var libraryReads = 0
}

/// N 場面の 1 つ
struct SkyAlbumHomeScene {
    let code: String
    let title: String
    /// 全写真の許可の状態
    let authorization: SkyLibraryAuthorization
    /// はじめの状態の行
    let storeState: SkyAlbumStoreState
    /// 写真アプリにある専用アルバム（a01）の名前。nil ならアルバムを作らない
    let albumTitle: String?
    /// 前置き
    let preparation: SkyAlbumHomePreparation
    /// 開いたときの読みのうち、出口がアルバムを読むところで止めるか（止めている間の表示を「読みの途中」で見る）
    let holdsAlbumRead: Bool
    /// open を呼ぶ回数（2 回目からは、1 回目の直後に続けて呼ぶ）
    let opens: Int
    /// 読み終えた後に流す操作
    let actions: [SkyAlbumHomeAction]
    /// 全写真の許可を求めたときの答え（未決定のときだけ使う。既定は偽物と同じ全写真・タスク15.2）
    var requestResult: SkyLibraryAuthorization = .authorized
    /// 記録を消すときに偽物の記録が投げるエラー（既定は投げない・タスク15.3）
    var eraseError: SkyAlbumError?
    /// 状態の行を読むときに偽物の記録が投げるエラー（既定は投げない・タスク15.4。記録が読めない端末）
    var loadStateError: SkyAlbumError?
    /// 偽物の端末の状態の、はじめの低電力モード（既定はオフ・タスク15.4）
    var lowPowerAtStart = false
    /// 真なら、結果の覚えの項目も見る（結果の覚えの場面だけ・タスク15.7。今の N 場面は変わらない）
    var checksLastApplied = false
    /// 真なら、albumTitle の名前でアルバム（a01）を写真アプリで作ってから消す（既定は消さない・タスク15.8。albumTitle が nil なら何もしない）。
    /// 偽物はアルバムの番号を続きで振るので、作り直すと a02 になる（係の「作った」の分岐＝記録と違う ID を通す）
    var albumDeleted = false
    /// 真なら、偽物の写真ライブラリのアルバムを作る口が断る（createFailed(other)・既定は断らない・タスク15.8）
    var createFails = false
    /// はじめの写真の記録（既定は無し・タスク15.5）
    var records: [SkyPhotoRecord] = []
    /// iCloud にしか無い写真（判定用の画像を取り出せない・既定は無し・タスク15.5）
    var inCloudOnly: [SkyPhotoID] = []
    /// 記録に書くときに偽物の記録が投げるエラー（既定は投げない・タスク15.5）
    var commitError: SkyAlbumError?
    /// 真なら、件数の画面に足すものと写真の並びを読んだ回数も見る（足すものの場面だけ・タスク15.5。今の N 場面は変わらない）。
    /// 偽物の記録の大きさを、開く前と、操作ごとの直前に変える（storageBytes(_:)）。添え物の読みの終わりも待つ
    var checksExtras = false
    let expected: SkyAlbumHomeOutcome

    /// 破れの文に出す名前
    var label: String {
        "\(code) \(title)"
    }
}

// MARK: - 台本

/// N 場面の台本（場面の表と流し手・タスク15.1 の後半）
enum SkyAlbumHomeScript {
    private typealias Script = SkyAlbumCoordinatorScript
    private typealias OpenScript = SkyAlbumCoordinatorOpenScript
    private typealias Table = SkyAlbumHomeOverviewTable

    /// 本物の ViewModel
    static let real: SkyAlbumHomeModelFactory = { coordinator, configuredAlbumTitle, conditions in
        SkyAlbumHomeViewModel(coordinator: coordinator, configuredAlbumTitle: configuredAlbumTitle, conditions: conditions)
    }

    /// 写真アプリで変えられた名前（決まった名前と違える）
    static let renamedTitle = OpenScript.renamedTitle

    /// 設定の決まった名前（ViewModel に渡す）
    static let decidedTitle = Script.albumTitle

    /// 偽物の写真ライブラリの 2 枚（p01・p02）を空と判定した後の件数（記録が無い端末から判定したとき。確認待ちは 2 枚・タスク15.3）
    static let scannedCounts = SkyAlbumCoordinatorTables.counts(sky: 2, awaitingReview: 2)

    /// 1 枚目の取り出しの前で中断した後の件数（p01 が途中で止まった記録だけ・タスク15.4）
    static let pausedCounts = SkyAlbumCoordinatorTables.counts(pending: [.interrupted: 1])

    /// 記録の無い端末から 2 枚（p01・p02）を対象に始めた形（係が最初の窓の前に出す進み具合・タスク15.4）
    static func startedRound(_ kind: SkyScanKind) -> SkyScanProgress {
        SkyScanProgress(kind: kind, total: 2, judged: 0, sky: 0, hold: 0, nonSky: 0, pending: [:], phase: .running)
    }

    /// 1 枚目の取り出しの前で中断した回（p01 が途中で止まった・p02 はまだ・係の S9 と同じ形・タスク15.4）
    static func pausedRound(_ kind: SkyScanKind) -> SkyScanProgress {
        SkyScanProgress(
            kind: kind, total: 2, judged: 0, sky: 0, hold: 0, nonSky: 0, pending: [.interrupted: 1], phase: .pausedByUser
        )
    }

    /// ほかの版で空と判定した写真の記録（関係なし・未決・タスク15.5）
    static func olderRecord(_ number: Int) -> SkyPhotoRecord {
        SkyFixture.record(number, SkyFixture.judged(.sky, version: SkyFixture.olderVersion))
    }

    /// 足すものの場面で、偽物の記録が返す大きさ（タスク15.5。0 は開く前、1 からは、その番号の操作の直前に変えた値）。
    /// 番号ごとに違うので、画面が持つ大きさで、いつ読んだ答えかが分かる（0 バイトは使わない＝既定の値と見分けるため）。
    /// 台の設定と判定の版は自動追加のスイッチを出す形なので、大きさを読めた所では offersAutoAdd も true になる（タスク21.4）
    static func storageBytes(_ step: Int) -> Int64 {
        1000 + Int64(step)
    }

    /// 全部の場面（N1〜N24）
    static let allScenes: [SkyAlbumHomeScene] = [
        // N1（問3）記録の無い端末で開く：読み終えるまで読み込み中、読み終えたら説明（既定は OFF・要件3.2・3.3）
        SkyAlbumHomeScene(
            code: "N1", title: "記録の無い端末で開く", authorization: .notDetermined, storeState: .initial, albumTitle: nil,
            preparation: .none, holdsAlbumRead: false, opens: 1, actions: [],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .intro, afterActions: [], albumName: decidedTitle,
                albumReads: 0, permissionRequests: 0
            )
        ),
        // N2（要件3.5・4.1・タスク15.2 で期待を直した）未決定の端末で、説明で「オンにする」：許可の理由の画面になる。
        // 許可はまだ求めない（求めるのは「続ける」だけ）
        SkyAlbumHomeScene(
            code: "N2", title: "説明でオンにする", authorization: .notDetermined, storeState: .initial, albumTitle: nil,
            preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.enable],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .intro, afterActions: [.permission(.rationale)],
                albumName: decidedTitle, albumReads: 0, permissionRequests: 0
            )
        ),
        // N3（問3・名前）ON の端末で開き、アルバムを読むところで止める：止めている間も読み込み中（off のまま・まだ読んでいない）。
        // 読み終えたら件数の画面（記録が無いので全部 0・まだ回していないので終わった印なし・タスク15.3 で期待を直した）で、
        // 名前は写真アプリでの今の名前
        SkyAlbumHomeScene(
            code: "N3", title: "ON の端末で開いて読みを止める", authorization: .authorized, storeState: OpenScript.onState,
            albumTitle: renamedTitle, preparation: .none, holdsAlbumRead: true, opens: 1, actions: [],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: .loading, afterLoad: .overview(.zero, ending: nil),
                afterActions: [], albumName: renamedTitle, albumReads: 1, permissionRequests: 0
            )
        ),
        // N4（問3・要件5.4）スキャン中に開く：係がもう off 以外なので、開いたときの読み（スキャンの後ろに並ぶ）を待たずに
        // スキャン中（再スキャン・対象 2 枚・まだ判定 0 枚。タスク15.4 で期待を直した）。
        // 放したスキャンを回し終えたら、件数の画面に終わった印つきで出る（タスク15.3 で期待を直した。最後の回は購読で写す）
        SkyAlbumHomeScene(
            code: "N4", title: "スキャン中に開く", authorization: .authorized, storeState: OpenScript.onState,
            albumTitle: renamedTitle, preparation: .scanHeld, holdsAlbumRead: false, opens: 1, actions: [],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .scanning(startedRound(.rescan)), midRead: .scanning(startedRound(.rescan)),
                afterLoad: .overview(scannedCounts, ending: .finished), afterActions: [], albumName: renamedTitle,
                albumReads: 1, permissionRequests: 0
            )
        ),
        // N5（問2・問3・要件3.6）ON の端末で開いて件数の画面で「オフにする」：説明に戻る（読み込み中に戻らない）。名前は残る
        SkyAlbumHomeScene(
            code: "N5", title: "件数の画面でオフにする", authorization: .authorized, storeState: OpenScript.onState,
            albumTitle: renamedTitle, preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.disable],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .overview(.zero, ending: nil),
                afterActions: [.intro], albumName: renamedTitle, albumReads: 1, permissionRequests: 0
            )
        ),
        // N6（タスク14.4 の申し送り）続けて 2 回開く：係の refreshOnOpen は 1 回だけ（アルバムを読むのは 1 回）
        SkyAlbumHomeScene(
            code: "N6", title: "続けて 2 回開く", authorization: .authorized, storeState: OpenScript.onState,
            albumTitle: renamedTitle, preparation: .none, holdsAlbumRead: false, opens: 2, actions: [],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .overview(.zero, ending: nil),
                afterActions: [], albumName: renamedTitle, albumReads: 1, permissionRequests: 0
            )
        ),
        // N7〜N14 はタスク15.2（許可の画面）。N13 のほかは記録の無い端末で始めるので、開いたときは置き場が無く、
        // off のまま説明になる（タスク15.1 の問7 の直しのまま）
        // N7（要件4.1・4.2）オン→理由の画面で「続ける」→全写真を許可：初回の前の画面（タスク15.3 で期待を直した）。求めたのは 1 回
        SkyAlbumHomeScene(
            code: "N7", title: "続けるで全写真を許可", authorization: .notDetermined, storeState: .initial,
            albumTitle: nil, preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.enable, .continuePermission],
            requestResult: .authorized,
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .intro,
                afterActions: [.permission(.rationale), .readyToScan(ending: nil, lowPower: false)], albumName: decidedTitle,
                albumReads: 0,
                permissionRequests: 1
            )
        ),
        // N8（要件4.6・4.7）オン→「続ける」→限定を選ぶ：限定の画面。求めたのは 1 回
        SkyAlbumHomeScene(
            code: "N8", title: "続けるで限定を選ぶ", authorization: .notDetermined, storeState: .initial,
            albumTitle: nil, preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.enable, .continuePermission],
            requestResult: .limited,
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .intro,
                afterActions: [.permission(.rationale), .permission(.limited)], albumName: decidedTitle, albumReads: 0,
                permissionRequests: 1
            )
        ),
        // N9（要件4.9）オン→「続ける」→許可しない：拒否の画面。求めたのは 1 回
        SkyAlbumHomeScene(
            code: "N9", title: "続けるで許可しない", authorization: .notDetermined, storeState: .initial,
            albumTitle: nil, preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.enable, .continuePermission],
            requestResult: .denied,
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .intro,
                afterActions: [.permission(.rationale), .permission(.denied)], albumName: decidedTitle, albumReads: 0,
                permissionRequests: 1
            )
        ),
        // N10（要件4.6・4.7）限定の端末でオン：理由の画面を出さず限定の画面。求めない
        SkyAlbumHomeScene(
            code: "N10", title: "限定の端末でオンにする", authorization: .limited, storeState: .initial, albumTitle: nil,
            preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.enable],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .intro, afterActions: [.permission(.limited)],
                albumName: decidedTitle, albumReads: 0, permissionRequests: 0
            )
        ),
        // N11（要件4.9）拒否の端末でオン：拒否の画面。求めない
        SkyAlbumHomeScene(
            code: "N11", title: "拒否の端末でオンにする", authorization: .denied, storeState: .initial, albumTitle: nil,
            preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.enable],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .intro, afterActions: [.permission(.denied)],
                albumName: decidedTitle, albumReads: 0, permissionRequests: 0
            )
        ),
        // N12（要件4.10）制限の端末でオン：制限の画面。求めない
        SkyAlbumHomeScene(
            code: "N12", title: "制限の端末でオンにする", authorization: .restricted, storeState: .initial, albumTitle: nil,
            preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.enable],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .intro, afterActions: [.permission(.restricted)],
                albumName: decidedTitle, albumReads: 0, permissionRequests: 0
            )
        ),
        // N13（要件4.4・設計の「ON・未決定」）ON・未決定の端末で開く（プライバシーのリセットの後など）：読み終えたら理由の画面。
        // 開いただけでは求めない。全写真でないので、開いたときにアルバムを読まない（名前は設定の決まった名前）
        SkyAlbumHomeScene(
            code: "N13", title: "ON・未決定の端末で開く", authorization: .notDetermined, storeState: OpenScript.onState,
            albumTitle: renamedTitle, preparation: .none, holdsAlbumRead: false, opens: 1, actions: [],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .permission(.rationale), afterActions: [],
                albumName: decidedTitle, albumReads: 0, permissionRequests: 0
            )
        ),
        // N14（要件3.6・2026-12-05 の問1）理由の画面で「オフにする」：説明に戻る。求めない
        SkyAlbumHomeScene(
            code: "N14", title: "理由の画面でオフにする", authorization: .notDetermined, storeState: .initial,
            albumTitle: nil, preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.enable, .disable],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .intro,
                afterActions: [.permission(.rationale), .intro], albumName: decidedTitle, albumReads: 0,
                permissionRequests: 0
            )
        ),
        // N15〜N20 はタスク15.3（初回の前の画面・件数の画面）
        // N15（要件5.1）ON・全写真・初回の前の端末で開く：読み終えたら初回の前の画面。アルバムがまだ無いので読まない
        // （名前は設定の決まった名前）
        SkyAlbumHomeScene(
            code: "N15", title: "初回の前の端末で開く", authorization: .authorized, storeState: Script.on(.authorized),
            albumTitle: nil, preparation: .none, holdsAlbumRead: false, opens: 1, actions: [],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .readyToScan(ending: nil, lowPower: false),
                afterActions: [], albumName: decidedTitle, albumReads: 0, permissionRequests: 0
            )
        ),
        // N16（要件5.1・5.12）初回の前の画面で「写真をスキャン」：押した直後は押した後の準備（タスク15.4 で足した）。
        // 回し終えたら件数の画面に終わった印つきで出る
        SkyAlbumHomeScene(
            code: "N16", title: "初回の前の画面で写真をスキャン", authorization: .authorized,
            storeState: Script.on(.authorized), albumTitle: nil, preparation: .none, holdsAlbumRead: false, opens: 1,
            actions: [.scan],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .readyToScan(ending: nil, lowPower: false),
                afterActions: [.overview(scannedCounts, ending: .finished)], albumName: decidedTitle, albumReads: 0,
                permissionRequests: 0, atPress: [.starting]
            )
        ),
        // N17（要件5.14・5.12）件数の画面で「新しい写真を判定」：押した直後は押した後の準備（タスク15.4 で足した）。
        // 回し終えたら件数の画面に終わった印つきで出る（件数は記録の今の件数）
        SkyAlbumHomeScene(
            code: "N17", title: "件数の画面で新しい写真を判定", authorization: .authorized, storeState: OpenScript.onState,
            albumTitle: renamedTitle, preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.newPhotos],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .overview(.zero, ending: nil),
                afterActions: [.overview(scannedCounts, ending: .finished)], albumName: renamedTitle, albumReads: 1,
                permissionRequests: 0, atPress: [.starting]
            )
        ),
        // N18（要件3.8・3.9・2026-12-05 の問2）件数の画面で記録を消す：説明に戻る（消去の後は OFF に戻す＝タスク14.5 の決定）。
        // 係が今の名前を消すので、名前は設定の決まった名前。失敗なし
        SkyAlbumHomeScene(
            code: "N18", title: "件数の画面で記録を消す", authorization: .authorized, storeState: OpenScript.onState,
            albumTitle: renamedTitle, preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.erase],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .overview(.zero, ending: nil),
                afterActions: [.intro], albumName: decidedTitle, albumReads: 1, permissionRequests: 0,
                eraseFailure: nil
            )
        ),
        // N19（要件3.9）記録を消せない端末で記録を消す：係は storeUnavailable(書けない) になって記録が読めない画面
        // （タスク15.4 で期待を直した）。失敗を持つ（窓は最初の画面が出す）。記録も覚えも前のままなので、名前は写真アプリでの今の名前
        SkyAlbumHomeScene(
            code: "N19", title: "記録を消せない端末で記録を消す", authorization: .authorized, storeState: OpenScript.onState,
            albumTitle: renamedTitle, preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.erase],
            eraseError: .saveFailed,
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .overview(.zero, ending: nil),
                afterActions: [.storeUnavailable(.saveFailed)], albumName: renamedTitle, albumReads: 1, permissionRequests: 0,
                eraseFailure: .saveFailed
            )
        ),
        // N20（要件5.12）新しい写真の判定を回し終えた後に開く（開き直しの形）：作ったときに最後の回を写すので、開いた直後から
        // 終わった印つきの件数の画面（係はもう idle なので読み込み中にしない）。読み終えた後もそのまま
        SkyAlbumHomeScene(
            code: "N20", title: "判定を回し終えた後に開く", authorization: .authorized, storeState: OpenScript.onState,
            albumTitle: renamedTitle, preparation: .scanFinished, holdsAlbumRead: false, opens: 1, actions: [],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .overview(scannedCounts, ending: .finished), midRead: nil,
                afterLoad: .overview(scannedCounts, ending: .finished), afterActions: [], albumName: renamedTitle,
                albumReads: 1, permissionRequests: 0
            )
        ),
        // N21〜N24 はタスク15.4（スキャン中・中断と再開・記録が読めない画面・低電力の行）
        // N21（要件5.4〜5.6・5.8）初回の前の画面で「写真をスキャン」→1 枚目の前で「中断」→「再開」：押した直後は押した後の準備、
        // 止めている間はスキャン中（初回・対象 2 枚・判定 0 枚）、中断の後は初回の前の画面に「中断しました」とこの回の件数
        // （途中 1 枚）、再開で初回を始め直して回し終えると、件数の画面に終わった印つきで出る
        SkyAlbumHomeScene(
            code: "N21", title: "初回の前で中断して再開", authorization: .authorized, storeState: Script.on(.authorized),
            albumTitle: nil, preparation: .none, holdsAlbumRead: false, opens: 1,
            actions: [.scanThenPause, .resume(.initial)],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .readyToScan(ending: nil, lowPower: false),
                afterActions: [
                    .readyToScan(ending: .paused(pausedRound(.initial)), lowPower: false),
                    .overview(scannedCounts, ending: .finished),
                ],
                albumName: decidedTitle, albumReads: 0, permissionRequests: 0,
                atPress: [.starting, .starting], midScan: .scanning(startedRound(.initial))
            )
        ),
        // N22（要件5.6・5.8・5.14）件数の画面で「新しい写真を判定」→1 枚目の前で「中断」→「再開」：中断の後は件数の画面
        // （記録の今の件数＝途中 1 枚）に「中断しました」。再開は新しい写真の種類で始め直し（初回で始めると係は始めない）、
        // 回し終えると終わった印つき
        SkyAlbumHomeScene(
            code: "N22", title: "件数の画面で中断して再開", authorization: .authorized, storeState: OpenScript.onState,
            albumTitle: renamedTitle, preparation: .none, holdsAlbumRead: false, opens: 1,
            actions: [.newPhotosThenPause, .resume(.newPhotos)],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .overview(.zero, ending: nil),
                afterActions: [
                    .overview(pausedCounts, ending: .paused(pausedRound(.newPhotos))),
                    .overview(scannedCounts, ending: .finished),
                ],
                albumName: renamedTitle, albumReads: 1, permissionRequests: 0,
                atPress: [.starting, .starting], midScan: .scanning(startedRound(.newPhotos))
            )
        ),
        // N23（要件3.9・P9）記録が読めない端末で開いて記録を消す：読み終えたら記録が読めない画面（読めない）。
        // 消すと説明に戻る（消去の後は OFF）。状態の行が読めないので、開いたときにアルバムを読まない（名前は設定の決まった名前）
        SkyAlbumHomeScene(
            code: "N23", title: "記録が読めない端末で記録を消す", authorization: .authorized, storeState: OpenScript.onState,
            albumTitle: renamedTitle, preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.erase],
            loadStateError: .storeUnreadable,
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .storeUnavailable(.storeUnreadable),
                afterActions: [.intro], albumName: decidedTitle, albumReads: 0, permissionRequests: 0, eraseFailure: nil
            )
        ),
        // N24（要件12.5）低電力の端末で初回の前の画面を開き、低電力を切る→入れる：読み終えたら低電力の行つき、
        // 切ると行が消え、入れると行が出る（知らせで決め直す）
        SkyAlbumHomeScene(
            code: "N24", title: "低電力を切り替える", authorization: .authorized, storeState: Script.on(.authorized),
            albumTitle: nil, preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.lowPower(false), .lowPower(true)],
            lowPowerAtStart: true,
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .readyToScan(ending: nil, lowPower: true),
                afterActions: [.readyToScan(ending: nil, lowPower: false), .readyToScan(ending: nil, lowPower: true)],
                albumName: decidedTitle, albumReads: 0, permissionRequests: 0
            )
        ),
    ]

    /// 確定の結果の覚えの場面（N25・タスク15.7）。今の N 場面の並び（allScenes）には入れない（今の壊した作りを流さないため）
    static let appliedScenes: [SkyAlbumHomeScene] = [
        // N25（要件8.20・問3）N20 の形（新しい写真の判定を回し終えた後に開く）で、確定して p01・p02 を入れる：件数が追加済み 2 枚に
        //   変わり（終わった印はそのまま）、ViewModel が係の結果の覚え 2 を写す。アルバムは開いたときに 1 回・確定で 2 回読む
        SkyAlbumHomeScene(
            code: "N25", title: "確定で入れると最初の画面に結果が出る", authorization: .authorized, storeState: OpenScript.onState,
            albumTitle: renamedTitle, preparation: .scanFinished, holdsAlbumRead: false, opens: 1, actions: [.applyAll],
            checksLastApplied: true,
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .overview(scannedCounts, ending: .finished), midRead: nil,
                afterLoad: .overview(scannedCounts, ending: .finished),
                afterActions: [.overview(SkyAlbumCoordinatorTables.counts(sky: 2, added: 2), ending: .finished)],
                albumName: renamedTitle, albumReads: 3, permissionRequests: 0, lastApplied: 2
            )
        ),
    ]

    /// アルバムが消えた場面（N26〜N28・タスク15.8）。今の N 場面の並び（allScenes）には入れない（今の壊した作りを流さないため）。
    /// どれも、記録に ID（a01）がある ON・全写真・初回スキャン済みの端末で、a01 を写真アプリで作ってから消した形で開く
    /// （開いたときの比べで消えたと分かり、アルバムを 1 回読む。記録は無いので件数は全部 0。名前は、開く前に消したので
    /// 写真アプリでの名前を読まず、設定の決まった名前）。どれも Claudeが決めた
    static let missingScenes: [SkyAlbumHomeScene] = [
        // N26（要件8.8・8.22）開くとアルバムが消えた画面、「アルバムを作り直す」で作り直すと件数の画面（記録が無いので全部 0・
        //   最後の回が無いので終わった印なし）。窓は出さない。アルバムは開いたときに 1 回・作り直しで記録の ID（a01）を 1 回読み、
        //   無いので a02 を作る（係の「作った」の分岐）。名前は作ったアルバムの名前＝設定の決まった名前
        SkyAlbumHomeScene(
            code: "N26", title: "消えたアルバムを作り直す", authorization: .authorized, storeState: OpenScript.onState,
            albumTitle: decidedTitle, preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.recreate],
            albumDeleted: true,
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .albumMissing,
                afterActions: [.overview(.zero, ending: nil)], albumName: decidedTitle, albumReads: 2, permissionRequests: 0
            )
        ),
        // N27（要件8.9）「アルバムを作り直す」を続けて 2 回押す：係の作り直しは 1 回だけ（アルバムを読んだ回数で見る。
        //   2 回呼ぶと、2 回目は作った a02 を読むので 3 回になる）。表示と窓は N26 と同じ
        SkyAlbumHomeScene(
            code: "N27", title: "作り直しを続けて 2 回押す", authorization: .authorized, storeState: OpenScript.onState,
            albumTitle: decidedTitle, preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.recreateTwice],
            albumDeleted: true,
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .albumMissing,
                afterActions: [.overview(.zero, ending: nil)], albumName: decidedTitle, albumReads: 2, permissionRequests: 0
            )
        ),
        // N28（要件8.9）作る口が断る：係はアルバムが消えた状態のまま（表示はアルバムが消えた画面のまま）で、作り直しの窓に
        //   作る口の失敗（createFailed(other)）を出す。アルバムを読むのは N26 と同じ 2 回（作る前の読み）
        SkyAlbumHomeScene(
            code: "N28", title: "作る口が断る", authorization: .authorized, storeState: OpenScript.onState,
            albumTitle: decidedTitle, preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.recreate],
            albumDeleted: true, createFails: true,
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .albumMissing,
                afterActions: [.albumMissing], albumName: decidedTitle, albumReads: 2, permissionRequests: 0,
                recreateFailure: .createFailed(.other)
            )
        ),
    ]

    /// 件数の画面に足すものの場面（N29〜N38・タスク15.5）。今の N 場面の並び（allScenes）には入れない（今の壊した作りを流さないため）。
    /// 大きさは storageBytes(_:) で、いつ読んだ答えかを見る。写真の並びを読んだ回数は、添え物の読みが余分に走らないかも見る
    /// （どの場面も Claudeが決めた。見ることの一覧は案で利用者が承認した）
    static let extrasScenes: [SkyAlbumHomeScene] = [
        // N29（要件10.7・12.9）2 枚ともほかの版の端末で開く → 知らせ・名前・大きさが出る。「もう一度ぜんぶ判定する」を押した直後は
        //   押した後の準備で、回し終えると知らせが消え、大きさは読み直した値になる。
        //   写真の並びは、開いたときの添え物で 1 回・再スキャンで 1 回（後の添え物は、ほかの版の記録が無いので読まない）
        SkyAlbumHomeScene(
            code: "N29", title: "もう一度ぜんぶ判定する", authorization: .authorized, storeState: OpenScript.onState,
            albumTitle: renamedTitle, preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.rescan],
            records: [olderRecord(1), olderRecord(2)], checksExtras: true,
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .overview(scannedCounts, ending: nil),
                afterActions: [.overview(scannedCounts, ending: .finished)], albumName: renamedTitle, albumReads: 1,
                permissionRequests: 0, atPress: [.starting],
                extrasAfterLoad: Table.extras(offersRescan: true, albumTitle: renamedTitle, storageBytes: storageBytes(0), offersAutoAdd: true),
                extrasAfterActions: [Table.extras(albumTitle: renamedTitle, storageBytes: storageBytes(1), offersAutoAdd: true)],
                libraryReads: 2
            )
        ),
        // N30（案の罠3・案で利用者が承認した制限）p02 は iCloud にだけあって判定し直せない：再スキャンを回し終えた直後は、ほかの版の
        //   p02 が残っていても知らせを出さない。続けて「新しい写真を判定」を回し終えると、また知らせが出る。
        //   写真の並びは、添え物で 3 回・スキャンで 2 回（新しい写真の対象は 0 枚）
        SkyAlbumHomeScene(
            code: "N30", title: "判定し直せない写真が残る", authorization: .authorized, storeState: OpenScript.onState,
            albumTitle: renamedTitle, preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.rescan, .newPhotos],
            records: [olderRecord(1), olderRecord(2)], inCloudOnly: [SkyFixture.photo(2)], checksExtras: true,
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .overview(scannedCounts, ending: nil),
                afterActions: [.overview(scannedCounts, ending: .finished), .overview(scannedCounts, ending: .finished)],
                albumName: renamedTitle, albumReads: 1, permissionRequests: 0, atPress: [.starting, .starting],
                extrasAfterLoad: Table.extras(offersRescan: true, albumTitle: renamedTitle, storageBytes: storageBytes(0), offersAutoAdd: true),
                extrasAfterActions: [
                    Table.extras(albumTitle: renamedTitle, storageBytes: storageBytes(1), offersAutoAdd: true),
                    Table.extras(offersRescan: true, albumTitle: renamedTitle, storageBytes: storageBytes(2), offersAutoAdd: true),
                ],
                libraryReads: 5
            )
        ),
        // N31（案の穴2）新しい写真の判定を回し終えた後（係はもう件数）に開く：件数でない状態からの替わりが無くても、開いたときに 1 回読む。
        //   最後の回は新しい写真なので、ほかの版の p02 の知らせが出る。写真の並びは、前置きのスキャンで 1 回・添え物で 1 回
        SkyAlbumHomeScene(
            code: "N31", title: "もう件数のときに開く", authorization: .authorized, storeState: OpenScript.onState,
            albumTitle: renamedTitle, preparation: .scanFinished, holdsAlbumRead: false, opens: 1, actions: [],
            records: [olderRecord(2)], checksExtras: true,
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .overview(scannedCounts, ending: .finished), midRead: nil,
                afterLoad: .overview(scannedCounts, ending: .finished), afterActions: [], albumName: renamedTitle,
                albumReads: 1, permissionRequests: 0,
                extrasAfterLoad: Table.extras(offersRescan: true, albumTitle: renamedTitle, storageBytes: storageBytes(0), offersAutoAdd: true),
                libraryReads: 2
            )
        ),
        // N32 件数のまま件数が変わる（N25 と同じ形の確定）：添え物を読み直さない（大きさは開いたときの値のまま）。
        //   写真の並びは、前置きのスキャンで 1 回・確定で 1 回（添え物は、ほかの版の記録が無いので読まない）
        SkyAlbumHomeScene(
            code: "N32", title: "件数のまま件数が変わる", authorization: .authorized, storeState: OpenScript.onState,
            albumTitle: renamedTitle, preparation: .scanFinished, holdsAlbumRead: false, opens: 1, actions: [.applyAll],
            checksExtras: true,
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .overview(scannedCounts, ending: .finished), midRead: nil,
                afterLoad: .overview(scannedCounts, ending: .finished),
                afterActions: [.overview(SkyAlbumCoordinatorTables.counts(sky: 2, added: 2), ending: .finished)],
                albumName: renamedTitle, albumReads: 3, permissionRequests: 0,
                extrasAfterLoad: Table.extras(albumTitle: renamedTitle, storageBytes: storageBytes(0), offersAutoAdd: true),
                extrasAfterActions: [Table.extras(albumTitle: renamedTitle, storageBytes: storageBytes(0), offersAutoAdd: true)],
                libraryReads: 2
            )
        ),
        // N33 知らせの出ている件数の画面で「オフにする」：前の答え（知らせと大きさ）を捨てる。名前は係が持ったまま
        SkyAlbumHomeScene(
            code: "N33", title: "オフにすると前の答えを捨てる", authorization: .authorized, storeState: OpenScript.onState,
            albumTitle: renamedTitle, preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.disable],
            records: [olderRecord(1), olderRecord(2)], checksExtras: true,
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .overview(scannedCounts, ending: nil),
                afterActions: [.intro], albumName: renamedTitle, albumReads: 1, permissionRequests: 0,
                extrasAfterLoad: Table.extras(offersRescan: true, albumTitle: renamedTitle, storageBytes: storageBytes(0), offersAutoAdd: true),
                extrasAfterActions: [Table.extras(albumTitle: renamedTitle)],
                libraryReads: 1
            )
        ),
        // N34（要件12.9）初回の前の画面で「写真をスキャン」：初回の前は何も足さない。回し終えて件数の画面に替わると大きさが出る。
        //   どの写真も今の版なので、知らせは出ない。写真の並びは、初回のスキャンで 1 回
        SkyAlbumHomeScene(
            code: "N34", title: "初回のスキャンを終える", authorization: .authorized, storeState: Script.on(.authorized),
            albumTitle: nil, preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.scan],
            checksExtras: true,
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .readyToScan(ending: nil, lowPower: false),
                afterActions: [.overview(scannedCounts, ending: .finished)], albumName: decidedTitle, albumReads: 0,
                permissionRequests: 0, atPress: [.starting],
                extrasAfterLoad: Table.extras(),
                extrasAfterActions: [Table.extras(storageBytes: storageBytes(1), offersAutoAdd: true)],
                libraryReads: 1
            )
        ),
        // N35（要件8.13・案で利用者が承認した）オフの端末で開いて「オンにする」：オンにした直後にアルバムと見比べ、写真アプリでの
        //   今の名前が出る。オフの間に写真アプリで外した p01（追加済みの記録があり、アルバムには無い）は、このとき除外になる
        SkyAlbumHomeScene(
            code: "N35", title: "オンに戻すと今の名前が出る", authorization: .authorized, storeState: OpenScript.offState,
            albumTitle: renamedTitle, preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.enable],
            records: [OpenScript.added(1)], checksExtras: true,
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .intro,
                afterActions: [.overview(SkyAlbumCoordinatorTables.counts(sky: 1, excluded: 1), ending: nil)],
                albumName: renamedTitle, albumReads: 1, permissionRequests: 0,
                extrasAfterLoad: Table.extras(),
                extrasAfterActions: [Table.extras(albumTitle: renamedTitle, storageBytes: storageBytes(1), offersAutoAdd: true)],
                libraryReads: 0
            )
        ),
        // N36（案の穴3）オンを保存できない端末で「オンにする」：記録に書けない画面のまま（比べると、状態の行を読み直して説明に戻る）
        SkyAlbumHomeScene(
            code: "N36", title: "オンを保存できない", authorization: .authorized, storeState: OpenScript.offState,
            albumTitle: renamedTitle, preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.enable],
            commitError: .saveFailed, checksExtras: true,
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .intro,
                afterActions: [.storeUnavailable(.saveFailed)], albumName: decidedTitle, albumReads: 0, permissionRequests: 0,
                extrasAfterLoad: Table.extras(),
                extrasAfterActions: [Table.extras()],
                libraryReads: 0
            )
        ),
        // N37（要件8.13）まだ 1 回も確定していない（アルバムの無い）端末で開く：名前の行を出さない（設定の決まった名前を「今の名前」に
        //   しない）。知らせと大きさは出る
        SkyAlbumHomeScene(
            code: "N37", title: "アルバムの無い端末で開く", authorization: .authorized, storeState: OpenScript.noAlbumState,
            albumTitle: nil, preparation: .none, holdsAlbumRead: false, opens: 1, actions: [],
            records: [olderRecord(1)], checksExtras: true,
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil,
                afterLoad: .overview(SkyAlbumCoordinatorTables.counts(sky: 1, awaitingReview: 1), ending: nil),
                afterActions: [], albumName: decidedTitle, albumReads: 0, permissionRequests: 0,
                extrasAfterLoad: Table.extras(offersRescan: true, storageBytes: storageBytes(0), offersAutoAdd: true),
                libraryReads: 1
            )
        ),
        // N38（要件12.5）知らせが出ている間に低電力を入れる → 切る：低電力の値だけが変わる（添え物は読み直さない）。表示は変わらない
        SkyAlbumHomeScene(
            code: "N38", title: "知らせの間に低電力を切り替える", authorization: .authorized, storeState: OpenScript.onState,
            albumTitle: renamedTitle, preparation: .none, holdsAlbumRead: false, opens: 1,
            actions: [.lowPower(true), .lowPower(false)],
            records: [olderRecord(1), olderRecord(2)], checksExtras: true,
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .overview(scannedCounts, ending: nil),
                afterActions: [.overview(scannedCounts, ending: nil), .overview(scannedCounts, ending: nil)],
                albumName: renamedTitle, albumReads: 1, permissionRequests: 0,
                extrasAfterLoad: Table.extras(offersRescan: true, albumTitle: renamedTitle, storageBytes: storageBytes(0), offersAutoAdd: true),
                extrasAfterActions: [
                    Table.extras(offersRescan: true, lowPower: true, albumTitle: renamedTitle, storageBytes: storageBytes(0), offersAutoAdd: true),
                    Table.extras(offersRescan: true, albumTitle: renamedTitle, storageBytes: storageBytes(0), offersAutoAdd: true),
                ],
                libraryReads: 1
            )
        ),
    ]

    /// 場面を順に流し、期待と違った項目の破れを、場面の順・項目の順に返す（空なら守れている）
    @MainActor
    static func problems(_ scenes: [SkyAlbumHomeScene], _ make: SkyAlbumHomeModelFactory) async -> [String] {
        var found: [String] = []
        for scene in scenes {
            let outcome = await run(scene, make)
            let expected = scene.expected
            for item in SkyAlbumHomeItem.allCases {
                let differs = switch item {
                case .premise: outcome.premise != expected.premise
                case .atOpen: outcome.atOpen != expected.atOpen
                case .midRead: outcome.midRead != expected.midRead
                case .afterLoad: outcome.afterLoad != expected.afterLoad
                case .atPress: outcome.atPress != expected.atPress
                case .midScan: outcome.midScan != expected.midScan
                case .afterActions: outcome.afterActions != expected.afterActions
                case .albumName: outcome.albumName != expected.albumName
                case .albumReads: outcome.albumReads != expected.albumReads
                case .permissionRequests: outcome.permissionRequests != expected.permissionRequests
                case .eraseFailure: outcome.eraseFailure != expected.eraseFailure
                case .lastApplied: scene.checksLastApplied && outcome.lastApplied != expected.lastApplied
                case .recreateFailure: outcome.recreateFailure != expected.recreateFailure
                case .extrasAfterLoad: scene.checksExtras && outcome.extrasAfterLoad != expected.extrasAfterLoad
                case .extrasAfterActions: scene.checksExtras && outcome.extrasAfterActions != expected.extrasAfterActions
                case .libraryReads: scene.checksExtras && outcome.libraryReads != expected.libraryReads
                }
                if differs {
                    found.append(line(scene, item))
                }
            }
        }
        return found
    }

    /// 破れの文
    static func line(_ scene: SkyAlbumHomeScene, _ item: SkyAlbumHomeItem) -> String {
        "\(scene.label)・\(item.rawValue)：期待と違う"
    }

    /// 1 つの場面を組んで流す（係も ViewModel も主スレッドの上で作り、主スレッドから呼ぶ）
    @MainActor
    private static func run(_ scene: SkyAlbumHomeScene, _ make: SkyAlbumHomeModelFactory) async -> SkyAlbumHomeOutcome {
        let library = FakeSkyLibrary(photos: Script.scanPhotos, authorization: scene.authorization)
        library.requestResult = scene.requestResult
        if let title = scene.albumTitle {
            // 最初に作るアルバムは a01（見本の状態の行のアルバムの ID と同じ）
            let made = library.makeAlbum(titled: title)
            if scene.albumDeleted {
                // 写真アプリで消した形（タスク15.8。番号は続きで振られるので、次に作るアルバムは a02 になる）
                library.deleteAlbum(made)
            }
        }
        if scene.createFails {
            // アルバムを作る口が断る（タスク15.8。写真アプリの操作として作った上のアルバムには効かない）
            var failures = library.failures
            failures.createAlbum = .other
            library.failures = failures
        }
        for photo in scene.inCloudOnly {
            library.setImageOutcome(.inCloudOnly, for: photo)
        }
        let store = FakeSkyRecordStore(records: scene.records, state: scene.storeState)
        // 記録に書くときに投げるエラー（タスク15.5。オンを保存できない端末）
        store.errors.commit = scene.commitError
        if scene.checksExtras {
            store.storageBytesValue = storageBytes(0)
        }
        // 記録を消すときに投げるエラー（タスク15.3。開く・スキャンには効かない）
        store.errors.eraseAll = scene.eraseError
        // 状態の行を読むときに投げるエラー（タスク15.4。記録が読めない端末）
        store.errors.loadState = scene.loadStateError
        let classifier = FakeSkyClassifier(library: library)
        classifier.fallback = SkyClassification(verdict: .sky, isHighConfidence: false)
        // 係・スキャン・ViewModel で同じ偽物を使う（低電力の今の値と知らせをそろえる・タスク15.4）
        let conditions = FakeSkyDeviceConditions(isLowPowerMode: scene.lowPowerAtStart)
        // 止まった時計（スキャンが書き換える時刻）。@Sendable の中では値を写して使う
        let stoppedClock = Script.clock
        let scanner = SkyPhotoScanner(
            reader: library, classifier: classifier, store: store, conditions: conditions, policy: Script.policy,
            now: { stoppedClock }
        )
        let parts = Script.parts(
            library: library, store: store, scanner: scanner, conditions: conditions, notificationCenter: NotificationCenter(),
            log: SkyAlbumCoordinatorEventLog()
        )
        let coordinator = SkyAlbumCoordinator(
            permission: parts.permission, store: parts.store, scanner: parts.scanner, reader: parts.reader,
            history: parts.history, configuration: parts.configuration, conditions: parts.conditions, exit: parts.exit,
            notificationCenter: parts.notificationCenter, uptime: parts.uptime, now: parts.now, logEvent: parts.logEvent,
            recordError: parts.recordError
        )

        // 前置き：スキャンを取り出しの前で止め、係がスキャン中を写すまで待つ
        var premise = true
        let scanRelease = SkyAlbumCoordinatorSignal()
        var scanTask: Task<Void, Never>?
        if scene.preparation == .scanHeld {
            let reached = SkyAlbumCoordinatorSignal()
            library.setImageFetchHook { _, fetchNumber in
                guard fetchNumber == 1 else {
                    return
                }
                reached.fire()
                await scanRelease.wait(upTo: Script.streamTimeoutSeconds)
            }
            scanTask = coordinator.startScan(.rescan)
            await reached.wait(upTo: Script.waitSeconds)
            premise = await waitUntilScanning(coordinator, upTo: Script.waitSeconds)
        } else if scene.preparation == .scanFinished {
            // 前置き：新しい写真の判定を回し終えるまで待つ（係の最後の回が回し終えた形のときに ViewModel を作る）
            let finished = coordinator.startScan(.newPhotos)
            await SkyAlbumCoordinatorScanScript.wait(finished, upTo: Script.streamTimeoutSeconds)
            premise = coordinator.lastScan?.phase == .completed
        }

        // 開いたときの読みのうち、出口がアルバムを読むところで止める
        let albumReached = SkyAlbumCoordinatorSignal()
        let albumRelease = SkyAlbumCoordinatorSignal()
        if scene.holdsAlbumRead {
            library.setCallHook { call in
                guard case .album = call else {
                    return
                }
                albumReached.fire()
                await albumRelease.wait(upTo: Script.streamTimeoutSeconds)
            }
        }

        let model = make(coordinator, decidedTitle, conditions)
        var openTasks = [model.open()]
        // 開いた直後（主スレッドを手放す前）
        let atOpen = model.display
        for _ in 0 ..< max(scene.opens - 1, 0) {
            openTasks.append(model.open())
        }

        // 読みの途中（止めている間に主スレッドを手放してから読み、読んだら放す）
        var midRead: SkyAlbumHomeViewModel.Display?
        if scene.holdsAlbumRead {
            await albumReached.wait(upTo: Script.waitSeconds)
            midRead = model.display
            albumRelease.fire()
        } else if scene.preparation == .scanHeld {
            await Task.yield()
            midRead = model.display
            scanRelease.fire()
        }

        // 読み終えた後（開いたときの読みと、止めたスキャンの終わりを待つ）
        for task in openTasks {
            await SkyAlbumCoordinatorScanScript.wait(task, upTo: Script.streamTimeoutSeconds)
        }
        if let scanTask {
            await SkyAlbumCoordinatorScanScript.wait(scanTask, upTo: Script.streamTimeoutSeconds)
        }
        let afterLoad = model.display
        // 足すものの場面だけ、添え物の読みの終わりを待ってから読む（タスク15.5。今の N 場面では待たない）
        var extrasAfterLoad: SkyAlbumHomeViewModel.OverviewExtras?
        if scene.checksExtras {
            await waitForDetails(model)
            extrasAfterLoad = model.overviewExtras
        }

        // 操作の後（スキャンを始める操作は、押した直後の表示も読む・タスク15.4）
        var afterActions: [SkyAlbumHomeViewModel.Display] = []
        var atPress: [SkyAlbumHomeViewModel.Display] = []
        var midScan: SkyAlbumHomeViewModel.Display?
        var extrasAfterActions: [SkyAlbumHomeViewModel.OverviewExtras] = []
        for (index, action) in scene.actions.enumerated() {
            if scene.checksExtras {
                // この操作より後に読んだ添え物は、大きさがこの値になる（タスク15.5）
                store.storageBytesValue = storageBytes(index + 1)
            }
            switch action {
            case .enable:
                await model.enable()
            case .continuePermission:
                await model.continueToPermission()
            case .disable:
                await model.disable()
            case .scan:
                let task = model.startInitialScan()
                atPress.append(model.display)
                await SkyAlbumCoordinatorScanScript.wait(task, upTo: Script.streamTimeoutSeconds)
            case .newPhotos:
                let task = model.judgeNewPhotos()
                atPress.append(model.display)
                await SkyAlbumCoordinatorScanScript.wait(task, upTo: Script.streamTimeoutSeconds)
            case .erase:
                await model.eraseRecords()
            case .scanThenPause, .newPhotosThenPause:
                // 1 枚目の取り出しの前で止める（取り出しの番号は通し番号。この操作の前に取り出しの無い場面だけで使う）
                let reached = SkyAlbumCoordinatorSignal()
                let release = SkyAlbumCoordinatorSignal()
                library.setImageFetchHook { _, fetchNumber in
                    guard fetchNumber == 1 else {
                        return
                    }
                    reached.fire()
                    await release.wait(upTo: Script.streamTimeoutSeconds)
                }
                let task = action == .scanThenPause ? model.startInitialScan() : model.judgeNewPhotos()
                atPress.append(model.display)
                await reached.wait(upTo: Script.waitSeconds)
                // 係が始めたこと（スキャン中の表示）を見てから中断する（始める前の世代の確かめと入れ違わないため）
                midScan = await waitForDisplay(model, toBe: scene.expected.midScan, upTo: Script.waitSeconds)
                await model.pause()
                release.fire()
                await SkyAlbumCoordinatorScanScript.wait(task, upTo: Script.streamTimeoutSeconds)
                library.setImageFetchHook(nil)
            case let .resume(kind):
                let task = model.resume(kind)
                atPress.append(model.display)
                await SkyAlbumCoordinatorScanScript.wait(task, upTo: Script.streamTimeoutSeconds)
            case let .lowPower(isOn):
                // 本物の OS の知らせは global queue で届くので、主スレッドの外から送る
                await Task.detached {
                    conditions.send(.lowPowerChanged(isOn))
                }.value
                let expected = index < scene.expected.afterActions.count ? scene.expected.afterActions[index] : nil
                _ = await waitForDisplay(model, toBe: expected, upTo: Script.waitSeconds)
                if scene.checksExtras, index < scene.expected.extrasAfterActions.count {
                    // 件数の画面の表示は低電力で変わらないので、足すものが期待になるまで待つ（タスク15.5）
                    await waitForExtras(model, toBe: scene.expected.extrasAfterActions[index], upTo: Script.waitSeconds)
                }
            case .applyAll:
                // 確認の画面で確定した形（流し手が係を直に呼ぶ・タスク15.7）
                _ = await coordinator.apply([:])
            case .recreate:
                // アルバムが消えた画面の「アルバムを作り直す」（タスク15.8）
                let task = model.recreateAlbum()
                await SkyAlbumCoordinatorScanScript.wait(task, upTo: Script.streamTimeoutSeconds)
            case .recreateTwice:
                // 二度押し（タスク15.8）。2 回目は主スレッドを手放さずに続けて押す（間で待つと 1 回目が終わり、本物でも係を 2 回呼ぶ）
                let first = model.recreateAlbum()
                let second = model.recreateAlbum()
                await SkyAlbumCoordinatorScanScript.wait(first, upTo: Script.streamTimeoutSeconds)
                await SkyAlbumCoordinatorScanScript.wait(second, upTo: Script.streamTimeoutSeconds)
            case .rescan:
                // 件数の画面の「もう一度ぜんぶ判定する」（タスク15.5）
                let task = model.rescan()
                atPress.append(model.display)
                await SkyAlbumCoordinatorScanScript.wait(task, upTo: Script.streamTimeoutSeconds)
            }
            afterActions.append(model.display)
            if scene.checksExtras {
                // 操作の間に始まった添え物の読みの終わりを待ってから読む（タスク15.5）
                await waitForDetails(model)
                extrasAfterActions.append(model.overviewExtras)
            }
        }

        library.setCallHook(nil)
        library.setImageFetchHook(nil)
        let calls = library.calls
        return SkyAlbumHomeOutcome(
            premise: premise,
            atOpen: atOpen,
            midRead: midRead,
            afterLoad: afterLoad,
            afterActions: afterActions,
            albumName: model.albumName,
            albumReads: calls.filter { call in
                if case .album = call { return true }
                return false
            }.count,
            permissionRequests: calls.filter { $0 == .requestFullAccess }.count,
            eraseFailure: model.eraseFailure,
            atPress: atPress,
            midScan: midScan,
            lastApplied: model.lastApplied,
            recreateFailure: model.recreateFailure,
            extrasAfterLoad: extrasAfterLoad,
            extrasAfterActions: extrasAfterActions,
            libraryReads: calls.filter { call in
                if case .scanTargets = call { return true }
                return false
            }.count
        )
    }

    /// 最後に始めた添え物の読みの終わりを待つ（上限つき。読みを始めていなければすぐ戻る・タスク15.5）
    ///
    /// 操作が返った後に呼ぶ（読みは係の状態が替わったその場で始まるので、操作が返った後なら、その操作で始まった読みが入っている）
    @MainActor
    private static func waitForDetails(_ model: any SkyAlbumHomeModelUnderTest) async {
        guard let task = model.detailsTask else {
            return
        }
        await SkyAlbumCoordinatorScanScript.wait(task, upTo: Script.streamTimeoutSeconds)
    }

    /// 件数の画面に足すものが期待になるまで待つ（上限つき。間違った作りは、上限まで待ってから赤になる・タスク15.5）
    @MainActor
    private static func waitForExtras(
        _ model: any SkyAlbumHomeModelUnderTest,
        toBe expected: SkyAlbumHomeViewModel.OverviewExtras,
        upTo seconds: TimeInterval
    ) async {
        let deadline = Date().addingTimeInterval(seconds)
        while model.overviewExtras != expected, Date() < deadline {
            // 待つ間は主スレッドを手放す（知らせの受け取りが乗れるように）
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    /// 表示が期待になるまで読み直す（上限つき。期待に届かなければ上限のときの表示を返す・タスク15.4）
    ///
    /// 間違った作りは、上限まで待ってから赤になる（係の写しや知らせの受け取りは、主スレッドに遅れて乗るため）
    @MainActor
    private static func waitForDisplay(
        _ model: any SkyAlbumHomeModelUnderTest,
        toBe expected: SkyAlbumHomeViewModel.Display?,
        upTo seconds: TimeInterval
    ) async -> SkyAlbumHomeViewModel.Display {
        let deadline = Date().addingTimeInterval(seconds)
        while true {
            let display = model.display
            if display == expected || Date() >= deadline {
                return display
            }
            // 待つ間は主スレッドを手放す（係の写し・知らせの受け取りが乗れるように）
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    /// 係がスキャン中を写すまで待つ（上限つき。写せたら true）
    ///
    /// スキャンは取り出しの前で止まっているので、待つ間に新しい値は流れない。待つ間に表示を変えうるのは、
    /// もう流れた値を係が写すことだけ（タスク14.3 のテストの揺れの直しと同じ考え）
    @MainActor
    private static func waitUntilScanning(_ coordinator: SkyAlbumCoordinator, upTo seconds: TimeInterval) async -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while true {
            if case .scanning = coordinator.state {
                return true
            }
            if Date() >= deadline {
                return false
            }
            // 待つ間は主スレッドを手放す（係が流れの値を写せるように）
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }
}

// MARK: - 許可の表（タスク15.2）

/// 表示の決め方の形（係の状態と最後の回と、開いたときの読みが終わったかと、低電力と、押した後の印を受け取る。
/// 最後の回はタスク15.3、低電力と押した後の印はタスク15.4 で足した）
typealias SkyAlbumHomeDisplayDecider = @MainActor (
    _ state: SkyAlbumFeatureState, _ lastScan: SkyScanProgress?, _ hasLoaded: Bool, _ lowPower: Bool, _ awaitingStart: Bool
) -> SkyAlbumHomeViewModel.Display

/// 許可の画面の中身の決め方の形
typealias SkyAlbumHomeContentDecider = @MainActor (_ kind: SkyAlbumHomeViewModel.PermissionDisplay)
    -> SkyAlbumHomeViewModel.PermissionContent

/// P 行：係の needsPermission(許可の状態) を、どの画面にするか
struct SkyAlbumHomePermissionDisplayRow {
    let code: String
    let title: String
    let authorization: SkyLibraryAuthorization
    let expected: SkyAlbumHomeViewModel.Display

    /// 破れの文に出す名前
    var label: String {
        "\(code) \(title)"
    }
}

/// C 行：許可の画面の種類ごとの中身
struct SkyAlbumHomePermissionContentRow {
    let code: String
    let title: String
    let kind: SkyAlbumHomeViewModel.PermissionDisplay
    let expected: SkyAlbumHomeViewModel.PermissionContent

    /// 破れの文に出す名前
    var label: String {
        "\(code) \(title)"
    }
}

/// C 行で見る項目（破れの文に出す名前）
enum SkyAlbumHomeContentItem: String, CaseIterable {
    case title = "題"
    case lines = "文"
    case actions = "操作"
}

/// 許可の表（P 行・C 行と流し手・タスク15.2）
enum SkyAlbumHomePermissionTable {
    /// 本物の表示の決め方
    static let realDisplay: SkyAlbumHomeDisplayDecider = { state, lastScan, hasLoaded, lowPower, awaitingStart in
        SkyAlbumHomeViewModel.decideDisplay(
            state: state, lastScan: lastScan, hasLoaded: hasLoaded, lowPower: lowPower, awaitingStart: awaitingStart
        )
    }

    /// 本物の中身の決め方
    static let realContent: SkyAlbumHomeContentDecider = { kind in
        SkyAlbumHomeViewModel.permissionContent(kind)
    }

    /// P 行（P1〜P5）。全写真（P5）は、係が needsPermission にしないので場面では流れない（来たら仮の表示）
    static let displayRows: [SkyAlbumHomePermissionDisplayRow] = [
        // P1（要件4.1）未決定 → 理由の画面
        SkyAlbumHomePermissionDisplayRow(
            code: "P1", title: "未決定", authorization: .notDetermined, expected: .permission(.rationale)
        ),
        // P2（要件4.6）限定 → 限定の画面
        SkyAlbumHomePermissionDisplayRow(
            code: "P2", title: "限定", authorization: .limited, expected: .permission(.limited)
        ),
        // P3（要件4.9）拒否 → 拒否の画面
        SkyAlbumHomePermissionDisplayRow(
            code: "P3", title: "拒否", authorization: .denied, expected: .permission(.denied)
        ),
        // P4（要件4.10）制限 → 制限の画面
        SkyAlbumHomePermissionDisplayRow(
            code: "P4", title: "制限", authorization: .restricted, expected: .permission(.restricted)
        ),
        // P5（安全側）全写真 → 仮の表示（許可の画面を出さない）
        SkyAlbumHomePermissionDisplayRow(
            code: "P5", title: "全写真", authorization: .authorized, expected: .provisional
        ),
    ]

    /// C 行（C1〜C4）。4 つとも、最後に「オフにする」（2026-12-05 の問1）
    static let contentRows: [SkyAlbumHomePermissionContentRow] = [
        // C1（要件4.1・4.2・4.15）理由の画面：全写真が要る理由・「続ける」で許可の画面が出ること・ほかの機能は使えること。「続ける」
        SkyAlbumHomePermissionContentRow(
            code: "C1", title: "理由の画面", kind: .rationale,
            expected: SkyAlbumHomeViewModel.PermissionContent(
                title: .permissionRationaleTitle,
                lines: [.explanation(.explainFullAccess), .text(.permissionNextHint), .text(.permissionOptionalNote)],
                actions: [.continueToPermission, .disable]
            )
        ),
        // C2（要件4.6・4.7）限定：使えない理由・設定アプリでの変え方。「設定アプリを開く」
        SkyAlbumHomePermissionContentRow(
            code: "C2", title: "限定の画面", kind: .limited,
            expected: SkyAlbumHomeViewModel.PermissionContent(
                title: .unavailableTitle,
                lines: [.text(.limitedReason), .text(.settingsHowTo)],
                actions: [.openSettings, .disable]
            )
        ),
        // C3（要件4.9）拒否：使えない理由・設定アプリでの変え方。「設定アプリを開く」
        SkyAlbumHomePermissionContentRow(
            code: "C3", title: "拒否の画面", kind: .denied,
            expected: SkyAlbumHomeViewModel.PermissionContent(
                title: .unavailableTitle,
                lines: [.text(.deniedReason), .text(.settingsHowTo)],
                actions: [.openSettings, .disable]
            )
        ),
        // C4（要件4.10）制限：制限されていることだけ。設定アプリの操作も「続ける」も出さない
        SkyAlbumHomePermissionContentRow(
            code: "C4", title: "制限の画面", kind: .restricted,
            expected: SkyAlbumHomeViewModel.PermissionContent(
                title: .unavailableTitle,
                lines: [.text(.restrictedReason)],
                actions: [.disable]
            )
        ),
    ]

    /// 表の行の名前（holdProblems に渡す）
    static var labels: [String] {
        displayRows.map(\.code) + contentRows.map(\.code)
    }

    /// C 行が許可の画面の種類を全部覆わないときの破れの文
    static let uncoveredLine = "C 行が許可の画面の種類を全部覆わない"

    /// 表を流し、期待と違った行・項目の破れを、P 行・C 行の順・項目の順に返す（空なら守れている）
    /// - Parameters:
    ///   - display: 表示の決め方（needsPermission を、最後の回なし・読み終えた後・低電力なし・押した後の印なしとして渡す。
    ///     off 以外は読み終わりに左右されない）
    ///   - content: 中身の決め方
    @MainActor
    static func problems(display: SkyAlbumHomeDisplayDecider, content: SkyAlbumHomeContentDecider) -> [String] {
        var found: [String] = []
        // C 行が種類を全部覆うか（種類を足して行を足し忘れると、足した種類の中身を確かめないまま緑になるため）
        if Set(contentRows.map(\.kind)) != Set(SkyAlbumHomeViewModel.PermissionDisplay.allCases) {
            found.append(uncoveredLine)
        }
        for row in displayRows where display(.needsPermission(row.authorization), nil, true, false, false) != row.expected {
            found.append(displayLine(row))
        }
        for row in contentRows {
            let actual = content(row.kind)
            for item in SkyAlbumHomeContentItem.allCases {
                let differs = switch item {
                case .title: actual.title != row.expected.title
                case .lines: actual.lines != row.expected.lines
                case .actions: actual.actions != row.expected.actions
                }
                if differs {
                    found.append(contentLine(row, item))
                }
            }
        }
        return found
    }

    /// P 行の破れの文
    static func displayLine(_ row: SkyAlbumHomePermissionDisplayRow) -> String {
        "\(row.label)・表示：期待と違う"
    }

    /// C 行の破れの文
    static func contentLine(_ row: SkyAlbumHomePermissionContentRow, _ item: SkyAlbumHomeContentItem) -> String {
        "\(row.label)・\(item.rawValue)：期待と違う"
    }
}

// MARK: - 件数の表（タスク15.3・タスク15.4）

/// 初回の前の画面・件数の画面・スキャン中・記録が読めない画面・アルバムが消えた画面の中身の決め方に渡すもの
/// （アルバムが消えた画面はタスク15.8）
enum SkyAlbumHomeScanInput: Equatable {
    /// 初回の前の画面（readyContent に最後の回の終わり方と低電力を渡す）
    case ready(ending: SkyAlbumHomeViewModel.ScanEnding?, lowPower: Bool)
    /// 件数の画面（overviewContent に件数と最後の回の終わり方と確定の結果を渡す。結果はタスク15.7 で足した。既定値を付けない）。
    /// 足すものはタスク15.5 で足した。今の H 行を直さないために、テストの側にだけ「足すものなし」の既定値を付ける（出荷版には無い）
    case overview(
        SkyRecordCounts, ending: SkyAlbumHomeViewModel.ScanEnding?, applied: Int?,
        extras: SkyAlbumHomeViewModel.OverviewExtras = SkyAlbumHomeOverviewTable.extras()
    )
    /// スキャン中（scanningContent に進み具合を渡す・タスク15.4）
    case scanning(SkyScanProgress)
    /// 記録が読めない画面（storeUnavailableContent に理由を渡す・タスク15.4）
    case storeUnavailable(SkyAlbumError)
    /// アルバムが消えた画面（albumMissingContent は何も受け取らない・タスク15.8）
    case albumMissing
}

/// 初回の前の画面・件数の画面・スキャン中・記録が読めない画面・アルバムが消えた画面の中身の決め方の形（アルバムが消えた画面はタスク15.8）
typealias SkyAlbumHomeScanContentDecider = @MainActor (_ input: SkyAlbumHomeScanInput)
    -> SkyAlbumHomeViewModel.ScanContent

/// D 行：係の状態と最後の回と低電力と押した後の印を、どの画面にするか（読み終えた後として渡す）
struct SkyAlbumHomeOverviewDisplayRow {
    let code: String
    let title: String
    let state: SkyAlbumFeatureState
    let lastScan: SkyScanProgress?
    /// 低電力の知らせを出すか（既定はなし・タスク15.4）
    var lowPower = false
    /// 押した後の印（既定はなし・タスク15.4）
    var awaitingStart = false
    let expected: SkyAlbumHomeViewModel.Display

    /// 破れの文に出す名前
    var label: String {
        "\(code) \(title)"
    }
}

/// H 行：初回の前の画面・件数の画面・スキャン中・記録が読めない画面・アルバムが消えた画面の中身（アルバムが消えた画面はタスク15.8）
struct SkyAlbumHomeOverviewContentRow {
    let code: String
    let title: String
    let input: SkyAlbumHomeScanInput
    let expected: SkyAlbumHomeViewModel.ScanContent

    /// 破れの文に出す名前
    var label: String {
        "\(code) \(title)"
    }
}

/// 件数の表（D 行・H 行と流し手・タスク15.3・タスク15.4）
enum SkyAlbumHomeOverviewTable {
    private typealias Tables = SkyAlbumCoordinatorTables

    /// 本物の表示の決め方（許可の表と同じ）
    static let realDisplay: SkyAlbumHomeDisplayDecider = SkyAlbumHomePermissionTable.realDisplay

    /// 本物の中身の決め方
    static let realContent: SkyAlbumHomeScanContentDecider = { input in
        switch input {
        case let .ready(ending, lowPower):
            SkyAlbumHomeViewModel.readyContent(ending: ending, lowPower: lowPower)
        case let .overview(counts, ending, applied, extras):
            SkyAlbumHomeViewModel.overviewContent(counts, ending: ending, applied: applied, extras: extras)
        case let .scanning(progress):
            SkyAlbumHomeViewModel.scanningContent(progress)
        case let .storeUnavailable(error):
            SkyAlbumHomeViewModel.storeUnavailableContent(error)
        case .albumMissing:
            SkyAlbumHomeViewModel.albumMissingContent()
        }
    }

    /// 最後の回の見本（種類と段階だけを変える。件数は表示を決めるのに使わないので 0）
    static func lastScan(_ kind: SkyScanKind, _ phase: SkyScanPhase) -> SkyScanProgress {
        SkyScanProgress(kind: kind, total: 0, judged: 0, sky: 0, hold: 0, nonSky: 0, pending: [:], phase: phase)
    }

    /// この回の進み具合の見本（H 行で、この回の件数の行を見るため・タスク15.4。書かない数は 0・未処理の鍵なし）
    static func roundProgress(
        _ kind: SkyScanKind, total: Int, judged: Int = 0, sky: Int = 0, hold: Int = 0, nonSky: Int = 0,
        pending: [SkyPendingReason: Int] = [:], _ phase: SkyScanPhase
    ) -> SkyScanProgress {
        SkyScanProgress(
            kind: kind, total: total, judged: judged, sky: sky, hold: hold, nonSky: nonSky, pending: pending, phase: phase
        )
    }

    /// 件数の画面に足すものの見本（書かないものは無し・タスク15.5）
    static func extras(
        offersRescan: Bool = false, lowPower: Bool = false, albumTitle: String? = nil, storageBytes: Int64? = nil,
        offersAutoAdd: Bool = false
    ) -> SkyAlbumHomeViewModel.OverviewExtras {
        SkyAlbumHomeViewModel.OverviewExtras(
            offersRescan: offersRescan, lowPower: lowPower, albumTitle: albumTitle, storageBytes: storageBytes,
            offersAutoAdd: offersAutoAdd
        )
    }

    /// D 行で渡す件数（0 でない区分を混ぜる。表示の値として、そのまま渡るかを見る）
    static let someCounts = Tables.counts(
        sky: 3, hold: 1, nonSky: 2, awaitingReview: 4, added: 1, pending: [.loadFailed: 1]
    )

    /// D 行（D1〜D16）。終わり方は最後の回の段階から写す（回し終えた・中断・止まった・組めなかった）。低電力は初回の前の画面にだけ
    /// 付け、押した後の印は初回の前と件数の画面でだけ押した後の準備にする（タスク15.4）
    static let displayRows: [SkyAlbumHomeOverviewDisplayRow] = [
        // D1（要件5.1）初回の前・最後の回なし → 初回の前の画面（終わり方なし・低電力なし）
        SkyAlbumHomeOverviewDisplayRow(
            code: "D1", title: "初回の前・最後の回なし", state: .readyForInitialScan, lastScan: nil,
            expected: .readyToScan(ending: nil, lowPower: false)
        ),
        // D2（タスク15.1 の申し送り・タスク15.4 で期待を直した）初回の前・判定を組めずに始められなかった回 → 組めなかった
        SkyAlbumHomeOverviewDisplayRow(
            code: "D2", title: "初回の前・組めずに止まった回", state: .readyForInitialScan,
            lastScan: lastScan(.initial, .stopped(.classifierUnavailable)),
            expected: .readyToScan(ending: .classifierUnavailable, lowPower: false)
        ),
        // D3（要件4.5）初回済み・最後の回なし（アプリを開き直した後など）→ 件数の画面・終わり方なし
        SkyAlbumHomeOverviewDisplayRow(
            code: "D3", title: "初回済み・最後の回なし", state: .idle(someCounts), lastScan: nil,
            expected: .overview(someCounts, ending: nil)
        ),
        // D4（要件5.12）回し終えた → 件数の画面・回し終えた
        SkyAlbumHomeOverviewDisplayRow(
            code: "D4", title: "回し終えた", state: .idle(someCounts), lastScan: lastScan(.newPhotos, .completed),
            expected: .overview(someCounts, ending: .finished)
        ),
        // D5（要件5.6・タスク15.4 で期待を直した）利用者が中断した → 件数の画面・中断（その回の進み具合つき）
        SkyAlbumHomeOverviewDisplayRow(
            code: "D5", title: "中断した", state: .idle(someCounts), lastScan: lastScan(.newPhotos, .pausedByUser),
            expected: .overview(someCounts, ending: .paused(lastScan(.newPhotos, .pausedByUser)))
        ),
        // D6（タスク15.4 で期待を直した）止まった（理由なし＝背面・OFF・メモリ）→ 件数の画面・止まった
        SkyAlbumHomeOverviewDisplayRow(
            code: "D6", title: "止まった（理由なし）", state: .idle(someCounts), lastScan: lastScan(.newPhotos, .stopped(nil)),
            expected: .overview(someCounts, ending: .stopped(lastScan(.newPhotos, .stopped(nil))))
        ),
        // D7（要件12.7・タスク15.4 で期待を直した）止まった（理由あり＝空き容量の不足）→ 件数の画面・止まった
        SkyAlbumHomeOverviewDisplayRow(
            code: "D7", title: "止まった（理由あり）", state: .idle(someCounts),
            lastScan: lastScan(.newPhotos, .stopped(.storageFull)),
            expected: .overview(someCounts, ending: .stopped(lastScan(.newPhotos, .stopped(.storageFull))))
        ),
        // D8（要件5.4・タスク15.4 で期待を直した）スキャン中 → スキャン中（進み具合をそのまま）
        SkyAlbumHomeOverviewDisplayRow(
            code: "D8", title: "スキャン中", state: .scanning(lastScan(.newPhotos, .running)), lastScan: nil,
            expected: .scanning(lastScan(.newPhotos, .running))
        ),
        // D9（要件8.8・タスク15.8 で期待を直した）アルバムが消えた（最後の回は回し終えた）→ アルバムが消えた画面
        // （終わった印で件数の画面にしない。最後の回は見ない）
        SkyAlbumHomeOverviewDisplayRow(
            code: "D9", title: "アルバムが消えた・回し終えた", state: .albumMissing(someCounts),
            lastScan: lastScan(.newPhotos, .completed), expected: .albumMissing
        ),
        // D10（タスク15.4 で期待を直した）記録が読めない → 記録が読めない画面（理由をそのまま）
        SkyAlbumHomeOverviewDisplayRow(
            code: "D10", title: "記録が読めない", state: .storeUnavailable(.storeUnreadable), lastScan: nil,
            expected: .storeUnavailable(.storeUnreadable)
        ),
        // D11〜D16 はタスク15.4
        // D11（要件5.6）初回の前・中断した回 → 初回の前の画面・中断
        SkyAlbumHomeOverviewDisplayRow(
            code: "D11", title: "初回の前・中断した回", state: .readyForInitialScan,
            lastScan: lastScan(.initial, .pausedByUser),
            expected: .readyToScan(ending: .paused(lastScan(.initial, .pausedByUser)), lowPower: false)
        ),
        // D12（要件4.12・12.7）初回の前・止まった回（理由なし）→ 初回の前の画面・止まった
        SkyAlbumHomeOverviewDisplayRow(
            code: "D12", title: "初回の前・止まった回", state: .readyForInitialScan,
            lastScan: lastScan(.initial, .stopped(nil)),
            expected: .readyToScan(ending: .stopped(lastScan(.initial, .stopped(nil))), lowPower: false)
        ),
        // D13（要件12.5）初回の前・低電力 → 初回の前の画面・低電力の行あり
        SkyAlbumHomeOverviewDisplayRow(
            code: "D13", title: "初回の前・低電力", state: .readyForInitialScan, lastScan: nil, lowPower: true,
            expected: .readyToScan(ending: nil, lowPower: true)
        ),
        // D14（タスク15.4）初回の前・中断の後に「再開」を押した → 押した後の準備
        SkyAlbumHomeOverviewDisplayRow(
            code: "D14", title: "初回の前・押した後", state: .readyForInitialScan,
            lastScan: lastScan(.initial, .pausedByUser), awaitingStart: true, expected: .starting
        ),
        // D15（タスク15.1 の申し送り）件数の画面・判定を組めずに始められなかった回 → 件数の画面・組めなかった
        SkyAlbumHomeOverviewDisplayRow(
            code: "D15", title: "件数の画面・組めずに止まった回", state: .idle(someCounts),
            lastScan: lastScan(.newPhotos, .stopped(.classifierUnavailable)),
            expected: .overview(someCounts, ending: .classifierUnavailable)
        ),
        // D16（タスク15.4）件数の画面・「新しい写真を判定」を押した → 押した後の準備
        SkyAlbumHomeOverviewDisplayRow(
            code: "D16", title: "件数の画面・押した後", state: .idle(someCounts),
            lastScan: lastScan(.newPhotos, .completed), awaitingStart: true, expected: .starting
        ),
    ]

    /// H 行（H1〜H20）。件数の画面の 4 つの区分（空・保留・空ではない・判定できなかった）は 0 枚でも出し、
    /// 理由ごとの件数は 1 枚以上の理由だけを iCloud・読み込み・許可・途中の順に出す。
    /// 操作は、初回の前が「写真をスキャン」・「オフにする」、件数の画面が「新しい写真を判定」・「オフにする」・「記録を消す」。
    /// H7〜H20（タスク15.4）：この回の件数の 6 つは 0 枚でも出し、理由は 1 枚以上だけ。理由の文は先頭、低電力の行は「再開」の
    /// 案内の前、「再開」の案内は最後。中断・止まった回は「再開」（その回の種類）。組めなかった回は「再開」にしない。
    /// 記録の消去は、読めない記録の画面だけ
    static let contentRows: [SkyAlbumHomeOverviewContentRow] = [
        // H1（要件5.1）初回の前の画面：題なし・案内・写真をスキャンとオフにする（記録を消す操作は置かない）
        SkyAlbumHomeOverviewContentRow(
            code: "H1", title: "初回の前", input: .ready(ending: nil, lowPower: false),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: nil, lines: [.text(.initialScanHint)], actions: [.scan, .disable]
            )
        ),
        // H2（要件4.5）全部 0・終わっていない：題なし・4 つの区分は 0 枚・注も候補も出さない・オフにしても残る文
        SkyAlbumHomeOverviewContentRow(
            code: "H2", title: "全部 0・終わっていない", input: .overview(.zero, ending: nil, applied: nil),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: nil,
                lines: [
                    .count(.skySectionTitle, 0), .count(.holdSectionTitle, 0), .count(.nonSkyLabel, 0),
                    .count(.pendingLabel, 0), .albumNameText(.disableNote),
                ],
                actions: [.newPhotos, .disable, .erase]
            )
        ),
        // H3（要件5.12）終わった直後・候補あり・未処理なし：「判定が終わりました」・まだ確かめていない写真の文。
        //   操作の先頭に候補の確認への入口（タスク15.6 で期待を直した）
        SkyAlbumHomeOverviewContentRow(
            code: "H3", title: "終わった直後・候補あり・未処理なし",
            input: .overview(Tables.counts(sky: 2, hold: 1, nonSky: 3, awaitingReview: 3), ending: .finished, applied: nil),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: .scanFinishedTitle,
                lines: [
                    .count(.skySectionTitle, 2), .count(.holdSectionTitle, 1), .count(.nonSkyLabel, 3),
                    .count(.pendingLabel, 0), .countText(.awaitingReviewCount, 3), .albumNameText(.disableNote),
                ],
                actions: [.review, .newPhotos, .disable, .erase]
            )
        ),
        // H4（要件6.4）理由 4 つとも 1 枚以上・候補 0：合計と 4 つの理由をこの順に・次に試す文・iCloud の注
        SkyAlbumHomeOverviewContentRow(
            code: "H4", title: "理由 4 つとも 1 枚以上・候補 0",
            input: .overview(
                Tables.counts(
                    sky: 1, pending: [.interrupted: 4, .permissionChanged: 3, .loadFailed: 2, .iCloudOnly: 1]
                ),
                ending: nil,
                applied: nil
            ),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: nil,
                lines: [
                    .count(.skySectionTitle, 1), .count(.holdSectionTitle, 0), .count(.nonSkyLabel, 0),
                    .count(.pendingLabel, 10),
                    .reasonCount(.pendingICloudOnly, 1), .reasonCount(.pendingLoadFailed, 2),
                    .reasonCount(.pendingPermissionChanged, 3), .reasonCount(.pendingInterrupted, 4),
                    .text(.pendingNote), .text(.iCloudOnlyNote), .albumNameText(.disableNote),
                ],
                actions: [.newPhotos, .disable, .erase]
            )
        ),
        // H5（要件5.12・6.4）読み込みと途中だけ・候補 1・終わった：iCloud の注は出さない。候補 1 枚なので入口を出す（タスク15.6）
        SkyAlbumHomeOverviewContentRow(
            code: "H5", title: "読み込みと途中だけ・候補 1・終わった",
            input: .overview(
                Tables.counts(hold: 1, awaitingReview: 1, pending: [.interrupted: 1, .loadFailed: 2]), ending: .finished,
                applied: nil
            ),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: .scanFinishedTitle,
                lines: [
                    .count(.skySectionTitle, 0), .count(.holdSectionTitle, 1), .count(.nonSkyLabel, 0),
                    .count(.pendingLabel, 3),
                    .reasonCount(.pendingLoadFailed, 2), .reasonCount(.pendingInterrupted, 1),
                    .text(.pendingNote), .countText(.awaitingReviewCount, 1), .albumNameText(.disableNote),
                ],
                actions: [.review, .newPhotos, .disable, .erase]
            )
        ),
        // H6（要件6.4）iCloud だけ・許可の鍵が値 0（件数の決め事では入らないが、来ても出さない）・候補 0
        SkyAlbumHomeOverviewContentRow(
            code: "H6", title: "iCloud だけ・値 0 の鍵・候補 0",
            input: .overview(
                Tables.counts(nonSky: 5, pending: [.permissionChanged: 0, .iCloudOnly: 2]), ending: nil, applied: nil
            ),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: nil,
                lines: [
                    .count(.skySectionTitle, 0), .count(.holdSectionTitle, 0), .count(.nonSkyLabel, 5),
                    .count(.pendingLabel, 2), .reasonCount(.pendingICloudOnly, 2),
                    .text(.pendingNote), .text(.iCloudOnlyNote), .albumNameText(.disableNote),
                ],
                actions: [.newPhotos, .disable, .erase]
            )
        ),
        // H7〜H20 はタスク15.4
        // H7（要件5.4・5.5・5.11）スキャン中・件数あり・値 0 の鍵：題・この回の 6 つ・1 枚以上の理由だけ・離れても続く案内。中断とオフ
        SkyAlbumHomeOverviewContentRow(
            code: "H7", title: "スキャン中・値 0 の鍵",
            input: .scanning(
                roundProgress(
                    .newPhotos, total: 10, judged: 6, sky: 2, hold: 1, nonSky: 3,
                    pending: [.loadFailed: 1, .permissionChanged: 0], .running
                )
            ),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: .scanningTitle,
                lines: [
                    .count(.progressTotalLabel, 10), .count(.progressJudgedLabel, 6), .count(.skySectionTitle, 2),
                    .count(.holdSectionTitle, 1), .count(.nonSkyLabel, 3), .count(.pendingLabel, 1),
                    .reasonCount(.pendingLoadFailed, 1), .text(.scanningNote),
                ],
                actions: [.pause, .disable]
            )
        ),
        // H8（要件12.4）スキャン中・温度で一時停止：先頭に一時停止の理由の文
        SkyAlbumHomeOverviewContentRow(
            code: "H8", title: "スキャン中・温度で一時停止",
            input: .scanning(roundProgress(.initial, total: 4, judged: 2, sky: 1, nonSky: 1, .pausedThermal)),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: .scanningTitle,
                lines: [
                    .text(.pausedThermalMessage),
                    .count(.progressTotalLabel, 4), .count(.progressJudgedLabel, 2), .count(.skySectionTitle, 1),
                    .count(.holdSectionTitle, 0), .count(.nonSkyLabel, 1), .count(.pendingLabel, 0), .text(.scanningNote),
                ],
                actions: [.pause, .disable]
            )
        ),
        // H9（要件12.5）初回の前・低電力：案内の後に低電力の行
        SkyAlbumHomeOverviewContentRow(
            code: "H9", title: "初回の前・低電力", input: .ready(ending: nil, lowPower: true),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: nil, lines: [.text(.initialScanHint), .text(.lowPowerNotice)], actions: [.scan, .disable]
            )
        ),
        // H10（要件5.6・5.8・12.5）初回の前・中断した直後・低電力：「中断しました」・この回の件数・低電力の行・「再開」の案内。
        // 操作は初回の「再開」とオフ
        SkyAlbumHomeOverviewContentRow(
            code: "H10", title: "初回の前・中断・低電力",
            input: .ready(
                ending: .paused(roundProgress(.initial, total: 5, judged: 2, sky: 1, hold: 1, pending: [.interrupted: 1], .pausedByUser)),
                lowPower: true
            ),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: .pausedTitle,
                lines: [
                    .count(.progressTotalLabel, 5), .count(.progressJudgedLabel, 2), .count(.skySectionTitle, 1),
                    .count(.holdSectionTitle, 1), .count(.nonSkyLabel, 0), .count(.pendingLabel, 1),
                    .reasonCount(.pendingInterrupted, 1), .text(.lowPowerNotice), .text(.resumeHint),
                ],
                actions: [.resume(.initial), .disable]
            )
        ),
        // H11（要件4.12）初回の前・止まった直後（理由なし）：「判定を止めました」・理由の文なし・この回の件数・「再開」の案内
        SkyAlbumHomeOverviewContentRow(
            code: "H11", title: "初回の前・止まった（理由なし）",
            input: .ready(ending: .stopped(roundProgress(.initial, total: 3, judged: 1, nonSky: 1, .stopped(nil))), lowPower: false),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: .scanStoppedTitle,
                lines: [
                    .count(.progressTotalLabel, 3), .count(.progressJudgedLabel, 1), .count(.skySectionTitle, 0),
                    .count(.holdSectionTitle, 0), .count(.nonSkyLabel, 1), .count(.pendingLabel, 0), .text(.resumeHint),
                ],
                actions: [.resume(.initial), .disable]
            )
        ),
        // H12（要件12.7）初回の前・止まった直後（空き容量の不足）：先頭に空き容量の文
        SkyAlbumHomeOverviewContentRow(
            code: "H12", title: "初回の前・止まった（空き容量）",
            input: .ready(
                ending: .stopped(roundProgress(.initial, total: 3, judged: 1, sky: 1, pending: [.interrupted: 2], .stopped(.storageFull))),
                lowPower: false
            ),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: .scanStoppedTitle,
                lines: [
                    .text(.errorStorageFull),
                    .count(.progressTotalLabel, 3), .count(.progressJudgedLabel, 1), .count(.skySectionTitle, 1),
                    .count(.holdSectionTitle, 0), .count(.nonSkyLabel, 0), .count(.pendingLabel, 2),
                    .reasonCount(.pendingInterrupted, 2), .text(.resumeHint),
                ],
                actions: [.resume(.initial), .disable]
            )
        ),
        // H13（要件4.12・12.5）初回の前・止まった直後（許可の低下）・低電力：先頭に許可の文・「再開」の案内の前に低電力の行
        SkyAlbumHomeOverviewContentRow(
            code: "H13", title: "初回の前・止まった（許可）・低電力",
            input: .ready(
                ending: .stopped(
                    roundProgress(.initial, total: 2, pending: [.permissionChanged: 2], .stopped(.permissionInsufficient(.limited)))
                ),
                lowPower: true
            ),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: .scanStoppedTitle,
                lines: [
                    .text(.errorPermission),
                    .count(.progressTotalLabel, 2), .count(.progressJudgedLabel, 0), .count(.skySectionTitle, 0),
                    .count(.holdSectionTitle, 0), .count(.nonSkyLabel, 0), .count(.pendingLabel, 2),
                    .reasonCount(.pendingPermissionChanged, 2), .text(.lowPowerNotice), .text(.resumeHint),
                ],
                actions: [.resume(.initial), .disable]
            )
        ),
        // H14（タスク15.1 の申し送り・12.5）初回の前・判定を組めなかった直後・低電力：題なし・先頭にもう一度の文・案内・低電力の行。
        // 操作は「写真をスキャン」のまま（始めていないので「再開」にしない）
        SkyAlbumHomeOverviewContentRow(
            code: "H14", title: "初回の前・組めなかった・低電力", input: .ready(ending: .classifierUnavailable, lowPower: true),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: nil,
                lines: [.text(.errorTryAgain), .text(.initialScanHint), .text(.lowPowerNotice)],
                actions: [.scan, .disable]
            )
        ),
        // H15（要件5.6・5.8）件数の画面・中断した直後：「中断しました」・記録の今の件数・最後に「再開」の案内。
        // 「新しい写真を判定」を新しい写真の「再開」に替える。候補 1 枚なので、先頭に入口を出す（タスク15.6 で期待を直した）
        SkyAlbumHomeOverviewContentRow(
            code: "H15", title: "件数の画面・中断",
            input: .overview(
                Tables.counts(sky: 1, awaitingReview: 1, pending: [.interrupted: 1]),
                ending: .paused(roundProgress(.newPhotos, total: 4, judged: 1, sky: 1, pending: [.interrupted: 1], .pausedByUser)),
                applied: nil
            ),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: .pausedTitle,
                lines: [
                    .count(.skySectionTitle, 1), .count(.holdSectionTitle, 0), .count(.nonSkyLabel, 0),
                    .count(.pendingLabel, 1), .reasonCount(.pendingInterrupted, 1), .text(.pendingNote),
                    .countText(.awaitingReviewCount, 1), .albumNameText(.disableNote), .text(.resumeHint),
                ],
                actions: [.review, .resume(.newPhotos), .disable, .erase]
            )
        ),
        // H16（要件12.7）件数の画面・止まった直後（空き容量の不足）：「判定を止めました」・先頭に空き容量の文・最後に「再開」の案内
        SkyAlbumHomeOverviewContentRow(
            code: "H16", title: "件数の画面・止まった（空き容量）",
            input: .overview(.zero, ending: .stopped(roundProgress(.newPhotos, total: 2, .stopped(.storageFull))), applied: nil),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: .scanStoppedTitle,
                lines: [
                    .text(.errorStorageFull),
                    .count(.skySectionTitle, 0), .count(.holdSectionTitle, 0), .count(.nonSkyLabel, 0),
                    .count(.pendingLabel, 0), .albumNameText(.disableNote), .text(.resumeHint),
                ],
                actions: [.resume(.newPhotos), .disable, .erase]
            )
        ),
        // H17（タスク15.1 の申し送り）件数の画面・判定を組めなかった直後：題なし・先頭にもう一度の文。「新しい写真を判定」のまま
        SkyAlbumHomeOverviewContentRow(
            code: "H17", title: "件数の画面・組めなかった", input: .overview(.zero, ending: .classifierUnavailable, applied: nil),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: nil,
                lines: [
                    .text(.errorTryAgain),
                    .count(.skySectionTitle, 0), .count(.holdSectionTitle, 0), .count(.nonSkyLabel, 0),
                    .count(.pendingLabel, 0), .albumNameText(.disableNote),
                ],
                actions: [.newPhotos, .disable, .erase]
            )
        ),
        // H18〜H20 の操作は、2026-12-27 に利用者の承認で変えた（旧：[オフ・記録を消す]・[オフ]・[オフ]）
        // H18（P9）記録が読めない：読めない文と、もう一度・記録を消す（読めない記録ではオフを保存できないので、オフを置かない）
        SkyAlbumHomeOverviewContentRow(
            code: "H18", title: "記録が読めない", input: .storeUnavailable(.storeUnreadable),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: nil, lines: [.text(.errorStoreUnreadable)], actions: [.retry, .erase]
            )
        ),
        // H19（要件12.7）記録の空き容量の不足：空き容量の文と、もう一度・オフ（記録の消去を勧めない）
        SkyAlbumHomeOverviewContentRow(
            code: "H19", title: "記録の空き容量の不足", input: .storeUnavailable(.storageFull),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: nil, lines: [.text(.errorStorageFull)], actions: [.retry, .disable]
            )
        ),
        // H20 記録に書けない：もう一度を促す文と、もう一度・オフ
        SkyAlbumHomeOverviewContentRow(
            code: "H20", title: "記録に書けない", input: .storeUnavailable(.saveFailed),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: nil, lines: [.text(.errorTryAgain)], actions: [.retry, .disable]
            )
        ),
    ]

    /// 確定の結果の行の H 行（H21〜H23・タスク15.7）。結果の文（数とアルバムの名前を含む文）は、行の一番先頭（止まった理由の文より前）。
    /// 今の H 行の並び（contentRows）には入れない（今の壊した作りを流さないため）
    static let appliedRows: [SkyAlbumHomeOverviewContentRow] = [
        // H21 結果あり・終わった印なし：行の先頭に結果の文。追加済み 2 枚なので「新しい写真を判定」の後ろに追加済みの一覧への入口
        //   （タスク15.8 で操作の期待を直した）
        SkyAlbumHomeOverviewContentRow(
            code: "H21", title: "結果あり・終わった印なし", input: .overview(Tables.counts(sky: 2, added: 2), ending: nil, applied: 2),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: nil,
                lines: [
                    .countAlbumText(.addedSummary, 2),
                    .count(.skySectionTitle, 2), .count(.holdSectionTitle, 0), .count(.nonSkyLabel, 0),
                    .count(.pendingLabel, 0), .albumNameText(.disableNote),
                ],
                actions: [.newPhotos, .addedList, .disable, .erase]
            )
        ),
        // H22 結果あり・回し終えた・確かめていない写真あり：題「判定が終わりました」・行の先頭に結果の文・操作の先頭に入口。
        //   追加済み 1 枚なので「新しい写真を判定」の後ろに追加済みの一覧への入口（タスク15.8 で操作の期待を直した）
        SkyAlbumHomeOverviewContentRow(
            code: "H22", title: "結果あり・回し終えた・確かめていない写真あり",
            input: .overview(Tables.counts(sky: 2, awaitingReview: 1, added: 1), ending: .finished, applied: 1),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: .scanFinishedTitle,
                lines: [
                    .countAlbumText(.addedSummary, 1),
                    .count(.skySectionTitle, 2), .count(.holdSectionTitle, 0), .count(.nonSkyLabel, 0),
                    .count(.pendingLabel, 0), .countText(.awaitingReviewCount, 1), .albumNameText(.disableNote),
                ],
                actions: [.review, .newPhotos, .addedList, .disable, .erase]
            )
        ),
        // H23 結果あり・止まった回（理由あり）：結果の文が理由の文より前
        SkyAlbumHomeOverviewContentRow(
            code: "H23", title: "結果あり・止まった回（理由あり）",
            input: .overview(.zero, ending: .stopped(roundProgress(.newPhotos, total: 2, .stopped(.storageFull))), applied: 1),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: .scanStoppedTitle,
                lines: [
                    .countAlbumText(.addedSummary, 1), .text(.errorStorageFull),
                    .count(.skySectionTitle, 0), .count(.holdSectionTitle, 0), .count(.nonSkyLabel, 0),
                    .count(.pendingLabel, 0), .albumNameText(.disableNote), .text(.resumeHint),
                ],
                actions: [.resume(.newPhotos), .disable, .erase]
            )
        ),
    ]

    /// 一覧への入口とアルバムが消えた画面の H 行（H24〜H28・タスク15.8・要件8.8・8.22・9.1・9.11）。入口は、追加済み（手でも自動でも）・
    /// 除外がそれぞれ 1 枚以上のときだけ、先頭のスキャンの操作（「新しい写真を判定」か「再開」）の後ろに、追加済み → 除外の順で出す。
    /// 候補の確認への入口はその前（操作の一番先頭）のまま。題と行は入口で変わらない。
    /// 今の H 行の並び（contentRows・appliedRows）には入れない（今の壊した作りを流さないため）。どの行も Claudeが決めた
    static let manageRows: [SkyAlbumHomeOverviewContentRow] = [
        // H24（要件9.1）追加済み 1・除外 0：追加済みの一覧への入口だけ
        SkyAlbumHomeOverviewContentRow(
            code: "H24", title: "追加済み 1・除外 0", input: .overview(Tables.counts(sky: 1, added: 1), ending: nil, applied: nil),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: nil,
                lines: [
                    .count(.skySectionTitle, 1), .count(.holdSectionTitle, 0), .count(.nonSkyLabel, 0),
                    .count(.pendingLabel, 0), .albumNameText(.disableNote),
                ],
                actions: [.newPhotos, .addedList, .disable, .erase]
            )
        ),
        // H25（要件9.11）追加済み 0・除外 1：除外の一覧への入口だけ
        SkyAlbumHomeOverviewContentRow(
            code: "H25", title: "追加済み 0・除外 1", input: .overview(Tables.counts(sky: 1, excluded: 1), ending: nil, applied: nil),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: nil,
                lines: [
                    .count(.skySectionTitle, 1), .count(.holdSectionTitle, 0), .count(.nonSkyLabel, 0),
                    .count(.pendingLabel, 0), .albumNameText(.disableNote),
                ],
                actions: [.newPhotos, .excludedList, .disable, .erase]
            )
        ),
        // H26（要件5.12・9.1・9.11）両方 1 以上・確かめていない写真あり：先頭に候補の確認への入口、「新しい写真を判定」の後ろに
        //   追加済み → 除外の順で 2 つの入口
        SkyAlbumHomeOverviewContentRow(
            code: "H26", title: "両方・確かめていない写真あり",
            input: .overview(Tables.counts(sky: 3, awaitingReview: 1, added: 1, excluded: 1), ending: nil, applied: nil),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: nil,
                lines: [
                    .count(.skySectionTitle, 3), .count(.holdSectionTitle, 0), .count(.nonSkyLabel, 0),
                    .count(.pendingLabel, 0), .countText(.awaitingReviewCount, 1), .albumNameText(.disableNote),
                ],
                actions: [.review, .newPhotos, .addedList, .excludedList, .disable, .erase]
            )
        ),
        // H27（要件5.6・5.8・9.1・9.11）中断した直後・両方 1 以上：「再開」（新しい写真）の後ろに 2 つの入口
        SkyAlbumHomeOverviewContentRow(
            code: "H27", title: "中断・両方",
            input: .overview(
                Tables.counts(sky: 2, added: 1, excluded: 1, pending: [.interrupted: 1]),
                ending: .paused(roundProgress(.newPhotos, total: 3, judged: 2, sky: 2, pending: [.interrupted: 1], .pausedByUser)),
                applied: nil
            ),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: .pausedTitle,
                lines: [
                    .count(.skySectionTitle, 2), .count(.holdSectionTitle, 0), .count(.nonSkyLabel, 0),
                    .count(.pendingLabel, 1), .reasonCount(.pendingInterrupted, 1), .text(.pendingNote),
                    .albumNameText(.disableNote), .text(.resumeHint),
                ],
                actions: [.resume(.newPhotos), .addedList, .excludedList, .disable, .erase]
            )
        ),
        // H28（要件8.8・8.22）アルバムが消えた画面：題「「写真」アプリのアルバムが見つかりません」・作り直すと確かめ直せることの文。
        //   操作は「アルバムを作り直す」・「オフにする」・「記録を消す」
        SkyAlbumHomeOverviewContentRow(
            code: "H28", title: "アルバムが消えた", input: .albumMissing,
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: .albumMissingTitle, lines: [.text(.albumMissingMessage)], actions: [.recreate, .disable, .erase]
            )
        ),
    ]

    /// 件数の画面に足すものの H 行（H29〜H37・タスク15.5・要件8.13・10.7・12.5・12.9）。行の順と、ボタンを一覧の入口の前に置くことは
    /// 利用者が決めた。低電力の文を出す条件（再スキャンを始められる操作があるときだけ）と、どの行を置くかは Claudeが決めた。
    /// 今の H 行の並び（contentRows・appliedRows・manageRows）には入れない（今の壊した作りを流さないため）
    static let extrasRows: [SkyAlbumHomeOverviewContentRow] = [
        // H29（要件10.7）知らせだけ：件数の前に知らせの文、「新しい写真を判定」の後ろに「もう一度ぜんぶ判定する」
        SkyAlbumHomeOverviewContentRow(
            code: "H29", title: "知らせだけ", input: .overview(.zero, ending: nil, applied: nil, extras: extras(offersRescan: true)),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: nil,
                lines: [
                    .text(.rescanAvailableMessage),
                    .count(.skySectionTitle, 0), .count(.holdSectionTitle, 0), .count(.nonSkyLabel, 0),
                    .count(.pendingLabel, 0), .albumNameText(.disableNote),
                ],
                actions: [.newPhotos, .rescan, .disable, .erase]
            )
        ),
        // H30（要件8.13・8.20・10.7・12.5・12.9）全部入り：結果 → 知らせ → 低電力 → 件数 → まだ確かめていない写真 → 名前 → 大きさ →
        //   オフにしても残る文。操作は、確かめる → 新しい写真 → もう一度ぜんぶ → 一覧 2 つ → オフ → 記録を消す
        SkyAlbumHomeOverviewContentRow(
            code: "H30", title: "全部入り",
            input: .overview(
                Tables.counts(sky: 3, awaitingReview: 1, added: 1, excluded: 1), ending: .finished, applied: 1,
                extras: extras(offersRescan: true, lowPower: true, albumTitle: "わたしの空", storageBytes: 1_234_567)
            ),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: .scanFinishedTitle,
                lines: [
                    .countAlbumText(.addedSummary, 1), .text(.rescanAvailableMessage), .text(.lowPowerNotice),
                    .count(.skySectionTitle, 3), .count(.holdSectionTitle, 0), .count(.nonSkyLabel, 0),
                    .count(.pendingLabel, 0), .countText(.awaitingReviewCount, 1),
                    .labeledValue(.albumNameLabel, "わたしの空"), .labeledValue(.storageUsageLabel, "約1.2 MB"),
                    .albumNameText(.disableNote),
                ],
                actions: [.review, .newPhotos, .rescan, .addedList, .excludedList, .disable, .erase]
            )
        ),
        // H31（要件10.7・12.7）新しい写真の回が止まった（空き容量の不足）＋知らせ：理由の文が知らせより前。「再開」（新しい写真）の後ろに
        //   「もう一度ぜんぶ判定する」
        SkyAlbumHomeOverviewContentRow(
            code: "H31", title: "新しい写真の回が止まった・知らせ",
            input: .overview(
                .zero, ending: .stopped(roundProgress(.newPhotos, total: 2, .stopped(.storageFull))), applied: nil,
                extras: extras(offersRescan: true)
            ),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: .scanStoppedTitle,
                lines: [
                    .text(.errorStorageFull), .text(.rescanAvailableMessage),
                    .count(.skySectionTitle, 0), .count(.holdSectionTitle, 0), .count(.nonSkyLabel, 0),
                    .count(.pendingLabel, 0), .albumNameText(.disableNote), .text(.resumeHint),
                ],
                actions: [.resume(.newPhotos), .rescan, .disable, .erase]
            )
        ),
        // H32（要件12.5）再スキャンを中断＋低電力：「再開」が再スキャンを始めるので、低電力の文は出る。知らせとボタンは出さない
        SkyAlbumHomeOverviewContentRow(
            code: "H32", title: "再スキャンを中断・低電力",
            input: .overview(
                .zero, ending: .paused(roundProgress(.rescan, total: 2, .pausedByUser)), applied: nil, extras: extras(lowPower: true)
            ),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: .pausedTitle,
                lines: [
                    .text(.lowPowerNotice),
                    .count(.skySectionTitle, 0), .count(.holdSectionTitle, 0), .count(.nonSkyLabel, 0),
                    .count(.pendingLabel, 0), .albumNameText(.disableNote), .text(.resumeHint),
                ],
                actions: [.resume(.rescan), .disable, .erase]
            )
        ),
        // H33 低電力だけ：再スキャンを始められる操作が無いので、低電力の文を出さない
        SkyAlbumHomeOverviewContentRow(
            code: "H33", title: "低電力だけ", input: .overview(.zero, ending: nil, applied: nil, extras: extras(lowPower: true)),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: nil,
                lines: [
                    .count(.skySectionTitle, 0), .count(.holdSectionTitle, 0), .count(.nonSkyLabel, 0),
                    .count(.pendingLabel, 0), .albumNameText(.disableNote),
                ],
                actions: [.newPhotos, .disable, .erase]
            )
        ),
        // H34 新しい写真を中断＋低電力：「再開」は新しい写真なので、低電力の文を出さない
        SkyAlbumHomeOverviewContentRow(
            code: "H34", title: "新しい写真を中断・低電力",
            input: .overview(
                .zero, ending: .paused(roundProgress(.newPhotos, total: 2, .pausedByUser)), applied: nil,
                extras: extras(lowPower: true)
            ),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: .pausedTitle,
                lines: [
                    .count(.skySectionTitle, 0), .count(.holdSectionTitle, 0), .count(.nonSkyLabel, 0),
                    .count(.pendingLabel, 0), .albumNameText(.disableNote), .text(.resumeHint),
                ],
                actions: [.resume(.newPhotos), .disable, .erase]
            )
        ),
        // H35（要件8.13）名前だけ：件数の後・オフにしても残る文の前に、見出しと名前
        SkyAlbumHomeOverviewContentRow(
            code: "H35", title: "名前だけ", input: .overview(.zero, ending: nil, applied: nil, extras: extras(albumTitle: "わたしの空")),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: nil,
                lines: [
                    .count(.skySectionTitle, 0), .count(.holdSectionTitle, 0), .count(.nonSkyLabel, 0),
                    .count(.pendingLabel, 0), .labeledValue(.albumNameLabel, "わたしの空"), .albumNameText(.disableNote),
                ],
                actions: [.newPhotos, .disable, .erase]
            )
        ),
        // H36（要件12.9）大きさだけ：同じ場所に、見出しと大きさの文
        SkyAlbumHomeOverviewContentRow(
            code: "H36", title: "大きさだけ", input: .overview(.zero, ending: nil, applied: nil, extras: extras(storageBytes: 45600)),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: nil,
                lines: [
                    .count(.skySectionTitle, 0), .count(.holdSectionTitle, 0), .count(.nonSkyLabel, 0),
                    .count(.pendingLabel, 0), .labeledValue(.storageUsageLabel, "約45.6 KB"), .albumNameText(.disableNote),
                ],
                actions: [.newPhotos, .disable, .erase]
            )
        ),
        // H37（要件12.5・12.7）再スキャンが止まった（空き容量の不足）＋低電力：中断と同じく低電力の文は出る。理由の文がその前
        SkyAlbumHomeOverviewContentRow(
            code: "H37", title: "再スキャンが止まった・低電力",
            input: .overview(
                .zero, ending: .stopped(roundProgress(.rescan, total: 2, .stopped(.storageFull))), applied: nil,
                extras: extras(lowPower: true)
            ),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: .scanStoppedTitle,
                lines: [
                    .text(.errorStorageFull), .text(.lowPowerNotice),
                    .count(.skySectionTitle, 0), .count(.holdSectionTitle, 0), .count(.nonSkyLabel, 0),
                    .count(.pendingLabel, 0), .albumNameText(.disableNote), .text(.resumeHint),
                ],
                actions: [.resume(.rescan), .disable, .erase]
            )
        ),
    ]

    /// 表の行の名前（holdProblems に渡す）
    static var labels: [String] {
        displayRows.map(\.code) + contentRows.map(\.code)
    }

    /// 確定の結果の行を流し、期待と違った行・項目の破れを、行の順・項目の順に返す（空なら守れている・タスク15.7）
    @MainActor
    static func appliedProblems(content: SkyAlbumHomeScanContentDecider) -> [String] {
        var found: [String] = []
        for row in appliedRows {
            let actual = content(row.input)
            for item in SkyAlbumHomeContentItem.allCases {
                let differs = switch item {
                case .title: actual.title != row.expected.title
                case .lines: actual.lines != row.expected.lines
                case .actions: actual.actions != row.expected.actions
                }
                if differs {
                    found.append(contentLine(row, item))
                }
            }
        }
        return found
    }

    /// 一覧への入口とアルバムが消えた画面の行（H24〜H28）を流し、期待と違った行・項目の破れを、行の順・項目の順に返す
    /// （空なら守れている・タスク15.8。appliedProblems と同じ形）
    @MainActor
    static func manageProblems(content: SkyAlbumHomeScanContentDecider) -> [String] {
        var found: [String] = []
        for row in manageRows {
            let actual = content(row.input)
            for item in SkyAlbumHomeContentItem.allCases {
                let differs = switch item {
                case .title: actual.title != row.expected.title
                case .lines: actual.lines != row.expected.lines
                case .actions: actual.actions != row.expected.actions
                }
                if differs {
                    found.append(contentLine(row, item))
                }
            }
        }
        return found
    }

    /// 件数の画面に足すものの行（H29〜H37）を流し、期待と違った行・項目の破れを、行の順・項目の順に返す
    /// （空なら守れている・タスク15.5。manageProblems と同じ形）
    @MainActor
    static func extrasProblems(content: SkyAlbumHomeScanContentDecider) -> [String] {
        var found: [String] = []
        for row in extrasRows {
            let actual = content(row.input)
            for item in SkyAlbumHomeContentItem.allCases {
                let differs = switch item {
                case .title: actual.title != row.expected.title
                case .lines: actual.lines != row.expected.lines
                case .actions: actual.actions != row.expected.actions
                }
                if differs {
                    found.append(contentLine(row, item))
                }
            }
        }
        return found
    }

    /// 表を流し、期待と違った行・項目の破れを、D 行・H 行の順・項目の順に返す（空なら守れている）
    /// - Parameters:
    ///   - display: 表示の決め方（読み終えた後として渡す）
    ///   - content: 中身の決め方
    @MainActor
    static func problems(display: SkyAlbumHomeDisplayDecider, content: SkyAlbumHomeScanContentDecider) -> [String] {
        var found: [String] = []
        for row in displayRows where display(row.state, row.lastScan, true, row.lowPower, row.awaitingStart) != row.expected {
            found.append(displayLine(row))
        }
        for row in contentRows {
            let actual = content(row.input)
            for item in SkyAlbumHomeContentItem.allCases {
                let differs = switch item {
                case .title: actual.title != row.expected.title
                case .lines: actual.lines != row.expected.lines
                case .actions: actual.actions != row.expected.actions
                }
                if differs {
                    found.append(contentLine(row, item))
                }
            }
        }
        return found
    }

    /// D 行の破れの文
    static func displayLine(_ row: SkyAlbumHomeOverviewDisplayRow) -> String {
        "\(row.label)・表示：期待と違う"
    }

    /// H 行の破れの文
    static func contentLine(_ row: SkyAlbumHomeOverviewContentRow, _ item: SkyAlbumHomeContentItem) -> String {
        "\(row.label)・\(item.rawValue)：期待と違う"
    }
}

// MARK: - 作り直しの窓の表（タスク15.8）

/// 作り直しの窓に出す失敗の決め方の形（係の recreateAlbum の返り値を受け取り、窓に出す失敗を返す）
typealias SkyAlbumHomeRecreateAlertDecider = @MainActor (_ failure: SkyAlbumError?) -> SkyAlbumError?

/// A 行：係の recreateAlbum の返り値を、作り直しの窓に出すか
struct SkyAlbumHomeRecreateAlertRow {
    let code: String
    let title: String
    /// 係の recreateAlbum の返り値（nil＝作れた・もうあった・OFF で何もしなかった）
    let failure: SkyAlbumError?
    /// 窓に出す失敗（nil なら窓を出さない）
    let expected: SkyAlbumError?

    /// 破れの文に出す名前
    var label: String {
        "\(code) \(title)"
    }
}

/// 作り直しの窓の表（A 行と流し手・タスク15.8）。窓に出すのは、許可の不足・作る口の失敗・取り消しだけ（係の recreateInQueue と
/// 同じ分け方）。記録の失敗は係が storeUnavailable にして画面ごと替わり、記録に ID が無い（albumMissing）は失敗ではないので、
/// どちらも窓を出さない。どの行も Claudeが決めた。期待は直に書く
enum SkyAlbumHomeRecreateTable {
    /// 本物の決め方
    static let real: SkyAlbumHomeRecreateAlertDecider = { failure in
        SkyAlbumHomeViewModel.recreateAlert(for: failure)
    }

    /// A 行（A1〜A8）
    static let rows: [SkyAlbumHomeRecreateAlertRow] = [
        // A1 作れた・もうあった・OFF（返り値なし）→ 窓なし
        SkyAlbumHomeRecreateAlertRow(code: "A1", title: "返り値なし", failure: nil, expected: nil),
        // A2（P9）状態の行が読めない → 窓なし（記録が読めない画面が理由を出す）
        SkyAlbumHomeRecreateAlertRow(code: "A2", title: "記録が読めない", failure: .storeUnreadable, expected: nil),
        // A3 作った後に記録に書けない → 窓なし（記録が読めない画面が理由を出す）
        SkyAlbumHomeRecreateAlertRow(code: "A3", title: "記録に書けない", failure: .saveFailed, expected: nil),
        // A4（要件12.7）記録の空き容量の不足 → 窓なし（記録が読めない画面が理由を出す）
        SkyAlbumHomeRecreateAlertRow(code: "A4", title: "記録の空き容量の不足", failure: .storageFull, expected: nil),
        // A5 記録にアルバムの ID が無い（準備を読み直す合図・失敗ではない）→ 窓なし
        SkyAlbumHomeRecreateAlertRow(code: "A5", title: "記録に ID が無い", failure: .albumMissing, expected: nil),
        // A6（要件4.14）許可の不足 → そのまま窓に出す
        SkyAlbumHomeRecreateAlertRow(
            code: "A6", title: "許可の不足", failure: .permissionInsufficient(.limited), expected: .permissionInsufficient(.limited)
        ),
        // A7（要件8.9）作る口の失敗 → そのまま窓に出す
        SkyAlbumHomeRecreateAlertRow(code: "A7", title: "作る口の失敗", failure: .createFailed(.other), expected: .createFailed(.other)),
        // A8 取り消し → そのまま窓に出す（文が無いので、画面は題だけを出す）
        SkyAlbumHomeRecreateAlertRow(code: "A8", title: "取り消し", failure: .cancelled, expected: .cancelled),
    ]

    /// 表を流し、期待と違った行の破れを、行の順に返す（空なら守れている）
    /// - Parameter alert: 窓に出す失敗の決め方
    @MainActor
    static func problems(alert: SkyAlbumHomeRecreateAlertDecider) -> [String] {
        var found: [String] = []
        for row in rows where alert(row.failure) != row.expected {
            found.append(line(row))
        }
        return found
    }

    /// A 行の破れの文
    static func line(_ row: SkyAlbumHomeRecreateAlertRow) -> String {
        "\(row.label)・作り直しの窓：期待と違う"
    }
}

// MARK: - 再スキャンの知らせの表（タスク15.5）

/// 判定のしかたが新しくなった知らせと「もう一度ぜんぶ判定する」を出すかの決め方の形（最後の回と、ほかの版で判定した写真があるか）
typealias SkyAlbumHomeRescanOfferDecider = @MainActor (_ lastScan: SkyScanProgress?, _ hasOtherVersion: Bool?) -> Bool

/// V 行：最後の回とほかの版の有無で、知らせとボタンを出すか
struct SkyAlbumHomeRescanOfferRow {
    let code: String
    let title: String
    /// 係の最後の回（無ければ nil）
    let lastScan: SkyScanProgress?
    /// ほかの版で判定した写真があるか（まだ読めていなければ nil）
    let hasOtherVersion: Bool?
    /// 出すなら true
    let expected: Bool

    /// 破れの文に出す名前
    var label: String {
        "\(code) \(title)"
    }
}

/// 再スキャンの知らせの表（V 行と流し手・タスク15.5・要件10.7）。番号の V は係の開いたときの台本（SkyAlbumCoordinatorOpenTests）とも
/// 重なるが、このファイルの中では重ならない（案の記号のまま）。期待は直に書く
///
/// 再スキャンを途中で止めたら「再開」だけ・回し終えた直後は出さない、は案で利用者が承認した。残りの行は Claudeが決めた
enum SkyAlbumHomeRescanOfferTable {
    private typealias Table = SkyAlbumHomeOverviewTable

    /// 本物の決め方
    static let real: SkyAlbumHomeRescanOfferDecider = { lastScan, hasOtherVersion in
        SkyAlbumHomeViewModel.offersRescan(lastScan: lastScan, hasOtherVersion: hasOtherVersion)
    }

    /// V 行（V1〜V13）
    static let rows: [SkyAlbumHomeRescanOfferRow] = [
        // V1 まだ読めていない → 出さない
        SkyAlbumHomeRescanOfferRow(code: "V1", title: "まだ読めていない", lastScan: nil, hasOtherVersion: nil, expected: false),
        // V2 ほかの版の写真が無い → 出さない
        SkyAlbumHomeRescanOfferRow(code: "V2", title: "ほかの版なし", lastScan: nil, hasOtherVersion: false, expected: false),
        // V3〜V13 はどれも、ほかの版の写真がある
        // V3 最後の回が無い（アプリを開き直した後など）→ 出す
        SkyAlbumHomeRescanOfferRow(code: "V3", title: "最後の回なし", lastScan: nil, hasOtherVersion: true, expected: true),
        // V4・V5 初回・新しい写真を回し終えた → 出す
        SkyAlbumHomeRescanOfferRow(
            code: "V4", title: "初回を回し終えた", lastScan: Table.lastScan(.initial, .completed), hasOtherVersion: true, expected: true
        ),
        SkyAlbumHomeRescanOfferRow(
            code: "V5", title: "新しい写真を回し終えた", lastScan: Table.lastScan(.newPhotos, .completed), hasOtherVersion: true,
            expected: true
        ),
        // V6〜V8 新しい写真を中断・止まった（理由なし・理由あり）→ 出す（「再開」は新しい写真だけなので、代わりにならない）
        SkyAlbumHomeRescanOfferRow(
            code: "V6", title: "新しい写真を中断", lastScan: Table.lastScan(.newPhotos, .pausedByUser), hasOtherVersion: true,
            expected: true
        ),
        SkyAlbumHomeRescanOfferRow(
            code: "V7", title: "新しい写真が止まった（理由なし）", lastScan: Table.lastScan(.newPhotos, .stopped(nil)),
            hasOtherVersion: true, expected: true
        ),
        SkyAlbumHomeRescanOfferRow(
            code: "V8", title: "新しい写真が止まった（理由あり）", lastScan: Table.lastScan(.newPhotos, .stopped(.storageFull)),
            hasOtherVersion: true, expected: true
        ),
        // V9〜V11 再スキャンを中断・止まった（理由なし・理由あり）→ 出さない（「再開」が同じことをする）
        SkyAlbumHomeRescanOfferRow(
            code: "V9", title: "再スキャンを中断", lastScan: Table.lastScan(.rescan, .pausedByUser), hasOtherVersion: true,
            expected: false
        ),
        SkyAlbumHomeRescanOfferRow(
            code: "V10", title: "再スキャンが止まった（理由なし）", lastScan: Table.lastScan(.rescan, .stopped(nil)),
            hasOtherVersion: true, expected: false
        ),
        SkyAlbumHomeRescanOfferRow(
            code: "V11", title: "再スキャンが止まった（理由あり）", lastScan: Table.lastScan(.rescan, .stopped(.storageFull)),
            hasOtherVersion: true, expected: false
        ),
        // V12 再スキャンを回し終えた → 出さない（残ったのは、判定し直せなかった写真）
        SkyAlbumHomeRescanOfferRow(
            code: "V12", title: "再スキャンを回し終えた", lastScan: Table.lastScan(.rescan, .completed), hasOtherVersion: true,
            expected: false
        ),
        // V13（案の穴4）再スキャンの判定を組めなかった → 出す（始めていない。「再開」も出ない）
        SkyAlbumHomeRescanOfferRow(
            code: "V13", title: "再スキャンの判定を組めなかった", lastScan: Table.lastScan(.rescan, .stopped(.classifierUnavailable)),
            hasOtherVersion: true, expected: true
        ),
    ]

    /// 表を流し、期待と違った行の破れを、行の順に返す（空なら守れている）
    /// - Parameter offer: 知らせとボタンを出すかの決め方
    @MainActor
    static func problems(offer: SkyAlbumHomeRescanOfferDecider) -> [String] {
        var found: [String] = []
        for row in rows where offer(row.lastScan, row.hasOtherVersion) != row.expected {
            found.append(line(row))
        }
        return found
    }

    /// V 行の破れの文
    static func line(_ row: SkyAlbumHomeRescanOfferRow) -> String {
        "\(row.label)・知らせ：期待と違う"
    }
}

// MARK: - 片付け（タスク15.4）

/// 片付けの確かめ：ViewModel を手放した後、低電力の知らせの流れ（偽物の端末の状態の流れ）が外れるか
///
/// 作った直後に流れが 1 本あることを先に見る（0 本のまま緑に化けないため）。外れるのは、ViewModel の deinit が知らせを読む Task を
/// 止め、流れの終わりで偽物が手放すとき（上限つきで待つ）
enum SkyAlbumHomeCleanupCheck {
    private typealias Script = SkyAlbumCoordinatorScript

    /// 作った直後に、知らせの流れが 1 本でないときの破れの文
    static let premiseLine = "作った直後に、低電力の知らせの流れが 1 本でない"
    /// 手放しても、知らせの流れが外れないときの破れの文
    static let lingeringLine = "ViewModel を手放しても、低電力の知らせの流れが外れない"

    /// 作って手放し、破れを返す（空なら守れている）
    @MainActor
    static func problems(_ make: SkyAlbumHomeModelFactory) async -> [String] {
        let library = FakeSkyLibrary(photos: Script.scanPhotos, authorization: .authorized)
        let store = FakeSkyRecordStore(state: Script.on(.authorized))
        let classifier = FakeSkyClassifier(library: library)
        let conditions = FakeSkyDeviceConditions()
        let stoppedClock = Script.clock
        let scanner = SkyPhotoScanner(
            reader: library, classifier: classifier, store: store, conditions: conditions, policy: Script.policy,
            now: { stoppedClock }
        )
        let parts = Script.parts(
            library: library, store: store, scanner: scanner, conditions: conditions, notificationCenter: NotificationCenter(),
            log: SkyAlbumCoordinatorEventLog()
        )
        let coordinator = SkyAlbumCoordinator(
            permission: parts.permission, store: parts.store, scanner: parts.scanner, reader: parts.reader,
            history: parts.history, configuration: parts.configuration, conditions: parts.conditions, exit: parts.exit,
            notificationCenter: parts.notificationCenter, uptime: parts.uptime, now: parts.now, logEvent: parts.logEvent,
            recordError: parts.recordError
        )
        var found: [String] = []
        // 作って、生きている間に流れの数を読み、手放す（この関数から戻ると ViewModel への参照は無くなる）
        if streamsWhileAlive(make, coordinator: coordinator, conditions: conditions) != 1 {
            found.append(premiseLine)
        }
        let deadline = Date().addingTimeInterval(Script.waitSeconds)
        while conditions.activeStreamCount != 0, Date() < deadline {
            // 待つ間は主スレッドを手放す（止めた Task の終わりと、流れの手放しが乗れるように）
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        if conditions.activeStreamCount != 0 {
            found.append(lingeringLine)
        }
        return found
    }

    /// ViewModel を作り、生きている間に偽物の流れの数を読む（戻ると ViewModel を手放す）
    @MainActor
    private static func streamsWhileAlive(
        _ make: SkyAlbumHomeModelFactory, coordinator: SkyAlbumCoordinator, conditions: FakeSkyDeviceConditions
    ) -> Int {
        let model = make(coordinator, Script.albumTitle, conditions)
        return withExtendedLifetime(model) {
            conditions.activeStreamCount
        }
    }
}

// MARK: - 本物の確かめ

final class SkyAlbumHomeViewModelTests: XCTestCase {
    /// N1〜N24：係が off で開いたときの読みを終えるまでは読み込み中、読み終えて off なら説明、off 以外なら待たずに出す。
    /// 未決定でオンにすると理由の画面（許可はまだ求めない）、「続ける」で 1 回だけ求め、答えの画面になる（全写真は初回の前の画面・
    /// 限定・拒否はそれぞれの画面）。限定・拒否・制限の端末でオンにすると、それぞれの画面（求めない）。ON・未決定の端末で開くと
    /// 理由の画面（求めない）。オフにすると説明（読み込み中に戻らない）。開いたときの読みは 1 回だけ。
    /// 初回の前は初回の前の画面、初回済みは件数の画面（記録の今の件数）。「写真をスキャン」・「新しい写真を判定」を回し終えると
    /// 終わった印つきの件数の画面（回し終えた後に開いても）。記録を消すと説明に戻り、消せなければ記録が読めない画面で失敗を持つ。
    /// スキャンを始める操作の直後は押した後の準備、スキャン中はこの回の進み具合。中断すると「中断しました」で、再開は止まった回の
    /// 種類で始め直す。記録が読めない端末で開くと記録が読めない画面で、消すと説明に戻る。低電力の切り替えで行が出し直る。
    /// 名前は写真アプリでの今の名前、無ければ設定の決まった名前（2026-12-04 の問2・問3・タスク15.2・タスク15.3・タスク15.4）
    func testHomeScriptHolds() async {
        let scenes = SkyAlbumHomeScript.allScenes
        let problems = await SkyAlbumHomeScript.problems(scenes, SkyAlbumHomeScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }

    /// P1〜P5・C1〜C4（タスク15.2）：needsPermission の許可の状態ごとの画面（全写真は仮の表示）と、
    /// 許可の画面の種類ごとの題・文・操作（制限は設定アプリの操作も「続ける」も出さない）
    func testPermissionTableHolds() async {
        let problems = await SkyAlbumHomePermissionTable.problems(
            display: SkyAlbumHomePermissionTable.realDisplay,
            content: SkyAlbumHomePermissionTable.realContent
        )
        XCTAssertEqual(
            SkyRuleTable.holdProblems(labels: SkyAlbumHomePermissionTable.labels, problems: problems), []
        )
    }

    /// D1〜D16・H1〜H20（タスク15.3・タスク15.4）：係の状態と最後の回と低電力と押した後の印ごとの画面（終わり方の写し・
    /// 低電力は初回の前だけ・押した後の印は初回の前と件数の画面だけ・アルバムが消えたはアルバムが消えた画面〔タスク15.8 で直した〕）と、
    /// 初回の前の画面・件数の画面・スキャン中・記録が読めない画面の題・行・操作（4 つの区分とこの回の 6 つは 0 枚でも出す・
    /// 理由は 1 枚以上だけを決まった順に・
    /// 注と候補は 1 枚以上のときだけ・理由の文は先頭・低電力の行は「再開」の案内の前・「再開」はその回の種類・組めなかった回は
    /// 「再開」にしない・記録を消す操作は件数の画面と読めない記録の画面だけ）
    func testOverviewTableHolds() async {
        let problems = await SkyAlbumHomeOverviewTable.problems(
            display: SkyAlbumHomeOverviewTable.realDisplay,
            content: SkyAlbumHomeOverviewTable.realContent
        )
        XCTAssertEqual(
            SkyRuleTable.holdProblems(labels: SkyAlbumHomeOverviewTable.labels, problems: problems), []
        )
    }

    /// 片付け（タスク15.4）：作った直後に低電力の知らせの流れが 1 本あり、ViewModel を手放すと上限つきで外れる
    func testCleanupHolds() async {
        let problems = await SkyAlbumHomeCleanupCheck.problems(SkyAlbumHomeScript.real)
        XCTAssertEqual(problems, [])
    }

    /// N25（タスク15.7・要件8.20・問3）：確定で入れると、件数が変わり、ViewModel が係の結果の覚えを写す
    func testHomeAppliedScriptHolds() async {
        let scenes = SkyAlbumHomeScript.appliedScenes
        let problems = await SkyAlbumHomeScript.problems(scenes, SkyAlbumHomeScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }

    /// H21〜H23（タスク15.7・要件8.20）：確定の結果があれば、件数の画面の行の一番先頭（止まった理由の文より前）に結果の文
    /// （H21・H22 の操作の、追加済みの一覧への入口はタスク15.8 で足した）。
    /// 場面の番号は今の N 場面とも H 行とも重ならない
    func testAppliedRowsHold() async {
        let rows = SkyAlbumHomeOverviewTable.appliedRows
        let problems = await SkyAlbumHomeOverviewTable.appliedProblems(content: SkyAlbumHomeOverviewTable.realContent)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: rows.map(\.code), problems: problems), [])
        let codes = (SkyAlbumHomeScript.allScenes + SkyAlbumHomeScript.appliedScenes).map(\.code)
            + (SkyAlbumHomeOverviewTable.contentRows + rows).map(\.code)
        XCTAssertEqual(Set(codes).count, codes.count)
    }

    /// N26〜N28（タスク15.8・要件8.8・8.9・8.22）：記録の ID のアルバムが消えた端末で開くとアルバムが消えた画面。作り直すと件数の画面で
    /// 窓は出さない。続けて 2 回押しても係の作り直しは 1 回だけ。作る口が断るとアルバムが消えた画面のままで、窓に作る口の失敗を出す。
    /// 場面の番号は今の N 場面・H 行・A 行と重ならない
    func testHomeMissingScriptHolds() async {
        let scenes = SkyAlbumHomeScript.missingScenes
        let problems = await SkyAlbumHomeScript.problems(scenes, SkyAlbumHomeScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
        let codes = Self.numberedCodes
        XCTAssertEqual(Set(codes).count, codes.count)
    }

    /// H24〜H28（タスク15.8・要件8.8・8.22・9.1・9.11）：追加済み・除外がそれぞれ 1 枚以上のときだけ、先頭のスキャンの操作の後ろに
    /// 一覧への入口を追加済み → 除外の順で出す（候補の確認への入口は一番先頭のまま）。アルバムが消えた画面の題・文・操作。
    /// 行の番号は N 場面・今の H 行・A 行と重ならない
    func testManageRowsHold() async {
        let rows = SkyAlbumHomeOverviewTable.manageRows
        let problems = await SkyAlbumHomeOverviewTable.manageProblems(content: SkyAlbumHomeOverviewTable.realContent)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: rows.map(\.code), problems: problems), [])
        let codes = Self.numberedCodes
        XCTAssertEqual(Set(codes).count, codes.count)
    }

    /// A1〜A8（タスク15.8）：作り直しの窓に出すのは、許可の不足・作る口の失敗・取り消しだけ（記録の失敗・記録に ID が無い・
    /// 返り値なしは出さない）。行の番号は N 場面・H 行と重ならない
    func testRecreateAlertRowsHold() async {
        let rows = SkyAlbumHomeRecreateTable.rows
        let problems = await SkyAlbumHomeRecreateTable.problems(alert: SkyAlbumHomeRecreateTable.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: rows.map(\.code), problems: problems), [])
        let codes = Self.numberedCodes
        XCTAssertEqual(Set(codes).count, codes.count)
    }

    /// N29〜N38（タスク15.5・要件8.13・10.7・12.5・12.9）：件数の画面に足すもの。添え物は、開いたときに 1 回と、件数でない状態から件数に
    /// 替わったときだけ読み、件数のままでは読み直さない。件数でなくなったら捨てる。ほかの版の写真があれば知らせが出て、再スキャンを
    /// 回し終えた直後は出ない。オンに戻すとアルバムと見比べて今の名前が出る（保存に失敗したら比べない）。アルバムが無ければ名前は無し。
    /// 低電力の切り替えも写す。場面の番号は今の N 場面・H 行・A 行・V 行と重ならない
    func testHomeExtrasScriptHolds() async {
        let scenes = SkyAlbumHomeScript.extrasScenes
        let problems = await SkyAlbumHomeScript.problems(scenes, SkyAlbumHomeScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
        let codes = Self.numberedCodes
        XCTAssertEqual(Set(codes).count, codes.count)
    }

    /// H29〜H37（タスク15.5・要件8.13・10.7・12.5・12.9）：知らせの文とボタンは一緒に出し、文は止まった理由の後・件数の前、ボタンは
    /// 先頭のスキャンの操作の後ろ・一覧の入口の前。低電力の文は、再スキャンを始められる操作があるときだけ。名前と大きさは値があるものだけ、
    /// オフにしても残る文の前
    func testExtrasRowsHold() async {
        let rows = SkyAlbumHomeOverviewTable.extrasRows
        let problems = await SkyAlbumHomeOverviewTable.extrasProblems(content: SkyAlbumHomeOverviewTable.realContent)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: rows.map(\.code), problems: problems), [])
    }

    /// V1〜V13（タスク15.5・要件10.7）：ほかの版の写真が無い・まだ読めていないときは出さない。あるときは、再スキャンを始めて途中で
    /// 止めた・止まった・回し終えた直後だけ出さない（判定を組めなかった回は始めていないので出す）
    func testRescanOfferRowsHold() async {
        let rows = SkyAlbumHomeRescanOfferTable.rows
        let problems = await SkyAlbumHomeRescanOfferTable.problems(offer: SkyAlbumHomeRescanOfferTable.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: rows.map(\.code), problems: problems), [])
    }

    /// N 場面・H 行・A 行・V 行の番号の全部（番号の重なりの確かめに使う・タスク15.8。testAppliedRowsHold の形に、新しい並びを足した。
    /// V 行と、足すものの場面・行はタスク15.5 で足した）
    private static var numberedCodes: [String] {
        // 型の確かめが長くならないよう、N・H・A・V を分けてからつなぐ
        let scenes: [String] = (SkyAlbumHomeScript.allScenes + SkyAlbumHomeScript.appliedScenes + SkyAlbumHomeScript.missingScenes
            + SkyAlbumHomeScript.extrasScenes).map(\.code)
        let rows: [String] = (SkyAlbumHomeOverviewTable.contentRows + SkyAlbumHomeOverviewTable.appliedRows
            + SkyAlbumHomeOverviewTable.manageRows + SkyAlbumHomeOverviewTable.extrasRows).map(\.code)
        let alerts: [String] = SkyAlbumHomeRecreateTable.rows.map(\.code)
        let offers: [String] = SkyAlbumHomeRescanOfferTable.rows.map(\.code)
        return scenes + rows + alerts + offers
    }
}
