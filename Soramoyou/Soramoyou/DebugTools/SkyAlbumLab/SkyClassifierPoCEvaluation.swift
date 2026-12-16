//
//  SkyClassifierPoCEvaluation.swift
//  Soramoyou
//
//  空写真の自動アルバム（段階0・PoC）の評価の計算（点数・しきい値の掃引・適合率と再現率） ⭐️
//  （Kiro sky-photo-auto-album タスク 2.1）
//
//  - 入出力を持たない。計算だけ（ファイル・写真ライブラリ・Vision・ログ・print は触らない）。
//    import は Foundation だけ
//  - 写真の識別子を持つ型を作らない。サンプルは「正解の区分・画像の大きさ・信号」だけを持つ
//  - 点数の作り方は仮で、門 6 の材料にするためのもの（決定ではない）:
//      方式A の点数 ＝ 空・雲のラベル（skyMatcher に当たるもの）の信頼度の最大値。無ければ 0
//      屋内・書類の点数 ＝ 屋内・書類のラベル（exclusionMatcher に当たるもの）の信頼度の最大値。無ければ 0
//      方式B の点数 ＝ 空の面積の割合（skyCoverage）。maskConfidence は空らしさではないので使わない
//      判定 ＝ 点数 ≥ しきい値 で「空」（等しいときは空）
//      組み合わせ ＝ 屋内・書類の点数 ≥ e なら「空でない」、そうでなければ skyCoverage ≥ t で「空」
//      保留（タスク 5.3）＝ 門 6 で決めた e と t の組み合わせで「空」にならず、門番でも外れなかった写真のうち、
//        方式A の点数 ≥ h のもの。e と t は固定し、h だけを動かす
//  - 比べる集合（1.6）は、大きさごとに「この回に測ったすべての信号がそろった写真」だけ。
//    方式ごとに別の集合で比べない
//  - ファイル全体を DEBUG だけにする（App Store に出す版には入らない）
//

#if DEBUG
    import Foundation

    // MARK: - 値の型

    /// 正解の区分（評価用アルバムの区分・D18）。rawValue を結果のファイルに書く
    enum SkyLabTruth: String, Codable, Sendable, CaseIterable {
        case skyMain = "main"
        case skyPartial = "partial"
        case noSky = "none"
    }

    /// 「正解の空」の数え方。一部（partial）を空に数えるかは門 6 で決める（未決事項 4）ので、両方を出す
    enum SkyLabPoCPositiveRule: String, Codable, Sendable, CaseIterable {
        /// 主体だけを空に数える
        case mainOnly
        /// 主体と一部を空に数える
        case mainAndPartial

        /// その区分を「正解の空」として数えるか
        func isPositive(_ truth: SkyLabTruth) -> Bool {
            switch (self, truth) {
            case (_, .skyMain): true
            case (.mainAndPartial, .skyPartial): true
            case (.mainOnly, .skyPartial): false
            case (_, .noSky): false
            }
        }
    }

    /// 方式（この試作の中の名前）。visionRevision は visionLabels と combined だけが持つ
    struct SkyLabPoCMethodKey: Hashable, Codable, Sendable {
        enum Kind: String, Codable, Sendable {
            case visionLabels, skyCoverage, combined
        }

        let kind: Kind
        let visionRevision: Int?
    }

    /// 判定に使う画像の大きさ。acceptsDegraded=true は「端末にある縮小版のままでよい」の回（1.19）
    struct SkyLabPoCImageSize: Hashable, Codable, Sendable {
        let longSide: Int
        let acceptsDegraded: Bool
    }

    /// 写真 1 枚・大きさ 1 つ分の信号。識別子を持たない
    struct SkyLabPoCSample: Equatable, Sendable {
        let truth: SkyLabTruth
        let size: SkyLabPoCImageSize
        /// revision → その revision の Vision の部品が返したラベルの信頼度（空・雲と屋内・書類の両方の語で選んだもの）。
        /// 部品が失敗した revision・測らなかった revision は入れない
        let visionLabels: [Int: [String: Float]]
        /// 方式B の空の面積。測らなかった・失敗なら nil
        let skyCoverage: Double?
    }

    // MARK: - 数え方の型（結果のファイルに書く。辞書でなく構造体の配列にする）

    struct SkyLabPoCCategoryCounts: Codable, Equatable, Sendable {
        let truth: SkyLabTruth
        let predictedSky: Int
        let predictedNotSky: Int
    }

    struct SkyLabPoCTruthCount: Codable, Equatable, Sendable {
        let truth: SkyLabTruth
        let count: Int
    }

    struct SkyLabPoCRuleMetrics: Codable, Equatable, Sendable {
        let rule: SkyLabPoCPositiveRule
        let truePositive: Int
        let falsePositive: Int
        let falseNegative: Int
        /// TP / (TP + FP)。分母 0 なら nil（0 や NaN にしない）
        let precision: Double?
        /// TP / (TP + FN)。分母 0 なら nil
        let recall: Double?
        /// 区分ごとの誤り（1.13）。その rule で正解が空の区分は predictedNotSky、空でない区分は predictedSky
        let errorsByTruth: [SkyLabPoCTruthCount]
    }

    struct SkyLabPoCEvaluationRow: Codable, Equatable, Sendable {
        let method: SkyLabPoCMethodKey
        let size: SkyLabPoCImageSize
        /// 方式A＝空ラベルの点数・方式B と組み合わせ＝面積
        let threshold: Double
        /// 組み合わせだけ
        let exclusionThreshold: Double?
        /// 比べる集合（2.2）の枚数
        let comparableCount: Int
        /// SkyLabTruth.allCases の順・3 つ全部（0 件の区分も出す）
        let counts: [SkyLabPoCCategoryCounts]
        /// SkyLabPoCPositiveRule.allCases の順
        let metrics: [SkyLabPoCRuleMetrics]
    }

    // MARK: - 保留の数え方（タスク 5.3）

    /// 保留の行の、正解の区分 1 つぶんの数。
    /// 4 つは重ならず、足すとその区分の枚数（比べる集合の中）になる
    struct SkyLabPoCHoldCounts: Codable, Equatable, Sendable {
        let truth: SkyLabTruth
        /// 屋内・書類のラベルで外れた（門番）
        let excluded: Int
        /// 門番で外れず、空の面積がしきい値以上＝空
        let sky: Int
        /// 門番で外れず、空の面積がしきい値未満で、空・雲のラベルが保留のしきい値以上＝保留
        let held: Int
        /// 上のどれでもない＝空でない
        let rest: Int
    }

    /// 保留の行。門 6 で決めた形（組み合わせ・屋内・書類の線・空の面積の線）を固定し、保留のしきい値だけを動かす
    struct SkyLabPoCHoldRow: Codable, Equatable, Sendable {
        /// 屋内・書類と空・雲のラベルを取った revision（どちらも同じ revision のラベルだけを見る）
        let visionRevision: Int
        let size: SkyLabPoCImageSize
        let exclusionThreshold: Double
        let coverageThreshold: Double
        /// 空・雲のラベルの信頼度の最大値がこれ以上で保留（等しいときは保留）
        let holdThreshold: Double
        /// 比べる集合（2.2）の枚数。評価の行と同じ集合
        let comparableCount: Int
        /// SkyLabTruth.allCases の順・3 つ全部（0 件の区分も出す）
        let counts: [SkyLabPoCHoldCounts]
    }

    /// 保留の行を作るときに固定する値と、動かす保留のしきい値
    struct SkyLabPoCHoldPlan: Sendable {
        let exclusionThreshold: Double
        let coverageThreshold: Double
        let holdThresholds: [Double]
    }

    // MARK: - 2 本の線の数え方（タスク 17.7 の後の測り直し）

    /// 2 本の線の行。空の面積の線と空・雲のラベルの線を動かし、両方が届いた写真だけを「空」と数える。
    /// 振り分けの順は、出荷版の規則（SkyCombinedVerdictPolicy・規則の版 2）と同じ。
    /// 屋内・書類の線と保留の線は固定する
    struct SkyLabPoCLineRow: Codable, Equatable, Sendable {
        /// 屋内・書類と空・雲のラベルを取った revision（どちらも同じ revision のラベルだけを見る）
        let visionRevision: Int
        let size: SkyLabPoCImageSize
        let exclusionThreshold: Double
        /// 空・雲のラベルがこれに届かなければ、空にも保留にもしない（固定）
        let holdThreshold: Double
        /// 空の面積の線（動かす）
        let coverageThreshold: Double
        /// 空・雲のラベルの線（動かす。保留の線より低い値は作らない）
        let skyLabelThreshold: Double
        /// 比べる集合（2.2）の枚数。評価の行と同じ集合
        let comparableCount: Int
        /// SkyLabTruth.allCases の順・3 つ全部（0 件の区分も出す）。この行での 4 つの意味は、
        /// excluded＝屋内・書類で外れた／sky＝面積とラベルの両方が線に届いた／
        /// held＝ラベルは保留の線に届いたが、空にならなかった（＝空から落ちた写真はここに入る）／rest＝残り
        let counts: [SkyLabPoCHoldCounts]
    }

    /// 2 本の線の行を作るときに固定する値と、動かす 2 本の線
    struct SkyLabPoCLinePlan: Sendable {
        let exclusionThreshold: Double
        let holdThreshold: Double
        let coverageThresholds: [Double]
        let skyLabelThresholds: [Double]
    }

    // MARK: - 掃引の計画

    struct SkyLabPoCEvaluationPlan: Sendable {
        /// この回に Vision の部品を用意できた revision（「そろった」の判定に使う）
        let measuredVisionRevisions: [Int]
        /// 方式A の数字を出す revision＝空・雲のラベルがあった revision だけ（1.8）
        let visionRevisionsWithSkyLabels: [Int]
        /// 組み合わせの数字を出す revision＝空・雲のラベルと屋内・書類のラベルの両方があった revision だけ
        let combinedRevisions: [Int]
        let measuresCoverage: Bool
        let skyMatcher: VisionSkyLabelMatcher
        let exclusionMatcher: VisionSkyLabelMatcher
        let thresholds: [Double]
        let exclusionThresholds: [Double]
    }

    // MARK: - 計算

    enum SkyLabPoCEvaluator {
        /// 0.05, 0.10, …, 0.95（整数の百分率から作る＝浮動小数の刻みの誤差を入れない）
        static let defaultThresholds: [Double] = (1 ... 19).map { Double($0 * 5) / 100.0 }

        static let defaultExclusionThresholds: [Double] = [0.3, 0.5, 0.7]

        /// 方式A の点数。skyMatcher に当たるラベルの信頼度の最大値（当たるものが無ければ 0）。
        /// 屋内・書類のラベルは入れない
        static func visionSkyScore(_ labels: [String: Float], skyMatcher: VisionSkyLabelMatcher) -> Double {
            maxConfidence(labels, matcher: skyMatcher)
        }

        /// 屋内・書類の点数。exclusionMatcher に当たるラベルの信頼度の最大値（無ければ 0）
        static func exclusionScore(_ labels: [String: Float], exclusionMatcher: VisionSkyLabelMatcher) -> Double {
            maxConfidence(labels, matcher: exclusionMatcher)
        }

        /// 点数 ≥ しきい値 で「空」（等しいときは空）
        static func meetsThreshold(_ score: Double, _ threshold: Double) -> Bool {
            score >= threshold
        }

        /// ラベルの信頼度は Float なので、しきい値も Float に丸めてから比べる。
        /// 丸めないと、信頼度が Float の 0.7 のとき Double の 0.7 より僅かに小さく、「ちょうど」が外れる
        static func labelThreshold(_ threshold: Double) -> Double {
            Double(Float(threshold))
        }

        /// 比べる集合（2.2）。指定の大きさで、この回に測ったすべての信号がそろった写真だけ
        static func comparableSamples(
            _ samples: [SkyLabPoCSample], size: SkyLabPoCImageSize, plan: SkyLabPoCEvaluationPlan
        ) -> [SkyLabPoCSample] {
            samples.filter { sample in
                guard sample.size == size else { return false }
                guard plan.measuredVisionRevisions.allSatisfy({ sample.visionLabels[$0] != nil }) else { return false }
                if plan.measuresCoverage, sample.skyCoverage == nil { return false }
                return true
            }
        }

        /// 区分ごとの数から、rule ごとの TP・FP・FN・適合率・再現率・区分ごとの誤りを作る
        static func metrics(counts: [SkyLabPoCCategoryCounts], rule: SkyLabPoCPositiveRule) -> SkyLabPoCRuleMetrics {
            var truePositive = 0
            var falsePositive = 0
            var falseNegative = 0
            for entry in counts {
                if rule.isPositive(entry.truth) {
                    truePositive += entry.predictedSky
                    falseNegative += entry.predictedNotSky
                } else {
                    falsePositive += entry.predictedSky
                }
            }
            let precision: Double? = truePositive + falsePositive > 0
                ? Double(truePositive) / Double(truePositive + falsePositive) : nil
            let recall: Double? = truePositive + falseNegative > 0
                ? Double(truePositive) / Double(truePositive + falseNegative) : nil
            let errors = counts.map { entry in
                SkyLabPoCTruthCount(
                    truth: entry.truth,
                    count: rule.isPositive(entry.truth) ? entry.predictedNotSky : entry.predictedSky
                )
            }
            return SkyLabPoCRuleMetrics(
                rule: rule, truePositive: truePositive, falsePositive: falsePositive, falseNegative: falseNegative,
                precision: precision, recall: recall, errorsByTruth: errors
            )
        }

        /// 大きさ（samples に出てくる順）× 方式 × しきい値の行を全部作る。
        /// 方式の順＝visionLabels（visionRevisionsWithSkyLabels の順）→ skyCoverage（measuresCoverage のとき）
        /// → combined（combinedRevisions の順・e の順・t の順）。
        /// combined は面積を使うので、measuresCoverage でなければ出さない
        static func rows(samples: [SkyLabPoCSample], plan: SkyLabPoCEvaluationPlan) -> [SkyLabPoCEvaluationRow] {
            var sizes: [SkyLabPoCImageSize] = []
            for sample in samples where !sizes.contains(sample.size) {
                sizes.append(sample.size)
            }

            var result: [SkyLabPoCEvaluationRow] = []
            for size in sizes {
                let comparable = comparableSamples(samples, size: size, plan: plan)

                for revision in plan.visionRevisionsWithSkyLabels {
                    for threshold in plan.thresholds {
                        let cut = labelThreshold(threshold)
                        result.append(makeRow(
                            method: SkyLabPoCMethodKey(kind: .visionLabels, visionRevision: revision),
                            size: size, threshold: threshold, exclusionThreshold: nil, comparable: comparable
                        ) { sample in
                            let score = visionSkyScore(sample.visionLabels[revision] ?? [:], skyMatcher: plan.skyMatcher)
                            return meetsThreshold(score, cut)
                        })
                    }
                }

                guard plan.measuresCoverage else { continue }

                for threshold in plan.thresholds {
                    result.append(makeRow(
                        method: SkyLabPoCMethodKey(kind: .skyCoverage, visionRevision: nil),
                        size: size, threshold: threshold, exclusionThreshold: nil, comparable: comparable
                    ) { sample in
                        meetsThreshold(sample.skyCoverage ?? 0, threshold)
                    })
                }

                for revision in plan.combinedRevisions {
                    for exclusionThreshold in plan.exclusionThresholds {
                        let exclusionCut = labelThreshold(exclusionThreshold)
                        for threshold in plan.thresholds {
                            result.append(makeRow(
                                method: SkyLabPoCMethodKey(kind: .combined, visionRevision: revision),
                                size: size, threshold: threshold, exclusionThreshold: exclusionThreshold,
                                comparable: comparable
                            ) { sample in
                                let excluded = exclusionScore(
                                    sample.visionLabels[revision] ?? [:], exclusionMatcher: plan.exclusionMatcher
                                )
                                if meetsThreshold(excluded, exclusionCut) { return false }
                                return meetsThreshold(sample.skyCoverage ?? 0, threshold)
                            })
                        }
                    }
                }
            }
            return result
        }

        // MARK: - 保留（タスク 5.3）

        /// 保留の行は、門 6（2026-11-25）で決めた屋内・書類の線と空の面積の線を固定して作る。
        /// 2 つの線の値の正は出荷版の設定（SkyAlbumConfiguration・タスク 7.3）。ここに写しを持たない
        static let defaultHoldPlan = SkyLabPoCHoldPlan(
            exclusionThreshold: SkyAlbumConfiguration.current.classifier.thresholds.exclusion,
            coverageThreshold: SkyAlbumConfiguration.current.classifier.thresholds.coverage,
            holdThresholds: defaultThresholds
        )

        /// 1 枚の行き先（保留の行の 4 つの区分）
        enum HoldOutcome: Equatable {
            case excluded, sky, held, rest
        }

        /// 1 枚を、門番→空の面積→空・雲のラベル の順に振り分ける。
        /// 門番と空・雲のラベルは同じ revision のラベルだけを見る。
        /// ラベルの線（門番・保留）は Float に丸めて比べ、空の面積は Double のまま比べる（評価の行と同じ）
        static func holdOutcome(
            _ sample: SkyLabPoCSample, revision: Int, holdThreshold: Double,
            plan: SkyLabPoCEvaluationPlan, holdPlan: SkyLabPoCHoldPlan
        ) -> HoldOutcome {
            let labels = sample.visionLabels[revision] ?? [:]
            let excluded = exclusionScore(labels, exclusionMatcher: plan.exclusionMatcher)
            if meetsThreshold(excluded, labelThreshold(holdPlan.exclusionThreshold)) { return .excluded }
            if meetsThreshold(sample.skyCoverage ?? 0, holdPlan.coverageThreshold) { return .sky }
            let sky = visionSkyScore(labels, skyMatcher: plan.skyMatcher)
            if meetsThreshold(sky, labelThreshold(holdThreshold)) { return .held }
            return .rest
        }

        /// 大きさ（samples に出てくる順）× combinedRevisions の順 × 保留のしきい値の順で、保留の行を全部作る。
        /// 面積と、空・雲と屋内・書類の両方のラベルを使うので、組み合わせの行が出る条件と同じときだけ出す
        static func holdRows(
            samples: [SkyLabPoCSample], plan: SkyLabPoCEvaluationPlan, holdPlan: SkyLabPoCHoldPlan
        ) -> [SkyLabPoCHoldRow] {
            guard plan.measuresCoverage else { return [] }

            var sizes: [SkyLabPoCImageSize] = []
            for sample in samples where !sizes.contains(sample.size) {
                sizes.append(sample.size)
            }

            var result: [SkyLabPoCHoldRow] = []
            for size in sizes {
                let comparable = comparableSamples(samples, size: size, plan: plan)
                for revision in plan.combinedRevisions {
                    for holdThreshold in holdPlan.holdThresholds {
                        let counts = SkyLabTruth.allCases.map { truth -> SkyLabPoCHoldCounts in
                            let outcomes = comparable.filter { $0.truth == truth }.map {
                                holdOutcome(
                                    $0, revision: revision, holdThreshold: holdThreshold, plan: plan, holdPlan: holdPlan
                                )
                            }
                            return SkyLabPoCHoldCounts(
                                truth: truth,
                                excluded: outcomes.filter { $0 == .excluded }.count,
                                sky: outcomes.filter { $0 == .sky }.count,
                                held: outcomes.filter { $0 == .held }.count,
                                rest: outcomes.filter { $0 == .rest }.count
                            )
                        }
                        result.append(SkyLabPoCHoldRow(
                            visionRevision: revision, size: size,
                            exclusionThreshold: holdPlan.exclusionThreshold,
                            coverageThreshold: holdPlan.coverageThreshold,
                            holdThreshold: holdThreshold,
                            comparableCount: comparable.count, counts: counts
                        ))
                    }
                }
            }
            return result
        }

        // MARK: - 2 本の線（タスク 17.7 の後の測り直し）

        /// 屋内・書類の線と保留の線は出荷版の設定から取る（ここに写しを持たない）。
        /// 保留の線より低いラベルの線は、保留の線と同じ結果になるので作らない
        static let defaultLinePlan: SkyLabPoCLinePlan = {
            let lines = SkyAlbumConfiguration.current.classifier.thresholds
            return SkyLabPoCLinePlan(
                exclusionThreshold: lines.exclusion,
                holdThreshold: lines.hold,
                coverageThresholds: defaultThresholds,
                skyLabelThresholds: defaultThresholds.filter { $0 >= lines.hold }
            )
        }()

        /// 2 本の線を動かす前に、写真 1 枚について 1 回だけ取っておく点数
        private struct LineScores {
            let truth: SkyLabTruth
            /// 屋内・書類の点数
            let exclusion: Double
            /// 空・雲のラベルの点数
            let skyLabel: Double
            /// 空の面積
            let coverage: Double
        }

        /// 大きさ（samples に出てくる順）× combinedRevisions の順 × 面積の線の順 × ラベルの線の順で、行を全部作る。
        /// 出す条件は保留の行と同じ（面積と、空・雲と屋内・書類の両方のラベルを使うため）。
        /// 語の照合は重いので、点数を写真ごとに 1 回だけ取ってから線を動かす（マスごとに照合しない）。
        /// ラベルの線は Float に丸めて比べ、空の面積は Double のまま比べる（ほかの行と同じ）
        static func lineRows(
            samples: [SkyLabPoCSample], plan: SkyLabPoCEvaluationPlan, linePlan: SkyLabPoCLinePlan
        ) -> [SkyLabPoCLineRow] {
            guard plan.measuresCoverage else { return [] }

            var sizes: [SkyLabPoCImageSize] = []
            for sample in samples where !sizes.contains(sample.size) {
                sizes.append(sample.size)
            }

            var result: [SkyLabPoCLineRow] = []
            for size in sizes {
                let comparable = comparableSamples(samples, size: size, plan: plan)
                for revision in plan.combinedRevisions {
                    let scores = comparable.map { sample -> LineScores in
                        let labels = sample.visionLabels[revision] ?? [:]
                        return LineScores(
                            truth: sample.truth,
                            exclusion: exclusionScore(labels, exclusionMatcher: plan.exclusionMatcher),
                            skyLabel: visionSkyScore(labels, skyMatcher: plan.skyMatcher),
                            coverage: sample.skyCoverage ?? 0
                        )
                    }
                    for coverageThreshold in linePlan.coverageThresholds {
                        for skyLabelThreshold in linePlan.skyLabelThresholds {
                            result.append(SkyLabPoCLineRow(
                                visionRevision: revision, size: size,
                                exclusionThreshold: linePlan.exclusionThreshold,
                                holdThreshold: linePlan.holdThreshold,
                                coverageThreshold: coverageThreshold, skyLabelThreshold: skyLabelThreshold,
                                comparableCount: comparable.count,
                                counts: lineCounts(
                                    scores, coverageThreshold: coverageThreshold,
                                    skyLabelThreshold: skyLabelThreshold, linePlan: linePlan
                                )
                            ))
                        }
                    }
                }
            }
            return result
        }

        /// 1 枚を、屋内・書類 → 保留の線 → 面積とラベルの 2 本の線 の順に振り分ける（出荷版の規則と同じ順）
        private static func lineOutcome(
            _ scores: LineScores, coverageThreshold: Double, skyLabelThreshold: Double, linePlan: SkyLabPoCLinePlan
        ) -> HoldOutcome {
            if meetsThreshold(scores.exclusion, labelThreshold(linePlan.exclusionThreshold)) { return .excluded }
            guard meetsThreshold(scores.skyLabel, labelThreshold(linePlan.holdThreshold)) else { return .rest }
            if meetsThreshold(scores.coverage, coverageThreshold),
               meetsThreshold(scores.skyLabel, labelThreshold(skyLabelThreshold))
            {
                return .sky
            }
            return .held
        }

        private static func lineCounts(
            _ scores: [LineScores], coverageThreshold: Double, skyLabelThreshold: Double, linePlan: SkyLabPoCLinePlan
        ) -> [SkyLabPoCHoldCounts] {
            SkyLabTruth.allCases.map { truth in
                let outcomes = scores.filter { $0.truth == truth }.map {
                    lineOutcome(
                        $0, coverageThreshold: coverageThreshold, skyLabelThreshold: skyLabelThreshold,
                        linePlan: linePlan
                    )
                }
                return SkyLabPoCHoldCounts(
                    truth: truth,
                    excluded: outcomes.filter { $0 == .excluded }.count,
                    sky: outcomes.filter { $0 == .sky }.count,
                    held: outcomes.filter { $0 == .held }.count,
                    rest: outcomes.filter { $0 == .rest }.count
                )
            }
        }

        // MARK: - 内部

        private static func maxConfidence(_ labels: [String: Float], matcher: VisionSkyLabelMatcher) -> Double {
            var best: Float = 0
            for (identifier, confidence) in labels where matcher.matches(identifier) {
                if confidence > best { best = confidence }
            }
            return Double(best)
        }

        private static func makeRow(
            method: SkyLabPoCMethodKey,
            size: SkyLabPoCImageSize,
            threshold: Double,
            exclusionThreshold: Double?,
            comparable: [SkyLabPoCSample],
            predictsSky: (SkyLabPoCSample) -> Bool
        ) -> SkyLabPoCEvaluationRow {
            let counts = SkyLabTruth.allCases.map { truth -> SkyLabPoCCategoryCounts in
                let ofTruth = comparable.filter { $0.truth == truth }
                let sky = ofTruth.filter(predictsSky).count
                return SkyLabPoCCategoryCounts(truth: truth, predictedSky: sky, predictedNotSky: ofTruth.count - sky)
            }
            return SkyLabPoCEvaluationRow(
                method: method, size: size, threshold: threshold, exclusionThreshold: exclusionThreshold,
                comparableCount: comparable.count, counts: counts,
                metrics: SkyLabPoCPositiveRule.allCases.map { metrics(counts: counts, rule: $0) }
            )
        }
    }

    // Release に入らないことを確かめる目印（タスク 2.3。決まりは SkyAlbumLabMarks の説明）
    extension SkyAlbumLabMarks {
        static let evaluation = "SKYALBUMLAB-MARK-EVALUATION"
    }
#endif
