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
        /// revision → その revision の Vision の部品が返したラベルの信頼度（空・雲、屋内・書類、物の語で選んだもの）。
        /// 部品が失敗した revision・測らなかった revision は入れない
        let visionLabels: [Int: [String: Float]]
        /// 方式B の空の面積。測らなかった・失敗なら nil
        let skyCoverage: Double?
        /// 「空は一部」の写真のうち、「空が主体」のアルバムにもいるもの（物も見る表では、主体にだけ数える）。
        /// 持つのは印だけで、どの写真かは持たない
        var alsoInMain = false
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

    // MARK: - 物も見る表の数え方（2 本の線で分かれなかった後の測り直し）

    /// 「はっきり写っているか」を見る物の組。
    /// 語は、結果を見る前に固定した（2026-12-17 に利用者が承認。表を見てから良い語を選び直すと、数が甘く出るため）。
    /// 当て方は空・雲の語と同じ（語の完全一致）。vehicle は「vehicle_toy」に、street は「street_sign」にも当たるが、削らない
    enum SkyLabPoCObjectGroup: String, Codable, Sendable, CaseIterable {
        case people, vehicle, animalFood, building, structure, plant, ground
        /// まとめ＝人＋乗り物＋動物・食べ物＋建物
        case together

        var exactTokens: Set<String> {
            switch self {
            case .people: ["people"]
            case .vehicle: ["vehicle", "conveyance"]
            case .animalFood: ["animal", "food"]
            case .building: ["building"]
            case .structure: ["structure"]
            case .plant: ["plant", "vegetation"]
            case .ground: ["land", "road", "street"]
            case .together:
                // 4 つの組から作る（語を 2 か所に書かない）
                [Self.people, .vehicle, .animalFood, .building].reduce(into: []) { $0.formUnion($1.exactTokens) }
            }
        }

        var matcher: VisionSkyLabelMatcher {
            VisionSkyLabelMatcher(exactTokens: exactTokens)
        }

        /// どれかの組で使う語の全部（Vision の部品が返すラベルを選ぶのに使う）
        static var allTokens: Set<String> {
            allCases.reduce(into: []) { $0.formUnion($1.exactTokens) }
        }
    }

    /// 物も見る表の 1 マス。今の出荷版の規則で「空」になる写真のうち、
    /// 組の物の点数が objectThreshold 以上で、しかも空の面積が coverageLimit より小さいものを「保留」へ回した数
    struct SkyLabPoCObjectRow: Codable, Equatable, Sendable {
        let group: SkyLabPoCObjectGroup
        /// 物の線（動かす）。0.0 は、どの写真も届く＝物を見ずに面積だけで分けたのと同じ
        let objectThreshold: Double
        /// 空の面積の上限（動かす）。これ以上に空が広い写真は、物が写っていても空のまま。nil＝上限なし（広くても保留）
        let coverageLimit: Double?
        /// SkyLabTruth.allCases の順・3 つ全部。4 つの意味は 2 本の線の行と同じ。
        /// 「空は一部」は、主体のアルバムにもいる写真を除いた数
        let counts: [SkyLabPoCHoldCounts]
    }

    /// 物も見る表（revision と大きさの組ごとに 1 つ）。線を動かしても変わらない数は、行でなくここに 1 回だけ持つ
    struct SkyLabPoCObjectTable: Codable, Equatable, Sendable {
        /// 屋内・書類と空・雲と物のラベルを取った revision（どれも同じ revision のラベルだけを見る）
        let visionRevision: Int
        let size: SkyLabPoCImageSize
        // 今の出荷版の 3 本の線（固定）
        let exclusionThreshold: Double
        let holdThreshold: Double
        let coverageThreshold: Double
        /// 比べる集合（2.2）の枚数。評価の行と同じ集合なので、両方のアルバムにいる写真は 2 回数える
        let comparableCount: Int
        /// そのうち、主体にもいるので「空は一部」に数えなかった枚数。
        /// comparableCount ＝ 3 区分の合計 ＋ この枚数
        let alsoInMainCount: Int
        /// 物を見ないとき（今の出荷版の規則）の数
        let shippedCounts: [SkyLabPoCHoldCounts]
        /// 組の順 × 物の線の順 × 上限の順
        let rows: [SkyLabPoCObjectRow]
    }

    /// 物も見る表を作るときに固定する値と、動かす組・物の線・上限
    struct SkyLabPoCObjectPlan: Sendable {
        let exclusionThreshold: Double
        let holdThreshold: Double
        let coverageThreshold: Double
        let groups: [SkyLabPoCObjectGroup]
        let objectThresholds: [Double]
        let coverageLimits: [Double?]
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

        // MARK: - 物も見る表（2 本の線で分かれなかった後の測り直し）

        /// 0.0, 0.1, …, 0.9（整数から作る＝浮動小数の刻みの誤差を入れない）
        static let defaultObjectThresholds: [Double] = (0 ... 9).map { Double($0) / 10.0 }

        /// 空の面積の上限。最後の nil は上限なし
        static let defaultCoverageLimits: [Double?] = [0.3, 0.4, 0.5, 0.6, 0.7, nil]

        /// 3 本の固定の線は出荷版の設定から取る（ここに写しを持たない）
        static let defaultObjectPlan: SkyLabPoCObjectPlan = {
            let lines = SkyAlbumConfiguration.current.classifier.thresholds
            return SkyLabPoCObjectPlan(
                exclusionThreshold: lines.exclusion, holdThreshold: lines.hold, coverageThreshold: lines.coverage,
                groups: SkyLabPoCObjectGroup.allCases,
                objectThresholds: defaultObjectThresholds, coverageLimits: defaultCoverageLimits
            )
        }()

        /// 線や上限を動かす前に、写真 1 枚について 1 回だけ取っておく値
        private struct ObjectScores {
            let truth: SkyLabTruth
            /// 物を見ないとき（今の出荷版の規則）の行き先
            let shipped: HoldOutcome
            /// 空の面積
            let coverage: Double
            /// 組ごとの物の点数＝組の語に当たるラベルの信頼度の最大値（無ければ 0）
            let objects: [SkyLabPoCObjectGroup: Double]
        }

        /// 大きさ（samples に出てくる順）× combinedRevisions の順で表を作り、
        /// 表の中は 組の順 × 物の線の順 × 上限の順で行を並べる。出す条件は 2 本の線の行と同じ。
        /// 語の照合は重いので、点数を写真ごとに 1 回だけ取ってから線と上限を動かす
        static func objectTables(
            samples: [SkyLabPoCSample], plan: SkyLabPoCEvaluationPlan, objectPlan: SkyLabPoCObjectPlan
        ) -> [SkyLabPoCObjectTable] {
            guard plan.measuresCoverage else { return [] }

            var sizes: [SkyLabPoCImageSize] = []
            for sample in samples where !sizes.contains(sample.size) {
                sizes.append(sample.size)
            }

            var result: [SkyLabPoCObjectTable] = []
            for size in sizes {
                let comparable = comparableSamples(samples, size: size, plan: plan)
                // 主体のアルバムにもいる写真は、主体にだけ数える（一部の側の 1 回を外す）
                let counted = comparable.filter { !$0.alsoInMain }
                for revision in plan.combinedRevisions {
                    let scores = objectScores(counted, revision: revision, plan: plan, objectPlan: objectPlan)
                    var rows: [SkyLabPoCObjectRow] = []
                    for group in objectPlan.groups {
                        for objectThreshold in objectPlan.objectThresholds {
                            for coverageLimit in objectPlan.coverageLimits {
                                rows.append(SkyLabPoCObjectRow(
                                    group: group, objectThreshold: objectThreshold, coverageLimit: coverageLimit,
                                    counts: objectCounts(scores) {
                                        objectOutcome(
                                            $0, group: group, objectThreshold: objectThreshold, coverageLimit: coverageLimit
                                        )
                                    }
                                ))
                            }
                        }
                    }
                    result.append(SkyLabPoCObjectTable(
                        visionRevision: revision, size: size,
                        exclusionThreshold: objectPlan.exclusionThreshold, holdThreshold: objectPlan.holdThreshold,
                        coverageThreshold: objectPlan.coverageThreshold,
                        comparableCount: comparable.count, alsoInMainCount: comparable.count - counted.count,
                        shippedCounts: objectCounts(scores) { $0.shipped }, rows: rows
                    ))
                }
            }
            return result
        }

        /// 今の規則の行き先は、2 本の線の行の振り分け（lineOutcome）に出荷版の線を渡して取る（規則をもう 1 つ書かない）
        private static func objectScores(
            _ samples: [SkyLabPoCSample], revision: Int, plan: SkyLabPoCEvaluationPlan, objectPlan: SkyLabPoCObjectPlan
        ) -> [ObjectScores] {
            let shippedLines = SkyLabPoCLinePlan(
                exclusionThreshold: objectPlan.exclusionThreshold, holdThreshold: objectPlan.holdThreshold,
                coverageThresholds: [objectPlan.coverageThreshold], skyLabelThresholds: [objectPlan.holdThreshold]
            )
            let matchers = objectPlan.groups.map { (group: $0, matcher: $0.matcher) }
            return samples.map { sample -> ObjectScores in
                let labels = sample.visionLabels[revision] ?? [:]
                let coverage = sample.skyCoverage ?? 0
                let lineScores = LineScores(
                    truth: sample.truth,
                    exclusion: exclusionScore(labels, exclusionMatcher: plan.exclusionMatcher),
                    skyLabel: visionSkyScore(labels, skyMatcher: plan.skyMatcher),
                    coverage: coverage
                )
                var objects: [SkyLabPoCObjectGroup: Double] = [:]
                for (group, matcher) in matchers {
                    objects[group] = maxConfidence(labels, matcher: matcher)
                }
                return ObjectScores(
                    truth: sample.truth,
                    shipped: lineOutcome(
                        lineScores, coverageThreshold: objectPlan.coverageThreshold,
                        skyLabelThreshold: objectPlan.holdThreshold, linePlan: shippedLines
                    ),
                    coverage: coverage, objects: objects
                )
            }
        }

        /// 今の規則で「空」の写真だけを見て、物がはっきり写っていて、しかも空が上限より狭ければ「保留」へ回す。
        /// ほかの行き先は変えない。上限ちょうどの写真は空のまま（広い側）。
        /// 物の線はラベルの線なので Float に丸め、空の面積は Double のまま比べる（ほかの行と同じ）
        private static func objectOutcome(
            _ scores: ObjectScores, group: SkyLabPoCObjectGroup, objectThreshold: Double, coverageLimit: Double?
        ) -> HoldOutcome {
            guard scores.shipped == .sky else { return scores.shipped }
            guard meetsThreshold(scores.objects[group] ?? 0, labelThreshold(objectThreshold)) else { return .sky }
            if let coverageLimit, scores.coverage >= coverageLimit { return .sky }
            return .held
        }

        private static func objectCounts(
            _ scores: [ObjectScores], outcome: (ObjectScores) -> HoldOutcome
        ) -> [SkyLabPoCHoldCounts] {
            SkyLabTruth.allCases.map { truth in
                let outcomes = scores.filter { $0.truth == truth }.map(outcome)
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
