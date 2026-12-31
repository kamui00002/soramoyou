//
//  SkyScanContinuation.swift ⭐️
//  Soramoyou
//
//  アプリを離れても、利用者が始めた判定をしばらく続けるための「続ける許可」（Kiro sky-photo-auto-album タスク23.2・要件17.11〜17.13・
//  設計の「続ける許可」の節）
//
//  - 係は OS の型を知らない。OS の許可は、口（SkyScanContinuing・SkyScanGrant）の向こう側に置く（本物は SkyScanSystemContinuing.swift）
//  - 1 回の判定につき SkyScanContinuation を 1 つ作り、「頼んだ → 渡された → 終わった」を持たせる
//  - 終わりを返すのは、渡された許可 1 つにつき 1 回だけ。返し忘れると OS の進み具合の表示が残り、2 回返すと OS の決まりに反する
//  - 済んだ枚数は、判定の側（メインの外）から数えるので、鍵つきの数え役（SkyScanCounter）に分ける
//

import Foundation

// MARK: - 口

/// 渡された許可（OS の札の代わりに持つ。テストでは偽物）
protocol SkyScanGrant: Sendable {
    /// 進み具合。どのスレッドからでも呼べる。すぐ戻り、この中から数え役を呼び返さないこと（数え役の鍵の中で呼ぶため）
    func report(done: Int, total: Int)
    /// 終わりを伝える。何度呼んでも、伝わるのは最初の 1 回だけ
    func complete(success: Bool)
}

/// 続ける許可を頼む口
@MainActor
protocol SkyScanContinuing {
    /// 許可を頼む。すぐ戻る。断られたら何も呼ばない
    /// - Parameters:
    ///   - onGranted: 許可が渡った（多くて 1 回・主スレッド）
    ///   - onExpired: 渡った許可を OS が終わらせた（onGranted の後に多くて 1 回・主スレッド）
    /// - Returns: まだ渡されていない頼みを取り消す口
    func request(
        onGranted: @escaping @MainActor (any SkyScanGrant) -> Void,
        onExpired: @escaping @MainActor () -> Void
    ) -> @MainActor () -> Void
}

/// 何もしない口（iOS 25 以下）。許可は渡らないので、背面に回ったら今までどおり止まる（要件17.4）
struct SkyScanNoContinuing: SkyScanContinuing {
    /// 係の引数の既定値で作れるように、主スレッドに縛らない（中身を持たないので、どこで作っても同じ）
    nonisolated init() {}

    func request(
        onGranted _: @escaping @MainActor (any SkyScanGrant) -> Void,
        onExpired _: @escaping @MainActor () -> Void
    ) -> @MainActor () -> Void {
        {}
    }
}

// MARK: - 済んだ枚数の数え役

/// 1 回の判定の済んだ枚数を数え、許可がある間だけ OS に知らせる（要件17.11）
///
/// 判定の側（スキャンの actor）と係（主スレッド）の両方から触るので、鍵 1 つで守る
final class SkyScanCounter: @unchecked Sendable {
    private let lock = NSLock()
    /// 終えた枚数（許可が渡る前から数える）
    private var done = 0
    /// 対象の枚数（決まるまでは nil。nil の間は知らせない＝0 枚中 0 枚を「終わった」と見せないため）
    private var total: Int?
    /// 知らせる先（渡される前と、終わった後は nil）
    private var grant: (any SkyScanGrant)?
    /// 背面で続けている間か（計測のため・要件17.17）
    private var isInBackground = false
    /// 止める知らせが出た後か（この後に返る写真は途中で捨てた写真なので、背面で判定した分に入れない）
    private var isStopping = false
    /// 背面で続けている間に終えた写真があるか
    private var finishedInBackground = false

    /// 1 枚終えた（スキャンの onPhotoFinished から呼ぶ）
    func photoFinished() {
        lock.withLock {
            done += 1
            if isInBackground, !isStopping {
                finishedInBackground = true
            }
            report()
        }
    }

    /// 背面で続けている間に、1 枚以上終えたか（計測の ran_in_background）
    var ranInBackground: Bool {
        lock.withLock { finishedInBackground }
    }

    /// 背面で続け始めた・前面に戻った
    func setInBackground(_ value: Bool) {
        lock.withLock { isInBackground = value }
    }

    /// 判定に止める知らせを出した（ここから後に返る写真は、背面で判定した分に入れない。元には戻さない）
    func markStopping() {
        lock.withLock { isStopping = true }
    }

    /// 対象の枚数が決まった
    func setTotal(_ value: Int) {
        lock.withLock {
            total = value
            report()
        }
    }

    /// 知らせる先を付ける。付けたときに、ここまでの枚数を 1 回知らせる
    fileprivate func attach(_ grant: any SkyScanGrant) {
        lock.withLock {
            self.grant = grant
            report()
        }
    }

    /// 知らせる先を外す（終わりを返した後に、進み具合を送らないため）
    fileprivate func detach() {
        lock.withLock { grant = nil }
    }

    /// 今の枚数を知らせる。鍵の中で呼ぶ（外で呼ぶと、古い枚数が新しい枚数の後に届いて、進みが戻って見えるため）
    private func report() {
        guard let grant, let total else {
            return
        }
        grant.report(done: done, total: total)
    }
}

// MARK: - 1 回の判定の状態

/// 1 回の判定の「続ける」の状態（頼んだ → 渡された → 終わった）
@MainActor
final class SkyScanContinuation {
    /// 段階。終わった後は、どこへも戻らない
    private enum Phase {
        /// 頼んだ（返事はまだ。断られたときもこのまま）
        case requested
        /// 渡された
        case granted(any SkyScanGrant)
        /// OS が終わらせた。続けてはいけないが、終わりはまだ返していない（保存を終えてから返すため・要件17.6）
        case expired(any SkyScanGrant)
        /// 終わった（遅れて渡された許可に返す答えを持つ）
        case finished(success: Bool)
    }

    /// 済んだ枚数の数え役（スキャンに渡す）
    let counter = SkyScanCounter()
    /// 背面で許可が終わったために、係が判定を止めたか（計測の stopped_by_os の元・要件17.17）
    var isStoppedByExpiry = false
    private var phase = Phase.requested
    /// まだ渡されていない頼みを取り消す口
    private var cancelRequest: (@MainActor () -> Void)?

    /// 続ける許可が今あるか
    var isGranted: Bool {
        if case .granted = phase {
            return true
        }
        return false
    }

    /// 許可を頼む（1 回の判定につき 1 回だけ呼ぶ）
    /// - Parameters:
    ///   - continuing: 許可を頼む口
    ///   - onGranted: 許可が渡った後に呼ぶ（もう終わった回では呼ばない）
    ///   - onExpired: OS が許可を終わらせた後に呼ぶ（もう終わった回では呼ばない）。呼ばれた側が、いつか finish を呼ぶ
    func request(
        from continuing: any SkyScanContinuing,
        onGranted: @escaping @MainActor () -> Void,
        onExpired: @escaping @MainActor () -> Void
    ) {
        // self を強く持つ：回が終わって係が手放した後に渡された許可にも、終わりを返すため（17.13）
        let cancel = continuing.request(
            onGranted: { grant in
                if self.receive(grant) {
                    onGranted()
                }
            },
            onExpired: {
                if self.expire() {
                    onExpired()
                }
            }
        )
        // 頼みの中でもう渡された・終わったなら、取り消す頼みは残っていない
        if case .requested = phase {
            cancelRequest = cancel
        }
    }

    /// この回が終わった。渡されていれば終わりを返し、まだなら頼みを取り消す。2 回目からは何もしない
    /// - Parameter success: 回し終えて、保存もできたか
    func finish(success: Bool) {
        let before = phase
        if case .finished = before {
            return
        }
        phase = .finished(success: success)
        counter.detach()
        let cancel = cancelRequest
        cancelRequest = nil
        switch before {
        case .requested:
            cancel?()
        case let .granted(grant), let .expired(grant):
            grant.complete(success: success)
        case .finished:
            break
        }
    }

    // MARK: - Private Methods

    /// 許可を受け取る。もう終わった回なら、その場で終わりを返す
    /// - Returns: この回で使うなら true
    private func receive(_ grant: any SkyScanGrant) -> Bool {
        switch phase {
        case .requested:
            phase = .granted(grant)
            cancelRequest = nil
            counter.attach(grant)
            return true
        case let .finished(success):
            grant.complete(success: success)
            return false
        case .granted, .expired:
            // 口の約束では来ない。来ても、表示が残らないように終わりを返す
            grant.complete(success: false)
            return false
        }
    }

    /// OS が許可を終わらせた
    /// - Returns: まだ終わっていない回なら true
    private func expire() -> Bool {
        guard case let .granted(grant) = phase else {
            return false
        }
        phase = .expired(grant)
        return true
    }
}
