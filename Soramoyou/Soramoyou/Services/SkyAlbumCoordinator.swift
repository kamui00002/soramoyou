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
//    同じ値のとき・読めないとき・保存できないときは送らない。読めないとき・保存できないときは、
//    代わりに sky_album_error を送る（タスク14.5 で足した・14.1 の申し送り）
//  - 係の操作（読み直し・ON・OFF・復帰の確かめ直し・許可を求める）は、呼ばれた順に 1 つずつ流す
//    （前の操作が終わるまで次を始めない）。ON→OFF を続けて呼ぶと、最後に呼んだ値が残る。
//    許可を求める操作も同じ列に通す（OS の許可の画面が閉じると復帰が来るので、同じ変化を 2 回送らないため）
//  - 作るときは何も読まない・開かない（要件10.16。記録の係も置き場を開かずに作れる）。作った直後の state は off
//    （読む前のちらつきの扱いは、画面のタスク15.1 で決める）
//  - 本番の組み立て（shared）は SkyAlbumAssembly.swift（タスク15.1）。判定の部品は作るときに Vision のラベル一覧を読むので、
//    判定は初めて要るときに、スキャンの中で組む（14.5 の案の問1 で利用者が決めた。要るのは、スキャンを始めるときと、
//    タスク15.5 から、件数の画面の添え物を読むとき）
//  - ログの行は、sky_album_error を送るときだけ、エラーの種類と件数だけを書く（写真やアルバムの識別子を補間しない・要件14.6・タスク14.5）
//
//  タスク14.3（スキャンの開始と、画面を離れたとき）で足したこと：
//  - スキャン全体を係の列の 1 つの操作として流す（startScan）。復帰・ON・OFF・読み直し・許可を求める操作は、
//    スキャンが終わるまで待つ（出口とスキャンを同じ列に通す・状態の行を古い写しで上書きしない）。
//    止める知らせ（OFF・中断・背面）だけは、列に並ぶ前に届ける
//  - 始める前の止める知らせは「世代」の番号で拾う。OFF・中断・背面は最初の await の前に同期で世代を進め、
//    スキャンの操作は呼ばれたときの世代を写して、列の中の await のたびと、スキャンを始めた直後に見比べる。
//    世代が変わっていたら始めない（表示は今に合わせる・計測は送らない・最後の回は変えない）
//  - startScan は同期の関数で、列の操作を待つだけの別の Task を返す（画面が取り消しても止まらない＝要件5.11）。
//    2 回目は列に並べずに捨てる。再開の口は置かない（再開＝同じ種類で startScan し直す。規則が続きだけを対象にする）
//  - 初回スキャンで変更履歴の印がまだ無いときだけ、写真の並びを読む前に今の印を状態の行に書く（差分の起点）。
//    印が読めなければ印なしで始める（設計の Error Handling）
//  - 背面に回ったら止める（D11）。OS の知らせは、係がスキャンの間だけ自分で受ける（利用者の決定）。
//    前面に戻っても、止まったスキャンは自動で続けない（利用者の決定）。ただし初回スキャンの後は、戻って 3 秒後の差分スキャンが、
//    まだ判定していない写真を判定する（2026-12-26 の利用者の決定・タスク20.1）
//  - 計測：始めたら sky_album_scan_started、閉じたら sky_album_scan_finished。本機能のエラーで止まったら
//    sky_album_error も送る（利用者の決定）。始める前の記録の失敗（読めない・書けない）も sky_album_error を送る。
//    許可が無い・OFF・種類が合わないは送らない（失敗ではない）
//  - 低電力モードの知らせを出すかは needsLowPowerNotice で答える（初回と再スキャンの前だけ・要件12.5）。出すのは画面
//
//  タスク14.4（画面を開いたときの比較と、アルバムが消えたとき）で足したこと：
//  - 出口（PhotosAlbumExit）と時刻の時計を init で受け取る。出口は組み立てる側が設定の名前で作って渡す（係は名前を知らない）
//  - 画面を開いたときの比較（refreshOnOpen）は同期の関数で、列に並べた Task を返す（走っているスキャンの後ろに並ぶ）。
//    比べるのは ON・全写真・初回スキャン済み・記録にアルバムの ID があるときだけ（ID が無いときに名前で探さない）
//  - アルバムが消えたと分かったら、比べず、その ID をメモリに覚えて albumMissing にする（アプリを閉じると忘れ、次に開いたときにまた確かめる）。
//    状態の決め方は、状態の行の ID と覚えた ID が同じときだけ albumMissing にする（旗でなく ID で持つので、作り直しで ID が変わると外れる）。
//    消えたことでは sky_album_error を送らない（利用者の決定）
//  - 作り直し（recreateAlbum）は、利用者が確定したときだけ呼ぶ操作として 14.4 に入れた（利用者の決定・要件8.9・8.10・8.22）。
//    作り直しの後は比べない（戻した写真は確認待ちに出る。消えた追加済みの取り除きは次に開いたとき）
//  - albumTitle は写真アプリでの今の名前（要件8.13）。比べてアルバムを読めたとき・作り直したときに入れ、消えたと分かったときに nil にする
//
//  タスク14.5（前半＝追加の確定と、ログの行・ON・OFF の送り）で足したこと：
//  - ログの行の口（recordError）を init で受け取る。sky_album_error を送るときに、いつもログの行も書く
//    （件数は写真の数。写真に関係しない失敗は 0。取り消しは、どちらもしない）
//  - ON・OFF で状態の行が読めない・保存できないときも sky_album_error を送る（利用者の操作の失敗は送る・
//    受け身の読み〔読み直し・復帰・開いたとき〕は送らない、の決まり）
//  - 追加の確定（apply）。スキャン中は列に並べずにすぐ返す。選択を先に記録へ書き、計画で渡す。同じ名前のアルバムがあれば
//    1 回目は一覧を返し、選んだ結果を付けた 2 回目で決める。失敗の無い回だけ sky_album_applied を送る
//  - 作ったが、まだ sky_album_applied で「作った」と送っていないアルバムの ID をメモリに覚える（初めての確定で作ったとき・
//    作り直しで記録と違う ID が返ったとき）。その ID のアルバムへの確定を送れたら外す。アプリを閉じると忘れる
//
//  タスク14.5（後半＝アルバムから外す・除外の取り消し・記録の消去）で足したこと：
//  - アルバムから外す（removeFromAlbum）と除外の取り消し（restoreExclusion）は、確定と同じくスキャン中は列に並べずにすぐ返す。
//    外すのは出口の外す口を通し（窓と除外の記録を 1 回で書く）、外せたら sky_album_removed（source=in_app）を送る。
//    取り消しは記録だけの操作で、許可を見ず、判定によらず戻す（利用者の決定）
//  - 記録の消去（eraseRecords）は、OFF と同じく列に並ぶ前にスキャンを止める。消せたら覚え（名前・最後の回・消えた覚え・
//    まだ送っていない作った ID）を全部消し、読まずに off にする（消去の後は OFF に戻す・利用者の決定）。
//    読めない記録を消したときは sky_album_error（store_unreadable）を 1 回送る（利用者の決定）
//  - ログの行の件数：係が最初に読む状態の行の失敗は 0（確定と同じ）。外す・取り消しのその後の失敗は 1（その写真）。消去は 0
//
//  タスク15.1（前半＝本番の組み立てと、判定を遅らせる作り）で足したこと：
//  - スキャンの開始で、判定の版を読むのを、初回の印を書く前へ動かした（初めてのときは、ここでスキャンが判定を組む）。
//    組めなかった回は記録に何も書かず、始めない（2026-12-04 の利用者の決定）。表示は今に合わせ（storeUnavailable にしない）、
//    止まった理由（classifierUnavailable）を最後の回に残し、sky_album_error（unknown）とログの行を送る。
//    始めていないので scan_started・scan_finished は送らない。次に始めたら、スキャンが組み直す（失敗を覚えない）
//  - 版を読む await の後も、ほかの await と同じく止める知らせを見比べる（止める側が勝つ＝送らない・最後の回を変えない）
//
//  タスク15.1（後半の後の直し＝問7）で足したこと：
//  - 画面を開いたときの比較（refreshOnOpen）も、置き場が無ければ置き場を開かず off にする（説明を見ただけの端末に
//    置き場を作らない・2026-12-04 の利用者の決定。復帰の確かめ直しと同じ決め方）
//
//  タスク15.6（候補の確認の画面）で足したこと：
//  - 候補を読む口（reviewCandidates）と、1 枚の選択を書く口（recordReviewChoice）。どちらも確定と同じく、スキャン中は列に並べずに
//    すぐ返し、列の中で流す（画面が記録を直接書かない＝確定の「読む→渡す」の間に割り込ませない。案で利用者が承認した）
//  - 読む口は、スキャンと同じ読みの写真の並び（scanTargets・新しい順）で記録を引き直し、ライブラリに無い記録を出さない
//    （2026-12-06 の問2 で利用者が決めた）。受け身の読みなので、読めなくても送らない
//  - 書く口は、押すたびに 1 枚ずつ書く（問1 で利用者が決めた）。その 1 枚の記録だけを読み、候補でなければ何もしない。
//    許可は見ない（記録だけの操作・除外の取り消しと同じ）。利用者の操作なので、読めない・書けないときは送る
//  - 縮小画像は、写真ライブラリを読む口をそのまま呼ぶ（thumbnail。列に並べない）
//
//  タスク15.8（追加済みと除外の一覧）で足したこと：
//  - 一覧を読む口（manageLists）。候補を読む口と同じ読み方（スキャン中は列に並べずにすぐ返す・写真の並びで記録を引き直す・
//    受け身の読みなので送らない）で、追加済み（手でも自動でも）と除外に分けて返す（案で利用者が承認した）
//  - 確定の結果の覚え（lastApplied）を、アルバムが消えたと分かったとき（開いたときの比較の missing と、外す・確定の途中の
//    albumMissing で消えた覚えを立てた回）と、作り直して新しいアルバムを作ったときにも消す（案で利用者が承認した。
//    消す所と、もうあった回は消さないことは Claudeが決めた）。確定の中の準備で消えたと分かる所は、確定のはじめでもう消えているので足さない
//
//  タスク15.8 の後の画面の直し（2026-12-08）で足したこと：
//  - 確定の結果の覚え（lastApplied）を、入れた写真が減ったときにも消す。アプリでアルバムから外せた回（1 枚でも外したら消す・
//    利用者が決めた）と、開いたときの比較で、写真アプリで外した・消したと分かって記録に書けた回（案で利用者が承認した）。
//    追加済みでなかった回・外せなかった回・書けなかった回・取れない除外があるだけの回は消さない。外せたのに記録に書けなかった回は、
//    次に開いたときの比較で消える
//
//  タスク18.2（取れない除外を残す・要件9.15）で足したこと：
//  - 開いたときの比較で、取れない除外（消した・非表示にした写真など）を記録から取り除かない。その写真をメモリに覚え
//    （unreachableExclusions）、件数にだけ出さない（保存する項目は増やさない・案で利用者が承認した）
//  - アルバムが消えた回と、記録にアルバムの ID が無い回は、比べず・書かず、除外だけを読んで覚える。読めなければ前の覚えのまま（Claudeが決めた）
//  - また取れた除外の、消えたと分かった時刻（deletionNoticedAt）は外す（Claudeが決めた）
//
//  タスク15.5（前半＝判定と記録の側）で足したこと：
//  - 件数の画面の添え物を読む口（overviewDetails）。記録の大きさと、ほかの版で判定した写真があるかを返す。スキャン中も断らずに
//    列に並べ、書かず・送らず・状態も最後の回も変えない。いつ読むかは最初の画面が決める（起動と復帰では読まない・要件10.16）
//  - 判定は、初回スキャン済みの端末で本機能の画面を開いたときにも組む（2026-12-08 の 15.5 の問1 で利用者が決めた。
//    ほかの場合は、今までどおり初めてのスキャンまで組まない）
//  - 非該当に判定し直された写真は、除外の取り消しと作り直しで、保留の候補として戻る（規則の側の直し・問2 で利用者が決めた）
//
//  タスク21.3（自動追加）で足したこと：
//  - 差分スキャンが判定した高信頼度の空を、続けて専用アルバムへ加える（autoAdd）。利用者の操作に譲るときも、判定できた分は
//    加えてから譲る（2026-12-26 の利用者の決定）。加わった写真があった回だけ sky_album_auto_added を送る
//  - 自動追加の設定（isAutoAddEnabled・setAutoAddEnabled）と、トグルを出すか（SkyOverviewDetails の offersAutoAdd）。
//    画面のトグルはタスク21.4 で作る
//

import Combine
import Foundation
import UIKit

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
    /// 専用アルバムが見つからない（全写真の許可があって、記録の ID のアルバムが無い・要件8.8。タスク14.4）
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
    /// 件数を読んで albumMissing にする（読めなければ storeUnavailable・タスク14.4）
    case readCountsAlbumMissing

    /// 状態の行の読みの結果と、許可の状態と、消えたと分かったアルバムの ID から決める（設計の「許可の状態と本機能の表示」の表）
    ///
    /// - 状態の行が読めない → storeUnavailable（OFF にしない・P9。空き容量の不足もそのエラーのまま）
    /// - OFF → off（許可によらない・要件3.2）
    /// - ON・全写真でない → needsPermission(その状態)（未決定・限定・拒否・制限。要件4.5〜4.10）
    /// - ON・全写真・初回スキャンの前 → readyForInitialScan（記録が無いときも・要件10.14）
    /// - ON・全写真・初回スキャン済みで、状態の行のアルバムの ID が、消えたと分かった ID と同じ → 件数を読んで albumMissing（タスク14.4）
    /// - ON・全写真・初回スキャン済み（ほか） → 件数を読む
    /// - Parameters:
    ///   - stored: 状態の行の読みの結果
    ///   - authorization: 全写真（読み書き）の許可の今の状態
    ///   - missingAlbumID: 係が覚えた、消えたと分かったアルバムの ID（覚えが無ければ nil。旗でなく ID で比べるので、
    ///     作り直しで状態の行の ID が変われば albumMissing にならない）
    static func decide(
        stored: Result<SkyAlbumStoreState, SkyAlbumError>,
        authorization: SkyLibraryAuthorization,
        missingAlbumID: SkyAlbumID?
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
        if let albumID = state.albumID, albumID == missingAlbumID {
            return .readCountsAlbumMissing
        }
        return .readCounts
    }
}

// MARK: - 追加の確定の結果

/// 追加の確定の結果（タスク14.5。画面はこの値で次に出すものを決める）
///
/// - applied：渡した。中の failure が nil でなければ途中で止まった（止まった理由は failure、表示は係の state）。
///   attempted は計画の加える写真の数（外した空だけの回は 0・タスク15.7）。入らなかった写真の数は
///   「attempted − 加わった − もう入っていた」で出す（タスク12.2 の申し送り。結果は計画の枚数を持たないため）
/// - needsAlbumChoice：記録にアルバムの ID が無く、同じ名前のアルバムがある。一覧から選ばせ、albumChoice を付けて呼び直す（要件8.6）。
///   一覧は、準備が名前で探した順のまま全部（要件8.7）
/// - notApplied：渡さなかった。nil は何もしなかった（スキャン中・OFF・確定する写真が無い・記録と違う ID のアルバム）、
///   エラーは止まった理由（画面が出す）
/// - notApplied(.albumMissing) は 2 通りある。記録のアルバムが消えた（state が albumMissing）と、選んだアルバムが消えた
///   （state は albumMissing でない）。確認の画面は見分けない（タスク15.7）：前者は係の表示が替わって最初の画面がその表示を出し、
///   後者は確認の画面に失敗の文と「もう一度」を出す（押すと準備から読み直す）
/// - applied の成功・失敗・どちらでもないの分け方は SkyApplyVerdict.of（係と確認の画面が同じ関数で分ける・タスク15.7）
enum SkyApplyOutcome: Equatable, Sendable {
    case applied(SkyDeliveryResult, attempted: Int)
    case needsAlbumChoice([SkyAlbumSummary])
    case notApplied(SkyAlbumError?)
}

// MARK: - 渡した確定の分け方（タスク15.7）

/// 渡した確定（SkyApplyOutcome.applied）の結果を、成功・失敗・どちらでもないに分けたもの（タスク15.7・要件8.18・8.20）
///
/// 係（結果の覚え lastApplied）と確認の画面（閉じる・失敗の文・読み直し）が、同じ of で分ける（分け方を 1 か所に置く）
/// - added：成功。inAlbum はアルバムに入っている写真の数（今回加わった＋もう入っていた・要件8.20 の枚数）
/// - failed：失敗。notAdded は入らなかった写真の数（attempted − 加わった − もう入っていた）、reason は止まった理由（要件8.18）
/// - nothing：どちらでもない（何も入らず、入らなかった写真も無い）。画面は一覧を読み直すだけ
enum SkyApplyVerdict: Equatable, Sendable {
    case added(inAlbum: Int)
    case failed(notAdded: Int, reason: SkyAlbumError)
    case nothing

    /// 渡した結果と、計画の加える写真の数から分ける
    ///
    /// - 失敗があって、入らなかった写真が 1 枚以上なら failed
    /// - ほかで、アルバムに入っている写真が 1 枚以上なら added。直後の印が読めず全部入っていた回（historyUnavailable）と、
    ///   入ったが記録に書けなかった回（出口は加わった写真を delivered に入れて返す）も、写真はアルバムに入っているので added
    ///   （12/06 の案で Claudeが決めた）
    /// - どちらでもなければ nothing（外した空だけの回は、記録に書けなくても nothing＝係の表示が替わる）
    /// - Parameters:
    ///   - result: 出口の結果
    ///   - attempted: 計画の加える写真の数
    /// - Returns: 分けた結果
    static func of(_ result: SkyDeliveryResult, attempted: Int) -> SkyApplyVerdict {
        let inAlbum = result.delivered.count + result.alreadyPresent.count
        // 計画の外の写真は結果に入らない約束なので負にならない見込みだが、なっても 0 にそろえる
        let notAdded = max(0, attempted - inAlbum)
        if let failure = result.failure, notAdded >= 1 {
            return .failed(notAdded: notAdded, reason: failure)
        }
        if inAlbum >= 1 {
            return .added(inAlbum: inAlbum)
        }
        return .nothing
    }
}

// MARK: - 候補の確認の結果（タスク15.6）

/// 候補の確認の画面に出す 1 枚（タスク15.6）。写真と、その記録の今の選択だけを持つ（空か保留かは、入っている区画で分かる）
struct SkyReviewCandidate: Equatable, Sendable {
    /// 写真
    let id: SkyPhotoID
    /// 記録の今の選択（未決・外した・採った）
    let choice: SkyReviewChoice
}

/// 候補を読んだ結果（タスク15.6。画面はこの値で、一覧か読めない文かを決める）
///
/// - read：読めた。空の候補と保留の写真（どちらもスキャンと同じ読みの並び＝新しい順。ライブラリに無い写真は入らない）
/// - notRead：読まなかった。nil は何もしなかった（スキャン中・OFF）、エラーは読めなかった理由（画面が出す）
enum SkyReviewReadOutcome: Equatable, Sendable {
    case read(sky: [SkyReviewCandidate], hold: [SkyReviewCandidate])
    case notRead(SkyAlbumError?)
}

/// 1 枚の選択を書いた結果（タスク15.6）
///
/// - recorded：記録がこの選択になった（同じ値で書かなかったときも）
/// - skipped：何もしなかった（スキャン中・OFF・候補でない・記録が無い）。画面は記録の値に戻す（黙って捨てた選択を画面に残さない・7.8）
/// - failed：書けなかった（理由）。画面は記録の値に戻し、理由の文を出す
enum SkyReviewChoiceOutcome: Equatable, Sendable {
    case recorded
    case skipped
    case failed(SkyAlbumError)
}

// MARK: - 追加済みと除外の一覧（タスク15.8）

/// 追加済みと除外の一覧を読んだ結果（タスク15.8。一覧の画面はこの値で、一覧か読めない文かを決める）
///
/// - read：読めた。追加済み（手で加えた写真も自動で加えた写真も）と除外の写真。どちらもスキャンと同じ読みの並び（新しい順）で、
///   ライブラリに無い写真（消した・非表示にした写真）は入らない。autoAdded は added のうち自動で加えた写真（見出しを分けるため・
///   要件11.9・タスク21.4）
/// - notRead：読まなかった。nil は何もしなかった（スキャン中・OFF）、エラーは読めなかった理由（画面が出す）
enum SkyManageReadOutcome: Equatable, Sendable {
    case read(added: [SkyPhotoID], autoAdded: Set<SkyPhotoID>, excluded: [SkyPhotoID])
    case notRead(SkyAlbumError?)
}

// MARK: - 件数の画面の添え物（タスク15.5）

/// 件数の画面に、件数の後から足すもの（タスク15.5。係の overviewDetails が読む）
struct SkyOverviewDetails: Equatable, Sendable {
    /// 端末の記録の大きさ（バイト。置き場のファイルの合計で、目安・要件12.9）
    let storageBytes: Int64
    /// スキャンの範囲に、今の判定と違う版で判定した写真が 1 枚以上あるか（再スキャンできる知らせの元・要件10.7）。
    /// 判定を組めない・記録や写真の並びが読めないときは false（分からないときは知らせない）
    let hasOtherVersion: Bool
    /// 自動追加のトグルを出すか（要件11.2・11.11・11.12・タスク21.3）。設定の値と、この端末で組んだ判定の版で決める。
    /// 判定を組めないときは false（分からないときは出さない）
    let offersAutoAdd: Bool
}

// MARK: - 係

/// 本機能の係（状態を持ち、流れを組み立てる。タスク14.1 の状態と ON・OFF、タスク14.2 の許可を求める流れと復帰、
/// タスク14.3 のスキャンの開始と画面を離れたとき、タスク14.4 の画面を開いたときの比較とアルバムが消えたとき、
/// タスク14.5 の追加の確定とログの行・アルバムから外す・除外の取り消し・記録の消去、タスク15.6 の候補の確認の読み書き、
/// タスク15.7 の確定を確認の画面と同じ写真・並びにすることと確定の結果の覚え、タスク15.8 の追加済みと除外の一覧を読む口と
/// 結果の覚えを消す時機、タスク15.5 の件数の画面の添え物を読む口）
@MainActor
final class SkyAlbumCoordinator: ObservableObject {
    // MARK: - Properties

    /// 本機能の今の状態（画面が読む）。作った直後は off（まだ何も読んでいない）
    @Published private(set) var state: SkyAlbumFeatureState = .off

    /// 最後に走り終えた回の、最後の進み具合（タスク14.3）。終わった・中断・止まった理由を画面が出すため。
    /// 判定を組めずに始められなかった回も、止まった理由（classifierUnavailable）を件数 0 で入れる（タスク15.1）。
    /// 次の回を始めたときと、OFF を保存できたとき・記録を消せたとき（タスク14.5）に消す。記録には残さない（アプリを閉じると消える）
    @Published private(set) var lastScan: SkyScanProgress?

    /// 写真アプリでの専用アルバムの今の名前（要件8.13・タスク14.4）。作った直後は nil（まだ読んでいない）。
    /// 比べてアルバムを読めたとき・作り直したとき・確定で決めたときに入れ、消えたと分かったとき・記録を消せたとき（タスク14.5）に
    /// nil にする。ほかでは変えない
    @Published private(set) var albumTitle: String?

    /// 最後の確定でアルバムに入っている写真の数（タスク15.7・要件8.20。最初の画面が結果の文を出すため）。
    /// 渡した確定の分け方（SkyApplyVerdict.of）が成功のときだけ、表示を今に合わせる前に入れる（最初の画面に件数と結果がそろって届く）。
    /// 次の確定の始め・スキャンを始めたとき・OFF を保存できたとき・記録を消せたときに消す。タスク15.8 で、アルバムが消えたと分かったとき
    /// （開いたときの比較・外す・確定の途中で、消えた覚えを立てた回）と、作り直して新しいアルバムを作ったときも消すようにした
    /// （案で利用者が承認した）。タスク15.8 の後の画面の直しで、入れた写真が減ったとき（アプリで外せた・開いたときの比較で、
    /// 写真アプリで外した・消したと分かって書けた）も消すようにした。記録には残さない（アプリを閉じると消える＝最後の回と同じ置き方）
    @Published private(set) var lastApplied: Int?

    /// 自動追加の今の設定（トグルの向き・要件11.1・タスク21.3）。作った直後は false（まだ何も読んでいない）。
    /// 状態の行を読めたとき・設定を保存できたときに、state より先に入れる。記録を消せたときは false に戻す
    @Published private(set) var isAutoAddEnabled = false

    /// 初回スキャンの途中の記録があるか（要件17.20・タスク23.5。アプリを開き直した後に、最初の画面が「再開」を出すため）。
    /// 初回の前の画面にするときに件数を読み、判定済みが 1 枚以上なら true にして、state より先に入れる。
    /// 件数が読めなければ false（今までどおり「写真をスキャン」。始めれば、続きだけを判定する）
    @Published private(set) var hasUnfinishedInitialScan = false

    /// 今の回が、アプリを離れてもしばらく続くか（続ける許可がある間だけ true・要件17.15・タスク23.6）。スキャン中の画面の文を選ぶのに使う
    @Published private(set) var continuesAfterLeaving = false

    /// 許可の口（状態を読む。求めるのは説明の「続ける」からだけ）
    private let permission: any SkyLibraryPermissionProviding
    /// 端末の記録
    private let store: any SkyAlbumRecordStoring
    /// スキャン（始める・中断する・止める）
    private let scanner: SkyPhotoScanner
    /// 写真ライブラリを読む口（スキャンの範囲の写真の並びを読む・タスク14.3）
    private let reader: any SkyPhotoLibraryReading
    /// 変更履歴の口（初回スキャンの前に今の印を読む・タスク14.3）
    private let history: any SkyPhotoChangeHistoryReading
    /// 本機能の設定の値（スキャンの範囲・自動追加の条件・タスク21.3）
    private let configuration: SkyAlbumConfiguration
    /// スキャンの範囲（タスク14.3）
    private var scope: SkyScanScope {
        configuration.scanScope
    }

    /// 端末の状態（低電力モードを読むだけ・タスク14.3。温度とメモリの警告はスキャンが受ける）
    private let conditions: any SkyDeviceConditionsProviding
    /// 専用アルバムの出口（準備と作り直し・タスク14.4。組み立てる側が設定の名前で作って渡す）
    private let exit: PhotosAlbumExit
    /// 背面に回った知らせを受ける知らせの係（既定は .default。テストは自分の知らせの係を渡す・タスク14.3）
    private let notificationCenter: NotificationCenter
    /// 経過時間の時計（秒。ms_per_photo を出すため。既定は起動からの時間・タスク14.3）
    private let uptime: () -> TimeInterval
    /// 時刻の時計（比べて除外にした記録の updatedAt・タスク14.4。テストでは止まった時計に替える）
    private let now: @Sendable () -> Date
    /// 計測を送る口（既定は SkyAlbumAnalytics.log。テストは記録するだけの口を渡す）
    private let logEvent: (SkyAlbumEvent) -> Void
    /// ログの行を書く口（エラーと件数。既定は SkyAlbumAnalytics.record。テストは記録するだけの口を渡す・タスク14.5）
    private let recordError: (SkyAlbumError, Int) -> Void
    /// 最後に並べた操作（次の操作は、これが終わるのを待ってから始める）
    private var lastOperation: Task<Void, Never>?
    /// 消えたと分かったアルバムの ID（タスク14.4・メモリだけ。アプリを閉じると忘れ、次に開いたときにまた確かめる）
    private var missingAlbumID: SkyAlbumID?
    /// 作ったが、まだ sky_album_applied で「作った」と送っていないアルバムの ID（タスク14.5・メモリだけ）。
    /// 確定で作ったとき・作り直しで記録と違う ID が返ったときに入れ、その ID のアルバムへの確定を送れたら外す。
    /// アプリを閉じると忘れる（次の確定は「使い回した」になる＝限り）
    private var unannouncedCreatedAlbumID: SkyAlbumID?
    /// 今は取れない除外の写真（消した・非表示にした写真など。要件9.15・タスク18.2・メモリだけ）。件数から外すのに使う。
    /// 画面を開いたときと裏から戻ったときの読みで入れ替える。読めなかった回は前の覚えのまま。アプリを閉じると忘れ、次に開いたときに読む
    private var unreachableExclusions: Set<SkyPhotoID> = []

    /// 止める知らせの番号（世代・タスク14.3）。OFF・中断・背面で、最初の await の前に同期で進める
    private var stopGeneration = 0
    /// 最後に来た止める知らせの種類（始めた直後に世代が変わっていたとき、同じ知らせを出し直すため）
    private var lastStopRequest: StopRequest = .stop
    /// スキャンを並べてから走り終えるまで立てる印（2 回目の startScan を列に並べずに捨てる）
    private var scanInFlight = false
    /// 背面に回った知らせの受け取り（startScan・startDiffScan から走り終わりまでだけ付ける）
    private var backgroundObserver: NSObjectProtocol?
    /// 前面に戻る知らせの受け取り（背面の知らせと一緒に付けて外す・タスク23.3）
    private var foregroundObserver: NSObjectProtocol?
    /// 続ける許可を頼む口（既定は何もしない口＝背面に回ったら止まる・タスク23.3）
    private let continuing: any SkyScanContinuing
    /// 今の回の「続ける」の状態（startScan から走り終わりまで）
    private var continuation: SkyScanContinuation?
    /// 背面で続けている印。続ける許可がある回で背面に回ったときだけ立て、前面に戻るときに下ろす
    private var isContinuingInBackground = false {
        didSet {
            // 計測の「背面で判定したか」が、この印といつも同じ間だけ数えるように、ここ 1 か所で伝える（タスク23.7）
            continuation?.counter.setInBackground(isContinuingInBackground)
        }
    }
    /// 利用者の操作に譲る番号（タスク20.1 の段 3）。差分だけが見る。stopGeneration と分けるのは、並んでいる利用者のスキャンまで消さないため
    private var yieldGeneration = 0
    /// 自動追加を OFF にした番号（タスク21.3）。差分が、判定した写真を入れる前に見る。譲る番号と分けるのは、譲るときは入れてから譲るため
    private var autoAddGeneration = 0
    /// 確認の画面で「入れない」を押して、まだ書き終えていない写真と、押した回数（同じ写真を続けて押すことがあるため）
    private var droppingCounts: [SkyPhotoID: Int] = [:]
    /// まだ終わっていない差分スキャンの札（並んでいる物と走っている物）。譲らせた差分があるかと、受け取りを外す時機に使う
    private var diffTickets: [DiffTicket] = []
    /// 次の札の番号
    private var nextDiffNumber = 0
    /// 差分がスキャンを使っている間だけ立てる印（この間に譲るときだけ、スキャンに止める知らせを送る）
    private var isJudgingDiff = false
    /// 差分あての止める知らせの配達。差分は、これが終わるのを待ってから列を空ける（遅れて届くと、次に始まった利用者のスキャンを止めるため）
    private var yieldDelivery: Task<Void, Never>?

    /// 差分スキャン 1 回の札（呼ばれたときの 3 つの番号を持つ）
    private struct DiffTicket {
        let number: Int
        let stopGeneration: Int
        let yieldGeneration: Int
        let autoAddGeneration: Int
    }

    /// 止める知らせの種類（中断か、止める〔OFF・背面〕か）
    private enum StopRequest {
        case pause
        case stop
    }

    // MARK: - Init

    /// 何も読まずに作る（要件10.16。知らせの受け取りも、スキャンを始めるまで付けない）
    /// - Parameters:
    ///   - permission: 許可の口（状態を読む。求めるのは説明の「続ける」からだけ）
    ///   - store: 端末の記録
    ///   - scanner: スキャン（始める・中断する・止める）
    ///   - reader: 写真ライブラリを読む口（スキャンの範囲の写真の並び）
    ///   - history: 変更履歴の口（初回スキャンの前の今の印）
    ///   - configuration: 本機能の設定の値（使うのは、スキャンの範囲と、自動追加の条件）
    ///   - conditions: 端末の状態（低電力モードを読むだけ）
    ///   - exit: 専用アルバムの出口（組み立てる側が設定の名前で作って渡す。作るときは何も読まない）
    ///   - notificationCenter: 背面に回った知らせを受ける知らせの係（既定は .default）
    ///   - uptime: 経過時間の時計（秒。既定は起動からの時間。時刻の時計は進み方が戻ることがあるので使わない）
    ///   - now: 時刻の時計（記録を書き換える時刻。既定はクロージャで包む＝出口と同じ形）
    ///   - logEvent: 計測を送る口（既定は既存の窓口へ送る SkyAlbumAnalytics.log）
    ///   - recordError: ログの行を書く口（既定は端末のログと Crashlytics の記録の行へ渡す SkyAlbumAnalytics.record・タスク14.5）
    ///   - continuing: 続ける許可を頼む口（既定は何もしない口・タスク23.3）
    init(
        permission: any SkyLibraryPermissionProviding,
        store: any SkyAlbumRecordStoring,
        scanner: SkyPhotoScanner,
        reader: any SkyPhotoLibraryReading,
        history: any SkyPhotoChangeHistoryReading,
        configuration: SkyAlbumConfiguration,
        conditions: any SkyDeviceConditionsProviding,
        exit: PhotosAlbumExit,
        notificationCenter: NotificationCenter = .default,
        uptime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        now: @escaping @Sendable () -> Date = { Date() },
        logEvent: @escaping (SkyAlbumEvent) -> Void = { SkyAlbumAnalytics.log($0) },
        recordError: @escaping (SkyAlbumError, Int) -> Void = { SkyAlbumAnalytics.record($0, count: $1) },
        continuing: any SkyScanContinuing = SkyScanNoContinuing()
    ) {
        self.permission = permission
        self.store = store
        self.scanner = scanner
        self.reader = reader
        self.history = history
        self.configuration = configuration
        self.conditions = conditions
        self.exit = exit
        self.notificationCenter = notificationCenter
        self.uptime = uptime
        self.now = now
        self.logEvent = logEvent
        self.recordError = recordError
        self.continuing = continuing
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
    /// - 同じ値なら書かず、計測も送らない。保存できたときだけ sky_album_enabled_changed を送る。
    ///   読めない・保存できないときは storeUnavailable にし、sky_album_error とログの行を送る（タスク14.5）
    /// - OFF は世代も進める（並んでいるスキャンを始めないため・タスク14.3）。OFF を保存できたら最後の回を消す
    /// - Parameter enabled: ON にするなら true
    func setEnabled(_ enabled: Bool) async {
        var stopping: Task<Void, Never>?
        if !enabled {
            // 最初の await の前に世代を進める（並んでいるスキャンが、始める前にこれを見る・タスク14.3）
            requestStop(.stop)
            stopping = deliverStop()
        }
        await enqueue { [stopping] in
            await stopping?.value
            await self.applyEnabled(enabled)
        }
    }

    /// 自動追加を ON・OFF にする（要件11.1・11.10・タスク21.3）。すぐ戻る
    ///
    /// - OFF は、列に並ぶ前に番号を進める。走っている差分は、入れる前にこの番号を見て、確認待ちに残す
    /// - 差分スキャンには譲ってもらい、譲らせた差分があったときだけ、保存のすぐ後ろに並べ直す（refreshOnOpen と同じ形）
    /// - 列の中では状態の行を読み直し、isAutoAddEnabled だけを差し替えて書く。本機能が OFF か同じ値なら書かない
    /// - 計測は送らない（要件15 の表に無い）。読めない・保存できないときは storeUnavailable にし、sky_album_error を送る
    /// - もう自動で入れた写真は、OFF にしても外さない
    /// - Parameter enabled: ON にするなら true
    /// - Returns: 並べた保存の Task（本番は待たなくてよい）。並べ直した差分は待たない
    @discardableResult
    func setAutoAddEnabled(_ enabled: Bool) -> Task<Void, Never> {
        if !enabled {
            // 差分は「入れてから譲る」ので、印を先に立てないと、OFF を押した直後に入ってしまう
            autoAddGeneration += 1
        }
        let resumesDiff = yieldDiff()
        let saving = schedule {
            await self.applyAutoAddEnabled(enabled)
        }
        if resumesDiff {
            startDiffScan()
        }
        return saving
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

    // MARK: - スキャン（タスク14.3）

    /// スキャンを始める（要件5.1・5.2・5.11・5.15・10.2・10.3）。すぐ戻る
    ///
    /// - もう始めている（並べてから走り終えるまで）なら、何もせず、すぐ終わる Task を返す（2 回目を列に並べない）
    /// - 今の世代を写し、背面に回った知らせの受け取りを付け、スキャン全体を列の 1 つの操作として並べる
    /// - 列の中では、状態の行を読み、OFF・全写真でない・種類が合わない（初回は初回スキャンの前だけ、新しい写真と再スキャンは
    ///   済んだ後だけ、差分は段階1 では始めない）なら始めずに表示を今に合わせる。初回で変更履歴の印が無いときだけ、
    ///   写真の並びを読む前に今の印を書く。写真の並びと記録を読み、規則で対象を決めてスキャンを始め、進み具合を表示に写す。
    ///   初回が回し終えたら、初回スキャン済みを書く
    /// - 止める知らせ（OFF・中断・背面）が始める前に来ていたら始めない（表示は今に合わせる・計測は送らない）
    /// - 列に並べる前に、アプリを離れても続ける許可を頼む。返事は待たない（要件17.1・17.2・タスク23.3）
    /// - Parameter kind: スキャンの種類（再開は、止まった回と同じ種類で呼び直す）
    /// - Returns: 列の操作を待つだけの別の Task（本番は待たない。テストはこれで終わりを待つ）。
    ///   取り消しても、スキャンは止まらない（画面を離れても続ける・要件5.11。中断は pauseScan で）
    @discardableResult
    func startScan(_ kind: SkyScanKind) -> Task<Void, Never> {
        guard !scanInFlight else {
            return Task {}
        }
        yieldDiff()
        scanInFlight = true
        let generation = stopGeneration
        observeBackground()
        let continuation = SkyScanContinuation()
        self.continuation = continuation
        requestContinuing(continuation, generation: generation)
        let operation = schedule {
            await self.performScan(kind, generation: generation, continuation: continuation)
        }
        // 列の操作の Task をそのまま返すと、取り消しで進み具合の流れが手放され、スキャンが止まる。待つだけの Task で包む
        return Task {
            await operation.value
        }
    }

    /// 利用者の中断（要件5.6）。世代を進めてからスキャンに中断を届けて返る（列に並ばない・OFF の止め方と同じ形）
    ///
    /// 走っていなければ何もしない（並んでいるスキャンは世代を見て始めない）
    func pauseScan() async {
        requestStop(.pause)
        await scanner.pause()
    }

    /// 背面に回った（D11）。世代を進め、スキャンに止める知らせを届ける Task を返す（列に並ばない）
    ///
    /// 続ける許可がある回だけは止めない（要件17.3・タスク23.3）。背面で続けている印を立て、後ろに並んだ差分は始めさせない（要件17.5）。
    /// OS の「背面に回った」の知らせを受けたときに、係が自分で呼ぶ（受け取りはスキャンの間だけ付ける・利用者の決定）。
    /// 前面に戻っても、止まったスキャンは自動で続けない（利用者の決定。初回スキャンの後の残りは、戻った後の差分スキャンが判定する）
    /// - Returns: 止める知らせを届ける Task（本番は捨てる。テストはこれで届いたのを待つ）
    @discardableResult
    func handleEnteredBackground() -> Task<Void, Never> {
        if continuation?.isGranted == true {
            isContinuingInBackground = true
            yieldDiff()
            return Task {}
        }
        requestStop(.stop)
        let scanner = scanner
        return Task {
            await scanner.stop()
        }
    }

    /// 前面に戻る。背面で続けている印を下ろす（止まった判定は、ここでは始め直さない）
    private func handleWillEnterForeground() {
        isContinuingInBackground = false
        // 背面にいる間に走り終えていたら、印のために残しておいた受け取りをここで外す
        stopObservingBackgroundIfIdle()
    }

    /// スキャンの前に低電力モードの知らせを出すか（要件12.5。初回と再スキャンの前だけ。出すのは画面）
    /// - Parameter kind: これから始めるスキャンの種類
    /// - Returns: 低電力モードで、初回か再スキャンなら true
    func needsLowPowerNotice(before kind: SkyScanKind) -> Bool {
        guard conditions.isLowPowerMode else {
            return false
        }
        switch kind {
        case .initial, .rescan:
            return true
        case .newPhotos, .diff:
            return false
        }
    }

    // MARK: - 画面を開いたときと、アルバムが消えたとき（タスク14.4）

    /// 本機能の画面を開いたときに 1 回呼ぶ（要件9.6・9.7・9.9・9.13・9.14・8.8・8.13）。すぐ戻る
    ///
    /// - 比べる操作を列に並べ、並べた Task を返す（走っているスキャンの後ろに並ぶ。画面は待って表示を止めない）
    /// - 置き場が無い（本機能を使ったことのない端末）なら、置き場を開かず off にする（何も読まず、何も送らない・
    ///   タスク15.1 の問7 で利用者が決めた。復帰と同じ決め方）
    /// - 列の中では状態の行を読み、ON・全写真・初回スキャン済み・記録にアルバムの ID がある、のどれかが欠けたら比べず、
    ///   表示を今に合わせる（出口の準備も呼ばない＝ID が無いときに名前で探さない）。読めなければ storeUnavailable（計測は送らない）。
    ///   欠けたのが ID だけなら、件数のために除外だけを読んで、取れない除外を覚える（9.15・タスク18.2）
    /// - 出口の準備（prepare）の結果を写す：記録と同じ ID のアルバムが読めた → 比べる／見つからない → 比べず、その ID を覚えて
    ///   albumMissing（新しいアルバムは作らない・8.9。sky_album_error は送らない。ID が無い回と同じく、取れない除外だけを覚える）／
    ///   許可の不足 → 比べず、消えたにしない（4.14）／
    ///   ほかのエラー → storeUnavailable（計測は送らない）
    /// - 読めたら、消えた覚えを外して名前を写し、記録を全部読む。追加済みと除外を合わせて 1 回で今もある写真を読み、
    ///   読めなければ比べず書かない（空を渡さない）
    /// - 規則（reconcile）で新しい除外と消えた追加済みを出し、1 回の保存で書く。取れない除外（今もある写真にも、読んだアルバムにも
    ///   無い除外）は取り除かずに覚え、件数にだけ出さない。また取れた除外は、消えたと分かった時刻を外す（9.15・タスク18.2）。
    ///   保存できて新しい除外が 1 枚以上なら sky_album_removed（source=photos_app）を送る。
    ///   保存できて新しい除外か消えた追加済みが 1 枚以上なら、確定の結果の覚え（lastApplied）も消す（時刻を外しただけなら残す）。
    ///   保存に失敗したら storeUnavailable にし、sky_album_error を送る
    /// - 差分スキャンには譲ってもらい、譲らせた差分があったときだけ、比べる操作のすぐ後ろに並べ直す（タスク20.1 の段 3）
    /// - Returns: 並べた比べる操作の Task（本番は待たない。テストはこれで終わりを待つ）。並べ直した差分は待たない
    ///   （待たせると、判定の間ずっと最初の画面のボタンが出ないため）
    /// - 列の番が来たときに背面で続けていれば、比べずに終わる（要件17.5・タスク23.4。次に戻った後の差分スキャンが比べる）
    @discardableResult
    func refreshOnOpen() -> Task<Void, Never> {
        let resumesDiff = yieldDiff()
        let comparison = schedule {
            // 表示は、前に流れた操作が今に合わせてある
            guard !self.isContinuingInBackground else {
                return
            }
            _ = await self.compareOnOpen()
        }
        if resumesDiff {
            startDiffScan()
        }
        return comparison
    }

    // MARK: - 差分スキャン（タスク20.1）

    /// 差分スキャンを列に並べる（要件9.6・10.1・10.9・10.12・6.5）。すぐ戻る。アプリの起動と復帰では、SkyAlbumDiffTrigger が呼ぶ
    ///
    /// - 重ねて呼ばれても捨てずに並べる（前の回が背面で止まった後の復帰を落とさないため）。表示を scanning にせず、最後の回と確定の結果の覚えも変えない
    /// - 呼んだときの世代を写し、await のたびに見る。止める知らせ（OFF・中断・背面）が来ていたら、そこから先は書かない
    /// - 置き場が無い端末では、置き場を開かず off にする
    /// - 列の中では、まず画面を開いたときと同じ比較をする。比較が続けてよいと返し、低電力でも高温でもないときだけ、差分へ進む
    /// - 計画を保存した後、続けて判定する（空と保留は確認待ちに置く・要件10.3・10.4）。自動追加が ON なら、この回で判定した
    ///   高信頼度の空だけを、続けてアルバムへ加える（要件11.3・タスク21.3）
    /// - 利用者の操作が来たら譲る：並んでいれば始めず、判定中なら止めて、判定できた分を自動で加えてから列を空ける。残りは次の回に出る。
    ///   並べ直すのは refreshOnOpen と overviewDetails と setAutoAddEnabled だけ（ほかは次の復帰）
    /// - 呼んでから終わるまで、背面に回った知らせを受け取る（D11）
    /// - Returns: 列の操作を待つだけの別の Task（本番は待たない。テストはこれで終わりを待つ）。取り消しても差分は止まらない（startScan と同じ）
    @discardableResult
    func startDiffScan() -> Task<Void, Never> {
        let ticket = DiffTicket(
            number: nextDiffNumber, stopGeneration: stopGeneration, yieldGeneration: yieldGeneration,
            autoAddGeneration: autoAddGeneration
        )
        nextDiffNumber += 1
        diffTickets.append(ticket)
        observeBackground()
        let operation = schedule {
            await self.runDiffScan(ticket)
            self.diffTickets.removeAll { $0.number == ticket.number }
            self.stopObservingBackgroundIfIdle()
        }
        return Task {
            await operation.value
        }
    }

    /// 消えた専用アルバムを作り直す（利用者が作り直しを確定したとき・要件8.9・8.10・8.11・8.22）。列に並べて、終わるまで待つ
    ///
    /// - 状態の行を読み、読めなければ作らず、storeUnavailable にして sky_album_error を送る
    /// - OFF なら作らず、表示を今に合わせる。全写真の許可でなければ作らず、表示を今に合わせる
    ///   （始める前から無い許可なので計測は送らない。スキャンと同じ分け方）
    /// - 出口の作り直し（recreate）を呼ぶ。作れた・もうあった：名前を写し、表示を今に合わせる（戻した写真は確認待ちに出る。
    ///   比べるのは次に開いたとき）。覚えた ID のアルバムが返ったときだけ、消えた覚えを外す（新しい ID は決め方が状態の行の ID と比べて外す）。
    ///   記録と違う ID が返った（作った）ときは、まだ送っていない作った ID として覚え、次に送れた確定の
    ///   sky_album_applied を「作った」にする（タスク14.5）。確定の結果の覚え（lastApplied）も消す（タスク15.8）
    /// - 失敗の写し：記録に ID が無い（準備を読み直す合図）→ 表示を今に合わせ、送らない／途中の許可の不足・作る口の失敗 →
    ///   表示を今に合わせ、sky_album_error を送る／取り消し → 表示を今に合わせ、送らない／ほか（記録の失敗など） →
    ///   storeUnavailable にし、sky_album_error を送る
    /// - Returns: 画面が失敗を出すためのエラー（nil＝作れた・もうあった・OFF で何もしなかった。OFF のときは作り直しのボタンが無い前提）
    func recreateAlbum() async -> SkyAlbumError? {
        yieldDiff()
        return await enqueueReturning {
            await self.recreateInQueue()
        }
    }

    // MARK: - 追加の確定（タスク14.5）

    /// 確認の画面で追加を確定した（要件7.5・7.9・8.1・8.6・8.16〜8.19・15）。列に並べて、終わるまで待つ
    ///
    /// - スキャン中（並べてから走り終えるまで）は、列に並べずにすぐ notApplied(nil) を返す（何も読まない・書かない・送らない。
    ///   温度の一時停止で終わらないスキャンの後ろで待たせないため。画面はスキャン中に確定のボタンを出さない前提）
    /// - 列の中では状態の行を読む。読めなければ storeUnavailable にして送る。OFF・全写真でないなら渡さない
    ///   （始める前から無い許可なので送らない。作り直しと同じ分け方）
    /// - スキャンの範囲の写真の並び（新しい順）を読んでから記録を全部読み、記録をその並びで引き直す（確認の画面と同じ写真・並び＝
    ///   タスク15.7。非表示にした・消した写真の記録は落ち、加えも除外もしない＝記録は今のまま）。並びが読めない（途中で許可が下がった）
    ///   ときは、表示を今に合わせて送る（計画の前なのでログの行は 0 件）
    /// - 引き直した記録に、引数の選択を確認の候補（関係なし・判定が空か保留）の記録だけ重ね、
    ///   変わった記録だけを先に 1 回で書く（渡せなかった写真の選択を残し、やり直せるようにする・要件8.18）。
    ///   候補でない写真・引き直しで落ちた写真の選択は捨てる
    /// - 重ねた記録の並び（新しい順）で計画（applyPlan）を作る。加える写真も除外も無ければ何もしない。
    ///   加える写真が無ければ（外した空だけ）、アルバムを読まず作らず、除外だけを書く（sky_album_applied は送らない・問5）
    /// - 加える写真があれば、出口の準備の結果で専用アルバムを決め（使う・作る・同じ名前なら選ばせる・消えていたら止める）、渡す
    /// - 失敗の無い回だけ sky_album_applied を送る（問6。added_count は今回加わった写真で、もう入っていた写真は数えない）。
    ///   album は、作ったがまだ送っていないアルバムなら「作った」、ほかは「使い回した」
    /// - 失敗した回は sky_album_error とログの行を送る。記録の失敗だけを storeUnavailable にする
    ///   （写真ライブラリの側の失敗は記録が無事なので、表示を今に合わせる）
    /// - 列の中のはじめに前の確定の結果の覚え（lastApplied）を消し、渡した回の分け方（SkyApplyVerdict.of）が成功なら、
    ///   表示を今に合わせる前に、アルバムに入っている写真の数を覚える（タスク15.7）
    /// - Parameters:
    ///   - choices: 確認の画面の選択（写真ごと）。候補でない写真の選択は捨てる
    ///   - shown: 確認の画面に出していた写真（空と保留の全部）。ここに無い写真は、加えも除外もせず、選択も書かず、数えない
    ///     （画面を開いている間に差分スキャンが空と判定した写真を、見せないまま加えないため・要件10.3・タスク20.1）
    ///   - shownAsHold: そのうち、保留の区画に出していた写真。画面を開いている間に空へ変わっていても保留として扱い、
    ///     採ったときだけ加える（要件7.5。画面では「入れる」を押していないので、入らないように見えているため）
    ///   - albumChoice: 同じ名前のアルバムから選んだ結果（needsAlbumChoice を受けて呼び直すときだけ渡す。
    ///     記録にアルバムの ID があるときは見ない）
    /// - Returns: 確定の結果
    func apply(
        _ choices: [SkyPhotoID: SkyReviewChoice], shown: Set<SkyPhotoID>, shownAsHold: Set<SkyPhotoID>,
        albumChoice: SkyAlbumChoice?
    ) async -> SkyApplyOutcome {
        guard !scanInFlight else {
            return .notApplied(nil)
        }
        yieldDiff()
        return await enqueueReturning {
            await self.applyInQueue(choices, shown: shown, shownAsHold: shownAsHold, albumChoice: albumChoice)
        }
    }

    // MARK: - 外す・除外の取り消し・記録の消去（タスク14.5 の後半）

    /// 追加済みの写真を、本機能の画面から専用アルバムの外へ出す（要件9.2・9.3）。列に並べて、終わるまで待つ
    ///
    /// - スキャン中（並べてから走り終えるまで）は、列に並べずにすぐ nil を返す（確定と同じ。画面はスキャン中にボタンを出さない前提）
    /// - 列の中では状態の行を読む。読めなければ storeUnavailable にして送る（ログの行は 0 件）。OFF なら何もしない。
    ///   全写真でないなら外さない（始める前から無い許可なので送らない）
    /// - 出口の外す口（removeFromAlbum）を呼ぶ。外して記録に書けたら sky_album_removed（count=1・source=in_app）を送り、
    ///   確定の結果の覚え（lastApplied）を消す。追加済みでなかったら何もしない
    /// - 失敗は確定と同じ写し方（記録の失敗は storeUnavailable にして送る／記録のアルバムが消えた → 覚えて albumMissing にして送る／
    ///   写真ライブラリの側の失敗 → 表示を今に合わせて送る／取り消し → 送らない）。ログの行の件数は 1（その写真）
    /// - Parameter id: 外す写真
    /// - Returns: 画面が失敗を出すためのエラー（nil＝外した・何もしなかった）
    func removeFromAlbum(_ id: SkyPhotoID) async -> SkyAlbumError? {
        guard !scanInFlight else {
            return nil
        }
        yieldDiff()
        return await enqueueReturning {
            await self.removeInQueue(id)
        }
    }

    /// 除外を取り消し、その写真を確認待ちの候補に戻す（要件9.12・R10）。列に並べて、終わるまで待つ
    ///
    /// - スキャン中は、列に並べずにすぐ nil を返す
    /// - 列の中では状態の行を読む。読めなければ storeUnavailable にして送る（ログの行は 0 件）。OFF なら何もしない。
    ///   許可は見ない（記録だけの操作のため）
    /// - その写真の記録を読み、除外なら判定によらず戻して 1 回で書く（14.5 の案の問3 で利用者が決めた。取り消しの前に一言は
    ///   出さない＝タスク15.8 の問2 で利用者が決めた）。非該当に判定し直された除外は、保留の候補として戻る（規則の restore・
    ///   2026-12-08 の 15.5 の問2 で利用者が決めた）。未処理の除外は、次に判定できるまで、どの一覧にも出ない。
    ///   除外でない・記録が無いなら何もしない
    /// - 読めない・書けないときは storeUnavailable にして送る（ログの行は 1 件）。計測のイベントは無い（計測の表に無い）
    /// - Parameter id: 取り消す写真
    /// - Returns: 画面が失敗を出すためのエラー（nil＝戻した・何もしなかった）
    func restoreExclusion(_ id: SkyPhotoID) async -> SkyAlbumError? {
        guard !scanInFlight else {
            return nil
        }
        yieldDiff()
        return await enqueueReturning {
            await self.restoreInQueue(id)
        }
    }

    /// 記録・専用アルバムの ID・変更履歴の印を消す（要件3.8・3.9。退会のときもタスク14.6 から呼ぶ）。列に並べて、終わるまで待つ
    ///
    /// - OFF と同じく、列に並ぶ前に世代を進めてスキャンを止める（温度の一時停止で終わらないスキャンの後ろで待たないため）
    /// - 列の中では、置き場が無ければ開かずに、覚え（名前・最後の回・消えた覚え・まだ送っていない作った ID）を消して off にする
    /// - 置き場があれば、状態の行を読み、読めたら件数も読む（読めない記録かを知るためだけ。読めなくても止めない＝P9 の逃げ道）。
    ///   件数も読むのは、状態の行は読めるが 1 行だけ戻せない記録を見分けるため（画面はその記録で件数の読みから storeUnavailable になる）
    /// - 消せなければ storeUnavailable にして送る（ログの行は 0 件）
    /// - 消せたら、覚えを全部消し、読まずに off にする（読むと置き場ができる。消去の後は OFF に戻す＝14.5 の案の問2 で利用者が決めた）。
    ///   状態の行か件数が読めない記録だったら、sky_album_error（store_unreadable）を 1 回送る（問4 で利用者が決めた）。
    ///   sky_album_enabled_changed は送らない（利用者が切り替えたのではない）
    /// - ON・OFF も許可も見ない（OFF の間・退会のときも消す）。専用アルバムと写真ライブラリの写真には触れない（要件3.9）
    /// - Returns: 画面が失敗を出すためのエラー（nil＝消した・置き場が無かった）
    func eraseRecords() async -> SkyAlbumError? {
        // 最初の await の前に世代を進める（並んでいるスキャンが、始める前にこれを見る）
        requestStop(.stop)
        let stopping = deliverStop()
        return await enqueueReturning {
            await stopping.value
            return await self.eraseInQueue()
        }
    }

    // MARK: - 候補の確認（タスク15.6）

    /// 候補の確認の画面に出す写真を読む（要件7.1・7.8）。列に並べて、終わるまで待つ
    ///
    /// - スキャン中（並べてから走り終えるまで）は、列に並べずにすぐ notRead(nil) を返す（確定と同じ。画面はスキャン中に入口を出さない前提）
    /// - 列の中では状態の行を読む。読めなければ storeUnavailable にして notRead(そのエラー)（受け身の読みなので送らない・14.5 の決まり）。
    ///   OFF なら notRead(nil)、全写真でなければ notRead(許可の不足)（写真の並びを読まない。どちらも表示を今に合わせ、送らない）
    /// - スキャンの範囲の写真の並び（scanTargets・新しい順）を読んでから、記録の全部を読む（スキャンと同じ順）。並びが読めなければ
    ///   表示を今に合わせて notRead(そのエラー)、記録が読めなければ storeUnavailable にして notRead(そのエラー)（どちらも送らない）
    /// - 記録を写真の並びで引き直し（ライブラリに無い記録は落ちる＝消した・非表示にした写真を出さない）、規則の reviewList で
    ///   空と保留に分けて、それぞれの今の選択と返す（2026-12-06 の問2 で利用者が決めた）。表示を今に合わせる。何も書かない
    /// - Returns: 読んだ結果
    func reviewCandidates() async -> SkyReviewReadOutcome {
        guard !scanInFlight else {
            return .notRead(nil)
        }
        yieldDiff()
        return await enqueueReturning {
            await self.readReviewInQueue()
        }
    }

    /// 確認の画面で選んだ 1 枚の選択を記録に書く（要件7.2〜7.4・7.8）。列に並べて、終わるまで待つ
    ///
    /// - スキャン中は、列に並べずにすぐ skipped を返す（画面はスキャン中に入口を出さない前提）
    /// - 列の中では状態の行を読む。読めなければ storeUnavailable にして送る（ログの行は 0 件）。OFF なら何もしない。
    ///   許可は見ない（記録だけの操作のため。除外の取り消しと同じ）
    /// - その写真の記録だけを読み（記録の全部を読まない）、記録が無い・確認の候補（関係なし・判定が空か保留）でないなら何もしない。
    ///   候補なら、確定と同じ書き方（saveChoices）で、変わったときだけ時刻つきで 1 回で書く（2026-12-06 の問1 で利用者が決めた＝押すたびに書く）
    /// - 読めない・書けないときは storeUnavailable にして送る（ログの行は 1 件）。計測のイベントは無い（計測の表に無い）
    /// - Parameters:
    ///   - choice: 書く選択（未決・外した・採った）
    ///   - id: 選んだ写真
    /// - Returns: 書いた結果（何もしなかった・書けなかったときは、画面が記録の値に戻す）
    func recordReviewChoice(_ choice: SkyReviewChoice, for id: SkyPhotoID) async -> SkyReviewChoiceOutcome {
        guard !scanInFlight else {
            return .skipped
        }
        yieldDiff()
        return await enqueueReturning {
            await self.recordChoiceInQueue(choice, for: id)
        }
    }

    /// 確認の画面で「入れない」を押した（書き終わる前に、押したその場で呼ぶ・要件7.2・11.3）
    ///
    /// 差分スキャンは「判定できた分を自動で加えてから譲る」ので、書き込みを待つだけだと、外した写真が先に入ることがある。
    /// 書き終わるまで、その写真を自動追加から外す。呼んだら、書き終わりに必ず endDropping を呼ぶ
    /// - Parameter id: 外した写真
    func beginDropping(_ id: SkyPhotoID) {
        droppingCounts[id, default: 0] += 1
    }

    /// 「入れない」を書き終えた（書けなかった・何もしなかったときも呼ぶ）
    /// - Parameter id: 外した写真
    func endDropping(_ id: SkyPhotoID) {
        guard let count = droppingCounts[id] else {
            return
        }
        droppingCounts[id] = count > 1 ? count - 1 : nil
    }

    /// 確認の画面の縮小画像を取り出す（要件7.1・7.11）。列に並べない（記録に触れないので、スキャンや書き込みの後ろで待たせない）
    ///
    /// 写真ライブラリを読む口の thumbnail をそのまま呼ぶ（通信しない・メモリの上だけ。取り出せない・全写真でなければ nil）
    /// - Parameters:
    ///   - id: 写真
    ///   - pixelSize: 欲しい大きさ（ピクセル）
    /// - Returns: 縮小画像（取り出せなければ nil）
    func thumbnail(for id: SkyPhotoID, pixelSize: CGSize) async -> UIImage? {
        await reader.thumbnail(for: id, pixelSize: pixelSize)
    }

    // MARK: - 追加済みと除外の一覧（タスク15.8）

    /// 追加済みと除外の一覧の画面に出す写真を読む（要件9.1・9.11）。列に並べて、終わるまで待つ
    ///
    /// - 読み方は候補を読む口（reviewCandidates）と同じ（案で利用者が承認した）。スキャン中（並べてから走り終えるまで）は、
    ///   列に並べずにすぐ notRead(nil) を返す（画面はスキャン中に入口を出さない前提）
    /// - 列の中では状態の行を読む。読めなければ storeUnavailable にして notRead(そのエラー)。OFF なら notRead(nil)、
    ///   全写真でなければ notRead(許可の不足)（写真の並びを読まない。どちらも表示を今に合わせる）
    /// - スキャンの範囲の写真の並び（scanTargets・新しい順）を読んでから、記録の全部を読む。並びが読めなければ表示を今に合わせて
    ///   notRead(そのエラー)、記録が読めなければ storeUnavailable にして notRead(そのエラー)
    /// - 記録を写真の並びで引き直し（ライブラリに無い記録は落ちる＝消した・非表示にした写真を出さない）、関係で追加済み（手でも自動でも）と
    ///   除外に分けて返す。表示を今に合わせる
    /// - 受け身の読みなので、何も書かず、読めなくても送らない（14.5 の決まり）
    /// - Returns: 読んだ結果
    func manageLists() async -> SkyManageReadOutcome {
        guard !scanInFlight else {
            return .notRead(nil)
        }
        yieldDiff()
        return await enqueueReturning {
            await self.readManageInQueue()
        }
    }

    // MARK: - 件数の画面の添え物（タスク15.5）

    /// 件数の画面の添え物（記録の大きさと、ほかの版で判定した写真があるか）を読む（要件10.7・12.9）。列に並べて、終わるまで待つ
    ///
    /// - スキャン中も断らずに列に並べる（一覧を読む口と違う所）。係は状態を件数に替えてから「始めている」の印を下ろすので、
    ///   印で断ると、スキャンの直後の読みが空振りするため
    /// - 置き場が無ければ開かずに nil。状態の行が読めない・OFF・全写真でない・初回スキャンの前も nil（判定を組まない・
    ///   写真の並びを読まない）。アルバムの ID は見ない（まだ 1 回も確定していない人にも、版の知らせを出すため）
    /// - 記録の大きさを読んでから、判定の版を聞く。まだ組んでいなければ、ここで組む（スキャンの上・主スレッドの外）。
    ///   「判定は初めてのスキャンまで組まない」（タスク15.1）を、初回スキャン済みの端末で本機能の画面を開いたときだけ緩める
    ///   （2026-12-08 の 15.5 の問1 で利用者が決めた）
    /// - 記録の全部を読み、ほかの版の記録が 1 件も無ければ、写真の並びを読まずに終える（ふだんはここで終わる）。
    ///   あるときだけ写真の並びを読み、スキャンの範囲にある写真で決める（規則の hasOtherVersion）
    /// - 判定を組めない・記録や写真の並びが読めないときは「ほかの版なし」にし、大きさだけを返す
    /// - 受け身の読みなので、何も書かず、読めなくても送らない。状態も最後の回も変えない（件数の画面が呼ぶ口なので、
    ///   状態を流すと、画面がまた読む）
    /// - 差分スキャンには譲ってもらい、譲らせた差分があったときだけ、この読みのすぐ後ろに並べ直す（件数の画面は、これが返るまで
    ///   ボタンを出さないため。タスク20.1 の段 3・2026-12-25 に利用者が承認した）
    /// - Returns: 添え物（読まなかったときは nil）
    func overviewDetails() async -> SkyOverviewDetails? {
        let resumesDiff = yieldDiff()
        let details = scheduleReturning {
            await self.readDetailsInQueue()
        }
        // 待つ前に並べ直す（待った後だと、間に来た操作と順が入れ替わる）
        if resumesDiff {
            startDiffScan()
        }
        return await details.value
    }

    // MARK: - Private Methods

    /// 画面を開いたときの本体（列の中で呼ぶ）。差分スキャンも、始めにこれを呼ぶ（タスク20.1）
    /// - Returns: 差分スキャンへ続けてよいときだけ、読んだ状態の行（比べた・記録に ID が無い・アルバムが消えた）。
    ///   続けないとき（置き場なし・OFF・全写真でない・初回の前・読めない・書けない・許可の不足）は nil。
    ///   表示（state）からは見分けられないので、値で返す
    private func compareOnOpen() async -> SkyAlbumStoreState? {
        // 使ったことのない端末では開かない（読むだけでも置き場ができるため。説明を見ただけの端末に置き場を作らない・
        // タスク15.1 の問7 で利用者が決めた。復帰の確かめ直しと同じ決め方）
        guard await store.storeExists() else {
            state = .off
            return nil
        }
        let stored: SkyAlbumStoreState
        switch await readState() {
        case let .success(value):
            stored = value
        case let .failure(error):
            // 読めない記録では比べない（P9）。読み直しと同じく計測は送らない
            state = .storeUnavailable(error)
            return nil
        }
        // ON・全写真・初回スキャン済み・記録に ID があるときだけ比べる（ID が無いときに準備を呼ぶと、開くたびに名前で探すため）
        guard stored.settings.isEnabled, permission.currentStatus() == .authorized, stored.initialScanCompleted else {
            await refresh(stored: .success(stored))
            return nil
        }
        guard let recordedID = stored.albumID else {
            // 比べないが、件数を出すので、取れない除外だけを調べる（タスク18.2）
            await rememberUnreachableExclusions()
            await refresh(stored: .success(stored))
            return stored
        }
        let snapshot: SkyAlbumSnapshot
        switch await exit.prepare() {
        case let .ready(found) where found.id == recordedID:
            snapshot = found
        case .missing:
            // 消えた（8.8・9.14）：比べず、ID を覚えて albumMissing にする。作るのは利用者が作り直しを確定したときだけ（8.9）。
            // sky_album_error は送らない（消えたことは、追加の失敗で数える・利用者の決定）
            missingAlbumID = recordedID
            albumTitle = nil
            // 確定の結果の覚えも消す（タスク15.8。消えたアルバムに「N枚入れました」を残さない。表示を今に合わせる前に消す）
            lastApplied = nil
            // 比べないが、件数を出すので、取れない除外だけを調べる（タスク18.2）
            await rememberUnreachableExclusions()
            await refresh(stored: .success(stored))
            return stored
        case let .unavailable(error):
            if case .permissionInsufficient = error {
                // 許可が足りずに読めないのは「消えた」ではない（4.14・9.13）。比べず、表示を今の許可に合わせる
                await refresh(stored: .success(stored))
            } else {
                // 出口の中の記録の読みの失敗など。読み直しと同じく計測は送らない
                state = .storeUnavailable(error)
            }
            return nil
        case .ready, .needsCreation, .conflict:
            // 記録と違う ID のアルバム・ID が無いときの結果：比べない（記録に ID があるときだけ準備を呼ぶので、来ない見込み）
            await refresh(stored: .success(stored))
            return nil
        }
        // 読めた時点で覚えを外し、名前を写す（後の読みや保存が失敗しても、アルバムがあるのに「消えた」へ戻さないため）
        missingAlbumID = nil
        albumTitle = snapshot.title
        // 比較は状態の行を書かないので、読んだ行のまま返す
        return await compare(snapshot, stored: stored) ? stored : nil
    }

    /// 比べない回（アルバムが消えた・記録に ID が無い）に、除外だけを読んで、取れない除外を覚える（列の中で呼ぶ・9.15・タスク18.2）
    ///
    /// 書かず、送らない。記録か写真ライブラリが読めなければ、前の覚えのまま（読めないことの表示は、後の件数の読みと許可の確かめに任せる）
    private func rememberUnreachableExclusions() async {
        do {
            let excluded = try await Set(store.records(.all).filter { $0.membership == .excluded }.map(\.id))
            guard !excluded.isEmpty else {
                unreachableExclusions = []
                return
            }
            unreachableExclusions = try await excluded.subtracting(reader.existingIDs(among: excluded))
        } catch {
            // 読めなければ前の覚えのまま（空にすると、取れない除外が件数に戻るため）
        }
    }

    /// 読めたアルバムと記録を比べ、書き換えと取り除きを 1 回の保存で書く（列の中で呼ぶ）
    /// - Parameters:
    ///   - snapshot: 記録と同じ ID で読めた専用アルバム
    ///   - stored: 列の中で読んだ状態の行（表示を合わせるのに使う）
    /// - Returns: 比べ終えたら true（書く物や比べる写真が無かった回も）。読めない・書けないときは false（タスク20.1）
    private func compare(_ snapshot: SkyAlbumSnapshot, stored: SkyAlbumStoreState) async -> Bool {
        let records: [SkyPhotoRecord]
        do {
            records = try await store.records(.all)
        } catch {
            // 読めない記録では比べず、書かない（P9）。計測は送らない
            state = .storeUnavailable(Self.featureError(error, otherwise: .storeUnreadable))
            return false
        }
        var added: Set<SkyPhotoID> = []
        var excluded: Set<SkyPhotoID> = []
        for record in records {
            switch record.membership {
            case .added:
                added.insert(record.id)
            case .excluded:
                excluded.insert(record.id)
            case .none:
                break
            }
        }
        // 追加済みも除外も無ければ、比べる写真が無いので今もある写真を読まない
        let watched = added.union(excluded)
        guard !watched.isEmpty else {
            unreachableExclusions = []
            await refresh(stored: .success(stored))
            return true
        }
        let existing: Set<SkyPhotoID>
        do {
            // 追加済みと除外を合わせて 1 回で読む（追加済みを入れ忘れると外した写真が消えた写真に、
            // 除外を入れ忘れると生きている除外が取れない除外に見えるため）
            existing = try await reader.existingIDs(among: watched)
        } catch {
            // 投げたら比べず、書かない（空の集合を渡すと全部消えたに見える）。取れない除外の覚えも前のまま。表示は今の許可に合わせる
            await refresh(stored: .success(stored))
            return false
        }
        // 新しい除外（写真アプリで外した・9.7）と、消えた追加済み（9.9）は規則で出す
        let result = SkyAlbumRules.reconcile(added: added, album: .present(snapshot), existing: existing)
        // 取れない除外（9.15・タスク18.2）：今もある写真にも、読んだアルバムにも無い除外（アルバムにある写真は取れると見る。規則の R4 と同じ考え）。
        // 記録に残し（また取れたときに、除外のまま戻すため）、件数にだけ出さない
        unreachableExclusions = excluded.subtracting(existing).subtracting(snapshot.memberIDs)
        let removals = result.vanished
        // 新しい除外は、関係と時刻だけを書き換える（選択・判定・版・印は残す。追加を確定したときの除外と同じ）
        let date = now()
        let upserts: [SkyPhotoRecord] = records.compactMap { record in
            var changed = record
            if result.newlyExcluded.contains(record.id) {
                changed.membership = .excluded
            } else {
                // また取れた除外は、消えたと分かった時刻だけを外す（残すと、次に消えたときに 30 日を前の時刻から数えるため）
                guard record.membership == .excluded, record.deletionNoticedAt != nil,
                      !unreachableExclusions.contains(record.id)
                else {
                    return nil
                }
            }
            changed.deletionNoticedAt = nil
            changed.updatedAt = date
            return changed
        }
        if !upserts.isEmpty || !removals.isEmpty {
            do {
                // 書き換えと取り除きを 1 回で書く（全部か無しか・要件5.7）。状態の行には触れない
                try await store.commit(SkyRecordBatch(upserts: upserts, removals: removals))
            } catch {
                fail(Self.featureError(error, otherwise: .saveFailed))
                return false
            }
            if !result.newlyExcluded.isEmpty {
                // 写真アプリで外した写真の数だけを送る（ライブラリから消えて取り除いた写真は数えない）
                logEvent(.removed(count: result.newlyExcluded.count, source: .photosApp))
            }
            if !result.newlyExcluded.isEmpty || !result.vanished.isEmpty {
                // 追加済みが減った（写真アプリで外した・消した）ので、確定の結果の覚えも消す（「N枚入れました」を残さない。
                // 表示を今に合わせる前に消す）。除外の時刻を外しただけの回は、入っている写真が減っていないので残す
                lastApplied = nil
            }
        }
        await refresh(stored: .success(stored))
        return true
    }

    // MARK: - 差分スキャンの本体（タスク20.1）

    /// 差分スキャンの本体（列の中で呼ぶ）。比較 → 計画 → 保存 → 判定。await のたびに、止まれと譲れが来ていないかを札で見る
    ///
    /// - 判定の前に止まっても、印を立てた写真と記録の無い写真は次の回の計画にも出るので、取りこぼさない
    /// - 計画の shouldReconcile は使わない（比較は毎回する・要件9.6）
    /// - 計測を送るのは、計画の保存の失敗と、判定を始めた回だけ
    /// - Parameter ticket: startDiffScan が呼ばれたときの札
    private func runDiffScan(_ ticket: DiffTicket) async {
        // 札を見るより先に置き場を見る（止まったときの読み直しは状態の行を読むので、逆だと使ったことのない端末に置き場を作る）
        guard await store.storeExists() else {
            state = .off
            return
        }
        if await abandonDiff(ticket) {
            return
        }
        // 比較が続けてよいと返さなければ終わる（札より先に見る。逆だと、比較の失敗で出した表示を、止まったときの読み直しが上書きする）
        guard let stored = await compareOnOpen() else {
            return
        }
        if await abandonDiff(ticket) {
            return
        }
        // 低電力か高温なら比較だけで終わる（12.4・12.6）。印を進めないので、変更は次の回に読める
        guard !conditions.isLowPowerMode, conditions.thermal != .high else {
            return
        }
        // 判定を組めなければ何も書かない（計測も送らず、最後の回にも残さない。受け身の回なので、利用者が始めた回と分ける）
        let versionRead = await Self.attempt { try await self.scanner.classifierVersion() }
        if await abandonDiff(ticket) {
            return
        }
        guard case let .success(version) = versionRead else {
            await refresh(stored: .success(stored))
            return
        }
        // 変更履歴は、写真の並びより先に読む（並びを読んだ後の変更を、次の回に残すため）
        let read = await readHistory(stored: stored)
        if await abandonDiff(ticket) {
            return
        }
        guard let read else {
            await refresh(stored: .success(stored))
            return
        }
        let libraryRead = await Self.attempt { try await self.reader.scanTargets(scope: self.scope) }
        if await abandonDiff(ticket) {
            return
        }
        guard case let .success(library) = libraryRead else {
            // 許可が下がった：空の並びと読まず、書かない
            await refresh(stored: .success(stored))
            return
        }
        // 記録は比較の後で読み直す（比較で除外にした写真を、前の記録で書き戻さないため）
        let recordsRead = await Self.attempt { try await self.store.records(.all) }
        if await abandonDiff(ticket) {
            return
        }
        let records: [SkyPhotoRecord]
        switch recordsRead {
        case let .success(value):
            records = value
        case let .failure(error):
            // 受け身の読みなので、計測は送らない（P9）
            state = .storeUnavailable(Self.featureError(error, otherwise: .storeUnreadable))
            return
        }
        let existingRead = await Self.attempt { try await self.reader.existingIDs(among: Set(records.map(\.id))) }
        if await abandonDiff(ticket) {
            return
        }
        guard case let .success(existing) = existingRead else {
            // 空の集合を渡すと「全部消えた」になるので、読めなければ書かない
            await refresh(stored: .success(stored))
            return
        }

        let index = Dictionary(records.map { ($0.id, $0) }, uniquingKeysWith: { _, later in later })
        let plan: SkyDiffPlan
        let latestToken: SkyChangeToken
        switch read {
        case let .changes(changes):
            // 更新が出た写真の今の編集日時を読む（10.9・タスク21.5）。変更履歴より後に読むので、間の編集も「違う」になる
            let dated = SkyAlbumRules.modificationDateTargets(changes, library: library, records: index, version: version)
            var modificationDates: [SkyPhotoID: Date] = [:]
            if !dated.isEmpty {
                let datesRead = await Self.attempt { try await self.reader.modificationDates(of: dated) }
                if await abandonDiff(ticket) {
                    return
                }
                guard case let .success(dates) = datesRead else {
                    // 空の日時を渡すと「どれも比べられない」になり、全部に印を立てるので、読めなければ書かない
                    await refresh(stored: .success(stored))
                    return
                }
                modificationDates = dates
            }
            plan = SkyAlbumRules.diffPlan(
                changes, library: library, existing: existing, modificationDates: modificationDates, records: index,
                version: version, at: now()
            )
            latestToken = changes.latestToken
        case let .fullResync(token):
            plan = SkyAlbumRules.fullResyncPlan(
                library: library, existing: existing, records: index, version: version, at: now()
            )
            latestToken = token
        }
        var batch = SkyRecordBatch(upserts: plan.toMark, removals: plan.toRemove)
        if latestToken != stored.changeToken {
            // 印を進めたら、それより前の書き込みの窓はもう要らない
            var changed = stored
            changed.changeToken = latestToken
            changed.pendingSelfWrites = []
            batch.state = changed
        }
        // 書く物が無くても、判定へは進む（変更が無くても、未処理の写真は判定するため）
        if batch.state != nil || !batch.upserts.isEmpty || !batch.removals.isEmpty {
            do {
                // 印と書き換えと取り除きを 1 回で書く（印だけが進むと、判定し直す写真を取りこぼすため・要件5.7）
                try await store.commit(batch)
            } catch {
                fail(Self.featureError(error, otherwise: .saveFailed))
                return
            }
            await refresh(stored: .success(batch.state ?? stored))
        }
        // 保存の間に来た止まれ・譲れ・低電力・高温を、判定の前に見直す（判定し直しの印は記録に残っているので、次の回に出る）
        if await abandonDiff(ticket) {
            return
        }
        guard !conditions.isLowPowerMode, conditions.thermal != .high, !plan.toJudge.isEmpty else {
            return
        }
        await judgeDiff(plan.toJudge, stored: batch.state ?? stored, version: version, ticket: ticket)
    }

    /// 差分で見つけた写真を判定する（列の中で呼ぶ・タスク20.1 の段 3）
    ///
    /// - 表示を scanning にせず、最後の回（lastScan）と確定の結果の覚え（lastApplied）も変えない（利用者が始めた回ではないため）
    /// - 途中で高温になったら、冷めるのを待たずに止める（待つと列がふさがるため。2026-12-25 に利用者が承認した）。残りは次の回に出る
    /// - Parameters:
    ///   - targets: 判定する写真（計画の toJudge・新しい順）
    ///   - stored: 今の状態の行（表示を合わせるのに使う）
    ///   - version: この端末で組んだ判定の版（自動追加の条件に使う）
    ///   - ticket: この差分の札
    private func judgeDiff(
        _ targets: [SkyPhotoID], stored: SkyAlbumStoreState, version: SkyClassifierVersion, ticket: DiffTicket
    ) async {
        // start を待つ間に譲る操作が来ても止める知らせを送れるように、始める前に立てる
        isJudgingDiff = true
        let startedAt = uptime()
        let stream = await scanner.start(kind: .diff, targets: targets)
        guard isCurrent(ticket) else {
            // 走り出す前に届いた止める知らせは空振りしているので、出し直して、閉じるまで読み捨てる（計測は送らない）
            await scanner.stop()
            for await _ in stream {}
            await endJudgingDiff()
            await refresh(stored: readState())
            return
        }
        logEvent(.scanStarted(kind: .diff, totalCount: targets.count))
        // 何も流さずに閉じたら、件数 0 で止まったとして送る（始めたと終わったを必ず組にする）
        var final = SkyScanProgress(
            kind: .diff, total: targets.count, judged: 0, sky: 0, hold: 0, nonSky: 0, pending: [:], phase: .stopped(nil)
        )
        for await progress in stream {
            final = progress
            if progress.phase == .pausedThermal {
                await scanner.stop()
            }
        }
        sendScanFinished(final, elapsed: uptime() - startedAt)
        await endJudgingDiff()
        if await autoAdd(targets, after: final, version: version, ticket: ticket) {
            return
        }
        await refresh(stored: .success(stored))
    }

    /// この差分が判定した写真のうち、高信頼度の空を専用アルバムへ加える（要件11.3〜11.10・タスク21.3・列の中で呼ぶ）
    ///
    /// - 譲れが来て止まった回・途中で高温になった回も、判定できた分は加える（2026-12-26 の利用者の決定）。
    ///   裏へ回った・本機能か自動追加を OFF にした・本機能のエラーで止まった回は加えない
    /// - どの写真を加えるかは規則（autoAddPlan）が決める。ここでは、その材料を読むだけ
    /// - アルバムは作らず、同じ名前でも探さない（要件11.7）。消えていたら、開いたときの比較と同じく覚えて、送らない
    /// - 加えられなかった写真は、頼み直さず確認待ちに残す
    /// - Parameters:
    ///   - targets: この差分で判定に出した写真（新しい順）
    ///   - final: 判定の最後の進み具合
    ///   - version: この端末で組んだ判定の版
    ///   - ticket: この差分の札
    /// - Returns: 表示をもう決めたら true（呼んだ側は表示を合わせ直さない）
    private func autoAdd(
        _ targets: [SkyPhotoID], after final: SkyScanProgress, version: SkyClassifierVersion, ticket: DiffTicket
    ) async -> Bool {
        if case .stopped(_?) = final.phase {
            return false
        }
        guard mayAutoAdd(ticket), configuration.offersAutoAdd(builtVersion: version) else {
            return false
        }
        // 判定の間に変わったかもしれないので、設定とアルバムの ID を読み直す
        let stored: SkyAlbumStoreState
        switch await readState() {
        case let .success(value):
            stored = value
        case let .failure(error):
            await refresh(stored: .failure(error))
            return true
        }
        guard stored.settings.isEnabled, stored.settings.isAutoAddEnabled, permission.currentStatus() == .authorized,
              let albumID = stored.albumID, albumID != missingAlbumID
        else {
            return false
        }
        let judged: [SkyPhotoRecord]
        do {
            judged = try await Self.inLibraryOrder(store.records(.ids(Set(targets))), library: targets)
        } catch {
            // 受け身の読みなので、計測は送らない（P9）
            state = .storeUnavailable(Self.featureError(error, otherwise: .storeUnreadable))
            return true
        }
        // 高信頼度の空が 1 枚も無ければ、アルバムを読まない（ふだんの差分で、写真ライブラリへの問い合わせを増やさないため）
        guard judged.contains(where: Self.isHighConfidenceSky) else {
            return false
        }

        let snapshot: SkyAlbumSnapshot
        switch await exit.prepare() {
        case let .ready(found) where found.id == albumID:
            snapshot = found
        case .missing:
            missingAlbumID = albumID
            albumTitle = nil
            lastApplied = nil
            return false
        case .unavailable(.permissionInsufficient), .ready, .needsCreation, .conflict:
            return false
        case let .unavailable(error):
            state = .storeUnavailable(error)
            return true
        }
        let ids = SkyAlbumRules.autoAddPlan(
            judged, kind: .diff, settings: stored.settings, configuration: configuration, builtVersion: version,
            album: .present(snapshot)
        ).filter { droppingCounts[$0] == nil } // 「入れない」を押した写真は、まだ書き終えていなくても入れない
        // 読む間に、裏へ回った・OFF にしたかもしれないので、渡す直前にもう一度見る
        guard !ids.isEmpty, mayAutoAdd(ticket) else {
            return false
        }

        let result = await exit.deliverAutomatically(ids)
        if !result.delivered.isEmpty {
            logEvent(.autoAdded(addedCount: result.delivered.count))
        }
        guard let failure = result.failure else {
            return false
        }
        let notAdded = max(0, ids.count - result.delivered.count - result.alreadyPresent.count)
        await reportApplyFailure(failure, count: notAdded, deliveringTo: albumID)
        return true
    }

    /// この差分が判定した写真を、自動で加えてよいか（裏へ回った・本機能か自動追加を OFF にした後は加えない）
    ///
    /// 譲る番号は見ない（譲るときは、加えてから譲る）。止まり方（final.phase）では、譲った・高温・裏へ回ったを見分けられないので札で見る。
    /// 続ける許可がある回に譲っている途中で裏へ回ると、世代が進まないので、背面で続けている印も見る（要件17.5・タスク23.4）
    private func mayAutoAdd(_ ticket: DiffTicket) -> Bool {
        ticket.stopGeneration == stopGeneration && ticket.autoAddGeneration == autoAddGeneration && !isContinuingInBackground
    }

    /// 高信頼度の空と判定した記録か
    private static func isHighConfidenceSky(_ record: SkyPhotoRecord) -> Bool {
        guard case let .judged(classification, _) = record.outcome else {
            return false
        }
        return classification.verdict == .sky && classification.isHighConfidence
    }

    /// 差分がスキャンを使い終えた。印を下ろし、出した止める知らせが届き終わるのを待つ（次に始まる利用者のスキャンに届かせないため）
    private func endJudgingDiff() async {
        isJudgingDiff = false
        await yieldDelivery?.value
        yieldDelivery = nil
    }

    /// 差分スキャンに譲ってもらう（利用者の操作の口が、列に並べる前に同期で呼ぶ・タスク20.1 の段 3）
    ///
    /// 番号を進めるので、並んでいる差分は始めずに終わる。判定中なら、スキャンに止める知らせも送る（ここでは待たない）
    /// - Returns: 譲らせた差分があったら true（もう譲った差分と、止める知らせで止まる差分は数えない＝並べ直さない）
    @discardableResult
    private func yieldDiff() -> Bool {
        let hadCurrent = diffTickets.contains { isCurrent($0) }
        yieldGeneration += 1
        if isJudgingDiff {
            let scanner = scanner
            let previous = yieldDelivery
            yieldDelivery = Task {
                await previous?.value
                await scanner.stop()
            }
        }
        return hadCurrent
    }

    /// この差分に、止まれも譲れも来ていないか
    private func isCurrent(_ ticket: DiffTicket) -> Bool {
        ticket.stopGeneration == stopGeneration && ticket.yieldGeneration == yieldGeneration
    }

    /// 止まれか譲れが来ていたら、状態の行を読み直して表示を今に合わせ、true を返す（abandonIfStopped の差分の形）
    private func abandonDiff(_ ticket: DiffTicket) async -> Bool {
        guard !isCurrent(ticket) else {
            return false
        }
        await refresh(stored: readState())
        return true
    }

    /// 差分スキャンで読んだ変更履歴
    private enum DiffHistory {
        /// 保存した印から後の差分
        case changes(SkyLibraryChanges)
        /// 履歴が使えない：全件の突き合わせに回る（次に保存する印）
        case fullResync(SkyChangeToken)
    }

    /// 保存した印から後の変更を読む。印が無いか、履歴が使えなければ、今の印を読んで全件の突き合わせに回す（6.5）
    /// - Returns: 許可の不足と、今の印も読めないときは nil（何も書かない）
    private func readHistory(stored: SkyAlbumStoreState) async -> DiffHistory? {
        if let token = stored.changeToken {
            do {
                return try await .changes(history.changes(since: token, selfWrites: stored.pendingSelfWrites))
            } catch SkyAlbumError.historyUnavailable {
                // 期限切れ・詳細なし・戻せない印：下で今の印を読む
            } catch {
                return nil
            }
        }
        guard let token = try? await history.currentToken() else {
            return nil
        }
        return .fullResync(token)
    }

    /// 作り直しの本体（列の中で呼ぶ）
    /// - Returns: 画面が失敗を出すためのエラー（nil なら出さない）
    private func recreateInQueue() async -> SkyAlbumError? {
        let stored: SkyAlbumStoreState
        switch await readState() {
        case let .success(value):
            stored = value
        case let .failure(error):
            // 読めない記録では作らない（P9）。利用者の操作の失敗なので sky_album_error を送る
            fail(error)
            return error
        }
        guard stored.settings.isEnabled else {
            // OFF の間は作らない（画面に作り直しのボタンが無い前提。失敗の表示は要らない）
            await refresh(stored: .success(stored))
            return nil
        }
        let authorization = permission.currentStatus()
        guard authorization == .authorized else {
            // 始める前から許可が無い：作らず、送らない（許可の案内へ）
            await refresh(stored: .success(stored))
            return .permissionInsufficient(authorization)
        }
        do {
            let snapshot = try await exit.recreate()
            // 覚えた ID のアルバムが返った（もうあった）ときだけ覚えを外す。新しい ID は、決め方が状態の行の ID と比べて外す
            if snapshot.id == missingAlbumID {
                missingAlbumID = nil
            }
            // 記録と違う ID が返った＝作った。次に送れた確定の sky_album_applied を「作った」にするため覚える（タスク14.5）
            if snapshot.id != stored.albumID {
                unannouncedCreatedAlbumID = snapshot.id
                // 確定の結果の覚えも消す（タスク15.8。作り直すと前の写真は確認待ちに戻るので「N枚入れました」が嘘になる。
                // もうあった回は消えたと分かった所でもう消えている見込みなので、作った回だけ）
                lastApplied = nil
            }
            albumTitle = snapshot.title
            // 新しい ID を書いた状態の行で表示を合わせる（戻した写真は確認待ちに出る）
            await refresh(stored: readState())
            return nil
        } catch {
            let failure = (error as? SkyAlbumError) ?? .cancelled
            switch failure {
            case .albumMissing:
                // 記録に ID が無い（準備を読み直す合図）：失敗ではないので送らない
                await refresh(stored: .success(stored))
            case .permissionInsufficient, .createFailed:
                // 操作の途中で許可が下がった・作る口が断った：表示を今に合わせて送る（消えた表示は覚えのまま）
                await refresh(stored: .success(stored))
                sendError(failure)
            case .cancelled:
                await refresh(stored: .success(stored))
            default:
                // 記録の読み・書きの失敗など（判定を組めなかった〔タスク15.1〕は、作り直しでは判定を使わないので来ない）
                fail(failure)
            }
            return failure
        }
    }

    /// 確定で渡す専用アルバムの決め方の結果（applyInQueue の中だけで使う）
    private enum AlbumDecision {
        /// 渡すアルバムが決まった
        case ready(SkyAlbumSnapshot)
        /// 決まらなかった。確定はこの結果で終える
        case stop(SkyApplyOutcome)
    }

    /// 追加の確定の本体（列の中で呼ぶ）
    /// - Returns: 確定の結果
    private func applyInQueue(
        _ choices: [SkyPhotoID: SkyReviewChoice], shown: Set<SkyPhotoID>, shownAsHold: Set<SkyPhotoID>,
        albumChoice: SkyAlbumChoice?
    ) async -> SkyApplyOutcome {
        // 0. 前の確定の結果の覚えを消す（タスク15.7。この確定が成功したときだけ入れ直す）
        lastApplied = nil
        // 1. 状態の行を読む（読めなければ渡さない・P9。利用者の操作の失敗なので送る。写真に関係しないので件数は 0）
        let stored: SkyAlbumStoreState
        switch await readState() {
        case let .success(value):
            stored = value
        case let .failure(error):
            fail(error)
            return .notApplied(error)
        }
        // 2. OFF・全写真でない：渡さない（始める前から無い許可なので送らない）
        guard stored.settings.isEnabled else {
            await refresh(stored: .success(stored))
            return .notApplied(nil)
        }
        let authorization = permission.currentStatus()
        guard authorization == .authorized else {
            await refresh(stored: .success(stored))
            return .notApplied(.permissionInsufficient(authorization))
        }
        // 3. スキャンの範囲の写真の並び（新しい順）を読んでから記録を全部読み、記録をその並びで引き直す
        //    （確認の画面〔readReviewInQueue〕と同じ順・同じ写真＝タスク15.7。画面に出していない非表示・消した写真の候補を、
        //    黙って加えたり除外にしたりしないため。落ちた記録は今のまま残る）
        let library: [SkyPhotoID]
        do {
            library = try await reader.scanTargets(scope: scope)
        } catch {
            // 読む途中で許可が下がった（読む口は許可の不足だけを投げる約束）。確定は利用者の操作なので送る（14.5 の決まり）。
            // 計画の前なので、ログの行は 0 件
            let failure = Self.featureError(error, otherwise: .loadFailed(.other))
            await reportApplyFailure(failure, count: 0, deliveringTo: nil)
            return .notApplied(failure)
        }
        let records: [SkyPhotoRecord]
        do {
            records = try await store.records(.all)
        } catch {
            let failure = Self.featureError(error, otherwise: .storeUnreadable)
            fail(failure)
            return .notApplied(failure)
        }
        // 確認の画面に出していた写真だけに絞る（画面を開いている間に差分スキャンが判定した写真を、見せないまま加えない・タスク20.1）
        let ordered = Self.inLibraryOrder(records, library: library).filter { shown.contains($0.id) }
        // 4. 引数の選択を候補の記録に重ね、変わった記録だけを先に書く（書けなければ渡さない）
        let merged: [SkyPhotoRecord]
        switch await saveChoices(choices, onto: ordered) {
        case let .success(value):
            merged = value
        case let .failure(failure):
            fail(failure)
            return .notApplied(failure)
        }
        // 5. 計画と、計測の数（重ねた記録から数える＝画面と同じ写真だけ。非表示・消した写真の保留は excluded_count に入らない）
        //    保留として見せた写真は、今の判定が空でも保留として読む（採っていない写真を加えない・要件7.5）。
        //    選択を保存した後の読み替えなので、記録の判定は変わらない
        let asShown = SkyAlbumRules.readingAsHold(merged, shownAsHold: shownAsHold)
        let plan = SkyAlbumRules.applyPlan(asShown)
        let holds = SkyAlbumRules.reviewList(asShown).hold
        let adoptedHoldCount = holds.filter { $0.reviewChoice == .adopted }.count
        // excluded_count は、外した空（除外になる写真）と、採らなかった保留の合計（要件15 の補足）
        let excludedCount = plan.toExclude.count + (holds.count - adoptedHoldCount)
        // 6. 加える写真も除外も無い：何もしない（選択を書いた回も、表示だけ今に合わせる）
        guard !plan.toAdd.isEmpty || !plan.toExclude.isEmpty else {
            await refresh(stored: .success(stored))
            return .notApplied(nil)
        }
        // 7. 外した空だけ：アルバムを読まず作らず、除外だけを書く。sky_album_applied は送らない（album の値が決まらない・問5）
        guard !plan.toAdd.isEmpty else {
            let result = await exit.deliver(plan)
            // 加える写真が無いので、分け方は成功にならない見込み（ほかの 2 か所とそろえて同じ関数で分ける）
            rememberApplied(result, attempted: 0)
            if let failure = result.failure {
                // 加える写真が無いので、ログの行の件数は 0
                await reportApplyFailure(failure, count: 0, deliveringTo: nil)
            } else {
                await refresh(stored: readState())
            }
            return .applied(result, attempted: 0)
        }
        // 8. 渡す専用アルバムを決める（決まらなければ、その結果で終える）
        let snapshot: SkyAlbumSnapshot
        switch await decideAlbum(stored: stored, choice: albumChoice, count: plan.toAdd.count) {
        case let .ready(value):
            snapshot = value
        case let .stop(outcome):
            return outcome
        }
        let action: SkyAlbumAction = snapshot.id == unannouncedCreatedAlbumID ? .created : .reused
        // 9. 渡す（もう入っている写真は飛ばす・結果と除外は出口が 1 回で書く）
        let result = await exit.deliver(plan)
        // 結果の覚えは、表示を今に合わせる（refresh・reportApplyFailure）前に入れる（タスク15.7）
        rememberApplied(result, attempted: plan.toAdd.count)
        guard let failure = result.failure else {
            logEvent(
                .applied(
                    addedCount: result.delivered.count, excludedCount: excludedCount, adoptedHoldCount: adoptedHoldCount,
                    album: action
                )
            )
            if action == .created {
                // 作ったアルバムを「作った」と送れたので、覚えを外す（次の確定は使い回した）
                unannouncedCreatedAlbumID = nil
            }
            await refresh(stored: readState())
            return .applied(result, attempted: plan.toAdd.count)
        }
        // 途中で止まった：sky_album_applied は送らない（やり直しで二重に数えない・問6）。
        // ログの行の件数は、加える写真のうち、加わらず・もう入ってもいなかった写真の数
        let notAdded = plan.toAdd.filter { !result.delivered.contains($0) && !result.alreadyPresent.contains($0) }.count
        await reportApplyFailure(failure, count: notAdded, deliveringTo: snapshot.id)
        // 画面は attempted から入らなかった写真の数を出す（ログの行の件数と同じ数になる）
        return .applied(result, attempted: plan.toAdd.count)
    }

    /// 渡した確定の結果を、分け方（SkyApplyVerdict.of）が成功のときだけ覚える（タスク15.7。失敗・どちらでもないは覚えない）
    /// - Parameters:
    ///   - result: 出口の結果
    ///   - attempted: 計画の加える写真の数
    private func rememberApplied(_ result: SkyDeliveryResult, attempted: Int) {
        if case let .added(inAlbum) = SkyApplyVerdict.of(result, attempted: attempted) {
            lastApplied = inAlbum
        }
    }

    /// 引数の選択を確認の候補の記録に重ね、変わった記録だけを 1 回で書く（列の中で呼ぶ・要件8.18）
    ///
    /// 候補（関係なし・判定が空か保留）でない写真・記録の無い写真の選択は捨てる。変わった記録は時刻も今にする
    /// - Parameters:
    ///   - choices: 確認の画面の選択
    ///   - records: 重ねる先の記録（確定ではスキャンの範囲の並びで引き直した記録、1 枚の選択ではその写真の記録）
    /// - Returns: 重ねた記録（records の並びのまま）。書けなければ、そのエラー
    private func saveChoices(
        _ choices: [SkyPhotoID: SkyReviewChoice], onto records: [SkyPhotoRecord]
    ) async -> Result<[SkyPhotoRecord], SkyAlbumError> {
        let review = SkyAlbumRules.reviewList(records)
        let candidates = Set((review.sky + review.hold).map(\.id))
        let date = now()
        var changed: [SkyPhotoRecord] = []
        let merged = records.map { record -> SkyPhotoRecord in
            guard candidates.contains(record.id), let choice = choices[record.id], choice != record.reviewChoice else {
                return record
            }
            var updated = record
            updated.reviewChoice = choice
            updated.updatedAt = date
            changed.append(updated)
            return updated
        }
        guard !changed.isEmpty else {
            return .success(merged)
        }
        do {
            try await store.commit(SkyRecordBatch(upserts: changed))
            return .success(merged)
        } catch {
            return .failure(Self.featureError(error, otherwise: .saveFailed))
        }
    }

    /// 確定で渡す専用アルバムを、出口の準備の結果で決める（列の中で呼ぶ・要件8.1・8.3・8.6〜8.8・4.14）
    /// - Parameters:
    ///   - stored: 列の中で読んだ状態の行
    ///   - choice: 同じ名前のアルバムから選んだ結果
    ///   - count: ログの行の件数（加えるはずだった写真の数）
    private func decideAlbum(stored: SkyAlbumStoreState, choice: SkyAlbumChoice?, count: Int) async -> AlbumDecision {
        switch await exit.prepare() {
        case let .ready(found):
            guard found.id == stored.albumID else {
                // 記録と違う ID のアルバム（列の中なので来ない見込み）：渡さない
                await refresh(stored: .success(stored))
                return .stop(.notApplied(nil))
            }
            // 記録の ID のアルバムがある。選択が付いていても見ない（記録の ID を使い続ける・要件8.4）
            missingAlbumID = nil
            albumTitle = found.title
            return .ready(found)
        case .needsCreation:
            // 同じ名前のアルバムも無い：作る（初めての確定・要件8.1。選択が付いていても作る）
            return await resolveAlbum(.createNew, stored: stored, count: count)
        case let .conflict(summaries):
            switch choice {
            case nil:
                // 同じ名前のアルバムがある：作らず、一覧を返して選ばせる（要件8.6。送らない）
                await refresh(stored: .success(stored))
                return .stop(.needsAlbumChoice(summaries))
            case let .use(id):
                guard summaries.contains(where: { $0.id == id }) else {
                    // 選んだ ID が今の一覧に無い：読み直した一覧を返して選び直させる（タスク12.1 の申し送り）
                    await refresh(stored: .success(stored))
                    return .stop(.needsAlbumChoice(summaries))
                }
                return await resolveAlbum(.use(id), stored: stored, count: count)
            case .createNew:
                return await resolveAlbum(.createNew, stored: stored, count: count)
            }
        case .missing:
            // 記録のアルバムが消えた（要件8.8）：作らず、ID を覚えて albumMissing にする。
            // 消えたことは追加の失敗として数える（sky_album_error を送る・12/04 の利用者の決定）
            missingAlbumID = stored.albumID
            albumTitle = nil
            await refresh(stored: .success(stored))
            sendError(.albumMissing, count: count)
            return .stop(.notApplied(.albumMissing))
        case let .unavailable(error):
            await reportApplyFailure(error, count: count, deliveringTo: nil)
            return .stop(.notApplied(error))
        }
    }

    /// 出口で、選んだ結果の専用アルバムを決める（列の中で呼ぶ）
    /// - Parameters:
    ///   - choice: 使う・新しく作る
    ///   - stored: 列の中で読んだ状態の行
    ///   - count: ログの行の件数（加えるはずだった写真の数）
    private func resolveAlbum(_ choice: SkyAlbumChoice, stored: SkyAlbumStoreState, count: Int) async -> AlbumDecision {
        do {
            let snapshot = try await exit.resolve(choice)
            if choice == .createNew {
                // 作った：送れた確定で「作った」にするまで覚える（渡すのが失敗したやり直しも「作った」にするため）
                unannouncedCreatedAlbumID = snapshot.id
            }
            missingAlbumID = nil
            albumTitle = snapshot.title
            return .ready(snapshot)
        } catch {
            let failure = (error as? SkyAlbumError) ?? .cancelled
            if failure == .albumMissing {
                // 選んだアルバムが消えた（準備を読み直す合図）：送らず、消えた覚えも立てない（記録のアルバムではない）
                await refresh(stored: .success(stored))
            } else {
                // 作れたが ID を書けなかったときも、書けなかったエラーとして写す（見分けない・13.3 の限り）
                await reportApplyFailure(failure, count: count, deliveringTo: nil)
            }
            return .stop(.notApplied(failure))
        }
    }

    /// 確定の途中の失敗と、アルバムから外す操作の失敗を写す（列の中で呼ぶ・タスク14.5）
    ///
    /// - 記録の失敗（読めない・書けない・空き容量の不足）：storeUnavailable にして送る
    /// - アルバムが消えた：渡そうとした（外そうとした）アルバムがあれば、その ID を覚えて名前を消す。表示を今に合わせて送る
    /// - 写真ライブラリの側の失敗（許可の不足・変更履歴・取り出し・作る・加える・外す）：記録は無事なので、表示を今に合わせて送る
    /// - 取り消し：表示を今に合わせ、送らない
    /// - Parameters:
    ///   - failure: 止まった理由
    ///   - count: ログの行の件数
    ///   - albumID: 渡そうとした専用アルバムの ID（渡す段の失敗と、外す操作では記録の ID。消えたときに覚える）
    private func reportApplyFailure(_ failure: SkyAlbumError, count: Int, deliveringTo albumID: SkyAlbumID?) async {
        switch failure {
        case .storeUnreadable, .saveFailed, .storageFull:
            fail(failure, count: count)
        case .albumMissing:
            if let albumID {
                // 準備と渡すの間に消えた：開いたときと同じく ID を覚えて albumMissing にする
                missingAlbumID = albumID
                albumTitle = nil
                // 確定の結果の覚えも消す（タスク15.8。開いたときと同じ。消えた覚えを立てた回だけ消す）
                lastApplied = nil
            }
            await refresh(stored: readState())
            sendError(failure, count: count)
        case .permissionInsufficient, .historyUnavailable, .addFailed, .loadFailed, .createFailed, .removeFailed,
             // 判定を組めなかった（タスク15.1）は、確定・外すでは起きない（判定を使わない）。来たら記録は無事として扱う
             .classifierUnavailable:
            await refresh(stored: readState())
            sendError(failure, count: count)
        case .cancelled:
            await refresh(stored: readState())
        }
    }

    /// アルバムから外す本体（列の中で呼ぶ・タスク14.5）
    /// - Returns: 画面が失敗を出すためのエラー（nil なら出さない）
    private func removeInQueue(_ id: SkyPhotoID) async -> SkyAlbumError? {
        let stored: SkyAlbumStoreState
        switch await readState() {
        case let .success(value):
            stored = value
        case let .failure(error):
            // 読めない記録では外さない（P9）。写真に関係しない段の失敗なので、ログの行の件数は 0（確定と同じ）
            fail(error)
            return error
        }
        guard stored.settings.isEnabled else {
            // OFF の間は外さない（画面に外すボタンが無い前提。失敗の表示は要らない）
            await refresh(stored: .success(stored))
            return nil
        }
        let authorization = permission.currentStatus()
        guard authorization == .authorized else {
            // 始める前から許可が無い：外さず、送らない（許可の案内へ）
            await refresh(stored: .success(stored))
            return .permissionInsufficient(authorization)
        }
        do {
            guard try await exit.removeFromAlbum(id) else {
                // 追加済みでなかった：何もしない
                await refresh(stored: .success(stored))
                return nil
            }
            logEvent(.removed(count: 1, source: .inApp))
            // 1 枚でも外したら、確定の結果の覚えも消す（「N枚入れました」を残さない。表示を今に合わせる前に消す）。
            // 追加済みでなかった回と、外せなかった回は残す
            lastApplied = nil
            await refresh(stored: readState())
            return nil
        } catch {
            let failure = (error as? SkyAlbumError) ?? .cancelled
            // 確定と同じ写し方。消えたのは記録のアルバムなので、記録の ID を覚える（ログの行の件数は、外そうとした 1 枚）
            await reportApplyFailure(failure, count: 1, deliveringTo: stored.albumID)
            return failure
        }
    }

    /// 除外の取り消しの本体（列の中で呼ぶ・タスク14.5）
    /// - Returns: 画面が失敗を出すためのエラー（nil なら出さない）
    private func restoreInQueue(_ id: SkyPhotoID) async -> SkyAlbumError? {
        let stored: SkyAlbumStoreState
        switch await readState() {
        case let .success(value):
            stored = value
        case let .failure(error):
            // 読めない記録では書かない（P9）。ログの行の件数は 0（確定と同じ）
            fail(error)
            return error
        }
        guard stored.settings.isEnabled else {
            await refresh(stored: .success(stored))
            return nil
        }
        let record: SkyPhotoRecord?
        do {
            record = try await store.records(.ids([id])).first
        } catch {
            let failure = Self.featureError(error, otherwise: .storeUnreadable)
            // その写真の記録の読みの失敗なので、ログの行の件数は 1
            fail(failure, count: 1)
            return failure
        }
        // 除外だけを戻す（判定によらず戻す・問3）。除外でない・記録が無いなら何もしない
        guard let record, record.membership == .excluded else {
            await refresh(stored: .success(stored))
            return nil
        }
        do {
            try await store.commit(SkyRecordBatch(upserts: [SkyAlbumRules.restore(record, at: now())]))
        } catch {
            let failure = Self.featureError(error, otherwise: .saveFailed)
            fail(failure, count: 1)
            return failure
        }
        await refresh(stored: .success(stored))
        return nil
    }

    /// 候補を読む本体（列の中で呼ぶ・タスク15.6）
    /// - Returns: 読んだ結果
    private func readReviewInQueue() async -> SkyReviewReadOutcome {
        let stored: SkyAlbumStoreState
        switch await readState() {
        case let .success(value):
            stored = value
        case let .failure(error):
            // 読めない記録では読まない（P9）。受け身の読みなので送らない（開いたときの比較と同じ）
            state = .storeUnavailable(error)
            return .notRead(error)
        }
        guard stored.settings.isEnabled else {
            await refresh(stored: .success(stored))
            return .notRead(nil)
        }
        let authorization = permission.currentStatus()
        guard authorization == .authorized else {
            // 写真の並びを読めない許可（始める前から無い許可なので送らない）。表示を今の許可に合わせる
            await refresh(stored: .success(stored))
            return .notRead(.permissionInsufficient(authorization))
        }
        let library: [SkyPhotoID]
        do {
            library = try await reader.scanTargets(scope: scope)
        } catch {
            // 読む途中で許可が下がった（読む口は許可の不足だけを投げる約束）。表示を今の許可に合わせる
            await refresh(stored: .success(stored))
            return .notRead(Self.featureError(error, otherwise: .loadFailed(.other)))
        }
        let records: [SkyPhotoRecord]
        do {
            records = try await store.records(.all)
        } catch {
            // 読めない記録を空の一覧として出さない（P9）。受け身の読みなので送らない
            let failure = Self.featureError(error, otherwise: .storeUnreadable)
            state = .storeUnavailable(failure)
            return .notRead(failure)
        }
        // 写真の並びで引き直してから分ける（reviewList は渡した並びのまま返す。ライブラリに無い記録はここで落ちる）
        let review = SkyAlbumRules.reviewList(Self.inLibraryOrder(records, library: library))
        await refresh(stored: .success(stored))
        return .read(sky: review.sky.map(Self.candidate), hold: review.hold.map(Self.candidate))
    }

    /// 1 枚の選択を書く本体（列の中で呼ぶ・タスク15.6）
    /// - Parameters:
    ///   - choice: 書く選択
    ///   - id: 選んだ写真
    /// - Returns: 書いた結果
    private func recordChoiceInQueue(_ choice: SkyReviewChoice, for id: SkyPhotoID) async -> SkyReviewChoiceOutcome {
        let stored: SkyAlbumStoreState
        switch await readState() {
        case let .success(value):
            stored = value
        case let .failure(error):
            // 読めない記録では書かない（P9）。利用者の操作の失敗なので送る（写真に関係しない段なので、ログの行は 0 件＝確定と同じ）
            fail(error)
            return .failed(error)
        }
        guard stored.settings.isEnabled else {
            await refresh(stored: .success(stored))
            return .skipped
        }
        let record: SkyPhotoRecord?
        do {
            // その 1 枚だけを読む（記録の全部を読まない・除外の取り消しと同じ）
            record = try await store.records(.ids([id])).first
        } catch {
            let failure = Self.featureError(error, otherwise: .storeUnreadable)
            // その写真の記録の読みの失敗なので、ログの行は 1 件
            fail(failure, count: 1)
            return .failed(failure)
        }
        // 確認の候補だけに書く。記録が無い・候補でないなら何もしない（画面は記録の値に戻す）
        guard let record, Self.isReviewCandidate(record) else {
            await refresh(stored: .success(stored))
            return .skipped
        }
        // 確定と同じ書き方（同じ値なら書かない・変わったら時刻も今にする）
        switch await saveChoices([id: choice], onto: [record]) {
        case .success:
            // 選択を書いても件数は変わらない。件数を出せているなら数え直さない（1 枚押すたびに記録の全部を読むことになるため）。
            // ほかの表示（まだ読んでいない・前の失敗・許可の不足など）からは、今までどおり今の状態に合わせる
            if case .idle = state, permission.currentStatus() == .authorized {
                return .recorded
            }
            await refresh(stored: .success(stored))
            return .recorded
        case let .failure(failure):
            fail(failure, count: 1)
            return .failed(failure)
        }
    }

    /// 追加済みと除外の一覧を読む本体（列の中で呼ぶ・タスク15.8。候補を読む本体と同じ読み方）
    /// - Returns: 読んだ結果
    private func readManageInQueue() async -> SkyManageReadOutcome {
        let stored: SkyAlbumStoreState
        switch await readState() {
        case let .success(value):
            stored = value
        case let .failure(error):
            // 読めない記録では読まない（P9）。受け身の読みなので送らない
            state = .storeUnavailable(error)
            return .notRead(error)
        }
        guard stored.settings.isEnabled else {
            await refresh(stored: .success(stored))
            return .notRead(nil)
        }
        let authorization = permission.currentStatus()
        guard authorization == .authorized else {
            // 写真の並びを読めない許可（始める前から無い許可なので送らない）。表示を今の許可に合わせる
            await refresh(stored: .success(stored))
            return .notRead(.permissionInsufficient(authorization))
        }
        let library: [SkyPhotoID]
        do {
            library = try await reader.scanTargets(scope: scope)
        } catch {
            // 読む途中で許可が下がった（読む口は許可の不足だけを投げる約束）。表示を今の許可に合わせる
            await refresh(stored: .success(stored))
            return .notRead(Self.featureError(error, otherwise: .loadFailed(.other)))
        }
        let records: [SkyPhotoRecord]
        do {
            records = try await store.records(.all)
        } catch {
            // 読めない記録を空の一覧として出さない（P9）。受け身の読みなので送らない
            let failure = Self.featureError(error, otherwise: .storeUnreadable)
            state = .storeUnavailable(failure)
            return .notRead(failure)
        }
        // 写真の並びで引き直してから分ける（並びは新しい順のまま。ライブラリに無い記録はここで落ちる）
        var added: [SkyPhotoID] = []
        var autoAdded: Set<SkyPhotoID> = []
        var excluded: [SkyPhotoID] = []
        for record in Self.inLibraryOrder(records, library: library) {
            // default を書かない（関係が増えたら、ここが組めなくなる＝どちらの一覧に出すかを決める合図）
            switch record.membership {
            case let .added(automatically):
                // 手で加えた写真も、自動で加えた写真も追加済み（外せるのは同じ・要件9.1）
                added.append(record.id)
                // どれが自動かは、一覧の見出しを分けるために別に返す（要件11.9・タスク21.4）
                if automatically {
                    autoAdded.insert(record.id)
                }
            case .excluded:
                excluded.append(record.id)
            case .none:
                break
            }
        }
        await refresh(stored: .success(stored))
        return .read(added: added, autoAdded: autoAdded, excluded: excluded)
    }

    /// 件数の画面の添え物を読む本体（列の中で呼ぶ・タスク15.5）。どの道でも状態を変えない（refresh も fail も通さない）
    /// - Returns: 添え物（読まなかったときは nil）
    private func readDetailsInQueue() async -> SkyOverviewDetails? {
        // 使ったことのない端末では開かない（読むだけでも置き場ができるため。開いたときの比較と同じ決め方）
        guard await store.storeExists() else {
            return nil
        }
        // 初回スキャンの前・OFF・全写真でない間は、判定を組まない（件数の画面が出ていないので、添え物も要らない）
        guard case let .success(stored) = await readState(), stored.settings.isEnabled, stored.initialScanCompleted,
              permission.currentStatus() == .authorized
        else {
            return nil
        }
        let storageBytes = await store.storageBytes()
        // 判定を組めなければ、版の知らせもトグルも出さない。組めなかったことはスキャンが覚えないので、次に聞いたら組み直す
        guard let version = try? await scanner.classifierVersion() else {
            return SkyOverviewDetails(storageBytes: storageBytes, hasOtherVersion: false, offersAutoAdd: false)
        }
        return await SkyOverviewDetails(
            storageBytes: storageBytes,
            hasOtherVersion: readHasOtherVersion(version: version),
            offersAutoAdd: configuration.offersAutoAdd(builtVersion: version)
        )
    }

    /// スキャンの範囲に、ほかの版で判定した写真があるかを読む（列の中で呼ぶ・タスク15.5）
    /// - Parameter version: この端末で組んだ判定の版
    /// - Returns: 1 枚以上あれば true（読めないときは false＝知らせを出さないだけ）
    private func readHasOtherVersion(version: SkyClassifierVersion) async -> Bool {
        do {
            let records = try await store.records(.all)
            let index = Dictionary(records.map { ($0.id, $0) }, uniquingKeysWith: { _, later in later })
            // 先に記録だけで見る（版が変わっていないふだんは、写真の並びを読まずに終える）。比べ方は同じ規則
            guard SkyAlbumRules.hasOtherVersion(library: records.map(\.id), records: index, version: version) else {
                return false
            }
            // 消した・非表示にした写真の古い記録は残るので、スキャンの範囲の写真に絞って決める
            let library = try await reader.scanTargets(scope: scope)
            return SkyAlbumRules.hasOtherVersion(library: library, records: index, version: version)
        } catch {
            // 受け身の読みなので送らない
            return false
        }
    }

    /// 記録の消去の本体（列の中で呼ぶ・タスク14.5）
    /// - Returns: 画面が失敗を出すためのエラー（nil なら出さない）
    private func eraseInQueue() async -> SkyAlbumError? {
        // 使ったことのない端末では開かない（読むだけでも置き場ができるため）。覚えだけ消して off にする
        guard await store.storeExists() else {
            forgetAfterErase()
            return nil
        }
        // 読めない記録かを知るためだけに読む（読めなくても消す＝P9 の逃げ道。消した後の送り分けに使う）
        var unreadable = false
        switch await readState() {
        case .success:
            do {
                _ = try await store.counts(omitting: [])
            } catch {
                unreadable = Self.featureError(error, otherwise: .storeUnreadable) == .storeUnreadable
            }
        case let .failure(error):
            unreadable = error == .storeUnreadable
        }
        do {
            try await store.eraseAll()
        } catch {
            // 消せなければ記録は前のまま（覚えも消さない）。写真に関係しない失敗なので、ログの行の件数は 0
            let failure = Self.featureError(error, otherwise: .saveFailed)
            fail(failure)
            return failure
        }
        forgetAfterErase()
        if unreadable {
            // 読めない記録を消した人も数える（問4）。表示は off のまま（fail を通さない）
            sendError(.storeUnreadable)
        }
        return nil
    }

    /// 消去の後に、係の覚えを全部消して off にする（状態の行を読まない＝読むと置き場ができるため）
    private func forgetAfterErase() {
        lastScan = nil
        // 確定の結果の覚えも消す（タスク15.7）
        lastApplied = nil
        albumTitle = nil
        missingAlbumID = nil
        unannouncedCreatedAlbumID = nil
        unreachableExclusions = []
        isAutoAddEnabled = false
        hasUnfinishedInitialScan = false
        state = .off
    }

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
            // 読めない記録は上書きしない（P9）。利用者の操作の失敗なので sky_album_error を送る（タスク14.5）
            fail(error)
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
            // 保存できなければ記録は前のまま。sky_album_enabled_changed は送らず、sky_album_error を送る（タスク14.5）
            fail(Self.featureError(error, otherwise: .saveFailed))
            return
        }
        if !enabled {
            // OFF を保存できたら、最後の回を消す（タスク14.3）。確定の結果の覚えも消す（タスク15.7）
            lastScan = nil
            lastApplied = nil
        }
        logEvent(.enabledChanged(enabled: enabled))
        await refresh(stored: .success(changed))
    }

    /// 自動追加の ON・OFF の本体（列の中で呼ぶ・タスク21.3）
    private func applyAutoAddEnabled(_ enabled: Bool) async {
        let stored: SkyAlbumStoreState
        switch await readState() {
        case let .success(value):
            stored = value
        case let .failure(error):
            // 読めない記録は上書きしない（P9）。利用者の操作の失敗なので送る
            fail(error)
            return
        }
        guard stored.settings.isEnabled, stored.settings.isAutoAddEnabled != enabled else {
            // 書かなくても、トグルの向きは記録の値に戻す（refresh が入れる）
            await refresh(stored: .success(stored))
            return
        }
        var changed = stored
        changed.settings.isAutoAddEnabled = enabled
        do {
            try await store.commit(SkyRecordBatch(state: changed))
        } catch {
            fail(Self.featureError(error, otherwise: .saveFailed))
            return
        }
        await refresh(stored: .success(changed))
    }

    // MARK: - アプリを離れても続ける（タスク23.3）

    /// 続ける許可を頼む（断られたら何も来ない＝今までどおり背面で止まる）
    /// - Parameters:
    ///   - continuation: この回の「続ける」の状態
    ///   - generation: startScan が呼ばれたときの世代
    private func requestContinuing(_ continuation: SkyScanContinuation, generation: Int) {
        // 知らせが来たときの「今の回」は別の回になっていることがあるので、写した回と世代だけを使う
        continuation.request(
            from: continuing,
            onGranted: { [weak self] in
                guard let self, self.stopGeneration == generation else {
                    // もう止まる途中の回：続けないので、すぐ終わりを返す（要件17.13）
                    continuation.finish(success: false)
                    return
                }
                self.continuesAfterLeaving = true
            },
            onExpired: { [weak self] in
                // 頼みは 1 回の判定に 1 つなので、終わった許可は今の回のもの（終わった回の知らせは、状態の側が捨てる）
                self?.continuesAfterLeaving = false
                guard let self, self.isContinuingInBackground else {
                    // 前面：判定は続け、許可だけを終える（要件17.7）。この後に背面へ回れば止まる
                    continuation.finish(success: false)
                    return
                }
                self.stopAfterExpiring(continuation, generation: generation)
            }
        )
    }

    /// 背面で許可が終わった：判定を止める。終わりは、保存の後に performScan の側が返す（要件17.6）
    private func stopAfterExpiring(_ continuation: SkyScanContinuation, generation: Int) {
        guard stopGeneration == generation else {
            // 中断・OFF でもう止まる途中：止める知らせを出し直さない（最後の知らせの種類を変えないため）
            return
        }
        continuation.isStoppedByExpiry = true
        requestStop(.stop)
        let scanner = scanner
        Task {
            await scanner.stop()
        }
    }

    /// スキャンを 1 回流す（列の中で呼ぶ）。どの道で戻っても、ここで許可の終わりを返し、「始めている」の印を下ろす（要件17.12）
    private func performScan(_ kind: SkyScanKind, generation: Int, continuation: SkyScanContinuation) async {
        await runScan(kind, generation: generation, continuation: continuation)
        // 回し終えた道と、止める知らせで始めなかった道は、もう返している。ここで返るのは、OFF・保存の失敗などの道だけ（2 回目は何もしない）
        continuation.finish(success: false)
        self.continuation = nil
        if continuesAfterLeaving {
            continuesAfterLeaving = false
        }
        endScanAttempt()
    }

    // MARK: - スキャンの本体（タスク14.3）

    /// スキャンの本体（列の中で呼ぶ）。await のたびと、スキャンを始めた直後に世代を見る
    /// - Parameters:
    ///   - kind: スキャンの種類
    ///   - generation: startScan が呼ばれたときの世代
    ///   - continuation: この回の「続ける」の状態（済んだ枚数を数え、保存の後に終わりを返す・タスク23.3）
    private func runScan(_ kind: SkyScanKind, generation: Int, continuation: SkyScanContinuation) async {
        // 並んで待つ間に止める知らせが来ていたら始めない
        if await abandonIfStopped(since: generation, finishing: continuation) {
            return
        }
        let loaded = await readState()
        if await abandonIfStopped(since: generation, finishing: continuation) {
            return
        }
        var stored: SkyAlbumStoreState
        switch loaded {
        case let .success(value):
            stored = value
        case let .failure(error):
            // 読めない記録では始めない（P9）
            fail(error)
            return
        }
        guard stored.settings.isEnabled, permission.currentStatus() == .authorized, Self.canStart(kind, after: stored) else {
            // OFF・全写真でない・種類が合わない：始めない（失敗ではないので計測は送らない）。表示だけ今に合わせる
            await refresh(stored: .success(stored))
            return
        }

        // 判定の版を、初回の印を書く前に読む（初めてのときは、ここでスキャンが判定を組む・タスク15.1）。
        // 印を書いた後で読むと、組めなかった回に印の書き込みだけが残るため。組めなかった回は記録に何も書かない（利用者が決めた）
        let versionRead = await Self.attempt { try await self.scanner.classifierVersion() }
        if await abandonIfStopped(since: generation, finishing: continuation) {
            return
        }
        let version: SkyClassifierVersion
        switch versionRead {
        case let .success(value):
            version = value
        case let .failure(error):
            await reportClassifierUnavailable(kind, error: Self.featureError(error, otherwise: .classifierUnavailable), stored: stored)
            return
        }

        // 初回で印がまだ無いときだけ、写真の並びを読む前に今の印を書く（差分の起点。並びを読んだ後の変化を取りこぼさない側）
        if kind == .initial, stored.changeToken == nil {
            let tokenRead = await Self.attempt { try await self.history.currentToken() }
            if await abandonIfStopped(since: generation, finishing: continuation) {
                return
            }
            switch tokenRead {
            case let .success(token):
                var changed = stored
                changed.changeToken = token
                let saved = await Self.attempt { try await self.store.commit(SkyRecordBatch(state: changed)) }
                if await abandonIfStopped(since: generation, finishing: continuation) {
                    return
                }
                if case let .failure(error) = saved {
                    fail(Self.featureError(error, otherwise: .saveFailed))
                    return
                }
                stored = changed
            case let .failure(error):
                if let featureError = error as? SkyAlbumError, case .permissionInsufficient = featureError {
                    // 許可が下がった：始めない。表示は今の許可に合わせる
                    await refresh(stored: .success(stored))
                    return
                }
                // 印が読めない：印なしで始める（設計の Error Handling＝差分は全件の突き合わせに切り替える）
            }
        }

        // 写真の並びと記録を読み、規則で対象を決める（版は先に読んだスキャンの判定の版＝記録に付く版と同じ）
        let libraryRead = await Self.attempt { try await self.reader.scanTargets(scope: self.scope) }
        if await abandonIfStopped(since: generation, finishing: continuation) {
            return
        }
        guard case let .success(library) = libraryRead else {
            // 許可が下がった：始めない。表示は今の許可に合わせる
            await refresh(stored: .success(stored))
            return
        }
        let recordsRead = await Self.attempt { try await self.store.records(.all) }
        if await abandonIfStopped(since: generation, finishing: continuation) {
            return
        }
        let records: [SkyPhotoRecord]
        switch recordsRead {
        case let .success(value):
            records = value
        case let .failure(error):
            fail(Self.featureError(error, otherwise: .storeUnreadable))
            return
        }
        let index = Dictionary(records.map { ($0.id, $0) }, uniquingKeysWith: { _, later in later })
        let targets: [SkyPhotoID] = if kind == .rescan {
            SkyAlbumRules.rescanTargets(library: library, records: index, version: version)
        } else {
            SkyAlbumRules.scanTargets(library: library, records: index, version: version)
        }

        let startedAt = uptime()
        let counter = continuation.counter
        counter.setTotal(targets.count)
        let stream = await scanner.start(kind: kind, targets: targets, onPhotoFinished: { counter.photoFinished() })
        // ここから最初の進み具合を待つまで await を挟まない（始めたこと・scanning の表示を、スキャンが流す値より先に出すため）
        if stopGeneration != generation {
            // 始める前に出した止める知らせは、走っていないスキャンには空振りしている。同じ知らせを出し直し、閉じるまで読み捨てる
            // （読み捨てずに次の操作へ進むと、スキャンの最後の保存と次の操作が重なる）
            await reissueStop()
            for await _ in stream {}
            // 流れが閉じた＝スキャンの最後の保存は済んだ。件数の読み直しは写真が多いと長いので、先に終わりを返す（要件17.6・17.12）
            continuation.finish(success: false)
            await refresh(stored: readState())
            return
        }
        logEvent(.scanStarted(kind: kind, totalCount: targets.count))
        lastScan = nil
        // 確定の結果の覚えも、スキャンを始めたら消す（タスク15.7。件数が変わるので前の結果の文を残さない）
        lastApplied = nil
        // 最初の窓が終わるまでスキャンは何も流さないので、始めた形を係が自分で出す
        let first = SkyScanProgress(
            kind: kind, total: targets.count, judged: 0, sky: 0, hold: 0, nonSky: 0, pending: [:], phase: .running
        )
        state = .scanning(first)
        var last: SkyScanProgress?
        for await progress in stream {
            last = progress
            state = .scanning(progress)
        }
        let elapsed = uptime() - startedAt
        // 何も流さずに閉じた（係の外から始めたスキャンが走っていた）ときは、止まったとして閉じる（始めたと終わったを必ず組にする）
        var final = last ?? first
        if last == nil {
            final.phase = .stopped(nil)
        }
        finishScan(final, elapsed: elapsed, continuation: continuation)

        // 初回を回し終えたら、状態の行を読み直して初回スキャン済みを立てる（ほかの項目は今の行のまま）
        guard kind == .initial, final.phase == .completed else {
            // 写真の記録は、流れが閉じる前に保存済み。件数の読み直しは写真が多いと長いので、先に終わりを返す（要件17.12）
            continuation.finish(success: final.phase == .completed)
            await refresh(stored: .success(stored))
            return
        }
        switch await readState() {
        case let .success(value):
            var completed = value
            completed.initialScanCompleted = true
            do {
                try await store.commit(SkyRecordBatch(state: completed))
            } catch {
                fail(Self.featureError(error, otherwise: .saveFailed))
                return
            }
            // 初回スキャン済みを保存した後に返す（先に返すと、OS がアプリを眠らせて保存が残らない恐れがあるため・要件17.12）
            continuation.finish(success: true)
            await refresh(stored: .success(completed))
        case let .failure(error):
            fail(error)
        }
    }

    /// 走り終えた利用者の回の計測を送り、最後の回に入れる
    /// - Parameters:
    ///   - final: 最後の進み具合
    ///   - elapsed: 始めてから閉じるまでの経過（秒。温度の一時停止の時間も入る）
    ///   - continuation: この回の「続ける」の状態（離れたときの 2 つの値を読む・タスク23.7）
    private func finishScan(_ final: SkyScanProgress, elapsed: TimeInterval, continuation: SkyScanContinuation) {
        sendScanFinished(final, elapsed: elapsed, continuation: continuation)
        lastScan = final
    }

    /// 走り終えた回の計測を送る（利用者のスキャンと差分の両方。最後の回には触れない）
    /// - Parameters:
    ///   - final: 最後の進み具合
    ///   - elapsed: 始めてから閉じるまでの経過（秒）
    ///   - continuation: 利用者が始めた回の「続ける」の状態（差分は nil＝離れたときの 2 つの値を持たない）
    private func sendScanFinished(
        _ final: SkyScanProgress, elapsed: TimeInterval, continuation: SkyScanContinuation? = nil
    ) {
        let result: SkyAlbumScanResult = switch final.phase {
        case .completed:
            .completed
        case .pausedByUser:
            .paused
        case .stopped, .running, .pausedThermal:
            // 流れは最後の段階を流してから閉じるので、running と pausedThermal で閉じることは無い（来たら止まったとして送る）
            .stopped
        }
        logEvent(
            .scanFinished(
                kind: final.kind,
                result: result,
                skyCount: final.sky,
                holdCount: final.hold,
                nonSkyCount: final.nonSky,
                pendingCount: final.pending.values.reduce(0, +),
                msPerPhoto: Self.milliseconds(elapsed).flatMap {
                    SkyAlbumMsPerPhoto(elapsedMilliseconds: $0, judgedCount: final.judged)
                },
                ranInBackground: continuation?.counter.ranInBackground == true,
                // 回し終えた後に許可が終わった回や、本機能のエラーで止まった回は、OS に止められた回に入れない
                stoppedByOS: continuation?.isStoppedByExpiry == true && final.phase == .stopped(nil)
            )
        )
        // 本機能のエラーで止まったら sky_album_error も送る（利用者の決定）。中断・背面・OFF（理由なし）は送らない
        if case let .stopped(error?) = final.phase {
            sendError(error)
        }
    }

    /// 判定を組めずに始めなかった（タスク15.1）
    ///
    /// - 記録に何も書かない。表示は今に合わせる（記録は無事なので storeUnavailable にしない＝fail を通さない）
    /// - 止まった理由は最後の回に残す（種類・件数 0・stopped(そのエラー)。文を出すのは画面・タスク15.4）
    /// - sky_album_error（unknown）とログの行（件数 0）を送る。始めていないので、scan_started・scan_finished は送らない
    /// - Parameters:
    ///   - kind: 始めようとしたスキャンの種類
    ///   - error: 本機能のエラー（classifierUnavailable）
    ///   - stored: 始める前に読んだ状態の行（表示を合わせるのに使う。読み直さない）
    private func reportClassifierUnavailable(_ kind: SkyScanKind, error: SkyAlbumError, stored: SkyAlbumStoreState) async {
        lastScan = SkyScanProgress(
            kind: kind, total: 0, judged: 0, sky: 0, hold: 0, nonSky: 0, pending: [:], phase: .stopped(error)
        )
        sendError(error)
        await refresh(stored: .success(stored))
    }

    /// 世代が変わっていたら（止める知らせが来ていたら）、状態の行を読み直して表示を今に合わせ、true を返す
    ///
    /// 計測は送らず、最後の回も変えない。それまでに書いた印は書いたまま。
    /// 件数の読み直しは写真が多いと長いので、続ける許可の終わりは、その前に返す（要件17.12・タスク25.1）
    private func abandonIfStopped(since generation: Int, finishing continuation: SkyScanContinuation) async -> Bool {
        guard stopGeneration != generation else {
            return false
        }
        continuation.finish(success: false)
        await refresh(stored: readState())
        return true
    }

    /// 最後に来た止める知らせを、スキャンにもう一度届ける
    private func reissueStop() async {
        switch lastStopRequest {
        case .pause:
            await scanner.pause()
        case .stop:
            await scanner.stop()
        }
    }

    /// OFF と記録の消去のために、スキャンへ止める知らせを届ける（ここでは待たない。走っていなければ何もしない）
    ///
    /// 届くのを待ってから操作を並べると、待つ間に後から来た操作が先に並び、オフ → オンと押した結果がオフで終わる。
    /// 先に並べ、列の中で届き終わるのを待つ（遅れて届くと、次に始まるスキャンを止めるため）
    private func deliverStop() -> Task<Void, Never> {
        let scanner = scanner
        return Task {
            await scanner.stop()
        }
    }

    /// 世代を進め、止める知らせの種類を覚える（最初の await の前に呼ぶ）
    private func requestStop(_ request: StopRequest) {
        stopGeneration += 1
        lastStopRequest = request
        // 止める途中の写真は判定できずに返るので、背面で判定した分に数えない（タスク23.7）
        continuation?.counter.markStopping()
    }

    /// 記録の失敗で始められなかった・書けなかった：表示を storeUnavailable にし、sky_album_error とログの行を送る
    /// - Parameters:
    ///   - error: 本機能のエラー
    ///   - count: ログの行の件数（写真の数。写真に関係しない失敗は 0・タスク14.5）
    private func fail(_ error: SkyAlbumError, count: Int = 0) {
        state = .storeUnavailable(error)
        sendError(error, count: count)
    }

    /// 本機能のエラーを sky_album_error として送り、ログの行も書く（タスク14.5）。送らない種類（取り消し）は、どちらもしない
    /// - Parameters:
    ///   - error: 本機能のエラー
    ///   - count: ログの行の件数（写真の数。写真に関係しない失敗〔スキャンの停止・作り直し・状態の行など〕は 0）
    private func sendError(_ error: SkyAlbumError, count: Int = 0) {
        guard let reason = SkyAlbumErrorReason(error) else {
            return
        }
        logEvent(.error(reason))
        recordError(error, count)
    }

    /// 背面に回った知らせと、前面に戻る知らせの受け取りを付ける（付いていれば何もしない）
    private func observeBackground() {
        guard backgroundObserver == nil else {
            return
        }
        backgroundObserver = notificationCenter.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil
        ) { [weak self] _ in
            guard let self else {
                return
            }
            // UIApplication はこの知らせを主スレッドで送る。queue: nil なので、送ったスレッド（主スレッド）のままここに来る。
            // 世代を同期で進めるため、主スレッドにいることを確かめて係の中で受ける（主スレッドでなければ落ちる）
            MainActor.assumeIsolated {
                _ = self.handleEnteredBackground()
            }
        }
        foregroundObserver = notificationCenter.addObserver(
            forName: UIApplication.willEnterForegroundNotification, object: nil, queue: nil
        ) { [weak self] _ in
            guard let self else {
                return
            }
            // 上と同じ理由で、主スレッドのまま受ける
            MainActor.assumeIsolated {
                self.handleWillEnterForeground()
            }
        }
    }

    /// 「始めている」の印を下ろし、ほかに使う物が無ければ背面の知らせの受け取りを外す
    private func endScanAttempt() {
        scanInFlight = false
        stopObservingBackgroundIfIdle()
    }

    /// 利用者のスキャンも差分も残っていなければ、背面の知らせの受け取りを外す
    /// （片方の終わりだけで外すと、後ろに並んだもう一方が背面で止まらなくなる・D11）
    /// 背面で続けている印が立っている間も外さない（外すと、前面に戻る知らせが来ず、印が下りなくなる・タスク23.3）
    private func stopObservingBackgroundIfIdle() {
        guard !scanInFlight, diffTickets.isEmpty, !isContinuingInBackground else {
            return
        }
        for observer in [backgroundObserver, foregroundObserver].compactMap({ $0 }) {
            notificationCenter.removeObserver(observer)
        }
        backgroundObserver = nil
        foregroundObserver = nil
    }

    /// この種類のスキャンを、今の状態の行で始めてよいか
    ///
    /// 初回（とその再開）は初回スキャンの前だけ、新しい写真と再スキャンは初回スキャン済みの後だけ。差分は段階1 では始めない
    private static func canStart(_ kind: SkyScanKind, after stored: SkyAlbumStoreState) -> Bool {
        switch kind {
        case .initial:
            !stored.initialScanCompleted
        case .newPhotos, .rescan:
            stored.initialScanCompleted
        case .diff:
            false
        }
    }

    /// 投げる処理の結果を Result にする（await の後で世代を見てから、結果を読むため）
    private static func attempt<T>(_ body: () async throws -> T) async -> Result<T, Error> {
        do {
            return try await .success(body())
        } catch {
            return .failure(error)
        }
    }

    /// 経過の秒をミリ秒の整数にする（無限大・非数・負・大きすぎる値は nil。浮動小数を Int に直すと落ちる値を避ける）
    private static func milliseconds(_ seconds: TimeInterval) -> Int? {
        let value = (seconds * 1000).rounded()
        guard value.isFinite, value >= 0, value < 1e15 else {
            return nil
        }
        return Int(value)
    }

    /// 状態の行を読む（本機能のエラーでないものは storeUnreadable にする）
    private func readState() async -> Result<SkyAlbumStoreState, SkyAlbumError> {
        do {
            return try await .success(store.loadState())
        } catch {
            return .failure(Self.featureError(error, otherwise: .storeUnreadable))
        }
    }

    /// 状態の行の読みの結果と今の許可と消えた覚えから、状態を決める（要れば件数を読む）
    private func refresh(stored: Result<SkyAlbumStoreState, SkyAlbumError>) async {
        // 自動追加の設定は state より先に入れる（件数の画面が出たときに、トグルの向きがそろっているように・タスク21.3）
        if case let .success(value) = stored, isAutoAddEnabled != value.settings.isAutoAddEnabled {
            isAutoAddEnabled = value.settings.isAutoAddEnabled
        }
        switch SkyAlbumStateStep.decide(stored: stored, authorization: permission.currentStatus(), missingAlbumID: missingAlbumID) {
        case let .decided(decided):
            // 途中かどうかは state より先に入れる（初回の前の画面が出たときに、ボタンがそろっているように・タスク23.5）。
            // この状態になるのは ON を保存した後だけなので、読んでも新しい置き場はできない
            var unfinished = false
            if case .readyForInitialScan = decided {
                unfinished = await (try? store.counts(omitting: unreachableExclusions))?.hasJudged ?? false
            }
            if hasUnfinishedInitialScan != unfinished {
                hasUnfinishedInitialScan = unfinished
            }
            state = decided
        case .readCounts:
            do {
                state = try await .idle(store.counts(omitting: unreachableExclusions))
            } catch {
                state = .storeUnavailable(Self.featureError(error, otherwise: .storeUnreadable))
            }
        case .readCountsAlbumMissing:
            do {
                state = try await .albumMissing(store.counts(omitting: unreachableExclusions))
            } catch {
                state = .storeUnavailable(Self.featureError(error, otherwise: .storeUnreadable))
            }
        }
    }

    /// 操作を列に並べ、前の操作が終わってから流す（呼ばれた順に 1 つずつ）。終わるまで待つ
    private func enqueue(_ operation: @escaping @MainActor () async -> Void) async {
        await schedule(operation).value
    }

    /// 操作を列に並べ、終わるまで待って、その結果を返す（作り直しのように、画面へ結果を返す操作に使う・タスク14.4）
    ///
    /// 並べ方は schedule と同じ（前の操作を待ってから流す）。次の操作が待つのは、この操作の終わり
    private func enqueueReturning<Value: Sendable>(_ operation: @escaping @MainActor () async -> Value) async -> Value {
        await scheduleReturning(operation).value
    }

    /// 結果を返す操作を列に並べ、並べた Task を返す（待たない）。待つ前に次の操作を並べたいときに使う（タスク20.1 の段 3）
    private func scheduleReturning<Value: Sendable>(_ operation: @escaping @MainActor () async -> Value) -> Task<Value, Never> {
        let previous = lastOperation
        let task = Task<Value, Never> { @MainActor in
            await previous?.value
            return await operation()
        }
        lastOperation = Task { @MainActor in
            _ = await task.value
        }
        return task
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

    /// 記録を、スキャンと同じ読みの写真の並び（新しい順）で引き直す（タスク15.6）
    ///
    /// ライブラリに無い記録（消した・非表示にした写真）は落ちる。確認の画面（タスク15.6）と追加の確定（タスク15.7）の両方が、
    /// これで写真と並びを決める（画面に出した写真と、確定で加える・除外にする写真を同じにする）
    /// - Parameters:
    ///   - records: 記録の全部
    ///   - library: スキャンの範囲の写真（新しい順。SkyPhotoLibraryReading.scanTargets の結果）
    /// - Returns: library の並びの記録（記録の無い写真は飛ばす）
    private static func inLibraryOrder(_ records: [SkyPhotoRecord], library: [SkyPhotoID]) -> [SkyPhotoRecord] {
        let index = Dictionary(records.map { ($0.id, $0) }, uniquingKeysWith: { _, later in later })
        return library.compactMap { index[$0] }
    }

    /// 確認の候補か（関係なし・判定が空か保留。規則の reviewList と同じ絞り方を 1 枚に当てる＝絞り方を 2 か所に書かない）
    private static func isReviewCandidate(_ record: SkyPhotoRecord) -> Bool {
        let review = SkyAlbumRules.reviewList([record])
        return !review.sky.isEmpty || !review.hold.isEmpty
    }

    /// 記録を、確認の画面に出す 1 枚にする
    private static func candidate(_ record: SkyPhotoRecord) -> SkyReviewCandidate {
        SkyReviewCandidate(id: record.id, choice: record.reviewChoice)
    }
}
