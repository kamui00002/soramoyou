//
//  SkyGazeAdFlags.swift
//  Soramoyou
//
//  「空を仰ぐ」の広告カードを、アプリを更新せずに止める・間隔を変えるための、2 つのフラグを読む部品 ⭐️☁️
//  （要件 15 の 9〜12・19。sky-gaze の design.md「間隔とフラグ」）
//
//  PostHog に触るのは LoggingService の薄い口だけ。試験では、読む処理・読み直す処理・時計・保存先を偽物に替える。
//
//  前に読めた値を自分で保存する理由:
//  ログアウトで呼ぶ PostHog の `reset()` は、SDK が覚えているフラグを消す。SDK 任せだと、読み直すまでの間、
//  止めたはずの広告が出てしまうため。
//

import Combine
import Foundation

/// 広告カードの 2 つのフラグ ⭐️☁️
@MainActor
final class SkyGazeAdFlags {
    // MARK: - Constants

    /// オンなら広告カードを止める
    static let stopKey = "sky-gaze-ads-off"
    /// ペイロードで間隔を変える
    static let spacingKey = "sky-gaze-ads-config"
    /// 前に読んでからこの秒数たっていたら、画面を開いたときに読み直す（1 時間）
    static let reloadInterval: TimeInterval = 60 * 60

    private static let storedStopKey = "skyGazeAds.isStopped"
    private static let storedFirstAfterKey = "skyGazeAds.firstAfter"
    private static let storedIntervalKey = "skyGazeAds.interval"

    /// アプリで使う 1 つ（会員のタブとゲストのタブで共有する）
    static let shared = SkyGazeAdFlags(
        read: { LoggingService.shared.featureFlag($0) },
        reload: { LoggingService.shared.reloadFeatureFlags() },
        didLoad: LoggingService.featureFlagsDidLoad
    )

    // MARK: - Properties

    /// 広告カードが止められているか
    private(set) var isStopped: Bool
    /// 今の間隔（使う側は、巡の始まりに 1 回だけ読む）
    private(set) var spacing: SkyGazeAdSpacing
    /// `isStopped` が変わった（変わり終えた後に知らせる）
    let stopChanges = PassthroughSubject<Void, Never>()

    /// フラグを 1 つ読む（届いていなければ nil）
    private let read: @MainActor (String) -> FeatureFlagValue?
    private let reload: @MainActor () -> Void
    private let defaults: UserDefaults
    private let now: @MainActor () -> Date
    /// 最後に読んだ（読み直しを頼んだ）時刻。始まりは、SDK が起動時に自分で読むので、作った時刻にする
    private var lastLoadedAt: Date
    private var cancellable: AnyCancellable?

    // MARK: - Initialization

    /// - Parameter didLoad: フラグの読み込みが終わった知らせの名前（SDK は、失敗したときも、メインで知らせる）
    init(
        read: @escaping @MainActor (String) -> FeatureFlagValue?,
        reload: @escaping @MainActor () -> Void,
        didLoad: Notification.Name,
        notificationCenter: NotificationCenter = .default,
        defaults: UserDefaults = .standard,
        now: @escaping @MainActor () -> Date = { Date() }
    ) {
        self.read = read
        self.reload = reload
        self.defaults = defaults
        self.now = now
        lastLoadedAt = now()
        isStopped = defaults.bool(forKey: Self.storedStopKey)
        // 保存した値も、届いた値と同じ決まり（下限・既定）に通す
        spacing = SkyGazeAdSpacing(payload: [
            "first_after": defaults.integer(forKey: Self.storedFirstAfterKey),
            "interval": defaults.integer(forKey: Self.storedIntervalKey),
        ])
        cancellable = notificationCenter.publisher(for: didLoad)
            .sink { [weak self] _ in
                // SDK はメインで知らせる。もし違ったら、黙って進まずその場で止まる
                MainActor.assumeIsolated {
                    self?.apply()
                }
            }
        // ここが作られる前に読み終わっていた分を拾う
        apply()
    }

    // MARK: - 読み直す

    /// 画面を開いた・戻った。前に読んでから 1 時間たっていれば読み直す
    func reloadIfNeeded() {
        let age = now().timeIntervalSince(lastLoadedAt)
        // 端末の時計が戻されて負になったら、いつ読んだか分からないので読み直す
        guard age < 0 || age >= Self.reloadInterval else { return }
        // 圏外で読めなくても、次は 1 時間後（開くたびに頼み続けないため）
        lastLoadedAt = now()
        reload()
    }

    // MARK: - Private Methods

    /// 届いているフラグを反映する
    ///
    /// ⚠️ PostHog は、無効にしたフラグを `false` でなく「無い」で返す（サーバーが返事から外す）。1 つだけを見ると、
    ///    「無効に戻した」と「読めなかった」を区別できず、一度止めた広告が戻らなくなる。
    ///    そこで 2 つを組で見て、どちらかが届いていれば読めたとみなし、無い方は「無効」とする。両方とも無ければ、前の値のまま。
    private func apply() {
        let stop = read(Self.stopKey)
        let config = read(Self.spacingKey)
        guard stop != nil || config != nil else { return }

        spacing = SkyGazeAdSpacing(payload: config?.payload)
        defaults.set(spacing.firstAfter, forKey: Self.storedFirstAfterKey)
        defaults.set(spacing.interval, forKey: Self.storedIntervalKey)

        let wasStopped = isStopped
        isStopped = stop?.isEnabled ?? false
        defaults.set(isStopped, forKey: Self.storedStopKey)
        if isStopped != wasStopped {
            stopChanges.send()
        }
    }
}
