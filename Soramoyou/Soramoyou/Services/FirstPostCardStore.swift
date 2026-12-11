//
//  FirstPostCardStore.swift ⭐️
//  Soramoyou
//
//  「最初の1枚」カード（まだ投稿していない人をホームの一番上で投稿へ案内するカード）の
//  出す・出さないの決まりと、端末に残す状態（閉じた回数・閉じた日・投稿したか）。
//
//  - 決まり（FirstPostCardRules）は純粋な関数にして、単体テストで日付をまたいだ挙動を確かめられるようにする
//  - 状態は利用者（uid）ごとに UserDefaults へ保存する（同じ端末で別のアカウントに切り替えても混ざらない）
//  - 状態はサーバーに送らない（Firestore のルールもスキーマも変えない）
//

import Foundation

// MARK: - 投稿タブの開き方

/// 投稿タブを「何を開いた状態」で出すか ⭐️
///
/// 「最初の1枚」カードのボタンから、投稿タブへ移ったあとに何を開くかを伝えるのに使う
/// （MainTabView が預かり、PostView が表示されたときに 1 回だけ取り出して実行する）。
enum PostEntryAction: String, Equatable {
    /// 空カメラ（アプリ内カメラ）を開く
    case camera
    /// 写真の選択（ライブラリ）を開く
    case library

    /// 計装（first_post_card_tapped の action）に送る値
    var analyticsValue: String { rawValue }
}

// MARK: - 端末に残す状態

/// 「最初の1枚」カードの、利用者ごとの状態 ⭐️
struct FirstPostCardRecord: Codable, Equatable {
    /// ×で閉じた回数（3 回で以後は出さない）
    var dismissCount: Int = 0
    /// 最後に×で閉じた日（端末の時刻帯での "yyyy-MM-dd"）。その日のあいだは出さない
    var lastDismissedDay: String?
    /// この端末で 1 枚投稿したか（post_completed のあとに立てる）。立ったら二度と出さない
    ///
    /// サーバーの postsCount だけに頼らないのは、投稿の直後は数え直し（recountPostsCount）が
    /// 終わる前にホームへ戻ることがあり、そのあいだ 0 のまま見えてカードがまた出てしまうため。
    var hasPosted: Bool = false
}

// MARK: - 出す・出さないの決まり

/// 「最初の1枚」カードを出すかの決まり（純粋な関数だけ）⭐️
enum FirstPostCardRules {
    /// この回数だけ×で閉じたら、以後は出さない
    static let maxDismissCount = 3

    /// カードを出すか
    /// - Parameters:
    ///   - isSignedIn: ログイン済みか（ゲストは false）
    ///   - postsCount: サーバーの投稿数（`users/{uid}.postsCount`）。読めていないときは nil（＝出さない）
    ///   - record: 端末に残している状態
    ///   - today: 今日の日（`dayKey(for:timeZone:)` の値）
    /// - Returns: 出すなら true
    static func shouldShow(
        isSignedIn: Bool,
        postsCount: Int?,
        record: FirstPostCardRecord,
        today: String
    ) -> Bool {
        // ゲスト・未ログインには出さない
        guard isSignedIn else { return false }
        // 投稿数が読めていない（通信失敗など）ときは出さない。投稿済みの人に誤って出すより安全
        guard let postsCount, postsCount == 0 else { return false }
        // この端末で 1 枚投稿したら二度と出さない
        guard !record.hasPosted else { return false }
        // 3 回閉じたら以後出さない
        guard record.dismissCount < maxDismissCount else { return false }
        // 今日閉じたなら今日は出さない（翌日また出す）
        guard record.lastDismissedDay != today else { return false }
        return true
    }

    /// 端末に残している状態だけで「出さない」と決まるか（決まるならサーバーに投稿数を聞きに行かない）
    /// - Parameters:
    ///   - record: 端末に残している状態
    ///   - today: 今日の日
    /// - Returns: 投稿数が 0 でも出さないなら true
    static func isSuppressedLocally(record: FirstPostCardRecord, today: String) -> Bool {
        !shouldShow(isSignedIn: true, postsCount: 0, record: record, today: today)
    }

    /// 日付を「その日」を表す文字（"yyyy-MM-dd"）にする
    ///
    /// 端末の暦が和暦などでも同じ形になるよう、グレゴリオ暦で数える。時刻帯は端末のもの（その人にとっての「今日」）。
    /// - Parameters:
    ///   - date: 日時
    ///   - timeZone: 時刻帯（既定は端末の時刻帯）
    /// - Returns: 例 "2026-12-06"
    static func dayKey(for date: Date, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

// MARK: - 端末への保存

/// 「最初の1枚」カードの状態を UserDefaults に保存する係 ⭐️
///
/// 本番は `shared`（UserDefaults.standard）、テストはスイート名を分けた UserDefaults を渡す。
final class FirstPostCardStore {
    static let shared = FirstPostCardStore()

    /// 保存先
    private let defaults: UserDefaults
    /// 鍵の頭（後ろに uid を付ける）
    private static let keyPrefix = "firstPostCard.record."

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// 利用者の状態を読む（無ければ初期値）
    /// - Parameter userId: 利用者の uid
    func record(for userId: String) -> FirstPostCardRecord {
        guard let data = defaults.data(forKey: Self.keyPrefix + userId) else {
            return FirstPostCardRecord()
        }
        do {
            return try JSONDecoder().decode(FirstPostCardRecord.self, from: data)
        } catch {
            // 壊れていたら初期値に戻す（カードが 1 回余分に出るだけで、クラッシュはさせない）。黙って捨てずログに残す
            print("⚠️ 最初の1枚カードの状態を読めませんでした error=\(error.localizedDescription)")
            return FirstPostCardRecord()
        }
    }

    /// 利用者の状態を書く
    /// - Parameters:
    ///   - record: 書く状態
    ///   - userId: 利用者の uid
    func save(_ record: FirstPostCardRecord, for userId: String) {
        do {
            let data = try JSONEncoder().encode(record)
            defaults.set(data, forKey: Self.keyPrefix + userId)
        } catch {
            print("⚠️ 最初の1枚カードの状態を保存できませんでした error=\(error.localizedDescription)")
        }
    }

    /// ×で閉じたことを残す
    /// - Parameters:
    ///   - userId: 利用者の uid
    ///   - today: 今日の日（`FirstPostCardRules.dayKey`）
    /// - Returns: 閉じた回数（今回を含む）
    @discardableResult
    func recordDismiss(userId: String, today: String) -> Int {
        var record = record(for: userId)
        record.dismissCount += 1
        record.lastDismissedDay = today
        save(record, for: userId)
        return record.dismissCount
    }

    /// 1 枚投稿したことを残す（以後カードを出さない）
    /// - Parameter userId: 利用者の uid
    func markPosted(userId: String) {
        var record = record(for: userId)
        guard !record.hasPosted else { return }
        record.hasPosted = true
        save(record, for: userId)
    }
}

// MARK: - 計装の引き継ぎ（post_completed.from_first_post_card）

/// 「最初の1枚」カードのボタンから投稿を始めたかを、投稿完了まで覚えておく係 ⭐️
///
/// カードのボタンで立て、新規投稿の `post_completed` を送るときに 1 回だけ取り出して下ろす。
/// アプリが生きている間だけ覚える（端末には残さない）。
///
/// 立てた利用者（uid）も覚え、完了したのが同じ利用者のときだけ true を返す。
/// 同じ起動中に A がカードを押してからサインアウトし、B がログインして投稿しても、B の投稿をカード経由と数えないため。
///
/// ⚠️ 同じ利用者がカードから投稿タブへ移ったあと、いったんやめて別の道（タブバーの「＋」など）から同じ起動中に投稿しても
///    true になる。「カードを押した起動のうちに投稿したか」と読む（PR に書いた確認点）。
@MainActor
final class FirstPostCardAttribution {
    static let shared = FirstPostCardAttribution()

    /// カードのボタンを押した利用者（押していなければ nil）
    private(set) var activeUserId: String?

    /// カードのボタンから投稿を始めたか（利用者を問わない）
    var isActive: Bool { activeUserId != nil }

    init() {}

    /// カードのボタンが押された
    /// - Parameter userId: 押した利用者の uid
    func begin(userId: String) {
        activeUserId = userId
    }

    /// 新規投稿が完了したときに 1 回だけ読む（読んだら利用者を問わず下ろす）
    /// - Parameter userId: 投稿した利用者の uid
    /// - Returns: 同じ利用者がカードのボタンから始めた投稿なら true
    func consume(userId: String) -> Bool {
        defer { activeUserId = nil }
        return activeUserId == userId
    }
}
