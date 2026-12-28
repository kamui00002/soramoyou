//
//  SkyScanLoadProbe.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムのスキャンの重さを測る道具（Kiro sky-photo-auto-album タスク17.8・Debug だけ）
//
//  - 出荷のスキャン（SkyPhotoScanner）を、本物の読み口・本物の判定・本物の端末の状態で組み、
//    記録だけを一時フォルダの使い捨て（CoreDataSkyAlbumRecordStore）にして流す（2026-12-22 に利用者が承認した案）
//  - 係（SkyAlbumCoordinator）を通さない。本機能の計測を送るのは係と SkyAlbumAnalytics だけなので、この道具は本番へ何も送らない。
//    写真ライブラリにもアルバムにも書かない（スキャンはアルバムの口を持たない・要件5.10）。本物の記録の置き場も開かない
//  - 値は設定（SkyAlbumConfiguration.current）から読み、同時に判定する数だけを差し替える
//    （保存のまとめは設定の値のまま＝今は 100・利用者の決定。値の写しを作らない）。判定の組み方は SkyAlbumAssembly と同じ
//  - 対象は、出荷の読み口が返す並び（新しい順）の先頭から、頼んだ枚数まで
//  - 始める条件：温度が nominal（OS の 4 段のいちばん下。fair でも始めない）・走っていない・頼みの数が 1 以上
//  - 時間：判定を組んでから時計を回す（組む時間を入れない）。温度の一時停止の秒は、スキャンが pausedThermal を流した時刻から、
//    スキャンへ「ふつう」の知らせを渡した時刻までを数えて引く（スキャンは再開のときに何も流さないため、知らせの側で測る）。
//    1 枚あたりは、判定できた枚数で割る（0 枚なら出さない）
//  - メモリ：始める直前の使用量と、起動からの山（ledger_phys_footprint_peak）の始めと終わり。山は起動からの値なので、
//    回の間に上がったときだけ「回の山」として出す（上がらなければ、始める前の山以下）。2 秒ごとの使用量の最大も出す。
//    回ごとにアプリを起動し直してから流す（画面の注記）
//  - 温度：2 秒ごとに OS の段を読み、段ごとの秒にする。電池：全部の見本で電源につないでいなかった回だけ、減りを出す
//  - 背面に回ったら止めて、その回を無効にする（係を通さないので、ほかに止める人がいない）。
//    最後まで回し終えなかった回と、最適化なしで組んだ回も、比べには使わない
//  - 結果は画面だけ。ファイルに書かず、どこへも送らない。写真の識別子・撮影日時・画像は持たない
//

#if DEBUG
    import Foundation
    import SwiftUI
    import UIKit

    // MARK: - 頼みと見本

    /// 1 回の頼み
    struct SkyScanLoadRequest: Equatable, Sendable {
        /// 同時に判定する数
        var maxConcurrent: Int
        /// 新しい順に何枚まで判定するか
        var photoLimit: Int

        /// 「全部」の印。読み口が返した写真を全部流す
        /// （3000 枚でも約 2 分で終わり、自動ロックより長い回と電池の減りが取れないため。2026-12-23 に利用者が足すと決めた）
        static let allPhotos = Int.max
    }

    /// 電池の読み
    struct SkyScanLoadBattery: Equatable, Sendable {
        /// 残り（0〜1）。OS が読めない（-1 を返す）ときは nil
        var level: Float?
        /// 電源につないでいない（unplugged）ときだけ true。充電中・満充電・不明は false
        var isUnplugged: Bool
    }

    /// 2 秒ごとの見本（回の始めと終わりにも 1 つずつ取る）
    struct SkyScanLoadSample: Equatable, Sendable {
        /// 時刻（秒）。測る係の中では起動からの秒、結果を作るときは回の始めからの秒に直す
        var time: TimeInterval
        /// OS の温度の段（4 段のまま）
        var thermal: ProcessInfo.ThermalState
        /// メモリの使用量（読めなければ nil）
        var physFootprint: UInt64?
        /// 電池
        var battery: SkyScanLoadBattery
    }

    /// 時刻つきの印（スキャンが流した段階と、スキャンへ渡した温度・メモリの警告の知らせ）
    struct SkyScanLoadMark: Equatable, Sendable {
        enum Kind: Equatable, Sendable {
            /// スキャンが流した段階
            case phase(SkyScanPhase)
            /// スキャンへ渡した温度の知らせ（2 段）
            case thermal(SkyThermalLevel)
            /// スキャンへ渡したメモリの警告（スキャンは止まる。「止める」で止めた回と見分けるために控える）
            case memoryWarning
        }

        /// 時刻（秒。見本と同じ扱い）
        var time: TimeInterval
        var kind: Kind
    }

    /// 始めない理由
    enum SkyScanLoadRefusal: Equatable, Sendable {
        /// もう走っている
        case running
        /// 頼みの数が 0 以下
        case invalidRequest
        /// 温度が nominal でない（中身は今の段）
        case notNominal(ProcessInfo.ThermalState)
    }

    // MARK: - 結果

    /// 1 回の結果（画面に出すだけ）
    struct SkyScanLoadReport: Equatable, Sendable {
        var request: SkyScanLoadRequest
        /// 保存のまとめ（設定の値）
        var commitEvery: Int
        /// 最適化ありで組んだか（-Onone なら false）
        var isOptimized: Bool
        /// 実際に渡した対象の数
        var targetCount: Int
        /// スキャンが最後に流した進み具合（何も流さなければ nil）
        var last: SkyScanProgress?
        /// 回の秒（時計を回してから流れが閉じるまで）
        var elapsed: TimeInterval
        /// 温度の一時停止の秒
        var paused: TimeInterval
        /// 1 枚あたりのミリ秒（判定できた枚数が 0 なら nil）
        var millisecondsPerPhoto: Double?
        /// 始める直前のメモリの使用量
        var startPhysFootprint: UInt64?
        /// 起動からの山（始め・終わり）
        var startLifetimePeak: Int64?
        var endLifetimePeak: Int64?
        /// 回の間に上がった山（上がらなければ nil＝始める前の山以下）
        var runPeak: Int64?
        /// 見本の使用量の最大
        var sampledMaxFootprint: UInt64?
        /// 温度の段ごとの秒
        var thermalSeconds: [ProcessInfo.ThermalState: TimeInterval]
        /// 電池の減り（0〜1。電源につないだ見本があった・読めなかったときは nil）
        var batteryDrop: Float?
        /// 背面に回って止めたか
        var wentToBackground: Bool

        /// スキャンへメモリの警告を渡したか（印から読む。スキャンはこれで止まる）
        var sawMemoryWarning: Bool {
            marks.contains { $0.kind == .memoryWarning }
        }

        /// 回の印（回の始めからの秒）
        var marks: [SkyScanLoadMark]

        /// 最後まで回し終えたか
        var isCompleted: Bool {
            last?.phase == .completed
        }

        /// 比べに使える回か（最後まで回し終え・背面に回っていない・最適化あり）
        var isValid: Bool {
            isCompleted && !wentToBackground && isOptimized
        }
    }

    // MARK: - 計算（入出力の無い関数）

    enum SkyScanLoadMath {
        /// 始めてよいか。よければ nil
        static func refusal(
            thermal: ProcessInfo.ThermalState, isRunning: Bool, request: SkyScanLoadRequest
        ) -> SkyScanLoadRefusal? {
            if isRunning {
                return .running
            }
            guard request.maxConcurrent >= 1, request.photoLimit >= 1 else {
                return .invalidRequest
            }
            // 2 段（SkyThermalLevel）では fair も「ふつう」になるので、OS の 4 段のまま比べる
            guard thermal == .nominal else {
                return .notNominal(thermal)
            }
            return nil
        }

        /// 温度の一時停止の秒
        ///
        /// - pausedThermal を受けた時刻から、次にスキャンへ「ふつう」を渡した時刻まで
        /// - pausedThermal を受けたとき、渡した温度がもう「ふつう」なら数えない（スキャンは待たずに続ける）
        /// - 一時停止のまま、ほかの段階（止まった・中断）が来たら、そこまで。最後まで閉じなければ endTime まで
        /// - 印は時刻の順に見る（同じ時刻なら入った順）
        static func pausedSeconds(_ marks: [SkyScanLoadMark], endTime: TimeInterval) -> TimeInterval {
            let ordered = marks.enumerated()
                .sorted { ($0.element.time, $0.offset) < ($1.element.time, $1.offset) }
                .map(\.element)
            var level: SkyThermalLevel = .normal
            var pausedAt: TimeInterval?
            var total: TimeInterval = 0
            for mark in ordered {
                switch mark.kind {
                case let .thermal(newLevel):
                    level = newLevel
                    if newLevel == .normal, let start = pausedAt {
                        total += max(0, mark.time - start)
                        pausedAt = nil
                    }
                case .phase(.pausedThermal):
                    if level == .high, pausedAt == nil {
                        pausedAt = mark.time
                    }
                case .phase:
                    if let start = pausedAt {
                        total += max(0, mark.time - start)
                        pausedAt = nil
                    }
                case .memoryWarning:
                    // 止まる知らせ。一時停止の閉じ目は、この後にスキャンが流す「止まった」で数える
                    break
                }
            }
            if let start = pausedAt {
                total += max(0, endTime - start)
            }
            return total
        }

        /// 1 枚あたりのミリ秒＝（回の秒 − 一時停止の秒）÷ 判定できた枚数。判定できた枚数が 0 なら nil
        static func millisecondsPerPhoto(elapsed: TimeInterval, paused: TimeInterval, judged: Int) -> Double? {
            guard judged > 0 else {
                return nil
            }
            return max(0, elapsed - paused) * 1000 / Double(judged)
        }

        /// 回の山。起動からの山が回の間に上がったときだけ、その値（同じなら、回の山は始める前の山以下＝nil）
        static func runPeak(startLifetimePeak: Int64?, endLifetimePeak: Int64?) -> Int64? {
            guard let start = startLifetimePeak, let end = endLifetimePeak, end > start else {
                return nil
            }
            return end
        }

        /// 電池の減り。全部の見本で電源につないでおらず、始めと終わりの残りが読めたときだけ
        static func batteryDrop(_ samples: [SkyScanLoadSample]) -> Float? {
            guard let first = samples.first, let last = samples.last,
                  samples.allSatisfy(\.battery.isUnplugged),
                  let start = first.battery.level, let end = last.battery.level
            else {
                return nil
            }
            return start - end
        }

        /// 温度の段ごとの秒。見本の段が、次の見本まで続いたとする（最後の見本は endTime まで）
        static func thermalSeconds(
            _ samples: [SkyScanLoadSample], endTime: TimeInterval
        ) -> [ProcessInfo.ThermalState: TimeInterval] {
            var result: [ProcessInfo.ThermalState: TimeInterval] = [:]
            for (index, sample) in samples.enumerated() {
                let next = index + 1 < samples.count ? samples[index + 1].time : endTime
                result[sample.thermal, default: 0] += max(0, next - sample.time)
            }
            return result
        }

        /// 結果を作る。印と見本の時刻は、回の始めからの秒で渡す
        static func makeReport(
            request: SkyScanLoadRequest,
            commitEvery: Int,
            isOptimized: Bool,
            targetCount: Int,
            last: SkyScanProgress?,
            elapsed: TimeInterval,
            marks: [SkyScanLoadMark],
            samples: [SkyScanLoadSample],
            startMemory: SkyLabPoCMemorySnapshot?,
            endMemory: SkyLabPoCMemorySnapshot?,
            wentToBackground: Bool
        ) -> SkyScanLoadReport {
            let paused = pausedSeconds(marks, endTime: elapsed)
            return SkyScanLoadReport(
                request: request,
                commitEvery: commitEvery,
                isOptimized: isOptimized,
                targetCount: targetCount,
                last: last,
                elapsed: elapsed,
                paused: paused,
                millisecondsPerPhoto: millisecondsPerPhoto(elapsed: elapsed, paused: paused, judged: last?.judged ?? 0),
                startPhysFootprint: startMemory?.physFootprint,
                startLifetimePeak: startMemory?.lifetimePeak,
                endLifetimePeak: endMemory?.lifetimePeak,
                runPeak: runPeak(startLifetimePeak: startMemory?.lifetimePeak, endLifetimePeak: endMemory?.lifetimePeak),
                sampledMaxFootprint: samples.compactMap(\.physFootprint).max(),
                thermalSeconds: thermalSeconds(samples, endTime: elapsed),
                batteryDrop: batteryDrop(samples),
                wentToBackground: wentToBackground,
                marks: marks
            )
        }
    }

    // MARK: - 使い捨ての記録の置き場

    /// 回ごとの一時フォルダ（本物の記録の置き場〔Application Support/SkyAlbum/〕は使わない）
    enum SkyScanLoadScratch {
        /// フォルダの名前の頭
        static let prefix = "SkyScanLoadProbe-"

        /// 本物の置き場の親（アプリの一時フォルダ）
        static var liveBase: URL {
            FileManager.default.temporaryDirectory
        }

        /// 前の回の残り（落ちたときなど）を消してから、この回だけのフォルダの道を返す（フォルダは記録の係が作る）
        static func freshDirectory(in base: URL) -> URL {
            removeLeftovers(in: base)
            return base.appending(path: prefix + UUID().uuidString, directoryHint: .isDirectory)
        }

        /// base の中の、この道具のフォルダを全部消す
        static func removeLeftovers(in base: URL) {
            let fileManager = FileManager.default
            let names = (try? fileManager.contentsOfDirectory(atPath: base.path)) ?? []
            for name in names where name.hasPrefix(prefix) {
                try? fileManager.removeItem(at: base.appending(path: name, directoryHint: .isDirectory))
            }
        }
    }

    // MARK: - 控え

    /// 回の印と見本の控え（スキャンの進み具合・温度の知らせ・2 秒ごとの見本から同時に書かれるので、鍵 1 つで守る）
    final class SkyScanLoadLog: @unchecked Sendable {
        private let lock = NSLock()
        private var markValues: [SkyScanLoadMark] = []
        private var sampleValues: [SkyScanLoadSample] = []

        func append(_ mark: SkyScanLoadMark) {
            lock.withLock { markValues.append(mark) }
        }

        func append(_ sample: SkyScanLoadSample) {
            lock.withLock { sampleValues.append(sample) }
        }

        var marks: [SkyScanLoadMark] {
            lock.withLock { markValues }
        }

        var samples: [SkyScanLoadSample] {
            lock.withLock { sampleValues }
        }
    }

    /// スキャンへ渡す端末の状態の口。本物の口をそのまま渡し、温度の知らせだけを時刻つきで控える
    ///
    /// 本物の流れは events() の中ですぐ取る（スキャンの「先に流れを取り、その後で温度を読む」の順を崩さない）。
    /// スキャンが読むのをやめると、中継も本物の流れを読むのをやめる（本物の知らせの受け取りが外れる）
    struct SkyScanLoadConditionsRecorder: SkyDeviceConditionsProviding {
        let inner: any SkyDeviceConditionsProviding
        let log: SkyScanLoadLog
        let uptime: @Sendable () -> TimeInterval

        var thermal: SkyThermalLevel {
            inner.thermal
        }

        var isLowPowerMode: Bool {
            inner.isLowPowerMode
        }

        func events() -> AsyncStream<SkyDeviceConditionEvent> {
            let source = inner.events()
            let log = log
            let uptime = uptime
            return AsyncStream { continuation in
                let relay = Task {
                    for await event in source {
                        switch event {
                        case let .thermalChanged(level):
                            log.append(SkyScanLoadMark(time: uptime(), kind: .thermal(level)))
                        case .memoryWarning:
                            log.append(SkyScanLoadMark(time: uptime(), kind: .memoryWarning))
                        case .lowPowerChanged:
                            break
                        }
                        continuation.yield(event)
                    }
                    continuation.finish()
                }
                continuation.onTermination = { _ in
                    relay.cancel()
                }
            }
        }
    }

    // MARK: - 差し替えられる口

    /// 端末から読むもの（テストでは偽物の時計と値に替える）
    struct SkyScanLoadEnvironment: Sendable {
        /// 時計（秒。起動からの秒）
        var uptime: @Sendable () -> TimeInterval
        /// OS の温度の段（4 段）
        var thermalState: @Sendable () -> ProcessInfo.ThermalState
        /// メモリ
        var memory: @Sendable () -> SkyLabPoCMemorySnapshot?
        /// 電池（UIDevice はメインで読む）
        var battery: @Sendable () async -> SkyScanLoadBattery
        /// 最適化ありで組んだか
        var isOptimized: Bool
        /// 見本を取る間隔
        var sampleInterval: Duration

        static func live() -> SkyScanLoadEnvironment {
            SkyScanLoadEnvironment(
                uptime: { ProcessInfo.processInfo.systemUptime },
                thermalState: { ProcessInfo.processInfo.thermalState },
                memory: { SkyLabPoCMemory.live() },
                battery: {
                    await MainActor.run { () -> SkyScanLoadBattery in
                        let device = UIDevice.current
                        device.isBatteryMonitoringEnabled = true
                        let level = device.batteryLevel
                        return SkyScanLoadBattery(
                            level: level >= 0 ? level : nil,
                            isUnplugged: device.batteryState == .unplugged
                        )
                    }
                },
                // -Onone で組むと、表明の設定が Debug になる。-O を足して組んだときだけ false
                isOptimized: !_isDebugAssertConfiguration(),
                sampleInterval: .seconds(2)
            )
        }
    }

    /// スキャンの葉（テストでは偽物に替える）
    struct SkyScanLoadParts: Sendable {
        /// 写真ライブラリを読む口（出荷の読み口・通信なし）
        var reader: any SkyPhotoLibraryReading
        /// 判定を組む口
        var makeClassifier: @Sendable () throws -> any SkyPhotoClassifying
        /// 端末の状態（本物）
        var conditions: any SkyDeviceConditionsProviding

        /// 本物の葉。判定は SkyAlbumAssembly と同じ組み方（設定の判定の値・本物の Vision・本物の空の面積の部品）
        static func live(configuration: SkyAlbumConfiguration) -> SkyScanLoadParts {
            let settings = configuration.classifier
            return SkyScanLoadParts(
                reader: SkyPhotoLibraryAssembly.liveReader(),
                makeClassifier: {
                    try settings.makeClassifier(vision: VNSkyLabVisionClassifier(), coverageProvider: HeuristicSkyMaskProvider())
                },
                conditions: SystemDeviceConditions()
            )
        }
    }

    // MARK: - 測る係

    /// 1 回ずつ流して測る係
    actor SkyScanLoadRunner {
        /// 流せなかった理由
        enum Failure: Error, Equatable {
            case refused(SkyScanLoadRefusal)
            case classifierUnavailable
            case targetsUnreadable
            /// 判定を組む・対象を読む間に、止める・背面に回った（スキャンを始めない）
            case stoppedBeforeStart
        }

        private let parts: SkyScanLoadParts
        private let environment: SkyScanLoadEnvironment
        private let configuration: SkyAlbumConfiguration
        private let scratchBase: URL
        /// 今走っているスキャン（走っていなければ nil）
        private var scanner: SkyPhotoScanner?
        /// この回で背面に回ったか
        private var wentToBackground = false
        /// この回で利用者が止めたか（スキャンを始める前に来た止めを、始めた後に効かせるため）
        private var stopRequested = false

        init(parts: SkyScanLoadParts, environment: SkyScanLoadEnvironment, configuration: SkyAlbumConfiguration, scratchBase: URL) {
            self.parts = parts
            self.environment = environment
            self.configuration = configuration
            self.scratchBase = scratchBase
        }

        /// 1 回流して測る。最後まで待って結果を返す（止めた回も結果を返す。比べに使えるかは結果の isValid）
        func run(
            _ request: SkyScanLoadRequest,
            onProgress: @escaping @Sendable (SkyScanProgress) async -> Void
        ) async -> Result<SkyScanLoadReport, Failure> {
            if let refusal = SkyScanLoadMath.refusal(
                thermal: environment.thermalState(), isRunning: scanner != nil, request: request
            ) {
                return .failure(.refused(refusal))
            }
            wentToBackground = false
            stopRequested = false
            let environment = environment
            let uptime = environment.uptime
            let log = SkyScanLoadLog()
            let store = CoreDataSkyAlbumRecordStore(directory: SkyScanLoadScratch.freshDirectory(in: scratchBase))
            let base = configuration.scanPolicy
            let scanner = SkyPhotoScanner(
                reader: parts.reader,
                makeClassifier: parts.makeClassifier,
                store: store,
                conditions: SkyScanLoadConditionsRecorder(inner: parts.conditions, log: log, uptime: uptime),
                policy: SkyScanPolicy(
                    maxConcurrent: request.maxConcurrent, commitEvery: base.commitEvery, acceptsDegraded: base.acceptsDegraded
                )
            )
            self.scanner = scanner
            let targets: [SkyPhotoID]
            switch await prepare(scanner: scanner, request: request) {
            case let .success(prepared):
                targets = prepared
            case let .failure(reason):
                await finish(store: store)
                return .failure(reason)
            }
            // 判定を組む間はスキャンが走っていないので、止めても届かない。ここで見て、始めない
            guard !stopRequested, !wentToBackground else {
                await finish(store: store)
                return .failure(.stoppedBeforeStart)
            }

            // ここから時計を回す（判定を組む時間と、対象を読む時間は入れない）
            let startMemory = environment.memory()
            let start = uptime()
            await log.append(Self.sample(environment, at: start))
            let sampler = Task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: environment.sampleInterval)
                    guard !Task.isCancelled else { break }
                    await log.append(Self.sample(environment, at: uptime()))
                }
            }
            var last: SkyScanProgress?
            let stream = await scanner.start(kind: .initial, targets: targets)
            // 始める呼び出しを待つ間に来た止めは、スキャンの印が立つ前で空振りしている。始めた後でもう一度届ける
            if stopRequested || wentToBackground {
                await scanner.stop()
            }
            for await progress in stream {
                log.append(SkyScanLoadMark(time: uptime(), kind: .phase(progress.phase)))
                last = progress
                await onProgress(progress)
            }
            let end = uptime()
            sampler.cancel()
            await sampler.value
            await log.append(Self.sample(environment, at: end))
            let endMemory = environment.memory()
            await finish(store: store)

            return .success(
                SkyScanLoadMath.makeReport(
                    request: request,
                    commitEvery: base.commitEvery,
                    isOptimized: environment.isOptimized,
                    targetCount: targets.count,
                    last: last,
                    elapsed: end - start,
                    marks: log.marks.map { SkyScanLoadMark(time: $0.time - start, kind: $0.kind) },
                    samples: log.samples.map { sample in
                        var shifted = sample
                        shifted.time -= start
                        return shifted
                    },
                    startMemory: startMemory,
                    endMemory: endMemory,
                    wentToBackground: wentToBackground
                )
            )
        }

        /// 利用者が止めた（その回は最後まで回し終えないので、比べに使わない）
        func stop() async {
            guard let scanner else {
                return
            }
            stopRequested = true
            await scanner.stop()
        }

        /// 背面に回った。止めて、その回を無効にする
        func stopForBackground() async {
            guard let scanner else {
                return
            }
            wentToBackground = true
            await scanner.stop()
        }

        // MARK: Private

        /// 判定を組み、対象を読む（どちらも時計の外）
        private func prepare(
            scanner: SkyPhotoScanner, request: SkyScanLoadRequest
        ) async -> Result<[SkyPhotoID], Failure> {
            do {
                _ = try await scanner.classifierVersion()
            } catch {
                return .failure(.classifierUnavailable)
            }
            do {
                let all = try await parts.reader.scanTargets(scope: configuration.scanScope)
                return .success(Array(all.prefix(request.photoLimit)))
            } catch {
                return .failure(.targetsUnreadable)
            }
        }

        /// 使い捨ての記録を消して、走っている印を下ろす
        private func finish(store: CoreDataSkyAlbumRecordStore) async {
            try? await store.eraseAll()
            SkyScanLoadScratch.removeLeftovers(in: scratchBase)
            scanner = nil
        }

        /// 見本を 1 つ取る
        private static func sample(_ environment: SkyScanLoadEnvironment, at time: TimeInterval) async -> SkyScanLoadSample {
            await SkyScanLoadSample(
                time: time,
                thermal: environment.thermalState(),
                physFootprint: environment.memory()?.physFootprint,
                battery: environment.battery()
            )
        }
    }

    // MARK: - 回の間だけ画面を消さない

    /// 回の間だけ、自動ロックで画面が消えないようにする（2026-12-23 に利用者が選んだ案・Debug だけ）
    ///
    /// - 自動ロックで背面に回ると、その回は無効になる（この道具には再開が無い）。利用者に自動ロックの設定を変えてもらわないための作り
    /// - 始めるときに今の値を控えて、消さない側にする。終わるときは控えた値へ戻す（もともと消さない側なら、そのまま）
    /// - 始めていないのに終わりを呼んでも、何も変えない。続けて 2 回始めても、控えるのは最初の値だけ
    @MainActor
    final class SkyScanLoadIdleTimerGuard {
        private let read: @MainActor () -> Bool
        private let write: @MainActor (Bool) -> Void
        /// 始めたときの値（始めていなければ nil）
        private var previous: Bool?

        /// - Parameters:
        ///   - read: 今の値を読む口（テストでは偽物）
        ///   - write: 値を書く口（テストでは偽物）
        init(
            read: @escaping @MainActor () -> Bool = { UIApplication.shared.isIdleTimerDisabled },
            write: @escaping @MainActor (Bool) -> Void = { UIApplication.shared.isIdleTimerDisabled = $0 }
        ) {
            self.read = read
            self.write = write
        }

        /// 回を始める：今の値を控えて、画面を消さない側にする
        func begin() {
            guard previous == nil else {
                return
            }
            previous = read()
            write(true)
        }

        /// 回が終わった：控えた値へ戻す
        func end() {
            guard let previous else {
                return
            }
            write(previous)
            self.previous = nil
        }
    }

    // MARK: - 画面のモデル

    @MainActor
    final class SkyScanLoadProbeModel: ObservableObject {
        /// 選べる同時に判定する数（並びは 1→2→3→1 で流す。利用者が承認した案）
        static let concurrencyChoices = [1, 2, 3]
        /// 選べる枚数（いちばん後ろは「全部」）
        static let limitChoices = [100, 300, 1000, 3000, SkyScanLoadRequest.allPhotos]

        @Published var maxConcurrent = 1
        @Published var photoLimit = 300
        @Published private(set) var isRunning = false
        @Published private(set) var progress: SkyScanProgress?
        @Published private(set) var report: SkyScanLoadReport?
        @Published private(set) var notice: String?
        @Published private(set) var thermalNow: ProcessInfo.ThermalState

        /// 保存のまとめ（設定の値）
        let commitEvery: Int
        /// 最適化ありで組んだか
        let isOptimized: Bool
        /// 機種と iOS の版
        let device = SkyLabPoCDevice.live()

        private let environment: SkyScanLoadEnvironment
        private let runner: SkyScanLoadRunner
        /// 回の間だけ画面を消さない係
        private let idleTimer = SkyScanLoadIdleTimerGuard()

        init(configuration: SkyAlbumConfiguration = .current, environment: SkyScanLoadEnvironment = .live()) {
            self.environment = environment
            commitEvery = configuration.scanPolicy.commitEvery
            isOptimized = environment.isOptimized
            thermalNow = environment.thermalState()
            runner = SkyScanLoadRunner(
                parts: .live(configuration: configuration),
                environment: environment,
                configuration: configuration,
                scratchBase: SkyScanLoadScratch.liveBase
            )
        }

        /// 今の温度を読み直す
        func refreshThermal() {
            thermalNow = environment.thermalState()
        }

        /// 流す
        func start() {
            refreshThermal()
            let request = SkyScanLoadRequest(maxConcurrent: maxConcurrent, photoLimit: photoLimit)
            if let refusal = SkyScanLoadMath.refusal(thermal: thermalNow, isRunning: isRunning, request: request) {
                notice = SkyScanLoadPresentation.refusalText(refusal)
                return
            }
            isRunning = true
            // 回の間は自動ロックで画面を消さない（finish で元へ戻す）
            idleTimer.begin()
            notice = nil
            report = nil
            progress = nil
            let runner = runner
            // この Task はメインの上で動く（メインの関数の中で作るため）。finish は同期で呼ぶ
            Task { [weak self] in
                let result = await runner.run(request) { [weak self] progress in
                    await self?.show(progress)
                }
                self?.finish(result)
            }
        }

        /// 止める（その回は比べに使わない）
        func stop() {
            let runner = runner
            Task {
                await runner.stop()
            }
        }

        /// 画面を閉じた（流している間は閉じるボタンを押せないので、ふだんは何もしない。念のため止める）
        func cancel() {
            // 流れを取り消すと、スキャンが窓を保存する前に読み終わり、消した後の置き場にまた書かれうる。
            // 止める知らせで止め、係が最後まで待ってから使い捨ての記録を消す
            stop()
        }

        /// 背面に回ったら止めて、その回を無効にする。前に戻ったら温度を読み直す
        func handleScenePhase(_ phase: ScenePhase) {
            switch phase {
            case .background:
                let runner = runner
                Task {
                    await runner.stopForBackground()
                }
            case .active:
                refreshThermal()
            default:
                break
            }
        }

        private func show(_ progress: SkyScanProgress) {
            self.progress = progress
        }

        private func finish(_ result: Result<SkyScanLoadReport, SkyScanLoadRunner.Failure>) {
            isRunning = false
            // 始めたときの値へ戻す
            idleTimer.end()
            refreshThermal()
            switch result {
            case let .success(report):
                self.report = report
            case let .failure(.refused(refusal)):
                notice = SkyScanLoadPresentation.refusalText(refusal)
            case .failure(.classifierUnavailable):
                notice = "判定を組めなかった（シミュレーターでは本物の判定が動かない）。"
            case .failure(.targetsUnreadable):
                notice = "写真の並びを読めなかった（全写真の許可が要る）。"
            case .failure(.stoppedBeforeStart):
                notice = "始める前に止めた・背面に回ったので、流さなかった。"
            }
        }
    }

    // MARK: - 表示の文字

    enum SkyScanLoadPresentation {
        static func thermalTitle(_ state: ProcessInfo.ThermalState) -> String {
            switch state {
            case .nominal: "nominal"
            case .fair: "fair"
            case .serious: "serious"
            case .critical: "critical"
            @unknown default: "不明（\(state.rawValue)）"
            }
        }

        static func refusalText(_ refusal: SkyScanLoadRefusal) -> String {
            switch refusal {
            case .running:
                "もう流している。"
            case .invalidRequest:
                "同時に判定する数と枚数は 1 以上にする。"
            case let .notNominal(state):
                "温度が \(thermalTitle(state)) なので始めない。nominal に戻るまで待ってから流す。"
            }
        }

        static func phaseTitle(_ phase: SkyScanPhase?) -> String {
            switch phase {
            case .none: "—"
            case .running: "判定している"
            case .pausedThermal: "温度で一時停止"
            case .pausedByUser: "中断"
            case .completed: "回し終えた"
            case .stopped: "止まった"
            }
        }

        static func seconds(_ value: TimeInterval) -> String {
            String(format: "%.1f 秒", value)
        }

        static func milliseconds(_ value: Double?) -> String {
            guard let value else { return "—（判定できた写真が 0 枚）" }
            return String(format: "%.1f ミリ秒", value)
        }

        static func battery(_ drop: Float?) -> String {
            guard let drop else { return "—（電源につないでいた・読めなかった）" }
            return String(format: "%.1f ポイント", drop * 100)
        }

        /// 枚数の選び肢の名前（「全部」の印は「全部」、ほかは数のまま）
        static func limitTitle(_ value: Int) -> String {
            value == SkyScanLoadRequest.allPhotos ? "全部" : "\(value)"
        }

        static func invalidReasons(_ report: SkyScanLoadReport) -> String {
            var reasons: [String] = []
            if !report.isCompleted { reasons.append("最後まで回し終えていない") }
            if report.wentToBackground { reasons.append("背面に回った") }
            if report.sawMemoryWarning { reasons.append("メモリの警告を受けた") }
            if !report.isOptimized { reasons.append("最適化なしで組んだ") }
            return reasons.isEmpty ? "比べに使える" : "比べに使わない（" + reasons.joined(separator: "・") + "）"
        }
    }

    // MARK: - 画面

    /// スキャンの重さを測る画面。入口は試作の画面（SkyClassifierPoCView）から全画面で出す
    struct SkyScanLoadProbeView: View {
        @StateObject private var model = SkyScanLoadProbeModel()
        @Environment(\.scenePhase) private var scenePhase
        /// 全画面を閉じる
        @Environment(\.dismiss) private var dismiss

        var body: some View {
            List {
                conditionSection
                runSection
                if let report = model.report {
                    reportSections(report)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("スキャンの重さを測る")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    // 流している間は閉じない（閉じると流れを手放して止まる）
                    Button("閉じる") {
                        dismiss()
                    }
                    .disabled(model.isRunning)
                }
            }
            .onAppear {
                model.refreshThermal()
            }
            .onDisappear {
                model.cancel()
            }
            .onChange(of: scenePhase) { phase in
                model.handleScenePhase(phase)
            }
        }

        // MARK: 条件

        private var conditionSection: some View {
            Section {
                Picker("同時に判定する数", selection: $model.maxConcurrent) {
                    ForEach(SkyScanLoadProbeModel.concurrencyChoices, id: \.self) { value in
                        Text("\(value)").tag(value)
                    }
                }
                .disabled(model.isRunning)
                Picker("新しい順に何枚まで", selection: $model.photoLimit) {
                    ForEach(SkyScanLoadProbeModel.limitChoices, id: \.self) { value in
                        Text(SkyScanLoadPresentation.limitTitle(value)).tag(value)
                    }
                }
                .disabled(model.isRunning)
                LabeledContent("保存のまとめ（設定の値）", value: "\(model.commitEvery)")
                LabeledContent("最適化", value: model.isOptimized ? "あり" : "なし（時間は比べに使わない）")
                LabeledContent("機種", value: model.device.modelIdentifier)
                LabeledContent("iOS の版", value: model.device.systemVersion)
                LabeledContent("今の温度", value: SkyScanLoadPresentation.thermalTitle(model.thermalNow))
                Button("温度を読み直す") {
                    model.refreshThermal()
                }
            } header: {
                Text("条件")
            } footer: {
                Text("回ごとにアプリを起動し直してから流す（メモリの山は起動からの値のため）。温度が nominal のときだけ始める。電池は電源を抜いた回だけ出る。背面に回ると止めて、その回は比べに使わない（回の間は自動ロックで画面を消さない）。記録は使い捨てで、本物の記録・アルバム・写真には触らず、どこへも送らない。結果は画面だけ。")
            }
        }

        // MARK: 流す

        private var runSection: some View {
            Section {
                if model.isRunning {
                    Button("止める（この回は比べに使わない）", role: .destructive) {
                        model.stop()
                    }
                } else {
                    Button("流す") {
                        model.start()
                    }
                }
                if let progress = model.progress {
                    ProgressView(value: Double(progress.judged), total: Double(max(progress.total, 1)))
                    LabeledContent("判定できた / 対象", value: "\(progress.judged) / \(progress.total)")
                        .font(.footnote.monospacedDigit())
                    LabeledContent("段階", value: SkyScanLoadPresentation.phaseTitle(progress.phase))
                        .font(.footnote)
                }
                if let notice = model.notice {
                    Text(notice)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            } header: {
                Text("流す")
            }
        }

        // MARK: 結果

        @ViewBuilder
        private func reportSections(_ report: SkyScanLoadReport) -> some View {
            Section("結果") {
                Text(SkyScanLoadPresentation.invalidReasons(report))
                LabeledContent("同時に判定する数", value: "\(report.request.maxConcurrent)")
                LabeledContent("対象", value: "\(report.targetCount)")
                LabeledContent("最後の段階", value: SkyScanLoadPresentation.phaseTitle(report.last?.phase))
                LabeledContent("判定できた", value: "\(report.last?.judged ?? 0)")
                LabeledContent("空・保留・空ではない", value: countsText(report.last))
                LabeledContent("未処理", value: pendingText(report.last))
            }
            .font(.footnote.monospacedDigit())
            Section("時間") {
                LabeledContent("回の秒", value: SkyScanLoadPresentation.seconds(report.elapsed))
                LabeledContent("温度の一時停止", value: SkyScanLoadPresentation.seconds(report.paused))
                LabeledContent("1 枚あたり", value: SkyScanLoadPresentation.milliseconds(report.millisecondsPerPhoto))
            }
            .font(.footnote.monospacedDigit())
            Section("メモリ") {
                LabeledContent(
                    "始める直前の使用量",
                    value: SkyLabPoCPresentation.megabytes(report.startPhysFootprint.map(Double.init))
                )
                LabeledContent(
                    "起動からの山（始め → 終わり）",
                    value: "\(SkyLabPoCPresentation.megabytes(report.startLifetimePeak.map(Double.init))) → "
                        + SkyLabPoCPresentation.megabytes(report.endLifetimePeak.map(Double.init))
                )
                LabeledContent(
                    "回の山",
                    value: report.runPeak.map { SkyLabPoCPresentation.megabytes(Double($0)) } ?? "—（始める前の山以下）"
                )
                LabeledContent(
                    "2 秒ごとの使用量の最大",
                    value: SkyLabPoCPresentation.megabytes(report.sampledMaxFootprint.map(Double.init))
                )
            }
            .font(.footnote.monospacedDigit())
            Section("温度と電池") {
                ForEach([ProcessInfo.ThermalState.nominal, .fair, .serious, .critical], id: \.rawValue) { state in
                    LabeledContent(
                        SkyScanLoadPresentation.thermalTitle(state),
                        value: SkyScanLoadPresentation.seconds(report.thermalSeconds[state] ?? 0)
                    )
                }
                LabeledContent("電池の減り", value: SkyScanLoadPresentation.battery(report.batteryDrop))
                LabeledContent("メモリの警告", value: report.sawMemoryWarning ? "受けた（スキャンは止まった）" : "受けていない")
            }
            .font(.footnote.monospacedDigit())
        }

        private func countsText(_ progress: SkyScanProgress?) -> String {
            guard let progress else { return "—" }
            return "\(progress.sky)・\(progress.hold)・\(progress.nonSky)"
        }

        private func pendingText(_ progress: SkyScanProgress?) -> String {
            guard let progress else { return "—" }
            return "\(progress.pending.values.reduce(0, +))"
        }
    }

    // Release に入らないことを確かめる目印（タスク 17.8。決まりは SkyAlbumLabMarks の説明）
    extension SkyAlbumLabMarks {
        static let scanLoadProbe = "SKYALBUMLAB-MARK-SCANLOADPROBE"
    }
#endif
