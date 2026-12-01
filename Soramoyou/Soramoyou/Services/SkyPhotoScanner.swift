//
//  SkyPhotoScanner.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムのスキャン（Kiro sky-photo-auto-album タスク11.2・タスク11.3・設計の「スキャン」の節）
//
//  - 渡された対象（規則が決めた並び・要件5.13 の新しい順）を、決まった枚数ずつの窓に分けて判定し、
//    窓ごとに 1 回まとめて記録へ保存する（要件12.2）。同時に判定する数と、まとめて保存する数は SkyScanPolicy で決める
//  - 持つのは、読み取りの口・判定・記録の口の 3 つだけ。アルバムの口も PhotoKit も持たないので、
//    アルバムと写真のどちらにも書けない（要件5.10。型で守る）
//  - 画像は 1 枚を判定する処理の中だけで持つ。保存する記録の型に画像の欄は無く、ファイルにも書き出さない（要件12.8）
//  - 通信の状態は受け取らず、見ない（要件6.6。取り出しはタスク8.3 の窓口が通信なしで行う）
//  - 窓の全部の写真に結果（判定済みか未処理）が付く。取り出せない写真と判定器が投げた写真は、理由を付けた未処理にし、
//    止めずにほかの写真の判定を続ける（要件6.2・6.3。タスク11.3・2026-12-01 の利用者の決定）。理由の写し方は：
//    端末に無い → iCloudOnly ／ 許可の不足 → permissionChanged（止めるのはタスク11.4）／
//    そのほかの取り出しの失敗 → loadFailed ／ 判定器が投げた → loadFailed。途中で止まった（interrupted）はタスク11.4 で使う
//  - 判定の結果は、窓を判定し終えた直後にその窓の全部の写真の記録を 1 回だけ読み、規則の mergeJudgement（タスク10.3）で合わせる。
//    除外と追加済み・確認の選択を変えない（要件10.8）。スキャン中に確認の画面や出口が書いた関係を、古い値で戻さないため
//  - 判定済みの記録に未処理が来たときは書かない（規則が記録をそのまま返すので、同じ記録を書き直さない）。
//    未処理→未処理（理由と時刻が今のものになる）と、記録の無い写真の未処理（新しい未処理の記録）は書く
//  - 書く記録が無い窓は保存しない（読みはする。読まないと書くかどうかが分からない）。進み具合は窓ごとに 1 回流す
//  - 未処理の件数は、この回の結果から理由ごとに数える（判定済みの記録のまま残った写真も、この回の未処理として数える）。
//    完了のときは「判定した数＋未処理の合計＝総数」になる（要件5.4・6.4）
//  - 対象は選ばない（規則の scanTargets・rescanTargets が決める）。ライブラリも読み直さず、
//    渡された並びを 1 回回し終えたら completed を流す（判定済みの写真が取り出せずに前の判定のまま残っても、回り続けない）
//  - 記録の口が投げたら、その場で stopped(そのエラー) を流して終える。前の窓の保存は残る（2026-11-30 の利用者の決定）
//  - 端末の状態・中断・一時停止・停止は、タスク11.4 で足す（空の形を置かない）
//  - ログは出さない（写真の識別子を補間しないため・要件14.6）
//

import Foundation

// MARK: - 進み具合

/// スキャンの段階（設計の SkyScanPhase のうち、タスク11.2 で使うもの）。
/// 一時停止の 2 つ（pausedByUser・pausedThermal）は、タスク11.4 で足す
enum SkyScanPhase: Equatable, Sendable {
    /// 判定を続けている（窓 1 つを終えるたびに流す。保存の無い窓でも流す・タスク11.3）
    case running
    /// 渡された対象を回し終えた
    case completed
    /// 止まった。記録の口が投げたときは、そのエラー（本機能のエラーに直したもの）
    case stopped(SkyAlbumError?)
}

/// スキャンの進み具合（設計どおり）
///
/// - total は渡された対象の数。judged・sky・hold・nonSky は、判定できて記録に保存できた写真だけを数える
/// - pending（未処理の件数・理由ごと）は、この回の結果から数える（要件5.4・6.4・タスク11.3）。
///   判定済みの記録のまま残った写真（書かない写真）も、この回の未処理として数える。1 件以上の理由だけを入れる（0 件の鍵は入れない）
/// - 完了のときは「judged＋pending の合計＝total」になる
struct SkyScanProgress: Equatable, Sendable {
    var kind: SkyScanKind
    var total: Int
    var judged: Int
    var sky: Int
    var hold: Int
    var nonSky: Int
    var pending: [SkyPendingReason: Int]
    var phase: SkyScanPhase
}

// MARK: - スキャン

/// 写真を少しずつ判定して、記録に保存するスキャン（タスク11.2・タスク11.3）
actor SkyPhotoScanner {
    // MARK: - Properties

    /// 写真ライブラリを読む口（画像を取り出すだけに使う。アルバムの口は持たない・要件5.10）
    private let reader: any SkyPhotoLibraryReading
    /// 判定（版つきの結果を返す）
    private let classifier: any SkyPhotoClassifying
    /// 端末の記録
    private let store: any SkyAlbumRecordStoring
    /// 同時に判定する数・まとめて保存する数・縮小版を許すか（要件12.2・D14・D15）
    private let policy: SkyScanPolicy
    /// 記録を書き換える時刻を読む時計（テストでは止まった時計に替える）
    private let now: @Sendable () -> Date

    // MARK: - Init

    /// - Parameters:
    ///   - reader: 写真ライブラリを読む口
    ///   - classifier: 判定
    ///   - store: 端末の記録
    ///   - policy: スキャンの進め方
    ///   - now: 記録を書き換える時刻を読む時計（mergeJudgement の at に渡す）。
    ///     既定はクロージャで包む（`Date.init` をそのまま渡すと @Sendable への変換の警告が出るため）
    init(
        reader: any SkyPhotoLibraryReading,
        classifier: any SkyPhotoClassifying,
        store: any SkyAlbumRecordStoring,
        policy: SkyScanPolicy,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.reader = reader
        self.classifier = classifier
        self.store = store
        self.policy = policy
        self.now = now
    }

    // MARK: - スキャンを始める

    /// 渡された対象を判定して記録に保存し、進み具合を流す
    ///
    /// - 窓（policy.commitEvery 枚ずつ）を終えるたびに running を 1 回流し（保存の無い窓でも流す）、最後に completed を流す
    /// - 取り出せない写真・判定器が投げた写真は未処理にして続ける（止めない・タスク11.3）
    /// - 記録の口が投げたら stopped(そのエラー) を流して終える。前の窓の保存は残る
    /// - 流れを読むのをやめても、スキャンは止まらない（止め方はタスク11.4）
    /// - Parameters:
    ///   - kind: スキャンの種類（進み具合にそのまま載せる）
    ///   - targets: 判定する写真（規則が決めた並び。この並びのまま判定する）
    /// - Returns: 進み具合の流れ（終わると閉じる）
    func start(kind: SkyScanKind, targets: [SkyPhotoID]) -> AsyncStream<SkyScanProgress> {
        AsyncStream { continuation in
            Task {
                await self.run(kind: kind, targets: targets, continuation: continuation)
            }
        }
    }

    // MARK: - Private Methods

    /// 1 枚の結果（写真と、判定済みか未処理の結果）
    private struct PhotoOutcome {
        let id: SkyPhotoID
        let outcome: SkyJudgeOutcome
    }

    /// 数え上げ（窓を読めて、要るなら保存できた後で数える）
    private struct Tally {
        let kind: SkyScanKind
        let total: Int
        var judged = 0
        var sky = 0
        var hold = 0
        var nonSky = 0
        /// 未処理の件数（理由ごと）。数えるときに足すので、1 件以上の理由だけが入る
        var pending: [SkyPendingReason: Int] = [:]

        /// 1 枚の結果を数える
        /// - 判定済みは、判定した数と区分に数える
        /// - 未処理は、理由ごとに数える。判定済みの記録のまま残った写真（書かない写真）も、
        ///   この回の未処理として数える（記録から数えると、前の判定のまま残った写真が入らないため。タスク11.2 からの申し送り①）
        mutating func count(_ outcome: SkyJudgeOutcome) {
            switch outcome {
            case let .judged(classification, _):
                judged += 1
                switch classification.verdict {
                case .sky:
                    sky += 1
                case .hold:
                    hold += 1
                case .nonSky:
                    nonSky += 1
                }
            case let .pending(reason):
                pending[reason, default: 0] += 1
            }
        }

        /// 今の数で進み具合を作る
        func progress(_ phase: SkyScanPhase) -> SkyScanProgress {
            SkyScanProgress(
                kind: kind, total: total, judged: judged, sky: sky, hold: hold, nonSky: nonSky,
                pending: pending, phase: phase
            )
        }
    }

    /// スキャンの本体。窓ごとに「判定 → その窓の記録を読む → 合わせる → （書く記録があれば）1 回保存 → 数える → running」を繰り返す
    private func run(
        kind: SkyScanKind,
        targets: [SkyPhotoID],
        continuation: AsyncStream<SkyScanProgress>.Continuation
    ) async {
        // どの道で終わっても流れを閉じる（閉じないと、読む側が待ち続ける）
        defer { continuation.finish() }

        var tally = Tally(kind: kind, total: targets.count)
        for window in Self.windows(of: targets, size: policy.commitEvery) {
            // 窓の全部の写真に結果（判定済みか未処理）が付く。窓の並びのまま
            let photos = await judge(window)

            // 窓を判定し終えた直後に、窓の全部の写真の記録を 1 回だけ読む（途中で書かれた除外・追加済みを戻さないため）。
            // 未処理だけの窓でも読む（今の記録が判定済みかどうかで、書くかどうかが決まるため）
            let current: [SkyPhotoRecord]
            do {
                current = try await store.records(.ids(Set(photos.map(\.id))))
            } catch {
                // 読めない記録を空として合わせると、除外と追加済みを消してしまうので、その場で止める（その窓は数えない）
                continuation.yield(tally.progress(.stopped(Self.featureError(error, otherwise: .storeUnreadable))))
                return
            }
            let index = Dictionary(current.map { ($0.id, $0) }, uniquingKeysWith: { _, later in later })

            // 合わせる（関係と確認の選択は規則が保つ・タスク10.3）。時刻は窓ごとに 1 回読む
            let date = now()
            var upserts: [SkyPhotoRecord] = []
            for photo in photos {
                // 判定済みの記録に未処理が来たら書かない（規則は記録をそのまま返すので、同じ記録を書き直さない。
                // タスク11.2 からの申し送り③）
                if Self.keepsJudgedRecord(photo.outcome, current: index[photo.id]) {
                    continue
                }
                upserts.append(SkyAlbumRules.mergeJudgement(photo.outcome, for: photo.id, in: index, at: date))
            }

            // 書く記録がある窓だけ、1 回でまとめて保存する（全部が反映されるか、何も反映されない・要件5.7）。
            // 書く記録が無い窓は保存しない（空の保存をしない）
            if !upserts.isEmpty {
                do {
                    try await store.commit(SkyRecordBatch(upserts: upserts))
                } catch {
                    // 次の窓へ進まない（空き容量の不足では同じ失敗を繰り返すため・要件12.7）。その窓は数えない
                    continuation.yield(tally.progress(.stopped(Self.featureError(error, otherwise: .saveFailed))))
                    return
                }
            }

            // 読めて（要るなら）保存できた窓の、全部の写真を数え、窓 1 つにつき 1 回流す
            // （保存の無い窓でも、未処理の件数が変わるので流す）
            for photo in photos {
                tally.count(photo.outcome)
            }
            continuation.yield(tally.progress(.running))
        }
        continuation.yield(tally.progress(.completed))
    }

    /// 判定済みの記録を書かずにそのまま残すか（結果が未処理で、今の記録が判定済みのとき）
    ///
    /// 記録が等しいかでは決めない（止まった時計のテストで、判定し直して同じ結果になった記録まで書かなくなるため）。
    /// 未処理→未処理（理由と時刻を今のものにする）と、記録の無い写真の未処理（新しい未処理の記録）は書く
    /// - Parameters:
    ///   - outcome: この回の結果
    ///   - current: 今の記録（無ければ nil）
    /// - Returns: 書かないなら true
    private static func keepsJudgedRecord(_ outcome: SkyJudgeOutcome, current: SkyPhotoRecord?) -> Bool {
        guard case .pending = outcome, let current, case .judged = current.outcome else {
            return false
        }
        return true
    }

    /// 窓の写真を、同時に policy.maxConcurrent 枚まで判定する
    /// - Returns: 窓の並びと同じ並びの、全部の写真の結果（判定済みか未処理）
    private func judge(_ window: [SkyPhotoID]) async -> [PhotoOutcome] {
        // 子の処理に渡す値を手元に写す（actor の中の値を子の処理から読まないため）
        let reader = self.reader
        let classifier = self.classifier
        let longSide = classifier.inputLongSide
        let acceptsDegraded = policy.acceptsDegraded
        // 0 以下の値で止まらないよう、少なくとも 1 枚ずつは進める
        let limit = max(1, policy.maxConcurrent)

        return await withTaskGroup(of: (Int, SkyJudgeOutcome).self, returning: [PhotoOutcome].self) { group in
            // 終わった順に集める（同時に判定すると、終わる順は窓の並びと入れ替わる）
            var finishedOutcomes: [(offset: Int, outcome: SkyJudgeOutcome)] = []
            var next = 0
            // はじめに上限の数まで始める
            while next < min(limit, window.count) {
                let offset = next
                let id = window[offset]
                group.addTask {
                    let outcome = await Self.judgeOne(
                        id, reader: reader, classifier: classifier, longSide: longSide, acceptsDegraded: acceptsDegraded
                    )
                    return (offset, outcome)
                }
                next += 1
            }
            // 1 枚終わるたびに次の 1 枚を始める（同時に判定する数を上限のまま保つ）
            while let finished = await group.next() {
                finishedOutcomes.append((offset: finished.0, outcome: finished.1))
                if next < window.count {
                    let offset = next
                    let id = window[offset]
                    group.addTask {
                        let outcome = await Self.judgeOne(
                            id, reader: reader, classifier: classifier, longSide: longSide, acceptsDegraded: acceptsDegraded
                        )
                        return (offset, outcome)
                    }
                    next += 1
                }
            }
            // 窓の並びに戻す（子の処理は全部終わってから返るので、窓の全部の写真が入っている）
            return finishedOutcomes
                .sorted { $0.offset < $1.offset }
                .map { PhotoOutcome(id: window[$0.offset], outcome: $0.outcome) }
        }
    }

    /// 1 枚を取り出して判定する。画像はこの関数の中だけで持つ（要件12.8）
    /// - Returns: 版つきの判定の結果。取り出せない・判定器が投げたときは、理由を付けた未処理（要件6.2・6.3・タスク11.3）
    private static func judgeOne(
        _ id: SkyPhotoID,
        reader: any SkyPhotoLibraryReading,
        classifier: any SkyPhotoClassifying,
        longSide: Int,
        acceptsDegraded: Bool
    ) async -> SkyJudgeOutcome {
        switch await reader.classificationImage(for: id, longSide: longSide, acceptsDegraded: acceptsDegraded) {
        case let .image(image):
            do {
                return try await classifier.judge(image)
            } catch {
                // 判定器が投げた写真は「取り出しの失敗」の未処理にする
                // （今の 4 つの理由に判定の失敗は無い。2026-12-01 の利用者の決定）
                return .pending(.loadFailed)
            }
        case .inCloudOnly:
            // 端末に無い（iCloud にしか無い）。ダウンロードはしない（要件6.1・6.2）
            return .pending(.iCloudOnly)
        case .failed(.permissionInsufficient(_)):
            // 許可が変わった。止めずにほかの写真の判定を続ける（止めるのはタスク11.4）
            return .pending(.permissionChanged)
        case .failed:
            // そのほかの取り出しの失敗（loadFailed のどの種類も含む・要件6.3）
            return .pending(.loadFailed)
        }
    }

    /// 対象を size 枚ずつの窓に分ける（並びはそのまま。最後の窓は余りの枚数）
    private static func windows(of targets: [SkyPhotoID], size: Int) -> [[SkyPhotoID]] {
        // 0 以下の値で止まらないよう、少なくとも 1 枚ずつに分ける
        let step = max(1, size)
        return stride(from: 0, to: targets.count, by: step).map { start in
            Array(targets[start ..< min(start + step, targets.count)])
        }
    }

    /// 記録の口のエラーを本機能のエラーにする（本機能のエラーでないものは otherwise に直す）
    private static func featureError(_ error: Error, otherwise fallback: SkyAlbumError) -> SkyAlbumError {
        (error as? SkyAlbumError) ?? fallback
    }
}
