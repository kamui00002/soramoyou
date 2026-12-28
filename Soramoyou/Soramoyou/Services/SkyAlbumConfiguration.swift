//
//  SkyAlbumConfiguration.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの設定の値（Kiro sky-photo-auto-album タスク 7.3・設計の「設定の値」の節）
//
//  - 門 6（2026-11-25）までに決めた値と、その後に見直した値（D15）を、ここ 1 か所に置く。
//    判定の部品・試作・スキャンは、ここから値を読む
//    （同じ値の写しをほかのファイルに作らない。テストの中の数字は答え合わせの見本なので別）
//  - 判定の版（SkyClassifierVersion）はここに持たない。実際の版は、組んだ判定が決める
//    （屋内・書類のラベルが無い端末では「空の面積・revision なし」になるため。タスク 7.2 の決め事①）。
//    版を比べるときは、組んだ判定の version を使う
//  - スキャンの範囲（SkyScanScope）と進め方（SkyScanPolicy）の型も、値と同じこのファイルに置く
//    （設計では窓口とスキャンのファイル。使うのはタスク 8.2 と 9）
//  - 自動追加の線（0.70）と、追加のたびに OS の確認が出るか（出ない）は、2026-12-23 にタスク 18.3 で入れた（D17）。
//    自動追加のトグルを出すかは offersAutoAdd(builtVersion:) が答える
//  - import は Foundation だけ（Vision の revision は番号で持つ。番号が Vision の定数と同じことはテストで確かめる）
//

import Foundation

// MARK: - スキャンの範囲

/// スキャンの対象の範囲（D1・D2・D3・D19）。窓口（タスク 8.2）が、この値で写真を取り出す
struct SkyScanScope: Equatable, Sendable {
    /// Live Photo を静止画として対象に入れる（D1・2.10）
    var includesLivePhotos: Bool
    /// スクリーンショットを判定の前に外し、件数にも数えない（D3・2.11）
    var excludesScreenshots: Bool
    /// この日より前の写真を入れない。nil は期間の上限なし（D2・5.13）
    var createdOnOrAfter: Date?
    /// 新しい順にこの枚数まで。nil は枚数の上限なし（D2・5.13）
    var maximumCount: Int?
    /// 非表示の写真を入れるか（D19）
    var includesHiddenPhotos: Bool
    /// パソコンから同期した写真を入れるか（D19。同期した写真は編集も削除もできない）
    var includesComputerSyncedPhotos: Bool
    /// バーストの代表でない写真を入れるか（D19）
    var includesNonRepresentativeBurstPhotos: Bool
}

// MARK: - スキャンの進め方

/// スキャンの進め方（12.2・D14・D15）。スキャン（タスク 9）が、この値で判定と保存を進める
struct SkyScanPolicy: Equatable, Sendable {
    /// 同時に判定する写真の数（タスク 17.8 の実測の後、2026-12-23 に 1 のままと決めた・D15）
    var maxConcurrent: Int
    /// この枚数ごとに、記録へまとめて保存する（2026-12-22 に 100 のままと決めた。空の記録で測った・D15）
    var commitEvery: Int
    /// 縮小版でも判定してよいか（D14）。true でも、まず高画質を頼み、端末に無いときだけ縮小版を使う
    /// （順の取り方は窓口の仕事・タスク 8.3）
    var acceptsDegraded: Bool
}

// MARK: - 判定の値

/// 判定を組むための値（D13・D15）。版そのものは持たない（上の説明の 2 つ目の点）
struct SkyClassifierSettings: Equatable, Sendable {
    /// 方式A（Vision のラベル）に使う revision。iOS 17 以上は 2・iOS 16 は 1（D13）
    var visionRevision: Int
    /// 判定用の画像の長辺（D15・12.1）。方式Aと方式Bの両方に同じ値を使う
    var inputLongSide: Int
    /// 規則の線（D15）。高信頼度の線は 2026-12-23 に 0.70 を入れた（D17・タスク 18.3。nil なら高信頼度を出さない）
    var thresholds: SkyVerdictThresholds
    /// 規則の版。線・語・振り分けの順を変えたら上げる（上げると、これから判定する写真に新しい版が付く・10.5）
    var rulesVersion: Int

    /// この値で判定を組む（組み方は SkyPhotoClassifierAssembly・タスク 7.2）。
    /// revision がこの OS で使えなければ、組む部品のエラーをそのまま投げる
    func makeClassifier(
        vision: any SkyLabVisionClassifying = VNSkyLabVisionClassifier(),
        coverageProvider: any SkyMaskProviderProtocol = HeuristicSkyMaskProvider()
    ) throws -> ComposedSkyPhotoClassifier {
        try SkyPhotoClassifierAssembly.make(
            revision: visionRevision,
            inputLongSide: inputLongSide,
            thresholds: thresholds,
            rulesVersion: rulesVersion,
            vision: vision,
            coverageProvider: coverageProvider
        )
    }

    /// OS の版から revision を選ぶ（D13）。
    /// 番号は VNClassifyImageRequestRevision1 と 2 と同じ（テストで確かめる）。
    /// Revision2 の定数は iOS 17 以上でしか参照できないので、ここでは番号で持つ
    static func visionRevision(runsIOS17OrLater: Bool) -> Int {
        runsIOS17OrLater ? 2 : 1
    }
}

// MARK: - 本機能の設定

/// 本機能の設定の値（1.16・11.2・11.11・11.12・12.1・12.2）
struct SkyAlbumConfiguration: Equatable, Sendable {
    /// 判定を組むための値（D13・D15）
    var classifier: SkyClassifierSettings
    /// スキャンの対象の範囲（D1・D2・D3・D19）
    var scanScope: SkyScanScope
    /// スキャンの進め方（D14・D15）
    var scanPolicy: SkyScanPolicy
    /// 専用アルバムの名前（8.2）。2026-12-03 に利用者が決めた（D22・タスク 17.10）
    var albumTitle: String
    /// 写真を加えるたびに OS の確認の表示が出るか（1.22 の結果）。
    /// true か nil の間は自動追加をしない（11.11）。2026-12-23 にタスク 5.2 の結果（出ない）を入れた（D17・タスク 18.3）
    var addShowsSystemConfirmation: Bool?

    /// 自動追加の高信頼度の線（11.2）。nil の間は自動追加のトグルを出さない。
    /// 値の正は classifier.thresholds.highConfidenceCoverage（同じ値の写しを持たない）
    var highConfidenceThreshold: Double? {
        classifier.thresholds.highConfidenceCoverage
    }

    /// 自動追加のトグルを出すか（タスク 18.3・11.2・11.11・11.12・D17）。次の 3 つがそろったときだけ true
    ///   1. 高信頼度の線が入っている（11.2）
    ///   2. 写真を加えるたびに OS の確認が出ないと分かっている（false のときだけ。true と nil〔まだ分からない〕は出さない・11.11）
    ///   3. この端末で組んだ判定の版が組み合わせ（屋内・書類のラベルがある端末・11.12）。
    ///      屋内・書類のラベルが無く「空の面積」で組まれた端末と、判定を組めなかったとき（nil）は出さない
    /// - 規則の版の番号は見ない（版が古い記録の扱いは、判定し直しの規則の仕事・10.5）
    /// - Parameter builtVersion: この端末で組んだ判定の版。組めなかったときは nil
    /// - Returns: トグルを出すなら true
    func offersAutoAdd(builtVersion: SkyClassifierVersion?) -> Bool {
        // 1. 線が無ければ、高信頼度の写真が 1 枚も出ないので、トグルを出しても何も起きない
        guard highConfidenceThreshold != nil else { return false }
        // 2. 加えるたびに OS の確認が出る（か、まだ分からない）なら、「確認なしで加える」約束が守れない
        guard addShowsSystemConfirmation == false else { return false }
        // 3. 「空の面積」だけで決める端末は高信頼度を出さない（D17）ので、組み合わせの端末に限る
        return builtVersion?.method == .combined
    }
}

extension SkyAlbumConfiguration {
    /// この端末の OS に合わせた、出荷版の設定
    static var current: SkyAlbumConfiguration {
        if #available(iOS 17.0, *) {
            return decided(runsIOS17OrLater: true)
        }
        return decided(runsIOS17OrLater: false)
    }

    /// 決めた値（門 6・2026-11-23 と 11-25 の決定。判定の規則は 2026-12-16 と 12-17 に見直した・D15）。
    /// OS の分岐だけを引数で受ける（iOS 16 の道をテストで通すため）
    static func decided(runsIOS17OrLater: Bool) -> SkyAlbumConfiguration {
        SkyAlbumConfiguration(
            classifier: SkyClassifierSettings(
                visionRevision: SkyClassifierSettings.visionRevision(runsIOS17OrLater: runsIOS17OrLater),
                inputLongSide: 768,
                thresholds: SkyVerdictThresholds(
                    exclusion: 0.3,
                    // 画面の半分。空が主役の写真だけを空にし、空が一部の写真は保留へ回す（2026-12-17 の見直し・D15）
                    coverage: 0.50,
                    hold: 0.10,
                    // 画面の 10 分の 7。空のうち、これ以上の空の面積のものを高信頼度にする（2026-12-23 の決定・D17・タスク 18.3）
                    highConfidenceCoverage: 0.70
                ),
                // 1＝門 6 の規則（面積だけで空）・2＝2026-12-16 の見直し（面積と空・雲のラベルの両方で空・D15）
                // 3＝2026-12-17 の見直し（空の面積の線を 0.05 から 0.50 へ・D15）
                // 4＝2026-12-23 に高信頼度の線を入れた（D17・タスク 18.3）
                rulesVersion: 4
            ),
            scanScope: SkyScanScope(
                includesLivePhotos: true,
                excludesScreenshots: true,
                createdOnOrAfter: nil,
                maximumCount: nil,
                includesHiddenPhotos: false,
                includesComputerSyncedPhotos: false,
                includesNonRepresentativeBurstPhotos: false
            ),
            scanPolicy: SkyScanPolicy(
                maxConcurrent: 1,
                commitEvery: 100,
                acceptsDegraded: true
            ),
            albumTitle: "そらもよう｜空",
            // タスク 5.2 の結果：写真を加えるたびには OS の確認は出ない（D17・2026-12-23 にタスク 18.3 で入れた）
            addShowsSystemConfirmation: false
        )
    }
}
