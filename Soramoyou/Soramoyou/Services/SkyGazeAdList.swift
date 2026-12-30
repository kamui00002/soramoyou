//
//  SkyGazeAdList.swift
//  Soramoyou
//
//  「空を仰ぐ」の並びに、広告カードを入れる・外す・頼む係 ⭐️
//
//  並びそのものは SkyGazeViewModel が持つ。ここは並びを受け取り、広告カードを直した並びを返すだけ。
//  どこに入れ、どれを外し、いつ頼むかの決まりは SkyGazeAdPlanner（純関数）に置き、
//  ここは「置いた記録」「一番先まで見た所」「読めなかった回数」を巡のあいだ覚える
//  （sky-gaze の design.md「広告カード」）。
//

import Combine
import Foundation

/// 並びの広告カードの係 ⭐️（要件 15 の 1〜16）
@MainActor
final class SkyGazeAdList {
    // MARK: - Properties

    /// この巡で広告カードを置いた記録（置いた順。並びから外れた後も、次を早めないために残す）
    ///
    /// 計測の「何枚目の投稿の後か」（`position`）も、ここから引く。
    private(set) var placements: [SkyGazeAdPlacement] = []
    /// 頼んだ広告が届いたときに呼ぶ（並びの持ち主が、並びを直す）
    var onAdLoaded: (() -> Void)?
    /// 広告が押されたときに呼ぶ（見ている 1 回の記録に付けるため）
    var onAdTapped: (() -> Void)?

    /// 広告を持つ部品・判定・間隔の一式
    private let supply: SkyGazeAdSupply
    /// この巡で一番先まで見たページ（番号で持たないのは、投稿が抜けるとずれるため）
    private var furthestPage: SkyGazePage?
    /// 広告カードの間隔（巡の始まりに 1 回だけ決め、途中では変えない。要件 15 の 12）
    private var spacing = SkyGazeAdSpacing.standard
    /// 広告を読めなかったときの待ち（巡の始まりに作り直す）
    private var retry = SkyGazeAdRetryState()
    /// 何巡目か（前の巡で頼んだ分の失敗を、新しい巡の失敗に数えないため）
    private var round = 0
    private var eventsCancellable: AnyCancellable?

    private var source: SkyGazeAdSource {
        supply.source
    }

    // MARK: - Initialization

    init(supply: SkyGazeAdSupply) {
        self.supply = supply
        // 部品はメインで知らせる（SkyGazeAdStore は MainActor）。もし違ったら、黙って進まずその場で止まる
        eventsCancellable = supply.events.sink { [weak self] event in
            MainActor.assumeIsolated {
                self?.handle(event)
            }
        }
    }

    // MARK: - 計測

    /// 広告に起きたことを、`position` を付けて計測へ送る（要件 15 の 35。広告の中身は渡さない）
    ///
    /// 画面を通さないので、画面を離れた後に届いた「読めなかった」も落ちない。
    private func handle(_ event: SkyGazeAdEvent) {
        switch event {
        case let .shown(id):
            supply.report(SkyGazeAnalytics.adShown(position: reportedPosition(of: id)))
        case let .tapped(id):
            supply.report(SkyGazeAnalytics.adTapped(position: reportedPosition(of: id)))
            onAdTapped?()
        case let .loadFailed(reason):
            supply.report(SkyGazeAnalytics.adLoadFailed(reason))
        }
    }

    /// この広告を何枚目の投稿の後に置いたか（前の巡の広告など、記録がもう無ければ nil）
    private func reportedPosition(of id: SkyGazeAdID) -> Int? {
        placements.first { $0.adID == id }?.position
    }

    // MARK: - 巡の始まり

    /// 新しい順番を始める（前の巡の記録を捨て、間隔を読む）
    ///
    /// 前の巡で並びに入れた広告は手放す。読めたが使わなかった広告は残し、期限内なら次の巡で使う。
    func startRound() {
        release { isPlaced($0) }
        placements = []
        furthestPage = nil
        retry = SkyGazeAdRetryState()
        spacing = supply.spacing()
        round += 1
    }

    // MARK: - 止まった

    /// ページに止まったことを記録に入れる
    ///
    /// 読めなかった後の「投稿を 5 枚進んだ」は、一番先まで見た所より先へ進んだ分だけを数える（戻って見直した分は数えない）。
    func recordSettle(on page: SkyGazePage, in pages: [SkyGazePage]) {
        guard let index = pages.firstIndex(of: page) else { return }
        advanceFurthest(to: index, in: pages)
        if case let .ad(id) = page, let placed = placements.firstIndex(where: { $0.adID == id }) {
            placements[placed].hasSettled = true
        }
    }

    // MARK: - 並びを直す

    /// 並びの広告カードを、今の位置に合わせて直す ⭐️（広告カードを動かすのはここ 1 か所）
    ///
    /// 順は、外す → 手放す → 入れる。頼むのは別（`requestIfNeeded`）。
    /// - Parameters:
    ///   - pages: 今の並び
    ///   - currentPage: 今のページ
    ///   - isReturning: 別のタブ・ほかのアプリから戻ったときか（まだめくっていないので、隣の広告も外してよい）
    /// - Returns: 直した並び（今のページは必ず残る）
    func updatedPages(_ pages: [SkyGazePage], currentPage: SkyGazePage, isReturning: Bool) -> [SkyGazePage] {
        guard let position = position(of: currentPage, in: pages) else { return pages }
        // 投稿が抜けて今のページが先へ移ったときなども、見た所として覚える（後で戻っても、見た空の間に広告を入れないため）
        advanceFurthest(to: position.current, in: pages)
        let isAllowed = supply.allowsAds()
        let staleAdIDs = source.staleAdIDs

        let removal = SkyGazeAdPlanner.removal(
            in: pages,
            position: position,
            placements: placements,
            spacing: spacing,
            staleAdIDs: staleAdIDs,
            isStopped: !isAllowed,
            isReturning: isReturning
        )
        placements = removal.placements
        var updated = pages
        updated.removeAll { page in
            guard case let .ad(id) = page else { return false }
            return removal.adIDs.contains(id)
        }
        pagesWillChange(from: pages, to: updated)

        // もう並びに入れない広告（一度通って記録が残る・古い・止められている）は手放す。
        // まだ通らないうちに場所が悪くなって外しただけの広告は残し、すぐ下の置き直しに使う（要件 15 の 7）
        release { id in
            !updated.contains(.ad(id)) && (isPlaced(id) || staleAdIDs.contains(id) || !isAllowed)
        }
        return isAllowed ? insertingReadyAd(into: updated, currentPage: currentPage) : updated
    }

    /// 次に挟む場所が近づいていれば、広告を 1 枚だけ頼む（並びを直した後に呼ぶ）
    ///
    /// まだ置いていない広告が手元にある間・読んでいる途中・もう 2 枚持っている・読めなくて待っている間は頼まない。
    func requestIfNeeded(in pages: [SkyGazePage], currentPage: SkyGazePage) {
        guard supply.allowsAds(),
              !source.isLoading,
              source.loadedAdIDs.count < SkyGazeAdPlanner.maxHeldAds,
              source.loadedAdIDs.allSatisfy({ isPlaced($0) }),
              retry.canRequest,
              let position = position(of: currentPage, in: pages),
              SkyGazeAdPlanner.shouldRequest(
                  in: pages,
                  position: position,
                  placements: placements,
                  spacing: spacing,
                  canGrow: pages.last != .finished
              )
        else { return }
        let requestedRound = round
        source.requestAd { [weak self] isLoaded in
            self?.requestDidFinish(isLoaded: isLoaded, requestedRound: requestedRound)
        }
    }

    // MARK: - 並びからページが抜ける

    /// 投稿が抜ける前に呼ぶ（記録の「すぐ前の投稿」を、1 つ前に残る投稿へ移す）
    func postsWillBeRemoved(_ ids: Set<String>, from pages: [SkyGazePage]) {
        placements = SkyGazeAdPlanner.placements(placements, in: pages, removing: ids)
    }

    /// 並びからページが抜ける前に呼ぶ
    ///
    /// 一番先まで見たページが抜けるなら、1 つ前に残るページへ移す
    /// （そのままだと「どこまで見たか」が分からなくなり、見た空の間に広告が入るため）。
    func pagesWillChange(from oldPages: [SkyGazePage], to newPages: [SkyGazePage]) {
        guard let furthest = furthestPage, !newPages.contains(furthest),
              let index = oldPages.firstIndex(of: furthest)
        else { return }
        furthestPage = oldPages[..<index].last { newPages.contains($0) }
    }

    /// 投稿が 1 枚も残らず、並びを空にする前に呼ぶ
    ///
    /// 同じ巡なので、一度通った広告の記録は残す（次の広告を早めない。要件 15 の 8）。
    /// まだ通っていない広告は記録を消し、置く前に戻す（広告は手元に残るので、続きを読めたら使える）。
    func pagesWillBeEmptied(_ pages: [SkyGazePage], currentPage: SkyGazePage?) {
        let furthest = currentPage.flatMap { position(of: $0, in: pages)?.furthest } ?? 0
        placements.removeAll { placement in
            guard let index = pages.firstIndex(of: .ad(placement.adID)) else { return false }
            return index > furthest
        }
        release { isPlaced($0) }
        furthestPage = nil
    }

    // MARK: - Private Methods

    /// 一番先まで見た所を進め、進んだ投稿の枚数を「読めなかった後の待ち」に足す（戻ったときは何もしない）
    ///
    /// 払って止まったときと、払わずに今のページが先へ移ったとき（続きのやり直し・投稿が抜けた）の両方から呼ぶ。
    /// 先に呼ばれた方だけが数えるので、二重にはならない。
    private func advanceFurthest(to index: Int, in pages: [SkyGazePage]) {
        let furthest = furthestPage.flatMap { pages.firstIndex(of: $0) } ?? 0
        if index > furthest {
            retry.recordAdvance(posts: SkyGazeAdPlanner.postCount(in: pages, through: index)
                - SkyGazeAdPlanner.postCount(in: pages, through: furthest))
        }
        furthestPage = pages[max(index, furthest)]
    }

    /// 読み終わってまだ置いていない広告があり、入れられる場所もあれば、1 枚入れる
    private func insertingReadyAd(into pages: [SkyGazePage], currentPage: SkyGazePage) -> [SkyGazePage] {
        guard let position = position(of: currentPage, in: pages),
              let adID = source.loadedAdIDs.first(where: { !isPlaced($0) }),
              let index = SkyGazeAdPlanner.insertionIndex(
                  in: pages, position: position, placements: placements, spacing: spacing
              ),
              case let .post(anchorPostID) = pages[index - 1]
        else { return pages }
        placements.append(SkyGazeAdPlacement(
            adID: adID,
            anchorPostID: anchorPostID,
            position: SkyGazeAdPlanner.postCount(in: pages, through: index - 1)
        ))
        var updated = pages
        updated.insert(.ad(adID), at: index)
        return updated
    }

    /// 頼んだ広告が届いた・読めなかった（読めなかった知らせの中では頼み直さない。要件 15 の 14）
    private func requestDidFinish(isLoaded: Bool, requestedRound: Int) {
        if isLoaded {
            retry.recordSuccess()
            onAdLoaded?()
        } else if requestedRound == round {
            retry.recordFailure()
        }
    }

    /// 持っている広告のうち、条件に合う物を手放す
    private func release(where shouldRelease: (SkyGazeAdID) -> Bool) {
        let ids = source.loadedAdIDs.filter { shouldRelease($0) }
        guard !ids.isEmpty else { return }
        source.releaseAds(Set(ids))
    }

    /// この巡で、もう置いた広告か（並びから外れた分も含む）
    private func isPlaced(_ id: SkyGazeAdID) -> Bool {
        placements.contains { $0.adID == id }
    }

    /// 今の位置（今のページが並びに無ければ nil）
    private func position(of currentPage: SkyGazePage, in pages: [SkyGazePage]) -> SkyGazeAdPlanner.Position? {
        guard let current = pages.firstIndex(of: currentPage) else { return nil }
        let furthest = furthestPage.flatMap { pages.firstIndex(of: $0) } ?? current
        return SkyGazeAdPlanner.Position(current: current, furthest: furthest)
    }
}
