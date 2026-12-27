//
//  SkyPhotoClassifier.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの判定（Kiro sky-photo-auto-album タスク 7.2・設計の「判定」の節）
//
//  - 信号を取る部品（方式A＝Vision のラベル・方式B＝空の面積）と、信号から区分を決める規則を分ける。
//    出荷版は、採った部品と規則を組んだ ComposedSkyPhotoClassifier だけを使う
//  - 門 6（2026-11-25）で組み合わせに決めた（D15）。規則は SkyCombinedVerdictPolicy、組み方は SkyPhotoClassifierAssembly
//  - 判定は端末の中だけで行い、ネットワークに触れない（14.4）。import は CoreGraphics・Foundation・ImageIO だけ。
//    Vision を呼ぶのは VisionLabelSignalExtractor.swift の中だけ（VNClassifyImageRequest は iOS 13 から。16.8）
//  - 判定の画像と信号の型・信号を取る部品の口は、段階0の試作（DebugTools/SkyAlbumLab）から移した
//  - 線（しきい値）・規則の版・画像の長辺・revision の値は、本機能の設定（タスク 7.3）から渡す。ここに値を焼き込まない
//  - 画像・信号・数値のスコアは記録に残さない（2.8・14.2）。結果に残るのは区分と版だけ
//

import CoreGraphics
import Foundation
import ImageIO

// MARK: - 判定用の画像と信号（段階0の試作から移した）

/// 判定用の画像（メモリの上だけ）
struct SkyClassificationImage: @unchecked Sendable {
    let cgImage: CGImage
    let orientation: CGImagePropertyOrientation
    let isDegraded: Bool
    /// 画像を頼む前の、写真の編集日時（10.9・タスク21.5）。判定には使わず、記録に残して次の差分で比べる。
    /// 写真ライブラリから取らない画像（試作の道具・テスト）では nil のまま
    var modificationDate: Date?
}

/// ラベルの信頼度（方式Aの部品が選んだ語のもの）と、空の面積。記録には残さない
struct SkySignals: Equatable, Sendable {
    var labelConfidences: [String: Float]
    var skyCoverage: Double?
    var maskConfidence: Double?
}

/// 信号を取る部品の口（方式Aと方式Bの部品がこれに従う）
protocol SkySignalExtracting: Sendable {
    /// 部品に渡す画像の長辺
    var inputLongSide: Int { get }
    func signals(for image: SkyClassificationImage) async throws -> SkySignals
}

// MARK: - 規則と判定の口

/// 信号から区分を決める規則の口
protocol SkyVerdictPolicy: Sendable {
    /// この規則で判定した結果に添える版
    var version: SkyClassifierVersion { get }
    func classify(_ signals: SkySignals) -> SkyClassification
}

/// 1 枚の画像を判定する口（スキャンはこれだけを使う）
protocol SkyPhotoClassifying: Sendable {
    /// 判定の版（方式・Vision の revision・規則の版。D13）
    var version: SkyClassifierVersion { get }
    /// 判定用の画像の長辺（この大きさで画像を取ってから渡す）
    var inputLongSide: Int { get }
    func classify(_ image: SkyClassificationImage) async throws -> SkyClassification
}

extension SkyPhotoClassifying {
    /// 判定して、結果に判定の版を添える（2.1・2.2）。
    /// 記録に書く形（SkyJudgeOutcome.judged）で返すので、呼び出し側が版を別に持ち回らなくてよい。
    /// 版が上がった判定を使えば、これから判定する写真に新しい版が付く（10.5）
    func judge(_ image: SkyClassificationImage) async throws -> SkyJudgeOutcome {
        let classification = try await classify(image)
        return .judged(classification, version)
    }
}

// MARK: - 規則（組み合わせ・D15）

/// 規則の線（しきい値）。値は本機能の設定（タスク 7.3）から渡す
struct SkyVerdictThresholds: Equatable, Sendable {
    /// 屋内・書類のラベルの信頼度（いちばん高いもの）がこれ以上なら非該当
    var exclusion: Double
    /// 空の面積がこれ以上で、空・雲のラベルも hold の線に届けば空（面積だけで決める端末では、これだけで空）
    var coverage: Double
    /// 空・雲のラベルの信頼度（いちばん高いもの）がこれに届かなければ、空にも保留にもしない。
    /// 届いた写真は、空の面積も届けば空、届かなければ保留（2026-12-16 の見直しで空にも使う線になった・D15）
    var hold: Double
    /// 空の面積がこれ以上の「空」を高信頼度にする（D17）。
    /// nil なら高信頼度を出さない。出荷版の設定には、2026-12-23 にタスク 18.3 で 0.70 を入れた
    var highConfidenceCoverage: Double?
}

/// 組み合わせの規則（D15）。
///
/// 1 枚を次の順に振り分ける
///   1. 屋内・書類のラベルの信頼度（いちばん高いもの）が線以上 → 非該当
///   2. 空・雲のラベルの信頼度（いちばん高いもの）が線未満 → 非該当
///   3. 空の面積が線以上 → 空
///   4. 残り（ラベルだけが届いた）→ 保留
/// - 空は、空の面積と空・雲のラベルの両方が届いたときだけ（2026-12-16 の見直し・利用者の決定・タスク 17.7）。
///   前の規則（版 1。段階0の試作で測った振り分け・タスク 5.3）は、面積だけが届いた写真も空にしていた
/// - 等しいときは線を満たす側にする
/// - ラベルの線（1 と 2）は Float に丸めてから比べる。ラベルの信頼度は Float なので、丸めないと
///   Float の 0.7 が Double の 0.7 よりわずかに小さく、「ちょうど」が外れる。空の面積は Double のまま比べる
/// - 空の面積が届いていなければ 0 として扱う（試作の数え方と同じ）
/// - 屋内・書類のラベルが端末の一覧に 1 つも無いとき（mode = .coverageOnly）は 3 だけで決める。
///   空・雲のラベルが届いても保留を出さない（D15）。高信頼度も出さない（D17）
struct SkyCombinedVerdictPolicy: SkyVerdictPolicy {
    /// 規則の形
    enum Mode: Equatable, Sendable {
        /// 屋内・書類のラベルがある端末。ラベルはこの revision のものだけを見る
        case combined(visionRevision: Int)
        /// 屋内・書類のラベルが 1 つも無い端末。空の面積だけで決める
        case coverageOnly
    }

    let mode: Mode
    let thresholds: SkyVerdictThresholds
    /// 規則の版（値は設定から渡す）
    let rulesVersion: Int
    /// 空・雲の語
    let skyMatcher: VisionSkyLabelMatcher
    /// 屋内・書類の語
    let exclusionMatcher: VisionSkyLabelMatcher

    init(
        mode: Mode,
        thresholds: SkyVerdictThresholds,
        rulesVersion: Int,
        skyMatcher: VisionSkyLabelMatcher = .skyCloud,
        exclusionMatcher: VisionSkyLabelMatcher = .indoorDocument
    ) {
        self.mode = mode
        self.thresholds = thresholds
        self.rulesVersion = rulesVersion
        self.skyMatcher = skyMatcher
        self.exclusionMatcher = exclusionMatcher
    }

    /// 実際に使った方式を版に書く。
    /// 面積だけで決める端末は「空の面積」・revision なし（ラベルを判定に使っていないため）
    var version: SkyClassifierVersion {
        switch mode {
        case let .combined(visionRevision):
            SkyClassifierVersion(method: .combined, visionRevision: visionRevision, rulesVersion: rulesVersion)
        case .coverageOnly:
            SkyClassifierVersion(method: .skyCoverage, visionRevision: nil, rulesVersion: rulesVersion)
        }
    }

    func classify(_ signals: SkySignals) -> SkyClassification {
        let coverage = signals.skyCoverage ?? 0
        switch mode {
        case .coverageOnly:
            if coverage >= thresholds.coverage {
                return SkyClassification(verdict: .sky, isHighConfidence: false)
            }
            return SkyClassification(verdict: .nonSky, isHighConfidence: false)

        case .combined:
            let labels = signals.labelConfidences
            let exclusion = Self.maxConfidence(labels, matcher: exclusionMatcher)
            if exclusion >= Self.labelLine(thresholds.exclusion) {
                return SkyClassification(verdict: .nonSky, isHighConfidence: false)
            }
            // 空・雲のラベルが届かない写真は、面積が大きくても空にしない
            // （面積は色や明るさで見る値なので、空に似た色の物でも届くため）
            let sky = Self.maxConfidence(labels, matcher: skyMatcher)
            guard sky >= Self.labelLine(thresholds.hold) else {
                return SkyClassification(verdict: .nonSky, isHighConfidence: false)
            }
            if coverage >= thresholds.coverage {
                // 高信頼度の線が無い（nil の）ときは、いつも false
                let isHigh = thresholds.highConfidenceCoverage.map { coverage >= $0 } ?? false
                return SkyClassification(verdict: .sky, isHighConfidence: isHigh)
            }
            return SkyClassification(verdict: .hold, isHighConfidence: false)
        }
    }

    // MARK: - 内部

    /// ラベルの線を Float に丸める（上の説明の 2 つ目の点）
    private static func labelLine(_ threshold: Double) -> Double {
        Double(Float(threshold))
    }

    /// matcher に当たるラベルの信頼度のいちばん高いもの（当たるものが無ければ 0）
    private static func maxConfidence(_ labels: [String: Float], matcher: VisionSkyLabelMatcher) -> Double {
        var best: Float = 0
        for (identifier, confidence) in labels where matcher.matches(identifier) {
            if confidence > best { best = confidence }
        }
        return Double(best)
    }
}

// MARK: - 部品と規則を組んだ判定

/// 採った部品と規則を組んだ判定（出荷版はこれだけを使う）
///
/// - 部品を順に 1 回ずつ呼び、信号を 1 つにまとめてから規則に渡す（Vision は 1 枚につき 1 回）
/// - まとめ方：ラベルは同じ名前なら大きい方。空の面積と確からしさは、先に値を返した部品のものを使う
/// - 版は規則の版をそのまま使う（判定の版を部品の組みと別に持たない）
/// - 長辺は部品のうちいちばん大きいもの（その大きさで 1 枚取り、方式Bは中で解析の格子へ縮める）
/// - 部品のエラーは包まずにそのまま投げる（未処理の理由に直すのはスキャンの仕事）
/// - 端末に縮小版しか無い写真（isDegraded）は、区分はそのままで、高信頼度にはしない（自動追加に使わない）
struct ComposedSkyPhotoClassifier: SkyPhotoClassifying {
    let extractors: [any SkySignalExtracting]
    let policy: any SkyVerdictPolicy

    init(extractors: [any SkySignalExtracting], policy: any SkyVerdictPolicy) {
        self.extractors = extractors
        self.policy = policy
    }

    var version: SkyClassifierVersion { policy.version }

    var inputLongSide: Int { extractors.map(\.inputLongSide).max() ?? 0 }

    func classify(_ image: SkyClassificationImage) async throws -> SkyClassification {
        var merged = SkySignals(labelConfidences: [:], skyCoverage: nil, maskConfidence: nil)
        for extractor in extractors {
            let signals = try await extractor.signals(for: image)
            for (identifier, confidence) in signals.labelConfidences {
                if let current = merged.labelConfidences[identifier], current >= confidence { continue }
                merged.labelConfidences[identifier] = confidence
            }
            if merged.skyCoverage == nil { merged.skyCoverage = signals.skyCoverage }
            if merged.maskConfidence == nil { merged.maskConfidence = signals.maskConfidence }
        }
        let classification = policy.classify(merged)
        guard image.isDegraded else {
            return classification
        }
        // 縮小版の小さな画像の判定は、確認なしで入れる根拠にしない。空なら確認待ちに回る（2026-12-27 の利用者の決定）
        return SkyClassification(verdict: classification.verdict, isHighConfidence: false)
    }
}

// MARK: - 採った形で組む

/// 採った形（組み合わせ・D15）で判定を組む
enum SkyPhotoClassifierAssembly {
    /// 判定を組む。
    ///
    /// - revision: 方式Aで使う Vision の revision（設定で決める・D13）。部品と版の両方にこの 1 つの値を使う
    /// - inputLongSide: 部品に渡す画像の長辺（D15）。方式Aと方式Bの両方に同じ値を使う
    /// - 方式Aの部品は、空・雲と屋内・書類の語を合わせて用意する（分類は 1 枚 1 回で両方を取り、分けるのは規則）
    /// - 屋内・書類のラベルが端末にあるかは、1 枚の結果でなく、方式Aの部品が選んだ端末のラベルの一覧で決める。
    ///   1 つも無ければ空の面積だけで判定する（保留も出さない・D15）。そのときは方式Aの部品を組まない（使わないため）
    /// - revision がこの OS で使えなければ、VisionLabelSignalExtractor.prepare のエラーをそのまま投げる
    ///   （設定の誤りなので、黙って面積だけの判定に替えない）
    static func make(
        revision: Int,
        inputLongSide: Int,
        thresholds: SkyVerdictThresholds,
        rulesVersion: Int,
        vision: any SkyLabVisionClassifying = VNSkyLabVisionClassifier(),
        coverageProvider: any SkyMaskProviderProtocol = HeuristicSkyMaskProvider(),
        skyMatcher: VisionSkyLabelMatcher = .skyCloud,
        exclusionMatcher: VisionSkyLabelMatcher = .indoorDocument
    ) throws -> ComposedSkyPhotoClassifier {
        let coverage = SkyCoverageSignalExtractor(inputLongSide: inputLongSide, provider: coverageProvider)
        let labelMatcher = VisionSkyLabelMatcher(exactTokens: skyMatcher.exactTokens.union(exclusionMatcher.exactTokens))
        let setup = try VisionLabelSignalExtractor.prepare(
            revision: revision, inputLongSide: inputLongSide, matcher: labelMatcher, vision: vision
        )

        // 方式Aの部品が返すラベル（＝選んだ語に当たった端末のラベル）に、屋内・書類のものがあるか
        if case let .ready(labels) = setup,
           labels.catalog.skyCloudIdentifiers.contains(where: { exclusionMatcher.matches($0) })
        {
            let policy = SkyCombinedVerdictPolicy(
                mode: .combined(visionRevision: labels.revision),
                thresholds: thresholds, rulesVersion: rulesVersion,
                skyMatcher: skyMatcher, exclusionMatcher: exclusionMatcher
            )
            return ComposedSkyPhotoClassifier(extractors: [labels, coverage], policy: policy)
        }

        let policy = SkyCombinedVerdictPolicy(
            mode: .coverageOnly,
            thresholds: thresholds, rulesVersion: rulesVersion,
            skyMatcher: skyMatcher, exclusionMatcher: exclusionMatcher
        )
        return ComposedSkyPhotoClassifier(extractors: [coverage], policy: policy)
    }
}
