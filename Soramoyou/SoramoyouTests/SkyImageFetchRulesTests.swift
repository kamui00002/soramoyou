//
//  SkyImageFetchRulesTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの、判定用の画像と縮小画像を頼む条件と次の手のテスト（Kiro sky-photo-auto-album タスク 8.3）
//
//  - 本物の PHImageManager と写真ライブラリは呼ばない。頼む条件（PHImageRequestOptions）を組む関数と、
//    返ってきた 1 回から次の手を決める関数を、値だけで確かめる。頼む操作は、決まった答えを返す偽物に替える
//  - 確かめは決まりを破った点を一覧に集める形にし、本物と、わざと壊した作りの両方に同じものを掛ける
//  - 名前に PositiveControl が付くテストが陽性対照。XCTExpectFailure で「本物と同じ確かめが失敗すること」を確かめ、
//    さらに見つけた破れの一覧が、壊した所の分だけであることを確かめる
//  - ここで確かめるのは、条件と手の決め方だけ。本物の PhotoKit が、この条件で本当に通信せず・長辺を絞り・
//    端末に無いときに inCloud の印を付けるかは、ここでは確かめられない（実機で見る）
//

import CoreGraphics
import CoreImage
import Foundation
import Photos
@testable import Soramoyou
import UIKit
import XCTest

private typealias Rules = SkyImageFetchRules
private typealias Stage = SkyImageFetchRules.Stage

final class SkyImageFetchRulesTests: XCTestCase {
    // MARK: - 見本

    /// 高画質の段で返る見本の画像（向きは右。向きが渡るかを見るため）
    private static let imageA = UIImage(cgImage: SkyTestImages.first, scale: 1, orientation: .right)
    /// 縮小版の段で返る見本の画像
    private static let imageB = UIImage(cgImage: SkyTestImages.second, scale: 1, orientation: .up)
    /// CGImage の無い画像（CIImage だけで作る）
    private static let ciOnlyImage = UIImage(
        ciImage: CIImage(color: CIColor(red: 1, green: 0, blue: 0)).cropped(to: CGRect(x: 0, y: 0, width: 2, height: 2))
    )

    private static let ok = Rules.Attempt(image: imageA, isInCloud: false, isCancelled: false, failure: nil)
    private static let okDegraded = Rules.Attempt(image: imageB, isInCloud: false, isCancelled: false, failure: nil)
    private static let inCloud = Rules.Attempt(image: nil, isInCloud: true, isCancelled: false, failure: nil)
    private static let cancelled = Rules.Attempt(image: nil, isInCloud: false, isCancelled: true, failure: nil)
    private static let error = Rules.Attempt(image: nil, isInCloud: false, isCancelled: false, failure: .accessDenied)
    private static let empty = Rules.Attempt(image: nil, isInCloud: false, isCancelled: false, failure: nil)
    private static let imageAndError = Rules.Attempt(image: imageA, isInCloud: false, isCancelled: false, failure: .accessDenied)
    private static let inCloudAndError = Rules.Attempt(image: nil, isInCloud: true, isCancelled: false, failure: .accessDenied)

    // MARK: - 確かめ 1：判定用の画像の条件

    /// 判定用の画像の条件の決まりを破った点を集める（段 2 つ × 長辺 2 つ）
    /// - 通信しない（6.1）・非同期で頼む・段ごとの形式（高画質の段は高画質・縮小版の段は速い形式・D14）
    /// - 大きさは exact で絞り、縦横比を保って収め、長辺は渡した値（12.1）
    /// 長辺は決めた値（768）と別の値（384）の両方で見る（決めた値に取り替える作りを見分けるため）
    private func classificationRequestViolations(_ build: (Stage, Int) -> Rules.ImageRequest) -> [String] {
        var problems: [String] = []
        for stage in Stage.allCases {
            for longSide in [768, 384] {
                let request = build(stage, longSide)
                let name = "\(stage.rawValue)/\(longSide)"
                if request.options.isNetworkAccessAllowed { problems.append("\(name): 通信を許す") }
                if request.options.isSynchronous { problems.append("\(name): 同期で頼む") }
                if request.options.deliveryMode != Self.expectedDeliveryMode(stage) { problems.append("\(name): 頼む形式が違う") }
                if request.options.resizeMode != .exact { problems.append("\(name): 大きさを exact で絞らない") }
                if request.contentMode != .aspectFit { problems.append("\(name): 縦横比を保って収めない") }
                if request.targetSize != CGSize(width: longSide, height: longSide) { problems.append("\(name): 長辺が渡らない") }
            }
        }
        return problems
    }

    /// 段ごとに頼む形式（D14）
    private static func expectedDeliveryMode(_ stage: Stage) -> PHImageRequestOptionsDeliveryMode {
        switch stage {
        case .highQuality: .highQualityFormat
        case .degraded: .fastFormat
        }
    }

    func testClassificationRequestKeepsOfflineAsyncExactAndLongSide() {
        XCTAssertEqual(classificationRequestViolations(Rules.classificationRequest(stage:longSide:)), [])
    }

    /// 陽性対照：高画質の段で通信を許す作り
    func testClassificationRequestPositiveControlNetworkOnHighQuality() {
        let problems = classificationRequestViolations(BrokenClassificationRequest(networkOnHighQuality: true).build)
        XCTExpectFailure("高画質の段で通信を許す作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["highQuality/768: 通信を許す", "highQuality/384: 通信を許す"])
    }

    /// 陽性対照：縮小版の段で通信を許す作り
    func testClassificationRequestPositiveControlNetworkOnDegraded() {
        let problems = classificationRequestViolations(BrokenClassificationRequest(networkOnDegraded: true).build)
        XCTExpectFailure("縮小版の段で通信を許す作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["degraded/768: 通信を許す", "degraded/384: 通信を許す"])
    }

    /// 陽性対照：段の形式を入れ替える作り（1 段目が、試作の「縮小版を許すと速い形式」の形になる）
    func testClassificationRequestPositiveControlSwappedFormats() {
        let problems = classificationRequestViolations(BrokenClassificationRequest(swapFormats: true).build)
        XCTExpectFailure("段の形式を入れ替える作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, [
            "highQuality/768: 頼む形式が違う", "highQuality/384: 頼む形式が違う",
            "degraded/768: 頼む形式が違う", "degraded/384: 頼む形式が違う",
        ])
    }

    /// 陽性対照：長辺を渡された値でなく、いつも 768 にする作り
    func testClassificationRequestPositiveControlFixedLongSide() {
        let problems = classificationRequestViolations(BrokenClassificationRequest(fixedLongSide: 768).build)
        XCTExpectFailure("長辺を決めた値に取り替える作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["highQuality/384: 長辺が渡らない", "degraded/384: 長辺が渡らない"])
    }

    /// 陽性対照：同期で頼み、大きさを目安にし、枠を埋める形で頼む作り
    func testClassificationRequestPositiveControlSyncFastFill() {
        let problems = classificationRequestViolations(BrokenClassificationRequest(syncFastFill: true).build)
        XCTExpectFailure("同期・目安の大きさ・枠を埋める形の作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        let expected = ["highQuality/768", "highQuality/384", "degraded/768", "degraded/384"].flatMap { name in
            ["\(name): 同期で頼む", "\(name): 大きさを exact で絞らない", "\(name): 縦横比を保って収めない"]
        }
        XCTAssertEqual(problems, expected)
    }

    // MARK: - 確かめ 2：縮小画像の条件

    /// 縮小画像の条件の決まりを破った点を集める（段 2 つ × 大きさ 2 つ）
    /// - 通信しない・非同期で頼む・段ごとの形式は判定用と同じ
    /// - 大きさは目安（fast）にし、枠を埋める形（aspectFill）で、渡した大きさのまま頼む（7.1）
    /// 大きさは正方形と横長の 2 つで見る（判定用の条件を使い回す作りを見分けるため）
    private func thumbnailRequestViolations(_ build: (Stage, CGSize) -> Rules.ImageRequest) -> [String] {
        var problems: [String] = []
        for stage in Stage.allCases {
            for size in [CGSize(width: 120, height: 120), CGSize(width: 300, height: 200)] {
                let request = build(stage, size)
                let name = "\(stage.rawValue)/\(Int(size.width))x\(Int(size.height))"
                if request.options.isNetworkAccessAllowed { problems.append("\(name): 通信を許す") }
                if request.options.isSynchronous { problems.append("\(name): 同期で頼む") }
                if request.options.deliveryMode != Self.expectedDeliveryMode(stage) { problems.append("\(name): 頼む形式が違う") }
                if request.options.resizeMode != .fast { problems.append("\(name): 大きさを目安にしない") }
                if request.contentMode != .aspectFill { problems.append("\(name): 枠を埋める形でない") }
                if request.targetSize != size { problems.append("\(name): 大きさが渡らない") }
            }
        }
        return problems
    }

    func testThumbnailRequestKeepsOfflineAsyncFillAndSize() {
        XCTAssertEqual(thumbnailRequestViolations(Rules.thumbnailRequest(stage:pixelSize:)), [])
    }

    /// 陽性対照：どちらの段でも通信を許す作り
    func testThumbnailRequestPositiveControlNetwork() {
        let problems = thumbnailRequestViolations(BrokenThumbnailRequest(network: true).build)
        XCTExpectFailure("通信を許す作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, [
            "highQuality/120x120: 通信を許す", "highQuality/300x200: 通信を許す",
            "degraded/120x120: 通信を許す", "degraded/300x200: 通信を許す",
        ])
    }

    /// 陽性対照：大きさを渡された値でなく、いつも 120×120 にする作り
    func testThumbnailRequestPositiveControlFixedSize() {
        let problems = thumbnailRequestViolations(BrokenThumbnailRequest(fixedSize: CGSize(width: 120, height: 120)).build)
        XCTExpectFailure("大きさを取り替える作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["highQuality/300x200: 大きさが渡らない", "degraded/300x200: 大きさが渡らない"])
    }

    /// 陽性対照：判定用の条件（長い方の辺の正方形・exact・縦横比を保って収める）で頼む作り
    func testThumbnailRequestPositiveControlClassificationForm() {
        let problems = thumbnailRequestViolations { stage, size in
            Rules.classificationRequest(stage: stage, longSide: Int(max(size.width, size.height)))
        }
        XCTExpectFailure("判定用の条件を使い回す作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        let expected = Stage.allCases.flatMap { stage in
            [
                "\(stage.rawValue)/120x120: 大きさを目安にしない",
                "\(stage.rawValue)/120x120: 枠を埋める形でない",
                "\(stage.rawValue)/300x200: 大きさを目安にしない",
                "\(stage.rawValue)/300x200: 枠を埋める形でない",
                "\(stage.rawValue)/300x200: 大きさが渡らない",
            ]
        }
        XCTAssertEqual(problems, expected)
    }

    /// 陽性対照：同期で頼み、段の形式を入れ替える作り
    func testThumbnailRequestPositiveControlSyncSwappedFormats() {
        let problems = thumbnailRequestViolations(BrokenThumbnailRequest(syncSwapFormats: true).build)
        XCTExpectFailure("同期・形式の入れ替えの作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        let expected = ["highQuality/120x120", "highQuality/300x200", "degraded/120x120", "degraded/300x200"].flatMap { name in
            ["\(name): 同期で頼む", "\(name): 頼む形式が違う"]
        }
        XCTAssertEqual(problems, expected)
    }

    // MARK: - 確かめ 3：返ってきた 1 回を読む

    /// 画像と情報の辞書の見本（PhotoKit と同じく、印は NSNumber で入れる）
    private static let parseRows: [(name: String, image: UIImage?, info: [AnyHashable: Any]?, inCloud: Bool, cancelled: Bool, failure: SkyPhotoKitFailure?)] = [
        ("画像だけ", imageA, nil, false, false, nil),
        ("iCloud", nil, [PHImageResultIsInCloudKey: NSNumber(value: true)], true, false, nil),
        ("取り消し", nil, [PHImageCancelledKey: NSNumber(value: true)], false, true, nil),
        ("写真のエラー", nil, [PHImageErrorKey: NSError(domain: PHPhotosErrorDomain, code: PHPhotosError.Code.accessUserDenied.rawValue)], false, false, .accessDenied),
        ("ほかのエラー", nil, [PHImageErrorKey: NSError(domain: NSCocoaErrorDomain, code: 4)], false, false, .other),
        ("縮小版の印だけ", imageA, [PHImageResultIsDegradedKey: NSNumber(value: true)], false, false, nil),
    ]

    /// 返ってきた 1 回を読む決まりを破った点を集める
    /// - 画像はそのまま渡す・inCloud と取り消しの印を読む・エラーは種類に直す（14.3）
    /// - 縮小版の印のキーは、どの印にも使わない（「縮小版の印だけ」の行）
    private func parseViolations(_ parse: (UIImage?, [AnyHashable: Any]?) -> Rules.Attempt) -> [String] {
        var problems: [String] = []
        for row in Self.parseRows {
            let attempt = parse(row.image, row.info)
            if attempt.image !== row.image { problems.append("\(row.name): 画像がそのまま渡らない") }
            if attempt.isInCloud != row.inCloud { problems.append("\(row.name): iCloud の印が違う") }
            if attempt.isCancelled != row.cancelled { problems.append("\(row.name): 取り消しの印が違う") }
            if attempt.failure != row.failure { problems.append("\(row.name): エラーの種類が違う") }
        }
        return problems
    }

    func testAttemptReadsImageInCloudCancelledAndErrorKind() {
        XCTAssertEqual(parseViolations(Rules.attempt(image:info:)), [])
    }

    /// 陽性対照：画像を捨てる作り
    func testAttemptPositiveControlDropsImage() {
        let problems = parseViolations(BrokenParse(dropImage: true).parse)
        XCTExpectFailure("画像を捨てる作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["画像だけ: 画像がそのまま渡らない", "縮小版の印だけ: 画像がそのまま渡らない"])
    }

    /// 陽性対照：iCloud の印を、縮小版の印のキーから読む作り
    func testAttemptPositiveControlInCloudFromDegradedKey() {
        let problems = parseViolations(BrokenParse(inCloudFromDegradedKey: true).parse)
        XCTExpectFailure("iCloud の印を別のキーから読む作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["iCloud: iCloud の印が違う", "縮小版の印だけ: iCloud の印が違う"])
    }

    /// 陽性対照：取り消しの印を読まない作り
    func testAttemptPositiveControlIgnoresCancelled() {
        let problems = parseViolations(BrokenParse(ignoreCancelled: true).parse)
        XCTExpectFailure("取り消しの印を読まない作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["取り消し: 取り消しの印が違う"])
    }

    /// 陽性対照：エラーを読まない作り
    func testAttemptPositiveControlIgnoresError() {
        let problems = parseViolations(BrokenParse(ignoreError: true).parse)
        XCTExpectFailure("エラーを読まない作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["写真のエラー: エラーの種類が違う", "ほかのエラー: エラーの種類が違う"])
    }

    /// 陽性対照：エラーの種類をいつも「その他」にする作り
    func testAttemptPositiveControlErrorAlwaysOther() {
        let problems = parseViolations(BrokenParse(errorAlwaysOther: true).parse)
        XCTExpectFailure("エラーの種類を捨てる作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["写真のエラー: エラーの種類が違う"])
    }

    // MARK: - 確かめ 4：次の手

    /// 返ってきた 1 回・段・縮小版を許すかの組と、そのときの手
    private static let stepRows: [(name: String, attempt: Rules.Attempt, stage: Stage, accepts: Bool, expected: StepShape)] = [
        ("画像/高画質/許す", ok, .highQuality, true, .deliver(ObjectIdentifier(imageA), isDegraded: false)),
        ("画像/縮小版/許す", ok, .degraded, true, .deliver(ObjectIdentifier(imageA), isDegraded: true)),
        ("iCloud/高画質/許す", inCloud, .highQuality, true, .tryDegraded),
        ("iCloud/高画質/許さない", inCloud, .highQuality, false, .inCloudOnly),
        ("iCloud/縮小版/許す", inCloud, .degraded, true, .inCloudOnly),
        ("取り消し/高画質/許す", cancelled, .highQuality, true, .failed(.cancelled)),
        ("エラー/高画質/許す", error, .highQuality, true, .failed(.loadFailed(.accessDenied))),
        ("空/高画質/許す", empty, .highQuality, true, .failed(.loadFailed(.other))),
        ("画像とエラー/高画質/許す", imageAndError, .highQuality, true, .failed(.loadFailed(.accessDenied))),
        ("iCloudとエラー/高画質/許す", inCloudAndError, .highQuality, true, .tryDegraded),
        ("iCloudとエラー/高画質/許さない", inCloudAndError, .highQuality, false, .inCloudOnly),
    ]

    /// 次の手の決まりを破った点を集める（表の行ごとに、手が表のとおりか）
    /// - 縮小版を頼むのは、高画質の段で、端末に無く（inCloud）、縮小版を許すときだけ（D14）
    /// - inCloud はエラーより先に見る（6.4）・取り消しは cancelled・エラーは種類つきの loadFailed・画像が無ければ loadFailed(other)
    /// - 縮小版の印は、縮小版の段で取れたときだけ付ける
    private func stepViolations(_ nextStep: (Rules.Attempt, Stage, Bool) -> Rules.Step) -> [String] {
        Self.stepRows.compactMap { row in
            StepShape(nextStep(row.attempt, row.stage, row.accepts)) == row.expected ? nil : "\(row.name): 手が違う"
        }
    }

    func testNextStepFollowsTheTable() {
        XCTAssertEqual(stepViolations(Rules.nextStep(after:stage:acceptsDegraded:)), [])
    }

    /// 陽性対照：縮小版を許さなくても縮小版を頼む作り
    func testNextStepPositiveControlDegradedEvenIfNotAccepted() {
        let problems = stepViolations(BrokenStep(degradedEvenIfNotAccepted: true).step)
        XCTExpectFailure("許さなくても縮小版を頼む作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["iCloud/高画質/許さない: 手が違う", "iCloudとエラー/高画質/許さない: 手が違う"])
    }

    /// 陽性対照：画像が無ければ、取り消し・エラー・空でも縮小版を頼む作り
    func testNextStepPositiveControlDegradedOnAnyMissingImage() {
        let problems = stepViolations(BrokenStep(degradedOnAnyMissingImage: true).step)
        XCTExpectFailure("エラーでも縮小版を頼む作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["取り消し/高画質/許す: 手が違う", "エラー/高画質/許す: 手が違う", "空/高画質/許す: 手が違う"])
    }

    /// 陽性対照：エラーを inCloud より先に見る作り
    func testNextStepPositiveControlErrorBeforeInCloud() {
        let problems = stepViolations(BrokenStep(errorBeforeInCloud: true).step)
        XCTExpectFailure("エラーを先に見る作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["iCloudとエラー/高画質/許す: 手が違う", "iCloudとエラー/高画質/許さない: 手が違う"])
    }

    /// 陽性対照：縮小版の段でも印を付けない作り（印をキーから取る作りは、キーの付かない速い形式の結果でこうなる）
    func testNextStepPositiveControlNeverMarksDegraded() {
        let problems = stepViolations(BrokenStep(neverMarkDegraded: true).step)
        XCTExpectFailure("縮小版の印を付けない作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["画像/縮小版/許す: 手が違う"])
    }

    /// 陽性対照：高画質の段でも縮小版の印を付ける作り
    func testNextStepPositiveControlAlwaysMarksDegraded() {
        let problems = stepViolations(BrokenStep(alwaysMarkDegraded: true).step)
        XCTExpectFailure("いつも縮小版の印を付ける作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["画像/高画質/許す: 手が違う"])
    }

    /// 陽性対照：縮小版の段でも、もう一度縮小版を頼む作り
    func testNextStepPositiveControlDegradedAgainOnDegradedStage() {
        let problems = stepViolations(BrokenStep(degradedAlsoOnDegradedStage: true).step)
        XCTExpectFailure("縮小版の段でも縮小版を頼む作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["iCloud/縮小版/許す: 手が違う"])
    }

    /// 陽性対照：取り消しを「端末に無い」として扱う作り
    func testNextStepPositiveControlCancelledAsInCloud() {
        let problems = stepViolations(BrokenStep(cancelledAsInCloud: true).step)
        XCTExpectFailure("取り消しを端末に無いとする作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["取り消し/高画質/許す: 手が違う"])
    }

    /// 陽性対照：エラーの種類を捨てる作り
    func testNextStepPositiveControlDropsFailureKind() {
        let problems = stepViolations(BrokenStep(dropFailureKind: true).step)
        XCTExpectFailure("エラーの種類を捨てる作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["エラー/高画質/許す: 手が違う", "画像とエラー/高画質/許す: 手が違う"])
    }

    /// 陽性対照：画像があれば、エラーがあっても渡す作り
    func testNextStepPositiveControlImageBeatsError() {
        let problems = stepViolations(BrokenStep(imageBeatsError: true).step)
        XCTExpectFailure("エラーがあっても画像を渡す作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["画像とエラー/高画質/許す: 手が違う"])
    }

    /// 陽性対照：画像も印も無いときに「端末に無い」として扱う作り
    func testNextStepPositiveControlEmptyAsInCloud() {
        let problems = stepViolations(BrokenStep(emptyAsInCloud: true).step)
        XCTExpectFailure("何も無いときに端末に無いとする作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["空/高画質/許す: 手が違う"])
    }

    // MARK: - 確かめ 5：頼む順

    /// 縮小版を許すか・段ごとに返る 1 回の組と、そのときの手と頼んだ段
    private static let fetchRows: [(name: String, accepts: Bool, script: [Stage: Rules.Attempt], expected: StepShape, stages: [Stage])] = [
        ("高画質で取れる", true, [.highQuality: ok], .deliver(ObjectIdentifier(imageA), isDegraded: false), [.highQuality]),
        ("縮小版で取れる", true, [.highQuality: inCloud, .degraded: okDegraded], .deliver(ObjectIdentifier(imageB), isDegraded: true), [.highQuality, .degraded]),
        ("どちらも端末に無い", true, [.highQuality: inCloud, .degraded: inCloud], .inCloudOnly, [.highQuality, .degraded]),
        ("縮小版を許さない", false, [.highQuality: inCloud, .degraded: okDegraded], .inCloudOnly, [.highQuality]),
        ("高画質でエラー", true, [.highQuality: error, .degraded: okDegraded], .failed(.loadFailed(.accessDenied)), [.highQuality]),
        ("縮小版でエラー", true, [.highQuality: inCloud, .degraded: error], .failed(.loadFailed(.accessDenied)), [.highQuality, .degraded]),
    ]

    /// 頼む順の決まりを破った点を集める（D14）
    /// - まず高画質の段だけを頼む。縮小版の段は、高画質の段の手が「縮小版を頼む」のときだけ頼む
    /// - 採った手が表のとおり
    private func fetchViolations(_ fetch: (Bool, (Stage) async -> Rules.Attempt) async -> Rules.Step) async -> [String] {
        var problems: [String] = []
        for row in Self.fetchRows {
            let request = ScriptedRequest(row.script)
            let step = await fetch(row.accepts) { stage in request.respond(stage) }
            if StepShape(step) != row.expected { problems.append("\(row.name): 手が違う") }
            if request.stages != row.stages { problems.append("\(row.name): 頼んだ段が違う") }
        }
        return problems
    }

    func testFetchAsksHighQualityFirstAndDegradedOnlyWhenNotOnDevice() async {
        let problems = await fetchViolations { accepts, request in
            await Rules.fetch(acceptsDegraded: accepts, request: request)
        }
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：試作の形（縮小版を許すなら、縮小版の段だけを頼む）
    func testFetchPositiveControlDegradedOnlyLikePoC() async {
        let problems = await fetchViolations { accepts, request in
            if accepts {
                return await Rules.nextStep(after: request(.degraded), stage: .degraded, acceptsDegraded: accepts)
            }
            return await Rules.nextStep(after: request(.highQuality), stage: .highQuality, acceptsDegraded: accepts)
        }
        XCTExpectFailure("縮小版の段だけを頼む作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, [
            "高画質で取れる: 手が違う", "高画質で取れる: 頼んだ段が違う",
            "縮小版で取れる: 頼んだ段が違う",
            "どちらも端末に無い: 頼んだ段が違う",
            "高画質でエラー: 手が違う", "高画質でエラー: 頼んだ段が違う",
            "縮小版でエラー: 頼んだ段が違う",
        ])
    }

    /// 陽性対照：縮小版の段を頼まない作り（「縮小版を頼む」を「端末に無い」に直す）
    func testFetchPositiveControlNeverAsksDegraded() async {
        let problems = await fetchViolations { accepts, request in
            let first = await Rules.nextStep(after: request(.highQuality), stage: .highQuality, acceptsDegraded: accepts)
            if case .tryDegraded = first { return .inCloudOnly }
            return first
        }
        XCTExpectFailure("縮小版の段を頼まない作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, [
            "縮小版で取れる: 手が違う", "縮小版で取れる: 頼んだ段が違う",
            "どちらも端末に無い: 頼んだ段が違う",
            "縮小版でエラー: 手が違う", "縮小版でエラー: 頼んだ段が違う",
        ])
    }

    /// 陽性対照：いつも両方の段を頼んでから選ぶ作り
    func testFetchPositiveControlAlwaysAsksBoth() async {
        let problems = await fetchViolations { accepts, request in
            let firstAttempt = await request(.highQuality)
            let secondAttempt = await request(.degraded)
            let first = Rules.nextStep(after: firstAttempt, stage: .highQuality, acceptsDegraded: accepts)
            guard case .tryDegraded = first else { return first }
            return Rules.nextStep(after: secondAttempt, stage: .degraded, acceptsDegraded: accepts)
        }
        XCTExpectFailure("いつも両方の段を頼む作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, [
            "高画質で取れる: 頼んだ段が違う",
            "縮小版を許さない: 頼んだ段が違う",
            "高画質でエラー: 頼んだ段が違う",
        ])
    }

    // MARK: - 確かめ 6：判定用の画像の結果に直す

    /// 採った手と、そのときの判定用の画像の結果
    private static let outcomeRows: [(name: String, step: Rules.Step, expected: SkyImageOutcomeShape)] = [
        ("高画質の画像", .deliver(imageA, isDegraded: false), .image(ObjectIdentifier(SkyTestImages.first), orientation: .right, isDegraded: false)),
        ("縮小版の画像", .deliver(imageA, isDegraded: true), .image(ObjectIdentifier(SkyTestImages.first), orientation: .right, isDegraded: true)),
        ("CGImageの無い画像", .deliver(ciOnlyImage, isDegraded: false), .failed(.loadFailed(.other))),
        ("縮小版を頼む", .tryDegraded, .inCloudOnly),
        ("iCloudだけ", .inCloudOnly, .inCloudOnly),
        ("失敗", .failed(.cancelled), .failed(.cancelled)),
    ]

    /// 判定用の画像の結果に直す決まりを破った点を集める
    /// - CGImage・向き・縮小版の印をそのまま渡す。CGImage が無ければ loadFailed(other)
    /// - 端末に無い手と失敗の手は、そのまま結果にする
    private func outcomeViolations(_ map: (Rules.Step) -> SkyImageFetchOutcome) -> [String] {
        Self.outcomeRows.compactMap { row in
            SkyImageOutcomeShape(map(row.step)) == row.expected ? nil : "\(row.name): 結果が違う"
        }
    }

    func testClassificationOutcomeKeepsImageOrientationAndMark() {
        XCTAssertEqual(outcomeViolations { Rules.classificationOutcome($0, modificationDate: nil) }, [])
    }

    /// 陽性対照：向きを捨てる作り
    func testClassificationOutcomePositiveControlDropsOrientation() {
        let problems = outcomeViolations(BrokenOutcome(dropOrientation: true).map)
        XCTExpectFailure("向きを捨てる作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["高画質の画像: 結果が違う", "縮小版の画像: 結果が違う"])
    }

    /// 陽性対照：縮小版の印を捨てる作り
    func testClassificationOutcomePositiveControlDropsDegradedMark() {
        let problems = outcomeViolations(BrokenOutcome(dropDegraded: true).map)
        XCTExpectFailure("縮小版の印を捨てる作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["縮小版の画像: 結果が違う"])
    }

    /// 陽性対照：CGImage の無い画像を「端末に無い」にする作り
    func testClassificationOutcomePositiveControlNoCGImageAsInCloud() {
        let problems = outcomeViolations(BrokenOutcome(noCGImageAsInCloud: true).map)
        XCTExpectFailure("CGImage の無い画像を端末に無いとする作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["CGImageの無い画像: 結果が違う"])
    }

    /// 陽性対照：失敗を「端末に無い」にする作り
    func testClassificationOutcomePositiveControlFailureAsInCloud() {
        let problems = outcomeViolations(BrokenOutcome(failureAsInCloud: true).map)
        XCTExpectFailure("失敗を端末に無いとする作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["失敗: 結果が違う"])
    }

    // MARK: - 確かめ 7：縮小画像

    /// 段ごとに返る 1 回と、そのときの縮小画像と頼んだ段
    private static let thumbnailRows: [(name: String, script: [Stage: Rules.Attempt], expected: ObjectIdentifier?, stages: [Stage])] = [
        ("高画質で取れる", [.highQuality: ok], ObjectIdentifier(imageA), [.highQuality]),
        ("縮小版で取れる", [.highQuality: inCloud, .degraded: okDegraded], ObjectIdentifier(imageB), [.highQuality, .degraded]),
        ("どちらも端末に無い", [.highQuality: inCloud, .degraded: inCloud], nil, [.highQuality, .degraded]),
        ("高画質でエラー", [.highQuality: error, .degraded: okDegraded], nil, [.highQuality]),
    ]

    /// 縮小画像の決まりを破った点を集める
    /// - 判定用と同じ順で頼み、縮小版はいつも許す（縮小版で判定した写真も一覧に出すため）
    /// - 取れた画像をそのまま渡し、取れなければ nil
    private func thumbnailViolations(_ thumbnail: ((Stage) async -> Rules.Attempt) async -> UIImage?) async -> [String] {
        var problems: [String] = []
        for row in Self.thumbnailRows {
            let request = ScriptedRequest(row.script)
            let image = await thumbnail { stage in request.respond(stage) }
            if image.map({ ObjectIdentifier($0) }) != row.expected { problems.append("\(row.name): 画像が違う") }
            if request.stages != row.stages { problems.append("\(row.name): 頼んだ段が違う") }
        }
        return problems
    }

    func testThumbnailAcceptsDegradedAndPassesImage() async {
        let problems = await thumbnailViolations { request in await Rules.thumbnail(request: request) }
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：縮小画像でも縮小版を許さない作り（判定の設定の値が偽のときと同じ形）
    func testThumbnailPositiveControlRejectsDegraded() async {
        let problems = await thumbnailViolations { request in
            await Rules.thumbnailImage(Rules.fetch(acceptsDegraded: false, request: request))
        }
        XCTExpectFailure("縮小版を許さない作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, [
            "縮小版で取れる: 画像が違う", "縮小版で取れる: 頼んだ段が違う",
            "どちらも端末に無い: 頼んだ段が違う",
        ])
    }

    /// 陽性対照：縮小版の段で取れた画像を出さない作り
    func testThumbnailPositiveControlHidesDegradedImage() async {
        let problems = await thumbnailViolations { request in
            let step = await Rules.fetch(acceptsDegraded: true, request: request)
            if case .deliver(_, isDegraded: true) = step { return nil }
            return Rules.thumbnailImage(step)
        }
        XCTExpectFailure("縮小版の画像を出さない作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["縮小版で取れる: 画像が違う"])
    }

    // MARK: - 確かめ 8：判定用の画像（順と結果のつなぎ）

    /// 縮小版を許すか・段ごとに返る 1 回の組と、そのときの判定用の画像の結果と頼んだ段
    private static let classificationRows: [(name: String, accepts: Bool, script: [Stage: Rules.Attempt], expected: SkyImageOutcomeShape, stages: [Stage])] = [
        ("許す・高画質で取れる", true, [.highQuality: ok], .image(ObjectIdentifier(SkyTestImages.first), orientation: .right, isDegraded: false), [.highQuality]),
        ("許す・縮小版で取れる", true, [.highQuality: inCloud, .degraded: okDegraded], .image(ObjectIdentifier(SkyTestImages.second), orientation: .up, isDegraded: true), [.highQuality, .degraded]),
        ("許さない・端末に無い", false, [.highQuality: inCloud, .degraded: okDegraded], .inCloudOnly, [.highQuality]),
    ]

    /// 判定用の画像の決まりを破った点を集める（渡した「縮小版を許すか」が順に効き、結果に直るか）
    private func classificationViolations(_ classify: (Bool, (Stage) async -> Rules.Attempt) async -> SkyImageFetchOutcome) async -> [String] {
        var problems: [String] = []
        for row in Self.classificationRows {
            let request = ScriptedRequest(row.script)
            let outcome = await classify(row.accepts) { stage in request.respond(stage) }
            if SkyImageOutcomeShape(outcome) != row.expected { problems.append("\(row.name): 結果が違う") }
            if request.stages != row.stages { problems.append("\(row.name): 頼んだ段が違う") }
        }
        return problems
    }

    func testClassificationImagePassesAcceptsDegradedThrough() async {
        let problems = await classificationViolations { accepts, request in
            await Rules.classificationImage(acceptsDegraded: accepts, modificationDate: nil, request: request)
        }
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：渡された値を見ずに、いつも縮小版を許す作り
    func testClassificationImagePositiveControlAlwaysAccepts() async {
        let problems = await classificationViolations { _, request in
            await Rules.classificationImage(acceptsDegraded: true, modificationDate: nil, request: request)
        }
        XCTExpectFailure("いつも縮小版を許す作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["許さない・端末に無い: 結果が違う", "許さない・端末に無い: 頼んだ段が違う"])
    }

    /// 陽性対照：渡された値を見ずに、いつも縮小版を許さない作り
    func testClassificationImagePositiveControlNeverAccepts() async {
        let problems = await classificationViolations { _, request in
            await Rules.classificationImage(acceptsDegraded: false, modificationDate: nil, request: request)
        }
        XCTExpectFailure("いつも縮小版を許さない作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertEqual(problems, ["許す・縮小版で取れる: 結果が違う", "許す・縮小版で取れる: 頼んだ段が違う"])
    }
}

// MARK: - テストで使う画像と、比べられる形（ほかのテストのファイルからも使う）

/// テストで使う画像。中身は見ず、同じ画像かどうかだけを見る（消えると同じ番地が使い回されうるので、ずっと持つ）
enum SkyTestImages {
    static let first = makeCGImage()
    static let second = makeCGImage()

    /// 4×3 の画像を作る（呼ぶたびに別の画像）
    static func makeCGImage() -> CGImage {
        let context = CGContext(
            data: nil, width: 4, height: 3, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        return context.makeImage()!
    }
}

/// 判定用の画像の結果を、比べられる形にしたもの（画像は同じものかどうかだけを見る）
enum SkyImageOutcomeShape: Equatable {
    case image(ObjectIdentifier, orientation: CGImagePropertyOrientation, isDegraded: Bool)
    case inCloudOnly
    case failed(SkyAlbumError)

    init(_ outcome: SkyImageFetchOutcome) {
        switch outcome {
        case let .image(image):
            self = .image(ObjectIdentifier(image.cgImage), orientation: image.orientation, isDegraded: image.isDegraded)
        case .inCloudOnly:
            self = .inCloudOnly
        case let .failed(error):
            self = .failed(error)
        }
    }
}

// MARK: - このファイルの道具

/// 次の手を、比べられる形にしたもの
private enum StepShape: Equatable {
    case deliver(ObjectIdentifier, isDegraded: Bool)
    case tryDegraded
    case inCloudOnly
    case failed(SkyAlbumError)

    init(_ step: Rules.Step) {
        switch step {
        case let .deliver(image, isDegraded):
            self = .deliver(ObjectIdentifier(image), isDegraded: isDegraded)
        case .tryDegraded:
            self = .tryDegraded
        case .inCloudOnly:
            self = .inCloudOnly
        case let .failed(error):
            self = .failed(error)
        }
    }
}

/// 段ごとに決まった 1 回を返し、頼まれた段を順に記録する偽物の頼み方（決めていない段には「何も無い」を返す）
private final class ScriptedRequest {
    private let script: [Stage: Rules.Attempt]
    private(set) var stages: [Stage] = []

    init(_ script: [Stage: Rules.Attempt]) {
        self.script = script
    }

    func respond(_ stage: Stage) -> Rules.Attempt {
        stages.append(stage)
        return script[stage] ?? Rules.Attempt(image: nil, isInCloud: false, isCancelled: false, failure: nil)
    }
}

// MARK: - 壊した作り（陽性対照・このファイルの中だけ）

/// 壊した判定用の条件。本物の条件から、指定した所だけを変える
private struct BrokenClassificationRequest {
    var networkOnHighQuality = false
    var networkOnDegraded = false
    var swapFormats = false
    var fixedLongSide: Int?
    var syncFastFill = false

    func build(_ stage: Stage, _ longSide: Int) -> Rules.ImageRequest {
        let real = Rules.classificationRequest(stage: stage, longSide: fixedLongSide ?? longSide)
        let options = real.options
        if stage == .highQuality, networkOnHighQuality { options.isNetworkAccessAllowed = true }
        if stage == .degraded, networkOnDegraded { options.isNetworkAccessAllowed = true }
        if swapFormats { options.deliveryMode = stage == .highQuality ? .fastFormat : .highQualityFormat }
        if syncFastFill {
            options.isSynchronous = true
            options.resizeMode = .fast
        }
        return Rules.ImageRequest(options: options, targetSize: real.targetSize, contentMode: syncFastFill ? .aspectFill : real.contentMode)
    }
}

/// 壊した縮小画像の条件。本物の条件から、指定した所だけを変える
private struct BrokenThumbnailRequest {
    var network = false
    var fixedSize: CGSize?
    var syncSwapFormats = false

    func build(_ stage: Stage, _ size: CGSize) -> Rules.ImageRequest {
        let real = Rules.thumbnailRequest(stage: stage, pixelSize: fixedSize ?? size)
        let options = real.options
        if network { options.isNetworkAccessAllowed = true }
        if syncSwapFormats {
            options.isSynchronous = true
            options.deliveryMode = stage == .highQuality ? .fastFormat : .highQualityFormat
        }
        return Rules.ImageRequest(options: options, targetSize: real.targetSize, contentMode: real.contentMode)
    }
}

/// 壊した読み方。本物の読み方から、指定した所だけを変える
private struct BrokenParse {
    var dropImage = false
    var inCloudFromDegradedKey = false
    var ignoreCancelled = false
    var ignoreError = false
    var errorAlwaysOther = false

    func parse(_ image: UIImage?, _ info: [AnyHashable: Any]?) -> Rules.Attempt {
        let real = Rules.attempt(image: image, info: info)
        let failure: SkyPhotoKitFailure? = ignoreError ? nil : (errorAlwaysOther ? real.failure.map { _ in .other } : real.failure)
        return Rules.Attempt(
            image: dropImage ? nil : real.image,
            isInCloud: inCloudFromDegradedKey ? ((info?[PHImageResultIsDegradedKey] as? Bool) ?? false) : real.isInCloud,
            isCancelled: ignoreCancelled ? false : real.isCancelled,
            failure: failure
        )
    }
}

/// 壊した次の手。本物と同じ順で書き直し、指定した所だけを変える（どれも入れなければ本物と同じ手になる）
private struct BrokenStep {
    var degradedEvenIfNotAccepted = false
    var degradedOnAnyMissingImage = false
    var errorBeforeInCloud = false
    var neverMarkDegraded = false
    var alwaysMarkDegraded = false
    var degradedAlsoOnDegradedStage = false
    var cancelledAsInCloud = false
    var dropFailureKind = false
    var imageBeatsError = false
    var emptyAsInCloud = false

    func step(_ attempt: Rules.Attempt, _ stage: Stage, _ accepts: Bool) -> Rules.Step {
        let canTryDegraded = (stage == .highQuality || degradedAlsoOnDegradedStage) && (accepts || degradedEvenIfNotAccepted)
        if errorBeforeInCloud, let failure = attempt.failure {
            return .failed(.loadFailed(kind(failure)))
        }
        let treatedAsInCloud = attempt.isInCloud
            || (cancelledAsInCloud && attempt.isCancelled)
            || (emptyAsInCloud && attempt.failure == nil && !attempt.isCancelled)
        if attempt.image == nil, treatedAsInCloud {
            return canTryDegraded ? .tryDegraded : .inCloudOnly
        }
        if degradedOnAnyMissingImage, attempt.image == nil, canTryDegraded {
            return .tryDegraded
        }
        if imageBeatsError, let image = attempt.image {
            return .deliver(image, isDegraded: mark(stage))
        }
        if attempt.isCancelled {
            return .failed(.cancelled)
        }
        if let failure = attempt.failure {
            return .failed(.loadFailed(kind(failure)))
        }
        guard let image = attempt.image else {
            return .failed(.loadFailed(.other))
        }
        return .deliver(image, isDegraded: mark(stage))
    }

    private func kind(_ failure: SkyPhotoKitFailure) -> SkyPhotoKitFailure {
        dropFailureKind ? .other : failure
    }

    private func mark(_ stage: Stage) -> Bool {
        if neverMarkDegraded { return false }
        if alwaysMarkDegraded { return true }
        return stage == .degraded
    }
}

/// 壊した結果の直し方。本物の直し方から、指定した所だけを変える
private struct BrokenOutcome {
    var dropOrientation = false
    var dropDegraded = false
    var noCGImageAsInCloud = false
    var failureAsInCloud = false

    func map(_ step: Rules.Step) -> SkyImageFetchOutcome {
        if failureAsInCloud, case .failed = step { return .inCloudOnly }
        if noCGImageAsInCloud, case let .deliver(image, _) = step, image.cgImage == nil { return .inCloudOnly }
        let real = Rules.classificationOutcome(step, modificationDate: nil)
        guard case let .image(image) = real else { return real }
        return .image(SkyClassificationImage(
            cgImage: image.cgImage,
            orientation: dropOrientation ? .up : image.orientation,
            isDegraded: dropDegraded ? false : image.isDegraded
        ))
    }
}
