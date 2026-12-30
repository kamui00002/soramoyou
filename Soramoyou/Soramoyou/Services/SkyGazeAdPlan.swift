//
//  SkyGazeAdPlan.swift
//  Soramoyou
//
//  「空を仰ぐ」の広告カードの決まり（どこに挟む・いつ頼む・いつ外す・出してよいか） ⭐️
//
//  ここは純関数と値だけ。画面・広告の SDK・PostHog・時計には触らない（時刻や届いた値は、引数で受け取る）。
//  並びを変えるのは SkyGazeViewModel、広告を読むのは広告を持つ部品（sky-gaze の design.md「広告カード」）。
//

import Foundation

// MARK: - 広告カードの ID

/// 並びの中の広告カード 1 枚の ID ⭐️
///
/// 並びは広告の中身を持たず、この ID だけを持つ。中身は、広告を持つ部品からこの ID で引く。
struct SkyGazeAdID: Hashable {
    private let rawValue: UUID

    init(rawValue: UUID = UUID()) {
        self.rawValue = rawValue
    }
}

// MARK: - 間隔

/// 広告カードを挟む間隔（投稿の枚数） ⭐️（要件 15 の 9〜11）
struct SkyGazeAdSpacing: Equatable {
    // MARK: - Constants

    /// 1 枚目までの投稿の枚数の、既定の値。下限も兼ねる
    static let defaultFirstAfter = 10
    /// 広告カードの間の投稿の枚数の、既定の値。下限も兼ねる
    static let defaultInterval = 14

    // MARK: - Properties

    /// 1 枚目の広告カードまでに並べる投稿の枚数
    let firstAfter: Int
    /// 広告カードと広告カードの間に並べる投稿の枚数
    let interval: Int

    // MARK: - Initialization

    /// 既定の間隔（10 と 14）
    static let standard = SkyGazeAdSpacing(payload: nil)

    /// 届いた値から間隔を決める
    ///
    /// 項目ごとに見る。片方だけが壊れていたら、壊れた方だけを既定にする。
    /// 下限より小さい値は下限にする（打ち間違いで、広告だらけにしないため）。上限は付けない。
    /// - Parameter payload: 届いた値（`{"first_after": 10, "interval": 14}` の形。無い・形が違うなら両方とも既定）
    init(payload: Any?) {
        let values = payload as? [String: Any]
        firstAfter = Self.count(values?["first_after"], minimum: Self.defaultFirstAfter)
        interval = Self.count(values?["interval"], minimum: Self.defaultInterval)
    }

    /// 1 項目を枚数にする（整数でない・無いなら下限＝既定）
    private static func count(_ value: Any?, minimum: Int) -> Int {
        // JSON の true / false は NSNumber として届き、Int に直すと 1 / 0 に化けるので、先に弾く
        guard let number = value as? NSNumber,
              CFGetTypeID(number) != CFBooleanGetTypeID(),
              // 14.5 のような小数は整数とみなさない（Int(exactly:) は、ぴったり直せないと nil）
              let count = Int(exactly: number.doubleValue)
        else { return minimum }
        return max(count, minimum)
    }
}

// MARK: - 置いた記録

/// 広告カードを 1 枚置いた記録 ⭐️
///
/// 並びとは別に持つ。広告カードは後ろへ離れると並びから外れるので、並びだけを数えると、次の広告が早く出てしまうため。
struct SkyGazeAdPlacement: Equatable {
    /// 置いた広告カード
    let adID: SkyGazeAdID
    /// すぐ前の投稿の ID（番号で持たないのは、投稿が抜けるとずれるため）。前の投稿が全部抜けたら nil＝並びの先頭
    var anchorPostID: String?
    /// 何枚目の投稿の後に置いたか（計測用。置いたときに決めて、後で変えない）
    let position: Int
    /// 利用者がこの広告カードに止まったか
    var hasSettled = false
}

// MARK: - 挟む場所・外す広告・今頼むか

/// 広告カードの場所の決まり ⭐️（要件 15 の 1〜8・13）
///
/// 番号（index）は全部、渡した並び `pages` の中の番号。
enum SkyGazeAdPlanner {
    // MARK: - Constants

    /// 次に挟む場所まで投稿がこの枚数以下になったら、広告を頼む
    static let requestDistance = 5
    /// 同時に持ってよい広告の枚数
    static let maxHeldAds = 2
    /// 今のページからこの枚数以上先なら、入れても外してもよい（隣は、めくっている途中かもしれないので触らない）
    static let safeDistanceAhead = 2
    /// 今のページからこの枚数以上後ろなら、外してよい
    static let safeDistanceBehind = 3

    /// 今の位置
    struct Position {
        /// 今のページの番号
        let current: Int
        /// 一番先まで見たページの番号（今のページより前にはならない）
        let furthest: Int

        init(current: Int, furthest: Int) {
            self.current = current
            self.furthest = max(current, furthest)
        }
    }

    // MARK: - 挟む場所

    /// 広告カードを入れる番号を決める（この番号のページの、すぐ前に入れる）
    ///
    /// 次の全部を満たす、一番近い場所。予定の場所を過ぎてから広告が読めたときも、同じ式で後ろへずれる。
    /// - 前の広告カード（無ければ並びの先頭）から、決めた枚数以上の投稿がある
    /// - すぐ前もすぐ後も投稿
    /// - 今のページの 2 つ以上先で、一番先まで見た所より後ろ
    /// - Returns: 入れる番号。今は入れられる場所が無ければ nil
    static func insertionIndex(
        in pages: [SkyGazePage],
        position: Position,
        placements: [SkyGazeAdPlacement],
        spacing: SkyGazeAdSpacing
    ) -> Int? {
        let target = targetPostCount(in: pages, placements: placements, spacing: spacing)
        let earliest = max(position.current + safeDistanceAhead, position.furthest + 1)
        var postCount = 0
        for index in pages.indices {
            if index > 0, index >= earliest, postCount >= target,
               isPost(pages[index - 1]), isPost(pages[index])
            {
                return index
            }
            if isPost(pages[index]) {
                postCount += 1
            }
        }
        return nil
    }

    /// 今、広告を 1 枚頼むか（場所だけの判断。出してよいか・持っている枚数・失敗の数は、呼ぶ側が別に見る）
    /// - Parameter canGrow: 並びが後ろへまだ伸びるか（もう伸びず、入れられる場所も無いなら、使わない広告は頼まない）
    static func shouldRequest(
        in pages: [SkyGazePage],
        position: Position,
        placements: [SkyGazeAdPlacement],
        spacing: SkyGazeAdSpacing,
        canGrow: Bool
    ) -> Bool {
        let target = targetPostCount(in: pages, placements: placements, spacing: spacing)
        let seen = postCount(in: pages, through: position.furthest)
        guard target - seen <= requestDistance else { return false }
        return canGrow
            || insertionIndex(in: pages, position: position, placements: placements, spacing: spacing) != nil
    }

    // MARK: - 外す広告

    /// 外す広告カードと、外した後の記録
    struct Removal: Equatable {
        var adIDs: Set<SkyGazeAdID> = []
        var placements: [SkyGazeAdPlacement] = []
    }

    /// 外す広告カードを決める
    ///
    /// - 3 枚以上後ろ: いつも外す（手放すため）。記録は残す＝次の広告を早めない
    /// - まだ止まっていない広告が、古い・遠くから止められた・間が詰まった・前後が投稿でなくなった: 外してよい場所なら外す
    /// - 今のページと、もう止まった広告（戻って見直すかもしれない）は、上の「3 枚以上後ろ」のほかでは外さない
    ///
    /// 一番先まで見た所より後ろの（まだ通っていない）広告を外したら、記録も消して、置く前に戻す。
    /// - Parameters:
    ///   - staleAdIDs: 古くなった広告
    ///   - isStopped: 広告が止められているか
    ///   - isReturning: 別のタブ・ほかのアプリから戻ったときか（まだめくっていないので、隣の広告も外してよい）
    static func removal(
        in pages: [SkyGazePage],
        position: Position,
        placements: [SkyGazeAdPlacement],
        spacing: SkyGazeAdSpacing,
        staleAdIDs: Set<SkyGazeAdID>,
        isStopped: Bool,
        isReturning: Bool
    ) -> Removal {
        var result = Removal()
        for placement in placements {
            guard let index = pages.firstIndex(of: .ad(placement.adID)) else {
                // もう並びから外れた広告の記録は、次の広告を早めないために残す
                result.placements.append(placement)
                continue
            }
            let isFarBehind = index <= position.current - safeDistanceBehind
            let isUnwanted = !placement.hasSettled
                && (isStopped
                    || staleAdIDs.contains(placement.adID)
                    || !isBetweenPosts(index, in: pages)
                    || isTooClose(placement, after: result.placements, in: pages, spacing: spacing))
            let isRemovable = index != position.current
                && (isReturning || isFarBehind || index >= position.current + safeDistanceAhead)
            guard isFarBehind || (isUnwanted && isRemovable) else {
                result.placements.append(placement)
                continue
            }
            result.adIDs.insert(placement.adID)
            if index <= position.furthest {
                result.placements.append(placement)
            }
        }
        return result
    }

    // MARK: - 投稿が抜けたとき

    /// 並びから投稿が抜けたときに、記録の「すぐ前の投稿」を、1 つ前に残る投稿へ移す
    /// - Parameters:
    ///   - pages: 抜く前の並び
    ///   - removedPostIDs: 抜く投稿
    static func placements(
        _ placements: [SkyGazeAdPlacement],
        in pages: [SkyGazePage],
        removing removedPostIDs: Set<String>
    ) -> [SkyGazeAdPlacement] {
        placements.map { placement in
            guard let anchor = placement.anchorPostID, removedPostIDs.contains(anchor) else { return placement }
            var moved = placement
            moved.anchorPostID = nil
            if let index = pages.firstIndex(of: .post(anchor)) {
                for case let .post(id) in pages[..<index].reversed() where !removedPostIDs.contains(id) {
                    moved.anchorPostID = id
                    break
                }
            }
            return moved
        }
    }

    // MARK: - 数える

    /// 並びの先頭から、この番号のページまで（含む）の投稿の枚数
    static func postCount(in pages: [SkyGazePage], through index: Int) -> Int {
        pages.prefix(index + 1).filter(isPost).count
    }

    /// 投稿のページか
    static func isPost(_ page: SkyGazePage) -> Bool {
        if case .post = page { return true }
        return false
    }

    // MARK: - Private Methods

    /// 次の広告カードの前に並ぶ、先頭からの投稿の枚数
    private static func targetPostCount(
        in pages: [SkyGazePage],
        placements: [SkyGazeAdPlacement],
        spacing: SkyGazeAdSpacing
    ) -> Int {
        guard let last = placements.last else { return spacing.firstAfter }
        return anchorPostCount(last, in: pages) + spacing.interval
    }

    /// 記録の「すぐ前の投稿」までの、先頭からの投稿の枚数（先頭なら 0）
    private static func anchorPostCount(_ placement: SkyGazeAdPlacement, in pages: [SkyGazePage]) -> Int {
        guard let anchor = placement.anchorPostID, let index = pages.firstIndex(of: .post(anchor)) else { return 0 }
        return postCount(in: pages, through: index)
    }

    /// 前の広告カード（無ければ先頭）との間が、決めた枚数より詰まっているか
    private static func isTooClose(
        _ placement: SkyGazeAdPlacement,
        after earlier: [SkyGazeAdPlacement],
        in pages: [SkyGazePage],
        spacing: SkyGazeAdSpacing
    ) -> Bool {
        anchorPostCount(placement, in: pages) < targetPostCount(in: pages, placements: earlier, spacing: spacing)
    }

    /// すぐ前もすぐ後も投稿か
    private static func isBetweenPosts(_ index: Int, in pages: [SkyGazePage]) -> Bool {
        guard index > 0, index + 1 < pages.count else { return false }
        return isPost(pages[index - 1]) && isPost(pages[index + 1])
    }
}

// MARK: - 失敗の数

/// 広告を読めなかったときの、次に頼むまでの待ち ⭐️（要件 15 の 14）
///
/// 巡の始まりに作り直す。
struct SkyGazeAdRetryState: Equatable {
    /// 続けてこの回数読めなければ、その巡では頼まない
    static let maxFailures = 3
    /// 読めなかった後、投稿をこの枚数進むまで頼まない
    static let postsBeforeRetry = 5

    /// 続けて読めなかった回数
    private(set) var failures = 0
    /// 最後に読めなかった後に進んだ投稿の枚数
    private(set) var postsSinceFailure = 0

    /// 今、頼んでよいか
    var canRequest: Bool {
        guard failures > 0 else { return true }
        return failures < Self.maxFailures && postsSinceFailure >= Self.postsBeforeRetry
    }

    mutating func recordFailure() {
        failures += 1
        postsSinceFailure = 0
    }

    mutating func recordSuccess() {
        failures = 0
        postsSinceFailure = 0
    }

    /// 投稿を先へ進んだ（戻って見直した分は数えない）
    mutating func recordAdvance(posts: Int) {
        postsSinceFailure += posts
    }
}

// MARK: - 期限

/// 広告の期限 ⭐️（要件 15 の 15）
enum SkyGazeAdFreshness {
    /// この秒数たったら古いとみなす（50 分）
    ///
    /// AdMob の期限は 1 時間。隣に来てから切れないように、10 分早く見切る。
    static let maxAge: TimeInterval = 50 * 60

    /// 古いか
    static func isStale(loadedAt: Date, now: Date) -> Bool {
        let age = now.timeIntervalSince(loadedAt)
        // 端末の時計が戻されて負になったら、いつ読んだか分からないので古いとみなす
        return age < 0 || age >= maxAge
    }
}

// MARK: - 出してよいか

/// 広告カードを出してよいかの判定 ⭐️（要件 15 の 18。条件はここ 1 か所だけに置く）
struct SkyGazeAdGate {
    /// アプリの広告が入っているか
    let isAdsEnabled: Bool
    /// 使う広告ユニット ID（無ければ nil）
    let adUnitID: String?
    /// UI テスト中か
    let isUITesting: Bool
    /// 遠くから止められているか
    let isStoppedRemotely: Bool
    /// 広告を出さない人か（今は、当てはまる人はいない）
    let isAdFreeUser: Bool

    /// 全部そろったときだけ true
    var allowsAds: Bool {
        isAdsEnabled && adUnitID != nil && !isUITesting && !isStoppedRemotely && !isAdFreeUser
    }
}

// MARK: - 広告ユニット ID

/// 広告カードの広告ユニット ID ☁️
enum SkyGazeAdUnit {
    /// Google が公開しているテスト用の ID（ネイティブ広告）
    static let testID = "ca-app-pub-3940256099942544/3986624511"

    /// 使う ID を選ぶ
    ///
    /// Release で本番の ID が空のときに、テスト用へ落とさない（本番でテスト広告を出さないため）。
    /// - Parameters:
    ///   - isDebugBuild: DEBUG の版か
    ///   - productionID: 本番の ID（まだ無ければ空）
    /// - Returns: 使う ID。頼まないなら nil
    static func id(isDebugBuild: Bool, productionID: String) -> String? {
        if isDebugBuild {
            return testID
        }
        return productionID.isEmpty ? nil : productionID
    }
}
