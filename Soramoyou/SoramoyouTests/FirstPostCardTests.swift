//
//  FirstPostCardTests.swift ⭐️
//  SoramoyouTests
//
//  「最初の1枚」カード（まだ投稿していない人をホームの一番上で投稿へ案内する）のテスト。
//  - FirstPostCardRules: 出す・出さないの決まり（ログイン・投稿数・×の回数と日・投稿済み）
//  - FirstPostCardStore: 利用者ごとの保存
//  - FirstPostCardViewModel: 判定と計装（first_post_card_shown / tapped / dismissed）
//  - PostViewModel.firstPostCardCompletionFlag: post_completed.from_first_post_card の値
//
//  ⚠️ 期待値は 1 つずつ直に書く（実装の式から期待値を作って比べると、式が間違っていても緑になる）。
//

@testable import Soramoyou
import XCTest

// MARK: - 決まり

final class FirstPostCardRulesTests: XCTestCase {
    private let today = "2026-12-06"

    /// ログイン済み・投稿 0 枚・閉じたことが無い → 出す
    func testShowsForSignedInUserWithNoPosts() {
        XCTAssertTrue(FirstPostCardRules.shouldShow(
            isSignedIn: true, postsCount: 0, record: FirstPostCardRecord(), today: today
        ))
    }

    /// ゲスト・未ログイン → 出さない
    func testHiddenForGuest() {
        XCTAssertFalse(FirstPostCardRules.shouldShow(
            isSignedIn: false, postsCount: 0, record: FirstPostCardRecord(), today: today
        ))
    }

    /// 投稿 1 枚以上 → 出さない
    func testHiddenWhenUserHasPosts() {
        XCTAssertFalse(FirstPostCardRules.shouldShow(
            isSignedIn: true, postsCount: 1, record: FirstPostCardRecord(), today: today
        ))
    }

    /// 投稿数が読めていない（通信失敗など）→ 出さない
    func testHiddenWhenPostsCountUnknown() {
        XCTAssertFalse(FirstPostCardRules.shouldShow(
            isSignedIn: true, postsCount: nil, record: FirstPostCardRecord(), today: today
        ))
    }

    /// この端末で投稿済み（サーバーの数え直しがまだで 0 のまま）→ 出さない
    func testHiddenAfterPostedEvenIfServerCountIsStillZero() {
        let record = FirstPostCardRecord(dismissCount: 0, lastDismissedDay: nil, hasPosted: true)
        XCTAssertFalse(FirstPostCardRules.shouldShow(
            isSignedIn: true, postsCount: 0, record: record, today: today
        ))
    }

    /// 今日×で閉じた → 今日は出さない
    func testHiddenOnTheDayItWasDismissed() {
        let record = FirstPostCardRecord(dismissCount: 1, lastDismissedDay: "2026-12-06", hasPosted: false)
        XCTAssertFalse(FirstPostCardRules.shouldShow(
            isSignedIn: true, postsCount: 0, record: record, today: today
        ))
    }

    /// 昨日×で閉じた → 今日はまた出す
    func testShowsAgainTheNextDay() {
        let record = FirstPostCardRecord(dismissCount: 1, lastDismissedDay: "2026-12-05", hasPosted: false)
        XCTAssertTrue(FirstPostCardRules.shouldShow(
            isSignedIn: true, postsCount: 0, record: record, today: today
        ))
    }

    /// 2 回閉じた（前の日）→ まだ出す
    func testShowsAfterTwoDismissals() {
        let record = FirstPostCardRecord(dismissCount: 2, lastDismissedDay: "2026-12-05", hasPosted: false)
        XCTAssertTrue(FirstPostCardRules.shouldShow(
            isSignedIn: true, postsCount: 0, record: record, today: today
        ))
    }

    /// 3 回閉じた → 日が変わっても以後出さない
    func testHiddenForeverAfterThreeDismissals() {
        let record = FirstPostCardRecord(dismissCount: 3, lastDismissedDay: "2026-11-01", hasPosted: false)
        XCTAssertFalse(FirstPostCardRules.shouldShow(
            isSignedIn: true, postsCount: 0, record: record, today: today
        ))
    }

    /// 日の文字は端末の時刻帯で決まる（東京の 0 時を過ぎたら翌日）
    func testDayKeyUsesGivenTimeZone() throws {
        let tokyo = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        // 2026-12-05 15:30 UTC = 2026-12-06 00:30 東京
        let date = Date(timeIntervalSince1970: 1_796_484_600)
        XCTAssertEqual(FirstPostCardRules.dayKey(for: date, timeZone: tokyo), "2026-12-06")
        XCTAssertEqual(FirstPostCardRules.dayKey(for: date, timeZone: TimeZone(identifier: "UTC")!), "2026-12-05")
    }
}

// MARK: - 保存

final class FirstPostCardStoreTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "FirstPostCardStoreTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    /// 何も保存していない → 初期値
    func testRecordDefaultsToEmpty() {
        let store = FirstPostCardStore(defaults: defaults)
        XCTAssertEqual(store.record(for: "uid-a"), FirstPostCardRecord())
    }

    /// 閉じるたびに回数が 1 ずつ増え、日が残る
    func testRecordDismissIncrementsCountAndKeepsDay() {
        let store = FirstPostCardStore(defaults: defaults)
        XCTAssertEqual(store.recordDismiss(userId: "uid-a", today: "2026-12-05"), 1)
        XCTAssertEqual(store.recordDismiss(userId: "uid-a", today: "2026-12-06"), 2)
        let record = store.record(for: "uid-a")
        XCTAssertEqual(record.dismissCount, 2)
        XCTAssertEqual(record.lastDismissedDay, "2026-12-06")
    }

    /// 投稿済みの印が残る
    func testMarkPostedPersists() {
        let store = FirstPostCardStore(defaults: defaults)
        store.markPosted(userId: "uid-a")
        XCTAssertTrue(FirstPostCardStore(defaults: defaults).record(for: "uid-a").hasPosted)
    }

    /// 利用者ごとに分かれる（同じ端末で別のアカウントに切り替えても混ざらない）
    func testRecordsAreSeparatedPerUser() {
        let store = FirstPostCardStore(defaults: defaults)
        store.recordDismiss(userId: "uid-a", today: "2026-12-06")
        store.markPosted(userId: "uid-a")
        XCTAssertEqual(store.record(for: "uid-b"), FirstPostCardRecord())
    }
}

// MARK: - ViewModel

@MainActor
final class FirstPostCardViewModelTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var store: FirstPostCardStore!
    private var logger: FirstPostCardEventLoggerStub!
    private var attribution: FirstPostCardAttribution!
    /// 2026-12-06 03:00 UTC（UTC で日を数える）
    private var currentDate = Date(timeIntervalSince1970: 1_796_526_000)

    override func setUp() async throws {
        try await super.setUp()
        suiteName = "FirstPostCardViewModelTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        store = FirstPostCardStore(defaults: defaults)
        logger = FirstPostCardEventLoggerStub()
        attribution = FirstPostCardAttribution()
        currentDate = Date(timeIntervalSince1970: 1_796_526_000)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
        try await super.tearDown()
    }

    /// テスト用の VM（投稿数と、投稿数を読んだ回数を差し替える）
    private func makeViewModel(
        postsCount: Int = 0,
        fetchError: Error? = nil,
        fetchCounter: FetchCounter = FetchCounter()
    ) -> FirstPostCardViewModel {
        FirstPostCardViewModel(
            store: store,
            fetchPostsCount: { _ in
                await fetchCounter.increment()
                if let fetchError { throw fetchError }
                return postsCount
            },
            logger: logger,
            sessionLog: DailyPickSessionLog(),
            attribution: attribution,
            now: { [unowned self] in self.currentDate },
            timeZone: TimeZone(identifier: "UTC")!
        )
    }

    /// ログイン済み・投稿 0 枚 → 出す
    func testVisibleForSignedInUserWithNoPosts() async {
        let viewModel = makeViewModel(postsCount: 0)
        await viewModel.refresh(userId: "uid-a")
        XCTAssertTrue(viewModel.isVisible)
    }

    /// 投稿 1 枚以上 → 出さない
    func testHiddenWhenUserHasPosts() async {
        let viewModel = makeViewModel(postsCount: 3)
        await viewModel.refresh(userId: "uid-a")
        XCTAssertFalse(viewModel.isVisible)
    }

    /// ゲスト（uid なし）→ 出さない・投稿数を読みに行かない
    func testHiddenForGuestWithoutFetching() async {
        let counter = FetchCounter()
        let viewModel = makeViewModel(fetchCounter: counter)
        await viewModel.refresh(userId: nil)
        XCTAssertFalse(viewModel.isVisible)
        let count = await counter.value
        XCTAssertEqual(count, 0)
    }

    /// 投稿数が読めない → 出さない
    func testHiddenWhenFetchFails() async {
        let viewModel = makeViewModel(fetchError: NSError(domain: "test", code: 1))
        await viewModel.refresh(userId: "uid-a")
        XCTAssertFalse(viewModel.isVisible)
    }

    /// 投稿済みの印がある → 出さない・投稿数を読みに行かない
    func testHiddenAfterPostedWithoutFetching() async {
        store.markPosted(userId: "uid-a")
        let counter = FetchCounter()
        let viewModel = makeViewModel(fetchCounter: counter)
        await viewModel.refresh(userId: "uid-a")
        XCTAssertFalse(viewModel.isVisible)
        let count = await counter.value
        XCTAssertEqual(count, 0)
    }

    /// ×で閉じる → 隠れて、dismissed が回数つきで届く。同じ日に開き直しても出ない
    func testDismissHidesForTheDayAndLogsCount() async {
        let viewModel = makeViewModel()
        await viewModel.refresh(userId: "uid-a")
        viewModel.dismiss()

        XCTAssertFalse(viewModel.isVisible)
        XCTAssertEqual(logger.events.last?.name, "first_post_card_dismissed")
        XCTAssertEqual(logger.events.last?.parameters?["dismiss_count"] as? Int, 1)

        // 同じ日にホームを開き直す（ホームは作り直されるので VM も新しい）
        let reopened = makeViewModel()
        await reopened.refresh(userId: "uid-a")
        XCTAssertFalse(reopened.isVisible)
    }

    /// ×で閉じた翌日 → また出す
    func testShowsAgainNextDayAfterDismiss() async {
        let viewModel = makeViewModel()
        await viewModel.refresh(userId: "uid-a")
        viewModel.dismiss()

        currentDate = currentDate.addingTimeInterval(24 * 60 * 60)
        let nextDay = makeViewModel()
        await nextDay.refresh(userId: "uid-a")
        XCTAssertTrue(nextDay.isVisible)
    }

    /// 3 回閉じる（毎日 1 回ずつ）→ 以後出さない。3 回目の dismiss_count は 3
    func testHiddenForeverAfterThirdDismiss() async {
        for _ in 0 ..< 3 {
            let viewModel = makeViewModel()
            await viewModel.refresh(userId: "uid-a")
            XCTAssertTrue(viewModel.isVisible)
            viewModel.dismiss()
            currentDate = currentDate.addingTimeInterval(24 * 60 * 60)
        }
        XCTAssertEqual(logger.events.last?.parameters?["dismiss_count"] as? Int, 3)

        let afterThird = makeViewModel()
        await afterThird.refresh(userId: "uid-a")
        XCTAssertFalse(afterThird.isVisible)
    }

    /// 表示の計装は、ホームを作り直しても（同じ記録係なら）同じ日に 1 回だけ
    func testShownLoggedOncePerDayPerSession() async {
        let sessionLog = DailyPickSessionLog()
        func make() -> FirstPostCardViewModel {
            FirstPostCardViewModel(
                store: store,
                fetchPostsCount: { _ in 0 },
                logger: logger,
                sessionLog: sessionLog,
                attribution: attribution,
                now: { [unowned self] in self.currentDate },
                timeZone: TimeZone(identifier: "UTC")!
            )
        }

        let first = make()
        await first.refresh(userId: "uid-a")
        first.noteShown()
        first.noteShown()

        let second = make()
        await second.refresh(userId: "uid-a")
        second.noteShown()

        XCTAssertEqual(logger.events.filter { $0.name == "first_post_card_shown" }.count, 1)
    }

    /// 出していないときは表示の計装を送らない
    func testShownNotLoggedWhenHidden() async {
        let viewModel = makeViewModel(postsCount: 2)
        await viewModel.refresh(userId: "uid-a")
        viewModel.noteShown()
        XCTAssertTrue(logger.events.isEmpty)
    }

    /// ボタン → tapped が action つきで届き、投稿完了までの印が立つ
    func testTappedLogsActionAndBeginsAttribution() async {
        let viewModel = makeViewModel()
        await viewModel.refresh(userId: "uid-a")

        viewModel.recordTapped(.camera)
        XCTAssertEqual(logger.events.last?.name, "first_post_card_tapped")
        XCTAssertEqual(logger.events.last?.parameters?["action"] as? String, "camera")
        XCTAssertEqual(attribution.activeUserId, "uid-a")

        viewModel.recordTapped(.library)
        XCTAssertEqual(logger.events.last?.parameters?["action"] as? String, "library")
    }
}

// MARK: - post_completed.from_first_post_card

@MainActor
final class FirstPostCardCompletionFlagTests: XCTestCase {
    /// カードから始めた新規投稿 → true。印は下りる（次の投稿は false）
    func testNewPostFromCardIsTrueOnce() {
        let attribution = FirstPostCardAttribution()
        attribution.begin(userId: "uid-a")
        XCTAssertTrue(PostViewModel.firstPostCardCompletionFlag(isReedit: false, userId: "uid-a", attribution: attribution))
        XCTAssertFalse(PostViewModel.firstPostCardCompletionFlag(isReedit: false, userId: "uid-a", attribution: attribution))
    }

    /// カードを通らない新規投稿 → false
    func testNewPostWithoutCardIsFalse() {
        let attribution = FirstPostCardAttribution()
        XCTAssertFalse(PostViewModel.firstPostCardCompletionFlag(isReedit: false, userId: "uid-a", attribution: attribution))
    }

    /// 再編集 → false。印は下ろさない（後の新規投稿で true になる）
    func testReeditIsFalseAndKeepsAttribution() {
        let attribution = FirstPostCardAttribution()
        attribution.begin(userId: "uid-a")
        XCTAssertFalse(PostViewModel.firstPostCardCompletionFlag(isReedit: true, userId: "uid-a", attribution: attribution))
        XCTAssertTrue(attribution.isActive)
        XCTAssertTrue(PostViewModel.firstPostCardCompletionFlag(isReedit: false, userId: "uid-a", attribution: attribution))
    }

    /// A がカードを押し、同じ起動中に B が投稿 → false。印は下りる（あとで A が投稿しても false）
    func testDifferentUserIsFalseAndClearsAttribution() {
        let attribution = FirstPostCardAttribution()
        attribution.begin(userId: "uid-a")
        XCTAssertFalse(PostViewModel.firstPostCardCompletionFlag(isReedit: false, userId: "uid-b", attribution: attribution))
        XCTAssertFalse(attribution.isActive)
        XCTAssertFalse(PostViewModel.firstPostCardCompletionFlag(isReedit: false, userId: "uid-a", attribution: attribution))
    }
}

// MARK: - Test Doubles

/// 計装を記録するだけの偽物
private final class FirstPostCardEventLoggerStub: FirstPostCardEventLogging {
    struct Event {
        let name: String
        let parameters: [String: Any]?
    }

    private(set) var events: [Event] = []

    func logEvent(_ name: String, parameters: [String: Any]?) {
        events.append(Event(name: name, parameters: parameters))
    }
}

/// 投稿数を読んだ回数を数える（読み取りを増やしていないかを確かめる）
private actor FetchCounter {
    private(set) var value = 0

    func increment() {
        value += 1
    }
}
