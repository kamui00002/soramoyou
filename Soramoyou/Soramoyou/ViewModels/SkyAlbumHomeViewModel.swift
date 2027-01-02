//
//  SkyAlbumHomeViewModel.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの最初の画面の状態（Kiro sky-photo-auto-album タスク15.1 の後半・タスク15.2・タスク15.3・タスク15.4・
//  タスク15.5・タスク15.8・要件3.2・3.3・3.6〜3.9・4.1・4.2・4.5・4.6・4.7・4.9・4.10・4.12・5.1・5.4〜5.6・5.8・5.11・5.12・
//  5.14・6.4・8.8・8.13・8.22・9.1・9.11・10.7・12.4・12.5・12.7・12.9）
//
//  - 画面に出すものは 10 こ：読み込み中・説明の画面・許可の画面・初回の前の画面・件数の画面・押した後の準備・スキャン中・
//    記録が読めない画面・アルバムが消えた画面・仮の表示（Display）
//    - 読み込み中：係がまだ off で、この画面が開いたときの読みを終えていない間（2026-12-04 の問3 で利用者が決めた）
//    - 説明の画面：読み終えて off のとき（ON の操作より先に説明を出す・要件3.3。既定は OFF・要件3.2）
//    - 許可の画面：係が needsPermission のとき（タスク15.2）。未決定は理由の画面（OS の許可の画面の前に理由を出し、
//      「続ける」でだけ求める・要件4.1・4.2）、限定・拒否・制限はそれぞれの使えない画面（要件4.6・4.7・4.9・4.10）。
//      全写真は係の決め方では needsPermission にならないので、来たら仮の表示にする（安全側）
//    - 初回の前の画面：係が readyForInitialScan のとき（タスク15.3）。案内と「写真をスキャン」・「オフにする」（要件5.1・5.2）。
//      最後の回が初回の中断・止まった回なら、題（「中断しました」・「判定を止めました」）・止まった理由の文・この回の件数・
//      「再開」を出す（タスク15.4・要件5.6・5.8・4.12・12.7）。判定を組めなかった回なら、理由の文を先頭に足し、操作は
//      「写真をスキャン」のまま（始めていないので「再開」にしない）。低電力モードの間は、低電力の知らせの行を足す（要件12.5）
//    - 件数の画面：係が idle のとき（タスク15.3）。記録の今の件数（この回の件数ではない）と「新しい写真を判定」・
//      「オフにする」・「記録を消す」（要件4.5・5.14・6.4・3.8・3.9）。最後の回が回し終えていれば、題に「判定が終わりました」を出す
//      （要件5.12）。中断・止まった回なら、題と理由の文と「再開」の案内を足し、「新しい写真を判定」を「再開」に替える（タスク15.4）
//    - 押した後の準備：「写真をスキャン」・「新しい写真を判定」・「再開」を押してから、係の状態が次に流れてくるまで（タスク15.4）。
//      係は始める前に状態の行・判定の組み立て・写真の並び・記録を待つので、その間に 2 回目を押させない（係は 2 回目を黙って捨てる）
//    - スキャン中：係が scanning のとき（タスク15.4・要件5.4・5.5）。この回の件数と「中断」・「オフにする」。温度で一時止めている間は、
//      その理由の文を先頭に出す（要件12.4）
//    - 記録が読めない画面：係が storeUnavailable のとき（タスク15.4）。理由の文と、読めない記録だけ「記録を消す」（要件12.7 の
//      空き容量の不足では記録の消去を勧めない＝文言の errorStorageFull の注）
//    - アルバムが消えた画面：係が albumMissing のとき（タスク15.8・要件8.8・8.22）。題と説明の文と「アルバムを作り直す」・
//      「オフにする」・「記録を消す」。作り直しは係の recreateAlbum を 1 回だけ呼び（作り直しの間の 2 回目は呼ばない）、窓に出す失敗
//      （許可の不足・作る口の失敗・取り消し）だけを recreateFailure に持つ。記録の失敗は係が storeUnavailable にして画面ごと替わり、
//      記録に ID が無い（albumMissing）は失敗ではないので、どちらも窓を出さない（係の recreateInQueue と同じ分け方・Claudeが決めた）
//    - 仮の表示：needsPermission(全写真)（係の決め方では来ない。来たら安全側）だけ（タスク15.8 でアルバムが消えたを外した）
//  - 初回の前の画面・件数の画面・スキャン中・記録が読めない画面の中身（題・並べる行・操作）も、入出力の無い関数
//    （readyContent・overviewContent・scanningContent・storeUnavailableContent）で決める（タスク15.3・タスク15.4。どの件数・理由・
//    注を出すかを、件数の表のテストと陽性対照で確かめるため）
//    - 件数の画面の行：空・保留・空ではない・判定できなかった（この 4 つは 0 枚でも出す）／判定できなかった理由ごとの件数
//      （1 枚以上の理由だけ・iCloud・読み込み・許可・途中の順）／判定できなかった写真が 1 枚以上なら、次にもう一度試すことの文／
//      iCloud にだけある写真が 1 枚以上なら、その注／まだ確かめていない写真（1 枚以上のとき）／オフにしても残ることの文（名前つき）。
//      0 枚の合計の行を出すこと・注を出す条件はタスク15.3 で Claudeが決めた
//    - この回の件数の行（スキャン中と、初回の前の中断・止まった後）：対象の写真・判定した写真・空・保留・空ではない・
//      判定できなかった（この 6 つは 0 枚でも出す）／判定できなかった理由ごとの件数（1 枚以上の理由だけ・件数の画面と同じ順）。
//      行の並び（理由の文を先頭・低電力の行を「再開」の案内の前・「再開」の案内を最後）はタスク15.4 で Claudeが決めた
//    - 候補の確認と除外の一覧への入口は、行き先の画面と一緒にタスク15.6・タスク15.8 で足した（2026-12-05 の問3 で利用者が決めた）。
//      候補の確認への入口はタスク15.6 で足した：件数の画面で、まだ確かめていない写真が 1 枚以上のときだけ、どの終わり方でも
//      操作の先頭に置く（案で利用者が承認した。先頭に置くこととボタンの見た目は Claudeが決めた）。押した後は画面が確認の画面へ進む
//      （この ViewModel は何もしない）
//      追加済みと除外の一覧への入口はタスク15.8 で足した：件数の画面で、追加済み（手でも自動でも）が 1 枚以上なら「アルバムに入れた写真」、
//      除外が 1 枚以上なら「アルバムに入れない写真」を、先頭のスキャンの操作（「新しい写真を判定」か「再開」）の後ろに置く
//      （0 枚の一覧に入らせない。置き場所と出す条件は Claudeが決めた）。押した後は画面が一覧の画面へ進む（この ViewModel は何もしない）
//      「もう一度ぜんぶ判定する」は、版が上がったときだけ知らせと一緒に出す（問1 で利用者が決めた・タスク15.5 で足した）
//  - 件数の画面に足すもの（overviewExtras・タスク15.5・要件8.13・10.7・12.5・12.9）：判定のしかたが新しくなった知らせと
//    「もう一度ぜんぶ判定する」・低電力の知らせ・アルバムの今の名前・記録の大きさ。表示（Display）の形は変えず、@Published の
//    別の持ち物にする。名前は係が読んだ名前だけ（アルバムの無い端末に、設定の決まった名前を「今の名前」として出さない）
//    - 添え物（記録の大きさと、ほかの版で判定した写真があるか）は、係の overviewDetails で読む。時機は、開いたときの読みが終わった所で
//      件数なら 1 回、その後は、係の状態が件数でない状態から件数に替わったとき（スキャンの後・オンにした後など）だけ。
//      開いたときの読みが終わるまでは替わっても読まず、件数のまま件数が変わっただけでも読まない。件数でなくなったら前の答えを捨てる
//      （時機と捨てることは Claudeが決めた）
//    - 限り：判定し直せなかった写真が残ると、開き直した後・新しい写真を判定した後・オフにしてオンに戻した後に、また知らせが出る。
//      許可を求め直して件数の画面に戻ったときは、開き直すまで名前の行が出ない
//  - 件数の画面のボタンを出してよいか（actionsReady・2026-12-18 の画面の直し・利用者が「ボタンだけ後から出す」を選んだ）：添え物と
//    オンに戻した後の今の名前は件数の画面が出た後に届き、行が足されてボタンが下へずれる（2026-12-16 の実機で押し間違えた）。
//    添え物の読みを始めたら下ろし、返ったら（答えが nil でも）立てる。オンにした後の比較・画面を出したまま戻ったときの比較（⑥）の
//    間も下ろしたまま。件数から件数への流れでは
//    読まないので下ろさない。画面は下りている間、ボタンの場所に回る印を出す（件数の行は待たずに出す＝問3 は変えない）
//  - 最後の回（係の lastScan）は、次の回を始めたとき・オフ・記録の消去で消え、記録には残らない（アプリを閉じると消える）。
//    画面を開き直しても、消えるまでは出る。初回の途中で止めた後にアプリを開き直すと、初回の前の画面（案内と「写真をスキャン」）に
//    戻る（係は初回スキャン済みの印で分けるので、初回の途中では件数の画面にならない・2026-12-05 夜の問1 で利用者が決めた）
//  - 「再開」は、止まった回と同じ種類で係の startScan を呼ぶ（係の規則が続きだけを対象にする）。種類はボタンが持ち（resume(種類)）、
//    画面はそれをそのまま渡す（表で、出す種類を確かめるため・タスク15.4 で Claudeが決めた）
//  - 押した後の印は、係の状態が次に流れてきたときに下ろす（最後の回の流れでは下ろさない。係は始める直前に最後の回を消して流すので、
//    それで下ろすとスキャン中の前に「写真をスキャン」が戻る）。係の出口はどれも状態を流す（読んだだけ・タスク15.4）。
//    係の列に先の操作（開いたときの比較など）が並んでいると、その操作の状態で印が下り、スキャンが始まる前に画面が戻ることがある（限り）
//  - 低電力モードの値は、係の needsLowPowerNotice を決め直すたびに読む（初回の前の画面は before: .initial。件数の画面は
//    before: .rescan で、再スキャンを始められる操作があるときだけ行に出す＝タスク15.5。画面に 1 行で出すことは 2026-12-05 夜の
//    問2 で利用者が決めた）。切り替えは端末の状態の部品の知らせ（events）で受けて決め直す
//    - OS の低電力の知らせは global queue で届く（SDK の NSProcessInfo.h）。係の購読のように MainActor.assumeIsolated で受けると、
//      メインの外で落ちる。部品の流れ（AsyncStream）を、この ViewModel の init で作った Task（メインアクターを継ぐ）で読むので、
//      送り手のスレッドに左右されない
//    - 流れは、最初の表示を決める（低電力を読む）より先に取る（部品の決まり：先に流れ、後で読む）。Task は self を弱く持ち、
//      deinit で止める（止めると部品が OS の知らせの受け取りを外す）
//  - 許可の画面の中身（題・並べる文・操作）は、入出力の無い関数（permissionContent）で決める。画面は返った値を順に並べるだけ
//    （どの理由を出すか・設定アプリの操作を出すか・「続ける」を出すかを、表のテストと陽性対照で確かめるため。
//    制限はシミュレーターで作れない見込みなので、ここでしか確かめられない・タスク15.2 の案）
//  - 許可の画面 4 つとも、下に「オフにする」を置く（2026-12-05 の問1 で利用者が決めた）
//  - 「続ける」は係の requestPermissionFromExplanation を呼ぶだけ（求めるかは係が決める＝ON・未決定のときだけ・タスク14.2）。
//    設定アプリから戻ったときに表示を今に合わせるのは、タスク16.2 の復帰の処理（2026-12-05 の問2 で利用者が決めた）
//  - 係がもう off 以外を持っていれば、読みの終わりを待たずに出す（問3。開いたときの読みは走っているスキャンの後ろに並び、
//    スキャンは温度の一時停止で終わりが無いこともあるので、待って表示を止めない＝タスク14.3・14.4 の申し送り）
//  - 開いたときは係の refreshOnOpen を 1 回だけ呼ぶ（タスク14.4 の申し送り。この ViewModel が生きている間に 1 回）。
//    ただし、画面を出したままアプリが裏から戻ったときは、もう 1 回呼ぶ（refreshAfterReturn・2026-12-18 の画面の直し⑥・利用者が選んだ。
//    写真アプリでアルバムを消して戻ったときに、開き直さずに気づくため。開いたときの読みが終わる前は呼ばない）
//  - 表示（display）と名前（albumName）は、計算で出さず @Published の持ち物にし、係の $state・$albumTitle の購読で書き直す。
//    計算プロパティにすると、係が変わっても画面に知らせが届かず描き直されない（テストは計算を読むので緑のまま）ため
//  - 名前の文に渡す名前は、係の今の名前（写真アプリでの名前・要件8.13）があればそれ、無ければ設定の決まった名前
//    （設計の「アルバムがまだ無いときに渡す名前は画面のタスクで決める」の答え）
//  - 確定の結果（lastApplied・タスク15.7）も @Published の持ち物にし、係の $lastApplied の購読で書き直す。件数の画面は、
//    これが 1 枚以上なら行の一番先頭に「N枚の写真を…入れました。…」を出す（確認の画面は成功したら閉じる＝問3）
//  - 本番の係（SkyAlbumCoordinator.shared）に触るのは、引数なしの init の中だけ。画面は @StateObject の
//    autoclosure でこの init を呼ぶので、設定画面を開いただけでは係を作らない（NavigationLink は行き先の画面の
//    init を設定画面の描画のたびに呼ぶため）
//

import Combine
import Foundation

/// 空写真の自動アルバムの最初の画面の状態（タスク15.1・タスク15.2・タスク15.3・タスク15.4）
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
        /// 初回の前の画面（係が readyForInitialScan・タスク15.3）。ending は最後の回の終わり方（初回の中断・止まった・
        /// 組めなかった回。ほかは nil）、lowPower は低電力の知らせの行を出すか（タスク15.4）
        case readyToScan(ending: ScanEnding?, lowPower: Bool)
        /// 件数の画面（係が idle・タスク15.3）。件数は記録の今の件数、ending は最後の回の終わり方（無ければ nil・タスク15.4）
        case overview(SkyRecordCounts, ending: ScanEnding?)
        /// 押した後の準備（「写真をスキャン」・「新しい写真を判定」・「再開」を押してから、係の状態が次に流れてくるまで・タスク15.4）
        case starting
        /// スキャン中（係が scanning。中身はこの回の進み具合・タスク15.4）
        case scanning(SkyScanProgress)
        /// 記録が読めない・書けない（係が storeUnavailable。中身はその理由・タスク15.4）
        case storeUnavailable(SkyAlbumError)
        /// アルバムが消えた画面（係が albumMissing・タスク15.8。中身は albumMissingContent で決める）
        case albumMissing
        /// 仮の表示（needsPermission(全写真)。係の決め方では来ない）
        case provisional
    }

    /// 最後の回の終わり方（係の lastScan の段階から写す・タスク15.4）
    enum ScanEnding: Equatable {
        /// 回し終えた（件数の画面の題「判定が終わりました」・要件5.12）
        case finished
        /// 利用者が中断した（中身はその回の最後の進み具合・要件5.6）
        case paused(SkyScanProgress)
        /// 止まった（中身はその回の最後の進み具合。理由は段階 stopped(エラー) から引く＝二重に持たない）
        case stopped(SkyScanProgress)
        /// 判定を組めずに始めなかった（タスク15.1。始めていないので「再開」にしない）
        case classifierUnavailable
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

    /// 初回の前の画面・件数の画面・スキャン中・記録が読めない画面に並べる行（タスク15.3・タスク15.4）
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
        /// 数とアルバムの名前を含む文（SkyAlbumCopy.text(_:count:albumName:)。名前は画面が ViewModel の albumName を渡す・タスク15.7）
        case countAlbumText(SkyAlbumCopy.CountAlbumKey, Int)
        /// 見出しと値の行（見出しは SkyAlbumCopy.text(_ key:)、値はそのまま出す文。アルバムの今の名前と記録の大きさ・タスク15.5）
        case labeledValue(SkyAlbumCopy.Key, String)
    }

    /// 初回の前の画面・件数の画面・スキャン中・記録が読めない画面の操作（タスク15.3・タスク15.4）
    enum ScanAction: Hashable {
        /// 「写真をスキャン」（初回・要件5.1）
        case scan
        /// 「新しい写真を判定」（初回の後・要件5.14）
        case newPhotos
        /// 「中断」（スキャン中・要件5.5・5.6）
        case pause
        /// 「再開」（止まった回と同じ種類で始め直す・要件5.8。種類はその回の種類）
        case resume(SkyScanKind)
        /// 「オフにする」（要件3.6・3.7）
        case disable
        /// 「この端末の判定の記録を消す」（確定の確認を挟む・要件3.8・3.9）
        case erase
        /// 「アルバムに入れる写真を確かめる」（候補の確認の画面への入口・要件5.12・タスク15.6。画面は押すと確認の画面へ進む）
        case review
        /// 「アルバムを作り直す」（アルバムが消えた画面・要件8.8・タスク15.8）
        case recreate
        /// 「アルバムに入れた写真」（追加済みの一覧の画面への入口・要件9.1・タスク15.8。画面は押すと一覧の画面へ進む）
        case addedList
        /// 「アルバムに入れない写真」（除外の一覧の画面への入口・要件9.11・タスク15.8。画面は押すと一覧の画面へ進む）
        case excludedList
        /// 「もう一度ぜんぶ判定する」（再スキャン・要件10.7・タスク15.5。知らせの文と必ず一緒に出す）
        case rescan
        /// 自動追加のスイッチ（要件3.8・11.1・タスク21.4）。オン・オフの値は isAutoAddEnabled が持つ。
        /// ここに値を入れないのは、画面が操作の値そのものを目印に並べるため（値が変わると、別の部品として作り直される）
        case autoAdd
        /// 「もう一度」（記録が読めない・書けない画面で、記録を読み直す・2026-12-27 に利用者が選んだ）
        case retry
    }

    /// 件数の画面に、件数の後から足すもの（タスク15.5・要件8.13・10.7・12.5・12.9）。表示（Display）の形は変えず、確定の結果と同じく
    /// 別の持ち物で渡す
    struct OverviewExtras: Equatable {
        /// 判定のしかたが新しくなった知らせと「もう一度ぜんぶ判定する」を出すか（offersRescan が決める。文がボタンを名指しするので、
        /// 1 つの値で一緒に出し入れする）
        let offersRescan: Bool
        /// 再スキャンの前の低電力の知らせが要るか（係の needsLowPowerNotice(before: .rescan)。行に出すのは、再スキャンを始められる
        /// 操作があるときだけ＝overviewContent が決める）
        let lowPower: Bool
        /// 「写真」アプリでのアルバムの今の名前（係が読んだ名前。無ければ nil で、行を出さない。設定の決まった名前は入れない）
        let albumTitle: String?
        /// 端末の記録の大きさ（バイト。読めるまでは nil で、行を出さない）
        let storageBytes: Int64?
        /// 自動追加のスイッチを出すか（要件11.2・11.11・11.12・タスク21.4）。添え物を読めるまでは false（分からない間は出さない）
        let offersAutoAdd: Bool
    }

    /// 初回の前の画面・件数の画面・スキャン中・記録が読めない画面の中身（画面はこの順に並べる・タスク15.3・タスク15.4）
    struct ScanContent: Equatable {
        /// 題のキー（nil なら題を出さない。ナビの題が本機能の名前）
        let title: SkyAlbumCopy.Key?
        /// 並べる行（この順）
        let lines: [ScanLine]
        /// 行の下に並べる操作（この順）
        let actions: [ScanAction]
    }

    // MARK: - Properties

    /// 今出すもの（係の状態と最後の回の写しと、開いたときの読みが終わったかと、低電力と、押した後の印で決める）
    @Published private(set) var display: Display

    /// 名前の文に渡すアルバムの名前（係の今の名前、無ければ設定の決まった名前）
    @Published private(set) var albumName: String

    /// 係の最後の確定でアルバムに入っている写真の数（タスク15.7・要件8.20。件数の画面の先頭に結果の文を出す。nil なら出さない）。
    /// 作ったときに係から写し、あとは係の $lastApplied の購読で流れてきた値で書き直す（最後の回と同じ写し方）
    @Published private(set) var lastApplied: Int?

    /// 件数の画面に足すもの（知らせとボタン・低電力・アルバムの今の名前・記録の大きさ・タスク15.5）。決める口は redecideExtras の 1 つ
    @Published private(set) var overviewExtras: OverviewExtras

    /// 記録の消去の失敗（画面が失敗の窓を出す。nil なら出さない・タスク15.3）。
    /// 失敗すると係は storeUnavailable になって件数の画面ごと消えるので、表示と別に持つ
    @Published private(set) var eraseFailure: SkyAlbumError?

    /// 作り直しの失敗（画面が失敗の窓を出す。nil なら出さない・タスク15.8）。窓に出す失敗だけを持つ（recreateAlert で絞る）
    @Published private(set) var recreateFailure: SkyAlbumError?

    /// 作り直しの間か（押してから係が返るまで。アルバムが消えた画面のボタンを押せなくする・タスク15.8）
    @Published private(set) var isRecreating = false

    /// 「もう一度」の読み直しの間か（画面はボタンの代わりに回る印を出す。同じ失敗がまた返ると画面が変わらず、押しても
    /// 効いていないように見えるため・2026-12-27 に Claudeが決めた）
    @Published private(set) var isRetrying = false

    /// 件数の画面のボタンを出してよいか（2026-12-18 の画面の直し・利用者が「ボタンだけ後から出す」を選んだ）。
    /// 添え物（記録の大きさ・判定のしかたが新しくなった知らせ）と、オンに戻した後のアルバムの今の名前は、件数の画面が出た後に届き、
    /// 札の行が増えてボタンが下へずれる（押したつもりと別のボタンを押す元）。届くまで、画面はボタンの場所に回る印を出す
    /// （件数の行は待たずに出す＝問3 は変えない）。決める口は redecideExtras の 1 つ
    @Published private(set) var actionsReady = false

    /// 自動追加のスイッチの向き（要件11.1・タスク21.4）。係の値の写しで、切り替えの間だけは押した向き
    @Published private(set) var isAutoAddEnabled: Bool

    /// 初回スキャンの途中の記録があるか（係の値の写し。初回の前の画面が「再開」を出すため・要件17.20・タスク23.5）
    @Published private(set) var hasUnfinishedInitialScan: Bool

    /// 今の回が、アプリを離れてもしばらく続くか（係の値の写し。スキャン中の画面の文を選ぶ・要件17.15・タスク23.6）
    @Published private(set) var continuesAfterLeaving: Bool

    /// 自動追加の切り替えを保存している間か（画面はスイッチだけを押せなくする・タスク21.4）
    @Published private(set) var isSavingAutoAdd = false

    /// 本機能の係
    private let coordinator: SkyAlbumCoordinator
    /// 設定の決まった名前（アルバムがまだ無いとき・係がまだ読んでいないときに使う）
    private let configuredAlbumTitle: String
    /// 係の状態の写し（作ったときに係から写し、あとは購読で流れてきた値だけで書き直す・タスク15.3）
    private var followedState: SkyAlbumFeatureState
    /// 係の最後の回の写し（followedState と同じ写し方・タスク15.3）
    private var followedLastScan: SkyScanProgress?
    /// 係の今の名前の写し（設定の決まった名前と混ぜる前の値。無ければ nil。followedState と同じ写し方・タスク15.5）
    private var followedAlbumTitle: String?
    /// 係が読んだ添え物（記録の大きさと、ほかの版で判定した写真があるか）。まだ読めていない・件数の画面でないときは nil（タスク15.5）
    private var details: SkyOverviewDetails?
    /// 最後に始めた添え物の読みの Task（画面は待たない。テストはこれで終わりを待つ・タスク15.5）
    private(set) var detailsTask: Task<Void, Never>?
    /// 最後に始めた添え物の読みが返ったか（読みを始めたら下ろし、返ったら答えが nil でも立てる・2026-12-18 の画面の直し）
    private var detailsSettled = false
    /// 走っている比較の数（「オンにする」の後の比較と、画面を出したまま戻ったときの比較。終わるまで件数の画面のボタンを出さない・
    /// 2026-12-18 の画面の直し②⑥）
    private var comparesInFlight = 0
    /// 開いたときの読みが終わったか
    private var hasLoaded = false
    /// 押した後の印（スキャンを始める操作で立て、係の状態が次に流れてきたときに下ろす・タスク15.4）
    private var awaitingScanStart = false
    /// 開いたときの読みを待つ Task（2 回目の open は、これを返すだけにする）
    private var openTask: Task<Void, Never>?
    /// 走っている作り直しの Task（作り直しの間の 2 回目は、これを返すだけにする・タスク15.8）
    private var recreateTask: Task<Void, Never>?
    /// 走っている「もう一度」の Task（読み直しの間の 2 回目は、これを返すだけにする）
    private var retryTask: Task<Void, Never>?
    /// 走っている自動追加の切り替えの Task（切り替えの間の 2 回目は、これを返すだけにする・タスク21.4）
    private var autoAddTask: Task<Void, Never>?
    /// 低電力の切り替えの知らせを読む Task（deinit で止める・タスク15.4）
    private var lowPowerTask: Task<Void, Never>?
    /// 係の購読
    private var subscriptions: Set<AnyCancellable> = []

    // MARK: - Init

    /// 本番の係と、今の端末の設定の決まった名前と、本物の端末の状態の部品で作る（画面が @StateObject の autoclosure で呼ぶ）
    convenience init() {
        self.init(
            coordinator: .shared,
            configuredAlbumTitle: SkyAlbumConfiguration.current.albumTitle,
            conditions: SystemDeviceConditions()
        )
    }

    /// 係と設定の決まった名前と端末の状態の部品で作る（係の記録の口は呼ばない。読むのは open から。
    /// 作るときに読むのは、係が持っている今の値と低電力モードだけ）
    /// - Parameters:
    ///   - coordinator: 本機能の係（テストは偽物の部品で組んだ係を渡す）
    ///   - configuredAlbumTitle: 設定の決まった名前
    ///   - conditions: 低電力の切り替えの知らせを受ける端末の状態の部品（本番は SystemDeviceConditions。テストは係と同じ偽物）
    init(coordinator: SkyAlbumCoordinator, configuredAlbumTitle: String, conditions: any SkyDeviceConditionsProviding) {
        self.coordinator = coordinator
        self.configuredAlbumTitle = configuredAlbumTitle
        // 低電力の知らせの流れを、最初の表示を決める（低電力を読む）より先に取る（部品の決まり：先に流れ、後で読む。
        // 逆の順だと、読んでから流れを取るまでの間の切り替えを落とす）。Task の中で取ると、走り出す前の知らせを落とす
        let lowPowerEvents = conditions.events()
        // 状態と最後の回は、ここで 1 回だけ係から写す（あとは購読で流れてきた値だけで書き直し、係を読み直さない）
        followedState = coordinator.state
        followedLastScan = coordinator.lastScan
        display = Self.decideDisplay(
            state: coordinator.state,
            lastScan: coordinator.lastScan,
            hasLoaded: false,
            lowPower: coordinator.needsLowPowerNotice(before: .initial),
            awaitingStart: false
        )
        albumName = Self.decideAlbumName(current: coordinator.albumTitle, configured: configuredAlbumTitle)
        // 確定の結果の覚えも、ここで 1 回だけ係から写す（確認の画面から戻った後・入り直した後に結果の文を出すため・タスク15.7）
        lastApplied = coordinator.lastApplied
        // 自動追加の向きも写す（係がまだ記録を読んでいなければ、係の最初の値＝オフ・タスク21.4）
        isAutoAddEnabled = coordinator.isAutoAddEnabled
        hasUnfinishedInitialScan = coordinator.hasUnfinishedInitialScan
        continuesAfterLeaving = coordinator.continuesAfterLeaving
        // 件数の画面に足すもの（タスク15.5）。添え物はまだ読んでいないので、知らせと大きさは無し。名前は係がもう読んでいれば出す
        followedAlbumTitle = coordinator.albumTitle
        overviewExtras = Self.decideExtras(
            details: nil,
            lastScan: coordinator.lastScan,
            lowPower: coordinator.needsLowPowerNotice(before: .rescan),
            albumTitle: coordinator.albumTitle
        )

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
        // 確定の結果の覚えも追う（タスク15.7。入る・消えるの両方を、流れてきた値で写す）
        coordinator.$lastApplied
            .dropFirst()
            .sink { [weak self] applied in
                MainActor.assumeIsolated {
                    self?.lastApplied = applied
                }
            }
            .store(in: &subscriptions)
        // 自動追加の向きも追う（記録を読めたとき・消したときに変わる・タスク21.4）
        coordinator.$isAutoAddEnabled
            .dropFirst()
            .sink { [weak self] enabled in
                MainActor.assumeIsolated {
                    self?.follow(isAutoAddEnabled: enabled)
                }
            }
            .store(in: &subscriptions)
        // 途中の記録があるかも追う（係は状態より先に入れるので、画面が替わる前に届く・タスク23.5）
        coordinator.$hasUnfinishedInitialScan
            .dropFirst()
            .sink { [weak self] unfinished in
                MainActor.assumeIsolated {
                    self?.hasUnfinishedInitialScan = unfinished
                }
            }
            .store(in: &subscriptions)
        // 続ける許可が渡った・終わったのも追う（判定の途中で替わる・タスク23.6）
        coordinator.$continuesAfterLeaving
            .dropFirst()
            .sink { [weak self] continues in
                MainActor.assumeIsolated {
                    self?.continuesAfterLeaving = continues
                }
            }
            .store(in: &subscriptions)

        // 低電力の切り替えの知らせで決め直す（タスク15.4）。OS の知らせは global queue で届くが、この Task は init の
        // メインアクターを継ぐので、流れの値はメインで受ける（MainActor.assumeIsolated を使わない）。
        // self は弱く持つ（強く持つと deinit が来ず、流れも OS の知らせの受け取りも外れない）
        lowPowerTask = Task { [weak self] in
            for await event in lowPowerEvents {
                // 温度とメモリの警告は、スキャンが受けて係の状態で届くので、ここでは見ない
                guard case .lowPowerChanged = event else {
                    continue
                }
                self?.redecide()
            }
        }
    }

    deinit {
        // 低電力の知らせを読むのをやめる（部品は流れの終わりで OS の知らせの受け取りを外す）
        lowPowerTask?.cancel()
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
    ///
    /// オンにして件数の画面になったら、開いたときと同じ比較（係の refreshOnOpen）をもう 1 回呼んで待つ（タスク15.5・要件8.13。
    /// 開いたときの比較はオフのまま済んでいるので、呼ばないとアルバムの今の名前が読まれない・案で利用者が承認した）。
    /// オフの間に写真アプリで外した写真は、このとき除外になる。件数の画面にならなかったとき（オンを保存できなかった・許可が足りない・
    /// 初回の前）は呼ばない。保存できなかったときに呼ぶと、比較が状態の行を読み直し、記録に書けない画面が説明の画面に戻るため
    ///
    /// 比較が終わるまで、件数の画面のボタンを出さない（比較で今の名前が届くと、名前の行が足されてボタンが下へずれるため・
    /// 2026-12-18 の画面の直し）。件数の画面にならなかったときも、返るときに数を戻して決め直す
    func enable() async {
        comparesInFlight += 1
        defer {
            comparesInFlight -= 1
            redecideExtras()
        }
        await coordinator.setEnabled(true)
        guard Self.isOverview(followedState) else {
            return
        }
        await coordinator.refreshOnOpen().value
    }

    /// 最初の画面を出したまま、アプリが裏から戻った（画面が呼ぶ・2026-12-18 の画面の直し⑥・利用者が「画面を出したまま戻ったら
    /// 見比べる」を選んだ）
    ///
    /// - 開いたときと同じ比較（係の refreshOnOpen）をもう 1 回並べる。写真アプリでアルバムを消して戻ったときに、開き直さずに
    ///   アルバムが消えた画面を出すため（今までは、開き直すまで気づかなかった）。アプリ全体の復帰の処理（許可の確かめ直しだけ）は変えない
    /// - 開いたときの読みが終わる前は呼ばない（その読みがもう比べている）
    /// - 比べている間は、件数の画面のボタンを出さない（比べた結果で行やボタンが変わりうるため・オンにした後の比較と同じ決まり）
    /// - Returns: 比較の終わりを待つ Task（画面は待たない。テストはこれで終わりを待つ）。比べなかったときは nil
    @discardableResult
    func refreshAfterReturn() -> Task<Void, Never>? {
        guard hasLoaded else {
            return nil
        }
        comparesInFlight += 1
        redecideExtras()
        let comparing = coordinator.refreshOnOpen()
        return Task { [weak self] in
            await comparing.value
            self?.finishComparing()
        }
    }

    /// 記録が読めない・書けない画面の「もう一度」（2026-12-27 に利用者が選んだ）。すぐ戻る
    ///
    /// - 開いたときと同じ比較（係の refreshOnOpen）をもう 1 回並べる。読めたら、係の状態の購読で今の画面に替わる
    ///   （記録がオフのままなら説明の画面に戻る）。また失敗したら、同じ画面のまま（失敗の種類が変われば文も替わる）
    /// - 読み直しの間なら、走っている Task を返すだけ（係を 2 回呼ばない）
    /// - 比べている間は、件数の画面に替わってもボタンを出さない（戻ったときの比較と同じ決まり）
    /// - Returns: 読み直しの終わりを待つ Task（画面は待たない。テストはこれで終わりを待つ）
    @discardableResult
    func retry() -> Task<Void, Never> {
        if let retryTask {
            return retryTask
        }
        isRetrying = true
        comparesInFlight += 1
        redecideExtras()
        let comparing = coordinator.refreshOnOpen()
        let task = Task { [weak self] in
            await comparing.value
            self?.finishRetry()
        }
        retryTask = task
        return task
    }

    /// 許可の理由の画面の「続ける」（要件4.2・タスク15.2）
    ///
    /// 係の requestPermissionFromExplanation を呼ぶだけ。求めるのは、係が列の中で ON・未決定を確かめたときだけ
    /// （要件4.3・4.10）。答えは係の状態の変化として届き、購読で表示が変わる
    func continueToPermission() async {
        await coordinator.requestPermissionFromExplanation()
    }

    /// 許可の画面・初回の前の画面・件数の画面・スキャン中・記録が読めない画面・アルバムが消えた画面・仮の表示の「オフにする」
    /// （要件3.6・3.7。何も消さない）
    func disable() async {
        await coordinator.setEnabled(false)
    }

    /// 初回の前の画面の「写真をスキャン」（要件5.1・タスク15.3）。すぐ戻る
    ///
    /// 押した後の印を立ててから（タスク15.4）、係の startScan(.initial) を呼ぶ（始めるかは係が列の中で決める）。
    /// 進み具合と終わりは係の状態と最後の回の変化として届き、購読で表示が変わる
    /// - Returns: 係が返した、列の操作を待つだけの Task（画面は待たない。テストはこれで終わりを待つ）
    @discardableResult
    func startInitialScan() -> Task<Void, Never> {
        markScanRequested()
        return coordinator.startScan(.initial)
    }

    /// 件数の画面の「新しい写真を判定」（要件5.14・タスク15.3）。すぐ戻る
    ///
    /// 押した後の印を立ててから（タスク15.4）、係の startScan(.newPhotos) を呼ぶ（版が同じなら、対象は再スキャンと同じ＝
    /// SkyAlbumRules の scanTargets）
    /// - Returns: 係が返した、列の操作を待つだけの Task（画面は待たない。テストはこれで終わりを待つ）
    @discardableResult
    func judgeNewPhotos() -> Task<Void, Never> {
        markScanRequested()
        return coordinator.startScan(.newPhotos)
    }

    /// 件数の画面の「もう一度ぜんぶ判定する」（要件10.7・10.8・タスク15.5）。すぐ戻る
    ///
    /// 押した後の印を立ててから、係の startScan(.rescan) を呼ぶ（確認の窓は挟まない。「中断」で止められる）。対象を決めるのは係の規則
    /// （SkyAlbumRules の rescanTargets＝ほかの版で判定した写真も判定し直す）
    /// - Returns: 係が返した、列の操作を待つだけの Task（画面は待たない。テストはこれで終わりを待つ）
    @discardableResult
    func rescan() -> Task<Void, Never> {
        markScanRequested()
        return coordinator.startScan(.rescan)
    }

    /// 自動追加のスイッチを押した（要件11.1・11.10・タスク21.4）。すぐ戻る
    ///
    /// - 切り替えの間なら、走っている Task を返すだけ（係を 2 回呼ばない）
    /// - 押した向きをすぐ見せ、係の保存が返ったら係の値に合わせる。保存に失敗すると、係は前の値のまま記録が読めない・書けない画面に
    ///   替えるので、失敗の窓は出さない
    /// - Parameter enabled: オンにするなら true
    /// - Returns: 切り替えの終わりを待つ Task（画面は待たない。テストはこれで終わりを待つ）
    @discardableResult
    func setAutoAdd(_ enabled: Bool) -> Task<Void, Never> {
        if let autoAddTask {
            return autoAddTask
        }
        isSavingAutoAdd = true
        isAutoAddEnabled = enabled
        // 係の口は Task の外で呼ぶ（オフの印を、押したその場で立てるため。Task の中だと、その前に差分が 1 回入れうる）
        let saving = coordinator.setAutoAddEnabled(enabled)
        let task = Task { [weak self] in
            await saving.value
            self?.finishAutoAdd()
        }
        autoAddTask = task
        return task
    }

    /// スキャン中の「中断」（要件5.5・5.6・タスク15.4）
    ///
    /// 係の pauseScan を呼ぶだけ（係は列に並ばずにスキャンへ中断を届ける）。止まった回は係の最後の回と状態の変化として届き、
    /// 購読で「中断しました」の画面になる
    func pause() async {
        await coordinator.pauseScan()
    }

    /// 中断・止まった後の「再開」（要件5.8・タスク15.4）。すぐ戻る
    ///
    /// 押した後の印を立ててから、渡された種類（ボタンが持つ、止まった回の種類）で係の startScan を呼ぶ。
    /// 続きだけを対象にするのは係の規則（判定済みの写真を外す）
    /// - Parameter kind: 止まった回の種類
    /// - Returns: 係が返した、列の操作を待つだけの Task（画面は待たない。テストはこれで終わりを待つ）
    @discardableResult
    func resume(_ kind: SkyScanKind) -> Task<Void, Never> {
        markScanRequested()
        return coordinator.startScan(kind)
    }

    /// 件数の画面・記録が読めない画面・アルバムが消えた画面の「記録を消す」（確定の確認の後に呼ぶ・要件3.8・3.9・タスク15.3）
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

    /// アルバムが消えた画面の「アルバムを作り直す」（要件8.8・8.22・タスク15.8）。すぐ戻る
    ///
    /// - 作り直しの間なら、走っている Task を返すだけ（二度押しで係を 2 回呼ばない）
    /// - 印を立て、前の窓を下ろしてから係の recreateAlbum を呼ぶ。返った失敗は recreateAlert で窓に出すものだけに絞って持つ。
    ///   作れたら、係が状態を今に合わせ（件数の画面）、購読で表示が変わる
    /// - 係は強く持ち、自分は弱く持つ（画面を閉じても作り直しは終える。写す先が無ければ写さない）
    /// - Returns: 作り直しの終わりを待つ Task（画面は待たない。テストはこれで終わりを待つ）
    @discardableResult
    func recreateAlbum() -> Task<Void, Never> {
        if let recreateTask {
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

    /// 作り直しの失敗の窓を閉じた（タスク15.8）
    func dismissRecreateFailure() {
        recreateFailure = nil
    }

    // MARK: - 決め方（入出力の無い関数）

    /// 画面に出すものを決める
    /// - Parameters:
    ///   - state: 係の状態
    ///   - lastScan: 係の最後の回（タスク15.3。終わり方は scanEnding で写す）
    ///   - hasLoaded: 開いたときの読みが終わったか
    ///   - lowPower: 低電力の知らせを出すか（係の needsLowPowerNotice(before: .initial)・タスク15.4。初回の前の画面だけで使う）
    ///   - awaitingStart: 押した後の印が立っているか（タスク15.4。初回の前・件数の画面のときだけ見る＝ほかの状態には押せる画面が無い）
    /// - Returns: off で読み終えていれば説明、まだなら読み込み中。needsPermission なら許可の画面（全写真なら仮の表示）。
    ///   readyForInitialScan なら初回の前の画面、idle なら件数の画面（どちらも、押した後の印があれば押した後の準備）。
    ///   scanning ならスキャン中、storeUnavailable なら記録が読めない画面、albumMissing ならアルバムが消えた画面（タスク15.8。
    ///   最後の回・押した後の印は見ない）。off 以外は待たない（問3）
    static func decideDisplay(
        state: SkyAlbumFeatureState,
        lastScan: SkyScanProgress?,
        hasLoaded: Bool,
        lowPower: Bool,
        awaitingStart: Bool
    ) -> Display {
        // default を書かない（状態の種類が増えたら、ここが組めなくなる＝出すものを決める合図）
        switch state {
        case .off:
            return hasLoaded ? .intro : .loading
        case let .needsPermission(authorization):
            // 全写真は係の決め方では来ない（来たら仮の表示にする＝安全側。タスク15.8 から、仮の表示はここだけ）
            guard let kind = permissionDisplay(for: authorization) else {
                return .provisional
            }
            return .permission(kind)
        case .readyForInitialScan:
            if awaitingStart {
                return .starting
            }
            // 回し終えた回は初回の前には来ない（初回を回し終えると初回スキャン済みになる）。来ても案内だけにする
            let ending = scanEnding(of: lastScan).flatMap { $0 == .finished ? nil : $0 }
            return .readyToScan(ending: ending, lowPower: lowPower)
        case let .idle(counts):
            if awaitingStart {
                return .starting
            }
            // 終わった印は回し終えた回だけ（中断・止まった・組めなかった回は、それぞれの題と文にする＝要件5.12 の「完了したら」）
            return .overview(counts, ending: scanEnding(of: lastScan))
        case let .scanning(progress):
            return .scanning(progress)
        case .albumMissing:
            // アルバムが消えた画面（タスク15.8。作り直す前に押せるスキャンの操作は無いので、押した後の印は見ない）
            return .albumMissing
        case let .storeUnavailable(error):
            return .storeUnavailable(error)
        }
    }

    /// 係の最後の回から、終わり方を写す（タスク15.4）
    /// - Parameter lastScan: 係の最後の回
    /// - Returns: 回し終えた・中断・組めなかった・止まった。最後の回が無い・走っている段階（来ない）なら nil
    static func scanEnding(of lastScan: SkyScanProgress?) -> ScanEnding? {
        guard let lastScan else {
            return nil
        }
        // default を書かない（段階が増えたら、ここが組めなくなる）
        switch lastScan.phase {
        case .completed:
            return .finished
        case .pausedByUser:
            return .paused(lastScan)
        case .stopped(.some(.classifierUnavailable)):
            // 判定を組めずに始めなかった回（係は件数 0 でこの段階を入れる・タスク15.1）
            return .classifierUnavailable
        case .stopped:
            return .stopped(lastScan)
        case .running, .pausedThermal:
            // 係は走り終えた回だけを最後の回に入れるので、来ない
            return nil
        }
    }

    /// 判定のしかたが新しくなった知らせと「もう一度ぜんぶ判定する」を出すかを決める（タスク15.5・要件10.7）
    ///
    /// - ほかの版で判定した写真が無い・まだ読めていない：出さない
    /// - 最後の回が無い・初回か新しい写真の回（回し終えた・中断・止まった）：出す
    /// - 再スキャンを中断・止まった：出さない（「再開」が同じことをする・案で利用者が承認した）
    /// - 再スキャンを回し終えた：出さない（残ったのは判定し直せなかった写真。終わった直後に「新しくなりました」と出さない・
    ///   案で利用者が承認した）
    /// - 再スキャンの判定を組めなかった：出す（始めていないので、最後の回が無いときと同じ・Claudeが決めた）
    /// - Parameters:
    ///   - lastScan: 係の最後の回（種類と段階を見る。画面の終わり方 ScanEnding の「回し終えた」は種類を持たないので、使わない）
    ///   - hasOtherVersion: ほかの版で判定した写真があるか（まだ読めていなければ nil）
    /// - Returns: 出すなら true
    static func offersRescan(lastScan: SkyScanProgress?, hasOtherVersion: Bool?) -> Bool {
        guard hasOtherVersion == true else {
            return false
        }
        guard let lastScan, lastScan.kind == .rescan else {
            return true
        }
        return scanEnding(of: lastScan) == .classifierUnavailable
    }

    /// 件数の画面に足すものを決める（タスク15.5）
    /// - Parameters:
    ///   - details: 係が読んだ添え物（まだ読めていなければ nil）
    ///   - lastScan: 係の最後の回
    ///   - lowPower: 再スキャンの前の低電力の知らせが要るか（係の needsLowPowerNotice(before: .rescan)）
    ///   - albumTitle: 係が読んだアルバムの今の名前（無ければ nil。設定の決まった名前を渡さない）
    /// - Returns: 件数の画面に足すもの
    static func decideExtras(
        details: SkyOverviewDetails?,
        lastScan: SkyScanProgress?,
        lowPower: Bool,
        albumTitle: String?
    ) -> OverviewExtras {
        OverviewExtras(
            offersRescan: offersRescan(lastScan: lastScan, hasOtherVersion: details?.hasOtherVersion),
            lowPower: lowPower,
            albumTitle: albumTitle,
            storageBytes: details?.storageBytes,
            offersAutoAdd: details?.offersAutoAdd ?? false
        )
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

    /// 初回の前の画面の中身を決める（タスク15.3・タスク15.4。画面はこの順に並べるだけ）
    ///
    /// - 最後の回なし（回し終えた回も同じ）：題なし（ナビの題が本機能の名前）・案内の文（「写真をスキャン」を押すと新しいものから
    ///   順に判定する・要件5.1）。操作は「写真をスキャン」と「オフにする」
    /// - 中断した直後：題「中断しました」・この回の件数・「再開」の案内（要件5.6・5.8）。操作は「再開」（その回の種類）と「オフにする」
    /// - 止まった直後：題「判定を止めました」・理由の文（エラーがあるときだけ。無い＝メモリの警告・背面・OFF などは区別できないので
    ///   文を出さない）・この回の件数・「再開」の案内（要件4.12・12.7）。操作は中断と同じ
    /// - 判定を組めなかった直後：題なし・先頭に理由の文（もう一度を促す）・案内の文。操作は「写真をスキャン」のまま（始めていない）
    /// - 途中の記録がある（アプリを開き直した後など・要件17.20・タスク23.5）：最後の回なしと、判定を組めなかった直後だけ、案内の文と
    ///   「写真をスキャン」の代わりに、「再開」の案内と「再開」（初回）を出す。中断・止まった直後は、もう「再開」なので変えない
    /// - 低電力の間は、どの形でも低電力の知らせの行を足す（「再開」の案内があればその前、無ければ最後・要件12.5）
    /// - 記録を消す操作は置かない（記録の無い端末に消すボタンを出さないため・タスク15.3 で Claudeが決めた）
    /// - Parameters:
    ///   - ending: 最後の回の終わり方（無ければ nil）
    ///   - lowPower: 低電力の知らせの行を出すか
    ///   - hasUnfinished: 初回スキャンの途中の記録があるか（既定は無し）
    /// - Returns: 題・行・操作
    static func readyContent(ending: ScanEnding?, lowPower: Bool, hasUnfinished: Bool = false) -> ScanContent {
        let lowPowerLines: [ScanLine] = lowPower ? [.text(.lowPowerNotice)] : []
        // 始める案内と操作（途中の記録があれば「再開」。案内の置き場所は、中断・止まった直後とそろえて低電力の行の後）
        let startLines: [ScanLine] = hasUnfinished
            ? lowPowerLines + [.text(.resumeHint)]
            : [.text(.initialScanHint)] + lowPowerLines
        let startAction: ScanAction = hasUnfinished ? .resume(.initial) : .scan
        switch ending {
        case nil, .finished?:
            return ScanContent(title: nil, lines: startLines, actions: [startAction, .disable])
        case let .paused(progress)?:
            return ScanContent(
                title: .pausedTitle,
                lines: roundLines(progress) + lowPowerLines + [.text(.resumeHint)],
                actions: [.resume(progress.kind), .disable]
            )
        case let .stopped(progress)?:
            return ScanContent(
                title: .scanStoppedTitle,
                lines: errorLines(stopError(of: progress)) + roundLines(progress) + lowPowerLines + [.text(.resumeHint)],
                actions: [.resume(progress.kind), .disable]
            )
        case .classifierUnavailable?:
            return ScanContent(
                title: nil,
                lines: errorLines(.classifierUnavailable) + startLines,
                actions: [startAction, .disable]
            )
        }
    }

    /// 件数の画面の中身を決める（タスク15.3・タスク15.4。画面はこの順に並べるだけ）
    ///
    /// - 題：最後の回を回し終えていれば「判定が終わりました」（要件5.12）、中断なら「中断しました」、止まったなら
    ///   「判定を止めました」、そうでなければ題なし
    /// - 行：空・保留・空ではない・判定できなかった（合計）の 4 つは 0 枚でも出す（要件4.5・6.4）。
    ///   判定できなかった理由ごとの件数は、1 枚以上の理由だけを SkyPendingReason.allCases の順に出す（辞書は回さない＝順が決まらないため）。
    ///   判定できなかった写真が 1 枚以上なら次にもう一度試すことの文、iCloud にだけある写真が 1 枚以上なら、その注。
    ///   まだ確かめていない写真は 1 枚以上のときだけ（確かめる画面への入口はタスク15.6）。最後に、オフにしても残ることの文。
    ///   止まった回・組めなかった回は、理由の文を先頭に足す。中断・止まった回は「再開」の案内を最後に足す（タスク15.4）
    /// - 操作：「新しい写真を判定」・「オフにする」・「この端末の判定の記録を消す」（要件5.14・3.6・3.8）。
    ///   中断・止まった回は「新しい写真を判定」を「再開」（その回の種類）に替える（タスク15.4）。
    ///   まだ確かめていない写真が 1 枚以上なら、どの終わり方でも先頭に「アルバムに入れる写真を確かめる」を足す（タスク15.6・要件5.12）。
    ///   追加済み（手でも自動でも）が 1 枚以上なら「アルバムに入れた写真」、除外が 1 枚以上なら「アルバムに入れない写真」を、
    ///   先頭のスキャンの操作（「新しい写真を判定」か「再開」）の後ろに、この順で足す（タスク15.8・要件9.1・9.11）
    /// - 確定の結果（係の lastApplied）が 1 枚以上なら、行の一番先頭（止まった理由の文より前）に「N枚の写真を…入れました。…」を足す
    ///   （タスク15.7・要件8.20・問3。確認の画面は成功したら閉じるので、結果はここに出す）
    /// - 足すもの（タスク15.5。行の順と、ボタンを一覧の入口の前に置くことは利用者が決めた）
    ///   - 判定のしかたが新しくなった知らせ：止まった理由の文の後・件数の前。「もう一度ぜんぶ判定する」は、先頭のスキャンの操作の後ろで、
    ///     一覧の入口の前。文とボタンは必ず一緒に出す（要件10.7）
    ///   - 自動追加のスイッチ：一覧の入口の後ろ・「オフにする」の前。自動で入れた件数の行は、まだ確かめていない写真の次（タスク21.4）
    ///   - 低電力の知らせ：その次。再スキャンを始められる操作（「もう一度ぜんぶ判定する」か、再スキャンの「再開」）があるときだけ（要件12.5）
    ///   - アルバムの今の名前と記録の大きさ：件数の行の後・オフにしても残ることの文の前。値があるものだけ（要件8.13・12.9）
    /// - Parameters:
    ///   - counts: 記録の今の件数（この回の件数ではない）
    ///   - ending: 最後の回の終わり方（無ければ nil）
    ///   - applied: 最後の確定でアルバムに入っている写真の数（無ければ nil）。既定値を付けない（画面が渡し忘れると、組めてしまい
    ///     テストも緑のまま結果の行が出ないため・相談役の指摘）
    ///   - extras: 件数の画面に足すもの（タスク15.5。同じ理由で既定値を付けない）
    /// - Returns: 題・行・操作
    static func overviewContent(
        _ counts: SkyRecordCounts,
        ending: ScanEnding?,
        applied: Int?,
        extras: OverviewExtras
    ) -> ScanContent {
        let content = overviewContentWithoutEntry(counts, ending: ending, extras: extras)
        // 確定の結果の文は、行の一番先頭に置く
        let resultLines: [ScanLine] = if let applied, applied >= 1 {
            [.countAlbumText(.addedSummary, applied)]
        } else {
            []
        }
        // 追加済み・除外の一覧の入口は、0 枚なら出さない（0 枚の一覧に入らせない・タスク15.8）。
        // 先頭のスキャンの操作（overviewContentWithoutEntry の操作の先頭は、いつも「新しい写真を判定」か「再開」）の後ろに置く
        // （目立つボタンを上にまとめ、見る入口 → 止める操作の順にする・Claudeが決めた）
        let listEntries: [ScanAction] = (counts.added >= 1 ? [.addedList] : []) + (counts.excluded >= 1 ? [.excludedList] : [])
        // 「もう一度ぜんぶ判定する」は、一覧の入口の前に置く（スキャンの操作を上にまとめる・タスク15.5）
        let rescanActions: [ScanAction] = extras.offersRescan ? [.rescan] : []
        // 自動追加のスイッチは、一覧の入口の後ろで「オフにする」の前（要件3.8・タスク21.4）
        let autoAddActions: [ScanAction] = extras.offersAutoAdd ? [.autoAdd] : []
        var scanActions = content.actions
        scanActions.insert(contentsOf: rescanActions + listEntries + autoAddActions, at: min(1, scanActions.count))
        // 確かめていない写真が無いときは入口を出さない（候補 0 枚の確認の画面に入らせない）
        let actions = counts.awaitingReview >= 1 ? [.review] + scanActions : scanActions
        return ScanContent(title: content.title, lines: resultLines + content.lines, actions: actions)
    }

    /// アルバムが消えた画面の中身を決める（タスク15.8・要件8.8・8.22。画面はこの順に並べるだけ）
    ///
    /// 題「「写真」アプリのアルバムが見つかりません」・作り直すと前に入れた写真を確かめ直せることの文。
    /// 操作は「アルバムを作り直す」・「オフにする」・「この端末の判定の記録を消す」（オフと消去は件数の画面と同じく置く・Claudeが決めた）
    /// - Returns: 題・行・操作
    static func albumMissingContent() -> ScanContent {
        ScanContent(title: .albumMissingTitle, lines: [.text(.albumMissingMessage)], actions: [.recreate, .disable, .erase])
    }

    /// 作り直しの失敗のうち、窓に出すものを決める（タスク15.8）
    ///
    /// 係の recreateInQueue と同じ分け方（default を書かない＝エラーの種類が増えたら、ここが組めなくなる）：
    /// - 許可の不足・作る口の失敗・取り消し → そのまま（窓に出す。題は createFailedTitle・文は理由の errorKey）
    /// - 記録に ID が無い（albumMissing＝準備を読み直す合図・失敗ではない）→ nil
    /// - 記録の読み・書きの失敗など → nil（係が storeUnavailable にし、記録が読めない画面が理由を出す）
    /// - Parameter error: 係の recreateAlbum の返り値（nil＝作れた・もうあった・OFF で何もしなかった）
    /// - Returns: 窓に出す失敗（nil なら窓を出さない）
    static func recreateAlert(for error: SkyAlbumError?) -> SkyAlbumError? {
        guard let error else {
            return nil
        }
        switch error {
        case .permissionInsufficient, .createFailed, .cancelled:
            return error
        case .albumMissing, .storageFull, .storeUnreadable, .historyUnavailable, .addFailed, .loadFailed, .removeFailed,
             .saveFailed, .classifierUnavailable:
            return nil
        }
    }

    /// 件数の画面の、入口を足す前の中身（overviewContent の題・行・操作。タスク15.6 で入口を足すために分けた。
    /// 「もう一度ぜんぶ判定する」のボタンも overviewContent が足す・タスク15.5）
    private static func overviewContentWithoutEntry(
        _ counts: SkyRecordCounts,
        ending: ScanEnding?,
        extras: OverviewExtras
    ) -> ScanContent {
        let pendingTotal = counts.pending.values.reduce(0, +)
        // 知らせと低電力の文は件数の前（止まった理由の文は、下でさらにその前に足す・タスク15.5）
        var lines: [ScanLine] = rescanLines(ending: ending, extras: extras)
        lines += [
            .count(.skySectionTitle, counts.sky),
            .count(.holdSectionTitle, counts.hold),
            .count(.nonSkyLabel, counts.nonSky),
            .count(.pendingLabel, pendingTotal),
        ]
        lines += pendingReasonLines(counts.pending)
        if pendingTotal >= 1 {
            lines.append(.text(.pendingNote))
        }
        if let iCloudOnly = counts.pending[.iCloudOnly], iCloudOnly >= 1 {
            lines.append(.text(.iCloudOnlyNote))
        }
        if counts.awaitingReview >= 1 {
            lines.append(.countText(.awaitingReviewCount, counts.awaitingReview))
        }
        // 自動で入れた件数（要件11.8・タスク21.4）。スイッチを出す端末では 0 枚でも出す（見ている間に 0 枚から増えたとき、行が増えて
        // ボタンがずれるのを防ぐため）。出さない端末でも、もう入れた写真があれば出す
        if extras.offersAutoAdd || counts.autoAdded >= 1 {
            lines.append(.count(.autoAddedCountLabel, counts.autoAdded))
        }
        // アルバムの今の名前と記録の大きさ（値があるものだけ・タスク15.5）
        if let albumTitle = extras.albumTitle {
            lines.append(.labeledValue(.albumNameLabel, albumTitle))
        }
        if let storageBytes = extras.storageBytes {
            lines.append(.labeledValue(.storageUsageLabel, SkyAlbumCopy.storageSizeText(bytes: storageBytes)))
        }
        lines.append(.albumNameText(.disableNote))
        switch ending {
        case nil:
            return ScanContent(title: nil, lines: lines, actions: [.newPhotos, .disable, .erase])
        case .finished?:
            return ScanContent(title: .scanFinishedTitle, lines: lines, actions: [.newPhotos, .disable, .erase])
        case let .paused(progress)?:
            return ScanContent(
                title: .pausedTitle,
                lines: lines + [.text(.resumeHint)],
                actions: [.resume(progress.kind), .disable, .erase]
            )
        case let .stopped(progress)?:
            return ScanContent(
                title: .scanStoppedTitle,
                lines: errorLines(stopError(of: progress)) + lines + [.text(.resumeHint)],
                actions: [.resume(progress.kind), .disable, .erase]
            )
        case .classifierUnavailable?:
            return ScanContent(
                title: nil,
                lines: errorLines(.classifierUnavailable) + lines,
                actions: [.newPhotos, .disable, .erase]
            )
        }
    }

    /// スキャン中の中身を決める（タスク15.4。画面はこの順に並べるだけ）
    ///
    /// 題「写真を判定しています」（要件5.4）。温度で一時止めている間だけ、先頭にその理由の文（要件12.4）。
    /// この回の件数の後に、画面を離れても続き、アプリを閉じると止まることの案内（要件5.11）。続ける許可がある間は、
    /// ほかのアプリに移ってもしばらく続くことの案内に替える（要件17.15・タスク23.6）。
    /// 操作は「中断」と「オフにする」（要件5.5・要件3.6・3.8 の本機能の停止の操作。今までの仮の表示にあった「オフにする」を残す）
    /// - Parameters:
    ///   - progress: この回の進み具合
    ///   - continues: 続ける許可がある間か（既定は無し）
    /// - Returns: 題・行・操作
    static func scanningContent(_ progress: SkyScanProgress, continues: Bool = false) -> ScanContent {
        let thermalLines: [ScanLine] = progress.phase == .pausedThermal ? [.text(.pausedThermalMessage)] : []
        return ScanContent(
            title: .scanningTitle,
            lines: thermalLines + roundLines(progress) + [.text(continues ? .scanningNoteContinuing : .scanningNote)],
            actions: [.pause, .disable]
        )
    }

    /// 記録が読めない画面の中身を決める（タスク15.4。画面はこの順に並べるだけ）
    ///
    /// 題なし・理由の文だけ。読めない記録は記録の消去を案内し、「記録を消す」を出す（確定の確認つき）。空き容量の不足は、
    /// 消去を勧めない（文言の errorStorageFull の注）。ほか（書けない・状態の行や件数の読みの失敗など）は、もう一度を促す文。
    /// どれも先頭に「もう一度」（読み直す）を置く。読めない記録では、「オフにする」を置かない（状態の行を読めないので、押しても
    /// オフを保存できない）。ほかは「オフにする」も置く（どちらも 2026-12-27 に利用者が選んだ。先頭に置くことも利用者が承認した）
    /// - Parameter error: 係の storeUnavailable の理由
    /// - Returns: 題・行・操作
    static func storeUnavailableContent(_ error: SkyAlbumError) -> ScanContent {
        // default を書かない（エラーの種類が増えたら、ここが組めなくなる＝出す文を決める合図）
        switch error {
        case .storeUnreadable:
            ScanContent(title: nil, lines: [.text(.errorStoreUnreadable)], actions: [.retry, .erase])
        case .storageFull:
            ScanContent(title: nil, lines: [.text(.errorStorageFull)], actions: [.retry, .disable])
        case .permissionInsufficient, .albumMissing, .historyUnavailable, .addFailed, .cancelled, .loadFailed,
             .createFailed, .removeFailed, .saveFailed, .classifierUnavailable:
            ScanContent(title: nil, lines: [.text(.errorTryAgain)], actions: [.retry, .disable])
        }
    }

    /// 中身から、ボタンの位置を決めるもの（題・行の種類・操作）だけを取り出す（2026-12-27 の画面の直し）
    ///
    /// 件数の画面を出したまま差分などで中身が変わると、行や操作が増減してボタンがずれ、押したつもりと別のボタンを押しうる。
    /// 画面はこの値が変わったときだけ、一瞬ボタンを隠して出し直す（行の増減でも隠すことは利用者が選んだ）。
    /// 枚数・名前・大きさの値だけが変わったときは同じ値を返す（隠さない）
    /// - Parameter content: 画面の中身
    /// - Returns: 値を抜いた中身
    static func layout(of content: ScanContent) -> ScanContent {
        let lines = content.lines.map { line -> ScanLine in
            // default を書かない（行の種類が増えたら、ここが組めなくなる）
            switch line {
            case .text, .albumNameText: line
            case let .count(key, _): .count(key, 0)
            case let .reasonCount(key, _): .reasonCount(key, 0)
            case let .countText(key, _): .countText(key, 0)
            case let .countAlbumText(key, _): .countAlbumText(key, 0)
            case let .labeledValue(key, _): .labeledValue(key, "")
            }
        }
        return ScanContent(title: content.title, lines: lines, actions: content.actions)
    }

    /// この回の件数の行を作る（スキャン中と、初回の前の中断・止まった後で使う・タスク15.4）
    ///
    /// 対象の写真・判定した写真・空・保留・空ではない・判定できなかった（合計）の 6 つは 0 枚でも出す（要件5.4）。
    /// 判定できなかった理由ごとの件数は、件数の画面と同じく 1 枚以上の理由だけを決まった順に出す
    /// - Parameter progress: この回の進み具合
    /// - Returns: 並べる行
    static func roundLines(_ progress: SkyScanProgress) -> [ScanLine] {
        [
            .count(.progressTotalLabel, progress.total),
            .count(.progressJudgedLabel, progress.judged),
            .count(.skySectionTitle, progress.sky),
            .count(.holdSectionTitle, progress.hold),
            .count(.nonSkyLabel, progress.nonSky),
            .count(.pendingLabel, progress.pending.values.reduce(0, +)),
        ] + pendingReasonLines(progress.pending)
    }

    /// 名前の文に渡す名前を決める
    /// - Parameters:
    ///   - current: 係の今の名前（写真アプリでの名前。まだ読んでいない・アルバムが無いときは nil）
    ///   - configured: 設定の決まった名前
    /// - Returns: 今の名前があればそれ、無ければ決まった名前
    static func decideAlbumName(current: String?, configured: String) -> String {
        current ?? configured
    }

    /// 件数の前に足す、再スキャンの知らせと低電力の知らせの行（タスク15.5・要件10.7・12.5）
    ///
    /// 低電力の文は、再スキャンを始められる操作があるときだけ出す（「もう一度ぜんぶ判定する」が出ているか、「再開」が再スキャンのとき。
    /// 「新しい写真を判定」だけのときは出さない・Claudeが決めた）
    private static func rescanLines(ending: ScanEnding?, extras: OverviewExtras) -> [ScanLine] {
        let resumesRescan = switch ending {
        case let .paused(progress)?, let .stopped(progress)?:
            progress.kind == .rescan
        case nil, .finished?, .classifierUnavailable?:
            false
        }
        var lines: [ScanLine] = []
        if extras.offersRescan {
            lines.append(.text(.rescanAvailableMessage))
        }
        if extras.lowPower, extras.offersRescan || resumesRescan {
            lines.append(.text(.lowPowerNotice))
        }
        return lines
    }

    /// 判定できなかった理由ごとの件数の行（1 枚以上の理由だけを SkyPendingReason.allCases の順に・タスク15.3 の行を共通にした）
    private static func pendingReasonLines(_ pending: [SkyPendingReason: Int]) -> [ScanLine] {
        var lines: [ScanLine] = []
        for reason in SkyPendingReason.allCases {
            // 0 件の鍵は件数に入らない決め事だが、来ても出さない（1 枚以上の理由だけ）
            guard let count = pending[reason], count >= 1 else {
                continue
            }
            lines.append(.reasonCount(SkyAlbumCopy.pendingReasonKey(reason), count))
        }
        return lines
    }

    /// 止まった回の理由（段階 stopped(エラー) のエラー。ほかの段階・理由なしは nil）
    private static func stopError(of progress: SkyScanProgress) -> SkyAlbumError? {
        if case let .stopped(error) = progress.phase {
            return error
        }
        return nil
    }

    /// 理由の文の行（文言の errorKey で引く。理由が無い・文の無い理由〔取り消し〕なら行を出さない）
    private static func errorLines(_ error: SkyAlbumError?) -> [ScanLine] {
        guard let error, let key = SkyAlbumCopy.errorKey(error) else {
            return []
        }
        return [.text(key)]
    }

    // MARK: - Private Methods

    /// 係の状態が変わった（押した後の印を下ろし、流れてきた値を写して決め直す）
    private func follow(state: SkyAlbumFeatureState) {
        // 係の出口はどれも状態を流すので、押した後の印はここで必ず下りる（タスク15.4）
        awaitingScanStart = false
        // 前の写しと流れてきた値だけで、件数の画面に替わったかを見る（係を読み直すと古い値になる・タスク15.5）
        let wasOverview = Self.isOverview(followedState)
        followedState = state
        if !Self.isOverview(state) {
            // 件数の画面でなくなったら、前の答えを捨てる（消した後・オフの後に戻ったとき、古い大きさや知らせを一瞬出さないため）
            details = nil
        } else if !wasOverview, hasLoaded {
            // 開いたときの読みが終わるまでは読まない（終わった所で finishLoading が 1 回読む）。件数のまま件数が変わっただけでも
            // 読まない（係は、確認の画面で 1 枚選ぶたびに件数を流す）
            readDetails()
        }
        redecide()
    }

    /// 係の最後の回が変わった（流れてきた値を写して決め直す・タスク15.3。押した後の印は下ろさない）
    private func follow(lastScan: SkyScanProgress?) {
        followedLastScan = lastScan
        redecide()
    }

    /// 係の今の名前が変わった（流れてきた値で書き直す）
    private func follow(albumTitle: String?) {
        albumName = Self.decideAlbumName(current: albumTitle, configured: configuredAlbumTitle)
        // 件数の画面の名前の行は、決まった名前と混ぜない（タスク15.5）。表示は名前で変わらないので、足すものだけを決め直す
        followedAlbumTitle = albumTitle
        redecideExtras()
    }

    /// 開いたときの読みが終わった（読み込み中を外す。写しは購読で今に合っているので、係を読み直さない）。
    /// 件数の画面なら、添え物を 1 回読む（タスク15.5。アプリの起動と復帰では読まない・要件10.16）
    private func finishLoading() {
        hasLoaded = true
        if Self.isOverview(followedState) {
            readDetails()
        }
        redecide()
    }

    /// 件数の画面の添え物（記録の大きさと、ほかの版で判定した写真があるか）を係に読ませる（タスク15.5）。すぐ戻る
    ///
    /// 係は強く持ち、自分は弱く持つ（作り直しと同じ形。読みの間に画面を閉じたら、写す先が無いので写さない）
    private func readDetails() {
        // 返るまで件数の画面のボタンを出さない（2026-12-18 の画面の直し。呼び手が続けて決め直す）
        detailsSettled = false
        let coordinator = coordinator
        detailsTask = Task { [weak self] in
            let answer = await coordinator.overviewDetails()
            self?.finishDetails(answer)
        }
    }

    /// 添え物の読みが返った（係の状態が件数のときだけ写す・タスク15.5）
    /// - Parameter answer: 係の overviewDetails の返り値（nil＝読まなかった）
    private func finishDetails(_ answer: SkyOverviewDetails?) {
        // 待つ間にスキャンやオフで件数の画面でなくなっていたら写さない（戻ったときに読み直す）
        guard Self.isOverview(followedState) else {
            return
        }
        details = answer
        // 答えが nil（係が読まなかった）でも、読みは終わった（立てないと、ボタンの代わりの印が回りっぱなしになる）
        detailsSettled = true
        redecideExtras()
    }

    /// 係の状態が件数（idle）か（添え物を読む時機に使う。画面の表示では見ない＝押した後の準備の間も係の状態は件数のままで、
    /// 始められずに戻っただけでは読み直さないため・タスク15.5）
    private static func isOverview(_ state: SkyAlbumFeatureState) -> Bool {
        if case .idle = state {
            return true
        }
        return false
    }

    /// 戻ったときの比較が返った（数を戻して、件数の画面のボタンを出すかを決め直す・2026-12-18 の画面の直し⑥）
    private func finishComparing() {
        comparesInFlight -= 1
        redecideExtras()
    }

    /// 「もう一度」の読み直しが返った（印を下ろし、件数の画面のボタンを出すかを決め直す）
    private func finishRetry() {
        isRetrying = false
        retryTask = nil
        finishComparing()
    }

    /// 作り直しが返った（窓に出す失敗だけを持ち、印を下ろす・タスク15.8）
    /// - Parameter failure: 係の recreateAlbum の返り値
    private func finishRecreate(_ failure: SkyAlbumError?) {
        recreateFailure = Self.recreateAlert(for: failure)
        isRecreating = false
        recreateTask = nil
    }

    /// 係の自動追加の向きが変わった（切り替えの間は写さない＝押した向きを見せたままにし、返ったところで合わせる・タスク21.4）
    private func follow(isAutoAddEnabled enabled: Bool) {
        guard !isSavingAutoAdd else {
            return
        }
        isAutoAddEnabled = enabled
    }

    /// 自動追加の切り替えが返った（係の今の値に合わせて、印を下ろす。保存に失敗していれば前の向きに戻る・タスク21.4）
    private func finishAutoAdd() {
        isAutoAddEnabled = coordinator.isAutoAddEnabled
        isSavingAutoAdd = false
        autoAddTask = nil
    }

    /// スキャンを始める操作を押した（押した後の印を立てて決め直す・タスク15.4）
    private func markScanRequested() {
        awaitingScanStart = true
        redecide()
    }

    /// 写し（状態・最後の回）と読み終わりの印と押した後の印と今の低電力から、出すものを決め直す（決める口はここ 1 つ・タスク15.3）。
    /// 件数の画面に足すものも一緒に決め直す（最後の回と低電力でも変わるため・タスク15.5）
    private func redecide() {
        display = Self.decideDisplay(
            state: followedState,
            lastScan: followedLastScan,
            hasLoaded: hasLoaded,
            lowPower: coordinator.needsLowPowerNotice(before: .initial),
            awaitingStart: awaitingScanStart
        )
        redecideExtras()
    }

    /// 添え物と写し（最後の回・名前）と今の低電力から、件数の画面に足すものを決め直す（決める口はここ 1 つ・タスク15.5）
    private func redecideExtras() {
        overviewExtras = Self.decideExtras(
            details: details,
            lastScan: followedLastScan,
            lowPower: coordinator.needsLowPowerNotice(before: .rescan),
            albumTitle: followedAlbumTitle
        )
        // 件数の画面のボタンは、添え物の読みが返り、オンにした後・戻ったときの比較も終わってから出す（2026-12-18 の画面の直し②⑥）
        actionsReady = detailsSettled && comparesInFlight == 0
    }
}
