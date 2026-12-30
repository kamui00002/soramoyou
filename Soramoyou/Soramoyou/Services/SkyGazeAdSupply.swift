//
//  SkyGazeAdSupply.swift
//  Soramoyou
//
//  「空を仰ぐ」の並びが、広告を持つ部品・判定・間隔を受け取る口（継ぎ目） ⭐️
//
//  並び（SkyGazeViewModel）と広告カードの係（SkyGazeAdList）は、広告の中身も SDK も PostHog も知らない。ここの口だけを見る。
//  試験では偽物を渡す（sky-gaze の design.md「広告カード」の「部品の分け方」）。
//

import Combine
import Foundation

// MARK: - 計測に使う出来事

/// 広告を読めなかった理由（値は、そのまま計測の `reason` になる）
enum SkyGazeAdLoadFailure: String {
    /// 出せる広告が無かった
    case noFill = "no_fill"
    /// 通信できなかった・時間切れ
    case network
    case other
}

/// 広告に起きたこと ⭐️（要件 15 の 35）
enum SkyGazeAdEvent: Equatable {
    /// SDK が「表示された」と記録した
    case shown(SkyGazeAdID)
    /// SDK が「押された」と記録した
    case tapped(SkyGazeAdID)
    /// 1 回の頼みが失敗した
    case loadFailed(SkyGazeAdLoadFailure)
}

// MARK: - 広告を持つ部品

/// 広告を読み、ID で持つ部品への口 ⭐️
///
/// 並びに入れた広告も、まだ入れていない広告も、手放すまでは「持っている」に数える。
@MainActor
protocol SkyGazeAdSource: AnyObject {
    /// 読み終わって持っている広告（読めた順。並びに入れた分も含む）
    var loadedAdIDs: [SkyGazeAdID] { get }
    /// 持っている広告のうち、古くなった分（時計はこの部品が見る）
    var staleAdIDs: Set<SkyGazeAdID> { get }
    /// 今、1 枚を読んでいる途中か
    var isLoading: Bool { get }

    /// 広告を 1 枚だけ頼む
    ///
    /// 知らせるときには `isLoading` を false に戻し、読めた広告を `loadedAdIDs` に足し終えていること。
    /// - Parameter completion: 終わったら 1 回だけ呼ぶ（読めたら true）
    func requestAd(completion: @escaping @MainActor (Bool) -> Void)

    /// 広告を手放す（並びから外すのと同じ処理の中で呼ばれる。画面はまだ前の並びを映している）
    ///
    /// 呼ばれたら `loadedAdIDs` からすぐに外す。
    /// 画面の入れ物がまだ広告を映しているあいだ中身を残すのは、この部品と画面の側で受け持つ。
    func releaseAds(_ ids: Set<SkyGazeAdID>)
}

// MARK: - 並びへ渡す一式

/// 並びに広告カードを入れるために要る物の一式
///
/// 判定と間隔を処理で渡すのは、フラグが途中で変わるため（判定はそのつど、間隔は巡の始まりに 1 回だけ読む）。
struct SkyGazeAdSupply {
    /// 広告を持つ部品
    let source: SkyGazeAdSource
    /// 今、広告を出してよいか（中身は `SkyGazeAdGate.allowsAds`）
    let allowsAds: @MainActor () -> Bool
    /// 今の間隔
    let spacing: @MainActor () -> SkyGazeAdSpacing
    /// 画面に出す中身を ID で引く（並びは使わず、画面へ素通しするだけ。広告の持ち主と並びの組を取り違えないよう、ここに一緒に置く）
    var card: @MainActor (SkyGazeAdID) -> SkyGazeAdCard? = { _ in nil }
    /// 広告に起きたこと（表示された・押された・読めなかった）
    var events: AnyPublisher<SkyGazeAdEvent, Never> = Empty().eraseToAnyPublisher()
    /// 遠くから止められた・解かれた（`allowsAds` が変わり終えた後に来る）
    var stopChanges: AnyPublisher<Void, Never> = Empty().eraseToAnyPublisher()
    /// 画面を開いた・戻ったときに呼ぶ（前に読んでから時間がたっていれば、フラグを読み直す）
    var reloadFlagsIfNeeded: @MainActor () -> Void = {}
    /// 計測へ送る。既定では何もしない（見本・試験の数を、本番の計測に混ぜないため。送るのは本番の一式だけ）
    var report: @MainActor (SkyGazeAnalytics.Event) -> Void = { _ in }
}
