//
//  SkyAlbumScreenAwake.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムで、写真を判定している間だけ、画面が自動で消えないようにする
//  （Kiro sky-photo-auto-album・D11 の補足。2026-12-28 に利用者が選んだ）
//
//  - なぜ要るか：アプリが背面に回ると判定は止まる（D11）。自動ロックで画面が消えても背面に回るので、
//    写真が多い人は、見ているだけで止まり、何度も「再開」を押すことになる
//  - 係（SkyAlbumCoordinator）の状態だけを見る。スキャンの本体は変えない。そらもようの中のどの画面にいても効く
//  - 効かないもの：利用者が自分で画面を消す・ほかのアプリやホーム画面に移る（どちらも、今までどおり止まる）
//

import Combine
import UIKit

/// 判定の間だけ、自動ロックで画面が消えないようにする係
@MainActor
final class SkyAlbumScreenAwake {
    /// 本番の 1 つ（本番の係を組むときに、その状態を見始める）
    static let shared = SkyAlbumScreenAwake()

    /// 値を書く口（true で、自動では消えなくなる。テストでは偽物）
    private let write: @MainActor (Bool) -> Void
    /// 状態の購読
    private var subscription: AnyCancellable?

    /// - Parameter write: 値を書く口（既定は UIApplication の isIdleTimerDisabled）
    init(write: @escaping @MainActor (Bool) -> Void = { UIApplication.shared.isIdleTimerDisabled = $0 }) {
        self.write = write
    }

    /// 係の状態を見始める（変わったときだけ書く）
    ///
    /// 最初に判定が始まるまでは何も書かない（起動しただけで、ほかの部品が決めた値を上書きしないため）
    /// - Parameter states: 係の状態の流れ（`$state`。主スレッドで届く）
    func follow(_ states: some Publisher<SkyAlbumFeatureState, Never>) {
        subscription = states
            .map(Self.keepsAwake)
            .removeDuplicates()
            .drop { !$0 }
            .sink { [write] isJudging in
                write(isJudging)
            }
    }

    /// この状態の間、画面を消さないか（判定を続けている間だけ）
    ///
    /// 温度が高くて一時止めている間は含めない（画面を点けたままだと冷めにくいため。Claude が決めた）
    /// - Parameter state: 係の状態
    /// - Returns: 消さないなら true
    static func keepsAwake(_ state: SkyAlbumFeatureState) -> Bool {
        guard case let .scanning(progress) = state else {
            return false
        }
        return progress.phase == .running
    }
}
