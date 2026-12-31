//
//  SkyAlbumCoordinatorPositiveControlTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの係の陽性対照（Kiro sky-photo-auto-album タスク14.1 の状態と ON・OFF、
//  タスク14.2 の許可を求める流れと復帰・要件16.11）
//
//  - 係を 1 か所だけ壊した作り（FlawedCoordinator）を、本物と同じ台本（SkyAlbumCoordinatorTests の SkyAlbumCoordinatorScript）に流す。
//    タスク14.1 の壊した作り（1〜14）は E1〜E16 の場面だけに、タスク14.2 の壊した作り（G1〜G17）は全部の場面（E・A・Q）に流す
//  - 決め方と数え方は、1 か所だけ壊した関数を、本物と同じ表（SkyAlbumCoordinatorTables）に流す
//  - 見つけた破れが、壊した所の分とぴったり同じで、本物の確かめ（破れが空）が XCTExpectFailure の中で赤になることを見る
//    （SkyRuleTable.assertFlawCaught）。期待の破れ（赤のマス）は、流す前に、壊した係の流れを場面ごとにたどって手で決めた
//  - 壊した作りはこのファイルの中だけに置く（出荷版に切り替えの旗を置かない）。壊していない所は本物の係と同じ流れで、
//    決め方は本物の SkyAlbumStateStep.decide を使う（壊した作り 5・12・K10 だけが、決める前に入力を変える）
//  - 赤の無いマス（E の 67 マス中 15）：E1 の記録・呼び出し・計測／E3 の呼び出し／E4 の呼び出し／E8 の呼び出し／
//    E10 の状態・呼び出し／E11 の状態・記録・呼び出し／E12 の状態／E13 の呼び出し／E14 の呼び出し／E15 の呼び出し
//    （タスク14.5 で E16 の計測に sky_album_error が付き、10・13・C10 で赤になったので抜けた）
//  - 赤の無いマス（A・Q の 72 マス中 23）：A1 の状態・呼び出し・計測／A2〜A3 の呼び出し／A4 の記録・呼び出し／A5 の呼び出し／
//    A6 の状態・呼び出し／A7 の状態・呼び出し・計測／A8 の呼び出し／A10 の呼び出し／Q4 の状態／Q5 の状態・記録／
//    Q6 の状態・記録・計測／Q8 の状態・記録
//  - 赤の無いマスは、どれも「書かない・呼ばない・送らない」か表示の確かめで、ここを変える作りを置いていない
//    （陽性対照が無いので、検証済みとは言わない）
//  - 決め方の表（19 行。タスク14.4 で消えた ID の 4 行を足した）と件数の表（12 行）は、どの行にも、赤になる壊した作りが
//    1 つ以上ある（D1〜D10・T1〜T9）。ただし件数の表の「記録なし」と「1 件以上の理由だけを入れる」は、
//    表の全部の行を赤にする作り（T8）でしか赤にならない。足した 4 行は、D3・D4・D8 の赤の行も 1 つずつ増やした
//  - タスク14.3 の壊した作り（S1〜S27）は S 場面（SkyAlbumCoordinatorScanTests の S1〜S26）だけに、L1〜L3 は低電力の表だけに流す
//    （場面をまたいだ赤のたどりはしない。14.1・14.2 の作りは S 場面に流さない）。壊していない所は本物と同じスキャンの流れ
//  - S 場面の赤の無いマス（132 マス中 18）：S1 の計測／S2 の計測／S3 の状態／S4 の状態・記録・計測・最後の回／
//    S5 の状態・記録・呼び出し・最後の回／S12 の状態・最後の回／S16 の状態／S21 の計測／S25 の状態／S26 の状態・計測
//    （どれも、ほかの場面で同じ決め事が赤になるか、表示を変える作りを置いていない所。陽性対照が無いので、検証済みとは言わない）
//  - 低電力の表（8 行）で赤になる行は 5 つ（L1〜L3）。「新しい写真・低電力でない」「差分・低電力」「差分・低電力でない」は赤にならない
//  - タスク14.3 のテストの揺れの直しで足した copiesStreamValuesLate は、壊した作りではない（流れの値を 0.1 秒遅れて写すだけ）。
//    「途中」を読む S1・S21 だけに流し、破れが無い（緑）ことを確かめる。待たずに読む形では S21 の「途中」が赤になった
//    （S1 の「途中」は待たずに読む形でも緑だったので、S1 の待ち合わせには陽性対照が無い）
//  - 取れない除外を外す件数の表（7 行・タスク18.2）は T10〜T12。「覚えにあるが記録が無い」の行には、赤になる作りが無い
//  - タスク14.4 の壊した作り（K1〜K26・K12b）とタスク18.2 の壊した作り（K27〜K33）は
//    V・W 場面（SkyAlbumCoordinatorOpenTests の V1〜V28・W1〜W9）だけに流す。
//    壊していない所は本物と同じ、開いたときの比較と作り直しの流れ（出口は本物）。タスク15.1 の問7 の壊した作り（Z23）も V・W 場面に流す。
//    壊した係の開いたときも、本物と同じく置き場が無ければ開かずに off にする（Z23 だけが開く）
//  - V 場面の赤の無いマス（140 マス中 55）：V1 の記録・計測／V5 の計測／V6 の記録・計測／V9 の記録・呼び出し・計測・名前／
//    V10 の状態・計測／V11 の状態／
//    V12 の状態・記録・計測・名前／V13 の状態・記録・計測／V14 の状態・記録・計測・名前／V15 の全部／
//    V16 の状態・記録・呼び出し・計測／V17 の状態・記録／V19 の状態・記録・呼び出し・計測／V20〜V21 の状態・記録・計測／V22 の状態／
//    V23 の状態・呼び出し・計測・名前（V23 で赤になるのは Z23 の記録だけ）／V25 の記録・計測・名前／V26〜V28 の計測
//  - 取れない除外（タスク18.2）で、場面も作りも無い所（検証済みとは言わない）：アルバムが消えた回と ID が無い回の読みが投げたとき、
//    前の覚えを残すこと／記録の消去で覚えを消すこと／アルバムにあって今もある写真の読みに出ない除外の、消えた時刻を外すこと
//  - W 場面の赤の無いマス（54 マス中 27）：W1 の返り値／W2 の状態・記録・呼び出し・計測・返り値／W3 の状態・記録・呼び出し・名前／
//    W4 の状態・記録・名前／W5 の状態・計測・返り値／W6 の名前／W7 の状態・名前／W8〜W9 の状態・記録・呼び出し・名前
//  - 赤の無いマスは、どれも「書かない・呼ばない・送らない」か、表示・名前・返り値の確かめで、ここを変える作りを置いていない
//    （陽性対照が無いので、検証済みとは言わない）
//  - タスク14.5 の前半の壊した作り（C1〜C24）は P 場面（SkyAlbumCoordinatorApplyTests の P1〜P32）だけに流す
//    （C10 だけは 14.1 の作りなので E 場面に流す）。壊していない所は本物と同じ確定の流れ（出口は本物）。
//    タスク14.5 で、壊した係の ON・OFF の失敗・スキャンと作り直しのエラーも、本物と同じく sky_album_error とログの行の口を通す形にした
//  - タスク15.7 で、壊した係の確定も本物と同じく、スキャンの範囲の並びを読んでから記録を引き直す形にした（C20 は、その塊ごと
//    門の前に動く）。タスク15.7 の壊した作り（Z97〜Z100）も P 場面の全部に流す
//  - P 場面の赤の無いマス（224 マス中 111）：P1 の状態・呼び出し・返り値・ログの行／P2〜P4・P10 の状態・記録・呼び出し・計測・
//    返り値・ログの行／P5 の状態・呼び出し・名前・返り値・ログの行／P6 の状態・記録・呼び出し／P7 の状態・名前・返り値・ログの行／
//    P8 の状態・記録・呼び出し・返り値・ログの行／P9 の状態・呼び出し・計測・返り値・ログの行／P11〜P13・P18 のログの行／
//    P14 の状態・記録・呼び出し・名前／P15 の呼び出し・名前／P16 の記録・呼び出し・名前／
//    P17 の状態・呼び出し・計測・名前・返り値・ログの行／P19 の状態・計測・名前・返り値・ログの行／P20 の状態・記録・名前／
//    P21・P22・P27 の状態・記録・呼び出し・名前／P23 の状態・記録／P24 の呼び出し／P25・P26 の記録・呼び出し・名前／
//    P28 の記録・呼び出し・返り値／P29 のログの行／P30 の状態・記録・計測・ログの行／P31 の記録・呼び出し・名前／P32 の記録・呼び出し
//  - P 場面の赤の無いマスも、どれも「書かない・呼ばない・送らない」か、ほかの場面で同じ決め事が赤になる所で、
//    ここを変える作りを置いていない（陽性対照が無いので、検証済みとは言わない）。P20 の記録は、タスク15.7 で C20 の赤から抜けた
//    （限定では範囲の読みが先に投げるので、門の前に動かしても書かない）。P32 のログの行の件数（もう入っていた写真を引く）は、
//    期待で 1 件と書いたが、数え違える作りを置いていない
//  - タスク14.5 の後半の壊した作り（M1〜M23）は R・U・X 場面（SkyAlbumCoordinatorApplyTests の R1〜R12・U1〜U9・X1〜X7。
//    項目は P 場面の 7 つに「最後の回」を足した 8 つ）だけに流す。壊していない所は本物と同じ流れ（出口は本物）
//  - R・U・X 場面の赤の無いマス（224 マス中 146）：R1・R5 の状態・記録・呼び出し・名前・返り値・ログの行・最後の回／R2 の全部／
//    R3・R4・R6・R8 の記録・呼び出し・名前・最後の回／R7・R12 の状態・記録・呼び出し・名前・最後の回／
//    R9 の名前・返り値・ログの行・最後の回／R10 の状態・名前・返り値・ログの行・最後の回／R11 の状態・記録・名前・最後の回／
//    U1〜U3・U7 の呼び出し・計測・名前・返り値・ログの行・最後の回／U4 の呼び出し・名前・最後の回／
//    U5・U6 の状態・記録・呼び出し・名前・最後の回／U8 の状態・呼び出し・計測・名前・返り値・ログの行・最後の回／
//    U9 の状態・呼び出し・計測・名前・ログの行・最後の回／X1 の状態・呼び出し・返り値・ログの行・最後の回／
//    X2 の呼び出し・名前・返り値・最後の回／X3 の状態・呼び出し・名前・返り値・最後の回／X4 の全部／
//    X5 の記録・呼び出し・最後の回／X6 の状態・名前・返り値・ログの行／X7 の状態・呼び出し・名前・返り値・ログの行・最後の回
//  - R の記録と呼び出しは、係が本物の出口の外す口に渡すだけなので、出口の陽性対照（SkyAlbumExitPositiveControlTests の外す口の作り）で
//    赤になる所。X4（置き場が無い）は、偽物の記録が消去で置き場を消すので、置き場を開く作りでも終わりの様子が変わらない（作りを置いていない）。
//    「消えた覚え」と「まだ送っていない作った ID」を消去で消すことは、今の 8 項目では見えない（場面を置いていない＝陽性対照なし）。
//    ほかの赤の無いマスも「書かない・呼ばない・送らない」か名前・最後の回で、ここを変える作りを置いていない（陽性対照が無いので、検証済みとは言わない）
//  - タスク15.1 の壊した作り（Z1〜Z3・Z12・Z13）は J 場面（SkyAlbumAssemblyTests の J1〜J2）だけに流す。壊した係のスキャンの開始も、
//    本物と同じく判定の版を初回の印の前で読む形にした（Z1 だけが印の後で読む）。Z4〜Z11 は SkyAlbumAssemblyPositiveControlTests
//  - J 場面の赤の無いマス（14 マス中 6）：J1 の一覧を読んだ回数／
//    J2 の状態・記録・呼び出し・最後の回・一覧を読んだ回数（ここを変える作りを置いていない。陽性対照が無いので、検証済みとは言わない）
//  - タスク15.6 の壊した作り（Z64〜Z83）は F・O 場面（SkyAlbumCoordinatorApplyTests の F1〜F8・O1〜O9。項目は後半の場面と同じ 8 つ）の
//    全部に流す（読む口の作りを O 場面にも、書く口の作りを F 場面にも流し、壊していない側の破れが空であることも見る）。
//    壊していない所は本物と同じ流れ（本物の saveChoices と同じ書き方を、壊した係の中に写した）
//  - F 場面の赤の無いマス（64 マス中 48）：F1・F2・F8 の状態・記録・呼び出し・計測・名前・ログの行・最後の回／
//    F3 の状態・記録・呼び出し・名前・最後の回／F4 の記録・呼び出し・名前・最後の回／
//    F5〜F7 の状態・記録・計測・名前・ログの行・最後の回
//  - O 場面の赤の無いマス（72 マス中 50）：O1・O2 の状態・呼び出し・計測・名前・返り値・ログの行・最後の回／
//    O3・O7〜O9 の状態・呼び出し・計測・名前・ログの行・最後の回／O4 の呼び出し・名前・最後の回／O5 の記録・呼び出し・名前・最後の回／
//    O6 の状態・記録・呼び出し・名前・最後の回
//  - F・O の赤の無いマスも、どれも「書かない・呼ばない・送らない」か名前・最後の回・ほかの場面で同じ決め事が赤になる所で、
//    ここを変える作りを置いていない（陽性対照が無いので、検証済みとは言わない）。読んだ後・書いた後に表示を今に合わせること
//    （F1・F2・O1 の状態）にも作りを置いていない
//  - タスク15.7 の分け方の壊した作り（Z101〜Z104・FlawedApplyVerdict）は I 行（SkyAlbumCoordinatorApplyTests の I1〜I9）だけに流す。
//    I 行はどの行にも、赤になる作りが 1 つ以上ある（I1・I6 は無い：全部加わった・何も入らず失敗なしは、どの作りでも同じ答え）
//  - タスク15.7 の結果の覚えの壊した作り（Z105〜Z111）は P 場面の全部（P1〜P32 と、結果の覚えの P33〜P38）に流す。
//    今の壊した作り（C1〜C24・Z97〜Z100）は P33〜P38 に流さない（流すと 7 項目のたどり直しになり、結果の覚えの確かめに役立たない）。
//    P33〜P38 の結果の覚え以外の 7 項目は、新しい作りでは赤にならない（どの作りも結果の覚えしか変えない）。
//    最初の画面が結果の覚えを写すことは、最初の画面の陽性対照（Z123）で見る
//  - タスク15.8 の一覧を読む口の壊した作り（Z125〜Z132）は B 場面（SkyAlbumCoordinatorApplyTests の B1〜B8。項目は後半の場面と同じ 8 つ）
//    だけに流す。今の作りは B 場面に流さない。壊していない所は本物と同じ流れ（読み方は候補を読む口の写しと同じ形）
//  - B 場面の赤の無いマス（64 マス中 47）：B1・B2 の状態・記録・呼び出し・計測・名前・ログの行・最後の回／
//    B3・B4・B8 の状態・記録・呼び出し・名前・最後の回／B5〜B7 の状態・記録・計測・名前・ログの行・最後の回
//    （どれも「書かない」か表示・名前・最後の回で、ここを変える作りを置いていない。陽性対照が無いので、検証済みとは言わない）
//  - タスク15.8 の結果の覚えを消す時機の壊した作り（Z133〜Z135）は、Z105〜Z111 と同じく P 場面の全部（P1〜P41）に流す。
//    P39〜P41 は、どれも確定の後に、ほかの 2 か所を通らずに 1 か所だけを通る場面（相談役の指摘で決めた）。
//    Z105 は P39〜P41 の結果の覚えも赤になる。Z106〜Z111 は P39〜P41 で赤にならない（失敗の回・2 回目の確定・スキャン・OFF・消去の手が無い）。
//    P39〜P41 の結果の覚え以外の 7 項目（21 マス）には、ここを変える作りを置いていない（検証済みとは言わない）。
//    作り直しで「もうあった」回（覚えを消さない）には場面も作りも無い
//  - 写しの消す 3 か所：開いたときは markMissing の名前を消す隣（K9 の早い戻りより前＝K の作りは覚えを変えない）、外す・確定の途中は
//    reportApplyFailure の消えた覚えを立てる所、作り直しは「作った」の分岐（C2 の作りとは分けて置く＝C2 は覚えを変えない）
//  - タスク15.8 の後の画面の直し（入れた写真が減ったら結果の覚えを消す）の壊した作り（Z151〜Z154）と、
//    タスク18.2 の壊した作り（Z194）も、P 場面の全部（P1〜P47）に流す。
//    結果の覚えの壊した作り（Z105〜Z111・Z133〜Z135）も P42〜P47 に流れ、赤になるのは Z105 だけ（ほかは P42〜P47 に、その時機の手が無い）。
//    P42〜P47 の結果の覚え以外の 7 項目（42 マス）には、ここを変える作りを置いていない（検証済みとは言わない）
//  - 入れた写真が減ったときの、作りも場面も無い所（検証済みとは言わない）：比べて書けなかった回に残すこと／外せたが記録に書けなかった回に
//    残すこと／表示を今に合わせる前に消す順番。作りだけが無い所：外した（newlyExcluded）と消した（vanished）の片方だけを見る作り
//    （Z153 は両方を見ない）／追加済みでない回と外せなかった回の片方だけで消す作り（Z152 は両方で消す）
//  - タスク15.5 の件数の画面の添え物を読む口の壊した作り（Z155〜Z171）は EX 場面（SkyAlbumCoordinatorDetailsTests の EX1〜EX15・
//    項目は 8 つ）だけに流す。今の作りは EX 場面に流さない。壊していない所は本物と同じ流れ
//  - EX 場面の赤の無いマス（120 マス中 73）：EX1 の呼び出し・計測・ログの行・最後の回・組んだ回数／
//    EX2 の記録・計測・ログの行・最後の回・組んだ回数／EX3 の記録・呼び出し・計測・ログの行・最後の回・組んだ回数／
//    EX4 の計測・ログの行・最後の回／EX5 の記録・呼び出し・組んだ回数／EX6 の状態・記録・計測・ログの行・最後の回／
//    EX7・EX8 の記録・計測・ログの行・最後の回／EX9 の返り値・状態・呼び出し・計測・ログの行・最後の回・組んだ回数／
//    EX10 の返り値・記録・呼び出し・最後の回・組んだ回数／EX11・EX12 の記録・呼び出し・最後の回・組んだ回数／
//    EX13 の状態・記録・計測・ログの行・最後の回・組んだ回数／EX14・EX15 の状態・呼び出し・計測・ログの行・最後の回・組んだ回数
//    （どれも「書かない・呼ばない・送らない」か、ほかの場面で同じ決め事が赤になる所で、ここを変える作りを置いていない。
//    陽性対照が無いので、検証済みとは言わない）。スキャンの後の読みが最後の回を変えないこと（EX14・EX15）にも作りが無い
//  - タスク15.5 で規則の restore が非該当を保留にするので、U3 の期待が変わった（U3 で赤になる作りは M6 だけで、赤のマスは同じ）
//

import Foundation
@testable import Soramoyou
import UIKit
import XCTest

final class SkyAlbumCoordinatorPositiveControlTests: XCTestCase {
    // MARK: - 道具

    private typealias Item = SkyAlbumCoordinatorItem

    /// タスク14.1 の壊した係（1〜14）を、タスク14.1 の場面（E1〜E16）に流した破れ
    @MainActor
    private static func problems(_ flaw: FlawedCoordinator.Flaw) async -> [String] {
        await SkyAlbumCoordinatorScript.problems(SkyAlbumCoordinatorScript.taskOneScenes, FlawedCoordinator.maker(flaw))
    }

    /// タスク14.2 の壊した係（G1〜G16）を、全部の場面（E・A・Q）に流した破れ
    @MainActor
    private static func problemsOnAllScenes(_ flaw: FlawedCoordinator.Flaw) async -> [String] {
        await SkyAlbumCoordinatorScript.problems(SkyAlbumCoordinatorScript.allScenes, FlawedCoordinator.maker(flaw))
    }

    /// 赤のマス（場面の番号と項目）を、流し手の破れの文の形にし、場面の順・項目の順に並べる
    ///
    /// 台本に無い番号を書いたら、その番号の文を足す（期待と合わなくなり、陽性対照が赤のまま見つかる）
    private static func broken(_ marks: (String, [Item])...) -> [String] {
        let scenes = SkyAlbumCoordinatorScript.allScenes
        var lines: [String] = []
        for scene in scenes {
            let items = marks.filter { $0.0 == scene.code }.flatMap(\.1)
            for item in Item.allCases where items.contains(item) {
                lines.append(SkyAlbumCoordinatorScript.line(scene, item))
            }
        }
        for (code, _) in marks where !scenes.contains(where: { $0.code == code }) {
            lines.append("台本に無い場面：\(code)")
        }
        return lines
    }

    // MARK: - OFF とスキャン

    /// 陽性対照 1（タスク14.1 の指定・要件3.6）：OFF にしてもスキャンを止めない作りでは赤になる
    func testPositiveControl01KeepsScanningOnOffFails() async {
        let problems = await Self.problems(.keepsScanningOnOff)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("E9", [.record, .calls, .scan]), ("E12", [.record, .calls, .scan]), ("E16", [.record, .calls, .scan])
            ),
            "OFF でもスキャンを続ける作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 9（要件3.6）：OFF の保存に成功したときだけスキャンを止める作りでは赤になる
    func testPositiveControl09StopsScanOnlyAfterSaveFails() async {
        let problems = await Self.problems(.stopsScanOnlyAfterSave)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("E12", [.record, .calls, .scan]), ("E16", [.record, .calls, .scan])),
            "保存できたときだけ止める作りでは確かめが失敗するはず"
        )
    }

    // MARK: - OFF で消さない（要件3.7）

    /// 陽性対照 2（要件3.7）：OFF の後に記録を消す作りでは赤になる
    /// （E15 は、タスク14.2 で OFF の後の行に基準が残るようになったので赤になる）
    func testPositiveControl02ErasesOnOffFails() async {
        let problems = await Self.problems(.erasesOnOff)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("E8", [.record]), ("E9", [.record]), ("E15", [.record])),
            "OFF で記録を消す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 3（要件3.7）：OFF で状態の行を初期値に戻して書く作り（アルバムの ID・印・窓・初回スキャン済み・基準が消える）では赤になる
    /// （E15 は、タスク14.2 で OFF の後の行に基準が残るようになったので赤になる）
    func testPositiveControl03WritesInitialOnOffFails() async {
        let problems = await Self.problems(.writesInitialOnOff)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("E8", [.record]), ("E9", [.record]), ("E15", [.record])),
            "OFF で初期値に戻して書く作りでは確かめが失敗するはず"
        )
    }

    // MARK: - ON（要件3.5・4.4・10.14）

    /// 陽性対照 4（要件3.5・4.4）：ON にしたら、全写真でなければ許可を求める作りでは赤になる
    func testPositiveControl04RequestsPermissionOnEnableFails() async {
        let problems = await Self.problems(.requestsPermissionOnEnable)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("E2", [.state, .calls]), ("E5", [.calls]), ("E6", [.calls]), ("E7", [.calls])),
            "ON で許可を求める作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 5（要件10.14）：初回スキャン済みの印を見ずに件数を読む作りでは赤になる
    func testPositiveControl05IgnoresInitialScanFails() async {
        let problems = await Self.problems(.ignoresInitialScan)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("E3", [.state])),
            "初回スキャン済みの印を見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 11（要件3.7 の戻り）：ON で状態の行を初期値に ON だけ立てて書く作りでは赤になる
    func testPositiveControl11WritesInitialOnEnableFails() async {
        let problems = await Self.problems(.writesInitialOnEnable)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("E4", [.state, .record]), ("E14", [.state, .record])),
            "ON で初期値に ON だけ立てて書く作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 計測（sky_album_enabled_changed）

    /// 陽性対照 6（利用者の決定）：保存に失敗しても計測を送る作りでは赤になる
    func testPositiveControl06LogsOnSaveFailureFails() async {
        let problems = await Self.problems(.logsOnSaveFailure)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("E11", [.events]), ("E12", [.events])),
            "保存に失敗しても計測を送る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 7（利用者の決定）：同じ値でも保存して計測を送る作りでは赤になる
    func testPositiveControl07SavesSameValueFails() async {
        let problems = await Self.problems(.savesSameValue)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("E10", [.record, .events])),
            "同じ値でも保存して送る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 13（タスク14.1 の指定）：計測を送らない作りでは赤になる
    /// （E11・E12・E13・E16 は、タスク14.5 で ON・OFF の失敗に sky_album_error が付いたので赤になる）
    func testPositiveControl13NeverLogsFails() async {
        let problems = await Self.problems(.neverLogs)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("E2", [.events]), ("E3", [.events]), ("E4", [.events]), ("E5", [.events]), ("E6", [.events]),
                ("E7", [.events]), ("E8", [.events]), ("E9", [.events]), ("E11", [.events]), ("E12", [.events]),
                ("E13", [.events]), ("E14", [.events]), ("E15", [.events]), ("E16", [.events])
            ),
            "計測を送らない作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 操作の順・読めない記録・既定・表示

    /// 陽性対照 8（Claudeが決めた）：操作を順に流さない作りでは赤になる
    func testPositiveControl08RunsOperationsConcurrentlyFails() async {
        let problems = await Self.problems(.runsOperationsConcurrently)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("E15", [.state, .record, .events])),
            "操作を順に流さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 10（P9）：読めない記録を初期値として扱う作りでは赤になる（ON では読めない記録を上書きする）
    /// （E16 の計測は、タスク14.5 で OFF の読めないに sky_album_error が付いたので赤になる）
    func testPositiveControl10TreatsUnreadableAsInitialFails() async {
        let problems = await Self.problems(.treatsUnreadableAsInitial)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("E13", [.state, .record, .events]), ("E16", [.state, .events])),
            "読めない記録を初期値として扱う作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 12（要件3.2）：読み直しで、記録が無い端末を ON として扱う作りでは赤になる
    func testPositiveControl12ReloadTreatsInitialAsOnFails() async {
        let problems = await Self.problems(.reloadTreatsInitialAsOn)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("E1", [.state])),
            "記録が無い端末を ON として扱う作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 14：保存できた後に表示を決め直さない作りでは赤になる
    func testPositiveControl14KeepsStateAfterSaveFails() async {
        let problems = await Self.problems(.keepsStateAfterSave)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("E2", [.state]), ("E3", [.state]), ("E4", [.state]), ("E5", [.state]), ("E6", [.state]),
                ("E7", [.state]), ("E8", [.state]), ("E9", [.state]), ("E14", [.state])
            ),
            "保存の後に表示を決め直さない作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 復帰（タスク14.2・要件4.4・4.11）

    /// 陽性対照 G1（タスク14.2 の指定・要件4.4）：復帰で許可を求める作りでは赤になる
    func testPositiveControlG01RequestsOnBecameActiveFails() async {
        let problems = await Self.problemsOnAllScenes(.requestsOnBecameActive)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("A9", [.state, .record, .calls, .events])),
            "復帰で許可を求める作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 G2（利用者の決定：起動をまたいで比べる）：係が覚えた値と比べて送るかを決める作りでは赤になる
    func testPositiveControlG02ComparesWithMemoryFails() async {
        let problems = await Self.problemsOnAllScenes(.comparesWithMemory)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("A3", [.events]), ("A5", [.events]), ("A10", [.events])),
            "係が覚えた値と比べる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 G3：基準と今が同じでも送る作りでは赤になる
    func testPositiveControlG03LogsWithoutChangeFails() async {
        let problems = await Self.problemsOnAllScenes(.logsWithoutChange)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("A4", [.events]), ("A9", [.events]), ("Q3", [.events]), ("Q7", [.events])),
            "変わらなくても送る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 G4（利用者の決定：ON の間だけ比べる）：OFF の間も比べて書いて送る作りでは赤になる
    func testPositiveControlG04ComparesWhileOffFails() async {
        let problems = await Self.problemsOnAllScenes(.comparesWhileOff)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("A6", [.record, .events])),
            "OFF の間も比べる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 G5（P9）：復帰で、読めない記録を初期値と基準で上書きする作りでは赤になる
    func testPositiveControlG05WritesOverUnreadableFails() async {
        let problems = await Self.problemsOnAllScenes(.writesOverUnreadable)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("A7", [.record])),
            "読めない記録を上書きする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 G6（Claudeが決めた：基準が無ければ書くだけ）：基準が無くても送る作りでは赤になる
    func testPositiveControlG06LogsWithoutBaselineFails() async {
        let problems = await Self.problemsOnAllScenes(.logsWithoutBaseline)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("A2", [.events])),
            "基準が無くても送る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 G10（要件4.11）：復帰で表示を今に合わせない作りでは赤になる
    func testPositiveControlG10KeepsStateOnBecameActiveFails() async {
        let problems = await Self.problemsOnAllScenes(.keepsStateOnBecameActive)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("A2", [.state]), ("A3", [.state]), ("A4", [.state]), ("A5", [.state]), ("A8", [.state]),
                ("A9", [.state]), ("A10", [.state]), ("Q7", [.state])
            ),
            "復帰で表示を合わせない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 G11（利用者の決定：置き場が無ければ開かない）：置き場が無くても開く作りでは赤になる
    func testPositiveControlG11OpensWithoutStoreFails() async {
        let problems = await Self.problemsOnAllScenes(.opensWithoutStore)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("A1", [.record])),
            "置き場が無くても開く作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 G12（Claudeが決めた：保存できたときだけ送る）：基準の保存に失敗しても送る作りでは赤になる
    func testPositiveControlG12LogsOnBaselineSaveFailureFails() async {
        let problems = await Self.problemsOnAllScenes(.logsOnBaselineSaveFailure)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("A8", [.events])),
            "保存に失敗しても送る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 G14（Claudeが決めた：基準の保存の失敗では表示を今の許可に合わせる）：storeUnavailable にする作りでは赤になる
    func testPositiveControlG14UnavailableOnBaselineSaveFailureFails() async {
        let problems = await Self.problemsOnAllScenes(.unavailableOnBaselineSaveFailure)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("A8", [.state])),
            "基準の保存の失敗で storeUnavailable にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 G16：復帰で基準を書かない作りでは赤になる
    func testPositiveControlG16SkipsBaselineOnBecameActiveFails() async {
        let problems = await Self.problemsOnAllScenes(.skipsBaselineOnBecameActive)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("A2", [.record]), ("A3", [.record]), ("A5", [.record]), ("A8", [.record, .events]), ("A10", [.record])
            ),
            "復帰で基準を書かない作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 説明の「続ける」と ON の基準（タスク14.2・要件4.1〜4.3・4.10）

    /// 陽性対照 G7（Claudeが決めた：求める操作も同じ列に通す）：「続ける」を列に並べない作りでは赤になる
    func testPositiveControlG07RequestBypassesQueueFails() async {
        let problems = await Self.problemsOnAllScenes(.requestBypassesQueue)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("Q3", [.record, .events])),
            "求める操作を列に並べない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 G8（要件4.1〜4.3・4.10）：ON・未決定かを見ずに求める作りでは赤になる
    func testPositiveControlG08RequestsRegardlessFails() async {
        let problems = await Self.problemsOnAllScenes(.requestsRegardless)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("Q4", [.record, .calls, .events]), ("Q5", [.calls, .events]), ("Q8", [.calls, .events])),
            "ON・未決定かを見ずに求める作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 G9（利用者が選んだ「ON の間だけ」の説明：ON にした保存で基準を今の値に合わせる）：ON の保存で基準を書かない作りでは赤になる
    func testPositiveControlG09SkipsBaselineOnEnableFails() async {
        let problems = await Self.problemsOnAllScenes(.skipsBaselineOnEnable)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("E2", [.record]), ("E3", [.record]), ("E4", [.record]), ("E5", [.record]), ("E6", [.record]),
                ("E7", [.record]), ("E14", [.record]), ("E15", [.record]), ("A10", [.record, .events])
            ),
            "ON の保存で基準を書かない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 G13（Claudeが決めた：求めた後は基準を書く）：求めた後に基準を書かない作りでは赤になる
    func testPositiveControlG13SkipsBaselineAfterRequestFails() async {
        let problems = await Self.problemsOnAllScenes(.skipsBaselineAfterRequest)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("Q1", [.record]), ("Q2", [.record]), ("Q3", [.events]), ("Q7", [.events])),
            "求めた後に基準を書かない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 G17（要件4.2・4.3）：「続ける」で求めない作りでは赤になる
    func testPositiveControlG17NeverRequestsFails() async {
        let problems = await Self.problemsOnAllScenes(.neverRequests)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("Q1", [.state, .record, .calls, .events]), ("Q2", [.state, .record, .calls, .events]),
                ("Q3", [.state, .record, .calls, .events]), ("Q7", [.state, .record, .calls, .events])
            ),
            "続けるで求めない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 G15（P9）：記録が読めなくても求める作りでは赤になる
    func testPositiveControlG15RequestsWhenUnreadableFails() async {
        let problems = await Self.problemsOnAllScenes(.requestsWhenUnreadable)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("Q6", [.calls])),
            "読めない記録でも求める作りでは確かめが失敗するはず"
        )
    }

    // MARK: - スキャン（タスク14.3。S 場面だけに流す）

    private typealias ScanItem = SkyAlbumCoordinatorScanItem

    /// タスク14.3 の壊した係（S1〜S27）を、S 場面に流した破れ
    @MainActor
    private static func scanProblems(_ flaw: FlawedCoordinator.Flaw) async -> [String] {
        await SkyAlbumCoordinatorScanScript.problems(SkyAlbumCoordinatorScanScript.allScenes, FlawedCoordinator.maker(flaw))
    }

    /// S 場面の赤のマスを、流し手の破れの文の形にし、場面の順・項目の順に並べる（台本に無い番号は、その番号の文を足す）
    private static func brokenScan(_ marks: (String, [ScanItem])...) -> [String] {
        let scenes = SkyAlbumCoordinatorScanScript.allScenes
        var lines: [String] = []
        for scene in scenes {
            let items = marks.filter { $0.0 == scene.code }.flatMap(\.1)
            for item in ScanItem.allCases where items.contains(item) {
                lines.append(SkyAlbumCoordinatorScanScript.line(scene, item))
            }
        }
        for (code, _) in marks where !scenes.contains(where: { $0.code == code }) {
            lines.append("台本に無い場面：\(code)")
        }
        return lines
    }

    /// 状態・記録・呼び出し・計測・最後の回の 5 つ（途中を写さない場面で、全部が赤になるとき）
    private static let allButMidway: [ScanItem] = [.state, .record, .calls, .events, .lastScan]

    /// 陽性対照 S1（要件3.2・5.1）：OFF の間も始める作りでは赤になる
    func testPositiveControlS01StartsWhileOffFails() async {
        let problems = await Self.scanProblems(.startsWhileOff)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenScan(("S3", [.record, .calls, .events, .lastScan])),
            "OFF の間も始める作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S2：初回の前に印を書かない作りでは赤になる
    func testPositiveControlS02SkipsTokenBeforeInitialFails() async {
        let problems = await Self.scanProblems(.skipsTokenBeforeInitial)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenScan(
                ("S1", [.record, .calls]), ("S9", [.record, .calls]), ("S10", [.record, .calls]), ("S11", [.record, .calls]),
                ("S17", [.record, .calls]), ("S19", [.calls]), ("S23", [.record, .calls, .events, .lastScan])
            ),
            "初回の前に印を書かない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S3：印を毎回読んで書き直す作りでは赤になる
    func testPositiveControlS03RewritesTokenEveryScanFails() async {
        let problems = await Self.scanProblems(.rewritesTokenEveryScan)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenScan(
                ("S2", [.record, .calls]), ("S7", [.record, .calls]), ("S8", [.record, .calls]), ("S15", [.record, .calls]),
                ("S16", [.record, .calls]), ("S18", [.state, .calls, .events, .lastScan]), ("S20", [.record, .calls]),
                ("S21", [.record, .calls]), ("S22", [.record, .calls]), ("S24", [.record, .calls]), ("S26", [.record, .calls])
            ),
            "印を毎回書き直す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S4：初回の印を写真の並びの後に読む作りでは赤になる
    func testPositiveControlS04ReadsTokenAfterLibraryFails() async {
        let problems = await Self.scanProblems(.readsTokenAfterLibrary)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenScan(
                ("S1", [.calls]), ("S9", [.calls]), ("S10", [.calls]), ("S11", [.calls]), ("S17", [.calls]), ("S19", [.calls]),
                ("S23", [.calls])
            ),
            "印を並びの後に読む作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S5（設計の Error Handling）：印が読めなければ始めない作りでは赤になる
    func testPositiveControlS05StopsWhenTokenUnreadableFails() async {
        let problems = await Self.scanProblems(.stopsWhenTokenUnreadable)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenScan(("S19", Self.allButMidway)),
            "印が読めなければ始めない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S6（要件10.14）：回し終えても初回スキャン済みを書かない作りでは赤になる
    func testPositiveControlS06NeverWritesInitialCompletedFails() async {
        let problems = await Self.scanProblems(.neverWritesInitialCompleted)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenScan(
                ("S1", [.state, .record]), ("S2", [.state, .record]), ("S17", [.state, .record]), ("S19", [.state, .record]),
                ("S20", [.state, .record, .events]), ("S21", [.state, .record]), ("S24", [.state, .record]), ("S26", [.record])
            ),
            "初回スキャン済みを書かない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S7（要件5.7）：中断・止まったでも初回スキャン済みを書く作りでは赤になる
    func testPositiveControlS07WritesInitialCompletedWhenStoppedFails() async {
        let problems = await Self.scanProblems(.writesInitialCompletedWhenStopped)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenScan(
                ("S9", [.state, .record]), ("S10", [.state, .record]), ("S11", [.state, .record]), ("S16", [.record]),
                ("S18", [.state, .record, .events]), ("S22", [.state, .record])
            ),
            "止まっても初回スキャン済みを書く作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S8（要件5.15・10.2）：新しい写真に再スキャンの規則を使う作りでは赤になる
    func testPositiveControlS08NewPhotosUseRescanRuleFails() async {
        let problems = await Self.scanProblems(.newPhotosUseRescanRule)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenScan(("S7", Self.allButMidway)),
            "新しい写真に再スキャンの規則を使う作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S9（D11）：背面に回っても止めない作りでは赤になる
    func testPositiveControlS09IgnoresBackgroundFails() async {
        let problems = await Self.scanProblems(.ignoresBackground)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenScan(("S10", Self.allButMidway), ("S11", Self.allButMidway), ("S13", Self.allButMidway)),
            "背面で止めない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S10（利用者の決定）：背面で止めたスキャンを復帰で始め直す作りでは赤になる
    func testPositiveControlS10RestartsAfterBackgroundFails() async {
        let problems = await Self.scanProblems(.restartsAfterBackground)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenScan(("S11", Self.allButMidway)),
            "復帰で自動で始め直す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S11：始める前の止める知らせを見ない（世代なし）作りでは赤になる
    func testPositiveControlS11IgnoresGenerationFails() async {
        let problems = await Self.scanProblems(.ignoresGeneration)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenScan(
                ("S12", [.record, .calls, .events]), ("S13", Self.allButMidway), ("S14", Self.allButMidway),
                ("S23", Self.allButMidway)
            ),
            "世代を見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S12：2 回目の startScan も並べる作りでは赤になる
    func testPositiveControlS12QueuesSecondStartFails() async {
        let problems = await Self.scanProblems(.queuesSecondStart)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenScan(("S15", [.calls, .events, .lastScan])),
            "2 回目も並べる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S13：始めたときに scanning を出さない作りでは赤になる
    func testPositiveControlS13SkipsInitialScanningFails() async {
        let problems = await Self.scanProblems(.skipsInitialScanning)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenScan(("S1", [.midway])),
            "始めたときに scanning を出さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S14（要件5.3）：流れの値を表示に写さない作りでは赤になる
    func testPositiveControlS14IgnoresStreamValuesFails() async {
        let problems = await Self.scanProblems(.ignoresStreamValues)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenScan(("S21", [.midway])),
            "流れの値を写さない作りでは確かめが失敗するはず"
        )
    }

    /// 「途中」の待ち合わせの陽性対照（タスク14.3 のテストの揺れの直し・利用者が決めた）：
    /// 係が流れの値を遅れて写しても、「途中」を読む場面（S1・S21）は緑のまま。
    /// 遅れて写す作りは壊した作りではないので、赤を求める assertFlawCaught でなく、破れが無いことを確かめる
    func testLateStreamCopyKeepsMidwayGreen() async {
        let scenes = SkyAlbumCoordinatorScanScript.allScenes.filter { $0.captureAt != nil }
        // 「途中」を読む場面が 0 になって空のまま緑にならないよう、流す場面を先に確かめる
        XCTAssertEqual(scenes.map(\.code), ["S1", "S21"], "「途中」を読む場面が変わったら、この確かめも見直す")
        let problems = await SkyAlbumCoordinatorScanScript.problems(scenes, FlawedCoordinator.maker(.copiesStreamValuesLate))
        XCTAssertEqual(problems, [], "係が遅れて写しても、「途中」は待ち合わせで緑のままのはず")
    }

    /// 陽性対照 S15：スキャンを列に通さない作りでは赤になる（復帰の確かめ直しがスキャンの途中に割り込む）
    func testPositiveControlS15BypassesQueueFails() async {
        let problems = await Self.scanProblems(.bypassesQueue)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenScan(("S17", [.record, .events])),
            "スキャンを列に通さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S16（要件15）：ms_per_photo を判定と未処理の合計で割る作りでは赤になる
    func testPositiveControlS16DividesByAllPhotosFails() async {
        let problems = await Self.scanProblems(.dividesByAllPhotos)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenScan(
                ("S7", [.events]), ("S9", [.events]), ("S10", [.events]), ("S11", [.events]), ("S16", [.events])
            ),
            "未処理も入れて割る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S17（要件15）：止まったのに completed で送る作りでは赤になる
    func testPositiveControlS17ReportsStopAsCompletedFails() async {
        let problems = await Self.scanProblems(.reportsStopAsCompleted)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenScan(
                ("S9", [.events]), ("S10", [.events]), ("S11", [.events]), ("S16", [.events]), ("S18", [.events]),
                ("S22", [.events])
            ),
            "止まっても completed で送る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S18（利用者の決定・要件15）：本機能のエラーで止まっても sky_album_error を送らない作りでは赤になる
    func testPositiveControlS18NeverSendsScanErrorFails() async {
        let problems = await Self.scanProblems(.neverSendsScanError)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenScan(("S16", [.events]), ("S18", [.events])),
            "止まったエラーを送らない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S19（要件10.14・10.2・10.3）：種類を見ない作りでは赤になる
    func testPositiveControlS19IgnoresKindFails() async {
        let problems = await Self.scanProblems(.ignoresKind)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenScan(("S6", Self.allButMidway), ("S25", [.record, .calls, .events, .lastScan])),
            "種類を見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S20：走り終えた回を最後の回に残さない作りでは赤になる
    func testPositiveControlS20ClearsLastScanFails() async {
        let problems = await Self.scanProblems(.clearsLastScan)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenScan(
                ("S1", [.lastScan]), ("S2", [.lastScan]), ("S7", [.lastScan]), ("S8", [.lastScan]), ("S9", [.lastScan]),
                ("S10", [.lastScan]), ("S11", [.lastScan]), ("S15", [.lastScan]), ("S16", [.lastScan]), ("S17", [.lastScan]),
                ("S18", [.lastScan]), ("S19", [.lastScan]), ("S20", [.lastScan]), ("S21", [.lastScan]), ("S22", [.lastScan]),
                ("S24", [.lastScan])
            ),
            "最後の回を残さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S21（要件10.6）：再スキャンに初回の規則を使う作りでは赤になる
    func testPositiveControlS21RescanUsesInitialRuleFails() async {
        let problems = await Self.scanProblems(.rescanUsesInitialRule)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenScan(("S8", Self.allButMidway), ("S15", Self.allButMidway)),
            "再スキャンに初回の規則を使う作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S22：世代を列の頭でしか見ない作りでは赤になる（準備の途中の止める知らせを拾わない）
    func testPositiveControlS22ChecksGenerationOnlyAtHeadFails() async {
        let problems = await Self.scanProblems(.checksGenerationOnlyAtHead)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenScan(("S23", Self.allButMidway)),
            "世代を頭でしか見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S23（要件5.11）：列の操作の Task をそのまま返す作りでは赤になる（取り消しでスキャンが止まる）
    func testPositiveControlS23ReturnsQueueTaskFails() async {
        let problems = await Self.scanProblems(.returnsQueueTask)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenScan(("S24", Self.allButMidway)),
            "列の操作の Task を返す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S24（要件15）：何も流さずに閉じたら終わったを送らない作りでは赤になる
    func testPositiveControlS24SkipsFinishedOnEmptyStreamFails() async {
        let problems = await Self.scanProblems(.skipsFinishedOnEmptyStream)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenScan(("S22", [.events])),
            "空の流れで終わったを送らない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S25（要件4.5〜4.10）：全写真の許可かを見ずに始める作りでは赤になる
    func testPositiveControlS25IgnoresPermissionFails() async {
        let problems = await Self.scanProblems(.ignoresPermission)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenScan(("S4", [.calls])),
            "許可を見ずに始める作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S26（要件15）：記録の失敗で sky_album_error を送らない作りでは赤になる
    func testPositiveControlS26SkipsStoreFailureErrorFails() async {
        let problems = await Self.scanProblems(.skipsStoreFailureError)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenScan(("S5", [.events]), ("S20", [.events])),
            "記録の失敗を送らない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S27：OFF を保存しても最後の回を消さない作りでは赤になる
    func testPositiveControlS27KeepsLastScanOnOffFails() async {
        let problems = await Self.scanProblems(.keepsLastScanOnOff)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenScan(("S26", [.lastScan])),
            "OFF で最後の回を消さない作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 低電力の表（タスク14.3・要件12.5）

    /// 低電力の表に壊した係を流した破れ
    @MainActor
    private static func lowPowerProblems(_ flaw: FlawedCoordinator.Flaw) -> [String] {
        SkyAlbumCoordinatorLowPowerTable.problems(FlawedCoordinator.maker(flaw))
    }

    /// 陽性対照 L1：新しい写真の前にも知らせを出す作りでは赤になる
    @MainActor
    func testPositiveControlL1LowPowerNoticeForNewPhotosFails() async {
        SkyRuleTable.assertFlawCaught(
            Self.lowPowerProblems(.lowPowerNoticeForNewPhotos), expected: ["新しい写真・低電力：期待と違う"],
            "新しい写真にも知らせを出す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 L2：低電力モードかを見ない作りでは赤になる
    @MainActor
    func testPositiveControlL2IgnoresLowPowerModeFails() async {
        SkyRuleTable.assertFlawCaught(
            Self.lowPowerProblems(.ignoresLowPowerMode),
            expected: ["初回・低電力でない：期待と違う", "再スキャン・低電力でない：期待と違う"],
            "低電力モードを見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 L3：知らせを出さない作りでは赤になる
    @MainActor
    func testPositiveControlL3NeverNoticesLowPowerFails() async {
        SkyRuleTable.assertFlawCaught(
            Self.lowPowerProblems(.neverNoticesLowPower),
            expected: ["初回・低電力：期待と違う", "再スキャン・低電力：期待と違う"],
            "知らせを出さない作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 画面を開いたときと作り直し（タスク14.4。V・W 場面だけに流す）

    private typealias OpenItem = SkyAlbumCoordinatorOpenItem

    /// タスク14.4 とタスク18.2 の壊した係（K1〜K33・K12b）を、V・W 場面に流した破れ
    @MainActor
    private static func openProblems(_ flaw: FlawedCoordinator.Flaw) async -> [String] {
        await SkyAlbumCoordinatorOpenScript.problems(SkyAlbumCoordinatorOpenScript.allScenes, FlawedCoordinator.maker(flaw))
    }

    /// V・W 場面の赤のマスを、流し手の破れの文の形にし、場面の順・項目の順に並べる（台本に無い番号は、その番号の文を足す）
    private static func brokenOpen(_ marks: (String, [OpenItem])...) -> [String] {
        let scenes = SkyAlbumCoordinatorOpenScript.allScenes
        var lines: [String] = []
        for scene in scenes {
            let items = marks.filter { $0.0 == scene.code }.flatMap(\.1)
            for item in OpenItem.allCases where items.contains(item) {
                lines.append(SkyAlbumCoordinatorOpenScript.line(scene, item))
            }
        }
        for (code, _) in marks where !scenes.contains(where: { $0.code == code }) {
            lines.append("台本に無い場面：\(code)")
        }
        return lines
    }

    /// 陽性対照 K1（要件4.14・9.13）：準備の許可の不足を「消えた」に写す作りでは、許可を戻して読み直したときに赤になる
    func testPositiveControlK01PermissionAsMissingFails() async {
        let problems = await Self.openProblems(.permissionAsMissing)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenOpen(("V9", [.state])), "許可の不足を消えたに写す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 K2：記録にアルバムの ID が無くても準備を呼ぶ（名前で探す）作りでは赤になる
    func testPositiveControlK02PreparesWithoutAlbumIDFails() async {
        let problems = await Self.openProblems(.preparesWithoutAlbumID)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenOpen(("V14", [.calls]), ("V25", [.state, .calls])),
            "ID が無くても準備を呼ぶ作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 K3（要件9.14・R2）：消えたとき空の中身として比べる作りでは赤になる
    func testPositiveControlK03ComparesWhenMissingFails() async {
        let problems = await Self.openProblems(.comparesWhenMissing)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenOpen(
                ("V7", [.state, .record, .calls, .events]), ("V8", [.state, .record, .calls, .events]),
                ("V22", [.record, .calls, .events]), ("V24", [.state, .record, .calls, .events]),
                ("W1", [.state, .record, .calls, .events]), ("W6", [.state, .record, .calls, .events]),
                ("W7", [.record, .calls, .events])
            ),
            "消えたときに比べる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 K4（要件9.15・タスク18.2 で向きを逆にした）：取れない除外を記録から取り除く作りでは赤になる
    ///
    /// 取り除くと件数からも消えるので、1 回だけ開く V4・V5・V28 では状態は本物と同じ。赤になるのは記録
    func testPositiveControlK04RemovesVanishedExclusionsFails() async {
        let problems = await Self.openProblems(.removesVanishedExclusions)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenOpen(
                ("V4", [.record]), ("V5", [.record]), ("V26", [.record, .calls]), ("V27", [.state, .record, .calls]),
                ("V28", [.record])
            ),
            "取れない除外を取り除く作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 K5（タスク10.8 の申し送り②）：今もある写真の読みが投げたら空を渡して比べる作りでは赤になる
    func testPositiveControlK05ComparesWithEmptyOnReadFailureFails() async {
        let problems = await Self.openProblems(.comparesWithEmptyOnReadFailure)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenOpen(("V10", [.record]), ("V26", [.state])),
            "読みの失敗を空として比べる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 K6（要件9.9 の 1 回の保存）：書き換えと取り除きを 2 回に分けて保存する作りでは赤になる
    func testPositiveControlK06SavesInTwoCommitsFails() async {
        let problems = await Self.openProblems(.savesInTwoCommits)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenOpen(("V4", [.record])), "2 回に分けて保存する作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 K7（要件15）：取り除いた写真も sky_album_removed に数える作りでは赤になる
    /// （タスク18.2 で V5 は何も取り除かなくなったので抜けた・利用者の決定）
    func testPositiveControlK07CountsRemovalsAsRemovedFails() async {
        let problems = await Self.openProblems(.countsRemovalsAsRemoved)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenOpen(("V3", [.events]), ("V4", [.events])),
            "取り除いた写真も数える作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 K8（要件15）：保存に失敗しても sky_album_removed を送る作りでは赤になる
    func testPositiveControlK08LogsRemovedOnSaveFailureFails() async {
        let problems = await Self.openProblems(.logsRemovedOnSaveFailure)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenOpen(("V17", [.events])), "保存の失敗でも送る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 K9（要件8.8）：消えたことを覚えない作りでは、ほかの読み直しの後に赤になる
    func testPositiveControlK09ForgetsMissingFails() async {
        let problems = await Self.openProblems(.forgetsMissing)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenOpen(("V8", [.state]), ("W6", [.state])), "消えたことを覚えない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 K10：消えた覚えを旗で持つ作りでは、作り直した後も albumMissing のままで赤になる
    func testPositiveControlK10MissingAsFlagFails() async {
        let problems = await Self.openProblems(.missingAsFlag)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenOpen(("W1", [.state])), "消えた覚えを旗で持つ作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 K11（R4 と同じ考え・タスク18.2 で「取り除く」から「件数から外す」に替えた）：
    /// アルバムにある除外も、取れないとして件数から外す作りでは赤になる
    func testPositiveControlK11HidesExclusionsInAlbumFails() async {
        let problems = await Self.openProblems(.hidesExclusionsInAlbum)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenOpen(("V6", [.state])), "アルバムにある除外も件数から外す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 K12（要件9.8）：今もある写真を追加済みだけで読む作りでは、生きている除外が件数から外れて赤になる
    /// （V28 では、また取れた除外の時刻も外れない）
    func testPositiveControlK12ReadsExistingForAddedOnlyFails() async {
        let problems = await Self.openProblems(.readsExistingForAddedOnly)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenOpen(
                ("V1", [.state, .calls]), ("V4", [.state, .calls]), ("V5", [.calls]), ("V6", [.calls]),
                ("V26", [.state, .calls]), ("V27", [.state, .calls]), ("V28", [.state, .record, .calls])
            ),
            "追加済みだけで読む作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 K12b（タスク10.8 の申し送り①）：今もある写真を除外だけで読む作りでは、外した写真が取り除かれて赤になる
    func testPositiveControlK12bReadsExistingForExcludedOnlyFails() async {
        let problems = await Self.openProblems(.readsExistingForExcludedOnly)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenOpen(
                ("V1", [.calls]), ("V2", [.state, .record, .calls, .events]), ("V3", [.calls]),
                ("V4", [.state, .record, .calls, .events]), ("V6", [.calls]), ("V10", [.calls]), ("V17", [.calls]),
                ("V18", [.state, .record, .calls, .events]), ("V20", [.calls]), ("V21", [.calls]),
                ("V26", [.calls]), ("V27", [.calls]), ("V28", [.calls])
            ),
            "除外だけで読む作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 K13（問2 の裏）：中身が空のアルバムを「消えた」として扱う作りでは赤になる
    func testPositiveControlK13EmptyAlbumAsMissingFails() async {
        let problems = await Self.openProblems(.emptyAlbumAsMissing)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenOpen(("V18", [.state, .record, .calls, .events, .title])),
            "空のアルバムを消えたにする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 K14（要件8.13）：名前を写さない作りでは赤になる
    func testPositiveControlK14SkipsAlbumTitleFails() async {
        let problems = await Self.openProblems(.skipsAlbumTitle)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenOpen(
                ("V1", [.title]), ("V2", [.title]), ("V3", [.title]), ("V4", [.title]), ("V5", [.title]), ("V6", [.title]),
                ("V10", [.title]), ("V16", [.title]), ("V17", [.title]), ("V18", [.title]), ("V19", [.title]),
                ("V20", [.title]), ("V21", [.title]), ("V26", [.title]), ("V27", [.title]), ("V28", [.title]),
                ("W1", [.title]), ("W2", [.title])
            ),
            "名前を写さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 K15（要件3.6）：OFF の間も開いたときに比べる作りでは赤になる
    func testPositiveControlK15OpensWhileOffFails() async {
        let problems = await Self.openProblems(.opensWhileOff)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenOpen(("V11", [.record, .calls, .events, .title])),
            "OFF でも比べる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 K16：作り直しの合図（記録に ID が無い）でも sky_album_error を送る作りでは赤になる
    func testPositiveControlK16SendsErrorOnRecreateSignalFails() async {
        let problems = await Self.openProblems(.sendsErrorOnRecreateSignal)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenOpen(("W3", [.events])), "合図でエラーを送る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 K17（要件15）：作り直しの、作る口の失敗と記録の失敗で sky_album_error を送らない作りでは赤になる
    func testPositiveControlK17SkipsRecreateFailureErrorFails() async {
        let problems = await Self.openProblems(.skipsRecreateFailureError)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenOpen(("W6", [.events]), ("W7", [.events]), ("W8", [.events])),
            "作り直しの失敗を送らない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 K18（要件4.14）：許可を見ずに作り直しの出口を呼ぶ作りでは赤になる
    func testPositiveControlK18RecreatesWithoutPermissionFails() async {
        let problems = await Self.openProblems(.recreatesWithoutPermission)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenOpen(("W4", [.calls, .events])), "許可を見ずに作り直す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 K19（タスク14.3 の申し送り）：比べる操作を列に通さない作りでは、スキャン中に比べて赤になる
    func testPositiveControlK19OpenBypassesQueueFails() async {
        let problems = await Self.openProblems(.openBypassesQueue)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenOpen(("V21", [.calls])), "列に通さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 K20（要件8.9・タスクの文の名指し）：消えたと分かったら、その場で作り直す作りでは赤になる
    func testPositiveControlK20RecreatesOnMissingFails() async {
        let problems = await Self.openProblems(.recreatesOnMissing)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenOpen(
                ("V7", [.state, .record, .calls, .title]), ("V8", [.state, .record, .calls, .title]),
                ("V22", [.record, .calls, .title]), ("V24", [.state, .record, .calls, .title]),
                ("W1", [.calls]), ("W6", [.calls]), ("W7", [.record, .calls])
            ),
            "利用者の操作なしに作り直す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 K21（要件15）：作り直しの途中の許可の不足で sky_album_error を送らない作りでは赤になる
    func testPositiveControlK21SkipsRecreatePermissionErrorFails() async {
        let problems = await Self.openProblems(.skipsRecreatePermissionError)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenOpen(("W9", [.events])), "途中の許可の不足を送らない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 K22（要件9.9）：ライブラリから消えた追加済みを取り除かない作りでは赤になる
    func testPositiveControlK22KeepsVanishedAddedFails() async {
        let problems = await Self.openProblems(.keepsVanishedAdded)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenOpen(("V3", [.state, .record]), ("V4", [.state, .record])),
            "消えた追加済みを残す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 K23：作り直しで失敗しても nil を返す作りでは赤になる（画面が失敗を出せない）
    func testPositiveControlK23ReturnsNilOnRecreateFailureFails() async {
        let problems = await Self.openProblems(.returnsNilOnRecreateFailure)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenOpen(
                ("W3", [.returned]), ("W4", [.returned]), ("W6", [.returned]), ("W7", [.returned]), ("W8", [.returned]),
                ("W9", [.returned])
            ),
            "失敗しても nil を返す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 K24：開いたときに全写真の許可かを見ずに準備を呼ぶ作りでは、限定のときに写真ライブラリを呼んで赤になる
    ///
    /// 偽物の写真ライブラリは、許可の門で止めても呼び出しを残す。準備は許可の不足を返すので、壊した作りでも比べず、
    /// 表示（needsPermission）・記録・名前は本物と同じになる。赤になるのは V12 の呼び出しだけ（比べないことの確かめにはならない）
    func testPositiveControlK24OpensWithoutPermissionFails() async {
        let problems = await Self.openProblems(.opensWithoutPermission)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenOpen(("V12", [.calls])), "許可を見ずに準備を呼ぶ作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 K25：開いたときに初回スキャン済みかを見ない作りでは、初回の前でもアルバムを読んで赤になる
    ///
    /// 初回の前の状態の行にもアルバムの ID があるので、準備がアルバムを読めて名前を写す。記録が空なので比べず、
    /// 表示は本物と同じ readyForInitialScan。赤になるのは V13 の呼び出しと名前
    func testPositiveControlK25OpensBeforeInitialScanFails() async {
        let problems = await Self.openProblems(.opensBeforeInitialScan)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenOpen(("V13", [.calls, .title])), "初回の前に準備を呼ぶ作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 K26：OFF の間も作り直しの出口を呼ぶ作りでは赤になる
    ///
    /// 許可は本物と同じく見る。出口が作り直して新しい ID と確認待ちへ戻した記録を書き、名前を写す。
    /// 表示は off のまま・返り値は nil・計測は送らない。赤になるのは W5 の記録・呼び出し・名前
    func testPositiveControlK26RecreatesWhileOffFails() async {
        let problems = await Self.openProblems(.recreatesWhileOff)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenOpen(("W5", [.record, .calls, .title])), "OFF でも作り直す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 K27（要件9.15・タスク18.2）：覚えた取れない除外を、件数を読むときに渡さない作りでは赤になる
    /// （V27 は最後にはまた取れているので、変わらない）
    func testPositiveControlK27CountsUnreachableFails() async {
        let problems = await Self.openProblems(.countsUnreachable)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenOpen(
                ("V4", [.state]), ("V5", [.state]), ("V24", [.state]), ("V25", [.state]), ("V26", [.state]), ("V28", [.state])
            ),
            "取れない除外も件数に出す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 K28（要件9.15・タスク18.2）：アルバムが消えたと分かった回に除外を読まない作りでは赤になる
    /// （W1 の除外は取れるので、赤になるのは呼び出しだけ）
    func testPositiveControlK28SkipsUnreachableWhenMissingFails() async {
        let problems = await Self.openProblems(.skipsUnreachableWhenMissing)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenOpen(("V24", [.state, .calls]), ("W1", [.calls])),
            "消えた回に除外を読まない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 K29（要件9.15・タスク18.2）：記録にアルバムの ID が無い回に除外を読まない作りでは赤になる
    func testPositiveControlK29SkipsUnreachableWithoutAlbumIDFails() async {
        let problems = await Self.openProblems(.skipsUnreachableWithoutAlbumID)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenOpen(("V25", [.state, .calls])), "ID が無い回に除外を読まない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 K30（タスク18.2・Claudeが決めた：読めなければ前の覚えのまま）：読みが投げたら覚えを空にする作りでは赤になる
    func testPositiveControlK30ForgetsUnreachableOnReadFailureFails() async {
        let problems = await Self.openProblems(.forgetsUnreachableOnReadFailure)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenOpen(("V26", [.state])), "読めない回に覚えを空にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 K31（要件9.15・タスク18.2）：また取れた除外を覚えから外さない作りでは、件数に戻らずに赤になる
    func testPositiveControlK31KeepsUnreachableForeverFails() async {
        let problems = await Self.openProblems(.keepsUnreachableForever)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenOpen(("V27", [.state])), "また取れても件数に戻さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 K32（タスク18.2・Claudeが決めた）：また取れた除外の、消えた時刻を外さない作りでは赤になる
    func testPositiveControlK32KeepsDeletionTimeFails() async {
        let problems = await Self.openProblems(.keepsDeletionTime)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenOpen(("V28", [.record])), "また取れても時刻を外さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 K33（タスク18.2・Claudeが決めた）：まだ取れない除外の、消えた時刻も外す作りでは赤になる
    func testPositiveControlK33ClearsTimeOfUnreachableFails() async {
        let problems = await Self.openProblems(.clearsTimeOfUnreachable)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenOpen(("V28", [.record])), "取れない除外の時刻も外す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z23（タスク15.1 の問7・利用者の決定：置き場が無ければ開かない）：画面を開いたときに、置き場が無くても開く作りでは赤になる
    ///
    /// 読んだ状態の行は初期値（OFF）なので、壊した作りでも比べず off になり、呼ばず・送らず・名前は nil のまま。
    /// 赤になるのは V23 の記録（場面の後に置き場ができる）だけ。ほかの場面は置き場があるので本物と同じ
    func testPositiveControlZ23OpensStoreOnOpenFails() async {
        let problems = await Self.openProblems(.opensStoreOnOpen)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenOpen(("V23", [.record])), "置き場が無くても開く作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 追加の確定（タスク14.5 の前半。C10 は E 場面に、ほかは P 場面だけに流す）

    private typealias ApplyItem = SkyAlbumCoordinatorApplyItem

    /// タスク14.5 の壊した係（C10 のほか）を、P 場面に流した破れ
    @MainActor
    private static func applyProblems(_ flaw: FlawedCoordinator.Flaw) async -> [String] {
        await SkyAlbumCoordinatorApplyScript.problems(SkyAlbumCoordinatorApplyScript.allScenes, FlawedCoordinator.maker(flaw))
    }

    /// P 場面の赤のマスを、流し手の破れの文の形にし、場面の順・項目の順に並べる（台本に無い番号は、その番号の文を足す）
    private static func brokenApply(_ marks: (String, [ApplyItem])...) -> [String] {
        let scenes = SkyAlbumCoordinatorApplyScript.allScenes
        var lines: [String] = []
        for scene in scenes {
            let items = marks.filter { $0.0 == scene.code }.flatMap(\.1)
            for item in ApplyItem.allCases where items.contains(item) {
                lines.append(SkyAlbumCoordinatorApplyScript.line(scene, item))
            }
        }
        for (code, _) in marks where !scenes.contains(where: { $0.code == code }) {
            lines.append("台本に無い場面：\(code)")
        }
        return lines
    }

    /// 陽性対照 C1（要件15 の補足）：excluded_count に採らなかった保留を数えない作りでは赤になる
    func testPositiveControlC01ExcludedCountSkipsHoldFails() async {
        let problems = await Self.applyProblems(.excludedCountSkipsHold)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenApply(("P1", [.events]), ("P5", [.events])),
            "採らなかった保留を数えない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 C2（12.3・14.4 の申し送り）：作り直しで作ったアルバムを覚えない作りでは、作り直しの後の確定が「使い回した」になって赤になる
    func testPositiveControlC02SkipsCreatedMemoryOnRecreateFails() async {
        let problems = await Self.applyProblems(.skipsCreatedMemoryOnRecreate)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenApply(("P5", [.events])), "作り直しの後を使い回したにする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 C3（相談役の指摘）：確定で作ったアルバムを覚えない作りでは、渡すのが失敗したやり直しが「使い回した」になって赤になる
    func testPositiveControlC03SkipsCreatedMemoryOnApplyFails() async {
        let problems = await Self.applyProblems(.skipsCreatedMemoryOnApply)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenApply(("P6", [.events])), "やり直しを使い回したにする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 C4（要件8.6）：同じ名前のアルバムがあって選択が無いのに作る作りでは赤になる
    func testPositiveControlC04CreatesWithoutChoiceFails() async {
        let problems = await Self.applyProblems(.createsWithoutChoice)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenApply(
                ("P11", [.state, .record, .calls, .events, .title, .returned]), ("P12", [.record, .calls, .events, .returned])
            ),
            "選択を待たずに作る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 C5（12.1 の申し送り）：「使う」の ID が一覧にあるかを見ない作りでは、違う名前のアルバムを使って赤になる
    func testPositiveControlC05UsesUnlistedAlbumFails() async {
        let problems = await Self.applyProblems(.usesUnlistedAlbum)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenApply(("P13", [.state, .record, .calls, .events, .title, .returned])),
            "一覧に無い ID を使う作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 C6（要件8.18）：選択を記録に書かずに渡す作りでは赤になる
    ///
    /// P23 は選択の保存が失敗する場面なので、書かない作りは失敗せずに渡す（記録の段の保存で同じ失敗に当たるので、
    /// 状態・記録・計測・ログの行は本物と同じになる）。赤になるのは呼び出し・名前・返り値
    func testPositiveControlC06SkipsSelectionSaveFails() async {
        let problems = await Self.applyProblems(.skipsSelectionSave)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenApply(
                ("P1", [.record]), ("P5", [.record]), ("P7", [.record]), ("P9", [.record]), ("P11", [.record]),
                ("P12", [.state, .record, .calls, .events, .returned]), ("P15", [.record]), ("P23", [.calls, .title, .returned]),
                ("P24", [.record])
            ),
            "選択を書かずに渡す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 C7（問5）：外した空だけの確定でも準備を呼ぶ作りでは赤になる
    func testPositiveControlC07PreparesForExclusionsOnlyFails() async {
        let problems = await Self.applyProblems(.preparesForExclusionsOnly)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenApply(("P7", [.calls])), "外した空だけで準備を呼ぶ作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 C8（12/04 の利用者の決定：消えたことは追加の失敗で数える）：消えたときに送らない作りでは赤になる
    func testPositiveControlC08SkipsMissingErrorFails() async {
        let problems = await Self.applyProblems(.skipsMissingError)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenApply(("P16", [.events, .lines])), "消えたときに送らない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 C9（Claudeが決めた：スキャン中は列に並べない）：スキャン中の確定も列に並べる作りでは、スキャンの後に渡して赤になる
    func testPositiveControlC09QueuesApplyDuringScanFails() async {
        let problems = await Self.applyProblems(.queuesApplyDuringScan)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenApply(("P18", [.state, .record, .calls, .events, .title, .returned])),
            "スキャン中も列に並べる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 C10（14.1 の申し送り）：ON・OFF の読めない・保存できないで sky_album_error を送らない作り（14.1 の作り）では赤になる
    func testPositiveControlC10SkipsEnabledFailureErrorFails() async {
        let problems = await Self.problems(.skipsEnabledFailureError)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("E11", [.events]), ("E12", [.events]), ("E13", [.events]), ("E16", [.events])),
            "ON・OFF の失敗を送らない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 C11（要件14.6・14.3 の申し送り）：ログの行を書かない作りでは赤になる
    func testPositiveControlC11SkipsLogLineFails() async {
        let problems = await Self.applyProblems(.skipsLogLine)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenApply(
                ("P6", [.lines]), ("P15", [.lines]), ("P16", [.lines]), ("P21", [.lines]), ("P22", [.lines]), ("P23", [.lines]),
                ("P24", [.lines]), ("P25", [.lines]), ("P26", [.lines]), ("P27", [.lines]), ("P28", [.lines]), ("P31", [.lines]),
                ("P32", [.lines])
            ),
            "ログの行を書かない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 C12（問6）：途中で失敗した確定でも sky_album_applied を送る作りでは赤になる
    func testPositiveControlC12AppliesOnFailureFails() async {
        let problems = await Self.applyProblems(.appliesOnFailure)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenApply(
                ("P6", [.events]), ("P15", [.events]), ("P24", [.events]), ("P28", [.events]), ("P32", [.events])
            ),
            "失敗した確定でも送る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 C13（問5）：外した空だけの確定でも sky_album_applied を送る作りでは赤になる
    func testPositiveControlC13AppliesForExclusionsOnlyFails() async {
        let problems = await Self.applyProblems(.appliesForExclusionsOnly)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenApply(("P7", [.events])), "外した空だけでも送る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 C14（Claudeが決めた：added_count は今回加わった写真だけ）：もう入っていた写真も数える作りでは赤になる
    func testPositiveControlC14CountsAlreadyPresentFails() async {
        let problems = await Self.applyProblems(.countsAlreadyPresent)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenApply(("P8", [.events])), "もう入っていた写真も数える作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 C15（Claudeが決めた：候補でない写真の選択は捨てる）：候補でない写真の選択も書く作りでは赤になる
    func testPositiveControlC15WritesNonCandidateChoicesFails() async {
        let problems = await Self.applyProblems(.writesNonCandidateChoices)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenApply(("P9", [.record]), ("P17", [.record])),
            "候補でない写真の選択も書く作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 C16（要件8.8）：渡す段でアルバムが消えたときに覚えない作りでは赤になる
    func testPositiveControlC16ForgetsMissingOnDeliverFails() async {
        let problems = await Self.applyProblems(.forgetsMissingOnDeliver)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenApply(("P15", [.state])), "渡す段で消えたことを覚えない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 C17（12.1 の申し送り：アルバムが無いは準備を読み直す合図）：選んだアルバムが消えたときも送る作りでは赤になる
    func testPositiveControlC17SendsErrorOnChosenAlbumMissingFails() async {
        let problems = await Self.applyProblems(.sendsErrorOnChosenAlbumMissing)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenApply(("P14", [.events, .lines])), "合図でエラーを送る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 C18（相談役の指摘：記録の失敗だけを storeUnavailable にする）：写真ライブラリの側の失敗も
    /// storeUnavailable にする作りでは赤になる（P6 は次の確定で表示が戻るので赤にならない。P31・P32 はタスク15.7 で足した場面）
    func testPositiveControlC18LibraryFailureAsStoreFailureFails() async {
        let problems = await Self.applyProblems(.libraryFailureAsStoreFailure)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenApply(
                ("P24", [.state]), ("P25", [.state]), ("P26", [.state]), ("P28", [.state]), ("P31", [.state]), ("P32", [.state])
            ),
            "写真ライブラリの失敗を記録の失敗にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 C19（要件8.13）：確定で名前を写さない作りでは赤になる
    func testPositiveControlC19SkipsTitleOnApplyFails() async {
        let problems = await Self.applyProblems(.skipsTitleOnApply)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenApply(
                ("P1", [.title]), ("P2", [.title]), ("P3", [.title]), ("P4", [.title]), ("P6", [.title]), ("P8", [.title]),
                ("P9", [.title]), ("P10", [.title]), ("P12", [.title]), ("P24", [.title]), ("P28", [.title]), ("P29", [.title]),
                ("P30", [.title]), ("P32", [.title])
            ),
            "確定で名前を写さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 C20（要件3.6・4.4）：OFF・許可を見る前に選択を書く作りでは赤になる
    ///
    /// タスク15.7 で、本物の手順 3 がスキャンの範囲を先に読むようになり、この作りも範囲の読みごと門の前に動く。
    /// OFF（P19）では範囲を読んで選択を書くので記録と呼び出しが赤。限定（P20）では範囲の読みが許可の不足で投げて書かず、
    /// 送るので、呼び出し・計測・ログの行が赤（記録は赤にならない＝P20 の記録の赤は、この作りでは見えなくなった）
    func testPositiveControlC20SavesSelectionBeforeGateFails() async {
        let problems = await Self.applyProblems(.savesSelectionBeforeGate)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenApply(("P19", [.record, .calls]), ("P20", [.calls, .events, .lines])),
            "門の前に選択を書く作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 C21（要件8.8）：準備で消えていたときに覚えない作りでは赤になる
    func testPositiveControlC21ForgetsMissingOnPrepareFails() async {
        let problems = await Self.applyProblems(.forgetsMissingOnPrepare)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenApply(("P16", [.state])), "準備で消えたことを覚えない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 C22（要件15）：写真ライブラリの側の失敗で sky_album_error とログの行を送らない作りでは赤になる
    func testPositiveControlC22SkipsLibraryFailureErrorFails() async {
        let problems = await Self.applyProblems(.skipsLibraryFailureError)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenApply(
                ("P6", [.events, .lines]), ("P24", [.events, .lines]), ("P25", [.events, .lines]), ("P26", [.events, .lines]),
                ("P28", [.events, .lines]), ("P31", [.events, .lines]), ("P32", [.events, .lines])
            ),
            "写真ライブラリの失敗を送らない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 C23（要件15）：確定の記録の失敗で sky_album_error とログの行を送らない作りでは赤になる
    func testPositiveControlC23SkipsApplyStoreFailureErrorFails() async {
        let problems = await Self.applyProblems(.skipsApplyStoreFailureError)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenApply(
                ("P21", [.events, .lines]), ("P22", [.events, .lines]), ("P23", [.events, .lines]), ("P27", [.events, .lines])
            ),
            "確定の記録の失敗を送らない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 C24：渡さずに止まったときに理由を返さない作りでは赤になる（画面が失敗を出せない）
    func testPositiveControlC24ReturnsNilOnApplyFailureFails() async {
        let problems = await Self.applyProblems(.returnsNilOnApplyFailure)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenApply(
                ("P14", [.returned]), ("P16", [.returned]), ("P20", [.returned]), ("P21", [.returned]), ("P22", [.returned]),
                ("P23", [.returned]), ("P25", [.returned]), ("P26", [.returned]), ("P27", [.returned]), ("P31", [.returned])
            ),
            "止まった理由を返さない作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 確認の画面と同じ写真・並びで確定する（タスク15.7。P 場面の全部に流す）

    /// 陽性対照 Z97（タスク15.7・案で利用者が承認：確定を画面と同じ写真にする）：ライブラリの並びで絞らない作りでは、
    /// 非表示の写真を加え・外した非表示の写真を除外にして赤になる（消した写真は出口が外すので、P30 では呼び出しと枚数だけ）
    func testPositiveControlZ97ApplyKeepsAllRecordsFails() async {
        let problems = await Self.applyProblems(.applyKeepsAllRecords)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenApply(("P29", [.state, .record, .calls, .events, .returned]), ("P30", [.calls, .returned])),
            "ライブラリで絞らない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z98（タスク15.7・案で利用者が承認：加える並びを新しい順にする）：並べ直さない作りでは、加える並びが違って赤になる
    func testPositiveControlZ98ApplyKeepsRecordOrderFails() async {
        let problems = await Self.applyProblems(.applyKeepsRecordOrder)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenApply(("P30", [.calls])), "並べ直さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z99（タスク15.7・案で利用者が承認：失敗の件数を出すために計画の枚数を返す＝12.2 の申し送り）：attempted に「加わった＋もう入っていた」を
    /// 入れる作りでは、途中で止まった回の返り値が赤になる（P28 は読み直しで全部入っていたので同じ数＝赤にならない）
    func testPositiveControlZ99AttemptedCountsDeliveredFails() async {
        let problems = await Self.applyProblems(.attemptedCountsDelivered)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenApply(("P6", [.returned]), ("P15", [.returned]), ("P24", [.returned]), ("P32", [.returned])),
            "計画の枚数を返さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z100（タスク15.7・Claudeが決めた：確定は利用者の操作なので、範囲が読めないときも送る）：
    /// 候補の読みと同じく送らない作りでは赤になる
    func testPositiveControlZ100ApplySkipsTargetsFailureErrorFails() async {
        let problems = await Self.applyProblems(.applySkipsTargetsFailureError)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenApply(("P31", [.events, .lines])), "範囲が読めないときに送らない作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 渡した確定の分け方（タスク15.7。I 行だけに流す）

    /// I 行の赤の行を、流し手の破れの文の形にし、行の順に並べる（表に無い番号は、その番号の文を足す）
    private static func brokenVerdict(_ codes: String...) -> [String] {
        let rows = SkyApplyVerdictTable.rows
        var lines = rows.filter { codes.contains($0.code) }.map(SkyApplyVerdictTable.line)
        for code in codes where !rows.contains(where: { $0.code == code }) {
            lines.append("表に無い行：\(code)")
        }
        return lines
    }

    /// 陽性対照 Z101（タスク15.7・Claudeが決めた分け方）：失敗を見ない作り（入っている枚数だけで分ける）では、失敗の行が赤になる
    func testPositiveControlZ101VerdictIgnoresFailureFails() {
        let problems = SkyApplyVerdictTable.problems(FlawedApplyVerdict.decider(.ignoresFailure))
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenVerdict("I3", "I4", "I9"), "失敗を見ない分け方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z102（タスク15.7・案で利用者が承認：入った枚数＝加わった＋もう入っていた）：もう入っていた写真を入っている枚数に
    /// 数えない作りでは赤になる
    func testPositiveControlZ102VerdictSkipsAlreadyPresentFails() {
        let problems = SkyApplyVerdictTable.problems(FlawedApplyVerdict.decider(.inAlbumSkipsAlready))
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenVerdict("I2"), "もう入っていた写真を数えない分け方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z103（タスク15.7・12.2 の申し送り：入らなかった枚数はもう入っていた写真も引く）：引かない作りでは赤になる
    func testPositiveControlZ103VerdictNotAddedKeepsAlreadyFails() {
        let problems = SkyApplyVerdictTable.problems(FlawedApplyVerdict.decider(.notAddedKeepsAlready))
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenVerdict("I4"), "入らなかった枚数でもう入っていた写真を引かない分け方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z104（タスク15.7・Claudeが決めた分け方：入らなかった写真が無ければ失敗にしない）：失敗があればいつも失敗にする作りでは、
    /// 直後の印が読めず全部入った回・外した空だけの回・入ったが記録に書けない回が赤になる
    func testPositiveControlZ104VerdictAlwaysFailsOnFailureFails() {
        let problems = SkyApplyVerdictTable.problems(FlawedApplyVerdict.decider(.failsOnAnyFailure))
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenVerdict("I5", "I7", "I8"), "失敗があればいつも失敗にする分け方では確かめが失敗するはず"
        )
    }

    // MARK: - 確定の結果の覚え（タスク15.7。P 場面の全部〔P1〜P38、タスク15.8 から P39〜P41、画面の直しから P42〜P46、18.2 から P47 も〕に流す）

    /// 結果の覚えの壊した係を、P 場面の全部（P1〜P32 と P33〜P47）に流した破れ
    @MainActor
    private static func appliedProblems(_ flaw: FlawedCoordinator.Flaw) async -> [String] {
        let script = SkyAlbumCoordinatorApplyScript.self
        return await script.problems(script.allScenes + script.appliedScenes, FlawedCoordinator.maker(flaw))
    }

    /// P1〜P47 の赤のマスを、流し手の破れの文の形にし、場面の順・項目の順に並べる（台本に無い番号は、その番号の文を足す）
    private static func brokenApplied(_ marks: (String, [ApplyItem])...) -> [String] {
        let scenes = SkyAlbumCoordinatorApplyScript.allScenes + SkyAlbumCoordinatorApplyScript.appliedScenes
        var lines: [String] = []
        for scene in scenes {
            let items = marks.filter { $0.0 == scene.code }.flatMap(\.1)
            for item in ApplyItem.allCases where items.contains(item) {
                lines.append(SkyAlbumCoordinatorApplyScript.line(scene, item))
            }
        }
        for (code, _) in marks where !scenes.contains(where: { $0.code == code }) {
            lines.append("台本に無い場面：\(code)")
        }
        return lines
    }

    /// 陽性対照 Z105（タスク15.7・問3 で利用者が決めた：結果は最初の画面に出す＝係が覚える）：覚えない作りでは赤になる
    /// （タスク15.8 で足した P39〜P41 と、その後の画面の直しで足した P42〜P46、タスク18.2 で足した P47 も、
    /// 1 回目の確定の後の覚えが無くて赤になる）
    func testPositiveControlZ105ForgetsAppliedFails() async {
        let problems = await Self.appliedProblems(.forgetsApplied)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenApplied(
                ("P33", [.lastApplied]), ("P35", [.lastApplied]), ("P36", [.lastApplied]), ("P37", [.lastApplied]),
                ("P38", [.lastApplied]), ("P39", [.lastApplied]), ("P40", [.lastApplied]), ("P41", [.lastApplied]),
                ("P42", [.lastApplied]), ("P43", [.lastApplied]), ("P44", [.lastApplied]), ("P45", [.lastApplied]),
                ("P46", [.lastApplied]), ("P47", [.lastApplied])
            ),
            "確定の結果を覚えない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z106（タスク15.7・Claudeが決めた分け方）：分け方を使わず、失敗の回も入った枚数を覚える作りでは赤になる
    func testPositiveControlZ106RemembersDeliveredOnFailureFails() async {
        let problems = await Self.appliedProblems(.remembersDeliveredOnFailure)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenApplied(("P34", [.lastApplied])), "失敗の回も覚える作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z107（タスク15.7・Claudeが決めた分け方：直後の印が読めず全部入った回は成功）：失敗の無い回だけ覚える作りでは赤になる
    func testPositiveControlZ107RemembersOnlyWithoutFailureFails() async {
        let problems = await Self.appliedProblems(.remembersOnlyWithoutFailure)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenApplied(("P35", [.lastApplied])), "失敗の無い回だけ覚える作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z108（タスク15.7・Claudeが決めた消す時機）：次の確定の始めに消さない作りでは赤になる
    func testPositiveControlZ108KeepsAppliedOnApplyFails() async {
        let problems = await Self.appliedProblems(.keepsAppliedOnApply)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenApplied(("P33", [.lastApplied])), "次の確定で消さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z109（タスク15.7・Claudeが決めた消す時機）：スキャンを始めたときに消さない作りでは赤になる
    func testPositiveControlZ109KeepsAppliedOnScanFails() async {
        let problems = await Self.appliedProblems(.keepsAppliedOnScan)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenApplied(("P36", [.lastApplied])), "スキャンで消さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z110（タスク15.7・Claudeが決めた消す時機）：OFF で消さない作りでは赤になる
    func testPositiveControlZ110KeepsAppliedOnDisableFails() async {
        let problems = await Self.appliedProblems(.keepsAppliedOnDisable)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenApplied(("P37", [.lastApplied])), "OFF で消さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z111（タスク15.7・Claudeが決めた消す時機）：記録の消去で消さない作りでは赤になる
    func testPositiveControlZ111KeepsAppliedOnEraseFails() async {
        let problems = await Self.appliedProblems(.keepsAppliedOnErase)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenApplied(("P38", [.lastApplied])), "記録の消去で消さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z133（タスク15.8・案で利用者が承認した：アルバムが消えたと分かったら結果の覚えを消す）：
    /// 開いたときに消えたと分かっても消さない作りでは赤になる（P39 だけ。ほかの 2 か所を通らない場面）
    func testPositiveControlZ133KeepsAppliedOnOpenMissingFails() async {
        let problems = await Self.appliedProblems(.keepsAppliedOnOpenMissing)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenApplied(("P39", [.lastApplied])), "開いたときに消えても消さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z134（タスク15.8・同じ）：外す・確定の途中で消えたと分かっても消さない作りでは赤になる（P40 だけ）
    func testPositiveControlZ134KeepsAppliedOnDeliverMissingFails() async {
        let problems = await Self.appliedProblems(.keepsAppliedOnDeliverMissing)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenApplied(("P40", [.lastApplied])), "外す途中で消えても消さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z135（タスク15.8・案で利用者が承認した：作り直したら結果の覚えを消す）：作り直しても消さない作りでは赤になる（P41 だけ）
    func testPositiveControlZ135KeepsAppliedOnRecreateFails() async {
        let problems = await Self.appliedProblems(.keepsAppliedOnRecreate)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenApplied(("P41", [.lastApplied])), "作り直しても消さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z151（2026-12-08 の画面の直し・利用者が決めた：1 枚でも外したら結果の覚えを消す）：
    /// アプリで外しても消さない作りでは赤になる（P42 だけ）
    func testPositiveControlZ151KeepsAppliedOnRemoveFails() async {
        let problems = await Self.appliedProblems(.keepsAppliedOnRemove)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenApplied(("P42", [.lastApplied])), "外しても消さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z152（同じ・案で利用者が承認した：外せなかった回は残す）：外せたかを見ずに消す作りでは赤になる（P43 だけ。
    /// P40 は本物も消す回なので変わらない）
    func testPositiveControlZ152ClearsAppliedBeforeRemoveFails() async {
        let problems = await Self.appliedProblems(.clearsAppliedBeforeRemove)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenApplied(("P43", [.lastApplied])), "外せなくても消す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z153（同じ・案で利用者が承認した：写真アプリで外した・消したと開いたときに分かったら消す）：
    /// 比べても消さない作りでは赤になる（外した P44 と、消した P46）
    func testPositiveControlZ153KeepsAppliedOnCompareFails() async {
        let problems = await Self.appliedProblems(.keepsAppliedOnCompare)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenApplied(("P44", [.lastApplied]), ("P46", [.lastApplied])),
            "写真アプリで減っても消さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z154（同じ・案で利用者が承認した：消えた除外だけなら残す）：除外だけの回も消す作りでは赤になる（P45 だけ。
    /// タスク18.2 で、この回は何も書かなくなった）
    func testPositiveControlZ154ClearsAppliedOnVanishedExclusionsFails() async {
        let problems = await Self.appliedProblems(.clearsAppliedOnVanishedExclusions)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenApplied(("P45", [.lastApplied])), "消えた除外だけでも消す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z194（タスク18.2・Claudeが決めた：時刻を外しただけなら残す）：書いた回はいつも消す作りでは赤になる（P47 だけ）
    func testPositiveControlZ194ClearsAppliedOnTimeClearedFails() async {
        let problems = await Self.appliedProblems(.clearsAppliedOnTimeCleared)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenApplied(("P47", [.lastApplied])), "時刻を外しただけでも消す作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 追加済みと除外の一覧を読む口（タスク15.8。B 場面だけに流す）

    /// タスク15.8 の一覧を読む口の壊した係（Z125〜Z132）を、B 場面の全部に流した破れ
    @MainActor
    private static func listProblems(_ flaw: FlawedCoordinator.Flaw) async -> [String] {
        await SkyAlbumCoordinatorApplyScript.problems(SkyAlbumCoordinatorApplyScript.listReadScenes, FlawedCoordinator.maker(flaw))
    }

    /// B 場面の赤のマスを、流し手の破れの文の形にし、場面の順・項目の順に並べる（台本に無い番号は、その番号の文を足す）
    private static func brokenList(_ marks: (String, [ApplyItem])...) -> [String] {
        let scenes = SkyAlbumCoordinatorApplyScript.listReadScenes
        var lines: [String] = []
        for scene in scenes {
            let items = marks.filter { $0.0 == scene.code }.flatMap(\.1)
            for item in ApplyItem.allCases where items.contains(item) {
                lines.append(SkyAlbumCoordinatorApplyScript.line(scene, item))
            }
        }
        for (code, _) in marks where !scenes.contains(where: { $0.code == code }) {
            lines.append("台本に無い場面：\(code)")
        }
        return lines
    }

    /// 陽性対照 Z125（案で利用者が承認した：確認の画面と同じ読み方＝消した・非表示にした写真を出さない）：
    /// ライブラリで絞らない作りでは、並び（B1）と、ライブラリに無い写真（B2）で赤になる
    func testPositiveControlZ125ListSkipsLibraryFilterFails() async {
        let problems = await Self.listProblems(.listSkipsLibraryFilter)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenList(("B1", [.returned]), ("B2", [.returned])),
            "ライブラリで絞らない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z126（案で利用者が承認した：新しい順）：記録の順のまま出す作りでは赤になる（B1 だけ。B2 は記録の順とライブラリの順が同じ）
    func testPositiveControlZ126ListKeepsRecordOrderFails() async {
        let problems = await Self.listProblems(.listKeepsRecordOrder)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenList(("B1", [.returned])), "一覧を並べ直さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z127（要件9.1：追加済みは手でも自動でも外せる）：自動で加えた写真を一覧に入れない作りでは赤になる
    /// （自動で加えた写真がライブラリにある B1・B2）
    func testPositiveControlZ127ListDropsAutoAddedFails() async {
        let problems = await Self.listProblems(.listDropsAutoAdded)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenList(("B1", [.returned]), ("B2", [.returned])),
            "自動で加えた写真を入れない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z235（タスク21.4・要件11.9）：手で加えた写真も自動と返す作りでは赤になる（手で加えた写真を読めた B1・B2）
    func testPositiveControlZ235ListMarksAllAutoAddedFails() async {
        let problems = await Self.listProblems(.listMarksAllAutoAdded)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenList(("B1", [.returned]), ("B2", [.returned])),
            "手で加えた写真も自動と返す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z236（タスク21.4・要件11.9）：どれが自動かを返さない作りでは赤になる（自動で加えた写真がある B1・B2）
    func testPositiveControlZ236ListForgetsAutoAddedFails() async {
        let problems = await Self.listProblems(.listForgetsAutoAdded)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenList(("B1", [.returned]), ("B2", [.returned])),
            "どれが自動かを返さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z128（14.5 の決まり：受け身の読みは送らない）：一覧が読めないときに送る作りでは赤になる
    /// （状態の行・記録の全部・写真の並びが読めない B3・B4・B8）
    func testPositiveControlZ128ListSendsReadErrorFails() async {
        let problems = await Self.listProblems(.listSendsReadError)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenList(("B3", [.events, .lines]), ("B4", [.events, .lines]), ("B8", [.events, .lines])),
            "読めないときに送る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z129（要件3.6）：OFF の間も一覧を読む作りでは赤になる
    func testPositiveControlZ129ListsWhileOffFails() async {
        let problems = await Self.listProblems(.listsWhileOff)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenList(("B5", [.calls, .returned])), "OFF の間も読む作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z130（要件4.4：全写真でなければ写真の並びを読まない）：許可を見ずに写真の並びを読む作りでは赤になる
    func testPositiveControlZ130ListsWithoutPermissionFails() async {
        let problems = await Self.listProblems(.listsWithoutPermission)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenList(("B6", [.calls])), "許可を見ずに読む作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z131（案で利用者が承認した：候補を読む口と同じく、スキャン中は列に並べない）：スキャン中の読みも列に並べる作りでは、
    /// スキャンの後に読むので赤になる
    func testPositiveControlZ131QueuesListDuringScanFails() async {
        let problems = await Self.listProblems(.queuesListDuringScan)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenList(("B7", [.calls, .returned])), "スキャン中の読みも並べる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z132（画面は返り値で理由の文を出す）：読めなかった理由を返さない作りでは赤になる（理由のある B3・B4・B6・B8）
    func testPositiveControlZ132ListReturnsNilReasonFails() async {
        let problems = await Self.listProblems(.listReturnsNilReason)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenList(("B3", [.returned]), ("B4", [.returned]), ("B6", [.returned]), ("B8", [.returned])),
            "読めなかった理由を返さない作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 件数の画面の添え物を読む口（タスク15.5。EX 場面だけに流す）

    private typealias DetailsItem = SkyOverviewDetailsItem

    /// タスク15.5 の添え物を読む口の壊した係（Z155〜Z171）を、EX 場面の全部に流した破れ
    @MainActor
    private static func detailsProblems(_ flaw: FlawedCoordinator.Flaw) async -> [String] {
        await SkyOverviewDetailsScript.problems(SkyOverviewDetailsScript.allScenes, FlawedCoordinator.maker(flaw))
    }

    /// EX 場面の赤のマスを、流し手の破れの文の形にし、場面の順・項目の順に並べる（台本に無い番号は、その番号の文を足す）
    private static func brokenDetails(_ marks: (String, [DetailsItem])...) -> [String] {
        let scenes = SkyOverviewDetailsScript.allScenes
        var lines: [String] = []
        for scene in scenes {
            let items = marks.filter { $0.0 == scene.code }.flatMap(\.1)
            for item in DetailsItem.allCases where items.contains(item) {
                lines.append(SkyOverviewDetailsScript.line(scene, item))
            }
        }
        for (code, _) in marks where !scenes.contains(where: { $0.code == code }) {
            lines.append("台本に無い場面：\(code)")
        }
        return lines
    }

    /// 陽性対照 Z155（案の罠2）：スキャンの範囲で絞らない作りでは、消した・非表示の写真の古い記録で「ある」になるので赤になる
    func testPositiveControlZ155DetailsSkipsLibraryFilterFails() async {
        let problems = await Self.detailsProblems(.detailsSkipsLibraryFilter)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenDetails(("EX3", [.returned]), ("EX14", [.returned])),
            "スキャンの範囲で絞らない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z156（案の罠1）：再スキャンの対象があるかで決める作りでは、新しい写真・未処理・編集された写真で「ある」になるので赤になる
    /// （写真の並びもいつも読むので、ほかの版の記録が無い EX2・EX13 の呼び出しも赤）
    func testPositiveControlZ156DetailsUsesRescanTargetsFails() async {
        let problems = await Self.detailsProblems(.detailsUsesRescanTargets)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenDetails(("EX2", [.returned, .calls]), ("EX13", [.calls])),
            "再スキャンの対象があるかで決める作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z157（Claudeが決めた：ふだんは写真の並びを読まない）：ほかの版の記録が無くても写真の並びを読む作りでは赤になる
    func testPositiveControlZ157DetailsAlwaysReadsLibraryFails() async {
        let problems = await Self.detailsProblems(.detailsAlwaysReadsLibrary)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenDetails(("EX2", [.calls]), ("EX13", [.calls])),
            "写真の並びをいつも読む作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z158（Claudeが決めた：列に並べる）：列に並べずに読む作りでは、再スキャンの途中の記録で答えるので赤になる
    func testPositiveControlZ158DetailsBypassesQueueFails() async {
        let problems = await Self.detailsProblems(.detailsBypassesQueue)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenDetails(("EX13", [.returned, .calls])), "列に並べない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z159（案の罠6）：スキャン中の印で断る作り（一覧を読む口と同じ形）では赤になる
    func testPositiveControlZ159DetailsRejectsDuringScanFails() async {
        let problems = await Self.detailsProblems(.detailsRejectsDuringScan)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenDetails(("EX13", [.returned])), "スキャン中の印で断る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z160（Claudeが決めた：状態を流さない）：読んだ後に表示を今に合わせる作りでは、状態が off から動く場面の全部で赤になる
    /// （EX6 は OFF なので off のまま。EX9・EX10 は状態の行を読めないので合わせない。EX13〜EX15 はスキャンの後で、もう今に合っている）
    func testPositiveControlZ160DetailsRefreshesStateFails() async {
        let problems = await Self.detailsProblems(.detailsRefreshesState)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenDetails(
                ("EX1", [.state]), ("EX2", [.state]), ("EX3", [.state]), ("EX4", [.state]), ("EX5", [.state]),
                ("EX7", [.state]), ("EX8", [.state]), ("EX11", [.state]), ("EX12", [.state])
            ),
            "読んだ後に表示を合わせる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z161（Claudeが決めた：状態を変えない）：記録が読めないときに storeUnavailable にする作りでは赤になる
    func testPositiveControlZ161DetailsFailsStateFails() async {
        let problems = await Self.detailsProblems(.detailsFailsState)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenDetails(("EX10", [.state]), ("EX11", [.state])),
            "読めないときに storeUnavailable にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z162（14.5 の決まり：受け身の読みは送らない）：組めない・読めないときに送る作りでは赤になる
    func testPositiveControlZ162DetailsSendsErrorFails() async {
        let problems = await Self.detailsProblems(.detailsSendsError)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenDetails(
                ("EX5", [.events, .lines]), ("EX10", [.events, .lines]), ("EX11", [.events, .lines]), ("EX12", [.events, .lines])
            ),
            "読めないときに送る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z163（要件3.6）：OFF の間も読む作りでは、判定を組んでしまうので赤になる
    func testPositiveControlZ163DetailsWhileOffFails() async {
        let problems = await Self.detailsProblems(.detailsWhileOff)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenDetails(("EX6", [.returned, .calls, .makeCount])),
            "OFF の間も読む作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z164（要件4.4）：全写真の許可かを見ずに読む作りでは赤になる（写真の並びは門で止まるので、大きさだけが返る）
    func testPositiveControlZ164DetailsWithoutPermissionFails() async {
        let problems = await Self.detailsProblems(.detailsWithoutPermission)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenDetails(("EX7", [.returned, .calls, .makeCount])),
            "許可を見ずに読む作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z165（15.5 の問1 の裏・利用者が決めた：組むのは初回スキャン済みの端末だけ）：初回スキャンの前にも読む作りでは、
    /// 判定を組んでしまうので赤になる
    func testPositiveControlZ165DetailsBeforeInitialScanFails() async {
        let problems = await Self.detailsProblems(.detailsBeforeInitialScan)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenDetails(("EX8", [.returned, .calls, .makeCount])),
            "初回スキャンの前にも読む作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z166（15.1 の問7 と同じ決め方）：置き場が無くても状態の行を読む作りでは、置き場ができるので赤になる
    func testPositiveControlZ166DetailsOpensStoreFails() async {
        let problems = await Self.detailsProblems(.detailsOpensStore)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenDetails(("EX9", [.record])), "置き場を作ってしまう作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z167（Claudeが決めた：版が分からなくても、大きさは出す）：組めない・読めないときに大きさも返さない作りでは赤になる
    func testPositiveControlZ167DetailsReturnsNilOnFailureFails() async {
        let problems = await Self.detailsProblems(.detailsReturnsNilOnFailure)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenDetails(("EX5", [.returned]), ("EX11", [.returned]), ("EX12", [.returned])),
            "読めないときに大きさも返さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z168（案の罠4）：アルバムの ID が無い端末では版を確かめない作りでは赤になる
    func testPositiveControlZ168DetailsRequiresAlbumIDFails() async {
        let problems = await Self.detailsProblems(.detailsRequiresAlbumID)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenDetails(("EX4", [.returned, .calls, .makeCount])),
            "アルバムの ID が無いと確かめない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z169（要件12.9）：記録の大きさを読まない作りでは、添え物を返す場面の全部で赤になる
    func testPositiveControlZ169DetailsSkipsStorageBytesFails() async {
        let problems = await Self.detailsProblems(.detailsSkipsStorageBytes)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenDetails(
                ("EX1", [.returned]), ("EX2", [.returned]), ("EX3", [.returned]), ("EX4", [.returned]), ("EX5", [.returned]),
                ("EX11", [.returned]), ("EX12", [.returned]), ("EX13", [.returned]), ("EX14", [.returned]), ("EX15", [.returned])
            ),
            "大きさを読まない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z170（Claudeが決めた：知らせを出さないだけ）：判定を組めないときに、スキャンを始められなかった回と同じ知らせ方をする
    /// 作りでは赤になる（画面を開いただけで「判定を止めた」ことになる）
    func testPositiveControlZ170DetailsReportsClassifierFailureFails() async {
        let problems = await Self.detailsProblems(.detailsReportsClassifierFailure)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenDetails(("EX5", [.state, .events, .lines, .lastScan])),
            "スキャンの失敗と同じ知らせ方をする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z171（Claudeが決めた：書かない。10.6 の裏）：ほかの版の写真に判定し直しの印を付けて書く作りでは、
    /// 「ある」と答えた場面の全部で赤になる
    func testPositiveControlZ171DetailsMarksOtherVersionFails() async {
        let problems = await Self.detailsProblems(.detailsMarksOtherVersion)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenDetails(("EX1", [.record]), ("EX4", [.record]), ("EX14", [.record]), ("EX15", [.record])),
            "読むだけの口で書く作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 外す・除外の取り消し・記録の消去（タスク14.5 の後半。R・U・X 場面だけに流す）

    /// タスク14.5 の後半の壊した係（M1〜M23）を、R・U・X 場面に流した破れ
    @MainActor
    private static func manageProblems(_ flaw: FlawedCoordinator.Flaw) async -> [String] {
        await SkyAlbumCoordinatorApplyScript.problems(SkyAlbumCoordinatorApplyScript.manageScenes, FlawedCoordinator.maker(flaw))
    }

    /// R・U・X 場面の赤のマスを、流し手の破れの文の形にし、場面の順・項目の順に並べる（台本に無い番号は、その番号の文を足す）
    private static func brokenManage(_ marks: (String, [ApplyItem])...) -> [String] {
        let scenes = SkyAlbumCoordinatorApplyScript.manageScenes
        var lines: [String] = []
        for scene in scenes {
            let items = marks.filter { $0.0 == scene.code }.flatMap(\.1)
            for item in ApplyItem.allCases where items.contains(item) {
                lines.append(SkyAlbumCoordinatorApplyScript.line(scene, item))
            }
        }
        for (code, _) in marks where !scenes.contains(where: { $0.code == code }) {
            lines.append("台本に無い場面：\(code)")
        }
        return lines
    }

    /// 陽性対照 M1（要件15）：外せても sky_album_removed を送らない作りでは赤になる
    func testPositiveControlM01SkipsRemovedEventFails() async {
        let problems = await Self.manageProblems(.skipsRemovedEvent)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenManage(("R1", [.events]), ("R5", [.events])),
            "外しても送らない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 M2（要件8.8）：外すときに記録のアルバムが消えていても覚えない作りでは赤になる
    func testPositiveControlM02ForgetsMissingOnRemoveFails() async {
        let problems = await Self.manageProblems(.forgetsMissingOnRemove)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenManage(("R3", [.state])), "外すときに消えたことを覚えない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 M3（前半の相談役の指摘と同じ：記録の失敗だけを storeUnavailable にする）：外すときの写真ライブラリの側の失敗も
    /// storeUnavailable にする作りでは赤になる
    func testPositiveControlM03RemoveLibraryFailureAsStoreFailureFails() async {
        let problems = await Self.manageProblems(.removeLibraryFailureAsStoreFailure)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenManage(("R4", [.state]), ("R6", [.state]), ("R8", [.state])),
            "外すときの写真ライブラリの失敗を記録の失敗にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 M4（要件3.6）：OFF の間も外す作りでは赤になる
    func testPositiveControlM04RemovesWhileOffFails() async {
        let problems = await Self.manageProblems(.removesWhileOff)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenManage(("R10", [.record, .calls, .events])), "OFF の間も外す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 M5（要件4.4）：全写真の許可かを見ずに外す作りでは、始める前から無い許可で出口を呼んで送るので赤になる
    func testPositiveControlM05RemovesWithoutPermissionFails() async {
        let problems = await Self.manageProblems(.removesWithoutPermission)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenManage(("R11", [.calls, .events, .lines])),
            "許可を見ずに外す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 M6（要件9.12・R10）：取り消しで戻した記録を書かない作りでは赤になる
    func testPositiveControlM06SkipsRestoreSaveFails() async {
        let problems = await Self.manageProblems(.skipsRestoreSave)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenManage(
                ("U1", [.state, .record]), ("U3", [.state, .record]), ("U4", [.state, .record, .events, .returned, .lines]),
                ("U9", [.record])
            ),
            "取り消しで書かない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 M7（R10：取り消せるのは除外だけ）：除外でない写真も戻す作りでは赤になる
    func testPositiveControlM07RestoresNonExcludedFails() async {
        let problems = await Self.manageProblems(.restoresNonExcluded)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenManage(("U2", [.state, .record])), "除外でない写真も戻す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 M8（要件3.6）：OFF の間も取り消す作りでは赤になる
    func testPositiveControlM08RestoresWhileOffFails() async {
        let problems = await Self.manageProblems(.restoresWhileOff)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenManage(("U8", [.record])), "OFF の間も取り消す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 M9（Claudeが決めた：取り消しは記録だけの操作なので許可を見ない）：取り消しでも許可を見る作りでは赤になる
    func testPositiveControlM09RestoreChecksPermissionFails() async {
        let problems = await Self.manageProblems(.restoreChecksPermission)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenManage(("U9", [.record, .returned])), "取り消しで許可を見る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 M10（Claudeが決めた：スキャン中は列に並べない）：スキャン中の外す・取り消しも列に並べる作りでは、
    /// スキャンの後に外す・戻すので赤になる
    func testPositiveControlM10QueuesManageDuringScanFails() async {
        let problems = await Self.manageProblems(.queuesManageDuringScan)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenManage(("R9", [.state, .record, .calls, .events]), ("U7", [.state, .record])),
            "スキャン中も列に並べる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 M11（Claudeが決めた：外す・取り消しの失敗のログの行の件数は、その写真の 1 枚）：件数を 0 にする作りでは赤になる
    func testPositiveControlM11ManageLogCountZeroFails() async {
        let problems = await Self.manageProblems(.manageLogCountZero)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenManage(
                ("R3", [.lines]), ("R4", [.lines]), ("R6", [.lines]), ("R7", [.lines]), ("R8", [.lines]), ("U4", [.lines]),
                ("U5", [.lines])
            ),
            "件数を 0 にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 M12（案で利用者が承認した：消去はスキャンを止めてから）：スキャンを止めない作りでは、スキャンが最後まで走って赤になる
    func testPositiveControlM12EraseKeepsScanningFails() async {
        let problems = await Self.manageProblems(.eraseKeepsScanning)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenManage(("X6", [.calls, .events])), "消去でスキャンを止めない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 M13（14.3・14.4 の申し送り）：消せた後に覚え（名前・最後の回）を消さない作りでは赤になる
    func testPositiveControlM13EraseKeepsMemoryFails() async {
        let problems = await Self.manageProblems(.eraseKeepsMemory)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenManage(("X1", [.title]), ("X6", [.lastScan])),
            "消去で覚えを消さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 M14（問4）：読めない記録を消したときに送らない作りでは赤になる
    func testPositiveControlM14EraseSkipsUnreadableErrorFails() async {
        let problems = await Self.manageProblems(.eraseSkipsUnreadableError)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenManage(("X2", [.events, .lines]), ("X3", [.events, .lines])),
            "読めない記録を消しても送らない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 M15（前半の相談役の指摘：状態の行は読めるが 1 行だけ戻せない記録）：件数を読まずに見分ける作りでは赤になる
    func testPositiveControlM15EraseSkipsCountsCheckFails() async {
        let problems = await Self.manageProblems(.eraseSkipsCountsCheck)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenManage(("X3", [.events, .lines])), "件数を読まずに見分ける作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 M16（問2・要件10.16 と同じ考え：消した後に読むと置き場ができる）：消せた後に状態の行を読み直す作りでは赤になる
    func testPositiveControlM16EraseRereadsStateFails() async {
        let problems = await Self.manageProblems(.eraseRereadsState)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenManage(
                ("X1", [.record]), ("X2", [.state, .record]), ("X3", [.record]), ("X6", [.record]), ("X7", [.record])
            ),
            "消した後に読み直す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 M17（案で利用者が承認した：利用者が切り替えたのではない）：消せた後に sky_album_enabled_changed を送る作りでは赤になる
    func testPositiveControlM17EraseLogsEnabledChangedFails() async {
        let problems = await Self.manageProblems(.eraseLogsEnabledChanged)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenManage(
                ("X1", [.events]), ("X2", [.events]), ("X3", [.events]), ("X6", [.events]), ("X7", [.events])
            ),
            "消去で切り替えを送る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 M18（要件3.8・退会でも呼ぶ）：OFF なら消さない作りでは赤になる
    func testPositiveControlM18EraseSkipsWhileOffFails() async {
        let problems = await Self.manageProblems(.eraseSkipsWhileOff)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenManage(("X7", [.record])), "OFF なら消さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 M19（案で利用者が承認した：消せなければ storeUnavailable）：消せなかったときに表示を変えない作りでは赤になる
    func testPositiveControlM19EraseFailureKeepsStateFails() async {
        let problems = await Self.manageProblems(.eraseFailureKeepsState)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenManage(("X5", [.state])), "消せなかったときに表示を変えない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 M20：外す・取り消し・消去で止まった理由を返さない作りでは赤になる（画面が失敗を出せない）
    func testPositiveControlM20ManageReturnsNilFails() async {
        let problems = await Self.manageProblems(.manageReturnsNil)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenManage(
                ("R3", [.returned]), ("R4", [.returned]), ("R6", [.returned]), ("R7", [.returned]), ("R8", [.returned]),
                ("R11", [.returned]), ("R12", [.returned]), ("U4", [.returned]), ("U5", [.returned]), ("U6", [.returned]),
                ("X5", [.returned])
            ),
            "止まった理由を返さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 M21（要件14.6）：外す・取り消し・消去でログの行を書かない作りでは赤になる
    func testPositiveControlM21ManageSkipsLogLineFails() async {
        let problems = await Self.manageProblems(.manageSkipsLogLine)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenManage(
                ("R3", [.lines]), ("R4", [.lines]), ("R6", [.lines]), ("R7", [.lines]), ("R8", [.lines]), ("R12", [.lines]),
                ("U4", [.lines]), ("U5", [.lines]), ("U6", [.lines]), ("X2", [.lines]), ("X3", [.lines]), ("X5", [.lines])
            ),
            "ログの行を書かない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 M22（要件15）：外す・取り消し・消去で sky_album_error とログの行を送らない作りでは赤になる
    func testPositiveControlM22ManageSkipsErrorFails() async {
        let problems = await Self.manageProblems(.manageSkipsError)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenManage(
                ("R3", [.events, .lines]), ("R4", [.events, .lines]), ("R6", [.events, .lines]), ("R7", [.events, .lines]),
                ("R8", [.events, .lines]), ("R12", [.events, .lines]), ("U4", [.events, .lines]), ("U5", [.events, .lines]),
                ("U6", [.events, .lines]), ("X2", [.events, .lines]), ("X3", [.events, .lines]), ("X5", [.events, .lines])
            ),
            "後半の操作の失敗を送らない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 M23（Claudeが決めた：消せなければ記録は前のままなので覚えも消さない）：消せなかったときも覚えを消す作りでは赤になる
    func testPositiveControlM23EraseFailureForgetsMemoryFails() async {
        let problems = await Self.manageProblems(.eraseFailureForgetsMemory)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenManage(("X5", [.title])), "消せなかったときも覚えを消す作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 候補の確認の読み書き（タスク15.6。F・O 場面だけに流す）

    /// タスク15.6 の壊した係（Z64〜Z83）を、F・O 場面の全部に流した破れ（読む口の作りを O に、書く口の作りを F にも流し、
    /// 壊していない側の破れが空であることも見る）
    @MainActor
    private static func reviewProblems(_ flaw: FlawedCoordinator.Flaw) async -> [String] {
        await SkyAlbumCoordinatorApplyScript.problems(SkyAlbumCoordinatorApplyScript.reviewScenes, FlawedCoordinator.maker(flaw))
    }

    /// F・O 場面の赤のマスを、流し手の破れの文の形にし、場面の順・項目の順に並べる（台本に無い番号は、その番号の文を足す）
    private static func brokenReview(_ marks: (String, [ApplyItem])...) -> [String] {
        let scenes = SkyAlbumCoordinatorApplyScript.reviewScenes
        var lines: [String] = []
        for scene in scenes {
            let items = marks.filter { $0.0 == scene.code }.flatMap(\.1)
            for item in ApplyItem.allCases where items.contains(item) {
                lines.append(SkyAlbumCoordinatorApplyScript.line(scene, item))
            }
        }
        for (code, _) in marks where !scenes.contains(where: { $0.code == code }) {
            lines.append("台本に無い場面：\(code)")
        }
        return lines
    }

    /// 陽性対照 Z64（2026-12-06 の問2：スキャンと同じ読みで並べる）：記録の並び（識別子の順）のまま出す作りでは赤になる
    func testPositiveControlZ64ReviewKeepsRecordOrderFails() async {
        let problems = await Self.reviewProblems(.reviewKeepsRecordOrder)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenReview(("F1", [.returned])), "候補を並べない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z65（問2：ライブラリに無い候補は出さない）：消した・非表示にした写真の候補も出す作りでは赤になる
    func testPositiveControlZ65ReviewKeepsVanishedFails() async {
        let problems = await Self.reviewProblems(.reviewKeepsVanished)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenReview(("F2", [.returned])), "ライブラリに無い候補も出す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z66（要件7.4：確定の前なら取り消せる）：外した写真を一覧から外す作りでは赤になる
    func testPositiveControlZ66ReviewHidesDroppedFails() async {
        let problems = await Self.reviewProblems(.reviewHidesDropped)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenReview(("F1", [.returned])), "外した写真を出さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z67（14.5 の決まり：受け身の読みは送らない）：候補が読めないときに送る作りでは赤になる
    func testPositiveControlZ67ReviewSendsReadErrorFails() async {
        let problems = await Self.reviewProblems(.reviewSendsReadError)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenReview(("F3", [.events, .lines]), ("F4", [.events, .lines])),
            "読めないときに送る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z68（Claudeが決めた：スキャン中は列に並べない）：スキャン中の読みも列に並べる作りでは、スキャンの後に読むので赤になる
    func testPositiveControlZ68QueuesReviewDuringScanFails() async {
        let problems = await Self.reviewProblems(.queuesReviewDuringScan)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenReview(("F7", [.calls, .returned])), "スキャン中の読みも並べる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z69（要件3.6）：OFF の間も候補を読む作りでは赤になる
    func testPositiveControlZ69ReviewsWhileOffFails() async {
        let problems = await Self.reviewProblems(.reviewsWhileOff)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenReview(("F5", [.calls, .returned])), "OFF の間も読む作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z70（要件4.4：全写真でなければ写真の並びを読まない）：許可を見ずに写真の並びを読む作りでは赤になる
    func testPositiveControlZ70ReviewsWithoutPermissionFails() async {
        let problems = await Self.reviewProblems(.reviewsWithoutPermission)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenReview(("F6", [.calls])), "許可を見ずに読む作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z71（P9：読めない記録を空の一覧として出さない）：記録が読めないときに表示を変えない作りでは赤になる
    func testPositiveControlZ71ReviewReadFailureKeepsStateFails() async {
        let problems = await Self.reviewProblems(.reviewReadFailureKeepsState)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenReview(("F4", [.state])), "記録が読めないときに表示を変えない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z72（相談役の指摘：画面は返り値で理由の文を出す）：読めなかった理由を返さない作りでは赤になる
    func testPositiveControlZ72ReviewReturnsNilReasonFails() async {
        let problems = await Self.reviewProblems(.reviewReturnsNilReason)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenReview(("F3", [.returned]), ("F4", [.returned]), ("F6", [.returned]), ("F8", [.returned])),
            "読めなかった理由を返さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z73（R1：確認の候補は関係なしで判定が空か保留）：候補でない写真にも選択を書く作りでは赤になる
    func testPositiveControlZ73WritesNonCandidateChoiceFails() async {
        let problems = await Self.reviewProblems(.writesNonCandidateChoice)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenReview(("O3", [.record, .returned])), "候補でない写真にも書く作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z74（Claudeが決めた：スキャン中は列に並べない）：スキャン中の書き込みも列に並べる作りでは、スキャンの後に書くので赤になる
    func testPositiveControlZ74QueuesChoiceDuringScanFails() async {
        let problems = await Self.reviewProblems(.queuesChoiceDuringScan)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenReview(("O7", [.record, .returned])), "スキャン中の書き込みも並べる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z75（要件3.6）：OFF の間も選択を書く作りでは赤になる
    func testPositiveControlZ75ChoosesWhileOffFails() async {
        let problems = await Self.reviewProblems(.choosesWhileOff)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenReview(("O8", [.record, .returned])), "OFF の間も書く作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z76（Claudeが決めた：記録だけの操作なので許可を見ない）：書くときも許可を見る作りでは赤になる
    func testPositiveControlZ76ChoiceChecksPermissionFails() async {
        let problems = await Self.reviewProblems(.choiceChecksPermission)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenReview(("O9", [.record, .returned])), "書くときに許可を見る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z77（要件15・14.5 の決まり：利用者の操作の失敗は送る）：書くときの失敗を送らない作りでは赤になる
    func testPositiveControlZ77ChoiceSkipsErrorFails() async {
        let problems = await Self.reviewProblems(.choiceSkipsError)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenReview(("O4", [.events, .lines]), ("O5", [.events, .lines]), ("O6", [.events, .lines])),
            "書くときの失敗を送らない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z78（相談役の指摘で決めた：書けなかったら係は storeUnavailable にし、確認の画面は戻される見込み）：
    /// その写真の記録の読みと保存の失敗で storeUnavailable にしない作りでは赤になる
    func testPositiveControlZ78ChoiceFailureKeepsStateFails() async {
        let problems = await Self.reviewProblems(.choiceFailureKeepsState)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenReview(("O4", [.state]), ("O5", [.state])),
            "書けなかったときに表示を変えない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z79（相談役の指摘で決めた：何もしなかったときは、画面を記録の値に戻す）：何もしなかったときも recorded を返す作りでは赤になる
    func testPositiveControlZ79ChoiceReportsSkipAsRecordedFails() async {
        let problems = await Self.reviewProblems(.choiceReportsSkipAsRecorded)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenReview(("O3", [.returned]), ("O7", [.returned]), ("O8", [.returned])),
            "何もしなかったときも書いたと返す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z80（Claudeが決めた：その写真の失敗のログの行の件数は 1 枚）：件数を 0 にする作りでは赤になる
    func testPositiveControlZ80ChoiceLogCountZeroFails() async {
        let problems = await Self.reviewProblems(.choiceLogCountZero)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenReview(("O4", [.lines]), ("O5", [.lines])), "件数を 0 にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z81（確定と同じ書き方：変わったときだけ書く）：同じ選択でも書く作りでは赤になる
    func testPositiveControlZ81WritesSameChoiceFails() async {
        let problems = await Self.reviewProblems(.writesSameChoice)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenReview(("O2", [.record])), "同じ選択でも書く作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z82（2026-12-06 の問1：押すたびに書く・相談役の指摘で足した）：書かずに recorded を返す作りでは赤になる
    func testPositiveControlZ82SkipsChoiceSaveFails() async {
        let problems = await Self.reviewProblems(.skipsChoiceSave)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenReview(
                ("O1", [.record]), ("O4", [.state, .record, .events, .returned, .lines]), ("O9", [.record])
            ),
            "書かずに書いたと返す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z83（相談役の指摘で足した：画面は返り値で理由の文を出す）：書けなかった理由を返さない作りでは赤になる
    func testPositiveControlZ83ChoiceReturnsSkipOnFailureFails() async {
        let problems = await Self.reviewProblems(.choiceReturnsSkipOnFailure)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenReview(("O4", [.returned]), ("O5", [.returned]), ("O6", [.returned])),
            "書けなかった理由を返さない作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 決め方の表

    /// 陽性対照 D1（要件4.10）：ON・制限を off にする決め方では赤になる
    func testPositiveControlD1RestrictedAsOffFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.stateRows) { FlawedRules.decide($0, restrictedAsOff: true) },
            expected: ["ON・制限：期待と違う"],
            "制限を off にする決め方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 D2（P9）：読めない記録を off にする決め方（空として扱う）では赤になる
    func testPositiveControlD2UnreadableAsOffFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.stateRows) { FlawedRules.decide($0, unreadableAsOff: true) },
            expected: ["読めない記録・全写真：期待と違う", "開くときの空き容量の不足・未決定：期待と違う"],
            "読めない記録を off にする決め方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 D3（要件3.2）：OFF の旗を見ず、許可と初回スキャン済みの印で決める決め方では赤になる
    func testPositiveControlD3IgnoresEnabledFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.stateRows) { FlawedRules.decide($0, ignoresEnabled: true) },
            expected: [
                "OFF・未決定：期待と違う", "OFF・全写真・初回スキャンの前：期待と違う", "OFF・全写真・初回スキャン済み：期待と違う",
                "OFF・限定：期待と違う", "OFF・拒否：期待と違う", "OFF・制限：期待と違う",
                "OFF・全写真・初回スキャン済み・消えた ID が同じ：期待と違う",
            ],
            "OFF の旗を見ない決め方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 D4（要件4.5〜4.10）：needsPermission に今の許可の状態を載せず、どれも未決定を載せる決め方では赤になる
    func testPositiveControlD4ConstantPermissionFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.stateRows) { FlawedRules.decide($0, constantPermission: true) },
            expected: [
                "ON・限定・初回スキャン済み：期待と違う", "ON・拒否：期待と違う", "ON・制限：期待と違う",
                "ON・限定・初回スキャン済み・消えた ID が同じ：期待と違う",
            ],
            "許可の状態を載せない決め方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 D5（要件4.1・4.5）：未決定を全写真として扱う決め方では赤になる
    func testPositiveControlD5NotDeterminedAsAuthorizedFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.stateRows) { FlawedRules.decide($0, notDeterminedAsAuthorized: true) },
            expected: ["ON・未決定：期待と違う"],
            "未決定を全写真として扱う決め方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 D6（要件10.14）：初回スキャン済みの印を見ずに件数を読む決め方では赤になる
    func testPositiveControlD6IgnoresInitialScanFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.stateRows) { FlawedRules.decide($0, ignoresInitialScan: true) },
            expected: ["ON・全写真・初回スキャンの前：期待と違う", "ON・全写真・初回スキャンの前でアルバムの ID あり：期待と違う"],
            "初回スキャン済みの印を見ない決め方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 D7（要件10.14）：アルバムの ID があれば初回スキャン済みとして扱う決め方では赤になる
    func testPositiveControlD7AlbumIDAsScannedFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.stateRows) { FlawedRules.decide($0, albumIDAsScanned: true) },
            expected: ["ON・全写真・初回スキャンの前でアルバムの ID あり：期待と違う"],
            "アルバムの ID で決める決め方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 D8（要件4.5）：初回スキャン済みでも件数を読まず、0 件で idle にする決め方では赤になる
    func testPositiveControlD8IdleWithoutCountsFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.stateRows) { FlawedRules.decide($0, idleWithoutCounts: true) },
            expected: ["ON・全写真・初回スキャン済み：期待と違う", "ON・全写真・初回スキャン済み・消えた ID が違う：期待と違う"],
            "件数を読まない決め方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 D9（要件8.8・タスク14.4）：消えたと分かったアルバムの ID を見ない決め方では赤になる
    func testPositiveControlD9IgnoresMissingIDFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.stateRows) { FlawedRules.decide($0, ignoresMissingID: true) },
            expected: ["ON・全写真・初回スキャン済み・消えた ID が同じ：期待と違う"],
            "消えた ID を見ない決め方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 D10（タスク14.4）：状態の行の ID と比べず、消えた ID の覚えがあれば albumMissing にする決め方では赤になる
    /// （作り直しで ID が変わっても消えた表示が外れない）
    func testPositiveControlD10MissingWithoutComparingIDFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.stateRows) { FlawedRules.decide($0, missingWithoutComparingID: true) },
            expected: ["ON・全写真・初回スキャン済み・消えた ID が違う：期待と違う"],
            "ID を比べない決め方では確かめが失敗するはず"
        )
    }

    // MARK: - 件数の表

    /// 陽性対照 T1：自動で加えた写真を追加済みに数えない数え方では赤になる
    func testPositiveControlT1AutoNotCountedAsAddedFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.countRows) { FlawedRules.tally($0, autoCountsAsAdded: false) },
            expected: ["自動で加えた空：期待と違う", "手と自動の追加：期待と違う", "未処理で加えた写真：期待と違う"],
            "自動を追加済みに数えない数え方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 T2（R1）：除外の空と保留を確認待ちに数える数え方では赤になる
    func testPositiveControlT2ExcludedCountedAsAwaitingFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.countRows) { FlawedRules.tally($0, excludedAwaitsReview: true) },
            expected: ["除外の空と保留：期待と違う"],
            "除外を確認待ちに数える数え方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 T3（R1）：関係なしの非該当も確認待ちに数える数え方では赤になる
    func testPositiveControlT3NonSkyCountedAsAwaitingFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.countRows) { FlawedRules.tally($0, nonSkyAwaitsReview: true) },
            expected: ["関係なしの空・保留・非該当：期待と違う"],
            "非該当を確認待ちに数える数え方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 T4：手で加えた写真を追加済みに数えない数え方では赤になる
    func testPositiveControlT4ManualNotCountedAsAddedFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.countRows) { FlawedRules.tally($0, manualCountsAsAdded: false) },
            expected: ["手で加えた空：期待と違う", "手と自動の追加：期待と違う"],
            "手で加えた写真を追加済みに数えない数え方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 T5（R1）：外した空を確認待ちに数えない数え方では赤になる
    func testPositiveControlT5DroppedNotAwaitingFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.countRows) { FlawedRules.tally($0, droppedNotAwaiting: true) },
            expected: ["外した空も確認待ち：期待と違う"],
            "外した空を確認待ちに数えない数え方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 T6（R1）：判定し直しの印がある写真を確認待ちに数えない数え方では赤になる
    func testPositiveControlT6RejudgeNotAwaitingFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.countRows) { FlawedRules.tally($0, rejudgeNotAwaiting: true) },
            expected: ["古い版と判定し直しの印も数える：期待と違う"],
            "判定し直しの印がある写真を確認待ちに数えない数え方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 T7：未処理を理由ごとに 1 件として数える数え方では赤になる
    func testPositiveControlT7PendingCountedOnceFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.countRows) { FlawedRules.tally($0, pendingCountsOnce: true) },
            expected: ["未処理の理由ごと：期待と違う"],
            "未処理を理由ごとに 1 件として数える数え方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 T8：0 件の理由も鍵に入れる数え方では、表の全部の行が赤になる（どの行の期待も 4 つの理由を全部は持たない）
    func testPositiveControlT8ZeroReasonsIncludedFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.countRows) { FlawedRules.tally($0, includesZeroReasons: true) },
            expected: [
                "記録なし：期待と違う", "関係なしの空・保留・非該当：期待と違う", "手で加えた空：期待と違う", "自動で加えた空：期待と違う",
                "手と自動の追加：期待と違う", "除外の空と保留：期待と違う", "外した空も確認待ち：期待と違う",
                "古い版と判定し直しの印も数える：期待と違う", "未処理の理由ごと：期待と違う", "1 件以上の理由だけを入れる：期待と違う",
                "未処理で加えた写真：期待と違う", "除外の非該当：期待と違う",
            ],
            "0 件の理由も鍵に入れる数え方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 T9：除外の写真を判定の区分に数えない数え方では赤になる（区分はアルバムとの関係によらない）
    func testPositiveControlT9ExcludedSkipsVerdictFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.countRows) { FlawedRules.tally($0, excludedSkipsVerdict: true) },
            expected: ["除外の空と保留：期待と違う", "除外の非該当：期待と違う"],
            "除外を区分に数えない数え方では確かめが失敗するはず"
        )
    }

    // MARK: - 取れない除外を外す件数の表（9.15・タスク18.2）

    /// 陽性対照 T10：渡された取れない除外を見ずに全部数える数え方では、除外の 4 行が赤になる
    func testPositiveControlT10IgnoresUnreachableFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.omissionRows) { FlawedRules.tally($0.records) },
            expected: [
                "取れない除外の空：期待と違う", "取れない除外の保留：期待と違う", "取れない除外の非該当：期待と違う",
                "取れない除外の未処理：期待と違う",
            ],
            "取れない除外も数える数え方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 T11：除外の数だけから外し、空・保留・非該当・未処理の数には残す数え方では、同じ 4 行が赤になる
    func testPositiveControlT11OmitsOnlyExcludedCountFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.omissionRows) { input in
                var counts = FlawedRules.tally(input.records)
                counts.excluded -= input.records.filter { $0.membership == .excluded && input.unreachable.contains($0.id) }.count
                return counts
            },
            expected: [
                "取れない除外の空：期待と違う", "取れない除外の保留：期待と違う", "取れない除外の非該当：期待と違う",
                "取れない除外の未処理：期待と違う",
            ],
            "除外の数だけから外す数え方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 T12：除外かを見ずに、渡された写真の記録を全部外す数え方では、除外でない 2 行が赤になる
    func testPositiveControlT12OmitsAnyMembershipFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.omissionRows) { input in
                FlawedRules.tally(input.records.filter { !input.unreachable.contains($0.id) })
            },
            expected: ["覚えにあるが関係なし：期待と違う", "覚えにあるが追加済み：期待と違う"],
            "除外でない記録も外す数え方では確かめが失敗するはず"
        )
    }

    // MARK: - タスク15.1 の壊した作り（Z1〜Z3）を J 場面（SkyAlbumAssemblyTests の係の段）に流す

    private typealias ClassifierFailureItem = SkyClassifierFailureItem

    /// 壊した係を J 場面に流した破れ
    private static func classifierFailureProblems(_ flaw: FlawedCoordinator.Flaw) async -> [String] {
        await SkyClassifierFailureScript.problems(SkyClassifierFailureScript.allScenes, FlawedCoordinator.maker(flaw))
    }

    /// J 場面の赤のマスを、流し手の破れの文の形にし、場面の順・項目の順に並べる（台本に無い番号は、その番号の文を足す）
    private static func brokenClassifierFailure(_ marks: (String, [ClassifierFailureItem])...) -> [String] {
        let scenes = SkyClassifierFailureScript.allScenes
        var lines: [String] = []
        for scene in scenes {
            let items = marks.filter { $0.0 == scene.code }.flatMap(\.1)
            for item in ClassifierFailureItem.allCases where items.contains(item) {
                lines.append(SkyClassifierFailureScript.line(scene, item))
            }
        }
        for (code, _) in marks where !scenes.contains(where: { $0.code == code }) {
            lines.append("台本に無い場面：\(code)")
        }
        return lines
    }

    /// 陽性対照 Z1（A3）：判定の版を初回の印を書いた後で読む作りでは赤になる（組めなかった回に印の読みと書き込みが残る）
    func testPositiveControlZ1ReadsVersionAfterTokenFails() async {
        let problems = await Self.classifierFailureProblems(.readsVersionAfterToken)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenClassifierFailure(("J1", [.record, .calls])),
            "版を印の後で読む作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z2（A3）：判定を組めなかったときに、表示を storeUnavailable にする作りでは赤になる
    func testPositiveControlZ2ClassifierFailureAsStoreUnavailableFails() async {
        let problems = await Self.classifierFailureProblems(.classifierFailureAsStoreUnavailable)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenClassifierFailure(("J1", [.state])),
            "組めなかったのを記録の失敗と同じ表示にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z3（A3）：判定を組めなかった回も、scan_started と scan_finished を送る作りでは赤になる
    func testPositiveControlZ3SendsScanEventsOnClassifierFailureFails() async {
        let problems = await Self.classifierFailureProblems(.sendsScanEventsOnClassifierFailure)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenClassifierFailure(("J1", [.events]), ("J2", [.events])),
            "始めていないのに始めた・終わったを送る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z12（A3・タスク15.4 へ渡す止まった理由）：判定を組めなかったときに、最後の回に止まった理由を残さない作りでは赤になる
    /// （J2 は 2 回目に始めたときに最後の回を消してから回し終えるので、本物と同じ）
    func testPositiveControlZ12SkipsClassifierFailureLastScanFails() async {
        let problems = await Self.classifierFailureProblems(.skipsClassifierFailureLastScan)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenClassifierFailure(("J1", [.lastScan])),
            "止まった理由を残さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z13（A3）：判定を組めなかったときに、sky_album_error とログの行を送らない作りでは赤になる
    func testPositiveControlZ13SkipsClassifierFailureErrorFails() async {
        let problems = await Self.classifierFailureProblems(.skipsClassifierFailureError)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenClassifierFailure(("J1", [.events, .lines]), ("J2", [.events, .lines])),
            "組めなかったのを送らない作りでは確かめが失敗するはず"
        )
    }
}

// MARK: - わざと壊した決め方と数え方（陽性対照用・このファイルの中だけ）

private enum FlawedRules {
    /// 本物の決め方の写しに、壊す所の旗を付けたもの（旗が無ければ本物と同じ）
    ///
    /// - restrictedAsOff：ON・制限を off にする（D1）
    /// - unreadableAsOff：読めない記録を off にする（D2）
    /// - ignoresEnabled：OFF の旗を見ず、許可と初回スキャン済みの印で決める（D3）
    /// - constantPermission：needsPermission に今の許可の状態を載せず、どれも未決定を載せる（D4）
    /// - notDeterminedAsAuthorized：未決定を全写真として扱う（D5）
    /// - ignoresInitialScan：初回スキャン済みの印を見ずに件数を読む（D6）
    /// - albumIDAsScanned：アルバムの ID があれば初回スキャン済みとして扱う（D7）
    /// - idleWithoutCounts：初回スキャン済みでも件数を読まず、0 件で idle にする（D8。消えた ID の枝は本物と同じ）
    /// - ignoresMissingID：消えたと分かったアルバムの ID を見ない（D9・タスク14.4）
    /// - missingWithoutComparingID：状態の行の ID と比べず、消えた ID の覚えがあれば albumMissing にする（D10・タスク14.4）
    static func decide(
        _ input: SkyAlbumStateInput,
        restrictedAsOff: Bool = false,
        unreadableAsOff: Bool = false,
        ignoresEnabled: Bool = false,
        constantPermission: Bool = false,
        notDeterminedAsAuthorized: Bool = false,
        ignoresInitialScan: Bool = false,
        albumIDAsScanned: Bool = false,
        idleWithoutCounts: Bool = false,
        ignoresMissingID: Bool = false,
        missingWithoutComparingID: Bool = false
    ) -> SkyAlbumStateStep {
        let state: SkyAlbumStoreState
        switch input.stored {
        case let .success(value):
            state = value
        case let .failure(error):
            return unreadableAsOff ? .decided(.off) : .decided(.storeUnavailable(error))
        }
        guard state.settings.isEnabled || ignoresEnabled else {
            return .decided(.off)
        }
        let authorization: SkyLibraryAuthorization =
            notDeterminedAsAuthorized && input.authorization == .notDetermined ? .authorized : input.authorization
        guard authorization == .authorized else {
            if restrictedAsOff, authorization == .restricted {
                return .decided(.off)
            }
            return .decided(.needsPermission(constantPermission ? .notDetermined : authorization))
        }
        let scanned = state.initialScanCompleted || (albumIDAsScanned && state.albumID != nil)
        guard scanned || ignoresInitialScan else {
            return .decided(.readyForInitialScan)
        }
        let missing = if missingWithoutComparingID {
            input.missingAlbumID != nil
        } else {
            state.albumID != nil && state.albumID == input.missingAlbumID
        }
        if missing, !ignoresMissingID {
            return .readCountsAlbumMissing
        }
        return idleWithoutCounts ? .decided(.idle(.zero)) : .readCounts
    }

    /// 本物の数え方の写しに、壊す所の旗を付けたもの（旗が既定なら本物と同じ）
    ///
    /// - autoCountsAsAdded が偽：自動で加えた写真を追加済みに数えない（T1）
    /// - excludedAwaitsReview：除外の空と保留を確認待ちに数える（T2）
    /// - nonSkyAwaitsReview：関係なしの非該当も確認待ちに数える（T3）
    /// - manualCountsAsAdded が偽：手で加えた写真を追加済みに数えない（T4）
    /// - droppedNotAwaiting：外した空を確認待ちに数えない（T5）
    /// - rejudgeNotAwaiting：判定し直しの印がある写真を確認待ちに数えない（T6）
    /// - pendingCountsOnce：未処理を理由ごとに 1 件として数える（T7）
    /// - includesZeroReasons：0 件の理由も鍵に入れる（T8）
    /// - excludedSkipsVerdict：除外の写真を判定の区分に数えない（T9）
    static func tally(
        _ records: [SkyPhotoRecord],
        autoCountsAsAdded: Bool = true,
        excludedAwaitsReview: Bool = false,
        nonSkyAwaitsReview: Bool = false,
        manualCountsAsAdded: Bool = true,
        droppedNotAwaiting: Bool = false,
        rejudgeNotAwaiting: Bool = false,
        pendingCountsOnce: Bool = false,
        includesZeroReasons: Bool = false,
        excludedSkipsVerdict: Bool = false
    ) -> SkyRecordCounts {
        var counts = SkyRecordCounts.zero
        var excludedJudged = 0
        var unrelatedNonSky = 0
        for record in records {
            var isSkyOrHold = false
            switch record.outcome {
            case let .judged(classification, _):
                let countsVerdict = !(excludedSkipsVerdict && record.membership == .excluded)
                switch classification.verdict {
                case .sky:
                    if countsVerdict { counts.sky += 1 }
                    isSkyOrHold = true
                case .hold:
                    if countsVerdict { counts.hold += 1 }
                    isSkyOrHold = true
                case .nonSky:
                    if countsVerdict { counts.nonSky += 1 }
                    if record.membership == .none { unrelatedNonSky += 1 }
                }
            case let .pending(reason):
                if pendingCountsOnce {
                    counts.pending[reason] = 1
                } else {
                    counts.pending[reason, default: 0] += 1
                }
            }
            switch record.membership {
            case .none:
                break
            case let .added(automatically):
                if automatically {
                    counts.autoAdded += 1
                    if autoCountsAsAdded { counts.added += 1 }
                } else if manualCountsAsAdded {
                    counts.added += 1
                }
            case .excluded:
                counts.excluded += 1
                if isSkyOrHold { excludedJudged += 1 }
            }
        }
        if includesZeroReasons {
            for reason in SkyPendingReason.allCases where counts.pending[reason] == nil {
                counts.pending[reason] = 0
            }
        }
        let review = SkyAlbumRules.reviewList(records)
        // 確認の一覧から、壊した作りが外す写真を引く（外した空・判定し直しの印がある写真）
        let notAwaiting = (review.sky + review.hold).filter { record in
            (droppedNotAwaiting && record.reviewChoice == .dropped) || (rejudgeNotAwaiting && record.needsRejudge)
        }.count
        counts.awaitingReview = review.sky.count + review.hold.count - notAwaiting
            + (excludedAwaitsReview ? excludedJudged : 0) + (nonSkyAwaitsReview ? unrelatedNonSky : 0)
        return counts
    }
}

// MARK: - わざと壊した分け方（陽性対照用・このファイルの中だけ・タスク15.7）

/// 1 か所だけ壊した、渡した確定の分け方（SkyApplyVerdict.of の写し。壊していない所は本物と同じ）
enum FlawedApplyVerdict {
    /// 壊し方
    enum Flaw: Sendable {
        /// Z101：失敗を見ない（入っている枚数が 1 以上なら成功、0 なら nothing）
        case ignoresFailure
        /// Z102：もう入っていた写真を、入っている枚数に数えない
        case inAlbumSkipsAlready
        /// Z103：入らなかった枚数で、もう入っていた写真を引かない
        case notAddedKeepsAlready
        /// Z104：失敗があれば、入らなかった枚数によらず失敗にする
        case failsOnAnyFailure
    }

    /// 壊した分け方
    static func decider(_ flaw: Flaw) -> SkyApplyVerdictDecider {
        { result, attempted in
            of(flaw, result, attempted: attempted)
        }
    }

    /// 本物と同じ形で分ける（壊し方の所だけ変える）
    private static func of(_ flaw: Flaw, _ result: SkyDeliveryResult, attempted: Int) -> SkyApplyVerdict {
        let inAlbum = flaw == .inAlbumSkipsAlready
            ? result.delivered.count
            : result.delivered.count + result.alreadyPresent.count
        let notAdded = flaw == .notAddedKeepsAlready
            ? max(0, attempted - result.delivered.count)
            : max(0, attempted - result.delivered.count - result.alreadyPresent.count)
        if flaw != .ignoresFailure, let failure = result.failure, notAdded >= 1 || flaw == .failsOnAnyFailure {
            return .failed(notAdded: notAdded, reason: failure)
        }
        if inAlbum >= 1 {
            return .added(inAlbum: inAlbum)
        }
        return .nothing
    }
}

// MARK: - わざと壊した係（陽性対照用・このファイルの中だけ）

/// 1 か所だけ壊した係。壊していない所は本物の SkyAlbumCoordinator と同じ流れ（列・読み方・書き方・計測・表示の決め方）
@MainActor
private final class FlawedCoordinator: SkyAlbumCoordinatorUnderTest {
    enum Flaw: Sendable {
        /// 1：OFF にしてもスキャンを止めない
        case keepsScanningOnOff
        /// 2：OFF を保存できた後に、記録を消す
        case erasesOnOff
        /// 3：OFF で、状態の行を初期値（OFF）に戻して書く
        case writesInitialOnOff
        /// 4：ON を保存できた後に、全写真でなければ許可を求める
        case requestsPermissionOnEnable
        /// 5：ON・全写真なら、初回スキャン済みの印を見ずに件数を読む
        case ignoresInitialScan
        /// 6：保存に失敗しても計測を送る
        case logsOnSaveFailure
        /// 7：同じ値でも保存して計測を送る
        case savesSameValue
        /// 8：操作を列に並べず、呼ばれたらすぐ流す
        case runsOperationsConcurrently
        /// 9：OFF を保存できたときだけスキャンを止める（列に並ぶ前に止めない）
        case stopsScanOnlyAfterSave
        /// 10：状態の行が読めなければ初期値として扱う（読み直し・ON・OFF のどれでも）
        case treatsUnreadableAsInitial
        /// 11：ON で、状態の行を初期値に ON だけ立てて書く
        case writesInitialOnEnable
        /// 12：読み直しで、状態の行が初期値なら ON として扱う
        case reloadTreatsInitialAsOn
        /// 13：計測を送らない
        case neverLogs
        /// 14：保存できた後に表示を決め直さない
        case keepsStateAfterSave
        /// G1（タスク14.2 の指定）：復帰で、ON・未決定なら許可を求める（求めた後の許可の状態を今の値として比べる）
        case requestsOnBecameActive
        /// G2：復帰で、送るかを、記録の基準でなく係が覚えた値と比べて決める（作り直すと忘れる。記録の基準は本物と同じく書く）
        case comparesWithMemory
        /// G3：復帰で、基準と今が同じでも送る（基準があるとき・書かない）
        case logsWithoutChange
        /// G4：OFF の間も比べ、変わっていれば書いて送る
        case comparesWhileOff
        /// G5：復帰で記録が読めなければ、初期値の行に今の許可を基準として書く（表示は storeUnavailable のまま・送らない）
        case writesOverUnreadable
        /// G6：復帰で、基準が無くても送る（書くのは本物と同じ）
        case logsWithoutBaseline
        /// G7：「続ける」を列に並べず、呼ばれたらすぐ流す
        case requestBypassesQueue
        /// G8：「続ける」で、ON・未決定かを見ずに求める（読めない記録では求めないのは本物と同じ）
        case requestsRegardless
        /// G9：ON の保存で基準を書かない（isEnabled だけを書く）
        case skipsBaselineOnEnable
        /// G10：復帰で、表示を今に合わせない（置き場が無いときの off と、読めないときの storeUnavailable は本物と同じく出す）
        case keepsStateOnBecameActive
        /// G11：復帰で、置き場が無くても開く（読む）
        case opensWithoutStore
        /// G12：復帰で、基準の保存に失敗しても送る
        case logsOnBaselineSaveFailure
        /// G13：「続ける」で求めた後に、基準を書かない（送るのは本物と同じ）
        case skipsBaselineAfterRequest
        /// G14：復帰で、基準の保存に失敗したら storeUnavailable(保存の失敗) にする
        case unavailableOnBaselineSaveFailure
        /// G15：「続ける」で記録が読めなくても、未決定なら許可を求める（表示は storeUnavailable・書かない・送らない）
        case requestsWhenUnreadable
        /// G16：復帰で、基準を書かない（送るかは本物と同じく、前の基準があって変わっていれば送る）
        case skipsBaselineOnBecameActive
        /// G17：「続ける」で求めず、今の許可の状態を答えとして扱う（書くか・送るかは本物と同じ決め方）
        case neverRequests
        // ここからタスク14.3（S 場面と低電力の表だけに流す）
        /// S1：OFF の間も始める（ON かを見ない）
        case startsWhileOff
        /// S2：初回の前に変更履歴の印を書かない
        case skipsTokenBeforeInitial
        /// S3：どの種類でも、印があっても、毎回印を読んで書き直す
        case rewritesTokenEveryScan
        /// S4：初回の印を、写真の並びを読んだ後に読んで書く
        case readsTokenAfterLibrary
        /// S5：印が読めなければ始めない（表示は今に合わせる）
        case stopsWhenTokenUnreadable
        /// S6：初回を回し終えても、初回スキャン済みを書かない
        case neverWritesInitialCompleted
        /// S7：初回が中断・止まったで閉じても、初回スキャン済みを書く
        case writesInitialCompletedWhenStopped
        /// S8：新しい写真に再スキャンの規則を使う
        case newPhotosUseRescanRule
        /// S9：背面に回っても何もしない（世代も進めず、止めない）
        case ignoresBackground
        /// S10：背面で止めたスキャンを、復帰で同じ種類で始め直す（復帰が返す Task の中で、始め直した回の終わりも待つ）
        case restartsAfterBackground
        /// S11：世代を見ない（始める前の止める知らせを拾わない・始めた直後の出し直しもしない）
        case ignoresGeneration
        /// S12：2 回目の startScan も列に並べる
        case queuesSecondStart
        /// S13：始めたときに scanning を出さない（流れの値だけを写す）
        case skipsInitialScanning
        /// S14：流れの値を表示に写さない（始めたときの scanning のまま）
        case ignoresStreamValues
        /// S15：スキャンを列に通さない（ほかの操作を待たずに、すぐ流す）
        case bypassesQueue
        /// S16：ms_per_photo を、判定した数と未処理の合計で割る
        case dividesByAllPhotos
        /// S17：中断・止まったで閉じても、completed で送る
        case reportsStopAsCompleted
        /// S18：本機能のエラーで止まっても、sky_album_error を送らない
        case neverSendsScanError
        /// S19：種類を見ない（初回済みでも初回を、初回の前でも新しい写真・再スキャン・差分を始める）
        case ignoresKind
        /// S20：走り終えた回を最後の回に残さない（閉じたら消す）
        case clearsLastScan
        /// S21：再スキャンに初回の規則（scanTargets）を使う
        case rescanUsesInitialRule
        /// S22：世代を列の頭でしか見ない（await の後と、始めた直後には見ない）
        case checksGenerationOnlyAtHead
        /// S23：列の操作の Task をそのまま返す（取り消しが進み具合の流れの手放しになる）
        case returnsQueueTask
        /// S24：スキャンが何も流さずに閉じたら、終わったの計測を送らない
        case skipsFinishedOnEmptyStream
        /// S25：全写真の許可かを見ずに始める（窓口が止めるところまで進む）
        case ignoresPermission
        /// S26：記録の失敗（スキャンの外）で sky_album_error を送らない
        case skipsStoreFailureError
        /// S27：OFF を保存しても最後の回を消さない
        case keepsLastScanOnOff
        /// L1：新しい写真の前にも低電力の知らせを出す
        case lowPowerNoticeForNewPhotos
        /// L2：低電力モードかを見ずに、初回と再スキャンの前は知らせを出す
        case ignoresLowPowerMode
        /// L3：低電力の知らせを出さない
        case neverNoticesLowPower
        // ここからタスク14.3 のテストの揺れの直し（「途中」を読む S1・S21 の場面だけに流す）
        /// 壊した作りではない（写す値は本物と同じ）。流れの値を、写す前に lateCopyNanoseconds だけ待ってから表示に写す。
        /// 「途中」を読む前の待ち合わせの陽性対照に使う（係の写しが、テストの「途中」の読みより後になる形を必ず作る）
        case copiesStreamValuesLate
        // ここからタスク14.4（V・W 場面だけに流す）
        /// K1：準備の許可の不足を「消えた」に写す（覚えて名前を消す。表示は本物と同じく今の許可に合わせる）
        case permissionAsMissing
        /// K2：記録にアルバムの ID が無くても準備を呼ぶ
        case preparesWithoutAlbumID
        /// K3：消えたとき、覚えず名前も変えずに、空の中身のアルバムとして比べる
        case comparesWhenMissing
        /// K4：取れない除外を記録から取り除く（タスク18.2 の前の作り。向きを逆にした・案で利用者が承認した）
        case removesVanishedExclusions
        /// K5：今もある写真の読みが投げたら、空の集まりを渡して比べる
        case comparesWithEmptyOnReadFailure
        /// K6：書き換えと取り除きを、2 回に分けて保存する（書き換えが先）
        case savesInTwoCommits
        /// K7：取り除いた写真も sky_album_removed の数に入れる（合わせて 1 枚以上なら送る）
        case countsRemovalsAsRemoved
        /// K8：保存に失敗しても sky_album_removed を送る（その後に sky_album_error）
        case logsRemovedOnSaveFailure
        /// K9：消えたことを覚えない（開いたその場だけ albumMissing を出し、ほかの読み直しで外れる）
        case forgetsMissing
        /// K10：消えた覚えを ID でなく旗で持つ（作り直しでは外れず、開いてアルバムが読めたときだけ外れる）
        case missingAsFlag
        /// K11：アルバムにある除外も、今もある写真に無ければ、取れないとして件数から外す
        case hidesExclusionsInAlbum
        /// K12：今もある写真を追加済みだけで読む（除外を入れない）
        case readsExistingForAddedOnly
        /// K12b：今もある写真を除外だけで読む（追加済みを入れない）
        case readsExistingForExcludedOnly
        /// K13：中身が空のアルバムを「消えた」として扱う
        case emptyAlbumAsMissing
        /// K14：名前を写さない（開いたときも作り直しの後も）
        case skipsAlbumTitle
        /// K15：OFF の間も、開いたときに比べる
        case opensWhileOff
        /// K16：作り直しで記録に ID が無い（準備を読み直す合図）ときも sky_album_error を送る
        case sendsErrorOnRecreateSignal
        /// K17：作り直しの、作る口の失敗と記録の失敗で sky_album_error を送らない（途中の許可の不足は本物と同じく送る）
        case skipsRecreateFailureError
        /// K18：作り直しで、全写真の許可かを見ずに出口を呼ぶ（OFF かは本物と同じく見る）
        case recreatesWithoutPermission
        /// K19：比べる操作を列に通さない（呼ばれたらすぐ流す）
        case openBypassesQueue
        /// K20：消えたと分かったら、その場で出口の作り直しを呼ぶ（失敗は捨てる）
        case recreatesOnMissing
        /// K21：作り直しの途中の許可の不足で sky_album_error を送らない
        case skipsRecreatePermissionError
        /// K22：ライブラリから消えた追加済みを取り除かない（規則が返した消えた写真を捨てる）
        case keepsVanishedAdded
        /// K23：作り直しで失敗しても nil を返す（画面が失敗を出せない。表示と計測は本物と同じ）
        case returnsNilOnRecreateFailure
        /// K24：開いたときの門で、全写真の許可かを見ない（ON・初回スキャン済み・記録の ID は本物と同じく見る）
        case opensWithoutPermission
        /// K25：開いたときの門で、初回スキャン済みかを見ない（ON・許可・記録の ID は本物と同じく見る）
        case opensBeforeInitialScan
        /// K26：作り直しで、OFF かを見ない（許可は本物と同じく見る）
        case recreatesWhileOff
        // ここからタスク18.2（取れない除外を残し、件数にだけ出さない・9.15。V・W 場面だけに流す）
        /// K27：取れない除外を覚えても、件数を読むときに渡さない（全部数える）
        case countsUnreachable
        /// K28：アルバムが消えたと分かった回に、除外を読まない
        case skipsUnreachableWhenMissing
        /// K29：記録にアルバムの ID が無い回に、除外を読まない
        case skipsUnreachableWithoutAlbumID
        /// K30：比べるときの今もある写真の読みが投げたら、取れない除外の覚えを空にする
        case forgetsUnreachableOnReadFailure
        /// K31：一度取れなかった除外を、また取れても覚えから外さない
        case keepsUnreachableForever
        /// K32：また取れた除外の、消えた時刻を外さない
        case keepsDeletionTime
        /// K33：まだ取れない除外の、消えた時刻も外す
        case clearsTimeOfUnreachable
        // ここからタスク14.5 の前半（C10 は E 場面に、ほかは P 場面だけに流す）
        /// C1：excluded_count に採らなかった保留を数えない（外した空だけを数える）
        case excludedCountSkipsHold
        /// C2：作り直しで記録と違う ID が返っても、まだ送っていない作った ID として覚えない
        case skipsCreatedMemoryOnRecreate
        /// C3：確定で作ったときに覚えない（作ったその確定だけを「作った」にし、渡すのが失敗したやり直しは「使い回した」になる）
        case skipsCreatedMemoryOnApply
        /// C4：同じ名前のアルバムがあって選択が無いとき、一覧を返さずに新しく作る
        case createsWithoutChoice
        /// C5：「使う」の ID が今の一覧にあるかを見ずに使う
        case usesUnlistedAlbum
        /// C6：選択を記録に書かずに渡す（計画と計測の数は、重ねた選択で作る）
        case skipsSelectionSave
        /// C7：外した空だけの確定でも、出口の準備を呼ぶ（結果は使わない）
        case preparesForExclusionsOnly
        /// C8：準備で記録のアルバムが消えていたとき、sky_album_error とログの行を送らない（覚えるのと表示は本物と同じ）
        case skipsMissingError
        /// C9：スキャン中の確定も列に並べる
        case queuesApplyDuringScan
        /// C10：ON・OFF で状態の行が読めない・保存できないとき、sky_album_error を送らない（14.1 の作り。E 場面に流す）
        case skipsEnabledFailureError
        /// C11：ログの行を書かない（sky_album_error は本物と同じく送る）
        case skipsLogLine
        /// C12：途中で失敗した確定でも sky_album_applied を送る（失敗の写しと覚えの扱いは本物と同じ）
        case appliesOnFailure
        /// C13：外した空だけの確定でも sky_album_applied を送る（album は使い回した）
        case appliesForExclusionsOnly
        /// C14：added_count に、もう入っていた写真も数える
        case countsAlreadyPresent
        /// C15：候補でない写真（非該当・追加済み・除外）の選択も記録に書く（記録の無い写真は本物と同じく捨てる）
        case writesNonCandidateChoices
        /// C16：渡す段でアルバムが消えたとき、消えた覚えを立てない（名前を消すのと送るのは本物と同じ）
        case forgetsMissingOnDeliver
        /// C17：選んだアルバムが使う前に消えたときも sky_album_error を送る（ログの行も書く）
        case sendsErrorOnChosenAlbumMissing
        /// C18：写真ライブラリの側の失敗（許可の不足・作る・加える・変更履歴など）でも storeUnavailable にする
        ///     （消えたと取り消しは本物と同じ）
        case libraryFailureAsStoreFailure
        /// C19：確定で名前を写さない（準備で読めたとき・選んだ結果で決めたとき。消えたときに消すのは本物と同じ）
        case skipsTitleOnApply
        /// C20：OFF・全写真でないかを見る前に、記録を読んで選択を書く（渡さないのは本物と同じ）
        case savesSelectionBeforeGate
        /// C21：準備で記録のアルバムが消えていたとき、消えた覚えを立てない（名前を消すのと送るのは本物と同じ）
        case forgetsMissingOnPrepare
        /// C22：写真ライブラリの側の失敗で sky_album_error とログの行を送らない（表示は本物と同じ）
        case skipsLibraryFailureError
        /// C23：確定の記録の失敗（状態の行・記録の読み・保存）で sky_album_error とログの行を送らない（表示は本物と同じ）
        case skipsApplyStoreFailureError
        /// C24：渡さずに止まったときも、エラーでなく notApplied(nil) を返す（画面が失敗を出せない。表示と計測は本物と同じ）
        case returnsNilOnApplyFailure
        // ここからタスク14.5 の後半（R・U・X 場面だけに流す）
        /// M1：外せても sky_album_removed を送らない
        case skipsRemovedEvent
        /// M2：外すときに記録のアルバムが消えていても、消えた覚えを立てない（送るのは本物と同じ）
        case forgetsMissingOnRemove
        /// M3：外すときの写真ライブラリの側の失敗（許可の不足・外す口・変更履歴）を storeUnavailable にする（送るのは本物と同じ）
        case removeLibraryFailureAsStoreFailure
        /// M4：外すときに OFF かを見ない
        case removesWhileOff
        /// M5：外すときに全写真の許可かを見ずに出口を呼ぶ（OFF かは本物と同じく見る）
        case removesWithoutPermission
        /// M6：取り消しで、戻した記録を書かない（書けたとして表示を合わせる）
        case skipsRestoreSave
        /// M7：取り消しで、除外かを見ずに戻す（追加済み・関係なしも、関係なし・未決・今の時刻にして書く）
        case restoresNonExcluded
        /// M8：取り消しで OFF かを見ない
        case restoresWhileOff
        /// M9：取り消しでも全写真の許可を見る（全写真でなければ戻さず、許可の不足を返す・送らない）
        case restoreChecksPermission
        /// M10：スキャン中の外す・取り消しも列に並べる
        case queuesManageDuringScan
        /// M11：外す・取り消しのログの行の件数を、写真の数でなく 0 にする
        case manageLogCountZero
        /// M12：消去で、列に並ぶ前にスキャンを止めない（世代も進めない）
        case eraseKeepsScanning
        /// M13：消せた後に、覚え（名前・最後の回・消えた覚え・まだ送っていない作った ID）を消さない（off にするのは本物と同じ）
        case eraseKeepsMemory
        /// M14：消せた後に、読めない記録だったことを送らない（sky_album_error もログの行も）
        case eraseSkipsUnreadableError
        /// M15：消去の見分けで件数を読まない（状態の行だけで、読めない記録かを決める）
        case eraseSkipsCountsCheck
        /// M16：消せた後に、状態の行を読み直して表示を決める（読むと置き場ができる）
        case eraseRereadsState
        /// M17：消せた後に sky_album_enabled_changed（false）を送る
        case eraseLogsEnabledChanged
        /// M18：消去で、置き場があって状態の行が読めて OFF なら消さない（表示を今に合わせて nil を返す）
        case eraseSkipsWhileOff
        /// M19：消せなかったとき、表示を storeUnavailable にしない（送るのは本物と同じ）
        case eraseFailureKeepsState
        /// M20：外す・取り消し・消去で、止まった理由を返さない（いつも nil。表示と計測は本物と同じ）
        case manageReturnsNil
        /// M21：外す・取り消し・消去で、ログの行を書かない（sky_album_error は本物と同じく送る）
        case manageSkipsLogLine
        /// M22：外す・取り消し・消去で、sky_album_error とログの行を送らない（表示は本物と同じ）
        case manageSkipsError
        /// M23：消せなかったときも、覚えを消す（表示と計測は本物と同じ）
        case eraseFailureForgetsMemory
        /// Z1（タスク15.1）：判定の版を、初回の印を書いた後で読む（組めなかった回に印の書き込みが残る）
        case readsVersionAfterToken
        /// Z2（タスク15.1）：判定を組めなかったときに、記録の失敗と同じく storeUnavailable にする（最後の回と送るものは本物と同じ）
        case classifierFailureAsStoreUnavailable
        /// Z3（タスク15.1）：判定を組めなかった回も、scan_started と scan_finished（stopped）を送る（表示・最後の回は本物と同じ）
        case sendsScanEventsOnClassifierFailure
        /// Z12（タスク15.1）：判定を組めなかったときに、最後の回に止まった理由を残さない（表示と送るものは本物と同じ）
        case skipsClassifierFailureLastScan
        /// Z13（タスク15.1）：判定を組めなかったときに、sky_album_error とログの行を送らない（表示と最後の回は本物と同じ）
        case skipsClassifierFailureError
        /// Z23（タスク15.1 の問7）：画面を開いたときに、置き場が無くても開く（読む。読んだ後は本物と同じ流れ）
        case opensStoreOnOpen
        // ここからタスク15.6（F・O 場面だけに流す）
        /// Z64：候補を写真の並びで並べない（記録の並び＝識別子の順のまま。ライブラリに無い記録は本物と同じく落とす）
        case reviewKeepsRecordOrder
        /// Z65：ライブラリに無い候補も出す（写真の並びで並べた後ろに、記録の並びで足す）
        case reviewKeepsVanished
        /// Z66：候補を選択で絞る（外した写真を出さない）
        case reviewHidesDropped
        /// Z67：候補が読めないとき（状態の行・記録の全部）も sky_album_error とログの行を送る（受け身の読みなのに）
        case reviewSendsReadError
        /// Z68：スキャン中の読みも列に並べる
        case queuesReviewDuringScan
        /// Z69：読むときに OFF かを見ない
        case reviewsWhileOff
        /// Z70：読むときに全写真の許可かを見ずに写真の並びを読む（投げたら本物と同じく表示を今に合わせて理由を返す）
        case reviewsWithoutPermission
        /// Z71：記録の全部が読めないとき、表示を storeUnavailable にしない（表示を今に合わせる）
        case reviewReadFailureKeepsState
        /// Z72：読めなかった理由を返さない（いつも notRead(nil)。表示と計測は本物と同じ）
        case reviewReturnsNilReason
        /// Z73：確認の候補でない写真（記録はある）にも選択を書く
        case writesNonCandidateChoice
        /// Z74：スキャン中の書き込みも列に並べる
        case queuesChoiceDuringScan
        /// Z75：書くときに OFF かを見ない
        case choosesWhileOff
        /// Z76：書くときも全写真の許可を見る（全写真でなければ書かずに skipped・送らない）
        case choiceChecksPermission
        /// Z77：書くときの失敗（状態の行・その写真の記録・保存）で sky_album_error とログの行を送らない（表示は本物と同じ）
        case choiceSkipsError
        /// Z78：その写真の記録の読みと保存の失敗で storeUnavailable にしない（表示を今に合わせて送る）
        case choiceFailureKeepsState
        /// Z79：何もしなかったとき（スキャン中・OFF・候補でない・記録が無い）も recorded を返す
        case choiceReportsSkipAsRecorded
        /// Z80：書く口のログの行の件数を、写真の数でなく 0 にする
        case choiceLogCountZero
        /// Z81：記録と同じ選択でも書く（時刻を今にして 1 回書く）
        case writesSameChoice
        /// Z82：書かずに recorded を返す（候補なら、書けたとして表示を合わせる）
        case skipsChoiceSave
        /// Z83：書けなかった理由を返さない（失敗も skipped。表示と計測は本物と同じ）
        case choiceReturnsSkipOnFailure
        // ここからタスク15.7（P 場面の全部に流す）
        /// Z97：確定で、ライブラリの並びで絞らない（スキャンの範囲は本物と同じく読むが、記録の全部を写真の ID の順のまま使う）
        case applyKeepsAllRecords
        /// Z98：確定で、並べ直さない（ライブラリに無い記録は本物と同じく落とすが、並びは写真の ID の順のまま）
        case applyKeepsRecordOrder
        /// Z99：返り値の attempted に、計画の枚数でなく「加わった＋もう入っていた」を入れる（画面の失敗の件数が 0 になる）
        case attemptedCountsDelivered
        /// Z100：確定でスキャンの範囲が読めないとき、候補の読みと同じく送らない（表示を今に合わせて理由を返すのは本物と同じ）
        case applySkipsTargetsFailureError
        // ここからタスク15.7 の確定の結果の覚え（P 場面の全部〔P1〜P38〕に流す）
        /// Z105：確定の結果を覚えない
        case forgetsApplied
        /// Z106：分け方を使わず、加わった＋もう入っていたを覚える（失敗の回も）
        case remembersDeliveredOnFailure
        /// Z107：分け方を使わず、失敗の無い回だけ覚える（直後の印が読めず全部入った回を覚えない）
        case remembersOnlyWithoutFailure
        /// Z108：次の確定の始めに消さない
        case keepsAppliedOnApply
        /// Z109：スキャンを始めたときに消さない
        case keepsAppliedOnScan
        /// Z110：OFF を保存できたときに消さない
        case keepsAppliedOnDisable
        /// Z111：記録を消せたときに消さない
        case keepsAppliedOnErase
        // ここからタスク15.8 の一覧を読む口（B 場面だけに流す）
        /// Z125：一覧をライブラリで絞らない（写真の並びは読むが使わず、記録の全部から記録の順＝識別子の順で出す）
        case listSkipsLibraryFilter
        /// Z126：一覧を並べ直さない（ライブラリにある記録だけ残すが、記録の順＝識別子の順のまま）
        case listKeepsRecordOrder
        /// Z127：自動で加えた写真を追加済みの一覧に入れない
        case listDropsAutoAdded
        /// Z235（タスク21.4・要件11.9）：手で加えた写真も「自動で加えた」と返す
        case listMarksAllAutoAdded
        /// Z236（タスク21.4・要件11.9）：どれが自動で加えた写真かを返さない
        case listForgetsAutoAdded
        /// Z128：一覧が読めないとき（状態の行・写真の並び・記録の全部）も sky_album_error とログの行を送る（受け身の読みなのに）
        case listSendsReadError
        /// Z129：一覧を読むときに OFF かを見ない
        case listsWhileOff
        /// Z130：一覧を読むときに全写真の許可かを見ずに写真の並びを読む（投げたら本物と同じく表示を今に合わせて理由を返す）
        case listsWithoutPermission
        /// Z131：スキャン中の一覧の読みも列に並べる
        case queuesListDuringScan
        /// Z132：一覧を読めなかった理由を返さない（notRead(nil) にする）
        case listReturnsNilReason
        // ここからタスク15.8 の結果の覚えを消す時機（P 場面の全部〔P1〜P41〕に流す）
        /// Z133：開いたときにアルバムが消えたと分かっても、結果の覚えを消さない
        case keepsAppliedOnOpenMissing
        /// Z134：外す・確定の途中でアルバムが消えたと分かっても、結果の覚えを消さない
        case keepsAppliedOnDeliverMissing
        /// Z135：作り直して新しいアルバムを作っても、結果の覚えを消さない
        case keepsAppliedOnRecreate
        // ここからタスク15.8 の後の画面の直し（入れた写真が減ったら結果の覚えを消す。P 場面の全部〔P1〜P47〕に流す）
        /// Z151：アプリでアルバムから外しても、結果の覚えを消さない
        case keepsAppliedOnRemove
        /// Z152：外せたかを見ずに、外す口を呼ぶ前に結果の覚えを消す（追加済みでない回も、外せなかった回も消える）
        case clearsAppliedBeforeRemove
        /// Z153：開いたときの比較で、追加済みが減った（写真アプリで外した・消した）と分かっても、結果の覚えを消さない
        case keepsAppliedOnCompare
        /// Z154：開いたときの比較で、取れない除外があるだけの回（何も書かない・タスク18.2）も、結果の覚えを消す
        case clearsAppliedOnVanishedExclusions
        /// Z194（タスク18.2）：開いたときの比較で書いたら、除外の消えた時刻を外しただけの回も、結果の覚えを消す
        case clearsAppliedOnTimeCleared
        // ここからタスク15.5 の件数の画面の添え物を読む口（EX 場面だけに流す）
        /// Z155：写真の並びは読むが絞らず、記録だけで「ほかの版がある」を決める
        case detailsSkipsLibraryFilter
        /// Z156：「ほかの版がある」を、再スキャンの対象があるかで決める（写真の並びをいつも読む）
        case detailsUsesRescanTargets
        /// Z157：ほかの版の記録が無くても、写真の並びを読む
        case detailsAlwaysReadsLibrary
        /// Z158：列に並べずに読む
        case detailsBypassesQueue
        /// Z159：スキャン中（始めている印が立っている間）は、読まずにすぐ nil を返す（一覧を読む口と同じ形）
        case detailsRejectsDuringScan
        /// Z160：読んだ後（読まなかった後も）、表示を今に合わせる（一覧を読む口と同じ形）
        case detailsRefreshesState
        /// Z161：状態の行・記録の全部が読めないとき、storeUnavailable にする
        case detailsFailsState
        /// Z162：読めない・組めないときに、sky_album_error とログの行を送る（受け身の読みなのに）
        case detailsSendsError
        /// Z163：OFF かを見ない
        case detailsWhileOff
        /// Z164：全写真の許可かを見ない
        case detailsWithoutPermission
        /// Z165：初回スキャン済みかを見ない
        case detailsBeforeInitialScan
        /// Z166：置き場があるかを見ずに、状態の行を読む
        case detailsOpensStore
        /// Z167：判定を組めない・記録や写真の並びが読めないとき、大きさも返さない（nil にする）
        case detailsReturnsNilOnFailure
        /// Z168：アルバムの ID が無ければ、版を確かめない（開いたときの比較と同じ所で戻る形）
        case detailsRequiresAlbumID
        /// Z169：記録の大きさを読まない（0 を返す）
        case detailsSkipsStorageBytes
        /// Z170：判定を組めないとき、スキャンを始められなかった回と同じ知らせ方をする（最後の回に残し、送り、表示を今に合わせる）
        case detailsReportsClassifierFailure
        /// Z171：ほかの版の写真に、判定し直しの印を付けて書く
        case detailsMarksOtherVersion
    }

    private(set) var state: SkyAlbumFeatureState = .off
    private(set) var lastScan: SkyScanProgress?
    /// 写真アプリでの今の名前（タスク14.4。本物と同じく、読めたとき・作り直したときに入れ、消えたときに nil）
    private(set) var albumTitle: String?
    /// 最後の確定でアルバムに入っている写真の数（タスク15.7。本物と同じ時機に入れ・消す。
    /// Z105〜Z111・Z133〜Z135・Z151〜Z154・Z194 だけが変える）
    private(set) var lastApplied: Int?

    private let flaw: Flaw
    private let permission: any SkyLibraryPermissionProviding
    private let store: any SkyAlbumRecordStoring
    private let scanner: SkyPhotoScanner
    private let reader: any SkyPhotoLibraryReading
    private let history: any SkyPhotoChangeHistoryReading
    private let scope: SkyScanScope
    private let conditions: any SkyDeviceConditionsProviding
    private let notificationCenter: NotificationCenter
    private let uptime: () -> TimeInterval
    private let logEvent: (SkyAlbumEvent) -> Void
    private var lastOperation: Task<Void, Never>?
    /// 係が覚えた許可の状態（G2 だけが比べるのに使う。ON・復帰・求めた後に書く）
    private var memoryBaseline: SkyLibraryAuthorization?
    /// 止める知らせの番号（本物と同じ）
    private var stopGeneration = 0
    /// 最後に来た止める知らせが中断か（本物と同じく、始めた直後の出し直しに使う）
    private var lastStopIsPause = false
    /// 並べてから走り終えるまで立てる印と、その種類
    private var scanInFlight = false
    private var scanKindInFlight: SkyScanKind?
    /// 背面の知らせの受け取り（本物と同じく、startScan から走り終わりまで）
    private var backgroundObserver: NSObjectProtocol?
    /// 背面で止めたスキャンの種類（S10 だけが使う）
    private var stoppedByBackground: SkyScanKind?
    /// 専用アルバムの出口と時刻の時計（タスク14.4）
    private let exit: PhotosAlbumExit
    private let now: @Sendable () -> Date
    /// 消えたと分かったアルバムの ID（本物と同じ）
    private var missingAlbumID: SkyAlbumID?
    /// 消えた旗（K10 だけが決め方に使う。消えたと分かったら立て、開いてアルバムが読めたときだけ下ろす）
    private var missingFlag = false
    /// ログの行を書く口（タスク14.5）
    private let recordError: (SkyAlbumError, Int) -> Void
    /// まだ送っていない作った ID（本物と同じ・タスク14.5）
    private var unannouncedCreatedAlbumID: SkyAlbumID?
    /// 今は取れない除外の写真（本物と同じ・タスク18.2。K27〜K31 と、K5・K11・K12 だけが変える）
    private var unreachableExclusions: Set<SkyPhotoID> = []
    /// その確定で作ったアルバムの ID（C3 だけが使う。確定のはじめに外す）
    private var createdInThisApply: SkyAlbumID?

    init(flaw: Flaw, parts: SkyAlbumCoordinatorParts) {
        self.flaw = flaw
        permission = parts.permission
        store = parts.store
        scanner = parts.scanner
        reader = parts.reader
        history = parts.history
        scope = parts.scope
        conditions = parts.conditions
        notificationCenter = parts.notificationCenter
        uptime = parts.uptime
        logEvent = parts.logEvent
        exit = parts.exit
        now = parts.now
        recordError = parts.recordError
    }

    /// copiesStreamValuesLate が、流れの値を写す前に待つ長さ（0.1 秒）。
    /// 「途中」の待ち合わせの上限（Script.waitSeconds＝1 秒）よりずっと短くする（待ち合わせのうちに写し終える）
    static let lateCopyNanoseconds: UInt64 = 100_000_000

    /// 壊した係を組む関数
    static func maker(_ flaw: Flaw) -> SkyAlbumCoordinatorFactory {
        { parts in
            FlawedCoordinator(flaw: flaw, parts: parts)
        }
    }

    func reloadState() async {
        await enqueue {
            var stored = await self.readState()
            if self.flaw == .reloadTreatsInitialAsOn, case let .success(value) = stored, value == .initial {
                var enabled = value
                enabled.settings.isEnabled = true
                stored = .success(enabled)
            }
            await self.refresh(stored: stored)
        }
    }

    func setEnabled(_ enabled: Bool) async {
        if !enabled {
            // 本物と同じく、最初の await の前に世代を進める
            requestStop(isPause: false)
        }
        if !enabled, flaw != .keepsScanningOnOff, flaw != .stopsScanOnlyAfterSave {
            await scanner.stop()
        }
        await enqueue {
            await self.applyEnabled(enabled)
        }
    }

    @discardableResult
    func handleBecameActive() -> Task<Void, Never> {
        let recheck = schedule {
            await self.recheckAfterBecomingActive()
        }
        // S10：背面で止めたスキャンを始め直し、確かめ直しと始め直した回の両方を待つ Task を返す
        guard flaw == .restartsAfterBackground, let kind = stoppedByBackground else {
            return recheck
        }
        stoppedByBackground = nil
        let restart = startScan(kind)
        return Task {
            await recheck.value
            await restart.value
        }
    }

    // MARK: スキャン（タスク14.3。壊していない所は本物と同じ流れ）

    @discardableResult
    func startScan(_ kind: SkyScanKind) -> Task<Void, Never> {
        if flaw != .queuesSecondStart {
            guard !scanInFlight else {
                return Task {}
            }
        }
        scanInFlight = true
        scanKindInFlight = kind
        let generation = stopGeneration
        observeBackground()
        if flaw == .bypassesQueue {
            let operation = Task { @MainActor in
                await self.runScan(kind, generation: generation)
            }
            return Task {
                await operation.value
            }
        }
        let operation = schedule {
            await self.runScan(kind, generation: generation)
        }
        if flaw == .returnsQueueTask {
            return operation
        }
        return Task {
            await operation.value
        }
    }

    func pauseScan() async {
        requestStop(isPause: true)
        await scanner.pause()
    }

    @discardableResult
    func handleEnteredBackground() -> Task<Void, Never> {
        if flaw == .ignoresBackground {
            return Task {}
        }
        if flaw == .restartsAfterBackground, scanInFlight {
            stoppedByBackground = scanKindInFlight
        }
        requestStop(isPause: false)
        let scanner = scanner
        return Task {
            await scanner.stop()
        }
    }

    func needsLowPowerNotice(before kind: SkyScanKind) -> Bool {
        let lowPower = flaw == .ignoresLowPowerMode || conditions.isLowPowerMode
        guard lowPower, flaw != .neverNoticesLowPower else {
            return false
        }
        switch kind {
        case .initial, .rescan:
            return true
        case .newPhotos:
            return flaw == .lowPowerNoticeForNewPhotos
        case .diff:
            return false
        }
    }

    private func runScan(_ kind: SkyScanKind, generation: Int) async {
        defer {
            endScanAttempt()
        }
        if await abandonIfStopped(since: generation, atHead: true) {
            return
        }
        let loaded = await readState()
        if await abandonIfStopped(since: generation) {
            return
        }
        var stored: SkyAlbumStoreState
        switch loaded {
        case let .success(value):
            stored = value
        case let .failure(error):
            fail(error)
            return
        }
        let enabledAllowed = stored.settings.isEnabled || flaw == .startsWhileOff
        let kindAllowed = flaw == .ignoresKind || Self.canStart(kind, after: stored)
        let permissionAllowed = permission.currentStatus() == .authorized || flaw == .ignoresPermission
        guard enabledAllowed, permissionAllowed, kindAllowed else {
            await refresh(stored: .success(stored))
            return
        }
        // タスク15.1：判定の版を、初回の印を書く前に読む（本物と同じ。Z1 だけは印を書いた後で読む）
        var classifierVersion: SkyClassifierVersion?
        if flaw != .readsVersionAfterToken {
            classifierVersion = await readClassifierVersion(kind, stored: stored, generation: generation)
            if classifierVersion == nil {
                return
            }
        }
        let writesTokenBeforeLibrary: Bool = switch flaw {
        case .skipsTokenBeforeInitial, .readsTokenAfterLibrary:
            false
        case .rewritesTokenEveryScan:
            true
        default:
            kind == .initial && stored.changeToken == nil
        }
        if writesTokenBeforeLibrary {
            guard await writeToken(&stored, generation: generation) else {
                return
            }
        }
        if flaw == .readsVersionAfterToken {
            // Z1：印を書いた後で読む
            classifierVersion = await readClassifierVersion(kind, stored: stored, generation: generation)
            if classifierVersion == nil {
                return
            }
        }
        let libraryRead = await Self.attempt { try await self.reader.scanTargets(scope: self.scope) }
        if await abandonIfStopped(since: generation) {
            return
        }
        guard case let .success(library) = libraryRead else {
            await refresh(stored: .success(stored))
            return
        }
        if flaw == .readsTokenAfterLibrary, kind == .initial, stored.changeToken == nil {
            guard await writeToken(&stored, generation: generation) else {
                return
            }
        }
        let recordsRead = await Self.attempt { try await self.store.records(.all) }
        if await abandonIfStopped(since: generation) {
            return
        }
        let records: [SkyPhotoRecord]
        switch recordsRead {
        case let .success(value):
            records = value
        case let .failure(error):
            fail((error as? SkyAlbumError) ?? .storeUnreadable)
            return
        }
        let index = Dictionary(records.map { ($0.id, $0) }, uniquingKeysWith: { _, later in later })
        // 上のどちらかで読めている（読めなければ、そこで戻っている）
        guard let version = classifierVersion else {
            return
        }
        let usesRescanRule = (kind == .rescan && flaw != .rescanUsesInitialRule)
            || (kind == .newPhotos && flaw == .newPhotosUseRescanRule)
        let targets: [SkyPhotoID] = if usesRescanRule {
            SkyAlbumRules.rescanTargets(library: library, records: index, version: version)
        } else {
            SkyAlbumRules.scanTargets(library: library, records: index, version: version)
        }

        let startedAt = uptime()
        let stream = await scanner.start(kind: kind, targets: targets)
        if flaw != .ignoresGeneration, flaw != .checksGenerationOnlyAtHead, stopGeneration != generation {
            if lastStopIsPause {
                await scanner.pause()
            } else {
                await scanner.stop()
            }
            for await _ in stream {}
            await refresh(stored: readState())
            return
        }
        sendEvent(.scanStarted(kind: kind, totalCount: targets.count))
        lastScan = nil
        if flaw != .keepsAppliedOnScan {
            // 本物と同じく、スキャンを始めたら確定の結果の覚えも消す（タスク15.7。Z109 は消さない）
            lastApplied = nil
        }
        let first = SkyScanProgress(
            kind: kind, total: targets.count, judged: 0, sky: 0, hold: 0, nonSky: 0, pending: [:], phase: .running
        )
        if flaw != .skipsInitialScanning {
            state = .scanning(first)
        }
        var last: SkyScanProgress?
        for await progress in stream {
            last = progress
            if flaw == .copiesStreamValuesLate {
                // 写す前に待つ（スキャンが次の取り出しへ進んでから写す形を、順番の運に任せず必ず作る）
                try? await Task.sleep(nanoseconds: Self.lateCopyNanoseconds)
            }
            if flaw != .ignoresStreamValues {
                state = .scanning(progress)
            }
        }
        let elapsed = uptime() - startedAt
        var final = last ?? first
        if last == nil {
            final.phase = .stopped(nil)
        }
        if last == nil, flaw == .skipsFinishedOnEmptyStream {
            lastScan = final
        } else {
            finishScan(final, elapsed: elapsed)
        }

        let writesCompleted = kind == .initial && flaw != .neverWritesInitialCompleted
            && (final.phase == .completed || flaw == .writesInitialCompletedWhenStopped)
        guard writesCompleted else {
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
                fail((error as? SkyAlbumError) ?? .saveFailed)
                return
            }
            await refresh(stored: .success(completed))
        case let .failure(error):
            fail(error)
        }
    }

    /// 判定の版を読む（タスク15.1・本物と同じ流れ）。止める知らせが来ていた・組めなかったときは、表示を決めて nil
    ///
    /// 組めなかったとき：本物は、最後の回に止まった理由を残し、sky_album_error とログの行を送り、表示を今に合わせる。
    /// Z2 は表示を storeUnavailable にし（fail が送る）、Z3 は scan_started・scan_finished（stopped）も送る。
    /// Z12 は最後の回を残さず、Z13 は sky_album_error とログの行を送らない
    private func readClassifierVersion(
        _ kind: SkyScanKind, stored: SkyAlbumStoreState, generation: Int
    ) async -> SkyClassifierVersion? {
        let versionRead = await Self.attempt { try await self.scanner.classifierVersion() }
        if await abandonIfStopped(since: generation) {
            return nil
        }
        switch versionRead {
        case let .success(value):
            return value
        case let .failure(error):
            let failure = (error as? SkyAlbumError) ?? .classifierUnavailable
            if flaw != .skipsClassifierFailureLastScan {
                lastScan = SkyScanProgress(
                    kind: kind, total: 0, judged: 0, sky: 0, hold: 0, nonSky: 0, pending: [:], phase: .stopped(failure)
                )
            }
            if flaw == .sendsScanEventsOnClassifierFailure {
                sendEvent(.scanStarted(kind: kind, totalCount: 0))
                sendEvent(
                    .scanFinished(
                        kind: kind, result: .stopped, skyCount: 0, holdCount: 0, nonSkyCount: 0, pendingCount: 0, msPerPhoto: nil
                    )
                )
            }
            if flaw == .classifierFailureAsStoreUnavailable {
                fail(failure)
                return nil
            }
            if flaw != .skipsClassifierFailureError {
                sendError(failure)
            }
            await refresh(stored: .success(stored))
            return nil
        }
    }

    /// 印を読んで書く。続けてよければ true（止める知らせ・許可の不足・保存の失敗のときは、表示を決めて false）
    private func writeToken(_ stored: inout SkyAlbumStoreState, generation: Int) async -> Bool {
        let tokenRead = await Self.attempt { try await self.history.currentToken() }
        if await abandonIfStopped(since: generation) {
            return false
        }
        switch tokenRead {
        case let .success(token):
            var changed = stored
            changed.changeToken = token
            let saved = await Self.attempt { try await self.store.commit(SkyRecordBatch(state: changed)) }
            if await abandonIfStopped(since: generation) {
                return false
            }
            if case let .failure(error) = saved {
                fail((error as? SkyAlbumError) ?? .saveFailed)
                return false
            }
            stored = changed
            return true
        case let .failure(error):
            let lostPermission = if let featureError = error as? SkyAlbumError, case .permissionInsufficient = featureError {
                true
            } else {
                false
            }
            if lostPermission || flaw == .stopsWhenTokenUnreadable {
                await refresh(stored: .success(stored))
                return false
            }
            return true
        }
    }

    private func finishScan(_ final: SkyScanProgress, elapsed: TimeInterval) {
        let result: SkyAlbumScanResult = switch final.phase {
        case .completed:
            .completed
        case .pausedByUser:
            flaw == .reportsStopAsCompleted ? .completed : .paused
        case .stopped, .running, .pausedThermal:
            flaw == .reportsStopAsCompleted ? .completed : .stopped
        }
        let pendingCount = final.pending.values.reduce(0, +)
        let divisor = flaw == .dividesByAllPhotos ? final.judged + pendingCount : final.judged
        let milliseconds = Int((elapsed * 1000).rounded())
        sendEvent(
            .scanFinished(
                kind: final.kind, result: result, skyCount: final.sky, holdCount: final.hold, nonSkyCount: final.nonSky,
                pendingCount: pendingCount,
                msPerPhoto: SkyAlbumMsPerPhoto(elapsedMilliseconds: milliseconds, judgedCount: divisor)
            )
        )
        if case let .stopped(error?) = final.phase, flaw != .neverSendsScanError {
            sendError(error)
        }
        lastScan = flaw == .clearsLastScan ? nil : final
    }

    /// 世代が変わっていたら表示を今に合わせて true（S11 は見ない・S22 は列の頭だけ見る）
    private func abandonIfStopped(since generation: Int, atHead: Bool = false) async -> Bool {
        if flaw == .ignoresGeneration || (flaw == .checksGenerationOnlyAtHead && !atHead) {
            return false
        }
        guard stopGeneration != generation else {
            return false
        }
        await refresh(stored: readState())
        return true
    }

    private func requestStop(isPause: Bool) {
        stopGeneration += 1
        lastStopIsPause = isPause
    }

    /// 本物と同じく storeUnavailable にして送る（S26・C23 は送らない）
    private func fail(_ error: SkyAlbumError, count: Int = 0) {
        state = .storeUnavailable(error)
        if flaw != .skipsStoreFailureError, flaw != .skipsApplyStoreFailureError {
            sendError(error, count: count)
        }
    }

    /// 本物と同じく sky_album_error を送ってログの行を書く（取り消しはどちらもしない。C11・M21 はログの行を書かず、
    /// M22 はどちらもしない。M21・M22 は R・U・X 場面だけに流し、そこで送るのは後半の操作だけ）
    private func sendError(_ error: SkyAlbumError, count: Int = 0) {
        guard flaw != .manageSkipsError, let reason = SkyAlbumErrorReason(error) else {
            return
        }
        sendEvent(.error(reason))
        if flaw != .skipsLogLine, flaw != .manageSkipsLogLine {
            recordError(error, count)
        }
    }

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
            MainActor.assumeIsolated {
                _ = self.handleEnteredBackground()
            }
        }
    }

    private func endScanAttempt() {
        scanInFlight = false
        scanKindInFlight = nil
        if let observer = backgroundObserver {
            notificationCenter.removeObserver(observer)
            backgroundObserver = nil
        }
    }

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

    private static func attempt<T>(_ body: () async throws -> T) async -> Result<T, Error> {
        do {
            return try await .success(body())
        } catch {
            return .failure(error)
        }
    }

    func requestPermissionFromExplanation() async {
        if flaw == .requestBypassesQueue {
            await requestPermissionIfAllowed()
            return
        }
        await enqueue {
            await self.requestPermissionIfAllowed()
        }
    }

    private func recheckAfterBecomingActive() async {
        if flaw != .opensWithoutStore {
            guard await store.storeExists() else {
                state = .off
                return
            }
        }
        let stored: SkyAlbumStoreState
        switch await readState() {
        case let .success(value):
            stored = value
        case let .failure(error):
            if flaw == .writesOverUnreadable {
                var overwritten = SkyAlbumStoreState.initial
                overwritten.lastSeenAuthorization = permission.currentStatus()
                _ = await save(overwritten)
            }
            state = .storeUnavailable(error)
            return
        }
        if stored.settings.isEnabled || flaw == .comparesWhileOff {
            if flaw == .requestsOnBecameActive, permission.currentStatus() == .notDetermined {
                _ = await permission.requestFullAccess()
            }
            let current = permission.currentStatus()
            let previous = flaw == .comparesWithMemory ? memoryBaseline : stored.lastSeenAuthorization
            let changedFromPrevious = (previous != nil && previous != current)
                || (flaw == .logsWithoutBaseline && previous == nil)
            if stored.lastSeenAuthorization != current {
                var changed = stored
                changed.lastSeenAuthorization = current
                let saved: Bool = if flaw == .skipsBaselineOnBecameActive {
                    // 書かずに、送るかだけを本物と同じ条件で決める
                    true
                } else {
                    await save(changed)
                }
                if !saved, flaw == .unavailableOnBaselineSaveFailure {
                    state = .storeUnavailable(.saveFailed)
                    return
                }
                if saved || flaw == .logsOnBaselineSaveFailure, changedFromPrevious {
                    sendEvent(.permissionResult(status: current, requested: false))
                }
            } else if flaw == .logsWithoutChange, previous != nil {
                sendEvent(.permissionResult(status: current, requested: false))
            }
            memoryBaseline = current
        }
        if flaw == .keepsStateOnBecameActive {
            return
        }
        await refresh(stored: .success(stored))
    }

    private func requestPermissionIfAllowed() async {
        let stored: SkyAlbumStoreState
        switch await readState() {
        case let .success(value):
            stored = value
        case let .failure(error):
            if flaw == .requestsWhenUnreadable, permission.currentStatus() == .notDetermined {
                _ = await permission.requestFullAccess()
            }
            state = .storeUnavailable(error)
            return
        }
        let allowed = stored.settings.isEnabled && permission.currentStatus() == .notDetermined
        guard allowed || flaw == .requestsRegardless else {
            await refresh(stored: .success(stored))
            return
        }
        let result: SkyLibraryAuthorization = if flaw == .neverRequests {
            permission.currentStatus()
        } else {
            await permission.requestFullAccess()
        }
        var changed = stored
        changed.lastSeenAuthorization = result
        if changed == stored || flaw == .skipsBaselineAfterRequest {
            sendEvent(.permissionResult(status: result, requested: true))
        } else if await save(changed) {
            sendEvent(.permissionResult(status: result, requested: true))
        }
        memoryBaseline = result
        await refresh(stored: .success(stored))
    }

    private func save(_ changed: SkyAlbumStoreState) async -> Bool {
        do {
            try await store.commit(SkyRecordBatch(state: changed))
            return true
        } catch {
            return false
        }
    }

    /// 計測を送る（壊した作り 13 は、どの計測も送らない）
    private func sendEvent(_ event: SkyAlbumEvent) {
        if flaw != .neverLogs {
            logEvent(event)
        }
    }

    private func applyEnabled(_ enabled: Bool) async {
        let stored: SkyAlbumStoreState
        switch await readState() {
        case let .success(value):
            stored = value
        case let .failure(error):
            // 本物と同じく送る（タスク14.5。C10 は 14.1 の作りのまま送らない）
            if flaw == .skipsEnabledFailureError {
                state = .storeUnavailable(error)
            } else {
                fail(error)
            }
            return
        }
        guard stored.settings.isEnabled != enabled || flaw == .savesSameValue else {
            await refresh(stored: .success(stored))
            return
        }
        var changed = stored
        if (flaw == .writesInitialOnOff && !enabled) || (flaw == .writesInitialOnEnable && enabled) {
            changed = .initial
        }
        changed.settings.isEnabled = enabled
        if enabled {
            memoryBaseline = permission.currentStatus()
            if flaw != .skipsBaselineOnEnable {
                changed.lastSeenAuthorization = permission.currentStatus()
            }
        }
        do {
            try await store.commit(SkyRecordBatch(state: changed))
        } catch {
            if flaw == .logsOnSaveFailure {
                logEvent(.enabledChanged(enabled: enabled))
            }
            let failure = (error as? SkyAlbumError) ?? .saveFailed
            if flaw == .skipsEnabledFailureError {
                state = .storeUnavailable(failure)
            } else {
                fail(failure)
            }
            return
        }
        if flaw == .stopsScanOnlyAfterSave, !enabled {
            await scanner.stop()
        }
        if flaw == .erasesOnOff, !enabled {
            try? await store.eraseAll()
        }
        if flaw == .requestsPermissionOnEnable, enabled, permission.currentStatus() != .authorized {
            _ = await permission.requestFullAccess()
        }
        if !enabled, flaw != .keepsLastScanOnOff {
            // 本物と同じく、OFF を保存できたら最後の回を消す（タスク14.3。S27 は消さない）
            lastScan = nil
        }
        if !enabled, flaw != .keepsAppliedOnDisable {
            // 本物と同じく、OFF を保存できたら確定の結果の覚えも消す（タスク15.7。Z110 は消さない）
            lastApplied = nil
        }
        sendEvent(.enabledChanged(enabled: enabled))
        if flaw == .keepsStateAfterSave {
            return
        }
        await refresh(stored: .success(changed))
    }

    // MARK: 画面を開いたときと作り直し（タスク14.4。壊していない所は本物と同じ流れ）

    @discardableResult
    func refreshOnOpen() -> Task<Void, Never> {
        if flaw == .openBypassesQueue {
            return Task { @MainActor in
                await self.compareOnOpen()
            }
        }
        return schedule {
            await self.compareOnOpen()
        }
    }

    func recreateAlbum() async -> SkyAlbumError? {
        let failure = await enqueueReturning {
            await self.recreateInQueue()
        }
        return flaw == .returnsNilOnRecreateFailure ? nil : failure
    }

    private func compareOnOpen() async {
        // 本物と同じく、置き場が無ければ開かずに off（タスク15.1 の問7。Z23 だけが置き場が無くても開く）
        if flaw != .opensStoreOnOpen {
            guard await store.storeExists() else {
                state = .off
                return
            }
        }
        let stored: SkyAlbumStoreState
        switch await readState() {
        case let .success(value):
            stored = value
        case let .failure(error):
            state = .storeUnavailable(error)
            return
        }
        let enabled = stored.settings.isEnabled || flaw == .opensWhileOff
        let authorized = permission.currentStatus() == .authorized || flaw == .opensWithoutPermission
        let scanned = stored.initialScanCompleted || flaw == .opensBeforeInitialScan
        guard enabled, authorized, scanned else {
            await refresh(stored: .success(stored))
            return
        }
        guard stored.albumID != nil || flaw == .preparesWithoutAlbumID else {
            // 本物と同じく、比べずに除外だけを読む（K29 は読まない）
            if flaw != .skipsUnreachableWithoutAlbumID {
                await rememberUnreachableExclusions()
            }
            await refresh(stored: .success(stored))
            return
        }
        let recordedID = stored.albumID
        let snapshot: SkyAlbumSnapshot
        switch await exit.prepare() {
        case let .ready(found) where found.id == recordedID:
            if flaw == .emptyAlbumAsMissing, found.memberIDs.isEmpty {
                await markMissing(recordedID, stored: stored)
                return
            }
            snapshot = found
        case .missing:
            if flaw == .comparesWhenMissing, let recordedID {
                // 覚えず、名前も変えずに、空の中身のアルバムとして比べる
                await compare(SkyAlbumSnapshot(id: recordedID, title: "", memberIDs: []), stored: stored)
                return
            }
            await markMissing(recordedID, stored: stored)
            return
        case let .unavailable(error):
            if case .permissionInsufficient = error {
                if flaw == .permissionAsMissing {
                    missingAlbumID = recordedID
                    missingFlag = true
                    albumTitle = nil
                }
                await refresh(stored: .success(stored))
            } else {
                state = .storeUnavailable(error)
            }
            return
        case .ready, .needsCreation, .conflict:
            await refresh(stored: .success(stored))
            return
        }
        missingAlbumID = nil
        missingFlag = false
        if flaw != .skipsAlbumTitle {
            albumTitle = snapshot.title
        }
        await compare(snapshot, stored: stored)
    }

    /// 消えたと分かったとき（本物：覚えて名前を消し、表示を今に合わせる。K9・K20 だけが変える）
    private func markMissing(_ recordedID: SkyAlbumID?, stored: SkyAlbumStoreState) async {
        albumTitle = nil
        if flaw != .keepsAppliedOnOpenMissing {
            // 本物と同じく、確定の結果の覚えも消す（タスク15.8。Z133 は消さない。K9 の早い戻りより前に置く＝K の作りは覚えを変えない）
            lastApplied = nil
        }
        // 本物と同じく、比べずに除外だけを読む（K28 は読まない。K9 の早い戻りより前に置く＝K9 は件数を変えない）
        if flaw != .skipsUnreachableWhenMissing {
            await rememberUnreachableExclusions()
        }
        if flaw == .forgetsMissing {
            // 覚えずに、この場だけ albumMissing を出す
            do {
                state = try await .albumMissing(store.counts(omitting: unreachableExclusions))
            } catch {
                state = .storeUnavailable((error as? SkyAlbumError) ?? .storeUnreadable)
            }
            return
        }
        missingAlbumID = recordedID
        missingFlag = true
        if flaw == .recreatesOnMissing {
            // 利用者の操作なしに作り直す（失敗は捨てる）
            if let snapshot = try? await exit.recreate() {
                if snapshot.id == missingAlbumID {
                    missingAlbumID = nil
                }
                albumTitle = snapshot.title
            }
            await refresh(stored: readState())
            return
        }
        await refresh(stored: .success(stored))
    }

    /// 本物と同じ、比べない回に除外だけを読んで、取れない除外を覚える（読めなければ前の覚えのまま・タスク18.2）
    private func rememberUnreachableExclusions() async {
        do {
            let excluded = try await Set(store.records(.all).filter { $0.membership == .excluded }.map(\.id))
            guard !excluded.isEmpty else {
                unreachableExclusions = []
                return
            }
            unreachableExclusions = try await excluded.subtracting(reader.existingIDs(among: excluded))
        } catch {
            // 読めなければ前の覚えのまま
        }
    }

    private func compare(_ snapshot: SkyAlbumSnapshot, stored: SkyAlbumStoreState) async {
        let records: [SkyPhotoRecord]
        do {
            records = try await store.records(.all)
        } catch {
            state = .storeUnavailable((error as? SkyAlbumError) ?? .storeUnreadable)
            return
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
        guard !added.union(excluded).isEmpty else {
            unreachableExclusions = []
            await refresh(stored: .success(stored))
            return
        }
        let watched: Set<SkyPhotoID> = switch flaw {
        case .readsExistingForAddedOnly:
            added
        case .readsExistingForExcludedOnly:
            excluded
        default:
            added.union(excluded)
        }
        let existing: Set<SkyPhotoID>
        do {
            existing = try await reader.existingIDs(among: watched)
        } catch {
            guard flaw == .comparesWithEmptyOnReadFailure else {
                // 本物は、取れない除外の覚えを前のまま残す（K30 は空にする）
                if flaw == .forgetsUnreachableOnReadFailure {
                    unreachableExclusions = []
                }
                await refresh(stored: .success(stored))
                return
            }
            existing = []
        }
        let result = SkyAlbumRules.reconcile(added: added, album: .present(snapshot), existing: existing)
        // 取れない除外（本物：今もある写真にも、読んだアルバムにも無い除外。記録に残し、件数にだけ出さない・タスク18.2）
        var unreachable = excluded.subtracting(existing)
        if flaw != .hidesExclusionsInAlbum {
            unreachable.subtract(snapshot.memberIDs)
        }
        unreachableExclusions = flaw == .keepsUnreachableForever ? unreachableExclusions.union(unreachable) : unreachable
        let vanishedAdded: Set<SkyPhotoID> = flaw == .keepsVanishedAdded ? [] : result.vanished
        // K4：取れない除外も取り除く（タスク18.2 の前の作り）
        let removals = flaw == .removesVanishedExclusions ? vanishedAdded.union(unreachable) : vanishedAdded
        let date = now()
        let upserts: [SkyPhotoRecord] = records.compactMap { record in
            var changed = record
            if result.newlyExcluded.contains(record.id) {
                changed.membership = .excluded
            } else {
                // 本物と同じく、また取れた除外の時刻だけを外す（K32 は外さない。K33 は取れない除外の時刻も外す）
                guard flaw != .keepsDeletionTime, record.membership == .excluded, record.deletionNoticedAt != nil,
                      !unreachable.contains(record.id) || flaw == .clearsTimeOfUnreachable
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
                if flaw == .savesInTwoCommits {
                    if !upserts.isEmpty {
                        try await store.commit(SkyRecordBatch(upserts: upserts))
                    }
                    if !removals.isEmpty {
                        try await store.commit(SkyRecordBatch(removals: removals))
                    }
                } else {
                    try await store.commit(SkyRecordBatch(upserts: upserts, removals: removals))
                }
            } catch {
                if flaw == .logsRemovedOnSaveFailure, !result.newlyExcluded.isEmpty {
                    sendEvent(.removed(count: result.newlyExcluded.count, source: .photosApp))
                }
                fail((error as? SkyAlbumError) ?? .saveFailed)
                return
            }
            let count = flaw == .countsRemovalsAsRemoved
                ? result.newlyExcluded.count + removals.count
                : result.newlyExcluded.count
            if count > 0 {
                sendEvent(.removed(count: count, source: .photosApp))
            }
            // 本物と同じく、追加済みが減ったら確定の結果の覚えも消す（Z153 は消さない。Z194 は時刻を外しただけの回も消す。
            // K の作りで変わる vanishedAdded でなく、規則の結果を見る＝K の作りは覚えを変えない）
            let shrank = !result.newlyExcluded.isEmpty || !result.vanished.isEmpty
            if shrank ? flaw != .keepsAppliedOnCompare : flaw == .clearsAppliedOnTimeCleared {
                lastApplied = nil
            }
        }
        // Z154：取れない除外があれば、書かない回でも結果の覚えを消す
        if flaw == .clearsAppliedOnVanishedExclusions, !unreachable.isEmpty {
            lastApplied = nil
        }
        await refresh(stored: .success(stored))
    }

    private func recreateInQueue() async -> SkyAlbumError? {
        let stored: SkyAlbumStoreState
        switch await readState() {
        case let .success(value):
            stored = value
        case let .failure(error):
            recreateFail(error)
            return error
        }
        guard stored.settings.isEnabled || flaw == .recreatesWhileOff else {
            await refresh(stored: .success(stored))
            return nil
        }
        let authorization = permission.currentStatus()
        if flaw != .recreatesWithoutPermission, authorization != .authorized {
            await refresh(stored: .success(stored))
            return .permissionInsufficient(authorization)
        }
        do {
            let snapshot = try await exit.recreate()
            // 本物と同じく、覚えた ID のアルバムが返ったときだけ ID の覚えを外す（K10 の旗は作り直しでは下ろさない）
            if snapshot.id == missingAlbumID {
                missingAlbumID = nil
            }
            // 本物と同じく、記録と違う ID が返ったら覚える（タスク14.5。C2 は覚えない）
            if snapshot.id != stored.albumID, flaw != .skipsCreatedMemoryOnRecreate {
                unannouncedCreatedAlbumID = snapshot.id
            }
            // 本物と同じく、作ったら確定の結果の覚えも消す（タスク15.8。Z135 は消さない。C2 の作りとは分けて置く＝C2 は覚えを変えない）
            if snapshot.id != stored.albumID, flaw != .keepsAppliedOnRecreate {
                lastApplied = nil
            }
            if flaw != .skipsAlbumTitle {
                albumTitle = snapshot.title
            }
            await refresh(stored: readState())
            return nil
        } catch {
            let failure = (error as? SkyAlbumError) ?? .cancelled
            switch failure {
            case .albumMissing:
                await refresh(stored: .success(stored))
                if flaw == .sendsErrorOnRecreateSignal {
                    sendError(failure)
                }
            case .permissionInsufficient:
                await refresh(stored: .success(stored))
                if flaw != .skipsRecreatePermissionError {
                    sendError(failure)
                }
            case .createFailed:
                await refresh(stored: .success(stored))
                if flaw != .skipsRecreateFailureError {
                    sendError(failure)
                }
            case .cancelled:
                await refresh(stored: .success(stored))
            default:
                recreateFail(failure)
            }
            return failure
        }
    }

    /// 作り直しの記録の失敗（本物：storeUnavailable にして sky_album_error を送る。K17 は送らない）
    private func recreateFail(_ error: SkyAlbumError) {
        state = .storeUnavailable(error)
        if flaw != .skipsRecreateFailureError {
            sendError(error)
        }
    }

    // MARK: 追加の確定（タスク14.5。壊していない所は本物と同じ流れ）

    func apply(_ choices: [SkyPhotoID: SkyReviewChoice], albumChoice: SkyAlbumChoice?) async -> SkyApplyOutcome {
        // 本物と同じく、スキャン中は列に並べずにすぐ返す（C9 は並べる）
        if flaw != .queuesApplyDuringScan {
            guard !scanInFlight else {
                return .notApplied(nil)
            }
        }
        let outcome = await enqueueReturning {
            await self.applyInQueue(choices, albumChoice: albumChoice)
        }
        if flaw == .returnsNilOnApplyFailure, case .notApplied(.some) = outcome {
            return .notApplied(nil)
        }
        return outcome
    }

    /// 本物と同じ、渡す専用アルバムの決め方の結果
    private enum AlbumDecision {
        case ready(SkyAlbumSnapshot)
        case stop(SkyApplyOutcome)
    }

    private func applyInQueue(_ choices: [SkyPhotoID: SkyReviewChoice], albumChoice: SkyAlbumChoice?) async -> SkyApplyOutcome {
        createdInThisApply = nil
        // 本物と同じく、前の確定の結果の覚えを消す（Z108 は消さない）
        if flaw != .keepsAppliedOnApply {
            lastApplied = nil
        }
        let stored: SkyAlbumStoreState
        switch await readState() {
        case let .success(value):
            stored = value
        case let .failure(error):
            fail(error)
            return .notApplied(error)
        }
        // C20：OFF・許可を見る前に、スキャンの範囲と記録を読んで選択を書く（本物の手順 3・4 の塊ごと門の前へ動かした形）
        var merged: [SkyPhotoRecord] = []
        if flaw == .savesSelectionBeforeGate {
            switch await readAndSaveChoices(choices) {
            case let .merged(value):
                merged = value
            case let .stop(outcome):
                return outcome
            }
        }
        guard stored.settings.isEnabled else {
            await refresh(stored: .success(stored))
            return .notApplied(nil)
        }
        let authorization = permission.currentStatus()
        guard authorization == .authorized else {
            await refresh(stored: .success(stored))
            return .notApplied(.permissionInsufficient(authorization))
        }
        if flaw != .savesSelectionBeforeGate {
            switch await readAndSaveChoices(choices) {
            case let .merged(value):
                merged = value
            case let .stop(outcome):
                return outcome
            }
        }
        let plan = SkyAlbumRules.applyPlan(merged)
        let holds = SkyAlbumRules.reviewList(merged).hold
        let adoptedHoldCount = holds.filter { $0.reviewChoice == .adopted }.count
        let excludedCount = flaw == .excludedCountSkipsHold
            ? plan.toExclude.count
            : plan.toExclude.count + (holds.count - adoptedHoldCount)
        guard !plan.toAdd.isEmpty || !plan.toExclude.isEmpty else {
            await refresh(stored: .success(stored))
            return .notApplied(nil)
        }
        guard !plan.toAdd.isEmpty else {
            if flaw == .preparesForExclusionsOnly {
                _ = await exit.prepare()
            }
            let result = await exit.deliver(plan)
            rememberApplied(result, attempted: 0)
            if let failure = result.failure {
                await reportApplyFailure(failure, count: 0, deliveringTo: nil)
            } else {
                if flaw == .appliesForExclusionsOnly {
                    sendEvent(
                        .applied(addedCount: 0, excludedCount: excludedCount, adoptedHoldCount: adoptedHoldCount, album: .reused)
                    )
                }
                await refresh(stored: readState())
            }
            return .applied(result, attempted: attempted(plan, result))
        }
        let snapshot: SkyAlbumSnapshot
        switch await decideAlbum(stored: stored, choice: albumChoice, count: plan.toAdd.count) {
        case let .ready(value):
            snapshot = value
        case let .stop(outcome):
            return outcome
        }
        let created = snapshot.id == unannouncedCreatedAlbumID || snapshot.id == createdInThisApply
        let action: SkyAlbumAction = created ? .created : .reused
        let result = await exit.deliver(plan)
        rememberApplied(result, attempted: plan.toAdd.count)
        let addedCount = flaw == .countsAlreadyPresent
            ? result.delivered.count + result.alreadyPresent.count
            : result.delivered.count
        guard let failure = result.failure else {
            sendEvent(.applied(addedCount: addedCount, excludedCount: excludedCount, adoptedHoldCount: adoptedHoldCount, album: action))
            if action == .created {
                unannouncedCreatedAlbumID = nil
            }
            await refresh(stored: readState())
            return .applied(result, attempted: attempted(plan, result))
        }
        if flaw == .appliesOnFailure {
            sendEvent(.applied(addedCount: addedCount, excludedCount: excludedCount, adoptedHoldCount: adoptedHoldCount, album: action))
        }
        let notAdded = plan.toAdd.filter { !result.delivered.contains($0) && !result.alreadyPresent.contains($0) }.count
        await reportApplyFailure(failure, count: notAdded, deliveringTo: snapshot.id)
        return .applied(result, attempted: attempted(plan, result))
    }

    /// 本物と同じく、渡した確定の結果を分け方が成功のときだけ覚える（Z105 は覚えない。Z106・Z107 は分け方を使わない）
    private func rememberApplied(_ result: SkyDeliveryResult, attempted: Int) {
        switch flaw {
        case .forgetsApplied:
            return
        case .remembersDeliveredOnFailure:
            // 失敗の回も、加わった＋もう入っていたを覚える
            lastApplied = result.delivered.count + result.alreadyPresent.count
        case .remembersOnlyWithoutFailure:
            // 失敗の無い回だけ覚える
            if result.failure == nil {
                lastApplied = result.delivered.count + result.alreadyPresent.count
            }
        default:
            if case let .added(inAlbum) = SkyApplyVerdict.of(result, attempted: attempted) {
                lastApplied = inAlbum
            }
        }
    }

    /// 返り値の attempted（本物と同じく計画の加える写真の数。Z99 だけが「加わった＋もう入っていた」にする）
    private func attempted(_ plan: SkyApplyPlan, _ result: SkyDeliveryResult) -> Int {
        flaw == .attemptedCountsDelivered ? result.delivered.count + result.alreadyPresent.count : plan.toAdd.count
    }

    /// 本物の手順 3・4 の結果（重ねた記録か、そこで止まった確定の結果）
    private enum ChoiceStep {
        case merged([SkyPhotoRecord])
        case stop(SkyApplyOutcome)
    }

    /// スキャンの範囲の並びと記録を読み、記録をその並びで引き直し、選択を候補に重ねて書く（本物の手順 3・4 を 1 つにしたもの。
    /// 止まったときの写しも本物と同じ。C6・C15・Z97・Z98・Z100 だけが変える）
    private func readAndSaveChoices(_ choices: [SkyPhotoID: SkyReviewChoice]) async -> ChoiceStep {
        let library: [SkyPhotoID]
        do {
            library = try await reader.scanTargets(scope: scope)
        } catch {
            let failure = (error as? SkyAlbumError) ?? .loadFailed(.other)
            if flaw == .applySkipsTargetsFailureError {
                // Z100：候補の読みと同じく、表示を今に合わせるだけで送らない
                await refresh(stored: readState())
            } else {
                await reportApplyFailure(failure, count: 0, deliveringTo: nil)
            }
            return .stop(.notApplied(failure))
        }
        let allRecords: [SkyPhotoRecord]
        do {
            allRecords = try await store.records(.all)
        } catch {
            let failure = (error as? SkyAlbumError) ?? .storeUnreadable
            fail(failure)
            return .stop(.notApplied(failure))
        }
        let records: [SkyPhotoRecord]
        switch flaw {
        case .applyKeepsAllRecords:
            // Z97：絞らない（記録の全部・写真の ID の順のまま）
            records = allRecords
        case .applyKeepsRecordOrder:
            // Z98：ライブラリに無い記録は落とすが、並べ直さない
            let inLibrary = Set(library)
            records = allRecords.filter { inLibrary.contains($0.id) }
        default:
            // 本物と同じく、スキャンの範囲の並び（新しい順）で引き直す（ライブラリに無い記録は落ちる）
            let index = Dictionary(allRecords.map { ($0.id, $0) }, uniquingKeysWith: { _, later in later })
            records = library.compactMap { index[$0] }
        }
        let review = SkyAlbumRules.reviewList(records)
        let candidates = Set((review.sky + review.hold).map(\.id))
        let writesAll = flaw == .writesNonCandidateChoices
        let date = now()
        var changed: [SkyPhotoRecord] = []
        let merged = records.map { record -> SkyPhotoRecord in
            guard candidates.contains(record.id) || writesAll, let choice = choices[record.id], choice != record.reviewChoice else {
                return record
            }
            var updated = record
            updated.reviewChoice = choice
            updated.updatedAt = date
            changed.append(updated)
            return updated
        }
        guard !changed.isEmpty, flaw != .skipsSelectionSave else {
            return .merged(merged)
        }
        do {
            try await store.commit(SkyRecordBatch(upserts: changed))
            return .merged(merged)
        } catch {
            let failure = (error as? SkyAlbumError) ?? .saveFailed
            fail(failure)
            return .stop(.notApplied(failure))
        }
    }

    private func decideAlbum(stored: SkyAlbumStoreState, choice: SkyAlbumChoice?, count: Int) async -> AlbumDecision {
        switch await exit.prepare() {
        case let .ready(found):
            guard found.id == stored.albumID else {
                await refresh(stored: .success(stored))
                return .stop(.notApplied(nil))
            }
            missingAlbumID = nil
            if flaw != .skipsTitleOnApply {
                albumTitle = found.title
            }
            return .ready(found)
        case .needsCreation:
            return await resolveAlbum(.createNew, stored: stored, count: count)
        case let .conflict(summaries):
            switch choice {
            case nil:
                if flaw == .createsWithoutChoice {
                    return await resolveAlbum(.createNew, stored: stored, count: count)
                }
                await refresh(stored: .success(stored))
                return .stop(.needsAlbumChoice(summaries))
            case let .use(id):
                guard summaries.contains(where: { $0.id == id }) || flaw == .usesUnlistedAlbum else {
                    await refresh(stored: .success(stored))
                    return .stop(.needsAlbumChoice(summaries))
                }
                return await resolveAlbum(.use(id), stored: stored, count: count)
            case .createNew:
                return await resolveAlbum(.createNew, stored: stored, count: count)
            }
        case .missing:
            if flaw != .forgetsMissingOnPrepare {
                missingAlbumID = stored.albumID
            }
            albumTitle = nil
            await refresh(stored: .success(stored))
            if flaw != .skipsMissingError {
                sendError(.albumMissing, count: count)
            }
            return .stop(.notApplied(.albumMissing))
        case let .unavailable(error):
            await reportApplyFailure(error, count: count, deliveringTo: nil)
            return .stop(.notApplied(error))
        }
    }

    private func resolveAlbum(_ choice: SkyAlbumChoice, stored: SkyAlbumStoreState, count: Int) async -> AlbumDecision {
        do {
            let snapshot = try await exit.resolve(choice)
            if choice == .createNew {
                if flaw == .skipsCreatedMemoryOnApply {
                    createdInThisApply = snapshot.id
                } else {
                    unannouncedCreatedAlbumID = snapshot.id
                }
            }
            missingAlbumID = nil
            if flaw != .skipsTitleOnApply {
                albumTitle = snapshot.title
            }
            return .ready(snapshot)
        } catch {
            let failure = (error as? SkyAlbumError) ?? .cancelled
            if failure == .albumMissing {
                await refresh(stored: .success(stored))
                if flaw == .sendsErrorOnChosenAlbumMissing {
                    sendError(failure, count: count)
                }
            } else {
                await reportApplyFailure(failure, count: count, deliveringTo: nil)
            }
            return .stop(.notApplied(failure))
        }
    }

    private func reportApplyFailure(_ failure: SkyAlbumError, count: Int, deliveringTo albumID: SkyAlbumID?) async {
        switch failure {
        case .storeUnreadable, .saveFailed, .storageFull:
            fail(failure, count: count)
        case .albumMissing:
            if let albumID {
                if flaw != .forgetsMissingOnDeliver {
                    missingAlbumID = albumID
                }
                albumTitle = nil
                if flaw != .keepsAppliedOnDeliverMissing {
                    // 本物と同じく、確定の結果の覚えも消す（タスク15.8。Z134 は消さない）
                    lastApplied = nil
                }
            }
            await refresh(stored: readState())
            sendError(failure, count: count)
        case .permissionInsufficient, .historyUnavailable, .addFailed, .loadFailed, .createFailed, .removeFailed,
             .classifierUnavailable:
            if flaw == .libraryFailureAsStoreFailure {
                fail(failure, count: count)
                return
            }
            await refresh(stored: readState())
            if flaw != .skipsLibraryFailureError {
                sendError(failure, count: count)
            }
        case .cancelled:
            await refresh(stored: readState())
        }
    }

    // MARK: 外す・除外の取り消し・記録の消去（タスク14.5 の後半。壊していない所は本物と同じ流れ）

    func removeFromAlbum(_ id: SkyPhotoID) async -> SkyAlbumError? {
        // 本物と同じく、スキャン中は列に並べずにすぐ返す（M10 は並べる）
        if flaw != .queuesManageDuringScan {
            guard !scanInFlight else {
                return nil
            }
        }
        let result = await enqueueReturning {
            await self.removeInQueue(id)
        }
        return flaw == .manageReturnsNil ? nil : result
    }

    func restoreExclusion(_ id: SkyPhotoID) async -> SkyAlbumError? {
        if flaw != .queuesManageDuringScan {
            guard !scanInFlight else {
                return nil
            }
        }
        let result = await enqueueReturning {
            await self.restoreInQueue(id)
        }
        return flaw == .manageReturnsNil ? nil : result
    }

    func eraseRecords() async -> SkyAlbumError? {
        // 本物と同じく、列に並ぶ前に世代を進めてスキャンを止める（M12 は止めない）
        if flaw != .eraseKeepsScanning {
            requestStop(isPause: false)
            await scanner.stop()
        }
        let result = await enqueueReturning {
            await self.eraseInQueue()
        }
        return flaw == .manageReturnsNil ? nil : result
    }

    /// 本物と同じ、外す本体（M2〜M5・M11・Z151・Z152 だけが変える）
    private func removeInQueue(_ id: SkyPhotoID) async -> SkyAlbumError? {
        let stored: SkyAlbumStoreState
        switch await readState() {
        case let .success(value):
            stored = value
        case let .failure(error):
            fail(error)
            return error
        }
        if flaw != .removesWhileOff {
            guard stored.settings.isEnabled else {
                await refresh(stored: .success(stored))
                return nil
            }
        }
        if flaw != .removesWithoutPermission {
            let authorization = permission.currentStatus()
            guard authorization == .authorized else {
                await refresh(stored: .success(stored))
                return .permissionInsufficient(authorization)
            }
        }
        let count = flaw == .manageLogCountZero ? 0 : 1
        if flaw == .clearsAppliedBeforeRemove {
            // Z152：外せたかを見ずに消す
            lastApplied = nil
        }
        do {
            guard try await exit.removeFromAlbum(id) else {
                await refresh(stored: .success(stored))
                return nil
            }
            if flaw != .skipsRemovedEvent {
                sendEvent(.removed(count: 1, source: .inApp))
            }
            if flaw != .keepsAppliedOnRemove {
                // 本物と同じく、外せたら確定の結果の覚えも消す（Z151 は消さない）
                lastApplied = nil
            }
            await refresh(stored: readState())
            return nil
        } catch {
            let failure = (error as? SkyAlbumError) ?? .cancelled
            // M3：写真ライブラリの側の失敗も、記録の失敗と同じく storeUnavailable にする
            if flaw == .removeLibraryFailureAsStoreFailure {
                switch failure {
                case .permissionInsufficient, .historyUnavailable, .addFailed, .loadFailed, .createFailed, .removeFailed,
                     .classifierUnavailable:
                    fail(failure, count: count)
                    return failure
                case .albumMissing, .storeUnreadable, .saveFailed, .storageFull, .cancelled:
                    break
                }
            }
            // M2：消えたときに覚える ID を渡さない
            let albumID = flaw == .forgetsMissingOnRemove ? nil : stored.albumID
            await reportApplyFailure(failure, count: count, deliveringTo: albumID)
            return failure
        }
    }

    /// 本物と同じ、取り消しの本体（M6〜M9・M11 だけが変える）
    private func restoreInQueue(_ id: SkyPhotoID) async -> SkyAlbumError? {
        let stored: SkyAlbumStoreState
        switch await readState() {
        case let .success(value):
            stored = value
        case let .failure(error):
            fail(error)
            return error
        }
        if flaw != .restoresWhileOff {
            guard stored.settings.isEnabled else {
                await refresh(stored: .success(stored))
                return nil
            }
        }
        if flaw == .restoreChecksPermission {
            let authorization = permission.currentStatus()
            guard authorization == .authorized else {
                await refresh(stored: .success(stored))
                return .permissionInsufficient(authorization)
            }
        }
        let count = flaw == .manageLogCountZero ? 0 : 1
        let record: SkyPhotoRecord?
        do {
            record = try await store.records(.ids([id])).first
        } catch {
            let failure = (error as? SkyAlbumError) ?? .storeUnreadable
            fail(failure, count: count)
            return failure
        }
        guard let record, record.membership == .excluded || flaw == .restoresNonExcluded else {
            await refresh(stored: .success(stored))
            return nil
        }
        // M7：除外でなくても、関係なし・未決・今の時刻にする（本物の規則は除外でなければ何も変えない）
        var restored = SkyAlbumRules.restore(record, at: now())
        if flaw == .restoresNonExcluded {
            restored.membership = .none
            restored.reviewChoice = .undecided
            restored.updatedAt = now()
        }
        if flaw != .skipsRestoreSave {
            do {
                try await store.commit(SkyRecordBatch(upserts: [restored]))
            } catch {
                let failure = (error as? SkyAlbumError) ?? .saveFailed
                fail(failure, count: count)
                return failure
            }
        }
        await refresh(stored: .success(stored))
        return nil
    }

    /// 本物と同じ、消去の本体（M13〜M19・M23 だけが変える）
    private func eraseInQueue() async -> SkyAlbumError? {
        guard await store.storeExists() else {
            forgetAfterErase()
            return nil
        }
        var unreadable = false
        switch await readState() {
        case let .success(stored):
            // M18：OFF なら消さない
            if flaw == .eraseSkipsWhileOff, !stored.settings.isEnabled {
                await refresh(stored: .success(stored))
                return nil
            }
            // M15：件数を読まない
            if flaw != .eraseSkipsCountsCheck {
                do {
                    _ = try await store.counts(omitting: [])
                } catch {
                    unreadable = ((error as? SkyAlbumError) ?? .storeUnreadable) == .storeUnreadable
                }
            }
        case let .failure(error):
            unreadable = error == .storeUnreadable
        }
        do {
            try await store.eraseAll()
        } catch {
            let failure = (error as? SkyAlbumError) ?? .saveFailed
            if flaw == .eraseFailureForgetsMemory {
                // M23：消せなかったのに覚えを消す（表示は下の本物と同じく storeUnavailable にする）
                lastScan = nil
                albumTitle = nil
                missingAlbumID = nil
                unannouncedCreatedAlbumID = nil
            }
            if flaw == .eraseFailureKeepsState {
                // M19：表示を変えずに送るだけ
                sendError(failure)
            } else {
                fail(failure)
            }
            return failure
        }
        forgetAfterErase()
        if flaw == .eraseRereadsState {
            // M16：読み直して表示を決める（読むと置き場ができる）
            await refresh(stored: readState())
        }
        if flaw == .eraseLogsEnabledChanged {
            sendEvent(.enabledChanged(enabled: false))
        }
        if unreadable, flaw != .eraseSkipsUnreadableError {
            sendError(.storeUnreadable)
        }
        return nil
    }

    /// 本物と同じく、覚えを全部消して off にする（M13 は覚えを消さない）
    private func forgetAfterErase() {
        if flaw != .eraseKeepsMemory {
            lastScan = nil
            albumTitle = nil
            missingAlbumID = nil
            unannouncedCreatedAlbumID = nil
            unreachableExclusions = []
        }
        if flaw != .keepsAppliedOnErase {
            // 本物と同じく、確定の結果の覚えも消す（タスク15.7。Z111 は消さない）
            lastApplied = nil
        }
        state = .off
    }

    // MARK: 候補の確認（タスク15.6。壊していない所は本物と同じ流れ）

    func reviewCandidates() async -> SkyReviewReadOutcome {
        // 本物と同じく、スキャン中は列に並べずにすぐ返す（Z68 は並べる）
        if flaw != .queuesReviewDuringScan {
            guard !scanInFlight else {
                return .notRead(nil)
            }
        }
        let result = await enqueueReturning {
            await self.readReviewInQueue()
        }
        // Z72：読めなかった理由を返さない
        if flaw == .reviewReturnsNilReason, case .notRead = result {
            return .notRead(nil)
        }
        return result
    }

    func recordReviewChoice(_ choice: SkyReviewChoice, for id: SkyPhotoID) async -> SkyReviewChoiceOutcome {
        // 本物と同じく、スキャン中は列に並べずにすぐ返す（Z74 は並べる）
        if flaw != .queuesChoiceDuringScan {
            guard !scanInFlight else {
                // Z79：何もしなかったときも recorded を返す
                return flaw == .choiceReportsSkipAsRecorded ? .recorded : .skipped
            }
        }
        let result = await enqueueReturning {
            await self.recordChoiceInQueue(choice, for: id)
        }
        switch result {
        case .skipped where flaw == .choiceReportsSkipAsRecorded:
            // Z79：何もしなかったときも recorded を返す
            return .recorded
        case .failed where flaw == .choiceReturnsSkipOnFailure:
            // Z83：書けなかった理由を返さない
            return .skipped
        default:
            return result
        }
    }

    /// 本物と同じ、候補を読む本体（Z64〜Z67・Z69〜Z71 だけが変える）
    private func readReviewInQueue() async -> SkyReviewReadOutcome {
        let stored: SkyAlbumStoreState
        switch await readState() {
        case let .success(value):
            stored = value
        case let .failure(error):
            state = .storeUnavailable(error)
            // Z67：受け身の読みなのに送る
            if flaw == .reviewSendsReadError {
                sendError(error)
            }
            return .notRead(error)
        }
        if flaw != .reviewsWhileOff {
            guard stored.settings.isEnabled else {
                await refresh(stored: .success(stored))
                return .notRead(nil)
            }
        }
        if flaw != .reviewsWithoutPermission {
            let authorization = permission.currentStatus()
            guard authorization == .authorized else {
                await refresh(stored: .success(stored))
                return .notRead(.permissionInsufficient(authorization))
            }
        }
        let library: [SkyPhotoID]
        do {
            library = try await reader.scanTargets(scope: scope)
        } catch {
            await refresh(stored: .success(stored))
            return .notRead((error as? SkyAlbumError) ?? .loadFailed(.other))
        }
        let records: [SkyPhotoRecord]
        do {
            records = try await store.records(.all)
        } catch {
            let failure = (error as? SkyAlbumError) ?? .storeUnreadable
            if flaw == .reviewReadFailureKeepsState {
                // Z71：表示を storeUnavailable にせず、今に合わせる
                await refresh(stored: .success(stored))
            } else {
                state = .storeUnavailable(failure)
            }
            if flaw == .reviewSendsReadError {
                sendError(failure)
            }
            return .notRead(failure)
        }
        let inLibrary = Set(library)
        var ordered: [SkyPhotoRecord]
        if flaw == .reviewKeepsRecordOrder {
            // Z64：記録の並び（識別子の順）のまま。ライブラリに無い記録は本物と同じく落とす
            ordered = records.filter { inLibrary.contains($0.id) }
        } else {
            let index = Dictionary(records.map { ($0.id, $0) }, uniquingKeysWith: { _, later in later })
            ordered = library.compactMap { index[$0] }
        }
        if flaw == .reviewKeepsVanished {
            // Z65：ライブラリに無い記録も、並べた後ろに記録の並びで足す
            ordered += records.filter { !inLibrary.contains($0.id) }
        }
        var review = SkyAlbumRules.reviewList(ordered)
        if flaw == .reviewHidesDropped {
            // Z66：外した写真を出さない
            review.sky.removeAll { $0.reviewChoice == .dropped }
            review.hold.removeAll { $0.reviewChoice == .dropped }
        }
        await refresh(stored: .success(stored))
        return .read(
            sky: review.sky.map { SkyReviewCandidate(id: $0.id, choice: $0.reviewChoice) },
            hold: review.hold.map { SkyReviewCandidate(id: $0.id, choice: $0.reviewChoice) }
        )
    }

    // MARK: 追加済みと除外の一覧（タスク15.8。壊していない所は本物と同じ流れ）

    func manageLists() async -> SkyManageReadOutcome {
        // 本物と同じく、スキャン中は列に並べずにすぐ返す（Z131 は並べる）
        if flaw != .queuesListDuringScan {
            guard !scanInFlight else {
                return .notRead(nil)
            }
        }
        let result = await enqueueReturning {
            await self.readManageInQueue()
        }
        // Z132：読めなかった理由を返さない
        if flaw == .listReturnsNilReason, case .notRead = result {
            return .notRead(nil)
        }
        return result
    }

    /// 本物と同じ、一覧を読む本体（Z125〜Z130 だけが変える）
    private func readManageInQueue() async -> SkyManageReadOutcome {
        let stored: SkyAlbumStoreState
        switch await readState() {
        case let .success(value):
            stored = value
        case let .failure(error):
            state = .storeUnavailable(error)
            // Z128：受け身の読みなのに送る
            if flaw == .listSendsReadError {
                sendError(error)
            }
            return .notRead(error)
        }
        if flaw != .listsWhileOff {
            guard stored.settings.isEnabled else {
                await refresh(stored: .success(stored))
                return .notRead(nil)
            }
        }
        if flaw != .listsWithoutPermission {
            let authorization = permission.currentStatus()
            guard authorization == .authorized else {
                await refresh(stored: .success(stored))
                return .notRead(.permissionInsufficient(authorization))
            }
        }
        let library: [SkyPhotoID]
        do {
            library = try await reader.scanTargets(scope: scope)
        } catch {
            let failure = (error as? SkyAlbumError) ?? .loadFailed(.other)
            await refresh(stored: .success(stored))
            if flaw == .listSendsReadError {
                sendError(failure)
            }
            return .notRead(failure)
        }
        let records: [SkyPhotoRecord]
        do {
            records = try await store.records(.all)
        } catch {
            let failure = (error as? SkyAlbumError) ?? .storeUnreadable
            state = .storeUnavailable(failure)
            if flaw == .listSendsReadError {
                sendError(failure)
            }
            return .notRead(failure)
        }
        let inLibrary = Set(library)
        let ordered: [SkyPhotoRecord] = switch flaw {
        case .listSkipsLibraryFilter:
            // Z125：ライブラリで絞らない（記録の全部を、記録の順のまま）
            records
        case .listKeepsRecordOrder:
            // Z126：ライブラリにある記録だけ残すが、記録の順のまま
            records.filter { inLibrary.contains($0.id) }
        default:
            library.compactMap { id in records.last { $0.id == id } }
        }
        var added: [SkyPhotoID] = []
        var autoAdded: Set<SkyPhotoID> = []
        var excluded: [SkyPhotoID] = []
        for record in ordered {
            switch record.membership {
            case let .added(automatically):
                // Z127：自動で加えた写真を入れない
                if !(automatically && flaw == .listDropsAutoAdded) {
                    added.append(record.id)
                    // Z235：手で加えた写真も自動と返す。Z236：自動を返さない
                    if automatically || flaw == .listMarksAllAutoAdded, flaw != .listForgetsAutoAdded {
                        autoAdded.insert(record.id)
                    }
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

    // MARK: 件数の画面の添え物（タスク15.5。壊していない所は本物と同じ流れ）

    func overviewDetails() async -> SkyOverviewDetails? {
        // Z159：始めている印で断る
        if flaw == .detailsRejectsDuringScan, scanInFlight {
            return nil
        }
        // Z158：列に並べない
        if flaw == .detailsBypassesQueue {
            return await readDetailsInQueue()
        }
        return await enqueueReturning {
            await self.readDetailsInQueue()
        }
    }

    /// 本物と同じ、添え物を読む本体（Z155〜Z157・Z160〜Z171 だけが変える）
    private func readDetailsInQueue() async -> SkyOverviewDetails? {
        // Z166：置き場があるかを見ない
        if flaw != .detailsOpensStore {
            guard await store.storeExists() else {
                return nil
            }
        }
        let stored: SkyAlbumStoreState
        switch await readState() {
        case let .success(value):
            stored = value
        case let .failure(error):
            reportDetailsFailure(error, isStoreFailure: true)
            return nil
        }
        let details = await readDetails(stored: stored)
        // Z160：どの道でも、表示を今に合わせる
        if flaw == .detailsRefreshesState {
            await refresh(stored: .success(stored))
        }
        return details
    }

    /// 状態の行を読めた後の、門と読み（本物と同じ順）
    private func readDetails(stored: SkyAlbumStoreState) async -> SkyOverviewDetails? {
        // Z163・Z165・Z164：門の 1 つを見ない
        guard stored.settings.isEnabled || flaw == .detailsWhileOff,
              stored.initialScanCompleted || flaw == .detailsBeforeInitialScan,
              permission.currentStatus() == .authorized || flaw == .detailsWithoutPermission
        else {
            return nil
        }
        // Z169：大きさを読まない
        let storageBytes = flaw == .detailsSkipsStorageBytes ? 0 : await store.storageBytes()
        // Z168：アルバムの ID が無ければ、版を確かめない
        if flaw == .detailsRequiresAlbumID, stored.albumID == nil {
            return SkyOverviewDetails(storageBytes: storageBytes, hasOtherVersion: false, offersAutoAdd: false)
        }
        let hasOtherVersion = await readHasOtherVersion(stored: stored)
        // Z167：読めなかったら、大きさも返さない
        if hasOtherVersion == nil, flaw == .detailsReturnsNilOnFailure {
            return nil
        }
        // トグルを出すかは、本物と同じ設定の値と、読めた判定の版で決める（タスク21.3）
        return SkyOverviewDetails(
            storageBytes: storageBytes, hasOtherVersion: hasOtherVersion ?? false,
            offersAutoAdd: SkyAlbumCoordinatorScript.configuration.offersAutoAdd(builtVersion: detailsVersion)
        )
    }

    /// 添え物を読んだときの判定の版（組めなければ nil・タスク21.3）
    private var detailsVersion: SkyClassifierVersion?

    /// ほかの版の写真があるかを読む（本物と同じ順。判定を組めない・読めないときは nil）
    private func readHasOtherVersion(stored: SkyAlbumStoreState) async -> Bool? {
        let version: SkyClassifierVersion
        detailsVersion = nil
        do {
            version = try await scanner.classifierVersion()
            detailsVersion = version
        } catch {
            let failure = (error as? SkyAlbumError) ?? .classifierUnavailable
            reportDetailsFailure(failure, isStoreFailure: false)
            // Z170：スキャンを始められなかった回と同じ知らせ方をする
            if flaw == .detailsReportsClassifierFailure {
                lastScan = SkyScanProgress(
                    kind: .rescan, total: 0, judged: 0, sky: 0, hold: 0, nonSky: 0, pending: [:], phase: .stopped(failure)
                )
                sendError(failure)
                await refresh(stored: .success(stored))
            }
            return nil
        }
        let records: [SkyPhotoRecord]
        do {
            records = try await store.records(.all)
        } catch {
            reportDetailsFailure((error as? SkyAlbumError) ?? .storeUnreadable, isStoreFailure: true)
            return nil
        }
        let index = Dictionary(records.map { ($0.id, $0) }, uniquingKeysWith: { _, later in later })
        // 本物と同じく、ほかの版の記録が無ければ写真の並びを読まない（Z156・Z157 は、いつも読む）
        if flaw != .detailsUsesRescanTargets, flaw != .detailsAlwaysReadsLibrary {
            guard SkyAlbumRules.hasOtherVersion(library: records.map(\.id), records: index, version: version) else {
                return false
            }
        }
        let library: [SkyPhotoID]
        do {
            library = try await reader.scanTargets(scope: scope)
        } catch {
            reportDetailsFailure((error as? SkyAlbumError) ?? .loadFailed(.other), isStoreFailure: false)
            return nil
        }
        switch flaw {
        case .detailsSkipsLibraryFilter:
            // Z155：読んだ並びで絞らない
            return true
        case .detailsUsesRescanTargets:
            // Z156：再スキャンの対象があるかで決める
            return !SkyAlbumRules.rescanTargets(library: library, records: index, version: version).isEmpty
        default:
            break
        }
        // Z171：ほかの版の写真に印を付けて書く
        if flaw == .detailsMarksOtherVersion {
            let marked = library.compactMap { index[$0] }
                .filter { SkyAlbumRules.hasOtherVersion(library: [$0.id], records: index, version: version) }
                .map { record -> SkyPhotoRecord in
                    var changed = record
                    changed.needsRejudge = true
                    changed.updatedAt = now()
                    return changed
                }
            if !marked.isEmpty {
                try? await store.commit(SkyRecordBatch(upserts: marked))
            }
        }
        return SkyAlbumRules.hasOtherVersion(library: library, records: index, version: version)
    }

    /// 添え物を読めなかったときの知らせ（本物は何もしない。Z161 は記録の失敗で storeUnavailable にし、Z162 は送る）
    /// - Parameters:
    ///   - error: 読めなかった理由
    ///   - isStoreFailure: 記録の読みの失敗か（状態の行・記録の全部）
    private func reportDetailsFailure(_ error: SkyAlbumError, isStoreFailure: Bool) {
        if flaw == .detailsFailsState, isStoreFailure {
            state = .storeUnavailable(error)
        }
        if flaw == .detailsSendsError {
            sendError(error)
        }
    }

    /// 本物と同じ、1 枚の選択を書く本体（Z73・Z75〜Z78・Z80〜Z82 だけが変える。本物の saveChoices と同じ書き方を、ここに写した）
    private func recordChoiceInQueue(_ choice: SkyReviewChoice, for id: SkyPhotoID) async -> SkyReviewChoiceOutcome {
        let stored: SkyAlbumStoreState
        switch await readState() {
        case let .success(value):
            stored = value
        case let .failure(error):
            await failChoice(error, count: 0, stored: nil)
            return .failed(error)
        }
        if flaw != .choosesWhileOff {
            guard stored.settings.isEnabled else {
                await refresh(stored: .success(stored))
                return .skipped
            }
        }
        if flaw == .choiceChecksPermission {
            // Z76：書くときも全写真の許可を見る
            guard permission.currentStatus() == .authorized else {
                await refresh(stored: .success(stored))
                return .skipped
            }
        }
        // Z80：ログの行の件数を 0 にする
        let count = flaw == .choiceLogCountZero ? 0 : 1
        let record: SkyPhotoRecord?
        do {
            record = try await store.records(.ids([id])).first
        } catch {
            let failure = (error as? SkyAlbumError) ?? .storeUnreadable
            await failChoice(failure, count: count, stored: stored)
            return .failed(failure)
        }
        guard let record else {
            await refresh(stored: .success(stored))
            return .skipped
        }
        let review = SkyAlbumRules.reviewList([record])
        // Z73：確認の候補でなくても書く
        guard !review.sky.isEmpty || !review.hold.isEmpty || flaw == .writesNonCandidateChoice else {
            await refresh(stored: .success(stored))
            return .skipped
        }
        // 本物と同じく、変わったときだけ時刻つきで書く（Z81 は同じでも書く・Z82 は書かない）
        if choice != record.reviewChoice || flaw == .writesSameChoice, flaw != .skipsChoiceSave {
            var updated = record
            updated.reviewChoice = choice
            updated.updatedAt = now()
            do {
                try await store.commit(SkyRecordBatch(upserts: [updated]))
            } catch {
                let failure = (error as? SkyAlbumError) ?? .saveFailed
                await failChoice(failure, count: count, stored: stored)
                return .failed(failure)
            }
        }
        await refresh(stored: .success(stored))
        return .recorded
    }

    /// 書く口の失敗を写す（本物は storeUnavailable にして送る。Z77 は送らない。Z78 は、状態の行が読めた後の失敗だけ表示を今に合わせて送る）
    /// - Parameters:
    ///   - failure: 止まった理由
    ///   - count: ログの行の件数
    ///   - stored: 読めた状態の行（状態の行の読みの失敗では nil）
    private func failChoice(_ failure: SkyAlbumError, count: Int, stored: SkyAlbumStoreState?) async {
        if flaw == .choiceFailureKeepsState, let stored {
            await refresh(stored: .success(stored))
            sendError(failure, count: count)
            return
        }
        if flaw == .choiceSkipsError {
            state = .storeUnavailable(failure)
            return
        }
        fail(failure, count: count)
    }

    /// 本物と同じ並べ方で、結果を返す
    private func enqueueReturning<Value: Sendable>(_ operation: @escaping @MainActor () async -> Value) async -> Value {
        let previous = lastOperation
        let task = Task<Value, Never> { @MainActor in
            await previous?.value
            return await operation()
        }
        lastOperation = Task { @MainActor in
            _ = await task.value
        }
        return await task.value
    }

    private func readState() async -> Result<SkyAlbumStoreState, SkyAlbumError> {
        do {
            return try await .success(store.loadState())
        } catch {
            if flaw == .treatsUnreadableAsInitial {
                return .success(.initial)
            }
            return .failure((error as? SkyAlbumError) ?? .storeUnreadable)
        }
    }

    private func refresh(stored: Result<SkyAlbumStoreState, SkyAlbumError>) async {
        let authorization = permission.currentStatus()
        // K10 は旗で持つ：旗が立っていれば、状態の行の ID を消えた ID として渡す（ID を比べないのと同じ）
        let missing: SkyAlbumID? = if flaw == .missingAsFlag {
            missingFlag ? (try? stored.get())?.albumID : nil
        } else {
            missingAlbumID
        }
        var step = SkyAlbumStateStep.decide(stored: stored, authorization: authorization, missingAlbumID: missing)
        if flaw == .ignoresInitialScan, case let .success(value) = stored, value.settings.isEnabled, authorization == .authorized {
            step = .readCounts
        }
        // K27 は、覚えた取れない除外を渡さない（全部数える）
        let omitted: Set<SkyPhotoID> = flaw == .countsUnreachable ? [] : unreachableExclusions
        switch step {
        case let .decided(decided):
            state = decided
        case .readCounts:
            do {
                state = try await .idle(store.counts(omitting: omitted))
            } catch {
                state = .storeUnavailable((error as? SkyAlbumError) ?? .storeUnreadable)
            }
        case .readCountsAlbumMissing:
            do {
                state = try await .albumMissing(store.counts(omitting: omitted))
            } catch {
                state = .storeUnavailable((error as? SkyAlbumError) ?? .storeUnreadable)
            }
        }
    }

    private func enqueue(_ operation: @escaping @MainActor () async -> Void) async {
        guard flaw != .runsOperationsConcurrently else {
            await operation()
            return
        }
        await schedule(operation).value
    }

    /// 本物と同じ並べ方（壊した作り 8 は、前の操作を待たずに流す）
    private func schedule(_ operation: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        guard flaw != .runsOperationsConcurrently else {
            return Task { @MainActor in
                await operation()
            }
        }
        let previous = lastOperation
        let task = Task { @MainActor in
            await previous?.value
            await operation()
        }
        lastOperation = task
        return task
    }
}
