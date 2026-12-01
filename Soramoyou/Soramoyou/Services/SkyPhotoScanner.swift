//
//  SkyPhotoScanner.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムのスキャン（Kiro sky-photo-auto-album タスク11.2・設計の「スキャン」の節）
//
//  - 渡された対象（規則が決めた並び・要件5.13 の新しい順）を、決まった枚数ずつの窓に分けて判定し、
//    窓ごとに 1 回まとめて記録へ保存する（要件12.2）。同時に判定する数と、まとめて保存する数は SkyScanPolicy で決める
//  - 持つのは、読み取りの口・判定・記録の口の 3 つだけ。アルバムの口も PhotoKit も持たないので、
//    アルバムと写真のどちらにも書けない（要件5.10。型で守る）
//  - 画像は 1 枚を判定する処理の中だけで持つ。保存する記録の型に画像の欄は無く、ファイルにも書き出さない（要件12.8）
//  - 通信の状態は受け取らず、見ない（要件6.6。取り出しはタスク8.3 の窓口が通信なしで行う）
//  - 判定の結果は、窓を判定し終えた直後にその窓の写真の記録だけを読み、規則の mergeJudgement（タスク10.3）で合わせる。
//    除外と追加済み・確認の選択を変えない（要件10.8）。スキャン中に確認の画面や出口が書いた関係を、古い値で戻さないため
//  - 対象は選ばない（規則の scanTargets・rescanTargets が決める）。ライブラリも読み直さず、
//    渡された並びを 1 回回し終えたら completed を流す（判定済みの写真が取り出せずに前の判定のまま残っても、回り続けない）
//  - 記録の口が投げたら、その場で stopped(そのエラー) を流して終える。前の窓の保存は残る（2026-11-30 の利用者の決定）
//  - タスク11.2 の仮の枝：取り出せない写真（端末に無い・取り出しの失敗・許可の不足）と、判定器が投げた写真は、
//    記録に書かず数えずに次へ進む（未処理の記録と件数はタスク11.3 で置き換える。2026-11-30 の利用者の決定）
//  - 端末の状態・中断・一時停止・停止は、タスク11.4 で足す（空の形を置かない）
//  - ログは出さない（写真の識別子を補間しないため・要件14.6）
//

import Foundation

// MARK: - 進み具合

/// スキャンの段階（設計の SkyScanPhase のうち、タスク11.2 で使うもの）。
/// 一時停止の 2 つ（pausedByUser・pausedThermal）は、タスク11.4 で足す
enum SkyScanPhase: Equatable, Sendable {
    /// 判定を続けている（窓を保存するたびに流す）
    case running
    /// 渡された対象を回し終えた
    case completed
    /// 止まった。記録の口が投げたときは、そのエラー（本機能のエラーに直したもの）
    case stopped(SkyAlbumError?)
}

/// スキャンの進み具合（設計どおり）
///
/// - total は渡された対象の数。judged・sky・hold・nonSky は、記録に保存できた写真だけを数える
/// - pending（未処理の件数・理由ごと）は、タスク11.3 で数える。それまでは空のまま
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

/// 写真を少しずつ判定して、記録に保存するスキャン（タスク11.2）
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
    /// - 窓（policy.commitEvery 枚ずつ）を保存するたびに running を 1 回流し、最後に completed を流す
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

    /// 判定できた 1 枚（写真と、版つきの判定の結果）
    private struct JudgedPhoto {
        let id: SkyPhotoID
        let outcome: SkyJudgeOutcome
    }

    /// 保存できた写真の数え上げ
    private struct Tally {
        let kind: SkyScanKind
        let total: Int
        var judged = 0
        var sky = 0
        var hold = 0
        var nonSky = 0

        /// 保存できた判定の結果を数える（未処理はここに来ない作り）
        mutating func count(_ outcome: SkyJudgeOutcome) {
            guard case let .judged(classification, _) = outcome else {
                return
            }
            judged += 1
            switch classification.verdict {
            case .sky:
                sky += 1
            case .hold:
                hold += 1
            case .nonSky:
                nonSky += 1
            }
        }

        /// 今の数で進み具合を作る（未処理の件数はタスク11.3 まで空）
        func progress(_ phase: SkyScanPhase) -> SkyScanProgress {
            SkyScanProgress(
                kind: kind, total: total, judged: judged, sky: sky, hold: hold, nonSky: nonSky,
                pending: [:], phase: phase
            )
        }
    }

    /// スキャンの本体。窓ごとに「判定 → その窓の記録を読む → 合わせる → 1 回保存 → running」を繰り返す
    private func run(
        kind: SkyScanKind,
        targets: [SkyPhotoID],
        continuation: AsyncStream<SkyScanProgress>.Continuation
    ) async {
        // どの道で終わっても流れを閉じる（閉じないと、読む側が待ち続ける）
        defer { continuation.finish() }

        var tally = Tally(kind: kind, total: targets.count)
        for window in Self.windows(of: targets, size: policy.commitEvery) {
            let outcomes = await judge(window)

            // 書く写真（判定できた写真）を、窓の並びのまま集める
            var judged: [JudgedPhoto] = []
            for (offset, id) in window.enumerated() {
                if let outcome = outcomes[offset] {
                    judged.append(JudgedPhoto(id: id, outcome: outcome))
                }
            }
            // 書く記録が無い窓は、読みも保存もしない（空の保存をしない）
            guard !judged.isEmpty else {
                continue
            }

            // 窓を判定し終えた直後に、その窓の写真の記録だけを読む（途中で書かれた除外・追加済みを戻さないため）
            let current: [SkyPhotoRecord]
            do {
                current = try await store.records(.ids(Set(judged.map(\.id))))
            } catch {
                // 読めない記録を空として合わせると、除外と追加済みを消してしまうので、その場で止める
                continuation.yield(tally.progress(.stopped(Self.featureError(error, otherwise: .storeUnreadable))))
                return
            }
            let index = Dictionary(current.map { ($0.id, $0) }, uniquingKeysWith: { _, later in later })

            // 合わせる（関係と確認の選択は規則が保つ・タスク10.3）。時刻は窓ごとに 1 回読む
            let date = now()
            let upserts = judged.map { photo in
                SkyAlbumRules.mergeJudgement(photo.outcome, for: photo.id, in: index, at: date)
            }

            // 1 回でまとめて保存する（全部が反映されるか、何も反映されない・要件5.7）
            do {
                try await store.commit(SkyRecordBatch(upserts: upserts))
            } catch {
                // 次の窓へ進まない（空き容量の不足では同じ失敗を繰り返すため・要件12.7）
                continuation.yield(tally.progress(.stopped(Self.featureError(error, otherwise: .saveFailed))))
                return
            }

            // 保存できた写真だけを数え、窓 1 つにつき 1 回流す
            for photo in judged {
                tally.count(photo.outcome)
            }
            continuation.yield(tally.progress(.running))
        }
        continuation.yield(tally.progress(.completed))
    }

    /// 窓の写真を、同時に policy.maxConcurrent 枚まで判定する
    /// - Returns: 窓の並びと同じ並びの結果。取り出せない・判定器が投げた写真は nil
    private func judge(_ window: [SkyPhotoID]) async -> [SkyJudgeOutcome?] {
        // 子の処理に渡す値を手元に写す（actor の中の値を子の処理から読まないため）
        let reader = self.reader
        let classifier = self.classifier
        let longSide = classifier.inputLongSide
        let acceptsDegraded = policy.acceptsDegraded
        // 0 以下の値で止まらないよう、少なくとも 1 枚ずつは進める
        let limit = max(1, policy.maxConcurrent)

        return await withTaskGroup(of: (Int, SkyJudgeOutcome?).self, returning: [SkyJudgeOutcome?].self) { group in
            var results = [SkyJudgeOutcome?](repeating: nil, count: window.count)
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
                results[finished.0] = finished.1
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
            return results
        }
    }

    /// 1 枚を取り出して判定する。画像はこの関数の中だけで持つ（要件12.8）
    /// - Returns: 版つきの判定の結果。取り出せない・判定器が投げたときは nil（タスク11.2 の仮の枝）
    private static func judgeOne(
        _ id: SkyPhotoID,
        reader: any SkyPhotoLibraryReading,
        classifier: any SkyPhotoClassifying,
        longSide: Int,
        acceptsDegraded: Bool
    ) async -> SkyJudgeOutcome? {
        switch await reader.classificationImage(for: id, longSide: longSide, acceptsDegraded: acceptsDegraded) {
        case let .image(image):
            do {
                return try await classifier.judge(image)
            } catch {
                // 判定器が投げた写真は、記録に書かず数えずに次へ進む（理由の付け方はタスク11.3）
                return nil
            }
        case .inCloudOnly, .failed:
            // 取り出せない写真は、記録に書かず数えずに次へ進む（未処理の記録はタスク11.3）
            return nil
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
