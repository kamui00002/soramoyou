//
//  FirstPostCardViewModel.swift ⭐️
//  Soramoyou
//
//  ホームの一番上に出す「最初の1枚」カードの ViewModel。
//  出すかどうかの判定（FirstPostCardRules）と、計装（first_post_card_*）を受け持つ。
//
//  出す条件（要件 3-1）:
//  - ログイン済みで postsCount == 0
//  - 1 枚投稿したら（post_completed のあと）二度と出さない
//  - ×で閉じたらその日は出さない。翌日また出す。3 回閉じたら以後は出さない
//  - ゲストには出さない
//

import Foundation

// MARK: - 計装の差し替え口

/// 計装の送り先（テストでは記録するだけの偽物を渡す）
protocol FirstPostCardEventLogging: AnyObject {
    func logEvent(_ name: String, parameters: [String: Any]?)
}

/// 本番は LoggingService（PostHog・Firebase Analytics の両方に送る）。署名はそのまま合う
extension LoggingService: FirstPostCardEventLogging {}

// MARK: - ViewModel

@MainActor
final class FirstPostCardViewModel: ObservableObject {
    // MARK: - 計装のイベント名

    static let shownEvent = "first_post_card_shown"
    static let tappedEvent = "first_post_card_tapped"
    static let dismissedEvent = "first_post_card_dismissed"

    // MARK: - Published

    /// カードを出すか
    @Published private(set) var isVisible = false

    // MARK: - Dependencies

    /// 端末に残す状態
    private let store: FirstPostCardStore
    /// サーバーの投稿数を読む口（本番は `users/{uid}.postsCount`）
    private let fetchPostsCount: (String) async throws -> Int
    /// 計装の送り先
    private let logger: FirstPostCardEventLogging
    /// 「表示」をセッション中・1 日 1 回に抑える記録係（タブを切り替えるたびにホームが作り直されるため、VM では守れない）
    private let sessionLog: DailyPickSessionLog
    /// カードのボタンから投稿を始めたかを、投稿完了まで覚えておく係
    private let attribution: FirstPostCardAttribution
    /// 今の日時（テストで日をまたがせるため差し替えられる）
    private let now: () -> Date
    /// 「今日」を決める時刻帯
    private let timeZone: TimeZone

    // MARK: - State

    /// 判定に使った利用者（閉じたときの保存先）
    private var userId: String?

    // MARK: - Initializer

    /// - Parameters:
    ///   - store: 端末に残す状態（nil なら `.shared`）
    ///   - fetchPostsCount: 投稿数を読む口（nil なら Firestore の `users/{uid}` を読む）
    ///   - logger: 計装の送り先
    ///   - sessionLog: 「表示」の記録係（nil なら `.shared`）
    ///   - attribution: 投稿完了までの引き継ぎ係（nil なら `.shared`）
    ///   - now: 今の日時
    ///   - timeZone: 「今日」を決める時刻帯
    init(
        store: FirstPostCardStore? = nil,
        fetchPostsCount: ((String) async throws -> Int)? = nil,
        logger: FirstPostCardEventLogging = LoggingService.shared,
        // `.shared`（MainActor の static）を既定値の式に書くと、既定値が MainActor の外で評価されて
        // 警告になるため nil にして本体で解決する（DailyPickViewModel と同じ）
        sessionLog: DailyPickSessionLog? = nil,
        attribution: FirstPostCardAttribution? = nil,
        now: @escaping () -> Date = Date.init,
        timeZone: TimeZone = .current
    ) {
        self.store = store ?? .shared
        self.fetchPostsCount = fetchPostsCount ?? { userId in
            let service = FirestoreService()
            // 表示名・写真と同じく、投稿数も Firestore の users にしか無い
            // （Firebase Auth から作る User の postsCount は常に 0。pre-release-checklist §2 の罠）
            let storedCount = try await service.fetchUser(userId: userId).postsCount
            guard storedCount == 0 else { return storedCount }
            // 0 のときだけ、投稿そのものを数えて確かめる（読み取り 1 回）。
            // 投稿の数え直しに失敗すると postsCount が 0 のまま残ることがあり、
            // 別の端末・入れ直したアプリで、もう投稿した人にカードを出してしまうのを防ぐ
            return try await service.countPosts(userId: userId)
        }
        self.logger = logger
        self.sessionLog = sessionLog ?? .shared
        self.attribution = attribution ?? .shared
        self.now = now
        self.timeZone = timeZone
    }

    // MARK: - 判定

    /// 今日の日（"yyyy-MM-dd"）
    private var today: String {
        FirstPostCardRules.dayKey(for: now(), timeZone: timeZone)
    }

    /// カードを出すかを決め直す
    ///
    /// 端末に残した状態だけで「出さない」と決まるときは、サーバーに聞きに行かない（読み取りを増やさない）。
    /// - Parameter userId: ログイン中の uid。ゲスト・未ログインは nil
    func refresh(userId: String?) async {
        self.userId = userId
        guard let userId else {
            isVisible = false
            return
        }

        let record = store.record(for: userId)
        let today = today
        if FirstPostCardRules.isSuppressedLocally(record: record, today: today) {
            isVisible = false
            return
        }

        let postsCount: Int?
        do {
            postsCount = try await fetchPostsCount(userId)
        } catch {
            // 読めないときは出さない（投稿済みの人に誤って出すより安全）。黙って落とさずログに残す
            print("⚠️ 最初の1枚カード: 投稿数を読めませんでした error=\(error.localizedDescription)")
            postsCount = nil
        }

        // 読んでいるあいだに別の利用者に切り替わったら、古い結果は使わない
        guard self.userId == userId else { return }
        // 読んでいるあいだに投稿・×が起きていてもよいよう、状態を読み直してから決める
        isVisible = FirstPostCardRules.shouldShow(
            isSignedIn: true,
            postsCount: postsCount,
            record: store.record(for: userId),
            today: today
        )
    }

    // MARK: - 操作

    /// カードが画面に出た（first_post_card_shown をセッション中・1 日 1 回だけ送る）
    func noteShown() {
        guard isVisible, let userId else { return }
        // 鍵は記録係の中だけで使う（計装には送らない）
        guard sessionLog.markFirst(event: Self.shownEvent, dateKey: today + "#" + userId) else { return }
        logger.logEvent(Self.shownEvent, parameters: nil)
    }

    /// 「今の空を撮る」「写真から選ぶ」が押された
    ///
    /// カードはここでは消さない（投稿タブへ移るのでホームは作り直される。投稿をやめて戻ったらまた出す）。
    /// - Parameter action: 押されたボタン
    func recordTapped(_ action: PostEntryAction) {
        // 押した利用者を覚える（別の利用者の投稿をカード経由と数えないため）
        if let userId {
            attribution.begin(userId: userId)
        }
        logger.logEvent(Self.tappedEvent, parameters: ["action": action.analyticsValue])
    }

    /// ×が押された（今日は出さない。3 回目で以後出さない）
    func dismiss() {
        guard let userId else {
            isVisible = false
            return
        }
        let count = store.recordDismiss(userId: userId, today: today)
        isVisible = false
        logger.logEvent(Self.dismissedEvent, parameters: ["dismiss_count": count])
    }
}
