//
//  VisionLabelSignalExtractor.swift
//  Soramoyou
//
//  空写真の自動アルバムの方式A（Vision のラベル）の信号の部品 ⭐️
//  （Kiro sky-photo-auto-album タスク 1.2 で試作に作り、タスク 7.2 で出荷版の置き場へ移した）
//
//  - 門 6 で組み合わせ（D15）を採ったので、方式Aの部品は出荷版でも使う。組み方は SkyPhotoClassifier.swift
//  - 判定の前に supportedIdentifiers() を記録し、選ぶ語に当たるラベルの有無を示す（1.7）。
//    当たるラベルが無ければ .noSkyCloudLabels（1.8）
//  - 画像の向きを渡して分類し、選ぶ語に当たるラベルの信頼度だけを信号として返す（1.4）。
//    出荷版は空・雲と屋内・書類の語を合わせて選び、2 つに分けるのは規則の側（分類は 1 枚につき 1 回）
//  - 1 つの部品は 1 つの revision だけを持つ。どの revision を使うかは設定で決める（D13・タスク 7.3）。
//    試作で Revision1 と 2 の両方を測る決め方（VisionRevisionPlan）は試作の置き場に残した
//  - 端末の中だけで判定する。import は Vision・CoreGraphics・Foundation・ImageIO だけ（1.15・14.4）
//  - 記録やファイル出力・print・ログ・画面はここに作らない
//  - 本物の Vision（VNSkyLabVisionClassifier）は単体テストで呼ばない。方式Aはシミュレーターで
//    誤った結果を返す報告があるため、実機でだけ通す
//  - 型の名前の SkyLab は試作のときの名前のまま（改名はこのタスクではしない）
//

import CoreGraphics
import Foundation
import ImageIO
import Vision

// MARK: - Vision を呼ぶ口

/// 1 つのラベルの信頼度
struct SkyLabLabelScore: Equatable, Sendable {
    let identifier: String
    let confidence: Float
}

/// Vision の分類を呼ぶ口。テストでは偽物に替える（本物は VNSkyLabVisionClassifier）
protocol SkyLabVisionClassifying: Sendable {
    /// この OS が対応する VNClassifyImageRequest の revision の一覧
    func supportedRevisions() -> IndexSet
    /// 指定した revision で使えるラベルの全部
    func supportedIdentifiers(revision: Int) throws -> [String]
    /// 指定した revision で画像を分類し、返ってきたラベルを全部返す（絞り込みは呼び出し側）
    func classify(_ image: SkyClassificationImage, revision: Int) throws -> [SkyLabLabelScore]
}

/// 方式Aの失敗
enum SkyLabVisionError: Error, Equatable, Sendable {
    /// この OS が対応しない revision を指定された
    case revisionUnsupported(Int)
}

/// 本物の Vision を呼ぶ口。
/// 呼ぶたびに VNClassifyImageRequest を作る（VNRequest を保存プロパティに持たない＝Sendable のため）。
/// supportedIdentifiers() は「今の設定で」の一覧を返すので、revision を入れてから呼ぶ。
/// 単体テストでは呼ばない（実機のタスク 5.1 で通す）
struct VNSkyLabVisionClassifier: SkyLabVisionClassifying {
    func supportedRevisions() -> IndexSet {
        VNClassifyImageRequest.supportedRevisions
    }

    func supportedIdentifiers(revision: Int) throws -> [String] {
        let request = VNClassifyImageRequest()
        request.revision = revision
        return try request.supportedIdentifiers()
    }

    func classify(_ image: SkyClassificationImage, revision: Int) throws -> [SkyLabLabelScore] {
        // 1 枚ごとに、Vision の中の一時的な物を手放す（続けて何千枚も分類する間に溜めないため）
        try autoreleasepool {
            let request = VNClassifyImageRequest()
            request.revision = revision
            // 向きを渡す（回転した写真を横向きのまま分類して精度が落ちないように。1.4）
            let handler = VNImageRequestHandler(cgImage: image.cgImage, orientation: image.orientation, options: [:])
            // PoC は 1 枚ずつ順に流すので、同期の perform を呼んでよい
            try handler.perform([request])
            let observations = request.results ?? []
            return observations.map { SkyLabLabelScore(identifier: $0.identifier, confidence: $0.confidence) }
        }
    }
}

// MARK: - 空・雲のラベルを選ぶ規則

/// 空・雲に当たるラベルを選ぶ規則。
/// ラベル名の公式な一覧は公開されていないので、規則は外から渡せる形にし、PoC の既定値を持つ。
/// 小文字にして英数字以外で区切った「語」のどれかが exactTokens に完全一致したら当たり。
/// 部分一致にしない理由：「skyscraper」「skyline」を空と取り違えないため
struct VisionSkyLabelMatcher: Sendable {
    let exactTokens: Set<String>

    /// 空・雲の語（試作で測った語。門 6 の数字はこの語で出した）
    static let skyCloud = VisionSkyLabelMatcher(exactTokens: ["sky", "cloud", "clouds", "cloudy"])

    /// 屋内・書類の語（試作で測った語。D15「試作と同じ語の当て方で、端末のラベルの一覧から選ぶ」）
    static let indoorDocument = VisionSkyLabelMatcher(
        exactTokens: ["indoor", "interior", "room", "document", "text", "paper", "screenshot", "receipt"]
    )

    func matches(_ identifier: String) -> Bool {
        let tokens = identifier.lowercased().split { character in
            // 半角の英数字以外はすべて区切り（"blue_sky" や "night-sky" も語に分ける）
            !(character.isASCII && (character.isLetter || character.isNumber))
        }
        return tokens.contains { exactTokens.contains(String($0)) }
    }
}

// MARK: - ラベルの一覧

/// revision ごとのラベル一覧（要件 1.7 の記録の元。記録やファイル出力そのものは 2.1 の仕事）
struct VisionLabelCatalog: Equatable, Sendable {
    let revision: Int
    /// supportedIdentifiers() の全部（順はそのまま）
    let allIdentifiers: [String]
    /// 規則で当たったもの（allIdentifiers の順）
    let skyCloudIdentifiers: [String]

    var hasSkyCloudLabels: Bool { !skyCloudIdentifiers.isEmpty }
}

/// 方式Aを測れるか（要件 1.8 を型で表す）。
/// 「ラベルが無い」を空の辞書で表さない（空の辞書は「測ったが全部 0」と区別できなくなるため）
enum VisionLabelSetup: Sendable {
    case ready(VisionLabelSignalExtractor)
    /// 当たるラベルが無い。方式Aの数字を出さず、一覧だけを結果に残す
    case noSkyCloudLabels(VisionLabelCatalog)
}

// MARK: - 方式Aの信号の部品

/// 方式Aの信号の部品。1 つの部品は 1 つの revision だけを持つ
/// （Revision1 と 2 を測るときは部品を 2 つ作る）
struct VisionLabelSignalExtractor: SkySignalExtracting {
    let revision: Int
    /// D15（画像の大きさ）は未決なので、作るときに受ける
    let inputLongSide: Int
    let catalog: VisionLabelCatalog
    /// 分類の口（本物か偽物）
    let vision: any SkyLabVisionClassifying

    // init は internal（テストの壊した作りと、試作が直接作るため）。
    // 出荷版の組み方は prepare だけを使う（確かめを通らずに部品を作らないため）。
    // 試作は、prepare で確かめた後に、同じラベルの一覧で部品を作り直す（物の語に当たるラベルも返すため）

    /// 部品を用意する。
    /// revision が vision.supportedRevisions() に無ければ、supportedIdentifiers を呼ばずに
    /// revisionUnsupported を投げる。当たるラベルが無ければ .noSkyCloudLabels、あれば .ready
    static func prepare(
        revision: Int,
        inputLongSide: Int,
        matcher: VisionSkyLabelMatcher = .skyCloud,
        vision: any SkyLabVisionClassifying
    ) throws -> VisionLabelSetup {
        guard vision.supportedRevisions().contains(revision) else {
            throw SkyLabVisionError.revisionUnsupported(revision)
        }
        let all = try vision.supportedIdentifiers(revision: revision)
        let catalog = VisionLabelCatalog(
            revision: revision,
            allIdentifiers: all,
            skyCloudIdentifiers: all.filter { matcher.matches($0) }
        )
        guard catalog.hasSkyCloudLabels else {
            return .noSkyCloudLabels(catalog)
        }
        return .ready(
            VisionLabelSignalExtractor(
                revision: revision,
                inputLongSide: inputLongSide,
                catalog: catalog,
                vision: vision
            )
        )
    }

    /// 画像を分類し、catalog.skyCloudIdentifiers に入るラベルだけを返す。
    /// 同じ identifier が複数あれば大きい方。skyCoverage と maskConfidence は方式Aでは取れないので nil。
    /// vision のエラーはそのまま投げる。
    /// PoC は 1 枚ずつ順に流すので、中で同期の perform（vision.classify）を呼んでよい
    func signals(for image: SkyClassificationImage) async throws -> SkySignals {
        let scores = try vision.classify(image, revision: revision)
        let wanted = Set(catalog.skyCloudIdentifiers)
        var confidences: [String: Float] = [:]
        for score in scores where wanted.contains(score.identifier) {
            if let current = confidences[score.identifier], current >= score.confidence {
                continue
            }
            confidences[score.identifier] = score.confidence
        }
        return SkySignals(labelConfidences: confidences, skyCoverage: nil, maskConfidence: nil)
    }
}
