//
//  SkyAlbumDiffTrigger.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの差分スキャンを、アプリの起動と復帰から始める引き金（Kiro sky-photo-auto-album タスク20.1 の段 4）
//

import Foundation
import UIKit

/// 差分スキャンの引き金
///
/// - 起動したときと、裏へ回ってから戻ったときだけ、3 秒待ってから差分スキャンを始める。
///   コントロールセンターを引いて戻っただけ（裏へ回っていない）では始めない
/// - 本機能がオンか・許可があるかは、ここでは見ない。始めた差分スキャンが、係（SkyAlbumCoordinator）の門で止まる
@MainActor
final class SkyAlbumDiffTrigger {
    /// アプリが使う引き金
    static let shared = SkyAlbumDiffTrigger(notificationCenter: .default) {
        SkyAlbumCoordinator.shared.startDiffScan()
    }

    /// 前に出てから差分スキャンを始めるまでの待ち（秒）。起動と復帰の直後の、画面の表示や通信と重ねないため
    static let delay: TimeInterval = 3

    private let sleep: @Sendable (TimeInterval) async throws -> Void
    private let start: @MainActor () -> Task<Void, Never>
    /// 次に前に出たとき、差分スキャンを始めるか（最初は起動の分で立っている。始める番になったら下ろし、裏へ回ったら立て直す）
    private var needsDiff = true
    /// 待っている（または始めた後の）Task
    private var waiting: Task<Void, Never>?

    /// - Parameters:
    ///   - notificationCenter: 裏へ回った知らせの係（本番は .default。係と同じ物を使う）
    ///   - sleep: 待ち方（秒）。テストで差し替える
    ///   - start: 差分スキャンの始め方。返す Task は差分スキャンの終わりまで待つ物
    init(
        notificationCenter: NotificationCenter,
        sleep: @escaping @Sendable (TimeInterval) async throws -> Void = { seconds in
            try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
        },
        start: @escaping @MainActor () -> Task<Void, Never>
    ) {
        self.sleep = sleep
        self.start = start
        // 裏へ回ったことは、画面の scenePhase でなく、係が差分スキャンを止めるのと同じ知らせで受ける
        // （別々の知らせだと、係が止める知らせを受けた後に待ちが切れて、止める知らせの来ない差分スキャンが裏で始まりうるため）。
        // 本番の引き金はアプリが終わるまで生きるので、受け取りは外さない（自分は弱く持つ）
        _ = notificationCenter.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil
        ) { [weak self] _ in
            // UIApplication はこの知らせを主スレッドで送る。queue: nil なので、送ったスレッド（主スレッド）のままここに来る
            MainActor.assumeIsolated {
                self?.handleEnteredBackground()
            }
        }
    }

    /// アプリが前に出た。始める番なら、待ってから差分スキャンを始める（すぐ戻る）
    /// - Returns: 差分スキャンの終わりまで待つ Task（本番は待たない。テストはこれで終わりを待つ）。始める番でなければ nil
    @discardableResult
    func handleBecameActive() -> Task<Void, Never>? {
        guard needsDiff else {
            return nil
        }
        needsDiff = false
        let task = Task { [sleep, start] in
            try? await sleep(Self.delay)
            // 待つ間に裏へ回っていたら始めない（次に戻ったときに、また待つ所からやり直す）
            guard !Task.isCancelled else {
                return
            }
            await start().value
        }
        waiting = task
        return task
    }

    /// アプリが裏へ回った。次に戻ったときの分を立て直し、待っている分を取り消す
    /// （もう始まった差分スキャンを止めるのは係。係も同じ知らせを受ける）
    private func handleEnteredBackground() {
        needsDiff = true
        waiting?.cancel()
        waiting = nil
    }
}
