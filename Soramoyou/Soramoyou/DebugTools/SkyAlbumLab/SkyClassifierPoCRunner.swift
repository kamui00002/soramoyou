//
//  SkyClassifierPoCRunner.swift
//  Soramoyou
//
//  空写真の自動アルバム（段階0・PoC）の評価の流れ（画像を取る→信号を取る→時間とメモリを測る→結果のファイル） ⭐️
//  （Kiro sky-photo-auto-album タスク 2.1）
//
//  - 写真は SkyLabPhotoReading（既存）だけを通して読む。PhotoKit・UIKit・Vision をここで import しない。
//    許可を求める処理（requestAuthorization）を置かない。許可が足りなければ止まって状態を結果に書くだけ
//    （許可を求めるボタンはタスク 2.2 の画面の仕事）
//  - 写真の識別子・アルバムの名前・ファイル名・撮影日時・位置情報を、結果の型・結果のファイル・
//    print・ログのどこにも入れない。print もログも書かない（進み具合は onProgress の数だけ）
//  - 1 枚につき Vision の分類は 1 回だけ（空・雲の語と屋内・書類の語と物の語を合わせた 1 つの部品で取る）。
//    しきい値ごとに部品を呼び直さない（点数は評価の計算側がしきい値ごとに数える）
//  - 画像を取る処理が戻らなくても止まらないよう、1 枚ごとに時間切れを置く（3.4）。
//    TaskGroup で競わせない（グループは子の終わりを待つので、戻らない子と一緒に止まる）
//  - メモリの ledger のピークは起動の間ずっと下がらない値なので、方式ごとのピークは取れない。
//    方式ごとのピークを取るときは、1 つだけ選んで起動し直す（タスク 5.1 の手順）
//  - ファイル全体を DEBUG だけにする（App Store に出す版には入らない）
//

#if DEBUG
    import CoreGraphics
    import Darwin
    import Foundation

    // MARK: - 設定

    struct SkyLabPoCConfiguration: Sendable {
        /// 区分ごとの評価用アルバムの名前（D18）。結果のファイルには書かない（区分の rawValue だけを書く）
        var albumTitles: [SkyLabTruth: String]
        var sizes: [SkyLabPoCImageSize]
        /// 写真 1 枚の画像を取る時間の上限（秒）
        var imageTimeoutSeconds: Double
        var skyMatcher: VisionSkyLabelMatcher
        var exclusionMatcher: VisionSkyLabelMatcher
        var thresholds: [Double]
        var exclusionThresholds: [Double]
        /// 保留の行（タスク 5.3）に固定する屋内・書類の線・空の面積の線と、動かす保留のしきい値
        var holdPlan: SkyLabPoCHoldPlan
        /// 2 本の線の行に固定する屋内・書類の線・保留の線と、動かす面積の線・ラベルの線
        var linePlan: SkyLabPoCLinePlan
        /// 物も見る表に固定する出荷版の 3 本の線と、動かす組・物の線・面積の上限
        var objectPlan: SkyLabPoCObjectPlan

        static let defaultAlbumTitles: [SkyLabTruth: String] = [
            .skyMain: "空判定の評価・空が主体",
            .skyPartial: "空判定の評価・空は一部",
            .noSky: "空判定の評価・空でない",
        ]

        /// 屋内・書類の語。語の正は出荷版の indoorDocument（タスク 7.2 で移した。写しを作らない）
        static let defaultExclusionMatcher = VisionSkyLabelMatcher.indoorDocument

        static let defaultSizes: [SkyLabPoCImageSize] = [
            SkyLabPoCImageSize(longSide: 256, acceptsDegraded: false),
            SkyLabPoCImageSize(longSide: 384, acceptsDegraded: false),
            SkyLabPoCImageSize(longSide: 768, acceptsDegraded: false),
            SkyLabPoCImageSize(longSide: 768, acceptsDegraded: true),
        ]

        static let `default` = SkyLabPoCConfiguration(
            albumTitles: defaultAlbumTitles,
            sizes: defaultSizes,
            imageTimeoutSeconds: 15,
            skyMatcher: .poCDefault,
            exclusionMatcher: defaultExclusionMatcher,
            thresholds: SkyLabPoCEvaluator.defaultThresholds,
            exclusionThresholds: SkyLabPoCEvaluator.defaultExclusionThresholds,
            holdPlan: SkyLabPoCEvaluator.defaultHoldPlan,
            linePlan: SkyLabPoCEvaluator.defaultLinePlan,
            objectPlan: SkyLabPoCEvaluator.defaultObjectPlan
        )
    }

    /// この回に測るもの。メモリのピーク（ledger）は起動の間ずっと下がらない値なので、
    /// 方式ごとのピークを取るときは 1 つだけ選んで起動し直す（5.1 の手順）
    struct SkyLabPoCSelection: Sendable {
        /// 空なら方式A を測らない
        var visionRevisions: [Int]
        var measuresCoverage: Bool

        /// 既定の選び＝この端末で測れる revision の全部と方式B の両方
        static func current(vision: any SkyLabVisionClassifying) -> SkyLabPoCSelection {
            SkyLabPoCSelection(visionRevisions: VisionRevisionPlan.current(vision: vision), measuresCoverage: true)
        }
    }

    struct SkyLabPoCProgress: Sendable {
        let done: Int
        /// 写真の枚数 × 大きさの数
        let total: Int
    }

    // MARK: - 結果の型（識別子を持たない）

    struct SkyLabPoCDeviceInfo: Codable, Equatable, Sendable {
        let modelIdentifier: String
        let systemVersion: String
    }

    struct SkyLabPoCMemorySnapshot: Equatable, Sendable {
        let physFootprint: UInt64
        let lifetimePeak: Int64?
    }

    struct SkyLabPoCStats: Codable, Equatable, Sendable {
        let count: Int
        let minimum: Double
        let median: Double
        let maximum: Double
        let mean: Double

        /// 0 件なら nil。median は偶数個なら真ん中 2 つの平均
        static func make(from values: [Double]) -> SkyLabPoCStats? {
            guard !values.isEmpty else { return nil }
            let sorted = values.sorted()
            let middle = sorted.count / 2
            let median = sorted.count % 2 == 0 ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
            return SkyLabPoCStats(
                count: sorted.count, minimum: sorted[0], median: median, maximum: sorted[sorted.count - 1],
                mean: sorted.reduce(0, +) / Double(sorted.count)
            )
        }
    }

    struct SkyLabPoCStatus: Codable, Equatable, Sendable {
        enum Kind: String, Codable, Sendable {
            case completed, permissionInsufficient, permissionChangedDuringRun, albumNotFound, albumAmbiguous,
                 albumReadFailed
        }

        let kind: Kind
        /// SkyLibraryAuthorization の rawValue
        let authorization: String?
        let truth: SkyLabTruth?
        let count: Int?
    }

    struct SkyLabPoCMethodCount: Codable, Equatable, Sendable {
        let method: SkyLabPoCMethodKey
        let count: Int
    }

    /// バイト数の記録（時間以外の数と取り違えないよう別の型にした）
    struct SkyLabPoCMethodBytes: Codable, Equatable, Sendable {
        let method: SkyLabPoCMethodKey
        let bytes: UInt64
    }

    struct SkyLabPoCSizeCounts: Codable, Equatable, Sendable {
        let size: SkyLabPoCImageSize
        let attempted: Int
        let images: Int
        let inCloudOnly: Int
        let unavailable: Int
        let readFailed: Int
        let timedOut: Int
        /// isDegraded が true だった枚数
        let degradedImages: Int
        /// 来た画像の実際の長辺（1.19 の「縮小版の大きさ」の実測）
        let actualLongSide: SkyLabPoCStats?
        /// 方式ごとの部品の失敗
        let extractorFailures: [SkyLabPoCMethodCount]
        /// 比べる集合（2.2）の枚数
        let comparable: Int
        /// 区分ごとの attempted
        let byTruth: [SkyLabPoCTruthCount]
    }

    struct SkyLabPoCTiming: Codable, Equatable, Sendable {
        let method: SkyLabPoCMethodKey
        let size: SkyLabPoCImageSize
        let milliseconds: SkyLabPoCStats?
    }

    struct SkyLabPoCMemoryRecord: Codable, Equatable, Sendable {
        /// 呼ぶ前後の physFootprint の差（負は 0）の最大。visionLabels と skyCoverage の方式ごと
        let maxDeltaBytesByMethod: [SkyLabPoCMethodBytes]?
        let startPhysFootprint: UInt64?
        let endPhysFootprint: UInt64?
        /// この起動の全体の値（方式ごとではない）
        let startLifetimePeak: Int64?
        let endLifetimePeak: Int64?
    }

    struct SkyLabPoCSelectionRecord: Codable, Equatable, Sendable {
        let visionRevisions: [Int]
        let measuresCoverage: Bool
    }

    /// revision ごとのラベルの記録（1.7・1.8）
    struct SkyLabPoCCatalogRecord: Codable, Equatable, Sendable {
        enum Status: String, Codable, Sendable {
            case ready, noSkyCloudLabels, revisionUnsupported, failed
        }

        let revision: Int
        let status: Status
        /// supportedIdentifiers() の全部（取れなければ空）
        let allIdentifiers: [String]
        /// skyMatcher に当たったもの（allIdentifiers の順）
        let skyIdentifiers: [String]
        /// exclusionMatcher に当たったもの
        let exclusionIdentifiers: [String]
    }

    struct SkyLabPoCResult: Codable, Equatable, Sendable {
        let formatVersion: Int
        /// 試作を流した日時（撮影日時ではない）
        let startedAt: Date
        let finishedAt: Date
        let device: SkyLabPoCDeviceInfo
        let status: SkyLabPoCStatus
        let selection: SkyLabPoCSelectionRecord
        let catalogs: [SkyLabPoCCatalogRecord]
        let sizeCounts: [SkyLabPoCSizeCounts]
        let rows: [SkyLabPoCEvaluationRow]
        /// 保留の行（タスク 5.3・formatVersion 2 から）。組み合わせの行が出ない回は空
        let holdRows: [SkyLabPoCHoldRow]
        /// 2 本の線の行（formatVersion 3 から）。組み合わせの行が出ない回は空
        let lineRows: [SkyLabPoCLineRow]
        /// 物も見る表（formatVersion 4 から）。組み合わせの行が出ない回は空
        let objectTables: [SkyLabPoCObjectTable]
        /// visionLabels と skyCoverage は部品の時間。combined は同じ写真の vision(r)＋coverage の和
        let timings: [SkyLabPoCTiming]
        let memory: SkyLabPoCMemoryRecord
        /// 点数の作り方（仮）・組み合わせが測れなかった理由・メモリの値の読み方
        let notes: [String]
    }

    // MARK: - 画像を取る時間切れ（3.4）

    /// 画像を 1 枚取る試みの結果。Error をそのまま運ばず、Sendable な列挙に写してある
    enum SkyLabPoCFetch: Sendable {
        case outcome(SkyLabImageOutcome)
        case readError(SkyLabReadError)
        case otherError
        case timedOut
    }

    /// 仕事と時計のどちらか早い方だけが継続を resume するための旗（ロックで守る）。
    /// 時計の Task も持ち、仕事が先に終わったら時計を止める
    private final class SkyLabPoCOnce: @unchecked Sendable {
        private let lock = NSLock()
        private var used = false
        private var clock: Task<Void, Never>?

        /// 初めて呼ばれたときだけ true
        func claim() -> Bool {
            lock.withLock { () -> Bool in
                if used { return false }
                used = true
                return true
            }
        }

        /// 時計の Task を預かる。すでに勝負がついていたら、すぐ止める
        func attachClock(_ task: Task<Void, Never>) {
            let cancelNow = lock.withLock { () -> Bool in
                if used { return true }
                clock = task
                return false
            }
            if cancelNow { task.cancel() }
        }

        func cancelClock() {
            let task = lock.withLock { clock }
            task?.cancel()
        }
    }

    // MARK: - 流れ

    struct SkyLabPoCRunner: Sendable {
        let reader: any SkyLabPhotoReading
        let vision: any SkyLabVisionClassifying
        let coverageExtractor: any SkySignalExtracting
        let memory: @Sendable () -> SkyLabPoCMemorySnapshot?
        let device: @Sendable () -> SkyLabPoCDeviceInfo
        let now: @Sendable () -> Date

        /// 本物の組み立て（単体テストでは呼ばない）
        static func live() -> SkyLabPoCRunner {
            SkyLabPoCRunner(
                reader: SkyLabGatedPhotoReader.live(),
                vision: VNSkyLabVisionClassifier(),
                coverageExtractor: SkyCoverageSignalExtractor(),
                memory: { SkyLabPoCMemory.live() },
                device: { SkyLabPoCDevice.live() },
                now: { Date() }
            )
        }

        /// operation が seconds 以内に戻らなければ .timedOut を返す。
        /// 構造化しない Task 2 つ（仕事と時計）と、1 回だけ resume する継続で作る。
        /// 戻らない仕事の Task は残る（cancel しても、協調しない待ちは終わらない。試作なので許す）
        static func fetchWithTimeout(
            seconds: Double,
            _ operation: @escaping @Sendable () async throws -> SkyLabImageOutcome
        ) async -> SkyLabPoCFetch {
            await withCheckedContinuation { (continuation: CheckedContinuation<SkyLabPoCFetch, Never>) in
                let once = SkyLabPoCOnce()
                let work = Task {
                    // Error は Task の中で Sendable な列挙に写してから運ぶ
                    let result: SkyLabPoCFetch
                    do {
                        result = try await .outcome(operation())
                    } catch let error as SkyLabReadError {
                        result = .readError(error)
                    } catch {
                        result = .otherError
                    }
                    if once.claim() {
                        once.cancelClock()
                        continuation.resume(returning: result)
                    }
                }
                let nanoseconds = UInt64(max(0, seconds) * 1_000_000_000)
                let clock = Task {
                    do {
                        try await Task.sleep(nanoseconds: nanoseconds)
                    } catch {
                        // 仕事が先に終わって時計が止められた
                        return
                    }
                    if once.claim() {
                        work.cancel()
                        continuation.resume(returning: .timedOut)
                    }
                }
                once.attachClock(clock)
            }
        }

        func run(
            configuration: SkyLabPoCConfiguration,
            selection: SkyLabPoCSelection,
            onProgress: @escaping @Sendable (SkyLabPoCProgress) -> Void = { _ in }
        ) async -> SkyLabPoCResult {
            // 1. 開始の時刻・機種と iOS の版・メモリの最初の値
            let startedAt = now()
            let deviceInfo = device()
            let startMemory = memory()
            var notes = Self.scoringNotes()

            // 2. Vision の部品を用意する（revision ごとに 1 回だけ）
            let prepared = prepareVisionParts(configuration: configuration, selection: selection)
            notes.append(contentsOf: prepared.notes)
            let parts = prepared.parts
            let combinedRevisions = selection.measuresCoverage ? prepared.combinedCandidates : []
            if !selection.measuresCoverage, !prepared.combinedCandidates.isEmpty {
                notes.append("方式B を測らなかったので、組み合わせは測れなかった")
            }

            // 3. 画像を 1 枚も取る前に、3 つの区分すべての写真の一覧を取る
            var status = SkyLabPoCStatus(kind: .completed, authorization: nil, truth: nil, count: nil)
            var photosByTruth: [(truth: SkyLabTruth, ids: [SkyPhotoID])] = []
            var stopped = false
            albumLoop: for truth in SkyLabTruth.allCases {
                guard let title = configuration.albumTitles[truth] else {
                    status = SkyLabPoCStatus(kind: .albumNotFound, authorization: nil, truth: truth, count: nil)
                    stopped = true
                    break albumLoop
                }
                do {
                    try await photosByTruth.append((truth, reader.photoIDs(inAlbumTitled: title)))
                } catch let error as SkyLabReadError {
                    switch error {
                    case let .permissionInsufficient(state):
                        status = SkyLabPoCStatus(
                            kind: .permissionInsufficient, authorization: state.rawValue, truth: nil, count: nil
                        )
                    case .albumNotFound:
                        status = SkyLabPoCStatus(kind: .albumNotFound, authorization: nil, truth: truth, count: nil)
                    case let .albumAmbiguous(count):
                        status = SkyLabPoCStatus(kind: .albumAmbiguous, authorization: nil, truth: truth, count: count)
                    }
                    stopped = true
                    break albumLoop
                } catch {
                    status = SkyLabPoCStatus(kind: .albumReadFailed, authorization: nil, truth: truth, count: nil)
                    stopped = true
                    break albumLoop
                }
            }

            // 4. 区分の順・写真の順・大きさの順に、画像を取って信号を取る
            var state = SkyLabPoCRunState(sizes: configuration.sizes)
            if !stopped {
                let total = photosByTruth.reduce(0) { $0 + $1.ids.count } * configuration.sizes.count
                // 物も見る表で、主体のアルバムにもいる写真を主体にだけ数えるため。
                // 識別子はこの場の変数にだけ持ち、サンプルには印（はい・いいえ）だけを渡す
                let mainIDs = Set(photosByTruth.filter { $0.truth == .skyMain }.flatMap(\.ids))
                var done = 0
                let reader = self.reader
                let timeout = configuration.imageTimeoutSeconds
                imageLoop: for (truth, ids) in photosByTruth {
                    for id in ids {
                        for (sizeIndex, size) in configuration.sizes.enumerated() {
                            let fetch = await Self.fetchWithTimeout(seconds: timeout) {
                                try await reader.classificationImage(
                                    for: id, longSide: size.longSide, acceptsDegraded: size.acceptsDegraded
                                )
                            }
                            if case let .readError(.permissionInsufficient(authorization)) = fetch {
                                status = SkyLabPoCStatus(
                                    kind: .permissionChangedDuringRun, authorization: authorization.rawValue,
                                    truth: nil, count: nil
                                )
                                stopped = true
                                break imageLoop
                            }
                            state.sizes[sizeIndex].attempted += 1
                            state.sizes[sizeIndex].byTruth[truth, default: 0] += 1
                            switch fetch {
                            case let .outcome(.image(image)):
                                await measure(
                                    image: image, truth: truth, alsoInMain: truth == .skyPartial && mainIDs.contains(id),
                                    size: size, sizeIndex: sizeIndex, parts: parts,
                                    combinedRevisions: combinedRevisions, selection: selection, state: &state
                                )
                            case .outcome(.inCloudOnly):
                                state.sizes[sizeIndex].inCloudOnly += 1
                            case .outcome(.unavailable):
                                state.sizes[sizeIndex].unavailable += 1
                            case .timedOut:
                                state.sizes[sizeIndex].timedOut += 1
                            case .readError, .otherError:
                                state.sizes[sizeIndex].readFailed += 1
                            }
                            done += 1
                            onProgress(SkyLabPoCProgress(done: done, total: total))
                        }
                    }
                }
            }

            // 5. 行を作る
            let plan = SkyLabPoCEvaluationPlan(
                measuredVisionRevisions: parts.map(\.revision),
                visionRevisionsWithSkyLabels: prepared.skyRevisions,
                combinedRevisions: combinedRevisions,
                measuresCoverage: selection.measuresCoverage,
                skyMatcher: configuration.skyMatcher,
                exclusionMatcher: configuration.exclusionMatcher,
                thresholds: configuration.thresholds,
                exclusionThresholds: configuration.exclusionThresholds
            )
            let rows = SkyLabPoCEvaluator.rows(samples: state.samples, plan: plan)
            let holdRows = SkyLabPoCEvaluator.holdRows(
                samples: state.samples, plan: plan, holdPlan: configuration.holdPlan
            )
            let lineRows = SkyLabPoCEvaluator.lineRows(
                samples: state.samples, plan: plan, linePlan: configuration.linePlan
            )
            let objectTables = SkyLabPoCEvaluator.objectTables(
                samples: state.samples, plan: plan, objectPlan: configuration.objectPlan
            )

            // 6. 終わりの時刻・メモリの最後の値
            let finishedAt = now()
            let endMemory = memory()
            notes.append(
                "メモリ: physFootprint の差は、部品を呼ぶ前後の値の差（負は 0）の最大。"
                    + "ledger のピークは起動の間ずっと下がらない値で、方式ごとではない（方式ごとに測るときは 1 つだけ選んで起動し直す）"
            )

            let reachedImages = !(stopped && status.kind != .permissionChangedDuringRun)
            let methodOrder = Self.methodOrder(parts: parts, measuresCoverage: selection.measuresCoverage)
            let sizeCounts: [SkyLabPoCSizeCounts] = reachedImages
                ? configuration.sizes.enumerated().map { index, size in
                    let accumulator = state.sizes[index]
                    return SkyLabPoCSizeCounts(
                        size: size,
                        attempted: accumulator.attempted, images: accumulator.images,
                        inCloudOnly: accumulator.inCloudOnly, unavailable: accumulator.unavailable,
                        readFailed: accumulator.readFailed, timedOut: accumulator.timedOut,
                        degradedImages: accumulator.degradedImages,
                        actualLongSide: SkyLabPoCStats.make(from: accumulator.actualLongSides),
                        extractorFailures: methodOrder.compactMap { key in
                            let count = accumulator.failures[key, default: 0]
                            return count > 0 ? SkyLabPoCMethodCount(method: key, count: count) : nil
                        },
                        comparable: SkyLabPoCEvaluator.comparableSamples(state.samples, size: size, plan: plan).count,
                        byTruth: SkyLabTruth.allCases.map {
                            SkyLabPoCTruthCount(truth: $0, count: accumulator.byTruth[$0, default: 0])
                        }
                    )
                }
                : []

            let timingKeys = methodOrder + combinedRevisions.map { SkyLabPoCMethodKey(kind: .combined, visionRevision: $0) }
            let timings: [SkyLabPoCTiming] = reachedImages
                ? configuration.sizes.flatMap { size in
                    timingKeys.map { key in
                        SkyLabPoCTiming(
                            method: key, size: size,
                            milliseconds: SkyLabPoCStats.make(
                                from: state.timings[SkyLabPoCTimingKey(method: key, size: size), default: []]
                            )
                        )
                    }
                }
                : []

            let deltas: [SkyLabPoCMethodBytes]? = state.memorySeen
                ? methodOrder.map { SkyLabPoCMethodBytes(method: $0, bytes: state.maxDelta[$0, default: 0]) }
                : nil

            return SkyLabPoCResult(
                formatVersion: 4,
                startedAt: startedAt,
                finishedAt: finishedAt,
                device: deviceInfo,
                status: status,
                selection: SkyLabPoCSelectionRecord(
                    visionRevisions: selection.visionRevisions, measuresCoverage: selection.measuresCoverage
                ),
                catalogs: prepared.records,
                sizeCounts: sizeCounts,
                rows: rows,
                holdRows: holdRows,
                lineRows: lineRows,
                objectTables: objectTables,
                timings: timings,
                memory: SkyLabPoCMemoryRecord(
                    maxDeltaBytesByMethod: deltas,
                    startPhysFootprint: startMemory?.physFootprint,
                    endPhysFootprint: endMemory?.physFootprint,
                    startLifetimePeak: startMemory?.lifetimePeak,
                    endLifetimePeak: endMemory?.lifetimePeak
                ),
                notes: notes
            )
        }

        // MARK: - 内部（Vision の部品の用意）

        private struct Part {
            let revision: Int
            let extractor: VisionLabelSignalExtractor
        }

        private struct Prepared {
            var parts: [Part] = []
            var records: [SkyLabPoCCatalogRecord] = []
            /// 方式A の行を出す revision
            var skyRevisions: [Int] = []
            /// 組み合わせの候補（方式B を測るかは、あとで見る）
            var combinedCandidates: [Int] = []
            var notes: [String] = []
        }

        /// revision ごとに 1 回だけ prepare を呼ぶ。語は空・雲と屋内・書類を合わせたもの（1 回の分類で両方を取るため）。
        /// 空・雲のラベルの有無は、合わせた語でなく skyMatcher を別に当てて決める
        /// （合わせた語だと、屋内のラベルだけでも「空・雲のラベルがある」になってしまう）
        private func prepareVisionParts(
            configuration: SkyLabPoCConfiguration, selection: SkyLabPoCSelection
        ) -> Prepared {
            var prepared = Prepared()
            let combinedMatcher = VisionSkyLabelMatcher(
                exactTokens: configuration.skyMatcher.exactTokens.union(configuration.exclusionMatcher.exactTokens)
            )
            // 部品が返すラベルを選ぶ語（合わせた語 ＋ 物の語）
            let partMatcher = VisionSkyLabelMatcher(
                exactTokens: combinedMatcher.exactTokens.union(SkyLabPoCObjectGroup.allTokens)
            )
            let longSide = configuration.sizes.map(\.longSide).max() ?? 0

            func record(
                _ revision: Int, _ status: SkyLabPoCCatalogRecord.Status, _ all: [String]
            ) -> SkyLabPoCCatalogRecord {
                SkyLabPoCCatalogRecord(
                    revision: revision, status: status, allIdentifiers: all,
                    skyIdentifiers: all.filter { configuration.skyMatcher.matches($0) },
                    exclusionIdentifiers: all.filter { configuration.exclusionMatcher.matches($0) }
                )
            }

            for revision in selection.visionRevisions {
                do {
                    let setup = try VisionLabelSignalExtractor.prepare(
                        revision: revision, inputLongSide: longSide, matcher: combinedMatcher, vision: vision
                    )
                    switch setup {
                    case let .ready(extractor):
                        let all = extractor.catalog.allIdentifiers
                        let skyFound = all.contains { configuration.skyMatcher.matches($0) }
                        let exclusionFound = all.contains { configuration.exclusionMatcher.matches($0) }
                        prepared.records.append(record(revision, skyFound ? .ready : .noSkyCloudLabels, all))
                        // 部品が返すラベルに、物の語に当たるものも足す。prepare に渡すと「空・雲のラベルが無い」の分かれ方が
                        // 変わるので、用意が済んでから、同じ一覧で部品を作り直す（一覧は取り直さない・分類も 1 枚に 1 回のまま）
                        prepared.parts.append(Part(
                            revision: revision,
                            extractor: VisionLabelSignalExtractor(
                                revision: revision, inputLongSide: longSide,
                                catalog: VisionLabelCatalog(
                                    revision: revision, allIdentifiers: all,
                                    skyCloudIdentifiers: all.filter { partMatcher.matches($0) }
                                ),
                                vision: vision
                            )
                        ))
                        if skyFound { prepared.skyRevisions.append(revision) }
                        if skyFound, exclusionFound { prepared.combinedCandidates.append(revision) }
                        if !exclusionFound {
                            prepared.notes.append("屋内・書類のラベルが 1 つも当たらなかった＝組み合わせは測れなかった（revision \(revision)）")
                        }
                    case let .noSkyCloudLabels(catalog):
                        prepared.records.append(record(revision, .noSkyCloudLabels, catalog.allIdentifiers))
                    }
                } catch SkyLabVisionError.revisionUnsupported {
                    prepared.records.append(record(revision, .revisionUnsupported, []))
                } catch {
                    prepared.records.append(record(revision, .failed, []))
                }
            }
            return prepared
        }

        // MARK: - 内部（1 枚の画像の信号と時間とメモリ）

        /// 来た画像を数え、部品を 1 回ずつ呼んで信号・時間・メモリを残す（しきい値ごとに呼び直さない）
        private func measure(
            image: SkyClassificationImage,
            truth: SkyLabTruth,
            alsoInMain: Bool,
            size: SkyLabPoCImageSize,
            sizeIndex: Int,
            parts: [Part],
            combinedRevisions: [Int],
            selection: SkyLabPoCSelection,
            state: inout SkyLabPoCRunState
        ) async {
            state.sizes[sizeIndex].images += 1
            if image.isDegraded { state.sizes[sizeIndex].degradedImages += 1 }
            state.sizes[sizeIndex].actualLongSides.append(Double(max(image.cgImage.width, image.cgImage.height)))

            var labels: [Int: [String: Float]] = [:]
            var visionMilliseconds: [Int: Double] = [:]
            for part in parts {
                let key = SkyLabPoCMethodKey(kind: .visionLabels, visionRevision: part.revision)
                let outcome = await timed { try await part.extractor.signals(for: image) }
                state.note(outcome: outcome, key: key, size: size)
                if let signals = outcome.signals {
                    labels[part.revision] = signals.labelConfidences
                    visionMilliseconds[part.revision] = outcome.milliseconds
                } else {
                    state.sizes[sizeIndex].failures[key, default: 0] += 1
                }
            }

            var coverage: Double?
            var coverageMilliseconds: Double?
            if selection.measuresCoverage {
                let key = SkyLabPoCMethodKey(kind: .skyCoverage, visionRevision: nil)
                let extractor = coverageExtractor
                let outcome = await timed { try await extractor.signals(for: image) }
                state.note(outcome: outcome, key: key, size: size)
                if let signals = outcome.signals {
                    // maskConfidence は空らしさではないので使わない
                    coverage = signals.skyCoverage
                    coverageMilliseconds = outcome.milliseconds
                } else {
                    state.sizes[sizeIndex].failures[key, default: 0] += 1
                }
            }

            // 組み合わせの時間＝同じ写真の vision(r) ＋ coverage の和
            if let coverageMilliseconds {
                for revision in combinedRevisions {
                    guard let vision = visionMilliseconds[revision] else { continue }
                    let key = SkyLabPoCMethodKey(kind: .combined, visionRevision: revision)
                    state.timings[SkyLabPoCTimingKey(method: key, size: size), default: []]
                        .append(vision + coverageMilliseconds)
                }
            }

            state.samples.append(
                SkyLabPoCSample(
                    truth: truth, size: size, visionLabels: labels, skyCoverage: coverage, alsoInMain: alsoInMain
                )
            )
        }

        /// 部品を 1 回呼び、時間（ミリ秒）と前後の physFootprint の差を測る。失敗は signals を nil にする
        private func timed(_ body: () async throws -> SkySignals) async -> SkyLabPoCTimedOutcome {
            let before = memory()
            let start = ProcessInfo.processInfo.systemUptime
            let signals = try? await body()
            let milliseconds = (ProcessInfo.processInfo.systemUptime - start) * 1000
            let after = memory()
            var delta: UInt64?
            if let before, let after {
                delta = after.physFootprint > before.physFootprint ? after.physFootprint - before.physFootprint : 0
            }
            return SkyLabPoCTimedOutcome(signals: signals, milliseconds: milliseconds, memoryDelta: delta)
        }

        // MARK: - 内部（並びと注記）

        private static func methodOrder(parts: [Part], measuresCoverage: Bool) -> [SkyLabPoCMethodKey] {
            var keys = parts.map { SkyLabPoCMethodKey(kind: .visionLabels, visionRevision: $0.revision) }
            if measuresCoverage { keys.append(SkyLabPoCMethodKey(kind: .skyCoverage, visionRevision: nil)) }
            return keys
        }

        /// 点数の作り方（仮）。門 6 の材料で、決定ではない
        private static func scoringNotes() -> [String] {
            [
                "方式A の点数は空・雲のラベルの信頼度の最大値（仮）。屋内・書類のラベルは入れない",
                "屋内・書類の点数は屋内・書類のラベルの信頼度の最大値（仮）",
                "方式B の点数は空の面積の割合（skyCoverage）。maskConfidence は空らしさではないので使わない",
                "判定は点数がしきい値以上なら「空」（等しいときは空）。ラベルの信頼度は Float なので、しきい値も Float に丸めて比べる",
                "組み合わせは、屋内・書類の点数が屋内のしきい値以上なら「空でない」、そうでなければ面積がしきい値以上で「空」（仮）",
                "比べる集合は、大きさごとに、この回に測ったすべての信号がそろった写真だけ（方式ごとに別の集合にしない）",
                "保留の行は、屋内・書類の線と面積の線を固定し、門番で外れず面積が線未満で、同じ revision の方式A の点数が保留のしきい値以上の写真を保留と数える。"
                    + "区分ごとの 4 つの数（門番・空・保留・残り）は重ならない",
                "2 本の線の行は、屋内・書類の線と保留の線を固定し、面積の線とラベルの線を動かす。屋内・書類で外れず、ラベルが保留の線に届いた写真のうち、"
                    + "面積とラベルの両方が線に届いたものを空、届かなかったものを保留と数える（出荷版の規則と同じ順）",
                "物も見る表は、今の出荷版の規則で空になる写真のうち、組の物のラベルの信頼度の最大値が物の線以上で、しかも空の面積が上限より小さいものを保留と数える。"
                    + "主体のアルバムにもいる写真は、主体にだけ数える（見る物の語は、結果を見る前に固定した）",
            ]
        }
    }

    // MARK: - 流れの内部の型

    private struct SkyLabPoCTimingKey: Hashable {
        let method: SkyLabPoCMethodKey
        let size: SkyLabPoCImageSize
    }

    private struct SkyLabPoCTimedOutcome {
        let signals: SkySignals?
        let milliseconds: Double
        let memoryDelta: UInt64?
    }

    private struct SkyLabPoCSizeAccumulator {
        var attempted = 0
        var images = 0
        var inCloudOnly = 0
        var unavailable = 0
        var readFailed = 0
        var timedOut = 0
        var degradedImages = 0
        var actualLongSides: [Double] = []
        var failures: [SkyLabPoCMethodKey: Int] = [:]
        var byTruth: [SkyLabTruth: Int] = [:]
    }

    private struct SkyLabPoCRunState {
        var sizes: [SkyLabPoCSizeAccumulator]
        var samples: [SkyLabPoCSample] = []
        var timings: [SkyLabPoCTimingKey: [Double]] = [:]
        var maxDelta: [SkyLabPoCMethodKey: UInt64] = [:]
        var memorySeen = false

        init(sizes: [SkyLabPoCImageSize]) {
            self.sizes = sizes.map { _ in SkyLabPoCSizeAccumulator() }
        }

        /// 成功した呼び出しの時間とメモリの差を残す
        mutating func note(outcome: SkyLabPoCTimedOutcome, key: SkyLabPoCMethodKey, size: SkyLabPoCImageSize) {
            if outcome.signals != nil {
                timings[SkyLabPoCTimingKey(method: key, size: size), default: []].append(outcome.milliseconds)
            }
            if let delta = outcome.memoryDelta {
                memorySeen = true
                maxDelta[key] = max(maxDelta[key, default: 0], delta)
            }
        }
    }

    // MARK: - メモリ・機種

    enum SkyLabPoCMemory {
        /// task_vm_info_data_t の全体の大きさ（integer_t の数）。
        /// Swift には TASK_VM_INFO_COUNT が来ないので、構造体の大きさから作る
        static let fullCount = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)

        static func live() -> SkyLabPoCMemorySnapshot? {
            snapshot(requestedCount: fullCount)
        }

        /// requestedCount を渡して task_info を呼ぶ。成功しなければ nil。
        /// ledger_phys_footprint_peak は、返ってきた count が項目の終わりまで届くときだけ読む（古い OS の形を読まないため）
        static func snapshot(requestedCount: mach_msg_type_number_t) -> SkyLabPoCMemorySnapshot? {
            var info = task_vm_info_data_t()
            var count = requestedCount
            let result: kern_return_t = withUnsafeMutablePointer(to: &info) { infoPointer in
                infoPointer.withMemoryRebound(to: integer_t.self, capacity: Int(fullCount)) { rebound in
                    task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), rebound, &count)
                }
            }
            guard result == KERN_SUCCESS else { return nil }

            let returnedBytes = Int(count) * MemoryLayout<integer_t>.size
            guard let footprintOffset = MemoryLayout<task_vm_info_data_t>.offset(of: \.phys_footprint),
                  returnedBytes >= footprintOffset + MemoryLayout<UInt64>.size
            else { return nil }

            var peak: Int64?
            if let peakOffset = MemoryLayout<task_vm_info_data_t>.offset(of: \.ledger_phys_footprint_peak),
               returnedBytes >= peakOffset + MemoryLayout<Int64>.size
            {
                peak = info.ledger_phys_footprint_peak
            }
            return SkyLabPoCMemorySnapshot(physFootprint: info.phys_footprint, lifetimePeak: peak)
        }
    }

    enum SkyLabPoCDevice {
        /// 機種＝シミュレーターなら SIMULATOR_MODEL_IDENTIFIER、実機なら uname の machine。版＝major.minor.patch
        static func live() -> SkyLabPoCDeviceInfo {
            let version = ProcessInfo.processInfo.operatingSystemVersion
            return SkyLabPoCDeviceInfo(
                modelIdentifier: ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? machineIdentifier(),
                systemVersion: "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
            )
        }

        private static func machineIdentifier() -> String {
            var info = utsname()
            uname(&info)
            return withUnsafeBytes(of: &info.machine) { raw in
                String(decoding: raw.prefix(while: { $0 != 0 }), as: UTF8.self)
            }
        }
    }

    // MARK: - 結果のファイル

    enum SkyLabPoCResultWriter {
        static func encoder() -> JSONEncoder {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            return encoder
        }

        static func decoder() -> JSONDecoder {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return decoder
        }

        /// sky-album-poc-<yyyyMMdd-HHmmss>.json（試作を流した日時から。撮影日時ではない）
        static func fileName(for date: Date) -> String {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyyMMdd-HHmmss"
            return "sky-album-poc-\(formatter.string(from: date)).json"
        }

        /// JSON で書く。フォルダが無ければ作る。書いたファイルの URL を返す。
        /// 日付は iso8601（秒まで）なので、読み直した日付は小数秒が落ちる
        @discardableResult
        static func write(_ result: SkyLabPoCResult, to directory: URL) throws -> URL {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appendingPathComponent(fileName(for: result.startedAt))
            try encoder().encode(result).write(to: url, options: .atomic)
            return url
        }

        /// Application Support の下の SkyAlbumLab/。バックアップから外す
        static func liveDirectory() throws -> URL {
            let support = try FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
            )
            var directory = support.appendingPathComponent("SkyAlbumLab", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try directory.setResourceValues(values)
            return directory
        }
    }

    // Release に入らないことを確かめる目印（タスク 2.3。決まりは SkyAlbumLabMarks の説明）
    extension SkyAlbumLabMarks {
        static let runner = "SKYALBUMLAB-MARK-RUNNER"
    }
#endif
