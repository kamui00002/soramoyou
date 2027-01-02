//
//  SkyScanSystemContinuing.swift ⭐️☁️
//  Soramoyou
//
//  OS の「続ける許可」（BGContinuedProcessingTask・iOS 26 以上）を頼む本物の口（Kiro sky-photo-auto-album タスク23.8・要件17.1・17.4・17.14）
//
//  - 係は OS の型を知らない。ここだけが BackgroundTasks を使う
//  - 登録は使うときに行う（この種類の登録だけは、起動が終わる前でなくてよい。BGTaskScheduler.h）
//  - 同じ ID を 2 回登録すると OS がアプリを落とすので、ID は回ごとに作る
//  - シミュレーターでは断られる（許可が渡らないだけで、判定は今までどおり動く）
//

import BackgroundTasks
import Foundation

/// OS に続ける許可を頼む口
@available(iOS 26.0, *)
struct SkyScanSystemContinuing: SkyScanContinuing {
    /// ID の前半。Info.plist の BGTaskSchedulerPermittedIdentifiers には、これに「*」を付けたものを書く
    nonisolated static let identifierPrefix = "com.yoshidometoru.Soramoyou.skyAlbumScan."

    /// 回ごとに違う ID を作る
    nonisolated static func makeIdentifier() -> String {
        identifierPrefix + UUID().uuidString
    }

    nonisolated init() {}

    func request(
        onGranted: @escaping @MainActor (any SkyScanGrant) -> Void,
        onExpired: @escaping @MainActor () -> Void
    ) -> @MainActor () -> Void {
        let identifier = Self.makeIdentifier()
        let isRegistered = BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { task in
            // 期限切れの受け取りは、ほかの何より先に入れる（入れる前に切れると、知らせが来ず失敗として終わるため）。
            // どのスレッドで呼ばれるかは決まっていないので、主スレッドへ渡し直す
            task.expirationHandler = { @Sendable in
                Task { @MainActor in
                    onExpired()
                }
            }
            guard let continued = task as? BGContinuedProcessingTask else {
                task.setTaskCompleted(success: false)
                return
            }
            let grant = SkyScanSystemGrant(continued)
            // 登録で主スレッドの列を渡しているので、ここは主スレッド
            MainActor.assumeIsolated {
                onGranted(grant)
            }
        }
        guard isRegistered else {
            // Info.plist に ID が無いなど。断られたのと同じ（今までどおり背面で止まる）
            return {}
        }
        // 主スレッドから頼まない（BGTaskScheduler.h の注意）。返事は待たない（要件17.2）
        Task.detached(priority: .userInitiated) {
            await Self.submit(identifier)
        }
        return {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
        }
    }

    /// 頼みを出す。断られても、判定には何も起きない（要件17.2・17.4）
    private nonisolated static func submit(_ identifier: String) async {
        let request = BGContinuedProcessingTaskRequest(
            identifier: identifier,
            title: SkyAlbumCopy.text(.continuingTitle),
            subtitle: SkyAlbumCopy.text(.continuingSubtitle)
        )
        // すぐ走れなければ断ってもらう（順番待ちにすると、判定が終わった後に許可だけが渡り、中身の無い表示が出うる）
        request.strategy = .fail
        do {
            if #available(iOS 27.0, *) {
                try await BGTaskScheduler.shared.submitTaskRequest(request)
            } else {
                try BGTaskScheduler.shared.submit(request)
            }
        } catch {
            #if DEBUG
                // 写真の情報は入らない（OS のエラーの種類だけ）
                print("ℹ️ 続ける許可は断られた: \(error)")
            #endif
        }
    }
}

/// OS から渡された許可
///
/// 進み具合（Progress）はどのスレッドからも書ける。終わりは鍵で 1 回だけにする
@available(iOS 26.0, *)
private final class SkyScanSystemGrant: SkyScanGrant, @unchecked Sendable {
    private let task: BGContinuedProcessingTask
    private let lock = NSLock()
    private var isCompleted = false

    init(_ task: BGContinuedProcessingTask) {
        self.task = task
    }

    func report(done: Int, total: Int) {
        let progress = task.progress
        if progress.totalUnitCount != Int64(total) {
            progress.totalUnitCount = Int64(total)
        }
        progress.completedUnitCount = Int64(done)
    }

    func complete(success: Bool) {
        let isFirst = lock.withLock {
            defer { isCompleted = true }
            return !isCompleted
        }
        if isFirst {
            task.setTaskCompleted(success: success)
        }
    }
}
