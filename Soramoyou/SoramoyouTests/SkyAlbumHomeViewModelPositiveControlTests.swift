//
//  SkyAlbumHomeViewModelPositiveControlTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの最初の画面の状態の陽性対照（Kiro sky-photo-auto-album タスク15.1 の後半・タスク15.2・タスク15.3・タスク15.4）
//
//  - 1 か所だけ壊した ViewModel（FlawedSkyAlbumHomeViewModel＝本物の写し）を、本物と同じ台本（SkyAlbumHomeViewModelTests の
//    N 場面）と許可の表（P 行・C 行）と件数の表（D 行・H 行）と片付けの確かめに流し、見つけた破れが壊した所の分とぴったり同じで、
//    本物の確かめ（破れが空）が XCTExpectFailure の中で赤になることを見る（SkyRuleTable.assertFlawCaught）。期待の破れ（赤のマス）は、
//    書いた後・流す前に、壊した流れを場面ごとにたどって手で決めた。どの壊し方も、N 場面と 2 つの表と片付けの全部に流す
//    （壊していない側の破れが空であることも見る）
//  - 番号は Z14〜Z22（タスク15.1 の後半）と Z24〜Z30（タスク15.2）と Z31〜Z45（タスク15.3）と Z46〜Z63（タスク15.4）と
//    Z95〜Z96（タスク15.6。件数の画面の入口。Z64〜Z94 は係と確認の画面の陽性対照）。
//    Z1〜Z13 は 15.1 の前半、Z23 は 15.1 の問7（係の陽性対照）。タスク15.4 で、表示の形（終わり方・低電力・押した後の準備・
//    スキャン中・記録が読めない画面）と場面（N21〜N24）と項目（押した直後・スキャン中）が増えたので、Z14〜Z45 の赤のマスもたどり直した
//  - 写しも本物と同じく、状態と最後の回を作ったときに係から写し、あとは購読で流れてきた値と読み終わりの印だけから決める
//    （タスク15.3。読み終わりでも係を読み直さない。読み直すと、購読を壊しても読み終えた後の表示が本物と同じになるため）
//  - 赤の無いマスは、宣言した赤のマスを機械で集めて数えた（タスク15.4）
//  - 赤の無いマス（N の 288 マス中 191。タスク15.8 で項目「作り直しの窓」を足して 264 マス中 167 から増えた）：
//    N1〜N24 の作り直しの窓の 24 マス全部（どの場面も作り直さない）・
//    前提の 24 マス全部（ViewModel を作る前に整える前置きなので、ViewModel を壊しても変わらない）・
//    N1 の読みの途中・押した直後・スキャン中・操作の後・名前・アルバムを読んだ回数・許可を求めた回数・消去の失敗／
//    N2・N7〜N9・N14 の読みの途中・押した直後・スキャン中・名前・アルバムを読んだ回数・消去の失敗／
//    N3・N4 の押した直後・スキャン中・操作の後・許可を求めた回数・消去の失敗／
//    N5・N18 の読みの途中・押した直後・スキャン中・許可を求めた回数・消去の失敗／
//    N6・N20 の読みの途中・押した直後・スキャン中・操作の後・許可を求めた回数・消去の失敗／
//    N10〜N12・N23・N24 の読みの途中・押した直後・スキャン中・名前・アルバムを読んだ回数・許可を求めた回数・消去の失敗／
//    N13・N15 の読みの途中・押した直後・スキャン中・操作の後・名前・アルバムを読んだ回数・許可を求めた回数・消去の失敗／
//    N16 の読みの途中・スキャン中・名前・アルバムを読んだ回数・許可を求めた回数・消去の失敗／
//    N17 の読みの途中・スキャン中・許可を求めた回数・消去の失敗／N19 の読みの途中・押した直後・スキャン中・許可を求めた回数／
//    N21 の読みの途中・名前・アルバムを読んだ回数・許可を求めた回数・消去の失敗／N22 の読みの途中・許可を求めた回数・消去の失敗
//  - 赤の無いマス（許可の表の 17 マス中 9）：C1 の題・文／C2 の題・文・操作／C3 の題・操作／C4 の題・文。
//    C 行が種類を全部覆うかの確かめにも、陽性対照は無い
//  - 赤の無いマス（件数の表の 76 マス中 25）：D3 の表示／H1 の題・行／H2 の題／H4 の題／
//    H6 の題／H7 の題・操作／H8 の題・操作／H9 の題／H11 の題・行／H12〜H14・H16・H17 の題／H18・H19 の題・行／
//    H20 の題・行・操作（タスク15.6 の Z95・Z96 で、H2〜H6 の操作が全部赤になった。H2・H4・H6 の操作は Z95、H3・H5 の操作は Z96。
//    タスク15.8 の Z138 で D9 の表示が赤になり、76 マス中 26 から 25 になった）
//  - 赤の無い確かめ（片付け）：作った直後に流れが 1 本あるかの確かめ（壊し方を置いていない）
//  - 赤の無いマスは、ほかの場面・行で同じ決め事が赤になるか、ここを変える作りを置いていない所（陽性対照が無いので、検証済みとは言わない）。
//    このうち、読みを止めない場面（N1・N2・N5〜N24）の「読みの途中」と、スキャンを始めない場面（N1〜N15・N18〜N20・N23・N24）の
//    「押した直後」と、中断しない場面（N1〜N20・N23・N24）の「スキャン中」と、操作の無い場面（N1・N3・N4・N6・N13・N15・N20）の
//    「操作の後」と、記録を消さない場面（N1〜N17・N20〜N22・N24）の「消去の失敗」と、作り直さない場面（N1〜N24）の「作り直しの窓」
//    （タスク15.8）は、どれも空どうしの比べ（nil と nil・[] と []）で、
//    そもそも確かめになっていない。N13 の名前・アルバムを読んだ回数（全写真でなければ開いたときにアルバムを読まない）と、
//    N23 の名前・アルバムを読んだ回数（状態の行が読めなければアルバムを読まない）は係の決め事で、ViewModel を壊しても変わらない。
//    N18・N23 の消去の失敗（消せたら nil）は空どうしではないが、壊し方を置いていない
//  - 限り：メインの外で低電力の知らせを受けて落ちる作りは、陽性対照にしていない（落ちると XCTExpectFailure で受けられず、
//    テスト全体が止まるため）。Z63 の写しは手放されないので、流した後もテストのプロセスの中に残る（その偽物の流れは閉じない）
//  - タスク15.7 の壊した作り（Z123・Z124）は、今の確かめの全部（N・P・C・D・H・片付け）と、新しい N25・H21〜H23 に流す
//    （今の確かめは赤にならない＝壊していない側の破れが空であることを見る）。今の作り（Z1〜Z63・Z95・Z96）は N25・H21〜H23 に流さない。
//    N25 の結果の覚え以外の項目と、H21〜H23 の題には、ここを変える作りを置いていない（検証済みとは言わない）。
//    H21〜H23 の操作は、タスク15.8 の Z136（H21〜H23）・Z137（H21・H22）で赤になった
//  - タスク15.8 の壊した作り（Z136〜Z141。どれも Claudeが決めた）は、今の確かめの全部（N・P・C・D・H・片付け）と、N25・H21〜H23 と、
//    新しい N26〜N28（missingScenes）・H24〜H28（manageRows）・A1〜A8（作り直しの窓の表）に、この順につないで流す（managedProblems）。
//    今の作り（Z14〜Z63・Z95・Z96・Z123・Z124）は N26〜N28・H24〜H28・A1〜A8 に流さない（今の慣例）。
//    写しにも本物のタスク15.8 の変更（アルバムが消えた画面・一覧への入口・作り直しと窓）を入れたので、今の作りがもう当たっている
//    D9（期待をアルバムが消えた画面に直した）と H21・H22（操作の期待に入口を足した）の、今の作りの赤のマスもたどり直した：
//    D9 は、どの今の作りも消えた状態の決め方を変えず、表から読み終えた後・低電力なし・押した後の印なしで渡すので、本物と同じ
//    （Z14 の読み終わりの待ち・Z55 の低電力・Z58 の押した後の印も効かない）。H21・H22 を流す Z123・Z124 は、入口の足し方を変えないので
//    操作は本物と同じ（Z124 の行の赤だけ）。今の H 行（H1〜H20）は追加済みも除外も 0 枚なので、入口を足しても変わらない。
//    今の作りの宣言した赤のマスは、どれも変わらない（流していない）
//  - 赤の無いマス（タスク15.8 の新しい行・場面。宣言した赤のマスを機械で数えた）：
//    H24〜H28 の 15 マス中 11（H24〜H27 の題・行と、H28 の題・行・操作。アルバムが消えた画面の中身には壊し方を置いていない）／
//    A1〜A8 の 8 マス中 1（A1）／N26〜N28 の 36 マス中 30（3 場面の前提・開いた直後・読みの途中・押した直後・スキャン中・名前・
//    許可を求めた回数・消去の失敗と、N26・N28 のアルバムを読んだ回数と、N26・N27 の操作の後・作り直しの窓）。
//    このうち、読みの途中・押した直後・スキャン中・消去の失敗と、N26・N27 の作り直しの窓は空どうしの比べ。
//    限り：作り直しの間のボタン（isRecreating）・窓を閉じる（dismissRecreateFailure）には、場面も壊し方も無い（検証済みとは言わない）
//  - タスク15.5 の壊した作り（Z172〜Z193。どれも Claudeが決めた。Z142〜Z171 は一覧の画面・規則・係の陽性対照）は、今の確かめの全部
//    （managedProblems と同じ）と、新しい N29〜N38（extrasScenes）・H29〜H37（extrasRows）・V1〜V13（再スキャンの知らせの表）に、
//    この順につないで流す（extrasProblems）。今の作り（Z14〜Z141）は、新しい並びに流さない（今の慣例）。
//    写しにも本物のタスク15.5 の変更（足すもの・添え物の読み・オンにした後の見比べ・もう一度ぜんぶ判定する）を入れた。
//    今の作りの赤のマスは変わらない見込み：今の H 行は足すものなしで渡し、今の N 場面は足すものを比べない。添え物の読みはアルバムを
//    読まず・許可を求めず・状態を流さない。今の N 場面のオンは、どれも件数の画面にならないので見比べない
//  - 赤の無いマス（タスク15.5 の新しい行・場面。宣言した赤のマスを数えた）：
//    H29〜H37 の 27 マス中 15（9 行の題と、H32〜H37 の操作）／V1〜V13 の 13 マス中 1（V3）／
//    N29〜N38 の 150 マス中 122（結果の覚えは見ないので数えない）。赤になるのは、読み終えた後の足すもの（10 場面とも）・操作の後の足すもの
//    （操作のある N29・N30・N32〜N36・N38）・写真の並びを読んだ回数（N29〜N31・N33・N37・N38）と、N35 の操作の後・名前・
//    アルバムを読んだ回数と、N36 の操作の後だけ。N31・N37 の操作の後の足すものは空どうしの比べ
//  - 限り（タスク15.5）：添え物の読みの間に画面を閉じる・答えが件数でなくなった後に届く・名前だけが変わったときの決め直しには、
//    場面も壊し方も無い（検証済みとは言わない）
//

import Combine
import Foundation
@testable import Soramoyou
import XCTest

// MARK: - 壊した ViewModel

/// 1 か所だけ壊した最初の画面の状態（SkyAlbumHomeViewModel の写し。壊していない所は本物と同じ）
@MainActor
final class FlawedSkyAlbumHomeViewModel: SkyAlbumHomeModelUnderTest {
    private typealias Display = SkyAlbumHomeViewModel.Display
    private typealias ScanEnding = SkyAlbumHomeViewModel.ScanEnding
    private typealias ScanContent = SkyAlbumHomeViewModel.ScanContent
    private typealias ScanLine = SkyAlbumHomeViewModel.ScanLine
    private typealias ScanAction = SkyAlbumHomeViewModel.ScanAction
    private typealias OverviewExtras = SkyAlbumHomeViewModel.OverviewExtras

    /// 壊し方
    enum Flaw {
        /// Z14（問3）：係がもう off 以外でも、開いたときの読みの終わりまで読み込み中にする
        case alwaysWaitsForRead
        /// Z15（問3）：開いたときの読みを待たず、off なら初めから説明を出す
        case neverWaits
        /// Z16：係の状態の変化を追わない（$state を購読しない。状態の写しは作ったときの値のまま）
        case ignoresStateChanges
        /// Z17（タスク14.4 の申し送り）：開いたときに refreshOnOpen でなく reloadState を呼ぶ
        case reloadsInsteadOfComparing
        /// Z18（タスク14.4 の申し送り）：開くたびに refreshOnOpen を呼ぶ（1 回だけにしない）
        case comparesOnEveryOpen
        /// Z19（設計の名前の宿題）：名前をいつも設定の決まった名前にする（係の今の名前を見ない）
        case configuredNameOnly
        /// Z20（要件4.1・4.3）：「オンにする」の後に、全写真の許可も求める（理由の画面を飛ばす）
        case requestsPermissionOnEnable
        /// Z21（問3）：「オフにする」の後、読み終わりの印を下ろして読み込み中に戻す
        case resetsLoadedOnDisable
        /// Z22（問3）：開いたときの読みが終わっても、読み込み中を外さない（読み終わりの印を立てない）
        case neverFinishesLoading
        /// Z24（要件4.1）：未決定でも理由の画面を出さず、仮の表示にする
        case rationaleAsProvisional
        /// Z25（要件4.6・4.9・4.10）：使えない画面の種類を取り違える（限定→拒否・拒否→制限・制限→限定の画面）
        case rotatesUnavailableKinds
        /// Z26（要件4.2）：「続ける」で係を呼ばない（許可を求めない）
        case continueDoesNothing
        /// Z27（安全側）：全写真の許可を、理由の画面にする
        case authorizedAsRationale
        /// Z28（要件4.10）：制限の画面に「設定アプリを開く」を出す
        case restrictedOffersSettings
        /// Z29（要件4.9）：拒否の画面に、限定の理由を出す
        case deniedShowsLimitedReason
        /// Z30（要件4.2）：理由の画面に「続ける」を出さない
        case rationaleWithoutContinue
        /// Z31（要件5.1）：初回の前を、初回の前の画面でなく仮の表示にする（押した後の印より先に決める）
        case readyAsProvisional
        /// Z32（要件5.1）：「写真をスキャン」で係を呼ばない（押した後の印を立てる前で返す）
        case scanDoesNothing
        /// Z33（要件5.14）：「新しい写真を判定」で初回のスキャンを呼ぶ（押した後の印は立てる。係は種類が合わないので始めない）
        case newPhotosStartsInitial
        /// Z34（要件5.12）：件数の画面で、回し終えた回を終わり方にしない（終わった印をいつも立てない）
        case neverFinished
        /// Z35（要件5.12）：件数の画面で、最後の回があれば回し終えたにする（中断・止まった・組めなかったでも）
        case finishedWhenAnyLastScan
        /// Z36（要件5.12）：係の最後の回の変化を追わない（$lastScan を購読しない。最後の回の写しは作ったときの値のまま）
        case ignoresLastScanChanges
        /// Z37（要件6.4）：判定できなかった理由のうち、途中で止まった（interrupted）の行を出さない（件数の画面とこの回の件数で共通）
        case dropsInterruptedReason
        /// Z38（要件6.4）：判定できなかった理由を、1 枚以上で絞らない（鍵があれば 0 枚でも出す。件数の画面とこの回の件数で共通）
        case showsReasonsWithoutCount
        /// Z39（要件6.3）：iCloud にだけある写真の注を、0 枚でも出す
        case alwaysShowsICloudNote
        /// Z40（要件3.8）：「記録を消す」で係を呼ばない
        case eraseDoesNothing
        /// Z41（要件3.9）：記録を消せなかった失敗を捨てる（持たない）
        case dropsEraseFailure
        /// Z42（要件5.12）：まだ確かめていない写真の文を、0 枚でも出す
        case alwaysShowsAwaitingReview
        /// Z43（要件5.12）：最後の回を回し終えても、件数の画面に「判定が終わりました」の題を出さない
        case neverShowsFinishedTitle
        /// Z44（タスク15.3 で Claudeが決めた）：初回の前の画面にも「記録を消す」を出す（どの形でも操作の最後に足す）
        case readyOffersErase
        /// Z45（要件5.12）：作ったときに係の最後の回を写さない（開き直したときに終わり方が消える）
        case skipsLastScanAtInit
        /// Z46（要件5.4）：スキャン中を、スキャン中の画面でなく仮の表示にする
        case scanningAsProvisional
        /// Z47（要件12.4）：温度で一時止めている間の理由の文を落とす
        case dropsThermalMessage
        /// Z48（要件5.6）：「中断」で係を呼ばない
        case pauseDoesNothing
        /// Z49（要件5.8）：「再開」を、渡された種類によらず初回で始める
        case resumeAlwaysInitial
        /// Z50（要件5.6）：中断の題を「判定が終わりました」にする（初回の前・件数の画面とも）
        case pausedTitledFinished
        /// Z51（要件4.12・12.7）：止まった回の理由の文を落とす（初回の前・件数の画面とも）
        case dropsStopReason
        /// Z52（タスク15.1 の申し送り）：判定を組めなかった回に「再開」を出す（初回の前・件数の画面とも）
        case classifierUnavailableOffersResume
        /// Z53（P9）：読めない記録の画面に「記録を消す」を出さない
        case storeUnreadableWithoutErase
        /// Z54（要件12.7）：空き容量の不足の画面に「記録を消す」を出す
        case storageFullOffersErase
        /// Z55（要件12.5）：決め方で低電力を捨てる（いつも行を出さない）
        case ignoresLowPower
        /// Z56（要件12.5）：低電力の切り替えの知らせで決め直さない
        case ignoresLowPowerEvents
        /// Z57（P9）：記録が読めないを、記録が読めない画面でなく仮の表示にする
        case storeUnavailableAsProvisional
        /// Z58（タスク15.4）：決め方で押した後の印を見ない（押した後の準備を出さない）
        case ignoresPressMark
        /// Z59（タスク15.4）：係の状態が流れてきても、押した後の印を下ろさない
        case neverClearsPressMark
        /// Z60（要件12.5）：中身に低電力の行を出さない（初回の前の画面のどの形でも）
        case dropsLowPowerLine
        /// Z61（タスク15.1 の申し送り）：判定を組めなかった回を、止まった回として写す
        case classifierUnavailableAsStopped
        /// Z62（要件5.8）：中断・止まった後も「再開」を出さず、「写真をスキャン」・「新しい写真を判定」のままにする
        case noResumeAfterPause
        /// Z63（タスク15.4）：低電力の知らせを読む Task が self を強く持つ（手放しても流れが外れない）
        case keepsSelfInLowPowerTask
        /// Z95（タスク15.6・要件5.12）：まだ確かめていない写真が 0 枚でも、候補の確認への入口を出す
        case alwaysOffersReview
        /// Z96（タスク15.6・要件5.12）：まだ確かめていない写真があっても、候補の確認への入口を出さない
        case neverOffersReview
        /// Z123（タスク15.7・問3）：係の確定の結果を、作ったときに写すだけで追わない
        case skipsAppliedChanges
        /// Z124（タスク15.7・要件8.20）：件数の画面に確定の結果の行を出さない
        case skipsAppliedLine
        /// Z136（タスク15.8・要件9.1・9.11）：追加済み・除外が 0 枚でも、一覧への入口を 2 つとも出す
        case alwaysOffersLists
        /// Z137（タスク15.8・要件9.1・9.11）：追加済み・除外があっても、一覧への入口を出さない
        case neverOffersLists
        /// Z138（タスク15.8・要件8.8）：アルバムが消えたを、アルバムが消えた画面でなく仮の表示のままにする
        case albumMissingAsProvisional
        /// Z139（タスク15.8）：作り直しの返り値を絞らず、どの失敗でも窓に出す（記録の失敗・記録に ID が無いでも）
        case alertsEveryRecreateFailure
        /// Z140（タスク15.8・要件8.9）：作り直しの窓に出す失敗を返さない（窓に出すものの決め方がいつも nil）
        case dropsRecreateAlert
        /// Z141（タスク15.8）：作り直しの間でも、2 回目の押下で係の作り直しをもう一度呼ぶ（走っている Task を返さない）
        case recreatesOnEveryPress
        /// Z172（タスク15.5）：開いたときの読みが終わっても、添え物を読まない
        case skipsDetailsOnOpen
        /// Z173（タスク15.5）：件数でない状態から件数に替わっても、添え物を読まない
        case skipsDetailsOnReturn
        /// Z174（タスク15.5）：件数のまま件数が変わっただけでも、添え物を読み直す
        case readsDetailsOnEveryCount
        /// Z175（タスク15.5）：件数でなくなっても、前の答えを捨てない
        case keepsDetailsOffOverview
        /// Z176（タスク15.5・案の穴2）：開いたときの読みが終わる前の替わりでも、添え物を読む（初めて開いた端末で 2 回読む）
        case readsDetailsBeforeLoaded
        /// Z177（タスク15.5・要件8.13）：「オンにする」の後に、アルバムと見比べない
        case skipsComparisonOnEnable
        /// Z178（タスク15.5・案の穴3）：「オンにする」の保存に失敗しても見比べる
        case comparesAfterFailedEnable
        /// Z179（タスク15.5・要件10.7）：ほかの版の写真があれば、最後の回を見ずに知らせとボタンを出す
        case ignoresLastScanForRescan
        /// Z180（タスク15.5・案の穴4）：最後の回が再スキャンなら、判定を組めなかった回でも知らせとボタンを出さない
        case neverOffersAfterAnyRescan
        /// Z181（タスク15.5・案の穴1）：回し終えた回の後は、種類によらず知らせとボタンを出さない
        case neverOffersAfterFinished
        /// Z182（タスク15.5）：「再開」が出る回（中断・止まった）の後は、種類によらず知らせとボタンを出さない
        case neverOffersWithResume
        /// Z183（タスク15.5・要件10.7）：ほかの版の写真が無くても（まだ読めていなくても）、知らせとボタンを出す
        case offersWithoutOtherVersion
        /// Z184（タスク15.5・要件10.7）：知らせの文だけを出し、「もう一度ぜんぶ判定する」のボタンを出さない
        case rescanMessageWithoutButton
        /// Z185（タスク15.5・要件10.7）：「もう一度ぜんぶ判定する」のボタンだけを出し、知らせの文を出さない
        case rescanButtonWithoutMessage
        /// Z186（タスク15.5）：「もう一度ぜんぶ判定する」を、一覧の入口の後ろに置く
        case rescanButtonAfterLists
        /// Z187（タスク15.5・要件12.5）：再スキャンを始められる操作が無くても、低電力なら低電力の文を出す
        case alwaysShowsRescanLowPower
        /// Z188（タスク15.5・要件12.5）：再スキャンの「再開」のときに、低電力の文を出さない
        case dropsLowPowerOnRescanResume
        /// Z189（タスク15.5・要件8.13）：アルバムの今の名前の行を出さない
        case dropsAlbumNameLine
        /// Z190（タスク15.5・要件12.9）：記録の大きさの行を出さない
        case dropsStorageLine
        /// Z191（タスク15.5・要件10.7）：「もう一度ぜんぶ判定する」で、新しい写真のスキャンを始める（押した後の印は立てる）
        case rescanStartsNewPhotos
        /// Z192（タスク15.5・要件8.13）：係が名前を読んでいなくても、設定の決まった名前を今の名前として足す
        case configuredNameInExtras
        /// Z193（タスク15.5・要件12.5）：低電力の切り替えの知らせで、表示だけを決め直し、足すものを決め直さない
        case skipsExtrasOnLowPower
    }

    private(set) var display: SkyAlbumHomeViewModel.Display
    private(set) var albumName: String
    private(set) var eraseFailure: SkyAlbumError?
    private(set) var lastApplied: Int?
    /// 作り直しの失敗の窓（本物と同じ・タスク15.8）
    private(set) var recreateFailure: SkyAlbumError?
    /// 作り直しの間か（本物と同じ・タスク15.8。この確かめでは読まない）
    private(set) var isRecreating = false
    /// 件数の画面に足すもの（本物と同じ・タスク15.5）
    private(set) var overviewExtras: SkyAlbumHomeViewModel.OverviewExtras
    /// 最後に始めた添え物の読みの Task（本物と同じ・タスク15.5）
    private(set) var detailsTask: Task<Void, Never>?

    private let flaw: Flaw
    private let coordinator: SkyAlbumCoordinator
    private let configuredAlbumTitle: String
    private var followedState: SkyAlbumFeatureState
    private var followedLastScan: SkyScanProgress?
    /// 係の今の名前の写し・係が読んだ添え物（本物と同じ・タスク15.5）
    private var followedAlbumTitle: String?
    private var details: SkyOverviewDetails?
    private var hasLoaded = false
    private var awaitingScanStart = false
    private var openTask: Task<Void, Never>?
    /// 走っている作り直しの Task（本物と同じ・タスク15.8）
    private var recreateTask: Task<Void, Never>?
    private var lowPowerTask: Task<Void, Never>?
    private var subscriptions: Set<AnyCancellable> = []

    init(
        flaw: Flaw, coordinator: SkyAlbumCoordinator, configuredAlbumTitle: String, conditions: any SkyDeviceConditionsProviding
    ) {
        self.flaw = flaw
        self.coordinator = coordinator
        self.configuredAlbumTitle = configuredAlbumTitle
        let lowPowerEvents = conditions.events()
        followedState = coordinator.state
        // Z45 は作ったときに最後の回を写さない
        let firstLastScan = flaw == .skipsLastScanAtInit ? nil : coordinator.lastScan
        followedLastScan = firstLastScan
        display = Self.decideDisplay(
            flaw, state: coordinator.state, lastScan: firstLastScan, hasLoaded: false,
            lowPower: coordinator.needsLowPowerNotice(before: .initial), awaitingStart: false
        )
        albumName = Self.decideAlbumName(flaw, current: coordinator.albumTitle, configured: configuredAlbumTitle)
        // 本物と同じく、確定の結果を作ったときに写す（タスク15.7）
        lastApplied = coordinator.lastApplied
        // 本物と同じく、足すものも作ったときに決める（添え物はまだ読んでいない・タスク15.5）
        followedAlbumTitle = coordinator.albumTitle
        overviewExtras = Self.decideExtras(
            flaw, details: nil, lastScan: firstLastScan, lowPower: coordinator.needsLowPowerNotice(before: .rescan),
            albumTitle: coordinator.albumTitle, configured: configuredAlbumTitle
        )

        // Z16 は状態の変化を購読しない
        if flaw != .ignoresStateChanges {
            coordinator.$state
                .dropFirst()
                .sink { [weak self] state in
                    MainActor.assumeIsolated {
                        self?.follow(state: state)
                    }
                }
                .store(in: &subscriptions)
        }
        // Z36 は最後の回の変化を購読しない
        if flaw != .ignoresLastScanChanges {
            coordinator.$lastScan
                .dropFirst()
                .sink { [weak self] lastScan in
                    MainActor.assumeIsolated {
                        self?.follow(lastScan: lastScan)
                    }
                }
                .store(in: &subscriptions)
        }
        coordinator.$albumTitle
            .dropFirst()
            .sink { [weak self] title in
                MainActor.assumeIsolated {
                    self?.follow(albumTitle: title)
                }
            }
            .store(in: &subscriptions)
        // Z123 は確定の結果の変化を購読しない（作ったときに写した値のまま）
        if flaw != .skipsAppliedChanges {
            coordinator.$lastApplied
                .dropFirst()
                .sink { [weak self] applied in
                    MainActor.assumeIsolated {
                        self?.lastApplied = applied
                    }
                }
                .store(in: &subscriptions)
        }

        if flaw == .keepsSelfInLowPowerTask {
            // Z63 は self を強く持つ（deinit が来ず、流れが外れない）
            lowPowerTask = Task {
                for await event in lowPowerEvents {
                    guard case .lowPowerChanged = event else {
                        continue
                    }
                    self.followLowPower()
                }
            }
        } else {
            lowPowerTask = Task { [weak self] in
                for await event in lowPowerEvents {
                    guard case .lowPowerChanged = event else {
                        continue
                    }
                    self?.followLowPower()
                }
            }
        }
    }

    deinit {
        lowPowerTask?.cancel()
    }

    /// 壊した作りを作る関数（台本に渡す。作る関数そのものは主アクターの上で呼ばれるので、ここは主アクターに縛らない）
    nonisolated static func maker(_ flaw: Flaw) -> SkyAlbumHomeModelFactory {
        { coordinator, configuredAlbumTitle, conditions in
            FlawedSkyAlbumHomeViewModel(
                flaw: flaw, coordinator: coordinator, configuredAlbumTitle: configuredAlbumTitle, conditions: conditions
            )
        }
    }

    /// 壊した表示の決め方（許可の表と件数の表に渡す）
    nonisolated static func tableDisplay(_ flaw: Flaw) -> SkyAlbumHomeDisplayDecider {
        { state, lastScan, hasLoaded, lowPower, awaitingStart in
            FlawedSkyAlbumHomeViewModel.decideDisplay(
                flaw, state: state, lastScan: lastScan, hasLoaded: hasLoaded, lowPower: lowPower, awaitingStart: awaitingStart
            )
        }
    }

    /// 壊した許可の画面の中身の決め方（許可の表に渡す）
    nonisolated static func tableContent(_ flaw: Flaw) -> SkyAlbumHomeContentDecider {
        { kind in
            FlawedSkyAlbumHomeViewModel.permissionContent(flaw, kind)
        }
    }

    /// 壊した初回の前の画面・件数の画面・スキャン中・記録が読めない画面・アルバムが消えた画面の中身の決め方（件数の表に渡す・
    /// タスク15.3・タスク15.4・タスク15.8）
    nonisolated static func tableScanContent(_ flaw: Flaw) -> SkyAlbumHomeScanContentDecider {
        { input in
            switch input {
            case let .ready(ending, lowPower):
                FlawedSkyAlbumHomeViewModel.readyContent(flaw, ending: ending, lowPower: lowPower)
            case let .overview(counts, ending, applied, extras):
                FlawedSkyAlbumHomeViewModel.overviewContent(flaw, counts, ending: ending, applied: applied, extras: extras)
            case let .scanning(progress):
                FlawedSkyAlbumHomeViewModel.scanningContent(flaw, progress)
            case let .storeUnavailable(error):
                FlawedSkyAlbumHomeViewModel.storeUnavailableContent(flaw, error)
            case .albumMissing:
                FlawedSkyAlbumHomeViewModel.albumMissingContent()
            }
        }
    }

    /// 壊した作り直しの窓に出す失敗の決め方（作り直しの窓の表に渡す・タスク15.8）
    nonisolated static func tableRecreateAlert(_ flaw: Flaw) -> SkyAlbumHomeRecreateAlertDecider {
        { failure in
            FlawedSkyAlbumHomeViewModel.recreateAlert(flaw, for: failure)
        }
    }

    /// 壊した、知らせとボタンを出すかの決め方（再スキャンの知らせの表に渡す・タスク15.5）
    nonisolated static func tableRescanOffer(_ flaw: Flaw) -> SkyAlbumHomeRescanOfferDecider {
        { lastScan, hasOtherVersion in
            FlawedSkyAlbumHomeViewModel.offersRescan(flaw, lastScan: lastScan, hasOtherVersion: hasOtherVersion)
        }
    }

    @discardableResult
    func open() -> Task<Void, Never> {
        // Z18 は 2 回目も係を呼ぶ
        if flaw != .comparesOnEveryOpen, let openTask {
            return openTask
        }
        let task: Task<Void, Never>
        if flaw == .reloadsInsteadOfComparing {
            // Z17 は開いたときの比較でなく、読み直しを呼ぶ
            let coordinator = coordinator
            task = Task { [weak self] in
                await coordinator.reloadState()
                self?.finishLoading()
            }
        } else {
            let comparing = coordinator.refreshOnOpen()
            task = Task { [weak self] in
                await comparing.value
                self?.finishLoading()
            }
        }
        openTask = task
        return task
    }

    func enable() async {
        await coordinator.setEnabled(true)
        if flaw == .requestsPermissionOnEnable {
            // Z20 はオンにした後に許可も求める
            await coordinator.requestPermissionFromExplanation()
        }
        // 本物と同じく、件数の画面になったときだけ見比べる（タスク15.5）。Z177 は見比べず、Z178 は件数でなくても見比べる
        guard flaw != .skipsComparisonOnEnable, flaw == .comparesAfterFailedEnable || Self.isOverview(followedState) else {
            return
        }
        await coordinator.refreshOnOpen().value
    }

    func continueToPermission() async {
        if flaw == .continueDoesNothing {
            // Z26 は係を呼ばない
            return
        }
        await coordinator.requestPermissionFromExplanation()
    }

    func disable() async {
        await coordinator.setEnabled(false)
        if flaw == .resetsLoadedOnDisable {
            // Z21 は読み終わりの印を下ろして決め直す
            hasLoaded = false
            redecide()
        }
    }

    @discardableResult
    func startInitialScan() -> Task<Void, Never> {
        if flaw == .scanDoesNothing {
            // Z32 は押した後の印を立てる前で返し、係を呼ばない
            return Task {}
        }
        markScanRequested()
        return coordinator.startScan(.initial)
    }

    @discardableResult
    func judgeNewPhotos() -> Task<Void, Never> {
        markScanRequested()
        // Z33 は押した後の印を立てた後で、初回のスキャンを呼ぶ
        return coordinator.startScan(flaw == .newPhotosStartsInitial ? .initial : .newPhotos)
    }

    /// 「もう一度ぜんぶ判定する」（Z191 だけ壊す・タスク15.5）
    @discardableResult
    func rescan() -> Task<Void, Never> {
        markScanRequested()
        // Z191 は押した後の印を立てた後で、新しい写真のスキャンを呼ぶ
        return coordinator.startScan(flaw == .rescanStartsNewPhotos ? .newPhotos : .rescan)
    }

    func pause() async {
        if flaw == .pauseDoesNothing {
            // Z48 は係を呼ばない
            return
        }
        await coordinator.pauseScan()
    }

    @discardableResult
    func resume(_ kind: SkyScanKind) -> Task<Void, Never> {
        markScanRequested()
        // Z49 は渡された種類によらず初回で始める
        return coordinator.startScan(flaw == .resumeAlwaysInitial ? .initial : kind)
    }

    func eraseRecords() async {
        eraseFailure = nil
        if flaw == .eraseDoesNothing {
            // Z40 は係を呼ばない
            return
        }
        let failure = await coordinator.eraseRecords()
        if flaw == .dropsEraseFailure {
            // Z41 は失敗を持たない
            return
        }
        eraseFailure = failure
    }

    /// 「アルバムを作り直す」（Z141 だけ壊す。ほかは本物と同じ形・タスク15.8）
    @discardableResult
    func recreateAlbum() -> Task<Void, Never> {
        // Z141 は作り直しの間でも走っている Task を返さず、係をもう一度呼ぶ
        if flaw != .recreatesOnEveryPress, let recreateTask {
            return recreateTask
        }
        isRecreating = true
        recreateFailure = nil
        let coordinator = coordinator
        let task = Task { [weak self] in
            let failure = await coordinator.recreateAlbum()
            self?.finishRecreate(failure)
        }
        recreateTask = task
        return task
    }

    /// 作り直しの失敗の窓を閉じた（本物と同じ・タスク15.8）
    func dismissRecreateFailure() {
        recreateFailure = nil
    }

    private func follow(state: SkyAlbumFeatureState) {
        // Z59 は押した後の印を下ろさない
        if flaw != .neverClearsPressMark {
            awaitingScanStart = false
        }
        let wasOverview = Self.isOverview(followedState)
        followedState = state
        if !Self.isOverview(state) {
            // 本物と同じく、件数でなくなったら前の答えを捨てる（タスク15.5）。Z175 は捨てない
            if flaw != .keepsDetailsOffOverview {
                details = nil
            }
        } else if readsDetails(wasOverview: wasOverview) {
            readDetails()
        }
        redecide()
    }

    /// 係の状態が件数になったときに、添え物を読むか（Z173・Z174・Z176 だけ壊す。ほかは本物と同じ形・タスク15.5）
    /// - Parameter wasOverview: 前の状態も件数だったか
    private func readsDetails(wasOverview: Bool) -> Bool {
        switch flaw {
        case .skipsDetailsOnReturn:
            // Z173 は替わっても読まない
            false
        case .readsDetailsOnEveryCount:
            // Z174 は件数のままでも読む
            hasLoaded
        case .readsDetailsBeforeLoaded:
            // Z176 は開いたときの読みの終わりを待たない
            !wasOverview
        default:
            !wasOverview && hasLoaded
        }
    }

    private func follow(lastScan: SkyScanProgress?) {
        followedLastScan = lastScan
        redecide()
    }

    private func follow(albumTitle: String?) {
        albumName = Self.decideAlbumName(flaw, current: albumTitle, configured: configuredAlbumTitle)
        // 本物と同じく、足すものだけを決め直す（タスク15.5）
        followedAlbumTitle = albumTitle
        redecideExtras()
    }

    /// 低電力の切り替えの知らせを受けた（Z56 は決め直さない。Z193 は表示だけを決め直す）
    private func followLowPower() {
        if flaw == .ignoresLowPowerEvents {
            return
        }
        if flaw == .skipsExtrasOnLowPower {
            redecideDisplay()
            return
        }
        redecide()
    }

    private func finishLoading() {
        if flaw == .neverFinishesLoading {
            // Z22 は読み終わりの印を立てない
            return
        }
        hasLoaded = true
        // 本物と同じく、件数なら添え物を 1 回読む（タスク15.5）。Z172 は読まない
        if flaw != .skipsDetailsOnOpen, Self.isOverview(followedState) {
            readDetails()
        }
        redecide()
    }

    /// 添え物を係に読ませる（本物と同じ形・タスク15.5）
    private func readDetails() {
        let coordinator = coordinator
        detailsTask = Task { [weak self] in
            let answer = await coordinator.overviewDetails()
            self?.finishDetails(answer)
        }
    }

    /// 添え物の読みが返った（本物と同じ形・タスク15.5）
    private func finishDetails(_ answer: SkyOverviewDetails?) {
        guard Self.isOverview(followedState) else {
            return
        }
        details = answer
        redecideExtras()
    }

    /// 係の状態が件数か（本物と同じ・タスク15.5）
    private static func isOverview(_ state: SkyAlbumFeatureState) -> Bool {
        if case .idle = state {
            return true
        }
        return false
    }

    private func markScanRequested() {
        awaitingScanStart = true
        redecide()
    }

    /// 作り直しが返った（本物と同じ形。窓に出す失敗の決め方は Z139・Z140 で壊す・タスク15.8）
    private func finishRecreate(_ failure: SkyAlbumError?) {
        recreateFailure = Self.recreateAlert(flaw, for: failure)
        isRecreating = false
        recreateTask = nil
    }

    private func redecide() {
        redecideDisplay()
        redecideExtras()
    }

    /// 表示だけを決め直す（本物の redecide の前半。Z193 のために分けた・タスク15.5）
    private func redecideDisplay() {
        display = Self.decideDisplay(
            flaw, state: followedState, lastScan: followedLastScan, hasLoaded: hasLoaded,
            lowPower: coordinator.needsLowPowerNotice(before: .initial), awaitingStart: awaitingScanStart
        )
    }

    /// 件数の画面に足すものを決め直す（本物と同じ形・タスク15.5）
    private func redecideExtras() {
        overviewExtras = Self.decideExtras(
            flaw, details: details, lastScan: followedLastScan, lowPower: coordinator.needsLowPowerNotice(before: .rescan),
            albumTitle: followedAlbumTitle, configured: configuredAlbumTitle
        )
    }

    /// 件数の画面に足すものの決め方（Z192 と、出すかの決め方の Z179〜Z183 だけ壊す。ほかは本物の決め方と同じ形・タスク15.5）
    private static func decideExtras(
        _ flaw: Flaw, details: SkyOverviewDetails?, lastScan: SkyScanProgress?, lowPower: Bool, albumTitle: String?,
        configured: String
    ) -> OverviewExtras {
        OverviewExtras(
            offersRescan: offersRescan(flaw, lastScan: lastScan, hasOtherVersion: details?.hasOtherVersion),
            lowPower: lowPower,
            // Z192 は、読んだ名前が無ければ設定の決まった名前を足す
            albumTitle: flaw == .configuredNameInExtras ? albumTitle ?? configured : albumTitle,
            storageBytes: details?.storageBytes,
            // 本物と同じ（タスク21.4。壊し方は置いていない）
            offersAutoAdd: details?.offersAutoAdd ?? false
        )
    }

    /// 知らせとボタンを出すかの決め方（Z179〜Z183 だけ壊す。ほかは本物の決め方・タスク15.5）。
    /// 足すものを決めるとき（decideExtras）と、再スキャンの知らせの表の両方がここを通る
    private static func offersRescan(_ flaw: Flaw, lastScan: SkyScanProgress?, hasOtherVersion: Bool?) -> Bool {
        let real = SkyAlbumHomeViewModel.offersRescan(lastScan: lastScan, hasOtherVersion: hasOtherVersion)
        switch flaw {
        case .ignoresLastScanForRescan:
            // Z179 は最後の回を見ない
            return hasOtherVersion == true
        case .neverOffersAfterAnyRescan:
            // Z180 は、最後の回が再スキャンなら、組めなかった回でも出さない
            return real && lastScan?.kind != .rescan
        case .neverOffersAfterFinished:
            // Z181 は、回し終えた回なら種類によらず出さない
            return real && lastScan?.phase != .completed
        case .neverOffersWithResume:
            // Z182 は、「再開」が出る回（中断・止まった）なら種類によらず出さない
            switch SkyAlbumHomeViewModel.scanEnding(of: lastScan) {
            case .paused?, .stopped?:
                return false
            case nil, .finished?, .classifierUnavailable?:
                return real
            }
        case .offersWithoutOtherVersion:
            // Z183 は、ほかの版の有無を見ない（いつもあるとして決める）
            return SkyAlbumHomeViewModel.offersRescan(lastScan: lastScan, hasOtherVersion: true)
        default:
            return real
        }
    }

    /// 出すものの決め方（Z14・Z15・Z24・Z25・Z27・Z31・Z34・Z35・Z46・Z55・Z57・Z58・Z61・Z138 だけ壊す。ほかは本物の決め方と同じ形）
    private static func decideDisplay(
        _ flaw: Flaw, state: SkyAlbumFeatureState, lastScan: SkyScanProgress?, hasLoaded: Bool, lowPower: Bool,
        awaitingStart: Bool
    ) -> Display {
        if flaw == .alwaysWaitsForRead, !hasLoaded {
            // Z14 は、状態によらず読み終わりまで読み込み中
            return .loading
        }
        // Z55 は低電力を捨てる。Z58 は押した後の印を見ない
        let lowPower = flaw == .ignoresLowPower ? false : lowPower
        let awaitingStart = flaw == .ignoresPressMark ? false : awaitingStart
        switch state {
        case .off:
            // Z15 は読み終わりを待たずに説明
            return hasLoaded || flaw == .neverWaits ? .intro : .loading
        case let .needsPermission(authorization):
            guard let kind = permissionDisplay(flaw, for: authorization) else {
                return .provisional
            }
            return .permission(kind)
        case .readyForInitialScan:
            if flaw == .readyAsProvisional {
                // Z31 は初回の前を仮の表示にする（押した後の印より先）
                return .provisional
            }
            if awaitingStart {
                return .starting
            }
            let ending = scanEnding(flaw, of: lastScan).flatMap { $0 == .finished ? nil : $0 }
            return .readyToScan(ending: ending, lowPower: lowPower)
        case let .idle(counts):
            if awaitingStart {
                return .starting
            }
            return .overview(counts, ending: overviewEnding(flaw, lastScan))
        case let .scanning(progress):
            // Z46 はスキャン中を仮の表示にする
            return flaw == .scanningAsProvisional ? .provisional : .scanning(progress)
        case .albumMissing:
            // 本物と同じく、最後の回・押した後の印は見ない（タスク15.8）。Z138 は仮の表示のまま
            return flaw == .albumMissingAsProvisional ? .provisional : .albumMissing
        case let .storeUnavailable(error):
            // Z57 は記録が読めないを仮の表示にする
            return flaw == .storeUnavailableAsProvisional ? .provisional : .storeUnavailable(error)
        }
    }

    /// 件数の画面の終わり方（Z34・Z35 だけ壊す。ほかは本物の写し方）
    private static func overviewEnding(_ flaw: Flaw, _ lastScan: SkyScanProgress?) -> ScanEnding? {
        switch flaw {
        case .neverFinished:
            // Z34 は回し終えた回を終わり方にしない
            let ending = scanEnding(flaw, of: lastScan)
            return ending == .finished ? nil : ending
        case .finishedWhenAnyLastScan:
            // Z35 は最後の回があれば回し終えたにする
            return lastScan == nil ? nil : .finished
        default:
            return scanEnding(flaw, of: lastScan)
        }
    }

    /// 終わり方の写し方（Z61 だけ壊す。ほかは本物の写し方）
    private static func scanEnding(_ flaw: Flaw, of lastScan: SkyScanProgress?) -> ScanEnding? {
        guard let lastScan else {
            return nil
        }
        switch lastScan.phase {
        case .completed:
            return .finished
        case .pausedByUser:
            return .paused(lastScan)
        case .stopped(.some(.classifierUnavailable)):
            // Z61 は組めなかった回を止まった回として写す
            return flaw == .classifierUnavailableAsStopped ? .stopped(lastScan) : .classifierUnavailable
        case .stopped:
            return .stopped(lastScan)
        case .running, .pausedThermal:
            return nil
        }
    }

    /// 許可の画面の種類の決め方（Z24・Z25・Z27 だけ壊す。ほかは本物の決め方）
    private static func permissionDisplay(
        _ flaw: Flaw, for authorization: SkyLibraryAuthorization
    ) -> SkyAlbumHomeViewModel.PermissionDisplay? {
        switch (flaw, authorization) {
        case (.rationaleAsProvisional, .notDetermined):
            // Z24 は理由の画面を出さない
            nil
        case (.rotatesUnavailableKinds, .limited):
            // Z25 は使えない画面の種類を 1 つずつずらす
            .denied
        case (.rotatesUnavailableKinds, .denied):
            .restricted
        case (.rotatesUnavailableKinds, .restricted):
            .limited
        case (.authorizedAsRationale, .authorized):
            // Z27 は全写真でも理由の画面
            .rationale
        default:
            SkyAlbumHomeViewModel.permissionDisplay(for: authorization)
        }
    }

    /// 許可の画面の中身の決め方（Z28・Z29・Z30 だけ壊す。ほかは本物の決め方）
    private static func permissionContent(
        _ flaw: Flaw, _ kind: SkyAlbumHomeViewModel.PermissionDisplay
    ) -> SkyAlbumHomeViewModel.PermissionContent {
        let real = SkyAlbumHomeViewModel.permissionContent(kind)
        switch (flaw, kind) {
        case (.restrictedOffersSettings, .restricted):
            // Z28 は制限でも設定アプリの操作を出す
            return SkyAlbumHomeViewModel.PermissionContent(
                title: real.title, lines: real.lines, actions: [.openSettings, .disable]
            )
        case (.deniedShowsLimitedReason, .denied):
            // Z29 は拒否の画面に限定の理由を出す
            return SkyAlbumHomeViewModel.PermissionContent(
                title: real.title, lines: [.text(.limitedReason), .text(.settingsHowTo)], actions: real.actions
            )
        case (.rationaleWithoutContinue, .rationale):
            // Z30 は理由の画面に「続ける」を出さない
            return SkyAlbumHomeViewModel.PermissionContent(
                title: real.title, lines: real.lines, actions: [.disable]
            )
        default:
            return real
        }
    }

    /// 初回の前の画面の中身の決め方（Z44・Z50・Z51・Z52・Z60・Z62 と、行の写しの Z37・Z38 だけ壊す。ほかは本物の決め方と同じ形）
    private static func readyContent(_ flaw: Flaw, ending: ScanEnding?, lowPower: Bool) -> ScanContent {
        // Z60 は低電力の行を出さない
        let lowPowerLines: [ScanLine] = lowPower && flaw != .dropsLowPowerLine ? [.text(.lowPowerNotice)] : []
        let content: ScanContent
        switch ending {
        case nil, .finished?:
            content = ScanContent(title: nil, lines: [.text(.initialScanHint)] + lowPowerLines, actions: [.scan, .disable])
        case let .paused(progress)?:
            content = ScanContent(
                title: pausedTitle(flaw),
                lines: roundLines(flaw, progress) + lowPowerLines + [.text(.resumeHint)],
                actions: [restartAction(flaw, progress.kind, otherwise: .scan), .disable]
            )
        case let .stopped(progress)?:
            content = ScanContent(
                title: .scanStoppedTitle,
                lines: stopLines(flaw, progress) + roundLines(flaw, progress) + lowPowerLines + [.text(.resumeHint)],
                actions: [restartAction(flaw, progress.kind, otherwise: .scan), .disable]
            )
        case .classifierUnavailable?:
            // Z52 は組めなかった回に「再開」を出す
            let first: ScanAction = flaw == .classifierUnavailableOffersResume ? .resume(.initial) : .scan
            content = ScanContent(
                title: nil,
                lines: errorLines(.classifierUnavailable) + [.text(.initialScanHint)] + lowPowerLines,
                actions: [first, .disable]
            )
        }
        guard flaw == .readyOffersErase else {
            return content
        }
        // Z44 は初回の前にも「記録を消す」を出す
        return ScanContent(title: content.title, lines: content.lines, actions: content.actions + [.erase])
    }

    /// 件数の画面の中身の決め方（入口と確定の結果の行と「もう一度ぜんぶ判定する」を足す所だけ。Z95・Z96・Z124・Z136・Z137・Z184・Z186
    /// だけ壊す。ほかは本物の決め方と同じ形・タスク15.5・タスク15.6・タスク15.7・タスク15.8）
    private static func overviewContent(
        _ flaw: Flaw, _ counts: SkyRecordCounts, ending: ScanEnding?, applied: Int?, extras: OverviewExtras
    ) -> ScanContent {
        let content = overviewContentWithoutEntry(flaw, counts, ending: ending, extras: extras)
        // Z124 は確定の結果の行を出さない
        var resultLines: [ScanLine] = []
        if flaw != .skipsAppliedLine, let applied, applied >= 1 {
            resultLines = [.countAlbumText(.addedSummary, applied)]
        }
        // 一覧の入口は、本物と同じく先頭のスキャンの操作の後ろに、追加済み → 除外の順で置く（タスク15.8）。
        // Z136 は 0 枚でも 2 つとも出し、Z137 は出さない
        let realEntries: [ScanAction] = (counts.added >= 1 ? [.addedList] : []) + (counts.excluded >= 1 ? [.excludedList] : [])
        let listEntries: [ScanAction] = switch flaw {
        case .alwaysOffersLists:
            [.addedList, .excludedList]
        case .neverOffersLists:
            []
        default:
            realEntries
        }
        // 「もう一度ぜんぶ判定する」は、本物と同じく一覧の入口の前（タスク15.5）。Z184 はボタンを出さず、Z186 は一覧の後ろに置く
        let rescanActions: [ScanAction] = extras.offersRescan && flaw != .rescanMessageWithoutButton ? [.rescan] : []
        let inserted = flaw == .rescanButtonAfterLists ? listEntries + rescanActions : rescanActions + listEntries
        var scanActions = content.actions
        // 自動追加のスイッチは、本物と同じくその後ろ（タスク21.4。壊し方は置いていない）
        let autoAddActions: [ScanAction] = extras.offersAutoAdd ? [.autoAdd] : []
        scanActions.insert(contentsOf: inserted + autoAddActions, at: min(1, scanActions.count))
        // Z95 は 0 枚でも入口を出し、Z96 は入口を出さない
        let offersReview = flaw == .alwaysOffersReview || (flaw != .neverOffersReview && counts.awaitingReview >= 1)
        let actions = offersReview ? [.review] + scanActions : scanActions
        return ScanContent(title: content.title, lines: resultLines + content.lines, actions: actions)
    }

    /// アルバムが消えた画面の中身の決め方（壊し方を置いていない＝本物の決め方・タスク15.8）
    private static func albumMissingContent() -> ScanContent {
        SkyAlbumHomeViewModel.albumMissingContent()
    }

    /// 作り直しの窓に出す失敗の決め方（Z139・Z140 だけ壊す。ほかは本物の決め方・タスク15.8）。
    /// 作り直しが返ったとき（finishRecreate）と、作り直しの窓の表の両方がここを通る
    private static func recreateAlert(_ flaw: Flaw, for error: SkyAlbumError?) -> SkyAlbumError? {
        switch flaw {
        case .alertsEveryRecreateFailure:
            // Z139 は絞らず、どの失敗でもそのまま窓に出す
            error
        case .dropsRecreateAlert:
            // Z140 は窓に出す失敗を返さない
            nil
        default:
            SkyAlbumHomeViewModel.recreateAlert(for: error)
        }
    }

    /// 件数の画面の、入口を足す前の中身の決め方（Z39・Z42・Z43・Z50・Z51・Z52・Z62・Z189・Z190 と、行の写しの Z37・Z38 と、
    /// 知らせの行の Z185・Z187・Z188 だけ壊す。ほかは本物の決め方と同じ形）
    private static func overviewContentWithoutEntry(
        _ flaw: Flaw, _ counts: SkyRecordCounts, ending: ScanEnding?, extras: OverviewExtras
    ) -> ScanContent {
        let pendingTotal = counts.pending.values.reduce(0, +)
        var lines: [ScanLine] = rescanLines(flaw, ending: ending, extras: extras)
        lines += [
            .count(.skySectionTitle, counts.sky),
            .count(.holdSectionTitle, counts.hold),
            .count(.nonSkyLabel, counts.nonSky),
            .count(.pendingLabel, pendingTotal),
        ]
        lines += pendingReasonLines(flaw, counts.pending)
        if pendingTotal >= 1 {
            lines.append(.text(.pendingNote))
        }
        // Z39 は iCloud の注をいつも出す
        if flaw == .alwaysShowsICloudNote || (counts.pending[.iCloudOnly] ?? 0) >= 1 {
            lines.append(.text(.iCloudOnlyNote))
        }
        // Z42 はまだ確かめていない写真の文をいつも出す
        if flaw == .alwaysShowsAwaitingReview || counts.awaitingReview >= 1 {
            lines.append(.countText(.awaitingReviewCount, counts.awaitingReview))
        }
        // 本物と同じく、自動で入れた件数（タスク21.4。壊し方は置いていない）
        if extras.offersAutoAdd || counts.autoAdded >= 1 {
            lines.append(.count(.autoAddedCountLabel, counts.autoAdded))
        }
        // 本物と同じく、名前と大きさは値があるものだけ（タスク15.5）。Z189 は名前を、Z190 は大きさを出さない
        if flaw != .dropsAlbumNameLine, let albumTitle = extras.albumTitle {
            lines.append(.labeledValue(.albumNameLabel, albumTitle))
        }
        if flaw != .dropsStorageLine, let storageBytes = extras.storageBytes {
            lines.append(.labeledValue(.storageUsageLabel, SkyAlbumCopy.storageSizeText(bytes: storageBytes)))
        }
        lines.append(.albumNameText(.disableNote))
        switch ending {
        case nil:
            return ScanContent(title: nil, lines: lines, actions: [.newPhotos, .disable, .erase])
        case .finished?:
            // Z43 は終わっても題を出さない
            let title: SkyAlbumCopy.Key? = flaw == .neverShowsFinishedTitle ? nil : .scanFinishedTitle
            return ScanContent(title: title, lines: lines, actions: [.newPhotos, .disable, .erase])
        case let .paused(progress)?:
            return ScanContent(
                title: pausedTitle(flaw),
                lines: lines + [.text(.resumeHint)],
                actions: [restartAction(flaw, progress.kind, otherwise: .newPhotos), .disable, .erase]
            )
        case let .stopped(progress)?:
            return ScanContent(
                title: .scanStoppedTitle,
                lines: stopLines(flaw, progress) + lines + [.text(.resumeHint)],
                actions: [restartAction(flaw, progress.kind, otherwise: .newPhotos), .disable, .erase]
            )
        case .classifierUnavailable?:
            // Z52 は組めなかった回に「再開」を出す
            let first: ScanAction = flaw == .classifierUnavailableOffersResume ? .resume(.newPhotos) : .newPhotos
            return ScanContent(
                title: nil,
                lines: errorLines(.classifierUnavailable) + lines,
                actions: [first, .disable, .erase]
            )
        }
    }

    /// 件数の前に足す、再スキャンの知らせと低電力の知らせの行（Z185・Z187・Z188 だけ壊す。ほかは本物の作り方と同じ形・タスク15.5）
    private static func rescanLines(_ flaw: Flaw, ending: ScanEnding?, extras: OverviewExtras) -> [ScanLine] {
        let resumesRescan = switch ending {
        case let .paused(progress)?, let .stopped(progress)?:
            // Z188 は再スキャンの「再開」を数えない
            flaw != .dropsLowPowerOnRescanResume && progress.kind == .rescan
        case nil, .finished?, .classifierUnavailable?:
            false
        }
        var lines: [ScanLine] = []
        // Z185 は知らせの文を出さない
        if extras.offersRescan, flaw != .rescanButtonWithoutMessage {
            lines.append(.text(.rescanAvailableMessage))
        }
        // Z187 は、再スキャンを始められる操作が無くても出す（低電力かは見る）
        if extras.lowPower, flaw == .alwaysShowsRescanLowPower || extras.offersRescan || resumesRescan {
            lines.append(.text(.lowPowerNotice))
        }
        return lines
    }

    /// スキャン中の中身の決め方（Z47 と、行の写しの Z37・Z38 だけ壊す。ほかは本物の決め方と同じ形）
    private static func scanningContent(_ flaw: Flaw, _ progress: SkyScanProgress) -> ScanContent {
        // Z47 は一時停止の理由の文を落とす
        let thermalLines: [ScanLine] = progress.phase == .pausedThermal && flaw != .dropsThermalMessage
            ? [.text(.pausedThermalMessage)] : []
        return ScanContent(
            title: .scanningTitle,
            lines: thermalLines + roundLines(flaw, progress) + [.text(.scanningNote)],
            actions: [.pause, .disable]
        )
    }

    /// 記録が読めない画面の中身の決め方（Z53・Z54 だけ壊す。ほかは本物の決め方）
    private static func storeUnavailableContent(_ flaw: Flaw, _ error: SkyAlbumError) -> ScanContent {
        let real = SkyAlbumHomeViewModel.storeUnavailableContent(error)
        switch (flaw, error) {
        case (.storeUnreadableWithoutErase, .storeUnreadable):
            // Z53 は読めない記録で記録の消去を出さない
            return ScanContent(title: real.title, lines: real.lines, actions: real.actions.filter { $0 != .erase })
        case (.storageFullOffersErase, .storageFull):
            // Z54 は空き容量の不足でも記録の消去を出す
            return ScanContent(title: real.title, lines: real.lines, actions: real.actions + [.erase])
        default:
            return real
        }
    }

    /// この回の件数の行（行の写しの Z37・Z38 だけ壊す。ほかは本物の作り方と同じ形）
    private static func roundLines(_ flaw: Flaw, _ progress: SkyScanProgress) -> [ScanLine] {
        [
            .count(.progressTotalLabel, progress.total),
            .count(.progressJudgedLabel, progress.judged),
            .count(.skySectionTitle, progress.sky),
            .count(.holdSectionTitle, progress.hold),
            .count(.nonSkyLabel, progress.nonSky),
            .count(.pendingLabel, progress.pending.values.reduce(0, +)),
        ] + pendingReasonLines(flaw, progress.pending)
    }

    /// 判定できなかった理由ごとの件数の行（Z37・Z38 だけ壊す。件数の画面とこの回の件数で共通＝本物と同じ）
    private static func pendingReasonLines(_ flaw: Flaw, _ pending: [SkyPendingReason: Int]) -> [ScanLine] {
        var lines: [ScanLine] = []
        for reason in SkyPendingReason.allCases {
            if flaw == .dropsInterruptedReason, reason == .interrupted {
                // Z37 は途中で止まった理由の行を出さない
                continue
            }
            guard let count = pending[reason] else {
                continue
            }
            // Z38 は 1 枚以上で絞らない（鍵があれば出す）
            if flaw != .showsReasonsWithoutCount, count < 1 {
                continue
            }
            lines.append(.reasonCount(SkyAlbumCopy.pendingReasonKey(reason), count))
        }
        return lines
    }

    /// 中断の題（Z50 は「判定が終わりました」にする）
    private static func pausedTitle(_ flaw: Flaw) -> SkyAlbumCopy.Key {
        flaw == .pausedTitledFinished ? .scanFinishedTitle : .pausedTitle
    }

    /// 止まった回の理由の文の行（Z51 は落とす）
    private static func stopLines(_ flaw: Flaw, _ progress: SkyScanProgress) -> [ScanLine] {
        guard flaw != .dropsStopReason, case let .stopped(error) = progress.phase else {
            return []
        }
        return errorLines(error)
    }

    /// 中断・止まった後の最初の操作（Z62 は「再開」でなく始める操作のまま）
    private static func restartAction(_ flaw: Flaw, _ kind: SkyScanKind, otherwise: ScanAction) -> ScanAction {
        flaw == .noResumeAfterPause ? otherwise : .resume(kind)
    }

    /// 理由の文の行（本物と同じ）
    private static func errorLines(_ error: SkyAlbumError?) -> [ScanLine] {
        guard let error, let key = SkyAlbumCopy.errorKey(error) else {
            return []
        }
        return [.text(key)]
    }

    /// 名前の決め方（Z19 だけ壊す。ほかは本物の決め方）
    private static func decideAlbumName(_ flaw: Flaw, current: String?, configured: String) -> String {
        if flaw == .configuredNameOnly {
            return configured
        }
        return SkyAlbumHomeViewModel.decideAlbumName(current: current, configured: configured)
    }
}

// MARK: - 陽性対照

final class SkyAlbumHomeViewModelPositiveControlTests: XCTestCase {
    private typealias Item = SkyAlbumHomeItem
    private typealias ContentItem = SkyAlbumHomeContentItem
    private typealias Table = SkyAlbumHomePermissionTable
    private typealias OverviewTable = SkyAlbumHomeOverviewTable

    // MARK: - 道具

    /// 壊した ViewModel を N 場面に流した破れと、壊した決め方を許可の表・件数の表に流した破れと、片付けの破れ（この順につなぐ）
    private static func problems(_ flaw: FlawedSkyAlbumHomeViewModel.Flaw) async -> [String] {
        let script = await SkyAlbumHomeScript.problems(
            SkyAlbumHomeScript.allScenes, FlawedSkyAlbumHomeViewModel.maker(flaw)
        )
        let table = await Table.problems(
            display: FlawedSkyAlbumHomeViewModel.tableDisplay(flaw),
            content: FlawedSkyAlbumHomeViewModel.tableContent(flaw)
        )
        let overview = await OverviewTable.problems(
            display: FlawedSkyAlbumHomeViewModel.tableDisplay(flaw),
            content: FlawedSkyAlbumHomeViewModel.tableScanContent(flaw)
        )
        let cleanup = await SkyAlbumHomeCleanupCheck.problems(FlawedSkyAlbumHomeViewModel.maker(flaw))
        return script + table + overview + cleanup
    }

    /// N 場面の赤のマスを、流し手の破れの文の形にし、場面の順・項目の順に並べる（台本に無い番号は、その番号の文を足す）
    private static func broken(_ marks: (String, [Item])...) -> [String] {
        let scenes = SkyAlbumHomeScript.allScenes
        var lines: [String] = []
        for scene in scenes {
            let items = marks.filter { $0.0 == scene.code }.flatMap(\.1)
            for item in Item.allCases where items.contains(item) {
                lines.append(SkyAlbumHomeScript.line(scene, item))
            }
        }
        for (code, _) in marks where !scenes.contains(where: { $0.code == code }) {
            lines.append("台本に無い場面：\(code)")
        }
        return lines
    }

    /// 許可の表の赤のマスを、流し手の破れの文の形にし、P 行・C 行の順・項目の順に並べる（表に無い番号は、その番号の文を足す）
    /// - Parameters:
    ///   - display: 赤になる P 行の番号
    ///   - content: 赤になる C 行の番号と項目
    private static func tableBroken(display: [String] = [], content: [(String, [ContentItem])] = []) -> [String] {
        var lines: [String] = []
        for row in Table.displayRows where display.contains(row.code) {
            lines.append(Table.displayLine(row))
        }
        for row in Table.contentRows {
            let items = content.filter { $0.0 == row.code }.flatMap(\.1)
            for item in ContentItem.allCases where items.contains(item) {
                lines.append(Table.contentLine(row, item))
            }
        }
        for code in display where !Table.displayRows.contains(where: { $0.code == code }) {
            lines.append("表に無い行：\(code)")
        }
        for (code, _) in content where !Table.contentRows.contains(where: { $0.code == code }) {
            lines.append("表に無い行：\(code)")
        }
        return lines
    }

    /// 件数の表の赤のマスを、流し手の破れの文の形にし、D 行・H 行の順・項目の順に並べる（表に無い番号は、その番号の文を足す・タスク15.3）
    /// - Parameters:
    ///   - display: 赤になる D 行の番号
    ///   - content: 赤になる H 行の番号と項目
    private static func overviewBroken(display: [String] = [], content: [(String, [ContentItem])] = []) -> [String] {
        var lines: [String] = []
        for row in OverviewTable.displayRows where display.contains(row.code) {
            lines.append(OverviewTable.displayLine(row))
        }
        for row in OverviewTable.contentRows {
            let items = content.filter { $0.0 == row.code }.flatMap(\.1)
            for item in ContentItem.allCases where items.contains(item) {
                lines.append(OverviewTable.contentLine(row, item))
            }
        }
        for code in display where !OverviewTable.displayRows.contains(where: { $0.code == code }) {
            lines.append("表に無い行：\(code)")
        }
        for (code, _) in content where !OverviewTable.contentRows.contains(where: { $0.code == code }) {
            lines.append("表に無い行：\(code)")
        }
        return lines
    }

    // MARK: - 読み込み中の出し方（問3）

    /// 陽性対照 Z14：係がもう off 以外でも読み終わりまで読み込み中にする作りでは赤になる（スキャン中に開いた N4 と、
    /// 回し終えた後に開いた N20。2 つの表は読み終えた後として流すので、本物と同じ）
    func testPositiveControlZ14AlwaysWaitsForReadFails() async {
        let problems = await Self.problems(.alwaysWaitsForRead)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("N4", [.atOpen, .midRead]), ("N20", [.atOpen])),
            "off 以外でも読み終わりを待つ作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z15：開いたときの読みを待たず、off なら初めから説明を出す作りでは赤になる
    /// （作った直後の係は off なので、スキャン中に開いた N4 と回し終えた後に開いた N20 のほかは、開いた直後に説明が出る）
    func testPositiveControlZ15NeverWaitsFails() async {
        let problems = await Self.problems(.neverWaits)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("N1", [.atOpen]),
                ("N2", [.atOpen]),
                ("N3", [.atOpen, .midRead]),
                ("N5", [.atOpen]),
                ("N6", [.atOpen]),
                ("N7", [.atOpen]),
                ("N8", [.atOpen]),
                ("N9", [.atOpen]),
                ("N10", [.atOpen]),
                ("N11", [.atOpen]),
                ("N12", [.atOpen]),
                ("N13", [.atOpen]),
                ("N14", [.atOpen]),
                ("N15", [.atOpen]),
                ("N16", [.atOpen]),
                ("N17", [.atOpen]),
                ("N18", [.atOpen]),
                ("N19", [.atOpen]),
                ("N21", [.atOpen]),
                ("N22", [.atOpen]),
                ("N23", [.atOpen]),
                ("N24", [.atOpen])
            ),
            "読みを待たない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z16：係の状態の変化を追わない作りでは赤になる（状態の写しが作ったときの off のままなので、読み終えると説明になる。
    /// off 以外になるはずの場面は読み終えた後が、操作で状態が変わる場面は操作の後が、スキャンを始める場面は押した直後
    /// （off のままなので押した後の準備にならない）が、中断する場面はスキャン中も赤。オフ・消去で説明に戻る N5・N18・N23 の
    /// 操作の後と、作ったときにもう off 以外だった N4・N20 の開いた直後は本物と同じ。N20 は作ったときの写しのまま件数の画面）
    func testPositiveControlZ16IgnoresStateChangesFails() async {
        let problems = await Self.problems(.ignoresStateChanges)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("N2", [.afterActions]),
                ("N3", [.afterLoad]),
                ("N4", [.afterLoad]),
                ("N5", [.afterLoad]),
                ("N6", [.afterLoad]),
                ("N7", [.afterActions]),
                ("N8", [.afterActions]),
                ("N9", [.afterActions]),
                ("N10", [.afterActions]),
                ("N11", [.afterActions]),
                ("N12", [.afterActions]),
                ("N13", [.afterLoad]),
                ("N14", [.afterActions]),
                ("N15", [.afterLoad]),
                ("N16", [.afterLoad, .atPress, .afterActions]),
                ("N17", [.afterLoad, .atPress, .afterActions]),
                ("N18", [.afterLoad]),
                ("N19", [.afterLoad, .afterActions]),
                ("N21", [.afterLoad, .atPress, .midScan, .afterActions]),
                ("N22", [.afterLoad, .atPress, .midScan, .afterActions]),
                ("N23", [.afterLoad]),
                ("N24", [.afterLoad, .afterActions])
            ),
            "係の状態の変化を追わない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z21：「オフにする」の後に読み込み中へ戻す作りでは赤になる（オフにする N5・N14）
    func testPositiveControlZ21ResetsLoadedOnDisableFails() async {
        let problems = await Self.problems(.resetsLoadedOnDisable)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("N5", [.afterActions]), ("N14", [.afterActions])),
            "オフの後に読み込み中へ戻す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z22：開いたときの読みが終わっても読み込み中を外さない作りでは赤になる
    /// （off のまま読み終えた場面は読み込み中に残り、オフ・消去で off に戻る N5・N14・N18・N23 は読み込み中になる。
    /// off 以外になれば購読でその画面に変わるので、ほかの読み終えた後と、オンの後・スキャンの後・消去の失敗の後の表示は本物と同じ）
    func testPositiveControlZ22NeverFinishesLoadingFails() async {
        let problems = await Self.problems(.neverFinishesLoading)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("N1", [.afterLoad]),
                ("N2", [.afterLoad]),
                ("N5", [.afterActions]),
                ("N7", [.afterLoad]),
                ("N8", [.afterLoad]),
                ("N9", [.afterLoad]),
                ("N10", [.afterLoad]),
                ("N11", [.afterLoad]),
                ("N12", [.afterLoad]),
                ("N14", [.afterLoad, .afterActions]),
                ("N18", [.afterActions]),
                ("N23", [.afterActions])
            ),
            "読み込み中を外さない作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 開いたときの読み（タスク14.4 の申し送り）

    /// 陽性対照 Z17：開いたときに reloadState を呼ぶ作りでは赤になる（アルバムを読まないので、今の名前が入らない。
    /// N3 はアルバムの読みを待つ上限がたってから読むので、読みはもう終わっていて件数の画面になる。
    /// N18 は消去で係が名前を消すので、名前は本物と同じ。記録の無い場面・初回の前の場面と、全写真でない N13 と、
    /// 状態の行が読めない N23 は、比べてもアルバムを読まないので本物と同じ）
    func testPositiveControlZ17ReloadsInsteadOfComparingFails() async {
        let problems = await Self.problems(.reloadsInsteadOfComparing)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("N3", [.midRead, .albumName, .albumReads]),
                ("N4", [.albumName, .albumReads]),
                ("N5", [.albumName, .albumReads]),
                ("N6", [.albumName, .albumReads]),
                ("N17", [.albumName, .albumReads]),
                ("N18", [.albumReads]),
                ("N19", [.albumName, .albumReads]),
                ("N20", [.albumName, .albumReads]),
                ("N22", [.albumName, .albumReads])
            ),
            "開いたときに読み直しを呼ぶ作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z18：開くたびに refreshOnOpen を呼ぶ作りでは赤になる（続けて 2 回開いた N6 だけ）
    func testPositiveControlZ18ComparesOnEveryOpenFails() async {
        let problems = await Self.problems(.comparesOnEveryOpen)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("N6", [.albumReads])),
            "開くたびに比べる作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 名前と許可

    /// 陽性対照 Z19：名前をいつも設定の決まった名前にする作りでは赤になる（写真アプリで名前を変えたアルバムを読み、名前が残る場面。
    /// N13・N23 はアルバムを読まず、N18 は消去で係が名前を消すので本物と同じ）
    func testPositiveControlZ19ConfiguredNameOnlyFails() async {
        let problems = await Self.problems(.configuredNameOnly)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("N3", [.albumName]),
                ("N4", [.albumName]),
                ("N5", [.albumName]),
                ("N6", [.albumName]),
                ("N17", [.albumName]),
                ("N19", [.albumName]),
                ("N20", [.albumName]),
                ("N22", [.albumName])
            ),
            "名前をいつも決まった名前にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z20：「オンにする」の後に全写真の許可も求める作りでは赤になる
    /// （未決定でオンにする場面は、理由の画面を飛ばして答えの画面になる。N7〜N9 は「続ける」ではもう求めないので回数は同じ。
    /// 限定・拒否・制限の端末は、係が求めないので本物と同じ）
    func testPositiveControlZ20RequestsPermissionOnEnableFails() async {
        let problems = await Self.problems(.requestsPermissionOnEnable)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("N2", [.afterActions, .permissionRequests]),
                ("N7", [.afterActions]),
                ("N8", [.afterActions]),
                ("N9", [.afterActions]),
                ("N14", [.afterActions, .permissionRequests])
            ),
            "オンで許可も求める作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 許可の画面（タスク15.2）

    /// 陽性対照 Z24：未決定でも仮の表示にする作りでは赤になる（理由の画面が出るはずの所と、P1）
    func testPositiveControlZ24RationaleAsProvisionalFails() async {
        let problems = await Self.problems(.rationaleAsProvisional)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("N2", [.afterActions]),
                ("N7", [.afterActions]),
                ("N8", [.afterActions]),
                ("N9", [.afterActions]),
                ("N13", [.afterLoad]),
                ("N14", [.afterActions])
            ) + Self.tableBroken(display: ["P1"]),
            "理由の画面を出さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z25：使えない画面の種類を取り違える作りでは赤になる（限定・拒否・制限の画面が出る所と、P2〜P4）
    func testPositiveControlZ25RotatesUnavailableKindsFails() async {
        let problems = await Self.problems(.rotatesUnavailableKinds)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("N8", [.afterActions]),
                ("N9", [.afterActions]),
                ("N10", [.afterActions]),
                ("N11", [.afterActions]),
                ("N12", [.afterActions])
            ) + Self.tableBroken(display: ["P2", "P3", "P4"]),
            "使えない画面の種類を取り違える作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z26：「続ける」で係を呼ばない作りでは赤になる（「続ける」を押す N7〜N9。理由の画面のまま・求めた回数 0）
    func testPositiveControlZ26ContinueDoesNothingFails() async {
        let problems = await Self.problems(.continueDoesNothing)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("N7", [.afterActions, .permissionRequests]),
                ("N8", [.afterActions, .permissionRequests]),
                ("N9", [.afterActions, .permissionRequests])
            ),
            "続けるで許可を求めない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z27：全写真を理由の画面にする作りでは赤になる（係は全写真で needsPermission にしないので、P5 だけ）
    func testPositiveControlZ27AuthorizedAsRationaleFails() async {
        let problems = await Self.problems(.authorizedAsRationale)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.tableBroken(display: ["P5"]),
            "全写真で理由の画面を出す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z28：制限の画面に「設定アプリを開く」を出す作りでは赤になる（C4 の操作だけ。N 場面は表示の種類しか見ない）
    func testPositiveControlZ28RestrictedOffersSettingsFails() async {
        let problems = await Self.problems(.restrictedOffersSettings)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.tableBroken(content: [("C4", [.actions])]),
            "制限で設定アプリの操作を出す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z29：拒否の画面に限定の理由を出す作りでは赤になる（C3 の文だけ）
    func testPositiveControlZ29DeniedShowsLimitedReasonFails() async {
        let problems = await Self.problems(.deniedShowsLimitedReason)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.tableBroken(content: [("C3", [.lines])]),
            "拒否に限定の理由を出す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z30：理由の画面に「続ける」を出さない作りでは赤になる（C1 の操作だけ）
    func testPositiveControlZ30RationaleWithoutContinueFails() async {
        let problems = await Self.problems(.rationaleWithoutContinue)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.tableBroken(content: [("C1", [.actions])]),
            "理由の画面に続けるを出さない作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 初回の前の画面・件数の画面（タスク15.3）

    /// 陽性対照 Z31：初回の前を仮の表示にする作りでは赤になる（「続ける」で全写真を許可した N7 の最後・初回の前の端末で開く N15・N16・
    /// N21・N24 の読み終えた後と、初回の前で押した直後〔押した後の印より先に仮の表示にする〕・中断の後・低電力の切り替えの後と、
    /// 初回の前の D 行。スキャン中と、スキャンの後の件数の画面は本物と同じ）
    func testPositiveControlZ31ReadyAsProvisionalFails() async {
        let problems = await Self.problems(.readyAsProvisional)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("N7", [.afterActions]),
                ("N15", [.afterLoad]),
                ("N16", [.afterLoad, .atPress]),
                ("N21", [.afterLoad, .atPress, .afterActions]),
                ("N24", [.afterLoad, .afterActions])
            ) + Self.overviewBroken(display: ["D1", "D2", "D11", "D12", "D13", "D14"]),
            "初回の前を仮の表示にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z32：「写真をスキャン」で係を呼ばない作り（押した後の印を立てる前で返す）では赤になる
    /// （N16 は押した直後も操作の後も初回の前の画面のまま。N21 は始まらないのでスキャン中も中断の後も初回の前の画面のまま
    /// 〔上限まで待つ〕。N21 の再開は本当に始まって回し終えるので、操作の後の 2 つ目は本物と同じ）
    func testPositiveControlZ32ScanDoesNothingFails() async {
        let problems = await Self.problems(.scanDoesNothing)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("N16", [.atPress, .afterActions]),
                ("N21", [.atPress, .midScan, .afterActions])
            ),
            "写真をスキャンで係を呼ばない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z33：「新しい写真を判定」で初回のスキャンを呼ぶ作り（押した後の印は立てる）では赤になる（係は種類が合わないので始めず、
    /// 状態を流して印が下りる。N17 は件数 0・終わり方なしの件数の画面のまま。N22 はスキャン中にならず〔上限まで待つ〕、
    /// 中断の後も件数 0 のまま。N22 の再開は新しい写真で始まるので、操作の後の 2 つ目と押した直後は本物と同じ）
    func testPositiveControlZ33NewPhotosStartsInitialFails() async {
        let problems = await Self.problems(.newPhotosStartsInitial)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("N17", [.afterActions]),
                ("N22", [.midScan, .afterActions])
            ),
            "新しい写真を判定で初回を呼ぶ作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z34：件数の画面で回し終えた回を終わり方にしない作りでは赤になる（回し終えた後の件数の画面＝N4 の読み終えた後・
    /// N16・N17・N21・N22 の操作の後・N20 の開いた直後と読み終えた後と、D4）
    func testPositiveControlZ34NeverFinishedFails() async {
        let problems = await Self.problems(.neverFinished)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("N4", [.afterLoad]),
                ("N16", [.afterActions]),
                ("N17", [.afterActions]),
                ("N20", [.atOpen, .afterLoad]),
                ("N21", [.afterActions]),
                ("N22", [.afterActions])
            ) + Self.overviewBroken(display: ["D4"]),
            "終わった印をいつも立てない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z35：件数の画面で最後の回があれば回し終えたにする作りでは赤になる（中断した N22 の操作の後と、中断・止まった・
    /// 組めなかった回の D5〜D7・D15。N21 の中断の後は初回の前の画面なので本物と同じ）
    func testPositiveControlZ35FinishedWhenAnyLastScanFails() async {
        let problems = await Self.problems(.finishedWhenAnyLastScan)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("N22", [.afterActions]))
                + Self.overviewBroken(display: ["D5", "D6", "D7", "D15"]),
            "中断・止まった回でも終わった印を立てる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z36：係の最後の回の変化を追わない作りでは赤になる（ViewModel を作った後に回し終えた・中断した N4 の読み終えた後・
    /// N16・N17・N21・N22 の操作の後。回し終えた後に作った N20 は、作ったときに写すので本物と同じ）
    func testPositiveControlZ36IgnoresLastScanChangesFails() async {
        let problems = await Self.problems(.ignoresLastScanChanges)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("N4", [.afterLoad]),
                ("N16", [.afterActions]),
                ("N17", [.afterActions]),
                ("N21", [.afterActions]),
                ("N22", [.afterActions])
            ),
            "最後の回の変化を追わない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z37：途中で止まった理由の行を出さない作り（件数の画面とこの回の件数で共通）では赤になる（その理由がある H4・H5・
    /// H10・H12・H15 の行だけ）
    func testPositiveControlZ37DropsInterruptedReasonFails() async {
        let problems = await Self.problems(.dropsInterruptedReason)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.overviewBroken(
                content: [("H4", [.lines]), ("H5", [.lines]), ("H10", [.lines]), ("H12", [.lines]), ("H15", [.lines])]
            ),
            "途中で止まった理由を落とす作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z38：理由を 1 枚以上で絞らない作り（件数の画面とこの回の件数で共通）では赤になる（値 0 の鍵がある H6・H7 の行だけ）
    func testPositiveControlZ38ShowsReasonsWithoutCountFails() async {
        let problems = await Self.problems(.showsReasonsWithoutCount)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.overviewBroken(content: [("H6", [.lines]), ("H7", [.lines])]),
            "0 枚の理由も出す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z39：iCloud にだけある写真の注をいつも出す作りでは赤になる（件数の画面のうち iCloud の理由が無い H2・H3・H5・
    /// H15〜H17 の行だけ）
    func testPositiveControlZ39AlwaysShowsICloudNoteFails() async {
        let problems = await Self.problems(.alwaysShowsICloudNote)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.overviewBroken(
                content: [
                    ("H2", [.lines]), ("H3", [.lines]), ("H5", [.lines]), ("H15", [.lines]), ("H16", [.lines]),
                    ("H17", [.lines]),
                ]
            ),
            "iCloud の注をいつも出す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z40：「記録を消す」で係を呼ばない作りでは赤になる（N18 は件数の画面のまま・名前も残る。
    /// N19 は件数の画面のまま・失敗なし。N23 は記録が読めない画面のまま）
    func testPositiveControlZ40EraseDoesNothingFails() async {
        let problems = await Self.problems(.eraseDoesNothing)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("N18", [.afterActions, .albumName]),
                ("N19", [.afterActions, .eraseFailure]),
                ("N23", [.afterActions])
            ),
            "記録を消すで係を呼ばない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z41：記録を消せなかった失敗を捨てる作りでは赤になる（N19 の消去の失敗だけ。表示は係の状態で記録が読めない画面になる）
    func testPositiveControlZ41DropsEraseFailureFails() async {
        let problems = await Self.problems(.dropsEraseFailure)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("N19", [.eraseFailure])),
            "消去の失敗を捨てる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z42：まだ確かめていない写真の文をいつも出す作りでは赤になる（件数の画面のうち候補が 0 枚の H2・H4・H6・H16・H17 の
    /// 行だけ）
    func testPositiveControlZ42AlwaysShowsAwaitingReviewFails() async {
        let problems = await Self.problems(.alwaysShowsAwaitingReview)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.overviewBroken(
                content: [("H2", [.lines]), ("H4", [.lines]), ("H6", [.lines]), ("H16", [.lines]), ("H17", [.lines])]
            ),
            "候補 0 枚でも文を出す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z43：回し終えても「判定が終わりました」を出さない作りでは赤になる（回し終えた H3・H5 の題だけ。
    /// N 場面は表示の値しか見ないので本物と同じ）
    func testPositiveControlZ43NeverShowsFinishedTitleFails() async {
        let problems = await Self.problems(.neverShowsFinishedTitle)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.overviewBroken(content: [("H3", [.title]), ("H5", [.title])]),
            "終わった題を出さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z44：初回の前の画面にも「記録を消す」を出す作りでは赤になる（初回の前の H1・H9〜H14 の操作だけ）
    func testPositiveControlZ44ReadyOffersEraseFails() async {
        let problems = await Self.problems(.readyOffersErase)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.overviewBroken(
                content: [
                    ("H1", [.actions]), ("H9", [.actions]), ("H10", [.actions]), ("H11", [.actions]), ("H12", [.actions]),
                    ("H13", [.actions]), ("H14", [.actions]),
                ]
            ),
            "初回の前にも記録を消すを出す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z45：作ったときに係の最後の回を写さない作りでは赤になる（回し終えた後に開いた N20 の開いた直後と読み終えた後だけ。
    /// ほかの場面は、作ったときの係の最後の回が無いので本物と同じ）
    func testPositiveControlZ45SkipsLastScanAtInitFails() async {
        let problems = await Self.problems(.skipsLastScanAtInit)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("N20", [.atOpen, .afterLoad])),
            "作ったときに最後の回を写さない作りでは確かめが失敗するはず"
        )
    }

    // MARK: - スキャン中・中断と再開・記録が読めない画面・低電力・押した後・片付け（タスク15.4）

    /// 陽性対照 Z46：スキャン中を仮の表示にする作りでは赤になる（スキャン中に開いた N4 の開いた直後と読みの途中・中断する N21・N22 の
    /// スキャン中〔上限まで待つ〕と、D8）
    func testPositiveControlZ46ScanningAsProvisionalFails() async {
        let problems = await Self.problems(.scanningAsProvisional)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("N4", [.atOpen, .midRead]),
                ("N21", [.midScan]),
                ("N22", [.midScan])
            ) + Self.overviewBroken(display: ["D8"]),
            "スキャン中を仮の表示にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z47：温度で一時止めている間の理由の文を落とす作りでは赤になる（H8 の行だけ。場面では温度の一時停止を流していない）
    func testPositiveControlZ47DropsThermalMessageFails() async {
        let problems = await Self.problems(.dropsThermalMessage)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.overviewBroken(content: [("H8", [.lines])]),
            "一時停止の理由の文を落とす作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z48：「中断」で係を呼ばない作りでは赤になる（中断する N21・N22 は回し終えてしまい、中断の後が終わった印つきの
    /// 件数の画面になる。再開の後は本物と同じ件数の画面になるが、操作の後の並びとして赤）
    func testPositiveControlZ48PauseDoesNothingFails() async {
        let problems = await Self.problems(.pauseDoesNothing)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("N21", [.afterActions]), ("N22", [.afterActions])),
            "中断で係を呼ばない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z49：「再開」をいつも初回で始める作りでは赤になる（新しい写真を再開する N22 の操作の後だけ。係は種類が合わないので
    /// 始めず、中断の後の件数の画面のまま。初回を再開する N21 は本物と同じ）
    func testPositiveControlZ49ResumeAlwaysInitialFails() async {
        let problems = await Self.problems(.resumeAlwaysInitial)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("N22", [.afterActions])),
            "再開をいつも初回で始める作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z50：中断の題を「判定が終わりました」にする作りでは赤になる（中断した H10・H15 の題だけ）
    func testPositiveControlZ50PausedTitledFinishedFails() async {
        let problems = await Self.problems(.pausedTitledFinished)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.overviewBroken(content: [("H10", [.title]), ("H15", [.title])]),
            "中断の題を終わりましたにする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z51：止まった回の理由の文を落とす作りでは赤になる（理由のある止まった回の H12・H13・H16 の行だけ。
    /// 理由の無い H11 は本物と同じ）
    func testPositiveControlZ51DropsStopReasonFails() async {
        let problems = await Self.problems(.dropsStopReason)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.overviewBroken(content: [("H12", [.lines]), ("H13", [.lines]), ("H16", [.lines])]),
            "止まった理由の文を落とす作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z52：判定を組めなかった回に「再開」を出す作りでは赤になる（組めなかった H14・H17 の操作だけ）
    func testPositiveControlZ52ClassifierUnavailableOffersResumeFails() async {
        let problems = await Self.problems(.classifierUnavailableOffersResume)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.overviewBroken(content: [("H14", [.actions]), ("H17", [.actions])]),
            "組めなかった回に再開を出す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z53：読めない記録の画面に「記録を消す」を出さない作りでは赤になる（H18 の操作だけ。場面は表示の値しか見ない）
    func testPositiveControlZ53StoreUnreadableWithoutEraseFails() async {
        let problems = await Self.problems(.storeUnreadableWithoutErase)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.overviewBroken(content: [("H18", [.actions])]),
            "読めない記録で消去を出さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z54：空き容量の不足の画面に「記録を消す」を出す作りでは赤になる（H19 の操作だけ）
    func testPositiveControlZ54StorageFullOffersEraseFails() async {
        let problems = await Self.problems(.storageFullOffersErase)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.overviewBroken(content: [("H19", [.actions])]),
            "空き容量の不足で消去を出す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z55：決め方で低電力を捨てる作りでは赤になる（低電力の端末で開く N24 の読み終えた後と、入れ直した後〔上限まで待つ〕と、
    /// D13。切った後は本物と同じ表示だが、操作の後の並びとして赤）
    func testPositiveControlZ55IgnoresLowPowerFails() async {
        let problems = await Self.problems(.ignoresLowPower)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("N24", [.afterLoad, .afterActions])) + Self.overviewBroken(display: ["D13"]),
            "低電力を捨てる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z56：低電力の切り替えの知らせで決め直さない作りでは赤になる（N24 の操作の後だけ。切った後も行が残る〔上限まで待つ〕。
    /// 読み終えた後は、読み終わりで決め直すので本物と同じ）
    func testPositiveControlZ56IgnoresLowPowerEventsFails() async {
        let problems = await Self.problems(.ignoresLowPowerEvents)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("N24", [.afterActions])),
            "低電力の知らせで決め直さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z57：記録が読めないを仮の表示にする作りでは赤になる（記録を消せなかった N19 の操作の後・記録が読めない端末で開いた
    /// N23 の読み終えた後と、D10。N23 の消した後は説明なので本物と同じ）
    func testPositiveControlZ57StoreUnavailableAsProvisionalFails() async {
        let problems = await Self.problems(.storeUnavailableAsProvisional)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("N19", [.afterActions]), ("N23", [.afterLoad]))
                + Self.overviewBroken(display: ["D10"]),
            "記録が読めないを仮の表示にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z58：決め方で押した後の印を見ない作りでは赤になる（スキャンを始める N16・N17・N21・N22 の押した直後と、D14・D16）
    func testPositiveControlZ58IgnoresPressMarkFails() async {
        let problems = await Self.problems(.ignoresPressMark)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("N16", [.atPress]),
                ("N17", [.atPress]),
                ("N21", [.atPress]),
                ("N22", [.atPress])
            ) + Self.overviewBroken(display: ["D14", "D16"]),
            "押した後の印を見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z59：係の状態が流れてきても押した後の印を下ろさない作りでは赤になる（スキャンを始める N16・N17・N21・N22 の操作の後が
    /// 押した後の準備のまま。スキャン中は印を見ないので、N21・N22 のスキャン中は本物と同じ）
    func testPositiveControlZ59NeverClearsPressMarkFails() async {
        let problems = await Self.problems(.neverClearsPressMark)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("N16", [.afterActions]),
                ("N17", [.afterActions]),
                ("N21", [.afterActions]),
                ("N22", [.afterActions])
            ),
            "押した後の印を下ろさない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z60：中身に低電力の行を出さない作りでは赤になる（低電力の H9・H10・H13・H14 の行だけ。場面は表示の値しか見ない）
    func testPositiveControlZ60DropsLowPowerLineFails() async {
        let problems = await Self.problems(.dropsLowPowerLine)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.overviewBroken(
                content: [("H9", [.lines]), ("H10", [.lines]), ("H13", [.lines]), ("H14", [.lines])]
            ),
            "低電力の行を出さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z61：判定を組めなかった回を止まった回として写す作りでは赤になる（組めなかった回の D2・D15 だけ。場面では流していない）
    func testPositiveControlZ61ClassifierUnavailableAsStoppedFails() async {
        let problems = await Self.problems(.classifierUnavailableAsStopped)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.overviewBroken(display: ["D2", "D15"]),
            "組めなかった回を止まった回として写す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z62：中断・止まった後も「再開」を出さない作りでは赤になる（中断・止まった回の H10〜H13・H15・H16 の操作だけ）
    func testPositiveControlZ62NoResumeAfterPauseFails() async {
        let problems = await Self.problems(.noResumeAfterPause)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.overviewBroken(
                content: [
                    ("H10", [.actions]), ("H11", [.actions]), ("H12", [.actions]), ("H13", [.actions]), ("H15", [.actions]),
                    ("H16", [.actions]),
                ]
            ),
            "中断・止まった後に再開を出さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z63：低電力の知らせを読む Task が self を強く持つ作りでは赤になる（片付けの「外れない」だけ。表示は本物と同じ）
    func testPositiveControlZ63KeepsSelfInLowPowerTaskFails() async {
        let problems = await Self.problems(.keepsSelfInLowPowerTask)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: [SkyAlbumHomeCleanupCheck.lingeringLine],
            "Task が self を強く持つ作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z95（タスク15.6・要件5.12）：確かめていない写真が 0 枚でも入口を出す作りでは赤になる
    /// （件数の画面のうち、確かめていない写真が 0 枚の H2・H4・H6・H16・H17 の操作だけ）
    func testPositiveControlZ95AlwaysOffersReviewFails() async {
        let problems = await Self.problems(.alwaysOffersReview)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.overviewBroken(
                content: [("H2", [.actions]), ("H4", [.actions]), ("H6", [.actions]), ("H16", [.actions]), ("H17", [.actions])]
            ),
            "0 枚でも入口を出す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z96（タスク15.6・要件5.12）：確かめていない写真があっても入口を出さない作りでは赤になる（H3・H5・H15 の操作だけ）
    func testPositiveControlZ96NeverOffersReviewFails() async {
        let problems = await Self.problems(.neverOffersReview)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.overviewBroken(content: [("H3", [.actions]), ("H5", [.actions]), ("H15", [.actions])]),
            "入口を出さない作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 確定の結果（タスク15.7。今の N・P・C・D・H と片付けに加え、N25・H21〜H23 に流す）

    /// タスク15.7 の壊した作りを、今の確かめの全部（problems と同じ）と、N25・H21〜H23 に流した破れ（この順につなぐ）
    private static func appliedProblems(_ flaw: FlawedSkyAlbumHomeViewModel.Flaw) async -> [String] {
        let current = await problems(flaw)
        let scenes = await SkyAlbumHomeScript.problems(SkyAlbumHomeScript.appliedScenes, FlawedSkyAlbumHomeViewModel.maker(flaw))
        let rows = await OverviewTable.appliedProblems(content: FlawedSkyAlbumHomeViewModel.tableScanContent(flaw))
        return current + scenes + rows
    }

    /// N25・H21〜H23 の赤のマスを、流し手の破れの文の形にし、場面・行の順・項目の順に並べる（今の確かめには赤を置かない＝空であることを見る。
    /// 無い番号は、その番号の文を足す）
    private static func appliedBroken(scenes marks: [(String, [Item])] = [], rows: [(String, [ContentItem])] = []) -> [String] {
        var lines: [String] = []
        let scenes = SkyAlbumHomeScript.appliedScenes
        for scene in scenes {
            let items = marks.filter { $0.0 == scene.code }.flatMap(\.1)
            for item in Item.allCases where items.contains(item) {
                lines.append(SkyAlbumHomeScript.line(scene, item))
            }
        }
        for (code, _) in marks where !scenes.contains(where: { $0.code == code }) {
            lines.append("台本に無い場面：\(code)")
        }
        for row in OverviewTable.appliedRows {
            let items = rows.filter { $0.0 == row.code }.flatMap(\.1)
            for item in ContentItem.allCases where items.contains(item) {
                lines.append(OverviewTable.contentLine(row, item))
            }
        }
        for (code, _) in rows where !OverviewTable.appliedRows.contains(where: { $0.code == code }) {
            lines.append("表に無い行：\(code)")
        }
        return lines
    }

    /// 陽性対照 Z123（タスク15.7・問3：結果は最初の画面に出す）：係の確定の結果を作ったときに写すだけで追わない作りでは、
    /// 開いた後の確定の結果を写せず赤になる
    func testPositiveControlZ123SkipsAppliedChangesFails() async {
        let problems = await Self.appliedProblems(.skipsAppliedChanges)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.appliedBroken(scenes: [("N25", [.lastApplied])]), "確定の結果を追わない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z124（タスク15.7・要件8.20）：件数の画面に確定の結果の行を出さない作りでは赤になる（結果のある H21〜H23 の行だけ）
    func testPositiveControlZ124SkipsAppliedLineFails() async {
        let problems = await Self.appliedProblems(.skipsAppliedLine)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.appliedBroken(rows: [("H21", [.lines]), ("H22", [.lines]), ("H23", [.lines])]),
            "確定の結果の行を出さない作りでは確かめが失敗するはず"
        )
    }

    // MARK: - アルバムが消えた画面・一覧への入口・作り直し（タスク15.8。今の N・P・C・D・H・片付けと N25・H21〜H23 に加え、

    //   N26〜N28・H24〜H28・A1〜A8 に流す）

    /// タスク15.8 の壊した作りを、今の確かめの全部と確定の結果の場面・行（appliedProblems と同じ）と、N26〜N28・H24〜H28・A1〜A8 に
    /// 流した破れ（この順につなぐ）
    private static func managedProblems(_ flaw: FlawedSkyAlbumHomeViewModel.Flaw) async -> [String] {
        let current = await appliedProblems(flaw)
        let scenes = await SkyAlbumHomeScript.problems(SkyAlbumHomeScript.missingScenes, FlawedSkyAlbumHomeViewModel.maker(flaw))
        let rows = await OverviewTable.manageProblems(content: FlawedSkyAlbumHomeViewModel.tableScanContent(flaw))
        let alerts = await SkyAlbumHomeRecreateTable.problems(alert: FlawedSkyAlbumHomeViewModel.tableRecreateAlert(flaw))
        return current + scenes + rows + alerts
    }

    /// N26〜N28・H24〜H28・A1〜A8 の赤のマスを、流し手の破れの文の形にし、場面・行の順・項目の順に並べる
    /// （今の確かめと確定の結果の場面・行の赤は、broken・tableBroken・overviewBroken・appliedBroken で前につなぐ。無い番号は、その番号の文を足す）
    /// - Parameters:
    ///   - marks: 赤になる N26〜N28 の番号と項目
    ///   - rows: 赤になる H24〜H28 の番号と項目
    ///   - alerts: 赤になる A 行の番号
    private static func managedBroken(
        scenes marks: [(String, [Item])] = [], rows: [(String, [ContentItem])] = [], alerts: [String] = []
    ) -> [String] {
        var lines: [String] = []
        let scenes = SkyAlbumHomeScript.missingScenes
        for scene in scenes {
            let items = marks.filter { $0.0 == scene.code }.flatMap(\.1)
            for item in Item.allCases where items.contains(item) {
                lines.append(SkyAlbumHomeScript.line(scene, item))
            }
        }
        for (code, _) in marks where !scenes.contains(where: { $0.code == code }) {
            lines.append("台本に無い場面：\(code)")
        }
        for row in OverviewTable.manageRows {
            let items = rows.filter { $0.0 == row.code }.flatMap(\.1)
            for item in ContentItem.allCases where items.contains(item) {
                lines.append(OverviewTable.contentLine(row, item))
            }
        }
        for (code, _) in rows where !OverviewTable.manageRows.contains(where: { $0.code == code }) {
            lines.append("表に無い行：\(code)")
        }
        for row in SkyAlbumHomeRecreateTable.rows where alerts.contains(row.code) {
            lines.append(SkyAlbumHomeRecreateTable.line(row))
        }
        for code in alerts where !SkyAlbumHomeRecreateTable.rows.contains(where: { $0.code == code }) {
            lines.append("表に無い行：\(code)")
        }
        return lines
    }

    /// 陽性対照 Z136（タスク15.8・要件9.1・9.11）：追加済み・除外が 0 枚でも一覧への入口を 2 つとも出す作りでは赤になる
    /// （件数の画面の H 行のうち、追加済みか除外が 0 枚の H2〜H6・H15〜H17・H21〜H25 の操作だけ。両方 1 枚以上の H26・H27 と、
    /// 表示の値しか見ない N 場面・D 行は本物と同じ）
    func testPositiveControlZ136AlwaysOffersListsFails() async {
        let problems = await Self.managedProblems(.alwaysOffersLists)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.overviewBroken(
                content: [
                    ("H2", [.actions]), ("H3", [.actions]), ("H4", [.actions]), ("H5", [.actions]), ("H6", [.actions]),
                    ("H15", [.actions]), ("H16", [.actions]), ("H17", [.actions]),
                ]
            )
                + Self.appliedBroken(rows: [("H21", [.actions]), ("H22", [.actions]), ("H23", [.actions])])
                + Self.managedBroken(rows: [("H24", [.actions]), ("H25", [.actions])]),
            "0 枚でも一覧の入口を出す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z137（タスク15.8・要件9.1・9.11）：追加済み・除外があっても一覧への入口を出さない作りでは赤になる
    /// （追加済みか除外が 1 枚以上の H21・H22・H24〜H27 の操作だけ。今の H 行〔H1〜H20〕はどれも両方 0 枚なので本物と同じ）
    func testPositiveControlZ137NeverOffersListsFails() async {
        let problems = await Self.managedProblems(.neverOffersLists)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.appliedBroken(rows: [("H21", [.actions]), ("H22", [.actions])])
                + Self.managedBroken(rows: [("H24", [.actions]), ("H25", [.actions]), ("H26", [.actions]), ("H27", [.actions])]),
            "一覧の入口を出さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z138（タスク15.8・要件8.8）：アルバムが消えたを仮の表示のままにする作りでは赤になる（D9 と、N26〜N28 の読み終えた後と、
    /// 作り直せずにアルバムが消えた状態のままの N28 の操作の後。N26・N27 は作り直すと件数の画面になるので、操作の後は本物と同じ。
    /// 開いた直後は係がまだ off なので読み込み中＝本物と同じ）
    func testPositiveControlZ138AlbumMissingAsProvisionalFails() async {
        let problems = await Self.managedProblems(.albumMissingAsProvisional)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.overviewBroken(display: ["D9"])
                + Self.managedBroken(scenes: [("N26", [.afterLoad]), ("N27", [.afterLoad]), ("N28", [.afterLoad, .afterActions])]),
            "アルバムが消えたを仮の表示にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z139（タスク15.8）：作り直しの返り値を絞らず、どの失敗でも窓に出す作りでは赤になる（窓を出さない失敗の A2〜A5 だけ。
    /// 返り値なしの A1 と、N26・N27〔返り値なし〕・N28〔作る口の失敗＝もともと窓に出す〕は本物と同じ）
    func testPositiveControlZ139AlertsEveryRecreateFailureFails() async {
        let problems = await Self.managedProblems(.alertsEveryRecreateFailure)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.managedBroken(alerts: ["A2", "A3", "A4", "A5"]),
            "どの失敗でも作り直しの窓を出す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z140（タスク15.8・要件8.9）：作り直しの窓に出す失敗を返さない作りでは赤になる（窓に出す A6〜A8 と、作る口が断る N28 の
    /// 作り直しの窓だけ。表示は係の状態で決まるので本物と同じ）
    func testPositiveControlZ140DropsRecreateAlertFails() async {
        let problems = await Self.managedProblems(.dropsRecreateAlert)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.managedBroken(scenes: [("N28", [.recreateFailure])], alerts: ["A6", "A7", "A8"]),
            "作り直しの窓を出さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z141（タスク15.8・要件8.9）：作り直しの二度押しで係を 2 回呼ぶ作りでは赤になる（続けて 2 回押す N27 のアルバムを読んだ回数
    /// だけ。2 回目の作り直しは、1 回目で作った a02 を読んで、作らずに返る。表示と窓は本物と同じ）
    func testPositiveControlZ141RecreatesOnEveryPressFails() async {
        let problems = await Self.managedProblems(.recreatesOnEveryPress)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.managedBroken(scenes: [("N27", [.albumReads])]),
            "作り直しの二度押しで係を 2 回呼ぶ作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 件数の画面に足すもの（タスク15.5。今の確かめの全部に加え、N29〜N38・H29〜H37・V1〜V13 に流す）

    /// タスク15.5 の壊した作りを、今の確かめの全部（managedProblems と同じ）と、N29〜N38・H29〜H37・V1〜V13 に流した破れ（この順につなぐ）
    private static func extrasProblems(_ flaw: FlawedSkyAlbumHomeViewModel.Flaw) async -> [String] {
        let current = await managedProblems(flaw)
        let scenes = await SkyAlbumHomeScript.problems(SkyAlbumHomeScript.extrasScenes, FlawedSkyAlbumHomeViewModel.maker(flaw))
        let rows = await OverviewTable.extrasProblems(content: FlawedSkyAlbumHomeViewModel.tableScanContent(flaw))
        let offers = await SkyAlbumHomeRescanOfferTable.problems(offer: FlawedSkyAlbumHomeViewModel.tableRescanOffer(flaw))
        return current + scenes + rows + offers
    }

    /// N29〜N38・H29〜H37・V1〜V13 の赤のマスを、流し手の破れの文の形にし、場面・行の順・項目の順に並べる（今の確かめには赤を置かない＝
    /// 空であることを見る。無い番号は、その番号の文を足す）
    /// - Parameters:
    ///   - marks: 赤になる N29〜N38 の番号と項目
    ///   - rows: 赤になる H29〜H37 の番号と項目
    ///   - offers: 赤になる V 行の番号
    private static func extrasBroken(
        scenes marks: [(String, [Item])] = [], rows: [(String, [ContentItem])] = [], offers: [String] = []
    ) -> [String] {
        var lines: [String] = []
        let scenes = SkyAlbumHomeScript.extrasScenes
        for scene in scenes {
            let items = marks.filter { $0.0 == scene.code }.flatMap(\.1)
            for item in Item.allCases where items.contains(item) {
                lines.append(SkyAlbumHomeScript.line(scene, item))
            }
        }
        for (code, _) in marks where !scenes.contains(where: { $0.code == code }) {
            lines.append("台本に無い場面：\(code)")
        }
        for row in OverviewTable.extrasRows {
            let items = rows.filter { $0.0 == row.code }.flatMap(\.1)
            for item in ContentItem.allCases where items.contains(item) {
                lines.append(OverviewTable.contentLine(row, item))
            }
        }
        for (code, _) in rows where !OverviewTable.extrasRows.contains(where: { $0.code == code }) {
            lines.append("表に無い行：\(code)")
        }
        for row in SkyAlbumHomeRescanOfferTable.rows where offers.contains(row.code) {
            lines.append(SkyAlbumHomeRescanOfferTable.line(row))
        }
        for code in offers where !SkyAlbumHomeRescanOfferTable.rows.contains(where: { $0.code == code }) {
            lines.append("表に無い行：\(code)")
        }
        return lines
    }

    /// 陽性対照 Z172（タスク15.5）：開いたときに添え物を読まない作りでは赤になる（開いたときに件数の画面になる N29〜N33・N37・N38 の
    /// 読み終えた後。件数のまま続ける N32・N38 は操作の後も。ほかの版の記録がある場面は、写真の並びを読んだ回数が 1 回減る。
    /// N32 の記録は今の版だけなので、回数は本物と同じ。開いたときに件数でない N34〜N36 は、替わったときに読むので本物と同じ）
    func testPositiveControlZ172SkipsDetailsOnOpenFails() async {
        let problems = await Self.extrasProblems(.skipsDetailsOnOpen)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.extrasBroken(
                scenes: [
                    ("N29", [.extrasAfterLoad, .libraryReads]), ("N30", [.extrasAfterLoad, .libraryReads]),
                    ("N31", [.extrasAfterLoad, .libraryReads]), ("N32", [.extrasAfterLoad, .extrasAfterActions]),
                    ("N33", [.extrasAfterLoad, .libraryReads]), ("N37", [.extrasAfterLoad, .libraryReads]),
                    ("N38", [.extrasAfterLoad, .extrasAfterActions, .libraryReads]),
                ]
            ),
            "開いたときに添え物を読まない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z173（タスク15.5）：件数に替わっても添え物を読まない作りでは赤になる（スキャンの後の N29・N30・N34 と、オンにした後の N35 の
    /// 操作の後。スキャンの後もほかの版の記録が残る N30 は、写真の並びを読んだ回数も 2 回減る。N29 は残らないので回数は本物と同じ）
    func testPositiveControlZ173SkipsDetailsOnReturnFails() async {
        let problems = await Self.extrasProblems(.skipsDetailsOnReturn)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.extrasBroken(
                scenes: [
                    ("N29", [.extrasAfterActions]), ("N30", [.extrasAfterActions, .libraryReads]), ("N34", [.extrasAfterActions]),
                    ("N35", [.extrasAfterActions]),
                ]
            ),
            "件数に替わっても添え物を読まない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z174（タスク15.5）：件数のままでも読み直す作りでは赤になる（確定で件数だけが変わる N32 の操作の後の大きさが、新しい値になる。
    /// オンにした後に 2 回読む N35 は、同じ手の中なので大きさが同じで、記録も今の版だけなので回数も同じ）
    func testPositiveControlZ174ReadsDetailsOnEveryCountFails() async {
        let problems = await Self.extrasProblems(.readsDetailsOnEveryCount)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.extrasBroken(scenes: [("N32", [.extrasAfterActions])]),
            "件数のままでも添え物を読み直す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z175（タスク15.5）：件数でなくなっても前の答えを捨てない作りでは赤になる（オフにした N33 の操作の後に、知らせと大きさが残る。
    /// スキャンの場面は、件数に戻ったときに読み直すので本物と同じ）
    func testPositiveControlZ175KeepsDetailsOffOverviewFails() async {
        let problems = await Self.extrasProblems(.keepsDetailsOffOverview)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.extrasBroken(scenes: [("N33", [.extrasAfterActions])]),
            "前の答えを捨てない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z176（タスク15.5・案の穴2）：開いたときの読みが終わる前の替わりでも読む作りでは赤になる（開いたときに off から件数に替わり、
    /// ほかの版の記録がある N29・N30・N33・N37・N38 の、写真の並びを読んだ回数が 1 回増える。値は同じなので、足すものは本物と同じ。
    /// もう件数のときに開く N31・N32 は替わりが無い）
    func testPositiveControlZ176ReadsDetailsBeforeLoadedFails() async {
        let problems = await Self.extrasProblems(.readsDetailsBeforeLoaded)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.extrasBroken(
                scenes: [
                    ("N29", [.libraryReads]), ("N30", [.libraryReads]), ("N33", [.libraryReads]), ("N37", [.libraryReads]),
                    ("N38", [.libraryReads]),
                ]
            ),
            "初めて開いたときに添え物を 2 回読む作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z177（タスク15.5・要件8.13）：オンにした後に見比べない作りでは赤になる（N35 だけ。外した p01 が追加済みのまま・名前は設定の
    /// 決まった名前・アルバムを読まない・足すものの名前が無い。今の N 場面でオンにするのは初回の前の端末だけなので、本物と同じ）
    func testPositiveControlZ177SkipsComparisonOnEnableFails() async {
        let problems = await Self.extrasProblems(.skipsComparisonOnEnable)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.extrasBroken(scenes: [("N35", [.afterActions, .albumName, .albumReads, .extrasAfterActions])]),
            "オンにした後に見比べない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z178（タスク15.5・案の穴3）：オンの保存に失敗しても見比べる作りでは赤になる（N36 の操作の後が、記録に書けない画面でなく説明に
    /// 戻る。今の N 場面のオンは、見比べても同じ状態に合わせ直すだけなので本物と同じ）
    func testPositiveControlZ178ComparesAfterFailedEnableFails() async {
        let problems = await Self.extrasProblems(.comparesAfterFailedEnable)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.extrasBroken(scenes: [("N36", [.afterActions])]),
            "オンの保存に失敗しても見比べる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z179（タスク15.5・要件10.7）：最後の回を見ない作りでは赤になる（再スキャンを始めた V9〜V12 と、判定し直せない写真が残る N30 の
    /// 再スキャンの直後。N29 はほかの版が残らないので本物と同じ）
    func testPositiveControlZ179IgnoresLastScanForRescanFails() async {
        let problems = await Self.extrasProblems(.ignoresLastScanForRescan)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.extrasBroken(scenes: [("N30", [.extrasAfterActions])], offers: ["V9", "V10", "V11", "V12"]),
            "最後の回を見ずに知らせを出す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z180（タスク15.5・案の穴4）：再スキャンの判定を組めなかった回でも出さない作りでは赤になる（V13 だけ。場面では流れない）
    func testPositiveControlZ180NeverOffersAfterAnyRescanFails() async {
        let problems = await Self.extrasProblems(.neverOffersAfterAnyRescan)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.extrasBroken(offers: ["V13"]), "組めなかった再スキャンの後に知らせを出さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z181（タスク15.5・案の穴1）：回し終えた回なら種類によらず出さない作りでは赤になる（V4・V5 と、新しい写真を回し終えた N30 の
    /// 2 つ目の操作の後・N31 の読み終えた後）
    func testPositiveControlZ181NeverOffersAfterFinishedFails() async {
        let problems = await Self.extrasProblems(.neverOffersAfterFinished)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.extrasBroken(
                scenes: [("N30", [.extrasAfterActions]), ("N31", [.extrasAfterLoad])], offers: ["V4", "V5"]
            ),
            "回し終えた回の後に知らせを出さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z182（タスク15.5）：「再開」が出る回なら種類によらず出さない作りでは赤になる（新しい写真の V6〜V8 だけ。
    /// ほかの版が残ったまま新しい写真を中断する場面は置いていない）
    func testPositiveControlZ182NeverOffersWithResumeFails() async {
        let problems = await Self.extrasProblems(.neverOffersWithResume)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.extrasBroken(offers: ["V6", "V7", "V8"]), "新しい写真の再開だけで知らせを出さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z183（タスク15.5・要件10.7）：ほかの版の有無を見ない作りでは赤になる（V1・V2 と、ほかの版の無い N32・N34〜N36 の読み終えた後・
    /// 操作の後と、答えを捨てた N33 の操作の後。N29 の再スキャンの直後は、最後の回で出さないので本物と同じ）
    func testPositiveControlZ183OffersWithoutOtherVersionFails() async {
        let problems = await Self.extrasProblems(.offersWithoutOtherVersion)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.extrasBroken(
                scenes: [
                    ("N32", [.extrasAfterLoad, .extrasAfterActions]), ("N33", [.extrasAfterActions]),
                    ("N34", [.extrasAfterLoad, .extrasAfterActions]), ("N35", [.extrasAfterLoad, .extrasAfterActions]),
                    ("N36", [.extrasAfterLoad, .extrasAfterActions]),
                ],
                offers: ["V1", "V2"]
            ),
            "ほかの版が無くても知らせを出す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z184（タスク15.5・要件10.7）：知らせの文だけでボタンを出さない作りでは赤になる（知らせのある H29〜H31 の操作だけ）
    func testPositiveControlZ184RescanMessageWithoutButtonFails() async {
        let problems = await Self.extrasProblems(.rescanMessageWithoutButton)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.extrasBroken(rows: [("H29", [.actions]), ("H30", [.actions]), ("H31", [.actions])]),
            "もう一度ぜんぶ判定するのボタンを出さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z185（タスク15.5・要件10.7）：ボタンだけで知らせの文を出さない作りでは赤になる（知らせのある H29〜H31 の行だけ）
    func testPositiveControlZ185RescanButtonWithoutMessageFails() async {
        let problems = await Self.extrasProblems(.rescanButtonWithoutMessage)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.extrasBroken(rows: [("H29", [.lines]), ("H30", [.lines]), ("H31", [.lines])]),
            "知らせの文を出さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z186（タスク15.5）：「もう一度ぜんぶ判定する」を一覧の後ろに置く作りでは赤になる（知らせと一覧の入口が両方ある H30 の
    /// 操作だけ。一覧の無い H29・H31 は同じ並びになる）
    func testPositiveControlZ186RescanButtonAfterListsFails() async {
        let problems = await Self.extrasProblems(.rescanButtonAfterLists)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.extrasBroken(rows: [("H30", [.actions])]), "ボタンを一覧の後ろに置く作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z187（タスク15.5・要件12.5）：再スキャンを始められる操作が無くても低電力の文を出す作りでは赤になる（H33・H34 の行だけ）
    func testPositiveControlZ187AlwaysShowsRescanLowPowerFails() async {
        let problems = await Self.extrasProblems(.alwaysShowsRescanLowPower)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.extrasBroken(rows: [("H33", [.lines]), ("H34", [.lines])]),
            "低電力の文をいつも出す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z188（タスク15.5・要件12.5）：再スキャンの「再開」で低電力の文を出さない作りでは赤になる（中断の H32 と、止まった H37 の行だけ。
    /// H30 は「もう一度ぜんぶ判定する」があるので本物と同じ）
    func testPositiveControlZ188DropsLowPowerOnRescanResumeFails() async {
        let problems = await Self.extrasProblems(.dropsLowPowerOnRescanResume)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.extrasBroken(rows: [("H32", [.lines]), ("H37", [.lines])]),
            "再スキャンの再開で低電力の文を出さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z189（タスク15.5・要件8.13）：名前の行を出さない作りでは赤になる（名前のある H30・H35 の行だけ）
    func testPositiveControlZ189DropsAlbumNameLineFails() async {
        let problems = await Self.extrasProblems(.dropsAlbumNameLine)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.extrasBroken(rows: [("H30", [.lines]), ("H35", [.lines])]),
            "アルバムの名前の行を出さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z190（タスク15.5・要件12.9）：大きさの行を出さない作りでは赤になる（大きさのある H30・H36 の行だけ）
    func testPositiveControlZ190DropsStorageLineFails() async {
        let problems = await Self.extrasProblems(.dropsStorageLine)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.extrasBroken(rows: [("H30", [.lines]), ("H36", [.lines])]),
            "記録の大きさの行を出さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z191（タスク15.5・要件10.7）：「もう一度ぜんぶ判定する」で新しい写真のスキャンを始める作りでは赤になる（対象が 0 枚で回し終え、
    /// 件数も終わり方も本物と同じだが、ほかの版が残るので N29・N30 の操作の後に知らせが出たままになる。N29 は、後の添え物が写真の並びを
    /// 読むので回数も 1 回増える。N30 は本物でも後の添え物が読むので、回数は同じ）
    func testPositiveControlZ191RescanStartsNewPhotosFails() async {
        let problems = await Self.extrasProblems(.rescanStartsNewPhotos)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.extrasBroken(
                scenes: [("N29", [.extrasAfterActions, .libraryReads]), ("N30", [.extrasAfterActions])]
            ),
            "再スキャンのボタンで新しい写真を判定する作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z192（タスク15.5・要件8.13）：係が名前を読んでいなくても決まった名前を足す作りでは赤になる（アルバムの無い N34・N37 と、
    /// オフで開いてまだ読んでいない N35・N36 の読み終えた後。N34・N36 は操作の後も無いまま。N35 は操作の後に今の名前を読む）
    func testPositiveControlZ192ConfiguredNameInExtrasFails() async {
        let problems = await Self.extrasProblems(.configuredNameInExtras)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.extrasBroken(
                scenes: [
                    ("N34", [.extrasAfterLoad, .extrasAfterActions]), ("N35", [.extrasAfterLoad]),
                    ("N36", [.extrasAfterLoad, .extrasAfterActions]), ("N37", [.extrasAfterLoad]),
                ]
            ),
            "決まった名前を今の名前として足す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z193（タスク15.5・要件12.5）：低電力の切り替えで足すものを決め直さない作りでは赤になる（N38 の操作の後だけ。
    /// 初回の前の画面の N24 は、表示を決め直すので本物と同じ）
    func testPositiveControlZ193SkipsExtrasOnLowPowerFails() async {
        let problems = await Self.extrasProblems(.skipsExtrasOnLowPower)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.extrasBroken(scenes: [("N38", [.extrasAfterActions])]),
            "低電力の切り替えを足すものに写さない作りでは確かめが失敗するはず"
        )
    }
}
